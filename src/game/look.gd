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


## 보급 강화 색 (상자·빛·알림): 초인 빨강, 신속 초록, 보호막 파랑 (Tuning.Buff 순서)
const BUFF_COLORS := [Color.WHITE, Color("#ff5a5a"), Color("#59ffb0"), Color("#59c8ff")]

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
