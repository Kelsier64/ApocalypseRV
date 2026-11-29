# First Aid Kit

Runtime model and collision use a centered 0.26 × 0.09 × 0.17 m envelope, with +Y up and the handle facing +Z. See the [item scene](../../props/medical/first_aid_kit.tscn) and [runtime model](../../assets/models/first_aid_kit/first_aid_kit.glb).

The [reference](reference.png) was generated with built-in Codex ImageGen. The prompt described a worn late-1970s slate-gray enamel clamshell first-aid tin with a lid seam, two clasp tabs, a folding carry handle, and a faded lid cross. It asked for an isolated three-quarter view on transparent background, with no words or scenery.

TRELLIS.2 used the single-image 1024 profile, seed 42, and prompt ID `3902f8f9-a4e0-4034-b2f2-0dad06aab7ab`. gltfpack 1.3 reduced 50,000 triangles to 5,000. The source and fit parameters live in [model_parameters.json](model_parameters.json), and the editable glTF and textures are in `editable/`.

The fitted model was inspected from six directions in textured and clay renders. The canister sits flat and retains the handle, clasps, and lid seam. The fades in the painted cross and enamel are part of the texture.
