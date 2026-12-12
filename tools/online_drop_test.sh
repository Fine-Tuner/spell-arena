#!/usr/bin/env bash
# 온라인 2인 경기 중 로비 연결만 끊겨도 게임이 계속되는지 확인 (로컬 로비 필요: cd server/lobby && npx wrangler dev --port 8790)
# 사용법: tools/online_drop_test.sh [guest|host] [끊는 시각(초)=20] [로비=ws://127.0.0.1:8790/ws]
set -u
cd "$(dirname "$0")/.."
WHO=${1:-guest}; AT=${2:-20}; L=${3:-ws://127.0.0.1:8790/ws}
LOG=$(mktemp -d)
HOST_DROP=""; GUEST_DROP=""
[ "$WHO" = host ] && HOST_DROP="--drop-lobby-after=$AT" || GUEST_DROP="--drop-lobby-after=$AT"
godot --headless --path . -- --lobby=$L --online-host --bot --autostart --log-events --net-log --name=Host --test-seconds=50 $HOST_DROP > "$LOG/host.log" 2>&1 &
sleep 3
godot --headless --path . -- --lobby=$L --online-quick --bot --net-log --name=Guest --test-seconds=45 $GUEST_DROP > "$LOG/guest.log" 2>&1
wait
echo "== 방장"; grep -E "NET|match_abort|나왔|끊어|닫았" "$LOG/host.log" | head
echo "== 참가자"; grep -E "NET|나왔|끊어|닫았" "$LOG/guest.log" | head
# 판정: 방장 쪽 첫 match_abort(경기 중단)가 참가자 테스트가 끝나기(약 45초+3초) 전에 나오면 튕긴 것. 참가자가 다시 들어간(joined 2번) 것도 튕긴 것
ABORT_TICK=$(grep -o 'EVENT t=[0-9]*\] { "type": "match_abort"' "$LOG/host.log" | head -1 | grep -o '[0-9]*' | head -1)
JOINS=$(grep -c "joined " "$LOG/guest.log")
ABORT_SEC=$(( ${ABORT_TICK:-99999} / 60 ))
if [ "$ABORT_SEC" -ge 44 ] && [ "$JOINS" -eq 1 ]; then
	echo "PASS: 경기 끝까지 유지 (경기 중단 ${ABORT_SEC}초 = 참가자 테스트 종료, 참가 ${JOINS}번)"
else
	echo "FAIL: 경기 중 튕김 (경기 중단 ${ABORT_SEC}초, 참가 ${JOINS}번)"
fi
rm -rf "$LOG"
