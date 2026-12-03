class_name UtilityNet
extends RefCounted

# Utility networks (기반시설망).
# - Distribution lines and water/sewer mains run along every road, so buildings tap the network of the road
#   they stand on. Separate road networks are separate grids.
# - Plants far from any road, or isolated road networks, are tied in with drawn lines:
#   송전선 (power transmission) and 광역 상수도관 (water main).
# - Power: each grid balances its own production and demand.
# - Water: each network balances its own supply, and water pressure only reaches WATER_REACH metres of pipe
#   from a pump or from a 배수지 (service reservoir) on a network a pump feeds.
# - Sewage: treatment plants collect sewage within SEWER_REACH metres of road from them.

const LINK_R := 90.0          # a building taps the roadside network within this distance
const WATER_REACH := 2400.0
const SEWER_REACH := 3200.0
const GARBAGE_REACH := 4000.0   # garbage trucks serve this far by road from a landfill / incinerator
const END_SNAP := 40.0        # line endpoint snapping (to buildings / roads / other lines)
const MAX_LEN := 4000.0
const KINDS := {
	"power": {"name": "송전선", "cost_m": 3.0, "upkeep_km": 4.0, "ms": 0},
	"water": {"name": "광역 상수도관", "cost_m": 5.0, "upkeep_km": 6.0, "ms": 0}
}

var lines: Array = []        # [{id, kind, a: Vector3, b: Vector3}]
var reach: float = 1.0       # service reach multiplier (real-scale maps spread a city over a larger area)

func water_reach() -> float:
	return WATER_REACH * reach

func sewer_reach() -> float:
	return SEWER_REACH * reach

func garbage_reach() -> float:
	return GARBAGE_REACH * reach
var next_id: int = 1
var version: int = 0         # bumps whenever results change (buildings re-read their network data)
var lines_version: int = 0   # bumps when lines change (renderer)

# results of the last rebuild
var _proot: Dictionary = {}     # key -> power root
var _wroot: Dictionary = {}     # key -> water root
var _wdist: Dictionary = {}     # key -> metres of main from the nearest supplied source
var _sdist: Dictionary = {}     # key -> metres of road from the nearest sewage plant
var _gdist: Dictionary = {}     # key -> metres of road from the nearest garbage facility
var _acc: Dictionary = {}       # bid -> [seg_id, t] or [] (no road in reach)
var _acc_sig: String = ""
var _sig: String = ""

func clear() -> void:
	lines.clear()
	next_id = 1
	lines_version += 1
	_sig = ""

func to_dict() -> Dictionary:
	var out: Array = []
	for l in lines:
		out.append([l["id"], l["kind"], l["a"].x, l["a"].y, l["a"].z, l["b"].x, l["b"].y, l["b"].z])
	return {"next_id": next_id, "lines": out}

func from_dict(d: Dictionary) -> void:
	clear()
	next_id = int(d.get("next_id", 1))
	for e in d.get("lines", []):
		lines.append({"id": int(e[0]), "kind": str(e[1]), "a": Vector3(e[2], e[3], e[4]), "b": Vector3(e[5], e[6], e[7])})

static func line_cost(kind: String, a: Vector3, b: Vector3) -> int:
	return int(ceil(Vector2(a.x - b.x, a.z - b.z).length() * float(KINDS[kind]["cost_m"])))

func daily_upkeep() -> int:
	var s := 0.0
	for l in lines:
		s += Vector2(l["a"].x - l["b"].x, l["a"].z - l["b"].z).length() / 1000.0 * float(KINDS[l["kind"]]["upkeep_km"])
	return int(round(s))

func add_line(kind: String, a: Vector3, b: Vector3) -> Dictionary:
	var l := {"id": next_id, "kind": kind, "a": a, "b": b}
	next_id += 1
	lines.append(l)
	lines_version += 1
	_sig = ""
	return l

func remove_line(id: int) -> bool:
	for i in range(lines.size()):
		if int(lines[i]["id"]) == id:
			lines.remove_at(i)
			lines_version += 1
			_sig = ""
			return true
	return false

# Nearest line to a point (for bulldozing), {} if none within r
func line_near(p: Vector3, r: float) -> Dictionary:
	var best: Dictionary = {}
	var bd := r
	for l in lines:
		var d := Geometry2D.get_closest_point_to_segment(Vector2(p.x, p.z), Vector2(l["a"].x, l["a"].z), Vector2(l["b"].x, l["b"].z)).distance_to(Vector2(p.x, p.z))
		if d < bd:
			bd = d
			best = l
	return best

# ---------------------------------------------------------------------------
# Network solve
# ---------------------------------------------------------------------------
static func _bkey(bid: int) -> int:
	return -bid

static func _lkey(lid: int, end: int) -> int:
	return -(10000000 + lid * 2 + end)

func _find(p: Dictionary, x: int) -> int:
	var r := x
	while p.has(r) and int(p[r]) != r:
		r = int(p[r])
	# path compression
	var c := x
	while p.has(c) and int(p[c]) != r:
		var n: int = p[c]
		p[c] = r
		c = n
	return r

func _union(p: Dictionary, a: int, b: int) -> void:
	if not p.has(a): p[a] = a
	if not p.has(b): p[b] = b
	var ra := _find(p, a)
	var rb := _find(p, b)
	if ra != rb:
		p[ra] = rb

static func is_utility_type(t: String) -> bool:
	var sp: Dictionary = CitySimulation.BUILDING_SPECS[t]
	return float(sp["pow"]) > 0.0 or float(sp["wat"]) > 0.0 or sp.has("sew") or sp.has("gar") or sp.get("reservoir", false)

# Road access of a building: nearest road within LINK_R (cached while the road network is unchanged)
func access_of(sim: CitySimulation, b: Dictionary) -> Array:
	var bid: int = b["id"]
	if _acc.has(bid):
		var a: Array = _acc[bid]
		if a.is_empty() or sim.roads.segments.has(int(a[0])):
			return a
	# zoned lots face the road their zoning cells belong to
	var cl: Array = b.get("cells", [])
	if not cl.is_empty() and sim.zones.cells.has(cl[0]):
		var sid: int = int(sim.zones.cells[cl[0]]["seg_id"])
		if sim.roads.segments.has(sid):
			_acc[bid] = [sid, 0.5]
			return _acc[bid]
	var reach := LINK_R + maxf(float(b["w"]), float(b["d"])) * 0.5
	var on := sim.roads.nearest_on_segments(b["pos"], reach)
	var res: Array = [] if on.is_empty() else [int(on["seg_id"]), float(on["t"])]
	_acc[bid] = res
	return res

# Largest building half-size (cached per building count)
var _mh_n: int = -1
var _mh: float = 0.0
func _max_half(sim: CitySimulation) -> float:
	if _mh_n != sim.buildings.size():
		_mh_n = sim.buildings.size()
		_mh = 0.0
		for b in sim.buildings:
			_mh = maxf(_mh, maxf(float(b["w"]), float(b["d"])) * 0.5)
	return _mh

# Resolves a line endpoint to graph keys. Priority: a plant / facility (within END_SNAP), a road,
# another line's endpoint, then any building the point lies on.
func _resolve(sim: CitySimulation, p: Vector3, self_id: int, kind: String) -> Array:
	var best_d := INF
	var best: Array = []
	var inside: Array = []
	# only buildings whose footprint can reach within END_SNAP (spatial index; a metropolis has tens of thousands)
	for b in sim.buildings_near(p, END_SNAP + _max_half(sim)):
		var bp: Vector3 = b["pos"]
		var d := Vector2(bp.x - p.x, bp.z - p.z).length() - maxf(float(b["w"]), float(b["d"])) * 0.5
		if d >= END_SNAP:
			continue
		if not b["zoned"] and d < best_d:
			best_d = d
			best = [_bkey(int(b["id"])), 0.0]
		elif b["zoned"] and d < 0.0 and inside.is_empty():
			inside = [_bkey(int(b["id"])), 0.0]
	if not best.is_empty():
		return [best]
	var on := sim.roads.nearest_on_segments(p, END_SNAP)
	if not on.is_empty():
		var sg: Dictionary = sim.roads.segments[on["seg_id"]]
		var t: float = on["t"]
		return [[int(sg["start_id"]), t * float(sg["length"])], [int(sg["end_id"]), (1.0 - t) * float(sg["length"])]]
	if not inside.is_empty():
		return [inside]
	for l in lines:
		if int(l["id"]) == self_id or l["kind"] != kind:
			continue
		for e in range(2):
			var q: Vector3 = l["a"] if e == 0 else l["b"]
			if Vector2(q.x - p.x, q.z - p.z).length() < END_SNAP:
				return [[_lkey(int(l["id"]), e), 0.0]]
	return []

func endpoint_target(sim: CitySimulation, p: Vector3, kind: String) -> String:
	var r := _resolve(sim, p, -1, kind)
	if r.is_empty():
		return ""
	var k: int = r[0][0]
	if k > 0:
		return "road"
	if k > -10000000:
		return "building"
	return "line"

func _sig_of(sim: CitySimulation) -> String:
	var n := 0
	var s := 0
	for b in sim.buildings:
		if not b["zoned"]:
			n += 1
			s += int(b["id"]) * (2 if b["status"] == "active" else 1)
	return "%d|%d|%d|%d|%d|%.2f" % [sim.roads._next_seg_id, sim.roads.segments.size(), lines_version, n, s, reach]

# Rebuilds the networks if anything they depend on changed. Returns true when results changed.
func update(sim: CitySimulation) -> bool:
	var sig := _sig_of(sim)
	if sig == _sig:
		return false
	_sig = sig
	var rsig := "%d|%d" % [sim.roads._next_seg_id, sim.roads.segments.size()]
	if rsig != _acc_sig:
		_acc.clear()
		_acc_sig = rsig
	_solve(sim)
	version += 1
	return true

func _solve(sim: CitySimulation) -> void:
	var roads := sim.roads
	var base: Dictionary = {}
	var adj: Dictionary = {}          # water graph: key -> [[nbr, w], ...]
	var sadj: Dictionary = {}         # sewer graph (roads only)
	for sg in roads.segments.values():
		var a: int = sg["start_id"]
		var b: int = sg["end_id"]
		_union(base, a, b)
		_edge(adj, a, b, float(sg["length"]))
		_edge(sadj, a, b, float(sg["length"]))
	for n in roads.nodes.keys():
		if not base.has(int(n)):
			base[int(n)] = int(n)
	# utility buildings join the network of the road they stand on
	var pumps: Array = []
	var reservoirs: Array = []
	var plants: Array = []
	var dumps: Array = []
	# line endpoints that land on a zoned building make it a graph member too
	var touched: Dictionary = {}
	var resolved: Array = []
	for l in lines:
		var ends: Array = []
		for e in range(2):
			var tg := _resolve(sim, l["a"] if e == 0 else l["b"], int(l["id"]), l["kind"])
			ends.append(tg)
			for t in tg:
				if int(t[0]) < 0 and int(t[0]) > -10000000:
					touched[-int(t[0])] = true
		resolved.append(ends)
	for bl in sim.buildings:
		if bl["zoned"] and not touched.has(int(bl["id"])):
			continue
		var k := _bkey(int(bl["id"]))
		if not base.has(k):
			base[k] = k
		var acc := access_of(sim, bl)
		var sp0: Dictionary = CitySimulation.BUILDING_SPECS[bl["type"]]
		if acc.is_empty() and sp0.has("gar"):
			# garbage trucks reach a remote landfill over its own service drive
			var on := sim.roads.nearest_on_segments(bl["pos"], 1000.0)
			if not on.is_empty():
				var sgd: Dictionary = roads.segments[on["seg_id"]]
				var td: float = on["t"]
				_edge(sadj, k, int(sgd["start_id"]), td * float(sgd["length"]) + float(on["dist"]))
				_edge(sadj, k, int(sgd["end_id"]), (1.0 - td) * float(sgd["length"]) + float(on["dist"]))
		if not acc.is_empty():
			var sg: Dictionary = roads.segments[acc[0]]
			var t: float = acc[1]
			_union(base, k, int(sg["start_id"]))
			_edge(adj, k, int(sg["start_id"]), t * float(sg["length"]))
			_edge(adj, k, int(sg["end_id"]), (1.0 - t) * float(sg["length"]))
			_edge(sadj, k, int(sg["start_id"]), t * float(sg["length"]))
			_edge(sadj, k, int(sg["end_id"]), (1.0 - t) * float(sg["length"]))
		var on: bool = bl["status"] == "active"
		if not on:
			continue
		var sp: Dictionary = CitySimulation.BUILDING_SPECS[bl["type"]]
		if float(sp["wat"]) > 0.0:
			pumps.append(k)
		if sp.get("reservoir", false):
			reservoirs.append(k)
		if sp.has("sew"):
			plants.append(k)
		if sp.has("gar"):
			dumps.append(k)
	# garbage trucks use roads only (before water mains join the sewer graph)
	var gsrc: Dictionary = {}
	for k in dumps:
		gsrc[k] = 0.0
	_gdist = _dijkstra(sadj, gsrc, garbage_reach() * 1.5)
	var pw := base.duplicate()
	var wt := base.duplicate()
	for li in range(lines.size()):
		var l: Dictionary = lines[li]
		var p: Dictionary = pw if l["kind"] == "power" else wt
		var ka := _lkey(int(l["id"]), 0)
		var kb := _lkey(int(l["id"]), 1)
		_union(p, ka, kb)
		var ln := Vector2(l["a"].x - l["b"].x, l["a"].z - l["b"].z).length()
		if l["kind"] == "water":
			_edge(adj, ka, kb, ln)
			_edge(sadj, ka, kb, ln)   # sewer mains are laid alongside water mains
		for e in range(2):
			var ke := ka if e == 0 else kb
			for tgt in resolved[li][e]:
				_union(p, ke, int(tgt[0]))
				if l["kind"] == "water":
					_edge(adj, ke, int(tgt[0]), float(tgt[1]))
					_edge(sadj, ke, int(tgt[0]), float(tgt[1]))
	_proot.clear()
	_wroot.clear()
	for k in pw.keys():
		_proot[k] = _find(pw, int(k))
	for k in wt.keys():
		_wroot[k] = _find(wt, int(k))
	# water pressure comes from pumps and from reservoirs (배수지) on a network that has a pump feeding it
	var srcs: Dictionary = {}
	var fed: Dictionary = {}
	for k in pumps:
		srcs[k] = 0.0
		fed[_wroot.get(k, k)] = true
	for k in reservoirs:
		if fed.has(_wroot.get(k, k)):
			srcs[k] = 0.0
	_wdist = _dijkstra(adj, srcs, water_reach() * 4.0)
	var ssrc: Dictionary = {}
	for k in plants:
		ssrc[k] = 0.0
	_sdist = _dijkstra(sadj, ssrc, sewer_reach() * 2.0)

static func _edge(adj: Dictionary, a: int, b: int, w: float) -> void:
	if not adj.has(a): adj[a] = []
	if not adj.has(b): adj[b] = []
	adj[a].append([b, w])
	adj[b].append([a, w])

# Multi-source Dijkstra with a binary heap of [dist, key]
static func _dijkstra(adj: Dictionary, srcs: Dictionary, cap: float) -> Dictionary:
	var dist: Dictionary = {}
	var heap: Array = []
	for k in srcs.keys():
		dist[k] = float(srcs[k])
		_hpush(heap, [float(srcs[k]), int(k)])
	while not heap.is_empty():
		var top: Array = _hpop(heap)
		var d: float = top[0]
		var u: int = top[1]
		if d > float(dist.get(u, INF)) or d > cap:
			continue
		for e in adj.get(u, []):
			var v: int = e[0]
			var nd: float = d + float(e[1])
			if nd < float(dist.get(v, INF)):
				dist[v] = nd
				_hpush(heap, [nd, v])
	return dist

static func _hpush(h: Array, item: Array) -> void:
	h.append(item)
	var i := h.size() - 1
	while i > 0:
		var p := (i - 1) / 2
		if float(h[p][0]) <= float(item[0]):
			break
		h[i] = h[p]
		i = p
	h[i] = item

static func _hpop(h: Array) -> Array:
	var top: Array = h[0]
	var last: Array = h.pop_back()
	if h.is_empty():
		return top
	var i := 0
	var n := h.size()
	while true:
		var l := i * 2 + 1
		if l >= n:
			break
		var c := l
		if l + 1 < n and float(h[l + 1][0]) < float(h[l][0]):
			c = l + 1
		if float(h[c][0]) >= float(last[0]):
			break
		h[i] = h[c]
		i = c
	h[i] = last
	return top

# Per-building lookups. Power/water grid id (0 = not on any network) and distances along the network.
func assign(sim: CitySimulation, b: Dictionary) -> void:
	b["uv"] = version
	var k := _bkey(int(b["id"]))
	var acc := access_of(sim, b)
	if _proot.has(k):
		# utility buildings and line-tied buildings are graph members themselves
		b["pg"] = int(_proot[k])
		b["wg"] = int(_wroot.get(k, k))
		b["wd"] = float(_wdist.get(k, INF))
		b["sd"] = float(_sdist.get(k, INF))
		b["gd"] = float(_gdist.get(k, INF))
		return
	if acc.is_empty():
		b["pg"] = 0
		b["wg"] = 0
		b["wd"] = INF
		b["sd"] = INF
		b["gd"] = INF
		return
	var sg: Dictionary = sim.roads.segments[acc[0]]
	var t: float = acc[1]
	var a: int = sg["start_id"]
	var e: int = sg["end_id"]
	var ln: float = sg["length"]
	b["pg"] = int(_proot.get(a, a))
	b["wg"] = int(_wroot.get(a, a))
	b["wd"] = minf(float(_wdist.get(a, INF)) + t * ln, float(_wdist.get(e, INF)) + (1.0 - t) * ln)
	b["sd"] = minf(float(_sdist.get(a, INF)) + t * ln, float(_sdist.get(e, INF)) + (1.0 - t) * ln)
	b["gd"] = minf(float(_gdist.get(a, INF)) + t * ln, float(_gdist.get(e, INF)) + (1.0 - t) * ln)

# Facilities standing far from any road (demo city, saves before v1.8): tie them to the nearest road
func auto_link(sim: CitySimulation) -> int:
	var n := 0
	for b in sim.buildings:
		if b["zoned"] or exempt(b) or not access_of(sim, b).is_empty():
			continue
		if link_building(sim, b, MAX_LEN) >= 0:
			n += 1
	return n

# Lays the service lines a road-less facility needs to the nearest road within max_d.
# Returns their cost, or -1 when no road is close enough.
func link_building(sim: CitySimulation, b: Dictionary, max_d: float) -> int:
	var cost := 0
	if true:
		var on := sim.roads.nearest_on_segments(b["pos"], max_d)
		if on.is_empty():
			return -1
		var sp: Dictionary = CitySimulation.BUILDING_SPECS[b["type"]]
		var tgt: Vector3 = on["pos"]
		var off := Vector3.ZERO
		if float(sp["pow"]) != 0.0:
			add_line("power", b["pos"], tgt)
			cost += line_cost("power", b["pos"], tgt)
			off = (tgt - b["pos"]).cross(Vector3.UP).normalized() * 6.0
		if float(sp["wat"]) != 0.0 or sp.has("sew"):
			add_line("water", b["pos"] + off, tgt + off)
			cost += line_cost("water", b["pos"], tgt)
	return cost

# Underground stations draw from the metro system's own supply
static func exempt(b: Dictionary) -> bool:
	# transit stops, and the skyline across the river on real-city maps (another city serves those)
	return CitySimulation.BUILDING_SPECS[b["type"]].has("transit") or bool(b.get("decor", false))
