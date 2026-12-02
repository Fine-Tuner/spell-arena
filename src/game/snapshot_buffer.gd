class_name SnapshotBuffer
extends RefCounted
## 클라이언트 전용: 호스트가 보낸 스냅샷을 모아두고 "조금 과거 시점"의 위치를 보간해서 돌려준다.
##
## 왜 일부러 과거를 그리나?
##   패킷은 불규칙한 간격으로 도착한다. 최신 값을 바로 그리면 화면이 뚝뚝 끊긴다.
##   INTERP_DELAY_TICKS만큼 늦게 그리면 거의 항상 "앞뒤 스냅샷 두 개"가 손에 있어서
##   그 사이를 부드럽게 이어 그릴 수 있다. 대신 그만큼 화면이 늦다 (트레이드오프).


class Snapshot:
	var tick: int
	var positions: Dictionary  ## {peer_id: Vector2}

	func _init(p_tick: int, p_positions: Dictionary) -> void:
		tick = p_tick
		positions = p_positions


const MAX_SNAPSHOTS := 32      ## 30Hz 기준 약 1초 분량
const RESYNC_TICKS := 30.0     ## 보간 시계가 이만큼 어긋나면 그냥 맞춰버린다

var _buffer: Array[Snapshot] = []
var _render_tick := -1.0


func push(tick: int, positions: Dictionary) -> void:
	if not _buffer.is_empty() and tick <= _buffer.back().tick:
		return  # 늦게 도착했거나 중복된 패킷
	_buffer.append(Snapshot.new(tick, positions))
	if _buffer.size() > MAX_SNAPSHOTS:
		_buffer.pop_front()


## 매 프레임 호출: 그릴 시점(_render_tick)을 앞으로 진행시킨다.
func advance(delta: float) -> void:
	if _buffer.is_empty():
		return
	var latest := float(_buffer.back().tick)
	var target := latest - Tuning.INTERP_DELAY_TICKS
	if _render_tick < 0.0 or absf(_render_tick - target) > RESYNC_TICKS:
		_render_tick = target
		return
	_render_tick += delta * Tuning.TICK_RATE
	# 내 컴퓨터 시계와 호스트 시계는 조금씩 어긋난다 → 목표 쪽으로 천천히 당겨서 보정
	_render_tick = lerpf(_render_tick, target, 1.0 - exp(-delta * 2.0))
	# 미래는 모르니까, 패킷이 끊기면 최신 스냅샷에서 멈춰 기다린다
	_render_tick = minf(_render_tick, latest)


## 현재 그릴 시점의 {peer_id: 위치}
func sample() -> Dictionary:
	if _buffer.is_empty():
		return {}
	var older: Snapshot = _buffer[0]
	if _render_tick <= older.tick:
		return older.positions
	for i in range(1, _buffer.size()):
		var newer: Snapshot = _buffer[i]
		if newer.tick >= _render_tick:
			var t := (_render_tick - older.tick) / float(newer.tick - older.tick)
			return _lerp(older.positions, newer.positions, t)
		older = newer
	return older.positions


static func _lerp(a: Dictionary, b: Dictionary, t: float) -> Dictionary:
	var out := {}
	for id: int in b:
		out[id] = (a[id] as Vector2).lerp(b[id], t) if a.has(id) else b[id]
	return out
