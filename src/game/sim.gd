class_name Sim
extends RefCounted
## 게임 규칙 (호스트 전용).
## 네트워크·그림과 분리된 순수 로직이라 tests/에서 직접 돌려 검증할 수 있다.
##
## 호스트는 매 틱: set_input() → step() → snapshot()/take_events()를 클라이언트에 보낸다.
##
## 경기 흐름:
##   WARMUP ─start_match()─▶ COUNTDOWN → FIGHT → ROUND_END ─┬─▶ SHOP → COUNTDOWN ...
##                                                           └─(누가 WIN_ROUNDS 달성)▶ MATCH_END → WARMUP

const Phase := Tuning.Phase

var tick := 0
var phase: int = Phase.WARMUP
var phase_time := 0.0          ## 현재 단계 남은 시간 (WARMUP/FIGHT는 0)
var round_number := 0
var arena_radius := Tuning.ARENA_RADIUS
var arena_target := Tuning.ARENA_RADIUS   ## 줄어드는 중이면 목표 반지름
var shrink_timer := Tuning.SHRINK_INTERVAL
var round_winner := 0          ## 지난 라운드 승자 (0 = 무승부)
var match_winner := 0
var players: Dictionary[int, PlayerState] = {}
var projectiles: Array[Projectile] = []
var roster_dirty := true       ## 명단(이름·점수·골드 등)이 바뀌었음 → 호스트가 다시 보낸다

## 치명타 주사위. 호스트의 Sim만 굴리고 결과는 hit 이벤트("crit")로 알린다 → 화면마다 결과가 같다.
## Sim 전용 RNG라 테스트에서 rng.seed를 고정하면 매번 같은 순서로 터진다.
var rng := RandomNumberGenerator.new()
var crit_chance := Tuning.CRIT_CHANCE   ## 테스트·개발용으로 바꿀 수 있다 (0 = 절대 안 터짐, 1 = 항상)

# ── 맵·보급·운석 (M10) ──
var arena_kind: int = Tuning.Arena.NORMAL
var terrain := Terrain.make(Tuning.Arena.NORMAL)
var forced_arena := -1         ## 개발용(--arena=): 항상 이 맵 (대기실 포함)
var events_enabled := true     ## 보급·운석 (테스트에서 끌 수 있다)
var fight_time := 0.0          ## 이번 전투가 시작되고 지난 시간
var pickups: Array[Dictionary] = []   ## [{id, pos, kind, fall(떨어지기까지), life}]
var meteors: Array[Dictionary] = []   ## [{id, pos, t(떨어지기까지)}]
var _supply_timer := Tuning.SUPPLY_FIRST
var _meteor_timer := 0.0
var _next_event_id := 1

var _events: Array[Dictionary] = []
var _input_queues := {}        ## {id: Array[PlayerInput]} 참가자 입력 대기열 (queue_input)
var _next_projectile_id := 1
var _deaths := 0               ## 이번 라운드 사망자 수


func _init() -> void:
	rng.randomize()


# ─────────────────────────── 플레이어 관리 ───────────────────────────

func add_player(id: int, player_name: String, platform: int, look: int = 0) -> PlayerState:
	var p := PlayerState.new(id, _free_slot(), player_name, platform)
	p.terrain = terrain
	p.look = clampi(look, 0, Look.HAT_PRESETS.size() - 1)
	players[id] = p
	p.respawn(_spawn_point(p.slot, Tuning.MAX_PLAYERS))
	if phase == Phase.WARMUP:
		p.give_all_spells()
	else:
		p.alive = false  # 진행 중인 경기에는 다음 라운드부터 참가
	roster_dirty = true
	return p


func remove_player(id: int) -> void:
	_input_queues.erase(id)
	if not players.erase(id):
		return
	roster_dirty = true
	if phase != Phase.WARMUP and players.size() < Tuning.MIN_PLAYERS_TO_START:
		_emit("match_abort")
		_return_to_warmup()


func set_input(id: int, input: PlayerInput) -> void:
	var p: PlayerState = players.get(id)
	if p:
		p.input = input


## 네트워크로 온 참가자 입력은 줄을 세워 틱마다 하나씩 쓴다.
## 왜? 참가자는 입력 하나당 한 걸음씩 미리 움직인다(예측). 입력이 두 개 한꺼번에 도착했을 때 최신 것만 쓰면
## 호스트는 한 걸음만 가고 "두 번째까지 반영했다"고 알려줘서, 참가자 화면이 매번 한 걸음씩 뒤로 당겨졌다(떨림).
## 입력이 늦게 오는 틱에는 마지막 입력을 한 번 더 쓴다 (멈칫하는 것보다 자연스럽다).
func queue_input(id: int, input: PlayerInput) -> void:
	var p: PlayerState = players.get(id)
	if p == null:
		return
	var queue: Array = _input_queues.get_or_add(id, [])
	var newest: int = (queue.back() as PlayerInput).seq if not queue.is_empty() else p.input.seq
	if input.seq <= newest:
		return  # 늦게 도착한 옛날 입력
	queue.append(input)
	while queue.size() > Tuning.INPUT_QUEUE_MAX:  # 크게 밀리면 오래된 것부터 버리고 따라잡는다
		queue.pop_front()


## 경기 시작 (대기실에서 2명 이상일 때만)
func start_match() -> bool:
	if phase != Phase.WARMUP or players.size() < Tuning.MIN_PLAYERS_TO_START:
		return false
	for p: PlayerState in players.values():
		p.score = 0
		p.gold = Tuning.GOLD_START
		p.reset_spells()
	round_number = 0
	match_winner = 0
	roster_dirty = true
	_emit("match_start")
	_begin_round()
	return true


## 상점: 스킬 구매(없으면) 또는 강화(있으면). 라운드 사이 상점 단계에서만.
## 구매·강화. branch: 1→2레벨로 올릴 때 고르는 갈래(1·2, 0이면 1). 새 스킬은 슬롯(MAX_SPELL_SLOTS)이 남아야 산다
func buy(id: int, spell: int, branch: int = 0) -> bool:
	var p: PlayerState = players.get(id)
	if p == null or phase != Phase.SHOP or not Tuning.SPELLS.has(spell):
		return false
	var level: int = p.spells.get(spell, 0)
	var price := Tuning.spell_price(spell, level)
	if price < 0 or p.gold < price:
		return false
	if level == 0 and p.spells.size() >= Tuning.MAX_SPELL_SLOTS:
		return false   # 슬롯이 꽉 참
	p.gold -= price
	p.spells[spell] = level + 1
	if level == 1:
		p.branches[spell] = clampi(branch, 1, 2) if branch > 0 else 1
	roster_dirty = true
	_emit("buy", {"id": id, "spell": spell, "level": level + 1, "branch": p.branches.get(spell, 0)})
	return true


## 데미지가 들어가는 단계인가 (대기실에서는 넉백만 있고 데미지는 없다)
func damage_enabled() -> bool:
	return phase == Phase.FIGHT


## 움직이고 스킬을 쓸 수 있는 단계인가
func can_act() -> bool:
	return phase == Phase.WARMUP or phase == Phase.FIGHT


## 곧 아레나가 줄어든다 (가장자리 경고 표시용)
func arena_warning() -> bool:
	return phase == Phase.FIGHT and shrink_timer <= Tuning.SHRINK_WARNING and arena_target > Tuning.ARENA_MIN_RADIUS


# ─────────────────────────── 틱 ───────────────────────────

func step(dt: float) -> void:
	tick += 1
	for id: int in _input_queues:
		var queue: Array = _input_queues[id]
		if not queue.is_empty() and players.has(id):
			players[id].input = queue.pop_front()
	_update_phase(dt)
	var acting := can_act()
	for p: PlayerState in players.values():
		p.tick_timers(dt)
		var spell := p.take_cast_request()  # 죽어 있어도 요청은 소비한다
		if not p.alive:
			continue
		if acting and spell >= 0:
			_try_cast(p, spell)
		p.step_movement(dt, acting)
	_separate_players()
	_update_projectiles(dt)
	_update_arena(dt)
	_update_events(dt)
	_update_lava(dt)
	_check_deaths()
	_check_round_end()


func _update_phase(dt: float) -> void:
	phase_time = maxf(0.0, phase_time - dt)
	if phase_time > 0.0:
		return
	match phase:
		Phase.COUNTDOWN:
			_set_phase(Phase.FIGHT, 0.0)
			_emit("fight")
		Phase.ROUND_END:
			if match_winner != 0:
				_set_phase(Phase.MATCH_END, Tuning.MATCH_END_TIME)
				_emit("match_end", {"winner": match_winner})
			else:
				_set_phase(Phase.SHOP, Tuning.SHOP_TIME)
		Phase.SHOP:
			_begin_round()
		Phase.MATCH_END:
			_return_to_warmup()


func _set_phase(new_phase: int, duration: float) -> void:
	phase = new_phase
	phase_time = duration


func _begin_round() -> void:
	round_number += 1
	round_winner = 0
	_deaths = 0
	_choose_arena()
	_reset_arena()
	var list := _players_by_slot()
	for i in list.size():
		list[i].respawn(_spawn_point(i, list.size()))
	_set_phase(Phase.COUNTDOWN, Tuning.COUNTDOWN_TIME)
	_emit("round_start", {"round": round_number, "arena": arena_kind})


func _return_to_warmup() -> void:
	_set_phase(Phase.WARMUP, 0.0)
	_set_arena(forced_arena if forced_arena >= 0 else Tuning.Arena.NORMAL)
	_reset_arena()
	for p: PlayerState in players.values():
		p.respawn(_spawn_point(p.slot, Tuning.MAX_PLAYERS))
		p.give_all_spells()
	roster_dirty = true


func _reset_arena() -> void:
	arena_radius = Tuning.ARENA_RADIUS
	arena_target = Tuning.ARENA_RADIUS
	shrink_timer = Tuning.SHRINK_INTERVAL
	projectiles.clear()
	pickups.clear()
	meteors.clear()
	fight_time = 0.0
	_supply_timer = Tuning.SUPPLY_FIRST
	_meteor_timer = 0.0


## 라운드 맵 고르기: 1라운드는 기본, 그다음은 바로 전과 다른 맵을 무작위로
func _choose_arena() -> void:
	if forced_arena >= 0:
		_set_arena(forced_arena)
		return
	if round_number <= 1:
		_set_arena(Tuning.Arena.NORMAL)
		return
	var choices: Array = Tuning.Arena.values().filter(func(k: int) -> bool: return k != arena_kind)
	_set_arena(choices[rng.randi() % choices.size()])


func _set_arena(kind: int) -> void:
	arena_kind = kind
	var pools := Terrain.random_pools(rng, Tuning.SLIME_POOLS) if kind == Tuning.Arena.SLIME else []
	terrain = Terrain.make(kind, pools)
	for p: PlayerState in players.values():
		p.terrain = terrain


## 플레이어끼리 겹치지 않게 살짝 밀어낸다
func _separate_players() -> void:
	var list := players.values()
	var min_dist := Tuning.PLAYER_RADIUS * 2.0
	for i in list.size():
		var a: PlayerState = list[i]
		if not a.alive:
			continue
		for j in range(i + 1, list.size()):
			var b: PlayerState = list[j]
			if not b.alive:
				continue
			var d := b.position - a.position
			var dist := d.length()
			if dist < min_dist and dist > 0.001:
				var push := d / dist * (min_dist - dist) * 0.5
				a.position -= push
				b.position += push


# ─────────────────────────── 아레나 · 용암 · 사망 ───────────────────────────

func _update_arena(dt: float) -> void:
	if phase == Phase.FIGHT:
		shrink_timer -= dt
		if shrink_timer <= 0.0:
			shrink_timer = Tuning.SHRINK_INTERVAL
			if arena_target > Tuning.ARENA_MIN_RADIUS:
				arena_target = maxf(Tuning.ARENA_MIN_RADIUS, arena_target - Tuning.SHRINK_STEP)
				_emit("shrink", {"radius": arena_target})
	arena_radius = move_toward(arena_radius, arena_target, Tuning.SHRINK_SPEED * dt)


func _update_lava(dt: float) -> void:
	for p: PlayerState in players.values():
		if not p.alive:
			continue
		p.in_lava = p.position.distance_to(Tuning.ARENA_CENTER) > arena_radius
		if p.in_lava and damage_enabled():
			if arena_kind == Tuning.Arena.ABYSS:
				p.hp = 0.0   # 낭떠러지: 떨어지면 바로 탈락
			else:
				p.hp = maxf(0.0, p.hp - Tuning.LAVA_DPS * dt)


func _check_deaths() -> void:
	for p: PlayerState in players.values():
		if p.alive and p.hp <= 0.0:
			_kill(p)


func _kill(p: PlayerState) -> void:
	p.alive = false
	p.knock_velocity = Vector2.ZERO
	p.death_order = _deaths
	_deaths += 1
	var killer := p.last_hitter
	if killer != 0 and killer != p.id and players.has(killer):
		players[killer].gold += Tuning.GOLD_KILL
		roster_dirty = true
	_emit("death", {"id": p.id, "by": killer, "pos": p.position, "lava": p.in_lava, "fall": p.in_lava and arena_kind == Tuning.Arena.ABYSS})


func _check_round_end() -> void:
	if phase != Phase.FIGHT:
		return
	var survivors: Array[PlayerState] = []
	for p: PlayerState in players.values():
		if p.alive:
			survivors.append(p)
	if survivors.size() > 1:
		return
	round_winner = survivors[0].id if survivors.size() == 1 else 0
	if round_winner != 0:
		players[round_winner].score += 1
	# 골드: 참가 보상 + 나보다 먼저 죽은 사람 수만큼 보너스 + 1등보다 뒤진 점수만큼 따라잡기 보너스
	var top := 0
	for p: PlayerState in players.values():
		top = maxi(top, p.score)
	var comeback := {}
	for p: PlayerState in players.values():
		var outlived := p.death_order if not p.alive else _deaths
		p.gold += Tuning.GOLD_ROUND + Tuning.GOLD_PER_PLACE * maxi(outlived, 0)
		var behind := top - p.score
		if behind > 0:
			p.gold += Tuning.GOLD_COMEBACK * behind
			comeback[p.id] = Tuning.GOLD_COMEBACK * behind
		if p.score >= Tuning.WIN_ROUNDS:
			match_winner = p.id
	roster_dirty = true
	_set_phase(Phase.ROUND_END, Tuning.ROUND_END_TIME)
	_emit("round_end", {"winner": round_winner, "cb": comeback})


# ─────────────────────────── 스킬 ───────────────────────────

func _try_cast(p: PlayerState, spell: int) -> void:
	if not p.is_ready(spell):
		return
	var level: int = p.spells[spell]
	var branch: int = p.branches.get(spell, 0)
	var aim := p.input.cast_aim - p.position
	var dir := aim.normalized() if aim.length() > 0.5 else Vector2.from_angle(p.facing)
	p.facing = dir.angle()
	p.cast_time = Tuning.CAST_ANIM_TIME
	p.cooldowns[spell] = Tuning.spell_cooldown(spell, level, branch)
	_emit("cast", {"id": p.id, "spell": spell, "pos": p.position, "dir": dir})
	match spell:
		Tuning.Spell.FIREBALL:
			_spawn_projectile(p, spell, level, dir, branch)
		Tuning.Spell.HOMING:
			var proj := _spawn_projectile(p, spell, level, dir, branch)
			proj.turn_rate = Tuning.spell_stat(spell, "turn_rate", level, branch)
			proj.homing_target = _nearest_enemy(p.id, p.input.cast_aim)
		Tuning.Spell.LIGHTNING:
			_cast_lightning(p, level, dir, branch)
		Tuning.Spell.REFLECT:
			p.shield_time = Tuning.spell_stat(spell, "duration", level, branch)
		Tuning.Spell.BLINK:
			_blink(p, level, dir, branch)


## 번개: 즉시 판정되는 직선. 가장 먼저 닿는 한 명만 맞는다. 반사막은 번개를 막는다.
func _cast_lightning(p: PlayerState, level: int, dir: Vector2, branch: int = 0) -> void:
	var s := Tuning.Spell.LIGHTNING
	var from := p.position + dir * Tuning.PLAYER_RADIUS
	var to := from + dir * Tuning.spell_stat(s, "range", level, branch)
	var victim: PlayerState = null
	var best := INF
	for other: PlayerState in players.values():
		if other == p or not other.alive:
			continue
		var t := Geometry2D.segment_intersects_circle(from, to, other.position, Tuning.PLAYER_RADIUS + 2.0)
		if t >= 0.0 and t < best:
			best = t
			victim = other
	if victim:
		to = from + (to - from) * best
		if victim.shield_time > 0.0:
			_emit("reflect", {"id": victim.id, "pos": to})
		else:
			_hit(victim, p.id, dir, Tuning.spell_stat(s, "damage", level, branch), Tuning.spell_stat(s, "knockback", level, branch), s)
	_emit("lightning", {"id": p.id, "from": from, "to": to, "hit": victim != null})


## 점멸: 조준 지점 쪽으로 순간이동 (최대 사거리까지). 넉백 관성은 그대로 남는다.
func _blink(p: PlayerState, level: int, dir: Vector2, branch: int = 0) -> void:
	var max_range := Tuning.spell_stat(Tuning.Spell.BLINK, "range", level, branch)
	var aim_dist := p.position.distance_to(p.input.cast_aim)
	var dist := minf(max_range, aim_dist) if aim_dist > 1.0 else max_range
	var from := p.position
	var r := Tuning.PLAYER_RADIUS
	p.position = (from + dir * dist).clamp(Vector2(r, r), Tuning.WORLD_SIZE - Vector2(r, r))
	p.warp += 1
	p.cancel_move_order()
	_emit("blink", {"id": p.id, "from": from, "to": p.position})


func _nearest_enemy(owner_id: int, point: Vector2) -> int:
	var best_id := 0
	var best := INF
	for p: PlayerState in players.values():
		if p.id == owner_id or not p.alive:
			continue
		var d := point.distance_to(p.position)
		if d < best:
			best = d
			best_id = p.id
	return best_id


func _spawn_projectile(p: PlayerState, spell: int, level: int, dir: Vector2, branch: int = 0) -> Projectile:
	var data: Dictionary = Tuning.SPELLS[spell]
	var speed := Tuning.spell_stat(spell, "speed", level, branch)
	var proj := Projectile.new()
	proj.id = _next_projectile_id
	_next_projectile_id += 1
	proj.owner = p.id
	proj.kind = spell
	proj.radius = Tuning.spell_stat(spell, "radius", level, branch)
	proj.position = p.position + dir * (Tuning.PLAYER_RADIUS + proj.radius + 1.0)
	proj.velocity = dir * speed
	proj.damage = Tuning.spell_stat(spell, "damage", level, branch)
	proj.knockback = Tuning.spell_stat(spell, "knockback", level, branch)
	# 사거리는 갈래와 상관없이 같게 (빠르면 일찍, 느리면 늦게 사라진다). 유도탄은 시간으로
	proj.life = Tuning.spell_stat(spell, "life", level, branch) if data.has("life") else float(data["range"]) / speed
	projectiles.append(proj)
	return proj


func _update_projectiles(dt: float) -> void:
	# 1) 이동 (유도탄은 목표 쪽으로 조금씩 회전)
	for proj in projectiles:
		if proj.kind == Tuning.Spell.HOMING:
			_steer(proj, dt)
		proj.position += proj.velocity * dt
		proj.life -= dt
		if proj.life <= 0.0 or not Rect2(Vector2.ZERO, Tuning.WORLD_SIZE).grow(20.0).has_point(proj.position):
			proj.dead = true
			_emit("fizzle", {"pos": proj.position, "spell": proj.kind})

	# 2) 투사체끼리 부딪히면 둘 다 소멸 (같은 사람이 쏜 건 통과)
	for i in projectiles.size():
		var a := projectiles[i]
		if a.dead:
			continue
		for j in range(i + 1, projectiles.size()):
			var b := projectiles[j]
			if b.dead or a.owner == b.owner:
				continue
			if a.position.distance_to(b.position) < a.radius + b.radius:
				a.dead = true
				b.dead = true
				_emit("clash", {"pos": (a.position + b.position) * 0.5})
				break

	# 3) 플레이어 명중
	for proj in projectiles:
		if proj.dead:
			continue
		for p: PlayerState in players.values():
			if not p.alive or p.id == proj.owner:
				continue
			if proj.position.distance_to(p.position) < proj.radius + Tuning.PLAYER_RADIUS:
				if p.shield_time > 0.0:
					_reflect(proj, p)
				else:
					_hit(p, proj.owner, proj.velocity.normalized(), proj.damage, proj.knockback, proj.kind)
					proj.dead = true
				break

	projectiles = projectiles.filter(func(proj: Projectile) -> bool: return not proj.dead)


func _steer(proj: Projectile, dt: float) -> void:
	var target: PlayerState = players.get(proj.homing_target)
	if target == null or not target.alive:
		proj.homing_target = _nearest_enemy(proj.owner, proj.position)
		target = players.get(proj.homing_target)
		if target == null:
			return
	var diff := angle_difference(proj.velocity.angle(), (target.position - proj.position).angle())
	var max_turn := proj.turn_rate * dt
	proj.velocity = proj.velocity.rotated(clampf(diff, -max_turn, max_turn))


# ─────────────────────────── 보급 · 운석 ───────────────────────────

func _update_events(dt: float) -> void:
	if phase != Phase.FIGHT:
		return
	fight_time += dt
	if not events_enabled:
		return
	# 보급: 그림자(예고) → 떨어짐 → 줍기 / 아레나 밖·시간 지나면 사라짐
	_supply_timer -= dt
	if _supply_timer <= 0.0:
		_supply_timer = Tuning.SUPPLY_INTERVAL
		_drop_supply()
	for pk in pickups:
		if pk["fall"] > 0.0:
			pk["fall"] -= dt
			if pk["fall"] <= 0.0:
				_emit("supply_land", {"pos": pk["pos"], "kind": pk["kind"]})
			continue
		pk["life"] -= dt
		var pos: Vector2 = pk["pos"]
		if pk["life"] <= 0.0 or pos.distance_to(Tuning.ARENA_CENTER) > arena_radius:
			pk["dead"] = true
			continue
		for p: PlayerState in players.values():
			if p.alive and p.position.distance_to(pos) < Tuning.SUPPLY_PICK_RADIUS + Tuning.PLAYER_RADIUS:
				_give_buff(p, pk["kind"])
				pk["dead"] = true
				break
	pickups = pickups.filter(func(pk: Dictionary) -> bool: return not pk.get("dead", false))
	# 운석비: 전투가 길어지면 붉은 예고 원 → 폭발 (바깥으로 밀쳐 낸다)
	if fight_time >= Tuning.METEOR_START:
		_meteor_timer -= dt
		if _meteor_timer <= 0.0:
			_meteor_timer = Tuning.METEOR_INTERVAL
			for i in Tuning.METEOR_COUNT:
				_spawn_meteor()
	for m in meteors:
		m["t"] -= dt
		if m["t"] <= 0.0:
			_meteor_impact(m["pos"])
			m["dead"] = true
	meteors = meteors.filter(func(m: Dictionary) -> bool: return not m.get("dead", false))


func _drop_supply() -> void:
	var a := rng.randf() * TAU
	var pos := Tuning.ARENA_CENTER + Vector2.from_angle(a) * rng.randf_range(0.0, 0.7) * arena_radius
	var kind: int = [Tuning.Buff.GIANT, Tuning.Buff.HASTE, Tuning.Buff.SHIELD][rng.randi() % 3]
	pickups.append({"id": _next_event_id, "pos": pos, "kind": kind, "fall": Tuning.SUPPLY_FALL, "life": Tuning.SUPPLY_LIFE})
	_next_event_id += 1
	_emit("supply", {"pos": pos, "kind": kind})


func _give_buff(p: PlayerState, kind: int) -> void:
	if kind == Tuning.Buff.SHIELD:
		p.shield_time = maxf(p.shield_time, Tuning.SHIELD_TIME)
	p.buff = kind
	p.buff_time = Tuning.SHIELD_TIME if kind == Tuning.Buff.SHIELD else Tuning.BUFF_TIME
	_emit("pickup", {"id": p.id, "kind": kind, "pos": p.position})


## 운석은 절반은 살아 있는 플레이어 근처, 절반은 아레나 아무 데나 (피할 시간은 METEOR_WARN)
func _spawn_meteor() -> void:
	var pos: Vector2
	var alive: Array = players.values().filter(func(p: PlayerState) -> bool: return p.alive)
	if not alive.is_empty() and rng.randf() < 0.5:
		var target: PlayerState = alive[rng.randi() % alive.size()]
		pos = target.position + Vector2.from_angle(rng.randf() * TAU) * rng.randf_range(0.0, 24.0)
	else:
		pos = Tuning.ARENA_CENTER + Vector2.from_angle(rng.randf() * TAU) * rng.randf_range(0.0, 0.9) * arena_radius
	meteors.append({"id": _next_event_id, "pos": pos, "t": Tuning.METEOR_WARN})
	_next_event_id += 1


func _meteor_impact(pos: Vector2) -> void:
	_emit("meteor", {"pos": pos})
	for p: PlayerState in players.values():
		if not p.alive:
			continue
		var d := p.position - pos
		var dist := d.length()
		if dist > Tuning.METEOR_RADIUS + Tuning.PLAYER_RADIUS:
			continue
		var dir := d / dist if dist > 0.5 else Vector2.from_angle(rng.randf() * TAU)
		var strength := Tuning.METEOR_KNOCK * (1.0 - 0.5 * clampf(dist / Tuning.METEOR_RADIUS, 0.0, 1.0))
		if p.shield_time > 0.0:
			continue   # 반사막·보호막은 운석도 막는다
		p.knock(dir, strength)
		if damage_enabled():
			p.hp = maxf(0.0, p.hp - Tuning.METEOR_DAMAGE)
		# 운석은 처치 크레딧(last_hitter)을 바꾸지 않는다: 마지막으로 민 사람이 그대로 가져간다


## 반사막: 투사체를 튕겨내고 주인을 바꾼다 (유도탄은 원래 쏜 사람을 쫓아간다)
func _reflect(proj: Projectile, by: PlayerState) -> void:
	var away := (proj.position - by.position).normalized()
	if away == Vector2.ZERO:
		away = -proj.velocity.normalized()
	var original_owner := proj.owner
	proj.velocity = away * proj.velocity.length()
	proj.owner = by.id
	proj.homing_target = original_owner
	proj.life = maxf(proj.life, 1.0)
	_emit("reflect", {"id": by.id, "pos": proj.position})


## 피격: 넉백 + (전투 중이면) 데미지 + 처치 크레딧 기록.
## 치명타는 맞는 순간 굴린다 (반사된 투사체도 여기서 굴린다). 대기실에서도 터진다 (넉백만, 연습용)
func _hit(victim: PlayerState, attacker_id: int, dir: Vector2, damage: float, knockback: float, spell: int) -> void:
	var attacker: PlayerState = players.get(attacker_id)
	if attacker and attacker.buff == Tuning.Buff.GIANT:   # 초인: 더 세게 민다
		knockback *= Tuning.GIANT_DEAL
	var crit := _roll_crit()
	if crit:
		damage *= Tuning.CRIT_DAMAGE_MULT
		knockback *= Tuning.CRIT_KNOCKBACK_MULT
	victim.knock(dir, knockback)
	if damage_enabled():
		victim.hp = maxf(0.0, victim.hp - damage)
	victim.last_hitter = attacker_id
	_emit("hit", {"id": victim.id, "by": attacker_id, "pos": victim.position, "dir": dir, "dmg": damage, "spell": spell, "crit": crit})


func _roll_crit() -> bool:
	if crit_chance <= 0.0:
		return false
	return crit_chance >= 1.0 or rng.randf() < crit_chance


# ─────────────────────────── 내보내기 ───────────────────────────

## 클라이언트에 보낼 현재 상태. 키를 짧게 써서 패킷 크기를 줄인다.
##   t 틱 · ph 단계 · pt 단계 남은 시간 · rd 라운드 · ar 아레나 반지름 · aw 축소 경고
##   st 다음 축소까지 · rw 라운드 승자 · mw 경기 승자 · p 플레이어들 · j 투사체들
func snapshot() -> Dictionary:
	var ps := {}
	for id: int in players:
		var p: PlayerState = players[id]
		ps[id] = {
			"pos": p.position, "f": p.facing, "fl": p.flags(), "w": p.warp,
			"hp": p.hp, "cd": p.cooldown_list(), "ct": p.cast_time,
			"is": p.input.seq, "kv": p.knock_velocity,   # 클라이언트 예측 보정용
			"wv": p.walk_velocity, "sk": p.stuck_time, "sd": p.stick_cooldown, "sl": p.in_slime,   # 빙판·끈적이 예측용
			"bf": p.buff, "bt": p.buff_time,
		}
	var js := {}
	for proj in projectiles:
		js[proj.id] = {"pos": proj.position, "k": proj.kind, "o": proj.owner, "a": proj.velocity.angle()}
	var pk := {}
	for p in pickups:
		pk[p["id"]] = {"pos": p["pos"], "k": p["kind"], "f": p["fall"]}
	var mt := {}
	for m in meteors:
		mt[m["id"]] = {"pos": m["pos"], "t": m["t"]}
	return {
		"t": tick, "ph": phase, "pt": phase_time, "rd": round_number,
		"ar": arena_radius, "aw": arena_warning(), "st": shrink_timer,
		"rw": round_winner, "mw": match_winner, "p": ps, "j": js,
		"ak": arena_kind, "pl": terrain["pools"], "pk": pk, "mt": mt,
	}


## 자주 안 바뀌는 정보 (이름·색·플랫폼·점수·골드·보유 스킬). 바뀔 때만 reliable로 보낸다.
func roster() -> Dictionary:
	var r := {}
	for id: int in players:
		var p: PlayerState = players[id]
		r[id] = {
			"slot": p.slot, "name": p.name, "pf": p.platform,
			"sc": p.score, "g": p.gold, "sp": p.spells.duplicate(), "lk": p.look, "br": p.branches.duplicate(),
		}
	return r


## 이번 틱까지 쌓인 연출용 이벤트를 꺼낸다 (피격, 사망 등)
func take_events() -> Array[Dictionary]:
	var out := _events
	_events = []
	return out


func _emit(type: String, data: Dictionary = {}) -> void:
	data["type"] = type
	data["t"] = tick
	_events.append(data)


# ─────────────────────────── 도우미 ───────────────────────────

func _free_slot() -> int:
	var used := []
	for p: PlayerState in players.values():
		used.append(p.slot)
	for slot in Tuning.MAX_PLAYERS:
		if not used.has(slot):
			return slot
	return 0


func _players_by_slot() -> Array[PlayerState]:
	var list: Array[PlayerState] = []
	list.assign(players.values())
	list.sort_custom(func(a: PlayerState, b: PlayerState) -> bool: return a.slot < b.slot)
	return list


func _spawn_point(index: int, count: int) -> Vector2:
	var angle := TAU * index / maxi(count, 1) - PI / 2.0
	return Tuning.ARENA_CENTER + Vector2.from_angle(angle) * Tuning.ARENA_RADIUS * Tuning.SPAWN_RADIUS_RATIO
