extends SceneTree
# Headless regression checks run by CI (.github/workflows/test-godot.yml) and locally:
#   godot --headless --path godot --editor --quit        (builds the class cache once)
#   godot --headless --path godot -s res://tools/ci_checks.gd
# Prints PASS/FAIL per check and exits with code 1 when anything fails.

var failures: Array = []
var passes := 0
# A check function that dies on a script error never reports; the total catches that
const EXPECTED_CHECKS := 42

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
	TerrainField.set_map("default")
