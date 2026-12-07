"""Cubie Gates level generator: reverse construction -> normalise -> decorate -> verify -> minimise."""
from __future__ import annotations

import math
import random
import time
from collections import deque

from rules import (SHAPES, SHAPE_W, SHAPE_H, Level, State, find_exit, find_exit_dep, apply_exit, apply_relocate,
                   apply_move, simulate, level_ok, reachable)

UNLOCK = {"wall": 12, "void": 13, "rail": 15, "ice": 25, "lock": 40, "paint": 60, "shutter": 80, "bomb": 120}
INTRO = {v: k for k, v in UNLOCK.items() if k != "void"}
OBST_W = {"rail": 1.0, "ice": 1.5, "lock": 2.0, "paint": 2.5, "shutter": 1.0, "bomb": 3.0}

# shape groups -> shape ids
GROUPS = {
    "small": [0, 1, 2], "square": [3], "bar3": [4, 5], "l3": [6, 7, 8, 9],
    "l4": [10, 11, 12, 13, 14, 15, 16, 17], "t": [18, 19, 20, 21], "sz": [22, 23, 24, 25],
    "bar4": [26, 27], "big": [28, 29],
}


def progress(n: int) -> float:
    if n <= 10:
        return 0.0
    return math.log(1 + (n - 10) / 40.0) / math.log(1 + 9990 / 40.0)


class Params:
    pass


def make_params(n: int, rng: random.Random, p_override: float | None = None) -> Params:
    p = progress(n) if p_override is None else p_override
    pr = Params()
    pr.n = n
    pr.p = p
    W = 5 + round(4 * p)
    H = 6 + round(5 * p)
    if rng.random() < 0.35:
        W += rng.choice((-1, 1))
    if rng.random() < 0.35:
        H += rng.choice((-1, 1))
    pr.W = max(5, min(9, W))
    pr.H = max(6, min(11, H))
    C = 3 + round(6 * p) + (rng.choice((-1, 0, 1)) if p > 0.1 else 0)
    pr.C = max(3, min(9, C))
    pr.fill = max(0.5, min(0.92, 0.55 + 0.35 * math.sqrt(p) + rng.uniform(-0.05, 0.04)))
    if p > 0.25 and rng.random() < 0.15:
        pr.fill = 1.0  # occasional fully packed board
    pr.target_reloc = 0.5 + 16.0 * (p ** 0.9)
    pr.climb = 0.08 + 2.0 * p  # seconds of hill climbing
    pr.shuffles = max(2, int((5 + 120 * p) * rng.uniform(0.7, 1.3)))
    pr.depth = 0.3 + 0.5 * p
    g = {
        "small": 1.0 - 0.6 * p, "square": 0.6, "bar3": 0.3 + 0.4 * p, "l3": 0.2 + 0.6 * p,
        "l4": 0.8 * p if n >= 30 else 0.0, "t": 0.6 * p if n >= 40 else 0.0,
        "sz": 0.5 * p if n >= 60 else 0.0, "bar4": 0.4 * p if n >= 50 else 0.0,
        "big": 0.3 * p if n >= 80 else 0.0,
    }
    pr.shape_w = {}
    for grp, w in g.items():
        if w <= 0:
            continue
        ids = GROUPS[grp]
        for s in ids:
            pr.shape_w[s] = w / len(ids)
    # mechanics
    mech = []
    for m in ("rail", "ice", "lock", "paint", "shutter", "bomb"):
        if n >= UNLOCK[m]:
            age = n - UNLOCK[m]
            prob = min(0.8, 0.12 + 0.6 * p + min(0.2, age / 500.0))
            if INTRO.get(n) == m or rng.random() < prob:
                mech.append(m)
    # keep the number of simultaneous mechanics reasonable
    cap = 1 + int(5 * p)
    rng.shuffle(mech)
    intro = INTRO.get(n)
    if intro in mech:
        mech.remove(intro)
        mech.insert(0, intro)
    pr.mech = mech[:cap]
    pr.mech_budget = 1 + int(3 * p * rng.random() + 0.5)
    pr.walls = n >= UNLOCK["wall"] and (INTRO.get(n) == "wall" or rng.random() < 0.25 + 0.35 * p)
    pr.voids = n >= UNLOCK["void"] and rng.random() < 0.2 + 0.4 * p
    pr.slack = 2.6 - 1.2 * p
    pr.double_portal = 0.08 + 0.25 * p
    pr.intro = intro
    if intro:
        # teaching level: one mechanic, smaller and calmer board
        pr.mech = [intro] if intro != "wall" else []
        pr.mech_budget = 1 if intro == "bomb" else 2
        pr.W = max(5, pr.W - 1)
        pr.H = max(6, pr.H - 1)
        pr.C = max(3, pr.C - 1)
        pr.fill = max(0.5, pr.fill - 0.1)
        pr.climb *= 0.4
        pr.target_reloc *= 0.5
        pr.voids = False
    return pr


# ---------------------------------------------------------------- board

def _connected(g, W, H) -> bool:
    cells = [(x, y) for y in range(H) for x in range(W) if g[y][x] == "."]
    if not cells:
        return False
    seen = {cells[0]}
    dq = deque([cells[0]])
    while dq:
        x, y = dq.popleft()
        for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
            nx, ny = x + dx, y + dy
            if 0 <= nx < W and 0 <= ny < H and g[ny][nx] == "." and (nx, ny) not in seen:
                seen.add((nx, ny))
                dq.append((nx, ny))
    return len(seen) == len(cells)


def make_grid(rng: random.Random, pr: Params):
    W, H = pr.W, pr.H
    for _ in range(60):
        g = [["."] * W for _ in range(H)]
        if pr.voids:
            pat = rng.choice(["corners", "notch", "u", "hole", "steps", "cross", "waist"])
            if pat == "corners":
                k = rng.choice((1, 1, 2))
                for (cx, cy) in ((0, 0), (W - 1, 0), (0, H - 1), (W - 1, H - 1)):
                    if rng.random() < 0.7:
                        for d in range(k):
                            g[cy][cx if d == 0 else (cx + (1 if cx == 0 else -1))] = "x"
            elif pat == "notch":
                wdt = 1 if W % 2 else 2
                depth = rng.choice((1, 2))
                row0 = 0 if rng.random() < 0.5 else H - depth
                x0 = (W - wdt) // 2
                for y in range(row0, row0 + depth):
                    for x in range(x0, x0 + wdt):
                        g[y][x] = "x"
            elif pat == "u":
                wdt = max(1, W // 3)
                if (W - wdt) % 2:
                    wdt += 1
                depth = max(1, H // 3)
                x0 = (W - wdt) // 2
                top = rng.random() < 0.5
                for d in range(depth):
                    y = d if top else H - 1 - d
                    for x in range(x0, x0 + wdt):
                        g[y][x] = "x"
            elif pat == "hole":
                sz = 1 if min(W, H) < 7 else rng.choice((1, 2))
                x0 = (W - sz) // 2
                y0 = (H - sz) // 2
                for y in range(y0, y0 + sz):
                    for x in range(x0, x0 + sz):
                        g[y][x] = "x"
            elif pat == "steps":
                for d in range(min(2, W // 3)):
                    for e in range(2 - d):
                        g[d][e] = "x"
                        g[d][W - 1 - e] = "x"
            elif pat == "cross" and W >= 6 and H >= 7:
                for (cx, cy) in ((0, 0), (W - 2, 0), (0, H - 2), (W - 2, H - 2)):
                    for y in range(cy, cy + 2):
                        for x in range(cx, cx + 2):
                            g[y][x] = "x"
            elif pat == "waist" and H >= 7:
                y = H // 2
                g[y][0] = "x"
                g[y][W - 1] = "x"
        if pr.walls:
            nw = rng.randint(1, 1 + int(3 * pr.p) + (1 if W * H > 50 else 0))
            mirror = rng.random() < 0.6
            for _ in range(nw):
                x = rng.randint(1, W - 2)
                y = rng.randint(1, H - 2)
                if g[y][x] == ".":
                    g[y][x] = "#"
                    if mirror and g[y][W - 1 - x] == ".":
                        g[y][W - 1 - x] = "#"
        floor = sum(row.count(".") for row in g)
        if floor >= 12 and _connected(g, W, H):
            return g
    return [["."] * W for _ in range(H)]


def make_portals(rng: random.Random, g, pr: Params, colors):
    W, H = pr.W, pr.H

    def side_cells(side):
        if side == 0:
            return [g[0][x] == "." for x in range(W)]
        if side == 2:
            return [g[H - 1][x] == "." for x in range(W)]
        if side == 1:
            return [g[y][W - 1] == "." for y in range(H)]
        return [g[y][0] == "." for y in range(H)]

    free = {s: side_cells(s) for s in range(4)}
    used = {s: [False] * (W if s in (0, 2) else H) for s in range(4)}
    portals = []

    def place(color, L):
        for _ in range(80):
            side = rng.choices((0, 1, 2, 3), weights=(W, H, W, H))[0]
            n = len(free[side])
            if L > n:
                continue
            o = rng.randint(0, n - L)
            ok = all(free[side][o + i] and not used[side][o + i] for i in range(L))
            # keep a one-cell gap from neighbouring portals for readability
            if ok and o > 0 and used[side][o - 1]:
                ok = rng.random() < 0.3
            if ok and o + L < n and used[side][o + L]:
                ok = rng.random() < 0.3
            if ok:
                for i in range(L):
                    used[side][o + i] = True
                portals.append({"side": side, "o": o, "len": L, "c": color})
                return True
        return False

    for c in colors:
        L = rng.choices((1, 2, 3), weights=(1.0, 2.0 + pr.p, 1.2))[0]
        if not place(c, L) and not place(c, 1):
            return None
    for c in colors:
        if rng.random() < pr.double_portal:
            place(c, rng.choice((1, 2, 2, 3)))
    return portals


# ---------------------------------------------------------------- construction

def _fits(s, portal):
    if portal["side"] in (0, 2):
        return SHAPE_W[s] <= portal["len"]
    return SHAPE_H[s] <= portal["len"]


def _bfs_dist(lv, s, start, others):
    pm = lv.pm(s)
    dist = {start: 0}
    dq = deque([start])
    while dq:
        cur = dq.popleft()
        for nxt, _ax in lv.nb[cur]:
            if nxt in dist:
                continue
            m = pm[nxt]
            if not m or (m & others):
                continue
            dist[nxt] = dist[cur] + 1
            dq.append(nxt)
    return dist


def construct(rng: random.Random, pr: Params):
    g = make_grid(rng, pr)
    colors = rng.sample(range(9), pr.C)
    portals = make_portals(rng, g, pr, colors)
    if portals is None:
        return None
    W, H = pr.W, pr.H
    data = {"w": W, "h": H, "grid": "".join("".join(r) for r in g), "portals": portals, "cubies": [], "pads": []}
    lv = Level(data)
    floor_cells = bin(lv.floor).count("1")
    target = pr.fill * floor_cells
    # lanes in front of portals (shuffles like to park there)
    lane = 0
    for p in portals:
        for i in range(p["len"]):
            for d in range(2):
                if p["side"] == 0:
                    x, y = p["o"] + i, d
                elif p["side"] == 2:
                    x, y = p["o"] + i, H - 1 - d
                elif p["side"] == 1:
                    x, y = W - 1 - d, p["o"] + i
                else:
                    x, y = d, p["o"] + i
                if 0 <= x < W and 0 <= y < H:
                    lane |= 1 << (y * W + x)
    cubies = []
    pos = []
    occ = 0
    ops = []
    filled = 0
    fails = 0
    shuffles_left = pr.shuffles
    shapes = list(pr.shape_w.keys())
    while filled < target and fails < 90:
        pi = rng.randrange(len(portals))
        p = portals[pi]
        allowed = [s for s in shapes if _fits(s, p) and len(SHAPES[s]) <= max(1, target - filled + 2)]
        if not allowed:
            fails += 1
            continue
        s = rng.choices(allowed, weights=[pr.shape_w[a] for a in allowed])[0]
        pm = lv.pm(s)
        exs = lv.ex(s)
        entries = []
        for pid in range(lv.N):
            m = pm[pid]
            if not m or (m & occ):
                continue
            for pj, sw in exs[pid] or ():
                if pj == pi and not (sw & occ):
                    entries.append(pid)
                    break
        if not entries:
            fails += 1
            continue
        e = rng.choice(entries)
        dist = _bfs_dist(lv, s, e, occ)
        far = max(dist.values())
        thr = far * pr.depth * rng.uniform(0.6, 1.2)
        cands = [q for q, d in dist.items() if d >= thr] or list(dist.keys())
        f = rng.choice(cands)
        k = len(cubies)
        cubies.append({"s": s, "c": p["c"], "x": f % W, "y": f // W})
        pos.append(f)
        occ |= pm[f]
        ops.append(("ins", k, pi))
        filled += len(SHAPES[s])
        fails = 0
        # interleaved shuffles proportional to progress
        share = len(SHAPES[s]) / max(1.0, target)
        nsh = int(pr.shuffles * share + rng.random())
        nsh = min(nsh, shuffles_left)
        for _ in range(nsh):
            if _shuffle(rng, lv, cubies, pos, ops, lane, occ_ref := [occ]):
                occ = occ_ref[0]
                shuffles_left -= 1
    for _ in range(shuffles_left):
        occ_ref = [occ]
        if _shuffle(rng, lv, cubies, pos, ops, lane, occ_ref):
            occ = occ_ref[0]
    if len(cubies) < 2:
        return None
    # final positions
    for k, c in enumerate(cubies):
        c["x"] = pos[k] % W
        c["y"] = pos[k] // W
    data["cubies"] = cubies
    sol = []
    for op in reversed(ops):
        if op[0] == "ins":
            sol.append([op[1], -1, op[2]])
        else:
            sol.append([op[1], op[2] % W, op[2] // W])
    return data, sol


def _shuffle(rng, lv, cubies, pos, ops, lane, occ_ref):
    if not cubies:
        return False
    occ = occ_ref[0]
    k = rng.randrange(len(cubies))
    s = cubies[k]["s"]
    pm = lv.pm(s)
    cur = pos[k]
    others = occ & ~pm[cur]
    dist = _bfs_dist(lv, s, cur, others)
    cands = [q for q in dist if q != cur]
    if not cands:
        return False
    wts = [1.0 + dist[q] * 0.3 + (2.5 if pm[q] & lane else 0.0) for q in cands]
    q = rng.choices(cands, weights=wts)[0]
    occ_ref[0] = others | pm[q]
    ops.append(("mv", k, cur))
    pos[k] = q
    return True


# ---------------------------------------------------------------- solution post-processing

def normalize(data, sol, allow_reorder=True, lv=None):
    """Exit cubies as soon as possible and drop/merge redundant moves (exits are always safe without bombs)."""
    lv = lv or Level(data)
    st = State(lv)
    out = []
    i = 0
    n = len(lv.cubies)
    dep = [-1] * n  # -1 = must recheck
    freed = 0
    has_counters = any(("i" in c) or ("l" in c) for c in lv.cubies) or any("sh" in p for p in lv.portals)
    while True:
        if allow_reorder:
            moved = True
            while moved:
                moved = False
                for k in range(n):
                    if not st.alive[k]:
                        continue
                    if dep[k] != -1 and not (dep[k] & freed):
                        continue
                    r, d = find_exit_dep(lv, st, k)
                    if r is not None:
                        pm = lv.pm(lv.cubies[k]["s"])
                        m = pm[st.pos[k]]
                        apply_exit(lv, st, k, r[0])
                        out.append([k, -1, r[0]])
                        freed |= m
                        if has_counters:
                            dep = [-1] * n
                        moved = True
                    else:
                        dep[k] = d
            freed = 0
        if st.done() or i >= len(sol):
            break
        mv = sol[i]
        i += 1
        k = mv[0]
        if not st.alive[k]:
            continue
        pm = lv.pm(lv.cubies[k]["s"])
        before = pm[st.pos[k]]
        if not apply_move(lv, st, mv):
            if mv[1] < 0:
                r = find_exit(lv, st, k)
                if r is None or not apply_exit(lv, st, k, r[0]):
                    return None
                out.append([k, -1, r[0]])
                freed |= before
                if has_counters:
                    dep = [-1] * n
                continue
            return None
        if mv[1] < 0:
            freed |= before
            if has_counters:
                dep = [-1] * n
        else:
            freed |= before & ~pm[st.pos[k]]
            dep[k] = -1
        out.append(list(mv))
    if not st.done():
        return None
    return merge(lv, out)


def merge(lv, sol):
    """Merge consecutive gestures of the same cubie (unless the first ends on a paint pad).
    A merged relocation that returns the cubie to where it started cancels out entirely."""
    W = lv.W
    pos = {k: c["y"] * W + c["x"] for k, c in enumerate(lv.cubies)}
    out = []  # entries: (move, pos_before)
    for mv in sol:
        k = mv[0]
        if out and out[-1][0][0] == k and out[-1][0][1] >= 0:
            prev, before = out[-1]
            m = lv.pm(lv.cubies[k]["s"])[prev[2] * W + prev[1]]
            if not (m & lv.pad_mask):
                out.pop()
                if mv[1] >= 0 and mv[2] * W + mv[1] == before:
                    pos[k] = before  # back where it started: both gestures vanish
                    continue
                out.append((list(mv), before))
                if mv[1] >= 0:
                    pos[k] = mv[2] * W + mv[1]
                continue
        out.append((list(mv), pos[k]))
        if mv[1] >= 0:
            pos[k] = mv[2] * W + mv[1]
    return [m for m, _ in out]


def minimise(data, sol, budget_s=2.0, lv=None):
    """Greedy deletion of relocation moves while the solution stays valid (rules incl. obstacles).
    Deterministic: budget_s is converted to a fixed number of deletion trials."""
    lv = lv or Level(data)
    cur = [list(m) for m in sol]
    trials = int(400 * budget_s)
    prefix = State(lv)
    i = 0
    while i < len(cur):
        if trials <= 0:
            break
        if cur[i][1] >= 0:
            trials -= 1
            st = prefix.copy()
            ok = True
            for mv in cur[i + 1:]:
                if not st.alive[mv[0]] or not apply_move(lv, st, mv) or st.failed:
                    ok = False
                    break
            if ok and st.done():
                del cur[i]
                continue
        apply_move(lv, prefix, cur[i])
        i += 1
    cur = merge(lv, cur)
    return cur if simulate(lv, cur) else sol


def relocs(sol):
    return sum(1 for m in sol if m[1] >= 0)


def hill_climb(rng, data, sol, budget_s, target=99.0):
    """Relocate cubies in the start position (always keeps solvability) to maximise needed relocations."""
    lv = Level(data)
    W = lv.W
    best = sol
    best_m = relocs(sol)
    iters = int(350 * budget_s)
    n = len(lv.cubies)
    H = lv.H
    lane = 0
    for p in lv.portals:
        for i in range(p["len"]):
            for d in range(3):
                if p["side"] == 0:
                    x, y = p["o"] + i, d
                elif p["side"] == 2:
                    x, y = p["o"] + i, H - 1 - d
                elif p["side"] == 1:
                    x, y = W - 1 - d, p["o"] + i
                else:
                    x, y = d, p["o"] + i
                if 0 <= x < W and 0 <= y < H:
                    lane |= 1 << (y * W + x)
    while iters > 0 and best_m < target:
        iters -= 1
        st = State(lv)
        k = rng.randrange(n)
        r = reachable(lv, st, k)
        opts = [q for q in r if q != st.pos[k]]
        if not opts:
            continue
        pmk = lv.pm(lv.cubies[k]["s"])
        q = rng.choices(opts, weights=[3.0 if pmk[o] & lane else 1.0 for o in opts])[0]
        old = st.pos[k]
        c = lv.cubies[k]
        c["x"], c["y"] = q % W, q // W
        cand = normalize(data, [[k, old % W, old // W]] + best, lv=lv)
        if cand is None:
            c["x"], c["y"] = old % W, old // W
            continue
        if relocs(cand) > best_m:
            cand = minimise(data, cand, 1.0, lv=lv)
        m = relocs(cand)
        if abs(m - target) < abs(best_m - target) or (m == best_m and rng.random() < 0.25):
            best, best_m = cand, m
        else:
            c["x"], c["y"] = old % W, old // W
    return best


# ---------------------------------------------------------------- obstacles

def decorate(rng, data, sol, pr: Params):
    if not pr.mech:
        return data, sol, []
    n = len(data["cubies"])
    W = data["w"]
    first = {}
    exit_at = {}
    eb = []
    ex = 0
    for i, mv in enumerate(sol):
        eb.append(ex)
        first.setdefault(mv[0], i)
        if mv[1] < 0:
            exit_at[mv[0]] = i
            ex += 1
    used = set()
    applied = []
    key_id = 0
    base = {"cubies": [dict(c) for c in data["cubies"]], "portals": [dict(p) for p in data["portals"]],
            "pads": [dict(p) for p in data.get("pads", [])]}

    def valid(d):
        return simulate(Level(d), sol)

    for mech in pr.mech:
        budget = pr.mech_budget if mech not in ("bomb", "paint") else max(1, pr.mech_budget // 2)
        if pr.intro == mech:
            budget = max(budget, 2 if mech not in ("bomb",) else 1)
        for _ in range(budget):
            trial = {**data, "cubies": [dict(c) for c in data["cubies"]],
                     "portals": [dict(p) for p in data["portals"]], "pads": [dict(p) for p in data.get("pads", [])]}
            ok = False
            if mech == "ice":
                cands = [k for k in range(n) if k not in used and eb[first[k]] >= 1]
                if cands:
                    k = rng.choice(cands)
                    hi = min(9, eb[first[k]])
                    trial["cubies"][k]["i"] = rng.randint(max(1, hi // 2), hi)
                    used.add(k)
                    ok = True
            elif mech == "lock":
                cands = [k for k in range(n) if k not in used and eb[first[k]] >= 1]
                rng.shuffle(cands)
                for k in cands:
                    keys = [j for j in range(n) if j != k and exit_at[j] < first[k] and "k" not in trial["cubies"][j]
                            and "l" not in trial["cubies"][j]]
                    if keys:
                        j = rng.choice(keys)
                        trial["cubies"][k]["l"] = key_id
                        trial["cubies"][j]["k"] = key_id
                        used.add(k)
                        key_id += 1
                        ok = True
                        break
            elif mech == "rail":
                cands = [k for k in range(n) if k not in used]
                rng.shuffle(cands)
                for k in cands[:6]:
                    c = trial["cubies"][k]
                    axis = 0
                    px, py = c["x"], c["y"]
                    good = True
                    for i in range(first[k], len(sol)):
                        mv = sol[i]
                        if mv[0] != k:
                            continue
                        if mv[1] < 0:
                            side = trial["portals"][mv[2]]["side"]
                            a = 1 if side in (1, 3) else 2
                        else:
                            if mv[2] == py:
                                a = 1
                            elif mv[1] == px:
                                a = 2
                            else:
                                good = False
                                break
                            px, py = mv[1], mv[2]
                        if axis and a != axis:
                            good = False
                            break
                        axis = a
                    if good and axis:
                        c["r"] = axis
                        if valid(trial):
                            used.add(k)
                            ok = True
                            break
                        del c["r"]
            elif mech == "shutter":
                first_exit = {}
                for i, mv in enumerate(sol):
                    if mv[1] < 0:
                        first_exit.setdefault(mv[2], i)
                cands = [pi for pi, i in first_exit.items() if eb[i] >= 1 and "sh" not in trial["portals"][pi]]
                if cands:
                    pi = rng.choice(cands)
                    hi = min(9, eb[first_exit[pi]])
                    trial["portals"][pi]["sh"] = rng.randint(max(1, hi // 2), hi)
                    ok = True
            elif mech == "paint":
                ok = _try_paint(rng, trial, sol, used, first, exit_at)
            elif mech == "bomb":
                order = sorted(exit_at.items(), key=lambda t: t[1])
                early = [k for k, i in order[: max(1, len(order) // 2)] if k not in used]
                if early and not any("b" in c for c in trial["cubies"]):
                    k = rng.choice(early)
                    slack = max(1, round(4 - 3 * pr.p))
                    trial["cubies"][k]["b"] = exit_at[k] + 1 + slack
                    used.add(k)
                    ok = True
            if ok and valid(trial):
                data = trial
                applied.append(mech)
    if not applied:
        data = {**data, **base}
    return data, sol, applied


def _try_paint(rng, trial, sol, used, first, exit_at):
    W = trial["w"]
    lv = Level(trial)
    cubies = trial["cubies"]
    n = len(cubies)
    colors = sorted({p["c"] for p in trial["portals"]})
    if len(colors) < 2:
        return False
    # cells ever covered at rest by any cubie (initial or after relocation)
    landing = {}  # cell -> list of (cubie, move_index)  (initial = -1)
    for k, c in enumerate(cubies):
        m = lv.pm(c["s"])[c["y"] * W + c["x"]]
        for i in range(lv.N):
            if m >> i & 1:
                landing.setdefault(i, []).append((k, -1))
    for idx, mv in enumerate(sol):
        if mv[1] >= 0:
            m = lv.pm(cubies[mv[0]]["s"])[mv[2] * W + mv[1]]
            for i in range(lv.N):
                if m >> i & 1:
                    landing.setdefault(i, []).append((mv[0], idx))
    pad_cells = {p["y"] * W + p["x"] for p in trial.get("pads", [])}
    cand = []
    for cell, lst in landing.items():
        ks = {k for k, _ in lst}
        if len(ks) != 1 or cell in pad_cells:
            continue
        k = next(iter(ks))
        if k in used or any(i == -1 for _, i in lst):
            continue
        if min(i for _, i in lst) > exit_at[k]:
            continue
        cand.append((cell, k))
    if not cand:
        return False
    cell, k = rng.choice(cand)
    true_c = cubies[k]["c"]
    others = [c for c in colors if c != true_c]
    cubies[k]["c"] = rng.choice(others)
    trial.setdefault("pads", []).append({"x": cell % W, "y": cell // W, "c": true_c})
    used.add(k)
    return True


# ---------------------------------------------------------------- metrics

def metrics(data, sol, pr: Params, applied):
    n = len(data["cubies"])
    moves = len(sol)
    reloc = moves - n
    run = 0
    max_run = 0
    for mv in sol:
        if mv[1] >= 0:
            run += 1
            max_run = max(max_run, run)
        else:
            run = 0
    obs = 0.0
    for c in data["cubies"]:
        if c.get("r"):
            obs += OBST_W["rail"]
        if c.get("i"):
            obs += OBST_W["ice"]
        if c.get("l") is not None and "l" in c:
            obs += OBST_W["lock"]
        if c.get("b"):
            obs += OBST_W["bomb"]
    obs += OBST_W["paint"] * len(data.get("pads", []))
    obs += OBST_W["shutter"] * sum(1 for p in data["portals"] if p.get("sh"))
    obs += 0.3 * data["grid"].count("#")
    ncol = len({p["c"] for p in data["portals"]})
    S = 1.0 * moves + 2.5 * reloc + 3.0 * max_run + 2.5 * obs + 0.8 * ncol + 12.0 / pr.slack
    return {"moves": moves, "reloc": reloc, "max_run": max_run, "obs": round(obs, 2), "colors": ncol,
            "cubies": n, "S": round(S, 2)}


def timer_for(moves, cubies, slack):
    t = (6 + 2.2 * moves + 0.8 * cubies) * slack
    t = max(t, 2.5 * moves + 20)
    t = int(math.ceil(t / 5.0) * 5)
    return max(30, min(300, t))


# ---------------------------------------------------------------- candidate

def candidate(n: int, seed: int, p_override=None, minimise_budget=0.0):
    rng = random.Random(seed)
    for _attempt in range(12):
        pr = make_params(n, rng, p_override)
        built = construct(rng, pr)
        if built is None:
            continue
        data, sol = built
        if not simulate(Level(data), sol):
            continue  # should never happen
        sol = normalize(data, sol)
        if sol is None or len(sol) < 2:
            continue
        sol = minimise(data, sol, 1.0)
        if pr.climb > 0:
            sol = hill_climb(rng, data, sol, pr.climb, pr.target_reloc)
        data, sol, applied = decorate(rng, data, sol, pr)
        if pr.intro and pr.intro not in ("wall",) and pr.intro not in applied:
            continue  # intro level must showcase its mechanic
        if pr.intro == "wall" and "#" not in data["grid"]:
            continue
        has_bomb = any("b" in c for c in data["cubies"])
        if not has_bomb:
            s2 = normalize(data, sol)
            if s2 is not None:
                sol = s2
        sol = minimise(data, sol, max(1.0, minimise_budget))
        ok, why = level_ok({**data, "sol": sol})
        if not ok:
            continue
        m = metrics(data, sol, pr, applied)
        data["sol"] = sol
        data["mech"] = applied
        data["intro"] = pr.intro or ""
        data["slack"] = round(pr.slack, 3)
        data["m"] = m
        return data
    return None
