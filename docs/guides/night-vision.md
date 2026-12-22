# Grayscale dark adaptation and the distance curve

Grayscale display compares the native brightness of each pixel with the material reference brightness, using the same set of judgment for both daytime dark areas and midnight. Surfaces with sufficient native illumination retain color. The distance curve only limits how much grayscale can be added to light-deficient surfaces. The ambient light of outdoor environments at midnight is zero, with the default end color of the sky and fog being black. Near objects retain grayscale outlines, while distant lightless surfaces fade to black according to the curve. Flashlights, car lights, interior car lights, work lights, and distant lighting surfaces retain native color and occlusion. Execution, reload, and baking LUTs do not overwrite [Distance Curve](../../world/night_vision_curve.tres).

Select the production world `DarkAdaptation`, expand the Inspector's `profile`. Outdoor and outdoor test worlds use [Setting Resource](../../world/dark_adaptation_profile.tres), no longer placed in `WorldClock`; independent POIs use the dedicated indoor setting below:

| Field | Default | Purpose |
|---|---:|---|
| `distance_begin` | 0 m | Distance corresponding to Curve X＝0 |
| `distance_end` | 60 m | Distance corresponding to Curve X＝1. Must be greater than start distance |
| `curve` | The above Curve resource | Controls how much grayscale is added at each distance |
| `reference_energy` | 0.06 | Reference brightness. The larger it is, the brighter the details that dark areas can compensate |
| `dark_ratio` | 0.1 | The difference with `lit_ratio` determines the width of the smooth transition area |
| `lit_ratio` | 1.0 | When the proportion reaches this value, stop grayscale compensation. Must be greater than `dark_ratio` |

Lowering `lit_ratio` allows weaker lights to retain native color. Increasing it makes the compensation extend to brighter areas. Compensation smoothly fades to zero as native linear brightness increases. `reference_energy` sets the neutral reference base light and brightness limit.

## Edit control points and tangents

Open the Curve resource in FileSystem, expand the Inspector's curve editor. X is the proportion within the distance interval, Y is the amount of grayscale compensation retained: 1 retains all compensable grayscale details, 0 adds no grayscale compensation. For example, in the 0～60 m interval, X＝0.5 corresponds to 30 m. The point Y＝0.3 represents compensating 30% of the missing brightness at that location, without pressing the real light to 30%.

Adding or moving control points can adjust the attenuation position. Editing the tangents on either side of a point can separately control the speed of entering and leaving the point. To make the tail end fade to black slowly, add a control point close to the right side and flatten the tangent approaching Y＝0. The curve can first decrease and then increase, supporting non-monotonic shapes. Brightness sampling is limited to 0～1, and overflows beyond this range will not produce negative brightness or excessive brightness gain.

When the distance is less than the start value, use the left end value of the curve. When greater than the end value, use the right end value. The right end `(1, 0)` represents the end distance beyond which no grayscale compensation is applied. Objects and emissive materials illuminated by real lights are still visible. If the right end is greater than 0, distant areas will also retain grayscale adaptation. Previously, `1 - pow(smoothstep(0, 1, t), 0.85)` was used as the starting template. Currently, a saved custom curve is used, and it does not rebuild based on that formula.

Y controls the amount of grayscale compensation. Actual pixels are still affected by object materials, scene lighting, weather, and display settings. Areas already illuminated by real lights do not require the same amount of compensation, and the recognizability of dark objects must be checked in the game view.

## Short-range grayscale and darkness in instances

2026-11-03: The bunker, Megashelter, and duty stairwell share [Indoor Setting](../../world/instances/interior_dark_adaptation.tres), separated from outdoor profile/Curve. Indoor `reference_energy=0.06`, distance interval 0～5 m. Independent curve starts at 0.72, retaining 0.68 at 0.75 m, 0.52 at 1.5 m, 0.28 at 2.25 m, and zero from 3 m onwards. Near objects retain a darker grayscale outline, while lightless surfaces beyond three meters fade to black. Compared to the previous version, the distance range is restored to a shorter range, and the overall amount of grayscale compensation is reduced by 20%. This is an instant display compensation, which does not gradually brighten over time. Modifying the indoor setting does not affect the outdoor 60 m interval, 0.06 reference energy, and existing curves.

`BunkerLighting.create_environment()` creates a black background and zero environmental base light for all copies, turning off environmental reflection fill light. Native lights keep their own color. `FIXTURE_GAIN` raises their energy and `FIXTURE_ATTENUATION` sets the minimum falloff, for bright pools with dark corners. The maximum illumination radius is 7.5 m, with shadow and SSAO occlusion with at least 0.12 m light source size. The light tubes in the extinguished room also do not emit light. Neighboring room lights can enter through open doorways, while physical walls still block light. Flashlight main light path and battery life remain unchanged, relying on existing illuminated areas and shorter-range grayscale outlines when moving large objects.

The flashlight combines a narrower main beam with wider, dimmer `Beam/Spill` lighting. The scene occludes both. `Beam/HandBounce` is a faint short-range light that keeps the holder's arms visible. Keep the main beam's energy low enough that a pale wall a few metres away keeps its warm color and texture; the [lighting check](#manual-gpu-regression) fails when it clips. The main beam reaches 24 m, uses [inverse-square distance attenuation](https://docs.godotengine.org/en/stable/classes/class_spotlight3d.html#class-spotlight3d-property-spot-attenuation), and is neutral warm white at its center. The slightly warmer spill reaches 14 m and uses gentler distance falloff and lower surface-lighting energy to light volumetric fog smoothly near the flashlight head. Forward+ uses a radial-gradient projector to soften the transition at the edge of the main beam. Compatibility uses the spotlight’s native angular falloff. Each item has its own lens material, which emits only while the light is on. Turning off the main light also turns off the spill and the first-person copy. The original item alone accounts for battery drain.

## Reload in the playground

```console
uv run scripts/agent/launch-godot.py -- --log-file .godot/day-night-playground.log res://tests/playgrounds/day_night_playground.tscn
```

F1 cycles through morning/noon/evening/night, and fixes the time to observe natural light changes. After modifying the Curve, save first, then press K, and the playground will reload and apply the current `profile.curve.resource_path` immediately, even if the clock is stopped. When using saved resources, first point `profile.curve` to the file. K reloads the currently specified saved resource.

F8 is the 'Stop Execution' shortcut in the Godot editor, which ends the game when the editor starts, so K is used for reloading.

This playground loads `world/test_world.tscn`, sharing the default profile and Curve with the official outdoor world. Directly editing shared outdoor resources will affect both, while POI reads its own indoor settings. Changes made via Remote Inspector during execution must be saved to be retained.

## Manual GPU regression

```console
uv run scripts/agent/launch-godot.py -- --script res://tests/support/night_vision_lighting_checks.gd
```

This check requires a GPU, do not add `--headless`, and it is not part of the default core test procedure. Switching Compatibility can be added to the command with `--rendering-method gl_compatibility`; specifying Forward+ uses `--rendering-method forward_plus`.

Adding `-- --blend-only` after the command allows individual checks of brightness during gradual lighting enhancement, weak light color, strong light and emissive materials, and contact shadows in grayscale.

To check instance darkness and its differences from outdoors, append `-- --interior-only`. This uses the production indoor environment and profile to check faint grayscale at close range, full black at a distance, the production flashlight switching on and off, and isolation from outdoor settings.

The check covers consistency between day and night under fixed lighting, simultaneous lamp switching, official flashlight and car lights, native light color when the curve is 0, black materials, sky, shadows, thick fog obscuration, independent indoor, mirror, curve editing, and world transfer. Also check the car frame tilt/roll/displacement and mirror direction's first frame with clear object outlines to avoid trailing caused by the main image and grayscale reference being one frame behind. Simultaneously confirm that the native Environment and saved Curve file have not been modified. The material, car windows, and distant view still need to be viewed through the above playground.

## Rendering and limitations

Grayscale display only affects the 3D world, HUD and display preference brightness/contrast adjustments do not participate in light deficiency judgment. Independent POI uses its own native lighting and shorter, darker profile, using the same local dark adaptation algorithm. The clock only affects outdoor natural lighting. Natural fog may still obscure distant lights and objects, raindrops and water splashes directly accept scene lighting, no longer adjusting color by time period or using night black mask. Curves and profiles belong to the scene/resource configuration, no new save field is added.

When enabled, the system estimates the missing linear brightness using a neutral material reference image with the same posture and projection. For every unit of native brightness added, up to one unit of supplementary light is subtracted. It smoothly tapers off near `lit_ratio`, then multiplied by the distance curve. Faint native light color will tint part of the supplementary light. Brightness sufficient, curve value zero, or pixels corresponding to the sky retain the native image. The reference brightness upper limit is `reference_energy`, pure black material remains completely black.

The reference image uses a black background and distance fog, preserving the original distance fog and local/global volumetric fog obscuration, and disables the environment and GI lighting in global volumetric fog. The main image retains native lighting, fog scattering, material emission, and shadows. Forward+ references use the SSAO already enabled in the original view, Compatibility applies the original view's SSAO after compositing. The volumetric fog in official outdoor is disabled to accumulate time, allowing the flashlight and car light fog beams to update per frame. Glass and weather continue the transparent rendering process. Faint colored lighting may be softened in grayscale, low-resolution sampling of fog and complex transparent materials may also have differences.

Each active view has a reference geometry rendering with the same 3D zoom ratio once. The cost also includes daytime. The two side mirrors only update the reference when they refresh. The reference shares the world geometry, no additional game simulation or lighting shadow pass. Compatibility retains the native distance fog, both renderers use the same curve. After adjustment, check dark roads, light fixtures on/off, shadowed shadows, distant light sources, and car windows/mirrors simultaneously.

[File index](../README.md) · [Play and playground](playgrounds.md) · [Architecture](../../architecture.md)}
