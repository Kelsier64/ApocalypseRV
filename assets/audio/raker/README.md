# Raker Sound Assets

| Game Files | Source | Usage and Processing |
| --- | --- | --- |
| `step_a.wav` to `step_f.wav` | [Heavy Footsteps Walking, deleted_user_7146007](https://freesound.org/people/deleted_user_7146007/sounds/383724/) | Footsteps, one step each 0.3 seconds |
| `growl_a.wav` | [Growl - Large Creature, Fantasy, 8bitmyketison](https://freesound.org/people/8bitmyketison/sounds/699932/) | Low growls on patrol |
| `growl_b.wav` | [growl 9, _stubb](https://freesound.org/people/_stubb/sounds/389653/) | Same as above |
| `click_a.wav`, `click_b.wav` | [Predator Clicking 3, SlendyManGame](https://freesound.org/people/SlendyManGame/sounds/235529/) | Clicking on patrol |
| `click_c.wav` | [Alien Clicks, michael_grinnell](https://freesound.org/people/michael_grinnell/sounds/512472/) | Same as above |
| `windup_a.wav` | [Monster Snarl 4, pikachu09](https://freesound.org/people/pikachu09/sounds/204611/) | Preparation sound for sweeping and breaking doors. Cut from the start of the sound, length within 0.72 seconds before and after the hit |
| `windup_b.wav` | [Monster snarl 3, pikachu09](https://freesound.org/people/pikachu09/sounds/204610/) | Same as above |
| `lunge_a.wav`, `lunge_b.wav` | [Goblin Snarl, qubodup](https://freesound.org/people/qubodup/sounds/442815/) | Short snarls when reaching out to grab and bite, each 0.45 seconds |

All are [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/), edited from Freesound public high-quality preview files. Cue points and volume alignment with variant events are in [make_cues.py](../../../art_source/audio/make_cues.py).

## Pursuit and contact

The additional cues use original OpenAI Sound effects and the footsteps above. The game plays mono 32 kHz PCM edits, with perspective, masking and sample variation handled by Godot.

| Game files | Source and processing |
| --- | --- |
| `run_a.wav` through `run_f.wav` | Each corresponding walking step layered with a pitched-down copy and a short descending bass thump |
| `alert_a.wav`, `alert_b.wav` | Two attacks cut from the predator snarl recording |
| `pant_a.wav` through `pant_g.wav` | Seven individual breaths layered with throat vibration from the snarl |
| `sniff_a.wav` through `sniff_c.wav` | Pairs of slowed nasal inhales with a quiet breath underneath |
| `hold.wav`, `hurt.wav`, `death.wav` | A bracing step under the sustained growl, a short bark on recoil, and a falling growl ending in a wheeze |
| `snap.wav`, `bite.wav`, `tear.wav` | Dry teeth with a huff on a miss, wet jaw impact on contact, then staggered crunches as the jaws pull away |
