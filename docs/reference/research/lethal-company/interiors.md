# Interior generation, landmarks, and escape routes

[Research index](README.md) · [Building models](buildings.md) · [ApocalypseRV interior rules](../../../systems/poi.md)

**A branching dungeon can still give a fleeing player only one route home.** All 100 sampled ApocalypseRV bunker layouts had a single simple path between each pair of rooms. Lethal Company provides useful examples of how a room can communicate its identity, how furniture can change individual sight lines, and how entrances can be separated from room generation. The Unity data does not tell us how often its generated levels contain loops.

## Three kinds of interior

The Lethal Company installation contains five DunGen flow assets. Three carry Level1 names (Level1Flow, Level1Flow3Exits, Level1FlowExtraLarge), plus Level2Flow and Level3Flow. The 19 TileSet assets include start rooms, hallway sets, branch caps, maze, tunnel, cave entrance, cave branch and end sets. These labels describe authored options. They do not establish which options are selected in a particular run.

| Family | Evidence in room hierarchies | Reading the space |
|---|---|---|
| Industrial facility | Catwalk stairs and kill triggers, server racks and cables, storage shelving and pipes | A change from floor to grating or a rack-lined aisle can identify a route when wall finishes repeat. A visible destination may still require a detour. |
| Manor | Library shelf arrangements, a stair room, kitchen tables, a bedroom pair, and wide opening sockets | Room purpose can be remembered as a sequence. A player can retrace a route through the kitchen and library even when the corridors look alike. |
| Mines and caves | Elevator connector, minecart and pipe sets, split tunnels, cave ramps, water, partial and total blockers | The transition from engineered tunnel to rock gives a broad sense of location. A fork, change in elevation or waterline can narrow it down. |

## How variation fits inside a room

In sharedassets3.assets, 67 distinct Tile roots had 308 Doorway components. Thirty roots had four each. Seven had one each. A socket is a possible connection. A generated room can use fewer exits or close openings with blockers. The socket assets include NormalDoor, Level2WideDoor, TunnelDoor, CaveDoorBig and CaveDoorSmall.

| Tile root | Doorway | LocalPropSet | RandomScrapSpawn | What stands out |
|---|---:|---:|---:|---|
| StartRoom | 4 | 0 | 0 | Entrance and obstacle geometry |
| 4x4ServerRoomTile | 2 | 2 | 1 | Rack rows and cables |
| SmallStorageTile | 6 | 8 | 3 | Shelf props and pipe runs |
| LibraryTile | 7 | 10 | 1 | Center, side and upper shelf groups |
| KitchenTile | 6 | 4 | 5 | Table arrangements with spawn markers |
| MineshaftStartTile | 3 | 2 | 0 | Entrance props and minecarts |
| TunnelSplit | 4 | 10 | 3 | Wall-specific prop groups |
| CaveWaterTile | 6 | 0 | 1 | Partial and total blockers |

Across these roots, 54 had local prop sets and 54 had scrap markers. Those are separate counts. A library can have many furnishing choices and only one scrap marker. A kitchen can offer several candidate loot positions within fewer arrangements. The counts cannot predict loot yield. Furniture density alone gives a weak clue about the value of searching a room.

The exterior scene also carries separate EntranceTeleport components. Level6 contains A and B, while level9 contains A through D. This offers a distinct design question from corridor loops. An alternate exit changes where the player emerges outdoors. A loop inside lets the player bypass a blocked corridor and still return to the same door.

## ApocalypseRV bunker sample

![Generated room graph for seed 2 showing the collapsed connection and the open route](bunker-seed-2.png)

Seed 2 has 31 rooms on one floor. Rooms 13 and 15 are adjacent. Their shared connection is collapsed, so the open route passes through 11 and 7. If a threat holds room 11, a player in room 13 cannot bypass it through 15. Numbers are room indices. The drawing uses rotated room origins and straight links, so it omits walls, furniture, and actual walking distances.

| Metric across seeds 1–100 | Minimum | Median | Maximum | Mean |
|---|---:|---:|---:|---:|
| Rooms including entry | 30 | 41 | 60 | 43.30 |
| Floors | 1 | 2 | 3 | 1.86 |
| Dead ends excluding entry | 9 | 15 | 22 | 15.05 |
| Junctions with at least three links, including entry | 4 | 11 | 17 | 10.82 |
| Most doors on a shortest route from entry | 6 | 10 | 16 | 9.79 |
| Independent cycles after collapse | 0 | 0 | 0 | 0 |

The [catalog](../../../../world/instances/catalog/bunker.tres) supplies 18 definitions including the entry and three stair designs. [InteriorLayout](../../../../world/instances/interior_layout.gd) grows rooms from free sockets, attempts to join compatible sockets that line up, then retires one redundant connection if available. In 87 samples no loop closed. In 13 a loop closed and became the collapse. All sampled layouts reached their target room count and passed layout validation.

This result limits what changing the collapse rule alone could do. Preserving every redundant connection would give 13 of these 100 layouts a loop. To make alternate routes more common, the placement step would also need to create more opportunities for sockets to meet. The sample does not imply that every possible seed is a tree.

The [content generator](../../../../world/instances/interior_content_generator.gd) uses shortest paths weighted by room-origin distances for loot depth. The table counts door crossings instead. A long hall and a short passage each add one crossing. A new shortcut could change the deepest eligible room, patrol choices, or the difficulty of hauling a large item back.

## What to compare in play

1. **Route memory.** Keep the layout fixed. Change only the arrangement of tall objects at junctions. Ask returning players which landmark they used and count wrong turns. Distinguish a missed landmark from a deliberately blocked route.
2. **Escape choice.** Compare seed 2 with its 13–15 link open and closed. Start with identical loot and enemy placement to isolate the route change. Then allow the content generator to recompute its distances and check what moved.
3. **Cost of another exit.** Compare reaching the original entrance through a shortcut with emerging at a second exterior door. Count the time exposed outdoors while carrying loot back to the RV. A shorter indoor path can still produce a riskier return.

These comparisons remain proposals. No generator or encounter rule changed.

## Method and limits

UnityPy read the local Steam build 22825947. Counts use component class names and complete hierarchy roots under sharedassets3.assets, excluding seven scene Tile components in level4. The room sets describe authored content, including variants and potentially unused objects. No live Lethal Company layouts were sampled. The family interpretations are visual and navigation hypotheses.

For ApocalypseRV revision 8f66475c, run Godot 4.7.2 headlessly and call InteriorLayout.generate(seed) with default arguments for each integer from 1 through 100. Validate each result. Treat active links as undirected edges, traverse from room 0 and verify every room is reached. Count independent cycles as links minus rooms plus one. Count retired links separately using collapses. This covers the generated bunker graph before [service transitions](../../../../world/instances/poi_interior.gd), hazards, physical navigation, or player movement.
