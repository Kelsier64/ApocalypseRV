# Player Audio Assets

| Game Files | Source | Usage and Processing |
| --- | --- | --- |
| `gore_tear_a.wav` | [Gut Rip (Unbladed), magnuswaker](https://freesound.org/people/magnuswaker/sounds/530919/) | Body Tear and Roller Damage |
| `gore_tear_b.wav` | [Gore_Physical tear, gowoto](https://freesound.org/people/gowoto/sounds/762900/) | Same as above |
| `gore_tear_c.wav` | [Gore Impact - "LOT OF HEART", magnuswaker](https://freesound.org/people/magnuswaker/sounds/641046/) | Same as above |
| `step_asphalt_a.wav`–`step_asphalt_f.wav` | [footsteps shoes walk road asphalt hard.flac, kyles](https://freesound.org/people/kyles/sounds/637556/) | Asphalt footstep, cut one segment per section |
| `step_gravel_a.wav`–`step_gravel_d.wav` | [Hiking Boot Footsteps on Gravel, Fission9](https://freesound.org/people/Fission9/sounds/521588/) | Shoulder and gravel terrain footsteps, cut one segment per section |
| `step_dirt_a.wav`–`step_dirt_f.wav` | [Footsteps Dirt Road 1.wav, HenKonen](https://freesound.org/people/HenKonen/sounds/682127/) | Mud, steep slope and rocky terrain footsteps, cut one segment per section |
| `step_sand_a.wav`–`step_sand_f.wav` | Dirt takes above with generated grain noise | Muffled heel and a granular slide following each recorded impact. Rebuild with `uv run art_source/audio/make_sand_steps.py` |
| `step_grass_a.wav`–`step_grass_e.wav` | [Hiking Boot Footsteps on Grass, Fission9](https://freesound.org/people/Fission9/sounds/521587/) | Grass footsteps, cut one segment per section |
| `rustle_grass_a.wav`–`rustle_grass_e.wav` | [gusts in a tree, bruno.auzet](https://freesound.org/people/bruno.auzet/sounds/714265/) | Tall grass brushing the body, cut from the checked-in `tree_rush` gusts. Rebuild with `uv run art_source/audio/make_grass_rustle.py` |
| `step_wood_a.wav`–`step_wood_e.wav` | [Footsteps on Wooden Floor.aif, ftpalad](https://freesound.org/people/ftpalad/sounds/119914/) | RV cabin and wooden marked floor, cut one segment per section |
| `step_metal_a.wav`–`step_metal_e.wav` | [Walk on metal floor, iron, tin, pepotx](https://freesound.org/people/pepotx/sounds/466618/) | RV roof and exterior tread iron, cut one segment per section |
| `step_concrete_a.wav`–`step_concrete_e.wav` | [Footsteps on concrete, florianreichelt](https://freesound.org/people/florianreichelt/sounds/459964/) | Other floors: buildings, bunker and indoor, cut one segment per section |
| `tinnitus.wav` | [tinnitus.wav, tnturner](https://freesound.org/people/tnturner/sounds/377205/) | Injured tinnitus. Take a stable about 3.1 kHz audio segment, align phase and make about 1 second loop |

All are [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/), cut from Freesound public high quality preview files. Cuts and loop processing are in [make_cues.py](../../../art_source/audio/make_cues.py).

The [water footstep](../events/player/step_water.tres) layers four of the concrete takes with shallow splashes. See [bunker sounds](../bunker_hazards/README.md) for recording credits and rebuild steps.
