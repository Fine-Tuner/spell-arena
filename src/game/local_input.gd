class_name LocalInput
extends Node
## 이 컴퓨터(또는 폰)의 입력을 PlayerInput으로 만든다.
## 키보드·마우스는 여기서, 터치 조작은 TouchControls가 이 노드의 함수를 호출한다.

signal move_ordered(world_pos: Vector2)   ## 우클릭 이동 → 화면에 표시용
signal start_requested
signal leave_requested   ## Esc (게임 중 메뉴 열기)

const SPELL_ACTIONS := {
	"spell_fireball": Tuning.Spell.FIREBALL,
	"spell_lightning": Tuning.Spell.LIGHTNING,
	"spell_homing": Tuning.Spell.HOMING,
	"spell_reflect": Tuning.Spell.REFLECT,
	"spell_blink": Tuning.Spell.BLINK,
}

var state := PlayerInput.new()
var view: Node                       ## screen_to_world()를 가진 화면 (2D/3D)
var touch_move := Vector2.ZERO       ## 가상 조이스틱 방향 (터치 조작이 채운다)

var own_position := Vector2.ZERO     ## 내 캐릭터의 현재 위치 (탭 시전 방향 계산용)
var own_facing := 0.0
var enemy_positions: Array[Vector2] = []   ## 살아 있는 상대 위치 (모바일 자동 조준용)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("move_to"):
		move_to(_mouse_world())
		get_viewport().set_input_as_handled()
		return
	for action: String in SPELL_ACTIONS:
		if event.is_action_pressed(action, false):
			cast(SPELL_ACTIONS[action], _mouse_world())
			get_viewport().set_input_as_handled()
			return
	if event.is_action_pressed("start_match"):
		start_requested.emit()
	elif event.is_action_pressed("ui_cancel"):
		leave_requested.emit()


## 매 물리 틱마다 호출: 계속 눌려 있는 입력(이동 방향, 조준)을 갱신
func sample() -> void:
	var keys := Input.get_vector("move_left", "move_right", "move_up", "move_down")
	state.move_dir = keys if keys != Vector2.ZERO else touch_move
	state.aim = _mouse_world()


func move_to(world_pos: Vector2) -> void:
	state.target = world_pos
	state.target_seq += 1
	move_ordered.emit(world_pos)


func cast(spell: int, aim_world: Vector2) -> void:
	state.cast_spell = spell
	state.cast_aim = aim_world
	state.cast_seq += 1


## 조준 없이 바라보는 방향으로 시전 (모바일 탭)
func cast_forward(spell: int) -> void:
	cast(spell, own_position + Vector2.from_angle(own_facing) * 100.0)


## 화면에 그려지는 내 캐릭터·상대 정보를 받아둔다
func observe(frame: Dictionary, my_id: int) -> void:
	var players: Dictionary = frame.get("p", {})
	var me: Dictionary = players.get(my_id, {})
	if not me.is_empty():
		own_position = me["pos"]
		own_facing = me["f"]
	enemy_positions.clear()
	for id: int in players:
		if id != my_id and (int(players[id]["fl"]) & PlayerState.FLAG_ALIVE) != 0:
			enemy_positions.append(players[id]["pos"])


## 가장 가까운 상대 위치. 없으면 바라보는 방향 앞
func nearest_enemy_or_forward() -> Vector2:
	var best := own_position + Vector2.from_angle(own_facing) * 100.0
	var best_dist := INF
	for pos in enemy_positions:
		var d := own_position.distance_to(pos)
		if d < best_dist:
			best_dist = d
			best = pos
	return best


func _mouse_world() -> Vector2:
	var screen := get_viewport().get_mouse_position()
	return view.screen_to_world(screen) if view else screen
