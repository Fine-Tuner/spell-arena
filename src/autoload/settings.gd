extends Node
## 설정 (autoload: Settings): 전체화면, 음량. user://settings.cfg에 저장된다.
## F11 또는 Alt+Enter로 어디서든 전체화면 전환.

const PATH := "user://settings.cfg"

var fullscreen := false
var volume := 0.8              ## 0~1 (전체 음량)


func _ready() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(PATH) == OK:
		fullscreen = cfg.get_value("display", "fullscreen", false)
		volume = cfg.get_value("audio", "volume", 0.8)
	_apply()


func _unhandled_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key and key.pressed and not key.echo:
		if key.keycode == KEY_F11 or (key.keycode == KEY_ENTER and key.alt_pressed):
			set_fullscreen(not fullscreen)
			get_viewport().set_input_as_handled()


func set_fullscreen(on: bool) -> void:
	fullscreen = on
	_apply()
	_save()


func set_volume(v: float) -> void:
	volume = clampf(v, 0.0, 1.0)
	_apply()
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
	cfg.save(PATH)
