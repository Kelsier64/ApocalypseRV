# Visuals, time, weather, and settings

Outdoor time, sun, weather, fog, and dark adaptation, plus the Esc settings menu and HUD. Environmental effects drive presentation, and some also feed encounter eligibility or vehicle handling. For dark adaptation tuning, see the [dark adaptation guide](../guides/night-vision.md). For fog when leaving the road, see [enemies](enemies.md).

## Features

| Function | Scope | Source | Playground |
|---|---|---|---|
| Time and Sun | Game clock, day and night lighting, day number on the HUD | [WorldClock](../../world/world_clock.gd) | [day_night](../../tests/playgrounds/day_night_playground.tscn) |
| Moonlight (paused, off in play) | Moon disc, drifting cloud that covers it, and dim light on open ground in clear or dry overcast nights | [WorldMoon](../../world/world_moon.gd), [MoonSky](../../world/moon_sky.gd) | [weather](../../tests/playgrounds/weather_playground.tscn), `Moonlit drive` |
| Weather | Sunny, cloudy, two levels of rain, three levels of fog, naturally changing over time | [WorldWeather](../../world/world_weather.gd) | [weather](../../tests/playgrounds/weather_playground.tscn) |
| Wind and sand | Four wind tiers, direction, gusts, and biome-dependent dust. Dust tints the sky and reduces visibility. Rain curtains tilt with the wind, and crosswinds push the RV | [WorldWind](../../world/world_wind.gd), [WeatherDust](../../world/weather_dust.gd), [RV crosswind](rv.md#crosswind) | [weather](../../tests/playgrounds/weather_playground.tscn) |
| Appearance of Fog | Persistent distant fog, weather fog, lit mist inside weather fog and station air, localized fog in forests | [WorldAtmosphereProfile](../../world/world_atmosphere_profile.gd), [world_atmosphere_profile.tres](../../world/world_atmosphere_profile.tres), [WeatherMist](../../world/weather_mist.gd), [ForestFog](../../world/terrain/forest_fog.gd) | [volumetric_fog](../../tests/playgrounds/volumetric_fog_playground.tscn) |
| Visibility Protection on Load | Areas where the terrain hasn't generated yet are covered with fog | [WorldStreamVisibility](../../world/stream_visibility_guard.gd) | |
| Rain | Rain curtain, water splashes, rain sounds, roof shielding | [WeatherRain](../../world/weather_rain.gd), [RainCover](../../world/rain_cover.gd) | [weather](../../tests/playgrounds/weather_playground.tscn) |
| Environmental Sound | Quiet air that depends on the ground, a room tone inside walk-in buildings, and occasional distant sounds based on time and location. Faint hum and occasional sounds in indoor instances | [WorldAmbience](../../world/world_ambience.gd), [WorldAirAudio](../../world/world_air_audio.gd), [Material](../../assets/audio/ambience/README.md) | [ambience](../../tests/playgrounds/ambience_playground.tscn) |
| Wind Sound | Quiet when there is no wind. Low wind sounds with gusts when there is wind, tree branches howling in strong winds in forests, RV shell whistling and body claps. Strong winds cover distant sounds outside the RV | [WorldWindAudio](../../world/world_wind_audio.gd), [RVWindAudio](../../rv/vehicle_wind_audio.gd), [Material](../../assets/audio/weather/README.md) | [ambience](../../tests/playgrounds/ambience_playground.tscn) |
| Dark adaptation | Grayscale outlines of nearby objects in areas without light | [NightVisionEffect](../../world/night_vision_effect.gd), [DarkAdaptationProfile](../../world/dark_adaptation_profile.gd) | [outdoor_horror](../../tests/playgrounds/outdoor_horror_playground.tscn) |
| Settings | Display, controls, volume preferences and save | [GameSettings](../../core/game_settings.gd) (autoload), [settings_menu.gd](../../player/settings_menu.gd) | |
| HUD and Interface Scaling | HUD display toggle, interface scaling with window size | [HUDVisibility](../../core/hud_visibility.gd), [UILayout](../../core/ui_layout.gd), [RVTerminalTheme](../../equipment/terminal_theme.gd) | |
| Outdoor Art | Shared materials for outdoor buildings and RV | [IndustrialArt](../../world/industrial_art.gd) | [industrial_style](../../tests/playgrounds/industrial_style_playground.tscn) |

Automated coverage includes [checkpoint weather and time](../../tests/test_checkpoint_failures.gd), [atmosphere and wind contracts](../../tests/test_world_terrain.gd), [display settings](../../scripts/validate_settings_display.gd), and [ambience and wind audio](../../tests/test_rv_audio.gd).

## Rules and values

### Time

- A day lasts `WorldClock.day_length_minutes` real minutes. A new game starts on day 1 at `DEFAULT_TIME`.- The sun rises at 06:00 and sets at 18:00. Morning and evening light is warm, and nothing but lamps and lightning lights the night. The [moon](#moonlight) is paused.
- Time continues when the player is in an indoor instance, opening the inventory, or using a tablet.
- Time and weather stay frozen during [preparation](opening.md). The first engine start releases both.
- Resting in bed can skip several hours, see [player](player.md). Some monsters only appear during the day or night, see [enemies](enemies.md).
- There are no seasons or moon phases. The moon is always full.

### Moonlight

Paused since 2026-12-26 because the result was not convincing: `WorldAtmosphereProfile.moon_enabled` is off, so nights have no moon, no moonlit cloud and no moonlight. The `Moonlit drive` scenario turns it on. The rest of this section applies when it is on.

- The moon stands opposite the sun: it rises at dusk, is highest at midnight and sets at dawn. With an open sky the road, its markings and the verge can be told apart from the driver's seat with the lights off.
- Cloud drifts across the moon with the wind. Behind cloud the ground is as dark as without a moon, and only dark adaptation is left. The light needs at least `moon_fade_seconds` to go from full to none, and the cloud that takes it can be seen coming.
- Each night rolls its own cloudiness from the world seed. `moon_clear_cover` and `moon_overcast_cover` turn the roll into cover in clear weather and under a dry overcast.
- Rain of light strength and light fog already block the moon completely. Dust dims it like the sun.
- Moonlight changes neither the haze distance nor the haze color, and adds no ambient light. Shade and rooms without lamps stay dark, apart from the patch that falls through a window or door.
- Monsters do not react to it. Light exposure reads only the `LOCAL_LIGHTS` group, and encounters read `daylight()`, which ignores the moon.

### Weather

- Weather changes in segments. The length of each segment is between `WorldWeather.MIN_DURATION` and `MAX_DURATION` (game seconds), with a smooth transition over `TRANSITION` seconds.
- A new production run starts overcast with rain and weather fog both at zero. The atmosphere still provides distance fog.
- `CLEAR_CHANCE` is the probability that a segment is sunny. A sunny target has zero rain and weather fog.
- For an overcast segment, separate rolls choose dry, light rain, or heavy rain and no, light, moderate, or dense fog. This allows rain and fog together, and consecutive segments can have the same target.
- Weather affects visuals and audio. Fog conditions feed encounter eligibility for Slender Speaker in forests and the [Reverse Crawler](enemies.md#reverse-crawler-encounter) outdoors. The crawler also reads the current rendered fog endpoint for concealment. Weather has no direct effect on monster perception, player status, or tire grip.

### Wind

- The tiers are calm, breeze, strong wind, and gale. `WorldWind.TIER_CHANCES` sets the base roll by target fog level. Strong winds and gales are available with no or light fog. Moderate and dense fog allow calm and breeze. Heavy rain can raise the roll one tier through `HEAVY_RAIN_STEP_UP`, capped by the strongest tier allowed for that fog row. Wind blends over the weather transition.
- The first natural weather segment starts calm. Preparation holds that segment until ignition.
- Each segment has a base wind direction, which slowly changes over time within the segment, up to `MAX_VEER`. Gusts fluctuate around the average wind speed by `GUST_SPREAD`.
- Each [biome](world.md#rules-and-values) sets moisture, canopy shelter and dust colour. Bare trunks offer little shelter. Strong winds raise pale dust in sand deadwood even in a basin. Leafy mixed forest and marsh raise little. Dense conifers give more shelter than open birch. Burnt stands raise grey dust and carry deadwood creaks.
- Sand amount is calculated from local wind speed and aridity, starting from `DUST_LIFT_SPEED` and reaching `DUST_STORM_SPEED` to become a sandstorm. There is no sand in calm weather, except the [station's own](#fog) around a sandy relay. Rain reaching light rain completely removes sand.
- Wind resistance coefficient only considers trees, canyons and cliff walls do not block wind.
- Wind has sound (see below for wind sound), and also pushes RV sideways, see [RV's crosswind](rv.md#crosswind). Wind does not affect monster perception, nor does it push walking players.

### Dust

- A sandstorm depends on the biome where the camera is and the current wind, so when entering from a forest into an open dry area, the view shrinks accordingly.
- At full haze strength, `dust_end` sets the dust endpoint, and a surge can pull it closer by the fraction `dust_surge_reach`. Distant haze uses mean local wind while nearer particles and curtains respond to gusts. The profile uses `dust_begin` as the full-storm haze start. When dust and weather fog overlap, the nearer endpoint applies.
- Dust fades between the colours of neighbouring biomes. Canyon dust is reddish, ridge and cliff grit grey, and grassland dust yellow-brown. The sky and fog share the horizon tint. Storms also dim the sun.
- In Forward+, volumetric dust supports light scattering from headlights and door lamps.
- In sand deadwood, fog takes on a dry, sandy tint. This changes neither the weather fog level nor its reach. Only weather fog can enable [Slender Speaker](enemies.md) encounters.
- The dust effect has ground-level grit, distant clumps, and nearby curtains. Gusts increase curtain opacity and close gaps through `dust_gust_wall`. `dust_sun_glow` scales the sunlight contribution to the curtain and clump color.
- 3D sand clouds (`dust_billow_*`) roll close to the ground and can surround the player. They require Forward+ and enabled fog quality. They default to off and are mainly used in the weather playground. Dust haze and sand curtains limit visibility. Roofs keep sand particles out of buildings and RV cabins. Sand blows sideways, so none drops in through the open roof hatch, unlike rain. Removing a roof section lets sand in.
- Rain attenuates dust during transitions and suppresses it at light rain intensity or above. Dust leaves natural fog levels unchanged while shortening the rendered fog endpoint used by visibility-based encounters.

### Fog

- **Persistent distant fog**: No matter what weather, the distant area is completely obscured by fog. On cloudy days, fog starts from closer areas, while on sunny days, it starts from farther areas.
- **One job each**: The distance fog decides how far the player sees. Lit mist gives fog its patches, light and drift. Dust belongs to sandy ground and sand walls. Local fog lies in forests and over water. The scene filter only draws the ink. Tune the layer that owns a problem instead of adding fog to another one.
- **Weather fog**: Light fog, medium fog, and heavy fog gradually reduce the distance of complete obscuration in levels.
- **Relay haze**: Every relay station with a walk has air of its own by day, tuned apart from the weather. Dry ground (`relay_sand_dryness`) blows sand; the rest lies in pale mist. It hides everything past `relay_mist_reach`, or past the nearer `relay_sand_reach` where sand blows. These two distances are only a floor for gameplay and for play without volumetric fog; how thick a mist walk feels comes from the lit mist.
- The haze fills the station's lot and its walk. It gathers over the road before that, from farther out where the walk is longer (`relay_lead`), so highways keep their view. Stations with a drive to the door have none. It lies on the ground: between the two heights in `relay_top` above the station's floor it thins out around the viewer, so a roof or a torn storey looks out over it.
- At a sandy station a wall of sand passes every `relay_wall_every` seconds, at an uneven moment, and leaves only `relay_wall_reach` to see. It sounds like a strong gust. Rain and weather fog lay the sand and leave the haze.
- The nearer of weather and station haze wins. The place sets the haze color; the sky only brightens or dims it.
- **Lit mist**: With volumetric fog on, weather fog and station haze get a body in the near and middle distance: patches fixed to the drifting air, lit by the sun and by lamps. They are thin on average with clear gaps, so a wall over the last 15 m or so stays readable and mist drifts across it, instead of the whole wall clearing as the player walks up. A station's bank stands around its lot and walk, so the player moves into it. On a mist walk it is much thicker (`lit_mist_station_density`) and its gaps never clear, so trees and fence a few metres away are already veiled. It thins over the last `lit_mist_wall_clear` metres before the building, so the wall still does not clear as a whole. Thick patches are a little brighter than the gaps, so the fog is not one flat gray. Headlights throw visible beams in night fog. The distance fog still ends the view at the same distance, and without volumetric fog it does all the work as before.
- **Local fog in forests**: On cloudy days, there are floating fog blocks in low areas and forests, which can be illuminated by the sun, door lights, and vehicle lights. Fog blocks drift downwind, slowly moving in still weather. The stronger the wind, the faster they drift, and strong winds tear them into strands, making them fade. When weather fog starts, local fog fades out, and weather fog takes over. It fades out the same way inside a relay station's own air.
- [world_atmosphere_profile.tres](../../world/world_atmosphere_profile.tres) uses the distance, density, and color defaults in [WorldAtmosphereProfile](../../world/world_atmosphere_profile.gd).
- Fog gets darker at night without glowing itself.
- An enclosed RV cabin holds no volumetric fog: `CabinAir` cancels it, and the lit mist stays out by itself. A broken roof lets fog in; mist hardly comes through the open roof hatch. Distance fog still applies to views out of the cabin. Indoor instances have a separate environment.
- Fog provides concealment for some scripted encounters. It does not change standard monster perception.

**Limited visibility is an artistic hard requirement**, see [GDD](../../GDD.md#section-7). Fog is one layer, terrain, tree canopy, and shrubs are another layer.

### Visibility protection at load time

If ungenerated terrain is within the player's visible range, fog immediately closes in to the completed range, covering the blank areas. After generation, it slowly opens up. This closing in is not weather, not saved, and does not affect weather selection.

### Rain

- Rain follows the camera, divided into near and far layers, tilting with the wind: the more wind, the more tilted, and during gusts, the rain curtain slowly sways. Rain does not fall where there is a roof: buildings, terrain, and the RV's roof will block rain, and rain will fall into the vehicle where the roof is removed.
- Splashes mark rain impacts. [WeatherRain](../../world/weather_rain.gd) crossfades two stereo rain loops with intensity, then lowers the level and cutoff under cover. A vertical probe starts at the active camera, so the driver's ears and crouched ears stay under a low roof. The [RV audio playground](../../tests/playgrounds/rv_audio_playground.tscn) uses the same roof test and mix.
- Heavy rain darkens sunlight and brings lightning in bursts from one side of the sky, with lulls of a minute or two. Every strike lights a patch of cloud and blinks at most three times. Nearer than `LightningBolt.VISIBLE_DISTANCE` it also shows a forked channel, to the ground or between clouds, and casts shadows away from its side. Fog hides the channel and leaves the glow. Lightning never causes damage or changes what monsters perceive.
- Thunder follows after a delay that grows with distance: a crack up close, a roll farther out, a low rumble at the edge of the storm. It comes from the strike's side of the sky, and has no direction when heard from an interior. It shares the rain bus and shelter sample.
- [WeatherThunder](../../world/weather_thunder.gd) spaces strikes in elapsed play time using its own seeded generator, which also draws each bolt's shape and bearing. A roll already in flight finishes when the rain eases. Its light always casts shadows, so it stays out of roofed spaces; strikes too far for a visible channel cast none.
- [LightningBolt](../../world/lightning_bolt.gd) adds its light to the haze over the finished scene, because the distance fog fully covers the sky and would hide anything drawn in the sky shader. It reads the same haze range as the environment, so the sky and scenery hidden by haze glow together.
- Players cannot see rain inside indoor copies, only hear a faint sound of rain. The weather outside changes normally.

### Ambient audio

- A quiet air bed always plays outdoors in calm or light wind. Open, wooded and dry ground each have a loop, crossfaded by place. Night and fog thin it. Heavy rain and strong wind replace it, and the RV cabin and roofs muffle it. It must stay below the Slender Speaker's melody and the Black Apparition's breathing.
- Inside a walk-in building, the site's `building_tone` fades in with the walls around the listener. Concrete sites and bunker entrances use the concrete tone, Mile End and the checkpoint guardhouse the metal one. Canopies, lean-to sheds and the RV cabin have no tone.
- Outdoor ambience also uses intermittent positioned events with a base interval of 30 to 90 seconds and base range of 25 to 60 m. Fog and rain can lengthen the interval, and fog shifts events farther out.
- Which sound is chosen depends on the time of day and location: crows during the day, a cricket at night, creaking tree trunks and breaking branches in wooded areas, and metal sign creaks near roads. Day and night follow the sun's height and synchronize with lighting.
- Weather and deviation fog both count for outdoor ambience. Fog lengthens the interval, shifts the source farther away, and reduces its gain. Rain lengthens the interval.
- Inside the RV cabin, these sounds and other external sounds become smaller and more muffled, and are covered by engine RPMs when high. When there is a roof overhead (inside buildings, under awnings), it also becomes muffled, but not as much as inside the cabin.
- Inside an instance with a room tone, ambience plays that loop and nearby drips or metal ticks at 30- to 90-second intervals. Bunkers keep the loop but leave the rest to [placed facility sounds and leaks](poi.md#random-military-bunker), and relay stations add their leaking pipes to the room tone. Positioned interior sounds use the room reverb.
- The air, building tones, outdoor sounds and indoor hum follow the environmental sound slider in the settings. Indoor dripping and contraction sounds follow the sound effects.

### Wind audio

- Calm wind leaves the wind beds silent. Breeze, strong wind, and gale each have a stereo bed. The beds cross-fade between tiers, and gusts vary their pitch and gain.
- In wooded areas, ground wind is smaller, and wind sound is also quieter. During strong wind and gale, the sound of tree branches whistling in random directions near the head is intermittent, most frequent during gales.
- When the RV is in strong wind, the roof has a whistling sound, and the more missing roof panels, the more noticeable. During strong gusts, loose roof panels will knock. Both sounds are on the exterior of the vehicle shell, and inside the cabin, they sound muffled. Wind sound from vehicle speed is calculated separately, see [RV](rv.md).
- Wind sound inside the cabin, under the roof, and other outdoor sounds become muffled, and are suppressed when engine RPMs are high. After entering an indoor copy, it fades out.
- Strong wind reduces gain and stereo panning for sources on the `Exterior` bus. The maximum wind reduction is 6 dB, and the greater of engine and wind masking applies. The `Loudspeaker` bus compensates for part of that reduction. Breeze alone leaves wind masking at zero.

### Dark adaptation

- Areas without light are not completely black: the screen will use grayscale to show the outlines of nearby objects, less for distant ones, and completely stops beyond a certain distance.
- Areas with real light sources retain their original colors and shadows. Flashlights, car lights, and interior lights are unaffected.
- This is unrelated to time of day, only depends on how dark a position is, so dark areas inside during the day also apply.
- Outdoor and indoor instances each use their own dark-adaptation profile. The indoor profile has a shorter reveal range.
- See [dark adaptation Guide](../guides/night-vision.md) for setting files and curve adjustments.

### Outdoor visual style

- Low-poly models, cold gray, low-saturation green, earth brown, rust colors, and subdued lighting.
- By default, outdoor 3D render height is capped at 540 pixels and uses retro grading. UI renders at window resolution.
- No pixel grid, dithering, noise interference, or helmet frame.
- A [scene filter](../../world/scene_filter.gd) adds outlines, pen marks on the ground and deeper shadows. It is on by default and adds no fog. The player can also have it cut the fog into torn layers, or pick the original picture. See [Settings](#settings).
- Light carries the contrast. A strong sun over a low fill gives daytime ground clear shadows under a darker overcast sky. `overcast_sun_energy`, `clear_sun_energy`, `overcast_ambient_energy` and `clear_ambient_energy` in the atmosphere profile set the balance. `mist_sun_scattering` keeps the sun from washing out the mist.
- Door lamps, gas station lights and bunker fixtures are bright close up and fall off steeply, so entrances read as focal points and corners stay dark. `BunkerLighting.FIXTURE_GAIN` and `FIXTURE_ATTENUATION` apply this to every bunker and Megashelter room.
- The RV's green paint stays light enough to read as green on its shaded side.
- Automatic 3D resolution uses native scale indoors. Custom Scale also applies indoors. Retro grading applies outdoors.

### Settings menu

Menu and terminal actions play on UI, with rapid key and slider ticks limited by [Sfx](../../core/audio/sfx.gd). Music controls only brief accents at garage departure in test worlds, successful outdoor-to-interior entry and nearby pursuit. The chase cue requires a source in the listening world within 40 m, a free music player and a 30-second cooldown. The giant's melody stays on the effects mix.

Press Esc to open, divided into four pages:

| Page | Content |
|---|---|
| Video | Image settings, 3D resolution, anti-aliasing, shadow quality, fog quality. Windowed or full screen, vertical sync, frame rate limit. Retro tones, saturation, display calibration. Scene filter, its strength, and whether it applies indoors |
| Controls | Mouse sensitivity, invert Y-axis, field of view for walking and driving |
| Audio | Master Volume adjusts the whole mix. Music Volume controls the brief musical cues. Effects Volume controls gameplay sounds, radio, interface feedback and tinnitus. Ambience Volume controls outdoor ambience, weather and room tone. [Broadcast Captions](rv.md#onboard-dispatch-speaker) are off by default. |
| Key Bindings | Key bindings (only viewable, not modifiable) |

The [audio bus layout](../../default_bus_layout.tres) limits the final mix to −1 dBFS to leave headroom when loud sounds overlap. See [audio assets and routing](../../assets/audio/README.md#mix) for the individual buses.

Playgrounds open on an extra settings page with controls for that scene. See the [Playground Guide](../guides/playgrounds.md).

- **Quality Preset.** Game Default, Low (Faster), Medium (Balanced), High (Sharper), and Custom. A preset changes 3D resolution, anti-aliasing, shadows, and fog. Manually changing one of those settings marks the preset Custom.
- **3D Resolution.** Automatic scales the outdoor scene and uses native scale indoors. Custom Scale sets the same scale in both contexts.
- **Fog Quality.** Forward+ can switch between distance fog alone and several volumetric quality levels. Compatibility keeps distance fog.
- **Window Mode**: After switching, you need to confirm before the countdown ends, otherwise it will automatically revert.
- **Display Calibration**: `Calibrate Display` uses grayscale blocks and real-time screen to adjust dark details, Apply to save, Cancel or Esc to revert.
- The default values and ranges are in `GameSettings.DEFAULTS` and `RANGES`.

The settings menu **does not pause the game**.

- Gravity, monsters, damage, time, and RV's fuel and electricity continue as normal.
- When the menu is open, players cannot operate. The vehicle continues to slide, engine, gear, and handbrake remain unchanged.
- After closing the menu, the originally pressed keys need to be released and pressed again to take effect.
- The menu is unavailable while the player is grabbed or dead, while loading a save, and during instance transitions.
- When the tablet is open, Esc first closes the tablet. When placing a preview, Esc first cancels the preview.


### HUD

- F12 toggles the gameplay HUD layers registered with `HUDVisibility`.
- The interface is based on 1280×720 and scales with the window. When the window is very small, the overall size is reduced, but at least 960×540 layout space is retained. Adjusting 3D resolution does not affect the clarity of the interface.
- [Body readings](../../player/health_bar_ui.gd) print the day, the link state and four character bars like the print job on the [title screen](title.md). Health, food and SAN turn amber below `LOW` and red at `CRITICAL`; stamina changes too often to warn. A bar keeps one tick until its value is zero, and SAN debt remains numeric with an empty bar. The link state is read every half second from [relay coverage](dispatch.md#relay-coverage) and becomes a filled amber block when the carrier is lost.
- The [J guide](../../player/control_hints.gd) on the right starts hidden in the main game and visible in the ten-minute demo. J toggles the whole guide. The next action appears first in amber, followed by other available actions and the Hide key. In the demo, movement and flashlight lessons retire as the player uses them. When seated, the guide steps through starting the engine if it can start, releasing the parking brake, and accelerating and steering. It also prompts the first upshift at high RPM. The demo adds prompts to open the radar before locating the station and to brake and leave the seat at the road end.
- The HUD never shows the time of day. The [field terminal](../../props/field_terminal.gd) and the RV terminal's `time` command do.
- The body readings and the guide use `RVTerminalTheme.bitmap()`, the [Spleen](../../assets/fonts/spleen/README.md) console font of the title and death screens, on the same `GROUND`. They are laid out in font pixels, and `RVTerminalTheme.dot` picks a whole number of screen pixels for each, so their size steps with the window instead of scaling smoothly. Below 960×540 they shrink with the rest of the layout. Captions, the feed, prompts and the hotbar use the smooth terminal font.
- [HUD feed](../../player/hud_feed.gd) displays up to four notices, without times, above the hotbar. A matching source, severity and message refresh the newest occurrence with a count. Text appears at 60 characters per second and fades over 1.4 seconds after nine seconds by default. A successful F6 posts SYS and waking in a newly printed body posts LNK. Notices are transient and follow the player through interior transfers.
- In the [ten-minute demo](../../tests/playgrounds/dispatch_demo_world.gd), the current order is the only DSP feed row. The first order appears while the cab speaker plays the [welcome recording](../../world/relay/opening_briefing.gd), whose repair sentence names station K7 because the demo's RV works. A repeat plays the network ident and the final recorded sentence. The on-screen order dims until the next step replaces it, hides during the Raker and giant chases, and returns once the player gets clear. A voiced order can repeat once without progress, including in the bunker, when the cab speaker is free. No order follows the final reprint.
- Quick access bar see [items](items.md#hotbar).

## Implementation contracts

### The clock is the only writer for outdoor lighting.

- Each outdoor world has a `WorldClock`. Only it can write outdoor `Environment`, sun, and sky materials. Other systems that want to change the view should modify the inputs the clock reads (weather, route pressure fog, settings), not directly write the environment.
- `apply_time` synthesizes time, weather, fog appearance, and load protection once each, then writes it into the environment. The sky's horizon color and fog color use the same value, otherwise objects completely obscured by fog will show outlines in front of the sky.
- The clock's processing mode follows the world it belongs to: when the scene tree is paused or the world is disabled (saved world during loading), the clock stops as well.
- When `running` is false, `_process` refreshes presentation without advancing the clock. That lets the streaming visibility guard update during preparation. `weather_running` separately controls weather advancement when game time advances.
- In co-op the host advances the clock, including time skipped in bed. Guests interpolate timestamped game time and follow the host's weather segment, wind and deviation fog. The host sends the seed and place of each lightning strike. Rain cover, dust sampling, outdoor effects and ambient and wind mixes use each machine's active camera and listener.
- Playgrounds can use `set_time`. The RV shell uses `WorldClock.restore` for `cheat time` to preserve exact minute boundaries. Neither redraws weather.

### Weather and appearance are separated

- `WorldWeather` only manages natural weather: current and target states, transition progress, remaining time, and its own randomness. Its randomness is derived from the world seed, but it is separate from the world generation's random stream.
- The shared `WorldAtmosphereProfile` supplies the clock's fog and lighting values, forest and river mist placement and shading, rain fields and splashes, and weather-dependent audio. Its fog sampling takes weather conditions and returns distance and density without side effects. [world_atmosphere_profile.tres](../../world/world_atmosphere_profile.tres), [profile script](../../world/world_atmosphere_profile.gd)
- Deviation pressure enters through `set_deviation_fog`. `visual_conditions` combines it with natural weather for presentation and consumers of visual weather. The natural weather state and its RNG are independent of deviation pressure.
- To read "current natural weather" use `weather.sample()`; to read "actual view condition" use `effective_visual_weather()`.
- [RelayHaze](../../world/relay_haze.gd) settles each station's air once (sand or mist) from its ground and seed, and gives its strength at the camera. `WorldClock` applies it by daylight through `WorldAtmosphereProfile.relay_mist` and `relay_air_color`, and exposes `relay_wall` and `dust_velocity` to the dust and wind sound. It changes neither weather, wind, saves nor generated ground.
- The relay haze end is a real fog endpoint, so apparitions and crawlers appear closer inside it. Between walls it stays above `WhiteApparition.SPAWN_MIN`; inside a wall no white apparition can appear.
- [WeatherMist](../../world/weather_mist.gd) draws the lit mist with one `FogVolume` around the camera, tuned by `lit_mist_*`. `WorldClock` calls it from `apply_time`, eases the distance fog's curve and lengthens the volumetric range with it. It never moves `fog_depth_begin` or `fog_depth_end`, which gameplay reads. `lit_mist_depth` 0 turns it off. On a mist walk `lit_mist_station_*` replaces `lit_mist_depth`, which spreads over the haze distance and left far-reaching forest walks the clearest up close. Blowing sand and heavy weather fog keep their own values. Near walls are veiled mostly by `lit_mist_depth` and `lit_mist_wall_share`; past 20 m the distance fog and its `lit_mist_distance_curve` take over. It is the only source of drifting patches: `_ground_mist_density` fades `ForestFog` where a station's air stands, and the scene filter adds none.
- `WeatherMist` passes the boxes under every working RV roof (`CabinAir.regions`) to its shader, which draws nothing in them or just outside. A `CabinAir` volume alone is not enough for fog with `EMISSION`: Godot adds emission apart from density, so the glow outlives the cancelled density, and the fog blur smears it over the cabin's walls and ceiling. `cabin_skin` is the clear margin that keeps the blur outside.
- In heavy weather fog by day `heavy_fog_ambient` lights the ground from all sides and `heavy_mist_color` grays the fog, so the ground does not read as a black floor against a white wall. The haze still starts at `weather_begin`: starting it at the player's feet would veil near walls again.
- The volumetric range must end inside the opaque haze at the corners of the view (`lit_mist_length`), or the mist draws hidden shapes there. The mist takes its own color from the fog color, which is black at night, so only lamps light it then.
- `WorldAtmosphereProfile.mist` caps the endpoint at the permanent distance-fog horizon. Scenery clipping uses that horizon.
- `mist(conditions, dust, surge)` takes the nearer of the weather and dust endpoints. Seeded `WorldWind.surge` can pull the dust endpoint closer, while `dust_mix` controls its color contribution. Preserve the configured minimum clearance for White Apparition spawns when tuning the dust endpoint and surge reach. Volumetric dust density enables light scattering in Forward+. Natural weather and `visual_conditions` exclude dust.

### Wind is derived from weather segments

- `WorldWind` (RefCounted) is owned by `WorldClock` (`clock.wind`), initialized with the world seed at the clock's `_ready`. It only reads `WorldWeather`, does not write weather, and does not read or write any random number generators.
- Wind force and base wind direction are the hash of the world seed and `weather.rng.state` (`WorldWind.roll`). Weather randomness is only sampled when switching segments, segment state remains unchanged and is saved, so the same segment weather always results in the same wind. The first segment is determined by `rng.state` equaling `WorldWeather.initial_rng_state(seed)`.
- Gusts and wind direction deviation are smooth noise based on game seconds (`FastNoiseLite`), the seed is derived from the world seed. Graphics, sound, and physics all read the same `gust(seconds)`.
- Transition progress directly reads `weather.transition_elapsed`. `WorldWeather` emits `changing` before switching segments, `WorldWind` records the wind force and direction about to leave as the transition start. This start is only in memory: when loading a save or first reading, wind directly stops at the wind force and direction of this segment, so loading during transition skips the remaining wind transition.
- Checkpoints derive wind from the saved weather segment. `override_tier` and `override_heading` are session-only terminal and playground settings.
- `WorldWind.dryness_for` combines moisture and canopy from the full `BiomeMap.BiomeBlend`. `exposure_for` reduces open-air wind by the canopy fraction times `TREE_SHELTER`. `dust_amount` applies speed, dryness and rain thresholds.
- `WorldClock.wind_at(position)` samples gusts and the local canopy at the vehicle. Graphics and audio use the camera sample. The playground can force a native biome with `landform_override`. Without terrain or an override the wind has full exposure and raises no dust.
- Dust does not write to the weather's fog amount, Slender Speaker's fog amount judgment is unaffected.

### Moon contracts

- `WorldMoon` is derived from the clock, weather and wind like `WorldWind`. It draws from no RNG and is not saved: after a load or a time jump the night starts again from its seeded clouds.
- `WorldClock` reuses the sun's node for the moon once the sun is below the horizon, so there is one shadowed directional light at any time. Both lights are at zero when they change places. Code that wants sunlight at night must check `sun_direction().y`, as `WeatherDust` does. The node's volumetric fog energy is zero at night.
- `WorldMoon.cloud_at` and [moon_sky.gdshader](../../world/moon_sky.gdshader) read the same cloud field with the same formula. Change both together, or the ground will darken without a cloud in the sky.
- `MoonSky` adds the disc and the lit cloud over the finished haze with the environment's haze range, like `LightningBolt`. Its glow fades out toward the horizon, so distant ground gains no outline.
- Compatibility shows dim lights far darker than Forward+. `WorldMoon.COMPATIBILITY_GAIN` raises the moon there to match the road seen in Forward+.
- The only extra pass is one additive quad around the moon, drawn while the moon is up in dry, fogless weather. The shadow pass is the one the sun's node already had.

### Dust sampling and cost

- `WorldClock._sample_wind` updates camera wind, dust, surge and biome colour. Near particles follow gusts. Haze uses mean speed so the view and sunlight remain steady between gusts. An indoor camera clears both dust and dry haze.
- Sand particles, distant sand clusters and near sand curtains are each a fixed seed's `MultiMesh` (`WeatherDust.FIELDS`), position calculated by the shader based on time, accumulated wind and camera. Each frame only updates parameters, quantity of sand varies with dust (`field_share`), with an upper limit as a constant at the beginning. Sand curtain opacity is determined by noise following the wind. `WeatherDust.wall` is derived smoothly from gusts (`WorldWind.gust`) exceeding a threshold, threshold decreases during waves (creation `WALL_RISE`, dissipation `WALL_FALL`), increasing sand curtain opacity and closing gaps. Self-emission of sand curtains and clusters is fog color plus sunlight color multiplied by energy and `dust_sun_glow`, so it changes with sunny/cloudy and time.
- Optional billows use a camera-following `FogVolume`, created on demand. [dust_billows.gdshader](../../world/dust_billows.gdshader) samples moving world-space noise and the shared shelter data. Billow density uses `haze_dust`, cabin fog cancellation comes from `CabinAir`, and `dust_volume_end_ratio` bounds the volumetric range relative to distance fog.
- Rain and dust share the rain shelter heightmaps and RV roof collision boxes. `WeatherRain` updates the data when either effect is active and passes it to `shelter_materials`. Both shaders use [weather_shelter.gdshaderinc](../../world/weather_shelter.gdshaderinc).
- That shelter tests a particle's centre, but a sand curtain is up to about 10 m long. `WeatherDust` therefore also passes the whole box under each working RV roof (`CabinAir.cabin`, hatch included), and the shader drops every pixel inside it. The boxes and their test are shared with the lit mist in [cabin_boxes.gdshaderinc](../../world/cabin_boxes.gdshaderinc).

### Fog and landscape coordination

- Each `ForestFog` volume samples biome moisture and field humidity at its own centre. Water keeps maximum wetness and the neutral mist colour. Dry haze tints land volumes toward the local dust colour. The clock registers each material until its tile unloads and updates density, drift and tearing together.
- Fog block drift speed is `mist_drift_floor` plus camera wind speed multiplied by `mist_drift_share`, the clock accumulates displacement in `mist_drift`, not jumping when wind direction changes. Wind speed between `mist_tear_start` and `mist_tear_full` reduces density by up to `mist_tear`. These only belong to graphics, not saved. Distance fog does not change with wind, game rules read fog is unaffected.
- Vegetation is batched clipped only after being completely obscured by fog, clipping distance is determined by fog's endpoint at generation. So changing fog distance must be changed before generation, existing chunks need to be rebuilt to follow. Density and color take effect instantly.
- `WorldGenerator.completed_scenery_clearance` measures the minimum longitudinal distance from the camera to either edge of its contiguous run of completed scenery. `WorldStreamVisibility` can immediately shorten the fog endpoint and caps the reveal speed at `stream_reveal_speed`.
- Local fog only exists in the Forward+ renderer. Compatibility mode retains the same distance fog, but without fog blocks.

### Cost of rain

- Raindrops are not individual updated objects. Two layers of rain curtains are each a single fixed seed `MultiMesh`, positioned by the shader based on time and world coordinates. Each frame only updates the camera, time, and weather parameters. The profile supplies each field's particle count and dimensions.
- Rain uses two heightmaps positioned by world coordinates (`RainCover`), each physical step only updates a fixed number of cells. RV roof additionally passes collision boxes to the shader for per-particle judgment, with an upper limit of `MAX_ROOF_SHAPES`.
- The ray budget per physics step is the two profile cover budgets plus the splash query budget and one listener shelter probe.

### Ambient audio

- `WorldClock` creates `WorldAmbience`, sharing the same lifecycle as `WeatherRain`. Its own random number only decides which sound, where to place it, and how often, without affecting gameplay or world generation random numbers.
- `next_wait` scales a uniformly sampled `INTERVAL` by an additive multiplier from visual fog and rain using `ambience_fog_wait` and `ambience_rain_wait`. Indoor intervals use the base range.
- `WorldAmbience.weights` uses daylight, forest cover, and road proximity to select outdoor sounds. Events are placed in a random direction within `OUTDOOR_DISTANCE` around the listener, with distance and gain adjusted by `ambience_fog_distance` and `ambience_fog_gain_db`. Outdoor ambience events use the `Outdoors` bus routed to `Ambience`.
- Every `SAMPLE_SECONDS`, `WorldAmbience.forest_at` samples tree density, canopy and deadwood at the listener and four points around them. Deadwood increases trunk creaks even where the canopy is absent. Road noise uses distance to the road edge. A ray upward sets `Sfx.outdoor_shelter` under roofs.
- The volume and cutoff frequency of `Outdoors` are written by `Sfx`: occlusion value takes the larger of `Exterior`'s cabin occlusion and `outdoor_shelter`, curves and engine occlusion are the same as `Exterior`.
- `Sfx.play_at` positions a pooled emitter at the selected event point in the listening world.
- `WorldAirAudio` loops `BEDS` on `Outdoors` with `mix(forest, dry)` weights and `presence(daylight, fog, rain, strength)`. Dry ground reads `WorldClock.dry_haze`. Slow noise moves the level by `DRIFT_DB`.
- For building tones, the ray that finds a roof names the site through `POIConfig.definition_around`, and `WorldAmbience` sets `enclosure` from `WALL_PROBES` horizontal rays against `ENCLOSURE`. `WorldAirAudio` plays `PoiDefinition.building_tone` on `Ambience` and fades one tone out before the next. A new walk-in building needs that field set, or it stays silent.
- Indoor judgment looks at `Sfx.listening_outdoors()`, not `PoiInstanceManager.active_id`: outdoor replay cameras after death are still in the instance, but they listen to outdoor sounds. Indoor dripping and cold contraction sounds follow `Exterior` based on position, so they are subject to room reverb. `InteriorProfile.room_tone` is passed via `Sfx.set_listener_viewport`, `Sfx.room_tone()` is read, `InteriorProfile.stray_sounds` turns the random drips and creaks off, and the tone directly follows `ROOM_TONE_DB` via `Ambience`; when switching to different hum sounds, the old one fades out before playing the new one.

### Wind audio

- `WorldWindAudio` reads `WorldAmbience.canopy` for treetop rushes. Bare trunks contribute no leaf sound. Its private random stream controls timing, direction and loop start.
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
- Preferences live at `GameSettings.storage_path`, independently of checkpoints. Loading starts from defaults and applies valid fields. Invalid values passed to `set_setting` are rejected.
- When dragging the slider continuously, the save is merged into one. The menu is forced to write upon closing. If the write fails, the menu displays an error and a retry button.
- Each window that needs to display 3D must call `register_viewport`, including sub-windows of indoor instances. Resolution, anti-aliasing, shadows, and color grading are applied from here.
- Retro color tone, saturation, and low SAN effects are all handled by the same post-processing shader (`retro.gdshader`), which is drawn on top of 3D and under the interface.
- The scene filter ([shader](../../world/scene_filter.glsl)) runs on the 3D image after transparent surfaces and before `retro.gdshader`. `GameSettings` attaches it to the current camera of each registered viewport, so it follows camera changes. Mirrors and the night-vision reference are not filtered. It needs the Forward+ renderer.
- The filter removes the known depth fog from each pixel, deepens shadows on a smooth curve and draws outlines, then restores the fog, so pale fog keeps its color. It does not cut tones into bands: on sand and concrete they draw hard blotches. Outlines come from the bend in inverse depth, so flat faces, their dirt and their shadows get none.
- Outdoor ground would look empty beside outlined objects, so the terrain draws its own [pen marks](../../world/terrain/ground_ink.gdshaderinc) while either filter is on: cracks in rock, ash, asphalt and dried loam, straw on loam and peat, stones, ripple crests on sand and beds on steep rock. `GameSettings` passes the filter strength in the global shader parameter `ground_ink`, which is 0 for the original picture. Marks are fixed to the world, lie under the fog and fade by their size on screen. They belong to the ground, so mirrors show them too. Surfaces with their own material, such as the broken ground around relay stations, have none.
- Ink, the default, adds no fog. The body of the fog belongs to [WeatherMist](../../world/weather_mist.gd); a second set of patches here piled up with it. Ink and Layered Fog shares the ink and cuts daytime fog into three layers with torn edges. The layers follow the distance from the camera, so they slide over the ground while driving. Nothing else in the filter may step with distance.
- The filter must not reveal a shape the plain picture hides. What the depth fog covers gets no ink, outlines need an existing brightness step, and faint light at night is left alone. Light in front of a hidden shape, from dust or lit mist, must not count as the shape's own glow. Ink also fades with `WorldClock.lit_mist_density`, because the depth fog does not know about the lit mist.- Fullscreen is the default. For windowed mode, `UILayout.fitted_window_size` fits the requested size to the usable screen area while preserving its proportions.
- When the menu is first opened, if there is a node with the `playground_controls` group in the scene tree, an additional page for Playground is created, and the content is filled by the `build(page)` of that node. This node is only placed in the playground ([PlaygroundControls](../../tests/playgrounds/support/playground_controls.gd)), and the menu itself does not depend on the test program.

### Input Mask

- The settings menu does not have `SceneTree.paused`. It relies on the player's `settings_open` to block input.
- Players, interaction rays, driver seats, and vehicle bodies all use the same judgment `is_gameplay_input_blocked`, covering events and held keys. New systems that read input must use the same judgment, otherwise they will still operate when the menu is open.

### HUD Display

- Call `HUDVisibility.attach` on gameplay HUD `CanvasLayer`s. Their visibility follows the F12 toggle and the viewport's cinematic HUD setting.
- Interfaces that need to scale with the window use `UILayout.attach`. It compares the window size every frame, and only reorganizes when it changes, so it remains correct even after the player moves into a sub-window of an indoor instance.

### Save

Checkpoints save the clock (accumulated seconds and day length) and weather (current and target states, transition progress, remaining time, and random state), both of which are required fields checked by `WorldClock.valid_state` and `WorldWeather.valid_state`. When loading, it is restored before the world's child nodes are ready. Offline time is not calculated. Wind is not saved, and is derived from the restored weather segment.
