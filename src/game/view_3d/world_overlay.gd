class_name WorldOverlay
extends Control
## 3D 화면 위에 겹쳐 그리는 2D: 이름·체력바·플랫폼 아이콘, 우클릭 표시, 조준선, 간단한 고리 효과.
## SubViewport 안(640×360 저해상도)에 있어서 3D와 똑같이 도트로 확대된다 → 픽셀 폰트가 또렷하게 맞는다.

var view: WorldView3D

## pixelfx로 만든 스프라이트 시트 (assets/fx, MIT). [그림, 프레임 수, fps, 칸 가로, 칸 세로, 열 수, 기준점]
const SHEETS := {
	"clone_poof": [preload("res://assets/fx/clone_poof.png"), 49, 30, 112, 92, 7, Vector2(56, 80)],
	"dud_poof": [preload("res://assets/fx/dud_poof.png"), 49, 30, 112, 92, 7, Vector2(56, 80)],
	"bomb_pow": [preload("res://assets/fx/bomb_pow.png"), 33, 30, 184, 144, 6, Vector2(92, 72)],
	"pickup_burst": [preload("res://assets/fx/pickup_burst.png"), 42, 30, 112, 108, 7, Vector2(56, 94)],
	"confused": [preload("res://assets/fx/confused.png"), 72, 30, 60, 78, 10, Vector2(30, 70)],
	"cursed": [preload("res://assets/fx/cursed.png"), 72, 30, 64, 84, 10, Vector2(32, 76)],
	# M16 신비 상자 2탄·웃긴 증강
	"sleep": [preload("res://assets/fx/sleep.png"), 72, 30, 60, 82, 10, Vector2(26, 74)],
	"charmed": [preload("res://assets/fx/charmed.png"), 72, 30, 60, 76, 10, Vector2(30, 68)],
	"frozen": [preload("res://assets/fx/frozen.png"), 60, 30, 72, 64, 8, Vector2(36, 54)],
	"ghost": [preload("res://assets/fx/ghost.png"), 72, 30, 96, 100, 9, Vector2(48, 90)],
	"tornado": [preload("res://assets/fx/tornado.png"), 60, 30, 196, 168, 8, Vector2(98, 152)],
	"confetti": [preload("res://assets/fx/confetti.png"), 103, 30, 200, 140, 9, Vector2(100, 126)],
	"pet_frog": [preload("res://assets/fx/pet_frog.png"), 78, 30, 112, 88, 8, Vector2(56, 80)],
	"exclaim": [preload("res://assets/fx/exclaim.png"), 43, 30, 84, 104, 8, Vector2(42, 92)],
	"fart_poof": [preload("res://assets/fx/fart_poof.png"), 49, 30, 112, 92, 7, Vector2(56, 80)],
}
var _clock := 0.0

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
	_clock += delta
	for e in _effects:
		e["age"] += delta
	_effects = _effects.filter(func(e: Dictionary) -> bool: return e["age"] < e["life"])
	queue_redraw()


func add_effect(e: Dictionary) -> void:
	e["age"] = 0.0
	_effects.append(e)


## 스프라이트 시트 한 번 재생 (pos = 시뮬 좌표, height = m)
func add_sheet(sheet: String, pos: Vector2, height: float = 0.0, tint: Color = Color.WHITE) -> void:
	var meta: Array = SHEETS[sheet]
	add_effect({"kind": "sheet", "sheet": sheet, "pos": pos, "h": height, "color": tint, "life": float(meta[1]) / float(meta[2])})


func _draw_sheet_frame(sheet: String, frame_i: int, screen_pos: Vector2, tint: Color) -> void:
	var meta: Array = SHEETS[sheet]
	var cols: int = meta[5]
	var w: int = meta[3]
	var h: int = meta[4]
	var src := Rect2((frame_i % cols) * w, (frame_i / cols) * h, w, h)
	draw_texture_rect_region(meta[0], Rect2((screen_pos - (meta[6] as Vector2)).round(), Vector2(w, h)), src, tint)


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
	_draw_hazards()
	for id: int in players:
		var p: Dictionary = players[id]
		if (int(p["fl"]) & PlayerState.FLAG_ALIVE) != 0:
			var tm := int(_roster.get(id, {}).get("tm", -1))
			if tm >= 0 and bool(_frame.get("tmode", false)):   # 팀전: 발밑에 팀 색 고리
				_ground_ring(p["pos"], 9.0, Color(Look.TEAM_COLORS[tm], 0.85), 2.0)
			if id == _me:
				_draw_me_marker(p)
			_draw_status(id, p)
			_draw_tag(id, p)
	# 분신도 주인과 똑같은 이름표 (누가 진짜인지 헷갈리게)
	for c: Dictionary in _frame.get("cl", {}).values():
		var owner: Dictionary = players.get(int(c["o"]), {})
		if not owner.is_empty():
			var fake := owner.duplicate()
			fake["pos"] = c["pos"]
			_draw_tag(int(c["o"]), fake)
	_draw_warnings()
	_draw_crate_marks()


## 내 캐릭터 표시: 발밑에서 퍼지는 노란 고리 + 머리 위에서 통통 튀는 노란 화살표 ("여기가 나")
func _draw_me_marker(p: Dictionary) -> void:
	var ph := fmod(_clock * 1.2, 1.0)
	_ground_ring(p["pos"], 11.0, Color(1.0, 0.88, 0.3, 0.9), 2.0)
	_ground_ring(p["pos"], lerpf(11.0, 22.0, ph), Color(1.0, 0.88, 0.3, 0.7 * (1.0 - ph)), 1.0)
	var body: Array = Tuning.BUFF_BODY.get(int(p.get("bf", 0)), [1.0])
	var top := view.project_on_grid(p["pos"], 2.0 * float(body[0])) + Vector2(0, -18 - absf(sin(_clock * 5.0)) * 4.0).round()
	var tri := PackedVector2Array([top + Vector2(-7, -8), top + Vector2(7, -8), top + Vector2(0, 0)])
	draw_colored_polygon(tri, Color(0, 0, 0, 0.85))
	draw_colored_polygon(PackedVector2Array([top + Vector2(-5, -7), top + Vector2(5, -7), top + Vector2(0, -2)]), Look.ACCENT)


## 머리 위: [아이콘] 이름 + 체력바
func _draw_tag(id: int, p: Dictionary) -> void:
	var body: Array = Tuning.BUFF_BODY.get(int(p.get("bf", 0)), [1.0])
	var head := view.project_on_grid(p["pos"], 2.0 * float(body[0]))
	var info: Dictionary = _roster.get(id, {})
	var font := Look.FONT_SMALL
	var label: String = info.get("name", "?")
	var width := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 9).x
	var name_pos := head + Vector2(-width / 2.0 + 5.0, -6.0)
	var text_color := Color(1, 1, 0.75) if id == _me else Color(1, 1, 1, 0.9)
	var tm := int(info.get("tm", -1))
	if tm >= 0 and bool(_frame.get("tmode", false)) and id != _me:   # 팀전: 이름도 팀 색
		text_color = Look.TEAM_COLORS[tm].lightened(0.25)
	draw_string_outline(font, name_pos, label, HORIZONTAL_ALIGNMENT_LEFT, -1, 9, 3, Color(0, 0, 0, 0.9))
	draw_string(font, name_pos, label, HORIZONTAL_ALIGNMENT_LEFT, -1, 9, text_color)
	Look.draw_platform_icon(self, info.get("pf", Tuning.Platform.PC), name_pos + Vector2(-7, -4), text_color)
	var ratio := clampf(float(p.get("hp", Tuning.PLAYER_MAX_HP)) / float(p.get("mh", Tuning.PLAYER_MAX_HP)), 0.0, 1.0)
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


## 머리 위 상태: 거꾸로(물음표 빙글), 비대 저주(보라 해골 기운), 폭탄 남은 초
func _draw_status(id: int, p: Dictionary) -> void:
	var buff := int(p.get("bf", 0))
	var body: Array = Tuning.BUFF_BODY.get(buff, [1.0])
	var head := view.project_on_grid(p["pos"], 2.0 * float(body[0]) + 0.5)
	match buff:
		Tuning.Buff.REVERSE:
			_draw_sheet_frame("confused", int(_clock * 30.0) % 72, head + Vector2(0, -4), Color.WHITE)
		Tuning.Buff.BLOAT:
			_draw_sheet_frame("cursed", int(_clock * 30.0) % 72, head + Vector2(0, -2), Color.WHITE)
		Tuning.Buff.SLEEP:
			_draw_sheet_frame("sleep", int(_clock * 30.0) % 72, head + Vector2(4, 2), Color.WHITE)
		Tuning.Buff.CHARM:
			_draw_sheet_frame("charmed", int(_clock * 30.0) % 72, head + Vector2(0, 2), Color.WHITE)
		Tuning.Buff.SNEEZE:   # 에… 에… (머리 위 느낌표가 들썩)
			_draw_sheet_frame("exclaim", mini(int(_clock * 30.0) % 60, 42), head + Vector2(0, 4), Color(1, 1, 0.6))
		Tuning.Buff.GHOST:   # 유령이 됐다 (3D 몸은 숨기고 유령 그림)
			_draw_sheet_frame("ghost", int(_clock * 30.0) % 72, view.project_on_grid(p["pos"], 0.0) + Vector2(0, 2), Color(1, 1, 1, 0.85))
		Tuning.Buff.MAGNET:   # 자석: 끌어당기는 고리가 안쪽으로 줄어든다
			for k in 3:
				var ph := fmod(_clock * 1.5 + k / 3.0, 1.0)
				_ground_ring(p["pos"], lerpf(60.0, 10.0, ph), Color(1, 0.3, 0.3, 0.6 * ph), 1.0)
		Tuning.Buff.JELLY:
			_ground_ring(p["pos"], 12.0 + sin(_clock * 12.0) * 2.0, Color(0.6, 1, 0.4, 0.8), 2.0)
		Tuning.Buff.BOMB:
			var left := float(p.get("bt", 0.0))
			var n := ceili(left)
			var pulse := 1.0 + 0.35 * maxf(0.0, 1.0 - fmod(left, 1.0) * 4.0)   # 초가 바뀔 때마다 쿵
			var col := Color("#ff4d4d") if fmod(_clock, 0.25) < 0.125 or left > 2.0 else Color.WHITE
			draw_set_transform(head + Vector2(0, -40), 0.0, Vector2.ONE * pulse)
			_centered_text(Look.FONT_BOLD, 22, str(n), Vector2.ZERO, col, 1.0)
			draw_set_transform(Vector2.ZERO)
	if float(p.get("fz", 0.0)) > 0.0:   # 얼음땡: 몸이 얼어붙음
		_draw_sheet_frame("frozen", int(_clock * 30.0) % 60, view.project_on_grid(p["pos"], 0.0) + Vector2(0, 2), Color.WHITE)


## 떨어진 신비 상자 위에 무지개 "?" (뭐가 들었는지 모른다)
func _draw_crate_marks() -> void:
	for id: int in _frame.get("pk", {}):
		var pk: Dictionary = _frame["pk"][id]
		if float(pk.get("f", 0.0)) > 0.0:
			continue
		var bob := sin(_clock * 4.0 + id) * 2.0
		var at := view.project_on_grid(pk["pos"], 1.15) + Vector2(0, bob).round()
		var col := Color.from_hsv(fmod(_clock * 0.6 + id * 0.17, 1.0), 0.55, 1.0)
		_centered_text(Look.FONT_BOLD, 22, "?", at, col, 1.0)


## 맵 기믹 예고: 독개구리 조준선, 빙판 바람 줄기, 술래 시선 (+ 회오리·바나나 껍질·개구리 친구)
func _draw_hazards() -> void:
	for b: Dictionary in _frame.get("bn", {}).values():   # 바나나 껍질 (노란 초승달 + 갈색 꼭지)
		var c := view.project_on_grid(b["pos"], 0.05)
		draw_arc(c + Vector2(0, -2), 5.0, 0.3, PI - 0.3, 8, Color("#ffe066"), 2.0)
		draw_rect(Rect2(c + Vector2(-1, -4), Vector2(2, 2)), Color("#8a5a33"))
	for t: Dictionary in _frame.get("tn", {}).values():
		_ground_ring(t["pos"], Tuning.TORNADO_PULL_RANGE, Color(0.85, 0.85, 1.0, 0.25 + 0.1 * sin(_clock * 8.0)), 1.0)
		_draw_sheet_frame("tornado", int(_clock * 30.0) % 60, view.project_on_grid(t["pos"], 0.0) + Vector2(0, 4), Color(1, 1, 1, 0.95))
	for v: Dictionary in _frame.get("vx", {}).values():   # 블랙홀: 보라 소용돌이 고리가 안쪽으로
		for k2 in 4:
			var ph := fmod(_clock * 2.0 + k2 / 4.0, 1.0)
			_ground_ring(v["pos"], lerpf(float(v.get("r", Tuning.BLACKHOLE_RANGE)), 3.0, ph), Color(0.55, 0.25, 1.0, 0.8 * ph), 2.0)
		var vc := view.project_on_grid(v["pos"], 0.3)
		draw_circle(vc, 4.0, Color(0.05, 0.0, 0.1))
		draw_arc(vc, 5.0, 0, TAU, 12, Color(0.7, 0.4, 1.0), 1.0)
	for mn: Dictionary in _frame.get("mn", {}).values():   # 지뢰: 켜지면 빨갛게 깜빡
		var mc := view.project_on_grid(mn["pos"], 0.05)
		var lit: bool = mn.get("a", false) and fmod(_clock, 0.5) < 0.25
		draw_rect(Rect2(mc + Vector2(-3, -2), Vector2(6, 3)), Color("#3a3446"))
		draw_rect(Rect2(mc + Vector2(-1, -3), Vector2(2, 1)), Color("#ff3a2a") if lit else Color("#6a5a5a"))
	if int(_frame.get("ak", 0)) == Tuning.Arena.CAROUSEL and int(_frame.get("ph", 0)) == Tuning.Phase.FIGHT:   # 회전목마: 도는 방향 화살표
		var rr := float(_frame.get("ar", Tuning.ARENA_RADIUS)) * 0.82
		for k3 in 6:
			var a0 := TAU * k3 / 6.0 + _clock * 0.28
			var p0 := Tuning.ARENA_CENTER + Vector2.from_angle(a0) * rr
			var p1 := Tuning.ARENA_CENTER + Vector2.from_angle(a0 + 0.18) * rr
			var s0 := view.project(p0, 0.03)
			var s1 := view.project(p1, 0.03)
			draw_line(s0, s1, Color(1, 1, 1, 0.5), 2.0)
			var dir := (s1 - s0).normalized()
			draw_polyline(PackedVector2Array([s1 - dir * 5 + dir.orthogonal() * 4, s1, s1 - dir * 5 - dir.orthogonal() * 4]), Color(1, 1, 1, 0.5), 2.0)
	for pe: Dictionary in _frame.get("pe", {}).values():
		_draw_sheet_frame("pet_frog", int(_clock * 30.0) % 78, view.project_on_grid(pe["pos"], 0.0) + Vector2(0, 6), Color.WHITE)
	# 독개구리: 볼이 부푸는 동안 노리는 곳까지 초록 점선 + 과녁
	for f: Array in _frame.get("fg", []):
		var charge := float(f[1])
		if charge < 0.0:
			continue
		var from: Vector2 = f[0]
		var to: Vector2 = f[2]
		var dir := (to - from).normalized()
		var length := minf(from.distance_to(to) + 30.0, Tuning.FROG_SPIT_RANGE)
		var locked := charge <= 0.2
		var col := Color(0.6, 1.0, 0.25, 0.9 if locked or fmod(_clock, 0.2) < 0.1 else 0.45)
		var d := 10.0
		while d < length:
			draw_line(view.project(from + dir * d, 0.05), view.project(from + dir * minf(d + 5.0, length), 0.05), col, 1.0)
			d += 9.0
		_ground_ring(to, 10.0, col, 1.0)
	# 빙판 바람: 예고 중엔 옅은, 부는 중엔 진한 하얀 줄기가 바람 방향으로 흐른다 + 화면 가장자리 화살표
	var wn: Array = _frame.get("wn", [])
	if wn.size() >= 3 and int(_frame.get("ak", 0)) == Tuning.Arena.ICE and int(_frame.get("ph", 0)) == Tuning.Phase.FIGHT and int(wn[0]) > 0:
		var wdir: Vector2 = wn[1]
		var strong := int(wn[0]) == 2
		var rng := RandomNumberGenerator.new()
		rng.seed = 77
		for i in 26 if strong else 10:
			var base := Tuning.ARENA_CENTER + Vector2(rng.randf_range(-260, 260), rng.randf_range(-200, 200))
			var travel := fmod(_clock * (240.0 if strong else 90.0) + rng.randf() * 500.0, 500.0) - 250.0
			var p0 := base + wdir * travel
			var len_px := rng.randf_range(14.0, 30.0) * (1.0 if strong else 0.5)
			draw_line(view.project(p0, 0.6 + rng.randf() * 1.2), view.project(p0 + wdir * len_px, 0.6 + rng.randf() * 1.2), Color(1, 1, 1, 0.55 if strong else 0.25), 1.0)
		# 화살표 (화면 가운데에서 바람 방향으로)
		var c := view.project(Tuning.ARENA_CENTER, 0.0)
		var sd := Vector2(wdir.x, wdir.y * view.ground_squash()).normalized()
		var tip := c + sd * 150.0
		var alpha := 0.9 if strong or fmod(_clock, 0.3) < 0.15 else 0.4
		for k2 in 3:
			var at := tip - sd * k2 * 9.0
			draw_polyline(PackedVector2Array([at - sd * 7.0 + sd.orthogonal() * 6.0, at, at - sd * 7.0 - sd.orthogonal() * 6.0]), Color(0.8, 0.95, 1.0, alpha), 2.0)


func _draw_effect(e: Dictionary) -> void:
	var k: float = e["age"] / e["life"]
	var c: Color = e["color"]
	match e["kind"]:
		"sheet":
			var meta: Array = SHEETS[e["sheet"]]
			var fi := mini(int(e["age"] * float(meta[2])), int(meta[1]) - 1)
			_draw_sheet_frame(e["sheet"], fi, view.project_on_grid(e["pos"], e.get("h", 0.0)), c)
		"cone":   # 부채꼴 폭발 (극한의 공격)
			var d0: Vector2 = e["dir"]
			var pts := PackedVector2Array([view.project(e["pos"], 0.1)])
			var reach: float = e["size"] * lerpf(0.4, 1.0, minf(k * 3.0, 1.0))
			for i in 9:
				pts.append(view.project((e["pos"] as Vector2) + d0.rotated(lerpf(-Tuning.ULT_ANGLE, Tuning.ULT_ANGLE, i / 8.0)) * reach, 0.1))
			draw_colored_polygon(pts, Color(c, 0.45 * (1.0 - k)))
			draw_polyline(pts + PackedVector2Array([pts[0]]), Color(1, 0.9, 0.6, 1.0 - k), 2.0)
		"tracer":
			# 술래의 총알: 굵은 빨간 선이 번쩍 → 가늘어지며 사라짐
			var a := view.project(e["from"], 3.2)
			var b := view.project(e["to"], 0.8)
			draw_line(a, b, Color(1, 0.3, 0.2, (1.0 - k) * 0.5), lerpf(6.0, 1.0, k))
			draw_line(a, b, Color(1, 0.95, 0.8, 1.0 - k), lerpf(2.0, 1.0, k))
		"text":
			var tp := view.project(e["pos"], 2.4 + k * 1.0).round()
			_centered_text(Look.FONT_BOLD, 11, e["text"], tp, Color(c, clampf(2.0 - k * 2.0, 0.0, 1.0)), clampf(2.0 - k * 2.0, 0.0, 1.0))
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
		var c := Look.NEUTRAL_CRATE
		if f > 0.0:
			var k := f / Tuning.SUPPLY_FALL
			_ground_ring(pk["pos"], lerpf(6.0, 18.0, k), Color(c, 0.9), 1.0)
			_ground_ring(pk["pos"], 6.0, Color(0, 0, 0, 0.5), 2.0)
	for m: Dictionary in _frame.get("mt", {}).values():
		if m.get("b", false):   # 뇌우 번개 예고: 노란 원
			var kb := 1.0 - clampf(float(m["t"]) / Tuning.STORM_WARN, 0.0, 1.0)
			_ground_ring(m["pos"], Tuning.STORM_BOLT_RADIUS, Color(1.0, 0.95, 0.3, 0.9), 2.0)
			_ground_ring(m["pos"], Tuning.STORM_BOLT_RADIUS * kb, Color(1.0, 1.0, 0.6, 0.6), 1.0)
			continue
		var k := 1.0 - clampf(float(m["t"]) / Tuning.METEOR_WARN, 0.0, 1.0)   # 0 → 1 (떨어지기 직전)
		var blink := 1.0 if fmod(Time.get_ticks_msec() / 1000.0, 0.16) < 0.08 or k < 0.6 else 0.5
		_ground_ring(m["pos"], Tuning.METEOR_RADIUS, Color(1.0, 0.25, 0.15, 0.9 * blink), 2.0)
		_ground_ring(m["pos"], Tuning.METEOR_RADIUS * k, Color(1.0, 0.45, 0.2, 0.6), 1.0)
