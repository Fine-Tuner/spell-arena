class_name Tuning
## 게임 수치는 전부 여기에 모은다. "손맛" 조정은 이 파일에서.

# ── 네트워크 ──────────────────────────────────────────
const MAX_PLAYERS := 6
const TICK_RATE := 60             ## 호스트 시뮬레이션 횟수/초 (Project Settings의 physics ticks와 같아야 함)
const SNAPSHOT_EVERY_TICKS := 2   ## 2틱마다 상태 전송 → 초당 30회
const INTERP_DELAY_TICKS := 4     ## 클라이언트는 4틱(≈67ms) 과거를 그린다. 인터넷에서 뚝뚝 끊기면 늘린다

# ── 월드 ──────────────────────────────────────────────
const WORLD_SIZE := Vector2(640, 360)
const ARENA_CENTER := Vector2(320, 180)
const ARENA_RADIUS := 150.0

# ── 플레이어 ──────────────────────────────────────────
const PLAYER_SPEED := 90.0        ## 픽셀/초
const PLAYER_RADIUS := 7.0        ## 임시 네모의 반 크기
