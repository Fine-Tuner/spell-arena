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
const CAMERA_SIZE_MOBILE := 9.5    ## 모바일 가로: 폰 화면이 작아서 1.6배 확대하고, 대신 카메라가 내 캐릭터를 따라간다
const CAMERA_WIDTH_PORTRAIT := 8.2 ## 모바일 세로: 화면 "가로"에 보이는 폭(m). 세로로는 아레나 전체가 보인다
const FOLLOW_SPEED := 8.0          ## 모바일 카메라가 크게 튄 내 캐릭터(점멸·부활)를 따라잡는 빠르기
const FOLLOW_EXTRA_TOP := 3.0       ## 모바일 카메라가 PC 화면 범위보다 위로 더 갈 수 있는 거리 (m, 위쪽 UI 높이만큼)
const PORTRAIT_FOLLOW_Y := 3.0      ## 세로 화면에서 위아래로 따라가는 거리 (m)
const FOLLOW_EXTRA_BOTTOM := 0.8    ## 아래로 더 갈 수 있는 거리 (m)
const FOLLOW_SNAP_DISTANCE := 0.4  ## 이보다 가까우면 카메라를 캐릭터에 딱 붙인다 (m)
const MOTION_MOBILE := 0.45       ## 모바일: 걸을 때 몸·팔 흔들림 배율 (확대된 화면에서 꿈틀거려 보이지 않게)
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
var _fx: Fx3D
var _overlay: WorldOverlay
var _roster := {}
var _me := 0
var _models := {}          ## {id: WizardModel}
var _projectile_nodes := {}   ## {id: Node3D}
var _pickup_nodes := {}       ## {id: Node3D} 보급 상자
var _meteor_nodes := {}       ## {id: Node3D} 떨어지는 운석
var _clone_models := {}       ## {id: WizardModel} 그림자 분신
var _bomb_nodes := {}         ## {player id: Node3D} 머리 위 폭탄
var _orb_nodes := {}          ## {player id: Node3D} 화염 구슬 증강
var _orb_tick := -1.0
var _frog_nodes: Array[Node3D] = []
var _tagger: Node3D           ## 무궁화 술래 석상
var _tagger_eyes: Array[MeshInstance3D] = []
var _tagger_light: OmniLight3D
var _tagger_yaw := PI
var _last_bomb_second := {}
var _punch := 0.0             ## 처치 순간 화면이 살짝 확대됐다 돌아온다
var _arena_kind := -1
var _arena_pools_key := ""
var _arena_jail_empty := true
var _env: Environment
var _bubble_timer := 0.0
var _frame := {}
var _shake := 0.0
var show_tags := true      ## 이름·체력바 표시 (메뉴 배경에서는 끈다)
var _follow := false       ## 모바일 확대 카메라 (set_mobile_camera)
var _follow_offset := Vector2.ZERO   ## 카메라 평면에서 화면 중심을 옮긴 양 (m, x=오른쪽 y=위). 부드럽게 따라가는 값
var _follow_goal := Vector2.ZERO     ## 카메라가 가려는 곳 = 내 캐릭터 (같은 단위)
var _shake_px := Vector2i.ZERO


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
	_env = env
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
	_fx = Fx3D.new()
	_viewport.add_child(_fx)


# ─────────────────────────── 좌표 변환 ───────────────────────────

## 모바일: 확대 + 내 캐릭터 따라가기. 끄면 PC처럼 아레나 전체를 고정으로 보여준다.
## 모델을 전부 지운다 (다음 render에서 roster대로 다시 만든다). 메뉴에서 모자를 바꿨을 때 미리 보기용
func reset_models() -> void:
	for model: Node in _models.values():
		model.queue_free()
	_models.clear()


## 카메라 모양: PC = 세로 15m 고정, 모바일 가로 = 세로 9.5m(확대), 모바일 세로 = 가로 9m 고정(세로로 길게 보인다).
## 처치 순간 살짝 확대(_punch)도 여기서
func _apply_camera_shape() -> void:
	var portrait := _follow and _viewport.size.y > _viewport.size.x
	_camera.keep_aspect = Camera3D.KEEP_WIDTH if portrait else Camera3D.KEEP_HEIGHT
	var base_size := (CAMERA_WIDTH_PORTRAIT if portrait else CAMERA_SIZE_MOBILE) if _follow else CAMERA_SIZE
	_camera.size = base_size * (1.0 - 0.05 * _punch * _punch)


## 화면 세로에 보이는 높이(m). 세로 모드는 가로를 고정하니까 비율로 구한다
func _vertical_extent() -> float:
	if _camera.keep_aspect == Camera3D.KEEP_HEIGHT:
		return _camera.size
	return _camera.size * float(_viewport.size.y) / maxf(float(_viewport.size.x), 1.0)


func _meters_per_pixel() -> float:
	return _vertical_extent() / maxf(float(_viewport.size.y), 1.0)


func set_mobile_camera(on: bool) -> void:
	_follow = on
	_follow_offset = Vector2.ZERO
	_follow_goal = Vector2.ZERO
	for model: WizardModel in _models.values():
		model.motion = MOTION_MOBILE if on else 1.0
	_apply_camera_offset()


## 시뮬 좌표 + 높이(m) → 화면 좌표 (SubViewport = 이 Control과 같은 크기라 그대로 쓸 수 있다)
func project(world_pos: Vector2, height: float = 0.0) -> Vector2:
	return _camera.unproject_position(to3d(world_pos, height))


## 시뮬 좌표 → 실제 화면 좌표 (렌더링 영역 여백·소수점 이동까지 반영. 터치·마우스와 같은 좌표)
## 캐릭터에 붙는 표시(이름·체력바)용: 몸과 똑같이 픽셀에 맞춘 발 위치 + 높이만큼(정수 픽셀).
## 각각 따로 반올림하면 걷는 동안 체력바가 몸에 대해 1픽셀씩 들썩인다
func project_on_grid(world_pos: Vector2, height: float) -> Vector2:
	var foot := project(world_pos)
	return foot.round() + (project(world_pos, height) - foot).round()


func world_to_screen(world_pos: Vector2) -> Vector2:
	return project(world_pos) + _container.position


## 화면 좌표 → 바닥(높이 0)의 시뮬 좌표. 카메라에서 광선을 쏴서 바닥과 만나는 점을 구한다
func screen_to_world(screen_pos: Vector2) -> Vector2:
	screen_pos -= _container.position
	var from := _camera.project_ray_origin(screen_pos)
	var dir := _camera.project_ray_normal(screen_pos)
	if absf(dir.y) < 0.0001:
		return Tuning.ARENA_CENTER
	return to2d(from + dir * (-from.y / dir.y))


## 시뮬 1단위가 화면에서 몇 픽셀인가 (가로 기준)
func pixels_per_unit() -> float:
	return _viewport.size.y / _vertical_extent() * UNIT


## 바닥의 원이 화면에서 세로로 얼마나 납작해 보이나
func ground_squash() -> float:
	return sin(deg_to_rad(CAMERA_PITCH))


# ─────────────────────────── game.gd가 부르는 함수 ───────────────────────────

func render(frame: Dictionary, roster: Dictionary, me: int, delta: float) -> void:
	_frame = frame
	_roster = roster
	_me = me
	_apply_camera_shape()
	var radius_m := float(frame.get("ar", Tuning.ARENA_RADIUS)) * UNIT
	_arena.set_state(radius_m, frame.get("aw", false))
	_fx.arena_radius = radius_m
	# 카메라를 먼저 옮긴다: 캐릭터를 "이번 프레임 카메라" 기준 픽셀에 맞춰 놓아야 하므로
	_update_follow(frame.get("p", {}), delta)
	_update_shake(delta)
	_sync_arena(frame, delta)
	_sync_players(frame.get("p", {}), roster, delta)
	_sync_projectiles(frame.get("j", {}))
	_sync_pickups(frame.get("pk", {}))
	_sync_meteors(frame.get("mt", {}))
	_sync_clones(frame, roster, delta)
	_sync_extras(frame, roster, delta)
	_sync_frogs(frame.get("fg", []), delta)
	_sync_tagger(frame, delta)
	_punch = maxf(0.0, _punch - delta * 4.0)
	_overlay.update_state(frame, roster, me, delta)


func play_event(ev: Dictionary) -> void:
	match ev["type"]:
		"hit":
			var d: Vector2 = ev["dir"]
			var dir3 := Vector3(d.x, 0, d.y)
			var model: WizardModel = _models.get(ev["id"])
			if model:
				model.hit(dir3)
			var c: Color = Look.SPELL_COLORS.get(int(ev.get("spell", 0)), Color.WHITE)
			var crit: bool = ev.get("crit", false)   # 치명타: 금빛 별 + 큰 숫자 + 더 센 흔들림
			_fx.impact(to3d(ev["pos"], 0.6), c, dir3, 1.0)
			_overlay.add_effect({"kind": "shock", "pos": ev["pos"], "life": 0.3, "color": c.lightened(0.3), "size": 20.0})
			if crit:
				_fx.crit_burst(to3d(ev["pos"], 0.7), dir3)
				_fx.flash(to3d(ev["pos"], 0.7), Look.CRIT_COLOR, 1.6, 0.14)
				_overlay.add_effect({"kind": "ring", "pos": ev["pos"], "life": 0.4, "color": Look.CRIT_COLOR, "size": 28.0})
				_overlay.add_effect({"kind": "stars", "pos": ev["pos"], "life": 0.45, "color": Look.CRIT_COLOR, "seed": randi()})
			var fight := int(_frame.get("ph", 0)) == Tuning.Phase.FIGHT
			if fight or crit:  # 대기실은 데미지가 없으니 숫자 없이 "치명타!"만
				_overlay.add_effect({"kind": "number", "pos": ev["pos"], "life": 0.9 if crit else 0.7, "crit": crit,
					"color": Look.CRIT_COLOR if crit else c.lightened(0.4), "text": str(roundi(ev.get("dmg", 0.0))) if fight else ""})
			if ev["id"] == _me or ev.get("by", 0) == _me:
				shake(4.0 if crit else 2.0)
		"wall_break":   # 결투장 감옥 벽 한 겹이 깨짐
			_fx.impact(to3d(ev["pos"], 0.4), Color("#c9b99a"), Vector3.ZERO, 1.8)
			_overlay.add_effect({"kind": "text", "pos": ev["pos"], "life": 1.0, "color": Color("#ffe14d"),
				"text": "벽 %d겹 남음" % int(ev["left"]) if int(ev["left"]) > 0 else "감옥 열림!"})
			shake(2.0)
		"jail_hit":
			_overlay.add_effect({"kind": "text", "pos": ev["pos"], "life": 1.2, "color": Color("#ff5a5a"), "text": "감옥 저격!"})
			shake(3.0)
		"jail_out":
			_overlay.add_effect({"kind": "text", "pos": ev["pos"], "life": 1.2, "color": Color("#ffe14d"), "text": "출전!"})
		"clash":
			_fx.impact(to3d(ev["pos"], 0.55), Color("#ffb347"), Vector3.ZERO, 1.3)
			_overlay.add_effect({"kind": "shock", "pos": ev["pos"], "life": 0.4, "color": Color("#ffb347"), "size": 26.0})
		"cast":
			var caster: WizardModel = _models.get(ev["id"])
			if caster and caster.visible:
				caster.cast_pop()
				var cc: Color = Look.SPELL_COLORS.get(int(ev["spell"]), Color.WHITE)
				_fx.flash(caster.orb_position(), cc, 0.55, 0.07)   # 쏘는 순간 지팡이 끝 번쩍
				var cd: Vector2 = ev.get("dir", Vector2.ZERO)
				_fx.burst(caster.orb_position(), cc, 10, 3.0, 0.25, Vector3(cd.x, 0.3, cd.y) if cd != Vector2.ZERO else Vector3.UP, 40.0, 0.0)
		"fizzle":
			_fx.burst(to3d(ev["pos"], 0.55), Look.SPELL_COLORS.get(int(ev.get("spell", 0)), Color.WHITE), 6, 1.0, 0.3)
		"death":
			var in_lava: bool = ev.get("lava", true)
			var victim: WizardModel = _models.get(ev["id"])
			var fall: bool = ev.get("fall", false)
			if victim:
				victim.die(in_lava and not fall, fall)
			if fall:   # 낭떠러지: 떨어지며 보라 빛 꼬리
				_fx.burst(to3d(ev["pos"], 0.4), Color("#9b6bff"), 18, 2.0, 0.7, Vector3.DOWN, 40.0, -6.0, 1.2)
				_overlay.add_effect({"kind": "shock", "pos": ev["pos"], "life": 0.4, "color": Color("#9b6bff"), "size": 22.0})
			elif in_lava:
				_fx.lava_death(to3d(ev["pos"]), Look.player_color(_roster, ev["id"]), Look.hat_style(int(_roster.get(ev["id"], {}).get("lk", 0))))
				_fx.flash(to3d(ev["pos"], 0.3), Color("#ff7a1a"), 1.8, 0.16)
				_overlay.add_effect({"kind": "shock", "pos": ev["pos"], "life": 0.5, "color": Color("#ffb347"), "size": 34.0})
			else:
				_fx.burst(to3d(ev["pos"], 0.6), Color("#d8d0e8"), 20, 2.5, 0.7, Vector3.UP, 90.0, 1.0, 1.4)
				_fx.burst(to3d(ev["pos"], 0.6), Look.player_color(_roster, ev["id"]), 14, 3.5, 0.5)
			shake(4.0 if ev["id"] == _me else 2.0)
			if int(ev.get("by", 0)) == _me and ev["id"] != _me:   # 내가 처치: 화면이 쿵 + 살짝 확대
				shake(6.0)
				_punch = 1.0
				_fx.burst(to3d(ev["pos"], 0.8), Color("#ffd84d"), 30, 6.0, 0.7, Vector3.UP, 180.0, -5.0, 1.4)
			if int(ev.get("multi", 0)) >= 2:
				_fx.light_pillar(to3d(ev["pos"]), Color("#ff9a3c"), 4.0, 0.5)
		"lightning":
			var c: Color = Look.SPELL_COLORS[Tuning.Spell.LIGHTNING]
			_overlay.add_effect({"kind": "bolt", "from": ev["from"], "to": ev["to"], "life": 0.26, "color": c, "seed": randi()})
			_fx.flash(to3d(ev["from"], 0.55), c, 0.6, 0.08)
			_fx.impact(to3d(ev["to"], 0.55), c, Vector3.ZERO, 0.8)
			_overlay.add_effect({"kind": "shock", "pos": ev["to"], "life": 0.25, "color": c, "size": 16.0})
		"blink":
			var c: Color = Look.SPELL_COLORS[Tuning.Spell.BLINK]
			_fx.burst(to3d(ev["from"], 0.5), c, 22, 1.8, 0.55, Vector3.UP, 60.0, 2.5)
			_fx.light_pillar(to3d(ev["from"]), c, 1.6, 0.2)
			_fx.light_pillar(to3d(ev["to"]), c, 2.0, 0.26)
			_fx.flash(to3d(ev["to"], 0.5), c, 0.9, 0.1)
			_fx.burst(to3d(ev["to"], 0.5), c, 20, 3.0, 0.4)
			_overlay.add_effect({"kind": "shock", "pos": ev["to"], "life": 0.32, "color": c, "size": 18.0})
		"reflect":
			var rc: Color = Look.SPELL_COLORS[Tuning.Spell.REFLECT]
			_fx.flash(to3d(ev["pos"], 0.6), rc, 1.1, 0.1)
			_fx.burst(to3d(ev["pos"], 0.6), rc, 18, 4.0, 0.35)
			_overlay.add_effect({"kind": "shock", "pos": ev["pos"], "life": 0.3, "color": rc, "size": 22.0})
		"supply":
			_overlay.add_effect({"kind": "shock", "pos": ev["pos"], "life": 0.5, "color": Look.NEUTRAL_CRATE, "size": 16.0})
		"supply_land":
			var lc: Color = Look.NEUTRAL_CRATE
			_fx.burst(to3d(ev["pos"], 0.1), Color("#c9b79a"), 16, 2.5, 0.5, Vector3.UP, 70.0, -8.0, 1.2)
			_fx.flash(to3d(ev["pos"], 0.4), lc, 0.9, 0.1)
			_overlay.add_effect({"kind": "shock", "pos": ev["pos"], "life": 0.35, "color": lc, "size": 20.0})
		"pickup":
			var pc: Color = Look.BUFF_COLORS[int(ev["kind"])]
			if int(ev["kind"]) == Tuning.Buff.DUD:   # 꽝: 회색 연기만 펑
				_overlay.add_sheet("dud_poof", ev["pos"], 0.0)
				_overlay.add_effect({"kind": "text", "pos": ev["pos"], "life": 1.0, "color": Color("#c9c4d6"), "text": "꽝!"})
				return
			_overlay.add_sheet("pickup_burst", ev["pos"], 0.0, pc.lightened(0.3))
			if int(ev["kind"]) == Tuning.Buff.GOLD:
				_fx.burst(to3d(ev["pos"], 0.6), Color("#ffcf3d"), 30, 5.0, 0.8, Vector3.UP, 50.0, -8.0, 1.3)
				_overlay.add_effect({"kind": "text", "pos": ev["pos"] + Vector2(0, -10), "life": 1.4, "color": Color("#ffcf3d"), "text": "+%dG" % Tuning.GOLD_BOX})
			_overlay.add_effect({"kind": "text", "pos": ev["pos"], "life": 1.1, "color": pc.lightened(0.2), "text": Tuning.BUFF_NAMES[int(ev["kind"])] + "!"})
			_fx.flash(to3d(ev["pos"], 0.7), pc, 1.4, 0.14)
			_fx.burst(to3d(ev["pos"], 0.6), pc, 30, 4.0, 0.6, Vector3.UP, 180.0, -3.0, 1.2)
			_fx.light_pillar(to3d(ev["pos"]), pc, 2.4, 0.3)
			_overlay.add_effect({"kind": "shock", "pos": ev["pos"], "life": 0.4, "color": pc, "size": 26.0})
		"meteor":
			var mc := Color("#ff7a1a")
			_fx.flash(to3d(ev["pos"], 0.4), mc, 2.4, 0.16)
			_fx.impact(to3d(ev["pos"], 0.3), mc, Vector3.ZERO, 1.8)
			_fx.burst(to3d(ev["pos"], 0.1), Color("#5a4a5e"), 16, 3.0, 0.9, Vector3.UP, 60.0, -10.0, 1.6)
			_overlay.add_effect({"kind": "shock", "pos": ev["pos"], "life": 0.45, "color": mc, "size": Tuning.METEOR_RADIUS * 1.2})
			shake(3.0)
		"clone_pop":
			_overlay.add_sheet("clone_poof", ev["pos"], 0.0)
		# ── M17 새 맵·유별난 증강 ──
		"thunder", "storm_strike":
			_overlay.add_effect({"kind": "bolt", "from": (ev["pos"] as Vector2) + Vector2(-18, -110), "to": ev["pos"], "life": 0.3, "color": Color("#fff07a"), "seed": randi()})
			_fx.flash(to3d(ev["pos"], 0.4), Color("#fff07a"), 2.0, 0.12)
			_overlay.add_effect({"kind": "shock", "pos": ev["pos"], "life": 0.35, "color": Color("#fff07a"), "size": Tuning.STORM_BOLT_RADIUS})
			shake(2.0)
		"bounce":
			_arena.bounce_mushroom(to3d(ev["pos"]))
			_overlay.add_effect({"kind": "text", "pos": ev["pos"], "life": 0.8, "color": Color("#ff6aa8"), "text": "띠용!"})
		"vortex":
			_fx.flash(to3d(ev["pos"], 0.5), Color("#7a3dff"), 1.4, 0.12)
		"split":
			_fx.burst(to3d(ev["pos"], 0.5), SPELL_FIRE, 14, 3.0, 0.3)
		"boomerang":
			_overlay.add_effect({"kind": "text", "pos": ev["pos"], "life": 0.7, "color": SPELL_FIRE, "text": "부메랑!"})
		"mine", "last_will":
			_overlay.add_sheet("bomb_pow", ev["pos"], 0.4)
			_fx.flash(to3d(ev["pos"], 0.5), Color("#ffb347"), 2.0, 0.14)
			_overlay.add_effect({"kind": "text", "pos": ev["pos"], "life": 1.0, "color": Color("#ff8a2a"), "text": "자폭!" if ev["type"] == "last_will" else "지뢰!"})
			shake(3.0)
		"rewind":
			_fx.light_pillar(to3d(ev["from"]), Color("#7dffd8"), 2.5, 0.3)
			_fx.light_pillar(to3d(ev["to"]), Color("#7dffd8"), 3.5, 0.5)
			_overlay.add_effect({"kind": "tracer", "from": ev["from"], "to": ev["to"], "life": 0.4, "color": Color("#7dffd8")})
			_overlay.add_effect({"kind": "text", "pos": ev["to"], "life": 1.2, "color": Color("#7dffd8"), "text": "되감기!"})
		"gamble":
			_overlay.add_effect({"kind": "text", "pos": ev["pos"], "life": 0.9, "color": Color("#ffcf3d") if ev["win"] else Color("#9a96a8"), "text": "대박!" if ev["win"] else "쪽박..."})
		"crit_reset":
			_overlay.add_effect({"kind": "text", "pos": ev["pos"], "life": 1.0, "color": Look.CRIT_COLOR, "text": "쿨 초기화!"})
		"chaos":
			_overlay.add_effect({"kind": "text", "pos": ev["pos"], "life": 1.0, "color": Color("#e07dff"), "text": "변덕!"})
		"quake":
			shake(7.0)
			for i in 12:
				var qa := TAU * i / 12.0
				_fx.burst(to3d(Tuning.ARENA_CENTER + Vector2.from_angle(qa) * 90.0, 0.1), Color("#8a7a68"), 8, 3.0, 0.7, Vector3.UP, 50.0, -8.0, 1.2)
			_overlay.add_effect({"kind": "text", "pos": Tuning.ARENA_CENTER, "life": 1.4, "color": Color("#ffb347"), "text": "지진!!"})
		"ult":   # [F] 극한의 공격: 앞쪽 부채꼴로 거대한 폭발
			var ud: Vector2 = ev["dir"]
			_overlay.add_effect({"kind": "cone", "pos": ev["pos"], "dir": ud, "life": 0.35, "color": Color("#ff5a3c"), "size": Tuning.ULT_RANGE})
			for i in 5:
				var up: Vector2 = (ev["pos"] as Vector2) + ud.rotated((i - 2) * 0.28) * Tuning.ULT_RANGE * 0.7
				_fx.burst(to3d(up, 0.5), Color("#ff7a3c"), 14, 4.0, 0.45, Vector3(ud.x, 0.3, ud.y), 40.0, -3.0, 1.3)
			_fx.flash(to3d(ev["pos"], 0.6), Color("#ffb347"), 2.4, 0.14)
			_overlay.add_effect({"kind": "text", "pos": ev["pos"], "life": 1.0, "color": Color("#ff5a3c"), "text": "극한의 공격!"})
			shake(5.0)
		"charge":
			var cdv: Vector2 = ev["dir"]
			_fx.burst(to3d(ev["pos"], 0.2), Color("#c9b79a"), 20, 3.0, 0.5, Vector3(-cdv.x, 0.3, -cdv.y), 40.0, -4.0, 1.2)
			_overlay.add_effect({"kind": "text", "pos": ev["pos"], "life": 0.7, "color": Color("#ffb347"), "text": "돌진!"})
		"bomb_land":
			_overlay.add_sheet("bomb_pow", ev["pos"], 0.4)
			_fx.flash(to3d(ev["pos"], 0.5), Color("#ffb347"), 2.6, 0.16)
			_overlay.add_effect({"kind": "shock", "pos": ev["pos"], "life": 0.5, "color": Color("#ff8a2a"), "size": Tuning.BOUNCE_RADIUS})
			shake(4.0)
		"bonus_box":
			_overlay.add_effect({"kind": "text", "pos": (ev["pos"] as Vector2) + Vector2(0, -14), "life": 1.2, "color": Color("#ffd84d"), "text": "덤!"})
		# ── M16 신비 상자 2탄·웃긴 증강 ──
		"confetti":
			_overlay.add_sheet("confetti", ev["pos"], 0.0)
			_fx.burst(to3d(ev["pos"], 0.5), Color("#ff7ad9"), 30, 5.0, 0.9, Vector3.UP, 70.0, -4.0, 1.2)
			_fx.burst(to3d(ev["pos"], 0.5), Color("#7dd8ff"), 30, 5.0, 0.9, Vector3.UP, 70.0, -4.0, 1.2)
			_overlay.add_effect({"kind": "text", "pos": ev["pos"], "life": 1.2, "color": Color("#ff7ad9"), "text": "빵빠레~!"})
		"fart":
			_overlay.add_sheet("fart_poof", ev["pos"], 0.0)
			_overlay.add_effect({"kind": "text", "pos": ev["pos"], "life": 1.1, "color": Color("#9dff6a"), "text": "뿡!"})
		"swap":
			for k: String in ["pa", "pb"]:
				_fx.light_pillar(to3d(ev[k]), Color("#7dd8ff"), 3.0, 0.35)
				_fx.burst(to3d(ev[k], 0.6), Color("#7dd8ff"), 20, 3.0, 0.4)
				_overlay.add_effect({"kind": "text", "pos": ev[k], "life": 1.0, "color": Color("#7dd8ff"), "text": "슝?!"})
			shake(2.0)
		"freeze":
			for fid: int in _models:
				if fid != int(ev["id"]):
					var fm: WizardModel = _models[fid]
					_fx.burst(fm.position + Vector3(0, 0.6, 0), Color("#9fe6ff"), 16, 2.5, 0.5)
			_overlay.add_effect({"kind": "shock", "pos": Tuning.ARENA_CENTER, "life": 0.6, "color": Color("#9fe6ff"), "size": 160.0})
		"rocket":
			var rd: Vector2 = ev["dir"]
			_fx.burst(to3d(ev["pos"], 0.4), Color("#ff9a3c"), 18, 4.0, 0.4, Vector3(-rd.x, 0.2, -rd.y), 25.0, 0.0, 1.2)
			_fx.flash(to3d(ev["pos"], 0.4), Color("#ffcf5c"), 1.0, 0.08)
			_overlay.add_effect({"kind": "text", "pos": ev["pos"], "life": 0.6, "color": Color("#ff9a3c"), "text": "슝!"})
		"boing":
			_overlay.add_effect({"kind": "shock", "pos": ev["pos"], "life": 0.3, "color": Color("#9dff6a"), "size": 18.0})
			_overlay.add_effect({"kind": "text", "pos": ev["pos"], "life": 0.8, "color": Color("#9dff6a"), "text": "띠용!"})
		"wake":
			_overlay.add_effect({"kind": "text", "pos": ev["pos"], "life": 0.9, "color": Color("#a8a0ff"), "text": "깜짝!"})
		"slip":
			_overlay.add_effect({"kind": "text", "pos": ev["pos"], "life": 0.9, "color": Color("#ffe066"), "text": "미끌!"})
		"hex":
			_overlay.add_effect({"kind": "text", "pos": ev["pos"], "life": 0.9, "color": Color("#b04dff"), "text": "저주!"})
		"revenge":
			_overlay.add_effect({"kind": "tracer", "from": ev["from"], "to": ev["to"], "life": 0.35, "color": Color.WHITE})
			_overlay.add_sheet("clone_poof", ev["to"], 0.0, Color(0.9, 0.95, 1.0))
			_overlay.add_effect({"kind": "text", "pos": ev["to"], "life": 1.2, "color": Color("#e8f0ff"), "text": "복수다!"})
		"trampoline":
			_overlay.add_effect({"kind": "shock", "pos": ev["pos"], "life": 0.4, "color": Color("#7dd8ff"), "size": 22.0})
			_overlay.add_effect({"kind": "text", "pos": ev["pos"], "life": 1.0, "color": Color("#7dd8ff"), "text": "띠요옹~"})
		"doppel":
			_overlay.add_sheet("clone_poof", ev["pos"], 0.0)
		"santa":
			_overlay.add_effect({"kind": "text", "pos": ev["pos"], "life": 1.4, "color": Color("#ff6a6a"), "text": "산타 선물!"})
		"tornado_fling":
			_overlay.add_effect({"kind": "text", "pos": ev["pos"], "life": 0.9, "color": Color("#c9c4d6"), "text": "휘이잉~"})
		"tornado_end":
			_fx.burst(to3d(ev["pos"], 0.3), Color("#c9b79a"), 20, 3.0, 0.7, Vector3.UP, 70.0, -4.0, 1.3)
		"sneeze":
			var sd: Vector2 = ev["dir"]
			_fx.burst(to3d(ev["pos"], 0.9), Color("#f0f6ff"), 40, 9.0, 0.5, Vector3(sd.x, 0.1, sd.y), 40.0, -2.0, 1.4)
			_overlay.add_effect({"kind": "text", "pos": ev["pos"], "life": 1.2, "color": Color("#fff07a"), "text": "에취!!"})
			shake(3.0)

		"bomb_pass":
			_fx.burst(to3d(ev["pos"], 1.2), Look.BUFF_COLORS[Tuning.Buff.BOMB], 16, 3.0, 0.35)
			_overlay.add_effect({"kind": "shock", "pos": ev["pos"], "life": 0.3, "color": Color("#ff8a2a"), "size": 16.0})
		"bomb":
			_overlay.add_sheet("bomb_pow", ev["pos"], 0.5)
			_fx.flash(to3d(ev["pos"], 0.6), Color("#ffb347"), 3.0, 0.2)
			_fx.burst(to3d(ev["pos"], 0.3), Color("#5a4a5e"), 24, 4.0, 1.0, Vector3.UP, 70.0, -8.0, 1.8)
			_overlay.add_effect({"kind": "shock", "pos": ev["pos"], "life": 0.5, "color": Color("#ff8a2a"), "size": Tuning.BOMB_RADIUS})
			shake(6.0)
		"nova":
			var nc: Color = Look.SPELL_COLORS.get(int(ev.get("spell", 0)), Color.WHITE)
			_overlay.add_effect({"kind": "shock", "pos": ev["pos"], "life": 0.4, "color": nc, "size": float(ev.get("r", 30.0))})
			_fx.burst(to3d(ev["pos"], 0.3), nc, 22, 4.5, 0.4, Vector3.UP, 85.0, -4.0, 1.1)
			_fx.flash(to3d(ev["pos"], 0.4), nc, 1.2, 0.1)
		"phoenix":
			var fc := Color("#ff9a3c")
			_fx.light_pillar(to3d(ev["from"]), fc, 3.0, 0.3)
			_fx.light_pillar(to3d(ev["pos"]), Color("#ffe14d"), 5.0, 0.6)
			_fx.burst(to3d(ev["pos"], 0.5), fc, 40, 6.0, 0.9, Vector3.UP, 60.0, 2.0, 1.6)
			_fx.flash(to3d(ev["pos"], 0.8), Color("#ffe14d"), 2.6, 0.2)
			_overlay.add_effect({"kind": "shock", "pos": ev["pos"], "life": 0.6, "color": fc, "size": 40.0})
			shake(4.0)
		"meteor_call":
			_overlay.add_effect({"kind": "text", "pos": ev["pos"], "life": 1.0, "color": Color("#ff9a3c"), "text": "운석 소환!"})
		"frog_spit":
			var gc: Color = Look.SPELL_COLORS[Tuning.FROG_KIND]
			_fx.burst(to3d(ev["pos"], 0.4), gc, 14, 3.0, 0.35, Vector3((ev["dir"] as Vector2).x, 0.4, (ev["dir"] as Vector2).y), 30.0)
		"wind":
			var wd: Vector2 = ev["dir"]
			for i in 6:
				_fx.burst(to3d(Tuning.ARENA_CENTER - wd * 140.0 + wd.orthogonal() * (i - 2.5) * 45.0, 0.6), Color("#e8f6ff"), 8, 7.0, 0.8, Vector3(wd.x, 0.05, wd.y), 10.0, 0.0, 0.9)
		"rl_turn":
			shake(1.5)
		"rl_shot":
			_overlay.add_effect({"kind": "tracer", "from": Tuning.RL_TAGGER, "to": ev["to"], "life": 0.22, "color": Color.RED})
			if _tagger:
				for eye in _tagger_eyes:
					_fx.flash(eye.global_position, Color("#ff3a2a"), 1.0, 0.08)
			if not ev.get("blocked", false):
				_fx.impact(to3d(ev["to"], 0.6), Color("#ff4d3d"), Vector3.ZERO, 1.2)
				_overlay.add_effect({"kind": "text", "pos": ev["to"], "life": 0.9, "color": Color("#ff6a5a"), "text": "탕!"})
				if ev["id"] == _me:
					shake(5.0)
		"shrink":
			# 줄어드는 가장자리에서 불똥이 튄다
			var r := float(ev.get("radius", Tuning.ARENA_RADIUS)) + Tuning.SHRINK_STEP
			for i in 10:
				var a := TAU * i / 10.0
				_fx.burst(to3d(Tuning.ARENA_CENTER + Vector2.from_angle(a) * r, 0.1), Color("#ff7a1a"), 6, 2.5, 0.6, Vector3.UP, 30.0, -8.0)


func show_move_marker(world_pos: Vector2) -> void:
	_overlay.add_effect({"kind": "marker", "pos": world_pos, "life": 0.35, "color": Color(0.55, 1.0, 0.55)})


func show_aim(spell: int, dir: Vector2, active: bool) -> void:
	_overlay.set_aim(spell, dir, active)


## 화면 흔들림. 카메라를 "정확히 픽셀 단위"로 옮겨야 도트가 뭉개지지 않는다
func shake(strength: float) -> void:
	_shake = maxf(_shake, strength)


# ─────────────────────────── 동기화 ───────────────────────────

func _sync_players(players: Dictionary, roster: Dictionary, delta: float) -> void:
	for id: int in players:
		var entry: Dictionary = players[id]
		var model: WizardModel = _models.get(id)
		var jb := int(roster.get(id, {}).get("jb", 0))
		if model and int(model.get_meta("jb", jb)) != jb:   # 대기실에서 직업을 바꾸면 지팡이 구슬 색이 바뀐다
			model.queue_free()
			model = null
		if model == null:
			model = WizardModel.new(Look.player_color(roster, id), Look.wizard_style(roster, id))
			model.set_meta("jb", jb)
			model.scale = Vector3.ONE * MODEL_SCALE
			model.motion = MOTION_MOBILE if _follow else 1.0
			_players_root.add_child(model)
			_models[id] = model
		var flags := int(entry["fl"])
		var alive := (flags & PlayerState.FLAG_ALIVE) != 0
		model.visible = alive or model.dying > 0.0
		model.position = to3d(entry["pos"])
		_snap_to_pixel(model)
		model.is_local = id == _me
		model.set_highlight(id == _me and show_tags)   # 내 캐릭터: 노란 굵은 외곽선
		model.allow_dash = int(_frame.get("ph", Tuning.Phase.WARMUP)) in [Tuning.Phase.WARMUP, Tuning.Phase.FIGHT]
		model.update_state(entry, delta)
		if not alive:
			continue
		# 보급 강화: 초인은 크게, 신속은 발밑에 초록 잔상
		var buff := int(entry.get("bf", Tuning.Buff.NONE))
		var target_scale := MODEL_SCALE * float((Tuning.BUFF_BODY.get(buff, [1.0]) as Array)[0])
		model.scale = model.scale.lerp(Vector3.ONE * target_scale, 1.0 - exp(-delta * 10.0))
		if buff == Tuning.Buff.JELLY:   # 젤리 몸: 말랑말랑 출렁
			var w := sin(Time.get_ticks_msec() / 1000.0 * 14.0) * 0.12
			model.scale = Vector3(target_scale * (1.0 - w * 0.5), target_scale * (1.0 + w), target_scale * (1.0 - w * 0.5))
		model.visible = buff != Tuning.Buff.GHOST   # 유령: 3D 몸은 숨기고 오버레이에서 유령 그림
		if float(entry.get("pw", 0.0)) > 0.0:   # 유령 걸음: 깜빡깜빡
			model.visible = fmod(Time.get_ticks_msec() / 1000.0, 0.12) < 0.06
		if buff == Tuning.Buff.HASTE and (flags & PlayerState.FLAG_MOVING) != 0 and randf() < delta * 30.0:
			_fx.burst(model.position + Vector3(0, 0.1, 0), Look.BUFF_COLORS[Tuning.Buff.HASTE], 2, 0.4, 0.35, Vector3.UP, 40.0, 0.0, 0.8)
		if buff == Tuning.Buff.BLOAT and randf() < delta * 10.0:   # 비대 저주: 보라 기운
			_fx.burst(model.position + Vector3(0, 1.4, 0), Look.BUFF_COLORS[Tuning.Buff.BLOAT], 2, 0.8, 0.5, Vector3.UP, 120.0, 1.0, 0.9)
		if float(entry.get("ms", 1.0)) > 1.2 and (flags & PlayerState.FLAG_MOVING) != 0 and randf() < delta * 30.0:   # 광란: 빨간 잔상
			_fx.burst(model.position + Vector3(0, 0.3, 0), Color("#ff4d4d"), 2, 0.4, 0.3, Vector3.UP, 40.0, 0.0, 0.8)
		if buff == Tuning.Buff.GIANT and randf() < delta * 8.0:
			_fx.burst(model.position + Vector3(0, 0.9, 0), Look.BUFF_COLORS[Tuning.Buff.GIANT], 2, 1.0, 0.4, Vector3.UP, 180.0, 0.0, 0.9)
		# 밀려나는 중엔 발밑에서 먼지(용암 위면 불똥)가 계속 튄다
		var in_lava := (flags & PlayerState.FLAG_LAVA) != 0
		var dust := Color("#ff9a3c") if in_lava else Color("#8a8098")
		if (flags & PlayerState.FLAG_KNOCKED) != 0 and randf() < delta * 25.0:
			_fx.burst(model.position + Vector3(0, 0.05, 0), dust, 3, 1.0, 0.35, Vector3.UP, 60.0, -3.0, 0.9)
		elif model.wants_step_dust:
			_fx.burst(model.step_dust_position + Vector3(0, 0.05, 0), dust, 2, 0.6, 0.3, Vector3.UP, 70.0, -2.0, 0.7)
	for id: int in _models.keys():
		if not players.has(id):
			_models[id].queue_free()
			_models.erase(id)


func _sync_projectiles(projectiles: Dictionary) -> void:
	for id: int in projectiles:
		var j: Dictionary = projectiles[id]
		var node: Node3D = _projectile_nodes.get(id)
		if node == null:
			match str(j.get("v", "")):
				"bomb":
					node = _make_bomb_projectile()
				"grav":
					node = _make_gravity_orb()
				_:
					node = _make_projectile(int(j["k"]))
			_projectiles_root.add_child(node)
			_projectile_nodes[id] = node
		node.position = to3d(j["pos"], 0.55 + float(j.get("h", 0.0)))   # 튕튕 폭탄은 통통 튀며 날아간다
		if not node.has_meta("r0"):   # 크기 기준 = 그 스킬의 원래 반지름 (눈덩이는 커지고, 미사일 떼는 작고, 거대 유도탄은 크다)
			var k := int(j["k"])
			node.set_meta("r0", float(Tuning.SPELLS[k].get("radius", 4.0)) if Tuning.SPELLS.has(k) else float(j.get("r", 4.0)))
		node.scale = Vector3.ONE * clampf(float(j.get("r", 4.0)) / maxf(float(node.get_meta("r0")), 0.1), 0.5, 3.0)
	for id: int in _projectile_nodes.keys():
		if not projectiles.has(id):
			_projectile_nodes[id].queue_free()
			_projectile_nodes.erase(id)


# ─────────────────────────── 맵 · 보급 · 운석 ───────────────────────────

const GIANT_SCALE := 1.35
const SPELL_FIRE := Color("#ff7a1a")
const SUPPLY_DROP_HEIGHT := 9.0     ## 보급 상자가 떨어지기 시작하는 높이 (m)
const METEOR_HEIGHT := 12.0


## 라운드 맵이 바뀌면 발판·용암·배경을 바꾼다. 끈적이 웅덩이는 가끔 거품
func _sync_arena(frame: Dictionary, delta: float) -> void:
	var kind := int(frame.get("ak", Tuning.Arena.NORMAL))
	var pools: Array = frame.get("pl", [])
	var key := str(pools)
	if kind != _arena_kind or key != _arena_pools_key:
		_arena_kind = kind
		_arena_pools_key = key
		var pools_m := []
		for p: Vector3 in pools:
			var c := to3d(Vector2(p.x, p.y))
			pools_m.append(Vector3(c.x, c.z, p.z * UNIT))
		_arena.set_kind(kind, pools_m)
		_env.background_color = {Tuning.Arena.ABYSS: Color("#06030c"), Tuning.Arena.ICE: Color("#061426"), Tuning.Arena.SLIME: Color("#071a06"),
			Tuning.Arena.STORM: Color("#070a14")}.get(kind, Color("#2a0806"))
	if kind == Tuning.Arena.DUEL or not _arena_jail_empty:   # 결투장 감옥·벽
		var cells: Array = frame.get("jc", [])
		_arena_jail_empty = cells.is_empty()
		var cells_m := []
		for c: Vector3 in cells:
			var p3 := to3d(Vector2(c.x, c.y))
			cells_m.append(Vector3(p3.x, p3.z, c.z))
		var xs := [[], []]
		var half := [0.0, 0.0]
		for t in 2:
			for layer in Tuning.JAIL_WALLS:
				xs[t].append((Tuning.jail_wall_x(t, layer) - Tuning.ARENA_CENTER.x) * UNIT)
			half[t] = Tuning.jail_wall_half(cells.filter(func(c: Vector3) -> bool: return int(c.z) == t).size()) * UNIT
		_arena.set_jails(cells_m, frame.get("jw", [0, 0]), xs, half)
	if kind == Tuning.Arena.STORM:   # 뇌우: 빗줄기
		_bubble_timer -= delta
		if _bubble_timer <= 0.0:
			_bubble_timer = 0.05
			var rp := Vector3(randf_range(-9, 9), 5.0, randf_range(-7, 7))
			_fx.burst(rp, Color("#9fb8e0"), 2, 9.0, 0.5, Vector3.DOWN, 5.0, -20.0, 0.7)
	if kind == Tuning.Arena.SLIME:
		_bubble_timer -= delta
		if _bubble_timer <= 0.0:
			_bubble_timer = 0.15
			var at := _arena.random_pool_point()
			if at != Vector3.INF:
				_fx.burst(at, Color("#b6ff6a"), 3, 1.0, 0.45, Vector3.UP, 25.0, -4.0, 0.8)


## 보급 상자: 떨어지는 중엔 하늘에서 내려오고, 떨어진 뒤엔 둥실둥실 + 빛
func _sync_pickups(pickups: Dictionary) -> void:
	for id: int in pickups:
		var pk: Dictionary = pickups[id]
		var node: Node3D = _pickup_nodes.get(id)
		if node == null:
			node = _make_crate(int(pk["k"]))
			_projectiles_root.add_child(node)
			_pickup_nodes[id] = node
		var fall := float(pk.get("f", 0.0))
		var base := to3d(pk["pos"])
		if fall > 0.0:
			var k := fall / Tuning.SUPPLY_FALL
			node.position = base + Vector3(0, 0.3 + k * k * SUPPLY_DROP_HEIGHT, 0)
			node.rotation.y = k * 3.0
		else:
			var t := Time.get_ticks_msec() / 1000.0
			node.position = base + Vector3(0, 0.38 + sin(t * 4.0 + id) * 0.07, 0)
			node.rotation.y = t * 1.6
	for id: int in _pickup_nodes.keys():
		if not pickups.has(id):
			_pickup_nodes[id].queue_free()
			_pickup_nodes.erase(id)


func _make_crate(_kind: int) -> Node3D:
	var c := Look.NEUTRAL_CRATE   # 신비 상자: 열기 전엔 다 같은 색 (위에 "?")
	var root := Node3D.new()
	MeshKit.add(root, MeshKit.box(Vector3(0.42, 0.42, 0.42)), Vector3.ZERO, MeshKit.toon_material(Color("#8a5a33")))
	MeshKit.add(root, MeshKit.box(Vector3(0.46, 0.1, 0.46)), Vector3(0, 0.08, 0), MeshKit.glow_material(c))
	MeshKit.add(root, MeshKit.box(Vector3(0.1, 0.46, 0.46)), Vector3.ZERO, MeshKit.glow_material(c))
	var light := OmniLight3D.new()
	light.light_color = c
	light.light_energy = 1.4
	light.omni_range = 2.0
	root.add_child(light)
	root.add_child(Fx3D.trail(c))
	return root


## 운석: 붉은 예고 원(오버레이)이 보이는 동안 하늘에서 불타며 떨어진다
func _sync_meteors(meteors: Dictionary) -> void:
	for id: int in meteors:
		var m: Dictionary = meteors[id]
		if m.get("b", false):   # 뇌우 번개는 바위가 없다 (예고 원만, 오버레이)
			continue
		var node: Node3D = _meteor_nodes.get(id)
		if node == null:
			node = Node3D.new()
			var rock := MeshKit.add(node, MeshKit.sphere(0.32, 8), Vector3.ZERO, MeshKit.toon_material(Color("#3a2a2e")))
			rock.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			var glow := MeshKit.add(node, MeshKit.sphere(0.42, 8), Vector3.ZERO, MeshKit.glow_material(Color("#ff5a1a"), 0.55))
			glow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			node.add_child(Fx3D.fire_trail())
			var light := OmniLight3D.new()
			light.light_color = Color("#ff7a1a")
			light.light_energy = 1.6
			light.omni_range = 3.0
			node.add_child(light)
			_projectiles_root.add_child(node)
			_meteor_nodes[id] = node
		var k := clampf(float(m["t"]) / Tuning.METEOR_WARN, 0.0, 1.0)
		node.position = to3d(m["pos"]) + Vector3(k * 2.5, 0.3 + k * METEOR_HEIGHT, -k * 1.0)
	for id: int in _meteor_nodes.keys():
		if not meteors.has(id):
			_meteor_nodes[id].queue_free()
			_meteor_nodes.erase(id)


# ─────────────────────────── M11·M12: 분신 · 폭탄 · 구슬 · 개구리 · 술래 ───────────────────────────

## 그림자 분신: 주인과 똑같은 마법사 (같은 색·모자, 주인 자세를 그대로 따라 한다)
func _sync_clones(frame: Dictionary, roster: Dictionary, delta: float) -> void:
	var clones: Dictionary = frame.get("cl", {})
	var players: Dictionary = frame.get("p", {})
	for id: int in clones:
		var c: Dictionary = clones[id]
		var owner_id := int(c["o"])
		var owner: Dictionary = players.get(owner_id, {})
		if owner.is_empty():
			continue
		var model: WizardModel = _clone_models.get(id)
		if model == null:
			model = WizardModel.new(Look.player_color(roster, owner_id), Look.wizard_style(roster, owner_id))
			model.scale = Vector3.ONE * MODEL_SCALE
			model.motion = MOTION_MOBILE if _follow else 1.0
			_players_root.add_child(model)
			_clone_models[id] = model
		var fake := owner.duplicate()
		fake["pos"] = c["pos"]
		model.position = to3d(c["pos"])
		_snap_to_pixel(model)
		model.update_state(fake, delta)
	for id: int in _clone_models.keys():
		if not clones.has(id):
			_clone_models[id].queue_free()
			_clone_models.erase(id)


## 머리 위 폭탄(심지 불꽃이 끝으로 갈수록 빨리 깜빡) + 화염 구슬 증강
func _sync_extras(frame: Dictionary, roster: Dictionary, delta: float) -> void:
	var players: Dictionary = frame.get("p", {})
	# 폭탄
	for id: int in players:
		var e: Dictionary = players[id]
		var has_bomb := int(e.get("bf", 0)) == Tuning.Buff.BOMB and (int(e["fl"]) & PlayerState.FLAG_ALIVE) != 0
		var node: Node3D = _bomb_nodes.get(id)
		if not has_bomb:
			if node:
				node.queue_free()
				_bomb_nodes.erase(id)
			continue
		if node == null:
			node = Node3D.new()
			MeshKit.add(node, MeshKit.sphere(0.34, 10), Vector3.ZERO, MeshKit.toon_material(Color("#26222e")))
			MeshKit.add(node, MeshKit.cylinder(0.05, 0.05, 0.14, 6), Vector3(0, 0.27, 0), MeshKit.toon_material(Color("#8a8098")))
			var spark := MeshKit.add(node, MeshKit.sphere(0.07, 6), Vector3(0, 0.38, 0), MeshKit.glow_material(Color("#ffd84d")))
			spark.name = "Spark"
			spark.add_child(Fx3D.trail(Color("#ff9a3c")))
			var light := OmniLight3D.new()
			light.name = "Light"
			light.light_color = Color("#ff5a2a")
			light.omni_range = 2.0
			node.add_child(light)
			_projectiles_root.add_child(node)
			_bomb_nodes[id] = node
		var model: WizardModel = _models.get(id)
		var height := 2.2 * (model.scale.y / MODEL_SCALE if model else 1.0)
		node.position = to3d(e["pos"], height)
		var left := float(e.get("bt", 0.0))
		var rate := 3.0 if left > 3.0 else (7.0 if left > 1.5 else 14.0)
		var on := fmod(Time.get_ticks_msec() / 1000.0 * rate, 1.0) < 0.5
		(node.get_node("Light") as OmniLight3D).light_energy = 2.2 if on else 0.4
		node.scale = Vector3.ONE * (1.0 + (0.18 if on and left < 1.5 else 0.0))
		var sec := ceili(left)
		if id == _me and sec != int(_last_bomb_second.get(id, -1)):
			Sfx.play("tick", -2.0, 1.0 + (3 - mini(sec, 3)) * 0.15)
		_last_bomb_second[id] = sec
	# 화염 구슬: 호스트와 같은 각도 공식 (틱 기준). 화면 시계로 부드럽게 돌리고 크게 어긋나면 맞춘다
	var ft := float(frame.get("t", 0))
	_orb_tick += delta * Tuning.TICK_RATE
	if absf(_orb_tick - ft) > 10.0:
		_orb_tick = ft
	for id: int in players:
		var e: Dictionary = players[id]
		var augs: Array = roster.get(id, {}).get("au", [])
		var show := Tuning.Aug.ORBS in augs and (int(e["fl"]) & PlayerState.FLAG_ALIVE) != 0 and int(frame.get("ph", 0)) == Tuning.Phase.FIGHT
		var node: Node3D = _orb_nodes.get(id)
		if not show:
			if node:
				node.queue_free()
				_orb_nodes.erase(id)
			continue
		if node == null:
			node = Node3D.new()
			for i in Tuning.ORB_COUNT:
				var orb := MeshKit.add(node, MeshKit.sphere(0.16, 8), Vector3.ZERO, MeshKit.glow_material(Color("#ffb347")))
				orb.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				orb.add_child(Fx3D.fire_trail())
				var l := OmniLight3D.new()
				l.light_color = Color("#ff7a1a")
				l.omni_range = 1.4
				orb.add_child(l)
			_projectiles_root.add_child(node)
			_orb_nodes[id] = node
		var pts := Sim.orb_positions(e["pos"], _orb_tick)
		for i in pts.size():
			(node.get_child(i) as Node3D).position = to3d(pts[i], 0.6)


## 독개구리: 용암(독 늪) 위 바위에 앉아 있다. 조준하는 동안 볼이 부풀고 노리는 쪽을 본다
func _sync_frogs(frogs: Array, delta: float) -> void:
	if frogs.size() != _frog_nodes.size():
		for n in _frog_nodes:
			n.queue_free()
		_frog_nodes.clear()
		for i in frogs.size():
			var frog := _make_frog()
			_viewport.add_child(frog)
			_frog_nodes.append(frog)
	for i in frogs.size():
		var f: Array = frogs[i]
		var node := _frog_nodes[i]
		node.position = to3d(f[0], -0.05)
		var charge := float(f[1])
		var aim: Vector2 = f[2]
		var look := aim - (f[0] as Vector2) if charge >= 0.0 else Tuning.ARENA_CENTER - (f[0] as Vector2)
		var yaw := atan2(look.x, look.y)
		var body: Node3D = node.get_node("Body")
		body.rotation.y = lerp_angle(body.rotation.y, yaw, 1.0 - exp(-delta * 10.0))
		var throat: Node3D = node.get_node("Body/Throat")
		var puff := 0.0 if charge < 0.0 else 1.0 - clampf(charge / Tuning.FROG_CHARGE, 0.0, 1.0)
		throat.scale = Vector3.ONE * (0.4 + puff * 1.3 + (sin(Time.get_ticks_msec() / 60.0) * 0.1 if puff > 0.0 else 0.0))
		body.scale = Vector3(1.0, 1.0 - puff * 0.15, 1.0)


func _make_frog() -> Node3D:
	var root := Node3D.new()
	MeshKit.add(root, MeshKit.cylinder(0.75, 0.95, 0.5, 10), Vector3(0, -0.2, 0), MeshKit.toon_material(Color("#3a3446")))
	var body := Node3D.new()
	body.name = "Body"
	root.add_child(body)
	var green := Color("#5fbf3a")
	var torso := MeshKit.add(body, MeshKit.sphere(0.55, 12), Vector3(0, 0.45, 0), MeshKit.toon_material(green))
	torso.scale = Vector3(1.0, 0.7, 1.1)
	MeshKit.add(body, MeshKit.sphere(0.4, 10), Vector3(0, 0.38, 0.3), MeshKit.toon_material(Color("#c8f08a")))
	for side in [-1.0, 1.0]:
		MeshKit.add(body, MeshKit.sphere(0.17, 8), Vector3(side * 0.25, 0.85, 0.25), MeshKit.toon_material(Color.WHITE))
		MeshKit.add(body, MeshKit.sphere(0.08, 6), Vector3(side * 0.27, 0.88, 0.38), MeshKit.toon_material(Color("#1a1420"), false))
		var leg := MeshKit.add(body, MeshKit.sphere(0.22, 8), Vector3(side * 0.5, 0.2, -0.1), MeshKit.toon_material(green.darkened(0.15)))
		leg.scale = Vector3(0.8, 0.6, 1.4)
	var throat := Node3D.new()
	throat.name = "Throat"
	throat.position = Vector3(0, 0.32, 0.45)
	body.add_child(throat)
	MeshKit.add(throat, MeshKit.sphere(0.22, 10), Vector3.ZERO, MeshKit.glow_material(Color("#b6ff6a")))
	root.scale = Vector3.ONE * 1.15
	return root


## 무궁화 꽃이 피었습니다: 아레나 위쪽 바깥의 거대한 술래 석상. 등 돌림 → 돌아봄(눈이 빨갛게) → 지켜봄
func _sync_tagger(frame: Dictionary, delta: float) -> void:
	var on := int(frame.get("ak", 0)) == Tuning.Arena.REDLIGHT
	if not on:
		if _tagger:
			_tagger.queue_free()
			_tagger = null
			_tagger_eyes.clear()
		return
	if _tagger == null:
		_build_tagger()
	var rl: Array = frame.get("rl", [0, 0.0, 1.0])
	var state := int(rl[0]) if int(frame.get("ph", 0)) == Tuning.Phase.FIGHT else 0
	var goal := WATCH_YAW + PI if state == 0 else WATCH_YAW   # 지켜볼 때 = 아레나(왼쪽)와 화면 쪽을 본다
	_tagger_yaw = move_toward(_tagger_yaw, goal, delta * PI / Tuning.RL_TURN)
	(_tagger.get_node("Turn") as Node3D).rotation.y = _tagger_yaw
	var watching := state == 2
	var glow := 1.0 if watching else (0.5 if state == 1 else 0.0)
	for eye in _tagger_eyes:
		eye.visible = glow > 0.0
		eye.scale = Vector3.ONE * (0.6 + glow * 0.6)
	_tagger_light.light_energy = 2.5 * glow


const WATCH_YAW := -PI / 2.0 + 0.7   ## 술래가 지켜볼 때 몸 방향 (왼쪽 아레나 + 살짝 화면 쪽)


func _build_tagger() -> void:
	_tagger = Node3D.new()
	_tagger.position = to3d(Tuning.RL_TAGGER, -0.3)
	_viewport.add_child(_tagger)
	var stone := Color("#9c8f7d")
	var dark := Color("#6e6455")
	MeshKit.add(_tagger, MeshKit.cylinder(1.3, 1.6, 0.6, 12), Vector3(0, 0.0, 0), MeshKit.toon_material(dark))
	var turn := Node3D.new()
	turn.name = "Turn"
	turn.rotation.y = WATCH_YAW + PI
	_tagger.add_child(turn)
	# 몸통 (넓은 기둥) + 둥근 머리 + 돌 갓 (장승 느낌의 독창적인 석상)
	MeshKit.add(turn, MeshKit.cylinder(0.75, 0.95, 2.4, 12), Vector3(0, 1.5, 0), MeshKit.toon_material(stone))
	MeshKit.add(turn, MeshKit.sphere(0.85, 14), Vector3(0, 3.3, 0), MeshKit.toon_material(stone.lightened(0.08)))
	MeshKit.add(turn, MeshKit.cylinder(1.25, 1.25, 0.18, 14), Vector3(0, 4.05, 0), MeshKit.toon_material(dark))
	MeshKit.add(turn, MeshKit.cylinder(0.45, 0.7, 0.5, 12), Vector3(0, 4.35, 0), MeshKit.toon_material(dark))
	# 뒤통수 무늬 (등 돌렸을 때 보이는 쪽)
	MeshKit.add(turn, MeshKit.box(Vector3(0.9, 0.12, 0.1)), Vector3(0, 3.3, -0.82), MeshKit.toon_material(dark))
	# 얼굴: 눈썹 + 큰 눈(지켜볼 때 빨갛게) + 입
	for side in [-1.0, 1.0]:
		MeshKit.add(turn, MeshKit.box(Vector3(0.36, 0.08, 0.1)), Vector3(side * 0.32, 3.6, 0.8), MeshKit.toon_material(dark))
		MeshKit.add(turn, MeshKit.sphere(0.16, 8), Vector3(side * 0.32, 3.38, 0.78), MeshKit.toon_material(Color("#1a1420"), false))
		var eye := MeshKit.add(turn, MeshKit.sphere(0.13, 8), Vector3(side * 0.32, 3.38, 0.86), MeshKit.glow_material(Color("#ff2a1a")))
		eye.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_tagger_eyes.append(eye)
	MeshKit.add(turn, MeshKit.box(Vector3(0.5, 0.08, 0.1)), Vector3(0, 2.95, 0.8), MeshKit.toon_material(dark))
	_tagger_light = OmniLight3D.new()
	_tagger_light.light_color = Color("#ff2a1a")
	_tagger_light.omni_range = 6.0
	_tagger_light.position = Vector3(0, 3.4, 1.5)
	turn.add_child(_tagger_light)
	_tagger_yaw = WATCH_YAW + PI


## [Q] 튕튕 폭탄: 까만 폭탄 + 깜빡이는 심지
func _make_bomb_projectile() -> Node3D:
	var root := Node3D.new()
	MeshKit.add(root, MeshKit.sphere(0.26, 10), Vector3.ZERO, MeshKit.toon_material(Color("#26222e")))
	var spark := MeshKit.add(root, MeshKit.sphere(0.07, 6), Vector3(0, 0.3, 0), MeshKit.glow_material(Color("#ffd84d")))
	spark.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	spark.add_child(Fx3D.trail(Color("#ff9a3c")))
	var l := OmniLight3D.new()
	l.light_color = Color("#ff7a1a")
	l.omni_range = 1.6
	root.add_child(l)
	return root


## [Q] 중력장 구슬: 보라 빛 + 까만 속
func _make_gravity_orb() -> Node3D:
	var root := Node3D.new()
	var halo := MeshKit.add(root, MeshKit.sphere(0.3, 10), Vector3.ZERO, MeshKit.glow_material(Color("#9b6bff"), 0.7))
	halo.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	MeshKit.add(root, MeshKit.sphere(0.16, 8), Vector3.ZERO, MeshKit.toon_material(Color("#120a20"), false))
	root.add_child(Fx3D.trail(Color("#9b6bff")))
	var tw := root.create_tween().set_loops()
	tw.tween_property(halo, "scale", Vector3.ONE * 1.3, 0.15)
	tw.tween_property(halo, "scale", Vector3.ONE * 0.9, 0.15)
	return root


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
	light.light_energy = 1.3
	light.omni_range = 2.2   # 바닥을 넓게 비춰서 날아가는 길이 밝아진다
	root.add_child(light)
	# 살아 있는 느낌: 몸통이 지글지글 커졌다 작아지고, 빛도 같이 깜빡인다 (도트라 2~3단계로 보인다)
	var tw := root.create_tween().set_loops()
	tw.tween_property(halo, "scale", Vector3.ONE * 1.18, 0.06)
	tw.parallel().tween_property(light, "light_energy", 1.7, 0.06)
	tw.tween_property(halo, "scale", Vector3.ONE * 0.9, 0.06)
	tw.parallel().tween_property(light, "light_energy", 1.1, 0.06)
	match kind:
		Tuning.Spell.FIREBALL:
			root.add_child(Fx3D.fire_trail())
		Tuning.Spell.HOMING:
			# 유도탄: 작은 위성 두 개가 빙글빙글 돈다 → 화염구와 한눈에 구별
			var orbit := Node3D.new()
			root.add_child(orbit)
			for i in 2:
				var sat := MeshKit.add(orbit, MeshKit.sphere(0.06, 6), Vector3(cos(PI * i), 0.0, sin(PI * i)) * 0.32, MeshKit.glow_material(c.lightened(0.5)))
				sat.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				sat.add_child(Fx3D.trail(c.lightened(0.2)))
			var spin := orbit.create_tween().set_loops()
			spin.tween_property(orbit, "rotation:y", TAU, 0.35).from(0.0)
			root.add_child(Fx3D.trail(c))
		_:
			root.add_child(Fx3D.trail(c))
	return root


func _update_shake(delta: float) -> void:
	_shake = maxf(0.0, _shake - delta * 12.0)
	var amount := roundi(_shake)
	_shake_px = Vector2i(randi_range(-amount, amount), randi_range(-amount, amount))
	_apply_camera_offset()


## 모바일 카메라: 내 캐릭터 쪽으로 부드럽게 따라간다. 죽었거나 관전 중이면 가운데로 돌아온다.
## 확대된 화면이 PC 화면(아레나 전체가 보이는 범위) 밖으로 나가지 않게 막는다 → 월드 끝의 빈 곳이 안 보인다.
func _update_follow(players: Dictionary, delta: float) -> void:
	if not _follow:
		return
	var goal := Vector2.ZERO
	var entry: Dictionary = players.get(_me, {})
	if not entry.is_empty() and (int(entry["fl"]) & PlayerState.FLAG_ALIVE) != 0:
		var d := to3d(entry["pos"]) - CAMERA_TARGET   # 발 위치 (캐릭터를 맞추는 기준점과 같아야 픽셀이 딱 맞는다)
		var pitch := deg_to_rad(CAMERA_PITCH)
		# 바닥의 한 점이 카메라 평면에서 어디에 있나: 오른쪽 = x, 위 = 높이·cos - 앞뒤·sin
		goal = Vector2(d.x, d.y * cos(pitch) - d.z * sin(pitch))
	# PC 화면(세로 15m, 16:9)이 보여 주는 범위 안에서만 움직인다. 지금 화면이 그보다 크면(세로 모드의 세로) 그 축은 가운데 고정
	var aspect := float(_viewport.size.x) / maxf(_viewport.size.y, 1.0)
	var half_v := _vertical_extent() * 0.5
	var room := Vector2(maxf(0.0, CAMERA_SIZE * 0.5 * 16.0 / 9.0 - half_v * aspect), maxf(0.0, CAMERA_SIZE * 0.5 - half_v))
	if aspect < 1.0:   # 세로 화면: 세로로 거의 다 보이지만, 위쪽 HUD 밑에 내 캐릭터가 숨지 않게 위아래로도 따라간다
		room.y = maxf(room.y, PORTRAIT_FOLLOW_Y)
	# 위·아래로는 조금 더 갈 수 있게: 화면 위(라운드 알약·점수판)·아래(체력바·버튼)에 UI가 있어서
	# 아레나 끝에 선 내 캐릭터가 UI 밑에 숨지 않게 한다 (그만큼 바깥 용암이 더 보일 뿐)
	goal = goal.clamp(Vector2(-room.x, -room.y - FOLLOW_EXTRA_BOTTOM), Vector2(room.x, room.y + FOLLOW_EXTRA_TOP))
	_follow_goal = goal
	# 평소에는 딱 붙어서 따라간다 (따라오는 거리가 프레임마다 달라지면 캐릭터가 화면에서 1픽셀씩 떤다).
	# 점멸·부활처럼 크게 튈 때만 부드럽게 따라간다.
	if _follow_offset.distance_to(goal) > FOLLOW_SNAP_DISTANCE:
		_follow_offset = _follow_offset.lerp(goal, 1.0 - exp(-FOLLOW_SPEED * delta))
	else:
		_follow_offset = goal


## 카메라는 저해상도 픽셀 단위로만 옮긴다 → 바닥 타일·용암 도트가 떨리지 않는다 (직교 카메라라 가능).
## 그리고 "내 캐릭터의 픽셀 위치 - 따라오는 거리(정수)"에 둔다. 캐릭터도 픽셀에 맞춰 그리므로(_snap_to_pixel)
## 걷는 동안 캐릭터는 화면의 같은 픽셀에 딱 고정되고 배경만 픽셀 단위로 흐른다.
## (예전: 카메라와 캐릭터가 서로 다른 순간에 픽셀을 넘어서, 걷는 캐릭터가 화면에서 1픽셀씩 앞뒤로 떨렸다)
func _apply_camera_offset() -> void:
	var meters_per_pixel := _meters_per_pixel()
	var goal_px := _follow_goal / meters_per_pixel
	var lag_px := ((_follow_goal - _follow_offset) / meters_per_pixel).round()   # 부드럽게 따라오는 거리 (정수 픽셀)
	var px := goal_px.round() - lag_px
	_camera.h_offset = (px.x + _shake_px.x) * meters_per_pixel
	_camera.v_offset = (px.y + _shake_px.y) * meters_per_pixel


## 디버그(--pos-log): 내 모델이 실제로 그려지는 화면(저해상도) 위치
func debug_model_screen(id: int) -> Vector2:
	var m: Node3D = _models.get(id)
	return _camera.unproject_position(m.position) if m else Vector2(-1, -1)


## 모델을 화면 픽셀 격자에 맞춘다 (카메라 평면에서 반올림한 만큼만 옮김). 모바일 따라가는 카메라에서만
func _snap_to_pixel(node: Node3D) -> void:
	if not _follow:
		return
	var sp := _camera.unproject_position(node.position)
	var d := sp.round() - sp
	var meters_per_pixel := _meters_per_pixel()
	var basis := _camera.global_transform.basis
	node.position += basis.x * (d.x * meters_per_pixel) - basis.y * (d.y * meters_per_pixel)
