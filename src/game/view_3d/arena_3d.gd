class_name Arena3D
extends Node3D
## 용암 바다 + 가운데 돌 발판. 발판은 아레나 반지름에 맞춰 줄어든다.
## 발판 가장자리에 주황 조명을 몇 개 둘러서 용암 근처 캐릭터가 붉게 물든다.

const FLOOR_SHADER := preload("res://src/game/view_3d/floor.gdshader")
const LAVA_SHADER := preload("res://src/game/view_3d/lava.gdshader")

const BASE_RADIUS := 1.0       ## 발판 메시 반지름 (스케일로 실제 크기를 맞춘다)
const PLATFORM_HEIGHT := 1.2
const LAVA_LEVEL := -0.3
const EDGE_LIGHTS := 6

var _platform: MeshInstance3D
var _floor_mat: ShaderMaterial
var _edge_lights: Array[OmniLight3D] = []
var _lava: MeshInstance3D
var _lava_mat: ShaderMaterial
var _pools_root: Node3D
var _pools: Array[Node3D] = []
var _pool_centers: Array[Vector3] = []   ## [x, z, 반지름] (m)
var kind := Tuning.Arena.NORMAL

## 맵별 색: [돌 A, 돌 B, 줄눈, 달아오른 가장자리, 용암(어두움, 중간, 밝음, 흰빛), 가장자리 조명]
const LOOKS := {
	Tuning.Arena.NORMAL: [Color(0.40, 0.38, 0.48), Color(0.34, 0.32, 0.42), Color(0.22, 0.20, 0.28), Color(1.0, 0.45, 0.12),
		[Color(0.30, 0.05, 0.05), Color(0.70, 0.14, 0.05), Color(0.98, 0.42, 0.08), Color(1.0, 0.82, 0.38)], Color("#ff7a2a")],
	Tuning.Arena.ICE: [Color(0.74, 0.86, 0.95), Color(0.62, 0.77, 0.90), Color(0.92, 0.97, 1.0), Color(0.55, 0.92, 1.0),
		[Color(0.04, 0.10, 0.25), Color(0.08, 0.25, 0.48), Color(0.25, 0.55, 0.80), Color(0.85, 0.95, 1.0)], Color("#7fe0ff")],
	Tuning.Arena.ABYSS: [Color(0.40, 0.38, 0.48), Color(0.34, 0.32, 0.42), Color(0.22, 0.20, 0.28), Color(0.62, 0.40, 1.0),
		[Color(0.0, 0.0, 0.0), Color(0.0, 0.0, 0.0), Color(0.0, 0.0, 0.0), Color(0.0, 0.0, 0.0)], Color("#9b6bff")],
	# 독 늪: 이끼 낀 돌 + 초록 독 바다
	Tuning.Arena.SLIME: [Color(0.36, 0.42, 0.36), Color(0.30, 0.36, 0.31), Color(0.18, 0.24, 0.18), Color(0.62, 1.0, 0.25),
		[Color(0.05, 0.14, 0.04), Color(0.18, 0.42, 0.10), Color(0.49, 0.86, 0.23), Color(0.85, 1.0, 0.6)], Color("#9dff3a")],
	# 무궁화 꽃이 피었습니다: 모래 운동장
	Tuning.Arena.REDLIGHT: [Color(0.86, 0.74, 0.54), Color(0.80, 0.68, 0.49), Color(0.60, 0.48, 0.33), Color(1.0, 0.45, 0.12),
		[Color(0.30, 0.05, 0.05), Color(0.70, 0.14, 0.05), Color(0.98, 0.42, 0.08), Color(1.0, 0.82, 0.38)], Color("#ff7a2a")],
}


func _ready() -> void:
	_lava = MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(120, 120)
	_lava.mesh = plane
	_lava_mat = ShaderMaterial.new()
	_lava_mat.shader = LAVA_SHADER
	_lava.material_override = _lava_mat
	_lava.position.y = LAVA_LEVEL
	_lava.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_lava)
	_pools_root = Node3D.new()
	add_child(_pools_root)

	_floor_mat = ShaderMaterial.new()
	_floor_mat.shader = FLOOR_SHADER
	_floor_mat.next_pass = MeshKit.outline_material(0.04)
	_platform = MeshKit.add(self, MeshKit.cylinder(BASE_RADIUS, BASE_RADIUS, PLATFORM_HEIGHT, 64), Vector3(0, -PLATFORM_HEIGHT / 2.0, 0), _floor_mat)

	for i in EDGE_LIGHTS:
		var light := OmniLight3D.new()
		light.light_color = Color("#ff7a2a")
		light.light_energy = 0.9
		light.omni_range = 3.2
		light.shadow_enabled = false
		add_child(light)
		_edge_lights.append(light)


## 라운드 맵 바꾸기. pools = [Vector3(x, z, 반지름)] (m, 끈적이 웅덩이)
func set_kind(new_kind: int, pools: Array) -> void:
	kind = new_kind
	var look: Array = LOOKS.get(kind, LOOKS[Tuning.Arena.NORMAL])
	_floor_mat.set_shader_parameter("stone_a", look[0])
	_floor_mat.set_shader_parameter("stone_b", look[1])
	_floor_mat.set_shader_parameter("grout", look[2])
	_floor_mat.set_shader_parameter("hot", look[3])
	var lava_cols: Array = look[4]
	for i in 4:
		_lava_mat.set_shader_parameter(["c_dark", "c_mid", "c_hot", "c_white"][i], lava_cols[i])
	_lava.visible = kind != Tuning.Arena.ABYSS   # 낭떠러지: 아래는 텅 빈 어둠
	for light in _edge_lights:
		light.light_color = look[5]
	# 낭떠러지는 발판이 깊은 기둥처럼 아래로 길게
	var depth := 8.0 if kind == Tuning.Arena.ABYSS else 1.0
	_platform.position.y = -PLATFORM_HEIGHT * depth / 2.0
	_platform_depth = depth
	# 끈적이 웅덩이: 초록 원판 + 어두운 테두리, 천천히 일렁인다
	for p in _pools:
		p.queue_free()
	_pools.clear()
	_pool_centers.clear()
	for pool: Vector3 in pools:
		var root := Node3D.new()
		root.position = Vector3(pool.x, 0.012, pool.y)
		_pools_root.add_child(root)
		var rim := MeshKit.add(root, MeshKit.cylinder(pool.z, pool.z, 0.02, 32), Vector3.ZERO, MeshKit.glow_material(Color("#2f6b1f")))
		rim.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var goo := MeshKit.add(root, MeshKit.cylinder(pool.z * 0.88, pool.z * 0.88, 0.03, 32), Vector3(0, 0.006, 0), MeshKit.glow_material(Color("#7ddc3a")))
		goo.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var tw := goo.create_tween().set_loops()
		tw.tween_property(goo, "scale", Vector3(1.04, 1.0, 1.04), 0.6).set_trans(Tween.TRANS_SINE)
		tw.tween_property(goo, "scale", Vector3(0.97, 1.0, 0.97), 0.6).set_trans(Tween.TRANS_SINE)
		_pools.append(root)
		_pool_centers.append(pool)


var _platform_depth := 1.0


## 끈적이 웅덩이 중 하나의 아무 점 (거품 연출용). 없으면 Vector3.INF
func random_pool_point() -> Vector3:
	if _pool_centers.is_empty():
		return Vector3.INF
	var pool: Vector3 = _pool_centers[randi() % _pool_centers.size()]
	var a := randf() * TAU
	var r := sqrt(randf()) * pool.z * 0.85
	return Vector3(pool.x + cos(a) * r, 0.05, pool.y + sin(a) * r)


## radius = 미터 단위 아레나 반지름, warning = 곧 줄어듦
func set_state(radius: float, warning: bool) -> void:
	_platform.scale = Vector3(radius, _platform_depth, radius)
	for i in _pools.size():   # 발판이 줄어 웅덩이가 밖으로 나가면 숨긴다
		var c: Vector3 = _pool_centers[i]
		_pools[i].visible = Vector2(c.x, c.y).length() < radius - c.z * 0.3
	_floor_mat.set_shader_parameter("radius", radius)
	var blink := 1.0 if warning and fmod(Time.get_ticks_msec() / 1000.0, 0.4) < 0.2 else 0.0
	_floor_mat.set_shader_parameter("warning", blink)
	for i in _edge_lights.size():
		var a := TAU * i / _edge_lights.size()
		_edge_lights[i].position = Vector3(cos(a) * (radius + 0.6), 0.2, sin(a) * (radius + 0.6))
