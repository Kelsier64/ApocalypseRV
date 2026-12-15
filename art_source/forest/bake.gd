extends SceneTree
## Bake four variants per strip once. No pixel drawing during chunk generation.
func _init() -> void:
	var pine := _atlas().save_png("res://assets/materials/outdoor/needles.png")
	var broadleaf := _leaf_atlas().save_png("res://assets/materials/outdoor/leaves.png")
	quit(0 if pine == OK and broadleaf == OK else 1)

static func _stroke(img: Image, a: Vector2, b: Vector2, w: float, c: Color) -> void:
	var l := maxi(1, ceili(a.distance_to(b)))
	for i in l + 1:
		var t := float(i) / l
		var q := a.lerp(b, t)
		var r := maxi(0, roundi(w * (1.0 - t * 0.8)))
		img.fill_rect(Rect2i(roundi(q.x) - r, roundi(q.y) - r, 2 * r + 1, 2 * r + 1), c)

static func _atlas() -> Image:
	var g := RandomNumberGenerator.new()
	g.seed = 18409
	var img := Image.create(512, 320, false, Image.FORMAT_RGBA8)
	for variant in 4:
		var a := Vector2(64 + 128 * variant, 0)
		var b := a + Vector2(g.randf_range(-8, 8), 280)
		_stroke(img, a, b, 4, Color("8f7f68"))
		for j in 15:
			var t := (j + g.randf_range(0.15, 0.85)) / 16.0
			var at := a.lerp(b, t)
			var s := 1.0 if j % 2 else -1.0
			var end := at + Vector2(s * g.randf_range(22, 45) * (0.23 + t * 0.54), g.randf_range(32, 72) * (1.0 - t * 0.53))
			if j == 14: end = b + Vector2(0, 13)
			var col := Color("c1d0b6").darkened(g.randf_range(0.0, 0.27))
			_stroke(img, at, end, 2, col.darkened(0.3))
			for k in 26:
				var m := g.randf()
				var n := at.lerp(end, m)
				var d := (end - at).normalized().rotated(g.randf_range(-1.02, 1.02)) * g.randf_range(10, 26) * (1.0 - m * 0.3)
				d.x = clampf(d.x, a.x - 0.17 * (n.y + d.y) - n.x, a.x + 0.17 * (n.y + d.y) - n.x)
				_stroke(img, n, n + d, g.randf_range(0.90, 2.28), col.lightened(g.randf_range(0.0, 0.39)))
	img.fix_alpha_edges()
	return img

static func _oval(img: Image, at: Vector2, vec: Vector2, width: float, tint: Color) -> void:
	var left := Vector2(-vec.y, vec.x).normalized()
	var steps := ceili(vec.length())
	for i in range(steps):
		var f := float(i) / steps
		var mid := at + vec * f
		var span := width * pow(sin(f * PI), 0.73) * (1.13 - 0.31 * f)
		var lit := tint.lightened(f * 0.15)
		for j in range(-floori(span), ceili(span) + 1):
			var p := Vector2i(mid + left * j)
			img.fill_rect(Rect2i(p, Vector2i(2, 2)), lit if j > 0 else lit.darkened(0.18))
	_stroke(img, at, at + vec * 0.76, 0.9, tint.lightened(0.17))

static func _leaf_atlas() -> Image:
	var img := Image.create(1024, 320, false, Image.FORMAT_RGBA8)
	var g := RandomNumberGenerator.new()
	g.seed = 8194
	for varid in 4:
		var a := Vector2(128 + varid * 256, 1)
		var b := a + Vector2(g.randf_range(-12, 12), 246)
		_stroke(img, a, b, 4, Color("776047"))
		for j in 9:
			var r := (j + 1) / 10.0
			var start := a.lerp(b, r)
			var s := 1 if j % 2 else -1
			var end := start + Vector2(s * g.randf_range(52, 84) * (1 - r * 0.34), g.randf_range(28, 59))
			_stroke(img, start, end, 2, Color("938464"))
			var tint := Color("d6d9ba").darkened(g.randf_range(0.0, 0.26))
			for k in 5:
				var t := 0.14 + k * 0.21
				var dir := (end - start).normalized().rotated((1 if k % 2 else -1) * g.randf_range(0.77, 1.49) if k < 4 else 0.0)
				var size := g.randf_range(29, 49)
				var p := start.lerp(end, t)
				var v := dir * size
				v.x = clampf(v.x, a.x - 110 - p.x, a.x + 110 - p.x)
				v.y = minf(v.y, 300 - p.y)
				_oval(img, p, v, size * g.randf_range(0.28, 0.50), tint.darkened(g.randf_range(0, 0.23)))
		_oval(img, b, Vector2(9, 53), 19, Color("dedeb6"))
	img.fill_rect(Rect2i(0, 320 - 12, 1024, 12), Color.WHITE)
	img.fix_alpha_edges()
	return img
