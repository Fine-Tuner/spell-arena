extends Node
## 입력 액션 등록 (autoload: Controls)
##
## 프로젝트 설정(Input Map) 대신 코드로 등록해서 키 배치를 한 파일에서 본다.
## 나중에 키 변경 설정 화면을 만들면 여기서 등록한 InputMap을 런타임에 바꾸면 된다.
## physical_keycode를 쓰기 때문에 한/영 키보드 배열과 상관없이 같은 위치의 키로 동작한다.

const KEYS := {
	"move_up": [KEY_W, KEY_UP],
	"move_down": [KEY_S, KEY_DOWN],
	"move_left": [KEY_A, KEY_LEFT],
	"move_right": [KEY_D, KEY_RIGHT],
	"spell_fireball": [KEY_Q],
	"spell_lightning": [KEY_E],
	"spell_homing": [KEY_R],
	"spell_reflect": [KEY_F],
	"spell_blink": [KEY_SPACE],
	"start_match": [KEY_ENTER, KEY_KP_ENTER],
}

const MOUSE_BUTTONS := {
	"move_to": MOUSE_BUTTON_RIGHT,
}

## HUD에 표시할 키 이름
const SPELL_KEY_LABELS := {
	Tuning.Spell.FIREBALL: "Q",
	Tuning.Spell.LIGHTNING: "E",
	Tuning.Spell.HOMING: "R",
	Tuning.Spell.REFLECT: "F",
	Tuning.Spell.BLINK: "SPC",
}


func _enter_tree() -> void:
	for action: String in KEYS:
		for keycode: int in KEYS[action]:
			var ev := InputEventKey.new()
			ev.physical_keycode = keycode as Key
			_add(action, ev)
	for action: String in MOUSE_BUTTONS:
		var ev := InputEventMouseButton.new()
		ev.button_index = MOUSE_BUTTONS[action]
		_add(action, ev)


func _add(action: String, ev: InputEvent) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action)
	InputMap.action_add_event(action, ev)
