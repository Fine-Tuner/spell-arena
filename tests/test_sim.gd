extends RefCounted
## Sim(게임 규칙) 테스트.

const DT := 1.0 / Tuning.TICK_RATE

var t  ## 테스트 러너 (check 함수 제공)


# ─────────────────────────── 도우미 ───────────────────────────

func _sim(count: int) -> Sim:
	var sim := Sim.new()
	for i in count:
		sim.add_player(i + 1, "P%d" % (i + 1), Tuning.Platform.PC)
	return sim


func _run(sim: Sim, seconds: float) -> void:
	for i in roundi(seconds * Tuning.TICK_RATE):
		sim.step(DT)


func _input(sim: Sim, id: int) -> PlayerInput:
	var input := PlayerInput.new()
	sim.set_input(id, input)
	return input


func _player(sim: Sim, id: int) -> PlayerState:
	return sim.players[id]


# ─────────────────────────── 이동 ───────────────────────────

func test_walk_with_keys() -> void:
	var sim := _sim(1)
	var p := _player(sim, 1)
	var start := p.position
	_input(sim, 1).move_dir = Vector2.RIGHT
	_run(sim, 1.0)
	var moved := p.position.x - start.x
	t.check(absf(moved - Tuning.PLAYER_SPEED) < 0.5, "1초에 PLAYER_SPEED만큼 이동해야 함 (실제 %.1f)" % moved)


func test_right_click_arrives_and_stops() -> void:
	var sim := _sim(1)
	var p := _player(sim, 1)
	var goal := p.position + Vector2(50, -20)
	var input := _input(sim, 1)
	input.target = goal
	input.target_seq = 1
	_run(sim, 2.0)
	t.check(p.position.distance_to(goal) < 0.01, "우클릭 지점에 정확히 도착해야 함 (거리 %.2f)" % p.position.distance_to(goal))
	t.check(not p.moving, "도착하면 멈춰야 함")


func test_keys_cancel_right_click() -> void:
	var sim := _sim(1)
	var p := _player(sim, 1)
	var input := _input(sim, 1)
	input.target = p.position + Vector2(100, 0)
	input.target_seq = 1
	_run(sim, 0.2)
	input.move_dir = Vector2.UP
	_run(sim, 0.1)
	input.move_dir = Vector2.ZERO
	var before := p.position
	_run(sim, 0.5)
	t.check(p.position.is_equal_approx(before), "키보드로 움직이면 우클릭 명령은 취소돼야 함")


func test_players_do_not_overlap() -> void:
	var sim := _sim(2)
	_player(sim, 1).position = Vector2(300, 180)
	_player(sim, 2).position = Vector2(302, 180)
	sim.step(DT)
	var dist := _player(sim, 1).position.distance_to(_player(sim, 2).position)
	t.check(dist >= Tuning.PLAYER_RADIUS * 2.0 - 0.01, "겹친 플레이어는 밀려나야 함 (거리 %.2f)" % dist)


func test_snapshot_lerp_skips_warp() -> void:
	var a := {"t": 1, "ph": 0, "p": {1: {"pos": Vector2(0, 0), "f": 0.0, "w": 1}}}
	var b := {"t": 3, "ph": 0, "p": {1: {"pos": Vector2(100, 0), "f": 0.0, "w": 1}}}
	var mid := SnapshotBuffer.lerp_frames(a, b, 0.5)
	t.check(mid["p"][1]["pos"] == Vector2(50, 0), "보간 중간값")
	b["p"][1]["w"] = 2
	var warped := SnapshotBuffer.lerp_frames(a, b, 0.5)
	t.check(warped["p"][1]["pos"] == Vector2(100, 0), "순간이동(warp 변경)은 보간하지 않아야 함")
