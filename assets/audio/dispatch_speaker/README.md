# Dispatch Speaker Sound

Dynamic lines use the [vocabulary](../dispatch_voice/README.md). [Reminders](../../../world/relay/supervisor_reminders.gd) and new demands open with `ident.wav`, quota and strike alerts with `alert.wav`. The two refusals from the in-car machine are also spoken by the same vocabulary, without melody.

| Materials | Sources and Processing |
| --- | --- |
| `welcome_driver.wav` | Original announcer and instrumental march generated separately with OpenAI Sound. The last words repeat and slow into `receiver_static.wav` and `ident.wav`. The four supervisor lines use the vocabulary's Kokoro `am_adam` voice and Praat processing, one synthesis per sentence. Receiver clicks use [RV switches](../rv/README.md). The game supplies the wind. Keep 16 kHz PCM16 mono, untrimmed, for the [caption times and final sentence excerpt](../../../world/relay/opening_briefing.gd). |
| `relay_k7_repair.wav` | The demo's replacement for the recording's `Vehicle repair required.`: `Relay K7 repair required.` in the same voice, processing and level, with the recording's receiver noise and the pause after it. [OpeningBriefing](../../../world/relay/opening_briefing.gd) splices it in and moves the later captions. Same PCM format, untrimmed. |
| `receiver_static.wav` | JovianSounds' walkie-talkie background noise, CC0. Taken from the middle of an open audition file, mixed to mono, cross-faded at the beginning and end for looping. [Radio Static](https://freesound.org/people/JovianSounds/sounds/524204/) |
| `alert.wav` | Attention tone before quota, overdue and strike alerts: three harsh two-tone buzzes with a soft ending, chosen by the user. Original synthesis by [make_dispatch_alert.py](../../../art_source/audio/make_dispatch_alert.py) in the word bank's 16 kHz mono PCM format |
| `ident.wav` | Network ident that opens the supervisor's reminders, new demands, the bunker horns' old broadcast, a repaired station's announcement and every station's radio report, chosen by the user, with the narrow receiver sound baked in. Original synthesis by [make_station_ident.py](../../../art_source/audio/make_station_ident.py) in the same PCM format |
| Knob, Push-to-Talk Button, Pick Up and Hang Up | Four spatial sound events reference existing CC0 switch and metal clasp recordings, with adjusted volume and pitch variations. [Sources and Licensing](../rv/README.md) |
