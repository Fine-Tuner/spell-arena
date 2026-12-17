# assets/fx

pixelfx(https://github.com/patch-gg/pixelfx, MIT, © 2026 Patch, Hugo Duprez)로 만든 스프라이트 시트. 라이선스: LICENSE-pixelfx.txt
- clone_poof: spawn/poof, 보라색으로 바꿈 (그림자 분신 생김·펑)
- dud_poof: spawn/poof, 회색 (꽝)
- bomb_pow: explosions/cartoon-pow (폭탄 터짐)
- pickup_burst: pickups/collect-burst, 흰·금색 (상자 줍기, 게임에서 강화 색으로 물들임)
- confused: status/confused, 캐릭터 없이 (거꾸로)
- cursed: status/cursed, 캐릭터 없이 (비대 저주)
- sleep·charmed·frozen: status/sleep·charmed·frozen (수면 가스·사랑의 묘약·얼음땡)
- ghost: critters/ghost (유령화) / tornado: nature/tornado (회오리 소환) / confetti: ui/confetti (파티 폭죽)
- pet_frog: critters/frog (개구리 친구 증강) / exclaim: ui/exclamation (재채기 직전) / fart_poof: spawn/poof 초록 (방귀 점멸)
만들기: pixelfx 폴더에서 `node tools/render.mjs <id> --sheet --no-actor --opts '<팔레트>'` → png 복사, json은 frames·fps·loop·w·h·columns·pivot 만 남김
