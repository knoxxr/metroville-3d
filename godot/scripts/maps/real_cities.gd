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
	"uiwang": {"name": "의왕시", "menu": "의왕시 (실제 도시 · 경기도)",
		"tip": "경기도 의왕시 — 실측 지형과 OpenStreetMap의 실제 도로·아파트 단지·행정동으로 재현\n모락산·백운산·청계산, 백운호수·왕송호수, 의왕역·의왕ICD·철도박물관",
		"view": [600, 600, 200, 48, 5200],
		# 국도 that are urban expressways (no frontage); all other trunk roads are arterials
		"grade_separated": ["봉담과천로", "수원북부순환로"]},
	"newyork": {"name": "뉴욕 맨해튼", "menu": "뉴욕 맨해튼 (실제 도시 · 미국)",
		"tip": "미국 뉴욕 맨해튼 — 실측 지형과 OpenStreetMap의 실제 격자 도로·공원·지하철, 실제 높이의 마천루\n센트럴파크·미드타운·월스트리트, 허드슨강·이스트강",
		"view": [-300, -1500, 205, 42, 6200],
		"grade_separated": ["FDR Drive", "Harlem River Drive", "Henry Hudson Parkway", "Franklin D. Roosevelt East River Drive",
			"Joe DiMaggio Highway"]},
}

static func is_real(id: String = "") -> bool:
	return LIST.has(TerrainField.map_id if id == "" else id)

static func cfg() -> Dictionary:
	return LIST.get(TerrainField.map_id, {})

# Builds the current map's city
static func build(sim: CitySimulation) -> void:
	match TerrainField.map_id:
		"uiwang":
			UiwangMap.build(sim)
		"newyork":
			NewYorkMap.build(sim)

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
		w.append(Vector3(p2.x, TerrainField.sample_height(p2.x, p2.y) + 0.22, p2.y))
	var before := sim.roads._next_seg_id
	for i in range(w.size() - 1):
		var a: Vector3 = w[i]
		var b: Vector3 = w[i + 1]
		var dev := 0.0
		for k in range(1, 32):
			var p := a.lerp(b, float(k) / 32.0)
			dev = maxf(dev, absf(TerrainField.sample_height(p.x, p.z) - p.y))
		var elev := RoadNetwork.Elev.GRADE if dev > 12.0 else RoadNetwork.Elev.GROUND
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
