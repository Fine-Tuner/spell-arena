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


# ─────────────────────────── 화염구 · 넉백 ───────────────────────────

## 1번이 왼쪽, 2번이 오른쪽에 마주 보고 선 2인 Sim
func _duel(distance: float = 100.0) -> Sim:
	var sim := _sim(2)
	_player(sim, 1).position = Tuning.ARENA_CENTER - Vector2(distance / 2.0, 0)
	_player(sim, 2).position = Tuning.ARENA_CENTER + Vector2(distance / 2.0, 0)
	return sim


func _cast(sim: Sim, id: int, spell: int, aim: Vector2) -> void:
	var input: PlayerInput = sim.players[id].input
	input.cast_spell = spell
	input.cast_aim = aim
	input.cast_seq += 1


func test_fireball_hits_with_knockback_and_damage() -> void:
	var sim := _duel()
	sim.phase = Tuning.Phase.FIGHT
	var target := _player(sim, 2)
	var start := target.position
	_cast(sim, 1, Tuning.Spell.FIREBALL, target.position)
	_run(sim, 1.5)
	var pushed := target.position.x - start.x
	var expected := float(Tuning.SPELLS[Tuning.Spell.FIREBALL]["knockback"]) / Tuning.KNOCK_DAMPING
	t.check(pushed > expected * 0.8 and pushed < expected * 1.2, "넉백 거리 ≈ 세기/감쇠 (기대 %.0f, 실제 %.0f)" % [expected, pushed])
	t.check(target.hp < Tuning.PLAYER_MAX_HP, "전투 중에는 데미지가 들어가야 함")
	t.check(target.last_hitter == 1, "처치 크레딧 기록")
	t.check(sim.projectiles.is_empty(), "맞은 투사체는 사라져야 함")


func test_warmup_knockback_without_damage() -> void:
	var sim := _duel()
	var target := _player(sim, 2)
	var start := target.position
	_cast(sim, 1, Tuning.Spell.FIREBALL, target.position)
	_run(sim, 1.0)
	t.check(target.position.x > start.x + 20.0, "대기실에서도 넉백은 있어야 함")
	t.check(target.hp == Tuning.PLAYER_MAX_HP, "대기실에서는 데미지 없음")


func test_low_hp_takes_more_knockback() -> void:
	var full := _duel()
	var low := _duel()
	_player(low, 2).hp = 10.0
	for sim: Sim in [full, low]:
		_cast(sim, 1, Tuning.Spell.FIREBALL, _player(sim, 2).position)
		_run(sim, 1.5)
	var d_full := _player(full, 2).position.x
	var d_low := _player(low, 2).position.x
	t.check(d_low > d_full + 20.0, "체력이 낮으면 더 멀리 밀려야 함 (%.0f vs %.0f)" % [d_low, d_full])


func test_knockback_stops() -> void:
	var sim := _duel()
	_cast(sim, 1, Tuning.Spell.FIREBALL, _player(sim, 2).position)
	_run(sim, 4.0)
	t.check(_player(sim, 2).knock_velocity == Vector2.ZERO, "넉백은 결국 멈춰야 함")


func test_fireballs_clash() -> void:
	var sim := _duel(200.0)
	_cast(sim, 1, Tuning.Spell.FIREBALL, _player(sim, 2).position)
	_cast(sim, 2, Tuning.Spell.FIREBALL, _player(sim, 1).position)
	_run(sim, 1.5)
	t.check(_player(sim, 1).knock_velocity == Vector2.ZERO and _player(sim, 2).knock_velocity == Vector2.ZERO, "정면으로 부딪힌 화염구는 둘 다 소멸")
	var clashed := sim.take_events().any(func(e: Dictionary) -> bool: return e["type"] == "clash")
	t.check(clashed, "clash 이벤트 발생")


func test_cooldown_blocks_recast() -> void:
	var sim := _duel(200.0)
	_cast(sim, 1, Tuning.Spell.FIREBALL, Vector2(0, 0))
	sim.step(DT)
	_cast(sim, 1, Tuning.Spell.FIREBALL, Vector2(0, 0))
	sim.step(DT)
	t.check(sim.projectiles.size() == 1, "쿨다운 중에는 다시 쏠 수 없음")
	_run(sim, 0.1)
	t.check(sim.projectiles.size() == 1, "같은 요청이 쿨다운 후 저절로 나가면 안 됨")


func test_unowned_spell_cannot_cast() -> void:
	var sim := _duel()
	_cast(sim, 1, Tuning.Spell.HOMING, _player(sim, 2).position)
	_run(sim, 0.5)
	t.check(sim.projectiles.is_empty(), "갖고 있지 않은 스킬은 못 씀")


func test_snapshot_lerp_skips_warp() -> void:
	var a := {"t": 1, "ph": 0, "p": {1: {"pos": Vector2(0, 0), "f": 0.0, "w": 1}}}
	var b := {"t": 3, "ph": 0, "p": {1: {"pos": Vector2(100, 0), "f": 0.0, "w": 1}}}
	var mid := SnapshotBuffer.lerp_frames(a, b, 0.5)
	t.check(mid["p"][1]["pos"] == Vector2(50, 0), "보간 중간값")
	b["p"][1]["w"] = 2
	var warped := SnapshotBuffer.lerp_frames(a, b, 0.5)
	t.check(warped["p"][1]["pos"] == Vector2(100, 0), "순간이동(warp 변경)은 보간하지 않아야 함")
