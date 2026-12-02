extends Node2D
## 한 판의 게임. 호스트와 클라이언트가 같은 씬을 쓰지만 역할이 다르다.
##
##   [클라이언트] ──── 매 틱: 내 입력 ────▶ [호스트]
##                                           모두의 입력으로 60Hz 시뮬레이션
##   [클라이언트] ◀── 초당 30번: 스냅샷 ───  (모든 플레이어 위치)
##   받은 스냅샷을 살짝 과거 시점으로 보간해서 "그리기만" 한다.
##
## 판정은 항상 호스트 한 곳에서만 → 화면마다 결과가 달라질 일이 없다.
## 호스트도 플레이어이므로, 호스트는 자기 입력을 네트워크 없이 바로 넣는다.

const MENU_SCENE := "res://src/ui/menu.tscn"

@onready var _players_root: Node2D = $Players
@onready var _effects_root: Node2D = $Effects
@onready var _hud: Label = $HUD/Info

var _input := PlayerInput.new()            ## 내 입력 (매 틱 갱신)
var _views: Dictionary[int, PlayerView] = {}
var _roster: Dictionary = {}               ## {peer_id: slot}. 호스트가 관리하고 모두에게 공유

# ── 호스트 전용 ──
var _states: Dictionary[int, PlayerState] = {}
var _ready_peers: Array[int] = []          ## 게임 씬 로딩을 마친 클라이언트 (이들에게만 RPC를 보낸다)
var _tick := 0

# ── 클라이언트 전용 ──
var _snapshots := SnapshotBuffer.new()

# ── 테스트용 ──
var _bot := DevArgs.has("bot")


func _ready() -> void:
	if multiplayer.is_server():
		multiplayer.peer_disconnected.connect(_on_peer_disconnected)
		_add_player(multiplayer.get_unique_id())
	else:
		multiplayer.server_disconnected.connect(_leave.bind("호스트와 연결이 끊어졌어요."))
		# 씬 로딩이 끝났다고 호스트에게 알린다. 그 전에 RPC가 오면 받을 노드가 없어서 오류가 난다.
		_client_ready.rpc_id(1)
	_setup_test_mode()


func _physics_process(delta: float) -> void:
	_sample_input()
	if multiplayer.is_server():
		_server_tick(delta)
	else:
		_submit_input.rpc_id(1, _input.to_array())


func _process(delta: float) -> void:
	var positions := _current_positions(delta)
	var me := multiplayer.get_unique_id()
	for id: int in positions:
		var view: PlayerView = _views.get(id)
		if view == null:
			continue
		view.position = positions[id]
		view.visible = true
		if id == me:
			view.aim_dir = (get_global_mouse_position() - view.position).normalized()
	_update_hud()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("move_to"):
		_input.target = get_global_mouse_position()
		_input.target_seq += 1
		var marker := MoveMarker.new()
		marker.position = _input.target
		_effects_root.add_child(marker)
	elif event.is_action_pressed("ui_cancel"):
		_leave()


# ─────────────────────────── 입력 ───────────────────────────

func _sample_input() -> void:
	_input.move_dir = Input.get_vector("move_left", "move_right", "move_up", "move_down")
	_input.aim = get_global_mouse_position()
	if _bot:
		_input.move_dir = Vector2.LEFT if multiplayer.is_server() else Vector2.RIGHT


# ─────────────────────────── 호스트 ───────────────────────────

func _server_tick(delta: float) -> void:
	var me: PlayerState = _states.get(multiplayer.get_unique_id())
	if me:
		me.input = _input
	for state: PlayerState in _states.values():
		state.step(delta)
	_tick += 1
	if _tick % Tuning.SNAPSHOT_EVERY_TICKS == 0:
		_send_snapshot()


func _send_snapshot() -> void:
	var positions := {}
	for id: int in _states:
		positions[id] = _states[id].position
	for peer_id in _ready_peers:
		_receive_snapshot.rpc_id(peer_id, _tick, positions)


func _add_player(id: int) -> void:
	var slot := _free_slot()
	var angle := TAU * slot / Tuning.MAX_PLAYERS
	var spawn := Tuning.ARENA_CENTER + Vector2.from_angle(angle) * Tuning.ARENA_RADIUS * 0.6
	_states[id] = PlayerState.new(id, slot, spawn)
	_roster[id] = slot
	_broadcast_roster()


func _on_peer_disconnected(id: int) -> void:
	_ready_peers.erase(id)
	if _states.erase(id):
		_roster.erase(id)
		_broadcast_roster()


func _broadcast_roster() -> void:
	_apply_roster(_roster)
	for peer_id in _ready_peers:
		_receive_roster.rpc_id(peer_id, _roster)


func _free_slot() -> int:
	var used := _roster.values()
	for slot in Tuning.MAX_PLAYERS:
		if not used.has(slot):
			return slot
	return 0


# ─────────────────────────── RPC ───────────────────────────
# @rpc("누가 호출 가능", "내 쪽에서도 실행?", "전송 방식", 채널)
#   reliable           : 반드시 도착 (명단처럼 놓치면 안 되는 것)
#   unreliable_ordered : 유실돼도 됨, 순서 뒤집힌 옛 패킷은 버림 (매 틱 보내는 입력·위치)

@rpc("any_peer", "call_remote", "reliable")
func _client_ready() -> void:
	var id := multiplayer.get_remote_sender_id()
	if not multiplayer.is_server() or _states.has(id):
		return
	_ready_peers.append(id)
	_add_player(id)


@rpc("any_peer", "call_remote", "unreliable_ordered", 1)
func _submit_input(data: Array) -> void:
	if not multiplayer.is_server():
		return
	var state: PlayerState = _states.get(multiplayer.get_remote_sender_id())
	if state:
		state.input = PlayerInput.from_array(data)


@rpc("authority", "call_remote", "unreliable_ordered", 2)
func _receive_snapshot(tick: int, positions: Dictionary) -> void:
	_snapshots.push(tick, positions)


@rpc("authority", "call_remote", "reliable")
func _receive_roster(roster: Dictionary) -> void:
	_apply_roster(roster)


# ─────────────────────────── 그리기 ───────────────────────────

func _apply_roster(roster: Dictionary) -> void:
	_roster = roster.duplicate()
	var me := multiplayer.get_unique_id()
	for id: int in _roster:
		if not _views.has(id):
			var view := PlayerView.new()
			view.slot = _roster[id]
			view.is_local = id == me
			view.visible = false  # 첫 위치를 받기 전까지 숨김
			_players_root.add_child(view)
			_views[id] = view
	for id: int in _views.keys():
		if not _roster.has(id):
			_views[id].queue_free()
			_views.erase(id)


func _current_positions(delta: float) -> Dictionary:
	if multiplayer.is_server():
		# 호스트는 자기 상태를 바로 그린다. 틱 사이를 보간해서 144Hz 모니터에서도 부드럽게
		var f := Engine.get_physics_interpolation_fraction()
		var out := {}
		for id: int in _states:
			var s: PlayerState = _states[id]
			out[id] = s.prev_position.lerp(s.position, f)
		return out
	_snapshots.advance(delta)
	return _snapshots.sample()


func _update_hud() -> void:
	var first_line: String
	if multiplayer.is_server():
		first_line = "HOST · %d명 · 내 IP %s" % [_views.size(), ", ".join(Net.lan_addresses())]
	else:
		first_line = "CLIENT · %d명 · ping %dms" % [_views.size(), Net.ping_ms()]
	_hud.text = first_line + "\n이동: WASD 또는 우클릭 · 나가기: Esc"


func _leave(message: String = "") -> void:
	Net.last_message = message
	Net.leave()
	get_tree().change_scene_to_file(MENU_SCENE)


# ─────────────────────────── 테스트 ───────────────────────────

func _setup_test_mode() -> void:
	var seconds := DevArgs.value("test-seconds").to_float()
	if seconds <= 0.0:
		return
	var timer := Timer.new()
	timer.wait_time = 1.0
	timer.timeout.connect(_print_test_state)
	add_child(timer)
	timer.start()
	get_tree().create_timer(seconds).timeout.connect(get_tree().quit)


func _print_test_state() -> void:
	var role := "host" if multiplayer.is_server() else "client"
	var rounded := {}
	var positions := _current_positions(0.0)
	for id: int in positions:
		rounded[id] = (positions[id] as Vector2).round()
	print("[TEST %s id=%d] players=%s" % [role, multiplayer.get_unique_id(), rounded])
