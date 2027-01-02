# Game reference gallery

Use these in-game frames for a quick look at ApocalypseRV’s art style, scale, and lighting. Attach a relevant frame as a style reference when generating an image. Before changing a scene or asset, capture its current state for comparison. Replace a gallery image only when the look changes clearly, since every replacement stays in Git history.

The game defaults to the low-resolution retro look (`GameSettings.PRESETS[0]`). These frames use the highest preset (`PRESETS[3]`) with default saturation, except `rv-exterior-default`. The driver view shows the gameplay HUD and the title screen shows its normal interface.

## Frames

- [rv-exterior](rv-exterior.jpg) — Desert roadside at dawn, facing the RV’s front corner.
- [rv-exterior-default](rv-exterior-default.jpg) — The same desert view at the game’s default quality.
- [rv-interior](rv-interior.jpg) — The RV cabin from the rear, looking toward the driver’s seat.
- [driving-hud](driving-hud.jpg) — From the driver’s seat with the gameplay HUD visible.
- [driving-rain](driving-rain.jpg) — Rain across the windshield on a bridge crossing.
- [forest-road](forest-road.jpg) — The RV on a forest road in low afternoon light.
- [dust-storm](dust-storm.jpg) — Windblown dust around the parked RV.
- [roadside-site](roadside-site.jpg) — A roadside shed viewed from its forecourt.
- [megashelter-exterior](megashelter-exterior.jpg) — Relay station K7 from its approach in fog.
- [megashelter-interior](megashelter-interior.jpg) — The shelter hall on the ground floor of a relay station.
- [bunker-flooded](bunker-flooded.jpg) — A flooded bunker hall with light reflected on the water.
- [dispatch-room](dispatch-room.jpg) — The powered dispatch room at relay station K7.
- [raker](raker.jpg) — The Raker in a bunker doorway, wearing its torn suit and split mask.
- [slender-speaker](slender-speaker.jpg) — The Slender Speaker looming through fog beside the relay road.
- [barrel-man](barrel-man.jpg) — A concealed Barrel Man caught in the flashlight beam.
- [lighthouse-giant](lighthouse-giant.jpg) — The lighthouse giant at night with its searchlight on.
- [white-apparition](white-apparition.jpg) — A White apparition spotted from the road in daylight.
- [black-apparition](black-apparition.jpg) — A Black apparition emerging in a dark room.
- [reverse-crawler](reverse-crawler.jpg) — The Reverse Crawler crossing the flashlight beam at night.
- [overprint](overprint.jpg) — The Overprint encountered in a bunker.
- [main-menu](main-menu.jpg) — The title screen after the terminal finishes printing.

## Refresh

From the repo root, run `uv run scripts/agent/gallery.py shoot` for the whole gallery or `uv run scripts/agent/gallery.py shoot rv-exterior rv-exterior-default` for selected frames. Each frame is a 1920 × 1080 JPEG. Raw frames and logs stay under `.godot/gallery/`, and captures use isolated settings.

Run `uv run scripts/agent/gallery.py check` to see which frames may be stale based on commits to the game source paths in the [manifest](manifest.json). The manifest records each shot’s UTC date and its base commit on `origin/main`. The report is informational.
