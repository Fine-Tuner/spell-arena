class_name Sim
extends RefCounted
## 게임 규칙 (호스트 전용).
## 네트워크·그림과 분리된 순수 로직이라 tests/에서 직접 돌려 검증할 수 있다.
##
## 호스트는 매 틱: set_input() → step() → snapshot()/take_events()를 클라이언트에 보낸다.

var tick := 0
var phase: int = Tuning.Phase.WARMUP
var players: Dictionary[int, PlayerState] = {}
var roster_dirty := true       ## 명단(이름·점수 등)이 바뀌었음 → 호스트가 다시 보낸다

var _events: Array[Dictionary] = []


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


# ─────────────────────────── 틱 ───────────────────────────

func step(dt: float) -> void:
	tick += 1
	for p: PlayerState in players.values():
		if p.alive:
			p.step_movement(dt)
	_separate_players()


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


# ─────────────────────────── 내보내기 ───────────────────────────

## 클라이언트에 보낼 현재 상태. 키를 짧게 써서 패킷 크기를 줄인다.
##   t: 틱, ph: 단계, p: 플레이어들
func snapshot() -> Dictionary:
	var ps := {}
	for id: int in players:
		var p: PlayerState = players[id]
		ps[id] = {"pos": p.position, "f": p.facing, "fl": p.flags(), "w": p.warp}
	return {"t": tick, "ph": phase, "p": ps}


## 자주 안 바뀌는 정보 (이름·색·플랫폼). 바뀔 때만 reliable로 보낸다.
func roster() -> Dictionary:
	var r := {}
	for id: int in players:
		var p: PlayerState = players[id]
		r[id] = {"slot": p.slot, "name": p.name, "pf": p.platform}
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
