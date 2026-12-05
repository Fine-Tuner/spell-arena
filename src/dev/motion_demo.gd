extends Node
## --motion-demo: 캐릭터 움직임을 "같은 대본으로" 반복 재생하는 개발용 장면.
## 움직임을 고치기 전/후를 똑같은 조건에서 녹화해서 비교하려고 만들었다.
##
## 대본 (60Hz 틱 기준, 네트워크 없이 Sim + 3D 화면만):
##   가만히 → 오른쪽으로 걷기 → 멈춤 → 180° 돌아 왼쪽으로 → 멈춤 → 대각선 걷기
##   → 화염구 3번(멈춰서 / 걸으며 / 다른 방향) → 점멸 → 가운데로 걷기 → 상대 화염구에 맞고 밀려남 → 회복 → 아래로 걷기
##
## 옵션:
##   --demo-client   클라이언트처럼 30Hz 스냅샷 + 보간(SnapshotBuffer)을 거쳐 그린다 (보간 지연·끊김 확인)
##   --demo-zoom=4   카메라를 N배 확대해서 주인공을 따라간다 (모델 생김새 확인용. 실제 게임 크기가 아님)
## 매 프레임 "[MOTION] 프레임 구간 발xy 머리xy 구슬xy 모델회전 시뮬방향 플래그 시뮬위치xy warp 화면크기 왼발xy 오른발xy" 줄을 출력한다
## (화면 좌표 = 640×360 기준 픽셀). tools/capture_motion.sh가 읽는다.
##
## 녹화: tools/capture_motion.sh 저장폴더   (Movie Maker로 PNG 프레임 → 확대 GIF·밀착 인화지·떨림 수치)

const HERO := 1
const ENEMY := 2
const DT := 1.0 / Tuning.TICK_RATE
const END_TIME := 11.0

## [시작 초, 구간 이름] — 녹화 결과를 구간별로 나눠 볼 때 쓴다
const SEGMENTS := [
	[0.0, "idle"],
	[0.5, "walk_right"],
	[1.5, "stop"],
	[2.0, "turn180_walk_left"],
	[2.8, "stop2"],
	[3.2, "walk_diag"],
	[4.2, "cast_idle"],
	[5.0, "cast_walking"],
	[6.0, "cast_turn"],
	[6.6, "blink"],
	[7.4, "walk_center"],
	[8.0, "hit_knockback"],
	[9.6, "walk_again"],
	[10.4, "end"],
]

var _sim := Sim.new()
var _view: WorldView3D
var _hero_in := PlayerInput.new()
var _enemy_in := PlayerInput.new()
var _tick := 0
var _frame_index := 0
var _prev := {}
var _curr := {}
var _roster := {}
var _client := DevArgs.has("demo-client")
var _buffer := SnapshotBuffer.new()
var _pending: Array[Dictionary] = []
var _label: Label


func _ready() -> void:
	get_window().unresizable = true   # 녹화 중 창 크기가 바뀌면 화면 배치가 달라져 비교가 안 된다
	_view = WorldView3D.new()
	add_child(_view)
	var layer := CanvasLayer.new()
	add_child(layer)
	_label = Label.new()
	_label.position = Vector2(6, 4)
	_label.add_theme_font_override("font", Look.FONT_SMALL)
	_label.add_theme_font_size_override("font_size", 9)
	layer.add_child(_label)

	var c := Tuning.ARENA_CENTER
	_sim.add_player(HERO, "주인공", Tuning.Platform.PC)
	_sim.add_player(ENEMY, "상대", Tuning.Platform.BOT)
	_sim.set_input(HERO, _hero_in)
	_sim.set_input(ENEMY, _enemy_in)
	_sim.players[HERO].position = c + Vector2(-60, 0)
	_sim.players[HERO].facing = 0.0
	_sim.players[ENEMY].position = c + Vector2(-140, 14)
	_sim.players[ENEMY].facing = 0.0
	_roster = _sim.roster()
	_curr = _sim.snapshot()
	_prev = _curr


func _physics_process(_delta: float) -> void:
	_drive(_tick * DT)
	_sim.step(DT)
	_tick += 1
	_prev = _curr
	_curr = _sim.snapshot()
	for ev in _sim.take_events():
		if _client:
			_pending.append(ev)
		else:
			_view.play_event(ev)
	if _client and _sim.tick % Tuning.SNAPSHOT_EVERY_TICKS == 0:
		_buffer.push(_curr)
	if _tick * DT >= END_TIME:
		get_tree().quit()


func _process(delta: float) -> void:
	var frame: Dictionary
	if _client:
		_buffer.advance(delta)
		while not _pending.is_empty() and float(_pending[0]["t"]) <= _buffer.render_tick:
			_view.play_event(_pending.pop_front())
		frame = _buffer.sample()
	else:
		frame = SnapshotBuffer.lerp_frames(_prev, _curr, Engine.get_physics_interpolation_fraction())
	if frame.is_empty():
		return
	_view.render(frame, _roster, HERO, delta)
	_zoom_follow()
	var seg := _segment(_tick * DT)
	_label.text = "motion-demo %s  t=%.2f" % [seg, _tick * DT]
	_trace(frame, seg)
	_frame_index += 1


## --demo-zoom: 카메라를 확대하고 주인공 쪽으로 옮긴다
func _zoom_follow() -> void:
	var zoom := DevArgs.value("demo-zoom").to_float()
	if zoom <= 1.0:
		return
	var cam: Camera3D = _view.get("_camera")
	cam.size = WorldView3D.CAMERA_SIZE / zoom
	var model: WizardModel = (_view.get("_models") as Dictionary).get(HERO)
	if model:
		var target := model.global_position + Vector3(0, 0.6 * WorldView3D.MODEL_SCALE, 0)
		var local := cam.global_transform.affine_inverse() * target
		cam.h_offset = local.x
		cam.v_offset = local.y


## 대본: 시간(초)에 따라 입력을 바꾼다
func _drive(t: float) -> void:
	var c := Tuning.ARENA_CENTER
	var hero: PlayerState = _sim.players[HERO]
	_hero_in.move_dir = Vector2.ZERO
	if t >= 0.5 and t < 1.5:
		_hero_in.move_dir = Vector2.RIGHT
	elif t >= 2.0 and t < 2.8:
		_hero_in.move_dir = Vector2.LEFT
	elif t >= 3.2 and t < 4.2:
		_hero_in.move_dir = Vector2(1, 1).normalized()
	elif t >= 5.0 and t < 5.6:
		_hero_in.move_dir = Vector2.LEFT
	elif t >= 7.4 and t < 8.0:
		_hero_in.move_dir = Vector2.RIGHT
	elif t >= 9.6 and t < 10.4:
		_hero_in.move_dir = Vector2.DOWN
	if _at(t, 4.5):
		_cast(_hero_in, Tuning.Spell.FIREBALL, hero.position + Vector2(100, -60))
	elif _at(t, 5.25):   # 걷는 중 (왼쪽으로 걸으며 오른쪽 위로 쏜다)
		_cast(_hero_in, Tuning.Spell.FIREBALL, hero.position + Vector2(100, -80))
	elif _at(t, 6.1):    # 바라보는 방향과 반대쪽으로
		_cast(_hero_in, Tuning.Spell.FIREBALL, hero.position + Vector2(-100, 30))
	elif _at(t, 6.8):
		_cast(_hero_in, Tuning.Spell.BLINK, hero.position + Vector2(-80, -50))
	if _at(t, 8.0):
		_cast(_enemy_in, Tuning.Spell.FIREBALL, hero.position)


func _at(t: float, when: float) -> bool:
	return absf(t - when) < DT * 0.5


func _cast(input: PlayerInput, spell: int, aim: Vector2) -> void:
	for p: PlayerState in _sim.players.values():
		p.cooldowns.clear()   # 대본대로 바로바로 쓰게 쿨다운 무시
	input.cast_spell = spell
	input.cast_aim = aim
	input.cast_seq += 1


func _segment(t: float) -> String:
	var name: String = SEGMENTS[0][1]
	for s: Array in SEGMENTS:
		if t >= float(s[0]):
			name = s[1]
	return name


## 매 프레임 주인공의 화면 위치(발·머리·지팡이 끝)와 회전을 출력 → 떨림·튐 수치 분석용
func _trace(frame: Dictionary, seg: String) -> void:
	var models: Dictionary = _view.get("_models")
	var model: WizardModel = models.get(HERO)
	if model == null or not model.is_inside_tree():
		return
	var cam: Camera3D = _view.get("_camera")
	var feet := cam.unproject_position(model.global_position)
	var head := cam.unproject_position(model.head_position())
	var orb := cam.unproject_position(model.orb_position())
	var entry: Dictionary = frame["p"].get(HERO, {})
	var pos: Vector2 = entry.get("pos", Vector2.ZERO)
	var view_size := cam.get_viewport().get_visible_rect().size
	# 두 발(부츠)의 화면 위치 — 걸음이 화면에서 몇 픽셀 벌어지는지 (모델에 발이 없으면 발 위치 그대로)
	var foot_nodes: Variant = model.get("_feet")
	var fa := feet
	var fb := feet
	if foot_nodes is Array and (foot_nodes as Array).size() == 2:
		fa = cam.unproject_position((foot_nodes[0] as Node3D).global_position)
		fb = cam.unproject_position((foot_nodes[1] as Node3D).global_position)
	print("[MOTION] %d %s %.3f %.3f %.3f %.3f %.3f %.3f %.4f %.4f %d %.2f %.2f %d %dx%d %.3f %.3f %.3f %.3f" % [
		_frame_index, seg, feet.x, feet.y, head.x, head.y, orb.x, orb.y,
		model.rotation.y, float(entry.get("f", 0.0)), int(entry.get("fl", 0)), pos.x, pos.y, int(entry.get("w", 0)),
		view_size.x, view_size.y, fa.x, fa.y, fb.x, fb.y])
