# Reference images in Codex

Check `art_source/<asset>/` for a usable reference. If none fits, use the `imagegen` skill and the Codex ImageGen tool. Keep drafts in the ignored run directory. If the user requested reference approval before generation, show the image and wait for approval.

For TRELLIS.2 conditioning, request a single, complete object on a transparent PNG. Use a three-quarter angle with weak perspective and a near-horizontal camera for tall props. Show the feet, holes, joins, and profile. Keep the intended colors and materials. Omit floor, shadow, background, collage, and orthographic sheets. Thicken necessary wires or model them separately. Use the [project text rules](../../../../AGENTS.md#project-rules) for any lettering.

For a building style reference, use a view that shows the massing, openings, finishes, and damage. The single-object and alpha requirements apply to TRELLIS.2 inputs.

Open the generated image and confirm the object is complete, the edges are clean, and important contact points are visible. Check alpha with Pillow before submission:

```powershell
& $propPython -c "from PIL import Image; import sys; im = Image.open(sys.argv[1]); print(im.mode, im.convert('RGBA').getchannel('A').getextrema())" '<reference.png>'
```

Expect a true transparent background and opaque object pixels, typically alpha extrema `(0, 255)`. Correct a painted checkerboard or a clipped outline before generation. Preserve the accepted reference and its prompt or source in the asset files when delivering the model.
