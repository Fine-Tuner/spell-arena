extends Control
## 메인 메뉴 = 온라인 로비.
##   빠른 시작 / 방 만들기 / 방 코드로 참가 / 열린 방 목록 / 혼자 연습(봇)
## 방 찾기·만들기는 Online(로비 서버 + WebRTC)이 하고, 연결이 끝나면 게임 화면으로 넘어간다.

const GAME_SCENE := "res://src/game/game.tscn"
const ROOM_REFRESH := 3.0

@onready var _name: LineEdit = %Name
@onready var _quick_button: Button = %QuickButton
@onready var _host_button: Button = %HostButton
@onready var _code: LineEdit = %Code
@onready var _join_code_button: Button = %JoinCodeButton
@onready var _practice_button: Button = %PracticeButton
@onready var _status: Label = %Status
@onready var _rooms_title: Label = %RoomsTitle
@onready var _rooms: VBoxContainer = %Rooms
@onready var _title: Label = %Title

var _background: WorldView3D   ## 뒤에서 마법사들이 서성이는 3D 아레나
var _t := 0.0
var _refresh_timer := 0.0
var _busy := false
var _switching := false


func _ready() -> void:
	_apply_layout.call_deferred()   # 버튼이 다 만들어진 뒤에 (모자·직업·따라 하기 버튼은 아래에서 더해진다)
	Settings.layout_changed.connect(_apply_layout)
	Bgm.play("shop")
	Bgm.set_duck(0.0)
	_background = WorldView3D.new()
	_background.show_tags = false
	add_child(_background)
	move_child(_background, 0)
	_title.add_theme_font_override("font", Look.FONT_BOLD)
	_title.add_theme_font_size_override("font_size", 22)
	_title.add_theme_color_override("font_color", Color("#ffd84d"))
	_quick_button.add_theme_color_override("font_color", Color("#ffd84d"))
	for label: Label in [_status, _rooms_title]:
		label.add_theme_font_override("font", Look.FONT_SMALL)
		label.add_theme_font_size_override("font_size", 9)

	_quick_button.pressed.connect(_quick)
	_host_button.pressed.connect(_host)
	_join_code_button.pressed.connect(func() -> void: _join(_code.text))
	_code.text_submitted.connect(func(text: String) -> void: _join(text))
	_practice_button.pressed.connect(_practice)

	Online.room_ready.connect(_on_connected)
	Online.room_failed.connect(_on_failed)
	Online.rooms_updated.connect(_show_rooms)
	Net.connected.connect(_on_connected)          # 개발용 IP 접속
	Net.connect_failed.connect(func() -> void: _on_failed("접속하지 못했어요"))

	_add_log_button()
	_add_hat_button()
	_add_job_button()
	_add_tutorial_button()
	_name.text = Net.player_name
	_status.text = Net.last_message
	Net.last_message = ""
	_show_rooms(Online.rooms)
	_run_dev_args.call_deferred()
	_join_from_link.call_deferred()


func _process(delta: float) -> void:
	_animate_background(delta)
	# 열린 방 목록을 주기적으로 새로고침
	_refresh_timer -= delta
	if _refresh_timer <= 0.0:
		_refresh_timer = ROOM_REFRESH
		Online.refresh_rooms()


# ─────────────────────────── 버튼 ───────────────────────────

func _quick() -> void:
	_start("방을 찾는 중...")
	Online.quick_play(Net.player_name)


func _host() -> void:
	_start("방을 만드는 중...")
	Online.host_room(Net.player_name)


func _join(code: String) -> void:
	code = code.strip_edges().to_upper()
	if code.length() != 4:
		_status.text = "방 코드는 4글자예요"
		return
	_start("%s 방에 들어가는 중..." % code)
	Online.join_room(code, Net.player_name)


func _practice() -> void:
	_save_name()
	Net.start_offline()
	_on_connected()


func _start(message: String) -> void:
	_save_name()
	_set_busy(true)
	_status.text = message


func _save_name() -> void:
	if not DevArgs.value("name"):
		Net.set_player_name(_name.text)


func _set_busy(busy: bool) -> void:
	_busy = busy
	for b: Button in [_quick_button, _host_button, _join_code_button, _practice_button]:
		b.disabled = busy
	for b in _rooms.get_children():
		if b is Button:
			b.disabled = busy


func _on_connected() -> void:
	if _switching:
		return
	_switching = true
	get_tree().change_scene_to_file(GAME_SCENE)


func _on_failed(message: String) -> void:
	_set_busy(false)
	_status.text = message


# ─────────────────────────── 열린 방 목록 ───────────────────────────

func _show_rooms(rooms: Array) -> void:
	for child in _rooms.get_children():
		child.queue_free()
	_rooms_title.text = "열린 방 %d개" % rooms.size() if not rooms.is_empty() else "열린 방이 없어요 · 방을 만들어 보세요"
	for room: Dictionary in rooms:
		var b := Button.new()
		var full := int(room.get("players", 0)) >= int(room.get("max", Tuning.MAX_PLAYERS))
		var state := "경기 중" if room.get("playing", false) else "대기 중"
		var host_pf := "모바일 방장" if int(room.get("pf", 0)) == 1 else "PC 방장"
		b.text = "%s  %d/%d · %s · %s" % [room.get("name", "?"), room.get("players", 0), room.get("max", Tuning.MAX_PLAYERS), state, host_pf]
		b.focus_mode = Control.FOCUS_NONE
		b.add_theme_font_override("font", Look.FONT_SMALL)
		b.add_theme_font_size_override("font_size", 9)
		b.disabled = full or _busy
		var code: String = room.get("code", "")
		b.pressed.connect(func() -> void: _join(code))
		_rooms.add_child(b)


# ─────────────────────────── 배경 ───────────────────────────

## 메뉴 배경: 마법사 셋이 마주 보고 서성이다 가끔 지팡이를 휘두른다
func _animate_background(delta: float) -> void:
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
		roster[i + 1] = {"slot": i, "lk": Settings.hat if i == 0 else (i * 3) % Look.HAT_PRESETS.size(), "jb": Settings.job if i == 0 else i * 2}
	var frame := {"t": 0, "ph": Tuning.Phase.WARMUP, "ar": Tuning.ARENA_RADIUS, "aw": false, "p": players, "j": {}}
	_background.render(frame, roster, 0, delta)


## 초대 링크(?room=ABCD)로 열었으면 그 방으로 바로 들어간다 (한 번만: 주소에서 room을 지워서 메뉴로 돌아와도 다시 안 들어감)
func _join_from_link() -> void:
	if not OS.has_feature("web") or _busy:
		return
	var code := Online.query_param("room").strip_edges().to_upper()
	if code.length() != 4:
		return
	JavaScriptBridge.eval("(function(){var u=new URL(location.href);u.searchParams.delete('room');history.replaceState(null,'',u.toString());})()", true)
	_code.text = code
	_join(code)


## 메뉴 패널 자리: PC 가로 = 왼쪽(오른쪽에 아레나가 보이게), 폰·세로 화면 = 가운데.
## 폰 가로는 높이(288)가 모자라서 두 줄(왼쪽: 제목·이름·꾸미기·빠른 시작·혼자 연습 / 오른쪽: 방 만들기·참가·방 목록)로 나눈다
func _apply_layout() -> void:
	var center: Control = $Center
	center.anchor_right = 1.0 if Settings.touch_ui or Settings.portrait else 0.46
	# 가장 많이 누를 버튼(빠른 시작)은 노랗게 채워서 한눈에 (모바일 게임의 "플레이" 버튼처럼)
	Look.style_primary(_quick_button)
	var touch := Settings.touch_ui
	for b in find_children("*", "Button", true, false):
		if b != _quick_button:
			Look.style_secondary(b as Button, touch)
		(b as Button).custom_minimum_size.y = 32 if touch else 22
	for e in find_children("*", "LineEdit", true, false):
		(e as LineEdit).custom_minimum_size.y = 32 if touch else 22
	_quick_button.custom_minimum_size.y = 38 if touch else 26
	_set_columns(touch and not Settings.portrait)


var _vbox_order: Array[Node] = []   ## 원래 세로 순서 (한 줄로 돌아갈 때)
var _cols: HBoxContainer


func _set_columns(two: bool) -> void:
	var vbox: VBoxContainer = $Center/Panel/VBox
	if _vbox_order.is_empty():
		_vbox_order.assign(vbox.get_children())
	if _cols == null:
		_cols = HBoxContainer.new()
		_cols.add_theme_constant_override("separation", 12)
		for i in 2:
			var col := VBoxContainer.new()
			col.custom_minimum_size.x = 200
			col.add_theme_constant_override("separation", 5)
			_cols.add_child(col)
		$Center/Panel.add_child(_cols)
	var left := [_title, _name, _quick_button, _practice_button]
	if _vbox_order.size() > 2:
		left.insert(2, _vbox_order[2])   # 모자·직업 줄
	for n: Node in _vbox_order:
		n.get_parent().remove_child(n)
		if two:
			(_cols.get_child(0) if n in left else _cols.get_child(1)).add_child(n)
		else:
			vbox.add_child(n)
	vbox.visible = not two
	_cols.visible = two


## 모자 꾸미기: 누를 때마다 다음 모양. 뒤 배경의 파란 마법사가 바로 바뀐다 (내 모습 미리 보기)
func _add_hat_button() -> void:
	var b := Button.new()
	b.text = "모자: %s ▶" % Look.hat_name(Settings.hat)
	b.focus_mode = Control.FOCUS_NONE
	b.pressed.connect(func() -> void:
		Settings.set_hat((Settings.hat + 1) % Look.HAT_PRESETS.size())
		b.text = "모자: %s ▶" % Look.hat_name(Settings.hat)
		_background.reset_models())
	_name.get_parent().add_child(b)
	_name.get_parent().move_child(b, _name.get_index() + 1)


## 직업: 누를 때마다 다음 직업 (테스트용으로 처음부터 전부 열림). 모자 버튼과 한 줄에 나란히 (메뉴가 길어지지 않게).
## 직업 설명은 대기실 위쪽에 나온다
func _add_job_button() -> void:
	var parent := _name.get_parent()
	var hat: Button = parent.get_child(_name.get_index() + 1)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	parent.add_child(row)
	parent.move_child(row, hat.get_index())
	parent.remove_child(hat)
	row.add_child(hat)
	hat.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var b := Button.new()
	b.focus_mode = Control.FOCUS_NONE
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for btn: Button in [hat, b]:
		btn.add_theme_font_override("font", Look.FONT_SMALL)
		btn.add_theme_font_size_override("font_size", 9)
	var show := func() -> void:
		var job: Dictionary = Tuning.job(Settings.job)
		b.text = "직업: %s ▶" % job["name"]
		b.tooltip_text = job["desc"]
		b.add_theme_color_override("font_color", job["color"])
	show.call()
	b.pressed.connect(func() -> void:
		Settings.set_job((Settings.job + 1) % Tuning.JOBS.size())
		show.call()
		_background.reset_models())
	row.add_child(b)


## "처음이라면: 따라 하기" (혼자 연습 버튼 위). 아직 안 해 봤으면 노란색으로 눈에 띄게
func _add_tutorial_button() -> void:
	var b := Button.new()
	b.text = "처음이라면: 따라 하기" if not Settings.tutorial_done else "따라 하기 (다시)"
	b.focus_mode = Control.FOCUS_NONE
	if not Settings.tutorial_done:
		b.add_theme_color_override("font_color", Color("#ffd84d"))
	b.pressed.connect(func() -> void:
		_save_name()
		Net.start_offline(true)
		_on_connected())
	_practice_button.get_parent().add_child(b)
	_practice_button.get_parent().move_child(b, _practice_button.get_index())


## "연결 기록 복사": 멀티 플레이 중 튕겼을 때 원인을 알 수 있게 연결 기록(NetLog)을 클립보드로.
## 방금 원하지 않게 게임이 끝났으면 눈에 띄게 노란색으로
func _add_log_button() -> void:
	var b := Button.new()
	b.text = "연결 기록 복사"
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_override("font", Look.FONT_SMALL)
	b.add_theme_font_size_override("font_size", 9)
	if NetLog.unexpected_leave:
		b.text = "연결 기록 복사 (방금 끊긴 원인)"
		b.add_theme_color_override("font_color", Color("#ffd84d"))
	b.pressed.connect(func() -> void:
		NetLog.copy_to_clipboard()
		b.text = "복사했어요! 메신저에 붙여넣어 보내 주세요")
	_status.get_parent().add_child(b)
	_status.get_parent().move_child(b, _status.get_index() + 1)


# ─────────────────────────── 개발용 옵션 ───────────────────────────

func _run_dev_args() -> void:
	if DevArgs.has("motion-demo"):
		get_tree().change_scene_to_file("res://src/dev/motion_demo.tscn")
	elif DevArgs.has("offline"):
		_practice()
	elif DevArgs.has("online-host"):
		_host()
	elif DevArgs.has("online-quick"):
		_quick()
	elif DevArgs.value("online-join") != "":
		_join(DevArgs.value("online-join"))
	elif DevArgs.has("host"):   # IP 직접 접속 (헤드리스 테스트용)
		if Net.host() == OK:
			_on_connected()
	elif DevArgs.value("join") != "":
		Net.join(DevArgs.value("join"))
	else:
		DevArgs.maybe_screenshot(self, true)
