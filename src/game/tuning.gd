class_name Tuning
## 게임 수치는 전부 여기에 모은다. "손맛" 조정은 이 파일에서.

enum Spell { FIREBALL, LIGHTNING, HOMING, REFLECT, BLINK }
enum Phase { WARMUP, COUNTDOWN, FIGHT, ROUND_END, SHOP, MATCH_END }
## 라운드마다 바뀌는 맵 (1라운드는 기본, 그다음부터 연달아 같은 맵이 안 나오게 무작위)
enum Arena { NORMAL, ICE, ABYSS, SLIME, REDLIGHT, BOUNCY, CAROUSEL, STORM, DONUT, PILLARS, DUEL }
## 보급 상자 내용 (상자는 전부 "?" 신비 상자라 열어 보기 전엔 모른다)
##   좋음: 초인·신속·보호막·그림자 분신 / 나쁨·웃김: 비대·꼬마·거꾸로·바나나·폭탄(돌리기)·꽝
enum Buff { NONE, GIANT, HASTE, SHIELD, CLONES, BLOAT, TINY, REVERSE, BANANA, BOMB, DUD,
	SLEEP, CHARM, MAGNET, ROCKET, SWAP, GHOST, JELLY, TORNADO, FREEZE, CONFETTI, GOLD, SNEEZE }

# ── 맵 변형 ──────────────────────────────────────────
const ARENA_NAMES := ["용암 발판", "빙판", "낭떠러지", "독 늪", "무궁화 꽃이 피었습니다",
	"통통 버섯밭", "회전목마", "뇌우", "도넛", "돌기둥 숲", "1:1 결투장"]
const ARENA_INTRO := ["", "빙판! 미끄럽고 가끔 강한 바람이 불어요", "낭떠러지! 떨어지면 바로 탈락",
	"독 늪! 웅덩이는 끈적하고, 양옆 독개구리가 독을 뱉어요", "술래가 돌아보면 멈춰요! 걸으면 총에 맞아요 (스킬은 OK)",
	"버섯을 밟으면 띠용! 걷던 쪽으로 날아가요", "발판이 빙글빙글 돌아요! 옆으로 흘러가요",
	"번개가 떨어져요! 노란 원을 피하세요", "가운데에 용암 구멍! 고리 위에서만 버텨요", "돌기둥 뒤에 숨으면 투사체를 막아 줘요",
	"팀전 결투! 한 명씩 1:1, 나머지는 감옥에서 대기. 감옥 벽 4겹을 깨면 저격 가능!"]
## 1:1 결투장 (팀전 전용): 가운데 원형 경기장에서 한 명씩 1:1, 나머지 팀원은 자기 팀 감옥(레드 왼쪽·블루 오른쪽)에서 대기.
## 감옥 앞엔 4중 벽. 투사체 한 발에 벽 한 겹이 깨지고, 벽이 다 깨지면 감옥 안 사람을 맞힐 수 있다 (맞으면 바로 탈락).
## 감옥 안에서는 조금만 움직여 피할 수 있다. 경기장에서 지면 감옥의 다음 팀원이 나온다
const DUEL_MIN_PLAYERS := 4       ## 팀마다 2명 이상일 때만 나온다
const DUEL_CHANCE := 0.4          ## 팀전 2라운드부터 이 확률로 결투장
const DUEL_RING_RADIUS := 95.0    ## 가운데 경기장 반지름 (아레나가 줄면 같은 비율로 준다)
const DUEL_SPAWN := 0.55          ## 경기장 반지름의 이 비율만큼 양쪽에서 시작
const JAIL_X := 220.0             ## 감옥이 가운데에서 떨어진 가로 거리 (레드 왼쪽, 블루 오른쪽)
const JAIL_GAP := 58.0            ## 감옥 칸 사이 세로 간격
const JAIL_CELL := 17.0           ## 감옥 칸 반지름 (그림)
const JAIL_ROOM := 11.0           ## 감옥 안에서 움직일 수 있는 거리 (중심에서)
const JAIL_SPEED := 0.55          ## 감옥 안 걷는 속도 배율 ("아주 살짝씩")
const JAIL_WALLS := 4             ## 벽 겹 수
const JAIL_WALL_FIRST := 30.0     ## 감옥 중심에서 첫 벽까지 (경기장 쪽으로)
const JAIL_WALL_STEP := 8.0       ## 벽 사이 간격
const JAIL_BARRIER := 8.0         ## 바깥 벽보다 이만큼 경기장 쪽에서 싸우는 사람을 막는다 (감옥으로 못 걸어간다)


## 결투장 경기장들: [Vector3(x, y, 반지름)] (가운데 하나)
static func duel_rings(_count: int = 1) -> Array:
	return [Vector3(ARENA_CENTER.x, ARENA_CENTER.y, DUEL_RING_RADIUS)]


## 감옥 칸 위치: team 0 = 왼쪽, 1 = 오른쪽. count칸을 세로로
static func jail_cell(team: int, index: int, count: int) -> Vector2:
	var side := -1.0 if team == 0 else 1.0
	return ARENA_CENTER + Vector2(side * JAIL_X, (index - (count - 1) / 2.0) * JAIL_GAP)


## 벽 한 겹의 가로 위치 (layer 0 = 감옥 쪽, JAIL_WALLS-1 = 경기장 쪽)
static func jail_wall_x(team: int, layer: int) -> float:
	var side := -1.0 if team == 0 else 1.0
	return ARENA_CENTER.x + side * (JAIL_X - JAIL_WALL_FIRST - JAIL_WALL_STEP * layer)


## 벽 세로 반 길이 (감옥 칸 수에 맞춘다)
static func jail_wall_half(count: int) -> float:
	return maxf(1, count) * JAIL_GAP * 0.5 + 14.0


const ICE_ACCEL := 240.0          ## 빙판: 걷는 속도가 이 가속도(단위/초²)로만 바뀐다 → 출발·멈춤·방향 전환이 미끄러짐
const ICE_KNOCK_DAMPING := 1.0    ## 빙판: 넉백이 덜 줄어든다 (보통 2.2) → 같은 공격에 두 배 넘게 밀림
const SLIME_POOLS := 3            ## 끈적이 웅덩이 수
const SLIME_RADIUS := Vector2(22.0, 30.0)   ## 웅덩이 반지름 범위
const SLIME_SLOW := 0.45          ## 웅덩이 안 걷기 속도 배율
const SLIME_KNOCK_DAMPING := 7.0  ## 웅덩이 안: 넉백이 빨리 멎는다 (끈적해서 덜 밀림 = 안전지대이자 함정)
const SLIME_STICK := 0.45         ## 웅덩이에 들어서는 순간 이만큼(초) 붙어서 못 걷는다
const SLIME_STICK_COOLDOWN := 1.6 ## 붙은 뒤 이만큼은 다시 안 붙는다 (계속 붙어 있지 않게)

# 빙판 바람: 예고(화면에 화살표·바람 줄기) 뒤 한쪽으로 계속 떠밀린다. 걷기(90)로 버틸 수는 있다
const WIND_FIRST := 7.0           ## 전투 시작 후 첫 바람까지
const WIND_INTERVAL := 10.0       ## 바람이 끝나고 다음 바람 예고까지
const WIND_WARN := 1.6            ## 예고 시간
const WIND_TIME := 2.4            ## 부는 시간
const WIND_SPEED := 42.0          ## 떠밀리는 속도 (단위/초)
# 독 늪 개구리: 아레나 양옆(용암 위 바위)에서 번갈아 독을 뱉는다. 맞으면 크게 밀린다. 내 스킬로 맞혀 없앨 수 있다
const FROG_DISTANCE := 28.0       ## 아레나 가장자리에서 바깥으로
const FROG_FIRST := 4.0
const FROG_INTERVAL := 2.1        ## 개구리 둘이 번갈아 → 한 마리는 4.2초마다
const FROG_CHARGE := 0.85         ## 볼이 부풀며 조준하는 예고 시간
const FROG_SPIT_SPEED := 150.0
const FROG_SPIT_RADIUS := 6.0
const FROG_SPIT_RANGE := 420.0
const FROG_KNOCK := 270.0
const FROG_DAMAGE := 5.0
const FROG_KIND := 100            ## 독 투사체 종류 번호 (Tuning.Spell과 겹치지 않게)
# 무궁화 꽃이 피었습니다: 술래(석상)가 등 돌리고 외치는 동안은 자유, 돌아보면 걷는 사람을 쏜다
const RL_GREEN := Vector2(2.6, 5.0)   ## 등 돌린 시간 (무작위 범위)
const RL_TURN := 0.5              ## 돌아보는 중 (아직 안 쏨, 멈출 시간)
const RL_RED := 2.2               ## 지켜보는 시간
const RL_GRACE := 0.3             ## 지켜보기 시작 후 이만큼은 봐준다 (인터넷 지연)
const RL_MOVE_SPEED := 18.0       ## 이 속도보다 빨리 "걸으면" 총에 맞는다 (밀려나는 건 괜찮음)
const RL_SHOT_DAMAGE := 7.0
const RL_SHOT_STUN := 0.7         ## 맞으면 이만큼 못 걷는다
const RL_SHOT_KNOCK := 70.0
const RL_SHOT_COOLDOWN := 1.1     ## 같은 사람을 다시 쏘기까지
const RL_TAGGER := Vector2(478.0, 200.0)  ## 술래 자리 (아레나 오른쪽 바깥, 용암 위)

# 새 맵 5종 (M17)
const MUSHROOM_COUNT := 3         ## 통통 버섯밭: 버섯 수
const MUSHROOM_RADIUS := Vector2(13.0, 17.0)
const MUSHROOM_KNOCK := 230.0
const MUSHROOM_COOLDOWN := 0.8
const CAROUSEL_SPEED := 42.0      ## 회전목마: 가장자리에서 옆으로 흘러가는 속도 (가운데는 0)
const STORM_FIRST := 3.0          ## 뇌우: 첫 번개까지
const STORM_EVERY := 1.4
const STORM_WARN := 0.9           ## 노란 예고 원 → 번개
const STORM_BOLT_RADIUS := 22.0
const STORM_BOLT_KNOCK := 200.0
const STORM_BOLT_DAMAGE := 5.0
const DONUT_HOLE := 40.0          ## 도넛: 가운데 용암 구멍 반지름 (아레나가 줄면 같은 비율로 작아진다)
const PILLAR_COUNT := 4           ## 돌기둥 숲
const PILLAR_RADIUS := Vector2(10.0, 13.0)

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
const BUFF_NAMES := ["", "초인", "신속", "보호막", "그림자 분신", "비대 저주", "꼬마", "거꾸로", "바나나 껍질", "폭탄", "꽝",
	"수면 가스", "사랑의 묘약", "인간 자석", "로켓 엉덩이", "자리 바꾸기", "유령화", "젤리 몸", "회오리 소환", "얼음땡", "파티 폭죽", "황금 상자", "재채기"]
## 상자에서 나올 비율 (좋은 것 약 55%, 나쁘거나 웃긴 것 약 45%)
const BUFF_WEIGHTS := {
	Buff.GIANT: 11, Buff.HASTE: 11, Buff.SHIELD: 9, Buff.CLONES: 14,
	Buff.BLOAT: 9, Buff.TINY: 9, Buff.REVERSE: 8, Buff.BANANA: 8, Buff.BOMB: 11, Buff.DUD: 6,
	Buff.SLEEP: 6, Buff.CHARM: 6, Buff.MAGNET: 6, Buff.ROCKET: 6, Buff.SWAP: 6, Buff.GHOST: 6,
	Buff.JELLY: 6, Buff.TORNADO: 6, Buff.FREEZE: 6, Buff.CONFETTI: 5, Buff.GOLD: 6, Buff.SNEEZE: 6,
}
## 열자마자 끝나는 상자 (계속 남는 강화가 아니다 → 들고 있던 강화·폭탄을 안 건드린다)
const INSTANT_BUFFS := [Buff.DUD, Buff.SWAP, Buff.TORNADO, Buff.FREEZE, Buff.CONFETTI, Buff.GOLD]
# ── 신비 상자 2탄 (M16) ──
const SLEEP_TIME := 2.5           ## 수면 가스: 쿨쿨 (못 걷고 못 쏨). 맞으면 놀라서 깬다
const SLEEP_WAKE_KNOCK := 1.3     ## 자다가 맞으면 넉백 ×1.3
const CHARM_TIME := 3.5           ## 사랑의 묘약: 가장 가까운 적 쪽으로 끌려간다
const CHARM_PULL := 55.0
const MAGNET_TIME := 4.0          ## 인간 자석: 주변 사람을 나에게 끌어당긴다
const MAGNET_PULL := 50.0
const MAGNET_RANGE := 200.0
const ROCKET_TIME := 3.4          ## 로켓 엉덩이: 바라보는 쪽으로 펑펑 튀어나간다
const ROCKET_INTERVAL := 1.1
const ROCKET_KNOCK := 190.0
const GHOST_TIME := 4.0           ## 유령화: 공격이 통과한다 (대신 나도 못 쏜다). 용암은 그대로 아프다
const JELLY_TIME := 5.0           ## 젤리 몸: 닿은 사람을 띠용 튕겨낸다
const JELLY_KNOCK := 230.0
const JELLY_SELF := 90.0
const JELLY_COOLDOWN := 0.5
const TORNADO_LIFE := 6.0         ## 회오리 소환: 아레나를 돌아다니며 빨아들이고 날려 보낸다
const TORNADO_SPEED := 45.0
const TORNADO_PULL_RANGE := 60.0
const TORNADO_PULL := 70.0
const TORNADO_FLING_RANGE := 16.0
const TORNADO_FLING := 280.0
const TORNADO_DAMAGE := 4.0
const TORNADO_OWNER_SAFE := 1.5   ## 부른 사람은 처음 이만큼은 안 빨려 들어간다
const TORNADO_HIT_COOLDOWN := 0.8
const FREEZE_TIME := 1.6          ## 얼음땡: 나 빼고 모두 얼어붙는다
const CONFETTI_RADIUS := 55.0     ## 파티 폭죽: 아프진 않지만 다 날아간다
const CONFETTI_KNOCK := 140.0
const GOLD_BOX := 6               ## 황금 상자: 골드
const SNEEZE_DELAY := 1.3         ## 재채기: "에… 에…" 뒤 앞쪽 부채꼴을 날리고 나는 뒤로 튕긴다
const SNEEZE_RANGE := 70.0
const SNEEZE_ANGLE := 0.8         ## 라디안 (약 ±45°)
const SNEEZE_KNOCK := 280.0
const SNEEZE_SELF := 230.0
## 강화별 [몸 크기 배율, 맞는 크기 배율, 걷기 속도 배율, 받는 넉백 배율]
const BUFF_BODY := {
	Buff.GIANT: [1.35, 1.0, 1.0, GIANT_TAKE],
	Buff.HASTE: [1.0, 1.0, HASTE_SPEED, 1.0],
	Buff.BLOAT: [1.8, 1.6, 0.75, 1.3],    # 비대: 크고 느리고 잘 맞고 잘 밀림 ("좋은 줄 알았는데!")
	Buff.TINY: [0.55, 0.6, 1.2, 1.8],     # 꼬마: 작고 빠르지만 맞으면 멀리 날아감
}
const REVERSE_TIME := 5.0         ## 거꾸로: 조작 반대
const BANANA_TIME := 5.0          ## 바나나: 내 발밑만 빙판처럼
# 그림자 분신: 사방으로 분신이 튀어나와 나를 따라 움직이고, 내가 쏘면 같이 쏜다 (약하게). 맞으면 펑
const CLONE_COUNT := 4
const CLONE_SPREAD := 32.0        ## 나와 분신 사이 거리
const CLONE_TIME := 7.0
const CLONE_POWER := 0.5          ## 분신이 쏜 투사체 데미지·넉백 배율
# 폭탄 돌리기: 머리 위 폭탄이 BOMB_TIME 뒤 터진다. 다른 사람에게 닿으면 넘어간다
const BOMB_TIME := 5.0
const BOMB_PASS_COOLDOWN := 0.6   ## 넘겨받은 뒤 이만큼은 다시 못 넘김 (핑퐁 방지)
const BOMB_RADIUS := 48.0
const BOMB_KNOCK := 270.0         ## 주변 사람 넉백 (가까울수록 셈)
const BOMB_SELF_KNOCK := 330.0    ## 들고 있던 사람은 더 크게 날아간다
const BOMB_DAMAGE := 12.0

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
const ARENA_RADIUS := 170.0       ## 처음엔 넓게 (M18: 150 → 170), 점점 좁아진다
const ARENA_MIN_RADIUS := 55.0
const SHRINK_INTERVAL := 12.0     ## 몇 초마다 줄어드나
const SHRINK_STEP := 18.0         ## 한 번에 줄어드는 반지름
const SHRINK_WARNING := 2.0       ## 줄어들기 몇 초 전부터 가장자리 경고
const SHRINK_SPEED := 24.0        ## 줄어드는 애니메이션 속도 (반지름/초)
const LAVA_DPS := 12.0            ## 용암 위 초당 데미지

# ── 라운드 ────────────────────────────────────────────
const COUNTDOWN_TIME := 3.0
const ROUND_END_TIME := 3.0
const SHOP_TIME := 15.0
const MATCH_END_TIME := 10.0     ## 결과 화면(순위)을 볼 시간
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
const LAVA_MIN_CONTROL := 0.5    ## 용암 위에서는 넉백 중에도 걷기 조작이 이만큼은 남는다 (돌아오기)
const LAVA_PULL_CAP := 0.5       ## 용암 위에서 발판 반대쪽으로 끌리는 힘은 걷는 속도의 이 비율까지만 (블랙홀·중력장에 갇히지 않게)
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


# ── 증강 카드 (상점) ─────────────────────────────────
# 상점에서는 카드 3장이 가로로 나온다 (롤 증강처럼). 카드 = 새 스킬 / 스킬 강화 / 증강.
# 골드로 원하는 만큼 사고, 산 자리엔 새 카드가 뒤집혀 나온다. 새로고침은 상점마다 1번 공짜, 그다음 REROLL_COST.
# 증강은 슬롯을 안 쓰고 한 경기 동안 쌓인다 (같은 증강은 한 번만).
enum Aug {
	TRIPLE, FIRE_BLAST, PIERCE, CHAIN, TWIN_HOMING, BLINK_NOVA, SPIKE_SHIELD, VAMP, HEAVY, SWIFT,
	CRIT_UP, TIME_WARP, FRENZY, LAVA_BOOTS, LAST_STAND, METEOR_CALL, ORBS, PHOENIX, GIANT_START, LUCKY,
	DOPPEL, FART, BANANA_DROP, REVENGE, CURVE_FB, HEX, COIN_RAIN, TRAMPOLINE, SNOWBALL, BALLOON, STOMP, MIRROR, SANTA, FROG_PAL,
	BLACKHOLE, SPLIT_FB, BOOMERANG, STORM_CLOUD, MINE, REWIND, KINGSLAYER, GAMBLER, BERSERK, PHASE_WALK, ICE_FB,
	SHIELD_BURST, DOUBLE_BOX, BOX_MAGNET, UNDERDOG, BLOODLUST, CHAOS_STAFF, RECOIL, EARTHQUAKE, SWAP_SHOT, LAST_WILL, CRIT_RESET,
	Q_BOUNCE, Q_GRAVITY, E_STORM, E_RING, R_SWARM, R_GIANT, F_ULTIMATE, F_CHARGE, B_MULTI, B_JUMP,
}
const OFFER_SIZE := 3
const REROLL_COST := 2
const FREE_REROLLS := 1           ## 상점마다 공짜 새로고침
const TIER_NAMES := ["실버", "골드", "프리즘"]
const TIER_PRICE := [6, 10, 15]
const TIER_WEIGHT := [10, 6, 3]   ## 증강 카드가 나올 비중 (등급별, 증강 하나당)
const CARD_SPELL_WEIGHT := 16      ## 새 스킬 카드 비중 (스킬 하나당)
const CARD_UPGRADE_WEIGHT := 8    ## 강화 카드 비중 (갈래 카드 하나당)
## needs: 이 스킬이 있어야 나온다 (-1 = 아무 때나)
const AUGMENTS := {
	Aug.TRIPLE: {"name": "삼연발 화염구", "desc": "화염구가 부채꼴로 3발\n(양옆은 위력 60%)", "tier": 2, "needs": Spell.FIREBALL},
	Aug.FIRE_BLAST: {"name": "폭발 화염구", "desc": "화염구가 맞거나 사라질 때\n주변에 작은 폭발", "tier": 1, "needs": Spell.FIREBALL},
	Aug.PIERCE: {"name": "관통 화염구", "desc": "화염구가 사람을 뚫고\n계속 날아간다", "tier": 0, "needs": Spell.FIREBALL},
	Aug.CHAIN: {"name": "연쇄 번개", "desc": "번개가 근처 적에게\n한 번 더 튄다 (60%)", "tier": 1, "needs": Spell.LIGHTNING},
	Aug.TWIN_HOMING: {"name": "쌍둥이 유도탄", "desc": "유도탄이 2발씩 나간다", "tier": 1, "needs": Spell.HOMING},
	Aug.BLINK_NOVA: {"name": "착지 충격파", "desc": "점멸로 내린 자리에서\n주변을 밀쳐낸다", "tier": 1, "needs": Spell.BLINK},
	Aug.SPIKE_SHIELD: {"name": "가시 반사막", "desc": "반사막을 켜는 순간\n가까운 적을 튕겨낸다", "tier": 0, "needs": Spell.REFLECT},
	Aug.VAMP: {"name": "흡혈", "desc": "준 피해의 35%만큼\n체력 회복", "tier": 0, "needs": -1},
	Aug.HEAVY: {"name": "무거운 몸", "desc": "받는 넉백 -20%\n(조금 느려짐)", "tier": 0, "needs": -1},
	Aug.SWIFT: {"name": "바람 발걸음", "desc": "이동 속도 +15%", "tier": 0, "needs": -1},
	Aug.CRIT_UP: {"name": "치명타 사냥꾼", "desc": "치명타 확률 +15%", "tier": 1, "needs": -1},
	Aug.TIME_WARP: {"name": "시간 왜곡", "desc": "모든 스킬 쿨다운 -18%", "tier": 1, "needs": -1},
	Aug.FRENZY: {"name": "광란", "desc": "처치하면 체력 25 회복 +\n3초 동안 빨라짐", "tier": 0, "needs": -1},
	Aug.LAVA_BOOTS: {"name": "용암 장화", "desc": "용암 피해 -50%", "tier": 0, "needs": -1},
	Aug.LAST_STAND: {"name": "마지막 발악", "desc": "체력 40% 이하일 때\n내 넉백 +50%", "tier": 1, "needs": -1},
	Aug.METEOR_CALL: {"name": "운석 소환", "desc": "4초마다 가장 가까운 적에게\n운석이 떨어진다", "tier": 2, "needs": -1},
	Aug.ORBS: {"name": "화염 구슬", "desc": "불 구슬 3개가 내 주위를 돌며\n닿은 적을 밀친다", "tier": 2, "needs": -1},
	Aug.PHOENIX: {"name": "불사조 깃털", "desc": "라운드마다 한 번,\n탈락하면 가운데서 부활", "tier": 2, "needs": -1},
	Aug.GIANT_START: {"name": "거인의 시작", "desc": "라운드 시작 5초 동안\n초인 상태", "tier": 0, "needs": -1},
	Aug.LUCKY: {"name": "행운의 손", "desc": "내가 연 상자는\n나쁜 게 안 나온다", "tier": 0, "needs": -1},
	# ── M16 웃긴 증강 ──
	Aug.DOPPEL: {"name": "도플갱어", "desc": "라운드마다 분신 4명과\n같이 시작한다", "tier": 2, "needs": -1},
	Aug.FART: {"name": "방귀 점멸", "desc": "점멸한 자리에 뿡!\n주변을 밀쳐낸다", "tier": 1, "needs": Spell.BLINK},
	Aug.BANANA_DROP: {"name": "바나나 투척", "desc": "4초마다 바나나 껍질을\n떨어뜨린다 (밟으면 미끌)", "tier": 0, "needs": -1},
	Aug.REVENGE: {"name": "복수의 유령", "desc": "탈락하면 유령이 되어\n나를 민 사람을 때린다", "tier": 1, "needs": -1},
	Aug.CURVE_FB: {"name": "휘는 화염구", "desc": "화염구가 적 쪽으로\n살짝 휘어 날아간다", "tier": 1, "needs": Spell.FIREBALL},
	Aug.HEX: {"name": "저주 치명타", "desc": "치명타를 맞은 사람은\n2.5초 조작이 거꾸로", "tier": 0, "needs": -1},
	Aug.COIN_RAIN: {"name": "동전 비", "desc": "맞힐 때마다 1골드\n(라운드마다 최대 8)", "tier": 0, "needs": -1},
	Aug.TRAMPOLINE: {"name": "트램펄린", "desc": "라운드마다 한 번, 용암에\n빠지면 띠용 튕겨 돌아온다", "tier": 1, "needs": -1},
	Aug.SNOWBALL: {"name": "눈덩이 화염구", "desc": "화염구가 멀리 갈수록\n커지고 세진다", "tier": 1, "needs": Spell.FIREBALL},
	Aug.BALLOON: {"name": "풍선", "desc": "체력 35% 이하일 때\n둥실, 받는 넉백 -40%", "tier": 0, "needs": -1},
	Aug.STOMP: {"name": "쿵쿵 발걸음", "desc": "3.5초마다 쿵!\n가까운 적을 밀쳐낸다", "tier": 0, "needs": -1},
	Aug.MIRROR: {"name": "거울 피부", "desc": "날아온 투사체를 25%\n확률로 저절로 튕겨낸다", "tier": 1, "needs": -1},
	Aug.SANTA: {"name": "산타", "desc": "라운드가 시작되면\n내 앞에 신비 상자가 뚝", "tier": 0, "needs": -1},
	Aug.FROG_PAL: {"name": "개구리 친구", "desc": "애완 개구리가 따라다니며\n4초마다 적에게 독을 뱉는다", "tier": 2, "needs": -1},
	# ── M17 유별난 증강 ──
	Aug.BLACKHOLE: {"name": "블랙홀 유도탄", "desc": "유도탄이 맞은 자리에\n2초 블랙홀 (주변을 빨아들임)", "tier": 1, "needs": Spell.HOMING},
	Aug.SPLIT_FB: {"name": "분열 화염구", "desc": "화염구가 맞거나 끝나면\n작은 화염구 4개로 쪼개진다", "tier": 1, "needs": Spell.FIREBALL},
	Aug.BOOMERANG: {"name": "부메랑 화염구", "desc": "화염구가 끝까지 가면\n나에게 되돌아온다 (또 맞힘)", "tier": 1, "needs": Spell.FIREBALL},
	Aug.STORM_CLOUD: {"name": "먹구름", "desc": "5초마다 가까운 적에게\n하늘에서 번개가 꽝", "tier": 1, "needs": -1},
	Aug.MINE: {"name": "지뢰 점멸", "desc": "점멸로 떠난 자리에 지뢰\n(밟으면 펑, 최대 2개)", "tier": 0, "needs": Spell.BLINK},
	Aug.REWIND: {"name": "시간 되감기", "desc": "라운드마다 한 번, 용암에 빠지거나\n체력 20 이하면 2초 전 자리로", "tier": 2, "needs": -1},
	Aug.KINGSLAYER: {"name": "1등 사냥꾼", "desc": "나보다 많이 이긴 1등을\n맞히면 넉백 +40%", "tier": 0, "needs": -1},
	Aug.GAMBLER: {"name": "도박사", "desc": "맞힐 때마다 반반:\n넉백 ×1.8 대박 / ×0.6 쪽박", "tier": 0, "needs": -1},
	Aug.BERSERK: {"name": "광전사", "desc": "체력이 낮을수록 쿨다운이\n빨리 찬다 (최대 -50%)", "tier": 1, "needs": -1},
	Aug.PHASE_WALK: {"name": "유령 걸음", "desc": "점멸 뒤 0.7초 동안\n아무것도 안 닿는다", "tier": 1, "needs": Spell.BLINK},
	Aug.ICE_FB: {"name": "얼음 화염구", "desc": "화염구에 맞은 사람이\n0.6초 얼어붙는다", "tier": 1, "needs": Spell.FIREBALL},
	Aug.SHIELD_BURST: {"name": "반사막 폭발", "desc": "반사막이 끝나는 순간\n주변을 펑 밀쳐낸다", "tier": 0, "needs": Spell.REFLECT},
	Aug.DOUBLE_BOX: {"name": "덤 상자", "desc": "상자를 열면 덤으로\n깜짝 효과가 하나 더", "tier": 1, "needs": -1},
	Aug.BOX_MAGNET: {"name": "보물 사냥꾼", "desc": "상자가 나에게 끌려오고\n멀리서도 열린다", "tier": 0, "needs": -1},
	Aug.UNDERDOG: {"name": "역전의 용사", "desc": "꼴찌일 때 넉백 +25%,\n이동 속도 +12%", "tier": 0, "needs": -1},
	Aug.BLOODLUST: {"name": "피의 갈증", "desc": "이번 라운드에 처치할 때마다\n넉백 +20%씩 (쌓인다)", "tier": 1, "needs": -1},
	Aug.CHAOS_STAFF: {"name": "변덕쟁이 지팡이", "desc": "스킬을 쓸 때마다 35%로\n조준한 곳에 운석이 떨어진다", "tier": 2, "needs": -1},
	Aug.RECOIL: {"name": "반동 화염구", "desc": "화염구가 넉백 +30%,\n대신 나는 뒤로 살짝 튕긴다", "tier": 0, "needs": Spell.FIREBALL},
	Aug.EARTHQUAKE: {"name": "지진", "desc": "라운드 15초에 한 번,\n나 빼고 모두 마구 흔들린다", "tier": 2, "needs": -1},
	Aug.SWAP_SHOT: {"name": "위치 교환탄", "desc": "유도탄에 맞은 사람과\n자리를 바꾼다", "tier": 1, "needs": Spell.HOMING},
	Aug.LAST_WILL: {"name": "자폭", "desc": "탈락하는 순간\n그 자리가 크게 폭발", "tier": 0, "needs": -1},
	Aug.CRIT_RESET: {"name": "치명 연쇄", "desc": "치명타를 내면\n모든 스킬 쿨다운 초기화", "tier": 1, "needs": -1},
	# ── M18 스킬 변신: 키 하나의 스킬이 완전히 다른 스킬로 바뀐다 (키마다 하나만) ──
	Aug.Q_BOUNCE: {"name": "[Q] 튕튕 폭탄", "desc": "화염구 대신 폭탄을 던진다\n세 번 튕긴 뒤 크게 펑!", "tier": 1, "needs": Spell.FIREBALL, "xform": Spell.FIREBALL},
	Aug.Q_GRAVITY: {"name": "[Q] 중력장", "desc": "화염구 대신 구슬을 던져\n큰 중력장으로 빨아들인다", "tier": 1, "needs": Spell.FIREBALL, "xform": Spell.FIREBALL},
	Aug.E_STORM: {"name": "[E] 번개 폭풍", "desc": "번개 대신 조준한 곳에\n번개 3개가 쏟아진다", "tier": 1, "needs": Spell.LIGHTNING, "xform": Spell.LIGHTNING},
	Aug.E_RING: {"name": "[E] 번개 고리", "desc": "번개 대신 내 주위를\n번개 고리로 쾅!", "tier": 0, "needs": Spell.LIGHTNING, "xform": Spell.LIGHTNING},
	Aug.R_SWARM: {"name": "[R] 미사일 떼", "desc": "유도탄 대신 작은 유도\n미사일 5발이 우르르", "tier": 1, "needs": Spell.HOMING, "xform": Spell.HOMING},
	Aug.R_GIANT: {"name": "[R] 거대 유도탄", "desc": "느리지만 엄청 큰\n유도탄 한 발 (넉백 ×1.7)", "tier": 0, "needs": Spell.HOMING, "xform": Spell.HOMING},
	Aug.F_ULTIMATE: {"name": "[F] 극한의 공격", "desc": "반사막 대신 앞으로\n거대한 폭발을 날린다", "tier": 2, "needs": Spell.REFLECT, "xform": Spell.REFLECT},
	Aug.F_CHARGE: {"name": "[F] 몸통 박치기", "desc": "반사막 대신 앞으로 돌진해\n부딪힌 적을 날려 버린다", "tier": 1, "needs": Spell.REFLECT, "xform": Spell.REFLECT},
	Aug.B_MULTI: {"name": "[Space] 연속 순간이동", "desc": "짧은 순간이동을\n아주 자주 쓸 수 있다", "tier": 1, "needs": Spell.BLINK, "xform": Spell.BLINK},
	Aug.B_JUMP: {"name": "[Space] 대도약", "desc": "멀리 뛰어 내려찍는다\n(착지 충격파, 쿨 조금 김)", "tier": 0, "needs": Spell.BLINK, "xform": Spell.BLINK},
}
## 스킬 변신의 쿨다운 배율 (원래 스킬 쿨다운에 곱함)
const XFORM_CD := {
	Aug.Q_BOUNCE: 1.3, Aug.Q_GRAVITY: 1.8, Aug.E_STORM: 1.2, Aug.E_RING: 1.0, Aug.R_SWARM: 1.0, Aug.R_GIANT: 1.2,
	Aug.F_ULTIMATE: 1.0, Aug.F_CHARGE: 0.8, Aug.B_MULTI: 0.25, Aug.B_JUMP: 1.4,
}
const BOUNCE_SPEED := 140.0       ## 튕튕 폭탄
const BOUNCE_LIFE := 1.5
const BOUNCE_RADIUS := 52.0
const BOUNCE_KNOCK := 270.0
const BOUNCE_DAMAGE := 10.0
const GRAVITY_SPEED := 130.0      ## 중력장 구슬
const GRAVITY_LIFE := 1.0
const GRAVITY_TIME := 2.6
const GRAVITY_RANGE := 85.0
const GRAVITY_PULL := 140.0
const ESTORM_COUNT := 3           ## 번개 폭풍
const ESTORM_SPREAD := 26.0
const ESTORM_WARN := 0.55
const ERING_RADIUS := 58.0        ## 번개 고리
const ERING_KNOCK := 240.0
const ERING_DAMAGE := 6.0
const SWARM_COUNT := 5            ## 미사일 떼
const SWARM_POWER := 0.35
const SWARM_SPREAD := 1.0         ## 라디안 (양옆 ±1)
const RGIANT_RADIUS := 2.5        ## 거대 유도탄 배율
const RGIANT_POWER := 1.7
const RGIANT_SPEED := 0.7
const ULT_RANGE := 95.0           ## 극한의 공격
const ULT_ANGLE := 0.62           ## 라디안 (약 ±35°)
const ULT_KNOCK := 320.0
const ULT_DAMAGE := 12.0
const CHARGE_SPEED := 420.0       ## 몸통 박치기 (넉백 속도로 돌진)
const CHARGE_TIME := 0.35
const CHARGE_KNOCK := 280.0
const CHARGE_DAMAGE := 6.0
const BMULTI_RANGE := 0.55        ## 연속 순간이동 거리 배율
const BJUMP_RANGE := 1.6          ## 대도약 거리 배율
const BJUMP_RADIUS := 48.0
const BJUMP_KNOCK := 240.0
const BLACKHOLE_TIME := 2.0
const BLACKHOLE_RANGE := 55.0
const BLACKHOLE_PULL := 125.0
const SPLIT_POWER := 0.5
const SPLIT_LIFE := 0.6
const STORM_INTERVAL := 5.0
const STORM_RANGE := 160.0
const STORM_KNOCK := 170.0
const STORM_DAMAGE := 4.0
const MINE_MAX := 2
const MINE_LIFE := 12.0
const MINE_ARM := 0.5             ## 놓고 이만큼은 안 터진다
const MINE_RADIUS := 36.0
const MINE_KNOCK := 220.0
const MINE_DAMAGE := 5.0
const REWIND_SECONDS := 2.0
const REWIND_HP := 20.0
const KINGSLAYER_KNOCK := 1.4
const GAMBLER_WIN := 1.8
const GAMBLER_LOSE := 0.6
const BERSERK_MAX := 0.5          ## 체력 0에 가까울수록 쿨다운 최대 -50%
const PHASE_TIME := 0.7
const ICE_FB_TIME := 0.6
const SHIELD_BURST_RADIUS := 40.0
const SHIELD_BURST_KNOCK := 200.0
const BOX_MAGNET_RANGE := 90.0
const BOX_MAGNET_SPEED := 45.0
const BOX_MAGNET_PICK := 2.5      ## 줍는 거리 배율
const UNDERDOG_KNOCK := 1.25
const UNDERDOG_SPEED := 1.12
const BLOODLUST_STEP := 0.2
const CHAOS_CHANCE := 0.35
const RECOIL_KNOCK := 90.0
const RECOIL_POWER := 1.3
const EARTHQUAKE_AT := 15.0
const EARTHQUAKE_KNOCK := 230.0
const LAST_WILL_RADIUS := 50.0
const LAST_WILL_KNOCK := 240.0
const DOPPEL_TIME := 6.0
const FART_RADIUS := 34.0
const FART_KNOCK := 170.0
const FART_DAMAGE := 3.0
const BANANA_DROP_INTERVAL := 4.0
const BANANA_PEEL_LIFE := 10.0
const BANANA_PEEL_MAX := 3        ## 한 사람이 깔아 둘 수 있는 껍질 수
const BANANA_SLIP_TIME := 2.5
const REVENGE_KNOCK := 280.0
const REVENGE_DAMAGE := 6.0
const CURVE_TURN := 0.8           ## 휘는 화염구 회전 속도 (라디안/초, 유도탄은 2.4)
const HEX_TIME := 2.5
const COIN_RAIN_MAX := 8
const TRAMPOLINE_KNOCK := 330.0
const SNOWBALL_GROW := 1.0        ## 끝까지 날아가면 크기 +100%
const SNOWBALL_POWER := 0.6       ## 끝까지 날아가면 넉백 +60%
const BALLOON_HP := 0.35
const BALLOON_TAKE := 0.6
const STOMP_INTERVAL := 3.5
const STOMP_RADIUS := 28.0
const STOMP_KNOCK := 120.0
const MIRROR_CHANCE := 0.25
const FROG_PAL_INTERVAL := 4.0
const FROG_PAL_RANGE := 220.0
const FROG_PAL_KNOCK := 200.0
const FROG_PAL_DAMAGE := 5.0
const TRIPLE_ANGLE := 0.26        ## 양옆 화염구 각도 (라디안, 약 15°)
const TRIPLE_SIDE_POWER := 0.6
const FIRE_BLAST_RADIUS := 34.0
const FIRE_BLAST_KNOCK := 180.0
const FIRE_BLAST_DAMAGE := 5.0
const PIERCE_POWER := 0.8         ## 한 명 뚫을 때마다 위력 배율
const CHAIN_RANGE := 80.0
const CHAIN_POWER := 0.6
const TWIN_HOMING_ANGLE := 0.5
const BLINK_NOVA_RADIUS := 40.0
const BLINK_NOVA_KNOCK := 210.0
const BLINK_NOVA_DAMAGE := 4.0
const SPIKE_RADIUS := 30.0
const SPIKE_KNOCK := 160.0
const VAMP_RATIO := 0.35
const HEAVY_TAKE := 0.8
const HEAVY_SPEED := 0.94
const SWIFT_SPEED := 1.15
const CRIT_UP := 0.15
const TIME_WARP_CD := 0.82
const FRENZY_HEAL := 25.0
const FRENZY_TIME := 3.0
const FRENZY_SPEED := 1.3
const LAVA_BOOTS_MULT := 0.5
const LAST_STAND_HP := 0.4
const LAST_STAND_KNOCK := 1.5
const METEOR_CALL_INTERVAL := 4.0
const ORB_COUNT := 3
const ORB_DISTANCE := 30.0        ## 나와 구슬 사이
const ORB_SPEED := 3.4            ## 회전 속도 (라디안/초)
const ORB_RADIUS := 6.0
const ORB_KNOCK := 220.0
const ORB_DAMAGE := 3.0
const ORB_HIT_COOLDOWN := 0.7     ## 같은 사람을 다시 치기까지
const PHOENIX_HP := 20.0
const GIANT_START_TIME := 5.0

# ── 연출용 규칙 (도파민) ──
const MULTI_KILL_WINDOW := 4.0    ## 이 시간 안에 또 처치하면 더블·트리플 킬

# ── 직업 (M13) ───────────────────────────────────────
# 메뉴·대기실에서 고른다. 테스트용으로 처음부터 전부 열려 있다 (해금은 나중에).
# 직업마다: 시작 스킬, 최대 체력, 걷기 속도 배율, 받는 넉백 배율, 기본 증강(상점에 안 나옴),
# 스킬 쿨다운 배율(-1 = 모든 스킬), 시작·라운드 보너스 골드, 상점 무료 새로고침 수
enum Job { APPRENTICE, PYRO, STORM, GUARD, ROGUE, ALCHEMIST, HUNTER }
const JOBS := {
	Job.APPRENTICE: {"name": "견습 마법사", "desc": "모든 쿨다운 -10% · 시작 골드 +6 · 새로고침 무료 3번",
		"spells": [Spell.FIREBALL, Spell.BLINK], "hp": 100.0, "speed": 1.0, "take": 1.0, "augs": [], "cd": {-1: 0.9},
		"gold": 6, "round_gold": 0, "rerolls": 3, "color": Color("#c9d3e0")},
	Job.PYRO: {"name": "화염술사", "desc": "폭발·관통 화염구, 화염구 쿨 -20%",
		"spells": [Spell.FIREBALL, Spell.BLINK], "hp": 100.0, "speed": 1.0, "take": 1.0, "augs": [Aug.FIRE_BLAST, Aug.PIERCE], "cd": {Spell.FIREBALL: 0.8},
		"gold": 0, "round_gold": 0, "rerolls": 1, "color": Color("#ff7a1a")},
	Job.STORM: {"name": "번개술사", "desc": "번개를 들고 시작 · 연쇄 번개 · 체력 80, 받는 넉백 +10%",
		"spells": [Spell.FIREBALL, Spell.BLINK, Spell.LIGHTNING], "hp": 80.0, "speed": 1.0, "take": 1.1, "augs": [Aug.CHAIN], "cd": {},
		"gold": 0, "round_gold": 0, "rerolls": 1, "color": Color("#ffe14d")},
	Job.GUARD: {"name": "수호 기사", "desc": "반사막을 들고 시작 · 가시 반사막 · 느림",
		"spells": [Spell.FIREBALL, Spell.BLINK, Spell.REFLECT], "hp": 100.0, "speed": 0.9, "take": 1.0, "augs": [Aug.SPIKE_SHIELD], "cd": {},
		"gold": 0, "round_gold": 0, "rerolls": 1, "color": Color("#59c8ff")},
	Job.ROGUE: {"name": "그림자 도적", "desc": "빠름 · 점멸 쿨 -45% · 착지 충격파",
		"spells": [Spell.FIREBALL, Spell.BLINK], "hp": 100.0, "speed": 1.12, "take": 1.0, "augs": [Aug.BLINK_NOVA], "cd": {Spell.BLINK: 0.55},
		"gold": 0, "round_gold": 0, "rerolls": 1, "color": Color("#9b6bff")},
	Job.ALCHEMIST: {"name": "연금술사", "desc": "행운의 손 · 시작 골드 +8, 라운드마다 +3G · 체력 95",
		"spells": [Spell.FIREBALL, Spell.BLINK], "hp": 95.0, "speed": 1.0, "take": 1.0, "augs": [Aug.LUCKY], "cd": {},
		"gold": 8, "round_gold": 3, "rerolls": 1, "color": Color("#5ddf6a")},
	Job.HUNTER: {"name": "사냥꾼", "desc": "유도탄을 들고 시작 · 치명타 +15% · 체력 90",
		"spells": [Spell.FIREBALL, Spell.BLINK, Spell.HOMING], "hp": 90.0, "speed": 1.03, "take": 1.0, "augs": [Aug.CRIT_UP], "cd": {},
		"gold": 0, "round_gold": 0, "rerolls": 1, "color": Color("#c77dff")},
}


static func job(j: int) -> Dictionary:
	return JOBS.get(j, JOBS[Job.APPRENTICE])
