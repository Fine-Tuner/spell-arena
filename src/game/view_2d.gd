class_name WorldView2D
extends Node2D
## 임시 2D 화면 (규칙 개발용). M4에서 3D 도트 화면으로 교체한다.
## View가 하는 일: 보간된 상태(frame)를 그리고, 이벤트를 연출한다. 판정은 하지 않는다.
##
## 3D 화면도 같은 함수(screen_to_world / render / play_event / show_move_marker)를 가지면
## game.gd는 바꿀 필요가 없다.

## 용암(빨강/주황)과 헷갈리지 않는 플레이어 색
const PLAYER_COLORS: Array[Color] = [
	Color("#4da6ff"), Color("#6ee06a"), Color("#b37dff"),
	Color("#5ef0e4"), Color("#ff7ad9"), Color("#f2f2f2"),
]
const LAVA := Color("#5c140c")
const LAVA_GLOW := Color("#ff7a1a")
const STONE := Color("#3b3848")
const STONE_EDGE := Color("#57526a")

var _frame := {}
var _roster := {}
var _me := 0
var _effects: Array[Dictionary] = []   ## {kind, pos, age, life, color, ...}


func screen_to_world(screen_pos: Vector2) -> Vector2:
	return screen_pos  # 2D 임시 화면은 화면 좌표 = 월드 좌표


func render(frame: Dictionary, roster: Dictionary, me: int, delta: float) -> void:
	_frame = frame
	_roster = roster
	_me = me
	for e in _effects:
		e["age"] += delta
	_effects = _effects.filter(func(e: Dictionary) -> bool: return e["age"] < e["life"])
	queue_redraw()


func play_event(ev: Dictionary) -> void:
	match ev["type"]:
		"hit":
			_add_effect({"kind": "ring", "pos": ev["pos"], "life": 0.25, "color": Color.WHITE, "size": 12.0})
		"clash":
			_add_effect({"kind": "ring", "pos": ev["pos"], "life": 0.35, "color": Color("#ffb347"), "size": 16.0})
		"fizzle":
			_add_effect({"kind": "ring", "pos": ev["pos"], "life": 0.2, "color": Color(1, 1, 1, 0.4), "size": 5.0})
		"death":
			_add_effect({"kind": "ring", "pos": ev["pos"], "life": 0.6, "color": Color("#ff7a1a"), "size": 26.0})


func show_move_marker(world_pos: Vector2) -> void:
	_add_effect({"kind": "marker", "pos": world_pos, "life": 0.35, "color": Color(0.55, 1.0, 0.55)})


static func player_color(roster: Dictionary, id: int) -> Color:
	var info: Dictionary = roster.get(id, {})
	return PLAYER_COLORS[int(info.get("slot", 0)) % PLAYER_COLORS.size()]


func _add_effect(e: Dictionary) -> void:
	e["age"] = 0.0
	_effects.append(e)


# ─────────────────────────── 그리기 ───────────────────────────

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, Tuning.WORLD_SIZE), LAVA)
	if _frame.is_empty():
		return
	_draw_arena()
	for e in _effects:
		_draw_effect(e)
	var players: Dictionary = _frame.get("p", {})
	for id: int in players:
		_draw_player(id, players[id])
	var projectiles: Dictionary = _frame.get("j", {})
	for id: int in projectiles:
		_draw_projectile(projectiles[id])


func _draw_arena() -> void:
	var c := Tuning.ARENA_CENTER
	var r: float = _frame.get("ar", Tuning.ARENA_RADIUS)
	var glow := LAVA_GLOW
	if _frame.get("aw", false) and fmod(Time.get_ticks_msec() / 1000.0, 0.4) < 0.2:
		glow = Color.WHITE  # 곧 줄어든다는 경고: 가장자리 깜빡임
	draw_circle(c, r + 4.0, glow)
	draw_circle(c, r, STONE_EDGE)
	draw_circle(c, maxf(r - 3.0, 0.0), STONE)


func _draw_player(id: int, p: Dictionary) -> void:
	var pos: Vector2 = p["pos"]
	var alive := (int(p["fl"]) & PlayerState.FLAG_ALIVE) != 0
	var color := player_color(_roster, id)
	var r := Tuning.PLAYER_RADIUS
	var body := Rect2(pos - Vector2(r, r), Vector2(r, r) * 2.0)
	if not alive:
		draw_rect(body, Color(color, 0.25), false, 1.0)
		return
	draw_rect(Rect2(body.position + Vector2(0, 3), body.size), Color(0, 0, 0, 0.35))  # 그림자
	draw_rect(body, color)
	var dir := Vector2.from_angle(p["f"])
	draw_line(pos + dir * (r + 2.0), pos + dir * (r + 7.0), Color(1, 1, 1, 0.9), 1.0)
	if id == _me:
		draw_rect(body.grow(1.0), Color.WHITE, false, 1.0)
	# 체력바
	var ratio := clampf(float(p.get("hp", Tuning.PLAYER_MAX_HP)) / Tuning.PLAYER_MAX_HP, 0.0, 1.0)
	var bar := Rect2(pos + Vector2(-8, -r - 5), Vector2(16, 2))
	draw_rect(bar, Color(0, 0, 0, 0.6))
	var hp_color := Color("#5ddf6a") if ratio > 0.5 else (Color("#ffd84d") if ratio > 0.25 else Color("#ff4d4d"))
	draw_rect(Rect2(bar.position, Vector2(bar.size.x * ratio, bar.size.y)), hp_color)
	# 이름
	var info: Dictionary = _roster.get(id, {})
	var font := ThemeDB.fallback_font
	var label: String = info.get("name", "?")
	var width := font.get_string_size(label, HORIZONTAL_ALIGNMENT_CENTER, -1, 8).x
	draw_string(font, pos + Vector2(-width / 2.0, -r - 8.0), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 8, Color(1, 1, 1, 0.85))


func _draw_projectile(j: Dictionary) -> void:
	var pos: Vector2 = j["pos"]
	var dir := Vector2.from_angle(j["a"])
	match int(j["k"]):
		Tuning.Spell.FIREBALL:
			draw_line(pos - dir * 9.0, pos, Color(1.0, 0.45, 0.1, 0.5), 3.0)
			draw_circle(pos, 4.0, Color("#ff7a1a"))
			draw_circle(pos, 2.0, Color("#fff1a8"))
		_:
			draw_circle(pos, 4.0, Color("#c77dff"))


func _draw_effect(e: Dictionary) -> void:
	var k: float = e["age"] / e["life"]
	match e["kind"]:
		"marker":
			draw_arc(e["pos"], lerpf(7.0, 2.0, k), 0.0, TAU, 16, Color(e["color"], 1.0 - k), 1.0)
		"ring":
			var size: float = e["size"]
			draw_arc(e["pos"], lerpf(size * 0.3, size, k), 0.0, TAU, 20, Color(e["color"], (1.0 - k) * e["color"].a), 2.0)
