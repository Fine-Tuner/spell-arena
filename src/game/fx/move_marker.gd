class_name MoveMarker
extends Node2D
## 우클릭한 위치에 잠깐 나타났다 사라지는 표시.
## 입력에 대한 즉각적인 반응이라 네트워크 지연과 상관없이 내 화면에서 바로 그린다.

const DURATION := 0.35

var _t := 0.0


func _process(delta: float) -> void:
	_t += delta
	if _t >= DURATION:
		queue_free()
	else:
		queue_redraw()


func _draw() -> void:
	var k := _t / DURATION
	draw_arc(Vector2.ZERO, lerpf(7.0, 2.0, k), 0.0, TAU, 16, Color(0.55, 1.0, 0.55, 1.0 - k), 1.0)
