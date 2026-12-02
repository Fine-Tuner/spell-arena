extends Control
## 메인 메뉴: 방 만들기 / 참가.

const GAME_SCENE := "res://src/game/game.tscn"

@onready var _address: LineEdit = %Address
@onready var _host_button: Button = %HostButton
@onready var _join_button: Button = %JoinButton
@onready var _status: Label = %Status
@onready var _my_ip: Label = %MyIp


func _ready() -> void:
	_host_button.pressed.connect(_host)
	_join_button.pressed.connect(_join)
	Net.connected.connect(_on_connected)
	Net.connect_failed.connect(_on_connect_failed)

	var ips := Net.lan_addresses()
	_my_ip.text = "내 IP: %s" % (", ".join(ips) if not ips.is_empty() else "알 수 없음")
	_status.text = Net.last_message
	Net.last_message = ""

	_run_dev_args.call_deferred()


func _host() -> void:
	var err := Net.host()
	if err != OK:
		_status.text = "방 만들기 실패: %s" % error_string(err)
		return
	get_tree().change_scene_to_file(GAME_SCENE)


func _join() -> void:
	var address := _address.text.strip_edges()
	var err := Net.join(address)
	if err != OK:
		_status.text = "접속 실패: %s" % error_string(err)
		return
	_set_busy(true)
	_status.text = "%s 에 접속하는 중..." % address


func _on_connected() -> void:
	get_tree().change_scene_to_file(GAME_SCENE)


func _on_connect_failed() -> void:
	_set_busy(false)
	_status.text = "접속하지 못했어요. IP와 방이 열려 있는지 확인해 주세요."


func _set_busy(busy: bool) -> void:
	_host_button.disabled = busy
	_join_button.disabled = busy


func _run_dev_args() -> void:
	if DevArgs.has("host"):
		_host()
	elif DevArgs.value("join") != "":
		_address.text = DevArgs.value("join")
		_join()
