#!/usr/bin/env bash
# 캐릭터 움직임 녹화: --motion-demo 대본을 Movie Maker(60fps 고정)로 PNG 프레임으로 저장한 뒤
#   1) wide.gif          — 무대 전체를 고정 크기로 자른 GIF (이동 경로가 보인다)
#   2) follow.gif        — 캐릭터를 따라가며 3배 확대한 GIF (몸 동작이 잘 보인다)
#   3) sheet_<구간>.png  — 구간별(걷기·돌기·시전·점멸·피격) 밀착 인화지 (2프레임마다 한 칸)
#   4) wide_sheet.png    — ffmpeg tile로 만든 전체 밀착 인화지
#   5) metrics.txt       — 프레임별 화면 이동량·가속도(튐)·회전 속도 통계 (떨림·끊김 수치)
# 사용법: tools/capture_motion.sh 저장폴더 [추가 인자...]
#   예) tools/capture_motion.sh /tmp/motion/before
#       tools/capture_motion.sh /tmp/motion/client --demo-client
# 창을 띄우므로 맥이 깨어 있어야 한다. 필요: godot, ffmpeg, python3 + Pillow
set -euo pipefail
cd "$(dirname "$0")/.."
OUT=${1:?저장 폴더를 지정하세요}
shift || true
FFMPEG=${FFMPEG:-ffmpeg}
command -v "$FFMPEG" > /dev/null || FFMPEG=/opt/homebrew/bin/ffmpeg

rm -rf "$OUT/frames"
mkdir -p "$OUT/frames"
# caffeinate·always-on-top: 녹화 중 화면이 꺼지거나 창이 (다른 창에) 가려지면 그리기가 멈춰 같은 프레임만 저장된다
KEEP_AWAKE=$(command -v caffeinate > /dev/null && echo "caffeinate -d" || echo "")
$KEEP_AWAKE godot --path . --always-on-top --resolution 1280x720 --fixed-fps 60 --write-movie "$OUT/frames/f.png" -- --motion-demo "$@" > "$OUT/run.log" 2>&1 || true
grep -E "ERROR|SCRIPT" "$OUT/run.log" || true
grep "^\[MOTION\]" "$OUT/run.log" > "$OUT/trace.txt"
echo "프레임 $(ls "$OUT/frames" | grep -c png)장, 기록 $(wc -l < "$OUT/trace.txt")줄"

python3 tools/motion_sheets.py "$OUT"

# 무대 전체 GIF (640×360에서 대본이 움직이는 영역 x 120~420, y 100~250. 프레임은 2배 크기라 좌표도 2배)
CROP="crop=600:300:240:200"
"$FFMPEG" -loglevel error -y -framerate 60 -i "$OUT/frames/f%08d.png" \
	-vf "$CROP,fps=30,split[a][b];[a]palettegen=max_colors=64[p];[b][p]paletteuse=dither=none" "$OUT/wide.gif"
"$FFMPEG" -loglevel error -y -framerate 60 -i "$OUT/frames/f%08d.png" \
	-vf "$CROP,select='not(mod(n\,8))',scale=300:150:flags=neighbor,tile=6x14" -frames:v 1 "$OUT/wide_sheet.png"
echo "완료: $OUT"
