class_name Hud
extends Control
## 게임 화면 위 UI. 상태(frame, roster)를 받아 보여주기만 한다.
## UI 노드를 코드로 만든다 — 구조가 한 파일에 다 보이고, 수정할 때 씬 파일과 어긋날 일이 없다.

signal start_requested

const FONT_SMALL := 8
const FONT_NORMAL := 10

var _status: Label
var _phase: Label
var _board: Label
var _start_button: Button


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE

	_status = _label(FONT_SMALL, Vector2(4, 2))
	_status.modulate = Color(1, 1, 1, 0.7)

	_phase = _label(FONT_NORMAL, Vector2.ZERO)
	_phase.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_phase.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_phase.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_phase.position.y = 4

	_board = _label(FONT_SMALL, Vector2.ZERO)
	_board.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_board.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_board.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_board.position = Vector2(-4, 4)

	_start_button = Button.new()
	_start_button.text = "경기 시작 (Enter)"
	_start_button.focus_mode = Control.FOCUS_NONE
	_start_button.add_theme_font_size_override("font_size", FONT_NORMAL)
	_start_button.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_start_button.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_start_button.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_start_button.position.y = -40
	_start_button.pressed.connect(func() -> void: start_requested.emit())
	add_child(_start_button)


func render(frame: Dictionary, roster: Dictionary, me: int, is_host: bool, status: String) -> void:
	_status.text = status
	var phase: int = frame.get("ph", Tuning.Phase.WARMUP)
	_start_button.visible = is_host and phase == Tuning.Phase.WARMUP
	match phase:
		Tuning.Phase.WARMUP:
			_phase.text = "대기실 — 호스트가 시작하면 경기가 시작돼요" if not is_host else "대기실"
		_:
			_phase.text = ""
	_board.text = _board_text(roster, me)


func on_event(_ev: Dictionary, _roster: Dictionary, _me: int) -> void:
	pass


func _board_text(roster: Dictionary, me: int) -> String:
	var lines := PackedStringArray()
	for id: int in roster:
		var info: Dictionary = roster[id]
		var mark := "▶ " if id == me else ""
		lines.append("%s%s [%s]" % [mark, info.get("name", "?"), platform_label(info.get("pf", 0))])
	return "\n".join(lines)


static func platform_label(platform: int) -> String:
	match platform:
		Tuning.Platform.MOBILE:
			return "모바일"
		Tuning.Platform.BOT:
			return "봇"
	return "PC"


func _label(font_size: int, pos: Vector2) -> Label:
	var l := Label.new()
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	l.add_theme_constant_override("outline_size", 3)
	l.position = pos
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(l)
	return l
