class_name ServiceFleet
extends RefCounted

# City service vehicles that actually drive the road network:
# - 소방차: dispatched from the nearest fire station with a free engine when a building catches fire.
#   How long it takes to arrive decides how much of the building is saved.
# - 구급차: emergency calls from homes; slow or missing ambulances make the neighbourhood unhappy.
# - 순찰차: police cars patrol the streets around their station.
# - 청소차: garbage trucks shuttle between neighbourhoods and the landfill / incinerator.
# - 화물차: cargo trucks carry goods factory → shops, and import/export through the highway
#   (via a 화물 터미널 when there is one). They load the roads like real trucks.

const EMERGENCY_SPEED := 2.6     # sirens: faster than traffic, congestion hurts less
const SERVICE_SPEED := 1.15
const CARGO_SPEED := 0.9
const UNITS := {"fire": 2, "hospital": 4, "police": 2, "landfill": 2, "incinerator": 3}
const KIND_OF := {"fire": "fire", "hospital": "ambulance", "police": "police", "landfill": "garbage", "incinerator": "garbage"}
const FIRE_WORK := 4.0
const EMS_WORK := 3.0
const EMS_BAD_RESP := 45.0       # seconds; slower than this is a failed call
const CARGO_WEIGHT := 3.0        # one cargo truck loads a road like this many simulated cars

var units: Array = []
var max_units: int = 120
var _st_cache: Dictionary = {}
var _st_cache_n: int = -1
var _gate_cache: Array = []
var _gate_cache_sig := Vector2i(-1, -1)
var _next_id: int = 1000000
var _ems_acc: float = 0.0
var _patrol_acc: float = 0.0
var _cargo_acc: float = 0.0
var stats := {"fire_calls": 0, "fire_resp_sum": 0.0, "fire_resp_n": 0, "fire_unreached": 0,
	"ems_calls": 0, "ems_resp_sum": 0.0, "ems_resp_n": 0, "ems_failed": 0, "cargo_trips": 0}

func clear() -> void:
	units.clear()
	_ems_acc = 0.0
	_st_cache.clear()
	_st_cache_n = -1
	_gate_cache.clear()
	_gate_cache_sig = Vector2i(-1, -1)
	for k in stats.keys():
		stats[k] = 0 if stats[k] is int else 0.0

func avg(kind: String) -> float:
	var n := int(stats.get(kind + "_resp_n", 0))
	return float(stats.get(kind + "_resp_sum", 0.0)) / float(n) if n > 0 else 0.0

func busy_units(home_id: int) -> int:
	var n := 0
	for u in units:
		if int(u["home"]) == home_id:
			n += 1
	return n

# Vehicles a station may run: its base fleet scaled by the service budget (at least one)
static func unit_cap(sim: CitySimulation, btype: String) -> int:
	return maxi(1, int(round(float(UNITS[btype]) * sim.budget_eff(CitySimulation.budget_cat(btype)))))

func count(svc: String) -> int:
	var n := 0
	for u in units:
		if u["svc"] == svc:
			n += 1
	return n

# ---------------------------------------------------------------------------
# Routing helpers
# ---------------------------------------------------------------------------
# Road node a building is reached from (nearest end of its access road), -1 if none.
# Facilities away from the roads have their own service drive to the nearest road (up to 1 km).
static func node_of(sim: CitySimulation, b: Dictionary) -> int:
	var acc := sim.util.access_of(sim, b)
	if acc.is_empty():
		if b["zoned"]:
			return -1
		var on := sim.roads.nearest_on_segments(b["pos"], 1000.0)
		if on.is_empty():
			return -1
		acc = [int(on["seg_id"]), float(on["t"])]
	var sg: Dictionary = sim.roads.segments[acc[0]]
	return int(sg["start_id"]) if float(acc[1]) < 0.5 else int(sg["end_id"])

func _make_unit(sim: CitySimulation, svc: String, home: int, from_n: int, to_n: int) -> Dictionary:
	var u := {"id": _next_id, "svc": svc, "home": home, "target": -1, "phase": "out", "work_t": 0.0, "age": 0.0,
		"nodes": [from_n], "segs": [], "idx": 0, "seg_id": -1, "forward": true, "t": 0.0, "lane": 0,
		"pos": sim.roads.nodes[from_n]["pos"], "dir": Vector3.FORWARD, "color_idx": 0, "is_truck": svc == "cargo" or svc == "garbage"}
	_next_id += 1
	if not _set_route(sim, u, from_n, to_n):
		return {}
	return u

# Returns false when there is no route. A zero-length trip (same node) is a valid, already finished route.
func _set_route(sim: CitySimulation, u: Dictionary, from_n: int, to_n: int) -> bool:
	u["idx"] = 0
	u["t"] = 0.0
	if from_n == to_n:
		u["nodes"] = [from_n]
		u["segs"] = []
		u["seg_id"] = -1
		u["pos"] = sim.roads.nodes[from_n]["pos"]
		return true
	var r := sim.roads.find_route(from_n, to_n, "service")
	if not r["found"] or (r["segments"] as Array).is_empty():
		return false
	u["nodes"] = r["nodes"]
	u["segs"] = r["segments"]
	u["seg_id"] = r["segments"][0]
	u["forward"] = sim.roads.segments[u["seg_id"]]["start_id"] == r["nodes"][0]
	return true

static func route_time(sim: CitySimulation, from_n: int, to_n: int) -> float:
	if from_n == to_n:
		return 0.0
	var r := sim.roads.find_route(from_n, to_n, "service")
	return float(r["time"]) if r["found"] else INF

# Moves a unit along its route; returns true when it has reached the end
func _advance(sim: CitySimulation, u: Dictionary, dt: float, mult: float, weight: float) -> bool:
	var segs: Array = u["segs"]
	if segs.is_empty():
		return true
	while true:
		var sid: int = u["seg_id"]
		if not sim.roads.segments.has(sid):
			return true
		var seg: Dictionary = sim.roads.segments[sid]
		sim.add_traffic(int(seg["id"]), weight)
		var spec: Dictionary = RoadNetwork.ROAD_SPECS[seg["type"]]
		var cong_k := 0.45 if mult < 2.0 else 0.15
		var spd: float = float(spec["speed"]) * mult * maxf(0.30, 1.0 - float(seg["congestion"]) * cong_k)
		var t_prev: float = u["t"]
		u["t"] = float(u["t"]) + spd * dt / maxf(4.0, float(seg["length"]))
		# everyone but emergency vehicles stops at red lights before driving on to the next street
		if mult < 2.0 and int(u["idx"]) + 1 < segs.size():
			var nxt: int = int(u["nodes"][int(u["idx"]) + 1])
			var t_stop := maxf(0.05, 1.0 - sim.roads.stop_offset(nxt) / maxf(8.0, float(seg["length"])))
			if t_prev <= t_stop and float(u["t"]) > t_stop and sim.roads.signal_red(nxt, sid, sim.sig_clock, sim.signal_half()):
				u["t"] = t_stop
		if float(u["t"]) < 1.0:
			var pose := sim.roads.lane_pose_fast(seg, u["t"], u["forward"], int(u["lane"]) + (8 if int(seg.get("oneway", 0)) != 0 and int(u["id"]) % 2 == 1 else 0))
			u["pos"] = pose["pos"]
			u["dir"] = pose["dir"]
			return false
		# carry the leftover onto the next segment
		var over: float = (float(u["t"]) - 1.0) * maxf(4.0, float(seg["length"])) / maxf(0.1, spd)
		u["idx"] = int(u["idx"]) + 1
		if int(u["idx"]) >= segs.size():
			var pe := sim.roads.lane_pose_fast(seg, 1.0, u["forward"], int(u["lane"]))
			u["pos"] = pe["pos"]
			u["t"] = 1.0
			return true
		u["seg_id"] = segs[u["idx"]]
		if not sim.roads.segments.has(u["seg_id"]):
			return true
		u["forward"] = sim.roads.segments[u["seg_id"]]["start_id"] == u["nodes"][u["idx"]]
		u["t"] = 0.0
		dt = over
	return true

func _end_node(u: Dictionary) -> int:
	var ns: Array = u["nodes"]
	return int(ns[ns.size() - 1])

# ---------------------------------------------------------------------------
# Dispatch
# ---------------------------------------------------------------------------
# Picks the station of `btype` with a free unit and the shortest drive to node `to_n`
func _stations_of(sim: CitySimulation, btype: String) -> Array:
	if _st_cache_n != sim.buildings.size():
		_st_cache.clear()
		_st_cache_n = sim.buildings.size()
		for b in sim.buildings:
			var t: String = b["type"]
			if t == "fire" or t == "hospital" or t == "police" or t == "landfill" or t == "incinerator" or t == "cargo_terminal":
				if not _st_cache.has(t):
					_st_cache[t] = []
				(_st_cache[t] as Array).append(b)
	return _st_cache.get(btype, [])

func _cached_gates(sim: CitySimulation) -> Array:
	var sig := Vector2i(sim.roads.nodes.size(), sim.roads._next_node_id)
	if sig != _gate_cache_sig:
		_gate_cache_sig = sig
		_gate_cache.clear()
		for nid in sim.roads.nodes.keys():
			if sim.roads.nodes[nid].get("hw_conn", false):
				_gate_cache.append(int(nid))
	return _gate_cache

func _nearest_station(sim: CitySimulation, btype: String, to_n: int) -> Array:
	var cands: Array = []
	for st in _stations_of(sim, btype):
		if st["status"] != "active":
			continue
		if busy_units(int(st["id"])) >= unit_cap(sim, btype):
			continue
		var sn := node_of(sim, st)
		if sn < 0:
			continue
		var p0: Vector3 = sim.roads.nodes[sn]["pos"]
		var p1: Vector3 = sim.roads.nodes[to_n]["pos"]
		cands.append([Vector2(p0.x - p1.x, p0.z - p1.z).length(), st, sn])
	cands.sort_custom(func(a, b): return float(a[0]) < float(b[0]))
	var best: Array = []
	var best_t := INF
	for i in range(mini(3, cands.size())):
		var tt := route_time(sim, int(cands[i][2]), to_n)
		if tt < best_t:
			best_t = tt
			best = [cands[i][1], cands[i][2], tt]
	return best

func dispatch_fire(sim: CitySimulation, b: Dictionary) -> bool:
	stats["fire_calls"] = int(stats["fire_calls"]) + 1
	var tn := node_of(sim, b)
	if tn < 0:
		stats["fire_unreached"] = int(stats["fire_unreached"]) + 1
		return false
	var st := _nearest_station(sim, "fire", tn)
	if st.is_empty():
		stats["fire_unreached"] = int(stats["fire_unreached"]) + 1
		return false
	var u := _make_unit(sim, "fire", int(st[0]["id"]), int(st[1]), tn)
	if u.is_empty():
		return false
	u["target"] = int(b["id"])
	units.append(u)
	b["fire_unit"] = int(u["id"])
	b["resp_t"] = 0.0
	return true

func _ems_call(sim: CitySimulation) -> void:
	var homes: Array = []
	for i in range(12):
		var b: Dictionary = sim.buildings[sim.rng.randi_range(0, sim.buildings.size() - 1)]
		if b["zoned"] and b["status"] == "active" and int(b["residents"]) > 0:
			homes.append(b)
			break
	if homes.is_empty():
		return
	var b: Dictionary = homes[0]
	stats["ems_calls"] = int(stats["ems_calls"]) + 1
	var tn := node_of(sim, b)
	var st: Array = [] if tn < 0 else _nearest_station(sim, "hospital", tn)
	if st.is_empty() or float(st[2]) / EMERGENCY_SPEED > EMS_BAD_RESP * 1.5:
		stats["ems_failed"] = int(stats["ems_failed"]) + 1
		b["ems_bad"] = int(sim.state["day"])
		return
	var u := _make_unit(sim, "ambulance", int(st[0]["id"]), int(st[1]), tn)
	if u.is_empty():
		return
	u["target"] = int(b["id"])
	units.append(u)

# ---------------------------------------------------------------------------
# Per-frame update
# ---------------------------------------------------------------------------
func update(sim: CitySimulation, dt: float) -> void:
	if sim.roads.nodes.is_empty():
		units.clear()
		return
	var pop := int(sim.state["population"])
	# emergency calls: about one per 8,000 residents per day (capped on mega-cities so pathfinding stays smooth)
	_ems_acc += dt * minf(float(pop) / 8000.0, 20.0) / CitySimulation.DAY_SECONDS
	if _ems_acc >= 1.0:
		_ems_acc = fmod(_ems_acc, 1.0)
		if units.size() < max_units and count("ambulance") < mini(12, maxi(4, max_units / 3)):
			_ems_call(sim)
	_patrol_acc -= dt
	if _patrol_acc <= 0.0:
		_patrol_acc = 2.0
		_refill_fleet(sim)
		_redispatch_fires(sim)
	_cargo_acc -= dt
	if _cargo_acc <= 0.0:
		_cargo_acc = 1.0
		_spawn_cargo(sim)
	for i in range(units.size() - 1, -1, -1):
		var u: Dictionary = units[i]
		u["age"] = float(u["age"]) + dt
		if _step_unit(sim, u, dt):
			units.remove_at(i)

# Returns true when the unit is done and should be removed
func _step_unit(sim: CitySimulation, u: Dictionary, dt: float) -> bool:
	var svc: String = u["svc"]
	var home: Dictionary = sim.get_building(int(u["home"])) if int(u["home"]) > 0 else {}
	if int(u["home"]) > 0 and home.is_empty() and u["phase"] != "back":
		return true    # station demolished
	if float(u["age"]) > 600.0:
		return true    # safety net for stuck vehicles
	match u["phase"]:
		"out":
			var mult := EMERGENCY_SPEED if (svc == "fire" or svc == "ambulance") else (CARGO_SPEED if svc == "cargo" else SERVICE_SPEED)
			var w := CARGO_WEIGHT if svc == "cargo" else 1.0
			if svc == "fire" or svc == "ambulance":
				var tb := sim.get_building(int(u["target"]))
				if tb.is_empty() or (svc == "fire" and tb["status"] != "burning"):
					return _go_home(sim, u)
				if svc == "fire":
					tb["resp_t"] = float(tb.get("resp_t", 0.0)) + dt
			if _advance(sim, u, dt, mult, w):
				u["phase"] = "work"
				u["work_t"] = {"fire": FIRE_WORK, "ambulance": EMS_WORK, "garbage": 2.0, "police": 0.0, "cargo": 1.5}.get(svc, 1.0)
				if svc == "fire":
					var tb2 := sim.get_building(int(u["target"]))
					if not tb2.is_empty():
						var resp := float(tb2.get("resp_t", 0.0))
						stats["fire_resp_sum"] = float(stats["fire_resp_sum"]) + resp
						stats["fire_resp_n"] = int(stats["fire_resp_n"]) + 1
				elif svc == "ambulance":
					var resp2 := float(u["age"])
					stats["ems_resp_sum"] = float(stats["ems_resp_sum"]) + resp2
					stats["ems_resp_n"] = int(stats["ems_resp_n"]) + 1
					if resp2 > EMS_BAD_RESP:
						stats["ems_failed"] = int(stats["ems_failed"]) + 1
						var tb3 := sim.get_building(int(u["target"]))
						if not tb3.is_empty():
							tb3["ems_bad"] = int(sim.state["day"])
		"work":
			u["work_t"] = float(u["work_t"]) - dt
			if float(u["work_t"]) > 0.0:
				return false
			if svc == "fire":
				var tb := sim.get_building(int(u["target"]))
				if not tb.is_empty() and tb["status"] == "burning":
					sim.extinguish_fire(tb, float(tb.get("resp_t", 0.0)))
			if svc == "police":
				return _next_patrol(sim, u)
			if svc == "cargo" and u.has("next_leg"):
				var leg: Array = u["next_leg"]
				u.erase("next_leg")
				if _set_route(sim, u, _end_node(u), int(leg[0])):
					u["phase"] = "out"
					return false
				return true
			if svc == "cargo":
				stats["cargo_trips"] = int(stats["cargo_trips"]) + 1
				return true
			return _go_home(sim, u)
		"back":
			var bm := EMERGENCY_SPEED * 0.7 if (svc == "fire" or svc == "ambulance") else SERVICE_SPEED
			if _advance(sim, u, dt, bm, 1.0):
				if svc == "garbage" and not home.is_empty():
					# unload, then out again to another street
					var tn := _garbage_stop(sim, home)
					if tn >= 0 and _set_route(sim, u, _end_node(u), tn):
						u["phase"] = "out"
						return false
				return true
	return false

func _go_home(sim: CitySimulation, u: Dictionary) -> bool:
	var home := sim.get_building(int(u["home"]))
	if home.is_empty():
		return true
	var hn := node_of(sim, home)
	if hn < 0 or not _set_route(sim, u, _end_node(u), hn):
		return true
	u["phase"] = "back"
	return false

# ---------------------------------------------------------------------------
# Standing fleets: patrols and garbage rounds
# ---------------------------------------------------------------------------
func _refill_fleet(sim: CitySimulation) -> void:
	if units.size() >= max_units:
		return
	for t in ["police", "landfill", "incinerator"]:
		for st in _stations_of(sim, t):
			if st["status"] != "active":
				continue
			if t == "landfill" and float(st.get("fill_amt", 0.0)) >= float(CitySimulation.BUILDING_SPECS["landfill"]["gar_store"]):
				continue
			var have := busy_units(int(st["id"]))
			if have >= unit_cap(sim, t):
				continue
			var sn := node_of(sim, st)
			if sn < 0:
				continue
			var tn := _patrol_stop(sim, st) if t == "police" else _garbage_stop(sim, st)
			if tn < 0:
				continue
			var u := _make_unit(sim, KIND_OF[t], int(st["id"]), sn, tn)
			if not u.is_empty():
				u["lane"] = 0
				units.append(u)
			return   # one new vehicle per refill pass keeps the cost flat

func _patrol_stop(sim: CitySimulation, st: Dictionary) -> int:
	var r: float = float(CitySimulation.BUILDING_SPECS["police"]["radius"])
	var nids: Array = sim.roads.nodes.keys()
	for k in range(8):
		var nid: int = nids[sim.rng.randi_range(0, nids.size() - 1)]
		var p: Vector3 = sim.roads.nodes[nid]["pos"]
		if Vector2(p.x - st["pos"].x, p.z - st["pos"].z).length() < r:
			return nid
	return -1

func _next_patrol(sim: CitySimulation, u: Dictionary) -> bool:
	var home := sim.get_building(int(u["home"]))
	if home.is_empty():
		return true
	var tn := _patrol_stop(sim, home)
	if tn < 0 or not _set_route(sim, u, _end_node(u), tn):
		return _go_home(sim, u)
	u["phase"] = "out"
	return false

func _garbage_stop(sim: CitySimulation, st: Dictionary) -> int:
	for k in range(10):
		var b: Dictionary = sim.buildings[sim.rng.randi_range(0, sim.buildings.size() - 1)]
		if not b["zoned"] or b["status"] != "active":
			continue
		if float(b.get("gd", INF)) > sim.util.garbage_reach():
			continue
		var n := node_of(sim, b)
		if n >= 0:
			return n
	return -1

# A burning building whose engine vanished (station bulldozed, game loaded) gets a new one
func _redispatch_fires(sim: CitySimulation) -> void:
	var live: Dictionary = {}
	for u in units:
		if u["svc"] == "fire":
			live[int(u["id"])] = true
	for b in sim.buildings:
		if b["status"] == "burning" and not live.has(int(b.get("fire_unit", -1))) and not b.get("fire_lost", false):
			if not dispatch_fire(sim, b):
				b["fire_lost"] = true

# ---------------------------------------------------------------------------
# Cargo
# ---------------------------------------------------------------------------
func cargo_target(sim: CitySimulation) -> int:
	var flow := float(sim.state.get("goods_prod", 0.0)) + float(sim.state.get("goods_import", 0.0)) + float(sim.state.get("goods_export", 0.0))
	return clampi(int(flow / 9.0), 0, 70)

func _spawn_cargo(sim: CitySimulation) -> void:
	if units.size() >= max_units or count("cargo") >= mini(cargo_target(sim), maxi(4, max_units / 2)):
		return
	var inds: Array = []
	var coms: Array = []
	var terms: Array = []
	for i in range(30):
		var b: Dictionary = sim.buildings[sim.rng.randi_range(0, sim.buildings.size() - 1)]
		if b["status"] != "active":
			continue
		if b["type"] == "ind" and inds.size() < 2:
			inds.append(b)
		elif CitySimulation.is_com_type(b["type"]) and coms.size() < 2:
			coms.append(b)
	for b in _stations_of(sim, "cargo_terminal"):
		if b["status"] == "active":
			terms.append(b)
	var gates: Array = _cached_gates(sim)
	var imp := float(sim.state.get("goods_import", 0.0))
	var exp_ := float(sim.state.get("goods_export", 0.0))
	var loc := float(sim.state.get("goods_prod", 0.0)) - exp_
	var tot := maxf(0.01, imp + exp_ + loc)
	var roll := sim.rng.randf() * tot
	var from_n := -1
	var to_n := -1
	var via := -1
	if roll < loc and not inds.is_empty() and not coms.is_empty():
		from_n = node_of(sim, inds[0])
		to_n = node_of(sim, coms[0])
	elif roll < loc + imp and not coms.is_empty() and not gates.is_empty():
		# imports come in from the highway; with a terminal they are consolidated there first
		from_n = gates[sim.rng.randi_range(0, gates.size() - 1)]
		to_n = node_of(sim, coms[0])
		if not terms.is_empty():
			via = node_of(sim, terms[sim.rng.randi_range(0, terms.size() - 1)])
	elif not inds.is_empty() and not gates.is_empty():
		from_n = node_of(sim, inds[0])
		to_n = gates[sim.rng.randi_range(0, gates.size() - 1)]
		if not terms.is_empty():
			via = node_of(sim, terms[sim.rng.randi_range(0, terms.size() - 1)])
	if from_n < 0 or to_n < 0 or from_n == to_n:
		return
	var first := via if via >= 0 and via != from_n else to_n
	var u := _make_unit(sim, "cargo", 0, from_n, first)
	if u.is_empty():
		return
	if first != to_n:
		u["next_leg"] = [to_n]
	u["color_idx"] = sim.rng.randi_range(0, 8)
	u["lane"] = 0
	units.append(u)
