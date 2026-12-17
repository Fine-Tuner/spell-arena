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
var clones: Array[Dictionary] = []    ## 그림자 분신 [{id, owner, pos, life}] (주인을 따라 움직이고 같이 쏜다)
var team_mode := false         ## 팀전 (레드 0 · 블루 1). 대기실에서 방장이 켠다
var team_scores := [0, 0]
var round_winner_team := -1
var bonus_augments: Array[int] = []   ## 개발용(--augs=): 경기 시작 때 모두에게 주는 증강
var forced_buff := -1          ## 개발용(--buff=): 상자 내용 고정
var hazards_enabled := true    ## 맵 기믹(바람·개구리·무궁화) (테스트에서 끌 수 있다)
var frogs: Array[Dictionary] = []     ## 독 늪 개구리 [{pos, side, charge(조준 중 남은 시간, -1 = 쉼), target, aim}]
var wind_state := 0            ## 0 잠잠 · 1 예고 · 2 부는 중
var wind_dir := Vector2.RIGHT
var wind_time := 0.0           ## 지금 상태 남은 시간
var rl_state := 0              ## 무궁화: 0 등 돌림(자유) · 1 돌아보는 중 · 2 지켜봄(걸으면 총)
var rl_time := 0.0             ## 지금 상태 남은 시간
var rl_total := 1.0            ## 지금 상태 전체 시간 (외치는 글자 진행 표시용)
var tornadoes: Array[Dictionary] = []   ## 회오리 [{id, pos, vel, life, owner, age, cd}]
var peels: Array[Dictionary] = []       ## 바나나 껍질 [{id, pos, owner, life}]
var pets := {}                          ## 개구리 친구 {주인 id: 위치}
var vortices: Array[Dictionary] = []    ## 블랙홀 [{id, pos, owner, life}]
var jail_walls := [0, 0]                ## 결투장: 레드·블루 감옥 앞에 남은 벽 겹 수
var jail_cells: Array = []              ## 결투장: 감옥 칸 [Vector3(x, y, 팀)]
var mines: Array[Dictionary] = []       ## 지뢰 [{id, pos, owner, life, arm}]
var _ice_wind := Vector2.ZERO           ## 빙판 바람 (끌어당기는 힘과 합쳐 wind 칸으로)
var _storm_timer := Tuning.STORM_FIRST
var _frog_timer := Tuning.FROG_FIRST
var _frog_next := 0
var _duel_announced := false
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

func add_player(id: int, player_name: String, platform: int, look: int = 0, job: int = 0) -> PlayerState:
	var p := PlayerState.new(id, _free_slot(), player_name, platform)
	p.terrain = terrain
	p.look = clampi(look, 0, Look.HAT_PRESETS.size() - 1)
	p.set_job(job)
	p.reset_spells()
	players[id] = p
	if team_mode:   # 팀전 대기실에 들어오면 사람이 적은 팀으로
		var reds := players.values().filter(func(o: PlayerState) -> bool: return o.team == 0).size()
		var blues := players.values().filter(func(o: PlayerState) -> bool: return o.team == 1).size()
		p.team = 0 if reds <= blues else 1
	p.respawn(_spawn_point(p.slot, Tuning.MAX_PLAYERS))
	if phase == Phase.WARMUP:
		p.give_all_spells()
		p.apply_job_augments()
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


## 직업 바꾸기 (대기실에서만). 체력·기본 증강이 바로 바뀐다
func set_job(id: int, job: int) -> bool:
	var p: PlayerState = players.get(id)
	if p == null or phase != Phase.WARMUP or not Tuning.JOBS.has(job):
		return false
	p.set_job(job)
	p.augments.clear()
	p.apply_job_augments()
	p.hp = p.max_hp
	roster_dirty = true
	_emit("job", {"id": id, "job": job})
	return true


## 팀전 켜기/끄기 (대기실에서만). 켜면 자리 순서대로 레드·블루를 번갈아 나눈다
func set_team_mode(on: bool) -> bool:
	if phase != Phase.WARMUP:
		return false
	team_mode = on
	_assign_teams()
	roster_dirty = true
	return true


func _assign_teams() -> void:
	var list := _players_by_slot()
	for i in list.size():
		list[i].team = i % 2 if team_mode else -1


## 경기 시작 (대기실에서 2명 이상일 때만)
func start_match() -> bool:
	if phase != Phase.WARMUP or players.size() < Tuning.MIN_PLAYERS_TO_START:
		return false
	_assign_teams()
	team_scores = [0, 0]
	for p: PlayerState in players.values():
		p.score = 0
		p.gold = Tuning.GOLD_START + int(Tuning.job(p.job)["gold"])
		p.reset_spells()
		for a in bonus_augments:
			p.augments[a] = true
		if not bonus_augments.is_empty():   # 증강 확인용: 스킬도 전부
			p.give_all_spells()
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


## 카드 사기 (상점의 index번째 카드). 산 자리엔 새 카드가 나온다
func buy_card(id: int, index: int) -> bool:
	var p: PlayerState = players.get(id)
	if p == null or phase != Phase.SHOP or index < 0 or index >= p.offer.size():
		return false
	var card: Dictionary = p.offer[index]
	if card.is_empty() or int(card["price"]) > p.gold:
		return false
	match str(card["k"]):
		"sp", "up":
			if not buy(id, int(card["s"]), int(card.get("b", 0))):
				return false
		"au":
			var a := int(card["a"])
			if p.augments.has(a):
				return false
			p.gold -= int(card["price"])
			p.augments[a] = true
			_emit("buy", {"id": id, "aug": a, "tier": int(card["tier"])})
	# 산 카드 자리 + 이제 못 사는 카드(슬롯 가득, 이미 고른 갈래 등)는 새 카드로
	var pool := _card_pool(p)
	for i in p.offer.size():
		if i == index or not _card_in_pool(p.offer[i], pool):
			p.offer[i] = _draw_card(p, pool, i)
	roster_dirty = true
	return true


## 카드 새로고침: 상점마다 FREE_REROLLS번 공짜, 그다음 REROLL_COST
func reroll(id: int) -> bool:
	var p: PlayerState = players.get(id)
	if p == null or phase != Phase.SHOP:
		return false
	var cost := 0 if p.free_rerolls > 0 else Tuning.REROLL_COST
	if p.gold < cost:
		return false
	p.gold -= cost
	p.free_rerolls = maxi(0, p.free_rerolls - 1)
	var old := p.offer.duplicate()
	p.offer = _make_offer(p, old)
	roster_dirty = true
	_emit("reroll", {"id": id})
	return true


## 봇 쇼핑: 살 수 있는 카드 중 점수가 높은 것부터 (프리즘 > 골드 > 실버, 새 스킬 우대)
func auto_shop(id: int) -> void:
	var p: PlayerState = players.get(id)
	if p == null:
		return
	var rerolled := 0
	for step_i in 10:
		var best := -1
		var best_score := -1.0
		for i in p.offer.size():
			var c: Dictionary = p.offer[i]
			if c.is_empty() or int(c["price"]) > p.gold:
				continue
			var score := float(c["tier"]) * 10.0 + rng.randf() * 6.0
			if c["k"] == "sp":
				score += 14.0
			if score > best_score:
				best_score = score
				best = i
		if best >= 0:
			buy_card(id, best)
		elif rerolled < 2 and p.gold >= (0 if p.free_rerolls > 0 else Tuning.REROLL_COST) + Tuning.TIER_PRICE[0]:
			reroll(id)
			rerolled += 1
		else:
			break


func _deal_offers() -> void:
	for p: PlayerState in players.values():
		p.free_rerolls = int(Tuning.job(p.job)["rerolls"])
		p.offer = _make_offer(p)
	roster_dirty = true


## 지금 살 수 있는 카드 전부 [[카드, 비중], ...]
func _card_pool(p: PlayerState) -> Array:
	var pool := []
	for spell: int in Tuning.Spell.values():
		var level: int = p.spells.get(spell, 0)
		var price := Tuning.spell_price(spell, level)
		if price < 0:
			continue
		if level == 0:
			if p.spells.size() < Tuning.MAX_SPELL_SLOTS:
				pool.append([{"k": "sp", "s": spell, "b": 0, "tier": 1, "price": price}, Tuning.CARD_SPELL_WEIGHT])
		elif level == 1:
			for b in [1, 2]:
				pool.append([{"k": "up", "s": spell, "b": b, "tier": 0, "price": price}, Tuning.CARD_UPGRADE_WEIGHT])
		else:
			pool.append([{"k": "up", "s": spell, "b": int(p.branches.get(spell, 1)), "tier": 0, "price": price}, Tuning.CARD_UPGRADE_WEIGHT])
	for a: int in Tuning.AUGMENTS:
		var data: Dictionary = Tuning.AUGMENTS[a]
		if p.augments.has(a) or (int(data["needs"]) >= 0 and not p.spells.has(int(data["needs"]))):
			continue
		if data.has("xform") and p.xform(int(data["xform"])) >= 0:   # 한 키에 변신은 하나만
			continue
		var tier := int(data["tier"])
		pool.append([{"k": "au", "a": a, "tier": tier, "price": Tuning.TIER_PRICE[tier]}, Tuning.TIER_WEIGHT[tier]])
	return pool


static func _same_card(a: Dictionary, b: Dictionary) -> bool:
	if a.is_empty() or b.is_empty() or a["k"] != b["k"]:
		return false
	if a["k"] == "au":
		return int(a["a"]) == int(b["a"])
	return int(a["s"]) == int(b["s"]) and int(a.get("b", 0)) == int(b.get("b", 0))


static func _card_in_pool(card: Dictionary, pool: Array) -> bool:
	for entry: Array in pool:
		if _same_card(card, entry[0]):
			return true
	return false


## 카드 3장 뽑기 (서로 다르게). avoid: 되도록 피할 카드 (새로고침 전 카드)
func _make_offer(p: PlayerState, avoid: Array = []) -> Array:
	p.offer = []
	var pool := _card_pool(p)
	var fresh := pool.filter(func(e: Array) -> bool:
		for c: Dictionary in avoid:
			if _same_card(c, e[0]):
				return false
		return true)
	var out := []
	for i in Tuning.OFFER_SIZE:
		p.offer = out
		var card := _draw_card(p, fresh if fresh.size() >= Tuning.OFFER_SIZE else pool, -1)
		out.append(card)
	return out


## pool에서 비중대로 한 장 (지금 진열된 다른 카드와 겹치지 않게). 없으면 빈 카드
func _draw_card(p: PlayerState, pool: Array, replacing: int) -> Dictionary:
	var choices := []
	var total := 0
	for entry: Array in pool:
		var dup := false
		for i in p.offer.size():
			if i != replacing and _same_card(p.offer[i], entry[0]):
				dup = true
				break
		if not dup:
			choices.append(entry)
			total += int(entry[1])
	if total <= 0:
		return {}
	var roll := rng.randi() % total
	for entry: Array in choices:
		roll -= int(entry[1])
		if roll < 0:
			return (entry[0] as Dictionary).duplicate()
	return (choices[0][0] as Dictionary).duplicate()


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
		if acting and spell >= 0 and p.can_cast():   # 자는 중·얼음·유령은 못 쏜다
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
			_on_fight_start()
		Phase.ROUND_END:
			if match_winner != 0:
				_set_phase(Phase.MATCH_END, Tuning.MATCH_END_TIME)
				_emit("match_end", {"winner": match_winner, "team": players[match_winner].team if players.has(match_winner) else -1})
			else:
				_set_phase(Phase.SHOP, Tuning.SHOP_TIME)
				_deal_offers()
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
	# 시작 위치는 매 판 무작위: 순서를 섞고 원 전체를 아무 각도만큼 돌린다 (서로 같은 간격은 유지 → 붙어서 시작하지 않는다)
	for i in range(list.size() - 1, 0, -1):
		var j := rng.randi() % (i + 1)
		var tmp := list[i]
		list[i] = list[j]
		list[j] = tmp
	_spawn_turn = rng.randf() * TAU
	var top := 0
	for q: PlayerState in list:
		top = maxi(top, q.score)
	for i in list.size():
		list[i].respawn(_spawn_point(i, list.size(), _spawn_turn))
		list[i].underdog = top > 0 and list[i].score < top and list[i].score == list.map(func(q: PlayerState) -> int: return q.score).min()
		if list[i].has_aug(Tuning.Aug.GIANT_START):   # 거인의 시작: 카운트다운 + 5초 동안 초인
			list[i].buff = Tuning.Buff.GIANT
			list[i].buff_time = Tuning.COUNTDOWN_TIME + Tuning.GIANT_START_TIME
	if arena_kind == Tuning.Arena.DUEL:
		_jail_players(list)
	_set_phase(Phase.COUNTDOWN, Tuning.COUNTDOWN_TIME)
	_emit("round_start", {"round": round_number, "arena": arena_kind})


func _return_to_warmup() -> void:
	_set_phase(Phase.WARMUP, 0.0)
	_set_arena(forced_arena if forced_arena >= 0 else Tuning.Arena.NORMAL)
	_reset_arena()
	for p: PlayerState in players.values():
		p.respawn(_spawn_point(p.slot, Tuning.MAX_PLAYERS))
		p.give_all_spells()
		p.augments.clear()
		p.apply_job_augments()
		p.offer.clear()
	roster_dirty = true


func _reset_arena() -> void:
	arena_radius = Tuning.ARENA_RADIUS
	arena_target = Tuning.ARENA_RADIUS
	shrink_timer = Tuning.SHRINK_INTERVAL
	projectiles.clear()
	pickups.clear()
	meteors.clear()
	clones.clear()
	tornadoes.clear()
	peels.clear()
	pets.clear()
	vortices.clear()
	mines.clear()
	jail_walls = [0, 0]
	jail_cells.clear()
	_ice_wind = Vector2.ZERO
	_storm_timer = Tuning.STORM_FIRST
	fight_time = 0.0
	_duel_announced = false
	wind_state = 0
	wind_time = Tuning.WIND_FIRST
	rl_state = 0
	rl_time = rng.randf_range(Tuning.RL_GREEN.x, Tuning.RL_GREEN.y)
	rl_total = rl_time
	_frog_timer = Tuning.FROG_FIRST
	for f in frogs:
		f["charge"] = -1.0
		f["pos"] = _frog_home(int(f["side"]))
	for p: PlayerState in players.values():
		p.wind = Vector2.ZERO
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
	# 1:1 결투장은 팀전 전용 (팀마다 2명 이상), 나머지 맵 사이에서 무작위
	if _duel_allowed() and arena_kind != Tuning.Arena.DUEL and rng.randf() < Tuning.DUEL_CHANCE:
		_set_arena(Tuning.Arena.DUEL)
		return
	var choices: Array = Tuning.Arena.values().filter(func(k: int) -> bool: return k != arena_kind and k != Tuning.Arena.DUEL)
	_set_arena(choices[rng.randi() % choices.size()])


func _duel_allowed() -> bool:
	if not team_mode or players.size() < Tuning.DUEL_MIN_PLAYERS:
		return false
	var counts := [0, 0]
	for p: PlayerState in players.values():
		if p.team >= 0:
			counts[p.team] += 1
	return counts[0] >= 2 and counts[1] >= 2


func _set_arena(kind: int) -> void:
	arena_kind = kind
	var pools := []
	match kind:
		Tuning.Arena.SLIME:
			pools = Terrain.random_pools(rng, Tuning.SLIME_POOLS)
		Tuning.Arena.BOUNCY:
			pools = Terrain.random_pools(rng, Tuning.MUSHROOM_COUNT, Tuning.MUSHROOM_RADIUS)
		Tuning.Arena.PILLARS:
			pools = Terrain.random_pools(rng, Tuning.PILLAR_COUNT, Tuning.PILLAR_RADIUS)
		Tuning.Arena.DUEL:   # 가운데 경기장 하나 (감옥은 라운드 시작 때)
			pools = Tuning.duel_rings()
	terrain = Terrain.make(kind, pools)
	for p: PlayerState in players.values():
		p.terrain = terrain
	frogs.clear()
	if kind == Tuning.Arena.SLIME:
		for side in [-1, 1]:
			frogs.append({"side": side, "pos": _frog_home(side), "charge": -1.0, "target": 0, "aim": Vector2.ZERO})


## 개구리 자리: 아레나 왼쪽·오른쪽 가장자리 바깥 (아레나가 줄면 같이 다가온다)
func _frog_home(side: int) -> Vector2:
	return Tuning.ARENA_CENTER + Vector2(side * (arena_target + Tuning.FROG_DISTANCE), 0)


## 플레이어끼리 겹치지 않게 살짝 밀어낸다
func _separate_players() -> void:
	var list := players.values()
	for i in list.size():
		var a: PlayerState = list[i]
		if not a.alive:
			continue
		for j in range(i + 1, list.size()):
			var b: PlayerState = list[j]
			if not b.alive:
				continue
			var min_dist := a.radius() + b.radius()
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
		p.in_lava = not p.jailed and Terrain.off_floor(terrain, p.position, arena_radius)
		if p.in_lava and damage_enabled() and (_rewind(p) or _trampoline(p)):   # 되감기·트램펄린: 한 번은 돌아온다
			p.in_lava = false
			continue
		if p.in_lava and damage_enabled():
			if arena_kind == Tuning.Arena.ABYSS:
				p.hp = 0.0   # 낭떠러지: 떨어지면 바로 탈락
			else:
				var dps := Tuning.LAVA_DPS * (Tuning.LAVA_BOOTS_MULT if p.has_aug(Tuning.Aug.LAVA_BOOTS) else 1.0)
				p.hp = maxf(0.0, p.hp - dps * dt)


func _check_deaths() -> void:
	for p: PlayerState in players.values():
		if p.alive and p.hp <= 0.0:
			_kill(p)


func _kill(p: PlayerState) -> void:
	# 불사조 깃털: 라운드마다 한 번, 쓰러지면 가운데에서 다시 일어난다
	if p.has_aug(Tuning.Aug.PHOENIX) and not p.phoenix_used and phase == Phase.FIGHT and not p.jailed and arena_kind != Tuning.Arena.DUEL:
		var from := p.position
		p.phoenix_used = true
		p.position = Tuning.ARENA_CENTER
		p.hp = Tuning.PHOENIX_HP
		p.knock_velocity = Vector2.ZERO
		p.walk_velocity = Vector2.ZERO
		p.shield_time = maxf(p.shield_time, 0.8)
		p.in_lava = false
		p.warp += 1
		p.cancel_move_order()
		if p.buff == Tuning.Buff.BOMB:
			p.buff = Tuning.Buff.NONE
		_emit("phoenix", {"id": p.id, "from": from, "pos": p.position})
		return
	p.alive = false
	p.knock_velocity = Vector2.ZERO
	p.wind = Vector2.ZERO
	p.death_order = _deaths
	var first := _deaths == 0 and phase == Phase.FIGHT
	_deaths += 1
	var killer := p.last_hitter
	var multi := 0
	var streak := 0
	if killer != 0 and killer != p.id and players.has(killer):
		var k: PlayerState = players[killer]
		k.gold += Tuning.GOLD_KILL
		k.round_kills += 1
		k.multi_kills = k.multi_kills + 1 if fight_time - k.last_kill_time <= Tuning.MULTI_KILL_WINDOW else 1
		k.last_kill_time = fight_time
		multi = k.multi_kills
		streak = k.round_kills
		if k.has_aug(Tuning.Aug.FRENZY) and k.alive:   # 광란: 회복 + 잠깐 빨라짐
			k.hp = minf(k.max_hp, k.hp + Tuning.FRENZY_HEAL)
			k.frenzy_time = Tuning.FRENZY_TIME
		roster_dirty = true
	else:
		first = false
	_emit("death", {"id": p.id, "by": killer, "pos": p.position, "lava": p.in_lava, "fall": p.in_lava and arena_kind == Tuning.Arena.ABYSS,
		"multi": multi, "streak": streak, "first": first})
	if arena_kind == Tuning.Arena.DUEL and phase == Phase.FIGHT and not p.jailed:   # 결투장: 감옥에서 다음 팀원이 나온다
		_release_next(p.team)
	p.jailed = false
	if p.has_aug(Tuning.Aug.LAST_WILL):   # 자폭: 탈락한 자리가 펑
		_emit("last_will", {"id": p.id, "pos": p.position})
		_nova(p, p.position, Tuning.LAST_WILL_RADIUS, Tuning.LAST_WILL_KNOCK, 0.0, -11)
	# 복수의 유령: 나를 민 사람에게 날아가 한 대 (바깥쪽으로)
	if p.has_aug(Tuning.Aug.REVENGE) and killer != 0 and killer != p.id and players.has(killer) and players[killer].alive:
		var k2: PlayerState = players[killer]
		var out := (k2.position - Tuning.ARENA_CENTER).normalized()
		_emit("revenge", {"id": p.id, "target": killer, "from": p.position, "to": k2.position})
		_hit(k2, p.id, out if out != Vector2.ZERO else Vector2.RIGHT, Tuning.REVENGE_DAMAGE, Tuning.REVENGE_KNOCK, -7)
	# 둘만 남으면 "결투!" (3명 이상으로 시작한 판에서만)
	if phase == Phase.FIGHT and not _duel_announced and players.size() > 2 and not team_mode:
		var left := players.values().filter(func(o: PlayerState) -> bool: return o.alive)
		if left.size() == 2:
			_duel_announced = true
			_emit("duel", {"a": left[0].id, "b": left[1].id})


func _check_round_end() -> void:
	if phase != Phase.FIGHT:
		return
	var survivors: Array[PlayerState] = []
	for p: PlayerState in players.values():
		if p.alive:
			survivors.append(p)
	round_winner_team = -1
	if team_mode:   # 팀전: 살아남은 사람이 모두 한 팀이면 그 팀 승리 (팀원 모두 1점)
		var teams := {}
		for p in survivors:
			teams[p.team] = true
		if teams.size() > 1:
			return
		round_winner = survivors[0].id if not survivors.is_empty() else 0
		if not survivors.is_empty():
			round_winner_team = survivors[0].team
			team_scores[round_winner_team] += 1
			for p: PlayerState in players.values():
				if p.team == round_winner_team:
					p.score += 1
	else:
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
		p.gold += Tuning.GOLD_ROUND + Tuning.GOLD_PER_PLACE * maxi(outlived, 0) + int(Tuning.job(p.job)["round_gold"])
		var behind := top - p.score
		if behind > 0:
			p.gold += Tuning.GOLD_COMEBACK * behind
			comeback[p.id] = Tuning.GOLD_COMEBACK * behind
		if p.score >= Tuning.WIN_ROUNDS:
			match_winner = p.id
	roster_dirty = true
	_set_phase(Phase.ROUND_END, Tuning.ROUND_END_TIME)
	_emit("round_end", {"winner": round_winner, "cb": comeback, "team": round_winner_team})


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
	p.cooldowns[spell] = Tuning.spell_cooldown(spell, level, branch) * (Tuning.TIME_WARP_CD if p.has_aug(Tuning.Aug.TIME_WARP) else 1.0) * p.job_cooldown(spell)
	if p.has_aug(Tuning.Aug.BERSERK):   # 광전사: 체력이 낮을수록 쿨다운이 빨리
		p.cooldowns[spell] *= 1.0 - Tuning.BERSERK_MAX * (1.0 - clampf(p.hp / p.max_hp, 0.0, 1.0))
	if p.has_aug(Tuning.Aug.CHAOS_STAFF) and rng.randf() < Tuning.CHAOS_CHANCE and phase == Phase.FIGHT:   # 변덕쟁이 지팡이
		var at := p.position + (p.input.cast_aim - p.position).limit_length(150.0)
		meteors.append({"id": _next_event_id, "pos": at, "t": Tuning.METEOR_WARN, "o": p.id})
		_next_event_id += 1
		_emit("chaos", {"id": p.id, "pos": at})
	var xf := p.xform(spell)
	if xf >= 0:
		p.cooldowns[spell] *= float(Tuning.XFORM_CD.get(xf, 1.0))
	_emit("cast", {"id": p.id, "spell": spell, "pos": p.position, "dir": dir, "xf": xf})
	if xf >= 0:   # 스킬 변신: 원래 스킬 대신
		_cast_xform(p, xf, spell, level, branch, dir)
		return
	# 그림자 분신: 화염구·유도탄은 분신들도 같은 방향으로 쏜다 (약하게)
	if spell in [Tuning.Spell.FIREBALL, Tuning.Spell.HOMING]:
		for c in clones:
			if c["owner"] == p.id:
				var cp := _spawn_projectile(p, spell, level, dir, branch)
				cp.position = (c["pos"] as Vector2) + dir * (Tuning.PLAYER_RADIUS + cp.radius + 1.0)
				cp.damage *= Tuning.CLONE_POWER
				cp.knockback *= Tuning.CLONE_POWER
				if spell == Tuning.Spell.HOMING:
					cp.turn_rate = Tuning.spell_stat(spell, "turn_rate", level, branch)
					cp.homing_target = _nearest_enemy(p.id, p.input.cast_aim)
	match spell:
		Tuning.Spell.FIREBALL:
			var shots := [[0.0, 1.0]]
			if p.has_aug(Tuning.Aug.TRIPLE):   # 삼연발: 양옆으로 약한 화염구 2발 더
				shots += [[-Tuning.TRIPLE_ANGLE, Tuning.TRIPLE_SIDE_POWER], [Tuning.TRIPLE_ANGLE, Tuning.TRIPLE_SIDE_POWER]]
			for shot: Array in shots:
				var fb := _spawn_projectile(p, spell, level, dir.rotated(shot[0]), branch)
				fb.damage *= shot[1]
				fb.knockback *= shot[1]
				fb.blast = p.has_aug(Tuning.Aug.FIRE_BLAST)
				fb.pierce = p.has_aug(Tuning.Aug.PIERCE)
				if p.has_aug(Tuning.Aug.CURVE_FB):   # 휘는 화염구
					fb.curve = true
					fb.turn_rate = Tuning.CURVE_TURN
					fb.homing_target = _nearest_enemy(p.id, p.input.cast_aim)
				fb.split = p.has_aug(Tuning.Aug.SPLIT_FB)
				fb.boomerang = p.has_aug(Tuning.Aug.BOOMERANG)
				fb.ice = p.has_aug(Tuning.Aug.ICE_FB)
				fb.max_life = fb.life
				if p.has_aug(Tuning.Aug.RECOIL):
					fb.knockback *= Tuning.RECOIL_POWER
				if p.has_aug(Tuning.Aug.SNOWBALL):   # 눈덩이: 날아갈수록 커진다
					fb.snowball = true
					fb.base_radius = fb.radius
					fb.base_knock = fb.knockback
					fb.max_life = fb.life
		Tuning.Spell.HOMING:
			pass
	if spell == Tuning.Spell.FIREBALL and p.has_aug(Tuning.Aug.RECOIL):   # 반동: 뒤로 튕긴다 (용암 탈출에도 쓸 수 있다)
		p.knock(-dir, Tuning.RECOIL_KNOCK)
	match spell:
		Tuning.Spell.HOMING:
			var angles := [-Tuning.TWIN_HOMING_ANGLE, Tuning.TWIN_HOMING_ANGLE] if p.has_aug(Tuning.Aug.TWIN_HOMING) else [0.0]
			for a: float in angles:
				var proj := _spawn_projectile(p, spell, level, dir.rotated(a), branch)
				proj.turn_rate = Tuning.spell_stat(spell, "turn_rate", level, branch)
				proj.homing_target = _nearest_enemy(p.id, p.input.cast_aim)
				if angles.size() > 1:
					proj.damage *= 0.85
					proj.knockback *= 0.85
		Tuning.Spell.LIGHTNING:
			_cast_lightning(p, level, dir, branch)
		Tuning.Spell.REFLECT:
			p.shield_time = Tuning.spell_stat(spell, "duration", level, branch)
			if p.has_aug(Tuning.Aug.SHIELD_BURST):
				p.shield_burst_timer = p.shield_time
			if p.has_aug(Tuning.Aug.SPIKE_SHIELD):   # 가시 반사막: 켜는 순간 주변을 튕겨낸다
				_nova(p, p.position, Tuning.SPIKE_RADIUS, Tuning.SPIKE_KNOCK, 0.0, Tuning.Spell.REFLECT)
		Tuning.Spell.BLINK:
			if p.has_aug(Tuning.Aug.FART):   # 방귀 점멸: 떠난 자리에 뿡!
				_emit("fart", {"id": p.id, "pos": p.position})
				_nova(p, p.position, Tuning.FART_RADIUS, Tuning.FART_KNOCK, Tuning.FART_DAMAGE, -8)
			if p.has_aug(Tuning.Aug.MINE):   # 지뢰 점멸
				var mine_list := mines.filter(func(m: Dictionary) -> bool: return m["owner"] == p.id)
				if mine_list.size() >= Tuning.MINE_MAX:
					mines.erase(mine_list[0])
				mines.append({"id": _next_event_id, "pos": p.position, "owner": p.id, "life": Tuning.MINE_LIFE, "arm": Tuning.MINE_ARM})
				_next_event_id += 1
			_blink(p, level, dir, branch)
			if p.has_aug(Tuning.Aug.PHASE_WALK):   # 유령 걸음
				p.phase_time = Tuning.PHASE_TIME
				p.knock_velocity = Vector2.ZERO
			if p.has_aug(Tuning.Aug.BLINK_NOVA):   # 착지 충격파
				_nova(p, p.position, Tuning.BLINK_NOVA_RADIUS, Tuning.BLINK_NOVA_KNOCK, Tuning.BLINK_NOVA_DAMAGE, Tuning.Spell.BLINK)


## 둥근 충격파: owner를 뺀 반지름 안의 사람을 바깥으로 민다 (반사막·보호막은 막는다). exclude = 이미 맞은 사람
func _nova(owner: PlayerState, pos: Vector2, radius: float, knock: float, damage: float, spell: int, exclude: int = 0) -> void:
	var owner_id := owner.id if owner else 0
	_emit("nova", {"id": owner_id, "pos": pos, "r": radius, "spell": spell})
	for v: PlayerState in players.values():
		if not v.alive or v.id == owner_id or v.id == exclude:
			continue
		var d := v.position - pos
		var dist := d.length()
		if dist > radius + v.radius():
			continue
		if v.shield_time > 0.0:
			_emit("reflect", {"id": v.id, "pos": v.position})
			continue
		var dir := d / dist if dist > 0.5 else Vector2.from_angle(rng.randf() * TAU)
		var k := knock * (1.0 - 0.35 * clampf(dist / radius, 0.0, 1.0))
		_hit(v, owner_id, dir, damage, k, spell)


## 번개: 즉시 판정되는 직선. 가장 먼저 닿는 한 명만 맞는다. 반사막은 번개를 막는다.
func _cast_lightning(p: PlayerState, level: int, dir: Vector2, branch: int = 0) -> void:
	var s := Tuning.Spell.LIGHTNING
	var from := p.position + dir * Tuning.PLAYER_RADIUS
	var to := from + dir * Tuning.spell_stat(s, "range", level, branch)
	var victim: PlayerState = null
	var best := INF
	for other: PlayerState in players.values():
		if other == p or not other.alive or _same_team(other, p) or other.jailed:
			continue
		var t := Geometry2D.segment_intersects_circle(from, to, other.position, other.radius() + 2.0)
		if t >= 0.0 and t < best:
			best = t
			victim = other
	if arena_kind == Tuning.Arena.DUEL:   # 결투장: 번개는 감옥 벽에 막힌다 (벽은 투사체로만 깬다)
		for side in [-1.0, 1.0]:
			var wx := Tuning.jail_wall_x(0 if side < 0 else 1, Tuning.JAIL_WALLS - 1)
			if (to.x - wx) * side > 0.0 and (from.x - wx) * side <= 0.0 and absf(to.x - from.x) > 0.01:
				var k := (wx - from.x) / (to.x - from.x)
				if victim == null or k < best:
					victim = null
					to = from + (to - from) * k
					best = k
	if victim:
		to = from + (to - from) * best
		if victim.shield_time > 0.0:
			_emit("reflect", {"id": victim.id, "pos": to})
		else:
			_hit(victim, p.id, dir, Tuning.spell_stat(s, "damage", level, branch), Tuning.spell_stat(s, "knockback", level, branch), s)
	_emit("lightning", {"id": p.id, "from": from, "to": to, "hit": victim != null})
	# 연쇄 번개: 맞은 사람 근처의 다른 적에게 한 번 더 튄다
	if victim and victim.shield_time <= 0.0 and p.has_aug(Tuning.Aug.CHAIN):
		var next: PlayerState = null
		var near := Tuning.CHAIN_RANGE
		for other: PlayerState in players.values():
			if other == p or other == victim or not other.alive or other.jailed or _same_team(other, p):
				continue
			var d := other.position.distance_to(victim.position)
			if d < near:
				near = d
				next = other
		if next:
			var cdir := (next.position - victim.position).normalized()
			_emit("lightning", {"id": p.id, "from": victim.position, "to": next.position, "hit": true, "chain": true})
			if next.shield_time > 0.0:
				_emit("reflect", {"id": next.id, "pos": next.position})
			else:
				_hit(next, p.id, cdir, Tuning.spell_stat(s, "damage", level, branch) * Tuning.CHAIN_POWER,
					Tuning.spell_stat(s, "knockback", level, branch) * Tuning.CHAIN_POWER, s)


## 점멸: 조준 지점 쪽으로 순간이동 (최대 사거리까지). 넉백 관성은 그대로 남는다.
func _blink(p: PlayerState, level: int, dir: Vector2, branch: int = 0, range_mult: float = 1.0) -> void:
	var max_range := Tuning.spell_stat(Tuning.Spell.BLINK, "range", level, branch) * range_mult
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
	var me: PlayerState = players.get(owner_id)
	for p: PlayerState in players.values():
		if p.id == owner_id or not p.alive or _same_team(p, me) or p.jailed:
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
		if proj.kind == Tuning.Spell.HOMING or proj.curve:
			_steer(proj, dt)
		if proj.snowball:   # 눈덩이 화염구: 날아간 만큼 커지고 세진다
			var k := clampf(1.0 - proj.life / maxf(proj.max_life, 0.01), 0.0, 1.0)
			proj.radius = proj.base_radius * (1.0 + Tuning.SNOWBALL_GROW * k)
			proj.knockback = proj.base_knock * (1.0 + Tuning.SNOWBALL_POWER * k)
		var prev_pos := proj.position
		proj.position += proj.velocity * dt
		proj.life -= dt
		if arena_kind == Tuning.Arena.DUEL and _hit_jail_wall(proj, prev_pos):   # 감옥 벽 한 겹이 깨진다
			proj.dead = true
			_emit("clash", {"pos": proj.position})
			continue
		if Terrain.hits_pillar(terrain, proj.position, proj.radius):   # 돌기둥에 막힌다
			proj.dead = true
			_emit("clash", {"pos": proj.position})
			continue
		if proj.boomerang and not proj.returned and proj.life <= 0.0 and players.has(proj.owner):   # 부메랑: 주인에게 되돌아온다
			proj.returned = true
			proj.life = proj.max_life
			proj.velocity = ((players[proj.owner] as PlayerState).position - proj.position).normalized() * proj.velocity.length()
			proj.hit_ids.clear()
			_emit("boomerang", {"pos": proj.position})
			continue
		if proj.life <= 0.0 or not Rect2(Vector2.ZERO, Tuning.WORLD_SIZE).grow(20.0).has_point(proj.position):
			proj.dead = true
			if proj.bomb:   # 튕튕 폭탄: 끝에서 크게 펑
				_emit("bomb_land", {"pos": proj.position, "id": proj.owner})
				_nova(players.get(proj.owner), proj.position, Tuning.BOUNCE_RADIUS, proj.knockback, proj.damage, -12)
				continue
			if proj.grav:
				_make_gravity(proj)
				continue
			if proj.split and not proj.child and proj.life <= 0.0:
				_split(proj, 0)
			_emit("fizzle", {"pos": proj.position, "spell": proj.kind})
			if proj.blast and proj.life <= 0.0:
				_nova(players.get(proj.owner), proj.position, Tuning.FIRE_BLAST_RADIUS, Tuning.FIRE_BLAST_KNOCK, Tuning.FIRE_BLAST_DAMAGE, Tuning.Spell.FIREBALL)

	# 2) 투사체끼리 부딪히면 둘 다 소멸 (같은 사람이 쏜 건 통과)
	for i in projectiles.size():
		var a := projectiles[i]
		if a.dead:
			continue
		for j in range(i + 1, projectiles.size()):
			var b := projectiles[j]
			if b.dead or a.owner == b.owner or a.bomb or b.bomb or _same_team(players.get(a.owner), players.get(b.owner)):   # 튕튕 폭탄은 공중, 같은 팀은 안 부딪힌다
				continue
			if a.position.distance_to(b.position) < a.radius + b.radius:
				a.dead = true
				b.dead = true
				_emit("clash", {"pos": (a.position + b.position) * 0.5})
				break

	# 3) 다른 사람이 쏜 투사체가 분신에 맞으면 분신이 펑 (투사체도 사라짐)
	for proj in projectiles:
		if proj.dead:
			continue
		for c in clones:
			if c.get("dead", false) or c["owner"] == proj.owner:
				continue
			if proj.position.distance_to(c["pos"]) < proj.radius + Tuning.PLAYER_RADIUS:
				c["dead"] = true
				proj.dead = true
				_emit("clone_pop", {"pos": c["pos"], "owner": c["owner"]})
				break
	clones = clones.filter(func(c: Dictionary) -> bool: return not c.get("dead", false))

	# 4) 플레이어 명중
	for proj in projectiles:
		if proj.dead:
			continue
		for p: PlayerState in players.values():
			if proj.bomb or not p.alive or p.id == proj.owner or _same_team(p, players.get(proj.owner)) or p.id in proj.hit_ids or p.buff == Tuning.Buff.GHOST or p.phase_time > 0.0:   # 유령·튕튕 폭탄은 통과
				continue
			if proj.position.distance_to(p.position) < proj.radius + p.radius():
				if p.jailed:   # 감옥에서 맞으면 바로 탈락
					p.last_hitter = proj.owner
					p.hp = 0.0
					proj.dead = true
					_emit("hit", {"id": p.id, "by": proj.owner, "pos": p.position, "dir": proj.velocity.normalized(), "dmg": 99.0, "spell": proj.kind, "crit": true})
					_emit("jail_hit", {"id": p.id, "by": proj.owner, "pos": p.position})
					break
				if p.shield_time > 0.0 or (p.has_aug(Tuning.Aug.MIRROR) and rng.randf() < Tuning.MIRROR_CHANCE):   # 거울 피부: 가끔 저절로 반사
					_reflect(proj, p)
				else:
					if proj.grav:   # 중력장 구슬: 맞은 자리에 중력장
						_make_gravity(proj)
						proj.dead = true
						break
					_hit(p, proj.owner, proj.velocity.normalized(), proj.damage, proj.knockback, proj.kind)
					_on_projectile_hit(proj, p)
					if proj.blast:
						_nova(players.get(proj.owner), proj.position, Tuning.FIRE_BLAST_RADIUS, Tuning.FIRE_BLAST_KNOCK, Tuning.FIRE_BLAST_DAMAGE, Tuning.Spell.FIREBALL, p.id)
					if proj.pierce:   # 관통: 계속 날아간다 (조금 약해짐)
						proj.hit_ids.append(p.id)
						proj.damage *= Tuning.PIERCE_POWER
						proj.knockback *= Tuning.PIERCE_POWER
						continue
					proj.dead = true
				break

	projectiles = projectiles.filter(func(proj: Projectile) -> bool: return not proj.dead)


## 맞은 순간 증강: 얼음 화염구·분열·블랙홀 유도탄·위치 교환탄
func _make_gravity(proj: Projectile) -> void:
	vortices.append({"id": _next_event_id, "pos": proj.position, "owner": proj.owner, "life": Tuning.GRAVITY_TIME,
		"range": Tuning.GRAVITY_RANGE, "pull": Tuning.GRAVITY_PULL})
	_next_event_id += 1
	_emit("vortex", {"pos": proj.position, "big": true})


func _on_projectile_hit(proj: Projectile, victim: PlayerState) -> void:
	var owner: PlayerState = players.get(proj.owner)
	if proj.ice:
		victim.frozen_time = maxf(victim.frozen_time, Tuning.ICE_FB_TIME)
		victim.walk_velocity = Vector2.ZERO
	if proj.split and not proj.child:
		_split(proj, victim.id)
	if owner == null or proj.kind != Tuning.Spell.HOMING:
		return
	if owner.has_aug(Tuning.Aug.BLACKHOLE):
		vortices.append({"id": _next_event_id, "pos": proj.position, "owner": owner.id, "life": Tuning.BLACKHOLE_TIME})
		_next_event_id += 1
		_emit("vortex", {"pos": proj.position})
	if owner.has_aug(Tuning.Aug.SWAP_SHOT) and owner.alive and victim.alive:
		var a := owner.position
		owner.position = victim.position
		victim.position = a
		for q: PlayerState in [owner, victim]:
			q.warp += 1
			q.cancel_move_order()
		_emit("swap", {"a": owner.id, "b": victim.id, "pa": owner.position, "pb": victim.position})
		owner.shield_time = maxf(owner.shield_time, 0.6)   # 바꾼 직후 잠깐 보호 (적진 한가운데로 가니까)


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


# ─────────────────────────── 신비 상자 2탄 · 웃긴 증강 (M16) ───────────────────────────

## 분신 소환 (그림자 분신 상자·도플갱어 증강)
func _start_clones(p: PlayerState, time: float) -> void:
	_clear_clones(p.id)
	p.buff = Tuning.Buff.CLONES
	p.buff_time = time
	for i in Tuning.CLONE_COUNT:
		var off := Vector2.from_angle(TAU * i / Tuning.CLONE_COUNT + PI / 4.0) * Tuning.CLONE_SPREAD
		clones.append({"id": _next_event_id, "owner": p.id, "off": off, "pos": p.position, "life": time, "max": time})
		_next_event_id += 1


## 전투가 시작되는 순간: 도플갱어(분신과 함께), 산타(내 앞에 상자)
func _on_fight_start() -> void:
	for p: PlayerState in players.values():
		if not p.alive:
			continue
		if p.has_aug(Tuning.Aug.DOPPEL):
			_start_clones(p, Tuning.DOPPEL_TIME)
			_emit("doppel", {"id": p.id, "pos": p.position})
		if p.has_aug(Tuning.Aug.SANTA) and events_enabled:
			var toward := (Tuning.ARENA_CENTER - p.position).normalized()
			_drop_supply_at(p.position + toward * 34.0)
			_emit("santa", {"id": p.id, "pos": p.position})


## 즉시 끝나는 상자들 (자리 바꾸기·회오리·얼음땡·폭죽·황금)
func _instant_box(p: PlayerState, kind: int) -> void:
	match kind:
		Tuning.Buff.SWAP:   # 아무나 한 명과 자리 바꾸기
			var others: Array = players.values().filter(func(o: PlayerState) -> bool: return o != p and o.alive and not o.jailed)
			if others.is_empty():
				return
			var o: PlayerState = others[rng.randi() % others.size()]
			var a := p.position
			p.position = o.position
			o.position = a
			for q: PlayerState in [p, o]:
				q.warp += 1
				q.cancel_move_order()
				q.knock_velocity = Vector2.ZERO
			_emit("swap", {"a": p.id, "b": o.id, "pa": p.position, "pb": o.position})
		Tuning.Buff.TORNADO:
			var dir := Vector2.from_angle(rng.randf() * TAU)
			tornadoes.append({"id": _next_event_id, "pos": p.position + dir * 20.0, "vel": dir * Tuning.TORNADO_SPEED,
				"life": Tuning.TORNADO_LIFE, "owner": p.id, "age": 0.0, "cd": {}})
			_next_event_id += 1
		Tuning.Buff.FREEZE:   # 나 빼고 모두 얼음!
			for o: PlayerState in players.values():
				if o != p and o.alive and o.buff != Tuning.Buff.GHOST:
					o.frozen_time = Tuning.FREEZE_TIME
					o.walk_velocity = Vector2.ZERO
			_emit("freeze", {"id": p.id})
		Tuning.Buff.CONFETTI:   # 빵빠레: 아프지 않게 다 날려 보낸다
			_nova(p, p.position, Tuning.CONFETTI_RADIUS, Tuning.CONFETTI_KNOCK, 0.0, -3)
			_emit("confetti", {"id": p.id, "pos": p.position})
		Tuning.Buff.GOLD:
			p.gold += Tuning.GOLD_BOX
			roster_dirty = true


## 신비 상자 2탄·웃긴 증강의 매 틱 처리 + 끌어당기는 힘(바람 칸에 더한다 → 참가자 예측도 같게)
func _update_box_effects(dt: float) -> void:
	var pull := {}   ## {id: Vector2}
	for p: PlayerState in players.values():
		if not p.alive:
			continue
		match p.buff:
			Tuning.Buff.ROCKET:   # 펑! 바라보는 쪽으로 튀어나간다
				p.rocket_timer -= dt
				if p.rocket_timer <= 0.0:
					p.rocket_timer = Tuning.ROCKET_INTERVAL
					var f := Vector2.from_angle(p.facing)
					p.knock(f, Tuning.ROCKET_KNOCK)
					_emit("rocket", {"id": p.id, "pos": p.position, "dir": f})
			Tuning.Buff.JELLY:   # 닿은 사람을 띠용
				for o: PlayerState in players.values():
					if o == p or not o.alive or p.jelly_cd.has(o.id):
						continue
					var d := o.position - p.position
					if d.length() < p.radius() + o.radius() + 2.0:
						var n := d.normalized() if d.length() > 0.5 else Vector2.RIGHT
						p.jelly_cd[o.id] = Tuning.JELLY_COOLDOWN
						o.knock(n, Tuning.JELLY_KNOCK)
						o.last_hitter = p.id
						p.knock(-n, Tuning.JELLY_SELF)
						_emit("boing", {"id": p.id, "pos": (p.position + o.position) * 0.5})
			Tuning.Buff.SNEEZE:   # 에… 에… 에취!
				if p.buff_time <= 0.05:
					_sneeze(p)
			Tuning.Buff.CHARM:   # 가장 가까운 적에게 끌려간다
				var t: PlayerState = players.get(_nearest_enemy(p.id, p.position))
				if t:
					pull[p.id] = (pull.get(p.id, Vector2.ZERO) as Vector2) + (t.position - p.position).normalized() * Tuning.CHARM_PULL
			Tuning.Buff.MAGNET:   # 주변 사람을 나에게
				for o: PlayerState in players.values():
					if o != p and o.alive and o.position.distance_to(p.position) < Tuning.MAGNET_RANGE:
						pull[o.id] = (pull.get(o.id, Vector2.ZERO) as Vector2) + (p.position - o.position).normalized() * Tuning.MAGNET_PULL
		# 증강: 쿵쿵 발걸음 · 바나나 투척 · 개구리 친구
		if p.has_aug(Tuning.Aug.STOMP):
			p.stomp_timer -= dt
			if p.stomp_timer <= 0.0:
				p.stomp_timer = Tuning.STOMP_INTERVAL
				_nova(p, p.position, Tuning.STOMP_RADIUS, Tuning.STOMP_KNOCK, 0.0, -4)
		if p.has_aug(Tuning.Aug.BANANA_DROP):
			p.banana_timer -= dt
			if p.banana_timer <= 0.0:
				p.banana_timer = Tuning.BANANA_DROP_INTERVAL
				var mine := peels.filter(func(b: Dictionary) -> bool: return b["owner"] == p.id)
				if mine.size() >= Tuning.BANANA_PEEL_MAX:
					peels.erase(mine[0])
				peels.append({"id": _next_event_id, "pos": p.position - Vector2.from_angle(p.facing) * 10.0, "owner": p.id, "life": Tuning.BANANA_PEEL_LIFE})
				_next_event_id += 1
		if p.has_aug(Tuning.Aug.FROG_PAL):
			_update_pet(p, dt)
	# 바나나 껍질: 다른 사람이 밟으면 미끌 (이미 다른 강화가 있으면 그것만 날아감)
	for b in peels:
		b["life"] -= dt
		if b["life"] <= 0.0 or (b["pos"] as Vector2).distance_to(Tuning.ARENA_CENTER) > arena_radius:
			b["dead"] = true
			continue
		for o: PlayerState in players.values():
			if o.alive and o.id != b["owner"] and o.position.distance_to(b["pos"]) < 8.0 + o.radius():
				b["dead"] = true
				if o.buff == Tuning.Buff.NONE:
					o.buff = Tuning.Buff.BANANA
					o.buff_time = Tuning.BANANA_SLIP_TIME
				o.knock(o.walk_velocity.normalized() if o.walk_velocity.length() > 1.0 else Vector2.from_angle(o.facing), 120.0)
				o.last_hitter = int(b["owner"])
				_emit("slip", {"id": o.id, "pos": o.position})
				break
	peels = peels.filter(func(b: Dictionary) -> bool: return not b.get("dead", false))
	# 회오리: 돌아다니며 빨아들이고, 가운데에 닿으면 휙 날려 보낸다
	for t in tornadoes:
		t["life"] -= dt
		t["age"] += dt
		var pos: Vector2 = t["pos"]
		if rng.randf() < dt * 0.8:   # 가끔 방향을 바꾼다
			t["vel"] = (t["vel"] as Vector2).rotated(rng.randf_range(-1.2, 1.2))
		if pos.distance_to(Tuning.ARENA_CENTER) > arena_radius * 0.8:   # 아레나 밖으로는 안 나간다
			t["vel"] = (Tuning.ARENA_CENTER - pos).normalized() * Tuning.TORNADO_SPEED
		t["pos"] = pos + (t["vel"] as Vector2) * dt
		var cd: Dictionary = t["cd"]
		for k: int in cd.keys():
			cd[k] = float(cd[k]) - dt
			if cd[k] <= 0.0:
				cd.erase(k)
		for o: PlayerState in players.values():
			if not o.alive or (o.id == t["owner"] and t["age"] < Tuning.TORNADO_OWNER_SAFE):
				continue
			var d: Vector2 = (t["pos"] as Vector2) - o.position
			if d.length() < Tuning.TORNADO_FLING_RANGE + o.radius() and not cd.has(o.id):
				cd[o.id] = Tuning.TORNADO_HIT_COOLDOWN
				var out := Vector2.from_angle(rng.randf() * TAU)
				_hit(o, int(t["owner"]) if o.id != t["owner"] else 0, out, Tuning.TORNADO_DAMAGE, Tuning.TORNADO_FLING, -5)
				_emit("tornado_fling", {"id": o.id, "pos": o.position})
			elif d.length() < Tuning.TORNADO_PULL_RANGE:
				pull[o.id] = (pull.get(o.id, Vector2.ZERO) as Vector2) + d.normalized() * Tuning.TORNADO_PULL
		if t["life"] <= 0.0:
			t["dead"] = true
			_emit("tornado_end", {"pos": t["pos"]})
	tornadoes = tornadoes.filter(func(t: Dictionary) -> bool: return not t.get("dead", false))
	_update_weird_augments(dt, pull)
	_update_charges(dt)
	if arena_kind == Tuning.Arena.CAROUSEL and hazards_enabled:   # 회전목마: 가장자리일수록 옆으로 흘러간다
		for p: PlayerState in players.values():
			if p.alive:
				var off := p.position - Tuning.ARENA_CENTER
				pull[p.id] = (pull.get(p.id, Vector2.ZERO) as Vector2) + off.orthogonal().normalized() * Tuning.CAROUSEL_SPEED * clampf(off.length() / Tuning.ARENA_RADIUS, 0.0, 1.2)
	# 끌어당기는 힘은 빙판 바람과 합쳐 wind 칸으로 (이동 규칙이 쓰고, 스냅샷 wd로 참가자 예측도 같게)
	for p: PlayerState in players.values():
		p.wind = (_ice_wind + (pull.get(p.id, Vector2.ZERO) as Vector2)) if p.alive and p.buff != Tuning.Buff.GHOST and not p.jailed else Vector2.ZERO
		if p.in_lava and p.wind != Vector2.ZERO:   # 용암 위: 발판 반대쪽으로 끌리는 힘이 걷기를 못 이기게 (갇혀서 못 돌아오는 일 방지)
			var inward := _inward(p.position)
			var cap := Tuning.PLAYER_SPEED * p.aug_speed() * float(p.body()[2]) * Tuning.LAVA_PULL_CAP
			var away := -p.wind.dot(inward)
			if away > cap:
				p.wind += inward * (away - cap)


## 용암에서 가장 가까운 발판으로 돌아가는 방향 (도넛 구멍이면 바깥쪽, 결투장이면 가장 가까운 경기장)
func _inward(pos: Vector2) -> Vector2:
	if Terrain.in_hole(terrain, pos, arena_radius):
		var out := pos - Tuning.ARENA_CENTER
		return out.normalized() if out.length() > 0.5 else Vector2.RIGHT
	var home := Terrain.nearest_ring(terrain, pos, arena_radius)
	var d := Vector2(home.x, home.y) - pos
	return d.normalized() if d.length() > 0.5 else Vector2.ZERO


## 재채기: 앞쪽 부채꼴을 날리고 나는 뒤로
func _sneeze(p: PlayerState) -> void:
	p.buff = Tuning.Buff.NONE
	p.buff_time = 0.0
	var f := Vector2.from_angle(p.facing)
	_emit("sneeze", {"id": p.id, "pos": p.position, "dir": f})
	for o: PlayerState in players.values():
		if o == p or not o.alive:
			continue
		var d := o.position - p.position
		if d.length() < Tuning.SNEEZE_RANGE + o.radius() and absf(angle_difference(f.angle(), d.angle())) < Tuning.SNEEZE_ANGLE:
			if o.shield_time > 0.0:
				_emit("reflect", {"id": o.id, "pos": o.position})
				continue
			_hit(o, p.id, d.normalized(), 0.0, Tuning.SNEEZE_KNOCK, -6)
	p.knock(-f, Tuning.SNEEZE_SELF)


## 개구리 친구: 내 뒤를 졸졸 따라오다가 가까운 적에게 독을 뱉는다 (내 투사체라 처치 크레딧은 내 것)
func _update_pet(p: PlayerState, dt: float) -> void:
	var goal := p.position - Vector2.from_angle(p.facing) * 16.0 + Vector2(0, 6)
	var pos: Vector2 = pets.get(p.id, goal)
	pets[p.id] = pos.lerp(goal, 1.0 - exp(-dt * 5.0))
	p.frog_timer -= dt
	if p.frog_timer > 0.0:
		return
	var target: PlayerState = players.get(_nearest_enemy(p.id, pets[p.id]))
	if target == null or target.position.distance_to(pets[p.id]) > Tuning.FROG_PAL_RANGE:
		p.frog_timer = 0.5
		return
	p.frog_timer = Tuning.FROG_PAL_INTERVAL
	var from: Vector2 = pets[p.id]
	var dir := (target.position - from).normalized()
	var proj := Projectile.new()
	proj.id = _next_projectile_id
	_next_projectile_id += 1
	proj.owner = p.id
	proj.kind = Tuning.FROG_KIND
	proj.radius = Tuning.FROG_SPIT_RADIUS
	proj.position = from + dir * 8.0
	proj.velocity = dir * Tuning.FROG_SPIT_SPEED
	proj.damage = Tuning.FROG_PAL_DAMAGE
	proj.knockback = Tuning.FROG_PAL_KNOCK
	proj.life = Tuning.FROG_PAL_RANGE / Tuning.FROG_SPIT_SPEED
	projectiles.append(proj)
	_emit("frog_spit", {"side": 0, "pos": from, "dir": dir})


## 트램펄린: 라운드마다 한 번, 용암(낭떠러지)에 처음 나가면 가운데로 띠용
func _trampoline(p: PlayerState) -> bool:
	if not p.has_aug(Tuning.Aug.TRAMPOLINE) or p.trampoline_used or phase != Phase.FIGHT:
		return false
	p.trampoline_used = true
	p.knock_velocity = Vector2.ZERO
	p.knock((Tuning.ARENA_CENTER - p.position).normalized(), Tuning.TRAMPOLINE_KNOCK)
	_emit("trampoline", {"id": p.id, "pos": p.position})
	return true


# ─────────────────────────── 유별난 증강 (M17) ───────────────────────────

## 매 틱: 먹구름·반사막 폭발·되감기 기록·지진·블랙홀·지뢰·보물 사냥꾼. 끌어당기는 힘은 pull에 더한다
func _update_weird_augments(dt: float, pull: Dictionary) -> void:
	for p: PlayerState in players.values():
		if not p.alive:
			continue
		if p.has_aug(Tuning.Aug.STORM_CLOUD):   # 먹구름: 가까운 적에게 하늘 번개
			p.storm_timer -= dt
			if p.storm_timer <= 0.0:
				p.storm_timer = Tuning.STORM_INTERVAL
				var t: PlayerState = players.get(_nearest_enemy(p.id, p.position))
				if t and t.position.distance_to(p.position) < Tuning.STORM_RANGE:
					_emit("storm_strike", {"id": p.id, "pos": t.position})
					if t.shield_time > 0.0:
						_emit("reflect", {"id": t.id, "pos": t.position})
					else:
						var out := (t.position - p.position).normalized()
						_hit(t, p.id, out if out != Vector2.ZERO else Vector2.RIGHT, Tuning.STORM_DAMAGE, Tuning.STORM_KNOCK, Tuning.Spell.LIGHTNING)
		if p.shield_burst_timer >= 0.0:   # 반사막 폭발
			p.shield_burst_timer -= dt
			if p.shield_burst_timer < 0.0:
				_nova(p, p.position, Tuning.SHIELD_BURST_RADIUS, Tuning.SHIELD_BURST_KNOCK, 0.0, Tuning.Spell.REFLECT)
		if p.has_aug(Tuning.Aug.REWIND):   # 시간 되감기: 0.1초마다 자리 기록, 체력이 바닥이면 되감기
			p.rewind_sample -= dt
			if p.rewind_sample <= 0.0:
				p.rewind_sample = 0.1
				p.rewind_hist.append(p.position)
				if p.rewind_hist.size() > int(Tuning.REWIND_SECONDS * 10.0) + 1:
					p.rewind_hist.pop_front()
			if p.hp <= Tuning.REWIND_HP and damage_enabled():
				_rewind(p)
		if p.has_aug(Tuning.Aug.EARTHQUAKE) and not p.quake_done and fight_time >= Tuning.EARTHQUAKE_AT:   # 지진
			p.quake_done = true
			_emit("quake", {"id": p.id})
			for o: PlayerState in players.values():
				if o != p and o.alive:
					_hit(o, p.id, Vector2.from_angle(rng.randf() * TAU), 0.0, Tuning.EARTHQUAKE_KNOCK, -9)
		if p.has_aug(Tuning.Aug.BOX_MAGNET):   # 보물 사냥꾼: 떨어진 상자가 나에게 끌려온다
			for pk in pickups:
				if float(pk["fall"]) <= 0.0 and (pk["pos"] as Vector2).distance_to(p.position) < Tuning.BOX_MAGNET_RANGE:
					pk["pos"] = (pk["pos"] as Vector2).move_toward(p.position, Tuning.BOX_MAGNET_SPEED * dt)
	# 블랙홀: 주변을 빨아들인다 (주인은 빼고)
	for v in vortices:
		v["life"] -= dt
		for o: PlayerState in players.values():
			if not o.alive or o.id == v["owner"]:
				continue
			var d: Vector2 = (v["pos"] as Vector2) - o.position
			if d.length() < float(v.get("range", Tuning.BLACKHOLE_RANGE)) and d.length() > 2.0:
				pull[o.id] = (pull.get(o.id, Vector2.ZERO) as Vector2) + d.normalized() * float(v.get("pull", Tuning.BLACKHOLE_PULL))
				o.last_hitter = int(v["owner"])
		if v["life"] <= 0.0:
			v["dead"] = true
	vortices = vortices.filter(func(v: Dictionary) -> bool: return not v.get("dead", false))
	# 지뢰: 놓고 잠깐 뒤부터, 다른 사람이 밟으면 펑
	for m in mines:
		m["life"] -= dt
		m["arm"] -= dt
		if m["life"] <= 0.0 or (m["pos"] as Vector2).distance_to(Tuning.ARENA_CENTER) > arena_radius:
			m["dead"] = true
			continue
		if m["arm"] > 0.0:
			continue
		for o: PlayerState in players.values():
			if o.alive and o.id != m["owner"] and o.position.distance_to(m["pos"]) < 9.0 + o.radius():
				m["dead"] = true
				_emit("mine", {"id": m["owner"], "pos": m["pos"]})
				_nova(players.get(m["owner"]), m["pos"], Tuning.MINE_RADIUS, Tuning.MINE_KNOCK, Tuning.MINE_DAMAGE, -10)
				break
	mines = mines.filter(func(m: Dictionary) -> bool: return not m.get("dead", false))


## 시간 되감기: 라운드마다 한 번, 2초 전 자리로 (넉백도 없앤다)
func _rewind(p: PlayerState) -> bool:
	if not p.has_aug(Tuning.Aug.REWIND) or p.rewind_used or p.rewind_hist.is_empty() or phase != Phase.FIGHT:
		return false
	p.rewind_used = true
	var from := p.position
	p.position = p.rewind_hist[0]
	p.knock_velocity = Vector2.ZERO
	p.walk_velocity = Vector2.ZERO
	p.hp = maxf(p.hp, Tuning.REWIND_HP + 10.0)
	p.warp += 1
	p.cancel_move_order()
	_emit("rewind", {"id": p.id, "from": from, "to": p.position})
	return true


## 분열 화염구: 대각선 4방향으로 작은 화염구
func _split(proj: Projectile, exclude: int) -> void:
	var owner: PlayerState = players.get(proj.owner)
	if owner == null:
		return
	var dir := proj.velocity.normalized()
	_emit("split", {"pos": proj.position})
	for i in 4:
		var c := Projectile.new()
		c.id = _next_projectile_id
		_next_projectile_id += 1
		c.owner = proj.owner
		c.kind = Tuning.Spell.FIREBALL
		c.child = true
		c.radius = proj.radius * 0.7
		c.position = proj.position
		c.velocity = dir.rotated(PI / 4.0 + i * PI / 2.0) * proj.velocity.length()
		c.damage = proj.damage * Tuning.SPLIT_POWER
		c.knockback = proj.knockback * Tuning.SPLIT_POWER
		c.life = Tuning.SPLIT_LIFE
		if exclude != 0:
			c.hit_ids.append(exclude)
		projectiles.append(c)


# ─────────────────────────── 스킬 변신 (M18) ───────────────────────────

## 키 하나의 스킬이 완전히 다른 스킬로 (Q 튕튕 폭탄·중력장, E 번개 폭풍·고리, R 미사일 떼·거대 유도탄, F 극한의 공격·박치기, Space 연속·대도약)
func _cast_xform(p: PlayerState, xf: int, spell: int, level: int, branch: int, dir: Vector2) -> void:
	var power := Tuning.spell_power(level)
	match xf:
		Tuning.Aug.Q_BOUNCE:
			var b := _spawn_projectile(p, Tuning.Spell.FIREBALL, level, dir, branch)
			b.bomb = true
			b.velocity = dir * Tuning.BOUNCE_SPEED
			b.life = Tuning.BOUNCE_LIFE
			b.max_life = Tuning.BOUNCE_LIFE
			b.damage = Tuning.BOUNCE_DAMAGE * power
			b.knockback = Tuning.BOUNCE_KNOCK * power
		Tuning.Aug.Q_GRAVITY:
			var g := _spawn_projectile(p, Tuning.Spell.FIREBALL, level, dir, branch)
			g.grav = true
			g.velocity = dir * Tuning.GRAVITY_SPEED
			g.life = Tuning.GRAVITY_LIFE
			g.damage = 0.0
			g.knockback = 0.0
		Tuning.Aug.E_STORM:
			var at := p.position + (p.input.cast_aim - p.position).limit_length(Tuning.spell_stat(spell, "range", level, branch))
			for i in Tuning.ESTORM_COUNT:
				var off := Vector2.ZERO if i == 0 else Vector2.from_angle(TAU * i / (Tuning.ESTORM_COUNT - 1) + rng.randf()) * Tuning.ESTORM_SPREAD
				meteors.append({"id": _next_event_id, "pos": at + off, "t": Tuning.ESTORM_WARN + i * 0.12, "b": true, "o": p.id})
				_next_event_id += 1
		Tuning.Aug.E_RING:
			_nova(p, p.position, Tuning.ERING_RADIUS, Tuning.ERING_KNOCK * power, Tuning.ERING_DAMAGE * power, Tuning.Spell.LIGHTNING)
		Tuning.Aug.R_SWARM:
			for i in Tuning.SWARM_COUNT:
				var a := lerpf(-Tuning.SWARM_SPREAD, Tuning.SWARM_SPREAD, float(i) / (Tuning.SWARM_COUNT - 1))
				var m := _spawn_projectile(p, Tuning.Spell.HOMING, level, dir.rotated(a), branch)
				m.turn_rate = Tuning.spell_stat(Tuning.Spell.HOMING, "turn_rate", level, branch) * 1.3
				m.homing_target = _nearest_enemy(p.id, p.input.cast_aim)
				m.radius *= 0.6
				m.velocity *= 1.2
				m.damage *= Tuning.SWARM_POWER
				m.knockback *= Tuning.SWARM_POWER
		Tuning.Aug.R_GIANT:
			var big := _spawn_projectile(p, Tuning.Spell.HOMING, level, dir, branch)
			big.turn_rate = Tuning.spell_stat(Tuning.Spell.HOMING, "turn_rate", level, branch) * 0.7
			big.homing_target = _nearest_enemy(p.id, p.input.cast_aim)
			big.radius *= Tuning.RGIANT_RADIUS
			big.velocity *= Tuning.RGIANT_SPEED
			big.life /= Tuning.RGIANT_SPEED
			big.damage *= 1.5
			big.knockback *= Tuning.RGIANT_POWER
		Tuning.Aug.F_ULTIMATE:
			_emit("ult", {"id": p.id, "pos": p.position, "dir": dir})
			for o: PlayerState in players.values():
				if o == p or not o.alive or _same_team(o, p):
					continue
				var d := o.position - p.position
				if d.length() < Tuning.ULT_RANGE + o.radius() and absf(angle_difference(dir.angle(), d.angle())) < Tuning.ULT_ANGLE:
					_hit(o, p.id, d.normalized(), Tuning.ULT_DAMAGE * power, Tuning.ULT_KNOCK * power, Tuning.Spell.REFLECT)
		Tuning.Aug.F_CHARGE:
			p.knock_velocity = dir * Tuning.CHARGE_SPEED
			p.charge_time = Tuning.CHARGE_TIME
			p.charge_dir = dir
			p.charge_hit.clear()
			_emit("charge", {"id": p.id, "pos": p.position, "dir": dir})
		Tuning.Aug.B_MULTI:
			_blink(p, level, dir, branch, Tuning.BMULTI_RANGE)
		Tuning.Aug.B_JUMP:
			_blink(p, level, dir, branch, Tuning.BJUMP_RANGE)
			_nova(p, p.position, Tuning.BJUMP_RADIUS, Tuning.BJUMP_KNOCK, 4.0, Tuning.Spell.BLINK)


## 팀전: 같은 팀인가 (개인전은 항상 false)
func _same_team(a: PlayerState, b: PlayerState) -> bool:
	return a != null and b != null and a.team >= 0 and a.team == b.team


## 몸통 박치기 중: 부딪힌 적을 날린다
func _update_charges(dt: float) -> void:
	for p: PlayerState in players.values():
		if p.charge_time <= 0.0 or not p.alive:
			continue
		p.charge_time -= dt
		for o: PlayerState in players.values():
			if o == p or not o.alive or p.charge_hit.has(o.id) or _same_team(o, p):
				continue
			if o.position.distance_to(p.position) < p.radius() + o.radius() + 5.0:
				p.charge_hit[o.id] = true
				_hit(o, p.id, p.charge_dir, Tuning.CHARGE_DAMAGE, Tuning.CHARGE_KNOCK, Tuning.Spell.REFLECT)
				_emit("boing", {"id": p.id, "pos": o.position})


# ─────────────────────────── 보급 · 운석 ───────────────────────────

func _update_events(dt: float) -> void:
	if phase != Phase.FIGHT:
		for p: PlayerState in players.values():   # 전투가 끝나면 끌려가거나 떠밀리지 않게
			p.wind = Vector2.ZERO
		return
	fight_time += dt
	_update_clones(dt)
	_update_bombs()
	_update_augments(dt)
	if hazards_enabled:
		_update_wind(dt)
		_update_frogs(dt)
		_update_redlight(dt)
		_update_map_events(dt)
	_update_box_effects(dt)
	if not events_enabled:
		_tick_meteors(dt)   # 소환한 운석은 보급·운석비를 꺼도 떨어진다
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
			var pick := Tuning.SUPPLY_PICK_RADIUS * (Tuning.BOX_MAGNET_PICK if p.has_aug(Tuning.Aug.BOX_MAGNET) else 1.0)
			if p.alive and p.position.distance_to(pos) < pick + p.radius():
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
	_tick_meteors(dt)


## 뇌우 맵: 노란 예고 원 → 번개 (작고 빠르다)
func _bolt_impact(pos: Vector2, owner_id: int = 0) -> void:
	_emit("thunder", {"pos": pos})
	for p: PlayerState in players.values():
		if not p.alive or p.id == owner_id:
			continue
		var d := p.position - pos
		if d.length() > Tuning.STORM_BOLT_RADIUS + p.radius():
			continue
		if p.shield_time > 0.0:
			_emit("reflect", {"id": p.id, "pos": p.position})
			continue
		_hit(p, owner_id, d.normalized() if d.length() > 0.5 else Vector2.from_angle(rng.randf() * TAU), Tuning.STORM_BOLT_DAMAGE, Tuning.STORM_BOLT_KNOCK, Tuning.Spell.LIGHTNING)


## 새 맵 기믹: 통통 버섯(밟으면 띠용), 뇌우(번개 예고)
func _update_map_events(dt: float) -> void:
	if arena_kind == Tuning.Arena.BOUNCY:
		for p: PlayerState in players.values():
			if not p.alive or p.pad_cd > 0.0:
				continue
			var m := Terrain.mushroom_at(terrain, p.position)
			if m == Vector3.INF:
				continue
			p.pad_cd = Tuning.MUSHROOM_COOLDOWN
			var dir := p.walk_velocity.normalized() if p.walk_velocity.length() > 5.0 else (p.position - Vector2(m.x, m.y)).normalized()
			if dir == Vector2.ZERO:
				dir = Vector2.from_angle(rng.randf() * TAU)
			p.knock(dir, Tuning.MUSHROOM_KNOCK)
			_emit("bounce", {"id": p.id, "pos": Vector2(m.x, m.y)})
	elif arena_kind == Tuning.Arena.STORM:
		_storm_timer -= dt
		if _storm_timer <= 0.0:
			_storm_timer = Tuning.STORM_EVERY
			var alive: Array = players.values().filter(func(p: PlayerState) -> bool: return p.alive)
			var pos := Tuning.ARENA_CENTER + Vector2.from_angle(rng.randf() * TAU) * rng.randf_range(0.0, 0.9) * arena_radius
			if not alive.is_empty() and rng.randf() < 0.6:   # 절반 넘게는 사람 근처
				var t: PlayerState = alive[rng.randi() % alive.size()]
				pos = t.position + Vector2.from_angle(rng.randf() * TAU) * rng.randf_range(0.0, 20.0)
			meteors.append({"id": _next_event_id, "pos": pos, "t": Tuning.STORM_WARN, "b": true})
			_next_event_id += 1


func _tick_meteors(dt: float) -> void:
	for m in meteors:
		m["t"] -= dt
		if m["t"] <= 0.0:
			if m.get("b", false):
				_bolt_impact(m["pos"], int(m.get("o", 0)))
			else:
				_meteor_impact(m["pos"], int(m.get("o", 0)))
			m["dead"] = true
	meteors = meteors.filter(func(m: Dictionary) -> bool: return not m.get("dead", false))


# ─────────────────────────── 증강 (매 틱) ───────────────────────────

## 화염 구슬 위치 (주인 기준, 틱으로 정해지는 각도라 화면에서도 같은 자리에 그릴 수 있다)
static func orb_positions(owner_pos: Vector2, tick_no: float) -> Array[Vector2]:
	var out: Array[Vector2] = []
	var base := tick_no / Tuning.TICK_RATE * Tuning.ORB_SPEED
	for i in Tuning.ORB_COUNT:
		out.append(owner_pos + Vector2.from_angle(base + TAU * i / Tuning.ORB_COUNT) * Tuning.ORB_DISTANCE)
	return out


func _update_augments(dt: float) -> void:
	for p: PlayerState in players.values():
		if not p.alive:
			continue
		if p.has_aug(Tuning.Aug.ORBS):
			for orb in orb_positions(p.position, tick):
				for v: PlayerState in players.values():
					if v == p or not v.alive or p.orb_hit_cd.has(v.id):
						continue
					if orb.distance_to(v.position) < Tuning.ORB_RADIUS + v.radius():
						p.orb_hit_cd[v.id] = Tuning.ORB_HIT_COOLDOWN
						if v.shield_time > 0.0:
							_emit("reflect", {"id": v.id, "pos": orb})
							continue
						var dir := (v.position - p.position).normalized()
						_hit(v, p.id, dir if dir != Vector2.ZERO else Vector2.RIGHT, Tuning.ORB_DAMAGE, Tuning.ORB_KNOCK, Tuning.Spell.FIREBALL)
		if p.has_aug(Tuning.Aug.METEOR_CALL):
			p.meteor_call_timer -= dt
			if p.meteor_call_timer <= 0.0:
				p.meteor_call_timer = Tuning.METEOR_CALL_INTERVAL
				var target: PlayerState = players.get(_nearest_enemy(p.id, p.position))
				if target:
					# 움직이는 쪽을 조금 앞질러 노린다 (가만히 있으면 그 자리)
					var lead := (target.walk_velocity + target.knock_velocity * 0.3) * Tuning.METEOR_WARN * 0.6
					meteors.append({"id": _next_event_id, "pos": target.position + lead, "t": Tuning.METEOR_WARN, "o": p.id})
					_next_event_id += 1
					_emit("meteor_call", {"id": p.id, "target": target.id, "pos": target.position})


# ─────────────────────────── 맵 기믹 ───────────────────────────

## 빙판 바람: 잠잠 → 예고(방향 표시) → 한쪽으로 떠밀림
func _update_wind(dt: float) -> void:
	if arena_kind != Tuning.Arena.ICE:
		return
	wind_time -= dt
	if wind_time <= 0.0:
		match wind_state:
			0:
				wind_state = 1
				wind_time = Tuning.WIND_WARN
				wind_dir = Vector2.from_angle(rng.randf() * TAU)
				_emit("wind_warn", {"dir": wind_dir})
			1:
				wind_state = 2
				wind_time = Tuning.WIND_TIME
				_emit("wind", {"dir": wind_dir})
			_:
				wind_state = 0
				wind_time = Tuning.WIND_INTERVAL
	_ice_wind = wind_dir * Tuning.WIND_SPEED if wind_state == 2 else Vector2.ZERO


## 독개구리: 번갈아 가며 한 명을 노리고(볼이 부풂) → 독 덩어리를 뱉는다
func _update_frogs(dt: float) -> void:
	if frogs.is_empty():
		return
	for f in frogs:
		var home := _frog_home(int(f["side"]))
		f["pos"] = (f["pos"] as Vector2).move_toward(home, 40.0 * dt)
		if f["charge"] < 0.0:
			continue
		var target: PlayerState = players.get(int(f["target"]))
		if target and target.alive and f["charge"] > 0.2:   # 마지막 0.2초는 조준 고정 (피할 틈)
			f["aim"] = target.position
		f["charge"] -= dt
		if f["charge"] <= 0.0:
			f["charge"] = -1.0
			_frog_spit(f)
	_frog_timer -= dt
	if _frog_timer <= 0.0:
		_frog_timer = Tuning.FROG_INTERVAL
		var f: Dictionary = frogs[_frog_next % frogs.size()]
		_frog_next += 1
		var alive: Array = players.values().filter(func(p: PlayerState) -> bool: return p.alive)
		if not alive.is_empty() and f["charge"] < 0.0:
			var target: PlayerState = alive[rng.randi() % alive.size()]
			f["target"] = target.id
			f["aim"] = target.position
			f["charge"] = Tuning.FROG_CHARGE
			_emit("frog_charge", {"side": f["side"], "pos": f["pos"], "target": target.id})


func _frog_spit(f: Dictionary) -> void:
	var from: Vector2 = f["pos"]
	var dir := ((f["aim"] as Vector2) - from).normalized()
	if dir == Vector2.ZERO:
		dir = Vector2(-int(f["side"]), 0)
	var proj := Projectile.new()
	proj.id = _next_projectile_id
	_next_projectile_id += 1
	proj.owner = 0
	proj.kind = Tuning.FROG_KIND
	proj.radius = Tuning.FROG_SPIT_RADIUS
	proj.position = from + dir * 10.0
	proj.velocity = dir * Tuning.FROG_SPIT_SPEED
	proj.damage = Tuning.FROG_DAMAGE
	proj.knockback = Tuning.FROG_KNOCK
	proj.life = Tuning.FROG_SPIT_RANGE / Tuning.FROG_SPIT_SPEED
	projectiles.append(proj)
	_emit("frog_spit", {"side": f["side"], "pos": from, "dir": dir})


## 무궁화 꽃이 피었습니다: 등 돌림(자유) → 돌아보는 중 → 지켜봄(걸으면 총)
func _update_redlight(dt: float) -> void:
	if arena_kind != Tuning.Arena.REDLIGHT:
		return
	rl_time -= dt
	if rl_time <= 0.0:
		match rl_state:
			0:
				rl_state = 1
				rl_time = Tuning.RL_TURN
				_emit("rl_turn")
			1:
				rl_state = 2
				rl_time = Tuning.RL_RED
				_emit("rl_red")
			_:
				rl_state = 0
				rl_time = rng.randf_range(Tuning.RL_GREEN.x, Tuning.RL_GREEN.y)
				_emit("rl_green")
		rl_total = rl_time
	if rl_state != 2 or Tuning.RL_RED - rl_time < Tuning.RL_GRACE:
		return
	for p: PlayerState in players.values():
		if not p.alive or p.rl_shot_cd > 0.0 or p.walk_velocity.length() < Tuning.RL_MOVE_SPEED:
			continue
		p.rl_shot_cd = Tuning.RL_SHOT_COOLDOWN
		var dir := (p.position - Tuning.RL_TAGGER).normalized()
		if p.shield_time > 0.0:
			_emit("rl_shot", {"id": p.id, "from": Tuning.RL_TAGGER, "to": p.position, "blocked": true})
			_emit("reflect", {"id": p.id, "pos": p.position})
			continue
		_emit("rl_shot", {"id": p.id, "from": Tuning.RL_TAGGER, "to": p.position, "blocked": false})
		p.stuck_time = Tuning.RL_SHOT_STUN
		p.walk_velocity = Vector2.ZERO
		_hit(p, 0, dir, Tuning.RL_SHOT_DAMAGE, Tuning.RL_SHOT_KNOCK, -1)


func _drop_supply() -> void:
	_drop_supply_at(_random_floor_point(0.7))


## 발판 위 아무 점 (중심에서 반지름의 frac 안). 결투장은 아무 경기장 하나 안
func _random_floor_point(frac: float) -> Vector2:
	var center := Tuning.ARENA_CENTER
	var r := arena_radius
	if arena_kind == Tuning.Arena.DUEL and not terrain.get("pools", []).is_empty():
		var ring: Vector3 = terrain["pools"][rng.randi() % terrain["pools"].size()]
		center = Vector2(ring.x, ring.y)
		r = ring.z * arena_radius / Tuning.ARENA_RADIUS
	return center + Vector2.from_angle(rng.randf() * TAU) * rng.randf_range(0.0, frac) * r


## 결투장 시작: 팀마다 한 명은 가운데 경기장(레드 왼쪽·블루 오른쪽), 나머지는 자기 팀 감옥 칸으로 (list는 이미 섞여 있다)
func _jail_players(list: Array[PlayerState]) -> void:
	if not team_mode:
		return
	var sides := [[], []]
	for q in list:
		if q.team >= 0:
			sides[q.team].append(q)
	for t in 2:
		var waiting: Array = sides[t].slice(1)
		jail_walls[t] = Tuning.JAIL_WALLS if not waiting.is_empty() else 0
		if not sides[t].is_empty():
			_enter_ring(sides[t][0])
		for i in waiting.size():
			var q: PlayerState = waiting[i]
			var cell := Tuning.jail_cell(t, i, waiting.size())
			jail_cells.append(Vector3(cell.x, cell.y, t))
			q.position = cell
			q.jailed = true
			q.jail_pos = cell
			q.warp += 1
	roster_dirty = true


## 결투장 경기장으로 들어간다 (내 팀 쪽에서)
func _enter_ring(q: PlayerState) -> void:
	var side := -1.0 if q.team == 0 else 1.0
	var r := Tuning.DUEL_RING_RADIUS * arena_radius / Tuning.ARENA_RADIUS
	q.jailed = false
	q.position = Tuning.ARENA_CENTER + Vector2(side * r * Tuning.DUEL_SPAWN, 0)
	q.knock_velocity = Vector2.ZERO
	q.walk_velocity = Vector2.ZERO
	q.in_lava = false
	q.facing = 0.0 if side < 0 else PI
	q.warp += 1
	q.cancel_move_order()


## 경기장에서 진 팀의 감옥에서 다음 사람이 나온다
func _release_next(team: int) -> void:
	for q: PlayerState in _players_by_slot():
		if q.alive and q.jailed and q.team == team:
			_enter_ring(q)
			q.shield_time = maxf(q.shield_time, 1.0)   # 나오자마자 맞지 않게 잠깐 보호막
			_emit("jail_out", {"id": q.id, "pos": q.position})
			return


## 감옥 벽: 투사체가 상대 팀 감옥 벽에 닿으면 한 겹 깨지고 투사체는 사라진다. 깨졌으면 true
func _hit_jail_wall(proj: Projectile, prev: Vector2) -> bool:
	var owner: PlayerState = players.get(proj.owner)
	for t in 2:
		if jail_walls[t] <= 0 or (owner != null and owner.team == t):
			continue
		var x := Tuning.jail_wall_x(t, jail_walls[t] - 1)
		var side := -1.0 if t == 0 else 1.0   # 감옥 쪽 방향
		var crossed := (proj.position.x - x) * side >= -proj.radius and (prev.x - x) * side < -proj.radius + 0.01
		var count := jail_cells.filter(func(c: Vector3) -> bool: return int(c.z) == t).size()
		if crossed and absf(proj.position.y - Tuning.ARENA_CENTER.y) <= Tuning.jail_wall_half(count):
			jail_walls[t] -= 1
			_emit("wall_break", {"team": t, "left": jail_walls[t], "pos": Vector2(x, proj.position.y)})
			return true
	return false


func _drop_supply_at(pos: Vector2) -> void:
	var kind := _random_buff()
	pickups.append({"id": _next_event_id, "pos": pos, "kind": kind, "fall": Tuning.SUPPLY_FALL, "life": Tuning.SUPPLY_LIFE})
	_next_event_id += 1
	_emit("supply", {"pos": pos, "kind": kind})


## 신비 상자 내용 뽑기 (BUFF_WEIGHTS 비율)
func _random_buff() -> int:
	if forced_buff >= 0:
		return forced_buff
	var total := 0
	for w: int in Tuning.BUFF_WEIGHTS.values():
		total += w
	var roll := rng.randi() % total
	for kind: int in Tuning.BUFF_WEIGHTS:
		roll -= Tuning.BUFF_WEIGHTS[kind]
		if roll < 0:
			return kind
	return Tuning.Buff.GIANT


const BAD_BUFFS := [Tuning.Buff.BLOAT, Tuning.Buff.TINY, Tuning.Buff.REVERSE, Tuning.Buff.BANANA, Tuning.Buff.BOMB, Tuning.Buff.DUD,
	Tuning.Buff.SLEEP, Tuning.Buff.CHARM]


## 상자 열기 (+ 덤 상자 증강이면 깜짝 효과 하나 더: 폭죽·황금·회오리·얼음땡·자리 바꾸기 중)
func _give_buff(p: PlayerState, kind: int) -> void:
	_give_buff_inner(p, kind)
	if p.has_aug(Tuning.Aug.DOUBLE_BOX) and p.alive:
		var bonus := [Tuning.Buff.CONFETTI, Tuning.Buff.GOLD, Tuning.Buff.TORNADO, Tuning.Buff.FREEZE, Tuning.Buff.SWAP]
		var extra: int = bonus[rng.randi() % bonus.size()]
		_emit("bonus_box", {"id": p.id, "pos": p.position, "kind": extra})
		_instant_box(p, extra)


func _give_buff_inner(p: PlayerState, kind: int) -> void:
	var lucky := false
	if p.has_aug(Tuning.Aug.LUCKY) and kind in BAD_BUFFS:   # 행운의 손: 나쁜 게 나오면 좋은 걸로 바꾼다
		var good := [Tuning.Buff.GIANT, Tuning.Buff.HASTE, Tuning.Buff.SHIELD, Tuning.Buff.CLONES, Tuning.Buff.GHOST, Tuning.Buff.FREEZE, Tuning.Buff.GOLD, Tuning.Buff.TORNADO]
		kind = good[rng.randi() % good.size()]
		lucky = true
	_emit("pickup", {"id": p.id, "kind": kind, "pos": p.position, "lucky": lucky})
	if kind == Tuning.Buff.DUD:
		return   # 꽝: 연기만 펑
	if kind in Tuning.INSTANT_BUFFS:   # 열자마자 끝나는 상자 (들고 있던 강화는 그대로)
		_instant_box(p, kind)
		return
	# 원래 들고 있던 폭탄은 상자를 먹어도 안 없어진다 (폭탄 돌리기가 계속되게)
	if p.buff == Tuning.Buff.BOMB:
		return
	_clear_clones(p.id)
	p.buff = kind
	match kind:
		Tuning.Buff.SHIELD:
			p.shield_time = maxf(p.shield_time, Tuning.SHIELD_TIME)
			p.buff_time = Tuning.SHIELD_TIME
		Tuning.Buff.REVERSE:
			p.buff_time = Tuning.REVERSE_TIME
		Tuning.Buff.BANANA:
			p.buff_time = Tuning.BANANA_TIME
		Tuning.Buff.CLONES:
			_start_clones(p, Tuning.CLONE_TIME)
		Tuning.Buff.SLEEP:
			p.buff_time = Tuning.SLEEP_TIME
			p.walk_velocity = Vector2.ZERO
		Tuning.Buff.CHARM:
			p.buff_time = Tuning.CHARM_TIME
		Tuning.Buff.MAGNET:
			p.buff_time = Tuning.MAGNET_TIME
		Tuning.Buff.ROCKET:
			p.buff_time = Tuning.ROCKET_TIME
			p.rocket_timer = 0.3
		Tuning.Buff.GHOST:
			p.buff_time = Tuning.GHOST_TIME
			p.knock_velocity = Vector2.ZERO
		Tuning.Buff.JELLY:
			p.buff_time = Tuning.JELLY_TIME
		Tuning.Buff.SNEEZE:
			p.buff_time = Tuning.SNEEZE_DELAY
		Tuning.Buff.BOMB:
			p.buff_time = Tuning.BOMB_TIME
			p.bomb_pass_cooldown = Tuning.BOMB_PASS_COOLDOWN
		_:
			p.buff_time = Tuning.BUFF_TIME


func _clear_clones(owner_id: int) -> void:
	for c in clones:
		if c["owner"] == owner_id:
			c["dead"] = true
			_emit("clone_pop", {"pos": c["pos"], "owner": owner_id})
	clones = clones.filter(func(c: Dictionary) -> bool: return not c.get("dead", false))


## 분신: 주인 자리 + 처음 퍼진 방향으로 따라다닌다. 주인이 강화가 끝나거나 죽으면, 맞거나 용암에 빠지면 펑
func _update_clones(dt: float) -> void:
	for c in clones:
		var owner: PlayerState = players.get(c["owner"])
		c["life"] -= dt
		if owner == null or not owner.alive or owner.buff != Tuning.Buff.CLONES or c["life"] <= 0.0:
			c["dead"] = true
			_emit("clone_pop", {"pos": c["pos"], "owner": c["owner"]})
			continue
		# 처음 0.2초 동안 사방으로 튀어나가고, 그다음엔 나와 똑같이 움직인다 (누가 진짜인지 헷갈리게)
		var spread := clampf((float(c.get("max", Tuning.CLONE_TIME)) - float(c["life"])) / 0.2, 0.0, 1.0)
		c["pos"] = owner.position + (c["off"] as Vector2) * spread
		if (c["pos"] as Vector2).distance_to(Tuning.ARENA_CENTER) > arena_radius:
			c["dead"] = true
			_emit("clone_pop", {"pos": c["pos"], "owner": c["owner"]})
	clones = clones.filter(func(c: Dictionary) -> bool: return not c.get("dead", false))


## 폭탄 돌리기: 닿으면 넘어가고, 시간이 다 되면 들고 있던 사람 자리에서 펑
func _update_bombs() -> void:
	for p: PlayerState in players.values():
		if not p.alive or p.buff != Tuning.Buff.BOMB:
			continue
		if p.buff_time <= 0.05:
			_bomb_explode(p)
			continue
		if p.bomb_pass_cooldown > 0.0:
			continue
		for other: PlayerState in players.values():
			if other == p or not other.alive or other.buff == Tuning.Buff.BOMB:
				continue
			if p.position.distance_to(other.position) < p.radius() + other.radius() + 4.0:
				other.buff = Tuning.Buff.BOMB
				other.buff_time = p.buff_time   # 남은 시간 그대로 → 끝으로 갈수록 급해진다
				other.bomb_pass_cooldown = Tuning.BOMB_PASS_COOLDOWN
				_clear_clones(other.id)
				p.buff = Tuning.Buff.NONE
				p.buff_time = 0.0
				_emit("bomb_pass", {"from": p.id, "to": other.id, "pos": other.position})
				break


func _bomb_explode(holder: PlayerState) -> void:
	var pos := holder.position
	holder.buff = Tuning.Buff.NONE
	holder.buff_time = 0.0
	_emit("bomb", {"id": holder.id, "pos": pos})
	for p: PlayerState in players.values():
		if not p.alive:
			continue
		var d := p.position - pos
		var dist := d.length()
		if p != holder and dist > Tuning.BOMB_RADIUS + p.radius():
			continue
		var dir := d / dist if dist > 0.5 else Vector2.from_angle(rng.randf() * TAU)
		if p.shield_time > 0.0:
			continue
		var strength := Tuning.BOMB_SELF_KNOCK if p == holder else Tuning.BOMB_KNOCK * (1.0 - 0.5 * clampf(dist / Tuning.BOMB_RADIUS, 0.0, 1.0))
		p.knock(dir, strength)
		if damage_enabled():
			p.hp = maxf(0.0, p.hp - Tuning.BOMB_DAMAGE)


## 운석은 절반은 살아 있는 플레이어 근처, 절반은 아레나 아무 데나 (피할 시간은 METEOR_WARN)
func _spawn_meteor() -> void:
	var pos: Vector2
	var alive: Array = players.values().filter(func(p: PlayerState) -> bool: return p.alive and not p.jailed)
	if not alive.is_empty() and rng.randf() < 0.5:
		var target: PlayerState = alive[rng.randi() % alive.size()]
		pos = target.position + Vector2.from_angle(rng.randf() * TAU) * rng.randf_range(0.0, 24.0)
	else:
		pos = _random_floor_point(0.9)
	meteors.append({"id": _next_event_id, "pos": pos, "t": Tuning.METEOR_WARN})
	_next_event_id += 1


func _meteor_impact(pos: Vector2, owner_id: int = 0) -> void:
	_emit("meteor", {"pos": pos, "o": owner_id})
	for p: PlayerState in players.values():
		if not p.alive or p.id == owner_id:
			continue
		var d := p.position - pos
		var dist := d.length()
		if dist > Tuning.METEOR_RADIUS + p.radius():
			continue
		var dir := d / dist if dist > 0.5 else Vector2.from_angle(rng.randf() * TAU)
		var strength := Tuning.METEOR_KNOCK * (1.0 - 0.5 * clampf(dist / Tuning.METEOR_RADIUS, 0.0, 1.0))
		if p.shield_time > 0.0:
			continue   # 반사막·보호막은 운석도 막는다
		p.knock(dir, strength)
		if damage_enabled():
			p.hp = maxf(0.0, p.hp - Tuning.METEOR_DAMAGE)
		# 운석비는 처치 크레딧(last_hitter)을 바꾸지 않는다: 마지막으로 민 사람이 그대로 가져간다. 소환한 운석은 소환한 사람 것
		if owner_id != 0:
			p.last_hitter = owner_id


## 반사막: 투사체를 튕겨내고 주인을 바꾼다 (유도탄은 원래 쏜 사람을 쫓아간다)
func _reflect(proj: Projectile, by: PlayerState) -> void:
	var away := (proj.position - by.position).normalized()
	if away == Vector2.ZERO:
		away = -proj.velocity.normalized()
	var original_owner := proj.owner
	proj.velocity = away * proj.velocity.length()
	proj.owner = by.id
	proj.homing_target = original_owner
	proj.hit_ids.clear()
	proj.life = maxf(proj.life, 1.0)
	_emit("reflect", {"id": by.id, "pos": proj.position})


## 피격: 넉백 + (전투 중이면) 데미지 + 처치 크레딧 기록.
## 치명타는 맞는 순간 굴린다 (반사된 투사체도 여기서 굴린다). 대기실에서도 터진다 (넉백만, 연습용)
func _hit(victim: PlayerState, attacker_id: int, dir: Vector2, damage: float, knockback: float, spell: int) -> void:
	if victim.buff == Tuning.Buff.GHOST or victim.phase_time > 0.0 or victim.jailed:   # 감옥은 투사체 직격으로만 (위에서 따로)   # 유령·유령 걸음: 아무것도 안 닿는다
		return
	var attacker: PlayerState = players.get(attacker_id)
	if attacker and attacker != victim and _same_team(attacker, victim):   # 팀전: 같은 팀은 안 맞는다
		return
	if victim.buff == Tuning.Buff.SLEEP:   # 자다가 맞으면 놀라서 깬다 (더 멀리 날아감)
		knockback *= Tuning.SLEEP_WAKE_KNOCK
		victim.buff = Tuning.Buff.NONE
		victim.buff_time = 0.0
		_emit("wake", {"id": victim.id, "pos": victim.position})
	if attacker and attacker.buff == Tuning.Buff.GIANT:   # 초인: 더 세게 민다
		knockback *= Tuning.GIANT_DEAL
	if attacker and attacker.has_aug(Tuning.Aug.LAST_STAND) and attacker.hp <= attacker.max_hp * Tuning.LAST_STAND_HP:
		knockback *= Tuning.LAST_STAND_KNOCK   # 마지막 발악
	if attacker and attacker != victim:
		if attacker.has_aug(Tuning.Aug.KINGSLAYER) and victim.score > attacker.score and victim.score >= _top_score():   # 1등 사냥꾼
			knockback *= Tuning.KINGSLAYER_KNOCK
		if attacker.has_aug(Tuning.Aug.UNDERDOG) and attacker.underdog:   # 역전의 용사
			knockback *= Tuning.UNDERDOG_KNOCK
		if attacker.has_aug(Tuning.Aug.BLOODLUST) and attacker.round_kills > 0:   # 피의 갈증
			knockback *= 1.0 + Tuning.BLOODLUST_STEP * attacker.round_kills
		if attacker.has_aug(Tuning.Aug.GAMBLER) and knockback > 0.0:   # 도박사: 대박 or 쪽박
			var win := rng.randf() < 0.5
			knockback *= Tuning.GAMBLER_WIN if win else Tuning.GAMBLER_LOSE
			_emit("gamble", {"id": attacker.id, "pos": victim.position, "win": win})
	var crit := _roll_crit(attacker)
	if crit:
		damage *= Tuning.CRIT_DAMAGE_MULT
		knockback *= Tuning.CRIT_KNOCKBACK_MULT
	victim.knock(dir, knockback)
	if damage_enabled():
		victim.hp = maxf(0.0, victim.hp - damage)
		if attacker and attacker != victim and attacker.alive and attacker.has_aug(Tuning.Aug.VAMP):   # 흡혈
			attacker.hp = minf(attacker.max_hp, attacker.hp + damage * Tuning.VAMP_RATIO)
	if attacker_id != 0:   # 개구리·술래는 처치 크레딧을 안 가져간다 (마지막으로 민 사람이 그대로)
		victim.last_hitter = attacker_id
	if crit and attacker and attacker.has_aug(Tuning.Aug.CRIT_RESET):   # 치명 연쇄: 쿨다운 초기화
		attacker.cooldowns.clear()
		_emit("crit_reset", {"id": attacker.id, "pos": attacker.position})
	if crit and attacker and attacker.has_aug(Tuning.Aug.HEX) and victim.buff == Tuning.Buff.NONE:   # 저주 치명타: 조작 반대
		victim.buff = Tuning.Buff.REVERSE
		victim.buff_time = Tuning.HEX_TIME
		_emit("hex", {"id": victim.id, "pos": victim.position})
	if attacker and attacker != victim and attacker.has_aug(Tuning.Aug.COIN_RAIN) and damage_enabled() and attacker.coin_rain < Tuning.COIN_RAIN_MAX:
		attacker.coin_rain += 1   # 동전 비
		attacker.gold += 1
		roster_dirty = true
	_emit("hit", {"id": victim.id, "by": attacker_id, "pos": victim.position, "dir": dir, "dmg": damage, "spell": spell, "crit": crit})


func _top_score() -> int:
	var top := 0
	for q: PlayerState in players.values():
		top = maxi(top, q.score)
	return top


func _roll_crit(attacker: PlayerState = null) -> bool:
	if crit_chance <= 0.0:
		return false
	var chance := crit_chance + (Tuning.CRIT_UP if attacker and attacker.has_aug(Tuning.Aug.CRIT_UP) else 0.0)
	return chance >= 1.0 or rng.randf() < chance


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
			"jl": p.jailed, "jp": p.jail_pos,   # 결투장 감옥 (예측도 칸 안에서만)
			"wv": p.walk_velocity, "sk": p.stuck_time, "sd": p.stick_cooldown, "sl": p.in_slime,   # 빙판·끈적이 예측용
			"bf": p.buff, "bt": p.buff_time,
			"ms": p.aug_speed(), "wd": p.wind, "mh": p.max_hp, "fz": p.frozen_time, "pw": p.phase_time,   # 증강 속도·바람 (예측용)
		}
	var js := {}
	for proj in projectiles:
		var h := absf(sin((1.0 - proj.life / maxf(proj.max_life, 0.01)) * PI * 3.0)) * 1.2 if proj.bomb else 0.0   # 튕튕 폭탄 높이
		js[proj.id] = {"pos": proj.position, "k": proj.kind, "o": proj.owner, "a": proj.velocity.angle(), "r": proj.radius,
			"h": h, "v": "bomb" if proj.bomb else ("grav" if proj.grav else "")}
	var pk := {}
	for p in pickups:
		pk[p["id"]] = {"pos": p["pos"], "k": p["kind"], "f": p["fall"]}
	var mt := {}
	for m in meteors:
		mt[m["id"]] = {"pos": m["pos"], "t": m["t"], "b": m.get("b", false)}
	var cl := {}
	for c in clones:
		cl[c["id"]] = {"pos": c["pos"], "o": c["owner"]}
	var tn := {}
	for t in tornadoes:
		tn[t["id"]] = {"pos": t["pos"]}
	var bn := {}
	for b in peels:
		bn[b["id"]] = {"pos": b["pos"]}
	var vx := {}
	for v in vortices:
		vx[v["id"]] = {"pos": v["pos"], "r": v.get("range", Tuning.BLACKHOLE_RANGE)}
	var mn := {}
	for m in mines:
		mn[m["id"]] = {"pos": m["pos"], "a": float(m["arm"]) <= 0.0}
	var pe := {}
	for owner_id: int in pets:
		pe[owner_id] = {"pos": pets[owner_id]}
	var fg := []
	for f in frogs:
		fg.append([f["pos"], f["charge"], f["aim"]])
	return {
		"t": tick, "ph": phase, "pt": phase_time, "rd": round_number,
		"ar": arena_radius, "aw": arena_warning(), "st": shrink_timer,
		"rw": round_winner, "mw": match_winner, "p": ps, "j": js,
		"ak": arena_kind, "pl": terrain["pools"], "pk": pk, "mt": mt, "cl": cl,
		"fg": fg, "wn": [wind_state, wind_dir, wind_time], "rl": [rl_state, rl_time, rl_total],
		"tn": tn, "bn": bn, "pe": pe, "vx": vx, "mn": mn, "tmode": team_mode, "ts": team_scores,
		"jw": jail_walls, "jc": jail_cells,
	}


## 자주 안 바뀌는 정보 (이름·색·플랫폼·점수·골드·보유 스킬). 바뀔 때만 reliable로 보낸다.
func roster() -> Dictionary:
	var r := {}
	for id: int in players:
		var p: PlayerState = players[id]
		r[id] = {
			"slot": p.slot, "name": p.name, "pf": p.platform,
			"sc": p.score, "g": p.gold, "sp": p.spells.duplicate(), "lk": p.look, "br": p.branches.duplicate(),
			"au": p.augments.keys(), "jb": p.job, "tm": p.team, "of": p.offer.duplicate(true), "rr": p.free_rerolls,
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


var _spawn_turn := 0.0   ## 이번 라운드 시작 위치 원을 돌린 각도 (매 판 무작위)


func _spawn_point(index: int, count: int, turn: float = 0.0) -> Vector2:
	var angle := TAU * index / maxi(count, 1) - PI / 2.0 + turn
	return Tuning.ARENA_CENTER + Vector2.from_angle(angle) * Tuning.ARENA_RADIUS * Tuning.SPAWN_RADIUS_RATIO
