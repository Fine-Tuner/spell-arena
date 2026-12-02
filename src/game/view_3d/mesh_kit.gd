class_name MeshKit
## 3D 도형 + 툰 재질 + 외곽선을 한 줄로 만드는 도우미.
## 캐릭터·아레나·이펙트가 모두 같은 재질 규칙을 쓰게 해서 화면 톤이 통일된다.

const TOON := preload("res://src/game/view_3d/toon.gdshader")
const OUTLINE := preload("res://src/game/view_3d/outline.gdshader")

const OUTLINE_THICKNESS := 0.03   ## 640×360 화면에서 약 1픽셀


static func outline_material(thickness: float = OUTLINE_THICKNESS) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = OUTLINE
	m.set_shader_parameter("thickness", thickness)
	return m


static func toon_material(color: Color, outlined: bool = true, emission: float = 0.0) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = TOON
	m.set_shader_parameter("albedo", color)
	m.set_shader_parameter("emission_strength", emission)
	if outlined:
		m.next_pass = outline_material()
	return m


## 조명을 받지 않고 그 색 그대로 빛나는 재질 (투사체, 마법 구슬)
static func glow_material(color: Color, alpha: float = 1.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = Color(color, alpha)
	if alpha < 1.0:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.disable_receive_shadows = true
	return m


static func add(parent: Node3D, mesh: Mesh, pos: Vector3, material: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.position = pos
	mi.material_override = material
	parent.add_child(mi)
	return mi


static func cylinder(top: float, bottom: float, height: float, segments: int = 12) -> CylinderMesh:
	var m := CylinderMesh.new()
	m.top_radius = top
	m.bottom_radius = bottom
	m.height = height
	m.radial_segments = segments
	m.rings = 1
	return m


static func sphere(radius: float, segments: int = 12) -> SphereMesh:
	var m := SphereMesh.new()
	m.radius = radius
	m.height = radius * 2.0
	m.radial_segments = segments
	m.rings = maxi(segments / 2, 4)
	return m


static func box(size: Vector3) -> BoxMesh:
	var m := BoxMesh.new()
	m.size = size
	return m
