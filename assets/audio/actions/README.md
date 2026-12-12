# Interaction and score audio

Regenerate from the repository root. The first command uses the [dispatch voice installation](../dispatch_voice/README.md#regenerate). It writes two full sentences under `.godot/operator/`. The second builds the PCM files and the spatial [SoundEvent resources](../events/actions/).

```console
node art_source/audio/make_operator.mjs
uv run art_source/audio/make_interactions.py
```

[The renderer](../../../art_source/audio/make_interactions.py) uses a private fixed seed. Output is mono 44.1 kHz 16-bit PCM with a peak ceiling of −1 dBFS. Variants are RMS matched and operator lines target −20 dBFS RMS to sit beside the word bank. Fan, flare, rolling and sliding loops use periodic filtered noise and WAV forward-loop metadata. Other clips have edge fades. The three short score accents combine a pitch drift, a detuned fifth and filtered noise.

| Clips | Source and processing |
| --- | --- |
| Pickup, release, slot change, soft and hard contact | Cloth friction from modulated noise, wood from [player steps](../player/README.md), switch from [RV recordings](../rv/README.md). Cuts, pitch changes and overlapping transients. |
| Metal contact, latches, ignition, refuelling, printer and fan transitions | [RV recordings](../rv/README.md) of debris, hood hardware, switches, starter and blocked motion, layered with damped resonances. |
| Food, medicine and liquid | [Gravel steps](../player/README.md), [drips](../ambience/README.md), RV hood release, filtered noise and impulses. All reused recordings above are CC0. The linked tables credit each recordist and source. |
| Operator inserts | [Full-sentence synthesis](../../../art_source/audio/make_operator.mjs) with Kokoro-82M v1.0, Apache-2.0, voice `af_heart`. Original dialogue with natural pitch, band limited to 350–2950 Hz and mixed with receiver hiss. No live actor recordings. |
| UI, body, continuous loops and score | Original offline synthesis. Damped resonances, filtered noise, periodic blade tones, a descending harmonic voice and short low-register chords. |

Use the [RV audio playground](../../../tests/playgrounds/rv_audio_playground.tscn) to audition the spatial events, player state, score and broadcasts.
