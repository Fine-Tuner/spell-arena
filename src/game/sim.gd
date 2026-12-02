class_name Sim
extends RefCounted
## 게임 규칙 (호스트 전용).
## 네트워크·그림과 분리된 순수 로직이라 tests/에서 직접 돌려 검증할 수 있다.
##
## 호스트는 매 틱: set_input() → step() → snapshot()/take_events()를 클라이언트에 보낸다.

var tick := 0
var phase: int = Tuning.Phase.WARMUP
var players: Dictionary[int, PlayerState] = {}
var projectiles: Array[Projectile] = []
var roster_dirty := true       ## 명단(이름·점수 등)이 바뀌었음 → 호스트가 다시 보낸다

var _events: Array[Dictionary] = []
var _next_projectile_id := 1


# ─────────────────────────── 플레이어 관리 ───────────────────────────

func add_player(id: int, player_name: String, platform: int) -> PlayerState:
	var p := PlayerState.new(id, _free_slot(), player_name, platform)
	players[id] = p
	p.respawn(_spawn_point(p.slot, Tuning.MAX_PLAYERS))
	roster_dirty = true
	return p


func remove_player(id: int) -> void:
	if players.erase(id):
		roster_dirty = true


func set_input(id: int, input: PlayerInput) -> void:
	var p: PlayerState = players.get(id)
	if p:
		p.input = input


## 데미지가 들어가는 단계인가 (대기실에서는 넉백만 있고 데미지는 없다)
func damage_enabled() -> bool:
	return phase == Tuning.Phase.FIGHT


## 움직이고 스킬을 쓸 수 있는 단계인가
func can_act() -> bool:
	return phase == Tuning.Phase.WARMUP or phase == Tuning.Phase.FIGHT


# ─────────────────────────── 틱 ───────────────────────────

func step(dt: float) -> void:
	tick += 1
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


# ─────────────────────────── 스킬 ───────────────────────────

func _try_cast(p: PlayerState, spell: int) -> void:
	if not p.is_ready(spell):
		return
	var level: int = p.spells[spell]
	var aim := p.input.cast_aim - p.position
	var dir := aim.normalized() if aim.length() > 0.5 else Vector2.from_angle(p.facing)
	p.facing = dir.angle()
	p.cast_time = Tuning.CAST_ANIM_TIME
	p.cooldowns[spell] = Tuning.spell_cooldown(spell, level)
	match spell:
		Tuning.Spell.FIREBALL:
			_spawn_projectile(p, spell, level, dir)
	_emit("cast", {"id": p.id, "spell": spell, "pos": p.position, "dir": dir})


func _spawn_projectile(p: PlayerState, spell: int, level: int, dir: Vector2) -> Projectile:
	var data: Dictionary = Tuning.SPELLS[spell]
	var power := Tuning.spell_power(level)
	var proj := Projectile.new()
	proj.id = _next_projectile_id
	_next_projectile_id += 1
	proj.owner = p.id
	proj.kind = spell
	proj.radius = data["radius"]
	proj.position = p.position + dir * (Tuning.PLAYER_RADIUS + proj.radius + 1.0)
	proj.velocity = dir * float(data["speed"])
	proj.damage = float(data["damage"]) * power
	proj.knockback = float(data["knockback"]) * power
	proj.life = float(data["life"]) if data.has("life") else float(data["range"]) / float(data["speed"])
	projectiles.append(proj)
	return proj


func _update_projectiles(dt: float) -> void:
	# 1) 이동
	for proj in projectiles:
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
				_hit(p, proj.owner, proj.velocity.normalized(), proj.damage, proj.knockback, proj.kind)
				proj.dead = true
				break

	projectiles = projectiles.filter(func(proj: Projectile) -> bool: return not proj.dead)


## 피격: 넉백 + (전투 중이면) 데미지 + 처치 크레딧 기록
func _hit(victim: PlayerState, attacker_id: int, dir: Vector2, damage: float, knockback: float, spell: int) -> void:
	victim.knock(dir, knockback)
	if damage_enabled():
		victim.hp = maxf(0.0, victim.hp - damage)
	victim.last_hitter = attacker_id
	_emit("hit", {"id": victim.id, "by": attacker_id, "pos": victim.position, "dir": dir, "dmg": damage, "spell": spell})


# ─────────────────────────── 내보내기 ───────────────────────────

## 클라이언트에 보낼 현재 상태. 키를 짧게 써서 패킷 크기를 줄인다.
##   t: 틱, ph: 단계, p: 플레이어들, j: 투사체들
func snapshot() -> Dictionary:
	var ps := {}
	for id: int in players:
		var p: PlayerState = players[id]
		ps[id] = {
			"pos": p.position, "f": p.facing, "fl": p.flags(), "w": p.warp,
			"hp": p.hp, "cd": p.cooldown_list(), "ct": p.cast_time,
		}
	var js := {}
	for proj in projectiles:
		js[proj.id] = {"pos": proj.position, "k": proj.kind, "o": proj.owner, "a": proj.velocity.angle()}
	return {"t": tick, "ph": phase, "p": ps, "j": js}


## 자주 안 바뀌는 정보 (이름·색·플랫폼·보유 스킬). 바뀔 때만 reliable로 보낸다.
func roster() -> Dictionary:
	var r := {}
	for id: int in players:
		var p: PlayerState = players[id]
		r[id] = {"slot": p.slot, "name": p.name, "pf": p.platform, "sp": p.spells.duplicate()}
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


func _spawn_point(index: int, count: int) -> Vector2:
	var angle := TAU * index / maxi(count, 1) - PI / 2.0
	return Tuning.ARENA_CENTER + Vector2.from_angle(angle) * 150.0 * Tuning.SPAWN_RADIUS_RATIO
