extends RefCounted
## Sim(게임 규칙) 테스트.

const DT := 1.0 / Tuning.TICK_RATE

var t  ## 테스트 러너 (check 함수 제공)


# ─────────────────────────── 도우미 ───────────────────────────

func _sim(count: int) -> Sim:
	var sim := Sim.new()
	sim.crit_chance = 0.0  # 치명타는 운이라 기본 테스트에서는 끈다 (치명타 테스트에서만 켠다)
	sim.events_enabled = false  # 보급·운석도 기본 테스트에서는 끈다 (해당 테스트에서만 켠다)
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
	_player(sim, 1).reset_spells()  # 경기 시작 상태: 화염구·점멸만
	_cast(sim, 1, Tuning.Spell.HOMING, _player(sim, 2).position)
	_run(sim, 0.5)
	t.check(sim.projectiles.is_empty(), "갖고 있지 않은 스킬은 못 씀")


# ─────────────────────────── 스킬: 점멸 · 번개 · 유도탄 · 반사막 ───────────────────────────

func test_blink_teleports_up_to_range() -> void:
	var sim := _duel(200.0)
	var p := _player(sim, 1)
	var start := p.position
	var max_range := float(Tuning.SPELLS[Tuning.Spell.BLINK]["range"])
	_cast(sim, 1, Tuning.Spell.BLINK, start + Vector2(0, -40))
	sim.step(DT)
	t.check(p.position.distance_to(start + Vector2(0, -40)) < 0.5, "조준 지점이 가까우면 그 자리로")
	p.cooldowns.clear()
	var before := p.position
	_cast(sim, 1, Tuning.Spell.BLINK, before + Vector2(0, -1000))
	sim.step(DT)
	t.check(absf(before.distance_to(p.position) - max_range) < 0.5, "멀면 최대 사거리까지만 (%.1f)" % before.distance_to(p.position))


func test_lightning_hits_first_in_line() -> void:
	var sim := _sim(3)
	sim.phase = Tuning.Phase.FIGHT
	_player(sim, 1).position = Vector2(200, 180)
	_player(sim, 2).position = Vector2(260, 180)
	_player(sim, 3).position = Vector2(300, 180)
	_cast(sim, 1, Tuning.Spell.LIGHTNING, Vector2(400, 180))
	sim.step(DT)
	t.check(_player(sim, 2).hp < Tuning.PLAYER_MAX_HP, "앞에 있는 사람이 맞음")
	t.check(_player(sim, 3).hp == Tuning.PLAYER_MAX_HP, "뒤에 있는 사람은 안 맞음")
	t.check(_player(sim, 2).knock_velocity.x > 0.0, "즉시 넉백")


func test_lightning_has_short_range() -> void:
	var sim := _duel(float(Tuning.SPELLS[Tuning.Spell.LIGHTNING]["range"]) + 40.0)
	sim.phase = Tuning.Phase.FIGHT
	_cast(sim, 1, Tuning.Spell.LIGHTNING, _player(sim, 2).position)
	sim.step(DT)
	t.check(_player(sim, 2).hp == Tuning.PLAYER_MAX_HP, "사거리 밖은 안 맞음")


func test_homing_curves_to_target() -> void:
	var sim := _sim(2)
	sim.phase = Tuning.Phase.FIGHT
	_player(sim, 1).position = Vector2(200, 180)
	_player(sim, 2).position = Vector2(320, 240)  # 비스듬히 아래
	_cast(sim, 1, Tuning.Spell.HOMING, Vector2(320, 240))
	sim.step(DT)
	# 일부러 엉뚱한 방향으로 돌려놓아도 따라가야 한다
	sim.projectiles[0].velocity = Vector2.RIGHT * sim.projectiles[0].velocity.length()
	_run(sim, 3.0)
	t.check(_player(sim, 2).hp < Tuning.PLAYER_MAX_HP, "유도탄이 휘어서 맞음")


func test_reflect_returns_projectile() -> void:
	var sim := _duel(140.0)
	sim.phase = Tuning.Phase.FIGHT
	_cast(sim, 2, Tuning.Spell.REFLECT, _player(sim, 2).position)
	_cast(sim, 1, Tuning.Spell.FIREBALL, _player(sim, 2).position)
	_run(sim, 1.5)
	t.check(_player(sim, 2).hp == Tuning.PLAYER_MAX_HP, "반사막을 켠 사람은 안 맞음")
	t.check(_player(sim, 1).hp < Tuning.PLAYER_MAX_HP, "튕겨낸 화염구가 쏜 사람에게 맞음")
	t.check(_player(sim, 1).last_hitter == 2, "반사하면 반사한 사람의 공격이 됨")


func test_reflect_blocks_lightning() -> void:
	var sim := _duel(80.0)
	sim.phase = Tuning.Phase.FIGHT
	_cast(sim, 2, Tuning.Spell.REFLECT, _player(sim, 2).position)
	sim.step(DT)
	_cast(sim, 1, Tuning.Spell.LIGHTNING, _player(sim, 2).position)
	sim.step(DT)
	t.check(_player(sim, 2).hp == Tuning.PLAYER_MAX_HP, "반사막은 번개도 막음")


# ─────────────────────────── 치명타 ───────────────────────────

## 이벤트 중 첫 hit (없으면 빈 Dictionary)
func _first_hit(events: Array[Dictionary]) -> Dictionary:
	for e in events:
		if e["type"] == "hit":
			return e
	return {}


## 1번이 2번에게 spell을 쏘고, 맞은 직후 상태와 2초 뒤 밀려난 거리를 잰다
func _crit_duel(spell: int, chance: float) -> Dictionary:
	var sim := _duel(80.0 if spell == Tuning.Spell.LIGHTNING else 100.0)
	sim.phase = Tuning.Phase.FIGHT
	sim.crit_chance = chance
	var target := _player(sim, 2)
	var start := target.position
	_cast(sim, 1, spell, target.position)
	var hit := {}
	for i in Tuning.TICK_RATE * 2:
		sim.step(DT)
		hit = _first_hit(sim.take_events())
		if not hit.is_empty():
			break
	var result := {"hit": hit, "hp": target.hp, "kv": target.knock_velocity.length()}
	_run(sim, 2.0)
	result["pushed"] = target.position.x - start.x
	return result


func test_crit_hits_harder() -> void:
	for spell: int in [Tuning.Spell.FIREBALL, Tuning.Spell.LIGHTNING]:
		var label: String = Tuning.SPELLS[spell]["name"]
		var normal := _crit_duel(spell, 0.0)
		var crit := _crit_duel(spell, 1.0)
		t.check(not normal["hit"].is_empty() and not crit["hit"].is_empty(), "%s: 둘 다 맞아야 함" % label)
		if normal["hit"].is_empty() or crit["hit"].is_empty():
			continue
		t.check(normal["hit"].get("crit") == false, "%s: 일반 피격 이벤트에 crit=false" % label)
		t.check(crit["hit"].get("crit") == true, "%s: 치명타 이벤트에 crit=true" % label)
		var kv_ratio: float = crit["kv"] / normal["kv"]
		t.check(absf(kv_ratio - Tuning.CRIT_KNOCKBACK_MULT) < 0.01, "%s: 넉백 속도 ×%.1f (실제 ×%.2f)" % [label, Tuning.CRIT_KNOCKBACK_MULT, kv_ratio])
		var dmg_normal: float = Tuning.PLAYER_MAX_HP - normal["hp"]
		var dmg_crit: float = Tuning.PLAYER_MAX_HP - crit["hp"]
		t.check(absf(dmg_crit - dmg_normal * Tuning.CRIT_DAMAGE_MULT) < 0.01, "%s: 데미지 ×%.1f (%.1f → %.1f)" % [label, Tuning.CRIT_DAMAGE_MULT, dmg_normal, dmg_crit])
		t.check(absf(float(crit["hit"]["dmg"]) - dmg_crit) < 0.01, "%s: 이벤트 dmg = 실제 들어간 데미지" % label)
		t.check(crit["pushed"] > normal["pushed"] + 30.0, "%s: 치명타는 훨씬 멀리 밀림 (%.0f vs %.0f)" % [label, crit["pushed"], normal["pushed"]])


func test_reflected_projectile_can_crit() -> void:
	var sim := _duel(140.0)
	sim.phase = Tuning.Phase.FIGHT
	sim.crit_chance = 1.0
	_cast(sim, 2, Tuning.Spell.REFLECT, _player(sim, 2).position)
	_cast(sim, 1, Tuning.Spell.FIREBALL, _player(sim, 2).position)
	var hit := {}
	for i in Tuning.TICK_RATE * 2:
		sim.step(DT)
		hit = _first_hit(sim.take_events())
		if not hit.is_empty():
			break
	t.check(hit.get("id") == 1 and hit.get("by") == 2, "반사된 화염구가 쏜 사람에게 맞음")
	t.check(hit.get("crit") == true, "반사된 투사체도 맞는 순간 치명타를 굴림")


func test_crit_rate_matches_chance_with_seed() -> void:
	var counts: Array[int] = []
	var sequences: Array[String] = []
	for run in 2:
		var sim := _sim(2)
		sim.crit_chance = Tuning.CRIT_CHANCE
		sim.rng.seed = 20261205
		var crits := 0
		var sequence := ""
		for i in 2000:
			sim._hit(sim.players[2], 1, Vector2.RIGHT, 1.0, 1.0, Tuning.Spell.FIREBALL)
			var crit: bool = _first_hit(sim.take_events())["crit"]
			crits += 1 if crit else 0
			sequence += "X" if crit else "."
		counts.append(crits)
		sequences.append(sequence)
	var rate := counts[0] / 2000.0
	t.check(absf(rate - Tuning.CRIT_CHANCE) < 0.03, "치명타 비율 ≈ CRIT_CHANCE (%.0f%%, 실제 %.1f%%)" % [Tuning.CRIT_CHANCE * 100.0, rate * 100.0])
	t.check(sequences[0] == sequences[1], "같은 seed면 같은 순서로 터짐 (테스트 재현 가능)")
	var never := _sim(2)
	for i in 200:
		never._hit(never.players[2], 1, Vector2.RIGHT, 1.0, 1.0, Tuning.Spell.FIREBALL)
	t.check(not never.take_events().any(func(e: Dictionary) -> bool: return e["crit"]), "crit_chance = 0이면 절대 안 터짐")


# ─────────────────────────── 용암 · 사망 · 축소 ───────────────────────────

func test_lava_damage_only_in_fight() -> void:
	var sim := _sim(2)
	var p := _player(sim, 1)
	p.position = Tuning.ARENA_CENTER + Vector2(Tuning.ARENA_RADIUS + 20.0, 0)
	_run(sim, 1.0)
	t.check(p.in_lava, "발판 밖이면 용암 위")
	t.check(p.hp == Tuning.PLAYER_MAX_HP, "대기실 용암은 데미지 없음")
	sim.phase = Tuning.Phase.FIGHT
	_run(sim, 1.0)
	t.check(absf(p.hp - (Tuning.PLAYER_MAX_HP - Tuning.LAVA_DPS)) < 0.5, "전투 중 용암은 초당 LAVA_DPS (체력 %.1f)" % p.hp)


func test_death_gives_kill_credit() -> void:
	var sim := _sim(3)
	sim.phase = Tuning.Phase.FIGHT
	var victim := _player(sim, 2)
	victim.last_hitter = 1
	victim.hp = 1.0
	victim.position = Tuning.ARENA_CENTER + Vector2(Tuning.ARENA_RADIUS + 20.0, 0)
	_run(sim, 0.5)
	t.check(not victim.alive, "체력 0이면 사망")
	t.check(victim.death_order == 0, "첫 번째 사망자")
	t.check(_player(sim, 1).gold == Tuning.GOLD_KILL, "마지막으로 맞힌 사람이 처치 골드 (%d)" % _player(sim, 1).gold)
	t.check(sim.phase == Tuning.Phase.FIGHT, "3명 중 1명 죽으면 라운드 계속")


func test_arena_shrinks_with_warning() -> void:
	var sim := _sim(2)
	sim.phase = Tuning.Phase.FIGHT
	# 가장자리에 있으면 용암에 빠져 라운드가 끝나버리니 가운데에 세워둔다
	_player(sim, 1).position = Tuning.ARENA_CENTER - Vector2(10, 0)
	_player(sim, 2).position = Tuning.ARENA_CENTER + Vector2(10, 0)
	_run(sim, Tuning.SHRINK_INTERVAL - Tuning.SHRINK_WARNING + 0.1)
	t.check(sim.arena_warning(), "축소 직전에는 경고")
	_run(sim, Tuning.SHRINK_WARNING + 2.0)
	t.check(is_equal_approx(sim.arena_radius, Tuning.ARENA_RADIUS - Tuning.SHRINK_STEP), "한 번 축소 (반지름 %.1f)" % sim.arena_radius)
	_run(sim, Tuning.SHRINK_INTERVAL * 20.0)
	t.check(is_equal_approx(sim.arena_radius, Tuning.ARENA_MIN_RADIUS), "최소 반지름 아래로는 안 줄어듦")
	t.check(not sim.arena_warning(), "최소 반지름이면 경고 없음")


# ─────────────────────────── 라운드 흐름 ───────────────────────────

## 전투 중인 Sim에서 id를 용암에 빠뜨려 죽인다
func _kill(sim: Sim, id: int, by: int) -> void:
	var p := _player(sim, id)
	p.last_hitter = by
	p.hp = 0.5
	p.position = Tuning.ARENA_CENTER + Vector2(Tuning.ARENA_RADIUS + 30.0, 0)
	_run(sim, 0.2)


func test_start_needs_two_players() -> void:
	var sim := _sim(1)
	t.check(not sim.start_match(), "1명이면 시작 불가")
	sim.add_player(2, "P2", Tuning.Platform.PC)
	t.check(sim.start_match(), "2명이면 시작")
	t.check(sim.phase == Tuning.Phase.COUNTDOWN and sim.round_number == 1, "카운트다운, 1라운드")
	t.check(_player(sim, 1).spells.size() == Tuning.STARTING_SPELLS.size(), "경기 시작 시 기본 스킬만")


func test_countdown_freezes_players() -> void:
	var sim := _sim(2)
	sim.start_match()
	var p := _player(sim, 1)
	var start := p.position
	_input(sim, 1).move_dir = Vector2.RIGHT
	_run(sim, Tuning.COUNTDOWN_TIME - 0.2)
	t.check(p.position == start, "카운트다운 중에는 못 움직임")
	_run(sim, 0.5)
	t.check(sim.phase == Tuning.Phase.FIGHT, "카운트다운 후 전투")
	t.check(p.position.x > start.x, "전투가 시작되면 움직임")


func test_full_round_and_match_flow() -> void:
	var sim := _sim(2)
	sim.start_match()
	for round_index in Tuning.WIN_ROUNDS:
		_run(sim, Tuning.COUNTDOWN_TIME + 0.1)
		t.check(sim.phase == Tuning.Phase.FIGHT, "%d라운드 전투" % (round_index + 1))
		_kill(sim, 2, 1)
		t.check(sim.phase == Tuning.Phase.ROUND_END and sim.round_winner == 1, "마지막 생존자가 라운드 승리")
		t.check(_player(sim, 1).score == round_index + 1, "점수 +1")
		_run(sim, Tuning.ROUND_END_TIME + 0.1)
		if round_index < Tuning.WIN_ROUNDS - 1:
			t.check(sim.phase == Tuning.Phase.SHOP, "라운드 사이에는 상점")
			_run(sim, Tuning.SHOP_TIME + 0.1)
			t.check(sim.phase == Tuning.Phase.COUNTDOWN and sim.round_number == round_index + 2, "다음 라운드")
			t.check(_player(sim, 2).alive and _player(sim, 2).hp == Tuning.PLAYER_MAX_HP, "새 라운드엔 부활")
	t.check(sim.phase == Tuning.Phase.MATCH_END and sim.match_winner == 1, "%d승이면 경기 종료" % Tuning.WIN_ROUNDS)
	var gold_round1 := Tuning.GOLD_ROUND + Tuning.GOLD_PER_PLACE + Tuning.GOLD_KILL
	var start_gold := int(Tuning.job(Tuning.Job.APPRENTICE)["gold"])   # 기본 직업(견습)의 시작 골드
	t.check(_player(sim, 1).gold == start_gold + gold_round1 * Tuning.WIN_ROUNDS, "승자 골드 (%d)" % _player(sim, 1).gold)
	# 패자: 참가 보상 + 따라잡기 보너스 (1점, 2점, 3점 뒤진 채로 라운드가 끝남 → ×(1+2+3))
	var comeback := Tuning.GOLD_COMEBACK * (Tuning.WIN_ROUNDS * (Tuning.WIN_ROUNDS + 1) / 2)
	t.check(_player(sim, 2).gold == start_gold + Tuning.GOLD_ROUND * Tuning.WIN_ROUNDS + comeback, "패자 골드 (%d)" % _player(sim, 2).gold)
	_run(sim, Tuning.MATCH_END_TIME + 0.1)
	t.check(sim.phase == Tuning.Phase.WARMUP, "경기가 끝나면 대기실로")


func test_draw_when_everyone_dies() -> void:
	var sim := _sim(2)
	sim.phase = Tuning.Phase.FIGHT
	for id in [1, 2]:
		_player(sim, id).hp = 0.0
	sim.step(DT)
	t.check(sim.phase == Tuning.Phase.ROUND_END and sim.round_winner == 0, "동시에 모두 죽으면 무승부")


func test_leaving_mid_match_returns_to_warmup() -> void:
	var sim := _sim(2)
	sim.start_match()
	sim.remove_player(2)
	t.check(sim.phase == Tuning.Phase.WARMUP, "혼자 남으면 대기실로")


func test_join_mid_match_spectates() -> void:
	var sim := _sim(2)
	sim.start_match()
	var late := sim.add_player(3, "Late", Tuning.Platform.PC)
	t.check(not late.alive, "경기 중 들어오면 다음 라운드까지 관전")


# ─────────────────────────── 상점 ───────────────────────────

func test_shop_buy_and_upgrade() -> void:
	var sim := _sim(2)
	sim.start_match()
	var p := _player(sim, 1)
	p.gold = 100
	t.check(not sim.buy(1, Tuning.Spell.LIGHTNING), "상점 단계가 아니면 못 삼")
	sim.phase = Tuning.Phase.SHOP
	var cost := Tuning.spell_price(Tuning.Spell.LIGHTNING, 0)
	t.check(sim.buy(1, Tuning.Spell.LIGHTNING), "구매")
	t.check(p.spells.get(Tuning.Spell.LIGHTNING) == 1 and p.gold == 100 - cost, "1레벨 + 골드 차감")
	var up := Tuning.spell_price(Tuning.Spell.LIGHTNING, 1)
	t.check(sim.buy(1, Tuning.Spell.LIGHTNING), "강화")
	t.check(p.spells[Tuning.Spell.LIGHTNING] == 2 and p.gold == 100 - cost - up, "2레벨 + 강화 비용")
	sim.buy(1, Tuning.Spell.LIGHTNING)
	t.check(not sim.buy(1, Tuning.Spell.LIGHTNING), "최대 레벨 이상은 불가")
	p.gold = 0
	t.check(not sim.buy(1, Tuning.Spell.HOMING), "골드가 부족하면 불가")


func test_upgrade_makes_spell_stronger() -> void:
	var weak := _duel()
	var strong := _duel()
	strong.players[1].spells[Tuning.Spell.FIREBALL] = Tuning.MAX_SPELL_LEVEL
	for sim: Sim in [weak, strong]:
		_cast(sim, 1, Tuning.Spell.FIREBALL, _player(sim, 2).position)
		_run(sim, 1.5)
	t.check(_player(strong, 2).position.x > _player(weak, 2).position.x + 10.0, "강화하면 넉백이 세짐")
	t.check(Tuning.spell_cooldown(Tuning.Spell.FIREBALL, 3) < Tuning.spell_cooldown(Tuning.Spell.FIREBALL, 1), "강화하면 쿨다운 감소")


# ─────────────────────────── 클라이언트 예측 ───────────────────────────

## 지연 LAT틱인 가짜 네트워크로 호스트(Sim)와 클라이언트 예측(OwnPredictor)을 같이 돌린다.
## script: func(tick) -> PlayerInput 변경, hit_tick에 넉백을 준다
func _run_prediction(latency: int, ticks: int, steer: Callable, hit_tick: int = -1) -> Dictionary:
	var sim := _sim(2)
	sim.players[1].position = Tuning.ARENA_CENTER
	sim.players[2].position = Tuning.ARENA_CENTER + Vector2(0, 100)
	var pred := OwnPredictor.new()
	pred.reconcile(sim.snapshot()["p"][1])
	var local := PlayerInput.new()
	var to_server: Array = []
	var to_client: Array = []
	var predicted := {}   # seq → 예측 위치
	var server_at := {}   # seq → 호스트가 그 입력을 처음 반영한 직후 위치
	var max_jump := 0.0
	var last_render := pred.render_position(0.0)
	for tick in ticks:
		local.seq += 1
		steer.call(tick, local)
		pred.tick(local, true)
		predicted[local.seq] = pred.render_position(0.0)
		to_server.append([tick + latency, local.copy()])
		var newest := -1
		while not to_server.is_empty() and to_server[0][0] <= tick:
			var inp: PlayerInput = to_server.pop_front()[1]
			sim.set_input(1, inp)
			newest = inp.seq
		if tick == hit_tick:
			sim._hit(sim.players[1], 2, Vector2.UP, 0.0, 180.0, Tuning.Spell.FIREBALL)
		sim.step(DT)
		if newest >= 0 and not server_at.has(newest):
			server_at[newest] = sim.players[1].position
		to_client.append([tick + latency, sim.snapshot()["p"][1].duplicate()])
		while not to_client.is_empty() and to_client[0][0] <= tick:
			pred.reconcile(to_client.pop_front()[1])
		var render := pred.render_position(DT)
		max_jump = maxf(max_jump, render.distance_to(last_render))
		last_render = render
	return {"sim": sim, "pred": pred, "predicted": predicted, "server_at": server_at, "max_jump": max_jump}


func test_prediction_matches_server_when_walking() -> void:
	var r := _run_prediction(4, 300, func(tick: int, inp: PlayerInput) -> void:
		inp.move_dir = Vector2.RIGHT if tick < 60 else (Vector2.DOWN if tick < 120 else Vector2.ZERO))
	var worst := 0.0
	for seq: int in r["server_at"]:
		if r["predicted"].has(seq):
			worst = maxf(worst, (r["predicted"][seq] as Vector2).distance_to(r["server_at"][seq]))
	t.check(worst < 0.5, "걷는 동안 예측 위치 = 호스트가 같은 입력을 반영한 위치 (최대 오차 %.2f)" % worst)
	var final_gap: float = (r["pred"] as OwnPredictor).render_position(1.0).distance_to(r["sim"].players[1].position)
	t.check(final_gap < 0.5, "멈춘 뒤 최종 위치 일치 (차이 %.2f)" % final_gap)


func test_prediction_catches_up_with_knockback() -> void:
	var r := _run_prediction(4, 300, func(_tick: int, inp: PlayerInput) -> void:
		inp.move_dir = Vector2.ZERO, 50)
	var final_gap: float = (r["pred"] as OwnPredictor).render_position(1.0).distance_to(r["sim"].players[1].position)
	t.check(final_gap < 0.5, "넉백을 받아도 결국 호스트 위치로 (차이 %.2f)" % final_gap)
	t.check(r["max_jump"] < 12.0, "보정할 때 화면이 크게 튀지 않음 (한 프레임 최대 %.1f픽셀)" % r["max_jump"])


## 폰·와이파이처럼 입력이 고르게 안 오고 두세 개씩 몰려 도착해도, 걷는 동안 내 화면 위치가 뒤로 당겨지지 않아야 한다
func test_prediction_no_pullback_with_bursty_input() -> void:
	var sim := _sim(2)
	sim.players[1].position = Tuning.ARENA_CENTER + Vector2(-100, 0)
	sim.players[2].position = Tuning.ARENA_CENTER + Vector2(0, 100)
	var pred := OwnPredictor.new()
	pred.reconcile(sim.snapshot()["p"][1])
	var local := PlayerInput.new()
	var to_server: Array = []   # [도착 틱, 입력]
	var to_client: Array = []
	var backward := 0
	var last_x := pred.render_position(0.0).x
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var arrive := 0
	for tick in 240:
		local.seq += 1
		local.move_dir = Vector2.RIGHT
		pred.tick(local, true)
		# 지연이 4~7틱 사이로 들쭉날쭉 (순서는 유지) → 어떤 틱엔 안 오고 어떤 틱엔 몰려 온다
		arrive = maxi(arrive, tick + 4 + rng.randi_range(0, 3))
		to_server.append([arrive, local.copy()])
		while not to_server.is_empty() and to_server[0][0] <= tick:
			sim.queue_input(1, to_server.pop_front()[1])
		sim.step(DT)
		to_client.append([tick + 4, sim.snapshot()["p"][1].duplicate()])
		while not to_client.is_empty() and to_client[0][0] <= tick:
			pred.reconcile(to_client.pop_front()[1])
		var x := pred.render_position(DT).x
		if tick > 20 and x < last_x - 0.01:
			backward += 1
		last_x = x
	t.check(backward == 0, "입력이 몰려 와도 걷는 동안 화면 위치가 뒤로 가지 않음 (뒤로 간 틱 %d)" % backward)


func test_snapshot_lerp_skips_warp() -> void:
	var a := {"t": 1, "ph": 0, "p": {1: {"pos": Vector2(0, 0), "f": 0.0, "w": 1}}}
	var b := {"t": 3, "ph": 0, "p": {1: {"pos": Vector2(100, 0), "f": 0.0, "w": 1}}}
	var mid := SnapshotBuffer.lerp_frames(a, b, 0.5)
	t.check(mid["p"][1]["pos"] == Vector2(50, 0), "보간 중간값")
	b["p"][1]["w"] = 2
	var warped := SnapshotBuffer.lerp_frames(a, b, 0.5)
	t.check(warped["p"][1]["pos"] == Vector2(100, 0), "순간이동(warp 변경)은 보간하지 않아야 함")


# ─────────────────────────── 봇 난이도 ───────────────────────────

## 봇끼리 경기 한 판 (끝날 때까지). 이긴 쪽 id를 돌려준다
func _bot_match(levels: Dictionary, seed_value: int) -> int:
	var sim := _sim(levels.size())
	sim.rng.seed = seed_value
	var brains := {}
	var inputs := {}
	for id: int in levels:
		brains[id] = BotBrain.new(seed_value * 10 + id, levels[id])
		inputs[id] = _input(sim, id)
	sim.start_match()
	var was_shop := false
	for tick in 60 * 60 * 6:   # 최대 6분
		var frame := sim.snapshot()
		var roster := sim.roster()
		for id: int in brains:
			brains[id].think(frame, id, roster, inputs[id], DT)
			inputs[id].seq += 1
		sim.step(DT)
		var shop := sim.phase == Tuning.Phase.SHOP
		if shop and not was_shop:
			for id: int in brains:
				var p := _player(sim, id)
				var spell: int = brains[id].choose_purchase(p.spells, p.gold)
				if spell >= 0:
					sim.buy(id, spell)
		was_shop = shop
		if sim.match_winner != 0:
			return sim.match_winner
	return 0


func test_bot_difficulty_matters() -> void:
	var hard_wins := 0
	var games := 6
	for g in games:
		# 자리(스폰 위치) 영향을 없애려고 번갈아 배치
		var hard_id := 1 if g % 2 == 0 else 2
		var easy_id := 3 - hard_id
		var winner := _bot_match({hard_id: BotBrain.Level.HARD, easy_id: BotBrain.Level.EASY}, 100 + g)
		if winner == hard_id:
			hard_wins += 1
	t.check(hard_wins >= 5, "어려움 봇이 쉬움 봇을 거의 다 이긴다 (%d/%d승)" % [hard_wins, games])


# ─────────────────────────── 모바일 조준 보정 ───────────────────────────

func test_aim_assist() -> void:
	var me := Vector2(100, 100)
	var max_a := deg_to_rad(12.0)
	# 오른쪽으로 끌었는데 적이 오른쪽 8° 아래 → 적 쪽으로
	var enemy := me + Vector2.from_angle(deg_to_rad(8.0)) * 150.0
	var d := TouchControls.assist_direction(me, Vector2.RIGHT, [enemy], max_a, 300.0)
	t.check(absf(d.angle_to(enemy - me)) < 0.001, "12° 안의 적 쪽으로 조준이 맞춰짐")
	# 20° 벗어나 있으면 그대로
	var far_angle := me + Vector2.from_angle(deg_to_rad(20.0)) * 150.0
	t.check(TouchControls.assist_direction(me, Vector2.RIGHT, [far_angle], max_a, 300.0) == Vector2.RIGHT, "각도 밖의 적은 무시")
	# 사거리 밖이면 그대로
	var far_away := me + Vector2.RIGHT * 500.0
	t.check(TouchControls.assist_direction(me, Vector2.from_angle(0.05), [far_away], max_a, 300.0) == Vector2.from_angle(0.05), "사거리 밖의 적은 무시")
	# 둘 중 각도가 더 가까운 적
	var a := me + Vector2.from_angle(deg_to_rad(10.0)) * 100.0
	var b := me + Vector2.from_angle(deg_to_rad(-3.0)) * 200.0
	var pick := TouchControls.assist_direction(me, Vector2.RIGHT, [a, b], max_a, 300.0)
	t.check(absf(pick.angle_to(b - me)) < 0.001, "더 가까운 각도의 적을 고름")


# ─────────────────────────── 슬롯 제한 · 강화 갈래 ───────────────────────────

func _shop_sim() -> Sim:
	var sim := _sim(2)
	sim.start_match()
	sim.phase = Tuning.Phase.SHOP
	_player(sim, 1).gold = 999
	return sim


func test_spell_slot_limit() -> void:
	var sim := _shop_sim()
	t.check(sim.buy(1, Tuning.Spell.LIGHTNING), "3번째 스킬 구매")
	t.check(sim.buy(1, Tuning.Spell.HOMING), "4번째 스킬 구매 (슬롯 가득)")
	t.check(not sim.buy(1, Tuning.Spell.REFLECT), "5번째는 못 산다 (슬롯 4개)")
	t.check(sim.buy(1, Tuning.Spell.LIGHTNING), "가진 스킬 강화는 된다")


func test_upgrade_branches() -> void:
	var sim := _shop_sim()
	var p := _player(sim, 1)
	t.check(sim.buy(1, Tuning.Spell.FIREBALL, 1), "화염구 2레벨 = 큰 화염구")
	t.check(int(p.branches[Tuning.Spell.FIREBALL]) == 1, "갈래 기록")
	t.check(sim.buy(1, Tuning.Spell.FIREBALL, 2), "3레벨 강화")
	t.check(int(p.branches[Tuning.Spell.FIREBALL]) == 1, "3레벨은 갈래가 안 바뀜 (2를 보내도)")
	t.check(sim.buy(1, Tuning.Spell.BLINK, 2), "점멸 2레벨 = 잦은 점멸")
	# 수치: 큰 화염구는 더 크고 세고 느리다 / 잦은 점멸은 쿨다운이 짧다
	var big_r := Tuning.spell_stat(Tuning.Spell.FIREBALL, "radius", 2, 1)
	var base_r := Tuning.spell_stat(Tuning.Spell.FIREBALL, "radius", 2, 0)
	t.check(is_equal_approx(big_r, base_r * 1.6), "큰 화염구 반지름 ×1.6")
	t.check(Tuning.spell_stat(Tuning.Spell.FIREBALL, "speed", 2, 1) < Tuning.spell_stat(Tuning.Spell.FIREBALL, "speed", 2, 2), "큰 화염구가 빠른 화염구보다 느림")
	t.check(Tuning.spell_cooldown(Tuning.Spell.BLINK, 2, 2) < Tuning.spell_cooldown(Tuning.Spell.BLINK, 2, 1), "잦은 점멸 쿨다운이 더 짧음")
	# 실제로 쏜 투사체에도 반영된다
	sim.phase = Tuning.Phase.FIGHT
	var input := _input(sim, 1)
	input.cast_spell = Tuning.Spell.FIREBALL
	input.cast_aim = p.position + Vector2(100, 0)
	input.cast_seq = 1
	sim.step(DT)
	var proj: Projectile = sim.projectiles.back()
	t.check(is_equal_approx(proj.radius, Tuning.spell_stat(Tuning.Spell.FIREBALL, "radius", 3, 1)), "발사된 큰 화염구 반지름 반영")


# ─────────────────────────── 따라잡기 골드 ───────────────────────────

func test_comeback_gold() -> void:
	var sim := _sim(2)
	sim.start_match()
	sim.phase = Tuning.Phase.FIGHT
	_player(sim, 1).score = 2      # 1번이 2점 앞서 있다
	_player(sim, 1).gold = 0
	_player(sim, 2).gold = 0
	_player(sim, 2).alive = false   # 2번이 이번 라운드에서 짐 (1번 3점 → 경기 끝나지 않게 WIN_ROUNDS 확인)
	_player(sim, 2).death_order = 0
	sim._deaths = 1
	sim._check_round_end()
	var g1 := _player(sim, 1).gold
	var g2 := _player(sim, 2).gold
	# 1번: 참가 10 + 생존 순위 3 = 13 / 2번: 참가 10 + 따라잡기 (3-0)×4 = 22
	t.check(g1 == Tuning.GOLD_ROUND + Tuning.GOLD_PER_PLACE, "앞선 사람은 따라잡기 보너스 없음 (%dG)" % g1)
	t.check(g2 == Tuning.GOLD_ROUND + Tuning.GOLD_COMEBACK * 3, "3점 뒤진 사람은 +%dG (%dG)" % [Tuning.GOLD_COMEBACK * 3, g2])


# ─────────────────────────── 맵 변형 · 보급 · 운석 (M10) ───────────────────────────

func _arena_sim(kind: int) -> Sim:
	var sim := _sim(2)
	sim.forced_arena = kind
	sim.start_match()
	sim.phase = Tuning.Phase.FIGHT
	_player(sim, 1).position = Tuning.ARENA_CENTER
	_player(sim, 2).position = Tuning.ARENA_CENTER + Vector2(0, 90)
	return sim


## 오른쪽으로 0.1초 걸었을 때 걷는 속도
func _speed_after(sim: Sim, seconds: float) -> float:
	var input := _input(sim, 1)
	input.move_dir = Vector2.RIGHT
	_run(sim, seconds)
	return _player(sim, 1).walk_velocity.length()


func test_ice_slides() -> void:
	var normal := _arena_sim(Tuning.Arena.NORMAL)
	var ice := _arena_sim(Tuning.Arena.ICE)
	t.check(ice.arena_kind == Tuning.Arena.ICE and Terrain.is_ice(_player(ice, 1).terrain), "빙판 라운드")
	t.check(is_equal_approx(_speed_after(normal, 0.1), Tuning.PLAYER_SPEED), "기본: 바로 최고 속도")
	t.check(_speed_after(ice, 0.1) < Tuning.PLAYER_SPEED * 0.5, "빙판: 출발이 느리다 (미끄러짐)")
	# 손을 떼도 한동안 미끄러진다
	_run(ice, 1.0)
	_input(ice, 1).move_dir = Vector2.ZERO
	var before := _player(ice, 1).position
	_run(ice, 0.2)
	t.check(_player(ice, 1).position.distance_to(before) > 5.0, "빙판: 손을 떼도 미끄러져 간다")
	# 같은 넉백에 더 멀리 밀린다
	var a := _arena_sim(Tuning.Arena.NORMAL)
	var b := _arena_sim(Tuning.Arena.ICE)
	for sim: Sim in [a, b]:
		_player(sim, 1).knock(Vector2.RIGHT, 185.0)
		_run(sim, 2.0)
	var d_normal := _player(a, 1).position.x - Tuning.ARENA_CENTER.x
	var d_ice := _player(b, 1).position.x - Tuning.ARENA_CENTER.x
	t.check(d_ice > d_normal * 1.8, "빙판: 넉백 거리 %.0f → %.0f" % [d_normal, d_ice])


func test_abyss_instant_fall() -> void:
	var sim := _arena_sim(Tuning.Arena.ABYSS)
	var p := _player(sim, 1)
	p.position = Tuning.ARENA_CENTER + Vector2(Tuning.ARENA_RADIUS + 3.0, 0)
	sim.take_events()
	sim.step(DT)
	t.check(not p.alive, "낭떠러지: 발판 밖으로 나가면 바로 탈락")
	var falls := sim.take_events().filter(func(e: Dictionary) -> bool: return e["type"] == "death" and e.get("fall", false))
	t.check(falls.size() == 1, "탈락 이벤트에 fall 표시 (떨어지는 연출용)")
	# 용암 맵은 바로 죽지 않는다
	var lava := _arena_sim(Tuning.Arena.NORMAL)
	_player(lava, 1).position = Tuning.ARENA_CENTER + Vector2(Tuning.ARENA_RADIUS + 3.0, 0)
	lava.step(DT)
	t.check(_player(lava, 1).alive, "용암 맵은 잠깐 버틸 수 있다")


func test_slime_sticks_and_slows() -> void:
	var sim := _arena_sim(Tuning.Arena.SLIME)
	var pools: Array = sim.terrain["pools"]
	t.check(pools.size() == Tuning.SLIME_POOLS, "끈적이 웅덩이 %d개" % pools.size())
	var pool: Vector3 = pools[0]
	var p := _player(sim, 1)
	var center := Vector2(pool.x, pool.y)
	p.position = center - Vector2(pool.z + 2.0, 0)   # 웅덩이 바로 왼쪽
	var input := _input(sim, 1)
	input.move_dir = Vector2.RIGHT
	_run(sim, 0.1)   # 들어간다
	t.check(p.in_slime and p.stuck_time > 0.0, "들어서는 순간 붙음")
	var stuck_at := p.position
	_run(sim, Tuning.SLIME_STICK * 0.6)
	t.check(p.position.distance_to(stuck_at) < 1.0, "붙어 있는 동안 못 걷는다")
	_run(sim, Tuning.SLIME_STICK)
	t.check(is_equal_approx(p.walk_velocity.length(), Tuning.PLAYER_SPEED * Tuning.SLIME_SLOW), "웅덩이 안에서는 느리다")
	# 웅덩이 안에서는 덜 밀린다
	var out := _arena_sim(Tuning.Arena.NORMAL)
	var q := _player(out, 1)
	p.position = center
	p.knock_velocity = Vector2.ZERO
	input.move_dir = Vector2.ZERO
	var from_in := p.position
	p.knock(Vector2.UP, 150.0)
	q.knock(Vector2.UP, 150.0)
	var from_out := q.position
	_run(sim, 1.0)
	_run(out, 1.0)
	t.check(p.position.distance_to(from_in) < q.position.distance_to(from_out) * 0.6, "웅덩이 안에서는 넉백이 빨리 멎는다")


func test_arena_rotates_each_round() -> void:
	var sim := _sim(2)
	sim.rng.seed = 3
	sim.start_match()
	var kinds := [sim.arena_kind]
	for i in 6:
		sim._begin_round()
		kinds.append(sim.arena_kind)
	t.check(kinds[0] == Tuning.Arena.NORMAL, "1라운드는 기본 맵")
	var repeats := 0
	for i in range(1, kinds.size()):
		if kinds[i] == kinds[i - 1]:
			repeats += 1
	t.check(repeats == 0, "같은 맵이 연달아 안 나옴 %s" % str(kinds))
	t.check(kinds.size() > 3 and Array(kinds).filter(func(k: int) -> bool: return k != Tuning.Arena.NORMAL).size() >= 3, "여러 맵이 나온다")


func test_supply_drop_and_buffs() -> void:
	var sim := _arena_sim(Tuning.Arena.NORMAL)
	sim.events_enabled = true
	_run(sim, Tuning.SUPPLY_FIRST + 0.05)
	t.check(sim.pickups.size() == 1 and sim.pickups[0]["fall"] > 0.0, "보급 예고 (그림자)")
	var pk: Dictionary = sim.pickups[0]
	pk["kind"] = Tuning.Buff.GIANT   # 내용은 무작위라 (황금 상자 같은 즉시 효과는 buff가 안 남음) 초인으로 고정
	_player(sim, 1).position = pk["pos"]
	_run(sim, 0.5)
	t.check(sim.pickups.size() == 1, "떨어지기 전에는 못 줍는다")
	_run(sim, Tuning.SUPPLY_FALL)
	t.check(sim.pickups.is_empty() and _player(sim, 1).buff == int(pk["kind"]), "떨어진 상자를 주우면 강화 (%s)" % Tuning.BUFF_NAMES[int(pk["kind"])])
	# 초인: 더 세게 밀고 덜 밀린다
	var a := _arena_sim(Tuning.Arena.NORMAL)
	_player(a, 1).buff = Tuning.Buff.GIANT
	_player(a, 1).buff_time = 5.0
	a._hit(_player(a, 2), 1, Vector2.RIGHT, 0.0, 100.0, Tuning.Spell.FIREBALL)
	t.check(is_equal_approx(_player(a, 2).knock_velocity.x, 100.0 * Tuning.GIANT_DEAL), "초인이 때리면 넉백 ×%.1f" % Tuning.GIANT_DEAL)
	_player(a, 1).knock(Vector2.RIGHT, 100.0)
	t.check(is_equal_approx(_player(a, 1).knock_velocity.x, 100.0 * Tuning.GIANT_TAKE), "초인은 넉백을 덜 받음")
	# 신속: 빠르게 걷는다
	var h := _arena_sim(Tuning.Arena.NORMAL)
	_player(h, 1).buff = Tuning.Buff.HASTE
	_player(h, 1).buff_time = 5.0
	t.check(is_equal_approx(_speed_after(h, 0.1), Tuning.PLAYER_SPEED * Tuning.HASTE_SPEED), "신속: 걷기 ×%.2f" % Tuning.HASTE_SPEED)
	# 시간이 지나면 풀린다
	_run(h, Tuning.BUFF_TIME)
	t.check(_player(h, 1).buff == Tuning.Buff.NONE, "강화는 시간이 지나면 끝")


func test_meteor_shower() -> void:
	var sim := _arena_sim(Tuning.Arena.NORMAL)
	sim.events_enabled = true
	sim.fight_time = Tuning.METEOR_START - 0.05
	_player(sim, 1).hp = 100.0
	_run(sim, 0.1)
	t.check(sim.meteors.size() == Tuning.METEOR_COUNT, "운석 예고 %d개" % sim.meteors.size())
	# 내 바로 옆에 운석을 하나 떨어뜨려 본다
	sim.meteors.clear()
	var p := _player(sim, 1)
	sim.meteors.append({"id": 999, "pos": p.position + Vector2(-8, 0), "t": 0.05})
	sim._meteor_timer = 99.0
	sim.take_events()
	_run(sim, 0.1)
	t.check(p.knock_velocity.x > 100.0, "운석 폭발이 바깥으로 밀쳐 냄 (%.0f)" % p.knock_velocity.x)
	t.check(sim.take_events().any(func(e: Dictionary) -> bool: return e["type"] == "meteor"), "meteor 이벤트")
	# 반사막이 있으면 막는다
	var q := _player(sim, 2)
	q.shield_time = 2.0
	q.knock_velocity = Vector2.ZERO
	sim.meteors.append({"id": 1000, "pos": q.position + Vector2(-8, 0), "t": 0.05})
	_run(sim, 0.1)
	t.check(q.knock_velocity == Vector2.ZERO, "반사막·보호막은 운석을 막는다")


func test_prediction_on_ice() -> void:
	# 빙판에서도 참가자 예측이 호스트와 같다 (걷는 속도가 서서히 바뀌는 상태까지 맞춰야 함)
	var sim := _sim(2)
	sim.forced_arena = Tuning.Arena.ICE
	sim._set_arena(Tuning.Arena.ICE)
	sim.players[1].position = Tuning.ARENA_CENTER
	sim.players[2].position = Tuning.ARENA_CENTER + Vector2(0, 100)
	var pred := OwnPredictor.new()
	pred.set_terrain(sim.terrain)
	pred.reconcile(sim.snapshot()["p"][1])
	var local := PlayerInput.new()
	var to_server: Array = []
	var to_client: Array = []
	var predicted := {}
	var server_at := {}
	for tick in 240:
		local.seq += 1
		local.move_dir = Vector2.RIGHT if tick < 80 else (Vector2.DOWN if tick < 160 else Vector2.ZERO)
		pred.tick(local, true)
		predicted[local.seq] = pred.render_position(0.0)
		to_server.append([tick + 4, local.copy()])
		var newest := -1
		while not to_server.is_empty() and to_server[0][0] <= tick:
			var inp: PlayerInput = to_server.pop_front()[1]
			sim.queue_input(1, inp)
			newest = inp.seq
		sim.step(DT)
		if newest >= 0:
			server_at[newest] = sim.players[1].position
		to_client.append([tick + 4, sim.snapshot()["p"][1].duplicate()])
		while not to_client.is_empty() and to_client[0][0] <= tick:
			pred.reconcile(to_client.pop_front()[1])
	var worst := 0.0
	for seq: int in server_at:
		if predicted.has(seq):
			worst = maxf(worst, (predicted[seq] as Vector2).distance_to(server_at[seq]))
	t.check(worst < 1.0, "빙판 예측 = 호스트 (최대 오차 %.2f)" % worst)


# ─────────────────────────── 신비 상자 아이템 (M11) ───────────────────────────

func _buffed(kind: int) -> Sim:
	var sim := _arena_sim(Tuning.Arena.NORMAL)
	sim._give_buff(_player(sim, 1), kind)
	return sim


func test_mystery_box_weights() -> void:
	var sim := _sim(2)
	sim.rng.seed = 11
	var seen := {}
	for i in 600:
		seen[sim._random_buff()] = true
	t.check(seen.size() == Tuning.BUFF_WEIGHTS.size(), "상자에서 모든 종류가 나온다 (%d/%d)" % [seen.size(), Tuning.BUFF_WEIGHTS.size()])


func test_clones_follow_and_fire() -> void:
	var sim := _buffed(Tuning.Buff.CLONES)
	t.check(sim.clones.size() == Tuning.CLONE_COUNT, "분신 %d개" % sim.clones.size())
	var p := _player(sim, 1)
	var input := _input(sim, 1)
	input.move_dir = Vector2.RIGHT
	_run(sim, 1.0)
	var c0: Dictionary = sim.clones[0]
	t.check((c0["pos"] as Vector2).distance_to(p.position + c0["off"]) < 3.0, "분신이 나를 따라 움직인다")
	input.move_dir = Vector2.ZERO
	input.cast_spell = Tuning.Spell.FIREBALL
	input.cast_aim = p.position + Vector2(0, -100)
	input.cast_seq += 1
	sim.step(DT)
	t.check(sim.projectiles.size() == 1 + Tuning.CLONE_COUNT, "내가 쏘면 분신도 같이 쏜다 (투사체 %d개)" % sim.projectiles.size())
	var weak := sim.projectiles.filter(func(pr: Projectile) -> bool: return pr.knockback < 100.0).size()
	t.check(weak == Tuning.CLONE_COUNT, "분신 투사체는 약하다")
	# 상대 투사체가 분신에 맞으면 분신만 펑
	var before := sim.clones.size()
	var enemy_proj := Projectile.new()
	enemy_proj.id = 777
	enemy_proj.owner = 2
	enemy_proj.kind = Tuning.Spell.FIREBALL
	enemy_proj.radius = 4.0
	enemy_proj.position = sim.clones[0]["pos"]
	enemy_proj.velocity = Vector2.RIGHT * 10.0
	enemy_proj.life = 1.0
	sim.projectiles = [enemy_proj]
	sim.step(DT)
	t.check(sim.clones.size() == before - 1 and sim.projectiles.is_empty(), "맞은 분신만 사라진다")
	_run(sim, Tuning.CLONE_TIME)
	t.check(sim.clones.is_empty(), "시간이 지나면 분신이 사라진다")


func test_bloat_and_tiny() -> void:
	var bloat := _buffed(Tuning.Buff.BLOAT)
	var tiny := _buffed(Tuning.Buff.TINY)
	var b := _player(bloat, 1)
	var s := _player(tiny, 1)
	t.check(b.radius() > Tuning.PLAYER_RADIUS * 1.5 and s.radius() < Tuning.PLAYER_RADIUS * 0.7, "비대는 크고 꼬마는 작게 맞는다")
	b.knock(Vector2.RIGHT, 100.0)
	s.knock(Vector2.RIGHT, 100.0)
	t.check(b.knock_velocity.x > 100.0 and s.knock_velocity.x > b.knock_velocity.x, "비대·꼬마 모두 더 멀리 밀린다 (꼬마가 제일)")
	t.check(_speed_after(_buffed(Tuning.Buff.BLOAT), 0.1) < Tuning.PLAYER_SPEED, "비대는 느리다")
	t.check(_speed_after(_buffed(Tuning.Buff.TINY), 0.1) > Tuning.PLAYER_SPEED, "꼬마는 빠르다")


func test_reverse_and_banana() -> void:
	var rev := _buffed(Tuning.Buff.REVERSE)
	var start := _player(rev, 1).position
	_input(rev, 1).move_dir = Vector2.RIGHT
	_run(rev, 0.3)
	t.check(_player(rev, 1).position.x < start.x - 5.0, "거꾸로: 오른쪽을 누르면 왼쪽으로")
	var ban := _buffed(Tuning.Buff.BANANA)
	t.check(_speed_after(ban, 0.1) < Tuning.PLAYER_SPEED * 0.5, "바나나: 기본 맵에서도 미끄러진다")


func test_bomb_hot_potato() -> void:
	var sim := _buffed(Tuning.Buff.BOMB)
	var a := _player(sim, 1)
	var b := _player(sim, 2)
	t.check(a.buff == Tuning.Buff.BOMB, "폭탄을 들었다")
	_run(sim, Tuning.BOMB_PASS_COOLDOWN + 0.1)
	b.position = a.position + Vector2(a.radius() + b.radius(), 0)   # 닿게
	sim.take_events()
	_run(sim, 0.05)
	t.check(b.buff == Tuning.Buff.BOMB and a.buff == Tuning.Buff.NONE, "닿으면 폭탄이 넘어간다")
	t.check(sim.take_events().any(func(e: Dictionary) -> bool: return e["type"] == "bomb_pass"), "bomb_pass 이벤트")
	# 바로 되넘기지 못한다
	_run(sim, 0.1)
	t.check(b.buff == Tuning.Buff.BOMB, "넘겨받자마자 되넘기기 없음")
	# 떨어뜨려 놓고 시간이 다 되면 펑: 들고 있던 사람이 크게 날아간다
	a.position = b.position + Vector2(30, 0)   # 폭발 범위 안 (안 닿게)
	_run(sim, Tuning.BOMB_TIME)
	t.check(b.buff == Tuning.Buff.NONE, "시간이 다 되면 터진다")
	t.check(b.knock_velocity.length() > 0.0 or not b.alive or b.position.distance_to(Tuning.ARENA_CENTER) > 50.0, "들고 있던 사람이 날아간다")
	t.check(a.position.x > b.position.x + 30.0 or a.knock_velocity.x > 0.0, "옆 사람도 밀린다")


func test_dud_does_nothing() -> void:
	var sim := _buffed(Tuning.Buff.DUD)
	t.check(_player(sim, 1).buff == Tuning.Buff.NONE, "꽝: 아무 일도 없다")


# ─────────────────────────── M12 증강 카드 · 맵 기믹 ───────────────────────────

func _card_shop_sim() -> Sim:
	var sim := _sim(2)
	sim.rng.seed = 5
	sim.start_match()
	sim.phase = Tuning.Phase.SHOP
	sim._deal_offers()
	return sim


func test_card_offer_three_distinct() -> void:
	var sim := _card_shop_sim()
	var p := _player(sim, 1)
	t.check(p.offer.size() == Tuning.OFFER_SIZE, "카드 3장")
	for i in 3:
		for j in range(i + 1, 3):
			t.check(not Sim._same_card(p.offer[i], p.offer[j]), "카드가 서로 다르다")
	t.check(sim.roster()[1].has("of"), "명단에 카드가 실린다")


func test_buy_card_replaces_slot() -> void:
	var sim := _card_shop_sim()
	var p := _player(sim, 1)
	p.gold = 100
	var card: Dictionary = p.offer[1]
	var price := int(card["price"])
	t.check(sim.buy_card(1, 1), "카드 구매")
	t.check(p.gold == 100 - price, "골드 차감 (%d)" % price)
	if card["k"] == "au":
		t.check(p.has_aug(int(card["a"])), "증강을 얻는다")
	else:
		t.check(p.spells.has(int(card["s"])), "스킬을 얻는다")
	t.check(not Sim._same_card(p.offer[1], card), "산 자리에 새 카드")
	p.gold = 0
	t.check(not sim.buy_card(1, 0) or int(p.offer[0].get("price", 0)) == 0, "골드가 없으면 못 산다")


func test_reroll_free_then_paid() -> void:
	var sim := _card_shop_sim()
	var p := _player(sim, 1)
	p.free_rerolls = 1
	p.gold = 5
	t.check(sim.reroll(1) and p.gold == 5, "첫 새로고침은 공짜")
	t.check(sim.reroll(1) and p.gold == 5 - Tuning.REROLL_COST, "두 번째부터 유료")
	p.gold = 0
	t.check(not sim.reroll(1), "골드가 없으면 못 함")


func test_augment_needs_spell() -> void:
	var sim := _card_shop_sim()
	var p := _player(sim, 1)
	var pool := sim._card_pool(p)
	var has_chain := pool.any(func(e: Array) -> bool: return e[0]["k"] == "au" and int(e[0]["a"]) == Tuning.Aug.CHAIN)
	t.check(not has_chain, "번개가 없으면 연쇄 번개 카드는 안 나온다")
	p.spells[Tuning.Spell.LIGHTNING] = 1
	pool = sim._card_pool(p)
	t.check(pool.any(func(e: Array) -> bool: return e[0]["k"] == "au" and int(e[0]["a"]) == Tuning.Aug.CHAIN), "번개가 있으면 나온다")


func test_auto_shop_spends_gold() -> void:
	var sim := _card_shop_sim()
	var p := _player(sim, 2)
	p.gold = 40
	sim.auto_shop(2)
	t.check(p.gold < 40, "봇이 카드를 산다 (남은 골드 %d)" % p.gold)


func test_triple_fireball() -> void:
	var sim := _arena_sim(Tuning.Arena.NORMAL)
	var p := _player(sim, 1)
	p.augments[Tuning.Aug.TRIPLE] = true
	var input := _input(sim, 1)
	input.cast_spell = Tuning.Spell.FIREBALL
	input.cast_aim = p.position + Vector2(100, 0)
	input.cast_seq = 1
	sim.step(DT)
	t.check(sim.projectiles.size() == 3, "화염구 3발 (%d)" % sim.projectiles.size())


func test_phoenix_revives_once() -> void:
	var sim := _arena_sim(Tuning.Arena.NORMAL)
	sim.hazards_enabled = false
	var p := _player(sim, 1)
	p.augments[Tuning.Aug.PHOENIX] = true
	p.hp = 0.0
	sim.step(DT)
	t.check(p.alive and absf(p.hp - Tuning.PHOENIX_HP) < 1.0, "한 번은 부활")
	t.check(p.position.distance_to(Tuning.ARENA_CENTER) < 1.0, "가운데에서")
	p.hp = 0.0
	sim.step(DT)
	t.check(not p.alive, "두 번째는 탈락")


func test_orbs_push_neighbors() -> void:
	var sim := _arena_sim(Tuning.Arena.NORMAL)
	sim.hazards_enabled = false
	var a := _player(sim, 1)
	var b := _player(sim, 2)
	a.augments[Tuning.Aug.ORBS] = true
	b.position = a.position + Vector2(Tuning.ORB_DISTANCE, 0)
	var hit := false
	for i in 120:
		b.position = a.position + Vector2(Tuning.ORB_DISTANCE, 0)   # 구슬 궤도 위에 세워 둔다
		b.knock_velocity = Vector2.ZERO
		sim.step(DT)
		if sim.take_events().any(func(e: Dictionary) -> bool: return e["type"] == "hit" and e["id"] == 2):
			hit = true
			break
	t.check(hit, "구슬이 돌다가 옆 사람을 친다")


func test_vamp_heals() -> void:
	var sim := _arena_sim(Tuning.Arena.NORMAL)
	var a := _player(sim, 1)
	a.augments[Tuning.Aug.VAMP] = true
	a.hp = 50.0
	sim._hit(_player(sim, 2), 1, Vector2.RIGHT, 10.0, 100.0, Tuning.Spell.FIREBALL)
	t.check(a.hp > 50.0, "흡혈로 회복 (%.1f)" % a.hp)


func test_chain_lightning() -> void:
	var sim := _sim(3)
	sim.forced_arena = Tuning.Arena.NORMAL
	sim.start_match()
	sim.phase = Tuning.Phase.FIGHT
	sim.hazards_enabled = false
	var a := _player(sim, 1)
	a.position = Tuning.ARENA_CENTER
	a.spells[Tuning.Spell.LIGHTNING] = 1
	a.augments[Tuning.Aug.CHAIN] = true
	_player(sim, 2).position = a.position + Vector2(60, 0)
	_player(sim, 3).position = a.position + Vector2(60, 40)
	sim.take_events()
	sim._cast_lightning(a, 1, Vector2.RIGHT)
	var hits := sim.take_events().filter(func(e: Dictionary) -> bool: return e["type"] == "hit")
	t.check(hits.size() == 2, "번개가 두 명을 맞힌다 (%d)" % hits.size())


func test_lucky_never_bad() -> void:
	var sim := _arena_sim(Tuning.Arena.NORMAL)
	var p := _player(sim, 1)
	p.augments[Tuning.Aug.LUCKY] = true
	sim.take_events()
	sim._give_buff(p, Tuning.Buff.BLOAT)
	var ev: Array = sim.take_events().filter(func(e: Dictionary) -> bool: return e["type"] == "pickup")
	t.check(not ev.is_empty() and int(ev[0]["kind"]) not in Sim.BAD_BUFFS and ev[0]["lucky"], "나쁜 상자가 좋은 걸로 바뀐다")


func test_wind_pushes_on_ice() -> void:
	var sim := _arena_sim(Tuning.Arena.ICE)
	var p := _player(sim, 1)
	_run(sim, Tuning.WIND_FIRST + Tuning.WIND_WARN + 0.2)
	t.check(sim.wind_state == 2, "바람이 분다")
	t.check(p.wind.length() > Tuning.WIND_SPEED * 0.9, "플레이어가 떠밀린다")
	var before := p.position
	_run(sim, 0.5)
	t.check((p.position - before).dot(sim.wind_dir) > 15.0, "바람 방향으로 움직였다")


func test_frogs_spit_on_poison_map() -> void:
	var sim := _arena_sim(Tuning.Arena.SLIME)
	t.check(sim.frogs.size() == 2, "개구리 두 마리")
	var spat := false
	for i in roundi((Tuning.FROG_FIRST + Tuning.FROG_CHARGE + 0.2) * Tuning.TICK_RATE):
		sim.step(DT)
		if sim.projectiles.any(func(pr: Projectile) -> bool: return pr.kind == Tuning.FROG_KIND):
			spat = true
	t.check(spat, "독을 뱉는다")
	t.check(sim.snapshot()["fg"].size() == 2, "스냅샷에 개구리")


func test_redlight_shoots_walkers() -> void:
	var sim := _arena_sim(Tuning.Arena.REDLIGHT)
	var walker := _player(sim, 1)
	var still := _player(sim, 2)
	sim.rl_state = 1
	sim.rl_time = 0.01
	_run(sim, Tuning.RL_GRACE + 0.05)
	t.check(sim.rl_state == 2, "술래가 지켜본다")
	sim.take_events()
	_input(sim, 1).move_dir = Vector2.RIGHT
	_run(sim, 0.2)
	var shots := sim.take_events().filter(func(e: Dictionary) -> bool: return e["type"] == "rl_shot")
	t.check(shots.size() == 1 and shots[0]["id"] == 1, "걷는 사람만 쏜다")
	t.check(walker.hp < Tuning.PLAYER_MAX_HP and walker.stuck_time > 0.0, "맞으면 아프고 잠깐 못 움직인다")
	t.check(still.hp == Tuning.PLAYER_MAX_HP, "가만히 있으면 안전")


func test_multi_kill_event() -> void:
	var sim := _sim(3)
	sim.start_match()
	sim.phase = Tuning.Phase.FIGHT
	sim.take_events()
	_player(sim, 2).last_hitter = 1
	_player(sim, 2).hp = 0.0
	sim.step(DT)
	_player(sim, 3).last_hitter = 1
	_player(sim, 3).hp = 0.0
	sim.step(DT)
	var deaths := sim.take_events().filter(func(e: Dictionary) -> bool: return e["type"] == "death")
	t.check(deaths.size() == 2 and deaths[0]["first"] and int(deaths[1]["multi"]) == 2, "첫 처치 → 더블 킬")



# ─────────────────────────── M13 직업 ───────────────────────────

func test_jobs_start_kits() -> void:
	var sim := _sim(0)
	for j: int in Tuning.JOBS:
		sim.add_player(j + 1, "J%d" % j, Tuning.Platform.PC, 0, j)
	sim.start_match()
	for j: int in Tuning.JOBS:
		var p := _player(sim, j + 1)
		var data: Dictionary = Tuning.JOBS[j]
		t.check(p.job == j and is_equal_approx(p.hp, data["hp"]) and is_equal_approx(p.max_hp, data["hp"]), "%s 체력 %d" % [data["name"], data["hp"]])
		for s: int in data["spells"]:
			t.check(p.spells.has(s), "%s 시작 스킬 %d" % [data["name"], s])
		for a: int in data["augs"]:
			t.check(p.has_aug(a), "%s 기본 증강" % data["name"])
		t.check(p.gold == Tuning.GOLD_START + int(data["gold"]), "%s 시작 골드" % data["name"])
	t.check(sim.roster()[Tuning.Job.PYRO + 1]["jb"] == Tuning.Job.PYRO, "명단에 직업")
	t.check(sim.snapshot()["p"][Tuning.Job.STORM + 1]["mh"] == float(Tuning.JOBS[Tuning.Job.STORM]["hp"]), "스냅샷에 최대 체력")


func test_job_stats_apply() -> void:
	var sim := _sim(0)
	sim.add_player(1, "Rogue", Tuning.Platform.PC, 0, Tuning.Job.ROGUE)
	sim.add_player(2, "Guard", Tuning.Platform.PC, 0, Tuning.Job.GUARD)
	sim.add_player(3, "Storm", Tuning.Platform.PC, 0, Tuning.Job.STORM)
	var rogue := _player(sim, 1)
	var guard := _player(sim, 2)
	var storm := _player(sim, 3)
	t.check(rogue.aug_speed() > 1.1 and guard.aug_speed() < 0.95, "도적은 빠르고 기사는 느리다")
	storm.hp = storm.max_hp
	guard.knock(Vector2.RIGHT, 100.0)
	storm.knock(Vector2.RIGHT, 100.0)
	t.check(storm.knock_velocity.x > guard.knock_velocity.x, "번개술사가 더 멀리 밀린다 (받는 넉백 +10%)")
	t.check(rogue.job_cooldown(Tuning.Spell.BLINK) < 1.0, "도적 점멸 쿨다운 감소")


func test_job_change_only_in_warmup() -> void:
	var sim := _sim(2)
	t.check(sim.set_job(1, Tuning.Job.STORM), "대기실에서 바꿀 수 있다")
	t.check(_player(sim, 1).has_aug(Tuning.Aug.CHAIN), "번개술사 기본 증강이 바로 붙는다")
	sim.start_match()
	t.check(_player(sim, 1).spells.has(Tuning.Spell.LIGHTNING), "경기 시작 때 번개를 들고 시작")
	t.check(not sim.set_job(1, Tuning.Job.GUARD), "경기 중에는 못 바꾼다")
	sim.phase = Tuning.Phase.SHOP
	sim._deal_offers()
	t.check(_player(sim, 1).offer.all(func(c: Dictionary) -> bool: return c.is_empty() or c["k"] != "au" or int(c["a"]) != Tuning.Aug.CHAIN), "가진 기본 증강은 카드로 안 나온다")


# ─────────────────────────── M16 신비 상자 2탄 · 웃긴 증강 ───────────────────────────

func _box_sim() -> Sim:
	var sim := _arena_sim(Tuning.Arena.NORMAL)
	sim.hazards_enabled = false
	return sim


func _fire(sim: Sim, id: int, aim: Vector2) -> void:
	var input := _input(sim, id)
	input.cast_spell = Tuning.Spell.FIREBALL
	input.cast_aim = aim
	input.cast_seq += 1


func test_sleep_blocks_and_wakes() -> void:
	var sim := _box_sim()
	var a := _player(sim, 1)
	sim._give_buff(a, Tuning.Buff.SLEEP)
	_fire(sim, 1, a.position + Vector2(100, 0))
	sim.step(DT)
	t.check(sim.projectiles.is_empty(), "자는 중엔 못 쏜다")
	_input(sim, 1).move_dir = Vector2.RIGHT
	var before := a.position
	_run(sim, 0.3)
	t.check(a.position.distance_to(before) < 1.0, "자는 중엔 못 걷는다")
	sim._hit(a, 2, Vector2.RIGHT, 1.0, 100.0, Tuning.Spell.FIREBALL)
	t.check(a.buff == Tuning.Buff.NONE, "맞으면 깬다")


func test_freeze_others() -> void:
	var sim := _box_sim()
	sim._give_buff(_player(sim, 1), Tuning.Buff.FREEZE)
	t.check(_player(sim, 2).frozen_time > 0.0 and _player(sim, 1).frozen_time == 0.0, "나 빼고 얼음")
	t.check(not _player(sim, 2).can_cast(), "얼면 못 쏜다")


func test_ghost_passes_through() -> void:
	var sim := _box_sim()
	var a := _player(sim, 1)
	var b := _player(sim, 2)
	b.position = a.position + Vector2(40, 0)
	sim._give_buff(b, Tuning.Buff.GHOST)
	_fire(sim, 1, b.position)
	_run(sim, 0.5)
	t.check(b.knock_velocity == Vector2.ZERO and b.hp == b.max_hp, "유령은 안 맞는다")


func test_swap_positions() -> void:
	var sim := _box_sim()
	var a := _player(sim, 1)
	var b := _player(sim, 2)
	var pa := a.position
	var pb := b.position
	sim._give_buff(a, Tuning.Buff.SWAP)
	t.check(a.position == pb and b.position == pa, "자리가 바뀐다")


func test_tornado_flings() -> void:
	var sim := _box_sim()
	var a := _player(sim, 1)
	var b := _player(sim, 2)
	sim._give_buff(a, Tuning.Buff.TORNADO)
	t.check(sim.tornadoes.size() == 1, "회오리가 생긴다")
	var flung := false
	for i in 240:
		b.position = sim.tornadoes[0]["pos"] if not sim.tornadoes.is_empty() else b.position
		sim.step(DT)
		if sim.take_events().any(func(e: Dictionary) -> bool: return e["type"] == "tornado_fling" and e["id"] == 2):
			flung = true
			break
	t.check(flung, "회오리 가운데에 닿으면 날아간다")


func test_sneeze_pushes() -> void:
	var sim := _box_sim()
	var a := _player(sim, 1)
	var b := _player(sim, 2)
	a.facing = 0.0
	b.position = a.position + Vector2(40, 0)
	sim._give_buff(a, Tuning.Buff.SNEEZE)
	_run(sim, Tuning.SNEEZE_DELAY + 0.1)
	t.check(b.position.x > a.position.x + 40.0 or b.knock_velocity.x > 0.0, "앞사람이 날아간다")
	t.check(a.buff == Tuning.Buff.NONE, "재채기 끝")


func test_magnet_pulls() -> void:
	var sim := _box_sim()
	var a := _player(sim, 1)
	var b := _player(sim, 2)
	b.position = a.position + Vector2(100, 0)
	sim._give_buff(a, Tuning.Buff.MAGNET)
	sim.step(DT)
	t.check(b.wind.x < -10.0, "자석이 끌어당긴다 (wind)")
	t.check(sim.snapshot()["p"][2]["wd"].x < -10.0, "스냅샷에 실려 예측도 같다")


func test_gold_box() -> void:
	var sim := _box_sim()
	var a := _player(sim, 1)
	var g := a.gold
	sim._give_buff(a, Tuning.Buff.GOLD)
	t.check(a.gold == g + Tuning.GOLD_BOX, "황금 상자")


func test_revenge_ghost() -> void:
	var sim := _box_sim()
	var a := _player(sim, 1)
	var b := _player(sim, 2)
	a.augments[Tuning.Aug.REVENGE] = true
	a.last_hitter = 2
	a.hp = 0.0
	sim.take_events()
	sim.step(DT)
	t.check(sim.take_events().any(func(e: Dictionary) -> bool: return e["type"] == "revenge"), "복수 이벤트")
	t.check(b.knock_velocity.length() > 50.0, "나를 민 사람이 맞는다")


func test_trampoline_once() -> void:
	var sim := _box_sim()
	var a := _player(sim, 1)
	a.augments[Tuning.Aug.TRAMPOLINE] = true
	a.position = Tuning.ARENA_CENTER + Vector2(sim.arena_radius + 5.0, 0)
	sim.step(DT)
	t.check(a.trampoline_used and a.knock_velocity.x < 0.0, "용암에 처음 나가면 가운데로 튕긴다")


func test_snowball_grows() -> void:
	var sim := _box_sim()
	var a := _player(sim, 1)
	_player(sim, 2).position = Tuning.ARENA_CENTER + Vector2(0, -140)
	a.augments[Tuning.Aug.SNOWBALL] = true
	_fire(sim, 1, a.position + Vector2(100, 0))
	sim.step(DT)
	var r0 := sim.projectiles[0].radius
	_run(sim, 0.8)
	t.check(not sim.projectiles.is_empty() and sim.projectiles[0].radius > r0 * 1.4, "날아가며 커진다")


func test_frog_pal_spits() -> void:
	var sim := _box_sim()
	var a := _player(sim, 1)
	_player(sim, 2).position = a.position + Vector2(80, 0)
	a.augments[Tuning.Aug.FROG_PAL] = true
	a.frog_timer = 0.1
	_run(sim, 0.3)
	t.check(sim.projectiles.any(func(p: Projectile) -> bool: return p.kind == Tuning.FROG_KIND and p.owner == 1), "개구리가 독을 뱉는다 (내 투사체)")
	t.check(sim.snapshot()["pe"].has(1), "스냅샷에 개구리")


func test_doppel_and_santa_at_fight_start() -> void:
	var sim := _sim(2)
	sim.events_enabled = true
	sim.hazards_enabled = false
	sim.start_match()
	_player(sim, 1).augments[Tuning.Aug.DOPPEL] = true
	_player(sim, 2).augments[Tuning.Aug.SANTA] = true
	_run(sim, Tuning.COUNTDOWN_TIME + 0.1)
	t.check(sim.clones.filter(func(c: Dictionary) -> bool: return c["owner"] == 1).size() == Tuning.CLONE_COUNT, "도플갱어: 분신과 시작")
	t.check(sim.pickups.size() >= 1, "산타: 상자가 떨어진다")


func test_banana_peel_slips() -> void:
	var sim := _box_sim()
	var a := _player(sim, 1)
	var b := _player(sim, 2)
	a.augments[Tuning.Aug.BANANA_DROP] = true
	a.banana_timer = 0.01
	sim.step(DT)
	t.check(sim.peels.size() == 1, "껍질을 떨어뜨린다")
	b.position = sim.peels[0]["pos"]
	sim.step(DT)
	t.check(b.buff == Tuning.Buff.BANANA, "밟으면 미끌")


func test_hex_and_coin_rain() -> void:
	var sim := _box_sim()
	sim.crit_chance = 1.0
	var a := _player(sim, 1)
	a.augments[Tuning.Aug.HEX] = true
	a.augments[Tuning.Aug.COIN_RAIN] = true
	var g := a.gold
	sim._hit(_player(sim, 2), 1, Vector2.RIGHT, 5.0, 100.0, Tuning.Spell.FIREBALL)
	t.check(_player(sim, 2).buff == Tuning.Buff.REVERSE, "치명타 → 조작 반대")
	t.check(a.gold == g + 1, "맞히면 1골드")


# ─────────────────────────── M17 유별난 증강 · 새 맵 ───────────────────────────

func test_split_and_ice_fireball() -> void:
	var sim := _box_sim()
	var a := _player(sim, 1)
	var b := _player(sim, 2)
	b.position = a.position + Vector2(50, 0)
	a.augments[Tuning.Aug.SPLIT_FB] = true
	a.augments[Tuning.Aug.ICE_FB] = true
	_fire(sim, 1, b.position)
	var split := false
	for i in 60:
		sim.step(DT)
		if sim.projectiles.filter(func(p: Projectile) -> bool: return p.child).size() == 4:
			split = true
			break
	t.check(split, "맞으면 작은 화염구 4개로 쪼개진다")
	t.check(b.frozen_time > 0.0, "얼음 화염구: 맞은 사람이 언다")


func test_boomerang_returns() -> void:
	var sim := _box_sim()
	var a := _player(sim, 1)
	_player(sim, 2).position = Tuning.ARENA_CENTER + Vector2(0, -140)
	a.augments[Tuning.Aug.BOOMERANG] = true
	_fire(sim, 1, a.position + Vector2(100, 0))
	sim.step(DT)
	var life := sim.projectiles[0].life
	_run(sim, life + 0.1)
	t.check(not sim.projectiles.is_empty() and sim.projectiles[0].returned and sim.projectiles[0].velocity.x < 0.0, "끝까지 가면 되돌아온다")


func test_blackhole_and_swap_shot() -> void:
	var sim := _box_sim()
	var a := _player(sim, 1)
	var b := _player(sim, 2)
	a.augments[Tuning.Aug.BLACKHOLE] = true
	a.augments[Tuning.Aug.SWAP_SHOT] = true
	var proj := Projectile.new()
	proj.owner = 1
	proj.kind = Tuning.Spell.HOMING
	proj.position = b.position
	var pa := a.position
	var pb := b.position
	sim._on_projectile_hit(proj, b)
	t.check(sim.vortices.size() == 1, "맞은 자리에 블랙홀")
	t.check(a.position == pb and b.position == pa, "위치 교환")


func test_mine_and_phase_walk() -> void:
	var sim := _box_sim()
	var a := _player(sim, 1)
	var b := _player(sim, 2)
	a.augments[Tuning.Aug.MINE] = true
	a.augments[Tuning.Aug.PHASE_WALK] = true
	var start := a.position
	var input := _input(sim, 1)
	input.cast_spell = Tuning.Spell.BLINK
	input.cast_aim = a.position + Vector2(60, 0)
	input.cast_seq = 1
	sim.step(DT)
	t.check(sim.mines.size() == 1 and a.phase_time > 0.0, "지뢰를 놓고 유령 걸음")
	sim._hit(a, 2, Vector2.RIGHT, 10.0, 200.0, Tuning.Spell.FIREBALL)
	t.check(a.knock_velocity == Vector2.ZERO, "유령 걸음 중엔 안 맞는다")
	_run(sim, Tuning.MINE_ARM + 0.1)
	b.position = start
	sim.take_events()
	sim.step(DT)
	t.check(sim.take_events().any(func(e: Dictionary) -> bool: return e["type"] == "mine"), "밟으면 지뢰가 터진다")


func test_rewind_saves_once() -> void:
	var sim := _box_sim()
	var a := _player(sim, 1)
	a.augments[Tuning.Aug.REWIND] = true
	var safe := a.position
	_run(sim, 2.2)
	a.position = Tuning.ARENA_CENTER + Vector2(sim.arena_radius + 8.0, 0)
	sim.step(DT)
	t.check(a.rewind_used and a.position.distance_to(safe) < 5.0, "용암에 빠지면 2초 전 자리로")


func test_crit_reset_and_gambler() -> void:
	var sim := _box_sim()
	sim.crit_chance = 1.0
	var a := _player(sim, 1)
	a.augments[Tuning.Aug.CRIT_RESET] = true
	a.augments[Tuning.Aug.GAMBLER] = true
	a.cooldowns[Tuning.Spell.FIREBALL] = 1.0
	sim.take_events()
	sim._hit(_player(sim, 2), 1, Vector2.RIGHT, 5.0, 100.0, Tuning.Spell.FIREBALL)
	var ev := sim.take_events()
	t.check(a.cooldowns.is_empty(), "치명타로 쿨다운 초기화")
	t.check(ev.any(func(e: Dictionary) -> bool: return e["type"] == "gamble"), "도박사 판정")


func test_double_box_bonus() -> void:
	var sim := _box_sim()
	var a := _player(sim, 1)
	a.augments[Tuning.Aug.DOUBLE_BOX] = true
	sim.take_events()
	sim._give_buff(a, Tuning.Buff.HASTE)
	t.check(sim.take_events().any(func(e: Dictionary) -> bool: return e["type"] == "bonus_box"), "덤 효과")


func test_earthquake_and_last_will() -> void:
	var sim := _box_sim()
	var a := _player(sim, 1)
	var b := _player(sim, 2)
	a.augments[Tuning.Aug.EARTHQUAKE] = true
	sim.fight_time = Tuning.EARTHQUAKE_AT
	sim.step(DT)
	t.check(a.quake_done and b.knock_velocity.length() > 50.0, "지진: 다른 사람이 흔들린다")
	b.knock_velocity = Vector2.ZERO
	b.position = a.position + Vector2(30, 0)
	a.augments[Tuning.Aug.LAST_WILL] = true
	a.hp = 0.0
	sim.step(DT)
	t.check(b.knock_velocity.length() > 50.0, "자폭: 탈락한 자리가 터진다")


func test_new_maps_rules() -> void:
	# 도넛: 가운데 구멍은 용암
	var sim := _arena_sim(Tuning.Arena.DONUT)
	var a := _player(sim, 1)
	a.position = Tuning.ARENA_CENTER
	sim.step(DT)
	t.check(a.in_lava, "도넛 가운데는 용암")
	# 돌기둥: 몸이 기둥 안으로 못 들어가고, 투사체가 막힌다
	sim = _arena_sim(Tuning.Arena.PILLARS)
	t.check(sim.terrain["pools"].size() >= 2, "기둥이 있다")
	var pl: Vector3 = sim.terrain["pools"][0]
	var p2 := _player(sim, 2)
	p2.position = Vector2(pl.x, pl.y)
	sim.step(DT)
	t.check(p2.position.distance_to(Vector2(pl.x, pl.y)) >= pl.z, "기둥 밖으로 밀려난다")
	# 통통 버섯: 밟으면 튕긴다
	sim = _arena_sim(Tuning.Arena.BOUNCY)
	var m: Vector3 = sim.terrain["pools"][0]
	var p1 := _player(sim, 1)
	p1.position = Vector2(m.x, m.y)
	sim.step(DT)
	t.check(p1.knock_velocity.length() > 100.0, "버섯을 밟으면 띠용")
	# 회전목마: 옆으로 흘러간다
	sim = _arena_sim(Tuning.Arena.CAROUSEL)
	var c := _player(sim, 2)
	c.position = Tuning.ARENA_CENTER + Vector2(100, 0)
	sim.step(DT)
	t.check(absf(c.wind.y) > 15.0, "회전목마: 옆으로 끌린다")
	# 뇌우: 번개 예고가 생긴다
	sim = _arena_sim(Tuning.Arena.STORM)
	_run(sim, Tuning.STORM_FIRST + 0.1)
	t.check(sim.meteors.any(func(mm: Dictionary) -> bool: return mm.get("b", false)), "뇌우: 번개 예고")


# ─────────────────────────── 팀전 ───────────────────────────

func _team_sim(count: int, arena: int = Tuning.Arena.NORMAL) -> Sim:
	var sim := _sim(count)
	sim.forced_arena = arena
	sim.hazards_enabled = false
	sim.set_team_mode(true)
	sim.start_match()
	sim.phase = Tuning.Phase.FIGHT
	return sim


func test_team_assign_and_no_friendly_fire() -> void:
	var sim := _team_sim(4)
	t.check([1, 2, 3, 4].map(func(id: int) -> int: return _player(sim, id).team) == [0, 1, 0, 1], "자리 순서대로 레드·블루 번갈아")
	var a := _player(sim, 1)
	var mate := _player(sim, 3)
	var foe := _player(sim, 2)
	a.position = Tuning.ARENA_CENTER
	mate.position = Tuning.ARENA_CENTER + Vector2(40, 0)
	foe.position = Tuning.ARENA_CENTER + Vector2(0, 90)
	_player(sim, 4).position = Tuning.ARENA_CENTER + Vector2(0, -120)
	_fire(sim, 1, mate.position)
	_run(sim, 0.6)
	t.check(is_equal_approx(mate.hp, mate.max_hp) and mate.knock_velocity.length() < 1.0, "팀원은 안 맞는다 (통과)")
	_fire(sim, 3, foe.position)   # (P1은 쿨타임 중이라 팀원 P3가 쏜다)
	_run(sim, 0.8)
	t.check(foe.hp < foe.max_hp, "상대 팀은 맞는다")


func test_team_round_end() -> void:
	var sim := _team_sim(4)
	_player(sim, 2).hp = 0.0
	sim.step(DT)
	t.check(sim.phase == Tuning.Phase.FIGHT, "상대 팀이 남아 있으면 계속")
	_player(sim, 1).hp = 0.0
	_player(sim, 4).hp = 0.0
	sim.step(DT)
	t.check(sim.phase == Tuning.Phase.ROUND_END and sim.round_winner_team == 0, "한 팀만 남으면 그 팀 승리")
	t.check(sim.team_scores == [1, 0] and _player(sim, 1).score == 1 and _player(sim, 3).score == 1 and _player(sim, 2).score == 0, "죽은 팀원도 같이 1점")


func test_duel_map() -> void:
	var sim := _team_sim(4, Tuning.Arena.DUEL)
	sim._begin_round()   # 결투장 배치 (감옥) 다시
	sim.phase = Tuning.Phase.FIGHT
	t.check(sim.terrain["pools"].size() == 1, "가운데 경기장 하나")
	var fighters := {}
	var prisoners := {}
	for id in [1, 2, 3, 4]:
		var p := _player(sim, id)
		if p.jailed:
			prisoners[p.team] = p
		else:
			fighters[p.team] = p
	t.check(fighters.size() == 2 and prisoners.size() == 2, "팀마다 한 명은 경기장, 한 명은 감옥")
	t.check(sim.jail_walls == [Tuning.JAIL_WALLS, Tuning.JAIL_WALLS], "감옥 앞 4중 벽")
	var red: PlayerState = fighters[0]
	var blue_jail: PlayerState = prisoners[1]
	t.check(red.position.x < Tuning.ARENA_CENTER.x and blue_jail.position.x > Tuning.ARENA_CENTER.x + 150.0, "레드는 왼쪽, 블루 감옥은 오른쪽")
	# 감옥: 용암이 아니고, 칸 안에서 살짝만 움직인다
	_input(sim, blue_jail.id).move_dir = Vector2.UP
	_run(sim, 1.0)
	t.check(not blue_jail.in_lava and blue_jail.hp == blue_jail.max_hp, "감옥은 용암이 아니다")
	t.check(blue_jail.position.distance_to(blue_jail.jail_pos) <= Tuning.JAIL_ROOM + 0.1, "감옥 칸 안에서만 움직인다")
	_input(sim, blue_jail.id).move_dir = Vector2.ZERO
	blue_jail.position = blue_jail.jail_pos
	# 경기장 사람은 감옥 쪽으로 걸어가지 못한다
	var blue: PlayerState = fighters[1]
	blue.position = Vector2(Tuning.jail_wall_x(1, Tuning.JAIL_WALLS - 1) - 2.0, Tuning.ARENA_CENTER.y)
	sim.step(DT)
	t.check(blue.position.x <= Tuning.jail_wall_x(1, Tuning.JAIL_WALLS - 1) - Tuning.JAIL_BARRIER + 0.1, "감옥 벽 너머로는 못 간다")
	blue.position = Tuning.ARENA_CENTER + Vector2(0, 60)
	# 레드가 블루 감옥을 쏜다: 한 발에 한 겹씩, 4발이면 벽이 다 깨진다
	red.position = Tuning.ARENA_CENTER + Vector2(40, 0)
	for i in Tuning.JAIL_WALLS:
		red.cooldowns.clear()
		_cast(sim, red.id, Tuning.Spell.FIREBALL, blue_jail.position)
		_run(sim, 1.0)
	t.check(sim.jail_walls[1] == 0 and sim.jail_walls[0] == Tuning.JAIL_WALLS, "4발에 블루 감옥 벽이 다 깨진다 (레드 벽은 그대로)")
	t.check(blue_jail.alive, "벽을 깨는 동안 감옥 안은 안전")
	red.cooldowns.clear()
	_cast(sim, red.id, Tuning.Spell.FIREBALL, blue_jail.position)
	_run(sim, 1.0)
	t.check(not blue_jail.alive, "벽이 없으면 맞히는 순간 탈락")
	# 레드 경기장 사람이 지면 레드 감옥에서 다음 사람이 나온다
	var red_jail: PlayerState = prisoners[0]
	red.hp = 0.0
	sim.step(DT)
	t.check(not red_jail.jailed and red_jail.alive and Terrain.nearest_ring(sim.terrain, red_jail.position, sim.arena_radius).z > 0.0, "다음 팀원이 경기장으로 나온다")
	# 팀전이 아니거나 사람이 적으면 결투장은 안 나온다
	var ffa := _sim(4)
	t.check(not ffa._duel_allowed(), "개인전엔 결투장 없음")
	var small := _sim(2)
	small.set_team_mode(true)
	t.check(not small._duel_allowed(), "1:1 팀전엔 결투장 없음")
	t.check(sim._duel_allowed(), "2:2 팀전엔 결투장 가능")


# ─────────────────────────── 밖으로 날아간 뒤 돌아오기 (버그 수정) ───────────────────────────

func test_wall_does_not_pin_after_knockback() -> void:
	var sim := _box_sim()
	var a := _player(sim, 1)
	a.position = Vector2(Tuning.ARENA_CENTER.x, Tuning.WORLD_SIZE.y - 20.0)   # 아레나 아래 용암 띠
	a.knock_velocity = Vector2(0, 600)   # 아래 월드 끝으로 세게
	_run(sim, 0.15)
	t.check(absf(a.knock_velocity.y) < 1.0, "월드 끝에 부딪히면 그쪽 넉백은 사라진다")
	var y0 := a.position.y
	_input(sim, 1).move_dir = Vector2.UP
	_run(sim, 0.3)
	t.check(y0 - a.position.y > 15.0, "벽에 붙어 있어도 바로 걸어 나온다")


func test_lava_pull_cannot_trap() -> void:
	var sim := _box_sim()
	var a := _player(sim, 1)
	var out := Tuning.ARENA_CENTER + Vector2(sim.arena_radius + 25.0, 0)
	a.position = out
	sim.vortices.append({"id": 999, "pos": out + Vector2(40, 0), "owner": 2, "life": 5.0, "range": Tuning.GRAVITY_RANGE, "pull": Tuning.GRAVITY_PULL})
	_input(sim, 1).move_dir = Vector2.LEFT   # 발판 쪽으로
	_run(sim, 1.0)
	t.check(a.position.x < out.x - 20.0, "용암 위에서 중력장에 끌려도 발판 쪽으로 걸어 돌아온다")


func test_hold_right_click_keeps_moving() -> void:
	if not InputMap.has_action("move_to"):
		InputMap.add_action("move_to")
	var li := LocalInput.new()   # (트리 밖: 마우스 위치는 0,0)
	li._holding_move = true   # 게임 화면에서 우클릭을 누른 상태
	Input.action_press("move_to")
	li.sample()
	var s1 := li.state.target_seq
	li.sample()
	t.check(li.state.target_seq > s1, "우클릭을 누르고 있으면 매 틱 목표를 다시 준다 (계속 걷기)")
	Input.action_release("move_to")
	li.sample()
	var s2 := li.state.target_seq
	li.sample()
	t.check(li.state.target_seq == s2 and not li._holding_move, "떼면 멈춘다 (마지막 목표까지만)")
	li.free()
