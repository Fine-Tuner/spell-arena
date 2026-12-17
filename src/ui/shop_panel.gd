class_name ShopPanel
extends Control
## 라운드 사이 상점: 카드 3장이 가로로 나온다 (롤 증강처럼).
## 카드 = 새 스킬 / 스킬 강화 / 증강. 등급(실버·골드·프리즘)마다 테두리가 다르고, 프리즘은 무지개로 빛난다.
## 실제 구매 판정은 호스트의 Sim.buy_card()가 한다. 여기서는 보여주고 신호만 보낸다.

signal card_requested(index: int)
signal reroll_requested

const CARD_SIZE := Vector2(128, 166)       ## 가로 화면: 세로로 긴 카드 3장이 나란히
const CARD_WIDE := Vector2(264, 78)        ## 세로 화면: 가로로 긴 카드 3장이 위아래로
const GAP := 10.0
const FLIP_TIME := 0.22


## 카드 한 장 (누르면 산다). 전부 _draw로 그린다
class Card extends Button:
	var card := {}
	var gold := 0
	var flip := 1.0          ## 0 → 1 뒤집혀 나오는 중 (가로 크기)
	var bought_flash := 0.0
	var dims := CARD_SIZE
	var _t := 0.0

	func _init() -> void:
		flat = true
		focus_mode = Control.FOCUS_NONE
		set_dims(CARD_SIZE)

	func set_dims(v: Vector2) -> void:
		dims = v
		custom_minimum_size = v
		size = v
		pivot_offset = v / 2.0
		queue_redraw()

	func _process(delta: float) -> void:
		_t += delta
		flip = minf(1.0, flip + delta / FLIP_TIME)
		bought_flash = maxf(0.0, bought_flash - delta * 3.0)
		var f := clampf(flip, 0.0, 1.0)
		scale = Vector2(maxf(ease(f, 0.4), 0.01), 1.0 + (1.0 - f) * 0.08)
		if is_hovered() and not disabled:
			scale *= 1.04
		queue_redraw()

	func affordable() -> bool:
		return not card.is_empty() and int(card["price"]) <= gold

	func _draw() -> void:
		var r := Rect2(Vector2.ZERO, dims)
		if card.is_empty():
			draw_rect(r, Color(0, 0, 0, 0.35))
			draw_rect(r, Color(1, 1, 1, 0.12), false, 1.0)
			_text("품절", r.get_center() + Vector2(0, 4), 11, Color(1, 1, 1, 0.4))
			return
		var tier := int(card["tier"])
		var kind := str(card["k"])
		var edge := Look.card_color(card, _t)
		var dim := 1.0 if affordable() else 0.5
		# 바탕: 등급 색이 살짝 섞인 어두운 판 + 위쪽 빛
		draw_rect(r, Color(0.06, 0.05, 0.09, 0.97))
		# 위쪽 등급 빛 (세로 화면의 가로 카드는 카드 전체를 옅게 → 아래가 빈 띠처럼 보이지 않게)
		var glow_h := r.size.y if dims.x > dims.y else 58.0
		draw_rect(Rect2(0, 0, r.size.x, glow_h), Color(edge, (0.1 if dims.x > dims.y else 0.16) * dim))
		# 프리즘: 무지개 빛줄기가 대각선으로 훑고 지나간다
		if kind == "au" and tier == 2:
			var sweep := fmod(_t * 0.7, 1.6) - 0.3
			for i in 6:
				var x := (sweep * r.size.x) + i * 3.0
				draw_line(Vector2(x, 0), Vector2(x - 40, r.size.y), Color(Color.from_hsv(fmod(_t * 0.5 + i * 0.08, 1.0), 0.6, 1.0), 0.10), 2.0)
		# 테두리 (2픽셀, 골드·프리즘은 바깥에 빛 1픽셀 더)
		draw_rect(r.grow(-1), Color(edge, dim), false, 2.0)
		if tier >= 1 or kind == "sp":
			var pulse := 0.25 + 0.2 * sin(_t * 5.0)
			draw_rect(r.grow(1), Color(edge, pulse * dim), false, 1.0)
		if dims.x > dims.y:
			_draw_wide(r, edge, dim, kind)
			return
		# 윗줄: 종류 · 등급
		_text(Look.card_label(card), Vector2(r.size.x / 2.0, 12), 9, Color(edge.lightened(0.3), dim))
		# 아이콘
		var icon_c := Vector2(r.size.x / 2.0, 38)
		draw_circle(icon_c, 17, Color(0, 0, 0, 0.45))
		draw_arc(icon_c, 17, 0, TAU, 24, Color(edge, 0.8 * dim), 1.0)
		if kind == "au":
			Look.draw_aug_icon(self, int(card["a"]), icon_c, 26.0)
		else:
			Look.draw_spell_icon(self, int(card["s"]), icon_c, 26.0)
		# 이름 + 설명
		_text(Look.card_title(card), Vector2(r.size.x / 2.0, 72), 11, Color(1, 1, 1, dim))
		var lines := Look.wrap_text(Look.card_desc(card), Look.FONT_SMALL, 9, r.size.x - 10)
		for i in mini(lines.size(), 4):
			_text(lines[i], Vector2(r.size.x / 2.0, 90 + i * 11), 9, Color(1, 1, 1, 0.8 * dim))
		# 가격 버튼
		var btn := Rect2(10, r.size.y - 26, r.size.x - 20, 18)
		var can := affordable()
		draw_rect(btn, Color("#ffd84d") if can else Color(0.25, 0.25, 0.3))
		if can and is_hovered():
			draw_rect(btn, Color(1, 1, 1, 0.25))
		_text(("%dG 구매" % int(card["price"])) if can else ("%dG · 골드 부족" % int(card["price"])), btn.get_center() + Vector2(0, 4), 9,
			Color(0.1, 0.07, 0.02) if can else Color(1, 1, 1, 0.5), false)
		if bought_flash > 0.0:
			draw_rect(r, Color(1, 1, 1, bought_flash * 0.6))

	## 세로 화면용 가로 카드: [아이콘] 종류·이름·설명 [가격]
	func _draw_wide(r: Rect2, edge: Color, dim: float, kind: String) -> void:
		var icon_c := Vector2(26, r.size.y / 2.0)
		draw_circle(icon_c, 18, Color(0, 0, 0, 0.45))
		draw_arc(icon_c, 18, 0, TAU, 24, Color(edge, 0.8 * dim), 1.0)
		if kind == "au":
			Look.draw_aug_icon(self, int(card["a"]), icon_c, 26.0)
		else:
			Look.draw_spell_icon(self, int(card["s"]), icon_c, 26.0)
		var x := 50.0
		_left(Look.card_label(card), Vector2(x, 12), 9, Color(edge.lightened(0.3), dim))
		_left(Look.card_title(card), Vector2(x, 26), 11, Color(1, 1, 1, dim))
		var lines := Look.wrap_text(Look.card_desc(card), Look.FONT_SMALL, 9, r.size.x - x - 66)
		for i in mini(lines.size(), 3):
			_left(lines[i], Vector2(x, 40 + i * 11), 9, Color(1, 1, 1, 0.8 * dim))
		var can := affordable()
		var btn := Rect2(r.size.x - 58, r.size.y / 2.0 - 11, 50, 22)
		draw_rect(btn, Color("#ffd84d") if can else Color(0.25, 0.25, 0.3))
		_text("%dG" % int(card["price"]), btn.get_center() + Vector2(0, 4), 11, Color(0.1, 0.07, 0.02) if can else Color(1, 1, 1, 0.5), false)
		if not can:
			_text("골드 부족", btn.get_center() + Vector2(0, 20), 9, Color(1, 1, 1, 0.5))
		if bought_flash > 0.0:
			draw_rect(r, Color(1, 1, 1, bought_flash * 0.6))

	func _left(text: String, at: Vector2, font_size: int, color: Color) -> void:
		var font := Look.font_for(font_size)
		draw_string_outline(font, at.round(), text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, 2, Color(0, 0, 0, 0.8 * color.a))
		draw_string(font, at.round(), text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, color)

	func _text(text: String, center: Vector2, font_size: int, color: Color, outline: bool = true) -> void:
		var font := Look.font_for(font_size)
		var w := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
		var at := (center - Vector2(w / 2.0, 0)).round()
		if outline:
			draw_string_outline(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, 2, Color(0, 0, 0, 0.8 * color.a))
		draw_string(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, color)


var _cards: Array[Card] = []
var _title: Label
var _gold: Label
var _reroll: Button
var _owned: Label
var _shown := []          ## 지금 보이는 카드 (바뀐 자리만 뒤집기 연출)
var _was_visible := false


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_title = _make_label("증강 카드 · 원하는 만큼 사세요", 11, Color.WHITE)
	_gold = _make_label("", 11, Color("#ffd84d"))
	_gold.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT

	for i in 3:
		var c := Card.new()
		var index := i
		c.pressed.connect(func() -> void:
			if c.affordable():
				c.bought_flash = 1.0
				card_requested.emit(index))
		add_child(c)
		_cards.append(c)

	_reroll = Button.new()
	_reroll.focus_mode = Control.FOCUS_NONE
	_reroll.add_theme_font_override("font", Look.FONT_SMALL)
	_reroll.add_theme_font_size_override("font_size", 9)
	_reroll.custom_minimum_size = Vector2(110, 20)
	_reroll.pressed.connect(func() -> void: reroll_requested.emit())
	add_child(_reroll)

	_owned = _make_label("", 9, Color(1, 1, 1, 0.75))
	_owned.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_owned.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	set_portrait(false)


## 가로 화면: 카드 3장 나란히 / 세로 화면: 위아래로 (폭이 좁아서)
func set_portrait(portrait: bool) -> void:
	if _cards.is_empty():
		return
	var card_size := CARD_WIDE if portrait else CARD_SIZE
	var width := card_size.x if portrait else card_size.x * 3 + GAP * 2
	var cards_h := card_size.y * 3 + 8 * 2 if portrait else card_size.y
	custom_minimum_size = Vector2(width, cards_h + 64)
	size = custom_minimum_size
	_title.text = "증강 카드" if portrait else "증강 카드 · 원하는 만큼 사세요"
	_title.position = Vector2(0, 0)
	_gold.position = Vector2(width - 120, 0)
	_gold.size.x = 120
	for i in _cards.size():
		_cards[i].set_dims(card_size)
		_cards[i].position = Vector2(0, 18 + i * (card_size.y + 8)) if portrait else Vector2(i * (card_size.x + GAP), 18)
	_reroll.position = Vector2(width / 2.0 - 55, 18 + cards_h + 6)
	_owned.position = Vector2(0, 18 + cards_h + 30)
	_owned.size.x = width


## 뒤 화면을 어둡게 해서 카드에 눈이 가게
func _draw() -> void:
	draw_rect(Rect2(-600, -400, size.x + 1200, size.y + 800), Color(0, 0, 0, 0.45))


func refresh(info: Dictionary) -> void:
	var offer: Array = info.get("of", [])
	var gold: int = info.get("g", 0)
	if not _was_visible:   # 상점이 열릴 때: 세 장이 차례로 뒤집혀 나온다
		_shown = []
		for i in _cards.size():
			_cards[i].flip = -0.35 * i
		Sfx.play("card", -4.0)
	_was_visible = true
	for i in _cards.size():
		var card: Dictionary = offer[i] if i < offer.size() else {}
		var old: Dictionary = _shown[i] if i < _shown.size() else {}
		if not _shown.is_empty() and str(card) != str(old):
			_cards[i].flip = 0.0   # 새 카드: 뒤집기
		_cards[i].card = card
		_cards[i].gold = gold
		_cards[i].disabled = card.is_empty()
		_cards[i].tooltip_text = ""
	_shown = offer.duplicate(true)
	_gold.text = "%dG" % gold
	var free: int = info.get("rr", 0)
	_reroll.text = "새로고침 (무료)" if free > 0 else "새로고침 %dG" % Tuning.REROLL_COST
	_reroll.disabled = free <= 0 and gold < Tuning.REROLL_COST
	var augs: Array = info.get("au", [])
	var names := PackedStringArray()
	for a: int in augs:
		names.append(Tuning.AUGMENTS[a]["name"])
	_owned.text = ("내 증강: " + " · ".join(names)) if not names.is_empty() else "스킬 슬롯 %d/%d · 증강은 슬롯을 안 써요" % [(info.get("sp", {}) as Dictionary).size(), Tuning.MAX_SPELL_SLOTS]


func closed() -> void:
	_was_visible = false


func _make_label(text: String, font_size: int, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_override("font", Look.font_for(font_size))
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	l.add_theme_constant_override("outline_size", 3)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(l)
	return l
