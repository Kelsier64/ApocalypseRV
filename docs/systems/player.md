# Player

Movement, stamina, health and death, limb loss, hunger, SAN and body printing. Code in [player/](../../player/), state ownership see [architecture](../../architecture.md).

## Features

| Function | Status and Scope | Main Source / Playground |
|---|---|---|
| First-person Movement | Formal. Walking, sprinting, jumping, crouching, maintaining crouch when obstructed. Relative movement and safe seat release on moving vehicles | [Player](../../player/player.gd), [player driving](../../tests/playgrounds/player_driving_playground.tscn) |
| Footsteps | Formal. Audio based on the surface underfoot, asphalt, gravel, dirt, sand, grass, wood, metal, concrete or shallow water, sprinting is louder, crouching is lighter, landing adds a heavier step | [footsteps](../../player/player_footsteps.gd), [surface](../../core/audio/footstep_surface.gd), [footstep playground](../../tests/playgrounds/footstep_playground.tscn) |
| Stamina | Formal. Sprinting/jumping consumption, delayed recovery and depletion limits. Driving and climbing do not consume stamina | [Player](../../player/player.gd) |
| Ladder Climbing | Formal. W to climb up, S to climb down, Space to dismount, includes reaching the top and descending from above. Large carried items, missing arms or legs limit ladder climbing | [RV ladder](../../equipment/rv_ladder.gd), [rv climb](../../tests/playgrounds/rv_climb_playground.tscn) |
| Full body and animation | In production. The body is visible when looking down and casts a complete shadow. Four-way walking and running, jumping and landing, ladder climbing, holding items, and driving poses | [model visual](../../player/player_model_visual.gd), [animation](../../tests/playgrounds/player_animation_playground.tscn), [carry](../../tests/playgrounds/player_carry_playground.tscn) |
| Health, Death and Corpse | Formal. Injury cooldown, death ragdoll, manufacturing station automatically prints a new body, cannot order when unable to, recover nearby safely. General death leaves a recyclable corpse. Only the [final strike](dispatch.md#overdue-strike) ends the game | [ragdoll](../../player/player_ragdoll.gd), [death](../../tests/playgrounds/player_death_playground.tscn), [corpse](../../tests/playgrounds/corpse_playground.tscn) |
| Living Limb Loss and Crawling | Formal. Head, both arms, both legs five cut points. Missing limbs limit movement / carrying / driving, missing legs change to crawling. Surviving body state can be saved | [body state](../../player/player_body_state.gd), [dismemberment](../../tests/playgrounds/player_dismemberment_playground.tscn) |
| Hunger and Eating | Formal. FOOD decreases to zero in about twenty minutes and affects stamina, sprinting and hunger damage. Right-click to eat a food from the [food catalog](../../core/food_catalog.gd). Injury can interrupt eating | [survival](../../player/player_survival.gd), [consumables](../../player/player_consumables.gd) |
| Body Printing and Control Switching | Formal recipe. Can make Player Body, exchange control with E, backpack follows the player, health / parts / hunger / stamina / crouch switches with each body. Need a safe space, cannot put into backpack | [printed player](../../props/printed_player.gd), [playground](../../tests/playgrounds/printed_player_playground.tscn) |

## Rules and values

### Difficulty

The level picked at dispatch changes five things and nothing else. [difficulty_profile.tres](../../core/difficulty_profile.tres) holds every value. The first four are factors with normal at 1, the last is a plain share.

| Scales | Easy | Normal | Hard | Where |
|---|---|---|---|---|
| Damage the player takes | 0.6 | 1 | 1.4 | `_commit_health_loss`, including falls, starvation and strike rounds |
| How fast hunger falls | 0.7 | 1 | 1.3 | `PlayerSurvival.advance` |
| Supplies generated | 1.35 | 1 | 0.7 | [loot](economy.md#difficulty-and-supplies) |
| How often monsters appear | 0.65 | 1 | 1.4 | [encounters](enemies.md#difficulty-and-monsters) |
| Road barrels that are Barrel Men | 15% | 30% | 40% | [road events](world.md#road-events) |

The quota deadline, SAN rates and food values do not change. Difficulty does not scale scripted deaths such as executions, scrapping or a fatal head bite. The level is not saved: loading a checkpoint keeps the level of the running game.

### God mode

The hidden [terminal command](../../README.md) sets `Player.god_mode` for this run. It freezes hunger and starvation at their current values. Existing wounds remain. Impacts, ejection, cabin blackouts, blasts, bites, cuts, crushing, scrapping and scripted kills cannot hurt the body. Turning it on releases grabs and executions, and prevents new ones. Deep water releases control and returns the player to nearby ground. SAN, vehicle and item damage, and the [final strike](dispatch.md#overdue-strike) still apply. The flag is absent from checkpoints.

### Death and Respawn

When dead, seat, grab, climbing and interaction are released, ragdoll continues simulation. The viewpoint follows the falling body with an open view for `FALL_SECONDS`. It then cuts to the supervisor's record if a body can be printed, and otherwise darkens and muffles over `DEATH_FADE_SECONDS`. A fatal car crash skips the fall and uses the shorter `CRASH_FADE_SECONDS`. Losing the head cuts the view and world audio immediately. A completed Slender Speaker execution starts [one fracture sound](../../assets/audio/slender_speaker/crush.wav) on the same frame. Only the Self bus remains audible until the clip ends, then Master mutes. Other head loss mutes Master immediately. Both sudden deaths hold the black until `SUDDEN_HOLD` after death. Stepping into a [flooded pit](poi.md) takes control away at once. The body sinks, the view goes murky and the sound dulls below the surface, the player chokes and gurgles until the view closes, and death follows after `drown_seconds` in the [hazard settings](../../world/instances/bunker_hazard_settings.tres). A drowned body also skips the fall. Where a death without a print is [not a loss](#lost-runs), the player revives on the floor beside the pit and the corpse stays in it. [Drowning](../../player/player_drowning.gd) If a nearby manufacturing station can accept the order, the supervisor's record then runs on a muted, full-screen text console for `RECORD_SECONDS`: errors that speed up into a flood, a cleared screen, and `REPRINT APPROVED` in banner letters. [DeathLog](../../player/death_log.gd) writes it anew for each death, with the real unit number and `DispatchNetwork.deaths` as the restart counter, and [DeathConsole](../../player/death_console.gd) draws it. An optional `remark` from whatever killed the unit, such as the [Overprint's](enemies.md#overprint-implementation) corrected headcount, is printed before the approval and adds `REMARK_SECONDS`. With `day_late`, which only the ten-minute demo sets, the approved body waits a day for the fabricator: the lines in `DeathLog.WAITS`, then time stamps one day on. It changes the record alone; the scene moves the clock. [Under a strike](dispatch.md#overdue-strike) the banner reads `REPRINT DENIED`, the supervisor's stop order gets no answer, and the fabricator starts anyway, which adds `DeathLog.DENIED_SECONDS`. Only when it ends does the station deduct materials, queue and consume electricity according to the [Player Body recipe](../../equipment/printed_player_recipe.tres), so the camera sees the print from its first layer and the volume returns to the player's setting. The dispatch quota keeps running throughout. Death in underground facilities can return to surface car manufacturing station.

The third-person camera watches the fabricator's actual progress. When an ordinary recovery produces a body, the player opens their eyes from it and regains control. A low roof makes the station print a crouching body. If power runs out or the output is blocked, the print waits and pressing E gives up the unit. A body order goes right behind the active job in a full queue, or to the front when the active job is blocked.

During the [final strike](dispatch.md#overdue-strike), the player watches the body print without waking. The alarm builds as the body takes shape and stops as the print ends. The view cuts straight from the bed to the outside of the RV, even if the player died in a building or bunker. On impact the completed body becomes the player's ragdoll and is thrown through the fire. A stall after printing starts brings the hit forward. The unfinished body stays behind.

#### Lost runs

The run is lost when the player is dead and no station can print a body: no working station, or not enough power or materials for the order. The cause and what was missing go to the [failure screen](title.md). Outside the final strike, another station can take over if the one doing the work is lost.

A death is not a loss, and the player revives at a safe position near the corpse at least `RESPAWN_DELAY` after it, in scenes without a `DispatchNetwork` (most playgrounds).

The main game, including dispatch from the failure screen, and the ten-minute dispatch demo scatter every backpack item near the fallen body. The items keep their state under the normal drop rules and can be picked up individually. Drowning in a flooded pit, being taken by the scrapper, and being dragged into the Overprint destroy the backpack contents. Directly launched worlds and playgrounds, Quick Demo, and automated tests keep the backpack on all deaths by default. Esc → Playground offers a drop toggle wherever the Playground tab is available. Respawn restores all limbs, health, stamina, fullness and SAN. An ordinary death leaves a recyclable corpse at the death location, preserving the posture and missing limbs at the time. If the torso has been taken by the disassembler or the [Overprint](enemies.md#overprint), the corpse will not be generated again. [Death and Camera Flow](../../player/body_recovery.gd)

### Copper death

The [bronze statue](enemies.md#bronze-statue) freezes the visible body in its current pose and cuts the view immediately. The [cast](../../player/copper_cast.gd) uses the red copper of the reaching hand and replaces the recyclable corpse. Inventory drops and the printer follow ordinary rules. The interior manager retains each pose across visits in the current run. Checkpoint files omit these visual casts.

### Injury Feedback

[Body audio](../../player/body_audio.gd) follows the active walking or seated camera. Exertion builds and recedes gradually. Four slower breaths give way to three short bursts of panting at high effort. A nonfatal hit interrupts breathing with one of three pain reactions. Consecutive reactions and breaths avoid the previous take. Below 30% health a separate pulse accelerates as health drops. Sleep, death and a change to a different listener silence both the voice and pulse.

General hit, car crash, eject, explosion, grab bite and hunger damage share the player-side damage calculation. Sudden damage adjusts the darkening, blur and recovery time continuously based on the proportion of actual damage taken to maximum health. New limb loss increases the minimum effect intensity. Light injuries start with peripheral blur, when reaching full black threshold, first keep a moment of impact image, then enter black screen and ringing. Full black lasts about 0.15–0.40 seconds, brightness comes back first, then focus on the center, the heaviest visual recovery takes about 3.2 seconds, near explosion ringing lasts longer. When recovering, if another effective hit is taken, continue with the same full black and deepen blur or extend ringing.

Dizziness preserves direction input and driving operation. Any hit except hunger slows movement and view turning for a short time (stronger and longer with the damage), and health below `WOUNDED_HEALTH` adds a lighter slowdown that grows until healed; the stronger of the two applies, on foot including crouching and crawling, not while climbing or driving. Non-fatal hunger damage only brings brief fading and surrounding darkening. Effects are temporary, cleared at death and world switch, not replayed on load. Time and proportion see [Injury Effects](../../player/player_injury_effects.gd).

### Model and Animation

The [dispatch uniform](../../assets/models/player_test_v020/README.md) uses the 1.60 m v020 body and its original skeleton. [PlayerModelVisual](../../player/player_model_visual.gd) hides the hood, faceplate, seal and shoulder cape from the local camera. Observers and shadows retain the complete silhouette. The gauntlets and arm bands belong to `PLAYER_Mesh` so the first-person carry view can split them with the hands.

[Locomotion](../../player/player_locomotion_visual.gd) supplies standing and crouching movement, jumps, ladder poses and crawling. [Driving](../../player/player_driving_visual.gd) and [carrying](../../player/player_carry_visual.gd) pose the same bones. The live model, [segmented pieces](../../assets/models/player_dismemberment/README.md) and [printed bodies](../../assets/models/fabricator/README.md) share a [rebuild script](../../art_source/dispatcher/README.md) and fabric atlas.

### Living Limb Loss

**Player Living Limb Severance Connected:** Fixed five cuts for head, left and right whole arms and legs, displaying sealed ends and independent severed limb physics. Formal Raker bite will sever left arm or head. Disassembly machine and giant execution will sever all remaining parts, head last. Oil barrel explosion and RV collision may also randomly sever limbs (without head). Other damage only deducts health, does not automatically select a cut. No blood loss continuous blood loss.

Missing one arm prohibits carrying large objects, equipment moving and climbing, retains small items, repair and driving when both legs are intact. Missing both arms prohibits picking up, using, repairing and driving, still can look around, check backpack, discard or store existing items. Missing any leg results in 0.45 seconds of falling mixed with low posture crawling, prohibits sprinting, jumping, climbing and driving. When both arms are available, one leg speed is 0.8 m/s, no legs 0.55 m/s, remaining one arm 0.35 m/s, no arms cannot actively move. When crawling backwards, crawling animation is played backwards, palms become forward pushing. Disabled operations are canceled, backpack and item IDs are retained. A crawling player cannot be grabbed by a Raker. It cannot substitute a claw strike.

The required `player.body` field (v1, five booleans indicating which parts are intact) saves limb loss while alive and preserves it across loads and instance transitions. A missing field causes load to fail. Decapitation immediately enters the death and revival flow above. Severed limbs and bloodstains are temporary effects excluded from checkpoints. See the [character specification](../guides/character-modeling.md#player-five-cuts) for implementation scope.

### Footsteps

Each step sounds as the visible boot lands, so legs, speed, sound and water keep one rhythm. Walking, sprinting and crouching use different strides and levels. Water slows the player into a high-kneed wading stride with its own cadence. Only every third crouched shuffle is heard. A successful jump pushes off the surface underfoot. Landing after more than 0.3 seconds in the air adds one heavier step. Crawling drags fabric with distance travelled. Climbing sounds at the rung as the player moves relative to the ladder. A moving vehicle alone cannot trigger either contact. Sitting, flying and menu input produce no steps.

The material underfoot determines the recording. Trunk roads use asphalt. County roads, shoulders and gravel areas use gravel. Dirt roads, steep slopes and rocky areas use soil. Away from them, loose sand has a soft impact and a sliding tail. Gravel and ash patches use gravel and dirt respectively. Other terrain uses grass. Inside standing [tall grass](world.md#terrain-features-and-scattering) every step also rustles, at the level of the gait. The RV cabin uses wood, while the roof and exterior tread use metal. Untagged interior floors use concrete. In a [bunker pool](poi.md), splashes follow the same waterline as the slower movement. In a flooded room each sucking step also parts the film and sends a ripple from the boot that landed.

### Stamina

Player endurance limit is 100, below 15 cannot jump. Running out ends the sprint: after recovering past `STAMINA_EXHAUSTION_RECOVERY`, the player must release and press sprint again to run. Climbing and driving do not consume endurance.

### SAN (sanity)

SAN runs from 100 down into debt below zero. [PlayerSanity](../../player/player_sanity.gd) moves it by where the player is, in real time at any day length. Every rate is in [san_rates.tres](../../player/san_rates.tres), with units in [its script](../../player/san_rates.gd).

- **Falling:** slowest while driving by day, on a floor with power or in a powered station. Faster on foot by day, faster at night, fastest in an unlit bunker. Without a light it falls faster still, and in a bunker each floor down adds to it. Night driving wears it down more with the headlights off, whatever the cabin lights do. These losses stop at zero.
- **Shocks:** being chased adds a large loss and stops every recovery. The first sight of each corpse costs a fixed amount, the player's own included. It has to be on screen, in range, lit and not behind a wall. Shocks continue into debt.
- **Recovering up to half:** inside a parked RV with lit cabin and no missing or destroyed shell panel (open doors are fine), in the dispatch room of an online station, and in the [camp chair](#camp-chair). Above half, these places cost next to nothing.
- **Recovering beyond half:** the RV bed, by game hour with an optional skip of 1, 3 or 6 hours, and food. Hours pass only while every living player rests in a bed or a chair, and they pass for everyone.

Looking straight at the White apparition or seeing the [bronze statue](enemies.md#bronze-statue) can drain SAN below zero. The statue costs each viewer 12 points per second in addition to location and pursuit costs.

When SAN is below 20, short intermittent eye closure begins, input delay and walking deviation occur randomly, can overlap. The lower the SAN, including negative, the easier it is to occur, and the more likely to get stronger and longer effects. Short eye closure lasts about 0.12–0.85 seconds. Input delay occurs about 2.0–4.5 seconds, walking direction, RV turning and accelerating will be delayed about 0.42–0.95 seconds, gradually recover before the effect ends. Releasing the accelerator and braking immediately enters the original pedal response process. Walking deviation lasts about 1.1–3.4 seconds, walking and driving are affected by gradually increasing and decreasing offset, stronger effects may cause brief reverse turning. Eating energy bar recovers 12 points of SAN, beef jerky recovers 8 points, even when full, they can still be used to recover SAN. Return to 20 points to remove input delay and walking deviation.

When SAN is below 20, after normal blink or long eye closure, there is a chance to see negative image, black and white, over-saturation, spatial distortion, color separation or narrowed vision when opening eyes. Each occurrence selects 12–36 seconds of duration based on current SAN. After time runs out, the next eye opening will restore to normal or randomly switch to different effects. When close to 20, rarely occurs, the lower the SAN, the more likely it is to occur, get stronger or longer effects, or continue to the next. When SAN is 0, each eye opening has a 40.5% chance to start an effect from normal view, 35% chance to continue to the next effect when the effect expires. The screen will first display actual eye closure, then switch to visual effects. When SAN rises to 20, a short blink restores normal vision.

When SAN is 0 or negative, another random long eye closure occurs about 1.5–16 seconds. Long eye closure follows a truncated normal distribution, the lower the SAN, the more the distribution leans towards longer duration, approaching 16 seconds is still very rare. Long eye closure is removed when SAN rises to positive.

At zero and below, a driver also loses control of the RV at times. Input delay and drift start more often, the throttle can stay down for a moment after the foot lifts, the wheel can pull to one side, and a single shift attempt can grind and leave the gear unchanged. This also applies to direction changes with S or W. After a miss, the key keeps braking until the driver presses it again. These faults get more frequent with debt. The brake and handbrake always work, and braking frees a stuck throttle at once. Changing the pedal mapping clears buffered throttle from the previous gear. Random scares also come up faster: `PlayerSanity.strange_event_rate(player)` is the factor. The Black apparition's appearance timer uses it, and new random scares should too. SAN never kills by itself.

### Camp chair

The [camp chair](../../equipment/rest_chair.gd) is a large item that stands on the ground or on the RV floor. Tap E to sit and again to stand. The player can look around while seated, but held items are put away. Sitting restores stamina faster and raises SAN to half, faster than the lit RV does. Above half, sitting neither raises nor lowers it. A hit, a lost chair or a moving RV gets the player up.

When SAN is below 50%, recovery speed gradually slows down, negative values will continue to decrease recovery speed. When full stomach, SAN at 50%, 25%, 0% and −50% recovers 18, 11.25, 9 and 7.2 points per second respectively. When stomach is below 40%, reduce recovery speed by half.

White apparition SAN deduction implementation see [Enemies and Encounters](enemies.md#white-apparition-and-sanity).

### Hunger and Food

Satiety ranges from 0–100. Once the production world starts simulating, it drops from full to zero over 20 minutes of actual play time, independent of day/night speed and time commands. Skipping time in bed is the exception and consumes satiety for the hours skipped. Satiety stops during opening preparation, death, loading, and POI transition waits, and continues while driving, indoors, and in menus. Below 40%, stamina recovery drops from 18 to 9 points per second. Below 20%, sprinting is unavailable. The existing recovery delay, exhaustion threshold, and consumption still apply. At zero satiety the player loses 1 HP every 5 seconds and can starve without changing combat damage cooldown. Each body saves its own satiety and time remaining until the next HP loss. Uncontrolled bodies consume nothing, and newly printed or respawned bodies start full.

Select food and hold right mouse for the time in its item definition. Walking and crouching are allowed. Sprinting, jumping, injury, climbing, sitting, grabs, switching or dropping items, menus, placement, and transitions interrupt the hold and retain the food. Release and press again to retry.

The repair room stocks Canned Food (+40 satiety), Energy Bar (+20 satiety and +12 SAN), and Beef Jerky (+30 satiety and +8 SAN). Military Ration adds 70 satiety over a 4-second hold, Canned Peaches add 25 satiety and 20 SAN over 2 seconds, and Instant Coffee adds 5 satiety and boosts stamina recovery by 1.5× for 120 seconds over a 1-second hold. Coffee can be used at full satiety and refreshes the timer on repeat use. The boost multiplies the recovery rate after hunger and SAN adjustments. See [site loot tables](poi.md#site-loot-tables) for scavenging locations.

### Treatment

Medicine uses the same hold and interruption rules as food. With health missing, hold right mouse for 2 seconds with a Bandage, 4 seconds with a First Aid Kit, or 1 second with Painkillers. These restore 25% of maximum HP over 5 seconds, 70% over 10 seconds, and 30% over 60 seconds, respectively. Active treatments add together and continue through damage until they expire or health reaches maximum. Treatment leaves severed limbs as they are.

Saved fields see below <Survival Status>.

### Hunger and supply operations

FOOD decreases from 100 to 0 over 20 minutes of actual gameplay time. Below 40% stamina recovery is halved, below 20% prohibits sprinting, zeroing deducts 1 HP every 5 seconds. Satiety stays constant during preparation. After ignition it drops even while driving, indoors and in menus. Canned food, energy bar, and beef jerky respectively add 40/20/30, each one slot. Teaching warehouse has one each on the lower shelf of the first row on the right side near the reception room entrance, can also obtain at gas station and roadside rest stations. Switching printed bodies swaps hunger value, new printed and reborn bodies are full. Food and hunger status are saved in v7 checkpoint. Old files need to restart.

## Implementation contracts

- **Walking backwards** scales speed by `BACKPEDAL_SPEED_SCALE` in proportion to the backward part of the input and blocks sprint. Crawling is exempt. [Player](../../player/player.gd)
- **Falls** are judged on landing by the downward speed relative to the floor, expressed as free-fall height: free up to `FALL_SAFE_HEIGHT`, lethal from `FALL_FATAL_HEIGHT`. Teleports zero velocity, so they never charge. Riding the RV, or dropping back onto the one just left, is exempt. Leaving a moving RV also uses the `departure_*` values of the [handling profile](../../rv/handling_profile.gd); one landing charges the larger of the two, and nothing after a crash ejection has already charged that flight.

### Carry grip

The [carry overlay](../../player/player_carry_visual.gd) classifies ordinary one-handed items on equip. For WRAP it builds a target wrist frame from the cylinder axis and the palm direction in the carry frame. Arm IK solves against the palm offset in that frame. The item rolls around its shaft while keeping its authored tilt. The default palm contact sits below the shaft midpoint to leave room for the thumb. Each digit fits both phalanges to the shaft radius. The thumb presses from the near side, with limited axial twist at each joint. The flashlight uses its dedicated finger pose, authored grip, and beam alignment.

Tomato seeds rest between the thumb and the first two fingers. The painkiller blister uses a two-finger pinch on its empty end seal. The thumb and index oppose across the foil while the other three fingers curl toward the palm. The [packet grip](../../player/player_flat_grip.gd) samples the visible faces on equip or a change of hand. Its wrist and fingertip targets follow the held item throughout locomotion.

The pistol ammo box, energy bar, beef jerky, military ration and duct tape are held upright from the side (GRASP), the way a pack of cards is held. The front faces the player under the thumb, and the fingers reach around the back.

The tire patch kit, first aid kit, pharmacy bottles and tomatoes lie on the open palm (CRADLE). The item rests just above the glove's palm, in front of the raised cuff. In both grips each finger closes until it meets the item's bounds, and the thumb takes the nearest clear pose, so no part of the glove enters the item. A finger bends only slightly more than its neighbor, so none sticks up alone beside a narrow item.

The [first-person carry renderer](../../player/player_first_person_carry.gd) uses the same solved skeleton and item nodes through its offset camera. See the [item grip authoring contract](items.md#held-grip-authoring).

### Equipment UI movement

An open tablet or tool box locks movement input, jumps, climbing, item use, and gameplay shortcuts. Gravity and collision still apply and the player follows their RV support. POI transitions request a movement freeze while their destination loads. Closing a menu ignores input until every held key is released; a finished transition does not, so a held movement key keeps working, while a held E needs a new press to interact.

### Footstep implementation

`PlayerFootsteps` is the `Footsteps` child node added to Player in `_ready`. It plays a step when [player_locomotion_visual.gd](../../player/player_locomotion_visual.gd) emits `foot_planted`, at the clip phases where a boot lands. Clips play at the player’s own horizontal speed over the authored speed in `GAIT_SPEEDS`, so planted boots do not skate and standing on a moving RV is silent. Those speeds must match `GAITS` in the [clip builder](../../scripts/build_player_animations.py), and the wading ones must equal the dry speeds times `water_stride_scale`. Level differences are in `GAIN`. At each step it casts a ray down from the player origin to find the floor, passes the result to `FootstepSurface.classify`, and plays the material’s `SoundEvent` at the contact point. Sfx then routes to `Cabin` or `Exterior` by position.

`FootstepSurface.classify` checks material tags on the collider and its ancestors, then the RV cabin and exterior. On streamed ground, [road contact](world.md#implementation-contracts), graded gravel, trails, slope and rock take priority. `WorldField.soil_at` supplies the loose soil fractions. Half or more sand selects one of the [sand takes](../../assets/audio/player/README.md). Untagged building floors default to concrete.


### Survival Status

`PlayerSurvival` owns the controlled body's satiety, starvation progress, and SAN. `PlayerSanity` samples the situation four times a second and changes SAN on the same gameplay time. Anything that can hunt the player joins `Groups.PURSUERS` and answers `is_pursuing(player)`. Corpses already seen are remembered for the session and not saved. Survival checks opening preparation, POI transitions, and checkpoint staging/loading. `PlayerConsumables` tracks the slot, Item ID, and scene for one right-mouse press, validates the same item and the ability to use it, then consumes it before applying effects. The item's trusted scene definition supplies all values. Healing and the coffee bonus advance on player physics time and reset on respawn, body transfer, and checkpoint load. See the [save policy](saves.md#freeze-policy).

`RestFurniture` is the shared base of the bed and the chair: fixed, upright, one occupant, and at rest relative to the ground. `PlayerSitting` stands the player only on supported floor with a clear standing volume and an unblocked path from the seat, first where they came from. With no such place the player stays seated. A forced end looks farther, then leaves the player crouching at the seat.
