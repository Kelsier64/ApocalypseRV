# Building models and entrance design

[Research index](README.md) · [Interior layouts](interiors.md) · [Visibility](rendering-visibility.md)

**The useful comparison is between what a driver can recognize at a distance and what a person examines at the door.** In the Vow factory sample, one entrance door leaf has more triangles than the two sampled building shells combined. The door carries several materials that can separate moving parts from the frame. At a distance, a tower and chimney contribute a much larger change to the skyline.

## What the models contain

These are selected renderers from Unity level6, under Models2VowFactory and the separate entrance containers. Each row covers only the named piece.

| Piece | Triangles | Material evidence |
|---|---:|---|
| RoofDome | 66 | WhitePipe |
| SmokeStackBig | 158 | Cement2 |
| TowerSmall | 248 | WhitePipe and CatwalkGrate |
| BuildingShort | 300 | FactoryRoofA and Cement2Dark |
| BuildingLong | 316 | BrickWallB and BrickWallA |
| One SteelDoorFake/DoorMesh | 808 | Seven slots including metal, hinge, rubber, glass, and bolt |
| Hinges for one leaf | 140 | Hinge and Bolt |
| FireExitDoor/Cube.001 | 856 | Red door, shiny steel, white handle |
| FireExitDoor/Cube.002 | 28 | Red frame |

The entrance assembly has two door leaves. Each also has two 97-triangle cylinder children. A player facing the door can use frame depth, hinge placement and a contrasting handle as orientation cues. The red exit has a distinct material family even though both entrances serve transitions. Material names support this interpretation but do not establish how bright the door appears in fog.

The pipe kit shows another way to spend detail. In level5 the straight section uses 606 triangles, the elbow 658 and the support 852. Repeating straight sections gives a direction to follow. An elbow or a support can mark a turn. A useful experiment would be to see whether players can follow a pipe back from the far side of a building without the entrance in view.

## Comparison with ApocalypseRV

| Viewing distance | Existing project feature | What to check |
|---|---|---|
| Across the road | The [shelter plan](../../../../world/megashelter/megashelter_plan.gd) selects stepped, silo, flak, top-heavy, or twin [masses](../../../../world/megashelter/megashelter_families.gd). | In fog, can a driver recognize a relay site before the small rooftop equipment appears? Can they distinguish the site from its operational state? |
| Approaching on foot | The [bunker entrance](../../../../world/poi_kit/exteriors/bunker_entrance.gd) cuts a portal into a mound, with retaining wings, a caged lamp, and a seeded blast door. | Compare a collapsed wing and an intact one. From an oblique approach, can players find the open approach without mistaking a vent or damaged wall for the entrance? |
| At the threshold | The [modular shelter](../../../../world/megashelter/modular_megashelter.gd) places the entrance and return point from its plan. | After leaving with a bulky item, can players recover the direction of their parked RV from the apron, tower and road? |

Keep one stable entrance cue across variants. Vary the skyline and the approach to make individual sites memorable. Preserve the distinction between the always-lit bunker portal and relay status lights. A lit entrance alone should not imply that the interior has power.

## Measurement boundaries

Read-only UnityPy inspection of Steam build 22825947. The sample checks the serialized GameObject ancestor chain and MeshRenderer enabled flag. For a static batch, count only the renderer's assigned submeshes starting at firstSubMesh for subMeshCount entries. Divide triangle index counts by three. BuildingLong references a combined mesh containing 376 triangles, of which its renderer uses 316. Counting the whole mesh at every reference would overstate the cost.

A further check found FactoryHouse (5,938 triangles) in eleven level files under ModelsIntroScene. All eleven failed the serialized active-hierarchy or renderer-enabled check. File repetition cannot establish how many locations actually show the building. Runtime activation, occlusion, LOD selection, draw calls and on-screen colors were not measured. The ApocalypseRV comparison uses revision 8f66475c. The proposed observations are playtest questions.
