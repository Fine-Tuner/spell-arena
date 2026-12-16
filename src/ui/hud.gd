class_name Hud
extends Control
## 게임 화면 위 UI. 상태(frame, roster)를 받아 보여주기만 한다.
## UI 노드를 코드로 만든다 — 구조가 한 파일에 다 보이고, 씬 파일과 어긋날 일이 없다.
##
##   ┌ 상태(IP/핑)          단계·라운드            점수판 ┐
##   │ 처치 알림                                          │
##   │                   [ 가운데 큰 안내 ]               │
##   │                     [경기 시작]                    │
##   └               [체력바 + 스킬 칸 5개]               ┘

signal start_requested
signal add_bot_requested
signal remove_bot_requested
signal bot_level_requested            ## 봇 난이도 바꾸기 (쉬움 → 보통 → 어려움 → 쉬움)
signal rematch_requested              ## 경기 결과 화면에서 "한 판 더" (방장)
signal invite_requested               ## 온라인 방 대기실에서 "초대 링크 복사" (방장)
signal card_requested(index: int)
signal reroll_requested
signal job_requested(job: int)        ## 대기실에서 직업 바꾸기
signal leave_requested

const FONT_SMALL := 9
const FONT_NORMAL := 11
const FONT_BIG := 22
const FEED_SECONDS := 4.0

var _status: Label
var _phase: Label
var _board: Label
var _feed: Label
var _announce: Label
var _chant: Label                     ## 무궁화 꽃이 피었습니다: 술래가 외치는 글자
var _banner: Label                    ## 연속 처치·결투 같은 큰 띠 (모두에게)
var _banner_age := 99.0
var _flash: ColorRect                 ## 처치 순간 화면 번쩍
var _hint: Label
var _controls: Label
var _stall: Label
var _host_tip := ""
var _mobile := false
var _start_button: Button
var _bot_buttons: HBoxContainer
var _bot_level_button: Button
var _tutorial: Label                  ## 따라 하기 안내 (위쪽 가운데, 노란색). 비어 있으면 안 보임
var tutorial_mode := false            ## 따라 하기 중: 봇·시작 버튼 숨김
var rematch_pending := false
var _meteor_warned := false          ## 방장이 "한 판 더"를 눌렀다 (결과 화면이 끝나면 바로 시작)
var _rematch_button: Button
var _invite_button: Button
var _invite_text := ""                ## 화면에 보여 줄 초대 링크 (복사가 안 되는 브라우저도 있어서)
var _spell_bar: SpellBar
var _shop: ShopPanel
var _pause: PauseMenu
var _menu_button: Button
var _job_button: Button               ## 대기실: 내 직업 (누르면 다음 직업)
var _job_desc: Label
var _my_job := 0

var _feed_lines: Array[Dictionary] = []   ## {text, age}
var _announce_age := 99.0
var _last_countdown := -1


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE

	# 위쪽 줄: 왼쪽 상태 / 가운데 단계 / 오른쪽 점수판 (모두 화면 폭 전체를 쓰고 정렬만 다르게)
	_status = _top_label(FONT_SMALL, HORIZONTAL_ALIGNMENT_LEFT, 3)
	_status.modulate = Color(1, 1, 1, 0.7)
	_phase = _top_label(FONT_NORMAL, HORIZONTAL_ALIGNMENT_CENTER, 3)
	_board = _top_label(FONT_SMALL, HORIZONTAL_ALIGNMENT_RIGHT, 3)
	_feed = _top_label(FONT_SMALL, HORIZONTAL_ALIGNMENT_LEFT, 34)

	_announce = _label(FONT_BIG)
	_announce.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_announce.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_announce.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_announce.offset_left = -300
	_announce.offset_right = 300
	_announce.offset_top = -60
	_announce.offset_bottom = -20
	_announce.pivot_offset = Vector2(300, 20)
	_announce.add_theme_constant_override("outline_size", 6)

	_chant = _top_label(FONT_BIG, HORIZONTAL_ALIGNMENT_CENTER, 34)
	_chant.add_theme_constant_override("outline_size", 6)

	_banner = _label(FONT_BIG)
	_banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_banner.offset_left = -300
	_banner.offset_right = 300
	_banner.offset_top = -100
	_banner.offset_bottom = -70
	_banner.pivot_offset = Vector2(300, 15)
	_banner.add_theme_constant_override("outline_size", 6)

	_flash = ColorRect.new()
	_flash.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_flash.color = Color(1, 1, 1, 0)
	add_child(_flash)

	_hint = _label(FONT_NORMAL)
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_hint.offset_left = -200
	_hint.offset_right = 200
	_hint.offset_top = -70
	_hint.offset_bottom = -56

	_tutorial = _top_label(FONT_NORMAL, HORIZONTAL_ALIGNMENT_CENTER, 22)
	_tutorial.add_theme_color_override("font_color", Color("#ffd84d"))
	_tutorial.add_theme_constant_override("outline_size", 4)

	# 왼쪽 아래: 조작법 (대기실에서만)
	_controls = _label(FONT_SMALL)
	_controls.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	_controls.offset_left = 4
	_controls.offset_top = -40
	_controls.offset_right = 200
	_controls.offset_bottom = -4
	_controls.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	_controls.modulate = Color(1, 1, 1, 0.75)

	# 방장 응답이 끊겼을 때 화면 가운데 안내
	_stall = _label(FONT_NORMAL)
	_stall.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_stall.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_stall.offset_left = -250
	_stall.offset_right = 250
	_stall.offset_top = 10
	_stall.offset_bottom = 50
	_stall.add_theme_color_override("font_color", Color("#ffd84d"))
	_stall.text = "방장의 응답을 기다리는 중...\n(방장이 다른 탭·앱으로 가거나 화면을 끄면 멈춰요)"
	_stall.visible = false
	# 웹·모바일 방장: 브라우저 탭/앱이 뒤로 가면 판정이 멈춘다는 안내
	if OS.has_feature("web") or OS.has_feature("mobile"):
		_host_tip = "\n방장은 이 화면을 켜둔 채로 플레이해 주세요"

	_start_button = Button.new()
	_start_button.text = "경기 시작 (Enter)"
	_start_button.focus_mode = Control.FOCUS_NONE
	_start_button.add_theme_font_size_override("font_size", FONT_NORMAL)
	_start_button.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_start_button.offset_left = -60
	_start_button.offset_right = 60
	_start_button.offset_top = -78
	_start_button.offset_bottom = -58
	_start_button.pressed.connect(func() -> void: start_requested.emit())
	add_child(_start_button)

	# 경기 결과 화면: 한 판 더 (방장)
	_rematch_button = Button.new()
	_rematch_button.text = "한 판 더!"
	_rematch_button.focus_mode = Control.FOCUS_NONE
	_rematch_button.add_theme_font_size_override("font_size", FONT_NORMAL)
	_rematch_button.add_theme_color_override("font_color", Color("#ffd84d"))
	_rematch_button.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_rematch_button.offset_left = -60
	_rematch_button.offset_right = 60
	_rematch_button.offset_top = -78
	_rematch_button.offset_bottom = -58
	_rematch_button.pressed.connect(func() -> void:
		rematch_pending = true
		_rematch_button.text = "곧 시작해요!"
		rematch_requested.emit())
	_rematch_button.visible = false
	add_child(_rematch_button)

	# 온라인 방 대기실: 초대 링크 (방장)
	_invite_button = Button.new()
	_invite_button.text = "초대 링크 복사"
	_invite_button.focus_mode = Control.FOCUS_NONE
	_invite_button.add_theme_font_override("font", Look.FONT_SMALL)
	_invite_button.add_theme_font_size_override("font_size", FONT_SMALL)
	_invite_button.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_invite_button.offset_left = -95
	_invite_button.offset_right = 95
	_invite_button.offset_top = -122
	_invite_button.offset_bottom = -104
	_invite_button.pressed.connect(func() -> void: invite_requested.emit())
	_invite_button.visible = false
	add_child(_invite_button)

	# 연습용 봇 추가/제거 (호스트, 대기실에서만)
	_bot_buttons = HBoxContainer.new()
	_bot_buttons.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_bot_buttons.offset_left = -95
	_bot_buttons.offset_right = 95
	_bot_buttons.offset_top = -100
	_bot_buttons.offset_bottom = -82
	_bot_buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	add_child(_bot_buttons)
	for spec: Array in [["봇 빼기", remove_bot_requested], ["봇 추가", add_bot_requested], ["봇: 보통", bot_level_requested]]:
		var b := Button.new()
		b.text = spec[0]
		b.focus_mode = Control.FOCUS_NONE
		b.add_theme_font_override("font", Look.FONT_SMALL)
		b.add_theme_font_size_override("font_size", FONT_SMALL)
		var sig: Signal = spec[1]
		b.pressed.connect(func() -> void: sig.emit())
		_bot_buttons.add_child(b)
		if sig == bot_level_requested:
			_bot_level_button = b

	# 대기실: 직업 바꾸기 (위쪽 가운데). 테스트용이라 처음부터 전부 고를 수 있다
	_job_button = Button.new()
	_job_button.focus_mode = Control.FOCUS_NONE
	_job_button.add_theme_font_override("font", Look.FONT_SMALL)
	_job_button.add_theme_font_size_override("font_size", FONT_SMALL)
	_job_button.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_job_button.offset_left = -80
	_job_button.offset_right = 80
	_job_button.offset_top = 18
	_job_button.offset_bottom = 34
	_job_button.pressed.connect(func() -> void: job_requested.emit((_my_job + 1) % Tuning.JOBS.size()))
	add_child(_job_button)
	_job_desc = _label(FONT_SMALL)
	_job_desc.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_job_desc.offset_left = -170
	_job_desc.offset_right = 170
	_job_desc.offset_top = 36
	_job_desc.offset_bottom = 60
	_job_desc.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_job_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART

	_spell_bar = SpellBar.new()
	var w := SpellBar.bar_width()
	_spell_bar.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_spell_bar.offset_left = -w / 2.0
	_spell_bar.offset_right = w / 2.0
	_spell_bar.offset_top = -48
	_spell_bar.offset_bottom = -4
	_spell_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_spell_bar)

	# 화면 위 가운데 아래쪽 작은 "메뉴" 버튼 (모바일은 Esc가 없으니까)
	_menu_button = Button.new()
	_menu_button.text = "메뉴"
	_menu_button.focus_mode = Control.FOCUS_NONE
	_menu_button.add_theme_font_override("font", Look.FONT_SMALL)
	_menu_button.add_theme_font_size_override("font_size", 9)
	_menu_button.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	_menu_button.offset_left = 4
	_menu_button.offset_top = 14
	_menu_button.pressed.connect(toggle_menu)
	add_child(_menu_button)

	_shop = ShopPanel.new()
	_shop.visible = false
	_shop.card_requested.connect(func(index: int) -> void: card_requested.emit(index))
	_shop.reroll_requested.connect(func() -> void: reroll_requested.emit())
	add_child(_shop)
	_shop.set_anchors_preset(Control.PRESET_CENTER)
	var shop_size := _shop.custom_minimum_size
	_shop.offset_left = -shop_size.x / 2.0
	_shop.offset_right = shop_size.x / 2.0
	_shop.offset_top = -shop_size.y / 2.0 - 8.0
	_shop.offset_bottom = shop_size.y / 2.0 - 8.0

	_pause = PauseMenu.new()
	_pause.leave_requested.connect(func() -> void: leave_requested.emit())
	add_child(_pause)
	_pause.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_pause.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_pause.grow_vertical = Control.GROW_DIRECTION_BOTH


## 모바일: 스킬 칸 숨기고 체력바만 (스킬은 터치 버튼으로)
func set_tutorial(text: String) -> void:
	tutorial_mode = true
	_tutorial.text = text


## 초대 링크를 복사했다고 알리고, 복사가 안 되는 브라우저를 위해 화면에도 보여 준다
func show_invite(url: String) -> void:
	_invite_button.text = "복사했어요! 친구에게 보내세요"
	_invite_text = url.replace("https://", "")


func set_bot_level(name: String) -> void:
	if _bot_level_button:
		_bot_level_button.text = "봇: %s" % name


func set_stall(stalled: bool) -> void:
	_stall.visible = stalled


func toggle_menu() -> void:
	_pause.toggle()


func set_mobile(mobile: bool) -> void:
	_spell_bar.show_slots = not mobile
	_mobile = mobile
	_start_button.text = "경기 시작" if mobile else "경기 시작 (Enter)"


func _process(delta: float) -> void:
	# 가운데 안내: 잠깐 커졌다가 서서히 사라진다
	_announce_age += delta
	var pop := clampf(1.0 - _announce_age / 0.15, 0.0, 1.0)
	_announce.scale = Vector2.ONE * (1.0 + pop * 0.3)
	_announce.modulate.a = clampf(2.0 - _announce_age / 1.0, 0.0, 1.0)
	_banner_age += delta
	var bpop := clampf(1.0 - _banner_age / 0.2, 0.0, 1.0)
	_banner.scale = Vector2.ONE * (1.0 + bpop * 0.6)
	_banner.rotation = sin(_banner_age * 18.0) * 0.04 * bpop
	_banner.modulate.a = clampf(2.6 - _banner_age / 0.9, 0.0, 1.0)
	_flash.color.a = maxf(0.0, _flash.color.a - delta * 3.0)
	# 처치 알림: 몇 초 뒤 사라진다
	for line in _feed_lines:
		line["age"] += delta
	_feed_lines = _feed_lines.filter(func(l: Dictionary) -> bool: return l["age"] < FEED_SECONDS)
	_feed.text = "\n".join(_feed_lines.map(func(l: Dictionary) -> String: return l["text"]))


func render(frame: Dictionary, roster: Dictionary, me: int, is_host: bool, status: String) -> void:
	_status.text = status
	var phase: int = frame.get("ph", Tuning.Phase.WARMUP)
	_start_button.visible = is_host and phase == Tuning.Phase.WARMUP
	_bot_buttons.visible = _start_button.visible and not tutorial_mode
	if tutorial_mode:
		_start_button.visible = false
	_rematch_button.visible = is_host and phase == Tuning.Phase.MATCH_END and not tutorial_mode
	if phase != Tuning.Phase.MATCH_END and phase != Tuning.Phase.WARMUP:
		rematch_pending = false
		_rematch_button.text = "한 판 더!"
	_invite_button.visible = is_host and phase == Tuning.Phase.WARMUP and Net.mode() == "online"
	if phase == Tuning.Phase.WARMUP:
		_controls.text = "왼쪽 조이스틱: 이동\n오른쪽 버튼: 스킬 (끌어서 조준)" if _mobile \
			else "우클릭·WASD  이동\nQ E R F Space  스킬\nEsc  메뉴 · F11  전체화면"
	else:
		_controls.text = ""
	_start_button.disabled = roster.size() < Tuning.MIN_PLAYERS_TO_START
	_phase.text = _phase_text(frame, roster, is_host)
	_board.text = _board_text(roster, me)

	var mine: Dictionary = frame.get("p", {}).get(me, {})
	var my_info: Dictionary = roster.get(me, {})
	_my_job = int(my_info.get("jb", 0))
	var job: Dictionary = Tuning.job(_my_job)
	_job_button.visible = phase == Tuning.Phase.WARMUP and not tutorial_mode and not my_info.is_empty()
	_job_desc.visible = _job_button.visible
	_job_button.text = "직업: %s ▶" % job["name"]
	_job_button.add_theme_color_override("font_color", job["color"])
	_job_desc.text = job["desc"]
	_spell_bar.set_state(mine, my_info.get("sp", {}), my_info.get("br", {}))
	_shop.visible = phase == Tuning.Phase.SHOP and not my_info.is_empty()
	if _shop.visible:
		_shop.refresh(my_info)
	else:
		_shop.closed()
	_update_chant(frame, phase)

	# 카운트다운 숫자
	if phase == Tuning.Phase.COUNTDOWN:
		var n := ceili(float(frame.get("pt", 0.0)))
		if n != _last_countdown and n > 0:
			_last_countdown = n
			announce(str(n))
			Sfx.play("beep", -3.0)
	else:
		_last_countdown = -1

	var dead := not mine.is_empty() and (int(mine.get("fl", 0)) & PlayerState.FLAG_ALIVE) == 0
	_hint.text = "관전 중 · 다음 라운드를 기다려요" if dead and phase == Tuning.Phase.FIGHT else ""
	# 카운트다운 동안: 이번 맵 설명 / 전투 중: 내 강화 남은 시간
	var arena := int(frame.get("ak", 0))
	if phase == Tuning.Phase.COUNTDOWN and arena != Tuning.Arena.NORMAL:
		_hint.text = Tuning.ARENA_INTRO[arena]
	elif not dead and int(mine.get("bf", 0)) == Tuning.Buff.BOMB:
		_hint.text = "폭탄! 다른 사람에게 닿아서 넘기세요 %d초" % ceili(float(mine.get("bt", 0.0)))
	elif not dead and int(mine.get("bf", 0)) != Tuning.Buff.NONE:
		_hint.text = "%s! %d초" % [Tuning.BUFF_NAMES[int(mine["bf"])], ceili(float(mine.get("bt", 0.0)))]
	elif not dead and phase == Tuning.Phase.FIGHT and arena == Tuning.Arena.ICE and int((frame.get("wn", [0]) as Array)[0]) == 1:
		_hint.text = "바람이 불어와요! 버틸 준비"
	if phase == Tuning.Phase.MATCH_END and not is_host:
		_hint.text = "방장이 '한 판 더'를 누르면 바로 다음 경기가 시작돼요"
	elif _invite_button.visible and _invite_text != "":
		_hint.text = _invite_text


func on_event(ev: Dictionary, roster: Dictionary, me: int) -> void:
	match ev["type"]:
		"fight":
			announce("시작!")
		"round_end":
			var w: int = ev.get("winner", 0)
			announce("%s 승리" % _name(roster, w) if w != 0 else "무승부")
			var bonus: int = int((ev.get("cb", {}) as Dictionary).get(me, 0))
			if bonus > 0:
				_push_feed("따라잡기 보너스 +%dG" % bonus)
		"match_end":
			announce("★ %s 우승 ★" % _name(roster, ev.get("winner", 0)))
		"match_abort":
			announce("상대가 나가서 대기실로")
		"shrink":
			_push_feed("아레나가 줄어들어요!")
		"supply":
			_push_feed("신비 상자가 떨어져요! 뭐가 들었을까?")
		"pickup":
			var kind := int(ev["kind"])
			var lucky := "행운! " if ev.get("lucky", false) else ""
			if ev["id"] == me:
				announce("%s%s! %s" % [lucky, Tuning.BUFF_NAMES[kind], Look.BUFF_ANNOUNCE[kind]], Look.BUFF_COLORS[kind])
			else:
				_push_feed("%s 상자 → %s%s!" % [_name(roster, ev["id"]), lucky, Tuning.BUFF_NAMES[kind]])
		"bomb_pass":
			if ev["to"] == me:
				announce("폭탄이 넘어왔다! 빨리 넘겨요!", Look.BUFF_COLORS[Tuning.Buff.BOMB])
			elif ev["from"] == me:
				announce("폭탄 넘기기 성공!", Look.BUFF_COLORS[Tuning.Buff.HASTE])
		"bomb":
			_push_feed("펑! %s의 폭탄이 터졌어요" % _name(roster, ev["id"]))
		"wind":
			_push_feed("돌풍이 불어요!")
		"rl_turn":
			announce("멈춰!", Color("#ff4d4d"))
		"rl_shot":
			if ev["id"] == me and not ev.get("blocked", false):
				announce("탕! 움직이면 안 돼요", Color("#ff4d4d"))
				_flash_screen(Color(1, 0.2, 0.2, 0.35))
		"phoenix":
			show_banner("%s 불사조 부활!" % _name(roster, ev["id"]), Color("#ffb347"))
		"job":
			if ev["id"] != me:
				_push_feed("%s → %s" % [_name(roster, ev["id"]), Tuning.job(int(ev["job"]))["name"]])
		"duel":
			show_banner("결투! %s vs %s" % [_name(roster, ev["a"]), _name(roster, ev["b"])], Color("#ff6a3d"))
		"buy":
			if ev["id"] == me and ev.has("aug"):
				var tier := int(ev.get("tier", 0))
				announce(Tuning.AUGMENTS[int(ev["aug"])]["name"] + "!", Look.TIER_COLORS[tier])
				if tier == 2:
					_flash_screen(Color(1, 0.85, 1, 0.3))
		"meteor":
			if not _meteor_warned:
				_meteor_warned = true
				_push_feed("운석비가 쏟아져요! 붉은 원을 피하세요")
		"round_start":
			_meteor_warned = false
			var ak := int(ev.get("arena", 0))
			if ak != Tuning.Arena.NORMAL:
				_push_feed("이번 판: %s" % Tuning.ARENA_NAMES[ak])
		"death":
			var victim := _name(roster, ev["id"])
			var by: int = ev.get("by", 0)
			var lava: bool = ev.get("lava", true)
			var how := "용암으로 밀었어요" if lava else "쓰러뜨렸어요"
			if by != 0 and by != ev["id"]:
				_push_feed("%s가 %s를 %s" % [_name(roster, by), victim, how])
			else:
				_push_feed("%s 탈락" % victim)
			var multi := int(ev.get("multi", 0))
			if multi >= 2 and by != 0:   # 연속 처치: 모두에게 큰 띠
				show_banner("%s %s" % [_name(roster, by), MULTI_NAMES[mini(multi, MULTI_NAMES.size() - 1)]], MULTI_COLORS[mini(multi, MULTI_COLORS.size() - 1)])
			elif ev.get("first", false) and by != 0:
				show_banner("첫 처치! %s" % _name(roster, by), Color("#ffd84d"))
			if ev["id"] == me:
				announce("탈락! %s가 밀었어요" % _name(roster, by) if by != 0 and by != me else "탈락!", Color("#ff6a6a"))
			elif by == me:
				announce("처치! +%dG" % Tuning.GOLD_KILL, Color("#ffd84d"))
				_flash_screen(Color(1, 0.95, 0.7, 0.28))


const MULTI_NAMES := ["", "", "더블 킬!", "트리플 킬!", "쿼드라 킬!", "펜타 킬!!"]
const MULTI_COLORS := [Color.WHITE, Color.WHITE, Color("#ffd84d"), Color("#ff9a3c"), Color("#ff4d6a"), Color("#e07dff")]
const CHANT := "무궁화 꽃이 피었습니다"


func announce(text: String, color: Color = Color.WHITE) -> void:
	_announce.text = text
	_announce.add_theme_color_override("font_color", color)
	_announce_age = 0.0


## 화면 위쪽 큰 띠 (연속 처치·결투·부활). 모두에게 보인다
func show_banner(text: String, color: Color) -> void:
	_banner.text = text
	_banner.add_theme_color_override("font_color", color)
	_banner_age = 0.0
	Sfx.play("fanfare", -2.0)


func _flash_screen(color: Color) -> void:
	_flash.color = color


## 무궁화 맵: 술래가 등 돌린 동안 "무궁화 꽃이 피었습니다"가 한 글자씩, 돌아보면 빨간 "멈춰!"
func _update_chant(frame: Dictionary, phase: int) -> void:
	var rl: Array = frame.get("rl", [])
	if phase != Tuning.Phase.FIGHT or int(frame.get("ak", 0)) != Tuning.Arena.REDLIGHT or rl.size() < 3:
		_chant.text = ""
		return
	match int(rl[0]):
		0:
			var k := 1.0 - float(rl[1]) / maxf(float(rl[2]), 0.01)
			_chant.text = CHANT.substr(0, ceili(k * CHANT.length()))
			_chant.add_theme_color_override("font_color", Color("#7dffb0"))
		1:
			_chant.text = CHANT
			_chant.add_theme_color_override("font_color", Color("#ffd84d"))
		_:
			_chant.text = "지켜보는 중... 움직이지 마!"
			_chant.add_theme_color_override("font_color", Color("#ff4d4d"))


func _push_feed(text: String) -> void:
	_feed_lines.append({"text": text, "age": 0.0})
	if _feed_lines.size() > 5:
		_feed_lines.pop_front()


func _phase_text(frame: Dictionary, roster: Dictionary, is_host: bool) -> String:
	var round_no: int = frame.get("rd", 0)
	var left := ceili(float(frame.get("pt", 0.0)))
	match int(frame.get("ph", 0)):
		Tuning.Phase.WARMUP:
			if tutorial_mode:
				return "따라 하기"
			if roster.size() < Tuning.MIN_PLAYERS_TO_START:
				if Net.mode() == "online" and is_host:
					return "방 코드 %s · 친구에게 알려주거나 봇을 추가하세요%s" % [Online.room_code, _host_tip]
				return "대기실 · 봇을 추가해서 연습하세요 (스킬 연습 가능)"
			return "대기실 · Enter로 경기 시작" if is_host else "대기실 · 방장이 시작하길 기다리는 중"
		Tuning.Phase.COUNTDOWN:
			return "라운드 %d · %s" % [round_no, Tuning.ARENA_NAMES[int(frame.get("ak", 0))]]
		Tuning.Phase.FIGHT:
			return "라운드 %d · %s · 아레나 축소까지 %d초" % [round_no, Tuning.ARENA_NAMES[int(frame.get("ak", 0))], ceili(float(frame.get("st", 0.0)))]
		Tuning.Phase.ROUND_END:
			return "라운드 %d 종료" % round_no
		Tuning.Phase.SHOP:
			return "상점 · 다음 라운드까지 %d초" % left
		Tuning.Phase.MATCH_END:
			return "경기 종료"
	return ""


func _board_text(roster: Dictionary, me: int) -> String:
	var lines := PackedStringArray()
	for id: int in roster:
		var info: Dictionary = roster[id]
		var mark := "▶ " if id == me else ""
		lines.append("%s%s [%s·%s]  %d승 %dG" % [mark, info.get("name", "?"), platform_label(info.get("pf", 0)),
			Tuning.job(int(info.get("jb", 0)))["name"], info.get("sc", 0), info.get("g", 0)])
	return "\n".join(lines)


static func platform_label(platform: int) -> String:
	match platform:
		Tuning.Platform.MOBILE:
			return "모바일"
		Tuning.Platform.BOT:
			return "봇"
	return "PC"


static func _name(roster: Dictionary, id: int) -> String:
	return str(roster.get(id, {}).get("name", "?"))


func _label(font_size: int) -> Label:
	var l := Label.new()
	l.add_theme_font_override("font", Look.font_for(font_size))
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	l.add_theme_constant_override("outline_size", 3)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(l)
	return l


func _top_label(font_size: int, align: HorizontalAlignment, top: float) -> Label:
	var l := _label(font_size)
	l.horizontal_alignment = align
	l.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	l.offset_left = 4
	l.offset_right = -4
	l.offset_top = top
	return l
