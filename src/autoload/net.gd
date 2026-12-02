extends Node
## 네트워크 연결 관리 (autoload: Net)
##
## 전송 계층(지금은 ENet = IP 직접 접속, 나중에 Steam)은 이 파일 안에서만 다룬다.
## 게임 코드는 Godot의 multiplayer API(rpc, peer id)만 쓰기 때문에
## 여기서 ENetMultiplayerPeer → SteamMultiplayerPeer로 바꿔도 나머지는 그대로 동작한다.

signal connected       ## 클라이언트: 호스트 접속 성공
signal connect_failed  ## 클라이언트: 접속 실패

const DEFAULT_PORT := 24680

## 메뉴로 돌아왔을 때 보여줄 메시지 (예: "호스트와 연결이 끊어졌어요.")
var last_message := ""

var _lan_addresses: PackedStringArray = []


func _ready() -> void:
	multiplayer.connected_to_server.connect(func() -> void: connected.emit())
	multiplayer.connection_failed.connect(_on_connection_failed)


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


func leave() -> void:
	multiplayer.multiplayer_peer.close()
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()


## 클라이언트 → 호스트 왕복 시간(ms). ENet 전용이라 Steam으로 바꾸면 여기만 고친다.
func ping_ms() -> int:
	var peer := multiplayer.multiplayer_peer as ENetMultiplayerPeer
	if peer == null or multiplayer.is_server():
		return -1
	var host_peer := peer.get_peer(1)
	if host_peer == null:
		return -1
	return int(host_peer.get_statistic(ENetPacketPeer.PEER_ROUND_TRIP_TIME))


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
