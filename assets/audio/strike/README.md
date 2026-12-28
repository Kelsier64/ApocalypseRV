# Strike

Sounds of the [overdue strike](../../../docs/systems/dispatch.md#overdue-strike), mono 44.1 kHz PCM16. All are original synthesis by [make_strike.py](../../../art_source/audio/make_strike.py), without recordings.

| File | Heard |
| --- | --- |
| `siren.wav` | One high-low pair on the body link. The game cuts its notes shorter at the same pitch to join the faster pairs, so it is imported uncompressed |
| `incoming.wav` | A round on its way, with a whistle that is clear from the start. It ends on the hit, so playback starts as far from the end as the round has left to fly |
| `blast.wav` | A sharp report fading into a low rumble. The [blast event](../events/strike/blast.tres) sets the level and outdoor echo |
| `dud.wav` | A round that only buries itself |
| `thud.wav` | The same blast filtered through a roof, with a brief rustle of dust. Heard aboard an RV that a round shakes |

```console
uv run art_source/audio/make_strike.py
```
