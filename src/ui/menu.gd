extends Control
## 메인 메뉴: 닉네임 입력, 방 만들기 / 참가.

const GAME_SCENE := "res://src/game/game.tscn"

@onready var _name: LineEdit = %Name
@onready var _address: LineEdit = %Address
@onready var _host_button: Button = %HostButton
@onready var _join_button: Button = %JoinButton
@onready var _status: Label = %Status
@onready var _my_ip: Label = %MyIp
@onready var _title: Label = %Title

var _background: WorldView3D   ## 뒤에서 마법사들이 서성이는 3D 아레나
var _rooms_box: VBoxContainer  ## 같은 와이파이에서 찾은 방 목록
var _t := 0.0


func _ready() -> void:
	_background = WorldView3D.new()
	_background.show_tags = false
	add_child(_background)
	move_child(_background, 0)
	_title.add_theme_font_override("font", Look.FONT_BOLD)
	_title.add_theme_font_size_override("font_size", 22)
	_title.add_theme_color_override("font_color", Color("#ffd84d"))
	_host_button.pressed.connect(_host)
	_join_button.pressed.connect(_join)
	Net.connected.connect(_on_connected)
	Net.connect_failed.connect(_on_connect_failed)
	Online.room_ready.connect(_on_connected)
	Online.room_failed.connect(_on_room_failed)

	_name.text = Net.player_name
	_address.text = Net.last_address

	# 같은 와이파이의 방 자동 찾기
	_rooms_box = VBoxContainer.new()
	_rooms_box.add_theme_constant_override("separation", 3)
	%JoinButton.get_parent().add_child(_rooms_box)
	%JoinButton.get_parent().move_child(_rooms_box, _join_button.get_index() + 1)
	LanDiscovery.rooms_changed.connect(_refresh_rooms)
	LanDiscovery.start_listening()
	_refresh_rooms()
	var ips := Net.lan_addresses()
	_my_ip.text = "내 IP: %s" % (", ".join(ips) if not ips.is_empty() else "알 수 없음")
	_status.text = Net.last_message
	Net.last_message = ""

	_run_dev_args.call_deferred()


## 메뉴 배경: 마법사 셋이 마주 보고 서성이다 가끔 지팡이를 휘두른다
func _process(delta: float) -> void:
	_t += delta
	var c := Tuning.ARENA_CENTER
	var spots := [c + Vector2(40, 30), c + Vector2(125, 45), c + Vector2(90, -40)]
	var players := {}
	var roster := {}
	for i in spots.size():
		var pos: Vector2 = spots[i] + Vector2(sin(_t * 0.6 + i * 2.0), cos(_t * 0.5 + i)) * 6.0
		var to_center := (c - pos).angle() + sin(_t * 0.8 + i * 1.7) * 0.5
		var casting := fmod(_t + i * 1.3, 4.0) < 0.25
		players[i + 1] = {"pos": pos, "f": to_center, "fl": PlayerState.FLAG_ALIVE, "hp": 100.0, "ct": 0.2 if casting else 0.0, "cd": [], "w": 0}
		roster[i + 1] = {"slot": i}
	var frame := {"t": 0, "ph": Tuning.Phase.WARMUP, "ar": Tuning.ARENA_RADIUS, "aw": false, "p": players, "j": {}}
	_background.render(frame, roster, 0, delta)


func _host() -> void:
	_save_name()
	var err := Net.host()
	if err != OK:
		_status.text = "방 만들기 실패: %s" % error_string(err)
		return
	get_tree().change_scene_to_file(GAME_SCENE)


func _join() -> void:
	_save_name()
	var address := _address.text.strip_edges()
	var err := Net.join(address)
	if err != OK:
		_status.text = "접속 실패: %s" % error_string(err)
		return
	_set_busy(true)
	Net.remember_address(address)
	_status.text = "%s 에 접속하는 중..." % address


func _exit_tree() -> void:
	LanDiscovery.stop_listening()


func _refresh_rooms() -> void:
	for child in _rooms_box.get_children():
		child.queue_free()
	var title := Label.new()
	title.add_theme_font_override("font", Look.FONT_SMALL)
	title.add_theme_font_size_override("font_size", 9)
	title.modulate = Color(1, 1, 1, 0.6)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.text = "같은 와이파이의 방" if not LanDiscovery.rooms.is_empty() else "같은 와이파이에서 방을 찾는 중..."
	_rooms_box.add_child(title)
	for room_id: String in LanDiscovery.rooms:
		var room: Dictionary = LanDiscovery.rooms[room_id]
		var ip: String = room["ip"]
		var b := Button.new()
		b.text = "%s의 방 (%d명) 참가" % [room["name"], room["players"]]
		b.focus_mode = Control.FOCUS_NONE
		b.add_theme_color_override("font_color", Color("#ffd84d"))
		b.pressed.connect(func() -> void:
			_address.text = ip
			_join())
		_rooms_box.add_child(b)


func _save_name() -> void:
	if not DevArgs.value("name"):
		Net.set_player_name(_name.text)


var _switching := false


func _on_connected() -> void:
	if _switching:
		return
	_switching = true
	get_tree().change_scene_to_file(GAME_SCENE)


func _on_room_failed(message: String) -> void:
	_set_busy(false)
	_status.text = message


func _on_connect_failed() -> void:
	_set_busy(false)
	_status.text = "접속하지 못했어요. IP와 방이 열려 있는지 확인해 주세요."


func _set_busy(busy: bool) -> void:
	_host_button.disabled = busy
	_join_button.disabled = busy


func _run_dev_args() -> void:
	if DevArgs.has("offline"):
		Net.start_offline()
		_on_connected()
	elif DevArgs.has("online-host"):
		Online.host_room(Net.player_name)
	elif DevArgs.has("online-quick"):
		Online.quick_play(Net.player_name)
	elif DevArgs.value("online-join") != "":
		Online.join_room(DevArgs.value("online-join"), Net.player_name)
	elif DevArgs.has("host"):
		_host()
	elif DevArgs.value("join") != "":
		_address.text = DevArgs.value("join")
		_join()
	else:
		DevArgs.maybe_screenshot(self, true)  # 메뉴 화면 확인용
