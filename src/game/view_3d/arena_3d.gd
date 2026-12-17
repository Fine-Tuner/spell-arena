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
	# M17 새 맵: 버섯밭(풀밭 초록 돌), 회전목마(분홍·하늘 타일), 뇌우(젖은 남색 돌 + 검푸른 물), 도넛(노릇한 도넛색), 돌기둥 숲(이끼 회색)
	Tuning.Arena.BOUNCY: [Color(0.42, 0.58, 0.36), Color(0.36, 0.52, 0.31), Color(0.22, 0.34, 0.2), Color(1.0, 0.55, 0.8),
		[Color(0.30, 0.05, 0.05), Color(0.70, 0.14, 0.05), Color(0.98, 0.42, 0.08), Color(1.0, 0.82, 0.38)], Color("#ff7ad9")],
	Tuning.Arena.CAROUSEL: [Color(0.95, 0.72, 0.82), Color(0.68, 0.84, 0.95), Color(0.98, 0.95, 0.85), Color(1.0, 0.85, 0.3),
		[Color(0.30, 0.05, 0.05), Color(0.70, 0.14, 0.05), Color(0.98, 0.42, 0.08), Color(1.0, 0.82, 0.38)], Color("#ffd84d")],
	Tuning.Arena.STORM: [Color(0.30, 0.34, 0.44), Color(0.26, 0.30, 0.40), Color(0.15, 0.17, 0.24), Color(0.95, 0.95, 0.4),
		[Color(0.03, 0.05, 0.12), Color(0.08, 0.14, 0.28), Color(0.2, 0.3, 0.5), Color(0.7, 0.8, 1.0)], Color("#fff07a")],
	Tuning.Arena.DONUT: [Color(0.86, 0.62, 0.38), Color(0.80, 0.56, 0.33), Color(0.55, 0.33, 0.2), Color(1.0, 0.45, 0.12),
		[Color(0.30, 0.05, 0.05), Color(0.70, 0.14, 0.05), Color(0.98, 0.42, 0.08), Color(1.0, 0.82, 0.38)], Color("#ff7a2a")],
	# 1:1 결투장: 모래빛 원형 경기장
	Tuning.Arena.DUEL: [Color(0.80, 0.68, 0.52), Color(0.74, 0.62, 0.47), Color(0.52, 0.42, 0.31), Color(1.0, 0.45, 0.12),
		[Color(0.30, 0.05, 0.05), Color(0.70, 0.14, 0.05), Color(0.98, 0.42, 0.08), Color(1.0, 0.82, 0.38)], Color("#ff7a2a")],
	Tuning.Arena.PILLARS: [Color(0.45, 0.47, 0.44), Color(0.39, 0.41, 0.38), Color(0.24, 0.27, 0.23), Color(1.0, 0.45, 0.12),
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
	# 도넛 맵 가운데 구멍: 용암 바다와 같은 재질의 원판을 발판 위에 살짝 띄운다 (반지름 1 → set_state에서 크기)
	_hole = MeshKit.add(self, MeshKit.cylinder(1.0, 1.0, 0.04, 40), Vector3(0, 0.02, 0), _lava_mat)
	_hole.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_hole.visible = false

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
	if _hole:
		_hole.visible = kind == Tuning.Arena.DONUT
	_platform.visible = kind != Tuning.Arena.DUEL
	for ring in _rings:
		ring.queue_free()
	_rings.clear()
	_ring_bases.clear()
	if kind == Tuning.Arena.DUEL:   # 결투장: 큰 발판 대신 작은 원형 경기장 여러 개 (각자 가장자리가 달아오른다)
		for pool: Vector3 in pools:
			var mat: ShaderMaterial = _floor_mat.duplicate()
			mat.set_shader_parameter("center", Vector2(pool.x, pool.y))
			var ring := MeshKit.add(self, MeshKit.cylinder(BASE_RADIUS, BASE_RADIUS, PLATFORM_HEIGHT, 48), Vector3(pool.x, -PLATFORM_HEIGHT / 2.0, pool.y), mat)
			_rings.append(ring)
			_ring_bases.append(pool)
		return
	for pool: Vector3 in pools:
		var root := Node3D.new()
		root.position = Vector3(pool.x, 0.012, pool.y)
		_pools_root.add_child(root)
		_pools.append(root)
		_pool_centers.append(pool)
		if kind == Tuning.Arena.BOUNCY:   # 통통 버섯: 하얀 기둥 + 점박이 분홍 갓 (밟으면 출렁)
			MeshKit.add(root, MeshKit.cylinder(pool.z * 0.35, pool.z * 0.45, 0.35, 12), Vector3(0, 0.17, 0), MeshKit.toon_material(Color("#f2ead8")))
			var cap := MeshKit.add(root, MeshKit.sphere(pool.z, 16), Vector3(0, 0.38, 0), MeshKit.toon_material(Color("#ff6aa8")))
			cap.scale = Vector3(1.0, 0.45, 1.0)
			for k in 5:
				var a := TAU * k / 5.0
				MeshKit.add(root, MeshKit.sphere(pool.z * 0.16, 8), Vector3(cos(a) * pool.z * 0.55, 0.52, sin(a) * pool.z * 0.55), MeshKit.toon_material(Color.WHITE, false))
			root.name = "Mushroom"
			continue
		if kind == Tuning.Arena.PILLARS:   # 돌기둥: 높은 돌 원기둥 + 머리돌
			MeshKit.add(root, MeshKit.cylinder(pool.z * 0.9, pool.z, 2.2, 12), Vector3(0, 1.1, 0), MeshKit.toon_material(Color("#7d8078")))
			MeshKit.add(root, MeshKit.cylinder(pool.z * 1.12, pool.z * 1.12, 0.22, 12), Vector3(0, 2.25, 0), MeshKit.toon_material(Color("#5f625b")))
			continue
		var rim := MeshKit.add(root, MeshKit.cylinder(pool.z, pool.z, 0.02, 32), Vector3.ZERO, MeshKit.glow_material(Color("#2f6b1f")))
		rim.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var goo := MeshKit.add(root, MeshKit.cylinder(pool.z * 0.88, pool.z * 0.88, 0.03, 32), Vector3(0, 0.006, 0), MeshKit.glow_material(Color("#7ddc3a")))
		goo.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var tw := goo.create_tween().set_loops()
		tw.tween_property(goo, "scale", Vector3(1.04, 1.0, 1.04), 0.6).set_trans(Tween.TRANS_SINE)
		tw.tween_property(goo, "scale", Vector3(0.97, 1.0, 0.97), 0.6).set_trans(Tween.TRANS_SINE)


var _platform_depth := 1.0
var _rings: Array[MeshInstance3D] = []   ## 결투장 경기장 발판들
var _ring_bases: Array[Vector3] = []     ## [x, z, 처음 반지름] (m)
var _hole: MeshInstance3D   ## 도넛 맵 가운데 용암 구멍


var _jail_root: Node3D
var _jail_key := ""
var _walls: Array = [[], []]   ## 팀별 벽 겹 [MeshInstance3D] (0 = 감옥 쪽)


## 결투장 감옥: cells = [Vector3(x, z, 팀)] (m), walls = 팀별 남은 벽 겹 수, wall_xs = [팀][겹] 벽 x (m), half = 팀별 벽 반 길이 (m)
func set_jails(cells: Array, walls: Array, wall_xs: Array, half: Array) -> void:
	var key := str(cells)
	if key != _jail_key:
		_jail_key = key
		if _jail_root:
			_jail_root.queue_free()
		_jail_root = Node3D.new()
		add_child(_jail_root)
		_walls = [[], []]
		var cell_r := Tuning.JAIL_CELL * 0.05
		for c: Vector3 in cells:
			var team := int(c.z)
			var mat: ShaderMaterial = _floor_mat.duplicate()
			mat.set_shader_parameter("center", Vector2(c.x, c.y))
			mat.set_shader_parameter("radius", cell_r)
			var disc := MeshKit.add(_jail_root, MeshKit.cylinder(cell_r, cell_r, PLATFORM_HEIGHT, 24), Vector3(c.x, -PLATFORM_HEIGHT / 2.0, c.y), mat)
			disc.name = "JailFloor"
			var tint: Color = Look.TEAM_COLORS[team].darkened(0.2)
			for k in 12:   # 쇠창살 (팀 색, 뚜껑 없이 → 안의 캐릭터가 보인다)
				var a := TAU * k / 12.0
				MeshKit.add(_jail_root, MeshKit.cylinder(0.025, 0.025, 0.8, 6), Vector3(c.x + cos(a) * cell_r, 0.4, c.y + sin(a) * cell_r), MeshKit.toon_material(tint, false))
		if not cells.is_empty():
			for t in 2:
				for layer in Tuning.JAIL_WALLS:
					var len_m: float = half[t] * 2.0
					var shade := Color("#9a8f7d").lerp(Look.TEAM_COLORS[t], 0.25 + 0.1 * layer)
					var wall := MeshKit.add(_jail_root, MeshKit.box(Vector3(0.24, 0.6, len_m)), Vector3(wall_xs[t][layer], 0.3, 0.0), MeshKit.toon_material(shade))
					_walls[t].append(wall)
	for t in 2:
		for layer in _walls[t].size():
			(_walls[t][layer] as Node3D).visible = layer < int(walls[t])


## 통통 버섯이 밟히면 갓이 출렁 (화면 연출)
func bounce_mushroom(at: Vector3) -> void:
	for p in _pools:
		if p.name.begins_with("Mushroom") and Vector2(p.position.x, p.position.z).distance_to(Vector2(at.x, at.z)) < 0.3:
			var tw := p.create_tween()
			tw.tween_property(p, "scale", Vector3(1.25, 0.6, 1.25), 0.06)
			tw.tween_property(p, "scale", Vector3(0.9, 1.25, 0.9), 0.1)
			tw.tween_property(p, "scale", Vector3.ONE, 0.15)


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
	var blink_on := 1.0 if warning and fmod(Time.get_ticks_msec() / 1000.0, 0.4) < 0.2 else 0.0
	if not _rings.is_empty():   # 결투장: 경기장마다 같은 비율로 줄고, 조명은 경기장 둘레에 나눠 단다
		var k := radius / (Tuning.ARENA_RADIUS * 0.05)
		for i in _rings.size():
			var b := _ring_bases[i]
			_rings[i].scale = Vector3(b.z * k, 1.0, b.z * k)
			var mat := _rings[i].material_override as ShaderMaterial
			mat.set_shader_parameter("radius", b.z * k)
			mat.set_shader_parameter("warning", blink_on)
		for i in _edge_lights.size():
			var b2 := _ring_bases[i % _ring_bases.size()]
			var a2 := TAU * i / _edge_lights.size() + i
			_edge_lights[i].position = Vector3(b2.x + cos(a2) * (b2.z * k + 0.6), 0.2, b2.y + sin(a2) * (b2.z * k + 0.6))
		return
	if _hole and _hole.visible:   # 도넛 구멍도 아레나와 같은 비율로 줄어든다
		var hr := Terrain.hole_radius(radius / 0.05) * 0.05
		_hole.scale = Vector3(hr, 1.0, hr)
	for i in _pools.size():   # 발판이 줄어 웅덩이가 밖으로 나가면 숨긴다
		var c: Vector3 = _pool_centers[i]
		_pools[i].visible = Vector2(c.x, c.y).length() < radius - c.z * 0.3
	_floor_mat.set_shader_parameter("radius", radius)
	var blink := 1.0 if warning and fmod(Time.get_ticks_msec() / 1000.0, 0.4) < 0.2 else 0.0
	_floor_mat.set_shader_parameter("warning", blink)
	for i in _edge_lights.size():
		var a := TAU * i / _edge_lights.size()
		_edge_lights[i].position = Vector3(cos(a) * (radius + 0.6), 0.2, sin(a) * (radius + 0.6))
