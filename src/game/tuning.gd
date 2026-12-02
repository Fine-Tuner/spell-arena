class_name Tuning
## 게임 수치는 전부 여기에 모은다. "손맛" 조정은 이 파일에서.

enum Spell { FIREBALL, LIGHTNING, HOMING, REFLECT, BLINK }
enum Phase { WARMUP, COUNTDOWN, FIGHT, ROUND_END, SHOP, MATCH_END }
enum Platform { PC, MOBILE, BOT }

# ── 네트워크 ──────────────────────────────────────────
const MAX_PLAYERS := 6
const TICK_RATE := 60             ## 호스트 시뮬레이션 횟수/초 (Project Settings의 physics ticks와 같아야 함)
const SNAPSHOT_EVERY_TICKS := 2   ## 2틱마다 상태 전송 → 초당 30회
const INTERP_DELAY_TICKS := 4     ## 클라이언트는 4틱(≈67ms) 과거를 그린다. 인터넷에서 뚝뚝 끊기면 늘린다

# ── 월드 ──────────────────────────────────────────────
const WORLD_SIZE := Vector2(640, 360)
const ARENA_CENTER := Vector2(320, 180)
const SPAWN_RADIUS_RATIO := 0.6   ## 라운드 시작 위치: 아레나 반지름의 60% 원 위에 고르게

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
		"name": "점멸", "cooldown": 7.0, "range": 110.0, "cost": 0, "upgrade_cost": 8,
	},
}
const STARTING_SPELLS: Array[int] = [Spell.FIREBALL, Spell.BLINK]
const MAX_SPELL_LEVEL := 3
const LEVEL_COOLDOWN_MULT := 0.85
const LEVEL_POWER_MULT := 1.15


static func spell_cooldown(spell: int, level: int) -> float:
	return float(SPELLS[spell]["cooldown"]) * pow(LEVEL_COOLDOWN_MULT, level - 1)


static func spell_power(level: int) -> float:
	return pow(LEVEL_POWER_MULT, level - 1)
