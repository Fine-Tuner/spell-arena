class_name PauseMenu
extends PanelContainer
## 게임 중 메뉴 (Esc 또는 화면 위 "메뉴" 버튼). 온라인은 다른 사람이 있어서 멈추지 않고, 혼자 연습은 여는 동안 멈춘다.

signal leave_requested

var _volume: HSlider
var _music: HSlider
var _fullscreen: Button


func _ready() -> void:
	visible = false
	process_mode = Node.PROCESS_MODE_ALWAYS   # 게임이 멈춰도 메뉴는 움직인다
	visibility_changed.connect(func() -> void:
		if Net.mode() == "offline":
			get_tree().paused = visible)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.07, 0.06, 0.09, 0.95)
	style.border_color = Color(1, 1, 1, 0.2)
	style.set_border_width_all(1)
	style.set_content_margin_all(10)
	add_theme_stylebox_override("panel", style)

	var box := VBoxContainer.new()
	box.custom_minimum_size.x = 150
	box.add_theme_constant_override("separation", 6)
	add_child(box)

	var title := Label.new()
	title.text = "메뉴"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)

	box.add_child(_button("계속하기", func() -> void: visible = false))
	_fullscreen = _button("", func() -> void:
		Settings.set_fullscreen(not Settings.fullscreen)
		_refresh())
	_fullscreen.visible = not OS.has_feature("mobile") and not Settings.touch_ui   # 폰에는 F11이 없다
	box.add_child(_fullscreen)

	var vol_label := Label.new()
	vol_label.text = "음량"
	vol_label.add_theme_font_override("font", Look.FONT_SMALL)
	vol_label.add_theme_font_size_override("font_size", 9)
	box.add_child(vol_label)
	_volume = HSlider.new()
	_volume.min_value = 0.0
	_volume.max_value = 1.0
	_volume.step = 0.05
	_volume.focus_mode = Control.FOCUS_NONE
	_volume.value_changed.connect(func(v: float) -> void: Settings.set_volume(v))
	box.add_child(_volume)

	var music_label := Label.new()
	music_label.text = "배경음악"
	music_label.add_theme_font_override("font", Look.FONT_SMALL)
	music_label.add_theme_font_size_override("font_size", 9)
	box.add_child(music_label)
	_music = HSlider.new()
	_music.min_value = 0.0
	_music.max_value = 1.0
	_music.step = 0.05
	_music.focus_mode = Control.FOCUS_NONE
	_music.value_changed.connect(func(v: float) -> void: Settings.set_music(v))
	box.add_child(_music)

	box.add_child(_button("나가기 (메인 메뉴로)", func() -> void: leave_requested.emit()))
	if Settings.touch_ui:   # 손가락으로 누르기 쉽게
		box.custom_minimum_size.x = 190
		box.add_theme_constant_override("separation", 8)
		for b in box.get_children():
			if b is Button:
				(b as Button).custom_minimum_size.y = 34
				Look.style_secondary(b as Button, true)
			elif b is HSlider:
				(b as HSlider).custom_minimum_size.y = 28
	_refresh()


## 혼자 연습으로 게임이 멈춰 있을 때도 Esc로 닫히게 (게임 쪽 입력은 멈춰 있다)
func _unhandled_input(event: InputEvent) -> void:
	if visible and get_tree().paused and event.is_action_pressed("ui_cancel"):
		visible = false
		get_viewport().set_input_as_handled()


func toggle() -> void:
	visible = not visible
	_refresh()


func _refresh() -> void:
	_fullscreen.text = "창 모드로 (F11)" if Settings.fullscreen else "전체 화면 (F11)"
	_volume.set_value_no_signal(Settings.volume)
	_music.set_value_no_signal(Settings.music)


func _button(text: String, on_press: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.pressed.connect(on_press)
	return b
