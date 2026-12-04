# Spell Arena

줄어드는 용암 아레나에서 마법사들이 스킬로 서로를 밀쳐 떨어뜨리는 2~6인 실시간 온라인 대전.
3D를 저해상도로 렌더링해서 도트처럼 보이게 만든 그래픽. PC와 모바일 지원(예정).

![게임 화면](docs/images/gameplay.png)

> 개발 중인 프로토타입입니다. 진행 상황은 [docs/checklist.md](docs/checklist.md), 게임 규칙은 [docs/spec.md](docs/spec.md).

## 플레이하기

**브라우저에서 바로: https://fine-tuner.github.io/spell-arena/** (PC·아이폰·안드로이드)

또는 [Releases](../../releases)에서 내 컴퓨터에 맞는 앱을 받으세요.

- **Windows**: `SpellArena-windows.zip` 압축을 풀고 `SpellArena.exe` 실행
  - "Windows의 PC 보호" 창이 뜨면 **추가 정보 → 실행** (서명하지 않은 개발 버전이라서)
  - 방을 만들 때 방화벽 창이 뜨면 **허용**
- **macOS**: `SpellArena-macos.zip` 압축을 풀고 앱을 **우클릭 → 열기** (처음 한 번만)

### 같이 하기 (같은 와이파이)
1. 한 명이 **방 만들기**
2. 다른 사람의 메뉴에 **"OO의 방 참가"** 버튼이 자동으로 뜹니다 → 누르면 끝
   - 안 뜨면: 호스트 화면 왼쪽 위의 "내 IP"를 입력하고 **참가**
3. 혼자라면 대기실에서 **봇 추가**로 연습 상대를 넣을 수 있어요
4. 2명 이상이면 호스트가 **경기 시작** (Enter)

## 조작
| | PC | 모바일 |
|---|---|---|
| 이동 | 우클릭 또는 WASD | 화면 왼쪽 터치 (조이스틱) |
| 조준 | 마우스 커서 | 스킬 버튼을 누른 채 끌기 (탭하면 자동 조준) |
| 화염구 / 번개 / 유도탄 / 반사막 / 점멸 | Q / E / R / F / Space | 오른쪽 아래 버튼 |

## 규칙 요약
- 맞으면 **밀려난다**. 발판 밖 용암 위에 있으면 체력이 줄어든다
- 아레나는 12초마다 줄어든다. 마지막까지 살아남으면 라운드 승리, **3승**하면 우승
- 체력이 낮을수록 더 멀리 날아간다
- 라운드 사이 **상점**에서 골드로 스킬을 사고 강화한다

![메뉴](docs/images/menu.png)

## 개발
- 엔진: [Godot 4.7](https://godotengine.org) (GDScript)
- 에디터에서 열기: Godot 실행 → 가져오기 → 이 폴더의 `project.godot`
- 로직 테스트: `godot --headless --path . -s tests/run_tests.gd`
- 혼자 테스트: `godot --path . -- --host --bots=3 --autostart`
- 2인 네트워크 테스트: `tools/net_test.sh`
- 개발용 옵션 전체: `src/dev_args.gd`

## 사용한 것
- 폰트: [갈무리(Galmuri)](https://github.com/quiple/galmuri) — SIL Open Font License 1.1 (`assets/fonts/Galmuri-OFL.txt`)
- 그 밖의 그래픽은 전부 코드로 만든 도형·셰이더입니다
