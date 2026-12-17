#!/usr/bin/env python3
"""8비트 효과음 생성기 (sfxr 방식).

외부 소리 파일 없이 코드로 효과음을 만든다 → 저작권 걱정 없음, 수치만 바꿔서 다시 만들 수 있음.
실행: python3 tools/gen_sfx.py   →   assets/sfx/*.wav

각 소리는 "발진기(사각파·삼각파·노이즈) + 음높이 변화 + 음량 곡선 + 필터"의 조합이다.
"""
import os
import wave

import numpy as np

RATE = 22050
OUT = os.path.join(os.path.dirname(__file__), "..", "assets", "sfx")
rng = np.random.default_rng(7)


def t_axis(dur):
    return np.arange(int(RATE * dur)) / RATE


def phase_from_freq(freq):
    """주파수 곡선(Hz 배열) → 위상 (0~1 반복)"""
    return np.cumsum(freq / RATE) % 1.0


def square(freq, duty=0.5):
    return np.where(phase_from_freq(freq) < duty, 1.0, -1.0)


def triangle(freq):
    p = phase_from_freq(freq)
    return 4.0 * np.abs(p - 0.5) - 1.0


def noise(freq):
    """8비트 노이즈: 주파수마다 값을 새로 뽑아 유지 (sample & hold) → 지직거리는 질감"""
    p = np.cumsum(freq / RATE)
    idx = np.floor(p).astype(int)
    values = rng.uniform(-1, 1, idx.max() + 2)
    return values[idx]


def slide(f0, f1, n, curve=1.0):
    """f0 → f1로 음높이가 변한다 (curve>1이면 처음에 빨리 변함)"""
    k = np.linspace(0, 1, n) ** (1.0 / curve)
    return f0 * (f1 / f0) ** k


def envelope(n, attack=0.005, decay_power=1.5, hold=0.0):
    a = max(1, int(RATE * attack))
    h = int(n * hold)
    env = np.ones(n)
    env[:a] = np.linspace(0, 1, a)
    rest = n - a - h
    if rest > 0:
        env[a + h:] = np.linspace(1, 0, rest) ** decay_power
    return env


def lowpass(x, cutoff):
    """한 극 저역 필터. cutoff는 Hz 상수 또는 배열 (시간에 따라 먹먹해지는 효과)"""
    cutoff = np.broadcast_to(np.asarray(cutoff, dtype=float), x.shape)
    alpha = 1.0 - np.exp(-2.0 * np.pi * cutoff / RATE)
    y = np.empty_like(x)
    acc = 0.0
    for i in range(len(x)):
        acc += alpha[i] * (x[i] - acc)
        y[i] = acc
    return y


def bitcrush(x, levels=24):
    return np.round(x * levels) / levels


def save(name, x, gain=0.8):
    x = np.clip(x / max(np.max(np.abs(x)), 1e-6) * gain, -1, 1)
    x = bitcrush(x, 48)
    data = (x * 32767).astype(np.int16)
    path = os.path.join(OUT, name + ".wav")
    with wave.open(path, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(RATE)
        w.writeframes(data.tobytes())
    print(f"{name:12s} {len(x) / RATE:.2f}s")


def make():
    os.makedirs(OUT, exist_ok=True)

    # 화염구: 쉭— 하고 날아가는 소리 (노이즈 + 아래로 떨어지는 사각파)
    n = len(t_axis(0.28))
    x = noise(slide(3000, 600, n)) * 0.6 + square(slide(520, 160, n), 0.3) * 0.4
    save("fireball", lowpass(x, slide(6000, 900, n)) * envelope(n, 0.01, 1.8))

    # 번개: 지지직 (높은 노이즈 + 음높이가 마구 튀는 사각파)
    n = len(t_axis(0.22))
    jitter = 900 + rng.uniform(-500, 900, n // 200 + 1).repeat(200)[:n]
    x = noise(np.full(n, 9000.0)) * 0.5 + square(jitter, 0.25) * 0.5
    save("lightning", x * envelope(n, 0.002, 1.2))

    # 유도탄: 우우웅 떨리며 올라가는 소리
    t = t_axis(0.35)
    n = len(t)
    f = slide(300, 700, n) * (1 + 0.08 * np.sin(2 * np.pi * 18 * t))
    save("homing", triangle(f) * 0.7 + square(f * 0.5, 0.5) * 0.3 * envelope(n, 0.02, 1.0), 0.7)

    # 반사막: 띠링 (위로 올라가는 화음)
    parts = []
    for f in [660, 880, 1320]:
        m = len(t_axis(0.07))
        parts.append(square(np.full(m, f), 0.5) * envelope(m, 0.002, 1.0, 0.3))
    save("reflect", np.concatenate(parts), 0.6)

    # 점멸: 뾰롱 (빠르게 올라갔다 내려옴)
    n = len(t_axis(0.2))
    f = np.concatenate([slide(300, 1600, n // 2), slide(1600, 900, n - n // 2)])
    save("blink", square(f, 0.5) * envelope(n, 0.003, 1.3), 0.6)

    # 피격: 퍽 (낮게 떨어지는 삼각파 + 짧은 노이즈 딸깍)
    n = len(t_axis(0.16))
    x = triangle(slide(260, 60, n, 2.0)) * 0.8
    click = noise(np.full(n, 6000.0)) * envelope(n, 0.001, 6.0)
    save("hit", (x + click * 0.6) * envelope(n, 0.002, 1.4), 0.9)

    # 충돌(투사체끼리): 펑
    n = len(t_axis(0.35))
    x = noise(slide(2500, 200, n))
    save("clash", lowpass(x, slide(5000, 400, n)) * envelope(n, 0.002, 1.6), 0.8)

    # 용암에 빠짐: 첨벙 + 치익 (낮은 펑 + 길게 지글거림)
    n = len(t_axis(0.9))
    splash = triangle(slide(200, 40, n, 2.0)) * envelope(n, 0.002, 3.0)
    sizzle = lowpass(noise(np.full(n, 8000.0)), 3500) * envelope(n, 0.05, 1.2, 0.2)
    save("death", splash * 0.8 + sizzle * 0.6, 0.85)

    # 아레나 축소: 우르릉
    n = len(t_axis(0.7))
    x = lowpass(noise(np.full(n, 400.0)), 300) + triangle(np.full(n, 55.0)) * 0.3
    save("shrink", x * envelope(n, 0.05, 1.0, 0.3), 0.8)

    # 카운트다운 삐 / 시작 삐—
    n = len(t_axis(0.09))
    save("beep", square(np.full(n, 660.0), 0.5) * envelope(n, 0.002, 0.8, 0.5), 0.5)
    n = len(t_axis(0.3))
    save("go", square(np.full(n, 990.0), 0.5) * envelope(n, 0.002, 1.0, 0.5), 0.55)

    # 라운드 승리: 도미솔도
    parts = []
    for f in [523, 659, 784, 1047]:
        m = len(t_axis(0.1 if f != 1047 else 0.3))
        parts.append(square(np.full(m, float(f)), 0.5) * envelope(m, 0.002, 1.0, 0.4))
    save("win", np.concatenate(parts), 0.55)

    # 라운드 패배/탈락: 내려가는 음
    parts = []
    for f in [392, 330, 262]:
        m = len(t_axis(0.13 if f != 262 else 0.35))
        parts.append(triangle(np.full(m, float(f))) * envelope(m, 0.002, 1.0, 0.4))
    save("lose", np.concatenate(parts), 0.6)

    # 구매: 짤랑
    parts = []
    for f in [1320, 1760]:
        m = len(t_axis(0.06 if f == 1320 else 0.18))
        parts.append(square(np.full(m, float(f)), 0.5) * envelope(m, 0.001, 1.2, 0.2))
    save("coin", np.concatenate(parts), 0.45)

    # 버튼 클릭
    n = len(t_axis(0.04))
    save("click", square(slide(900, 600, n), 0.5) * envelope(n, 0.001, 1.0), 0.35)

    # 치명타(강타): 쾅! (피격보다 낮고 긴 타격 + 날카로운 깨짐) + 칭~ (반짝이는 금속음, 솔→도)
    # 맨 뒤에 둔다: 노이즈 난수(rng)를 앞 소리들과 같은 순서로 써야 기존 소리 파일이 그대로 유지된다
    n = len(t_axis(0.5))
    boom = triangle(slide(340, 42, n, 2.5)) * envelope(n, 0.001, 2.4)
    crack = lowpass(noise(slide(9000, 1200, n)), slide(8000, 1500, n)) * envelope(n, 0.001, 7.0)
    delay = len(t_axis(0.03))
    m = n - delay
    ting_f = np.concatenate([np.full(len(t_axis(0.06)), 1568.0), np.full(m - len(t_axis(0.06)), 2093.0)])
    ting = (square(ting_f, 0.25) * 0.6 + square(ting_f * 1.006, 0.5) * 0.4) * envelope(m, 0.002, 2.2)
    ting = np.concatenate([np.zeros(delay), ting])
    save("crit", boom * 0.9 + crack * 0.55 + ting * 0.35, 0.95)

    # ── M12 (맨 뒤에 추가: 앞 소리들의 난수 순서를 바꾸지 않게) ──
    # 카드 뒤집기: 슥 + 반짝
    n = len(t_axis(0.22))
    swish = lowpass(noise(slide(1500, 6000, n)), slide(1500, 7000, n)) * envelope(n, 0.01, 2.0)
    m = len(t_axis(0.12))
    sparkle = np.concatenate([np.zeros(n - m), square(np.full(m, 2349.0), 0.25) * envelope(m, 0.001, 1.6)])
    save("card", swish * 0.7 + sparkle * 0.35, 0.6)

    # 프리즘 카드·증강 획득: 빠르게 올라가는 반짝 아르페지오
    parts = []
    for f in [784, 988, 1175, 1568, 1976, 2349]:
        m = len(t_axis(0.05 if f != 2349 else 0.3))
        parts.append((square(np.full(m, float(f)), 0.25) * 0.6 + triangle(np.full(m, f * 2.0)) * 0.4) * envelope(m, 0.001, 1.2, 0.2))
    save("prism", np.concatenate(parts), 0.55)

    # 술래의 총: 탕! (짧고 센 노이즈 + 낮은 쿵 + 메아리)
    n = len(t_axis(0.45))
    bang = noise(np.full(n, 12000.0)) * envelope(n, 0.0005, 9.0)
    thump = triangle(slide(180, 40, n, 3.0)) * envelope(n, 0.001, 3.0)
    echo = np.concatenate([np.zeros(len(t_axis(0.09))), bang[: n - len(t_axis(0.09))] * 0.3])
    save("gunshot", bang * 0.9 + thump * 0.7 + lowpass(echo, 2500), 0.95)

    # 개구리: 개굴 (볼 부풀기) / 퉤 (침 뱉기)
    n = len(t_axis(0.3))
    t = t_axis(0.3)
    f = 110 + 60 * (np.sin(2 * np.pi * 9 * t) > 0)
    save("croak", lowpass(square(f, 0.3), 900) * envelope(n, 0.01, 0.8, 0.3), 0.7)
    n = len(t_axis(0.25))
    x = lowpass(noise(slide(4000, 500, n)), slide(5000, 600, n)) + square(slide(700, 200, n), 0.5) * 0.3
    save("spit", x * envelope(n, 0.002, 1.8), 0.75)

    # 돌풍: 휘이잉 (긴 노이즈, 필터가 오르내림)
    t = t_axis(1.6)
    n = len(t)
    cutoff = 500 + 1600 * (0.5 + 0.5 * np.sin(2 * np.pi * 0.9 * t))
    save("wind", lowpass(noise(np.full(n, 11000.0)), cutoff) * envelope(n, 0.3, 1.0, 0.4), 0.6)

    # 연속 처치 빰빠밤: 솔도미솔 (두 겹)
    parts = []
    for f, d in [(784, 0.08), (1047, 0.08), (1319, 0.08), (1568, 0.35)]:
        m = len(t_axis(d))
        parts.append((square(np.full(m, float(f)), 0.5) * 0.5 + square(np.full(m, f * 0.5), 0.25) * 0.5) * envelope(m, 0.002, 1.0, 0.5))
    save("fanfare", np.concatenate(parts), 0.6)

    # 충격파·폭발 작은 쿵
    n = len(t_axis(0.3))
    x = triangle(slide(220, 50, n, 2.0)) * 0.8 + lowpass(noise(slide(3000, 300, n)), 2000) * 0.5
    save("nova", x * envelope(n, 0.001, 2.0), 0.85)

    # 폭탄: 콰광 (길고 낮게)
    n = len(t_axis(0.9))
    x = lowpass(noise(slide(3000, 120, n)), slide(6000, 300, n)) + triangle(slide(120, 30, n)) * 0.7
    save("bomb", x * envelope(n, 0.001, 1.5), 0.95)

    # 상자 열기 (팡 + 물음표 같은 올라가는 음) / 꽝 (뿌우)
    n = len(t_axis(0.25))
    x = square(slide(400, 1200, n, 0.6), 0.5) * envelope(n, 0.002, 1.3) + noise(np.full(n, 7000.0)) * envelope(n, 0.001, 8.0) * 0.5
    save("pickup", x, 0.6)
    n = len(t_axis(0.45))
    save("dud", lowpass(square(slide(220, 140, n), 0.5), 700) * envelope(n, 0.01, 1.0, 0.5), 0.6)

    # 폭탄 째깍
    n = len(t_axis(0.05))
    save("tick", square(np.full(n, 1800.0), 0.5) * envelope(n, 0.001, 3.0), 0.4)

    # 불사조 부활: 화르륵 올라가는 화음
    t = t_axis(0.8)
    n = len(t)
    whoosh = lowpass(noise(slide(800, 5000, n)), slide(800, 6000, n)) * envelope(n, 0.05, 1.2)
    chord = sum(square(slide(f, f * 2, n, 0.7), 0.5) for f in [262, 330, 392]) / 3 * envelope(n, 0.05, 1.0, 0.3)
    save("phoenix", whoosh * 0.6 + chord * 0.5, 0.7)

    # 분신 펑
    n = len(t_axis(0.18))
    save("poof", lowpass(noise(slide(5000, 800, n)), 3000) * envelope(n, 0.001, 2.0), 0.6)


if __name__ == "__main__":
    make()
