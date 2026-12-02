class_name BotBrain
extends RefCounted
## 간단한 AI. 화면에 보이는 상태(frame, 스냅샷 형식)만 보고 입력(PlayerInput)을 만든다.
## 그래서 호스트의 연습용 봇과 클라이언트의 테스트 봇(--bot) 모두 같은 코드를 쓴다.
##
## 하는 일: 아레나 안쪽을 배회 → 날아오는 투사체 피하기 → 쿨다운 되면 가까운 적에게 스킬

const DODGE_RANGE := 70.0
const AIM_ERROR := 0.12        ## 조준 오차 (라디안). 0이면 백발백중

var _rng := RandomNumberGenerator.new()
var _wander := Vector2.ZERO
var _wander_timer := 0.0
var _attack_timer := 0.0


func _init(seed_value: int = 0) -> void:
	if seed_value != 0:
		_rng.seed = seed_value
	else:
		_rng.randomize()


func think(frame: Dictionary, my_id: int, roster: Dictionary, input: PlayerInput, dt: float) -> void:
	var players: Dictionary = frame.get("p", {})
	var me: Dictionary = players.get(my_id, {})
	input.move_dir = Vector2.ZERO
	if me.is_empty() or (int(me["fl"]) & PlayerState.FLAG_ALIVE) == 0:
		return
	var pos: Vector2 = me["pos"]
	input.move_dir = _choose_move(frame, my_id, pos)
	_attack_timer -= dt
	if _attack_timer <= 0.0:
		_attack_timer = _rng.randf_range(0.35, 0.9)
		_try_attack(players, my_id, roster, me, pos, input)


func _choose_move(frame: Dictionary, my_id: int, pos: Vector2) -> Vector2:
	# 배회: 가끔 방향을 바꾼다
	_wander_timer -= 1.0 / Tuning.TICK_RATE
	if _wander_timer <= 0.0:
		_wander_timer = _rng.randf_range(0.6, 1.4)
		_wander = Vector2.from_angle(_rng.randf() * TAU) * _rng.randf_range(0.3, 1.0)
	var move := _wander
	# 가장자리에 가까우면 중심 쪽으로
	var arena_r: float = frame.get("ar", 150.0)
	var to_center := Tuning.ARENA_CENTER - pos
	if to_center.length() > arena_r * 0.55:
		move = move * 0.3 + to_center.normalized()
	# 날아오는 투사체 피하기: 진행 방향의 수직으로 비켜선다
	for proj: Dictionary in frame.get("j", {}).values():
		if int(proj["o"]) == my_id:
			continue
		var ppos: Vector2 = proj["pos"]
		var pdir := Vector2.from_angle(proj["a"])
		var to_me := pos - ppos
		if to_me.length() < DODGE_RANGE and to_me.dot(pdir) > 0.0:
			var side := pdir.orthogonal()
			if side.dot(to_me) < 0.0:
				side = -side
			move = side * 1.5 + move * 0.3
	return move.limit_length(1.0)


func _try_attack(players: Dictionary, my_id: int, roster: Dictionary, me: Dictionary, pos: Vector2, input: PlayerInput) -> void:
	var target_pos := Vector2.INF
	var best := INF
	for id: int in players:
		var p: Dictionary = players[id]
		if id == my_id or (int(p["fl"]) & PlayerState.FLAG_ALIVE) == 0:
			continue
		var d := pos.distance_to(p["pos"])
		if d < best:
			best = d
			target_pos = p["pos"]
	if target_pos == Vector2.INF or best > 260.0:
		return
	var owned: Dictionary = roster.get(my_id, {}).get("sp", {})
	var cds: Array = me.get("cd", [])
	var aim := pos + (target_pos - pos).rotated(_rng.randf_range(-AIM_ERROR, AIM_ERROR))
	for spell: int in [Tuning.Spell.FIREBALL]:
		if owned.has(spell) and cds.size() > spell and float(cds[spell]) <= 0.0:
			input.cast_spell = spell
			input.cast_aim = aim
			input.cast_seq += 1
			return
