#!/usr/bin/env bash
# 실제 창을 띄워 게임 화면을 PNG로 저장한다 (호스트는 창, 클라이언트는 헤드리스 봇).
# 사용법: tools/screenshot.sh 저장경로.png [지연초=3] [호스트에 추가로 넘길 인자...]
#   예) tools/screenshot.sh /tmp/shot.png 4 --autostart
set -u
cd "$(dirname "$0")/.."
OUT=${1:?저장 경로를 지정하세요}
DELAY=${2:-3}
shift; shift || true
LOG=$(mktemp -d)

godot --path . -- --host --bot --name=Host --screenshot="$OUT" --shot-delay="$DELAY" --test-seconds="$((DELAY + 1))" "$@" > "$LOG/host.log" 2>&1 &
HOST_PID=$!
godot --headless --path . -- --join=127.0.0.1 --bot --name=Client --test-seconds="$((DELAY + 1))" > "$LOG/client.log" 2>&1
wait $HOST_PID
grep -hE "SHOT|ERROR|TEST" "$LOG/host.log" "$LOG/client.log"
rm -rf "$LOG"
