class_name WorldView2D
extends Node2D
## 임시 2D 화면 (규칙 개발용). M4에서 3D 도트 화면으로 교체한다.
## View가 하는 일: 보간된 상태(frame)를 그리고, 이벤트를 연출한다. 판정은 하지 않는다.
##
## 3D 화면도 같은 함수(screen_to_world / render / play_event / show_move_marker)를 가지면
## game.gd는 바꿀 필요가 없다.

const LAVA := Color("#5c140c")
const LAVA_GLOW := Color("#ff7a1a")
const STONE := Color("#3b3848")
const STONE_EDGE := Color("#57526a")

var _frame := {}
var _roster := {}
var _me := 0
var _effects: Array[Dictionary] = []   ## {kind, pos, age, life, color, ...}


var _aim := {}   ## 모바일 조준선 {spell, dir}


func _ready() -> void:
	# 화면 비율이 16:9가 아니어도(폰) 아레나가 가운데 오도록 카메라를 아레나 중심에 둔다
	var cam := Camera2D.new()
	cam.position = Tuning.ARENA_CENTER
	add_child(cam)


func screen_to_world(screen_pos: Vector2) -> Vector2:
	return get_canvas_transform().affine_inverse() * screen_pos


func world_to_screen(world_pos: Vector2) -> Vector2:
	return get_canvas_transform() * world_pos


## 모바일에서 스킬 버튼을 끄는 동안 내 캐릭터에서 조준선을 그린다
func show_aim(spell: int, dir: Vector2, active: bool) -> void:
	_aim = {"spell": spell, "dir": dir} if active and dir != Vector2.ZERO else {}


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
			if ev.get("crit", false):  # 치명타: 큰 금색 고리 + 글자
				_add_effect({"kind": "ring", "pos": ev["pos"], "life": 0.4, "color": Look.CRIT_COLOR, "size": 24.0})
				_add_effect({"kind": "text", "pos": ev["pos"], "life": 0.8, "color": Look.CRIT_COLOR, "text": Look.CRIT_TEXT})
		"clash":
			_add_effect({"kind": "ring", "pos": ev["pos"], "life": 0.35, "color": Color("#ffb347"), "size": 16.0})
		"fizzle":
			_add_effect({"kind": "ring", "pos": ev["pos"], "life": 0.2, "color": Color(1, 1, 1, 0.4), "size": 5.0})
		"death":
			_add_effect({"kind": "ring", "pos": ev["pos"], "life": 0.6, "color": Color("#ff7a1a"), "size": 26.0})
		"lightning":
			_add_effect({"kind": "bolt", "from": ev["from"], "to": ev["to"], "life": 0.18, "color": Look.SPELL_COLORS[Tuning.Spell.LIGHTNING], "seed": randi()})
		"blink":
			var c: Color = Look.SPELL_COLORS[Tuning.Spell.BLINK]
			_add_effect({"kind": "ring", "pos": ev["from"], "life": 0.3, "color": c, "size": 12.0})
			_add_effect({"kind": "ring", "pos": ev["to"], "life": 0.3, "color": c, "size": 12.0})
		"reflect":
			_add_effect({"kind": "ring", "pos": ev["pos"], "life": 0.25, "color": Look.SPELL_COLORS[Tuning.Spell.REFLECT], "size": 10.0})


func show_move_marker(world_pos: Vector2) -> void:
	_add_effect({"kind": "marker", "pos": world_pos, "life": 0.35, "color": Color(0.55, 1.0, 0.55)})


func _add_effect(e: Dictionary) -> void:
	e["age"] = 0.0
	_effects.append(e)


# ─────────────────────────── 그리기 ───────────────────────────

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, Tuning.WORLD_SIZE).grow(600.0), LAVA)  # 넓은 화면에서도 용암이 끝까지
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
	_draw_aim(players)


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
	var color := Look.player_color(_roster, id)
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
	if int(p["fl"]) & PlayerState.FLAG_SHIELD:
		draw_arc(pos, r + 5.0, 0.0, TAU, 20, Look.SPELL_COLORS[Tuning.Spell.REFLECT], 1.5)
	# 체력바
	var ratio := clampf(float(p.get("hp", Tuning.PLAYER_MAX_HP)) / float(p.get("mh", Tuning.PLAYER_MAX_HP)), 0.0, 1.0)
	var bar := Rect2(pos + Vector2(-8, -r - 5), Vector2(16, 2))
	draw_rect(bar, Color(0, 0, 0, 0.6))
	draw_rect(Rect2(bar.position, Vector2(bar.size.x * ratio, bar.size.y)), Look.hp_color(ratio))
	# 이름
	var info: Dictionary = _roster.get(id, {})
	var font := Look.FONT_SMALL
	var label: String = info.get("name", "?")
	var width := font.get_string_size(label, HORIZONTAL_ALIGNMENT_CENTER, -1, 9).x
	var name_pos := pos + Vector2(-width / 2.0 + 6.0, -r - 8.0)
	draw_string(font, name_pos, label, HORIZONTAL_ALIGNMENT_LEFT, -1, 9, Color(1, 1, 1, 0.85))
	Look.draw_platform_icon(self, info.get("pf", Tuning.Platform.PC), name_pos + Vector2(-7, -3))


func _draw_aim(players: Dictionary) -> void:
	if _aim.is_empty() or not players.has(_me):
		return
	var from: Vector2 = players[_me]["pos"]
	var dir: Vector2 = _aim["dir"]
	var spell: int = _aim["spell"]
	var length := minf(float(Tuning.SPELLS[spell].get("range", 140.0)), 140.0)
	var c: Color = Look.SPELL_COLORS.get(spell, Color.WHITE)
	var dash := 6.0
	var d := 10.0
	while d < length:
		draw_line(from + dir * d, from + dir * minf(d + dash * 0.6, length), Color(c, 0.8), 1.5)
		d += dash
	if spell == Tuning.Spell.BLINK:
		draw_arc(from + dir * length, Tuning.PLAYER_RADIUS, 0.0, TAU, 16, Color(c, 0.8), 1.0)


func _draw_projectile(j: Dictionary) -> void:
	var pos: Vector2 = j["pos"]
	var dir := Vector2.from_angle(j["a"])
	var c: Color = Look.SPELL_COLORS.get(int(j["k"]), Color.WHITE)
	draw_line(pos - dir * 9.0, pos, Color(c, 0.5), 3.0)
	draw_circle(pos, 4.0, c)
	draw_circle(pos, 2.0, c.lightened(0.6))


func _draw_effect(e: Dictionary) -> void:
	var k: float = e["age"] / e["life"]
	match e["kind"]:
		"marker":
			draw_arc(e["pos"], lerpf(7.0, 2.0, k), 0.0, TAU, 16, Color(e["color"], 1.0 - k), 1.0)
		"bolt":
			var from: Vector2 = e["from"]
			var to: Vector2 = e["to"]
			var rng := RandomNumberGenerator.new()
			rng.seed = e["seed"]
			var pts := PackedVector2Array([from])
			var normal := (to - from).orthogonal().normalized()
			for i in range(1, 8):
				pts.append(from.lerp(to, i / 8.0) + normal * rng.randf_range(-4.0, 4.0))
			pts.append(to)
			draw_polyline(pts, Color(e["color"], 1.0 - k), 2.0)
		"ring":
			var size: float = e["size"]
			draw_arc(e["pos"], lerpf(size * 0.3, size, k), 0.0, TAU, 20, Color(e["color"], (1.0 - k) * e["color"].a), 2.0)
		"text":
			var text: String = e["text"]
			var w := Look.FONT.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x
			var at := (e["pos"] as Vector2) + Vector2(-w / 2.0, -16.0 - k * 10.0)
			draw_string_outline(Look.FONT, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, 3, Color(0, 0, 0, 1.0 - k))
			draw_string(Look.FONT, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(e["color"], 1.0 - k))
