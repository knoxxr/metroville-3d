class_name TextureKit
extends RefCounted

# Engine-generated textures (FastNoiseLite -> NoiseTexture2D, GradientTexture2D): seamless, mipmapped
# normal/height maps without shipping image assets. Generated on a worker thread by the engine.

static var _cache: Dictionary = {}

static func _noise(freq: float, octaves: int, seed_v: int, ntype: int = FastNoiseLite.TYPE_SIMPLEX_SMOOTH) -> FastNoiseLite:
	var n := FastNoiseLite.new()
	n.noise_type = ntype
	n.frequency = freq
	n.fractal_type = FastNoiseLite.FRACTAL_FBM
	n.fractal_octaves = octaves
	n.seed = seed_v
	return n

static func normal_map(key: String, freq: float, octaves: int, bump: float, size: int = 512, seed_v: int = 1, ntype: int = FastNoiseLite.TYPE_SIMPLEX_SMOOTH) -> NoiseTexture2D:
	if _cache.has(key):
		return _cache[key]
	var t := NoiseTexture2D.new()
	t.width = size
	t.height = size
	t.seamless = true
	t.seamless_blend_skirt = 0.15
	t.as_normal_map = true
	t.bump_strength = bump
	t.generate_mipmaps = true
	t.noise = _noise(freq, octaves, seed_v, ntype)
	_cache[key] = t
	return t

static func height_map(key: String, freq: float, octaves: int, size: int = 512, seed_v: int = 1, ntype: int = FastNoiseLite.TYPE_SIMPLEX_SMOOTH) -> NoiseTexture2D:
	if _cache.has(key):
		return _cache[key]
	var t := NoiseTexture2D.new()
	t.width = size
	t.height = size
	t.seamless = true
	t.generate_mipmaps = true
	t.noise = _noise(freq, octaves, seed_v, ntype)
	_cache[key] = t
	return t

# Water: small ripples & larger swell
static func water_ripples() -> NoiseTexture2D:
	return normal_map("water_ripple", 0.012, 4, 6.0, 512, 11)

static func water_swell() -> NoiseTexture2D:
	return normal_map("water_swell", 0.006, 3, 4.0, 512, 23)

# Terrain: grass tufts & rock strata
static func grass_normal() -> NoiseTexture2D:
	return normal_map("grass_n", 0.035, 5, 10.0, 512, 5, FastNoiseLite.TYPE_CELLULAR)

static func rock_normal() -> NoiseTexture2D:
	return normal_map("rock_n", 0.02, 6, 16.0, 512, 9, FastNoiseLite.TYPE_PERLIN)

static func ground_detail() -> NoiseTexture2D:
	return height_map("ground_h", 0.018, 5, 512, 3)

# Asphalt aggregate
static func asphalt_normal() -> NoiseTexture2D:
	return normal_map("asphalt_n", 0.09, 3, 5.0, 512, 31, FastNoiseLite.TYPE_VALUE_CUBIC)

# Soft radial puff for smoke / steam particles
static func soft_puff() -> GradientTexture2D:
	if _cache.has("puff"):
		return _cache["puff"]
	var g := Gradient.new()
	g.set_color(0, Color(1, 1, 1, 1))
	g.set_color(1, Color(1, 1, 1, 0))
	g.add_point(0.45, Color(1, 1, 1, 0.55))
	var t := GradientTexture2D.new()
	t.gradient = g
	t.fill = GradientTexture2D.FILL_RADIAL
	t.fill_from = Vector2(0.5, 0.5)
	t.fill_to = Vector2(1.0, 0.5)
	t.width = 64
	t.height = 64
	_cache["puff"] = t
	return t
