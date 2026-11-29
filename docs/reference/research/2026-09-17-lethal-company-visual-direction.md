# Visual Style Comparison Between Lethal Company and ApocalypseRV

Date: 2026-09-17. Scope: Research, Visual Comparison, and Future Direction. This session did not modify the game visuals or gameplay.

## Conclusion

The recognizability of Lethal Company cannot be simplified to a 'bodycam filter'. Observing the official store preview footage, it is more appropriate to describe it as: **A low-resolution industrial world seen through a helmet visor, paired with strong chiaroscuro, rough edges, and material textures with visual characteristics.** This is the artistic summary of this study, not a publicly announced style name.

ApocalypseRV completed the previous round of low resolution, aged materials, cold gray fog, and model variants, but it still leans towards a 'low poly prototype with fog and dirt'. The main missing elements are model outlines, lighting composition, structural materials, and close-up presentation. Continuing to add more trees or full-screen noise will improve the visuals only marginally.

The original [Horror Atmosphere Study](lethal-company-horror-atmosphere.md) focused on gameplay and information decay, where 'approaching a damaged monitor or work equipment' is a metaphor for the experience, not evidence that the original work uses bodycam photography or a specific shader.

## I. Reference Sources and Evidence Boundaries

1. [Lethal Company Official Steam Page](https://store.steampowered.com/app/1966720/Lethal_Company/): This session actually examined the handheld signboards, dark industrial corridors, outdoor flashlights, large facilities, red cabinets, orange work uniforms, and terminal cabin footage in the official gallery, as well as the page's preview playback segment. The observation objects are official public materials, not player-modified high-resolution footage.
2. [Zeekerss Official Trailer](https://www.youtube.com/watch?v=m5RB0Ej1mFg): Confirmed the author's source. This session's dynamic observation was limited to the embedded Steam trailer segment, without completing frame-by-frame analysis or original gameplay measurement.
3. [Unrecord Official Steam Page](https://store.steampowered.com/app/2381520/Unrecord/): The developer clearly defines it as a police officer's bodycam perspective, and uses the visual illusion of recorded video as the artistic direction, which can be used to distinguish works that truly center around bodycam.
4. [Godot 4.6: Screen-reading Shaders](https://docs.godotengine.org/en/4.6/tutorials/shaders/screen-reading_shaders.html): Checked the current Compatibility technical limitations.

The following descriptions about the original work are limited to visible features. Since we have not obtained the original shaders or complete rendering settings, we do not claim to have confirmed its outline algorithm, internal resolution, color depth, fog algorithm, or post-processing parameters. The official gallery does not represent the same effect for every map, every version, or every weather condition.

## II. Is It a Bodycam Style?

**There is a shared feeling of 'viewing through equipment', but it is not the same visual goal.**

| Comparison | Common sensory goals of the bodycam direction | Features observed in Lethal Company |
|---|---|---|
| World Presentation | Making the imagery look like it was shot on-site | Clearly simplified geometry, rough materials, and imprecise outlines |
| Viewing Frame | Presence of camera lens, exposure, and movement | Black visor edges, tools and hands occupying the foreground, equipment-style HUD |
| Lighting and Shadow | The sense of photography can be a primary goal | Very dark backgrounds with few strong light sources, clear object color blocks contrasting with each other |
| Suitable for Borrowing | Moderate dark corners, limited visibility range | Visor feel, material dark edges, lighting contrast, industrial structure, and local light color |

The table is an artistic direction comparison, not a complete technical list of all bodycam games. Fish-eye, dynamic noise, strong shaking, and color distortion should not become the default for the next round. If the character does not have a helmet, it should not be forced to add thick helmet visors to mimic the original work. Compare the extreme weak dark corners and no visor versions first.

## III. Current Visual Differences

| Item | Current Issues | Suggested Direction |
|---|---|---|
| Lighting Composition | Outdoor large areas fall in the middle brightness of gray-brown. There are tree shadows, but the bright areas, shadows, and distant fog layers are still monotonous | Keep the foreground dark and blocked, leave the midground with walkable brightness, and let the distant area be taken over by fog to lose details. Use entrance lights or car lights to establish focus |
| Vegetation Outlines | Although the pine trees have variants, they still look like stacked pyramids at a glance. Shrubs look like smaller tree crowns | Break the complete layered shell, add crooked trunks, broken branches, crown gaps, and uneven branches, reducing the regular toy-like feel |
| Building Masses | The repair shop looks like a small hut in the screenshot, and the chimney and accessories have not yet formed a facility scale | Use a higher main facade, overhead pipes, deep porticos, and partial high walls to make the facility the visual subject of the route endpoint |
| Materials | The same paint peeling and noise distribution across many surfaces easily becomes uniform spots | First draw seams, panels, edge dark lines, large oil stains, then add small wear. Materials need to describe structure and usage traces |
| Close-up objects | Shape and edges still lean towards blocky prototypes, lighting identification is insufficient | Handheld tools, instruments, door frames first do outlines and material zoning. Use a small amount of dark edges and local highlights to create volume |
| Fog and light | Fog is mainly uniform distant graying, warm lights have a small influence range | Make bright lights recognizable on dark backgrounds, retain contrast in close-ups. Local glows first evaluate in the sample |
| Color | Most objects are pressed towards similar gray-green-brown tones | Retain functional emphasis colors: rust red cabinet, dark yellow warning, green instruments. RV maintains deep green/cream white identification |
| Image processing | Existing retro effects mainly involve sampled pixel grids, minor chromatic aberration and slight contrast | First improve the base image without effects, then compare resolution, dark curve and small edge effects |

### Program check results

- `world/outdoor_presentation.gd` already has about 540px high 3D scaling, and UI separation. Simply reducing resolution is not the main issue.
- `world/terrain/retro.gdshader` has a contrast coefficient of only 1.055, and uses `/100.0` to add fixed chromatic aberration. No discrete color gradients or geometric outlines. Cannot refer to the current minor chromatic aberration as the completed original work's entire rough rendering style.
- `world/industrial_art.gd` uses a shared paint-off texture and procedural noise to generate multiple material types, lacking seams, structure, and large-scale dirt based on object design.
- `world/terrain/forest_meshes.gd`'s tree canopy is still layered six-point ring and pointed top, explaining the repeated appearance of polygonal outlines in the image.
- The previous pass left the 3D art in instance interiors untouched, and indoor scenes disable the outdoor retro effect. If the target is the whole exploration experience, also account for consistency between indoor and outdoor styles.

## Four, the next round should first create a comparable art sample

Suggest first fix 'RV parking area → short forest path → repair shop entrance' as the sample, retain the same camera position and display size. Style establishment is needed before expanding to the procedural world. Do not again use adding trees and noise across the world as the main acceptance.

### Priority 1: Model outline and light and shadow

- Redo a small number of representative trees and shrubs, test outlines with gaps. Retain clear passage paths.
- Enhance the height volume of one entrance, door frame recess, pipelines, and awnings. Need to increase realistic identifiable structure, not only surface decoration.
- Fix three layers of brightness: dark foreground, mid-ground passage band, foggy distant background. The light at the entrance and inside the vehicle must have clear lit and unlit areas.
- Take a screenshot of the grayscale with normal lighting. If the color is removed and it's still a whole gray, first adjust the lighting and composition.

### Priority 2: Structured original materials

- Create four types of materials: metal panels, concrete, tree bark, needle leaves/decaying branches, each with different scales and wear distribution.
- Can use image_gen to generate original materials, but require large stains, structural dark lines, simplified color blocks, and restrained details. Do not again request realistic seamless dirt.
- Panel seams and edges can be completed through original textures, geometry, or local materials, first handle close-up equipment and entrance doors.
- The aging of materials itself still needs to be separated from durability damage, retain repair feedback.

### Priority 3: Limited image and camera presentation

- Compare the current situation, enhanced light and shadow version, then add a small amount of dark edges/angles version in the same scene. Change only one set of factors at a time.
- Low resolution remains optional, interactive text and UI remain clear. Native resolution also needs to be established.
- Dark edges should be prioritized for close-up tools and hard surfaces, not draw every leaf as a black line, avoid visual noise and performance waste.
- Helmet edges are only candidates when character setting is established. Do not use narrowing FOV or intense shaking to replace scene pressure.

### Compatibility limitations

Godot 4.6 official documentation states that screen normal/roughness textures only support Forward+, not Compatibility. Therefore, cannot directly use shaders on the internet that depend on `hint_normal_roughness_texture` for outlines, claiming they can be placed in the current project.

First evaluate dark lines within materials, few object geometric outlines, or alternatively test compatible depth edge solutions. These are pending candidates, not yet implemented, and cannot be used to determine that a renderer switch is necessary. The glows/halos in the official image and bright areas in fog cannot prove which volumetric lighting algorithm the original work uses.

## Five, acceptance methods and recommended decisions

1. Fix four viewpoints: highway, forest path, entrance, RV interior, maintain the same seed, position, and output size.
2. Simultaneously view native and retro versions. The native version should also be able to read the abandoned facilities and rough industrial style.
3. The scene must have a main dark area, a passable middle brightness, and a few bright focal points. Retain close-range item and threat identification.
4. Tree crowns should not look like repeated pyramids at a glance. Buildings must be identifiable by mass from a distance and have entrance layers up close.
5. After post-processing, the main style remains valid. Cannot rely on full-screen dirt to cover shape issues.
6. After the template is completed, measure frame time, vegetation transparent material cost, shadows, and new draw batches. No new performance tests were conducted this time.

**Recommended decision: first redo a model, material, and lighting for an entrance template, confirm it 'looks like' before expanding. Recorder/mask effects come later.** This document is a research recommendation and does not indicate that the next round of implementation has been confirmed or completed.
