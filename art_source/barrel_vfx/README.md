# Barrel Man Explosion VFX Source

`barrel_blast.blend` is an editable source created and reviewed by Blender MCP, without modifying the original Barrel or Barrel Man model. Includes `BARREL_VFX_AUTHORING` fuel/smoke fluid scene and `BARREL_FRAGMENT_AUTHORING` bucket lid, seven curved iron sheets. Final fluid and material parameters are based on this blend.

## Fire Smoke Reconstruction

Open the source in Blender MCP and switch to `BARREL_VFX_AUTHORING`. Select `BlastVolume`, clear old cache, and run `bpy.ops.fluid.bake_all()`. Cache is stored in the project ignore directory `.godot/art-work/barrel-vfx/realism/cache-final/`; it is not needed with the game. Resolution 96, double noise refinement, 96 frames. Five fuel sources only emit in frames 1–4.

Run `render_frames.py` through Blender MCP, outputting 64 smoke frames (using simulation frames 1–76), and additionally outputting fire-on/fire-off frames for the first 24 frames, each 256×256. The last 40 frames are fire-off and filled with transparency. Fire uses a 4 m shot, center height 1 m, smoke uses an 8 m shot, center height 3 m, increasing effective resolution of fire. The project absolute path in the script needs to be updated when switching computers. Then run `python art_source/barrel_vfx/pack_frames.py` (Pillow, numpy) from the project root directory, generating two 2048×2048, 8×8, straight-alpha RGBA atlases. Fire layer is separated from the fire-on and smoke frames in linear space, placed over the smoke layer. The game shader does alpha pre-multiplied interpolation between adjacent frames.

Intermediate frames, cache, and drafts are all left in `.godot/art-work/barrel-vfx/realism/`. GLB fragments can also be rebuilt by MCP in a clean temporary file `build_fragments.py`; it also stores `fragments_rebuild.blend` to the ignore directory, preserving the official fluid/fragment source.

## Audio and Game Side

`bake_resources.gd` can rebuild fixed seed noise textures, 3-second explosion sound, and three 0.42-second metal landing sounds, all 22,050 Hz/16-bit mono procedural audio, no external recordings. Run from the root directory:

```console
uv run scripts/agent/launch-godot.py -- --headless --script res://art_source/barrel_vfx/bake_resources.gd
uv run scripts/agent/launch-godot.py -- --headless --editor --import
```

Game effects in `enemies/barrel_explosion_effect.gd`: two bounded fire smoke volumes, ground dust, a few sparks, eight fragments without game collision. Rays provide visual reflection and landing sound. `barrel_blast_flipbook.gdshader` pairs the atlas silhouette with depth density, samples 12 times along the line of sight within BoxMesh boundaries, using scene opaque depth to limit visibility range, allowing the driver camera to enter the volume and still see the fire smoke. Fuel fire rapidly expands and rises, smoke slowly rises. This is an approximated volume using pre-baked silhouette, not simulated fluid in the game. Full effect is released after 8 seconds, smoke fades from 3.8–8 seconds. No continuous burning damage or collectible debris. Regular oil barrels and Barrel Man use the same effect.
