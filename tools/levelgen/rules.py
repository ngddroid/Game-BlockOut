"""Cubie Gates - authoritative puzzle rules (Python twin of game/core/board_model.gd).

Coordinates: x grows right, y grows down. Cell index i = y*W + x. Masks are Python ints.
Sides: 0=top, 1=right, 2=bottom, 3=left. Portal offset is x (top/bottom) or y (left/right).

A move is one finger gesture:
  [k, x, y]   relocate cubie k so its anchor is at (x, y)  (must be reachable through free floor)
  [k, -1, p]  cubie k travels (through free floor) to a spot in front of portal p and leaves.
"""
from __future__ import annotations

SHAPES = [
    [(0, 0)],                                   # 0  1x1
    [(0, 0), (1, 0)],                           # 1  2x1
    [(0, 0), (0, 1)],                           # 2  1x2
    [(0, 0), (1, 0), (0, 1), (1, 1)],           # 3  2x2
    [(0, 0), (1, 0), (2, 0)],                   # 4  3x1
    [(0, 0), (0, 1), (0, 2)],                   # 5  1x3
    [(0, 0), (0, 1), (1, 1)],                   # 6  L3
    [(0, 0), (1, 0), (0, 1)],                   # 7  L3
    [(0, 0), (1, 0), (1, 1)],                   # 8  L3
    [(1, 0), (0, 1), (1, 1)],                   # 9  L3
    [(0, 0), (0, 1), (0, 2), (1, 2)],           # 10 L4
    [(0, 0), (1, 0), (2, 0), (0, 1)],           # 11 L4
    [(0, 0), (1, 0), (1, 1), (1, 2)],           # 12 L4
    [(2, 0), (0, 1), (1, 1), (2, 1)],           # 13 L4
    [(1, 0), (1, 1), (1, 2), (0, 2)],           # 14 J4
    [(0, 0), (0, 1), (1, 1), (2, 1)],           # 15 J4
    [(0, 0), (1, 0), (0, 1), (0, 2)],           # 16 J4
    [(0, 0), (1, 0), (2, 0), (2, 1)],           # 17 J4
    [(0, 0), (1, 0), (2, 0), (1, 1)],           # 18 T
    [(1, 0), (0, 1), (1, 1), (2, 1)],           # 19 T
    [(0, 0), (0, 1), (0, 2), (1, 1)],           # 20 T
    [(1, 0), (1, 1), (1, 2), (0, 1)],           # 21 T
    [(1, 0), (2, 0), (0, 1), (1, 1)],           # 22 S
    [(0, 0), (0, 1), (1, 1), (1, 2)],           # 23 S
    [(0, 0), (1, 0), (1, 1), (2, 1)],           # 24 Z
    [(1, 0), (0, 1), (1, 1), (0, 2)],           # 25 Z
    [(0, 0), (1, 0), (2, 0), (3, 0)],           # 26 4x1
    [(0, 0), (0, 1), (0, 2), (0, 3)],           # 27 1x4
    [(0, 0), (1, 0), (2, 0), (0, 1), (1, 1), (2, 1)],  # 28 3x2
    [(0, 0), (1, 0), (0, 1), (1, 1), (0, 2), (1, 2)],  # 29 2x3
]
SHAPE_W = [max(c[0] for c in s) + 1 for s in SHAPES]
SHAPE_H = [max(c[1] for c in s) + 1 for s in SHAPES]
DIRS = [(0, -1), (1, 0), (0, 1), (-1, 0)]  # by side
NUM_COLORS = 9


class Level:
    """Static description of a level plus precomputed lookup tables."""

    def __init__(self, data: dict):
        self.data = data
        self.W = W = data["w"]
        self.H = H = data["h"]
        grid = data["grid"]
        self.floor = 0
        for y in range(H):
            for x in range(W):
                if grid[y * W + x] == ".":
                    self.floor |= 1 << (y * W + x)
        self.portals = data["portals"]
        self.cubies = data["cubies"]
        self.pads = data.get("pads", [])
        self.pad_mask = 0
        self.pad_at = {}
        for pd in self.pads:
            i = pd["y"] * W + pd["x"]
            self.pad_mask |= 1 << i
            self.pad_at[i] = pd["c"]
        self.N = W * H
        # neighbours: list of (pid, axis) axis 1 = horizontal, 2 = vertical
        self.nb = []
        for pid in range(self.N):
            x, y = pid % W, pid // W
            lst = []
            if x + 1 < W:
                lst.append((pid + 1, 1))
            if x > 0:
                lst.append((pid - 1, 1))
            if y + 1 < H:
                lst.append((pid + W, 2))
            if y > 0:
                lst.append((pid - W, 2))
            self.nb.append(lst)
        self._pm = {}
        self._ex = {}

    # placement mask of shape s with anchor pid (0 if off-board or not all floor)
    def pm(self, s: int):
        t = self._pm.get(s)
        if t is None:
            W, H = self.W, self.H
            t = [0] * self.N
            for pid in range(self.N):
                x, y = pid % W, pid // W
                if x + SHAPE_W[s] > W or y + SHAPE_H[s] > H:
                    continue
                m = 0
                for cx, cy in SHAPES[s]:
                    m |= 1 << ((y + cy) * W + x + cx)
                if m & ~self.floor:
                    continue
                t[pid] = m
            self._pm[s] = t
        return t

    # exits[s][pid] = list of (portal_index, sweep_mask) valid on the static board
    def ex(self, s: int):
        t = self._ex.get(s)
        if t is None:
            W, H = self.W, self.H
            pm = self.pm(s)
            t = [None] * self.N
            for pid in range(self.N):
                if not pm[pid]:
                    continue
                x, y = pid % W, pid // W
                lst = []
                for pi, p in enumerate(self.portals):
                    side = p["side"]
                    o, ln = p["o"], p["len"]
                    if side in (0, 2):
                        lo, hi = x, x + SHAPE_W[s] - 1
                    else:
                        lo, hi = y, y + SHAPE_H[s] - 1
                    if lo < o or hi > o + ln - 1:
                        continue
                    dx, dy = DIRS[side]
                    sw = 0
                    ok = True
                    for cx, cy in SHAPES[s]:
                        px, py = x + cx + dx, y + cy + dy
                        while 0 <= px < W and 0 <= py < H:
                            b = 1 << (py * W + px)
                            if not (self.floor & b):
                                ok = False
                                break
                            sw |= b
                            px += dx
                            py += dy
                        if not ok:
                            break
                    if ok:
                        lst.append((pi, sw))
                t[pid] = lst
            self._ex[s] = t
        return t


class State:
    __slots__ = ("pos", "alive", "color", "ice", "keys", "exits", "moves", "occ", "failed")

    def __init__(self, lv: Level | None = None):
        if lv is None:
            return
        cs = lv.cubies
        self.pos = [c["y"] * lv.W + c["x"] for c in cs]
        self.alive = [True] * len(cs)
        self.color = [c["c"] for c in cs]
        self.ice = [c.get("i", 0) for c in cs]
        self.keys = set()
        self.exits = 0
        self.moves = 0
        self.failed = False
        occ = 0
        for k, c in enumerate(cs):
            m = lv.pm(c["s"])[self.pos[k]]
            if not m:
                raise ValueError(f"cubie {k} placed on invalid cell")
            if occ & m:
                raise ValueError(f"cubie {k} overlaps")
            occ |= m
        self.occ = occ

    def copy(self) -> "State":
        n = State()
        n.pos = self.pos[:]
        n.alive = self.alive[:]
        n.color = self.color[:]
        n.ice = self.ice[:]
        n.keys = set(self.keys)
        n.exits = self.exits
        n.moves = self.moves
        n.occ = self.occ
        n.failed = self.failed
        return n

    def done(self) -> bool:
        return not any(self.alive)


def movable(lv: Level, st: State, k: int) -> bool:
    if not st.alive[k] or st.ice[k] > 0:
        return False
    lk = lv.cubies[k].get("l", -1)
    if lk >= 0 and lk not in st.keys:
        return False
    return True


def reachable(lv: Level, st: State, k: int, target: int = -1):
    """Return dict pid -> parent pid for positions reachable by cubie k (or early when target found)."""
    s = lv.cubies[k]["s"]
    rail = lv.cubies[k].get("r", 0)
    pm = lv.pm(s)
    start = st.pos[k]
    others = st.occ & ~pm[start]
    seen = {start: -1}
    if start == target:
        return seen
    q = [start]
    nb = lv.nb
    qi = 0
    while qi < len(q):
        cur = q[qi]
        qi += 1
        for nxt, axis in nb[cur]:
            if nxt in seen or (rail and rail != axis):
                continue
            m = pm[nxt]
            if not m or (m & others):
                continue
            seen[nxt] = cur
            if nxt == target:
                return seen
            q.append(nxt)
    return seen


def portal_open(lv: Level, st: State, pi: int) -> bool:
    return st.exits >= lv.portals[pi].get("sh", 0)


def find_exit(lv: Level, st: State, k: int, only_portal: int = -1):
    """Return (portal_index, pid) if cubie k can leave now (one gesture), else None."""
    if not movable(lv, st, k):
        return None
    c = lv.cubies[k]
    s = c["s"]
    rail = c.get("r", 0)
    col = st.color[k]
    exs = lv.ex(s)
    pm = lv.pm(s)
    others = st.occ & ~pm[st.pos[k]]
    cand = []
    for pi, p in enumerate(lv.portals):
        if only_portal >= 0 and pi != only_portal:
            continue
        if p["c"] != col or not portal_open(lv, st, pi):
            continue
        if rail == 1 and p["side"] in (0, 2):
            continue
        if rail == 2 and p["side"] in (1, 3):
            continue
        cand.append(pi)
    if not cand:
        return None
    cset = set(cand)
    # BFS with early exit
    start = st.pos[k]
    seen = {start}
    q = [start]
    qi = 0
    nb = lv.nb
    while qi < len(q):
        cur = q[qi]
        qi += 1
        for pi, sw in exs[cur] or ():
            if pi in cset and not (sw & others):
                return (pi, cur)
        for nxt, axis in nb[cur]:
            if nxt in seen or (rail and rail != axis):
                continue
            m = pm[nxt]
            if not m or (m & others):
                continue
            seen.add(nxt)
            q.append(nxt)
    return None


def find_exit_dep(lv: Level, st: State, k: int):
    """Like find_exit (any portal) but also returns the mask of other cubies' cells that blocked the search.
    If the result is None, the cubie cannot become exitable until one of those cells is freed
    (or exits/keys/ice change)."""
    if not movable(lv, st, k):
        return None, -1
    c = lv.cubies[k]
    s = c["s"]
    rail = c.get("r", 0)
    col = st.color[k]
    exs = lv.ex(s)
    pm = lv.pm(s)
    others = st.occ & ~pm[st.pos[k]]
    cset = set()
    for pi, p in enumerate(lv.portals):
        if p["c"] != col or not portal_open(lv, st, pi):
            continue
        if rail == 1 and p["side"] in (0, 2):
            continue
        if rail == 2 and p["side"] in (1, 3):
            continue
        cset.add(pi)
    if not cset:
        return None, -1
    start = st.pos[k]
    seen = {start}
    q = [start]
    qi = 0
    nb = lv.nb
    dep = 0
    while qi < len(q):
        cur = q[qi]
        qi += 1
        for pi, sw in exs[cur] or ():
            if pi in cset:
                hit = sw & others
                if not hit:
                    return (pi, cur), 0
                dep |= hit
        for nxt, axis in nb[cur]:
            if nxt in seen or (rail and rail != axis):
                continue
            m = pm[nxt]
            if not m:
                continue
            hit = m & others
            if hit:
                dep |= hit
                continue
            seen.add(nxt)
            q.append(nxt)
    return None, dep


def _after_move(lv: Level, st: State):
    st.moves += 1
    for k, c in enumerate(lv.cubies):
        b = c.get("b", 0)
        if b and st.alive[k] and st.moves >= b:
            st.failed = True


def apply_relocate(lv: Level, st: State, k: int, pid: int) -> bool:
    if not movable(lv, st, k):
        return False
    if pid == st.pos[k]:
        return False
    r = reachable(lv, st, k, pid)
    if pid not in r:
        return False
    pm = lv.pm(lv.cubies[k]["s"])
    st.occ = (st.occ & ~pm[st.pos[k]]) | pm[pid]
    st.pos[k] = pid
    m = pm[pid]
    if m & lv.pad_mask:
        # lowest index pad cell decides
        mm = m & lv.pad_mask
        i = (mm & -mm).bit_length() - 1
        st.color[k] = lv.pad_at[i]
    _after_move(lv, st)
    return True


def apply_exit(lv: Level, st: State, k: int, pi: int) -> bool:
    r = find_exit(lv, st, k, pi)
    if r is None:
        return False
    pm = lv.pm(lv.cubies[k]["s"])
    st.occ &= ~pm[st.pos[k]]
    st.alive[k] = False
    st.exits += 1
    kid = lv.cubies[k].get("k", -1)
    if kid >= 0:
        st.keys.add(kid)
    for j in range(len(st.alive)):
        if st.alive[j] and st.ice[j] > 0:
            st.ice[j] -= 1
    _after_move(lv, st)
    return True


def apply_move(lv: Level, st: State, mv) -> bool:
    k, a, b = mv
    if a < 0:
        return apply_exit(lv, st, k, b)
    return apply_relocate(lv, st, k, b * lv.W + a)


def simulate(lv: Level, sol, strict_finish=True) -> bool:
    st = State(lv)
    for mv in sol:
        if not st.alive[mv[0]]:
            return False
        if not apply_move(lv, st, mv):
            return False
        if st.failed:
            return False
    return st.done() if strict_finish else True


def level_ok(lv_data: dict) -> tuple[bool, str]:
    """Full static + dynamic validation of a finished level dict (must include 'sol')."""
    try:
        lv = Level(lv_data)
        State(lv)
    except Exception as e:  # noqa
        return False, f"invalid placement: {e}"
    cols_needed = {c["c"] for c in lv.cubies}
    if lv.pads:
        cols_needed |= {p["c"] for p in lv.pads}
    have = {p["c"] for p in lv.portals}
    if not cols_needed <= have:
        return False, "missing portal colour"
    if not simulate(lv, lv_data["sol"]):
        return False, "solution does not solve"
    return True, "ok"
