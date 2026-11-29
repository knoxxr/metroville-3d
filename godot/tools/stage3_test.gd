extends SceneTree
# Headless checks for stage 3: calendar, demographics, prices, environment, floods, redevelopment, new towns, save

func snap(sim: CitySimulation) -> String:
	var s := sim.state
	var tot := maxf(1.0, float(s["n_child"]) + float(s["n_work"]) + float(s["n_old"]))
	return "%s pop=%d money=%d net=%d happy=%.2f old=%.2f child=%.2f tfr=%.2f price=%d pir=%.1f school=%.2f pm=%.0f gar=%.2f sew=%.2f flood=%s/%.1f oldb=%d dR=%.2f unemp=%.2f" % [
		sim.date_string(), s["population"], s["treasury"], s["daily_net"], s["happiness"], float(s["n_old"]) / tot, float(s["n_child"]) / tot,
		sim.fertility_tfr(), int(s["house_price"]), s["pir"], s["school_avg"], s["pm25"], s["garbage_ratio"], s["sewage_untreated"],
		s["flood_phase"], s["flood_level"], s["old_buildings"], s["demand_r"], s["unemployment"]]

func _init() -> void:
	var sim := CitySimulation.new()
	sim.reset_and_build_demo()
	print("DEMO ", snap(sim))
	for d in range(8):
		for i in range(40):
			sim.step_frame(1.0, 1.0)
		print("DAY+%d " % (d + 1), snap(sim), " season=", sim.season_factors())
	# forced flood
	sim.trigger_flood(2.8)
	for i in range(20):
		sim.step_frame(1.0, 1.0)
	var fl := 0
	for b in sim.buildings:
		if b["status"] == "flooded": fl += 1
	print("FLOOD mid ", snap(sim), " flooded_now=", fl)
	for i in range(60):
		sim.step_frame(1.0, 1.0)
	print("FLOOD end ", snap(sim))
	# redevelopment
	var cx := TerrainField.WORLD_CENTER
	var cz := TerrainField.WORLD_CENTER
	var best := Vector3.ZERO
	var best_n := 0
	for b in sim.buildings:
		var n := sim.redevelop_candidates(b["pos"], 70.0).size()
		if n > best_n:
			best_n = n
			best = b["pos"]
	var bld0 := sim.buildings.size()
	var done := sim.redevelop_at(best, 70.0)
	print("REDEVELOP candidates=", best_n, " done=", done, " bld ", bld0, "->", sim.buildings.size())
	# new town on an empty owned tile
	sim.state["treasury"] = 3000000
	var placed := false
	for tx in range(16):
		for tz in range(16):
			var t := Vector2i(tx, tz)
			if not sim.owned_tiles.has(t):
				continue
			var c := Vector3((tx + 0.5) * 1024.0, 0, (tz + 0.5) * 1024.0)
			c.y = TerrainField.sample_height(c.x, c.z)
			var plan := sim.plan_new_town(c, 0.0)
			if plan["valid"] and not placed:
				var nb := sim.buildings.size()
				placed = sim.build_new_town(c, 0.0)
				print("NEWTOWN at tile ", t, " ok=", placed, " cost=", plan["cost"], " buildings ", nb, "->", sim.buildings.size(), " segs=", sim.roads.segments.size())
	if not placed:
		print("NEWTOWN no valid tile")
	for i in range(200):
		sim.step_frame(1.0, 1.0)
	print("AFTER ", snap(sim))
	var err := SaveSystem.save(sim, "slot3", {})
	var sim2 := CitySimulation.new()
	var e2 := SaveSystem.load_into(sim2, "slot3", {})
	print("save='", err, "' load='", e2, "'")
	print("LOADED ", snap(sim2))
	quit()
