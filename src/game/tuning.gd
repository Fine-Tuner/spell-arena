class_name Tuning
## 게임 수치는 전부 여기에 모은다. "손맛" 조정은 이 파일에서.

enum Spell { FIREBALL, LIGHTNING, HOMING, REFLECT, BLINK }
enum Phase { WARMUP, COUNTDOWN, FIGHT, ROUND_END, SHOP, MATCH_END }
## 라운드마다 바뀌는 맵 (1라운드는 기본, 그다음부터 연달아 같은 맵이 안 나오게 무작위)
enum Arena { NORMAL, ICE, ABYSS, SLIME }
## 보급 상자 강화
enum Buff { NONE, GIANT, HASTE, SHIELD }

# ── 맵 변형 ──────────────────────────────────────────
const ARENA_NAMES := ["용암 발판", "빙판", "낭떠러지", "끈적이 늪"]
const ARENA_INTRO := ["", "빙판! 미끄러워요 · 맞으면 멀리 밀려요", "낭떠러지! 떨어지면 바로 탈락", "끈적이 늪! 초록 웅덩이에선 느려지고 잠깐 붙어요"]
const ICE_ACCEL := 240.0          ## 빙판: 걷는 속도가 이 가속도(단위/초²)로만 바뀐다 → 출발·멈춤·방향 전환이 미끄러짐
const ICE_KNOCK_DAMPING := 1.0    ## 빙판: 넉백이 덜 줄어든다 (보통 2.2) → 같은 공격에 두 배 넘게 밀림
const SLIME_POOLS := 3            ## 끈적이 웅덩이 수
const SLIME_RADIUS := Vector2(22.0, 30.0)   ## 웅덩이 반지름 범위
const SLIME_SLOW := 0.45          ## 웅덩이 안 걷기 속도 배율
const SLIME_KNOCK_DAMPING := 7.0  ## 웅덩이 안: 넉백이 빨리 멎는다 (끈적해서 덜 밀림 = 안전지대이자 함정)
const SLIME_STICK := 0.45         ## 웅덩이에 들어서는 순간 이만큼(초) 붙어서 못 걷는다
const SLIME_STICK_COOLDOWN := 1.6 ## 붙은 뒤 이만큼은 다시 안 붙는다 (계속 붙어 있지 않게)

# ── 보급 상자 ────────────────────────────────────────
const SUPPLY_FIRST := 9.0         ## 전투 시작 후 첫 보급까지 (초)
const SUPPLY_INTERVAL := 13.0     ## 그다음부터 간격
const SUPPLY_FALL := 1.6          ## 그림자(예고) 뒤 떨어지기까지
const SUPPLY_LIFE := 12.0         ## 떨어진 상자가 남아 있는 시간
const SUPPLY_PICK_RADIUS := 12.0  ## 이만큼 가까이 가면 줍는다
const BUFF_TIME := 6.0            ## 강화 지속 (반사막은 SHIELD_TIME)
const GIANT_DEAL := 1.5           ## 초인: 내 공격 넉백 배율
const GIANT_TAKE := 0.5           ## 초인: 내가 받는 넉백 배율
const HASTE_SPEED := 1.45         ## 신속: 걷기 속도 배율
const HASTE_COOLDOWN := 1.8       ## 신속: 쿨다운이 이 배로 빨리 찬다
const SHIELD_TIME := 3.0          ## 보호막: 반사막 지속 (초)
const BUFF_NAMES := ["", "초인", "신속", "보호막"]

# ── 운석비 ───────────────────────────────────────────
const METEOR_START := 28.0        ## 전투 시작 후 이만큼 지나면 운석이 떨어지기 시작 (늘어지는 판을 끝낸다)
const METEOR_INTERVAL := 2.4
const METEOR_COUNT := 2           ## 한 번에 떨어지는 수
const METEOR_WARN := 1.3          ## 붉은 예고 원 → 떨어지기까지
const METEOR_RADIUS := 30.0       ## 폭발 범위
const METEOR_KNOCK := 250.0       ## 가운데일수록 세게 바깥으로
const METEOR_DAMAGE := 6.0
enum Platform { PC, MOBILE, BOT }

# ── 네트워크 ──────────────────────────────────────────
const MAX_PLAYERS := 6
const TICK_RATE := 60             ## 호스트 시뮬레이션 횟수/초 (Project Settings의 physics ticks와 같아야 함)
const SNAPSHOT_EVERY_TICKS := 2   ## 2틱마다 상태 전송 → 초당 30회
const INPUT_QUEUE_MAX := 6        ## 호스트가 쌓아두는 참가자 입력 최대 개수 (0.1초). 넘치면 오래된 것부터 버린다
const INTERP_DELAY_TICKS := 4     ## 클라이언트는 4틱(≈67ms) 과거를 그린다. 인터넷에서 뚝뚝 끊기면 늘린다
const HOST_STALL_WARN := 1.5      ## 방장 소식이 이만큼(초) 끊기면 "방장 응답 기다리는 중" 안내
const HOST_STALL_LEAVE := 15.0    ## 이만큼 끊기면 메뉴로 (방장이 탭을 닫거나 앱을 내렸을 때)

# ── 월드 ──────────────────────────────────────────────
# 월드는 아레나보다 넉넉하게: 밀려나도 바로 벽에 막히지 않고 용암 위를 미끄러진다.
# (3D 카메라가 기울어 있어서 세로로도 넉넉해야 화면이 용암으로 채워진다)
const WORLD_SIZE := Vector2(560, 420)
const ARENA_CENTER := Vector2(280, 210)
const SPAWN_RADIUS_RATIO := 0.6   ## 라운드 시작 위치: 아레나 반지름의 60% 원 위에 고르게

# ── 아레나 · 용암 ─────────────────────────────────────
const ARENA_RADIUS := 150.0
const ARENA_MIN_RADIUS := 55.0
const SHRINK_INTERVAL := 12.0     ## 몇 초마다 줄어드나
const SHRINK_STEP := 16.0         ## 한 번에 줄어드는 반지름
const SHRINK_WARNING := 2.0       ## 줄어들기 몇 초 전부터 가장자리 경고
const SHRINK_SPEED := 24.0        ## 줄어드는 애니메이션 속도 (반지름/초)
const LAVA_DPS := 12.0            ## 용암 위 초당 데미지

# ── 라운드 ────────────────────────────────────────────
const COUNTDOWN_TIME := 3.0
const ROUND_END_TIME := 3.0
const SHOP_TIME := 15.0
const MATCH_END_TIME := 6.0
const WIN_ROUNDS := 3             ## 먼저 이만큼 라운드를 이기면 경기 승리
const MIN_PLAYERS_TO_START := 2
const QUICK_FILL_WAIT := 8.0     ## 빠른 시작으로 만든 방에 이만큼(초) 아무도 안 오면 봇을 넣고 바로 시작
const QUICK_FILL_BOTS := 1       ## 그때 넣는 봇 수
const AIM_ASSIST_ANGLE := 12.0   ## 모바일 조준 보정: 끈 방향에서 이 각도(도) 안에 적이 있으면 그 적 쪽으로 맞춘다
const AIM_ASSIST_RANGE := 1.15   ## 스킬 사거리의 이 배수 안에 있는 적만 (유도탄은 사거리가 없어 280 기준)

# ── 골드 ──────────────────────────────────────────────
const GOLD_START := 0
const GOLD_ROUND := 10            ## 라운드 참가 보상
const GOLD_KILL := 6              ## 처치 (마지막으로 맞힌 사람)
const GOLD_PER_PLACE := 3         ## 생존 순위 보너스: 나보다 먼저 죽은 사람 1명당
const GOLD_COMEBACK := 4          ## 따라잡기 보너스: 1등 점수보다 1점 뒤질 때마다 (앞선 사람만 계속 강해지지 않게)

# ── 플레이어 ──────────────────────────────────────────
const PLAYER_MAX_HP := 100.0
const PLAYER_SPEED := 90.0        ## 픽셀/초
const PLAYER_RADIUS := 7.0        ## 충돌 반지름
const NAME_MAX_LENGTH := 12
const CAST_ANIM_TIME := 0.25      ## 시전 동작 시간 (이동 방향으로 몸을 돌리지 않는 시간)

# ── 넉백 ──────────────────────────────────────────────
# 맞으면 넉백 속도가 더해지고, 매초 e^-KNOCK_DAMPING 배로 줄어든다.
# 밀려나는 총 거리 ≈ 넉백 세기 / KNOCK_DAMPING  (185 / 2.2 ≈ 84픽셀)
const KNOCK_DAMPING := 2.2
const KNOCK_STOP_SPEED := 6.0     ## 이보다 느려지면 넉백 끝
const KNOCK_CONTROL_SPEED := 160.0  ## 넉백 속도가 이만큼이면 걷기 조작이 최소가 된다
const KNOCK_MIN_CONTROL := 0.15   ## 강하게 밀려나는 중에도 남는 걷기 조작 비율
const LOW_HP_KNOCK_BONUS := 0.6   ## 체력 0에 가까울수록 넉백 최대 +60%

# ── 치명타 (강타) ─────────────────────────────────────
# 데미지 스킬(화염구·번개·유도탄)이 맞는 순간 확률로 "강타": 훨씬 멀리 날아가고 조금 더 아프다.
# 반사된 투사체도 맞는 순간 굴린다. 핵심 재미가 "밀어서 빠뜨리기"라 데미지보다 넉백을 크게 올린다.
# 평균으로 치면 넉백 +9%(15% × 0.6) 정도 → 실력이 우선이고, 가끔 터지는 한 방이 운 요소.
const CRIT_CHANCE := 0.15
const CRIT_KNOCKBACK_MULT := 1.6  ## 화염구 기준 밀리는 거리 84 → 135픽셀 (아레나 반지름 150)
## 데미지는 조금만: 봇 30분 경기(×12)에서 용암 사망 비율이 치명타 없을 때 67% → ×1.5면 62%로 줄었다
## (데미지로 죽는 판이 늘어남). ×1.25는 66%. "밀어서 빠뜨리기"를 지키면서 숫자가 커지는 맛은 남기려고 ×1.25
const CRIT_DAMAGE_MULT := 1.25

# ── 스킬 ──────────────────────────────────────────────
# damage/knockback은 1레벨 기준. 레벨이 오르면 쿨다운 ×0.85, 위력 ×1.15 (레벨마다 누적)
const SPELLS := {
	Spell.FIREBALL: {
		"name": "화염구", "cooldown": 1.6, "damage": 8.0, "knockback": 185.0,
		"speed": 230.0, "range": 280.0, "radius": 4.0, "cost": 0, "upgrade_cost": 8,
	},
	Spell.LIGHTNING: {
		"name": "번개", "cooldown": 5.0, "damage": 6.0, "knockback": 290.0,
		"range": 150.0, "cost": 12, "upgrade_cost": 10,
	},
	Spell.HOMING: {
		"name": "유도탄", "cooldown": 7.0, "damage": 10.0, "knockback": 200.0,
		"speed": 125.0, "life": 4.0, "radius": 5.0, "turn_rate": 2.4, "cost": 14, "upgrade_cost": 10,
	},
	Spell.REFLECT: {
		"name": "반사막", "cooldown": 9.0, "duration": 1.0, "cost": 10, "upgrade_cost": 8,
	},
	Spell.BLINK: {
		"name": "점멸", "cooldown": 7.0, "range": 75.0, "cost": 0, "upgrade_cost": 8,
	},
}
const STARTING_SPELLS: Array[int] = [Spell.FIREBALL, Spell.BLINK]
const MAX_SPELL_LEVEL := 3
const LEVEL_COOLDOWN_MULT := 0.85
const LEVEL_POWER_MULT := 1.15
## 한 경기에서 가질 수 있는 스킬 수. 화염구·점멸은 기본이라 번개·유도탄·반사막 중 2개만 고른다 → 사람마다 빌드가 다르다
const MAX_SPELL_SLOTS := 4

## 강화 갈래: 1→2레벨로 올릴 때 둘 중 하나를 고른다 (3레벨은 같은 갈래). 값은 기본 수치에 곱하는 배율
const BRANCHES := {
	Spell.FIREBALL: [
		{"name": "큰 화염구", "desc": "크고 세게 밀지만 느림", "radius": 1.6, "knockback": 1.2, "speed": 0.8},
		{"name": "빠른 화염구", "desc": "빠르고 자주, 조금 약함", "speed": 1.4, "cooldown": 0.8, "knockback": 0.9},
	],
	Spell.LIGHTNING: [
		{"name": "긴 번개", "desc": "사거리 ×1.4", "range": 1.4},
		{"name": "강한 번개", "desc": "넉백 ×1.25, 쿨다운 조금 김", "knockback": 1.25, "cooldown": 1.1},
	],
	Spell.HOMING: [
		{"name": "끈질긴 유도", "desc": "더 잘 꺾이고 오래 감", "turn_rate": 1.6, "life": 1.3},
		{"name": "빠른 유도", "desc": "훨씬 빠르지만 덜 꺾임", "speed": 1.45, "turn_rate": 0.8},
	],
	Spell.REFLECT: [
		{"name": "긴 반사막", "desc": "지속 ×1.5", "duration": 1.5},
		{"name": "빠른 반사막", "desc": "쿨다운 ×0.7", "cooldown": 0.7},
	],
	Spell.BLINK: [
		{"name": "먼 점멸", "desc": "사거리 ×1.4", "range": 1.4},
		{"name": "잦은 점멸", "desc": "쿨다운 ×0.65", "cooldown": 0.65},
	],
}
## 레벨에 따라 위력 배율(×1.15/레벨)이 붙는 수치
const POWER_STATS := ["damage", "knockback", "duration"]


## 스킬 수치 하나 = 기본값 × 레벨 배율 × 갈래 배율. branch: 0 = 갈래 없음, 1·2 = BRANCHES 순서
static func spell_stat(spell: int, key: String, level: int, branch: int = 0) -> float:
	var v := float(SPELLS[spell].get(key, 0.0))
	if key == "cooldown":
		v *= pow(LEVEL_COOLDOWN_MULT, level - 1)
	elif key in POWER_STATS or (key == "range" and spell == Spell.BLINK):
		v *= spell_power(level)
	if branch > 0:
		v *= float(BRANCHES[spell][branch - 1].get(key, 1.0))
	return v


static func branch_name(spell: int, branch: int) -> String:
	return BRANCHES[spell][branch - 1]["name"] if branch > 0 else ""


static func spell_cooldown(spell: int, level: int, branch: int = 0) -> float:
	return spell_stat(spell, "cooldown", level, branch)


static func spell_power(level: int) -> float:
	return pow(LEVEL_POWER_MULT, level - 1)


## 상점 가격. level = 지금 레벨 (0 = 없음). 살 수 없으면(최대 레벨) -1
## 강화 비용은 레벨이 오를수록 커진다: upgrade_cost × 현재 레벨
static func spell_price(spell: int, level: int) -> int:
	if level >= MAX_SPELL_LEVEL:
		return -1
	var data: Dictionary = SPELLS[spell]
	return int(data["cost"]) if level == 0 else int(data["upgrade_cost"]) * level
