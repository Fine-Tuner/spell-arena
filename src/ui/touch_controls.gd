class_name TouchControls
extends Control
## 모바일 조작.
##   왼쪽 화면: 아무 곳이나 누르면 그 자리에 가상 조이스틱이 생긴다 (끌면 이동)
##   오른쪽 아래: 스킬 버튼. 누른 채 끌면 조준선이 보이고 떼면 그 방향으로 시전.
##               그냥 탭하면 가장 가까운 적에게 자동 조준 (반사막은 즉시, 점멸은 바라보는 방향)
##
## 손가락마다 index가 있어서 조이스틱과 스킬 버튼을 동시에 누를 수 있다 (멀티터치).
## 실제 시전은 LocalInput.cast()로 — 키보드로 누른 것과 똑같이 호스트에 전달된다.

signal aim_changed(spell: int, dir: Vector2, active: bool)

const STICK_RADIUS := 36.0
const STICK_ZONE := 0.42           ## 화면 왼쪽 이 비율까지 조이스틱 영역
const DEADZONE := 10.0             ## 이보다 덜 끌면 "탭"
const MAIN_BUTTON := 32.0          ## 화염구 (반지름, 640×360 기준 픽셀). 폰에서 엄지로 누르기 편한 크기
const SMALL_BUTTON := 22.0
const RING_DISTANCE := 72.0        ## 화염구 중심 ~ 작은 버튼 중심
const EDGE_MARGIN := 58.0          ## 화면 오른쪽·아래 끝 ~ 화염구 중심

var input: LocalInput
var view: Node                     ## world_to_screen / screen_to_world 를 가진 화면
var enabled := true                ## 움직일 수 있는 단계인가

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


func set_state(entry: Dictionary, owned: Dictionary, can_act: bool) -> void:
	_entry = entry
	_owned = owned
	if enabled and not can_act:
		_release_all()
	enabled = can_act
	queue_redraw()


## 스킬 버튼 배치: {spell: [중심, 반지름]}. 큰 화염구 버튼을 중심으로 둥글게.
func buttons() -> Dictionary:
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
	var spell := _button_at(pos)
	if spell >= 0 and _aim_finger == -1:
		if not _owned.has(spell):
			return
		_aim_finger = finger
		_aim_spell = spell
		_aim_pos = pos
		_aim_start = pos
		get_viewport().set_input_as_handled()
	elif pos.x < size.x * STICK_ZONE and _stick_finger == -1:
		_stick_finger = finger
		_stick_origin = pos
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


func _update_stick() -> void:
	var offset := _stick_pos - _stick_origin
	# 손가락이 반지름 밖으로 나가면 조이스틱 중심이 따라온다 (방향 바꾸기 쉽게)
	if offset.length() > STICK_RADIUS:
		_stick_origin = _stick_pos - offset.normalized() * STICK_RADIUS
		offset = _stick_pos - _stick_origin
	# 화면에서 끈 방향 → 월드 방향. 카메라가 42° 기울어 있어서 그대로 쓰면 대각선이 눕고 위아래가 느려 보인다
	if offset.length() <= 3.0:
		input.touch_move = Vector2.ZERO
	else:
		input.touch_move = _screen_to_world_dir(offset) * (offset.length() / STICK_RADIUS)


func _cast_aimed() -> void:
	var drag := _aim_pos - _aim_start
	var me := input.own_position
	if drag.length() < DEADZONE:
		match _aim_spell:
			Tuning.Spell.REFLECT:
				input.cast(_aim_spell, me)
			Tuning.Spell.BLINK:
				input.cast_forward(_aim_spell)
			_:
				input.cast(_aim_spell, input.nearest_enemy_or_forward())
		return
	var dir := _aim_direction()
	# 방향만 쓰는 스킬은 조준점을 멀리 찍는다: 참가자 화면의 내 위치와 방장 쪽 내 위치가 조금 달라도 방향이 거의 안 틀어진다
	var reach := 1000.0
	if _aim_spell == Tuning.Spell.HOMING:  # 유도탄은 조준점 근처의 적을 고른다
		reach = 200.0
	elif _aim_spell == Tuning.Spell.BLINK:  # 점멸은 끈 거리만큼 (최대 사거리)
		reach = float(Tuning.SPELLS[_aim_spell]["range"]) * clampf(drag.length() / 60.0, 0.3, 1.0)
	input.cast(_aim_spell, me + dir * reach)


## 조준 방향 (월드)
func _aim_direction() -> Vector2:
	var drag := _aim_pos - _aim_start
	if drag.length() < DEADZONE:
		return Vector2.ZERO
	return _screen_to_world_dir(drag)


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
	# 조이스틱
	if _stick_finger != -1:
		draw_circle(_stick_origin, STICK_RADIUS, Color(1, 1, 1, 0.08))
		draw_arc(_stick_origin, STICK_RADIUS, 0.0, TAU, 32, Color(1, 1, 1, 0.35), 1.5)
		draw_circle(_stick_pos, 13.0, Color(1, 1, 1, 0.5))
	else:
		var hint := Vector2(70, size.y - 70)
		draw_arc(hint, STICK_RADIUS, 0.0, TAU, 32, Color(1, 1, 1, 0.12), 1.0)

	# 스킬 버튼
	var cds: Array = _entry.get("cd", [])
	var layout := buttons()
	for spell: int in layout:
		var center: Vector2 = layout[spell][0]
		var radius: float = layout[spell][1]
		var owned := _owned.has(spell)
		var pressed := spell == _aim_spell and _aim_finger != -1
		draw_circle(center, radius, Color(0.08, 0.07, 0.1, 0.75 if owned else 0.35))
		if owned:
			Look.draw_spell_icon(self, spell, center, radius * 1.2)
			var cd: float = cds[spell] if cds.size() > spell else 0.0
			if cd > 0.0:
				var full := Tuning.spell_cooldown(spell, int(_owned[spell]))
				draw_circle(center, radius, Color(0, 0, 0, 0.55))
				draw_arc(center, radius - 1.5, -PI / 2.0, -PI / 2.0 + TAU * (1.0 - cd / full), 32, Color(1, 1, 1, 0.6), 3.0)
		var ring_color: Color = Look.SPELL_COLORS.get(spell, Color.WHITE) if pressed else Color(1, 1, 1, 0.3 if owned else 0.1)
		draw_arc(center, radius, 0.0, TAU, 40, ring_color, 2.5 if pressed else 1.5)
		if pressed:
			var drag := (_aim_pos - _aim_start).limit_length(radius * 1.6)
			draw_circle(center + drag, 8.0, Color(1, 1, 1, 0.7))
