class_name BotBrain
extends RefCounted
## 간단한 AI. 화면에 보이는 상태(frame, 스냅샷 형식)만 보고 입력(PlayerInput)을 만든다.
## 그래서 호스트의 연습용 봇과 클라이언트의 테스트 봇(--bot) 모두 같은 코드를 쓴다.
##
## 하는 일:
##   이동 — 가까운 적과 적당한 거리 유지 + 가장자리 피하기 + 날아오는 투사체 피하기(확률)
##   공격 — 상대 이동을 예측해서 조준, 상황에 맞는 스킬 선택
##   생존 — 용암에 빠지면 점멸로 탈출, 투사체가 코앞이면 반사막

const PREFERRED_DISTANCE := 110.0
const DODGE_RANGE := 75.0

## 난이도 (혼자 연습에서 고른다). 조준 오차·피하기·반응 속도·예측 조준·방어 스킬로 차이를 둔다
enum Level { EASY, NORMAL, HARD }
const LEVEL_NAMES := ["쉬움", "보통", "어려움"]
const LEVELS := {
	#               조준 오차(라디안)  피할 확률       공격 판단 간격(초)               예측 조준 비율  반사막·탈출 확률
	Level.EASY:   {"aim_error": 0.30, "dodge": 0.15, "reaction": Vector2(0.9, 1.7), "lead": 0.3, "defend": 0.2},
	Level.NORMAL: {"aim_error": 0.10, "dodge": 0.55, "reaction": Vector2(0.3, 0.8), "lead": 1.0, "defend": 0.5},
	Level.HARD:   {"aim_error": 0.03, "dodge": 0.85, "reaction": Vector2(0.15, 0.4), "lead": 1.0, "defend": 0.85},
}

var level := Level.NORMAL
var aim_error := 0.10          ## 조준 오차 (라디안). 0이면 백발백중
var dodge_chance := 0.55       ## 날아오는 투사체를 알아채고 피할 확률
var reaction := Vector2(0.3, 0.8)   ## 공격 판단 간격 (초, 최소~최대)
var lead_factor := 1.0         ## 상대 이동을 얼마나 예측해서 쏘나 (0 = 지금 위치)
var defend_chance := 0.5       ## 투사체가 코앞일 때 반사막, 용암에서 점멸 탈출을 쓸 확률

var _rng := RandomNumberGenerator.new()
var _wander := Vector2.ZERO
var _wander_timer := 0.0
var _attack_timer := 0.0
var _last_seen := {}           ## {id: [틱, 위치]} → 속도 추정용
var _velocities := {}          ## {id: Vector2}
var _dodge_rolls := {}         ## {투사체 id: 피할지 여부} (한 번만 굴린다)
var _rl_cycle := -1            ## 무궁화: 지금 술래 주기에서 멈출지 굴렸나
var _rl_freeze := true
var _fight_time := 0.0         ## 이번 전투가 시작되고 지난 시간 (시작하자마자 공격하지 않게)
const OPENING_GRACE := 1.8
const JAIL_SHOT_CHANCE := 0.3  ## 결투장: 공격할 때 상대 감옥을 노릴 확률     ## 라운드 시작 후 이만큼은 공격하지 않는다 (사람이 화면을 보고 손을 올릴 시간)


func _init(seed_value: int = 0, start_level: int = Level.NORMAL) -> void:
	set_level(start_level)
	if seed_value != 0:
		_rng.seed = seed_value
	else:
		_rng.randomize()


func set_level(new_level: int) -> void:
	level = clampi(new_level, Level.EASY, Level.HARD)
	var cfg: Dictionary = LEVELS[level]
	aim_error = cfg["aim_error"]
	dodge_chance = cfg["dodge"]
	reaction = cfg["reaction"]
	lead_factor = cfg["lead"]
	defend_chance = cfg["defend"]


var _roster := {}


func think(frame: Dictionary, my_id: int, roster: Dictionary, input: PlayerInput, dt: float) -> void:
	_roster = roster
	input.move_dir = Vector2.ZERO
	var players: Dictionary = frame.get("p", {})
	var me: Dictionary = players.get(my_id, {})
	if me.is_empty() or not _alive(me):
		return
	_track_velocities(frame)
	var pos: Vector2 = me["pos"]
	if me.get("jl", false):   # 결투장 감옥: 날아오는 투사체만 피한다 (스킬은 못 쓴다)
		input.move_dir = _jail_dodge(frame, pos, me.get("jp", pos))
		return
	var enemy_id := _nearest_enemy(players, my_id, pos)
	input.move_dir = _choose_move(frame, my_id, pos, enemy_id, dt)
	input.move_dir = _map_rules(frame, my_id, me, pos, enemy_id, input.move_dir)

	var owned: Dictionary = roster.get(my_id, {}).get("sp", {})
	var cds: Array = me.get("cd", [])
	if _survive(frame, my_id, pos, owned, cds, input):
		return
	# 대기실에서는 공격하지 않는다 (방장이 직업·봇을 고르는 동안 밀려서 용암에 빠지지 않게. 움직이기·피하기만)
	# 라운드 시작 직후 OPENING_GRACE초도 공격하지 않는다 (시작하자마자 치명타로 밀려 떨어지는 일 방지)
	var phase := int(frame.get("ph", 0))
	_fight_time = _fight_time + dt if phase == Tuning.Phase.FIGHT else 0.0
	if phase == Tuning.Phase.WARMUP or (phase == Tuning.Phase.FIGHT and _fight_time < OPENING_GRACE):
		return
	_attack_timer -= dt
	if _attack_timer <= 0.0 and enemy_id != 0:
		_attack_timer = _rng.randf_range(reaction.x, reaction.y)
		var prisoner := _jail_target(frame, my_id)
		if prisoner != 0 and _ready(Tuning.Spell.FIREBALL, owned, cds) and _rng.randf() < JAIL_SHOT_CHANCE:   # 결투장: 가끔 상대 감옥을 쏜다
			_cast(input, Tuning.Spell.FIREBALL, _aim(pos, players[prisoner]["pos"], prisoner, float(Tuning.SPELLS[Tuning.Spell.FIREBALL]["speed"])))
			return
		_attack(players[enemy_id], enemy_id, pos, owned, cds, input)


# ─────────────────────────── 이동 ───────────────────────────

func _choose_move(frame: Dictionary, my_id: int, pos: Vector2, enemy_id: int, dt: float) -> Vector2:
	_wander_timer -= dt
	if _wander_timer <= 0.0:
		_wander_timer = _rng.randf_range(0.5, 1.2)
		_wander = Vector2.from_angle(_rng.randf() * TAU) * _rng.randf_range(0.2, 0.8)
	var move := _wander

	# 적과 적당한 거리 유지
	if enemy_id != 0:
		var to_enemy: Vector2 = frame["p"][enemy_id]["pos"] - pos
		var gap := to_enemy.length() - PREFERRED_DISTANCE
		move += to_enemy.normalized() * clampf(gap / 60.0, -1.0, 1.0) * 0.6

	# 가장자리에 가까울수록 강하게 중심 쪽으로 (낭떠러지는 떨어지면 끝이라 더 일찍·세게)
	var arena_r: float = frame.get("ar", Tuning.ARENA_RADIUS)
	var home := _home(frame, pos)   # 결투장이면 가장 가까운 작은 경기장이 내 발판
	var to_center := Vector2(home.x, home.y) - pos
	var edge := to_center.length() / maxf(absf(home.z), 1.0)
	var abyss := int(frame.get("ak", 0)) == Tuning.Arena.ABYSS
	var edge_start := 0.4 if abyss else 0.5
	if edge > edge_start:
		move += to_center.normalized() * (edge - edge_start) * (6.0 if abyss else 4.0)

	# 끈적이 웅덩이는 피해 다닌다 (결투장의 pl은 경기장이라 피하지 않는다)
	for pool: Vector3 in ([] if int(frame.get("ak", 0)) == Tuning.Arena.DUEL else frame.get("pl", [])):
		var away := pos - Vector2(pool.x, pool.y)
		var gap := away.length() - pool.z
		if gap < 14.0 and away.length() > 0.1:
			move += away.normalized() * clampf((14.0 - gap) / 14.0, 0.0, 1.0) * 1.5

	# 떨어진 보급 상자가 가까우면 주우러 간다
	var best_pk := Vector2.INF
	for pk: Dictionary in frame.get("pk", {}).values():
		if float(pk.get("f", 0.0)) > 0.3:
			continue
		var pk_pos: Vector2 = pk["pos"]
		if pos.distance_to(pk_pos) < 150.0 and (best_pk == Vector2.INF or pos.distance_to(pk_pos) < pos.distance_to(best_pk)):
			best_pk = pk_pos
	if best_pk != Vector2.INF:
		move += (best_pk - pos).normalized() * 1.3

	# 운석 예고 원 안이면 빠져나간다 (알아챌지는 피할 확률로 한 번 굴림)
	for m_id: int in frame.get("mt", {}):
		var m: Dictionary = frame["mt"][m_id]
		var out := pos - (m["pos"] as Vector2)
		if out.length() > Tuning.METEOR_RADIUS + 12.0:
			continue
		var key := -1000 - m_id
		if not _dodge_rolls.has(key):
			_dodge_rolls[key] = _rng.randf() < dodge_chance
		if _dodge_rolls[key]:
			move += (out.normalized() if out.length() > 0.5 else Vector2.from_angle(_rng.randf() * TAU)) * 2.5

	# 도넛 맵: 가운데 용암 구멍을 피한다
	if int(frame.get("ak", 0)) == Tuning.Arena.DONUT:
		var hole := Terrain.hole_radius(arena_r) + 16.0
		var from_c := pos - Tuning.ARENA_CENTER
		if from_c.length() < hole:
			move += (from_c.normalized() if from_c.length() > 0.5 else Vector2.RIGHT) * 2.5
	# 블랙홀도 회오리처럼 피한다
	for v: Dictionary in frame.get("vx", {}).values():
		var awayv := pos - (v["pos"] as Vector2)
		if awayv.length() < 65.0:
			move += awayv.normalized() * 1.5
	# 회오리는 멀리 피한다 / 바나나 껍질은 돌아간다
	for t: Dictionary in frame.get("tn", {}).values():
		var away := pos - (t["pos"] as Vector2)
		if away.length() < 75.0:
			move += away.normalized() * 1.8
	for b: Dictionary in frame.get("bn", {}).values():
		var away2 := pos - (b["pos"] as Vector2)
		if away2.length() < 22.0 and away2.length() > 0.1:
			move += away2.normalized() * 0.8

	# 날아오는 투사체 피하기: 진행 방향의 수직으로 비켜선다
	for proj_id: int in frame.get("j", {}):
		var proj: Dictionary = frame["j"][proj_id]
		if int(proj["o"]) == my_id:
			continue
		var ppos: Vector2 = proj["pos"]
		var pdir := Vector2.from_angle(proj["a"])
		var to_me := pos - ppos
		if to_me.length() > DODGE_RANGE or to_me.dot(pdir) <= 0.0:
			continue
		if not _dodge_rolls.has(proj_id):
			_dodge_rolls[proj_id] = _rng.randf() < dodge_chance
		if _dodge_rolls[proj_id]:
			var side := pdir.orthogonal()
			if side.dot(to_me) < 0.0:
				side = -side
			move = side * 1.5 + move * 0.2
	return move.limit_length(1.0)


## 내가 서 있어야 할 발판: Vector3(중심 x, y, 반지름). 결투장이면 가장 가까운 경기장 (밖이면 z < 0)
func _home(frame: Dictionary, pos: Vector2) -> Vector3:
	var terrain := Terrain.make(int(frame.get("ak", 0)), frame.get("pl", []))
	return Terrain.nearest_ring(terrain, pos, float(frame.get("ar", Tuning.ARENA_RADIUS)))


## 신비 상자·맵 기믹에 맞춘 움직임: 폭탄 돌리기, 빙판 바람 버티기, 무궁화 멈추기
func _map_rules(frame: Dictionary, my_id: int, me: Dictionary, pos: Vector2, enemy_id: int, move: Vector2) -> Vector2:
	var players: Dictionary = frame.get("p", {})
	var fight := int(frame.get("ph", 0)) == Tuning.Phase.FIGHT
	# 폭탄을 들었으면 가장 가까운 적에게 달려가 넘긴다 / 남이 들었으면 도망
	if int(me.get("bf", 0)) == Tuning.Buff.BOMB and enemy_id != 0:
		move = ((players[enemy_id]["pos"] as Vector2) - pos).normalized()
	else:
		for id: int in players:
			var e: Dictionary = players[id]
			if id != my_id and _alive(e) and int(e.get("bf", 0)) == Tuning.Buff.BOMB:
				var away := pos - (e["pos"] as Vector2)
				if away.length() < 70.0:
					move = (move * 0.3 + away.normalized()).limit_length(1.0)
	# 빙판 바람: 바람 반대쪽으로 버틴다
	var wn: Array = frame.get("wn", [])
	if fight and wn.size() >= 2 and int(wn[0]) == 2:
		move = (move * 0.4 - (wn[1] as Vector2) * 0.9).limit_length(1.0)
	# 무궁화: 술래가 돌아보면 멈춘다 (주기마다 한 번 굴려서, 쉬운 봇은 가끔 걸린다)
	var rl: Array = frame.get("rl", [])
	if fight and int(frame.get("ak", 0)) == Tuning.Arena.REDLIGHT and rl.size() >= 1:
		var state := int(rl[0])
		if state == 0:
			_rl_cycle = -1
		else:
			if _rl_cycle == -1:
				_rl_cycle = 1
				_rl_freeze = _rng.randf() < clampf(0.5 + dodge_chance * 0.5, 0.0, 0.97)
			# 용암 위면 살려고 움직인다 (총보다 용암이 더 아프다)
			var home := _home(frame, pos)
			var outside := home.z < 0.0 or pos.distance_to(Vector2(home.x, home.y)) > home.z - 6.0
			if _rl_freeze and not outside:
				move = Vector2.ZERO
	return move


# ─────────────────────────── 생존 ───────────────────────────

## 위험하면 방어 스킬을 쓴다. 썼으면 true
func _survive(frame: Dictionary, my_id: int, pos: Vector2, owned: Dictionary, cds: Array, input: PlayerInput) -> bool:
	var home := _home(frame, pos)
	var outside := home.z < 0.0 or pos.distance_to(Vector2(home.x, home.y)) > home.z - 4.0
	# 용암 탈출: 보통·어려움은 바로, 쉬움은 늦게 알아챈다 (초당 defend×4번 꼴로 알아챔)
	var notices := defend_chance >= 0.5 or _rng.randf() < defend_chance * 4.0 / Engine.physics_ticks_per_second
	if outside and notices and _ready(Tuning.Spell.BLINK, owned, cds):
		_cast(input, Tuning.Spell.BLINK, Vector2(home.x, home.y))
		return true
	if _ready(Tuning.Spell.REFLECT, owned, cds):
		for proj: Dictionary in frame.get("j", {}).values():
			if int(proj["o"]) != my_id and pos.distance_to(proj["pos"]) < 28.0 and _rng.randf() < defend_chance:
				_cast(input, Tuning.Spell.REFLECT, pos)
				return true
	return false


# ─────────────────────────── 공격 ───────────────────────────

func _attack(enemy: Dictionary, enemy_id: int, pos: Vector2, owned: Dictionary, cds: Array, input: PlayerInput) -> void:
	var enemy_pos: Vector2 = enemy["pos"]
	var dist := pos.distance_to(enemy_pos)
	if dist < float(Tuning.SPELLS[Tuning.Spell.LIGHTNING]["range"]) * 0.9 and _ready(Tuning.Spell.LIGHTNING, owned, cds):
		_cast(input, Tuning.Spell.LIGHTNING, _aim(pos, enemy_pos, enemy_id, 0.0))
		return
	if dist < 220.0 and _ready(Tuning.Spell.HOMING, owned, cds):
		_cast(input, Tuning.Spell.HOMING, _aim(pos, enemy_pos, enemy_id, 0.0))
		return
	if dist < 250.0 and _ready(Tuning.Spell.FIREBALL, owned, cds):
		var speed := float(Tuning.SPELLS[Tuning.Spell.FIREBALL]["speed"])
		_cast(input, Tuning.Spell.FIREBALL, _aim(pos, enemy_pos, enemy_id, speed))


## 상대가 지금 속도로 계속 움직인다고 보고 맞을 지점을 노린다 (+ 약간의 오차)
func _aim(from: Vector2, target: Vector2, target_id: int, projectile_speed: float) -> Vector2:
	var lead := Vector2.ZERO
	if projectile_speed > 0.0:
		var travel := from.distance_to(target) / projectile_speed
		lead = (_velocities.get(target_id, Vector2.ZERO) as Vector2) * travel * lead_factor
	var aim := target + lead - from
	return from + aim.rotated(_rng.randf_range(-aim_error, aim_error))


# ─────────────────────────── 상점 ───────────────────────────

## 살 스킬을 고른다 (없으면 -1). 새 스킬을 먼저, 그다음 강화.
func choose_purchase(owned: Dictionary, gold: int) -> int:
	var wishlist: Array[int] = [Tuning.Spell.LIGHTNING, Tuning.Spell.HOMING, Tuning.Spell.REFLECT]
	wishlist.shuffle()
	for spell in wishlist:
		if owned.size() < Tuning.MAX_SPELL_SLOTS and not owned.has(spell) and Tuning.spell_price(spell, 0) <= gold:
			return spell
	var upgrades: Array = owned.keys()
	upgrades.shuffle()
	for spell: int in upgrades:
		var price := Tuning.spell_price(spell, owned[spell])
		if price >= 0 and price <= gold:
			return spell
	return -1


# ─────────────────────────── 도우미 ───────────────────────────

func _track_velocities(frame: Dictionary) -> void:
	var tick: int = frame.get("t", 0)
	for id: int in frame.get("p", {}):
		var pos: Vector2 = frame["p"][id]["pos"]
		if _last_seen.has(id):
			var last: Array = _last_seen[id]
			var ticks := tick - int(last[0])
			if ticks <= 0:
				continue
			_velocities[id] = (pos - (last[1] as Vector2)) / (float(ticks) / Tuning.TICK_RATE)
		_last_seen[id] = [tick, pos]
	if _dodge_rolls.size() > 64:
		_dodge_rolls.clear()


func _nearest_enemy(players: Dictionary, my_id: int, pos: Vector2) -> int:
	var best_id := 0
	var best := INF
	var my_team := int(_roster.get(my_id, {}).get("tm", -1))
	for id: int in players:
		if id == my_id or not _alive(players[id]) or players[id].get("jl", false):   # 감옥 안은 따로 (_jail_target)
			continue
		if my_team >= 0 and int(_roster.get(id, {}).get("tm", -1)) == my_team:   # 팀전: 같은 팀은 안 노린다
			continue
		var d := pos.distance_to(players[id]["pos"])
		if d < best:
			best = d
			best_id = id
	return best_id


## 결투장: 노릴 만한 상대 팀 감옥 사람 (없으면 0)
func _jail_target(frame: Dictionary, my_id: int) -> int:
	if int(frame.get("ak", 0)) != Tuning.Arena.DUEL:
		return 0
	var my_team := int(_roster.get(my_id, {}).get("tm", -1))
	var ids := []
	for id: int in frame.get("p", {}):
		var e: Dictionary = frame["p"][id]
		if _alive(e) and e.get("jl", false) and int(_roster.get(id, {}).get("tm", -1)) != my_team:
			ids.append(id)
	return ids[_rng.randi() % ids.size()] if not ids.is_empty() else 0


## 감옥 안: 날아오는 투사체의 옆으로 비켜서고, 없으면 칸 가운데로
func _jail_dodge(frame: Dictionary, pos: Vector2, cell: Vector2) -> Vector2:
	var move := (cell - pos) * 0.05
	for proj_id: int in frame.get("j", {}):
		var proj: Dictionary = frame["j"][proj_id]
		var ppos: Vector2 = proj["pos"]
		var pdir := Vector2.from_angle(proj["a"])
		var to_me := pos - ppos
		if to_me.length() > 140.0 or to_me.dot(pdir) <= 0.0:
			continue
		if not _dodge_rolls.has(proj_id):
			_dodge_rolls[proj_id] = _rng.randf() < dodge_chance
		if _dodge_rolls[proj_id]:
			var side := pdir.orthogonal()
			if side.dot(to_me) < 0.0:
				side = -side
			move = side
	return move.limit_length(1.0)


static func _alive(p: Dictionary) -> bool:
	return (int(p.get("fl", 0)) & PlayerState.FLAG_ALIVE) != 0


static func _ready(spell: int, owned: Dictionary, cds: Array) -> bool:
	return owned.has(spell) and cds.size() > spell and float(cds[spell]) <= 0.0


static func _cast(input: PlayerInput, spell: int, aim: Vector2) -> void:
	input.cast_spell = spell
	input.cast_aim = aim
	input.cast_seq += 1
