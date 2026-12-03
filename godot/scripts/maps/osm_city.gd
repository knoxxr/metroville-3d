class_name OsmCity
extends RefCounted

# Builds a real city's urban layout from OpenStreetMap data (data/maps/<map>_osm.json, made by
# tools/geo/real_osm.py; map data © OpenStreetMap contributors, ODbL): the actual road network,
# apartment complexes on their real sites, zoning from land use, named public facilities, railways
# and districts with their real boundaries. Local coordinates: metres from the map's origin (x east, y north).

const BUCKET := 400.0

static var _d: Dictionary = {}
static var _d_map := ""
static var _city := PackedVector2Array()

static func data() -> Dictionary:
	if _d_map != TerrainField.map_id:
		_d_map = TerrainField.map_id
		_d = {}
		_city = PackedVector2Array()
		var path := "res://data/maps/%s_osm.json" % _d_map
		if FileAccess.file_exists(path):
			var v = JSON.parse_string(FileAccess.get_file_as_string(path))
			if v is Dictionary:
				_d = v
				_city = _poly(_d.get("city", []))
	return _d

static func available() -> bool:
	return not data().is_empty() and _city.size() > 2

static func _poly(pts: Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	for p in pts:
		out.append(Vector2(float(p[0]), float(p[1])))
	return out

static func in_city(x: float, y: float) -> bool:
	return Geometry2D.is_point_in_polygon(Vector2(x, y), _city)

static func _any_in_city(pts: Array) -> bool:
	for i in range(0, pts.size(), maxi(1, pts.size() / 6)):
		if in_city(float(pts[i][0]), float(pts[i][1])):
			return true
	return in_city(float(pts[pts.size() - 1][0]), float(pts[pts.size() - 1][1]))

static func _len(pts: Array) -> float:
	var l := 0.0
	for i in range(pts.size() - 1):
		l += Vector2(pts[i][0], pts[i][1]).distance_to(Vector2(pts[i + 1][0], pts[i + 1][1]))
	return l

# Railways for the rail layer: [name, [[x, y], ...]], main line first
static func rails() -> Array:
	return data().get("rails", [])

# Stations on the drawn railways
static func rail_stations() -> Array:
	var out: Array = []
	for s in data().get("stations", []):
		var p := Vector2(float(s[0]), float(s[1]))
		for rl in rails():
			if RealCities.poly_dist(p, rl[1]) < 70.0:
				out.append([s[0], s[1], str(s[2]) + "역"])
				break
	return out

static func station(name: String) -> Array:
	for s in data().get("stations", []):
		if str(s[2]) == name:
			return [float(s[0]), float(s[1])]
	return []

# ---------------------------------------------------------------------------
# A road way already drawn (the other carriageway of a dual road, or a duplicate)?
static func _dup(sim: CitySimulation, pts: Array, tol: float) -> bool:
	var n := 0
	var hit := 0
	for i in range(pts.size() - 1):
		var a := Vector2(pts[i][0], pts[i][1])
		var b := Vector2(pts[i + 1][0], pts[i + 1][1])
		var k := maxi(1, int(a.distance_to(b) / 40.0))
		for j in range(k):
			var q := a.lerp(b, (float(j) + 0.5) / float(k))
			var w := RealCities.to_world(q.x, q.y)
			n += 1
			if sim.roads.distance_to_roads(Vector3(w.x, TerrainField.sample_height(w.x, w.y), w.y), tol) < tol:
				hit += 1
	return n > 0 and hit > int(float(n) * 0.6)

static func _clip(pts: Array) -> Array:
	var out: Array = []
	for p in pts:
		if absf(float(p[0])) < 8100.0 and absf(float(p[1])) < 8100.0:
			out.append([float(p[0]), float(p[1])])
	return out

# One OSM way as road pieces (legs over 400 m are cut so the road follows the terrain). Built straight into the
# road network; the zone grid is rebuilt once after the whole import.
static func _road(sim: CitySimulation, r: Array, rt: int, tol: float) -> int:
	var pts := _clip(r[3])
	if pts.size() < 2 or _len(pts) < 30.0 or _dup(sim, pts, tol):
		return 0
	var elev := RoadNetwork.Elev.TUNNEL if str(r[2]) == "tunnel" else RoadNetwork.Elev.GROUND
	var built := 0
	for i in range(pts.size() - 1):
		var a := Vector2(pts[i][0], pts[i][1])
		var b := Vector2(pts[i + 1][0], pts[i + 1][1])
		var pieces := maxi(1, int(ceil(a.distance_to(b) / 400.0)))
		for k in range(pieces):
			if _piece(sim, a.lerp(b, float(k) / float(pieces)), a.lerp(b, float(k + 1) / float(pieces)), rt, elev):
				built += 1
	return built

static func _piece(sim: CitySimulation, a: Vector2, b: Vector2, rt: int, elev: int = 0) -> bool:
	var wa := RealCities.to_world(a.x, a.y)
	var wb := RealCities.to_world(b.x, b.y)
	var res := sim.roads.build_road(Vector3(wa.x, TerrainField.sample_height(wa.x, wa.y), wa.y),
		Vector3(wb.x, TerrainField.sample_height(wb.x, wb.y), wb.y), rt, null, elev)
	return not (res.get("created", []) as Array).is_empty()

# Trunk roads (국도) that are urban expressways (no frontage, interchanges only); the others are arterials
static func _grade_separated(name: String) -> bool:
	return (RealCities.cfg().get("grade_separated", []) as Array).has(name) or name.ends_with("지하도로")

# min_local_len: local streets shorter than this are left out (big cities: the alleys between the blocks);
# local_min_at(x, y) -> float, when given, sets that length per place (e.g. a finer grid downtown)
static func build_roads(sim: CitySimulation, tools: CityAITools, min_local_len: float = 0.0, local_min_at: Callable = Callable()) -> Dictionary:
	var stats := {}
	var roads: Array = data().get("roads", [])
	var bb := Rect2(_city[0], Vector2.ZERO)
	for p in _city:
		bb = bb.expand(p)
	bb = bb.grow(1200.0)
	# 1) motorways and trunk roads: state-run, grade-separated
	for r in roads:
		var cls := str(r[0])
		if cls != "motorway" and not (cls == "trunk" and _grade_separated(str(r[1]))):
			continue
		var pts := _clip(r[3])
		if pts.size() < 2 or _len(pts) < 40.0 or _dup(sim, pts, 34.0):
			continue
		var fe := -99
		if str(r[2]) == "tunnel":
			fe = RoadNetwork.Elev.TUNNEL
		elif str(r[2]) == "bridge":
			fe = RoadNetwork.Elev.ELEVATED
		RealCities.motorway(sim, pts, RoadNetwork.RoadType.SIX_LANE_HIGHWAY if cls == "motorway" else RoadNetwork.RoadType.EXPRESSWAY, fe)
		stats[cls] = int(stats.get(cls, 0)) + 1
	# 2) arterials (국도·지방도·시도) in and around the city, 3) collector and local streets inside it
	for pass_i in range(3):
		for r in roads:
			var cls := str(r[0])
			var pts: Array = r[3]
			var kind := -1
			var tol := 10.0
			match pass_i:
				0:
					if cls == "primary" or cls == "secondary" or (cls == "trunk" and not _grade_separated(str(r[1]))):
						var near := false
						for p in pts:
							if bb.has_point(Vector2(p[0], p[1])):
								near = true
								break
						if near:
							kind = RoadNetwork.RoadType.FOUR_LANE
							tol = 26.0
				1:
					if cls == "tertiary" and _any_in_city(pts):
						kind = RoadNetwork.RoadType.TWO_LANE
						tol = 14.0
				2:
					var need := min_local_len
					if local_min_at.is_valid() and not pts.is_empty():
						var mid: Array = pts[pts.size() / 2]
						need = float(local_min_at.call(float(mid[0]), float(mid[1])))
					if (cls == "residential" or cls == "unclassified" or cls == "living_street") and _any_in_city(pts) \
							and (need <= 0.0 or _len(pts) >= need):
						kind = RoadNetwork.RoadType.TWO_LANE
						tol = 9.0
			if kind < 0:
				continue
			if _road(sim, r, kind, tol) > 0:
				stats[cls] = int(stats.get(cls, 0)) + 1
	stats["stitched"] = _stitch(sim)
	stats["islands"] = _join_islands(sim)
	return stats

# Street pieces still cut off from the main network (OSM gaps, ways ending at a dropped carriageway) get a link
# road to the nearest street of the main network
static var _main_segs: Dictionary = {}

static func _join_islands(sim: CitySimulation) -> int:
	var joined := 0
	for _round in range(4):
		var comp := {}
		var comps: Array = []
		for nid in sim.roads.nodes.keys():
			if comp.has(nid):
				continue
			var members: Array = []
			var segs: Array = []
			var stack: Array = [nid]
			comp[nid] = comps.size()
			while not stack.is_empty():
				var n: int = stack.pop_back()
				members.append(n)
				for sid in sim.roads.nodes[n]["segments"]:
					var sg: Dictionary = sim.roads.segments.get(sid, {})
					if sg.is_empty() or sg.get("regional", false):
						continue
					if not segs.has(sid):
						segs.append(sid)
					for m in [int(sg["start_id"]), int(sg["end_id"])]:
						if not comp.has(m):
							comp[m] = comps.size()
							stack.append(m)
			if not segs.is_empty():
				comps.append({"nodes": members, "segs": segs})
		comps.sort_custom(func(a, b): return (a["segs"] as Array).size() > (b["segs"] as Array).size())
		var main_segs := {}
		for sid in comps[0]["segs"]:
			main_segs[sid] = true
		_main_segs = main_segs
		if comps.size() < 2:
			return joined
		var any := false
		for ci in range(1, comps.size()):
			var c: Dictionary = comps[ci]
			var best := {}
			var best_d := 260.0
			var from := Vector3.ZERO
			for n in c["nodes"]:
				var p: Vector3 = sim.roads.nodes[n]["pos"]
				var hit := sim.roads.nearest_on_segments(p, best_d, c["segs"])
				if not hit.is_empty() and main_segs.has(hit["seg_id"]) and float(hit["dist"]) < best_d:
					best_d = float(hit["dist"])
					best = hit
					from = p
			if best.is_empty():
				continue
			if not (sim.roads.build_road(from, best["pos"], RoadNetwork.RoadType.TWO_LANE).get("created", []) as Array).is_empty():
				joined += 1
				any = true
		if not any:
			break
	return joined

# Dead ends left where OSM joins a street to the other carriageway of a divided road (only one is drawn),
# or where a short piece could not be built: link each to the nearest street within reach
static func _stitch(sim: CitySimulation) -> int:
	var n := 0
	var ends: Array = []
	for node in sim.roads.nodes.values():
		var segs: Array = node["segments"]
		if segs.size() != 1 or not sim.roads.segments.has(segs[0]):
			continue
		if sim.roads.segments[segs[0]].get("regional", false):
			continue
		ends.append([node["id"], node["pos"], segs[0]])
	for e in ends:
		if not sim.roads.nodes.has(e[0]) or (sim.roads.nodes[e[0]]["segments"] as Array).size() != 1:
			continue
		var p: Vector3 = e[1]
		var own: Array = [e[2]]
		var hit := sim.roads.nearest_on_segments(p, 40.0, own)
		if hit.is_empty() or sim.roads.segments[hit["seg_id"]].get("regional", false):
			continue
		var q: Vector3 = hit["pos"]
		if Vector2(q.x - p.x, q.z - p.z).length() < 2.0:
			continue
		var r := sim.roads.build_road(p, q, RoadNetwork.RoadType.TWO_LANE)
		if not (r.get("created", []) as Array).is_empty():
			n += 1
	return n

# ---------------------------------------------------------------------------
# Land use lookup (polygons bucketed on a 400 m grid)
static var _lu_poly: Array = []
static var _lu_kind: PackedStringArray = PackedStringArray()
static var _lu_area: PackedFloat32Array = PackedFloat32Array()
static var _lu_b: Dictionary = {}

static func _index_landuse() -> void:
	_lu_poly.clear()
	_lu_kind = PackedStringArray()
	_lu_area = PackedFloat32Array()
	_lu_b.clear()
	for l in data().get("landuse", []):
		var pts: Array = l[5]
		if pts.size() < 3:
			continue
		var pv := _poly(pts)
		var id := _lu_poly.size()
		_lu_poly.append(pv)
		_lu_kind.append(str(l[0]))
		_lu_area.append(float(l[2]))
		var r := Rect2(pv[0], Vector2.ZERO)
		for p in pv:
			r = r.expand(p)
		for bx in range(int(floor(r.position.x / BUCKET)), int(floor(r.end.x / BUCKET)) + 1):
			for by in range(int(floor(r.position.y / BUCKET)), int(floor(r.end.y / BUCKET)) + 1):
				var k := Vector2i(bx, by)
				if not _lu_b.has(k):
					_lu_b[k] = []
				_lu_b[k].append(id)

static func landuse_at(x: float, y: float) -> int:
	var best := -1
	for id in _lu_b.get(Vector2i(int(floor(x / BUCKET)), int(floor(y / BUCKET))), []):
		if Geometry2D.is_point_in_polygon(Vector2(x, y), _lu_poly[id]) and (best < 0 or _lu_area[id] < _lu_area[best]):
			best = id
	return best

static func _near_kind(x: float, y: float, kinds: Array, r: float) -> bool:
	for dx in [-r, 0.0, r]:
		for dy in [-r, 0.0, r]:
			var id := landuse_at(x + dx, y + dy)
			if id >= 0 and kinds.has(_lu_kind[id]):
				return true
	return false

# ---------------------------------------------------------------------------
# Apartment complexes on the real complex sites
# per_unit: site area (m²) per complex unit (denser cities build more blocks on a site)
static func place_complexes(sim: CitySimulation, per_unit: float = 30000.0) -> int:
	var placed := 0
	for l in data().get("landuse", []):
		if str(l[0]) != "apartments" or not in_city(float(l[3]), float(l[4])):
			continue
		var area := float(l[2])
		if area < 7000.0:
			continue
		var units := clampi(int(round(area / per_unit)), 1, 8)
		var per := area / float(units)
		var size := "L" if per >= 26000.0 else ("M" if per >= 14000.0 else "S")
		var poly := _poly(l[5])
		var nm := str(l[1]).replace("아파트", "").strip_edges()
		var cands: Array = []
		var r := Rect2(poly[0], Vector2.ZERO)
		for p in poly:
			r = r.expand(p)
		var x := r.position.x + 12.0
		while x < r.end.x:
			var y := r.position.y + 12.0
			while y < r.end.y:
				if Geometry2D.is_point_in_polygon(Vector2(x, y), poly):
					cands.append([Vector2(x - float(l[3]), y - float(l[4])).length(), x, y])
				y += 28.0
			x += 28.0
		cands.sort_custom(func(a, b): return float(a[0]) < float(b[0]))
		var got := 0
		var tries := 0
		for c in cands:
			if got >= units or tries > 70:
				break
			tries += 1
			var w := RealCities.to_world(c[1], c[2])
			var p := Vector3(w.x, TerrainField.sample_height(w.x, w.y), w.y)
			var ev := sim.evaluate_complex(size, p, 0.0)
			if not ev["valid"]:
				continue
			var ep: Vector3 = ev["pos"]
			if not Geometry2D.is_point_in_polygon(Vector2(ep.x - TerrainField.WORLD_CENTER, TerrainField.WORLD_CENTER - ep.z), poly):
				continue
			if sim.place_complex(size, p, 0.0):
				got += 1
				placed += 1
				var b: Dictionary = sim.buildings[sim.buildings.size() - 1]
				if nm != "":
					b["name"] = nm if units == 1 else "%s %d단지" % [nm, got]
	return placed

# ---------------------------------------------------------------------------
# Zoning from land use: 주거(빌라·주택), 상업, 공업; roadside shops along arterials in built-up areas
# rule (optional): func(kind: String, arterial: bool, x: float, y: float, h: float) -> int (zone, or -1 for the
# default Korean rule below)
static func zone_from_landuse(sim: CitySimulation, rule: Callable = Callable()) -> Dictionary:
	_index_landuse()
	var sts: Array = []
	for s in data().get("stations", []):
		sts.append(Vector2(float(s[0]), float(s[1])))
	var count := {}
	for cell in sim.zones.cells.values():
		if int(cell["bid"]) > 0:
			continue
		var cp: Vector3 = cell["pos"]
		if not sim.is_owned(cp):
			continue
		var x := cp.x - TerrainField.WORLD_CENTER
		var y := TerrainField.WORLD_CENTER - cp.z
		if not in_city(x, y):
			continue
		if not _main_segs.is_empty() and not _main_segs.has(int(cell["seg_id"])):
			continue      # a street piece cut off from the city network: no utilities, nothing to build
		var seg: Dictionary = sim.roads.segments.get(int(cell["seg_id"]), {})
		var arterial := not seg.is_empty() and int(seg["type"]) != RoadNetwork.RoadType.TWO_LANE
		var id := landuse_at(x, y)
		var kind := "" if id < 0 else _lu_kind[id]
		var z := ZoneGrid.Zone.NONE
		var h := fposmod(x * 0.0137 + y * 0.0071, 1.0)
		if rule.is_valid():
			z = int(rule.call(kind, arterial, x, y, h))
			if z != ZoneGrid.Zone.NONE:
				cell["zone"] = z
				count[z] = int(count.get(z, 0)) + 1
			continue
		match kind:
			"residential":
				z = ZoneGrid.Zone.MIXED if arterial else (ZoneGrid.Zone.RES_MID if h < 0.55 else ZoneGrid.Zone.RES_LOW)
			"apartments":
				z = ZoneGrid.Zone.COM_LOW if arterial else ZoneGrid.Zone.NONE      # 단지 앞 상가
			"commercial", "retail":
				var near_st := false
				for s in sts:
					if (s as Vector2).distance_to(Vector2(x, y)) < 600.0:
						near_st = true
				z = ZoneGrid.Zone.COM_HIGH if near_st else ZoneGrid.Zone.COM_LOW
			"industrial":
				z = ZoneGrid.Zone.IND
			"":
				# streets in built-up areas whose land use is not mapped: 근린상가 on arterials, 빌라·주택 elsewhere
				if arterial and _near_kind(x, y, ["residential", "apartments", "commercial", "retail"], 160.0):
					z = ZoneGrid.Zone.COM_LOW
				elif _near_kind(x, y, ["residential", "apartments", "commercial", "retail"], 70.0):
					z = ZoneGrid.Zone.RES_LOW if h < 0.8 else ZoneGrid.Zone.RES_MID
		if z != ZoneGrid.Zone.NONE:
			cell["zone"] = z
			count[z] = int(count.get(z, 0)) + 1
	sim.zones.version += 1
	return count

# ---------------------------------------------------------------------------
const AMENITY_TYPES := {"school": "school", "university": "university", "hospital": "hospital", "police": "police",
	"fire": "fire", "library": "library", "community": "community", "market": "market"}

# korean: only 주민센터/시청 count as community centres and only real 도서관 as libraries (small 문고 are skipped)
static func amenities(korean: bool = true) -> Array:
	var out: Array = []
	var seen: Array = []
	for a in data().get("amenities", []):
		var t := str(a[0])
		var nm := str(a[1])
		var x := float(a[2])
		var y := float(a[3])
		if not AMENITY_TYPES.has(t) or not in_city(x, y):
			continue
		if korean and t == "community" and not (nm.contains("주민센터") or nm.contains("행정복지센터") or nm == "의왕시청"):
			continue
		if korean and t == "library" and not nm.contains("도서관"):
			continue
		if not korean and t == "school" and nm == "":
			continue
		var dup := false
		for s in seen:
			if s[0] == t and Vector2(s[1], s[2]).distance_to(Vector2(x, y)) < 180.0:
				dup = true
		if dup:
			continue
		seen.append([t, x, y])
		out.append([AMENITY_TYPES[t], x, y, nm])
	# named parks and the ICD freight terminals
	var parks := 0
	for l in data().get("landuse", []):
		var nm := str(l[1])
		if not in_city(float(l[3]), float(l[4])):
			continue
		if str(l[0]) == "park" and nm != "" and float(l[2]) > 15000.0 and parks < (14 if korean else 30):
			out.append(["park", float(l[3]), float(l[4]), nm])
			parks += 1
		elif str(l[0]) == "industrial" and nm.contains("ICD"):
			out.append(["cargo_terminal", float(l[3]), float(l[4]), nm])
	return out

# ---------------------------------------------------------------------------
# 행정동 from their real boundaries (district cells filled directly, one refresh at the end)
static func paint_dongs(sim: CitySimulation) -> Dictionary:
	var ids := {}
	var cs := Districts.CELL
	for dn in data().get("dongs", []):
		var poly := _poly(dn[1])
		if poly.size() < 3:
			continue
		var r := Rect2(poly[0], Vector2.ZERO)
		for p in poly:
			r = r.expand(p)
		var did := -1
		var wx0 := floorf((TerrainField.WORLD_CENTER + r.position.x) / cs)
		var wx1 := ceilf((TerrainField.WORLD_CENTER + r.end.x) / cs)
		var wz0 := floorf((TerrainField.WORLD_CENTER - r.end.y) / cs)
		var wz1 := ceilf((TerrainField.WORLD_CENTER - r.position.y) / cs)
		for kx in range(int(wx0), int(wx1) + 1):
			for kz in range(int(wz0), int(wz1) + 1):
				var x := (float(kx) + 0.5) * cs - TerrainField.WORLD_CENTER
				var y := TerrainField.WORLD_CENTER - (float(kz) + 0.5) * cs
				if not Geometry2D.is_point_in_polygon(Vector2(x, y), poly) or not in_city(x, y):
					continue
				if did < 0:
					did = sim.districts.create(str(dn[0]))
				sim.districts.cells[Vector2i(kx, kz)] = did
		if did >= 0:
			if sim.districts.cell_count(did) < 300:       # a neighbouring city's 동 grazing the boundary
				for k in sim.districts.cells.keys():
					if int(sim.districts.cells[k]) == did:
						sim.districts.cells.erase(k)
				sim.districts.list = sim.districts.list.filter(func(d): return int(d["id"]) != did)
			else:
				ids[str(dn[0])] = did
	sim.districts.version += 1
	sim._district_changed()
	return ids

# ---------------------------------------------------------------------------
# Tall buildings at their mapped height and footprint. Inside the city they house jobs / residents; across the
# river they only stand on the skyline (no capacity).
static func place_towers(sim: CitySimulation, min_h: float = 45.0) -> int:
	var n := 0
	for t in data().get("towers", []):
		var hgt := float(t[2])
		if hgt < min_h:
			continue
		var x := float(t[0])
		var y := float(t[1])
		var w := clampf(float(t[6]), 14.0, 120.0)
		var d := clampf(float(t[7]), 14.0, 120.0)
		var wp := RealCities.to_world(x, y)
		if TerrainField.is_water(wp.x, wp.y):
			continue
		var pos := Vector3(wp.x, TerrainField.sample_height(wp.x, wp.y), wp.y)
		var nm := str(t[3])
		var res := nm.findn("residence") >= 0 or nm.findn("apartments") >= 0 or nm.findn("condominium") >= 0 or nm.findn("tower") >= 0 and hgt < 160.0
		var btype := "tower_res" if res else "tower"
		var b := sim._make_building(btype, pos, deg_to_rad(-float(t[5])), 1)
		b["w"] = w
		b["d"] = d
		b["h_real"] = hgt
		b["zoned"] = in_city(x, y)
		b["historical"] = true
		b["status"] = "active"
		b["fill"] = 1.0
		b["style"] = int(absf(x * 7.0 + y * 13.0)) % 12
		if nm != "":
			b["name"] = nm
		sim._apply_level_stats(b)
		if not b["zoned"]:
			b["cap_res"] = 0
			b["cap_jobs"] = 0
			b["decor"] = true
		sim._register(b)
		b["cells"] = sim.zones.claim_rect(b["id"], b["pos"], b["yaw"], w, d)
		n += 1
	return n

# Districts from named neighbourhoods (when the map has no district boundaries): every district cell inside the
# city goes to the nearest neighbourhood of the given kinds
static func paint_places(sim: CitySimulation, kinds: Array) -> Dictionary:
	var pl: Array = []
	for p in data().get("places", []):
		if kinds.has(str(p[3])) and in_city(float(p[1]), float(p[2])):
			pl.append([str(p[0]), Vector2(float(p[1]), float(p[2]))])
	var ids := {}
	if pl.is_empty():
		return ids
	var r := Rect2(_city[0], Vector2.ZERO)
	for p in _city:
		r = r.expand(p)
	var cs := Districts.CELL
	for kx in range(int(floor((TerrainField.WORLD_CENTER + r.position.x) / cs)), int(ceil((TerrainField.WORLD_CENTER + r.end.x) / cs)) + 1):
		for kz in range(int(floor((TerrainField.WORLD_CENTER - r.end.y) / cs)), int(ceil((TerrainField.WORLD_CENTER - r.position.y) / cs)) + 1):
			var x := (float(kx) + 0.5) * cs - TerrainField.WORLD_CENTER
			var y := TerrainField.WORLD_CENTER - (float(kz) + 0.5) * cs
			if not in_city(x, y):
				continue
			var best := 0
			var bd := INF
			for i in range(pl.size()):
				var dd := (pl[i][1] as Vector2).distance_squared_to(Vector2(x, y))
				if dd < bd:
					bd = dd
					best = i
			var nm: String = pl[best][0]
			if not ids.has(nm):
				ids[nm] = sim.districts.create(nm)
			sim.districts.cells[Vector2i(kx, kz)] = ids[nm]
	sim.districts.version += 1
	sim._district_changed()
	return ids

# Subway lines from the stations' route refs: every route with at least three stations in the city, stations
# chained nearest-first from one end. Returns [[route, [[x, y, name], ...]], ...]
static func subway_routes() -> Array:
	# mapped route relations (stops in service order), cut to the stops inside the city
	if data().has("routes"):
		var out: Array = []
		for r in data()["routes"]:
			var st: Array = []
			for p in r[2]:
				if in_city(float(p[0]), float(p[1])):
					st.append([float(p[0]), float(p[1]), str(p[2])])
			if st.size() >= 2:
				out.append([str(r[0]), st])
		return out
	var by := {}
	for s in data().get("stations", []):
		if s.size() < 5 or str(s[3]) != "subway" or not in_city(float(s[0]), float(s[1])):
			continue
		for rt in str(s[4]).replace(",", ";").split(";", false):
			var k := rt.strip_edges()
			if k == "":
				continue
			if not by.has(k):
				by[k] = []
			var dup := false
			for e in by[k]:
				if Vector2(e[0], e[1]).distance_to(Vector2(s[0], s[1])) < 150.0 or str(e[2]) == str(s[2]):
					dup = true
			if not dup:
				by[k].append([float(s[0]), float(s[1]), str(s[2])])
	var out: Array = []
	for k in by.keys():
		var st: Array = by[k]
		if st.size() < 3:
			continue
		# start from the station farthest from the others' centre, then walk to the nearest unvisited one
		var c := Vector2.ZERO
		for e in st:
			c += Vector2(e[0], e[1])
		c /= float(st.size())
		var cur := 0
		for i in range(st.size()):
			if Vector2(st[i][0], st[i][1]).distance_to(c) > Vector2(st[cur][0], st[cur][1]).distance_to(c):
				cur = i
		var order: Array = [st[cur]]
		var left := st.duplicate()
		left.remove_at(cur)
		while not left.is_empty():
			var last: Array = order[order.size() - 1]
			var bi := 0
			for i in range(left.size()):
				if Vector2(left[i][0], left[i][1]).distance_to(Vector2(last[0], last[1])) < Vector2(left[bi][0], left[bi][1]).distance_to(Vector2(last[0], last[1])):
					bi = i
			order.append(left[bi])
			left.remove_at(bi)
		out.append([k, order])
	out.sort_custom(func(a, b): return str(a[0]) < str(b[0]))
	return out
