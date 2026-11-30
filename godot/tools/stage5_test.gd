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
	quit()
