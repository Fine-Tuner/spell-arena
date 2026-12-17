#!/usr/bin/env bash
# 온라인 경기 중 한쪽이 "진짜로" 나가면(앱 종료) 남은 쪽이 얼마나 빨리 정리하는지 잰다 (로컬 로비 필요, 포트 8790)
# 사용법: tools/online_quit_test.sh [guest|host] [나가는 시각(초)=25] [로비=ws://127.0.0.1:8790/ws]
set -u
cd "$(dirname "$0")/.."
WHO=${1:-guest}; AT=${2:-25}; L=${3:-ws://127.0.0.1:8790/ws}
LOG=$(mktemp -d)
HOST_T=60; GUEST_T=57
[ "$WHO" = host ] && HOST_T=$AT || GUEST_T=$AT
godot --headless --path . -- --lobby=$L --online-host --bot --autostart --log-events --net-log --name=Host --test-seconds=$HOST_T > "$LOG/host.log" 2>&1 &
sleep 3
godot --headless --path . -- --lobby=$L --online-quick --bot --net-log --name=Guest --test-seconds=$GUEST_T > "$LOG/guest.log" 2>&1
wait
if [ "$WHO" = guest ]; then
	T=$(grep -o 'EVENT t=[0-9]*\] { "type": "match_abort"' "$LOG/host.log" | head -1 | grep -o '[0-9]*' | head -1)
	echo "참가자가 ${AT}초(방장 시계 약 $((AT + 3))초)에 나감 → 방장이 경기 정리: $(( ${T:-0} / 60 ))초"
	grep -E "NET" "$LOG/host.log" | head -3
else
	N=$(grep -c '\[TEST client\]' "$LOG/guest.log")
	echo "방장이 ${AT}초에 나감 → 참가자는 게임 화면에 ${N}초 있다가 나감 (참가자 시계 기준, 방장보다 3초 늦게 시작)"
	grep -E "NET" "$LOG/guest.log" | tail -2
fi
rm -rf "$LOG"
