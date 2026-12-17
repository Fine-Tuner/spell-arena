#!/usr/bin/env python3
"""맵별 배경음악(칩튠) 생성기.

외부 음원 없이 코드로 곡을 만든다 → 저작권 걱정 없음, 템포·화음만 바꿔서 다시 만들 수 있다.
실행: python3 tools/gen_bgm.py   →   assets/bgm/*.ogg (ffmpeg 필요)

곡 하나 = 화음 진행(마디마다) + 4개 악기:
  리드(사각파 25%) · 반주(사각파 12.5% 아르페지오) · 베이스(삼각파) · 드럼(노이즈 + 삼각파 킥)
멜로디는 화음 구성음을 강박에, 음계 음을 약박에 두는 규칙으로 만들고 A A' B A'' 형식으로 되풀이해서
"외울 수 있는" 곡이 되게 한다. 끝부분 여운은 곡 앞으로 감아 넣어 이음매 없이 반복된다.
"""
import os
import subprocess
import wave

import numpy as np

RATE = 32000
OUT = os.path.join(os.path.dirname(__file__), "..", "assets", "bgm")

NOTE = {"C": 0, "C#": 1, "Db": 1, "D": 2, "D#": 3, "Eb": 3, "E": 4, "F": 5, "F#": 6, "Gb": 6,
        "G": 7, "G#": 8, "Ab": 8, "A": 9, "A#": 10, "Bb": 10, "B": 11}
SCALES = {"major": [0, 2, 4, 5, 7, 9, 11], "minor": [0, 2, 3, 5, 7, 8, 10],
          "harmonic": [0, 2, 3, 5, 7, 8, 11], "dorian": [0, 2, 3, 5, 7, 9, 10]}


def midi_freq(m):
    return 440.0 * 2 ** ((m - 69) / 12.0)


def chord_tones(name):
    """'Am' → (루트 midi pc, [구성음 pc]). m = 단조, 7 = 딸림7, dim = 감"""
    root = name[:2] if len(name) > 1 and name[1] in "#b" else name[:1]
    rest = name[len(root):]
    r = NOTE[root]
    if rest.startswith("dim"):
        ints = [0, 3, 6]
    elif rest.startswith("m"):
        ints = [0, 3, 7]
    else:
        ints = [0, 4, 7]
    if rest.endswith("7"):
        ints = ints + [10]
    return r, [(r + i) % 12 for i in ints]


# ─────────────── 발진기 ───────────────

def pulse(freq, n, duty, vib=0.0, vib_rate=5.5):
    t = np.arange(n) / RATE
    f = freq * (1 + vib * np.sin(2 * np.pi * vib_rate * t))
    ph = np.cumsum(f / RATE) % 1.0
    return np.where(ph < duty, 1.0, -1.0)


def tri(freq, n):
    ph = np.cumsum(np.full(n, freq) / RATE) % 1.0
    return 4.0 * np.abs(ph - 0.5) - 1.0


_noise_rng = np.random.default_rng(3)


def noise(n, hold=1):
    v = _noise_rng.uniform(-1, 1, n // hold + 2).repeat(hold)
    return v[:n]


def env(n, a=0.004, d_pow=1.0, sustain=0.6, release=0.03):
    """간단한 ADSR (어택 → 감쇠해서 sustain까지 → 끝 release)"""
    e = np.ones(n) * sustain
    an = max(1, int(a * RATE))
    rn = min(n // 2, max(1, int(release * RATE)))
    e[:an] = np.linspace(0, 1, an)
    dn = min(n - an, int(0.12 * RATE))
    if dn > 0:
        e[an:an + dn] = sustain + (1 - sustain) * np.linspace(1, 0, dn) ** d_pow
    e[n - rn:] *= np.linspace(1, 0, rn)
    return e


# ─────────────── 곡 만들기 ───────────────

class Song:
    def __init__(self, name, bpm, key, scale, chords, seed, style):
        self.name = name
        self.bpm = bpm
        self.key = NOTE[key]
        self.scale = SCALES[scale]
        self.chords = chords          # 16마디 (A A' B A'' 4마디씩)
        self.rng = np.random.default_rng(seed)
        self.style = style
        self.beat = 60.0 / bpm
        self.bar = self.beat * 4
        self.n = int(round(self.bar * len(chords) * RATE))
        self.mix = np.zeros(self.n + RATE * 2)

    def at(self, beats):
        return int(round(beats * self.beat * RATE))

    def put(self, start_beat, wave_):
        i = self.at(start_beat)
        self.mix[i:i + len(wave_)] += wave_

    def scale_midi(self, lo, hi):
        out = []
        for m in range(lo, hi + 1):
            if (m - self.key) % 12 in self.scale:
                out.append(m)
        return out

    # 멜로디: 마디마다 리듬 패턴을 고르고, 강박은 화음 구성음, 나머지는 음계를 따라 한 칸씩
    def make_phrase(self, bars, rhythm_pool, lo, hi, start_note):
        notes = []   # (마디 안 박, 길이(박), midi) 마디별 리스트
        cur = start_note
        pool = self.scale_midi(lo, hi)
        for b in bars:
            _, tones = chord_tones(self.chords[b])
            rhythm = rhythm_pool[self.rng.integers(len(rhythm_pool))]
            bar_notes = []
            pos = 0.0
            for i, dur in enumerate(rhythm):
                if dur < 0:   # 쉼표
                    pos += -dur
                    continue
                strong = abs(pos - round(pos)) < 1e-6 and int(round(pos)) % 2 == 0
                if strong:
                    cands = [m for m in pool if m % 12 in tones]
                else:
                    cands = pool
                # 가까운 음 위주 (도약은 가끔)
                cands = sorted(cands, key=lambda m: abs(m - cur))
                pick = cands[0] if strong else cands[min(len(cands) - 1, self.rng.integers(1, 3))]
                if strong and self.rng.random() < 0.3 and len(cands) > 1:
                    pick = cands[1]
                cur = pick
                bar_notes.append((pos, dur, pick))
                pos += dur
            notes.append(bar_notes)
        return notes

    def render_lead(self, phrase_bars, bar_offset, duty, vol, octave=0, vib=0.004):
        for bi, bar_notes in enumerate(phrase_bars):
            for pos, dur, m in bar_notes:
                n = int(dur * self.beat * RATE * 0.92)
                f = midi_freq(m + 12 * octave)
                w = pulse(f, n, duty, vib) * env(n, 0.003, 1.0, 0.55, 0.02) * vol
                self.put((bar_offset + bi) * 4 + pos, w)

    def render(self):
        st = self.style
        bars = len(self.chords)
        # ── 멜로디: A(0-3) A'(4-7: A 앞 2마디 + 새 2마디) B(8-11 새로) A''(12-15: A 앞 3마디 + 으뜸음 끝)
        lo, hi = st["range"]
        start = self.scale_midi(lo, hi)[len(self.scale_midi(lo, hi)) // 2]
        rp = st["rhythms"]
        A = self.make_phrase([0, 1, 2, 3], rp, lo, hi, start)
        A2_tail = self.make_phrase([6, 7], rp, lo, hi, A[1][-1][2])
        B = self.make_phrase([8, 9, 10, 11], st.get("rhythms_b", rp), lo + 2, hi + 2, A[3][-1][2])
        mid = (lo + hi) // 2
        tonic = min((m for m in self.scale_midi(lo, hi) if (m - self.key) % 12 == 0), key=lambda m: abs(m - mid))
        melody = A + A[:2] + A2_tail + B + A[:3] + [[(0.0, 3.0, tonic)]]
        self.render_lead(melody, 0, st["lead_duty"], st["lead_vol"], 0, st.get("vib", 0.004))
        # ── 반주: 아르페지오 (16분 또는 8분)
        step = st["arp_step"]
        for b in range(bars):
            r, tones = chord_tones(self.chords[b])
            base = st["arp_oct"] * 12
            seq = sorted(set((t - r) % 12 for t in tones))
            seq = [r + s for s in seq] + [r + 12]
            k = 0
            pos = 0.0
            while pos < 4.0 - 1e-6:
                m = base + seq[k % len(seq)] if st["arp_pattern"] == "up" else base + seq[[0, 2, 1, 3, 2, 1][k % 6] % len(seq)]
                n = int(step * self.beat * RATE * 0.8)
                w = pulse(midi_freq(m), n, 0.125) * env(n, 0.002, 1.5, 0.3, 0.01) * st["arp_vol"]
                self.put(b * 4 + pos, w)
                pos += step
                k += 1
        # ── 베이스: 삼각파 (스타일별 리듬)
        for b in range(bars):
            r, tones = chord_tones(self.chords[b])
            root_m = 36 + r if r < 7 else 24 + r
            fifth = root_m + 7
            pattern = st["bass"]
            for j, (pos, which) in enumerate(pattern):
                dur = (pattern[j + 1][0] if j + 1 < len(pattern) else 4.0) - pos
                m = {"r": root_m, "o": root_m + 12, "f": fifth, "t": root_m + (tones[1] - r) % 12}[which]
                n = int(dur * self.beat * RATE * 0.9)
                w = tri(midi_freq(m), n) * env(n, 0.002, 1.0, 0.8, 0.02) * st["bass_vol"]
                if st.get("wobble"):
                    t = np.arange(n) / RATE
                    w *= 0.75 + 0.25 * np.sin(2 * np.pi * 6 * t)
                self.put(b * 4 + pos, w)
        # ── 드럼
        for b in range(bars):
            for pos, kind in st["drums"]:
                if kind == "k":
                    n = int(0.16 * RATE)
                    f = 150 * (40 / 150) ** np.linspace(0, 1, n) ** 0.5
                    ph = np.cumsum(f / RATE) % 1.0
                    w = (4 * np.abs(ph - 0.5) - 1) * np.linspace(1, 0, n) ** 2 * st["drum_vol"] * 1.4
                elif kind == "s":
                    n = int(0.13 * RATE)
                    w = noise(n, 2) * np.linspace(1, 0, n) ** 2 * st["drum_vol"] * 0.8
                else:   # 하이햇
                    n = int(0.035 * RATE)
                    w = noise(n, 1) * np.linspace(1, 0, n) ** 3 * st["drum_vol"] * 0.35
                self.put(b * 4 + pos, w)
            # 마지막 마디마다 4마디 단위로 필인
            if b % 4 == 3 and st.get("fill"):
                for i in range(4):
                    n = int(0.08 * RATE)
                    self.put(b * 4 + 3 + i * 0.25, noise(n, 2) * np.linspace(1, 0, n) ** 2 * st["drum_vol"] * 0.6)
        # 끝 여운을 앞으로 감는다 → 이음매 없는 반복
        tail = self.mix[self.n:]
        out = self.mix[:self.n].copy()
        out[:len(tail)] += tail[:min(len(tail), self.n)]
        return out


def save(name, x):
    os.makedirs(OUT, exist_ok=True)
    x = x / max(np.max(np.abs(x)), 1e-6) * 0.7
    data = (np.clip(x, -1, 1) * 32767).astype(np.int16)
    wav = os.path.join(OUT, name + ".wav")
    with wave.open(wav, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(RATE)
        w.writeframes(data.tobytes())
    ogg = os.path.join(OUT, name + ".ogg")
    subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-i", wav, "-ac", "2", "-c:a", "vorbis", "-strict", "-2", "-q:a", "4", ogg], check=True)
    os.remove(wav)
    print(f"{name:10s} {len(x) / RATE:5.1f}s  {os.path.getsize(ogg) // 1024}KB")


# 리듬 (박 단위, 음수 = 쉼표). 한 마디 = 4박
DRIVE = [[1, 0.5, 0.5, 1, 1], [0.5, 0.5, 0.5, 0.5, 1, 1], [1.5, 0.5, 1, 1], [1, 1, 0.5, 0.5, 1]]
SPARSE = [[2, 1, 1], [1, -1, 1, 1], [3, 1], [1.5, 0.5, 2]]
BOUNCE = [[0.75, 0.25, 0.75, 0.25, 1, 1], [1, 0.5, 0.5, -1, 1], [0.75, 0.25, 1, 2]]
GENTLE = [[1, 1, 2], [0.5, 0.5, 1, 2], [2, 2], [1, 0.5, 0.5, 2]]

ROCK_DRUMS = [(0, "k"), (1, "s"), (2, "k"), (2.5, "k"), (3, "s")] + [(i * 0.5, "h") for i in range(8)]
FOUR_DRUMS = [(0, "k"), (1, "k"), (2, "k"), (3, "k"), (1, "s"), (3, "s")] + [(i * 0.5 + 0.5, "h") for i in range(0, 8, 2)]
HALF_DRUMS = [(0, "k"), (2, "s"), (3.5, "k")] + [(i, "h") for i in range(4)]
SWAMP_DRUMS = [(0, "k"), (0.75, "k"), (2, "s"), (2.75, "k"), (3.5, "s")] + [(i * 0.5, "h") for i in range(8)]
SOFT_DRUMS = [(0, "k"), (2, "k"), (1, "h"), (3, "h")]

SONGS = [
    # 용암 발판: 빠르고 힘찬 A단조
    Song("normal", 150, "A", "harmonic", ["Am", "F", "C", "G", "Am", "F", "G", "E", "F", "G", "Em", "Am", "Dm", "G", "E", "Am"], 11, {
        "range": (64, 81), "rhythms": DRIVE, "lead_duty": 0.25, "lead_vol": 0.32,
        "arp_step": 0.25, "arp_oct": 4, "arp_pattern": "up", "arp_vol": 0.09,
        "bass": [(i * 0.5, "r" if i % 2 == 0 else "o") for i in range(8)], "bass_vol": 0.45,
        "drums": ROCK_DRUMS, "drum_vol": 0.35, "fill": True}),
    # 빙판: 반짝이는 E단조, 높은 아르페지오
    Song("ice", 128, "E", "minor", ["Em", "C", "G", "D", "Em", "C", "Am", "B", "C", "D", "G", "Em", "Am", "C", "B", "Em"], 23, {
        "range": (71, 88), "rhythms": GENTLE, "rhythms_b": DRIVE, "lead_duty": 0.125, "lead_vol": 0.26, "vib": 0.008,
        "arp_step": 0.25, "arp_oct": 6, "arp_pattern": "up", "arp_vol": 0.08,
        "bass": [(0, "r"), (1.5, "f"), (2, "r"), (3, "o")], "bass_vol": 0.4,
        "drums": FOUR_DRUMS, "drum_vol": 0.22}),
    # 낭떠러지: 어둡고 긴장되는 D단조
    Song("abyss", 118, "D", "harmonic", ["Dm", "Bb", "Gm", "A", "Dm", "Bb", "Gm", "A7", "Gm", "Dm", "Bb", "A", "Dm", "Gm", "A7", "Dm"], 37, {
        "range": (62, 77), "rhythms": SPARSE, "rhythms_b": DRIVE, "lead_duty": 0.5, "lead_vol": 0.3, "vib": 0.007,
        "arp_step": 0.5, "arp_oct": 4, "arp_pattern": "wave", "arp_vol": 0.1,
        "bass": [(0, "r"), (0.5, "r"), (1, "r"), (1.5, "r"), (2, "r"), (2.5, "r"), (3, "f"), (3.5, "t")], "bass_vol": 0.5,
        "drums": HALF_DRUMS, "drum_vol": 0.35, "fill": True}),
    # 독 늪: 끈적하고 통통 튀는 G 도리안
    Song("slime", 112, "G", "dorian", ["Gm", "C", "Gm", "D", "Gm", "C", "Eb", "D", "Cm", "Gm", "Eb", "D", "Gm", "C", "D", "Gm"], 51, {
        "range": (62, 77), "rhythms": BOUNCE, "lead_duty": 0.25, "lead_vol": 0.3, "vib": 0.012,
        "arp_step": 0.5, "arp_oct": 4, "arp_pattern": "wave", "arp_vol": 0.08,
        "bass": [(0, "r"), (0.75, "r"), (1.5, "f"), (2, "o"), (2.75, "r"), (3.5, "f")], "bass_vol": 0.5, "wobble": True,
        "drums": SWAMP_DRUMS, "drum_vol": 0.3}),
    # 무궁화 꽃이 피었습니다: 오르골 같은 장난스럽고 오싹한 C장조↔단조
    Song("redlight", 100, "C", "major", ["C", "Am", "F", "G", "C", "Am", "Dm", "G", "Am", "Em", "F", "E", "C", "Am", "G", "C"], 67, {
        "range": (72, 86), "rhythms": GENTLE, "lead_duty": 0.125, "lead_vol": 0.3, "vib": 0.0,
        "arp_step": 0.5, "arp_oct": 5, "arp_pattern": "wave", "arp_vol": 0.1,
        "bass": [(0, "r"), (2, "f")], "bass_vol": 0.35,
        "drums": SOFT_DRUMS, "drum_vol": 0.2}),
    # 상점·대기실: 신나는 F장조
    Song("shop", 124, "F", "major", ["F", "C", "Dm", "Bb", "F", "C", "Bb", "C", "Dm", "Bb", "F", "C", "Bb", "C", "C7", "F"], 83, {
        "range": (67, 84), "rhythms": BOUNCE, "rhythms_b": DRIVE, "lead_duty": 0.25, "lead_vol": 0.28,
        "arp_step": 0.25, "arp_oct": 5, "arp_pattern": "up", "arp_vol": 0.07,
        "bass": [(0, "r"), (1, "f"), (2, "o"), (3, "f")], "bass_vol": 0.42,
        "drums": FOUR_DRUMS, "drum_vol": 0.25, "fill": True}),
]


if __name__ == "__main__":
    for song in SONGS:
        save(song.name, song.render())
