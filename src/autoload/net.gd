extends Node
## 네트워크 연결 관리 (autoload: Net)
##
## 전송 계층(지금은 ENet = IP 직접 접속, 나중에 Steam)은 이 파일 안에서만 다룬다.
## 게임 코드는 Godot의 multiplayer API(rpc, peer id)만 쓰기 때문에
## 여기서 ENetMultiplayerPeer → SteamMultiplayerPeer로 바꿔도 나머지는 그대로 동작한다.

signal connected       ## 클라이언트: 호스트 접속 성공
signal connect_failed  ## 클라이언트: 접속 실패

const DEFAULT_PORT := 24680
const PROFILE_PATH := "user://profile.cfg"

## 메뉴로 돌아왔을 때 보여줄 메시지 (예: "호스트와 연결이 끊어졌어요.")
var last_message := ""
## 내 닉네임 (user://profile.cfg에 저장)
var player_name := ""
## 이 기기의 플랫폼 (Tuning.Platform). 다른 플레이어에게 PC/모바일로 표시된다
var platform: int = Tuning.Platform.PC
## 마지막으로 접속한 주소 (메뉴에 미리 채워둔다)
var last_address := "127.0.0.1"

var _lan_addresses: PackedStringArray = []


func _ready() -> void:
	multiplayer.connected_to_server.connect(func() -> void: connected.emit())
	multiplayer.connection_failed.connect(_on_connection_failed)
	platform = _detect_platform()
	_load_profile()


func set_player_name(raw: String) -> void:
	player_name = clean_name(raw, randi())
	_save_profile()


func remember_address(address: String) -> void:
	last_address = address
	_save_profile()


func _save_profile() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("profile", "name", player_name)
	cfg.set_value("profile", "last_address", last_address)
	cfg.save(PROFILE_PATH)


## 닉네임 정리: 앞뒤 공백 제거, 길이 제한, 비어 있으면 "마법사123"
static func clean_name(raw: String, id: int) -> String:
	var n := raw.strip_edges().replace("\n", " ").substr(0, Tuning.NAME_MAX_LENGTH)
	return n if n != "" else "마법사%d" % (absi(id) % 1000)


func _load_profile() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(PROFILE_PATH) == OK:
		player_name = cfg.get_value("profile", "name", "")
		last_address = cfg.get_value("profile", "last_address", "127.0.0.1")
	if DevArgs.value("name") != "":
		player_name = DevArgs.value("name")
	if player_name == "":
		player_name = clean_name("", randi())


func _detect_platform() -> int:
	if DevArgs.has("mobile"):
		return Tuning.Platform.MOBILE
	if OS.has_feature("mobile") or OS.has_feature("web_android") or OS.has_feature("web_ios"):
		return Tuning.Platform.MOBILE
	return Tuning.Platform.PC


## 방 만들기. 성공하면 이 컴퓨터가 서버(peer id = 1)가 된다.
func host(port: int = DEFAULT_PORT) -> Error:
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_server(port, Tuning.MAX_PLAYERS - 1)
	if err == OK:
		multiplayer.multiplayer_peer = peer
	return err


## 참가. 결과는 connected / connect_failed 시그널로 온다.
func join(address: String, port: int = DEFAULT_PORT) -> Error:
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_client(address, port)
	if err == OK:
		multiplayer.multiplayer_peer = peer
	return err


## 혼자 연습: 네트워크 없이 내가 방장(판정)인 상태로 시작 (봇과 플레이)
## 혼자 연습. tutorial = true 면 첫 판 따라 하기로 시작
var tutorial := false


func start_offline(with_tutorial: bool = false) -> void:
	leave()
	tutorial = with_tutorial


func leave() -> void:
	Online.leave_room()
	multiplayer.multiplayer_peer.close()
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()


## 지금 연결 방식: "online" (WebRTC 방) / "lan" (ENet, 개발·테스트용) / "offline" (혼자 연습)
func mode() -> String:
	if Online.in_room:
		return "online"
	if multiplayer.multiplayer_peer is ENetMultiplayerPeer:
		return "lan"
	return "offline"


## 같은 공유기 안에서 접속할 때 쓰는 내 IP (192.168.x.x 등)
func lan_addresses() -> PackedStringArray:
	if _lan_addresses.is_empty():
		for addr in IP.get_local_addresses():
			if _is_private_ipv4(addr):
				_lan_addresses.append(addr)
	return _lan_addresses


func _on_connection_failed() -> void:
	leave()
	connect_failed.emit()


static func _is_private_ipv4(addr: String) -> bool:
	if addr.begins_with("192.168.") or addr.begins_with("10."):
		return true
	if addr.begins_with("172."):
		var second := addr.get_slice(".", 1).to_int()
		return second >= 16 and second <= 31
	return false
