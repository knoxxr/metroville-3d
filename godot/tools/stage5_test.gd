extends SceneTree
# Headless checks for the "city-builder depth" stage: bank, districts, utility networks, services, traffic
var sim: CitySimulation

func run_days(days: int) -> void:
	for d in range(days):
		for i in range(int(CitySimulation.DAY_SECONDS)):
			sim.step_frame(1.0, 1.0)

func bank_line() -> String:
	return "money=%d net=%d loans=%d debt=%d credit=%s missed=%d" % [sim.state["treasury"], sim.state["daily_net"], (sim.state["loans"] as Array).size(), sim.total_debt(), sim.credit_grade(), sim.state["missed"]]

func _init() -> void:
	# ---- Bank
	sim = CitySimulation.new()
	sim.reset_and_build_demo()
	run_days(1)
	print("BANK start ", bank_line())
	print("  offer small=", sim.loan_offer("small"))
	print("  take small='", sim.take_loan("small"), "' take small again='", sim.take_loan("small"), "'")
	print("  take large='", sim.take_loan("large"), "' ", bank_line())
	var m0: int = sim.state["treasury"]
	run_days(5)
	print("BANK after5 ", bank_line(), " upkeep_loans=", sim.state["upkeep_loans"])
	print("  payoff small=", sim.payoff_amount("small"), " repay='", sim.repay_loan("small"), "' ", bank_line())
	var save_err := SaveSystem.save(sim, "slot3", {})
	var s2 := CitySimulation.new()
	SaveSystem.load_into(s2, "slot3", {})
	print("BANK reload loans=", (s2.state["loans"] as Array).size(), " debt=", s2.total_debt(), " credit=", s2.credit_grade(), " save='", save_err, "'")
	# Bankrupt city: credit falls, loans refused
	var b := CitySimulation.new()
	b.new_city()
	b.take_loan("small")
	b.state["treasury"] = -50000
	for i in range(12):
		for k in range(int(CitySimulation.DAY_SECONDS)):
			b.step_frame(1.0, 1.0)
	print("BANK broke credit=", b.credit_grade(), " missed=", b.state["missed"], " offer mid why=", b.loan_offer("mid")["why"])
	test_districts()
	test_utility()
	test_services()
	test_traffic()
	quit()

func test_traffic() -> void:
	sim = CitySimulation.new()
	sim.reset_and_build_demo()
	var sig := 0
	var j3 := 0
	for nid in sim.roads.nodes.keys():
		if sim.roads.nodes[nid]["segments"].size() >= 3:
			j3 += 1
		if sim.roads.is_signalized(nid):
			sig += 1
	print("TRAF junctions=%d signalized=%d" % [j3, sig])
	var waits_max := 0
	var waits_sum := 0
	var n := 0
	var t0 := Time.get_ticks_usec()
	for i in range(int(CitySimulation.DAY_SECONDS) * 10):
		sim.step_frame(0.1, 1.0)
		waits_max = maxi(waits_max, sim.signal_waits)
		waits_sum += sim.signal_waits
		n += 1
	print("  1 day: cars=%d waiting avg=%.1f max=%d flow=%.2f wall_ms=%d" % [sim.vehicles.size(), float(waits_sum) / n, waits_max, sim.state["traffic_flow"], (Time.get_ticks_usec() - t0) / 1000])
	# a queue: stopped cars on one approach sit at distinct positions
	var by_key := {}
	for v in sim.vehicles:
		if v.has("qslot"):
			var k := "%d:%s" % [v["seg_id"], v["forward"]]
			by_key[k] = (by_key.get(k, []) as Array) + [snappedf(float(v["t"]), 0.001)]
	var longest: Array = []
	for k in by_key.keys():
		if (by_key[k] as Array).size() > longest.size():
			longest = by_key[k]
	print("  longest queue t=%s" % [longest])
	# one-way street
	var sid := -1
	for s in sim.roads.segments.values():
		if int(s["type"]) == RoadNetwork.RoadType.TWO_LANE and float(s["length"]) > 60.0 and not s.get("regional", false):
			sid = s["id"]
			break
	var sg: Dictionary = sim.roads.segments[sid]
	var a: int = sg["start_id"]
	var b: int = sg["end_id"]
	var r0 := sim.roads.find_route(b, a)
	print("  before: route b→a segs=%d uses_seg=%s" % [(r0["segments"] as Array).size(), (r0["segments"] as Array).has(sid)])
	print("  toggle → %d" % sim.toggle_oneway(sid))
	var r1 := sim.roads.find_route(b, a)
	var r2 := sim.roads.find_route(a, b)
	print("  after: route b→a found=%s segs=%d uses_seg=%s · route a→b uses_seg=%s" % [r1["found"], (r1.get("segments", []) as Array).size(), (r1.get("segments", []) as Array).has(sid), (r2["segments"] as Array).has(sid)])
	SaveSystem.save(sim, "slot3", {})
	var s2 := CitySimulation.new()
	SaveSystem.load_into(s2, "slot3", {})
	print("TRAF reload oneway=%d" % int(s2.roads.segments[sid].get("oneway", 0)))
	var st: Dictionary = CityAITools.new(sim, null).execute("get_city_status", {})
	print("TRAF status ", JSON.stringify(st.get("traffic", {})))

func fleet_line(s: CitySimulation) -> String:
	var by := {}
	for u in s.fleet.units:
		by[u["svc"]] = int(by.get(u["svc"], 0)) + 1
	return "units=%s fire_calls=%d resp=%.1f unreached=%d ems=%d/%.1fs failed=%d cargo_trips=%d" % [by, s.fleet.stats["fire_calls"], s.fleet.avg("fire"),
		s.fleet.stats["fire_unreached"], s.fleet.stats["ems_calls"], s.fleet.avg("ems"), s.fleet.stats["ems_failed"], s.fleet.stats["cargo_trips"]]

func test_services() -> void:
	sim = CitySimulation.new()
	sim.reset_and_build_demo()
	var t0 := Time.get_ticks_usec()
	run_days(2)
	print("SVC 2 days wall_ms=%d %s" % [(Time.get_ticks_usec() - t0) / 1000, fleet_line(sim)])
	# set fires: one next to a fire station, one far away
	var fs: Dictionary = {}
	for b in sim.buildings:
		if b["type"] == "fire":
			fs = b
			break
	var near: Dictionary = {}
	var far: Dictionary = {}
	for b in sim.buildings:
		if not b["zoned"] or b["status"] != "active":
			continue
		var d := Vector2(b["pos"].x - fs["pos"].x, b["pos"].z - fs["pos"].z).length()
		if d < 150.0 and near.is_empty():
			near = b
		if far.is_empty() or d > Vector2(far["pos"].x - fs["pos"].x, far["pos"].z - fs["pos"].z).length():
			far = b
	var fill_n: float = near["fill"]
	var fill_f: float = far["fill"]
	sim.ignite(near)
	sim.ignite(far)
	print("  near unit=%s far unit=%s far_node=%d" % [near.get("fire_unit", -1), far.get("fire_unit", -1), ServiceFleet.node_of(sim, far)])
	for i in range(80):
		for k in range(10):
			sim.step_frame(0.1, 1.0)
		if near["status"] != "burning" and (far["status"] != "burning" or not sim.buildings.has(far)):
			break
	print("  near: status=%s fill %.2f→%.2f   far: status=%s in_city=%s fill %.2f→%.2f" % [near["status"], fill_n, near["fill"], far["status"], sim.buildings.has(far), fill_f, far["fill"]])
	print("  ", fleet_line(sim))
	# no fire station → building burns down
	var ids: Array = []
	for b in sim.buildings:
		if b["type"] == "fire":
			ids.append(b["id"])
	for bid in ids:
		sim.bulldoze_by_id(bid)
	var vict: Dictionary = {}
	for b in sim.buildings:
		if b["zoned"] and b["status"] == "active":
			vict = b
			break
	sim.ignite(vict)
	print("  no station: fire_lost=%s" % vict.get("fire_lost", false))
	run_days(1)
	print("  no station: burned down=%s" % (not sim.buildings.has(vict)))
	# cargo terminal
	sim.state["unlock_all"] = true
	var tools := CityAITools.new(sim, null)
	var gate := Vector3.ZERO
	for b in sim.buildings:
		if b["type"] == "ind":
			gate = b["pos"]
			break
	var imp0 := int(sim.state["upkeep_import"])
	var o: Dictionary = tools.execute("place_building", {"type": "cargo_terminal", "x": CityAITools.to_local(gate)[0], "y": CityAITools.to_local(gate)[1]})
	print("  terminal: ", CityAITools.summarize(o))
	run_days(2)
	print("  import upkeep %d → %d terminals=%d %s" % [imp0, int(sim.state["upkeep_import"]), int(sim.state["cargo_terminals"]), fleet_line(sim)])
	var st: Dictionary = tools.execute("get_city_status", {})
	print("SVC status ", JSON.stringify(st["service_vehicles"]))
	# perf: frame cost with the fleet
	var t1 := Time.get_ticks_usec()
	for i in range(400):
		sim.fleet.update(sim, 0.05)
	print("SVC fleet.update avg_us=%d units=%d" % [(Time.get_ticks_usec() - t1) / 400, sim.fleet.units.size()])

func util_line(s: CitySimulation) -> String:
	return "grids=%d nogrid=%d lowpress=%d sew_out=%d lines=%d upkeep_lines=%d power=%d/%d water=%d/%d" % [s.state["power_grids"], s.state["util_nogrid"], s.state["util_lowpress"],
		int(s.state["sewage_unserved"]), s.util.lines.size(), s.state["upkeep_lines"], int(s.state["power_prod"]), int(s.state["power_use"]), int(s.state["water_prod"]), int(s.state["water_use"])]

func test_utility() -> void:
	sim = CitySimulation.new()
	sim.reset_and_build_demo()
	run_days(1)
	print("UTIL demo ", util_line(sim), " pop=", sim.state["population"])
	var t0 := Time.get_ticks_usec()
	sim.util._sig = ""
	sim.util.update(sim)
	print("  solve_ms=%.1f nodes=%d segs=%d" % [(Time.get_ticks_usec() - t0) / 1000.0, sim.roads.nodes.size(), sim.roads.segments.size()])
	sim.state["unlock_all"] = true
	sim.state["treasury"] = 5000000
	var cx := TerrainField.WORLD_CENTER
	var cz := TerrainField.WORLD_CENTER
	for tx in range(-6, 7):
		for tz in range(-6, 7):
			sim.owned_tiles[CitySimulation.tile_of(Vector3(cx + tx * CitySimulation.TILE, 0, cz + tz * CitySimulation.TILE))] = true
	# find dry land far from the existing roads for an isolated street
	var far := Vector3.INF
	for k in range(200):
		var ang := TAU * float(k) / 50.0
		var rad := 2700.0 + float(k / 50) * 300.0
		var p := Vector3(cx + cos(ang) * rad, 0, cz + sin(ang) * rad)
		var ok := true
		for dx in [-160.0, 0.0, 160.0]:
			if TerrainField.is_water(p.x + dx, p.z) or TerrainField.is_water(p.x + dx, p.z + 40.0):
				ok = false
		if ok and sim.roads.distance_to_roads(p, 1500.0) >= 1500.0:
			far = p
			break
	print("  isolated site ", far)
	var a := far + Vector3(-150, 0, 0)
	var b := far + Vector3(150, 0, 0)
	var res := sim.build_road(a, b, RoadNetwork.RoadType.TWO_LANE)
	print("  isolated road segs=", (res.get("created", []) as Array).size())
	var ok_park := sim.place_service("park", far + Vector3(0, 0, 30), 0.0)
	run_days(1)
	var park: Dictionary = sim.buildings[sim.buildings.size() - 1]
	print("  park placed=%s type=%s power=%s water=%s why=%s pg=%d wd=%.0f" % [ok_park, park["type"], park["has_power"], park["has_water"], park.get("util_why", ""), int(park["pg"]), float(park["wd"])])
	print("  ", util_line(sim))
	# tie the island to the main grid with a power line
	var on := sim.roads.nearest_on_segments(far, 6000.0)
	var near_main: Dictionary = {}
	var best := INF
	for sg in sim.roads.segments.values():
		if (res.get("created", []) as Array).has(sg["id"]):
			continue
		var d := Vector2(sg["p1"].x - far.x, sg["p1"].z - far.z).length()
		if d < best:
			best = d
			near_main = sg
	var tgt: Vector3 = near_main["p1"]
	print("  main road at %.0fm" % best)
	var tools := CityAITools.new(sim, null)
	var la := CityAITools.to_local(a)
	var lt := CityAITools.to_local(tgt)
	var pts: Array = [la]
	var segs := int(ceil(best / 3500.0))
	for i in range(1, segs + 1):
		var q := a.lerp(tgt, float(i) / float(segs))
		pts.append(CityAITools.to_local(q))
	var o1: Dictionary = tools.execute("build_utility_line", {"kind": "power", "points": pts})
	print("  power line: ", CityAITools.summarize(o1))
	run_days(1)
	print("  park after power line power=%s water=%s why=%s" % [park["has_power"], park["has_water"], park.get("util_why", "")])
	var o2: Dictionary = tools.execute("build_utility_line", {"kind": "water", "points": pts})
	print("  water line: ", CityAITools.summarize(o2))
	run_days(1)
	print("  park after water line water=%s why=%s wd=%.0f" % [park["has_water"], park.get("util_why", ""), float(park["wd"])])
	if not park["has_water"]:
		var rv := sim.place_service("reservoir", far + Vector3(-90, 0, 30), 0.0)
		run_days(1)
		print("  reservoir placed=%s → park water=%s why=%s wd=%.0f" % [rv, park["has_water"], park.get("util_why", ""), float(park["wd"])])
	print("  ", util_line(sim))
	# bulldoze a line
	var lid: int = sim.util.lines[sim.util.lines.size() - 1]["id"]
	print("  remove line=", sim.remove_utility_line(lid), " lines=", sim.util.lines.size())
	SaveSystem.save(sim, "slot3", {})
	var s2 := CitySimulation.new()
	SaveSystem.load_into(s2, "slot3", {})
	print("UTIL reload ", util_line(s2))
	# old save without the utility block: remote plants get auto-linked
	var dd := sim.to_dict()
	dd.erase("utility")
	var s3 := CitySimulation.new()
	s3.load_dict(dd)
	print("UTIL legacy autolink lines=%d %s" % [s3.util.lines.size(), util_line(s3)])

func ind_poll() -> float:
	var s := 0.0
	for b in sim.buildings:
		if b["type"] == "ind" and int(b.get("did", 0)) > 0:
			s += float(b.get("poll", 0.0)) if b.has("poll") else 0.0
	return s

func test_districts() -> void:
	sim = CitySimulation.new()
	sim.reset_and_build_demo()
	sim.state["unlock_all"] = true
	run_days(1)
	var ic := Vector3.ZERO
	var n := 0
	for b in sim.buildings:
		if b["type"] == "ind":
			ic += b["pos"]
			n += 1
	ic /= float(maxi(n, 1))
	var rc := Vector3.ZERO
	var nr := 0
	for b in sim.buildings:
		if b["type"] == "res_low" or b["type"] == "res_high":
			rc += b["pos"]
			nr += 1
	rc /= float(maxi(nr, 1))
	var di := sim.create_district(ic, 260.0, "공단동")
	var dr := sim.create_district(rc, 200.0, "")
	print("DIST ind=%d res=%d names=%s cells=%d/%d ind_buildings=%d" % [di, dr, sim.districts.list.map(func(d): return d["name"]), sim.districts.cell_count(di), sim.districts.cell_count(dr), n])
	run_days(1)
	var tools := CityAITools.new(sim, null)
	var st: Dictionary = tools.execute("get_city_status", {})
	print("DIST status ", JSON.stringify(st["districts"]).substr(0, 300))
	var tagged := 0
	for b in sim.buildings:
		if int(b.get("did", 0)) == di and b["type"] == "ind":
			tagged += 1
	var p0 := float(sim.state.get("pollution_avg", 0.0)) if sim.state.has("pollution_avg") else -1.0
	var tax0 := int(sim.state["daily_income"])
	print("  ind in district=%d income=%d upkeep_policy=%d" % [tagged, tax0, int(sim.state["upkeep_policy"])])
	print("  spec='%s'" % str(tools.execute("manage_district", {"action": "specialize", "name": "공단동", "spec": "hightech"})))
	print("  policy=%s" % str(tools.execute("manage_district", {"action": "policy", "name": sim.districts.get_d(dr)["name"], "policy": "noise", "enabled": true})))
	print("  bad=%s" % str(tools.execute("manage_district", {"action": "policy", "name": "없는동", "policy": "noise"})))
	run_days(2)
	var dspec := 0
	for b in sim.buildings:
		if b.get("dspec", "") == "hightech":
			dspec += 1
	print("  after hightech: dspec_buildings=%d income=%d (was %d) upkeep_policy=%d" % [dspec, int(sim.state["daily_income"]), tax0, int(sim.state["upkeep_policy"])])
	var ds: Dictionary = sim.district_stats.get(dr, {})
	print("  res district stats pop=%d buildings=%d" % [int(ds.get("pop", 0)), int(ds.get("buildings", 0))])
	# visuals for every spec
	var bb := BuildingBuilder.new()
	for sp in ["agri", "logistics", "hightech", ""]:
		for b in sim.buildings:
			if b["type"] == "ind" and b["status"] == "active":
				var bc: Dictionary = b.duplicate()
				bc["dspec"] = sp
				var node := bb.build_building(bc)
				print("  VIS %s children=%d" % [sp if sp != "" else "plain", node.get_child_count()])
				node.free()
				break
	# erase and save/reload
	print("  erase=%s" % str(tools.execute("manage_district", {"action": "erase", "x": CityAITools.to_local(rc)[0], "y": CityAITools.to_local(rc)[1], "radius": 600})))
	SaveSystem.save(sim, "slot3", {})
	var s2 := CitySimulation.new()
	SaveSystem.load_into(s2, "slot3", {})
	print("DIST reload list=%s spec=%s cells=%d" % [s2.districts.list.map(func(d): return d["name"]), s2.districts.spec_of(di), s2.districts.cells.size()])
