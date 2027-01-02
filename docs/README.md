# Documentation index

Use the code as the source of truth for current behavior. The docs cover what the code cannot convey directly, including design intent, rules that span files, authoring workflows, and unfinished work.

## Find the right document

| Need | Document |
|---|---|
| Launching the game, controls, and terminal commands | [README](../README.md) |
| Design intent, player-facing rules, and unimplemented directions | [GDD](../GDD.md) |
| Module responsibilities, state ownership, shared contracts, and known limitations | [Architecture](../architecture.md) |
| Current features, tuning, and implementation for one system | [Systems](#systems) |
| How to make or operate something | [Guides](#guides) |
| Work in progress, pending hands-on checks, and backlog | [Plan index](plans/README.md) |
| Unfixed bugs, crashes, and flaky tests | [Known issues](../ISSUES.md) |
| Automated test coverage and commands | [Test README](../tests/README.md) |
| Project rules for agents | [CLAUDE.md](../CLAUDE.md), [AGENTS.md](../AGENTS.md) |

## Systems

Each system has one file with three sections (Features, Rules and values, and Implementation contracts). Read the relevant file before changing a system.

| Document | Scope |
|---|---|
| [Title and failure screen](systems/title.md) | Main menu, unit printing, commands, rare events, the start of a run, lost runs and the unit history |
| [Opening](systems/opening.md) | Seeded station pair, print-bed wake and first engine start |
| [Player](systems/player.md) | Movement, stamina, health and death, dismemberment, hunger, SAN, and body printing |
| [Items](systems/items.md) | Item contracts, inventory, fixed placement and support, storage, and held items |
| [Item catalog](systems/item-catalog.md) | Generated item stats, recipes, salvage yields, save registrations, and icons |
| [RV](systems/rv.md) | Chassis, driving, tires, engine, body panels, construction, and vehicle damage |
| [Economy](systems/economy.md) | Fuel, power, materials, salvage, crafting, recipes, and onboard tablet |
| [World](systems/world.md) | World entry points, generation, roads and terrain, streaming, detail layers, and highway generation |
| [POI](systems/poi.md) | Gas stations, roadside and off-road sites, bunkers, Megashelters, and instance transitions |
| [Enemies](systems/enemies.md) | Raker, Barrel Man, Slender Speaker, lighthouse giant, white apparition, climbing onto the RV, target selection, and route pressure |
| [Environment](systems/environment.md) | Day and night, weather, fog, dark adaptation, art direction, HUD, and settings |
| [Dispatch](systems/dispatch.md) | Supervisor quota, relay station demands, strikes and the supervisor's list |
| [Co-op](systems/coop.md) | Sessions, who owns what, replicas, requests to the host, and the two-process tests |
| [Saves](systems/saves.md) | F6/F9 checkpoint scope, validation, and freeze policy |

Most system docs have been rewritten against the code paragraph by paragraph. The `player`, `rv`, and `enemies` files were assembled from older documents and still contain dates and version numbers from that time. They will be rewritten during the architecture refactor. If the docs and code disagree, follow the code and update the affected paragraph. The [plan index](plans/README.md#待辦) lists the files still to rewrite.

## Guides

| Guide | Use |
|---|---|
| [Code and asset layout](guides/codebase.md) | Directory responsibilities, references, and checks before reorganizing or deleting files |
| [Worktrees and pull requests](guides/worktree.md) | Start, land and clean up a session's own worktree, with or without a PR |
| [World generation baselines](guides/worldgen-baselines.md) | Fixed-seed regression samples, planning atlas, streaming and cold checkpoint benchmarks |
| [Godot engine build](guides/engine.md) | The double-precision Godot the project uses: download, coding rules, patch, and upgrades |
| [Demo release](guides/demo-release.md) | Build the Windows demo, check it, and publish it for players |
| [Playgrounds](guides/playgrounds.md) | Purpose, scenarios, and launch commands for each playground |
| [POI authoring](guides/poi-authoring.md) | Authoring and integrating rooms, furniture, and entrances |
| [Building kit](guides/building-kit.md) | Shared building parts, material palette, building approval stages, and multi-angle review renders |
| [Bunker room layouts](guides/bunker-interior.md) | Authoring and persistence contracts for military bunker layouts |
| [Megashelter exteriors](guides/megashelter-exteriors.md) | Parts and generation rules for procedural shells |
| [Megashelter interiors](guides/megashelter-interiors.md) | Interior modules, transitions, and saves |
| [Characters and monsters](guides/character-modeling.md) | Look standard, making and approval steps, review images, and integration contracts for the player and monsters |
| [Image to 3D](guides/image-to-3d-workflow.md) | From a queue entry and a reference image to a prop in the game: commands, review, recovery, and what to queue |
| [Blender authoring](guides/blender-authoring.md) | Procedural modeling, Blender API checks, and the shared mesh audit |
| [Dark adaptation](guides/night-vision.md) | Grayscale dark adaptation settings and tuning |

## Plans

The [plan index](plans/README.md) lists active plans, implemented work awaiting hands-on verification, and the backlog. Each active plan has its own file.

## References

`reference/` holds material used during design. Keep descriptions of current behavior in the system docs.

| Location | Contents |
|---|---|
| [Game reference gallery](reference/gallery/README.md) | Reproducible in-game frames for art style, scale, and lighting |
| [Lethal Company research](reference/research/lethal-company/README.md) | Building models, interior layouts, rendering, visibility, monster art, and horror atmosphere |
| `reference/ref_picture/` | Style reference images supplied by the user |
| `reference/mockups/` | UI mockups |

## Documentation alongside the code

Record an asset's provenance, authoring parameters, and import settings in the README beside it, in folders under `assets/`, `art_source/`, or `world/`. Each README covers its own folder.

## Documentation rules

- **Give each fact one home.** Keep design intent in the GDD, cross-module structure in architecture, system behavior in `systems/`, workflows in `guides/`, unfinished work in `plans/`, and unfixed bugs in [ISSUES.md](../ISSUES.md). Link to the source from elsewhere.
- **Describe the current state.** Replace old statements when facts change. Avoid dated addenda and phrases such as “this round” or “this time.”
- **Use Git for history.** Delete documents that will no longer be used. Keep archives and per-run verification records out of the docs.
- **Record settled design decisions.** Update the GDD and the corresponding system file in the same change.
- **Put verification results in the commit or PR.** List implemented work awaiting hands-on verification in the [plan index](plans/README.md#待人工驗收).
- **Link to changing values.** Cite the source constant or file for versions, test counts, and file counts.

The docs maintenance skill covers the agent workflow for [Claude](../.claude/skills/apocalypse-rv-docs/SKILL.md) and [Codex](../.codex/skills/apocalypse-rv-docs/SKILL.md).
