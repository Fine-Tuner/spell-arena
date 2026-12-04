extends Node
## 같은 와이파이의 방 자동 찾기 (autoload: LanDiscovery)
##
## 호스트: 1초마다 "여기 방 있어요"를 브로드캐스트(같은 네트워크 전체에 보내는 UDP)로 알린다.
## 메뉴: 그 신호를 듣고 방 목록을 보여준다 → IP를 직접 입력하지 않아도 된다.
## 3초 동안 신호가 없으면 목록에서 사라진다.

signal rooms_changed

const PORT := 24681
const MAGIC := "spellarena"
const VERSION := 1
const ANNOUNCE_INTERVAL := 1.0
const ROOM_TIMEOUT := 3.0

## {방 id: {"ip": 주소, "name": 호스트 이름, "players": 인원, "seen": 마지막으로 들은 시각}}
## (같은 방 신호가 여러 경로로 들어올 수 있어서 ip가 아니라 방 id로 구분한다)
var rooms := {}

var _announcer: PacketPeerUDP
var _listener: PacketPeerUDP
var _announce_timer := 0.0
var _info_provider: Callable     ## 호스트일 때 {name, players}를 돌려주는 함수
var _room_id := ""


## 호스트: 방 알리기 시작. provider()는 {"name":..., "players":...}를 돌려준다
func start_announcing(provider: Callable) -> void:
	stop_announcing()
	if OS.has_feature("web"):
		return  # 브라우저는 UDP를 못 쓴다
	_info_provider = provider
	_announcer = PacketPeerUDP.new()
	_announcer.set_broadcast_enabled(true)
	_announce_timer = 0.0
	_room_id = "%x" % randi()


## 어디로 알릴까: 내 IP 대역의 브로드캐스트 주소(예: 192.168.0.255) + 전체 브로드캐스트 + 같은 컴퓨터
## (맥은 255.255.255.255로 보내면 "No route to host"라서 대역 주소가 꼭 필요하다)
func _broadcast_targets() -> PackedStringArray:
	var targets := PackedStringArray(["255.255.255.255", "127.0.0.1"])
	for addr in Net.lan_addresses():
		var parts := addr.split(".")
		if parts.size() == 4:
			targets.append("%s.%s.%s.255" % [parts[0], parts[1], parts[2]])
	return targets


func stop_announcing() -> void:
	if _announcer:
		_announcer.close()
	_announcer = null


## 메뉴: 방 찾기 시작
func start_listening() -> void:
	stop_listening()
	if OS.has_feature("web"):
		return
	_listener = PacketPeerUDP.new()
	if _listener.bind(PORT) != OK:
		_listener = null  # 같은 컴퓨터에서 이미 다른 창이 듣고 있으면 실패할 수 있다 (괜찮음)


func stop_listening() -> void:
	if _listener:
		_listener.close()
	_listener = null
	rooms.clear()


func _process(delta: float) -> void:
	if _announcer:
		_announce_timer -= delta
		if _announce_timer <= 0.0:
			_announce_timer = ANNOUNCE_INTERVAL
			var info: Dictionary = _info_provider.call() if _info_provider.is_valid() else {}
			var msg := {"game": MAGIC, "v": VERSION, "id": _room_id, "name": info.get("name", "?"), "players": info.get("players", 1)}
			var packet := JSON.stringify(msg).to_utf8_buffer()
			for target in _broadcast_targets():
				_announcer.set_dest_address(target, PORT)
				_announcer.put_packet(packet)  # 실패해도 무시 (맥은 255.255.255.255가 막혀 있다)

	if _listener:
		var changed := false
		while _listener.get_available_packet_count() > 0:
			var packet := _listener.get_packet()
			var ip := _listener.get_packet_ip()
			var msg: Variant = JSON.parse_string(packet.get_string_from_utf8())
			if msg is Dictionary and msg.get("game") == MAGIC and int(msg.get("v", 0)) == VERSION:
				var room_id := str(msg.get("id", ip))
				if not rooms.has(room_id) or int(rooms[room_id]["players"]) != int(msg.get("players", 1)):
					changed = true
				rooms[room_id] = {"ip": ip, "name": str(msg.get("name", "?")).substr(0, Tuning.NAME_MAX_LENGTH), "players": int(msg.get("players", 1)), "seen": Time.get_ticks_msec()}
		var now := Time.get_ticks_msec()
		for room_id: String in rooms.keys():
			if now - int(rooms[room_id]["seen"]) > ROOM_TIMEOUT * 1000.0:
				rooms.erase(room_id)
				changed = true
		if changed:
			rooms_changed.emit()
