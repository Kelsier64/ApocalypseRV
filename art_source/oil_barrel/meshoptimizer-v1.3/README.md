# meshoptimizer Oil Barrel Prototype Comparison

2026-10-07 Using the official **gltfpack 1.3** native Windows tool, directly reading [stored original GLB](../../retired_props/2026-09-29/oil_barrel.glb). No modifications to the original, existing Blender 3,000 face candidates or official prop scenes.

[Reproduction Script](run.ps1) · [Single Processing Time](timings.json)

These outputs are for comparison. **Some do not qualify as game assets.** All modes use `-si 0.006001848` to target about 3,000 triangles, keep both original WebP textures, and skip rebaking. They disable quantization and mesh compression and preserve named nodes and materials with `-noq -kn -km`.

| Files | Additional Options | Actual Triangles | Status |
|---|---|---:|---|
| strict.glb | `-se 0.01` | 22,114 | Standard Decimation, did not reach 3,000 target |
| permissive.glb | `-se 0.01 -sp` | 22,120 | Cross-attribute Seams, did not reach target |
| permissive-update.glb | `-se 0.01 -sp -sv` | 22,154 | Comparison candidates close to the original. Still have non-manifold edges |
| permissive-5pct.glb | `-se 0.05 -sp -sv` | 18,884 | Visible partial texture/mesh outline changes |
| aggressive.glb | `-se 0.05 -sa` | 2,763 | Texture severely distorted, rejected |
| permissive-maxerror.glb | `-se 1 -sp -sv` | 0 | Geometry completely removed, rejected. Tool still returns exit code 0 |

Each file has an official JSON report and this round's tool log. `permissive-update.glb` retains original UV and texture, no baking, no normal map. GLB 1,219,660 bytes. Existing Blender candidate 3,000 triangles, 2,948,012 bytes. Texture encoding/number of textures differ, cannot infer GPU cost from file size.

## Reproduction

Download the Windows zip from [official release](https://github.com/zeux/meshoptimizer/releases/tag/v1.3), extract it, and run from the project root directory:

```powershell
& './art_source/oil_barrel/meshoptimizer-v1.3/run.ps1' -Gltfpack 'full path/gltfpack.exe'
```

The script only rewrites this directory's prototype and reports, first verify the original SHA-256. Native tools only place `.godot/oil-barrel-meshopt-tools/`, no project dependencies or official assets added.

Tool ZIP SHA-256: `f6e9c09d66af23da3da71b86f0652d2413e81c734e0aecd1cd3d0e6e6e8645c0`.
Extracted EXE SHA-256: `a082a0db2332908133100332caeeddaa304afcf5e8094adc755ebdea8c720984`.

Source author/license status follows the unknown status from the original storage record.
