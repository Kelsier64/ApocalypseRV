# Monster art in Lethal Company and ApocalypseRV

[Research index](README.md) · [Enemy behavior](../../../systems/enemies.md) · [Environment](../../../systems/environment.md)

The strongest difference in the samples is how much shape each monster conveys with a small mesh. The Forest Keeper uses 5,586 triangles at its highest inspected detail level. Slender Speaker uses 38,966, yet its three loudspeakers and the gaps between its arms and torso carry most of its identity in fog. Both games use 2,048 × 2,048 color textures on these examples.

## What players can recognize

| Encounter | Visual observation | Implication for ApocalypseRV |
|---|---|---|
| A figure across a foggy road | Forest Keeper reads as a broad mass. Slender Speaker has a narrow frame crowned by three speakers. The lighthouse giant shares the tall frame. | Check whether players can distinguish the two giants before the searchlight turns toward them. The outline of the head matters most here. |
| A threat in a bunker doorway | Thumper's low body and supporting arms define its posture. Raker's forward neck, hunched shoulders, and split claws become clearer as it approaches. | Raker and Crawler share a mesh. Test how soon their poses separate them when a doorway hides the lower body. |
| An ordinary prop starts moving | Jester combines a toy box, crank, legs, and an oversized jaw. Barrel Man initially resembles a blue oil barrel. | Keep the disguise convincing while idle. Judge the transition by the first instant the legs become visible. |
| A close attack | Eyeless Dog concentrates attention on the jaw and teeth. Raker has articulated fingers, a modeled mouth, and a mottled surface across the torso. | Preserve the hands and bite during simplification. Check whether quieter skin texture draws attention toward those moving parts. |

The recurring industrial equipment gives ApocalypseRV a distinct theme. A loudspeaker broadcasts, a searchlight searches, and a barrel can explode. Those familiar functions give players clues about danger even when fog or darkness hides the body.

## Geometry measurements

The Lethal Company sample comes from the local Steam installation, build 22825947. For each named Unity renderer, follow its mesh reference in sharedassets1.assets and sum the submesh index counts divided by three. Exclude scan markers, map dots, and alternate detail levels from the same total. LOD means level of detail.

| Monster | Included geometry | Triangles |
|---|---|---:|
| Hoarding Bug | Cube and Cube.001 only | 1,256 |
| Eyeless Dog | ToothDogBody and both tooth rows | 1,320 |
| Nutcracker | LOD0 body, excluding gun | 2,552 |
| Thumper | CrawlerModel/Cube.002 | 2,924 |
| Coil-Head | SpringMan body and head | 3,646 |
| Jester | Main body, lid, crank, upper and lower jaws | 3,748 |
| Forest Keeper | BodyLOD0 | 5,586 |
| Bracken | FlowermanModel/LOD1 only | 6,280 |

Forest Keeper has separate meshes of 2,277 and 788 triangles at LOD1 and LOD2. Adding those to the near mesh would overstate the geometry used at one distance.

For ApocalypseRV at Git revision d1878489, sum the index accessor counts across all mesh primitives in each source GLB and divide by three. The counts describe source assets before Godot selects detail levels.

| Monster | GLB under assets/models | Triangles |
|---|---|---:|
| Raker and Crawler | raker/raker.glb, shared | 34,068 |
| Lighthouse giant | lighthouse_giant/lighthouse_giant.glb | 34,636 |
| Slender Speaker | slender_speaker/slender_speaker_rigged.glb | 38,966 |
| Barrel Man | barrel_man/barrel_man.glb | 42,846 |

Raker has about 11.7 times the sampled Thumper geometry. Slender Speaker has about 7 times the Forest Keeper LOD0 geometry. The inclusion rules differ between engines. These ratios describe asset complexity and cannot predict frame time.

## Texture and screen resolution

The inspected color textures for Coil-Head, Eyeless Dog, Forest Keeper, Thumper, Jester, Nutcracker, and Hoarding Bug all measure 2,048 × 2,048. The [Raker](../../../../assets/models/raker/README.md) body and both [Slender Speaker](../../../../assets/models/slender_speaker/README.md) color atlases match that size.

Coil-Head has a pale base with isolated dark marks. Jester uses large purple and yellow panels. Raker spreads gray-brown mottling over much of the skin. Slender Speaker uses separate body and equipment maps, with [clearcoat on oily surfaces](../../../../assets/models/slender_speaker/import_materials.gd). The distribution of contrast explains why equally sized textures can read differently.

The serialized Unity main camera references PlayerScreen at 860 × 520. The installation also contains 620 × 350 and 970 × 580 variants. [ApocalypseRV's automatic scaling](../../../../core/game_settings.gd) caps outdoor 3D rendering at 540 pixels high and uses full viewport resolution indoors. A close indoor encounter can therefore expose much more surface detail than a roadside sighting.

The comparison used local asset inspection and existing ApocalypseRV captures. Live Lethal Company camera switching, post-processing, animation timing, and GPU cost were not measured.

## Suggested comparison

Use the same camera, pose, lighting, and distance for each pair. First compare a simplified mesh with the original texture. Then keep the original mesh and reduce background texture contrast. This separates the effect of shape from surface detail.

For an initial experiment, try 3,000–6,000 triangles for an ordinary humanoid, 6,000–12,000 for close encounters, and 5,000–10,000 for a distant giant. These are exploratory ranges. Check the silhouette through fog, joint deformation during movement, and the mouth and hands during a grab before adopting any budget.
