class_name NetLog
## 연결 기록 (항상 켜져 있음). 멀티 플레이 중 누가 튕겼을 때 "왜" 튕겼는지 알 수 있게 남긴다.
##
## 남기는 것: 로비 연결 열림/끊김, 방 만들기·참가, 로비 알림(나감·방 닫힘)과 무시 여부,
##            WebRTC 상대별 연결 상태 변화와 걸린 시간, 직접/중계 여부, 상대 들어옴/나감,
##            방장 응답 끊김, 경기 중단, 게임 화면을 나간 이유.
## 보는 법: 콘솔에 [NETLOG] 로 바로 찍히고, 최근 기록은 메모리에 남아서 메뉴의 "연결 기록 복사" 버튼으로
##          클립보드에 복사할 수 있다 (휴대폰에서 복사해 메신저로 보내기). 데스크톱은 user://net_log.txt 에도 저장.

const MAX_LINES := 400

static var _lines: PackedStringArray = []
static var _start_ms := -1
static var unexpected_leave := false   ## 마지막 게임이 "원하지 않게" 끝났나 (메뉴에서 복사 버튼을 눈에 띄게)


## 한 줄 남기기. 시각은 앱 시작 후 초 + 현재 시각(로컬)
static func add(text: String) -> void:
	if _start_ms < 0:
		_start_ms = Time.get_ticks_msec()
	var t := Time.get_datetime_dict_from_system()
	var line := "%7.2fs %02d:%02d:%02d %s" % [(Time.get_ticks_msec() - _start_ms) / 1000.0, t.hour, t.minute, t.second, text]
	_lines.append(line)
	if _lines.size() > MAX_LINES:
		_lines = _lines.slice(_lines.size() - MAX_LINES)
	print("[NETLOG] " + line)


## 복사·저장용 전체 기록 (맨 위에 기기 정보)
static func dump() -> String:
	var head := "Spell Arena 연결 기록 | %s | %s %s | %s" % [
		Time.get_datetime_string_from_system(), OS.get_name(), OS.get_model_name(),
		"웹" if OS.has_feature("web") else "앱"]
	if OS.has_feature("web"):
		var ua: Variant = JavaScriptBridge.eval("navigator.userAgent", true)
		head += "\n" + str(ua)
	return head + "\n" + "\n".join(_lines)


static func copy_to_clipboard() -> void:
	DisplayServer.clipboard_set(dump())


## 데스크톱: 파일로도 남긴다 (웹은 파일 접근이 불편해서 복사 버튼으로)
static func save() -> void:
	if OS.has_feature("web"):
		return
	var f := FileAccess.open("user://net_log.txt", FileAccess.WRITE)
	if f:
		f.store_string(dump())
