class_name TouchControls
extends Control
## 모바일 조작.
##   왼쪽 아래: 늘 보이는 고정 조이스틱. 그 근처를 누르고 끌면 이동 (조이스틱 자리는 움직이지 않는다)
##   오른쪽 아래: 스킬 버튼. 누른 채 끌면 조준선이 보이고 떼면 그 방향으로 시전.
##               그냥 탭하면 내 캐릭터가 바라보는 방향으로 시전 (반사막은 즉시). 자동 추적은 하지 않는다 (유저 요청)
##
## 손가락마다 index가 있어서 조이스틱과 스킬 버튼을 동시에 누를 수 있다 (멀티터치).
## 실제 시전은 LocalInput.cast()로 — 키보드로 누른 것과 똑같이 호스트에 전달된다.

signal aim_changed(spell: int, dir: Vector2, active: bool)

const STICK_RADIUS := 40.0         ## 조이스틱 판 반지름 (손잡이가 움직이는 범위)
const STICK_KNOB := 16.0           ## 손잡이 반지름
const STICK_MARGIN := 86.0         ## 화면 왼쪽·아래 끝 ~ 조이스틱 중심
const STICK_GRAB := 110.0          ## 조이스틱 중심에서 이 거리 안을 누르면 조이스틱을 잡는다 (조금 빗나가도 되게)
const STICK_ZONE := 0.42           ## 단, 화면 왼쪽 이 비율 안에서만
const STICK_DEADZONE := 6.0        ## 손잡이를 이보다 덜 밀면 멈춤 (손가락이 살짝 흔들려도 안 움직이게)
const DEADZONE := 10.0             ## 이보다 덜 끌면 "탭"
const MAIN_BUTTON := 32.0          ## 화염구 (반지름, 640×360 기준 픽셀). 폰에서 엄지로 누르기 편한 크기
const SMALL_BUTTON := 22.0
const RING_DISTANCE := 72.0        ## 화염구 중심 ~ 작은 버튼 중심
const EDGE_MARGIN := 58.0          ## 화면 오른쪽·아래 끝 ~ 화염구 중심
const PORTRAIT_RING := 88.0        ## 세로 화면: 화염구 중심 ~ 작은 버튼 중심 (버튼끼리 안 겹치는 거리)

var input: LocalInput
var view: Node                     ## world_to_screen / screen_to_world 를 가진 화면
var enabled := true                ## 움직일 수 있는 단계인가
var blockers: Array[Control] = []  ## 이 위를 누르면 조이스틱·스킬로 치지 않는다 (대기실 패널 버튼 등. 안 그러면 버튼 누르다 캐릭터가 움직임)

var _stick_finger := -1
var _stick_origin := Vector2.ZERO
var _stick_pos := Vector2.ZERO
var _aim_finger := -1
var _aim_spell := -1
var _aim_pos := Vector2.ZERO
var _aim_start := Vector2.ZERO      ## 스킬 버튼을 처음 누른 자리. 조준 방향은 여기서부터 끈 방향 (버튼 가운데가 아니라)
var _entry := {}
var _owned := {}


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


var _branches := {}


func set_state(entry: Dictionary, owned: Dictionary, can_act: bool, branches: Dictionary = {}) -> void:
	_branches = branches
	_entry = entry
	_owned = owned
	if enabled and not can_act:
		_release_all()
	enabled = can_act
	queue_redraw()


## 스킬 버튼 배치: {spell: [중심, 반지름]}. 큰 화염구 버튼을 중심으로 둥글게.
func buttons() -> Dictionary:
	if size.y > size.x:   # 세로 화면: 폭이 좁아서 공격 버튼 둘레에 부채꼴로 (왼쪽 → 위)
		var m := size - Vector2(46, 52)
		var arc := {Tuning.Spell.LIGHTNING: 180.0, Tuning.Spell.HOMING: 210.0, Tuning.Spell.REFLECT: 240.0, Tuning.Spell.BLINK: 270.0}
		var o := {Tuning.Spell.FIREBALL: [m, MAIN_BUTTON]}
		for spell: int in arc:
			o[spell] = [m + Vector2.from_angle(deg_to_rad(arc[spell])) * PORTRAIT_RING, SMALL_BUTTON]
		return o
	var main := size - Vector2(EDGE_MARGIN, EDGE_MARGIN)
	var out := {Tuning.Spell.FIREBALL: [main, MAIN_BUTTON]}
	var ring := {
		Tuning.Spell.LIGHTNING: 180.0, Tuning.Spell.HOMING: 225.0, Tuning.Spell.REFLECT: 270.0,
	}
	for spell: int in ring:
		out[spell] = [main + Vector2.from_angle(deg_to_rad(ring[spell])) * RING_DISTANCE, SMALL_BUTTON]
	out[Tuning.Spell.BLINK] = [main + Vector2(-RING_DISTANCE * 2.0, 10), SMALL_BUTTON]
	return out


func _input(event: InputEvent) -> void:
	if not visible or not enabled or input == null:
		return
	if event is InputEventScreenTouch:
		var pos := (make_input_local(event) as InputEventScreenTouch).position
		if event.pressed:
			_on_press(event.index, pos)
		else:
			_on_release(event.index)
	elif event is InputEventScreenDrag:
		var pos := (make_input_local(event) as InputEventScreenDrag).position
		if event.index == _stick_finger:
			_stick_pos = pos
			_update_stick()
		elif event.index == _aim_finger:
			_aim_pos = pos
			aim_changed.emit(_aim_spell, _aim_direction(), true)
	queue_redraw()


func _on_press(finger: int, pos: Vector2) -> void:
	var global_pos := get_global_transform() * pos
	for b in blockers:
		if is_instance_valid(b) and b.is_visible_in_tree() and b.get_global_rect().has_point(global_pos):
			return
	var spell := _button_at(pos)
	if spell >= 0 and _aim_finger == -1:
		if not _owned.has(spell):
			return
		_aim_finger = finger
		_aim_spell = spell
		_aim_pos = pos
		_aim_start = pos
		get_viewport().set_input_as_handled()
	elif pos.x < size.x * STICK_ZONE and pos.distance_to(stick_center()) <= STICK_GRAB and _stick_finger == -1:
		_stick_finger = finger
		_stick_origin = stick_center()
		_stick_pos = pos
		_update_stick()
		get_viewport().set_input_as_handled()


func _on_release(finger: int) -> void:
	if finger == _stick_finger:
		_stick_finger = -1
		input.touch_move = Vector2.ZERO
	elif finger == _aim_finger:
		_cast_aimed()
		_aim_finger = -1
		aim_changed.emit(_aim_spell, Vector2.ZERO, false)


func _release_all() -> void:
	_stick_finger = -1
	_aim_finger = -1
	if input:
		input.touch_move = Vector2.ZERO
	aim_changed.emit(_aim_spell, Vector2.ZERO, false)


## 고정 조이스틱 중심 (왼쪽 아래)
func stick_center() -> Vector2:
	if size.y > size.x:   # 세로 화면: 왼쪽 끝 쪽으로 (오른쪽 버튼 부채꼴과 안 겹치게)
		return Vector2(70, size.y - STICK_MARGIN)
	return Vector2(STICK_MARGIN, size.y - STICK_MARGIN)


func _update_stick() -> void:
	# 조이스틱 자리는 고정. 손가락이 판 밖으로 나가도 방향만 따르고 세기는 최대
	var offset := (_stick_pos - _stick_origin).limit_length(STICK_RADIUS)
	# 화면에서 끈 방향 → 월드 방향. 카메라가 42° 기울어 있어서 그대로 쓰면 대각선이 눕고 위아래가 느려 보인다
	if offset.length() <= STICK_DEADZONE:
		input.touch_move = Vector2.ZERO
	else:
		var strength := clampf((offset.length() - STICK_DEADZONE) / (STICK_RADIUS - STICK_DEADZONE), 0.0, 1.0)
		input.touch_move = _screen_to_world_dir(offset) * strength


func _cast_aimed() -> void:
	var drag := _aim_pos - _aim_start
	var me := input.own_position
	if drag.length() < DEADZONE:
		match _aim_spell:
			Tuning.Spell.REFLECT:
				input.cast(_aim_spell, me)
			Tuning.Spell.HOMING:   # 유도탄은 바라보는 방향 앞쪽에서 가까운 적을 쫓는다
				input.cast_forward(_aim_spell, 200.0)
			_:   # 화염구·번개·점멸: 바라보는 방향으로 (방향만 쓰니 조준점은 멀리)
				input.cast_forward(_aim_spell, 1000.0)
		return
	var dir := _aim_direction()
	# 방향만 쓰는 스킬은 조준점을 멀리 찍는다: 참가자 화면의 내 위치와 방장 쪽 내 위치가 조금 달라도 방향이 거의 안 틀어진다
	var reach := 1000.0
	if _aim_spell == Tuning.Spell.HOMING:  # 유도탄은 조준점 근처의 적을 고른다
		reach = 200.0
	elif _aim_spell == Tuning.Spell.BLINK:  # 점멸은 끈 거리만큼 (최대 사거리)
		reach = float(Tuning.SPELLS[_aim_spell]["range"]) * clampf(drag.length() / 60.0, 0.3, 1.0)
	input.cast(_aim_spell, me + dir * reach)


## 조준 방향 (월드). 공격 스킬은 조준 보정이 들어간다 (조준선도 보정된 방향으로 그려져서 미리 보인다)
func _aim_direction() -> Vector2:
	var drag := _aim_pos - _aim_start
	if drag.length() < DEADZONE:
		return Vector2.ZERO
	var dir := _screen_to_world_dir(drag)
	if _aim_spell in [Tuning.Spell.FIREBALL, Tuning.Spell.LIGHTNING, Tuning.Spell.HOMING]:
		var data: Dictionary = Tuning.SPELLS[_aim_spell]
		var max_dist := float(data.get("range", 280.0)) * Tuning.AIM_ASSIST_RANGE
		dir = assist_direction(input.own_position, dir, input.enemy_positions, deg_to_rad(Tuning.AIM_ASSIST_ANGLE), max_dist)
	return dir


## 모바일 조준 보정: 손가락으로 끈 방향(dir)에서 max_angle 안, max_dist 안에 있는 적 중 가장 각도가 가까운 적 쪽으로.
## 없으면 dir 그대로. 폰은 마우스보다 조준이 거칠어서 PC와 같은 방에서 붙어도 덜 불리하게
static func assist_direction(me: Vector2, dir: Vector2, enemies: Array, max_angle: float, max_dist: float) -> Vector2:
	var best := dir
	var best_angle := max_angle
	for e: Vector2 in enemies:
		var to := e - me
		if to.length() < 1.0 or to.length() > max_dist:
			continue
		var a := absf(dir.angle_to(to))
		if a <= best_angle:
			best_angle = a
			best = to.normalized()
	return best


## 화면 방향 → 월드 방향 (3D 카메라가 기울어져 있어도 맞도록 화면 → 월드 변환을 거친다)
func _screen_to_world_dir(screen_dir: Vector2) -> Vector2:
	if view == null:
		return screen_dir.normalized()
	var me := input.own_position
	var me_screen: Vector2 = view.world_to_screen(me)
	var target: Vector2 = view.screen_to_world(me_screen + screen_dir.normalized() * 60.0)
	var dir := target - me
	return dir.normalized() if dir.length() > 0.001 else screen_dir.normalized()


func _button_at(pos: Vector2) -> int:
	var layout := buttons()
	for spell: int in layout:
		var b: Array = layout[spell]
		if pos.distance_to(b[0]) <= float(b[1]) + 8.0:
			return spell
	return -1


func _button_center(spell: int) -> Vector2:
	return buttons().get(spell, [Vector2.ZERO])[0]


# ─────────────────────────── 그리기 ───────────────────────────

func _draw() -> void:
	if not enabled:
		return
	# 조이스틱 (늘 같은 자리에 보인다. 잡고 있으면 더 진하게)
	var held := _stick_finger != -1
	var stick_c := stick_center()
	var knob := stick_c + (_stick_pos - stick_c).limit_length(STICK_RADIUS) if held else stick_c
	draw_circle(stick_c, STICK_RADIUS, Color(0.08, 0.07, 0.1, 0.45 if held else 0.3))
	draw_arc(stick_c, STICK_RADIUS, 0.0, TAU, 40, Color(1, 1, 1, 0.45 if held else 0.25), 1.5)
	draw_circle(knob, STICK_KNOB, Color(1, 1, 1, 0.6 if held else 0.3))
	draw_arc(knob, STICK_KNOB, 0.0, TAU, 24, Color(1, 1, 1, 0.8 if held else 0.45), 1.0)

	# 스킬 버튼
	var cds: Array = _entry.get("cd", [])
	var layout := buttons()
	for spell: int in layout:
		var center: Vector2 = layout[spell][0]
		var radius: float = layout[spell][1]
		var owned := _owned.has(spell)
		var pressed := spell == _aim_spell and _aim_finger != -1
		if not owned:   # 아직 없는 스킬 자리: 흐린 테두리만 (빈 원이 싸움 장면을 가리지 않게)
			draw_arc(center, radius, 0.0, TAU, 32, Color(1, 1, 1, 0.12), 1.0)
			continue
		draw_circle(center, radius, Color(0.08, 0.07, 0.1, 0.8 if pressed else 0.5))
		if owned:
			Look.draw_spell_icon(self, spell, center, radius * 1.2)
			var cd: float = cds[spell] if cds.size() > spell else 0.0
			if cd > 0.0:
				var full := Tuning.spell_cooldown(spell, int(_owned[spell]), int(_branches.get(spell, 0)))
				draw_circle(center, radius, Color(0, 0, 0, 0.55))
				draw_arc(center, radius - 1.5, -PI / 2.0, -PI / 2.0 + TAU * (1.0 - cd / full), 32, Color(1, 1, 1, 0.6), 3.0)
		var ring_color: Color = Look.SPELL_COLORS.get(spell, Color.WHITE) if pressed else Color(1, 1, 1, 0.3 if owned else 0.1)
		draw_arc(center, radius, 0.0, TAU, 40, ring_color, 2.5 if pressed else 1.5)
		if pressed:
			var drag := (_aim_pos - _aim_start).limit_length(radius * 1.6)
			draw_circle(center + drag, 8.0, Color(1, 1, 1, 0.7))
