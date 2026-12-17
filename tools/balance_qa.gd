extends SceneTree
## 밸런스 QA: 봇끼리 수십 경기를 화면 없이 빠르게 돌려서 숫자로 본다.
## 실행: godot --headless --path . -s tools/balance_qa.gd -- --matches=60 --players=4 [--level=1] [--seed=1]
##
## 보는 것
##   증강별: 가진 채로 치른 라운드 수, 그 라운드 승률 (기준 = 1/인원), 처치 수
##   맵별: 라운드 길이, 탈락 원인(용암·낭떠러지·체력), 맵 기믹 피격 수
##   전체: 라운드당 처치, 연속 처치(더블 이상) 나온 라운드 비율, 경기당 라운드 수

const DT := 1.0 / Tuning.TICK_RATE

var _aug_rounds := {}     ## {aug: 가진 채 치른 라운드}
var _aug_wins := {}
var _aug_kills := {}
var _aug_bought := {}
var _arena := {}          ## {kind: {rounds, time, lava, fall, hp, frog_hits, rl_shots, wind}}
var _kills := 0
var _multi_rounds := 0
var _rounds := 0
var _matches := 0
var _round_kills := 0
var _round_multi := false
var _card_kinds := {"sp": 0, "up": 0, "au": 0}
var _tier_bought := [0, 0, 0]
var _no_hazards := false
var _job_rounds := {}     ## {직업: 참가 라운드}
var _job_wins := {}
var _job_matches := {}
var _job_match_wins := {}


func _initialize() -> void:
	var args := {}
	for a in OS.get_cmdline_user_args():
		var kv := a.trim_prefix("--").split("=")
		args[kv[0]] = kv[1] if kv.size() > 1 else "1"
	var matches := int(args.get("matches", "40"))
	var players := int(args.get("players", "4"))
	var level := int(args.get("level", "1"))
	var seed_value := int(args.get("seed", "1"))
	_no_hazards = args.has("no-hazards")
	var t0 := Time.get_ticks_msec()
	for m in matches:
		_play_match(players, level, seed_value * 1000 + m)
	_report(players, (Time.get_ticks_msec() - t0) / 1000.0)
	quit()


func _play_match(count: int, level: int, seed_value: int) -> void:
	var sim := Sim.new()
	sim.rng.seed = seed_value
	sim.hazards_enabled = not _no_hazards
	var brains := {}
	var inputs := {}
	for i in count:
		var id := i + 1
		sim.add_player(id, "B%d" % id, Tuning.Platform.BOT, 0, (seed_value + i * 3) % Tuning.JOBS.size())
		brains[id] = BotBrain.new(seed_value * 10 + id, level)
		inputs[id] = PlayerInput.new()
		sim.set_input(id, inputs[id])
	sim.start_match()
	_matches += 1
	var was_shop := false
	var round_start_time := 0.0
	var elapsed := 0.0
	var roster := sim.roster()
	for tick in 60 * 60 * 10:   # 최대 10분
		var frame := sim.snapshot()
		if sim.roster_dirty:
			roster = sim.roster()
			sim.roster_dirty = false
		for id: int in brains:
			brains[id].think(frame, id, roster, inputs[id], DT)
			inputs[id].seq += 1
		var before_phase := sim.phase
		sim.step(DT)
		elapsed += DT
		if before_phase != Tuning.Phase.FIGHT and sim.phase == Tuning.Phase.FIGHT:
			round_start_time = elapsed
			_round_kills = 0
			_round_multi = false
		for ev in sim.take_events():
			_on_event(sim, ev, round_start_time, elapsed)
		var shop := sim.phase == Tuning.Phase.SHOP
		if shop and not was_shop:
			for id: int in brains:
				var before: Dictionary = sim.players[id].augments.duplicate()
				var offer_before: Array = sim.players[id].offer.duplicate(true)
				sim.auto_shop(id)
				for a: int in sim.players[id].augments:
					if not before.has(a):
						_aug_bought[a] = int(_aug_bought.get(a, 0)) + 1
						_tier_bought[int(Tuning.AUGMENTS[a]["tier"])] += 1
				for c: Dictionary in offer_before:
					if not c.is_empty():
						_card_kinds[c["k"]] += 1
		was_shop = shop
		if sim.phase == Tuning.Phase.WARMUP and tick > 10:
			break
	for p: PlayerState in sim.players.values():
		_job_matches[p.job] = int(_job_matches.get(p.job, 0)) + 1
		if p.id == sim.match_winner:
			_job_match_wins[p.job] = int(_job_match_wins.get(p.job, 0)) + 1


func _arena_stat(kind: int) -> Dictionary:
	if not _arena.has(kind):
		_arena[kind] = {"rounds": 0, "time": 0.0, "lava": 0, "fall": 0, "hp": 0, "frog_hits": 0, "rl_shots": 0, "pickups": 0, "bombs": 0}
	return _arena[kind]


func _on_event(sim: Sim, ev: Dictionary, round_start: float, now: float) -> void:
	var st := _arena_stat(sim.arena_kind)
	match ev["type"]:
		"round_end":
			_rounds += 1
			st["rounds"] += 1
			st["time"] += now - round_start
			if _round_multi:
				_multi_rounds += 1
			var winner := int(ev.get("winner", 0))
			for p: PlayerState in sim.players.values():
				_job_rounds[p.job] = int(_job_rounds.get(p.job, 0)) + 1
				if p.id == winner:
					_job_wins[p.job] = int(_job_wins.get(p.job, 0)) + 1
				for a: int in p.augments:
					_aug_rounds[a] = int(_aug_rounds.get(a, 0)) + 1
					if p.id == winner:
						_aug_wins[a] = int(_aug_wins.get(a, 0)) + 1
		"death":
			if ev.get("fall", false):
				st["fall"] += 1
			elif ev.get("lava", false):
				st["lava"] += 1
			else:
				st["hp"] += 1
			var by := int(ev.get("by", 0))
			if by != 0 and by != int(ev["id"]) and sim.players.has(by):
				_kills += 1
				_round_kills += 1
				if int(ev.get("multi", 0)) >= 2:
					_round_multi = true
				for a: int in sim.players[by].augments:
					_aug_kills[a] = int(_aug_kills.get(a, 0)) + 1
		"hit":
			if int(ev.get("spell", 0)) == Tuning.FROG_KIND:
				st["frog_hits"] += 1
		"rl_shot":
			st["rl_shots"] += 1
		"pickup":
			st["pickups"] += 1
		"bomb":
			st["bombs"] += 1


func _report(players: int, seconds: float) -> void:
	var base := 1.0 / players
	print("\n===== 밸런스 QA: %d경기 · %d라운드 · %d명 · %.1f초 =====" % [_matches, _rounds, players, seconds])
	print("경기당 라운드 %.1f · 라운드당 처치 %.2f · 연속 처치 나온 라운드 %.0f%%" % [
		float(_rounds) / maxi(_matches, 1), float(_kills) / maxi(_rounds, 1), 100.0 * _multi_rounds / maxi(_rounds, 1)])
	print("진열된 카드 비율: 새 스킬 %d · 강화 %d · 증강 %d  /  산 증강 등급: 실버 %d 골드 %d 프리즘 %d" % [
		_card_kinds["sp"], _card_kinds["up"], _card_kinds["au"], _tier_bought[0], _tier_bought[1], _tier_bought[2]])
	print("\n[맵] 라운드 · 평균 길이 · 탈락(용암/낭떠러지/체력) · 개구리 명중 · 술래 총 · 상자 · 폭탄")
	for kind: int in _arena:
		var st: Dictionary = _arena[kind]
		var r := maxi(int(st["rounds"]), 1)
		print("  %-14s %3d  %5.1f초  %d/%d/%d  개구리 %.1f/판  총 %.1f/판  상자 %.1f/판  폭탄 %.2f/판" % [
			Tuning.ARENA_NAMES[kind], st["rounds"], st["time"] / r, st["lava"], st["fall"], st["hp"],
			float(st["frog_hits"]) / r, float(st["rl_shots"]) / r, float(st["pickups"]) / r, float(st["bombs"]) / r])
	print("\n[직업] 라운드 승률 · 경기 우승률 (기준 %.0f%%)" % (base * 100.0))
	for j: int in Tuning.JOBS:
		var r := int(_job_rounds.get(j, 0))
		var m := int(_job_matches.get(j, 0))
		var rw := float(_job_wins.get(j, 0)) / maxi(r, 1)
		var flag := "  ▲강함" if rw > base * 1.35 else ("  ▼약함" if rw < base * 0.7 else "")
		print("  %-10s 라운드 %4d  승률 %4.0f%%  · 경기 %3d  우승 %4.0f%%%s" % [Tuning.JOBS[j]["name"], r, rw * 100.0, m, 100.0 * float(_job_match_wins.get(j, 0)) / maxi(m, 1), flag])
	print("\n[증강] 산 횟수 · 가진 라운드 · 승률 (기준 %.0f%%) · 라운드당 처치" % (base * 100.0))
	var rows := []
	for a: int in Tuning.AUGMENTS:
		var r := int(_aug_rounds.get(a, 0))
		var w := int(_aug_wins.get(a, 0))
		rows.append([a, r, float(w) / maxi(r, 1), float(_aug_kills.get(a, 0)) / maxi(r, 1)])
	rows.sort_custom(func(x: Array, y: Array) -> bool: return x[2] > y[2])
	for row: Array in rows:
		var a: int = row[0]
		var flag := "  ▲강함" if row[2] > base * 1.6 and row[1] >= 15 else ("  ▼약함" if row[2] < base * 0.6 and row[1] >= 15 else "")
		print("  %-14s %s  산 %3d  라운드 %4d  승률 %4.0f%%  처치 %.2f%s" % [
			Tuning.AUGMENTS[a]["name"], Tuning.TIER_NAMES[int(Tuning.AUGMENTS[a]["tier"])], int(_aug_bought.get(a, 0)), row[1], row[2] * 100.0, row[3], flag])
