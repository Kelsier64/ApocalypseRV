# Split Claws Raker

A separate new monster. The game uses v024 idle, gaits and alert, v023 mouth and grab-bite actions, v022 crouch gaits and swings, v021 rebuilt left and right hands, v019 palm orientation, and the denser v012 mesh. Idle, walk, run, and sprint share the hunched back, forward neck, tucked elbows, forward thumbs, inward palms, and four fingers curled toward the palm. Gait switches preserve foot phase. Both palms, thumb bases, gaps, and four three-joint fingers were remodeled, rigged, and animated to open and close in all 41 clips in Blender. Palm orientation remains inward.

[v024](../../../art_source/raker_motion_v024/README.md) makes idle, walk, chase, sprint and the alert stand-off: long slow strides, weight that drops onto the planted leg, trailing arms and a level head. [v022 motion refinement](../../../art_source/raker_motion_v022/README.md) is responsible for crouch_idle, crouch_walk and three ground swings: breathing is driven by chest, back, and shoulders, gait has weight transfer, shoulder and hip reverse rotation, and wrist delay, with foot sole equal-speed backward movement during landing. Swings have torso power-up, twist, and stabilization. [v023](../../../art_source/raker_motion_v023/README.md) reconstructed mouth and redone 18 segments of biting. Skeleton, body, and hand textures continue to use v021.

The main world's new outdoor spawn points use this scene. New visit to the bunker has each qualified encounter independently generated with 30% chance from the expandable enemy pool, currently only Raker is in the pool, one bunker can have 0, 1, or multiple Rakers. Existing Raker save files are restored as is. Removed monsters in old checkpoints are skipped, other world data is retained. Zombie is no longer a current enemy or new bunker candidate.

- Editable source: [monster_refined_v021.blend](../../../art_source/monster_refined_v021/monster_refined_v021.blend), detailed scene `MONSTER_REFINED_V021`; retain previous model scene and animations. Original animation source is `C:/Users/evan4/Projects/3d/raker_animated_v008.blend`.
- Latest source: [raker_motion_v023.blend](../../../art_source/raker_motion_v023/raker_motion_v023.blend), scene `RAKER_MOTION_V023`, Blender 5.2.3 LTS. Built from v022 source with script, retaining complete model and 41 NLA tracks, refined segments are frame-baked.
- The current idle, gaits and alert are scripts on top of that source: [raker_motion_v024](../../../art_source/raker_motion_v024/README.md).
- Exported assets: [raker.glb](raker.glb), fully exported by the v024 build script. GlTF 2.0 Binary, NLA track split, constraints baked, 54 deformation bones, Y-up.
- From neutral foot to head 2.18 m, 17,298 source vertices, 34,068 triangles, 6 materials, UV0. 2048 × 2048 body grime texture, 1024 × 1024 hand atlas, and two oral/teeth color gradients embedded in GLB, eye sockets and mouth have geometric depth. Mouth split extends to cheeks, lips retracted, showing interlocking needle-like teeth when closed. Jaw lower jaw bone drives the entire lower face, cheeks and below jaw smoothly stretched, mouth contains gums, upper jaw, tongue, and throat. Segments other than biting remain closed.
- Godot Model scaled proportionally to 1.20 times, neutral height increased from 2.18 m to **2.616 m (approximately 2.62 m)**. Retain original mesh, skeleton, and 41 animation sets, with nine segments applying v022 refinement. Rotate Y 180° to make asset +Z face character -Z. BodyMesh Y=0.25 aligns with original foot coordinate, CharacterBody3D itself not scaled.
- Standing capsule and navigation height 2.616 m, crouched capsule 1.85 m. V022 three crouched animations reach up to approximately 1.508 m, scaled up to approximately 1.810 m. Capsule radius retained at 0.40 m, standing requires real collision clearance. Gait playback speed calculated by scaled step length, movement speed unchanged.

## Animations

Independent segments, 60 fps (original segment duration retained), all segments root fixed. World displacement handled by Monster/Raker.

| Segments | Seconds | Loop | Hit seconds |
| --- | ---: | --- | ---: |
| idle | 4.0 | Yes | — |
| walk | 1.5 | Yes | — |
| chase | 0.95 | Yes | — |
| sprint | 0.7 | Yes | — |
| alert | 0.6 | No | — |
| attack_left / attack_right | 1.2 | No | 0.72 |
| crouch_idle | 2.4 | Yes | — |
| crouch_walk | 1.2 | Yes | — |
| crouch_attack | 1.2 | No | 0.60 |
| climb_loop | 1.0 | Yes | — |
| hang_idle | 1.6 | Yes | — |
| attack_door | 1.2 | No | 0.78 |
| mantle | 0.7 | No | — |
| roof_settle | Approximately 0.67 | No | — |
| attack_down | 1.4 | No | 0.98 |
| slip_loop | 0.6 | Yes | — |
| fall_loop | 0.8 | Yes | — |
| land | 0.4 | No | — |
| hit_react | 0.3 | No | — |
| death | 1.3 | No | — |
| crouch_hit_react | 0.3 | No | — |
| crouch_land | 0.4 | No | — |
| crouch_death | 1.3 | No | — |

Godot consumes the `_loop` suffix of the imported name. The independent `game` library of the appearance script restores the above unified name. Materials flicker white and AnimationLibrary are independently held by each actor.

Formal death has been changed to 15 physics bone-driven ragdolls. Source `death`/`crouch_death` animations retained for asset preview. Strong vehicle collisions will temporarily switch physics, survivors stop and stand, then blend up after standing. GLB, skinned, bone names, and import scaling remain unchanged. Collision size and body_offset offset the appearance 1.2x scaling at runtime.

Walking speed is approximately 1.13 m/s, chasing at about 2.3 m/s, crouching at about 0.4 m/s, adjust playback speed according to actual horizontal speed. Sprinting uses an independent loop, low crouch, long stride, and arm swing. Chasing vehicle speed is vehicle speed +1.2 m/s, maximum 18 m/s, acceleration 10 m/s². Vehicle speed starts at least 4 m/s, drops below 3 m/s to exit. Boarding, crouching, climbing, attacking, and heavy hit interruptions all exit. These are in-place animations, no running foot terrain IK. Steep slopes and sharp turns may still slide. Climbing uses shared movement, no specific IK for any wall.

Step pattern selection uses smooth speed and hysteresis, step frequency directly follows current horizontal speed, low speed minimum is 0.05 times, avoid fast stepping during start/reduce and sprint exit intervals. Walk → chase → sprint retains normalized phase. Standing swing hit duration is 0.72 seconds, crouching is 0.60 seconds.

## Reconstruction and inspection

Appearance binding requirements see [v021 explanation](../../../art_source/monster_refined_v021/README.md), using v011 already baked textures and v021 hand texture atlas. The official GLB is generated by the [v024 build script](../../../art_source/raker_motion_v024/README.md) from the [v023](../../../art_source/raker_motion_v023/README.md) source. Exports from earlier versions must not overwrite it, or the current gaits, mouth and bite clips are lost. After building, check Godot import, official scene animation and Raker bite regression.

Old v007→v008 build and animation scanning scripts were removed on 2026-09-29. Currently using the above v021 source process, no longer providing build entry for early versions.

[v021 animation check](../../../art_source/monster_refined_v021/audit.py) scans each baked frame; [results](animation_audit.json) saves the body self-intersection, teeth penetration and five-direction closed mouth tooth scanning results from v021 (excluding mouth seam contact, oral and tooth root interlocking areas), does not represent the v022 revised fragments or v023 new mouth and bite fragments have passed the same scan (new mouth closed mouth naturally shows teeth). Respective inspection ranges see [v022](../../../art_source/raker_motion_v022/README.md) and [v023](../../../art_source/raker_motion_v023/README.md) explanations. [finger check](../../../art_source/monster_refined_v021/audit_hands.py) separately checks the actual replaced hand mesh, three-section bones, skin weights, hand topology and frame-by-frame palm flexion. Excludes triangles with shared vertices, does not represent any cross-animation blending has been fully enumerated and verified.

[game scene](../../../enemies/raker.tscn), [bite test](../../../tests/test_raker_grab.gd), [movement RV climbing test](../../../tests/test_moving_rv_climbing.gd).

## Movable neck and bite

`raker_pose_modifier.gd` corrects actual face direction after animation. Yaw left and right 90°, pitch standing up 30°/crouching up 40°/down 25°, 180°/s, neck_01/neck_02/head share 35/35/30%. Angles are based on character horizontal forward, compensating for crouch/attack animation head down. When losing target, fade back to original posture, behind ±180° does not flip repeatedly. Bite spine forward and then correct face direction and limit angle, does not follow torso down.

`grab_{stand,low,seat}_{reach,hold,bite,release,escape,miss}` is 0.6/1.0/0.667/0.6/1.0/0.45 seconds, all single playback. Godot only accelerates reaching to actual reaching time, the rest at original speed: hold front segment pulling and repeated biting, last about 0.3 seconds backward head opening mouth. Bite at `BITE_CONTACT` biting, then `BITE_TEAR` three gradual head shaking; `BITE_DURATION` ends with blood loss, limb break, player hard control removal and switch to pulling away swallowing. Biting moment only has slight impact and small splash. Both arms grab the sides of the head, driver target lifts elbow over seat back. Both arm segments check occlusion, no reachable path when grabbing empty.

Pulling is done by the victim's movement, not the monster itself shaking: monster stands on both feet, pelvis does not sway left and right, each pull only pulls back, shrugs to exert force. Struggling period `RakerGrab.hold_tug()` each pull straight pulls the player's head toward the monster and forward head nod (both hands follow the camera), no left and right turning, to avoid looking like the monster shaking. After biting, the monster takes control: `RakerGrab.thrash()` three alternating left and right pulls, gradually increasing force, mouth rotates around the locked bite point (seat local coordinates, valid even when moving RV) left and right, down, twist, body pulls the bite point backward. When biting head `player_grab.follow_captor_head()` let the camera rigidly follow the skull, so the monster's face does not move in first-person view, the world behind is being pulled. When biting arm, the skull twists around the wound, arm is pulled out, camera only has slight jolt. Second and third pulls each have a dark red flash. The body exertion and execution period of the fragment share the same rhythm. When biting arm, the viewpoint turns to the pulled shoulder after biting, and continues to fade back from that viewpoint. When pulling away, keep the last biting posture for about 0.3 seconds and pull the mouth to the side and upper back, arm breaks follow the mouth away. During pulling away and escape, pause tracking, showing the head shaking and backward head in the fragment.

In a standing reach and hold the spine brings the mouth to a set distance from the player's eyes (`POUNCE_GAP`, `FACE_GAP`, `WINDUP_GAP`), so the face fills the view at any catching distance. The neck down limit is 70°, bite only forward and keeps original bite angle limit. The reaching hands swing wide and close from both sides behind the eyes, so the arms frame the face; both palms face the inner side of the head and follow it during biting. When the player dodges, `RakerGrab.update_reach_anchor()` stops the hands at the edge of the catching range. After a miss, escape or interruption the hands ease out of their last grip, and after a miss the head turns back to the player at `WHIP_SPEED`. Reachability for grabbing uses enlarged world bone length. When grabbing driver, elbow outward, physics check and visual IK remain consistent to avoid roof. Source skeleton translation and 2.18 m neutral size remain unchanged, walking/idle gestures still use original animation.

Grab fixed pull 6–10 times new Space press, full capacity within 1 second immediately escape without injury. If time limit reaches ≥60% deduct 50, otherwise fatal. Player retains gravity, collision, and RV support. Driver remains seated and slides. Each escape has 3 seconds of immunity to grabs, successful escape makes monster stagger for 1 second. 8 damage, death, removal, cross-world, seat or shared support failure all trigger escape. Climbing players and structures use normal attacks.

Standing, crouching, or seated bite attacks use three vertebrae to bring the mouth close to the player's cheek. Player head pulls forward 18 cm, driver additionally pulls down 17 cm. Sphere sweep prevents wall penetration, direction is only taken once at the start of the bite to avoid camera and mouth chasing each other. When grabbed, look up at the monster, angle fixed until bite completes. Monster mouth protrudes 7.5 cm forward from fixed line of sight. Bite has slight dark red impact, pulling away has full impact. Near distance temporarily reduces to a maximum of 1.2 cm, resets after escape.
