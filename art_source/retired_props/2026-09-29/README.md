# Original model of oil barrel and gasoline canister preserved

2026-09-29 Restored to blockout per user request, original GLB, four accompanying WebP files, and six `.import` were moved into this directory as-is. SHA-256 verified for each file before and after relocation. Original path, size, and hash see [manifest.json](manifest.json). Author, license, and editable original files not verified, cannot be inferred from GLB generation tool name.

This directory excludes Godot import via `.gdignore` and is protected by `art_source/.gdignore`. The old `.import` and `res://assets/` paths in `.godot/imported/` are **original configuration snapshots**, not current runtime references. Do not re-import them here, nor manually move `.godot/imported` cache.

The game still uses `props/gas_can.tscn`, `props/gas_can_empty.tscn`, `props/oil_barrel.tscn`, with appearance changed to gray BoxMesh/CylinderMesh. Original collision, quality state, recycling output, mass, inventory settings, and save path retained. Empty and full cans use the same shape appearance, distinguished by original item names.

## Future retrieval

First confirm current working tree has no same destination files or new model references. To restore as-is, restore the entire GLB, WebP, and `.import` via manifest's original_path, then replace the blockout appearance with GLB instance in retained item scene. Do not overwrite packaging root node and collision. Verify hash before and after restoration, re-import and validate pickup/drop, refueling to empty can, saving, and scene activation.

If making reduced polygon or new version, use new source work copy. Retain this snapshot and source records. Storage does not mean approval for deletion, nor does it mean the model has been re-reviewed.
