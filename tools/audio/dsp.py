"""Core DSP toolkit for the Cubie Gates audio generator.

Pure numpy + standard library. Everything here is deterministic.

Conventions
-----------
* Sample rate is fixed at 44100 Hz.
* Mono signals are 1-D float64 arrays, stereo signals are (2, n) arrays.
* Linear time-invariant IIR filters are applied by computing the impulse
  response once (cached) and convolving with FFTs. That is exact up to the
  truncation tolerance and makes long (music) signals fast. A circular variant
  is provided so that looping material keeps its filter state across the
  loop point.
* Time-varying filters (sweeps) use a per-sample TPT state-variable filter.
"""

import os
import struct
import subprocess
import wave
import zlib

import numpy as np

SR = 44100
TWO_PI = 2.0 * np.pi


# --------------------------------------------------------------------------
# small helpers
# --------------------------------------------------------------------------

def stable_seed(*parts):
    """Seed derived from a string key (Python's hash() is salted, crc32 isn't)."""
    return zlib.crc32("|".join(str(p) for p in parts).encode("utf-8")) & 0xFFFFFFFF


def rng(*parts):
    return np.random.default_rng(stable_seed(*parts))


def ns(sec):
    """Seconds -> whole samples (at least 1)."""
    return max(1, int(round(float(sec) * SR)))


def idx(sec):
    """Seconds -> sample index (may be 0)."""
    return max(0, int(round(float(sec) * SR)))


def tvec(n):
    return np.arange(n, dtype=np.float64) / SR


def db(x):
    return 20.0 * np.log10(max(float(x), 1e-12))


def undb(d):
    return 10.0 ** (float(d) / 20.0)


def hz(midi):
    return 440.0 * 2.0 ** ((np.asarray(midi, dtype=np.float64) - 69.0) / 12.0)


_NOTE_PC = {"C": 0, "D": 2, "E": 4, "F": 5, "G": 7, "A": 9, "B": 11}


def note(name):
    """'C5', 'F#4', 'Bb3' -> MIDI number (C4 = 60)."""
    letter = name[0].upper()
    i, acc = 1, 0
    while i < len(name) and name[i] in "#b":
        acc += 1 if name[i] == "#" else -1
        i += 1
    octave = int(name[i:])
    return 12 * (octave + 1) + _NOTE_PC[letter] + acc


def nhz(name):
    return float(hz(note(name)))


def as_array(v, n):
    a = np.asarray(v, dtype=np.float64)
    if a.ndim == 0:
        return np.full(n, float(a))
    if len(a) >= n:
        return a[:n]
    return np.pad(a, (0, n - len(a)), mode="edge")


def pad_to(x, n):
    if len(x) >= n:
        return x[:n]
    return np.concatenate([x, np.zeros(n - len(x))])


# --------------------------------------------------------------------------
# oscillators
# --------------------------------------------------------------------------

def phase_of(freq, n):
    """Running phase (radians) of an oscillator whose frequency may vary."""
    f = as_array(freq, n)
    ph = np.empty(n)
    ph[0] = 0.0
    if n > 1:
        np.cumsum(f[:-1], out=ph[1:])
    return ph * (TWO_PI / SR)


def sine(freq, n, phase0=0.0):
    return np.sin(phase_of(freq, n) + phase0)


def harmonics(freq, n, amp_fn, kmax=None, floor=2e-4, phases=None):
    """Band-limited additive oscillator.

    amp_fn(k) returns the amplitude (scalar or per-sample array) of harmonic k.
    Harmonics approaching Nyquist are faded out per sample, so pitch sweeps
    never alias. Stops early once harmonics become negligible (assumes the
    amplitude spectrum decays with k).
    """
    f = as_array(freq, n)
    ph = phase_of(f, n)
    out = np.zeros(n)
    fmax = float(np.max(f))
    top = int(0.47 * SR / max(fmax, 1.0))
    if kmax is not None:
        top = min(top, kmax)
    quiet_run = 0
    for k in range(1, max(top, 1) + 1):
        a = amp_fn(k)
        a_arr = np.asarray(a, dtype=np.float64)
        peak = float(np.max(np.abs(a_arr))) if a_arr.size else 0.0
        if peak < floor:
            quiet_run += 1
            if quiet_run >= 4 and k > 4:
                break
            continue
        quiet_run = 0
        fk = f * k
        if fk.max() > 0.43 * SR:
            guard = np.clip((0.47 * SR - fk) / (0.04 * SR), 0.0, 1.0)
            a_arr = a_arr * guard
        p0 = 0.0 if phases is None else phases[(k - 1) % len(phases)]
        out += a_arr * np.sin(k * ph + p0)
    return out


def lp_weight(kf, fc, order=2.0, reso=0.0):
    """Magnitude of a smooth low-pass (Butterworth-like) at frequency kf."""
    r = kf / np.maximum(fc, 1.0)
    w = 1.0 / np.sqrt(1.0 + r ** (2.0 * order))
    if reso:
        w = w + reso * np.exp(-((r - 1.0) / 0.18) ** 2)
    return w


def saw_lp(freq, n, fc, order=2.0, reso=0.0, kmax=None):
    """Sawtooth through a (possibly time-varying) low-pass, built additively."""
    f = as_array(freq, n)
    fc = as_array(fc, n)
    return harmonics(f, n, lambda k: (1.0 / k) * lp_weight(k * f, fc, order, reso), kmax=kmax)


def square_lp(freq, n, fc, order=2.0, kmax=None):
    f = as_array(freq, n)
    fc = as_array(fc, n)

    def amp(k):
        if k % 2 == 0:
            return 0.0 * k
        return (1.0 / k) * lp_weight(k * f, fc, order)
    return harmonics(f, n, amp, kmax=kmax, floor=0.0)


def white(n, r):
    return r.standard_normal(n)


# --------------------------------------------------------------------------
# envelopes
# --------------------------------------------------------------------------

def ramp_in(n, sec):
    e = np.ones(n)
    a = min(n, int(round(sec * SR)))
    if a > 1:
        e[:a] = 0.5 - 0.5 * np.cos(np.pi * np.arange(a) / a)
    return e


def env_exp(n, tau, attack=0.001):
    return ramp_in(n, attack) * np.exp(-tvec(n) / max(tau, 1e-5))


def env_adsr(n, a, d, s, r, gate):
    """Attack (raised cosine), exponential decay to sustain s, exponential
    release (time constant r) after `gate` seconds."""
    t = tvec(n)
    e = np.empty(n)
    a = max(a, 1e-4)
    att = t < a
    e[att] = 0.5 - 0.5 * np.cos(np.pi * t[att] / a)
    e[~att] = s + (1.0 - s) * np.exp(-(t[~att] - a) / max(d, 1e-4))
    gate = max(gate, 0.0)
    gi = min(n, int(round(gate * SR)))
    if gi < n:
        g_val = e[gi - 1] if gi > 0 else 0.0
        e[gi:] = g_val * np.exp(-(t[gi:] - gate) / max(r, 1e-4))
    return e


def env_points(n, pts):
    """Piecewise-linear envelope through (time, value) points."""
    ts = [p[0] for p in pts]
    vs = [p[1] for p in pts]
    return np.interp(tvec(n), ts, vs)


def bell_curve(n, peak, rise_shape=2.0, fall_tau=None):
    """Smooth swell to 1.0 at `peak` seconds, then exponential decay."""
    t = tvec(n)
    e = np.empty(n)
    up = t <= peak
    e[up] = (np.sin(0.5 * np.pi * t[up] / max(peak, 1e-4))) ** rise_shape
    tau = fall_tau if fall_tau is not None else peak
    e[~up] = np.exp(-(t[~up] - peak) / max(tau, 1e-4))
    return e


# --------------------------------------------------------------------------
# LTI filters (biquads applied through cached impulse responses)
# --------------------------------------------------------------------------

def biquad(kind, f0, q=0.7071, gain_db=0.0):
    f0 = float(np.clip(f0, 1.0, 0.49 * SR))
    w0 = TWO_PI * f0 / SR
    cw, sw = np.cos(w0), np.sin(w0)
    alpha = sw / (2.0 * q)
    A = 10.0 ** (gain_db / 40.0)
    if kind == "lp":
        b = [(1 - cw) / 2, 1 - cw, (1 - cw) / 2]
        a = [1 + alpha, -2 * cw, 1 - alpha]
    elif kind == "hp":
        b = [(1 + cw) / 2, -(1 + cw), (1 + cw) / 2]
        a = [1 + alpha, -2 * cw, 1 - alpha]
    elif kind == "bp":  # 0 dB peak gain
        b = [alpha, 0.0, -alpha]
        a = [1 + alpha, -2 * cw, 1 - alpha]
    elif kind == "notch":
        b = [1.0, -2 * cw, 1.0]
        a = [1 + alpha, -2 * cw, 1 - alpha]
    elif kind == "peak":
        b = [1 + alpha * A, -2 * cw, 1 - alpha * A]
        a = [1 + alpha / A, -2 * cw, 1 - alpha / A]
    elif kind == "lowshelf":
        sa = 2 * np.sqrt(A) * alpha
        b = [A * ((A + 1) - (A - 1) * cw + sa), 2 * A * ((A - 1) - (A + 1) * cw), A * ((A + 1) - (A - 1) * cw - sa)]
        a = [(A + 1) + (A - 1) * cw + sa, -2 * ((A - 1) + (A + 1) * cw), (A + 1) + (A - 1) * cw - sa]
    elif kind == "highshelf":
        sa = 2 * np.sqrt(A) * alpha
        b = [A * ((A + 1) + (A - 1) * cw + sa), -2 * A * ((A - 1) + (A + 1) * cw), A * ((A + 1) + (A - 1) * cw - sa)]
        a = [(A + 1) - (A - 1) * cw + sa, 2 * ((A - 1) - (A + 1) * cw), (A + 1) - (A - 1) * cw - sa]
    elif kind == "lp1":
        x = np.exp(-TWO_PI * f0 / SR)
        b, a = [1 - x, 0.0, 0.0], [1.0, -x, 0.0]
    elif kind == "hp1":
        x = np.exp(-TWO_PI * f0 / SR)
        b, a = [(1 + x) / 2, -(1 + x) / 2, 0.0], [1.0, -x, 0.0]
    else:
        raise ValueError(kind)
    a0 = a[0]
    return tuple(float(v / a0) for v in b), tuple(float(v / a0) for v in a)


_IR_CACHE = {}


def iir_ir(b, a, tol=1e-9, maxlen=1 << 17):
    key = (tuple(round(v, 14) for v in b), tuple(round(v, 14) for v in a))
    h = _IR_CACHE.get(key)
    if h is not None:
        return h
    b0, b1, b2 = b
    a1, a2 = a[1], a[2]
    x1 = x2 = y1 = y2 = 0.0
    out = []
    peak = 0.0
    quiet = 0
    for i in range(maxlen):
        x0 = 1.0 if i == 0 else 0.0
        y0 = b0 * x0 + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2
        out.append(y0)
        x2, x1 = x1, x0
        y2, y1 = y1, y0
        ay = abs(y0)
        if ay > peak:
            peak = ay
        if i > 8 and ay <= tol * max(peak, 1e-30):
            quiet += 1
            if quiet > 64:
                break
        else:
            quiet = 0
    h = np.array(out)
    _IR_CACHE[key] = h
    return h


def _nfft(n):
    return 1 << int(max(n - 1, 1)).bit_length()


def convolve(x, h):
    """Full linear convolution (FFT based for long inputs)."""
    if len(x) == 0 or len(h) == 0:
        return np.zeros(0)
    n = len(x) + len(h) - 1
    if min(len(x), len(h)) <= 48:
        return np.convolve(x, h)
    N = _nfft(n)
    return np.fft.irfft(np.fft.rfft(x, N) * np.fft.rfft(h, N), N)[:n]


def convolve_circular(x, h):
    """Circular convolution with period len(x) (h may be shorter or longer)."""
    n = len(x)
    y = convolve(x, h)
    out = y[:n].copy()
    pos = n
    while pos < len(y):
        seg = y[pos:pos + n]
        out[:len(seg)] += seg
        pos += n
    return out


def _apply(x, h, circular):
    if x.ndim == 2:
        return np.stack([_apply(c, h, circular) for c in x])
    if circular:
        return convolve_circular(x, h)
    return convolve(x, h)[:len(x)]


def filt(x, kind, f0, q=0.7071, gain_db=0.0, stages=1, circular=False):
    """Apply a biquad (optionally cascaded) to mono or stereo x."""
    h = iir_ir(*biquad(kind, f0, q, gain_db))
    y = x
    for _ in range(stages):
        y = _apply(y, h, circular)
    return y


def filt_ir(kind, f0, q=0.7071, gain_db=0.0):
    return iir_ir(*biquad(kind, f0, q, gain_db))


def dc_block(x, circular=False):
    return filt(x, "hp", 22.0, 0.7071, circular=circular)


# --------------------------------------------------------------------------
# time-varying state-variable filter (TPT / Zavalishin), per-sample
# --------------------------------------------------------------------------

def svf(x, fc, q=0.707, mode="lp"):
    """mode: lp, bp (unity peak), hp, notch. fc and q may be arrays."""
    n = len(x)
    fc_a = np.clip(as_array(fc, n), 5.0, 0.45 * SR)
    q_a = np.maximum(as_array(q, n), 0.05)
    g = np.tan(np.pi * fc_a / SR)
    k = 1.0 / q_a
    a1 = 1.0 / (1.0 + g * (g + k))
    a2 = g * a1
    a3 = g * a2
    xs = x.tolist()
    A1, A2, A3 = a1.tolist(), a2.tolist(), a3.tolist()
    lp = [0.0] * n
    bp = [0.0] * n
    ic1 = ic2 = 0.0
    for i in range(n):
        v3 = xs[i] - ic2
        v1 = A1[i] * ic1 + A2[i] * v3
        v2 = ic2 + A2[i] * ic1 + A3[i] * v3
        ic1 = 2.0 * v1 - ic1
        ic2 = 2.0 * v2 - ic2
        lp[i] = v2
        bp[i] = v1
    lp = np.array(lp)
    bp = np.array(bp)
    if mode == "lp":
        return lp
    if mode == "bp":
        return k * bp
    if mode == "hp":
        return x - k * bp - lp
    if mode == "notch":
        return x - k * bp
    raise ValueError(mode)


# --------------------------------------------------------------------------
# dynamics / utility
# --------------------------------------------------------------------------

def sat(x, drive=1.0):
    """tanh soft saturation, unity gain for small signals."""
    if drive <= 0:
        return x
    return np.tanh(drive * x) / drive


def softclip(x, ceiling=1.0):
    return ceiling * np.tanh(x / ceiling)


def fade(x, fin=0.0005, fout=0.01):
    x = np.array(x, dtype=np.float64, copy=True)
    n = x.shape[-1]
    a = min(int(round(fin * SR)), n // 2)
    b = min(int(round(fout * SR)), n // 2)
    if a > 1:
        x[..., :a] *= 0.5 - 0.5 * np.cos(np.pi * np.arange(a) / a)
    if b > 1:
        x[..., n - b:] *= 0.5 + 0.5 * np.cos(np.pi * (np.arange(b) + 1) / b)
    return x


def pan_gains(pan):
    th = (float(pan) + 1.0) * np.pi / 4.0
    return np.cos(th), np.sin(th)


def to_stereo(x, pan=0.0):
    if x.ndim == 2:
        return x
    gl, gr = pan_gains(pan)
    return np.stack([x * gl, x * gr])


class Mix:
    """Growable mono timeline for building SFX."""

    def __init__(self, length=0.0):
        self.buf = np.zeros(int(round(length * SR)))

    def add(self, sig, t=0.0, gain=1.0):
        i = idx(t)
        end = i + len(sig)
        if end > len(self.buf):
            self.buf = np.concatenate([self.buf, np.zeros(end - len(self.buf))])
        self.buf[i:end] += gain * np.asarray(sig)
        return self

    def out(self):
        return self.buf.copy()


# --------------------------------------------------------------------------
# reverb: Freeverb-style comb + allpass network, rendered as an impulse
# response (the network is LTI, so convolving with its IR is identical to
# running it, and lets music loops wrap their tail circularly).
# --------------------------------------------------------------------------

_COMBS = [1116, 1188, 1277, 1356, 1422, 1491, 1557, 1617]
_ALLPASSES = [556, 441, 341, 225]


def _comb_block(x, D, fb, damp):
    n = len(x)
    v = np.zeros(n)
    y = np.zeros(n)
    K = 1 if damp <= 0 else int(min(np.ceil(np.log(1e-13) / np.log(damp)), 400)) + 1
    hl = (1.0 - damp) * damp ** np.arange(K)
    decay_pows = damp ** np.arange(1, D + 1)
    lp_state = 0.0
    for s in range(0, n, D):
        e = min(s + D, n)
        L = e - s
        if s >= D:
            yb = v[s - D:e - D]
        else:
            yb = np.zeros(L)
        y[s:e] = yb
        lpb = np.convolve(yb, hl)[:L] + lp_state * decay_pows[:L]
        v[s:e] = x[s:e] + fb * lpb
        lp_state = lpb[-1]
    return y


def _allpass_block(x, D, g=0.5):
    n = len(x)
    v = np.zeros(n)
    for s in range(0, n, D):
        e = min(s + D, n)
        if s >= D:
            v[s:e] = x[s:e] + g * v[s - D:e - D]
        else:
            v[s:e] = x[s:e]
    y = -x.copy()
    y[D:] += v[:-D]
    return y


_REVERB_CACHE = {}


def reverb_ir(room=0.75, damp=0.35, size=1.0, length=2.5, predelay=0.012,
              hp=180.0, lp=9000.0, spread=23, width=1.0):
    """Stereo impulse response (2, n) of a Freeverb-style network.
    Normalised so each channel has unit energy."""
    key = (room, damp, size, length, predelay, hp, lp, spread, width)
    if key in _REVERB_CACHE:
        return _REVERB_CACHE[key]
    n = ns(length)
    imp = np.zeros(n)
    imp[0] = 1.0
    fb = room * 0.28 + 0.7
    chans = []
    for ch in (0, 1):
        off = 0 if ch == 0 else spread
        acc = np.zeros(n)
        for d in _COMBS:
            acc += _comb_block(imp, max(2, int(d * size) + off), fb, damp)
        for d in _ALLPASSES:
            acc = _allpass_block(acc, max(2, int(d * size) + off))
        chans.append(acc)
    L, R = chans
    w1 = width / 2.0 + 0.5
    w2 = (1.0 - width) / 2.0
    ir = np.stack([L * w1 + R * w2, R * w1 + L * w2])
    # shape the tone of the tail
    ir = filt(ir, "hp", hp, 0.6)
    ir = filt(ir, "lp", lp, 0.6)
    # gentle fade at the very end so truncation is inaudible
    ir = fade(ir, 0.0, min(0.4, length * 0.3))
    pd = np.zeros((2, int(round(predelay * SR))))
    ir = np.concatenate([pd, ir], axis=1)
    ir /= np.sqrt(np.sum(ir ** 2, axis=1, keepdims=True)) + 1e-12
    _REVERB_CACHE[key] = ir
    return ir


def reverb_mono_ir(**kw):
    ir = reverb_ir(**kw)
    m = ir[0] + ir[1]
    return m / (np.sqrt(np.sum(m ** 2)) + 1e-12)


# --------------------------------------------------------------------------
# loudness (ITU-R BS.1770 K-weighting)
# --------------------------------------------------------------------------

def k_weight(x, circular=False):
    y = filt(x, "highshelf", 1500.0, 0.7071, 4.0, circular=circular)
    return filt(y, "hp", 38.0, 0.5, circular=circular)


def lufs_integrated(x, circular=True):
    """Gated integrated loudness of mono or stereo x."""
    chans = [x] if x.ndim == 1 else list(x)
    kw = [k_weight(c, circular=circular) ** 2 for c in chans]
    n = len(kw[0])
    blk = int(0.4 * SR)
    hop = int(0.1 * SR)
    if n < blk:
        z = sum(float(np.mean(c)) for c in kw)
        return -0.691 + 10 * np.log10(max(z, 1e-20))
    cs = [np.concatenate([[0.0], np.cumsum(c)]) for c in kw]
    starts = np.arange(0, n - blk + 1, hop)
    z = sum((c[starts + blk] - c[starts]) / blk for c in cs)
    lk = -0.691 + 10 * np.log10(np.maximum(z, 1e-20))
    g1 = lk > -70
    if not np.any(g1):
        return -70.0
    rel = -0.691 + 10 * np.log10(np.mean(z[g1])) - 10
    g2 = g1 & (lk > rel)
    return float(-0.691 + 10 * np.log10(np.mean(z[g2])))


def loudness_short_max(x, win=0.2, hop=0.005):
    """Max short-window loudness of a mono SFX (sounds shorter than the
    window are averaged over the full window, mirroring temporal
    integration of the ear)."""
    y = k_weight(np.concatenate([x, np.zeros(int(win * SR))])) ** 2
    w = int(win * SR)
    c = np.concatenate([[0.0], np.cumsum(y)])
    starts = np.arange(0, max(1, len(y) - w), int(hop * SR))
    z = (c[starts + w] - c[starts]) / w
    return float(-0.691 + 10 * np.log10(max(float(np.max(z)), 1e-20)))


# --------------------------------------------------------------------------
# file output
# --------------------------------------------------------------------------

def write_wav16(path, x):
    x = np.clip(np.asarray(x, dtype=np.float64), -1.0, 1.0)
    data = np.round(x * 32767.0).astype("<i2")
    tmp = path + ".tmp"
    with wave.open(tmp, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(data.tobytes())
    os.replace(tmp, path)


def _ogg_crc_table():
    table = []
    for i in range(256):
        r = i << 24
        for _ in range(8):
            r = ((r << 1) ^ 0x04C11DB7) if (r & 0x80000000) else (r << 1)
        table.append(r & 0xFFFFFFFF)
    return table


_OGG_CRC = _ogg_crc_table()


def _ogg_crc(data):
    c = 0
    for byte in data:
        c = ((c << 8) & 0xFFFFFFFF) ^ _OGG_CRC[((c >> 24) & 0xFF) ^ byte]
    return c


def fix_ogg_length(path, n_samples):
    """FFmpeg's native Vorbis encoder writes the final granule position
    rounded up to its block size, so decoders would play a few samples of
    padding and break seamless loops. Rewrite the last page's granule to the
    true length (and recompute that page's CRC)."""
    data = bytearray(open(path, "rb").read())
    pos, last = 0, None
    while pos < len(data):
        if data[pos:pos + 4] != b"OggS":
            raise RuntimeError("bad ogg page at %d" % pos)
        nseg = data[pos + 26]
        body = sum(data[pos + 27:pos + 27 + nseg])
        last = pos
        pos += 27 + nseg + body
    nseg = data[last + 26]
    end = last + 27 + nseg + sum(data[last + 27:last + 27 + nseg])
    old = struct.unpack_from("<q", data, last + 6)[0]
    if old < n_samples:
        raise RuntimeError("encoder produced fewer samples than expected")
    struct.pack_into("<q", data, last + 6, int(n_samples))
    data[last + 22:last + 26] = b"\0\0\0\0"
    struct.pack_into("<I", data, last + 22, _ogg_crc(bytes(data[last:end])))
    with open(path, "wb") as f:
        f.write(data)
    return old


def write_ogg(path, stereo, ffmpeg, bitrate="160k"):
    st = np.clip(np.asarray(stereo, dtype=np.float64), -1.0, 1.0)
    pcm = np.ascontiguousarray(st.T).astype("<f4").tobytes()
    tmp = path[:-4] + ".tmp.ogg"
    cmd = [ffmpeg, "-y", "-v", "error", "-f", "f32le", "-ar", str(SR), "-ac", "2",
           "-i", "pipe:0", "-c:a", "vorbis", "-strict", "experimental",
           "-b:a", bitrate, "-ar", str(SR), "-ac", "2", "-map_metadata", "-1",
           "-fflags", "+bitexact", "-flags:a", "+bitexact", tmp]
    subprocess.run(cmd, input=pcm, check=True)
    fix_ogg_length(tmp, st.shape[1])
    os.replace(tmp, path)
