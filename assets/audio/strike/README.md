# Strike

Sounds of the [overdue strike](../../../docs/systems/dispatch.md#overdue-strike), mono 44.1 kHz PCM16. All are original synthesis by [make_strike.py](../../../art_source/audio/make_strike.py), without recordings.

| File | Heard |
| --- | --- |
| `siren.wav` | One beat of the body link's mechanical buzzer. The game sets the pace |
| `tone.wav` | The same buzzer held, before the second round of the final strike |
| `incoming.wav` | A round on its way. It ends on the hit, so playback starts as far from the end as the round has left to fly |
| `blast.wav` | A sharp report, low rumble and scattered stone impacts. The [blast event](../events/strike/blast.tres) sets the level and outdoor echo |
| `dud.wav` | A round that only buries itself |
| `thud.wav` | The same blast filtered through the roof, with grit rattling overhead. Indoor duds use a quieter playback |

```console
uv run art_source/audio/make_strike.py
```
