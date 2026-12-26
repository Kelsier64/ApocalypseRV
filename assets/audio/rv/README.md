# RV Audio Assets

| Game Files | Source | Licensing and Processing |
| --- | --- | --- |
| `door_open.wav`, `door_close.wav` | [Car Door open and close.wav, NachtmahrTV](https://freesound.org/people/NachtmahrTV/sounds/556689/) | [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/). Extracted from public high-quality audition files, opening and closing doors are cut out separately, each with DC offset removed, short fade in and fade out added, and peak adjusted. |
| `bus_i6.wav` | User-provided `Bus_6.47L_I6_107x1201.mr` (107 × 120 mm, inline six-cylinder), rendered offline with [Engine Simulator](https://github.com/ange-yaghi/engine-sim/tree/85f7c3b959a908ed5232ede4f1a4ac7eafe6b630) | Retained the model's two sets of exhaust and original pulse response settings. Rendered sequentially at 0%, 45%, and 100% throttle, each with eight fixed points. Each layer retained sixteen complete four-stroke cycles, aligned in phase with seam fading, merged into an uncompressed mono PCM. |
| `gear_shift_a.wav`, `gear_shift_b.wav` | [gear select.wav, greatsoundstube](https://freesound.org/people/greatsoundstube/sounds/629324/) | [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/). Extracted two gear shift actions from public high-quality audition files, each with DC offset removed and fade added. |
| `window_pat_a.wav`, `window_pat_b.wav` | Original | One soft pat of a palm on a window, heard from inside. Synthesized offline with a fixed seed by [make_window_pat.py](../../../art_source/audio/make_window_pat.py). |
| `gear_grind_a.wav`, `gear_grind_b.wav` | Original | Gear teeth clashing on a refused shift. Synthesized offline with a fixed seed by [make_gear_grind.py](../../../art_source/audio/make_gear_grind.py). |
| `road_asphalt.wav`, `road_rough.wav` | [VW_T5_TRANSPORTER_INTERIOR_BUMPY SEALED ROAD.wav, DangerLaef](https://freesound.org/people/DangerLaef/sounds/690388/) | [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/).Diesel van engine sound inside the vehicle, edited from a public high-quality demo file. Asphalt takes engine sound from a smooth section where road noise covers it, shoulder takes bumpy section, remove subsonic and make into loop. |
| `road_gravel.wav`, `wind.wav` | Original | No CC0 recording without engine sound found, generated offline with fixed seed: gravel is noise with slope plus stone impact and wheel drop, wind sound is band-pass noise plus gust variation. Both generated in a loop format, no seam in the loop. |
| `engine_start.wav`, `engine_stop.wav` | [Diesel engine Startup and Stutdown, roboroo](https://freesound.org/people/roboroo/sounds/436793/) | [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/). Extracted starter motor reaching ignition and short tail sound after shutdown from public high-quality audition files. |
| `handbrake_a.wav`, `handbrake_b.wav` | [handbrake on.wav, greatsoundstube](https://freesound.org/people/greatsoundstube/sounds/629323/), [Handbrake On.wav, NHumphrey](https://freesound.org/people/NHumphrey/sounds/200974/) | [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/). Cut from public high-quality audition files, DC offset removed and short fade in and fade out added. Variants of the same event aligned by loudness after onset. |
| `light_switch_a.wav`, `light_switch_b.wav` | [Switch Light 05.wav, tbrook](https://freesound.org/people/tbrook/sounds/348225/), [Light Switch on, Philip_Berger](https://freesound.org/people/Philip_Berger/sounds/788643/) | [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/). Cut from public high-quality audition files, DC offset removed and short fade in and fade out added. Variants of the same event aligned by loudness after onset. |
| `hatch_release_a.wav` | [Car_Hood-Open_metalic-hollow-springy.aif, nmscher](https://freesound.org/people/nmscher/sounds/86233/) | [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/). Cut from public high-quality audition files, DC offset removed and short fade in and fade out added. Variants of the same event aligned by loudness after onset. |
| `hatch_latch_a.wav` | [CarBootClose.wav, jmdh](https://freesound.org/people/jmdh/sounds/136535/) | [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/). Cut from public high-quality audition files, DC offset removed and short fade in and fade out added. Variants of the same event aligned by loudness after onset. |
| `ramp_clank_*.wav` | [delivery truck metal ramp unhook take out slam ground put back steps walk on.flac, kyles](https://freesound.org/people/kyles/sounds/455738/) | [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/). Cut from public high-quality audition files, DC offset removed and short fade in and fade out added. Variants of the same event aligned by loudness after onset. |
| `jack_ratchet_a.wav`, `jack_ratchet_b.wav` | [Ratchet Wrench Slow Multiple, Rudmer_Rotteveel](https://freesound.org/people/Rudmer_Rotteveel/sounds/591528/), [Ratchet4.aif, blevesque4](https://freesound.org/people/blevesque4/sounds/333613/) | [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/). Cut from public high-quality audition files, DC offset removed and short fade in and fade out added. Variants of the same event aligned by loudness after onset. |
| `install_*.wav` | [METAL SFX & FOLEY, Metal slide, clunk and clink (door bolt).wav, Alexbuk](https://freesound.org/people/Alexbuk/sounds/391794/) | [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/). Cut from public high-quality audition files, DC offset removed and short fade in and fade out added. Variants of the same event aligned by loudness after onset. |
| `repair_done_a.wav`, `repair_done_b.wav` | [Socket wrench, AlaskaRobotics](https://freesound.org/people/AlaskaRobotics/sounds/551497/), [ratchet, Rudmer_Rotteveel](https://freesound.org/people/Rudmer_Rotteveel/sounds/591528/), bolt and boot closure from the install and hatch recordings above | [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/). A short turn followed by a layered bolt click and panel thud. The variants share the same attack loudness. |
| `blocked_*.wav` | [Thud2.wav, BMacZero](https://freesound.org/people/BMacZero/sounds/96137/), [thump bang, jvmyka@gmail.com](https://freesound.org/people/jvmyka@gmail.com/sounds/540847/) | [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/). Cut from public high-quality audition files, DC offset removed and short fade in and fade out added. Variants of the same event aligned by loudness after onset. |
| `puncture_*.wav` | [Tire Puncture Pop Hit Punch, JohnsonBrandEditing](https://freesound.org/people/JohnsonBrandEditing/sounds/243375/) | [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/). Cut from public high-quality audition files, DC offset removed and short fade in and fade out added. Variants of the same event aligned by loudness after onset. |
| `tree_hit_*.wav` | [FXSaSc Wood Tree Trunk Impact Ground Forest 5 Variants, Profispiesser](https://freesound.org/people/Profispiesser/sounds/550918/) | [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/). Cut from public high-quality audition files, DC offset removed and short fade in and fade out added. Variants of the same event aligned by loudness after onset. |
| `crash_light_a.wav`, `crash_light_b.wav` | [Fast Collision, qubodup](https://freesound.org/people/qubodup/sounds/332056/), [Collision, qubodup](https://freesound.org/people/qubodup/sounds/332058/) | [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/). Cut from public high-quality audition files, DC offset removed and short fade in and fade out added. Variants of the same event aligned by loudness after onset. |
| `crash_medium_a.wav`, `crash_medium_b.wav` | [Clank Car Crash Collision, qubodup](https://freesound.org/people/qubodup/sounds/151624/), [Impact on metal, JoMungus](https://freesound.org/people/JoMungus/sounds/726486/) | [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/). Cut from public high-quality audition files, DC offset removed and short fade in and fade out added. Variants of the same event aligned by loudness after onset. |
| `crash_heavy_a.wav`, `crash_heavy_b.wav` | [Car Crash, squareal](https://freesound.org/people/squareal/sounds/237375/), [Car Crash (with Glass), magnuswaker](https://freesound.org/people/magnuswaker/sounds/592388/) | [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/). Cut from public high-quality audition files, DC offset removed and short fade in and fade out added. Variants of the same event aligned by loudness after onset. |
| `tire_slip.wav` | [Chrysler LHS tire squeal 04 (04-25-2009).wav, audible-edge](https://freesound.org/people/audible-edge/sounds/71739/) | [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/). Cut from public high-quality audition files, slow volume fluctuations flattened and made into a loop. |
| `panel_dent_*.wav` | [MTLimpt_Metal Impact Medium Bang Resonate x17, harrisonlace](https://freesound.org/people/harrisonlace/sounds/798843/) | [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/). Vehicle board attacked by monsters, five impacts taken. Cut out by [make_cues.py](../../../art_source/audio/make_cues.py). |
| `panel_break_a.wav`, `panel_break_b.wav`, `panel_break_c.wav` | Above impacts, layered with [designed metal shearing, ripping, vestibule-door](https://freesound.org/people/vestibule-door/sounds/669692/), [window small trailer rv glass smash with an axe, kyles](https://freesound.org/people/kyles/sounds/452670/) or [Glass Shattering and Falling, 221Beimesche](https://freesound.org/people/221Beimesche/sounds/336425/) | [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/). Vehicle board damage, each variant layered with one impact and a segment of tearing or glass shattering. Mixed by `make_cues.py`. |
| `debris_metal_*.wav` | [Scrap metal dropping / crashing, SamsterBirdies](https://freesound.org/people/SamsterBirdies/sounds/587443/) | [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/). Fragments falling, four falls taken with the first 0.48 seconds. Cut out by `make_cues.py`. |
| `debris_glass_*.wav` | [Glass Shattering and Falling, 221Beimesche](https://freesound.org/people/221Beimesche/sounds/336425/), [Pick up shattered picture frame, glass shards, SpliceSound](https://freesound.org/people/SpliceSound/sounds/156579/) | [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/). Glass fragments falling, short sound of a single fragment taken. Cut out by `make_cues.py`. |
| `wind_whistle.wav` | [Wind Whistling Window Frame.wav, pavelvon](https://freesound.org/people/pavelvon/sounds/396533/) | [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/). A howling sound of wind blowing over the vehicle shell, take 21 to 32 seconds, 2400 Hz and above gradually decrease, flatten the fluctuations and make into a loop. Cut out by [make_wind.py](../../../art_source/audio/make_wind.py). |
| `panel_rattle_*.wav` | [Rattling at an iron gate, launemax](https://freesound.org/people/launemax/sounds/274766/) | [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/). Four separate impacts with a short metallic tail, high end rolled off and variants levelled in [make_wind.py](../../../art_source/audio/make_wind.py). |
| `hull_scrape.wav` | [Scraping Metal Sheet in an Underpass, SoundDesignForYou](https://freesound.org/people/SoundDesignForYou/sounds/646698/) | [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/). Cut from a public high-quality preview file, flatten and slow down the volume fluctuations to make into a loop. |

## Rebuild the door WAVs

Use the high-quality MP3 previews and decode them with FFmpeg's floating-point MP3 decoder (`mp3float`). The integer decoder changes the PCM samples. This recipe was verified with FFmpeg 9.0.2 and NumPy 2.4.6. Save the three previews under the indicated filenames in `.godot/audio-source/`.

| Filename | Freesound preview |
|---|---|
| `door.mp3` | [Door](https://cdn.freesound.org/previews/556/556689_5620304-hq.mp3) |
| `gear_select.mp3` | [Gear select](https://cdn.freesound.org/previews/629/629324_13885154-hq.mp3) |
| `start_stop.mp3` | [Start and stop](https://cdn.freesound.org/previews/436/436793_3206727-hq.mp3) |

```console
ffmpeg -y -c:a mp3float -i .godot/audio-source/door.mp3 -ar 44100 -ac 1 -c:a pcm_s16le .godot/audio-source/door.wav
ffmpeg -y -c:a mp3float -i .godot/audio-source/gear_select.mp3 -ar 44100 -ac 1 -c:a pcm_s16le .godot/audio-source/gear_select.wav
ffmpeg -y -c:a mp3float -i .godot/audio-source/start_stop.mp3 -ar 44100 -ac 1 -c:a pcm_s16le .godot/audio-source/start_stop.wav
uv run art_source/audio/rv/make_pilot_wavs.py .godot/audio-source .godot/rv-audio-rebuild
```

Compare the generated `door_open.wav` and `door_close.wav` byte-for-byte with the approved files under `assets/audio/rv/`.

## Rebuild the other RV sounds

Decode the high-quality road preview to 44.1 kHz, 16-bit mono PCM and save it as `.godot/audio-source/vw_t5_road.wav`.

The operation feedback, impact, and contact loops are cut out by `make_rv_cues.py`. The input is decoded and named according to the Freesound number as: `handbrake_a.wav` 629323, `handbrake_b.wav` 200974, `switch_a.wav` 348225, `switch_b.wav` 788643, `hood_open.wav` 86233, `boot_close.wav` 136535, `ramp.wav` 455738, `ratchet_slow.wav` 591528, `ratchet4.wav` 333613, `bolt_clunk.wav` 391794, `wrench_a.wav` 551497, `thud.wav` 96137, `thump_bang.wav` 540847, `puncture_a.wav` 243375, `tree_trunk.wav` 550918, `collide_fast.wav` 332056, `collide.wav` 332058, `clank_crash.wav` 151624, `metal_impact.wav` 726486, `crash.wav` 237375, `crash_glass.wav` 592388, `squeal_4.wav` 71739, `sheet_scrape.wav` 646698.

```console
uv run art_source/audio/rv/make_road_wind.py .godot/audio-source assets/audio/rv
uv run art_source/audio/rv/make_rv_cues.py .godot/audio-source assets/audio/rv
```

For the four wind-driven rattles, save the high-quality preview of sound 274766 as `.godot/audio-source/iron_gate.mp3`. This is also the [storage lid source](../actions/README.md#recordings).

```console
uv run --with numpy==2.3.5 --with soundfile==0.14.0 art_source/audio/make_wind.py .godot/audio-source assets/audio --rattles
```

The recording sequence of the inline-six engine is seen in [sampling script](../../../art_source/audio/rv/make_bus_engine.py). Maintain each point for 4.8 seconds, pass the 44.1 kHz mono PCM16 little-endian raw output to `make_bus_engine.py <render.raw> assets/audio/rv/bus_i6.wav`. Import using uncompressed PCM, keep the sample boundaries. The script requires NumPy and SciPy.

Loops longer than 10 seconds are still WAV for now: the current toolchain does not have a Vorbis encoder, Godot import will compress into QOA.

[Editing script](../../../art_source/audio/rv/make_pilot_wavs.py) · [Road noise and wind sound script](../../../art_source/audio/rv/make_road_wind.py) · [Feedback sound script](../../../art_source/audio/rv/make_rv_cues.py) · [Audio test scene](../../../tests/playgrounds/rv_audio_playground.tscn)
