# Cubie Gates art sources

Re-run the rasterizer (from this folder) after editing any SVG:
`cd raster && /Volumes/Work/Raj/Project/Github-Game/Game-SubwaySurfer/tools/godot/bin/Godot.app/Contents/MacOS/Godot --headless --script rasterize.gd`
(add `-- icons`, `-- app` or `-- fx` to build only one group; `-- zoom coin star` renders single icons at 256 px into `preview/zoom.png`).

- `../../game/assets/svg/*.svg`: 47 UI icons (256 viewBox, outline `#1B1240` 11 px, gradient fill + gloss). Godot imports them directly.
- `icon_full.svg` (512, store and project icon), `icon_foreground.svg` / `icon_background.svg` / `icon_monochrome.svg` (432, Android adaptive layers). `icon_full.svg` embeds the same foreground art scaled 1.5x, and the monochrome layer traces it, so change all of them together.
- `fx/*.svg`: white, tintable particle textures (128 viewBox), exported to `game/assets/textures/`.
- `contact_sheet.png` and `preview/`: review renders only, not used by the game.
