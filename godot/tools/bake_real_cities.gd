extends SceneTree
# Bakes the real-city maps: builds each city from its map data and saves the result as
# res://data/maps/<map>_city.mvsave, which the game loads instead of rebuilding (see RealCities.build).
# Re-run after changing the map data (tools/geo/*), the city builders or the simulation's save format:
#   godot --headless --path godot -s res://tools/bake_real_cities.gd [-- uiwang newyork]

func _init() -> void:
	var ids: Array = OS.get_cmdline_user_args()
	if ids.is_empty():
		ids = RealCities.LIST.keys()
	RealCities.build_fresh = true
	for id in ids:
		TerrainField.set_map(str(id))
		TerrainField.ensure_grid()
		var sim := CitySimulation.new()
		var t0 := Time.get_ticks_msec()
		RealCities.build_from_data(sim)
		var err := SaveSystem.save(sim, RealCities.baked_path(), {})
		print("BAKED %s: %s · %d buildings · pop %d · %d ms" % [id, "ok" if err == "" else err, sim.buildings.size(), int(sim.state["population"]), Time.get_ticks_msec() - t0])
	quit()
