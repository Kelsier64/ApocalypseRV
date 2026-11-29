# Model Import Entry

Currently referenced models in runtime are `gas_station/`, `raker/`, `player_test_v020/`, `player_animations_v021/` and `player_dismemberment/`; `monster/` only retains old trial text records, trial GLB has been removed. Scale, import, usage and required source/license information are recorded in each asset's own README, not maintained in a global manifest. Common contract and individual specifications for characters see [Animated 3D Character Guide](../../docs/guides/character-modeling.md).

- `player_test_v020/player_export_test_v020.glb` although named `test`, is still the production player appearance; `player_animations_v021/player_animations_v021.glb` is only for animation extraction in runtime, and does not replace the mesh, materials or skeleton rest pose of v020.
- `player_dismemberment/player_dismemberment.glb` is the source of five-section split parts and sealed mesh, `player_injury_animations.glb` is only for extracting six-segment injured actions. Both connect back to the production player skeleton, detailed reconstruction entry see [Split Asset Description](player_dismemberment/README.md).
- Old `monster/monster_export_test.glb` and Zombie scene have been removed; [Trial Records](monster/README.md) retains the assets and acceptance context at that time. Current enemy generation uses Raker.
- `raker/raker.glb` is the official v021 appearance, applying [v022 Action Adjustment](../../art_source/raker_motion_v022/README.md). V009–v020 production versions are preserved in `art_source/monster_refined_vNNN/`, not additional runtime models.
- Original `assets/gas_can.glb`, `assets/oil_barrel.glb` and accompanying texture/import settings have been saved to `art_source/retired_props/2026-09-29/`; prop scene path is retained and switched to Godot native blockout.

Deletion cannot be inferred from the filename `test` or the absence of main scene text reference.
