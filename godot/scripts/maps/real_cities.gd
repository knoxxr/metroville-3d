class_name RealCities
extends RefCounted

# Real-city maps — the city-simulator side of the game: real terrain (elevation data) and the real urban
# structure (OpenStreetMap) of an actual place, built into a playable, simulated city.
#
# Each map has: data/terrain_v3_<id>.bin (tools/geo/real_terrain.py), data/maps/<id>_geo.json (peaks, lakes,
# streams, labels) and data/maps/<id>_osm.json (tools/geo/real_osm.py), plus a builder script that turns the
# data into the city (roads, zoning, buildings, services, districts). Local coordinates: metres from the map's
# origin, x = east, y = north; world = (8192 + x, 8192 - y).

const LIST := {
	"uiwang": {"name": "의왕시", "menu": "의왕시 (실제 도시 · 경기도)", "hidden": true,
		"tip": "경기도 의왕시 — 실측 지형과 OpenStreetMap의 실제 도로·아파트 단지·행정동으로 재현\n모락산·백운산·청계산, 백운호수·왕송호수, 의왕역·의왕ICD·철도박물관",
		"view": [600, 600, 200, 48, 5200],
		# 국도 that are urban expressways (no frontage); all other trunk roads are arterials
		"grade_separated": ["봉담과천로", "수원북부순환로"]},
	"seoul": {"name": "서울", "menu": "서울 (실제 도시 · 도심~강남)", "hidden": true,
		"tip": "서울 중심부 16 km — 실측 지형과 OpenStreetMap의 실제 도로·아파트 단지·자치구·지하철, 실제 높이의 고층 빌딩\n광화문·종로·여의도·용산·강남, 한강·남산·북악산",
		"view": [-500, 0, 200, 46, 7800],
		"grade_separated": ["강변북로", "올림픽대로", "내부순환로", "동부간선도로", "서부간선도로", "북부간선도로", "강남순환로", "경부고속도로"],
		"garbage_plant": "transfer_station"},
	"newyork": {"name": "뉴욕 맨해튼", "menu": "뉴욕 맨해튼 (실제 도시 · 미국)", "hidden": true,
		"tip": "미국 뉴욕 맨해튼 — 실측 지형과 OpenStreetMap의 실제 격자 도로·공원·지하철, 실제 높이의 마천루\n센트럴파크·미드타운·월스트리트, 허드슨강·이스트강",
		"view": [-300, -1500, 205, 42, 6200],
		"style": "us",
		"garbage_plant": "transfer_station",
		"grade_separated": ["FDR Drive", "Harlem River Drive", "Henry Hudson Parkway", "Franklin D. Roosevelt East River Drive",
			"Joe DiMaggio Highway"]},
}

static var _custom_cache: Dictionary = {}
static var _custom_loaded := false

static func all_cities() -> Dictionary:
	if not _custom_loaded:
		_custom_loaded = true
		var cp := "res://data/maps/custom_cities.json"
		if FileAccess.file_exists(cp):
			var parsed = JSON.parse_string(FileAccess.get_file_as_string(cp))
			if parsed is Dictionary:
				_custom_cache = parsed
	var out := LIST.duplicate()
	for k in _custom_cache.keys():
		if not out.has(k) and _custom_cache[k] is Dictionary:
			out[k] = _custom_cache[k]
	return out

static func menu_cities() -> Dictionary:
	var out := {}
	var all := all_cities()
	for k in all.keys():
		var rc: Dictionary = all[k]
		if not bool(rc.get("hidden", false)):
			out[k] = rc
	return out

static func is_real(id: String = "") -> bool:
	return all_cities().has(TerrainField.map_id if id == "" else id)

static func cfg() -> Dictionary:
	return all_cities().get(TerrainField.map_id, {})

# The city as built from the map data, saved once (tools/bake_real_cities.gd) so a big city opens in a fraction of
# the build time. Missing or unreadable → the city is built from the data.
static func baked_path(id: String = "") -> String:
	return "res://data/maps/%s_city%s" % [TerrainField.map_id if id == "" else id, SaveSystem.EXT]

static var build_fresh := false     # the bake tool and tests build from the data

static func _apply_map_calibration(sim: CitySimulation) -> void:
	var cal_path := "res://data/maps/%s_calibration.json" % TerrainField.map_id
	if not FileAccess.file_exists(cal_path):
		return
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(cal_path))
	if parsed is Dictionary:
		SimLab.apply_calibration(sim, parsed)

# Builds the current map's city (or loads its baked snapshot)
static func build(sim: CitySimulation) -> void:
	if not build_fresh and FileAccess.file_exists(baked_path()):
		var extra := {}
		var err := SaveSystem.load_into(sim, baked_path(), extra)
		if err == "" or err == "OK_TERRAIN":
			_apply_map_calibration(sim)
			sim._spawn_initial_vehicles(200)
			sim.world_changed.emit()
			return
		push_warning("baked city %s: %s — building from the map data" % [baked_path(), err])
	build_from_data(sim)

static func build_from_data(sim: CitySimulation) -> void:
	match TerrainField.map_id:
		"uiwang":
			UiwangMap.build(sim)
		"newyork":
			NewYorkMap.build(sim)
		"seoul":
			SeoulMap.build(sim)
		_:
			# Generic custom real-world city imported via tools/geo/import_city.py
			var c := cfg()
			if not c.is_empty():
				_build_custom_osm_city(sim, c)
	_apply_map_calibration(sim)

static func _build_custom_osm_city(sim: CitySimulation, c: Dictionary) -> void:
	sim._clear_all()
	sim._reset_state()
	sim.state["mode"] = TerrainField.map_id
	sim.state["city_name"] = str(c.get("name", TerrainField.map_id))
	sim.state["unlock_all"] = true
	sim.state["treasury"] = 500000000
	sim.state["svc_scale"] = 2.0
	sim.state["util_scale"] = 3.0
	sim.begin_batch()
	var tools := CityAITools.new(sim, null)
	if not OsmCity.available():
		sim.end_batch()
		sim.world_changed.emit()
		return
	for tx in range(CitySimulation.TILES_N):
		for tz in range(CitySimulation.TILES_N):
			sim.owned_tiles[Vector2i(tx, tz)] = true
	OsmCity.build_roads(sim, tools, 140.0)
	sim._rebuild_all_zones()
	OsmCity.place_towers(sim, 60.0)
	OsmCity.place_complexes(sim, 18000.0)
	OsmCity.zone_from_landuse(sim, func(kind: String, arterial: bool, _x: float, _y: float, h: float) -> int:
		match kind:
			"commercial", "retail": return ZoneGrid.Zone.COM_HIGH if arterial else ZoneGrid.Zone.COM_LOW
			"industrial": return ZoneGrid.Zone.IND
			"apartments": return ZoneGrid.Zone.COM_LOW if arterial else ZoneGrid.Zone.NONE
			"residential": return ZoneGrid.Zone.MIXED if arterial else (ZoneGrid.Zone.RES_HIGH if h > 0.65 else ZoneGrid.Zone.RES_MID)
		return ZoneGrid.Zone.NONE
	)
	var log_arr: Array = []
	for f in OsmCity.amenities(true):
		facility(sim, tools, f, log_arr)
	for rt in OsmCity.subway_routes():
		var pts: Array = []
		for st in rt[1]:
			pts.append([st[0], st[1]])
		run(tools, "build_metro_line", {"stations": pts}, log_arr)
	sim._recompute_maps()
	for _pass in range(2):
		sim._grow_all_instant()
	sim.end_batch()
	sim.run_tick(0.0)
	sim._spawn_initial_vehicles(160)
	sim.world_changed.emit()

static func to_world(x: float, y: float) -> Vector2:
	return Vector2(TerrainField.WORLD_CENTER + x, TerrainField.WORLD_CENTER - y)

static func to_local(p: Vector3) -> Vector2:
	return Vector2(p.x - TerrainField.WORLD_CENTER, TerrainField.WORLD_CENTER - p.z)

# Terrain height outside the baked grid (the cosmetic ring beyond the map): the nearest edge height
static func height(wx: float, wz: float) -> float:
	if not TerrainField.is_ready():
		return 30.0
	return TerrainField.sample_height(clampf(wx, 0.0, TerrainField.WORLD_SIZE), clampf(wz, 0.0, TerrainField.WORLD_SIZE))

# ---------------------------------------------------------------------------
# Geography found in the elevation data: peaks, lakes, streams, labels
static var _geo: Dictionary = {}
static var _geo_map := ""

static func geo() -> Dictionary:
	if _geo_map != TerrainField.map_id:
		_geo_map = TerrainField.map_id
		_geo = {}
		var path := "res://data/maps/%s_geo.json" % _geo_map
		if FileAccess.file_exists(path):
			var v = JSON.parse_string(FileAccess.get_file_as_string(path))
			if v is Dictionary:
				_geo = v
	return _geo

# Pedestrian / bike paths along the streams and around the lakes (local coords)
static func paths() -> Array:
	var out: Array = []
	for s in geo().get("streams", []):
		out.append(s[1])
	for lk in geo().get("lakes", []):
		var ring: Array = []
		var c := to_world(float(lk[0]), float(lk[1]))
		if not TerrainField.is_water(c.x, c.y):
			continue
		for k in range(49):
			var a := TAU * float(k % 48) / 48.0
			var d := Vector2(cos(a), sin(a))
			var r := 30.0
			while r < 900.0 and TerrainField.is_water(c.x + d.x * r, c.y - d.y * r):
				r += 10.0
			ring.append([float(lk[0]) + d.x * (r + 6.0), float(lk[1]) + d.y * (r + 6.0)])
		out.append(ring)
	return out

static func rails() -> Array:
	return OsmCity.rails()

static func rail_stations() -> Array:
	return OsmCity.rail_stations()

static func rail_dist(x: float, y: float) -> float:
	var d := INF
	for rl in rails():
		d = minf(d, poly_dist(Vector2(x, y), rl[1]))
	return d

static func poly_dist(p: Vector2, pts: Array) -> float:
	var d := INF
	for i in range(pts.size() - 1):
		d = minf(d, Geometry2D.get_closest_point_to_segment(p, Vector2(pts[i][0], pts[i][1]), Vector2(pts[i + 1][0], pts[i + 1][1])).distance_to(p))
	return d

# ---------------------------------------------------------------------------
# Regional motorway (maintained by the state, not the city): a chain of segments, ends that leave the map are
# outside links. Cuttings / embankments where the ground deviates; tunnels when asked.
static func motorway(sim: CitySimulation, pts: Array, rtype: int, force_elev: int = -99) -> void:
	var w: Array = []
	for q in pts:
		var p2 := to_world(q[0], q[1])
		# over a river or lake the alignment starts from the water surface (the viaduct deck is lifted above it),
		# never from the river bed
		var gy := maxf(TerrainField.sample_height(p2.x, p2.y), TerrainField.WATER_LEVEL)
		w.append(Vector3(p2.x, gy + 0.22, p2.y))
	var before := sim.roads._next_seg_id
	for i in range(w.size() - 1):
		var a: Vector3 = w[i]
		var b: Vector3 = w[i + 1]
		var dev := 0.0
		var wet := 0
		for k in range(1, 32):
			var p := a.lerp(b, float(k) / 32.0)
			var gy := TerrainField.sample_height(p.x, p.z)
			dev = maxf(dev, absf(gy - p.y))
			if gy < TerrainField.WATER_LEVEL + 0.5:
				wet += 1
		var elev := RoadNetwork.Elev.GRADE if dev > 12.0 else RoadNetwork.Elev.GROUND
		if wet > 0 and (elev == RoadNetwork.Elev.GRADE or wet >= 8):
			elev = RoadNetwork.Elev.ELEVATED      # over water: a viaduct, never a straight grade through the river
		if force_elev != -99:
			elev = force_elev
		sim.roads.add_segment(a, b, rtype, null, 14.0, elev)
	for sid in sim.roads.segments.keys():
		if int(sid) >= before:
			sim.roads.segments[sid]["regional"] = true
	for e in [w[0], w[w.size() - 1]]:
		var p: Vector3 = e
		if absf(p.x - TerrainField.WORLD_CENTER) > 7000.0 or absf(p.z - TerrainField.WORLD_CENTER) > 7000.0:
			sim.roads.get_or_create_node(p, 14.0, true)

# ---------------------------------------------------------------------------
# Facility placement shared by the city builders
# A facility must front a city street (a motorway has no utility mains or kerb access)
static func place_on_city_street(sim: CitySimulation, tools: CityAITools, t: String, x: float, y: float) -> Dictionary:
	var out := {}
	for off in [Vector2.ZERO, Vector2(90, 0), Vector2(-90, 0), Vector2(0, 90), Vector2(0, -90), Vector2(160, 160), Vector2(-160, -160), Vector2(160, -160), Vector2(-160, 160)]:
		out = tools.execute("place_building", {"type": t, "x": x + off.x, "y": y + off.y})
		if not out.get("ok", false):
			continue
		var b := sim.get_building(int(out.get("building_id", -1)))
		var acc := sim.util.access_of(sim, b)
		if acc.is_empty() or sim.roads.segments.get(int(acc[0]), {}).get("regional", false):
			sim.bulldoze_by_id(int(b["id"]))
			out = {"ok": false, "error": "고속도로변"}
			continue
		return out
	return out

static func fill_gaps(sim: CitySimulation, tools: CityAITools, svc: String, want: float, cap: int, homes: Array = ["apt_complex"]) -> void:
	var key: String = {"hospital": "health", "school": "edu"}.get(svc, svc)
	var placed := 0
	var spacing := 1200.0
	for _round in range(2):
		if placed >= cap:
			return
		sim._recompute_maps()
		# the least covered homes, at least `spacing` apart, all placed from one coverage map
		var worst: Array = []
		for b in sim.buildings:
			if homes.has(b["type"]) and not b.get("_gap_skip", false):
				var v := sim.sample_map(key, b["pos"])
				if v < want:
					worst.append([v, b])
		if worst.is_empty():
			return
		worst.sort_custom(func(a, c): return float(a[0]) < float(c[0]))
		var picks: Array = []
		for w in worst:
			var p: Vector3 = w[1]["pos"]
			var ok := true
			for q in picks:
				if Vector2(p.x - q.x, p.z - q.z).length() < spacing:
					ok = false
					break
			if ok:
				picks.append(p)
				if picks.size() >= cap - placed:
					break
		for p in picks:
			var out := tools.execute("place_building", {"type": svc, "x": p.x - TerrainField.WORLD_CENTER, "y": TerrainField.WORLD_CENTER - p.z})
			if out.get("ok", false):
				placed += 1
		spacing *= 0.7

static func facility(sim: CitySimulation, tools: CityAITools, f: Array, log: Array) -> void:
	var out := place_on_city_street(sim, tools, f[0], float(f[1]), float(f[2]))
	# big plants that find no room in the built-up blocks move out to the nearest open land
	var ring := 1
	while not out.get("ok", false) and ring <= 4 and not ["school", "hospital", "police", "fire", "library", "community", "market", "university", "park"].has(str(f[0])):
		for k in range(8):
			var a := TAU * float(k) / 8.0
			out = place_on_city_street(sim, tools, f[0], float(f[1]) + cos(a) * 450.0 * ring, float(f[2]) + sin(a) * 450.0 * ring)
			if out.get("ok", false):
				break
		ring += 1
	if not out.get("ok", false):
		if str(f[3]) != "":
			log.append("%s %s: %s" % [f[0], f[3], str(out.get("error", ""))])
		return
	if str(f[3]) != "":
		var b := sim.get_building(int(out.get("building_id", -1)))
		if not b.is_empty():
			b["name"] = f[3]

static func run(tools: CityAITools, name: String, args: Dictionary, log: Array) -> Dictionary:
	var out := tools.execute(name, args)
	if not out.get("ok", false):
		log.append("%s %s → %s" % [name, JSON.stringify(args).substr(0, 80), str(out.get("error", ""))])
	return out

# Adds power, water, sewage and garbage capacity until each covers the city's use with a margin: the number of
# one plant of type `t` per `spacing`-metre square of the built-up area that has none nearby (garbage trucks and
# similar services need coverage, not only capacity); the plant clears ordinary buildings if no lot is free
static func spread_plants(sim: CitySimulation, tools: CityAITools, t: String, spacing: float, log: Array, min_bldgs: int = 60) -> int:
	var cells := {}
	for b in sim.buildings:
		if not b["zoned"]:
			continue
		var c := Vector2i(int(floor(b["pos"].x / spacing)), int(floor(b["pos"].z / spacing)))
		if not cells.has(c):
			cells[c] = [Vector3.ZERO, 0]
		cells[c][0] += b["pos"]
		cells[c][1] += 1
	var n := 0
	for c in cells:
		if int(cells[c][1]) < min_bldgs:
			continue
		var mean: Vector3 = cells[c][0] / float(cells[c][1])
		var near := false
		for ob in sim.buildings_near(mean, spacing * 0.6):
			if ob["type"] == t:
				near = true
				break
		if near:
			continue
		# the zoned building closest to the cell's centre of mass: always on the built-up street grid
		var best: Vector3 = mean
		var bd := INF
		for ob in sim.buildings_near(mean, spacing * 0.5):
			var d := Vector2(ob["pos"].x - mean.x, ob["pos"].z - mean.z).length()
			if ob["zoned"] and d < bd:
				bd = d
				best = ob["pos"]
		var lp := to_local(best)
		var before := sim.buildings.size()
		facility(sim, tools, [t, lp.x, lp.y, ""], log)
		if sim.buildings.size() == before:
			for ob in sim.buildings_near(best, 45.0):
				if ob["zoned"] and not ob["historical"] and Vector2(ob["pos"].x - best.x, ob["pos"].z - best.z).length() < 40.0:
					sim._remove_building(int(ob["id"]), true)
			facility(sim, tools, [t, lp.x, lp.y, ""], log)
		if sim.buildings.size() > before:
			n += 1
	return n

# plants each utility still needs is placed in one go, spread over the built-up area (farthest-point picks)
static func balance_utilities(sim: CitySimulation, tools: CityAITools, log: Array) -> void:
	var plans := [["power_use", "power_prod", "substation", "pow"], ["water_use", "water_prod", "kwater", "wat"],
		["sewage_use", "sewage_cap", "sewage_regional", "sew"], ["garbage_prod", "garbage_cap", str(cfg().get("garbage_plant", "incinerator")), "gar"]]
	var built: Array = []
	for b in sim.buildings:
		if b["type"] in ["substation", "kwater", "sewage_regional", "incinerator", "transfer_station"]:
			built.append(b["pos"])
	var homes: Array = []
	for k in range(0, sim.buildings.size(), 5):
		if sim.buildings[k]["zoned"]:
			homes.append(sim.buildings[k]["pos"])
	# distance from every sampled home to the nearest plant, updated as plants are added (farthest-point picks)
	var dmin := PackedFloat32Array()
	dmin.resize(homes.size())
	for i in range(homes.size()):
		var p: Vector3 = homes[i]
		var d := 1e9
		for q in built:
			d = minf(d, Vector2(p.x - q.x, p.z - q.z).length())
		dmin[i] = d
	for _round in range(3):
		sim._recompute_maps()
		sim.run_tick(0.0)          # also inside a build batch: the balance needs this round's use and capacity
		var any := false
		for pl in plans:
			# waste grows with every new job and resident: keep a wider margin there
			var deficit := float(sim.state.get(pl[0], 0.0)) * (1.6 if pl[3] == "gar" else 1.15) - float(sim.state.get(pl[1], 0.0))
			if deficit <= 0.0 or homes.is_empty():
				continue
			var per: float = absf(float(CitySimulation.BUILDING_SPECS[pl[2]].get(pl[3], 1000.0))) * float(sim.state.get("util_scale", 1.0))
			var n := mini(40, int(ceil(deficit / maxf(per, 1.0))))
			for _i in range(n):
				var bi := 0
				for i in range(homes.size()):
					if dmin[i] > dmin[bi]:
						bi = i
				var best: Vector3 = homes[bi]
				for i in range(homes.size()):
					var p: Vector3 = homes[i]
					dmin[i] = minf(dmin[i], Vector2(p.x - best.x, p.z - best.z).length())
				var lp := to_local(best)
				var before := sim.buildings.size()
				facility(sim, tools, [pl[2], lp.x, lp.y, ""], log)
				if sim.buildings.size() == before:
					# a built-up city has no empty lot left: the plant replaces the ordinary buildings on its site
					for ob in sim.buildings_near(best, 45.0):
						if ob["zoned"] and not ob["historical"] and Vector2(ob["pos"].x - best.x, ob["pos"].z - best.z).length() < 40.0:
							sim._remove_building(int(ob["id"]), true)
					facility(sim, tools, [pl[2], lp.x, lp.y, ""], log)
				any = true
		if not any:
			return
