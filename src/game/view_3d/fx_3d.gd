class_name Fx3D
extends Node3D
## 3D 연출 효과 모음: 파티클 폭발, 투사체 꼬리, 사망 시 용암 튀김 + 떠다니는 모자.
## 파티클은 작은 사각형(빌보드)이라 저해상도로 렌더링되면 그대로 "픽셀 가루"가 된다.
##
## 도트 연출 원칙 (M8-10):
##   - 색은 부드럽게 흐려지지 않고 "단계"로 바뀐다: 하양 → 밝은색 → 본색 → 어두운색 → 사라짐 (constant 그라데이션)
##   - 맞는 순간 1~2프레임 하얀 번쩍임(flash) + 충격파 고리 → "쾅"이 읽힌다
##   - 겹(layer)으로: 빠른 불꽃(spark) + 떨어지는 파편(debris) + 올라가는 연기(smoke)
##   - 빨리 터지고 천천히 사라진다 (속도 감쇠 + 긴 꼬리)

const PARTICLE_SIZE := 0.14
const BUBBLE_INTERVAL := 0.12
const BUBBLE_INNER := 8.2      ## 용암 거품이 생기는 범위 (아레나 중심에서 m)
const BUBBLE_OUTER := 14.0

var arena_radius := 7.5        ## 거품이 발판 위에 생기지 않게
var _bubble_timer := 0.0


## 용암 거품: 발판 바깥 용암 위에서 가끔 톡톡 터진다 (화면에 생기를 준다)
func _process(delta: float) -> void:
	_bubble_timer -= delta
	if _bubble_timer > 0.0:
		return
	_bubble_timer = BUBBLE_INTERVAL
	var a := randf() * TAU
	var r := randf_range(maxf(arena_radius + 0.8, BUBBLE_INNER * 0.7), BUBBLE_OUTER)
	var pos := Vector3(cos(a) * r, Arena3D.LAVA_LEVEL + 0.05, sin(a) * r * 0.8)
	burst(pos, Color("#ffcf5c"), 4, 1.4, 0.45, Vector3.UP, 25.0, -5.0, 0.8)


## 한 번 터지는 파티클. dir이 있으면 그 방향으로 퍼진다.
func burst(pos: Vector3, color: Color, amount: int = 14, speed: float = 3.0, lifetime: float = 0.45,
		dir: Vector3 = Vector3.UP, spread: float = 180.0, gravity: float = -6.0, size: float = 1.0) -> void:
	var p := _particles(color, size)
	p.position = pos
	p.amount = amount
	p.lifetime = lifetime
	p.one_shot = true
	p.explosiveness = 1.0
	p.direction = dir
	p.spread = spread
	p.initial_velocity_min = speed * 0.4
	p.initial_velocity_max = speed
	p.gravity = Vector3(0, gravity, 0)
	p.damping_min = 2.0
	p.damping_max = 4.0
	add_child(p)
	p.emitting = true
	_free_after(p, lifetime + 0.2)


## 치명타(강타): 금빛 가루가 크게 터지고, 맞은 방향으로 한 번 더 길게 뿜어진다
func crit_burst(pos: Vector3, dir: Vector3) -> void:
	burst(pos, Look.CRIT_COLOR, 26, 6.0, 0.6, Vector3.UP, 180.0, -7.0, 1.5)
	burst(pos, Look.CRIT_COLOR, 14, 8.0, 0.45, dir + Vector3.UP * 0.3, 25.0, -4.0, 1.2)
	burst(pos, Look.CRIT_SPARK, 10, 3.0, 0.3, Vector3.UP, 180.0, 0.0, 1.8)


## 화염구 꼬리: 노랑 → 주황 → 빨강 → 연기 단계, 굵고 길게 + 아래로 떨어지는 불씨
static func fire_trail() -> Node3D:
	var root := Node3D.new()
	var p := _particles(Color("#ff7a1a"), 1.15, [Color("#fff1a8"), Color("#ffd23f"), Color("#ff7a1a"), Color("#b3261e"), Color("#4a3040", 0.7)])
	p.amount = 34
	p.lifetime = 0.42
	p.local_coords = false
	p.direction = Vector3.UP
	p.spread = 180.0
	p.initial_velocity_min = 0.2
	p.initial_velocity_max = 0.7
	p.gravity = Vector3(0, 1.0, 0)
	p.scale_amount_curve = _shrink_curve()
	p.emitting = true
	root.add_child(p)
	var embers := _particles(Color("#ffb347"), 0.6, [Color("#fff1a8"), Color("#ffb347"), Color("#ff5a1a")])
	embers.amount = 8
	embers.lifetime = 0.55
	embers.local_coords = false
	embers.direction = Vector3.UP
	embers.spread = 180.0
	embers.initial_velocity_min = 0.6
	embers.initial_velocity_max = 1.4
	embers.gravity = Vector3(0, -6.0, 0)
	embers.emitting = true
	root.add_child(embers)
	return root


## 투사체 꼬리 (투사체 노드에 붙인다). 파티클은 월드에 남아서 꼬리처럼 보인다
static func trail(color: Color) -> CPUParticles3D:
	var p := _particles(color, 0.95)
	p.scale_amount_curve = _shrink_curve()
	p.amount = 26
	p.lifetime = 0.36
	p.local_coords = false
	p.direction = Vector3.UP
	p.spread = 180.0
	p.initial_velocity_min = 0.1
	p.initial_velocity_max = 0.5
	p.gravity = Vector3(0, 0.6, 0)
	p.emitting = true
	return p


## 용암에 빠졌을 때: 튀어 오르는 불똥 + 연기 + 떠다니다 가라앉는 모자
func lava_death(pos: Vector3, color: Color, style: Dictionary = {}) -> void:
	burst(pos + Vector3(0, 0.2, 0), Color("#ffb347"), 28, 5.0, 0.7, Vector3.UP, 40.0, -12.0, 1.3)
	burst(pos + Vector3(0, 0.4, 0), Color("#3a3040"), 12, 1.2, 1.2, Vector3.UP, 30.0, 1.5, 1.6)
	var hat := WizardModel.make_hat(color, style)
	hat.scale = Vector3.ONE * WorldView3D.MODEL_SCALE
	hat.position = Vector3(pos.x, Arena3D.LAVA_LEVEL + 0.05, pos.z)
	hat.rotation_degrees = Vector3(18, randf() * 360.0, 0)
	add_child(hat)
	var tw := hat.create_tween()
	tw.tween_property(hat, "rotation_degrees:z", 25.0, 0.6).set_trans(Tween.TRANS_SINE)
	tw.tween_property(hat, "rotation_degrees:z", -15.0, 0.6).set_trans(Tween.TRANS_SINE)
	tw.tween_property(hat, "position:y", Arena3D.LAVA_LEVEL - 0.6, 1.0).set_ease(Tween.EASE_IN)
	tw.tween_callback(hat.queue_free)


## 맞는 순간 번쩍: 둥근 빛이 커졌다가 2~5프레임 만에 줄어든다 (가산 혼합, 저해상도라 도트 원으로 보인다)
## 바깥은 스킬 색, 안쪽은 하얀 심
func flash(pos: Vector3, color: Color, size: float = 0.9, life: float = 0.09) -> void:
	var mi := MeshInstance3D.new()
	mi.mesh = MeshKit.sphere(size * 0.5, 10)
	mi.material_override = _additive(color)
	mi.position = pos
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	var core := MeshInstance3D.new()
	core.mesh = MeshKit.sphere(size * 0.24, 8)
	core.material_override = _additive(Color.WHITE)
	core.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.add_child(core)
	var tw := mi.create_tween()
	tw.tween_property(mi, "scale", Vector3.ONE * 0.1, life).from(Vector3.ONE * 1.2).set_ease(Tween.EASE_IN)
	tw.tween_callback(mi.queue_free)


static func _additive(color: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.albedo_color = color
	m.disable_receive_shadows = true
	return m


## 한 방 맞았을 때 공통 연출: 번쩍 + 빠른 불꽃 + 떨어지는 파편 + 연기 (색만 바꿔 스킬마다 쓴다)
func impact(pos: Vector3, color: Color, dir: Vector3 = Vector3.ZERO, power: float = 1.0) -> void:
	flash(pos, color.lightened(0.3), 0.95 * power, 0.1)
	var d := (dir.normalized() + Vector3.UP * 0.35) if dir != Vector3.ZERO else Vector3.UP
	burst(pos, color, roundi(18 * power), 7.0 * power, 0.32, d, 55.0 if dir != Vector3.ZERO else 180.0, -3.0, 0.9)     # 불꽃
	burst(pos, color.darkened(0.15), roundi(10 * power), 3.5, 0.6, Vector3.UP, 70.0, -14.0, 1.4)                         # 파편
	smoke(pos + Vector3(0, 0.1, 0), roundi(5 * power), 0.7)


## 천천히 올라가며 사라지는 연기 (회보라 3단계)
func smoke(pos: Vector3, amount: int = 6, lifetime: float = 0.8) -> void:
	var p := _particles(Color("#6b5f78"), 2.0, [Color("#a99bb8", 0.9), Color("#6b5f78", 0.75), Color("#3a3040", 0.55)])
	p.position = pos
	p.amount = amount
	p.lifetime = lifetime
	p.one_shot = true
	p.explosiveness = 0.85
	p.direction = Vector3.UP
	p.spread = 35.0
	p.initial_velocity_min = 0.4
	p.initial_velocity_max = 1.1
	p.gravity = Vector3(0, 1.2, 0)
	p.damping_min = 1.0
	p.damping_max = 2.0
	p.scale_amount_min = 0.8
	p.scale_amount_max = 1.5
	add_child(p)
	p.emitting = true
	_free_after(p, lifetime + 0.2)


## 빛기둥: 점멸 출발·도착 지점에 위로 솟는 가는 빛 (몇 프레임만)
func light_pillar(pos: Vector3, color: Color, height: float = 1.8, life: float = 0.22) -> void:
	var quad := QuadMesh.new()
	quad.size = Vector2(0.22, height)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_FIXED_Y
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.albedo_color = color
	quad.material = mat
	var mi := MeshInstance3D.new()
	mi.mesh = quad
	mi.position = pos + Vector3(0, height * 0.5, 0)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	var inner := MeshInstance3D.new()
	var iq := QuadMesh.new()
	iq.size = Vector2(0.08, height)
	var im := mat.duplicate() as StandardMaterial3D
	im.albedo_color = Color.WHITE
	iq.material = im
	inner.mesh = iq
	mi.add_child(inner)
	var tw := mi.create_tween()
	tw.tween_property(mi, "scale:x", 0.0, life).from(1.4).set_ease(Tween.EASE_IN)
	tw.tween_callback(mi.queue_free)


## steps: 색 단계(밝음 → 어두움). 없으면 color로 만든다. 단계 사이는 섞지 않고 뚝뚝 바뀐다 (도트 느낌)
static func _particles(color: Color, size: float, steps: Array = []) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE * PARTICLE_SIZE * size
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.vertex_color_use_as_albedo = true
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	quad.material = mat
	p.mesh = quad
	p.color_ramp = stepped_ramp(color, steps)
	p.scale_amount_min = 0.7
	p.scale_amount_max = 1.3
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return p


## 처음엔 크고 점점 작아지는 크기 곡선 (꼬리가 끝으로 갈수록 가늘게)
static func _shrink_curve() -> Curve:
	var c := Curve.new()
	c.add_point(Vector2(0.0, 1.0))
	c.add_point(Vector2(1.0, 0.25))
	return c


## 단계 그라데이션: 하양 → 밝은색 → 본색 → 어두운색 → 투명. 사이를 섞지 않는다 (constant)
static func stepped_ramp(color: Color, steps: Array = []) -> Gradient:
	var cols: Array = steps if not steps.is_empty() else [
		Color(1, 1, 1, 1).lerp(color, 0.25), color.lightened(0.35), color, Color(color.darkened(0.45), 0.85)]
	var ramp := Gradient.new()
	ramp.interpolation_mode = Gradient.GRADIENT_INTERPOLATE_CONSTANT
	var offsets := PackedFloat32Array()
	var colors := PackedColorArray()
	# 앞쪽 단계는 짧게(번쩍), 뒤쪽은 길게 → 빨리 터지고 천천히 사라짐
	var marks := [0.0, 0.12, 0.32, 0.62]
	for i in cols.size():
		offsets.append(marks[i] if i < marks.size() else lerpf(0.62, 0.9, float(i - marks.size() + 1) / maxf(cols.size() - marks.size(), 1.0)))
		colors.append(cols[i])
	offsets.append(0.93)
	colors.append(Color(cols[cols.size() - 1], 0.0))
	ramp.offsets = offsets
	ramp.colors = colors
	return ramp


func _free_after(node: Node, seconds: float) -> void:
	get_tree().create_timer(seconds).timeout.connect(node.queue_free)
