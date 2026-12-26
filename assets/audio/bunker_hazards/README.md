# Bunker machinery and hazards

## Recordings

These Freesound recordings are released under [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/). Each link includes the numeric sound ID used by the renderer.

| Sound | Source | Cut and treatment |
| --- | --- | --- |
| `wade.wav`, `wade_b.wav`, `wade_c.wav`, `wade_d.wav` | [861369 · ChristopherJngs](https://freesound.org/people/ChristopherJngs/sounds/861369/) and [concrete steps](../player/README.md) | Four shallow splashes start just after the heel makes contact. The [water event](../events/player/step_water.tres) avoids repeating the last take. |
| `pressure.wav`, `vent.wav` | [493558 · Engineer_815](https://freesound.org/people/Engineer_815/sounds/493558/) | A rising whistle over the sound before the valve opens. The jet uses the release itself. Their durations match the [hazard settings](../../../world/instances/bunker_hazard_settings.tres). |
| `fall.wav` | [567249 · iwanPlays](https://freesound.org/people/iwanPlays/sounds/567249/) | A falling masonry recording from the heavier contacts through the last settling stones. |
| `arc_*.wav` | [449919 · jonsept](https://freesound.org/people/jonsept/sounds/449919/) and [393822 · Wakerone](https://freesound.org/people/Wakerone/sounds/393822/) | Bare spark snaps over a quieter, short mains arc. The [hazard](../../../world/instances/bunker_hazard.gd) picks a take without repeating the last one. |
| `fan.wav` | [696458 · itinerantmonk108](https://freesound.org/people/itinerantmonk108/sounds/696458/) | A large metal fan with a crossfaded forward loop. The game bends its pitch while the rotor changes speed. |
| `fan_start.wav`, `fan_stop.wav` | [874975 · Robo9418](https://freesound.org/people/Robo9418/sounds/874975/) | The switch and motor of a fan turning on, and the same fan running down. |
| `pipe_knock_*.wav` | [512966 · ratdh9](https://freesound.org/people/ratdh9/sounds/512966/) | Three single hits on a hollow, ringing pipe. |
| `clamp_fall_*.wav` | [455808 · kyles](https://freesound.org/people/kyles/sounds/455808/) | Sheet metal dropping with a short bounce. |
| `generator.wav` | [748274 · KVV_Audio](https://freesound.org/people/KVV_Audio/sounds/748274/) | Filtered generator idle with a crossfaded forward loop. The [starter](../rv/README.md) plays only on first activation. |
| `drown_a.wav`, `drown_b.wav` | [488957 · iggy1345](https://freesound.org/people/iggy1345/sounds/488957/) | Shouts and gargles from a man drowning, filtered as if under water and chopped by synthesized gulps of air. |

Takes of one sound are matched by A-weighted loudness, and the highest peak in the set reaches −1 dBFS. The [spatial events](../events/bunker/) and hazard scenes set the level in the room.

`mire_step_*.wav` layer the project's own wades and concrete steps, slowed and filtered, under synthesized bubbles and suction. These fixed-seed takes carry the sound of bubbles in [flooded rooms](../../../docs/systems/poi.md).

`alarm.wav` is synthesized: a motor horn that winds up into each bark, as a seamless loop.

`cargo_scrape.wav` is the project's drag loop slowed into two heaves, with a slowed metal hit. [cargo_audio.py](../../../art_source/bunker_facility_devices/cargo_audio.py) renders it.

`downpour.wav` is the project's [heavy rain](../weather/README.md), slowed and darkened, under synthesized bubbles.

## Rebuild

Save each high-quality MP3 preview under its numeric sound ID in an ignored source folder. For example, save the generator as `.godot/audio-source/748274.mp3`. The concrete layers come from the project. Run the renderer from the project root.

```console
uv run art_source/bunker_facility_devices/hazard_audio.py .godot/audio-source
```

Render the mire sounds after the wades. Only the drowning takes need the source folder; leave it out to render the rest.

```console
uv run art_source/bunker_facility_devices/mire_audio.py .godot/audio-source
```

The alarm and the falling water need no source folder.

```console
uv run art_source/bunker_facility_devices/alarm_audio.py
uv run art_source/bunker_facility_devices/downpour_audio.py
```

The output is mono 44.1 kHz PCM16. Use `--output .godot/bunker-audition` to render a comparison set. In the [bunker playground](../../../tests/playgrounds/bunker_playground.tscn), choose **Environmental hazards** to hear the sources in place. Visit the standing water before and after starting the B2 generator.
