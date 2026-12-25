class_name StationCode
extends Decal
## The code the network calls a station by, stencilled high on the wall above its entrance.

const SHEET := preload("res://assets/materials/dispatch_network/station_stencil.png")
const GLYPHS := "0123456789ABCDEFGHJKLMNPQRSTUVWXYZ" ## The sheet's order, see art_source/dispatch_network/station_code.py.
const COLUMNS := 10
const CELL := Vector2i(128, 176)
const PAINT := Color(0.86, 0.83, 0.72)
const FIELD := Color(0.09, 0.1, 0.1) ## The dark ground behind the characters. They stay legible on pale and shaded walls alike.
const FIELD_COVER := 0.86 ## How much of the wall the field hides where its paint still holds.
const HEIGHT := 4.0 ## Fits the bare wall between the second storey's beams.
const WIDTH := 3.7 ## Of one character: broad lettering, read from the road.


func _init(code: String) -> void:
	name = "StationCode"
	size = Vector3(WIDTH * code.length(), 5.0, HEIGHT)
	texture_albedo = _stencil(code)
	modulate = PAINT
	# Paint belongs on the wall's face, not on the tops of its ledges.
	normal_fade = 0.5
	distance_fade_enabled = false


## Where the code goes on a planned shelter: a decal paints along its -Y, here into the wall.
## The plan keeps it above the forecourt, clear of the portal canopy and the wall vents.
static func spot(plan: Dictionary) -> Transform3D:
	return Transform3D(Basis(Vector3.RIGHT, PI * 0.5), plan.code_point)


static func _stencil(code: String) -> ImageTexture:
	var sheet := SHEET.get_image()
	if sheet.is_compressed(): sheet.decompress()
	sheet.convert(Image.FORMAT_RGBA8)
	var image := _field(CELL.x * code.length(), CELL.y, code.hash())
	for i in code.length():
		var index := GLYPHS.find(code[i])
		image.blend_rect(sheet, Rect2i(Vector2i(index % COLUMNS, index / COLUMNS) * CELL, CELL), Vector2i(i * CELL.x, 0))
	image.generate_mipmaps()
	return ImageTexture.create_from_image(image)


## A painted panel worn back from its edges, coarse enough to build during play.
static func _field(width: int, height: int, wear_seed: int) -> Image:
	const STEP := 4
	var noise := FastNoiseLite.new()
	noise.seed = wear_seed
	noise.frequency = 0.07
	var image := Image.create_empty(width / STEP, height / STEP, false, Image.FORMAT_RGBA8)
	for y in image.get_height():
		for x in image.get_width():
			var edge := minf(minf(x, image.get_width() - 1 - x), minf(y, image.get_height() - 1 - y))
			var held := noise.get_noise_2d(x, y * 0.6) * 0.5 + 0.5 + minf(edge * 0.09, 0.4)
			image.set_pixel(x, y, Color(FIELD, FIELD_COVER * smoothstep(0.42, 0.6, held)))
	image.resize(width, height, Image.INTERPOLATE_BILINEAR)
	return image
