extends SceneTree
# Headless checks for stage 2: elevated/tunnel roads, zoning FAR, apartment complexes, metro & bus lines, save round trip

func snap(sim: CitySimulation) -> String:
	var st := sim.state
	return "pop=%d money=%d bld=%d segs=%d share=%.2f riders=%d inc_tr=%d up_tr=%d buses=%d metro=%d bus=%d dR=%.2f net=%d" % [
		st["population"], st["treasury"], sim.buildings.size(), sim.roads.segments.size(), st["transit_share"], st["transit_riders"],
		st["income_transit"], st["upkeep_transit"], sim.buses.size(), sim.metro_lines.size(), sim.bus_lines.size(), st["demand_r"], st["daily_net"]]

func _init() -> void:
	var sim := CitySimulation.new()
	sim.reset_and_build_demo()
	var cx := TerrainField.WORLD_CENTER
	var cz := TerrainField.WORLD_CENTER
	print("DEMO ", snap(sim))
	# --- elevated & tunnel roads
	var a := Vector3(cx - 700.0, 0, cz - 400.0); a.y = TerrainField.sample_height(a.x, a.z)
	var b := Vector3(cx - 300.0, 0, cz - 420.0); b.y = TerrainField.sample_height(b.x, b.z)
	var n0 := sim.roads.segments.size()
	var r1 := sim.build_road(a, b, RoadNetwork.RoadType.FOUR_LANE, null, RoadNetwork.Elev.ELEVATED)
	print("elevated created=", r1.get("created", []), " segs ", n0, "->", sim.roads.segments.size())
	for sid in r1.get("created", []):
		var sg: Dictionary = sim.roads.segments[sid]
		var mid := sim.roads.sample_pos(sg, 0.5)
		print("  elev seg ", sid, " elev=", sg["elev"], " mid_y=%.1f ground=%.1f end_y=%.1f" % [mid.y, TerrainField.sample_height(mid.x, mid.z), sim.roads.sample_pos(sg, 0.02).y])
	# tunnel through the nearest hill north-west
	var best_h := -INF
	var hill := Vector3.ZERO
	for i in range(40):
		var p := Vector3(cx - 1800.0 + float(i) * 90.0, 0, cz - 900.0)
		var h := TerrainField.sample_height(p.x, p.z)
		if h > best_h:
			best_h = h
			hill = p
	var ta := hill + Vector3(-380, 0, 0); ta.y = TerrainField.sample_height(ta.x, ta.z)
	var tb := hill + Vector3(380, 0, 0); tb.y = TerrainField.sample_height(tb.x, tb.z)
	sim.state["treasury"] = 2000000
	var cost := sim.road_cost(ta, tb, RoadNetwork.RoadType.TWO_LANE, null, RoadNetwork.Elev.TUNNEL)
	sim.owned_tiles[CitySimulation.tile_of(ta)] = true
	sim.owned_tiles[CitySimulation.tile_of(tb)] = true
	sim.owned_tiles[CitySimulation.tile_of(hill)] = true
	var r2 := sim.build_road(ta, tb, RoadNetwork.RoadType.TWO_LANE, null, RoadNetwork.Elev.TUNNEL)
	print("tunnel hill_h=%.0f ends=%.0f/%.0f cost=%d created=%s" % [best_h, ta.y, tb.y, cost, str(r2.get("created", []))])
	for sid in r2.get("created", []):
		var sg: Dictionary = sim.roads.segments[sid]
		var mid := sim.roads.sample_pos(sg, 0.5)
		print("  tunnel mid_y=%.1f ground=%.1f cells=%d" % [mid.y, TerrainField.sample_height(mid.x, mid.z), sim.zones.seg_cells.get(sid, []).size()])
	# --- complex
	var placed := false
	for tries in range(200):
		var c: Dictionary = sim.zones.cells.values()[sim.rng.randi_range(0, sim.zones.cells.size() - 1)]
		var p: Vector3 = c["pos"] + Vector3(sin(c["yaw"]), 0, cos(c["yaw"])) * -60.0
		var ev := sim.evaluate_complex("M", p, 0.0)
		if ev["valid"]:
			placed = sim.place_complex("M", p, 0.0)
			print("complex placed at ", ev["pos"], " -> ", placed)
			break
	if not placed:
		print("complex: no valid spot found")
	# --- metro line through downtown
	var lid := sim.metro_begin_line()
	var ok_st := 0
	for q in [[cx - 420.0, cz - 60.0], [cx - 90.0, cz + 80.0], [cx + 260.0, cz - 40.0], [cx + 560.0, cz + 40.0]]:
		var pp := Vector3(q[0], 0, q[1]); pp.y = TerrainField.sample_height(pp.x, pp.z)
		var placed_st := false
		for k in range(12):
			var off := Vector3(sim.rng.randf_range(-60, 60), 0, sim.rng.randf_range(-60, 60))
			if sim.metro_extend(lid, pp + off, 0.0):
				placed_st = true
				break
		if placed_st:
			ok_st += 1
	sim.metro_finish_line(lid)
	print("metro stations ok=", ok_st, " lines=", sim.metro_lines.size())
	# --- bus line
	var bl := sim.bus_begin_line()
	var stops := 0
	var segs := sim.roads.segments.values()
	for k in range(60):
		var sg: Dictionary = segs[sim.rng.randi_range(0, segs.size() - 1)]
		if not RoadNetwork.ROAD_SPECS[sg["type"]]["sidewalks"] or Vector2(sg["poly"][8].x - cx, sg["poly"][8].z - cz).length() > 700.0:
			continue
		var e := sim.bus_add_stop(bl, sg["poly"][8])
		if e == "":
			stops += 1
		if stops >= 5:
			break
	sim.bus_finish_line(bl)
	print("bus stops=", stops, " lines=", sim.bus_lines.size(), " buses=", sim.buses.size())
	for i in range(240):
		sim.step_frame(1.0, 1.0)
	print("AFTER240 ", snap(sim))
	for bb in sim.buildings:
		if bb["type"] == "apt_complex":
			print("  complex status=", bb["status"], " res=", bb["residents"], "/", bb["cap_res"], " h=%.1f name=%s" % [bb["h"], bb["name"]])
	var fm_n := 0
	for bb in sim.buildings:
		if float(bb["far_mult"]) > 1.05:
			fm_n += 1
	print("  buildings with 역세권 FAR bonus: ", fm_n)
	# --- save round trip
	var err := SaveSystem.save(sim, "slot3", {})
	var sim2 := CitySimulation.new()
	var e2 := SaveSystem.load_into(sim2, "slot3", {})
	print("save='", err, "' load='", e2, "'")
	print("LOADED ", snap(sim2))
	var elev_n := 0
	for sg in sim2.roads.segments.values():
		if int(sg["elev"]) != 0:
			elev_n += 1
	print("  loaded elev segs=", elev_n)
	for i in range(30):
		sim2.step_frame(1.0, 1.0)
	print("LOADED+30 ", snap(sim2))
	# --- remove a station
	var st0: int = sim2.metro_lines[0]["stations"][0] if sim2.metro_lines.size() > 0 else -1
	if st0 > 0:
		sim2.bulldoze_by_id(st0)
		print("after station bulldoze lines=", sim2.metro_lines.size(), " stations=", sim2.metro_lines[0]["stations"].size() if sim2.metro_lines.size() > 0 else 0)
	quit()
