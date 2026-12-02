class_name UiwangMap
extends RefCounted

# 의왕시 (Uiwang-si, Gyeonggi-do) as a playable example city, laid out on its real geography.
# Local coordinates: metres from 의왕시청 (고천동), x = east, y = north (world z = centre - y).
# Terrain: real elevation data (SRTM), baked into data/terrain_v3_uiwang.bin by tools/geo/uiwang_terrain.py,
# with heights taken relative to the local stream level so 안양천 · 학의천 · 황구지천 and the two reservoirs
# sit at the game's water level. Summits, lakes and streams found in the data are in UiwangGeo.
# Positions of roads, stations and buildings come from map coordinates (37.3447°N 126.9683°E = origin,
# 1° lat ≈ 111 km, 1° lon ≈ 88.5 km) and are rounded.

const ORIGIN_LATLON := Vector2(37.3447, 126.9683)

# Surface railways: 경부선 (수도권 전철 1호선) up the 안양천 valley past 의왕역 and 왕송호수, and the
# freight siding into 의왕ICD. Stations: [x, y, name]
const RAILS := [
	["경부선 · 1호선", [[-5300, 8190], [-4800, 7600], [-4100, 6800], [-3300, 6100], [-2900, 5200], [-2200, 3050], [-1730, 990], [-1770, -110], [-1770, -2660], [-1720, -3000], [-1300, -3750], [-900, -4350], [-300, -4650], [260, -4940], [700, -5600], [1100, -8190]]],
	["의왕ICD 인입선", [[-1740, -2850], [-1200, -3950], [-500, -3880], [100, -3700], [800, -3780]]],
]
const RAIL_STATIONS := [[-2200, 3050, "금정역"], [-1730, 990, "군포역"], [-1770, -110, "당정역"], [-1770, -2660, "의왕역"], [260, -4940, "성균관대역"]]

# Railways and stations: from OpenStreetMap when the data file is there, else the sketch above
static func rails() -> Array:
	return UiwangOsm.rails() if UiwangOsm.available() else RAILS

static func rail_stations() -> Array:
	return UiwangOsm.rail_stations() if UiwangOsm.available() else RAIL_STATIONS

# Distance (m) from a local point to the nearest railway
static func rail_dist(x: float, y: float) -> float:
	var d := INF
	for rl in rails():
		d = minf(d, _poly_dist(Vector2(x, y), rl[1]))
	return d

static func to_world(x: float, y: float) -> Vector2:
	return Vector2(TerrainField.WORLD_CENTER + x, TerrainField.WORLD_CENTER - y)

static func _seg_dist(p: Vector2, a: Vector2, b: Vector2) -> float:
	return Geometry2D.get_closest_point_to_segment(p, a, b).distance_to(p)

static func _poly_dist(p: Vector2, pts: Array) -> float:
	var d := INF
	for i in range(pts.size() - 1):
		d = minf(d, _seg_dist(p, Vector2(pts[i][0], pts[i][1]), Vector2(pts[i + 1][0], pts[i + 1][1])))
	return d

# The terrain is the baked real-elevation grid; nothing to precompute
static func prepare() -> void:
	pass

# Height at a world position (beyond the map: the nearest edge height, the outer ring adds distant ranges)
static func height(wx: float, wz: float) -> float:
	if not TerrainField.is_ready():
		return 30.0
	return TerrainField.sample_height(clampf(wx, 0.0, TerrainField.WORLD_SIZE), clampf(wz, 0.0, TerrainField.WORLD_SIZE))

# Pedestrian / bike paths along the streams and around the reservoirs (local coords)
static func paths() -> Array:
	var out: Array = []
	for s in UiwangGeo.STREAMS:
		out.append(s[1])
	for lk in UiwangGeo.LAKES:
		var ring: Array = []
		var c := to_world(float(lk[0]), float(lk[1]))
		for k in range(49):
			var a := TAU * float(k % 48) / 48.0
			var d := Vector2(cos(a), sin(a))
			var r := 30.0
			while r < 900.0 and TerrainField.is_water(c.x + d.x * r, c.y - d.y * r):
				r += 10.0
			ring.append([float(lk[0]) + d.x * (r + 6.0), float(lk[1]) + d.y * (r + 6.0)])
		out.append(ring)
	return out

# ---------------------------------------------------------------------------
# City build
# ---------------------------------------------------------------------------
static var _log: Array = []

static func _run(tools: CityAITools, name: String, args: Dictionary) -> Dictionary:
	var out := tools.execute(name, args)
	if not out.get("ok", false):
		_log.append("%s %s → %s" % [name, JSON.stringify(args).substr(0, 80), str(out.get("error", ""))])
	return out

static func _road(tools: CityAITools, pts: Array, kind: String = "four_lane") -> void:
	_run(tools, "build_road", {"points": pts, "road_type": kind})

# Regional motorway (maintained by the state, not the city): chain of six-lane segments, ends are outside links
static func _motorway(sim: CitySimulation, pts: Array, rtype: int, force_elev: int = -99) -> void:
	var w: Array = []
	for q in pts:
		var p2 := to_world(q[0], q[1])
		w.append(Vector3(p2.x, TerrainField.sample_height(p2.x, p2.y) + 0.22, p2.y))
	var before := sim.roads._next_seg_id
	for i in range(w.size() - 1):
		var a: Vector3 = w[i]
		var b: Vector3 = w[i + 1]
		var dev := 0.0
		var wet := false
		for k in range(1, 32):
			var p := a.lerp(b, float(k) / 32.0)
			dev = maxf(dev, absf(TerrainField.sample_height(p.x, p.z) - p.y))
			wet = wet or TerrainField.is_water(p.x, p.z)
		var elev := RoadNetwork.Elev.GRADE if dev > 12.0 else RoadNetwork.Elev.GROUND
		if force_elev != -99:
			elev = force_elev
		sim.roads.add_segment(a, b, rtype, null, 14.0, elev)
	for sid in sim.roads.segments.keys():
		if int(sid) >= before:
			sim.roads.segments[sid]["regional"] = true
	for e in [w[0], w[w.size() - 1]]:
		var p: Vector3 = e
		if absf(p.x - TerrainField.WORLD_CENTER) > 7000.0 or absf(p.z - TerrainField.WORLD_CENTER) > 7000.0:
			sim.roads.get_or_create_node(p, 14.0, true)

# Fills a neighbourhood's blocks with complexes, nearest the centre first (big ones where they fit)
static func _fill_complexes(sim: CitySimulation, cx: float, cy: float, r: float, want: Dictionary) -> void:
	var cands: Array = []
	var step := 45.0
	var n := int(r / step)
	for ix in range(-n, n + 1):
		for iy in range(-n, n + 1):
			var d := Vector2(ix, iy).length() * step
			if d <= r:
				cands.append([d, cx + float(ix) * step, cy + float(iy) * step])
	cands.sort_custom(func(a, b): return float(a[0]) < float(b[0]))
	for c in cands:
		var left := 0
		for k in want.keys():
			left += int(want[k])
		if left == 0:
			return
		if rail_dist(c[1], c[2]) < 125.0:
			continue
		var p2 := to_world(c[1], c[2])
		var p := Vector3(p2.x, TerrainField.sample_height(p2.x, p2.y), p2.y)
		for size in ["L", "M", "S"]:
			if int(want[size]) <= 0:
				continue
			if sim.evaluate_complex(size, p, 0.0)["valid"] and sim.place_complex(size, p, 0.0):
				want[size] = int(want[size]) - 1
				break
	for k in want.keys():
		if int(want[k]) > 0:
			_log.append("%d × %s complexes near (%d, %d) did not fit" % [int(want[k]), k, int(cx), int(cy)])

# A complex on a free block inside a neighbourhood (tries points across the area, aligned with its streets)
static func _place_complex(sim: CitySimulation, cx: float, cy: float, r: float, size: String) -> bool:
	for k in range(160):
		var a := sim.rng.randf() * TAU
		var d := sqrt(sim.rng.randf()) * r
		var p2 := to_world(cx + cos(a) * d, cy + sin(a) * d)
		var p := Vector3(p2.x, TerrainField.sample_height(p2.x, p2.y), p2.y)
		var ev := sim.evaluate_complex(size, p, 0.0)
		if ev["valid"] and sim.place_complex(size, p, 0.0):
			return true
	_log.append("complex %s near (%d, %d): no free block" % [size, int(cx), int(cy)])
	return false

static func build(sim: CitySimulation) -> void:
	_log.clear()
	var t0 := Time.get_ticks_msec()
	sim.rng.seed = 437
	sim._clear_all()
	sim._reset_state()
	sim.state["mode"] = "uiwang"
	sim.state["city_name"] = "의왕시"
	sim.state["unlock_all"] = true
	sim.state["treasury"] = 50000000
	sim.state["day"] = 133        # 10월: 맑은 가을
	# real scale: the city spreads over ~54 km², so public services and utility mains reach further than in the
	# compact fictional map; most working residents commute to 서울·안양·수원 (outside jobs)
	sim.state["svc_scale"] = 2.6
	sim.state["time_hours"] = 10.0
	# the city's land: everything from the 군포/안양 border to the 백운산·청계산 ridge
	for tx in range(-4, 8):
		for ty in range(-6, 8):
			var p2 := to_world(float(tx) * 1000.0 + 500.0, float(ty) * 1000.0 + 500.0)
			sim.owned_tiles[CitySimulation.tile_of(Vector3(p2.x, 0, p2.y))] = true
	sim.begin_batch()
	var tools := CityAITools.new(sim, null)

	if UiwangOsm.available():
		_build_osm(sim, tools)
	else:
		_build_handmade(sim, tools)

	# keep the railway corridor free of buildings
	for cell in sim.zones.cells.values():
		var cp: Vector3 = cell["pos"]
		if int(cell["zone"]) != ZoneGrid.Zone.NONE and rail_dist(cp.x - TerrainField.WORLD_CENTER, TerrainField.WORLD_CENTER - cp.z) < 18.0:
			cell["zone"] = ZoneGrid.Zone.NONE
	sim.end_batch()
	sim._recompute_maps()
	sim._revalidate_bus_lines()
	# ---- The city as it stands today: built out, mature buildings
	for _pass in range(3):
		sim._grow_all_instant()
	for b in sim.buildings:
		if b["type"] == "apt_complex":
			b["status"] = "active"
			b["level"] = sim.rng.randi_range(2, 3)
		b["fill"] = 1.0
		b["lvl_progress"] = sim.rng.randf_range(0.0, 0.9)
		if b["zoned"] and b["type"] != "apt_complex":
			var lv := sim.sample_map("lv", b["pos"])
			b["level"] = clampi(sim._target_level(b, lv) - sim.rng.randi_range(0, 1), 1, CitySimulation.BUILDING_SPECS[b["type"]].get("max_lvl", 1))
		sim._apply_level_stats(b)
		if b["zoned"]:
			b["born"] = int(sim.state["day"]) - (sim.rng.randi_range(5, 60) if b["type"] == "apt_complex" else sim.rng.randi_range(0, 90))

	# ---- 행정동 (지구) and their policies
	var dids: Dictionary = UiwangOsm.paint_dongs(sim) if UiwangOsm.available() else _handmade_dongs(sim)
	for dn in dids.keys():
		var did: int = dids[dn]
		match dn:
			"부곡동":
				sim.set_district_spec(did, "logistics")    # 의왕ICD · 철도 물류
			"청계동":
				sim.set_district_policy(did, "height", true)   # 개발제한구역·경관 보호
				sim.set_district_policy(did, "noise", true)
			"내손1동", "내손2동":
				sim.set_district_policy(did, "walk", true)
	sim.util.auto_link(sim)
	for pol in ["recycling", "transit_free", "smart_signal"]:
		sim.set_policy(pol, true)
	sim.state["treasury"] = 850000
	sim.state["outside_jobs"] = int(float(sim.state["population"]) * 0.33)
	sim.state["market"] = 1.18
	sim.state["tax_res"] = 0.10
	sim._recompute_maps()
	sim._instant_tick()
	var pop0 := float(sim.state["population"])
	sim.state["n_child"] = pop0 * 0.11
	sim.state["n_work"] = pop0 * 0.72
	sim.state["n_old"] = pop0 * 0.17
	sim.state["fertility"] = sim._fertility()
	sim._instant_tick()
	sim._update_milestones(true)
	sim._spawn_initial_vehicles(150)
	sim.push_news("#의왕시 — 모락산과 백운호수 사이, 철도와 물류의 도시에 오신 것을 환영합니다. 실측 지형과 OpenStreetMap의 실제 도로·단지 배치로 재현한 예제 도시입니다. (지도 데이터 © OpenStreetMap 기여자, ODbL)" if UiwangOsm.available() else "#의왕시 — 모락산과 백운호수 사이, 철도와 물류의 도시에 오신 것을 환영합니다. 실제 지형을 재현한 예제 도시입니다.", Vector3(TerrainField.WORLD_CENTER, 40, TerrainField.WORLD_CENTER), -1, "info")
	print("UIWANG built in %d ms · buildings=%d pop=%d roads=%d failed=%d" % [Time.get_ticks_msec() - t0, sim.buildings.size(), int(sim.state["population"]), sim.roads.segments.size(), _log.size()])
	for l in _log:
		print("  UIWANG skip: ", l)
	sim.world_changed.emit()

# The hand-placed layout (used when the OpenStreetMap data file is missing)
static func _build_handmade(sim: CitySimulation, tools: CityAITools) -> void:
	# ---- Regional motorways (outside connections)
	# 수도권제1순환고속도로: 판교 → 청계요금소 → 학의JC → 평촌IC → 산본
	_motorway(sim, [[8190, 4300], [6200, 4800], [4300, 5150], [2900, 5350], [1600, 5050], [300, 4980], [-1100, 5150], [-3500, 5250], [-8190, 4700]], RoadNetwork.RoadType.SIX_LANE_HIGHWAY)
	# 영동고속도로: 군포 → 부곡IC → 동수원
	_motorway(sim, [[-8190, -3900], [-4200, -4250], [-1600, -4550], [300, -4720], [3000, -5000], [8190, -5450]], RoadNetwork.RoadType.SIX_LANE_HIGHWAY)
	# 과천-봉담 도시고속화도로: 과천 → 학의JC → 청계IC → 고천 → 의왕IC → 봉담
	_motorway(sim, [[3600, 8190], [3300, 6600], [2900, 5350], [2080, 4250], [1600, 2600], [1350, 900], [1300, -800], [1200, -2600], [1050, -4720], [850, -8190]], RoadNetwork.RoadType.EXPRESSWAY)

	# ---- Arterials (왕복 4차선 이상, 도로변에 건물이 들어섬)
	# 경수대로 (국도 1호선): 안양 호계 → 오전 → 고천(시청) → 부곡 → 지지대고개 → 수원
	_road(tools, [[-2900, 1500], [-1800, 700], [-900, 250], [-250, -350], [-450, -1700], [-250, -2600], [-150, -3300], [-200, -4720], [-150, -6500], [-100, -8150]])
	# 내손·포일 축 (갈미로·내손로): 고천 → 모락산 동쪽 → 내손 → 포일 → 인덕원
	_road(tools, [[-250, -350], [-200, 800], [150, 2000], [300, 3300], [300, 4980], [800, 5700], [800, 6500], [700, 8150]])
	# 청계로 · 백운호수로: 포일 → 청계 → 학의 → 백운밸리 → 고천
	_road(tools, [[800, 5700], [1700, 5450], [2700, 5000], [3350, 4300], [3450, 3100], [3200, 2300], [2300, 1400], [1350, 900], [450, 250], [-250, -350]])
	# 오전로: 시청 → 오전동 → 군포 경계
	_road(tools, [[-900, 250], [-1300, 900], [-2100, 650], [-3300, 450], [-5200, 300]])
	# 부곡 순환: 경수대로 → 의왕역 → 월암 → 오전
	_road(tools, [[-450, -1700], [-1000, -2150], [-1650, -2400], [-2100, -1600], [-2000, -500], [-1800, 700]])
	# ICD 진입로 · 의왕IC 연결
	_road(tools, [[-150, -3300], [400, -3350], [1200, -3300]])
	_road(tools, [[1300, -800], [500, -1000], [-450, -1700]])

	# 백운호수로 (호수 서쪽 카페거리)
	_road(tools, [[2050, 4250], [2200, 3700], [2280, 3050], [2700, 2650], [3200, 2300]], "two_lane")

	# ---- Neighbourhoods (동네 도로망: 아파트 단지가 들어갈 수 있게 큰 블록)
	for g in [
		[350, -250, 900, 700, 230, 12, "two_lane"],       # 고천동 (시청·고천지구)
		[-1250, 650, 800, 700, 240, -18, "two_lane"],     # 오전동 주거지
		[-2300, 200, 450, 400, 150, -10, "two_lane"],     # 오전 산업단지
		[250, 3900, 1100, 1200, 280, 8, "two_lane"],      # 내손동
		[1250, 5900, 900, 600, 240, -25, "two_lane"],     # 포일동 (포일지구 · 인덕원 IT밸리)
		[2720, 4680, 420, 400, 130, 35, "two_lane"],      # 청계동 전원 주택가 (학의천 동쪽 둔덕)
		[3150, 2450, 800, 600, 270, 20, "two_lane"],      # 학의동 백운밸리
		[-800, -2050, 1000, 700, 250, 22, "two_lane"],    # 부곡동 (의왕역 생활권)
		[-2150, -1150, 600, 600, 270, 5, "two_lane"],     # 월암지구
		[450, -3650, 800, 450, 220, 0, "two_lane"],       # 의왕ICD · 이동 산업지역
	]:
		_run(tools, "build_road_grid", {"x": g[0], "y": g[1], "width": g[2], "height": g[3], "spacing": g[4], "rotation": g[5], "road_type": g[6], "avenue_type": "four_lane"})
	sim._rebuild_all_zones()

	# ---- Apartment complexes first (의왕은 대부분 아파트 단지): [중심 x, y, 대·중·소단지 수, 범위]
	for area in [
		[250, 3900, 10, 6, 2, 640],    # 내손동 (내손 e편한세상·래미안·인덕원 푸르지오 등)
		[1350, 5800, 4, 3, 1, 440],    # 포일동 (포일 자이 등)
		[3150, 2450, 5, 3, 1, 430],    # 백운밸리
		[-1250, 650, 5, 3, 2, 430],    # 오전동
		[400, -250, 4, 3, 1, 450],     # 고천지구
		[-800, -2000, 6, 4, 2, 540],   # 부곡동
		[-2150, -1150, 3, 2, 1, 340],  # 월암지구
	]:
		_fill_complexes(sim, float(area[0]), float(area[1]), float(area[5]), {"L": int(area[2]), "M": int(area[3]), "S": int(area[4])})

	# ---- Zoning (도시계획): 상가·빌라·주택·산업 (아파트는 위 단지로)
	for z in [
		[150, 100, 150, "com_high"], [-150, -500, 140, "mixed"], [450, -750, 160, "res_mid"],                  # 고천동
		[850, 50, 230, "res_mid"], [750, -750, 170, "com_low"],
		[-1500, 350, 200, "res_mid"], [-900, 250, 120, "com_low"], [-2300, 200, 200, "ind"],                   # 오전동
		[300, 3950, 120, "com_high"], [-150, 4400, 160, "res_mid"], [0, 3300, 120, "com_low"],                 # 내손동
		[-350, 3800, 200, "res_mid"],
		[1000, 6100, 200, "office"], [800, 5800, 110, "com_high"],                                             # 포일동
		[2700, 4700, 220, "res_low"], [2250, 3600, 180, "com_low"],                                            # 청계동 · 백운호수
		[3400, 2900, 120, "com_low"],                                                                          # 백운밸리
		[-1100, -2350, 200, "res_mid"], [-1500, -2350, 150, "com_low"], [-300, -2450, 170, "res_low"],         # 부곡동
		[450, -3650, 300, "ind"],                                                                              # 의왕ICD
	]:
		_run(tools, "zone_area", {"x": z[0], "y": z[1], "radius": z[2], "zone": z[3]})

	# ---- Public facilities (실제 위치 근처)
	var named := []
	for f in [
		["community", 0, 0, "의왕시청"],
		["community", 150, 3700, "내손1동 행정복지센터"], ["community", 1300, 5650, "내손2동 행정복지센터"], ["community", -1200, 500, "오전동 행정복지센터"],
		["community", -700, -2150, "부곡동 행정복지센터"], ["community", 2700, 4800, "청계동 행정복지센터"], ["community", 300, -500, "고천동 행정복지센터"],
		# 안전: 의왕경찰서·지구대, 의왕소방서·119안전센터
		["police", 320, 180, "의왕경찰서"], ["police", 300, 4200, "내손지구대"], ["police", 1300, 5900, "포일파출소"], ["police", -1150, 750, "오전지구대"],
		["police", -800, -2200, "부곡지구대"], ["police", 3100, 2700, "청계파출소"], ["police", -2100, -1100, ""], ["police", 400, -3500, ""],
		["fire", -650, 850, "의왕소방서"], ["fire", 200, 3600, "내손119안전센터"], ["fire", -900, -2000, "부곡119안전센터"], ["fire", 3000, 2900, "청계119안전센터"],
		["fire", 1200, 5700, ""], ["fire", 500, -300, ""], ["fire", -2200, -1300, ""], ["fire", 600, -3700, ""],
		# 의료
		["hospital", 850, -900, ""], ["hospital", 450, 3800, ""], ["hospital", -900, -1800, ""], ["hospital", -1300, 900, ""], ["hospital", 3300, 2400, ""],
		# 교육
		["library", 300, 3950, "의왕시중앙도서관"], ["library", -600, -2300, "부곡도서관"], ["library", 3200, 2600, "백운호수도서관"],
		["school", 100, 4350, ""], ["school", 600, 3600, ""], ["school", 1150, 5950, ""], ["school", -1300, 1000, ""], ["school", -800, -1700, ""],
		["school", 3250, 2200, ""], ["school", 450, -300, ""], ["school", -2050, -1250, ""], ["school", 2600, 4600, ""],
		["university", -1950, -2300, "한국교통대학교 의왕캠퍼스"],
		# 명소·생활
		["rail_museum", -1650, -2850, "철도박물관"], ["market", -900, -2050, "부곡도깨비시장"],
		["park", -650, -3200, "왕송호수공원"], ["park", -1700, -3500, "레일바이크 공원"], ["park", 2300, 3300, "백운호수 수변공원"], ["park", -800, 2000, "모락산 근린공원"],
		["park", 0, 300, "시청 앞 광장"], ["park", 3300, 2900, ""], ["park", 300, 4400, ""], ["park", -200, 3400, ""], ["park", 1500, 6000, ""],
		["park", -1400, 600, ""], ["park", -600, -1800, ""], ["park", -2150, -900, ""], ["park", 700, -700, ""], ["park", 2500, 4900, ""],
		["welfare", 350, 4050, ""], ["welfare", -400, -1900, ""], ["welfare", -1000, 600, ""], ["welfare", 3000, 2500, ""], ["welfare", 1100, 5600, ""],
		# 물류
		["cargo_terminal", 300, -3550, "의왕ICD 제1터미널"], ["cargo_terminal", 800, -3700, "의왕ICD 제2터미널"],
		# 기반시설: 전력은 한전 변전소로 받고, 상수는 광역상수도(K-water)와 호수 취수
		["substation", -2500, -500, "신의왕변전소"], ["substation", 1700, -3900, ""], ["substation", 1900, 1300, ""], ["substation", -600, 4700, ""], ["substation", 2000, 5300, ""],
		["kwater", -600, 1500, "광역상수도 배수지"], ["kwater", 900, 4500, ""], ["kwater", -1400, -1800, ""], ["kwater", 3500, 3300, ""], ["kwater", 1800, 6200, ""],
		["water", -1600, -4300, "왕송호수 취수장"], ["water", 2800, 3800, ""],
		["reservoir", 1600, -1400, ""], ["reservoir", 2300, 1500, ""], ["reservoir", 1900, 5900, ""],
		["sewage_regional", -1600, -4400, "의왕 물재생센터"], ["sewage_regional", -1500, 6000, "안양 박달 물재생센터 (광역)"], ["sewage", 2000, 2000, ""], ["sewage", -2700, -200, ""],
		["incinerator", 1300, -4100, "의왕 자원회수시설"], ["incinerator", -1300, 5800, "안양 자원회수시설 (광역)"], ["incinerator", -2800, 0, ""], ["incinerator", 2300, -4300, ""], ["landfill", 2200, -3300, ""],
		["substation", -1500, -3900, ""], ["substation", 3600, 2100, ""], ["substation", -900, 3300, ""], ["kwater", 300, -1300, ""], ["kwater", -1900, 300, ""],
		["sewage_regional", 2600, 1700, ""], ["incinerator", 2600, 5800, ""],
		["drain_pump", -400, -2900, ""], ["drain_pump", 900, 5300, ""], ["drain_pump", 2100, 3900, ""],
	]:
		var out := _run(tools, "place_building", {"type": f[0], "x": f[1], "y": f[2]})
		if out.get("ok", false) and str(f[3]) != "":
			var b := sim.get_building(int(out.get("building_id", -1)))
			if not b.is_empty():
				b["name"] = f[3]

	# ---- Rail (지하철 노선으로 표현): 1호선 군포-당정-의왕-성균관대, 4호선 평촌-인덕원
	for line in [["1호선", [[-1730, 990], [-1770, -110], [-1770, -2600], [250, -4950]], ["군포역", "당정역", "의왕역", "성균관대역"]],
			["4호선", [[-415, 5500], [735, 6270]], ["평촌역", "인덕원역"]]]:
		var out := _run(tools, "build_metro_line", {"stations": line[1]})
		if out.get("ok", false):
			var ml: Dictionary = sim.metro_lines[sim.metro_lines.size() - 1]
			var sts: Array = ml["stations"]
			for i in range(mini(sts.size(), (line[2] as Array).size())):
				var sb := sim.get_building(int(sts[i]))
				if not sb.is_empty():
					sb["name"] = line[2][i]
	# 시내버스: 시청 ↔ 내손 ↔ 포일 / 시청 ↔ 부곡 ↔ 의왕역
	_run(tools, "build_bus_line", {"stops": [[0, 150], [150, 2000], [300, 3500], [300, 4600], [900, 5700]]})
	_run(tools, "build_bus_line", {"stops": [[-250, -350], [-450, -1500], [-1000, -2150], [-1650, -2450], [-2050, -1300]]})
	_run(tools, "build_bus_line", {"stops": [[450, 250], [1350, 900], [2400, 1500], [3300, 2600], [3400, 3500]]})


# The real layout from OpenStreetMap
static func _build_osm(sim: CitySimulation, tools: CityAITools) -> void:
	# roads are built across the whole map (links to 안양·군포·수원); afterwards the city owns the tiles
	# that the 의왕시 boundary touches, plus the 4호선 stations at its northern edge
	for tx in range(CitySimulation.TILES_N):
		for tz in range(CitySimulation.TILES_N):
			sim.owned_tiles[Vector2i(tx, tz)] = true
	var rs := UiwangOsm.build_roads(sim, tools)
	sim.owned_tiles.clear()
	for nm in ["평촌", "인덕원"]:
		var st := UiwangOsm.station(nm)
		if not st.is_empty():
			var sw := to_world(st[0], st[1])
			sim.owned_tiles[CitySimulation.tile_of(Vector3(sw.x, 0, sw.y))] = true
	for tx in range(CitySimulation.TILES_N):
		for tz in range(CitySimulation.TILES_N):
			var hit := false
			for fx in [0.1, 0.5, 0.9]:
				for fz in [0.1, 0.5, 0.9]:
					var wx: float = (float(tx) + float(fx)) * CitySimulation.TILE
					var wz: float = (float(tz) + float(fz)) * CitySimulation.TILE
					if UiwangOsm.in_city(wx - TerrainField.WORLD_CENTER, TerrainField.WORLD_CENTER - wz):
						hit = true
			if hit:
				sim.owned_tiles[Vector2i(tx, tz)] = true
	sim._rebuild_all_zones()
	var nc := UiwangOsm.place_complexes(sim)
	var zc := UiwangOsm.zone_from_landuse(sim)
	print("UIWANG osm roads=%s segments=%d complexes=%d zones=%s" % [str(rs), sim.roads.segments.size(), nc, str(zc)])
	# public facilities where they really are (named), then the city-wide utilities OSM does not map
	for f in UiwangOsm.amenities():
		_facility(sim, tools, f)
	for f in [
		["rail_museum", -1500, -3000, "철도박물관"], ["park", 0, 250, "시청 앞 광장"],
		["hospital", 500, 3900, ""], ["hospital", -1200, -2600, ""],
		["welfare", 350, 4050, ""], ["welfare", -1100, -2700, ""], ["welfare", 0, 1300, ""], ["welfare", 2600, 4900, ""],
		["substation", -2500, -500, "신의왕변전소"], ["substation", 1700, -3900, ""], ["substation", 1900, 1300, ""], ["substation", -600, 4700, ""],
		["substation", 2000, 5300, ""], ["substation", -1500, -3900, ""], ["substation", 3600, 2100, ""], ["substation", -900, 3300, ""],
		["kwater", -600, 1500, "광역상수도 배수지"], ["kwater", 900, 4500, ""], ["kwater", -1400, -1800, ""], ["kwater", 3500, 3300, ""],
		["kwater", 1800, 6200, ""], ["kwater", 300, -1300, ""], ["kwater", -1900, 300, ""],
		["water", -1600, -4300, "왕송호수 취수장"], ["water", 2800, 3800, ""],
		["reservoir", 1600, -1400, ""], ["reservoir", 2300, 1500, ""], ["reservoir", 1900, 5900, ""],
		["sewage_regional", -1600, -4800, "의왕 물재생센터"], ["sewage_regional", -1500, 6000, "안양 박달 물재생센터 (광역)"],
		["sewage_regional", 2600, 1700, ""], ["sewage", 2000, 2000, ""], ["sewage", -2700, -200, ""],
		["incinerator", 1300, -4100, "의왕 자원회수시설"], ["incinerator", -1300, 5800, "안양 자원회수시설 (광역)"],
		["incinerator", -2800, 0, ""], ["incinerator", 2300, -4300, ""], ["incinerator", 2600, 5800, ""], ["incinerator", 1500, -2500, ""], ["landfill", 2200, -3300, ""],
		["drain_pump", -400, -2900, ""], ["drain_pump", 900, 5300, ""], ["drain_pump", 2100, 3900, ""],
		# capacity for the whole built-up city (빌라·주택가 included)
		["substation", -500, -3500, ""], ["substation", 1500, 4200, ""], ["substation", -1000, 2500, ""], ["substation", 600, -1800, ""],
		["kwater", 0, -2500, ""], ["kwater", 1200, 3000, ""], ["kwater", 2800, 2500, ""], ["kwater", -1200, 1800, ""],
		["sewage_regional", -2300, -3000, ""], ["sewage_regional", -1500, 2800, ""],
		["incinerator", 1800, -1000, ""], ["incinerator", -2200, 1500, ""], ["landfill", 3000, -2500, ""],
	]:
		_facility(sim, tools, f)
	# 지구대 · 119안전센터 · 병의원 · 공원 that OSM does not map: added where the apartment complexes are least covered
	for gap in [["police", 0.45, 10], ["fire", 0.5, 10], ["hospital", 0.45, 8], ["park", 0.35, 10], ["welfare", 0.3, 4]]:
		_fill_gaps(sim, tools, gap[0], gap[1], gap[2])
	# 수도권 전철 1호선 · 4호선 stations where they really are
	for line in [["1호선", ["군포", "당정", "의왕", "성균관대"]], ["4호선", ["평촌", "인덕원"]]]:
		var pts: Array = []
		var names: Array = []
		for nm in line[1]:
			var st := UiwangOsm.station(nm)
			if not st.is_empty():
				pts.append(st)
				names.append(nm + "역")
		if pts.size() < 2:
			continue
		var out := _run(tools, "build_metro_line", {"stations": pts})
		if out.get("ok", false):
			var ml: Dictionary = sim.metro_lines[sim.metro_lines.size() - 1]
			var sts: Array = ml["stations"]
			for i in range(mini(sts.size(), names.size())):
				var sb := sim.get_building(int(sts[i]))
				if not sb.is_empty():
					sb["name"] = names[i]
	# 시내버스: 시청 ↔ 오전 ↔ 내손 ↔ 인덕원 / 시청 ↔ 부곡 ↔ 의왕역 / 시청 ↔ 백운밸리 ↔ 청계
	_run(tools, "build_bus_line", {"stops": [[0, 150], [0, 1300], [600, 3700], [1100, 4800], [768, 6200]]})
	_run(tools, "build_bus_line", {"stops": [[0, -150], [-700, -1500], [-1000, -2900], [-1700, -2600], [-1300, -3400]]})
	_run(tools, "build_bus_line", {"stops": [[500, 100], [1500, 1200], [2600, 2900], [2450, 4800]]})

# A facility must front a city street (a motorway has no utility mains or kerb access)
static func _place_on_city_street(sim: CitySimulation, tools: CityAITools, t: String, x: float, y: float) -> Dictionary:
	var out := {}
	for off in [Vector2.ZERO, Vector2(90, 0), Vector2(-90, 0), Vector2(0, 90), Vector2(0, -90), Vector2(160, 160), Vector2(-160, -160), Vector2(160, -160), Vector2(-160, 160)]:
		out = tools.execute("place_building", {"type": t, "x": x + off.x, "y": y + off.y})
		if not out.get("ok", false):
			continue
		var b := sim.get_building(int(out.get("building_id", -1)))
		var acc := sim.util.access_of(sim, b)
		if acc.is_empty() or sim.roads.segments.get(int(acc[0]), {}).get("regional", false):
			sim.bulldoze_by_id(int(b["id"]))
			out = {"ok": false, "error": "고속도로변"}
			continue
		return out
	return out

static func _fill_gaps(sim: CitySimulation, tools: CityAITools, svc: String, want: float, cap: int) -> void:
	var key: String = {"hospital": "health"}.get(svc, svc)
	var placed := 0
	while placed < cap:
		sim._recompute_maps()
		# the least covered complexes, at most four per map refresh and at least 1.2 km apart
		var worst: Array = []
		for b in sim.buildings:
			if b["type"] == "apt_complex" and not b.get("_gap_skip", false):
				var v := sim.sample_map(key, b["pos"])
				if v < want:
					worst.append([v, b])
		if worst.is_empty():
			return
		worst.sort_custom(func(a, c): return float(a[0]) < float(c[0]))
		var picks: Array = []
		for w in worst:
			var p: Vector3 = w[1]["pos"]
			var ok := true
			for q in picks:
				if Vector2(p.x - q.x, p.z - q.z).length() < 1200.0:
					ok = false
			if ok:
				picks.append(p)
				if picks.size() >= mini(4, cap - placed):
					break
		var any := false
		for p in picks:
			var out := tools.execute("place_building", {"type": svc, "x": p.x - TerrainField.WORLD_CENTER, "y": TerrainField.WORLD_CENTER - p.z})
			if out.get("ok", false):
				placed += 1
				any = true
		if not any:
			return

static func _facility(sim: CitySimulation, tools: CityAITools, f: Array) -> void:
	var out := _place_on_city_street(sim, tools, f[0], float(f[1]), float(f[2]))
	# big plants that find no room in the built-up blocks move out to the nearest open land
	var ring := 1
	while not out.get("ok", false) and ring <= 4 and not ["school", "hospital", "police", "fire", "library", "community", "market", "university", "park"].has(str(f[0])):
		for k in range(8):
			var a := TAU * float(k) / 8.0
			out = _place_on_city_street(sim, tools, f[0], float(f[1]) + cos(a) * 450.0 * ring, float(f[2]) + sin(a) * 450.0 * ring)
			if out.get("ok", false):
				break
		ring += 1
	if not out.get("ok", false):
		if str(f[3]) != "":
			_log.append("%s %s: %s" % [f[0], f[3], str(out.get("error", ""))])
		return
	if str(f[3]) != "":
		var b := sim.get_building(int(out.get("building_id", -1)))
		if not b.is_empty():
			b["name"] = f[3]

static func _handmade_dongs(sim: CitySimulation) -> Dictionary:
	var ids := {}
	var dongs := {
		"고천동": [[300, -250, 650], [-100, 300, 400]],
		"오전동": [[-1250, 650, 650], [-2300, 200, 450]],
		"내손1동": [[0, 3550, 520]],
		"내손2동": [[600, 4300, 450], [1250, 5850, 600]],
		"청계동": [[2650, 4700, 500], [3150, 2550, 600], [2250, 3700, 300]],
		"부곡동": [[-800, -2050, 750], [450, -3650, 600], [-2100, -1150, 450], [-1300, -3100, 450]],
	}
	for dn in dongs.keys():
		var discs: Array = dongs[dn]
		var c0: Array = discs[0]
		var p0 := to_world(c0[0], c0[1])
		var did := sim.create_district(Vector3(p0.x, 0, p0.y), float(c0[2]), dn)
		for k in range(1, discs.size()):
			var ck: Array = discs[k]
			var pk := to_world(ck[0], ck[1])
			sim.paint_district(Vector3(pk.x, 0, pk.y), float(ck[2]), did)
		ids[dn] = did
	return ids
