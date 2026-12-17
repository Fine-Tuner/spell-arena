class_name OwnPredictor
extends RefCounted
## 클라이언트 전용: "내 캐릭터"의 움직임을 미리 계산해서 바로 화면에 보여준다 (client-side prediction).
##
## 왜? 그냥 두면 내 입력이 호스트에 갔다가 결과가 돌아와야 화면이 움직인다 (보간 지연 포함 ≈ 0.08초).
## 그래서 호스트와 "똑같은 이동 코드(PlayerState.step_movement)"로 내 쪽에서 먼저 움직여 둔다.
##
## 호스트 결과가 오면(스냅샷) 보정한다:
##   1) 호스트가 "몇 번 입력까지 반영했는지(is)"와 그때의 위치·넉백 속도를 알려준다
##   2) 내 캐릭터를 그 상태로 되돌린 뒤
##   3) 그 이후에 내가 보낸 입력들을 다시 적용(replay)해서 "지금"의 예측 위치를 다시 구한다
## 넉백·다른 플레이어에게 밀림처럼 내가 모르는 일은 이 보정으로 따라잡는다.
## 보정으로 위치가 튀면 어색하니, 화면에 그리는 위치는 차이를 짧게 녹여서(visual_offset) 이어 붙인다.

const HISTORY_LIMIT := 120          ## 약 2초 분량 입력 기록
const SMOOTHING := 14.0             ## 보정 차이를 녹이는 속도 (클수록 빨리 따라붙음)
const SNAP_DISTANCE := 40.0         ## 이보다 크게 어긋나면 녹이지 않고 바로 맞춘다

var active := false                 ## 예측 중인가 (살아 있고 스냅샷을 받은 뒤)

var _ghost := PlayerState.new(0, 0, "", 0)   ## 내 캐릭터의 "예측용 복제"
var _history: Array[Dictionary] = []          ## [{seq, input, can_act}]
var _visual_offset := Vector2.ZERO
var _prev_position := Vector2.ZERO   ## 직전 틱의 예측 위치. 화면 주사율이 60Hz보다 높으면 두 틱 사이를 보간해서 그린다
var _last_server_seq := -1
var _last_warp := -1
var _latest_input := PlayerInput.new()
var _dt := 1.0 / Tuning.TICK_RATE


## 매 물리 틱: 방금 보낸 입력으로 한 걸음 미리 움직인다
func tick(input: PlayerInput, can_act: bool) -> void:
	var snapshot_input := input.copy()
	_latest_input = snapshot_input
	if not active:
		return
	_history.append({"seq": snapshot_input.seq, "input": snapshot_input, "can_act": can_act})
	if _history.size() > HISTORY_LIMIT:
		_history.pop_front()
	_ghost.input = snapshot_input
	_prev_position = _ghost.position
	_ghost.step_movement(_dt, can_act)


## 이번 라운드 지형 (빙판·끈적이 위에서도 호스트와 똑같이 움직이게). 스냅샷의 ak·pl로 만든다
func set_terrain(terrain: Dictionary) -> void:
	_ghost.terrain = terrain


## 호스트가 알려 준 "움직임에 영향을 주는 상태"를 그대로 옮긴다 (빙판 속도, 끈적이, 강화)
func _copy_motion_state(entry: Dictionary) -> void:
	_ghost.knock_velocity = entry.get("kv", Vector2.ZERO)
	_ghost.walk_velocity = entry.get("wv", Vector2.ZERO)
	_ghost.stuck_time = entry.get("sk", 0.0)
	_ghost.stick_cooldown = entry.get("sd", 0.0)
	_ghost.in_slime = entry.get("sl", false)
	_ghost.buff = entry.get("bf", Tuning.Buff.NONE)
	_ghost.buff_time = entry.get("bt", 0.0)
	_ghost.speed_override = entry.get("ms", 1.0)
	_ghost.wind = entry.get("wd", Vector2.ZERO)
	_ghost.frozen_time = entry.get("fz", 0.0)
	_ghost.jailed = entry.get("jl", false)
	_ghost.jail_pos = entry.get("jp", Vector2.ZERO)
	_ghost.in_lava = (int(entry.get("fl", 0)) & PlayerState.FLAG_LAVA) != 0   # 용암 위 걷기 조작 (호스트와 같게)


## 호스트 스냅샷(가장 최신, 보간 전)의 내 항목으로 보정
func reconcile(entry: Dictionary) -> void:
	var alive := (int(entry.get("fl", 0)) & PlayerState.FLAG_ALIVE) != 0
	var server_pos: Vector2 = entry["pos"]
	var warp: int = entry.get("w", 0)
	if not alive:
		active = false
		_history.clear()
		return
	# 처음이거나, 순간이동·리스폰(warp 변화)이면 그냥 그 자리로
	if not active or warp != _last_warp:
		_reset_to(entry)
		_last_warp = warp
		active = true
		return
	var server_seq: int = entry.get("is", 0)
	if server_seq <= _last_server_seq:
		return
	_last_server_seq = server_seq

	# 호스트가 반영한 입력까지는 기록에서 지운다
	while not _history.is_empty() and int(_history[0]["seq"]) <= server_seq:
		_history.pop_front()

	var before := _ghost.position
	_ghost.position = server_pos
	_copy_motion_state(entry)
	for h in _history:   # 아직 호스트가 반영 안 한 입력들을 다시 적용
		_ghost.input = h["input"]
		_ghost.step_movement(_dt, h["can_act"])
	var jump := before - _ghost.position
	if jump.length() > SNAP_DISTANCE:
		_visual_offset = Vector2.ZERO
		_prev_position = _ghost.position
	else:
		_visual_offset += jump
		_prev_position -= jump   # 보간 시작점도 같이 옮겨야 화면 위치가 이어진다


## 화면에 그릴 내 위치 (보정 차이는 서서히 녹인다)
func render_position(delta: float, fraction: float = 1.0) -> Vector2:
	_visual_offset *= exp(-delta * SMOOTHING)
	return _prev_position.lerp(_ghost.position, fraction) + _visual_offset


func is_moving() -> bool:
	return _ghost.moving


func facing() -> float:
	return _ghost.facing


func _reset_to(entry: Dictionary) -> void:
	_ghost.position = entry["pos"]
	_prev_position = _ghost.position
	_copy_motion_state(entry)
	_ghost.facing = entry.get("f", 0.0)
	_ghost.input = _latest_input
	_ghost.cancel_orders()   # 호스트도 리스폰·순간이동 때 진행 중이던 명령을 취소한다
	_history.clear()
	_visual_offset = Vector2.ZERO
	_last_server_seq = entry.get("is", 0)
