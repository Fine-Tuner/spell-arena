class_name PlayerView
extends Node2D
## 플레이어 한 명의 "그림". 위치는 game.gd가 매 프레임 정해준다.
## 지금은 색 네모. 나중에 8방향 도트 스프라이트로 교체한다.
## (게임 로직과 그림을 분리해 두면 아트를 바꿔도 로직은 건드릴 필요가 없다)

## 용암(빨강/주황)과 헷갈리지 않는 색들
const COLORS: Array[Color] = [
	Color("#4da6ff"), Color("#6ee06a"), Color("#b37dff"),
	Color("#5ef0e4"), Color("#ff7ad9"), Color("#f2f2f2"),
]

var slot := 0
var is_local := false
var aim_dir := Vector2.RIGHT:
	set(value):
		if value != aim_dir:
			aim_dir = value
			queue_redraw()


func _draw() -> void:
	var r := Tuning.PLAYER_RADIUS
	var body := Rect2(-r, -r, r * 2.0, r * 2.0)
	draw_rect(Rect2(body.position + Vector2(0, 3), body.size), Color(0, 0, 0, 0.35))  # 그림자
	draw_rect(body, COLORS[slot % COLORS.size()])
	if is_local:
		draw_rect(body.grow(1.0), Color.WHITE, false, 1.0)
		# 조준 방향 표시 (나중에 스킬이 날아갈 방향)
		draw_line(aim_dir * (r + 3.0), aim_dir * (r + 8.0), Color(1, 1, 1, 0.8), 1.0)
