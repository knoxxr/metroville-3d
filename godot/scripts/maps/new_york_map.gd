class_name NewYorkMap
extends RefCounted

# 뉴욕 맨해튼 — real-city map (see RealCities). Filled in below.

static func build(sim: CitySimulation) -> void:
	sim._clear_all()
	sim._reset_state()
	sim.state["mode"] = "newyork"
	sim.state["city_name"] = "뉴욕 맨해튼"
