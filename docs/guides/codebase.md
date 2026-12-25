# Program and Asset Directory Guide

This guide is an entry point for finding files, tracking resource dependencies, and organizing directories. Game operation see [README](../../README.md), execution period ownership and data flow see [architecture](../../architecture.md).

## Trace the program from the entry point

`project.godot` points to `title/title_screen.tscn`, which starts `world/main_world.tscn` (`test_world.tscn` is reserved for legacy playground), and registers `rv/checkpoint.gd` as Checkpoint autoload. The `ext_resource` in the scene links scripts, sub-scenes, and resources. GDScript will also load resources via `load`/`preload` or scene path. Before modifying paths, check scene references and path strings in the code.

| Directory | Main Responsibility | Entry Example |
|---|---|---|
| `core/` | Shared Contract, Support, Identifier, Save Scene Whitelist | `save_scene_catalog.gd`, `rv_support.gd` |
| `player/` | Player Movement, Climbing, Interaction, Inventory and Appearance | `player.tscn` |
| `enemies/` | Raker, Shared Monster Behavior, Target Selection, Pursuit and Attack | `raker.tscn`, `monster.gd` |
| `props/` | Shared Item Base Class and Ground/Inventory Items | `item.gd`, Item Scene |
| `title/` | Main Menu, Failure Screen and the Start of a Run | `title_screen.tscn` |
| `rv/` | Chassis, Tires, Vehicle Condition, Built-in Energy Management, Checkpoints and RV Visuals | `new_rv.tscn`, `chassis.tscn`, `vehicle_energy.gd` |
| `equipment/` | Item Function Scripts and Scenes, and Independent Vehicle Shell Structure | `scrapper.gd`, `crafting_station.gd`, Each Scene |
| `world/` | Main World, Terrain Streaming, POI, Building and Interior Generation | `main_world.tscn`, `starting_shelter/`, `terrain/`, `instances/` |
| `assets/` | Runtime Textures, Models, Icons and Materials | README and Import Settings next to Models |
| `art_source/` | Blender Sources for Rebuildable Assets, Production Scripts and Review Images | Raker Versions and Player Animation Sources |
| `scripts/` | Asset Setup, Performance Testing, Replay and Unified Testing Entry; `agent/` holds proxy tools (including any scene review images), `blender/` holds shared Blender audit | `test.py` |
| `tests/` | Root layer `test_*.gd` automatic testing, `support/` shared contract and fixtures, `playgrounds/` manual testing field and art research | `main_scene_smoke.gd` |
| `docs/` | System Documents, Guides, Plans and References. No historical retention | [Documentation Index](../README.md) |

`world/building_kit/`, `world/poi_kit/`, `world/roadside_kit/`, and `world/roadside_pois/` hold content authoring assets. Assemble new buildings from shared parts in `world/building_kit/`. Definitions, generators, or playgrounds can load scenes dynamically. `rv/legacy/`, `world/art_sample/`, and `assets/materials/style_sample/` still serve as examples or references. The main scene does not reference standalone `tests/*playground.tscn` scenes. Run them directly as described in the [playground guide](playgrounds.md).

Model import usage see [Model Entry](../../assets/models/README.md), source and licensing information are noted in each asset README when needed. Props waiting for a generated model are listed in the [image-to-3D queue](image-to-3d-workflow.md#model-requests).

## Resources and Save Format

- `res://` path and Godot UID are reference entry points. When moving or deleting scenes, scripts, check both. The `.gd.uid`/`.import` files paired with still used scripts/assets should be retained.
- `SaveSceneCatalog` loads general equipment and items from the whitelist based on save scene path. Vehicle structure is built from `RVStructureSlots` type directory. Formal floor grid and collision are fixed in `rv/chassis.tscn`, weight is included in the chassis, and not part of destructible or construction structure slots.
- `props/item.gd` is the only movable base class; `core/item_definition.gd` centralizes item definitions, `core/item_state.gd` validates all ownership domain states, `core/item_mount.gd` manages fixed support and drop. Original Prop/Equipment base classes have been removed, no longer split inventory, recycling or world save by these two types.
- `Checkpoint` and `VehicleSnapshot` only accept current versions. Versions and save paths are based on `rv/checkpoint.gd` (`VERSION`, `PATH`), `rv/vehicle_snapshot.gd` (`VERSION`)and `world/terrain/world_profile.gd` (`generation_version`), only support shelter formal worlds and current courses/room types. Old formats and old paths are not supported, no migration provided. Structure, durability, breakage and door angles are saved independently. Item support clearly distinguishes chassis, Item ID, structure slots and static scene anchor points.
- Structure directory includes normal `rv_ceiling` and left-side opening `rv_ceiling_hatch`, both can be inserted into `roof_0`/`roof_1`/`roof_2`; total layout eleven slots, roof each piece 50 kg/120 HP. Snapshot v6 only accepts current eleven slots. Old floor/single roof data not converted.
- `art_source/` and setup scripts save editable sources. Images or models not directly referenced by the main scene may also be import sources or display field assets.

## Organization and Verification

When adding new game behaviors, place the scene in the module that owns the behavior. Shared pure logic goes to `core/`, official assets go to `assets/`, rebuildable sources go to `art_source/`. Automated testing goes to `tests/` root layer, manual testing field goes to `tests/playgrounds/`. Documents are placed in system documents, guides or plans according to the rules of [Index](../README.md); unused documents are deleted directly.

Before deleting a file, check its `res://` path, UID, `class_name`, scene `ext_resource` entries, paths assembled dynamically in code, save whitelist, structure type catalog, tests, and production scripts. Check that current saves and active playgrounds have no dependency on it. Remove unused files, then start from a clean import.

```console
uv run scripts/test.py
```

Runner defaults to importing resources, executing all root layer `tests/test_*.gd` and checking the official main scene startup, stopping at the first failure. Related partial changes use `--test-filter` to select the smallest meaningful scope, commands and override limits see [Test Guide](../../tests/README.md). The tool discovers the installed Godot executable. Use `--godot '<Godot path>'` to override it. Logs in `.godot/test-logs/`. When involving visuals or physics, choose a scene according to [Showcase Guide](playgrounds.md) for in-machine checks.
