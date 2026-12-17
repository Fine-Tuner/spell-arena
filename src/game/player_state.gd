class_name PlayerState
extends RefCounted
## 호스트가 계산하는 플레이어 한 명의 상태.
## 클라이언트는 이걸 직접 계산하지 않고, 결과만 스냅샷으로 받는다.

const FLAG_ALIVE := 1
const FLAG_MOVING := 2
const FLAG_SHIELD := 4
const FLAG_LAVA := 8
const FLAG_KNOCKED := 16

var id: int
var slot: int                  ## 0..MAX_PLAYERS-1, 색깔 결정
var name: String
var platform: int              ## Tuning.Platform
var position := Vector2.ZERO
var knock_velocity := Vector2.ZERO
var facing := 0.0              ## 바라보는 방향 (라디안, Vector2.angle() 기준)
var hp := Tuning.PLAYER_MAX_HP
var max_hp := Tuning.PLAYER_MAX_HP   ## 직업마다 다르다
var job := Tuning.Job.APPRENTICE        ## 직업 (Tuning.JOBS)
var alive := true
var moving := false
var in_lava := false
var shield_time := 0.0         ## 반사막 남은 시간
var cast_time := 0.0           ## 시전 동작 남은 시간
var last_hitter := 0           ## 마지막으로 나를 맞힌 플레이어 (처치 크레딧)
var warp := 0                  ## 순간이동·리스폰할 때마다 1 증가 → 클라이언트가 보간하지 않고 바로 옮김
var death_order := -1          ## 이번 라운드에서 몇 번째로 죽었나 (0부터). 살아 있으면 -1
var score := 0                 ## 이긴 라운드 수
var gold := Tuning.GOLD_START
var spells := {}               ## {Tuning.Spell: 레벨}
var branches := {}             ## {Tuning.Spell: 강화 갈래 1·2} (2레벨 이상일 때만)
var look := 0                  ## 모자 꾸미기 (Look.HAT_PRESETS 번호)
var cooldowns := {}            ## {Tuning.Spell: 남은 초}
var input := PlayerInput.new()
# ── 맵·강화 (M10) ──
var terrain := {}              ## 이번 라운드 지형 (Terrain.make). 이동 규칙이 참고한다
var walk_velocity := Vector2.ZERO   ## 실제 걷는 속도 (빙판에서는 서서히 바뀐다)
var in_slime := false          ## 지금 끈적이 웅덩이 안
var stuck_time := 0.0          ## 끈적이에 붙어서 못 걷는 남은 시간
var stick_cooldown := 0.0      ## 다시 붙기까지
var buff := Tuning.Buff.NONE   ## 보급 강화
var buff_time := 0.0
var bomb_pass_cooldown := 0.0  ## 폭탄을 막 넘겨받았다 (바로 되넘기기 방지)
# ── 증강 카드 · 맵 기믹 ──
var augments := {}             ## {Tuning.Aug: true} 한 경기 동안 유지
var offer: Array = []          ## 상점에 지금 보이는 카드 3장 [{k, s, b, a, tier, price}]
var free_rerolls := 0
var frenzy_time := 0.0         ## 광란: 빨라진 남은 시간
var phoenix_used := false      ## 불사조 깃털: 이번 라운드에 썼나
var orb_hit_cd := {}           ## 화염 구슬: {맞은 사람 id: 다시 칠 수 있기까지}
var meteor_call_timer := 0.0
var wind := Vector2.ZERO       ## 빙판 바람 (떠밀리는 속도). Sim이 매 틱 정한다
var speed_override := -1.0     ## 참가자 예측용: 호스트가 알려 준 증강 속도 배율 (-1 = 직접 계산)
var round_kills := 0
var last_kill_time := -99.0
var multi_kills := 0
var rl_shot_cd := 0.0          ## 무궁화: 다시 쏘이기까지
# ── 신비 상자 2탄·웃긴 증강 (M16) ──
var frozen_time := 0.0         ## 얼음땡: 얼어서 못 걷고 못 쏘는 남은 시간
var rocket_timer := 0.0        ## 로켓 엉덩이: 다음 펑까지
var jelly_cd := {}             ## 젤리 몸: {상대 id: 다시 튕기기까지}
var banana_timer := 0.0        ## 바나나 투척 증강
var stomp_timer := 0.0         ## 쿵쿵 발걸음 증강
var frog_timer := 0.0          ## 개구리 친구 증강
var trampoline_used := false   ## 트램펄린: 이번 라운드에 썼나
var coin_rain := 0             ## 동전 비: 이번 라운드에 받은 골드
# ── 유별난 증강 (M17) ──
var phase_time := 0.0          ## 유령 걸음: 점멸 뒤 아무것도 안 닿는 남은 시간
var shield_burst_timer := -1.0 ## 반사막 폭발: 반사막이 끝나는 순간까지 (-1 = 없음)
var storm_timer := 0.0         ## 먹구름: 다음 번개까지
var rewind_hist: Array[Vector2] = []   ## 시간 되감기: 0.1초마다 위치 (2초 분량)
var rewind_sample := 0.0
var rewind_used := false
var quake_done := false        ## 지진: 이번 라운드에 했나
var pad_cd := 0.0              ## 통통 버섯: 다시 튕기기까지
var charge_time := 0.0         ## [F] 몸통 박치기: 돌진 남은 시간
var charge_dir := Vector2.RIGHT
var charge_hit := {}
var team := -1                 ## 팀전: 0·1 (개인전 -1)
var jailed := false            ## 결투장: 감옥에서 대기 중 (스킬 못 씀, 투사체에 맞으면 바로 탈락)
var jail_pos := Vector2.ZERO   ## 감옥 칸 중심
var underdog := false          ## 역전의 용사: 이번 라운드 꼴찌인가 (라운드 시작 때 정해짐)


## 강화에 따른 몸 수치 (크기, 맞는 크기, 속도, 받는 넉백)
func body() -> Array:
	return Tuning.BUFF_BODY.get(buff, [1.0, 1.0, 1.0, 1.0])


## 맞는 반지름 (비대는 크고 꼬마는 작다)
func radius() -> float:
	return Tuning.PLAYER_RADIUS * float(body()[1])


## 스킬을 쓸 수 있나 (자는 중·얼음·유령은 못 쏜다)
func can_cast() -> bool:
	return buff != Tuning.Buff.SLEEP and buff != Tuning.Buff.GHOST and frozen_time <= 0.0 and not jailed


## 걸을 수 있나 (자는 중·얼음은 못 걷는다)
func walk_allowed() -> bool:
	return buff != Tuning.Buff.SLEEP and frozen_time <= 0.0


## 이 스킬을 바꾸는 "스킬 변신" 증강 (없으면 -1)
func xform(spell: int) -> int:
	for a: int in augments:
		if int(Tuning.AUGMENTS[a].get("xform", -1)) == spell:
			return a
	return -1


func has_aug(a: int) -> bool:
	return augments.has(a)


## 증강에 따른 걷기 속도 배율 (바람 발걸음·무거운 몸·광란)
func aug_speed() -> float:
	if speed_override >= 0.0:
		return speed_override
	var m := 1.0
	if augments.has(Tuning.Aug.SWIFT):
		m *= Tuning.SWIFT_SPEED
	if augments.has(Tuning.Aug.HEAVY):
		m *= Tuning.HEAVY_SPEED
	if frenzy_time > 0.0:
		m *= Tuning.FRENZY_SPEED
	if underdog and augments.has(Tuning.Aug.UNDERDOG):
		m *= Tuning.UNDERDOG_SPEED
	return m * float(Tuning.job(job)["speed"])


## 직업을 정한다 (체력·시작 스킬·기본 증강이 바뀐다)
func set_job(j: int) -> void:
	job = j if Tuning.JOBS.has(j) else Tuning.Job.APPRENTICE
	max_hp = float(Tuning.job(job)["hp"])
	hp = minf(hp, max_hp) if hp > 0.0 else hp


## 직업 기본 증강 (상점에서는 안 나온다)
func apply_job_augments() -> void:
	for a: int in Tuning.job(job)["augs"]:
		augments[a] = true


## 직업에 따른 스킬 쿨다운 배율
func job_cooldown(spell: int) -> float:
	var cd: Dictionary = Tuning.job(job)["cd"]
	return float(cd.get(spell, cd.get(-1, 1.0)))

var _done_target_seq := 0      ## 이미 도착했거나 취소된 우클릭 명령 번호
var _done_cast_seq := 0        ## 이미 처리한 스킬 요청 번호


func _init(p_id: int, p_slot: int, p_name: String, p_platform: int) -> void:
	id = p_id
	slot = p_slot
	name = p_name
	platform = p_platform
	reset_spells()


func reset_spells() -> void:
	spells.clear()
	branches.clear()
	augments.clear()
	offer.clear()
	for s: int in Tuning.job(job)["spells"]:
		spells[s] = 1
	apply_job_augments()
	cooldowns.clear()


## 대기실에서는 모든 스킬을 연습할 수 있다
func give_all_spells() -> void:
	branches.clear()
	for s: int in Tuning.Spell.values():
		spells[s] = 1
	cooldowns.clear()


func respawn(at: Vector2) -> void:
	position = at
	jailed = false
	knock_velocity = Vector2.ZERO
	hp = max_hp
	alive = true
	in_lava = false
	shield_time = 0.0
	cast_time = 0.0
	walk_velocity = Vector2.ZERO
	in_slime = false
	stuck_time = 0.0
	stick_cooldown = 0.0
	buff = Tuning.Buff.NONE
	buff_time = 0.0
	bomb_pass_cooldown = 0.0
	frenzy_time = 0.0
	phoenix_used = false
	orb_hit_cd.clear()
	meteor_call_timer = Tuning.METEOR_CALL_INTERVAL
	wind = Vector2.ZERO
	round_kills = 0
	last_kill_time = -99.0
	multi_kills = 0
	rl_shot_cd = 0.0
	frozen_time = 0.0
	rocket_timer = 0.0
	jelly_cd.clear()
	banana_timer = Tuning.BANANA_DROP_INTERVAL
	stomp_timer = Tuning.STOMP_INTERVAL
	frog_timer = Tuning.FROG_PAL_INTERVAL
	trampoline_used = false
	coin_rain = 0
	phase_time = 0.0
	charge_time = 0.0
	charge_hit.clear()
	shield_burst_timer = -1.0
	storm_timer = Tuning.STORM_INTERVAL
	rewind_hist.clear()
	rewind_sample = 0.0
	rewind_used = false
	quake_done = false
	last_hitter = 0
	death_order = -1
	cooldowns.clear()
	facing = (Tuning.ARENA_CENTER - at).angle()
	warp += 1
	cancel_orders()


## 지금까지 받은 이동/스킬 명령을 모두 처리한 것으로 친다 (라운드 시작 때 묵은 명령 방지)
func cancel_orders() -> void:
	_done_target_seq = input.target_seq
	_done_cast_seq = input.cast_seq


## 진행 중인 우클릭 이동을 취소한다 (점멸 뒤에 원래 목표로 걸어가지 않게)
func cancel_move_order() -> void:
	_done_target_seq = input.target_seq


## 아직 처리하지 않은 스킬 요청을 꺼낸다. 없으면 -1.
## 쿨다운 중이어도 요청은 소비된다 (쿨다운 끝나고 저절로 나가지 않게).
func take_cast_request() -> int:
	if input.cast_seq > _done_cast_seq:
		_done_cast_seq = input.cast_seq
		return input.cast_spell
	return -1


func is_ready(spell: int) -> bool:
	return spells.has(spell) and float(cooldowns.get(spell, 0.0)) <= 0.0


func tick_timers(dt: float) -> void:
	for s: int in cooldowns.keys():
		cooldowns[s] = maxf(0.0, cooldowns[s] - dt)
	shield_time = maxf(0.0, shield_time - dt)
	cast_time = maxf(0.0, cast_time - dt)
	if buff != Tuning.Buff.NONE:
		buff_time -= dt
		if buff_time <= 0.0:
			buff_time = 0.0
			if buff != Tuning.Buff.BOMB and buff != Tuning.Buff.SNEEZE:   # 폭탄·재채기는 Sim이 터뜨린다 (그냥 사라지면 안 됨)
				buff = Tuning.Buff.NONE
	bomb_pass_cooldown = maxf(0.0, bomb_pass_cooldown - dt)
	frenzy_time = maxf(0.0, frenzy_time - dt)
	frozen_time = maxf(0.0, frozen_time - dt)
	phase_time = maxf(0.0, phase_time - dt)
	pad_cd = maxf(0.0, pad_cd - dt)
	for k: int in jelly_cd.keys():
		jelly_cd[k] = float(jelly_cd[k]) - dt
		if jelly_cd[k] <= 0.0:
			jelly_cd.erase(k)
	rl_shot_cd = maxf(0.0, rl_shot_cd - dt)
	for k: int in orb_hit_cd.keys():
		orb_hit_cd[k] = float(orb_hit_cd[k]) - dt
		if orb_hit_cd[k] <= 0.0:
			orb_hit_cd.erase(k)
	if buff == Tuning.Buff.HASTE:   # 신속: 쿨다운이 더 빨리 찬다
		for s: int in cooldowns.keys():
			cooldowns[s] = maxf(0.0, cooldowns[s] - dt * (Tuning.HASTE_COOLDOWN - 1.0))


## 넉백을 받는다. 체력이 낮을수록 더 멀리 날아간다.
func knock(dir: Vector2, strength: float) -> void:
	if buff == Tuning.Buff.GHOST or phase_time > 0.0 or jailed:   # 유령·유령 걸음·감옥: 아무것도 안 닿는다
		return
	var bonus := 1.0 + Tuning.LOW_HP_KNOCK_BONUS * (1.0 - hp / max_hp)
	bonus *= float(Tuning.job(job)["take"])
	bonus *= float(body()[3])   # 초인 덜, 비대·꼬마 더
	if augments.has(Tuning.Aug.HEAVY):
		bonus *= Tuning.HEAVY_TAKE
	if augments.has(Tuning.Aug.BALLOON) and hp <= max_hp * Tuning.BALLOON_HP:   # 풍선: 둥실
		bonus *= Tuning.BALLOON_TAKE
	knock_velocity += dir * strength * bonus


func step_movement(dt: float, can_walk: bool) -> void:
	# 끈적이: 들어서는 순간 잠깐 붙고, 안에서는 느리고 넉백이 빨리 멎는다
	var slime := Terrain.in_slime(terrain, position)
	if slime and not in_slime and stick_cooldown <= 0.0 and can_walk:
		stuck_time = Tuning.SLIME_STICK
		stick_cooldown = Tuning.SLIME_STICK_COOLDOWN
	in_slime = slime
	stuck_time = maxf(0.0, stuck_time - dt)
	stick_cooldown = maxf(0.0, stick_cooldown - dt)
	var speed_mult := float(body()[2]) * aug_speed()
	if jailed:
		speed_mult *= Tuning.JAIL_SPEED
	if slime:
		speed_mult *= Tuning.SLIME_SLOW
	var target := _walk_velocity(dt) * speed_mult if can_walk and stuck_time <= 0.0 and walk_allowed() else Vector2.ZERO
	if buff == Tuning.Buff.REVERSE:   # 거꾸로: 가려는 반대쪽으로
		target = -target
	var slippery := Terrain.is_ice(terrain) or buff == Tuning.Buff.BANANA
	# 빙판(또는 바나나 껍질): 걷는 속도가 서서히 바뀐다 (미끄러짐). 그 외엔 바로
	if slippery:
		walk_velocity = walk_velocity.move_toward(target, Tuning.ICE_ACCEL * dt)
	else:
		walk_velocity = target
	# 강하게 밀려나는 중에는 걷기로 버티기 어렵다
	# 용암 위에서는 넉백 중에도 걷기가 더 잘 먹는다 (밖으로 날아간 뒤 돌아올 수 있게)
	var min_control := Tuning.LAVA_MIN_CONTROL if in_lava else Tuning.KNOCK_MIN_CONTROL
	var control := clampf(1.0 - knock_velocity.length() / Tuning.KNOCK_CONTROL_SPEED, min_control, 1.0)
	var walk := walk_velocity * control
	position += (walk + knock_velocity + wind) * dt
	var damping := Tuning.KNOCK_DAMPING
	if slippery:
		damping = Tuning.ICE_KNOCK_DAMPING
	elif slime:
		damping = Tuning.SLIME_KNOCK_DAMPING
	knock_velocity *= exp(-damping * dt)
	if knock_velocity.length() < Tuning.KNOCK_STOP_SPEED:
		knock_velocity = Vector2.ZERO
	var r := Tuning.PLAYER_RADIUS
	var clamped := position.clamp(Vector2(r, r), Tuning.WORLD_SIZE - Vector2(r, r))
	# 월드 끝(보이지 않는 벽)에 부딪히면 그쪽으로 가던 넉백·미끄러짐을 없앤다.
	# (예전: 벽에 붙은 채 넉백 속도가 남아 걷기 조작이 15%로 묶여 한동안 꼼짝 못 했다)
	if clamped.x != position.x:
		knock_velocity.x = 0.0
		walk_velocity.x = 0.0
	if clamped.y != position.y:
		knock_velocity.y = 0.0
		walk_velocity.y = 0.0
	position = clamped
	if jailed:   # 감옥: 칸 안에서만 살짝 움직인다
		position = jail_pos + (position - jail_pos).limit_length(Tuning.JAIL_ROOM)
	else:
		position = Terrain.keep_off_jails(terrain, position)
	position = Terrain.push_out_pillars(terrain, position, radius())   # 돌기둥 숲
	moving = walk.length_squared() > 1.0
	if moving and cast_time <= 0.0:
		facing = walk.angle()


func flags() -> int:
	var f := 0
	if alive:
		f |= FLAG_ALIVE
	if moving:
		f |= FLAG_MOVING
	if shield_time > 0.0:
		f |= FLAG_SHIELD
	if in_lava:
		f |= FLAG_LAVA
	if knock_velocity != Vector2.ZERO:
		f |= FLAG_KNOCKED
	return f


## 스킬별 남은 쿨다운 (인덱스 = Tuning.Spell)
func cooldown_list() -> Array:
	var out := []
	out.resize(Tuning.Spell.size())
	out.fill(0.0)
	for s: int in cooldowns:
		out[s] = snappedf(cooldowns[s], 0.01)
	return out


func _walk_velocity(dt: float) -> Vector2:
	# 1) 키보드 입력이 우선. 진행 중이던 우클릭 이동은 취소한다
	if input.move_dir != Vector2.ZERO:
		_done_target_seq = input.target_seq
		return input.move_dir * Tuning.PLAYER_SPEED

	# 2) 아직 도착하지 않은 우클릭 명령이 있으면 그쪽으로
	if input.target_seq > _done_target_seq:
		var to_target := input.target - position
		if to_target.length() <= Tuning.PLAYER_SPEED * dt:
			_done_target_seq = input.target_seq
			return to_target / dt  # 이번 틱에 딱 맞춰 도착 (지나쳐서 떨리는 것 방지)
		return to_target.normalized() * Tuning.PLAYER_SPEED

	return Vector2.ZERO
