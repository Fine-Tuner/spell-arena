class_name DevArgs
## 개발·테스트용 명령줄 옵션.
##
##   --host               실행하자마자 방 만들기
##   --join=127.0.0.1     실행하자마자 참가
##   --bot                내 캐릭터가 자동으로 움직임 (호스트는 왼쪽, 클라이언트는 오른쪽)
##   --test-seconds=5     1초마다 상태를 출력하고 N초 뒤 종료
##
## 예) godot --headless --path . -- --host --bot --test-seconds=5


static func has(flag: String) -> bool:
	return _all().has("--" + flag)


static func value(key: String) -> String:
	var prefix := "--%s=" % key
	for arg in _all():
		if arg.begins_with(prefix):
			return arg.substr(prefix.length())
	return ""


static func _all() -> PackedStringArray:
	return OS.get_cmdline_args() + OS.get_cmdline_user_args()
