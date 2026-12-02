#!/usr/bin/env bash
# 2인 네트워크 헤드리스 테스트: 호스트와 클라이언트를 동시에 띄우고 1초마다 상태를 출력한다.
# 사용법: tools/net_test.sh [초=5] [호스트에 추가로 넘길 인자...]
#   예) tools/net_test.sh 8 --autostart
set -u
cd "$(dirname "$0")/.."
SECS=${1:-5}
shift || true
LOG=$(mktemp -d)

godot --headless --path . -- --host --bot --name=Host --test-seconds="$SECS" "$@" > "$LOG/host.log" 2>&1 &
HOST_PID=$!
godot --headless --path . -- --join=127.0.0.1 --bot --name=Client --test-seconds="$((SECS - 1))" > "$LOG/client.log" 2>&1
wait $HOST_PID

for role in host client; do
	echo "===== ${role} ====="
	grep -E "TEST|ERROR|WARNING|FAIL" "$LOG/$role.log" || echo "(출력 없음)"
done
rm -rf "$LOG"
