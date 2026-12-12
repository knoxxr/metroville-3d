extends SceneTree
# Headless regression checks run by CI (.github/workflows/test-godot.yml) and locally:
#   godot --headless --path godot --editor --quit        (builds the class cache once)
#   godot --headless --path godot -s res://tools/ci_checks.gd
# Prints PASS/FAIL per check and exits with code 1 when anything fails.

var failures: Array = []
var passes := 0
# A check function that dies on a script error never reports; the total catches that
const EXPECTED_CHECKS := 81

func check(name: String, ok: bool, info: String = "") -> void:
	if ok:
		passes += 1
		print("PASS  %s %s" % [name, info])
	else:
		failures.append(name)
		print("FAIL  %s %s" % [name, info])

func run_days(sim: CitySimulation, days: float) -> void:
	for i in range(int(CitySimulation.DAY_SECONDS * days)):
		sim.step_frame(1.0, 1.0)

func _init() -> void:
	var t0 := Time.get_ticks_msec()
	demo_city()
	bank()
	districts_and_hanok()
	utility_lines()
	fire_dispatch()
	traffic()
	commute()
	dust_scenario()
	save_roundtrip()
	backup_and_restore()
	stage1_controls()
	audio_synth()
	mobile_large_city()
	stage3_diagnostics_and_transit()
	road_craft_and_ux()
	stage4_landscape_and_variety()
	signs_and_city_scale()
	city_simulator_lab()
	ai_tools()
	uiwang_map()
	newyork_map()
	seoul_map()
	if passes + failures.size() < EXPECTED_CHECKS:
		failures.append("missing %d checks (script error?)" % (EXPECTED_CHECKS - passes - failures.size()))
	print("CI %d passed, %d failed (%d s)" % [passes, failures.size(), (Time.get_ticks_msec() - t0) / 1000])
	if not failures.is_empty():
		print("FAILED: ", ", ".join(failures))
	quit(0 if failures.is_empty() else 1)

func demo() -> CitySimulation:
	var sim := CitySimulation.new()
	sim.reset_and_build_demo()
	return sim

func demo_city() -> void:
	var sim := demo()
	run_days(sim, 1)
	check("demo.population", int(sim.state["population"]) > 20000, str(sim.state["population"]))
	check("demo.power_grid", int(sim.state["util_nogrid"]) == 0 and int(sim.state["util_lowpress"]) == 0)
	check("demo.budget", int(sim.state["daily_net"]) > 0, str(sim.state["daily_net"]))

func bank() -> void:
	var sim := demo()
	run_days(sim, 1)
	check("bank.take", sim.take_loan("small") == "")
	check("bank.no_duplicate", sim.take_loan("small") != "")
	run_days(sim, 2)
	check("bank.repay", sim.repay_loan("small") == "" and sim.total_debt() == 0)
	var b := CitySimulation.new()
	b.new_city()
	b.take_loan("small")
	b.state["treasury"] = -50000
	run_days(b, 12)
	check("bank.credit_drops", b.credit_grade() != "AA" and b.credit_grade() != "AAA", b.credit_grade())

func districts_and_hanok() -> void:
	var sim := demo()
	sim.state["unlock_all"] = true
	var house: Dictionary = {}
	for x in sim.buildings:
		if x["type"] == "res_low":
			house = x
			break
	var did := sim.create_district(house["pos"], 120.0, "북촌동")
	check("district.create", did > 0 and sim.districts.get_d(did).get("name", "") == "북촌동")
	sim.set_district_policy(did, "heritage", true)
	sim.run_tick(0.0)
	check("district.hanok", bool(house.get("hanok", false)))
	var ind: Dictionary = {}
	for x in sim.buildings:
		if x["type"] == "ind":
			ind = x
			break
	var di := sim.create_district(ind["pos"], 200.0, "공단동")
	check("district.spec", sim.set_district_spec(di, "hightech"))
	sim.run_tick(0.0)
	check("district.spec_applied", str(ind.get("dspec", "")) == "hightech")

func utility_lines() -> void:
	var sim := demo()
	sim.state["unlock_all"] = true
	sim.state["treasury"] = 5000000
	var cx := TerrainField.WORLD_CENTER
	var cz := TerrainField.WORLD_CENTER
	for tx in range(-6, 7):
		for tz in range(-6, 7):
			sim.owned_tiles[CitySimulation.tile_of(Vector3(cx + tx * CitySimulation.TILE, 0, cz + tz * CitySimulation.TILE))] = true
	var far := Vector3.INF
	for k in range(200):
		var ang := TAU * float(k) / 50.0
		var p := Vector3(cx + cos(ang) * (1400.0 + float(k / 50) * 300.0), 0, cz + sin(ang) * (1400.0 + float(k / 50) * 300.0))
		var ok := true
		for dx in [-160.0, 0.0, 160.0]:
			if TerrainField.is_water(p.x + dx, p.z) or TerrainField.is_water(p.x + dx, p.z + 40.0):
				ok = false
		if ok and sim.roads.distance_to_roads(p, 600.0) >= 600.0:
			far = p
			break
	check("utility.site", far != Vector3.INF)
	var a := far + Vector3(-150, 0, 0)
	sim.build_road(a, far + Vector3(150, 0, 0), RoadNetwork.RoadType.TWO_LANE)
	sim.place_service("park", far + Vector3(0, 0, 30), 0.0)
	run_days(sim, 1)
	var park: Dictionary = sim.buildings[sim.buildings.size() - 1]
	check("utility.island_unpowered", not park["has_power"], str(park.get("util_why", "")))
	var best := INF
	var tgt := Vector3.ZERO
	for sg in sim.roads.segments.values():
		var d := Vector2(sg["p1"].x - far.x, sg["p1"].z - far.z).length()
		if d > 400.0 and d < best:
			best = d
			tgt = sg["p1"]
	var n := int(ceil(best / 3500.0))
	var prev := a
	for i in range(1, n + 1):
		var q := a.lerp(tgt, float(i) / float(n))
		sim.build_utility_line("power", prev, q)
		prev = q
	run_days(sim, 1)
	check("utility.line_powers_island", park["has_power"])

func fire_dispatch() -> void:
	var sim := demo()
	run_days(sim, 1)
	var fs: Dictionary = {}
	for x in sim.buildings:
		if x["type"] == "fire":
			fs = x
			break
	var near: Dictionary = {}
	for x in sim.buildings:
		if x["zoned"] and x["status"] == "active" and Vector2(x["pos"].x - fs["pos"].x, x["pos"].z - fs["pos"].z).length() < 200.0:
			near = x
			break
	sim.ignite(near)
	check("fire.dispatched", near.has("fire_unit"))
	for i in range(600):
		sim.step_frame(0.1, 1.0)
		if near["status"] != "burning":
			break
	check("fire.extinguished", near["status"] == "active" and sim.buildings.has(near), "resp=%.1f" % sim.fleet.avg("fire"))

func traffic() -> void:
	var sim := demo()
	var sig := 0
	for nid in sim.roads.nodes.keys():
		if sim.roads.is_signalized(nid):
			sig += 1
	check("traffic.signals", sig > 0, str(sig))
	var waits := 0
	for i in range(int(CitySimulation.DAY_SECONDS) * 5):
		sim.step_frame(0.2, 1.0)
		waits = maxi(waits, sim.signal_waits)
	check("traffic.cars_wait_at_red", waits > 0, str(waits))
	var sid := -1
	for s in sim.roads.segments.values():
		if int(s["type"]) == RoadNetwork.RoadType.TWO_LANE and float(s["length"]) > 60.0 and not s.get("regional", false):
			sid = s["id"]
			break
	var sg: Dictionary = sim.roads.segments[sid]
	sim.toggle_oneway(sid)
	var back := sim.roads.find_route(sg["end_id"], sg["start_id"])
	check("traffic.oneway_respected", not (back.get("segments", []) as Array).has(sid))

func commute() -> void:
	var sim := demo()
	run_days(sim, 1)
	var trips := 0
	for v in sim.vehicles:
		if v.has("trip"):
			trips += 1
	check("commute.trips", trips > sim.vehicles.size() / 2, "%d/%d" % [trips, sim.vehicles.size()])
	# morning rush: more cars than at night
	sim.state["time_hours"] = 3.0
	var night := sim.target_vehicle_count()
	sim.state["time_hours"] = 8.0
	var rush := sim.target_vehicle_count()
	check("commute.rush_hour", rush > night, "%d > %d" % [rush, night])

func dust_scenario() -> void:
	var good := CitySimulation.new()
	good.start_scenario("dust")
	good.state["unlock_all"] = true
	good.state["treasury"] = 400000
	good.set_policy("dust", true)
	good.set_policy("transit_free", true)
	good.set_policy("greenbelt", true)
	var ids: Array = []
	for b in good.buildings:
		if b["type"] == "ind" and ids.size() < 6:
			ids.append(b["id"])
	for bid in ids:
		good.bulldoze_by_id(bid)
	run_days(good, 13)
	var bad := CitySimulation.new()
	bad.start_scenario("dust")
	run_days(bad, 13)
	check("scenario.dust_winnable", str(good.state["sc_result"]) == "win", str(good.state["sc_result"]))
	check("scenario.dust_needs_action", str(bad.state["sc_result"]) == "lose", str(bad.state["sc_result"]))

func save_roundtrip() -> void:
	var sim := demo()
	sim.state["unlock_all"] = true
	run_days(sim, 1)
	sim.take_loan("small")
	var did := sim.create_district(sim.buildings[10]["pos"], 100.0, "저장동")
	var err := SaveSystem.save(sim, "ci_slot", {})
	var s2 := CitySimulation.new()
	var lerr := SaveSystem.load_into(s2, "ci_slot", {})
	SaveSystem.delete("ci_slot")
	check("save.ok", err == "" and (lerr == "" or lerr == "OK_TERRAIN"), err + lerr)
	check("save.buildings", s2.buildings.size() == sim.buildings.size(), "%d/%d" % [s2.buildings.size(), sim.buildings.size()])
	check("save.loans_districts", (s2.state["loans"] as Array).size() == 1 and not s2.districts.find_by_name("저장동").is_empty())
	check("save.utility", s2.util.lines.size() == sim.util.lines.size())

# v1.14: junction signal override, per-service budgets, undo of road/zone/bulldoze/oneway/signal actions
func stage1_controls() -> void:
	var sim := demo()
	sim.state["unlock_all"] = true
	sim.state["treasury"] = 5000000
	run_days(sim, 0.3)
	# --- signals
	var jn := -1
	for nid in sim.roads.nodes.keys():
		if sim.roads.can_control_signal(nid) and sim.roads.is_signalized(nid):
			jn = nid
			break
	sim.set_signal_mode(jn, RoadNetwork.SIG_OFF)
	var off_ok := jn >= 0 and not sim.roads.is_signalized(jn)
	sim.set_signal_mode(jn, RoadNetwork.SIG_ON)
	var r2 := RoadNetwork.new()
	r2.from_dict(sim.roads.to_dict())
	check("signal.modes", off_ok and sim.roads.is_signalized(jn) and r2.signal_mode(jn) == RoadNetwork.SIG_ON and r2.is_signalized(jn))
	sim.set_signal_mode(jn, RoadNetwork.SIG_AUTO)
	# --- budgets
	sim.run_tick(0.0)
	var up0 := int(sim.state["upkeep_services"])
	var pow0 := float(sim.state.get("power_prod", 0.0))
	for k in CitySimulation.BUDGET_KEYS:
		sim.set_budget(k, 0.5)
	sim.run_tick(0.0)
	var up1 := int(sim.state["upkeep_services"])
	var pow1 := float(sim.state.get("power_prod", 0.0))
	check("budget.scales", up1 < up0 * 0.6 and (pow0 == 0.0 or pow1 < pow0), "upkeep %d→%d power %.0f→%.0f" % [up0, up1, pow0, pow1])
	sim.set_budget("fire", 1.3)
	var err := SaveSystem.save(sim, "ci_s1", {})
	var s2 := CitySimulation.new()
	SaveSystem.load_into(s2, "ci_s1", {})
	SaveSystem.delete("ci_s1")
	var s3 := CitySimulation.new()
	s3.new_city()
	check("budget.persist", err == "" and is_equal_approx(s2.budget("fire"), 1.3) and is_equal_approx(s2.budget("power"), 0.5) and is_equal_approx(s3.budget("fire"), 1.0))
	for k in CitySimulation.BUDGET_KEYS:
		sim.set_budget(k, 1.0)
	# --- undo: road crossing an existing street (splits it, may clear buildings)
	var undo := UndoStack.new(sim)
	var sid := -1
	for s in sim.roads.segments.values():
		if int(s["type"]) == RoadNetwork.RoadType.TWO_LANE and float(s["length"]) > 80.0 and not s.get("regional", false) and int(s.get("elev", 0)) == 0 and not s["is_bridge"]:
			sid = s["id"]
			break
	var sg: Dictionary = sim.roads.segments[sid]
	var mid := sim.roads.sample_pos(sg, 0.5)
	var dir := (sg["p2"] - sg["p1"]) as Vector3
	var perp := Vector3(-dir.z, 0, dir.x).normalized()
	var a := mid - perp * 70.0
	var b := mid + perp * 70.0
	var seg_ids := sim.roads.segments.keys()
	seg_ids.sort()
	var nb := sim.buildings.size()
	var tr0 := int(sim.state["treasury"])
	var rr := Rect2(Vector2(a.x, a.z), Vector2.ZERO).expand(Vector2(b.x, b.z)).grow(60.0)
	var res: Dictionary = undo.single("도로 건설", rr, func(): return sim.build_road(a, b, RoadNetwork.RoadType.TWO_LANE))
	var built := not res.is_empty() and sim.roads.segments.size() > seg_ids.size()
	undo.undo()
	var after := sim.roads.segments.keys()
	after.sort()
	check("undo.road", built and after == seg_ids and sim.buildings.size() == nb and int(sim.state["treasury"]) == tr0,
		"built=%s segs %d/%d blds %d/%d ₩%d" % [built, after.size(), seg_ids.size(), sim.buildings.size(), nb, int(sim.state["treasury"]) - tr0])
	# --- undo: bulldoze a zoned building, then oneway + signal toggles
	var vic: Dictionary = {}
	for x in sim.buildings:
		if x["zoned"] and x["status"] == "active" and float(x["w"]) <= 30.0 and x["type"] != "apt_complex":
			vic = x
			break
	var vid: int = vic["id"]
	var vpos: Vector3 = vic["pos"]
	undo.single("건물 철거", Rect2(vpos.x - 30, vpos.z - 30, 60, 60), func(): return sim.bulldoze_by_id(vid))
	var gone := not sim._b_index.has(vid)
	undo.undo()
	check("undo.bulldoze", gone and sim._b_index.has(vid) and sim.get_building(vid)["type"] == vic["type"])
	var sg2: Dictionary = sim.roads.segments[sid]
	undo.single("일방통행", (sg2["aabb"] as Rect2).grow(4.0), func(): return sim.toggle_oneway(sid))
	var ow_set := int(sim.roads.segments[sid].get("oneway", 0)) != 0
	var jp: Vector3 = sim.roads.nodes[jn]["pos"]
	undo.single("신호", Rect2(jp.x - 6, jp.z - 6, 12, 12), func(): return sim.cycle_signal_mode(jn))
	var sig_set := sim.roads.signal_mode(jn) != RoadNetwork.SIG_AUTO
	undo.undo()
	undo.undo()
	check("undo.oneway_signal", ow_set and sig_set and int(sim.roads.segments[sid].get("oneway", 0)) == 0 and sim.roads.signal_mode(jn) == RoadNetwork.SIG_AUTO)
	# --- undo: zone painting
	var cell_pos: Vector3 = vpos
	var before := {}
	for cid in sim.zones.query_radius(cell_pos, 20.0):
		before[cid] = int(sim.zones.cells[cid]["zone"])
	undo.begin("용도지역 해제")
	undo.act(Rect2(cell_pos.x - 24, cell_pos.z - 24, 48, 48), func(): sim.paint_zone(cell_pos, 20.0, 0))
	undo.commit()
	var cleared := false
	for cid in before.keys():
		if int(before[cid]) != 0 and sim.zones.cells.has(cid) and int(sim.zones.cells[cid]["zone"]) == 0:
			cleared = true
	undo.undo()
	var same := true
	for cid in before.keys():
		var c := sim.zones.cell_at(sim.zones.cells[cid]["pos"]) if sim.zones.cells.has(cid) else {}
		if c.is_empty() or int(c["zone"]) != int(before[cid]):
			same = false
	check("undo.zone", cleared and same and not before.is_empty() and not undo.can_undo(), "%d cells" % before.size())
	run_days(sim, 0.2)
	check("undo.sim_stable", sim.buildings.size() > 0 and int(sim.state["population"]) > 0)

# v1.15: synthesized sound effects & seamless ambience loops, ambience mix rule, audio settings persistence
static func _pcm(w: AudioStreamWAV, i: int) -> float:
	return float(w.data.decode_s16(i * 2)) / 32000.0

func audio_synth() -> void:
	var t0 := Time.get_ticks_msec()
	var ok := true
	var info := ""
	for n in GameAudio.SFX_NAMES:
		var w := GameAudio.make_sfx(n)
		var peak := 0.0
		for i in range(0, w.data.size() / 2, 3):
			peak = maxf(peak, absf(_pcm(w, i)))
		if w.data.size() < 1000 or peak < 0.05 or peak > 1.0:
			ok = false
			info += " %s peak=%.2f" % [n, peak]
	check("audio.sfx", ok, "%d effects%s" % [GameAudio.SFX_NAMES.size(), info])
	var t1 := Time.get_ticks_msec()
	var seam := true
	info = ""
	for n in GameAudio.AMB_NAMES:
		var w := GameAudio.make_ambience(n)
		var cnt := w.data.size() / 2
		var peak := 0.0
		var step := 0.0
		for i in range(1, cnt):
			var a := _pcm(w, i)
			peak = maxf(peak, absf(a))
			step = maxf(step, absf(a - _pcm(w, i - 1)))
		var jump := absf(_pcm(w, 0) - _pcm(w, cnt - 1))
		if w.loop_mode != AudioStreamWAV.LOOP_FORWARD or w.loop_end != cnt or peak < 0.02 or jump > step + 0.02:
			seam = false
		info += " %s(peak %.2f seam %.3f)" % [n, peak, jump]
	check("audio.ambience_loops", seam, "%s · synth %d+%d ms" % [info, t1 - t0, Time.get_ticks_msec() - t1])
	var close_day := GameAudio.ambience_mix(120.0, 13.0, 0.8, false)
	var far_day := GameAudio.ambience_mix(3000.0, 13.0, 0.8, false)
	var close_night := GameAudio.ambience_mix(120.0, 1.0, 0.2, false)
	var paused := GameAudio.ambience_mix(120.0, 13.0, 0.8, true)
	check("audio.mix", close_day["traffic"] > far_day["traffic"] and far_day["wind"] > close_day["wind"]
		and close_night["crickets"] > close_night["birds"] and close_day["birds"] > close_night["birds"] and paused["traffic"] < close_day["traffic"])
	var ga := GameAudio.new()
	ga.enabled = false
	ga.cfg_path = "user://ci_audio.cfg"
	ga.vol["sfx"] = 0.35
	ga.muted = true
	ga.save_settings()
	var gb := GameAudio.new()
	gb.cfg_path = "user://ci_audio.cfg"
	gb.load_settings()
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://ci_audio.cfg"))
	check("audio.settings", is_equal_approx(float(gb.vol["sfx"]), 0.35) and gb.muted and is_equal_approx(float(gb.vol["master"]), 0.8))
	ga.free()
	gb.free()

# v1.15: mobile large-city optimizations (merged simple towers/apts/parks, no Label3Ds, sim vehicle/fleet limits & zoned_row0)
func mobile_large_city() -> void:
	var bb := BuildingBuilder.new()
	bb.mobile_simple = true
	bb.no_labels = true
	var labels := 0
	for spec in [["tower", 30.0, 30.0, 220.0], ["apt_complex", 90.0, 70.0, 60.0], ["park", 32.0, 32.0, 4.0], ["res_high", 24.0, 24.0, 40.0]]:
		var b := {"id": 101, "type": spec[0], "pos": Vector3.ZERO, "yaw": 0.0, "w": spec[1], "d": spec[2], "h": spec[3],
			"level": 3, "style": 2, "status": "active", "zoned": spec[0] == "res_high", "name": "테스트단지"}
		var n := bb.build_building(b)
		labels += n.find_children("*", "Label3D", true, false).size()
		var merged := n.get_meta("merged") as MeshInstance3D if n.has_meta("merged") else null
		if merged == null or merged.mesh == null or merged.mesh.get_surface_count() == 0:
			labels = 999
		n.free()
	check("mobile.simple_meshes_no_labels", labels == 0, "labels=%d" % labels)
	var sim := demo()
	sim.vehicle_limit = 45
	sim.fleet.max_units = 20
	run_days(sim, 0.5)
	check("mobile.sim_caps", sim.vehicles.size() <= 45 and sim.fleet.units.size() <= 20, "veh=%d fleet=%d" % [sim.vehicles.size(), sim.fleet.units.size()])
	check("mobile.zoned_row0_index", sim.zones.zoned_row0.size() < sim.zones.cells.size(), "row0=%d/%d" % [sim.zones.zoned_row0.size(), sim.zones.cells.size()])

# Stage 3: vehicle/road inspection, traffic routes view, transit line manager & save compatibility
func stage3_diagnostics_and_transit() -> void:
	var sim := demo()
	for _i in range(40):
		sim.step_frame(0.15, 1.0)
	var v_ok := false
	var v_info := ""
	if not sim.vehicles.is_empty():
		var v0: Dictionary = sim.vehicles[0]
		var found := sim.find_vehicle(int(v0["id"]))
		var s := sim.vehicle_summary(found)
		v_ok = not found.is_empty() and str(s.get("title", "")) != "" and str(s.get("origin", "")) != "" and str(s.get("dest", "")) != "" and not (s.get("segs", []) as Array).is_empty()
		v_info = "%s %s->%s segs=%d" % [str(s.get("title", "")), str(s.get("origin", "")), str(s.get("dest", "")), (s.get("segs", []) as Array).size()]
	check("stage3.vehicle_inspect", v_ok, v_info)
	var best_n := 0
	for sid in sim.roads.segments.keys():
		best_n = maxi(best_n, int(sim.routes_for_segment(int(sid), 40)["total"]))
	var b_info := {}
	for b in sim.buildings:
		if b["zoned"] and b["status"] == "active":
			b_info = sim.routes_for_building(int(b["id"]), 24)
			if int(b_info["total"]) > 0:
				break
	check("stage3.routes_view", best_n > 0 and not b_info.is_empty(), "peak_seg_trips=%d bld_trips=%d" % [best_n, int(b_info.get("total", 0))])
	var m_ok := false
	var b_ok := false
	var save_ok := false
	if not sim.metro_lines.is_empty() and not sim.bus_lines.is_empty():
		var ml_id := int(sim.metro_lines[0]["id"])
		var bl_id := int(sim.bus_lines[0]["id"])
		var new_mcol := Color(0.95, 0.25, 0.45)
		var new_bcol := Color(0.15, 0.85, 0.55)
		m_ok = sim.metro_rename_line(ml_id, "급행1호선") and sim.metro_set_color(ml_id, new_mcol)
		var up0 := sim.line_daily_upkeep(sim.bus_lines[0], false)
		var bc := sim.bus_set_count(bl_id, 7)
		var up1 := sim.line_daily_upkeep(sim.bus_lines[0], false)
		b_ok = sim.bus_rename_line(bl_id, "순환77번") and sim.bus_set_color(bl_id, new_bcol) and bc == 7 and sim.line_bus_count(sim.bus_lines[0]) == 7 and up1 > up0
		var d := sim.to_dict()
		var s2 := CitySimulation.new()
		s2.load_dict(d)
		var ml2 := s2.find_line(s2.metro_lines, ml_id)
		var bl2 := s2.find_line(s2.bus_lines, bl_id)
		var rt_ok := str(ml2.get("name", "")) == "급행1호선" and (ml2.get("color", Color.BLACK) as Color).is_equal_approx(new_mcol) \
			and str(bl2.get("name", "")) == "순환77번" and int(bl2.get("buses_override", -1)) == 7 and s2.line_bus_count(bl2) == 7
		# Legacy save compatibility: strip color & buses_override keys
		for l in d["metro_lines"]:
			(l as Dictionary).erase("color")
		for l in d["bus_lines"]:
			(l as Dictionary).erase("color")
			(l as Dictionary).erase("buses_override")
		var s3 := CitySimulation.new()
		s3.load_dict(d)
		var bl3 := s3.find_line(s3.bus_lines, bl_id)
		var leg_ok := not bl3.is_empty() and s3.line_bus_count(bl3) >= 1 and bl3.has("color")
		save_ok = rt_ok and leg_ok
	check("stage3.transit_manager", m_ok and b_ok, "metro=%s bus=%s" % [m_ok, b_ok])
	check("stage3.transit_save_roundtrip", save_ok)

# Priority #2: 90°/parallel road guides, service building relocate+undo, ramp/bus/ped routing, roundabout & IC prefabs, milestone popup data
func road_craft_and_ux() -> void:
	var sim := CitySimulation.new()
	sim.new_city()
	sim.state["unlock_all"] = true
	sim.state["treasury"] = 2000000
	var cx: float = TerrainField.WORLD_CENTER
	var cz: float = TerrainField.WORLD_CENTER
	# 1. 90° perpendicular & parallel guides
	var a := Vector3(cx + 420.0, 24.0, cz + 180.0)
	var b := Vector3(cx + 580.0, 24.0, cz + 180.0)
	sim.build_road(a, b, RoadNetwork.RoadType.FOUR_LANE)
	var end_pos: Vector3 = sim.roads.find_nearest_node(b, 15.0)["pos"]
	var g90 := sim.roads.snap_road_guide(end_pos, end_pos + Vector3(5.0, 0.0, 95.0))
	var gp := sim.roads.snap_road_guide(a + Vector3(0, 0, 64.0), a + Vector3(110.0, 0, 69.0))
	check("road_craft.guides_90_and_parallel",
		bool(g90["snapped"]) and str(g90["label"]) == "직각 90°" and absf((g90["pos"] as Vector3).x - end_pos.x) < 0.05 and (g90["guides"] as Array).size() >= 2
		and bool(gp["snapped"]) and str(gp["label"]).begins_with("평행 정렬"),
		"g90=%s gp=%s" % [str(g90["label"]), str(gp["label"])])
	# 2. Service building relocate (20% cost) + Ctrl+Z undo
	var undo := UndoStack.new(sim)
	var fp1 := Vector3(cx + 460.0, 24.0, cz + 152.0)
	var fp2 := Vector3(cx + 540.0, 24.0, cz + 152.0)
	var placed := sim.place_service("fire", fp1, 0.0)
	var fb: Dictionary = {}
	for bld in sim.buildings:
		if bld["type"] == "fire":
			fb = bld
			break
	var rel_ok := false
	if placed and not fb.is_empty():
		var bid := int(fb["id"])
		var orig_pos: Vector3 = fb["pos"]
		var t_before := int(sim.state["treasury"])
		var rcost := sim.relocate_cost(fb)
		var area := Rect2(orig_pos.x - 60, orig_pos.z - 60, 120, 120).merge(Rect2(fp2.x - 60, fp2.z - 60, 120, 120))
		var moved: bool = undo.single("소방서 이전", area, func(): return sim.relocate_building(bid, fp2, 0.0), true)
		var pos_moved := (fb["pos"] as Vector3).distance_to(orig_pos) > 30.0
		var paid_ok := (t_before - int(sim.state["treasury"])) == rcost
		var u_lbl := undo.undo()
		var restored := (fb["pos"] as Vector3).distance_to(orig_pos) < 0.1 and int(sim.state["treasury"]) == t_before
		rel_ok = moved and pos_moved and paid_ok and u_lbl == "소방서 이전" and restored
	check("road_craft.relocate_and_undo", rel_ok)
	# 3. Special road types: 1-lane one-way ramp, bus-only road, pedestrian street routing restrictions
	var ra := Vector3(cx + 420.0, 24.0, cz - 140.0)
	var rb := Vector3(cx + 520.0, 24.0, cz - 140.0)
	var ramp_res := sim.build_road(ra, rb, RoadNetwork.RoadType.RAMP)
	var ramp_seg: Dictionary = sim.roads.segments[int(ramp_res["created"][0])] if not ramp_res.is_empty() else {}
	var ramp_ow: bool = int(ramp_seg.get("oneway", 0)) == 1
	var ba := Vector3(cx + 420.0, 24.0, cz - 200.0)
	var bb := Vector3(cx + 540.0, 24.0, cz - 200.0)
	var bus_res := sim.build_road(ba, bb, RoadNetwork.RoadType.BUS_LANE)
	var bus_seg: Dictionary = sim.roads.segments[int(bus_res["created"][0])] if not bus_res.is_empty() else {}
	var bn0 := int(bus_seg.get("start_id", -1)); var bn1 := int(bus_seg.get("end_id", -1))
	var bus_rules: bool = not bool(sim.roads.find_route(bn0, bn1, "car")["found"]) and bool(sim.roads.find_route(bn0, bn1, "bus")["found"]) and bool(sim.roads.find_route(bn0, bn1, "service")["found"])
	var pa := Vector3(cx + 420.0, 24.0, cz - 260.0)
	var pb := Vector3(cx + 540.0, 24.0, cz - 260.0)
	var ped_res := sim.build_road(pa, pb, RoadNetwork.RoadType.PEDESTRIAN)
	var ped_seg: Dictionary = sim.roads.segments[int(ped_res["created"][0])] if not ped_res.is_empty() else {}
	var pn0 := int(ped_seg.get("start_id", -1)); var pn1 := int(ped_seg.get("end_id", -1))
	var ped_rules: bool = not bool(sim.roads.find_route(pn0, pn1, "car")["found"]) and not bool(sim.roads.find_route(pn0, pn1, "bus")["found"]) and bool(sim.roads.find_route(pn0, pn1, "service")["found"])
	check("road_craft.special_roads_routing", ramp_ow and bus_rules and ped_rules, "ramp=%s bus=%s ped=%s" % [ramp_ow, bus_rules, ped_rules])
	# 4. Roundabout & Diamond IC prefabs + vehicle routing through IC ramp
	var rb_ok := sim.place_road_prefab("roundabout_s", Vector3(cx + 660.0, 24.0, cz + 60.0), 0.0)
	var ic_c := Vector3(cx + 660.0, 24.0, cz - 160.0)
	var ic_ok := sim.place_road_prefab("diamond_ic", ic_c, 0.0)
	var ic_w := sim.roads.find_nearest_node(ic_c + Vector3(-116.0, 0.0, 0.0), 10.0)
	var ic_s := sim.roads.find_nearest_node(ic_c + Vector3(0.0, 0.0, 86.0), 10.0)
	var ic_route := sim.roads.find_route(int(ic_w.get("id", -1)), int(ic_s.get("id", -1)), "car")
	check("road_craft.prefabs_roundabout_ic", rb_ok and ic_ok and bool(ic_route["found"]),
		"rb=%s ic=%s ic_route=%s" % [rb_ok, ic_ok, ic_route["found"]])
	# 5. Milestone unlock summary
	var mu1 := sim.milestone_unlocks(CitySimulation.BUS_MS)
	var mu2 := sim.milestone_unlocks(2)
	var mu_ok: bool = (mu1["extras"] as Array).has("시내버스 노선") and str(mu2["name"]) == "면 소재지" and (mu2["roads"] as Array).has("버스전용도로") and int(mu2["now_tiles"]) >= int(mu2["prev_tiles"])
	check("road_craft.milestone_unlocks", mu_ok, "ms1_extras=%d ms2_roads=%d" % [(mu1["extras"] as Array).size(), (mu2["roads"] as Array).size()])

# Real-city example map: terrain landmarks, city build, a day of simulation, save/load across maps
func uiwang_map() -> void:
	var sim := CitySimulation.new()
	SaveSystem.save(sim, "ci_default", {})
	TerrainField.set_map("uiwang")
	TerrainField.ensure_grid()
	var g := RealCities.geo()
	var lake := UiwangMap.to_world(g["lakes"][0][0], g["lakes"][0][1])
	var peak := UiwangMap.to_world(g["peaks"][0][0], g["peaks"][0][1])
	var hall := UiwangMap.to_world(0, 0)
	check("uiwang.terrain", TerrainField.is_water(lake.x, lake.y) and TerrainField.sample_height(peak.x, peak.y) > 350.0 and not TerrainField.is_water(hall.x, hall.y))
	UiwangMap.build(sim)
	var pop := int(sim.state["population"])
	check("uiwang.build", pop > 120000 and pop < 220000 and UiwangMap._log.size() <= 3, "pop=%d skipped=%d" % [pop, UiwangMap._log.size()])
	run_days(sim, 1)
	check("uiwang.stable", int(sim.state["population"]) > int(pop * 0.85) and int(sim.state["util_nogrid"]) == 0, "pop=%d" % int(sim.state["population"]))
	check("uiwang.districts", sim.districts.list.size() == 6 and not sim.districts.find_by_name("부곡동").is_empty())
	var err := SaveSystem.save(sim, "ci_uiwang", {})
	TerrainField.set_map("default")
	var s2 := CitySimulation.new()
	check("uiwang.save_needs_map", SaveSystem.load_into(s2, "ci_uiwang", {}) == "MAP:uiwang" and err == "")
	check("uiwang.default_save_loads", SaveSystem.load_into(s2, "ci_default", {}) in ["", "OK_TERRAIN"])
	SaveSystem.delete("ci_uiwang")
	SaveSystem.delete("ci_default")

func ai_tools() -> void:
	var sim := demo()
	var tools := CityAITools.new(sim, null)
	var st: Dictionary = tools.execute("get_city_status", {})
	check("ai.status", st.get("ok", false) and st.has("utility_networks") and st.has("traffic") and st.has("service_vehicles"))
	var bad: Dictionary = tools.execute("manage_district", {"action": "policy", "name": "없는동", "policy": "noise"})
	check("ai.error_path", not bad.get("ok", true))
	check("ai.definitions", CityAITools.definitions().size() >= 19, str(CityAITools.definitions().size()))

# Metropolis map: coastal terrain and the baked Manhattan snapshot (towers at real heights, subway, neighbourhoods)
func newyork_map() -> void:
	TerrainField.set_map("newyork")
	TerrainField.ensure_grid()
	var hudson := RealCities.to_world(-1900, 1500)
	var midtown := RealCities.to_world(-760, -1700)
	check("newyork.terrain", TerrainField.is_water(hudson.x, hudson.y) and not TerrainField.is_water(midtown.x, midtown.y))
	var sim := CitySimulation.new()
	RealCities.build(sim)
	var towers := 0
	var tallest := 0.0
	for b in sim.buildings:
		if b["type"] == "tower" or b["type"] == "tower_res":
			towers += 1
			tallest = maxf(tallest, float(b["h"]))
	var pop := int(sim.state["population"])
	check("newyork.city", pop > 1000000 and pop < 3000000 and towers > 3000 and tallest > 400.0,
		"pop=%d towers=%d tallest=%dm" % [pop, towers, int(tallest)])
	check("newyork.transit_districts", sim.metro_lines.size() >= 15 and sim.districts.list.size() >= 20,
		"lines=%d districts=%d" % [sim.metro_lines.size(), sim.districts.list.size()])
	TerrainField.set_map("default")

# Korean metropolis: central Seoul with the 한강, apartment complexes, offices at real heights, subway, 자치구
func seoul_map() -> void:
	TerrainField.set_map("seoul")
	TerrainField.ensure_grid()
	var han := RealCities.to_world(0, -2500)
	var namsan := RealCities.to_world(-1088, 1296)
	var gwanghwamun := RealCities.to_world(-1768, 3330)
	check("seoul.terrain", TerrainField.is_water(han.x, han.y) and TerrainField.sample_height(namsan.x, namsan.y) > 150.0
		and not TerrainField.is_water(gwanghwamun.x, gwanghwamun.y))
	var sim := CitySimulation.new()
	RealCities.build(sim)
	var complexes := 0
	var towers := 0
	for b in sim.buildings:
		if b["type"] == "apt_complex":
			complexes += 1
		elif b["type"] == "tower" or b["type"] == "tower_res":
			towers += 1
	var pop := int(sim.state["population"])
	check("seoul.city", pop > 1500000 and complexes > 500 and towers > 500, "pop=%d complexes=%d towers=%d" % [pop, complexes, towers])
	check("seoul.transit_districts", sim.metro_lines.size() >= 8 and sim.districts.list.size() >= 10,
		"lines=%d districts=%d" % [sim.metro_lines.size(), sim.districts.list.size()])
	# Mobile mega-city simulator benchmark on 4.5M Seoul: binary baseline + macro fast-forward + OD cache + Min-Heap isochrone
	var slab := SimLab.new()
	var d0 := int(sim.state["day"])
	var t_b0 := Time.get_ticks_msec()
	slab.capture_baseline(sim, "서울 기준선")
	var base_ms := Time.get_ticks_msec() - t_b0
	var t_ff0 := Time.get_ticks_msec()
	var scmp := slab.fast_forward(sim, 10, 1394)
	var ff_ms := Time.get_ticks_msec() - t_ff0
	var t_c0 := Time.get_ticks_msec()
	var od_cached := TransportAnalytics.compute_od_and_vc(sim)
	var od_ms := Time.get_ticks_msec() - t_c0
	var t_iso0 := Time.get_ticks_msec()
	var s_iso := TransportAnalytics.compute_isochrone(sim, Vector3(gwanghwamun.x, 24.0, gwanghwamun.y), "transit", 30.0)
	var iso_ms := Time.get_ticks_msec() - t_iso0
	var rerr := slab.restore_baseline(sim)
	SimLab.delete_baseline()
	check("simlab.mobile_seoul_fast_sim",
		bool(scmp.get("has_baseline", false)) and int(scmp["day_after"]) == d0 + 10
		and (rerr == "" or rerr == "OK_TERRAIN") and int(sim.state["day"]) == d0
		and od_ms < 25 and bool(s_iso.get("ok", false)) and int(s_iso["population"]) > 10000 and not od_cached.is_empty(),
		"base=%dms ff10d=%dms od_cache=%dms iso=%dms(pop=%d)" % [base_ms, ff_ms, od_ms, iso_ms, int(s_iso.get("population", 0))])
	TerrainField.set_map("default")

# Stage 4: terraforming + road/building protection, tree brush, waterfront quays, new power & park variety
func stage4_landscape_and_variety() -> void:
	TerrainField.set_map("default")
	var sim := demo()
	sim.state["unlock_all"] = true
	sim.state["treasury"] = 1000000

	# 1) Terraforming raise/lower/flatten/smooth + road protection + sparse edit roundtrip
	var open_p := CityAITools.to_world(620, 140)
	var h0 := TerrainField.sample_height(open_p.x, open_p.z)
	var ch_up := sim.terraform(open_p, 48.0, "raise", 0.0, 4.0)
	var h1 := TerrainField.sample_height(open_p.x, open_p.z)
	sim.terraform(open_p, 48.0, "flatten", h0 + 1.5, 4.0)
	var h2 := TerrainField.sample_height(open_p.x, open_p.z)
	sim.terraform(open_p, 48.0, "smooth", 0.0, 2.0)
	# Verify road protection: sculpt right on top of an existing road segment midpoint
	var prot_ok := true
	if not sim.roads.segments.is_empty():
		var sg: Dictionary = sim.roads.segments[sim.roads.segments.keys()[0]]
		var rmid := sim.roads.sample_pos(sg, 0.5)
		var rh0 := TerrainField.sample_height(rmid.x, rmid.z)
		sim.terraform(rmid, 24.0, "raise", 0.0, 6.0)
		var rh1 := TerrainField.sample_height(rmid.x, rmid.z)
		prot_ok = absf(rh1 - rh0) < 0.05
	var edits := TerrainField.export_edits()
	TerrainField.reset_edits()
	var h_reset := TerrainField.sample_height(open_p.x, open_p.z)
	TerrainField.apply_edits(edits)
	var h_reapplied := TerrainField.sample_height(open_p.x, open_p.z)
	check("stage4.terraform_and_protect",
		ch_up > 0 and h1 > h0 + 1.0 and absf(h2 - (h0 + 1.5)) < 1.5 and prot_ok and edits.size() > 0 and absf(h_reset - h0) < 0.05 and h_reapplied > h0 + 0.2,
		"h0=%.1f h1=%.1f h2=%.1f edits=%d prot=%s" % [h0, h1, h2, edits.size(), str(prot_ok)])

	# 2) Tree planting/erasing + Waterfront Quay + Save/Load roundtrip + legacy save compatibility
	var t_pos := CityAITools.to_world(560, 220)
	var planted := sim.plant_trees(t_pos, 42.0, 2)
	var qa := CityAITools.to_world(500, -180)
	var qb := CityAITools.to_world(500, -80)
	var qres := sim.build_quay(qa, qb)
	var saved := sim.to_dict()
	var sim2 := CitySimulation.new()
	sim2.load_dict(saved)
	var rt_ok: bool = sim2.planted_trees.size() == sim.planted_trees.size() and sim2.quays.size() == 1 and TerrainField.export_edits().size() > 0
	var erased := sim2.erase_trees(t_pos, 50.0)
	var bq_ok := sim2.bulldoze_quay_near((qa + qb) * 0.5, 20.0)
	# Legacy save (missing trees/quays/terrain_edits keys) still loads cleanly
	saved.erase("trees"); saved.erase("quays"); saved.erase("terrain_edits")
	var sim3 := CitySimulation.new()
	sim3.load_dict(saved)
	var legacy_ok := sim3.planted_trees.is_empty() and sim3.quays.is_empty()
	check("stage4.trees_and_quays",
		planted > 0 and not qres.is_empty() and rt_ok and erased == planted and bq_ok and sim2.quays.is_empty() and legacy_ok,
		"planted=%d quays=%d erased=%d bq=%s legacy=%s" % [planted, sim.quays.size(), erased, str(bq_ok), str(legacy_ok)])

	# 3) New Power Plants (coal_plant, gas_plant) & Parks (plaza, sports_park, botanical)
	TerrainField.reset_edits()
	var sim4 := demo()
	sim4.state["unlock_all"] = true
	sim4.state["treasury"] = 2000000
	var ra := CityAITools.to_world(480, 200)
	var rb := CityAITools.to_world(800, 200)
	sim4.build_road(ra, rb, RoadNetwork.RoadType.FOUR_LANE)
	var ok_coal := sim4.place_service("coal_plant", CityAITools.to_world(530, 232), PI)
	var b_coal: Dictionary = sim4.buildings[-1] if ok_coal else {}
	var ok_gas := sim4.place_service("gas_plant", CityAITools.to_world(640, 234), PI)
	var b_gas: Dictionary = sim4.buildings[-1] if ok_gas else {}
	var ok_plaza := sim4.place_service("plaza", CityAITools.to_world(520, 172), 0.0)
	var b_plaza: Dictionary = sim4.buildings[-1] if ok_plaza else {}
	var ok_sport := sim4.place_service("sports_park", CityAITools.to_world(600, 170), 0.0)
	var b_sport: Dictionary = sim4.buildings[-1] if ok_sport else {}
	var ok_bot := sim4.place_service("botanical", CityAITools.to_world(700, 166), 0.0)
	var b_bot: Dictionary = sim4.buildings[-1] if ok_bot else {}
	sim4._recompute_maps()
	var poll_near_coal := sim4.sample_map("poll", b_coal.get("pos", Vector3.ZERO))
	var park_near_bot := sim4.sample_map("park", b_bot.get("pos", Vector3.ZERO))
	var all_placed: bool = ok_coal and ok_gas and ok_plaza and ok_sport and ok_bot
	check("stage4.power_and_parks",
		all_placed and poll_near_coal > 0.25 and park_near_bot > 0.4,
		"placed=%s coal_poll=%.2f bot_park=%.2f" % [str(all_placed), poll_near_coal, park_near_bot])

	# 4) BuildingBuilder procedural mesh instantiation for all 5 new building types (normal + mobile_simple)
	var bb := BuildingBuilder.new()
	bb.particles_enabled = false
	var mesh_ok := true
	for b in [b_coal, b_gas, b_plaza, b_sport, b_bot]:
		if b.is_empty():
			mesh_ok = false
			continue
		bb.mobile_simple = false
		var n1 := bb.build_building(b)
		if n1 == null or n1.get_child_count() == 0:
			mesh_ok = false
		n1.free()
		bb.mobile_simple = true
		var n2 := bb.build_building(b)
		if n2 == null or n2.get_child_count() == 0:
			mesh_ok = false
		n2.free()
	check("stage4.building_meshes", mesh_ok, "5 types x (normal + mobile_simple)")
	TerrainField.reset_edits()

# Sign anchoring & city-scale skyscraper balance regression checks
func signs_and_city_scale() -> void:
	# 1) Verify Korean vertical signs are strictly anchored to actual podium/wall heights & Z planes (zero floating)
	var bb := BuildingBuilder.new()
	bb.particles_enabled = false
	var anchor_ok := true
	var checked_labels := 0
	for spec in [
		["com_low", 14.6, 14.6, 8.0, 9.8, 14.6 * 0.5],
		["mixed", 22.6, 22.6, 38.0, 8.0, 22.6 * 0.43 + 1.0],
		["com_high", 22.6, 22.6, 52.0, 9.0, 22.6 * 0.46 + 1.0]
	]:
		var b := {"id": 202, "type": spec[0], "pos": Vector3.ZERO, "yaw": 0.0, "w": spec[1], "d": spec[2], "h": spec[3],
			"level": 3, "style": 1, "status": "active", "zoned": true, "name": ""}
		var n := bb.build_building(b)
		var lbs := n.find_children("*", "Label3D", true, false)
		if lbs.is_empty():
			anchor_ok = false
		for c in lbs:
			var lb: Label3D = c as Label3D
			checked_labels += 1
			if lb.position.y > float(spec[4]) or lb.position.y < 2.0 or lb.position.z > float(spec[5]):
				anchor_ok = false
		n.free()
	check("signs.wall_anchored", anchor_ok and checked_labels >= 6, "labels=%d" % checked_labels)

	# 2) Verify city-scale economic gating: small town stays mid-rise; large city unlocks true high-rise skyline
	var sim := CitySimulation.new()
	sim._reset_state()
	sim.state["population"] = 3500
	var b_com := sim._make_building("com_high", Vector3(TerrainField.WORLD_CENTER, 0, TerrainField.WORLD_CENTER), 0.0, 1)
	b_com["zoned"] = true; b_com["hmul"] = 1.0
	var b_off := sim._make_building("office", Vector3(TerrainField.WORLD_CENTER, 0, TerrainField.WORLD_CENTER), 0.0, 1)
	b_off["zoned"] = true; b_off["hmul"] = 1.0
	sim._apply_level_stats(b_com)
	sim._apply_level_stats(b_off)
	var small_com_tgt := sim._target_level(b_com, 75.0)
	var small_off_tgt := sim._target_level(b_off, 75.0)
	var hint_small := sim.level_gate_hint(b_com)
	sim.state["population"] = 26000
	var big_com_tgt := sim._target_level(b_com, 75.0)
	var big_off_tgt := sim._target_level(b_off, 75.0)
	var zone_order_ok: bool = CitySimulation.ZONE_MS[ZoneGrid.Zone.COM_HIGH] == 4 and CitySimulation.ZONE_MS[ZoneGrid.Zone.MIXED] == 4 and CitySimulation.ZONE_MS[ZoneGrid.Zone.OFFICE] == 5
	check("balance.city_scale_skyline",
		float(b_com["h"]) <= 20.0 and float(b_off["h"]) <= 24.0 and small_com_tgt == 1 and small_off_tgt == 1 and big_com_tgt == 3 and big_off_tgt == 3 and hint_small != "" and zone_order_ok,
		"lv1_h=%.0f/%.0f small=%d/%d big=%d/%d" % [float(b_com["h"]), float(b_off["h"]), small_com_tgt, small_off_tgt, big_com_tgt, big_off_tgt])

# Save backup / restore (MV3D1 clipboard code + external .mvsave file export/import)
func backup_and_restore() -> void:
	var sim := demo()
	sim.state["unlock_all"] = true
	sim.state["city_name"] = "백업도시"
	run_days(sim, 0.5)
	sim.create_district(sim.buildings[8]["pos"], 90.0, "백업동")
	var extra_in := {"light": 2, "speed": 2.0}

	# 1) Clipboard backup code roundtrip + whitespace tolerance + invalid input rejection
	var code := SaveSystem.export_code(sim, extra_in)
	var wrapped := code.substr(0, 64) + "\n  " + code.substr(64, 64) + "\r\n" + code.substr(128)
	var st := SaveSystem.stage_code_to_slot(wrapped, "ci_backup_code")
	var s2 := CitySimulation.new()
	var ex2 := {}
	var lerr := SaveSystem.load_into(s2, "ci_backup_code", ex2) if bool(st.get("ok", false)) else "stage_fail"
	var bad1 := SaveSystem.stage_code_to_slot("NOT_A_CODE", "ci_backup_code")
	var bad2 := SaveSystem.stage_code_to_slot("MV3D1:@@@not_gzip@@@", "ci_backup_code")
	# Invalid imports must not clobber existing valid staged slot
	var still_ok := not SaveSystem.info("ci_backup_code").is_empty()
	SaveSystem.delete("ci_backup_code")
	check("backup.code_roundtrip",
		code.begins_with(SaveSystem.CODE_PREFIX) and bool(st.get("ok", false)) and (lerr == "" or lerr == "OK_TERRAIN")
		and s2.buildings.size() == sim.buildings.size() and str(s2.state["city_name"]) == "백업도시"
		and not s2.districts.find_by_name("백업동").is_empty() and int(ex2.get("light", -1)) == 2
		and not bool(bad1.get("ok", true)) and not bool(bad2.get("ok", true)) and still_ok,
		"code_kb=%d b=%d" % [int(ceil(float(code.length()) / 1024.0)), s2.buildings.size()])

	# 2) External .mvsave file export & import roundtrip
	var tmp_file := "/tmp/mv_ci_backup.mvsave"
	var eerr := SaveSystem.export_to_file(sim, tmp_file, extra_in)
	var stf := SaveSystem.stage_file_to_slot(tmp_file, "ci_backup_file")
	var s3 := CitySimulation.new()
	var ex3 := {}
	var lerr3 := SaveSystem.load_into(s3, "ci_backup_file", ex3) if bool(stf.get("ok", false)) else "stage_fail"
	var bad_file := SaveSystem.stage_file_to_slot("/tmp/mv_ci_missing_file.mvsave", "ci_backup_file")
	SaveSystem.delete("ci_backup_file")
	if FileAccess.file_exists(tmp_file):
		DirAccess.remove_absolute(tmp_file)
	check("backup.file_roundtrip",
		eerr == "" and bool(stf.get("ok", false)) and (lerr3 == "" or lerr3 == "OK_TERRAIN")
		and s3.buildings.size() == sim.buildings.size() and str(s3.state["city_name"]) == "백업도시"
		and int(ex3.get("light", -1)) == 2 and not bool(bad_file.get("ok", true)),
		"b=%d" % s3.buildings.size())

# City Simulator Lab (Stages 1-4): What-If, OD/V/C, Isochrone, Ordinances/Calibration, Shocks & MCP
func city_simulator_lab() -> void:
	var sim := demo()
	sim.state["unlock_all"] = true
	run_days(sim, 1)
	var lab := SimLab.new()

	# 1) What-If baseline capture, deterministic fast-forward, A/B compare, reports & revert
	var day0: int = int(sim.state["day"])
	lab.capture_baseline(sim, "CI 기준선")
	sim.set_policy("transit_free", true)
	var cmp := lab.fast_forward(sim, 8, 777)
	var exp_m := SimLab.explain_metrics(sim)
	var csv_r := lab.export_csv(sim, "/tmp/mv_ci_sim.csv")
	var gj_r := lab.export_geojson(sim, "/tmp/mv_ci_sim.geojson")
	var html_r := lab.export_html_report(sim, "/tmp/mv_ci_sim.html")
	var rev_err := lab.restore_baseline(sim)
	var rep_ok := bool(csv_r.get("ok", false)) and bool(gj_r.get("ok", false)) and bool(html_r.get("ok", false)) \
		and FileAccess.file_exists("/tmp/mv_ci_sim.csv") and FileAccess.file_exists("/tmp/mv_ci_sim.geojson") and FileAccess.file_exists("/tmp/mv_ci_sim.html")
	for p in ["/tmp/mv_ci_sim.csv", "/tmp/mv_ci_sim.geojson", "/tmp/mv_ci_sim.html"]:
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(p)
	SimLab.delete_baseline()
	check("simlab.whatif_and_reports",
		bool(cmp.get("has_baseline", false)) and (cmp["rows"] as Array).size() >= 10
		and (exp_m["house_price"]["factors"] as Array).size() >= 4
		and rep_ok and (rev_err == "" or rev_err == "OK_TERRAIN") and int(sim.state["day"]) == day0,
		"day=%d->%d->%d" % [day0, int(cmp["day_after"]), int(sim.state["day"])])

	# 2) 4-Step Transport OD Matrix, Logit Mode Choice & BPR Link V/C Bottlenecks
	var od := TransportAnalytics.compute_od_and_vc(sim, 36)
	var osum: Dictionary = od.get("summary", {})
	var share_sum := float(osum.get("car_share", 0.0)) + float(osum.get("bus_share", 0.0)) + float(osum.get("metro_share", 0.0))
	check("simlab.od_and_bottlenecks",
		(od["zones"] as Array).size() >= 2 and (od["flows"] as Array).size() >= 2
		and absf(share_sum - 1.0) < 0.03 and float(osum.get("avg_commute_min", 0.0)) > 2.0
		and (od["bottlenecks"] as Array).size() >= 1,
		"zones=%d flows=%d commute=%.1fm bn=%d" % [(od["zones"] as Array).size(), (od["flows"] as Array).size(), float(osum.get("avg_commute_min", 0.0)), (od["bottlenecks"] as Array).size()])

	# 3) Multi-Modal Isochrone Accessibility Analysis (Walk 10m vs Transit 30m)
	var center := Vector3(TerrainField.WORLD_CENTER - 160.0, 24.0, TerrainField.WORLD_CENTER)
	var iso_w := TransportAnalytics.compute_isochrone(sim, center, "walk", 10.0)
	var iso_t := TransportAnalytics.compute_isochrone(sim, center, "transit", 30.0)
	check("simlab.isochrone",
		bool(iso_w.get("ok", false)) and bool(iso_t.get("ok", false))
		and int(iso_t["population"]) >= int(iso_w["population"]) and int(iso_t["population"]) > 0
		and (iso_t["polygon"] as Array).size() == 36,
		"walk=%d transit=%d" % [int(iso_w.get("population", 0)), int(iso_t.get("population", 0))])

	# 4) District Urban Planning Ordinances & CSV Public-Data Calibration
	var did := sim.create_district(center, 260.0, "조례동")
	sim.run_tick(0.0)
	var hp_before: float = float(sim.state["house_price"])
	var cal := SimLab.apply_calibration_csv(sim, "district,far_cap,height_cap,congestion_toll,public_housing,price_mult\n조례동,3.0,36,2000,0.4,0.85\n")
	var d_round := Districts.new()
	d_round.from_dict(sim.districts.to_dict())
	var hp_after: float = float(sim.state["house_price"])
	check("simlab.ordinances_and_calibration",
		did > 0 and bool(cal.get("ok", false)) and int(cal.get("updated_districts", 0)) == 1
		and is_equal_approx(d_round.ordinance(did, "far_cap"), 3.0)
		and is_equal_approx(d_round.ordinance(did, "height_cap"), 36.0)
		and int(d_round.ordinance(did, "congestion_toll")) == 2000
		and hp_after < hp_before,
		"hp=%.0f->%.0f toll_rev=%d" % [hp_before, hp_after, int(sim.state.get("income_toll", 0))])

	# 5) Resilience Shocks (Heatwave + Road Closure + Power Outage) & MCP Simulator Tools
	var pow_before: float = float(sim.state["power_use"])
	var tools := CityAITools.new(sim, null)
	var sh_heat: Dictionary = tools.execute("inject_shock", {"kind": "heatwave", "days": 7})
	var pow_heat: float = float(sim.state["power_use"])
	var sh_road: Dictionary = tools.execute("inject_shock", {"kind": "road_closure", "days": 7})
	var closed_sid: int = int(sim.state.get("closed_road_sid", -1))
	var road_closed_ok := closed_sid >= 0 and sim.roads.is_segment_closed(closed_sid)
	var mcp_od: Dictionary = tools.execute("get_od_matrix", {"limit": 5})
	var mcp_bn: Dictionary = tools.execute("get_bottlenecks", {})
	var mcp_iso: Dictionary = tools.execute("analyze_isochrone", {"x": -160, "y": 0, "mode": "transit", "minutes": 30})
	tools.execute("inject_shock", {"kind": "clear"})
	var reopened_ok := closed_sid >= 0 and not sim.roads.is_segment_closed(closed_sid)
	check("simlab.shocks_and_mcp",
		bool(sh_heat.get("ok", false)) and pow_heat > pow_before * 1.15
		and bool(sh_road.get("ok", false)) and road_closed_ok and reopened_ok
		and bool(mcp_od.get("ok", false)) and bool(mcp_bn.get("ok", false)) and bool(mcp_iso.get("ok", false))
		and CityAITools.definitions().size() >= 27,
		"pow=%.0f->%.0f tools=%d" % [pow_before, pow_heat, CityAITools.definitions().size()])

	# 6) Mobile 2D GIS ultralight mode toggle hides heavy 3D roots cleanly
	var cr := CityRenderer.new()
	cr.buildings_root = Node3D.new()
	cr.bshadow_root = Node3D.new()
	cr.forest_root = Node3D.new()
	cr.landscape_root = Node3D.new()
	cr.set_gis_mode(true)
	var hid_ok := cr.gis_mode and not cr.buildings_root.visible and not cr.forest_root.visible and not cr.bshadow_root.visible
	cr.set_gis_mode(false)
	var vis_ok := not cr.gis_mode and cr.buildings_root.visible and cr.forest_root.visible and cr.bshadow_root.visible
	for n in [cr.buildings_root, cr.bshadow_root, cr.forest_root, cr.landscape_root, cr]:
		n.free()
	check("simlab.gis_mode_toggle", hid_ok and vis_ok, "hidden=%s restored=%s" % [str(hid_ok), str(vis_ok)])

	# 7) City Simulator 2.0 — Multi-Scenario A/B/C (B/C·NPV), 5-Step Policy Sweep & SVG Timeline Report
	lab.capture_baseline(sim, "v2_base")
	sim.set_traffic_control("signal_opt", true)
	lab.fast_forward(sim, 6, 42)
	var sc_a := lab.save_scenario_slot(sim, "A", "신호최적화")
	sim.set_policy("transit_free", true)
	lab.fast_forward(sim, 6, 42)
	var sc_b := lab.save_scenario_slot(sim, "B", "무료대중교통")
	var sc_cmp := lab.compare_scenarios(sim)
	var sw_tax := lab.run_sensitivity_sweep(sim, "tax", 5)
	var svg_html := lab.export_html_report(sim, "/tmp/ci_sim_v2_report.html")
	var html_txt := FileAccess.get_file_as_string("/tmp/ci_sim_v2_report.html") if FileAccess.file_exists("/tmp/ci_sim_v2_report.html") else ""
	check("simlab.v2_scenarios_and_sweep",
		float(sc_a["bc_ratio"]) >= 0.0 and float(sc_b["bc_ratio"]) >= 0.0
		and (sc_cmp["slots"] as Array).size() >= 3 and str(sc_cmp["best_slot"]) in ["A", "B"]
		and bool(sw_tax.get("ok", false)) and (sw_tax["rows"] as Array).size() == 5
		and bool(svg_html.get("ok", false)) and html_txt.contains("<svg"),
		"best=%s bc=%.2f sweep_opt=%.0f%%" % [str(sc_cmp["best_slot"]), float(sc_cmp["best_bc"]), float(sw_tax.get("best", {}).get("value", 0.0))])

	# 8) Dynamic AM/PM/Off-Peak OD + HCM Intersection LOS A~F + Traffic Engineering Toggles
	sim.set_traffic_control("signal_opt", false)
	TransportAnalytics.invalidate_cache()
	var od_am := TransportAnalytics.compute_od_and_vc(sim, 18, "am_peak")
	var od_pm := TransportAnalytics.compute_od_and_vc(sim, 18, "pm_peak")
	var od_off := TransportAnalytics.compute_od_and_vc(sim, 18, "off_peak")
	var del_before := float(od_am["summary"]["avg_junction_delay_sec"])
	sim.set_traffic_control("signal_opt", true)
	TransportAnalytics.invalidate_cache()
	var od_am_opt := TransportAnalytics.compute_od_and_vc(sim, 18, "am_peak")
	var del_after := float(od_am_opt["summary"]["avg_junction_delay_sec"])
	check("simlab.v2_peak_od_and_los",
		str(od_am["period"]) == "am_peak" and str(od_pm["period"]) == "pm_peak"
		and float(od_am["summary"]["max_vc"]) >= float(od_off["summary"]["max_vc"])
		and (od_am["intersections"] as Array).size() > 0
		and del_after <= del_before,
		"am_vc=%.2f off_vc=%.2f delay=%.1f->%.1fs los=%s" % [
			float(od_am["summary"]["max_vc"]), float(od_off["summary"]["max_vc"]), del_before, del_after, str(od_am["summary"]["worst_los"])
		])

	# 9) Demographics Pyramid, Income 3-Tier, Gentrification & AI City Audit 1-Click Fix
	var demo := SimLab.analyze_demographics(sim)
	var audit := SimLab.audit_city(sim, od_am_opt)
	var applied_ok := true
	if not audit.is_empty():
		var ap := lab.apply_audit_action(sim, str(audit[0]["action_id"]))
		applied_ok = bool(ap.get("ok", false))
	check("simlab.v2_demographics_and_audit",
		(demo["pyramid"] as Array).size() == 4
		and float(demo["gentrification_index"]) >= 0.0
		and applied_ok,
		"school=%.0f%% gentri=%.1f audit=%d" % [float(demo["school_load_pct"]), float(demo["gentrification_index"]), audit.size()])

	# 10) Carbon Net-Zero Scorecard, 24h Energy Duck Curve & Impervious Pluvial Flood Risk
	var clim := SimLab.analyze_climate_energy(sim)
	var fl_grid := lab.diff_grid(sim, "flood_risk")
	check("simlab.v2_climate_and_flood",
		int(clim["total_co2_t"]) > 0 and (clim["hourly"] as Array).size() == 24
		and float(clim["impervious_pct"]) > 0.0 and not (fl_grid["cells"] as Dictionary).is_empty(),
		"grade=%s nz=%.1f imp=%.1f%% ramp=%.1fMW" % [str(clim["carbon_grade"]), float(clim["net_zero_score"]), float(clim["impervious_pct"]), float(clim["duck_ramp_mw"])])

	# 11) Hidden Built-in Real Cities, 4 Terrain Templates & In-App PNG/GeoJSON Importers
	var menu_rc := RealCities.menu_cities()
	var hidden_ok := not menu_rc.has("uiwang") and not menu_rc.has("seoul") and not menu_rc.has("newyork")
	var orig_map := TerrainField.map_id
	TerrainField.map_id = "coastal"; var h_coast := TerrainField.analytic_height(TerrainField.WORLD_CENTER, TerrainField.WORLD_CENTER + 2400.0)
	TerrainField.map_id = "basin"; var h_basin := TerrainField.analytic_height(TerrainField.WORLD_CENTER + 3600.0, TerrainField.WORLD_CENTER)
	TerrainField.map_id = "plains"; var h_plain := TerrainField.analytic_height(TerrainField.WORLD_CENTER, TerrainField.WORLD_CENTER)
	# Test PNG heightmap importer using a tiny generated 16x16 grayscale PNG
	var hm_img := Image.create(16, 16, false, Image.FORMAT_L8)
	hm_img.fill(Color(0.25, 0.25, 0.25))
	hm_img.save_png("/tmp/ci_test_hm.png")
	var hm_res := TerrainField.import_heightmap_png("/tmp/ci_test_hm.png")
	TerrainField.set_map(orig_map)
	TerrainField.ensure_grid()
	# Test GeoJSON importer round-trip
	var gj_exp := lab.export_geojson(sim, "/tmp/ci_test_roads.geojson")
	var sim_gj := CitySimulation.new()
	sim_gj.new_city()
	var gj_imp := SimLab.import_geojson_roads(sim_gj, "/tmp/ci_test_roads.geojson")
	check("simlab.v2_templates_and_importers",
		hidden_ok and h_coast < TerrainField.WATER_LEVEL and h_basin > 60.0 and h_plain > 20.0
		and bool(hm_res.get("ok", false)) and bool(gj_exp.get("ok", false)) and bool(gj_imp.get("ok", false)) and int(gj_imp["roads_added"]) > 0,
		"hidden=%s coast=%.1f basin=%.1f gj_roads=%d" % [str(hidden_ok), h_coast, h_basin, int(gj_imp.get("roads_added", 0))])

	# 12) New City Simulator 2.0 MCP Tools (total 32 tools)
	var t_sc := tools.execute("save_compare_scenario", {"action": "save", "slot": "C", "label": "MCP테스트"})
	var t_sw := tools.execute("run_policy_sweep", {"param": "transit_fare", "days": 5})
	var t_pk := tools.execute("analyze_peak_traffic", {"period": "pm_peak", "bus_priority": true})
	var t_au := tools.execute("audit_city_health", {})
	check("simlab.v2_mcp_tools",
		CityAITools.definitions().size() >= 32
		and bool(t_sc.get("ok", false)) and bool(t_sw.get("ok", false))
		and bool(t_pk.get("ok", false)) and bool(t_au.get("ok", false)),
		"tools=%d" % CityAITools.definitions().size())

	# 13) Marquee rectangular drag zoning + undo & Grid road block builder (v1.23.0)
	var sim_mg := CitySimulation.new()
	sim_mg.new_city()
	sim_mg.state["treasury"] = 500000
	var u_mg := UndoStack.new(sim_mg)
	var g_a := Vector3(TerrainField.WORLD_CENTER - 300.0, 22.0, TerrainField.WORLD_CENTER + 120.0)
	var g_b := Vector3(TerrainField.WORLD_CENTER - 140.0, 22.0, TerrainField.WORLD_CENTER + 280.0)
	var g_plan := sim_mg.plan_road_grid(g_a, g_b, RoadNetwork.RoadType.TWO_LANE, 0)
	var segs_before := sim_mg.roads.segments.size()
	var g_res: Dictionary = u_mg.single("격자 블록 도로 건설", (g_plan["rect"] as Rect2).grow(60.0), func(): return sim_mg.build_road_grid(g_a, g_b, RoadNetwork.RoadType.TWO_LANE, 0))
	var segs_after := sim_mg.roads.segments.size()
	var cells_after := sim_mg.zones.cells.size()
	check("roads.grid_block_builder",
		bool(g_plan["valid"]) and int(g_res.get("built", 0)) >= 8 and segs_after > segs_before + 6 and cells_after > 40,
		"nx=%d nz=%d built=%d cells=%d" % [int(g_plan["nx"]), int(g_plan["nz"]), int(g_res.get("built", 0)), cells_after])

	var z_cnt: int = int(u_mg.single("용도지역 지정", (g_plan["rect"] as Rect2).grow(8.0), func(): return sim_mg.paint_zone_rect(g_a, g_b, ZoneGrid.Zone.RES_LOW)))
	var zoned_now := 0
	for c in sim_mg.zones.cells.values():
		if int(c["zone"]) == ZoneGrid.Zone.RES_LOW:
			zoned_now += 1
	u_mg.undo()
	var zoned_after_undo := 0
	for c in sim_mg.zones.cells.values():
		if int(c["zone"]) == ZoneGrid.Zone.RES_LOW:
			zoned_after_undo += 1
	var z_cnt2 := sim_mg.paint_zone_rect(g_a, g_b, ZoneGrid.Zone.COM_LOW)
	var dz_cnt := sim_mg.paint_zone_rect(g_a, g_b, ZoneGrid.Zone.NONE)
	check("zones.marquee_rect_and_undo",
		z_cnt > 20 and zoned_now == z_cnt and zoned_after_undo == 0 and z_cnt2 > 20 and dz_cnt == z_cnt2,
		"zoned=%d after_undo=%d com=%d dezoned=%d" % [z_cnt, zoned_after_undo, z_cnt2, dz_cnt])

	# 14) Regional Logistics & Coastal/Air Hubs (v1.24.0 Track 3A)
	var sim_tr := CitySimulation.new()
	sim_tr.reset_and_build_demo()
	sim_tr.state["treasury"] = 2000000
	sim_tr.state["milestone"] = 8
	sim_tr.run_tick(0.0)
	var trade_before := int(sim_tr.state["income_trade"])
	var tour_before := int(sim_tr.state["income_tourism"])
	# Inland placement of waterfront seaport must be rejected
	var inland_ev := sim_tr.evaluate_placement("seaport", Vector3(TerrainField.WORLD_CENTER - 900.0, 25.0, TerrainField.WORLD_CENTER), 0.0)
	var cz_tr := TerrainField.WORLD_CENTER + 620.0
	var rx_tr := TerrainField.river_center_x(cz_tr)
	var sp_p := Vector3(rx_tr + TerrainField.river_half_width(cz_tr) + 52.0, 0.0, cz_tr); sp_p.y = TerrainField.sample_height(sp_p.x, sp_p.z)
	var cr_p := Vector3(sp_p.x + 100.0, 0.0, cz_tr + 20.0); cr_p.y = TerrainField.sample_height(cr_p.x, cr_p.z)
	var ap_p := Vector3(sp_p.x + 125.0, 0.0, cz_tr - 115.0); ap_p.y = TerrainField.sample_height(ap_p.x, ap_p.z)
	var ok_sp := sim_tr.place_service("seaport", sp_p, PI * 0.5)
	var ok_cr := sim_tr.place_service("cargo_rail", cr_p, 0.0)
	var ok_ap := sim_tr.place_service("airport", ap_p, 0.0)
	sim_tr.run_tick(0.0)
	var trade_after := int(sim_tr.state["income_trade"])
	var tour_after := int(sim_tr.state["income_tourism"])
	var rail_sh := float(sim_tr.state["freight_rail_share"])
	check("trade.seaport_rail_airport_economy",
		not bool(inland_ev["valid"]) and ok_sp and ok_cr and ok_ap
		and int(sim_tr.state["seaports"]) >= 1 and int(sim_tr.state["cargo_rails"]) >= 1 and int(sim_tr.state["airports"]) >= 1
		and trade_after > trade_before + 1500 and tour_after > tour_before and rail_sh >= 0.35,
		"inland_ok=%s sp=%s cr=%s ap=%s trade=%d->%d tour=%d->%d rail_sh=%.2f" % [str(inland_ev["valid"]), str(ok_sp), str(ok_cr), str(ok_ap), trade_before, trade_after, tour_before, tour_after, rail_sh])

	# 15) Dynamic City Events, Power/Tourism/Traffic Surge, Peak Phase & Save Round-trip (v1.24.0 Track 3B)
	var pow_pre := float(sim_tr.state["power_use"])
	var tour_pre := int(sim_tr.state["income_tourism"])
	sim_tr.state["time_hours"] = 18.2
	var ev_obj := sim_tr.trigger_city_event("airport")
	sim_tr.run_tick(0.0)
	var pow_ev := float(sim_tr.state["power_use"])
	var tour_ev := int(sim_tr.state["income_tourism"])
	var pk_ev := str(sim_tr.state["peak_phase"])
	var ev_dict := sim_tr.to_dict()
	var sim_ev_rt := CitySimulation.new()
	sim_ev_rt.load_dict(ev_dict)
	var rt_ev: Dictionary = sim_ev_rt.state.get("active_event", {})
	check("events.dynamic_city_event_and_peak",
		not ev_obj.is_empty() and pow_ev >= pow_pre + 20.0 and tour_ev > tour_pre
		and pk_ev == "퇴근 첨두" and str(rt_ev.get("btype", "")) == "airport" and rt_ev.get("color", null) is Color,
		"pow=%.1f->%.1f tour=%d->%d peak=%s rt=%s" % [pow_pre, pow_ev, tour_pre, tour_ev, pk_ev, str(rt_ev.get("btype", ""))])

	# 16) Single-vehicle remaining path line (no full-road highlight) (v1.25.0)
	var test_v: Dictionary = {}
	for v in sim_tr.vehicles:
		if (v.get("segs", []) as Array).size() >= 3:
			test_v = v
			break
	var v_sum := sim_tr.vehicle_summary(test_v) if not test_v.is_empty() else {}
	var v_path := sim_tr.vehicle_remaining_path(test_v) if not test_v.is_empty() else {"pts": PackedVector3Array(), "remain_m": 0}
	var v_pts: PackedVector3Array = v_path["pts"]
	check("routes.single_vehicle_remaining_path",
		not test_v.is_empty() and v_pts.size() >= 6
		and int(v_path["remain_m"]) > 0 and int(v_path["remain_m"]) <= int(v_sum["route_m"]) + 2,
		"pts=%d rem=%dm tot=%dm" % [v_pts.size(), int(v_path["remain_m"]), int(v_sum.get("route_m", 0))])

	# 17) Citizen (pedestrian) selection, status profile & sidewalk walking route (v1.25.0)
	var rend_c := CityRenderer.new()
	rend_c.ped_cap = 120
	rend_c.respawn_pedestrians(sim_tr.roads)
	var pick_ok := false
	var c_info := {}
	var c_path := {"pts": PackedVector3Array(), "remain_m": 0}
	if not rend_c._peds.is_empty():
		var p0: Dictionary = rend_c._peds[0]
		var wp0: Vector3 = p0["wpos"]
		var hit_p := rend_c.pick_pedestrian(wp0 + Vector3(0.0, 12.0, 12.0), (wp0 + Vector3(0.0, 0.95, 0.0) - (wp0 + Vector3(0.0, 12.0, 12.0))).normalized())
		pick_ok = not hit_p.is_empty() and int(hit_p["id"]) == int(p0["id"])
		c_info = sim_tr.citizen_summary(p0)
		c_path = sim_tr.citizen_walking_path(p0)
	rend_c.free()
	check("citizens.select_and_walking_profile",
		pick_ok and str(c_info.get("name", "")) != "" and int(c_info.get("age", 0)) >= 7
		and str(c_info.get("activity", "")) != "" and str(c_info.get("mood", "")) != ""
		and (c_path["pts"] as PackedVector3Array).size() >= 3,
		"pick=%s name=%s age=%d act=%s pts=%d" % [str(pick_ok), str(c_info.get("name", "")), int(c_info.get("age", 0)), str(c_info.get("activity", "")), (c_path["pts"] as PackedVector3Array).size()])




