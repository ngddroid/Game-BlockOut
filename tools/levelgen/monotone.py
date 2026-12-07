"""Make difficulty rise level by level.

Phase B puts every level inside a +-7% band around a never-decreasing target curve, which still lets
neighbouring levels wobble (level 812 a touch easier than 811). This pass removes the wobble: inside
each "segment" (a stretch of levels that unlock no new mechanic or shape), it sorts the boards of each
slot kind (normal / Hard / Super Hard) by their slack-free base difficulty and hands them back to the
slots in ascending order. Each slot then re-derives its timer and S from its own slack.

Because the target is non-decreasing, the k-th smallest of {T(i) +- 7%} stays within +-7% of T(k), so
sorting keeps every level inside its band. The result is that S never decreases from one normal level
to the next, and likewise across consecutive Hard levels and across consecutive Super Hard levels.

Also usable standalone on an existing pack:
  ../.venv/bin/python monotone.py            # rewrites game/assets/levels/levels.dat + levels_report.csv
"""
from __future__ import annotations

import csv
import json
import os
import struct
import sys
import zlib

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)

import generate as G  # noqa: E402

# Levels where something new appears (mechanic intros and new shape groups). Boards never cross these.
BOUNDARIES = sorted(set(G.UNLOCK.values()) | {30, 40, 50, 60, 80, 121})


def _slot_slack(n):
    return round(2.6 - 1.2 * G.progress(n), 3)


def _slot_kind(n):
    if n <= 20 or G.INTRO.get(n):
        return 0
    if n % 50 == 0:
        return 2
    if n % 10 == 0:
        return 1
    return 0


def _segment(n):
    return sum(1 for b in BOUNDARIES if n >= b)


def reorder(levels):
    """levels: finalized level dicts, levels[i]["n"] == i + 1. Reorders in place.
    Returns perm with perm[new_n] = old_n (identity for untouched slots)."""
    groups = {}
    for l in levels:
        n = l["n"]
        if n <= 10 or G.INTRO.get(n):
            continue
        groups.setdefault((_segment(n), _slot_kind(n)), []).append(n)
    perm = {l["n"]: l["n"] for l in levels}
    src = {l["n"]: l for l in levels}
    for slots in groups.values():
        items = sorted(((src[n]["S"] - 12.0 / _slot_slack(n), n) for n in slots))
        for pos, (base, old) in zip(sorted(slots), items):
            l = dict(src[old])
            sl = _slot_slack(pos)
            l["n"] = pos
            l["S"] = round(base + 12.0 / sl, 2)
            l["time"] = G.timer_for(l["mv"], len(l["cubies"]), sl)
            levels[pos - 1] = l
            perm[pos] = old
    return perm


def check(levels):
    """Returns (#normal-level S decreases, #Hard decreases, #Super Hard decreases) after level 10."""
    last = {}
    dec = [0, 0, 0]
    for l in levels[10:]:
        n = l["n"]
        if G.INTRO.get(n):
            continue
        k = _slot_kind(n)
        if k in last and l["S"] < last[k] - 1e-9:
            dec[k] += 1
        last[k] = l["S"]
    return tuple(dec)


# ---------------------------------------------------------------- standalone

def read_pack(path):
    with open(path, "rb") as f:
        data = f.read()
    magic, ver, count, chunk, nb = struct.unpack_from("<4sHIHI", data, 0)
    assert magic == b"CGLV", magic
    head = struct.calcsize("<4sHIHI")
    out = []
    for i in range(nb):
        off, clen, rlen = struct.unpack_from("<III", data, head + 12 * i)
        raw = zlib.decompress(data[off:off + clen])
        assert len(raw) == rlen
        out.extend(json.loads(raw))
    assert len(out) == count
    return out


def main():
    import build_all as B
    path = os.path.join(B.OUT_DIR, "levels.dat")
    levels = read_pack(path)
    before = check(levels)
    perm = reorder(levels)
    after = check(levels)
    for l in levels:
        ok, why = B.level_ok(l)
        if not ok:
            raise RuntimeError(f"level {l['n']} failed validation: {why}")
    rep = os.path.join(HERE, "levels_report.csv")
    rows = list(csv.DictReader(open(rep)))
    by_n = {int(r["n"]): r for r in rows}
    out_band = 0
    worst = 0.0
    new_rows = []
    for l in levels:
        n = l["n"]
        r = dict(by_n[perm[n]])
        T = float(by_n[n]["target"])
        r.update(n=n, S=l["S"], target=by_n[n]["target"], time=l["time"], tier=by_n[n]["tier"],
                 intro=by_n[n]["intro"])
        new_rows.append(r)
        if n > 10:
            lo, hi = B.band(n, T)
            if l["S"] < lo - 0.01 or l["S"] > hi + 0.01:
                out_band += 1
            if _slot_kind(n) == 0:
                worst = max(worst, abs(l["S"] - T) / T)
    moved = sum(1 for k, v in perm.items() if k != v)
    size = B.write_pack(path, levels)
    with open(rep, "w", newline="") as f:
        w = csv.DictWriter(f, fieldnames=list(rows[0].keys()))
        w.writeheader()
        w.writerows(new_rows)
    print(f"decreases normal/hard/super before {before} after {after}; boards moved {moved}; "
          f"outside band {out_band}; worst normal dev {worst * 100:.1f}%; {size / 1e6:.2f} MB")


if __name__ == "__main__":
    main()
