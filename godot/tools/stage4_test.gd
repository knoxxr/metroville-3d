extends SceneTree
# Headless checks for stage 4: policies, scenarios (start, goals, win/lose), save round trip

var results: Array = []

func status_line(sim: CitySimulation) -> String:
	var parts: Array[String] = []
	for g in sim.scenario_status():
		parts.append("%s=%s(%.2f)" % [g["label"].substr(0, 12), g["state"], g["value"]])
	return "%s left=%d result=%s | %s" % [sim.date_string(), sim.scenario_days_left(), sim.state["sc_result"], " ; ".join(parts)]

func run_days(sim: CitySimulation, days: int) -> void:
	for d in range(days):
		for i in range(int(CitySimulation.DAY_SECONDS)):
			sim.step_frame(1.0, 1.0)
		if sim.state["sc_result"] != "":
			return

func _init() -> void:
	# --- policies on the demo city
	var sim := CitySimulation.new()
	sim.reset_and_build_demo()
	run_days(sim, 2)
	var base := {"pm": sim.state["pm25"], "gar": sim.state["garbage_prod"], "tfr": sim.fertility_tfr(), "share": sim.state["transit_share"], "net": sim.state["daily_net"]}
	for k in CitySimulation.POLICIES.keys():
		sim.set_policy(k, true)
	run_days(sim, 3)
	print("POLICIES all on: upkeep=%d net %d->%d pm %.1f->%.1f garbage %.0f->%.0f tfr %.2f->%.2f share %.2f->%.2f" % [
		sim.state["upkeep_policy"], base["net"], sim.state["daily_net"], base["pm"], sim.state["pm25"], base["gar"], sim.state["garbage_prod"],
		base["tfr"], sim.fertility_tfr(), base["share"], sim.state["transit_share"]])
	var err := SaveSystem.save(sim, "slot3", {})
	var sim2 := CitySimulation.new()
	SaveSystem.load_into(sim2, "slot3", {})
	print("POLICIES after load: ", (sim2.state["policies"] as Dictionary).keys().size(), " save_err='", err, "'")

	# --- each scenario: start and run briefly
	for sc in CitySimulation.SCENARIOS:
		var s := CitySimulation.new()
		s.start_scenario(sc["id"])
		run_days(s, 2)
		print("SCENARIO ", sc["id"], " start: ", status_line(s))

	# --- birth scenario played with policies
	var b := CitySimulation.new()
	b.start_scenario("birth")
	b.state["unlock_all"] = true
	b.set_policy("birth", true)
	b.set_policy("public_housing", true)
	b.set_policy("edu_zone", true)
	run_days(b, 32)
	print("BIRTH played: ", status_line(b))

	# --- dust scenario with clean-air policies
	var du := CitySimulation.new()
	du.start_scenario("dust")
	du.state["unlock_all"] = true
	du.set_policy("dust", true)
	du.set_policy("greenbelt", true)
	du.set_policy("transit_free", true)
	var removed := 0
	for bb in du.buildings.duplicate():
		if bb["type"] == "ind" and removed < 12:
			du.bulldoze_by_id(bb["id"])
			removed += 1
	run_days(du, 13)
	print("DUST played: ", status_line(du))
	var du2 := CitySimulation.new()
	du2.start_scenario("dust")
	run_days(du2, 13)
	print("DUST no policy: ", status_line(du2))

	# --- monsoon scenario: add drain pumps along the river
	var m := CitySimulation.new()
	m.start_scenario("monsoon")
	m.state["treasury"] = 400000
	var placed := 0
	var cz := TerrainField.WORLD_CENTER
	for k in range(200):
		var z := cz - 500.0 + float(k % 20) * 70.0
		var side := -1.0 if k < 100 else 1.0
		var x := TerrainField.river_center_x(z) + side * (TerrainField.river_half_width(z) + 60.0 + float(k / 20 % 5) * 40.0)
		var p := Vector3(x, TerrainField.sample_height(x, z), z)
		if m.evaluate_placement("drain_pump", p, 0.0)["valid"] and m.place_service("drain_pump", p, 0.0):
			placed += 1
		if placed >= 6:
			break
	run_days(m, 17)
	print("MONSOON played (pumps placed %d): " % placed, status_line(m))

	# --- monsoon scenario without preparation (should usually fail on flood damage or pumps)
	var m2 := CitySimulation.new()
	m2.start_scenario("monsoon")
	run_days(m2, 17)
	print("MONSOON unprepared: ", status_line(m2))
	quit()
