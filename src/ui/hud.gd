class_name Hud
extends Control
## 게임 화면 위 UI. 상태(frame, roster)를 받아 보여주기만 한다.
## UI 노드를 코드로 만든다 — 구조가 한 파일에 다 보이고, 씬 파일과 어긋날 일이 없다.
##
## 정리 원칙 (M14): 늘 보이는 건 최소로, 같은 종류는 한 곳에, 패널은 모두 같은 모양(Look.panel_style).
##   ┌ [메뉴] 상태          [ 라운드 알약 ]           점수판 ┐
##   │ 소식 (몇 초 뒤 사라짐)                                 │
##   │ [대기실 패널]        [ 가운데 큰 안내 ]                │
##   │  직업·봇·시작                                          │
##   │ 조작법(PC 대기실)   [ 상태 한 줄 ]                     │
##   └                   [체력바 + 스킬 칸]                  ┘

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
const FEED_LINES := 4
const MULTI_NAMES := ["", "", "더블 킬!", "트리플 킬!", "쿼드라 킬!", "펜타 킬!!"]
const MULTI_COLORS := [Color.WHITE, Color.WHITE, Color("#ffd84d"), Color("#ff9a3c"), Color("#ff4d6a"), Color("#e07dff")]
const CHANT := "무궁화 꽃이 피었습니다"


## 위쪽 가운데 "알약": 지금 단계 한 줄 + (있으면) 남은 시간 막대
class Pill extends Control:
	var title := ""
	var sub := ""
	var progress := -1.0      ## 0~1, 음수면 막대 없음
	var color := Color.WHITE

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func set_content(p_title: String, p_sub: String = "", p_progress: float = -1.0, p_color: Color = Color.WHITE) -> void:
		if p_title == title and p_sub == sub and is_equal_approx(p_progress, progress) and p_color == color:
			return
		title = p_title
		sub = p_sub
		progress = p_progress
		color = p_color
		queue_redraw()

	func _draw() -> void:
		if title == "":
			return
		var f := Look.font_for(11)
		var fs := Look.FONT_SMALL
		var w := maxf(f.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x, fs.get_string_size(sub, HORIZONTAL_ALIGNMENT_LEFT, -1, 9).x) + 20.0
		var h := 17.0 + (11.0 if sub != "" else 0.0) + (3.0 if progress >= 0.0 else 0.0)
		var r := Rect2(Vector2(roundf(size.x / 2.0 - w / 2.0), 0), Vector2(roundf(w), h))
		draw_style_box(Look.panel_style(0.78, 0), r)
		_text(f, 11, title, Vector2(size.x / 2.0, 13), color)
		if sub != "":
			_text(fs, 9, sub, Vector2(size.x / 2.0, 25), Look.TEXT_DIM)
		if progress >= 0.0:
			var bar := Rect2(r.position + Vector2(4, h - 4), Vector2(r.size.x - 8, 2))
			draw_rect(bar, Color(1, 1, 1, 0.15))
			draw_rect(Rect2(bar.position, Vector2(roundf(bar.size.x * clampf(progress, 0.0, 1.0)), 2)), color)

	func _text(font: Font, font_size: int, text: String, center: Vector2, c: Color) -> void:
		var w := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
		draw_string(font, Vector2(roundf(center.x - w / 2.0), center.y), text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, c)


## 오른쪽 위 점수판: [색] 이름 ●●○ (이긴 라운드). 내 줄은 노랑, 탈락한 사람은 흐리게.
## 대기실에서는 승 대신 직업을 작게 보여 준다
class Board extends Control:
	var rows: Array = []      ## [{name, color, wins, me, alive, job, pf}]
	var warmup := false

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func set_rows(p_rows: Array, p_warmup: bool) -> void:
		if str(p_rows) == str(rows) and p_warmup == warmup:
			return
		rows = p_rows
		warmup = p_warmup
		queue_redraw()

	func _draw() -> void:
		if rows.is_empty():
			return
		var font := Look.FONT_SMALL
		var row_h := 11.0
		var w := 0.0
		for row: Dictionary in rows:
			var right := (font.get_string_size(row["job"], HORIZONTAL_ALIGNMENT_LEFT, -1, 9).x + 6.0) if warmup else Tuning.WIN_ROUNDS * 6.0 + 4.0
			w = maxf(w, 24.0 + font.get_string_size(row["name"], HORIZONTAL_ALIGNMENT_LEFT, -1, 9).x + right)
		w = roundf(w + 8.0)
		var h := rows.size() * row_h + 6.0
		var r := Rect2(Vector2(size.x - w, 0), Vector2(w, h))
		draw_style_box(Look.panel_style(0.7, 0), r)
		for i in rows.size():
			var row: Dictionary = rows[i]
			var y := 3.0 + i * row_h
			var x := r.position.x + 4.0
			var a := 1.0 if row["alive"] else 0.4
			draw_rect(Rect2(x, y + 2, 6, 6), Color(row["color"], a))
			Look.draw_platform_icon(self, row["pf"], Vector2(x + 13, y + 5), Color(1, 1, 1, 0.55 * a))
			var name_c := Color(Look.ACCENT, a) if row["me"] else Color(1, 1, 1, 0.9 * a)
			draw_string(font, Vector2(x + 21, y + 9), row["name"], HORIZONTAL_ALIGNMENT_LEFT, -1, 9, name_c)
			if warmup:
				var jw := font.get_string_size(row["job"], HORIZONTAL_ALIGNMENT_LEFT, -1, 9).x
				draw_string(font, Vector2(r.end.x - 4 - jw, y + 9), row["job"], HORIZONTAL_ALIGNMENT_LEFT, -1, 9, Color(row["job_color"], 0.85))
			else:
				for k in Tuning.WIN_ROUNDS:
					var c := Vector2(r.end.x - 6 - (Tuning.WIN_ROUNDS - 1 - k) * 6, y + 5)
					if k < int(row["wins"]):
						draw_rect(Rect2(c - Vector2(2, 2), Vector2(4, 4)), Color(Look.ACCENT, a))
					else:
						draw_rect(Rect2(c - Vector2(2, 2), Vector2(4, 4)), Color(1, 1, 1, 0.25 * a), false, 1.0)


var _status: Label
var _pill: Pill
var _board: Board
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
var _lobby: PanelContainer            ## 대기실 패널 (왼쪽): 직업 · 봇 · 경기 시작
var _lobby_title: Label
var _lobby_sub: Label
var _room_code: Label
var _invite_button: Button
var _job_name: Label
var _job_desc: Label
var _job_row: HBoxContainer
var _bot_buttons: HBoxContainer
var _bot_level_button: Button
var _start_button: Button
var _wait_label: Label
var _result: PanelContainer           ## 경기 결과 (순위)
var _result_title: Label
var _result_lines: Label
var _rematch_button: Button
var _tutorial: Label                  ## 따라 하기 안내 (위쪽 가운데, 노란색). 비어 있으면 안 보임
var tutorial_mode := false            ## 따라 하기 중: 봇·시작 버튼 숨김
var rematch_pending := false          ## 방장이 "한 판 더"를 눌렀다 (결과 화면이 끝나면 바로 시작)
var _meteor_warned := false
var _invite_text := ""                ## 화면에 보여 줄 초대 링크 (복사가 안 되는 브라우저도 있어서)
var _spell_bar: SpellBar
var _shop: ShopPanel
var _pause: PauseMenu
var _menu_button: Button
var _my_job := 0

var _feed_lines: Array[Dictionary] = []   ## {text, age}
var _announce_age := 99.0
var _announce_big := false            ## 카운트다운 숫자는 두 배로
var _last_countdown := -1


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE

	# ── 왼쪽 위: 메뉴 버튼 + 상태(방 코드·핑) ──
	_menu_button = _small_button("메뉴", toggle_menu)
	_menu_button.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	_menu_button.offset_left = 4
	_menu_button.offset_top = 4
	add_child(_menu_button)
	_status = _label(FONT_SMALL)
	_status.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	_status.offset_left = 38
	_status.offset_top = 6
	_status.offset_right = 230
	_status.modulate = Color(1, 1, 1, 0.6)
	# 소식 (처치·상자·바람 …) 몇 초 뒤 사라짐
	_feed = _label(FONT_SMALL)
	_feed.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	_feed.offset_left = 5
	_feed.offset_top = 24
	_feed.offset_right = 260

	# ── 위쪽 가운데 알약 / 오른쪽 위 점수판 ──
	_pill = Pill.new()
	_pill.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_pill.offset_left = -160
	_pill.offset_right = 160
	_pill.offset_top = 4
	_pill.offset_bottom = 40
	add_child(_pill)
	_board = Board.new()
	_board.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	_board.offset_left = -200
	_board.offset_right = -4
	_board.offset_top = 4
	_board.offset_bottom = 80
	add_child(_board)

	_tutorial = _top_label(FONT_NORMAL, HORIZONTAL_ALIGNMENT_CENTER, 26)
	_tutorial.add_theme_color_override("font_color", Look.ACCENT)
	_tutorial.add_theme_constant_override("outline_size", 4)

	# ── 가운데: 큰 안내 / 큰 띠 / 화면 번쩍 ──
	_announce = _center_label(-60, -20)
	_banner = _center_label(-104, -74)
	_flash = ColorRect.new()
	_flash.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_flash.color = Color(1, 1, 1, 0)
	add_child(_flash)

	# 아래 가운데: 상태 한 줄 (내 강화 남은 시간, 맵 설명, 관전 중 …)
	_hint = _label(FONT_NORMAL)
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_hint.offset_left = -220
	_hint.offset_right = 220
	_hint.offset_top = -66
	_hint.offset_bottom = -52

	# 무궁화: 술래가 외치는 글자 (아래 가운데, 아레나 위쪽의 캐릭터를 가리지 않게)
	_chant = _label(FONT_BIG)
	_chant.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_chant.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_chant.offset_left = -260
	_chant.offset_right = 260
	_chant.offset_top = -96
	_chant.offset_bottom = -68
	_chant.add_theme_constant_override("outline_size", 6)

	# 왼쪽 아래: 조작법 (PC 대기실에서만, 흐리게)
	_controls = _label(FONT_SMALL)
	_controls.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	_controls.offset_left = 6
	_controls.offset_top = -30
	_controls.offset_right = 220
	_controls.offset_bottom = -4
	_controls.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	_controls.modulate = Color(1, 1, 1, 0.55)

	# 방장 응답이 끊겼을 때 화면 가운데 안내
	_stall = _label(FONT_NORMAL)
	_stall.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_stall.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_stall.offset_left = -250
	_stall.offset_right = 250
	_stall.offset_top = 10
	_stall.offset_bottom = 50
	_stall.add_theme_color_override("font_color", Look.ACCENT)
	_stall.text = "방장의 응답을 기다리는 중...\n(방장이 다른 탭·앱으로 가거나 화면을 끄면 멈춰요)"
	_stall.visible = false
	# 웹·모바일 방장: 브라우저 탭/앱이 뒤로 가면 판정이 멈춘다는 안내
	if OS.has_feature("web") or OS.has_feature("mobile"):
		_host_tip = "방장은 이 화면을 켜 두고 플레이해 주세요"

	_build_lobby()
	_build_result()

	_spell_bar = SpellBar.new()
	var w := SpellBar.bar_width()
	_spell_bar.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_spell_bar.offset_left = -w / 2.0
	_spell_bar.offset_right = w / 2.0
	_spell_bar.offset_top = -48
	_spell_bar.offset_bottom = -4
	_spell_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_spell_bar)

	_shop = ShopPanel.new()
	_shop.visible = false
	_shop.card_requested.connect(func(index: int) -> void: card_requested.emit(index))
	_shop.reroll_requested.connect(func() -> void: reroll_requested.emit())
	add_child(_shop)
	_shop.set_anchors_preset(Control.PRESET_CENTER)
	var shop_size := _shop.custom_minimum_size
	_shop.offset_left = -shop_size.x / 2.0
	_shop.offset_right = shop_size.x / 2.0
	_shop.offset_top = -shop_size.y / 2.0 + 4.0
	_shop.offset_bottom = shop_size.y / 2.0 + 4.0

	_pause = PauseMenu.new()
	_pause.leave_requested.connect(func() -> void: leave_requested.emit())
	add_child(_pause)
	_pause.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_pause.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_pause.grow_vertical = Control.GROW_DIRECTION_BOTH


## 대기실 패널 (왼쪽 가운데 위): 제목·인원 / (온라인 방장) 방 코드·초대 / 직업 ◀ ▶ / 봇 / 경기 시작
func _build_lobby() -> void:
	_lobby = PanelContainer.new()
	_lobby.add_theme_stylebox_override("panel", Look.panel_style(0.85, 6))
	_lobby.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	_lobby.offset_left = 6
	_lobby.offset_top = 40
	_lobby.custom_minimum_size = Vector2(150, 0)
	add_child(_lobby)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	_lobby.add_child(box)

	_lobby_title = _plain_label("대기실", FONT_NORMAL, Look.ACCENT)
	box.add_child(_lobby_title)
	_lobby_sub = _plain_label("", FONT_SMALL, Look.TEXT_DIM)
	_lobby_sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_lobby_sub)

	_room_code = _plain_label("", FONT_NORMAL, Color.WHITE)
	box.add_child(_room_code)
	_invite_button = _small_button("초대 링크 복사", func() -> void: invite_requested.emit())
	box.add_child(_invite_button)

	box.add_child(_separator())
	# 직업: ◀ 이름 ▶ + 설명
	box.add_child(_plain_label("직업", FONT_SMALL, Look.TEXT_DIM))
	_job_row = HBoxContainer.new()
	_job_row.add_theme_constant_override("separation", 2)
	box.add_child(_job_row)
	_job_row.add_child(_small_button("◀", func() -> void: job_requested.emit((_my_job + Tuning.JOBS.size() - 1) % Tuning.JOBS.size())))
	_job_name = _plain_label("", FONT_NORMAL, Color.WHITE)
	_job_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_job_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_job_row.add_child(_job_name)
	_job_row.add_child(_small_button("▶", func() -> void: job_requested.emit((_my_job + 1) % Tuning.JOBS.size())))
	_job_desc = _plain_label("", FONT_SMALL, Color(1, 1, 1, 0.8))
	_job_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_job_desc.custom_minimum_size.x = 138
	box.add_child(_job_desc)

	box.add_child(_separator())
	# 연습용 봇 (방장)
	_bot_buttons = HBoxContainer.new()
	_bot_buttons.add_theme_constant_override("separation", 2)
	box.add_child(_bot_buttons)
	_bot_buttons.add_child(_plain_label("연습 봇", FONT_SMALL, Look.TEXT_DIM))
	for spec: Array in [["-", remove_bot_requested], ["+", add_bot_requested], ["보통", bot_level_requested]]:
		var sig: Signal = spec[1]
		var b := _small_button(spec[0], func() -> void: sig.emit())
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_bot_buttons.add_child(b)
		if sig == bot_level_requested:
			_bot_level_button = b
	_start_button = Button.new()
	_start_button.text = "경기 시작"
	_start_button.focus_mode = Control.FOCUS_NONE
	_start_button.custom_minimum_size.y = 22
	_start_button.add_theme_font_size_override("font_size", FONT_NORMAL)
	Look.style_primary(_start_button)
	_start_button.pressed.connect(func() -> void: start_requested.emit())
	box.add_child(_start_button)
	_wait_label = _plain_label("방장이 시작하길 기다리는 중", FONT_SMALL, Look.TEXT_DIM)
	_wait_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_wait_label)


## 경기 결과 패널 (가운데): 우승자 + 순위 + (방장) 한 판 더
func _build_result() -> void:
	_result = PanelContainer.new()
	_result.add_theme_stylebox_override("panel", Look.panel_style(0.88, 10))
	_result.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_result.offset_left = -110
	_result.offset_right = 110
	_result.offset_top = -40
	_result.offset_bottom = 70
	_result.visible = false
	add_child(_result)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	_result.add_child(box)
	_result_title = _plain_label("", FONT_NORMAL, Look.ACCENT)
	_result_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_result_title)
	_result_lines = _plain_label("", FONT_SMALL, Color.WHITE)
	_result_lines.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_result_lines)
	_rematch_button = Button.new()
	_rematch_button.text = "한 판 더!"
	_rematch_button.focus_mode = Control.FOCUS_NONE
	_rematch_button.custom_minimum_size.y = 22
	_rematch_button.add_theme_font_size_override("font_size", FONT_NORMAL)
	Look.style_primary(_rematch_button)
	_rematch_button.pressed.connect(func() -> void:
		rematch_pending = true
		_rematch_button.text = "곧 시작해요!"
		rematch_requested.emit())
	box.add_child(_rematch_button)


## 터치 조작이 무시해야 할 화면 조각 (패널·버튼 위를 누른 손가락은 조이스틱이 아니다)
func touch_blockers() -> Array[Control]:
	return [_lobby, _result, _shop, _pause, _menu_button]


func set_tutorial(text: String) -> void:
	tutorial_mode = true
	_tutorial.text = text


## 초대 링크를 복사했다고 알리고, 복사가 안 되는 브라우저를 위해 화면에도 보여 준다
func show_invite(url: String) -> void:
	_invite_button.text = "복사했어요!"
	_invite_text = url.replace("https://", "")


func set_bot_level(level_name: String) -> void:
	if _bot_level_button:
		_bot_level_button.text = level_name


func set_stall(stalled: bool) -> void:
	_stall.visible = stalled


func toggle_menu() -> void:
	_pause.toggle()


## 모바일: 스킬 칸 숨기고 체력바만 (스킬은 터치 버튼으로), 조작법 글자 없음 (조이스틱이 보이니까)
func set_mobile(mobile: bool) -> void:
	_spell_bar.show_slots = not mobile
	_mobile = mobile
	if mobile:   # 손가락으로 누르기 쉽게 대기실 패널 버튼을 키운다
		for b: Button in [_start_button] + _job_row.get_children().filter(func(n: Node) -> bool: return n is Button) \
				+ _bot_buttons.get_children().filter(func(n: Node) -> bool: return n is Button):
			b.custom_minimum_size = Vector2(maxf(b.custom_minimum_size.x, 24), maxf(b.custom_minimum_size.y, 20))
		_lobby.offset_top = 26
	if mobile:   # 모바일은 카메라가 내 캐릭터를 따라가서 화면 가운데 = 나 → 큰 안내는 머리 위로 비켜 둔다
		for spec: Array in [[_announce, -112.0, -72.0], [_banner, -142.0, -114.0]]:
			var l: Label = spec[0]
			l.offset_top = spec[1]
			l.offset_bottom = spec[2]
			l.pivot_offset = Vector2(300, (float(spec[2]) - float(spec[1])) / 2.0)


func _process(delta: float) -> void:
	# 가운데 안내: 잠깐 커졌다가 서서히 사라진다
	_announce_age += delta
	var pop := clampf(1.0 - _announce_age / 0.15, 0.0, 1.0)
	_announce.scale = Vector2.ONE * (1.0 + pop * 0.3) * (2.0 if _announce_big else 1.0)
	_announce.modulate.a = clampf(2.0 - _announce_age / 1.0, 0.0, 1.0)
	_banner_age += delta
	var bpop := clampf(1.0 - _banner_age / 0.2, 0.0, 1.0)
	_banner.scale = Vector2.ONE * (1.0 + bpop * 0.6)
	_banner.rotation = sin(_banner_age * 18.0) * 0.04 * bpop
	_banner.modulate.a = clampf(2.6 - _banner_age / 0.9, 0.0, 1.0)
	_flash.color.a = maxf(0.0, _flash.color.a - delta * 3.0)
	# 소식: 몇 초 뒤 사라진다 (마지막 0.5초는 흐려짐)
	for line in _feed_lines:
		line["age"] += delta
	_feed_lines = _feed_lines.filter(func(l: Dictionary) -> bool: return l["age"] < FEED_SECONDS)
	_feed.text = "\n".join(_feed_lines.map(func(l: Dictionary) -> String: return l["text"]))
	var oldest: float = _feed_lines[0]["age"] if not _feed_lines.is_empty() else 0.0
	_feed.modulate.a = clampf((FEED_SECONDS - oldest) / 0.5, 0.4, 1.0)


func render(frame: Dictionary, roster: Dictionary, me: int, is_host: bool, status: String) -> void:
	_status.text = status
	var phase: int = frame.get("ph", Tuning.Phase.WARMUP)
	var warmup := phase == Tuning.Phase.WARMUP
	var mine: Dictionary = frame.get("p", {}).get(me, {})
	var my_info: Dictionary = roster.get(me, {})
	_my_job = int(my_info.get("jb", 0))

	_update_pill(frame, roster, is_host)
	_update_board(frame, roster, me, warmup)
	_update_lobby(roster, is_host, warmup and not tutorial_mode and not my_info.is_empty())
	_update_result(frame, roster, is_host)
	_controls.visible = warmup and not _mobile and not tutorial_mode
	_controls.text = "우클릭·WASD 이동 · Q E R F Space 스킬\nEsc 메뉴 · F11 전체 화면"
	_feed.visible = phase != Tuning.Phase.SHOP and not _lobby.visible   # 상점에서는 카드에 집중, 대기실은 패널 자리

	_spell_bar.set_state(mine, my_info.get("sp", {}), my_info.get("br", {}))
	_spell_bar.visible = phase != Tuning.Phase.SHOP and phase != Tuning.Phase.MATCH_END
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
			announce(str(n), Color.WHITE, true)
			Sfx.play("beep", -3.0)
	else:
		_last_countdown = -1
	_hint.text = _hint_text(frame, mine, phase)


## 아래 가운데 상태 한 줄: 우선순위 순서로 하나만
func _hint_text(frame: Dictionary, mine: Dictionary, phase: int) -> String:
	var dead := not mine.is_empty() and (int(mine.get("fl", 0)) & PlayerState.FLAG_ALIVE) == 0
	var arena := int(frame.get("ak", 0))
	if phase == Tuning.Phase.COUNTDOWN and arena != Tuning.Arena.NORMAL:
		return Tuning.ARENA_INTRO[arena]
	if phase != Tuning.Phase.FIGHT:
		return ""
	if dead:
		return "관전 중 · 다음 라운드를 기다려요"
	var buff := int(mine.get("bf", 0))
	if buff == Tuning.Buff.BOMB:
		return "폭탄! 다른 사람에게 닿아서 넘기세요 %d초" % ceili(float(mine.get("bt", 0.0)))
	if buff != Tuning.Buff.NONE:
		return "%s %d초" % [Tuning.BUFF_NAMES[buff], ceili(float(mine.get("bt", 0.0)))]
	if arena == Tuning.Arena.ICE and int((frame.get("wn", [0]) as Array)[0]) == 1:
		return "바람이 불어와요! 버틸 준비"
	return ""


## 위쪽 가운데 알약: 대기실 / 라운드·맵 + 축소 막대 / 상점 남은 시간 / 결과
func _update_pill(frame: Dictionary, roster: Dictionary, is_host: bool) -> void:
	var round_no: int = frame.get("rd", 0)
	var arena_name: String = Tuning.ARENA_NAMES[int(frame.get("ak", 0))]
	var left := float(frame.get("pt", 0.0))
	match int(frame.get("ph", 0)):
		Tuning.Phase.WARMUP:
			_pill.set_content("따라 하기" if tutorial_mode else "대기실 · %d명" % roster.size())
		Tuning.Phase.COUNTDOWN:
			_pill.set_content("라운드 %d" % round_no, arena_name)
		Tuning.Phase.FIGHT:
			var st := float(frame.get("st", 0.0))
			var shrinking := float(frame.get("ar", Tuning.ARENA_RADIUS)) > Tuning.ARENA_MIN_RADIUS + 1.0
			var warn := bool(frame.get("aw", false))
			_pill.set_content("라운드 %d · %s" % [round_no, arena_name],
				("곧 줄어들어요!" if warn else "축소까지 %d초" % ceili(st)) if shrinking else "",
				(st / Tuning.SHRINK_INTERVAL) if shrinking else -1.0, Color("#ff6a4d") if warn else Color.WHITE)
		Tuning.Phase.ROUND_END:
			_pill.set_content("라운드 %d 끝" % round_no)
		Tuning.Phase.SHOP:
			_pill.set_content("상점 · %d초" % ceili(left), "", left / Tuning.SHOP_TIME, Look.ACCENT)
		Tuning.Phase.MATCH_END:
			_pill.set_content("경기 끝")


func _update_board(frame: Dictionary, roster: Dictionary, me: int, warmup: bool) -> void:
	var players: Dictionary = frame.get("p", {})
	var rows := []
	for id: int in roster:
		var info: Dictionary = roster[id]
		var p: Dictionary = players.get(id, {})
		var job: Dictionary = Tuning.job(int(info.get("jb", 0)))
		rows.append({"name": str(info.get("name", "?")), "color": Look.player_color(roster, id), "wins": int(info.get("sc", 0)),
			"me": id == me, "alive": warmup or p.is_empty() or (int(p.get("fl", 0)) & PlayerState.FLAG_ALIVE) != 0,
			"job": job["name"], "job_color": job["color"], "pf": int(info.get("pf", 0))})
	if not warmup:   # 경기 중엔 이긴 라운드 많은 순
		rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["wins"] > b["wins"])
	_board.set_rows(rows, warmup)


func _update_lobby(roster: Dictionary, is_host: bool, show: bool) -> void:
	_lobby.visible = show
	if not show:
		return
	var online := Net.mode() == "online"
	var enough := roster.size() >= Tuning.MIN_PLAYERS_TO_START
	_lobby_title.text = "대기실"
	if not enough:
		_lobby_sub.text = "친구를 초대하거나 봇을 추가하세요" if online and is_host else "봇을 추가하면 바로 경기를 할 수 있어요"
	elif is_host:
		_lobby_sub.text = "준비되면 경기 시작" + ("" if _mobile else " (Enter)")
	else:
		_lobby_sub.text = "스킬을 마음껏 연습해 보세요"
	if is_host and _host_tip != "" and online:
		_lobby_sub.text += "\n" + _host_tip
	if _invite_text != "" and online and is_host:   # 복사가 안 되는 브라우저도 있어서 주소를 보여 준다
		_lobby_sub.text += "\n" + _invite_text
	_room_code.visible = online and is_host
	_room_code.text = "방 코드  %s" % Online.room_code
	_invite_button.visible = online and is_host
	var job: Dictionary = Tuning.job(_my_job)
	_job_name.text = job["name"]
	_job_name.add_theme_color_override("font_color", job["color"])
	_job_desc.text = job["desc"]
	_bot_buttons.visible = is_host
	_start_button.visible = is_host
	_start_button.disabled = not enough
	_wait_label.visible = not is_host


func _update_result(frame: Dictionary, roster: Dictionary, is_host: bool) -> void:
	var phase: int = frame.get("ph", 0)
	if phase != Tuning.Phase.MATCH_END and phase != Tuning.Phase.WARMUP:
		rematch_pending = false
		_rematch_button.text = "한 판 더!"
	_result.visible = phase == Tuning.Phase.MATCH_END and not tutorial_mode
	if not _result.visible:
		return
	var winner := int(frame.get("mw", 0))
	_result_title.text = "★ %s 우승 ★" % _name(roster, winner)
	var ids := roster.keys()
	ids.sort_custom(func(a: int, b: int) -> bool: return int(roster[a].get("sc", 0)) > int(roster[b].get("sc", 0)))
	var lines := PackedStringArray()
	for i in ids.size():
		lines.append("%d위  %s  %d승" % [i + 1, _name(roster, ids[i]), int(roster[ids[i]].get("sc", 0))])
	_result_lines.text = "\n".join(lines)
	_rematch_button.visible = is_host
	if not is_host:
		_result_lines.text += "\n\n방장이 '한 판 더'를 누르면 바로 시작해요"


func on_event(ev: Dictionary, roster: Dictionary, me: int) -> void:
	match ev["type"]:
		"fight":
			announce("시작!")
		"round_end":
			var w: int = ev.get("winner", 0)
			announce("%s 승리" % _name(roster, w) if w != 0 else "무승부", Look.ACCENT if w == me else Color.WHITE)
			var bonus: int = int((ev.get("cb", {}) as Dictionary).get(me, 0))
			if bonus > 0:
				_push_feed("따라잡기 보너스 +%dG" % bonus)
		"match_abort":
			announce("상대가 나가서 대기실로")
		"shrink":
			_push_feed("아레나가 줄어들어요!")
		"supply":
			_push_feed("신비 상자가 떨어져요!")
		"pickup":
			var kind := int(ev["kind"])
			var lucky := "행운! " if ev.get("lucky", false) else ""
			if ev["id"] == me:
				announce("%s%s! %s" % [lucky, Tuning.BUFF_NAMES[kind], Look.BUFF_ANNOUNCE[kind]], Look.BUFF_COLORS[kind])
			else:
				_push_feed("%s → %s%s" % [_name(roster, ev["id"]), lucky, Tuning.BUFF_NAMES[kind]])
		"bomb_pass":
			if ev["to"] == me:
				announce("폭탄이 넘어왔다! 빨리 넘겨요!", Look.BUFF_COLORS[Tuning.Buff.BOMB])
			elif ev["from"] == me:
				announce("폭탄 넘기기 성공!", Look.BUFF_COLORS[Tuning.Buff.HASTE])
		"bomb":
			_push_feed("펑! %s의 폭탄" % _name(roster, ev["id"]))
		"wind":
			_push_feed("돌풍!")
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
				_push_feed("운석비! 붉은 원을 피하세요")
		"round_start":
			_meteor_warned = false
		"death":
			var victim := _name(roster, ev["id"])
			var by: int = ev.get("by", 0)
			if by != 0 and by != ev["id"]:
				_push_feed("%s ▶ %s" % [_name(roster, by), victim])
			else:
				_push_feed("%s 탈락" % victim)
			var multi := int(ev.get("multi", 0))
			if multi >= 2 and by != 0:   # 연속 처치: 모두에게 큰 띠
				show_banner("%s %s" % [_name(roster, by), MULTI_NAMES[mini(multi, MULTI_NAMES.size() - 1)]], MULTI_COLORS[mini(multi, MULTI_COLORS.size() - 1)])
			elif ev.get("first", false) and by != 0:
				show_banner("첫 처치! %s" % _name(roster, by), Look.ACCENT)
			if ev["id"] == me:
				announce("탈락! %s가 밀었어요" % _name(roster, by) if by != 0 and by != me else "탈락!", Color("#ff6a6a"))
			elif by == me:
				announce("처치! +%dG" % Tuning.GOLD_KILL, Look.ACCENT)
				_flash_screen(Color(1, 0.95, 0.7, 0.28))


func announce(text: String, color: Color = Color.WHITE, big: bool = false) -> void:
	_announce_big = big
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
			_chant.add_theme_color_override("font_color", Look.ACCENT)
		_:
			_chant.text = "지켜보는 중... 움직이지 마!"
			_chant.add_theme_color_override("font_color", Color("#ff4d4d"))


func _push_feed(text: String) -> void:
	_feed_lines.append({"text": text, "age": 0.0})
	if _feed_lines.size() > FEED_LINES:
		_feed_lines.pop_front()


static func platform_label(platform: int) -> String:
	match platform:
		Tuning.Platform.MOBILE:
			return "모바일"
		Tuning.Platform.BOT:
			return "봇"
	return "PC"


static func _name(roster: Dictionary, id: int) -> String:
	return str(roster.get(id, {}).get("name", "?"))


# ─────────────────────────── 만들기 도우미 ───────────────────────────

func _label(font_size: int) -> Label:
	var l := Label.new()
	l.add_theme_font_override("font", Look.font_for(font_size))
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	l.add_theme_constant_override("outline_size", 3)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(l)
	return l


## 패널 안에 넣는 글자 (테두리 없이)
func _plain_label(text: String, font_size: int, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_override("font", Look.font_for(font_size))
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", color)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


func _small_button(text: String, on_press: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_override("font", Look.FONT_SMALL)
	b.add_theme_font_size_override("font_size", FONT_SMALL)
	b.pressed.connect(on_press)
	return b


func _separator() -> Control:
	var c := ColorRect.new()
	c.color = Color(1, 1, 1, 0.1)
	c.custom_minimum_size = Vector2(0, 1)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c


func _top_label(font_size: int, align: HorizontalAlignment, top: float) -> Label:
	var l := _label(font_size)
	l.horizontal_alignment = align
	l.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	l.offset_left = 4
	l.offset_right = -4
	l.offset_top = top
	return l


func _center_label(top: float, bottom: float) -> Label:
	var l := _label(FONT_BIG)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	l.offset_left = -300
	l.offset_right = 300
	l.offset_top = top
	l.offset_bottom = bottom
	l.pivot_offset = Vector2(300, (bottom - top) / 2.0)
	l.add_theme_constant_override("outline_size", 6)
	return l
