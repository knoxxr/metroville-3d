class_name BuildingBuilder
extends RefCounted

# Procedural architecture kit: builds every building/lot/prop out of primitives and then merges them into a
# single multi-surface ArrayMesh per building (one draw call per material instead of dozens of nodes).

var mat_road_2: ShaderMaterial
var mat_road_4: ShaderMaterial
var mat_road_6: ShaderMaterial
var mat_road_x: ShaderMaterial
var mat_road: Dictionary = {}
var mat_tunnel_dark: StandardMaterial3D
var mat_sound_wall: StandardMaterial3D
var mat_roof_green: StandardMaterial3D
var mat_apt_white: ShaderMaterial
var mat_apt_cream: ShaderMaterial
var mat_apt_accents: Array[StandardMaterial3D] = []
var mat_play: Array[StandardMaterial3D] = []
var mat_neon_red: StandardMaterial3D
var mat_sign_cols: Array[StandardMaterial3D] = []
const SHOP_WORDS := ["약국", "치킨", "카페", "편의점", "병원", "노래방", "부동산", "은행", "분식", "미용실", "PC방", "안경", "꽃집",
	"빵집", "정육점", "세탁소", "한의원", "치과", "태권도", "김밥", "국밥", "호프", "마트", "휴대폰"]
const HAGWON_WORDS := ["수학학원", "영어학원", "입시학원", "논술학원", "과학학원", "국어학원"]
var mat_junction: ShaderMaterial
var mat_glass_blue: ShaderMaterial
var mat_glass_gold: ShaderMaterial
var mat_glass_emerald: ShaderMaterial
var mat_glass_dark: ShaderMaterial
var mat_stone_white: ShaderMaterial
var mat_terracotta: ShaderMaterial
var mat_brick_red: ShaderMaterial
var mat_house_wall: ShaderMaterial
var mat_shop_wall: ShaderMaterial
var facade_mats: Array[ShaderMaterial] = []

var mat_sidewalk: StandardMaterial3D
var mat_sidewalk_paver: Dictionary = {}
var mat_bridge_steel: StandardMaterial3D
var mat_concrete: StandardMaterial3D
var mat_granite_dark: StandardMaterial3D
var mat_aluminum: StandardMaterial3D
var mat_roof_dark: StandardMaterial3D
var mat_solar: StandardMaterial3D
var mat_park_turf: StandardMaterial3D
var mat_lawn: StandardMaterial3D
var mat_paving: StandardMaterial3D
var mat_asphalt_lot: StandardMaterial3D
var mat_dirt: StandardMaterial3D
var mat_hedge: StandardMaterial3D
var mat_pool: StandardMaterial3D
var mat_water_blue: StandardMaterial3D
var mat_red_accent: StandardMaterial3D
var mat_blue_accent: StandardMaterial3D
var mat_white_mark: StandardMaterial3D
var mat_wood_bench: StandardMaterial3D
var mat_wood_clad: StandardMaterial3D
var mat_industrial: StandardMaterial3D
var mat_trunk: StandardMaterial3D
var mat_scaffold: StandardMaterial3D
var mat_crane: StandardMaterial3D
var mat_car_glass: StandardMaterial3D
var mat_signal_green: StandardMaterial3D
var mat_signal_amber: StandardMaterial3D
var mat_signal_red: StandardMaterial3D
var mat_lamp_glow: StandardMaterial3D
var mat_beacon_red: StandardMaterial3D
var mat_preview: StandardMaterial3D
var mat_awnings: Array[StandardMaterial3D] = []
var mat_roofs: Array[StandardMaterial3D] = []
var mat_containers: Array[StandardMaterial3D] = []
var mat_greenhouse: StandardMaterial3D
var mat_giwa: StandardMaterial3D        # 기와: dark grey roof tile
var mat_plaster: StandardMaterial3D     # 한옥 회벽 / 창호지
var mat_timber: StandardMaterial3D      # 한옥 기둥·인방
var mat_stone_base: StandardMaterial3D  # 기단·담장 돌
var mat_cars: Array[StandardMaterial3D] = []

var mat_street_tree_fol: ShaderMaterial
var smoke_enabled: bool = true
var particles_enabled: bool = true

var mat_pine: ShaderMaterial
var mat_oak: ShaderMaterial
var mat_cherry: StandardMaterial3D
var mat_track_red: StandardMaterial3D
var mat_coal_pile: StandardMaterial3D
var mat_pine_std: StandardMaterial3D

const HOUSE_TINTS := [
	Color(1.0, 0.97, 0.88), Color(1.0, 1.0, 1.0), Color(1.0, 0.92, 0.74), Color(0.86, 0.92, 1.0),
	Color(0.88, 0.97, 0.86), Color(1.0, 0.86, 0.78), Color(0.84, 0.84, 0.86), Color(0.96, 0.88, 0.96)
]
const TOWER_TINTS := [
	Color(1.0, 1.0, 1.0), Color(0.94, 0.96, 1.0), Color(1.0, 0.96, 0.90), Color(0.90, 0.92, 0.94), Color(1.04, 1.0, 0.94)
]

func _init() -> void:
	_init_materials()

func set_night_factor(night_val: float) -> void:
	for m in facade_mats:
		m.set_shader_parameter("night_factor", night_val)
	mat_lamp_glow.emission_energy_multiplier = lerpf(0.5, 4.5, night_val)
	if mat_neon_red != null:
		mat_neon_red.emission_energy_multiplier = lerpf(0.4, 5.5, night_val)
	for m in mat_sign_cols:
		m.emission_energy_multiplier = lerpf(0.0, 1.6, night_val)

# ---------------------------------------------------------------------------
# Building entry point
# ---------------------------------------------------------------------------
func build_building(b: Dictionary) -> Node3D:
	var root := Node3D.new()
	root.name = "B_%d" % b["id"]
	root.position = b["pos"]
	root.rotation.y = b["yaw"]
	var w: float = b["w"]
	var d: float = b["d"]
	var h: float = b["h"]
	var btype: String = b["type"]
	var style: int = b["style"]
	var lvl: int = b["level"]
	var rng := RandomNumberGenerator.new()
	rng.seed = int(b["id"]) * 7919 + style * 31 + lvl

	smoke_enabled = particles_enabled and b["status"] == "active"
	if mobile_simple and b["status"] == "active" and MOBILE_SIMPLE_TYPES.has(btype):
		if btype == "apt_complex":
			_build_simple_complex(root, b)
		elif btype == "tower" or btype == "tower_res":
			_build_simple_tower(root, b, w, d, h)
		elif btype == "park":
			spawn_box(root, Vector3(0, 0.25, 0), Vector3(w * 0.96, 0.25, d * 0.96), 0.0, mat_lawn)
			spawn_box(root, Vector3(w * 0.24, 3.0, d * 0.20), Vector3(3.6, 4.2, 3.6), 0.0, mat_oak)
			spawn_box(root, Vector3(-w * 0.24, 2.8, -d * 0.20), Vector3(3.2, 3.8, 3.2), 0.0, mat_oak)
		else:
			_build_simple(root, b, w, d, h, rng)
	elif simple and b["zoned"] and SIMPLE_TYPES.has(btype) and b["status"] != "building":
		_build_simple(root, b, w, d, h, rng)
	elif btype == "apt_complex":
		_build_complex(root, b, rng)
	elif b["status"] == "building":
		_build_construction(root, w, d, h, rng)
	else:
		_build_lot(root, btype, w, d, rng)
		match btype:
			"park": _build_park_detail(root, w, d)
			"plaza": _build_plaza(root, w, d)
			"sports_park": _build_sports_park(root, w, d)
			"botanical": _build_botanical(root, w, d)
			"wind": _build_wind_turbine_detail(root)
			"solar": _build_solar_farm_detail(root, w, d)
			"coal_plant": _build_coal_plant(root, w, d)
			"gas_plant": _build_gas_plant(root, w, d)
			"water": _build_water_station_detail(root, w, d)
			"reservoir": _build_reservoir(root, w, d)
			"cargo_terminal":
				_build_logistics_hub(root, w, d, h, rng)
				# gantry crane over the container yard
				for sx in [-1.0, 1.0]:
					spawn_box(root, Vector3(sx * w * 0.42, 0.3 + 7.0, d * 0.40), Vector3(0.8, 14.0, 0.8), 0.0, mat_red_accent)
				spawn_box(root, Vector3(0, 0.3 + 14.2, d * 0.40), Vector3(w * 0.9, 1.0, 1.2), 0.0, mat_red_accent)
			"cargo_rail": _build_cargo_rail(root, w, d, h, rng)
			"seaport": _build_seaport(root, w, d, h, rng)
			"airport": _build_airport(root, w, d, h, rng)
			"hospital": _build_hospital_detail(root, w, d, h)
			"fire": _build_fire_station_detail(root, w, d, h)
			"police": _build_police_hq_detail(root, w, d, h)
			"university", "school": _build_campus_detail(root, w, d, h, btype == "university")
			"ind":
				match str(b.get("dspec", "")):
					"agri": _build_smart_farm(root, w, d, rng)
					"logistics": _build_logistics_hub(root, w, d, h, rng)
					"hightech": _build_tech_campus(root, w, d, h, rng)
					_:
						_build_factory_detail(root, w * 0.92, d * 0.86, h, style)
						_build_ind_yard(root, w, d, rng)
			"tower", "tower_res": _build_tower(root, b, w, d, h, rng)
			"transfer_station":
				_build_logistics_hub(root, w, d, h, rng)
			"res_low":
				if b.get("hanok", false): _build_hanok(root, w, d, false, rng)
				elif us_style(): _build_brownstone(root, w, d, h, style, rng)
				else: _build_house(root, w, d, h, style, lvl, rng)
			"com_low":
				if b.get("hanok", false): _build_hanok(root, w, d, true, rng)
				elif is_gas_station(b): _build_gas_station(root, w, d)
				else: _build_shop(root, w, d, h, style, rng)
			"market": _build_market(root, w, d, rng, str(b.get("name", "")))
			"ktx": _build_ktx(root, w, d, h)
			"convention": _build_convention(root, w, d, h)
			"ballpark": _build_ballpark(root, w, d)
			"community": _build_community(root, w, d, h, str(b.get("name", "")))
			"library": _build_library(root, w, d, h, str(b.get("name", "")))
			"rail_museum": _build_rail_museum(root, w, d, h, str(b.get("name", "")))
			"substation": _build_substation_bld(root, w, d)
			"kwater": _build_kwater(root, w, d)
			"res_high": _build_apartment(root, w, d, h, pick_facade_mat(b), style, rng)
			"res_mid":
				if us_style(): _build_brownstone(root, w, d, h, style, rng)
				else: _build_villa(root, w, d, h, style, rng)
			"mixed": _build_mixed(root, w, d, h, pick_facade_mat(b), style, rng)
			"metro_station": _build_metro_entrance(root, w, d)
			"landfill": _build_landfill(root, w, d, float(b.get("fill_amt", 0.0)) / CitySimulation.BUILDING_SPECS["landfill"]["gar_store"], rng)
			"incinerator": _build_incinerator(root, w, d, h)
			"sewage", "sewage_regional": _build_sewage(root, w, d)
			"drain_pump": _build_drain_pump(root, w, d, h)
			"welfare": _build_welfare(root, w, d, h, rng)
			"com_high", "office", "landmark":
				var fw := minf(w, d)
				_build_skyscraper_detail(root, fw * 0.92, fw * 0.92, h, pick_facade_mat(b), btype, lvl, style)
				if btype != "landmark":
					_build_plaza_props(root, w, d, rng)
	if (b["status"] == "active" or b["status"] == "abandoned") and not us_style():
		_korean_details(root, b, w, d, h, rng)
	if b["status"] == "burning" and particles_enabled:
		_add_smoke(root, Vector3(0, h + 1.0, 0), 1.8, true)
		_add_smoke(root, Vector3(w * 0.25, h * 0.6, d * 0.3), 1.0, true)
		_add_flames(root, Vector3(0, h + 0.5, 0), w)
		_add_flames(root, Vector3(w * 0.25, h * 0.6, d * 0.3), w * 0.6)
	# Facade surfaces carry a constant vertex colour with the per-building tint & flags (baked while merging)
	var tints: Array = HOUSE_TINTS if btype == "res_low" or btype == "com_low" or btype == "res_mid" else TOWER_TINTS
	var tint: Color = tints[rng.randi_range(0, tints.size() - 1)]
	var abandoned: bool = b["status"] == "abandoned" or b["status"] == "burning" or b["status"] == "flooded"
	if abandoned:
		tint = tint * Color(0.78, 0.74, 0.70)
	var shop: bool = btype == "com_low" or btype == "com_high" or btype == "mixed"
	var code := (128 if shop else 0) + (64 if abandoned else 0) + (int(b["id"]) * 37) % 64
	var attr := Color(clampf(tint.r, 0.0, 1.0), clampf(tint.g, 0.0, 1.0), clampf(tint.b, 0.0, 1.0), 1.0 - float(code) / 255.0)
	batch(root, 0.0, attr)
	return root

# Metropolis maps (tens of thousands of buildings): ordinary zoned buildings as a facade block with a roof cap,
# so the city builds in reasonable time; towers, landmarks and services keep their full models
var simple := false
var mobile_simple := false   # mobile large-city mode: also merges towers & apt complexes into 256 m chunks
var no_labels := false       # mobile large-city mode: skip per-building Label3D signs (thousands of draw calls)
const SIMPLE_TYPES := ["res_low", "res_mid", "res_high", "mixed", "com_low", "com_high", "office", "ind"]
const MOBILE_SIMPLE_TYPES := ["res_low", "res_mid", "res_high", "mixed", "com_low", "com_high", "office", "ind", "tower", "tower_res", "apt_complex", "park"]

func _build_simple(root: Node3D, b: Dictionary, w: float, d: float, h: float, rng: RandomNumberGenerator) -> void:
	var fmat: Material = pick_facade_mat(b)
	if us_style() and (b["type"] == "res_low" or b["type"] == "res_mid"):
		fmat = [mat_brick_red, mat_terracotta, mat_house_wall][int(b["style"]) % 3]
	var bw := w * 0.94
	var bd := d * 0.90
	if h > 45.0 and int(b["style"]) % 2 == 0:
		# a setback: lower block and a slimmer upper part
		var h1 := h * 0.6
		spawn_box(root, Vector3(0, h1 * 0.5, 0), Vector3(bw, h1, bd), 0.0, fmat)
		spawn_box(root, Vector3(0, h1 + (h - h1) * 0.5, 0), Vector3(bw * 0.72, h - h1, bd * 0.72), 0.0, fmat)
		spawn_box(root, Vector3(0, h + 0.4, 0), Vector3(bw * 0.74, 0.8, bd * 0.74), 0.0, mat_concrete)
	else:
		spawn_box(root, Vector3(0, h * 0.5, 0), Vector3(bw, h, bd), 0.0, fmat)
		spawn_box(root, Vector3(0, h + 0.4, 0), Vector3(bw + 0.4, 0.8, bd + 0.4), 0.0, mat_concrete)
	if not mobile_simple and us_style() and h < 60.0 and rng.randf() < 0.3:
		_water_tower(root, Vector3(bw * 0.2, h + 0.8, -bd * 0.2))

# Ultra-lean tower & apartment complex meshes for mobile large-city mode (merged into 256 m chunks, zero Label3Ds)
func _build_simple_tower(root: Node3D, b: Dictionary, w: float, d: float, h: float) -> void:
	var fmat: Material = pick_facade_mat(b)
	var pod_h := minf(22.0, h * 0.16)
	spawn_box(root, Vector3(0, pod_h * 0.5, 0), Vector3(w * 0.96, pod_h, d * 0.96), 0.0, fmat)
	if h >= 140.0:
		var h1 := (h - pod_h) * 0.62
		var h2 := (h - pod_h) - h1
		spawn_box(root, Vector3(0, pod_h + h1 * 0.5, 0), Vector3(w * 0.84, h1, d * 0.84), 0.0, fmat)
		spawn_box(root, Vector3(0, pod_h + h1 + h2 * 0.5, 0), Vector3(w * 0.66, h2, d * 0.66), 0.0, fmat)
		spawn_box(root, Vector3(0, h + 0.5, 0), Vector3(w * 0.68, 1.0, d * 0.68), 0.0, mat_concrete)
		if h >= 280.0:
			var sp_h := h * 0.14
			spawn_box(root, Vector3(0, h + sp_h * 0.5, 0), Vector3(1.6, sp_h, 1.6), 0.0, mat_aluminum)
	else:
		var sh := h - pod_h
		spawn_box(root, Vector3(0, pod_h + sh * 0.5, 0), Vector3(w * 0.88, sh, d * 0.88), 0.0, fmat)
		spawn_box(root, Vector3(0, h + 0.4, 0), Vector3(w * 0.90, 0.8, d * 0.90), 0.0, mat_concrete)

func _build_simple_complex(root: Node3D, b: Dictionary) -> void:
	var w: float = b["w"]
	var d: float = b["d"]
	var h: float = b["h"]
	var lay := complex_layout(w, d, h, int(b["id"]) * 131 + 7)
	spawn_box(root, Vector3(0, 0.22, 0), Vector3(w, 0.12, d), 0.0, mat_lawn)
	var fmat: Material = pick_facade_mat(b)
	for dong in lay:
		var dp := Vector3(dong["x"], 0.0, dong["z"])
		var dw: float = dong["w"]
		var dd: float = dong["d"]
		var dh: float = dong["h"]
		spawn_box(root, dp + Vector3(0, dh * 0.5, 0), Vector3(dw, dh, dd), 0.0, fmat)
		spawn_box(root, dp + Vector3(0, dh + 0.6, 0), Vector3(dw + 0.4, 1.2, dd + 0.4), 0.0, mat_concrete)

# American city look (real-city maps abroad): brownstone row houses, no Korean shop signs
static func us_style() -> bool:
	return str(RealCities.cfg().get("style", "kr")) == "us"

# A real tower at its mapped height: podium, shaft with setbacks by height class, crown or spire
func _build_tower(root: Node3D, b: Dictionary, w: float, d: float, h: float, rng: RandomNumberGenerator) -> void:
	var fmat := pick_facade_mat(b)
	var res: bool = b["type"] == "tower_res"
	var st: int = b["style"]
	if h < 90.0 or res and h < 160.0:
		# mid-rise slab: stone or glass box with a cornice and rooftop plant (and a timber water tank in NYC)
		_build_skyscraper_detail(root, w * 0.96, d * 0.96, h, fmat, "office", 3, 3 if res else (st % 4))
		if us_style() and rng.randf() < 0.55:
			_water_tower(root, Vector3(w * 0.18, h + 1.0, -d * 0.15))
		return
	var pod_h := minf(28.0, h * 0.14)
	spawn_box(root, Vector3(0, pod_h * 0.5, 0), Vector3(w, pod_h, d), 0.0, mat_granite_dark if res else fmat)
	spawn_box(root, Vector3(0, pod_h + 0.5, 0), Vector3(w + 0.8, 1.0, d + 0.8), 0.0, mat_concrete)
	if st % 3 == 0 and h >= 180.0:
		# Art-deco setbacks: the shaft narrows in three steps to a crown and mast
		var y := pod_h
		var tiers := [[0.88, 0.46], [0.70, 0.30], [0.50, 0.24]]
		for t in tiers:
			var th: float = (h - pod_h) * float(t[1])
			spawn_box(root, Vector3(0, y + th * 0.5, 0), Vector3(w * float(t[0]), th, d * float(t[0])), 0.0, fmat)
			_spawn_corner_pilasters(root, w * float(t[0]), d * float(t[0]), y, th, mat_stone_white)
			y += th
			spawn_box(root, Vector3(0, y + 0.4, 0), Vector3(w * float(t[0]) + 0.6, 0.8, d * float(t[0]) + 0.6), 0.0, mat_stone_white)
		var mast_h := h * 0.12
		var m := add_mesh_node(root, "Mast", make_cyl(0.25, 1.4, mast_h), mat_aluminum)
		m.position = Vector3(0, y + mast_h * 0.5, 0)
		spawn_box(root, Vector3(0, y + mast_h + 0.5, 0), Vector3(0.6, 0.6, 0.6), 0.0, mat_beacon_red)
	elif st % 3 == 1 or h >= 380.0:
		# sleek glass supertall: slim shaft, slight top taper, spire on the tallest
		var shaft := h - pod_h
		spawn_box(root, Vector3(0, pod_h + shaft * 0.42, 0), Vector3(w * 0.82, shaft * 0.84, d * 0.82), 0.0, fmat)
		spawn_box(root, Vector3(0, pod_h + shaft * 0.92, 0), Vector3(w * 0.70, shaft * 0.16, d * 0.70), 0.0, fmat)
		spawn_box(root, Vector3(0, h + 0.5, 0), Vector3(w * 0.72, 1.0, d * 0.72), 0.0, mat_aluminum)
		if h >= 300.0:
			var sp_h := h * 0.16
			var sp := add_mesh_node(root, "Spire", make_cyl(0.3, 1.6, sp_h), mat_bridge_steel)
			sp.position = Vector3(0, h + sp_h * 0.5, 0)
			spawn_box(root, Vector3(0, h + sp_h + 0.4, 0), Vector3(0.7, 0.7, 0.7), 0.0, mat_beacon_red)
	else:
		# corporate curtain wall with a mechanical band and a flat crown
		_build_skyscraper_detail(root, w * 0.94, d * 0.94, h, fmat, "office", 4, 3)

# The wooden water tank on a steel stand seen on New York roofs
func _water_tower(root: Node3D, p: Vector3) -> void:
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			spawn_box(root, p + Vector3(sx * 1.2, 1.4, sz * 1.2), Vector3(0.22, 2.8, 0.22), 0.0, mat_bridge_steel)
	var tank := add_mesh_node(root, "WaterTank", make_cyl(1.7, 1.8, 3.6), mat_wood_clad)
	tank.position = p + Vector3(0, 4.6, 0)
	var cap := add_mesh_node(root, "TankRoof", make_cone(1.9, 1.3), mat_roof_dark)
	cap.position = p + Vector3(0, 7.05, 0)

# Brownstone / brick row houses: narrow 3–5 storey houses side by side, stoops, bay windows, cornices
func _build_brownstone(root: Node3D, w: float, d: float, h: float, style: int, rng: RandomNumberGenerator) -> void:
	var n := maxi(1, int(round(w / 6.2)))
	var uw := w / float(n)
	var bd := d * 0.78
	var bz := -d * 0.08
	var mats: Array = [mat_brick_red, mat_terracotta, mat_house_wall]
	for i in range(n):
		var x := -w * 0.5 + uw * (float(i) + 0.5)
		var floors := clampi(int(h / 3.4) + rng.randi_range(-1, 1), 3, 6)
		var uh := float(floors) * 3.4
		var m: Material = mats[(style + i) % mats.size()]
		spawn_box(root, Vector3(x, uh * 0.5, bz), Vector3(uw - 0.15, uh, bd), 0.0, m)
		# cornice and stoop
		spawn_box(root, Vector3(x, uh + 0.35, bz + bd * 0.5 + 0.2), Vector3(uw - 0.1, 0.7, 0.6), 0.0, mat_stone_white)
		spawn_box(root, Vector3(x - uw * 0.22, 0.9, bz + bd * 0.5 + 1.4), Vector3(1.6, 1.8, 2.6), 0.0, mat_granite_dark)
		if (i + style) % 2 == 0:
			spawn_box(root, Vector3(x + uw * 0.15, 5.2, bz + bd * 0.5 + 0.6), Vector3(uw * 0.42, 5.6, 1.2), 0.0, m)   # bay window
		if rng.randf() < 0.18:
			_water_tower(root, Vector3(x, uh, bz - bd * 0.2))

func pick_facade_mat(b: Dictionary) -> Material:
	if mobile_simple:
		var bt: String = b["type"]
		return mat_glass_blue if (bt == "office" or bt == "landmark" or bt == "tower" or bt == "com_high") else mat_apt_white
	var st: int = b["style"]
	match b["type"]:
		"office", "landmark", "tower":
			return [mat_glass_blue, mat_glass_gold, mat_glass_emerald, mat_glass_dark][st % 4]
		"tower_res":
			return [mat_stone_white, mat_terracotta, mat_glass_dark, mat_brick_red, mat_apt_cream][st % 5]
		"com_high":
			return [mat_glass_gold, mat_glass_blue, mat_glass_dark][st % 3]
		"res_high":
			return [mat_apt_white, mat_terracotta, mat_apt_cream, mat_stone_white][st % 4]
		"mixed":
			return [mat_glass_blue, mat_apt_white, mat_glass_dark, mat_apt_cream][st % 4]
		"apt_complex":
			return [mat_apt_white, mat_apt_cream][st % 2]
		"res_mid":
			return [mat_brick_red, mat_house_wall, mat_terracotta][st % 3]
		"res_low":
			return mat_house_wall
		"com_low":
			return mat_shop_wall
		"ind":
			return mat_industrial
		_:
			return mat_stone_white

# ---------------------------------------------------------------------------
# Lots & ground
# ---------------------------------------------------------------------------
func _build_lot(root: Node3D, btype: String, w: float, d: float, rng: RandomNumberGenerator) -> void:
	# Foundation plinth hides terrain slope under the lot
	spawn_box(root, Vector3(0, -1.35, 0), Vector3(w + 0.9, 3.2, d + 0.9), 0.0, mat_concrete)
	var surf: Material = mat_paving
	match btype:
		"res_low", "park", "sports_park", "botanical", "school", "university": surf = mat_lawn
		"ind", "solar", "coal_plant", "gas_plant", "water", "incinerator", "drain_pump", "cargo_terminal", "cargo_rail", "seaport", "airport": surf = mat_asphalt_lot
		"landfill": surf = mat_dirt
		"sewage", "welfare": surf = mat_lawn
		"wind": surf = mat_lawn
		"plaza", "res_high", "office", "com_high", "landmark", "hospital", "police", "fire", "com_low", "mixed", "metro_station": surf = mat_paving
		"res_mid": surf = mat_asphalt_lot
	spawn_box(root, Vector3(0, 0.26, 0), Vector3(w + 0.7, 0.12, d + 0.7), 0.0, surf)

func _build_construction(root: Node3D, w: float, d: float, h: float, rng: RandomNumberGenerator) -> void:
	spawn_box(root, Vector3(0, -1.35, 0), Vector3(w + 0.9, 3.2, d + 0.9), 0.0, mat_concrete)
	spawn_box(root, Vector3(0, 0.27, 0), Vector3(w + 0.6, 0.14, d + 0.6), 0.0, mat_dirt)
	# Perimeter fence
	for s in [-1.0, 1.0]:
		spawn_box(root, Vector3(0, 1.0, s * (d * 0.5 + 0.1)), Vector3(w + 0.4, 1.6, 0.12), 0.0, mat_scaffold)
		spawn_box(root, Vector3(s * (w * 0.5 + 0.1), 1.0, 0), Vector3(0.12, 1.6, d + 0.4), 0.0, mat_scaffold)
	var fh := clampf(h * 0.45, 4.0, 40.0)
	var cw := w * 0.66
	var cd := d * 0.62
	spawn_box(root, Vector3(0, 0.6, -d * 0.04), Vector3(cw + 1.0, 0.7, cd + 1.0), 0.0, mat_concrete)
	# Concrete core + column grid + floor slabs
	spawn_box(root, Vector3(0, fh * 0.5, -d * 0.04), Vector3(cw * 0.28, fh, cd * 0.30), 0.0, mat_concrete)
	for cx in [-0.5, 0.0, 0.5]:
		for cz in [-0.5, 0.5]:
			spawn_box(root, Vector3(cw * float(cx), fh * 0.5, -d * 0.04 + cd * float(cz)), Vector3(0.6, fh, 0.6), 0.0, mat_concrete)
	var y := 3.4
	while y < fh:
		spawn_box(root, Vector3(0, y, -d * 0.04), Vector3(cw, 0.35, cd), 0.0, mat_concrete)
		y += 3.4
	# Scaffold skin on two faces
	spawn_box(root, Vector3(0, fh * 0.5, -d * 0.04 + cd * 0.5 + 0.6), Vector3(cw + 0.8, fh, 0.15), 0.0, mat_aluminum)
	# Tower crane
	var ch := fh + 14.0
	var mx := w * 0.42
	var mz := -d * 0.40
	spawn_box(root, Vector3(mx, ch * 0.5, mz), Vector3(1.1, ch, 1.1), 0.0, mat_crane)
	var jib_yaw := rng.randf_range(0.0, TAU)
	var jdir := Vector3(sin(jib_yaw), 0, cos(jib_yaw))
	var jl := maxf(w, d) * 1.05
	spawn_beam(root, Vector3(mx, ch, mz) - jdir * 5.0, Vector3(mx, ch, mz) + jdir * jl, 0.75, mat_crane)
	spawn_box(root, Vector3(mx, ch + 1.6, mz), Vector3(1.4, 2.4, 1.4), 0.0, mat_crane)
	var cwp := Vector3(mx, ch - 0.6, mz) - jdir * 4.6
	spawn_box(root, cwp, Vector3(1.6, 1.4, 1.6), 0.0, mat_concrete)
	var hook := Vector3(mx, ch, mz) + jdir * jl * 0.6
	spawn_beam(root, hook, hook - Vector3(0, ch * 0.55, 0), 0.06, mat_granite_dark)
	# Material pallets
	spawn_box(root, Vector3(-w * 0.32, 0.8, d * 0.34), Vector3(3.0, 1.0, 2.0), 0.4, mat_wood_bench)
	spawn_box(root, Vector3(-w * 0.18, 0.9, d * 0.36), Vector3(2.2, 1.2, 1.6), -0.2, mat_aluminum)

# ---------------------------------------------------------------------------
# Residential low density — detached houses with yards
# ---------------------------------------------------------------------------
func _gable(root: Node3D, center: Vector3, along_x: float, across: float, rise: float, mat: Material, ridge_along_x: bool) -> void:
	var pr := PrismMesh.new()
	pr.size = Vector3(across, rise, along_x)
	var n := add_mesh_node(root, "Gable", pr, mat)
	n.position = center
	if ridge_along_x:
		n.rotation.y = PI * 0.5

# ---------------------------------------------------------------------------
# Korean street character: Hangul shop signs (간판), church neon crosses (교회 십자가)
# ---------------------------------------------------------------------------
func _korean_details(root: Node3D, b: Dictionary, w: float, d: float, h: float, rng: RandomNumberGenerator) -> void:
	if no_labels:
		return
	var t: String = b["type"]
	var idh: int = (int(b["id"]) * 2654435761) % 1000
	if b.get("hanok", false) or is_gas_station(b):
		return
	var is_simple_box: bool = (mobile_simple and b["status"] == "active" and MOBILE_SIMPLE_TYPES.has(t)) or (simple and bool(b["zoned"]) and SIMPLE_TYPES.has(t) and b["status"] != "building")
	if (t == "com_low" or t == "mixed" or t == "com_high") and b["status"] == "active":
		var words: Array = HAGWON_WORDS if b.get("hagwon", false) else SHOP_WORDS
		var n := 1 if t == "com_high" else 2
		# Match exact front wall plane & solid height of each building model so signs never float in mid-air
		var wall_hw := w * 0.43
		var wall_z := d * 0.45
		var base_y := 0.0
		var mount_h := minf(h, 9.0)
		if is_simple_box:
			wall_hw = w * 0.47
			wall_z = d * 0.45
			mount_h = minf(h, 9.5)
		elif t == "com_low":
			wall_hw = w * 0.43
			wall_z = d * 0.5 - 1.2     # _build_shop front wall: bz + bd*0.5 == d*0.5 - 1.2
			base_y = 0.3
			mount_h = minf(h, 9.5)
		elif t == "mixed":
			wall_hw = w * 0.46         # _build_mixed podium: pw = w*0.92, pd = d*0.86, pod_h = 8.0
			wall_z = d * 0.43
			mount_h = minf(h, 8.0)
		elif t == "com_high":
			var fw := minf(w, d) * 0.92
			wall_hw = fw * 0.5
			wall_z = fw * 0.5
			mount_h = minf(9.0, h * 0.22) if h >= 32.0 else minf(h, 9.5)
		var avail_h := mount_h - 2.6
		if avail_h >= 1.6:
			for k in range(n):
				var word: String = words[(idh / 7 + k * 5) % words.size()]
				var sx := maxf(0.4, wall_hw - 0.55) * (1.0 if k == 0 else -1.0)
				var sh := clampf(1.1 + 0.78 * float(word.length()), 1.8, minf(4.6, avail_h))
				var sy_min := base_y + 2.3 + sh * 0.5
				var sy_max := maxf(sy_min, base_y + mount_h - sh * 0.5 - 0.25)
				var sy := clampf(base_y + mount_h * 0.62, sy_min, sy_max)
				var sign_d := 0.92
				var sign_z := wall_z + sign_d * 0.5 + 0.10
				var cm: Material = mat_sign_cols[(idh + k * 3) % mat_sign_cols.size()]
				spawn_box(root, Vector3(sx, sy, sign_z), Vector3(0.22, sh, sign_d), 0.0, cm)
				# Top & bottom steel brackets physically anchoring the sign into the wall face
				for by_off in [-sh * 0.36, sh * 0.36]:
					spawn_box(root, Vector3(sx, sy + float(by_off), wall_z + 0.14), Vector3(0.14, 0.12, 0.52), 0.0, mat_granite_dark)
				var vt := ""
				for ci in range(word.length()):
					vt += word[ci] + ("\n" if ci < word.length() - 1 else "")
				for face in [1.0, -1.0]:
					var lb := Label3D.new()
					lb.text = vt
					lb.font_size = 64
					lb.pixel_size = 0.0098
					lb.outline_size = 9
					lb.outline_modulate = Color(0, 0, 0, 0.6)
					lb.line_spacing = -16.0
					lb.position = Vector3(sx + 0.13 * face, sy, sign_z)
					lb.rotation.y = PI * 0.5 * face
					lb.visibility_range_end = 330.0
					root.add_child(lb)
	# A red neon cross on roughly one rooftop in nine low-rise blocks (lit at night), centered on actual roof
	if (t == "res_mid" or t == "com_low" or t == "mixed") and idh % 9 == 0:
		var top := h + (0.9 if t == "com_low" else (1.2 if t == "mixed" else 0.5))
		var cx := w * 0.14 if t == "mixed" else w * 0.18
		var cz := -d * 0.06
		if t == "com_low":
			cz = d * 0.5 - d * 0.31 - 1.2   # center of _build_shop roof
		elif t == "mixed":
			cz = -d * 0.086                 # center of _build_mixed upper tower roof
		spawn_box(root, Vector3(cx, top - 0.3, cz), Vector3(1.2, 1.0, 1.2), 0.0, mat_roof_dark)
		spawn_box(root, Vector3(cx, top + 2.4, cz), Vector3(0.32, 4.8, 0.32), 0.0, mat_neon_red)
		spawn_box(root, Vector3(cx, top + 3.5, cz), Vector3(2.2, 0.32, 0.32), 0.0, mat_neon_red)

# A roadside filling station on roughly one neighbourhood-shop lot in fourteen
static func is_gas_station(b: Dictionary) -> bool:
	return b["type"] == "com_low" and not b.get("hanok", false) and (int(b["id"]) * 7919) % 14 == 3

# Flat Hangul sign board (horizontal), facing +z of the building
func _sign_board(root: Node3D, text: String, pos: Vector3, width: float, mat: Material, font: int = 64) -> void:
	spawn_box(root, pos, Vector3(width, 1.3, 0.25), 0.0, mat)
	if no_labels:
		return
	var lb := Label3D.new()
	lb.text = text
	lb.font_size = font
	lb.pixel_size = 0.012
	lb.outline_size = 8
	lb.outline_modulate = Color(0, 0, 0, 0.5)
	lb.position = pos + Vector3(0, 0, 0.14)
	lb.visibility_range_end = 400.0
	root.add_child(lb)

# 기와지붕 (팔작지붕 느낌): gabled tile roof with hipped ends, white-edged ridge and upturned eave corners
func _hanok_roof(root: Node3D, c: Vector3, ln: float, dp: float, rise: float) -> void:
	var main := PrismMesh.new()
	main.size = Vector3(dp, rise, ln)
	var m := add_mesh_node(root, "Giwa", main, mat_giwa)
	m.position = c + Vector3(0, rise * 0.5, 0)
	m.rotation.y = PI * 0.5
	for s in [-1.0, 1.0]:
		var hip := PrismMesh.new()
		hip.size = Vector3(dp * 0.98, rise * 0.62, dp * 0.42)
		var hn := add_mesh_node(root, "GiwaHip", hip, mat_giwa)
		hn.position = c + Vector3(s * (ln * 0.5 + dp * 0.12), rise * 0.31, 0)
	# ridge (용마루) with white mortar edge
	spawn_box(root, c + Vector3(0, rise + 0.12, 0), Vector3(ln * 0.92, 0.3, 0.42), 0.0, mat_giwa)
	spawn_box(root, c + Vector3(0, rise - 0.02, 0), Vector3(ln * 0.92, 0.08, 0.5), 0.0, mat_plaster)
	# upturned eave corners (추녀)
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			spawn_beam(root, c + Vector3(sx * ln * 0.42, 0.25, sz * dp * 0.36), c + Vector3(sx * (ln * 0.5 + dp * 0.2), 0.75, sz * (dp * 0.5 + 0.25)), 0.32, mat_giwa)

# 한옥: stone plinth, timber posts, plastered walls with lattice doors, tiled roof, stone wall and gate.
# shop = 한옥 상가 (open front with a wooden sign board, like Insadong / Bukchon)
func _build_hanok(root: Node3D, w: float, d: float, shop: bool, rng: RandomNumberGenerator) -> void:
	var bw := w * (0.80 if shop else 0.62)
	var bd := d * (0.46 if shop else 0.38)
	var bz := d * 0.5 - bd * 0.5 - (1.4 if shop else d * 0.22)
	var wall_h := 2.8
	spawn_box(root, Vector3(0, 0.3 + 0.3, bz), Vector3(bw + 0.8, 0.6, bd + 0.8), 0.0, mat_stone_base)   # 기단
	var y0 := 0.9
	spawn_box(root, Vector3(0, y0 + wall_h * 0.5, bz), Vector3(bw, wall_h, bd), 0.0, mat_plaster)
	# posts & lintels
	var nposts := maxi(3, int(bw / 2.6))
	for i in range(nposts + 1):
		var px := -bw * 0.5 + bw * float(i) / float(nposts)
		for sz in [-1.0, 1.0]:
			spawn_box(root, Vector3(px, y0 + wall_h * 0.5, bz + sz * (bd * 0.5 + 0.02)), Vector3(0.28, wall_h, 0.28), 0.0, mat_timber)
	for sz in [-1.0, 1.0]:
		spawn_box(root, Vector3(0, y0 + wall_h - 0.2, bz + sz * (bd * 0.5 + 0.04)), Vector3(bw, 0.3, 0.2), 0.0, mat_timber)
	# lattice door panels (창호) on the front
	for i in range(nposts):
		var px := -bw * 0.5 + bw * (float(i) + 0.5) / float(nposts)
		spawn_box(root, Vector3(px, y0 + 1.15, bz + bd * 0.5 + 0.05), Vector3(bw / float(nposts) * 0.7, 1.9, 0.06), 0.0, mat_wood_bench if shop else mat_timber)
	# 툇마루 (wooden veranda) for houses
	if not shop:
		spawn_box(root, Vector3(0, y0 + 0.05, bz + bd * 0.5 + 0.6), Vector3(bw * 0.9, 0.12, 1.0), 0.0, mat_wood_bench)
	_hanok_roof(root, Vector3(0, y0 + wall_h, bz), bw + 1.6, bd + 2.0, 1.9 + bd * 0.08)
	if shop:
		_sign_board(root, ["전통찻집", "한과", "공예방", "전통주", "한복대여", "도자기", "국밥"][rng.randi_range(0, 6)], Vector3(0, y0 + wall_h - 0.9, bz + bd * 0.5 + 0.35), minf(bw * 0.5, 5.0), mat_timber, 72)
		return
	# ㄱ자 wing on larger lots
	if w > 13.0 and rng.randf() < 0.6:
		var ww := bd * 0.9
		var wd := bw * 0.45
		var wx := bw * 0.5 - ww * 0.5
		var wz := bz + bd * 0.5 + wd * 0.5
		spawn_box(root, Vector3(wx, 0.6, wz), Vector3(ww + 0.6, 0.6, wd + 0.6), 0.0, mat_stone_base)
		spawn_box(root, Vector3(wx, y0 + wall_h * 0.5, wz), Vector3(ww, wall_h, wd), 0.0, mat_plaster)
		var wing := PrismMesh.new()
		wing.size = Vector3(ww + 1.6, 1.6, wd + 0.6)
		var wn := add_mesh_node(root, "GiwaWing", wing, mat_giwa)
		wn.position = Vector3(wx, y0 + wall_h + 0.8, wz)
	# 담장: stone wall with tiled coping, and a gate (대문) on the street side
	var gate_w := 2.6
	for side in [-1.0, 1.0]:
		var seg_len := (w - gate_w) * 0.5 - 0.4
		var sx: float = side * (gate_w * 0.5 + seg_len * 0.5)
		spawn_box(root, Vector3(sx, 0.3 + 0.8, d * 0.5 - 0.4), Vector3(seg_len, 1.6, 0.45), 0.0, mat_stone_base)
		spawn_box(root, Vector3(sx, 0.3 + 1.7, d * 0.5 - 0.4), Vector3(seg_len + 0.2, 0.22, 0.75), 0.0, mat_giwa)
		spawn_box(root, Vector3(side * (w * 0.5 - 0.4), 0.3 + 0.8, 0), Vector3(0.45, 1.6, d - 0.8), 0.0, mat_stone_base)
		spawn_box(root, Vector3(side * (w * 0.5 - 0.4), 0.3 + 1.7, 0), Vector3(0.75, 0.22, d - 0.8), 0.0, mat_giwa)
	var gate := PrismMesh.new()
	gate.size = Vector3(1.4, 0.9, gate_w + 1.0)
	var gn := add_mesh_node(root, "GateRoof", gate, mat_giwa)
	gn.position = Vector3(0, 0.3 + 2.9, d * 0.5 - 0.4)
	gn.rotation.y = PI * 0.5
	for sx in [-1.0, 1.0]:
		spawn_box(root, Vector3(sx * gate_w * 0.5, 0.3 + 1.25, d * 0.5 - 0.4), Vector3(0.3, 2.5, 0.3), 0.0, mat_timber)
	spawn_box(root, Vector3(0, 0.3 + 1.1, d * 0.5 - 0.45), Vector3(gate_w - 0.3, 2.2, 0.12), 0.0, mat_timber)

# 주유소: canopy over pump islands, small shop, tall price pole
func _build_gas_station(root: Node3D, w: float, d: float) -> void:
	spawn_box(root, Vector3(0, 0.33, 0), Vector3(w - 0.6, 0.06, d - 0.6), 0.0, mat_asphalt_lot)
	var cz := d * 0.12
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			spawn_box(root, Vector3(sx * w * 0.28, 0.3 + 2.6, cz + sz * d * 0.16), Vector3(0.4, 5.2, 0.4), 0.0, mat_aluminum)
	spawn_box(root, Vector3(0, 0.3 + 5.4, cz), Vector3(w * 0.78, 0.7, d * 0.5), 0.0, mat_white_mark)
	spawn_box(root, Vector3(0, 0.3 + 5.4, cz + d * 0.25 + 0.02), Vector3(w * 0.78, 0.5, 0.06), 0.0, mat_red_accent)
	for sx in [-1.0, 1.0]:
		spawn_box(root, Vector3(sx * w * 0.14, 0.3 + 0.2, cz), Vector3(1.0, 0.4, 3.2), 0.0, mat_concrete)
		spawn_box(root, Vector3(sx * w * 0.14, 0.3 + 1.2, cz), Vector3(0.7, 1.6, 0.9), 0.0, mat_red_accent)
	spawn_box(root, Vector3(-w * 0.18, 0.3 + 1.7, -d * 0.32), Vector3(w * 0.5, 3.4, d * 0.26), 0.0, mat_shop_wall)
	_sign_board(root, "주유소", Vector3(0, 0.3 + 5.4, cz + d * 0.25 + 0.06), 4.0, mat_red_accent, 80)
	spawn_box(root, Vector3(w * 0.42, 0.3 + 3.5, d * 0.42), Vector3(0.5, 7.0, 0.5), 0.0, mat_aluminum)
	_sign_board(root, "휘발유·경유", Vector3(w * 0.42, 0.3 + 6.6, d * 0.42 + 0.3), 3.0, mat_blue_accent, 52)

# 전통시장: long arcade roof over rows of stalls with colourful awnings and a gate sign
func _build_market(root: Node3D, w: float, d: float, rng: RandomNumberGenerator, mname: String = "") -> void:
	spawn_box(root, Vector3(0, 0.34, 0), Vector3(w - 1.0, 0.08, d - 1.0), 0.0, mat_paving)
	var aisle := 4.0
	for side in [-1.0, 1.0]:
		var n := int((w - 4.0) / 3.4)
		for i in range(n):
			var x := -w * 0.5 + 2.0 + 3.4 * (float(i) + 0.5)
			var z: float = side * (aisle * 0.5 + 2.4)
			spawn_box(root, Vector3(x, 0.3 + 1.6, z), Vector3(3.1, 3.2, 4.2), 0.0, mat_shop_wall)
			spawn_box(root, Vector3(x, 0.3 + 2.5, z - side * 2.3), Vector3(3.1, 0.12, 1.2), 0.0, mat_awnings[rng.randi_range(0, mat_awnings.size() - 1)])
			spawn_box(root, Vector3(x, 0.3 + 0.9, z - side * 2.35), Vector3(2.6, 0.9, 0.9), 0.0, mat_containers[rng.randi_range(0, mat_containers.size() - 1)])
	# translucent arcade (아케이드) over the aisle
	for i in range(int(w / 6.0) + 1):
		var x := -w * 0.5 + 1.0 + 6.0 * float(i)
		for side in [-1.0, 1.0]:
			spawn_box(root, Vector3(x, 0.3 + 3.4, side * (aisle * 0.5 + 0.3)), Vector3(0.25, 6.8, 0.25), 0.0, mat_aluminum)
	spawn_box(root, Vector3(0, 0.3 + 6.9, 0), Vector3(w - 1.0, 0.18, aisle + 8.0), 0.0, mat_greenhouse)
	spawn_box(root, Vector3(0, 0.3 + 7.4, 0), Vector3(w - 1.0, 0.6, 0.4), 0.0, mat_aluminum)
	# entrance gate sign at both ends
	var name: String = mname if mname != "" else ["한빛", "중앙", "새마을", "동부", "남문", "서문"][rng.randi_range(0, 5)] + "시장"
	for sx in [-1.0, 1.0]:
		spawn_box(root, Vector3(sx * (w * 0.5 - 0.6), 0.3 + 4.0, 0), Vector3(0.6, 8.0, aisle + 1.2), 0.0, mat_red_accent)
		if not no_labels:
			var lb := Label3D.new()
			lb.text = name
			lb.font_size = 96
			lb.pixel_size = 0.014
			lb.outline_size = 10
			lb.position = Vector3(sx * (w * 0.5 - 0.25), 0.3 + 6.6, 0)
			lb.rotation.y = PI * 0.5 * sx
			lb.visibility_range_end = 450.0
			root.add_child(lb)

# KTX 역: long glazed concourse under a wave roof, platforms with canopies and a high-speed train set
func _build_ktx(root: Node3D, w: float, d: float, h: float) -> void:
	var hh := clampf(h, 14.0, 20.0)
	spawn_box(root, Vector3(0, 0.3 + hh * 0.5, d * 0.22), Vector3(w * 0.5, hh, d * 0.34), 0.0, mat_glass_blue)
	for k in range(6):
		var x := -w * 0.28 + float(k) * w * 0.112
		spawn_box(root, Vector3(x, 0.3 + hh + 0.6 + sin(float(k) * 1.1) * 0.8, d * 0.22), Vector3(w * 0.12, 0.5, d * 0.40), 0.0, mat_aluminum)
	_sign_board(root, "한빛역 KTX", Vector3(0, 0.3 + hh - 2.2, d * 0.22 + d * 0.17 + 0.2), 12.0, mat_blue_accent, 110)
	# platforms and canopies
	for z in [-d * 0.12, -d * 0.36]:
		spawn_box(root, Vector3(0, 0.3 + 0.6, z), Vector3(w * 0.96, 1.2, 4.0), 0.0, mat_concrete)
		spawn_box(root, Vector3(0, 0.3 + 5.2, z), Vector3(w * 0.9, 0.3, 5.0), 0.0, mat_roof_dark)
		for i in range(7):
			spawn_box(root, Vector3(-w * 0.42 + float(i) * w * 0.14, 0.3 + 3.0, z), Vector3(0.3, 4.4, 0.3), 0.0, mat_aluminum)
	# tracks and a train
	for z in [-d * 0.24, -d * 0.47]:
		spawn_box(root, Vector3(0, 0.3 + 0.12, z), Vector3(w, 0.24, 3.2), 0.0, mat_granite_dark)
	var tz := -d * 0.24
	for c in range(5):
		var cx := -w * 0.36 + float(c) * w * 0.17
		spawn_box(root, Vector3(cx, 0.3 + 2.0, tz), Vector3(w * 0.16, 3.4, 2.9), 0.0, mat_white_mark)
		spawn_box(root, Vector3(cx, 0.3 + 2.4, tz + 1.46), Vector3(w * 0.15, 0.7, 0.06), 0.0, mat_glass_dark)
		spawn_box(root, Vector3(cx, 0.3 + 1.2, tz + 1.47), Vector3(w * 0.16, 0.25, 0.05), 0.0, mat_blue_accent)
	var nose := PrismMesh.new()
	nose.size = Vector3(2.9, 3.4, 5.0)
	var nn := add_mesh_node(root, "Nose", nose, mat_white_mark)
	nn.position = Vector3(-w * 0.36 - w * 0.08 - 2.4, 0.3 + 2.0, tz)
	nn.rotation = Vector3(0, PI * 0.5, PI * 0.5)

# 국제 컨테이너 항만: 안벽 에이프런, 초대형 적색 갠트리 크레인 2기, 컬러 컨테이너 야드, 항만청사, 정박 컨테이너선
func _build_seaport(root: Node3D, w: float, d: float, _h: float, rng: RandomNumberGenerator) -> void:
	# Concrete quay apron along the waterfront edge (-Z)
	spawn_box(root, Vector3(0, 0.42, -d * 0.22), Vector3(w * 0.96, 0.35, d * 0.36), 0.0, mat_concrete)
	spawn_box(root, Vector3(0, 0.62, -d * 0.40), Vector3(w * 0.96, 0.22, 0.8), 0.0, mat_white_mark)
	# 2 towering Ship-to-Shore (STS) gantry cranes straddling the quay
	for gx in [-w * 0.24, w * 0.14]:
		for sx in [-3.4, 3.4]:
			for sz in [-4.5, 4.5]:
				spawn_box(root, Vector3(gx + sx, 0.3 + 11.5, -d * 0.22 + sz), Vector3(0.9, 23.0, 0.9), 0.0, mat_red_accent)
			# horizontal portal beam
			spawn_box(root, Vector3(gx + sx, 0.3 + 15.5, -d * 0.22), Vector3(0.7, 0.9, 10.2), 0.0, mat_red_accent)
		# upper boom cantilevering out over the moored container vessel
		spawn_box(root, Vector3(gx, 0.3 + 21.8, -d * 0.28), Vector3(7.6, 1.3, 24.0), 0.0, mat_red_accent)
		spawn_box(root, Vector3(gx, 0.3 + 25.4, -d * 0.22), Vector3(5.6, 2.2, 4.2), 0.0, mat_white_mark)
		# diagonal stay cables & spreader trolley
		spawn_box(root, Vector3(gx, 0.3 + 17.5, -d * 0.38), Vector3(3.2, 1.1, 2.2), 0.0, mat_crane)
		spawn_box(root, Vector3(gx, 0.3 + 13.0, -d * 0.38), Vector3(0.18, 8.2, 0.18), 0.0, mat_granite_dark)
		spawn_box(root, Vector3(gx, 0.3 + 8.8, -d * 0.38), Vector3(5.4, 0.45, 2.2), 0.0, mat_crane)
	# Moored container ship along waterfront edge
	var ship_z := -d * 0.46
	spawn_box(root, Vector3(-w * 0.05, 0.3 + 2.4, ship_z), Vector3(w * 0.68, 4.6, 9.2), 0.0, mat_granite_dark)
	spawn_box(root, Vector3(-w * 0.05, 0.3 + 0.9, ship_z), Vector3(w * 0.70, 1.2, 9.5), 0.0, mat_red_accent)
	# Ship wheelhouse bridge tower at stern
	spawn_box(root, Vector3(w * 0.22, 0.3 + 8.4, ship_z), Vector3(6.8, 7.6, 7.2), 0.0, mat_white_mark)
	spawn_box(root, Vector3(w * 0.22, 0.3 + 11.4, ship_z), Vector3(8.2, 1.6, 8.6), 0.0, mat_glass_dark)
	# Deck container stacks on ship
	for row in range(4):
		var rx := -w * 0.30 + float(row) * 8.2
		var tiers := rng.randi_range(2, 3)
		for t in range(tiers):
			var cmat := mat_containers[(row * 3 + t) % mat_containers.size()]
			spawn_box(root, Vector3(rx, 0.3 + 5.7 + float(t) * 2.1, ship_z - 1.8), Vector3(6.6, 2.0, 2.5), 0.0, cmat)
			spawn_box(root, Vector3(rx, 0.3 + 5.7 + float(t) * 2.1, ship_z + 1.8), Vector3(6.6, 2.0, 2.5), 0.0, mat_containers[(row + t + 2) % mat_containers.size()])
	# Landside container yard stacks (+Z)
	for lane in range(3):
		var lz := d * 0.06 + float(lane) * 5.8
		for col in range(5):
			var cx := -w * 0.36 + float(col) * 9.2
			var tiers := rng.randi_range(1, 3)
			for t in range(tiers):
				var cm := mat_containers[(lane * 5 + col + t) % mat_containers.size()]
				spawn_box(root, Vector3(cx, 0.3 + 1.15 + float(t) * 2.2, lz), Vector3(7.4, 2.1, 2.6), 0.0, cm)
	# Port Authority operations building on right side
	spawn_box(root, Vector3(w * 0.33, 0.3 + 5.5, d * 0.22), Vector3(14.5, 11.0, 12.0), 0.0, mat_stone_white)
	spawn_box(root, Vector3(w * 0.33, 0.3 + 6.8, d * 0.22 + 6.08), Vector3(12.2, 5.4, 0.14), 0.0, mat_glass_blue)
	_sign_board(root, "국제 컨테이너 항만", Vector3(w * 0.33, 0.3 + 10.2, d * 0.22 + 6.25), 11.0, mat_blue_accent, 96)

# 광역 화물철도역: 복선 화물철로, 대형 황색 레일 갠트리 크레인, 기관차+컨테이너 화차 편성, 화물 하역장
func _build_cargo_rail(root: Node3D, w: float, d: float, _h: float, rng: RandomNumberGenerator) -> void:
	# Twin freight rail ballast beds & tracks along -Z
	for tz in [-d * 0.26, -d * 0.04]:
		spawn_box(root, Vector3(0, 0.3 + 0.14, tz), Vector3(w * 0.96, 0.28, 3.8), 0.0, mat_granite_dark)
		for rs in [-1.1, 1.1]:
			spawn_box(root, Vector3(0, 0.3 + 0.32, tz + rs), Vector3(w * 0.96, 0.14, 0.18), 0.0, mat_aluminum)
	# Diesel-electric freight locomotive + 4 container flatcars on front track
	var fz := -d * 0.26
	spawn_box(root, Vector3(-w * 0.34, 0.3 + 2.2, fz), Vector3(11.0, 3.8, 3.0), 0.0, mat_red_accent)
	spawn_box(root, Vector3(-w * 0.38, 0.3 + 3.0, fz), Vector3(3.4, 1.5, 3.1), 0.0, mat_glass_dark)
	spawn_box(root, Vector3(-w * 0.34, 0.3 + 1.4, fz + 1.54), Vector3(10.6, 0.45, 0.08), 0.0, mat_crane)
	for car in range(4):
		var cx := -w * 0.16 + float(car) * 11.4
		spawn_box(root, Vector3(cx, 0.3 + 0.8, fz), Vector3(10.2, 0.55, 2.9), 0.0, mat_granite_dark)
		var cmat := mat_containers[(car * 2 + rng.randi_range(0, 3)) % mat_containers.size()]
		spawn_box(root, Vector3(cx, 0.3 + 2.3, fz), Vector3(9.0, 2.4, 2.5), 0.0, cmat)
	# Yellow Rail-Mounted Gantry (RMG) crane straddling both tracks
	for gx in [-w * 0.10, w * 0.22]:
		for sx in [-2.6, 2.6]:
			for sz in [-d * 0.38, d * 0.10]:
				spawn_box(root, Vector3(gx + sx, 0.3 + 7.2, sz), Vector3(0.75, 14.4, 0.75), 0.0, mat_crane)
		spawn_box(root, Vector3(gx, 0.3 + 14.4, -d * 0.14), Vector3(6.2, 1.2, d * 0.52), 0.0, mat_crane)
		spawn_box(root, Vector3(gx, 0.3 + 12.2, -d * 0.14), Vector3(2.8, 1.4, 2.4), 0.0, mat_glass_dark)
	# Corrugated freight depot & loading bays along +Z
	spawn_box(root, Vector3(-w * 0.12, 0.3 + 4.4, d * 0.28), Vector3(w * 0.62, 8.8, d * 0.28), 0.0, mat_industrial)
	spawn_box(root, Vector3(-w * 0.12, 0.3 + 9.0, d * 0.28), Vector3(w * 0.65, 0.45, d * 0.31), 0.0, mat_roof_dark)
	for b_i in range(5):
		var bx := -w * 0.36 + float(b_i) * (w * 0.12)
		spawn_box(root, Vector3(bx, 0.3 + 2.1, d * 0.28 + d * 0.14 + 0.06), Vector3(3.8, 3.6, 0.12), 0.0, mat_granite_dark)
	_sign_board(root, "광역 화물철도역", Vector3(-w * 0.12, 0.3 + 7.4, d * 0.28 + d * 0.14 + 0.20), 12.0, mat_blue_accent, 96)
	# Container holding pad on right
	for t in range(2):
		spawn_box(root, Vector3(w * 0.32, 0.3 + 1.15 + float(t) * 2.2, d * 0.26), Vector3(8.0, 2.1, 2.6), 0.0, mat_containers[(t + 1) % mat_containers.size()])

# 국제·지역공항: 곡면 유리 여객터미널 + 탑승교, 관제탑 + 레이더 돔, 활주로 노면표시, 주기장 여객기 2대
func _build_airport(root: Node3D, w: float, d: float, _h: float, _rng: RandomNumberGenerator) -> void:
	# Dark asphalt runway along -Z with crisp white threshold markings & centerline dashes
	var rz := -d * 0.27
	spawn_box(root, Vector3(0, 0.36, rz), Vector3(w * 0.96, 0.18, d * 0.34), 0.0, mat_granite_dark)
	for sx in [-1.0, 1.0]:
		for k in range(4):
			spawn_box(root, Vector3(sx * (w * 0.43), 0.47, rz - 4.8 + float(k) * 3.2), Vector3(5.2, 0.05, 1.3), 0.0, mat_white_mark)
	for dash in range(7):
		var dx := -w * 0.30 + float(dash) * (w * 0.10)
		spawn_box(root, Vector3(dx, 0.47, rz), Vector3(5.6, 0.05, 0.75), 0.0, mat_white_mark)
	# Main glass terminal concourse along +Z
	var tz := d * 0.27
	spawn_box(root, Vector3(-w * 0.06, 0.3 + 6.5, tz), Vector3(w * 0.58, 13.0, d * 0.28), 0.0, mat_glass_blue)
	for k in range(7):
		var kx := -w * 0.33 + float(k) * (w * 0.09)
		var arch_y := 13.5 + cos((float(k) - 3.0) * 0.45) * 2.2
		spawn_box(root, Vector3(kx, 0.3 + arch_y, tz), Vector3(w * 0.095, 0.65, d * 0.33), 0.0, mat_aluminum)
	_sign_board(root, "국제·지역공항", Vector3(-w * 0.06, 0.3 + 11.4, tz + d * 0.14 + 0.25), 15.0, mat_blue_accent, 110)
	# 3 boarding jetbridges connecting terminal to apron
	for jx in [-w * 0.24, -w * 0.06, w * 0.12]:
		spawn_box(root, Vector3(jx, 0.3 + 4.4, tz - d * 0.20), Vector3(2.4, 2.4, 8.2), 0.0, mat_concrete)
		spawn_box(root, Vector3(jx, 0.3 + 2.2, tz - d * 0.24), Vector3(0.55, 4.4, 0.55), 0.0, mat_aluminum)
	# Tall ATC Control Tower on right flank with angled glass cab & radar dome
	var atc_x := w * 0.35
	var atc_z := d * 0.20
	var shaft := add_mesh_node(root, "ATCShaft", make_cyl(2.6, 3.6, 26.0), mat_concrete)
	shaft.position = Vector3(atc_x, 0.3 + 13.0, atc_z)
	var cab := add_mesh_node(root, "ATCCab", make_cyl(5.2, 3.4, 4.4), mat_glass_dark)
	cab.position = Vector3(atc_x, 0.3 + 27.6, atc_z)
	var roof := add_mesh_node(root, "ATCRoof", make_cyl(5.6, 5.4, 0.9), mat_aluminum)
	roof.position = Vector3(atc_x, 0.3 + 30.2, atc_z)
	var dome := SphereMesh.new()
	dome.radius = 2.0
	dome.height = 4.0
	var dn := add_mesh_node(root, "ATCRadar", dome, mat_white_mark)
	dn.position = Vector3(atc_x, 0.3 + 32.0, atc_z)
	spawn_box(root, Vector3(atc_x, 0.3 + 34.4, atc_z), Vector3(0.35, 1.4, 0.35), 0.0, mat_beacon_red)
	# 2 parked white commercial airliners on the apron
	for px in [-w * 0.22, w * 0.08]:
		var pz := d * 0.02
		var fuse := add_mesh_node(root, "JetFuse", make_cyl(1.45, 1.45, 18.0), mat_white_mark)
		fuse.position = Vector3(px, 0.3 + 2.6, pz)
		fuse.rotation = Vector3(PI * 0.5, 0.0, 0.0)
		# swept main wings + tail stabilizer + vertical fin
		spawn_box(root, Vector3(px, 0.3 + 2.2, pz + 0.6), Vector3(17.5, 0.35, 3.2), 0.0, mat_aluminum)
		spawn_box(root, Vector3(px, 0.3 + 2.5, pz - 7.8), Vector3(6.8, 0.25, 1.8), 0.0, mat_aluminum)
		spawn_box(root, Vector3(px, 0.3 + 5.0, pz - 7.8), Vector3(0.42, 4.2, 2.8), 0.0, mat_blue_accent)
		# twin underwing engines
		for ex in [-3.4, 3.4]:
			var eng := add_mesh_node(root, "JetEng", make_cyl(0.65, 0.65, 2.6), mat_granite_dark)
			eng.position = Vector3(px + ex, 0.3 + 1.6, pz + 1.2)
			eng.rotation = Vector3(PI * 0.5, 0.0, 0.0)

# 컨벤션센터: wide exhibition hall with a sweeping roof, glass lobby, flag row and plaza
func _build_convention(root: Node3D, w: float, d: float, h: float) -> void:
	var hh := clampf(h, 16.0, 24.0)
	spawn_box(root, Vector3(0, 0.3 + hh * 0.5, -d * 0.1), Vector3(w * 0.86, hh, d * 0.6), 0.0, mat_stone_white)
	spawn_box(root, Vector3(0, 0.3 + hh * 0.35, d * 0.24), Vector3(w * 0.7, hh * 0.7, d * 0.12), 0.0, mat_glass_blue)
	for k in range(5):
		var z := -d * 0.36 + float(k) * d * 0.16
		spawn_box(root, Vector3(0, 0.3 + hh + 0.8 + sin(float(k) * 0.9) * 1.2, z), Vector3(w * 0.92, 0.6, d * 0.17), 0.0, mat_aluminum)
	spawn_box(root, Vector3(0, 0.36, d * 0.4), Vector3(w * 0.9, 0.12, d * 0.16), 0.0, mat_paving)
	for i in range(8):
		var x := -w * 0.35 + float(i) * w * 0.1
		spawn_box(root, Vector3(x, 0.3 + 4.0, d * 0.45), Vector3(0.12, 8.0, 0.12), 0.0, mat_aluminum)
		spawn_box(root, Vector3(x + 0.6, 0.3 + 7.3, d * 0.45), Vector3(1.1, 0.75, 0.04), 0.0, mat_sign_cols[i % mat_sign_cols.size()])
	_sign_board(root, "한빛 컨벤션센터", Vector3(0, 0.3 + hh * 0.7 + 0.9, d * 0.3 + 0.2), 14.0, mat_granite_dark, 110)

# 프로야구장: oval stands around a diamond, light towers and a scoreboard
func _build_ballpark(root: Node3D, w: float, d: float) -> void:
	var r := minf(w, d) * 0.46
	var field := add_mesh_node(root, "Field", make_cyl(r * 0.8, r * 0.8, 0.2), mat_park_turf)
	field.position = Vector3(0, 0.42, 0)
	var dirt := add_mesh_node(root, "Infield", make_cyl(r * 0.26, r * 0.26, 0.22), mat_dirt)
	dirt.position = Vector3(0, 0.45, r * 0.3)
	# stands: ring of sloped blocks
	var n := 28
	for i in range(n):
		var a := TAU * float(i) / float(n)
		if a > PI * 1.25 and a < PI * 1.75:
			continue   # open outfield side with the scoreboard
		var p := Vector3(cos(a) * r * 0.92, 0, sin(a) * r * 0.92)
		var st := spawn_box(root, p + Vector3(0, 0.3 + 5.0, 0), Vector3(r * 0.24, 10.0, 7.5), -a + PI * 0.5, mat_stone_white if i % 2 == 0 else mat_shop_wall)
		st.rotation.x = 0.0
		spawn_box(root, p * 1.04 + Vector3(0, 0.3 + 10.4, 0), Vector3(r * 0.25, 0.4, 4.0), -a + PI * 0.5, mat_blue_accent)
	# scoreboard
	spawn_box(root, Vector3(0, 0.3 + 9.0, -r * 0.95), Vector3(r * 0.6, 12.0, 1.2), 0.0, mat_granite_dark)
	spawn_box(root, Vector3(0, 0.3 + 10.0, -r * 0.95 + 0.7), Vector3(r * 0.5, 6.0, 0.1), 0.0, mat_glass_emerald)
	# light towers
	for k in range(6):
		var a := TAU * float(k) / 6.0 + 0.3
		var p := Vector3(cos(a) * r * 1.02, 0, sin(a) * r * 1.02)
		spawn_box(root, p + Vector3(0, 0.3 + 14.0, 0), Vector3(0.7, 28.0, 0.7), 0.0, mat_aluminum)
		spawn_box(root, p + Vector3(0, 0.3 + 28.6, 0), Vector3(4.0, 2.2, 0.6), -a + PI * 0.5, mat_lamp_glow)
	_sign_board(root, "한빛 야구장", Vector3(0, 0.3 + 13.4, -r * 0.95 + 0.7), 9.0, mat_red_accent, 96)

# 철도박물관: brick hall with an arched roof and a clock, outdoor display of a steam and a diesel locomotive
func _build_rail_museum(root: Node3D, w: float, d: float, h: float, mname: String) -> void:
	var hh := clampf(h, 9.0, 13.0)
	spawn_box(root, Vector3(-w * 0.2, 0.3 + hh * 0.5, -d * 0.18), Vector3(w * 0.5, hh, d * 0.5), 0.0, mat_brick_red)
	var arch := add_mesh_node(root, "Arch", make_cyl(d * 0.25, d * 0.25, w * 0.5), mat_roof_dark)
	arch.rotation.z = PI * 0.5
	arch.position = Vector3(-w * 0.2, 0.3 + hh, -d * 0.18)
	spawn_box(root, Vector3(-w * 0.2, 0.3 + hh + 2.0, -d * 0.18 + d * 0.25 + 0.2), Vector3(2.0, 2.0, 0.3), 0.0, mat_white_mark)
	_sign_board(root, mname if mname != "" else "철도박물관", Vector3(-w * 0.2, 0.3 + hh - 1.6, -d * 0.18 + d * 0.25 + 0.2), 9.0, mat_timber, 88)
	# rails and engines on display
	for z in [d * 0.18, d * 0.36]:
		spawn_box(root, Vector3(w * 0.05, 0.42, z), Vector3(w * 0.85, 0.14, 2.6), 0.0, mat_granite_dark)
	# 증기기관차 (black, boiler + cab + funnel)
	var boiler := add_mesh_node(root, "Boiler", make_cyl(1.2, 1.2, 8.0), mat_granite_dark)
	boiler.rotation.z = PI * 0.5
	boiler.position = Vector3(w * 0.1, 0.3 + 2.4, d * 0.18)
	spawn_box(root, Vector3(w * 0.1 - 5.0, 0.3 + 2.8, d * 0.18), Vector3(3.0, 3.6, 2.6), 0.0, mat_granite_dark)
	var funnel := add_mesh_node(root, "Funnel", make_cyl(0.45, 0.35, 1.6), mat_granite_dark)
	funnel.position = Vector3(w * 0.1 + 3.0, 0.3 + 4.2, d * 0.18)
	spawn_box(root, Vector3(w * 0.1, 0.3 + 0.9, d * 0.18), Vector3(10.0, 0.6, 2.4), 0.0, mat_red_accent)
	# 디젤기관차 (blue-and-white body)
	spawn_box(root, Vector3(w * 0.12, 0.3 + 2.3, d * 0.36), Vector3(14.0, 3.2, 2.8), 0.0, mat_blue_accent)
	spawn_box(root, Vector3(w * 0.12, 0.3 + 2.0, d * 0.36 + 1.42), Vector3(14.0, 0.5, 0.05), 0.0, mat_white_mark)

# 변전소 (154 kV): fenced yard with transformers, gantries and a control house
func _build_substation_bld(root: Node3D, w: float, d: float) -> void:
	spawn_box(root, Vector3(0, 0.36, 0), Vector3(w - 1.0, 0.1, d - 1.0), 0.0, mat_paving)
	for k in range(3):
		var x := (float(k) - 1.0) * w * 0.26
		spawn_box(root, Vector3(x, 0.3 + 1.6, 0), Vector3(3.6, 3.2, 4.2), 0.0, mat_aluminum)
		for s in [-1.0, 1.0]:
			spawn_box(root, Vector3(x + s * 1.2, 0.3 + 3.9, 0), Vector3(0.3, 1.6, 0.3), 0.0, mat_white_mark)
	for z in [-d * 0.32, d * 0.06]:
		for s in [-1.0, 1.0]:
			spawn_box(root, Vector3(s * w * 0.42, 0.3 + 6.0, z), Vector3(0.5, 12.0, 0.5), 0.0, mat_aluminum)
		spawn_box(root, Vector3(0, 0.3 + 11.8, z), Vector3(w * 0.86, 0.5, 0.5), 0.0, mat_aluminum)
	spawn_box(root, Vector3(0, 0.3 + 2.0, d * 0.34), Vector3(w * 0.4, 4.0, d * 0.18), 0.0, mat_stone_white)
	_sign_board(root, "변전소", Vector3(0, 0.3 + 3.0, d * 0.43 + 0.1), 4.0, mat_blue_accent, 64)
	for s in [-1.0, 1.0]:
		spawn_box(root, Vector3(s * (w * 0.5 - 0.3), 0.3 + 1.1, 0), Vector3(0.1, 2.2, d - 0.6), 0.0, mat_aluminum)
		spawn_box(root, Vector3(0, 0.3 + 1.1, s * (d * 0.5 - 0.3)), Vector3(w - 0.6, 2.2, 0.1), 0.0, mat_aluminum)

# 광역상수도 가압장·배수지: two round tanks, pump house and pipes
func _build_kwater(root: Node3D, w: float, d: float) -> void:
	for s in [-1.0, 1.0]:
		var tank := add_mesh_node(root, "Tank", make_cyl(d * 0.3, d * 0.3, 7.0), mat_concrete)
		tank.position = Vector3(s * w * 0.24, 0.3 + 3.5, -d * 0.08)
		var top := add_mesh_node(root, "TankTop", make_cyl(d * 0.3 - 0.3, d * 0.3 - 0.3, 0.3), mat_blue_accent)
		top.position = Vector3(s * w * 0.24, 0.3 + 7.1, -d * 0.08)
	spawn_box(root, Vector3(0, 0.3 + 2.2, d * 0.32), Vector3(w * 0.4, 4.4, d * 0.22), 0.0, mat_white_mark)
	_sign_board(root, "K-water 가압장", Vector3(0, 0.3 + 3.4, d * 0.43 + 0.1), 6.0, mat_blue_accent, 60)
	var pipe := add_mesh_node(root, "Pipe", make_cyl(0.6, 0.6, w * 0.6), mat_bridge_steel)
	pipe.rotation.z = PI * 0.5
	pipe.position = Vector3(0, 0.3 + 1.0, d * 0.16)

# 행정복지센터: three-storey civic block, glass entrance, flag poles (태극기) and the centre's name
func _build_community(root: Node3D, w: float, d: float, h: float, cname: String = "") -> void:
	var bw := w * 0.78
	var bd := d * 0.6
	var bz := -d * 0.1
	var hh := clampf(h, 10.0, 13.0)
	spawn_box(root, Vector3(0, 0.3 + hh * 0.5, bz), Vector3(bw, hh, bd), 0.0, mat_stone_white)
	spawn_box(root, Vector3(0, 0.3 + hh + 0.3, bz), Vector3(bw + 0.4, 0.6, bd + 0.4), 0.0, mat_roof_dark)
	spawn_box(root, Vector3(0, 0.3 + 1.8, bz + bd * 0.5 + 0.1), Vector3(bw * 0.36, 3.6, 0.2), 0.0, mat_glass_blue)
	spawn_box(root, Vector3(0, 0.3 + 3.9, bz + bd * 0.5 + 1.2), Vector3(bw * 0.44, 0.3, 2.6), 0.0, mat_concrete)
	var sign_t := cname if cname != "" else "행정복지센터"
	_sign_board(root, sign_t, Vector3(0, 0.3 + hh - 1.3, bz + bd * 0.5 + 0.15), minf(bw * 0.9, 1.4 + 0.95 * float(sign_t.length())), mat_blue_accent, 72)
	for k in range(3):
		var px := -w * 0.38 + float(k) * 1.6
		spawn_box(root, Vector3(px, 0.3 + 4.0, d * 0.4), Vector3(0.12, 8.0, 0.12), 0.0, mat_aluminum)
		spawn_box(root, Vector3(px + 0.6, 0.3 + 7.3, d * 0.4), Vector3(1.1, 0.75, 0.04), 0.0, mat_plaster if k == 0 else mat_blue_accent)

# 공공도서관: low volume with a big glazed reading room and a book-stack tower
func _build_library(root: Node3D, w: float, d: float, h: float, lname: String = "") -> void:
	var hh := clampf(h, 9.0, 12.0)
	spawn_box(root, Vector3(-w * 0.08, 0.3 + hh * 0.5, -d * 0.08), Vector3(w * 0.7, hh, d * 0.6), 0.0, mat_terracotta)
	spawn_box(root, Vector3(w * 0.2, 0.3 + hh * 0.35, d * 0.12), Vector3(w * 0.46, hh * 0.7, d * 0.5), 0.0, mat_glass_blue)
	spawn_box(root, Vector3(w * 0.2, 0.3 + hh * 0.7 + 0.2, d * 0.12), Vector3(w * 0.5, 0.4, d * 0.54), 0.0, mat_roof_dark)
	spawn_box(root, Vector3(0, 0.42, d * 0.42), Vector3(w * 0.8, 0.14, d * 0.12), 0.0, mat_lawn)
	var lt := lname if lname != "" else "시립도서관"
	_sign_board(root, lt, Vector3(-w * 0.08, 0.3 + hh - 1.2, -d * 0.08 + d * 0.3 + 0.15), minf(w * 0.68, 1.4 + 0.95 * float(lt.length())), mat_timber, 72)

# 다가구 주택: two-to-three storey flat-roofed family house with green roof paint, water tank and outside stair
func _build_dagagu(root: Node3D, w: float, d: float, h: float, lvl: int, rng: RandomNumberGenerator) -> void:
	var bw := w * 0.72
	var bd := d * 0.58
	var bz := -d * 0.1
	var hh := clampf(h, 6.6, 10.5)
	var wall: Material = [mat_brick_red, mat_house_wall, mat_terracotta][rng.randi_range(0, 2)]
	spawn_box(root, Vector3(0, 0.3 + hh * 0.5, bz), Vector3(bw, hh, bd), 0.0, wall)
	spawn_box(root, Vector3(0, 0.3 + hh + 0.05, bz), Vector3(bw - 0.3, 0.12, bd - 0.3), 0.0, mat_roof_green)
	for s in [-1.0, 1.0]:
		spawn_box(root, Vector3(0, 0.3 + hh + 0.4, bz + s * (bd * 0.5 - 0.1)), Vector3(bw, 0.8, 0.2), 0.0, wall)
		spawn_box(root, Vector3(s * (bw * 0.5 - 0.1), 0.3 + hh + 0.4, bz), Vector3(0.2, 0.8, bd), 0.0, wall)
	var tank := add_mesh_node(root, "WaterTank", make_cyl(0.8, 0.8, 1.6), mat_aluminum)
	tank.position = Vector3(bw * 0.25, 0.3 + hh + 0.9, bz - bd * 0.15)
	# Outside stair climbing the side wall
	var sx := bw * 0.5 + 0.7
	spawn_beam(root, Vector3(sx, 0.4, bz + bd * 0.35), Vector3(sx, 0.3 + hh * 0.5, bz - bd * 0.3), 0.9, mat_concrete)
	spawn_beam(root, Vector3(sx, 0.3 + hh * 0.5, bz - bd * 0.3), Vector3(sx, 0.3 + hh, bz + bd * 0.3), 0.9, mat_concrete)
	# Windows with security bars feel: dark band, and a small front yard wall with gate
	spawn_box(root, Vector3(0, 0.3 + hh * 0.62, bz + bd * 0.5 + 0.05), Vector3(bw * 0.7, 1.1, 0.08), 0.0, mat_car_glass)
	spawn_box(root, Vector3(-w * 0.25, 0.95, d * 0.5 - 0.3), Vector3(w * 0.45, 1.3, 0.3), 0.0, mat_brick_red)
	spawn_box(root, Vector3(w * 0.32, 0.95, d * 0.5 - 0.3), Vector3(w * 0.3, 1.3, 0.3), 0.0, mat_brick_red)
	spawn_box(root, Vector3(w * 0.06, 1.0, d * 0.5 - 0.3), Vector3(1.6, 1.8, 0.1), 0.0, mat_blue_accent)
	_yard_tree(root, Vector3(-w * 0.32, 0.3, d * 0.3), 0.8, rng)

func _build_house(root: Node3D, w: float, d: float, h: float, style: int, lvl: int, rng: RandomNumberGenerator) -> void:
	if style % 3 == 0 or lvl >= 3 and style % 3 == 1:
		_build_dagagu(root, w, d, h, lvl, rng)
		return
	var wall_mat: Material = mat_house_wall
	var roof_mat: Material = mat_roofs[rng.randi_range(0, mat_roofs.size() - 1)]
	var stories := 1 if h < 8.0 else 2
	var wall_h := 3.3 * float(stories) + 0.4
	var bw := w * rng.randf_range(0.50, 0.60)
	var bd := d * rng.randf_range(0.40, 0.48)
	var bx := -w * 0.08 if style % 2 == 0 else w * 0.08
	var bz := -d * 0.08
	var rise := 2.6 + bd * 0.12
	var variant := style % 4
	var garage_side := 1.0 if bx < 0.0 else -1.0

	if variant == 3:
		# Modern two-volume villa with flat roofs and timber cladding
		spawn_box(root, Vector3(bx, 0.3 + 1.8, bz), Vector3(bw, 3.6, bd), 0.0, wall_mat)
		spawn_box(root, Vector3(bx + bw * 0.12, 0.3 + 3.6 + 1.6, bz - bd * 0.08), Vector3(bw * 0.82, 3.2, bd * 1.05), 0.0, wall_mat)
		spawn_box(root, Vector3(bx + bw * 0.12, 0.3 + 6.9, bz - bd * 0.08), Vector3(bw * 0.86, 0.35, bd * 1.10), 0.0, mat_roof_dark)
		spawn_box(root, Vector3(bx, 0.3 + 3.75, bz), Vector3(bw + 0.3, 0.3, bd + 0.3), 0.0, mat_roof_dark)
		spawn_box(root, Vector3(bx - bw * 0.30, 0.3 + 3.6 + 1.6, bz + bd * 0.46), Vector3(bw * 0.3, 3.0, 0.25), 0.0, mat_wood_clad)
	else:
		spawn_box(root, Vector3(bx, 0.3 + wall_h * 0.5, bz), Vector3(bw, wall_h, bd), 0.0, wall_mat)
		_gable(root, Vector3(bx, 0.3 + wall_h + rise * 0.5, bz), bw + 0.9, bd + 1.0, rise, roof_mat, true)
		if variant == 1:
			# Cross-gable front wing toward the street
			var ww := bw * 0.42
			var wd := bd * 0.55
			var wx := bx + bw * 0.22 * (-garage_side)
			spawn_box(root, Vector3(wx, 0.3 + wall_h * 0.5, bz + bd * 0.5 + wd * 0.4), Vector3(ww, wall_h, wd), 0.0, wall_mat)
			_gable(root, Vector3(wx, 0.3 + wall_h + rise * 0.45, bz + bd * 0.5 + wd * 0.42), wd + 0.8, ww + 0.8, rise * 0.9, roof_mat, false)
		elif variant == 2:
			# L-shaped rear wing
			var ww := bw * 0.40
			var wd := bd * 0.75
			var wx := bx - bw * 0.30 * garage_side
			spawn_box(root, Vector3(wx, 0.3 + wall_h * 0.42, bz - bd * 0.5 - wd * 0.35), Vector3(ww, wall_h * 0.84, wd), 0.0, wall_mat)
			_gable(root, Vector3(wx, 0.3 + wall_h * 0.84 + rise * 0.4, bz - bd * 0.5 - wd * 0.35), wd + 0.6, ww + 0.8, rise * 0.8, roof_mat, false)
		# Chimney
		spawn_box(root, Vector3(bx + bw * 0.28 * garage_side, 0.3 + wall_h + rise * 0.7, bz - bd * 0.18), Vector3(0.8, rise * 1.1, 0.8), 0.0, mat_brick_red)

	# Porch canopy + steps
	spawn_box(root, Vector3(bx, 2.9, bz + bd * 0.5 + 0.8), Vector3(2.6, 0.18, 1.6), 0.0, mat_wood_bench)
	spawn_box(root, Vector3(bx, 0.42, bz + bd * 0.5 + 0.6), Vector3(2.0, 0.25, 1.2), 0.0, mat_concrete)

	# Garage + driveway
	var gx := bx + garage_side * (bw * 0.5 + 2.0)
	if absf(gx) + 2.0 < w * 0.5:
		spawn_box(root, Vector3(gx, 0.3 + 1.5, bz + bd * 0.12), Vector3(3.8, 3.0, bd * 0.62), 0.0, wall_mat)
		spawn_box(root, Vector3(gx, 0.3 + 3.1, bz + bd * 0.12), Vector3(4.1, 0.25, bd * 0.66), 0.0, mat_roof_dark)
		spawn_box(root, Vector3(gx, 1.4, bz + bd * 0.12 + bd * 0.31 + 0.02), Vector3(2.9, 2.2, 0.08), 0.0, mat_white_mark)
		var drive_len := d * 0.5 - (bz + bd * 0.12 + bd * 0.31)
		spawn_box(root, Vector3(gx, 0.34, d * 0.5 - drive_len * 0.5), Vector3(3.2, 0.06, drive_len), 0.0, mat_paving)
		if rng.randf() < 0.55:
			_parked_car(root, Vector3(gx, 0.36, d * 0.5 - drive_len * 0.45), 0.0, rng)
	# Front path
	spawn_box(root, Vector3(bx, 0.34, (bz + bd * 0.5 + d * 0.5) * 0.5 + 0.6), Vector3(1.3, 0.05, d * 0.5 - (bz + bd * 0.5) - 1.2), 0.0, mat_paving)

	# Hedges on sides and back
	spawn_box(root, Vector3(-w * 0.5 + 0.35, 0.85, -d * 0.05), Vector3(0.7, 1.1, d * 0.88), 0.0, mat_hedge)
	spawn_box(root, Vector3(w * 0.5 - 0.35, 0.85, -d * 0.05), Vector3(0.7, 1.1, d * 0.88), 0.0, mat_hedge)
	spawn_box(root, Vector3(0, 0.85, -d * 0.5 + 0.35), Vector3(w - 1.0, 1.1, 0.7), 0.0, mat_hedge)
	# Back-yard trees
	_yard_tree(root, Vector3(-w * 0.32 * garage_side, 0.3, -d * 0.36), rng.randf_range(0.75, 1.05), rng)
	if rng.randf() < 0.6:
		_yard_tree(root, Vector3(w * 0.30 * garage_side, 0.3, -d * 0.40), rng.randf_range(0.6, 0.95), rng)
	if lvl >= 3 and rng.randf() < 0.55:
		spawn_box(root, Vector3(w * 0.18 * garage_side, 0.36, -d * 0.36), Vector3(3.6, 0.14, 2.2), 0.0, mat_pool)
		spawn_box(root, Vector3(w * 0.18 * garage_side, 0.33, -d * 0.36), Vector3(4.4, 0.10, 3.0), 0.0, mat_paving)

func _yard_tree(root: Node3D, base: Vector3, sc: float, rng: RandomNumberGenerator) -> void:
	var tr := add_mesh_node(root, "YardTrunk", make_cyl(0.14 * sc, 0.22 * sc, 2.6 * sc), mat_trunk)
	tr.position = base + Vector3(0, 1.3 * sc, 0)
	var sp := SphereMesh.new(); sp.radius = 2.1 * sc; sp.height = 3.6 * sc; sp.radial_segments = 10; sp.rings = 6
	var cn := add_mesh_node(root, "YardCanopy", sp, mat_street_tree_fol)
	cn.position = base + Vector3(rng.randf_range(-0.3, 0.3), 3.6 * sc, rng.randf_range(-0.3, 0.3))
	if rng.randf() < 0.5:
		var sp2 := SphereMesh.new(); sp2.radius = 1.4 * sc; sp2.height = 2.4 * sc; sp2.radial_segments = 8; sp2.rings = 5
		var cn2 := add_mesh_node(root, "YardCanopy2", sp2, mat_street_tree_fol)
		cn2.position = base + Vector3(0.9 * sc, 3.0 * sc, 0.5 * sc)

func _parked_car(root: Node3D, pos: Vector3, yaw: float, rng: RandomNumberGenerator) -> void:
	var cm: Material = mat_cars[rng.randi_range(0, mat_cars.size() - 1)]
	var fwd := Vector3(sin(yaw), 0, cos(yaw))
	spawn_box(root, pos + Vector3(0, 0.62, 0), Vector3(1.8, 0.75, 4.2), yaw, cm)
	spawn_box(root, pos + Vector3(0, 1.22, 0) - fwd * 0.2, Vector3(1.55, 0.55, 2.2), yaw, mat_car_glass)

# ---------------------------------------------------------------------------
# Commercial low density — main-street shops
# ---------------------------------------------------------------------------
func _build_shop(root: Node3D, w: float, d: float, h: float, style: int, rng: RandomNumberGenerator) -> void:
	var bw := w * 0.86
	var bd := d * 0.62
	var bz := d * 0.5 - bd * 0.5 - 1.2
	spawn_box(root, Vector3(0, 0.3 + h * 0.5, bz), Vector3(bw, h, bd), 0.0, mat_shop_wall)
	spawn_box(root, Vector3(0, 0.3 + h + 0.4, bz), Vector3(bw + 0.4, 0.8, bd + 0.4), 0.0, mat_concrete)
	var aw_mat: StandardMaterial3D = mat_awnings[style % mat_awnings.size()]
	var segs := 2 if bw > 18.0 else 1
	for i in range(segs):
		var ax := 0.0 if segs == 1 else (float(i) - 0.5) * bw * 0.5
		var aw := spawn_box(root, Vector3(ax, 3.4, bz + bd * 0.5 + 0.9), Vector3(bw / float(segs) * 0.86, 0.18, 1.9), 0.0, aw_mat)
		aw.rotation.x = 0.30
	# Rooftop sign & AC
	if style % 3 == 0:
		spawn_box(root, Vector3(0, 0.3 + h + 1.8, bz + bd * 0.42), Vector3(bw * 0.5, 1.8, 0.25), 0.0, aw_mat)
	_roof_clutter(root, Vector3(0, 0.3 + h + 0.8, bz), bw * 0.8, bd * 0.8, rng, false)
	# Rear parking with a couple of cars
	var pz := -d * 0.5 + (d - bd - 1.2) * 0.5
	spawn_box(root, Vector3(0, 0.34, pz), Vector3(w * 0.9, 0.05, d - bd - 2.0), 0.0, mat_asphalt_lot)
	for i in range(3):
		var px := (float(i) - 1.0) * 3.2
		spawn_box(root, Vector3(px + 1.6, 0.38, pz), Vector3(0.12, 0.03, 4.6), 0.0, mat_white_mark)
		if rng.randf() < 0.6:
			_parked_car(root, Vector3(px, 0.36, pz), 0.0, rng)
	# Planters at the shop front
	for sx in [-0.42, 0.42]:
		spawn_box(root, Vector3(bw * float(sx), 0.6, d * 0.5 - 0.6), Vector3(1.2, 0.6, 1.2), 0.0, mat_granite_dark)
		spawn_box(root, Vector3(bw * float(sx), 1.1, d * 0.5 - 0.6), Vector3(1.0, 0.5, 1.0), 0.0, mat_hedge)

# ---------------------------------------------------------------------------
# Residential high density
# ---------------------------------------------------------------------------
func _build_apartment(root: Node3D, w: float, d: float, h: float, fmat: Material, style: int, rng: RandomNumberGenerator) -> void:
	var tw := w * 0.80
	var td := minf(d * 0.70, w * 1.1)
	var tz := d * 0.5 - td * 0.5 - 2.5
	var pod_h := 4.6
	spawn_box(root, Vector3(0, pod_h * 0.5, tz), Vector3(tw + 0.6, pod_h, td + 0.6), 0.0, mat_granite_dark)
	spawn_box(root, Vector3(0, pod_h + 0.3, tz), Vector3(tw + 1.0, 0.6, td + 1.0), 0.0, mat_concrete)
	var body_h := h - pod_h
	if style % 3 == 2 and tw > 16.0:
		# Twin slab towers joined by a podium
		var sw := tw * 0.44
		spawn_box(root, Vector3(-tw * 0.28, pod_h + body_h * 0.5, tz), Vector3(sw, body_h, td * 0.9), 0.0, fmat)
		spawn_box(root, Vector3(tw * 0.28, pod_h + body_h * 0.42, tz), Vector3(sw, body_h * 0.84, td * 0.9), 0.0, fmat)
		spawn_box(root, Vector3(-tw * 0.28, h + 0.4, tz), Vector3(sw + 0.4, 0.8, td * 0.9 + 0.4), 0.0, mat_concrete)
		spawn_box(root, Vector3(tw * 0.28, pod_h + body_h * 0.84 + 0.4, tz), Vector3(sw + 0.4, 0.8, td * 0.9 + 0.4), 0.0, mat_concrete)
	else:
		spawn_box(root, Vector3(0, pod_h + body_h * 0.5, tz), Vector3(tw * 0.92, body_h, td * 0.92), 0.0, fmat)
		# Balcony bands
		var y_cur := pod_h + 3.2
		var flip := style % 2
		while y_cur < h - 2.0:
			var off_x := tw * 0.12 if flip % 2 == 0 else -tw * 0.12
			spawn_box(root, Vector3(off_x, y_cur, tz + td * 0.46 + 0.55), Vector3(tw * 0.56, 0.32, 1.25), 0.0, mat_concrete)
			spawn_box(root, Vector3(off_x, y_cur + 0.55, tz + td * 0.46 + 1.12), Vector3(tw * 0.56, 0.8, 0.08), 0.0, mat_car_glass)
			y_cur += 3.3
			flip += 1
		spawn_box(root, Vector3(0, h + 0.45, tz), Vector3(tw * 0.96, 0.9, td * 0.96), 0.0, mat_concrete)
		spawn_box(root, Vector3(-tw * 0.18, h + 1.9, tz - td * 0.12), Vector3(tw * 0.30, 2.8, td * 0.30), 0.0, mat_roof_dark)
		var tank := add_mesh_node(root, "RoofTank", make_cyl(1.1, 1.1, 2.4), mat_aluminum)
		tank.position = Vector3(tw * 0.22, h + 2.1, tz + td * 0.14)
		_roof_clutter(root, Vector3(0, h + 0.9, tz), tw * 0.85, td * 0.85, rng, true)
	# Entrance canopy
	spawn_box(root, Vector3(0, 3.6, tz + td * 0.5 + 1.4), Vector3(tw * 0.34, 0.25, 2.8), 0.0, mat_aluminum)
	_build_plaza_props(root, w, d, rng)

# ---------------------------------------------------------------------------
# Korean housing types
# ---------------------------------------------------------------------------
# 다세대·빌라: open piloti parking at ground level, 4 floors above, green-painted flat roof with a steel water tank
func _build_villa(root: Node3D, w: float, d: float, h: float, style: int, rng: RandomNumberGenerator) -> void:
	var bw := w * 0.86
	var bd := d * 0.74
	var bz := -d * 0.06
	var pil := 3.0
	var fmat: Material = [mat_brick_red, mat_house_wall, mat_terracotta][style % 3]
	# Piloti columns & slab
	for ix in [-0.5, 0.0, 0.5]:
		for iz in [-0.5, 0.5]:
			spawn_box(root, Vector3(bw * float(ix) * 0.92, pil * 0.5, bz + bd * float(iz) * 0.9), Vector3(0.55, pil, 0.55), 0.0, mat_concrete)
	spawn_box(root, Vector3(0, pil * 0.5, bz - bd * 0.32), Vector3(bw * 0.34, pil, bd * 0.32), 0.0, mat_concrete)   # stair core
	spawn_box(root, Vector3(0, pil + 0.2, bz), Vector3(bw + 0.3, 0.4, bd + 0.3), 0.0, mat_concrete)
	for k in range(2):
		_parked_car(root, Vector3(-bw * 0.25 + float(k) * bw * 0.5, 0.3, bz + bd * 0.22), 0.0, rng)
	var body_h := maxf(4.0, h - pil)
	spawn_box(root, Vector3(0, pil + body_h * 0.5, bz), Vector3(bw, body_h, bd), 0.0, fmat)
	# Front balconies (glazed) on alternating sides
	var y := pil + 1.4
	while y < h - 1.5:
		spawn_box(root, Vector3(-bw * 0.22, y, bz + bd * 0.5 + 0.5), Vector3(bw * 0.42, 1.1, 1.0), 0.0, mat_car_glass)
		spawn_box(root, Vector3(bw * 0.24, y, bz + bd * 0.5 + 0.5), Vector3(bw * 0.36, 1.1, 1.0), 0.0, mat_car_glass)
		y += FLOOR_H_V
	# Roof: parapet, green waterproofing, stair house, stainless water tank
	spawn_box(root, Vector3(0, h + 0.08, bz), Vector3(bw - 0.4, 0.16, bd - 0.4), 0.0, mat_roof_green)
	spawn_box(root, Vector3(0, h + 0.45, bz + bd * 0.5 - 0.1), Vector3(bw, 0.9, 0.2), 0.0, mat_concrete)
	spawn_box(root, Vector3(0, h + 0.45, bz - bd * 0.5 + 0.1), Vector3(bw, 0.9, 0.2), 0.0, mat_concrete)
	spawn_box(root, Vector3(0, h + 1.4, bz - bd * 0.28), Vector3(bw * 0.3, 2.8, bd * 0.26), 0.0, fmat)
	var tank := add_mesh_node(root, "WaterTank", make_cyl(1.0, 1.0, 1.9), mat_aluminum)
	tank.position = Vector3(bw * 0.28, h + 1.1, bz + bd * 0.12)
	tank.rotation.z = PI * 0.5
	spawn_box(root, Vector3(bw * 0.28, h + 0.3, bz + bd * 0.12), Vector3(1.8, 0.4, 1.4), 0.0, mat_granite_dark)

const FLOOR_H_V := 2.9

# ---------------------------------------------------------------------------
# Environmental facilities (기피시설) & welfare
# ---------------------------------------------------------------------------
func _build_landfill(root: Node3D, w: float, d: float, fill: float, rng: RandomNumberGenerator) -> void:
	# Stepped waste cells capped with soil; height grows as the landfill fills up
	var mh := 2.0 + clampf(fill, 0.0, 1.0) * 16.0
	var steps := 4
	for i in range(steps):
		var f := 1.0 - float(i) / float(steps)
		var sh := mh / float(steps)
		spawn_box(root, Vector3(-w * 0.08, sh * (float(i) + 0.5), 0), Vector3(w * 0.78 * f, sh, d * 0.78 * f), 0.0, mat_lawn if i < steps - 1 else mat_dirt)
	spawn_box(root, Vector3(-w * 0.08, mh + 0.05, 0), Vector3(w * 0.2, 0.1, d * 0.2), 0.0, mat_dirt)
	# Weighbridge office, compactor & trucks
	spawn_box(root, Vector3(w * 0.40, 2.0, d * 0.36), Vector3(8.0, 4.0, 6.0), 0.0, mat_shop_wall)
	spawn_box(root, Vector3(-w * 0.1, mh + 1.4, d * 0.06), Vector3(4.0, 2.6, 6.0), 0.3, mat_containers[0] if mat_containers.size() > 0 else mat_red_accent)
	for k in range(2):
		spawn_box(root, Vector3(w * 0.30, 1.8, -d * 0.2 + float(k) * 6.0), Vector3(3.0, 3.0, 7.5), 0.0, mat_aluminum)
	# Perimeter fence & tree screen
	for s in [-1.0, 1.0]:
		spawn_box(root, Vector3(0, 1.2, s * d * 0.5), Vector3(w, 2.4, 0.12), 0.0, mat_scaffold)
		spawn_box(root, Vector3(s * w * 0.5, 1.2, 0), Vector3(0.12, 2.4, d), 0.0, mat_scaffold)
	for k in range(8):
		_yard_tree(root, Vector3(-w * 0.45 + w * 0.9 * float(k) / 7.0, 0.3, d * 0.46), 1.1, rng)

func _build_incinerator(root: Node3D, w: float, d: float, h: float) -> void:
	spawn_box(root, Vector3(-w * 0.1, h * 0.5, 0), Vector3(w * 0.72, h, d * 0.8), 0.0, mat_stone_white)
	spawn_box(root, Vector3(-w * 0.1, h * 0.75, d * 0.41), Vector3(w * 0.72, h * 0.12, 0.2), 0.0, mat_blue_accent)
	spawn_box(root, Vector3(w * 0.34, h * 0.32, 0), Vector3(w * 0.26, h * 0.64, d * 0.6), 0.0, mat_industrial)
	# Tall stack with red-white aviation bands and a viewing deck (common on Korean resource-recovery plants)
	var stack_h := 82.0
	var st := add_mesh_node(root, "Stack", make_cyl(2.0, 3.0, stack_h), mat_concrete)
	st.position = Vector3(w * 0.36, stack_h * 0.5, -d * 0.18)
	for k in range(2):
		var band := add_mesh_node(root, "Band", make_cyl(2.08, 2.12, 4.0), mat_red_accent)
		band.position = Vector3(w * 0.36, stack_h - 3.0 - float(k) * 9.0, -d * 0.18)
	var deck := add_mesh_node(root, "Deck", make_cyl(5.0, 4.0, 4.0), mat_glass_dark)
	deck.position = Vector3(w * 0.36, stack_h * 0.62, -d * 0.18)
	if smoke_enabled:
		_add_smoke(root, Vector3(w * 0.36, stack_h + 1.0, -d * 0.18), 0.8)

func _build_sewage(root: Node3D, w: float, d: float) -> void:
	# Round clarifiers and rectangular aeration basins
	for i in range(2):
		var cx := -w * 0.25 + float(i) * w * 0.5
		var tank := add_mesh_node(root, "Clarifier", make_cyl(9.0, 9.0, 3.0), mat_concrete)
		tank.position = Vector3(cx, 1.5, -d * 0.18)
		var wat := add_mesh_node(root, "ClarWater", make_cyl(8.3, 8.3, 0.2), mat_water_blue)
		wat.position = Vector3(cx, 2.95, -d * 0.18)
		spawn_beam(root, Vector3(cx - 8.5, 3.4, -d * 0.18), Vector3(cx + 8.5, 3.4, -d * 0.18), 0.4, mat_aluminum)
	for i in range(3):
		spawn_box(root, Vector3(-w * 0.3 + float(i) * w * 0.3, 1.2, d * 0.24), Vector3(w * 0.26, 2.4, d * 0.3), 0.0, mat_concrete)
		spawn_box(root, Vector3(-w * 0.3 + float(i) * w * 0.3, 2.35, d * 0.24), Vector3(w * 0.24, 0.12, d * 0.28), 0.0, mat_pool)
	spawn_box(root, Vector3(w * 0.40, 3.5, -d * 0.36), Vector3(9.0, 7.0, 8.0), 0.0, mat_shop_wall)

func _build_drain_pump(root: Node3D, w: float, d: float, h: float) -> void:
	spawn_box(root, Vector3(0, h * 0.5, -d * 0.1), Vector3(w * 0.8, h, d * 0.6), 0.0, mat_house_wall)
	spawn_box(root, Vector3(0, h * 0.82, -d * 0.1 + d * 0.31), Vector3(w * 0.8, 1.2, 0.15), 0.0, mat_blue_accent)
	spawn_box(root, Vector3(0, h + 0.3, -d * 0.1), Vector3(w * 0.86, 0.6, d * 0.66), 0.0, mat_roof_dark)
	for k in range(3):
		var pipe := add_mesh_node(root, "Outlet", make_cyl(0.7, 0.7, d * 0.45), mat_aluminum)
		pipe.position = Vector3(-w * 0.25 + float(k) * w * 0.25, 1.0, d * 0.28)
		pipe.rotation.x = PI * 0.5

func _build_welfare(root: Node3D, w: float, d: float, h: float, rng: RandomNumberGenerator) -> void:
	spawn_box(root, Vector3(0, h * 0.5, -d * 0.12), Vector3(w * 0.84, h, d * 0.56), 0.0, mat_terracotta)
	spawn_box(root, Vector3(0, h + 0.2, -d * 0.12), Vector3(w * 0.9, 0.4, d * 0.62), 0.0, mat_roof_green)
	spawn_box(root, Vector3(0, 3.2, -d * 0.12 + d * 0.29), Vector3(w * 0.4, 0.25, 2.4), 0.0, mat_aluminum)
	# Garden with pergola benches for the seniors
	for k in range(3):
		_spawn_garden_bench(root, Vector3(-w * 0.3 + float(k) * w * 0.3, 0.3, d * 0.34))
	for k in range(4):
		_yard_tree(root, Vector3(-w * 0.42 + float(k) * w * 0.28, 0.3, d * 0.44), 0.9, rng)

func _spawn_garden_bench(root: Node3D, p: Vector3) -> void:
	spawn_box(root, p + Vector3(0, 0.45, 0), Vector3(1.8, 0.08, 0.5), 0.0, mat_wood_bench)
	spawn_box(root, p + Vector3(0, 2.6, 0), Vector3(2.6, 0.12, 1.8), 0.0, mat_wood_bench)
	for sx in [-1.2, 1.2]:
		spawn_box(root, p + Vector3(sx, 1.3, 0), Vector3(0.12, 2.6, 0.12), 0.0, mat_wood_bench)

# 주상복합: retail podium with signage, residential tower above
func _build_mixed(root: Node3D, w: float, d: float, h: float, fmat: Material, style: int, rng: RandomNumberGenerator) -> void:
	var pw := w * 0.92
	var pd := d * 0.86
	var pod_h := 8.0
	spawn_box(root, Vector3(0, pod_h * 0.5, 0), Vector3(pw, pod_h, pd), 0.0, mat_glass_dark)
	spawn_box(root, Vector3(0, pod_h + 0.3, 0), Vector3(pw + 0.6, 0.6, pd + 0.6), 0.0, mat_concrete)
	# Dense shop signs on the podium front (간판)
	var n := 4 + style % 3
	for i in range(n):
		var x := -pw * 0.5 + pw * (float(i) + 0.5) / float(n)
		spawn_box(root, Vector3(x, 3.6, pd * 0.5 + 0.25), Vector3(pw / float(n) * 0.86, 0.9, 0.2), 0.0, mat_awnings[(i + style) % mat_awnings.size()])
		spawn_box(root, Vector3(x, 6.6, pd * 0.5 + 0.25), Vector3(pw / float(n) * 0.7, 0.8, 0.2), 0.0, mat_awnings[(i + style + 2) % mat_awnings.size()])
	var tw := pw * 0.62
	var td := pd * 0.58
	var body_h := maxf(6.0, h - pod_h)
	spawn_box(root, Vector3(0, pod_h + body_h * 0.5, -pd * 0.1), Vector3(tw, body_h, td), 0.0, fmat)
	spawn_box(root, Vector3(0, h + 1.2, -pd * 0.1), Vector3(tw * 0.7, 2.4, td * 0.7), 0.0, mat_concrete)
	spawn_box(root, Vector3(0, h - 1.2, -pd * 0.1 + td * 0.5 + 0.05), Vector3(tw * 0.9, 1.6, 0.1), 0.0, mat_apt_accents[style % mat_apt_accents.size()])
	_roof_clutter(root, Vector3(0, pod_h + 0.6, pd * 0.3), pw * 0.8, pd * 0.25, rng, false)

# Subway entrance (지하철 출입구): glazed canopy over the stairs, vent tower and a line badge
func _build_metro_entrance(root: Node3D, w: float, d: float) -> void:
	for sx in [-1.0, 1.0]:
		var c := Vector3(sx * w * 0.24, 0, d * 0.05)
		spawn_box(root, c + Vector3(0, 0.25, 0), Vector3(3.6, 0.5, 7.0), 0.0, mat_granite_dark)
		spawn_box(root, c + Vector3(0, -0.6, 0.4), Vector3(2.8, 1.2, 5.6), 0.0, mat_tunnel_dark)
		for side in [-1.0, 1.0]:
			spawn_box(root, c + Vector3(side * 1.75, 1.6, 0), Vector3(0.12, 3.2, 6.8), 0.0, mat_car_glass)
		spawn_box(root, c + Vector3(0, 3.3, 0), Vector3(4.0, 0.25, 7.4), 0.0, mat_aluminum)
		spawn_box(root, c + Vector3(0, 3.0, -3.2), Vector3(3.6, 1.4, 0.15), 0.0, mat_car_glass)
	# Ventilation tower and badge pole
	spawn_box(root, Vector3(0, 1.6, -d * 0.32), Vector3(3.2, 3.2, 2.4), 0.0, mat_concrete)
	spawn_box(root, Vector3(0, 3.3, -d * 0.32), Vector3(3.4, 0.2, 2.6), 0.0, mat_granite_dark)
	var pole := add_mesh_node(root, "SignPole", make_cyl(0.12, 0.14, 5.0), mat_aluminum)
	pole.position = Vector3(0, 2.5, d * 0.38)
	var badge := add_mesh_node(root, "Badge", make_cyl(0.9, 0.9, 0.18), mat_blue_accent)
	badge.position = Vector3(0, 5.1, d * 0.38)
	badge.rotation.x = PI * 0.5
	if not no_labels:
		var lbl := Label3D.new()
		lbl.text = "역"
		lbl.font_size = 96
		lbl.pixel_size = 0.012
		lbl.outline_size = 0
		lbl.position = Vector3(0, 5.1, d * 0.38 + 0.12)
		lbl.visibility_range_end = 500.0
		root.add_child(lbl)

# ---------------------------------------------------------------------------
# Apartment complex (아파트 단지): rows of slab/tower blocks with 동 numbers, ring road, parking,
# playground, landscaping, a commercial building and gate at the entrance.
# ---------------------------------------------------------------------------
func complex_layout(w: float, d: float, h: float, seed_v: int) -> Array:
	var r := RandomNumberGenerator.new()
	r.seed = seed_v
	var out: Array = []
	var front_res := 26.0
	var inset := 11.0
	var z0 := -d * 0.5 + inset
	var z1 := d * 0.5 - front_res
	var avail_w := w - inset * 2.0
	var row := 0
	var z := z0
	var num := 101
	while true:
		var tower := (row % 2 == 1) and r.randf() < 0.7
		var depth := 22.0 if tower else 13.5
		if z + depth > z1:
			break
		var blen := 22.0 if tower else 34.0
		var gap := 12.0 if tower else 11.0
		var n := maxi(1, int((avail_w + gap) / (blen + gap)))
		var used := float(n) * blen + float(n - 1) * gap
		var x := -used * 0.5 + blen * 0.5
		for i in range(n):
			var hh := h * r.randf_range(0.82, 1.0)
			out.append({"x": x, "z": z + depth * 0.5, "w": blen, "d": depth, "h": hh, "tower": tower, "num": num})
			num += 1
			x += blen + gap
		z += depth + maxf(14.0, h * 0.34)
		row += 1
	return out

func _build_complex(root: Node3D, b: Dictionary, rng: RandomNumberGenerator) -> void:
	var w: float = b["w"]
	var d: float = b["d"]
	var h: float = b["h"]
	var status: String = b["status"]
	spawn_box(root, Vector3(0, -1.6, 0), Vector3(w + 1.0, 3.6, d + 1.0), 0.0, mat_concrete)
	if status == "planned":
		# Cleared site with hoarding and a sales billboard (분양 예정)
		spawn_box(root, Vector3(0, 0.22, 0), Vector3(w, 0.1, d), 0.0, mat_dirt)
		for s in [-1.0, 1.0]:
			spawn_box(root, Vector3(0, 1.2, s * d * 0.5), Vector3(w, 2.4, 0.15), 0.0, mat_apt_accents[0])
			spawn_box(root, Vector3(s * w * 0.5, 1.2, 0), Vector3(0.15, 2.4, d), 0.0, mat_apt_accents[0])
		spawn_box(root, Vector3(0, 6.0, d * 0.5 - 2.0), Vector3(16.0, 6.0, 0.4), 0.0, mat_white_mark)
		spawn_box(root, Vector3(-5.0, 1.5, d * 0.5 - 2.0), Vector3(0.4, 3.0, 0.4), 0.0, mat_aluminum)
		spawn_box(root, Vector3(5.0, 1.5, d * 0.5 - 2.0), Vector3(0.4, 3.0, 0.4), 0.0, mat_aluminum)
		if not no_labels:
			var lbl := Label3D.new()
			lbl.text = "%s\n분양 예정" % b.get("name", "")
			lbl.font_size = 72
			lbl.pixel_size = 0.03
			lbl.modulate = Color(0.10, 0.20, 0.40)
			lbl.outline_size = 0
			lbl.position = Vector3(0, 6.0, d * 0.5 - 1.75)
			lbl.visibility_range_end = 1400.0
			root.add_child(lbl)
		return
	var lay := complex_layout(w, d, h, int(b["id"]) * 131 + 7)
	var building := status == "building"
	spawn_box(root, Vector3(0, 0.22, 0), Vector3(w, 0.1, d), 0.0, mat_dirt if building else mat_lawn)
	if not building:
		# Ring road, parking bays and the entrance plaza
		spawn_box(root, Vector3(0, 0.3, d * 0.5 - 15.0), Vector3(w - 10.0, 0.08, 7.0), 0.0, mat_asphalt_lot)
		spawn_box(root, Vector3(-w * 0.5 + 5.5, 0.3, 0), Vector3(6.0, 0.08, d - 10.0), 0.0, mat_asphalt_lot)
		spawn_box(root, Vector3(w * 0.5 - 5.5, 0.3, 0), Vector3(6.0, 0.08, d - 10.0), 0.0, mat_asphalt_lot)
		spawn_box(root, Vector3(0, 0.3, -d * 0.5 + 5.0), Vector3(w - 10.0, 0.08, 5.0), 0.0, mat_asphalt_lot)
		spawn_box(root, Vector3(0, 0.3, d * 0.5 - 4.0), Vector3(14.0, 0.08, 8.0), 0.0, mat_paving)
		for i in range(int((w - 30.0) / 6.0)):
			var px := -w * 0.5 + 15.0 + float(i) * 6.0
			if absf(px) < 22.0:
				continue
			if rng.randf() < 0.72:
				_parked_car(root, Vector3(px, 0.32, d * 0.5 - 20.5), PI * 0.5, rng)
		# Perimeter hedge with a gap for the gate
		spawn_box(root, Vector3(-w * 0.25 - 5.0, 0.8, d * 0.5 - 0.6), Vector3(w * 0.5 - 10.0, 1.4, 1.0), 0.0, mat_hedge)
		spawn_box(root, Vector3(w * 0.25 + 5.0, 0.8, d * 0.5 - 0.6), Vector3(w * 0.5 - 10.0, 1.4, 1.0), 0.0, mat_hedge)
		spawn_box(root, Vector3(0, 0.8, -d * 0.5 + 0.6), Vector3(w, 1.4, 1.0), 0.0, mat_hedge)
		spawn_box(root, Vector3(-w * 0.5 + 0.6, 0.8, 0), Vector3(1.0, 1.4, d), 0.0, mat_hedge)
		spawn_box(root, Vector3(w * 0.5 - 0.6, 0.8, 0), Vector3(1.0, 1.4, d), 0.0, mat_hedge)
		# Gate pillars with the complex name
		for s in [-1.0, 1.0]:
			spawn_box(root, Vector3(s * 7.5, 2.0, d * 0.5 - 0.6), Vector3(1.6, 4.0, 1.6), 0.0, mat_granite_dark)
		if not no_labels:
			var gl := Label3D.new()
			gl.text = String(b.get("name", ""))
			gl.font_size = 64
			gl.pixel_size = 0.02
			gl.position = Vector3(0, 4.4, d * 0.5 - 0.4)
			gl.modulate = Color(0.95, 0.92, 0.80)
			gl.visibility_range_end = 700.0
			root.add_child(gl)
		# 단지 내 상가 (two-storey retail) beside the gate
		var cw := minf(30.0, w * 0.26)
		spawn_box(root, Vector3(w * 0.5 - cw * 0.5 - 8.0, 3.6, d * 0.5 - 9.0), Vector3(cw, 7.2, 9.0), 0.0, mat_shop_wall)
		for i in range(4):
			spawn_box(root, Vector3(w * 0.5 - cw - 8.0 + cw * (float(i) + 0.5) / 4.0, 2.8, d * 0.5 - 4.4), Vector3(cw / 4.0 * 0.8, 0.8, 0.2), 0.0, mat_awnings[i % mat_awnings.size()])
		# Playground (놀이터) with sand and play equipment
		var pg := Vector3(-w * 0.5 + 22.0, 0.0, d * 0.5 - 34.0)
		spawn_box(root, pg + Vector3(0, 0.3, 0), Vector3(14.0, 0.1, 10.0), 0.0, mat_dirt)
		spawn_box(root, pg + Vector3(-3.0, 1.4, 0), Vector3(2.4, 2.8, 2.4), 0.0, mat_play[0])
		spawn_box(root, pg + Vector3(-1.0, 1.0, 0), Vector3(3.0, 0.2, 0.9), 0.4, mat_play[1])
		spawn_box(root, pg + Vector3(3.0, 1.2, 2.0), Vector3(3.2, 0.15, 0.15), 0.0, mat_play[2])
		spawn_box(root, pg + Vector3(3.0, 0.6, -2.0), Vector3(1.6, 1.2, 1.6), 0.0, mat_play[3])
	var accent: Material = mat_apt_accents[int(b["id"]) % mat_apt_accents.size()]
	var fmat: Material = pick_facade_mat(b)
	for dong in lay:
		var dp := Vector3(dong["x"], 0.0, dong["z"])
		var dw: float = dong["w"]
		var dd: float = dong["d"]
		var dh: float = dong["h"]
		if building:
			var ch := dh * clampf(1.0 - float(b.get("build_t", 20.0)) / 44.0, 0.15, 0.9)
			spawn_box(root, dp + Vector3(0, ch * 0.5, 0), Vector3(dw * 0.96, ch, dd * 0.9), 0.0, mat_concrete)
			spawn_box(root, dp + Vector3(0, ch * 0.5, dd * 0.47), Vector3(dw, ch, 0.15), 0.0, mat_aluminum)
			var cp := dp + Vector3(dw * 0.5 + 2.5, 0, 0)
			spawn_box(root, cp + Vector3(0, (ch + 12.0) * 0.5, 0), Vector3(1.1, ch + 12.0, 1.1), 0.0, mat_crane)
			spawn_beam(root, cp + Vector3(-4.0, ch + 12.0, 0), cp + Vector3(-dw * 0.9, ch + 12.0, 0), 0.7, mat_crane)
			continue
		# Piloti entrance band, body, rooftop crown with the accent colour
		spawn_box(root, dp + Vector3(0, 1.6, 0), Vector3(dw * 0.94, 3.2, dd * 0.86), 0.0, mat_granite_dark)
		spawn_box(root, dp + Vector3(0, 3.2 + (dh - 3.2) * 0.5, 0), Vector3(dw, dh - 3.2, dd), 0.0, fmat)
		spawn_box(root, dp + Vector3(0, dh + 0.5, 0), Vector3(dw + 0.4, 1.0, dd + 0.4), 0.0, mat_concrete)
		# Lift machine rooms on the roof, a thin accent crown and a brand band below the parapet
		spawn_box(root, dp + Vector3(-dw * 0.22, dh + 2.0, 0), Vector3(dw * 0.16, 3.0, dd * 0.5), 0.0, mat_concrete)
		spawn_box(root, dp + Vector3(dw * 0.22, dh + 2.0, 0), Vector3(dw * 0.16, 3.0, dd * 0.5), 0.0, mat_concrete)
		spawn_box(root, dp + Vector3(0, dh + 1.15, 0), Vector3(dw + 0.5, 0.5, dd + 0.5), 0.0, accent)
		spawn_box(root, dp + Vector3(0, dh + 0.1, 0), Vector3(dw - 1.0, 0.12, dd - 1.0), 0.0, mat_roof_green)
		spawn_box(root, dp + Vector3(0, dh - 2.0, dd * 0.5 + 0.06), Vector3(dw * 0.98, 1.2, 0.12), 0.0, accent)
		# End-wall accent stripe and 동 number (101동 …)
		spawn_box(root, dp + Vector3(dw * 0.5 + 0.06, dh * 0.55, dd * 0.18), Vector3(0.12, dh * 0.8, 1.6), 0.0, accent)
		if not no_labels:
			var nl := Label3D.new()
			nl.text = "%d" % dong["num"]
			nl.font_size = 128
			nl.pixel_size = 0.05
			nl.modulate = Color(0.16, 0.20, 0.28)
			nl.outline_size = 0
			nl.position = dp + Vector3(dw * 0.5 + 0.14, dh - 5.0, -dd * 0.12)
			nl.rotation.y = PI * 0.5
			nl.visibility_range_end = 1600.0
			root.add_child(nl)
		# Trees between the blocks
		for k in range(3):
			_yard_tree(root, dp + Vector3(-dw * 0.4 + dw * 0.4 * float(k), 0.3, dd * 0.5 + 5.5), rng.randf_range(0.8, 1.1), rng)

# Rooftop mechanical equipment: AC condensers, vents, solar arrays, dishes, access hatches
func _roof_clutter(root: Node3D, c: Vector3, w: float, d: float, rng: RandomNumberGenerator, tall: bool) -> void:
	var n := rng.randi_range(2, 5)
	for _i in range(n):
		var p := c + Vector3(rng.randf_range(-0.4, 0.4) * w, 0.0, rng.randf_range(-0.4, 0.4) * d)
		var k := rng.randi_range(0, 3)
		match k:
			0, 1:
				spawn_box(root, p + Vector3(0, 0.5, 0), Vector3(1.5, 1.0, 1.1), 0.0, mat_aluminum)
				var fan := add_mesh_node(root, "Fan", make_cyl(0.42, 0.42, 0.06), mat_granite_dark)
				fan.position = p + Vector3(0, 1.03, 0)
			2:
				for v in range(rng.randi_range(2, 4)):
					var vent := add_mesh_node(root, "Vent", make_cyl(0.14, 0.14, 0.9), mat_aluminum)
					vent.position = p + Vector3(float(v) * 0.5, 0.45, 0)
			3:
				spawn_box(root, p + Vector3(0, 0.15, 0), Vector3(1.2, 0.3, 1.2), 0.0, mat_roof_dark)
	if rng.randf() < 0.45 and w > 8.0:
		# solar array
		var rows := 2 if d > 10.0 else 1
		for r in range(rows):
			var sp := spawn_box(root, c + Vector3(-w * 0.15, 0.55, -d * 0.25 + float(r) * 2.4), Vector3(w * 0.45, 0.08, 1.7), 0.0, mat_solar)
			sp.rotation.x = -0.4
	if tall and rng.randf() < 0.5:
		var dish := add_mesh_node(root, "Dish", make_cyl(0.7, 0.15, 0.25), mat_white_mark)
		dish.position = c + Vector3(w * 0.3, 1.0, d * 0.3)
		dish.rotation.x = 0.8
	if rng.randf() < 0.6:
		var ant := add_mesh_node(root, "Antenna", make_cyl(0.03, 0.05, 3.0), mat_aluminum)
		ant.position = c + Vector3(-w * 0.35, 1.5, d * 0.35)

func _build_plaza_props(root: Node3D, w: float, d: float, rng: RandomNumberGenerator) -> void:
	# Corner planters with trees at the street edge
	for sx in [-0.42, 0.42]:
		var p := Vector3(w * float(sx), 0.3, d * 0.5 - 1.6)
		spawn_box(root, p + Vector3(0, 0.35, 0), Vector3(2.2, 0.7, 2.2), 0.0, mat_granite_dark)
		_yard_tree(root, p + Vector3(0, 0.5, 0), rng.randf_range(0.7, 0.95), rng)
	# Benches
	spawn_box(root, Vector3(-w * 0.18, 0.75, d * 0.5 - 1.2), Vector3(2.0, 0.4, 0.6), 0.0, mat_wood_bench)
	spawn_box(root, Vector3(w * 0.18, 0.75, d * 0.5 - 1.2), Vector3(2.0, 0.4, 0.6), 0.0, mat_wood_bench)

# ---------------------------------------------------------------------------
# Industrial yard
# ---------------------------------------------------------------------------
func _build_ind_yard(root: Node3D, w: float, d: float, rng: RandomNumberGenerator) -> void:
	var n := rng.randi_range(3, 7)
	for i in range(n):
		var cm: Material = mat_containers[rng.randi_range(0, mat_containers.size() - 1)]
		var px := -w * 0.40 + float(i % 4) * 3.0
		var pz := d * 0.36
		var stack := 1 + int(rng.randf() < 0.4)
		for s in range(stack):
			var c2: Material = mat_containers[rng.randi_range(0, mat_containers.size() - 1)] if s > 0 else cm
			spawn_box(root, Vector3(px, 0.3 + 1.3 + float(s) * 2.6, pz + (float(i / 4) * 6.4)), Vector3(2.44, 2.59, 6.0), 0.0, c2)
	# Loading dock truck
	spawn_box(root, Vector3(w * 0.10, 0.3 + 1.9, d * 0.40), Vector3(2.5, 2.8, 7.0), 0.0, mat_white_mark)
	spawn_box(root, Vector3(w * 0.10, 0.3 + 1.3, d * 0.40 + 4.4), Vector3(2.4, 2.0, 1.8), 0.0, mat_red_accent)
	# Fence
	spawn_box(root, Vector3(-w * 0.5 + 0.1, 1.2, 0), Vector3(0.1, 2.0, d), 0.0, mat_aluminum)
	spawn_box(root, Vector3(w * 0.5 - 0.1, 1.2, 0), Vector3(0.1, 2.0, d), 0.0, mat_aluminum)

# ---------------------------------------------------------------------------
# Specialised industry (district specialisation)
# ---------------------------------------------------------------------------
# 배수지: half-buried round concrete tank with a lawn roof, valve house and vent stacks
func _build_reservoir(root: Node3D, w: float, d: float) -> void:
	var rr := minf(w, d) * 0.40
	var tank := add_mesh_node(root, "Tank", make_cyl(rr, rr + 0.4, 4.2), mat_concrete)
	tank.position = Vector3(-w * 0.05, 0.3 + 2.1, 0)
	var top := add_mesh_node(root, "TankTop", make_cyl(rr - 0.3, rr - 0.3, 0.3), mat_lawn)
	top.position = Vector3(-w * 0.05, 0.3 + 4.35, 0)
	for k in range(3):
		var v := add_mesh_node(root, "Vent", make_cyl(0.35, 0.35, 1.6), mat_aluminum)
		v.position = Vector3(-w * 0.05 + (float(k) - 1.0) * rr * 0.5, 0.3 + 5.2, rr * 0.3)
	spawn_box(root, Vector3(w * 0.38, 0.3 + 1.8, d * 0.34), Vector3(4.5, 3.6, 4.0), 0.0, mat_white_mark)
	spawn_box(root, Vector3(w * 0.38, 0.3 + 3.75, d * 0.34), Vector3(5.0, 0.3, 4.5), 0.0, mat_roof_dark)
	var pipe := add_mesh_node(root, "Pipe", make_cyl(0.45, 0.45, w * 0.36), mat_bridge_steel)
	pipe.rotation.z = PI * 0.5
	pipe.position = Vector3(w * 0.22, 0.3 + 0.9, d * 0.34)

# 스마트팜: rows of low glass greenhouses with green crop beds between them
func _build_smart_farm(root: Node3D, w: float, d: float, rng: RandomNumberGenerator) -> void:
	var n := clampi(int(w / 9.0), 2, 5)
	var gw := (w * 0.86) / float(n)
	for i in range(n):
		var x := -w * 0.43 + gw * (float(i) + 0.5)
		var gl := d * 0.62
		spawn_box(root, Vector3(x, 0.3 + 1.6, -d * 0.12), Vector3(gw * 0.84, 3.2, gl), 0.0, mat_greenhouse)
		var roof := PrismMesh.new()
		roof.size = Vector3(gw * 0.84, 1.6, gl)
		var rn := add_mesh_node(root, "GhRoof", roof, mat_greenhouse)
		rn.position = Vector3(x, 0.3 + 3.2 + 0.8, -d * 0.12)
		spawn_box(root, Vector3(x, 0.3 + 3.25, -d * 0.12), Vector3(0.18, 0.12, gl + 0.1), 0.0, mat_aluminum)
	# outdoor crop beds and a small packing shed
	for k in range(3):
		spawn_box(root, Vector3(-w * 0.25 + float(k) * w * 0.18, 0.42, d * 0.34), Vector3(w * 0.14, 0.22, d * 0.18), 0.0, mat_lawn)
	spawn_box(root, Vector3(w * 0.32, 0.3 + 2.0, d * 0.34), Vector3(w * 0.22, 4.0, d * 0.20), 0.0, mat_white_mark)
	spawn_box(root, Vector3(w * 0.32, 0.3 + 4.1, d * 0.34), Vector3(w * 0.24, 0.25, d * 0.22), 0.0, mat_roof_dark)
	if rng.randf() < 0.6:
		var tank := add_mesh_node(root, "WaterTank", make_cyl(1.3, 1.3, 4.0), mat_aluminum)
		tank.position = Vector3(w * 0.42, 0.3 + 2.0, -d * 0.40)

# 물류 단지: long low warehouse with loading bays, trucks and container stacks
func _build_logistics_hub(root: Node3D, w: float, d: float, h: float, rng: RandomNumberGenerator) -> void:
	var wh_h := clampf(h * 0.7, 7.0, 12.0)
	spawn_box(root, Vector3(0, 0.3 + wh_h * 0.5, -d * 0.16), Vector3(w * 0.88, wh_h, d * 0.50), 0.0, mat_industrial)
	spawn_box(root, Vector3(0, 0.3 + wh_h + 0.2, -d * 0.16), Vector3(w * 0.90, 0.4, d * 0.52), 0.0, mat_roof_dark)
	var bays := clampi(int(w / 5.0), 3, 8)
	for i in range(bays):
		var x := -w * 0.40 + (w * 0.80) * (float(i) + 0.5) / float(bays)
		spawn_box(root, Vector3(x, 0.3 + 1.8, -d * 0.16 + d * 0.25 + 0.06), Vector3(3.0, 3.4, 0.12), 0.0, mat_aluminum)
		if rng.randf() < 0.55:
			spawn_box(root, Vector3(x, 0.3 + 1.9, d * 0.16), Vector3(2.5, 2.8, 7.5), 0.0, mat_containers[rng.randi_range(0, mat_containers.size() - 1)])
			spawn_box(root, Vector3(x, 0.3 + 1.3, d * 0.16 + 4.6), Vector3(2.4, 2.0, 1.8), 0.0, mat_white_mark)
	var n := rng.randi_range(4, 8)
	for i in range(n):
		var stack := 1 + rng.randi_range(0, 2)
		for s in range(stack):
			spawn_box(root, Vector3(-w * 0.42 + float(i) * 2.7, 0.3 + 1.3 + float(s) * 2.6, d * 0.40), Vector3(2.44, 2.59, 6.0), PI * 0.5, mat_containers[rng.randi_range(0, mat_containers.size() - 1)])

# 첨단산업 단지: low glass research buildings around a lawn
func _build_tech_campus(root: Node3D, w: float, d: float, h: float, rng: RandomNumberGenerator) -> void:
	spawn_box(root, Vector3(0, 0.42, d * 0.22), Vector3(w * 0.80, 0.22, d * 0.40), 0.0, mat_lawn)
	var bh := clampf(h, 9.0, 22.0)
	spawn_box(root, Vector3(-w * 0.18, 0.3 + bh * 0.5, -d * 0.20), Vector3(w * 0.56, bh, d * 0.42), 0.0, mat_glass_blue)
	spawn_box(root, Vector3(-w * 0.18, 0.3 + bh + 0.25, -d * 0.20), Vector3(w * 0.58, 0.5, d * 0.44), 0.0, mat_aluminum)
	var bh2 := bh * (0.55 + rng.randf() * 0.2)
	spawn_box(root, Vector3(w * 0.30, 0.3 + bh2 * 0.5, -d * 0.05), Vector3(w * 0.30, bh2, d * 0.62), 0.0, mat_glass_blue)
	spawn_box(root, Vector3(w * 0.30, 0.3 + bh2 + 0.2, -d * 0.05), Vector3(w * 0.32, 0.4, d * 0.64), 0.0, mat_solar)
	var dish := add_mesh_node(root, "Mast", make_cyl(0.12, 0.18, 6.0), mat_aluminum)
	dish.position = Vector3(-w * 0.36, 0.3 + bh + 3.0, -d * 0.30)

# ---------------------------------------------------------------------------
# Mesh batching
# ---------------------------------------------------------------------------
# Merges static MeshInstance3D children into one mesh per material (per chunk when chunk_size > 0).
# facade_attr: optional vertex colour written into surfaces that use a facade material.
# When set, batch() appends the building's surfaces (CPU arrays, transformed by collect_xf) to these per-material
# accumulators instead of making a mesh — the renderer merges many buildings into one city-chunk mesh
var collect_out = null
var collect_xf := Transform3D.IDENTITY

static func append_arrays(dst: Dictionary, arr: Array, xf: Transform3D) -> void:
	if dst.is_empty():
		dst["v"] = PackedVector3Array()
		dst["n"] = PackedVector3Array()
		dst["t"] = PackedFloat32Array()
		dst["uv"] = PackedVector2Array()
		dst["c"] = PackedColorArray()
		dst["i"] = PackedInt32Array()
	var vv: PackedVector3Array = dst["v"]
	var base := vv.size()
	var src_v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var bas := xf.basis
	for p in src_v:
		vv.append(xf * p)
	dst["v"] = vv
	var nn: PackedVector3Array = dst["n"]
	var src_n = arr[Mesh.ARRAY_NORMAL]
	if src_n is PackedVector3Array and src_n.size() == src_v.size():
		for q in src_n:
			nn.append(bas * q)
	else:
		for _k in range(src_v.size()):
			nn.append(Vector3.UP)
	dst["n"] = nn
	var tt: PackedFloat32Array = dst["t"]
	var src_t = arr[Mesh.ARRAY_TANGENT]
	if src_t is PackedFloat32Array and src_t.size() == src_v.size() * 4:
		for k in range(src_v.size()):
			var tv := bas * Vector3(src_t[k * 4], src_t[k * 4 + 1], src_t[k * 4 + 2])
			tt.append_array([tv.x, tv.y, tv.z, src_t[k * 4 + 3]])
	else:
		for _k in range(src_v.size()):
			tt.append_array([1.0, 0.0, 0.0, 1.0])
	dst["t"] = tt
	var uu: PackedVector2Array = dst["uv"]
	var src_uv = arr[Mesh.ARRAY_TEX_UV]
	if src_uv is PackedVector2Array and src_uv.size() == src_v.size():
		uu.append_array(src_uv)
	else:
		uu.resize(uu.size() + src_v.size())
	dst["uv"] = uu
	var cc: PackedColorArray = dst["c"]
	var src_c = arr[Mesh.ARRAY_COLOR]
	if src_c is PackedColorArray and src_c.size() == src_v.size():
		cc.append_array(src_c)
	else:
		for _k in range(src_v.size()):
			cc.append(Color.WHITE)
	dst["c"] = cc
	var ii: PackedInt32Array = dst["i"]
	var src_i = arr[Mesh.ARRAY_INDEX]
	if src_i is PackedInt32Array and src_i.size() > 0:
		for k in src_i:
			ii.append(base + k)
	else:
		for k in range(src_v.size()):
			ii.append(base + k)
	dst["i"] = ii

static func arrays_of(acc: Dictionary) -> Array:
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = acc["v"]
	arr[Mesh.ARRAY_NORMAL] = acc["n"]
	arr[Mesh.ARRAY_TANGENT] = acc["t"]
	arr[Mesh.ARRAY_TEX_UV] = acc["uv"]
	arr[Mesh.ARRAY_COLOR] = acc["c"]
	arr[Mesh.ARRAY_INDEX] = acc["i"]
	return arr

func batch(root: Node3D, chunk_size: float = 0.0, facade_attr: Variant = null) -> void:
	var groups: Dictionary = {}
	var order: Array = []
	var to_free: Array = []
	_collect(root, Transform3D.IDENTITY, groups, order, to_free, chunk_size)
	if order.is_empty():
		return
	if collect_out != null:
		for key in order:
			var g: Dictionary = groups[key]
			var arr := (g["st"] as SurfaceTool).commit_to_arrays()
			if facade_attr != null and g["mat"] is ShaderMaterial and facade_mats.has(g["mat"]):
				var cols := PackedColorArray()
				cols.resize((arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size())
				cols.fill(facade_attr)
				arr[Mesh.ARRAY_COLOR] = cols
			var mat: Material = g["mat"]
			if not (collect_out as Dictionary).has(mat):
				collect_out[mat] = {}
			append_arrays(collect_out[mat], arr, collect_xf)
			for n in g["nodes"]:
				if is_instance_valid(n):
					n.get_parent().remove_child(n)
					n.free()
		return
	var merged_nodes: Array = []
	var meshes_by_chunk: Dictionary = {}
	var shadow_verts := PackedVector3Array()
	for key in order:
		var g: Dictionary = groups[key]
		if g["count"] < 2 and chunk_size > 0.0:
			# keep singletons (e.g. per-segment road ribbons with unique materials)
			g["keep"] = true
			continue
		var ck: String = g["chunk"]
		if not meshes_by_chunk.has(ck):
			meshes_by_chunk[ck] = ArrayMesh.new()
		var am: ArrayMesh = meshes_by_chunk[ck]
		var st: SurfaceTool = g["st"]
		# Build the arrays on the CPU and upload once (no read-back from the rendering server)
		var arr := st.commit_to_arrays()
		if facade_attr != null and g["mat"] is ShaderMaterial and facade_mats.has(g["mat"]):
			var cols := PackedColorArray()
			cols.resize((arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size())
			cols.fill(facade_attr)
			arr[Mesh.ARRAY_COLOR] = cols
		am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		am.surface_set_material(am.get_surface_count() - 1, g["mat"])
		if chunk_size <= 0.0:
			# position-only triangle soup for the renderer's merged shadow proxies
			st.deindex()
			shadow_verts.append_array(st.commit_to_arrays()[Mesh.ARRAY_VERTEX])
	for key in order:
		var g: Dictionary = groups[key]
		if g.get("keep", false):
			continue
		for n in g["nodes"]:
			if is_instance_valid(n):
				n.get_parent().remove_child(n)
				n.free()
	for ck in meshes_by_chunk.keys():
		var mi := MeshInstance3D.new()
		mi.name = "Merged_%s" % ck
		mi.mesh = meshes_by_chunk[ck]
		root.add_child(mi)
		merged_nodes.append(mi)
	if merged_nodes.size() == 1:
		root.set_meta("merged", merged_nodes[0])
		root.set_meta("shadow_verts", shadow_verts)

# Primitive meshes generate their arrays on the rendering server on first use; merging many one-off
# primitives therefore costs a GPU upload each. Identical shapes share one cached instance instead.
static var _prim_cache: Dictionary = {}
static var _unit_box: BoxMesh

static func unit_box() -> BoxMesh:
	if _unit_box == null:
		_unit_box = BoxMesh.new()
	return _unit_box

static func _canonical_mesh(m: Mesh) -> Mesh:
	if not (m is PrimitiveMesh) or m == _unit_box:
		return m
	var key := ""
	if m is BoxMesh:
		var bm: BoxMesh = m
		key = "B%s|%d%d%d" % [bm.size.snapped(Vector3.ONE * 0.001), bm.subdivide_width, bm.subdivide_height, bm.subdivide_depth]
	elif m is CylinderMesh:
		var c: CylinderMesh = m
		key = "C%.3f|%.3f|%.3f|%d|%d|%s%s" % [c.top_radius, c.bottom_radius, c.height, c.radial_segments, c.rings, c.cap_top, c.cap_bottom]
	elif m is SphereMesh:
		var s: SphereMesh = m
		key = "S%.3f|%.3f|%d|%d|%s" % [s.radius, s.height, s.radial_segments, s.rings, s.is_hemisphere]
	elif m is PrismMesh:
		var p: PrismMesh = m
		key = "P%.3f|%s|%d%d%d" % [p.left_to_right, p.size.snapped(Vector3.ONE * 0.001), p.subdivide_width, p.subdivide_height, p.subdivide_depth]
	else:
		return m
	if (m as PrimitiveMesh).flip_faces or (m as PrimitiveMesh).add_uv2:
		return m
	var hit: Mesh = _prim_cache.get(key)
	if hit != null:
		return hit
	if _prim_cache.size() > 6000:
		_prim_cache.clear()
	_prim_cache[key] = m
	return m

func _collect(node: Node, xf: Transform3D, groups: Dictionary, order: Array, to_free: Array, chunk_size: float) -> void:
	for c in node.get_children():
		if c.has_meta("dyn") or c.has_meta("keep"):
			continue
		if not (c is Node3D):
			continue
		var cxf: Transform3D = xf * (c as Node3D).transform
		if c is MeshInstance3D and (c as MeshInstance3D).mesh != null:
			var mi: MeshInstance3D = c
			var mat: Material = mi.material_override
			var kind := "A" if mi.mesh is ArrayMesh else "P"
			var ck := "0"
			if chunk_size > 0.0:
				ck = "%d_%d" % [int(floor(cxf.origin.x / chunk_size)), int(floor(cxf.origin.z / chunk_size))]
			var key := "%d:%s:%s" % [mat.get_instance_id() if mat != null else 0, kind, ck]
			if not groups.has(key):
				var st := SurfaceTool.new()
				st.begin(Mesh.PRIMITIVE_TRIANGLES)
				groups[key] = {"st": st, "mat": mat, "nodes": [], "count": 0, "chunk": ck}
				order.append(key)
			var g: Dictionary = groups[key]
			(g["st"] as SurfaceTool).append_from(_canonical_mesh(mi.mesh), 0, cxf)
			g["nodes"].append(mi)
			g["count"] += 1
		_collect(c, cxf, groups, order, to_free, chunk_size)

# ---------------------------------------------------------------------------
# Materials
# ---------------------------------------------------------------------------
func _facade(sh: Shader, facade: Color, glass: Color, mullion: float, punched: float, win_pm: float = 0.25, floor_pm: float = 0.28) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = sh
	m.set_shader_parameter("facade_color", facade)
	m.set_shader_parameter("glass_tint", glass)
	m.set_shader_parameter("mullion_width", mullion)
	m.set_shader_parameter("punched", punched)
	m.set_shader_parameter("windows_per_meter", win_pm)
	m.set_shader_parameter("floors_per_meter", floor_pm)
	facade_mats.append(m)
	return m

func _foliage(tint: Color, use_inst: bool, disp: float, sway: float) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load("res://shaders/foliage.gdshader")
	m.set_shader_parameter("base_tint", tint)
	m.set_shader_parameter("use_instance_color", use_inst)
	m.set_shader_parameter("displace", disp)
	m.set_shader_parameter("sway", sway)
	return m

func _init_materials() -> void:
	var road_sh: Shader = load("res://shaders/road_pbr.gdshader")
	var asphalt := Color(0.15, 0.155, 0.165) if RenderingServer.get_rendering_device() == null else Color(0.29, 0.295, 0.31)
	var an := TextureKit.asphalt_normal()
	mat_road.clear()
	for rt in RoadNetwork.ROAD_SPECS.keys():
		var sp: Dictionary = RoadNetwork.ROAD_SPECS[rt]
		var rm := ShaderMaterial.new()
		rm.shader = road_sh
		rm.set_shader_parameter("lane_count", int(sp["lanes"]))
		rm.set_shader_parameter("road_w", float(sp["asphalt_w"]))
		rm.set_shader_parameter("asphalt_normal", an)
		rm.set_shader_parameter("asphalt_base", asphalt)
		if sp.get("ped_only", false):
			rm.set_shader_parameter("road_style", 2.0)
		elif sp.get("bus_only", false):
			rm.set_shader_parameter("road_style", 1.0)
		mat_road[rt] = rm
	mat_road_2 = mat_road[RoadNetwork.RoadType.TWO_LANE]
	mat_road_4 = mat_road[RoadNetwork.RoadType.FOUR_LANE]
	mat_road_6 = mat_road[RoadNetwork.RoadType.SIX_LANE_HIGHWAY]
	mat_road_x = mat_road[RoadNetwork.RoadType.EXPRESSWAY]
	mat_junction = ShaderMaterial.new(); mat_junction.shader = load("res://shaders/junction_asphalt.gdshader")
	mat_junction.set_shader_parameter("asphalt_normal", an)
	mat_junction.set_shader_parameter("asphalt_base", asphalt)

	var sh: Shader = load("res://shaders/skyscraper_interior.gdshader")
	mat_glass_blue = _facade(sh, Color(0.80, 0.84, 0.89), Color(0.28, 0.50, 0.72), 0.13, 0.0, 0.42, 0.29)
	mat_glass_gold = _facade(sh, Color(0.84, 0.80, 0.72), Color(0.64, 0.54, 0.38), 0.14, 0.0, 0.40, 0.29)
	mat_glass_emerald = _facade(sh, Color(0.76, 0.82, 0.84), Color(0.24, 0.54, 0.56), 0.12, 0.0, 0.46, 0.29)
	mat_glass_dark = _facade(sh, Color(0.30, 0.32, 0.36), Color(0.20, 0.28, 0.38), 0.10, 0.0, 0.50, 0.28)
	mat_stone_white = _facade(sh, Color(0.90, 0.89, 0.85), Color(0.38, 0.54, 0.66), 0.21, 1.0, 0.46, 0.31)
	mat_terracotta = _facade(sh, Color(0.78, 0.55, 0.40), Color(0.40, 0.50, 0.58), 0.24, 1.0, 0.46, 0.31)
	mat_brick_red = _facade(sh, Color(0.62, 0.31, 0.25), Color(0.36, 0.44, 0.54), 0.26, 1.0, 0.46, 0.31)
	mat_house_wall = _facade(sh, Color(0.93, 0.91, 0.86), Color(0.34, 0.44, 0.52), 0.25, 1.0, 0.42, 0.30)
	mat_shop_wall = _facade(sh, Color(0.86, 0.80, 0.70), Color(0.34, 0.44, 0.52), 0.25, 1.0, 0.40, 0.28)
	# Korean apartment facades: white / cream concrete with dense punched windows
	mat_apt_white = _facade(sh, Color(0.93, 0.93, 0.91), Color(0.36, 0.48, 0.58), 0.22, 1.0, 0.50, 0.32)
	mat_apt_cream = _facade(sh, Color(0.92, 0.88, 0.80), Color(0.36, 0.46, 0.56), 0.22, 1.0, 0.50, 0.32)

	var sw_sh: Shader = load("res://shaders/sidewalk.gdshader")
	for rt in RoadNetwork.ROAD_SPECS.keys():
		var sm := ShaderMaterial.new()
		sm.shader = sw_sh
		sm.set_shader_parameter("width_m", RoadNetwork.ROAD_SPECS[rt]["sidewalk_w"])
		mat_sidewalk_paver[rt] = sm
	mat_sidewalk = std_mat(Color(0.66, 0.67, 0.68), 0.86, 0.0)
	mat_sidewalk.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat_bridge_steel = std_mat(Color(0.86, 0.89, 0.93), 0.34, 0.40)
	mat_concrete = std_mat(Color(0.70, 0.70, 0.69), 0.88, 0.0)
	mat_granite_dark = std_mat(Color(0.22, 0.24, 0.27), 0.58, 0.10)
	mat_aluminum = std_mat(Color(0.76, 0.79, 0.83), 0.34, 0.55)
	mat_roof_dark = std_mat(Color(0.22, 0.23, 0.26), 0.78, 0.05)
	mat_solar = std_mat(Color(0.07, 0.15, 0.34), 0.10, 0.80)
	mat_park_turf = std_mat(Color(0.25, 0.44, 0.15), 0.92, 0.0)
	mat_lawn = std_mat(Color(0.30, 0.48, 0.17), 0.94, 0.0)
	mat_paving = std_mat(Color(0.62, 0.61, 0.58), 0.86, 0.0)
	mat_asphalt_lot = std_mat(Color(0.22, 0.23, 0.25), 0.88, 0.0)
	mat_dirt = std_mat(Color(0.45, 0.36, 0.26), 0.96, 0.0)
	mat_hedge = std_mat(Color(0.14, 0.30, 0.11), 0.92, 0.0)
	mat_pool = std_mat(Color(0.18, 0.62, 0.78), 0.05, 0.1)
	mat_water_blue = std_mat(Color(0.14, 0.56, 0.78), 0.12, 0.22)
	mat_red_accent = std_mat(Color(0.78, 0.16, 0.15), 0.45, 0.05)
	mat_blue_accent = std_mat(Color(0.12, 0.40, 0.74), 0.38, 0.1)
	mat_white_mark = std_mat(Color(0.94, 0.95, 0.96), 0.65, 0.0)
	mat_tunnel_dark = std_mat(Color(0.03, 0.03, 0.035), 1.0, 0.0)
	mat_sound_wall = std_mat(Color(0.55, 0.72, 0.70), 0.15, 0.1)
	mat_sound_wall.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat_sound_wall.albedo_color.a = 0.55
	mat_sound_wall.cull_mode = BaseMaterial3D.CULL_DISABLED
	# Green waterproof roof paint seen on most Korean flat roofs (옥상 방수 페인트)
	mat_roof_green = std_mat(Color(0.30, 0.55, 0.38), 0.7, 0.0)
	for c in [Color(0.10, 0.36, 0.62), Color(0.62, 0.16, 0.18), Color(0.16, 0.48, 0.34), Color(0.78, 0.52, 0.16), Color(0.36, 0.30, 0.56)]:
		mat_apt_accents.append(std_mat(c, 0.5, 0.05))
	for c in [Color(0.92, 0.26, 0.20), Color(0.98, 0.78, 0.16), Color(0.18, 0.52, 0.90), Color(0.30, 0.74, 0.32)]:
		mat_play.append(std_mat(c, 0.55, 0.0))
	mat_neon_red = _emissive(Color(1.0, 0.12, 0.10), 0.4)
	for c in [Color(0.85, 0.12, 0.14), Color(0.10, 0.30, 0.72), Color(0.95, 0.70, 0.08), Color(0.10, 0.55, 0.30), Color(0.55, 0.15, 0.55), Color(0.92, 0.42, 0.10)]:
		var sm := std_mat(c, 0.45, 0.0)
		sm.emission_enabled = true
		sm.emission = c
		sm.emission_energy_multiplier = 0.0
		mat_sign_cols.append(sm)
	mat_wood_bench = std_mat(Color(0.50, 0.32, 0.17), 0.84, 0.0)
	mat_wood_clad = std_mat(Color(0.58, 0.40, 0.24), 0.80, 0.0)
	mat_industrial = std_mat(Color(0.56, 0.58, 0.60), 0.70, 0.30)
	mat_trunk = std_mat(Color(0.30, 0.22, 0.15), 0.95, 0.0)
	mat_scaffold = std_mat(Color(0.86, 0.50, 0.12), 0.7, 0.1)
	mat_crane = std_mat(Color(0.95, 0.72, 0.10), 0.5, 0.3)
	mat_car_glass = std_mat(Color(0.10, 0.14, 0.20), 0.08, 0.5)

	mat_awnings = [
		std_mat(Color(0.76, 0.18, 0.20), 0.78, 0.0), std_mat(Color(0.14, 0.38, 0.68), 0.78, 0.0),
		std_mat(Color(0.16, 0.52, 0.34), 0.78, 0.0), std_mat(Color(0.86, 0.56, 0.14), 0.78, 0.0),
		std_mat(Color(0.46, 0.22, 0.52), 0.78, 0.0)
	]
	mat_roofs = [
		std_mat(Color(0.62, 0.30, 0.20), 0.82, 0.0), std_mat(Color(0.24, 0.26, 0.30), 0.70, 0.05),
		std_mat(Color(0.42, 0.29, 0.21), 0.85, 0.0), std_mat(Color(0.32, 0.38, 0.46), 0.70, 0.05),
		std_mat(Color(0.52, 0.22, 0.18), 0.80, 0.0), std_mat(Color(0.30, 0.40, 0.34), 0.72, 0.05)
	]
	mat_greenhouse = std_mat(Color(0.78, 0.88, 0.86), 0.12, 0.35)
	mat_giwa = std_mat(Color(0.20, 0.21, 0.23), 0.62, 0.15)
	mat_plaster = std_mat(Color(0.93, 0.90, 0.82), 0.9, 0.0)
	mat_timber = std_mat(Color(0.36, 0.22, 0.13), 0.8, 0.0)
	mat_stone_base = std_mat(Color(0.62, 0.60, 0.56), 0.95, 0.0)
	mat_containers = [
		std_mat(Color(0.72, 0.18, 0.14), 0.7, 0.3), std_mat(Color(0.14, 0.36, 0.62), 0.7, 0.3),
		std_mat(Color(0.18, 0.50, 0.30), 0.7, 0.3), std_mat(Color(0.86, 0.60, 0.12), 0.7, 0.3),
		std_mat(Color(0.82, 0.82, 0.80), 0.7, 0.3)
	]
	mat_cars = [
		std_mat(Color(0.92, 0.93, 0.95), 0.25, 0.5), std_mat(Color(0.12, 0.14, 0.18), 0.25, 0.5),
		std_mat(Color(0.70, 0.14, 0.15), 0.25, 0.5), std_mat(Color(0.18, 0.36, 0.66), 0.25, 0.5),
		std_mat(Color(0.56, 0.58, 0.62), 0.25, 0.5)
	]

	mat_street_tree_fol = _foliage(Color(0.22, 0.42, 0.15), false, 0.45, 0.03)
	mat_pine = _foliage(Color(0.82, 0.86, 0.82), true, 0.30, 0.08)
	mat_pine.set_shader_parameter("evergreen", true)
	mat_oak = _foliage(Color(0.92, 0.94, 0.88), true, 0.65, 0.10)
	mat_cherry = std_mat(Color(0.97, 0.72, 0.81), 0.78, 0.0)
	mat_track_red = std_mat(Color(0.72, 0.29, 0.21), 0.88, 0.0)
	mat_coal_pile = std_mat(Color(0.11, 0.12, 0.14), 0.96, 0.05)
	mat_pine_std = std_mat(Color(0.13, 0.30, 0.15), 0.84, 0.0)

	mat_signal_green = _emissive(Color(0.14, 0.94, 0.42), 2.4)
	mat_signal_amber = _emissive(Color(0.95, 0.68, 0.10), 1.1)
	mat_signal_red = _emissive(Color(0.94, 0.16, 0.16), 1.6)
	mat_lamp_glow = _emissive(Color(1.0, 0.88, 0.62), 0.6)
	mat_beacon_red = _emissive(Color(1.0, 0.12, 0.10), 3.2)

	mat_preview = StandardMaterial3D.new()
	mat_preview.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat_preview.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat_preview.albedo_color = Color(0.18, 0.80, 1.0, 0.6)
	mat_preview.no_depth_test = true
	mat_preview.cull_mode = BaseMaterial3D.CULL_DISABLED

# Particle smoke plume (CPUParticles3D works identically on Forward+ and GL Compatibility), excluded from batching
var _smoke_mesh: QuadMesh
var _smoke_ramp: Gradient
var _smoke_curve: Curve
var _smoke_ramp_dark: Gradient

func _add_smoke(root: Node3D, pos: Vector3, strength: float, dark: bool = false) -> void:
	if _smoke_mesh == null:
		_smoke_mesh = QuadMesh.new()
		_smoke_mesh.size = Vector2(1, 1)
		var dm := StandardMaterial3D.new()
		dm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		dm.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
		dm.billboard_keep_scale = true
		dm.vertex_color_use_as_albedo = true
		dm.albedo_texture = TextureKit.soft_puff()
		dm.roughness = 1.0
		dm.cull_mode = BaseMaterial3D.CULL_DISABLED
		_smoke_mesh.material = dm
		_smoke_ramp = Gradient.new()
		_smoke_ramp.set_color(0, Color(0.78, 0.78, 0.79, 0.0))
		_smoke_ramp.set_color(1, Color(0.88, 0.89, 0.90, 0.0))
		_smoke_ramp.add_point(0.10, Color(0.66, 0.66, 0.68, 0.75))
		_smoke_ramp.add_point(0.55, Color(0.80, 0.81, 0.83, 0.40))
		_smoke_ramp_dark = Gradient.new()
		_smoke_ramp_dark.set_color(0, Color(1.0, 0.55, 0.15, 0.9))
		_smoke_ramp_dark.set_color(1, Color(0.25, 0.24, 0.24, 0.0))
		_smoke_ramp_dark.add_point(0.08, Color(0.12, 0.10, 0.09, 0.95))
		_smoke_ramp_dark.add_point(0.5, Color(0.10, 0.10, 0.11, 0.75))
		_smoke_curve = Curve.new()
		_smoke_curve.max_value = 3.0
		_smoke_curve.add_point(Vector2(0.0, 0.4))
		_smoke_curve.add_point(Vector2(1.0, 3.0))
	var p := CPUParticles3D.new()
	p.name = "Smoke"
	p.amount = int(26 * strength)
	p.lifetime = 10.0
	p.preprocess = 10.0
	p.randomness = 0.4
	p.mesh = _smoke_mesh
	p.direction = Vector3(0, 1, 0)
	p.spread = 9.0
	p.initial_velocity_min = 2.2
	p.initial_velocity_max = 3.6
	p.gravity = Vector3(0.9, 0.3, 0.4)
	p.damping_min = 0.25
	p.damping_max = 0.5
	p.scale_amount_min = 2.4
	p.scale_amount_max = 3.8
	p.scale_amount_curve = _smoke_curve
	p.color_ramp = _smoke_ramp_dark if dark else _smoke_ramp
	p.angle_min = -180.0
	p.angle_max = 180.0
	p.local_coords = false
	p.custom_aabb = AABB(Vector3(-60, -10, -60), Vector3(120, 110, 120))
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.position = pos
	p.set_meta("dyn", true)
	root.add_child(p)

# Glowing flame tongues for burning buildings (emissive additive billboards)
var _flame_mesh: QuadMesh
var _flame_ramp: Gradient

func _add_flames(root: Node3D, pos: Vector3, spread_w: float) -> void:
	if _flame_mesh == null:
		_flame_mesh = QuadMesh.new()
		_flame_mesh.size = Vector2(1, 1.4)
		var fm := StandardMaterial3D.new()
		fm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		fm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		fm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		fm.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
		fm.billboard_keep_scale = true
		fm.vertex_color_use_as_albedo = true
		fm.albedo_texture = TextureKit.soft_puff()
		fm.emission_enabled = true
		fm.emission = Color(1.0, 0.45, 0.1)
		fm.emission_energy_multiplier = 3.0
		_flame_mesh.material = fm
		_flame_ramp = Gradient.new()
		_flame_ramp.set_color(0, Color(1.0, 0.9, 0.4, 1.0))
		_flame_ramp.set_color(1, Color(0.8, 0.15, 0.02, 0.0))
		_flame_ramp.add_point(0.4, Color(1.0, 0.45, 0.08, 0.8))
	var f := CPUParticles3D.new()
	f.name = "Flames"
	f.amount = 30
	f.lifetime = 1.1
	f.preprocess = 1.0
	f.mesh = _flame_mesh
	f.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	f.emission_box_extents = Vector3(spread_w * 0.35, 0.5, spread_w * 0.35)
	f.direction = Vector3(0, 1, 0)
	f.spread = 15.0
	f.initial_velocity_min = 2.5
	f.initial_velocity_max = 5.0
	f.gravity = Vector3(0, 2.0, 0)
	f.scale_amount_min = 1.5
	f.scale_amount_max = 3.2
	f.color_ramp = _flame_ramp
	f.local_coords = false
	f.custom_aabb = AABB(Vector3(-40, -10, -40), Vector3(80, 60, 80))
	f.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	f.position = pos
	f.set_meta("dyn", true)
	root.add_child(f)
	var glow := OmniLight3D.new()
	glow.light_color = Color(1.0, 0.5, 0.15)
	glow.light_energy = 3.0
	glow.omni_range = spread_w * 1.6 + 10.0
	glow.position = pos + Vector3(0, 2, 0)
	glow.set_meta("dyn", true)
	root.add_child(glow)

func _emissive(col: Color, energy: float) -> StandardMaterial3D:
	var m := std_mat(col, 0.2, 0.0)
	m.emission_enabled = true
	m.emission = col
	m.emission_energy_multiplier = energy
	return m

func spawn_beam(parent: Node3D, a: Vector3, b: Vector3, thickness: float, mat: Material) -> void:
	var diff := b - a
	var length := diff.length()
	if length < 0.05:
		return
	var mi := add_mesh_node(parent, "Beam", unit_box(), mat)
	var dirn := diff / length
	var up := Vector3.UP if absf(dirn.dot(Vector3.UP)) < 0.99 else Vector3.RIGHT
	var basis := Basis.looking_at(-dirn, up)
	mi.transform = Transform3D(basis * Basis.from_scale(Vector3(thickness, thickness, length)), (a + b) * 0.5)

func _build_skyscraper_detail(root: Node3D, w: float, d: float, h: float, fmat: Material, btype: String, lvl: int, style: int) -> void:
	var variant: int = 0 if btype == "landmark" else (style % 4)
	var pod_h: float = minf(9.0, h * 0.22) if h >= 32.0 else minf(4.6, h * 0.28)

	# 1. Ground-floor dark granite podium + glass lobby entrance vestibule & cantilevered canopy
	spawn_box(root, Vector3(0, 1.8, 0), Vector3(w + 0.5, 3.6, d + 0.5), 0.0, mat_granite_dark)
	if pod_h > 3.6:
		spawn_box(root, Vector3(0, pod_h * 0.5 + 1.2, 0), Vector3(w, pod_h - 1.2, d), 0.0, fmat)
	spawn_box(root, Vector3(0, pod_h + 0.45, 0), Vector3(w + 1.0, 0.75, d + 1.0), 0.0, mat_concrete)
	# Cantilevered glass/steel lobby canopy + entrance frame
	spawn_box(root, Vector3(0, 4.1, d * 0.5 + 1.1), Vector3(w * 0.46, 0.32, 2.4), 0.0, mat_aluminum)
	spawn_box(root, Vector3(0, 2.0, d * 0.5 + 0.35), Vector3(w * 0.36, 3.8, 0.6), 0.0, mat_glass_blue)

	# Mid-rise commercial/office block (5–10 floors): clean proportional urban silhouette without fake skyscraper spires/helipads
	if btype != "landmark" and h < 32.0:
		var body_h := maxf(5.0, h - pod_h)
		var sw := w * (0.94 if style % 2 == 0 else 0.90)
		var sd := d * (0.94 if style % 2 == 0 else 0.90)
		spawn_box(root, Vector3(0, pod_h + body_h * 0.5, 0), Vector3(sw, body_h, sd), 0.0, fmat)
		_spawn_corner_pilasters(root, sw, sd, pod_h, body_h, mat_aluminum if style % 2 == 0 else mat_granite_dark)
		spawn_box(root, Vector3(0, h + 0.42, 0), Vector3(sw + 0.6, 0.82, sd + 0.6), 0.0, mat_concrete)
		_spawn_rooftop_hvac(root, sw * 0.75, sd * 0.75, h + 0.85)
		return

	# 2. Architectural Silhouette by Style (true high-rise >= 32m & landmarks)
	if variant == 0:
		# Art-Deco / Iconic Stepped Setback Spire Tower
		var s1_h := h * 0.48
		spawn_box(root, Vector3(0, pod_h + s1_h * 0.5, 0), Vector3(w * 0.86, s1_h, d * 0.86), 0.0, fmat)
		_spawn_corner_pilasters(root, w * 0.86, d * 0.86, pod_h, s1_h, mat_aluminum)
		spawn_box(root, Vector3(0, pod_h + s1_h + 0.35, 0), Vector3(w * 0.92, 0.72, d * 0.92), 0.0, mat_concrete)

		var s2_h := maxf(6.0, h - pod_h - s1_h)
		spawn_box(root, Vector3(0, pod_h + s1_h + s2_h * 0.5, 0), Vector3(w * 0.64, s2_h, d * 0.64), 0.0, fmat)
		spawn_box(root, Vector3(0, h + 0.45, 0), Vector3(w * 0.68, 0.85, d * 0.68), 0.0, mat_aluminum)
		spawn_box(root, Vector3(0, h + 2.1, 0), Vector3(w * 0.38, 2.6, d * 0.38), 0.0, mat_granite_dark)
		_spawn_rooftop_hvac(root, w * 0.62, d * 0.62, h + 0.9)

		if btype == "landmark" or h >= 48.0:
			var spire_h := 24.0 if btype == "landmark" else 14.0
			var spire := add_mesh_node(root, "Spire", make_cyl(0.10, 0.52, spire_h), mat_bridge_steel)
			spire.position = Vector3(0, h + 3.0 + spire_h * 0.5, 0)
			spawn_box(root, Vector3(0, h + 3.2 + spire_h, 0), Vector3(0.45, 0.45, 0.45), 0.0, mat_beacon_red)

	elif variant == 1:
		# Modern Twin-Wing Offset Glass Tower + Rooftop Helipad (for tall towers)
		var main_h := h - pod_h
		spawn_box(root, Vector3(-w * 0.10, pod_h + main_h * 0.5, -d * 0.06), Vector3(w * 0.72, main_h, d * 0.76), 0.0, fmat)
		var wing_h := main_h * 0.72
		spawn_box(root, Vector3(w * 0.24, pod_h + wing_h * 0.5, d * 0.14), Vector3(w * 0.44, wing_h, d * 0.56), 0.0, mat_glass_emerald)
		spawn_box(root, Vector3(w * 0.24, pod_h + wing_h + 0.4, d * 0.14), Vector3(w * 0.48, 0.8, d * 0.60), 0.0, mat_aluminum)
		_spawn_corner_pilasters(root, w * 0.72, d * 0.76, pod_h, main_h, mat_aluminum, Vector3(-w * 0.10, 0, -d * 0.06))
		if h >= 42.0:
			_spawn_helipad(root, Vector3(-w * 0.10, h + 0.28, -d * 0.06), minf(w, d) * 0.26)
		else:
			_spawn_rooftop_hvac(root, w * 0.56, d * 0.56, h + 0.3)

	elif variant == 2:
		# Corporate Sloped-Crown Tower with Mechanical Penthouse & Comms Dish
		var shaft_h := h - pod_h - 5.5
		spawn_box(root, Vector3(0, pod_h + shaft_h * 0.5, 0), Vector3(w * 0.84, shaft_h, d * 0.84), 0.0, fmat)
		_spawn_corner_pilasters(root, w * 0.84, d * 0.84, pod_h, shaft_h, mat_granite_dark)
		var crown_prism := PrismMesh.new()
		crown_prism.left_to_right = 0.25
		crown_prism.size = Vector3(w * 0.84, 5.8, d * 0.84)
		var cn := add_mesh_node(root, "SlopedCrown", crown_prism, fmat)
		cn.position = Vector3(0, pod_h + shaft_h + 2.9, 0)
		spawn_box(root, Vector3(w * 0.16, pod_h + shaft_h + 1.8, -d * 0.14), Vector3(w * 0.30, 3.2, d * 0.30), 0.0, mat_roof_dark)
		var mast := add_mesh_node(root, "CommsMast", make_cyl(0.08, 0.22, 10.0), mat_aluminum)
		mast.position = Vector3(-w * 0.18, pod_h + shaft_h + 8.5, 0)

	else:
		# Financial Curtain-Wall Tower with Mid-Tower Louver Band & Cantilevered Roof
		var mid_y := pod_h + (h - pod_h) * 0.52
		var lower_h := mid_y - pod_h
		var upper_h := h - mid_y - 2.6
		spawn_box(root, Vector3(0, pod_h + lower_h * 0.5, 0), Vector3(w * 0.86, lower_h, d * 0.86), 0.0, fmat)
		# Dark recessed mechanical floor louver band
		spawn_box(root, Vector3(0, mid_y + 1.3, 0), Vector3(w * 0.82, 2.6, d * 0.82), 0.0, mat_granite_dark)
		spawn_box(root, Vector3(0, mid_y + 2.6 + upper_h * 0.5, 0), Vector3(w * 0.84, upper_h, d * 0.84), 0.0, fmat)
		_spawn_corner_pilasters(root, w * 0.86, d * 0.86, pod_h, h - pod_h, mat_aluminum)
		# Cantilevered roof cornice & HVAC chiller bank
		spawn_box(root, Vector3(0, h + 0.5, 0), Vector3(w * 0.94, 1.0, d * 0.94), 0.0, mat_concrete)
		_spawn_rooftop_hvac(root, w * 0.78, d * 0.78, h + 1.0)
		if lvl >= 4:
			for sx in [-w * 0.22, w * 0.22]:
				var ant := add_mesh_node(root, "Ant", make_cyl(0.06, 0.16, 11.0), mat_aluminum)
				ant.position = Vector3(sx, h + 6.5, -d * 0.18)

func _build_factory_detail(root: Node3D, w: float, d: float, h: float, style: int) -> void:
	var hall_h := maxf(8.5, h * 0.78)
	spawn_box(root, Vector3(-w * 0.08, hall_h * 0.5, 0), Vector3(w * 0.76, hall_h, d * 0.84), 0.0, mat_industrial)
	# 3-Bay Sawtooth Factory Roof Skylights
	for k in range(-1, 2):
		var saw := PrismMesh.new()
		saw.left_to_right = 0.18
		saw.size = Vector3(w * 0.76, 2.6, d * 0.26)
		var sn := add_mesh_node(root, "SawRoof", saw, mat_roof_dark)
		sn.position = Vector3(-w * 0.08, hall_h + 1.3, k * d * 0.27)
	# Tall Tapered Industrial Smokestack with Red & White Safety Bands!
	var stack_h := hall_h + 15.0 + float(style % 3) * 3.0
	var stack_x := w * 0.34
	var stack := add_mesh_node(root, "Smokestack", make_cyl(0.85, 1.45, stack_h), mat_concrete)
	stack.position = Vector3(stack_x, stack_h * 0.5, -d * 0.28)
	var band := add_mesh_node(root, "StackBand", make_cyl(0.95, 1.02, 2.4), mat_red_accent)
	band.position = Vector3(stack_x, stack_h - 3.2, -d * 0.28)
	if smoke_enabled:
		_add_smoke(root, Vector3(stack_x, stack_h + 0.5, -d * 0.28), 1.0)
	# Twin Metallic Storage Silos + Connecting Pipe
	for sz in [0.08, 0.30]:
		var silo := add_mesh_node(root, "Silo", make_cyl(2.1, 2.1, hall_h * 0.85), mat_aluminum)
		silo.position = Vector3(w * 0.34, hall_h * 0.425, d * sz)
	spawn_beam(root, Vector3(w * 0.28, hall_h * 0.72, d * 0.08), Vector3(w * 0.12, hall_h * 0.72, d * 0.08), 0.45, mat_aluminum)

func _build_water_station_detail(root: Node3D, w: float, d: float) -> void:
	# Concrete riverfront deck + blue-roofed control station + dual turquoise filtration tanks + steel pipes!
	spawn_box(root, Vector3(-w * 0.22, 3.6, -d * 0.12), Vector3(w * 0.44, 7.2, d * 0.62), 0.0, mat_stone_white)
	var roof := PrismMesh.new(); roof.size = Vector3(w * 0.48, 2.4, d * 0.68)
	var rn := add_mesh_node(root, "PumpRoof", roof, mat_blue_accent)
	rn.position = Vector3(-w * 0.22, 8.4, -d * 0.12)
	# Dual Cylindrical Blue Filtration Tanks
	for tz in [-d * 0.22, d * 0.20]:
		var tk := add_mesh_node(root, "WaterTank", make_cyl(3.2, 3.2, 6.2), mat_water_blue)
		tk.position = Vector3(w * 0.22, 3.3, tz)
		var cap := add_mesh_node(root, "TankCap", make_cyl(2.2, 3.25, 0.9), mat_aluminum)
		cap.position = Vector3(w * 0.22, 6.85, tz)
	# Overhead Steel Intake Pipe Manifold
	spawn_beam(root, Vector3(-w * 0.05, 5.2, -d * 0.22), Vector3(w * 0.22, 5.2, -d * 0.22), 0.52, mat_aluminum)
	spawn_beam(root, Vector3(-w * 0.05, 5.2, d * 0.20), Vector3(w * 0.22, 5.2, d * 0.20), 0.52, mat_aluminum)

func _build_hospital_detail(root: Node3D, w: float, d: float, h: float) -> void:
	spawn_box(root, Vector3(0, h * 0.28, 0), Vector3(w * 0.94, h * 0.56, d * 0.88), 0.0, mat_stone_white)
	spawn_box(root, Vector3(-w * 0.10, h * 0.68, -d * 0.08), Vector3(w * 0.64, h * 0.64, d * 0.62), 0.0, mat_stone_white)
	# Blue Glass Medical Atrium + Ambulance Canopy
	spawn_box(root, Vector3(w * 0.24, 5.2, d * 0.30), Vector3(w * 0.34, 10.0, d * 0.36), 0.0, mat_glass_blue)
	spawn_box(root, Vector3(w * 0.24, 3.6, d * 0.52), Vector3(w * 0.36, 0.38, 2.8), 0.0, mat_aluminum)
	# Bold Red Cross Medical Emblem on Upper Facade
	spawn_box(root, Vector3(-w * 0.10, h * 0.82, d * 0.24), Vector3(3.4, 0.95, 0.32), 0.0, mat_red_accent)
	spawn_box(root, Vector3(-w * 0.10, h * 0.82, d * 0.24), Vector3(0.95, 3.4, 0.32), 0.0, mat_red_accent)
	# Rooftop Medical Helipad
	_spawn_helipad(root, Vector3(-w * 0.10, h + 0.30, -d * 0.08), 4.6)

func _build_fire_station_detail(root: Node3D, w: float, d: float, h: float) -> void:
	spawn_box(root, Vector3(-w * 0.08, h * 0.48, 0), Vector3(w * 0.80, h * 0.96, d * 0.84), 0.0, mat_brick_red)
	spawn_box(root, Vector3(-w * 0.08, h * 0.98, 0), Vector3(w * 0.84, 0.8, d * 0.88), 0.0, mat_concrete)
	# Three Recessed Fire Engine Garage Bays
	for gx in [-w * 0.30, -w * 0.08, w * 0.14]:
		spawn_box(root, Vector3(gx, 2.4, d * 0.43), Vector3(w * 0.17, 4.4, 0.38), 0.0, mat_granite_dark)
		spawn_box(root, Vector3(gx, 4.75, d * 0.44), Vector3(w * 0.19, 0.35, 0.45), 0.0, mat_red_accent)
	# Hose-Drying Watch Tower + Red Emergency Beacon
	var tw_h := h + 7.5
	spawn_box(root, Vector3(w * 0.32, tw_h * 0.5, -d * 0.24), Vector3(4.2, tw_h, 4.2), 0.0, mat_brick_red)
	spawn_box(root, Vector3(w * 0.32, tw_h + 0.45, -d * 0.24), Vector3(0.7, 0.7, 0.7), 0.0, mat_beacon_red)

func _build_police_hq_detail(root: Node3D, w: float, d: float, h: float) -> void:
	spawn_box(root, Vector3(0, h * 0.5, 0), Vector3(w * 0.88, h, d * 0.84), 0.0, mat_stone_white)
	spawn_box(root, Vector3(0, h + 0.4, 0), Vector3(w * 0.92, 0.85, d * 0.88), 0.0, mat_granite_dark)
	# Authoritative Blue Trim Sign Band & Entrance Portico Columns
	spawn_box(root, Vector3(0, 4.4, d * 0.44), Vector3(w * 0.56, 0.95, 0.45), 0.0, mat_blue_accent)
	for cx in [-w * 0.20, 0.0, w * 0.20]:
		var col := add_mesh_node(root, "Col", make_cyl(0.32, 0.36, 4.2), mat_concrete)
		col.position = Vector3(cx, 2.1, d * 0.46)
	# Rooftop Police Radio Comms Mast
	var mast := add_mesh_node(root, "RadioMast", make_cyl(0.10, 0.28, 9.5), mat_aluminum)
	mast.position = Vector3(w * 0.24, h + 5.2, -d * 0.18)

func _build_campus_detail(root: Node3D, w: float, d: float, h: float, is_uni: bool) -> void:
	spawn_box(root, Vector3(0, 0.28, 0), Vector3(w + 1.4, 0.22, d + 1.4), 0.0, mat_park_turf)
	var mat := mat_brick_red if is_uni else mat_terracotta
	# Main Academic Hall + Twin Campus Wings
	spawn_box(root, Vector3(0, h * 0.44, -d * 0.16), Vector3(w * 0.86, h * 0.88, d * 0.42), 0.0, mat)
	spawn_box(root, Vector3(-w * 0.30, h * 0.36, d * 0.18), Vector3(w * 0.26, h * 0.72, d * 0.46), 0.0, mat)
	spawn_box(root, Vector3(w * 0.30, h * 0.36, d * 0.18), Vector3(w * 0.26, h * 0.72, d * 0.46), 0.0, mat)
	# Pitched Main Roof
	var mr := PrismMesh.new(); mr.size = Vector3(w * 0.90, 3.2, d * 0.46)
	var mn := add_mesh_node(root, "CampusRoof", mr, mat_roof_dark)
	mn.position = Vector3(0, h * 0.88 + 1.6, -d * 0.16)
	# Iconic Central Clock Tower with Pointed Spire!
	var tw_h := h + (12.0 if is_uni else 6.5)
	spawn_box(root, Vector3(0, tw_h * 0.5, -d * 0.16), Vector3(4.6, tw_h, 4.6), 0.0, mat_stone_white)
	var sp := add_mesh_node(root, "ClockSpire", make_cone(2.8, 6.2), mat_roof_dark)
	sp.position = Vector3(0, tw_h + 3.1, -d * 0.16)
	# Courtyard Flagpole
	var fp := add_mesh_node(root, "Flagpole", make_cyl(0.08, 0.12, 9.0), mat_aluminum)
	fp.position = Vector3(0, 4.5, d * 0.26)
	spawn_box(root, Vector3(0.95, 8.2, d * 0.26), Vector3(1.8, 1.1, 0.10), 0.0, mat_blue_accent)

func _build_park_detail(root: Node3D, w: float, d: float) -> void:
	spawn_box(root, Vector3(0, 0.36, 0), Vector3(w, 0.26, d), 0.0, mat_park_turf)
	# Cross-Shaped Paved Stone Walkways
	spawn_box(root, Vector3(0, 0.51, 0), Vector3(w, 0.08, 2.8), 0.0, mat_sidewalk)
	spawn_box(root, Vector3(0, 0.51, 0), Vector3(2.8, 0.08, d), 0.0, mat_sidewalk)
	# Two-Tier Central Stone Fountain with Turquoise Water Basin!
	var f_rim := add_mesh_node(root, "FountainRim", make_cyl(3.4, 3.7, 0.85), mat_concrete)
	f_rim.position = Vector3(0, 0.82, 0)
	var f_wat := add_mesh_node(root, "FountainWater", make_cyl(2.95, 2.95, 0.25), mat_water_blue)
	f_wat.position = Vector3(0, 1.18, 0)
	var f_ped := add_mesh_node(root, "FountainPed", make_cyl(0.65, 0.95, 2.1), mat_concrete)
	f_ped.position = Vector3(0, 1.85, 0)
	var f_bowl := add_mesh_node(root, "FountainBowl", make_cyl(1.45, 0.55, 0.55), mat_concrete)
	f_bowl.position = Vector3(0, 2.65, 0)
	# 4 Wooden Park Benches + 4 Lush Ornamental Trees + 2 Glowing Park Lamps
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			spawn_box(root, Vector3(sx * 4.8, 0.92, sz * 2.4), Vector3(1.9, 0.45, 0.65), 0.0, mat_wood_bench)
			var tx: float = float(sx) * (w * 0.34)
			var tz: float = float(sz) * (d * 0.34)
			var tr := add_mesh_node(root, "ParkTrk", make_cyl(0.22, 0.34, 3.0), mat_trunk)
			tr.position = Vector3(tx, 1.8, tz)
			var sp := SphereMesh.new(); sp.radius = 2.4; sp.height = 4.0; sp.radial_segments = 9; sp.rings = 5
			var cn := add_mesh_node(root, "ParkCan", sp, mat_street_tree_fol)
			cn.position = Vector3(tx, 4.4, tz)
	for lx in [-w * 0.26, w * 0.26]:
		var lp := add_mesh_node(root, "ParkLamp", make_cyl(0.08, 0.12, 4.4), mat_granite_dark)
		lp.position = Vector3(lx, 2.5, 2.2)
		var lb := SphereMesh.new(); lb.radius = 0.34; lb.height = 0.68
		var lbn := add_mesh_node(root, "ParkBulb", lb, mat_lamp_glow)
		lbn.position = Vector3(lx, 4.85, 2.2)

func _build_wind_turbine_detail(root: Node3D) -> void:
	var base := add_mesh_node(root, "TurbBase", make_cyl(2.6, 3.2, 1.2), mat_concrete)
	base.position = Vector3(0, 0.6, 0)
	var mast := add_mesh_node(root, "Mast", make_cyl(0.55, 1.25, 40.0), mat_bridge_steel)
	mast.position = Vector3(0, 20.5, 0)
	var band := add_mesh_node(root, "SafetyBand", make_cyl(0.75, 0.80, 2.2), mat_red_accent)
	band.position = Vector3(0, 28.0, 0)
	spawn_box(root, Vector3(0, 40.8, 0.9), Vector3(2.0, 2.0, 4.8), 0.0, mat_bridge_steel)
	spawn_box(root, Vector3(0, 42.1, -0.8), Vector3(0.45, 0.45, 0.45), 0.0, mat_beacon_red)
	var nose := add_mesh_node(root, "Nose", make_cone(1.0, 2.2), mat_bridge_steel)
	nose.position = Vector3(0, 40.8, 3.8); nose.rotation.x = PI * 0.5
	var hub := Node3D.new(); hub.position = Vector3(0, 40.8, 3.5); root.add_child(hub)
	for k in range(3):
		var blade_p := Node3D.new(); blade_p.rotation.z = k * (TAU / 3.0); hub.add_child(blade_p)
		spawn_box(blade_p, Vector3(0, 7.6, 0), Vector3(0.72, 15.2, 0.22), 0.0, mat_bridge_steel)
		spawn_box(blade_p, Vector3(0, 14.4, 0), Vector3(0.48, 2.2, 0.24), 0.0, mat_red_accent)
	hub.set_meta("dyn", true)
	root.set_meta("rotor", hub)

func _build_solar_farm_detail(root: Node3D, w: float, d: float) -> void:
	# Transformer substation cabin
	spawn_box(root, Vector3(-w * 0.36, 1.8, -d * 0.32), Vector3(4.2, 3.2, 3.6), 0.0, mat_industrial)
	for rx in [-6.8, 0.5, 7.8]:
		for rz in [-6.2, 0.4, 7.0]:
			if rx < -4.0 and rz < -3.0:
				continue
			spawn_box(root, Vector3(rx, 1.25, rz), Vector3(0.35, 2.2, 0.35), 0.0, mat_aluminum)
			var frame := spawn_box(root, Vector3(rx, 2.35, rz), Vector3(6.4, 0.16, 4.9), 0.0, mat_aluminum)
			frame.rotation.x = 0.32
			var panel := spawn_box(root, Vector3(rx, 2.48, rz), Vector3(6.1, 0.14, 4.6), 0.0, mat_solar)
			panel.rotation.x = 0.32

func _build_coal_plant(root: Node3D, w: float, d: float) -> void:
	# Main brick & steel boiler hall + lower turbine hall
	spawn_box(root, Vector3(-w * 0.14, 6.2, -d * 0.06), Vector3(w * 0.44, 11.8, d * 0.56), 0.0, mat_industrial)
	spawn_box(root, Vector3(-w * 0.14, 12.2, -d * 0.06), Vector3(w * 0.46, 0.6, d * 0.58), 0.0, mat_roof_dark)
	spawn_box(root, Vector3(-w * 0.14, 4.0, d * 0.30), Vector3(w * 0.42, 7.2, d * 0.24), 0.0, mat_brick_red)
	spawn_box(root, Vector3(-w * 0.14, 7.8, d * 0.30), Vector3(w * 0.44, 0.5, d * 0.26), 0.0, mat_concrete)
	# Twin tall striped smokestacks
	for sz in [-d * 0.22, d * 0.08]:
		var st := add_mesh_node(root, "CoalStack", make_cyl(1.15, 2.0, 24.5), mat_concrete)
		st.position = Vector3(-w * 0.38, 12.5, sz)
		var b1 := add_mesh_node(root, "StackBand1", make_cyl(1.30, 1.38, 2.2), mat_red_accent)
		b1.position = Vector3(-w * 0.38, 21.0, sz)
		var b2 := add_mesh_node(root, "StackBand2", make_cyl(1.42, 1.50, 2.0), mat_white_mark)
		b2.position = Vector3(-w * 0.38, 18.8, sz)
		if smoke_enabled:
			_add_smoke(root, Vector3(-w * 0.38, 25.0, sz), 1.25, true)
	# Coal storage yard + dark charcoal heap + conveyor bridge into boiler hall
	spawn_box(root, Vector3(w * 0.26, 0.9, 0.0), Vector3(w * 0.32, 1.2, d * 0.62), 0.0, mat_concrete)
	var heap1 := add_mesh_node(root, "CoalHeap1", make_cone(4.6, 4.2), mat_coal_pile)
	heap1.position = Vector3(w * 0.26, 2.6, -d * 0.12)
	var heap2 := add_mesh_node(root, "CoalHeap2", make_cone(3.8, 3.4), mat_coal_pile)
	heap2.position = Vector3(w * 0.28, 2.2, d * 0.14)
	var conv := spawn_box(root, Vector3(w * 0.08, 6.4, -d * 0.06), Vector3(w * 0.28, 1.3, 1.8), 0.0, mat_bridge_steel)
	conv.rotation.z = -0.34
	# Transformer bay along front apron
	for tx in [w * 0.14, w * 0.28]:
		spawn_box(root, Vector3(tx, 1.8, d * 0.38), Vector3(2.4, 2.8, 2.2), 0.0, mat_aluminum)

func _build_gas_plant(root: Node3D, w: float, d: float) -> void:
	# Sleek silver/blue combined-cycle turbine hall
	spawn_box(root, Vector3(-w * 0.16, 5.2, 0.0), Vector3(w * 0.44, 9.8, d * 0.56), 0.0, mat_aluminum)
	spawn_box(root, Vector3(-w * 0.16, 10.2, 0.0), Vector3(w * 0.46, 0.5, d * 0.58), 0.0, mat_roof_dark)
	spawn_box(root, Vector3(-w * 0.16, 6.6, d * 0.285), Vector3(w * 0.38, 2.4, 0.35), 0.0, mat_blue_accent)
	# Dual HRSG heat-recovery boiler stacks
	for sz in [-d * 0.18, d * 0.16]:
		spawn_box(root, Vector3(-w * 0.38, 6.5, sz), Vector3(4.2, 12.2, 5.0), 0.0, mat_bridge_steel)
		var fl := add_mesh_node(root, "GasStack", make_cyl(0.95, 1.35, 22.0), mat_aluminum)
		fl.position = Vector3(-w * 0.40, 11.4, sz)
		var ring := add_mesh_node(root, "GasRing", make_cyl(1.05, 1.12, 1.6), mat_blue_accent)
		ring.position = Vector3(-w * 0.40, 19.6, sz)
		if smoke_enabled:
			_add_smoke(root, Vector3(-w * 0.40, 22.8, sz), 0.45, false)
	# Two white spherical LNG storage tanks on concrete pedestals
	var sp_mesh := SphereMesh.new(); sp_mesh.radius = 4.6; sp_mesh.height = 9.2; sp_mesh.radial_segments = 14; sp_mesh.rings = 8
	for sz in [-d * 0.20, d * 0.20]:
		var ped := add_mesh_node(root, "LngPed", make_cyl(3.8, 4.1, 2.0), mat_concrete)
		ped.position = Vector3(w * 0.25, 1.2, sz)
		var tank := add_mesh_node(root, "LngSphere", sp_mesh, mat_white_mark)
		tank.position = Vector3(w * 0.25, 6.2, sz)
		var eq := add_mesh_node(root, "LngBand", make_cyl(4.68, 4.68, 0.55), mat_blue_accent)
		eq.position = Vector3(w * 0.25, 6.2, sz)
	# Overhead pipeline manifold connecting LNG spheres to turbine hall
	spawn_box(root, Vector3(w * 0.06, 4.2, 0.0), Vector3(w * 0.26, 0.7, 0.7), 0.0, mat_aluminum)
	spawn_box(root, Vector3(w * 0.25, 4.2, 0.0), Vector3(0.7, 0.7, d * 0.42), 0.0, mat_aluminum)

func _build_plaza(root: Node3D, w: float, d: float) -> void:
	# Elevated granite plaza deck with dark stone inset ring
	spawn_box(root, Vector3(0, 0.42, 0), Vector3(w - 0.6, 0.26, d - 0.6), 0.0, mat_sidewalk)
	spawn_box(root, Vector3(0, 0.56, 0), Vector3(w * 0.78, 0.08, d * 0.78), 0.0, mat_paving)
	# Wide circular tiered fountain centerpiece
	var outer := add_mesh_node(root, "PlazaRim", make_cyl(4.9, 5.2, 0.9), mat_stone_base)
	outer.position = Vector3(0, 0.92, 0)
	var basin := add_mesh_node(root, "PlazaWater", make_cyl(4.4, 4.4, 0.24), mat_water_blue)
	basin.position = Vector3(0, 1.28, 0)
	var tier1 := add_mesh_node(root, "PlazaTier1", make_cyl(2.2, 1.1, 0.6), mat_concrete)
	tier1.position = Vector3(0, 2.0, 0)
	var col := add_mesh_node(root, "PlazaCol", make_cyl(0.55, 0.85, 2.8), mat_stone_base)
	col.position = Vector3(0, 2.4, 0)
	var jet := add_mesh_node(root, "PlazaJet", make_cyl(0.28, 0.55, 1.6), mat_water_blue)
	jet.position = Vector3(0, 4.2, 0)
	# 4 corner planter beds with cherry blossom trees, wooden benches & warm lamps
	var sp := SphereMesh.new(); sp.radius = 2.3; sp.height = 3.6; sp.radial_segments = 9; sp.rings = 5
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			var px: float = float(sx) * w * 0.34
			var pz: float = float(sz) * d * 0.34
			spawn_box(root, Vector3(px, 0.72, pz), Vector3(4.2, 0.48, 4.2), 0.0, mat_stone_base)
			spawn_box(root, Vector3(px, 0.98, pz), Vector3(3.6, 0.14, 3.6), 0.0, mat_park_turf)
			var tr := add_mesh_node(root, "PlTrk", make_cyl(0.20, 0.30, 2.8), mat_trunk)
			tr.position = Vector3(px, 2.2, pz)
			var cn := add_mesh_node(root, "PlCan", sp, mat_cherry)
			cn.position = Vector3(px, 4.4, pz)
			spawn_box(root, Vector3(float(sx) * 6.4, 0.92, float(sz) * 2.2), Vector3(0.7, 0.48, 2.1), 0.0, mat_wood_bench)
			var lp := add_mesh_node(root, "PlLamp", make_cyl(0.08, 0.11, 4.2), mat_granite_dark)
			lp.position = Vector3(float(sx) * 6.6, 2.6, float(sz) * 6.6)
			var lb := SphereMesh.new(); lb.radius = 0.34; lb.height = 0.68
			var lbn := add_mesh_node(root, "PlBulb", lb, mat_lamp_glow)
			lbn.position = Vector3(float(sx) * 6.6, 4.85, float(sz) * 6.6)

func _build_sports_park(root: Node3D, w: float, d: float) -> void:
	# Outer grass margin + terracotta athletic running track pad
	spawn_box(root, Vector3(0, 0.36, 0), Vector3(w, 0.24, d), 0.0, mat_lawn)
	var tw := w * 0.88
	var td := d * 0.78
	spawn_box(root, Vector3(0, 0.50, -d * 0.04), Vector3(tw, 0.10, td), 0.0, mat_track_red)
	# Crisp white track lane perimeter stripe
	spawn_box(root, Vector3(0, 0.57, -d * 0.04 + td * 0.45), Vector3(tw * 0.92, 0.04, 0.24), 0.0, mat_white_mark)
	spawn_box(root, Vector3(0, 0.57, -d * 0.04 - td * 0.45), Vector3(tw * 0.92, 0.04, 0.24), 0.0, mat_white_mark)
	# Inner lush soccer/football turf pitch
	var pw := tw * 0.74
	var pd := td * 0.70
	spawn_box(root, Vector3(0, 0.56, -d * 0.04), Vector3(pw, 0.08, pd), 0.0, mat_park_turf)
	# White pitch touchlines, halfway line & center ring
	spawn_box(root, Vector3(0, 0.62, -d * 0.04 + pd * 0.47), Vector3(pw * 0.94, 0.04, 0.22), 0.0, mat_white_mark)
	spawn_box(root, Vector3(0, 0.62, -d * 0.04 - pd * 0.47), Vector3(pw * 0.94, 0.04, 0.22), 0.0, mat_white_mark)
	spawn_box(root, Vector3(-pw * 0.47, 0.62, -d * 0.04), Vector3(0.22, 0.04, pd * 0.94), 0.0, mat_white_mark)
	spawn_box(root, Vector3(pw * 0.47, 0.62, -d * 0.04), Vector3(0.22, 0.04, pd * 0.94), 0.0, mat_white_mark)
	spawn_box(root, Vector3(0, 0.62, -d * 0.04), Vector3(0.22, 0.04, pd * 0.94), 0.0, mat_white_mark)
	var cc := add_mesh_node(root, "CenterCircle", make_cyl(2.6, 2.6, 0.05), mat_white_mark)
	cc.position = Vector3(0, 0.61, -d * 0.04)
	var ci := add_mesh_node(root, "CenterInner", make_cyl(2.35, 2.35, 0.07), mat_park_turf)
	ci.position = Vector3(0, 0.615, -d * 0.04)
	# Twin soccer goals
	for sx in [-1.0, 1.0]:
		var gx: float = float(sx) * pw * 0.46
		spawn_box(root, Vector3(gx, 1.7, -d * 0.04 - 2.1), Vector3(0.18, 2.2, 0.18), 0.0, mat_white_mark)
		spawn_box(root, Vector3(gx, 1.7, -d * 0.04 + 2.1), Vector3(0.18, 2.2, 0.18), 0.0, mat_white_mark)
		spawn_box(root, Vector3(gx, 2.8, -d * 0.04), Vector3(0.18, 0.18, 4.4), 0.0, mat_white_mark)
	# Stepped spectator bleachers along front edge
	for step in range(3):
		spawn_box(root, Vector3(0, 0.75 + float(step) * 0.55, d * 0.39 + float(step) * 0.72), Vector3(w * 0.56, 0.52, 0.70), 0.0, mat_concrete)
	spawn_box(root, Vector3(0, 2.35, d * 0.44), Vector3(w * 0.56, 0.18, 1.2), 0.0, mat_blue_accent)
	# 4 corner stadium floodlight masts
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			var fx: float = float(sx) * (w * 0.45)
			var fz: float = float(sz) * (d * 0.42)
			var pole := add_mesh_node(root, "FloodPole", make_cyl(0.14, 0.22, 10.5), mat_aluminum)
			pole.position = Vector3(fx, 5.5, fz)
			spawn_box(root, Vector3(fx, 10.8, fz), Vector3(1.8, 0.9, 0.55), 0.0, mat_lamp_glow)

func _build_botanical(root: Node3D, w: float, d: float) -> void:
	# Lush park terrain + cross stone footpaths
	spawn_box(root, Vector3(0, 0.36, 0), Vector3(w, 0.24, d), 0.0, mat_park_turf)
	spawn_box(root, Vector3(0, 0.50, d * 0.16), Vector3(w * 0.92, 0.08, 2.6), 0.0, mat_sidewalk)
	spawn_box(root, Vector3(-w * 0.08, 0.50, 0), Vector3(2.6, 0.08, d * 0.92), 0.0, mat_sidewalk)
	# Iconic central Conservatory Glass Greenhouse (stone base + glass pavilion + central dome)
	spawn_box(root, Vector3(-w * 0.08, 1.2, -d * 0.12), Vector3(16.0, 1.6, 11.2), 0.0, mat_stone_base)
	spawn_box(root, Vector3(-w * 0.08, 4.6, -d * 0.12), Vector3(15.2, 5.4, 10.4), 0.0, mat_greenhouse)
	for rx in [-7.2, -3.6, 0.0, 3.6, 7.2]:
		spawn_box(root, Vector3(-w * 0.08 + rx, 4.6, -d * 0.12), Vector3(0.32, 5.7, 10.7), 0.0, mat_aluminum)
	var dome := SphereMesh.new(); dome.radius = 5.4; dome.height = 9.0; dome.radial_segments = 14; dome.rings = 8
	var dn := add_mesh_node(root, "BotDome", dome, mat_greenhouse)
	dn.position = Vector3(-w * 0.08, 7.8, -d * 0.12)
	var cap := add_mesh_node(root, "BotCap", make_cyl(1.4, 1.8, 1.2), mat_aluminum)
	cap.position = Vector3(-w * 0.08, 12.2, -d * 0.12)
	# Serene ecological pond with stone rim & wooden footbridge
	var pond_rim := add_mesh_node(root, "PondRim", make_cyl(5.6, 5.9, 0.45), mat_stone_base)
	pond_rim.position = Vector3(w * 0.28, 0.62, -d * 0.04)
	var pond := add_mesh_node(root, "PondWater", make_cyl(5.1, 5.1, 0.25), mat_water_blue)
	pond.position = Vector3(w * 0.28, 0.78, -d * 0.04)
	spawn_box(root, Vector3(w * 0.28, 1.12, -d * 0.04), Vector3(2.0, 0.28, 10.6), 0.0, mat_wood_bench)
	# Diverse botanical grove: pine cones, broadleaf crowns & cherry blossoms
	var sp := SphereMesh.new(); sp.radius = 2.4; sp.height = 4.0; sp.radial_segments = 9; sp.rings = 5
	var spots := [
		[Vector3(-w * 0.38, 0, -d * 0.34), 0], [Vector3(-w * 0.36, 0, d * 0.04), 2],
		[Vector3(-w * 0.34, 0, d * 0.34), 1], [Vector3(w * 0.04, 0, d * 0.34), 2],
		[Vector3(w * 0.28, 0, d * 0.34), 1], [Vector3(w * 0.36, 0, -d * 0.34), 0],
		[Vector3(w * 0.10, 0, -d * 0.36), 0], [Vector3(-w * 0.16, 0, d * 0.34), 1]
	]
	for item in spots:
		var p: Vector3 = item[0]
		var kind: int = int(item[1])
		var tr := add_mesh_node(root, "BotTrk", make_cyl(0.22, 0.34, 3.2), mat_trunk)
		tr.position = Vector3(p.x, 1.9, p.z)
		if kind == 0:
			var c1 := add_mesh_node(root, "BotPine1", make_cone(2.5, 5.2), mat_pine_std)
			c1.position = Vector3(p.x, 4.8, p.z)
			var c2 := add_mesh_node(root, "BotPine2", make_cone(1.8, 3.8), mat_pine_std)
			c2.position = Vector3(p.x, 7.2, p.z)
		elif kind == 2:
			var ch := add_mesh_node(root, "BotCherry", sp, mat_cherry)
			ch.position = Vector3(p.x, 4.6, p.z)
		else:
			var oa := add_mesh_node(root, "BotBroad", sp, mat_street_tree_fol)
			oa.position = Vector3(p.x, 4.7, p.z)

func _spawn_corner_pilasters(root: Node3D, w: float, d: float, base_y: float, h: float, mat: Material, off := Vector3.ZERO) -> void:
	for sx in [-0.5, 0.5]:
		for sz in [-0.5, 0.5]:
			spawn_box(root, off + Vector3(sx * w, base_y + h * 0.5, sz * d), Vector3(0.85, h, 0.85), 0.0, mat)

func _spawn_rooftop_hvac(root: Node3D, w: float, d: float, y: float) -> void:
	spawn_box(root, Vector3(w * 0.20, y + 0.85, d * 0.16), Vector3(2.8, 1.6, 2.2), 0.0, mat_aluminum)
	spawn_box(root, Vector3(-w * 0.22, y + 0.65, -d * 0.18), Vector3(2.2, 1.2, 1.8), 0.0, mat_aluminum)
	var fan := add_mesh_node(root, "ChillerFan", make_cyl(0.82, 0.82, 0.35), mat_granite_dark)
	fan.position = Vector3(w * 0.20, y + 1.72, d * 0.16)

func _spawn_helipad(root: Node3D, pos: Vector3, r: float) -> void:
	var pad := add_mesh_node(root, "HeliPad", make_cyl(r, r + 0.2, 0.42), mat_granite_dark)
	pad.position = pos
	var ring := add_mesh_node(root, "HeliRing", make_cyl(r * 0.84, r * 0.84, 0.46), mat_white_mark)
	ring.position = pos + Vector3(0, 0.01, 0)
	var inner := add_mesh_node(root, "HeliInner", make_cyl(r * 0.72, r * 0.72, 0.48), mat_granite_dark)
	inner.position = pos + Vector3(0, 0.02, 0)
	# Crisp White 'H' Helipad Crossbar
	spawn_box(root, pos + Vector3(-r * 0.26, 0.28, 0), Vector3(r * 0.16, 0.08, r * 0.86), 0.0, mat_white_mark)
	spawn_box(root, pos + Vector3(r * 0.26, 0.28, 0), Vector3(r * 0.16, 0.08, r * 0.86), 0.0, mat_white_mark)
	spawn_box(root, pos + Vector3(0, 0.28, 0), Vector3(r * 0.56, 0.08, r * 0.16), 0.0, mat_white_mark)

static func std_mat(col: Color, rough: float, metal: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = rough
	m.metallic = metal
	return m

static func make_cyl(r_top: float, r_bot: float, h: float) -> CylinderMesh:
	var c := CylinderMesh.new(); c.top_radius = r_top; c.bottom_radius = r_bot; c.height = h; c.radial_segments = 10
	return c

static func make_cone(r: float, h: float) -> CylinderMesh:
	var c := CylinderMesh.new(); c.top_radius = 0.08; c.bottom_radius = r; c.height = h; c.radial_segments = 8
	return c

func add_mesh_node(parent: Node3D, node_name: String, mesh: Mesh, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = mesh
	mi.material_override = mat
	parent.add_child(mi)
	return mi

func spawn_box(parent: Node3D, pos: Vector3, sz: Vector3, yaw: float, mat: Material) -> MeshInstance3D:
	# Shared unit cube scaled by the node (boxes are the most common detail; no per-box mesh upload)
	var mi := add_mesh_node(parent, "Box", unit_box(), mat)
	mi.scale = sz.max(Vector3.ONE * 0.001)
	mi.position = pos
	mi.rotation.y = yaw
	return mi

