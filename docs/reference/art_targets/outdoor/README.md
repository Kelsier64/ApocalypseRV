# Outdoor gameplay art target image

## Latest revision: D

Users pointed out that C was overly pixelated. Currently, it is made with "simplified geometry and materials plus natural low-resolution feel" [D revised version](2026-09-17-d-revision.md). The A/B/C below are retained as the first round of historical comparisons, and the previous suggestion of mixing B and C has been replaced by this revision. All images are still AI illustrations and have not been applied to the game.

Date: 2026-09-17. **AI target illustration, not in-game screenshot.** Generated using built-in imagegen. No implementation direction has been selected, and there were no modifications to the game code, models, scenes, or display settings this time.

## Three version comparison

Three images retain the same main composition: left side deep green/crumble white RV, foreground thick tree trunk and earth slope, middle curved path, and upper right repair shop outline. There are slight differences in details in the generation and editing, and it is not engine A/B capture with pixel alignment.

| Version | Image | Main comparison points |
|---|---|---|
| A: Gray-brown industrial forest | [Original image](2026-09-17-a-grey-brown.png) | Warm gray sky, earth brown/olive green, large blocks of foreground shadows, as the composition and lighting baseline |
| B: Cold fog oppressive forest | [Original image](2026-09-17-b-cold-fog.png) | Cold gray-blue fog, layered tree groups that fade out, weaker building details and small areas of warm lights |
| C: Retro analog horror | [Original image](2026-09-17-c-retro-analog.png) | Yellow-green color bias, more obvious pixel outlines, dark color blocks and rough color gradients |

### A: Gray-brown industrial forest

![A: AI target illustration, not in-game screenshot](2026-09-17-a-grey-brown.png)

### B: Cold fog oppressive forest

![B: AI target illustration, not in-game screenshot](2026-09-17-b-cold-fog.png)

### C: Retro analog horror

![C: AI target illustration, not in-game screenshot](2026-09-17-c-retro-analog.png)

## Inspection and interpretation

- Each image has been visually checked: main tree trunks, RV, curved path, slope, tree stumps, and building positions remain comparable, no major camera change. Nearby road surfaces are identifiable.
- B's mid to distant scene occlusion is most obvious, still retaining roof, chimney, and entrance warm lights. C's pixels and dark area breaks are strongest, and also make it easiest for ground details to steal attention.
- HUD retains HP, crosshair, and four-slot item inventory for readability illustration. Not a decision for interface reset.
- Low resolution is the visual sensation simulated by AI, without confirmation that the images have been rendered at true 540p or fixed flicker shader. The final three files are all 1672 × 941, approximately 16:9, no additional scaling or cropping.
- Composition is a style test, cannot infer official map distance, slope, collision, building size, or performance from the image. Especially, the same frame RV and factory does not indicate shortened existing exploration distance.
- Initial suggestion: B's fog and depth layers, plus lighter C pixel/color gradient effects. After users choose, then define implementation specifications.

## Sources and production method

- Style references: user-provided [image1](../../ref_picture/image1.png), [image2](../../ref_picture/image2.png), [image3](../../ref_picture/image3.png), [image4](../../ref_picture/image4.png). Only for lighting, geometry, materials, and scene reference, not for game texture or model materials.
- A was generated from the above five reference images. B uses A as the editing target and image3 as cold fog reference. C uses A as the editing target.
- Tools: built-in imagegen, no use of CLI/API fallback. Original generation files are retained at the tool output location, delivery files have been individually checked SHA-256, copied without modification.
- Complete actual prompt: [Generation prompt](2026-09-17-prompts.md).

## Next steps

After users choose A, B, C, or specify a mixed direction, then decompose lighting, fog, terrain, models, materials, and post-production work, first make comparable in-game samples. These images do not represent the above effects already implemented in Godot.
