class_name TerrainField
extends RefCounted

# Regional terrain: 16.4 km x 16.4 km (269 km^2), shaped like a Korean river basin:
# a main river running north->south that widens into a south-west estuary with tidal flats,
# tributary valleys, mountain ranges to the north/east/north-west, southern hills and a central hill.
# Heights are evaluated analytically once into a 16 m grid (threaded, cached to disk) and every
# runtime lookup interpolates that grid exactly like the rendered terrain triangles.

const WORLD_SIZE: float = 16384.0
const WORLD_CENTER: float = 8192.0
const WATER_LEVEL: float = 16.0
const BRIDGE_CLEARANCE: float = 11.0
const GRID_STEP: float = 16.0
const GRID_N: int = 1025                   # WORLD_SIZE / GRID_STEP + 1
const TERRAIN_VERSION: int = 3             # bump when the analytic shape changes (invalidates cache)
const CACHE_PATH := "user://terrain_cache_v%d.bin"
const BAKED_PATH := "res://data/terrain_v%d.bin"     # regenerate: delete it, run once, copy the user:// cache here

# Map variants: "default" (fictional river basin) or a real-city example map such as "uiwang"
static var map_id: String = "default"
# What the next scene load should start with (map switches reload the scene): "", "uiwang", "new", "demo",
# "tutorial", "scenario:<id>", "load:<slot>"
static var boot_action: String = ""
const MAP_NAMES := {
	"default": "강변 대도시 (하천 유역)",
	"coastal": "해안 항구도시 (만·반도)",
	"basin": "산악 분지도시 (분지형)",
	"plains": "평야 신도시 (신도시형)",
	"custom_hm": "사용자 지형 (높이맵)",
	"uiwang": "의왕시 (실제 도시)",
	"newyork": "뉴욕 맨해튼 (실제 도시)",
	"seoul": "서울 (실제 도시)"
}
const TEMPLATES := [
	{"id": "default", "name": "강변 대도시", "tip": "한강형 대하천과 여의도형 하중도, 북·동 산맥이 어우러진 기본 하천 유역"},
	{"id": "coastal", "name": "해안 항구도시", "tip": "남쪽 넓은 만(해안선)과 반도·항만 평지, 배후 해안 구릉으로 구성된 항구 지형"},
	{"id": "basin", "name": "산악 분지도시", "tip": "사방이 산맥으로 둘러싸인 넓은 중앙 분지와 도심 하천 (열섬·미세먼지 실험에 최적)"},
	{"id": "plains", "name": "평야 신도시", "tip": "광활한 평지와 쌍둥이 하천·중앙 구릉 — 대규모 격자·광역철도 실험에 최적"}
]

static var _grid: PackedFloat32Array = PackedFloat32Array()
static var _rows: Array = []
static var _mutex: Mutex = Mutex.new()
static var _height_tex: ImageTexture

# ---------------------------------------------------------------------------
# Analytic shape (expensive; only used to build the grid and the cosmetic outer ring)
# ---------------------------------------------------------------------------
static func _sstep(t: float) -> float:
	t = clampf(t, 0.0, 1.0)
	return t * t * (3.0 - 2.0 * t)

# Switches the terrain; the caller reloads the scene so meshes are rebuilt from the new grid
static func set_map(id: String) -> void:
	if not MAP_NAMES.has(id) and not RealCities.is_real(id):
		id = "default"
	if id == map_id:
		return
	map_id = id
	_grid = PackedFloat32Array()
	_grid_orig = PackedFloat32Array()
	_height_tex = null

# The fictional river-basin map has a big north-south river; other templates/real cities use bays/streams
static func has_river() -> bool:
	return map_id == "default"

static func is_template(id: String = "") -> bool:
	var k := map_id if id == "" else id
	return k == "default" or k == "coastal" or k == "basin" or k == "plains" or k == "custom_hm"

static func _map_suffix() -> String:
	return "" if map_id == "default" else "_" + map_id

# In-app grayscale heightmap PNG/JPG/WebP importer -> builds a playable 16.4 km terrain grid
static func import_heightmap_png(abs_path: String, min_elev: float = 6.0, max_elev: float = 340.0) -> Dictionary:
	if abs_path.is_empty() or not FileAccess.file_exists(abs_path):
		return {"ok": false, "error": "높이맵 이미지 파일을 찾을 수 없습니다: %s" % abs_path}
	var img := Image.new()
	var err := img.load(abs_path)
	if err != OK or img.is_empty():
		return {"ok": false, "error": "이미지 로드 실패 (%s)" % error_string(err)}
	var iw := img.get_width()
	var ih := img.get_height()
	if iw < 8 or ih < 8:
		return {"ok": false, "error": "이미지 해상도가 너무 작습니다 (최소 8x8)"}
	var g := PackedFloat32Array()
	g.resize(GRID_N * GRID_N)
	var span := maxf(20.0, max_elev - min_elev)
	var lo := INF; var hi := -INF
	for r in range(GRID_N):
		var v := float(r) / float(GRID_N - 1) * float(ih - 1)
		var y0 := clampi(int(floor(v)), 0, ih - 1)
		var y1 := mini(y0 + 1, ih - 1)
		var fy := v - float(y0)
		for c in range(GRID_N):
			var u := float(c) / float(GRID_N - 1) * float(iw - 1)
			var x0 := clampi(int(floor(u)), 0, iw - 1)
			var x1 := mini(x0 + 1, iw - 1)
			var fx := u - float(x0)
			var h00 := img.get_pixel(x0, y0).get_luminance()
			var h10 := img.get_pixel(x1, y0).get_luminance()
			var h01 := img.get_pixel(x0, y1).get_luminance()
			var h11 := img.get_pixel(x1, y1).get_luminance()
			var lum := lerpf(lerpf(h00, h10, fx), lerpf(h01, h11, fx), fy)
			var elev := maxf(3.0, min_elev + lum * span)
			g[r * GRID_N + c] = elev
			if elev < lo: lo = elev
			if elev > hi: hi = elev
	map_id = "custom_hm"
	_grid = g
	_grid_orig = PackedFloat32Array()
	_height_tex = null
	tex_dirty = true
	var path := (CACHE_PATH % TERRAIN_VERSION).replace(".bin", "_custom_hm.bin")
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f != null:
		f.store_buffer(_grid.to_byte_array())
		f.close()
	return {"ok": true, "path": abs_path, "size": "%dx%d" % [iw, ih], "min_h": snappedf(lo, 0.1), "max_h": snappedf(hi, 0.1)}

static func river_center_x(world_z: float) -> float:
	var dz: float = world_z - WORLD_CENTER
	var x := WORLD_CENTER + sin(dz * 0.0019) * 210.0 + cos(dz * 0.0044) * 42.0 + sin(dz * 0.0095) * 16.0
	# downstream the river swings south-west towards the estuary
	var t := clampf((dz - 2600.0) / 4200.0, 0.0, 1.0)
	x -= (dz - 2600.0) * 1.15 * t * t * (3.0 - 2.0 * t) if dz > 2600.0 else 0.0
	return x

static func river_half_width(world_z: float) -> float:
	var dz: float = world_z - WORLD_CENTER
	var bay := clampf((dz - 802.0) / 1000.0, 0.0, 1.0)
	var est := _sstep((dz - 3400.0) / 3200.0)
	return 46.0 + bay * bay * 280.0 + est * 260.0

static func _ridged(x0: float, z0: float) -> float:
	# domain-warped ridges so ranges meander instead of forming parallel waves
	var x := x0 + sin(z0 * 0.00083 + 1.3) * 520.0 + sin(z0 * 0.0031) * 140.0
	var z := z0 + cos(x0 * 0.00071 - 0.4) * 560.0 + cos(x0 * 0.0027 + 2.0) * 150.0
	var r := 0.0
	r += pow(1.0 - absf(sin(x * 0.0021 + cos(z * 0.0017) * 1.7)), 2.0) * 1.0
	r += pow(1.0 - absf(cos(z * 0.0039 - x * 0.0026 + 1.3)), 2.0) * 0.55
	r += pow(1.0 - absf(sin(x * 0.0083 + z * 0.0061 + 0.7)), 2.0) * 0.28
	r += (sin(x * 0.019 + z * 0.015) * 0.5 + 0.5) * 0.12
	return r / 1.95

static func _coastal_height(world_x: float, world_z: float) -> float:
	var dx := world_x - WORLD_CENTER
	var dz := world_z - WORLD_CENTER
	var h := 23.0 + sin(dx * 0.0022) * 2.4 + cos(dz * 0.0025) * 2.2
	# Northern & western coastal mountains framing the harbor
	var m_n := _sstep((-dz - 1700.0) / 2100.0)
	var m_w := _sstep((-dx - 2900.0) / 2000.0) * 0.85
	var m := maxf(m_n, m_w)
	if m > 0.0:
		h += m * (42.0 + _ridged(world_x, world_z) * 380.0)
	# Sweeping southern harbor bay with a central port peninsula
	var coast_z := 980.0 + sin(dx * 0.0011) * 460.0 + cos(dx * 0.0029) * 170.0
	var pen := _sstep(1.0 - absf(dx - 350.0) / 1100.0) * 520.0
	coast_z += pen
	var sea_t := _sstep((dz - coast_z) / 560.0)
	h = lerpf(h, 4.5, sea_t)
	# Harbor river flowing from north-east into the bay
	var rx := 1050.0 + sin(dz * 0.0016) * 240.0
	if dz < coast_z + 300.0:
		h = _carve_valley(h, absf(dx - rx), 42.0, 480.0, 7.5)
	return maxf(3.0, h)

static func _basin_height(world_x: float, world_z: float) -> float:
	var dx := world_x - WORLD_CENTER
	var dz := world_z - WORLD_CENTER
	var dc := Vector2(dx, dz).length()
	var h := 25.0 + sin(dx * 0.0021 + 0.4) * 2.6 + cos(dz * 0.0023 - 0.5) * 2.4
	# Dramatic 360-degree enclosing mountain ring outside 2.2 km radius
	var ring := _sstep((dc - 2100.0) / 2200.0)
	if ring > 0.0:
		h += ring * (55.0 + _ridged(world_x + 700.0, world_z - 500.0) * 460.0)
	# Meandering basin river crossing east-to-west through the central valley
	var rz := sin(dx * 0.0014) * 320.0 + cos(dx * 0.0038) * 65.0
	h = _carve_valley(h, absf(dz - rz), 36.0, 520.0, 8.5)
	# Scenic reservoir lake in the north-east foot of the basin
	h = _lake(h, dx - 1450.0, dz + 1350.0, 290.0, 0.85, 1.15, 8.0)
	return maxf(3.0, h)

static func _plains_height(world_x: float, world_z: float) -> float:
	var dx := world_x - WORLD_CENTER
	var dz := world_z - WORLD_CENTER
	var dc := Vector2(dx, dz).length()
	# Wide, flat, mega-city-ready gentle plains
	var h := 24.5 + sin(dx * 0.0016) * 2.0 + cos(dz * 0.0018) * 1.8 + sin((dx + dz) * 0.0032) * 0.9
	# Distant subtle horizon hills only beyond 4.8 km
	var rim := _sstep((dc - 4800.0) / 2400.0)
	if rim > 0.0:
		h += rim * (28.0 + _ridged(world_x, world_z) * 140.0)
	# Twin clean urban streams (east & west) + central park lake
	var rx1 := -1350.0 + sin(dz * 0.0012) * 180.0
	var rx2 := 1550.0 + cos(dz * 0.0014) * 200.0
	h = _carve_valley(h, absf(dx - rx1), 30.0, 320.0, 9.0)
	h = _carve_valley(h, absf(dx - rx2), 30.0, 320.0, 9.0)
	h = _lake(h, dx - 180.0, dz + 480.0, 190.0, 0.9, 1.1, 8.5)
	return maxf(3.0, h)

static func analytic_height(world_x: float, world_z: float) -> float:
	if RealCities.is_real(map_id):
		return RealCities.height(world_x, world_z)
	if map_id == "coastal":
		return _coastal_height(world_x, world_z)
	if map_id == "basin":
		return _basin_height(world_x, world_z)
	if map_id == "plains":
		return _plains_height(world_x, world_z)
	var dx: float = world_x - WORLD_CENTER
	var dz: float = world_z - WORLD_CENTER
	# Core undulation evaluated in the original 4 km map coordinates so the downtown sits as before
	var ox: float = dx + 2048.0
	var oz: float = dz + 2048.0
	var h: float = 24.0 + sin(ox * 0.0024 + 0.5) * 3.8 + cos(oz * 0.0027 - 0.3) * 3.5 \
		+ sin((ox - oz) * 0.0055) * 2.0 + cos((ox + oz) * 0.011) * 0.8

	var dc := Vector2(dx, dz).length()
	# Regional plains sit a little higher so stray hollows do not flood into ponds
	h += 4.5 * _sstep((dc - 1200.0) / 900.0)
	# Rolling foothills beyond the core, growing into regional hill country
	var fh := _sstep((dc - 680.0) / 920.0)
	h += fh * (sin(ox * 0.0048 + 1.1) * cos(oz * 0.0044 - 0.6) * 16.0 + absf(sin(ox * 0.0082 + oz * 0.0061)) * 10.0)
	var reg := _sstep((dc - 2200.0) / 2600.0)
	h += reg * ((sin(world_x * 0.0011 + 0.4) * cos(world_z * 0.0013 - 1.1) * 0.5 + 0.5) * 70.0 + absf(sin(world_x * 0.0031 - world_z * 0.0027)) * 22.0)

	# Mountain ranges (north, east, north-west) and southern hills
	var m_n := _sstep((-dz - 2400.0) / 2000.0)
	var m_e := _sstep((dx - 3600.0) / 2000.0) * 0.9
	var m_nw := _sstep(1.0 - Vector2(dx + 4600.0, dz + 2600.0).length() / 2400.0) * 0.85
	var m_s := _sstep(1.0 - Vector2(dx + 1700.0, dz - 3400.0).length() / 1800.0) * 0.62
	var m := maxf(maxf(m_n, m_e), maxf(m_nw, m_s))
	if m > 0.0:
		h += m * (50.0 + _ridged(world_x, world_z) * 560.0)

	# Central hill (park mountain inside the city)
	var ch := _sstep(1.0 - Vector2(dx - 420.0, dz + 1350.0).length() / 520.0)
	h += ch * ch * 150.0

	# Tributary valleys & streams --------------------------------------------
	# West stream: flows south from the north-west mountains to the estuary
	if dz < 5200.0:
		var xs := WORLD_CENTER - 2700.0 + sin(dz * 0.0013) * 380.0 + sin(dz * 0.004) * 90.0
		var ds := absf(world_x - xs)
		h = _carve_valley(h, ds, 26.0, 520.0, 9.0)
	# East stream: flows west out of the eastern mountains and joins the main river
	var rc_j := river_center_x(WORLD_CENTER + 1900.0)
	if world_x > rc_j:
		var zt := WORLD_CENTER + 1900.0 - (world_x - rc_j) * 0.30 + sin(world_x * 0.0017) * 180.0
		var dt := absf(world_z - zt) * 0.96
		h = _carve_valley(h, dt, 28.0, 560.0, 9.0)

	# Main river: broad valley floor, banks and riverbed ---------------------
	var r_cx := river_center_x(world_z)
	var slope := (river_center_x(world_z + 8.0) - river_center_x(world_z - 8.0)) / 16.0
	var r_half := river_half_width(world_z)
	var dist_r := absf(world_x - r_cx) / sqrt(1.0 + slope * slope)
	var vf := _sstep((dist_r - r_half - 120.0) / 1100.0)
	if h > 26.0:
		h = lerpf(26.0 + (h - 26.0) * 0.15, h, vf)
	var bank_t := clampf((dist_r - r_half * 0.62) / (r_half * 0.78), 0.0, 1.0)
	var bed_y := 6.5 + sin(world_z * 0.025) * 0.8
	h = lerpf(bed_y, h, _sstep(bank_t))
	# River island (Yeouido-like) in the wide lower river
	var isl := Vector2((world_x - r_cx) / 210.0, (dz - 2700.0) / 650.0).length()
	if isl < 1.0:
		h = maxf(h, lerpf(15.0, 19.5, _sstep((1.0 - isl) * 3.0)))

	# Lakes: two lowland lakes from the original map + a northern reservoir
	h = _lake(h, world_x - (WORLD_CENTER + 872.0), world_z - (WORLD_CENTER - 528.0), 220.0, 0.82, 1.12, 8.0)
	h = _lake(h, world_x - (WORLD_CENTER - 908.0), world_z - (WORLD_CENTER - 588.0), 150.0, 0.90, 1.08, 8.5)
	h = _lake(h, world_x - (WORLD_CENTER + 1300.0), world_z - (WORLD_CENTER - 5300.0), 420.0, 0.7, 1.3, 10.0)

	# South-west coast with tidal flats
	var u := (dz - dx) * 0.7071
	var v := (dz + dx) * 0.7071
	var coast := 7100.0 + sin(v * 0.0011) * 520.0 + sin(v * 0.0041 + 1.2) * 160.0
	if u > coast - 900.0:
		var flat_t := _sstep((u - (coast - 900.0)) / 700.0)
		h = lerpf(h, minf(h, 17.2 + sin(v * 0.01) * 0.4), flat_t)       # mudflats just above water
		var sea_t := _sstep((u - coast) / 450.0)
		h = lerpf(h, 4.0, sea_t)
	return maxf(3.0, h)

static func _carve_valley(h: float, d: float, half_w: float, valley_w: float, bed: float) -> float:
	var vf := _sstep((d - half_w - 40.0) / valley_w)
	if h > 24.0:
		h = lerpf(24.0 + (h - 24.0) * 0.12, h, vf)
	var bank := _sstep((d - half_w * 0.6) / (half_w * 0.9))
	return lerpf(bed, h, bank)

static func _lake(h: float, lx: float, lz: float, r: float, sx: float, sz: float, bed: float) -> float:
	var ld := Vector2(lx * sx, lz * sz).length()
	var rr := r + sin(atan2(lz, lx) * 3.0) * r * 0.18
	var lt := clampf((ld - rr * 0.55) / (rr * 0.72), 0.0, 1.0)
	return lerpf(bed, h, _sstep(lt))

# ---------------------------------------------------------------------------
# Height grid (threaded build + disk cache)
# ---------------------------------------------------------------------------
static func is_ready() -> bool:
	return _grid.size() == GRID_N * GRID_N

static func ensure_grid() -> void:
	if is_ready():
		return
	# 1) pre-baked grid shipped with the game, 2) local cache, 3) build on worker threads
	var baked := (BAKED_PATH % TERRAIN_VERSION).replace(".bin", _map_suffix() + ".bin")
	if FileAccess.file_exists(baked):
		var bf := FileAccess.open(baked, FileAccess.READ)
		if bf != null:
			var bb := bf.get_buffer(GRID_N * GRID_N * 4)
			bf.close()
			if bb.size() == GRID_N * GRID_N * 4:
				_grid = bb.to_float32_array()
				return
	var path := (CACHE_PATH % TERRAIN_VERSION).replace(".bin", _map_suffix() + ".bin")
	if FileAccess.file_exists(path):
		var f := FileAccess.open(path, FileAccess.READ)
		if f != null:
			var bytes := f.get_buffer(GRID_N * GRID_N * 4)
			f.close()
			if bytes.size() == GRID_N * GRID_N * 4:
				_grid = bytes.to_float32_array()
				return
	_rows.clear()
	_rows.resize(GRID_N)
	analytic_height(WORLD_CENTER, WORLD_CENTER)
	var tid := WorkerThreadPool.add_group_task(_build_row, GRID_N, -1, true, "terrain grid")
	WorkerThreadPool.wait_for_group_task_completion(tid)
	var g := PackedFloat32Array()
	g.resize(GRID_N * GRID_N)
	for r in range(GRID_N):
		var row: PackedFloat32Array = _rows[r]
		for c in range(GRID_N):
			g[r * GRID_N + c] = row[c]
	_rows.clear()
	_grid = g
	var w := FileAccess.open(path, FileAccess.WRITE)
	if w != null:
		w.store_buffer(_grid.to_byte_array())
		w.close()

static func _build_row(r: int) -> void:
	var row := PackedFloat32Array()
	row.resize(GRID_N)
	var z := float(r) * GRID_STEP
	for c in range(GRID_N):
		row[c] = analytic_height(float(c) * GRID_STEP, z)
	_mutex.lock()
	_rows[r] = row
	_mutex.unlock()

# ---------------------------------------------------------------------------
# Site levelling: big lots (apartment complexes) get a flat pad with graded edges. Edits live on top of the
# map's grid and are re-applied from the buildings when a city loads; reset_edits() restores the map.
static var _grid_orig := PackedFloat32Array()
static var tex_dirty := false

# keep(x, z) -> true leaves that grid point alone (ground under existing roads)
static func level_rect(center: Vector3, yaw: float, w: float, d: float, target: float, margin: float = 24.0, keep: Callable = Callable()) -> void:
	ensure_grid()
	if _grid_orig.is_empty():
		_grid_orig = _grid.duplicate()
	var r := Vector2(w, d).length() * 0.5 + margin
	var gx0 := clampi(int(floor((center.x - r) / GRID_STEP)), 0, GRID_N - 1)
	var gx1 := clampi(int(ceil((center.x + r) / GRID_STEP)), 0, GRID_N - 1)
	var gz0 := clampi(int(floor((center.z - r) / GRID_STEP)), 0, GRID_N - 1)
	var gz1 := clampi(int(ceil((center.z + r) / GRID_STEP)), 0, GRID_N - 1)
	var cs := cos(-yaw)
	var sn := sin(-yaw)
	for gz in range(gz0, gz1 + 1):
		for gx in range(gx0, gx1 + 1):
			var dx := float(gx) * GRID_STEP - center.x
			var dz := float(gz) * GRID_STEP - center.z
			var lx := absf(dx * cs + dz * sn) - (w * 0.5 + GRID_STEP * 0.75)
			var lz := absf(-dx * sn + dz * cs) - (d * 0.5 + GRID_STEP * 0.75)
			var out := Vector2(maxf(lx, 0.0), maxf(lz, 0.0)).length()
			if out >= margin:
				continue
			var i := gz * GRID_N + gx
			if _grid[i] < WATER_LEVEL:
				continue
			if out > 0.0 and keep.is_valid() and keep.call(float(gx) * GRID_STEP, float(gz) * GRID_STEP):
				continue
			var t := _sstep(out / margin)
			_grid[i] = lerpf(target, _grid[i], t)
	tex_dirty = true

static func reset_edits() -> void:
	if _grid_orig.size() == _grid.size() and not _grid_orig.is_empty():
		_grid = _grid_orig.duplicate()
		tex_dirty = true
	_grid_orig = PackedFloat32Array()

# Interactive terraforming brush: mode in {"raise", "lower", "flatten", "smooth"}
# keep(x, z) -> true protects grid vertices beneath existing roads/buildings
static func sculpt(center: Vector3, radius: float, mode: String, strength: float, target_h: float = 0.0, keep: Callable = Callable()) -> int:
	ensure_grid()
	if _grid_orig.is_empty():
		_grid_orig = _grid.duplicate()
	var r := maxf(radius, GRID_STEP)
	var gx0 := clampi(int(floor((center.x - r) / GRID_STEP)), 1, GRID_N - 2)
	var gx1 := clampi(int(ceil((center.x + r) / GRID_STEP)), 1, GRID_N - 2)
	var gz0 := clampi(int(floor((center.z - r) / GRID_STEP)), 1, GRID_N - 2)
	var gz1 := clampi(int(ceil((center.z + r) / GRID_STEP)), 1, GRID_N - 2)
	var snap: Dictionary = {}
	if mode == "smooth":
		for gz in range(gz0 - 1, gz1 + 2):
			for gx in range(gx0 - 1, gx1 + 2):
				var idx := gz * GRID_N + gx
				snap[idx] = _grid[idx]
	var changed := 0
	var th := clampf(target_h, WATER_LEVEL - 10.0, 260.0)
	for gz in range(gz0, gz1 + 1):
		var wz := float(gz) * GRID_STEP
		for gx in range(gx0, gx1 + 1):
			var wx := float(gx) * GRID_STEP
			var d := Vector2(wx - center.x, wz - center.z).length()
			if d >= r:
				continue
			if keep.is_valid() and keep.call(wx, wz):
				continue
			var w := 1.0 - _sstep(d / r)
			if w <= 0.001:
				continue
			var i := gz * GRID_N + gx
			var h := _grid[i]
			var nh := h
			match mode:
				"raise":
					nh = clampf(h + strength * w, WATER_LEVEL - 12.0, 280.0)
				"lower":
					nh = clampf(h - strength * w, WATER_LEVEL - 12.0, 280.0)
				"flatten":
					nh = lerpf(h, th, clampf(w * strength, 0.0, 1.0))
				"smooth":
					var sum := float(snap[i]) * 2.0 + float(snap[i - 1]) + float(snap[i + 1]) + float(snap[i - GRID_N]) + float(snap[i + GRID_N]) \
						+ 0.5 * (float(snap[i - GRID_N - 1]) + float(snap[i - GRID_N + 1]) + float(snap[i + GRID_N - 1]) + float(snap[i + GRID_N + 1]))
					nh = lerpf(h, sum / 8.0, clampf(w * strength, 0.0, 1.0))
			if absf(nh - h) > 0.01:
				_grid[i] = nh
				changed += 1
	if changed > 0:
		tex_dirty = true
	return changed

# Grades land behind a waterfront quay to deck_h and dredges the water edge cleanly
static func grade_quay(a: Vector3, b: Vector3, deck_h: float, water_side: float) -> void:
	ensure_grid()
	if _grid_orig.is_empty():
		_grid_orig = _grid.duplicate()
	var ab := Vector2(b.x - a.x, b.z - a.z)
	var L := ab.length()
	if L < 4.0:
		return
	var dir := ab / L
	var rgt := Vector2(-dir.y, dir.x)   # +1 = right of a->b
	var min_x := minf(a.x, b.x) - 28.0
	var max_x := maxf(a.x, b.x) + 28.0
	var min_z := minf(a.z, b.z) - 28.0
	var max_z := maxf(a.z, b.z) + 28.0
	var gx0 := clampi(int(floor(min_x / GRID_STEP)), 1, GRID_N - 2)
	var gx1 := clampi(int(ceil(max_x / GRID_STEP)), 1, GRID_N - 2)
	var gz0 := clampi(int(floor(min_z / GRID_STEP)), 1, GRID_N - 2)
	var gz1 := clampi(int(ceil(max_z / GRID_STEP)), 1, GRID_N - 2)
	for gz in range(gz0, gz1 + 1):
		var wz := float(gz) * GRID_STEP
		for gx in range(gx0, gx1 + 1):
			var wx := float(gx) * GRID_STEP
			var rel := Vector2(wx - a.x, wz - a.z)
			var along := rel.dot(dir)
			if along < -12.0 or along > L + 12.0:
				continue
			var lat := rel.dot(rgt) * water_side   # >0 = water side, <0 = land side
			var i := gz * GRID_N + gx
			var along_w := 1.0 - _sstep(maxf(0.0, maxf(-along, along - L)) / 12.0)
			if lat < 0.0 and lat > -26.0:
				var lw := (1.0 - _sstep(absf(lat) / 26.0)) * along_w
				_grid[i] = lerpf(_grid[i], maxf(_grid[i], deck_h - 0.15), lw)
			elif lat >= 0.0 and lat < 18.0:
				var ww := (1.0 - _sstep(lat / 18.0)) * along_w
				_grid[i] = lerpf(_grid[i], minf(_grid[i], WATER_LEVEL - 2.2), ww)
	tex_dirty = true

# Sparse export/import of player terraforming heightmap edits relative to _grid_orig
static func export_edits() -> Array:
	if _grid_orig.is_empty() or _grid_orig.size() != _grid.size():
		return []
	var out: Array = []
	for i in range(_grid.size()):
		if absf(_grid[i] - _grid_orig[i]) > 0.08:
			out.append([i, snappedf(_grid[i], 0.05)])
	return out

static func apply_edits(edits: Array) -> void:
	if edits.is_empty():
		return
	ensure_grid()
	if _grid_orig.is_empty():
		_grid_orig = _grid.duplicate()
	var n := _grid.size()
	for e in edits:
		if e is Array and e.size() >= 2:
			var idx := int(e[0])
			if idx >= 0 and idx < n:
				_grid[idx] = float(e[1])
	tex_dirty = true

# Uploads the edited grid to the terrain shader's height texture (call once per frame at most)
static func refresh_texture() -> void:
	tex_dirty = false
	if _height_tex != null:
		_height_tex.update(Image.create_from_data(GRID_N, GRID_N, false, Image.FORMAT_RF, _grid.to_byte_array()))

static func height_texture() -> ImageTexture:
	ensure_grid()
	if _height_tex == null:
		var img := Image.create_from_data(GRID_N, GRID_N, false, Image.FORMAT_RF, _grid.to_byte_array())
		_height_tex = ImageTexture.create_from_image(img)
	return _height_tex

static func grid_height(gx: int, gz: int) -> float:
	gx = clampi(gx, 0, GRID_N - 1)
	gz = clampi(gz, 0, GRID_N - 1)
	return _grid[gz * GRID_N + gx]

# Exact interpolation over the same triangle split as the rendered LOD0 mesh
static func sample_height(world_x: float, world_z: float) -> float:
	if not is_ready():
		ensure_grid()
	var fx := clampf(world_x / GRID_STEP, 0.0, float(GRID_N - 1) - 0.0001)
	var fz := clampf(world_z / GRID_STEP, 0.0, float(GRID_N - 1) - 0.0001)
	var gx := int(fx)
	var gz := int(fz)
	var tx := fx - float(gx)
	var tz := fz - float(gz)
	var i := gz * GRID_N + gx
	var h00 := _grid[i]
	var h10 := _grid[i + 1]
	var h01 := _grid[i + GRID_N]
	var h11 := _grid[i + GRID_N + 1]
	if tx + tz <= 1.0:
		return h00 + (h10 - h00) * tx + (h01 - h00) * tz
	return h11 + (h01 - h11) * (1.0 - tx) + (h10 - h11) * (1.0 - tz)

static func sample_normal(world_x: float, world_z: float) -> Vector3:
	var eps: float = 8.0
	var hl: float = sample_height(world_x - eps, world_z)
	var hr: float = sample_height(world_x + eps, world_z)
	var hd: float = sample_height(world_x, world_z - eps)
	var hu: float = sample_height(world_x, world_z + eps)
	return Vector3(hl - hr, 2.0 * eps, hd - hu).normalized()

static func is_water(world_x: float, world_z: float) -> bool:
	return sample_height(world_x, world_z) < WATER_LEVEL - 0.15

static func in_world(x: float, z: float) -> bool:
	return x >= 0.0 and z >= 0.0 and x <= WORLD_SIZE and z <= WORLD_SIZE

# Heightfield ray-march (replaces a physics trimesh). Returns {"hit", "pos"}.
static func raycast(from: Vector3, dir: Vector3, max_dist: float = 40000.0) -> Dictionary:
	if dir.length_squared() < 1e-8:
		return {"hit": false}
	dir = dir.normalized()
	var t := 0.0
	var prev_t := 0.0
	var prev_above := true
	var steps := 0
	while t < max_dist and steps < 2000:
		steps += 1
		var p := from + dir * t
		if p.y < -50.0:
			break
		var ground := maxf(sample_height(p.x, p.z), WATER_LEVEL) if in_world(p.x, p.z) else WATER_LEVEL - 0.2
		var above := p.y - ground
		if above <= 0.0:
			# refine between prev_t and t
			var a := prev_t
			var b := t
			for _k in range(18):
				var m := (a + b) * 0.5
				var pm := from + dir * m
				var gm := maxf(sample_height(pm.x, pm.z), WATER_LEVEL) if in_world(pm.x, pm.z) else WATER_LEVEL - 0.2
				if pm.y - gm > 0.0:
					a = m
				else:
					b = m
			var hp := from + dir * b
			return {"hit": in_world(hp.x, hp.z), "pos": hp}
		prev_t = t
		t += clampf(above * 0.45, 2.0, 160.0)
	return {"hit": false}

# ---------------------------------------------------------------------------
# Meshes
# ---------------------------------------------------------------------------
# Flat chunk grid (x/z only) displaced on the GPU from the height texture; border vertices with y = -1 form skirts
static func build_chunk_grid(chunk_size: float, step: float) -> ArrayMesh:
	var n := int(chunk_size / step) + 1
	var verts := PackedVector3Array()
	var idx := PackedInt32Array()
	var half := chunk_size * 0.5
	for gz in range(n):
		for gx in range(n):
			verts.append(Vector3(float(gx) * step - half, 0.0, float(gz) * step - half))
	for gz in range(n - 1):
		for gx in range(n - 1):
			var i00 := gz * n + gx
			var i10 := i00 + 1
			var i01 := i00 + n
			var i11 := i01 + 1
			idx.append_array([i00, i10, i01, i10, i11, i01])
	# skirts
	var edges := [[], [], [], []]
	for k in range(n):
		edges[0].append(k)                    # z = min
		edges[1].append((n - 1) * n + k)      # z = max
		edges[2].append(k * n)                # x = min
		edges[3].append(k * n + n - 1)        # x = max
	for e in range(4):
		var list: Array = edges[e]
		var base := verts.size()
		for vi in list:
			var v: Vector3 = verts[vi]
			verts.append(Vector3(v.x, -1.0, v.z))
		for k in range(list.size() - 1):
			var a: int = list[k]
			var b: int = list[k + 1]
			var a2 := base + k
			var b2 := base + k + 1
			idx.append_array([a, a2, b, b, a2, b2])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	var nrm := PackedVector3Array()
	nrm.resize(verts.size())
	nrm.fill(Vector3.UP)
	arrays[Mesh.ARRAY_NORMAL] = nrm
	arrays[Mesh.ARRAY_INDEX] = idx
	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return am

static func chunk_height_range(cx0: float, cz0: float, size: float) -> Vector2:
	var lo := INF
	var hi := -INF
	var g0x := int(cx0 / GRID_STEP)
	var g0z := int(cz0 / GRID_STEP)
	var n := int(size / GRID_STEP)
	for gz in range(g0z, g0z + n + 1, 2):
		for gx in range(g0x, g0x + n + 1, 2):
			var hh := grid_height(gx, gz)
			lo = minf(lo, hh)
			hi = maxf(hi, hh)
	return Vector2(lo, hi)

# Low-poly cosmetic terrain ring outside the playable map (no gameplay), analytic heights
static func build_outer_ring(step: float = 256.0, extent: float = 16384.0) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var lo := -extent
	var hi := WORLD_SIZE + extent
	var n := int((hi - lo) / step)
	var hgt := PackedFloat32Array()
	hgt.resize((n + 1) * (n + 1))
	for gz in range(n + 1):
		for gx in range(n + 1):
			var x := lo + float(gx) * step
			var z := lo + float(gz) * step
			var hh := analytic_height(x, z)
			# beyond the map the land keeps rising into distant ranges, except the open sea in the south-west
			var outside := maxf(maxf(-x, x - WORLD_SIZE), maxf(-z, z - WORLD_SIZE))
			if outside > 0.0 and hh > WATER_LEVEL + 2.0:
				hh += _sstep(outside / 6000.0) * 160.0
			hgt[gz * (n + 1) + gx] = hh - (0.6 if outside <= 0.0 else 0.0)
	for gz in range(n):
		for gx in range(n):
			var x0 := lo + float(gx) * step
			var z0 := lo + float(gz) * step
			if x0 >= 0.0 and z0 >= 0.0 and x0 + step <= WORLD_SIZE and z0 + step <= WORLD_SIZE:
				continue
			var p := [Vector3(x0, hgt[gz * (n + 1) + gx], z0), Vector3(x0 + step, hgt[gz * (n + 1) + gx + 1], z0),
				Vector3(x0, hgt[(gz + 1) * (n + 1) + gx], z0 + step), Vector3(x0 + step, hgt[(gz + 1) * (n + 1) + gx + 1], z0 + step)]
			for v in [p[0], p[1], p[2], p[1], p[3], p[2]]:
				st.add_vertex(v)
	st.generate_normals()
	return st.commit()

# Water surface from the grid: 32 m cells in open water, subdivided to 16 m along shorelines.
# Vertex colour R = normalised depth.
static func _wd(gx: int, gz: int) -> float:
	return clampf((_wet_level - grid_height(gx, gz)) / 9.0, 0.0, 1.0)

static func _water_quad(st: SurfaceTool, gx: int, gz: int, span: int) -> void:
	var d := [_wd(gx, gz), _wd(gx + span, gz), _wd(gx, gz + span), _wd(gx + span, gz + span)]
	if d[0] <= 0.001 and d[1] <= 0.001 and d[2] <= 0.001 and d[3] <= 0.001:
		return
	var x0 := float(gx) * GRID_STEP
	var z0 := float(gz) * GRID_STEP
	var s := float(span) * GRID_STEP
	var v := [Vector3(x0, WATER_LEVEL, z0), Vector3(x0 + s, WATER_LEVEL, z0), Vector3(x0, WATER_LEVEL, z0 + s), Vector3(x0 + s, WATER_LEVEL, z0 + s)]
	for k in [0, 1, 2, 1, 3, 2]:
		st.set_normal(Vector3.UP)
		st.set_color(Color(d[k], 0, 0, 1))
		st.add_vertex(v[k])

static var _wet_level: float = WATER_LEVEL

# extra > 0 builds the flood-plain layer: every cell lower than WATER_LEVEL + extra (shown when the river rises)
static func build_water_mesh(step_cells: int = 2, extra: float = 0.0) -> ArrayMesh:
	ensure_grid()
	_wet_level = WATER_LEVEL + extra
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n := (GRID_N - 1) / step_cells
	for gz in range(n):
		for gx in range(n):
			var bx := gx * step_cells
			var bz := gz * step_cells
			var wet := 0
			for oz in range(step_cells + 1):
				for ox in range(step_cells + 1):
					if grid_height(bx + ox, bz + oz) < _wet_level:
						wet += 1
			if wet == 0:
				continue
			if wet == (step_cells + 1) * (step_cells + 1):
				_water_quad(st, bx, bz, step_cells)
			else:
				for oz in range(step_cells):
					for ox in range(step_cells):
						_water_quad(st, bx + ox, bz + oz, 1)
	_wet_level = WATER_LEVEL
	return st.commit()
