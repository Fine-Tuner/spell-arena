class_name Fx3D
extends Node3D
## 3D 연출 효과 모음: 파티클 폭발, 투사체 꼬리, 사망 시 용암 튀김 + 떠다니는 모자.
## 파티클은 작은 사각형(빌보드)이라 저해상도로 렌더링되면 그대로 "픽셀 가루"가 된다.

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


## 투사체 꼬리 (투사체 노드에 붙인다). 파티클은 월드에 남아서 꼬리처럼 보인다
static func trail(color: Color) -> CPUParticles3D:
	var p := _particles(color, 0.8)
	p.amount = 18
	p.lifetime = 0.3
	p.local_coords = false
	p.direction = Vector3.UP
	p.spread = 180.0
	p.initial_velocity_min = 0.1
	p.initial_velocity_max = 0.5
	p.gravity = Vector3(0, 0.6, 0)
	p.emitting = true
	return p


## 용암에 빠졌을 때: 튀어 오르는 불똥 + 연기 + 떠다니다 가라앉는 모자
func lava_death(pos: Vector3, color: Color) -> void:
	burst(pos + Vector3(0, 0.2, 0), Color("#ffb347"), 28, 5.0, 0.7, Vector3.UP, 40.0, -12.0, 1.3)
	burst(pos + Vector3(0, 0.4, 0), Color("#3a3040"), 12, 1.2, 1.2, Vector3.UP, 30.0, 1.5, 1.6)
	var hat := Node3D.new()
	var dark := color.darkened(0.35)
	MeshKit.add(hat, MeshKit.cylinder(0.27, 0.27, 0.04, 14), Vector3.ZERO, MeshKit.toon_material(dark))
	MeshKit.add(hat, MeshKit.cylinder(0.0, 0.2, 0.48), Vector3(0, 0.24, 0), MeshKit.toon_material(dark))
	hat.scale = Vector3.ONE * WorldView3D.MODEL_SCALE
	hat.position = Vector3(pos.x, Arena3D.LAVA_LEVEL + 0.05, pos.z)
	hat.rotation_degrees = Vector3(18, randf() * 360.0, 0)
	add_child(hat)
	var tw := hat.create_tween()
	tw.tween_property(hat, "rotation_degrees:z", 25.0, 0.6).set_trans(Tween.TRANS_SINE)
	tw.tween_property(hat, "rotation_degrees:z", -15.0, 0.6).set_trans(Tween.TRANS_SINE)
	tw.tween_property(hat, "position:y", Arena3D.LAVA_LEVEL - 0.6, 1.0).set_ease(Tween.EASE_IN)
	tw.tween_callback(hat.queue_free)


static func _particles(color: Color, size: float) -> CPUParticles3D:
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
	var ramp := Gradient.new()
	ramp.set_color(0, color.lightened(0.4))
	ramp.set_color(1, Color(color.darkened(0.3), 0.0))
	p.color_ramp = ramp
	p.scale_amount_min = 0.7
	p.scale_amount_max = 1.3
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return p


func _free_after(node: Node, seconds: float) -> void:
	get_tree().create_timer(seconds).timeout.connect(node.queue_free)
