class_name PlayerState
extends RefCounted
## 호스트가 계산하는 플레이어 한 명의 상태.
## 클라이언트는 이걸 직접 계산하지 않고, 결과만 스냅샷으로 받는다.

const FLAG_ALIVE := 1
const FLAG_MOVING := 2

var id: int
var slot: int                  ## 0..MAX_PLAYERS-1, 색깔 결정
var name: String
var platform: int              ## Tuning.Platform
var position := Vector2.ZERO
var facing := 0.0              ## 바라보는 방향 (라디안, Vector2.angle() 기준)
var alive := true
var moving := false
var warp := 0                  ## 순간이동·리스폰할 때마다 1 증가 → 클라이언트가 보간하지 않고 바로 옮김
var input := PlayerInput.new()

var _done_target_seq := 0      ## 이미 도착했거나 취소된 우클릭 명령 번호
var _done_cast_seq := 0        ## 이미 처리한 스킬 요청 번호


func _init(p_id: int, p_slot: int, p_name: String, p_platform: int) -> void:
	id = p_id
	slot = p_slot
	name = p_name
	platform = p_platform


func respawn(at: Vector2) -> void:
	position = at
	alive = true
	facing = (Tuning.ARENA_CENTER - at).angle()
	warp += 1
	cancel_orders()


## 지금까지 받은 이동/스킬 명령을 모두 처리한 것으로 친다 (라운드 시작 때 묵은 명령 방지)
func cancel_orders() -> void:
	_done_target_seq = input.target_seq
	_done_cast_seq = input.cast_seq


func step_movement(dt: float) -> void:
	var walk := _walk_velocity(dt)
	position += walk * dt
	var r := Tuning.PLAYER_RADIUS
	position = position.clamp(Vector2(r, r), Tuning.WORLD_SIZE - Vector2(r, r))
	moving = walk.length_squared() > 1.0
	if moving:
		facing = walk.angle()


func flags() -> int:
	var f := 0
	if alive:
		f |= FLAG_ALIVE
	if moving:
		f |= FLAG_MOVING
	return f


func _walk_velocity(dt: float) -> Vector2:
	# 1) 키보드 입력이 우선. 진행 중이던 우클릭 이동은 취소한다
	if input.move_dir != Vector2.ZERO:
		_done_target_seq = input.target_seq
		return input.move_dir * Tuning.PLAYER_SPEED

	# 2) 아직 도착하지 않은 우클릭 명령이 있으면 그쪽으로
	if input.target_seq > _done_target_seq:
		var to_target := input.target - position
		if to_target.length() <= Tuning.PLAYER_SPEED * dt:
			_done_target_seq = input.target_seq
			return to_target / dt  # 이번 틱에 딱 맞춰 도착 (지나쳐서 떨리는 것 방지)
		return to_target.normalized() * Tuning.PLAYER_SPEED

	return Vector2.ZERO
