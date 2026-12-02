class_name WorldView3D
extends Control
## 3D를 도트처럼 보여주는 게임 화면.
##
##   [SubViewportContainer] ← 화면 전체. 안의 SubViewport를 Nearest로 확대해서 보여준다
##     [SubViewport 640×360] ← 여기서 3D를 "낮은 해상도"로 렌더링 → 확대되면 도트가 된다
##        카메라(직교, 고정) · 조명 · 아레나 · 마법사들 · 투사체
##        WorldOverlay (이름·체력바, 같은 해상도라 픽셀이 맞는다)
##
## 규칙은 2D(시뮬 좌표)로 계산되고, 여기서 (x, 0, y) 3D 좌표로 옮겨 그린다.
## game.gd가 쓰는 함수는 2D 화면(WorldView2D)과 똑같다: render / play_event / show_move_marker /
## show_aim / screen_to_world / world_to_screen

const UNIT := 0.05                 ## 시뮬 1단위 = 5cm (아레나 반지름 150 → 7.5m)
const CAMERA_PITCH := 42.0         ## 내려다보는 각도 (도). 낮을수록 캐릭터 얼굴·몸이 잘 보인다
const CAMERA_SIZE := 15.0          ## 화면 세로에 보이는 높이 (m). 작을수록 확대. 월드 끝까지 보이게
const MODEL_SCALE := 1.3           ## 캐릭터를 판정 크기보다 크게 그린다 (작으면 안 읽힌다)
const CAMERA_TARGET := Vector3(0, 0, 0.9)    ## 화면 아래 HUD를 피하려고 시선을 살짝 아래로
const AMBIENT := Color("#4a4266")  ## 그늘 색 (보랏빛 그림자)
const SUN_COLOR := Color("#fff1dc")

var _container: SubViewportContainer
var _viewport: SubViewport
var _camera: Camera3D
var _arena: Arena3D
var _players_root: Node3D
var _projectiles_root: Node3D
var _overlay: WorldOverlay
var _models := {}          ## {id: WizardModel}
var _projectile_nodes := {}   ## {id: Node3D}
var _frame := {}
var _shake := 0.0


static func to3d(p: Vector2, height: float = 0.0) -> Vector3:
	return Vector3((p.x - Tuning.ARENA_CENTER.x) * UNIT, height, (p.y - Tuning.ARENA_CENTER.y) * UNIT)


static func to2d(v: Vector3) -> Vector2:
	return Vector2(v.x / UNIT + Tuning.ARENA_CENTER.x, v.z / UNIT + Tuning.ARENA_CENTER.y)


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE

	_container = SubViewportContainer.new()
	_container.stretch = true
	_container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_container.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	add_child(_container)
	_container.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	_viewport = SubViewport.new()
	_viewport.own_world_3d = true
	_viewport.msaa_3d = Viewport.MSAA_DISABLED
	_viewport.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
	_viewport.handle_input_locally = false
	_viewport.canvas_item_default_texture_filter = Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_NEAREST
	_container.add_child(_viewport)

	_build_world()

	_overlay = WorldOverlay.new()
	_overlay.view = self
	_viewport.add_child(_overlay)


func _build_world() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("#2a0806")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = AMBIENT
	env.ambient_light_energy = 1.0
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	var world_env := WorldEnvironment.new()
	world_env.environment = env
	_viewport.add_child(world_env)

	var sun := DirectionalLight3D.new()
	sun.light_color = SUN_COLOR
	sun.light_energy = 1.0
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	sun.directional_shadow_max_distance = 40.0
	sun.shadow_bias = 0.03
	sun.shadow_normal_bias = 1.0
	_viewport.add_child(sun)
	sun.look_at_from_position(Vector3(-5, 9, 4), Vector3.ZERO)  # 왼쪽 위 앞에서 비춘다 → 그림자는 오른쪽 뒤로

	_camera = Camera3D.new()
	_camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	_camera.size = CAMERA_SIZE
	_camera.keep_aspect = Camera3D.KEEP_HEIGHT
	_camera.near = 0.1
	_camera.far = 100.0
	_viewport.add_child(_camera)
	var pitch := deg_to_rad(CAMERA_PITCH)
	_camera.look_at_from_position(CAMERA_TARGET + Vector3(0, sin(pitch), cos(pitch)) * 40.0, CAMERA_TARGET)

	_arena = Arena3D.new()
	_viewport.add_child(_arena)
	_players_root = Node3D.new()
	_viewport.add_child(_players_root)
	_projectiles_root = Node3D.new()
	_viewport.add_child(_projectiles_root)


# ─────────────────────────── 좌표 변환 ───────────────────────────

## 시뮬 좌표 + 높이(m) → 화면 좌표 (SubViewport = 이 Control과 같은 크기라 그대로 쓸 수 있다)
func project(world_pos: Vector2, height: float = 0.0) -> Vector2:
	return _camera.unproject_position(to3d(world_pos, height))


func world_to_screen(world_pos: Vector2) -> Vector2:
	return project(world_pos) + _container.position


## 화면 좌표 → 바닥(높이 0)의 시뮬 좌표. 카메라에서 광선을 쏴서 바닥과 만나는 점을 구한다
func screen_to_world(screen_pos: Vector2) -> Vector2:
	var p := screen_pos - _container.position
	var from := _camera.project_ray_origin(p)
	var dir := _camera.project_ray_normal(p)
	if absf(dir.y) < 0.0001:
		return Tuning.ARENA_CENTER
	return to2d(from + dir * (-from.y / dir.y))


## 시뮬 1단위가 화면에서 몇 픽셀인가 (가로 기준)
func pixels_per_unit() -> float:
	return _viewport.size.y / _camera.size * UNIT


## 바닥의 원이 화면에서 세로로 얼마나 납작해 보이나
func ground_squash() -> float:
	return sin(deg_to_rad(CAMERA_PITCH))


# ─────────────────────────── game.gd가 부르는 함수 ───────────────────────────

func render(frame: Dictionary, roster: Dictionary, me: int, delta: float) -> void:
	_frame = frame
	_arena.set_state(float(frame.get("ar", Tuning.ARENA_RADIUS)) * UNIT, frame.get("aw", false))
	_sync_players(frame.get("p", {}), roster, delta)
	_sync_projectiles(frame.get("j", {}))
	_overlay.update_state(frame, roster, me, delta)
	_update_shake(delta)


func play_event(ev: Dictionary) -> void:
	match ev["type"]:
		"hit":
			var model: WizardModel = _models.get(ev["id"])
			if model:
				var d: Vector2 = ev["dir"]
				model.hit(Vector3(d.x, 0, d.y))
			_overlay.add_effect({"kind": "ring", "pos": ev["pos"], "life": 0.25, "color": Color.WHITE, "size": 14.0})
		"clash":
			_overlay.add_effect({"kind": "ring", "pos": ev["pos"], "life": 0.35, "color": Color("#ffb347"), "size": 18.0})
		"fizzle":
			_overlay.add_effect({"kind": "ring", "pos": ev["pos"], "life": 0.2, "color": Color(1, 1, 1, 0.5), "size": 6.0})
		"death":
			_overlay.add_effect({"kind": "ring", "pos": ev["pos"], "life": 0.7, "color": Color("#ff7a1a"), "size": 30.0})
		"lightning":
			_overlay.add_effect({"kind": "bolt", "from": ev["from"], "to": ev["to"], "life": 0.2, "color": Look.SPELL_COLORS[Tuning.Spell.LIGHTNING], "seed": randi()})
		"blink":
			var c: Color = Look.SPELL_COLORS[Tuning.Spell.BLINK]
			_overlay.add_effect({"kind": "ring", "pos": ev["from"], "life": 0.3, "color": c, "size": 14.0})
			_overlay.add_effect({"kind": "ring", "pos": ev["to"], "life": 0.3, "color": c, "size": 14.0})
		"reflect":
			_overlay.add_effect({"kind": "ring", "pos": ev["pos"], "life": 0.25, "color": Look.SPELL_COLORS[Tuning.Spell.REFLECT], "size": 12.0})


func show_move_marker(world_pos: Vector2) -> void:
	_overlay.add_effect({"kind": "marker", "pos": world_pos, "life": 0.35, "color": Color(0.55, 1.0, 0.55)})


func show_aim(spell: int, dir: Vector2, active: bool) -> void:
	_overlay.set_aim(spell, dir, active)


## 화면 흔들림 (정수 픽셀 단위로 흔들어야 도트가 뭉개지지 않는다)
func shake(strength: float) -> void:
	_shake = maxf(_shake, strength)


# ─────────────────────────── 동기화 ───────────────────────────

func _sync_players(players: Dictionary, roster: Dictionary, delta: float) -> void:
	for id: int in players:
		var entry: Dictionary = players[id]
		var model: WizardModel = _models.get(id)
		if model == null:
			model = WizardModel.new(Look.player_color(roster, id))
			model.scale = Vector3.ONE * MODEL_SCALE
			_players_root.add_child(model)
			_models[id] = model
		model.visible = (int(entry["fl"]) & PlayerState.FLAG_ALIVE) != 0
		model.position = to3d(entry["pos"])
		model.update_state(entry, delta)
	for id: int in _models.keys():
		if not players.has(id):
			_models[id].queue_free()
			_models.erase(id)


func _sync_projectiles(projectiles: Dictionary) -> void:
	for id: int in projectiles:
		var j: Dictionary = projectiles[id]
		var node: Node3D = _projectile_nodes.get(id)
		if node == null:
			node = _make_projectile(int(j["k"]))
			_projectiles_root.add_child(node)
			_projectile_nodes[id] = node
		node.position = to3d(j["pos"], 0.55)
	for id: int in _projectile_nodes.keys():
		if not projectiles.has(id):
			_projectile_nodes[id].queue_free()
			_projectile_nodes.erase(id)


func _make_projectile(kind: int) -> Node3D:
	var c: Color = Look.SPELL_COLORS.get(kind, Color.WHITE)
	var root := Node3D.new()
	var core := MeshKit.add(root, MeshKit.sphere(0.13, 8), Vector3.ZERO, MeshKit.glow_material(c.lightened(0.75)))
	core.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var halo := MeshKit.add(root, MeshKit.sphere(0.24, 10), Vector3.ZERO, MeshKit.glow_material(c))
	halo.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	halo.sorting_offset = -1.0
	var light := OmniLight3D.new()
	light.light_color = c
	light.light_energy = 1.0
	light.omni_range = 1.6
	root.add_child(light)
	return root


func _update_shake(delta: float) -> void:
	_shake = maxf(0.0, _shake - delta * 12.0)
	var amount := roundi(_shake)
	_container.position = Vector2(randi_range(-amount, amount), randi_range(-amount, amount)) if amount > 0 else Vector2.ZERO
