# Strike

Sounds of the [overdue strike](../../../docs/systems/dispatch.md#overdue-strike), mono 44.1 kHz PCM16. All are original synthesis by [make_strike.py](../../../art_source/audio/make_strike.py), without recordings.

| File | Heard |
| --- | --- |
| `siren.wav` | One high-low pair on the body link. The game closes the gaps as a round approaches |
| `tone.wav` | The last two seconds of rapid pairs, also used after the final reprint. Both notes shorten without changing pitch |
| `incoming.wav` | A round on its way. It ends on the hit, so playback starts as far from the end as the round has left to fly |
| `blast.wav` | A sharp report fading into a low rumble. The [blast event](../events/strike/blast.tres) sets the level and outdoor echo |
| `dud.wav` | A round that only buries itself |
| `thud.wav` | The same blast filtered through the roof, with a brief rustle of dust. Indoor duds use a quieter playback |

```console
uv run art_source/audio/make_strike.py
```
