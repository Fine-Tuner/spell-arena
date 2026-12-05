#!/usr/bin/env python3
"""capture_motion.sh가 녹화한 프레임 + [MOTION] 기록으로 확대 GIF·밀착 인화지·떨림 수치를 만든다.

사용법: python3 tools/motion_sheets.py 폴더   (폴더 안에 frames/f00000000.png..., trace.txt)

trace.txt 한 줄: [MOTION] 프레임 구간 발x 발y 머리x 머리y 구슬x 구슬y 모델회전 시뮬방향 플래그 시뮬x 시뮬y warp 화면크기
좌표는 640×360 화면 기준 픽셀. 녹화 프레임은 2배(1280×720)라 좌표에 2를 곱해 자른다.
"""
import math
import os
import sys

from PIL import Image, ImageDraw

SCALE = 2           # 녹화 프레임 / 640×360
TILE = 56           # 밀착 인화지 한 칸 = 화면 56×56픽셀 영역 (캐릭터 하나 + 여유)
FOLLOW = (120, 84)  # 따라가는 GIF의 화면 영역
UP = 22             # 발보다 이만큼 위를 중심으로 (몸 가운데)


def load(out):
    rows = []
    with open(os.path.join(out, "trace.txt")) as f:
        for line in f:
            p = line.split()
            if len(p) < 12:
                continue
            rows.append({
                "i": int(p[1]), "seg": p[2],
                "feet": (float(p[3]), float(p[4])), "head": (float(p[5]), float(p[6])),
                "orb": (float(p[7]), float(p[8])), "ry": float(p[9]), "f": float(p[10]), "fl": int(p[11]),
                "view": p[15] if len(p) > 15 else "",
                "fa": (float(p[16]), float(p[17])) if len(p) > 19 else None,
                "fb": (float(p[18]), float(p[19])) if len(p) > 19 else None,
            })
    frames = sorted(n for n in os.listdir(os.path.join(out, "frames")) if n.endswith(".png"))
    # 녹화가 기록보다 먼저 시작될 수 있다 (장면 전환 전 프레임) → 끝을 맞춘다
    offset = max(0, len(frames) - len(rows))
    return rows, frames, offset


def crop(img, cx, cy, w, h):
    x0 = int(round(cx - w / 2)) * SCALE
    y0 = int(round(cy - h / 2)) * SCALE
    return img.crop((x0, y0, x0 + w * SCALE, y0 + h * SCALE))


def sheets(out, rows, frames, offset):
    by_seg = {}
    for r in rows:
        by_seg.setdefault(r["seg"], []).append(r)
    order = []
    for r in rows:
        if r["seg"] not in order:
            order.append(r["seg"])
    for n, seg in enumerate(order):
        picks = by_seg[seg][::2][:40]
        cols = 10
        rws = math.ceil(len(picks) / cols)
        t = TILE * SCALE
        sheet = Image.new("RGB", (cols * t, rws * t + 14), (20, 16, 24))
        d = ImageDraw.Draw(sheet)
        d.text((4, 2), "%s  (2 frames/tile @60fps, tile=%dpx of 640x360)" % (seg, TILE), fill=(255, 220, 120))
        # 구간 안에서는 카메라(자르는 위치)를 고정 → 이동량도 보인다. 단, 구간 시작 위치 기준
        ax, ay = picks[0]["feet"]
        for k, r in enumerate(picks):
            img = Image.open(os.path.join(out, "frames", frames[r["i"] + offset]))
            fx, fy = r["feet"]
            # 많이 움직이는 구간은 따라가되 정수 픽셀로 (캐릭터 몸 동작이 칸 가운데 오도록)
            cx, cy = (fx, fy - UP) if abs(fx - ax) + abs(fy - ay) > TILE * 0.3 or seg.startswith(("walk", "turn", "blink", "hit", "cast_walk")) else (ax, ay - UP)
            tile = crop(img, cx, cy, TILE, TILE)
            sheet.paste(tile, ((k % cols) * t, 14 + (k // cols) * t))
            d.text(((k % cols) * t + 2, 14 + (k // cols) * t + 1), str(r["i"]), fill=(255, 255, 255))
        sheet.save(os.path.join(out, "sheet_%02d_%s.png" % (n, seg)))


def follow_gif(out, rows, frames, offset, name="follow.gif", size=FOLLOW, zoom=2):
    """캐릭터를 따라가며 확대한 GIF (30fps = 2프레임마다). zoom은 640×360 기준 배율의 절반 (2 → 4배)"""
    imgs = []
    w, h = size
    for r in rows[::2]:
        img = Image.open(os.path.join(out, "frames", frames[r["i"] + offset]))
        fx, fy = r["feet"]
        tile = crop(img, fx, fy - UP, w, h).resize((w * SCALE * zoom, h * SCALE * zoom), Image.NEAREST)
        d = ImageDraw.Draw(tile)
        d.text((6, 4), "%s #%d" % (r["seg"], r["i"]), fill=(255, 230, 120))
        imgs.append(tile.convert("P", palette=Image.ADAPTIVE, colors=64))
    imgs[0].save(os.path.join(out, name), save_all=True, append_images=imgs[1:], duration=33, loop=0, optimize=False)


# 확대 밀착 인화지: (구간, 구간 시작에서 몇 프레임 뒤부터, 몇 프레임마다)
CLOSEUPS = [("walk_right", 14, 1), ("turn180_walk_left", 0, 2), ("cast_idle", 16, 2),
            ("cast_walking", 12, 2), ("blink", 10, 1), ("hit_knockback", 26, 2), ("stop", 0, 2)]


def closeups(out, rows, frames, offset, n=16, size=44, zoom=2, prefix="closeup_", segs=None):
    """한 캐릭터를 확대해서 16칸 (zoom 2 = 640×360의 8배, zoom 1 = 녹화 그대로 2배 = 실제 게임 크기의 한 단계 확대)"""
    for seg, skip, step in (segs or CLOSEUPS):
        rs = [r for r in rows if r["seg"] == seg][skip::step][:n]
        if not rs:
            continue
        t = size * SCALE * zoom
        cols = 8
        sheet = Image.new("RGB", (cols * t, math.ceil(len(rs) / cols) * t + 14), (20, 16, 24))
        d = ImageDraw.Draw(sheet)
        d.text((4, 2), "%s  every %d frame(s) @60fps, x%d of 640x360" % (seg, step, SCALE * zoom), fill=(255, 220, 120))
        for k, r in enumerate(rs):
            img = Image.open(os.path.join(out, "frames", frames[r["i"] + offset]))
            fx, fy = r["feet"]
            tile = crop(img, fx, fy - UP + 4, size, size).resize((t, t), Image.NEAREST)
            sheet.paste(tile, ((k % cols) * t, 14 + (k // cols) * t))
            d.text(((k % cols) * t + 3, 14 + (k // cols) * t + 2), str(r["i"]), fill=(255, 255, 255))
        sheet.save(os.path.join(out, "%s%s.png" % (prefix, seg)))


def wrap(a):
    return (a + math.pi) % (2 * math.pi) - math.pi


def metrics(out, rows):
    """구간별 수치:
    rel  = 머리 - 발 (몸 흔들림). d=프레임당 변화, j=2차 차분(튐)
    orb  = 구슬 - 발 (지팡이). 같은 방식
    feet = 발 위치 (화면). a=2차 차분(가속·튐)
    rot  = 모델 회전 프레임당 변화(도)
    step = 두 부츠 사이 화면 거리의 (최대 - 최소) px = 걸음이 화면에서 보이는 크기
    """
    lines = ["seg                 n  relD_max relJ_max relJ_rms | orbD_max orbJ_max | feetA_max | rot_max(deg/f) pops | step_px"]
    segs = []
    for r in rows:
        if r["seg"] not in segs:
            segs.append(r["seg"])
    total_pops = 0
    for seg in segs + ["ALL"]:
        rs = rows if seg == "ALL" else [r for r in rows if r["seg"] == seg]
        if len(rs) < 3:
            continue

        def series(key):
            return [(r[key][0] - r["feet"][0], r[key][1] - r["feet"][1]) for r in rs]

        def diffs(s):
            return [(b[0] - a[0], b[1] - a[1]) for a, b in zip(s, s[1:])]

        def mags(s):
            return [math.hypot(*v) for v in s]

        rel = series("head")
        orb = series("orb")
        feet = [r["feet"] for r in rs]
        relD = diffs(rel)
        relJ = diffs(relD)
        orbD = diffs(orb)
        orbJ = diffs(orbD)
        feetA = diffs(diffs(feet))
        rot = [abs(math.degrees(wrap(b["ry"] - a["ry"]))) for a, b in zip(rs, rs[1:])]
        pops = sum(1 for m in mags(relJ) if m > 0.8) + sum(1 for x in rot if x > 20)
        if seg != "ALL":
            total_pops += pops
        rms = math.sqrt(sum(m * m for m in mags(relJ)) / max(len(relJ), 1))
        seps = [math.hypot(r["fa"][0] - r["fb"][0], r["fa"][1] - r["fb"][1]) for r in rs if r.get("fa")]
        step = (max(seps) - min(seps)) if seps else 0.0
        lines.append("%-18s %3d  %7.2f %8.2f %8.3f | %8.2f %8.2f | %9.2f | %8.1f %9d | %6.1f" % (
            seg, len(rs), max(mags(relD)), max(mags(relJ)), rms, max(mags(orbD)), max(mags(orbJ)),
            max(mags(feetA)), max(rot), pops, step))
    lines.append("pops = 몸(머리-발) 2차 차분 > 0.8px 이거나 회전 > 20도/프레임인 프레임 수 (합계 %d)" % total_pops)
    text = "\n".join(lines)
    with open(os.path.join(out, "metrics.txt"), "w") as f:
        f.write(text + "\n")
    print(text)


def check_stall(out, frames):
    """같은 이미지가 30장 넘게 이어지면 녹화가 멈춘 것"""
    import hashlib
    run, best, last = 0, 0, None
    for n in frames:
        with open(os.path.join(out, "frames", n), "rb") as f:
            h = hashlib.md5(f.read()).hexdigest()
        run = run + 1 if h == last else 1
        best = max(best, run)
        last = h
    return best if best > 30 else 0


def main():
    out = sys.argv[1]
    rows, frames, offset = load(out)
    print("프레임 %d, 기록 %d, 앞쪽 건너뜀 %d" % (len(frames), len(rows), offset))
    views = sorted(set(r["view"] for r in rows))
    if len(views) > 1:
        print("경고: 녹화 중 화면 크기가 바뀌었다 %s — 창이 움직였거나 크기가 바뀜. 다시 녹화할 것" % views)
    stalled = check_stall(out, frames)
    if stalled:
        print("경고: 같은 프레임이 %d장 연속 — 녹화 중 그리기가 멈춘 것 같다 (화면 꺼짐/창 가려짐). 다시 녹화할 것" % stalled)
    metrics(out, rows)
    sheets(out, rows, frames, offset)
    follow_gif(out, rows, frames, offset)
    follow_gif(out, rows, frames, offset, "closeup.gif", (52, 52), 3)
    closeups(out, rows, frames, offset)
    # 실제 게임 크기 확인용 (녹화 프레임 그대로 = 640×360의 2배, 추가 확대 없음): 걸음이 정말 읽히는지
    follow_gif(out, rows, frames, offset, "walk_real.gif", (90, 64), 1)
    closeups(out, rows, frames, offset, n=24, size=40, zoom=1, prefix="real_",
             segs=[("walk_right", 14, 1), ("walk_diag", 10, 1), ("walk_again", 0, 1)])


if __name__ == "__main__":
    main()
