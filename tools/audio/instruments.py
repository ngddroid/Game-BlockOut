"""Synthesised instruments shared by the SFX and the music.

Every function returns a mono float64 array (unless noted) that starts
exactly at the note onset, with a click-free attack.
"""

import numpy as np

from dsp import (SR, TWO_PI, bell_curve, env_adsr, env_exp, fade, filt,
                 harmonics, lp_weight, ns, phase_of, ramp_in, rng, sat,
                 saw_lp, sine, svf, tvec, white)


def _finish(sig, fout=0.02):
    """Fade the very end of a note so truncated decays never click."""
    n = sig.shape[-1]
    return fade(sig, 0.0, min(fout, 0.3 * n / SR))


# --------------------------------------------------------------------------
# mallets / bells / plucks
# --------------------------------------------------------------------------

def marimba(f, vel=0.8, bright=1.0, decay=1.0, seed=0):
    """Modal marimba: tuned bar partials (1 : 3.99 : 9.86) + soft mallet."""
    T = float(np.clip(0.40 * (523.25 / f) ** 0.55, 0.14, 1.2)) * decay
    n = ns(min(T * 6.5, 3.5) + 0.01)
    t = tvec(n)
    b = bright * (0.45 + 0.55 * vel)
    parts = [(1.0, 1.0, T), (3.99, 0.30 * b, T * 0.24), (9.86, 0.09 * b * b, T * 0.075)]
    sig = np.zeros(n)
    for r, a, tau in parts:
        fr = f * r
        if fr > 0.44 * SR:
            continue
        sig += a * np.sin(TWO_PI * fr * t) * np.exp(-t / tau)
    # the resonator tube reinforces the fundamental a moment after the strike
    sig += 0.25 * np.sin(TWO_PI * f * t) * (1 - np.exp(-t / 0.012)) * np.exp(-t / (T * 1.15))
    r_ = rng("marimba-mallet", seed)
    m = ns(0.015)
    click = filt(white(m, r_), "lp", min(1500 + 3500 * b, 9000), 0.7) * np.exp(-tvec(m) / 0.0022)
    sig[:m] += 0.10 * b * click
    sig *= ramp_in(n, 0.0012)
    return _finish(sig * vel)


def fm_bell(f, ratio=3.5, index=2.0, itau=0.25, tau=1.0, attack=0.0015,
            length=None, detune=0.0, vel=1.0):
    """Two-operator FM bell. Index is clamped so sidebands never alias."""
    length = length if length is not None else min(tau * 5.5, 4.0)
    n = ns(length)
    t = tvec(n)
    fm = f * ratio
    imax = max(0.0, (0.45 * SR - f) / fm - 1.0)
    I = min(index * (0.6 + 0.4 * vel), imax)
    mod = I * np.exp(-t / itau) * np.sin(TWO_PI * fm * t)
    car = np.sin(TWO_PI * f * t + mod)
    if detune:
        car = 0.5 * car + 0.5 * np.sin(TWO_PI * (f + detune) * t + mod)
    return _finish(car * env_exp(n, tau, attack) * vel)


def bar_chime(f, tau=0.9, bright=1.0, length=None, vel=1.0):
    """Free-free bar (glockenspiel / celesta-like) partials 1 : 2.756 : 5.404 : 8.933."""
    length = length if length is not None else min(tau * 5.5, 4.0)
    n = ns(length)
    t = tvec(n)
    sig = np.zeros(n)
    for r, a, tf in ((1.0, 1.0, 1.0), (2.756, 0.40 * bright, 0.33),
                     (5.404, 0.16 * bright, 0.13), (8.933, 0.07 * bright, 0.06)):
        fr = f * r
        if fr > 0.44 * SR:
            continue
        sig += a * np.sin(TWO_PI * fr * t) * np.exp(-t / (tau * tf))
    return _finish(sig * ramp_in(n, 0.0008) * vel)


def glock(f, vel=0.8, tau=None):
    tau = tau if tau is not None else float(np.clip(1.1 * (1046.5 / f) ** 0.3, 0.5, 1.6))
    a = bar_chime(f, tau=tau, bright=0.6 + 0.6 * vel, vel=1.0)
    b = fm_bell(f, ratio=3.5, index=1.2, itau=0.05, tau=tau * 0.8, length=len(a) / SR)
    return (0.75 * a + 0.25 * b[:len(a)]) * vel


def kalimba(f, vel=0.8, tau=None, seed=0):
    tau = tau if tau is not None else float(np.clip(0.55 * (523.25 / f) ** 0.45, 0.25, 1.0))
    n = ns(min(tau * 6, 3.0))
    t = tvec(n)
    I = (0.5 + 0.8 * vel) * np.exp(-t / 0.04)
    body = np.sin(TWO_PI * f * t + I * np.sin(TWO_PI * f * t))
    sig = body * np.exp(-t / tau)
    if 5.95 * f < 0.44 * SR:
        sig += 0.22 * vel * np.sin(TWO_PI * 5.95 * f * t) * np.exp(-t / (tau * 0.09))
    if 2.0 * f < 0.44 * SR:
        sig += 0.10 * np.sin(TWO_PI * 2.0 * f * t) * np.exp(-t / (tau * 0.4))
    r_ = rng("kalimba", seed)
    m = ns(0.006)
    sig[:m] += 0.08 * vel * filt(white(m, r_), "hp", 2000) * np.exp(-tvec(m) / 0.001)
    return _finish(sig * ramp_in(n, 0.001) * vel)


def ks_pluck(f, dur=1.0, t60=1.2, bright=0.5, pick=0.27, vel=0.8, seed=0, body=True):
    """Karplus-Strong plucked string, vectorised in blocks of one period.

    Loop filter is a 3-tap FIR around the integer delay N that both damps
    the string and supplies the fractional part of the period (tuning)."""
    D = SR / f
    N = int(round(D))
    frac = D - N
    s = abs(frac) + (0.5 - abs(frac)) * (1.0 - bright)
    a_w = (s - frac) / 2.0
    c_w = (s + frac) / 2.0
    b_w = 1.0 - s
    g = 10.0 ** (-3.0 / (t60 * f))
    total = ns(dur)
    r_ = rng("ks", seed, round(f, 3))
    exc = white(N, r_)
    # brightness of the excitation
    exc = filt(exc, "lp", 800 + 9000 * bright * (0.5 + 0.5 * vel), 0.6)
    pp = max(1, int(round(pick * N)))
    exc = exc - np.concatenate([np.zeros(pp), exc[:-pp]])
    exc -= exc.mean()
    exc /= (np.max(np.abs(exc)) + 1e-9)
    P = N + 2
    Y = np.zeros(total + P)
    E = np.zeros(total)
    E[:min(N, total)] = exc[:min(N, total)]
    B = max(1, N - 1)
    for s0 in range(0, total, B):
        e0 = min(s0 + B, total)
        Y[s0 + P:e0 + P] = E[s0:e0] + g * (a_w * Y[s0 + P - N + 1:e0 + P - N + 1]
                                           + b_w * Y[s0 + P - N:e0 + P - N]
                                           + c_w * Y[s0 + P - N - 1:e0 + P - N - 1])
    y = Y[P:]
    if body:
        y = filt(y, "peak", 2.2 * f if 2.2 * f < 8000 else 8000, 1.0, 2.0)
    y = filt(y, "hp", max(30.0, f * 0.5), 0.7)
    y *= ramp_in(total, 0.0008)
    return _finish(y * vel)


def epiano(f, dur, vel=0.7, rel=0.25):
    """DX-style FM electric piano: warm 1:1 body + short 14:1 tine."""
    n = ns(dur + rel * 6 + 0.02)
    t = tvec(n)
    I1 = (0.35 + 1.0 * vel) * np.exp(-t / 0.4) + 0.15
    body = np.sin(TWO_PI * f * t + I1 * np.sin(TWO_PI * f * t))
    fm2 = 14.0 * f
    I2max = max(0.0, (0.45 * SR - f) / fm2 - 1.0)
    I2 = min(1.4 * vel, I2max) * np.exp(-t / 0.018)
    tine = np.sin(TWO_PI * f * t + I2 * np.sin(TWO_PI * fm2 * t)) if fm2 < 0.45 * SR else np.zeros(n)
    tau = float(np.clip(1.6 * (261.6 / f) ** 0.5, 0.5, 2.5))
    env = env_adsr(n, 0.002, tau, 0.0, rel, dur)
    tine_env = env_exp(n, 0.25, 0.001)
    sig = 0.85 * body * env + 0.22 * vel * tine * tine_env
    return _finish(sig * vel, 0.03)


def pad(f, dur, bright=0.5, attack=0.35, release=0.9, voices=3, detune=7.0, seed=0, vel=0.7):
    """Warm detuned saw pad, stereo (2, n)."""
    n = ns(dur + release * 5)
    env = env_adsr(n, attack, 0.6, 0.85, release, dur)
    out = np.zeros((2, n))
    pans = np.linspace(-0.7, 0.7, voices) if voices > 1 else [0.0]
    r_ = rng("pad", seed, round(f, 2))
    t = tvec(n)
    fc = f * (1.8 + 3.5 * bright)
    for v in range(voices):
        cents = (v - (voices - 1) / 2) * detune * 2 / max(voices - 1, 1)
        lfo = 1 + 0.0012 * np.sin(TWO_PI * (0.17 + 0.05 * v) * t + r_.uniform(0, TWO_PI))
        fv = f * 2 ** (cents / 1200) * lfo
        sig = harmonics(fv, n, lambda k: (1.0 / k) * lp_weight(k * f, fc, 2.0),
                        floor=1.5e-3, phases=r_.uniform(0, TWO_PI, 64))
        th = (pans[v] + 1) * np.pi / 4
        out[0] += np.cos(th) * sig
        out[1] += np.sin(th) * sig
    return _finish(out * env * (vel / voices), 0.1)


def bass(f, dur, vel=0.8, bright=0.5, rel=0.06):
    """Warm synth bass: sine sub + filter-enveloped saw, lightly saturated."""
    n = ns(dur + rel * 5)
    t = tvec(n)
    env = env_adsr(n, 0.004, 0.25, 0.7, rel, dur)
    fc = f * (1.6 + (1.5 + 5.0 * bright) * np.exp(-t / 0.09) * (0.5 + 0.5 * vel))
    saw = saw_lp(f, n, fc, order=2.0)
    sub = sine(f, n)
    sig = 0.7 * sub + 0.75 * saw
    sig = sat(sig * 1.4, 1.0)
    return _finish(sig * env * vel)


def bass_pluck(f, dur, vel=0.8, bright=0.35):
    """Round plucked bass (KS) with a sine reinforcement."""
    n = ns(dur + 0.12)
    y = ks_pluck(f, dur=n / SR, t60=1.4, bright=bright, pick=0.18, vel=1.0, body=False)
    y = filt(y, "lp", 1400, 0.7)
    y /= np.max(np.abs(y)) + 1e-9
    t = tvec(n)
    s = np.sin(TWO_PI * f * t) * np.exp(-t / 0.5)
    sig = 0.7 * y + 0.6 * s
    env = env_adsr(n, 0.002, 1.0, 1.0, 0.05, dur)
    return _finish(sat(sig, 1.2) * env * vel)


def brass(f, dur, vel=1.0, vibrato=12.0, voices=2, bright=1.0, rel=0.09):
    """Toy brass section voice for fanfares."""
    n = ns(dur + rel * 5)
    t = tvec(n)
    env = env_adsr(n, 0.028, 0.25, 0.78, rel, dur)
    scoop = -35.0 * np.exp(-t / 0.035)
    vib_depth = vibrato * np.clip((t - 0.15) / 0.25, 0, 1)
    vib = vib_depth * np.sin(TWO_PI * 5.6 * t)
    out = np.zeros(n)
    for v in range(voices):
        det = (v - (voices - 1) / 2) * 5.0
        fv = f * 2 ** ((scoop + vib + det) / 1200.0)
        fc = f * (1.0 + 6.5 * bright * vel * env ** 1.2)
        out += saw_lp(fv, n, fc, order=2.0)
    return _finish(out * env * vel / voices)


def trombone(f, dur, vel=0.7, wah=1.0, vibrato=0.0, droop=0.0, rel=0.08):
    """Muted 'wah' trombone voice (plunger: dark -> open -> dark)."""
    n = ns(dur + rel * 5)
    t = tvec(n)
    env = env_adsr(n, 0.035, 0.3, 0.85, rel, dur)
    ph = np.clip(t / max(dur, 1e-3), 0, 1)
    opening = np.sin(np.pi * ph ** 0.7) ** 1.5
    fc = f * (1.1 + 2.6 * wah * opening * vel)
    vib = vibrato * np.clip((t - 0.12) / 0.2, 0, 1) * np.sin(TWO_PI * 5.0 * t)
    bend = droop * np.clip((t - dur * 0.55) / (dur * 0.45), 0, 1) ** 2
    fv = f * 2 ** ((vib + bend - 12.0 * np.exp(-t / 0.03)) / 1200.0)
    sig = saw_lp(fv, n, fc, order=2.5)
    sig += 0.35 * np.sin(phase_of(fv, n))
    return _finish(sig * env * vel)


# --------------------------------------------------------------------------
# drums & percussion
# --------------------------------------------------------------------------

def kick(vel=1.0, tone=1.0, seed=0):
    n = ns(0.75)
    t = tvec(n)
    f = 50.0 + 115.0 * tone * np.exp(-t / 0.032) + 60.0 * np.exp(-t / 0.004)
    body = np.sin(phase_of(f, n)) * np.exp(-t / 0.13) * ramp_in(n, 0.0008)
    r_ = rng("kick", seed)
    m = ns(0.01)
    click = filt(white(m, r_), "bp", 3200, 0.8) * np.exp(-tvec(m) / 0.0015)
    body[:m] += 0.22 * click
    return _finish(sat(body * 1.6, 1.0) / 1.25 * vel, 0.05)


def clap(vel=1.0, seed=0):
    r_ = rng("clap", seed)
    n = ns(0.45)
    t = tvec(n)
    nz = white(n, r_)
    env = np.zeros(n)
    for i, off in enumerate((0.0, 0.0095, 0.019, 0.027)):
        tt = t - off
        m = tt >= 0
        env[m] += (0.85 if i < 3 else 1.0) * np.exp(-tt[m] / (0.0042 if i < 3 else 0.075))
    sig = filt(nz, "bp", 1250, 0.9) * env
    sig = filt(sig, "hp", 550, 0.7)
    sig += 0.25 * filt(nz, "bp", 2600, 1.5) * env
    return _finish(sig * ramp_in(n, 0.0005) * vel)


def snap(vel=1.0, seed=0):
    """Finger-snap / soft rim for laid-back grooves."""
    r_ = rng("snap", seed)
    n = ns(0.12)
    t = tvec(n)
    nz = filt(white(n, r_), "bp", 2300, 2.2) * np.exp(-t / 0.011)
    ping = np.sin(TWO_PI * 1750 * t) * np.exp(-t / 0.008)
    body = np.sin(TWO_PI * 420 * t) * np.exp(-t / 0.012)
    return _finish((nz * 1.2 + 0.35 * ping + 0.3 * body) * ramp_in(n, 0.0004) * vel, 0.01)


def shaker(vel=1.0, seed=0, length=0.09):
    r_ = rng("shaker", seed)
    n = ns(length + 0.04)
    t = tvec(n)
    nz = filt(white(n, r_), "hp", 4500, 0.7)
    nz = filt(nz, "peak", 8500, 1.0, 4.0)
    env = bell_curve(n, 0.007 + 0.004 * r_.random(), 1.0, 0.022)
    return _finish(nz * env * vel * 0.6, 0.015)


_HAT_FREQS = (205.3, 304.4, 369.6, 522.7, 540.0, 800.0)


def hat(vel=1.0, open_=False, seed=0):
    r_ = rng("hat", seed, open_)
    n = ns(0.6 if open_ else 0.1)
    t = tvec(n)
    metal = np.zeros(n)
    for fr in _HAT_FREQS:
        ph = TWO_PI * fr * 1.6 * t + r_.uniform(0, TWO_PI)
        metal += np.sign(np.sin(ph))
    metal = filt(metal, "bp", 9500, 1.2)
    nz = filt(white(n, r_), "hp", 7500, 0.7)
    sig = 0.6 * metal + 0.5 * nz
    sig = filt(sig, "hp", 6500, 0.7)
    tau = 0.11 if open_ else 0.016
    return _finish(sig * env_exp(n, tau, 0.0005) * vel, 0.01)


def tick(vel=1.0, pitch=1.0, seed=0):
    """Clock / woodblock tick."""
    n = ns(0.06)
    t = tvec(n)
    sig = (np.sin(TWO_PI * 2350 * pitch * t) * np.exp(-t / 0.006)
           + 0.5 * np.sin(TWO_PI * 3950 * pitch * t) * np.exp(-t / 0.003)
           + 0.4 * np.sin(TWO_PI * 1180 * pitch * t) * np.exp(-t / 0.010))
    r_ = rng("tick", seed)
    m = ns(0.004)
    sig[:m] += 0.4 * filt(white(m, r_), "hp", 3000) * np.exp(-tvec(m) / 0.0006)
    return _finish(sig * ramp_in(n, 0.0003) * vel, 0.01)


def woodblock(f=880.0, vel=1.0):
    n = ns(0.18)
    t = tvec(n)
    fr = f * (1 + 0.06 * np.exp(-t / 0.004))
    sig = np.sin(phase_of(fr, n)) * np.exp(-t / 0.028)
    sig += 0.35 * np.sin(phase_of(fr * 2.43, n)) * np.exp(-t / 0.012)
    return _finish(sig * ramp_in(n, 0.0004) * vel, 0.02)


def crash(vel=1.0, tau=0.9, seed=0):
    r_ = rng("crash", seed)
    n = ns(tau * 6.0)
    t = tvec(n)
    metal = np.zeros(n)
    for fr in _HAT_FREQS:
        metal += np.sign(np.sin(TWO_PI * fr * 2.2 * t + r_.uniform(0, TWO_PI)))
    nz = white(n, r_)
    sig = filt(0.4 * metal + nz, "hp", 4200, 0.7)
    sig = filt(sig, "lp", 12000, 0.7)
    env = bell_curve(n, 0.006, 1.0, tau)
    return _finish(sig * env * vel * 0.5, 0.1)


def noise_riser(dur, f0=400.0, f1=7000.0, q=1.6, vel=1.0, seed=0):
    r_ = rng("riser", seed)
    n = ns(dur)
    t = tvec(n)
    fc = f0 * (f1 / f0) ** (t / dur)
    sig = svf(white(n, r_), fc, q, "bp")
    env = (t / dur) ** 2.2
    return fade(sig * env * vel, 0.002, 0.004)
