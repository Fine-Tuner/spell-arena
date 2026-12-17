class_name Terrain
## 라운드 맵(Tuning.Arena)의 지형 판정. 호스트 Sim과 참가자 예측(OwnPredictor)이 같은 함수를 써서
## 빙판·끈적이 위에서도 예측이 어긋나지 않는다.
##
## terrain 사전: {"kind": Tuning.Arena, "pools": [Vector3(x, y, 반지름), ...]}


static func make(kind: int, pools: Array = []) -> Dictionary:
	return {"kind": kind, "pools": pools}


static func is_ice(terrain: Dictionary) -> bool:
	return int(terrain.get("kind", 0)) == Tuning.Arena.ICE


static func in_slime(terrain: Dictionary, pos: Vector2) -> bool:
	if int(terrain.get("kind", 0)) != Tuning.Arena.SLIME:
		return false
	for pool: Vector3 in terrain.get("pools", []):
		if pos.distance_to(Vector2(pool.x, pool.y)) < pool.z:
			return true
	return false


## 도넛 맵: 가운데 용암 구멍 안인가 (구멍은 아레나와 같은 비율로 줄어든다)
static func in_hole(terrain: Dictionary, pos: Vector2, arena_radius: float) -> bool:
	if int(terrain.get("kind", 0)) != Tuning.Arena.DONUT:
		return false
	return pos.distance_to(Tuning.ARENA_CENTER) < hole_radius(arena_radius)


static func hole_radius(arena_radius: float) -> float:
	return Tuning.DONUT_HOLE * arena_radius / Tuning.ARENA_RADIUS


## 돌기둥 숲: 기둥 안으로 들어가지 않게 밀어낸다 (호스트·참가자 예측이 같은 함수를 쓴다)
static func push_out_pillars(terrain: Dictionary, pos: Vector2, radius: float) -> Vector2:
	if int(terrain.get("kind", 0)) != Tuning.Arena.PILLARS:
		return pos
	for pl: Vector3 in terrain.get("pools", []):
		var c := Vector2(pl.x, pl.y)
		var d := pos - c
		var min_d := pl.z + radius
		if d.length() < min_d:
			pos = c + (d.normalized() if d.length() > 0.01 else Vector2.RIGHT) * min_d
	return pos


## 투사체가 기둥에 부딪혔나
static func hits_pillar(terrain: Dictionary, pos: Vector2, radius: float) -> bool:
	if int(terrain.get("kind", 0)) != Tuning.Arena.PILLARS:
		return false
	for pl: Vector3 in terrain.get("pools", []):
		if pos.distance_to(Vector2(pl.x, pl.y)) < pl.z + radius:
			return true
	return false


## 통통 버섯밭: 지금 밟은 버섯 (없으면 Vector3.INF)
static func mushroom_at(terrain: Dictionary, pos: Vector2) -> Vector3:
	if int(terrain.get("kind", 0)) != Tuning.Arena.BOUNCY:
		return Vector3.INF
	for pl: Vector3 in terrain.get("pools", []):
		if pos.distance_to(Vector2(pl.x, pl.y)) < pl.z:
			return pl
	return Vector3.INF


## 끈적이 웅덩이·버섯·기둥 위치: 아레나 가운데와 가장자리 사이에 겹치지 않게
static func random_pools(rng: RandomNumberGenerator, count: int, radius_range: Vector2 = Tuning.SLIME_RADIUS) -> Array:
	var pools := []
	var tries := 0
	while pools.size() < count and tries < 200:
		tries += 1
		var a := rng.randf() * TAU
		var d := rng.randf_range(0.2, 0.62) * Tuning.ARENA_RADIUS
		var r := rng.randf_range(radius_range.x, radius_range.y)
		var c := Tuning.ARENA_CENTER + Vector2.from_angle(a) * d
		var ok := true
		for p: Vector3 in pools:
			if c.distance_to(Vector2(p.x, p.y)) < p.z + r + 12.0:
				ok = false
				break
		if ok:
			pools.append(Vector3(c.x, c.y, r))
	return pools
