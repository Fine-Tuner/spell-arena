class_name PauseMenu
extends PanelContainer
## 게임 중 메뉴 (Esc 또는 화면 위 "메뉴" 버튼). 온라인 게임이라 게임은 멈추지 않는다.

signal leave_requested

var _volume: HSlider
var _music: HSlider
var _fullscreen: Button


func _ready() -> void:
	visible = false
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
	_fullscreen.visible = not OS.has_feature("mobile")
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
	_refresh()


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
