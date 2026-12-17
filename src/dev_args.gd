class_name DevArgs
## 개발·테스트용 명령줄 옵션.
##
##   --offline            혼자 연습으로 바로 시작
##   --print-stats        (방장) 경기가 끝나면 기록 요약을 [STATS] 로 출력
##   --no-stats           (방장) 경기 기록을 로비로 보내지 않음 (테스트용)
##   --arena=ice          (방장) 맵 고정: normal / ice / abyss / slime / redlight / bouncy / carousel / storm / donut / pillars / duel (대기실 포함)
##   --team               (방장) 처음부터 팀전 (레드 대 블루)
##   --augs=all           (방장) 경기 시작 때 모두에게 증강 + 모든 스킬 (all 또는 orbs,triple 처럼 Tuning.Aug 이름)
##   --buff=clones        (방장) 신비 상자 내용 고정 (Tuning.Buff 이름: giant, clones, bomb, bloat ...)
##   --events-soon        (방장) 전투가 시작되면 보급 상자·운석비를 바로 (연출 확인용)
##   --auto-rematch       (방장) 경기 결과 화면에서 "한 판 더"를 자동으로 누름 (테스트용)
##   --tutorial           (--offline과 함께) 첫 판 따라 하기로 시작 (--bot이면 AI가 끝까지 진행)
##   --online-host        온라인 방 만들기 (--lobby=ws://127.0.0.1:8787/ws 로 로컬 로비 사용)
##   --online-quick       온라인 빠른 시작
##   --online-join=CODE   온라인 방 코드로 참가
##   --relay-only         (온라인) 직접 연결 없이 TURN 중계로만 연결 (휴대폰 데이터 상황 흉내)
##   --drop-lobby-after=초 (온라인) 그 시간 뒤 로비 웹소켓만 끊는다 (게임 연결은 그대로 → 튕기면 안 됨)
##   --host               (개발용 IP 접속) 실행하자마자 방 만들기
##   --join=127.0.0.1     실행하자마자 참가
##   --bot                내 캐릭터를 AI(BotBrain)가 조종
##   --test-seconds=5     1초마다 상태를 출력하고 N초 뒤 종료
##   --bots=3             (호스트) 연습용 봇 N명 추가
##   --autostart          (호스트) 2명 이상이면 바로 경기 시작
##   --name=이름          닉네임 지정 (저장 안 함)
##   --mobile             모바일 조작으로 실행 (PC에서 터치 UI 테스트)
##   --shop-test          (호스트) 바로 상점 단계로 (봇이 1명 이상 있어야 함)
##   --result-test        (호스트) 바로 경기 결과 화면으로 (봇이 1명 이상 있어야 함)
##   --touch-demo         (--mobile과 함께) 가짜 터치로 조이스틱·스킬 조준을 띄움 (스크린샷 확인용)
##   --touch-qa           (--mobile과 함께) 경기 시작 후 가짜 터치로 이동 방향·조준 방향·떨림을 재서 출력하고 종료 (--qa-only=move: 이동만). tools/touch_qa.sh
##   --view2d             3D 대신 임시 2D 화면으로 (규칙 디버깅용)
##   --fx-demo            1초 뒤 모든 연출을 한 번에 터뜨림 (스크린샷으로 효과 확인, 치명타 포함)
##   --crit-chance=1      (호스트) 치명타 확률 강제 (0~1, 1이면 모든 피격이 치명타 → 연출 확인용)
##   --motion-demo        움직임 확인용 대본 장면 (걷기·180° 돌기·시전·점멸·피격). tools/capture_motion.sh로 녹화
##   --demo-client        (--motion-demo와 함께) 30Hz 스냅샷 보간을 거쳐 그림 (클라이언트 화면과 같게)
##   --menu-demo          0.5초 뒤 게임 중 메뉴를 연다 (스크린샷 확인용)
##   --no-predict         (클라이언트) 내 캐릭터 예측 끄기 (비교용)
##   --walk-test          내 캐릭터가 좌우로 2초씩 왕복 (예측 확인용)
##   --self-trace         내 캐릭터 화면 위치를 매 프레임 출력 (움직임 떨림 확인용)
##   --pos-log            매 프레임 [POS] 시각 월드x y 화면x y 플래그 단계 이동입력x y 출력 (tools/web_qa가 화면 픽셀과 비교)
##   --log-events         라운드·사망·구매 등 주요 이벤트를 콘솔에 출력
##   --screenshot=경로    화면을 PNG로 저장 (--shot-delay=초, 기본 2초)
##
## 예) godot --headless --path . -- --host --bot --test-seconds=5
## 웹: https://.../index.html?args=--online-host,--bot,--test-seconds=20 (쉼표로 구분)


static func has(flag: String) -> bool:
	return _all().has("--" + flag)


static func value(key: String) -> String:
	var prefix := "--%s=" % key
	for arg in _all():
		if arg.begins_with(prefix):
			return arg.substr(prefix.length())
	return ""


## --screenshot=경로 가 있으면 delay초 뒤 화면을 저장 (quit_after면 그 뒤 종료)
static func maybe_screenshot(node: Node, quit_after: bool) -> void:
	var path := value("screenshot")
	if path == "":
		return
	var delay := value("shot-delay").to_float()
	node.get_tree().create_timer(delay if delay > 0.0 else 2.0).timeout.connect(func() -> void:
		var err := node.get_viewport().get_texture().get_image().save_png(path)
		print("[SHOT] %s (%s)" % [path, error_string(err)])
		if quit_after:
			node.get_tree().quit()
	)


static var _web_args: PackedStringArray = []
static var _web_parsed := false


static func _all() -> PackedStringArray:
	return OS.get_cmdline_args() + OS.get_cmdline_user_args() + _web_query_args()


## 웹 버전: 주소 뒤 ?args=--online-host,--bot,--test-seconds=20 처럼 붙인 옵션을 읽는다 (디버깅용)
static func _web_query_args() -> PackedStringArray:
	if not _web_parsed:
		_web_parsed = true
		if OS.has_feature("web"):
			var raw: Variant = JavaScriptBridge.eval("new URLSearchParams(window.location.search).get('args') || ''", true)
			if raw is String and raw != "":
				for part: String in (raw as String).split(",", false):
					_web_args.append(part.strip_edges())
	return _web_args
