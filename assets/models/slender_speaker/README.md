# Slender Speaker runtime asset

The production [enemy scene](../../../enemies/slender_speaker/slender_speaker.tscn) uses [slender_speaker_rigged.glb](slender_speaker_rigged.glb): 15 m tall, 38,966 triangles, 55 bones, six materials and six 2048 × 2048 PBR maps. The model faces +Z; the Godot visual wrapper rotates it by 180 degrees.

The 2026-10-10 foot revision adds connected ankles, arches, heels, five distinct toes per foot and dorsal toenails. Existing animation samples and inverse bind matrices remain byte-identical.

The GLB contains in-place idle, scan, short walk, walk, run, turn, smash, grab, lift, hold, crush and retract clips. The controller blends locomotion with moving attacks and follows actual vehicle contact. Hand-review clips remain embedded in the same model. [build.py](../../../art_source/slender_speaker_motion/build.py) authors the locomotion, standing and smash clips into the GLB; see its [README](../../../art_source/slender_speaker_motion/README.md).

Keep the GLB, extracted rigged texture PNGs, their `.import` settings and both Godot import scripts. [import_animation.gd](import_animation.gd) sets animation loops and extends [import_materials.gd](import_materials.gd), which restores the oil clearcoat from the packed map. These scripts are required when importing a fresh checkout.

The model was authored in Blender; patrol and execution audio are original procedural compositions without third-party samples. Editable Blender sources, the older generation scripts, earlier static exports and review captures remain local and are omitted from this delivery.

Automated coverage is in [test_slender_speaker_gait.gd](../../../tests/test_slender_speaker_gait.gd), [test_slender_speaker_encounter.gd](../../../tests/test_slender_speaker_encounter.gd) and [test_slender_speaker_acquisition.gd](../../../tests/test_slender_speaker_acquisition.gd). [Runtime playground](../../../tests/playgrounds/slender_speaker_playground.tscn) exercises the production player, RV and enemy; controls are in the [playground guide](../../../docs/guides/playgrounds.md#slender-speaker-runtime).
