# Rendering and restricted visibility

[Research index](README.md) · [Visual direction](visual-direction.md) · [Monster art](monster-art.md)

**A player can spot movement before recognizing a threat.** Lethal Company combines a small world image with a helmet in the foreground, local lights, and weather. ApocalypseRV already gets a similar separation between detection and recognition from terrain, fog, and the flashlight. The most useful question is how much time remains to act once the player recognizes the danger.

| Same road, earlier | Same road, later |
|---|---|
| ![A pale gap between the trees above the road](road-before.png) | ![A speaker-headed figure resolves in the gap](road-reveal.png) |

In these ApocalypseRV captures the near road edge stays readable in both frames. The gap in the trees provides a light background for the head and shoulders. The shape becomes recognizable before the surface material does. A darker tree directly behind the head could delay that moment even at the same fog density.

## How the world reaches the screen

| Layer | Lethal Company, serialized Unity assets | ApocalypseRV, default Godot settings |
|---|---|---|
| Scene image | MainCamera targets PlayerScreen at 860 × 520. Low and high variants are 620 × 350 and 970 × 580. All three store point filtering and one sample. | Automatic outdoor scaling caps height at 540 px. Indoors the viewport uses full size. MSAA and FXAA start off. |
| Framing | MainCamera stores a 66° field of view and near/far planes of 0.05 and 400 scene units. | Walking starts at 75° and driving at 80°. Players can adjust them separately. |
| Foreground | VisorCamera shares the target with a separate layer mask and is disabled in the inspected setup. The HUD helmet has rim, glass, condensation, crack, and grime meshes or materials. | Equipment and vehicle geometry can occupy the foreground. There is no permanent helmet border. |
| Interface | Systems/UI/UICamera has no explicit render texture target. | The interface stays at window resolution when 3D resolution drops. |

At 1920 × 1080, automatic ApocalypseRV rendering gives 960 × 540 outdoors and 1920 × 1080 indoors. That is four times as many scene pixels inside. At 3840 × 2160 the ratio rises to sixteen. Fine edge detail can therefore change markedly at a bunker entrance. Pixel count alone cannot predict frame time, final image sharpness, or how large a monster appears.

The Lethal Company targets have different aspect ratios. Their dimensions alone cannot establish final cropping or stretching. The sample count does not settle post-process anti-aliasing. The camera's far plane says how far geometry can be drawn, not how far players can see through fog.

See [graphics settings](../../../../core/game_settings.gd), [player camera](../../../../player/player.gd), and the [outdoor grade](../../../../world/terrain/retro.gdshader). The grade preserves faint shadows. Lower resolution comes from viewport scaling. Injury and sanity effects have separate inputs.

## Which effects belong to which situation?

Lethal Company's level3 scene links Unity High Definition Render Pipeline (HDRP) volumes to distinct profiles. Following those references gives stronger evidence than searching for shader names across the whole installation.

| Scene object | Selected components in its referenced profile | What the distinction tells us |
|---|---|---|
| VolumeMain | Exposure, tonemapping, fog, bloom, contact shadows, ambient occlusion, color curves, depth of field | These are candidates for shaping the base image. |
| BlackSkyVolume | Sky, fog, clouds, shadow settings in InsideFactorySkyVolume | Interior atmosphere has a separate configuration. |
| ScanVolume | Vignette, projection, lens distortion, motion blur, exposure | Scanning has its own presentation controls. |
| InsanityFilter | Chromatic aberration, vignette, lens distortion, depth of field, color curves | Distortion can be associated with player state. |
| Radar camera volume | Film grain and lens distortion among other components | Finding grain on a monitor profile gives no evidence for permanent grain on the player's view. |

A profile lists available overrides. Component activity, parameter overrides, volume weights, camera masks, and runtime transitions determine the result. A permanent fisheye or noise filter would be a speculative interpretation of this evidence.

## Darkness and the flashlight

![A red wall light draws attention to the center while a figure stands at the left edge of the doorway](bunker.png)

In this ApocalypseRV bunker the bright red fixture draws the eye to the middle. The figure on the left remains legible against the wall. This gives the player a reason to sweep the beam sideways. Raising all shadows would reveal the figure earlier and flatten the difference between searching and looking straight ahead.

| Light | Authored range | Authored cone |
|---|---:|---:|
| Lethal Company BBFlashlight | 17 scene units | 55.4° full angle |
| Lethal Company FlashlightItem | 55 scene units | 73° full angle |
| ApocalypseRV Beam | 24 m | 19° half-angle, 38° full |
| ApocalypseRV Spill | 14 m | 43° half-angle, 86° full |

Unity's two flashlight prefabs have matching lights under the player's HelmetLights. Both prefabs also contain an 8-unit point glow. The player has a separate NightVision point light with a 10.25-unit range. These settings do not give measured recognition distances or prove when each light switches on.

The [ApocalypseRV flashlight](../../../../props/flashlight.tscn) combines a narrow core, a wider near spill, and a 1.2 m hand bounce. Aiming should matter more beyond the spill. Range, falloff, shadows, surface color, and fog all affect whether a target is readable.

ApocalypseRV also compares scene luminance with a [reference view](../../../../world/night_vision_effect.gd). The [shader](../../../../world/night_vision.gdshader) lifts underlit surfaces and leaves sufficiently lit ones alone. The [profile](../../../../world/dark_adaptation_profile.gd) maps 0–60 m onto the [curve](../../../../world/night_vision_curve.tres). The curve first reaches zero at 0.5271, about **31.6 m**, then stays there. This is where the default extra fill ends. A lit sign can remain visible much farther away.

## Fog, cover, and fair encounters

Lethal Company has local volumetric fog objects under weather, the ship's fog exclusion zone, a steam valve, enemy smoke, and the cruiser's headlights. The placement supports local variation. The names alone cannot quantify extinction, prove a fixed visibility radius, or establish enemy perception rules.

ApocalypseRV uses three separate constraints.

1. **Cover** cuts individual sight lines. A bend, ridge, tree trunk, or door can hide a whole body while leaving a route visible. The [GDD](../../../../GDD.md) calls for intermittent views through vegetation.
2. **Atmosphere** reduces contrast across distance. The [profile](../../../../world/world_atmosphere_profile.gd) starts landscape fog at 24 m under overcast skies or 64 m in clear weather, with a 230 m endpoint. Full light, medium, and heavy fog target endpoints of 150, 110, and 38 m respectively. The [world clock](../../../../world/world_clock.gd) also caps the endpoint according to completed scenery. Dust and transitions can change the result.
3. **Encounter logic** checks visibility independently. [Pressure spawns](../../../../world/pressure_spawns.gd) can use the fog boundary only when depth fog is effectively opaque. Every bounding-box corner must lie more than 10 m beyond that boundary along the camera axis for this test to pass. The [crawler encounter](../../../../world/crawler_encounter.gd) checks several silhouette points for concealment and requires a reveal point inside 87% of the fog endpoint, in frame, with clear sight and beam exposure when applicable.

These tests answer different questions. A safe hidden spawn does not guarantee a readable reveal. Changing fog can affect both encounter placement and the warning time available to a driver.

## What to test first

Keep the seed, route, time, camera, and monster movement fixed. Record the first frame where a player reports movement, correctly names the threat, and can still choose an escape. Record wrong identifications as well as time. Use fresh observers or vary trial order to reduce memorization.

| Trial | Change one variable | Decision criterion |
|---|---|---|
| Roadside giant | Move the background from pale sky to dense trees at the same fog setting. | If recognition collapses while detection stays stable, improve silhouette contrast or sight lines first. |
| Bunker doorway | Compare native resolution with a 540 px scene at the same FOV and exposure. | Keep enough detail to tell a reachable door, a pickup, and a hand from the background. |
| Dark corridor | Compare beam off and on around the 14 m spill and 24 m core limits. | A sweep should reveal useful information while nearby footing remains readable without it. |
| Driving in fog | Repeat the same approach in clear and heavy fog at the same speed. | Compare time from recognition to contact against measured braking or turning time. Flag any visible spawn. |

These are research proposals. No rendering preset or encounter rule changed.

## Evidence and limits

The Unity observations come from read-only inspection of Steam build 22825947, including level3, sharedassets0, 1, 3, and 17. Camera targets, light hierarchies, and volume profile references were checked with UnityPy. The [earlier visual study](visual-direction.md) covers public footage. No live Unity frame capture, GPU trace, or timed player study was performed.

ApocalypseRV code was inspected at fe065045. The three thumbnails come from existing dispatch demo captures (07a_giant_walks_90, 07a_giant_walks_60, and 03c_stand_off). They illustrate composition only. Their labels do not establish measured distances or current performance.
