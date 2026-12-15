class_name WorldOverlay
extends Control
## 3D 화면 위에 겹쳐 그리는 2D: 이름·체력바·플랫폼 아이콘, 우클릭 표시, 조준선, 간단한 고리 효과.
## SubViewport 안(640×360 저해상도)에 있어서 3D와 똑같이 도트로 확대된다 → 픽셀 폰트가 또렷하게 맞는다.

var view: WorldView3D

var _frame := {}
var _roster := {}
var _me := 0
var _aim := {}                         ## {spell, dir}
var _effects: Array[Dictionary] = []   ## {kind, pos(시뮬 좌표), age, life, color, size, ...}


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func update_state(frame: Dictionary, roster: Dictionary, me: int, delta: float) -> void:
	_frame = frame
	_roster = roster
	_me = me
	for e in _effects:
		e["age"] += delta
	_effects = _effects.filter(func(e: Dictionary) -> bool: return e["age"] < e["life"])
	queue_redraw()


func add_effect(e: Dictionary) -> void:
	e["age"] = 0.0
	_effects.append(e)


func set_aim(spell: int, dir: Vector2, active: bool) -> void:
	_aim = {"spell": spell, "dir": dir} if active and dir != Vector2.ZERO else {}


func _draw() -> void:
	if _frame.is_empty():
		return
	for e in _effects:
		_draw_effect(e)
	_draw_aim()
	if not view.show_tags:
		return
	var players: Dictionary = _frame.get("p", {})
	for id: int in players:
		var p: Dictionary = players[id]
		if (int(p["fl"]) & PlayerState.FLAG_ALIVE) != 0:
			_draw_tag(id, p)
	_draw_warnings()


## 머리 위: [아이콘] 이름 + 체력바
func _draw_tag(id: int, p: Dictionary) -> void:
	var head := view.project_on_grid(p["pos"], 2.0)
	var info: Dictionary = _roster.get(id, {})
	var font := Look.FONT_SMALL
	var label: String = info.get("name", "?")
	var width := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 9).x
	var name_pos := head + Vector2(-width / 2.0 + 5.0, -6.0)
	var text_color := Color(1, 1, 0.75) if id == _me else Color(1, 1, 1, 0.9)
	draw_string_outline(font, name_pos, label, HORIZONTAL_ALIGNMENT_LEFT, -1, 9, 2, Color(0, 0, 0, 0.85))
	draw_string(font, name_pos, label, HORIZONTAL_ALIGNMENT_LEFT, -1, 9, text_color)
	Look.draw_platform_icon(self, info.get("pf", Tuning.Platform.PC), name_pos + Vector2(-7, -4), text_color)
	var ratio := clampf(float(p.get("hp", Tuning.PLAYER_MAX_HP)) / Tuning.PLAYER_MAX_HP, 0.0, 1.0)
	var bar := Rect2(head + Vector2(-10, -2), Vector2(20, 3))
	draw_rect(bar.grow(1.0), Color(0, 0, 0, 0.8))
	draw_rect(Rect2(bar.position, Vector2(roundf(bar.size.x * ratio), bar.size.y)), Look.hp_color(ratio))


func _draw_aim() -> void:
	var players: Dictionary = _frame.get("p", {})
	if _aim.is_empty() or not players.has(_me):
		return
	var from: Vector2 = players[_me]["pos"]
	var dir: Vector2 = _aim["dir"]
	var spell: int = _aim["spell"]
	var length := minf(float(Tuning.SPELLS[spell].get("range", 140.0)), 140.0)
	var c: Color = Look.SPELL_COLORS.get(spell, Color.WHITE)
	var d := 12.0
	while d < length:
		var a := view.project(from + dir * d, 0.05)
		var b := view.project(from + dir * minf(d + 4.0, length), 0.05)
		draw_line(a, b, c, 1.0)
		d += 8.0
	if spell == Tuning.Spell.BLINK:
		_ground_ring(from + dir * length, Tuning.PLAYER_RADIUS, c, 1.0)


func _draw_effect(e: Dictionary) -> void:
	var k: float = e["age"] / e["life"]
	var c: Color = e["color"]
	match e["kind"]:
		"marker":
			_ground_ring(e["pos"], lerpf(8.0, 2.0, k), Color(c, 1.0 - k), 1.0)
		"ring":
			_ground_ring(e["pos"], lerpf(e["size"] * 0.3, e["size"], k), Color(c, (1.0 - k) * c.a), 2.0)
		"shock":
			# 충격파: 빠르게 퍼지는 굵은 고리(3→1픽셀) + 안쪽 얇은 고리 + 처음 잠깐 사방으로 뻗는 짧은 선
			var spread := 1.0 - pow(1.0 - k, 3.0)
			var r: float = lerpf(e["size"] * 0.2, e["size"], spread)
			_ground_ring(e["pos"], r, Color(c, 1.0 - k), lerpf(3.0, 1.0, k))
			_ground_ring(e["pos"], r * 0.6, Color(Color.WHITE, (1.0 - k) * 0.7), 1.0)
			if k < 0.45:
				var center := view.project(e["pos"], 0.3)
				var px := view.pixels_per_unit() * r
				var squash := view.ground_squash()
				for i in 8:
					var a2 := TAU * i / 8.0 + 0.2
					var dir := Vector2(cos(a2), sin(a2) * squash)
					draw_line((center + dir * px * 0.75).round(), (center + dir * px * 1.15).round(), Color(Color.WHITE, 1.0 - k / 0.45), 1.0)
		"number":
			# 피해량 숫자: 위로 떠오르며 사라진다. 치명타는 굵은 2배 크기 + 위에 "치명타!"
			var p := view.project(e["pos"], 1.6 + k * 0.8).round()
			var alpha := clampf(2.0 - k * 2.0, 0.0, 1.0)
			if not e.get("crit", false):
				_centered_text(Look.FONT, 11, e["text"], p, Color(c, alpha), alpha)
				return
			# 처음 0.08초는 하얗게 번쩍 → 금색
			var col := Color(Look.CRIT_SPARK, alpha) if e["age"] < 0.08 else Color(c, alpha)
			var text: String = e["text"]
			if text != "":
				_centered_text(Look.FONT_BOLD, 22, text, p + Vector2(0, 6), col, alpha)
			_centered_text(Look.FONT_BOLD, 11, Look.CRIT_TEXT, p - Vector2(0, 14 if text != "" else 0), col, alpha)
		"stars":
			# 치명타: 가운데 큰 별이 번쩍이고, 작은 별들이 사방으로 튄다 (도트처럼 1픽셀 선으로)
			var center := view.project(e["pos"], 0.8).round()
			var alpha := 1.0 - k
			_pixel_star(center, roundi(lerpf(11.0, 2.0, k)), Color(Look.CRIT_SPARK, alpha))
			var rng := RandomNumberGenerator.new()
			rng.seed = e["seed"]
			var spread := 1.0 - pow(1.0 - k, 3.0)   # 처음에 빨리 퍼지고 점점 느려짐
			for i in 7:
				var angle := TAU * i / 7.0 + rng.randf_range(-0.35, 0.35)
				var dist := rng.randf_range(16.0, 30.0) * spread
				var pos := center + Vector2.from_angle(angle) * dist * Vector2(1.0, 0.75) - Vector2(0, k * 6.0)
				_pixel_star(pos.round(), 3 if k < 0.6 else 2, Color(c, alpha))
		"bolt":
			var from := view.project(e["from"], 0.55)
			var to := view.project(e["to"], 0.55)
			var rng := RandomNumberGenerator.new()
			rng.seed = e["seed"] + int(e["age"] * 30.0)  # 지직거리도록 몇 프레임마다 모양이 바뀜
			# 끝무렵엔 한 프레임 건너 한 번씩만 그려서 지직지직 꺼진다
			if k > 0.6 and int(e["age"] * 60.0) % 2 == 0:
				return
			var pts := PackedVector2Array([from])
			var normal := (to - from).orthogonal().normalized()
			var segs := 9
			for i in range(1, segs):
				pts.append((from.lerp(to, float(i) / segs) + normal * rng.randf_range(-5.0, 5.0)).round())
			pts.append(to)
			var glow := Color(c, (1.0 - k) * 0.35)
			draw_polyline(pts, glow, 9.0)                                  # 바깥 빛
			draw_polyline(pts, Color(c, (1.0 - k) * 0.85), 4.0)            # 본색
			draw_polyline(pts, Color(1, 1, 0.92, 1.0 - k * 0.4), 2.0)      # 하얀 심
			# 곁가지 2개: 중간쯤에서 비스듬히 갈라진다
			for b in 2:
				var at: int = rng.randi_range(2, segs - 3)
				var side := 1.0 if b == 0 else -1.0
				var branch := PackedVector2Array([pts[at]])
				var bdir := ((to - from).normalized() * 0.6 + normal * side).normalized()
				for j in range(1, 4):
					branch.append((pts[at] + bdir * j * 6.0 + normal * rng.randf_range(-2.0, 2.0)).round())
				draw_polyline(branch, Color(c, (1.0 - k) * 0.8), 2.0)
				draw_polyline(branch, Color(1, 1, 0.92, (1.0 - k) * 0.8), 1.0)


## 가운데 정렬 글자 + 검은 테두리 (p = 글자 기준선 가운데)
func _centered_text(font: Font, size: int, text: String, p: Vector2, color: Color, alpha: float) -> void:
	var w := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	var at := (p - Vector2(w / 2.0, 0)).round()
	draw_string_outline(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, 3, Color(0, 0, 0, alpha))
	draw_string(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, color)


## 픽셀 별 (✦ 모양): 가로·세로 1픽셀 팔 + 짧은 대각선. arm = 팔 길이(픽셀)
func _pixel_star(center: Vector2, arm: int, color: Color) -> void:
	draw_rect(Rect2(center + Vector2(-arm, 0), Vector2(arm * 2 + 1, 1)), color)
	draw_rect(Rect2(center + Vector2(0, -arm), Vector2(1, arm * 2 + 1)), color)
	var diag := floori(arm / 3.0)
	for i in range(1, diag + 1):
		for s: Vector2 in [Vector2(1, 1), Vector2(-1, 1), Vector2(1, -1), Vector2(-1, -1)]:
			draw_rect(Rect2(center + s * i, Vector2.ONE), color)


## 바닥에 납작하게 누운 원 (카메라가 기울어서 타원으로 보인다)
func _ground_ring(world_pos: Vector2, radius: float, color: Color, width: float) -> void:
	var center := view.project(world_pos, 0.02)
	var px := view.pixels_per_unit() * radius
	draw_set_transform(center, 0.0, Vector2(1.0, view.ground_squash()))
	draw_arc(Vector2.ZERO, px, 0.0, TAU, 24, color, width)
	draw_set_transform(Vector2.ZERO)


## 땅에 그리는 예고: 떨어질 보급 상자 자리(색 원이 좁혀 들어옴), 운석 자리(붉은 원 + 채워지는 안쪽, 깜빡임)
func _draw_warnings() -> void:
	for pk: Dictionary in _frame.get("pk", {}).values():
		var f := float(pk.get("f", 0.0))
		var c: Color = Look.BUFF_COLORS[int(pk["k"])]
		if f > 0.0:
			var k := f / Tuning.SUPPLY_FALL
			_ground_ring(pk["pos"], lerpf(6.0, 18.0, k), Color(c, 0.9), 1.0)
			_ground_ring(pk["pos"], 6.0, Color(0, 0, 0, 0.5), 2.0)
	for m: Dictionary in _frame.get("mt", {}).values():
		var k := 1.0 - clampf(float(m["t"]) / Tuning.METEOR_WARN, 0.0, 1.0)   # 0 → 1 (떨어지기 직전)
		var blink := 1.0 if fmod(Time.get_ticks_msec() / 1000.0, 0.16) < 0.08 or k < 0.6 else 0.5
		_ground_ring(m["pos"], Tuning.METEOR_RADIUS, Color(1.0, 0.25, 0.15, 0.9 * blink), 2.0)
		_ground_ring(m["pos"], Tuning.METEOR_RADIUS * k, Color(1.0, 0.45, 0.2, 0.6), 1.0)
