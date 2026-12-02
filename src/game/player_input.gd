class_name PlayerInput
extends RefCounted
## 한 플레이어의 한 틱 입력. 클라이언트 → 호스트로 매 틱 전송된다.
##
## 입력을 "이벤트"(우클릭했다!)가 아니라 "상태"(목표 지점은 여기, 명령 번호는 3)로 보낸다.
## 패킷 하나가 유실돼도 다음 패킷에 같은 정보가 들어 있어서 저절로 복구된다.
## 스킬도 같은 방식: 누를 때마다 cast_seq가 1 증가하고, 호스트는 처음 보는 번호일 때만 시전한다.

var move_dir := Vector2.ZERO   ## WASD/조이스틱 방향 (길이 ≤ 1). ZERO면 키보드 이동 없음
var target := Vector2.ZERO     ## 우클릭 이동 목표 지점 (월드 좌표)
var target_seq := 0            ## 우클릭할 때마다 1 증가
var aim := Vector2.ZERO        ## 마우스가 가리키는 월드 좌표
var cast_spell := 0            ## 마지막으로 누른 스킬 (Tuning.Spell)
var cast_seq := 0              ## 스킬 키를 누를 때마다 1 증가
var cast_aim := Vector2.ZERO   ## 스킬을 누른 순간의 조준 지점
var seq := 0                   ## 입력 번호 (클라이언트가 매 틱 1 증가). 호스트가 "몇 번 입력까지 반영했는지" 알려줘서 예측 보정에 쓴다


func to_array() -> Array:
	return [move_dir, target, target_seq, aim, cast_spell, cast_seq, cast_aim, seq]


func copy() -> PlayerInput:
	return PlayerInput.from_array(to_array())


static func from_array(data: Array) -> PlayerInput:
	var input := PlayerInput.new()
	var valid := data.size() == 8 \
		and data[0] is Vector2 and data[1] is Vector2 and data[2] is int \
		and data[3] is Vector2 and data[4] is int and data[5] is int and data[6] is Vector2 \
		and data[7] is int
	if not valid:
		return input  # 이상한 패킷은 빈 입력으로 취급
	# 클라이언트가 보낸 값은 믿지 않는다: 길이를 1로 제한해서 속도 조작을 막는다
	input.move_dir = (data[0] as Vector2).limit_length(1.0)
	input.target = data[1]
	input.target_seq = data[2]
	input.aim = data[3]
	input.cast_spell = data[4]
	input.cast_seq = data[5]
	input.cast_aim = data[6]
	input.seq = data[7]
	return input
