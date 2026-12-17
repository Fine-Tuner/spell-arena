class_name Look
## "보이는 것"의 상수 (색, 스킬 순서 등). 게임 규칙과 무관하다.
## 2D/3D 화면과 HUD가 같이 쓴다.

## 플레이어 색 (용암의 빨강/주황과 헷갈리지 않는 색들). slot 번호로 고른다
const PLAYER_COLORS: Array[Color] = [
	Color("#4da6ff"), Color("#6ee06a"), Color("#b37dff"),
	Color("#5ef0e4"), Color("#ff7ad9"), Color("#f2f2f2"),
]

const SPELL_COLORS := {
	Tuning.Spell.FIREBALL: Color("#ff7a1a"),
	Tuning.Spell.LIGHTNING: Color("#ffe14d"),
	Tuning.Spell.HOMING: Color("#c77dff"),
	Tuning.Spell.REFLECT: Color("#59c8ff"),
	Tuning.Spell.BLINK: Color("#7dffd8"),
	Tuning.FROG_KIND: Color("#9dff3a"),   # 독개구리 침
}

## 치명타(강타) 연출: 금색 별 + 큰 숫자. 번개(연노랑)와 헷갈리지 않게 더 진한 금색
const CRIT_COLOR := Color("#ffc21a")
const CRIT_SPARK := Color("#fff6c8")   ## 별 가운데 반짝임
const CRIT_TEXT := "치명타!"

const SPELL_DESCRIPTIONS := {
	Tuning.Spell.FIREBALL: "직선으로 날아가 맞으면 밀쳐낸다",
	Tuning.Spell.LIGHTNING: "짧은 사거리, 즉시 강하게 밀친다",
	Tuning.Spell.HOMING: "느리지만 가까운 적을 따라간다",
	Tuning.Spell.REFLECT: "잠깐 투사체를 튕겨내고 번개를 막는다",
	Tuning.Spell.BLINK: "조준한 곳으로 순간이동",
}

## HUD 스킬 칸 순서 (키 배치 Q E R F Space 순)
const SPELL_ORDER: Array[int] = [
	Tuning.Spell.FIREBALL, Tuning.Spell.LIGHTNING, Tuning.Spell.HOMING,
	Tuning.Spell.REFLECT, Tuning.Spell.BLINK,
]

## 픽셀 폰트 (갈무리, SIL OFL). 설계 크기(11, 9)나 그 정수배로 써야 또렷하다
const FONT := preload("res://assets/fonts/Galmuri11.ttf")
const FONT_SMALL := preload("res://assets/fonts/Galmuri9.ttf")
const FONT_BOLD := preload("res://assets/fonts/Galmuri11-Bold.ttf")

const HP_HIGH := Color("#5ddf6a")
const HP_MID := Color("#ffd84d")
const HP_LOW := Color("#ff4d4d")


## 글자 크기에 맞는 픽셀 폰트: 9 이하는 갈무리9, 22 이상은 굵게, 나머지는 갈무리11
static func font_for(size: int) -> Font:
	if size <= 9:
		return FONT_SMALL
	return FONT_BOLD if size >= 22 else FONT


## 보급 강화 색 (빛·알림, Tuning.Buff 순서): 초인 빨강, 신속 초록, 보호막 파랑, 분신 보라, 비대 독보라,
## 꼬마 분홍, 거꾸로 노랑, 바나나 노랑, 폭탄 주황, 꽝 회색
const BUFF_COLORS := [Color.WHITE, Color("#ff5a5a"), Color("#59ffb0"), Color("#59c8ff"), Color("#9b6bff"),
	Color("#b04dff"), Color("#ff9ad5"), Color("#ffe14d"), Color("#ffe066"), Color("#ff8a2a"), Color("#9a96a8"),
	# 2탄: 수면 연보라, 묘약 분홍, 자석 빨강, 로켓 주황, 자리 바꾸기 하늘, 유령 흰빛, 젤리 연두, 회오리 회색, 얼음 하늘, 폭죽 분홍, 황금 금색, 재채기 노랑
	Color("#a8a0ff"), Color("#ff6ab0"), Color("#ff4d4d"), Color("#ff9a3c"), Color("#7dd8ff"), Color("#e8f0ff"),
	Color("#9dff6a"), Color("#c9c4d6"), Color("#9fe6ff"), Color("#ff7ad9"), Color("#ffcf3d"), Color("#fff07a")]
## 팀전 (M18): 레드 · 블루
const TEAM_COLORS := [Color("#ff5a5a"), Color("#4da6ff")]
const TEAM_NAMES := ["레드 팀", "블루 팀"]


## 상자를 먹은 사람에게 보여 줄 한 줄 설명
const BUFF_ANNOUNCE := ["", "크게, 세게!", "빠르게!", "3초 반사막!", "분신술! 같이 쏴요", "앗, 몸이 커졌다...",
	"작아졌다! 잘 날아가요", "조작이 거꾸로!", "미끌미끌~", "폭탄! 다른 사람에게 닿아서 넘기세요", "꽝! 아무것도 없다",
	"졸려... 쿨쿨 (맞으면 깸)", "어머, 저 사람에게 끌려가요~", "다 끌어당긴다!", "엉덩이에 불이! 슝슝!", "누군가와 자리가 바뀌었다!",
	"유령이 됐다! 공격이 통과해요", "말랑말랑, 닿으면 띠용!", "회오리야 가라!", "다들 얼음!", "빵빠레! 다 날아가라~", "부자 됐다!", "에... 에... 에...!"]
const NEUTRAL_CRATE := Color("#ffd84d")   ## 신비 상자는 열기 전엔 다 같은 색

## 카드 등급 색: 실버·골드·프리즘(무지개). 스킬 카드는 하늘색
const TIER_COLORS := [Color("#c9d3e0"), Color("#ffcf3d"), Color("#e07dff")]
const SPELL_CARD_COLOR := Color("#7dd8ff")


static func card_color(card: Dictionary, t: float) -> Color:
	if str(card.get("k", "")) != "au":
		return SPELL_CARD_COLOR if card.get("k") == "sp" else TIER_COLORS[0].lerp(SPELL_CARD_COLOR, 0.4)
	var tier := int(card.get("tier", 0))
	if tier == 2:
		return Color.from_hsv(fmod(t * 0.35, 1.0), 0.55, 1.0)
	return TIER_COLORS[tier]


static func card_label(card: Dictionary) -> String:
	match str(card.get("k", "")):
		"sp":
			return "새 스킬"
		"up":
			return "스킬 강화"
	return "%s 증강" % Tuning.TIER_NAMES[int(card.get("tier", 0))]


static func card_title(card: Dictionary) -> String:
	var k := str(card.get("k", ""))
	if k == "au":
		return Tuning.AUGMENTS[int(card["a"])]["name"]
	var spell := int(card["s"])
	if k == "up" and int(card.get("b", 0)) > 0:
		return Tuning.branch_name(spell, int(card["b"]))
	return Tuning.SPELLS[spell]["name"]


static func card_desc(card: Dictionary) -> String:
	var k := str(card.get("k", ""))
	if k == "au":
		return Tuning.AUGMENTS[int(card["a"])]["desc"]
	var spell := int(card["s"])
	if k == "sp":
		if Settings.touch_ui:   # 폰에는 키보드가 없다
			return SPELL_DESCRIPTIONS.get(spell, "")
		return "%s\n[%s] 키" % [SPELL_DESCRIPTIONS.get(spell, ""), Controls.SPELL_KEY_LABELS.get(spell, "")]
	var b := int(card.get("b", 0))
	return "%s 레벨 업\n%s" % [Tuning.SPELLS[spell]["name"], Tuning.BRANCHES[spell][b - 1]["desc"] if b > 0 else "위력·쿨다운 강화"]


## 증강 아이콘 (도형으로). center 기준, size = 칸 크기
static func draw_aug_icon(ci: CanvasItem, aug: int, center: Vector2, size: float) -> void:
	var s := size * 0.5
	var c: Color = TIER_COLORS[int(Tuning.AUGMENTS[aug]["tier"])]
	match aug:
		Tuning.Aug.TRIPLE:
			for a in [-0.45, 0.0, 0.45]:
				ci.draw_circle(center + Vector2.from_angle(a - PI / 2) * s * 0.5, s * 0.22, SPELL_COLORS[Tuning.Spell.FIREBALL])
		Tuning.Aug.FIRE_BLAST:
			ci.draw_circle(center, s * 0.35, SPELL_COLORS[Tuning.Spell.FIREBALL])
			for i in 8:
				var d := Vector2.from_angle(TAU * i / 8.0)
				ci.draw_line(center + d * s * 0.5, center + d * s * 0.85, Color("#ffe14d"), 1.5)
		Tuning.Aug.PIERCE:
			ci.draw_line(center + Vector2(-s * 0.8, 0), center + Vector2(s * 0.8, 0), SPELL_COLORS[Tuning.Spell.FIREBALL], 2.0)
			ci.draw_circle(center + Vector2(s * 0.5, 0), s * 0.25, SPELL_COLORS[Tuning.Spell.FIREBALL])
			ci.draw_rect(Rect2(center + Vector2(-s * 0.15, -s * 0.5), Vector2(s * 0.2, s)), Color(1, 1, 1, 0.6), false, 1.0)
		Tuning.Aug.CHAIN:
			draw_spell_icon(ci, Tuning.Spell.LIGHTNING, center + Vector2(-s * 0.3, 0), size * 0.8)
			draw_spell_icon(ci, Tuning.Spell.LIGHTNING, center + Vector2(s * 0.35, s * 0.1), size * 0.6)
		Tuning.Aug.TWIN_HOMING:
			draw_spell_icon(ci, Tuning.Spell.HOMING, center + Vector2(-s * 0.3, -s * 0.15), size * 0.6)
			draw_spell_icon(ci, Tuning.Spell.HOMING, center + Vector2(s * 0.3, s * 0.2), size * 0.6)
		Tuning.Aug.BLINK_NOVA:
			draw_spell_icon(ci, Tuning.Spell.BLINK, center, size * 0.7)
			ci.draw_arc(center, s * 0.8, 0, TAU, 20, SPELL_COLORS[Tuning.Spell.BLINK], 1.5)
		Tuning.Aug.SPIKE_SHIELD:
			draw_spell_icon(ci, Tuning.Spell.REFLECT, center, size * 0.8)
			for i in 6:
				var d := Vector2.from_angle(TAU * i / 6.0)
				ci.draw_line(center + d * s * 0.55, center + d * s * 0.9, Color.WHITE, 1.0)
		Tuning.Aug.VAMP:
			ci.draw_circle(center + Vector2(0, s * 0.2), s * 0.4, Color("#ff3d5a"))
			ci.draw_colored_polygon(PackedVector2Array([center + Vector2(0, -s * 0.7), center + Vector2(-s * 0.38, s * 0.1), center + Vector2(s * 0.38, s * 0.1)]), Color("#ff3d5a"))
		Tuning.Aug.HEAVY:
			ci.draw_rect(Rect2(center + Vector2(-s * 0.6, -s * 0.2), Vector2(s * 1.2, s * 0.6)), Color("#8a8098"))
			ci.draw_rect(Rect2(center + Vector2(-s * 0.3, -s * 0.5), Vector2(s * 0.6, s * 0.35)), Color("#a8a0b8"))
		Tuning.Aug.SWIFT:
			for i in 3:
				ci.draw_line(center + Vector2(-s * 0.7, -s * 0.4 + i * s * 0.4), center + Vector2(s * 0.5 - i * s * 0.2, -s * 0.4 + i * s * 0.4), Color("#7dffd8"), 1.5)
		Tuning.Aug.CRIT_UP:
			var pts := PackedVector2Array()
			for i in 10:
				pts.append(center + Vector2.from_angle(TAU * i / 10.0 - PI / 2) * (s * 0.8 if i % 2 == 0 else s * 0.35))
			ci.draw_colored_polygon(pts, CRIT_COLOR)
		Tuning.Aug.TIME_WARP:
			ci.draw_arc(center, s * 0.65, 0, TAU, 20, Color("#7dd8ff"), 1.5)
			ci.draw_line(center, center + Vector2(0, -s * 0.5), Color.WHITE, 1.5)
			ci.draw_line(center, center + Vector2(s * 0.35, 0), Color.WHITE, 1.5)
		Tuning.Aug.FRENZY:
			ci.draw_circle(center, s * 0.5, Color("#ff4d4d"))
			ci.draw_rect(Rect2(center + Vector2(-s * 0.3, -s * 0.15), Vector2(s * 0.2, s * 0.2)), Color.BLACK)
			ci.draw_rect(Rect2(center + Vector2(s * 0.1, -s * 0.15), Vector2(s * 0.2, s * 0.2)), Color.BLACK)
		Tuning.Aug.LAVA_BOOTS:
			ci.draw_rect(Rect2(center + Vector2(-s * 0.3, -s * 0.6), Vector2(s * 0.4, s * 0.8)), Color("#8a5a33"))
			ci.draw_rect(Rect2(center + Vector2(-s * 0.3, s * 0.1), Vector2(s * 0.8, s * 0.35)), Color("#8a5a33"))
			ci.draw_line(center + Vector2(-s * 0.6, s * 0.6), center + Vector2(s * 0.7, s * 0.6), Color("#ff7a1a"), 2.0)
		Tuning.Aug.LAST_STAND:
			ci.draw_circle(center + Vector2(-s * 0.22, -s * 0.1), s * 0.3, Color("#ff4d4d"))
			ci.draw_circle(center + Vector2(s * 0.22, -s * 0.1), s * 0.3, Color("#ff4d4d"))
			ci.draw_colored_polygon(PackedVector2Array([center + Vector2(-s * 0.5, 0), center + Vector2(s * 0.5, 0), center + Vector2(0, s * 0.6)]), Color("#ff4d4d"))
			ci.draw_polyline(PackedVector2Array([center + Vector2(0, -s * 0.3), center + Vector2(-s * 0.1, 0), center + Vector2(s * 0.1, s * 0.15), center + Vector2(0, s * 0.45)]), Color.BLACK, 1.0)
		Tuning.Aug.METEOR_CALL:
			ci.draw_line(center + Vector2(s * 0.7, -s * 0.7), center, Color("#ff7a1a"), 3.0)
			ci.draw_circle(center + Vector2(-s * 0.1, s * 0.1), s * 0.38, Color("#5a4a5e"))
			ci.draw_circle(center + Vector2(-s * 0.18, s * 0.02), s * 0.15, Color("#ff9a3c"))
		Tuning.Aug.ORBS:
			ci.draw_arc(center, s * 0.6, 0, TAU, 20, Color(1, 0.6, 0.2, 0.5), 1.0)
			ci.draw_circle(center + Vector2(s * 0.6, 0), s * 0.22, SPELL_COLORS[Tuning.Spell.FIREBALL])
			ci.draw_circle(center - Vector2(s * 0.6, 0), s * 0.22, SPELL_COLORS[Tuning.Spell.FIREBALL])
			ci.draw_circle(center, s * 0.18, Color.WHITE)
		Tuning.Aug.PHOENIX:
			ci.draw_colored_polygon(PackedVector2Array([center + Vector2(0, -s * 0.2), center + Vector2(-s * 0.85, -s * 0.6), center + Vector2(-s * 0.4, s * 0.2)]), Color("#ff9a3c"))
			ci.draw_colored_polygon(PackedVector2Array([center + Vector2(0, -s * 0.2), center + Vector2(s * 0.85, -s * 0.6), center + Vector2(s * 0.4, s * 0.2)]), Color("#ff9a3c"))
			ci.draw_circle(center + Vector2(0, s * 0.1), s * 0.25, Color("#ffe14d"))
		Tuning.Aug.GIANT_START:
			ci.draw_colored_polygon(PackedVector2Array([center + Vector2(0, -s * 0.8), center + Vector2(-s * 0.6, 0), center + Vector2(s * 0.6, 0)]), BUFF_COLORS[Tuning.Buff.GIANT])
			ci.draw_rect(Rect2(center + Vector2(-s * 0.25, 0), Vector2(s * 0.5, s * 0.6)), BUFF_COLORS[Tuning.Buff.GIANT])
		Tuning.Aug.LUCKY:
			for i in 4:
				ci.draw_circle(center + Vector2.from_angle(TAU * i / 4.0 + PI / 4) * s * 0.3, s * 0.27, Color("#5ddf6a"))
			ci.draw_line(center, center + Vector2(s * 0.2, s * 0.8), Color("#3a8a3a"), 1.5)
		Tuning.Aug.DOPPEL:
			for i in 3:
				ci.draw_circle(center + Vector2((i - 1) * s * 0.45, -s * 0.1), s * 0.22, Color("#9b6bff", 0.5 + i * 0.25))
			ci.draw_rect(Rect2(center + Vector2(-s * 0.15, s * 0.1), Vector2(s * 0.3, s * 0.45)), Color("#9b6bff"))
		Tuning.Aug.FART:
			for i in 3:
				ci.draw_circle(center + Vector2(-s * 0.3 + i * s * 0.25, s * 0.2 - i * s * 0.15), s * (0.25 + i * 0.05), Color("#9dff6a", 0.75))
			draw_spell_icon(ci, Tuning.Spell.BLINK, center + Vector2(s * 0.35, -s * 0.35), size * 0.45)
		Tuning.Aug.BANANA_DROP:
			ci.draw_arc(center + Vector2(0, -s * 0.2), s * 0.6, 0.3, PI - 0.3, 10, Color("#ffe066"), 3.0)
			ci.draw_rect(Rect2(center + Vector2(-s * 0.08, -s * 0.25), Vector2(s * 0.16, s * 0.2)), Color("#8a5a33"))
		Tuning.Aug.REVENGE:
			ci.draw_circle(center + Vector2(0, -s * 0.15), s * 0.42, Color("#e8f0ff"))
			ci.draw_rect(Rect2(center + Vector2(-s * 0.42, -s * 0.15), Vector2(s * 0.84, s * 0.6)), Color("#e8f0ff"))
			ci.draw_rect(Rect2(center + Vector2(-s * 0.2, -s * 0.2), Vector2(s * 0.12, s * 0.15)), Color("#1a1420"))
			ci.draw_rect(Rect2(center + Vector2(s * 0.08, -s * 0.2), Vector2(s * 0.12, s * 0.15)), Color("#1a1420"))
		Tuning.Aug.CURVE_FB:
			ci.draw_arc(center + Vector2(s * 0.1, s * 0.5), s * 0.7, -PI * 0.9, -PI * 0.4, 10, Color(SPELL_COLORS[Tuning.Spell.FIREBALL], 0.7), 2.0)
			ci.draw_circle(center + Vector2(s * 0.4, -s * 0.15), s * 0.25, SPELL_COLORS[Tuning.Spell.FIREBALL])
		Tuning.Aug.HEX:
			ci.draw_arc(center, s * 0.5, 0, TAU * 0.8, 14, Color("#b04dff"), 2.0)
			ci.draw_line(center + Vector2(0, -s * 0.15), center + Vector2(0, s * 0.15), Color("#b04dff"), 2.0)
			ci.draw_rect(Rect2(center + Vector2(-1, s * 0.3), Vector2(2, 2)), Color("#b04dff"))
		Tuning.Aug.COIN_RAIN:
			for i in 3:
				ci.draw_circle(center + Vector2(-s * 0.4 + i * s * 0.4, -s * 0.3 + (i % 2) * s * 0.45), s * 0.22, Color("#ffcf3d"))
		Tuning.Aug.TRAMPOLINE:
			ci.draw_line(center + Vector2(-s * 0.7, s * 0.3), center + Vector2(s * 0.7, s * 0.3), Color("#7dd8ff"), 2.0)
			ci.draw_line(center + Vector2(-s * 0.6, s * 0.3), center + Vector2(-s * 0.6, s * 0.7), Color("#8a8098"), 1.5)
			ci.draw_line(center + Vector2(s * 0.6, s * 0.3), center + Vector2(s * 0.6, s * 0.7), Color("#8a8098"), 1.5)
			ci.draw_circle(center + Vector2(0, -s * 0.35), s * 0.22, Color.WHITE)
		Tuning.Aug.SNOWBALL:
			ci.draw_circle(center + Vector2(-s * 0.45, s * 0.2), s * 0.12, SPELL_COLORS[Tuning.Spell.FIREBALL])
			ci.draw_circle(center + Vector2(-s * 0.05, 0), s * 0.22, SPELL_COLORS[Tuning.Spell.FIREBALL])
			ci.draw_circle(center + Vector2(s * 0.4, -s * 0.2), s * 0.35, SPELL_COLORS[Tuning.Spell.FIREBALL])
		Tuning.Aug.BALLOON:
			ci.draw_circle(center + Vector2(0, -s * 0.2), s * 0.45, Color("#ff6ab0"))
			ci.draw_line(center + Vector2(0, s * 0.25), center + Vector2(s * 0.1, s * 0.8), Color.WHITE, 1.0)
		Tuning.Aug.STOMP:
			ci.draw_rect(Rect2(center + Vector2(-s * 0.35, -s * 0.5), Vector2(s * 0.4, s * 0.6)), Color("#c9813f"))
			ci.draw_rect(Rect2(center + Vector2(-s * 0.35, s * 0.05), Vector2(s * 0.7, s * 0.25)), Color("#c9813f"))
			ci.draw_arc(center + Vector2(0, s * 0.45), s * 0.7, PI * 1.1, PI * 1.9, 10, Color(1, 1, 1, 0.6), 1.0)
		Tuning.Aug.MIRROR:
			ci.draw_rect(Rect2(center + Vector2(-s * 0.35, -s * 0.55), Vector2(s * 0.7, s * 1.1)), Color("#9fe6ff"))
			ci.draw_line(center + Vector2(-s * 0.2, -s * 0.3), center + Vector2(s * 0.1, -s * 0.5), Color.WHITE, 1.5)
		Tuning.Aug.SANTA:
			ci.draw_colored_polygon(PackedVector2Array([center + Vector2(-s * 0.5, s * 0.1), center + Vector2(s * 0.5, s * 0.1), center + Vector2(s * 0.2, -s * 0.7)]), Color("#e33b3b"))
			ci.draw_rect(Rect2(center + Vector2(-s * 0.55, s * 0.05), Vector2(s * 1.1, s * 0.2)), Color.WHITE)
			ci.draw_circle(center + Vector2(s * 0.25, -s * 0.7), s * 0.12, Color.WHITE)
		Tuning.Aug.FROG_PAL:
			ci.draw_circle(center + Vector2(0, s * 0.15), s * 0.5, Color("#5fbf3a"))
			ci.draw_circle(center + Vector2(-s * 0.25, -s * 0.25), s * 0.17, Color.WHITE)
			ci.draw_circle(center + Vector2(s * 0.25, -s * 0.25), s * 0.17, Color.WHITE)
			ci.draw_rect(Rect2(center + Vector2(-s * 0.28, -s * 0.28), Vector2(2, 2)), Color.BLACK)
			ci.draw_rect(Rect2(center + Vector2(s * 0.22, -s * 0.28), Vector2(2, 2)), Color.BLACK)
		_:   # 그림이 따로 없는 증강: 등급 색 원 + 이름 첫 글자
			ci.draw_circle(center, s * 0.62, Color(c, 0.35))
			ci.draw_arc(center, s * 0.62, 0, TAU, 20, c, 1.5)
			var ch: String = str(Tuning.AUGMENTS[aug]["name"]).substr(0, 1)
			var w := FONT_BOLD.get_string_size(ch, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x
			ci.draw_string(FONT_BOLD, center + Vector2(-w / 2.0, 4), ch, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color.WHITE)

## 모자 꾸미기: [이름, WizardModel style]. 메뉴에서 고르고 모든 플레이어에게 보인다 (roster "lk")
const HAT_PRESETS := [
	["기본", {}],
	["높은 모자", {"hat_height": 1.35, "hat_bend": 0.85}],
	["짧은 모자", {"hat_height": 0.72, "hat_bend": 0.15}],
	["빨간 모자", {"hat_color": Color("#c0392b"), "band_color": Color("#ffe08a")}],
	["까만 모자", {"hat_color": Color("#1e1a26"), "band_color": Color("#b07cff")}],
	["황금 띠", {"band_color": Color("#ffcf3d"), "hat_height": 1.12, "orb_color": Color("#fff1a8")}],
	["긴 수염", {"beard_length": 1.6, "beard_color": Color("#ffffff")}],
	["수염 없음", {"beard": false}],
]


static func hat_style(look: int) -> Dictionary:
	return HAT_PRESETS[clampi(look, 0, HAT_PRESETS.size() - 1)][1]


## 마법사 모습 = 모자 꾸미기 + 직업 색 지팡이 구슬
static func wizard_style(roster: Dictionary, id: int) -> Dictionary:
	var info: Dictionary = roster.get(id, {})
	var st := hat_style(int(info.get("lk", 0))).duplicate()
	st["orb_color"] = Tuning.job(int(info.get("jb", 0)))["color"]
	return st


static func hat_name(look: int) -> String:
	return HAT_PRESETS[clampi(look, 0, HAT_PRESETS.size() - 1)][0]


static func player_color(roster: Dictionary, id: int) -> Color:
	var info: Dictionary = roster.get(id, {})
	return PLAYER_COLORS[int(info.get("slot", 0)) % PLAYER_COLORS.size()]


static func hp_color(ratio: float) -> Color:
	if ratio > 0.5:
		return HP_HIGH
	return HP_MID if ratio > 0.25 else HP_LOW


## 스킬 아이콘을 도형으로 그린다 (나중에 도트 아이콘으로 교체). center 기준, size = 칸 크기
static func draw_spell_icon(ci: CanvasItem, spell: int, center: Vector2, size: float) -> void:
	var c: Color = SPELL_COLORS.get(spell, Color.WHITE)
	var s := size * 0.5
	match spell:
		Tuning.Spell.FIREBALL:
			ci.draw_circle(center, s * 0.55, c)
			ci.draw_circle(center + Vector2(-1, -1), s * 0.28, Color("#fff1a8"))
		Tuning.Spell.LIGHTNING:
			var pts := PackedVector2Array([
				center + Vector2(s * 0.2, -s * 0.7), center + Vector2(-s * 0.25, 0),
				center + Vector2(s * 0.2, 0), center + Vector2(-s * 0.2, s * 0.7),
			])
			ci.draw_polyline(pts, c, 2.0)
		Tuning.Spell.HOMING:
			ci.draw_circle(center + Vector2(s * 0.2, -s * 0.2), s * 0.35, c)
			ci.draw_arc(center, s * 0.6, PI * 0.6, PI * 1.4, 8, Color(c, 0.7), 1.5)
		Tuning.Spell.REFLECT:
			ci.draw_arc(center, s * 0.6, -PI * 0.75, PI * 0.75, 10, c, 2.0)
			ci.draw_line(center + Vector2(-s * 0.6, 0), center + Vector2(s * 0.1, 0), Color(c, 0.7), 1.5)
		Tuning.Spell.BLINK:
			for i in 3:
				ci.draw_circle(center + Vector2(-s * 0.5 + i * s * 0.5, s * 0.3 - i * s * 0.3), s * (0.12 + i * 0.08), Color(c, 0.4 + i * 0.3))


## 플랫폼 아이콘 (PC = 모니터, 모바일 = 폰, 봇 = 로봇 머리). center 기준 약 8×8 픽셀
static func draw_platform_icon(ci: CanvasItem, platform: int, center: Vector2, color: Color = Color(1, 1, 1, 0.85)) -> void:
	var c := center.round()
	match platform:
		Tuning.Platform.MOBILE:
			ci.draw_rect(Rect2(c + Vector2(-2, -4), Vector2(5, 8)), color, false, 1.0)
			ci.draw_rect(Rect2(c + Vector2(0, 2), Vector2(1, 1)), color)
		Tuning.Platform.BOT:
			ci.draw_rect(Rect2(c + Vector2(-3, -2), Vector2(7, 6)), color, false, 1.0)
			ci.draw_rect(Rect2(c + Vector2(-1, 0), Vector2(1, 1)), color)
			ci.draw_rect(Rect2(c + Vector2(1, 0), Vector2(1, 1)), color)
			ci.draw_rect(Rect2(c + Vector2(0, -4), Vector2(1, 2)), color)
		_:
			ci.draw_rect(Rect2(c + Vector2(-4, -3), Vector2(9, 6)), color, false, 1.0)
			ci.draw_rect(Rect2(c + Vector2(-1, 3), Vector2(3, 1)), color)


# ── UI 패널·버튼 (M14: 화면 정리) ──
## 모든 HUD 패널이 같은 모양: 반투명 어두운 판 + 1픽셀 옅은 테두리 + 살짝 둥근 모서리
const PANEL_BG := Color(0.07, 0.06, 0.1, 0.82)
const PANEL_BORDER := Color(1, 1, 1, 0.14)
const ACCENT := Color("#ffd84d")        ## 강조(내 이름·시작 버튼·골드)
const TEXT_DIM := Color(1, 1, 1, 0.75)


static func panel_style(alpha: float = 0.82, margin: int = 6) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = Color(PANEL_BG, alpha)
	s.border_color = PANEL_BORDER
	s.set_border_width_all(1)
	s.set_corner_radius_all(3)
	s.set_content_margin_all(margin)
	return s


## 눈에 띄어야 하는 버튼 (경기 시작·한 판 더): 노란 판 + 어두운 글자
static func style_primary(b: Button) -> void:
	for state: String in ["normal", "hover", "pressed", "disabled", "focus"]:
		var s := StyleBoxFlat.new()
		s.bg_color = {"normal": ACCENT, "hover": ACCENT.lightened(0.25), "pressed": ACCENT.darkened(0.2),
			"disabled": Color(0.3, 0.3, 0.34), "focus": ACCENT}[state]
		s.set_corner_radius_all(3)
		s.set_content_margin_all(4)
		b.add_theme_stylebox_override(state, s)
	for c: String in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		b.add_theme_color_override(c, Color("#2a1a05"))
	b.add_theme_color_override("font_disabled_color", Color(1, 1, 1, 0.45))


## 글자를 폭에 맞게 줄바꿈 (원래 줄바꿈 \n도 지킨다). 카드 설명이 옆 카드·가격 버튼 밑으로 넘치지 않게
static func wrap_text(text: String, font: Font, font_size: int, max_width: float) -> PackedStringArray:
	var out := PackedStringArray()
	for para in text.split("\n"):
		var line := ""
		for word in para.split(" "):
			var trial := word if line == "" else line + " " + word
			if line != "" and font.get_string_size(trial, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x > max_width:
				out.append(line)
				line = word
			else:
				line = trial
		out.append(line)
	return out


## 보통 버튼: 패널보다 밝은 판 + 테두리 → 한눈에 "누르는 것"으로 보이게.
## 터치(touch=true)는 마우스 올림 상태가 없으니 hover를 normal과 같게 (탭한 뒤 강조가 남아 보이는 것 방지)
static func style_secondary(b: Button, touch: bool = false) -> void:
	var normal := _btn_box(Color(1, 1, 1, 0.1), Color(1, 1, 1, 0.28))
	var hover := normal if touch else _btn_box(Color(1, 1, 1, 0.18), Color(1, 1, 1, 0.4))
	b.add_theme_stylebox_override("normal", normal)
	b.add_theme_stylebox_override("hover", hover)
	b.add_theme_stylebox_override("pressed", _btn_box(Color(1, 1, 1, 0.28), ACCENT))
	b.add_theme_stylebox_override("disabled", _btn_box(Color(1, 1, 1, 0.04), Color(1, 1, 1, 0.1)))
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	if touch:
		b.add_theme_color_override("font_hover_color", b.get_theme_color("font_color"))


static func _btn_box(bg: Color, border: Color) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(1)
	s.set_corner_radius_all(3)
	s.set_content_margin_all(4)
	return s
