class_name TransportAnalytics
extends RefCounted

# 4-Step Macro Transport Model & Spatial Accessibility Analyzer:
#   1. Zone Generation (Districts or automatic 3x3 urban sector grid)
#   2. Gravity-Model OD Trip Distribution + Multinomial Logit Mode Choice (Car / Bus / Metro)
#   3. Shortest-Path Link Assignment + BPR Congestion (V/C ratio) & Top-10 Bottlenecks
#   4. Multi-Modal Isochrone Accessibility Analysis (Walk 10m / Transit 30m / Car 30m)

const SECTOR_NAMES := [
	"서북권", "북부권", "동북권",
	"서부권", "도심권", "동부권",
	"서남권", "남부권", "동남권"
]

const PERIOD_LABELS := {
	"daily": "일평균",
	"am_peak": "출근 첨두 (08:00)",
	"pm_peak": "퇴근 첨두 (18:00)",
	"off_peak": "비첨두 (14:00)"
}

static var _od_cache_sig: String = ""
static var _od_cache_res: Dictionary = {}

static func invalidate_cache() -> void:
	_od_cache_sig = ""
	_od_cache_res = {}

static func od_signature(sim: CitySimulation, max_assigned_pairs: int, period: String = "daily") -> String:
	return "%s|%s|%d|%d|%d|%d|%d|%d|%d|%.2f|%d|%d|%d|%d" % [
		str(sim.state.get("city_name", "")),
		period,
		int(sim.state.get("day", 0)),
		int(sim.state.get("population", 0)),
		sim.buildings.size(),
		sim.roads.segments.size(),
		sim.roads._next_seg_id,
		sim.districts.version,
		int(sim.state.get("closed_road_sid", -1)),
		float(sim.state.get("transit_fare", 1.0)),
		1 if sim.policy("transit_free") else 0,
		1 if bool(sim.state.get("signal_opt", false)) else 0,
		1 if bool(sim.state.get("bus_priority", false)) else 0,
		max_assigned_pairs
	]

static func compute_od_and_vc(sim: CitySimulation, max_assigned_pairs: int = -1, period: String = "daily") -> Dictionary:
	if not PERIOD_LABELS.has(period):
		period = "daily"
	if max_assigned_pairs <= 0:
		max_assigned_pairs = 18 if OS.has_feature("mobile") else 36
	var sig := od_signature(sim, max_assigned_pairs, period)
	if sig == _od_cache_sig and not _od_cache_res.is_empty():
		return _od_cache_res
	var zones := _build_zones(sim)
	if zones.size() < 2:
		var empty_res := {
			"period": period, "period_label": str(PERIOD_LABELS[period]),
			"zones": zones, "flows": [], "bottlenecks": [], "intersections": [], "seg_vc": {},
			"summary": {
				"period": period, "period_label": str(PERIOD_LABELS[period]),
				"total_commuters": 0, "car_share": 0.0, "bus_share": 0.0, "metro_share": 0.0,
				"avg_commute_min": 0.0, "congested_links": 0, "max_vc": 0.0,
				"avg_junction_delay_sec": 0.0, "worst_los": "A", "los_counts": {"A": 0, "B": 0, "C": 0, "D": 0, "E": 0, "F": 0}
			}
		}
		_od_cache_sig = sig
		_od_cache_res = empty_res
		return empty_res

	var total_emp := maxf(1.0, float(sim.state.get("employed", 0)))
	if total_emp <= 1.0:
		total_emp = maxf(1.0, float(sim.state.get("population", 0)) * 0.45)
	var fare: float = clampf(float(sim.state.get("transit_fare", 1.0)), 0.5, 2.0)
	if sim.policy("transit_free"):
		fare *= 0.25
	var sig_opt := bool(sim.state.get("signal_opt", false))
	var bus_prio := bool(sim.state.get("bus_priority", false))

	# Period-specific demand scaling & directional flow pattern
	var period_mult := 1.0
	var peak_factor := 0.25
	match period:
		"am_peak":
			period_mult = 1.0
			peak_factor = 0.37     # 1.48x directional AM rush concentration
		"pm_peak":
			period_mult = 0.98
			peak_factor = 0.355    # 1.42x directional PM return concentration
		"off_peak":
			period_mult = 0.58
			peak_factor = 0.16     # calm midday traffic

	var flow_factor: float = clampf(float(sim.state.get("traffic_flow", 0.85)), 0.25, 1.0)
	if sig_opt:
		flow_factor = minf(1.0, flow_factor + 0.08)
	var speed_pen := 0.84 if (period == "am_peak" or period == "pm_peak") else (1.14 if period == "off_peak" else 1.0)
	var road_speed_mps: float = 11.5 * (0.45 + 0.55 * flow_factor) * speed_pen

	# Gravity distribution (PM peak reverses Jobs -> Homes; Off-Peak mixes residential & commercial trips)
	var raw_pairs: Array = []
	var weight_sum := 0.0
	for i in range(zones.size()):
		var zi: Dictionary = zones[i]
		var orig_mass := 0.0
		if period == "pm_peak":
			orig_mass = float(zi["jobs"])
		elif period == "off_peak":
			orig_mass = float(zi["pop"]) * 0.6 + float(zi["jobs"]) * 0.4
		else:
			orig_mass = float(zi["pop"])
		if orig_mass <= 0.0:
			continue
		for j in range(zones.size()):
			var zj: Dictionary = zones[j]
			var dest_mass := 0.0
			if period == "pm_peak":
				dest_mass = float(zj["pop"])
			elif period == "off_peak":
				dest_mass = float(zj["jobs"]) * 0.7 + float(zj["pop"]) * 0.3
			else:
				dest_mass = float(zj["jobs"])
			if dest_mass <= 0.0:
				continue
			var pi: Vector3 = zi["pos"]
			var pj: Vector3 = zj["pos"]
			var dist := maxf(180.0, Vector2(pi.x - pj.x, pi.z - pj.z).length())
			var imp := pow(dist + 360.0, 1.35)
			var w: float = orig_mass * dest_mass / imp
			if i == j:
				w *= 0.45
			weight_sum += w
			raw_pairs.append({"i": i, "j": j, "w": w, "dist": dist})

	var flows: Array = []
	var tot_trips := 0.0
	var tot_car := 0.0
	var tot_bus := 0.0
	var tot_metro := 0.0
	var tot_commute_weighted := 0.0

	var bus_speed := 7.6 if bus_prio else 6.2
	var bus_wait := 6.5 if bus_prio else 8.0
	for rp in raw_pairs:
		var zi: Dictionary = zones[int(rp["i"])]
		var zj: Dictionary = zones[int(rp["j"])]
		var trips: float = total_emp * period_mult * float(rp["w"]) / maxf(1e-6, weight_sum)
		if trips < 2.0:
			continue
		var dist: float = float(rp["dist"])
		var toll_won: float = float(zi["toll"]) + float(zj["toll"])
		var t_car_min: float = (dist * 1.24 / maxf(3.0, road_speed_mps)) / 60.0 + (2.8 if sig_opt else 3.5)
		var t_bus_min: float = (dist * 1.32 / bus_speed) / 60.0 + bus_wait
		var t_metro_min: float = (dist * 1.15 / 13.8) / 60.0 + 7.5

		# Multinomial Logit utilities
		var u_car := -0.060 * t_car_min - 0.00038 * toll_won
		var has_bus := (float(zi["bus"]) > 0.10 or float(zj["bus"]) > 0.10) and not sim.bus_lines.is_empty()
		var has_metro := (float(zi["metro"]) > 0.12 and float(zj["metro"]) > 0.12) and not sim.metro_lines.is_empty()
		var u_bus := (-0.050 * t_bus_min - 0.30 * fare - (0.28 if bus_prio else 0.45)) if has_bus else -99.0
		var u_metro := (-0.038 * t_metro_min - 0.32 * fare - 0.15) if has_metro else -99.0

		var m_u := maxf(u_car, maxf(u_bus, u_metro))
		var e_car := exp(u_car - m_u)
		var e_bus := exp(u_bus - m_u) if has_bus else 0.0
		var e_metro := exp(u_metro - m_u) if has_metro else 0.0
		var denom := maxf(1e-6, e_car + e_bus + e_metro)
		var p_car := e_car / denom
		var p_bus := e_bus / denom
		var p_metro := e_metro / denom
		var avg_min := p_car * t_car_min + p_bus * t_bus_min + p_metro * t_metro_min

		tot_trips += trips
		tot_car += trips * p_car
		tot_bus += trips * p_bus
		tot_metro += trips * p_metro
		tot_commute_weighted += trips * avg_min

		if int(rp["i"]) != int(rp["j"]):
			flows.append({
				"from_id": zi["id"], "to_id": zj["id"],
				"from_name": zi["name"], "to_name": zj["name"],
				"from_pos": zi["pos"], "to_pos": zj["pos"],
				"from_nid": zi["nid"], "to_nid": zj["nid"],
				"total": int(round(trips)),
				"car": int(round(trips * p_car)),
				"bus": int(round(trips * p_bus)),
				"metro": int(round(trips * p_metro)),
				"car_share": p_car,
				"transit_share": p_bus + p_metro,
				"commute_min": snappedf(avg_min, 0.1)
			})

	flows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a["total"]) > int(b["total"]))

	# Link assignment & BPR V/C computation for top OD pairs
	var seg_vol: Dictionary = {}
	var assigned := 0
	for fl in flows:
		if assigned >= max_assigned_pairs:
			break
		var n0: int = int(fl["from_nid"])
		var n1: int = int(fl["to_nid"])
		if n0 < 0 or n1 < 0 or n0 == n1:
			continue
		var car_v: float = float(fl["car"])
		if car_v <= 0.0:
			continue
		var rt := sim.roads.find_route(n0, n1, "car")
		assigned += 1
		if bool(rt.get("found", false)):
			var segs: Array = rt["segments"]
			for sid in segs:
				seg_vol[int(sid)] = float(seg_vol.get(int(sid), 0.0)) + car_v * peak_factor

	var seg_vc: Dictionary = {}
	var bottlenecks: Array = []
	var congested_cnt := 0
	var max_vc := 0.0
	var cap_mul := 1.12 if sig_opt else 1.0

	for sid_v in sim.roads.segments.keys():
		var sid: int = int(sid_v)
		var seg: Dictionary = sim.roads.segments[sid]
		var sp: Dictionary = RoadNetwork.ROAD_SPECS[seg["type"]]
		var peak_cap: float = maxf(60.0, float(sp["capacity"]) * 14.0 * (1.30 if int(seg.get("oneway", 0)) != 0 else 1.0) * cap_mul)
		var bg_tr := float(seg.get("traffic", 0.0)) * (26.0 if (period == "am_peak" or period == "pm_peak") else (14.0 if period == "off_peak" else 22.0))
		var vol: float = float(seg_vol.get(sid, 0.0)) + bg_tr
		var vc: float = vol / peak_cap
		var closed := bool(seg.get("closed", false))
		if closed:
			vc = maxf(vc, 1.5)
		if vc <= 0.02 and not closed:
			continue
		seg_vc[sid] = vc
		if vc >= 0.85:
			congested_cnt += 1
		if vc > max_vc:
			max_vc = vc
		var mid: Vector3 = sim.roads.sample_pos(seg, 0.5)
		var rname := str(seg.get("name", ""))
		if rname == "":
			rname = "%s #%d" % [str(sp["name"]), sid]
		bottlenecks.append({
			"sid": sid,
			"name": rname,
			"vc": snappedf(vc, 0.02),
			"bpr_mul": snappedf(1.0 + 0.15 * pow(minf(vc, 2.5), 4.0), 0.02),
			"volume": int(round(vol)),
			"capacity": int(round(peak_cap)),
			"pos": mid,
			"congestion": float(seg.get("congestion", 0.0)),
			"closed": closed
		})

	bottlenecks.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["vc"]) > float(b["vc"]))
	if bottlenecks.size() > 10:
		bottlenecks.resize(10)

	# HCM Intersection Control Delay & Level of Service (LOS A~F)
	var los_data := compute_intersection_los(sim, seg_vc, sig_opt)

	var denom_tot := maxf(1.0, tot_trips)
	var out_res := {
		"period": period,
		"period_label": str(PERIOD_LABELS[period]),
		"zones": zones,
		"flows": flows,
		"bottlenecks": bottlenecks,
		"intersections": los_data["intersections"],
		"seg_vc": seg_vc,
		"summary": {
			"period": period,
			"period_label": str(PERIOD_LABELS[period]),
			"total_commuters": int(round(tot_trips)),
			"car_share": snappedf(tot_car / denom_tot, 0.001),
			"bus_share": snappedf(tot_bus / denom_tot, 0.001),
			"metro_share": snappedf(tot_metro / denom_tot, 0.001),
			"avg_commute_min": snappedf(tot_commute_weighted / denom_tot, 0.1),
			"congested_links": congested_cnt,
			"max_vc": snappedf(max_vc, 0.02),
			"avg_junction_delay_sec": los_data["avg_delay_sec"],
			"worst_los": los_data["worst_los"],
			"los_counts": los_data["los_counts"]
		}
	}
	_od_cache_sig = sig
	_od_cache_res = out_res
	return out_res

static func _los_grade(delay_sec: float) -> String:
	if delay_sec < 10.0: return "A"
	if delay_sec < 20.0: return "B"
	if delay_sec < 35.0: return "C"
	if delay_sec < 55.0: return "D"
	if delay_sec < 80.0: return "E"
	return "F"

static func compute_intersection_los(sim: CitySimulation, seg_vc: Dictionary, sig_opt: bool = false) -> Dictionary:
	var counts := {"A": 0, "B": 0, "C": 0, "D": 0, "E": 0, "F": 0}
	var list: Array = []
	var delay_sum := 0.0
	var evaluated := 0
	var worst_delay := 0.0
	const CYCLE_SEC := 90.0
	const G_OVER_C := 0.44
	const T_HOURS := 0.25
	for nid_v in sim.roads.nodes.keys():
		var nid: int = int(nid_v)
		var nd: Dictionary = sim.roads.nodes[nid]
		var segs: Array = nd.get("segments", [])
		if segs.size() < 3:
			continue
		var max_leg_vc := 0.0
		var sum_vc := 0.0
		var leg_cnt := 0
		var rname := ""
		for sid_v in segs:
			var sid: int = int(sid_v)
			if not sim.roads.segments.has(sid):
				continue
			var vc: float = float(seg_vc.get(sid, 0.0))
			if vc > max_leg_vc:
				max_leg_vc = vc
			sum_vc += vc
			leg_cnt += 1
			if rname.is_empty():
				var sn := str(sim.roads.segments[sid].get("name", ""))
				if not sn.is_empty():
					rname = sn
		if leg_cnt < 3:
			continue
		# Effective intersection degree of saturation X (weighted blend of critical & average leg)
		var x: float = clampf(max_leg_vc * 0.72 + (sum_vc / float(leg_cnt)) * 0.28, 0.04, 1.55)
		var d1: float = 0.5 * CYCLE_SEC * pow(1.0 - G_OVER_C, 2.0) / maxf(0.10, 1.0 - minf(0.98, x) * G_OVER_C)
		var cap_hr := 900.0 * float(leg_cnt) * 0.25
		var xm1 := x - 1.0
		var d2: float = 900.0 * T_HOURS * (xm1 + sqrt(xm1 * xm1 + (4.0 * x) / maxf(120.0, cap_hr * T_HOURS)))
		var delay_s: float = maxf(4.0, (d1 + maxf(0.0, d2)) * (0.76 if sig_opt else 1.0))
		var los := _los_grade(delay_s)
		counts[los] = int(counts[los]) + 1
		delay_sum += delay_s
		evaluated += 1
		if delay_s > worst_delay:
			worst_delay = delay_s
		if delay_s >= 14.0 or list.size() < 12:
			var nm := ("%s 교차로" % rname) if not rname.is_empty() else ("교차로 #%d (%d지)" % [nid, leg_cnt])
			list.append({
				"nid": nid, "name": nm, "legs": leg_cnt,
				"vc": snappedf(x, 0.02), "delay_sec": snappedf(delay_s, 0.1),
				"los": los, "pos": nd["pos"]
			})
	list.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["delay_sec"]) > float(b["delay_sec"]))
	if list.size() > 10:
		list.resize(10)
	return {
		"intersections": list,
		"los_counts": counts,
		"evaluated": evaluated,
		"avg_delay_sec": snappedf(delay_sum / float(maxi(1, evaluated)), 0.1),
		"worst_los": _los_grade(worst_delay) if evaluated > 0 else "A"
	}

static func _build_zones(sim: CitySimulation) -> Array:
	var out: Array = []
	# Prefer named Districts when at least 2 active districts exist
	var use_districts := sim.districts.list.size() >= 2
	if use_districts:
		var by_d: Dictionary = {}
		for d in sim.districts.list:
			var did: int = int(d["id"])
			by_d[did] = {"id": did, "name": str(d["name"]), "pop": 0, "jobs": 0, "sx": 0.0, "sz": 0.0, "w": 0.0,
				"metro": 0.0, "bus": 0.0, "toll": sim.districts.ordinance(did, "congestion_toll")}
		for b in sim.buildings:
			if b["status"] != "active":
				continue
			var did: int = int(b.get("did", 0))
			if not by_d.has(did):
				continue
			var z: Dictionary = by_d[did]
			var r: int = int(b.get("residents", 0))
			var j: int = int(b.get("jobs", 0))
			var wt := maxf(1.0, float(r + j))
			z["pop"] = int(z["pop"]) + r
			z["jobs"] = int(z["jobs"]) + j
			z["sx"] = float(z["sx"]) + (b["pos"] as Vector3).x * wt
			z["sz"] = float(z["sz"]) + (b["pos"] as Vector3).z * wt
			z["w"] = float(z["w"]) + wt
			z["metro"] = float(z["metro"]) + minf(1.0, sim.sample_map("metro", b["pos"])) * wt
			z["bus"] = float(z["bus"]) + minf(1.0, sim.sample_map("bus", b["pos"])) * wt
		for did in by_d.keys():
			var z: Dictionary = by_d[did]
			if int(z["pop"]) + int(z["jobs"]) <= 0:
				continue
			var wt := maxf(1.0, float(z["w"]))
			var px := float(z["sx"]) / wt
			var pz := float(z["sz"]) / wt
			var pos := Vector3(px, TerrainField.sample_height(px, pz), pz)
			var nn := sim.roads.find_nearest_node(pos, 260.0)
			out.append({
				"id": int(z["id"]), "name": str(z["name"]), "pos": pos,
				"pop": int(z["pop"]), "jobs": int(z["jobs"]),
				"metro": float(z["metro"]) / wt, "bus": float(z["bus"]) / wt,
				"toll": float(z["toll"]), "nid": int(nn.get("id", -1))
			})
		if out.size() >= 2:
			return out

	# Fallback: automatic 3x3 spatial sectors covering the developed city footprint
	out.clear()
	var min_x := INF; var max_x := -INF; var min_z := INF; var max_z := -INF
	for b in sim.buildings:
		if b["status"] != "active":
			continue
		var p: Vector3 = b["pos"]
		min_x = minf(min_x, p.x); max_x = maxf(max_x, p.x)
		min_z = minf(min_z, p.z); max_z = maxf(max_z, p.z)
	if min_x == INF:
		return out
	var span_x := maxf(120.0, max_x - min_x + 1.0)
	var span_z := maxf(120.0, max_z - min_z + 1.0)
	var buckets: Dictionary = {}
	for b in sim.buildings:
		if b["status"] != "active":
			continue
		var r: int = int(b.get("residents", 0))
		var j: int = int(b.get("jobs", 0))
		if r + j <= 0:
			continue
		var p: Vector3 = b["pos"]
		var gx := clampi(int(floor((p.x - min_x) / span_x * 3.0)), 0, 2)
		var gz := clampi(int(floor((p.z - min_z) / span_z * 3.0)), 0, 2)
		var idx := gz * 3 + gx
		if not buckets.has(idx):
			buckets[idx] = {"pop": 0, "jobs": 0, "sx": 0.0, "sz": 0.0, "w": 0.0, "metro": 0.0, "bus": 0.0, "toll": 0.0}
		var bk: Dictionary = buckets[idx]
		var wt := float(r + j)
		bk["pop"] = int(bk["pop"]) + r
		bk["jobs"] = int(bk["jobs"]) + j
		bk["sx"] = float(bk["sx"]) + p.x * wt
		bk["sz"] = float(bk["sz"]) + p.z * wt
		bk["w"] = float(bk["w"]) + wt
		bk["metro"] = float(bk["metro"]) + minf(1.0, sim.sample_map("metro", p)) * wt
		bk["bus"] = float(bk["bus"]) + minf(1.0, sim.sample_map("bus", p)) * wt
		var did: int = int(b.get("did", 0))
		if did > 0:
			bk["toll"] = maxf(float(bk["toll"]), sim.districts.ordinance(did, "congestion_toll"))
	for idx in buckets.keys():
		var bk: Dictionary = buckets[idx]
		var wt := maxf(1.0, float(bk["w"]))
		var px := float(bk["sx"]) / wt
		var pz := float(bk["sz"]) / wt
		var pos := Vector3(px, TerrainField.sample_height(px, pz), pz)
		var nn := sim.roads.find_nearest_node(pos, 260.0)
		out.append({
			"id": 100 + int(idx), "name": SECTOR_NAMES[int(idx)], "pos": pos,
			"pop": int(bk["pop"]), "jobs": int(bk["jobs"]),
			"metro": float(bk["metro"]) / wt, "bus": float(bk["bus"]) / wt,
			"toll": float(bk["toll"]), "nid": int(nn.get("id", -1))
		})
	return out

# ---------------------------------------------------------------------------
# Multi-modal Isochrone Accessibility Analysis (walk / transit / car)
# ---------------------------------------------------------------------------
static func compute_isochrone(sim: CitySimulation, origin: Vector3, mode: String = "transit", minutes: float = 30.0) -> Dictionary:
	var max_sec := maxf(60.0, minutes * 60.0)
	var start_node := sim.roads.find_nearest_node(origin, 280.0)
	if start_node.is_empty():
		return {
			"ok": false, "origin": origin, "mode": mode, "minutes": minutes,
			"error": "선택 지점 반경 280m 안에 도로가 없습니다"
		}
	var start_id: int = int(start_node["id"])
	var walk_to_road := Vector2(origin.x - (start_node["pos"] as Vector3).x, origin.z - (start_node["pos"] as Vector3).z).length() / 1.35

	# Build optional transit shortcut adjacency (metro + bus) when mode == "transit"
	var transit_edges: Dictionary = {}   # nid -> Array[{to, dt}]
	if mode == "transit":
		_add_transit_edges(sim, transit_edges)

	var dist_sec: Dictionary = {start_id: walk_to_road}
	var heap_n: Array[int] = [start_id]
	var heap_t: Array[float] = [walk_to_road]
	var visited: Dictionary = {}
	var reached_segs: Dictionary = {}

	var iters := 0
	while not heap_n.is_empty() and iters < 4500:
		var cur: int = heap_n[0]
		var best_t: float = heap_t[0]
		var last_i: int = heap_n.size() - 1
		if last_i > 0:
			heap_n[0] = heap_n[last_i]
			heap_t[0] = heap_t[last_i]
			heap_n.pop_back()
			heap_t.pop_back()
			var idx := 0
			var sz := heap_n.size()
			while true:
				var l := idx * 2 + 1
				var r := l + 1
				var sm := idx
				if l < sz and heap_t[l] < heap_t[sm]:
					sm = l
				if r < sz and heap_t[r] < heap_t[sm]:
					sm = r
				if sm == idx:
					break
				var tn := heap_n[idx]; heap_n[idx] = heap_n[sm]; heap_n[sm] = tn
				var tt := heap_t[idx]; heap_t[idx] = heap_t[sm]; heap_t[sm] = tt
				idx = sm
		else:
			heap_n.pop_back()
			heap_t.pop_back()

		if visited.has(cur) or best_t > max_sec:
			continue
		visited[cur] = true
		iters += 1

		# Road edges
		for sid_v in sim.roads.nodes[cur]["segments"]:
			var sid: int = int(sid_v)
			if not sim.roads.segments.has(sid):
				continue
			var seg: Dictionary = sim.roads.segments[sid]
			var nb: int = int(seg["end_id"]) if int(seg["start_id"]) == cur else int(seg["start_id"])
			if not sim.roads.nodes.has(nb):
				continue
			var forward := int(seg["start_id"]) == cur
			var spd := 1.35
			if mode == "car":
				if not RoadNetwork.can_travel(seg, forward) or not RoadNetwork.vehicle_allowed(seg, "car"):
					continue
				var sp: Dictionary = RoadNetwork.ROAD_SPECS[seg["type"]]
				var cg: float = float(seg.get("congestion", 0.0))
				spd = maxf(2.8, float(sp["speed"]) / (1.0 + cg * 1.45))
			elif mode == "walk" or mode == "transit":
				if bool(seg.get("closed", false)):
					continue
				var sp2: Dictionary = RoadNetwork.ROAD_SPECS[seg["type"]]
				if not bool(sp2.get("sidewalks", false)):
					continue
				spd = 1.35
			var dt := float(seg["length"]) / spd
			var nt := best_t + dt
			if nt <= max_sec:
				reached_segs[sid] = true
				if not dist_sec.has(nb) or nt < float(dist_sec[nb]):
					dist_sec[nb] = nt
					if not visited.has(nb):
						var pi: int = heap_n.size()
						heap_n.append(nb); heap_t.append(nt)
						while pi > 0:
							var par: int = (pi - 1) >> 1
							if heap_t[pi] < heap_t[par]:
								var tn := heap_n[pi]; heap_n[pi] = heap_n[par]; heap_n[par] = tn
								var tt := heap_t[pi]; heap_t[pi] = heap_t[par]; heap_t[par] = tt
								pi = par
							else:
								break

		# Transit hop edges (metro stations & bus stops)
		if transit_edges.has(cur):
			for te in transit_edges[cur]:
				var nb2: int = int(te["to"])
				var nt2: float = best_t + float(te["dt"])
				if nt2 <= max_sec and (not dist_sec.has(nb2) or nt2 < float(dist_sec[nb2])):
					dist_sec[nb2] = nt2
					if not visited.has(nb2):
						var pi2: int = heap_n.size()
						heap_n.append(nb2); heap_t.append(nt2)
						while pi2 > 0:
							var par2: int = (pi2 - 1) >> 1
							if heap_t[pi2] < heap_t[par2]:
								var tn2 := heap_n[pi2]; heap_n[pi2] = heap_n[par2]; heap_n[par2] = tn2
								var tt2 := heap_t[pi2]; heap_t[pi2] = heap_t[par2]; heap_t[par2] = tt2
								pi2 = par2
							else:
								break

	# Compute reached buildings & socio-economic impact
	var reached_pos: Array[Vector2] = []
	for nid in dist_sec.keys():
		if float(dist_sec[nid]) <= max_sec and sim.roads.nodes.has(nid):
			var p: Vector3 = sim.roads.nodes[nid]["pos"]
			reached_pos.append(Vector2(p.x, p.z))

	# Spatial hash of reached road nodes (64m cells) for O(N) building lookup
	var cell_set: Dictionary = {}
	for rp in reached_pos:
		var cx := int(floor(rp.x / 64.0))
		var cz := int(floor(rp.y / 64.0))
		for dx in range(-1, 2):
			for dz in range(-1, 2):
				cell_set[Vector2i(cx + dx, cz + dz)] = true

	var reach_pop := 0
	var reach_jobs := 0
	var reach_schools := 0
	var reach_hospitals := 0
	var reach_parks := 0
	var reach_stations := 0
	for b in sim.buildings:
		if b["status"] != "active":
			continue
		var bp: Vector3 = b["pos"]
		var ck := Vector2i(int(floor(bp.x / 64.0)), int(floor(bp.z / 64.0)))
		if not cell_set.has(ck):
			continue
		reach_pop += int(b.get("residents", 0))
		reach_jobs += int(b.get("jobs", 0))
		var bt: String = str(b["type"])
		if bt == "school" or bt == "university":
			reach_schools += 1
		elif bt == "hospital" or bt == "clinic":
			reach_hospitals += 1
		elif CitySimulation.cat_of(bt) == "park":
			reach_parks += 1
		elif bt == "metro_station":
			reach_stations += 1

	# Build 36-sector radial hull polygon around origin for smooth 3D rendering
	const SECTORS := 36
	var sector_r := PackedFloat32Array()
	sector_r.resize(SECTORS)
	for s in range(SECTORS):
		sector_r[s] = 45.0
	var o2 := Vector2(origin.x, origin.z)
	var max_reach_m := 45.0
	for rp in reached_pos:
		var d := rp - o2
		var r := d.length() + 45.0
		if r > max_reach_m:
			max_reach_m = r
		var ang := fposmod(atan2(d.y, d.x), TAU)
		var si := clampi(int(floor(ang / TAU * float(SECTORS))), 0, SECTORS - 1)
		if r > sector_r[si]:
			sector_r[si] = r
	# Smooth sectors slightly so the polygon looks clean
	var poly: Array[Vector3] = []
	for s in range(SECTORS):
		var r_s := (sector_r[(s + SECTORS - 1) % SECTORS] * 0.25 + sector_r[s] * 0.5 + sector_r[(s + 1) % SECTORS] * 0.25)
		var ang := (float(s) + 0.5) / float(SECTORS) * TAU
		var wx := origin.x + cos(ang) * r_s
		var wz := origin.z + sin(ang) * r_s
		poly.append(Vector3(wx, TerrainField.sample_height(wx, wz) + 1.2, wz))

	var tot_pop := maxi(1, int(sim.state.get("population", 0)))
	var tot_jobs := maxi(1, int(sim.state.get("total_jobs", 0)))
	return {
		"ok": true,
		"origin": Vector3(origin.x, TerrainField.sample_height(origin.x, origin.z), origin.z),
		"mode": mode,
		"minutes": minutes,
		"reached_nodes": reached_pos.size(),
		"reached_segments": reached_segs.keys(),
		"polygon": poly,
		"max_radius_m": int(round(max_reach_m)),
		"population": reach_pop,
		"pop_share": snappedf(float(reach_pop) / float(tot_pop), 0.001),
		"jobs": reach_jobs,
		"jobs_share": snappedf(float(reach_jobs) / float(tot_jobs), 0.001),
		"schools": reach_schools,
		"hospitals": reach_hospitals,
		"parks": reach_parks,
		"stations": reach_stations
	}

static func _add_transit_edges(sim: CitySimulation, out: Dictionary) -> void:
	# Metro line station-to-station hops (48 km/h = 13.3 m/s + 60s boarding/dwell)
	for line in sim.metro_lines:
		var st_ids: Array = line.get("stations", [])
		var nids: Array[int] = []
		var pos_list: Array[Vector3] = []
		for bid in st_ids:
			var b := sim.get_building(int(bid))
			if b.is_empty():
				continue
			var nn := sim.roads.find_nearest_node(b["pos"], 180.0)
			if not nn.is_empty():
				nids.append(int(nn["id"]))
				pos_list.append(b["pos"])
		for i in range(nids.size() - 1):
			var a := nids[i]; var c := nids[i + 1]
			if a == c:
				continue
			var dt := pos_list[i].distance_to(pos_list[i + 1]) / 13.3 + 55.0
			if not out.has(a): out[a] = []
			if not out.has(c): out[c] = []
			(out[a] as Array).append({"to": c, "dt": dt})
			(out[c] as Array).append({"to": a, "dt": dt})
	# Bus line stop-to-stop hops (22 km/h = 6.1 m/s + 75s wait/dwell)
	for line in sim.bus_lines:
		var stops: Array = line.get("stops", [])
		var nids: Array[int] = []
		var pos_list: Array[Vector3] = []
		for st in stops:
			var sp: Vector3 = st["pos"] if st is Dictionary and st.has("pos") else Vector3.ZERO
			if sp == Vector3.ZERO:
				continue
			var nn := sim.roads.find_nearest_node(sp, 140.0)
			if not nn.is_empty():
				nids.append(int(nn["id"]))
				pos_list.append(sp)
		for i in range(nids.size() - 1):
			var a := nids[i]; var c := nids[i + 1]
			if a == c:
				continue
			var dt := pos_list[i].distance_to(pos_list[i + 1]) / 6.1 + 75.0
			if not out.has(a): out[a] = []
			if not out.has(c): out[c] = []
			(out[a] as Array).append({"to": c, "dt": dt})
			(out[c] as Array).append({"to": a, "dt": dt})
