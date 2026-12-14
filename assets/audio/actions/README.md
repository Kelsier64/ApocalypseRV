# Interaction and score audio

## Rebuild

From the [recordings below](#recordings), save each high-quality MP3 preview as `<sound ID>.mp3` in an ignored folder such as `.godot/audio-source/`. Use that same folder as the argument to the renderer. The operator step needs the [dispatch voice installation](../dispatch_voice/README.md#regenerate) and writes two full sentences to `.godot/operator/`.

```console
node art_source/audio/make_operator.mjs
uv run art_source/audio/make_interactions.py .godot/audio-source
```

[The renderer](../../../art_source/audio/make_interactions.py) uses a private fixed seed and writes mono 44.1 kHz PCM16 clips plus [spatial events](../events/actions/). It filters the recordings, fades their edges and levels the variants with a peak ceiling of −1 dBFS. The fan, flare, rolling, scraping, garage drive and hand tools use WAV forward loops. The operator lines target −20 dBFS RMS alongside the word bank.

## Recordings

All the following Freesound recordings use [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/). The ID is also the source filename without its extension.

| ID and author | Use |
| --- | --- |
| [609482 · Lashim](https://freesound.org/people/Lashim/sounds/609482/) | Four slower breaths and three short bursts of panting from the same running session. |
| [610991 · unfa](https://freesound.org/people/unfa/sounds/610991/) | Three short pain reactions. |
| [657832 · breadparticles](https://freesound.org/people/breadparticles/sounds/657832/) | Backpack rustles for pickup, hotbar changes, storage and the first aid kit. |
| [237047 · j1987](https://freesound.org/people/j1987/sounds/237047/) | Fabric pulls for dropping an item, crawling, seat movement, bandaging and pressing tape down. |
| [749712 · RFCaldas](https://freesound.org/people/RFCaldas/sounds/749712/) | Metal stair contacts layered with hand grips on the ladder. |
| [320139 · OwlStorm](https://freesound.org/people/OwlStorm/sounds/320139/) | Sip and swallow for coffee, with a separate pill rattle for medication. |
| [507453 · schoman3](https://freesound.org/people/schoman3/sounds/507453/) | A short food crunch with a softened high end. |
| [522118](https://freesound.org/people/gecop/sounds/522118/) and [522120 · gecop](https://freesound.org/people/gecop/sounds/522120/) | A funnel and a liquid gurgle between the cap sounds at the fuel inlet. |
| [565267 · NinjaSharkStudios](https://freesound.org/people/NinjaSharkStudios/sounds/565267/) | A strip of duct tape pulled from the roll, followed by fabric and a tap. |
| [774227 · loganzsound](https://freesound.org/people/loganzsound/sounds/774227/) | A pump hiss between two valve clicks for a patched tire. |
| [274766 · launemax](https://freesound.org/people/launemax/sounds/274766/) | Iron gate impacts for opening and closing a storage lid. Other cuts make the [RV panel rattles](../rv/README.md). |
| [202666 · freesoundjon01](https://freesound.org/people/freesoundjon01/sounds/202666/) and [761943 · FOSSarts](https://freesound.org/people/FOSSarts/sounds/761943/) | Motor engagement, a crossfaded roller and sliding door loop, and the metal stop. |

Existing CC0 [RV recordings](../rv/README.md), [wood steps](../player/README.md) and [hand grips](../monsters/README.md) supply the switches, latches, ratchets and contact layers. The linked tables credit the original recordists. The renderer reads these clips directly from the project.

## Original sounds

- [Operator synthesis](../../../art_source/audio/make_operator.mjs) uses Kokoro-82M v1.0, Apache-2.0, voice `af_heart`. Original dialogue is band limited to 350–2950 Hz and mixed with receiver hiss.
- UI taps, heartbeat, ignition hiss, fan blades, rolling and scraping textures use filtered noise, impulses and damped resonances.
- The three score accents share a low, drifting pitch and a detuned fifth. Departure swells as the gate seals, entry adds a descending metallic ring and pursuit starts with a short bass hit.

Use the [RV audio playground](../../../tests/playgrounds/rv_audio_playground.tscn) to audition spatial events, player state, score and broadcasts.
