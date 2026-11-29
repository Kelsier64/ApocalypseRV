# Visuals, time, weather, and settings

Outdoor time, sun, weather, fog, and dark adaptation, plus the Esc settings menu and HUD. These primarily affect visuals and sound. Time also drives rest and when some monsters appear. For dark adaptation tuning, see the [dark adaptation guide](../guides/night-vision.md). For fog when leaving the road, see [enemies](enemies.md).

## Features

| Function | Scope | Source | Playground |
|---|---|---|---|
| Time and Sun | Game clock, day and night lighting, date and time on the top right of the screen | [WorldClock](../../world/world_clock.gd) | [day_night](../../tests/playgrounds/day_night_playground.tscn) |
| Weather | Sunny, cloudy, two levels of rain, three levels of fog, naturally changing over time | [WorldWeather](../../world/world_weather.gd) | [weather](../../tests/playgrounds/weather_playground.tscn) |
| Wind and Sand | Four levels of wind, wind direction, gusts. Terrain determines dryness and sand amount. Sand reduces visibility, yellows the sky, and strong winds have flying sand and ground-level sand clumps. Rain curtains tilt with the wind. Crosswinds push RV (see [RV](rv.md#crosswind)) | [WorldWind](../../world/world_wind.gd), [WeatherDust](../../world/weather_dust.gd) | [weather](../../tests/playgrounds/weather_playground.tscn) |
| Appearance of Fog | Persistent distant fog, weather fog, localized fog in forests | [WorldAtmosphereProfile](../../world/world_atmosphere_profile.gd), [world_atmosphere_profile.tres](../../world/world_atmosphere_profile.tres), [ForestFog](../../world/terrain/forest_fog.gd) | [volumetric_fog](../../tests/playgrounds/volumetric_fog_playground.tscn) |
| Visibility Protection on Load | Areas where the terrain hasn't generated yet are covered with fog | [WorldStreamVisibility](../../world/stream_visibility_guard.gd) | |
| Rain | Rain curtain, water splashes, rain sounds, roof shielding | [WeatherRain](../../world/weather_rain.gd), [RainCover](../../world/rain_cover.gd) | [weather](../../tests/playgrounds/weather_playground.tscn) |
| Environmental Sound | Mainly quiet, with occasional distant sounds based on time and location. Faint hum and occasional sounds in indoor instances | [WorldAmbience](../../world/world_ambience.gd), [Material](../../assets/audio/ambience/README.md) | [ambience](../../tests/playgrounds/ambience_playground.tscn) |
| Wind Sound | Quiet when there is no wind. Low wind sounds with gusts when there is wind, tree branches howling in strong winds in forests, RV shell whistling and body claps. Strong winds cover distant sounds outside the RV | [WorldWindAudio](../../world/world_wind_audio.gd), [RVWindAudio](../../rv/vehicle_wind_audio.gd), [Material](../../assets/audio/weather/README.md) | [ambience](../../tests/playgrounds/ambience_playground.tscn) |
| dark adaptation | Grayscale outlines of nearby objects in areas without light | [NightVisionEffect](../../world/night_vision_effect.gd), [DarkAdaptationProfile](../../world/dark_adaptation_profile.gd) | [outdoor_horror](../../tests/playgrounds/outdoor_horror_playground.tscn) |
| Settings | Display, controls, volume preferences and save | [GameSettings](../../core/game_settings.gd) (autoload), [settings_menu.gd](../../player/settings_menu.gd) | |
| HUD and Interface Scaling | HUD display toggle, interface scaling with window size | [HUDVisibility](../../core/hud_visibility.gd), [UILayout](../../core/ui_layout.gd), [IndustrialTheme](../../core/industrial_theme.gd) | |
| Outdoor Art | Shared materials for outdoor buildings and RV | [IndustrialArt](../../world/industrial_art.gd) | [industrial_style](../../tests/playgrounds/industrial_style_playground.tscn) |

Automatic Testing: This system does not have a dedicated test file. Time and weather save/load is in [test_checkpoint_failures.gd](../../tests/test_checkpoint_failures.gd); fog, weather randomness, and wind contracts are in [atmosphere_contracts.gd](../../tests/support/atmosphere_contracts.gd) and [wind_contracts.gd](../../tests/support/wind_contracts.gd), executed by [test_world_contracts.gd](../../tests/test_world_contracts.gd); display settings check is in [validate_settings_display.gd](../../scripts/validate_settings_display.gd), environmental sound selection, intervals, distance, cabin shielding, indoor hum, and wind sound grading, shielding, and RV whistling is in [test_rv_audio.gd](../../tests/test_rv_audio.gd) and [test_poi_transition_persistence.gd](../../tests/test_poi_transition_persistence.gd). The visual appearance of screen, fog, and rain, and the auditory experience of environmental sounds can only be experienced by actually seeing and hearing.

## Rules and values

### Time

- A day lasts `WorldClock.day_length_minutes` real minutes. A new game starts on day 1 at `DEFAULT_TIME`. The top right of the screen shows `DAY n  HH:MM`.
- The sun rises at 06:00 and sets at 18:00. Morning and evening light is warm, and there is no natural light at night.
- Time continues when the player is in an indoor instance, opening the inventory, or using a tablet.
- Time and weather stay frozen until the RV leaves the tutorial base. See [opening](opening.md#opening-phase).
- Resting in bed can skip several hours, see [player](player.md). Some monsters only appear during the day or night, see [enemies](enemies.md).
- There are no seasons or moon phases.

### Weather

- Weather changes in segments. The length of each segment is between `WorldWeather.MIN_DURATION` and `MAX_DURATION` (game seconds), with a smooth transition over `TRANSITION` seconds.
- New game starts with cloudy, no rain, and no fog.
- First, determine if it is sunny (`CLEAR_CHANCE`). Sunny days have no rain or fog.
- If it is not sunny, rain intensity and fog level are independently determined: rain has no rain, light rain, heavy rain three levels. Fog has no, light, medium, heavy four levels. Thresholds are constants in the same file. So heavy rain with heavy fog, or consecutive segments with the same weather can both occur.
- Weather affects the screen and sound, and fog level also opens encounters with Slender Speaker in forests and [Crawler encounter](enemies.md#reverse-crawler-encounter) outdoors. It does not affect monster perception, player status, or tire grip. There is no lightning or puddles.

### Wind

- Each weather segment has one wind level: calm, light breeze, strong wind, and storm. Fog forms in still weather, so the probability follows the fog amount in this segment (`WorldWind.TIER_CHANCES` each fog amount row): strong wind and storm concentrate in sunny, no fog, and light fog periods, while medium fog and heavy fog are most common in light breeze. There is `HEAVY_RAIN_STEP_UP` chance to increase one level during heavy rain, but it cannot exceed the strongest level of the fog amount. When switching segments, wind and rain fog transition smoothly using `TRANSITION`, so the segment that starts with wind looks like the wind disperses the fog.
- The first segment of a new game is fixed as calm, so the weather stops when the tutorial base is unloaded, and the wind is also calm.
- Each segment has a base wind direction, which slowly changes over time within the segment, up to `MAX_VEER`. Gusts fluctuate around the average wind speed by `GUST_SPREAD`.
- Terrain determines aridity and wind resistance coefficient: higher humidity and more trees reduce sand, and more trees mean less wind. Canyons, ridges, and cliffs are the driest, grasslands are moderate, and wetlands and forest basins almost never produce sand.
- Sand amount is calculated from local wind speed and aridity, starting from `DUST_LIFT_SPEED` and reaching `DUST_STORM_SPEED` to become a sandstorm. There is no sand in calm weather. Rain reaching light rain completely removes sand.
- Wind resistance coefficient only considers trees, canyons and cliff walls do not block wind.
- Wind has sound (see below for wind sound), and also pushes RV sideways, see [RV's crosswind](rv.md#crosswind). Wind does not affect monster perception, nor does it push walking players.

### Dust

- Sandstorm depends on the terrain where the camera is and the current wind, so when entering from a forest into an open dry area, the view shrinks accordingly.
- Dust draws the distant view in with a thin, earth-brown haze. In a gale over the driest terrain, visibility drops to a little over 100 m (`dust_end`). The haze is a backdrop. Sand curtains block visibility closer to the player. Haze starts beyond the length of the RV (`dust_begin`) and is invisible from a sealed cabin. Visibility follows the average wind, so individual gusts leave it steady. Sandstorms surge a little over once a minute. The dust haze closes in over a dozen or so seconds (`dust_surge_reach`), sand walls come more frequently, and then the haze slowly recedes. Gusts vary only the amount of airborne sand. Dust can only shorten the visible range. When dust and fog coincide, the nearer limit applies.
- The color of sand depends on the terrain: canyons raise reddish-orange sand, ridges and cliffs are gray-white, grasslands are yellow-brown (`TerrainLandforms.DUST_COLORS`), and it gradually changes across terrains. Sky color and distant fog are tinted with this color based on the proportion of sandstorm and fog, while the horizon and fog remain the same color. Sandstorms also slightly darken sunlight and the sun (`dust_sun_dimming`), and it gets darker at night without glowing itself.
- Headlights and door lights on vehicles can illuminate beams in sandstorms. Sunlight spreads evenly in thick sand, without creating shadow light columns.
- Nearby there are flying fine sands close to the ground, and far away there are large sand masses rolling slowly, both following the wind direction, and more with stronger winds. In strong winds, nearby areas also have dense sand curtains sweeping across with the wind (`dust_sheet_*`), moving with the concentration of sand in the air, the view is suddenly blocked and then opens again. In strong gusts, sand curtains become denser and gaps close, like a sand wall pressing forward and then dispersing (`dust_gust_wall`). In sunny weather, sand curtains are brighter and warmer, in cloudy weather they are grayish, and at night they do not glow (`dust_sun_glow`).
- 3D sand clouds (`dust_billow_*`) roll close to the ground and can surround the player. They require Forward+ and enabled fog quality. They default to off and are mainly used in the weather playground. Dust haze and sand curtains limit visibility. Roofs keep sand particles out of buildings and sealed RV cabins. Removing a roof section lets sand in.
- There is no sandstorm during rain. Sandstorm is just a visual effect, does not change fog amount in weather, and does not affect monsters.

### Fog

- **Persistent distant fog**: No matter what weather, the distant area is completely obscured by fog. On cloudy days, fog starts from closer areas, while on sunny days, it starts from farther areas.
- **Weather fog**: Light fog, medium fog, and heavy fog gradually reduce the distance of complete obscuration in levels.
- **Local fog in forests**: On cloudy days, there are floating fog blocks in low areas and forests, which can be illuminated by the sun, door lights, and vehicle lights. Fog blocks drift downwind, slowly moving in still weather. The stronger the wind, the faster they drift, and strong winds tear them into strands, making them fade. When weather fog starts, local fog fades out, and weather fog takes over.
- Distance, density, and color are all in [world_atmosphere_profile.tres](../../world/world_atmosphere_profile.tres).
- Fog gets darker at night without glowing itself.
- Enclosed RV cabins with complete roofs do not have fog. Indoor instances use their own environment and do not have outdoor fog.
- Fog is purely visual. It does not provide stealth, nor does it change monster perception.

**Limited visibility is an artistic hard requirement**, see [GDD](../../GDD.md#section-7). Fog is one layer, terrain, tree canopy, and shrubs are another layer.

### Visibility protection at load time

If ungenerated terrain is within the player's visible range, fog immediately closes in to the completed range, covering the blank areas. After generation, it slowly opens up. This closing in is not weather, not saved, and does not affect weather selection.

### Rain

- Rain follows the camera, divided into near and far layers, tilting with the wind: the more wind, the more tilted, and during gusts, the rain curtain slowly sways. Rain does not fall where there is a roof: buildings, terrain, and the RV's roof will block rain, and rain will fall into the vehicle where the roof is removed.
- Water splashes where rain hits. The sound of rain is two stereo recordings of light and heavy rain, cross-fading based on the amount of rain. When there is overhead cover, the sound of rain becomes muffled.
- Heavy rain will darken sunlight.
- Players cannot see rain inside indoor copies, only hear a faint sound of rain. The weather outside changes normally.

### Ambient audio

- There is no continuous background noise outdoors, and open areas are quiet. Approximately every 30 to 90 seconds, a sound will randomly occur in a direction 25 to 60 meters away from the player.
- Which sound is chosen depends on the time of day and location: crows during the day, a cricket at night, creaking tree trunks and breaking branches in wooded areas, and metal sign creaks near roads. Day and night follow the sun's height and synchronize with lighting.
- Sound decreases when fog or rain is present. Fog also makes sounds farther, smaller, and more muffled. Fog that forms away from roads is also counted.
- Inside the RV cabin, these sounds and other external sounds become smaller and more muffled, and are covered by engine RPMs when high. When there is a roof overhead (inside buildings, under awnings), it also becomes muffled, but not as much as inside the cabin.
- After entering an indoor copy, only a very faint, low-frequency indoor hum remains, and similarly, a sound of dripping water or metal contraction occurs every 30 to 90 seconds nearby, with room reverberation.
- Outdoor sounds and indoor hum follow the environmental sound slider in the settings. Indoor dripping and contraction sounds follow the sound effects.

### Wind audio

- No wind sound in calm conditions. Light wind, strong wind, and gale each have a low, stereo wind sound, cross-fading during wind transitions, volume and pitch following gusts, and synchronized with sand and rain curtains. High frequencies are intentionally cut off, so no hissing is heard.
- In wooded areas, ground wind is smaller, and wind sound is also quieter. During strong wind and gale, the sound of tree branches whistling in random directions near the head is intermittent, most frequent during gales.
- When the RV is in strong wind, the roof has a whistling sound, and the more missing roof panels, the more noticeable. During strong gusts, loose roof panels will knock. Both sounds are on the exterior of the vehicle shell, and inside the cabin, they sound muffled. Wind sound from vehicle speed is calculated separately, see [RV](rv.md).
- Wind sound inside the cabin, under the roof, and other outdoor sounds become muffled, and are suppressed when engine RPMs are high. After entering an indoor copy, it fades out.
- Strong wind covers distant external sounds: monster footsteps and calls become quieter, and direction is less clear, with a maximum reduction of 6 dB during gales. When strong wind and engine are present together, the louder one is chosen, not added. The melody of the Slender Speaker is still restored to most volume, and direction can be identified. Light wind does not block.

### dark adaptation

- Areas without light are not completely black: the screen will use grayscale to show the outlines of nearby objects, less for distant ones, and completely stops beyond a certain distance.
- Areas with real light sources retain their original colors and shadows. Flashlights, car lights, and interior lights are unaffected.
- This is unrelated to time of day, only depends on how dark a position is, so dark areas inside during the day also apply.
- Outdoor and indoor copies each use their own settings. Indoor lighting distance is much shorter, so rooms in bunkers need flashlights when lights are off.
- See [dark adaptation Guide](../guides/night-vision.md) for setting files and curve adjustments.

### Outdoor visual style

- Low-poly models, cold gray, low-saturation green, earth brown, rust colors, and subdued lighting.
- Default uses lower 3D resolution (about 540 pixels height) with retro tones. HUD, menus, and text are always native resolution.
- No pixel grid, dithering, noise interference, or helmet frame.
- Indoor copies do not apply low resolution and retro tones.

### Settings menu

Press Esc to open, divided into four pages:

| Page | Content |
|---|---|
| Video | Image settings, 3D resolution, anti-aliasing, shadow quality, fog quality. Windowed or full screen, vertical sync, frame rate limit. Retro tones, saturation, display calibration |
| Controls | Mouse sensitivity, invert Y-axis, field of view for walking and driving |
| Audio | Main volume, music, sound effects, environmental sound. Warning sounds, radio, interface feedback inside the world, and the player's own tinnitus follow sound effects, rain sound and outdoor environmental sound follow environmental sound. Broadcast Captions are off by default, and when turned on, display subtitles for manager broadcasts, rules see [Interior Dispatch Speaker](rv.md#onboard-dispatch-speaker). |
| Key Bindings | Key bindings (only viewable, not modifiable) |

The Playground has a fifth page, displayed first when opening the menu. Official games do not have this page, see [Playground Guide](../guides/playgrounds.md).

- **Resolution Settings**: Game Default, Low, Medium, High, Custom. Settings only change resolution, anti-aliasing, shadows, and fog four items (`GameSettings.PRESETS`).Manually changing one of them turns it into Custom.
- **3D Resolution.** 「依場景自動」 uses lower resolution outdoors and native resolution indoors. 「自訂比例」 uses the same scale indoors and outdoors.
- **Fog Quality**: Only affects the detail of local fog, not how far you can see. Renderers in compatibility mode don't have local fog, so this option can't be used.
- **Window Mode**: After switching, you need to confirm before the countdown ends, otherwise it will automatically revert.
- **Display Calibration**: `Calibrate Display` uses grayscale blocks and real-time screen to adjust dark details, Apply to save, Cancel or Esc to revert.
- The default values and ranges are in `GameSettings.DEFAULTS` and `RANGES`.

The settings menu **does not pause the game**.

- Gravity, monsters, damage, time, and RV's fuel and electricity continue as normal.
- When the menu is open, players cannot operate. The vehicle continues to slide, engine, gear, and handbrake remain unchanged.
- After closing the menu, the originally pressed keys need to be released and pressed again to take effect.
- The menu is unavailable while the player is grabbed or dead, while loading a save, and during instance transitions.
- When the tablet is open, Esc first closes the tablet. When placing a preview, Esc first cancels the preview.

During the tutorial, the menu provides additional options to restart the stage or skip, see [opening](opening.md#restart-skip-and-manual).

### HUD

- F12 toggles the entire HUD.
- The interface is based on 1280×720 and scales with the window. When the window is very small, the overall size is reduced, but at least 960×540 layout space is retained. Adjusting 3D resolution does not affect the clarity of the interface.
- Backpack slots, health, and driving information use the same style of dark background, gray-white text, and dark yellow selection box. The tablet uses its own monospace terminal style.
- Quick access bar see [items](items.md#hotbar).

## Implementation contracts

### The clock is the only writer for outdoor lighting.

- Each outdoor world has a `WorldClock`. Only it can write outdoor `Environment`, sun, and sky materials. Other systems that want to change the view should modify the inputs the clock reads (weather, route pressure fog, settings), not directly write the environment.
- `apply_time` synthesizes time, weather, fog appearance, and load protection once each, then writes it into the environment. The sky's horizon color and fog color use the same value, otherwise objects completely obscured by fog will show outlines in front of the sky.
- The clock's processing mode follows the world it belongs to: when the scene tree is paused or the world is disabled (saved world during loading), the clock stops as well.
- `running = false` only stops the progression of time and weather, the screen continues to update. The tutorial preparation period is in this state, so the fog with load protection still releases as the terrain generates.
- `set_time` is the entry for time adjustment (terminal commands and playground use), and does not redraw weather.

### Weather and appearance are separated

- `WorldWeather` only manages natural weather: current and target states, transition progress, remaining time, and its own randomness. Its randomness is derived from the world seed, but it is separate from the world generation's random stream.
- `WorldAtmosphereProfile` only manages appearance: given a set of weather conditions, it returns fog distance and density. It is a pure sampling with no side effects.
- Fog from deviation from the road comes in through `set_deviation_fog`, and is combined with natural weather in `visual_conditions`. It only changes the view, does not generate natural weather, and does not consume weather randomness.
- To read "current natural weather" use `weather.sample()`; to read "actual view condition" use `effective_visual_weather()`.
- Weather can only make fog closer, not make the endpoint of permanent distant fog farther (`mist`'s `minf`).The terrain's clipping distance is designed based on this endpoint.
- Dust is the second input of `mist(conditions, dust, surge)`, also only takes the closer endpoint. The third input is waves (`WorldWind.surge`, determined by seed and game time, no need to save), pulls the dust endpoint closer by `dust_surge_reach`, has no effect without dust, and when pulled to the nearest, it is still outside the minimum generation distance of white apparition. The returned `dust_mix` is the proportion of dust in fog color, `apply_time` uses it to pull the horizon, zenith, and volumetric fog colors towards earth brown. The horizon and fog still write the same value. Dust does not change the fog curve: a curve less than 1 would make fog instantly thicker near the start, looking like a wall, so the blocking near the scene is handled by the dust curtain. Depth fog has no blocking, `CabinAir` only cancels volumetric fog, so `dust_begin` needs to be greater than the length of the RV cabin. Game logic (monster generation distance) only reads `fog_depth_end`, so `dust_end` should not be lower than the minimum generation distance of white apparition. Volumetric fog adds a little scattering (`dust_volume_density`)in dust, making the car lights shine beams, so Forward+ and Compatibility's dust fog look similar. Dust does not enter `visual_conditions`, so it does not change the fog amount of weather.

### Wind is derived from weather segments

- `WorldWind` (RefCounted) is owned by `WorldClock` (`clock.wind`), initialized with the world seed at the clock's `_ready`. It only reads `WorldWeather`, does not write weather, and does not read or write any random number generators.
- Wind force and base wind direction are the hash of the world seed and `weather.rng.state` (`WorldWind.roll`). Weather randomness is only sampled when switching segments, segment state remains unchanged and is saved, so the same segment weather always results in the same wind. The first segment is determined by `rng.state` equaling `WorldWeather.initial_rng_state(seed)`.
- Gusts and wind direction deviation are smooth noise based on game seconds (`FastNoiseLite`), the seed is derived from the world seed. Graphics, sound, and physics all read the same `gust(seconds)`.
- Transition progress directly reads `weather.transition_elapsed`. `WorldWeather` emits `changing` before switching segments, `WorldWind` records the wind force and direction about to leave as the transition start. This start is only in memory: when loading a save or first reading, wind directly stops at the wind force and direction of this segment, so loading during transition skips the remaining wind transition.
- Wind does not persist in checkpoints, the weather save format remains unchanged. `override_tier` and `override_heading` are temporary settings for the terminal and playground, returning to natural values after loading.
- External reading: `strength()` (continuous wind force from 0 to 3), `speed(seconds, exposure)`, `velocity()`, `gust()`, `heading()`; terrain uses `dryness_for`, `exposure_for` and `dust_amount` three pure functions, input is `TerrainLandforms.appearance_at()`'s value, directly mixing `MOISTURE` and `TREE_DENSITY`, testing does not require a world.
- Physics reads `WorldClock.wind_at(position)`: the wind at that position, including gusts and terrain wind coefficient (`landform_at`, playground's `landform_override` also applies. When there is no terrain, it is treated as open terrain). Graphics and sound read the sampled camera position (see next section).
- Dust does not write to the weather's fog amount, Slender Speaker's fog amount judgment is unaffected.

### Dust sampling and cost

- `apply_time` samples wind and dust once at the camera position, storing it as `clock.wind_velocity`, `clock.dust`, `clock.haze_dust`, wave `clock.dust_surge` and terrain's sand color `clock.dust_color` (`_sample_wind`; when there is no terrain, use `dust_day_color`). `dust` includes gusts, for sand particles, sand clusters and subsequent sounds; `haze_dust` uses average wind speed (`WorldWind.mean_dust_at`), for fog, sky color and sunlight, so distant views do not fluctuate with each gust. Graphics and sound read these values, not sampling themselves. When the camera is in another world (indoor instance) or there is no terrain, dust is zero. `landform_override` is a terrain replacement for the playground.
- Sand particles, distant sand clusters and near sand curtains are each a fixed seed's `MultiMesh` (`WeatherDust.FIELDS`), position calculated by the shader based on time, accumulated wind and camera. Each frame only updates parameters, quantity of sand varies with dust (`field_share`), with an upper limit as a constant at the beginning. Sand curtain opacity is determined by noise following the wind. `WeatherDust.wall` is derived smoothly from gusts (`WorldWind.gust`) exceeding a threshold, threshold decreases during waves (creation `WALL_RISE`, dissipation `WALL_FALL`), increasing sand curtain opacity and closing gaps. Self-emission of sand curtains and clusters is fog color plus sunlight color multiplied by energy and `dust_sun_glow`, so it changes with sunny/cloudy and time.
- Sand clouds are a camera-following `FogVolume`, `WeatherDust.show_billows` defaults to off, only created on first opening, so the game does not compile fog shaders. Its fog shader [dust_billows.gdshader](../../world/dust_billows.gdshader) uses 3D noise based on world coordinates after subtracting accumulated wind displacement, so sand clouds follow the air. Height starts from rough occlusion fast query, no sand clouds below roof or shelter surfaces. Density reads `haze_dust`, not fluctuating with gusts. RV cabin's `CabinAir` (-1.0) can cancel it, so `dust_billow_density`'s upper limit is lower than 1. During dust, volume fog range is extended to `dust_volume_end_ratio`, still within fog's endpoint.
- Occlusion shares fog height map and RV roof collision box: `WeatherRain` keeps updating when there is rain or dust (`sheltering`), and writes roof data to `shelter_materials`. Dust does not cast rays separately. Both shaders share [weather_shelter.gdshaderinc](../../world/weather_shelter.gdshaderinc).

### Fog and landscape coordination

- Mist blocks in the forest are generated by `ForestFog` when blocks are created, and are registered with the clock for material (`register_fog`), and are unregistered when blocks are unloaded. Density, wind displacement (`drift`), and tear level (`torn`) are uniformly updated by the clock.
- Fog block drift speed is `mist_drift_floor` plus local wind speed multiplied by `mist_drift_share`, the clock accumulates displacement in `mist_drift`, not jumping when wind direction changes. Wind speed between `mist_tear_start` and `mist_tear_full` reduces density by up to `mist_tear`. These only belong to graphics, not saved. Distance fog does not change with wind, game rules read fog is unaffected.
- Vegetation is batched clipped only after being completely obscured by fog, clipping distance is determined by fog's endpoint at generation. So changing fog distance must be changed before generation, existing chunks need to be rebuilt to follow. Density and color take effect instantly.
- `WorldGenerator.completed_scenery_clearance` reports the continuous completed landscape range around the camera, `WorldStreamVisibility` uses this to set the near fog endpoint. Near fog is set immediately, and releasing has a speed limit (`stream_reveal_speed`).
- Local fog only exists in the Forward+ renderer. Compatibility mode retains the same distance fog, but without fog blocks.

### Cost of rain

- Raindrops are not individual updated objects. Two layers of rain curtains are each a single fixed seed `MultiMesh`, positioned by the shader based on time and world coordinates. Each frame only updates the camera, time, and weather parameters. The number of particles is a constant starting with `WeatherRain`.
- Rain uses two heightmaps positioned by world coordinates (`RainCover`), each physical step only updates a fixed number of cells. RV roof additionally passes collision boxes to the shader for per-particle judgment, with an upper limit of `MAX_ROOF_SHAPES`.
- The total number of rays per physics step has an upper limit (`MAX_RAYS`), unrelated to rainfall.

### Ambient audio

- `WorldClock` creates `WorldAmbience`, sharing the same lifecycle as `WeatherRain`. Its own random number only decides which sound, where to place it, and how often, without affecting gameplay or world generation random numbers.
- Each interval is uniformly sampled from `INTERVAL`, `next_wait` is calculated by multiplying `effective_visual_weather()`'s fog and rain with `FOG_SPARSER`, `RAIN_SPARSER`. At that time, call `play_next`.
- Outdoor sounds are selected by the pure function `WorldAmbience.weights` based on daylight (`WorldClock.daylight()`, shared with lighting), forest and road weights, and placed in a random direction within `OUTDOOR_DISTANCE` around the camera. Fog increases distance `FOG_DISTANCE` and reduces volume `FOG_GAIN_DB`. Events occur at `assets/audio/events/ambience/`, sent via `Outdoors` bus (sent to `Ambience`), attenuation uses `distant`, and distant sounds are muted by `AudioStreamPlayer3D`'s distance filter.
- Every `SAMPLE_SECONDS` samples once at the camera position: forest weight comes from `landforms.flora_weights`'s tree probability around five points, road weight comes from `road_query`'s distance. Both are zero without `WorldGenerator`, and the playground can use `forest_override` and `road_override` to specify. At the same time, shoot a ray upward, and if it hits something, set `Sfx.outdoor_shelter` to `ROOF_SHELTER`.
- The volume and cutoff frequency of `Outdoors` are written by `Sfx`: occlusion value takes the larger of `Exterior`'s cabin occlusion and `outdoor_shelter`, curves and engine occlusion are the same as `Exterior`.
- Sounds are played at the fixed point in the listening world via `Sfx.play_at`: the sound source is a stationary sound pool at the origin.
- Indoor judgment looks at `Sfx.listening_outdoors()`, not `PoiInstanceManager.active_id`: outdoor replay cameras after death are still in the instance, but they listen to outdoor sounds. Indoor dripping and cold contraction sounds follow `Exterior` based on position, so they are subject to room reverb. `InteriorProfile.room_tone` is passed via `Sfx.set_listener_viewport`, `Sfx.room_tone()` is read, and it directly follows `ROOM_TONE_DB` via `Ambience`; when switching to different hum sounds, the old one fades out before playing the new one.

### Wind audio

- `WorldClock` creates `WorldWindAudio`, sharing the same lifecycle as `WorldAmbience`, forest weight reads `WorldAmbience.forest`. Its own random number only decides the direction, timing, and loop start of the howling, without affecting gameplay or world generation random numbers.
- Three layers of the bottom are non-spatialized `AudioStreamPlayer`, following `Outdoors`. Each layer's volume is a pure function `WorldWindAudio.tier_levels(strength)`: at 0, all are silent, adjacent levels cross-fade with equal power. Gusts are determined by `WorldWind.gust`, fluctuating within `GUST_RANGE_DB` and slightly adjusting pitch. Wind coefficient is the ratio of `clock.wind_velocity` to open area wind speed, lower values result in quieter sounds (`SHELTER_DB`). When not listening outdoors, it fades out via `FADE_SECONDS`.
- Tree top howling is `assets/audio/events/weather/tree_rush.tres`, played above the listener via `Sfx.play_at`; frequency is `rush_rate(strength, forest, gust)`, increasing from `RUSH_START`.
- For wind masking, `WorldWindAudio` writes `masking_for(mean wind speed × wind exposure coefficient)` to `Sfx.wind_masking` each frame. It excludes gusts to keep the value steady. `Sfx` applies it only outdoors. `Exterior` uses `maxf(engine masking, wind masking)` through `Sfx.exterior_masking()`, and `Loudspeaker` is compensated by the same value. Only engine masking applies to `Outdoors`, so wind audio does not mask itself. During wind masking, `panning_strength` falls to `WIND_PANNING` for `Sfx` sources routed through `Exterior`.
- RV's howling and rattling are in `RVWindAudio` (child node of `VehicleAudio`), finding `WorldClock` from RV's ancestor nodes, reading the sampled `clock.wind_velocity` from the camera. Howling is on the outer side of the RV's front roof edge `SoundLoop`, `whistle_level(speed, missing)` increases based on wind speed and missing roof panels. Rattling is `panel_rattle.tres`, played from the outside of a remaining panel, with frequency `rattle_rate(speed, gust)`.
- Materials are in [weather](../../assets/audio/weather/README.md) and [RV](../../assets/audio/rv/README.md), edits and candidate combinations are in [make_wind.py](../../art_source/audio/make_wind.py).

### Dark adaptation display

- `NightVisionEffect` is attached to their respective worlds, outdoor and each indoor instance has one, using their own `DarkAdaptationProfile`.
- It requires an additional render pass, with cost varying with 3D resolution.
- It only compensates for missing brightness, without changing the color, shadows, or fog occlusion of real light sources.
- Details and limitations (transparent materials, reflective surfaces, camera layers) see [Dark Adaptation Display Guide](../guides/night-vision.md).

### Settings

- `GameSettings` is the sole writer for preference. Other systems read `get_setting`, or connect to `setting_changed`.
- Preferences are stored in a separate file (`storage_path`), and are not saved with checkpoints, nor do they follow the player or vehicle. Each field is checked for type and range during read and write, and invalid fields revert to their default values. There is no conversion from old formats.
- When dragging the slider continuously, the save is merged into one. The menu is forced to write upon closing. If the write fails, the menu displays an error and a retry button.
- Each window that needs to display 3D must call `register_viewport`, including sub-windows of indoor instances. Resolution, anti-aliasing, shadows, and color grading are applied from here.
- Retro color tone, saturation, and low SAN effects are all handled by the same post-processing shader (`retro.gdshader`), which is drawn on top of 3D and under the interface.
- Starts in fullscreen by default. When window mode exceeds the screen's usable area, it scales down proportionally and centers it.
- When the menu is first opened, if there is a node with the `playground_controls` group in the scene tree, an additional page for Playground is created, and the content is filled by the `build(page)` of that node. This node is only placed in the playground ([PlaygroundControls](../../tests/playgrounds/support/playground_controls.gd)), and the menu itself does not depend on the test program.

### Input Mask

- The settings menu does not have `SceneTree.paused`. It relies on the player's `settings_open` to block input.
- Players, interaction rays, driver seats, and vehicle bodies all use the same judgment `is_gameplay_input_blocked`, covering events and held keys. New systems that read input must use the same judgment, otherwise they will still operate when the menu is open.

### HUD Display

- Each HUD uses `CanvasLayer`, which is called when `HUDVisibility.attach` is created, and it can only be turned off with F12.
- Interfaces that need to scale with the window use `UILayout.attach`. It compares the window size every frame, and only reorganizes when it changes, so it remains correct even after the player moves into a sub-window of an indoor instance.

### Save

Checkpoints save the clock (accumulated seconds and day length) and weather (current and target states, transition progress, remaining time, and random state), both of which are required fields checked by `WorldClock.valid_state` and `WorldWeather.valid_state`. When loading, it is restored before the world's child nodes are ready. Offline time is not calculated. Wind is not saved, and is derived from the restored weather segment.
