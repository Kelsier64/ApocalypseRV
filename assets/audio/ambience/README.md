# Ambience audio assets

| Game files | Source | Usage and processing |
| --- | --- | --- |
| `crow_b.wav`, `crow_c.wav` | [Crows In Cornwall-3.aiff, kiefspoon](https://freesound.org/people/kiefspoon/sounds/144553/) | Crow call in the distance during the day, one sound. Background has other bird calls, not used |
| `tree_creak_a.wav`–`tree_creak_d.wav` | [Tree creaks, Sacha.Julien](https://freesound.org/people/Sacha.Julien/sounds/726217/) | Creaking of tree trunks in the forest, once per segment |
| `branch_snap_a.wav`, `branch_snap_b.wav` | [branch break snap crunch nice.wav, kyles](https://freesound.org/people/kyles/sounds/452109/) | Breaking of branches in the forest |
| `metal_creak_a.wav`–`metal_creak_d.wav` | [weathervane: A metal weathervane or pub sign creaking in the wind, Fenfright](https://freesound.org/people/Fenfright/sounds/759692/) | Creaking of metal signs by the road |
| `cricket_a.wav`–`cricket_c.wav` | [Single Cricket Chirping, Close Perspective 02, HECKFRICKER](https://freesound.org/people/HECKFRICKER/sounds/753272/) | Cricket call at night, three sounds per segment |
| `drip_a.wav`–`drip_f.wav` | [drops in a underground parking, heifara](https://freesound.org/people/heifara/sounds/262641/) | Dripping water in an indoor instance, one drop per segment |
| `room_creak_a.wav`, `room_creak_b.wav` | [Metal creaks.mp3, hannahbelle144](https://freesound.org/people/hannahbelle144/sounds/625616/) | Metal contraction sound in an indoor instance |
| `room_small.ogg` | [room tone medium basement industrial cyclical bg hum and rumble MS.wav, kyles](https://freesound.org/people/kyles/sounds/451064/) | Indoor hum in a bunker. Only keep below approximately 400 Hz |
| `room_hall.ogg` | Same as above, another segment | Indoor hum in stairwell, unlit hall, and Megashelter. Only keep below approximately 400 Hz. Hall recording has human voices underneath, not used |

All are [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/), cut from Freesound public high-quality preview files. One-time sounds are mono WAV, variant of the same event are aligned by loudness after onset. Indoor hums are stereo, take 20 seconds, crossfade with equal power, output Ogg Vorbis, loop flag set in `.ogg.import`. Cues and processing are in [make_cues.py](../../../art_source/audio/make_cues.py), Ogg output for indoor hums needs `soundfile` package.
