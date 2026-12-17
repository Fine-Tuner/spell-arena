extends Node
## 설정 (autoload: Settings): 전체화면, 음량. user://settings.cfg에 저장된다.
## F11 또는 Alt+Enter로 어디서든 전체화면 전환.

const PATH := "user://settings.cfg"
## 화면 기준 크기. PC = 640×360. 터치 기기는 짧은 쪽을 288로 → 글자·버튼이 1.25배 크게 보인다 (모바일 게임 글자 크기)
const DESKTOP_SIZE := Vector2i(640, 360)
const TOUCH_SHORT_SIDE := 288

signal layout_changed            ## 세로/가로가 바뀌었다 (화면 배치를 다시 한다)

var touch_ui := false            ## 폰·태블릿 (또는 --mobile): 터치 조작 + 큰 글씨 배치
var portrait := false            ## 화면이 세로로 길다

var fullscreen := false
var volume := 0.8              ## 0~1 (전체 음량)
var music := 0.7               ## 0~1 (배경음악, 전체 음량에 곱해진다)
var tutorial_done := false     ## 첫 판 따라 하기를 끝냈나 (메뉴 버튼 강조 여부)
var hat := 0                   ## 모자 꾸미기 (Look.HAT_PRESETS 번호)
var job := 0                   ## 직업 (Tuning.Job)
var bot_level := 1             ## 연습용 봇 난이도 (BotBrain.Level: 0 쉬움, 1 보통, 2 어려움)


func _ready() -> void:
	# 웹·모바일은 화면 크기가 제각각이라 정수배 확대를 하면 검은 여백이 크게 남고,
	# 브라우저에서는 클릭 위치까지 어긋난다 → 화면을 꽉 채우는 비정수 확대를 쓴다
	touch_ui = DevArgs.has("mobile") or OS.has_feature("mobile") or OS.has_feature("web_android") or OS.has_feature("web_ios")
	if OS.has_feature("web") or OS.has_feature("mobile") or touch_ui:
		get_tree().root.content_scale_stretch = Window.CONTENT_SCALE_STRETCH_FRACTIONAL
	get_tree().root.size_changed.connect(_update_layout)
	_update_layout()
	var cfg := ConfigFile.new()
	if cfg.load(PATH) == OK:
		fullscreen = cfg.get_value("display", "fullscreen", false)
		volume = cfg.get_value("audio", "volume", 0.8)
		music = cfg.get_value("audio", "music", 0.7)
		bot_level = cfg.get_value("game", "bot_level", 1)
		tutorial_done = cfg.get_value("game", "tutorial_done", false)
		hat = cfg.get_value("game", "hat", 0)
		job = cfg.get_value("game", "job", 0)
	_apply()


func _unhandled_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key and key.pressed and not key.echo:
		if key.keycode == KEY_F11 or (key.keycode == KEY_ENTER and key.alt_pressed):
			set_fullscreen(not fullscreen)
			get_viewport().set_input_as_handled()


## 창 크기·방향에 맞춰 화면 기준 크기를 고른다. 세로면 가로·세로를 바꾼 기준 (aspect=expand라 긴 쪽은 화면 비율만큼 늘어난다)
func _update_layout() -> void:
	var root := get_tree().root
	var win := Vector2(root.size)
	var p := win.y > win.x * 1.05
	var base := Vector2i(TOUCH_SHORT_SIDE * 16 / 9, TOUCH_SHORT_SIDE) if touch_ui else DESKTOP_SIZE
	var target := Vector2i(base.y, base.x) if p else base
	var changed := p != portrait or root.content_scale_size != target
	portrait = p
	root.content_scale_size = target
	if changed:
		layout_changed.emit()


func set_fullscreen(on: bool) -> void:
	fullscreen = on
	_apply()
	_save()


func set_hat(look: int) -> void:
	hat = look
	_save()


func set_job(j: int) -> void:
	job = j
	_save()


func set_tutorial_done() -> void:
	tutorial_done = true
	_save()


func set_bot_level(level: int) -> void:
	bot_level = level
	_save()


func set_volume(v: float) -> void:
	volume = clampf(v, 0.0, 1.0)
	_apply()
	_save()


func set_music(v: float) -> void:
	music = clampf(v, 0.0, 1.0)
	_save()


func _apply() -> void:
	if not OS.has_feature("mobile") and DisplayServer.get_name() != "headless":
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN if fullscreen else DisplayServer.WINDOW_MODE_WINDOWED)
	AudioServer.set_bus_volume_db(0, linear_to_db(maxf(volume, 0.0001)))
	AudioServer.set_bus_mute(0, volume <= 0.001)


func _save() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("display", "fullscreen", fullscreen)
	cfg.set_value("audio", "volume", volume)
	cfg.set_value("audio", "music", music)
	cfg.set_value("game", "bot_level", bot_level)
	cfg.set_value("game", "tutorial_done", tutorial_done)
	cfg.set_value("game", "hat", hat)
	cfg.set_value("game", "job", job)
	cfg.save(PATH)
