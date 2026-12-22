class_name StationCode
extends Decal
## The code the network calls a station by, stencilled high on the wall above its entrance.

const SHEET := preload("res://assets/materials/dispatch_network/station_stencil.png")
const GLYPHS := "0123456789ABCDEFGHJKLMNPQRSTUVWXYZ" ## The sheet's order, see art_source/dispatch_network/station_code.py.
const COLUMNS := 10
const CELL := Vector2i(128, 176)
const PAINT := Color(0.86, 0.83, 0.72)
const HEIGHT := 4.0 ## Fits the bare wall between the second storey's beams.
const WIDTH := 3.7 ## Of one character: broad lettering, read from the road.
const CENTER := 19.9 ## Above the forecourt, clear of the portal canopy and the wall vents.


func _init(code: String) -> void:
	name = "StationCode"
	size = Vector3(WIDTH * code.length(), 5.0, HEIGHT)
	texture_albedo = _stencil(code)
	modulate = PAINT
	# Paint belongs on the wall's face, not on the tops of its ledges.
	normal_fade = 0.5
	distance_fade_enabled = false


## Where the code goes on a planned shelter: a decal paints along its -Y, here into the wall.
static func spot(plan: Dictionary) -> Transform3D:
	return Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(plan.access_point.x, CENTER, float(plan.depth) * 0.5 + 1.0))


static func _stencil(code: String) -> ImageTexture:
	var sheet := SHEET.get_image()
	if sheet.is_compressed(): sheet.decompress()
	sheet.convert(Image.FORMAT_RGBA8)
	var image := Image.create_empty(CELL.x * code.length(), CELL.y, false, Image.FORMAT_RGBA8)
	for i in code.length():
		var index := GLYPHS.find(code[i])
		image.blit_rect(sheet, Rect2i(Vector2i(index % COLUMNS, index / COLUMNS) * CELL, CELL), Vector2i(i * CELL.x, 0))
	image.generate_mipmaps()
	return ImageTexture.create_from_image(image)
