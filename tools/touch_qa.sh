#!/usr/bin/env bash
# 모바일 조작 QA: 창을 띄운 쪽(--mobile)에 가짜 터치를 넣어 이동·조준·떨림을 잰다. 상대는 가만히 있는 헤드리스 참가자.
# 사용법: tools/touch_qa.sh [host|client] [추가 인자...]
#   host   = 폰이 방장(혼자 연습과 같은 경로) / client = 폰이 참가자(온라인 대전, 예측 경로)
set -u
cd "$(dirname "$0")/.."
ROLE=${1:-host}
shift || true
LOG=$(mktemp -d)
if [ "$ROLE" = host ]; then
	godot --resolution 1560x720 --path . -- --host --autostart --mobile --touch-qa --name=Phone "$@" > "$LOG/a.log" 2>&1 &
	A=$!
	sleep 2
	godot --headless --path . -- --join=127.0.0.1 --name=Idle --test-seconds=240 > "$LOG/b.log" 2>&1 &
	B=$!
	wait $A
	kill $B 2>/dev/null
	OUT="$LOG/a.log"
else
	godot --headless --path . -- --host --autostart --name=Idle --test-seconds=240 > "$LOG/b.log" 2>&1 &
	B=$!
	sleep 2
	godot --resolution 1560x720 --path . -- --join=127.0.0.1 --mobile --touch-qa --name=Phone "$@" > "$LOG/a.log" 2>&1
	kill $B 2>/dev/null
	OUT="$LOG/a.log"
fi
grep -hE "\[QA|ERROR|SCRIPT" "$OUT"
rm -rf "$LOG"
