class_name TouchQA
extends Node
## --touch-qa (--mobile과 함께): 경기가 시작되면 가짜 터치로 조이스틱·스킬 조준을 돌려 보고 수치로 남긴다.
##
##   [QA move]  조이스틱을 8방향으로 끌었을 때 "화면에서 끈 방향" vs "캐릭터가 화면에서 실제로 간 방향" (각도 오차)
##   [QA jitter] 걷는 동안 내 캐릭터의 화면 위치가 매 프레임 고르게 가는가 (뒤로 가거나 멈칫한 프레임 수)
##   [QA aim]   화염구 버튼을 8방향으로 끌어 쐈을 때 "끈 방향" vs "투사체가 화면에서 날아간 방향"
##   [QA RESULT] 위 셋의 최대 오차 요약 → 고치기 전/후 비교용
##
## 화면 방향은 "같은 순간의 카메라"로 두 월드 위치를 화면에 찍어서 비교한다 (카메라가 따라와도 공정하게).

const DIRS := [
	Vector2.RIGHT, Vector2.LEFT, Vector2.DOWN, Vector2.UP,
	Vector2(1, 1), Vector2(-1, -1), Vector2(-1, 1), Vector2(1, -1),
]

var game: Node            ## game.gd (내부 필드를 읽는다)
var _trace: Array[Vector2] = []   ## 걷는 동안 매 프레임 내 캐릭터 화면 위치
var _world_trace: Array[Vector2] = []   ## 같은 프레임의 월드 위치 (화면 떨림이 카메라 탓인지 캐릭터 탓인지 가르기)
var _cam_trace: Array[Vector2] = []     ## 같은 프레임의 카메라 오프셋
var _tracing := false
var _move_errors: Array[float] = []
var _aim_errors: Array[float] = []
var _jitter_bad := 0
var _jitter_frames := 0


func _ready() -> void:
	get_tree().create_timer(200.0).timeout.connect(func() -> void:  # 상대가 나가 버리는 등 멈춘 경우 안전장치
		print("[QA RESULT] 시간 초과 (200초)")
		get_tree().quit())
	_run.call_deferred()


func _process(_delta: float) -> void:
	if _tracing:
		var me: Vector2 = _my_pos()
		# 실제로 그려지는 내 모델 위치 (픽셀에 맞춘 뒤). 없으면 논리 위치
		var drawn: Vector2 = game._view.debug_model_screen(multiplayer.get_unique_id()) if game._view.has_method("debug_model_screen") else Vector2(-1, -1)
		_trace.append(drawn if drawn.x >= 0.0 else game._view.world_to_screen(me))
		_world_trace.append(me)
		_cam_trace.append(Vector2(game._view._camera.h_offset, game._view._camera.v_offset))


func _run() -> void:
	# 경기 시작(FIGHT)까지 기다린다
	while int(game._last_frame.get("ph", -1)) != Tuning.Phase.FIGHT:
		await get_tree().process_frame
	await _wait(0.5)
	print("[QA] FIGHT 시작, 역할=%s 화면=%s" % ["host" if multiplayer.is_server() else "client", game._touch.size])

	for d: Vector2 in DIRS:
		await _test_move(d.normalized())
	if DevArgs.value("qa-only") == "move":  # 이동·떨림만 빠르게
		_finish()
		return
	for d: Vector2 in DIRS:
		await _test_aim(d.normalized())
	# 실제 손가락처럼: 버튼 가운데가 아닌 곳을 누르고, 조이스틱으로 걸으면서 쏜다
	print("[QA] --- 걸으면서 + 버튼 가장자리를 눌러서 조준 ---")
	var offsets := [Vector2(-18, 12), Vector2(16, -14), Vector2(-10, -20), Vector2(20, 8)]
	for i in DIRS.size():
		await _test_aim((DIRS[i] as Vector2).normalized(), offsets[i % offsets.size()], DIRS[(i + 2) % DIRS.size()])

	_finish()


func _finish() -> void:
	var move_max := _max(_move_errors)
	var aim_max := _max(_aim_errors)
	print("[QA RESULT] 이동 최대 오차 %.1f° | 조준 최대 오차 %.1f° (%d/8 발사) | 떨림 %d/%d 프레임" % [
		move_max, aim_max, _aim_errors.size(), _jitter_bad, _jitter_frames])
	get_tree().quit()


func _test_move(dir: Vector2) -> void:
	await _until_fight()
	var stick: Vector2 = Vector2(90, game._touch.size.y - 110)
	_touch(0, stick, true)
	await get_tree().process_frame
	_drag(0, stick + dir * 30.0)
	await _wait(0.15)   # 가속·예측이 자리 잡을 때까지
	var start := _my_pos()
	_trace.clear()
	_world_trace.clear()
	_cam_trace.clear()
	_tracing = true
	await _wait(0.6)
	_tracing = false
	var end := _my_pos()
	_touch(0, stick + dir * 30.0, false)
	await _wait(0.25)
	var moved: Vector2 = game._view.world_to_screen(end) - game._view.world_to_screen(start)
	var err := rad_to_deg(absf(angle_difference(dir.angle(), moved.angle()))) if moved.length() > 1.0 else 180.0
	_move_errors.append(err)
	var jitter := _measure_jitter(dir)
	print("[QA move] 끈 방향 %s → 화면 이동 %s (%.0fpx) 오차 %.1f° | 떨림 %s" % [
		_fmt(dir), _fmt(moved.normalized()), moved.length(), err, jitter])


## 끈 방향으로의 화면 진행량이 프레임마다 고른가: 뒤로 간 프레임·같은 자리 2프레임 넘게 멈춘 곳·평균의 2배 넘게 튄 프레임
func _measure_jitter(dir: Vector2) -> String:
	var steps: Array[float] = []
	for i in range(1, _trace.size()):
		steps.append((_trace[i] - _trace[i - 1]).dot(dir))
	if steps.is_empty():
		return "-"
	var mean := 0.0
	for s in steps:
		mean += s
	mean /= steps.size()
	var back := 0
	var spikes := 0
	var side := 0.0
	for i in steps.size():
		if steps[i] < -0.25:
			back += 1
		if steps[i] > mean * 2.5 + 0.5:
			spikes += 1
	# 옆으로 흔들림: 진행 방향에 수직인 성분의 최대-최소
	var perp := Vector2(-dir.y, dir.x)
	var lo := INF
	var hi := -INF
	for p in _trace:
		var v := (p - _trace[0]).dot(perp)
		lo = minf(lo, v)
		hi = maxf(hi, v)
	side = hi - lo
	_jitter_frames += steps.size()
	_jitter_bad += back + spikes
	var wback := 0
	var wstill := 0
	var wdir := Vector2(dir.x, dir.y).normalized()
	for i in range(1, _world_trace.size()):
		var w := (_world_trace[i] - _world_trace[i - 1]).dot(wdir)
		if w < -0.05:
			wback += 1
		elif absf(w) < 0.05:
			wstill += 1
	var cam_moves := 0
	for i in range(1, _cam_trace.size()):
		if _cam_trace[i] != _cam_trace[i - 1]:
			cam_moves += 1
	return "평균 %.2fpx/프레임, 뒤로 %d, 튐 %d, 옆흔들림 %.1fpx (%d프레임) | 월드: 뒤로 %d 멈춤 %d | 카메라 이동 %d프레임" % [
		mean, back, spikes, side, steps.size(), wback, wstill, cam_moves]


func _test_aim(dir: Vector2, press_offset := Vector2.ZERO, walk := Vector2.ZERO) -> void:
	await _until_fight()
	var btn: Vector2 = game._touch.buttons()[Tuning.Spell.FIREBALL][0] + press_offset
	var stick: Vector2 = Vector2(90, game._touch.size.y - 110)
	if walk != Vector2.ZERO:
		_touch(0, stick, true)
		await get_tree().process_frame
		_drag(0, stick + walk.normalized() * 30.0)
		await _wait(0.3)
	var before := _my_projectiles()
	_touch(1, btn, true)
	await get_tree().process_frame
	_drag(1, btn + dir * 20.0)
	await get_tree().process_frame
	_drag(1, btn + dir * 45.0)
	await _wait(0.1)
	var me_at_cast := _my_pos()
	_touch(1, btn + dir * 45.0, false)
	# 새 투사체가 나타나서 조금 날아갈 때까지
	var found := -1
	var t := 0.0
	while t < 1.0 and found == -1:
		await get_tree().process_frame
		t += get_process_delta_time()
		for id: int in _my_projectiles():
			if not before.has(id):
				found = id
	if walk != Vector2.ZERO:
		_touch(0, stick, false)
	if found == -1:
		var mine: Dictionary = game._last_frame.get("p", {}).get(multiplayer.get_unique_id(), {})
		print("[QA aim] 끈 방향 %s → 투사체 없음 (살아있음=%s 위치=%s 쿨=%s 단계=%s)" % [_fmt(dir),
			(int(mine.get("fl", 0)) & PlayerState.FLAG_ALIVE) != 0, mine.get("pos", Vector2.ZERO).round(), mine.get("cd", []), game._last_frame.get("ph")])
		await _wait(1.7)
		return
	await _wait(0.15)
	var j: Dictionary = game._last_frame.get("j", {})
	var proj: Dictionary = j.get(found, {})
	if proj.is_empty():
		print("[QA aim] 끈 방향 %s → 투사체가 바로 사라짐" % _fmt(dir))
		await _wait(1.6)
		return
	var p: Vector2 = proj["pos"]
	var a: float = proj["a"]
	# 날아가는 방향(월드)을 화면 방향으로: 투사체 위치와 그 앞 20단위를 같은 카메라로 찍는다
	var screen_dir: Vector2 = game._view.world_to_screen(p + Vector2.from_angle(a) * 20.0) - game._view.world_to_screen(p)
	var err := rad_to_deg(absf(angle_difference(dir.angle(), screen_dir.angle())))
	_aim_errors.append(err)
	print("[QA aim] 끈 방향 %s → 화면 비행 %s 오차 %.1f° (시전 위치 %s)" % [_fmt(dir), _fmt(screen_dir.normalized()), err, me_at_cast.round()])
	await _wait(1.6)   # 화염구 쿨다운


# ───────── 도구 ─────────

func _my_pos() -> Vector2:
	var me := multiplayer.get_unique_id()
	return game._last_frame.get("p", {}).get(me, {}).get("pos", Vector2.ZERO)


func _my_projectiles() -> Array:
	var me := multiplayer.get_unique_id()
	var out := []
	var j: Dictionary = game._last_frame.get("j", {})
	for id: int in j:
		if int(j[id]["o"]) == me:
			out.append(id)
	return out


func _touch(index: int, pos: Vector2, pressed: bool) -> void:
	var ev := InputEventScreenTouch.new()
	ev.index = index
	ev.position = get_viewport().get_final_transform() * pos
	ev.pressed = pressed
	Input.parse_input_event(ev)


func _drag(index: int, pos: Vector2) -> void:
	var ev := InputEventScreenDrag.new()
	ev.index = index
	ev.position = get_viewport().get_final_transform() * pos
	Input.parse_input_event(ev)


## 상대가 화염구에 맞아 용암에 빠지면 라운드가 끝난다 → 다음 라운드 전투까지 기다린다
func _until_fight() -> void:
	if _fighting():
		return
	while not _fighting():
		await get_tree().process_frame
	await _wait(0.4)


func _fighting() -> bool:
	var mine: Dictionary = game._last_frame.get("p", {}).get(multiplayer.get_unique_id(), {})
	return int(game._last_frame.get("ph", -1)) == Tuning.Phase.FIGHT and (int(mine.get("fl", 0)) & PlayerState.FLAG_ALIVE) != 0


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout


func _max(values: Array[float]) -> float:
	var m := 0.0
	for v in values:
		m = maxf(m, v)
	return m


func _fmt(v: Vector2) -> String:
	return "(%+.2f, %+.2f)" % [v.x, v.y]
