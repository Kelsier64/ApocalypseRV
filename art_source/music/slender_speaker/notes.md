# Slender Speaker: Garbage Truck for Alice

ApocalypseRV's Slender Speaker overhead speaker plays sound. **Not BGM**: it is a sound source in the game world,
the game will do 3D positioning, distance, reverb, and other sound effects (such as footsteps) are also added by the game's mechanism.
Objective: simple electronic version of 'Give Alice' from a Taiwanese garbage truck. The sound should be as similar as possible. Dry sound, mono content.

- Project: `SlenderSpeaker_FurElise.rpp` (REAPER), rendered in `renders/`, the command to send into REAPER is in `cmds/`.
- Notes: `furelise_notes.lua`, right hand 131 notes, left hand 65 notes (Beethoven, public domain) extracted from `FurElise_GarbageTruck.rpp` only read.
- 75 BPM (quarter note), 3/8, 31 measures, about 38 seconds: Pickup (1) | A (2–9) | A' (10–17) | B (18–23) | A'' (24–31).
  The game will play it longer by looping (garbage trucks are always replaying).

## Signal flow (from v3 onwards)
```
Tone A square ─┐
Tone B music box ─┼─> Loudspeaker (JS Saturation 39%, ReaEQ speaker bandwidth) ─> master (JS Master Limiter -1 dB)
Tone C pulse ──┘   Enable only one track at a time (switch with cmds/08a/b/c)
```
- Loudspeaker ReaEQ: HP 400 Hz, low shelf 200 Hz -6 dB, 1.5 kHz +5 dB (BW 1.5), high shelf 6 kHz -12 dB. No reverb/delay.
- Right hand velocity 100, left hand 85, three tracks are the same notes.

## Candidate sounds
| Track | Surge XT settings | Imagined source | Volume |
|---|---|---|---|
| Tone A square | Classic square wave 50%, drift 2%. Amp A 0 / D 600 ms / S 40% / R 80 ms | Simple square wave melody IC | +3 dB |
| Tone B music box | Sine + Sine +1 oct (-8 dB) + Sine +1 oct +7 st (-16 dB). A 0 / D 1.1 s / S 0 / R 400 ms | Music box IC, like a glockenspiel with decay | -6.5 dB |
| Tone C pulse | Classic narrow pulse wave 25%, drift 2%. A 0 / D 250 ms / S 75% / R 60 ms | Throaty, buzzing electronic keyboard | +1 dB |

## Version
### v1, v2 (obsolete)
Misunderstood as BGM: industrial dark ambient, three speakers out of sync, fog, footsteps, reverb and distance automation (cmds 01–05).
User feedback: 'Slender Speaker is a monster with a speaker on top, just do a simple electronic version of 'Give Alice' like a Taiwanese garbage truck, the music plays from the speaker, not BGM, other sound effects use the game's internal mechanism.'
cmds/06 remove these tracks, revert to original speed. `renders/..._v1.wav`, `_v2.wav` left as records.

### v3 (`_v3_toneA/B/C.wav`): three candidates, levels not aligned
A: RMS -21.0 dBFS. B: -12.5 (peak -0.1, peaks to limiter). C: -19.1. The levels differ too much, not suitable for comparison.

### v4 (`_v4_toneA/B/C.wav`): level alignment (cmds/09)
| | peak | RMS | crest | Frequency band shape | Spectrum peak |
|---|---|---|---|---|---|
| A square wave | -1.4 | -18.0 | 16.6 | 1–2 kHz strongest, 2–4 kHz -6, 4–8 kHz -16 | 1319 Hz (E6, square wave harmonic) |
| B music box | -5.0 | -18.9 | 13.8 | 500–1000 Hz strongest, 2–4 kHz -25, above 4 kHz almost none | 657 Hz (E5, fundamental frequency) |
| C pulse wave | -3.3 | -18.2 | 14.9 | 300 Hz–2 kHz very flat, 2–4 kHz -5, 4–8 kHz -14 | 657 / 495 / 441 Hz |
- All three are mono (side/mid ≈ -180 dB), the level is very stable every 3 seconds, and ends cleanly at 39 seconds.
- Expectation: A is the sharpest, most 'electronic'. B is the roundest, softest, like a music box. C has the fullest mid-range, most like a cheap electronic keyboard.
- Concern: A's 20–150 Hz is about 20 dB lower than B and C (left hand bass is weak), the reason hasn't been checked yet.

## User feedback
- v4: 'A is the closest, but still has some differences, mainly due to BPM.'
  Couldn't find the actual tempo of the Taiwanese garbage truck version online (only cultural background reports. Found 128–129 BPM is unrelated recording), so changed to tempo candidates.

### v5 (`_v5_toneA_64bpm / 84bpm / 96bpm.wav`): sound A, different tempos (cmds/10_tempo_NN.lua)
| Tempo (quarter note) | Eighth note | Length | peak / RMS |
|---|---|---|---|
| 64 | 128 | 46.5 s | -1.1 / -18.4 |
| 75（= v4_toneA） | 150 | 39.9 s | -1.4 / -18.0 |
| 84 | 168 | 35.8 s | -0.7 / -17.7 |
| 96 | 192 | 31.5 s | -1.3 / -17.4 |
- MIDI item follows the tempo change (item is still 1–33 measures), notes don't need to be rewritten.
- User wants to hear version C at 64 BPM → `_v5_toneC_64bpm.wav` (cmds/11): peak -2.8, RMS -18.2 dBFS, crest 15.4 dB, 46.5 s.
- **User's Choice: C 64 BPM is closest to the garbage truck** (more similar than A 64 BPM).

## Game version (v6 loop → `assets/audio/slender_speaker/patrol.wav`)
- User decision: Heard from far away (quiet when far). No execution music, from start to finish it's for Alice.
- `make_loop.py` is cut from `_v5_toneC_64bpm.wav` loop: Starting 2 ms before the first E, length exactly 45 QN (42.1875 s),
  Next E falls one beat after the last A, matching the score's repetition. The ending extended A fades out with cosine 15 ms before the seam.
  Converted to mono 16-bit 44.1 kHz, +1.5 dB.
- Analysis: peak -1.3 dBFS, RMS -16.3 dBFS, crest 15.0 dB. Frequency band same as v5 C. Seam ends < 0.0004.
- No REAPER re-render used: At that time, REAPER's active page was another session's project, skill rules prohibited switching pages.
- Game plays the loop in Forward mode. Speaker distance and volume settings see [Slender Speaker scene](../../../enemies/slender_speaker/slender_speaker.tscn) and [Enemy system](../../../docs/systems/enemies.md#slender-speaker).
  ExecutionMusic and `execution.wav` have been deleted.

## Current status (2026-11-18)
- Project settings: **Tone C pulse, 64 BPM**. Tone A, B muted for comparison. Current best version: `renders/SlenderSpeaker_FurElise_v5_toneC_64bpm.wav`.
- Game usage notes: Rendered as 44.1 kHz 24-bit stereo, but content is mono. Existing patrol.wav in the game is 48 kHz mono.
  Format and loop seam decision made when placing into the game (garbage truck is continuously replayed).
- Not done: Compare with real garbage truck recording item by item (pitch/tone, ornamentation, accompaniment type, speaker sound). User hasn't pointed out remaining differences with C 64 BPM.
