class_name PlayerState
extends RefCounted
## 호스트가 계산하는 플레이어 한 명의 상태.
## 클라이언트는 이걸 직접 계산하지 않고, 결과(위치)만 스냅샷으로 받는다.

var id: int
var slot: int                  ## 0..MAX_PLAYERS-1, 색깔·스폰 위치 결정
var position: Vector2
var prev_position: Vector2     ## 직전 틱 위치 (호스트 화면을 부드럽게 그리는 용도)
var input := PlayerInput.new()

var _done_target_seq := 0      ## 이미 도착했거나 취소된 우클릭 명령 번호


func _init(p_id: int, p_slot: int, p_position: Vector2) -> void:
	id = p_id
	slot = p_slot
	position = p_position
	prev_position = p_position


func step(dt: float) -> void:
	prev_position = position
	position += _walk_velocity(dt) * dt
	position = position.clamp(Vector2.ZERO, Tuning.WORLD_SIZE)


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
