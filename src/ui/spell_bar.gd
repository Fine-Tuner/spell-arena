class_name SpellBar
extends Control
## 화면 아래 가운데: 내 체력바 + 스킬 칸 5개 (아이콘, 쿨다운, 키, 레벨)

const SLOT := 22.0
const GAP := 3.0
const HP_HEIGHT := 5.0

var show_slots := true   ## 모바일에서는 스킬 칸 대신 터치 버튼을 쓰므로 체력바만
var _entry := {}      ## 내 플레이어의 스냅샷 항목
var _owned := {}      ## {Spell: 레벨}
var _branches := {}   ## {Spell: 강화 갈래}


static func bar_width() -> float:
	return Look.SPELL_ORDER.size() * SLOT + (Look.SPELL_ORDER.size() - 1) * GAP


func set_state(entry: Dictionary, owned: Dictionary, branches: Dictionary = {}) -> void:
	_branches = branches
	_entry = entry
	_owned = owned
	queue_redraw()


func _draw() -> void:
	if _entry.is_empty():
		return
	var width := bar_width()

	# 체력바
	var hp: float = _entry.get("hp", Tuning.PLAYER_MAX_HP)
	var ratio := clampf(hp / float(_entry.get("mh", Tuning.PLAYER_MAX_HP)), 0.0, 1.0)
	var hp_rect := Rect2(0, 0, width, HP_HEIGHT)
	draw_rect(hp_rect.grow(1.0), Color(0, 0, 0, 0.7))
	draw_rect(Rect2(hp_rect.position, Vector2(width * ratio, HP_HEIGHT)), Look.hp_color(ratio))

	if not show_slots:
		return
	# 스킬 칸
	var cds: Array = _entry.get("cd", [])
	for i in Look.SPELL_ORDER.size():
		var spell := Look.SPELL_ORDER[i]
		var rect := Rect2(i * (SLOT + GAP), HP_HEIGHT + 4.0, SLOT, SLOT)
		draw_rect(rect, Color(0.08, 0.07, 0.1, 0.85))
		var owned := _owned.has(spell)
		if owned:
			Look.draw_spell_icon(self, spell, rect.get_center(), SLOT)
			var cd: float = cds[spell] if cds.size() > spell else 0.0
			if cd > 0.0:
				var full := Tuning.spell_cooldown(spell, int(_owned[spell]), int(_branches.get(spell, 0)))
				var k := clampf(cd / full, 0.0, 1.0)
				draw_rect(Rect2(rect.position, Vector2(SLOT, SLOT * k)), Color(0, 0, 0, 0.65))
				_text(str(ceili(cd)), rect.get_center() + Vector2(0, 4), 11, Color.WHITE)
			# 레벨 점
			for lv in int(_owned[spell]):
				draw_rect(Rect2(rect.position + Vector2(2 + lv * 3, 2), Vector2(2, 2)), Color("#ffd84d"))
		else:
			draw_rect(rect, Color(0, 0, 0, 0.5))
		draw_rect(rect, Color(1, 1, 1, 0.25 if owned else 0.1), false, 1.0)
		_text(Controls.SPELL_KEY_LABELS.get(spell, ""), rect.position + Vector2(SLOT / 2.0, SLOT + 9.0), 9, Color(1, 1, 1, 0.7 if owned else 0.3))


func _text(text: String, center: Vector2, size: int, color: Color) -> void:
	var font := Look.font_for(size)
	var w := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	draw_string_outline(font, center - Vector2(w / 2.0, 0), text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, 2, Color(0, 0, 0, 0.8))
	draw_string(font, center - Vector2(w / 2.0, 0), text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, color)
