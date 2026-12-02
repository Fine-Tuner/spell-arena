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


func _ready() -> void:
	var lava := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(120, 120)
	lava.mesh = plane
	var lava_mat := ShaderMaterial.new()
	lava_mat.shader = LAVA_SHADER
	lava.material_override = lava_mat
	lava.position.y = LAVA_LEVEL
	lava.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(lava)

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


## radius = 미터 단위 아레나 반지름, warning = 곧 줄어듦
func set_state(radius: float, warning: bool) -> void:
	_platform.scale = Vector3(radius, 1.0, radius)
	_floor_mat.set_shader_parameter("radius", radius)
	var blink := 1.0 if warning and fmod(Time.get_ticks_msec() / 1000.0, 0.4) < 0.2 else 0.0
	_floor_mat.set_shader_parameter("warning", blink)
	for i in _edge_lights.size():
		var a := TAU * i / _edge_lights.size()
		_edge_lights[i].position = Vector3(cos(a) * (radius + 0.6), 0.2, sin(a) * (radius + 0.6))
