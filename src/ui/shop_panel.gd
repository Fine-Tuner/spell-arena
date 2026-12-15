class_name ShopPanel
extends PanelContainer
## 라운드 사이 상점: 스킬 구매/강화. 상태(보유 스킬, 골드)를 받아 보여주고, 버튼을 누르면 신호만 보낸다.
## 실제 구매 판정은 호스트의 Sim.buy()가 한다.

signal buy_requested(spell: int, branch: int)   ## branch: 1→2레벨 강화 때 고른 갈래(1·2), 그 외 0


## 스킬 아이콘 하나를 그리는 작은 칸
class SpellIcon extends Control:
	var spell := 0

	func _init(p_spell: int) -> void:
		spell = p_spell
		custom_minimum_size = Vector2(18, 18)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		draw_rect(Rect2(Vector2.ZERO, size), Color(0, 0, 0, 0.4))
		Look.draw_spell_icon(self, spell, size / 2.0, size.x)


var _gold: Label
var _slots: Label
var _rows := {}   ## {spell: {"level": Label, "button": Button, "desc": Label, "branches": HBoxContainer}}


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.07, 0.06, 0.09, 0.94)
	style.border_color = Color(1, 1, 1, 0.18)
	style.set_border_width_all(1)
	style.set_content_margin_all(6)
	add_theme_stylebox_override("panel", style)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 3)
	add_child(box)

	var header := HBoxContainer.new()
	box.add_child(header)
	var title := _make_label("상점", 11)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)
	_slots = _make_label("", 9)
	_slots.modulate = Color(1, 1, 1, 0.75)
	header.add_child(_slots)
	_gold = _make_label("", 11)
	_gold.add_theme_color_override("font_color", Color("#ffd84d"))
	header.add_child(_gold)

	for spell in Look.SPELL_ORDER:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 5)
		box.add_child(row)
		row.add_child(SpellIcon.new(spell))

		var text := VBoxContainer.new()
		text.add_theme_constant_override("separation", 0)
		text.custom_minimum_size.x = 170
		text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(text)
		var key: String = Controls.SPELL_KEY_LABELS.get(spell, "")
		text.add_child(_make_label("%s  [%s]" % [Tuning.SPELLS[spell]["name"], key], 11))
		var desc := _make_label(Look.SPELL_DESCRIPTIONS.get(spell, ""), 9)
		desc.modulate = Color(1, 1, 1, 0.6)
		text.add_child(desc)
		# 1→2레벨 강화: 두 갈래 중 하나를 고르는 버튼 (그때만 보인다)
		var branch_row := HBoxContainer.new()
		branch_row.add_theme_constant_override("separation", 3)
		branch_row.visible = false
		text.add_child(branch_row)
		for b in 2:
			var bb := Button.new()
			bb.focus_mode = Control.FOCUS_NONE
			bb.add_theme_font_override("font", Look.FONT_SMALL)
			bb.add_theme_font_size_override("font_size", 9)
			bb.add_theme_color_override("font_color", Color("#ffd84d"))
			bb.tooltip_text = Tuning.BRANCHES[spell][b]["desc"]
			var branch := b + 1
			bb.pressed.connect(func() -> void: buy_requested.emit(spell, branch))
			branch_row.add_child(bb)

		var level := _make_label("", 9)
		level.custom_minimum_size.x = 34
		level.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		row.add_child(level)

		var button := Button.new()
		button.focus_mode = Control.FOCUS_NONE
		button.custom_minimum_size = Vector2(54, 0)
		button.add_theme_font_override("font", Look.FONT_SMALL)
		button.add_theme_font_size_override("font_size", 9)
		button.pressed.connect(func() -> void: buy_requested.emit(spell, 0))
		row.add_child(button)
		_rows[spell] = {"level": level, "button": button, "desc": desc, "branches": branch_row}


func refresh(owned: Dictionary, gold: int, branches: Dictionary = {}) -> void:
	_gold.text = "%dG" % gold
	_slots.text = "슬롯 %d/%d  " % [owned.size(), Tuning.MAX_SPELL_SLOTS]
	var full := owned.size() >= Tuning.MAX_SPELL_SLOTS
	for spell: int in _rows:
		var level: int = owned.get(spell, 0)
		var price := Tuning.spell_price(spell, level)
		var row: Dictionary = _rows[spell]
		var branch: int = branches.get(spell, 0)
		(row["level"] as Label).text = "Lv %d/%d" % [level, Tuning.MAX_SPELL_LEVEL] if level > 0 else "미보유"
		# 갈래를 골랐으면 설명 대신 갈래 이름·효과
		(row["desc"] as Label).text = ("%s · %s" % [Tuning.branch_name(spell, branch), Tuning.BRANCHES[spell][branch - 1]["desc"]]) if branch > 0 \
			else Look.SPELL_DESCRIPTIONS.get(spell, "")
		var button: Button = row["button"]
		var branch_row: HBoxContainer = row["branches"]
		var choose := level == 1 and price >= 0   # 1→2레벨: 갈래 고르기
		branch_row.visible = choose
		button.visible = not choose
		if choose:
			for b in 2:
				var bb: Button = branch_row.get_child(b)
				bb.text = "%s %dG" % [Tuning.BRANCHES[spell][b]["name"], price]
				bb.disabled = price > gold
		if price < 0:
			button.text = "최대"
		elif level == 0 and full:
			button.text = "슬롯 가득"
		elif level == 0:
			button.text = "구매 %dG" % price
		else:
			button.text = "강화 %dG" % price
		button.disabled = price < 0 or price > gold or (level == 0 and full)


func _make_label(text: String, font_size: int) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_override("font", Look.font_for(font_size))
	l.add_theme_font_size_override("font_size", font_size)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l
