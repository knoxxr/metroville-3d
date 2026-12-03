class_name SeoulMap
extends RefCounted

# 서울 — a real-city map (see RealCities): central Seoul, 16 km across, centred near the 한남대교 north end
# (37.540 N, 127.000 E): 광화문·종로 to 강남·서초, 여의도 to 성수. Real terrain with the 한강 and its
# tributaries from the mapped water areas, and the real urban structure from OpenStreetMap: the 자치구, the
# arterial and street network, every apartment complex on its real site, offices and landmarks at their mapped
# heights (63빌딩, 파크원, IFC …) and the subway lines with their stations.

static var _log: Array = []

# Business districts: [x, y, radius] — 도심 (광화문·종로·을지로), 여의도, 강남역~테헤란로, 용산
const CBD := [[-1768.0, 3330.0, 1500.0], [-6628.0, -1665.0, 1000.0], [2439.0, -4662.0, 1000.0], [4419.0, -3774.0, 1400.0], [-3093.0, -1110.0, 600.0]]

static func _cbd(x: float, y: float) -> bool:
	for c in CBD:
		if Vector2(x - c[0], y - c[1]).length() < float(c[2]):
			return true
	return false

# Seoul zoning: offices in the business districts, 상가 and 주상복합 on the arterials, 다세대·빌라 and small
# apartment blocks in the neighbourhoods (single houses only on the hillside edges), apartment complexes on their
# mapped sites; mountains and parks stay open
static func _zone_rule(kind: String, arterial: bool, x: float, y: float, h: float) -> int:
	var cbd := _cbd(x, y)
	match kind:
		"commercial", "retail":
			return ZoneGrid.Zone.OFFICE if cbd else ZoneGrid.Zone.COM_HIGH
		"industrial":
			return ZoneGrid.Zone.IND
		"apartments":
			return ZoneGrid.Zone.COM_LOW if arterial else ZoneGrid.Zone.NONE
		"residential", "":
			if kind == "" and not OsmCity._near_kind(x, y, ["residential", "apartments", "commercial", "retail"], 260.0) and not cbd:
				return ZoneGrid.Zone.NONE
			if cbd:
				return ZoneGrid.Zone.COM_HIGH if arterial else (ZoneGrid.Zone.OFFICE if h < 0.55 else ZoneGrid.Zone.MIXED)
			if arterial:
				return ZoneGrid.Zone.MIXED if h < 0.5 else ZoneGrid.Zone.COM_HIGH
			if h < 0.62:
				return ZoneGrid.Zone.RES_MID
			return ZoneGrid.Zone.RES_HIGH if h < 0.9 else ZoneGrid.Zone.RES_LOW
	return ZoneGrid.Zone.NONE

static func build(sim: CitySimulation) -> void:
	_log.clear()
	var t0 := Time.get_ticks_msec()
	sim.rng.seed = 1394          # 한양 천도
	sim._clear_all()
	sim._reset_state()
	sim.state["mode"] = "seoul"
	sim.state["city_name"] = "서울"
	sim.state["unlock_all"] = true
	sim.state["treasury"] = 900000000
	sim.state["day"] = 133
	sim.state["time_hours"] = 10.0
	sim.state["svc_scale"] = 2.4          # 상수도·하수·쓰레기 수거망이 넓은 시가지 전체에 닿도록
	sim.state["lot_scale"] = 2
	sim.state["util_scale"] = 5.0
	sim.state["garbage_export"] = 0.75  # 수도권매립지 (인천): most of the city's waste leaves by truck
	sim.state["import_cap"] = 0.9
	sim.state["res_density"] = 1.0
	sim.state["job_density"] = 1.0
	sim.begin_batch()
	var tools := CityAITools.new(sim, null)
	if not OsmCity.available():
		push_warning("Seoul map data missing (data/maps/seoul_osm.json)")
		sim.end_batch()
		sim.world_changed.emit()
		return
	for tx in range(CitySimulation.TILES_N):
		for tz in range(CitySimulation.TILES_N):
			sim.owned_tiles[Vector2i(tx, tz)] = true
	# arterials everywhere, local streets of 250 m and more (the alleys between them stay out of the network)
	# the street grid of the business districts in full, elsewhere the longer local streets
	var rs := OsmCity.build_roads(sim, tools, 160.0, func(x: float, y: float) -> float: return 80.0 if _cbd(x, y) else 160.0)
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
	var nt := OsmCity.place_towers(sim, 60.0)
	var nc := OsmCity.place_complexes(sim, 22000.0)
	var zc := OsmCity.zone_from_landuse(sim, _zone_rule)
	print("SEOUL osm roads=%s segments=%d towers=%d complexes=%d zones=%s" % [str(rs), sim.roads.segments.size(), nt, nc, str(zc)])

	for f in OsmCity.amenities(true):
		RealCities.facility(sim, tools, f, _log)
	# 지하철: the mapped lines, stations in service order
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
			var ref := str(rt[0])
			ml["name"] = ("%s호선" % ref) if ref.is_valid_int() else ("%s선" % {"Silim": "신림", "W": "우이신설"}.get(ref, ref))
			var sts: Array = ml["stations"]
			for i in range(mini(sts.size(), names.size())):
				var sb := sim.get_building(int(sts[i]))
				if not sb.is_empty() and not named.has(int(sts[i])):
					named[int(sts[i])] = true
					sb["name"] = names[i] + "역"
	sim._recompute_maps()
	sim._revalidate_bus_lines()
	for _pass in range(3):
		sim._grow_all_instant()
	for b in sim.buildings:
		if not b["zoned"] or b.has("h_real"):
			continue
		if b["type"] == "apt_complex":
			b["status"] = "active"
			b["level"] = sim.rng.randi_range(2, 3)
		b["fill"] = 1.0
		if b["type"] != "apt_complex":
			var lv := sim.sample_map("lv", b["pos"])
			b["level"] = clampi(sim._target_level(b, lv), 1, CitySimulation.BUILDING_SPECS[b["type"]].get("max_lvl", 1))
		sim._apply_level_stats(b)
		b["born"] = int(sim.state["day"]) - sim.rng.randi_range(0, 90)
	var homes: Array = ["apt_complex", "res_high", "res_mid", "res_low", "mixed", "tower_res"]
	for gap in [["police", 0.45, 16], ["fire", 0.5, 16], ["hospital", 0.45, 12], ["school", 0.4, 12], ["park", 0.35, 12]]:
		RealCities.fill_gaps(sim, tools, gap[0], gap[1], gap[2], homes)
	# 자원순환센터 (적환장) in every part of the city: collection trucks need one within reach, not just enough capacity
	var nts := RealCities.spread_plants(sim, tools, "transfer_station", 3200.0, _log)
	# 배수지 across the city: water pressure only reaches so far along the mains from a pumping station
	nts += RealCities.spread_plants(sim, tools, "reservoir", 3000.0, _log)
	RealCities.balance_utilities(sim, tools, _log)
	# with the schools, parks and services in place land values are final: the city as it stands today is built
	# out to them (otherwise it would only reach its size a day after loading)
	sim._recompute_maps()
	for b in sim.buildings:
		if not b["zoned"] or b.has("h_real") or b["type"] == "apt_complex":
			continue
		var lv2 := sim.sample_map("lv", b["pos"])
		var tl := clampi(sim._target_level(b, lv2), 1, CitySimulation.BUILDING_SPECS[b["type"]].get("max_lvl", 1))
		if tl > int(b["level"]):
			b["level"] = tl
			sim._apply_level_stats(b)
	RealCities.balance_utilities(sim, tools, _log)
	OsmCity.paint_dongs(sim)
	sim.end_batch()
	sim.util.auto_link(sim)
	for pol in ["recycling", "transit_free", "smart_signal"]:
		sim.set_policy(pol, true)
	sim.state["treasury"] = 25000000
	sim.state["market"] = 1.5
	sim.state["tax_res"] = 0.10
	# residents and jobs of every building at its final level and occupancy (the per-building update runs in slices)
	for b in sim.buildings:
		if b["zoned"] and b["status"] == "active":
			b["residents"] = int(b["cap_res"] * b["fill"])
			b["jobs"] = int(b["cap_jobs"] * b["fill"] * sim._jobs_mult(b))
	sim._recompute_maps()
	sim._instant_tick()
	var pop0 := float(sim.state["population"])
	sim.state["n_child"] = pop0 * 0.10
	sim.state["n_work"] = pop0 * 0.72
	sim.state["n_old"] = pop0 * 0.18
	sim.state["fertility"] = sim._fertility()
	sim._instant_tick()
	sim._update_milestones(true)
	sim.begin_batch()
	RealCities.balance_utilities(sim, tools, _log)
	sim.end_batch()
	sim._spawn_initial_vehicles(220)
	sim.push_news("#서울 — 북악산과 남산 사이 도심에서 한강 건너 강남까지, 실측 지형과 OpenStreetMap의 실제 도로·아파트 단지·지하철·고층 빌딩으로 재현한 도시입니다. (지도 데이터 © OpenStreetMap 기여자, ODbL)",
		Vector3(TerrainField.WORLD_CENTER, 40, TerrainField.WORLD_CENTER), -1, "info")
	print("SEOUL transfer stations + reservoirs spread=%d" % nts)
	print("SEOUL built in %d ms · buildings=%d pop=%d jobs=%d roads=%d metro=%d districts=%d failed=%d" % [Time.get_ticks_msec() - t0, sim.buildings.size(),
		int(sim.state["population"]), int(sim.state["total_jobs"]), sim.roads.segments.size(), lines, sim.districts.list.size(), _log.size()])
	for l in _log.slice(0, 12):
		print("  SEOUL skip: ", l)
	sim.world_changed.emit()
