#!/usr/bin/env python3
"""Procedural SFX + music loops for MSP casual games. Pure stdlib synthesis.
Usage: gen_audio.py <out_dir> <seed> <root_midi> <scale_name> <tempo_bpm>
Scales: major, minor, penta, dorian, lydian
All WAV: 22050 Hz mono 16-bit. Music loop is exactly N bars so it loops cleanly.
"""
import math, os, random, struct, sys, wave

SR = 22050
SCALES = {
    "major": [0, 2, 4, 5, 7, 9, 11],
    "minor": [0, 2, 3, 5, 7, 8, 10],
    "penta": [0, 2, 4, 7, 9],
    "dorian": [0, 2, 3, 5, 7, 9, 10],
    "lydian": [0, 2, 4, 6, 7, 9, 11],
}

def freq(midi):
    return 440.0 * (2.0 ** ((midi - 69) / 12.0))

def write_wav(path, samples):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    frames = b"".join(struct.pack("<h", max(-32767, min(32767, int(s * 32767)))) for s in samples)
    with wave.open(path, "wb") as w:
        w.setnchannels(1); w.setsampwidth(2); w.setframerate(SR)
        w.writeframes(frames)

def tone(dur, f0, f1=None, vol=0.5, wave_type="sine", attack=0.005, decay_pow=2.0):
    n = int(dur * SR)
    out = []
    phase = 0.0
    for i in range(n):
        t = i / SR
        f = f0 if f1 is None else f0 + (f1 - f0) * (i / max(1, n))
        phase += 2 * math.pi * f / SR
        if wave_type == "sine":
            v = math.sin(phase)
        elif wave_type == "tri":
            v = 2 * abs(2 * (phase / (2 * math.pi) - math.floor(phase / (2 * math.pi) + 0.5))) - 1
        elif wave_type == "square":
            v = 0.6 if math.sin(phase) >= 0 else -0.6
        elif wave_type == "saw":
            v = 2 * (phase / (2 * math.pi) - math.floor(phase / (2 * math.pi) + 0.5))
        else:
            v = math.sin(phase)
        env = min(1.0, t / attack) * ((1 - i / n) ** decay_pow)
        out.append(v * vol * env)
    return out

def noise(dur, vol=0.4, lowpass=0.25, decay_pow=2.0, rng=None):
    n = int(dur * SR)
    out = []
    last = 0.0
    for i in range(n):
        white = rng.uniform(-1, 1)
        last = last + lowpass * (white - last)
        env = (1 - i / n) ** decay_pow
        out.append(last * vol * env * 2.2)
    return out

def mix(*tracks):
    n = max(len(t) for t in tracks)
    out = [0.0] * n
    for tr in tracks:
        for i, v in enumerate(tr):
            out[i] += v
    peak = max(1e-6, max(abs(v) for v in out))
    if peak > 0.92:
        out = [v * 0.92 / peak for v in out]
    return out

def seq(notes, note_dur, vol=0.45, wave_type="tri", overlap=0.0):
    """notes: list of midi or None. Returns samples."""
    step = int(note_dur * SR)
    total = step * len(notes) + int(0.25 * SR)
    out = [0.0] * total
    for idx, m in enumerate(notes):
        if m is None:
            continue
        seg = tone(note_dur + overlap, freq(m), vol=vol, wave_type=wave_type, decay_pow=1.4)
        seg2 = tone(note_dur + overlap, freq(m) * 2, vol=vol * 0.22, wave_type="sine", decay_pow=2.2)
        start = idx * step
        for i in range(len(seg)):
            if start + i < total:
                out[start + i] += seg[i] + seg2[i]
    return out

def gen_sfx(out_dir, root, scale, rng):
    s = SCALES[scale]
    def n(deg, octv=0):
        return root + 12 * octv + s[deg % len(s)] + 12 * (deg // len(s))
    write_wav(f"{out_dir}/tap.wav", tone(0.09, freq(n(4, 1)), freq(n(4, 1)) * 0.82, 0.42, "tri"))
    write_wav(f"{out_dir}/select.wav", seq([n(0, 1), n(2, 1)], 0.075, 0.42, "tri"))
    write_wav(f"{out_dir}/collect.wav", seq([n(4, 1), n(6, 1), n(0, 2)], 0.07, 0.45, "sine"))
    write_wav(f"{out_dir}/pop.wav", mix(tone(0.13, freq(n(2, 1)) * 1.6, freq(n(2, 1)) * 0.7, 0.55, "sine", decay_pow=2.6),
                                        noise(0.06, 0.16, 0.7, 2.5, rng)))
    write_wav(f"{out_dir}/success.wav", seq([n(0, 1), n(2, 1), n(4, 1), n(0, 2)], 0.11, 0.48, "tri"))
    write_wav(f"{out_dir}/levelup.wav", seq([n(0, 1), n(2, 1), n(4, 1), n(6, 1), n(0, 2), n(2, 2)], 0.105, 0.5, "tri"))
    write_wav(f"{out_dir}/fail.wav", seq([n(4, 0), n(2, 0), n(0, 0)], 0.16, 0.44, "tri"))
    write_wav(f"{out_dir}/gameover.wav", seq([n(4, 0), n(3, 0), n(2, 0), n(0, 0) - 12], 0.24, 0.46, "tri"))
    write_wav(f"{out_dir}/hit.wav", mix(noise(0.14, 0.5, 0.32, 2.0, rng),
                                        tone(0.16, freq(n(0, 0)), freq(n(0, 0)) * 0.55, 0.55, "sine", decay_pow=2.4)))
    write_wav(f"{out_dir}/shoot.wav", tone(0.20, freq(n(6, 1)) * 1.5, freq(n(6, 1)) * 0.55, 0.36, "saw", decay_pow=2.2))
    write_wav(f"{out_dir}/bounce.wav", tone(0.11, freq(n(2, 0)), freq(n(2, 0)) * 1.9, 0.46, "sine", decay_pow=2.4))
    write_wav(f"{out_dir}/merge.wav", mix(seq([n(0, 1), n(4, 1)], 0.09, 0.44, "sine"),
                                          tone(0.22, freq(n(0, 2)), freq(n(0, 2)) * 1.01, 0.22, "sine", decay_pow=1.8)))

def gen_music(out_dir, root, scale, tempo, rng):
    s = SCALES[scale]
    beat = 60.0 / tempo
    bars = 4
    steps_per_bar = 8  # eighth notes
    total_steps = bars * steps_per_bar
    step_dur = beat / 2
    total = int(total_steps * step_dur * SR)
    out = [0.0] * total
    # chord progression (scale degrees): I - vi - IV - V style, adapted per scale length
    prog = [0, 5 % len(s), 3 % len(s), 4 % len(s)]
    def deg_midi(deg, octv=0):
        return root + 12 * octv + s[deg % len(s)] + 12 * (deg // len(s))
    # pad chords (whole bar each, soft attack) + bass on beats + gentle arp melody
    for bar in range(bars):
        base_deg = prog[bar]
        bar_start = int(bar * steps_per_bar * step_dur * SR)
        bar_len = int(steps_per_bar * step_dur * SR)
        for iv in (0, 2, 4):
            m = deg_midi(base_deg + iv, 0)
            seg = []
            ph = 0.0
            f = freq(m)
            for i in range(bar_len):
                ph += 2 * math.pi * f / SR
                env = min(1.0, i / (0.25 * SR)) * min(1.0, (bar_len - i) / (0.25 * SR))
                seg.append((math.sin(ph) + 0.35 * math.sin(2 * ph)) * 0.085 * env)
            for i, v in enumerate(seg):
                if bar_start + i < total:
                    out[bar_start + i] += v
        # bass: root on 1 and 3, fifth-ish on the "and" of 4
        for step, iv in ((0, 0), (4, 0), (7, 4)):
            m = deg_midi(base_deg + iv, -1)
            seg = tone(step_dur * 1.7, freq(m), vol=0.30, wave_type="tri", decay_pow=1.5)
            start = bar_start + int(step * step_dur * SR)
            for i, v in enumerate(seg):
                if start + i < total:
                    out[start + i] += v
        # arpeggio melody: chord tones + passing notes, seeded pattern
        pattern = [0, 2, 4, 7, 4, 2, 4, 7]
        rng.shuffle(pattern)
        # keep first note the root for coherence
        pattern[0] = 0
        for step in range(steps_per_bar):
            if rng.random() < 0.16:
                continue
            m = deg_midi(base_deg + pattern[step], 1)
            seg = tone(step_dur * 1.35, freq(m), vol=0.20, wave_type="sine", decay_pow=1.7)
            seg2 = tone(step_dur * 1.35, freq(m) * 2, vol=0.05, wave_type="sine", decay_pow=2.4)
            start = bar_start + int(step * step_dur * SR)
            for i in range(len(seg)):
                if start + i < total:
                    out[start + i] += seg[i] + seg2[i]
    peak = max(1e-6, max(abs(v) for v in out))
    gain = 0.80 / peak
    out = [v * gain for v in out]
    write_wav(f"{out_dir}/music.wav", out)
    return total / SR

def main():
    out_dir, seed, root, scale, tempo = sys.argv[1], int(sys.argv[2]), int(sys.argv[3]), sys.argv[4], float(sys.argv[5])
    rng = random.Random(seed)
    os.makedirs(out_dir, exist_ok=True)
    gen_sfx(out_dir, root, scale, rng)
    dur = gen_music(out_dir, root, scale, tempo, rng)
    print(f"audio ok -> {out_dir} music {dur:.1f}s")

if __name__ == "__main__":
    main()
