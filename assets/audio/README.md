# Audio Assets

Sources and recreation methods for car doors, gear shifts, engines, road noise, and wind sounds are described in [RV Audio Assets](rv/README.md).

[Interaction and score audio](actions/README.md) covers material contacts, player condition, interface sounds, bunker motors, short musical accents and operator inserts.

Sound design is rendered offline. At runtime the game selects variants, mixes loops and joins recorded words. The README files in each folder record the recording sources, licenses, and processing methods. The script for reproducible clips is [make_cues.py](../../art_source/audio/make_cues.py).

# Slender Speaker loudspeaker music

`slender_speaker/patrol.wav` is the giant's head loudspeaker: Beethoven's *Für Elise* (public domain) arranged as an electronic garbage-truck melody. It was synthesized in REAPER with Surge XT (a narrow 25% pulse wave through a mild horn-speaker saturation and EQ), with no recordings or samples. It may be distributed with this project under its source terms, and no attribution is required.

The file is mono 16-bit PCM at 44.1 kHz, 42.1875 s long, at 64 BPM. It is cut from the pickup to exactly one repeat later, so it loops seamlessly; the import loop mode is Forward. The giant plays it from spawn to removal, including capture and execution. Its audible distance follows the actor removal distance, `RoadSpawns.SAFE_DISTANCE`. The source project, notes and loop script are in `art_source/music/slender_speaker/`.
