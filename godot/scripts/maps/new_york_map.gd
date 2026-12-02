class_name NewYorkMap
extends RefCounted

# 뉴욕 맨해튼 — a real-city map (see RealCities): true terrain above New York Harbor and the real urban structure
# from OpenStreetMap (OsmCity) — the street grid and avenues, parks, the subway, the neighbourhoods and every tall
# building at its mapped height. Local coordinates: metres from Central Park South / 59th St (40.770 N, 73.975 W),
# x = east, y = north. The city's own land is Manhattan; across the rivers only the skyline stands.

static var _log: Array = []

# Central business districts: [x, y, radius] — Midtown and the Financial District
const CBD := [[-760.0, -1676.0, 1500.0], [-3036.0, -6942.0, 1100.0]]

static func _cbd(x: float, y: float) -> bool:
	for c in CBD:
		if Vector2(x - c[0], y - c[1]).length() < float(c[2]):
			return true
	return false

# Manhattan zoning: offices in the CBDs, shops and apartments over shops on the avenues, apartment houses
# and brownstones on the side streets
static func _zone_rule(kind: String, arterial: bool, x: float, y: float, h: float) -> int:
	var cbd := _cbd(x, y)
	match kind:
		"commercial", "retail":
			return ZoneGrid.Zone.OFFICE if cbd else ZoneGrid.Zone.COM_HIGH
		"industrial":
			return ZoneGrid.Zone.IND
		"residential", "apartments", "":
			if cbd:
				return ZoneGrid.Zone.COM_HIGH if arterial else (ZoneGrid.Zone.OFFICE if h < 0.45 else ZoneGrid.Zone.MIXED)
			if arterial:
				return ZoneGrid.Zone.MIXED
			return ZoneGrid.Zone.RES_HIGH if h < 0.4 else ZoneGrid.Zone.RES_MID
	return ZoneGrid.Zone.NONE

static func build(sim: CitySimulation) -> void:
	_log.clear()
	var t0 := Time.get_ticks_msec()
	sim.rng.seed = 1811        # the Commissioners' Plan year
	sim._clear_all()
	sim._reset_state()
	sim.state["mode"] = "newyork"
	sim.state["city_name"] = "뉴욕 맨해튼"
	sim.state["unlock_all"] = true
	sim.state["treasury"] = 900000000
	sim.state["day"] = 133
	sim.state["time_hours"] = 10.0
	sim.state["svc_scale"] = 1.6
	sim.state["lot_scale"] = 3          # Manhattan's lots hold whole blocks of apartments and offices
	sim.state["util_scale"] = 5.0       # Con Edison plants, NYC water tunnels, the big treatment plants
	sim.state["garbage_export"] = 0.93  # waste transfer stations: nearly all garbage leaves the city by rail and barge
	sim.state["import_cap"] = 0.95      # shops are stocked by trucks from New Jersey and the outer boroughs
	# calibrated so the grown city settles near Manhattan's ~1.6 million residents and ~2.4 million jobs
	sim.state["res_density"] = 0.7
	sim.state["job_density"] = 0.8
	sim.begin_batch()
	var tools := CityAITools.new(sim, null)
	if not OsmCity.available():
		push_warning("New York map data missing (data/maps/newyork_osm.json)")
		sim.end_batch()
		sim.world_changed.emit()
		return
	# roads across the whole map (bridges and tunnels to New Jersey, Brooklyn, Queens and the Bronx); the city
	# then owns the tiles the Manhattan boundary touches
	for tx in range(CitySimulation.TILES_N):
		for tz in range(CitySimulation.TILES_N):
			sim.owned_tiles[Vector2i(tx, tz)] = true
	var rs := OsmCity.build_roads(sim, tools)
	sim.owned_tiles.clear()
	for tx in range(CitySimulation.TILES_N):
		for tz in range(CitySimulation.TILES_N):
			for fx in [0.1, 0.5, 0.9]:
				for fz in [0.1, 0.5, 0.9]:
					var wx: float = (float(tx) + float(fx)) * CitySimulation.TILE
					var wz: float = (float(tz) + float(fz)) * CitySimulation.TILE
					if OsmCity.in_city(wx - TerrainField.WORLD_CENTER, TerrainField.WORLD_CENTER - wz):
						sim.owned_tiles[Vector2i(tx, tz)] = true
	sim._rebuild_all_zones()
	var nt := OsmCity.place_towers(sim)
	var zc := OsmCity.zone_from_landuse(sim, _zone_rule)
	print("NEWYORK osm roads=%s segments=%d towers=%d zones=%s" % [str(rs), sim.roads.segments.size(), nt, str(zc)])

	# public facilities where they really are (named)
	for f in OsmCity.amenities(false):
		RealCities.facility(sim, tools, f, _log)
	# 지하철: every route with three or more stations in Manhattan
	var lines := 0
	var named := {}
	for rt in OsmCity.subway_routes():
		var pts: Array = []
		var names: Array = []
		for st in rt[1]:
			pts.append([st[0], st[1]])
			names.append(str(st[2]))
		var out := RealCities.run(tools, "build_metro_line", {"stations": pts}, _log)
		if out.get("ok", false):
			lines += 1
			var ml: Dictionary = sim.metro_lines[sim.metro_lines.size() - 1]
			ml["name"] = "%s 노선" % str(rt[0])
			var sts: Array = ml["stations"]
			for i in range(mini(sts.size(), names.size())):
				var sb := sim.get_building(int(sts[i]))
				if not sb.is_empty() and not named.has(int(sts[i])):
					named[int(sts[i])] = true
					sb["name"] = names[i] + "역"
	sim._recompute_maps()
	sim._revalidate_bus_lines()
	# the city as it stands: built out and mature
	for _pass in range(3):
		sim._grow_all_instant()
	for b in sim.buildings:
		if not b["zoned"] or b.has("h_real"):
			continue
		b["fill"] = 1.0
		var lv := sim.sample_map("lv", b["pos"])
		b["level"] = clampi(sim._target_level(b, lv) + 1, 1, CitySimulation.BUILDING_SPECS[b["type"]].get("max_lvl", 1))
		sim._apply_level_stats(b)
		b["born"] = int(sim.state["day"]) - sim.rng.randi_range(0, 90)
	# police precincts, firehouses, hospitals and parks where the blocks are least covered
	var homes: Array = ["res_high", "res_mid", "res_low", "mixed", "tower_res"]
	for gap in [["police", 0.45, 16], ["fire", 0.5, 16], ["hospital", 0.45, 12], ["school", 0.4, 12], ["park", 0.35, 12]]:
		RealCities.fill_gaps(sim, tools, gap[0], gap[1], gap[2], homes)
	RealCities.balance_utilities(sim, tools, _log)
	# neighbourhoods as districts
	var kinds: Array = ["suburb"]
	var nsub := 0
	for p in OsmCity.data().get("places", []):
		if str(p[3]) == "suburb" and OsmCity.in_city(float(p[1]), float(p[2])):
			nsub += 1
	if nsub < 6:
		kinds = ["suburb", "neighbourhood", "quarter"]
	OsmCity.paint_places(sim, kinds)
	sim.end_batch()
	sim.util.auto_link(sim)
	for pol in ["recycling", "transit_free", "smart_signal"]:
		sim.set_policy(pol, true)
	sim.state["treasury"] = 25000000
	sim.state["market"] = 1.45
	sim.state["tax_res"] = 0.10
	sim._recompute_maps()
	sim._instant_tick()
	var pop0 := float(sim.state["population"])
	sim.state["n_child"] = pop0 * 0.14
	sim.state["n_work"] = pop0 * 0.69
	sim.state["n_old"] = pop0 * 0.17
	sim.state["fertility"] = sim._fertility()
	sim._instant_tick()
	sim._update_milestones(true)
	# with the city's full population and jobs counted, top up the utilities once more
	sim.begin_batch()
	RealCities.balance_utilities(sim, tools, _log)
	sim.end_batch()
	sim._spawn_initial_vehicles(220)
	sim.push_news("#뉴욕 맨해튼 — 허드슨강과 이스트강 사이, 실측 지형과 OpenStreetMap의 실제 도로·공원·지하철·마천루로 재현한 도시입니다. (지도 데이터 © OpenStreetMap 기여자, ODbL)",
		Vector3(TerrainField.WORLD_CENTER, 40, TerrainField.WORLD_CENTER), -1, "info")
	print("NEWYORK built in %d ms · buildings=%d pop=%d jobs=%d roads=%d metro=%d failed=%d" % [Time.get_ticks_msec() - t0, sim.buildings.size(),
		int(sim.state["population"]), int(sim.state["total_jobs"]), sim.roads.segments.size(), lines, _log.size()])
	for l in _log.slice(0, 12):
		print("  NEWYORK skip: ", l)
	sim.world_changed.emit()
