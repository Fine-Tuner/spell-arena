class_name WizardModel
extends Node3D
## 마법사 한 명의 3D 모델. 기본 도형(원뿔·구·원기둥)을 조합해서 만든다.
## 나중에 진짜 3D 모델로 바꿔도 update_state()/hit()/cast_pop() 함수만 유지하면 된다.
##
## 모델의 "앞"은 +Z 방향 (눈이 붙은 쪽). 바라보는 방향으로 Y축 회전시킨다.
## 움직임은 전부 코드로 만든 절차적 애니메이션: 걷기 출렁임, 시전 때 지팡이 들기, 맞으면 번쩍 + 뒤로 젖혀짐.

const SKIN := Color("#f2c9a0")
const WOOD := Color("#6b4a2f")
const EYE := Color("#1a1420")
const BELT := Color("#3a2a1e")

var color := Color.WHITE

var _body: Node3D              ## 출렁임·기울기를 주는 축
var _staff: Node3D
var _orb: MeshInstance3D
var _shield: MeshInstance3D
var _materials: Array[ShaderMaterial] = []

var _anim_t := 0.0
var _flash := 0.0
var _squash := 0.0             ## 시전·피격 때 찌그러졌다가 돌아오는 정도
var _lean := Vector3.ZERO      ## 넉백 방향으로 젖혀지는 기울기 (월드 방향)
var _was_casting := false
var _freeze := 0.0             ## 히트스톱: 맞은 순간 잠깐 멈칫하며 떨린다
var _step_timer := 0.0

## 걸을 때 발밑 먼지를 낼 타이밍이면 true (View가 확인해서 먼지를 뿌린다)
var wants_step_dust := false
## 사망 연출 남은 시간 (0보다 크면 죽었어도 잠깐 보인다)
var dying := 0.0

const DEATH_TIME := 0.6
var _dying_in_lava := true


func _init(p_color: Color) -> void:
	color = p_color


func _ready() -> void:
	_body = Node3D.new()
	add_child(_body)
	var robe := color
	var dark := color.darkened(0.35)

	# 머리가 큰 2등신 비율 → 작은 화면에서도 읽힌다
	_part(_body, MeshKit.cylinder(0.15, 0.28, 0.55), Vector3(0, 0.275, 0), robe)      # 로브
	_part(_body, MeshKit.cylinder(0.29, 0.3, 0.06), Vector3(0, 0.03, 0), dark)         # 로브 밑단
	_part(_body, MeshKit.cylinder(0.17, 0.185, 0.05), Vector3(0, 0.36, 0), BELT)      # 허리띠
	_part(_body, MeshKit.sphere(0.24), Vector3(0, 0.74, 0), SKIN)                     # 머리
	_part(_body, MeshKit.box(Vector3(0.06, 0.09, 0.04)), Vector3(-0.085, 0.75, 0.215), EYE, false)  # 눈
	_part(_body, MeshKit.box(Vector3(0.06, 0.09, 0.04)), Vector3(0.085, 0.75, 0.215), EYE, false)
	_part(_body, MeshKit.cylinder(0.27, 0.27, 0.04, 14), Vector3(0, 0.92, -0.02), dark)  # 모자 챙
	var hat := _part(_body, MeshKit.cylinder(0.0, 0.2, 0.48), Vector3(0, 1.15, -0.06), dark)  # 모자
	hat.rotation_degrees.x = -16.0

	# 지팡이 (오른손)
	_staff = Node3D.new()
	_staff.position = Vector3(0.29, 0.36, 0.08)
	_body.add_child(_staff)
	_part(_staff, MeshKit.cylinder(0.025, 0.025, 0.9, 6), Vector3(0, 0.2, 0), WOOD)
	_orb = MeshKit.add(_staff, MeshKit.sphere(0.07, 8), Vector3(0, 0.68, 0), MeshKit.glow_material(color.lightened(0.55)))

	# 반사막 (평소엔 숨김)
	_shield = MeshKit.add(self, MeshKit.sphere(0.62, 16), Vector3(0, 0.55, 0), MeshKit.glow_material(Look.SPELL_COLORS[Tuning.Spell.REFLECT], 0.35))
	_shield.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_shield.visible = false


## 매 프레임: 스냅샷 항목(위치 제외)으로 자세를 정한다
func update_state(entry: Dictionary, delta: float) -> void:
	# 히트스톱: 멈춘 채 좌우로 떨기만 한다 (짧아서 조작감은 해치지 않고 타격감만 준다)
	if _freeze > 0.0:
		_freeze -= delta
		_body.position.x = (randf() - 0.5) * 0.12
		_set_flash()
		return
	_body.position.x = 0.0
	# 사망 연출: 용암이면 가라앉고, 아니면 빙글 돌며 작아진다
	if dying > 0.0:
		dying = maxf(0.0, dying - delta)
		var k := 1.0 - dying / DEATH_TIME
		if _dying_in_lava:
			_body.position.y = -k * 1.3
			_body.rotation.z = k * 0.5
			_lava_tint = 0.7
		else:
			_body.scale = Vector3.ONE * maxf(1.0 - k, 0.01)
			_body.rotation.y += delta * 25.0
		_set_flash()
		return
	_body.rotation.y = 0.0
	var flags: int = entry.get("fl", 0)
	var moving := (flags & PlayerState.FLAG_MOVING) != 0
	var in_lava := (flags & PlayerState.FLAG_LAVA) != 0
	var knocked := (flags & PlayerState.FLAG_KNOCKED) != 0
	var casting := float(entry.get("ct", 0.0)) > 0.0

	# 바라보는 방향으로 부드럽게 회전 (시뮬 각도 → 3D: x는 x, 시뮬 y는 z)
	var dir := Vector2.from_angle(entry.get("f", 0.0))
	rotation.y = lerp_angle(rotation.y, atan2(dir.x, dir.y), 1.0 - exp(-delta * 20.0))

	# 걷기 출렁임 / 숨쉬기
	_anim_t += delta * (11.0 if moving else 2.5)
	wants_step_dust = false
	if moving:
		_step_timer -= delta
		if _step_timer <= 0.0:
			_step_timer = 0.28
			wants_step_dust = true
	var bob := absf(sin(_anim_t)) * 0.07 if moving else sin(_anim_t) * 0.012
	_body.position.y = bob - (0.12 if in_lava else 0.0)

	# 기울기: 걸을 때 앞으로, 넉백 중엔 맞은 방향 반대로 젖혀짐
	if not knocked:
		_lean = _lean.lerp(Vector3.ZERO, 1.0 - exp(-delta * 6.0))
	var local_lean := global_transform.basis.inverse() * _lean if is_inside_tree() else Vector3.ZERO
	var forward_lean := 0.12 if moving else 0.0
	_body.rotation.x = lerpf(_body.rotation.x, forward_lean + local_lean.z * 0.5, 1.0 - exp(-delta * 12.0))
	_body.rotation.z = lerpf(_body.rotation.z, -local_lean.x * 0.5, 1.0 - exp(-delta * 12.0))
	if moving:
		_body.rotation.z += sin(_anim_t) * 0.05

	# 시전: 지팡이를 앞으로 휘두르고 몸이 살짝 찌그러졌다 펴진다
	if casting and not _was_casting:
		cast_pop()
	_was_casting = casting
	var staff_target := -1.3 if casting else 0.0
	_staff.rotation.x = lerpf(_staff.rotation.x, staff_target, 1.0 - exp(-delta * 22.0))

	_squash = lerpf(_squash, 0.0, 1.0 - exp(-delta * 10.0))
	_body.scale = Vector3(1.0 + _squash * 0.5, 1.0 - _squash, 1.0 + _squash * 0.5)

	# 번쩍임 / 용암 위 붉은 깜빡임
	_flash = maxf(0.0, _flash - delta * 6.0)
	_lava_tint = (0.35 + 0.25 * sin(Time.get_ticks_msec() / 60.0)) if in_lava else 0.0
	_set_flash()

	_shield.visible = (flags & PlayerState.FLAG_SHIELD) != 0
	if _shield.visible:
		_shield.scale = Vector3.ONE * (1.0 + sin(Time.get_ticks_msec() / 70.0) * 0.04)


var _lava_tint := 0.0


func _set_flash() -> void:
	for m in _materials:
		m.set_shader_parameter("flash", _flash)
		m.set_shader_parameter("tint", Color(1.0, 0.25, 0.1, _lava_tint))


## 맞았다: 하얗게 번쩍 + 잠깐 멈칫(히트스톱) + 맞은 방향으로 젖혀짐 (dir = 월드 3D 방향)
func hit(dir: Vector3) -> void:
	_flash = 1.0
	_squash = -0.15
	_lean = dir.normalized()
	_freeze = 0.07


func die(in_lava: bool) -> void:
	dying = DEATH_TIME
	_dying_in_lava = in_lava
	_flash = 0.8


## 지팡이 끝 구슬의 월드 위치 (시전 섬광 위치)
func orb_position() -> Vector3:
	return _orb.global_position


func cast_pop() -> void:
	_squash = 0.12


func _part(parent: Node3D, mesh: Mesh, pos: Vector3, c: Color, outlined: bool = true) -> MeshInstance3D:
	var m := MeshKit.toon_material(c, outlined)
	_materials.append(m)
	return MeshKit.add(parent, mesh, pos, m)
