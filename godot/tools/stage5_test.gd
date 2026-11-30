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
	quit()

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
