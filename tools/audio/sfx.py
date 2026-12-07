"""Sound effects for Cubie Gates.

Each effect is a function that returns a raw mono signal. `render(name)`
adds optional reverb, removes DC, trims leading silence (no latency),
normalises to a per-category loudness target (capped at -1 dBFS peak),
trims the tail and applies click-free fades.
"""

import numpy as np

import instruments as I
from dsp import (SR, TWO_PI, Mix, bell_curve, convolve, dc_block, env_adsr,
                 env_exp, env_points, fade, filt, hz, idx, loudness_short_max,
                 nhz, note, ns, phase_of, ramp_in, reverb_mono_ir, rng, sat,
                 saw_lp, square_lp, svf, tvec, undb, white)

SFX = {}

# Loudness targets (max 200 ms K-weighted loudness, LUFS-like scale).
# Quieter for UI / repeated sounds, louder for rewards and wins.
TINY, UI, UI2, GAME, FEAT, BIG, WIN = -33.0, -24.0, -21.0, -18.0, -16.0, -14.5, -13.0


def sfx(name, target, reverb=0.0, room="small", drive=0.0):
    def deco(fn):
        SFX[name] = dict(fn=fn, target=target, reverb=reverb, room=room, drive=drive)
        return fn
    return deco


ROOMS = {
    "small": dict(room=0.35, damp=0.5, size=0.5, length=0.6, predelay=0.004, hp=250.0, lp=9000.0),
    "bright": dict(room=0.45, damp=0.3, size=0.7, length=1.0, predelay=0.008, hp=400.0, lp=12000.0),
    "hall": dict(room=0.6, damp=0.4, size=0.9, length=1.5, predelay=0.012, hp=200.0, lp=9000.0),
}

# Final length of each effect (seconds). Longer material is faded out
# naturally over the last part so every SFX stays short and snappy.
MAX_LEN = {
    "ui_click": 0.07, "ui_back": 0.12, "ui_toggle": 0.12, "popup_open": 0.3, "popup_close": 0.25,
    "swipe": 0.24, "level_start": 1.0, "cubie_pick": 0.17, "cubie_drop": 0.24, "cubie_bump": 0.34,
    "cubie_step": 0.035, "portal_exit": 0.75, "portal_close": 0.5, "combo_1": 0.5, "combo_2": 0.55,
    "combo_3": 0.65, "combo_4": 0.75, "combo_5": 0.95, "coin_fly": 0.3, "coin_collect": 0.45,
    "star_1": 0.7, "star_2": 0.75, "star_3": 1.0, "win_fanfare": 2.6, "lose_sting": 1.8,
    "timer_tick": 0.06, "timer_warning": 0.45, "freeze": 1.0, "hammer": 0.45, "magnet": 0.85,
    "hint": 0.9, "unlock": 0.75, "purchase": 0.8, "spin_tick": 0.03, "spin_win": 1.6,
    "chest_open": 1.6, "ice_crack": 0.45, "lock_open": 0.55, "paint_splash": 0.4, "bomb_tick": 0.07,
    "bomb_poof": 0.65, "shutter_open": 0.55, "error": 0.33, "reward": 1.6,
}

PENTA_HI = [note(x) for x in "C7 D7 E7 G7 A7 C8".split()]
PENTA_MID = [note(x) for x in "C6 D6 E6 G6 A6 C7 D7 E7".split()]


# --------------------------------------------------------------------------
# building blocks
# --------------------------------------------------------------------------

def lay(*parts):
    """Sum (signal, gain) pairs of different lengths, all starting at 0."""
    n = max(len(p[0]) for p in parts)
    out = np.zeros(n)
    for sig, g in parts:
        out[:len(sig)] += g * sig
    return out


def whoosh(dur, f0, f1, q=1.5, peak=0.35, seed="w", swirl=0.0, swirl_rate=12.0,
           air=0.25, shape=1.5):
    r = rng("whoosh", seed)
    n = ns(dur)
    t = tvec(n)
    fc = f0 * (f1 / f0) ** (t / dur)
    if swirl:
        fc = fc * (1.0 + swirl * np.sin(TWO_PI * swirl_rate * t))
    nz = white(n, r)
    body = svf(nz, fc, q, "bp")
    hiss = svf(nz, np.minimum(fc * 2.3, 16000), 0.8, "bp") * air
    env = bell_curve(n, peak * dur, shape, max(dur * (1 - peak) / 3.2, 0.005))
    return fade((body + hiss) * env, 0.001, 0.012)


def bubble(f0=500.0, f1=1800.0, dur=0.06, tau=0.022):
    n = ns(dur)
    t = tvec(n)
    f = f0 * (f1 / f0) ** np.clip(t / dur, 0, 1)
    return fade(np.sin(phase_of(f, n)) * env_exp(n, tau, 0.0006), 0.0, 0.004)


def thud(f0, f1, tau_f=0.015, tau_a=0.05, harm=0.35):
    n = ns(tau_a * 6)
    t = tvec(n)
    f = f1 + (f0 - f1) * np.exp(-t / tau_f)
    ph = phase_of(f, n)
    return (np.sin(ph) + harm * np.sin(2 * ph)) * env_exp(n, tau_a, 0.0012)


def metal_click(f1, f2, seed, tau=0.006, body=0.0):
    r = rng("mclick", seed)
    n = ns(0.06)
    burst = np.zeros(n)
    m = ns(0.002)
    burst[:m] = white(m, r) * np.exp(-tvec(m) / 0.0005)
    a = filt(burst, "bp", f1, 9.0)
    b = filt(burst, "bp", f2, 12.0)
    t = tvec(n)
    sig = (a + 0.8 * b) * 6.0 * np.exp(-t / tau) + 0.5 * filt(burst, "hp", 4000)
    if body:
        sig += body * np.sin(TWO_PI * 900 * t) * np.exp(-t / 0.006)
    return sig


def coin_ping(f, tau=0.15, detune=4.0, seed=0):
    n = ns(tau * 5 + 0.01)
    t = tvec(n)
    I_ = 1.1 * np.exp(-t / (tau * 0.3))
    a = np.sin(TWO_PI * f * t + I_ * np.sin(TWO_PI * f * t))
    b = np.sin(TWO_PI * (f + detune) * t)
    sig = (0.6 * a + 0.4 * b) * np.exp(-t / tau)
    if 2.76 * f < 0.44 * SR:
        sig += 0.3 * np.sin(TWO_PI * 2.76 * f * t) * np.exp(-t / (tau * 0.15))
    r = rng("coin", seed, round(f))
    m = ns(0.004)
    sig[:m] += 0.25 * filt(white(m, r), "hp", 5000) * np.exp(-tvec(m) / 0.0012)
    return sig * ramp_in(n, 0.0005)


def sparkle(r, count, t0, t1, pool=PENTA_HI, tau=(0.08, 0.2), g0=1.0, g1=0.3,
            bright=0.7, power=1.4, kind="bar"):
    mix = Mix()
    us = np.sort(r.random(count)) ** power
    for u in us:
        t = t0 + (t1 - t0) * u
        f = float(hz(pool[r.integers(len(pool))])) * 2 ** (r.uniform(-6, 6) / 1200)
        g = (g0 + (g1 - g0) * u) * r.uniform(0.6, 1.0)
        if kind == "coin":
            p = coin_ping(f, tau=r.uniform(*tau), seed=int(r.integers(1 << 30)))
        else:
            p = I.bar_chime(f, tau=r.uniform(*tau), bright=bright)
        mix.add(p, t, g)
    return mix.out()


def shimmer(dur, seed, f=7000.0, rate=28.0, peak=0.1):
    r = rng("shimmer", seed)
    n = ns(dur)
    nz = filt(white(n, r), "hp", f, 0.7)
    flutter = np.abs(filt(white(n, r), "lp", rate, 0.7))
    flutter /= np.max(flutter) + 1e-9
    return nz * flutter * bell_curve(n, peak, 1.0, dur / 4)


def chirp_tone(f0, f1, dur, tau_a, kind="log"):
    n = ns(dur)
    t = tvec(n)
    if kind == "log":
        f = f0 * (f1 / f0) ** (t / dur)
    else:
        f = f0 + (f1 - f0) * t / dur
    return np.sin(phase_of(f, n)) * env_exp(n, tau_a, 0.001)


# --------------------------------------------------------------------------
# UI
# --------------------------------------------------------------------------

@sfx("ui_click", UI)
def ui_click():
    n = ns(0.07)
    t = tvec(n)
    f = 1150 + 900 * np.exp(-t / 0.006)
    body = np.sin(phase_of(f, n)) * np.exp(-t / 0.016)
    roundness = 0.45 * np.sin(TWO_PI * 380 * t) * np.exp(-t / 0.010)
    r = rng("ui_click")
    m = ns(0.004)
    clk = np.zeros(n)
    clk[:m] = filt(white(m, r), "hp", 3000) * np.exp(-tvec(m) / 0.0008)
    return (body + roundness + 0.3 * clk) * ramp_in(n, 0.0004)


@sfx("ui_back", UI)
def ui_back():
    mix = Mix()
    for t0, fa, fb, tau, g in ((0.0, 1050, 820, 0.014, 1.0), (0.045, 760, 540, 0.026, 0.9)):
        n = ns(0.08)
        t = tvec(n)
        f = fb + (fa - fb) * np.exp(-t / 0.008)
        s = np.sin(phase_of(f, n)) * np.exp(-t / tau) + 0.35 * np.sin(TWO_PI * fb * 0.5 * t) * np.exp(-t / 0.01)
        mix.add(s * ramp_in(n, 0.0005), t0, g)
    return mix.out()


@sfx("ui_toggle", UI)
def ui_toggle():
    mix = Mix()
    n = ns(0.05)
    t = tvec(n)
    tick1 = np.sin(TWO_PI * 900 * t) * np.exp(-t / 0.006) + 0.4 * np.sin(TWO_PI * 2300 * t) * np.exp(-t / 0.002)
    mix.add(tick1 * ramp_in(n, 0.0004), 0.0, 0.8)
    n = ns(0.09)
    t = tvec(n)
    f = 1900 - 600 * np.exp(-t / 0.012)
    blip = np.sin(phase_of(f, n)) * env_exp(n, 0.022, 0.0008)
    mix.add(blip, 0.034, 1.0)
    mix.add(I.tick(0.35, pitch=1.2), 0.034)
    return mix.out()


@sfx("popup_open", UI2)
def popup_open():
    n = ns(0.3)
    t = tvec(n)
    f = 280 + 700 * (1 - np.exp(-t / 0.045))
    ph = phase_of(f, n)
    bloop = (np.sin(ph) + 0.18 * np.sin(2 * ph)) * bell_curve(n, 0.012, 1.0, 0.06)
    mix = Mix()
    mix.add(bloop, 0.0, 1.0)
    mix.add(whoosh(0.22, 700, 4200, q=1.2, peak=0.35, seed="popup_open"), 0.0, 0.35)
    mix.add(I.bar_chime(nhz("C7"), tau=0.09, bright=0.6), 0.05, 0.16)
    mix.add(I.bar_chime(nhz("G7"), tau=0.08, bright=0.5), 0.085, 0.12)
    return mix.out()


@sfx("popup_close", UI2)
def popup_close():
    n = ns(0.24)
    t = tvec(n)
    f = 300 + 650 * np.exp(-t / 0.05)
    ph = phase_of(f, n)
    bloop = (np.sin(ph) + 0.15 * np.sin(2 * ph)) * bell_curve(n, 0.008, 1.0, 0.05)
    mix = Mix()
    mix.add(bloop, 0.0, 1.0)
    mix.add(whoosh(0.18, 3600, 700, q=1.2, peak=0.25, seed="popup_close"), 0.0, 0.3)
    mix.add(thud(240, 150, 0.01, 0.03), 0.07, 0.4)
    return mix.out()


@sfx("swipe", UI2)
def swipe():
    return whoosh(0.24, 600, 3800, q=1.4, peak=0.3, seed="swipe", air=0.35)


@sfx("level_start", FEAT, reverb=0.25, room="bright")
def level_start():
    mix = Mix()
    names = ["C5", "E5", "G5", "C6"]
    for i, nm in enumerate(names):
        f = nhz(nm)
        last = i == len(names) - 1
        m = I.marimba(f, 0.9, bright=1.1, decay=1.4 if last else 0.8)
        b = I.fm_bell(f * 2, ratio=3.5, index=1.5, itau=0.08, tau=0.6 if last else 0.25)
        mix.add(lay((m, 0.6), (b, 0.35)), i * 0.07, 0.7 + 0.1 * i)
    mix.add(I.bar_chime(nhz("C7"), tau=0.5, bright=0.8), 0.21, 0.25)
    mix.add(I.bar_chime(nhz("G7"), tau=0.4), 0.26, 0.15)
    mix.add(whoosh(0.3, 500, 5000, q=1.0, peak=0.75, seed="level_start"), 0.0, 0.22)
    mix.add(shimmer(0.6, "level_start", peak=0.05), 0.21, 0.06)
    return mix.out()


# --------------------------------------------------------------------------
# Cubies
# --------------------------------------------------------------------------

@sfx("cubie_pick", GAME)
def cubie_pick():
    n = ns(0.17)
    t = tvec(n)
    f = 210 + 320 * (1 - np.exp(-t / 0.035))
    f = f * (1 + 0.05 * np.exp(-t / 0.05) * np.sin(TWO_PI * 26 * t))
    ph = phase_of(f, n)
    tone = (np.sin(ph) + 0.25 * np.sin(2 * ph) + 0.08 * np.sin(3 * ph)) * bell_curve(n, 0.012, 1.0, 0.045)
    r = rng("cubie_pick")
    squish = svf(white(n, r), 700 + 1100 * (1 - np.exp(-t / 0.03)), 3.0, "bp") * bell_curve(n, 0.008, 1.0, 0.02)
    return sat(tone + 0.5 * squish, 1.2)


@sfx("cubie_drop", GAME)
def cubie_drop():
    n = ns(0.24)
    t = tvec(n)
    f = 140 + 200 * np.exp(-t / 0.022)
    ph = phase_of(f, n)
    body = (np.sin(ph) + 0.55 * np.sin(2 * ph) + 0.3 * np.sin(3 * ph)) * env_exp(n, 0.06, 0.0015)
    wob = 1 + 0.35 * np.exp(-t / 0.06) * np.sin(TWO_PI * 21 * t)
    jf = 390 * (1 + 0.08 * np.exp(-t / 0.05) * np.sin(TWO_PI * 21 * t))
    jelly = np.sin(phase_of(jf, n)) * bell_curve(n, 0.01, 1.0, 0.05)
    r = rng("cubie_drop")
    nz = white(n, r)
    thump = filt(nz, "lp", 700) * env_exp(n, 0.012, 0.0008)
    plop = svf(nz, 620, 4.0, "bp") * env_exp(n, 0.03, 0.002)
    return sat((body * wob + 0.65 * jelly + 0.35 * thump + 0.5 * plop) * 1.5, 1.0)



@sfx("cubie_bump", GAME)
def cubie_bump():
    n = ns(0.34)
    t = tvec(n)
    glide = 170 + 230 * (1 - np.exp(-t / 0.05))
    vib = 1 + 0.10 * np.exp(-t / 0.12) * np.sin(TWO_PI * 17 * t)
    f = glide * vib
    ph = phase_of(f, n)
    raw = (np.sin(ph) + 0.6 * np.sin(2 * ph) + 0.4 * np.sin(3 * ph)
           + 0.25 * np.sin(4 * ph) + 0.12 * np.sin(5 * ph))
    twang = svf(raw, 900 + 500 * np.sin(TWO_PI * 17 * t) * np.exp(-t / 0.1), 2.5, "bp")
    tone = (0.6 * np.sin(ph) + 0.8 * twang) * bell_curve(n, 0.006, 1.0, 0.09)
    return lay((tone, 1.0), (thud(160, 90, 0.01, 0.02), 0.5))


@sfx("cubie_step", TINY)
def cubie_step():
    n = ns(0.035)
    t = tvec(n)
    s = (np.sin(TWO_PI * 1750 * t) * np.exp(-t / 0.005)
         + 0.35 * np.sin(TWO_PI * 2900 * t) * np.exp(-t / 0.0025)
         + 0.4 * np.sin(TWO_PI * 600 * t) * np.exp(-t / 0.006))
    return filt(s * ramp_in(n, 0.0005), "lp", 5000)


# --------------------------------------------------------------------------
# portals
# --------------------------------------------------------------------------

@sfx("portal_exit", FEAT, reverb=0.22, room="bright")
def portal_exit():
    r = rng("portal_exit")
    mix = Mix()
    mix.add(whoosh(0.42, 450, 5200, q=2.2, peak=0.3, seed="portal_exit", swirl=0.18,
                   swirl_rate=15, air=0.3), 0.0, 0.55)
    n = ns(0.3)
    t = tvec(n)
    f = 380 * (1600 / 380) ** np.clip(t / 0.22, 0, 1) * (1 + 0.03 * np.sin(TWO_PI * 15 * t))
    mix.add(np.sin(phase_of(f, n)) * bell_curve(n, 0.1, 1.0, 0.05), 0.0, 0.16)
    mix.add(bubble(700, 1500, 0.04, 0.018), 0.0, 0.35)
    mix.add(bubble(520, 2300, 0.055, 0.03), 0.12, 0.9)
    mix.add(metal_click(3000, 5200, "portal"), 0.12, 0.08)
    mix.add(sparkle(r, 9, 0.0, 0.5, tau=(0.1, 0.22), g0=0.4, g1=0.12), 0.13, 1.0)
    mix.add(shimmer(0.5, "portal_exit", peak=0.08), 0.12, 0.06)
    return mix.out()


@sfx("portal_close", GAME, reverb=0.12)
def portal_close():
    mix = Mix()
    mix.add(whoosh(0.36, 3800, 380, q=2.0, peak=0.15, seed="portal_close", swirl=0.15,
                   swirl_rate=11), 0.0, 0.5)
    n = ns(0.4)
    t = tvec(n)
    f = 150 + 300 * np.exp(-t / 0.05)
    thoomp = sat(np.sin(phase_of(f, n)) * env_exp(n, 0.08, 0.002) * 1.3, 1.0)
    mix.add(thoomp, 0.14, 0.7)
    mix.add(I.fm_bell(nhz("G6"), index=1.0, itau=0.05, tau=0.15), 0.0, 0.12)
    mix.add(I.fm_bell(nhz("C6"), index=1.0, itau=0.05, tau=0.2), 0.07, 0.12)
    return mix.out()


# --------------------------------------------------------------------------
# combos (rising pentatonic chimes, brighter each step)
# --------------------------------------------------------------------------

COMBO_RUNS = {
    1: ["E5", "G5"],
    2: ["G5", "A5", "C6"],
    3: ["A5", "C6", "D6", "E6"],
    4: ["C6", "D6", "E6", "G6"],
    5: ["D6", "E6", "G6", "A6", "C7"],
}


def _combo(level):
    r = rng("combo", level)
    mix = Mix()
    names = COMBO_RUNS[level]
    step = 0.045
    for i, nm in enumerate(names):
        f = nhz(nm)
        last = i == len(names) - 1
        tau = (0.32 + 0.08 * level) if last else 0.12
        bell = I.fm_bell(f, ratio=3.5, index=1.0 + 0.35 * level, itau=0.05 + 0.02 * level, tau=tau)
        mar = I.marimba(f, 0.8, bright=1.0, decay=0.8)
        parts = [(bell, 0.6), (mar, 0.4)]
        if level >= 3:
            parts.append((I.bar_chime(2 * f, tau=tau * 0.7, bright=0.5 + 0.15 * level), 0.12 * (level - 2)))
        mix.add(lay(*parts), i * step, 0.65 + (0.35 if last else 0.0))
    tl = (len(names) - 1) * step
    if level >= 4:
        mix.add(sparkle(r, 3 * (level - 3) + 2, 0.0, 0.35, tau=(0.08, 0.18), g0=0.18, g1=0.08), tl + 0.02)
    if level >= 3:
        mix.add(shimmer(0.4 + 0.1 * level, "combo%d" % level, peak=0.03), tl, 0.03 * (level - 2))
    if level == 5:
        for k, nm in enumerate(["C7", "E7", "G7"]):
            mix.add(I.bar_chime(nhz(nm), tau=0.6, bright=0.9), tl + 0.012 * k, 0.12)
    return mix.out()


for _lvl, _tgt in zip(range(1, 6), (-18.5, -17.5, -16.5, -15.5, -14.5)):
    sfx("combo_%d" % _lvl, _tgt, reverb=0.14 + 0.03 * _lvl, room="bright")(
        (lambda lv: (lambda: _combo(lv)))(_lvl))


# --------------------------------------------------------------------------
# coins & stars
# --------------------------------------------------------------------------

@sfx("coin_fly", UI2)
def coin_fly():
    mix = Mix()
    mix.add(whoosh(0.2, 1500, 6500, q=2.5, peak=0.25, seed="coin_fly", air=0.4), 0.0, 0.5)
    mix.add(chirp_tone(1800, 3200, 0.1, 0.04), 0.0, 0.15)
    mix.add(I.bar_chime(nhz("E7"), tau=0.05, bright=0.4), 0.06, 0.15)
    return mix.out()


@sfx("coin_collect", GAME, reverb=0.1, room="bright")
def coin_collect():
    mix = Mix()
    mix.add(coin_ping(nhz("D6"), tau=0.05, seed=1), 0.0, 0.7)
    mix.add(coin_ping(nhz("A6"), tau=0.2, seed=2), 0.065, 1.0)
    mix.add(I.bar_chime(nhz("A7"), tau=0.08, bright=0.3), 0.07, 0.08)
    return mix.out()


STAR_ROOTS = {1: "C6", 2: "E6", 3: "G6"}


def _star(level):
    r = rng("star", level)
    f = nhz(STAR_ROOTS[level])
    mix = Mix()
    mix.add(shimmer(0.35, "star%d" % level, f=5000, peak=0.004), 0.0, 0.25)
    mix.add(I.fm_bell(f, ratio=3.5, index=1.6, itau=0.1, tau=0.55), 0.0, 0.7)
    mix.add(I.fm_bell(f * 1.5, ratio=3.5, index=1.2, itau=0.08, tau=0.45), 0.03, 0.25)
    mix.add(I.bar_chime(2 * f, tau=0.35, bright=0.8), 0.0, 0.3)
    mix.add(sparkle(r, 3 + level, 0.0, 0.32, tau=(0.08, 0.2), g0=0.22, g1=0.1), 0.03)
    if level == 3:
        mix.add(whoosh(0.2, 1500, 7000, q=1.0, peak=0.1, seed="star3"), 0.0, 0.18)
        for k, nm in enumerate(["C6", "E6", "G6", "C7"]):
            mix.add(I.fm_bell(nhz(nm), index=0.8, itau=0.12, tau=0.8), 0.05 + 0.015 * k, 0.14)
    return mix.out()


for _lvl, _tgt in zip(range(1, 4), (-16.5, -15.5, -14.5)):
    sfx("star_%d" % _lvl, _tgt, reverb=0.2 + 0.04 * _lvl, room="bright")(
        (lambda lv: (lambda: _star(lv)))(_lvl))


# --------------------------------------------------------------------------
# win / lose
# --------------------------------------------------------------------------

@sfx("win_fanfare", WIN, reverb=0.22, room="hall")
def win_fanfare():
    r = rng("win")
    mix = Mix()
    lead = [(0.00, "G4", 0.09), (0.10, "C5", 0.09), (0.20, "E5", 0.09), (0.30, "G5", 0.24),
            (0.60, "E5", 0.09), (0.70, "G5", 0.09), (0.80, "C6", 1.15)]
    for t0, nm, d in lead:
        f = nhz(nm)
        last = t0 >= 0.8
        mix.add(I.brass(f, d, vel=1.0 if last else 0.9, vibrato=14 if last else 0.0), t0, 0.5)
        mix.add(I.marimba(f, 0.85, bright=1.1), t0, 0.32)
    for t0, chord, d in ((0.30, ["C5", "E5"], 0.24), (0.80, ["C5", "E5", "G5"], 1.15)):
        for nm in chord:
            mix.add(I.brass(nhz(nm), d, vel=0.75, vibrato=8 if d > 1 else 0.0), t0, 0.22)
    for t0, nm, d in ((0.0, "C3", 0.25), (0.30, "G2", 0.25), (0.60, "G2", 0.1), (0.80, "C3", 1.2)):
        mix.add(I.bass(nhz(nm), d, vel=0.9, bright=0.6), t0, 0.45)
    mix.add(I.kick(0.6), 0.0)
    mix.add(I.kick(0.6), 0.30)
    mix.add(I.kick(1.0), 0.80)
    mix.add(I.clap(0.35, seed=1), 0.60)
    mix.add(I.clap(0.3, seed=2), 0.70)
    mix.add(I.crash(0.35, tau=0.8), 0.80)
    for k, nm in enumerate(["C7", "E7", "G7", "C8"]):
        mix.add(I.bar_chime(nhz(nm), tau=0.35, bright=0.7), 0.82 + 0.05 * k, 0.2)
    mix.add(sparkle(r, 9, 0.0, 1.0, tau=(0.1, 0.25), g0=0.16, g1=0.05), 1.0)
    mix.add(I.fm_bell(nhz("C6"), index=1.4, itau=0.15, tau=1.0), 0.80, 0.18)
    mix.add(I.fm_bell(nhz("G6"), index=1.2, itau=0.15, tau=0.9), 0.80, 0.14)
    return mix.out()


@sfx("lose_sting", -17.5, reverb=0.15, room="hall")
def lose_sting():
    mix = Mix()
    notes = [(0.00, "G4", 0.26), (0.33, "F#4", 0.26), (0.66, "F4", 0.26), (0.99, "E4", 0.75)]
    for t0, nm, d in notes:
        last = t0 > 0.9
        f = nhz(nm)
        s = I.trombone(f, d, vel=0.7, wah=1.0, vibrato=22.0 if last else 0.0, droop=-60.0 if last else 0.0)
        mix.add(s, t0, 1.0)
        n = len(s)
        t = tvec(n)
        sub = np.sin(TWO_PI * f / 2 * t) * env_adsr(n, 0.04, 0.3, 0.8, 0.08, d)
        mix.add(sub, t0, 0.18)
    return filt(mix.out(), "lp", 3000, 0.7)


# --------------------------------------------------------------------------
# timer
# --------------------------------------------------------------------------

@sfx("timer_tick", UI)
def timer_tick():
    n = ns(0.06)
    t = tvec(n)
    body = np.sin(TWO_PI * 700 * t) * np.exp(-t / 0.008)
    return lay((I.tick(1.0), 1.0), (body * ramp_in(n, 0.0004), 0.25))


def _heart(f_end, seed):
    n = ns(0.2)
    t = tvec(n)
    f = f_end + 70 * np.exp(-t / 0.018)
    ph = phase_of(f, n)
    s = (0.55 * np.sin(ph) + 0.8 * np.sin(2 * ph) + 0.6 * np.sin(3 * ph) + 0.35 * np.sin(4 * ph)
         + 0.2 * np.sin(5 * ph)) * env_exp(n, 0.055, 0.003)
    r = rng("heart", seed)
    nz = white(n, r)
    s += 0.2 * filt(nz, "lp", 400) * env_exp(n, 0.01, 0.002)
    s += 0.9 * svf(nz, 330, 5.0, "bp") * env_exp(n, 0.025, 0.002)
    # muffled "knock" resonances so the beat reads on small phone speakers
    knock = sum(a * np.sin(TWO_PI * fr * t) for fr, a in ((190, 1.0), (340, 0.8), (560, 0.45)))
    s += 0.9 * knock * env_exp(n, 0.03, 0.003)
    return s


@sfx("timer_warning", GAME, drive=1.3)
def timer_warning():
    mix = Mix()
    mix.add(_heart(68, 1), 0.0, 1.0)
    mix.add(_heart(80, 2), 0.19, 0.72)
    return mix.out()


# --------------------------------------------------------------------------
# boosters
# --------------------------------------------------------------------------

@sfx("freeze", GAME, reverb=0.3, room="bright")
def freeze():
    r = rng("freeze")
    mix = Mix()
    mix.add(whoosh(0.7, 1800, 7500, q=1.2, peak=0.15, seed="freeze", air=0.5), 0.0, 0.35)
    mix.add(sparkle(r, 12, 0.0, 0.6, pool=[note(x) for x in "C7 D7 E7 G7 A7 C8".split()],
                    tau=(0.15, 0.35), g0=0.45, g1=0.15, bright=1.0, power=1.6))
    crack = np.zeros(ns(0.5))
    for tt in r.uniform(0.0, 0.45, 25):
        i = idx(tt)
        m = ns(0.001)
        crack[i:i + m] += r.uniform(0.1, 0.3) * white(m, r)[:len(crack[i:i + m])]
    mix.add(filt(crack, "hp", 5000), 0.0, 0.5)
    n = ns(0.6)
    t = tvec(n)
    glass = (I.bar_chime(nhz("C7"), tau=0.5, length=0.6) + I.bar_chime(nhz("C7") + 6, tau=0.5, length=0.6))
    glass = glass[:n] * bell_curve(n, 0.12, 1.0, 0.25) * (1 - 0.3 * (0.5 + 0.5 * np.sin(TWO_PI * 11 * t)))
    mix.add(glass, 0.0, 0.12)
    return mix.out()


@sfx("hammer", GAME, drive=1.4)
def hammer():
    r = rng("hammer")
    n = ns(0.25)
    t = tvec(n)
    f = 480 * (1 + 0.35 * np.exp(-t / 0.008))
    ph = phase_of(f, n)
    bonk = np.sin(ph) * np.exp(-t / 0.045) + 0.4 * np.sin(2.31 * ph) * np.exp(-t / 0.018)
    burst = np.zeros(n)
    m = ns(0.003)
    burst[:m] = white(m, r)
    knock = filt(burst, "bp", 470, 10.0) * 4 + filt(burst, "bp", 1130, 12.0) * 3
    mix = Mix()
    mix.add(bonk * ramp_in(n, 0.0005) + knock, 0.0, 1.0)
    mix.add(thud(205, 85, 0.012, 0.05), 0.0, 0.7)
    mix.add(bubble(450, 1700, 0.05, 0.03), 0.075, 0.6)
    mix.add(sparkle(r, 3, 0.0, 0.13, tau=(0.05, 0.1), g0=0.1, g1=0.06), 0.12)
    return mix.out()


@sfx("magnet", GAME)
def magnet():
    n = ns(0.85)
    t = tvec(n)
    T = 0.85
    base = 210 * 2.1 ** (t / T)
    lfo_ph = phase_of(5 + 13 * (t / T), n)
    f = base * (1 + 0.07 * np.sin(lfo_ph))
    ph = phase_of(f, n)
    tri = np.sin(ph) - np.sin(3 * ph) / 9 + np.sin(5 * ph) / 25
    sawish = sum(np.sin(k * ph) / k for k in range(1, 9))
    wah = svf(sawish, 700 * (1 + 0.6 * np.sin(lfo_ph)) * (1 + 1.5 * t / T), 3.0, "bp")
    r = rng("magnet")
    swirl = svf(white(n, r), 1800 * (1 + 0.4 * np.sin(lfo_ph + 1.0)), 4.0, "bp")
    amp = env_points(n, [(0, 0), (0.06, 1), (0.6, 1), (T, 0)])
    trem = 1 - 0.3 * (0.5 + 0.5 * np.sin(lfo_ph))
    sig = (0.6 * tri + 0.7 * wah + 0.15 * swirl) * amp * trem
    mix = Mix()
    mix.add(sig, 0.0)
    mix.add(I.bar_chime(nhz("G6"), tau=0.15), 0.62, 0.12)
    mix.add(I.bar_chime(nhz("C7"), tau=0.2), 0.70, 0.14)
    return mix.out()


@sfx("hint", GAME, reverb=0.3, room="bright")
def hint():
    mix = Mix()
    for i, nm in enumerate(["C6", "D6", "E6", "G6", "A6", "C7", "E7"]):
        f = nhz(nm)
        s = lay((I.bar_chime(f, tau=0.5 - 0.03 * i, bright=0.8), 0.7),
                (I.fm_bell(f, index=0.6 + 0.15 * i, itau=0.06, tau=0.3), 0.3))
        mix.add(s, i * 0.035, 0.5 * 0.92 ** i)
    mix.add(I.fm_bell(nhz("C7"), index=0.6, itau=0.1, tau=0.6), 0.22, 0.15)
    mix.add(I.fm_bell(nhz("G7"), index=0.4, itau=0.1, tau=0.5), 0.22, 0.12)
    mix.add(shimmer(0.55, "hint", peak=0.15), 0.08, 0.05)
    return mix.out()


# --------------------------------------------------------------------------
# rewards / shop
# --------------------------------------------------------------------------

@sfx("unlock", FEAT, reverb=0.2, room="bright")
def unlock():
    mix = Mix()
    mix.add(metal_click(2800, 4600, "unlock1"), 0.0, 0.7)
    mix.add(metal_click(1900, 3100, "unlock2", body=0.3), 0.06, 0.8)
    mix.add(thud(240, 160, 0.01, 0.015), 0.06, 0.5)
    mix.add(I.bar_chime(nhz("G6"), tau=0.3, bright=0.8), 0.12, 0.45)
    mix.add(I.bar_chime(nhz("C7"), tau=0.45, bright=0.8), 0.17, 0.5)
    mix.add(I.fm_bell(nhz("E7"), index=0.8, itau=0.05, tau=0.3), 0.22, 0.15)
    mix.add(whoosh(0.3, 900, 6000, q=1.0, peak=0.6, seed="unlock"), 0.1, 0.12)
    return mix.out()


@sfx("purchase", FEAT, reverb=0.15, room="bright")
def purchase():
    r = rng("purchase")
    mix = Mix()
    mix.add(thud(190, 120, 0.01, 0.02), 0.0, 0.5)
    n = ns(0.05)
    mix.add(filt(white(n, r), "bp", 1200, 1.5) * env_exp(n, 0.008, 0.0005), 0.0, 0.3)
    mix.add(sparkle(r, 7, 0.0, 0.16, pool=PENTA_HI[:5], tau=(0.05, 0.1), g0=0.35, g1=0.25,
                    kind="coin", power=1.0))
    mix.add(I.fm_bell(nhz("C7"), ratio=3.5, index=1.2, itau=0.06, tau=0.4, detune=3), 0.1, 0.5)
    mix.add(I.fm_bell(nhz("E7"), ratio=3.5, index=1.0, itau=0.06, tau=0.35, detune=3), 0.1, 0.35)
    mix.add(shimmer(0.3, "purchase", peak=0.02), 0.1, 0.15)
    return mix.out()


@sfx("spin_tick", UI, drive=1.6)
def spin_tick():
    r = rng("spin_tick")
    n = ns(0.03)
    t = tvec(n)
    burst = np.zeros(n)
    m = ns(0.0015)
    burst[:m] = white(m, r)
    sig = filt(burst, "bp", 2600, 4.0) * 3 + 0.5 * np.sin(TWO_PI * 950 * t) * np.exp(-t / 0.005)
    return sig * ramp_in(n, 0.0003)


@sfx("spin_win", BIG, reverb=0.28, room="hall")
def spin_win():
    r = rng("spin_win")
    mix = Mix()
    mix.add(whoosh(0.3, 500, 5000, q=1.0, peak=0.8, seed="spin_win"), 0.0, 0.2)
    for i, nm in enumerate(["C5", "E5", "G5", "C6", "E6", "G6"]):
        f = nhz(nm)
        s = lay((I.marimba(f, 0.85, bright=1.1), 0.6), (I.fm_bell(f, index=1.2, itau=0.05, tau=0.2), 0.3))
        mix.add(s, i * 0.05, 0.55 + 0.06 * i)
    mix.add(I.fm_bell(nhz("C7"), index=1.5, itau=0.12, tau=0.8, detune=2.5), 0.3, 0.45)
    for nm in ("C5", "E5", "G5", "C6"):
        p = I.pad(nhz(nm), 0.6, bright=0.8, attack=0.06, release=0.4, seed=nm)
        mix.add(p[0] + p[1], 0.3, 0.12)
    mix.add(sparkle(r, 12, 0.0, 0.9, tau=(0.06, 0.14), g0=0.3, g1=0.1, kind="coin", power=1.2), 0.3)
    return mix.out()


@sfx("chest_open", BIG, reverb=0.3, room="hall")
def chest_open():
    r = rng("chest_open")
    mix = Mix()
    # cute squeaky lid creak: jittery pulse train through wood formants
    dur = 0.36
    n = ns(dur)
    t = tvec(n)
    jitter = filt(white(n, r), "lp", 30)
    jitter /= np.std(jitter) + 1e-9
    rate = 70 + 50 * np.sin(np.pi * np.clip(t / dur, 0, 1)) + 6 * jitter
    phs = np.cumsum(rate) / SR
    pulses = np.zeros(n)
    k = np.nonzero(np.diff(np.floor(phs)) > 0)[0]
    pulses[k] = r.uniform(0.6, 1.0, len(k))
    creak = (filt(pulses, "bp", 420, 6.0) * 1.0 + filt(pulses, "bp", 1100, 8.0) * 0.8
             + filt(pulses, "bp", 2300, 10.0) * 0.5)
    creak *= bell_curve(n, 0.12, 1.0, 0.1)
    mix.add(metal_click(2400, 3800, "chest"), 0.0, 0.5)
    mix.add(creak * 2.5, 0.02, 0.55)
    # magical burst
    tb = 0.33
    mix.add(whoosh(0.5, 500, 6000, q=1.0, peak=0.4, seed="chest"), tb - 0.12, 0.35)
    for k2, nm in enumerate(["C6", "E6", "G6", "C7"]):
        mix.add(I.fm_bell(nhz(nm), index=1.3, itau=0.12, tau=0.9), tb + 0.02 * k2, 0.28)
    for nm in ("C5", "E5", "G5"):
        p = I.pad(nhz(nm), 0.5, bright=0.7, attack=0.08, release=0.6, seed="chest" + nm)
        mix.add(p[0] + p[1], tb, 0.18)
    mix.add(sparkle(r, 18, 0.0, 0.95, tau=(0.08, 0.22), g0=0.3, g1=0.08), tb + 0.03)
    mix.add(shimmer(0.9, "chest", peak=0.1), tb, 0.08)
    return mix.out()


@sfx("reward", BIG, reverb=0.25, room="bright")
def reward():
    r = rng("reward")
    mix = Mix()
    mix.add(whoosh(0.25, 700, 6000, q=1.0, peak=0.7, seed="reward"), 0.0, 0.25)
    for k, (nm, tau, g) in enumerate((("C6", 0.9, 0.3), ("G6", 0.8, 0.25), ("C7", 0.7, 0.2))):
        mix.add(I.fm_bell(nhz(nm), index=1.3, itau=0.1, tau=tau), 0.03 * k, g)
    mix.add(sparkle(r, 32, 0.0, 1.2, pool=PENTA_HI, tau=(0.06, 0.14), g0=0.38, g1=0.12,
                    kind="coin", power=1.6), 0.04)
    mix.add(shimmer(1.2, "reward", peak=0.1), 0.0, 0.08)
    return mix.out()


# --------------------------------------------------------------------------
# obstacles
# --------------------------------------------------------------------------

@sfx("ice_crack", GAME, drive=2.2)
def ice_crack():
    r = rng("ice_crack")
    mix = Mix()
    times = np.cumsum(r.uniform(0.006, 0.03, 6))
    times -= times[0]
    for k, tt in enumerate(times):
        n = ns(0.06)
        tn = tvec(n)
        burst = np.zeros(n)
        m = ns(0.0008)
        burst[:m] = white(m, r)
        crack = filt(filt(burst, "hp", 1200), "lp", 6500) * 1.5
        tink = sum(a * np.sin(TWO_PI * f * tn) for f, a in
                   ((r.uniform(1800, 2600), 1.0), (r.uniform(3000, 4200), 0.6)))
        tink = tink * np.exp(-tn / 0.02) * 0.35
        mix.add(crack + tink, tt, r.uniform(0.6, 1.0) * (1.0 if k == 0 else 0.75))
    n = ns(0.3)
    gn = filt(white(n, r), "lp", 300)
    gates = (gn / (np.std(gn) + 1e-9) > 0.6).astype(float)
    crunch = filt(filt(white(n, r) * gates, "bp", 2400, 1.0), "lp", 6000) * env_exp(n, 0.06, 0.001)
    mix.add(crunch, 0.0, 0.25)
    n = ns(0.2)
    tn = tvec(n)
    block = sum(a * np.sin(TWO_PI * f * tn) for f, a in ((1150, 1.0), (1780, 0.7), (2650, 0.45)))
    mix.add(block * env_exp(n, 0.035, 0.0008), 0.0, 0.3)
    for tt, nm in ((0.05, "E7"), (0.12, "A7"), (0.2, "D7")):
        mix.add(I.bar_chime(nhz(nm), tau=0.1, bright=0.5), tt, 0.12)
    mix.add(thud(300, 190, 0.008, 0.02), 0.0, 0.45)
    return mix.out()



@sfx("lock_open", GAME, reverb=0.12)
def lock_open():
    mix = Mix()
    mix.add(metal_click(3200, 5200, "lock1"), 0.0, 0.6)
    mix.add(metal_click(2400, 3600, "lock2"), 0.055, 0.7)
    mix.add(thud(170, 110, 0.012, 0.03), 0.11, 0.7)
    n = ns(0.5)
    t = tvec(n)
    ring = sum(a * np.sin(TWO_PI * f * t) for f, a in ((1600, 1.0), (2350, 0.6), (3900, 0.3)))
    mix.add(ring * env_exp(n, 0.12, 0.0008), 0.11, 0.18)
    mix.add(I.bar_chime(nhz("G6"), tau=0.25, bright=0.7), 0.15, 0.35)
    return mix.out()


@sfx("paint_splash", GAME, drive=1.4)
def paint_splash():
    r = rng("paint_splash")
    n = ns(0.4)
    t = tvec(n)
    nz = white(n, r)
    splat = svf(nz, 400 + 5000 * np.exp(-t / 0.04), 0.9, "lp") * bell_curve(n, 0.004, 1.0, 0.08)
    squish = svf(nz, 900, 3.0, "bp") * env_exp(n, 0.03, 0.002)
    mix = Mix()
    mix.add(splat, 0.0, 0.8)
    mix.add(squish, 0.0, 0.4)
    for k in range(6):
        f0 = r.uniform(400, 1100)
        mix.add(bubble(f0, f0 * 2.5, r.uniform(0.03, 0.05), 0.015), r.uniform(0.02, 0.28),
                0.35 - 0.035 * k)
    return mix.out()


@sfx("bomb_tick", UI2)
def bomb_tick():
    n = ns(0.07)
    beep = square_lp(nhz("E6"), n, 4000.0, kmax=9) * bell_curve(n, 0.002, 1.0, 0.025)
    return lay((beep, 0.5), (I.tick(0.6, pitch=0.9), 1.0))


@sfx("bomb_poof", GAME, reverb=0.12)
def bomb_poof():
    r = rng("bomb_poof")
    n = ns(0.6)
    t = tvec(n)
    nz = white(n, r)
    puff = svf(nz, 300 + 3200 * np.exp(-t / 0.1), 0.8, "lp") * bell_curve(n, 0.01, 1.0, 0.16)
    breath = svf(nz, 800, 1.2, "bp") * env_exp(n, 0.1, 0.006)
    m = ns(0.45)
    tm = tvec(m)
    f = 55 + 85 * np.exp(-tm / 0.03)
    thoomp = sat(np.sin(phase_of(f, m)) * env_exp(m, 0.09, 0.003) * 1.5, 1.0)
    mix = Mix()
    mix.add(puff, 0.0, 0.9)
    mix.add(breath, 0.0, 0.3)
    mix.add(thoomp, 0.0, 0.7)
    mix.add(bubble(350, 1300, 0.04, 0.02), 0.0, 0.4)
    for tt, nm in ((0.2, "G6"), (0.3, "C7"), (0.42, "E7")):
        mix.add(I.bar_chime(nhz(nm), tau=0.12, bright=0.6), tt, 0.12)
    return mix.out()


@sfx("shutter_open", GAME, drive=1.6)
def shutter_open():
    r = rng("shutter_open")
    mix = Mix()
    T = 0.4
    tt = 0.0
    while tt < T:
        n = ns(0.03)
        burst = np.zeros(n)
        m = ns(0.001)
        burst[:m] = white(m, r)
        c = filt(burst, "bp", 2200, 5.0) * 2.5 + filt(burst, "bp", 700, 6.0) * 1.2
        mix.add(c, tt, r.uniform(0.6, 1.0) * (0.6 + 0.4 * tt / T))
        rate = 22 + 26 * (tt / T)
        tt += 1.0 / rate
    n = ns(0.44)
    t = tvec(n)
    fr = svf(white(n, r), 900 * (2600 / 900) ** (t / 0.44), 1.2, "bp")
    fr *= env_points(n, [(0, 0), (0.05, 1), (0.38, 0.8), (0.44, 0)])
    mix.add(fr, 0.0, 0.18)
    mix.add(metal_click(1500, 2600, "shutter_stop", tau=0.01), 0.42, 0.8)
    mix.add(thud(220, 150, 0.01, 0.02), 0.42, 0.5)
    return mix.out()


@sfx("error", GAME, drive=1.2)
def error():
    mix = Mix()
    for t0, f, d, bend in ((0.0, nhz("Bb3"), 0.10, 0.0), (0.13, nhz("G3"), 0.15, -40.0)):
        n = ns(d + 0.08)
        t = tvec(n)
        fv = f * 2 ** (bend * np.clip(t / d, 0, 1) / 1200)
        env = env_adsr(n, 0.005, 0.1, 0.8, 0.02, d)
        buzz = square_lp(fv, n, 2000.0, kmax=19) * 0.7 + saw_lp(fv, n, 1400.0) * 0.3
        nasal = filt(buzz, "peak", 850.0, 2.0, 9.0)
        mix.add(nasal * env, t0)
    return filt(mix.out(), "lp", 3500, 0.7)


# --------------------------------------------------------------------------
# rendering
# --------------------------------------------------------------------------

def sfx_loudness(x):
    """Blend of full-range loudness and loudness through a phone-speaker
    band (HP 350 Hz): low thuds get a little extra level so they still read
    on small speakers, without making them boomy on headphones."""
    full = loudness_short_max(x)
    phone = loudness_short_max(filt(x, "hp", 350.0, 0.7071, stages=2))
    return 0.6 * full + 0.4 * phone


def render(name):
    spec = SFX[name]
    x = np.asarray(spec["fn"](), dtype=np.float64)
    if spec["drive"]:
        pk = np.max(np.abs(x)) + 1e-12
        x = sat(x / pk * spec["drive"], 1.0)
    if spec["reverb"] > 0:
        ir = reverb_mono_ir(**ROOMS[spec["room"]])
        wet = convolve(x, ir)
        dry = np.concatenate([x, np.zeros(len(wet) - len(x))])
        x = dry + spec["reverb"] * wet
    x = dc_block(x)
    a = np.abs(x)
    pk = float(a.max())
    start = int(np.argmax(a > pk * 1e-3))
    x = x[start:]
    L = sfx_loudness(x)
    g = undb(spec["target"] - L)
    if pk * g > undb(-1.0):
        g = undb(-1.0) / pk
    x = x * g
    above = np.nonzero(np.abs(x) > undb(-60.0))[0]
    end = min(len(x), int(above[-1]) + 1 + ns(0.004))
    x = x[:end]
    max_n = ns(MAX_LEN.get(name, 1.0))
    if len(x) > max_n:
        x = x[:max_n]
        tail = min(int(0.4 * max_n), ns(0.3))
        k = np.arange(tail) / tail
        x[max_n - tail:] *= (0.5 + 0.5 * np.cos(np.pi * k)) ** 1.5
    x = fade(x, 0.0004, min(0.012, 0.3 * len(x) / SR))
    return x


ORDER = [
    "ui_click", "ui_back", "ui_toggle", "popup_open", "popup_close", "swipe", "level_start",
    "cubie_pick", "cubie_drop", "cubie_bump", "cubie_step", "portal_exit", "portal_close",
    "combo_1", "combo_2", "combo_3", "combo_4", "combo_5", "coin_fly", "coin_collect",
    "star_1", "star_2", "star_3", "win_fanfare", "lose_sting", "timer_tick", "timer_warning",
    "freeze", "hammer", "magnet", "hint", "unlock", "purchase", "spin_tick", "spin_win",
    "chest_open", "ice_crack", "lock_open", "paint_splash", "bomb_tick", "bomb_poof",
    "shutter_open", "error", "reward",
]
