# Spell Arena

줄어드는 용암 아레나에서 마법사들이 스킬로 서로를 밀쳐 떨어뜨리는 2~6인 실시간 온라인 대전.
3D를 도트처럼 렌더링하는 그래픽, PC + 모바일 지원. 레포: https://github.com/Fine-Tuner/spell-arena (공개)

## 가장 먼저 읽을 것 (SSOT)
- **[docs/checklist.md](docs/checklist.md)** — 진행 상황, 현재 작업, 결정 필요/결정 로그. **작업 시작 전에 항상 확인**
- **[docs/spec.md](docs/spec.md)** — 게임 규칙·조작·그래픽 스펙

## 작업 방식
1. checklist의 "현재 작업" 항목 하나를 구현한다
2. 테스트 (아래 "테스트") — 통과해야 다음으로
3. checklist에 체크 + 작업 로그 한 줄 + "현재 작업" 갱신. 스펙이 바뀌었으면 spec.md도 갱신
4. 항목 단위로 커밋 & push (커밋 메시지는 한국어, `M1-3 넉백 물리` 처럼 항목 ID로 시작)
- 유저는 프론트엔드 6년차, 게임 개발은 처음 → 보고할 때 "왜 이렇게 했는지"를 짧게 설명
- 유저 결정이 필요한 건 멈추지 말고 기본값으로 진행한 뒤 checklist "결정 필요"에 적는다

## 기술 결정
| 항목 | 결정 |
|---|---|
| 엔진 | Godot 4.7, GDScript (타입 명시, 탭 들여쓰기) |
| 해상도 | 640×360 기준, `canvas_items` + integer scale, Nearest 필터 |
| 그래픽 | 3D를 640×360 SubViewport에 렌더링 → 도트처럼. 고정 직교 카메라, 툰 셰이딩, inverted hull 외곽선 |
| 렌더러 | Compatibility (PC·모바일·웹 호환) |
| 로직 좌표 | 시뮬레이션은 2D(x, y). 3D 화면에서는 (x, 0, y) |
| 네트워크 | 호스트 권한. 입력 → 호스트 60Hz 시뮬 → 30Hz 스냅샷 → 클라이언트 보간 |
| 전송 계층 | 온라인: WebRTC 직접 연결 (`src/autoload/online.gd`) + Cloudflare 무료 로비(`server/lobby`, 연결 소개만). 혼자 연습: OfflineMultiplayerPeer. ENet(IP 직접)은 개발·헤드리스 테스트용으로 유지 |

## 네트워크 규칙
- 판정은 호스트만 한다. 클라이언트는 입력을 보내고 그리기만 한다
- 클라이언트는 게임 씬 로딩 후 `_client_ready` RPC → 호스트는 그 뒤에만 RPC 전송 (없는 노드로 RPC 오류 방지)
- 입력은 "이벤트"가 아니라 "상태"로 보낸다 (우클릭 = `target_seq` 증가, 스킬 = `cast_seq` 증가) → 유실돼도 복구
- RPC 채널: 0 = reliable(명단·이벤트), 1 = 입력, 2 = 스냅샷
- 클라이언트는 자기 캐릭터 이동만 예측한다 (`own_predictor.gd`): 입력 seq ↔ 스냅샷 is/kv로 되감기+재적용. 이동 규칙을 바꾸면 PlayerState.step_movement 하나만 고치면 양쪽에 같이 적용된다

## 테스트
- 로비 서버: `cd server/lobby && npx wrangler dev --port 8787` 후 `node test/lobby_test.mjs`
- 온라인 2인(로컬 로비): `godot --headless --path . -- --lobby=ws://127.0.0.1:8787/ws --online-host --bot --test-seconds=10` & 다른 창에서 `--online-quick --bot`
- 로직 테스트: `godot --headless --path . -s tests/run_tests.gd` (새 class_name 파일을 만들었으면 먼저 `godot --headless --path . --import`)
- 밸런스 QA: `godot --headless --path . -s tools/balance_qa.gd -- --matches=200 --players=4` → 증강별 승률, 맵별 라운드 길이·탈락 원인 (200경기 약 3분)
- 고속 봇 경기: `godot --headless --fixed-fps 60 --path . -- --host --bot --bots=3 --autostart --log-events --test-seconds=600` → 10분을 몇 초에 시뮬레이션
- 2인 네트워크 테스트 (스크립트 오류 + 동기화):
  ```
  godot --headless --path . -- --host --bot --test-seconds=5 &
  godot --headless --path . -- --join=127.0.0.1 --bot --test-seconds=4
  ```
- 혼자 테스트: `godot --path . -- --host --bots=3 --autostart` (봇 3명과 바로 경기). 헤드리스로 돌리려면 `--headless --bot --test-seconds=20` 추가
- 개발용 옵션 전체: `src/dev_args.gd` 맨 위 주석
- 폰 QA(웹 빌드 필요): `node tools/web_qa/qa.mjs 폴더 [--portrait]`(이동·조준 오차 수치), `node tools/web_qa/ux_tour.mjs 폴더 [--orient=both] [--long]`(진짜 탭으로 화면별 스크린샷). PC에서 폰 배치 보기: `--mobile` + `--resolution 780x1688`(세로)/`1688x780`(가로)
- 화면 확인: `tools/screenshot.sh 저장경로.png [지연초] [호스트 추가 인자]` → 창을 띄워 PNG 저장 (맥이 깨어 있어야 함)
- 캐릭터 움직임 녹화: `tools/capture_motion.sh 저장폴더 [--demo-client]` → `--motion-demo` 대본(걷기·돌기·시전·점멸·피격)을 Movie Maker로 녹화해 확대 GIF·구간별 밀착 인화지·떨림 수치(metrics.txt) 생성. 고치기 전/후 비교용
- 에디터에서 2명: 디버그 → 실행 인스턴스 사용자 지정 → 다중 인스턴스 2개 → 실행. 한쪽 "방 만들기", 다른 쪽 "참가"
- 같은 와이파이의 다른 기기: 호스트 HUD의 "내 IP"로 참가 (방화벽 UDP 24680 허용)

## 수치
- 모든 게임 수치는 `src/game/tuning.gd`에만 둔다
- 보이는 것(색·스킬 순서·폰트·아이콘 그리기)은 `src/game/look.gd`

## 에셋 · 빌드
- 효과음: `python3 tools/gen_sfx.py` → `assets/sfx/*.wav` (코드로 합성, 수치 바꿔서 재생성. 새 소리는 맨 뒤에 추가 — 난수 순서가 바뀌면 기존 소리도 바뀐다)
- 배경음악: `python3 tools/gen_bgm.py` → `assets/bgm/*.ogg` (칩튠 6곡, ffmpeg 필요). 재생은 `src/autoload/bgm.gd`
- 이펙트 시트: pixelfx(MIT)로 뽑은 `assets/fx/*.png` (정보는 world_overlay.gd SHEETS)
- 폰트: 갈무리(OFL) 11/9/11-Bold. 픽셀 폰트라 import 설정에서 안티앨리어싱 끔. 11·9 또는 정수배 크기로만
- 빌드: `godot --headless --path . --export-release "Windows Desktop" build/windows/SpellArena.exe` / `"macOS" build/macos/SpellArena.zip`
  (내보내기 템플릿 4.7.2는 ~/Library/Application Support/Godot/export_templates/4.7.2.stable 에 설치됨)
- 배포: GitHub Release `v0.1.0-proto`에 zip 업로드 (`gh release upload ... --clobber`)
- 웹 배포: `tools/deploy_web.sh` → https://fine-tuner.github.io/spell-arena/ (gh-pages 브랜치)
- 로비 서버 배포: `cd server/lobby && npx wrangler deploy` → https://spell-arena-lobby.fine-tuner.workers.dev (유저 Cloudflare 계정, 무료 플랜)

## 구조 (주요 파일)
- `src/game/sim.gd` 규칙 전부 (호스트 전용) · `game.gd` 네트워크·흐름 · `snapshot_buffer.gd` 보간
- `src/game/view_3d/` 3D 도트 화면 (world_view_3d, wizard_model, arena_3d, fx_3d, world_overlay, 셰이더들)
- `src/ui/` 메뉴·HUD·상점·터치 조작·게임 중 메뉴
- `src/autoload/` Controls(키) · Net(연결) · Settings(전체화면·음량) · Sfx(효과음) · Bgm(배경음악) · LanDiscovery(방 찾기)
- `src/game/bot_brain.gd` 봇 AI (연습용 봇과 --bot 테스트가 공유)
