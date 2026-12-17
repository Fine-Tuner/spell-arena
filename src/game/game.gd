extends Node
## 한 판의 게임: 네트워크와 흐름을 담당한다.
##   규칙 = Sim (호스트만 가짐) · 그림 = View · 화면 UI = Hud · 내 입력 = LocalInput
##
##   [클라이언트] ── 매 틱: 내 입력 ───────▶ [호스트] Sim.step() 60Hz
##   [클라이언트] ◀── 30Hz: 스냅샷 + 이벤트 ──
##   클라이언트는 스냅샷을 살짝 과거 시점으로 보간해서 그리기만 한다.
##
## 판정은 항상 호스트 한 곳에서만 → 화면마다 결과가 달라질 일이 없다.
## 호스트도 플레이어이므로, 호스트는 자기 입력을 네트워크 없이 바로 Sim에 넣는다.

const MENU_SCENE := "res://src/ui/menu.tscn"

var _view   ## 화면: WorldView3D (기본) 또는 WorldView2D (--view2d). 같은 함수들을 가진다
@onready var _input: LocalInput = $LocalInput
@onready var _hud: Hud = $HudLayer/Hud

var _roster := {}
var _touch: TouchControls             ## 모바일일 때만 생성

# ── 호스트 전용 ──
var _sim: Sim
var _ready_peers: Array[int] = []        ## 게임 씬 로딩을 마친 클라이언트 (이들에게만 RPC를 보낸다)
var _prev_frame := {}
var _curr_frame := {}
var _outbox: Array[Dictionary] = []      ## 다음 스냅샷과 함께 보낼 이벤트
var _bots: Dictionary[int, BotBrain] = {}   ## 연습용 봇 (id는 음수라 실제 플레이어와 겹치지 않는다)
var _next_bot_id := -1
var _room_update_timer := 0.0                ## 로비의 방 목록에 인원·상태를 알리는 주기

# ── 공통 ──
var _ping_ms := -1                            ## 클라이언트: 방장까지 왕복 시간
var _ping_timer := 0.0
var _leaving := false

# ── 클라이언트 전용 ──
var _buffer := SnapshotBuffer.new()
var _pending_events: Array[Dictionary] = []   ## 화면 시점이 따라잡으면 재생할 이벤트
var _predictor: OwnPredictor = null if DevArgs.has("no-predict") else OwnPredictor.new()   ## 내 캐릭터 즉시 반응
var _latest_phase: int = Tuning.Phase.WARMUP
var _last_snapshot_ms := 0                    ## 마지막으로 방장 스냅샷을 받은 시각 (방장 멈춤 감지)

# ── 테스트용 ──
var _bot_brain: BotBrain = BotBrain.new() if DevArgs.has("bot") else null
var _autostart := DevArgs.has("autostart")   ## 2명이 모이면 바로 경기 시작
var _log_events := DevArgs.has("log-events")   ## 주요 이벤트를 콘솔에 출력
var _last_frame := {}
var _self_trace := DevArgs.has("self-trace")
var _walk_test := DevArgs.has("walk-test")
var _pos_log := DevArgs.has("pos-log")
# ── 연결 기록 (NetLog) ──
var _last_input_ms := {}          ## 방장: {참가자 id: 마지막 입력 받은 시각}
var _joined_ms := {}              ## 방장: {참가자 id: 들어온 시각}
var _stalled := false             ## 참가자: 지금 "방장 응답 없음" 상태인가
var _summary_timer := 10.0
var _quick_fill_timer := -1.0
var _stats := {}                  ## 방장: 이번 경기 기록 (경기가 끝나면 로비로 요약을 보낸다)
var _quick_filled := false     ## 빠른 시작 방: 혼자면 봇을 넣기까지 남은 시간 (-1 = 안 씀)      ## 매 프레임 내 위치·화면 위치를 출력 (웹 QA가 화면 픽셀과 비교)


func _ready() -> void:
	_view = WorldView2D.new() if DevArgs.has("view2d") else WorldView3D.new()
	add_child(_view)
	move_child(_view, 0)  # HUD보다 아래에 그려지게
	_input.view = _view
	_input.move_ordered.connect(_view.show_move_marker)
	_input.start_requested.connect(_on_start_requested)
	_input.leave_requested.connect(_hud.toggle_menu)  # Esc → 메뉴 (바로 나가지 않게)
	_hud.leave_requested.connect(_leave)
	_hud.start_requested.connect(_on_start_requested)
	_hud.add_bot_requested.connect(_add_bot)
	_hud.remove_bot_requested.connect(_remove_bot)
	_hud.bot_level_requested.connect(_cycle_bot_level)
	_hud.rematch_requested.connect(func() -> void: NetLog.add("[game] rematch requested"))
	_hud.invite_requested.connect(_copy_invite)
	_hud.set_bot_level(BotBrain.LEVEL_NAMES[Settings.bot_level])
	_hud.card_requested.connect(_on_card_requested)
	_hud.reroll_requested.connect(_on_reroll_requested)
	_hud.job_requested.connect(_on_job_requested)
	_hud.team_mode_requested.connect(func(on: bool) -> void:
		if multiplayer.is_server():
			_sim.set_team_mode(on))
	if Net.platform == Tuning.Platform.MOBILE:
		_setup_touch()
	NetLog.add("[game] enter: %s, mode=%s, room=%s, platform=%s" % [
		"host" if multiplayer.is_server() else "client", Net.mode(), Online.room_code,
		"mobile" if Net.platform == Tuning.Platform.MOBILE else "pc"])

	if multiplayer.is_server():
		_sim = Sim.new()
		var forced := ["normal", "ice", "abyss", "slime", "redlight", "bouncy", "carousel", "storm", "donut", "pillars", "duel"].find(DevArgs.value("arena"))
		if forced >= 0:   # 개발용: 맵 고정 (대기실 포함)
			_sim.forced_arena = forced
			_sim._set_arena(forced)
		if DevArgs.has("team"):   # 개발용: 처음부터 팀전
			_sim.set_team_mode(true)
		if DevArgs.value("augs") != "":   # 개발용: 경기 시작 때 모두에게 증강 (all 또는 ORBS,TRIPLE)
			for name in DevArgs.value("augs").split(","):
				if name == "all":
					_sim.bonus_augments.assign(Tuning.Aug.values())
				elif Tuning.Aug.has(name.to_upper()):
					_sim.bonus_augments.append(Tuning.Aug[name.to_upper()])
		if DevArgs.value("buff") != "" and Tuning.Buff.has(DevArgs.value("buff").to_upper()):   # 개발용: 상자 내용 고정
			_sim.forced_buff = Tuning.Buff[DevArgs.value("buff").to_upper()]
		if DevArgs.value("crit-chance") != "":  # 개발용: 치명타 확률 강제 (1 = 매번 터짐, 연출 확인용)
			_sim.crit_chance = DevArgs.value("crit-chance").to_float()
		_sim.add_player(multiplayer.get_unique_id(), Net.player_name, Net.platform, Settings.hat, Settings.job)
		multiplayer.peer_disconnected.connect(_on_peer_disconnected)
		for i in DevArgs.value("bots").to_int():
			_add_bot()
		# (개발용 IP 접속일 때만) 같은 와이파이의 메뉴 화면들에 "여기 방 있어요" 알리기
		if Net.mode() == "lan":
			LanDiscovery.start_announcing(func() -> Dictionary:
				return {"name": Net.player_name, "players": _sim.players.size()})
		if DevArgs.has("shop-test"):  # 화면 확인용: 바로 상점 단계로
			_sim.start_match()
			_sim.phase = Tuning.Phase.SHOP
			_sim.phase_time = 60.0
			_sim.players[multiplayer.get_unique_id()].gold = 30
			_sim._deal_offers()
		if DevArgs.has("result-test"):  # 화면 확인용: 바로 경기 결과 화면으로
			_sim.start_match()
			var ids := _sim.players.keys()
			for i in ids.size():
				_sim.players[ids[i]].score = maxi(0, Tuning.WIN_ROUNDS - i)
			_sim.match_winner = ids[0]
			_sim.phase = Tuning.Phase.MATCH_END
			_sim.phase_time = 60.0
			_sim.roster_dirty = true
	else:
		multiplayer.server_disconnected.connect(_leave.bind("방장과 연결이 끊어졌어요."))
		Online.room_closed.connect(_leave.bind("방장이 방을 닫았어요."))
		# 씬 로딩이 끝났다고 호스트에게 알린다. 그 전에 RPC가 오면 받을 노드가 없어서 오류가 난다.
		_client_ready.rpc_id(1, Net.player_name, Net.platform, Settings.hat, Settings.job)
	_setup_test_mode()
	if multiplayer.is_server() and (Net.tutorial or DevArgs.has("tutorial")):
		Net.tutorial = false
		var tutorial := Tutorial.new()
		tutorial.game = self
		add_child(tutorial)
	if multiplayer.is_server() and Online.quick_hosted:
		_quick_fill_timer = Tuning.QUICK_FILL_WAIT
		_hud.announce("상대를 찾는 중... %d초 안에 아무도 없으면 봇과 먼저 시작해요" % roundi(Tuning.QUICK_FILL_WAIT))


func _physics_process(delta: float) -> void:
	_input.sample()
	if _bot_brain:
		_bot_brain.think(_last_frame, multiplayer.get_unique_id(), _roster, _input.state, delta)
	if _walk_test:  # --walk-test: 좌우로 2초씩 왕복 (예측·떨림 확인용)
		_input.state.move_dir = Vector2.RIGHT if fmod(Time.get_ticks_msec() / 2000.0, 2.0) < 1.0 else Vector2.LEFT
	if multiplayer.is_server():
		_host_tick(delta)
	else:
		_ping_timer -= delta
		if _ping_timer <= 0.0:
			_ping_timer = 1.0
			_ping.rpc_id(1, Time.get_ticks_msec())
		_input.state.seq += 1
		if _predictor:
			var acting := _latest_phase == Tuning.Phase.WARMUP or _latest_phase == Tuning.Phase.FIGHT
			_predictor.tick(_input.state, acting)
		_submit_input.rpc_id(1, _input.state.to_array())


func _process(delta: float) -> void:
	_check_frame_gap(delta)
	var frame := _current_frame(delta)
	if frame.is_empty():
		return
	_last_frame = frame
	var me := multiplayer.get_unique_id()
	if _self_trace and frame.get("p", {}).has(me):  # --self-trace: 내 캐릭터 화면 위치를 매 프레임 기록 (떨림 확인용)
		print("[SELF] %.4f %s" % [delta, frame["p"][me]["pos"]])
	_check_host_stall()
	_log_summary(delta, frame)
	if _pos_log and frame.get("p", {}).has(me):
		var e: Dictionary = frame["p"][me]
		var sp: Vector2 = _view.world_to_screen(e["pos"])
		var ms: Vector2 = _view.debug_model_screen(me) if _view.has_method("debug_model_screen") else Vector2(-1, -1)
		print("[POS] %d %.2f %.2f %.1f %.1f %d %d %.2f %.2f %.2f %.2f" % [Time.get_ticks_msec(), e["pos"].x, e["pos"].y, sp.x, sp.y,
			int(e["fl"]), int(frame.get("ph", 0)), _input.state.move_dir.x, _input.state.move_dir.y, ms.x, ms.y])
		var js: Dictionary = frame.get("j", {})
		for jid: int in js:
			if int(js[jid]["o"]) == me:
				var jp: Vector2 = js[jid]["pos"]
				var jsp: Vector2 = _view.world_to_screen(jp)
				print("[PROJ] %d %d %.2f %.2f %.1f %.1f %.4f" % [Time.get_ticks_msec(), jid, jp.x, jp.y, jsp.x, jsp.y, float(js[jid]["a"])])
	_input.observe(frame, me)
	if "show_tags" in _view:   # 상점·결과 화면에서는 이름표를 숨겨 패널에 집중
		_view.show_tags = int(frame.get("ph", 0)) not in [Tuning.Phase.SHOP, Tuning.Phase.MATCH_END]
	_view.render(frame, _roster, me, delta)
	_hud.render(frame, _roster, me, multiplayer.is_server(), _status_line())
	_update_music(frame)
	if _touch:
		var phase: int = frame.get("ph", 0)
		var mine: Dictionary = frame.get("p", {}).get(me, {})
		var alive := (int(mine.get("fl", 0)) & PlayerState.FLAG_ALIVE) != 0
		# 탈락해서 관전 중이면 조작 버튼을 숨긴다 (눌러도 아무 일 없는데 반응하면 헷갈린다)
		var acting := (phase == Tuning.Phase.WARMUP or phase == Tuning.Phase.FIGHT) and alive
		_touch.set_state(frame.get("p", {}).get(me, {}), _roster.get(me, {}).get("sp", {}), acting, _roster.get(me, {}).get("br", {}))


## 배경음악: 전투(카운트다운 포함)는 맵 곡, 나머지(대기실·상점·결과)는 상점 곡.
## 둘만 남거나 아레나가 거의 다 줄면 빨라지고, 무궁화 술래가 지켜볼 때는 음악이 숨을 죽인다
func _update_music(frame: Dictionary) -> void:
	var phase: int = frame.get("ph", 0)
	if phase in [Tuning.Phase.COUNTDOWN, Tuning.Phase.FIGHT, Tuning.Phase.ROUND_END]:
		Bgm.play_arena(int(frame.get("ak", 0)))
	else:
		Bgm.play("shop")
	var alive := 0
	for e: Dictionary in frame.get("p", {}).values():
		if (int(e["fl"]) & PlayerState.FLAG_ALIVE) != 0:
			alive += 1
	var fight := phase == Tuning.Phase.FIGHT
	var small := 1.0 - clampf((float(frame.get("ar", Tuning.ARENA_RADIUS)) - Tuning.ARENA_MIN_RADIUS) / 60.0, 0.0, 1.0)
	Bgm.set_tension(maxf(1.0 if fight and alive == 2 and frame.get("p", {}).size() > 2 else 0.0, small if fight else 0.0))
	var rl: Array = frame.get("rl", [0])
	Bgm.set_duck((0.5 if int(rl[0]) == 1 else (1.0 if int(rl[0]) == 2 else 0.0)) if fight and int(frame.get("ak", 0)) == Tuning.Arena.REDLIGHT else 0.0)


func _setup_touch() -> void:
	_touch = TouchControls.new()
	_touch.input = _input
	_touch.view = _view
	_touch.aim_changed.connect(_view.show_aim)
	$HudLayer.add_child(_touch)
	_hud.set_mobile(true)
	_touch.blockers = _hud.touch_blockers()
	if _view.has_method("set_mobile_camera"):  # 3D 화면만: 폰에서는 확대 + 내 캐릭터 따라가기
		_view.set_mobile_camera(true)
	if not OS.has_feature("mobile"):
		Input.emulate_touch_from_mouse = true  # PC에서 --mobile 테스트: 마우스를 손가락처럼


# ─────────────────────────── 호스트 ───────────────────────────

func _host_tick(delta: float) -> void:
	_sim.set_input(multiplayer.get_unique_id(), _input.state)
	_tick_quick_fill(delta)
	if DevArgs.has("events-soon") and _sim.phase == Tuning.Phase.FIGHT and _sim.fight_time < 0.05:
		_sim._supply_timer = 0.3                       # 개발용: 보급·운석을 바로 보기
		_sim.fight_time = Tuning.METEOR_START - 2.0
	if DevArgs.has("auto-rematch") and _sim.phase == Tuning.Phase.MATCH_END:
		_hud.rematch_pending = true   # 테스트: 결과 화면에서 "한 판 더"를 누른 것처럼
	# 한 판 더: 결과 화면이 끝나 대기실로 돌아오면 바로 시작
	if _hud.rematch_pending and _sim.phase == Tuning.Phase.WARMUP:
		_hud.rematch_pending = false
		NetLog.add("[game] rematch: start next match")
		_sim.start_match()
	if _autostart and _sim.phase == Tuning.Phase.WARMUP:
		_sim.start_match()
	for id: int in _bots:
		_bots[id].think(_curr_frame, id, _roster, _sim.players[id].input, delta)
	var was_shop := _sim.phase == Tuning.Phase.SHOP
	_sim.step(delta)
	if _sim.phase == Tuning.Phase.SHOP and not was_shop:
		_bots_go_shopping()
	_prev_frame = _curr_frame
	_curr_frame = _sim.snapshot()

	for ev in _sim.take_events():
		_play_event(ev)
		_outbox.append(ev)

	if _sim.roster_dirty:
		_sim.roster_dirty = false
		_roster = _sim.roster()
		for peer_id in _ready_peers:
			_receive_roster.rpc_id(peer_id, _roster)

	_room_update_timer -= delta
	if _room_update_timer <= 0.0:
		_room_update_timer = 2.0
		Online.update_room(_sim.players.size() - _bots.size(), _sim.phase != Tuning.Phase.WARMUP)

	if _sim.tick % Tuning.SNAPSHOT_EVERY_TICKS == 0:
		var events := _outbox.duplicate()
		_outbox.clear()
		for peer_id in _ready_peers:
			_receive_snapshot.rpc_id(peer_id, _curr_frame)
			if not events.is_empty():
				_receive_events.rpc_id(peer_id, events)


func _on_peer_disconnected(id: int) -> void:
	var now := Time.get_ticks_msec()
	NetLog.add("[game] player %d left: in room %.0fs, last input %.1fs ago, phase=%s" % [
		id, (now - int(_joined_ms.get(id, now))) / 1000.0,
		(now - int(_last_input_ms.get(id, now))) / 1000.0 if _last_input_ms.has(id) else -1.0,
		_phase_name(_sim.phase)])
	_last_input_ms.erase(id)
	_joined_ms.erase(id)
	_ready_peers.erase(id)
	_sim.remove_player(id)


func _on_start_requested() -> void:
	if multiplayer.is_server():
		_sim.start_match()


func _on_card_requested(index: int) -> void:
	if multiplayer.is_server():
		_sim.buy_card(multiplayer.get_unique_id(), index)
	else:
		_request_card.rpc_id(1, index)


func _on_reroll_requested() -> void:
	if multiplayer.is_server():
		_sim.reroll(multiplayer.get_unique_id())
	else:
		_request_reroll.rpc_id(1)


## 대기실에서 직업 바꾸기 (다음 경기에도 쓰도록 저장)
func _on_job_requested(job: int) -> void:
	Settings.set_job(job)
	if multiplayer.is_server():
		_sim.set_job(multiplayer.get_unique_id(), job)
	else:
		_request_job.rpc_id(1, job)


func _bots_go_shopping() -> void:
	for id: int in _bots:
		_sim.auto_shop(id)


## 연습용 봇 추가 (대기실에서만)
func _add_bot() -> void:
	if not multiplayer.is_server() or _sim.phase != Tuning.Phase.WARMUP or _sim.players.size() >= Tuning.MAX_PLAYERS:
		return
	var id := _next_bot_id
	_next_bot_id -= 1
	_sim.add_player(id, _bot_name(id), Tuning.Platform.BOT, randi() % Look.HAT_PRESETS.size(), randi() % Tuning.JOBS.size())
	_bots[id] = BotBrain.new(0, Settings.bot_level)


## 따라 하기용 허수아비: 생각 없이 가만히 서 있는 상대 (BotBrain 없음). id를 돌려준다
func _add_dummy() -> int:
	var id := _next_bot_id
	_next_bot_id -= 1
	_sim.add_player(id, "허수아비", Tuning.Platform.BOT)
	return id


## 따라 하기 완료 → 메뉴로 (메뉴에 안내 문구)
func _leave_tutorial() -> void:
	_leaving = false
	Net.last_message = "따라 하기 완료! 빠른 시작으로 진짜 상대와 붙어 보세요"
	_leaving = true
	LanDiscovery.stop_announcing()
	Net.leave()
	get_tree().change_scene_to_file(MENU_SCENE)


## 초대 링크: 웹 주소 + ?room=방코드. 이 주소로 열면 메뉴가 그 방으로 바로 들어간다
const INVITE_BASE := "https://fine-tuner.github.io/spell-arena/"


func _copy_invite() -> void:
	var url := "%s?room=%s" % [INVITE_BASE, Online.room_code]
	DisplayServer.clipboard_set(url)
	_hud.show_invite(url)
	NetLog.add("[game] invite link copied: %s" % url)


func _bot_name(id: int) -> String:
	return "봇%d·%s" % [-id, BotBrain.LEVEL_NAMES[Settings.bot_level]]


## 봇 난이도: 쉬움 → 보통 → 어려움 → 쉬움. 이미 있는 봇에도 바로 적용 (이름도 바뀐다)
func _cycle_bot_level() -> void:
	if not multiplayer.is_server():
		return
	Settings.set_bot_level((Settings.bot_level + 1) % BotBrain.LEVEL_NAMES.size())
	_hud.set_bot_level(BotBrain.LEVEL_NAMES[Settings.bot_level])
	for id: int in _bots:
		_bots[id].set_level(Settings.bot_level)
		_sim.players[id].name = _bot_name(id)
	_sim.roster_dirty = true


## 빠른 시작: 사람을 기다리다 아무도 안 오면 봇을 넣고 바로 경기 시작 (빈 방에서 멍하니 기다리지 않게)
## 그사이 사람이 들어오면 봇 없이 그 사람과 시작할 수 있다 (방장이 시작). 나중에 들어온 사람은 다음 라운드부터 참가
func _tick_quick_fill(delta: float) -> void:
	if _quick_fill_timer < 0.0 or _sim.phase != Tuning.Phase.WARMUP:
		return
	var humans := _sim.players.size() - _bots.size()
	if humans >= Tuning.MIN_PLAYERS_TO_START:
		_quick_fill_timer = -1.0   # 사람이 왔다 → 봇 채우기 취소
		return
	_quick_fill_timer -= delta
	if _quick_fill_timer > 0.0:
		return
	_quick_fill_timer = -1.0
	for i in Tuning.QUICK_FILL_BOTS:
		_add_bot()
	_quick_filled = true
	NetLog.add("[game] quick fill: no one came in %.0fs → %d bot(s), start" % [Tuning.QUICK_FILL_WAIT, Tuning.QUICK_FILL_BOTS])
	_hud.announce("봇과 먼저 시작해요! 사람이 들어오면 다음 라운드부터 같이 해요")
	_sim.start_match()


func _remove_bot() -> void:
	if not multiplayer.is_server() or _sim.phase != Tuning.Phase.WARMUP or _bots.is_empty():
		return
	var id: int = _bots.keys().back()
	_bots.erase(id)
	_sim.remove_player(id)


# ─────────────────────────── RPC ───────────────────────────
# @rpc("누가 호출 가능", "내 쪽에서도 실행?", "전송 방식", 채널)
#   reliable           : 반드시 도착 (명단·이벤트처럼 놓치면 안 되는 것)
#   unreliable_ordered : 유실돼도 됨, 순서 뒤집힌 옛 패킷은 버림 (매 틱 보내는 입력·스냅샷)

@rpc("any_peer", "call_remote", "reliable")
func _client_ready(player_name: String, platform: int, look: int = 0, job: int = 0) -> void:
	var id := multiplayer.get_remote_sender_id()
	if not multiplayer.is_server() or _sim.players.has(id):
		return
	if _sim.players.size() >= Tuning.MAX_PLAYERS:
		multiplayer.multiplayer_peer.disconnect_peer(id)
		return
	_ready_peers.append(id)
	_joined_ms[id] = Time.get_ticks_msec()
	NetLog.add("[game] player %d (%s) joined, players=%d" % [id, player_name, _sim.players.size() + 1])
	var safe_platform := Tuning.Platform.MOBILE if platform == Tuning.Platform.MOBILE else Tuning.Platform.PC
	_sim.add_player(id, Net.clean_name(player_name, id), safe_platform, look, job)


## 왕복 시간 재기: 클라이언트 → 방장 → 클라이언트 (연결 방식과 상관없이 동작)
@rpc("any_peer", "call_remote", "unreliable")
func _ping(sent_ms: int) -> void:
	if multiplayer.is_server():
		_pong.rpc_id(multiplayer.get_remote_sender_id(), sent_ms)


@rpc("authority", "call_remote", "unreliable")
func _pong(sent_ms: int) -> void:
	_ping_ms = Time.get_ticks_msec() - sent_ms


@rpc("any_peer", "call_remote", "reliable")
func _request_card(index: int) -> void:
	if multiplayer.is_server():
		_sim.buy_card(multiplayer.get_remote_sender_id(), index)


@rpc("any_peer", "call_remote", "reliable")
func _request_job(job: int) -> void:
	if multiplayer.is_server():
		_sim.set_job(multiplayer.get_remote_sender_id(), job)


@rpc("any_peer", "call_remote", "reliable")
func _request_reroll() -> void:
	if multiplayer.is_server():
		_sim.reroll(multiplayer.get_remote_sender_id())


@rpc("any_peer", "call_remote", "unreliable_ordered", 1)
func _submit_input(data: Array) -> void:
	if multiplayer.is_server():
		_last_input_ms[multiplayer.get_remote_sender_id()] = Time.get_ticks_msec()
		_sim.queue_input(multiplayer.get_remote_sender_id(), PlayerInput.from_array(data))


@rpc("authority", "call_remote", "unreliable_ordered", 2)
func _receive_snapshot(snap: Dictionary) -> void:
	_last_snapshot_ms = Time.get_ticks_msec()
	_buffer.push(snap)
	_latest_phase = snap.get("ph", Tuning.Phase.WARMUP)
	if _predictor:
		_predictor.set_terrain(Terrain.make(int(snap.get("ak", 0)), snap.get("pl", [])))
		var mine: Dictionary = snap.get("p", {}).get(multiplayer.get_unique_id(), {})
		if not mine.is_empty():
			_predictor.reconcile(mine)


@rpc("authority", "call_remote", "reliable")
func _receive_events(events: Array) -> void:
	for ev: Dictionary in events:
		_pending_events.append(ev)


@rpc("authority", "call_remote", "reliable")
func _receive_roster(roster: Dictionary) -> void:
	_roster = roster


# ─────────────────────────── 화면 ───────────────────────────

func _current_frame(delta: float) -> Dictionary:
	if multiplayer.is_server():
		# 호스트는 Sim 상태를 바로 그린다. 틱 사이를 보간해서 144Hz 모니터에서도 부드럽게
		return SnapshotBuffer.lerp_frames(_prev_frame, _curr_frame, Engine.get_physics_interpolation_fraction())
	_buffer.advance(delta)
	# 이벤트는 화면 시점이 그 틱에 도달했을 때 재생 → 연출이 위치와 맞아떨어진다
	while not _pending_events.is_empty() and float(_pending_events[0]["t"]) <= _buffer.render_tick:
		_play_event(_pending_events.pop_front())
	var frame := _buffer.sample()
	if _predictor and _predictor.active:
		frame = _with_predicted_self(frame, delta)
	return frame


## 보간된 화면 상태에서 "내 캐릭터"만 예측 위치로 바꿔 끼운다 (원본 스냅샷은 건드리지 않게 복사)
func _with_predicted_self(frame: Dictionary, delta: float) -> Dictionary:
	var me := multiplayer.get_unique_id()
	var players: Dictionary = frame.get("p", {})
	if not players.has(me):
		return frame
	var out := frame.duplicate()
	var ps := players.duplicate()
	var entry: Dictionary = (ps[me] as Dictionary).duplicate()
	entry["pos"] = _predictor.render_position(delta, Engine.get_physics_interpolation_fraction())
	if _predictor.is_moving():
		entry["f"] = _predictor.facing()
		entry["fl"] = int(entry["fl"]) | PlayerState.FLAG_MOVING
	else:
		entry["fl"] = int(entry["fl"]) & ~PlayerState.FLAG_MOVING
	ps[me] = entry
	out["p"] = ps
	return out


func _play_event(ev: Dictionary) -> void:
	if multiplayer.is_server():
		_record_stats(ev)
	if ev["type"] in ["round_start", "match_end", "match_abort"]:
		NetLog.add("[game] event %s %s" % [ev["type"], ev.get("round", "")])
	if _log_events and ev["type"] in ["round_start", "fight", "round_end", "death", "match_end", "match_abort", "shrink", "buy", "wall_break", "jail_hit", "jail_out"]:
		var info := ev.duplicate()
		info.erase("t")
		print("[EVENT t=%d] %s" % [ev["t"], info])
	_view.play_event(ev)
	_hud.on_event(ev, _roster, multiplayer.get_unique_id())
	Sfx.on_event(ev, multiplayer.get_unique_id())


## 참가자: 방장의 스냅샷이 끊겼는지 본다.
## 방장 기기가 판정을 하므로, 방장이 브라우저 탭을 옮기거나 폰 화면을 끄면 게임 전체가 멈춘다.
## 말없이 멈춰 있지 않도록 안내하고, 너무 오래 끊기면 메뉴로 돌아간다.
func _check_host_stall() -> void:
	if multiplayer.is_server() or _last_snapshot_ms == 0:
		_hud.set_stall(false)
		return
	var silent := (Time.get_ticks_msec() - _last_snapshot_ms) / 1000.0
	_hud.set_stall(silent > Tuning.HOST_STALL_WARN)
	if (silent > Tuning.HOST_STALL_WARN) != _stalled:
		_stalled = silent > Tuning.HOST_STALL_WARN
		NetLog.add("[game] host snapshots %s (silent %.1fs, ping was %dms)" % ["STOPPED" if _stalled else "resumed", silent, _ping_ms])
	if silent > Tuning.HOST_STALL_LEAVE:
		NetLog.add("[game] host silent %.0fs → leave" % silent)
		_leave("방장의 응답이 없어서 방을 나왔어요. (방장이 탭을 옮기거나 화면을 끄면 게임이 멈춰요)")


func _status_line() -> String:
	match Net.mode():
		"online":
			var code := "방 코드 %s" % Online.room_code
			return code if multiplayer.is_server() else "%s · ping %dms" % [code, _ping_ms]
		"lan":
			return "HOST · 내 IP %s" % ", ".join(Net.lan_addresses()) if multiplayer.is_server() else "CLIENT · ping %dms" % _ping_ms
	return "혼자 연습"


func _leave(message: String = "") -> void:
	if _leaving:
		return
	_leaving = true
	get_tree().paused = false   # 혼자 연습 중 메뉴로 멈춰 둔 채 나가는 경우
	NetLog.add("[game] leave game screen: %s" % (message if message != "" else "내가 나가기를 누름"))
	NetLog.unexpected_leave = message != ""
	NetLog.save()
	LanDiscovery.stop_announcing()
	Net.last_message = message
	Net.leave()
	get_tree().change_scene_to_file(MENU_SCENE)


# ─────────────────────────── 테스트 ───────────────────────────

func _setup_test_mode() -> void:
	# --screenshot=경로 [--shot-delay=초]: 화면을 PNG로 저장 (창 모드에서만 의미 있음)
	var shot := DevArgs.value("screenshot")
	if shot != "":
		var delay := DevArgs.value("shot-delay").to_float()
		get_tree().create_timer(delay if delay > 0.0 else 2.0).timeout.connect(_save_screenshot.bind(shot))
	if DevArgs.has("menu-demo"):
		get_tree().create_timer(0.5).timeout.connect(_hud.toggle_menu)
	if DevArgs.has("fx-demo"):
		get_tree().create_timer(1.0).timeout.connect(_fx_demo)
	if DevArgs.has("touch-demo") and _touch:
		get_tree().create_timer(1.0).timeout.connect(_touch_demo)
	if DevArgs.has("touch-qa") and _touch:  # 경기 시작 후 가짜 터치로 이동·조준·떨림을 재서 출력
		var qa := TouchQA.new()
		qa.game = self
		add_child(qa)
	var seconds := DevArgs.value("test-seconds").to_float()
	if seconds <= 0.0:
		return
	var timer := Timer.new()
	timer.wait_time = 1.0
	timer.timeout.connect(_print_test_state)
	add_child(timer)
	timer.start()
	get_tree().create_timer(seconds).timeout.connect(get_tree().quit)


## --fx-demo: 모든 연출을 한 번에 터뜨린다 (스크린샷으로 효과 확인)
func _fx_demo() -> void:
	var c := Tuning.ARENA_CENTER
	var me := multiplayer.get_unique_id()
	# 방장이면 실제 투사체도 쏜다 (화염구 → 유도탄 → 번개): 날아가는 모습·꼬리 확인용
	if multiplayer.is_server() and _sim.players.has(me):
		var p: PlayerState = _sim.players[me]
		for spell: int in [Tuning.Spell.FIREBALL, Tuning.Spell.HOMING, Tuning.Spell.LIGHTNING]:
			p.spells[spell] = 1
		var aim := p.position + Vector2(160, 40)
		_input.cast(Tuning.Spell.FIREBALL, aim)
		get_tree().create_timer(0.3).timeout.connect(func() -> void: _input.cast(Tuning.Spell.HOMING, aim + Vector2(0, -60)))
		get_tree().create_timer(0.6).timeout.connect(func() -> void: _input.cast(Tuning.Spell.LIGHTNING, aim + Vector2(-40, 60)))
	_view.play_event({"type": "hit", "id": me, "by": 0, "pos": c + Vector2(-90, -40), "dir": Vector2.RIGHT, "spell": Tuning.Spell.FIREBALL})
	_view.play_event({"type": "hit", "id": 0, "by": me, "pos": c + Vector2(-25, 15), "dir": Vector2.LEFT, "dmg": 12.0, "spell": Tuning.Spell.FIREBALL, "crit": true})
	_view.play_event({"type": "clash", "pos": c + Vector2(0, -70)})
	_view.play_event({"type": "lightning", "from": c + Vector2(-130, 50), "to": c + Vector2(-30, 70)})
	_view.play_event({"type": "blink", "from": c + Vector2(50, 50), "to": c + Vector2(110, 20)})
	_view.play_event({"type": "reflect", "pos": c + Vector2(90, -60)})
	_view.play_event({"type": "death", "id": me, "pos": c + Vector2(185, 30), "lava": true})
	_view.play_event({"type": "shrink", "radius": Tuning.ARENA_RADIUS - Tuning.SHRINK_STEP})


## --touch-demo: 가짜 터치(조이스틱 + 화염구 버튼 끌기)를 넣어서 모바일 조작을 화면으로 확인
func _touch_demo() -> void:
	var xf := get_viewport().get_final_transform()
	var stick: Vector2 = _touch.stick_center()
	_fake_touch(0, xf * stick, true)
	_fake_drag(0, xf * (stick + Vector2(18, -12)))
	var btn: Vector2 = _touch.buttons()[Tuning.Spell.FIREBALL][0]
	_fake_touch(1, xf * btn, true)
	_fake_drag(1, xf * (btn + Vector2(-30, -22)))


func _fake_touch(index: int, pos: Vector2, pressed: bool) -> void:
	var ev := InputEventScreenTouch.new()
	ev.index = index
	ev.position = pos
	ev.pressed = pressed
	Input.parse_input_event(ev)


func _fake_drag(index: int, pos: Vector2) -> void:
	var ev := InputEventScreenDrag.new()
	ev.index = index
	ev.position = pos
	Input.parse_input_event(ev)


func _save_screenshot(path: String) -> void:
	var err := get_viewport().get_texture().get_image().save_png(path)
	print("[SHOT] %s (%s)" % [path, error_string(err)])


func _print_test_state() -> void:
	var role := "host" if multiplayer.is_server() else "client"
	var frame := _current_frame(0.0)
	var summary := PackedStringArray()
	for id: int in frame.get("p", {}):
		var p: Dictionary = frame["p"][id]
		summary.append("%s%s hp=%d" % [_roster.get(id, {}).get("name", id), (p["pos"] as Vector2).round(), roundi(p.get("hp", 0))])
	print("[TEST %s] phase=%s proj=%d | %s" % [role, frame.get("ph"), frame.get("j", {}).size(), " | ".join(summary)])


# ─────────────────────────── 연결 기록 ───────────────────────────

## 10초마다 한 줄 요약: 방장은 참가자별 마지막 입력, 참가자는 ping·마지막 스냅샷
func _log_summary(delta: float, frame: Dictionary) -> void:
	_summary_timer -= delta
	if _summary_timer > 0.0:
		return
	_summary_timer = 10.0
	var now := Time.get_ticks_msec()
	var phase := _phase_name(int(frame.get("ph", 0)))
	if multiplayer.is_server():
		var parts := PackedStringArray()
		for id: int in _ready_peers:
			parts.append("%d: input %.1fs ago" % [id, (now - int(_last_input_ms.get(id, now))) / 1000.0])
		NetLog.add("[game] summary host phase=%s players=%d | %s" % [phase, _sim.players.size(), ", ".join(parts) if not parts.is_empty() else "no remote players"])
	else:
		NetLog.add("[game] summary client phase=%s ping=%dms last snapshot %.1fs ago" % [phase, _ping_ms, (now - _last_snapshot_ms) / 1000.0])


static func _phase_name(phase: int) -> String:
	var names := ["warmup", "countdown", "fight", "round_end", "shop", "match_end"]
	return names[phase] if phase >= 0 and phase < names.size() else str(phase)


# ─────────────────────────── 방장 멈춤 감지 ───────────────────────────

const FRAME_GAP_WARN := 1.5   ## 한 프레임이 이보다 오래 걸렸다 = 탭이 숨겨졌거나 화면이 꺼졌다가 돌아옴

## 웹·폰은 탭을 옮기거나 화면을 끄면 게임이 통째로 멈춘다. 방장이면 그동안 모두의 게임이 멈춘 것이라
## 돌아왔을 때 알려 주고 기록에 남긴다 (누가 튕겼을 때 원인 찾기용)
func _check_frame_gap(delta: float) -> void:
	if delta < FRAME_GAP_WARN:
		return
	NetLog.add("[game] frame gap %.1fs (tab hidden / screen off?) role=%s" % [delta, "host" if multiplayer.is_server() else "client"])
	if multiplayer.is_server() and Net.mode() == "online":
		_hud.announce("잠깐 멈췄어요 (%.0f초) · 방장은 화면을 켜 두세요" % delta)


# ─────────────────────────── 경기 기록 (밸런스 조정용) ───────────────────────────

## 방장만: 이벤트로 이번 경기 기록을 모으고, 경기가 끝나면 요약을 로비로 보낸다
func _record_stats(ev: Dictionary) -> void:
	match ev["type"]:
		"round_start":
			if int(ev.get("round", 0)) == 1:
				_stats = {"start_tick": _sim.tick, "rounds": 0, "hits": {}, "crits": 0, "lava": 0, "other": 0}
		"round_end":
			if not _stats.is_empty():
				_stats["rounds"] += 1
		"hit":
			if not _stats.is_empty() and int(_sim.phase) == Tuning.Phase.FIGHT:
				var k := str(int(ev.get("spell", 0)))
				_stats["hits"][k] = int(_stats["hits"].get(k, 0)) + 1
				if ev.get("crit", false):
					_stats["crits"] += 1
		"death":
			if not _stats.is_empty():
				_stats["lava" if ev.get("lava", true) else "other"] += 1
		"match_end":
			if not _stats.is_empty():
				_send_stats(int(ev.get("winner", 0)))


func _send_stats(winner: int) -> void:
	var players := []
	for id: int in _sim.players:
		var p: PlayerState = _sim.players[id]
		players.append({"pf": p.platform, "bot": _bots.has(id), "sc": p.score, "win": id == winner,
			"sp": p.spells.duplicate(), "br": p.branches.duplicate(), "lk": p.look})
	var summary := {
		"v": 1, "mode": Net.mode(), "quick_fill": _quick_filled,
		"secs": roundi(float(_sim.tick - int(_stats["start_tick"])) / Tuning.TICK_RATE),
		"rounds": _stats["rounds"], "hits": _stats["hits"], "crits": _stats["crits"],
		"lava": _stats["lava"], "other": _stats["other"], "players": players,
		"bot_level": Settings.bot_level if not _bots.is_empty() else -1,
	}
	NetLog.add("[game] match stats: %ds, %d rounds, players=%d" % [summary["secs"], summary["rounds"], players.size()])
	if DevArgs.has("print-stats"):
		print("[STATS] " + JSON.stringify(summary))
	if not DevArgs.has("no-stats"):
		Online.report_stats(summary)
	_stats = {}
