# Audio assets

## Playing a sound

- For a spatial one-shot, put the recordings beside their source notes and add a [SoundEvent](../../core/audio/sound_event.gd) under [events](events/). Use a mono WAV and one of the shared [attenuation presets](attenuation/). Play it through [Sfx](../../core/audio/sfx.gd) with a source and local offset, or use `play_at` for a fixed point in the listening world. [Chassis.feedback](../../rv/chassis.gd) accepts a chassis-local position.
- Give one action several takes when the difference can be heard. The service skips the last take with its own random generator. Cooldown is shared across emitters of that resource, so leave it at zero for independent actors. Only admitted events spend the cooldown. An event outside its audible radius or in another world takes no voice.
- [SoundAttenuation](../../core/audio/sound_attenuation.gd) caps proximity gain at 3 dB above the current source level. This preserves level differences for items held near the camera, quiet impacts and fading loops. The loudspeaker uses its own distance curve.
- Twelve direct voices follow their sources. When full, the pool gives up the oldest voice of the lowest priority below the incoming event. Use priority 0 for debris, 1 for committed actions and hits, and 2 for major transients. Outdoor tails use four separate voices. Changing listening worlds stops old voices and music, resets cooldowns and silences the outdoor return indoors.
- For sustained machinery, create a [SoundLoop](../../core/audio/sound_loop.gd) under its owner. Import the stream with forward looping, set its position, level and pitch from motion, and stop it when the work stops. Set `occlusion_by_position` for loops that move across the shell. Device sounds must follow service and power state.

## Mix

[Bus layout](../../default_bus_layout.tres) and [game settings](../../core/game_settings.gd) define four volume controls. The master limiter leaves 1 dB of peak headroom when loud sources overlap.

| Control | Routing |
| --- | --- |
| Effects | Spatial cues enter `Exterior` or `Cabin` by position. The engine uses `Engine`, radio speech uses `Voice`, which also takes the `Station` bus of the relay stations and the narrower, duller `Band` bus of the other signals. Body-transmitted impacts use `Effects` directly. These all pass through `World`. UI clicks and the player's own tinnitus use `UI` and `Self` directly into `Master`. |
| Ambience | Outdoor details and weather wind use `Outdoors`, rain uses `Rain` and indoor hum uses `Ambience`. They pass through `World`. Spatial drips and creaks remain on the effects mix for room reverb. |
| Music | A dedicated player handles brief accents on departure, entry and nearby pursuit. The in-world warning melody and radio stay on Effects. |
| Master | The final mix from all the other controls. Temporary game mutes respect the player's volume setting. |

The [vehicle](../../docs/systems/rv.md#cockpit-rearview-mirrors-and-sound-effects) and [environment](../../docs/systems/environment.md#ambient-audio) guides cover cabin isolation, wind, rain and listening indoors. Start with the [RV audio playground](../../tests/playgrounds/rv_audio_playground.tscn) for comparisons. Check loud transients together with steady sounds and listen through a loop boundary.

## Sources and rebuilding

Audio is prepared offline. The game selects takes, blends loops and joins recorded words. Each folder documents the sources, licenses and processing used for its sounds.

| Layer | Source notes |
| --- | --- |
| Player, items, UI and short accents | [Movement and actions](actions/README.md), [floor materials](player/README.md) |
| Title screen | Hum and tick synthesised by [make_title.py](../../art_source/audio/make_title.py); the print head is the fabricator's `x_motor.wav` |
| Vehicle and devices | [RV](rv/README.md), [fabricator](fabricator/README.md), [scrapper](scrapper/README.md) |
| Broadcasts | [Receiver](dispatch_speaker/README.md), [word bank](dispatch_voice/README.md). [Morse](../../core/audio/morse.gd) is synthesized in the game |
| World | [Ambience](ambience/README.md), [weather and thunder](weather/README.md), [bunker hazards and generator](bunker_hazards/README.md), [dispatch room](dispatch_room/README.md), [strike](strike/README.md) |
| Encounters | [Common movement](monsters/README.md), [apparitions](apparitions/README.md), [Raker](raker/README.md), [Barrel Man](barrel_man/README.md), [Slender Speaker](slender_speaker/README.md) |
| Impacts | [Other recorded effects](pistol/README.md), [cue renderer](../../art_source/audio/make_cues.py) |

## Slender Speaker loudspeaker music

`slender_speaker/patrol.wav` plays Beethoven's *Für Elise* (public domain) arranged as an electronic garbage-truck melody. It was synthesized in REAPER with Surge XT (a narrow 25% pulse wave through a mild horn-speaker saturation and EQ), with no recordings or samples. It may be distributed with this project under its source terms, and no attribution is required.

The file is mono 16-bit PCM at 44.1 kHz, 42.1875 s long, at 64 BPM. The pickup repeats at the forward loop boundary. The giant plays it from spawn to removal, including capture and execution. The [head loudspeaker](../../enemies/slender_speaker/loudspeaker.tscn) sets the range of the direct and echo layers. The source project, notes and loop script live in `art_source/music/slender_speaker/`.
