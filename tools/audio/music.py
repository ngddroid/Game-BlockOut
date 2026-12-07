"""Seamless music loops for Cubie Gates.

A tiny sequencer: notes are rendered per track (with a per-track note cache),
placed on a buffer longer than the loop, and every tail that runs past the
loop end is folded back onto the start. Reverb, delay, filters and side-chain
ducking are all circular, so the last sample flows into the first exactly as
if the loop had been playing forever.
"""

import itertools

import numpy as np

import instruments as I
from dsp import (SR, convolve_circular, filt, fade, hz, lufs_integrated, note,
                 ns, reverb_ir, rng, to_stereo, tvec, undb, env_exp)

# --------------------------------------------------------------------------
# harmony helpers
# --------------------------------------------------------------------------

QUAL = {
    "": [0, 4, 7], "m": [0, 3, 7], "maj7": [0, 4, 7, 11], "m7": [0, 3, 7, 10],
    "7": [0, 4, 7, 10], "sus4": [0, 5, 7], "6": [0, 4, 7, 9], "add9": [0, 4, 7, 14],
    "7sus4": [0, 5, 7, 10], "sus2": [0, 2, 7], "maj9": [0, 4, 7, 11, 14], "m9": [0, 3, 7, 10, 14],
}
PC = {"C": 0, "D": 2, "E": 4, "F": 5, "G": 7, "A": 9, "B": 11}


def _pc(s):
    p = PC[s[0]]
    for ch in s[1:]:
        p += 1 if ch == "#" else -1
    return p % 12


def parse_chord(name):
    bass = None
    if "/" in name:
        name, b = name.split("/")
        bass = _pc(b)
    i = 1
    while i < len(name) and name[i] in "#b":
        i += 1
    root = _pc(name[:i])
    q = QUAL[name[i:]]
    return root, q, (root if bass is None else bass)


def voicing(name, lo, hi):
    """Pick a voicing inside [lo, hi]: avoids semitone clusters (the root may
    be dropped from 4+ note chords, the bass plays it), stays near the
    middle of the range and compact."""
    root, q, _ = parse_chord(name)
    pcs = [(root + iv) % 12 for iv in q]
    center = (lo + hi) / 2.0
    options = [(pcs, 0.0)]
    if len(pcs) >= 4:
        options.append((pcs[1:], 2.5))
    best = None
    for tones, base_pen in options:
        cands = [[m for m in range(lo, hi + 1) if m % 12 == pc] for pc in tones]
        if any(not c for c in cands):
            continue
        for combo in itertools.product(*cands):
            notes = sorted(combo)
            gaps = np.diff(notes)
            pen = base_pen
            pen += sum(8.0 if g == 1 else (1.5 if g == 2 else 0.0) for g in gaps)
            if gaps[-1] <= 2:
                pen += 3.0          # keep the top voice clear
            span = notes[-1] - notes[0]
            pen += max(0, span - 14) * 0.8
            pen += 0.2 * abs(float(np.mean(notes)) - center)
            if best is None or pen < best[0]:
                best = (pen, notes)
    return best[1]


def bass_note(name, lo=40):
    _, _, b = parse_chord(name)
    return lo + ((b - lo) % 12)


def expand_chart(chart):
    """['F', 'Bb C', ...] -> list of (start_beat, beats, chord)."""
    out = []
    for bar, cell in enumerate(chart):
        chords = cell.split()
        span = 4.0 / len(chords)
        for k, c in enumerate(chords):
            out.append((bar * 4.0 + k * span, span, c))
    return out


def melody(bars, start_bar=0, vel=0.8, transpose=0):
    """Bars of 'C5:.5 r:1 E5+G5:2' tokens; each bar must sum to 4 beats."""
    ev = []
    for i, bar in enumerate(bars):
        b = (start_bar + i) * 4.0
        total = 0.0
        for tok in bar.split():
            nm, d = tok.split(":")
            d = float(d)
            v = vel
            if nm.endswith("!"):
                nm = nm[:-1]
                v = min(1.0, vel * 1.2)
            if nm != "r":
                for part in nm.split("+"):
                    ev.append((b + total, d, note(part) + transpose, v))
            total += d
        if abs(total - 4.0) > 1e-6:
            raise ValueError("bar %d sums to %s beats: %s" % (start_bar + i, total, bar))
    return ev


# --------------------------------------------------------------------------
# sequencer
# --------------------------------------------------------------------------

class Track:
    def __init__(self, name, inst, level, pan=0.0, rev=0.0, dly=0.0, duck=0.0,
                 humanize=0.0, swing=0.0, vel_jitter=0.06, pan_jitter=0.0):
        self.name = name
        self.inst = inst
        self.level = level          # relative loudness target (LUFS) of the stem
        self.pan = pan
        self.rev = rev
        self.dly = dly
        self.duck = duck
        self.humanize = humanize    # timing std-dev in seconds
        self.swing = swing          # delay of off-beat 8ths, in beats
        self.vel_jitter = vel_jitter
        self.pan_jitter = pan_jitter
        self.events = []

    def add(self, events):
        self.events.extend(events)
        return self


class Song:
    def __init__(self, name, bpm, bars, target_lufs):
        self.name = name
        self.bpm = bpm
        self.bars = bars
        self.spb = 60.0 / bpm * SR
        self.N = int(round(bars * 4 * self.spb))
        self.sec_per_beat = 60.0 / bpm
        self.target = target_lufs
        self.tracks = []
        self.kicks = []

    def track(self, *a, **kw):
        tr = Track(*a, **kw)
        self.tracks.append(tr)
        return tr

    # ------------------------------------------------------------------
    def render_track(self, tr):
        N = self.N
        tail = int(7 * SR)
        buf = np.zeros((2, N + tail))
        r = rng(self.name, tr.name)
        cache = {}
        for (b, d, m, v) in sorted(tr.events, key=lambda e: (e[0], e[2])):
            bb = b
            if tr.swing and abs((b % 1.0) - 0.5) < 1e-6:
                bb += tr.swing
            off = r.normal(0.0, tr.humanize) if tr.humanize else 0.0
            start = int(round(bb * self.spb + off * SR)) % N
            vq = float(np.clip(round(v * (1 + r.uniform(-tr.vel_jitter, tr.vel_jitter)) * 40) / 40, 0.05, 1.0))
            dur = d * self.sec_per_beat
            key = (m, round(dur, 4), vq)
            sig = cache.get(key)
            if sig is None:
                sig = tr.inst(m, dur, vq)
                cache[key] = sig
            p = tr.pan + (r.uniform(-tr.pan_jitter, tr.pan_jitter) if tr.pan_jitter else 0.0)
            st = to_stereo(sig, p) if sig.ndim == 1 else sig
            L = min(st.shape[1], N + tail - start)
            buf[:, start:start + L] += st[:, :L]
        out = buf[:, :N].copy()
        out[:, :tail] += buf[:, N:N + tail]
        return out

    def duck_curve(self, depth, release=0.16):
        N = self.N
        imp = np.zeros(N)
        for b in self.kicks:
            imp[int(round(b * self.spb)) % N] = 1.0
        n = ns(release * 5)
        t = tvec(n)
        shape = (1 - np.exp(-t / 0.004)) * np.exp(-t / release)
        shape /= shape.max()
        d = convolve_circular(imp, shape)
        return 1.0 - depth * np.minimum(d, 1.0)

    def mixdown(self, reverb=None, rev_gain=1.0, delay_beats=0.75, delay_fb=0.36, dly_gain=1.0,
                verbose=True):
        N = self.N
        stems = {}
        rev_send = np.zeros(N)
        dly_send = np.zeros(N)
        bus = np.zeros((2, N))
        for tr in self.tracks:
            st = self.render_track(tr)
            if not np.any(st):
                continue
            L = lufs_integrated(st)
            st *= undb(tr.level - L)
            if tr.duck:
                st *= self.duck_curve(tr.duck)
            stems[tr.name] = st
            bus += st
            mono = 0.5 * (st[0] + st[1])
            rev_send += tr.rev * mono
            dly_send += tr.dly * mono
            if verbose:
                print("    %-10s notes %4d  stem %6.1f LUFS -> %6.1f" % (tr.name, len(tr.events), L, tr.level))
        # ping-pong delay (circular)
        if np.any(dly_send):
            D = int(round(delay_beats * self.spb))
            x = filt(dly_send, "hp", 350, 0.7, circular=True)
            x = filt(x, "lp", 4200, 0.7, circular=True)
            wet = np.zeros((2, N))
            for k in range(1, 7):
                wet[(k - 1) % 2] += delay_fb ** (k - 1) * np.roll(x, k * D)
            bus += dly_gain * wet
            rev_send += 0.3 * (wet[0] + wet[1]) * 0.5
        # reverb (circular convolution with the network's impulse response)
        if reverb is not None and np.any(rev_send):
            ir = reverb_ir(**reverb)
            wet = np.stack([convolve_circular(rev_send, ir[0]), convolve_circular(rev_send, ir[1])])
            bus += rev_gain * wet
        return bus, stems

    def master(self, bus, peak_db=-1.0):
        x = filt(bus, "hp", 28.0, 0.7071, circular=True)
        x = filt(x, "lowshelf", 85.0, 0.7, -3.0, circular=True)
        x = filt(x, "highshelf", 7000.0, 0.7, 2.0, circular=True)
        L = lufs_integrated(x)
        x = x * undb(self.target - L)
        # memoryless soft-knee limiter on peaks only
        T = 0.75
        a = np.abs(x)
        over = a > T
        x[over] = np.sign(x[over]) * (T + (1 - T) * np.tanh((a[over] - T) / (1 - T)))
        pk = np.max(np.abs(x))
        if pk > undb(peak_db):
            x *= undb(peak_db) / pk
        return x


# --------------------------------------------------------------------------
# instrument adapters: inst(midi, dur_seconds, vel) -> signal
# --------------------------------------------------------------------------

def _release(sig, dur, rel=0.07):
    n = len(sig)
    t = tvec(n)
    g = np.ones(n)
    m = t > dur
    g[m] = np.exp(-(t[m] - dur) / rel)
    keep = min(n, int((dur + rel * 6) * SR))
    return fade((sig * g)[:keep], 0.0, 0.005)


def i_marimba(bright=1.0, decay=1.0):
    return lambda m, d, v: I.marimba(float(hz(m)), v, bright, decay, seed=m)


def i_pluck(t60=1.2, bright=0.5, rel=0.08):
    return lambda m, d, v: _release(I.ks_pluck(float(hz(m)), dur=d + rel * 6, t60=t60, bright=bright,
                                               vel=v, seed=m), d, rel)


def i_glock():
    return lambda m, d, v: I.glock(float(hz(m)), v)


def i_kalimba():
    return lambda m, d, v: I.kalimba(float(hz(m)), v, seed=m)


def i_epiano(rel=0.2):
    return lambda m, d, v: I.epiano(float(hz(m)), d, v, rel)


def i_pad(bright=0.5, attack=0.35, release=0.9):
    return lambda m, d, v: I.pad(float(hz(m)), d, bright=bright, attack=attack, release=release,
                                 seed=m, vel=v)


def i_bass(bright=0.5):
    return lambda m, d, v: I.bass(float(hz(m)), d, v, bright)


def i_bass_pluck(bright=0.35):
    return lambda m, d, v: I.bass_pluck(float(hz(m)), d, v, bright)


def i_kick(tone=1.0):
    return lambda m, d, v: I.kick(v, tone, seed=m % 4)


def i_clap():
    return lambda m, d, v: I.clap(v, seed=m % 6)


def i_snap():
    return lambda m, d, v: I.snap(v, seed=m % 6)


def i_shaker():
    return lambda m, d, v: I.shaker(v, seed=m % 8)


def i_hat(open_=False):
    return lambda m, d, v: I.hat(v, open_=open_, seed=m % 8)


def i_tick():
    return lambda m, d, v: I.tick(v, pitch=1.0 if m % 2 == 0 else 0.8, seed=m % 4)


def i_wood():
    return lambda m, d, v: I.woodblock(float(hz(m)), v)


def i_crash():
    return lambda m, d, v: I.crash(v, tau=1.1, seed=m)


def i_riser():
    return lambda m, d, v: I.noise_riser(d, 350.0, 7000.0, 1.4, v, seed=m)


# --------------------------------------------------------------------------
# pattern helpers
# --------------------------------------------------------------------------

def hits(bars, beats, vel=0.8, m=0, accents=None):
    ev = []
    for bar in bars:
        for k, b in enumerate(beats):
            v = vel if accents is None else accents[k % len(accents)]
            ev.append((bar * 4.0 + b, 0.25, m + (bar * 7 + k) % 8, v))
    return ev


def grid(bars, step, vels, m=0):
    ev = []
    per = int(round(4.0 / step))
    for bar in bars:
        for k in range(per):
            v = vels[k % len(vels)]
            if v > 0:
                ev.append((bar * 4.0 + k * step, step, m + (bar * per + k) % 8, v))
    return ev


def chord_hits(chart_ev, lo, hi, pattern, vel=0.6, bars=None):
    """pattern: list of (offset_beats, dur_beats, vel_scale) applied per chord
    (offsets beyond the chord span are dropped)."""
    ev = []
    for (b0, span, ch) in chart_ev:
        if bars is not None and int(b0 // 4) not in bars:
            continue
        notes = voicing(ch, lo, hi)
        for off, d, vs in pattern:
            if off >= span - 1e-6:
                continue
            dd = min(d, span - off)
            for mm in notes:
                ev.append((b0 + off, dd, mm, vel * vs))
    return ev


def bass_line(chart_ev, pattern4, pattern2=None, lo=40, vel=0.85, bars=None):
    ev = []
    for (b0, span, ch) in chart_ev:
        if bars is not None and int(b0 // 4) not in bars:
            continue
        root = bass_note(ch, lo)
        pat = pattern4 if span > 2.5 else (pattern2 or pattern4)
        for off, d, iv, vs in pat:
            if off >= span - 1e-6:
                continue
            ev.append((b0 + off, min(d, span - off), root + iv, vel * vs))
    return ev


def arp(chart_ev, lo, hi, order, step=0.5, vel=0.5, bars=None, accent=1.15):
    """order: list of voicing indices (None = rest) cycled across each chord."""
    ev = []
    for (b0, span, ch) in chart_ev:
        if bars is not None and int(b0 // 4) not in bars:
            continue
        notes = voicing(ch, lo, hi)
        k = 0
        b = 0.0
        while b < span - 1e-6:
            o = order[k % len(order)]
            if o is not None:
                mm = notes[o % len(notes)] + 12 * (o // len(notes))
                ev.append((b0 + b, step, mm, vel * (accent if k == 0 else 1.0)))
            b += step
            k += 1
    return ev


def shift(ev, beats):
    return [(b + beats, d, m, v) for (b, d, m, v) in ev]


def only_bars(ev, bars):
    s = set(bars)
    return [e for e in ev if int(e[0] // 4) in s]


# --------------------------------------------------------------------------
# music_home: F major, 104 BPM, 28 bars, bouncy
# --------------------------------------------------------------------------

def song_home():
    s = Song("music_home", 104, 28, target_lufs=-16.0)
    chart = [
        "F", "Am7", "Bbmaj7", "C", "F", "Am7", "Bbmaj7 C", "F",                  # A  0-7
        "Bbmaj7", "C", "Am7", "Dm7", "Gm7", "C", "Am7 Dm7", "Gm7 C",              # B  8-15
        "Dm7", "Bbmaj7", "F", "C", "Dm7", "Bbmaj7", "Gm7", "Csus4 C",             # C 16-23 (breakdown)
        "Bbmaj7", "C", "Dm7", "Csus4 C",                                          # T 24-27 (turnaround)
    ]
    ch = expand_chart(chart)
    A, B, C, T = range(0, 8), range(8, 16), range(16, 24), range(24, 28)

    a_mel = [
        "r:.5 C5:.5 F5:.5 A5:.5 C6:1 A5:.5 F5:.5",
        "G5:.5 A5:.5 E5:1 C5:.5 E5:.5 r:1",
        "r:.5 D5:.5 F5:.5 A5:.5 G5:1 F5:.5 D5:.5",
        "E5:.5 G5:.5 C6:1.5 r:.5 G5:.5 E5:.5",
        "r:.5 C5:.5 F5:.5 A5:.5 C6:1 A5:.5 F5:.5",
        "G5:.5 A5:.5 C6:1 E6:.5 D6:.5 C6:1",
        "D6:.5 C6:.5 A5:.5 F5:.5 G5:.5 A5:.5 G5:.5 E5:.5",
        "F5:1.5 r:1.5 C5:.5 D5:.5",
    ]
    b_mel = [
        "F5:1 D5:.5 F5:.5 A5:1.5 r:.5",
        "G5:1 E5:.5 G5:.5 C6:1 A5:.5 G5:.5",
        "E5:1 C5:.5 E5:.5 G5:1.5 r:.5",
        "F5:.5 E5:.5 D5:.5 C5:.5 D5:1.5 r:.5",
        "D5:.5 F5:.5 G5:1 Bb5:.5 A5:.5 G5:1",
        "E5:.5 G5:.5 C6:1.5 r:.5 A5:.5 C6:.5",
        "C6:.5 A5:.5 E5:1 F5:.5 A5:.5 D6:1",
        "D6:.5 C6:.5 Bb5:.5 A5:.5 G5:1 r:1",
    ]
    c_mel = [
        "r:1 A5:.5 C6:.5 D6:1 C6:.5 A5:.5",
        "F5:2 r:2",
        "r:1 A5:.5 C6:.5 F6:1 E6:.5 C6:.5",
        "E6:.5 D6:.5 C6:1 r:2",
        "r:1 A5:.5 C6:.5 D6:1 C6:.5 A5:.5",
        "F6:1 D6:1 r:2",
        "Bb5:1 A5:1 G5:1 F5:1",
        "G5:2 r:2",
    ]
    t_mel = [
        "r:.5 D5:.5 F5:.5 A5:.5 C6:1 A5:.5 F5:.5",
        "G5:.5 E5:.5 G5:.5 C6:.5 E6:1 D6:.5 C6:.5",
        "D6:.5 C6:.5 A5:.5 F5:.5 A5:1 C6:1",
        "F5:.25 G5:.25 A5:.25 Bb5:.25 C6:.5 r:.5 E5:.25 G5:.25 C6:.5 r:1",
    ]

    s.track("marimba", i_marimba(1.0, 1.0), -19.0, pan=-0.08, rev=0.18, dly=0.16, humanize=0.003) \
        .add(melody(a_mel, 0, 0.85)).add(melody(t_mel, 24, 0.85))
    s.track("pluck", i_pluck(1.4, 0.55), -20.0, pan=0.1, rev=0.22, dly=0.2, humanize=0.003) \
        .add(melody(b_mel, 8, 0.8)).add(melody(c_mel, 16, 0.6))
    glk = [(b, d, m + 12, v) for (b, d, m, v) in melody(b_mel, 8, 0.5)]
    glk += [(b, d, m + 12, v) for (b, d, m, v) in melody(a_mel[4:], 4, 0.45)]
    s.track("glock", i_glock(), -29.0, pan=0.25, rev=0.3, dly=0.25, humanize=0.003).add(glk)

    s.track("arp", i_marimba(0.8, 0.8), -25.0, pan=-0.3, rev=0.25, dly=0.0, duck=0.2, humanize=0.003) \
        .add(arp(ch, 65, 79, [0, 1, 2, 3, 2, 1, 2, 3], 0.5, 0.55, bars=C))

    off = [(0.5, 0.35, 1.0), (1.5, 0.35, 0.85), (2.5, 0.35, 1.0), (3.5, 0.35, 0.85)]
    tres = [(0.0, 0.6, 1.0), (1.5, 0.6, 0.85), (3.0, 0.6, 0.9)]
    keys = chord_hits(ch, 57, 72, off, 0.55, bars=list(A) + list(T))
    keys += chord_hits(ch, 57, 72, tres, 0.55, bars=B)
    s.track("keys", i_epiano(0.15), -25.0, pan=0.2, rev=0.2, duck=0.25, humanize=0.002).add(keys)

    padv = chord_hits(ch, 55, 74, [(0.0, 3.9, 1.0)], 0.6, bars=list(B) + list(C) + list(T))
    s.track("pad", i_pad(0.45, 0.3, 0.8), -28.0, rev=0.35, duck=0.35).add(padv)

    bounce4 = [(0.0, 0.5, 0, 1.0), (0.75, 0.25, 0, 0.7), (1.5, 0.5, 12, 0.8), (2.0, 0.5, 0, 0.95),
               (2.75, 0.25, 0, 0.7), (3.0, 0.5, 7, 0.85), (3.5, 0.5, 12, 0.75)]
    bounce2 = [(0.0, 0.5, 0, 1.0), (0.75, 0.25, 0, 0.7), (1.5, 0.5, 12, 0.8)]
    long4 = [(0.0, 3.6, 0, 0.9)]
    pulse = [(k * 0.5, 0.4, 0, 0.75 + 0.03 * k) for k in range(8)]
    bl = bass_line(ch, bounce4, bounce2, lo=38, bars=list(A) + list(B) + list(T))
    bl += bass_line(ch, long4, [(0.0, 1.8, 0, 0.9)], lo=38, bars=range(16, 22))
    bl += bass_line(ch, pulse, pulse[:4], lo=38, bars=[22, 23])
    s.track("bass", i_bass(0.55), -21.0, rev=0.0, duck=0.3, humanize=0.002).add(bl)

    # drums
    kicks = []
    for bar in list(A) + list(B) + list(T):
        kicks += [bar * 4.0, bar * 4.0 + 2.0] + ([bar * 4.0 + 2.75] if bar % 2 == 1 else [])
    kicks += [bar * 4.0 for bar in range(16, 22)]
    kicks += [22 * 4.0 + k for k in range(4)] + [23 * 4.0 + k * 0.5 for k in range(8)]
    s.kicks = kicks
    s.track("kick", i_kick(1.0), -22.0).add([(b, 0.25, 0, 0.95) for b in kicks])

    claps = hits(list(A) + list(B) + list(T), [1.0, 3.0], 0.85)
    claps += [(27 * 4 + 3.5, 0.25, 3, 0.6), (27 * 4 + 3.75, 0.25, 4, 0.75)]
    claps += [(23 * 4 + k * 0.5, 0.25, k, 0.3 + 0.08 * k) for k in range(8)]
    s.track("clap", i_clap(), -26.0, pan=0.05, rev=0.3, humanize=0.002).add(claps)

    sh = grid(A, 0.5, [0.5, 0.85]) + grid(list(B) + list(T), 0.25, [0.45, 0.3, 0.85, 0.3]) \
        + grid(C, 0.5, [0.35, 0.6])
    s.track("shaker", i_shaker(), -30.0, pan=0.35, rev=0.1, humanize=0.004, pan_jitter=0.1).add(sh)
    s.track("hat", i_hat(True), -31.0, pan=-0.3, rev=0.1, humanize=0.002) \
        .add(hits(list(B) + list(T), [0.5, 1.5, 2.5, 3.5], 0.45))
    wood = [(b * 4 + 3.5, 0.25, note("A5") if b % 2 else note("E6"), 0.7) for b in (3, 7, 11, 19)]
    wood += [(b * 4 + 3.75, 0.25, note("C6"), 0.55) for b in (7, 15)]
    s.track("wood", i_wood(), -28.0, pan=0.4, rev=0.2).add(wood)
    s.track("crash", i_crash(), -30.0, pan=-0.2, rev=0.2).add([(0.0, 1, 1, 0.6), (8 * 4.0, 1, 2, 0.6),
                                                                 (24 * 4.0, 1, 3, 0.7)])
    s.track("riser", i_riser(), -30.0, rev=0.3).add([(22 * 4.0, 8.0, 1, 0.8)])
    return s


# --------------------------------------------------------------------------
# music_game: C major, 96 BPM, 32 bars, calm and sparse
# --------------------------------------------------------------------------

def song_game():
    s = Song("music_game", 96, 32, target_lufs=-18.0)
    chart = [
        "Cmaj7", "Am7", "Fmaj7", "Gsus4 G", "Cmaj7", "Am7", "Fmaj7", "Gsus4 G",    # S1 0-7
        "Cmaj7", "Am7", "Fmaj7", "Gsus4 G", "Cmaj7", "Am7", "Fmaj7", "Gsus4 G",    # S2 8-15
        "Fmaj7", "Em7", "Dm7", "Cmaj7", "Fmaj7", "Em7", "Dm7", "G7sus4",          # S3 16-23
        "Cmaj7", "Am7", "Fmaj7", "Gsus4 G", "Cmaj7", "Am7", "Fmaj7", "Gsus4 G",    # S4 24-31
    ]
    ch = expand_chart(chart)
    S1, S2, S3, S4 = range(0, 8), range(8, 16), range(16, 24), range(24, 32)
    SW = 0.04

    s2_mel = [
        "E5:.5 G5:.5 A5:1 G5:.5 E5:.5 r:1",
        "r:4",
        "A5:.5 C6:.5 D6:1 C6:.5 A5:.5 r:1",
        "G5:1.5 r:2.5",
        "E5:.5 G5:.5 A5:.5 C6:.5 D6:1 E6:1",
        "C6:2 r:2",
        "A5:.5 G5:.5 E5:.5 D5:.5 E5:1 r:1",
        "D5:2 r:2",
    ]
    s4_mel = [
        "E5:.5 G5:.5 A5:1 G5:.5 E5:.5 r:1",
        "r:2 A5:.5 G5:.5 E5:1",
        "A5:.5 C6:.5 D6:1 C6:.5 A5:.5 r:1",
        "G5:1.5 r:.5 D6:.5 B5:.5 G5:1",
        "E5:.5 G5:.5 A5:.5 C6:.5 D6:1 E6:1",
        "G6:1 E6:1 C6:2",
        "A5:.5 G5:.5 E5:.5 D5:.5 E5:1 G5:1",
        "D5:1 r:3",
    ]
    s3_mel = [
        "A5:1 C6:1 E6:2",
        "D6:1 B5:1 G5:2",
        "F5:1 A5:1 C6:1.5 r:.5",
        "B5:1 G5:1 E5:2",
        "A5:1 C6:1 F6:1 E6:1",
        "D6:1.5 B5:.5 G5:2",
        "A5:1 F5:1 D6:1 C6:1",
        "D6:1 C6:1 D6:2",
    ]
    resp = [
        "r:4", "r:2 C6:.5 A5:.5 E5:1", "r:4", "r:2 B5:.5 D6:.5 G5:1",
        "r:4", "r:2 E6:.5 C6:.5 A5:1", "r:4", "r:2 G5:.5 B5:.5 D6:1",
    ]
    s.track("marimba", i_marimba(0.9, 1.1), -21.0, pan=-0.1, rev=0.22, dly=0.18, humanize=0.004) \
        .add(melody(s2_mel, 8, 0.75)).add(melody(s4_mel, 24, 0.75))
    s.track("kalimba", i_kalimba(), -23.0, pan=0.15, rev=0.25, dly=0.15, humanize=0.004) \
        .add(melody(s3_mel, 16, 0.75)).add(melody(resp, 8, 0.6))
    arp_full = arp(ch, 60, 79, [0, None, 2, 1, None, 3, 2, None], 0.5, 0.5, bars=S1)
    arp_sparse = arp(ch, 60, 76, [0, None, None, 2, None, None, 1, None], 0.5, 0.42,
                     bars=list(S2) + list(S4))
    s.track("arp", i_kalimba(), -26.0, pan=0.3, rev=0.25, dly=0.1, duck=0.12, humanize=0.004,
            swing=SW).add(arp_full + arp_sparse)
    glk = [(29 * 4.0, 1.0, note("E6"), 0.5), (30 * 4.0 + 2, 1.0, note("G6"), 0.45),
           (25 * 4.0 + 2, 1.0, note("C7"), 0.4), (27 * 4.0, 1.0, note("D6"), 0.45)]
    s.track("glock", i_glock(), -30.0, pan=0.35, rev=0.35, dly=0.3).add(glk)

    two = [(0.0, 2.5, 1.0), (2.5, 1.5, 0.8)]
    keys = chord_hits(ch, 52, 69, two, 0.5, bars=list(S1) + list(S2) + list(S4))
    keys += chord_hits(ch, 52, 69, [(0.0, 3.8, 1.0)], 0.5, bars=S3)
    s.track("keys", i_epiano(0.3), -25.0, pan=-0.15, rev=0.28, duck=0.15, humanize=0.003).add(keys)
    padv = chord_hits(ch, 55, 72, [(0.0, 3.9, 1.0)], 0.55, bars=list(S3) + list(S4))
    s.track("pad", i_pad(0.3, 0.5, 1.0), -30.0, rev=0.4, duck=0.15).add(padv)

    calm4 = [(0.0, 1.5, 0, 1.0), (2.5, 0.75, 0, 0.8), (3.5, 0.5, 7, 0.7)]
    calm2 = [(0.0, 1.25, 0, 1.0), (1.5, 0.5, 0, 0.75)]
    bl = bass_line(ch, calm4, calm2, lo=40)
    s.track("bass", i_bass(0.35), -22.0, duck=0.15, humanize=0.003).add(bl)

    kicks = []
    for bar in range(32):
        if bar in S3:
            kicks += [bar * 4.0] + ([bar * 4.0 + 2.5] if bar % 2 == 1 else [])
        else:
            kicks += [bar * 4.0, bar * 4.0 + 2.5]
    s.kicks = kicks
    s.track("kick", i_kick(0.8), -25.0).add([(b, 0.25, 0, 0.85) for b in kicks])
    snaps = hits(list(range(4, 32)), [1.0, 3.0], 0.8)
    snaps += [(31 * 4 + 3.25, 0.25, 2, 0.45), (31 * 4 + 3.5, 0.25, 3, 0.55), (31 * 4 + 3.75, 0.25, 4, 0.65)]
    s.track("snap", i_snap(), -28.0, pan=0.1, rev=0.3, humanize=0.003).add(snaps)
    sh = grid([b for b in range(32) if b not in S3], 0.5, [0.35, 0.6]) + grid(S3, 0.5, [0.25, 0.42])
    s.track("shaker", i_shaker(), -32.0, pan=0.3, rev=0.1, humanize=0.004, swing=SW, pan_jitter=0.1).add(sh)
    wood = [(b * 4 + 3.5, 0.25, note("G5"), 0.6) for b in (7, 15, 23)]
    s.track("wood", i_wood(), -30.0, pan=-0.35, rev=0.25).add(wood)
    return s


# --------------------------------------------------------------------------
# music_tension: C major (same key as music_game), 128 BPM, 20 bars
# --------------------------------------------------------------------------

def song_tension():
    s = Song("music_tension", 128, 20, target_lufs=-16.0)
    chart = [
        "C", "G/B", "Am", "F",          # P1 0-3
        "C", "G/B", "Am", "F",          # P2 4-7
        "Dm7", "G", "Em7", "Am",        # P3 8-11
        "F", "G", "C", "Am",            # P4 12-15
        "F", "G", "F", "G",             # P5 16-19 build
    ]
    ch = expand_chart(chart)
    P1, P2, P3, P4, P5 = range(0, 4), range(4, 8), range(8, 12), range(12, 16), range(16, 20)

    p2 = [
        "G5:.5 E5:.5 G5:.5 A5:.5 C6:1 A5:.5 G5:.5",
        "D6:.5 C6:.5 A5:.5 G5:.5 A5:1 r:1",
        "E5:.5 A5:.5 C6:.5 E6:.5 D6:1 C6:.5 A5:.5",
        "C6:1 A5:.5 G5:.5 A5:1.5 r:.5",
    ]
    p4 = [
        "A5:.5 C6:.5 F6:.5 E6:.5 D6:1 C6:.5 A5:.5",
        "B5:.5 D6:.5 G6:.5 D6:.5 B5:1 A5:.5 G5:.5",
        "C6:.5 E6:.5 G6:.5 E6:.5 C6:1 D6:.5 E6:.5",
        "C6:1 A5:1 E6:1.5 r:.5",
    ]
    p5 = [
        "A5:.5 C6:.5 A5:.5 C6:.5 A5:.5 C6:.5 F6:1",
        "B5:.5 D6:.5 B5:.5 D6:.5 B5:.5 D6:.5 G6:1",
        "C6:.5 F6:.5 C6:.5 F6:.5 A6:1 G6:.5 F6:.5",
        "D6:.5 G6:.5 B6:.5 D7:.5 r:2",
    ]
    p3_glock = ["F6:2 E6:2", "D6:2 B5:2", "E6:2 G6:2", "A6:2 E6:2"]
    s.track("marimba", i_marimba(1.1, 0.8), -20.0, pan=-0.1, rev=0.15, dly=0.12, humanize=0.002) \
        .add(melody(p2, 4, 0.85)).add(melody(p4, 12, 0.9)).add(melody(p5, 16, 0.85))
    s.track("glock", i_glock(), -27.0, pan=0.3, rev=0.3, dly=0.2) \
        .add(melody(p3_glock, 8, 0.6)) \
        .add([(b, d, m + 12, v) for (b, d, m, v) in melody(p4, 12, 0.4)])
    ost = arp(ch, 60, 76, [0, 2, 1, 2, 3, 2, 1, 2], 0.5, 0.55, bars=list(P1) + list(P2) + list(P4) + list(P5))
    ost += arp(ch, 60, 76, [0, 1, 2, 3, 4, 3, 2, 1], 0.5, 0.55, bars=P3)
    s.track("pizz", i_pluck(0.35, 0.6, 0.05), -24.0, pan=0.25, rev=0.15, duck=0.2, humanize=0.002).add(ost)
    padv = chord_hits(ch, 55, 72, [(0.0, 3.9, 1.0)], 0.5, bars=list(P3) + list(P4) + list(P5))
    s.track("pad", i_pad(0.45, 0.2, 0.6), -28.0, rev=0.3, duck=0.4).add(padv)

    pulse = [(k * 0.5, 0.4, 12 if k % 2 else 0, 1.0 if k % 2 == 0 else 0.8) for k in range(8)]
    bl = bass_line(ch, pulse, lo=40)
    s.track("bass", i_bass(0.6), -20.0, duck=0.35, humanize=0.0015).add(bl)

    kicks = []
    for bar in range(20):
        kicks += [bar * 4.0 + k for k in range(4)]
    kicks += [19 * 4.0 + 2.5, 19 * 4.0 + 3.5]
    s.kicks = kicks
    s.track("kick", i_kick(1.1), -21.0).add([(b, 0.25, 0, 0.95 if b % 1 == 0 else 0.7) for b in kicks])
    claps = hits(list(P2) + list(P3) + list(P4) + list(P5), [1.0, 3.0], 0.85)
    claps += [(19 * 4.0 + 2 + k * 0.25, 0.25, k, 0.3 + 0.07 * k) for k in range(8) if k not in (4,)]
    s.track("clap", i_clap(), -25.0, rev=0.25, humanize=0.002).add(claps)
    hat_ev = grid(P1, 0.5, [0.7, 0.45]) + grid(list(P2) + list(P3) + list(P4) + list(P5), 0.25, [0.8, 0.35, 0.55, 0.35])
    s.track("hats", i_hat(False), -27.0, pan=0.3, rev=0.05, humanize=0.002, pan_jitter=0.05).add(hat_ev)
    s.track("ohat", i_hat(True), -31.0, pan=-0.3, rev=0.1).add(hits(list(P3) + list(P4), [0.5, 1.5, 2.5, 3.5], 0.5))
    ticks = [(b * 4.0 + k, 0.25, k, 0.7 if k % 2 == 0 else 0.55) for b in list(P1) + list(P5) for k in range(4)]
    s.track("tick", i_tick(), -28.0, pan=-0.25, rev=0.1).add(ticks)
    s.track("riser", i_riser(), -29.0, rev=0.3).add([(19 * 4.0, 4.0, 2, 0.9)])
    s.track("crash", i_crash(), -31.0, pan=0.2, rev=0.2).add([(0.0, 1, 1, 0.6), (8 * 4.0, 1, 2, 0.6),
                                                                 (16 * 4.0, 1, 3, 0.6)])
    return s


REVERB = dict(room=0.72, damp=0.45, size=1.0, length=2.6, predelay=0.02, hp=250.0, lp=8000.0)

SONGS = {
    "music_home": (song_home, dict(rev_gain=1.0, dly_gain=0.9, delay_beats=0.75)),
    "music_game": (song_game, dict(rev_gain=1.1, dly_gain=0.9, delay_beats=0.75)),
    "music_tension": (song_tension, dict(rev_gain=0.8, dly_gain=0.8, delay_beats=0.75)),
}


def render(name, verbose=True):
    fn, kw = SONGS[name]
    song = fn()
    bus, _ = song.mixdown(reverb=REVERB, verbose=verbose, **kw)
    out = song.master(bus)
    return song, out
