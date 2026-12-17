class_name SnapshotBuffer
extends RefCounted
## 클라이언트 전용: 호스트가 보낸 스냅샷을 모아두고 "조금 과거 시점"의 상태를 보간해서 돌려준다.
##
## 왜 일부러 과거를 그리나?
##   패킷은 불규칙한 간격으로 도착한다. 최신 값을 바로 그리면 화면이 뚝뚝 끊긴다.
##   INTERP_DELAY_TICKS만큼 늦게 그리면 거의 항상 "앞뒤 스냅샷 두 개"가 손에 있어서
##   그 사이를 부드럽게 이어 그릴 수 있다. 대신 그만큼 화면이 늦다 (트레이드오프).

const MAX_SNAPSHOTS := 32      ## 30Hz 기준 약 1초 분량
const RESYNC_TICKS := 30.0     ## 보간 시계가 이만큼 어긋나면 그냥 맞춰버린다

var render_tick := -1.0        ## 지금 화면에 그리는 시점 (이벤트 재생 타이밍에도 쓴다)

var _buffer: Array[Dictionary] = []


func push(snap: Dictionary) -> void:
	var tick: int = snap.get("t", -1)
	if not _buffer.is_empty() and tick <= int(_buffer.back()["t"]):
		return  # 늦게 도착했거나 중복된 패킷
	_buffer.append(snap)
	if _buffer.size() > MAX_SNAPSHOTS:
		_buffer.pop_front()


## 매 프레임 호출: 그릴 시점을 앞으로 진행시킨다.
func advance(delta: float) -> void:
	if _buffer.is_empty():
		return
	var latest := float(_buffer.back()["t"])
	var target := latest - Tuning.INTERP_DELAY_TICKS
	if render_tick < 0.0 or absf(render_tick - target) > RESYNC_TICKS:
		render_tick = target
		return
	render_tick += delta * Tuning.TICK_RATE
	# 내 컴퓨터 시계와 호스트 시계는 조금씩 어긋난다 → 목표 쪽으로 천천히 당겨서 보정
	render_tick = lerpf(render_tick, target, 1.0 - exp(-delta * 2.0))
	# 미래는 모르니까, 패킷이 끊기면 최신 스냅샷에서 멈춰 기다린다
	render_tick = minf(render_tick, latest)


## 현재 그릴 시점의 상태
func sample() -> Dictionary:
	if _buffer.is_empty():
		return {}
	var older: Dictionary = _buffer[0]
	if render_tick <= float(older["t"]):
		return older
	for i in range(1, _buffer.size()):
		var newer: Dictionary = _buffer[i]
		if float(newer["t"]) >= render_tick:
			var t := (render_tick - float(older["t"])) / float(int(newer["t"]) - int(older["t"]))
			return lerp_frames(older, newer, t)
		older = newer
	return older


## 두 스냅샷 사이를 t(0~1)만큼 보간한다. 위치·각도·체력 같은 연속값만 섞고, 나머지는 b를 쓴다.
static func lerp_frames(a: Dictionary, b: Dictionary, t: float) -> Dictionary:
	if a.is_empty():
		return b
	var out := b.duplicate()
	for key: String in ["ar", "pt"]:
		if a.has(key) and b.has(key) and a.get("ph") == b.get("ph"):
			out[key] = lerpf(a[key], b[key], t)
	out["p"] = _lerp_entities(a.get("p", {}), b.get("p", {}), t)
	out["j"] = _lerp_entities(a.get("j", {}), b.get("j", {}), t)
	out["cl"] = _lerp_entities(a.get("cl", {}), b.get("cl", {}), t)   # 그림자 분신
	return out


static func _lerp_entities(a: Dictionary, b: Dictionary, t: float) -> Dictionary:
	var out := {}
	for id: int in b:
		var eb: Dictionary = b[id]
		if not a.has(id):
			out[id] = eb
			continue
		var ea: Dictionary = a[id]
		if ea.get("w") != eb.get("w"):
			out[id] = eb  # 순간이동/리스폰: 미끄러지듯 보간하지 않고 바로 옮긴다
			continue
		var e := eb.duplicate()
		e["pos"] = (ea["pos"] as Vector2).lerp(eb["pos"], t)
		if eb.has("f"):
			e["f"] = lerp_angle(ea["f"], eb["f"], t)
		if eb.has("hp"):
			e["hp"] = lerpf(ea["hp"], eb["hp"], t)
		out[id] = e
	return out
