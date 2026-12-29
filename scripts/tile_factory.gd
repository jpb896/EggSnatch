class_name TileFactory
## Paints every surface in code: a 32x32 albedo picture and a matching 16x16
## roughness picture. There are no image files to load.

const SIZE := 32
const ROUGH_SIZE := 16

## name -> [colour, roughness]
const TILES := {
	"grass": ["6fc24c", 0.95], "path": ["d9b98a", 0.95], "sand": ["f0d596", 0.85], "reef": ["7fd8cc", 0.45],
	"snow": ["eef5fd", 0.85], "basalt": ["5d4a4c", 0.7], "stardust": ["4e4390", 0.4],
	"stone": ["9a9fa8", 0.8], "sandstone": ["dcb274", 0.9], "coral": ["ff9b8a", 0.6], "ice": ["b5e2fa", 0.08],
	"magma": ["4a3434", 0.6], "crystal": ["b79bff", 0.05], "wood": ["bd8a54", 0.75], "leaves": ["58a845", 0.9],
	"straw": ["e6c56a", 0.95], "plain": ["ffffff", 0.7], "water": ["4bb3dc", 0.05],
	"plaza": ["c2cad4", 0.75],
}

static var _albedo := {}
static var _rough := {}
static var _materials := {}
static var _noise: PackedFloat32Array = []


static func _n(x: int, y: int) -> float:
	if _noise.is_empty():
		var rng := RandomNumberGenerator.new()
		rng.seed = 7
		for i in 1024:
			_noise.append(rng.randf())
	return _noise[(posmod(y, 32) * 32 + posmod(x, 32))]


static func albedo(tile: String) -> ImageTexture:
	if not _albedo.has(tile):
		var img := Image.create_empty(SIZE, SIZE, false, Image.FORMAT_RGB8)
		for y in SIZE:
			for x in SIZE:
				img.set_pixel(x, y, _paint(tile, x, y))
		img.generate_mipmaps()
		_albedo[tile] = ImageTexture.create_from_image(img)
	return _albedo[tile]


static func roughness(tile: String) -> ImageTexture:
	if not _rough.has(tile):
		var img := Image.create_empty(ROUGH_SIZE, ROUGH_SIZE, false, Image.FORMAT_L8)
		var base: float = TILES[tile][1]
		for y in ROUGH_SIZE:
			for x in ROUGH_SIZE:
				# duller where the picture is darker, so cracks and seams don't shine
				var dark := 1.0 - _paint(tile, x * 2, y * 2).get_luminance() / maxf(Color(TILES[tile][0]).get_luminance(), 0.05)
				var r := clampf(base + dark * 0.6 + (_n(x + 5, y + 9) - 0.5) * 0.12, 0.0, 1.0)
				img.set_pixel(x, y, Color(r, r, r))
		img.generate_mipmaps()
		_rough[tile] = ImageTexture.create_from_image(img)
	return _rough[tile]


static func material(tile: String) -> ShaderMaterial:
	if not _materials.has(tile):
		var m := ShaderMaterial.new()
		m.shader = load("res://shaders/ground.gdshader")
		m.set_shader_parameter("albedo_tex", albedo(tile))
		m.set_shader_parameter("rough_tex", roughness(tile))
		_materials[tile] = m
	return _materials[tile]


static func _shade(c: Color, f: float) -> Color:
	return Color(clampf(c.r * f, 0, 1), clampf(c.g * f, 0, 1), clampf(c.b * f, 0, 1))


static func _paint(tile: String, x: int, y: int) -> Color:
	var c := Color(TILES[tile][0])
	var n := _n(x, y)
	var m := _n(x / 2 + 11, y / 2 + 3)
	var big := _n(x / 8 + 20, y / 8 + 20)
	match tile:
		"grass", "leaves":
			var f := 0.86 + n * 0.08 + m * 0.1 + big * 0.06
			if tile == "grass" and n > 0.99:
				return Color("ffe98a") if m > 0.5 else Color("ffffff")
			return _shade(c, f if tile == "grass" else f - 0.08 + n * 0.1)
		"path":
			return _shade(c, 0.88 + m * 0.12 + (0.0 if n < 0.94 else -0.16))
		"sand":
			return _shade(c, 0.93 + 0.05 * sin((y + sin(x * TAU / 32.0) * 2.5) * TAU / 8.0) + n * 0.05)
		"reef":
			return _shade(c, 0.86 + big * 0.12 + n * 0.06) if m < 0.93 else Color("ffc0ae")
		"snow":
			return _shade(c, 0.95 + n * 0.04 + big * 0.03)
		"basalt":
			var crack := absf(fmod(x + _n(y / 4, 7) * 9.0, 16.0) - 8.0) < 0.8 or absf(fmod(y + _n(x / 4, 13) * 9.0, 16.0) - 8.0) < 0.8
			return Color("ff7a2e") if crack and big > 0.45 else _shade(c, 0.6 if crack else 0.88 + m * 0.16)
		"magma":
			return Color("ff9a3a") if m > 0.86 else _shade(c, 0.85 + n * 0.25)
		"stardust":
			return Color("fff2c0") if n > 0.985 else _shade(c, 0.86 + big * 0.2 + n * 0.06)
		"stone", "sandstone", "coral":
			return _shade(c, 0.86 + m * 0.12 + n * 0.06 - (0.12 if tile == "sandstone" and y % 8 == 7 else 0.0))
		"ice", "crystal":
			return _shade(c, 1.12 if (x * 2 + y) % 19 < 2 else 0.92 + big * 0.1)
		"wood":
			if y % 8 == 7 or x == (9 if (y / 8) % 2 == 0 else 25):
				return _shade(c, 0.7)
			return _shade(c, 0.92 + _n(x / 6, y / 2) * 0.12)
		"straw":
			return _shade(c, 0.74 + _n(x + y, (x - y) / 3) * 0.36)
		"water":
			return _shade(c, 0.94 + 0.08 * sin((x + y * 2) * TAU / 32.0) + m * 0.05)
		"plaza":
			return _shade(c, 0.8 if x % 16 == 15 or y % 16 == 15 else 0.93 + _n(x / 16, y / 16) * 0.07 + n * 0.02)
	return _shade(c, 0.96 + n * 0.04)
