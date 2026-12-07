"""Build the complete Cubie Gates level pack.

  ../.venv/bin/python build_all.py [--levels 10000] [--k 3] [--workers 8]

Phase A  generate K candidates per level in parallel (checkpointed in cache/)
Phase B  pick one candidate per level inside a narrow band around a never-decreasing target curve
         then sort boards within each mechanic segment so S rises level by level (monotone.py)
Phase C  timers, tiers, final validation, pack to game/assets/levels/*.dat, report + chart
"""
from __future__ import annotations

import argparse
import hashlib
import json
import math
import os
import pickle
import struct
import sys
import time
import zlib
from multiprocessing import Pool

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)

import generate as G  # noqa: E402
from rules import SHAPES, level_ok  # noqa: E402
from tutorial import tutorial_levels  # noqa: E402
import monotone  # noqa: E402

ROOT = os.path.abspath(os.path.join(HERE, "..", ".."))
OUT_DIR = os.path.join(ROOT, "game", "assets", "levels")
CACHE = os.path.join(HERE, "cache")
CHUNK = 100
KEEP = ("w", "h", "grid", "cubies", "portals", "pads", "sol")


def slim(d):
    return {k: d[k] for k in KEEP if k in d and (d[k] or k in ("cubies", "portals", "sol", "grid"))}


def _gen(args):
    n, k, p_over = args
    d = G.candidate(n, n * 1000 + k, p_over)
    if d is None:
        return n, k, None
    rec = slim(d)
    rec["S"] = d["m"]["S"]
    rec["m"] = d["m"]
    rec["intro"] = d.get("intro", "")
    rec["slack"] = d["slack"]
    rec["seed_k"] = k
    return n, k, rec


def phase_a(levels, K, pool):
    os.makedirs(CACHE, exist_ok=True)
    pool_all = {}
    block = 500
    for b0 in range(11, levels + 1, block):
        b1 = min(levels, b0 + block - 1)
        path = os.path.join(CACHE, f"cand2_{b0:05d}_{b1:05d}_k{K}.pkl")
        if os.path.exists(path):
            with open(path, "rb") as f:
                pool_all.update(pickle.load(f))
            continue
        t = time.time()
        jobs = []
        for n in range(b0, b1 + 1):
            kk = K * 3 if G.INTRO.get(n) else K  # intro levels get extra candidates
            jobs += [(n, k, None) for k in range(kk)]
        res = {}
        for n, k, rec in pool.imap_unordered(_gen, jobs, chunksize=4):
            if rec is not None:
                res.setdefault(n, []).append(rec)
        for n in res:
            res[n].sort(key=lambda r: r["seed_k"])
        with open(path, "wb") as f:
            pickle.dump(res, f)
        pool_all.update(res)
        print(f"  phase A {b0}-{b1}: {time.time() - t:.1f}s", flush=True)
    return pool_all


def slot_slack(n):
    return round(2.6 - 1.2 * G.progress(n), 3)


def slot_S(r, n):
    """Difficulty of candidate r when played as level n (timer tightness belongs to the slot)."""
    return r["S"] - 12.0 / r["slack"] + 12.0 / slot_slack(n)


def target_curve(pool_all, levels, q=0.4, win=60):
    """Smooth, never-decreasing target S per level: rolling q-percentile of the candidates."""
    per = {}
    for n in range(11, levels + 1):
        if not G.INTRO.get(n):
            per[n] = [slot_S(r, n) for r in pool_all.get(n, [])]
    tgt = {}
    for n in range(11, levels + 1):
        w = max(win, n // 20)
        vals = sorted(v for j in range(max(11, n - w), min(levels, n + w) + 1) for v in per.get(j, []))
        tgt[n] = vals[int(len(vals) * q)] if vals else 0.0
    run = 0.0
    for n in range(11, levels + 1):
        run = max(run, tgt[n])
        tgt[n] = round(run, 2)
    return tgt


def tolerance(T):
    return max(2.0, 0.07 * T)


def slot_kind(n):
    """0 normal, 1 Hard (every 10th level), 2 Super Hard (every 50th level)."""
    if n <= 20 or G.INTRO.get(n):
        return 0
    if n % 50 == 0:
        return 2
    if n % 10 == 0:
        return 1
    return 0


def band(n, T):
    tol = tolerance(T)
    kind = slot_kind(n)
    if kind == 2:
        return T + 0.8 * tol, T + 2.8 * tol
    if kind == 1:
        return T + 0.3 * tol, T + 1.8 * tol
    return T - (2.0 * tol if G.INTRO.get(n) else tol), T + tol


def phase_b(pool_all, levels, K, pool, back=60, batch=8, max_batches=6):
    """Pick one board per level so that its difficulty sits in a narrow band around the target curve.

    A level may use an unused candidate generated for itself or for one of the previous `back`
    levels (their mechanics are already unlocked; nothing from a later level is ever used).
    Mechanic intro levels use only their own candidates and may sit up to 2x tol below the target
    (a teaching breather). When nothing fits the band, fresh candidates are generated on demand,
    steering progress p up or down depending on whether the misses were too easy or too hard.
    """
    tgt = target_curve(pool_all, levels)
    chosen = {}
    used = set()
    extra = 0
    misses = 0
    for n in range(11, levels + 1):
        intro = G.INTRO.get(n)
        T = tgt[n]
        tol = tolerance(T)
        lo, hi = band(n, T)
        kind = slot_kind(n)
        centre = (lo + hi) * 0.5

        def cands():
            if intro:
                src = [(n, i, r) for i, r in enumerate(pool_all.get(n, []))]
            else:
                src = [(m, i, r) for m in range(max(11, n - back), n + 1) if not (G.INTRO.get(m) and m != n)
                       for i, r in enumerate(pool_all.get(m, []))]
            return [t for t in src if (t[0], t[1]) not in used]

        pool_n = cands()
        band_c = [t for t in pool_n if lo <= slot_S(t[2], n) <= hi]
        tries = 0
        p0 = G.progress(n)
        while not band_c and tries < max_batches:
            own = [slot_S(r, n) for r in pool_all.get(n, [])]
            below = sum(1 for v in own if v < lo)
            above = sum(1 for v in own if v > hi)
            step = 0.04 * (tries + 1)
            p_over = p0 + step if below > above else (max(0.0, p0 - step) if above > below else None)
            if p_over is not None:
                p_over = min(1.0, p_over)
            k0 = 100 + tries * batch
            jobs = [(n, k0 + j, p_over) for j in range(batch)]
            for _n, _k, rec in pool.imap_unordered(_gen, jobs):
                if rec is not None:
                    pool_all.setdefault(n, []).append(rec)
                    extra += 1
            pool_all.setdefault(n, []).sort(key=lambda r: r["seed_k"])
            tries += 1
            pool_n = cands()
            band_c = [t for t in pool_n if lo <= slot_S(t[2], n) <= hi]
        if band_c:
            # closeness to the target, with a preference for boards generated for this very level
            if kind:
                # Hard slots: the most involved board in the band (relocation chains), then closeness
                pick = min(band_c, key=lambda t: (-(t[2]["m"]["reloc"] + 2 * t[2]["m"]["max_run"]),
                                                  abs(slot_S(t[2], n) - centre) / tol + 2.0 * (n - t[0]) / back,
                                                  t[0], t[1]))
            else:
                pick = min(band_c, key=lambda t: (abs(slot_S(t[2], n) - T) / tol + 2.0 * (n - t[0]) / back,
                                                  t[0], t[1]))
        else:
            misses += 1
            pick = min(pool_n, key=lambda t: (abs(slot_S(t[2], n) - centre), n - t[0], t[1]))
        used.add((pick[0], pick[1]))
        rec = dict(pick[2])
        rec["origin"] = pick[0]
        rec["tier_slot"] = kind
        chosen[n] = rec
        if n % 500 == 0:
            print(f"  phase B at {n}: extra candidates {extra}, misses {misses}", flush=True)
    print(f"  phase B: extra candidates={extra} band misses={misses}", flush=True)
    return chosen, tgt


def _hash(r):
    return hashlib.sha1(json.dumps([r["w"], r["h"], r["grid"], r["cubies"], r["portals"], r.get("pads", [])],
                                   sort_keys=True).encode()).hexdigest()


def finalize(n, r, tutorial=None, slack=None):
    out = slim(r)
    if tutorial:
        out["time"] = tutorial["time"]
        out["name"] = tutorial["name"]
        out["tip"] = tutorial["tip"]
        out["S"] = 0
        out["tier"] = 0
        out["intro"] = ""
    else:
        m = r["m"]
        moves = len(r["sol"])
        sl = slack if slack is not None else slot_slack(n)
        out["time"] = G.timer_for(moves, len(r["cubies"]), sl)
        out["S"] = round(r["S"] - 12.0 / r["slack"] + 12.0 / sl, 2)
        out["tier"] = int(r.get("tier_slot", 0))
        out["intro"] = r.get("intro", "") or ""
    out["n"] = n
    out["mv"] = len(out["sol"])
    ok, why = level_ok(out)
    if not ok:
        raise RuntimeError(f"level {n} failed validation: {why}")
    if out["time"] and out["time"] < 2.5 * out["mv"] + 20 and n > 10:
        raise RuntimeError(f"level {n} timer too tight")
    return out


def write_pack(path, levels):
    blobs = []
    for i in range(0, len(levels), CHUNK):
        raw = json.dumps(levels[i:i + CHUNK], separators=(",", ":")).encode("utf-8")
        blobs.append((zlib.compress(raw, 9), len(raw)))
    head = struct.pack("<4sHIHI", b"CGLV", 1, len(levels), CHUNK, len(blobs))
    table_size = 12 * len(blobs)
    off = len(head) + table_size
    table = b""
    for comp, rawlen in blobs:
        table += struct.pack("<III", off, len(comp), rawlen)
        off += len(comp)
    with open(path, "wb") as f:
        f.write(head)
        f.write(table)
        for comp, _ in blobs:
            f.write(comp)
    return os.path.getsize(path)


def daily_pool(count=366, workers=8):
    jobs = []
    for i in range(count):
        n = 150 + (i * 37) % 1800
        jobs.append((n, 900000 + i, None))
    res = []
    with Pool(workers) as pool:
        for n, k, rec in pool.imap(_gen_daily, jobs, chunksize=4):
            res.append(rec)
    return res


def _gen_daily(args):
    n, seed, _ = args
    for j in range(20):
        d = G.candidate(n, seed * 31 + j)
        if d is not None:
            rec = slim(d)
            rec["S"] = d["m"]["S"]
            rec["m"] = d["m"]
            rec["slack"] = d["slack"] + 0.2  # daily is a bit more relaxed
            rec["intro"] = ""
            return n, seed, rec
    raise RuntimeError("daily failed")


def chart(levels, tgt, path):
    try:
        from PIL import Image, ImageDraw
    except Exception:  # noqa
        return
    W, H = 1600, 700
    img = Image.new("RGB", (W, H), (24, 18, 60))
    d = ImageDraw.Draw(img)
    xs = [l["n"] for l in levels]
    S = [l["S"] for l in levels]
    T = [l["time"] for l in levels]
    smax = max(S) or 1
    tmax = max(T) or 1
    def px(n):
        return 60 + (math.log10(n) / math.log10(len(levels))) * (W - 100)
    for frac in (0.25, 0.5, 0.75, 1.0):
        y = H - 50 - frac * (H - 100)
        d.line([(60, y), (W - 40, y)], fill=(60, 50, 110))
        d.text((10, y - 6), f"{smax * frac:.0f}", fill=(200, 190, 255))
    for n in (1, 10, 100, 1000, 10000):
        if n <= len(levels):
            d.line([(px(n), 40), (px(n), H - 50)], fill=(60, 50, 110))
            d.text((px(n) - 10, H - 40), f"L{n}", fill=(200, 190, 255))
    pts = [(px(x), H - 50 - s / smax * (H - 100)) for x, s in zip(xs, S)]
    d.line(pts, fill=(255, 210, 60), width=1)
    tp = [(px(n), H - 50 - tgt[n] / smax * (H - 100)) for n in sorted(tgt)]
    if len(tp) > 1:
        d.line(tp, fill=(255, 90, 140), width=3)
    pts = [(px(x), H - 50 - t / tmax * (H - 100)) for x, t in zip(xs, T)]
    d.line(pts, fill=(80, 220, 255), width=1)
    d.text((70, 12), "difficulty S per level (gold), rising target curve (pink), timer seconds (cyan, scaled)  x: level (log)",
           fill=(255, 255, 255))
    img.save(path)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--levels", type=int, default=10000)
    ap.add_argument("--k", type=int, default=3)
    ap.add_argument("--workers", type=int, default=8)
    ap.add_argument("--skip-daily", action="store_true")
    ap.add_argument("--out", default=None)
    ap.add_argument("--cache", default=None)
    a = ap.parse_args()
    global OUT_DIR, CACHE
    if a.out:
        OUT_DIR = a.out
    if a.cache:
        CACHE = a.cache
    os.makedirs(OUT_DIR, exist_ok=True)
    t0 = time.time()
    print("tutorial...", flush=True)
    tut = tutorial_levels()
    print("phase A...", flush=True)
    with Pool(a.workers) as pool:
        pool_all = phase_a(a.levels, a.k, pool)
        print("phase B...", flush=True)
        chosen, tgt = phase_b(pool_all, a.levels, a.k, pool)
    print("phase C...", flush=True)
    final = [finalize(t["n"], t, tutorial=t) for t in tut]
    for n in range(11, a.levels + 1):
        final.append(finalize(n, chosen[n]))
    # sort boards inside each mechanic segment so S rises level by level (see monotone.py)
    perm = monotone.reorder(final)
    # difficulty report: distance from the target band, and the 20-level rolling mean trend
    out_band = 0
    worst = 0.0
    for l in final[10:]:
        T = tgt[l["n"]]
        lo, hi = band(l["n"], T)
        if slot_kind(l["n"]) == 0:
            worst = max(worst, abs(l["S"] - T) / T)
        if l["S"] < lo - 0.01 or l["S"] > hi + 0.01:
            out_band += 1
    drops = monotone.check(final)
    bad = out_band
    size = write_pack(os.path.join(OUT_DIR, "levels.dat"), final)
    with open(os.path.join(OUT_DIR, "shapes.json"), "w") as f:
        json.dump(SHAPES, f, separators=(",", ":"))
    with open(os.path.join(HERE, "levels_report.csv"), "w") as f:
        f.write("n,w,h,cubies,colors,moves,relocs,max_run,obstacles,S,target,time,tier,intro,origin\n")
        for l in final:
            src = chosen[perm[l["n"]]] if l["n"] > 10 else None
            m = src["m"] if src else {"reloc": 0, "max_run": 0, "obs": 0}
            T = tgt.get(l["n"], 0)
            cols = len({c["c"] for c in l["cubies"]})
            f.write(f'{l["n"]},{l["w"]},{l["h"]},{len(l["cubies"])},{cols},{l["mv"]},{m["reloc"]},{m["max_run"]},'
                    f'{m["obs"]},{l["S"]},{T},{l["time"]},{l["tier"]},{l["intro"]},'
                    f'{src["origin"] if src else l["n"]}\n')
    chart(final, tgt, os.path.join(HERE, "difficulty_curve.png"))
    print(f"levels.dat: {len(final)} levels, {size / 1e6:.2f} MB, outside band: {out_band}, worst dev "
          f"{worst * 100:.1f}%, S decreases normal/hard/super: {drops}", flush=True)
    if not a.skip_daily:
        print("daily pool...", flush=True)
        daily = [finalize(i + 1, r, slack=r["slack"]) for i, r in enumerate(daily_pool(366, a.workers))]
        for d in daily:
            d["tier"] = 0
            d["intro"] = ""
        dsize = write_pack(os.path.join(OUT_DIR, "daily.dat"), daily)
        print(f"daily.dat: {len(daily)} levels, {dsize / 1e6:.2f} MB")
    print(f"done in {time.time() - t0:.0f}s")


if __name__ == "__main__":
    main()
