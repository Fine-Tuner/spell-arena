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


## 끈적이 웅덩이 위치: 아레나 가운데와 가장자리 사이에 겹치지 않게
static func random_pools(rng: RandomNumberGenerator, count: int) -> Array:
	var pools := []
	var tries := 0
	while pools.size() < count and tries < 200:
		tries += 1
		var a := rng.randf() * TAU
		var d := rng.randf_range(0.2, 0.62) * Tuning.ARENA_RADIUS
		var r := rng.randf_range(Tuning.SLIME_RADIUS.x, Tuning.SLIME_RADIUS.y)
		var c := Tuning.ARENA_CENTER + Vector2.from_angle(a) * d
		var ok := true
		for p: Vector3 in pools:
			if c.distance_to(Vector2(p.x, p.y)) < p.z + r + 12.0:
				ok = false
				break
		if ok:
			pools.append(Vector3(c.x, c.y, r))
	return pools
