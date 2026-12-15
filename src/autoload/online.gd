extends Node
## 온라인 연결 (autoload: Online)
##
## 1) 로비 서버(웹소켓)에서 방을 찾거나 만든다.
## 2) 같은 방 사람끼리 WebRTC로 "직접" 연결한다. (로비는 처음 연결 정보만 전달, 게임 데이터는 안 거침)
## 3) 연결이 끝나면 Godot multiplayer API(rpc, peer id)를 그대로 쓴다 → game.gd는 바뀌지 않는다.
##
## 역할: 방을 만든 사람 = 방장 = peer id 1 = 판정하는 사람 (지금까지의 "호스트"와 같다).

signal rooms_updated(rooms: Array)
signal room_ready                    ## 방장: 방이 만들어짐 / 참가자: 방장과 연결 완료 → 게임 화면으로
signal room_failed(message: String)
signal room_closed

## 배포한 로비 주소. 로컬 테스트는 --lobby=ws://127.0.0.1:8787/ws
const DEFAULT_LOBBY_URL := "wss://spell-arena-lobby.fine-tuner.workers.dev/ws"
## 채널: 0번(기본) + 1번(입력) + 2번(스냅샷) — game.gd의 @rpc 채널 번호와 맞아야 한다
const EXTRA_CHANNELS := [MultiplayerPeer.TRANSFER_MODE_UNRELIABLE_ORDERED, MultiplayerPeer.TRANSFER_MODE_UNRELIABLE_ORDERED]
const CONNECT_TIMEOUT := 12.0
## 방에 있는 동안 로비에 보내는 "살아 있음" 신호 간격(초). 아무 말 없는 웹소켓은 휴대폰 망·브라우저가 끊어 버릴 수 있다.
## 로비 서버는 이 메시지에 자동 응답만 해서(잠든 상태 유지) 비용이 거의 안 든다
const HEARTBEAT_INTERVAL := 20.0
const HEARTBEAT := {"t": "ping"}

var lobby_url := DEFAULT_LOBBY_URL
## 테스트용: 직접 연결을 쓰지 않고 TURN 중계로만 연결 (--relay-only / 웹 주소 ?relay=1)
var relay_only := false
var room_code := ""
var rooms: Array = []
var in_room := false
var is_host := false
var quick_hosted := false               ## 빠른 시작으로 들어왔는데 방이 없어서 내가 만든 방 (상대가 없으면 봇으로 채운다)
var _quick_pending := false

var _ws := WebSocketPeer.new()
var _last_state := WebSocketPeer.STATE_CLOSED
var _outbox: Array[String] = []          ## 웹소켓이 열리기 전에 보낸 메시지
var _rtc: WebRTCMultiplayerPeer
var _connections := {}                   ## {peer id: WebRTCPeerConnection}
var _ice: Array = []
var _drop_lobby_at := DevArgs.value("drop-lobby-after").to_float()   ## 개발용 (0 = 안 씀)
var _my_id := 0
var _name := ""
var _connect_timer := 0.0                ## 참가자: 방장과 연결될 때까지 남은 시간
var _heartbeat_timer := HEARTBEAT_INTERVAL
var _rtc_states := {}                    ## {peer id: 마지막으로 기록한 WebRTC 연결 상태} (바뀔 때만 기록)
var _rtc_started := {}                   ## {peer id: 연결 시작 시각(ms)}
var _cand_types := {}                    ## {peer id: {"local": {host: n, srflx: n, relay: n}, "remote": {...}}}
const RTC_STATE_NAMES := ["new", "connecting", "connected", "disconnected", "failed", "closed"]


func _ready() -> void:
	_log("ready start (web=%s)" % OS.has_feature("web"))
	# 신호 연결을 맨 먼저: 아래 웹 주소 읽기에서 문제가 생겨도 연결 처리는 반드시 붙어 있게.
	# (예전엔 웹에서 ?relay= 읽는 줄에서 _ready가 조용히 멈춰 connected_to_server를 못 받았고,
	#  참가자가 멀쩡히 게임 중인데도 12초 뒤 "연결 시간 초과"로 방을 나가 버렸다 = 경기 시작 직후 튕김)
	multiplayer.connected_to_server.connect(_on_connected_to_host)
	multiplayer.peer_connected.connect(func(id: int) -> void: _log("game peer %d connected (multiplayer)" % id))
	multiplayer.peer_disconnected.connect(func(id: int) -> void: _log("game peer %d disconnected (multiplayer)" % id))
	multiplayer.server_disconnected.connect(func() -> void: _log("game link to host lost (server_disconnected)"))
	multiplayer.connection_failed.connect(func() -> void: _log("game connection failed (connection_failed)"))
	if DevArgs.value("lobby") != "":
		lobby_url = DevArgs.value("lobby")
	relay_only = DevArgs.has("relay-only")
	if OS.has_feature("web"):  # 웹: 주소 뒤 ?lobby=ws://... 로 로비를 바꿀 수 있다 (로컬 테스트용), ?relay=1 이면 중계만
		var from_query := query_param("lobby")
		if from_query != "":
			lobby_url = from_query
		relay_only = relay_only or query_param("relay") == "1"
	_log("ready done (lobby=%s, relay_only=%s, signals hooked)" % [lobby_url, relay_only])


## 웹 주소 ?이름=값 읽기. 항상 문자열로 받아서 비교한다 (JS 값 → GDScript 변환 차이로 멈추지 않게)
func query_param(param: String) -> String:
	var v: Variant = JavaScriptBridge.eval("String(new URLSearchParams(window.location.search).get('%s') || '')" % param, true)
	return v if v is String else ""


func _process(delta: float) -> void:
	# 개발용 --drop-lobby-after=초: 그 시간이 지나면 로비 웹소켓만 끊는다 (휴대폰 망이 놀고 있는 연결을 끊는 상황 흉내)
	if _drop_lobby_at > 0.0 and Time.get_ticks_msec() / 1000.0 > _drop_lobby_at:
		_drop_lobby_at = 0.0
		_log("lobby websocket dropped (test)")
		_ws.close()
	_ws.poll()
	var state := _ws.get_ready_state()
	if state == WebSocketPeer.STATE_OPEN:
		if _last_state != WebSocketPeer.STATE_OPEN:
			for text in _outbox:
				_ws.send_text(text)
			_outbox.clear()
		while _ws.get_available_packet_count() > 0:
			var msg: Variant = JSON.parse_string(_ws.get_packet().get_string_from_utf8())
			if msg is Dictionary:
				_handle(msg)
	if state != _last_state:
		match state:
			WebSocketPeer.STATE_OPEN:
				_log("lobby websocket open")
			WebSocketPeer.STATE_CLOSED:
				_log("lobby websocket closed (code %d, reason '%s', in_room=%s)" % [_ws.get_close_code(), _ws.get_close_reason(), in_room])
	if state == WebSocketPeer.STATE_CLOSED and _last_state != WebSocketPeer.STATE_CLOSED:
		if not _outbox.is_empty() or in_room and not is_host:
			room_failed.emit("로비 서버에 연결하지 못했어요")
		_outbox.clear()
	_last_state = state

	_watch_rtc()

	if in_room:
		_heartbeat_timer -= delta
		if _heartbeat_timer <= 0.0:
			_heartbeat_timer = HEARTBEAT_INTERVAL
			_log("heartbeat ping (lobby %s)" % ("open" if _ws.get_ready_state() == WebSocketPeer.STATE_OPEN else "reconnecting"))
			_send(HEARTBEAT)   # 끊겨 있었다면 이걸로 다시 연결된다

	# 안전장치: "연결됨" 신호를 어떤 이유로 못 받았어도, 게임 연결이 실제로 살아 있으면 시간 초과로 나가지 않는다
	if _connect_timer > 0.0 and not is_host and _game_link_alive(1):
		_log("game link to host is up → stop connect timer")
		_connect_timer = 0.0
		room_ready.emit()
	if _connect_timer > 0.0:
		_connect_timer -= delta
		if _connect_timer <= 0.0:
			_log("connect timeout → leave")
			leave_room()
			room_failed.emit("방장과 연결하지 못했어요. 네트워크가 직접 연결을 막고 있을 수 있어요.")


# ─────────────────────────── 메뉴에서 부르는 함수 ───────────────────────────

func refresh_rooms() -> void:
	_send({"t": "list"})


func host_room(player_name: String) -> void:
	_name = player_name
	_send({"t": "host", "name": player_name, "pf": 1 if Net.platform == Tuning.Platform.MOBILE else 0})


func join_room(code: String, player_name: String) -> void:
	_name = player_name
	_send({"t": "join", "code": code.strip_edges().to_upper(), "name": player_name})


## 빠른 시작: 자리 있는 방에 들어가고, 없으면 방을 만든다
func quick_play(player_name: String) -> void:
	_name = player_name
	_quick_pending = true
	_send({"t": "quick", "name": player_name})


## (방장) 경기 기록 요약을 로비로 보낸다 (이름·IP 같은 개인 정보 없음). 밸런스 조정용
func report_stats(summary: Dictionary) -> void:
	_send({"t": "stats", "s": summary})


## (방장) 로비의 방 목록에 보일 인원·진행 상태
func update_room(players: int, playing: bool) -> void:
	if in_room and is_host:
		_send({"t": "update", "players": players, "playing": playing})


func leave_room() -> void:
	if in_room:
		_send({"t": "leave"})
	in_room = false
	is_host = false
	quick_hosted = false
	room_code = ""
	_connect_timer = 0.0
	if not _connections.is_empty():
		_log("leave room: closing %d game link(s)" % _connections.size())
	for conn: WebRTCPeerConnection in _connections.values():
		conn.close()
	_connections.clear()
	if _rtc:
		_rtc.close()
		if multiplayer.multiplayer_peer == _rtc:
			multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	_rtc = null


# ─────────────────────────── 로비 메시지 ───────────────────────────

func _send(msg: Dictionary) -> void:
	var text := JSON.stringify(msg)
	if _ws.get_ready_state() == WebSocketPeer.STATE_OPEN:
		_ws.send_text(text)
		return
	_outbox.append(text)
	if _ws.get_ready_state() == WebSocketPeer.STATE_CLOSED:
		_ws = WebSocketPeer.new()
		var err := _ws.connect_to_url(lobby_url)
		if err != OK:
			_outbox.clear()
			room_failed.emit("로비 서버 주소가 잘못됐어요 (%s)" % error_string(err))


func _handle(msg: Dictionary) -> void:
	match str(msg.get("t", "")):
		"rooms":
			rooms = msg.get("rooms", [])
			rooms_updated.emit(rooms)
		"hosted":
			_log("hosted room %s (ice servers: %s)" % [msg.get("code"), _ice_summary(msg.get("ice", []))])
			_start_room(msg, true)
			quick_hosted = _quick_pending
			_quick_pending = false
			room_ready.emit()   # 방장은 바로 게임 화면으로 (대기실에서 기다린다)
		"joined":
			_log("joined room %s as peer %s (ice servers: %s)" % [msg.get("code"), msg.get("id"), _ice_summary(msg.get("ice", []))])
			_start_room(msg, false)
			_quick_pending = false
			_connect_timer = CONNECT_TIMEOUT
			_create_connection(1)
		"quick_none":
			host_room(_name)
		"peer_joined":
			_log("lobby: peer %s (%s) joined" % [msg.get("id"), msg.get("name")])
			if is_host:
				_create_connection(int(msg["id"]))
		"peer_left":
			# 로비가 "나갔다"고 해도 게임 연결이 살아 있으면 끊지 않는다.
			# (참가자의 로비 웹소켓만 끊긴 경우: 예전엔 여기서 멀쩡한 게임 연결까지 끊어서 경기 중 튕겼다)
			# 진짜로 나간 참가자는 자기 쪽에서 게임 연결을 닫으므로 WebRTC가 알아서 peer_disconnected를 낸다
			if is_host:
				var id := int(msg["id"])
				if _game_link_alive(id):
					_log("lobby: peer %d left, but game link is alive → keep" % id)
				else:
					_log("lobby: peer %d left (game link not connected) → drop" % id)
					_drop_peer(id)
		"signal":
			_on_signal(int(msg.get("from", 0)), msg.get("data", {}))
		"room_closed":
			# 방장의 로비 연결만 끊긴 경우에도 온다. 방장과의 게임 연결이 살아 있으면 계속한다
			# (방장이 정말 사라지면 게임 쪽의 "방장 응답 없음" 감시가 처리한다)
			if in_room and not is_host:
				if _game_link_alive(1):
					_log("lobby: room closed, but game link to host is alive → keep playing")
				else:
					_log("lobby: room closed, game link to host is down → leave")
					leave_room()
					room_closed.emit()
		"error":
			_log("lobby error: %s" % msg.get("msg"))
			room_failed.emit(str(msg.get("msg", "알 수 없는 오류")))


func _start_room(msg: Dictionary, host: bool) -> void:
	leave_room()
	in_room = true
	is_host = host
	room_code = str(msg.get("code", ""))
	_my_id = int(msg.get("id", 1))
	_ice = msg.get("ice", [])
	_rtc = WebRTCMultiplayerPeer.new()
	if host:
		_rtc.create_server(EXTRA_CHANNELS)
	else:
		_rtc.create_client(_my_id, EXTRA_CHANNELS)
	multiplayer.multiplayer_peer = _rtc


func _on_connected_to_host() -> void:
	_log("connected_to_server (in_room=%s host=%s timer=%.2f)" % [in_room, is_host, _connect_timer])
	if in_room and not is_host and _connect_timer > 0.0:
		_connect_timer = 0.0
		room_ready.emit()


# ─────────────────────────── WebRTC ───────────────────────────

func _create_connection(peer_id: int) -> void:
	var conn := WebRTCPeerConnection.new()
	var config := {"iceServers": _ice}
	if relay_only:
		config["iceTransportPolicy"] = "relay"
	var err := conn.initialize(config)
	if err != OK:
		room_failed.emit("WebRTC를 시작하지 못했어요 (%s)" % error_string(err))
		return
	conn.session_description_created.connect(_on_local_description.bind(peer_id, conn))
	conn.ice_candidate_created.connect(_on_local_candidate.bind(peer_id))
	_rtc.add_peer(conn, peer_id)
	_connections[peer_id] = conn
	_rtc_started[peer_id] = Time.get_ticks_msec()
	_rtc_states.erase(peer_id)
	_cand_types[peer_id] = {"local": {}, "remote": {}}
	_log("rtc %d: start (%s%s)" % [peer_id, "send offer" if peer_id < _my_id else "wait offer", ", relay only" if relay_only else ""])
	# 번호가 큰 쪽(참가자)이 연결을 제안(offer)한다. 방장(1)은 받기만 한다
	if peer_id < _my_id:
		conn.create_offer()


## 연결 기록 (항상 켜짐, NetLog). 예전 --net-log 옵션 없이도 남는다
func _log(text: String) -> void:
	NetLog.add("[online] " + text)


## 이 상대와의 WebRTC 게임 연결이 지금 연결돼 있나
func _game_link_alive(peer_id: int) -> bool:
	return _rtc != null and _rtc.has_peer(peer_id) and bool(_rtc.get_peer(peer_id).get("connected", false))


func _drop_peer(peer_id: int) -> void:
	if _connections.has(peer_id):
		(_connections[peer_id] as WebRTCPeerConnection).close()
		_connections.erase(peer_id)
	if _rtc and _rtc.has_peer(peer_id):
		_rtc.remove_peer(peer_id)


func _on_local_description(type: String, sdp: String, peer_id: int, conn: WebRTCPeerConnection) -> void:
	conn.set_local_description(type, sdp)
	_send({"t": "signal", "to": peer_id, "data": {"kind": "sdp", "type": type, "sdp": sdp}})


func _on_local_candidate(media: String, index: int, cand_name: String, peer_id: int) -> void:
	_count_candidate(peer_id, "local", cand_name)
	_send({"t": "signal", "to": peer_id, "data": {"kind": "ice", "media": media, "index": index, "name": cand_name}})


func _on_signal(from: int, data: Dictionary) -> void:
	var conn: WebRTCPeerConnection = _connections.get(from)
	if conn == null:
		_log("signal from peer %d ignored: no connection yet (%s)" % [from, data.get("kind", "?")])
		return
	match str(data.get("kind", "")):
		"sdp":
			_log("rtc %d: got %s" % [from, data.get("type")])
			conn.set_remote_description(str(data["type"]), str(data["sdp"]))
		"ice":
			_count_candidate(from, "remote", str(data["name"]))
			conn.add_ice_candidate(str(data["media"]), int(data["index"]), str(data["name"]))


# ─────────────────────────── 연결 기록 도우미 ───────────────────────────

## WebRTC 상대별 연결 상태가 바뀌면 기록 (연결까지 걸린 시간 + 주고받은 후보 종류)
func _watch_rtc() -> void:
	for peer_id: int in _connections:
		var conn: WebRTCPeerConnection = _connections[peer_id]
		var st := conn.get_connection_state()
		if _rtc_states.get(peer_id, -1) == st:
			continue
		_rtc_states[peer_id] = st
		var since := (Time.get_ticks_msec() - int(_rtc_started.get(peer_id, Time.get_ticks_msec()))) / 1000.0
		var name: String = RTC_STATE_NAMES[st] if st < RTC_STATE_NAMES.size() else str(st)
		var extra := ""
		if st != WebRTCPeerConnection.STATE_NEW and st != WebRTCPeerConnection.STATE_CONNECTING:
			extra = " | candidates %s" % str(_cand_types.get(peer_id, {}))
		_log("rtc %d: %s (%.1fs after start, ice gathering=%d, signaling=%d)%s" % [
			peer_id, name, since, conn.get_gathering_state(), conn.get_signaling_state(), extra])


## ICE 후보 종류 세기: host(같은 망) / srflx(STUN, 공유기 밖 주소) / relay(TURN 중계)
func _count_candidate(peer_id: int, side: String, cand: String) -> void:
	var kind := "?"
	var parts := cand.split(" ")
	var i := parts.find("typ")
	if i >= 0 and i + 1 < parts.size():
		kind = parts[i + 1]
	var d: Dictionary = _cand_types.get_or_add(peer_id, {"local": {}, "remote": {}})
	d[side][kind] = int(d[side].get(kind, 0)) + 1


func _ice_summary(ice: Array) -> String:
	var kinds := PackedStringArray()
	for server: Variant in ice:
		var urls: Variant = (server as Dictionary).get("urls", []) if server is Dictionary else []
		for u: Variant in (urls if urls is Array else [urls]):
			kinds.append(str(u).split(":")[0])
	return ",".join(kinds) if not kinds.is_empty() else "none"
