extends Node2D
## 용암 바다와 가운데 원형 발판. 지금은 도형으로만 그린다. (나중에 타일/셰이더로 교체)

const LAVA := Color("#5c140c")
const LAVA_GLOW := Color("#ff7a1a")
const STONE := Color("#3b3848")
const STONE_EDGE := Color("#57526a")


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, Tuning.WORLD_SIZE), LAVA)
	draw_circle(Tuning.ARENA_CENTER, Tuning.ARENA_RADIUS + 4.0, LAVA_GLOW)
	draw_circle(Tuning.ARENA_CENTER, Tuning.ARENA_RADIUS, STONE_EDGE)
	draw_circle(Tuning.ARENA_CENTER, Tuning.ARENA_RADIUS - 3.0, STONE)
