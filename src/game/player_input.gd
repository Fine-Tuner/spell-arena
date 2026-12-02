class_name PlayerInput
extends RefCounted
## 한 플레이어의 한 틱 입력. 클라이언트 → 호스트로 매 틱 전송된다.
##
## 입력을 "이벤트"(우클릭했다!)가 아니라 "상태"(지금 목표 지점은 여기, 명령 번호는 3)로 보낸다.
## 패킷 하나가 유실돼도 다음 패킷에 같은 정보가 들어 있어서 저절로 복구된다.

var move_dir := Vector2.ZERO   ## WASD 방향 (길이 ≤ 1). ZERO면 키보드 이동 없음
var target := Vector2.ZERO     ## 우클릭 이동 목표 지점
var target_seq := 0            ## 우클릭할 때마다 1 증가 → 호스트가 "새 명령"인지 구분
var aim := Vector2.ZERO        ## 마우스 위치 (스킬 조준용, 아직 미사용)


func to_array() -> Array:
	return [move_dir, target, target_seq, aim]


static func from_array(data: Array) -> PlayerInput:
	var input := PlayerInput.new()
	var valid := data.size() == 4 \
		and data[0] is Vector2 and data[1] is Vector2 \
		and data[2] is int and data[3] is Vector2
	if not valid:
		return input  # 이상한 패킷은 빈 입력으로 취급
	# 클라이언트가 보낸 값은 믿지 않는다: 길이를 1로 제한해서 속도 조작을 막는다
	input.move_dir = (data[0] as Vector2).limit_length(1.0)
	input.target = data[1]
	input.target_seq = data[2]
	input.aim = data[3]
	return input
