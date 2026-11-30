extends SceneTree
# Usage (from godot/): godot --headless --path . -s res://tools/balance_bot.gd -- scenario=full|noservices|noutil|passive|demo days=60 tax=9 seed=7
# Headless balance harness. Args after "--": scenario=<full|noservices|noutil|passive> days=<n> seed=<n> tax=<pct>

var sim: CitySimulation
var cx := TerrainField.WORLD_CENTER
var cz := TerrainField.WORLD_CENTER
var plan: Array = []
var plan_i := 0
var water_spots: Array = []
var wind_spots: Array = []
var env_spots: Array = []
var services_built := {}
var log_rows: Array = []

func arg(name: String, def: String) -> String:
	for a in OS.get_cmdline_user_args():
		if a.begins_with(name + "="):
			return a.substr(name.length() + 1)
	return def

func _init() -> void:
	var scenario := arg("scenario", "full")
	var days := int(arg("days", "60"))
	sim = CitySimulation.new()
	if scenario == "demo":
		sim.reset_and_build_demo()
	else:
		sim.new_city()
	sim.rng.seed = int(arg("seed", "7"))
	var tax := float(arg("tax", "9")) / 100.0
	for k in ["tax_res", "tax_com", "tax_ind", "tax_off"]:
		sim.state[k] = tax
	_make_plan()
	_find_spots()
	var t0 := Time.get_ticks_msec()
	var spent_roads := 0
	var spent_util := 0
	var spent_svc := 0
	for day in range(days):
		# --- player decisions once per in-game day
		var empty := 0
		var unusable := 0
		for c in sim.zones.cells.values():
			if c["row"] == 0 and c["bid"] < 0 and c["zone"] != 0:
				if not sim.zones.footprint_from(c, 2, 2).is_empty():
					empty += 1
				else:
					unusable += 1
		if scenario != "passive" and scenario != "demo":
			var tries := 0
			while empty < 40 and plan_i < plan.size() and tries < 3:
				tries += 1
				var before: int = sim.state["treasury"]
				var p: Array = plan[plan_i]
				var cost := sim.road_cost(p[0], p[1], p[2])
				if before < cost + 3000:
					break
				var res := sim.build_road(p[0], p[1], p[2])
				plan_i += 1
				spent_roads += before - sim.state["treasury"]
				if not res.is_empty():
					_zone_new(res["created"])
					empty += 30
		if scenario != "noutil" and scenario != "demo":
			if sim.state["power_use"] > sim.state["power_prod"] * 0.85 or sim.state["power_prod"] == 0.0:
				var bt := "solar" if sim.is_building_unlocked("solar") and sim.state["treasury"] > 40000 else "wind"
				var b0: int = sim.state["treasury"]
				if _place_any(bt, wind_spots):
					spent_util += b0 - sim.state["treasury"]
			if sim.state["water_use"] > sim.state["water_prod"] * 0.85 or sim.state["water_prod"] == 0.0:
				var b1: int = sim.state["treasury"]
				if _place_any("water", water_spots):
					spent_util += b1 - sim.state["treasury"]
			# Garbage & sewage (기피시설 kept away from housing)
			if int(sim.state["population"]) > 1300 and float(sim.state["garbage_cap"]) < float(sim.state["garbage_prod"]) * 1.1:
				var gt := "incinerator" if sim.is_building_unlocked("incinerator") and sim.state["treasury"] > 90000 else "landfill"
				var b3: int = sim.state["treasury"]
				if _place_any(gt, env_spots):
					spent_util += b3 - sim.state["treasury"]
			if int(sim.state["population"]) > 3600 and sim.is_building_unlocked("sewage") and float(sim.state["sewage_cap"]) < float(sim.state["water_use"]) * 1.05:
				var b4: int = sim.state["treasury"]
				if _place_any("sewage", env_spots):
					spent_util += b4 - sim.state["treasury"]
		if scenario == "full":
			var pop: int = sim.state["population"]
			for bt in ["park", "fire", "hospital", "school", "police", "park", "university", "fire", "police", "school", "hospital", "welfare", "drain_pump", "landmark"]:
				var want := 1 + pop / 4000
				if bt == "park": want = 1 + pop / 1500
				if bt == "landmark" or bt == "university": want = 1
				if bt == "welfare": want = pop / 6000
				if bt == "drain_pump": want = pop / 5000
				if services_built.get(bt, 0) >= want:
					continue
				if not sim.is_building_unlocked(bt):
					continue
				var cost: int = CitySimulation.BUILDING_SPECS[bt]["cost"]
				if sim.state["treasury"] < cost * 2 + 10000:
					continue
				var b2: int = sim.state["treasury"]
				if _place_service_near_city(bt):
					services_built[bt] = services_built.get(bt, 0) + 1
					spent_svc += b2 - sim.state["treasury"]
		# --- simulate one day (40 s @ 1x)
		for _s in range(int(CitySimulation.DAY_SECONDS)):
			sim.step_frame(1.0, 1.0)
		var s: Dictionary = sim.state
		var aband := 0
		var building := 0
		var probs := 0
		for b in sim.buildings:
			if b["status"] == "abandoned": aband += 1
			elif b["status"] == "building": building += 1
			if not (b["problems"] as Array).is_empty(): probs += 1
		print("ROW %d sliver=%d pop=%d money=%d net=%d inc=%d upk=%d R=%.2f C=%.2f I=%.2f O=%.2f happy=%.2f unemp=%.2f bld=%d aband=%d probs=%d ms=%d pw=%.0f/%.0f wt=%.0f/%.0f goods=%.2f lv=%.0f traffic=%.2f" % [
			s["day"], unusable, s["population"], s["treasury"], s["daily_net"], s["daily_income"], s["daily_upkeep"],
			s["demand_r"], s["demand_c"], s["demand_i"], s["demand_o"], s["happiness"], s["unemployment"],
			sim.buildings.size(), aband, probs, s["milestone"], s["power_use"], s["power_prod"], s["water_use"], s["water_prod"],
			s["goods_ratio"], s["avg_land_value"], s["traffic_flow"]]
			+ " pm=%.0f gar=%.2f sew=%.2f old=%.2f price=%d pir=%.1f" % [s["pm25"], s["garbage_ratio"], s["sewage_untreated"],
			float(s["n_old"]) / maxf(1.0, float(s["n_child"]) + float(s["n_work"]) + float(s["n_old"])), int(s["house_price"]), s["pir"]]
			+ " nogrid=%d lowp=%d lines=%d" % [int(s.get("util_nogrid", 0)), int(s.get("util_lowpress", 0)), sim.util.lines.size()])
	var by_type := {}
	for b in sim.buildings:
		by_type[b["type"]] = by_type.get(b["type"], 0) + 1
	var lv := {}
	for b in sim.buildings:
		if b["zoned"]:
			var k: String = "%s_L%d" % [b["type"], b["level"]]
			lv[k] = lv.get(k, 0) + 1
	print("FIRES ", sim.state["fires"])
	print("SUMMARY scenario=%s roads_spent=%d util_spent=%d svc_spent=%d plan_used=%d/%d types=%s" % [scenario, spent_roads, spent_util, spent_svc, plan_i, plan.size(), str(by_type)])
	print("LEVELS ", lv)
	print("NEWS ", sim.news.slice(0, 5).map(func(n): return n["text"]))
	print("WALL_MS ", Time.get_ticks_msec() - t0)
	quit()

func _h(x: float, z: float) -> Vector3:
	return Vector3(x, TerrainField.sample_height(x, z) + 0.22, z)

func _make_plan() -> void:
	# Grid west of the river: spine along x=cx-175, avenues every 88 m, cross streets extending west
	var spacing := 88.0
	var z0 := cz + 140.0
	for k in range(9):
		var z := z0 - spacing * float(k)
		var zn := z - spacing
		plan.append([_h(cx - 175.0, z), _h(cx - 175.0, zn), 0])
		plan.append([_h(cx - 175.0, z), _h(cx - 345.0, z), 0])
		plan.append([_h(cx - 175.0, z), _h(cx - 60.0, z), 0])
	for k in range(9):
		var z := z0 - spacing * float(k)
		plan.append([_h(cx - 345.0, z), _h(cx - 345.0, z - spacing), 0])
		plan.append([_h(cx - 345.0, z), _h(cx - 515.0, z), 0])
	for k in range(9):
		var z := z0 - spacing * float(k)
		plan.append([_h(cx - 515.0, z), _h(cx - 515.0, z - spacing), 0])
		plan.append([_h(cx - 515.0, z), _h(cx - 685.0, z), 0])

func _zone_new(seg_ids: Array) -> void:
	# Player-like: each road side becomes one district, chosen by the strongest current demand
	var s: Dictionary = sim.state
	for sid in seg_ids:
		for side in [1, -1]:
			var dr: float = s["demand_r"] + 0.15
			var dc: float = s["demand_c"]
			var di: float = s["demand_i"]
			var do_: float = s["demand_o"] if sim.is_zone_unlocked(ZoneGrid.Zone.OFFICE) else -1.0
			var z := ZoneGrid.Zone.RES_LOW
			var best := dr
			if dc > best: best = dc; z = ZoneGrid.Zone.COM_LOW
			if di > best: best = di; z = ZoneGrid.Zone.IND
			if do_ > best: best = do_; z = ZoneGrid.Zone.OFFICE
			if sim.is_zone_unlocked(ZoneGrid.Zone.RES_HIGH):
				if z == ZoneGrid.Zone.RES_LOW and sim.rng.randf() < 0.5: z = ZoneGrid.Zone.RES_HIGH
				if z == ZoneGrid.Zone.COM_LOW and sim.rng.randf() < 0.5: z = ZoneGrid.Zone.COM_HIGH
			for cid in sim.zones.seg_cells.get(sid, []):
				var c: Dictionary = sim.zones.cells[cid]
				if c["side"] == side and c["zone"] == 0:
					c["zone"] = z
			# demand reacts to what was just zoned (cheap anticipation)
			if z == ZoneGrid.Zone.RES_LOW or z == ZoneGrid.Zone.RES_HIGH: s["demand_r"] -= 0.25
			elif z == ZoneGrid.Zone.IND: s["demand_i"] -= 0.3
			elif z == ZoneGrid.Zone.OFFICE: s["demand_o"] -= 0.3
			else: s["demand_c"] -= 0.3
	sim.zones.version += 1

func _find_spots() -> void:
	for zz in range(-500, 260, 20):
		var z := cz + float(zz)
		var rx := TerrainField.river_center_x(z)
		for off in [-70.0, -85.0, -100.0]:
			var p := _h(rx + off, z)
			var ev := sim.evaluate_placement("water", p, 0.0)
			if ev["valid"] or ev["reason"] == "자금 부족":
				water_spots.append(p)
				break
	for k in range(60):
		wind_spots.append(_h(cx - 700.0 - float(k % 6) * 24.0, cz + 190.0 - float(k / 6) * 30.0))
	for k in range(80):
		env_spots.append(_h(cx - 950.0 - float(k % 8) * 70.0, cz - 150.0 - float(k / 8) * 70.0))

func _place_any(bt: String, spots: Array) -> bool:
	for p in spots:
		var ev := sim.evaluate_placement(bt, p, 0.0)
		if ev["valid"]:
			return sim.place_service(bt, p, 0.0)
	return false

func _place_service_near_city(bt: String) -> bool:
	# Try spots along built roads near the population centre
	var segs := sim.roads.segments.values()
	segs.shuffle()
	for seg in segs:
		if seg["type"] == RoadNetwork.RoadType.SIX_LANE_HIGHWAY:
			continue
		var p := sim.roads.sample_pos(seg, 0.5) + sim.roads.sample_right(seg, 0.5) * 22.0
		var ev := sim.evaluate_placement(bt, p, 0.0)
		if ev["valid"]:
			return sim.place_service(bt, p, 0.0)
	return false
