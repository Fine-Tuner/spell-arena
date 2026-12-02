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

	# 위쪽 줄: 왼쪽 상태 / 가운데 단계 / 오른쪽 점수판 (모두 화면 폭 전체를 쓰고 정렬만 다르게)
	_status = _top_label(FONT_SMALL, HORIZONTAL_ALIGNMENT_LEFT)
	_status.modulate = Color(1, 1, 1, 0.7)
	_phase = _top_label(FONT_NORMAL, HORIZONTAL_ALIGNMENT_CENTER)
	_board = _top_label(FONT_SMALL, HORIZONTAL_ALIGNMENT_RIGHT)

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
	_start_button.disabled = roster.size() < Tuning.MIN_PLAYERS_TO_START
	_phase.text = _phase_text(frame, roster, is_host)
	_board.text = _board_text(roster, me)


func _phase_text(frame: Dictionary, roster: Dictionary, is_host: bool) -> String:
	var round_no: int = frame.get("rd", 0)
	var left := ceili(float(frame.get("pt", 0.0)))
	match int(frame.get("ph", 0)):
		Tuning.Phase.WARMUP:
			if roster.size() < Tuning.MIN_PLAYERS_TO_START:
				return "대기실 · 상대를 기다리는 중 (스킬 연습 가능)"
			return "대기실 · Enter로 경기 시작" if is_host else "대기실 · 호스트가 시작하길 기다리는 중"
		Tuning.Phase.COUNTDOWN:
			return "라운드 %d · %d" % [round_no, left]
		Tuning.Phase.FIGHT:
			return "라운드 %d · 아레나 축소까지 %d초" % [round_no, ceili(float(frame.get("st", 0.0)))]
		Tuning.Phase.ROUND_END:
			var winner: int = frame.get("rw", 0)
			return "라운드 %d 승리: %s" % [round_no, _name(roster, winner)] if winner != 0 else "라운드 %d 무승부" % round_no
		Tuning.Phase.SHOP:
			return "상점 · 다음 라운드까지 %d초" % left
		Tuning.Phase.MATCH_END:
			return "★ %s 경기 승리! ★" % _name(roster, frame.get("mw", 0))
	return ""


static func _name(roster: Dictionary, id: int) -> String:
	return str(roster.get(id, {}).get("name", "?"))


func on_event(_ev: Dictionary, _roster: Dictionary, _me: int) -> void:
	pass


func _board_text(roster: Dictionary, me: int) -> String:
	var lines := PackedStringArray()
	for id: int in roster:
		var info: Dictionary = roster[id]
		var mark := "▶ " if id == me else ""
		lines.append("%s%s [%s]  %d승 %dG" % [mark, info.get("name", "?"), platform_label(info.get("pf", 0)), info.get("sc", 0), info.get("g", 0)])
	return "\n".join(lines)


static func platform_label(platform: int) -> String:
	match platform:
		Tuning.Platform.MOBILE:
			return "모바일"
		Tuning.Platform.BOT:
			return "봇"
	return "PC"


func _label(font_size: int) -> Label:
	var l := Label.new()
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	l.add_theme_constant_override("outline_size", 3)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(l)
	return l


func _top_label(font_size: int, align: HorizontalAlignment) -> Label:
	var l := _label(font_size)
	l.horizontal_alignment = align
	l.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	l.offset_left = 4
	l.offset_right = -4
	l.offset_top = 3
	return l
