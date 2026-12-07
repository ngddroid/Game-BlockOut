# CUBIE GATES — Master Build Script (single phase)

> Working title **"Cubie Gates: Color Escape"**. It is one constant in `game/config/app_config.gd`, so renaming later is a one-line change.
> Engine: **Godot 4.7.2 stable** (already on this Mac). Target: **Android** (portrait, phones and tablets).
> Test device: **Realme RMX3686**: Android 15, MediaTek MT6877V (Dimensity 1080 class, Mali-G68), 8 GB RAM, 1080×2412 @ 480 dpi.

---

## 0. Why the name and look must change (no Play Store violation)

The reference app installed on the phone (`com.grandgames.catblockjam`) is published on the stores as **"Block Out! – Color Sort Puzzle"** by Grand Games. Our current project folder, app name (`Block Out`) and package (`com.ngstudio.blockout`) use **the same name as that game**. Google Play's *Impersonation* and *Intellectual Property* policies reject apps that copy another app's name, icon, art, characters or screenshots. The *genre mechanic* (slide coloured blocks out through matching gates) is used by many games, for example Color Block Jam (Rollic), Block Out! (Grand Games) and Jelly Block Away. A mechanic is free to use, but the expression of it is not.

So this plan keeps the genre mechanic and makes **everything else original**:

| Reference (we will NOT copy) | Ours |
|---|---|
| Name "Block Out!" | "Cubie Gates" (working title) |
| Package `com.grandgames…` / our `com.ngstudio.blockout` | `com.ngstudio.cubiegates` |
| Toy-brick blocks with studs | **Living jelly-glass "Cubies"** with faces, eyes and emotions |
| Plain coloured edge gates with arrows | **Animated swirl portals** with suction particles |
| Purple toy-box board | Themed **floating trays** that change every world (10 worlds) |
| 3D town with three mascots | Animated stage where the player's own Cubies idle, bounce and react |
| "OUT!" win splash, "PERFECT!" panel | Our own win sequence: portal burst, star fill, chest meter |
| Lives / hearts system | **No lives.** Unlimited play is a selling point. |
| Rocket / blaster / UFO boosters | Hint, Time Freeze, Pop Hammer, Color Magnet (own icons) |
| Their levels | **Our own 10,000 machine-generated, solver-verified levels** |

All fonts are SIL OFL (free to bundle). All sounds and music are synthesised by our own scripts, so we own them completely. All art is our own SVGs and shaders. No reference screenshots or assets are copied into the project; my captures stay in a temporary scratch folder.

---

## 1. What I learned from the reference app (played on your Realme)

**Played:** Level 3 (a 3×3 grid of 2×2 bricks with 5 gates, solved in about 1:30 out of 3:00), its fail flow, Level 4 (six 3×1 bars plus a 12-cell black/white checker column; solved), the win flow, and the Home, Shop, Leaderboard, Teams, Collection and Settings screens.

| Area | Observation | What we do better |
|---|---|---|
| Core rule | Drag a block; it follows the finger through empty cells, collides, and leaves when pushed into a gate of the **same colour** whose width covers it. A gate disappears when its colour is cleared. | Same core rule, plus a hint system, combos, stars and character feedback. |
| Board | Unit grid; blocks are polyominoes (1×1, 2×2, 3×1, ...); non-rectangular boards (U shapes) appear in the store screenshots. | Same flexibility, plus walls, rails, ice, locks, paint pads, shutters and bombs (section 5). |
| Pressure | A 3:00 timer even on early levels. Out of time: "+30 s for 900 coins", then "Continue? lose 1 life", then Failed. | No timer on L1–5. Timers are **computed from the solver** so they are always fair. Levels 1–10 can never be lost. |
| Win | Logo splash, then "PERFECT!" +20 coins, Continue, and "watch ad for ×2". | 1–3 stars, a combo bonus, a star-chest meter, coins flying to the counter, and a ×2 ad (mocked in debug). |
| Meta | Home with a level button; bottom bar Shop / Leaderboard (L21) / Home / Teams (L35) / Collection (L95). Settings: notifications, sound, music, Facebook login, Support, Terms & Privacy, delete account. | Bottom bar Shop / Themes / Home / Journey map / Rewards. Daily challenge, spin, login calendar, achievements, profile, colour-blind mode, haptics. Fully offline. |
| Monetisation | Bundles at ₹220 and ₹550, lives, booster bundles. | Coins earned by play; spent in the Theme Store and on boosters. The ad service is a mock now (real ads later). |
| Market | In AppMagic's Q3-2026 hybrid-casual puzzle ranking, Block Out! is #2 and Color Block Jam is #5. Six of the top ten use flow or conveyor mechanics. | Proven genre. We compete on feel (juicy characters), fairness (verified levels, no lives) and personalisation (themes). |

---

## 2. Game design summary

**Core loop:** open level → drag Cubies to their matching portal → combos → win → coins and stars → spend in the store or on themes → next level.

### Rules (implemented exactly like this in `BoardModel.gd` and in the Python generator)
1. The board is a W×H grid. Each cell is `FLOOR`, `VOID` (outside the board shape) or `WALL`.
2. A **Cubie** is a polyomino with a colour (0–8) and a position. A drag moves it one cell at a time along the finger's path through free floor cells (path-following, so it can turn corners). On release it snaps to the cell with a spring animation.
3. A **Portal** sits on the board edge: side (T/B/L/R), start, length and colour. A Cubie leaves when it is pushed outward across that edge, it has the same colour, and its whole width along the edge fits inside the portal span.
4. When the last Cubie of a colour leaves, that colour's portals close with an animation.
5. **Win:** every Cubie has left. **Lose:** the timer reaches 0. The player can continue with +30 s for coins; the price grows each time. Levels 1–10 give a free +60 s instead, so they cannot be lost.
6. **Stars:** 3★ when at least 50 % of the time is left, 2★ at 25 % or more, otherwise 1★. Levels without a timer always give 3★.
7. **Combo:** each Cubie that leaves within 1.6 s of the previous one raises the combo (×2, ×3, ...). This gives bonus coins, adds +1 s to the clock from ×3 upward, and shows a pop-up word (Sweet! / Great! / Amazing! / Unstoppable!).

### Our own additions (not in the reference)
1. **Living Cubies**: eyes follow the finger and glance at their portal; they blink; they squash and stretch when picked or dropped; they wobble when they bump something; they sweat in the last 10 s; they cheer as they jump through the portal.
2. **Combo chains** with time bonus and escalating sounds.
3. **3-star rating**, plus a **star chest** that opens every 30 stars.
4. **Hint booster** backed by the stored, verified solution. It shows a glowing ghost path for the next move.
5. **No lives**: the player can always keep playing.
6. **Colour-blind mode**: every colour also gets a symbol (●▲■◆★♥✚☾⬢) on both the Cubie and its portal.
7. **Daily Challenge** (one special level per day, drawn from 366 pre-verified levels), a **Lucky Spin** and a **7-day login calendar**.
8. **Theme Store**: Cubie skins, tray skins and backgrounds, with live preview, bought with coins.
9. **Journey map**: 10,000 nodes across 100 chapters in 10 rotating worlds, with milestone chests every 25 levels.
10. **Achievements** (30 or more) with coin rewards, and a **profile** (avatar, name, stats).
11. **Haptics** on Android with intensity control.
12. **Fully offline**. The only Android permission is `VIBRATE`.

---

## 3. Art direction: "Glossy Jelly Toys" (all in-house, all HD)

The game is 2D rendered with GPU shaders, so it stays razor sharp on any screen (1080×2412 and tablets). There are no low-resolution bitmaps.

### The playground (the largest share of the art effort)
- **Cubie shader** (`cubie.gdshader`): a rounded-polyomino signed-distance shape with anti-aliased edges. It has a top highlight, a soft gloss strip, a rim light, jelly subsurface glow, an inner bevel and a contact shadow. Spring-driven squash and stretch is done in the vertex stage. Faces are a separate layer (eyes, pupils, mouth states: idle, happy, worried, cheering, sleeping, frozen).
- **Portal shader** (`portal.gdshader`): a rotating colour swirl with pulsing chevrons, plus particles drawn into the portal. On exit it flashes and a burst ring expands. On close, an iris shuts.
- **Tray shader** (`tray.gdshader`): a rounded tray with bevel, inner shadow and a subtle per-world pattern (wood grain, frosted glass, neon grid, candy stripe, ...). Floor cells have a soft inset and a faint checker. Walls look like carved stone or crystal. Void cells show the background.
- **Effects:** drag trail, dust puffs on bump, sparkle burst and confetti on exit, a frost overlay shader for Time Freeze, a shockwave and short screen shake for the Hammer, a vortex for the Magnet, and a hint ghost path with marching dots.
- **Backgrounds:** an animated gradient, parallax shapes and bokeh particles. 10 world themes: Candy Meadow, Coral Reef, Sunset Dunes, Frost Peaks, Neon City, Lava Forge, Crystal Caves, Cloud Kingdom, Jungle Ruins, Cosmic Bay. Each 100-level chapter uses one world with a hue variation, so later chapters also look fresh.

### UI
- **Fonts (SIL OFL):** *Lilita One* for headings and *Fredoka* for body text. Labels get a thick outline and a drop shadow so they look like a game, not an app.
- **Buttons:** glossy pills with bevel. On press they scale to 0.92 and spring back, with a click sound and light haptics. Disabled buttons are desaturated.
- **Dialogs:** a blurred, dimmed backdrop (backbuffer blur shader), an elastic pop-in and a ribbon title.
- **Icons:** hand-authored SVGs (coin, star, gear, home, shop, palette, map, gift, lock, hint, freeze, hammer, magnet, chest, trophy, back, play). Godot imports SVGs at the right scale, so they stay crisp.
- **App icon:** a happy jelly Cubie leaping out of a glowing swirl portal on a vibrant gradient. Delivered as an Android adaptive icon (432 px foreground and background layers, plus a monochrome layer) and a 512 px Play Store icon.
- **Transitions:** an iris wipe shaped like a Cubie silhouette between scenes, and slide or fade for tabs.

---

## 4. Screens and flow

```
Boot (Godot static splash, same colour)
 └─ Splash (animated: Cubies hop into a portal, logo drops, loading bar while levels load)
     ├─ first launch → Onboarding (4 pages, NO skip button; Next / swipe; last page "Let's Play!") → Level 1
     └─ otherwise → Main (bottom bar)
          ├─ Shop      coin packs (IAP placeholders "coming soon"), booster packs, free coins (mock ad, debug only)
          ├─ Themes    Cubie skins / tray skins / backgrounds; preview → buy with coins → equip
          ├─ Home      animated stage, "Level N" play button, daily challenge card, spin, chest meter, coins, settings, profile
          ├─ Journey   virtualised winding map of 10,000 levels (draws only the visible ~20 nodes), chapter banners, jump-to-current
          └─ Rewards   7-day login, Lucky Spin, achievements, star chest
Settings (gear): Music, Sound, Haptics, Colour-blind mode, Language (English for v1), Terms of Service, Privacy Policy, Reset progress (confirm), version
 └─ Terms / Privacy → Legal screen: themed HTML from assets (assets/legal/terms.html, privacy.html)
Game screen: HUD (back/pause, level badge, timer, coins) · board · booster bar
 ├─ Pause: resume / restart / home / sound toggles
 ├─ Win:  stars → coins → (×2 mock ad in debug) → Next / Home
 └─ Fail: +30 s for coins → retry / home
```

### Level unlocking (as you asked)
- In **debug and release**, only **Level 1** is unlocked on a fresh install. Each win unlocks the next level.
- In **debug** (`OS.is_debug_build()`), tapping any locked level opens a **"Watch Ad to Unlock"** dialog. Pressing **Watch Ad** plays a 3-second mock ad screen, then unlocks that level. `AdService.gd` is an interface with a `MockAdProvider`, so AdMob can be added later without touching game code.
- In **release**, tapping a locked level shakes the lock and shows the toast "Finish Level N first!". The ad dialog is hidden until real ads exist.

### Legal pages (HTML in assets)
Godot has no built-in web view, so I will write a **small Godot Android plugin of our own** (Kotlin, Godot plugin API v2) named `CubieWebView`. It shows a full-screen WebView screen. Godot reads `res://assets/legal/*.html` and passes the HTML string to the plugin (`loadDataWithBaseURL`), so no file-path problems. The HTML is themed like the game (gradient header, back button, rounded cards, our colours; fonts embedded) and Android Back closes it. On desktop or in the editor there is a fallback that renders the text in a themed RichTextLabel screen. The legal text is a template: you fill in the company name and contact email (I will not insert your personal email), and it is not legal advice.

---

## 5. Mechanics and when they unlock

| Level | Mechanic | Visual |
|---|---|---|
| 1–10 | Basics (handcrafted tutorial levels; see section 6) | finger hint overlay |
| 12 | **Stone wall** cells, which cannot move | carved stone with moss or crystal |
| 15 | **Rail Cubie**: moves only horizontally or only vertically | arrow stripes on the body |
| 25 | **Frozen Cubie**: an ice block with a counter N; it cracks each time any Cubie exits and is free at 0 | ice shell with a crack animation |
| 40 | **Lock & Key**: a chained Cubie cannot move until the Cubie carrying its key exits | chains and a padlock, a key badge |
| 60 | **Paint Pad**: a Cubie that moves over the pad changes to the pad's colour | splashy floor tile with drips |
| 80 | **Shutter Portal**: a portal opens only after N Cubies have exited | metal shutter with a counter |
| 120 | **Bomb Cubie**: must exit within N moves, or the level is failed | fuse spark, counter, red pulse |
| 11 / 21 / 31 / 51 | Boosters unlock: Hint, Freeze, Hammer, Magnet (2 free on unlock, with a tutorial) | |

**Boosters (bought with coins):** Hint (100), Time Freeze 15 s (150), Pop Hammer, which sends one Cubie out (200), Color Magnet, which pulls out every Cubie of one colour (300).

---

## 6. Levels 1–10 (handcrafted, guaranteed wins)

| # | Name | Board | Teaches | Timer |
|---|---|---|---|---|
| 1 | First Hop | 3×3, one red 1×1, red portal in line | drag a Cubie into a portal (animated hand) | none |
| 2 | Two Friends | 4×4, red and blue, two portals | colour matching | none |
| 3 | Make Way | 4×4, blue blocks red's path | move one aside first | none |
| 4 | Big Buddies | 5×5 with 1×2 and 2×2 Cubies, 2-wide portals | size must fit the portal | none |
| 5 | Shaped Up | U-shaped board, 3 colours | void cells | none |
| 6 | Beat the Clock | 5×5, 3 colours | timer and stars (120 s for about 6 moves) | 120 s |
| 7 | Twisty | L and T shapes, 4 portals | shapes turn corners along the path | 150 s |
| 8 | Rainbow | 6×6, 4 colours, 8 Cubies | planning order | 150 s |
| 9 | Double Doors | one colour has two portals | choose the best portal | 160 s |
| 10 | Packed Party | fully packed 6×6, 5 colours | first "real" puzzle; the first chest opens | 180 s |

Timers on levels 6–10 are at least 4× the solver's move count × 3 s. Running out of time on levels 1–10 gives a free +60 s. Each level is verified by the solver like every other level.

---

## 7. The 10,000-level engine (the most important script)

**Where:** `tools/levelgen/` (Python 3, using all 8 CPU cores). It runs **offline** on this Mac and writes one compressed pack, `game/assets/levels/levels.dat` (estimated 2–4 MB), which the game ships. The phone never generates levels at runtime, so there are no loading stalls and nothing unpredictable.

### 7.1 Generation (every level solvable by construction)
1. **Reverse construction.** Start from an empty board. Repeatedly either insert a Cubie *backwards* through a portal (the reverse of an exit) and walk it inward, or shuffle an existing Cubie (moves are reversible). Reversing that recorded sequence is a valid solution, so **every base level is solvable**.
2. **Obstacle decoration.** Add walls, rails, ice, locks, paint pads, shutters and bombs according to the level's obstacle budget.
3. **Forward verification.** An A* solver works on "macro moves" (move one Cubie to any reachable cell, or exit). The heuristic is the number of Cubies remaining plus a blocking penalty. States are hashed and the search is capped at 300k expansions. A candidate the solver cannot solve within the cap is **thrown away**. The shortest solution found is stored with the level.
4. **Uniqueness.** Each level gets a canonical hash (with rotations and mirrors normalised), so no two levels are the same.

### 7.2 Difficulty curve: "line by line harder" after Level 10
Progress for level *n* (11…10000):
`p(n) = ln(1 + (n−10)/40) / ln(1 + 9990/40)`.
This rises quickly at first and then flattens: L20 ≈ 0.04, L110 ≈ 0.23, L500 ≈ 0.47, L1000 ≈ 0.59, L3000 ≈ 0.78, L10000 = 1.0.

| Parameter | Formula (clamped) | L11 | L1000 | L10000 |
|---|---|---|---|---|
| Columns × rows | `5+round(4p)` × `6+round(5p)` | 5×6 | 7×9 | 9×11 |
| Colours | `3+round(6p)` | 3 | 7 | 9 |
| Board fill | `0.55+0.45p` | 55 % | 82 % | 100 % (packed) |
| Shape mix | weights shift from 1×1/1×2/2×2 toward L/T/S/long bars | simple | mixed | complex |
| Obstacle budget | `floor(6p)` mechanics active, density `0.05+0.25p` | 0 | 3–4 | 6–7 |
| Reverse shuffle depth | `5+120p` | 5 | ~75 | 125 |
| Time slack | `2.6 − 1.2p` | 2.6× | 1.9× | 1.4× |

**Measured difficulty score** for each candidate:
`S = 1.0·minMoves + 3·dependencyDepth + 2·avgBlockersPerCubie + 4·obstacleLoad + 1.5·branchingFactor + 12/timeSlack`.

**Monotonic rule:** for each level the generator makes about 24 candidates and keeps the one closest to the target `S*(n)`, **subject to `S(n) ≥ S(n−1)`**. If no candidate qualifies, it raises the parameters and tries again. The result is a difficulty that never goes down from one level to the next, as you asked.

**Honest limit:** a phone screen caps the board at about 9×11 cells (touch-friendly cell size). After roughly level 3,000 the difficulty keeps rising more slowly, through tighter timers, denser obstacles and harder obstacle mixes, until it reaches a "Master" ceiling where the expert solve time × 1.4 still fits inside the timer. Every level always remains winnable.

**Timer:** `T = round5((6 + 2.2·minMoves + 0.8·cubies) · slack(n))`, clamped to 30–300 s.

**Labels:** a level is tagged **Hard** or **Super Hard** when *S* crosses tier thresholds (shown on the map and in the HUD with a red banner), with a coin bonus.

### 7.3 Verification ("all levels must be perfect")
- `tools/levelgen/report.py` writes `levels_report.csv` and a difficulty-curve chart (PNG) for review.
- **Godot headless test** `game/tests/replay_all_levels.gd` loads `levels.dat` and replays **every stored solution through the real game rules** (`BoardModel.gd`). It must report **10,000 / 10,000 solved**, and every timer must be at least the solution length × 2.5 s. This proves the Python generator and the game agree.
- The daily challenge pool (366 levels) goes through the same pipeline.

### 7.4 Pack format
Binary and zlib-compressed. An index of offsets allows O(1) loading of any level. Each record holds: size and shape mask, walls, cubies (shape id, colour, position, flags and counters), portals (side, offset, length, colour, shutter count), pads, timer, difficulty tier and the solution moves.

---

## 8. Sound (original, synthesised by our own scripts)

`tools/audio/` uses Python and numpy (FM, subtractive and Karplus-Strong synthesis plus a reverb) and writes WAV for sound effects (low latency) and OGG for music.
- **SFX (30+):** UI click/back, pop-up open/close, Cubie pick (squish), drop (soft thud), bump (boing), portal exit (whoosh + pop + sparkle), combo ×2…×6 (rising pentatonic), coin fly and collect, star 1/2/3, win fanfare, fail sting, timer tick, last-10-s heartbeat, freeze shimmer, hammer smash, magnet whirl, hint chime, level unlock, purchase, spin ticks and win, chest open.
- **Music:** three loops: Home (bouncy marimba), Gameplay (calm groove) and Tension (a layer that fades in during the last 20 s). Music and SFX each have their own bus and volume setting.
- **Honest note:** synthesised music sounds pleasant and casual, but it is not studio-composed. The audio pipeline lets you drop in professionally made tracks later by replacing files only.

---

## 9. Technical architecture (Godot 4.7.2, typed GDScript)

```
BlockOut/                       (existing folder; the Android Studio Compose stub is left untouched)
├─ GAME_MASTER_PLAN.md
├─ game/                        Godot project
│  ├─ project.godot             1080×1920 base, stretch canvas_items + expand, portrait, GL Compatibility renderer
│  ├─ config/app_config.gd      name, package, prices, feature flags
│  ├─ autoload/                 GameState (save/load, checksum), Economy, LevelDB, AudioManager, Haptics,
│  │                            SceneRouter (transitions), ThemeManager, AdService (mock), Achievements, Daily
│  ├─ core/                     BoardModel.gd (pure rules, no UI), LevelCodec.gd, Solver-lite (hint fallback)
│  ├─ scenes/boot|onboarding|main|home|shop|themes|journey|rewards|settings|legal|game|ui
│  ├─ assets/shaders|svg|fonts|audio|levels|legal
│  ├─ addons/cubie_webview/     editor export plugin that bundles the Android AAR
│  └─ tests/                    replay_all_levels.gd, save_tests.gd, economy_tests.gd (headless)
├─ android_plugins/cubie_webview/  Kotlin plugin source (Gradle, depends on org.godotengine:godot:4.7.2.stable)
└─ tools/levelgen/ · tools/audio/ · tools/art/ (SVG sources, icon export)
```

- **Rendering:** GL Compatibility (OpenGL ES 3) for the widest device support. All effects are custom canvas shaders. CPUParticles2D for safety. Target 60 fps. Texture compression ETC2/ASTC.
- **Input:** a single-touch drag controller with path-following and cell snapping. Multitouch is ignored. Touch slop is 8 dp.
- **Save:** `user://save.json` with a checksum, written atomically (temp file, then rename). It stores coins, progress, stars per level, inventory, owned and equipped themes, settings, daily and streak state, and achievements.
- **Android export:** Gradle build (needed for the plugin), package `com.ngstudio.cubiegates`, minSdk 24, targetSdk 36, arm64-v8a + armeabi-v7a, immersive, portrait, safe-area aware, 16 KB page-size compatible (a current Play requirement). Permissions: `VIBRATE` only.
- **Android behaviour:** Back closes a dialog, then goes back a screen, then asks to confirm exit. The timer pauses when the app loses focus. The screen stays on during play.

---

## 10. Execution order (one continuous phase)

| Step | Work | Done when |
|---|---|---|
| 1 | Setup: Godot project, folder layout, export templates, fonts, Python virtualenv with numpy, debug keystore check | the empty project exports and runs on the Realme |
| 2 | `BoardModel.gd` rules engine plus headless unit tests | the rules pass their tests |
| 3 | Level generator, solver, difficulty curve and packer; handcrafted levels 1–10; daily pool | `levels.dat` is built; the curve chart is monotonic |
| 4 | Headless replay of all 10,000 levels through `BoardModel.gd` | 10,000 / 10,000 solved |
| 5 | **Playground:** shaders (Cubie, portal, tray, backgrounds), drag controller, faces and reactions, exit FX, combos, HUD, timer, boosters, win/fail/pause dialogs | the first 10 levels feel juicy at 60 fps on the device |
| 6 | Audio synthesis plus AudioManager and haptics | every action has sound and haptic feedback |
| 7 | Splash, onboarding (no skip), Main with bottom bar, Home stage | flow works from a fresh install |
| 8 | Journey map (virtualised, 10,000 nodes), lock rules, debug watch-ad unlock | debug: ad dialog unlocks any level; release: lock toast |
| 9 | Shop, Theme Store (skins, trays, backgrounds), Rewards (login, spin, chest, achievements), profile | coins can be earned, spent, equipped and persist |
| 10 | Settings plus the Android WebView plugin and themed `terms.html` / `privacy.html` | both pages open in-app, styled, and Back works |
| 11 | App icon (adaptive and Play Store), boot splash, export presets for debug and release | the icon looks right on the launcher |
| 12 | **Device testing on the Realme:** install via adb; scripted runs through every screen; play levels 1–10 and sampled levels (11, 25, 50, 100, 250, 500, 1000, 5000, 10000) using a debug "auto-play solution" button; logcat error scan; FPS overlay; Back button, background/resume, notch and safe area, rotation lock | no errors in logcat, ≥ 55 fps sustained, every flow passes |
| 13 | Fix everything found, retest, and produce the final debug and release APK/AAB | clean pass; I report results with screenshots |

---

## 11. Things your approval covers (downloads and keys)

Approving this plan also approves:
1. **Downloading Godot 4.7.2 Android export templates** from the official Godot GitHub release (about 1 GB). The templates folder on this Mac is currently empty.
2. **Downloading two OFL fonts** (Lilita One and Fredoka) from the Google Fonts GitHub repository.
3. **Installing numpy** from PyPI into a project-local Python virtualenv (`tools/.venv`), used only by the offline generators.
4. **Fetching the Godot Android library** (`org.godotengine:godot:4.7.2.stable`) from Maven Central during the plugin's Gradle build.
5. **Creating a release upload keystore** at `keystore/cubiegates-upload.jks`. The password goes into a git-ignored local file. **You must back this file up**, because Play updates require it.
6. **Installing and uninstalling our APK** on your Realme over adb, and taking screenshots of it.

The plan does **not** include real ads, in-app purchases, analytics, a backend, leaderboards or teams. Those are later phases.

---

## 12. Things only you can do
- Keep the phone unlocked during device testing. Realme's **App Lock** password screen appeared when the screen timed out. I will not enter your password. It helps to raise the screen timeout, or enable *Developer options → Stay awake* while charging.
- Pick the final game name. "Cubie Gates" is a placeholder that I checked against obvious collisions; please run a Play Store search before publishing.
- Review the Terms and Privacy text (template) and add your company and contact details.
- Host the privacy policy at a public URL for the Play Console (a Play requirement, separate from the in-app copy).

---

### Sources
- Block Out! – Color Sort Puzzle (App Store listing): https://apps.apple.com/app/id6752672568
- App-intelligence page for `com.grandgames.catblockjam`: https://marlvel.ai/api/llm/apps/games/com-grandgames-catblockjam
- Hybrid-casual puzzle revenue rankings: https://www.globalgamesforum.com/news/top-grossing-mobile-games-of-december , https://appfigures.com/resources/insights/20250321/3-color-block-jam-crosses-25m-aims-to-join-the-successful-hybrid-casual-club
- Color Block Jam obstacles (official FAQ): https://rollic.helpshift.com/hc/en/24-color-block-jam/faq/570-what-are-the-obstacles-1737731206
- Jelly Block Away (genre neighbour; the reason we avoid "Jelly" in the name): https://apps.apple.com/app/id6743620859
