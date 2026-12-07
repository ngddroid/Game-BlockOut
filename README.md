# Cubie Gates

An original Godot 4.7.2 colour-gate puzzle game for Android. Slide jelly Cubies out through the gate of their colour before the clock runs out. It has 10,000 generated levels, each verified solvable, plus a daily challenge.

## Folder map
| Path | What it is |
|---|---|
| `game/` | The Godot project. Open `game/project.godot` in Godot 4.7.2. |
| `game/core/board_model.gd` | Puzzle rules. It must stay identical to `tools/levelgen/rules.py`. |
| `game/scenes/game/` | Gameplay screen: board, Cubies, drag input, boosters, popups. |
| `game/scenes/main/` | Main shell with the Home, Journey map, Shop, Themes and Rewards tabs. |
| `game/scenes/{boot,onboarding,settings,legal}/` | Splash, onboarding (no skip), settings, Terms and Privacy. |
| `game/assets/levels/levels.dat` | Packed levels (zlib JSON chunks of 100) and `daily.dat` (366 daily boards). |
| `game/assets/legal/*.html` | Terms and Privacy pages, shown in the native WebView on Android. |
| `game/addons/cubie_webview/` | Android WebView plugin (Kotlin source in `android_plugins/cubie_webview`). |
| `tools/levelgen/` | Level generator, solver and difficulty curve (`build_all.py`). |
| `tools/export_android.sh` | Builds the APK or AAB. |
| `keystore/` | **Release upload key and its password file. Back these up somewhere safe; never commit or share them.** |

## Build the levels
```bash
cd tools/levelgen
../.venv/bin/python -u build_all.py --levels 10000 --k 3 --workers 7
```
This writes `game/assets/levels/levels.dat`, `daily.dat` and `shapes.json`, plus `levels_report.csv` next to the script. `difficulty_curve.png` is drawn too if Pillow is installed in the venv.

To re-sort an existing pack without regenerating it, run `../.venv/bin/python monotone.py`.

Every level is built by reverse construction, so it is solvable by design. It is then re-checked in Python. The Godot rules twin re-checks it again:
```bash
Godot --headless --path game -s res://tests/replay_all_levels.gd
```

**Difficulty**
- Levels 1–10 are handmade or hand-tuned tutorials.
- From level 11, each level's measured difficulty score sits within ±7% of a target curve that never goes down.
- Inside each stretch of levels that adds no new mechanic, boards are sorted so the score never drops from one level to the next. Hard levels are compared only with Hard levels, and Super Hard only with Super Hard (`monotone.py`).
- The score steps back on purpose only right after a new mechanic appears. That happens 9 times, all before level 121.
- Every 10th level is **Hard** and every 50th is **Super Hard**. These use more involved boards slightly above the curve and pay bonus coins.
- New-mechanic levels are gentler teaching levels.

## Build for Android
```bash
tools/export_android.sh debug apk      # build/CubieGates-debug.apk  (debug: test ads + "watch ad to unlock")
tools/export_android.sh release apk    # signed with keystore/cubiegates-upload.jks
tools/export_android.sh release aab    # for Google Play upload
```
Requirements:
- Godot 4.7.2 with export templates installed.
- Android SDK at `~/Library/Android/sdk`.
- JDK 17+.

## Debug helpers
These environment variables work in debug runs only:
- `CG_LEVEL=n` opens level n in `game/scenes/game/game.tscn`.
- `CG_NOINTRO=1` skips the intro popups.
- `CG_AUTOPLAY=0.4` plays the stored solution with animations.
- `CG_TAB=journey` makes `scenes/main/main.tscn` start on that tab (home, journey, shop, themes or rewards).
- `CG_NO_ADS=1` hides every ad button, previewing what a release build shows.

## Tests
```bash
Godot --headless --path game -s res://tests/replay_all_levels.gd          # every level and daily board solvable
CG_AUTOPLAY=0.25 Godot --path game -s res://tests/flow_test.gd -- /tmp/flow   # UI flow; needs a fresh save
CG_NO_ADS=1 CG_NOINTRO=1 Godot --path game -s res://tests/release_ui_test.gd -- /tmp/rel
```
The flow test covers splash, onboarding, the level 1 win, the debug watch-ad unlock, Settings and the legal pages. It writes the save, so move `~/Library/Application Support/Godot/app_userdata/Cubie Gates/save.json` aside first.

## Not included yet
Real ads, in-app purchases, analytics and cloud save. `game/autoload/ad_service.gd` is the single place to plug in a rewarded-ads SDK. In release builds every "watch ad" button is hidden until then.
