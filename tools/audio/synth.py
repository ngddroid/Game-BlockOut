#!/usr/bin/env python3
"""Cubie Gates audio generator.

Regenerates every sound effect and music loop from code (no samples):

    tools/.venv/bin/python tools/audio/synth.py            # everything
    tools/.venv/bin/python tools/audio/synth.py --only sfx
    tools/.venv/bin/python tools/audio/synth.py --only music
    tools/.venv/bin/python tools/audio/synth.py coin_collect music_game

Outputs
    game/assets/audio/sfx/*.wav    16-bit PCM, 44.1 kHz, mono
    game/assets/audio/music/*.ogg  Ogg Vorbis, 44.1 kHz, stereo, seamless loops

The output is deterministic: all randomness uses fixed, name-derived seeds.
Requires numpy and ffmpeg (FFMPEG env var overrides /opt/homebrew/bin/ffmpeg).
"""

import argparse
import os
import subprocess
import sys
import time

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
if HERE not in sys.path:
    sys.path.insert(0, HERE)
sys.dont_write_bytecode = True  # keep the tools folder free of __pycache__

import dsp  # noqa: E402
import music  # noqa: E402
import sfx  # noqa: E402

ROOT = os.path.abspath(os.path.join(HERE, "..", ".."))
SFX_DIR = os.path.join(ROOT, "game", "assets", "audio", "sfx")
MUSIC_DIR = os.path.join(ROOT, "game", "assets", "audio", "music")
FFMPEG = os.environ.get("FFMPEG", "/opt/homebrew/bin/ffmpeg")


def ffmpeg_check(path):
    p = subprocess.run([FFMPEG, "-v", "error", "-i", path, "-f", "null", "-"],
                       capture_output=True, text=True)
    return p.returncode == 0 and not p.stderr.strip(), p.stderr.strip()


def ffmpeg_decode(path, channels):
    p = subprocess.run([FFMPEG, "-v", "error", "-i", path, "-f", "f32le", "-ac", str(channels), "pipe:1"],
                       capture_output=True, check=True)
    return np.frombuffer(p.stdout, dtype="<f4").reshape(-1, channels).T.astype(np.float64)


def seam_ratio(x):
    """Jump across the loop point relative to the 99.9th percentile of
    ordinary sample-to-sample steps (<= ~1 means the seam is invisible)."""
    x = np.atleast_2d(x)
    d = np.abs(np.diff(x, axis=1))
    typical = np.percentile(d, 99.9)
    jump = np.max(np.abs(x[:, 0] - x[:, -1]))
    return float(jump / (typical + 1e-12))


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("names", nargs="*", help="only render these files (default: all)")
    ap.add_argument("--only", choices=["sfx", "music"], help="render just one group")
    args = ap.parse_args()

    os.makedirs(SFX_DIR, exist_ok=True)
    os.makedirs(MUSIC_DIR, exist_ok=True)
    wanted = set(args.names)
    unknown = wanted - set(sfx.ORDER) - set(music.SONGS)
    if unknown:
        ap.error("unknown names: %s" % ", ".join(sorted(unknown)))

    t_all = time.time()
    rows = []
    failures = []

    if args.only in (None, "sfx"):
        print("Sound effects -> %s" % SFX_DIR)
        for name in sfx.ORDER:
            if wanted and name not in wanted:
                continue
            x = sfx.render(name)
            path = os.path.join(SFX_DIR, name + ".wav")
            dsp.write_wav16(path, x)
            ok, err = ffmpeg_check(path)
            if not ok:
                failures.append((name, err))
            row = (name + ".wav", len(x) / dsp.SR, os.path.getsize(path), dsp.db(np.max(np.abs(x))),
                   sfx.sfx_loudness(x), "ok" if ok else "DECODE ERROR")
            rows.append(row)
            print("  %-18s %6.3f s %8d B  peak %6.1f dBFS  loud %6.1f  %s" % row)

    if args.only in (None, "music"):
        print("Music -> %s" % MUSIC_DIR)
        for name in music.SONGS:
            if wanted and name not in wanted:
                continue
            t0 = time.time()
            print("  %s" % name)
            song, out = music.render(name)
            path = os.path.join(MUSIC_DIR, name + ".ogg")
            dsp.write_ogg(path, out, FFMPEG)
            ok, err = ffmpeg_check(path)
            dec = ffmpeg_decode(path, 2)
            length_ok = dec.shape[1] == song.N
            seam_src = seam_ratio(out)
            seam_dec = seam_ratio(dec)
            status = "ok" if (ok and length_ok) else "ERROR"
            if not ok:
                failures.append((name, err))
            if not length_ok:
                failures.append((name, "decoded %d samples, expected %d" % (dec.shape[1], song.N)))
            lufs = dsp.lufs_integrated(out)
            row = (name + ".ogg", song.N / dsp.SR, os.path.getsize(path), dsp.db(np.max(np.abs(dec))),
                   lufs, status)
            rows.append(row)
            print("    %d BPM, %d bars, %d samples (decoded %d), %.1f LUFS, peak %.1f dBFS, "
                  "seam jump %.2f (src) / %.2f (decoded), %.1f s"
                  % (song.bpm, song.bars, song.N, dec.shape[1], lufs, dsp.db(np.max(np.abs(dec))),
                     seam_src, seam_dec, time.time() - t0))

    print("\nDone in %.1f s. %d files." % (time.time() - t_all, len(rows)))
    if failures:
        for name, err in failures:
            print("FAILED %s: %s" % (name, err))
        sys.exit(1)


if __name__ == "__main__":
    main()
