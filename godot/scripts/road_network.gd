class_name RoadNetwork
extends RefCounted

enum RoadType {
	TWO_LANE = 0,
	FOUR_LANE = 1,
	SIX_LANE_HIGHWAY = 2,
	EXPRESSWAY = 3,
	RAMP = 4,
	BUS_LANE = 5,
	PEDESTRIAN = 6
}

# Vertical alignment of a segment: at grade, viaduct (고가) or bored tunnel (터널)
# GRADE: constant-grade alignment through rough terrain (regional highways) — bridges over valleys, tunnels through ridges
enum Elev { TUNNEL = -1, GROUND = 0, ELEVATED = 1, GRADE = 2 }
const ELEV_HEIGHT: float = 9.5
const ELEV_COST_MUL := {-1: 5.0, 0: 1.0, 1: 2.6, 2: 3.5}
const ELEV_UPKEEP_MUL := {-1: 2.6, 0: 1.0, 1: 1.8, 2: 2.0}
const ELEV_NAMES := {-1: "터널", 0: "지상", 1: "고가", 2: "교량·터널"}

const ROAD_SPECS := {
	RoadType.TWO_LANE: {
		"name": "왕복 2차선 도로", "asphalt_w": 8.0, "sidewalk_w": 3.2,
		"lanes": 2, "speed": 14.0, "capacity": 16.0, "cost_10m": 60, "upkeep_10m": 1, "sidewalks": true, "zoning": true
	},
	RoadType.FOUR_LANE: {
		"name": "왕복 4차선 대로", "asphalt_w": 14.5, "sidewalk_w": 4.0,
		"lanes": 4, "speed": 20.0, "capacity": 34.0, "cost_10m": 160, "upkeep_10m": 3, "sidewalks": true, "zoning": true
	},
	RoadType.SIX_LANE_HIGHWAY: {
		"name": "고속도로 (왕복 6차선)", "asphalt_w": 20.0, "sidewalk_w": 1.4,
		"lanes": 6, "speed": 31.0, "capacity": 65.0, "cost_10m": 300, "upkeep_10m": 6, "sidewalks": false, "zoning": false
	},
	# Urban expressway (도시고속화도로, e.g. riverside 강변북로/올림픽대로): divided, sound walls, no frontage
	RoadType.EXPRESSWAY: {
		"name": "도시고속도로", "asphalt_w": 16.0, "sidewalk_w": 1.2,
		"lanes": 4, "speed": 25.0, "capacity": 52.0, "cost_10m": 210, "upkeep_10m": 4, "sidewalks": false, "zoning": false, "walls": true
	},
	# 1-lane highway ramp (일방통행 연결로): no frontage, auto one-way start->end
	RoadType.RAMP: {
		"name": "1차선 연결로 (램프)", "asphalt_w": 5.2, "sidewalk_w": 0.9,
		"lanes": 1, "speed": 22.0, "capacity": 24.0, "cost_10m": 80, "upkeep_10m": 2, "sidewalks": false, "zoning": false, "default_oneway": 1
	},
	# Dedicated BRT bus road (버스전용도로): buses & emergency/service vehicles only, keeps zoning
	RoadType.BUS_LANE: {
		"name": "버스전용도로", "asphalt_w": 8.0, "sidewalk_w": 3.2,
		"lanes": 2, "speed": 19.0, "capacity": 28.0, "cost_10m": 110, "upkeep_10m": 2, "sidewalks": true, "zoning": true, "bus_only": true
	},
	# Pedestrianized plaza street (보행자 전용도로): walkers + emergency/service delivery only, quiet & attractive
	RoadType.PEDESTRIAN: {
		"name": "보행자 전용도로", "asphalt_w": 7.2, "sidewalk_w": 2.4,
		"lanes": 2, "speed": 9.0, "capacity": 12.0, "cost_10m": 95, "upkeep_10m": 1, "sidewalks": true, "zoning": true, "ped_only": true
	}
}

const POLY_SAMPLES: int = 16
const MIN_PIECE_LEN: float = 7.0

var nodes: Dictionary = {}      # int -> Dictionary
var segments: Dictionary = {}   # int -> Dictionary
# Spatial hash of segments by AABB (128 m buckets) so lookups scale to a 16 km region
const SEG_BUCKET: float = 128.0
var _seg_buckets: Dictionary = {}   # Vector2i -> Array[int]
var _next_node_id: int = 1
var _next_seg_id: int = 1
var _index_seg_later: Array = []

func clear() -> void:
	nodes.clear()
	segments.clear()
	_seg_buckets.clear()
	_next_node_id = 1
	_next_seg_id = 1

# ---------------------------------------------------------------------------
# Serialization
# ---------------------------------------------------------------------------
func to_dict() -> Dictionary:
	var ns: Array = []
	for n in nodes.values():
		ns.append([n["id"], n["pos"].x, n["pos"].y, n["pos"].z, n["hw_conn"], int(n.get("sig_mode", SIG_AUTO))])
	var ss: Array = []
	for g in segments.values():
		ss.append([g["id"], g["start_id"], g["end_id"], g["p1"].x, g["p1"].y, g["p1"].z, g["p2"].x, g["p2"].y, g["p2"].z,
			g["type"], g["is_bridge"], g.get("regional", false), int(g.get("elev", 0)), int(g.get("oneway", 0))])
	return {"next_node": _next_node_id, "next_seg": _next_seg_id, "nodes": ns, "segments": ss}

func from_dict(d: Dictionary) -> void:
	clear()
	for n in d.get("nodes", []):
		var node := {"id": int(n[0]), "pos": Vector3(n[1], n[2], n[3]), "hw_conn": bool(n[4]), "segments": [] as Array[int]}
		if n.size() > 5 and int(n[5]) != SIG_AUTO:
			node["sig_mode"] = int(n[5])
		nodes[node["id"]] = node
	for g in d.get("segments", []):
		var sid := int(g[0])
		var a := int(g[1])
		var b := int(g[2])
		if not nodes.has(a) or not nodes.has(b):
			continue
		var seg := {"id": sid, "start_id": a, "end_id": b, "p1": Vector3(g[3], g[4], g[5]), "p2": Vector3(g[6], g[7], g[8]),
			"type": int(g[9]), "is_bridge": bool(g[10]), "length": 0.0, "traffic": 0.0, "congestion": 0.0,
			"elev": int(g[12]) if g.size() > 12 else 0}
		if g.size() > 13 and int(g[13]) != 0:
			seg["oneway"] = int(g[13])
		if bool(g[11]):
			seg["regional"] = true
		segments[sid] = seg
		nodes[a]["segments"].append(sid)
		nodes[b]["segments"].append(sid)
		_index_seg_later.append(seg)
	for seg in _index_seg_later:
		_make_poly(seg)
		_index_seg(seg, true)
	_index_seg_later.clear()
	_next_node_id = int(d.get("next_node", nodes.size() + 1))
	_next_seg_id = int(d.get("next_seg", segments.size() + 1))

static func half_total_width(road_type: int) -> float:
	var sp: Dictionary = ROAD_SPECS[road_type]
	return sp["asphalt_w"] * 0.5 + sp["sidewalk_w"]

# Highest ground under a ground-level road's full width at centre point c (right = horizontal unit vector).
# Roads sit at least 0.16 m above this, so terrain on a cross-slope never pokes through the asphalt edges.
static func ground_under(road_type: int, c: Vector3, right: Vector3) -> float:
	var hw := half_total_width(road_type) * 0.95
	var g := maxf(TerrainField.sample_height(c.x, c.z), TerrainField.WATER_LEVEL)   # never below the water surface
	for s in [-1.0, -0.5, 0.5, 1.0]:
		var p: Vector3 = c + right * (hw * s)
		g = maxf(g, TerrainField.sample_height(p.x, p.z))
	return g

# Centre-line height of a ground-level road deck (asphalt top = this + 0.16)
static func deck_y(seg: Dictionary, c: Vector3, right: Vector3) -> float:
	if seg["is_bridge"] or int(seg.get("elev", 0)) != 0:
		return c.y
	return maxf(c.y, ground_under(seg["type"], c, right) + 0.16)

func find_nearest_node(pos: Vector3, snap_radius: float) -> Dictionary:
	var best: Dictionary = {}
	var best_sq: float = snap_radius * snap_radius
	for n in nodes.values():
		var p: Vector3 = n["pos"]
		var dx: float = p.x - pos.x
		var dz: float = p.z - pos.z
		var dsq: float = dx * dx + dz * dz
		if dsq <= best_sq:
			best_sq = dsq
			best = n
	return best

func _new_node(pos: Vector3, is_hw_conn: bool = false) -> Dictionary:
	var node := {
		"id": _next_node_id,
		"pos": pos,
		"hw_conn": is_hw_conn,
		"segments": [] as Array[int]
	}
	nodes[_next_node_id] = node
	_next_node_id += 1
	return node

func get_or_create_node(pos: Vector3, snap_radius: float = 12.0, is_hw_conn: bool = false) -> Dictionary:
	var existing := find_nearest_node(pos, snap_radius)
	if not existing.is_empty():
		if is_hw_conn:
			existing["hw_conn"] = true
		return existing
	return _new_node(pos, is_hw_conn)

# ---------------------------------------------------------------------------
# Curve helpers
# ---------------------------------------------------------------------------
static func controls_from_mid(p0: Vector3, p3: Vector3, curve_mid) -> Array:
	if curve_mid != null and curve_mid is Vector3:
		var m: Vector3 = curve_mid
		return [p0 + (m - p0) * (2.0 / 3.0), p3 + (m - p3) * (2.0 / 3.0)]
	return [p0.lerp(p3, 1.0 / 3.0), p0.lerp(p3, 2.0 / 3.0)]

static func split_cubic(p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, t: float) -> Array:
	var a := p0.lerp(p1, t)
	var b := p1.lerp(p2, t)
	var c := p2.lerp(p3, t)
	var ab := a.lerp(b, t)
	var bc := b.lerp(c, t)
	var m := ab.lerp(bc, t)
	return [[p0, a, ab, m], [m, bc, c, p3]]

static func _finalize_controls(p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, elev: int = 0) -> Dictionary:
	if elev < 0 or elev == 2:
		# Bored tunnel / grade alignment: straight grade between the end nodes, independent of the terrain
		return {"p1": Vector3(p1.x, lerpf(p0.y, p3.y, 1.0 / 3.0), p1.z), "p2": Vector3(p2.x, lerpf(p0.y, p3.y, 2.0 / 3.0), p2.z), "is_bridge": false}
	if elev == 1:
		# Viaduct: base line follows the terrain/water surface, the deck is lifted in sample_pos()
		return {"p1": Vector3(p1.x, maxf(TerrainField.sample_height(p1.x, p1.z), TerrainField.WATER_LEVEL) + 0.25, p1.z),
			"p2": Vector3(p2.x, maxf(TerrainField.sample_height(p2.x, p2.z), TerrainField.WATER_LEVEL) + 0.25, p2.z), "is_bridge": false}
	# Auto-detect river crossings and arch the bridge deck gracefully above water. Only a real crossing
	# (18 m+ of open water) becomes a bridge; a road that just clips the bank stays on the ground.
	var span := water_span(p0, p1, p2, p3)
	var crosses_water := span >= 18.0
	var q1 := p1
	var q2 := p2
	if crosses_water:
		var clear: float = clampf(span * 0.08, 5.0, TerrainField.BRIDGE_CLEARANCE)   # short bridges: lower deck, gentler ramps
		var peak_y: float = maxf(maxf(p0.y, p3.y), TerrainField.WATER_LEVEL) + clear
		q1.y = maxf(q1.y, peak_y)
		q2.y = maxf(q2.y, peak_y)
	else:
		# a short crossing (culvert / small bridge) keeps the road a little above the water, not on its surface
		q1.y = maxf(TerrainField.sample_height(q1.x, q1.z), TerrainField.WATER_LEVEL + (1.2 if span > 0.0 else 0.0)) + 0.25
		q2.y = maxf(TerrainField.sample_height(q2.x, q2.z), TerrainField.WATER_LEVEL + (1.2 if span > 0.0 else 0.0)) + 0.25
	return {"p1": q1, "p2": q2, "is_bridge": crosses_water}

# Metres of open water under a Bezier road (sampled every ~4 m)
static func water_span(p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3) -> float:
	var chord := Vector2(p3.x - p0.x, p3.z - p0.z).length()
	var n := clampi(int(chord / 4.0), 12, 400)
	var wet := 0
	for i in range(1, n):
		var sp: Vector3 = eval_cubic(p0, p1, p2, p3, float(i) / float(n))
		if TerrainField.sample_height(sp.x, sp.z) < TerrainField.WATER_LEVEL + 0.6:
			wet += 1
	return chord * float(wet) / float(n)

static func is_water(p: Vector3) -> bool:
	return TerrainField.sample_height(p.x, p.z) < TerrainField.WATER_LEVEL + 0.3

func _bucket_range(r: Rect2) -> Array:
	return [Vector2i(int(floor(r.position.x / SEG_BUCKET)), int(floor(r.position.y / SEG_BUCKET))),
		Vector2i(int(floor(r.end.x / SEG_BUCKET)), int(floor(r.end.y / SEG_BUCKET)))]

func _index_seg(seg: Dictionary, add: bool) -> void:
	var br := _bucket_range((seg["aabb"] as Rect2).grow(24.0))
	for bx in range(br[0].x, br[1].x + 1):
		for bz in range(br[0].y, br[1].y + 1):
			var k := Vector2i(bx, bz)
			if add:
				if not _seg_buckets.has(k):
					_seg_buckets[k] = []
				_seg_buckets[k].append(seg["id"])
			elif _seg_buckets.has(k):
				_seg_buckets[k].erase(seg["id"])

# Segments whose AABB may intersect the rectangle
func segments_near(r: Rect2) -> Array:
	var out: Array = []
	var seen: Dictionary = {}
	var br := _bucket_range(r)
	for bx in range(br[0].x, br[1].x + 1):
		for bz in range(br[0].y, br[1].y + 1):
			var k := Vector2i(bx, bz)
			if not _seg_buckets.has(k):
				continue
			for sid in _seg_buckets[k]:
				if not seen.has(sid) and segments.has(sid):
					seen[sid] = true
					out.append(segments[sid])
	return out

const GRADE_MAX: float = 0.06   # 6 % motorway grade

# Graded motorway target height: hug the ground over gentle relief, bridge valleys deeper than ~3 m,
# tunnel under ridges more than ~8 m above the straight grade line (p.y)
static func _grade_target(p: Vector3) -> float:
	var gy := maxf(TerrainField.sample_height(p.x, p.z), TerrainField.WATER_LEVEL + 0.6) + 0.25
	var dl := gy - p.y
	var a := smoothstep(8.0, 16.0, dl) if dl > 0.0 else smoothstep(3.0, 8.0, -dl)
	return lerpf(gy, p.y, a)

# Precomputes the vertical profile of a graded motorway segment with a bounded grade (no steep ramps)
func _build_grade_profile(seg: Dictionary) -> void:
	var p0: Vector3 = nodes[seg["start_id"]]["pos"]
	var p3: Vector3 = nodes[seg["end_id"]]["pos"]
	var L := estimate_length(p0, seg["p1"], seg["p2"], p3, 16)
	var n := clampi(int(L / 8.0), 16, 400)
	var ds := L / float(n)
	var tgt := PackedFloat32Array()
	tgt.resize(n + 1)
	for i in range(n + 1):
		tgt[i] = _grade_target(eval_cubic(p0, seg["p1"], seg["p2"], p3, float(i) / float(n)))
	tgt[0] = p0.y
	tgt[n] = p3.y
	# Steeper end-to-end climbs than the design grade use the smallest grade that still connects the ends
	var g := maxf(GRADE_MAX, absf(p3.y - p0.y) / maxf(L, 1.0) * 1.2) * ds
	var f := tgt.duplicate()
	for i in range(1, n + 1):
		f[i] = clampf(tgt[i], f[i - 1] - g, f[i - 1] + g)
	var b := f.duplicate()
	b[n] = p3.y
	for i in range(n - 1, -1, -1):
		b[i] = clampf(f[i], b[i + 1] - g, b[i + 1] + g)
	b[0] = p0.y
	# Never leave the deck just below the surface (it would vanish without a portal): lift shallow cuts onto
	# the ground, then smooth those lifts with a slightly steeper local grade
	var gyv := PackedFloat32Array()
	gyv.resize(n + 1)
	for i in range(n + 1):
		var q := eval_cubic(p0, seg["p1"], seg["p2"], p3, float(i) / float(n))
		gyv[i] = maxf(TerrainField.sample_height(q.x, q.z), TerrainField.WATER_LEVEL + 0.6) + 0.25
		var cut := gyv[i] - b[i]
		if cut > 0.0 and cut < 4.0:
			b[i] = gyv[i]
	var g2 := g * 1.6
	for i in range(1, n + 1):
		b[i] = maxf(b[i], b[i - 1] - g2)
	for i in range(n - 1, -1, -1):
		b[i] = maxf(b[i], b[i + 1] - g2)
	b[0] = p0.y
	b[n] = p3.y
	seg["gprof"] = b

func _make_poly(seg: Dictionary) -> void:
	var p0: Vector3 = nodes[seg["start_id"]]["pos"]
	var p3: Vector3 = nodes[seg["end_id"]]["pos"]
	if int(seg.get("elev", 0)) == 2:
		_build_grade_profile(seg)
	var poly := PackedVector3Array()
	var minx := INF; var maxx := -INF; var minz := INF; var maxz := -INF
	var length := 0.0
	var prev := p0
	var chord := Vector2(p3.x - p0.x, p3.z - p0.z).length()
	seg["length"] = maxf(chord, 1.0)
	for i in range(POLY_SAMPLES + 1):
		var p := _pos_at(seg, float(i) / float(POLY_SAMPLES))
		poly.append(p)
		if i > 0:
			length += prev.distance_to(p)
		prev = p
		minx = minf(minx, p.x); maxx = maxf(maxx, p.x)
		minz = minf(minz, p.z); maxz = maxf(maxz, p.z)
	seg["poly"] = poly
	seg.erase("_lc")   # lane pose cache is rebuilt lazily
	seg["length"] = length
	seg["aabb"] = Rect2(minx, minz, maxx - minx, maxz - minz)

func _add_raw_segment(n_start: Dictionary, n_end: Dictionary, p1: Vector3, p2: Vector3, road_type: int, is_bridge: bool, elev: int = 0) -> Dictionary:
	var seg := {
		"id": _next_seg_id,
		"start_id": n_start["id"],
		"end_id": n_end["id"],
		"p1": p1,
		"p2": p2,
		"type": road_type,
		"is_bridge": is_bridge,
		"elev": elev,
		"length": 0.0,
		"traffic": 0.0,
		"congestion": 0.0
	}
	var def_ow := int(ROAD_SPECS[road_type].get("default_oneway", 0))
	if def_ow != 0:
		seg["oneway"] = def_ow
	segments[_next_seg_id] = seg
	n_start["segments"].append(_next_seg_id)
	n_end["segments"].append(_next_seg_id)
	_next_seg_id += 1
	_make_poly(seg)
	_index_seg(seg, true)
	return seg

func _existing_between(a: Dictionary, b: Dictionary) -> Dictionary:
	for sid in a["segments"]:
		if segments.has(sid):
			var ex: Dictionary = segments[sid]
			if (ex["start_id"] == a["id"] and ex["end_id"] == b["id"]) or (ex["start_id"] == b["id"] and ex["end_id"] == a["id"]):
				return ex
	return {}

# Simple node-to-node segment (used by scripted demo layouts)
func add_segment(start_pos: Vector3, end_pos: Vector3, road_type: int, curve_mid = null, snap_radius: float = 12.0, elev: int = 0) -> Dictionary:
	var n_start := get_or_create_node(start_pos, snap_radius)
	var n_end := get_or_create_node(end_pos, snap_radius)
	if n_start["id"] == n_end["id"]:
		return {}
	var ex := _existing_between(n_start, n_end)
	if not ex.is_empty():
		ex["type"] = road_type
		return ex
	var p0: Vector3 = n_start["pos"]
	var p3: Vector3 = n_end["pos"]
	var c := controls_from_mid(p0, p3, curve_mid)
	var fin := _finalize_controls(p0, c[0], c[1], p3, elev)
	var s := _add_raw_segment(n_start, n_end, fin["p1"], fin["p2"], road_type, fin["is_bridge"], elev)
	if elev != 0:
		_refresh_ramps([n_start["id"], n_end["id"]])
	return s

# ---------------------------------------------------------------------------
# Undo support: plain copies of segments / nodes, re-inserted later with their original ids
# ---------------------------------------------------------------------------
static func seg_record(seg: Dictionary) -> Dictionary:
	return {"id": seg["id"], "start_id": seg["start_id"], "end_id": seg["end_id"], "p1": seg["p1"], "p2": seg["p2"],
		"type": seg["type"], "is_bridge": seg["is_bridge"], "elev": int(seg.get("elev", 0)), "oneway": int(seg.get("oneway", 0)),
		"regional": bool(seg.get("regional", false))}

static func node_record(node: Dictionary) -> Dictionary:
	return {"id": node["id"], "pos": node["pos"], "hw_conn": node["hw_conn"], "sig_mode": int(node.get("sig_mode", SIG_AUTO))}

func restore_node(rec: Dictionary) -> Dictionary:
	var nid: int = rec["id"]
	if nodes.has(nid):
		return nodes[nid]
	var node := {"id": nid, "pos": rec["pos"], "hw_conn": rec["hw_conn"], "segments": [] as Array[int]}
	if int(rec.get("sig_mode", SIG_AUTO)) != SIG_AUTO:
		node["sig_mode"] = int(rec["sig_mode"])
	nodes[nid] = node
	_next_node_id = maxi(_next_node_id, nid + 1)
	return node

# Both end nodes must exist (restore_node them first)
func restore_segment(rec: Dictionary) -> Dictionary:
	var sid: int = rec["id"]
	if segments.has(sid):
		return segments[sid]
	if not nodes.has(rec["start_id"]) or not nodes.has(rec["end_id"]):
		return {}
	var seg := {"id": sid, "start_id": rec["start_id"], "end_id": rec["end_id"], "p1": rec["p1"], "p2": rec["p2"],
		"type": rec["type"], "is_bridge": rec["is_bridge"], "elev": rec["elev"], "length": 0.0, "traffic": 0.0, "congestion": 0.0}
	if int(rec.get("oneway", 0)) != 0:
		seg["oneway"] = int(rec["oneway"])
	if rec.get("regional", false):
		seg["regional"] = true
	segments[sid] = seg
	nodes[seg["start_id"]]["segments"].append(sid)
	nodes[seg["end_id"]]["segments"].append(sid)
	_next_seg_id = maxi(_next_seg_id, sid + 1)
	_make_poly(seg)
	_index_seg(seg, true)
	return seg

func refresh_ramps(node_ids: Array) -> void:
	_refresh_ramps(node_ids)

func remove_segment(seg_id: int) -> void:
	if not segments.has(seg_id):
		return
	var seg: Dictionary = segments[seg_id]
	_index_seg(seg, false)
	for nid in [seg["start_id"], seg["end_id"]]:
		if nodes.has(nid):
			var arr: Array = nodes[nid]["segments"]
			arr.erase(seg_id)
			if arr.is_empty() and not nodes[nid]["hw_conn"]:
				nodes.erase(nid)
	segments.erase(seg_id)

# Splits a segment at curve parameter t, returns the new middle node. Out param `created` collects new seg ids.
func split_segment(seg_id: int, t: float, created: Array = []) -> Dictionary:
	var seg: Dictionary = segments[seg_id]
	var na: Dictionary = nodes[seg["start_id"]]
	var nb: Dictionary = nodes[seg["end_id"]]
	var halves := split_cubic(na["pos"], seg["p1"], seg["p2"], nb["pos"], clampf(t, 0.02, 0.98))
	var mid_pos: Vector3 = halves[0][3]
	var rtype: int = seg["type"]
	var bridge: bool = seg["is_bridge"]
	var elev: int = int(seg.get("elev", 0))
	var regional: bool = seg.get("regional", false)
	remove_segment(seg_id)
	# remove_segment may erase endpoint nodes if they become empty — re-add them if needed
	if not nodes.has(na["id"]):
		nodes[na["id"]] = na
	if not nodes.has(nb["id"]):
		nodes[nb["id"]] = nb
	var nm := _new_node(mid_pos)
	if elev != 0:
		mid_pos = Vector3(mid_pos.x, halves[0][3].y, mid_pos.z)
		nm["pos"] = mid_pos
	var s1 := _add_raw_segment(na, nm, halves[0][1], halves[0][2], rtype, bridge, elev)
	var s2 := _add_raw_segment(nm, nb, halves[1][1], halves[1][2], rtype, bridge, elev)
	if regional:
		s1["regional"] = true
		s2["regional"] = true
	created.append(s1["id"])
	created.append(s2["id"])
	return nm

# Closest point on any segment within radius (XZ). Returns {seg_id, t, pos, dist} or {}.
func nearest_on_segments(pos: Vector3, radius: float, exclude: Array = []) -> Dictionary:
	var best: Dictionary = {}
	var best_d := radius
	var p2 := Vector2(pos.x, pos.z)
	for seg in segments_near(Rect2(p2 - Vector2(radius, radius), Vector2(radius, radius) * 2.0)):
		if exclude.has(seg["id"]):
			continue
		var bb: Rect2 = seg["aabb"]
		if not bb.grow(radius).has_point(p2):
			continue
		var poly: PackedVector3Array = seg["poly"]
		for i in range(poly.size() - 1):
			var a := Vector2(poly[i].x, poly[i].z)
			var b := Vector2(poly[i + 1].x, poly[i + 1].z)
			var ab := b - a
			var l2 := ab.length_squared()
			var u := 0.0 if l2 < 1e-6 else clampf((p2 - a).dot(ab) / l2, 0.0, 1.0)
			var q := a + ab * u
			var d := q.distance_to(p2)
			if d < best_d:
				best_d = d
				var t := (float(i) + u) / float(POLY_SAMPLES)
				best = {"seg_id": seg["id"], "t": t, "pos": sample_pos(seg, t), "dist": d}
	return best

static func _seg_intersect_2d(a: Vector2, b: Vector2, c: Vector2, d: Vector2) -> Vector2:
	# returns (u, v) params on ab and cd, or (-1,-1) when no proper intersection
	var r := b - a
	var s := d - c
	var den := r.x * s.y - r.y * s.x
	if absf(den) < 1e-6:
		return Vector2(-1, -1)
	var ca := c - a
	var u := (ca.x * s.y - ca.y * s.x) / den
	var v := (ca.x * r.y - ca.y * r.x) / den
	if u < 0.0 or u > 1.0 or v < 0.0 or v > 1.0:
		return Vector2(-1, -1)
	return Vector2(u, v)

# Finds where a prospective curve crosses existing segments (excluding endpoints handled by snapping)
func find_crossings(p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, is_bridge: bool, elev: int = 0) -> Array:
	var res: Array = []
	var n := 28
	var pts: Array[Vector3] = []
	var minx := INF; var maxx := -INF; var minz := INF; var maxz := -INF
	for i in range(n + 1):
		var p := eval_cubic(p0, p1, p2, p3, float(i) / float(n))
		pts.append(p)
		minx = minf(minx, p.x); maxx = maxf(maxx, p.x); minz = minf(minz, p.z); maxz = maxf(maxz, p.z)
	var bb := Rect2(minx, minz, maxx - minx, maxz - minz).grow(2.0)
	for seg in segments_near(bb):
		if not bb.intersects(seg["aabb"]):
			continue
		var poly: PackedVector3Array = seg["poly"]
		for i in range(n):
			var a := Vector2(pts[i].x, pts[i].z)
			var b := Vector2(pts[i + 1].x, pts[i + 1].z)
			for j in range(poly.size() - 1):
				var uv := _seg_intersect_2d(a, b, Vector2(poly[j].x, poly[j].z), Vector2(poly[j + 1].x, poly[j + 1].z))
				if uv.x < 0.0:
					continue
				var t_new := (float(i) + uv.x) / float(n)
				var t_old := (float(j) + uv.y) / float(POLY_SAMPLES)
				var y_new := pts[i].lerp(pts[i + 1], uv.x).y
				var y_old := poly[j].lerp(poly[j + 1], uv.y).y
				# Grade-separated (bridge over road) -> no junction
				var se: int = int(seg.get("elev", 0))
				var at_grade: bool = (elev == 0 or elev == 2) and (se == 0 or se == 2)
				if absf(y_new - y_old) > 4.5 or (is_bridge != seg["is_bridge"]) or not at_grade:
					continue
				res.append({"seg_id": seg["id"], "t_new": t_new, "t_old": t_old})
	res.sort_custom(func(x, y): return x["t_new"] < y["t_new"])
	return res

# Resolves a world point into a node: existing node, a split of an existing segment, or a new node.
func _resolve_endpoint(pos: Vector3, snap_node: float, snap_seg: float, created: Array, elev: int = 0) -> Dictionary:
	var near := find_nearest_node(pos, snap_node)
	if not near.is_empty():
		return near
	# Only join roads on the same level (or surface roads, which become ramps)
	var excl: Array = []
	var p2 := Vector2(pos.x, pos.z)
	var reach := snap_seg + 12.0
	for sg in segments_near(Rect2(p2 - Vector2(reach, reach), Vector2(reach, reach) * 2.0)):
		if not joinable(int(sg.get("elev", 0)), elev):
			excl.append(sg["id"])
	var on := nearest_on_segments(pos, reach, excl)
	# Clicking anywhere on a wide road (e.g. a 6-lane motorway edge) joins it
	if not on.is_empty() and on["dist"] > maxf(snap_seg, half_total_width(segments[on["seg_id"]]["type"]) + 3.0):
		on = {}
	if not on.is_empty():
		var seg: Dictionary = segments[on["seg_id"]]
		var t: float = on["t"]
		var seg_len: float = seg["length"]
		if t * seg_len < snap_node:
			return nodes[seg["start_id"]]
		if (1.0 - t) * seg_len < snap_node:
			return nodes[seg["end_id"]]
		return split_segment(on["seg_id"], t, created)
	return _new_node(pos)

# Full road-building pipeline: snaps endpoints to nodes/segments (T-junctions), splits on crossings (X-junctions)
# and builds the chain of new pieces. Returns {"created": [seg ids], "removed": [seg ids]}.
func build_road(start_pos: Vector3, end_pos: Vector3, road_type: int, curve_mid = null, elev: int = 0) -> Dictionary:
	var created: Array = []
	var before := segments.keys()
	var snap_seg: float = half_total_width(road_type) + 3.0
	var n_start := _resolve_endpoint(start_pos, 10.0, snap_seg, created, elev)
	var n_end := _resolve_endpoint(end_pos, 10.0, snap_seg, created, elev)
	if n_start["id"] == n_end["id"]:
		return _diff(before, created)
	var p0: Vector3 = n_start["pos"]
	var p3: Vector3 = n_end["pos"]
	if Vector2(p0.x - p3.x, p0.z - p3.z).length() < MIN_PIECE_LEN:
		return _diff(before, created)
	var c := controls_from_mid(p0, p3, curve_mid)
	var fin := _finalize_controls(p0, c[0], c[1], p3, elev)

	# Split existing roads at crossings
	var chain_nodes: Array = [n_start]
	var chain_t: Array = [0.0]
	var total_len := estimate_length(p0, fin["p1"], fin["p2"], p3, 20)
	for cr in find_crossings(p0, fin["p1"], fin["p2"], p3, fin["is_bridge"], elev):
		var tn: float = cr["t_new"]
		if tn * total_len < MIN_PIECE_LEN or (1.0 - tn) * total_len < MIN_PIECE_LEN:
			continue
		if (tn - chain_t[chain_t.size() - 1]) * total_len < MIN_PIECE_LEN:
			continue
		if not segments.has(cr["seg_id"]):
			continue
		var oseg: Dictionary = segments[cr["seg_id"]]
		var to: float = cr["t_old"]
		var node: Dictionary
		if to * oseg["length"] < 8.0:
			node = nodes[oseg["start_id"]]
		elif (1.0 - to) * oseg["length"] < 8.0:
			node = nodes[oseg["end_id"]]
		else:
			node = split_segment(cr["seg_id"], to, created)
		if node["id"] == n_start["id"] or node["id"] == n_end["id"]:
			continue
		chain_nodes.append(node)
		chain_t.append(tn)
	chain_nodes.append(n_end)
	chain_t.append(1.0)

	# Build pieces along the new curve
	var rem := [p0, fin["p1"], fin["p2"], p3]
	var rem_t0 := 0.0
	for i in range(1, chain_nodes.size()):
		var a: Dictionary = chain_nodes[i - 1]
		var b: Dictionary = chain_nodes[i]
		var piece: Array
		if i == chain_nodes.size() - 1:
			piece = rem
		else:
			var local_t: float = (chain_t[i] - rem_t0) / maxf(1e-4, 1.0 - rem_t0)
			var halves := split_cubic(rem[0], rem[1], rem[2], rem[3], local_t)
			piece = halves[0]
			rem = halves[1]
			rem_t0 = chain_t[i]
		if a["id"] == b["id"]:
			continue
		var ex := _existing_between(a, b)
		if not ex.is_empty():
			ex["type"] = road_type
			created.append(ex["id"])
			continue
		var q0: Vector3 = a["pos"]
		var q3: Vector3 = b["pos"]
		var off0: Vector3 = q0 - piece[0]
		var off3: Vector3 = q3 - piece[3]
		var q1: Vector3 = piece[1] + off0
		var q2: Vector3 = piece[2] + off3
		var f2 := _finalize_controls(q0, q1, q2, q3, elev)
		var s := _add_raw_segment(a, b, f2["p1"], f2["p2"], road_type, f2["is_bridge"], elev)
		created.append(s["id"])
	var touched: Array = []
	for sid in created:
		if segments.has(sid):
			touched.append(segments[sid]["start_id"])
			touched.append(segments[sid]["end_id"])
	_refresh_ramps(touched)
	return _diff(before, created)

# Ramp shapes depend on what meets at each end, so re-sample raised/sunk segments around these nodes
func _refresh_ramps(node_ids: Array) -> void:
	var done: Dictionary = {}
	for nid in node_ids:
		if not nodes.has(nid):
			continue
		for sid in nodes[nid]["segments"]:
			if done.has(sid) or not segments.has(sid):
				continue
			done[sid] = true
			var sg: Dictionary = segments[sid]
			if int(sg.get("elev", 0)) != 0:
				_index_seg(sg, false)
				_make_poly(sg)
				_index_seg(sg, true)

# Surface roads (0) and graded motorways (2) meet at grade; viaducts and tunnels only join their own level or surface roads
static func joinable(existing: int, new_elev: int) -> bool:
	var a := 0 if existing == 2 else existing
	var b := 0 if new_elev == 2 else new_elev
	return a == 0 or a == b

# True when every segment meeting at the node shares this elevation (an elevated/tunnel junction, no ramp)
func node_level_full(nid: int, elev: int) -> bool:
	if not nodes.has(nid):
		return false
	var segs: Array = nodes[nid]["segments"]
	if segs.size() < 2:
		return false   # loose ends ramp back down to grade
	for sid in segs:
		if segments.has(sid) and int(segments[sid].get("elev", 0)) != elev:
			return false
	return true

# Height of a viaduct above its base line: ramps down to grade at ends that meet surface roads
func deck_lift(seg: Dictionary, t: float) -> float:
	var L: float = maxf(8.0, seg.get("length", 60.0))
	var rl: float = minf(70.0, L * 0.45)
	var a := 1.0 if node_level_full(seg["start_id"], 1) else smoothstep(0.0, 1.0, t * L / rl)
	var b := 1.0 if node_level_full(seg["end_id"], 1) else smoothstep(0.0, 1.0, (1.0 - t) * L / rl)
	return ELEV_HEIGHT * a * b

func _pos_at(seg: Dictionary, t: float) -> Vector3:
	var p0: Vector3 = nodes[seg["start_id"]]["pos"]
	var p3: Vector3 = nodes[seg["end_id"]]["pos"]
	var tc := clampf(t, 0.0, 1.0)
	var p := eval_cubic(p0, seg["p1"], seg["p2"], p3, tc)
	var ev: int = int(seg.get("elev", 0))
	if ev == 1:
		var base := maxf(maxf(p.y, TerrainField.sample_height(p.x, p.z) + 0.25), TerrainField.WATER_LEVEL + 0.25)
		p.y = base + deck_lift(seg, tc)
	elif ev == 2:
		var prof: PackedFloat32Array = seg.get("gprof", PackedFloat32Array())
		if prof.size() >= 2:
			var f := tc * float(prof.size() - 1)
			var i0 := mini(int(f), prof.size() - 2)
			p.y = lerpf(prof[i0], prof[i0 + 1], f - float(i0))
		else:
			p.y = _grade_target(p)
	elif ev < 0:
		# Tunnels stay at grade on the approaches and dive to the bored grade line once the hill rises
		var gy := TerrainField.sample_height(p.x, p.z) + 0.25
		var depth := gy - p.y
		p.y = minf(gy, lerpf(gy, p.y, smoothstep(2.5, 9.0, depth)))
	return p

func _diff(before: Array, created: Array) -> Dictionary:
	var removed: Array = []
	for sid in before:
		if not segments.has(sid):
			removed.append(sid)
	var alive: Array = []
	for sid in created:
		if segments.has(sid) and not alive.has(sid):
			alive.append(sid)
	return {"created": alive, "removed": removed}

func preview_cost(start_pos: Vector3, end_pos: Vector3, road_type: int, curve_mid = null, elev: int = 0) -> int:
	var c := controls_from_mid(start_pos, end_pos, curve_mid)
	var l := estimate_length(start_pos, c[0], c[1], end_pos, 16)
	var spec: Dictionary = ROAD_SPECS[road_type]
	var cm: float = ELEV_COST_MUL[elev]
	return maxi(spec["cost_10m"], int(l / 10.0 * spec["cost_10m"] * cm))

func distance_to_roads(pos: Vector3, max_d: float = 60.0) -> float:
	var on := nearest_on_segments(pos, max_d)
	return max_d if on.is_empty() else on["dist"]

func sample_pos(seg: Dictionary, t: float) -> Vector3:
	return _pos_at(seg, t)

func sample_tangent(seg: Dictionary, t: float) -> Vector3:
	var p0: Vector3 = nodes[seg["start_id"]]["pos"]
	var p3: Vector3 = nodes[seg["end_id"]]["pos"]
	var u: float = 1.0 - clampf(t, 0.0, 1.0)
	var tc: float = clampf(t, 0.0, 1.0)
	var d: Vector3 = 3.0 * u * u * (seg["p1"] - p0) + 6.0 * u * tc * (seg["p2"] - seg["p1"]) + 3.0 * tc * tc * (p3 - seg["p2"])
	return d.normalized() if d.length_squared() > 1e-6 else Vector3.FORWARD

func sample_right(seg: Dictionary, t: float) -> Vector3:
	var tan_v := sample_tangent(seg, t)
	var r := Vector3(-tan_v.z, 0.0, tan_v.x)
	return r.normalized() if r.length_squared() > 1e-6 else Vector3.RIGHT

# Arc-length -> t lookup using the cached polyline
func t_at_distance(seg: Dictionary, dist: float) -> float:
	var poly: PackedVector3Array = seg["poly"]
	var acc := 0.0
	for i in range(poly.size() - 1):
		var l := poly[i].distance_to(poly[i + 1])
		if acc + l >= dist:
			var u := 0.0 if l < 1e-5 else (dist - acc) / l
			return (float(i) + u) / float(POLY_SAMPLES)
		acc += l
	return 1.0

# Lateral offset of a lane centre from the road centre line. lane < 0 = outermost (curb) lane, e.g. buses
static func lane_offset(seg_type: int, lane: int) -> float:
	if lane >= 8:
		return -lane_offset(seg_type, lane - 8)   # one-way streets also use the other half of the road
	var spec: Dictionary = ROAD_SPECS[seg_type]
	var per_dir: int = maxi(1, int(spec["lanes"]) / 2)
	var lw: float = float(spec["asphalt_w"]) / float(spec["lanes"])
	var k: int = per_dir - 1 if lane < 0 else lane % per_dir
	return (float(k) + 0.5) * lw

func _lane_point(seg: Dictionary, eval_t: float, forward: bool, off: float) -> Vector3:
	var center: Vector3 = sample_pos(seg, eval_t)
	var tan_v: Vector3 = sample_tangent(seg, eval_t)
	var dir: Vector3 = tan_v if forward else -tan_v
	var right: Vector3 = Vector3(-dir.z, 0.0, dir.x).normalized()
	var pos := center + right * off + Vector3(0.0, 0.35, 0.0)
	if not seg["is_bridge"] and int(seg.get("elev", 0)) == 0:
		pos.y = maxf(pos.y, ground_under(seg["type"], center, right) + 0.35)   # same deck height the renderer uses
	return pos

# Position on the lane and the real travel direction (finite difference along the lane, so the body
# follows terrain-draped grades, viaduct ramps and tunnel dips instead of the raw curve tangent)
# Cached version used by moving vehicles: each (direction, lane) of a segment is sampled once into a
# ~2.5 m polyline; poses are interpolated from it (direction blends between neighbouring pieces).
func lane_pose_fast(seg: Dictionary, t: float, forward: bool, lane: int = 0) -> Dictionary:
	var lc: Dictionary = seg.get("_lc", {})
	if lc.is_empty() or int(lc["type"]) != int(seg["type"]):
		lc = {"type": seg["type"]}
		seg["_lc"] = lc
	var key := lane * 2 + (1 if forward else 0)
	var pts: PackedVector3Array = lc.get(key, PackedVector3Array())
	if pts.is_empty():
		var n := clampi(int(ceil(float(seg["length"]) / 2.5)), 8, 400)
		var off := lane_offset(seg["type"], lane)
		pts.resize(n + 1)
		for i in range(n + 1):
			var u := float(i) / float(n)
			pts[i] = _lane_point(seg, u if forward else 1.0 - u, forward, off)
		lc[key] = pts
	var m := pts.size() - 1
	var f := clampf(t, 0.0, 1.0) * float(m)
	var i0 := mini(int(f), m - 1)
	var fr := f - float(i0)
	var pos := pts[i0].lerp(pts[i0 + 1], fr)
	var d0 := pts[i0 + 1] - pts[i0]
	var dir := d0
	if fr > 0.5 and i0 + 2 <= m:
		dir = d0.lerp(pts[i0 + 2] - pts[i0 + 1], fr - 0.5)
	elif fr < 0.5 and i0 >= 1:
		dir = (pts[i0] - pts[i0 - 1]).lerp(d0, fr + 0.5)
	if dir.length_squared() < 1e-6:
		return sample_lane_pose(seg, t, forward, lane)
	return {"pos": pos, "dir": dir.normalized()}

func sample_lane_pose(seg: Dictionary, t: float, forward: bool, lane: int = 0) -> Dictionary:
	var tc := clampf(t, 0.0, 1.0)
	var off := lane_offset(seg["type"], lane)
	var step := clampf(2.0 / maxf(4.0, seg["length"]), 0.002, 0.25)   # ~2 m: front & rear axle of a car
	var eval_t: float = tc if forward else 1.0 - tc
	var pos := _lane_point(seg, eval_t, forward, off)
	var ta := clampf(tc - step, 0.0, 1.0)
	var tb := clampf(tc + step, 0.0, 1.0)
	var dir: Vector3 = _lane_point(seg, tb if forward else 1.0 - tb, forward, off) - _lane_point(seg, ta if forward else 1.0 - ta, forward, off)
	if dir.length_squared() < 1e-6:
		var tan_v := sample_tangent(seg, eval_t)
		dir = tan_v if forward else -tan_v
	return {"pos": pos, "dir": dir.normalized()}

# ---------------------------------------------------------------------------
# One-way streets & traffic signals
# ---------------------------------------------------------------------------
const SIGNAL_HALF := 10.0     # seconds each direction pair has green (last AMBER of it amber)
const SIGNAL_AMBER := 2.0
const SIGNAL_DELAY := 4.0     # expected wait used by route planning

# oneway: 0 two-way, 1 only start→end, -1 only end→start
static func can_travel(seg: Dictionary, from_start: bool) -> bool:
	if bool(seg.get("closed", false)):
		return false
	var ow: int = int(seg.get("oneway", 0))
	return ow == 0 or (ow == 1 and from_start) or (ow == -1 and not from_start)

func set_segment_closed(sid: int, closed: bool) -> void:
	if segments.has(sid):
		if closed:
			segments[sid]["closed"] = true
		else:
			segments[sid].erase("closed")

func is_segment_closed(sid: int) -> bool:
	return segments.has(sid) and bool(segments[sid].get("closed", false))

func set_oneway(sid: int, ow: int) -> void:
	if segments.has(sid):
		if ow == 0:
			segments[sid].erase("oneway")
		else:
			segments[sid]["oneway"] = ow

# Junctions of ground-level streets with sidewalks get traffic lights when they are crossroads (4+ arms)
# or involve an avenue; small 2-lane T-junctions are yield-controlled. Expressway ramps never have lights.
# The player can override this per junction (sig_mode): SIG_ON forces lights, SIG_OFF makes it a yield junction.
const SIG_AUTO := 0
const SIG_ON := 1
const SIG_OFF := 2
const SIG_MODE_NAMES := {0: "자동", 1: "신호등", 2: "비신호 (양보)"}

func signal_mode(nid: int) -> int:
	return int(nodes.get(nid, {}).get("sig_mode", SIG_AUTO))

# Only at-grade junctions of 3+ arms that are not motorway connections can be controlled
func can_control_signal(nid: int) -> bool:
	var node: Dictionary = nodes.get(nid, {})
	if node.is_empty() or node["hw_conn"] or (node["segments"] as Array).size() < 3:
		return false
	for sid in node["segments"]:
		var sg: Dictionary = segments.get(sid, {})
		if not sg.is_empty() and not sg["is_bridge"] and int(sg.get("elev", 0)) == 0 and int(sg["type"]) != RoadType.SIX_LANE_HIGHWAY:
			return true
	return false

func set_signal_mode(nid: int, mode: int) -> void:
	if not nodes.has(nid):
		return
	var node: Dictionary = nodes[nid]
	if mode == SIG_AUTO:
		node.erase("sig_mode")
	else:
		node["sig_mode"] = mode
	node.erase("_sig")
	node.erase("_grp")

# Junction (3+ arms) nearest to pos within r, or -1
func junction_near(pos: Vector3, r: float) -> int:
	var best := -1
	var best_d := r
	var p2 := Vector2(pos.x, pos.z)
	for seg in segments_near(Rect2(p2 - Vector2(r, r), Vector2(r, r) * 2.0)):
		for nid in [seg["start_id"], seg["end_id"]]:
			var node: Dictionary = nodes.get(nid, {})
			if node.is_empty() or not can_control_signal(nid):
				continue
			var d := Vector2(node["pos"].x, node["pos"].z).distance_to(p2)
			if d < best_d:
				best_d = d
				best = nid
	return best

func is_signalized(nid: int) -> bool:
	var node: Dictionary = nodes.get(nid, {})
	if node.is_empty() or node["hw_conn"]:
		return false
	var segs: Array = node["segments"]
	if segs.size() < 3:
		return false
	var mode := int(node.get("sig_mode", SIG_AUTO))
	if mode == SIG_ON:
		return true
	if mode == SIG_OFF:
		return false
	var cache: Array = node.get("_sig", [])
	if cache.size() == 2 and int(cache[0]) == _sig_key(segs):
		return bool(cache[1])
	var any_walk := false
	var big := segs.size() >= 4
	for sid in segs:
		var sg: Dictionary = segments.get(sid, {})
		if sg.is_empty():
			continue
		var sp: Dictionary = ROAD_SPECS[sg["type"]]
		if sp["sidewalks"] and not sp.get("ped_only", false) and not sg["is_bridge"] and int(sg.get("elev", 0)) == 0:
			any_walk = true
			if int(sp["lanes"]) >= 4:
				big = true
	var on := any_walk and big
	node["_sig"] = [_sig_key(segs), on]
	node.erase("_grp")
	return on

func _sig_key(segs: Array) -> int:
	var k := segs.size() * 1000003
	for s in segs:
		var sg: Dictionary = segments.get(s, {})
		k = (k * 31 + int(s) * 8 + (int(sg["type"]) if not sg.is_empty() else 7)) % 2147483647
	return k

# Distance from the junction centre back to the stop line: the junction box (widest crossing street)
# plus the crosswalk, so waiting cars stand behind the zebra rather than in the junction
func stop_offset(nid: int) -> float:
	var node: Dictionary = nodes.get(nid, {})
	if node.is_empty():
		return 5.0
	var cache: Array = node.get("_stop", [])
	var key := _sig_key(node["segments"])
	if cache.size() == 2 and int(cache[0]) == key:
		return float(cache[1])
	var w := 0.0
	var walk := false
	for sid in node["segments"]:
		var sg: Dictionary = segments.get(sid, {})
		if sg.is_empty():
			continue
		w = maxf(w, half_total_width(sg["type"]))
		if ROAD_SPECS[sg["type"]]["sidewalks"]:
			walk = true
	var off := w + (5.2 if walk else 2.0)
	node["_stop"] = [key, off]
	return off

# Which phase group (0/1) an approach belongs to: arms roughly parallel to the first arm share its phase
func signal_group(nid: int, sid: int) -> int:
	var node: Dictionary = nodes[nid]
	var grp: Dictionary = node.get("_grp", {})
	if grp.is_empty() or not grp.has(sid):
		grp = {}
		var ref := Vector2.ZERO
		for s in node["segments"]:
			var sg: Dictionary = segments.get(s, {})
			if sg.is_empty():
				continue
			var at_start: bool = sg["start_id"] == nid
			var d := sample_tangent(sg, 0.0 if at_start else 1.0)
			var v := Vector2(d.x, d.z).normalized()
			if ref == Vector2.ZERO:
				ref = v
			grp[s] = 0 if absf(v.dot(ref)) > 0.6 else 1
		node["_grp"] = grp
	return int(grp.get(sid, 0))

# True while vehicles arriving at junction nid from segment sid must wait
func signal_red(nid: int, sid: int, clock: float, half: float = SIGNAL_HALF) -> bool:
	if not is_signalized(nid):
		return false
	var ph := fposmod(clock + float(nid) * 3.7, half * 2.0)
	var green_grp := 0 if ph < half else 1
	var in_ph := fmod(ph, half)
	if signal_group(nid, sid) != green_grp:
		return true
	return in_ph > half - SIGNAL_AMBER

# Vehicle class restrictions: "service" can access every road (fire/ambulance/police/garbage),
# "bus" can use bus-only lanes but not pedestrian streets, "car" cannot enter bus-only or pedestrian streets
static func vehicle_allowed(seg: Dictionary, mode: String = "car") -> bool:
	if mode == "service":
		return true
	var sp: Dictionary = ROAD_SPECS[seg["type"]]
	if sp.get("ped_only", false):
		return false
	if sp.get("bus_only", false) and mode != "bus":
		return false
	return true

# Speed-limit & congestion-weighted A* pathfinding across Bezier road graph (binary Min-Heap, O(E log V))
func find_route(start_id: int, goal_id: int, mode: String = "car") -> Dictionary:
	if start_id == goal_id or not nodes.has(start_id) or not nodes.has(goal_id):
		return {"found": false}
	var goal_pos: Vector3 = nodes[goal_id]["pos"]
	var h0: float = nodes[start_id]["pos"].distance_to(goal_pos) / 31.0
	var heap_n: Array[int] = [start_id]
	var heap_f: Array[float] = [h0]
	var closed: Dictionary = {}
	var came_node: Dictionary = {}
	var came_seg: Dictionary = {}
	var g_score: Dictionary = {start_id: 0.0}

	var iterations := 0
	while not heap_n.is_empty() and iterations < 4000:
		# Pop min from binary heap
		var cur_id: int = heap_n[0]
		var last_i: int = heap_n.size() - 1
		if last_i > 0:
			heap_n[0] = heap_n[last_i]
			heap_f[0] = heap_f[last_i]
			heap_n.pop_back()
			heap_f.pop_back()
			var idx := 0
			var sz := heap_n.size()
			while true:
				var l := idx * 2 + 1
				var r := l + 1
				var sm := idx
				if l < sz and heap_f[l] < heap_f[sm]:
					sm = l
				if r < sz and heap_f[r] < heap_f[sm]:
					sm = r
				if sm == idx:
					break
				var tn := heap_n[idx]; heap_n[idx] = heap_n[sm]; heap_n[sm] = tn
				var tf := heap_f[idx]; heap_f[idx] = heap_f[sm]; heap_f[sm] = tf
				idx = sm
		else:
			heap_n.pop_back()
			heap_f.pop_back()

		if closed.has(cur_id):
			continue
		iterations += 1

		if cur_id == goal_id:
			var r_nodes: Array[int] = [cur_id]
			var r_segs: Array[int] = []
			var c: int = cur_id
			while c != start_id and came_node.has(c):
				r_segs.append(came_seg[c])
				c = came_node[c]
				r_nodes.append(c)
			r_nodes.reverse()
			r_segs.reverse()
			return {"found": true, "nodes": r_nodes, "segments": r_segs, "time": g_score[goal_id]}

		closed[cur_id] = true

		for sid in nodes[cur_id]["segments"]:
			if not segments.has(sid):
				continue
			var seg: Dictionary = segments[sid]
			var nb: int = seg["end_id"] if seg["start_id"] == cur_id else seg["start_id"]
			if closed.has(nb) or not nodes.has(nb):
				continue
			if not can_travel(seg, seg["start_id"] == cur_id) or not vehicle_allowed(seg, mode):
				continue
			var spec: Dictionary = ROAD_SPECS[seg["type"]]
			var penalty: float = 1.0 + maxf(0.0, seg["congestion"]) * 1.4
			var cost: float = (seg["length"] / maxf(4.0, spec["speed"])) * penalty
			# waiting at the far junction: signals cost about half a red phase, other junctions a little
			if nb != goal_id:
				cost += SIGNAL_DELAY if is_signalized(nb) else (0.8 if nodes[nb]["segments"].size() >= 3 else 0.0)
			var tent_g: float = g_score[cur_id] + cost
			if not g_score.has(nb) or tent_g < g_score[nb]:
				came_node[nb] = cur_id
				came_seg[nb] = sid
				g_score[nb] = tent_g
				var nf: float = tent_g + nodes[nb]["pos"].distance_to(goal_pos) / 31.0
				# Push into binary heap
				var pi: int = heap_n.size()
				heap_n.append(nb)
				heap_f.append(nf)
				while pi > 0:
					var par: int = (pi - 1) >> 1
					if heap_f[pi] < heap_f[par]:
						var tn := heap_n[pi]; heap_n[pi] = heap_n[par]; heap_n[par] = tn
						var tf := heap_f[pi]; heap_f[pi] = heap_f[par]; heap_f[par] = tf
						pi = par
					else:
						break

	return {"found": false}

# 90° perpendicular, 180° collinear, and nearby-parallel road guide snapping (Cities: Skylines style)
func snap_road_guide(start_pos: Vector3, cursor_pos: Vector3, snap_deg: float = 6.5) -> Dictionary:
	var dv := Vector2(cursor_pos.x - start_pos.x, cursor_pos.z - start_pos.z)
	var L := dv.length()
	if L < 4.0:
		return {"snapped": false, "pos": cursor_pos, "label": "", "guides": []}
	var cur_ang := atan2(dv.y, dv.x)
	var tol := deg_to_rad(snap_deg)
	var best_err := tol
	var best_ang := cur_ang
	var best_label := ""
	var best_ref_dir := Vector2.ZERO
	var best_ref_pt := Vector2(start_pos.x, start_pos.z)
	var found := false
	var is_parallel := false

	# 1. Check incident segments at start node or segment touching start_pos (exact 90° / 180° guides)
	var ref_dirs: Array = []   # Array of [dir: Vector2, origin: Vector2, is_local: bool]
	var near_n := find_nearest_node(start_pos, 4.0)
	if not near_n.is_empty():
		for sid in near_n["segments"]:
			if not segments.has(sid):
				continue
			var sg: Dictionary = segments[sid]
			var t := 0.0 if sg["start_id"] == near_n["id"] else 1.0
			var tan3 := sample_tangent(sg, t)
			var td := Vector2(tan3.x, tan3.z)
			if td.length_squared() > 0.01:
				ref_dirs.append([td.normalized(), Vector2(near_n["pos"].x, near_n["pos"].z), true])
	else:
		var on := nearest_on_segments(start_pos, 6.0)
		if not on.is_empty():
			var sg: Dictionary = segments[on["seg_id"]]
			var tan3 := sample_tangent(sg, float(on["t"]))
			var td := Vector2(tan3.x, tan3.z)
			if td.length_squared() > 0.01:
				ref_dirs.append([td.normalized(), Vector2(on["pos"].x, on["pos"].z), true])

	# 2. Also gather nearby ground roads within 120 m for parallel alignment guides
	var p2 := Vector2(start_pos.x, start_pos.z)
	for sg in segments_near(Rect2(p2 - Vector2(120.0, 120.0), Vector2(240.0, 240.0))):
		if int(sg.get("elev", 0)) != 0 or float(sg["length"]) < 14.0:
			continue
		var mid3 := sample_pos(sg, 0.5)
		var d2 := Vector2(mid3.x, mid3.z).distance_to(p2)
		if d2 < 12.0 or d2 > 130.0:
			continue
		var tan3 := sample_tangent(sg, 0.5)
		var td := Vector2(tan3.x, tan3.z)
		if td.length_squared() > 0.01:
			ref_dirs.append([td.normalized(), Vector2(mid3.x, mid3.z), false])

	for item in ref_dirs:
		var rd: Vector2 = item[0]
		var ro: Vector2 = item[1]
		var local: bool = bool(item[2])
		var base_ang := atan2(rd.y, rd.x)
		var offsets: Array = [0.0, PI * 0.5, PI, -PI * 0.5] if local else [0.0, PI]
		for k in range(offsets.size()):
			var cand: float = base_ang + float(offsets[k])
			var err := absf(angle_difference(cur_ang, cand))
			# Slight preference for direct connected-road guides over distant parallel ones
			var eff_err := err + (0.0 if local else 0.02)
			if err < tol and eff_err < best_err:
				best_err = eff_err
				best_ang = cand
				best_ref_dir = rd
				best_ref_pt = ro
				found = true
				is_parallel = not local
				if local:
					best_label = "일직선 180°" if (k == 0 or k == 2) else "직각 90°"
				else:
					best_label = "평행 정렬"

	if not found:
		return {"snapped": false, "pos": cursor_pos, "label": "", "guides": []}

	var snap_L := maxf(16.0, round(L / 16.0) * 16.0)
	var dir2 := Vector2(cos(best_ang), sin(best_ang))
	var out_x := start_pos.x + dir2.x * snap_L
	var out_z := start_pos.z + dir2.y * snap_L
	var out_pos := Vector3(out_x, TerrainField.sample_height(out_x, out_z) + 0.22, out_z)

	# Build crisp 3D guide segments: cyan for active axis, soft blue for reference axis / parallel spacing
	var guides: Array = []
	var cyan := Color(0.25, 0.90, 1.0, 0.92)
	var soft := Color(0.35, 0.72, 1.0, 0.65)
	var ext := snap_L + 36.0
	var g_a := Vector3(start_pos.x - dir2.x * 24.0, TerrainField.sample_height(start_pos.x - dir2.x * 24.0, start_pos.z - dir2.y * 24.0) + 0.65, start_pos.z - dir2.y * 24.0)
	var g_b := Vector3(start_pos.x + dir2.x * ext, TerrainField.sample_height(start_pos.x + dir2.x * ext, start_pos.z + dir2.y * ext) + 0.65, start_pos.z + dir2.y * ext)
	guides.append([g_a, g_b, cyan])
	if not is_parallel:
		var r_a := Vector3(start_pos.x - best_ref_dir.x * 48.0, TerrainField.sample_height(start_pos.x - best_ref_dir.x * 48.0, start_pos.z - best_ref_dir.y * 48.0) + 0.65, start_pos.z - best_ref_dir.y * 48.0)
		var r_b := Vector3(start_pos.x + best_ref_dir.x * 48.0, TerrainField.sample_height(start_pos.x + best_ref_dir.x * 48.0, start_pos.z + best_ref_dir.y * 48.0) + 0.65, start_pos.z + best_ref_dir.y * 48.0)
		guides.append([r_a, r_b, soft])
	else:
		# Perpendicular spacing guide from start_pos to the parallel reference road
		var rel := Vector2(start_pos.x, start_pos.z) - best_ref_pt
		var proj := rel.dot(best_ref_dir)
		var foot := best_ref_pt + best_ref_dir * proj
		var sep := foot.distance_to(Vector2(start_pos.x, start_pos.z))
		if sep >= 14.0 and sep <= 130.0:
			best_label = "평행 정렬 (간격 %dm)" % int(round(sep))
			var f3 := Vector3(foot.x, TerrainField.sample_height(foot.x, foot.y) + 0.65, foot.y)
			var s3 := Vector3(start_pos.x, TerrainField.sample_height(start_pos.x, start_pos.z) + 0.65, start_pos.z)
			guides.append([f3, s3, soft])
	return {"snapped": true, "pos": out_pos, "label": best_label, "guides": guides}

static func eval_cubic(p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, t: float) -> Vector3:
	var u: float = 1.0 - t
	return (u * u * u) * p0 + (3.0 * u * u * t) * p1 + (3.0 * u * t * t) * p2 + (t * t * t) * p3

static func estimate_length(p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, samples: int = 20) -> float:
	var length: float = 0.0
	var prev: Vector3 = p0
	for i in range(1, samples + 1):
		var cur := eval_cubic(p0, p1, p2, p3, float(i) / float(samples))
		length += prev.distance_to(cur)
		prev = cur
	return length
