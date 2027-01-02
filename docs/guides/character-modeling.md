# Characters and monsters

How the player and every monster should look, how one gets made, and the contracts a rigged model must keep in the game. The masked Raker is the first close-range example of the look standard. Its 11,984 triangles fit the 6,000–12,000 range.

[Player model](../../assets/models/player_test_v020/README.md) · [Player animations](../../assets/models/player_animations_v021/README.md) · [Player dismemberment](../../assets/models/player_dismemberment/README.md) · [Raker model](../../assets/models/raker/README.md) · [Bronze statue](../../art_source/bronze_statue/README.md) · [Monster design intent](../../GDD.md#section-8)

## 1. Look standard

The [seven monster concepts](../reference/ref_picture/monsters/index.html) illustrate the target style of faceted forms and broad areas of weathered color. The [monster art study](../reference/research/lethal-company/monster-art.md) holds the measurements behind the numbers.

| Topic | Everyone | Player | Monsters |
| --- | --- | --- | --- |
| Identity | Recognizable from the outline alone, and not to be confused with another creature | An intact dispatch worker: green uniform, white mask | Distinctive proportions, pose or other large shapes |
| Shape | Few large forms, visible flat faces, clear bends at the joints. Detail goes to the head, the hands and whatever attacks | Clean and complete | Exaggerated proportions and some asymmetry |
| Thin parts | Fingers, straps and cables stay readable at 5 m under the default ink outline, which swallows anything thinner. Merge or thicken them | | |
| Color | Low saturation, two or three large areas. The body is clearly lighter or darker than concrete and than fog | Uniform green, mask white, dark gloves and boots | One dominant body tone and a faded accent |
| Surface | Matt. Paint structure and large stains first, then a little wear at edges and joints. No even mottling over the whole body | | Gloss only on small wet or glass parts |
| Triangles | Set by how close the camera gets | The current model is accepted as it is | 3,000–6,000 in general, 6,000–12,000 when it grabs or bites in the player's face, 5,000–10,000 for a giant |

- Texture size does not decide the style. Record it, and judge the contrast instead.
- Bunkers render at native resolution and the outdoors at about 540 lines, so an indoor monster gets no help from low resolution.
- The white and black apparitions and the Overprint have looks of their own and are exempt from the color and triangle rules.
- The player model is the reference for color areas. Its triangle count is above the monster range, but dismemberment, animations and the ragdoll depend on it, so it is not up for replacement.

## 2. Making one

The user makes the key design choices and judges results: they approve the design, the blockout and the motion. Agents do every model operation with scripts and the background Blender CLI. Never ask the user to open Blender or fix a mesh by hand. **A problem with the shape or the idea goes back to step 2 or 3. Never answer it with more surface detail.** After two rejected rounds at one step, go back a step instead of trying a third variation.

1. **Brief.** In half a page, describe how the player recognizes and responds to the creature, where and from how far it is seen, how close it gets, height and collision, and what must survive (skeleton, clips, contact points, sounds). For a replacement, take these from the sections below and the asset README.
2. **Reference image. The user approves the design.** Write the prompt in the style of the [concept prompts](../reference/ref_picture/monsters/prompts.txt). Codex generates the image itself; Claude uses the `codex` skill's image mode. The image shows the whole body from a three-quarter front view on plain grey, without text.
3. **Blockout. The user approves how it looks in the game.** Large forms only, plain grey, on the final skeleton and at final size. Send the [review images](#review-images) and a [review video](#review-video) of idle, the main movement and the attack, both with `--model`. Keep it uncommitted until it is approved.
4. **Final mesh.** Triangles, UVs, skin weights and textures, built by scripts as in the [Blender guide](blender-authoring.md), whose audit checks the triangle budget and the weights.
5. **Animation. The user approves the motion.** Send a [review video](#review-video) of every movement and attack before wiring them into the game. Then integrate movement, attacks, grabs, ragdoll and sounds, following the rest of this document.
6. **Finish.** Run the review again, land the model and send the images. The user asks for changes if something is off. Update the asset README and the numbers here.

### Review images

The bronze statue has 8,818 triangles and slides rigidly with a separate ladle pivot. Use `--only=BronzeStatue` for stills. The close shot frames the palm and face together below the pot. There are no clips to play in the clip viewer.

```console
uv run scripts/agent/launch-godot.py -- -s res://scripts/agent/review_creatures.gd -- --only=Raker
uv run scripts/agent/launch-godot.py -- -s res://scripts/agent/review_creatures.gd -- --only=Raker --model=res://assets/models/raker_blockout/raker_blockout.glb --clip=idle
```

[The script](../../scripts/agent/review_creatures.gd) shows a creature under fixed game-like conditions and writes to `.godot/creature-review/`. Without `--only` it covers all of them. `--model` shows another imported GLB in place of the creature named by `--only`. Add a new monster to the `creatures` table at the top of the script.

| Image | Question |
| --- | --- |
| `<name>_bunker.png` | Is it clear in the flashlight at 5 m, and does its brightness differ from the wall? |
| `<name>_fog.png` | Can it be named at a normal outdoor distance in medium fog? |
| `<name>_close.png` | Do the head and mouth hold up at grab distance? Giants are seen from the ground at 9 m |

The stage leaves out dark adaptation, lit mist, trees and motion. Judge the final model in its real encounter too: note when a player first sees something move, when they can name it, and whether they can still get away.

### Review video

```console
uv run scripts/agent/creature-video.py Raker idle walk@1.13 chase@2.3 attack_left
```

[The tool](../../scripts/agent/creature-video.py) plays the clips and writes one MP4 to `.godot/creature-review/`. The left half is the player's view in the game's light. The right half is a daylight side view with the player for scale and 1 m floor squares that show sliding feet. A clip with `@<m/s>` walks up to the player at that speed, so pass the speed the game uses. A single action plays at full and then at half speed. `--model` works as above.

The video shows clips alone, without AI, IK, blending or sound. For those, record the finished monster in its playground.

## 3. Common Integration Agreement

| Item | Current Agreement |
| --- | --- |
| Units and Coordinates | 1 unit = 1 m. Delivered GLB is +Y upward, +Z forward, model foot origin is zero. Character controller forward is -Z, aligned with Y 180° by appearance packaging |
| Character Root Node | Use `CharacterBody3D`; life, input/AI, movement, collision, and navigation belong to the character controller |
| Appearance and Animation | GLB is placed under the appearance sub-node, using `Skeleton3D`, Skin, and `AnimationPlayer`. Root character does not scale to adapt the model. Appearance scaling and its physics compensation are listed in the character specification |
| Animation Displacement | Delivered movement clips use in-place animation, root does not accumulate world translation or rotation. World displacement is handled by controller, navigation, climbing, and RV support |
| Runtime Posture | Carrying, driving, biting IK, and climbing alignment can adjust bone posture. Player climbing local root/viewpoint correction only affects appearance, does not move collision body |
| Skeleton Compatibility | Retain existing character bone names, parent-child hierarchy, rest pose, and Skin binding when replacing existing characters. New characters list necessary bone purposes separately, existing code has no common skeleton mapping configuration |
| Skinning | Existing player skinning calculation reads per-vertex 4 bone influences. Compatible delivery maintains up to 4 valid influences, normalized weights, and disassembly conversion by bone name mapping bind index |
| Resource Ownership | Animation playback state and damage appearance feedback belong to each actor. Shared resources remain immutable. Raker copies create their own library, players share cached clips, each holds playback state separately |
| In-Vehicle Support | Players and Monster share `RVSupport`; displacement and vehicle speed inheritance are handled by game code, animations cannot add vehicle speed separately |
| Ragdoll | Godot creates `PhysicalBoneSimulator3D`/`PhysicalBone3D`, collision, and joint limits, transferring from current posture and speed. Avoid animation overriding physics bones during simulation |
| Delivery | GLB, necessary textures, scripts that rebuild it from the background Blender CLI, and asset README. Official files go to `assets/models/`, project internal sources go to `art_source/`, external sources must note path in README |

Record the triangle, material and bone counts of each character in its asset README. No performance limit has been measured for characters; the triangle ranges in the [look standard](#1-look-standard) are about style.

## 4. Individual Specifications for Player and Raker

### 4.1 Scene, Size, and Collision

| Item | Player | Raker |
| --- | --- | --- |
| Official Scene | [player.tscn](../../player/player.tscn) | [raker.tscn](../../enemies/raker.tscn) |
| Appearance Control Entry Point | `Visuals`, managed by [PlayerModelVisual](../../player/player_model_visual.gd) | `BodyMesh`, managed by [raker_visual.gd](../../enemies/raker_visual.gd) |
| Model/Bone Path | `Visuals/Model/PLAYER_Rig/Skeleton3D` | `BodyMesh/Model`, script downward lookup `Skeleton3D` |
| Original Neutral Height | 1.60 m | 2.18 m source rig, about 2.20 m to the hood |
| Integration Transformation | `Visuals` Y=0.25, rotate Y 180°. Model scale=1 | `BodyMesh` Y=0.25; `Model` rotate Y 180°, uniform scale=1.2, about 2.64 m to the hood in rest pose |
| Standing Collision | Capsule radius=0.40, height=1.50 m, center Y=1.00. Top and bottom Y=0.25/1.75 | Capsule radius=0.40, height=2.616 m, center Y=1.558. Top and bottom Y=0.25/2.866 |
| Low Posture Collision | Missing leg horizontal capsule radius=0.24 m. With one leg length 1.40, without leg length 0.95 m | Crouching capsule height 1.85 m. Standing up requires actual clearance check |
| Navigation | Player is controlled by input, scene has no NavigationAgent3D | NavigationAgent3D radius=0.40, height=2.616 m. Inside vehicle uses MonsterCabinRoute |
| Viewpoint | Standing camera root position `(0,1.78,-0.20)`; headless display, external/mirror models and shadows are complete | Complete world model. Neck tracking and biting posture are corrected by SkeletonModifier3D |
| Complete ragdoll | 14 physics bones. Missing parts disable corresponding physics bones | 15 physics bones. Death and severe vehicle collision can take control |
| Physics simulation collision | layer=128, mask=129 (environment 1 + ragdoll 128), adjacent bones have collision exceptions set separately | layer=128, mask=1, only contact with environment. Size and body_offset compensation for 1.2x scaling model |

Player 1.60 m model and 1.50 m capsule are currently integrated configurations, not requiring models to be at the same height as the capsule. New sizes must also check eye height, RV door/aisle, seat, steering wheel, climbing, and ragdoll, cannot only change model proportions.

Physics source: [Player Ragdoll](../../player/player_ragdoll.gd), [Raker Ragdoll](../../enemies/raker_ragdoll.gd). After corpses are converted to [CorpseProp](../../props/corpse.gd), they have their own collision and transportation configurations, the table only describes the original actor's ragdoll simulation.

### 4.2 Assets and Import Settings

The following mesh, triangle, material and bone counts come from the GLB files. These are file content quantities, not representing simultaneously visible faces, draw calls, or performance budget.

| GLB | Meshes | Triangles | Materials | Deform Bones | Segments and runtime usage |
| --- | ---: | ---: | ---: | ---: | --- |
| [Player v020](../../assets/models/player_test_v020/player_export_test_v020.glb) | 8 | 17,954 | 4 | 41 | Dispatch uniform. Production removes the TEST validation clip from its instance |
| [Player v021](../../assets/models/player_animations_v021/player_animations_v021.glb) | 11 | 16,222 | 5 | 41 | 25 official animations, only extract animations, do not replace v020 grids/skeleton |
| [Player Disassembly](../../assets/models/player_dismemberment/player_dismemberment.glb) | 23 | 21,554 | 8 | 41 | Five cuts with both ends sealed. The donor has no animation |
| [Player Injured Animation](../../assets/models/player_dismemberment/player_injury_animations.glb) | 27 | 19,822 | 9 | 41 | 6 segments. Only extract and convert animations to official skeleton |
| [Raker](../../assets/models/raker/raker_mask.glb) | 2 | 11,984 | 4 | 54 | 41 clips, split mask, breathing throat and suit |
| [Crawler and Reverse Crawler](../../assets/models/raker/raker.glb) | 1 | 34,068 | 6 | 54 | Original v024 rig and mesh, also the source for Raker motion |

The disassembly count includes the wound and limb caps. The animation donors retain their own preview meshes. Only their animation tracks are used in play.

| Assets | Source animation sampling | Godot Import Settings |
| --- | --- | --- |
| Player v020 | TEST posture verification, not official movement animation | [24 fps](../../assets/models/player_test_v020/player_export_test_v020.glb.import), animation optimizer/compression disabled |
| Player v021 | 60 fps baking | [60 fps](../../assets/models/player_animations_v021/player_animations_v021.glb.import), animation optimizer/compression disabled |
| Player Disassembly | No animation | [30 fps column](../../assets/models/player_dismemberment/player_dismemberment.glb.import) retains import settings, does not represent having 30 fps animation |
| Player Injured Animation | 60 fps | [60 fps](../../assets/models/player_dismemberment/player_injury_animations.glb.import), animation optimizer/compression disabled |
| Raker | 60 fps source clips | [30 fps import](../../assets/models/raker/raker_mask.glb.import) with [vertex color material](../../assets/models/raker/quarantine.tres) |

Animation source sampling, Godot import sampling, and physics tick are managed separately. Project physics is 60 Hz. When replacing assets, retain their respective accepted import settings, necessary adjustments must be re-verified. This document organizes without changing the above settings.

Rebuild the uniform, cut pieces and printed poses with the [dispatcher scripts](../../art_source/dispatcher/README.md). Animation sources live in [player_animations_v021](../../art_source/player_animations_v021/player_animations_v021.blend) and [player_dismemberment](../../art_source/player_dismemberment/player_dismemberment.blend). For the Raker, see the [masked model build](../../assets/models/raker/README.md#reconstruction-and-inspection).

### 4.3 Bone Names and Animation Interface

There are two characters using `_L/_R` for left and right bones, determined by the character's own left and right. Shared usage names include `root`, `pelvis`, `spine_01/02`, `neck_01/02`, `head`, `clavicle_L/R`, `upper_arm_L/R`, `forearm_L/R`, `hand_L/R`, `thigh_L/R`, `shin_L/R`, `foot_L/R`. Player fingers have two joints. Raker has four fingers with three joints each, thumb with two joints, and also includes `spine_03`, `hump`, `jaw`, `toe_L/R`. Similar bone names do not mean they can be directly swapped for animations or rest pose.

| Purpose | Player | Raker |
| --- | --- | --- |
| Basic Movement | `idle`, `jog_{forward,back,left,right}`, `run_{forward,back,left,right}`, `wade_{forward,back,left,right}`, `wade_run_{forward,back,left,right}` | `idle`, `walk`, `chase`, `sprint`, `crouch_idle/walk` |
| Jumping/Landing | `jump_rise/fall/land` | `fall_loop`, `land`, `crouch_land` |
| Climbing Vehicle | `climb_hold/up/left/right/exit` | `climb_loop`, `hang_idle`, `mantle`, `roof_settle`, `slip_loop` |
| Combat/Reaction | Being Grabbed, Holding Objects, and Driving are Handled by the Programmatic Pose. No Player Attack Animation is Delivered | `attack_left/right`, `crouch_attack`, `attack_door/down`, `hit_react`, `crouch_hit_react` |
| Special Actions | `prone_idle`, `crawl_missing_left_leg/right_leg`, `crawl_no_legs`, `crawl_onearm_L/R` | `grab_{stand,low,seat}_{reach,hold,bite,release,escape,miss}`, Total of 18 Segments |
| Death | Ragdoll Takeover, Full Safe Respawn | Ragdoll Takeover; `death/crouch_death` of GLB is Retained for Preview |

Player Formal Library is `locomotion`/`injury`; Raker Restores the `game` Library of Each Actor and the `_loop` Name Consumed During Godot Import. GLB Only Animations with the Same Name Will Not Automatically Integrate with State Switching. Raker's Attacks and Bites Are Synchronized by the Character Program and Hit Time, Damage Can Only Be Calculated Once. Detailed Timing See [Raker Asset Description](../../assets/models/raker/README.md).

## 5. Player Five-Cut Interface

<a id="player-five-cuts"></a>

Fixed Parts Are `head`, `left_arm`, `right_arm`, `left_leg`, `right_leg`; Head Separates from Neck, Whole Arms from Shoulder, Whole Legs from Hip. Raker Itself Does Not Have a Player Limb Loss System. Any Plane Cut, Elbow and Knee Re-Cut, and Nine-Cut Are Historical Expansion Proposals.

| Parts | Separate Heel Bone | Limb Loss Physics Bone |
| --- | --- | ---: |
| head | head | 1 |
| left_arm/right_arm | upper_arm_L/upper_arm_R | 2 per arm |
| left_leg/right_leg | thigh_L/thigh_R | 3 per leg |

Piece Names Are `Part_<part>__*`, Body End `Wound_<part>_*`, Limb End `Cap_<part>_*`. Compatible Replacement Maintains Both Ends Sealed, Cross-Cut Weight Conversion, Current Pose/Speed Inheritance, Disabled Physics Bone for Missing, and One-Time Separation Per Part. [Piece Appearance Script](../../player/player_dismemberment_visual.gd) Remaps Bones by Bone Name to Formal Skin. Part Integrity Is Held by [PlayerBodyState](../../player/player_body_state.gd), Cannot Only Hide Mesh.

| Missing Condition | Current Capabilities |
| --- | --- |
| One Arm | Usable Small Items and Repairing. Both Legs Intact Can Drive. Cannot Carry Large Objects, Move Equipment, and Climb |
| Both Arms | Both Legs Intact Can Walk. Cannot Pick Up, Use, Repair, Climb, and Drive. Can Look Around, Check Backpack, Discard/Store Existing Items |
| Either Leg | Crawl After Falling Down. Cannot Sprint, Jump, Climb, and Drive. With Both Arms, One Leg 0.8 m/s, Without Legs 0.55 m/s |
| Missing One Arm and One Leg | One Arm Crawl 0.35 m/s, Without Arms Speed Is 0. Other Operations Are Determined by Available Arms |
| Head | Immediate Death. About 2 Seconds Later Find Complete Standing Clear Space to Restore Full Body and Capabilities |

Living Five-Part Status Is Preserved in Checkpoints and Across World3D. Limb Loss and Bloodstains Are Temporary Effects. Complete Bodies Are Saved Through CorpseProp with Type, Parts, and 41/54 Bone Local Pose, Not Saving Each Limb Angular Velocity or Temporary Holding. Save Format and Version Are Based on [Current Structure](../../architecture.md) and [CorpseProp](../../props/corpse.gd). Formal Raker Bite Can Cut Left Arm or Head, Other Fixed Cuts Are Triggered by playground.

## 6. Replacement, Addition, and Acceptance

Before Replacing a Model, Confirm Its Character Specifications, Appearance Path, Required Bone Names, Rest Pose, Skin, Animation Names, Sampling Settings, and Ragdoll Size. If Changing Any Interface, Synchronize Adjustments to Appearance, IK, Physics, and Corresponding Tests. Existing Characters Have No Common Resource Configuration or Automatic Bone Mapping, Specification Documents Do Not Represent Direct Plug-and-Play of Any GLB.

1. After Exporting, Verify Units, Front, Foot Bottom, Transform, Materials, Mesh, and Bone Count. Record Actual Data in Asset README.
2. Check Skin Extreme Poses, Loop Seams, and Root Drift, Then Check Formal State Switching, Speed Correspondence, and Attack Hit.
3. In Real RV, Verify Doorways, Corridors, Standing Clear Space, Climbing, Holding/Driving or Grabbing, and Support During Vehicle Movement.
4. Check Ragdoll/Limb Loss Pose Handover, Speed Inheritance, Collision, Restoration, and Saving. Each Character's Different Physics Configuration Is Verified Separately.
5. Select Applicable Regressions According to [Test Guide](../../tests/README.md) and Use Unified Runner. Physical and Visual Changes Are Observed in Real Machine According to [playground Guide](playgrounds.md).

Player Import, Formal Model, Frame Skin, Ragdoll, Limb Loss, and Raker Appearance Specific Self-Tests Have Been Removed from Core Automatic List. Currently Retain [Raker Grab](../../tests/test_raker_grab.gd) and [Slender Speaker Grab](../../tests/test_slender_speaker_acquisition.gd) Etc. Behavior Checks. New characters still need their import, skin and actual poses checked. The [Blender audit](blender-authoring.md#audit-with-numbers) covers geometry and skin weights, and the [review images](#review-images) cover the look.

