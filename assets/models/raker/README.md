# Masked Raker

[The Raker](../../../enemies/raker.tscn) and [restored remains](../../../props/corpse.gd) use [raker_mask.glb](raker_mask.glb). [Crawler](../../../enemies/crawler.tscn) and [Reverse Crawler](../../../enemies/reverse_crawler.tscn) keep the unmasked [raker.glb](raker.glb). See the [design reference](../../../docs/reference/ref_picture/monsters/raker-mask.png) and [encounter rules](../../../docs/systems/enemies.md#raker).

The masked model has two skinned meshes, 11,984 triangles, four materials, 54 bones and 41 clips. The [Godot import](raker_mask.glb.import) assigns [Quarantine](quarantine.tres) to the suit, exposed skin and gums. The 256 × 256 wear map multiplies their vertex colors. The 596-triangle throat shares the skeleton and uses a separate [wet material](living_filter.tres). Keep vertex colors enabled on both materials.

Only the throat carries the `Inhale` blend shape. Twelve folds stretch between head and jaw, with six hooks rooted on alternating crests. The [visual script](../../../enemies/raker_visual.gd) opens the airway and turns the hooks outward on the grab clock. Preview a live grab to see this motion alongside the jaw clips.

The hood, lenses and upper grille follow the head. The lower grille and lower teeth follow the jaw. Mixed weights stretch the cheeks. The gloves and claws follow each original finger chain. The closed grille hides the teeth during locomotion, tracking and the alert. Grab variants share the standing jaw opening through reach, hold and miss. The lower half rotates and drops as the mouth opens. The bite clamps on flesh, while a miss, escape or release ends fully closed.

The model faces +Z with feet at the origin. The wrapper turns it 180° and scales it by 1.2. Rest height to the hood is about 2.64 m. The capsule heights remain 2.616 m standing and 1.85 m crouched. Claws add no hit shapes.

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

Formal death has been changed to 15 physics bone-driven ragdolls. Source `death`/`crouch_death` animations retained for asset preview. Strong vehicle collisions will temporarily switch physics, survivors stop and stand, then blend up after standing. Bone names and import scaling match v024. Collision size and body_offset offset the appearance 1.2x scaling at runtime.

Walking speed is approximately 1.13 m/s, chasing at about 2.3 m/s, crouching at about 0.4 m/s, adjust playback speed according to actual horizontal speed. Sprinting uses an independent loop, low crouch, long stride, and arm swing. Chasing vehicle speed is vehicle speed +1.2 m/s, maximum 18 m/s, acceleration 10 m/s². Vehicle speed starts at least 4 m/s, drops below 3 m/s to exit. Boarding, crouching, climbing, attacking, and heavy hit interruptions all exit. These are in-place animations, no running foot terrain IK. Steep slopes and sharp turns may still slide. Climbing uses shared movement, no specific IK for any wall.

Step pattern selection uses smooth speed and hysteresis, step frequency directly follows current horizontal speed, low speed minimum is 0.05 times, avoid fast stepping during start/reduce and sprint exit intervals. Walk → chase → sprint retains normalized phase. Standing swing hit duration is 0.72 seconds, crouching is 0.60 seconds.

## Reconstruction and inspection

Run from the project root with Blender 5.2. The [builder](../../../art_source/raker_mask/build.py) reads the [v024](../../../art_source/raker_motion_v024/README.md) GLB, builds the suit and mask in bind space, and writes a separate GLB with the original inverse binds and all animation channels except the revised jaw motion. Regenerate v024 first only when changing the base motion. The [v023 source](../../../art_source/raker_motion_v023/README.md) owns the grab timing.

```console
blender --background --factory-startup --python-exit-code 1 --python art_source/raker_mask/build.py
blender --background --factory-startup --python-exit-code 1 --python scripts/blender/asset_audit.py -- --glb assets/models/raker/raker_mask.glb --budget 12000 --render-dir .godot/art-work/raker/export-01 --strict
uv run scripts/test.py --test-filter test_raker_grab.gd,test_crawler_encounter.gd,test_body_recovery.gd
uv run scripts/agent/launch-godot.py --hidden -- -s res://scripts/agent/review_creatures.gd -- --only=Raker
```

Choose a fresh render directory each time. Flat normals and projected UVs split vertices on export. Inspect the closed filter from the front and side, then the held bite and recovery in the [Raker playground](../../../tests/playgrounds/raker_playground.tscn). The [v021 audit](animation_audit.json) applies to the historical mesh only.

## Movable neck and bite

`raker_pose_modifier.gd` corrects actual face direction after animation. Yaw left and right 90°, pitch standing up 30°/crouching up 40°/down 25°, 180°/s, neck_01/neck_02/head share 35/35/30%. Angles are based on character horizontal forward, compensating for crouch/attack animation head down. When losing target, fade back to original posture, behind ±180° does not flip repeatedly. Bite spine forward and then correct face direction and limit angle, does not follow torso down.

`grab_{stand,low,seat}_{reach,hold,bite,release,escape,miss}` is 0.6/1.0/0.667/0.6/1.0/0.45 seconds, all single playback. Godot only accelerates reaching to actual reaching time, the rest at original speed: the hold rears up and snaps the jaw, and its last 0.3 seconds lean back with the mouth open. The bite closes at `BITE_CONTACT`, then holds still through `BITE_TEAR`; `BITE_DURATION` ends with blood loss, limb break, player hard control removal and switch to pulling away swallowing. Biting moment only has slight impact and small splash. Both arms grab the sides of the head, driver target lifts elbow over seat back. Both arm segments check occlusion, no reachable path when grabbing empty.

The Raker shakes the victim and never itself. As the hold starts it rears up from the pounce and lifts the player off the ground (`LIFT_HEIGHT`, limited by the ceiling) to `HOLD_DISTANCE`, then `RakerGrab.hold_shake()` throws them from side to side. The hands follow the player's camera, so only the arms move with them; `_hold_face()` aims the face at `PlayerGrab.hold_origin()`, the held position without the shaking. When the teeth close, the mouth locks to the bite point (seat-local, so a moving RV carries it) and stays still. The hands move from the head to the chest and `RakerGrab.thrash()` throws the body three times with growing force. In a head bite `player_grab.follow_captor_head()` twists the view inside the still jaws; in an arm bite the view turns to the shoulder and jolts. The second and third pulls each have a dark red flash. The body hangs from the head through [player_limp_body.gd](../../../player/player_limp_body.gd). A crouched Raker or a seated victim gets the shake at `CRAMPED_SHAKE` without the lift. When pulling away, the Raker keeps the last biting posture for about 0.3 seconds and pulls the mouth to the side and upper back, and a torn arm leaves with the mouth. During release and escape face tracking pauses and the clip's single head-back motion shows.

During an on-foot reach and hold the spine brings the mouth to a set distance from the player's eyes (`POUNCE_GAP`, `FACE_GAP`, `WINDUP_GAP`), so the face fills the view at any catching distance. The neck down limit is 70°, bite only forward and keeps original bite angle limit. The reaching hands swing wide and close from both sides behind the eyes, so the arms frame the face; both palms face the inner side of the head and follow it during biting. When the player dodges, `RakerGrab.update_reach_anchor()` stops the hands at the edge of the catching range. After a miss, escape or interruption the hands ease out of their last grip, and after a miss the head turns back to the player at `WHIP_SPEED`. Reachability for grabbing uses enlarged world bone length. When grabbing driver, elbow outward, physics check and visual IK remain consistent to avoid roof. Source skeleton translation and 2.18 m neutral size remain unchanged, walking/idle gestures still use original animation.

Grab fixed pull 6–10 times new Space press, full capacity within 1 second immediately escape without injury. If time limit reaches ≥60% deduct 50, otherwise fatal. Player retains gravity, collision, and RV support. Driver remains seated and slides. Each escape has 3 seconds of immunity to grabs, successful escape makes monster stagger for 1 second. 8 damage, death, removal, cross-world, seat or shared support failure all trigger escape. Only structures receive strikes. An unavailable grab never switches to a strike against the player.

Standing, crouching, or seated bite attacks use three vertebrae to bring the mouth close to the player's cheek. A victim who is not lifted is pulled forward 18 cm, and 17 cm down in a seat or under a crouched Raker. Sphere sweep prevents wall penetration, direction is only taken once at the start of the bite to avoid camera and mouth chasing each other. When grabbed, look up at the monster; a lifted victim looks level at its face (`HOLD_VIEW_PITCH`). A head bite aims the original mouth anchor 12 cm in front of the eyes to leave room for the protruding grille. Bite has slight dark red impact, pulling away has full impact. Near distance temporarily reduces to a maximum of 1.2 cm, resets after escape.
