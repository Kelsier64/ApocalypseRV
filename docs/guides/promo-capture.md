# Promo Video Recording

The capture world uses the production main world with a fixed seed and skips the opening. Each shot is staged from its configuration in [shots/](../../tests/playgrounds/promo/shots/). The code is in [tests/playgrounds/promo/](../../tests/playgrounds/promo/).

## Two recording methods

| Recording method | Used where | How to record |
|---|---|---|
| **Live Recording** | The shot you personally operate: first-person, driving, being caught, scavenging | Launch the recording world, record the window or full screen with OBS or other live recording software |
| **Auto Performance** | Camera movements, time-lapse, scripted driving, etc., which do not require operation | `--preview --movie`, Godot Movie Maker outputs frame by frame |

Movie Maker encodes every frame and runs in the low teens of frames per second in practice, slowing the game clock. **Use it only for shots without live player input.** The launch script rejects `--movie` without `--preview`.

## Live Recording

```console
uv run scripts/promo-capture.py
uv run scripts/promo-capture.py --shot B3 --fullscreen
```

The launcher refreshes Godot's project imports before opening the recording window. If the import fails, the terminal prints the path to `import.log`.

Without parameters, it opens R2. Enter the game and press **F2** to open the recording panel. You can switch shots in the same window. The game pauses when the panel is open.

1. Press F2 to open the panel, select the shot on the left, select the variant, press `Load shot` (or double-click).
2. Wait until `Ready` appears in the top-left corner. The panel on the right shows what F3 does for this shot and the recording steps.
3. Select the shot mode, adjust the position, adjust time and weather in `Environment` if needed, then press F12 for a clean screen.
4. Start recording with OBS. Press F3 for a shot with a cue, or operate the player directly for a live walk. Trim the beginning and end during editing.
5. Press `Restart shot` to restart.

| Key | Operation |
|---|---|
| F2 | Toggle recording panel (Esc can also close it) |
| F3 | Trigger the action for this shot |
| F4 | Switch sequentially: player view → free camera → follow shot → player view |
| F8 | Game speed 1 → 0.5 → 0.25 times |
| F12 | Clean screen: hide HUD and top-left status bar |

The game does not close on failure: the status bar shows the reason, press F2 for another shot or restart.

### Compass Walk

```console
uv run scripts/promo-capture.py --shot O7
```

O7 starts in first person in a foggy forest basin with the Electronic Compass already in hand. Walk toward the bearing on its screen until the Megashelter appears through the fog. The default fog hides the facade at the start and lets its paint color come through on the approach. Record the walk live with OBS. F12 hides the HUD and recording status while leaving the device screen visible.

In **F2 → Location**, choose Forest basin, Canyon, Meadow, or Cliffside and press **Teleport to approach**. Each takes you to a generated Megashelter on seed 42 with a different facade paint hue. The panel closes and first-person control resumes after the terrain and compass reading are ready. Teleport to the same location to repeat the approach with your current time and weather settings. **Restart shot** resets the location and the environment to the shot defaults.

### Spawn Items

Aim the active camera at a clear spot within five metres. Press **F2**, choose an item under **Items**, then press **Spawn item**. The panel closes when the item appears. Aiming at a surface places the item just off that surface. Aiming into open space spawns it five metres ahead, where it falls normally.

The picker uses the registered item scenes, including loose equipment. Spawned items behave like regular items in the current outdoor or interior scene. Restarting or switching shots clears them.

### Time and Weather

After the shot is ready, press **F2**, in `Environment` use `Time` to select a time of day (00:00 to 23:59), use `Weather` to switch between sunny, cloudy, rain, fog, or storm. To shoot sandstorms, you can select `Clear` and `Gale`, and shoot in a dry, open area. After closing the panel, you can use the set environment for recording.

Settings apply to the current shot. Switching shots or pressing `Restart shot` will load the original settings of the shot. Time or weather changes arranged in F3 performance will be executed as usual during performance.

In O6, use `Fill light` under `Environment` to adjust the forest fill. Set it to zero to turn off the fill while keeping the flashlight beam. Close the panel to review the lighting at full size.

### Shot Mode

- **Player View**: The official first-person or driver's camera.
- **Free Camera**: Mouse turning, WASD movement, Space/Shift up/down, scroll wheel to adjust speed, Z/X to zoom in/out, smooth turning and movement. Free camera takes over the keyboard, and the player stays in place.
- **Follow Camera**: The camera only follows the target's horizontal orientation, vehicle bumps, tilts, and flips do not affect the camera. **The keyboard and mouse are still the player's** during follow camera, allowing to drive and shoot from outside the vehicle simultaneously. The target is the main subject of the camera (monster, barrel), if there is no main subject, follow the RV.
  - `Follow: keep framing`: Maintain the relative position you set with the free camera.
  - `chase`, `side`, `front`, `high`: Predefined positions behind the vehicle, side, front low angle, and high altitude.
- Monsters judge whether they are seen based on the player's own line of sight, regardless of which camera is on the screen.

### Camera Path

The path is a smooth curve passing through key points, constant speed throughout, only accelerating and decelerating at the beginning and end, no stopping at key points in the middle.

1. Switch to free camera, fly to the start point, press **Enter** to add a key point (Backspace to delete the last one).
2. Add other key points sequentially. The field of view (FOV) is also recorded.
3. Open the panel with F2, set total seconds and whether to accelerate/decelerate at the beginning and end, press `Play rail` to preview.
4. After being satisfied, press `Save rail`, save to `tests/playgrounds/promo/rails/<shot>[-<variant>].json`. These files need to be submitted, and both restart and auto performance will use the same path.

B5, W1–W3 will automatically generate a default path if no path has been saved. After saving, it will use the saved one.

## Auto Performance

```console
uv run scripts/promo-capture.py --shot W1 --variant 4 --preview --movie
uv run scripts/promo-capture.py --shot D3 --preview --movie --exterior
```

`--preview` triggers the shot automatically and exits when it finishes. `--movie` requests a 1920×1080 AVI at 60 FPS. Godot can reduce windowed captures to fit the display. Use `--fps` and `--window-resolution` to adjust output, or `--format Png` for an image sequence. `--exterior` switches scripted driving in O2, O4, D1, D2, D3, and T1 to an exterior follow camera.

Movie Maker starts recording as soon as it launches, including the loading screen in the file. Each recording's folder is in `.godot/promo-captures/`, inside which `take.json` records the frame and seconds where the official performance starts, and editing begins from there.

## Shots

Each shot's F3 action and recording steps are on the recording panel, content from [shots/](../../tests/playgrounds/promo/shots/) each file's `title`,`action`,`steps`. Grouping is as follows:

| Number | Content |
|---|---|
| B1–B6 | Bunker: Flashlight exploration, Black apparition, Raker capturing, Barrel Man, floor overview, engine carrying |
| O1–O5 | Outdoor: Roadside Barrel Man, oil barrel collision, White apparition, Slender Speaker chasing and capturing driver |
| O6 | Night forest. Use E to pick up the Standard Engine just ahead and to the right of the starting position. Drop it with G before using the flashlight. Press F3, aim the flashlight into the opening, and walk forward with W to see the Reverse Crawler cross. Auto performance walks to the reveal and adds a `crawler_crossing` marker to `take.json` |
| O7 | [Compass walk](#compass-walk) through thick fog. Four outdoor approaches to Megashelters on the same seed |
| D1–D6 | Driving: Tree collision, nail strip and junk car, gear shifting, rollover and jack, rolling backward, off-road |
| R1–R3 | Inside: Disassembler, assembler station, car repair and equipment installation |
| R4 | Print revival. F3 triggers the player's death in the RV aisle, followed by two angles of the replacement body printing and a first-person wake-up. Movie Maker marks `death`, `printing`, `print_close`, and `wake` in `take.json` |
| W1–W3 | Main world: Highway aerial view, four terrain comparisons, day and night and weather time-lapse |
| W4 | Scene 19A. Exterior follow shot of the RV in motion. Clear weather, heavy rain, dense fog, and dust transition within one shot |
| W5 | Scene 19B. Follow the RV as it keeps driving. Terrain and weather switch in the same frame |
| T1 | Scenes 1–3. F3 starts driving along the conifer forest highway from T2. After the eyes open, drive a short distance before the cabin speaker plays the identification tone and line 1. Add `--exterior` to capture the exterior follow shot for scene 2. Variant 1 is the ending |
| T2 | Trailer scene 20. Drive five seconds on the forest road. Look left at the previous RV on the shoulder as line 12 plays and reception weakens. When the last syllable stutters, the cabin speaker cuts to silence and “Für Elise” fades in from the heavy fog. Looking through the left window as the giant turns its head, fill light from above and to the side gradually reveals the speaker head. Shift up and accelerate, then look back as it knocks down trees and catches up. The timeline lasts 42 seconds |
| T3 | Promo third segment: After collision, lying on the ground, after opening eyes, first see own arm lying on the ground, look up to see the giant dismantling the roof. When the giant turns around and walks towards, it stares at it crawling backward (live recording uses S, automatic performance does not crawl), when the giant's hand grabs the protagonist, switch to third person, the protagonist stands straight in the hand, is lifted to the speaker and executed |
| T4 | Scene 21, wide pursuit shot. Track from behind and to one side as the giant punches through the rear roof |
| T5 | Scene 22, look back and hit a wreck. Keep the rear roof opening, look in the left mirror, then look ahead. The RV brakes automatically and makes one steering input, hitting the wreck model also used in the flashback |
| T6 | Scene 23, resume from T5’s settled crash pose. The giant approaches as the player opens their eyes on the rear cabin floor, then reaches through the existing roof opening. Switch to third person at contact and finish the execution within the 15.5-second take |

T group's camera shots are shot according to [promo script](../plans/promo-trailer.md), F3 starts the timeline in the camera file.

The 21–23 acts can be individually loaded on the F2 panel, or use `uv run scripts/promo-capture.py --shot T4 --preview --movie`. Switching to `T5` or `T6` allows per-act output. On-site recording of T5's head turn and T6's head lift uses mouse operation, automatic performance follows the event to move the camera.

T4's `take.json` uses `roof_windup_1` to mark the giant's start, `roof_hit_1` and `roof_open` fall on the same frame. From `roof_open`, keep 3.8 seconds of tracking, then connect to T5. T5 marks turning back, evading, colliding, and stopping. Godot log's `PROMO CRASH STATE` records the road position, angle, and panel durability at stopping time, which can be used to calibrate T6, panel durability of 0 indicates there is still a breakage there. T6 sets the giant cue’s `walk_speed` in metres per second to pace the approach from the survivor’s first look up to hand contact. Use the `cut_away` marker for contact and `death` for the cut to black.

When a shot file has `timeline` (the T group, D6, W4, and W5), F3 starts the [timeline](#timeline). Other shots use `setup` for staging and F3 actions. Examples include `tree_row`, `spike_strip`, `monster`, and `recycler`. New shots and variants can reuse the same `setup`. Find the names and fields they read in `prepare` in `promo_outdoor.gd`, `promo_bunker.gd`, and `promo_workshop.gd`. Most F3 actions wait for conditions such as the Raker grabbing the player, the recycler finishing, or a second F3 press to place the jack. They use those events in place of a timed sequence. Shared fields include `drives` (RV physics enabled and unfrozen), `rv_frozen` (physics enabled but the RV held until the action), `autoplay_seconds` (scripted recording length), `autoplay_gears` (scripted shift times), `dark_room` and `bunker_population` (bunker placement criteria), and `player_camera` (return to the player camera before F3).

B1–B6 share the same fort with seed 42. To find other locations, use the official generation rules to scan seeds, results written to `.godot/promo/scout.json`:

```console
uv run scripts/agent/launch-godot.py -- --headless --script res://scripts/promo_scout.gd -- 42 43 44
```

## Opening edit

Record T1 twice with the same screen size. The first recording captures the driver's seat, the second adds `--exterior`. Both use the same script route, continuing T2's planting and ground setup. `take.json` records the start frame, exterior cut point, briefing cut point, and end frame of closing eyes.

```console
uv run scripts/promo-capture.py --shot T1 --preview --movie --window-resolution 1280x720
uv run scripts/promo-capture.py --shot T1 --preview --movie --window-resolution 1280x720 --exterior
uv run scripts/agent/launch-godot.py -- --headless --script res://scripts/promo_narration.gd
uv run scripts/promo-opening.py --cab '<cabin capture folder>' --exterior '<exterior capture folder>'
```

The [editing script](../../scripts/promo-opening.py) uses FFmpeg to export `.godot/promo-opening/promo-scenes-01-03-review.mp4`. FFmpeg needs libass support. Use `--ffmpeg` to select a build with it. The edit aligns the two takes at the recording cue frame and cuts between exterior and cabin views according to the T1 timeline. It keeps the in-cabin identification tone and line 1, mixes in the narrowband exterior line 2, the original line 3, and the start of M2, then burns in English captions.

## Scene 19 edit

Record W2's variants 0 to 3 with the same resolution in the order of grassland, cliff, wetland river, and forest basin. Each pass automatically starts by pausing at the camera movement start point, waits for the stream fog to clear, then records `take.json`'s shooting frame and begins moving.

```console
uv run scripts/promo-capture.py --shot W2 --variant 0 --preview --movie --window-resolution 1280x720
uv run scripts/promo-capture.py --shot W2 --variant 1 --preview --movie --window-resolution 1280x720
uv run scripts/promo-capture.py --shot W2 --variant 2 --preview --movie --window-resolution 1280x720
uv run scripts/promo-capture.py --shot W2 --variant 3 --preview --movie --window-resolution 1280x720
uv run scripts/promo-scene-19.py --takes '<variant 0 folder>' '<variant 1 folder>' '<variant 2 folder>' '<variant 3 folder>'
```

[Editing script](../../scripts/promo-scene-19.py) aligns four passes' shooting frames with the camera movement, switching terrain at 2.67, 5.33, and 8 seconds in the segment, and finally applying a blink. It outputs `.godot/promo-scene-19/promo-scene-19-review.mp4` with M2 and the game's wind sound. You can use `--godot` and `--ffmpeg` to specify the paths for recording and editing tools.

## Weather showcase editing

Open volumetric fog with Forward+, record one pass of W4. F3 or automatic playback will start exterior following, controlled by the timeline for throttle, steering, and weather. RV travels down a canyon highway with seed 314 at about 40 km/h through sunny, heavy rain, thick fog, and sandstorms. The recording uses the game's vehicle and weather sounds, with the dispatch speaker kept quiet.

```console
uv run scripts/promo-capture.py --shot W4 --preview --movie --window-resolution 1280x720
uv run scripts/promo-weather.py --take '<capture folder>'
```

[Editing script](../../scripts/promo-weather.py) extracts a 12-second single shot after acceleration completion based on `take.json`'s `weather_start` and `weather_end` markers, outputting `.godot/promo-weather/promo-weather-review.mp4`. When editing the full film, cut the independent version of W2 to the 13.2-second mark, connect this segment, and return to the driver's seat of T2 with a blink at the end.

## Terrain and weather combined editing

Record W5's variants 0 to 4 with Forward+ and the same resolution, 60 fps. In the order of grassland, cliff road, wetland river bridge, forest basin, and canyon highway, pass the five `Take files` paths to the editing script.

```console
uv run scripts/promo-capture.py --shot W5 --variant 0 --preview --movie --window-resolution 1280x720
uv run scripts/promo-capture.py --shot W5 --variant 1 --preview --movie --window-resolution 1280x720
uv run scripts/promo-capture.py --shot W5 --variant 2 --preview --movie --window-resolution 1280x720
uv run scripts/promo-capture.py --shot W5 --variant 3 --preview --movie --window-resolution 1280x720
uv run scripts/promo-capture.py --shot W5 --variant 4 --preview --movie --window-resolution 1280x720
uv run scripts/promo-landscape-weather.py --takes '<variant 0>' '<variant 1>' '<variant 2>' '<variant 3>' '<variant 4>'
```

[Editing script](../../scripts/promo-landscape-weather.py) takes the driving footage between `cut_in` and `cut_out` in each pass. Each recording first sets the weather for that segment, and during editing, terrain, weather, and environmental sounds are switched together. Output as `.godot/promo-landscape-weather/promo-landscape-weather-sync.mp4`. Previous gradient test cuts are placed in the same folder's `promo-landscape-weather-review.mp4`.

## Timeline

Camera files can have `timeline`: a sequence of events arranged by seconds, F3 or `--preview` starts timing. Time follows the game's physics time, so F8 slow motion and Movie Maker will be synchronized. The format and parameters needed for each action are in [promo_timeline.gd](../../tests/playgrounds/promo/promo_timeline.gd)'s `ACTIONS`, and the method is in [promo_trailer.gd](../../tests/playgrounds/promo/promo_trailer.gd):

| Action | What to do |
|---|---|
| `dispatch_ident` | Play the four-sound identification tone from the interior dispatch speaker |
| `drive` | Cruise along the road, `speed` is speed (km/h), `lateral` is lateral distance from the road center. Give `seconds` during this time to slowly move to a new lateral position (D6 is used to exit the road) |
| `gear`, `brake` | Shift gears. Stop completely and end cruising |
| `line` | The interior dispatch speaker plays the `id`th sentence of the narration |
| `static` | Fix the reception at `level` (0–1), lower values mean more noise, and below clear reception, the sound will be intermittent like in the game; `cut` immediately cuts the currently playing sentence |
| `wind` | Fix the wind at `tier` (0 no wind to 3 strong wind), takes effect immediately |
| `radio_off` | The speaker is completely silent until the end of the shot |
| `weather` | Transition the weather to `to` (clear, rain, or fog) over `seconds` seconds |
| `look` | Within `seconds` seconds, switch the driver's perspective to `yaw`, `pitch` (degrees). `target: "giant"` aims at the middle of the giant's body, `target: "wreck"` aims at the overturned RV, defaulting to follow the next `look`. When setting `return_seconds`, follow for `hold_seconds` seconds (default 0) and gradually bring the view back to the direction before turning. The follow `yaw` is the additional degrees turned left (negative for right), used to avoid the window pillar. Only effective in auto mode, manual recording is controlled by mouse |
| `gaze` | Over `seconds` seconds, the prone player turns toward a point `up` meters above ground on `target` (currently only `giant`), then keeps watching until grabbed. Applies only to scripted playback |
| `eyes` | Use the game's eyelid effect to open or close eyes within `seconds` seconds |
| `giant` | The giant stands on the lane `beyond` meters (default 12) behind the collision pole. When given `bearing`, switch to the driver's eye positioning: calculate the position of the eyes `reveal` seconds after the current RV speed, and the giant stands on the road ahead left `bearing` degrees (negative for right), horizontally `range` meters from the ground. If the ground there is more than `max_rise` (default 2 meters) lower than the road surface, or the line of sight from the eyes to the giant's waist or speaker is blocked, this step fails and the shot should switch to the `distance`. Facing the RV, `facing: "road"` changes to face the road. |
| `giant_watch` | The stationary giant uses its head turn to aim the dispatch speaker at the RV's driver seat, following until `giant_wake` |
| `giant_wake` | Open the giant's AI: it sees the RV as the game originally does, confirms, and chases the vehicle |
| `steer` | When the RV is within `within` meters of hitting the traffic pole, it full-throttle turns toward the traffic pole. Upon impact, it leaves `impact` marker and releases the throttle |
| `giant_smash` | The giant walks to the destroyed RV and smashes the roof, after which the game's AI takes over |
| `giant_release` | After this smash, the giant no longer pays attention to the RV, turns toward the protagonist on the ground, and grabs and executes the protagonist as the game originally does. Without this step, the giant will continue checking the roof, and after approximately twenty seconds, it will go to grab the protagonist |
| `crawl` | When automatically performing, press forward `seconds` seconds, `back` changes to pressing backward. For live recording, keyboard controls are used |
| `marker` | Leave a marker at `take.json` |
| `end` | The camera ends here. Automatic performance stops recording at this time |

`live_controls`'s camera (recollection segment, for example D6) is manually driven by the player during live recording, while `drive`, `gear`, `brake`, and `steer` only take effect during automatic performance

`giant` uses [the official game's head lighting ](../systems/enemies.md#slender-speaker). T2 adds `head_fill` to specify the shooting timing. `at` is the lighting duration from the start of shooting, `seconds` is the fade-in seconds, `energy` is the brightness after fade-in. Both live recording and automatic performance take effect

The camera file has three scene slots: `wreck` is a flipped previous RV (only appearance, not involved in physics, not counted as RV, can be attached to `corpse` corpse), `crash_pole` is a traffic pole placed on the roadside flat ground (game-generated traffic poles are all on the embankment, RV cannot drive there), `invulnerable` allows the protagonist to remain unharmed during the collision. T3 also has `rv_at_pole` (RV stopped on the traffic pole), `prone` (protagonist's limbs intact on the ground; `from_giant` moves the protagonist to the giant's side when the giant starts smashing the car, so the car body won't block the giant's view, `pitch` makes the protagonist face the giant but look down slightly), `cut_away` (when the giant's hand grabs the protagonist's section, it switches to a fixed third-person camera: on the protagonist's side opposite the giant, `back` meters away, horizontally `side` meters, and `up` meters above ground, the camera continuously faces `aim_up` meters above the protagonist, `fov` is the field of view), `engine` and `radio` (turn off engine and car horn). Positions are relative to the camera's `distance` road coordinates `s` and lateral `lateral`

When the timeline format is incorrect, loading the camera fails and displays the reason. `line` and `marker` write the frame number into `take.json`'s `markers`, which is used for subtitle and hard cut points during editing. T3 also marks the giant's `grab`, `lift`, `hold`, `crush` and the protagonist's death `death`; the hard cut point is `death` frame. T3 also marks `cut_away` when the giant grabs the protagonist. When lifting the speaker to the front, entering `hold`, the game's own execution camera takes over until death

### Narration

The narration words are in [narration.json](../../tests/playgrounds/promo/narration.json), concatenated word by word from the game's main manager word library, with pauses between words and sentences matching the game's broadcast. During filming, the car horn's broadcast schedule is disabled and fixed, so it won't interrupt the game's broadcast. When adding sentences during editing, use the following command to export them into WAV, along with each sentence's length and subtitles into `.godot/promo/narration/`:

```console
uv run scripts/agent/launch-godot.py -- --headless --script res://scripts/promo_narration.gd
```

Sentences can include `glitch`, directly incorporating sound anomalies into the audio file: from `from` word, pitch drift (`drift`) and distortion (`distortion`) gradually increase word by word to the end of the sentence, `words` then specifies individual words to stutter (`stutter`), elongate (`stretch`), reverse (`reverse`), be swallowed (`swallow`), or be stuck like a digital buffer (`jam`: the sound gets stuck on a small segment and repeats continuously, `gain` can make the stuck sound louder than the original word, and the following words are not spoken, subtitles only write up to the word that got stuck). The format is in [promo_glitch.gd](../../tests/playgrounds/promo/promo_glitch.gd); the WAV played in the game and exported are the same sound

Words used in narration must be in the word library, and the method to add words is seen in [main manager word library voice](../../assets/audio/dispatch_voice/README.md)

## Test

```console
uv run scripts/test.py --test-filter 'test_promo_*.gd'
uv run scripts/agent/launch-godot.py -- --headless --fixed-fps 60 --script res://tests/test_promo_world.gd -- --all-takes
```

The first command tests representative shots, production actions, and capture controls in `test_promo_world`, and the six trailer takes in `test_promo_trailer`. The second command runs all takes in one process and rebuilds the production world for each take.
