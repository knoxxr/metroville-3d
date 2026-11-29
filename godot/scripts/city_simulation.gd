class_name CitySimulation
extends RefCounted

# Full rebuild (reset/new city)
signal world_changed
signal roads_changed
signal zones_changed
signal building_added(b: Dictionary)
signal building_removed(bid: int)
signal building_updated(b: Dictionary)
signal notify(text: String, kind: String)
signal milestone_reached(idx: int)

const DAY_SECONDS: float = 40.0
const TICK: float = 1.0

# ---- Balance tuning (validated with the headless balance bot) ----
const TAX_K := {"res": 6.0, "com": 8.0, "ind": 7.0, "off": 9.0}   # daily income per (citizen|job) x level factor x tax rate
const ROAD_UPKEEP_MUL: float = 1.6
const LEVEL_RATE: float = 0.010          # level-up progress per second (~100 s per level when conditions are met)
const IMPORT_CAP: float = 0.35           # imports can cover at most this share of commercial goods demand
const IMPORT_COST: float = 14.0          # daily cost per imported goods unit
const FIRE_CHANCE: float = 0.00004       # per building per second without fire coverage
const START_MONEY: int = 60000

# Tax pressure: 0 at 9 %, mild up to 12 %, steep above (negative = bonus for low taxes)
static func tax_pressure(t: float) -> float:
	if t <= 0.12:
		return (t - 0.09) * 3.0
	return 0.09 + (t - 0.12) * 6.5

# svc: coverage service key, radius: coverage radius (m), ms: milestone needed
const BUILDING_SPECS := {
	"res_low":   {"name": "단독·다가구 주택", "cost": 0, "upkeep": 0, "w": 14.4, "d": 14.4, "base_h": 6.5, "step_h": 1.4, "res": 14, "jobs": 0, "pow": -1.0, "wat": -1.0, "max_lvl": 5, "cat": "res", "far": 150, "cov": 0.36},
	"res_mid":   {"name": "다세대·빌라", "cost": 0, "upkeep": 0, "w": 14.6, "d": 22.6, "base_h": 9.4, "step_h": 2.7, "res": 30, "jobs": 0, "pow": -1.9, "wat": -2.0, "max_lvl": 4, "cat": "res", "far": 200, "cov": 0.40, "h_extra": 3.0},
	"res_high":  {"name": "아파트", "cost": 0, "upkeep": 0, "w": 17.5, "d": 17.5, "base_h": 22.0, "step_h": 11.0, "res": 78, "jobs": 0, "pow": -3.6, "wat": -3.8, "max_lvl": 5, "cat": "res", "far": 250, "cov": 0.17},
	"mixed":     {"name": "주상복합", "cost": 0, "upkeep": 0, "w": 21.0, "d": 21.0, "base_h": 19.0, "step_h": 9.0, "res": 52, "jobs": 22, "pow": -4.2, "wat": -3.8, "max_lvl": 4, "cat": "mixed", "far": 400, "cov": 0.24},
	"com_low":   {"name": "근린 상가", "cost": 0, "upkeep": 0, "w": 13.5, "d": 13.5, "base_h": 7.5, "step_h": 2.5, "res": 0, "jobs": 14, "pow": -1.6, "wat": -1.2, "max_lvl": 3, "cat": "com", "far": 600, "cov": 0.60},
	"com_high":  {"name": "상업 빌딩", "cost": 0, "upkeep": 0, "w": 19.5, "d": 19.5, "base_h": 30.0, "step_h": 18.0, "res": 0, "jobs": 60, "pow": -5.0, "wat": -3.2, "max_lvl": 3, "cat": "com", "far": 800, "cov": 0.36},
	"office":    {"name": "업무 빌딩", "cost": 0, "upkeep": 0, "w": 21.0, "d": 21.0, "base_h": 40.0, "step_h": 24.0, "res": 0, "jobs": 80, "pow": -5.6, "wat": -2.6, "max_lvl": 3, "cat": "off", "far": 1000, "cov": 0.30},
	"ind":       {"name": "공장·창고", "cost": 0, "upkeep": 0, "w": 21.0, "d": 26.0, "base_h": 10.0, "step_h": 2.5, "res": 0, "jobs": 36, "pow": -4.4, "wat": -3.4, "max_lvl": 3, "cat": "ind", "far": 400, "cov": 0.70},
	# Planned apartment complex (아파트 단지): placed as a site, developed by the market when housing demand is high
	"apt_complex": {"name": "아파트 단지", "cost": 0, "upkeep": 0, "w": 96.0, "d": 72.0, "base_h": 42.0, "step_h": 9.0, "res": 900, "jobs": 14, "pow": -34.0, "wat": -36.0, "max_lvl": 3, "cat": "res", "far": 250, "cov": 0.15, "ms": 3, "complex": true},
	# Transit
	"metro_station": {"name": "지하철역", "cost": 14000, "upkeep": 420, "w": 16.0, "d": 11.0, "base_h": 5.5, "step_h": 0.0, "res": 0, "jobs": 12, "pow": -6.0, "wat": -1.0, "ms": 4, "transit": "metro"},
	"wind":      {"name": "풍력 발전기", "cost": 3200, "upkeep": 80, "w": 9.0, "d": 9.0, "base_h": 40.0, "step_h": 0.0, "res": 0, "jobs": 4, "pow": 90.0, "wat": 0.0, "ms": 0},
	"solar":     {"name": "태양광 발전소", "cost": 16000, "upkeep": 360, "w": 26.0, "d": 22.0, "base_h": 7.0, "step_h": 0.0, "res": 0, "jobs": 14, "pow": 420.0, "wat": 0.0, "ms": 2},
	"water":     {"name": "취수 펌프장", "cost": 4000, "upkeep": 120, "w": 14.0, "d": 14.0, "base_h": 10.0, "step_h": 0.0, "res": 0, "jobs": 8, "pow": -8.0, "wat": 520.0, "ms": 0},
	"fire":      {"name": "소방서", "cost": 7500, "upkeep": 200, "w": 17.0, "d": 15.0, "base_h": 12.0, "step_h": 0.0, "res": 0, "jobs": 20, "pow": -4.0, "wat": -4.0, "svc": "fire", "radius": 280.0, "ms": 1},
	"police":    {"name": "경찰서", "cost": 8000, "upkeep": 220, "w": 17.0, "d": 15.0, "base_h": 13.0, "step_h": 0.0, "res": 0, "jobs": 22, "pow": -4.0, "wat": -3.0, "svc": "police", "radius": 280.0, "ms": 2},
	"hospital":  {"name": "종합병원", "cost": 16000, "upkeep": 400, "w": 25.0, "d": 21.0, "base_h": 24.0, "step_h": 0.0, "res": 0, "jobs": 55, "pow": -10.0, "wat": -8.0, "svc": "health", "radius": 380.0, "ms": 1},
	"school":    {"name": "초등학교", "cost": 9500, "upkeep": 240, "w": 21.0, "d": 17.0, "base_h": 11.0, "step_h": 0.0, "res": 0, "jobs": 28, "pow": -5.0, "wat": -5.0, "svc": "edu", "radius": 260.0, "ms": 2},
	"university":{"name": "국립 대학교", "cost": 32000, "upkeep": 700, "w": 32.0, "d": 26.0, "base_h": 20.0, "step_h": 0.0, "res": 0, "jobs": 90, "pow": -16.0, "wat": -12.0, "svc": "edu", "radius": 560.0, "ms": 4},
	"park":      {"name": "도시 공원", "cost": 3600, "upkeep": 60, "w": 21.0, "d": 21.0, "base_h": 4.0, "step_h": 0.0, "res": 0, "jobs": 3, "pow": -0.5, "wat": -1.0, "svc": "park", "radius": 160.0, "ms": 0},
	"landmark":  {"name": "메트로 스카이 타워", "cost": 60000, "upkeep": 800, "w": 26.0, "d": 26.0, "base_h": 112.0, "step_h": 0.0, "res": 0, "jobs": 140, "pow": -18.0, "wat": -10.0, "svc": "park", "radius": 420.0, "ms": 5}
}

const ZONED_TYPES := ["res_low", "res_mid", "res_high", "mixed", "com_low", "com_high", "office", "ind", "apt_complex"]

# Apartment complex sizes: footprint (m), capacity multiplier, typical households
const COMPLEX_SIZES := {
	"S": {"w": 96.0, "d": 72.0, "mul": 1.0, "name": "소단지"},
	"M": {"w": 136.0, "d": 96.0, "mul": 1.9, "name": "중단지"},
	"L": {"w": 176.0, "d": 124.0, "mul": 3.1, "name": "대단지"}
}
const COMPLEX_NAMES := ["한빛마을", "푸른숲", "새솔마을", "누리", "햇살마을", "은하수", "청솔마을", "가람마을", "미르", "다온",
	"솔빛마을", "한울마을", "별빛마을", "숲속마을", "물빛마을", "느티마을", "나래", "솔내마을"]

static func cat_of(btype: String) -> String:
	return BUILDING_SPECS[btype].get("cat", "")

static func is_res_type(btype: String) -> bool:
	var c: String = BUILDING_SPECS[btype].get("cat", "")
	return c == "res" or c == "mixed"

static func is_com_type(btype: String) -> bool:
	var c: String = BUILDING_SPECS[btype].get("cat", "")
	return c == "com" or c == "mixed"
const ROAD_MS := {0: 0, 1: 1, 2: 3, 3: 2}
const ZONE_MS := {1: 0, 3: 0, 6: 0, 7: 1, 2: 3, 4: 3, 8: 3, 5: 4}

const MILESTONES := [
	{"pop": 0,     "name": "개척지",       "reward": 0},
	{"pop": 350,   "name": "작은 마을",     "reward": 10000},
	{"pop": 1100,  "name": "번영하는 마을", "reward": 20000},
	{"pop": 2800,  "name": "읍내",         "reward": 30000},
	{"pop": 6000,  "name": "소도시",       "reward": 45000},
	{"pop": 12000, "name": "도시",         "reward": 70000},
	{"pop": 24000, "name": "대도시",       "reward": 110000},
	{"pop": 48000, "name": "메트로폴리스", "reward": 200000}
]

const MAP_RES: int = 512
const MAP_CELL: float = 32.0
const MAP_KEYS := ["fire", "police", "health", "edu", "park", "poll", "lv", "metro", "bus"]
const MAP_IDX := {"fire": 0, "police": 1, "health": 2, "edu": 3, "park": 4, "poll": 5, "lv": 6, "metro": 7, "bus": 8}

# ---- Public transit ----
const METRO_RADIUS: float = 500.0        # 역세권: 500 m walking catchment
const BUS_RADIUS: float = 300.0
const METRO_TRACK_COST_10M: int = 450
const METRO_TRACK_UPKEEP_10M: float = 4.0
const BUS_UPKEEP: int = 140              # per bus per day
const BUS_MS: int = 1
const FARE: float = 0.12                 # city share of the fare per trip (transit runs at a deficit, like real systems)
const MAX_TRANSIT_SHARE: float = 0.65
# Seoul subway line colours (1호선 navy, 2 green, 3 orange, 4 sky blue, 5 purple, 6 brown, 7 olive, 8 pink, 9 gold)
const METRO_COLORS := [Color(0.0, 0.20, 0.58), Color(0.0, 0.64, 0.29), Color(0.94, 0.45, 0.0), Color(0.0, 0.63, 0.86),
	Color(0.59, 0.30, 0.75), Color(0.80, 0.48, 0.18), Color(0.42, 0.50, 0.0), Color(0.90, 0.12, 0.42), Color(0.74, 0.65, 0.40)]
# Bus classes: 간선 blue, 지선 green, 순환 yellow, 광역 red
const BUS_COLORS := [Color(0.18, 0.40, 0.86), Color(0.22, 0.66, 0.30), Color(0.95, 0.74, 0.08), Color(0.86, 0.18, 0.20)]
const BUS_CLASSES := ["간선", "지선", "순환", "광역"]

# Land tiles (1 km) bought as the city grows
const TILE: float = 1024.0
const TILES_N: int = 16
const TILE_LIMITS := [9, 11, 13, 15, 18, 22, 28, 36]   # max owned tiles per milestone
const TILE_BASE_COST: int = 40000

var roads := RoadNetwork.new()
var zones := ZoneGrid.new()
var buildings: Array[Dictionary] = []
var vehicles: Array[Dictionary] = []
var rng := RandomNumberGenerator.new()
var _maps_buf: PackedFloat32Array = PackedFloat32Array()
var maps_version: int = 0
var owned_tiles: Dictionary = {}     # Vector2i -> true
var metro_lines: Array = []          # {id, name, color, stations: [bid]}
var bus_lines: Array = []            # {id, name, color, stops: [Vector3], nodes, segs, length, ok}
var buses: Array[Dictionary] = []
var transit_version: int = 0
var _next_line_id: int = 1
var _cand_cache: Dictionary = {}
var _cand_version: int = -1
var _tick_count: int = 0
var _slice: int = 0
var news: Array[Dictionary] = []

var state := {}

var _next_b_id: int = 1
var _next_v_id: int = 1
var _day_acc: float = 0.0
var _tick_acc: float = 0.0
var _maps_dirty: bool = true
var _chatter_t: float = 12.0
var _shortage_t: float = 0.0
var _b_index: Dictionary = {}   # id -> building dict

func _init() -> void:
	rng.seed = 2026
	_maps_buf.resize(MAP_KEYS.size() * MAP_RES * MAP_RES)
	_reset_state()

func _reset_state() -> void:
	state = {
		"mode": "demo",
		"city_name": "Neo Metropolia",
		"day": 1,
		"time_hours": 9.0,
		"treasury": 70000,
		"tax_res": 0.09,
		"tax_com": 0.09,
		"tax_ind": 0.09,
		"tax_off": 0.09,
		"daily_income": 0,
		"income_res": 0,
		"income_com": 0,
		"income_ind": 0,
		"income_off": 0,
		"upkeep_import": 0,
		"fires": 0,
		"daily_upkeep": 0,
		"upkeep_roads": 0,
		"upkeep_services": 0,
		"daily_net": 0,
		"population": 0,
		"total_jobs": 0,
		"employed": 0,
		"workforce": 0,
		"unemployment": 0.0,
		"happiness": 0.80,
		"traffic_flow": 1.0,
		"power_prod": 0.0,
		"power_use": 0.0,
		"water_prod": 0.0,
		"water_use": 0.0,
		"demand_r": 0.70,
		"demand_c": 0.20,
		"demand_i": 0.30,
		"demand_o": 0.0,
		"goods_prod": 0.0,
		"goods_demand": 0.0,
		"goods_import": 0.0,
		"goods_export": 0.0,
		"goods_ratio": 1.0,
		"edu_unedu": 0.40,
		"edu_basic": 0.40,
		"edu_well": 0.15,
		"edu_high": 0.05,
		"avg_land_value": 0.0,
		"transit_share": 0.0,
		"transit_riders": 0,
		"income_transit": 0,
		"upkeep_transit": 0,
		"milestone": 0,
		"unlock_all": false,
		"pop_history": [] as Array[int],
		"money_history": [] as Array[int],
		"event_pos": Vector3(TerrainField.WORLD_CENTER, 24.0, TerrainField.WORLD_CENTER),
		"event_building_id": -1,
		"event_text": ""
	}

func _h(x: float, z: float) -> Vector3:
	return Vector3(x, TerrainField.sample_height(x, z) + 0.22, z)

func get_building(bid: int) -> Dictionary:
	return _b_index.get(bid, {})

func is_unlocked_ms(ms: int) -> bool:
	return state["unlock_all"] or state["milestone"] >= ms

func is_building_unlocked(btype: String) -> bool:
	return is_unlocked_ms(BUILDING_SPECS[btype].get("ms", 0))

func is_road_unlocked(rtype: int) -> bool:
	return is_unlocked_ms(ROAD_MS[rtype])

func is_zone_unlocked(zone: int) -> bool:
	return zone == 0 or is_unlocked_ms(ZONE_MS[zone])

func _clear_all() -> void:
	roads.clear()
	zones.clear()
	buildings.clear()
	_b_index.clear()
	vehicles.clear()
	news.clear()
	_next_b_id = 1
	_next_v_id = 1
	_day_acc = 0.0
	_tick_acc = 0.0
	_maps_dirty = true
	_cand_cache.clear()
	_cand_version = -1
	owned_tiles.clear()
	metro_lines.clear()
	bus_lines.clear()
	buses.clear()
	_next_line_id = 1
	transit_version += 1

# ---------------------------------------------------------------------------
# Scenario setup
# ---------------------------------------------------------------------------
func _highway_chain(points: Array) -> void:
	for i in range(points.size() - 1):
		var a: Vector3 = points[i]
		var b: Vector3 = points[i + 1]
		roads.add_segment(a, b, RoadNetwork.RoadType.SIX_LANE_HIGHWAY)

func _build_regional_highway() -> Array:
	var cx: float = TerrainField.WORLD_CENTER
	var cz: float = TerrainField.WORLD_CENTER
	var W: float = TerrainField.WORLD_SIZE
	var hw0 := _h(cx - 640.0, cz + 260.0)
	var hw1 := _h(cx - 170.0, cz + 250.0)
	var hw2 := _h(cx + 275.0, cz + 245.0)
	var hw3 := _h(cx + 720.0, cz + 275.0)
	# Inner trunk (unchanged geometry around downtown)
	roads.add_segment(hw0, hw1, RoadNetwork.RoadType.SIX_LANE_HIGHWAY, _h(cx - 400.0, cz + 270.0))
	roads.add_segment(hw1, hw2, RoadNetwork.RoadType.SIX_LANE_HIGHWAY)
	roads.add_segment(hw2, hw3, RoadNetwork.RoadType.SIX_LANE_HIGHWAY, _h(cx + 500.0, cz + 250.0))
	# West expressway to the map edge (outside connection)
	var west: Array = [hw0]
	for x in [cx - 1320.0, cx - 2300.0, cx - 3400.0, cx - 4600.0, cx - 5900.0, cx - 7100.0, 260.0]:
		west.append(_h(x, cz + 300.0 + sin(x * 0.0009) * 260.0))
	_highway_chain(west)
	# East expressway through the eastern valley
	var east: Array = [hw3]
	for x in [cx + 1320.0, cx + 2300.0, cx + 3300.0, cx + 4400.0, cx + 5600.0, cx + 6800.0, W - 260.0]:
		var rc := TerrainField.river_center_x(cz + 1900.0)
		var zt: float = cz + 1900.0 - (x - rc) * 0.30 + sin(x * 0.0017) * 180.0
		east.append(_h(x, minf(zt - 140.0, cz + 300.0 + (x - cx) * 0.25)))
	_highway_chain(east)
	# North expressway up the main river valley
	var north: Array = [hw0]
	for z in [cz - 920.0, cz - 2000.0, cz - 3200.0, cz - 4400.0, cz - 5600.0, cz - 6800.0, 260.0]:
		north.append(_h(TerrainField.river_center_x(z) - 640.0, z))
	_highway_chain(north)
	for p in [west[west.size() - 1], east[east.size() - 1], north[north.size() - 1]]:
		roads.get_or_create_node(p, 12.0, true)
	# Outside connection: maintained by the region, no city upkeep
	for seg in roads.segments.values():
		seg["regional"] = true
	return [hw0, hw1, hw2, hw3]

func new_city() -> void:
	rng.seed = Time.get_ticks_usec()
	_clear_all()
	_reset_state()
	state["mode"] = "new"
	state["city_name"] = "새 도시"
	state["treasury"] = START_MONEY
	state["time_hours"] = 8.0
	var hw := _build_regional_highway()
	var cx: float = TerrainField.WORLD_CENTER
	var cz: float = TerrainField.WORLD_CENTER
	_own_square(tile_of(_h(cx - 300.0, cz + 200.0)), 1)
	# Short starter access road off the highway interchange
	var a := _h(cx - 170.0, cz + 250.0)
	var b := _h(cx - 175.0, cz + 140.0)
	roads.add_segment(a, b, RoadNetwork.RoadType.TWO_LANE)
	_rebuild_all_zones()
	_spawn_initial_vehicles(10)
	_recompute_maps()
	run_tick(0.0)
	push_news("새 도시에 오신 것을 환영합니다! 도로를 깔고 구역을 지정해 보세요.", Vector3(cx - 175.0, 24.0, cz + 190.0), -1, "info")
	world_changed.emit()

func reset_and_build_demo() -> void:
	rng.seed = 2026
	_clear_all()
	_reset_state()
	state["mode"] = "demo"
	state["treasury"] = 245000
	state["day"] = 120
	state["time_hours"] = 10.5
	state["unlock_all"] = true

	var cx: float = TerrainField.WORLD_CENTER
	var cz: float = TerrainField.WORLD_CENTER
	_own_square(tile_of(_h(cx - 300.0, cz + 200.0)), 2)
	var hw := _build_regional_highway()
	var hw0: Vector3 = hw[0]
	var hw1: Vector3 = hw[1]
	var hw2: Vector3 = hw[2]
	roads.add_segment(hw0, _h(cx - 680.0, cz + 920.0), RoadNetwork.RoadType.FOUR_LANE, _h(cx - 670.0, cz + 590.0))

	var w_n := _h(cx - 170.0, cz + 130.0)
	var w_m := _h(cx - 155.0, cz - 20.0)
	var w_s := _h(cx - 195.0, cz - 175.0)
	var w_o1 := _h(cx - 310.0, cz + 115.0)
	var w_o2 := _h(cx - 305.0, cz - 25.0)
	var w_o3 := _h(cx - 325.0, cz - 165.0)
	roads.add_segment(hw1, w_n, RoadNetwork.RoadType.FOUR_LANE)
	roads.add_segment(w_n, w_m, RoadNetwork.RoadType.FOUR_LANE, _h(cx - 142.0, cz + 55.0))
	roads.add_segment(w_m, w_s, RoadNetwork.RoadType.FOUR_LANE, _h(cx - 158.0, cz - 98.0))
	roads.add_segment(w_o1, w_n, RoadNetwork.RoadType.TWO_LANE)
	roads.add_segment(w_o2, w_m, RoadNetwork.RoadType.FOUR_LANE)
	roads.add_segment(w_o3, w_s, RoadNetwork.RoadType.TWO_LANE)
	roads.add_segment(w_o1, w_o2, RoadNetwork.RoadType.TWO_LANE, _h(cx - 325.0, cz + 45.0))
	roads.add_segment(w_o2, w_o3, RoadNetwork.RoadType.TWO_LANE, _h(cx - 332.0, cz - 95.0))
	# West outer residential grid
	var g1 := _h(cx - 450.0, cz + 105.0)
	var g2 := _h(cx - 445.0, cz - 30.0)
	var g3 := _h(cx - 460.0, cz - 160.0)
	roads.add_segment(w_o1, g1, RoadNetwork.RoadType.TWO_LANE)
	roads.add_segment(w_o2, g2, RoadNetwork.RoadType.TWO_LANE)
	roads.add_segment(w_o3, g3, RoadNetwork.RoadType.TWO_LANE)
	roads.add_segment(g1, g2, RoadNetwork.RoadType.TWO_LANE)
	roads.add_segment(g2, g3, RoadNetwork.RoadType.TWO_LANE)

	var e_n := _h(cx + 260.0, cz + 125.0)
	var e_m := _h(cx + 235.0, cz - 25.0)
	var e_s := _h(cx + 215.0, cz - 175.0)
	var e_o1 := _h(cx + 390.0, cz + 110.0)
	var e_o2 := _h(cx + 375.0, cz - 30.0)
	var e_o3 := _h(cx + 355.0, cz - 165.0)
	roads.add_segment(hw2, e_n, RoadNetwork.RoadType.FOUR_LANE)
	roads.add_segment(e_n, e_m, RoadNetwork.RoadType.FOUR_LANE, _h(cx + 238.0, cz + 50.0))
	roads.add_segment(e_m, e_s, RoadNetwork.RoadType.FOUR_LANE, _h(cx + 218.0, cz - 100.0))
	roads.add_segment(e_n, e_o1, RoadNetwork.RoadType.TWO_LANE)
	roads.add_segment(e_m, e_o2, RoadNetwork.RoadType.FOUR_LANE)
	roads.add_segment(e_s, e_o3, RoadNetwork.RoadType.TWO_LANE)
	roads.add_segment(e_o1, e_o2, RoadNetwork.RoadType.TWO_LANE, _h(cx + 402.0, cz + 40.0))
	roads.add_segment(e_o2, e_o3, RoadNetwork.RoadType.TWO_LANE, _h(cx + 382.0, cz - 98.0))
	var f1 := _h(cx + 520.0, cz + 100.0)
	var f2 := _h(cx + 510.0, cz - 35.0)
	roads.add_segment(e_o1, f1, RoadNetwork.RoadType.TWO_LANE)
	roads.add_segment(e_o2, f2, RoadNetwork.RoadType.TWO_LANE)
	roads.add_segment(f1, f2, RoadNetwork.RoadType.TWO_LANE)

	roads.add_segment(w_m, e_m, RoadNetwork.RoadType.FOUR_LANE)
	roads.add_segment(w_s, e_s, RoadNetwork.RoadType.FOUR_LANE)

	# Riverside urban expressway (강변 도시고속화도로) along the west bank, joining the highway interchange
	var rx := func(z: float) -> Vector3:
		return _h(TerrainField.river_center_x(z) - TerrainField.river_half_width(z) - 24.0, z)
	var prev_rx: Vector3 = rx.call(cz - 760.0)
	for zz in [cz - 560.0, cz - 380.0, cz - 230.0, cz - 90.0, cz + 50.0]:
		var p: Vector3 = rx.call(zz)
		roads.add_segment(prev_rx, p, RoadNetwork.RoadType.EXPRESSWAY)
		prev_rx = p
	roads.add_segment(prev_rx, hw1, RoadNetwork.RoadType.EXPRESSWAY, _h(prev_rx.x - 40.0, cz + 190.0))
	# Avenue north to the central hill, a bored tunnel through it and the road beyond
	var t_s := _h(cx + 420.0, cz - 900.0)
	var t_n := _h(cx + 420.0, cz - 1800.0)
	roads.add_segment(e_s, t_s, RoadNetwork.RoadType.FOUR_LANE, _h(cx + 380.0, cz - 520.0))
	roads.add_segment(t_s, t_n, RoadNetwork.RoadType.FOUR_LANE, null, 12.0, RoadNetwork.Elev.TUNNEL)
	roads.add_segment(t_n, _h(cx + 440.0, cz - 2150.0), RoadNetwork.RoadType.FOUR_LANE)
	# Short viaduct carrying the east avenue over the industrial rail-yard approach
	roads.add_segment(_h(cx - 480.0, cz - 290.0), _h(cx - 760.0, cz - 300.0), RoadNetwork.RoadType.FOUR_LANE, null, 12.0, RoadNetwork.Elev.ELEVATED)
	roads.add_segment(_h(cx - 760.0, cz - 300.0), _h(cx - 1000.0, cz - 250.0), RoadNetwork.RoadType.FOUR_LANE, null, 12.0, RoadNetwork.Elev.ELEVATED)

	var i1 := _h(cx - 350.0, cz - 275.0)
	var i2 := _h(cx - 215.0, cz - 285.0)
	var i3 := _h(cx - 480.0, cz - 290.0)
	roads.add_segment(w_o3, i1, RoadNetwork.RoadType.TWO_LANE)
	roads.add_segment(w_s, i2, RoadNetwork.RoadType.TWO_LANE)
	roads.add_segment(i1, i2, RoadNetwork.RoadType.TWO_LANE)
	roads.add_segment(g3, i3, RoadNetwork.RoadType.TWO_LANE)
	roads.add_segment(i3, i1, RoadNetwork.RoadType.TWO_LANE)

	_rebuild_all_zones()

	# Civic services & utilities (snapped to roads)
	for item in [
		["landmark", cx - 225.0, cz + 40.0], ["university", cx + 300.0, cz + 50.0], ["hospital", cx - 235.0, cz - 80.0],
		["fire", cx - 250.0, cz - 135.0], ["police", cx + 290.0, cz - 95.0], ["school", cx + 300.0, cz - 135.0],
		["park", cx - 228.0, cz - 20.0], ["park", cx + 300.0, cz - 20.0], ["solar", cx - 420.0, cz - 230.0], ["solar", cx - 520.0, cz - 250.0], ["solar", cx + 560.0, cz + 120.0],
		["school", cx - 390.0, cz + 40.0], ["park", cx - 395.0, cz - 95.0],
		["water", cx - 60.0, cz + 150.0], ["water", cx + 120.0, cz + 160.0], ["water", cx - 20.0, cz - 320.0], ["water", cx + 230.0, cz + 480.0], ["solar", cx + 620.0, cz + 160.0]
	]:
		var ev := evaluate_placement(item[0], _h(item[1], item[2]), 0.0)
		var tries := 0
		var jr := RandomNumberGenerator.new()
		jr.seed = int(item[1]) * 31 + int(item[2])
		while not ev["valid"] and tries < 40:
			tries += 1
			ev = evaluate_placement(item[0], _h(item[1] + jr.randf_range(-90.0, 90.0), item[2] + jr.randf_range(-90.0, 90.0)), 0.0)
		if ev["valid"] or item[0] != "water":
			_place_building_at(item[0], ev["pos"], ev["yaw"], 1, true)
	for wp in [[cx - 380.0, cz + 190.0], [cx - 330.0, cz + 205.0], [cx + 430.0, cz + 165.0], [cx + 480.0, cz + 180.0], [cx - 280.0, cz + 200.0]]:
		_place_building_at("wind", _h(wp[0], wp[1]), 0.5, 1, true)
	_build_demo_transit_and_housing(cx, cz)

	# Paint district zoning
	var side_zone: Dictionary = {}
	for c in zones.cells.values():
		var p: Vector3 = c["pos"]
		if Vector2(p.x - cx, p.z - cz).length() > 620.0:
			continue
		var key := "%d:%d" % [c["seg_id"], c["side"]]
		if not side_zone.has(key):
			var z := ZoneGrid.Zone.RES_LOW
			var r := rng.randf()
			if p.z < cz - 215.0 and p.x < cx - 100.0:
				z = ZoneGrid.Zone.IND
			elif p.x < cx - 60.0 and p.x > cx - 345.0:
				z = ZoneGrid.Zone.OFFICE if r < 0.38 else (ZoneGrid.Zone.COM_HIGH if r < 0.74 else ZoneGrid.Zone.RES_HIGH)
			elif p.x < cx - 345.0:
				z = ZoneGrid.Zone.RES_LOW if r < 0.4 else (ZoneGrid.Zone.RES_MID if r < 0.72 else ZoneGrid.Zone.COM_LOW)
			elif p.x < cx + 330.0:
				z = ZoneGrid.Zone.RES_HIGH if r < 0.36 else (ZoneGrid.Zone.MIXED if r < 0.58 else (ZoneGrid.Zone.COM_HIGH if r < 0.82 else ZoneGrid.Zone.COM_LOW))
			else:
				z = ZoneGrid.Zone.RES_LOW if r < 0.45 else (ZoneGrid.Zone.RES_MID if r < 0.78 else ZoneGrid.Zone.COM_LOW)
			side_zone[key] = z
		c["zone"] = side_zone[key]

	_recompute_maps()
	_revalidate_bus_lines()
	# Instantly grow the existing districts
	for _pass in range(3):
		_grow_all_instant()
	for b in buildings:
		b["fill"] = 1.0
		b["far_mult"] = 1.0 + 0.3 * minf(sample_map("metro", b["pos"]), 1.0)
		var lv := sample_map("lv", b["pos"])
		b["level"] = clampi(_target_level(b, lv) - rng.randi_range(0, 1), 1, BUILDING_SPECS[b["type"]].get("max_lvl", 1))
		_apply_level_stats(b)
	_recompute_maps()
	run_tick(0.0)
	_update_milestones(true)
	_spawn_initial_vehicles(90)
	push_news("#%s 도심이 활기를 띠고 있습니다. 클릭하면 랜드마크로 이동합니다." % state["city_name"], buildings[0]["pos"] if buildings.size() > 0 else Vector3(cx, 24, cz), buildings[0]["id"] if buildings.size() > 0 else -1, "info")
	world_changed.emit()

# Demo showcase: an apartment complex, subway line 1 through downtown and two bus routes
func _build_demo_transit_and_housing(cx: float, cz: float) -> void:
	var r2 := RandomNumberGenerator.new()
	r2.seed = 99
	var placed := 0
	for spot in [[cx - 530.0, cz - 30.0, "M"], [cx + 575.0, cz + 30.0, "S"]]:
		for k in range(60):
			var p := _h(spot[0] + r2.randf_range(-25.0, 25.0), spot[1] + r2.randf_range(-70.0, 70.0))
			if place_complex(spot[2], p, r2.randf_range(0.0, TAU)):
				var b: Dictionary = buildings[buildings.size() - 1]
				b["status"] = "active"
				b["fill"] = 1.0
				b["level"] = 2
				_apply_level_stats(b)
				placed += 1
				break
	var lid := metro_begin_line()
	for q in [[cx - 470.0, cz + 20.0], [cx - 250.0, cz - 120.0], [cx + 280.0, cz + 10.0], [cx + 560.0, cz - 60.0]]:
		for k in range(30):
			if metro_extend(lid, _h(q[0] + r2.randf_range(-70.0, 70.0), q[1] + r2.randf_range(-70.0, 70.0)), 0.0):
				break
	metro_finish_line(lid)
	for route in [[[cx - 170.0, cz + 120.0], [cx - 160.0, cz - 100.0], [cx - 320.0, cz - 120.0], [cx - 450.0, cz + 30.0]],
			[[cx + 255.0, cz + 100.0], [cx + 225.0, cz - 120.0], [cx + 370.0, cz - 100.0], [cx + 400.0, cz + 60.0]]]:
		var bl := bus_begin_line()
		for q in route:
			bus_add_stop(bl, _h(q[0], q[1]))
		var l := find_line(bus_lines, bl)
		l["open"] = false
		if (l["stops"] as Array).size() < 2:
			bus_lines.erase(l)
	print("DEMO complexes=%d metro_stations=%d bus_lines=%d" % [placed, (metro_lines[0]["stations"] as Array).size() if metro_lines.size() > 0 else 0, bus_lines.size()])
	state["treasury"] = 245000

func _rebuild_all_zones() -> void:
	zones.clear()
	for seg in roads.segments.values():
		zones.generate_for_segment(roads, seg)

# ---------------------------------------------------------------------------
# Roads
# ---------------------------------------------------------------------------
func road_cost(start_pos: Vector3, end_pos: Vector3, road_type: int, curve_mid = null, elev: int = 0) -> int:
	return roads.preview_cost(start_pos, end_pos, road_type, curve_mid, elev)

func build_road(start_pos: Vector3, end_pos: Vector3, road_type: int, curve_mid = null, elev: int = 0) -> Dictionary:
	if not is_road_unlocked(road_type):
		notify.emit("이 도로는 아직 잠겨 있습니다", "error")
		return {}
	if not _curve_owned(start_pos, end_pos, curve_mid):
		notify.emit("소유하지 않은 토지입니다. 지도에서 토지를 매입하세요", "error")
		return {}
	var cost := road_cost(start_pos, end_pos, road_type, curve_mid, elev)
	if state["treasury"] < cost:
		notify.emit("자금이 부족합니다 (₩%d 필요)" % cost, "error")
		return {}
	var res := roads.build_road(start_pos, end_pos, road_type, curve_mid, elev)
	if res["created"].is_empty():
		return {}
	state["treasury"] -= cost
	_after_road_change(res["created"], res["removed"])
	return res

func upgrade_cost(seg: Dictionary, road_type: int) -> int:
	return int(seg["length"] / 10.0 * RoadNetwork.ROAD_SPECS[road_type]["cost_10m"] * 0.6 * float(RoadNetwork.ELEV_COST_MUL[int(seg.get("elev", 0))]))

func upgrade_road(seg_id: int, road_type: int) -> bool:
	if not roads.segments.has(seg_id):
		return false
	var seg: Dictionary = roads.segments[seg_id]
	if seg["type"] == road_type:
		return false
	var cost := upgrade_cost(seg, road_type)
	if state["treasury"] < cost:
		notify.emit("자금이 부족합니다 (₩%d 필요)" % cost, "error")
		return false
	state["treasury"] -= cost
	seg["type"] = road_type
	_after_road_change([seg_id], [seg_id])
	return true

func bulldoze_road(seg_id: int) -> bool:
	if not roads.segments.has(seg_id):
		return false
	var seg: Dictionary = roads.segments[seg_id]
	state["treasury"] += int(seg["length"] / 10.0 * RoadNetwork.ROAD_SPECS[seg["type"]]["cost_10m"] * 0.25 * float(RoadNetwork.ELEV_COST_MUL[int(seg.get("elev", 0))]))
	var saved := zones.remove_segment_cells([seg_id])
	roads.remove_segment(seg_id)
	_evict_from_saved(saved)
	_fix_vehicles()
	_revalidate_bus_lines()
	_maps_dirty = true
	run_tick(0.0)
	roads_changed.emit()
	zones_changed.emit()
	return true

func _after_road_change(created: Array, removed: Array) -> void:
	var saved := zones.remove_segment_cells(removed)
	for sid in created:
		if zones.seg_cells.has(sid):
			saved.append_array(zones.remove_segment_cells([sid]))
	var invalid := zones.invalidate_near_segments(roads, created)
	for sid in created:
		zones.generate_for_segment(roads, roads.segments[sid])
	zones.restore_zones(saved)
	zones.restore_zones(invalid)
	# Buildings in the path of a new road are demolished; others re-claim their cells
	var to_remove: Array[int] = []
	for b in buildings:
		for sid in created:
			if _building_hits_road(b, roads.segments[sid]):
				to_remove.append(b["id"])
				break
	for bid in to_remove:
		_remove_building(bid, false)
	_reclaim_near(saved)
	_reclaim_near(invalid)
	_fix_vehicles()
	_revalidate_bus_lines()
	_maps_dirty = true
	run_tick(0.0)
	roads_changed.emit()
	zones_changed.emit()

func _reclaim_near(saved: Array) -> void:
	var done: Dictionary = {}
	for s in saved:
		var bid: int = s["bid"]
		if bid > 0 and not done.has(bid) and _b_index.has(bid):
			done[bid] = true
			var b: Dictionary = _b_index[bid]
			b["cells"] = zones.claim_rect(bid, b["pos"], b["yaw"], b["w"], b["d"])

func _evict_from_saved(saved: Array) -> void:
	# Zoned buildings that lost their road-side cells are removed (no road access)
	var lost: Dictionary = {}
	for s in saved:
		if s["bid"] > 0:
			lost[s["bid"]] = true
	for bid in lost.keys():
		if _b_index.has(bid) and _b_index[bid]["zoned"]:
			_remove_building(bid, false)
		elif _b_index.has(bid):
			var b: Dictionary = _b_index[bid]
			b["cells"] = zones.claim_rect(bid, b["pos"], b["yaw"], b["w"], b["d"])

func _building_hits_road(b: Dictionary, seg: Dictionary) -> bool:
	var hw: float = RoadNetwork.half_total_width(seg["type"]) - 0.5
	var bp: Vector3 = b["pos"]
	var bb: Rect2 = seg["aabb"]
	var rr: float = Vector2(b["w"], b["d"]).length() * 0.5 + hw
	if not bb.grow(rr).has_point(Vector2(bp.x, bp.z)):
		return false
	if seg["is_bridge"] or int(seg.get("elev", 0)) < 0:
		return false
	var cs := cos(-float(b["yaw"]))
	var sn := sin(-float(b["yaw"]))
	var poly: PackedVector3Array = seg["poly"]
	for i in range(poly.size() * 2 - 1):
		var p: Vector3 = poly[i / 2] if i % 2 == 0 else poly[i / 2].lerp(poly[i / 2 + 1], 0.5)
		var dx := p.x - bp.x
		var dz := p.z - bp.z
		var lx := dx * cs + dz * sn
		var lz := -dx * sn + dz * cs
		if absf(lx) < float(b["w"]) * 0.5 + hw and absf(lz) < float(b["d"]) * 0.5 + hw:
			return true
	return false

# ---------------------------------------------------------------------------
# Zoning
# ---------------------------------------------------------------------------
func paint_zone(pos: Vector3, radius: float, zone: int) -> void:
	if not is_zone_unlocked(zone) or not is_owned(pos):
		return
	var evicted := zones.paint(pos, radius, zone)
	for bid in evicted:
		if _b_index.has(bid) and _b_index[bid]["zoned"]:
			_remove_building(bid, true)
	zones_changed.emit()

func fill_zone(pos: Vector3, zone: int) -> void:
	if not is_zone_unlocked(zone) or not is_owned(pos):
		return
	var evicted := zones.fill_block(pos, zone)
	for bid in evicted:
		if _b_index.has(bid) and _b_index[bid]["zoned"]:
			_remove_building(bid, true)
	zones_changed.emit()

# ---------------------------------------------------------------------------
# Buildings
# ---------------------------------------------------------------------------
func _make_building(btype: String, pos: Vector3, yaw: float, level: int) -> Dictionary:
	var spec: Dictionary = BUILDING_SPECS[btype]
	var b := {
		"id": _next_b_id,
		"type": btype,
		"pos": Vector3(pos.x, TerrainField.sample_height(pos.x, pos.z), pos.z),
		"yaw": yaw,
		"level": clampi(level, 1, 5),
		"historical": false,
		"style": rng.randi_range(0, 11),
		"w": spec["w"],
		"d": spec["d"],
		"h": spec["base_h"],
		"hmul": rng.randf_range(0.82, 1.28),
		"area_mul": 1.0,
		"cap_res": 0,
		"cap_jobs": 0,
		"residents": 0,
		"jobs": 0,
		"fill": 0.0,
		"zoned": false,
		"cells": [] as Array[int],
		"status": "active",
		"build_t": 0.0,
		"problem_t": 0.0,
		"abandon_t": 0.0,
		"burn_t": 0.0,
		"lvl_progress": 0.0,
		"land_value": 0.0,
		"happy": 0.8,
		"problems": [] as Array[String],
		"has_power": true,
		"has_water": true,
		"has_goods": true,
		"name": "",
		"far_mult": 1.0
	}
	_next_b_id += 1
	return b

const FLOOR_H: float = 3.1

# Height allowed by the zone's FAR (용적률) for this building's effective coverage, incl. 역세권 bonus
static func far_height_cap(btype: String, far_mult: float) -> float:
	var spec: Dictionary = BUILDING_SPECS[btype]
	if not spec.has("far"):
		return INF
	return float(spec["far"]) / 100.0 / float(spec["cov"]) * FLOOR_H * far_mult + float(spec.get("h_extra", 0.0))

# Effective FAR in use (%), for the inspector
static func far_used(b: Dictionary) -> float:
	var spec: Dictionary = BUILDING_SPECS[b["type"]]
	if not spec.has("far"):
		return 0.0
	var floors := maxf(1.0, (float(b["h"]) - float(spec.get("h_extra", 0.0))) / FLOOR_H)
	return floors * float(spec["cov"]) * 100.0

func _apply_level_stats(b: Dictionary) -> void:
	var spec: Dictionary = BUILDING_SPECS[b["type"]]
	var lvl: int = b["level"]
	var hm: float = b["hmul"] if b["zoned"] else 1.0
	var h_lvl: float = (spec["base_h"] + float(lvl - 1) * spec["step_h"]) * hm
	var fm: float = float(b.get("far_mult", 1.0))
	var h_cap := far_height_cap(b["type"], fm)
	# Floor area beyond the FAR limit is not allowed: capped buildings hold proportionally fewer people
	var cap_mul := 1.0
	if h_lvl > h_cap:
		cap_mul = h_cap / h_lvl
	b["h"] = minf(h_lvl, h_cap)
	cap_mul *= 1.0 + (fm - 1.0) * 0.5
	var am: float = b["area_mul"]
	var rlv := 0.5
	var jlv := 0.45
	if spec.get("complex", false):
		rlv = 0.12   # complexes keep their unit count; levels reflect upkeep & prestige
		jlv = 0.2
	b["cap_res"] = int(spec["res"] * am * (1.0 + float(lvl - 1) * rlv) * (0.6 + 0.4 * hm) * cap_mul)
	b["cap_jobs"] = int(spec["jobs"] * am * (1.0 + float(lvl - 1) * jlv) * (0.6 + 0.4 * hm) * cap_mul)

func _register(b: Dictionary) -> void:
	buildings.append(b)
	_b_index[b["id"]] = b
	_maps_dirty = true

func _place_building_at(btype: String, pos: Vector3, yaw: float, level: int, free: bool) -> Dictionary:
	var spec: Dictionary = BUILDING_SPECS[btype]
	if not free:
		if state["treasury"] < spec["cost"]:
			return {}
		state["treasury"] -= spec["cost"]
	var b := _make_building(btype, pos, yaw, level)
	_apply_level_stats(b)
	b["fill"] = 1.0
	_register(b)
	b["cells"] = zones.claim_rect(b["id"], b["pos"], yaw, b["w"] + 2.0, b["d"] + 2.0)
	return b

# Snap & validity evaluation for ploppable (service) buildings — drives the ghost preview
func evaluate_placement(btype: String, cursor: Vector3, user_yaw: float, w_over: float = 0.0, d_over: float = 0.0) -> Dictionary:
	var spec: Dictionary = BUILDING_SPECS[btype]
	var w: float = spec["w"] if w_over <= 0.0 else w_over
	var d: float = spec["d"] if d_over <= 0.0 else d_over
	var big: bool = spec.get("complex", false)
	var pos := cursor
	var yaw := user_yaw
	var snapped := false
	var on := roads.nearest_on_segments(cursor, d * 0.5 + 40.0 if big else 46.0)
	if not on.is_empty() and btype != "wind":
		var seg: Dictionary = roads.segments[on["seg_id"]]
		if RoadNetwork.ROAD_SPECS[seg["type"]]["zoning"] and not seg["is_bridge"] and int(seg.get("elev", 0)) == 0:
			var rp: Vector3 = on["pos"]
			var right := roads.sample_right(seg, on["t"])
			var side := 1.0 if (cursor - rp).dot(right) >= 0.0 else -1.0
			var hw := RoadNetwork.half_total_width(seg["type"])
			pos = rp + right * side * (hw + d * 0.5 + 1.6)
			var front := -right * side
			yaw = atan2(front.x, front.z)
			snapped = true
	pos.y = TerrainField.sample_height(pos.x, pos.z)
	var res := {"pos": pos, "yaw": yaw, "valid": true, "reason": "", "snapped": snapped, "w": w, "d": d, "cost": spec["cost"]}
	if not is_building_unlocked(btype):
		res["valid"] = false
		res["reason"] = "인구 %s명 달성 시 해금" % MILESTONES[spec.get("ms", 0)]["pop"]
		return res
	if state["treasury"] < spec["cost"]:
		res["valid"] = false
		res["reason"] = "자금 부족"
		return res
	if big and not snapped:
		res["valid"] = false
		res["reason"] = "단지는 도로(2·4차선)에 접해야 합니다"
		return res
	var pts := _rect_points(pos, yaw, w, d, 5 if big else 3)
	for p in pts:
		if not is_owned(p):
			res["valid"] = false; res["reason"] = "소유하지 않은 토지입니다"; return res
	var hmin := INF
	var hmax := -INF
	for p in pts:
		var gy := TerrainField.sample_height(p.x, p.z)
		hmin = minf(hmin, gy); hmax = maxf(hmax, gy)
		if gy < TerrainField.WATER_LEVEL + 0.4:
			res["valid"] = false; res["reason"] = "물 위에는 지을 수 없습니다"; return res
		var on2 := roads.nearest_on_segments(p, 14.0)
		if not on2.is_empty():
			var sg: Dictionary = roads.segments[on2["seg_id"]]
			if on2["dist"] < RoadNetwork.half_total_width(sg["type"]) - 0.3 and not sg["is_bridge"] and int(sg.get("elev", 0)) >= 0:
				res["valid"] = false; res["reason"] = "도로와 겹칩니다"; return res
	if hmax - hmin > (18.0 if big else 9.0):
		res["valid"] = false; res["reason"] = "경사가 너무 급합니다"; return res
	for b in buildings:
		var bp: Vector3 = b["pos"]
		var rr: float = (Vector2(w, d).length() + Vector2(b["w"], b["d"]).length()) * 0.5
		if Vector2(bp.x - pos.x, bp.z - pos.z).length() > rr:
			continue
		if _rects_overlap(pos, yaw, w, d, bp, b["yaw"], b["w"], b["d"], 5 if big else 3):
			res["valid"] = false; res["reason"] = "다른 건물과 겹칩니다"; return res
	if btype == "water":
		var near_water := false
		for k in range(16):
			var ang := TAU * float(k) / 16.0
			for rdist in [25.0, 45.0, 70.0]:
				if TerrainField.is_water(pos.x + cos(ang) * rdist, pos.z + sin(ang) * rdist):
					near_water = true
		if not near_water:
			res["valid"] = false; res["reason"] = "강·호숫가 근처에 지어야 합니다"; return res
	return res

func place_service(btype: String, cursor: Vector3, user_yaw: float) -> bool:
	var ev := evaluate_placement(btype, cursor, user_yaw)
	if not ev["valid"]:
		notify.emit(ev["reason"], "error")
		return false
	var b := _place_building_at(btype, ev["pos"], ev["yaw"], 1, false)
	if b.is_empty():
		return false
	run_tick(0.0)
	building_added.emit(b)
	zones_changed.emit()
	return true

# ---------------------------------------------------------------------------
# Apartment complexes (아파트 단지)
# ---------------------------------------------------------------------------
func evaluate_complex(size: String, cursor: Vector3, user_yaw: float) -> Dictionary:
	var cs: Dictionary = COMPLEX_SIZES[size]
	var ev := evaluate_placement("apt_complex", cursor, user_yaw, cs["w"], cs["d"])
	if ev["valid"] and not is_zone_unlocked(ZoneGrid.Zone.RES_HIGH):
		ev["valid"] = false
		ev["reason"] = "인구 %s명 달성 시 해금" % MILESTONES[ZONE_MS[ZoneGrid.Zone.RES_HIGH]]["pop"]
	return ev

func place_complex(size: String, cursor: Vector3, user_yaw: float) -> bool:
	var ev := evaluate_complex(size, cursor, user_yaw)
	if not ev["valid"]:
		notify.emit(ev["reason"], "error")
		return false
	var cs: Dictionary = COMPLEX_SIZES[size]
	var b := _make_building("apt_complex", ev["pos"], ev["yaw"], 1)
	b["zoned"] = true
	b["w"] = cs["w"]
	b["d"] = cs["d"]
	b["area_mul"] = cs["mul"]
	b["hmul"] = 1.0
	b["status"] = "planned"
	b["fill"] = 0.0
	b["name"] = "%s %d단지" % [COMPLEX_NAMES[rng.randi_range(0, COMPLEX_NAMES.size() - 1)], rng.randi_range(1, 9)]
	_apply_level_stats(b)
	_register(b)
	b["cells"] = zones.claim_rect(b["id"], b["pos"], b["yaw"], b["w"], b["d"])
	push_news("%s(%s) 사업 계획이 승인되었습니다. 주거 수요가 생기면 착공합니다." % [b["name"], cs["name"]], b["pos"], b["id"], "info")
	building_added.emit(b)
	zones_changed.emit()
	return true

static func _rect_points(pos: Vector3, yaw: float, w: float, d: float, n: int = 3) -> Array[Vector3]:
	var out: Array[Vector3] = []
	var bx := Vector3(cos(yaw), 0, -sin(yaw))
	var bz := Vector3(sin(yaw), 0, cos(yaw))
	for i in range(n):
		for j in range(n):
			var sx := float(i) / float(n - 1) - 0.5
			var sz := float(j) / float(n - 1) - 0.5
			out.append(pos + bx * (w * sx) + bz * (d * sz))
	return out

static func _in_rect(p: Vector3, pos: Vector3, yaw: float, w: float, d: float) -> bool:
	var dx := p.x - pos.x
	var dz := p.z - pos.z
	var cs := cos(-yaw)
	var sn := sin(-yaw)
	var lx := dx * cs + dz * sn
	var lz := -dx * sn + dz * cs
	return absf(lx) < w * 0.5 and absf(lz) < d * 0.5

static func _rects_overlap(pa: Vector3, ya: float, wa: float, da: float, pb: Vector3, yb: float, wb: float, db: float, n: int = 3) -> bool:
	for p in _rect_points(pa, ya, wa * 0.96, da * 0.96, n):
		if _in_rect(p, pb, yb, wb, db):
			return true
	for p in _rect_points(pb, yb, wb * 0.96, db * 0.96, n):
		if _in_rect(p, pa, ya, wa, da):
			return true
	return false

func find_building_at(pos: Vector3, radius: float = 4.0) -> Dictionary:
	var best: Dictionary = {}
	var best_d := INF
	for b in buildings:
		var bp: Vector3 = b["pos"]
		var d := Vector2(bp.x - pos.x, bp.z - pos.z).length()
		if d > 40.0:
			continue
		if _in_rect(pos, bp, b["yaw"], float(b["w"]) + radius, float(b["d"]) + radius) and d < best_d:
			best_d = d
			best = b
	return best

func bulldoze_at(pos: Vector3) -> bool:
	var target := find_building_at(pos, 1.0)
	if not target.is_empty():
		return bulldoze_by_id(target["id"])
	var on := roads.nearest_on_segments(pos, 12.0)
	if not on.is_empty():
		var seg: Dictionary = roads.segments[on["seg_id"]]
		if on["dist"] < RoadNetwork.half_total_width(seg["type"]) + 1.0:
			return bulldoze_road(on["seg_id"])
	return false

func bulldoze_by_id(bid: int) -> bool:
	if not _b_index.has(bid):
		return false
	var b: Dictionary = _b_index[bid]
	if b["historical"]:
		notify.emit("역사 건물로 보호 중입니다", "error")
		return false
	_remove_building(bid, true)
	run_tick(0.0)
	return true

func _remove_building(bid: int, free_cells: bool) -> void:
	if not _b_index.has(bid):
		return
	var b: Dictionary = _b_index[bid]
	buildings.erase(b)
	_b_index.erase(bid)
	for cid in b["cells"]:
		if zones.cells.has(cid) and zones.cells[cid]["bid"] == bid:
			zones.cells[cid]["bid"] = -1
	zones.version += 1
	_maps_dirty = true
	if b["type"] == "metro_station":
		_metro_station_removed(bid)
	building_removed.emit(bid)

# ---------------------------------------------------------------------------
# Growth
# ---------------------------------------------------------------------------
func _zone_candidates() -> Dictionary:
	if _cand_version == zones.version:
		return _cand_cache
	var by_zone: Dictionary = {}
	for c in zones.cells.values():
		if c["row"] != 0 or c["bid"] > 0 or c["zone"] == ZoneGrid.Zone.NONE:
			continue
		if not by_zone.has(c["zone"]):
			by_zone[c["zone"]] = []
		by_zone[c["zone"]].append(c)
	_cand_cache = by_zone
	_cand_version = zones.version
	return by_zone

func _try_grow(zone: int, cands: Array, instant: bool) -> Dictionary:
	var info: Dictionary = ZoneGrid.ZONE_INFO[zone]
	var fws: Array = info["fw"]
	var fds: Array = info["fd"]
	var tries := mini(cands.size(), 8)
	for _k in range(tries):
		var idx := rng.randi_range(0, cands.size() - 1)
		var c: Dictionary = cands[idx]
		if c["bid"] > 0:
			cands.remove_at(idx)
			continue
		for vi in range(fws.size()):
			var fw: int = fws[vi]
			var fd: int = fds[vi]
			var fp := zones.footprint_from(c, fw, fd)
			if fp.is_empty():
				# try smaller depth
				fp = zones.footprint_from(c, fw, maxi(2, fd - 1)) if fd > 2 else []
				if not fp.is_empty():
					fd = maxi(2, fd - 1)
			if fp.is_empty():
				continue
			cands.remove_at(idx)
			return _spawn_zoned(zone, fp, fw, fd, instant)
		# Narrow 1-cell-wide row houses / corner shops fill leftover frontage
		if zone == ZoneGrid.Zone.RES_LOW or zone == ZoneGrid.Zone.COM_LOW:
			var nfp := zones.footprint_from(c, 1, 2)
			if not nfp.is_empty():
				cands.remove_at(idx)
				return _spawn_zoned(zone, nfp, 1, 2, instant)
		cands.remove_at(idx)
	return {}

func _spawn_zoned(zone: int, fp: Array, fw: int, fd: int, instant: bool) -> Dictionary:
	var btype: String = ZoneGrid.ZONE_INFO[zone]["btype"]
	var center := Vector3.ZERO
	for c in fp:
		center += c["pos"]
	center /= float(fp.size())
	var first: Dictionary = fp[0]
	var b := _make_building(btype, center, first["yaw"], 1)
	b["zoned"] = true
	b["w"] = float(fw) * ZoneGrid.CELL - 1.4
	b["d"] = float(fd) * ZoneGrid.CELL - 1.4
	b["area_mul"] = float(fw * fd) / 4.0
	_apply_level_stats(b)
	var ids: Array[int] = []
	for c in fp:
		c["bid"] = b["id"]
		ids.append(c["id"])
	b["cells"] = ids
	if not instant:
		b["status"] = "building"
		b["build_t"] = rng.randf_range(5.0, 9.0)
		b["fill"] = 0.0
	_register(b)
	if not instant:
		building_added.emit(b)
	return b

func _grow_all_instant() -> void:
	var by_zone := _zone_candidates()
	for zone in by_zone.keys():
		var cands: Array = by_zone[zone]
		var guard := 0
		while cands.size() > 0 and guard < 4000:
			guard += 1
			_try_grow(zone, cands, true)

func _grow(tick_dt: float) -> void:
	if tick_dt <= 0.0:
		return
	var by_zone := _zone_candidates()
	if by_zone.is_empty():
		return
	var dem := {
		ZoneGrid.Zone.RES_LOW: state["demand_r"], ZoneGrid.Zone.RES_HIGH: state["demand_r"],
		ZoneGrid.Zone.COM_LOW: state["demand_c"], ZoneGrid.Zone.COM_HIGH: state["demand_c"],
		ZoneGrid.Zone.OFFICE: state["demand_o"], ZoneGrid.Zone.IND: state["demand_i"],
		ZoneGrid.Zone.RES_MID: state["demand_r"], ZoneGrid.Zone.MIXED: maxf(state["demand_r"], state["demand_c"]) * 0.9
	}
	for zone in by_zone.keys():
		var d: float = dem[zone]
		if d < 0.18:
			continue
		var n := 1 + int(d * 2.2) if rng.randf() < d + 0.25 else 0
		var cands: Array = by_zone[zone]
		for _i in range(n):
			if cands.is_empty():
				break
			_try_grow(zone, cands, false)

func _target_level(b: Dictionary, lv: float) -> int:
	var mx: int = BUILDING_SPECS[b["type"]].get("max_lvl", 1)
	var t := 1
	match cat_of(b["type"]):
		"res", "mixed":
			var edu := sample_map("edu", b["pos"])
			t = 1 + int(lv >= 22.0) + int(lv >= 40.0) + int(lv >= 58.0 and edu > 0.3) + int(lv >= 76.0 and edu > 0.55)
			if b["type"] == "apt_complex":
				t = 1 + int(lv >= 40.0 and edu > 0.3) + int(lv >= 62.0 and edu > 0.5)
		"com":
			t = 1 + int(lv >= 28.0) + int(lv >= 52.0)
		"off":
			t = 1 + int(lv >= 32.0) + int(lv >= 56.0)
		"ind":
			var e: float = state["edu_well"] + state["edu_high"]
			t = 1 + int(e > 0.30) + int(e > 0.48)
	return clampi(t, 1, mx)

# ---------------------------------------------------------------------------
# Coverage & land value maps
# ---------------------------------------------------------------------------
static func map_index(x: float, z: float) -> int:
	var gx := clampi(int(x / MAP_CELL), 0, MAP_RES - 1)
	var gz := clampi(int(z / MAP_CELL), 0, MAP_RES - 1)
	return gz * MAP_RES + gx

func map_at(key: String, i: int) -> float:
	return _maps_buf[MAP_IDX[key] * MAP_RES * MAP_RES + i]

func sample_map(key: String, pos: Vector3) -> float:
	var off: int = MAP_IDX[key] * MAP_RES * MAP_RES
	var fx := clampf(pos.x / MAP_CELL - 0.5, 0.0, float(MAP_RES - 1.001))
	var fz := clampf(pos.z / MAP_CELL - 0.5, 0.0, float(MAP_RES - 1.001))
	var x0 := int(fx); var z0 := int(fz)
	var tx := fx - float(x0); var tz := fz - float(z0)
	var x1 := mini(x0 + 1, MAP_RES - 1); var z1 := mini(z0 + 1, MAP_RES - 1)
	var a := lerpf(_maps_buf[off + z0 * MAP_RES + x0], _maps_buf[off + z0 * MAP_RES + x1], tx)
	var b := lerpf(_maps_buf[off + z1 * MAP_RES + x0], _maps_buf[off + z1 * MAP_RES + x1], tx)
	return lerpf(a, b, tz)

func _splat(key: String, pos: Vector3, radius: float, strength: float, additive: bool) -> void:
	var off: int = MAP_IDX[key] * MAP_RES * MAP_RES
	var r_cells := int(ceil(radius / MAP_CELL))
	var cgx := int(pos.x / MAP_CELL)
	var cgz := int(pos.z / MAP_CELL)
	for gz in range(maxi(0, cgz - r_cells), mini(MAP_RES, cgz + r_cells + 1)):
		for gx in range(maxi(0, cgx - r_cells), mini(MAP_RES, cgx + r_cells + 1)):
			var wx := (float(gx) + 0.5) * MAP_CELL
			var wz := (float(gz) + 0.5) * MAP_CELL
			var d := Vector2(wx - pos.x, wz - pos.z).length()
			if d > radius:
				continue
			var v := strength * clampf((1.0 - d / radius) * 1.6, 0.0, 1.0)
			var i := off + gz * MAP_RES + gx
			_maps_buf[i] = minf(1.5, _maps_buf[i] + v) if additive else maxf(_maps_buf[i], v)

func _recompute_maps() -> void:
	_maps_buf.fill(0.0)
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for b in buildings:
		var bp: Vector3 = b["pos"]
		lo = Vector2(minf(lo.x, bp.x), minf(lo.y, bp.z))
		hi = Vector2(maxf(hi.x, bp.x), maxf(hi.y, bp.z))
		if b["status"] == "building":
			continue
		var spec: Dictionary = BUILDING_SPECS[b["type"]]
		if spec.has("svc"):
			var key: String = spec["svc"]
			_splat(key, bp, spec["radius"], 1.0 if key != "park" else (0.7 if b["type"] == "park" else 1.0), key == "park")
		if b["type"] == "ind" and b["status"] == "active":
			_splat("poll", bp, 70.0 + 10.0 * float(b["level"]), 0.32, true)
	_splat_transit()
	# Land value only needs computing over the developed footprint
	if lo.x <= hi.x:
		var n2 := MAP_RES * MAP_RES
		var g0x := clampi(int((lo.x - 700.0) / MAP_CELL), 0, MAP_RES - 1)
		var g1x := clampi(int((hi.x + 700.0) / MAP_CELL), 0, MAP_RES - 1)
		var g0z := clampi(int((lo.y - 700.0) / MAP_CELL), 0, MAP_RES - 1)
		var g1z := clampi(int((hi.y + 700.0) / MAP_CELL), 0, MAP_RES - 1)
		for gz in range(g0z, g1z + 1):
			for gx in range(g0x, g1x + 1):
				var i := gz * MAP_RES + gx
				var v := 12.0 + 13.0 * minf(_maps_buf[i], 1.0) + 12.0 * minf(_maps_buf[n2 + i], 1.0) + 13.0 * minf(_maps_buf[2 * n2 + i], 1.0) \
					+ 13.0 * minf(_maps_buf[3 * n2 + i], 1.0) + 26.0 * minf(_maps_buf[4 * n2 + i], 1.2) - 42.0 * minf(_maps_buf[5 * n2 + i], 1.0) \
					+ 14.0 * minf(_maps_buf[7 * n2 + i], 1.0) + 5.0 * minf(_maps_buf[8 * n2 + i], 1.0)
				_maps_buf[6 * n2 + i] = clampf(v, 0.0, 100.0)
	_maps_dirty = false
	maps_version += 1

# ---------------------------------------------------------------------------
# Serialization (see SaveSystem for the file format & migrations)
# ---------------------------------------------------------------------------
const _B_KEYS := ["id", "type", "yaw", "level", "historical", "style", "w", "d", "h", "hmul", "area_mul", "cap_res", "cap_jobs",
	"residents", "jobs", "fill", "zoned", "status", "build_t", "problem_t", "abandon_t", "burn_t", "lvl_progress",
	"land_value", "happy", "has_power", "has_water", "has_goods", "name", "far_mult"]

static func _enc(v):
	if v is Vector3:
		return {"__v3": [v.x, v.y, v.z]}
	if v is Vector2i:
		return {"__v2i": [v.x, v.y]}
	if v is Array:
		var out: Array = []
		for e in v:
			out.append(_enc(e))
		return out
	if v is Dictionary:
		var od := {}
		for k in v.keys():
			od[str(k)] = _enc(v[k])
		return od
	return v

static func _dec(v):
	if v is Dictionary:
		if v.has("__v3"):
			return Vector3(v["__v3"][0], v["__v3"][1], v["__v3"][2])
		if v.has("__v2i"):
			return Vector2i(int(v["__v2i"][0]), int(v["__v2i"][1]))
		var od := {}
		for k in v.keys():
			od[k] = _dec(v[k])
		return od
	if v is Array:
		var out: Array = []
		for e in v:
			out.append(_dec(e))
		return out
	return v

func to_dict() -> Dictionary:
	var bl: Array = []
	for b in buildings:
		var e := {}
		for k in _B_KEYS:
			e[k] = b[k]
		e["pos"] = [b["pos"].x, b["pos"].y, b["pos"].z]
		bl.append(e)
	var zl: Array = []
	for c in zones.cells.values():
		if c["zone"] != ZoneGrid.Zone.NONE:
			zl.append([snappedf(c["pos"].x, 0.01), snappedf(c["pos"].z, 0.01), c["zone"]])
	var tl: Array = []
	for t in owned_tiles.keys():
		tl.append([t.x, t.y])
	var st := state.duplicate(true)
	return {
		"state": _enc(st),
		"roads": roads.to_dict(),
		"zones": zl,
		"buildings": bl,
		"next_b_id": _next_b_id,
		"tiles": tl,
		"metro_lines": _enc_lines(metro_lines, true),
		"bus_lines": _enc_lines(bus_lines, false),
		"next_line_id": _next_line_id,
		"news": _enc(news.slice(0, 12)),
		"rng_seed": rng.seed,
		"rng_state": rng.state,
		"day_acc": _day_acc
	}

func _enc_lines(lines: Array, metro: bool) -> Array:
	var out: Array = []
	for l in lines:
		if metro:
			out.append({"id": l["id"], "num": l["num"], "name": l["name"], "stations": (l["stations"] as Array).duplicate()})
		elif not l["open"]:
			var sp: Array = []
			for p in l["stops"]:
				sp.append([p.x, p.y, p.z])
			out.append({"id": l["id"], "num": l["num"], "cls": l["cls"], "name": l["name"], "stops": sp})
	return out

func load_dict(d: Dictionary) -> void:
	_clear_all()
	_reset_state()
	var st: Dictionary = _dec(d.get("state", {}))
	for k in st.keys():
		if state.has(k):
			# JSON stores every number as float: restore the original integer fields
			state[k] = int(st[k]) if (state[k] is int and (st[k] is float or st[k] is int)) else st[k]
	# typed history arrays
	var ph: Array[int] = []
	for v in st.get("pop_history", []): ph.append(int(v))
	state["pop_history"] = ph
	var mh: Array[int] = []
	for v in st.get("money_history", []): mh.append(int(v))
	state["money_history"] = mh
	roads.from_dict(d.get("roads", {}))
	for t in d.get("tiles", []):
		owned_tiles[Vector2i(int(t[0]), int(t[1]))] = true
	_rebuild_all_zones()
	for z in d.get("zones", []):
		var c := zones.cell_at(Vector3(z[0], 0.0, z[1]))
		if not c.is_empty():
			c["zone"] = int(z[2])
	for e in d.get("buildings", []):
		var b := _make_building(e["type"], Vector3(e["pos"][0], e["pos"][1], e["pos"][2]), float(e["yaw"]), int(e["level"]))
		for k in _B_KEYS:
			if e.has(k):
				b[k] = e[k]
		for k in ["id", "level", "style", "cap_res", "cap_jobs", "residents", "jobs"]:
			b[k] = int(b[k])
		b["pos"] = Vector3(e["pos"][0], e["pos"][1], e["pos"][2])
		b["problems"] = [] as Array[String]
		_register(b)
		var pad := 0.0 if b["zoned"] else 2.0
		b["cells"] = zones.claim_rect(b["id"], b["pos"], b["yaw"], float(b["w"]) + pad, float(b["d"]) + pad)
	_next_b_id = int(d.get("next_b_id", buildings.size() + 1))
	_next_line_id = int(d.get("next_line_id", 1))
	for e in d.get("metro_lines", []):
		var num := int(e.get("num", 1))
		var st_ids: Array[int] = []
		for bid in e.get("stations", []):
			if _b_index.has(int(bid)):
				st_ids.append(int(bid))
		metro_lines.append({"id": int(e["id"]), "num": num, "name": e.get("name", "%d호선" % num), "color": METRO_COLORS[(num - 1) % METRO_COLORS.size()], "stations": st_ids, "riders": 0})
	for e in d.get("bus_lines", []):
		var cls := int(e.get("cls", 0))
		var stops: Array[Vector3] = []
		for p in e.get("stops", []):
			stops.append(Vector3(p[0], p[1], p[2]))
		bus_lines.append({"id": int(e["id"]), "num": int(e.get("num", 100)), "cls": cls, "name": e.get("name", "버스"), "color": BUS_COLORS[cls % BUS_COLORS.size()],
			"stops": stops, "nodes": [], "segs": [], "length": 0.0, "ok": false, "open": false, "riders": 0})
	for l in bus_lines:
		_route_bus_line(l)
	_respawn_buses()
	transit_version += 1
	for n in _dec(d.get("news", [])):
		news.append(n)
	rng.seed = int(d.get("rng_seed", 2026))
	if d.has("rng_state"):
		rng.state = int(d["rng_state"])
	_day_acc = float(d.get("day_acc", 0.0))
	_recompute_maps()
	_spawn_initial_vehicles(mini(target_vehicle_count(), 120))
	run_tick(0.0)
	world_changed.emit()

# ---------------------------------------------------------------------------
# Public transit: metro lines (stations + bored tunnels) and bus lines on the road network
# ---------------------------------------------------------------------------
func find_line(lines: Array, lid: int) -> Dictionary:
	for l in lines:
		if l["id"] == lid:
			return l
	return {}

func metro_begin_line() -> int:
	var used: Dictionary = {}
	for l in metro_lines:
		used[l["num"]] = true
	var num := 1
	while used.has(num):
		num += 1
	var l := {"id": _next_line_id, "num": num, "name": "%d호선" % num, "color": METRO_COLORS[(num - 1) % METRO_COLORS.size()], "stations": [] as Array[int], "riders": 0}
	_next_line_id += 1
	metro_lines.append(l)
	return l["id"]

func find_station_near(pos: Vector3, r: float = 26.0) -> Dictionary:
	var best: Dictionary = {}
	var best_d := r
	for b in buildings:
		if b["type"] != "metro_station":
			continue
		var d := Vector2(b["pos"].x - pos.x, b["pos"].z - pos.z).length()
		if d < best_d:
			best_d = d
			best = b
	return best

func metro_track_cost(a: Vector3, b: Vector3) -> int:
	return int(Vector2(a.x - b.x, a.z - b.z).length() / 10.0 * METRO_TRACK_COST_10M)

func metro_line_length(l: Dictionary) -> float:
	var L := 0.0
	var st: Array = l["stations"]
	for i in range(1, st.size()):
		var a := get_building(st[i - 1])
		var b := get_building(st[i])
		if not a.is_empty() and not b.is_empty():
			L += Vector2(a["pos"].x - b["pos"].x, a["pos"].z - b["pos"].z).length()
	return L

# Adds a station (existing near the cursor, or a newly built one) to the end of the line
func metro_extend(lid: int, cursor: Vector3, yaw: float) -> bool:
	var l := find_line(metro_lines, lid)
	if l.is_empty():
		return false
	var st := find_station_near(cursor)
	var st_list: Array = l["stations"]
	var last: Dictionary = get_building(st_list[st_list.size() - 1]) if st_list.size() > 0 else {}
	if not st.is_empty() and st_list.has(st["id"]):
		if st_list.size() >= 3 and st["id"] == st_list[0] and st["id"] != st_list[st_list.size() - 1]:
			pass   # closing a loop line is allowed
		else:
			notify.emit("이미 이 노선에 포함된 역입니다", "error")
			return false
	var pos: Vector3 = st["pos"] if not st.is_empty() else cursor
	var track := metro_track_cost(last["pos"], pos) if not last.is_empty() else 0
	var need := track + (0 if not st.is_empty() else BUILDING_SPECS["metro_station"]["cost"])
	if state["treasury"] < need:
		notify.emit("자금이 부족합니다 (₩%d 필요)" % need, "error")
		return false
	if not last.is_empty() and Vector2(last["pos"].x - pos.x, last["pos"].z - pos.z).length() < 180.0:
		notify.emit("역 간격이 너무 짧습니다 (최소 180m)", "error")
		return false
	if st.is_empty():
		var ev := evaluate_placement("metro_station", cursor, yaw)
		if not ev["valid"]:
			notify.emit(ev["reason"], "error")
			return false
		st = _place_building_at("metro_station", ev["pos"], ev["yaw"], 1, false)
		if st.is_empty():
			return false
		building_added.emit(st)
		zones_changed.emit()
	state["treasury"] -= track
	st_list.append(st["id"])
	_transit_changed()
	return true

func metro_finish_line(lid: int) -> void:
	var l := find_line(metro_lines, lid)
	if l.is_empty():
		return
	if (l["stations"] as Array).size() < 2:
		metro_lines.erase(l)
	else:
		push_news("지하철 %s 개통! 역 %d곳 · %.1fkm" % [l["name"], (l["stations"] as Array).size(), metro_line_length(l) / 1000.0], get_building(l["stations"][0]).get("pos", state["event_pos"]), -1, "milestone")
	_transit_changed()

func metro_delete_line(lid: int) -> void:
	var l := find_line(metro_lines, lid)
	if not l.is_empty():
		metro_lines.erase(l)
		_transit_changed()

func _metro_station_removed(bid: int) -> void:
	for l in metro_lines.duplicate():
		var st: Array = l["stations"]
		if st.has(bid):
			st.erase(bid)
			if st.size() < 2:
				metro_lines.erase(l)
				push_news("%s 운행이 중단되었습니다 (역 부족)" % l["name"], state["event_pos"], -1, "warn")
	_transit_changed()

func station_active(bid: int) -> bool:
	for l in metro_lines:
		if (l["stations"] as Array).size() >= 2 and (l["stations"] as Array).has(bid):
			return true
	return false

func station_lines(bid: int) -> Array:
	var out: Array = []
	for l in metro_lines:
		if (l["stations"] as Array).has(bid):
			out.append(l)
	return out

func bus_begin_line() -> int:
	var num := 100 + bus_lines.size() * 7 + rng.randi_range(0, 6)
	var cls := bus_lines.size() % BUS_COLORS.size()
	var l := {"id": _next_line_id, "num": num, "cls": cls, "name": "%s %d번" % [BUS_CLASSES[cls], num], "color": BUS_COLORS[cls],
		"stops": [] as Array[Vector3], "nodes": [], "segs": [], "length": 0.0, "ok": false, "open": true, "riders": 0}
	_next_line_id += 1
	bus_lines.append(l)
	return l["id"]

func _bus_stop_node(pos: Vector3) -> int:
	var excl: Array = []
	var p2 := Vector2(pos.x, pos.z)
	for sg in roads.segments_near(Rect2(p2 - Vector2(32, 32), Vector2(64, 64))):
		if int(sg.get("elev", 0)) != 0:
			excl.append(sg["id"])
	var on := roads.nearest_on_segments(pos, 30.0, excl)
	if on.is_empty():
		return -1
	var seg: Dictionary = roads.segments[on["seg_id"]]
	return seg["start_id"] if on["t"] < 0.5 else seg["end_id"]

func snap_bus_stop(pos: Vector3) -> Dictionary:
	# Nearest at-grade road with sidewalks (skips highways, viaducts and tunnels)
	var excl: Array = []
	var p2 := Vector2(pos.x, pos.z)
	for sg in roads.segments_near(Rect2(p2 - Vector2(30, 30), Vector2(60, 60))):
		if not RoadNetwork.ROAD_SPECS[sg["type"]]["sidewalks"] or int(sg.get("elev", 0)) != 0 or sg["is_bridge"]:
			excl.append(sg["id"])
	var on := roads.nearest_on_segments(pos, 26.0, excl)
	if on.is_empty():
		return {}
	var seg: Dictionary = roads.segments[on["seg_id"]]
	var right := roads.sample_right(seg, on["t"])
	var off: float = RoadNetwork.ROAD_SPECS[seg["type"]]["asphalt_w"] * 0.5 + 1.6
	var p: Vector3 = on["pos"] + right * off
	p.y = TerrainField.sample_height(p.x, p.z)
	var tan_v := roads.sample_tangent(seg, on["t"])
	return {"pos": p, "road_pos": on["pos"], "yaw": atan2(tan_v.x, tan_v.z), "seg_id": on["seg_id"]}

func bus_add_stop(lid: int, pos: Vector3) -> String:
	var l := find_line(bus_lines, lid)
	if l.is_empty():
		return "노선이 없습니다"
	if not is_unlocked_ms(BUS_MS):
		return "인구 %s명 달성 시 해금" % MILESTONES[BUS_MS]["pop"]
	var sn := snap_bus_stop(pos)
	if sn.is_empty():
		return "보도가 있는 도로(2·4차선) 위를 클릭하세요"
	var stops: Array = l["stops"]
	if stops.size() > 0:
		var prev: Vector3 = stops[stops.size() - 1]
		if prev.distance_to(sn["road_pos"]) < 100.0:
			return "정류장 간격이 너무 짧습니다 (최소 100m)"
		var a := _bus_stop_node(prev)
		var b := _bus_stop_node(sn["road_pos"])
		if a != b and not roads.find_route(a, b)["found"]:
			return "도로로 연결되지 않은 정류장입니다"
	stops.append(sn["road_pos"])
	_transit_changed()
	return ""

func bus_finish_line(lid: int) -> void:
	var l := find_line(bus_lines, lid)
	if l.is_empty():
		return
	l["open"] = false
	if (l["stops"] as Array).size() < 2:
		bus_lines.erase(l)
	else:
		_route_bus_line(l)
		push_news("시내버스 %s 운행 시작 · 정류장 %d곳 · 버스 %d대" % [l["name"], (l["stops"] as Array).size(), _bus_count(l)], l["stops"][0], -1, "info")
	_respawn_buses()
	_transit_changed()

func bus_delete_line(lid: int) -> void:
	var l := find_line(bus_lines, lid)
	if not l.is_empty():
		bus_lines.erase(l)
		_respawn_buses()
		_transit_changed()

func find_bus_line_near(pos: Vector3, r: float = 40.0) -> Dictionary:
	for l in bus_lines:
		for p in l["stops"]:
			if Vector2(p.x - pos.x, p.z - pos.z).length() < r:
				return l
	return {}

func _bus_count(l: Dictionary) -> int:
	return clampi(int(float(l["length"]) / 900.0) + 1, 2, 10) if l["ok"] else 0

# Loop route through all stops and back to the first, rebuilt whenever the road network changes
func _route_bus_line(l: Dictionary) -> void:
	var stops: Array = l["stops"]
	var nodes_out: Array = []
	var segs_out: Array = []
	var ok := stops.size() >= 2
	var length := 0.0
	for i in range(stops.size()):
		if not ok:
			break
		var a := _bus_stop_node(stops[i])
		var b := _bus_stop_node(stops[(i + 1) % stops.size()])
		if a < 0 or b < 0:
			ok = false
			break
		if a == b:
			continue
		var r := roads.find_route(a, b)
		if not r["found"]:
			ok = false
			break
		var rn: Array = r["nodes"]
		var rs: Array = r["segments"]
		if nodes_out.is_empty():
			nodes_out.append(rn[0])
		for k in range(rs.size()):
			segs_out.append(rs[k])
			nodes_out.append(rn[k + 1])
			length += float(roads.segments[rs[k]]["length"])
	l["ok"] = ok and segs_out.size() > 0
	l["nodes"] = nodes_out
	l["segs"] = segs_out
	l["length"] = length

func _revalidate_bus_lines() -> void:
	if bus_lines.is_empty():
		return
	for l in bus_lines:
		var was: bool = l["ok"]
		_route_bus_line(l)
		if was and not l["ok"]:
			push_news("버스 %s 노선이 끊겼습니다. 도로를 다시 연결하세요." % l["name"], l["stops"][0], -1, "warn")
	_respawn_buses()
	transit_version += 1

func _respawn_buses() -> void:
	buses.clear()
	for l in bus_lines:
		if not l["ok"] or l["open"]:
			continue
		var segs: Array = l["segs"]
		var n := _bus_count(l)
		for k in range(n):
			var idx := int(float(k) / float(n) * float(segs.size())) % segs.size()
			var sid: int = segs[idx]
			if not roads.segments.has(sid):
				continue
			var v := {"id": _next_v_id, "is_truck": false, "color_idx": 0, "bus_line": l["id"], "bus_color": l["color"],
				"nodes": l["nodes"], "segs": segs, "idx": idx, "seg_id": sid,
				"forward": roads.segments[sid]["start_id"] == l["nodes"][idx], "t": 0.0, "pos": Vector3.ZERO, "dir": Vector3.FORWARD}
			_next_v_id += 1
			var pose := roads.sample_lane_pose(roads.segments[sid], 0.0, v["forward"])
			v["pos"] = pose["pos"]
			v["dir"] = pose["dir"]
			buses.append(v)

func _transit_changed() -> void:
	transit_version += 1
	_maps_dirty = true

func _splat_transit() -> void:
	for l in metro_lines:
		var st: Array = l["stations"]
		if st.size() < 2:
			continue
		for bid in st:
			var b := get_building(bid)
			if not b.is_empty() and b["status"] != "building":
				_splat("metro", b["pos"], METRO_RADIUS, 1.0, false)
	for l in bus_lines:
		if not l["ok"] or l["open"]:
			continue
		for p in l["stops"]:
			_splat("bus", p, BUS_RADIUS, 1.0, false)

func transit_upkeep() -> int:
	var up := 0.0
	for l in metro_lines:
		up += metro_line_length(l) / 10.0 * METRO_TRACK_UPKEEP_10M
	for l in bus_lines:
		up += float(_bus_count(l) * BUS_UPKEEP)
	return int(up)

# ---------------------------------------------------------------------------
# Land tiles
# ---------------------------------------------------------------------------
static func tile_of(pos: Vector3) -> Vector2i:
	return Vector2i(clampi(int(pos.x / TILE), 0, TILES_N - 1), clampi(int(pos.z / TILE), 0, TILES_N - 1))

func is_owned(pos: Vector3) -> bool:
	if not TerrainField.in_world(pos.x, pos.z):
		return false
	return owned_tiles.has(tile_of(pos))

func max_tiles() -> int:
	if state["unlock_all"]:
		return TILES_N * TILES_N
	return TILE_LIMITS[clampi(state["milestone"], 0, TILE_LIMITS.size() - 1)]

func tile_cost(t: Vector2i) -> int:
	var dc := Vector2(t.x - TILES_N / 2, t.y - TILES_N / 2).length()
	return int(TILE_BASE_COST * (1.0 + 0.30 * float(owned_tiles.size() - 9)) * (1.0 + dc * 0.04))

func can_buy_tile(t: Vector2i) -> String:
	if t.x < 0 or t.y < 0 or t.x >= TILES_N or t.y >= TILES_N:
		return "지도 밖입니다"
	if owned_tiles.has(t):
		return "이미 소유한 토지입니다"
	var adj := false
	for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
		if owned_tiles.has(t + d):
			adj = true
	if not adj:
		return "소유한 토지와 맞닿아 있어야 합니다"
	if owned_tiles.size() >= max_tiles():
		return "다음 마일스톤에서 더 매입할 수 있습니다 (현재 최대 %d칸)" % max_tiles()
	if state["treasury"] < tile_cost(t):
		return "자금 부족 (₩%d 필요)" % tile_cost(t)
	return ""

func buy_tile(t: Vector2i) -> bool:
	var why := can_buy_tile(t)
	if why != "":
		notify.emit(why, "error")
		return false
	state["treasury"] -= tile_cost(t)
	owned_tiles[t] = true
	push_news("토지 매입 완료: %d번째 구역 (%d, %d)" % [owned_tiles.size(), t.x, t.y], Vector3((t.x + 0.5) * TILE, 30.0, (t.y + 0.5) * TILE), -1, "milestone")
	zones_changed.emit()
	return true

func _own_square(center: Vector2i, radius: int) -> void:
	owned_tiles.clear()
	for dz in range(-radius, radius + 1):
		for dx in range(-radius, radius + 1):
			owned_tiles[center + Vector2i(dx, dz)] = true

func _curve_owned(p0: Vector3, p3: Vector3, curve_mid) -> bool:
	var c := RoadNetwork.controls_from_mid(p0, p3, curve_mid)
	for i in range(13):
		var p := RoadNetwork.eval_cubic(p0, c[0], c[1], p3, float(i) / 12.0)
		if not is_owned(p):
			return false
	return true

# ---------------------------------------------------------------------------
# Main loop
# ---------------------------------------------------------------------------
func step_frame(delta: float, speed_mult: float) -> void:
	var dt: float = delta * maxf(0.0, speed_mult)
	if dt <= 0.0:
		return
	state["time_hours"] = fmod(state["time_hours"] + dt * 24.0 / DAY_SECONDS, 24.0)
	_day_acc += dt
	if _day_acc >= DAY_SECONDS:
		_day_acc -= DAY_SECONDS
		state["day"] += 1
		state["treasury"] += state["daily_net"]
		var ph: Array = state["pop_history"]
		ph.append(state["population"])
		if ph.size() > 40: ph.pop_front()
		var mh: Array = state["money_history"]
		mh.append(state["treasury"])
		if mh.size() > 40: mh.pop_front()
	_update_vehicles(dt)
	_tick_acc += dt
	while _tick_acc >= TICK:
		_tick_acc -= TICK
		run_tick(TICK)

func run_tick(tick_dt: float = 0.0) -> void:
	_tick_count += 1
	if _maps_dirty and (tick_dt == 0.0 or _tick_count % 3 == 0):
		_recompute_maps()

	var p_prod := 0.0
	var p_use := 0.0
	var w_prod := 0.0
	var w_use := 0.0
	for b in buildings:
		if b["status"] == "building" or b["status"] == "planned":
			continue
		var sp: Dictionary = BUILDING_SPECS[b["type"]]
		var on: float = 0.0 if (b["status"] == "abandoned" or b["status"] == "burning") else 1.0
		var occ: float = maxf(0.25, b["fill"]) if b["zoned"] else 1.0
		if sp.get("complex", false):
			occ *= float(b["area_mul"])
		if sp["pow"] > 0.0: p_prod += sp["pow"]
		else: p_use += -sp["pow"] * on * occ * (1.0 + 0.25 * float(b["level"] - 1))
		if sp["wat"] > 0.0: w_prod += sp["wat"]
		else: w_use += -sp["wat"] * on * occ * (1.0 + 0.25 * float(b["level"] - 1))
	state["power_prod"] = p_prod
	state["power_use"] = p_use
	state["water_prod"] = w_prod
	state["water_use"] = w_use
	var p_ratio := 1.0 if p_use <= 0.01 else clampf(p_prod / p_use, 0.0, 1.0)
	var w_ratio := 1.0 if w_use <= 0.01 else clampf(w_prod / w_use, 0.0, 1.0)

	var acc := {"pop": 0, "jobs": 0, "com_jobs": 0, "ind_jobs": 0, "off_jobs": 0, "ind_goods": 0.0, "com_demand": 0.0,
		"r_base": 0.0, "c_base": 0.0, "i_base": 0.0, "o_base": 0.0, "happy_sum": 0.0, "happy_n": 0, "lv_sum": 0.0, "lv_n": 0, "transit_pop": 0.0}
	var svc_upkeep := 0
	var to_remove: Array[int] = []
	# Large cities: each zoned building runs its detailed update every `slices` ticks (with a scaled timestep)
	var slices := maxi(1, int(ceil(float(buildings.size()) / 1500.0)))
	_slice = (_slice + 1) % slices
	var udt := tick_dt * float(slices)
	# Re-zoning after a new station rebuilds buildings gradually instead of all in one frame
	var far_budget := 8 if tick_dt > 0.0 else 0

	for b in buildings:
		var sp: Dictionary = BUILDING_SPECS[b["type"]]
		svc_upkeep += sp["upkeep"]
		if b["status"] == "planned":
			# Planned complexes break ground once the housing market is hot enough
			if tick_dt > 0.0 and is_zone_unlocked(ZoneGrid.Zone.RES_HIGH) and float(state["demand_r"]) >= 0.32 and rng.randf() < 0.06 * tick_dt:
				b["status"] = "building"
				b["build_t"] = rng.randf_range(32.0, 44.0)
				push_news("%s 착공! 타워크레인이 올라갑니다." % b["name"], b["pos"], b["id"], "info")
				building_updated.emit(b)
			continue
		if b["status"] == "building":
			b["build_t"] -= tick_dt
			if b["build_t"] <= 0.0:
				b["status"] = "active"
				b["fill"] = 0.05
				_maps_dirty = true
				if sp.get("complex", false):
					var tax := int(b["cap_res"]) * 22
					state["treasury"] += tax
					push_news("%s 준공 · 입주 시작! 취득세 ₩%s 세입" % [b["name"], _fmt(tax)], b["pos"], b["id"], "milestone")
				building_updated.emit(b)
			continue
		var hsh: float = fposmod(float(b["id"]) * 0.6180339, 1.0)
		var had_power: bool = b["has_power"]
		var had_water: bool = b["has_water"]
		b["has_power"] = sp["pow"] > 0.0 or hsh < p_ratio
		b["has_water"] = sp["wat"] > 0.0 or fposmod(hsh * 7.31, 1.0) < w_ratio
		b["has_goods"] = true
		if not b["zoned"]:
			acc["jobs"] += b["cap_jobs"]
			if b["has_power"] != had_power or b["has_water"] != had_water:
				building_updated.emit(b)
			continue

		if slices > 1 and (int(b["id"]) % slices) != _slice:
			if b["status"] == "active":
				_acc_building(b, acc)
			continue

		var lv := sample_map("lv", b["pos"])
		b["land_value"] = lv
		b["transit_acc"] = transit_access(b["pos"])
		# 역세권 up-zoning: FAR bonus up to +30 % within the station catchment
		var fm := 1.0 + 0.3 * minf(sample_map("metro", b["pos"]), 1.0)
		if absf(fm - float(b["far_mult"])) > 0.06 and b["status"] == "active" and far_budget > 0:
			far_budget -= 1
			b["far_mult"] = fm
			_apply_level_stats(b)
			building_updated.emit(b)
		var poll := sample_map("poll", b["pos"])
		var probs: Array[String] = []
		if not b["has_power"]: probs.append("power")
		if not b["has_water"]: probs.append("water")
		var is_res: bool = is_res_type(b["type"])
		if is_com_type(b["type"]):
			b["has_goods"] = state["goods_ratio"] > 0.55 or hsh < state["goods_ratio"]
			if not b["has_goods"]: probs.append("goods")
		if is_res and poll > 0.62: probs.append("pollution")

		var fire_cov := minf(sample_map("fire", b["pos"]), 1.0)
		var health_cov := minf(sample_map("health", b["pos"]), 1.0)
		var police_cov := minf(sample_map("police", b["pos"]), 1.0)
		var happy := 0.50 + 0.10 * health_cov + 0.09 * police_cov + 0.08 * fire_cov + 0.12 * minf(sample_map("park", b["pos"]), 1.0)
		var city_pop: int = state["population"]
		# Missing basic services hurt once the town grows
		if city_pop > 1500 and police_cov < 0.15: happy -= 0.08
		if city_pop > 1000 and health_cov < 0.15 and is_res: happy -= 0.06
		if is_res:
			happy += 0.06 * minf(sample_map("edu", b["pos"]), 1.0) - 0.35 * minf(poll, 1.0) - tax_pressure(state["tax_res"]) * 0.8 \
				+ 0.05 * transit_access(b["pos"])
			# Unemployment pain phases in once the town is past its founding stage
			var unemp_w := clampf((float(city_pop) - 400.0) / 1200.0, 0.0, 1.0)
			happy -= maxf(0.0, float(state["unemployment"]) - 0.06) * 0.6 * unemp_w
		elif b["type"] == "ind":
			happy += 0.08 - tax_pressure(state["tax_ind"]) * 0.8
		elif b["type"] == "office":
			happy += 0.06 - tax_pressure(state["tax_off"]) * 0.8
		else:
			happy -= tax_pressure(state["tax_com"]) * 0.8
		if not is_res and float(state["traffic_flow"]) < 0.75:
			happy -= (0.75 - float(state["traffic_flow"])) * 0.5
		if not b["has_power"]: happy -= 0.25
		if not b["has_water"]: happy -= 0.25
		if not b["has_goods"]: happy -= 0.12
		b["happy"] = clampf(happy, 0.05, 1.0)

		var prev_probs: Array = b["problems"]
		var probs_changed := prev_probs.size() != probs.size()
		if not probs_changed:
			for pr in probs:
				if not prev_probs.has(pr):
					probs_changed = true
		b["problems"] = probs

		if b["status"] == "abandoned":
			b["abandon_t"] += udt
			if b["abandon_t"] > 45.0 and not b["historical"]:
				to_remove.append(b["id"])
			elif probs.is_empty() and b["abandon_t"] > 12.0 and b["happy"] > 0.45:
				b["status"] = "active"
				b["fill"] = 0.1
				b["problem_t"] = 0.0
				building_updated.emit(b)
			continue

		# Fires: buildings outside fire-station coverage occasionally catch fire and burn down
		if b["status"] == "burning":
			b["burn_t"] += udt
			b["residents"] = 0
			b["jobs"] = 0
			if fire_cov > 0.3 and b["burn_t"] > 6.0:
				b["status"] = "active"
				b["fill"] *= 0.6
				push_news("소방대가 화재를 진압했습니다.", b["pos"], b["id"], "info")
				building_updated.emit(b)
			elif b["burn_t"] > 22.0:
				to_remove.append(b["id"])
			continue
		if udt > 0.0 and state["population"] > 600 and not b["historical"]:
			var chance := FIRE_CHANCE * (1.0 + 0.3 * float(b["level"])) * (0.08 if fire_cov > 0.3 else 1.0) * udt
			if rng.randf() < chance:
				b["status"] = "burning"
				b["burn_t"] = 0.0
				state["fires"] += 1
				push_news("[화재] %s에 불이 났습니다!%s" % [sp["name"], "" if fire_cov > 0.3 else " 소방서 커버리지가 없습니다."], b["pos"], b["id"], "warn")
				building_updated.emit(b)
				continue

		var severe: bool = probs.has("power") or probs.has("water") or probs.has("goods") or b["happy"] < 0.28
		b["problem_t"] = b["problem_t"] + udt if severe else maxf(0.0, b["problem_t"] - udt * 2.0)
		if b["problem_t"] > 50.0 and not b["historical"]:
			b["status"] = "abandoned"
			b["abandon_t"] = 0.0
			b["residents"] = 0
			b["jobs"] = 0
			var why: Array[String] = []
			if probs.has("power"): why.append("전력")
			if probs.has("water"): why.append("수도")
			if probs.has("goods"): why.append("상품")
			if probs.has("pollution"): why.append("오염")
			if why.is_empty(): why.append("낮은 행복도")
			push_news("건물이 버려졌습니다: %s (%s 문제)" % [sp["name"], "·".join(why)], b["pos"], b["id"], "warn")
			building_updated.emit(b)
			continue

		# Move-in / move-out: occupancy follows happiness (unhappy citizens & workers leave)
		var target_fill := clampf(0.40 + b["happy"] * 0.75, 0.15, 1.0)
		if b["fill"] < target_fill:
			b["fill"] = minf(target_fill, b["fill"] + udt * 0.08)
		else:
			b["fill"] = maxf(target_fill, b["fill"] - udt * 0.02)
		b["residents"] = int(b["cap_res"] * b["fill"])
		b["jobs"] = int(b["cap_jobs"] * b["fill"])

		# Level-up
		var tgt := _target_level(b, lv)
		if tgt > b["level"] and not b["historical"] and probs.is_empty():
			b["lvl_progress"] += udt * LEVEL_RATE
			if b["lvl_progress"] >= 1.0:
				b["lvl_progress"] = 0.0
				b["level"] += 1
				b["style"] = rng.randi_range(0, 11)
				_apply_level_stats(b)
				building_updated.emit(b)
				continue
		if probs_changed:
			building_updated.emit(b)

		_acc_building(b, acc)

	var pop: int = acc["pop"]
	var jobs: int = acc["jobs"]
	var com_jobs: int = acc["com_jobs"]
	var ind_goods: float = acc["ind_goods"]
	var com_demand: float = acc["com_demand"]
	var r_base: float = acc["r_base"]
	var c_base: float = acc["c_base"]
	var i_base: float = acc["i_base"]
	var o_base: float = acc["o_base"]
	var lv_sum: float = acc["lv_sum"]
	var lv_n: int = acc["lv_n"]
	var happy_sum: float = acc["happy_sum"]
	var happy_n: int = acc["happy_n"]

	for bid in to_remove:
		var bb: Dictionary = _b_index[bid]
		if bb["status"] == "burning":
			push_news("화재로 건물이 전소되었습니다: %s" % BUILDING_SPECS[bb["type"]]["name"], bb["pos"], -1, "warn")
		else:
			push_news("버려진 건물이 붕괴되어 철거되었습니다.", bb["pos"], -1, "warn")
		_remove_building(bid, true)

	# Road upkeep
	var road_upkeep := 0
	for seg in roads.segments.values():
		if seg.get("regional", false):
			continue
		var rsp: Dictionary = RoadNetwork.ROAD_SPECS[seg["type"]]
		road_upkeep += maxi(1, int(seg["length"] / 10.0 * rsp["upkeep_10m"] * ROAD_UPKEEP_MUL * float(RoadNetwork.ELEV_UPKEEP_MUL[int(seg.get("elev", 0))])))

	# Goods supply chain
	state["goods_prod"] = ind_goods
	state["goods_demand"] = com_demand
	var net_g: float = ind_goods - com_demand
	state["goods_export"] = net_g if net_g > 0.0 else 0.0
	state["goods_import"] = minf(-net_g, com_demand * IMPORT_CAP) if net_g < 0.0 else 0.0
	var delivery := clampf((float(state["traffic_flow"]) - 0.45) / 0.35, 0.6, 1.0)
	state["goods_ratio"] = 1.0 if com_demand <= 0.1 else minf(1.0, (ind_goods + state["goods_import"]) * delivery / com_demand)
	var import_cost := int(state["goods_import"] * IMPORT_COST)

	var edu_cov := 0.0
	var edu_n := 0
	for b in buildings:
		if b["zoned"] and is_res_type(b["type"]) and b["status"] == "active":
			edu_cov += minf(1.0, sample_map("edu", b["pos"])) * float(b["residents"])
			edu_n += b["residents"]
	var edu_boost: float = edu_cov / float(edu_n) if edu_n > 0 else 0.0
	state["edu_high"] = 0.04 + edu_boost * 0.24
	state["edu_well"] = 0.12 + edu_boost * 0.26
	state["edu_basic"] = 0.42 - edu_boost * 0.12
	state["edu_unedu"] = maxf(0.03, 1.0 - (state["edu_high"] + state["edu_well"] + state["edu_basic"]))

	var workforce: int = int(pop * 0.62)
	var emp: int = mini(workforce, jobs)
	state["population"] = pop
	state["total_jobs"] = jobs
	state["employed"] = emp
	state["workforce"] = workforce
	state["unemployment"] = maxf(0.0, float(workforce - emp) / float(workforce)) if workforce > 0 else 0.0
	state["avg_land_value"] = lv_sum / float(lv_n) if lv_n > 0 else 0.0

	# Public transit: mode share from residents within walking distance of stations & stops
	var share := clampf(MAX_TRANSIT_SHARE * float(acc["transit_pop"]) / float(pop), 0.0, MAX_TRANSIT_SHARE) if pop > 0 else 0.0
	var riders := int(float(emp) * share * 2.0 + float(pop - workforce) * share * 0.6)
	state["transit_share"] = share
	state["transit_riders"] = riders
	state["income_transit"] = int(float(riders) * FARE)
	state["upkeep_transit"] = transit_upkeep()
	_distribute_riders(riders)

	# Economy (per day)
	var inc_r := int(r_base * state["tax_res"] * TAX_K["res"])
	var inc_c := int(c_base * state["tax_com"] * TAX_K["com"])
	var inc_i := int(i_base * state["tax_ind"] * TAX_K["ind"])
	var inc_o := int(o_base * state["tax_off"] * TAX_K["off"])
	state["income_res"] = inc_r
	state["income_com"] = inc_c
	state["income_ind"] = inc_i
	state["income_off"] = inc_o
	state["daily_income"] = inc_r + inc_c + inc_i + inc_o + int(state["income_transit"])
	state["upkeep_roads"] = road_upkeep
	state["upkeep_services"] = svc_upkeep
	state["upkeep_import"] = import_cost
	state["daily_upkeep"] = road_upkeep + svc_upkeep + import_cost + int(state["upkeep_transit"])
	state["daily_net"] = state["daily_income"] - state["daily_upkeep"]

	var flow_sum := 0.0
	for seg in roads.segments.values():
		var rsp: Dictionary = RoadNetwork.ROAD_SPECS[seg["type"]]
		seg["congestion"] = seg["traffic"] / maxf(1.0, rsp["capacity"] * maxf(0.4, seg["length"] / 120.0))
		flow_sum += clampf(1.0 - seg["congestion"] * 0.55, 0.25, 1.0)
	state["traffic_flow"] = flow_sum / float(roads.segments.size()) if roads.segments.size() > 0 else 1.0

	var city_happy := happy_sum / float(happy_n) if happy_n > 0 else 0.8
	state["happiness"] = city_happy

	# RCI demand
	var free_jobs := float(jobs - workforce)
	var unemp: float = state["unemployment"]
	var dr: float = 0.55 + clampf(free_jobs / maxf(150.0, float(workforce)), 0.0, 0.6) * 0.7 + (city_happy - 0.7) * 0.8 \
		- tax_pressure(state["tax_res"]) * 1.2 - maxf(0.0, unemp - 0.05) * 2.5 * clampf((float(pop) - 300.0) / 900.0, 0.0, 1.0)
	if pop < 300:
		dr = maxf(dr, 0.75)
	var want_com := float(pop) * 0.16
	var dc: float = 0.15 + clampf((want_com - float(com_jobs)) / maxf(60.0, want_com), -0.5, 1.0) * 0.75 - tax_pressure(state["tax_com"]) * 1.2
	var unemployed := float(workforce - emp)
	var di: float = 0.18 + clampf(unemployed / maxf(120.0, float(workforce)), 0.0, 1.0) * 0.9 + clampf(-net_g / maxf(20.0, com_demand), 0.0, 1.0) * 0.35 - tax_pressure(state["tax_ind"]) * 1.2
	var educated: float = state["edu_well"] + state["edu_high"]
	var do_: float = (0.05 + clampf(unemployed / maxf(120.0, float(workforce)), 0.0, 1.0) * 0.7) * clampf(educated * 2.2, 0.0, 1.2) - tax_pressure(state["tax_off"]) * 1.2
	if not is_zone_unlocked(ZoneGrid.Zone.OFFICE):
		di += do_ * 0.5
	state["demand_r"] = clampf(dr, 0.0, 1.0)
	state["demand_c"] = clampf(dc, 0.0, 1.0)
	state["demand_i"] = clampf(di, 0.0, 1.0)
	state["demand_o"] = clampf(do_, 0.0, 1.0)

	_grow(tick_dt)
	if tick_dt > 0.0:
		_update_milestones(false)
		_city_chatter(tick_dt, p_ratio, w_ratio)

func transit_access(pos: Vector3) -> float:
	return maxf(minf(sample_map("metro", pos), 1.0), 0.55 * minf(sample_map("bus", pos), 1.0))

func _distribute_riders(riders: int) -> void:
	var tot := 0.0
	for l in metro_lines:
		tot += float((l["stations"] as Array).size()) * 1.0
	for l in bus_lines:
		if l["ok"]:
			tot += float((l["stops"] as Array).size()) * 0.35
	for l in metro_lines:
		l["riders"] = int(float(riders) * float((l["stations"] as Array).size()) / tot) if tot > 0.0 else 0
	for l in bus_lines:
		l["riders"] = int(float(riders) * float((l["stops"] as Array).size()) * 0.35 / tot) if (tot > 0.0 and l["ok"]) else 0

static func _fmt(n: int) -> String:
	var s := str(absi(n))
	var out := ""
	for i in range(s.length()):
		if i > 0 and (s.length() - i) % 3 == 0:
			out += ","
		out += s[i]
	return ("-" if n < 0 else "") + out

func _acc_building(b: Dictionary, acc: Dictionary) -> void:
	acc["happy_sum"] += b["happy"]
	acc["happy_n"] += 1
	acc["lv_sum"] += b["land_value"]
	acc["lv_n"] += 1
	acc["pop"] += b["residents"]
	acc["jobs"] += b["jobs"]
	var lvf := 1.0 + 0.35 * float(b["level"] - 1)
	match cat_of(b["type"]):
		"res":
			acc["r_base"] += b["residents"] * lvf
			acc["transit_pop"] += float(b["residents"]) * transit_access(b["pos"])
		"mixed":
			acc["r_base"] += b["residents"] * lvf
			acc["transit_pop"] += float(b["residents"]) * transit_access(b["pos"])
			acc["com_jobs"] += b["jobs"]
			acc["com_demand"] += 1.4 * b["fill"] * float(b["area_mul"]) * lvf
			acc["c_base"] += b["jobs"] * lvf
		"com":
			acc["com_jobs"] += b["jobs"]
			acc["com_demand"] += 3.2 * b["fill"] * float(b["area_mul"]) * lvf
			acc["c_base"] += b["jobs"] * lvf
		"off":
			acc["off_jobs"] += b["jobs"]
			acc["o_base"] += b["jobs"] * lvf
		"ind":
			acc["ind_jobs"] += b["jobs"]
			acc["ind_goods"] += 4.5 * b["fill"] * float(b["area_mul"]) * lvf
			acc["i_base"] += b["jobs"] * lvf

# ---------------------------------------------------------------------------
# Milestones & news
# ---------------------------------------------------------------------------
func _update_milestones(silent: bool) -> void:
	var pop: int = state["population"]
	while state["milestone"] < MILESTONES.size() - 1 and pop >= MILESTONES[state["milestone"] + 1]["pop"]:
		state["milestone"] += 1
		var m: Dictionary = MILESTONES[state["milestone"]]
		if not silent:
			state["treasury"] += m["reward"]
			push_news("마일스톤 달성: %s! 보상 ₩%d · 새 건물이 해금되었습니다." % [m["name"], m["reward"]], state["event_pos"], -1, "milestone")
			milestone_reached.emit(state["milestone"])

func push_news(text: String, pos: Vector3, bid: int, kind: String) -> void:
	news.push_front({"text": text, "pos": pos, "bid": bid, "kind": kind, "day": state["day"]})
	if news.size() > 30:
		news.pop_back()
	state["event_text"] = text
	state["event_pos"] = pos
	state["event_building_id"] = bid
	notify.emit(text, kind)

func _city_chatter(dt: float, p_ratio: float, w_ratio: float) -> void:
	if p_ratio < 0.98 or w_ratio < 0.98:
		_shortage_t += dt
		if _shortage_t > 6.0:
			_shortage_t = -30.0
			var b := _first_with_problem("power" if p_ratio < 0.98 else "water")
			if p_ratio < 0.98:
				push_news("[전력 부족] 발전소를 더 지어 주세요! 정전된 건물이 늘고 있습니다.", b.get("pos", state["event_pos"]), b.get("id", -1), "warn")
			else:
				push_news("[수도 부족] 취수장을 강가에 더 지어 주세요!", b.get("pos", state["event_pos"]), b.get("id", -1), "warn")
	else:
		_shortage_t = minf(0.0, _shortage_t + dt)
	_chatter_t -= dt
	if _chatter_t > 0.0:
		return
	_chatter_t = rng.randf_range(22.0, 38.0)
	if buildings.is_empty():
		return
	var pool: Array = []
	if state["traffic_flow"] < 0.72:
		pool.append("출근길 정체가 너무 심해요... 도로를 넓혀 주세요 #교통")
	if state["unemployment"] > 0.10:
		pool.append("일자리를 찾고 있어요. 산업·상업 지구가 더 필요해요 #구직")
	if state["tax_res"] > 0.12:
		pool.append("세금이 너무 높아요! 이사를 고민 중입니다 #세금")
	if state["demand_c"] > 0.6:
		pool.append("동네에 가게가 없어서 장보기가 힘들어요 #상업")
	if state["goods_ratio"] < 0.8:
		pool.append("가게 진열대가 텅 비었어요. 공장 물건이 부족하대요 #물류")
	if state["happiness"] > 0.82:
		pool.append("우리 도시 정말 살기 좋아요! 공원도 많고 깨끗해요 #행복")
	pool.append("오늘 날씨 최고! 강변 산책 중입니다 #%s" % state["city_name"])
	pool.append("새로 지은 건물들 덕분에 스카이라인이 멋져졌어요 #도시성장")
	var b: Dictionary = buildings[rng.randi_range(0, buildings.size() - 1)]
	push_news("@시민%d: %s" % [rng.randi_range(100, 999), pool[rng.randi_range(0, pool.size() - 1)]], b["pos"], b["id"], "chirp")

func _first_with_problem(p: String) -> Dictionary:
	for b in buildings:
		if (b["problems"] as Array).has(p):
			return b
	return {}

# ---------------------------------------------------------------------------
# Traffic agents
# ---------------------------------------------------------------------------
func target_vehicle_count() -> int:
	return clampi(12 + int(state["population"] / 55), 12, 240)

func _spawn_vehicle() -> bool:
	var nids := roads.nodes.keys()
	if nids.size() < 2:
		return false
	var a: int = nids[rng.randi_range(0, nids.size() - 1)]
	var b: int = nids[rng.randi_range(0, nids.size() - 1)]
	if a == b:
		return false
	var route := roads.find_route(a, b)
	if not route["found"] or route["segments"].is_empty():
		return false
	var v := {
		"id": _next_v_id,
		"is_truck": rng.randf() < 0.22,
		"color_idx": rng.randi_range(0, 8),
		"nodes": route["nodes"],
		"segs": route["segments"],
		"idx": 0,
		"seg_id": route["segments"][0],
		"forward": roads.segments[route["segments"][0]]["start_id"] == route["nodes"][0],
		"t": rng.randf(),
		"pos": Vector3.ZERO,
		"dir": Vector3.FORWARD
	}
	var pose := roads.sample_lane_pose(roads.segments[v["seg_id"]], v["t"], v["forward"])
	v["pos"] = pose["pos"]
	v["dir"] = pose["dir"]
	_next_v_id += 1
	vehicles.append(v)
	return true

func _spawn_initial_vehicles(count: int) -> void:
	for _i in range(count * 2):
		if vehicles.size() >= count:
			break
		_spawn_vehicle()

func _fix_vehicles() -> void:
	for i in range(vehicles.size() - 1, -1, -1):
		var v: Dictionary = vehicles[i]
		var ok := true
		for sid in v["segs"]:
			if not roads.segments.has(sid):
				ok = false
				break
		if not ok:
			vehicles.remove_at(i)

func _update_vehicles(dt: float) -> void:
	for seg in roads.segments.values():
		seg["traffic"] = 0.0
	var share: float = state["transit_share"]
	var target := int(float(target_vehicle_count()) * (1.0 - 0.5 * share))
	if vehicles.size() < target and rng.randf() < 0.3:
		_spawn_vehicle()
	elif vehicles.size() > target + 4:
		vehicles.pop_back()
	var nids := roads.nodes.keys()
	# Each simulated car stands for many trips; riders on transit take cars off the road
	var trip_weight := maxf(1.0, float(state["population"]) / maxf(1.0, float(vehicles.size()) * 35.0)) * (1.0 - 0.85 * share)
	for v in vehicles:
		_step_vehicle(v, dt, trip_weight, nids)
	for v in buses:
		_step_vehicle(v, dt, 2.0, nids)

func _step_vehicle(v: Dictionary, dt: float, trip_weight: float, nids: Array) -> void:
	if not roads.segments.has(v["seg_id"]):
		return
	var seg: Dictionary = roads.segments[v["seg_id"]]
	seg["traffic"] += trip_weight
	var spec: Dictionary = RoadNetwork.ROAD_SPECS[seg["type"]]
	var spd: float = spec["speed"] * maxf(0.30, 1.0 - seg["congestion"] * 0.45)
	if v.has("bus_line"):
		spd *= 0.7
	v["t"] += (spd * dt) / maxf(4.0, seg["length"])
	if v["t"] >= 1.0:
		v["t"] = 0.0
		v["idx"] += 1
		if v["idx"] >= v["segs"].size():
			if v.has("bus_line"):
				# Buses loop around their route forever
				v["idx"] = 0
				v["seg_id"] = v["segs"][0]
				if not roads.segments.has(v["seg_id"]):
					return
				seg = roads.segments[v["seg_id"]]
				v["forward"] = seg["start_id"] == v["nodes"][0]
			else:
				var cur_n: int = v["nodes"][v["nodes"].size() - 1]
				var tgt_n: int = nids[rng.randi_range(0, nids.size() - 1)]
				var r := roads.find_route(cur_n, tgt_n)
				if r["found"] and not r["segments"].is_empty():
					v["nodes"] = r["nodes"]
					v["segs"] = r["segments"]
					v["idx"] = 0
					v["seg_id"] = r["segments"][0]
					seg = roads.segments[v["seg_id"]]
					v["forward"] = seg["start_id"] == v["nodes"][0]
				else:
					v["idx"] = 0
					v["segs"] = [v["seg_id"]]
					v["nodes"] = [seg["end_id"] if v["forward"] else seg["start_id"], seg["start_id"] if v["forward"] else seg["end_id"]]
					v["forward"] = not v["forward"]
		else:
			v["seg_id"] = v["segs"][v["idx"]]
			if not roads.segments.has(v["seg_id"]):
				return
			seg = roads.segments[v["seg_id"]]
			v["forward"] = seg["start_id"] == v["nodes"][v["idx"]]
	var pose := roads.sample_lane_pose(seg, v["t"], v["forward"])
	v["pos"] = pose["pos"]
	v["dir"] = pose["dir"]
