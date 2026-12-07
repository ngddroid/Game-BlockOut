"""Hand-designed tutorial levels 1-10 (guaranteed easy wins).

Colours: 0 red, 1 orange, 2 yellow, 3 green, 4 cyan, 5 blue, 6 purple, 7 pink, 8 pearl.
Sides: 0 top, 1 right, 2 bottom, 3 left.
"""
from __future__ import annotations

import random

from rules import Level, simulate, level_ok
import generate as G


def L(w, h, rows, cubies, portals, sol, time, name, tip):
    grid = "".join(rows) if rows else "." * (w * h)
    return {"w": w, "h": h, "grid": grid, "cubies": cubies, "portals": portals, "pads": [], "sol": sol,
            "time": time, "name": name, "tip": tip}


def C(s, c, x, y, **kw):
    d = {"s": s, "c": c, "x": x, "y": y}
    d.update(kw)
    return d


def P(side, o, ln, c):
    return {"side": side, "o": o, "len": ln, "c": c}


def handmade():
    lv = []
    # 1 First Hop: one big red cubie, drag it right into the red portal
    lv.append(L(4, 4, None, [C(3, 0, 0, 1)], [P(1, 1, 2, 0)], [[0, -1, 0]], 0, "First Hop", "drag"))
    # 2 Two Friends: colours must match their portal
    lv.append(L(4, 5, None, [C(3, 0, 0, 3), C(3, 5, 2, 0)], [P(0, 0, 2, 0), P(2, 2, 2, 5)],
                [[0, -1, 0], [1, -1, 1]], 0, "Two Friends", "match"))
    # 3 Make Way: blue blocks red, blue leaves first
    lv.append(L(4, 4, None, [C(3, 0, 0, 2), C(3, 5, 2, 2)], [P(1, 2, 2, 0), P(0, 2, 2, 5)],
                [[1, -1, 1], [0, -1, 0]], 0, "Make Way", "order"))
    # 4 Big Buddies: sizes must fit portal width
    lv.append(L(5, 5, None, [C(4, 2, 1, 4), C(3, 3, 1, 1), C(2, 0, 3, 2)],
                [P(0, 1, 3, 2), P(3, 1, 2, 3), P(1, 2, 2, 0)],
                [[1, -1, 1], [2, -1, 2], [0, -1, 0]], 0, "Big Buddies", "size"))
    # 5 Shaped Up: U-shaped board
    rows = ["..x..", "..x..", ".....", ".....", "....."]
    lv.append(L(5, 5, rows, [C(2, 0, 0, 0), C(2, 5, 4, 0), C(3, 3, 1, 2), C(0, 2, 3, 3)],
                [P(2, 0, 1, 0), P(2, 4, 1, 5), P(1, 2, 2, 3), P(2, 3, 1, 2)],
                [[3, -1, 3], [2, -1, 2], [0, -1, 0], [1, -1, 1]], 0, "Shaped Up", "shape"))
    # 6 Beat the Clock: chain of three, generous timer
    lv.append(L(5, 5, None, [C(3, 6, 0, 0), C(1, 1, 0, 3), C(2, 4, 3, 2)],
                [P(2, 0, 2, 6), P(1, 3, 1, 1), P(0, 3, 1, 4)],
                [[2, -1, 2], [1, -1, 1], [0, -1, 0]], 120, "Beat the Clock", "timer"))
    # 7 Twisty: an L-shaped cubie travels around the board
    lv.append(L(5, 6, None, [C(6, 7, 0, 0), C(18, 3, 2, 2), C(0, 5, 3, 5), C(1, 2, 0, 3)],
                [P(2, 3, 2, 7), P(1, 2, 2, 3), P(3, 5, 1, 5), P(3, 3, 1, 2)],
                [[1, -1, 1], [3, -1, 3], [2, -1, 2], [0, -1, 0]], 150, "Twisty", "path"))
    return lv


def generated(n, name, tip, time, cond, seed0, **over):
    """Generate a small fixed-profile level for the end of the tutorial."""
    for seed in range(seed0, seed0 + 5000):
        rng = random.Random(seed)
        pr = G.make_params(20, rng)
        pr.n = n
        pr.W, pr.H = over.get("W", 6), over.get("H", 6)
        pr.C = over.get("C", 4)
        pr.fill = over.get("fill", 0.6)
        pr.shuffles = over.get("shuffles", 4)
        pr.mech = []
        pr.walls = False
        pr.voids = False
        pr.double_portal = over.get("double", 0.0)
        pr.intro = None
        pr.shape_w = {0: 0.3, 1: 0.6, 2: 0.6, 3: 1.0, 4: 0.3, 5: 0.3, 6: 0.2, 7: 0.2, 8: 0.2, 9: 0.2}
        b = G.construct(rng, pr)
        if not b:
            continue
        data, sol = b
        sol = G.normalize(data, sol)
        if sol is None:
            continue
        sol = G.minimise(data, sol, 2.0)
        sol = G.hill_climb(rng, data, sol, 0.5, over.get("reloc", 1))
        sol = G.minimise(data, sol, 2.0)
        if not cond(data, sol):
            continue
        data["sol"] = sol
        data["time"] = time
        data["name"] = name
        data["tip"] = tip
        return data
    raise RuntimeError(f"tutorial level {n} not found")


def relocs(sol):
    return sum(1 for m in sol if m[1] >= 0)


def tutorial_levels():
    lv = handmade()
    # 8 Rainbow: 4 colours, ~8 cubies, one move-aside
    lv.append(generated(8, "Rainbow", "plan", 150,
                        lambda d, s: 7 <= len(d["cubies"]) <= 9 and relocs(s) == 1
                        and len({c["c"] for c in d["cubies"]}) == 4, 8000, C=4, fill=0.62, reloc=1))
    # 9 Double Doors: one colour owns two portals
    def dd(d, s):
        cols = [p["c"] for p in d["portals"]]
        return any(cols.count(c) >= 2 for c in cols) and 7 <= len(d["cubies"]) <= 10 and relocs(s) <= 2
    lv.append(generated(9, "Double Doors", "double", 160, dd, 9000, C=4, fill=0.68, double=0.5, reloc=1))
    # 10 Packed Party: a fully packed 6x6 board with 5 colours
    lv.append(generated(10, "Packed Party", "packed", 180,
                        lambda d, s: sum(len(G.SHAPES[c["s"]]) for c in d["cubies"]) >= 34 and relocs(s) <= 2
                        and len({c["c"] for c in d["cubies"]}) == 5,
                        10000, C=5, fill=1.0, reloc=1))
    for i, d in enumerate(lv):
        ok, why = level_ok(d)
        if not ok:
            raise RuntimeError(f"tutorial level {i + 1} invalid: {why}")
        d["n"] = i + 1
    return lv


if __name__ == "__main__":
    for d in tutorial_levels():
        print(d["n"], d["name"], f'{d["w"]}x{d["h"]}', "cubies", len(d["cubies"]), "moves", len(d["sol"]),
              "relocs", relocs(d["sol"]), "time", d["time"])
