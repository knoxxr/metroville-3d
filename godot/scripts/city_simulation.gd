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
signal scenario_finished(won: bool, text: String)
signal districts_changed
signal landscape_changed

const DAY_SECONDS: float = 40.0
const TICK: float = 1.0
const ONEWAY_COST := 300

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
	"res_high":  {"name": "아파트", "cost": 0, "upkeep": 0, "w": 17.5, "d": 17.5, "base_h": 16.0, "step_h": 7.5, "res": 78, "jobs": 0, "pow": -3.6, "wat": -3.8, "max_lvl": 5, "cat": "res", "far": 250, "cov": 0.17},
	"mixed":     {"name": "주상복합", "cost": 0, "upkeep": 0, "w": 21.0, "d": 21.0, "base_h": 14.0, "step_h": 7.5, "res": 52, "jobs": 32, "pow": -4.2, "wat": -3.8, "max_lvl": 4, "cat": "mixed", "far": 400, "cov": 0.24},
	"com_low":   {"name": "근린상가", "cost": 0, "upkeep": 0, "w": 13.5, "d": 13.5, "base_h": 7.5, "step_h": 2.5, "res": 0, "jobs": 22, "pow": -1.6, "wat": -1.2, "max_lvl": 3, "cat": "com", "far": 600, "cov": 0.60},
	"com_high":  {"name": "상가 빌딩", "cost": 0, "upkeep": 0, "w": 19.5, "d": 19.5, "base_h": 16.0, "step_h": 14.0, "res": 0, "jobs": 90, "pow": -5.0, "wat": -3.2, "max_lvl": 3, "cat": "com", "far": 800, "cov": 0.36},
	"office":    {"name": "오피스 빌딩", "cost": 0, "upkeep": 0, "w": 21.0, "d": 21.0, "base_h": 20.0, "step_h": 18.0, "res": 0, "jobs": 130, "pow": -5.6, "wat": -2.6, "max_lvl": 3, "cat": "off", "far": 1000, "cov": 0.30},
	"ind":       {"name": "공장·창고", "cost": 0, "upkeep": 0, "w": 21.0, "d": 26.0, "base_h": 10.0, "step_h": 2.5, "res": 0, "jobs": 36, "pow": -4.4, "wat": -3.4, "max_lvl": 3, "cat": "ind", "far": 400, "cov": 0.70},
	# Real-city towers (마천루): placed from map data with their real height and footprint (b["h_real"]);
	# capacity follows the floor area — about 35 m² per office job (lobbies, cores and plant floors included), 50 m² per resident
	"tower":     {"name": "초고층 오피스", "cost": 0, "upkeep": 0, "w": 40.0, "d": 40.0, "base_h": 150.0, "step_h": 0.0, "res": 0, "jobs": 1500, "pow": -40.0, "wat": -16.0, "max_lvl": 1, "cat": "off"},
	"tower_res": {"name": "초고층 주거", "cost": 0, "upkeep": 0, "w": 32.0, "d": 32.0, "base_h": 120.0, "step_h": 0.0, "res": 900, "jobs": 30, "pow": -30.0, "wat": -32.0, "max_lvl": 1, "cat": "res"},
	# Planned apartment complex (아파트 단지): placed as a site, developed by the market when housing demand is high
	"apt_complex": {"name": "아파트 단지", "cost": 0, "upkeep": 0, "w": 96.0, "d": 72.0, "base_h": 42.0, "step_h": 9.0, "res": 900, "jobs": 14, "pow": -34.0, "wat": -36.0, "max_lvl": 3, "cat": "res", "far": 250, "cov": 0.15, "ms": 3, "complex": true},
	# Environment & welfare (기피시설 have a NIMBY radius that lowers land value and happiness)
	"landfill":    {"name": "쓰레기 매립지", "cost": 6000, "upkeep": 90, "w": 62.0, "d": 50.0, "base_h": 6.0, "step_h": 0.0, "res": 0, "jobs": 12, "pow": -2.0, "wat": -1.0, "gar": 150.0, "gar_store": 7000.0, "nimby": 520.0, "ms": 0},
	# 적환장: compacts the city's waste into containers that leave by rail / barge (needs little room)
	"transfer_station": {"name": "쓰레기 적환장", "cost": 9000, "upkeep": 200, "w": 30.0, "d": 22.0, "base_h": 9.0, "step_h": 0.0, "res": 0, "jobs": 18, "pow": -3.0, "wat": -1.0, "gar": 160.0, "nimby": 220.0, "ms": 3},
	"incinerator": {"name": "자원회수시설 (소각장)", "cost": 42000, "upkeep": 520, "w": 36.0, "d": 28.0, "base_h": 24.0, "step_h": 0.0, "res": 0, "jobs": 30, "pow": 60.0, "wat": -4.0, "gar": 330.0, "nimby": 420.0, "ms": 3},
	"sewage":      {"name": "물재생센터 (하수처리장)", "cost": 12000, "upkeep": 180, "w": 50.0, "d": 40.0, "base_h": 7.0, "step_h": 0.0, "res": 0, "jobs": 20, "pow": -10.0, "wat": 0.0, "sew": 700.0, "nimby": 380.0, "ms": 3},
	"sewage_regional": {"name": "광역 물재생센터 (하수처리장)", "cost": 60000, "upkeep": 900, "w": 96.0, "d": 72.0, "base_h": 8.0, "step_h": 0.0, "res": 0, "jobs": 60, "pow": -40.0, "wat": 0.0, "sew": 3500.0, "nimby": 520.0, "ms": 5},
	"drain_pump":  {"name": "빗물펌프장", "cost": 6000, "upkeep": 120, "w": 18.0, "d": 14.0, "base_h": 9.0, "step_h": 0.0, "res": 0, "jobs": 6, "pow": -6.0, "wat": 0.0, "svc": "drain", "radius": 460.0, "ms": 2},
	"welfare":     {"name": "노인복지관", "cost": 8000, "upkeep": 200, "w": 22.0, "d": 18.0, "base_h": 10.0, "step_h": 0.0, "res": 0, "jobs": 18, "pow": -3.0, "wat": -2.0, "svc": "welfare", "radius": 380.0, "ms": 2},
	# Transit
	"metro_station": {"name": "지하철역", "cost": 14000, "upkeep": 420, "w": 16.0, "d": 11.0, "base_h": 5.5, "step_h": 0.0, "res": 0, "jobs": 12, "pow": -6.0, "wat": -1.0, "ms": 4, "transit": "metro"},
	"wind":      {"name": "풍력 발전기", "cost": 3200, "upkeep": 80, "w": 9.0, "d": 9.0, "base_h": 40.0, "step_h": 0.0, "res": 0, "jobs": 4, "pow": 90.0, "wat": 0.0, "ms": 0},
	"coal_plant": {"name": "화력 발전소", "cost": 11000, "upkeep": 240, "w": 32.0, "d": 26.0, "base_h": 26.0, "step_h": 0.0, "res": 0, "jobs": 28, "pow": 320.0, "wat": -4.0, "nimby": 340.0, "poll": 0.55, "ms": 0},
	"solar":     {"name": "태양광 발전소", "cost": 16000, "upkeep": 360, "w": 26.0, "d": 22.0, "base_h": 7.0, "step_h": 0.0, "res": 0, "jobs": 14, "pow": 420.0, "wat": 0.0, "ms": 2},
	"gas_plant": {"name": "LNG 복합발전소", "cost": 34000, "upkeep": 680, "w": 38.0, "d": 30.0, "base_h": 24.0, "step_h": 0.0, "res": 0, "jobs": 42, "pow": 950.0, "wat": -6.0, "nimby": 160.0, "poll": 0.16, "ms": 3},
	"ktx":       {"name": "KTX 고속철도역", "cost": 120000, "upkeep": 1400, "w": 70.0, "d": 34.0, "base_h": 18.0, "step_h": 0.0, "res": 0, "jobs": 180, "pow": -20.0, "wat": -6.0, "svc": "park", "radius": 900.0, "ms": 7, "tourism": 30, "boost": {"o": 0.15, "c": 0.08}},
	"convention": {"name": "컨벤션센터 (MICE)", "cost": 90000, "upkeep": 1100, "w": 60.0, "d": 44.0, "base_h": 22.0, "step_h": 0.0, "res": 0, "jobs": 240, "pow": -24.0, "wat": -8.0, "svc": "park", "radius": 600.0, "ms": 8, "tourism": 26, "boost": {"o": 0.12, "c": 0.12}},
	"ballpark":  {"name": "프로야구장", "cost": 80000, "upkeep": 900, "w": 90.0, "d": 90.0, "base_h": 26.0, "step_h": 0.0, "res": 0, "jobs": 120, "pow": -16.0, "wat": -10.0, "svc": "park", "radius": 1300.0, "ms": 7, "tourism": 34, "boost": {"c": 0.10}},
	"rail_museum": {"name": "철도박물관", "cost": 30000, "upkeep": 400, "w": 62.0, "d": 40.0, "base_h": 12.0, "step_h": 0.0, "res": 0, "jobs": 30, "pow": -6.0, "wat": -2.0, "svc": "park", "radius": 500.0, "ms": 3, "tourism": 20},
	"substation": {"name": "변전소 (한전 계통 수전)", "cost": 30000, "upkeep": 1600, "w": 40.0, "d": 32.0, "base_h": 12.0, "step_h": 0.0, "res": 0, "jobs": 6, "pow": 1500.0, "wat": 0.0, "nimby": 150.0, "ms": 3},
	"kwater":    {"name": "광역상수도 가압장·배수지", "cost": 25000, "upkeep": 1200, "w": 36.0, "d": 30.0, "base_h": 8.0, "step_h": 0.0, "res": 0, "jobs": 6, "pow": -10.0, "wat": 1500.0, "ms": 3},
	"market":    {"name": "전통시장", "cost": 9000, "upkeep": 150, "w": 40.0, "d": 28.0, "base_h": 8.0, "step_h": 0.0, "res": 0, "jobs": 45, "pow": -4.0, "wat": -2.0, "svc": "park", "radius": 320.0, "ms": 1, "tourism": 6},
	"community": {"name": "행정복지센터 (주민센터)", "cost": 6000, "upkeep": 140, "w": 22.0, "d": 18.0, "base_h": 13.0, "step_h": 0.0, "res": 0, "jobs": 16, "pow": -3.0, "wat": -2.0, "svc": "welfare", "radius": 420.0, "ms": 1},
	"library":   {"name": "공공도서관", "cost": 7000, "upkeep": 160, "w": 24.0, "d": 20.0, "base_h": 12.0, "step_h": 0.0, "res": 0, "jobs": 12, "pow": -3.0, "wat": -1.0, "svc": "edu", "radius": 300.0, "ms": 2},
	"cargo_terminal": {"name": "화물 터미널 (물류센터)", "cost": 18000, "upkeep": 260, "w": 46.0, "d": 34.0, "base_h": 11.0, "step_h": 0.0, "res": 0, "jobs": 60, "pow": -8.0, "wat": -2.0, "cargo": true, "ms": 2},
	"cargo_rail": {"name": "광역 화물철도역", "cost": 36000, "upkeep": 420, "w": 68.0, "d": 32.0, "base_h": 13.0, "step_h": 0.0, "res": 0, "jobs": 110, "pow": -14.0, "wat": -2.0, "cargo": true, "cargo_rail": true, "nimby": 200.0, "boost": {"i": 0.12}, "ms": 3},
	"seaport":   {"name": "국제 컨테이너 항만", "cost": 55000, "upkeep": 620, "w": 76.0, "d": 48.0, "base_h": 22.0, "step_h": 0.0, "res": 0, "jobs": 180, "pow": -18.0, "wat": -4.0, "cargo": true, "seaport": true, "waterfront": true, "nimby": 240.0, "tourism": 12, "boost": {"i": 0.14, "c": 0.08}, "ms": 4},
	"airport":   {"name": "국제·지역공항", "cost": 140000, "upkeep": 1650, "w": 116.0, "d": 56.0, "base_h": 24.0, "step_h": 0.0, "res": 0, "jobs": 320, "pow": -36.0, "wat": -12.0, "svc": "park", "radius": 1100.0, "airport": true, "nimby": 420.0, "poll": 0.25, "tourism": 52, "boost": {"o": 0.18, "c": 0.14}, "ms": 6},
	"reservoir": {"name": "배수지 (가압·저류)", "cost": 5000, "upkeep": 90, "w": 26.0, "d": 26.0, "base_h": 6.0, "step_h": 0.0, "res": 0, "jobs": 4, "pow": -3.0, "wat": 0.0, "reservoir": true, "ms": 1},
	"water":     {"name": "취수장", "cost": 4000, "upkeep": 120, "w": 14.0, "d": 14.0, "base_h": 10.0, "step_h": 0.0, "res": 0, "jobs": 8, "pow": -8.0, "wat": 520.0, "ms": 0},
	"fire":      {"name": "소방서", "cost": 7500, "upkeep": 200, "w": 17.0, "d": 15.0, "base_h": 12.0, "step_h": 0.0, "res": 0, "jobs": 20, "pow": -4.0, "wat": -4.0, "svc": "fire", "radius": 280.0, "ms": 1},
	"police":    {"name": "경찰서", "cost": 8000, "upkeep": 220, "w": 17.0, "d": 15.0, "base_h": 13.0, "step_h": 0.0, "res": 0, "jobs": 22, "pow": -4.0, "wat": -3.0, "svc": "police", "radius": 280.0, "ms": 2},
	"hospital":  {"name": "종합병원", "cost": 16000, "upkeep": 400, "w": 25.0, "d": 21.0, "base_h": 24.0, "step_h": 0.0, "res": 0, "jobs": 55, "pow": -10.0, "wat": -8.0, "svc": "health", "radius": 380.0, "ms": 1},
	"school":    {"name": "초등학교", "cost": 9500, "upkeep": 240, "w": 21.0, "d": 17.0, "base_h": 11.0, "step_h": 0.0, "res": 0, "jobs": 28, "pow": -5.0, "wat": -5.0, "svc": "edu", "radius": 260.0, "ms": 2},
	"university":{"name": "대학교", "cost": 32000, "upkeep": 700, "w": 32.0, "d": 26.0, "base_h": 20.0, "step_h": 0.0, "res": 0, "jobs": 90, "pow": -16.0, "wat": -12.0, "svc": "edu", "radius": 560.0, "ms": 4},
	"park":      {"name": "근린공원", "cost": 3600, "upkeep": 60, "w": 21.0, "d": 21.0, "base_h": 4.0, "step_h": 0.0, "res": 0, "jobs": 3, "pow": -0.5, "wat": -1.0, "svc": "park", "radius": 160.0, "ms": 0},
	"plaza":     {"name": "분수 광장", "cost": 4800, "upkeep": 80, "w": 24.0, "d": 24.0, "base_h": 4.0, "step_h": 0.0, "res": 0, "jobs": 4, "pow": -1.0, "wat": -2.0, "svc": "park", "radius": 210.0, "tourism": 4, "ms": 0},
	"sports_park": {"name": "생활체육공원", "cost": 8500, "upkeep": 140, "w": 38.0, "d": 28.0, "base_h": 6.0, "step_h": 0.0, "res": 0, "jobs": 8, "pow": -2.0, "wat": -2.0, "svc": "park", "radius": 300.0, "tourism": 6, "ms": 1},
	"botanical": {"name": "수목원 · 생태공원", "cost": 18000, "upkeep": 260, "w": 42.0, "d": 36.0, "base_h": 14.0, "step_h": 0.0, "res": 0, "jobs": 18, "pow": -3.0, "wat": -4.0, "svc": "park", "radius": 460.0, "tourism": 14, "ms": 3},
	"landmark":  {"name": "스카이타워 (랜드마크)", "cost": 60000, "upkeep": 800, "w": 26.0, "d": 26.0, "base_h": 112.0, "step_h": 0.0, "res": 0, "jobs": 140, "pow": -18.0, "wat": -10.0, "svc": "park", "radius": 420.0, "ms": 5}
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
const ROAD_MS := {0: 0, 1: 1, 2: 3, 3: 2, 4: 2, 5: 2, 6: 1}
const ZONE_MS := {1: 0, 3: 0, 6: 0, 7: 1, 2: 3, 4: 4, 8: 4, 5: 5}

const MILESTONES := [
	{"pop": 0,     "name": "자연부락",     "reward": 0},
	{"pop": 350,   "name": "마을(리)",     "reward": 10000},
	{"pop": 1100,  "name": "면 소재지",     "reward": 20000},
	{"pop": 2800,  "name": "읍",           "reward": 30000},
	{"pop": 6000,  "name": "시 승격",       "reward": 45000},
	{"pop": 12000, "name": "중견 도시",     "reward": 70000},
	{"pop": 24000, "name": "대도시(50만)", "reward": 110000},
	{"pop": 48000, "name": "광역시",       "reward": 200000},
	{"pop": 100000, "name": "특례시",      "reward": 320000},
	{"pop": 200000, "name": "메가시티",    "reward": 500000},
	{"pop": 500000, "name": "광역 대도시",  "reward": 900000},
	{"pop": 1000000, "name": "세계 도시",   "reward": 1500000}
]

const MAP_RES: int = 512
const MAP_CELL: float = 32.0
const MAP_KEYS := ["fire", "police", "health", "edu", "park", "poll", "lv", "metro", "bus", "drain", "welfare", "nimby", "hakwon"]
const MAP_IDX := {"fire": 0, "police": 1, "health": 2, "edu": 3, "park": 4, "poll": 5, "lv": 6, "metro": 7, "bus": 8, "drain": 9, "welfare": 10, "nimby": 11, "hakwon": 12}

# ---- Calendar, demographics, housing, environment (stage 3) ----
const DAYS_PER_MONTH: int = 4
const DAYS_PER_YEAR: int = 48
const START_YEAR: int = 2026
const DEMO_SPEED: float = 6.0             # demographic years per calendar year (keeps ageing visible in play)
const OLD_DAYS: int = 90                  # buildings older than this are 노후 (redevelopment candidates)
const PM_BASE := [32.0, 34.0, 38.0, 34.0, 27.0, 22.0, 16.0, 15.0, 15.0, 19.0, 26.0, 30.0]   # seasonal PM2.5 (Jan..Dec)
const SEASON_NAMES := ["겨울", "겨울", "봄", "봄", "봄", "여름", "여름", "여름", "가을", "가을", "가을", "겨울"]
# ---- City policies (정책): daily cost per 1,000 residents (minimum ₩60/day) ----
const POLICIES := {
	"recycling": {"name": "재활용 분리수거", "desc": "쓰레기 발생 25% 감소", "cost": 8, "ms": 1},
	"transit_free": {"name": "대중교통 통합 환승 할인", "desc": "대중교통 분담률 +12%p · 운임 수입 절반", "cost": 12, "ms": 3},
	"dust": {"name": "미세먼지 계절관리제", "desc": "지역 배출·고농도 미세먼지 40% 감소 · 산업 수요 감소", "cost": 14, "ms": 2},
	"birth": {"name": "출산·양육 지원금", "desc": "출산율 35% 상승", "cost": 18, "ms": 2},
	"public_housing": {"name": "공공임대주택 공급", "desc": "주거비 부담(PIR) 25% 완화 · 집값 상승 둔화", "cost": 16, "ms": 3},
	"greenbelt": {"name": "개발제한구역(그린벨트) 관리", "desc": "미세먼지 -3 · 행복도 상승 · 주거 수요 감소", "cost": 6, "ms": 1},
	"smart_signal": {"name": "스마트 신호 체계", "desc": "도로 혼잡 15% 감소", "cost": 10, "ms": 2},
	"edu_zone": {"name": "교육국제화특구", "desc": "학군 점수 +15% · 업무 수요 상승", "cost": 12, "ms": 3},
	"local_currency": {"name": "지역화폐 발행", "desc": "상업 수요 상승 · 상품 공급 원활", "cost": 12, "ms": 1},
	"redevelop_ease": {"name": "재건축 규제 완화", "desc": "재건축 기준 60일·행정비 면제 · 집값 +5%", "cost": 5, "ms": 4}
}

# ---- Bank (은행): loans repaid in equal daily instalments; the city's credit grade sets rates and limits ----
const LOANS := [
	{"id": "small", "name": "소액 운영자금 대출", "bank": "시민은행", "amount": 30000, "rate": 0.05, "days": 48, "ms": 0},
	{"id": "mid", "name": "기반시설 투자 대출", "bank": "도시개발은행", "amount": 120000, "rate": 0.07, "days": 96, "ms": 2},
	{"id": "large", "name": "대규모 도시개발 대출", "bank": "국가정책금융", "amount": 400000, "rate": 0.09, "days": 144, "ms": 4}
]
const CREDIT_GRADES := ["AAA", "AA", "A", "BBB", "BB", "B", "CCC"]

# ---- Scenarios (시나리오): goals are reach (>=, <=), keep (keep>=, keep<=: lose if broken) or end (checked when time is up) ----
const SCENARIOS := [
	{"id": "newtown", "name": "1기 신도시 건설", "base": "new", "days": 44, "money": 160000,
		"brief": "수도권 주택난을 해결하라! 빈 땅에 도로를 깔고 아파트 단지를 유치해 약 11개월 안에 인구 8,000명의 신도시를 만드세요.",
		"goals": [{"m": "population", "op": ">=", "v": 8000, "label": "인구 8,000명"}, {"m": "complexes", "op": ">=", "v": 2, "label": "입주한 아파트 단지 2곳"},
			{"m": "treasury", "op": "keep>=", "v": -20000, "label": "파산하지 않기 (자금 -₩20,000 이상)"}]},
	{"id": "monsoon", "name": "장마철 홍수 대비", "base": "demo", "month": 6, "days": 16, "survive": true,
		"brief": "올여름 기록적인 장마와 태풍이 예보되었습니다. 9월 말까지 강변 저지대를 지키세요. 빗물펌프장을 서둘러 지으세요!",
		"goals": [{"m": "drain_pumps", "op": ">=", "v": 6, "label": "빗물펌프장 6곳 이상"}, {"m": "sc_flooded", "op": "keep<=", "v": 8, "label": "침수 피해 건물 8동 이하"}]},
	{"id": "dust", "name": "미세먼지와의 전쟁", "base": "demo", "month": 3, "days": 12,
		"brief": "봄철 고농도 미세먼지로 시민들이 고통받고 있습니다. 3~5월 평균 초미세먼지를 낮추세요. (정책·대중교통·산업 이전)",
		"goals": [{"m": "pm_spring_avg", "op": "end<=", "v": 43, "label": "봄철(3~5월) 평균 초미세먼지 43㎍/㎥ 이하"},
			{"m": "population", "op": "keep>=", "v": 20000, "label": "인구 20,000명 유지"}]},
	{"id": "birth", "name": "저출산 극복 프로젝트", "base": "demo", "days": 32,
		"brief": "합계출산율이 0.8대까지 떨어졌습니다. 주거비 부담을 낮추고 학군·복지를 개선해 출산율 1.30을 달성하세요.",
		"goals": [{"m": "tfr", "op": ">=", "v": 1.30, "label": "합계출산율 1.30 이상"}, {"m": "treasury", "op": "keep>=", "v": -20000, "label": "파산하지 않기"}]},
	{"id": "renewal", "name": "노후 도시 재생", "base": "demo", "setup": "old", "days": 28,
		"brief": "준공 30년이 넘은 아파트와 주택이 도시를 뒤덮었습니다. 재건축·재개발로 도시를 되살리고 집값을 회복하세요.",
		"goals": [{"m": "old_buildings", "op": "<=", "v": 60, "label": "노후 건물 60동 이하"}, {"m": "house_price", "op": ">=", "v": 2600, "label": "평균 집값 평당 2,600만원 이상"},
			{"m": "population", "op": "keep>=", "v": 18000, "label": "인구 18,000명 유지"}]}
]

const TOWN_NAMES := ["새빛", "한솔", "푸른", "미래", "누리", "다솜", "해오름", "가온", "솔내", "별가람"]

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
const TILE_LIMITS := [9, 11, 13, 15, 18, 22, 28, 36, 46, 60, 120, 256]   # max owned tiles per milestone
const TILE_BASE_COST: int = 40000

var roads := RoadNetwork.new()
var zones := ZoneGrid.new()
var buildings: Array[Dictionary] = []
var vehicles: Array[Dictionary] = []
var districts := Districts.new()
var util := UtilityNet.new()
var fleet := ServiceFleet.new()
var sig_clock: float = 0.0          # drives the traffic-signal phases
var _sig_q: Dictionary = {}         # approach key -> [stopped cars, red-phase serial]
var signal_waits: int = 0           # cars currently waiting at red lights
signal utility_changed
var district_stats: Dictionary = {}   # district id -> {pop, jobs, buildings, happy, lv}
# Vehicle poses (lane position + heading) are exact every frame near pose_focus (the camera); farther away
# they refresh every 4th frame and the renderer's smoothing hides it. INF radius = always exact (tests/headless).
var pose_focus := Vector3.ZERO
var pose_near_r2: float = INF
var _pose_frame: int = 0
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
var planted_trees: Array = []        # {pos: Vector3, kind: int, scale: float, yaw: float}
var quays: Array = []                # {id: int, a: Vector3, b: Vector3, deck_h: float, water_side: float}
var _next_quay_id: int = 1

var state := {}

var _next_b_id: int = 1
var _next_v_id: int = 1
var _day_acc: float = 0.0
var _tick_acc: float = 0.0
var _maps_dirty: bool = true
var _maps_tick: int = -100   # tick count at the last map recompute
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
		"city_name": "한빛시",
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
		"n_child": 0.0, "n_work": 0.0, "n_old": 0.0,
		"fertility": 0.65,
		"births_day": 0.0,
		"pm25": 22.0, "pm_event": 0.0, "pm_event_days": 0,
		"flood_phase": "", "flood_t": 0.0, "flood_level": 0.0, "flood_peak": 0.0, "flood_hits": 0,
		"rain": 0.0, "snow": 0.0,
		"garbage_prod": 0.0, "garbage_cap": 0.0, "garbage_ratio": 1.0,
		"sewage_use": 0.0, "sewage_cap": 0.0, "sewage_untreated": 0.0,
		"house_price": 0.0, "market": 1.0, "pir": 0.0, "school_avg": 0.0,
		"price_history": [], "pm_history": [], "age_history": [],
		"old_buildings": 0,
		"env_grace": 0,
		"policies": {},
		"budgets": {},   # service -> funding 0.5..1.5 (absent = 100%)
		"upkeep_policy": 0,
		"svc_scale": 1.0, "outside_jobs": 0, "lot_scale": 1, "util_scale": 1.0, "garbage_export": 0.0, "import_cap": IMPORT_CAP, "res_density": 1.0, "job_density": 1.0,
		"upkeep_lines": 0, "util_nogrid": 0, "util_lowpress": 0, "power_grids": 0, "sewage_unserved": 0.0,
		"loans": [], "upkeep_loans": 0, "credit": 2, "missed": 0, "loans_taken": 0, "income_tourism": 0,
		"scenario": "", "sc_start": 0, "sc_bad": 0, "sc_done": {}, "sc_result": "", "sc_flooded": 0, "sc_pm_sum": 0.0, "sc_pm_n": 0,
		"transit_riders": 0,
		"income_transit": 0,
		"upkeep_transit": 0,
		"milestone": 0,
		"unlock_all": false,
		"transit_fare": 1.0,
		"sim_seed": 42,
		"uhi_delta": 0.0,
		"heatwave_days": 0,
		"outage_bid": -1,
		"outage_days": 0,
		"closed_road_sid": -1,
		"closed_road_days": 0,
		"aging_shock_days": 0,
		"income_toll": 0,
		"resilience_score": 100.0,
		"signal_opt": false,
		"bus_priority": false,
		"seaports": 0,
		"cargo_rails": 0,
		"airports": 0,
		"income_trade": 0,
		"freight_rail_share": 0.0,
		"active_event": {},
		"event_cooldown": 3,
		"peak_phase": "평시",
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
	districts.clear()
	util.clear()
	fleet.clear()
	buildings.clear()
	_b_index.clear()
	_b_grid.clear()
	TerrainField.reset_edits()
	planted_trees.clear()
	quays.clear()
	_next_quay_id = 1
	vehicles.clear()
	_traffic_segs.clear()
	_nids_cache.clear()
	_nids_sig = Vector2i(-1, -1)
	_congested_segs.clear()
	_road_upkeep_sig = Vector2i(-1, -1)
	_did_ver = -1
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
		# Through hills and valleys the motorway keeps a steady grade on bridges and in tunnels
		var dev := 0.0
		for k in range(1, 32):
			var u := float(k) / 32.0
			var p := a.lerp(b, u)
			dev = maxf(dev, absf(TerrainField.sample_height(p.x, p.z) - p.y))
		var elev := RoadNetwork.Elev.GRADE if dev > 12.0 else RoadNetwork.Elev.GROUND
		roads.add_segment(a, b, RoadNetwork.RoadType.SIX_LANE_HIGHWAY, null, 12.0, elev)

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
	state["city_name"] = "새빛시"
	state["treasury"] = START_MONEY
	state["time_hours"] = 8.0
	state["day"] = 9   # 1 March: the new city starts with the school year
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
	_instant_tick()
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
			elif p.x < cx - 80.0 and p.x > cx - 310.0 and absf(p.z - cz) < 165.0:
				# Compact downtown CBD core: offices & major retail concentrated near landmark/metro
				z = ZoneGrid.Zone.OFFICE if r < 0.32 else (ZoneGrid.Zone.COM_HIGH if r < 0.62 else (ZoneGrid.Zone.MIXED if r < 0.82 else ZoneGrid.Zone.RES_HIGH))
			elif p.x < cx - 60.0 and p.x > cx - 345.0:
				# Inner urban transition ring around CBD: low-rise shops + mid-rise apartments
				z = ZoneGrid.Zone.COM_LOW if r < 0.34 else (ZoneGrid.Zone.MIXED if r < 0.56 else (ZoneGrid.Zone.RES_HIGH if r < 0.78 else ZoneGrid.Zone.RES_MID))
			elif p.x < cx - 345.0:
				z = ZoneGrid.Zone.RES_LOW if r < 0.42 else (ZoneGrid.Zone.RES_MID if r < 0.70 else ZoneGrid.Zone.COM_LOW)
			elif p.x < cx + 280.0 and absf(p.z - cz) < 185.0:
				# East-bank residential & neighborhood commercial district
				z = ZoneGrid.Zone.RES_HIGH if r < 0.28 else (ZoneGrid.Zone.MIXED if r < 0.46 else (ZoneGrid.Zone.COM_LOW if r < 0.72 else (ZoneGrid.Zone.COM_HIGH if r < 0.84 else ZoneGrid.Zone.RES_MID)))
			else:
				z = ZoneGrid.Zone.RES_LOW if r < 0.44 else (ZoneGrid.Zone.RES_MID if r < 0.72 else ZoneGrid.Zone.COM_LOW)
			side_zone[key] = z
		zones.set_cell_zone(c, side_zone[key])

	_recompute_maps()
	_revalidate_bus_lines()
	# Instantly grow the existing districts
	for _pass in range(3):
		_grow_all_instant()
	var est_pop := 0
	for b in buildings:
		est_pop += int(b["cap_res"])
	state["population"] = est_pop
	for b in buildings:
		b["fill"] = 1.0
		b["lvl_progress"] = rng.randf_range(0.0, 0.9)   # stagger level-ups
		b["far_mult"] = 1.0 + 0.3 * minf(sample_map("metro", b["pos"]), 1.0)
		var lv := sample_map("lv", b["pos"])
		b["level"] = clampi(_target_level(b, lv) - rng.randi_range(0, 1), 1, BUILDING_SPECS[b["type"]].get("max_lvl", 1))
		_apply_level_stats(b)
	# Mixed building stock: some districts are decades old (재건축 candidates), complexes are new
	for b in buildings:
		if b["zoned"]:
			b["born"] = int(state["day"]) - (rng.randi_range(2, 30) if b["type"] == "apt_complex" else rng.randi_range(0, 170))
	_build_demo_environment(cx, cz)
	util.auto_link(self)
	state["market"] = 1.12
	_recompute_maps()
	_instant_tick()
	var pop0 := float(state["population"])
	state["n_child"] = pop0 * 0.12
	state["n_work"] = pop0 * 0.70
	state["n_old"] = pop0 * 0.18
	state["fertility"] = _fertility()
	_instant_tick()
	_instant_tick()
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

func _build_demo_environment(cx: float, cz: float) -> void:
	var jr := RandomNumberGenerator.new()
	jr.seed = 404
	var rc := TerrainField.river_center_x(cz + 900.0)
	for item in [["landfill", cx - 1150.0, cz - 520.0], ["incinerator", cx - 900.0, cz - 420.0], ["sewage", rc + 110.0, cz + 900.0],
			["sewage", rc + 120.0, cz + 1150.0], ["drain_pump", cx - 110.0, cz + 30.0],
			["drain_pump", cx + 200.0, cz + 250.0], ["welfare", cx - 420.0, cz - 60.0], ["welfare", cx + 420.0, cz + 60.0]]:
		for k in range(40):
			var ev := evaluate_placement(item[0], _h(item[1] + jr.randf_range(-80.0, 80.0) * float(k > 0), item[2] + jr.randf_range(-80.0, 80.0) * float(k > 0)), 0.0)
			if ev["valid"]:
				var b := _place_building_at(item[0], ev["pos"], ev["yaw"], 1, true)
				if item[0] == "landfill":
					b["fill_amt"] = 2600.0
				break

func _rebuild_all_zones(rows_hint: Dictionary = {}) -> void:
	zones.clear()
	for seg in roads.segments.values():
		zones.generate_for_segment(roads, seg, str(rows_hint.get(str(seg["id"]), "")))

# ---------------------------------------------------------------------------
# Roads
# ---------------------------------------------------------------------------
func road_cost(start_pos: Vector3, end_pos: Vector3, road_type: int, curve_mid = null, elev: int = 0) -> int:
	return roads.preview_cost(start_pos, end_pos, road_type, curve_mid, elev)

func build_road(start_pos: Vector3, end_pos: Vector3, road_type: int, curve_mid = null, elev: int = 0) -> Dictionary:
	if not is_road_unlocked(road_type):
		notify.emit("이 도로는 아직 잠겨 있습니다", "error")
		return {}
	var why := road_end_problem(start_pos, end_pos)
	if why != "":
		notify.emit(why, "error")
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

# A road may not end out on the river (a dead-end bridge); it must reach the far bank or an existing road
func road_end_problem(start_pos: Vector3, end_pos: Vector3) -> String:
	for p in [start_pos, end_pos]:
		if RoadNetwork.is_water(p) and roads.find_nearest_node(p, 12.0).is_empty() and roads.nearest_on_segments(p, 10.0).is_empty():
			return "강 위에서 도로를 끝낼 수 없습니다. 반대편 강변까지 이어 다리를 놓으세요"
	return ""

# ---------------------------------------------------------------------------
# Bank
# ---------------------------------------------------------------------------
static func loan_def(id: String) -> Dictionary:
	for l in LOANS:
		if l["id"] == id:
			return l
	return {}

func credit_grade() -> String:
	return CREDIT_GRADES[clampi(int(state["credit"]), 0, CREDIT_GRADES.size() - 1)]

func active_loan(id: String) -> Dictionary:
	for ln in state["loans"]:
		if str(ln["id"]) == id:
			return ln
	return {}

# Terms offered now (rate grows as the credit grade falls); "why" is non-empty if it can't be taken
func loan_offer(id: String) -> Dictionary:
	var d := loan_def(id)
	if d.is_empty():
		return {"why": "알 수 없는 대출 상품입니다"}
	var credit := int(state["credit"])
	var rate: float = float(d["rate"]) + 0.015 * float(maxi(0, credit - 2))
	var days: int = d["days"]
	var total := int(round(float(d["amount"]) * (1.0 + rate * float(days) / float(DAYS_PER_YEAR))))
	var why := ""
	if not active_loan(id).is_empty():
		why = "이미 이용 중인 상품입니다"
	elif not is_unlocked_ms(int(d["ms"])):
		why = "인구 %s명 달성 시 이용 가능" % MILESTONES[int(d["ms"])]["pop"]
	elif credit >= 5:
		why = "신용등급(%s)이 낮아 대출이 거절되었습니다" % credit_grade()
	elif credit >= 4 and id == "large":
		why = "신용등급 BBB 이상만 이용할 수 있습니다"
	return {"id": id, "name": d["name"], "bank": d["bank"], "amount": d["amount"], "rate": rate, "days": days,
		"total": total, "daily": int(ceil(float(total) / float(days))), "why": why}

func take_loan(id: String) -> String:
	var o := loan_offer(id)
	if o.get("why", "") != "":
		notify.emit(o["why"], "error")
		return o["why"]
	var loans: Array = state["loans"]
	loans.append({"id": id, "name": o["name"], "amount": o["amount"], "rate": o["rate"], "left": o["days"], "daily": o["daily"], "remain": o["total"]})
	state["treasury"] += int(o["amount"])
	state["loans_taken"] = int(state["loans_taken"]) + 1
	push_news("[은행] %s ₩%s 실행 · 연 %.1f%% · %d일 분할상환" % [o["name"], _fmt(int(o["amount"])), float(o["rate"]) * 100.0, int(o["days"])], state["event_pos"], -1, "info")
	_instant_tick()
	return ""

# Early repayment: the outstanding balance minus the interest not yet accrued (1% fee)
func payoff_amount(id: String) -> int:
	var ln := active_loan(id)
	if ln.is_empty():
		return 0
	var principal_left := float(ln["amount"]) * float(ln["left"]) / float(maxi(1, int(loan_def(id).get("days", 1))))
	return int(ceil(principal_left * 1.01))

func repay_loan(id: String) -> String:
	var ln := active_loan(id)
	if ln.is_empty():
		return "이용 중인 대출이 아닙니다"
	var cost := payoff_amount(id)
	if int(state["treasury"]) < cost:
		notify.emit("상환 자금이 부족합니다 (₩%s 필요)" % _fmt(cost), "error")
		return "상환 자금이 부족합니다 (₩%s 필요)" % _fmt(cost)
	state["treasury"] -= cost
	(state["loans"] as Array).erase(ln)
	push_news("[은행] %s 조기 상환 완료 (₩%s)" % [ln["name"], _fmt(cost)], state["event_pos"], -1, "info")
	_instant_tick()
	return ""

func total_debt() -> int:
	var s := 0
	for ln in state["loans"]:
		s += int(ln["remain"])
	return s

# Daily: instalments were paid with the day's budget; count down terms and track missed payments / credit
func _bank_day() -> void:
	var loans: Array = state["loans"]
	for ln in loans.duplicate():
		ln["left"] = int(ln["left"]) - 1
		ln["remain"] = maxi(0, int(ln["remain"]) - int(ln["daily"]))
		if int(ln["left"]) <= 0:
			loans.erase(ln)
			push_news("[은행] %s 상환을 모두 마쳤습니다" % ln["name"], state["event_pos"], -1, "milestone")
	if not loans.is_empty() and int(state["treasury"]) < 0:
		state["missed"] = int(state["missed"]) + 1
		if int(state["missed"]) % 4 == 1:
			push_news("[은행] 대출 상환이 연체되고 있습니다. 신용등급이 떨어질 수 있습니다.", state["event_pos"], -1, "warn")
	if week() == 1:   # monthly credit review
		_update_credit()

func _update_credit() -> void:
	var score := 2.0
	var tr := float(state["treasury"])
	var net := float(state["daily_net"])
	var debt := float(total_debt())
	var income := maxf(1.0, float(state["daily_income"]))
	score += clampf(debt / (income * 60.0), 0.0, 2.0)          # heavy debt relative to income
	score += 1.0 if net < 0.0 else -0.5                          # running a deficit
	score += 1.0 if tr < 0.0 else (-0.5 if tr > 150000.0 else 0.0)
	score += minf(float(state["missed"]) * 0.25, 2.0)
	var grade := clampi(int(round(score)), 0, CREDIT_GRADES.size() - 1)
	var old := int(state["credit"])
	# move at most one step per month
	grade = clampi(grade, old - 1, old + 1)
	if grade != old:
		state["credit"] = grade
		push_news("[은행] 도시 신용등급이 %s(으)로 %s" % [credit_grade(), "상향되었습니다" if grade < old else "하향되었습니다"], state["event_pos"], -1, "info" if grade < old else "warn")
	if int(state["missed"]) > 0 and tr >= 0.0:
		state["missed"] = maxi(0, int(state["missed"]) - 2)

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
	_instant_tick()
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
	_instant_tick()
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

func paint_zone_rect(a: Vector3, b: Vector3, zone: int) -> int:
	if not is_zone_unlocked(zone):
		return 0
	var mid := (a + b) * 0.5
	if not is_owned(a) and not is_owned(b) and not is_owned(mid):
		return 0
	var res := zones.paint_rect(a, b, zone)
	for bid in res["evicted"]:
		if _b_index.has(bid) and _b_index[bid]["zoned"]:
			_remove_building(bid, true)
	var cnt: int = int(res["count"])
	if cnt > 0:
		zones_changed.emit()
	return cnt

# Grid road block planner (Cities: Skylines 2 style orthogonal grid drag)
func plan_road_grid(a: Vector3, b: Vector3, road_type: int, elev: int = 0) -> Dictionary:
	var min_x := minf(a.x, b.x)
	var max_x := maxf(a.x, b.x)
	var min_z := minf(a.z, b.z)
	var max_z := maxf(a.z, b.z)
	var w := max_x - min_x
	var d := max_z - min_z
	if w > 480.0:
		if b.x >= a.x: max_x = min_x + 480.0
		else: min_x = max_x - 480.0
		w = 480.0
	if d > 480.0:
		if b.z >= a.z: max_z = min_z + 480.0
		else: min_z = max_z - 480.0
		d = 480.0
	var nx := clampi(int(round(w / 80.0)), 1, 5)
	var nz := clampi(int(round(d / 80.0)), 1, 5)
	var segs: Array = []        # [[Vector3, Vector3], ...]
	var polylines: Array = []   # Array[Array[Vector3]] for prefab preview
	var total_cost := 0
	var reason := ""
	if w < 32.0 or d < 32.0:
		reason = "최소 32m × 32m 이상 드래그하세요"
	else:
		var xs: Array[float] = []
		var zs: Array[float] = []
		for ix in range(nx + 1):
			xs.append(lerpf(min_x, max_x, float(ix) / float(nx)))
		for iz in range(nz + 1):
			zs.append(lerpf(min_z, max_z, float(iz) / float(nz)))
		var half_w := RoadNetwork.half_total_width(road_type)
		# Horizontal segments (cell by cell so intersections stitch cleanly)
		for iz in range(nz + 1):
			var z := zs[iz]
			var row_pts: Array[Vector3] = []
			for ix in range(nx):
				var p0 := Vector3(xs[ix], TerrainField.sample_height(xs[ix], z) + 0.25, z)
				var p1 := Vector3(xs[ix + 1], TerrainField.sample_height(xs[ix + 1], z) + 0.25, z)
				segs.append([p0, p1])
				total_cost += road_cost(p0, p1, road_type, null, elev)
				if ix == 0:
					row_pts.append(p0)
				row_pts.append(p1)
			polylines.append([row_pts, half_w])
		# Vertical segments
		for ix in range(nx + 1):
			var x := xs[ix]
			var col_pts: Array[Vector3] = []
			for iz in range(nz):
				var p0 := Vector3(x, TerrainField.sample_height(x, zs[iz]) + 0.25, zs[iz])
				var p1 := Vector3(x, TerrainField.sample_height(x, zs[iz + 1]) + 0.25, zs[iz + 1])
				segs.append([p0, p1])
				total_cost += road_cost(p0, p1, road_type, null, elev)
				if iz == 0:
					col_pts.append(p0)
				col_pts.append(p1)
			polylines.append([col_pts, half_w])
		if not is_road_unlocked(road_type):
			reason = "아직 해금되지 않은 도로입니다"
		elif not is_owned(Vector3(min_x, 0, min_z)) or not is_owned(Vector3(max_x, 0, max_z)):
			reason = "소유한 토지 안에서만 건설할 수 있습니다"
		elif int(state["treasury"]) < total_cost:
			reason = "자금 부족 (₩%d 필요)" % total_cost
	return {
		"valid": reason == "" and not segs.is_empty(),
		"reason": reason,
		"cost": total_cost,
		"nx": nx,
		"nz": nz,
		"w": w,
		"d": d,
		"segs": segs,
		"polylines": polylines,
		"rect": Rect2(min_x, min_z, w, d)
	}

func build_road_grid(a: Vector3, b: Vector3, road_type: int, elev: int = 0) -> Dictionary:
	var plan := plan_road_grid(a, b, road_type, elev)
	if not bool(plan["valid"]):
		if str(plan["reason"]) != "":
			notify.emit(str(plan["reason"]), "error")
		return {}
	var built := 0
	for pair in plan["segs"]:
		var res := build_road(pair[0], pair[1], road_type, null, elev)
		if not res.is_empty():
			built += 1
	if built > 0:
		notify.emit("격자 블록 도로 %d×%d (%d구간) 건설 완료" % [int(plan["nx"]), int(plan["nz"]), built], "info")
	return {"built": built, "nx": int(plan["nx"]), "nz": int(plan["nz"])}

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
		"far_mult": 1.0,
		"born": int(state.get("day", 1)),
		"fill_amt": 0.0,
		"hagwon": false,
		"price": 0.0,
		"school_q": 0.0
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
	if b.has("h_real"):
		# a real building: its mapped height and footprint set the floor area
		b["h"] = float(b["h_real"])
		var floor_area: float = float(b["w"]) * float(b["d"]) * 0.82 * maxf(1.0, floorf(b["h"] / 3.9))
		b["cap_res"] = int(floor_area / 50.0) if spec["res"] > 0 else 0
		b["cap_jobs"] = int(floor_area / (35.0 if spec["jobs"] >= 100 else 400.0))
		return
	var lvl: int = b["level"]
	var hm: float = b["hmul"] if b["zoned"] else 1.0
	var h_lvl: float = (spec["base_h"] + float(lvl - 1) * spec["step_h"]) * hm
	var fm: float = float(b.get("far_mult", 1.0))
	var did: int = int(b.get("did", 0))
	if did > 0:
		var ord_far: float = districts.ordinance(did, "far_cap")
		if absf(ord_far - 5.0) > 0.01:
			fm *= clampf(ord_far / 5.0, 0.35, 1.65)
	var h_cap := far_height_cap(b["type"], fm)
	if did > 0:
		var ord_h: float = districts.ordinance(did, "height_cap")
		if ord_h >= 15.0:
			h_cap = minf(h_cap, ord_h)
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
	b["cap_res"] = int(spec["res"] * am * (1.0 + float(lvl - 1) * rlv) * (0.6 + 0.4 * hm) * cap_mul * float(state.get("res_density", 1.0)))
	b["cap_jobs"] = int(spec["jobs"] * am * (1.0 + float(lvl - 1) * jlv) * (0.6 + 0.4 * hm) * cap_mul * float(state.get("job_density", 1.0)))

func _register(b: Dictionary) -> void:
	buildings.append(b)
	_b_index[b["id"]] = b
	var gk := Vector2i(int(floor(b["pos"].x / B_GRID)), int(floor(b["pos"].z / B_GRID)))
	if not _b_grid.has(gk):
		_b_grid[gk] = []
	_b_grid[gk].append(b)
	if _affects_maps(b):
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
func evaluate_placement(btype: String, cursor: Vector3, user_yaw: float, w_over: float = 0.0, d_over: float = 0.0, ignore_bid: int = -1, cost_over: int = -1) -> Dictionary:
	var spec: Dictionary = BUILDING_SPECS[btype]
	var w: float = spec["w"] if w_over <= 0.0 else w_over
	var d: float = spec["d"] if d_over <= 0.0 else d_over
	var cost: int = int(spec["cost"]) if cost_over < 0 else cost_over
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
	var res := {"pos": pos, "yaw": yaw, "valid": true, "reason": "", "snapped": snapped, "w": w, "d": d, "cost": cost}
	if ignore_bid < 0 and not is_building_unlocked(btype):
		res["valid"] = false
		res["reason"] = "인구 %s명 달성 시 해금" % MILESTONES[spec.get("ms", 0)]["pop"]
		return res
	if state["treasury"] < cost:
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
	var large_hub: bool = big or btype in ["seaport", "cargo_rail", "airport"]
	if hmax - hmin > (18.0 if large_hub else 9.0):
		res["valid"] = false; res["reason"] = "경사가 너무 급합니다"; return res
	for b in buildings_near(pos, Vector2(w, d).length() * 0.5 + 130.0):
		if int(b["id"]) == ignore_bid:
			continue
		var bp: Vector3 = b["pos"]
		var rr: float = (Vector2(w, d).length() + Vector2(b["w"], b["d"]).length()) * 0.5
		if Vector2(bp.x - pos.x, bp.z - pos.z).length() > rr:
			continue
		if _rects_overlap(pos, yaw, w, d, bp, b["yaw"], b["w"], b["d"], 5 if big else 3):
			res["valid"] = false; res["reason"] = "다른 건물과 겹칩니다"; return res
	if btype == "water" or bool(spec.get("waterfront", false)):
		var near_water := false
		var dists: Array = [30.0, 55.0, 85.0, 110.0] if bool(spec.get("waterfront", false)) else [25.0, 45.0, 70.0]
		for k in range(16):
			var ang := TAU * float(k) / 16.0
			for rdist in dists:
				if TerrainField.is_water(pos.x + cos(ang) * rdist, pos.z + sin(ang) * rdist):
					near_water = true
		if not near_water:
			res["valid"] = false
			res["reason"] = "해안·강변 근처에 지어야 합니다" if bool(spec.get("waterfront", false)) else "강·호숫가 근처에 지어야 합니다"
			return res
	return res

func place_service(btype: String, cursor: Vector3, user_yaw: float) -> bool:
	var ev := evaluate_placement(btype, cursor, user_yaw)
	if not ev["valid"]:
		notify.emit(ev["reason"], "error")
		return false
	var b := _place_building_at(btype, ev["pos"], ev["yaw"], 1, false)
	if b.is_empty():
		return false
	if not UtilityNet.exempt(b) and util.access_of(self, b).is_empty():
		# away from roads: lay the service lines to the nearest road (up to 600 m), otherwise warn
		var lc := util.link_building(self, b, 600.0)
		if lc > 0:
			state["treasury"] -= lc
			notify.emit("%s: 도로까지 송전선·상수도관 자동 연결 (₩%s)" % [BUILDING_SPECS[btype]["name"], _fmt(lc)], "info")
			utility_changed.emit()
		elif lc < 0:
			notify.emit("%s가 도로망과 떨어져 있습니다. 송전선·상수도관으로 연결하세요" % BUILDING_SPECS[btype]["name"], "error")
	_instant_tick()
	building_added.emit(b)
	zones_changed.emit()
	return true

# Relocate a ploppable service building for 20% of its build cost (Cities: Skylines style)
func can_relocate(b: Dictionary) -> bool:
	if b.is_empty() or bool(b.get("zoned", false)):
		return false
	var bt: String = str(b.get("type", ""))
	if bt == "apt_complex" or not BUILDING_SPECS.has(bt):
		return false
	return int(BUILDING_SPECS[bt].get("cost", 0)) > 0

func relocate_cost(b: Dictionary) -> int:
	if not can_relocate(b):
		return 0
	return maxi(200, int(round(float(BUILDING_SPECS[b["type"]]["cost"]) * 0.20)))

func evaluate_relocate(bid: int, cursor: Vector3, user_yaw: float) -> Dictionary:
	var b := get_building(bid)
	if not can_relocate(b):
		return {"pos": cursor, "yaw": user_yaw, "valid": false, "reason": "이전할 수 없는 건물입니다", "snapped": false, "w": 16.0, "d": 16.0, "cost": 0}
	return evaluate_placement(str(b["type"]), cursor, user_yaw, float(b["w"]), float(b["d"]), bid, relocate_cost(b))

func _move_building_record(b: Dictionary, new_pos: Vector3, new_yaw: float) -> void:
	var bid: int = int(b["id"])
	var old_gk := Vector2i(int(floor(b["pos"].x / B_GRID)), int(floor(b["pos"].z / B_GRID)))
	if _b_grid.has(old_gk):
		(_b_grid[old_gk] as Array).erase(b)
	for cid in b.get("cells", []):
		if zones.cells.has(cid) and zones.cells[cid]["bid"] == bid:
			zones.set_cell_bid(zones.cells[cid], -1)
	b["pos"] = new_pos
	b["yaw"] = new_yaw
	var new_gk := Vector2i(int(floor(new_pos.x / B_GRID)), int(floor(new_pos.z / B_GRID)))
	if not _b_grid.has(new_gk):
		_b_grid[new_gk] = []
	_b_grid[new_gk].append(b)
	var pad := 0.0 if bool(b.get("zoned", false)) else 2.0
	b["cells"] = zones.claim_rect(bid, new_pos, new_yaw, float(b["w"]) + pad, float(b["d"]) + pad)
	zones.version += 1
	_maps_dirty = true
	if str(b["type"]) == "metro_station":
		_transit_changed()
	building_updated.emit(b)

func relocate_building(bid: int, cursor: Vector3, user_yaw: float) -> bool:
	var b := get_building(bid)
	var ev := evaluate_relocate(bid, cursor, user_yaw)
	if not ev["valid"]:
		notify.emit(ev["reason"], "error")
		return false
	var cost: int = int(ev["cost"])
	state["treasury"] -= cost
	_move_building_record(b, ev["pos"], float(ev["yaw"]))
	if not UtilityNet.exempt(b) and util.access_of(self, b).is_empty():
		var lc := util.link_building(self, b, 600.0)
		if lc > 0:
			state["treasury"] -= lc
			utility_changed.emit()
	_instant_tick()
	zones_changed.emit()
	notify.emit("%s 이전 완료 (-₩%s)" % [BUILDING_SPECS[b["type"]]["name"], _fmt(cost)], "info")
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
	level_site(b)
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
	var ln := util.line_near(pos, 10.0)
	if not ln.is_empty():
		return remove_utility_line(int(ln["id"]))
	return false

# ---------------------------------------------------------------------------
# Utility lines (송전선 / 광역 상수도관)
# ---------------------------------------------------------------------------
func evaluate_utility_line(kind: String, a: Vector3, b: Vector3) -> Dictionary:
	var res := {"valid": true, "reason": "", "cost": 0, "a_to": "", "b_to": ""}
	if not UtilityNet.KINDS.has(kind):
		res["valid"] = false; res["reason"] = "알 수 없는 종류"; return res
	var ln := Vector2(a.x - b.x, a.z - b.z).length()
	res["cost"] = UtilityNet.line_cost(kind, a, b)
	res["a_to"] = util.endpoint_target(self, a, kind)
	res["b_to"] = util.endpoint_target(self, b, kind)
	if ln < 15.0:
		res["valid"] = false; res["reason"] = "너무 짧습니다"
	elif ln > UtilityNet.MAX_LEN:
		res["valid"] = false; res["reason"] = "최대 %.0fkm까지 한 번에 놓을 수 있습니다" % (UtilityNet.MAX_LEN / 1000.0)
	elif not is_owned(a) or not is_owned(b):
		res["valid"] = false; res["reason"] = "소유하지 않은 토지입니다"
	elif res["a_to"] == "" or res["b_to"] == "":
		res["valid"] = false; res["reason"] = "양 끝이 발전·취수 시설, 도로, 다른 %s 끝에 닿아야 합니다" % UtilityNet.KINDS[kind]["name"]
	elif int(state["treasury"]) < int(res["cost"]):
		res["valid"] = false; res["reason"] = "자금 부족"
	return res

func build_utility_line(kind: String, a: Vector3, b: Vector3) -> String:
	var ev := evaluate_utility_line(kind, a, b)
	if not ev["valid"]:
		notify.emit(ev["reason"], "error")
		return ev["reason"]
	state["treasury"] -= int(ev["cost"])
	a.y = TerrainField.sample_height(a.x, a.z)
	b.y = TerrainField.sample_height(b.x, b.z)
	util.add_line(kind, a, b)
	_instant_tick()
	utility_changed.emit()
	return ""

func remove_utility_line(id: int) -> bool:
	if not util.remove_line(id):
		return false
	_instant_tick()
	utility_changed.emit()
	return true

# ---------------------------------------------------------------------------
# Fires (dispatch & extinguish are done by the fire engines of the service fleet)
# ---------------------------------------------------------------------------
func ignite(b: Dictionary) -> void:
	b["status"] = "burning"
	b["burn_t"] = 0.0
	b.erase("fire_lost")
	b.erase("fire_unit")
	state["fires"] += 1
	var sent := fleet.dispatch_fire(self, b)
	if not sent:
		b["fire_lost"] = true
	push_news("[화재] %s에 불이 났습니다!%s" % [BUILDING_SPECS[b["type"]]["name"], " 소방차 출동!" if sent else " 출동할 수 있는 소방차가 없습니다."], b["pos"], b["id"], "warn")
	building_updated.emit(b)

# resp: seconds from the alarm to the engine's arrival. Faster engines save more of the building.
func extinguish_fire(b: Dictionary, resp: float) -> void:
	b["status"] = "active"
	b["fill"] = float(b["fill"]) * clampf(1.0 - resp / 70.0, 0.25, 0.9)
	b.erase("fire_unit")
	b.erase("fire_lost")
	push_news("소방차가 %d초 만에 도착해 화재를 진압했습니다." % int(resp), b["pos"], b["id"], "info")
	building_updated.emit(b)

# 일방통행: cycles two-way → one-way (along the road) → one-way (against) → two-way
func toggle_oneway(sid: int) -> int:
	if not roads.segments.has(sid):
		return 0
	var seg: Dictionary = roads.segments[sid]
	if seg.get("regional", false) or int(seg["type"]) == RoadNetwork.RoadType.SIX_LANE_HIGHWAY:
		notify.emit("고속도로는 일방통행으로 바꿀 수 없습니다", "error")
		return int(seg.get("oneway", 0))
	var nxt := {0: 1, 1: -1, -1: 0}[int(seg.get("oneway", 0))] as int
	return set_oneway(sid, nxt)

func set_oneway(sid: int, ow: int) -> int:
	if not roads.segments.has(sid):
		return 0
	if int(state["treasury"]) < ONEWAY_COST:
		notify.emit("자금이 부족합니다", "error")
		return int(roads.segments[sid].get("oneway", 0))
	state["treasury"] -= ONEWAY_COST
	roads.set_oneway(sid, ow)
	_revalidate_bus_lines()
	roads_changed.emit()
	return ow

# 교차로 신호 제어: auto → forced traffic lights → forced yield (no lights) → auto
func cycle_signal_mode(nid: int) -> int:
	if not roads.nodes.has(nid):
		return -1
	if not roads.can_control_signal(nid):
		notify.emit("3갈래 이상 지상 교차로에서만 신호를 바꿀 수 있습니다", "error")
		return -1
	var nxt := (roads.signal_mode(nid) + 1) % 3
	return set_signal_mode(nid, nxt)

func set_signal_mode(nid: int, mode: int) -> int:
	if not roads.can_control_signal(nid):
		return -1
	roads.set_signal_mode(nid, clampi(mode, 0, 2))
	_sig_q.clear()
	roads_changed.emit()
	return roads.signal_mode(nid)

func bulldoze_by_id(bid: int) -> bool:
	if not _b_index.has(bid):
		return false
	var b: Dictionary = _b_index[bid]
	if b["historical"]:
		notify.emit("역사 건물로 보호 중입니다", "error")
		return false
	_remove_building(bid, true)
	_instant_tick()
	return true

# Buildings whose centre lies within `r` (m) of `pos` (plus the rest of the boundary buckets), from a 128 m grid
const B_GRID := 128.0
var _b_grid: Dictionary = {}

func buildings_near(pos: Vector3, r: float) -> Array:
	var out: Array = []
	var x0 := int(floor((pos.x - r) / B_GRID))
	var x1 := int(floor((pos.x + r) / B_GRID))
	var z0 := int(floor((pos.z - r) / B_GRID))
	var z1 := int(floor((pos.z + r) / B_GRID))
	for gx in range(x0, x1 + 1):
		for gz in range(z0, z1 + 1):
			var k := Vector2i(gx, gz)
			if _b_grid.has(k):
				out.append_array(_b_grid[k])
	return out

# Apartment complexes sit on a levelled pad (the ground is graded around it)
func level_site(b: Dictionary) -> void:
	if BUILDING_SPECS[b["type"]].get("complex", false):
		TerrainField.level_rect(b["pos"], float(b["yaw"]), float(b["w"]), float(b["d"]), float(b["pos"].y), 24.0,
			func(x: float, z: float) -> bool: return roads.distance_to_roads(Vector3(x, 0.0, z), 12.0) < 12.0)

func _remove_building(bid: int, free_cells: bool) -> void:
	if not _b_index.has(bid):
		return
	var b: Dictionary = _b_index[bid]
	buildings.erase(b)
	_b_index.erase(bid)
	var gk := Vector2i(int(floor(b["pos"].x / B_GRID)), int(floor(b["pos"].z / B_GRID)))
	if _b_grid.has(gk):
		(_b_grid[gk] as Array).erase(b)
	for cid in b["cells"]:
		if zones.cells.has(cid) and zones.cells[cid]["bid"] == bid:
			zones.set_cell_bid(zones.cells[cid], -1)
	zones.version += 1
	if _affects_maps(b):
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
	for cid in zones.zoned_row0.keys():
		var c: Dictionary = zones.cells.get(cid, {})
		if c.is_empty() or int(c["bid"]) > 0 or int(c["zone"]) == ZoneGrid.Zone.NONE:
			continue
		var z: int = c["zone"]
		if not by_zone.has(z):
			by_zone[z] = []
		by_zone[z].append(c)
	_cand_cache = by_zone
	_cand_version = zones.version
	return by_zone

static func _pop_at(arr: Array, idx: int) -> void:
	if arr.size() <= 4000:
		arr.remove_at(idx)
		return
	var last := arr.size() - 1
	if idx != last:
		arr[idx] = arr[last]
	arr.pop_back()

func _try_grow(zone: int, cands: Array, instant: bool) -> Dictionary:
	var info: Dictionary = ZoneGrid.ZONE_INFO[zone]
	var fws: Array = info["fw"]
	var fds: Array = info["fd"]
	var tries := mini(cands.size(), 8)
	# real big-city maps build on wider lots (fewer, bigger buildings holding as many people)
	var ls := maxi(1, int(state.get("lot_scale", 1)))
	for _k in range(tries):
		var idx := rng.randi_range(0, cands.size() - 1)
		var c: Dictionary = cands[idx]
		if c["bid"] > 0:
			_pop_at(cands, idx)
			continue
		for vi in range(fws.size() * (2 if ls > 1 else 1)):
			var fw: int = fws[vi % fws.size()] * (ls if vi < fws.size() else 1)
			var fd: int = fds[vi % fds.size()]
			var fp := zones.footprint_from(c, fw, fd)
			if fp.is_empty():
				# try smaller depth
				fp = zones.footprint_from(c, fw, maxi(2, fd - 1)) if fd > 2 else []
				if not fp.is_empty():
					fd = maxi(2, fd - 1)
			if fp.is_empty():
				continue
			_pop_at(cands, idx)
			return _spawn_zoned(zone, fp, fw, fd, instant)
		# Narrow 1-cell-wide row houses / corner shops fill leftover frontage
		if zone == ZoneGrid.Zone.RES_LOW or zone == ZoneGrid.Zone.COM_LOW:
			var nfp := zones.footprint_from(c, 1, 2)
			if not nfp.is_empty():
				_pop_at(cands, idx)
				return _spawn_zoned(zone, nfp, 1, 2, instant)
		_pop_at(cands, idx)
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
		zones.set_cell_bid(c, b["id"])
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
	var bt: String = b["type"]
	var mx: int = BUILDING_SPECS[bt].get("max_lvl", 1)
	var pop: int = int(state.get("population", 0))
	var t := 1
	match cat_of(bt):
		"res", "mixed":
			var edu := sample_map("edu", b["pos"])
			if bt == "apt_complex":
				t = 1 + int(lv >= 40.0 and edu > 0.3) + int(lv >= 62.0 and edu > 0.5)
			elif bt == "res_high" or bt == "mixed":
				# Mid/high-rise residential towers scale with city size so small towns don't sprout instant high-rises
				t = 1 + int(lv >= 26.0) + int(lv >= 44.0 and pop >= 6000) + int(lv >= 60.0 and edu > 0.3 and pop >= 14000) + int(lv >= 76.0 and edu > 0.55 and pop >= 24000)
			else:
				t = 1 + int(lv >= 22.0) + int(lv >= 40.0) + int(lv >= 58.0 and edu > 0.3) + int(lv >= 76.0 and edu > 0.55)
		"com":
			if bt == "com_high":
				t = 1 + int(lv >= 38.0 and pop >= 8000) + int(lv >= 62.0 and pop >= 20000)
			else:
				t = 1 + int(lv >= 28.0) + int(lv >= 52.0)
		"off":
			t = 1 + int(lv >= 42.0 and pop >= 12000) + int(lv >= 66.0 and pop >= 24000)
		"ind":
			var e: float = state["edu_well"] + state["edu_high"]
			t = 1 + int(e > 0.30) + int(e > 0.48)
	var did: int = int(b.get("did", 0))
	if did > 0:
		if districts.policy_on(did, "height") or districts.policy_on(did, "heritage"):
			mx = mini(mx, 2)   # 경관지구 / 역사문화지구: no high-rise
		var ord_far: float = districts.ordinance(did, "far_cap")
		if ord_far < 2.2:
			mx = mini(mx, 2)
		elif ord_far >= 6.5 and t < mx:
			t += 1
	return clampi(t, 1, mx)

# Explains why a mid/high-rise building cannot upgrade yet due to city population / economic scale
func level_gate_hint(b: Dictionary) -> String:
	var bt: String = b["type"]
	var lvl: int = int(b["level"])
	var mx: int = BUILDING_SPECS[bt].get("max_lvl", 1)
	if lvl >= mx:
		return ""
	var pop: int = int(state.get("population", 0))
	var need := 0
	if bt == "com_high":
		need = 8000 if lvl == 1 else 20000
	elif bt == "office":
		need = 12000 if lvl == 1 else 24000
	elif bt == "res_high" or bt == "mixed":
		if lvl == 2: need = 6000
		elif lvl == 3: need = 14000
		elif lvl == 4: need = 24000
	if need > 0 and pop < need:
		return "고층 증축 조건: 도시 인구 %s명 이상 필요" % _fmt(need)
	return ""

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
	var px := pos.x
	var pz := pos.z
	var r2 := radius * radius
	var inv_r := 1.0 / radius
	var x0 := maxi(0, cgx - r_cells)
	var x1 := mini(MAP_RES, cgx + r_cells + 1)
	for gz in range(maxi(0, cgz - r_cells), mini(MAP_RES, cgz + r_cells + 1)):
		var dz := (float(gz) + 0.5) * MAP_CELL - pz
		var dz2 := dz * dz
		if dz2 > r2:
			continue
		var row_off := off + gz * MAP_RES
		for gx in range(x0, x1):
			var dx := (float(gx) + 0.5) * MAP_CELL - px
			var d2 := dx * dx + dz2
			if d2 > r2:
				continue
			var v := strength * minf((1.0 - sqrt(d2) * inv_r) * 1.6, 1.0)
			var i := row_off + gx
			_maps_buf[i] = minf(1.5, _maps_buf[i] + v) if additive else maxf(_maps_buf[i], v)

static func _affects_maps(b: Dictionary) -> bool:
	var t: String = b["type"]
	var sp: Dictionary = BUILDING_SPECS[t]
	return sp.has("svc") or t == "ind" or sp.has("nimby") or t == "incinerator" or bool(b.get("hagwon", false))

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
			_splat(key, bp, float(spec["radius"]) * float(state.get("svc_scale", 1.0)) * budget_reach(budget_cat(b["type"])), 1.0 if key != "park" else (0.7 if b["type"] == "park" else 1.0), key == "park")
		if b["type"] == "ind" and b["status"] == "active":
			_splat("poll", bp, 70.0 + 10.0 * float(b["level"]), 0.32 * _poll_mult(b), true)
		if spec.has("nimby") and b["status"] == "active":
			_splat("nimby", bp, spec["nimby"], 1.0, false)
		if b["type"] == "incinerator" and b["status"] == "active":
			_splat("poll", bp, 170.0, 0.22, true)
		if spec.has("poll") and b["status"] == "active":
			_splat("poll", bp, float(spec.get("nimby", 240.0)), float(spec["poll"]), true)
		if b.get("hagwon", false):
			_splat("hakwon", bp, 300.0, 0.55, true)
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
					+ 14.0 * minf(_maps_buf[7 * n2 + i], 1.0) + 5.0 * minf(_maps_buf[8 * n2 + i], 1.0) \
					+ 6.0 * minf(_maps_buf[12 * n2 + i], 1.0) - 20.0 * minf(_maps_buf[11 * n2 + i], 1.0)
				_maps_buf[6 * n2 + i] = clampf(v, 0.0, 100.0)
	_maps_dirty = false
	maps_version += 1

# ---------------------------------------------------------------------------
# Serialization (see SaveSystem for the file format & migrations)
# ---------------------------------------------------------------------------
const _B_KEYS := ["id", "type", "yaw", "level", "historical", "style", "w", "d", "h", "hmul", "area_mul", "cap_res", "cap_jobs",
	"residents", "jobs", "fill", "zoned", "status", "build_t", "problem_t", "abandon_t", "burn_t", "lvl_progress",
	"land_value", "happy", "has_power", "has_water", "has_goods", "name", "far_mult", "born", "fill_amt", "hagwon", "price", "school_q", "h_real", "decor"]

static func _enc(v):
	if v is Vector3:
		return {"__v3": [v.x, v.y, v.z]}
	if v is Vector2i:
		return {"__v2i": [v.x, v.y]}
	if v is Color:
		return {"__col": [v.r, v.g, v.b, v.a]}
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
		if v.has("__col"):
			return Color(float(v["__col"][0]), float(v["__col"][1]), float(v["__col"][2]), float(v["__col"][3]))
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
			if b.has(k):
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
	var trl: Array = []
	for tr in planted_trees:
		var p: Vector3 = tr["pos"]
		trl.append([snappedf(p.x, 0.1), snappedf(p.y, 0.1), snappedf(p.z, 0.1), int(tr["kind"]), snappedf(float(tr["scale"]), 0.01), snappedf(float(tr["yaw"]), 0.01)])
	var ql: Array = []
	for q in quays:
		var qa: Vector3 = q["a"]
		var qb: Vector3 = q["b"]
		ql.append([int(q["id"]), snappedf(qa.x, 0.1), snappedf(qa.y, 0.1), snappedf(qa.z, 0.1),
			snappedf(qb.x, 0.1), snappedf(qb.y, 0.1), snappedf(qb.z, 0.1), snappedf(float(q["deck_h"]), 0.1), float(q["water_side"])])
	var st := state.duplicate(true)
	var out := {
		"state": _enc(st),
		"roads": roads.to_dict(),
		"zones": zl,
		"zone_rows": zones.row_counts(roads),
		"buildings": bl,
		"next_b_id": _next_b_id,
		"tiles": tl,
		"districts": districts.to_dict(),
		"utility": util.to_dict(),
		"metro_lines": _enc_lines(metro_lines, true),
		"bus_lines": _enc_lines(bus_lines, false),
		"next_line_id": _next_line_id,
		"news": _enc(news.slice(0, 12)),
		"rng_seed": rng.seed,
		"rng_state": rng.state,
		"day_acc": _day_acc
	}
	if not trl.is_empty():
		out["trees"] = trl
	if not ql.is_empty():
		out["quays"] = ql
	var ted := TerrainField.export_edits()
	if not ted.is_empty():
		out["terrain_edits"] = ted
	return out

func _enc_lines(lines: Array, metro: bool) -> Array:
	var out: Array = []
	for l in lines:
		var col: Color = l["color"]
		var ca := [snappedf(col.r, 0.001), snappedf(col.g, 0.001), snappedf(col.b, 0.001)]
		if metro:
			out.append({"id": l["id"], "num": l["num"], "name": l["name"], "color": ca, "stations": (l["stations"] as Array).duplicate()})
		elif not l["open"]:
			var sp: Array = []
			for p in l["stops"]:
				sp.append([p.x, p.y, p.z])
			var rec := {"id": l["id"], "num": l["num"], "cls": l["cls"], "name": l["name"], "color": ca, "stops": sp}
			if int(l.get("buses_override", 0)) > 0:
				rec["buses_override"] = int(l["buses_override"])
			out.append(rec)
	return out

func load_dict(d: Dictionary) -> void:
	_clear_all()
	_reset_state()
	var st: Dictionary = _dec(d.get("state", {}))
	var pre_env: bool = not st.has("garbage_prod")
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
	districts.from_dict(d.get("districts", {}))
	for t in d.get("tiles", []):
		owned_tiles[Vector2i(int(t[0]), int(t[1]))] = true
	_rebuild_all_zones(d.get("zone_rows", {}))
	for z in d.get("zones", []):
		var c := zones.cell_at(Vector3(z[0], 0.0, z[1]))
		if not c.is_empty():
			zones.set_cell_zone(c, int(z[2]))
	for e in d.get("buildings", []):
		var b := _make_building(e["type"], Vector3(e["pos"][0], e["pos"][1], e["pos"][2]), float(e["yaw"]), int(e["level"]))
		for k in _B_KEYS:
			if e.has(k):
				b[k] = e[k]
		if not e.has("born"):
			# Saves before v1.3 had no construction dates: spread them so redevelopment has candidates
			b["born"] = int(state["day"]) - 18 * int(e["level"]) - int(e["id"]) % 40
		for k in ["id", "level", "style", "cap_res", "cap_jobs", "residents", "jobs", "born"]:
			b[k] = int(b[k])
		b["pos"] = Vector3(e["pos"][0], e["pos"][1], e["pos"][2])
		b["problems"] = [] as Array[String]
		_register(b)
		var pad := 0.0 if b["zoned"] else 2.0
		b["cells"] = zones.claim_rect(b["id"], b["pos"], b["yaw"], float(b["w"]) + pad, float(b["d"]) + pad)
		level_site(b)
	_next_b_id = int(d.get("next_b_id", buildings.size() + 1))
	_next_line_id = int(d.get("next_line_id", 1))
	for e in d.get("metro_lines", []):
		var num := int(e.get("num", 1))
		var st_ids: Array[int] = []
		for bid in e.get("stations", []):
			if _b_index.has(int(bid)):
				st_ids.append(int(bid))
		var mc: Color = METRO_COLORS[(num - 1) % METRO_COLORS.size()]
		if e.has("color") and (e["color"] as Array).size() >= 3:
			mc = Color(float(e["color"][0]), float(e["color"][1]), float(e["color"][2]))
		metro_lines.append({"id": int(e["id"]), "num": num, "name": e.get("name", "%d호선" % num), "color": mc, "stations": st_ids, "riders": 0})
	for e in d.get("bus_lines", []):
		var cls := int(e.get("cls", 0))
		var stops: Array[Vector3] = []
		for p in e.get("stops", []):
			stops.append(Vector3(p[0], p[1], p[2]))
		var bc: Color = BUS_COLORS[cls % BUS_COLORS.size()]
		if e.has("color") and (e["color"] as Array).size() >= 3:
			bc = Color(float(e["color"][0]), float(e["color"][1]), float(e["color"][2]))
		var bl := {"id": int(e["id"]), "num": int(e.get("num", 100)), "cls": cls, "name": e.get("name", "버스"), "color": bc,
			"stops": stops, "nodes": [], "segs": [], "length": 0.0, "ok": false, "open": false, "riders": 0}
		if int(e.get("buses_override", 0)) > 0:
			bl["buses_override"] = clampi(int(e["buses_override"]), 1, 16)
		bus_lines.append(bl)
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
	if pre_env:
		# Cities saved before v1.3 get two months to build garbage & sewage facilities
		state["env_grace"] = int(state["day"]) + 2 * DAYS_PER_MONTH
		state["n_child"] = 0.0
		state["n_work"] = 0.0
		state["n_old"] = 0.0
	if d.has("utility"):
		util.from_dict(d["utility"])
	else:
		util.auto_link(self)   # saves before v1.8: tie remote plants to the road grid
	if d.has("terrain_edits"):
		TerrainField.apply_edits(d["terrain_edits"])
	for e in d.get("trees", []):
		if e is Array and e.size() >= 6:
			planted_trees.append({"pos": Vector3(float(e[0]), float(e[1]), float(e[2])), "kind": int(e[3]), "scale": float(e[4]), "yaw": float(e[5])})
	for e in d.get("quays", []):
		if e is Array and e.size() >= 9:
			var qid := int(e[0])
			_next_quay_id = maxi(_next_quay_id, qid + 1)
			quays.append({"id": qid, "a": Vector3(float(e[1]), float(e[2]), float(e[3])), "b": Vector3(float(e[4]), float(e[5]), float(e[6])),
				"deck_h": float(e[7]), "water_side": float(e[8])})
	_recompute_maps()
	_spawn_initial_vehicles(mini(target_vehicle_count(), 120))
	_instant_tick()
	if pre_env:
		push_news("v1.3 업데이트: 쓰레기(매립지·소각장)와 하수(물재생센터) 처리 시설이 필요합니다. 2개월 유예 기간 동안 준비하세요.", state["event_pos"], -1, "milestone")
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
		var rsp: Dictionary = RoadNetwork.ROAD_SPECS[sg["type"]]
		if not rsp["sidewalks"] or rsp.get("ped_only", false) or int(sg.get("elev", 0)) != 0 or sg["is_bridge"]:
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
		return "보도가 있는 도로(2·4차선·버스전용) 위를 클릭하세요"
	var stops: Array = l["stops"]
	if stops.size() > 0:
		var prev: Vector3 = stops[stops.size() - 1]
		if prev.distance_to(sn["road_pos"]) < 100.0:
			return "정류장 간격이 너무 짧습니다 (최소 100m)"
		var a := _bus_stop_node(prev)
		var b := _bus_stop_node(sn["road_pos"])
		if a != b and not roads.find_route(a, b, "bus")["found"]:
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

const LINE_PALETTE := [
	Color(0.10, 0.42, 0.85), Color(0.16, 0.72, 0.36), Color(0.95, 0.48, 0.12), Color(0.20, 0.70, 0.90),
	Color(0.58, 0.32, 0.82), Color(0.85, 0.22, 0.24), Color(0.75, 0.56, 0.16), Color(0.92, 0.35, 0.62),
	Color(0.24, 0.58, 0.52), Color(0.45, 0.78, 0.22), Color(0.72, 0.36, 0.22), Color(0.32, 0.42, 0.62)
]

func _bus_count(l: Dictionary) -> int:
	if not l["ok"]:
		return 0
	var ov := int(l.get("buses_override", 0))
	if ov > 0:
		return clampi(ov, 1, 16)
	var base := clampi(int(float(l["length"]) / 900.0) + 1, 2, 10)
	return clampi(int(round(float(base) * budget_eff("transit"))), 1, 14)

func line_bus_count(l: Dictionary) -> int:
	return _bus_count(l)

func metro_rename_line(lid: int, new_name: String) -> bool:
	var l := find_line(metro_lines, lid)
	var nm := new_name.strip_edges()
	if l.is_empty() or nm == "":
		return false
	l["name"] = nm.substr(0, 24)
	_transit_changed()
	return true

func metro_set_color(lid: int, col: Color) -> bool:
	var l := find_line(metro_lines, lid)
	if l.is_empty():
		return false
	l["color"] = col
	_transit_changed()
	return true

func bus_rename_line(lid: int, new_name: String) -> bool:
	var l := find_line(bus_lines, lid)
	var nm := new_name.strip_edges()
	if l.is_empty() or nm == "":
		return false
	l["name"] = nm.substr(0, 24)
	_transit_changed()
	return true

func bus_set_color(lid: int, col: Color) -> bool:
	var l := find_line(bus_lines, lid)
	if l.is_empty():
		return false
	l["color"] = col
	_respawn_buses()
	_transit_changed()
	return true

func bus_set_count(lid: int, count: int) -> int:
	var l := find_line(bus_lines, lid)
	if l.is_empty():
		return 0
	if count <= 0:
		l.erase("buses_override")
	else:
		l["buses_override"] = clampi(count, 1, 16)
	_respawn_buses()
	_transit_changed()
	_instant_tick()
	return _bus_count(l)

func line_daily_upkeep(l: Dictionary, is_metro: bool) -> int:
	if is_metro:
		return int(round(metro_line_length(l) / 10.0 * METRO_TRACK_UPKEEP_10M * budget("transit")))
	if not l["ok"]:
		return 0
	return int(round(float(_bus_count(l) * BUS_UPKEEP) * budget("transit")))

func line_focus_pos(l: Dictionary, is_metro: bool) -> Vector3:
	if is_metro:
		var sts: Array = l["stations"]
		if not sts.is_empty():
			var b := get_building(int(sts[sts.size() / 2]))
			if not b.is_empty():
				return b["pos"]
	else:
		var stops: Array = l["stops"]
		if not stops.is_empty():
			return stops[stops.size() / 2]
	return Vector3(TerrainField.WORLD_CENTER, 24.0, TerrainField.WORLD_CENTER)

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
		var r := roads.find_route(a, b, "bus")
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
			var v := {"id": _next_v_id, "is_truck": false, "color_idx": 0, "lane": -1, "bus_line": l["id"], "bus_color": l["color"],
				"nodes": l["nodes"], "segs": segs, "idx": idx, "seg_id": sid,
				"forward": roads.segments[sid]["start_id"] == l["nodes"][idx], "t": 0.0, "pos": Vector3.ZERO, "dir": Vector3.FORWARD}
			_next_v_id += 1
			var pose := roads.sample_lane_pose(roads.segments[sid], 0.0, v["forward"], -1)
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

func _transit_base_upkeep() -> float:
	var up := 0.0
	for l in metro_lines:
		up += metro_line_length(l) / 10.0 * METRO_TRACK_UPKEEP_10M
	for l in bus_lines:
		if l["ok"]:
			var n_bus: int = int(l["buses_override"]) if int(l.get("buses_override", 0)) > 0 else clampi(int(float(l["length"]) / 900.0) + 1, 2, 10)
			up += float(n_bus * BUS_UPKEEP)
	return up

func transit_upkeep() -> int:
	return int(_transit_base_upkeep() * budget("transit"))

# ---------------------------------------------------------------------------
# Scenarios
# ---------------------------------------------------------------------------
static func scenario_def(id: String) -> Dictionary:
	for sc in SCENARIOS:
		if sc["id"] == id:
			return sc
	return {}

func start_scenario(id: String) -> void:
	var sc := scenario_def(id)
	if sc.is_empty():
		return
	if sc["base"] == "new":
		new_city()
	else:
		reset_and_build_demo()
	if sc.has("month"):
		var base := (int(state["day"]) - 1) / DAYS_PER_YEAR * DAYS_PER_YEAR
		state["day"] = base + (int(sc["month"]) - 1) * DAYS_PER_MONTH + 1
	if sc.has("money"):
		state["treasury"] = int(sc["money"])
	if sc.get("setup", "") == "old":
		for b in buildings:
			if b["zoned"]:
				b["born"] = int(state["day"]) - rng.randi_range(100, 220)
		state["market"] = 0.92
	if sc["base"] == "demo":
		state["unlock_all"] = false
		state["milestone"] = 0
		_update_milestones(true)
	state["scenario"] = id
	state["sc_start"] = int(state["day"])
	state["sc_done"] = {}
	state["sc_result"] = ""
	state["sc_flooded"] = 0
	state["sc_pm_sum"] = 0.0
	state["sc_pm_n"] = 0
	state["city_name"] = sc["name"]
	_instant_tick()
	push_news("[시나리오] %s — %s" % [sc["name"], sc["brief"]], state["event_pos"], -1, "milestone")
	world_changed.emit()

func scenario_days_left() -> int:
	var sc := scenario_def(state["scenario"])
	if sc.is_empty():
		return 0
	return maxi(0, int(sc["days"]) - (int(state["day"]) - int(state["sc_start"])))

func scenario_metric(m: String) -> float:
	match m:
		"population": return float(state["population"])
		"treasury": return float(state["treasury"])
		"tfr": return fertility_tfr()
		"old_buildings": return float(state["old_buildings"])
		"house_price": return float(state["house_price"])
		"sc_flooded": return float(state["sc_flooded"])
		"pm_spring_avg": return float(state["sc_pm_sum"]) / float(state["sc_pm_n"]) if int(state["sc_pm_n"]) > 0 else float(state["pm25"])
		"complexes", "drain_pumps":
			var t := "apt_complex" if m == "complexes" else "drain_pump"
			var n := 0
			for b in buildings:
				if b["type"] == t and b["status"] == "active":
					n += 1
			return float(n)
	return 0.0

# Returns per-goal status for the HUD: [{label, value, target, state: "done"|"ok"|"pending"|"failed"}]
func scenario_status() -> Array:
	var out: Array = []
	var sc := scenario_def(state["scenario"])
	if sc.is_empty():
		return out
	var done: Dictionary = state["sc_done"]
	for i in range(sc["goals"].size()):
		var g: Dictionary = sc["goals"][i]
		var v := scenario_metric(g["m"])
		var op: String = g["op"]
		var ok := (v >= float(g["v"])) if op.ends_with(">=") else (v <= float(g["v"]))
		var st := "pending"
		if op.begins_with("keep"):
			st = "ok" if ok else "failed"
		elif op.begins_with("end"):
			st = "ok" if ok else "pending"
		else:
			st = "done" if (ok or done.has(str(i))) else "pending"
		out.append({"label": g["label"], "value": v, "target": float(g["v"]), "state": st})
	return out

func _scenario_tick() -> void:
	if state["scenario"] == "" or state["sc_result"] != "":
		return
	var sc := scenario_def(state["scenario"])
	if sc.is_empty():
		return
	var st := scenario_status()
	var done: Dictionary = state["sc_done"]
	var all_reach := true
	var has_end := false
	for i in range(st.size()):
		var g: Dictionary = st[i]
		var op: String = sc["goals"][i]["op"]
		if g["state"] == "done" and not done.has(str(i)):
			done[str(i)] = true
			push_news("[목표 달성] %s" % g["label"], state["event_pos"], -1, "milestone")
		if g["state"] == "failed":
			# Keep-goals must be broken for a sustained period (ignores one-tick dips)
			state["sc_bad"] = int(state["sc_bad"]) + 1
			if int(state["sc_bad"]) >= 12:
				_finish_scenario(false, "실패: %s 조건을 지키지 못했습니다." % g["label"])
			return
		if not op.begins_with("keep") and not op.begins_with("end") and g["state"] != "done":
			all_reach = false
		if op.begins_with("end"):
			has_end = true
	state["sc_bad"] = 0
	var time_up := scenario_days_left() <= 0
	var must_wait: bool = has_end or sc.get("survive", false)
	if all_reach and not must_wait:
		_finish_scenario(true, "모든 목표를 달성했습니다! (%d일 소요)" % (int(state["day"]) - int(state["sc_start"])))
	elif time_up:
		var end_ok := true
		for i in range(st.size()):
			if str(sc["goals"][i]["op"]).begins_with("end") and st[i]["state"] != "ok":
				end_ok = false
		if all_reach and end_ok:
			_finish_scenario(true, "기간 내 모든 목표를 지켜냈습니다!")
		else:
			_finish_scenario(false, "시간이 다 되었습니다. 목표를 모두 달성하지 못했습니다.")

func _finish_scenario(won: bool, text: String) -> void:
	state["sc_result"] = "win" if won else "lose"
	push_news("[시나리오 %s] %s" % ["성공" if won else "실패", text], state["event_pos"], -1, "milestone")
	scenario_finished.emit(won, text)

func end_scenario() -> void:
	state["scenario"] = ""
	state["sc_result"] = ""

# ---------------------------------------------------------------------------
# Policies
# ---------------------------------------------------------------------------
func policy(k: String) -> bool:
	return (state["policies"] as Dictionary).get(k, false)

func policy_cost(k: String) -> int:
	return maxi(60, int(float(POLICIES[k]["cost"]) * float(state["population"]) / 1000.0))

func set_policy(k: String, on: bool) -> bool:
	if on and not is_unlocked_ms(POLICIES[k]["ms"]):
		notify.emit("인구 %s명 달성 시 시행할 수 있습니다" % MILESTONES[POLICIES[k]["ms"]]["pop"], "error")
		return false
	var p: Dictionary = state["policies"]
	if on:
		p[k] = true
		push_news("[정책] %s 시행 — %s" % [POLICIES[k]["name"], POLICIES[k]["desc"]], state["event_pos"], -1, "info")
	else:
		p.erase(k)
		push_news("[정책] %s 폐지" % POLICIES[k]["name"], state["event_pos"], -1, "info")
	_instant_tick()
	return true

func old_days() -> int:
	return 60 if policy("redevelop_ease") else OLD_DAYS

# ---------------------------------------------------------------------------
# Service budgets (예산 배정): each service can be funded at 50–150%.
# Upkeep scales linearly with the budget; output / capacity / fleet with budget^0.7 (overfunding has
# diminishing returns, underfunding saves more than it loses) and coverage radius with √budget (area ∝ budget).
# ---------------------------------------------------------------------------
const BUDGET_KEYS := ["power", "water", "garbage", "fire", "police", "health", "edu", "transit"]
const BUDGET_NAMES := {"power": "전력", "water": "상하수도", "garbage": "쓰레기", "fire": "소방", "police": "치안",
	"health": "의료·복지", "edu": "교육", "transit": "대중교통"}
const BUDGET_MIN := 0.5
const BUDGET_MAX := 1.5
const _SVC_BUDGET := {"fire": "fire", "police": "police", "health": "health", "welfare": "health", "edu": "edu", "drain": "water"}
static var _bcat_cache: Dictionary = {}

# Budget category of a building type ("" = not budgeted: zoned buildings, parks & landmarks)
static func budget_cat(btype: String) -> String:
	if _bcat_cache.has(btype):
		return _bcat_cache[btype]
	var sp: Dictionary = BUILDING_SPECS.get(btype, {})
	var c := ""
	if sp.has("gar"):
		c = "garbage"
	elif sp.has("svc"):
		c = _SVC_BUDGET.get(sp["svc"], "")
	elif float(sp.get("pow", 0.0)) > 0.0:
		c = "power"
	elif float(sp.get("wat", 0.0)) > 0.0 or sp.has("sew") or sp.get("reservoir", false):
		c = "water"
	elif sp.get("transit", "") != "":
		c = "transit"
	_bcat_cache[btype] = c
	return c

func budget(cat: String) -> float:
	if cat == "":
		return 1.0
	return clampf(float((state["budgets"] as Dictionary).get(cat, 1.0)), BUDGET_MIN, BUDGET_MAX)

func budget_eff(cat: String) -> float:
	return pow(budget(cat), 0.7)

func budget_reach(cat: String) -> float:
	return sqrt(budget(cat))

func set_budget(cat: String, v: float) -> void:
	if not BUDGET_KEYS.has(cat):
		return
	var b: Dictionary = state["budgets"]
	var nv := clampf(snappedf(v, 0.05), BUDGET_MIN, BUDGET_MAX)
	if absf(nv - budget(cat)) < 0.001:
		return
	if absf(nv - 1.0) < 0.001:
		b.erase(cat)
	else:
		b[cat] = nv
	if cat == "transit":
		_respawn_buses()
		transit_version += 1
	_maps_dirty = true
	_instant_tick()

# Daily upkeep a category's facilities would cost at 100% (shown next to the sliders)
func budget_base_upkeep(cat: String) -> int:
	var s := 0.0
	for b in buildings:
		if budget_cat(b["type"]) == cat:
			s += float(BUILDING_SPECS[b["type"]]["upkeep"])
	if cat == "transit":
		s += _transit_base_upkeep()
	return int(s)

# All categories in one pass over the buildings (the budget tab refreshes every tick)
func budget_base_upkeeps() -> Dictionary:
	var out := {}
	for k in BUDGET_KEYS:
		out[k] = 0.0
	for b in buildings:
		var c := budget_cat(b["type"])
		if c != "":
			out[c] += float(BUILDING_SPECS[b["type"]]["upkeep"])
	out["transit"] += _transit_base_upkeep()
	for k in BUDGET_KEYS:
		out[k] = int(out[k])
	return out

# ---------------------------------------------------------------------------
# Calendar & seasons
# ---------------------------------------------------------------------------
# Continuous month position 0..12 (0 = 1 January)
func month_f() -> float:
	var d := float(int(state["day"]) - 1) + _day_acc / DAY_SECONDS
	return fposmod(d / float(DAYS_PER_MONTH), 12.0)

func month() -> int:
	return int(month_f()) + 1

func year() -> int:
	return START_YEAR + (int(state["day"]) - 1) / DAYS_PER_YEAR

func week() -> int:
	return (int(state["day"]) - 1) % DAYS_PER_MONTH + 1

func season_name() -> String:
	return SEASON_NAMES[month() - 1]

func date_string() -> String:
	return "%d년 %d월 %d주" % [year(), month(), week()]

# Visual season factors: x blossom (벚꽃), y autumn leaves (단풍), z snow cover, w winter dormancy
func season_factors() -> Vector4:
	var m := month_f()
	var blossom := smoothstep(2.75, 3.1, m) * (1.0 - smoothstep(3.45, 3.85, m))
	var autumn := smoothstep(8.6, 9.5, m) * (1.0 - smoothstep(10.7, 11.3, m))
	var dormant := maxf(smoothstep(10.8, 11.5, m), 1.0 - smoothstep(2.2, 3.0, m))
	return Vector4(blossom, autumn, clampf(float(state["snow"]), 0.0, 1.0), dormant)

func _on_new_day() -> void:
	var m := month()
	_bank_day()
	# Seasonal headlines
	if week() == 1:
		match m:
			3: push_news("3월, 새 학기가 시작되었습니다. 학군 수요가 높아집니다.", state["event_pos"], -1, "info")
			4: push_news("도심 곳곳에 벚꽃이 만개했습니다 #봄나들이", state["event_pos"], -1, "info")
			7: push_news("장마가 시작되었습니다. 저지대 침수에 대비하세요 (빗물펌프장).", state["event_pos"], -1, "warn")
			10: push_news("단풍이 절정입니다. 공원과 산을 찾는 시민이 늘었습니다.", state["event_pos"], -1, "info")
			12: push_news("겨울이 시작되었습니다. 난방 수요와 미세먼지가 늘어납니다.", state["event_pos"], -1, "info")
	# Snow cover builds on cold days and melts in spring
	var mf := month_f()
	var winter := maxf(smoothstep(11.2, 11.7, mf), 1.0 - smoothstep(1.6, 2.4, mf))
	if winter > 0.5 and rng.randf() < 0.45:
		var first: bool = float(state["snow"]) < 0.1
		state["snow"] = minf(1.0, float(state["snow"]) + rng.randf_range(0.3, 0.6))
		if first:
			push_news("첫눈이 내렸습니다", state["event_pos"], -1, "info")
	else:
		state["snow"] = maxf(0.0, float(state["snow"]) - (0.12 if winter > 0.5 else 0.45))
	# Fine dust episodes (고농도 미세먼지 · 황사) in late winter & spring
	if int(state["pm_event_days"]) > 0:
		state["pm_event_days"] = int(state["pm_event_days"]) - 1
		if int(state["pm_event_days"]) == 0:
			state["pm_event"] = 0.0
	elif state["scenario"] == "dust":
		# scenario: a fixed forecast (2-day episodes on days 3 and 8) so the result depends on the player, not luck
		var sd := int(state["day"]) - int(state["sc_start"])
		if sd == 3 or sd == 8:
			state["pm_event"] = 58.0 if sd == 3 else 46.0
			state["pm_event_days"] = 2
			push_news("[%s] 초미세먼지 농도가 크게 높아졌습니다. 외출을 자제하세요." % ("황사 경보" if sd == 3 else "미세먼지 주의보"), state["event_pos"], -1, "warn")
	elif (m <= 5 or m == 12) and rng.randf() < 0.10:
		var yellow := m >= 3 and m <= 5 and rng.randf() < 0.5
		state["pm_event"] = rng.randf_range(35.0, 80.0)
		state["pm_event_days"] = rng.randi_range(1, 3)
		push_news("[%s] 초미세먼지 농도가 크게 높아졌습니다. 외출을 자제하세요." % ("황사 경보" if yellow else "미세먼지 주의보"), state["event_pos"], -1, "warn")
	if state["scenario"] != "" and m >= 3 and m <= 5:
		state["sc_pm_sum"] = float(state["sc_pm_sum"]) + float(state["pm25"])
		state["sc_pm_n"] = int(state["sc_pm_n"]) + 1
	# Monsoon & typhoon floods (장마 · 태풍)
	if state["flood_phase"] == "" and m >= 7 and m <= 9:
		var p := 0.22 if m == 7 else 0.10
		if state["scenario"] == "monsoon":
			p *= 2.2
		if rng.randf() < p:
			_start_flood(rng.randf_range(1.0, 2.2) if m == 7 else rng.randf_range(1.6, 3.2), m != 7)
	# Demographics: ageing, births, deaths (accelerated by DEMO_SPEED)
	var k := DEMO_SPEED / float(DAYS_PER_YEAR)
	var c: float = state["n_child"]
	var w: float = state["n_work"]
	var o: float = state["n_old"]
	# Fertility responds slowly to policy and living conditions
	var fert := lerpf(float(state["fertility"]), _fertility(), 0.12)
	state["fertility"] = fert
	var births := w * 0.0105 * fert * k
	var grow_up := c / 15.0 * k
	var retire := w / 45.0 * k
	var deaths := o / 14.0 * k
	state["births_day"] = births
	state["n_child"] = maxf(0.0, c + births - grow_up)
	state["n_work"] = maxf(0.0, w + grow_up - retire)
	state["n_old"] = maxf(0.0, o + retire - deaths)
	# Housing market follows residential demand and affordability
	var mk: float = state["market"]
	var mk_d := 0.014 * (float(state["demand_r"]) - 0.45) - 0.004 * maxf(0.0, float(state["pir"]) - 12.0)
	if policy("public_housing") and mk_d > 0.0:
		mk_d *= 0.5
	mk *= 1.0 + mk_d
	state["market"] = clampf(mk, 0.6, 3.0)
	var inc_idx := maxf(0.4, 1.0 + 0.9 * (float(state["edu_well"]) + float(state["edu_high"])) - float(state["unemployment"]))
	state["pir"] = float(state["house_price"]) * 25.0 / (4200.0 * inc_idx) * (0.75 if policy("public_housing") else 1.0) if float(state["house_price"]) > 0.0 else 0.0
	for pair in [["price_history", state["house_price"]], ["pm_history", state["pm25"]]]:
		var arr: Array = state[pair[0]]
		arr.append(snappedf(float(pair[1]), 0.1))
		if arr.size() > 48:
			arr.pop_front()
	var ah: Array = state["age_history"]
	var tot := maxf(1.0, float(state["n_child"]) + float(state["n_work"]) + float(state["n_old"]))
	ah.append([snappedf(float(state["n_child"]) / tot, 0.001), snappedf(float(state["n_old"]) / tot, 0.001)])
	if ah.size() > 48:
		ah.pop_front()
	if week() == 1 and m == 1:
		push_news("새해가 밝았습니다! %d년 · 합계출산율 %.2f · 고령인구 %d%%" % [year(), fertility_tfr(), int(float(state["n_old"]) / tot * 100.0)], state["event_pos"], -1, "milestone")
	_tick_city_events()

const CITY_EVENT_DEFS := {
	"ballpark": {"title": "⚾ 프로야구 홈경기 · 만원 관중", "days": 2, "tourism_mul": 1.55, "trade_mul": 1.0, "transit_boost": 0.10, "power_mw": 22.0, "traffic_mul": 1.28, "color": Color(1.0, 0.72, 0.20)},
	"convention": {"title": "🌐 국제 MICE 박람회 개막", "days": 3, "tourism_mul": 1.50, "trade_mul": 1.15, "transit_boost": 0.08, "power_mw": 26.0, "traffic_mul": 1.22, "color": Color(0.25, 0.85, 1.0)},
	"market": {"title": "🏮 전통시장 야시장 · 지역축제", "days": 2, "tourism_mul": 1.32, "trade_mul": 1.0, "transit_boost": 0.05, "power_mw": 10.0, "traffic_mul": 1.15, "color": Color(1.0, 0.48, 0.35)},
	"airport": {"title": "✈️ 국제 노선 성수기 · 해외 관광객 급증", "days": 3, "tourism_mul": 1.65, "trade_mul": 1.25, "transit_boost": 0.09, "power_mw": 24.0, "traffic_mul": 1.24, "color": Color(0.45, 0.78, 1.0)},
	"seaport": {"title": "🚢 초대형 컨테이너선 입항 · 수출 호황", "days": 3, "tourism_mul": 1.15, "trade_mul": 1.45, "transit_boost": 0.03, "power_mw": 18.0, "traffic_mul": 1.18, "color": Color(0.25, 0.92, 0.65)},
	"ktx": {"title": "🚄 KTX 연휴 특별 수송 · 광역 방문객 집중", "days": 2, "tourism_mul": 1.38, "trade_mul": 1.05, "transit_boost": 0.14, "power_mw": 16.0, "traffic_mul": 1.20, "color": Color(0.35, 0.88, 0.98)}
}

func trigger_city_event(kind: String = "") -> Dictionary:
	var cands: Array = []
	for b in buildings:
		if b["status"] != "active":
			continue
		var bt: String = str(b["type"])
		if not CITY_EVENT_DEFS.has(bt):
			continue
		if kind != "" and bt != kind:
			continue
		cands.append(b)
	if cands.is_empty():
		return {}
	var chosen: Dictionary = cands[rng.randi_range(0, cands.size() - 1)]
	var bt: String = str(chosen["type"])
	var def: Dictionary = CITY_EVENT_DEFS[bt]
	var ev := {
		"btype": bt,
		"bid": int(chosen["id"]),
		"pos": chosen["pos"],
		"title": str(def["title"]),
		"days_left": int(def["days"]),
		"tourism_mul": float(def["tourism_mul"]),
		"trade_mul": float(def["trade_mul"]),
		"transit_boost": float(def["transit_boost"]),
		"power_mw": float(def["power_mw"]),
		"traffic_mul": float(def["traffic_mul"]),
		"color": def["color"]
	}
	state["active_event"] = ev
	state["event_cooldown"] = int(def["days"]) + rng.randi_range(3, 6)
	push_news("🎉 %s (전력 +%.0fMW · 클릭해 행사장 이동)" % [ev["title"], ev["power_mw"]], ev["pos"], int(ev["bid"]), "milestone")
	return ev

func _tick_city_events() -> void:
	var ev: Dictionary = state.get("active_event", {})
	if not ev.is_empty():
		var bid: int = int(ev.get("bid", -1))
		var left: int = int(ev.get("days_left", 0)) - 1
		if left <= 0 or not _b_index.has(bid):
			state["active_event"] = {}
		else:
			ev["days_left"] = left
			state["active_event"] = ev
		return
	var cd: int = int(state.get("event_cooldown", 3)) - 1
	if cd > 0:
		state["event_cooldown"] = cd
		return
	state["event_cooldown"] = 2
	if rng.randf() < 0.45:
		trigger_city_event("")

func fertility_tfr() -> float:
	return 1.25 * float(state["fertility"])

func _fertility() -> float:
	# Korea-like low fertility: housing burden and unhappiness push it down, childcare & schools lift it
	var f := 0.62 + 0.5 * (float(state["happiness"]) - 0.6) + 0.25 * float(state["school_avg"]) - 0.05 * maxf(0.0, float(state["pir"]) - 8.0)
	if policy("birth"):
		f *= 1.35
	return clampf(f, 0.25, 1.8)

func _reconcile_cohorts(pop: int) -> void:
	var c: float = state["n_child"]
	var w: float = state["n_work"]
	var o: float = state["n_old"]
	var tot := c + w + o
	if tot <= 0.5:
		state["n_child"] = float(pop) * 0.12
		state["n_work"] = float(pop) * 0.78
		state["n_old"] = float(pop) * 0.10
		return
	var diff := float(pop) - tot
	if diff > 0.0:
		# Newcomers are mostly young working-age households
		state["n_child"] = c + diff * 0.14
		state["n_work"] = w + diff * 0.80
		state["n_old"] = o + diff * 0.06
	elif diff < 0.0:
		# Movers out of the city share the newcomers' mix, so churn does not erase ageing
		var out := -diff
		var nc := c - out * 0.14
		var nw := w - out * 0.80
		var no := o - out * 0.06
		if nc < 0.0 or nw < 0.0 or no < 0.0:
			var f := float(pop) / tot
			nc = c * f; nw = w * f; no = o * f
		state["n_child"] = nc
		state["n_work"] = nw
		state["n_old"] = no

# 집값 (만원/평): land value, 학군, 역세권, newness, NIMBY and the city-wide market cycle
func _house_price(b: Dictionary, lv: float, sq: float, is_old: bool) -> float:
	var p := 620.0 * (0.45 + lv / 55.0) * (1.0 + 0.5 * sq) * (1.0 + 0.28 * minf(sample_map("metro", b["pos"]), 1.0))
	p *= 1.0 + 0.07 * float(int(b["level"]) - 1)
	p *= 1.0 - 0.3 * minf(sample_map("nimby", b["pos"]), 1.0)
	if is_old:
		p *= 0.85
	if b["type"] == "apt_complex":
		p *= 1.25
	elif b["type"] == "res_low":
		p *= 0.8
	var did: int = int(b.get("did", 0))
	if did > 0:
		var ph: float = districts.ordinance(did, "public_housing")
		if ph > 0.0:
			p *= 1.0 - ph * 0.44   # up to -22% housing price pressure at 50% public housing
		var pm: float = districts.ordinance(did, "price_mult")
		if absf(pm - 1.0) > 0.001:
			p *= pm
	return p * float(state["market"]) * (1.05 if policy("redevelop_ease") else 1.0)

func _update_environment(tick_dt: float) -> void:
	# PM2.5: seasonal background + local industry/traffic/population - transit, plus episodes
	var m := month() - 1
	# local sources level off for big cities (emissions spread over a larger area)
	var local := minf(float(state["goods_prod"]) * 0.025, 18.0) * (0.6 if policy("dust") else 1.0) + (1.0 - float(state["traffic_flow"])) * 14.0 + minf(float(state["population"]) / 12000.0 * 2.5, 9.0) \
		- float(state["transit_share"]) * 4.0
	var target: float = float(PM_BASE[m]) + maxf(0.0, local) * (0.6 if policy("dust") else 1.0) + float(state["pm_event"]) * (0.5 if policy("dust") else 1.0) \
		- (4.0 if policy("greenbelt") else 0.0)
	state["pm25"] = lerpf(float(state["pm25"]), target, 0.12 if tick_dt > 0.0 else 1.0)
	_flood_tick(tick_dt)

static func pm_grade(pm: float) -> String:
	if pm <= 15.0: return "좋음"
	if pm <= 35.0: return "보통"
	if pm <= 75.0: return "나쁨"
	return "매우나쁨"

func _landfill_tick(tick_dt: float, prod: float, cap: float) -> void:
	if tick_dt <= 0.0 or prod <= 0.0:
		return
	# Incinerators take garbage first; landfills store the rest until they are full
	var inc := 0.0
	var fills: Array = []
	for b in buildings:
		if b["status"] != "active":
			continue
		if b["type"] == "incinerator" or b["type"] == "transfer_station":
			inc += float(BUILDING_SPECS[b["type"]]["gar"]) * float(state.get("util_scale", 1.0))
		elif b["type"] == "landfill" and float(b["fill_amt"]) < BUILDING_SPECS["landfill"]["gar_store"]:
			fills.append(b)
	var rest := maxf(0.0, prod - inc)
	if fills.is_empty() or rest <= 0.0:
		return
	var per := minf(rest / float(fills.size()), BUILDING_SPECS["landfill"]["gar"]) * tick_dt / DAY_SECONDS
	for b in fills:
		var before: float = b["fill_amt"]
		b["fill_amt"] = minf(BUILDING_SPECS["landfill"]["gar_store"], before + per)
		var cap_s: float = BUILDING_SPECS["landfill"]["gar_store"]
		if int(before / cap_s * 8.0) != int(float(b["fill_amt"]) / cap_s * 8.0):
			building_updated.emit(b)
		if before < cap_s * 0.9 and float(b["fill_amt"]) >= cap_s * 0.9:
			push_news("매립지가 90%% 찼습니다. 새 매립지나 소각장을 준비하세요.", b["pos"], b["id"], "warn")
		elif before < cap_s and float(b["fill_amt"]) >= cap_s:
			push_news("매립지가 포화되어 운영을 중단했습니다.", b["pos"], b["id"], "warn")

# ---------------------------------------------------------------------------
# Floods (장마·태풍): the river rises, unprotected low-lying buildings are inundated
# ---------------------------------------------------------------------------
const FLOOD_RISE: float = 14.0
const FLOOD_HOLD: float = 18.0
const FLOOD_FALL: float = 22.0

func _start_flood(peak: float, typhoon: bool) -> void:
	state["flood_phase"] = "rising"
	state["flood_t"] = 0.0
	state["flood_peak"] = peak
	state["flood_hits"] = 0
	state["rain"] = 1.0
	var at := Vector3(TerrainField.river_center_x(TerrainField.WORLD_CENTER), 20.0, TerrainField.WORLD_CENTER)
	push_news("[%s] 집중호우로 강물이 불어나고 있습니다! (예상 수위 +%.1fm)" % ["태풍 경보" if typhoon else "호우 경보", peak], at, -1, "warn")

func trigger_flood(peak: float = 2.6) -> void:
	_start_flood(peak, false)

func flood_depth_at(pos: Vector3) -> float:
	var lvl: float = state["flood_level"] - 2.3 * minf(sample_map("drain", pos), 1.0)
	return TerrainField.WATER_LEVEL + lvl - TerrainField.sample_height(pos.x, pos.z)

func _flood_check(b: Dictionary) -> void:
	if b["status"] != "active" or b["historical"] or b["type"] == "water" or b["type"] == "drain_pump" or b["type"] == "sewage":
		return
	var d := flood_depth_at(b["pos"]) - 0.25
	if d <= 0.0:
		return
	b["status"] = "flooded"
	b["flood_d"] = d
	state["flood_hits"] = int(state["flood_hits"]) + 1
	if state["scenario"] != "":
		state["sc_flooded"] = int(state["sc_flooded"]) + 1
	building_updated.emit(b)

func _flood_tick(tick_dt: float) -> void:
	var ph: String = state["flood_phase"]
	if ph == "":
		state["rain"] = maxf(0.0, float(state["rain"]) - tick_dt * 0.1)
		return
	state["flood_t"] = float(state["flood_t"]) + tick_dt
	var t: float = state["flood_t"]
	var peak: float = state["flood_peak"]
	if ph == "rising":
		state["flood_level"] = peak * smoothstep(0.0, 1.0, t / FLOOD_RISE)
		if t >= FLOOD_RISE:
			state["flood_phase"] = "peak"
			state["flood_t"] = 0.0
	elif ph == "peak":
		state["flood_level"] = peak
		if t >= FLOOD_HOLD:
			state["flood_phase"] = "receding"
			state["flood_t"] = 0.0
			state["rain"] = 0.4
	elif ph == "receding":
		state["flood_level"] = peak * (1.0 - smoothstep(0.0, 1.0, t / FLOOD_FALL))
		if t >= FLOOD_FALL:
			_end_flood()

func _end_flood() -> void:
	state["flood_phase"] = ""
	state["flood_level"] = 0.0
	var hit := 0
	var lost := 0
	var at: Vector3 = state["event_pos"]
	for b in buildings:
		if b["status"] != "flooded":
			continue
		hit += 1
		at = b["pos"]
		if rng.randf() < clampf(float(b.get("flood_d", 0.5)) * 0.18, 0.0, 0.5):
			b["status"] = "abandoned"
			b["abandon_t"] = 0.0
			lost += 1
		else:
			b["status"] = "active"
			b["fill"] = float(b["fill"]) * 0.6
		building_updated.emit(b)
	var repair := hit * 350
	state["treasury"] -= repair
	if hit > 0:
		push_news("[침수 피해] 건물 %d동 침수 · %d동 사용 불가 · 복구비 ₩%s. 빗물펌프장으로 저지대를 보호하세요." % [hit, lost, _fmt(repair)], at, -1, "warn")
	else:
		push_news("강물 수위가 정상으로 돌아왔습니다. 침수 피해는 없었습니다.", at, -1, "info")
	_maps_dirty = true

# ---------------------------------------------------------------------------
# Redevelopment (재건축·재개발) and planned new towns (신도시 택지개발)
# ---------------------------------------------------------------------------
const REDEVELOP_NEXT := {"res_low": ZoneGrid.Zone.RES_MID, "res_mid": ZoneGrid.Zone.RES_HIGH, "res_high": ZoneGrid.Zone.RES_HIGH,
	"mixed": ZoneGrid.Zone.MIXED, "com_low": ZoneGrid.Zone.COM_HIGH}

func building_age(b: Dictionary) -> int:
	return int(state["day"]) - int(b["born"])

func redevelop_candidates(pos: Vector3, radius: float) -> Array:
	var out: Array = []
	for b in buildings:
		if not b["zoned"] or b["historical"] or not REDEVELOP_NEXT.has(b["type"]):
			continue
		if Vector2(b["pos"].x - pos.x, b["pos"].z - pos.z).length() > radius:
			continue
		var did: int = int(b.get("did", 0))
		var req_days: int = old_days()
		if did > 0:
			var ord_age: float = districts.ordinance(did, "redev_age")
			req_days = maxi(1, int(round(float(req_days) * ord_age / 30.0)))
		if building_age(b) >= req_days:
			out.append(b)
	return out

func redevelop_at(pos: Vector3, radius: float) -> int:
	var cands := redevelop_candidates(pos, radius)
	if cands.is_empty():
		notify.emit("노후 건물(준공 %d일 이상)이 없습니다" % old_days(), "error")
		return 0
	var cost := 0 if policy("redevelop_ease") else 1500 * cands.size()
	if state["treasury"] < cost:
		notify.emit("자금이 부족합니다 (₩%d 필요)" % cost, "error")
		return 0
	state["treasury"] -= cost
	var up := 0
	for b in cands:
		var nz: int = REDEVELOP_NEXT[b["type"]]
		if nz != ZoneGrid.zone_of_btype(b["type"]):
			up += 1
		for cid in b["cells"]:
			if zones.cells.has(cid):
				zones.cells[cid]["zone"] = nz
		_remove_building(b["id"], true)
	zones.version += 1
	push_news("[재건축] 노후 건물 %d동 정비사업 착수 (%d동은 용도지역 상향) · 행정비 ₩%s" % [cands.size(), up, _fmt(cost)], pos, -1, "info")
	zones_changed.emit()
	_instant_tick()
	return cands.size()

const TOWN_HALF: float = 330.0

func _town_xf(center: Vector3, yaw: float, u: float, v: float) -> Vector3:
	var p := center + Vector3(cos(yaw), 0, -sin(yaw)) * u + Vector3(sin(yaw), 0, cos(yaw)) * v
	return _h(p.x, p.z)

# Plan: arterial ring + central cross avenues, four apartment complexes, a town centre, school & park
func plan_new_town(center: Vector3, yaw: float) -> Dictionary:
	var h := TOWN_HALF
	var c := [_town_xf(center, yaw, -h, -h), _town_xf(center, yaw, h, -h), _town_xf(center, yaw, h, h), _town_xf(center, yaw, -h, h)]
	var roads_plan: Array = []
	for i in range(4):
		roads_plan.append([c[i], c[(i + 1) % 4], RoadNetwork.RoadType.FOUR_LANE])
	roads_plan.append([_town_xf(center, yaw, -h, 0), _town_xf(center, yaw, h, 0), RoadNetwork.RoadType.FOUR_LANE])
	roads_plan.append([_town_xf(center, yaw, 0, -h), _town_xf(center, yaw, 0, h), RoadNetwork.RoadType.FOUR_LANE])
	for sgn in [-1.0, 1.0]:
		roads_plan.append([_town_xf(center, yaw, -h, sgn * h * 0.5), _town_xf(center, yaw, -h * 0.06, sgn * h * 0.5), RoadNetwork.RoadType.TWO_LANE])
		roads_plan.append([_town_xf(center, yaw, h * 0.06, sgn * h * 0.5), _town_xf(center, yaw, h, sgn * h * 0.5), RoadNetwork.RoadType.TWO_LANE])
	var cost := 20000
	for r in roads_plan:
		cost += road_cost(r[0], r[1], r[2])
	var res := {"valid": true, "reason": "", "cost": cost, "roads": roads_plan, "corners": c}
	var hmin := INF
	var hmax := -INF
	for i in range(9):
		for j in range(9):
			var p := _town_xf(center, yaw, -h + h * 2.0 * float(i) / 8.0, -h + h * 2.0 * float(j) / 8.0)
			if not is_owned(p):
				res["valid"] = false; res["reason"] = "소유하지 않은 토지가 포함되어 있습니다 (지도 M에서 매입)"; return res
			if TerrainField.is_water(p.x, p.z):
				res["valid"] = false; res["reason"] = "강·호수가 포함되어 있습니다"; return res
			hmin = minf(hmin, p.y); hmax = maxf(hmax, p.y)
	if hmax - hmin > 34.0:
		res["valid"] = false; res["reason"] = "지형 경사가 너무 큽니다 (고저차 %dm)" % int(hmax - hmin); return res
	for b in buildings:
		var lp: Vector3 = b["pos"] - center
		var u := lp.x * cos(yaw) - lp.z * sin(yaw)
		var v := lp.x * sin(yaw) + lp.z * cos(yaw)
		if absf(u) < h and absf(v) < h:
			res["valid"] = false; res["reason"] = "기존 건물이 있는 곳에는 신도시를 계획할 수 없습니다"; return res
	if not is_zone_unlocked(ZoneGrid.Zone.RES_HIGH):
		res["valid"] = false; res["reason"] = "인구 %s명 달성 시 해금" % MILESTONES[ZONE_MS[ZoneGrid.Zone.RES_HIGH]]["pop"]; return res
	if state["treasury"] < cost:
		res["valid"] = false; res["reason"] = "자금 부족 (₩%s 필요)" % _fmt(cost)
	return res

func build_new_town(center: Vector3, yaw: float) -> bool:
	var plan := plan_new_town(center, yaw)
	if not plan["valid"]:
		notify.emit(plan["reason"], "error")
		return false
	state["treasury"] -= 20000
	for r in plan["roads"]:
		build_road(r[0], r[1], r[2])
	var h := TOWN_HALF
	# Zoning: commercial core around the central crossing, mixed along the avenues, apartments elsewhere
	for cell in zones.cells.values():
		var lp: Vector3 = cell["pos"] - center
		var u := lp.x * cos(yaw) - lp.z * sin(yaw)
		var v := lp.x * sin(yaw) + lp.z * cos(yaw)
		if absf(u) > h + 20.0 or absf(v) > h + 20.0 or cell["zone"] != ZoneGrid.Zone.NONE:
			continue
		var dcen := Vector2(u, v).length()
		if dcen < 120.0:
			zones.set_cell_zone(cell, ZoneGrid.Zone.COM_HIGH if rng.randf() < 0.6 else ZoneGrid.Zone.OFFICE)
		elif absf(u) < 30.0 or absf(v) < 30.0:
			zones.set_cell_zone(cell, ZoneGrid.Zone.MIXED if rng.randf() < 0.6 else ZoneGrid.Zone.COM_LOW)
		else:
			zones.set_cell_zone(cell, ZoneGrid.Zone.RES_HIGH if rng.randf() < 0.55 else ZoneGrid.Zone.RES_MID)
	zones.version += 1
	# Four apartment complexes, one per quadrant
	var placed := 0
	for q in [[-1.0, -1.0], [1.0, -1.0], [1.0, 1.0], [-1.0, 1.0]]:
		for k in range(24):
			var p := _town_xf(center, yaw, q[0] * h * rng.randf_range(0.45, 0.62), q[1] * h * rng.randf_range(0.6, 0.8))
			if evaluate_complex("L" if k < 12 else "M", p, yaw)["valid"]:
				place_complex("L" if k < 12 else "M", p, yaw)
				placed += 1
				break
	for svc in ["school", "park", "park"]:
		for k in range(20):
			var p := _town_xf(center, yaw, rng.randf_range(-h, h) * 0.7, rng.randf_range(-h, h) * 0.7)
			var ev := evaluate_placement(svc, p, yaw)
			if ev["valid"]:
				_place_building_at(svc, ev["pos"], ev["yaw"], 1, false)
				building_added.emit(get_building(_next_b_id - 1))
				break
	var name_s: String = TOWN_NAMES[rng.randi_range(0, TOWN_NAMES.size() - 1)] + " 신도시"
	push_news("[신도시] %s 택지개발 착공! 아파트 단지 %d곳 · 계획 인구 약 %s명" % [name_s, placed, _fmt(placed * 2400)], center, -1, "milestone")
	zones_changed.emit()
	_instant_tick()
	return true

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
		return "다음 도시 등급에서 더 매입할 수 있습니다 (현재 최대 %d칸)" % max_tiles()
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
		_on_new_day()
		_tick_shocks_day()
	sig_clock += dt
	_update_vehicles(dt)
	fleet.update(self, dt)
	_tick_acc += dt
	var ticked := false
	var tick_step := TICK * (tick_interval_mul if buildings.size() > 3000 else 1.0)
	while _tick_acc >= tick_step:
		_tick_acc -= tick_step
		run_tick(tick_step)
		ticked = true
	# Spread the work: the influence maps are refreshed on a frame halfway between two ticks
	# (at most every 3rd tick), so they never land on the same frame as the tick itself
	var mgap := 6 if buildings.size() > 5000 else 3
	if not ticked and _maps_dirty and _tick_acc >= TICK * 0.5 and _tick_count - _maps_tick >= mgap:
		_recompute_maps()
		_maps_tick = _tick_count

# Fast macro-only 1-day step for What-If fast-forward & mobile large-city simulation:
# skips microscopic vehicle/fleet animation loops and runs pure urban economy/demographics/growth/shocks.
func step_macro_day(ticks_per_day: int = 2, refresh_maps: bool = false) -> void:
	var n := maxi(1, ticks_per_day)
	var step_dt := DAY_SECONDS / float(n)
	for _i in range(n):
		run_tick(step_dt)
	state["day"] += 1
	state["treasury"] += state["daily_net"]
	var ph: Array = state["pop_history"]
	ph.append(state["population"])
	if ph.size() > 40: ph.pop_front()
	var mh: Array = state["money_history"]
	mh.append(state["treasury"])
	if mh.size() > 40: mh.pop_front()
	_on_new_day()
	_tick_shocks_day()
	if refresh_maps and _maps_dirty:
		_recompute_maps()
		_maps_tick = _tick_count

# Player/AI actions refresh the city stats right away; inside a batch (one AI tool call) that happens once at the end
var _batch_depth: int = 0
var _batch_tick: bool = false

func begin_batch() -> void:
	_batch_depth += 1

func end_batch() -> void:
	_batch_depth = maxi(0, _batch_depth - 1)
	if _batch_depth == 0 and _batch_tick:
		_batch_tick = false
		run_tick(0.0)

func _instant_tick() -> void:
	if _batch_depth > 0:
		_batch_tick = true
	else:
		run_tick(0.0)

func run_tick(tick_dt: float = 0.0) -> void:
	_tick_count += 1
	if _maps_dirty and (tick_dt == 0.0 or _tick_count - _maps_tick >= (6 if buildings.size() > 5000 else 3)):
		_recompute_maps()
		_maps_tick = _tick_count

	var p_prod := 0.0
	var p_use := 0.0
	var w_prod := 0.0
	var w_use := 0.0
	var gar_cap := 0.0
	var sew_cap := 0.0
	var sew_out := 0.0     # sewage produced out of reach of any treatment plant
	# real metropolis maps: each plant stands for a bigger one (a city of millions is not served by hundreds of
	# town-sized substations)
	var us := float(state.get("util_scale", 1.0))
	util.reach = float(state.get("svc_scale", 1.0))
	if util.update(self):
		utility_changed.emit()
	var uv := util.version
	var pg_prod: Dictionary = {}
	var pg_use: Dictionary = {}
	var wg_prod: Dictionary = {}
	var wg_use: Dictionary = {}
	var eff_pow := budget_eff("power")
	var eff_wat := budget_eff("water")
	var eff_gar := budget_eff("garbage")
	var out_bid: int = int(state.get("outage_bid", -1)) if int(state.get("outage_days", 0)) > 0 else -1
	var park_n := 0
	var bld_n := 0
	for b in buildings:
		if b["status"] == "building" or b["status"] == "planned" or b.get("decor", false):
			continue
		bld_n += 1
		if cat_of(str(b["type"])) == "park":
			park_n += 1
		if int(b.get("uv", -1)) != uv:
			util.assign(self, b)
		var sp: Dictionary = BUILDING_SPECS[b["type"]]
		var is_out := (out_bid >= 0 and int(b["id"]) == out_bid)
		var on: float = 0.0 if (is_out or b["status"] == "abandoned" or b["status"] == "burning" or b["status"] == "flooded") else 1.0
		if sp.has("gar") and on > 0.0 and (not sp.has("gar_store") or float(b["fill_amt"]) < float(sp["gar_store"])):
			gar_cap += sp["gar"] * us * eff_gar
		if sp.has("sew") and on > 0.0:
			sew_cap += sp["sew"] * us * eff_wat
		var occ: float = maxf(0.25, b["fill"]) if b["zoned"] else 1.0
		if sp.get("complex", false):
			occ *= float(b["area_mul"])
		var pg: int = b["pg"]
		var wg: int = b["wg"]
		var lvm := on * occ * (1.0 + 0.25 * float(b["level"] - 1))
		if sp["pow"] > 0.0:
			var pe: float = eff_pow if not sp.has("gar") else 1.0
			p_prod += sp["pow"] * on * us * pe
			pg_prod[pg] = float(pg_prod.get(pg, 0.0)) + float(sp["pow"]) * on * us * pe
		else:
			p_use += -sp["pow"] * lvm
			pg_use[pg] = float(pg_use.get(pg, 0.0)) - float(sp["pow"]) * lvm
		if sp["wat"] > 0.0:
			w_prod += sp["wat"] * us * eff_wat
			wg_prod[wg] = float(wg_prod.get(wg, 0.0)) + float(sp["wat"]) * on * us * eff_wat
		else:
			var wu: float = -sp["wat"] * lvm
			w_use += wu
			wg_use[wg] = float(wg_use.get(wg, 0.0)) + wu
			if float(b["sd"]) > util.sewer_reach():
				sew_out += wu
	# Urban Heat Island (도시열섬 °C): rises with impervious density, cooled by parks, trees & greenbelt
	var green_ratio: float = clampf((float(park_n) * 4.0 + float(planted_trees.size()) * 0.08) / maxf(12.0, float(bld_n)), 0.0, 1.0)
	var uhi: float = clampf(0.6 + minf(float(bld_n) / 900.0, 2.2) + minf(float(roads.segments.size()) / 800.0, 1.4) - green_ratio * 2.1 - (0.7 if policy("greenbelt") else 0.0), 0.2, 5.2)
	if int(state.get("heatwave_days", 0)) > 0:
		uhi += 1.6
		var heat_mul := 1.0 + 0.20 + uhi * 0.035   # +25%..+38% cooling electricity peak
		p_use *= heat_mul
		for g in pg_use.keys():
			pg_use[g] = float(pg_use[g]) * heat_mul
	var act_ev: Dictionary = state.get("active_event", {})
	if not act_ev.is_empty():
		var ev_mw := float(act_ev.get("power_mw", 0.0))
		if ev_mw > 0.0:
			p_use += ev_mw
			var ev_bid := int(act_ev.get("bid", -1))
			if _b_index.has(ev_bid):
				var ev_b: Dictionary = _b_index[ev_bid]
				var ev_pg := int(ev_b.get("pg", 0))
				if ev_pg != 0:
					pg_use[ev_pg] = float(pg_use.get(ev_pg, 0.0)) + ev_mw
	state["uhi_delta"] = snappedf(uhi, 0.1)
	state["power_prod"] = p_prod
	state["power_use"] = p_use
	state["water_prod"] = w_prod
	state["water_use"] = w_use
	var p_ratio := 1.0 if p_use <= 0.01 else clampf(p_prod / p_use, 0.0, 1.0)
	var w_ratio := 1.0 if w_use <= 0.01 else clampf(w_prod / w_use, 0.0, 1.0)
	# each grid / water network balances on its own
	var pg_ratio: Dictionary = {}
	for g in pg_use.keys():
		pg_ratio[g] = 0.0 if int(g) == 0 else clampf(float(pg_prod.get(g, 0.0)) / maxf(0.01, float(pg_use[g])), 0.0, 1.0)
	var wg_ratio: Dictionary = {}
	for g in wg_use.keys():
		wg_ratio[g] = 0.0 if int(g) == 0 else clampf(float(wg_prod.get(g, 0.0)) / maxf(0.01, float(wg_use[g])), 0.0, 1.0)
	var grids := 0
	for g in pg_prod.keys():
		if float(pg_prod[g]) > 0.0:
			grids += 1
	state["power_grids"] = grids
	var n_nogrid := 0
	var n_lowpress := 0
	# Garbage & sewage (grace period while the town is small)
	var gar_prod := (float(state["population"]) * 0.012 + float(state["total_jobs"]) * 0.008) * (0.75 if policy("recycling") else 1.0)
	# part of the waste can leave the city by rail and barge (뉴욕: almost all of it goes to out-of-state landfills)
	gar_prod *= 1.0 - clampf(float(state.get("garbage_export", 0.0)), 0.0, 0.95)
	state["garbage_prod"] = gar_prod
	state["garbage_cap"] = gar_cap
	var grace: bool = int(state["day"]) < int(state["env_grace"])
	var g_ratio := 1.0 if (gar_prod <= 0.01 or int(state["population"]) < 1500 or grace) else clampf(gar_cap / gar_prod, 0.0, 1.0)
	state["garbage_ratio"] = g_ratio
	state["sewage_use"] = w_use
	state["sewage_cap"] = sew_cap
	state["sewage_unserved"] = sew_out
	var untreated := 0.0 if (w_use <= 0.01 or int(state["population"]) < 4000 or grace) else clampf((sew_out + maxf(0.0, w_use - sew_out - sew_cap)) / w_use, 0.0, 1.0)
	state["sewage_untreated"] = untreated
	_landfill_tick(tick_dt, gar_prod, gar_cap)
	var pm_pen := clampf((float(state["pm25"]) - 35.0) * 0.0022, 0.0, 0.10)
	var old_share := float(state["n_old"]) / maxf(1.0, float(state["n_child"]) + float(state["n_work"]) + float(state["n_old"]))
	var child_share := float(state["n_child"]) / maxf(1.0, float(state["n_child"]) + float(state["n_work"]) + float(state["n_old"]))
	var pir_pen := clampf((float(state["pir"]) - 12.0) * 0.01, 0.0, 0.08)
	var flooding: bool = state["flood_phase"] == "rising" or state["flood_phase"] == "peak"
	var greenbelt := policy("greenbelt")
	var day_now: int = int(state["day"])
	var old_n := 0
	var price_sum := 0.0
	var price_w := 0.0
	var school_sum := 0.0

	var acc := {"pop": 0, "jobs": 0, "com_jobs": 0, "ind_jobs": 0, "off_jobs": 0, "ind_goods": 0.0, "com_demand": 0.0,
		"r_base": 0.0, "c_base": 0.0, "i_base": 0.0, "o_base": 0.0, "happy_sum": 0.0, "happy_n": 0, "lv_sum": 0.0, "lv_n": 0, "transit_pop": 0.0}
	var svc_upkeep_f := 0.0
	var bmul := {"": 1.0}
	for k in BUDGET_KEYS:
		bmul[k] = budget(k)
	var type_upkeep := {}
	for bt in BUILDING_SPECS.keys():
		type_upkeep[bt] = float(BUILDING_SPECS[bt]["upkeep"]) * float(bmul[budget_cat(bt)])
	var did_refresh := (not districts.cells.is_empty()) and (_did_ver != districts.version)
	var old_cutoff := day_now - old_days()
	var w_reach := util.water_reach()
	var terminals := 0
	var seaports := 0
	var cargo_rails := 0
	var airports := 0
	var boost_o := 0.0
	var boost_c := 0.0
	var boost_i := 0.0
	var seen_boost: Dictionary = {}
	var to_remove: Array[int] = []
	# Large cities: each zoned building runs its detailed update every `slices` ticks (with a scaled timestep)
	var slices := maxi(1, int(ceil(float(buildings.size()) / 1500.0)))
	_slice = (_slice + 1) % slices
	var udt := tick_dt * float(slices)
	# Re-zoning after a new station rebuilds buildings gradually instead of all in one frame
	var far_budget := 8 if tick_dt > 0.0 else 0

	for b in buildings:
		var btype: String = b["type"]
		var sp: Dictionary = BUILDING_SPECS[btype]
		svc_upkeep_f += float(type_upkeep[btype])
		if b["status"] == "active":
			if btype == "cargo_terminal":
				terminals += 1
			elif btype == "seaport":
				seaports += 1
			elif btype == "cargo_rail":
				cargo_rails += 1
			elif btype == "airport":
				airports += 1
			if sp.has("boost") and not seen_boost.has(btype):
				seen_boost[btype] = true
				boost_o += float(sp["boost"].get("o", 0.0))
				boost_c += float(sp["boost"].get("c", 0.0))
				boost_i += float(sp["boost"].get("i", 0.0))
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
				if _affects_maps(b):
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
		var uwhy := ""
		var ex: bool = sp.has("transit") or bool(b.get("decor", false))
		if sp["pow"] >= 0.0 or ex:
			b["has_power"] = true
		else:
			var gr: float = pg_ratio.get(int(b["pg"]), 1.0)
			b["has_power"] = hsh < gr
			if gr < 0.02 and p_ratio > 0.5:
				uwhy = "nogrid"
		if sp["wat"] >= 0.0 or ex:
			b["has_water"] = true
		else:
			var wr: float = wg_ratio.get(int(b["wg"]), 1.0)
			var press: bool = float(b["wd"]) <= w_reach
			b["has_water"] = press and fposmod(hsh * 7.31, 1.0) < wr
			if not press and wr > 0.0:
				uwhy = "pressure" if uwhy == "" else uwhy
			elif wr < 0.02 and w_ratio > 0.5 and uwhy == "":
				uwhy = "nowater_net"
		b["util_why"] = uwhy
		if uwhy == "nogrid": n_nogrid += 1
		elif uwhy != "": n_lowpress += 1
		b["has_goods"] = true
		if flooding and b["status"] != "flooded":
			_flood_check(b)
		if b["status"] == "flooded":
			b["residents"] = 0
			b["jobs"] = 0
			continue
		var did: int = int(b.get("did", -1))
		if did < 0 or did_refresh:
			did = districts.at(b["pos"]) if not districts.cells.is_empty() else 0
			b["did"] = did
		if b["type"] == "res_low" or b["type"] == "com_low":
			# 역사문화지구: houses and shops are (re)built as hanok
			var hk: bool = did > 0 and districts.policy_on(did, "heritage")
			if bool(b.get("hanok", false)) != hk:
				b["hanok"] = hk
				building_updated.emit(b)
		if b["type"] == "ind":
			var ds := districts.spec_of(did) if did > 0 else ""
			if str(b.get("dspec", "")) != ds:
				b["dspec"] = ds
				building_updated.emit(b)   # specialised industry looks different
		if not b["zoned"]:
			acc["jobs"] += b["cap_jobs"]
			if b["has_power"] != had_power or b["has_water"] != had_water:
				building_updated.emit(b)
			continue

		var is_old: bool = int(b["born"]) <= old_cutoff
		if is_old:
			old_n += 1
		if is_res_type(b["type"]) and b["status"] == "active":
			price_sum += float(b["price"]) * float(b["residents"])
			price_w += float(b["residents"])
			school_sum += float(b["school_q"]) * float(b["residents"])
		if slices > 1 and (int(b["id"]) % slices) != _slice:
			if b["status"] == "active":
				_acc_building(b, acc)
			continue

		var lv := sample_map("lv", b["pos"])
		b["land_value"] = lv
		b["transit_acc"] = transit_access(b["pos"])
		b["_trv"] = maps_version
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
		var uncollected: bool = int(state["population"]) >= 1500 and not grace and float(b.get("gd", 0.0)) > util.garbage_reach()
		if (g_ratio < 0.999 and fposmod(hsh * 3.71, 1.0) > g_ratio) or uncollected:
			probs.append("garbage")
		# 학원가: neighbourhood shops in strong school districts turn into cram-school clusters
		if b["type"] == "com_low":
			var hg: bool = sample_map("edu", b["pos"]) >= 0.75 and lv >= 40.0 and int(b["level"]) >= 2
			if hg != bool(b["hagwon"]):
				b["hagwon"] = hg
				_maps_dirty = true
		if is_res:
			var sq := clampf((0.65 * minf(sample_map("edu", b["pos"]), 1.0) + 0.35 * minf(sample_map("hakwon", b["pos"]), 1.0)) * (1.15 if policy("edu_zone") else 1.0), 0.0, 1.0)
			b["school_q"] = sq
			b["price"] = _house_price(b, lv, sq, is_old)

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
			# Stage 3: fine dust, NIMBY facilities, sewage, ageing & children, housing burden, old stock
			happy -= pm_pen + 0.10 * minf(sample_map("nimby", b["pos"]), 1.0) + 0.10 * untreated + pir_pen
			if greenbelt:
				happy += 0.02
			if city_pop > 1200 and old_share > 0.14:
				happy += (0.06 * minf(sample_map("welfare", b["pos"]), 1.0) - 0.05 * (1.0 - health_cov)) * clampf(old_share / 0.2, 0.0, 1.5)
			if city_pop > 1200 and child_share > 0.08 and sample_map("edu", b["pos"]) < 0.2:
				happy -= 0.04
			if is_old:
				happy -= 0.04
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
		if is_res and day_now - int(b.get("ems_bad", -999)) < 10: happy -= 0.06   # the ambulance came too late
		if did > 0:
			happy += _district_happy(did, b["type"], is_res)
		if probs.has("garbage"): happy -= 0.12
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
			# with an engine on the way the fire is held back longer; the engine itself puts it out
			var limit := 22.0 if (b.get("fire_lost", false) or not b.has("fire_unit")) else 70.0
			if b["burn_t"] > limit:
				to_remove.append(b["id"])
			continue
		if udt > 0.0 and state["population"] > 600 and not b["historical"]:
			var chance := FIRE_CHANCE * (1.0 + 0.3 * float(b["level"])) * (0.08 if fire_cov > 0.3 else 1.0) * udt
			if rng.randf() < chance:
				ignite(b)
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
			if probs.has("garbage"): why.append("쓰레기")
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
		b["jobs"] = int(b["cap_jobs"] * b["fill"] * _jobs_mult(b))

		# Level-up
		var tgt := _target_level(b, lv)
		if tgt > b["level"] and not b["historical"] and probs.is_empty():
			b["lvl_progress"] += udt * LEVEL_RATE
			if b["lvl_progress"] >= 1.0:
				b["lvl_progress"] = 0.0
				b["level"] += 1
				b["style"] = rng.randi_range(0, 11)
				_apply_level_stats(b)
				b["residents"] = int(b["cap_res"] * b["fill"])
				b["jobs"] = int(b["cap_jobs"] * b["fill"] * _jobs_mult(b))
				building_updated.emit(b)
				probs_changed = false
		if probs_changed:
			building_updated.emit(b)

		_acc_building(b, acc)

	_did_ver = districts.version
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

	var svc_upkeep := int(round(svc_upkeep_f))
	# Road upkeep (cached until road network changes)
	var rsig := Vector2i(roads.segments.size(), roads._next_seg_id)
	if rsig != _road_upkeep_sig or tick_dt == 0.0:
		_road_upkeep_sig = rsig
		var ru := 0
		for seg in roads.segments.values():
			if seg.get("regional", false):
				continue
			var rsp: Dictionary = RoadNetwork.ROAD_SPECS[seg["type"]]
			ru += maxi(1, int(seg["length"] / 10.0 * rsp["upkeep_10m"] * ROAD_UPKEEP_MUL * float(RoadNetwork.ELEV_UPKEEP_MUL[int(seg.get("elev", 0))])))
		_road_upkeep_cache = ru
	var road_upkeep := _road_upkeep_cache

	# Goods supply chain & regional trade hubs (항만 · 화물철도 · 공항)
	state["cargo_terminals"] = terminals
	state["seaports"] = seaports
	state["cargo_rails"] = cargo_rails
	state["airports"] = airports
	state["goods_prod"] = ind_goods
	state["goods_demand"] = com_demand
	var net_g: float = ind_goods - com_demand
	state["goods_export"] = net_g if net_g > 0.0 else 0.0
	var dyn_import_cap: float = minf(0.85, float(state.get("import_cap", IMPORT_CAP)) + float(seaports) * 0.20 + float(cargo_rails) * 0.15 + float(airports) * 0.10)
	state["goods_import"] = minf(-net_g, com_demand * dyn_import_cap) if net_g < 0.0 else 0.0

	var freight_rail_share: float = clampf(float(cargo_rails) * 0.22 + float(seaports) * 0.14, 0.0, 0.45)
	state["freight_rail_share"] = snappedf(freight_rail_share, 0.01)
	var has_hub: bool = (terminals + seaports + cargo_rails + airports) > 0
	var delivery_floor: float = clampf((0.80 if has_hub else 0.60) + freight_rail_share * 0.25, 0.60, 0.96)
	var delivery := clampf((float(state["traffic_flow"]) - 0.45) / 0.35 + freight_rail_share * 0.15, delivery_floor, 1.0)
	state["goods_ratio"] = 1.0 if com_demand <= 0.1 else minf(1.0, (ind_goods + state["goods_import"]) * delivery / com_demand * (1.1 if policy("local_currency") else 1.0))
	var import_disc: float = clampf(1.0 - (0.30 if terminals > 0 else 0.0) - float(seaports) * 0.18 - float(cargo_rails) * 0.12 - float(airports) * 0.08, 0.40, 1.0)
	var import_cost := int(state["goods_import"] * IMPORT_COST * import_disc)
	var trade_mul: float = float(act_ev.get("trade_mul", 1.0)) if not act_ev.is_empty() else 1.0
	var hub_export_k: float = 1.0 + float(seaports) * 0.65 + float(cargo_rails) * 0.40 + float(airports) * 0.55 + float(terminals) * 0.20
	var export_rev := float(state["goods_export"]) * 12.0 * hub_export_k
	var hub_handling_rev := (float(seaports) * 950.0 + float(cargo_rails) * 620.0 + float(airports) * 1150.0) * (0.45 + 0.55 * clampf(float(pop) / 18000.0, 0.2, 1.6))
	state["income_trade"] = int(round((export_rev + hub_handling_rev) * trade_mul))

	var edu_cov := 0.0
	var edu_n := 0
	var edu_step := 1 if buildings.size() <= 4000 else maxi(1, buildings.size() / 2000)
	for bi in range(0, buildings.size(), edu_step):
		var b: Dictionary = buildings[bi]
		if b["zoned"] and is_res_type(b["type"]) and b["status"] == "active":
			edu_cov += minf(1.0, sample_map("edu", b["pos"])) * float(b["residents"])
			edu_n += b["residents"]
	var edu_boost: float = edu_cov / float(edu_n) if edu_n > 0 else 0.0
	state["edu_high"] = 0.04 + edu_boost * 0.24
	state["edu_well"] = 0.12 + edu_boost * 0.26
	state["edu_basic"] = 0.42 - edu_boost * 0.12
	state["edu_unedu"] = maxf(0.03, 1.0 - (state["edu_high"] + state["edu_well"] + state["edu_basic"]))

	if buildings.size() <= 5000 or tick_dt == 0.0 or _tick_count % 4 == 1:
		_update_district_stats()
	_reconcile_cohorts(pop)
	var coh_tot := float(state["n_child"]) + float(state["n_work"]) + float(state["n_old"])
	var workforce: int = int(float(pop) * (float(state["n_work"]) / coh_tot) * 0.86) if coh_tot > 0.0 else int(pop * 0.62)
	state["old_buildings"] = old_n
	state["house_price"] = price_sum / price_w if price_w > 0.0 else 0.0
	state["school_avg"] = school_sum / price_w if price_w > 0.0 else 0.0
	_update_environment(tick_dt)
	# residents of a commuter city also work in the neighbouring cities (서울·안양 등, reached by motorway and rail)
	var emp: int = mini(workforce, jobs + int(state.get("outside_jobs", 0)))
	state["population"] = pop
	state["util_nogrid"] = n_nogrid
	state["util_lowpress"] = n_lowpress
	state["total_jobs"] = jobs
	state["employed"] = emp
	state["workforce"] = workforce
	state["unemployment"] = maxf(0.0, float(workforce - emp) / float(workforce)) if workforce > 0 else 0.0
	state["avg_land_value"] = lv_sum / float(lv_n) if lv_n > 0 else 0.0

	# Public transit: mode share from residents within walking distance of stations & stops
	var fare_mul := clampf(float(state.get("transit_fare", 1.0)), 0.5, 2.0)
	var fare_elas := clampf(1.0 + (1.0 - fare_mul) * 0.25, 0.72, 1.18)
	var toll_boost := 0.0
	var toll_rev := 0
	for d in districts.list:
		var did: int = int(d["id"])
		var toll_w: float = districts.ordinance(did, "congestion_toll")
		if toll_w > 0.0:
			var ds: Dictionary = district_stats.get(did, {})
			var d_jobs: int = int(ds.get("jobs", 0))
			if d_jobs > 0:
				toll_boost += minf(0.08, (toll_w / 5000.0) * 0.06 * float(d_jobs) / maxf(200.0, float(jobs)))
				toll_rev += int(float(d_jobs) * (1.0 - float(state.get("transit_share", 0.2))) * (toll_w / 1000.0) * 0.65)
	var share := clampf(MAX_TRANSIT_SHARE * float(acc["transit_pop"]) / float(pop) * budget_reach("transit") * fare_elas + toll_boost, 0.0, MAX_TRANSIT_SHARE) if pop > 0 else 0.0
	if policy("transit_free") and share > 0.0:
		share = minf(0.75, share + 0.12)
	if bool(state.get("bus_priority", false)) and share > 0.0 and not bus_lines.is_empty():
		share = minf(0.78, share + 0.05)
	if not act_ev.is_empty() and share > 0.0:
		share = minf(0.82, share + float(act_ev.get("transit_boost", 0.0)))
	var riders := int(float(emp) * share * 2.0 + float(pop - workforce) * share * 0.6)
	state["transit_share"] = share
	state["transit_riders"] = riders
	state["income_transit"] = int(float(riders) * FARE * fare_mul * (0.5 if policy("transit_free") else 1.0))
	state["income_toll"] = toll_rev
	state["upkeep_transit"] = transit_upkeep()
	_distribute_riders(riders)

	# Economy (per day)
	# Property tax (재산세) follows house prices
	var prop_mul := clampf(0.9 + 0.2 * float(state["house_price"]) / 1500.0, 0.9, 1.4)
	var inc_r := int(r_base * state["tax_res"] * TAX_K["res"] * prop_mul)
	var inc_c := int(c_base * state["tax_com"] * TAX_K["com"])
	var inc_i := int(i_base * state["tax_ind"] * TAX_K["ind"])
	var inc_o := int(o_base * state["tax_off"] * TAX_K["off"])
	state["income_res"] = inc_r
	state["income_com"] = inc_c
	state["income_ind"] = inc_i
	state["income_off"] = inc_o
	state["income_tourism"] = _tourism_income()
	state["daily_income"] = inc_r + inc_c + inc_i + inc_o + int(state["income_transit"]) + int(state["income_tourism"]) + int(state["income_trade"]) + toll_rev
	state["upkeep_roads"] = road_upkeep
	state["upkeep_services"] = svc_upkeep
	state["upkeep_import"] = import_cost
	var pol_up := 0
	for k in (state["policies"] as Dictionary).keys():
		pol_up += policy_cost(k)
	pol_up += _district_policy_upkeep()
	state["upkeep_policy"] = pol_up
	state["upkeep_lines"] = util.daily_upkeep()
	road_upkeep += int(state["upkeep_lines"])
	var loan_up := 0
	for ln in state["loans"]:
		loan_up += int(ln["daily"])
	state["upkeep_loans"] = loan_up
	state["daily_upkeep"] = road_upkeep + svc_upkeep + import_cost + int(state["upkeep_transit"]) + pol_up + loan_up
	state["daily_net"] = state["daily_income"] - state["daily_upkeep"]
	# Composite City Resilience Score (0..100): infrastructure headroom + climate/UHI + traffic + fiscal balance
	var pow_m := clampf(p_prod / maxf(1.0, p_use) - 0.85, 0.0, 0.45) / 0.45 if p_use > 0.01 else 1.0
	var wat_m := clampf(w_prod / maxf(1.0, w_use) - 0.85, 0.0, 0.45) / 0.45 if w_use > 0.01 else 1.0
	var uhi_m := clampf(1.0 - (float(state.get("uhi_delta", 1.0)) - 0.8) / 4.5, 0.0, 1.0)
	var fl_m := clampf(1.0 - float(state.get("flood_hits", 0)) * 0.06, 0.0, 1.0)
	var fisc_m := 1.0 if int(state["daily_net"]) >= 0 else clampf(1.0 + float(state["daily_net"]) / 20000.0, 0.2, 1.0)
	state["resilience_score"] = snappedf(clampf((pow_m * 24.0 + wat_m * 18.0 + uhi_m * 18.0 + fl_m * 16.0 + float(state["traffic_flow"]) * 12.0 + fisc_m * 12.0), 0.0, 100.0), 0.1)

	var total_segs := roads.segments.size()
	var active_sids: Dictionary = {}
	for sid in _traffic_segs:
		active_sids[sid] = true
	for sid in _congested_segs.keys():
		active_sids[sid] = true
	_congested_segs.clear()
	var smart_sig := policy("smart_signal") or bool(state.get("signal_opt", false))
	var freight_relief := 1.0 - freight_rail_share * 0.28
	var flow_sum := float(maxi(0, total_segs - active_sids.size()))
	for sid in active_sids.keys():
		if not roads.segments.has(sid):
			continue
		var seg: Dictionary = roads.segments[sid]
		var tr: float = float(seg["traffic"])
		if tr <= 0.0:
			seg["congestion"] = 0.0
			flow_sum += 1.0
			continue
		var rsp: Dictionary = RoadNetwork.ROAD_SPECS[seg["type"]]
		var cap: float = float(rsp["capacity"]) * (1.35 if int(seg.get("oneway", 0)) != 0 else 1.0)
		var sigs := int(roads.is_signalized(int(seg["start_id"]))) + int(roads.is_signalized(int(seg["end_id"])))
		cap *= 1.0 - 0.06 * float(sigs) * (0.6 if smart_sig else 1.0)
		var cg := tr / maxf(1.0, cap * maxf(0.4, float(seg["length"]) / 120.0)) * (0.85 if smart_sig else 1.0) * freight_relief
		seg["congestion"] = cg
		if cg > 0.0:
			_congested_segs[sid] = true
		flow_sum += clampf(1.0 - cg * 0.55, 0.25, 1.0)
	state["traffic_flow"] = flow_sum / float(total_segs) if total_segs > 0 else 1.0
	var th := float(state["time_hours"])
	if th >= 7.0 and th < 9.5:
		state["peak_phase"] = "출근 첨두"
	elif th >= 17.5 and th < 20.0:
		state["peak_phase"] = "퇴근 첨두"
	elif not act_ev.is_empty():
		state["peak_phase"] = "행사 집중"
	else:
		state["peak_phase"] = "평시"

	var city_happy := happy_sum / float(happy_n) if happy_n > 0 else 0.8
	state["happiness"] = city_happy

	# RCI demand
	var free_jobs := float(jobs - workforce)
	var unemp: float = state["unemployment"]
	var dr: float = 0.55 + clampf(free_jobs / maxf(150.0, float(workforce)), 0.0, 0.6) * 0.7 + (city_happy - 0.7) * 0.8 \
		- tax_pressure(state["tax_res"]) * 1.2 - maxf(0.0, unemp - 0.05) * 2.5 * clampf((float(pop) - 300.0) / 900.0, 0.0, 1.0)
	# Unaffordable housing (PIR) pushes households out to cheaper towns
	dr -= clampf((float(state["pir"]) - 10.0) * 0.035, 0.0, 0.35)
	if pop < 300:
		dr = maxf(dr, 0.75)
	var want_com := float(pop) * 0.16
	var dc: float = 0.15 + clampf((want_com - float(com_jobs)) / maxf(60.0, want_com), -0.5, 1.0) * 0.75 - tax_pressure(state["tax_com"]) * 1.2
	var unemployed := float(workforce - emp)
	var di: float = 0.18 + clampf(unemployed / maxf(120.0, float(workforce)), 0.0, 1.0) * 0.9 + clampf(-net_g / maxf(20.0, com_demand), 0.0, 1.0) * 0.35 - tax_pressure(state["tax_ind"]) * 1.2
	var educated: float = state["edu_well"] + state["edu_high"]
	var do_: float = (0.05 + clampf(unemployed / maxf(120.0, float(workforce)), 0.0, 1.0) * 0.7) * clampf(educated * 2.2, 0.0, 1.2) - tax_pressure(state["tax_off"]) * 1.2
	if policy("dust"): di -= 0.05
	if policy("greenbelt"): dr -= 0.05
	if policy("edu_zone"): do_ += 0.05
	if policy("local_currency"): dc += 0.10
	# late-game landmarks & logistics hubs pull business, industry and visitors (each kind counts once)
	do_ += boost_o
	dc += boost_c
	di += boost_i
	if not is_zone_unlocked(ZoneGrid.Zone.OFFICE):
		di += do_ * 0.5
	state["demand_r"] = clampf(dr, 0.0, 1.0)
	state["demand_c"] = clampf(dc, 0.0, 1.0)
	state["demand_i"] = clampf(di, 0.0, 1.0)
	state["demand_o"] = clampf(do_, 0.0, 1.0)

	_grow(tick_dt)
	if tick_dt > 0.0:
		_scenario_tick()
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

# ---------------------------------------------------------------------------
# Districts (지구)
# ---------------------------------------------------------------------------
func _district_happy(did: int, btype: String, is_res: bool) -> float:
	var h := 0.0
	var pol: Dictionary = districts.get_d(did).get("policies", {})
	if pol.has("noise"):
		h += 0.05 if is_res else (-0.04 if is_com_type(btype) else 0.0)
	if pol.has("height") and is_res:
		h += 0.03
	if pol.has("rent") and is_res:
		h += 0.06
	if pol.has("walk"):
		h += 0.04
	if pol.has("heritage"):
		h += 0.03
	if btype == "ind" and districts.spec_of(did) == "hightech" and float(state["edu_well"]) + float(state["edu_high"]) < 0.3:
		h -= 0.10   # not enough skilled workers for the high-tech park
	return h

func _jobs_mult(b: Dictionary) -> float:
	if b["type"] != "ind":
		return 1.0
	return float(Districts.SPECS.get(str(b.get("dspec", "")), {}).get("jobs", 1.0))

func _poll_mult(b: Dictionary) -> float:
	var did: int = districts.at(b["pos"]) if not districts.cells.is_empty() else 0
	if did == 0:
		return 1.0
	var m: float = float(Districts.SPECS.get(districts.spec_of(did), {}).get("poll", 1.0))
	if districts.policy_on(did, "green_ind"):
		m *= 0.5
	if districts.policy_on(did, "walk"):
		m *= 0.8
	return m

# What a district's choices would do, for the district panel: policy cost per day and, for each industry
# specialisation, the expected change in jobs, goods, industrial tax and factory pollution
func district_preview(id: int) -> Dictionary:
	var d := districts.get_d(id)
	if d.is_empty():
		return {}
	var st: Dictionary = district_stats.get(id, {})
	var people: float = float(st.get("pop", 0)) + float(st.get("jobs", 0))
	var pol: Dictionary = {}
	for k in Districts.POLICIES.keys():
		var c: int = int(Districts.POLICIES[k]["cost"])
		pol[k] = 0 if c <= 0 else maxi(20, int(float(c) * people / 1000.0))
	var now: Dictionary = Districts.SPECS.get(str(d["spec"]), Districts.SPECS[""])
	var jobs_here := 0.0
	var jobs_all := 0.0
	var n_ind := 0
	for b in buildings:
		if b["type"] != "ind" or b["status"] != "active":
			continue
		jobs_all += float(b["jobs"])
		if int(b.get("did", 0)) == id:
			jobs_here += float(b["jobs"])
			n_ind += 1
	var share := jobs_here / maxf(1.0, jobs_all)
	var specs: Dictionary = {}
	for sk in Districts.SPECS.keys():
		var s: Dictionary = Districts.SPECS[sk]
		var jm := float(s.get("jobs", 1.0)) / float(now.get("jobs", 1.0))
		var gm := float(s.get("goods", 1.0)) / float(now.get("goods", 1.0))
		var tm := float(s.get("tax", 1.0)) / float(now.get("tax", 1.0))
		var pm := float(s.get("poll", 1.0)) / float(now.get("poll", 1.0))
		specs[sk] = {"jobs": int(round(jobs_here * (jm - 1.0))), "goods": snappedf(float(state["goods_prod"]) * share * (gm - 1.0), 0.1),
			"tax": int(round(float(state["income_ind"]) * share * (tm - 1.0))), "poll_pct": int(round((pm - 1.0) * 100.0))}
	return {"policy_cost": pol, "factories": n_ind, "specs": specs, "current_spec": str(d["spec"])}

func _district_policy_upkeep() -> int:
	var total := 0
	for d in districts.list:
		var st: Dictionary = district_stats.get(int(d["id"]), {})
		var people: float = float(st.get("pop", 0)) + float(st.get("jobs", 0))
		for p in (d["policies"] as Dictionary).keys():
			var c: int = int(Districts.POLICIES.get(p, {}).get("cost", 0))
			if c > 0:
				total += maxi(20, int(float(c) * people / 1000.0))
	return total

# 역사문화지구 attracts visitors: daily income per active building in the district
func _tourism_income() -> int:
	var t := 0
	for d in districts.list:
		if (d["policies"] as Dictionary).has("heritage"):
			var st: Dictionary = district_stats.get(int(d["id"]), {})
			t += int(st.get("buildings", 0)) * 18
	# traditional markets, landmarks, and airports draw visitors (more in a bigger city)
	for b in buildings:
		var tsp: Dictionary = BUILDING_SPECS[b["type"]]
		if tsp.has("tourism") and b["status"] == "active":
			t += int(float(tsp["tourism"]) * sqrt(maxf(1.0, float(state["population"]))))
	var ev: Dictionary = state.get("active_event", {})
	if not ev.is_empty():
		t = int(round(float(t) * float(ev.get("tourism_mul", 1.0))))
	return t

func _update_district_stats() -> void:
	district_stats.clear()
	if districts.list.is_empty():
		return
	for b in buildings:
		var did: int = int(b.get("did", 0))
		if did <= 0:
			continue
		if not district_stats.has(did):
			district_stats[did] = {"pop": 0, "jobs": 0, "buildings": 0, "happy_sum": 0.0, "lv_sum": 0.0}
		var s: Dictionary = district_stats[did]
		s["pop"] += int(b["residents"])
		s["jobs"] += int(b["jobs"])
		s["buildings"] += 1
		s["happy_sum"] += float(b["happy"])
		s["lv_sum"] += float(b["land_value"])

func create_district(center: Vector3, radius: float, name: String = "") -> int:
	if not is_unlocked_ms(1):
		notify.emit("지구 지정은 인구 %s명 달성 시 해금됩니다" % MILESTONES[1]["pop"], "error")
		return 0
	var id := districts.create(name)
	if districts.paint(center, radius, id) == 0:
		districts.list = districts.list.filter(func(d): return int(d["id"]) != id)
		return 0
	_district_changed()
	return id

func paint_district(center: Vector3, radius: float, id: int) -> int:
	var n := districts.paint(center, radius, id)
	if n > 0:
		_district_changed()
	return n

func set_district_policy(id: int, p: String, on: bool) -> bool:
	var d := districts.get_d(id)
	if d.is_empty() or not Districts.POLICIES.has(p):
		return false
	if on:
		(d["policies"] as Dictionary)[p] = true
	else:
		(d["policies"] as Dictionary).erase(p)
	push_news("[%s] %s %s" % [d["name"], Districts.POLICIES[p]["name"], "시행" if on else "폐지"], districts.centroid(id), -1, "info")
	_district_changed()
	return true

func set_district_spec(id: int, s: String) -> bool:
	var d := districts.get_d(id)
	if d.is_empty() or not Districts.SPECS.has(s):
		return false
	if s != "" and not is_unlocked_ms(3):
		notify.emit("산업 특화는 인구 %s명 달성 시 해금됩니다" % MILESTONES[3]["pop"], "error")
		return false
	d["spec"] = s
	push_news("[%s] 산업 특화: %s" % [d["name"], Districts.SPECS[s]["name"]], districts.centroid(id), -1, "info")
	_district_changed()
	return true

func rename_district(id: int, nm: String) -> void:
	var d := districts.get_d(id)
	if not d.is_empty() and nm.strip_edges() != "":
		d["name"] = nm.strip_edges().substr(0, 12)
		districts.version += 1
		districts_changed.emit()

func _district_changed() -> void:
	_maps_dirty = true
	_instant_tick()
	districts_changed.emit()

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
			if int(b.get("_trv", -1)) != maps_version:
				b["transit_acc"] = transit_access(b["pos"])
				b["_trv"] = maps_version
			acc["transit_pop"] += float(b["residents"]) * float(b["transit_acc"])
		"mixed":
			acc["r_base"] += b["residents"] * lvf
			if int(b.get("_trv", -1)) != maps_version:
				b["transit_acc"] = transit_access(b["pos"])
				b["_trv"] = maps_version
			acc["transit_pop"] += float(b["residents"]) * float(b["transit_acc"])
			acc["com_jobs"] += b["jobs"]
			acc["com_demand"] += 1.4 * b["fill"] * float(b["area_mul"]) * lvf
			acc["c_base"] += b["jobs"] * lvf
		"com":
			acc["com_jobs"] += b["jobs"]
			acc["com_demand"] += 3.2 * b["fill"] * float(b["area_mul"]) * lvf
			acc["c_base"] += b["jobs"] * lvf * (1.1 if int(b.get("did", 0)) > 0 and districts.policy_on(int(b["did"]), "walk") else 1.0)
		"off":
			acc["off_jobs"] += b["jobs"]
			acc["o_base"] += b["jobs"] * lvf
		"ind":
			var sp_d: Dictionary = Districts.SPECS.get(str(b.get("dspec", "")), {})
			var green := 0.9 if int(b.get("did", 0)) > 0 and districts.policy_on(int(b["did"]), "green_ind") else 1.0
			acc["ind_jobs"] += b["jobs"]
			acc["ind_goods"] += 4.5 * b["fill"] * float(b["area_mul"]) * lvf * float(sp_d.get("goods", 1.0))
			acc["i_base"] += b["jobs"] * lvf * float(sp_d.get("tax", 1.0)) * green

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
			push_news("도시 등급 상승: %s! 보상 ₩%d · 새 건물이 해금되었습니다." % [m["name"], m["reward"]], state["event_pos"], -1, "milestone")
			milestone_reached.emit(state["milestone"])

func push_news(text: String, pos: Vector3, bid: int, kind: String) -> void:
	news.push_front({"text": text, "pos": pos, "bid": bid, "kind": kind, "day": state["day"]})
	if news.size() > 30:
		news.pop_back()
	state["event_text"] = text
	state["event_pos"] = pos
	state["event_building_id"] = bid
	notify.emit(text, kind)

func _first_util_why(why: String) -> Dictionary:
	for b in buildings:
		var w := str(b.get("util_why", ""))
		if (why != "" and w == why) or (why == "" and w != "" and w != "nogrid"):
			return b
	return {}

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
	elif int(state["util_nogrid"]) + int(state["util_lowpress"]) > 0:
		_shortage_t += dt
		if _shortage_t > 6.0:
			_shortage_t = -40.0
			if int(state["util_nogrid"]) > 0:
				var b2 := _first_util_why("nogrid")
				push_news("[전력망 단절] 건물 %d동이 발전소와 이어지지 않았습니다. 도로나 송전선으로 연결하세요." % int(state["util_nogrid"]), b2.get("pos", state["event_pos"]), b2.get("id", -1), "warn")
			else:
				var b3 := _first_util_why("")
				push_news("[수압 부족] 건물 %d동에 물이 닿지 않습니다. 배수지를 짓거나 상수도관으로 연결하세요." % int(state["util_lowpress"]), b3.get("pos", state["event_pos"]), b3.get("id", -1), "warn")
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
# Cars on the road: scales with population and follows the daily rhythm (출퇴근 rush hours, quiet nights).
# The profile averages 1.0 over the day, so the day's total traffic matches the population.
const TRAFFIC_PROFILE := [0.34, 0.3, 0.3, 0.3, 0.34, 0.55, 0.9, 1.7, 1.8, 1.3, 1.05, 1.05, 1.15, 1.05, 1.0, 1.05, 1.2, 1.7, 1.8, 1.4, 1.0, 0.8, 0.6, 0.45]

func base_vehicle_count() -> int:
	return clampi(12 + int(state["population"] / 55), 12, 200)

static func traffic_factor(hours: float) -> float:
	var h := int(floor(hours)) % 24
	var f: float = hours - floor(hours)
	return lerpf(float(TRAFFIC_PROFILE[h]), float(TRAFFIC_PROFILE[(h + 1) % 24]), f) / 1.0

var vehicle_limit: int = 300
var tick_interval_mul: float = 1.0
var _did_ver: int = -1
var _traffic_segs: Array = []
var _nids_cache: Array = []
var _nids_sig := Vector2i(-1, -1)
var _congested_segs: Dictionary = {}
var _road_upkeep_cache: int = 0
var _road_upkeep_sig := Vector2i(-1, -1)

func _cached_nids() -> Array:
	var sig := Vector2i(roads.nodes.size(), roads._next_node_id)
	if sig != _nids_sig:
		_nids_sig = sig
		_nids_cache = roads.nodes.keys()
	return _nids_cache

func target_vehicle_count() -> int:
	var ev: Dictionary = state.get("active_event", {})
	var ev_mul := float(ev.get("traffic_mul", 1.0)) if not ev.is_empty() else 1.0
	return clampi(int(float(base_vehicle_count()) * traffic_factor(float(state["time_hours"])) * ev_mul), 8, vehicle_limit)

# Trip ends: homes, workplaces, shops (sampled from the buildings, refreshed when the city changes)
var _trip_pool: Dictionary = {}
var _spawn_acc: float = 0.0
var _trip_pool_n: int = -1

func _refresh_trip_pool() -> void:
	if _trip_pool_n == buildings.size() and not _trip_pool.is_empty():
		return
	_trip_pool_n = buildings.size()
	var homes: Array = []
	var jobs: Array = []
	var shops: Array = []
	for b in buildings:
		if b["status"] != "active":
			continue
		if int(b["residents"]) > 0:
			homes.append(b)
		if int(b["jobs"]) > 0:
			jobs.append(b)
		if is_com_type(b["type"]) or b["type"] == "market":
			shops.append(b)
	var gates: Array = []
	for nid in roads.nodes.keys():
		if roads.nodes[nid].get("hw_conn", false):
			gates.append(int(nid))
	_trip_pool = {"home": homes, "job": jobs, "shop": shops, "gate": gates}

# Weighted pick: a few random candidates, the bigger one (more residents / jobs) wins
func _pick(kind: String, near: Vector3 = Vector3.INF) -> Dictionary:
	var arr: Array = _trip_pool.get(kind, [])
	if arr.is_empty():
		return {}
	var best: Dictionary = {}
	var best_s := -INF
	for k in range(4):
		var b: Dictionary = arr[rng.randi_range(0, arr.size() - 1)]
		var w := float(b["residents"]) if kind == "home" else float(b["jobs"])
		var s := log(1.0 + w)
		if near != Vector3.INF:
			s -= Vector2(b["pos"].x - near.x, b["pos"].z - near.z).length() / 1500.0   # people prefer nearer places
		if s > best_s:
			best_s = s
			best = b
	return best

# A commuting trip for the current hour: 출근 (home → work) in the morning, 퇴근 back in the evening,
# 장보기 (home ↔ shops) during the day, plus dynamic city event trips (행사 집중).
func _plan_trip() -> Array:
	_refresh_trip_pool()
	var h := float(state["time_hours"])
	var morning := h >= 6.0 and h < 10.0
	var evening := h >= 16.0 and h < 20.0
	var gates: Array = _trip_pool["gate"]
	var outside := not gates.is_empty() and rng.randf() < 0.12
	var purpose := "shop"
	var a: Dictionary = {}
	var b: Dictionary = {}
	var ev: Dictionary = state.get("active_event", {})
	var ev_bid: int = int(ev.get("bid", -1)) if not ev.is_empty() else -1
	if ev_bid >= 0 and _b_index.has(ev_bid) and rng.randf() < 0.22:
		purpose = "event"
		a = _pick("home")
		if a.is_empty():
			a = _pick("job")
		b = _b_index[ev_bid]
		if rng.randf() < 0.30:
			var tmp := a
			a = b
			b = tmp
	elif morning or (not evening and rng.randf() < 0.35):
		purpose = "work"
		a = _pick("home")
		b = _pick("job", a.get("pos", Vector3.INF))
	elif evening:
		purpose = "home"
		a = _pick("job")
		b = _pick("home", a.get("pos", Vector3.INF))
	else:
		a = _pick("home")
		b = _pick("shop", a.get("pos", Vector3.INF))
		if rng.randf() < 0.5:
			var t := a
			a = b
			b = t
	var from_n := ServiceFleet.node_of(self, a) if not a.is_empty() else -1
	var to_n := ServiceFleet.node_of(self, b) if not b.is_empty() else -1
	var from_bid: int = int(a.get("id", -1))
	var to_bid: int = int(b.get("id", -1))
	if outside and purpose != "event":
		var g: int = gates[rng.randi_range(0, gates.size() - 1)]
		if purpose == "home" or rng.randf() < 0.5:
			from_n = g
			from_bid = -2   # regional highway gate
		else:
			to_n = g
			to_bid = -2
		purpose = "regional"
	return [from_n, to_n, purpose, from_bid, to_bid]

func _spawn_vehicle() -> bool:
	var nids := _cached_nids()
	if nids.size() < 2:
		return false
	var trip := _plan_trip()
	var a: int = trip[0]
	var b: int = trip[1]
	if a < 0 or b < 0:
		# no homes or jobs yet: wander between random junctions like before
		a = nids[rng.randi_range(0, nids.size() - 1)]
		b = nids[rng.randi_range(0, nids.size() - 1)]
		trip[2] = ""
	if a == b:
		return false
	var route := roads.find_route(a, b)
	if not route["found"] or route["segments"].is_empty():
		return false
	var truck_p: float = 0.08 * (1.0 - float(state.get("freight_rail_share", 0.0)))
	var v := {
		"id": _next_v_id,
		"is_truck": rng.randf() < truck_p,   # freight is shifted off roads by cargo rail & seaports
		"lane": rng.randi_range(0, 2),
		"color_idx": rng.randi_range(0, 8),
		"nodes": route["nodes"],
		"segs": route["segments"],
		"idx": 0,
		"seg_id": route["segments"][0],
		"forward": roads.segments[route["segments"][0]]["start_id"] == route["nodes"][0],
		"t": rng.randf() * 0.3,
		"pos": Vector3.ZERO,
		"dir": Vector3.FORWARD
	}
	if trip[2] != "":
		v["trip"] = trip[2]
		v["from_bid"] = int(trip[3])
		v["to_bid"] = int(trip[4])
	var pose := roads.sample_lane_pose(roads.segments[v["seg_id"]], v["t"], v["forward"], v["lane"])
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

func signal_half() -> float:
	return RoadNetwork.SIGNAL_HALF * (0.75 if policy("smart_signal") else 1.0)   # adaptive signals cycle faster

func add_traffic(sid: int, amount: float) -> void:
	var seg: Dictionary = roads.segments.get(sid, {})
	if seg.is_empty():
		return
	if float(seg["traffic"]) == 0.0:
		_traffic_segs.append(sid)
	seg["traffic"] = float(seg["traffic"]) + amount

func _update_vehicles(dt: float) -> void:
	signal_waits = 0
	for sid in _traffic_segs:
		if roads.segments.has(sid):
			roads.segments[sid]["traffic"] = 0.0
	_traffic_segs.clear()
	var share: float = state["transit_share"]
	var target := int(float(target_vehicle_count()) * (1.0 - 0.5 * share))
	if vehicles.size() < target:
		# new trips start at a rate that closes the gap within a few seconds (independent of frame rate)
		_spawn_acc += dt * (2.0 + float(target - vehicles.size()) * 0.4)
		var tries := 0
		while _spawn_acc >= 1.0 and tries < 12:
			_spawn_acc -= 1.0
			tries += 1
			_spawn_vehicle()
		_spawn_acc = minf(_spawn_acc, 3.0)
	elif vehicles.size() > maxi(target * 3 / 2 + 6, vehicle_limit):
		vehicles.resize(mini(vehicles.size(), maxi(target, vehicle_limit)))
	var nids := _cached_nids()
	# Each simulated car stands for many trips (fixed over the day, so rush hours really load the roads);
	# riders on transit take cars off the road
	var trip_weight := maxf(1.0, float(state["population"]) / maxf(1.0, float(base_vehicle_count()) * 35.0)) * (1.0 - 0.85 * share)
	_pose_frame += 1
	var any_done := false
	for v in vehicles:
		_step_vehicle(v, dt, trip_weight, nids)
		if v.has("done"):
			any_done = true
	if any_done:
		var keep: Array[Dictionary] = []
		for v in vehicles:
			if not v.has("done"):
				keep.append(v)
		vehicles = keep
	for v in buses:
		_step_vehicle(v, dt, 2.0, nids)

# True when `seg` enters unsignalised junction nid as the lesser road (narrower than some other arm)
func _minor_approach(nid: int, seg: Dictionary) -> bool:
	var node: Dictionary = roads.nodes.get(nid, {})
	if node.is_empty() or node["hw_conn"]:
		return false
	var arms: Array = node["segments"]
	if arms.size() < 3 or roads.is_signalized(nid):
		return false
	var lanes: int = RoadNetwork.ROAD_SPECS[seg["type"]]["lanes"]
	for sid in arms:
		var o: Dictionary = roads.segments.get(sid, {})
		if not o.is_empty() and int(RoadNetwork.ROAD_SPECS[o["type"]]["lanes"]) > lanes:
			return true
	return false

func _step_vehicle(v: Dictionary, dt: float, trip_weight: float, nids: Array) -> void:
	if not roads.segments.has(v["seg_id"]):
		return
	var seg: Dictionary = roads.segments[v["seg_id"]]
	add_traffic(int(v["seg_id"]), trip_weight)
	var spec: Dictionary = RoadNetwork.ROAD_SPECS[seg["type"]]
	var spd: float = spec["speed"] * maxf(0.30, 1.0 - seg["congestion"] * 0.45)
	if v.has("bus_line"):
		spd *= 0.7
	var t_prev: float = v["t"]
	v["t"] += (spd * dt) / maxf(4.0, seg["length"])
	# Red light at the junction ahead: queue up behind the stop line (one car length per waiting car)
	var nidx: int = int(v["idx"]) + 1
	if float(v["t"]) > 0.6 and nidx < (v["nodes"] as Array).size() and nidx < (v["segs"] as Array).size() + 1:
		var end_n: int = v["nodes"][nidx]
		if roads.signal_red(end_n, int(v["seg_id"]), sig_clock, signal_half()):
			var key := int(v["seg_id"]) * 2 + (1 if v["forward"] else 0)
			var serial := int((sig_clock + float(end_n) * 3.7) / signal_half())
			var q: Array = _sig_q.get(key, [0, serial])
			if int(q[1]) != serial:
				q = [0, serial]
			var queued: bool = v.has("qslot") and int(v.get("qserial", -1)) == serial
			var slot: int = int(v["qslot"]) if queued else int(q[0])
			var t_stop := maxf(0.05, 1.0 - (roads.stop_offset(end_n) + 7.5 * float(slot)) / maxf(8.0, float(seg["length"])))
			if t_prev <= t_stop + 0.0001 and float(v["t"]) > t_stop:
				if not queued:
					# joins the back of the queue
					v["qslot"] = slot
					v["qserial"] = serial
					q[0] = slot + 1
					_sig_q[key] = q
				v["t"] = maxf(t_prev, t_stop)
				signal_waits += 1
		else:
			v.erase("qslot")
			# Yield junction: traffic from the minor road eases off before crossing the major one
			if float(v["t"]) > 0.82 and _minor_approach(end_n, seg):
				v["t"] = t_prev + (float(v["t"]) - t_prev) * 0.55
	var exact := true
	if pose_near_r2 < INF:
		var vp: Vector3 = v["pos"]
		exact = Vector2(vp.x - pose_focus.x, vp.z - pose_focus.z).length_squared() < pose_near_r2 or (_pose_frame + int(v["id"])) % 4 == 0
	if v["t"] >= 1.0:
		exact = true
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
			elif v.has("trip"):
				v["done"] = true   # arrived: the car parks and leaves the road
				return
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
	if not exact:
		return
	var ln := int(v.get("lane", 0))
	if int(seg.get("oneway", 0)) != 0 and int(v["id"]) % 2 == 1:
		ln += 8
	var pose := roads.lane_pose_fast(seg, v["t"], v["forward"], ln)
	v["pos"] = pose["pos"]
	v["dir"] = pose["dir"]

# ---------------------------------------------------------------------------
# Traffic routes & vehicle inspector (Stage 3)
# ---------------------------------------------------------------------------
const ROUTE_COLORS := {
	"commute": Color(0.22, 0.74, 0.98),   # sky blue: commuters / shoppers / regional cars
	"cargo": Color(0.98, 0.62, 0.14),     # amber: freight & trucks
	"bus": Color(0.14, 0.84, 0.54),       # emerald: city buses
	"service": Color(0.96, 0.30, 0.42),   # coral: emergency & municipal service
	"selected": Color(1.0, 0.90, 0.25)    # bright gold: single inspected vehicle
}

func find_vehicle(vid: int) -> Dictionary:
	if vid <= 0:
		return {}
	for v in vehicles:
		if int(v["id"]) == vid:
			return v
	for v in buses:
		if int(v["id"]) == vid:
			return v
	for u in fleet.units:
		if int(u["id"]) == vid:
			return u
	return {}

func _place_label(bid: int) -> String:
	if bid == -2:
		return "고속도로 (시외)"
	if bid <= 0:
		return "시내 도로"
	var b := get_building(bid)
	if b.is_empty():
		return "철거된 건물"
	var sp: Dictionary = BUILDING_SPECS[b["type"]]
	var nm := String(b.get("name", ""))
	return "%s (%s)" % [nm, sp["name"]] if nm != "" else "%s #%d" % [sp["name"], bid]

func vehicle_summary(v: Dictionary) -> Dictionary:
	var kind := "commute"
	var title := "트럭" if v.get("is_truck", false) else "승용차"
	var purpose := "시내 주행"
	var origin := ""
	var dest := ""
	if v.has("bus_line"):
		kind = "bus"
		var l := find_line(bus_lines, int(v["bus_line"]))
		title = "시내버스"
		purpose = "%s 순환 운행" % (l["name"] if not l.is_empty() else "버스 노선")
		origin = "정류장 %d곳 순환" % ((l["stops"] as Array).size() if not l.is_empty() else 0)
		dest = "일일 이용객 %s명" % _fmt(int(l.get("riders", 0))) if not l.is_empty() else ""
	elif v.has("svc"):
		var svc: String = str(v["svc"])
		kind = "cargo" if svc == "cargo" else "service"
		title = {"fire": "소방차", "ambulance": "구급차", "police": "순찰차", "garbage": "청소차", "cargo": "화물트럭"}.get(svc, "공공차량")
		var ph: String = str(v.get("phase", "out"))
		if ph == "work":
			purpose = {"fire": "화재 진압 중", "ambulance": "응급 처치 중", "garbage": "쓰레기 수거 중"}.get(svc, "현장 작업 중")
		elif ph == "back":
			purpose = "차고지 복귀 중"
		else:
			purpose = {"fire": "화재 긴급 출동", "ambulance": "응급 출동", "police": "치안 순찰", "garbage": "쓰레기 수거 이동", "cargo": "화물 배송"}.get(svc, "운행 중")
		origin = _place_label(int(v.get("home", -1)))
		dest = _place_label(int(v.get("target", -1))) if int(v.get("target", -1)) > 0 else "시내 구역"
	else:
		if v.get("is_truck", false):
			kind = "cargo"
		var tp: String = str(v.get("trip", ""))
		purpose = {"work": "출근 통행", "home": "퇴근 귀가", "shop": "쇼핑 · 외출", "regional": "광역 시외 통행", "event": "🎉 행사장 방문 이동"}.get(tp, "시내 주행")
		origin = _place_label(int(v.get("from_bid", -1)))
		dest = _place_label(int(v.get("to_bid", -1)))
	var seg_id := int(v.get("seg_id", -1))
	var spd_kmh := 0
	if roads.segments.has(seg_id):
		var sg: Dictionary = roads.segments[seg_id]
		var sp_ms: float = float(RoadNetwork.ROAD_SPECS[sg["type"]]["speed"]) * maxf(0.30, 1.0 - float(sg["congestion"]) * 0.45)
		if v.has("bus_line"):
			sp_ms *= 0.7
		spd_kmh = int(round(sp_ms * 3.6))
	var segs: Array = v.get("segs", [])
	var dist_m := 0.0
	var remain_m := 0.0
	var cur_idx: int = clampi(int(v.get("idx", 0)), 0, maxi(0, segs.size() - 1))
	var cur_t: float = clampf(float(v.get("t", 0.0)), 0.0, 1.0)
	for i in range(segs.size()):
		var sid: int = int(segs[i])
		if roads.segments.has(sid):
			var slen: float = float(roads.segments[sid]["length"])
			dist_m += slen
			if i == cur_idx:
				remain_m += slen * (1.0 - cur_t)
			elif i > cur_idx:
				remain_m += slen
	return {"id": int(v["id"]), "kind": kind, "title": title, "purpose": purpose, "origin": origin, "dest": dest,
		"speed_kmh": spd_kmh, "route_m": int(dist_m), "remain_m": int(round(remain_m)), "segs": segs,
		"color": ROUTE_COLORS.get(kind, ROUTE_COLORS["commute"])}

# Exact lane-following remaining polyline from a live vehicle's current position to its destination
func vehicle_remaining_path(v: Dictionary) -> Dictionary:
	var pts := PackedVector3Array()
	var segs: Array = v.get("segs", [])
	if segs.is_empty():
		return {"pts": pts, "remain_m": 0}
	var nodes: Array = v.get("nodes", [])
	var is_bus: bool = v.has("bus_line")
	var start_idx: int = clampi(int(v.get("idx", 0)), 0, segs.size() - 1)
	var t0: float = clampf(float(v.get("t", 0.0)), 0.0, 1.0)
	var ln: int = -1 if is_bus else int(v.get("lane", 0))
	var total_steps: int = segs.size() if is_bus else (segs.size() - start_idx)
	var remain_m := 0.0
	var last_p := Vector3.INF
	for step_i in range(total_steps):
		var k: int = (start_idx + step_i) % segs.size()
		var sid: int = int(segs[k])
		if not roads.segments.has(sid):
			continue
		var seg: Dictionary = roads.segments[sid]
		var slen: float = maxf(1.0, float(seg["length"]))
		var fwd: bool = bool(v.get("forward", true)) if step_i == 0 else (int(seg["start_id"]) == int(nodes[k]) if k < nodes.size() else true)
		var u0: float = t0 if step_i == 0 else 0.0
		var seg_ln: int = ln
		if not is_bus and int(seg.get("oneway", 0)) != 0 and int(v.get("id", 0)) % 2 == 1:
			seg_ln += 8
		remain_m += slen * (1.0 - u0)
		var samples: int = clampi(int(ceil(slen * (1.0 - u0) / 8.0)), 3, 40)
		for j in range(samples + 1):
			var u: float = lerpf(u0, 1.0, float(j) / float(samples))
			var p: Vector3 = roads.lane_pose_fast(seg, u, fwd, seg_ln)["pos"]
			if last_p == Vector3.INF or p.distance_squared_to(last_p) > 0.35:
				pts.append(p)
				last_p = p
	return {"pts": pts, "remain_m": int(round(remain_m))}

# ---------------------------------------------------------------------------
# Citizen (Pedestrian) profile & live walking route (Cities: Skylines style)
# ---------------------------------------------------------------------------
const CITIZEN_SURNAMES := ["김", "이", "박", "최", "정", "강", "조", "윤", "장", "임", "한", "오", "서", "신", "권", "황", "안", "송", "류", "전"]
const CITIZEN_GIVEN := ["민준", "서연", "지훈", "하은", "수빈", "도윤", "지우", "현우", "서아", "민서", "예준", "지민",
	"유진", "현준", "도현", "수아", "시우", "하윤", "지호", "채원", "준서", "지안", "건우", "예린"]

func _nearest_building_matching(pos: Vector3, max_r: float, pred: Callable) -> Dictionary:
	var best: Dictionary = {}
	var best_d2 := max_r * max_r
	for b in buildings_near(pos, max_r):
		if b["status"] != "active":
			continue
		if not pred.call(b):
			continue
		var bp: Vector3 = b["pos"]
		var d2 := (bp.x - pos.x) * (bp.x - pos.x) + (bp.z - pos.z) * (bp.z - pos.z)
		if d2 < best_d2:
			best_d2 = d2
			best = b
	return best

func _ensure_citizen_profile(p: Dictionary) -> void:
	if p.has("name"):
		return
	var pid: int = maxi(1, int(p.get("id", 1)))
	var h1: int = (pid * 2654435761) & 0x7FFFFFFF
	var h2: int = (pid * 1597334677) & 0x7FFFFFFF
	var age_g: String = str(p.get("age_group", "adult"))
	var age: int = 8 + (h1 % 6) if age_g == "child" else ((66 + (h1 % 16)) if age_g == "elderly" else (22 + (h1 % 36)))
	var edu_r: float = float(h2 % 1000) / 1000.0
	var edu_s := "고등"
	if age_g == "child":
		edu_s = "초등 재학"
	elif edu_r < float(state.get("edu_high", 0.15)):
		edu_s = "대졸"
	elif edu_r < float(state.get("edu_high", 0.15)) + float(state.get("edu_well", 0.25)):
		edu_s = "고졸"
	elif edu_r < float(state.get("edu_high", 0.15)) + float(state.get("edu_well", 0.25)) + float(state.get("edu_basic", 0.35)):
		edu_s = "중·초등"
	else:
		edu_s = "기초"
	var pos: Vector3 = p.get("wpos", p.get("pos", Vector3.ZERO))
	var home_b := _nearest_building_matching(pos, 750.0, func(b: Dictionary) -> bool: return int(b.get("residents", 0)) > 0)
	var work_b: Dictionary = {}
	if age_g == "child":
		work_b = _nearest_building_matching(pos, 900.0, func(b: Dictionary) -> bool: return b["type"] in ["school", "library", "university"])
	elif age_g == "elderly":
		work_b = _nearest_building_matching(pos, 900.0, func(b: Dictionary) -> bool: return b["type"] in ["welfare", "park", "plaza", "community", "hospital"])
	else:
		work_b = _nearest_building_matching(pos, 900.0, func(b: Dictionary) -> bool: return int(b.get("jobs", 0)) > 0 and not is_res_type(b["type"]))
	var shop_b := _nearest_building_matching(pos, 750.0, func(b: Dictionary) -> bool: return is_com_type(b["type"]) or b["type"] in ["market", "park", "plaza", "metro_station"])
	p["name"] = CITIZEN_SURNAMES[h1 % CITIZEN_SURNAMES.size()] + CITIZEN_GIVEN[h2 % CITIZEN_GIVEN.size()]
	p["age"] = age
	p["edu"] = edu_s
	p["home_bid"] = int(home_b.get("id", -1))
	p["work_bid"] = int(work_b.get("id", -1))
	p["shop_bid"] = int(shop_b.get("id", -1))

func citizen_summary(p: Dictionary) -> Dictionary:
	_ensure_citizen_profile(p)
	var pid: int = int(p.get("id", 1))
	var age: int = int(p.get("age", 30))
	var age_g: String = str(p.get("age_group", "adult"))
	var role := "어린이 · 학생" if age_g == "child" else ("어르신 · 은퇴자" if age_g == "elderly" else "성인 · 직장인")
	var pos: Vector3 = p.get("wpos", p.get("pos", Vector3.ZERO))
	var h := float(state.get("time_hours", 12.0))
	var spd := float(p.get("speed", 1.2))
	var home_bid: int = int(p.get("home_bid", -1))
	var work_bid: int = int(p.get("work_bid", -1))
	var shop_bid: int = int(p.get("shop_bid", -1))
	var dest_bid := -1
	var activity := "도보 이동 중"
	var act_ev: Dictionary = state.get("active_event", {})
	var park_v := sample_map("park", pos)
	var transit_v := transit_access(pos)
	if spd <= 0.01:
		activity = "대중교통 대기 중" if transit_v > 0.45 else "거리에서 휴식 · 대화 중"
		dest_bid = shop_bid if shop_bid > 0 else home_bid
	elif not act_ev.is_empty() and (pid % 4 == 0):
		dest_bid = int(act_ev.get("bid", -1))
		activity = "🎉 행사 관람 이동 중 (%s)" % str(act_ev.get("title", "")).split("·")[0].strip_edges()
	elif h >= 6.5 and h < 10.0:
		if age_g == "child":
			activity = "등교 중"; dest_bid = work_bid
		elif age_g == "elderly":
			activity = "아침 산책 · 외출 중"; dest_bid = work_bid if work_bid > 0 else shop_bid
		else:
			activity = "출근 이동 중"; dest_bid = work_bid
	elif h >= 16.5 and h < 20.5:
		activity = "하교 · 귀가 중" if age_g == "child" else ("저녁 산책 · 귀가 중" if age_g == "elderly" else "퇴근 귀가 중")
		dest_bid = home_bid
	elif h >= 20.5 or h < 6.5:
		activity = "야간 귀가 중"
		dest_bid = home_bid
	else:
		if age_g == "child":
			activity = "방과 후 활동 이동 중"; dest_bid = shop_bid if shop_bid > 0 else work_bid
		elif age_g == "elderly":
			activity = "복지관 · 장보기 이동 중"; dest_bid = work_bid if work_bid > 0 else shop_bid
		elif pid % 3 == 0:
			activity = "공원 산책 · 여가 중"; dest_bid = shop_bid
		else:
			activity = "장보기 · 외근 이동 중"; dest_bid = shop_bid if shop_bid > 0 else work_bid
	if dest_bid <= 0 or not _b_index.has(dest_bid):
		dest_bid = home_bid if _b_index.has(home_bid) else (work_bid if _b_index.has(work_bid) else shop_bid)
	var pm := float(state.get("pm25", 25.0))
	var happy := clampf(float(state.get("happiness", 0.72)) + minf(0.12, park_v * 0.12) + minf(0.08, transit_v * 0.08) - clampf((pm - 40.0) * 0.003, 0.0, 0.15), 0.15, 0.99)
	var mood := "오늘 도시 분위기가 활기차고 쾌적하네요!"
	if not act_ev.is_empty() and dest_bid == int(act_ev.get("bid", -1)):
		mood = "행사가 열린다고 해서 기대하며 가는 길이에요!"
	elif pm >= 65.0:
		mood = "초미세먼지가 심해서 마스크를 꼭 챙겼어요."
	elif float(state.get("rain", 0.0)) > 0.3:
		mood = "비가 내려서 발걸음을 서두르고 있어요."
	elif park_v > 0.55:
		mood = "주변에 녹지와 공원이 많아 걷기 참 좋아요!"
	elif transit_v > 0.65:
		mood = "지하철과 버스가 가까워 이동이 편리합니다."
	elif float(state.get("pir", 8.0)) > 12.0 and age_g == "adult":
		mood = "집값이 조금 부담되지만 일자리가 많아 만족해요."
	var home_label := _place_label(home_bid) if home_bid > 0 and _b_index.has(home_bid) else "한빛시 주거지"
	var work_label := _place_label(work_bid) if work_bid > 0 and _b_index.has(work_bid) else ("인근 학교" if age_g == "child" else ("지역 커뮤니티" if age_g == "elderly" else "시내 업무지구"))
	var dest_label := _place_label(dest_bid) if dest_bid > 0 and _b_index.has(dest_bid) else "인근 거리"
	var dist_m := 0
	if dest_bid > 0 and _b_index.has(dest_bid):
		var db: Dictionary = _b_index[dest_bid]
		dist_m = int(round(Vector2((db["pos"] as Vector3).x - pos.x, (db["pos"] as Vector3).z - pos.z).length()))
	return {
		"id": pid, "name": str(p["name"]), "age": age, "age_group": age_g, "role": role, "edu": str(p["edu"]),
		"activity": activity, "home_bid": home_bid, "work_bid": work_bid, "dest_bid": dest_bid,
		"home": home_label, "work": work_label, "dest": dest_label, "dist_m": dist_m,
		"happiness": int(round(happy * 100.0)), "mood": mood, "speed_kmh": int(round(spd * 3.6)),
		"color": p.get("col", Color(0.24, 0.94, 0.64))
	}

# Sidewalk walking polyline from a pedestrian's live position along their heading / toward destination
func citizen_walking_path(p: Dictionary) -> Dictionary:
	var pts := PackedVector3Array()
	var seg_id: int = int(p.get("seg", -1))
	if not roads.segments.has(seg_id):
		return {"pts": pts, "remain_m": 0}
	var seg: Dictionary = roads.segments[seg_id]
	var spec: Dictionary = RoadNetwork.ROAD_SPECS[seg["type"]]
	var side: float = float(p.get("side", 1.0))
	var lat: float = float(p.get("lat", 0.5))
	var dir_f: float = float(p.get("dir", 1.0))
	var t0: float = clampf(float(p.get("t", 0.5)), 0.0, 1.0)
	var t_end: float = 0.96 if dir_f > 0.0 else 0.04
	var sw_off: float = (float(spec["asphalt_w"]) * 0.5 + float(spec["sidewalk_w"]) * lat) * side
	var remain_m: float = absf(t_end - t0) * float(seg["length"])
	var n0: int = clampi(int(ceil(remain_m / 6.0)), 3, 28)
	for j in range(n0 + 1):
		var u: float = lerpf(t0, t_end, float(j) / float(n0))
		var c := roads.sample_pos(seg, u)
		var tv := roads.sample_tangent(seg, u)
		var r := Vector3(-tv.z, 0.0, tv.x).normalized()
		var wp := c + r * sw_off
		if not seg["is_bridge"] and int(seg.get("elev", 0)) == 0:
			wp.y = RoadNetwork.deck_y(seg, c, r)
		pts.append(wp)
	# If the citizen has a destination building, extend their sidewalk preview along the shortest road path (up to 5 segments)
	var info := citizen_summary(p)
	var dest_bid: int = int(info.get("dest_bid", -1))
	if dest_bid > 0 and _b_index.has(dest_bid):
		var from_n: int = int(seg["end_id"]) if dir_f > 0.0 else int(seg["start_id"])
		var to_n: int = ServiceFleet.node_of(self, _b_index[dest_bid])
		if from_n >= 0 and to_n >= 0 and from_n != to_n:
			var route := roads.find_route(from_n, to_n)
			if bool(route.get("found", false)):
				var rsegs: Array = route["segments"]
				var rnodes: Array = route["nodes"]
				var max_s := mini(rsegs.size(), 5)
				for si in range(max_s):
					var rsid: int = int(rsegs[si])
					if rsid == seg_id or not roads.segments.has(rsid):
						continue
					var rsg: Dictionary = roads.segments[rsid]
					var rsp: Dictionary = RoadNetwork.ROAD_SPECS[rsg["type"]]
					var fwd: bool = int(rsg["start_id"]) == int(rnodes[si])
					var roff: float = (float(rsp["asphalt_w"]) * 0.5 + float(rsp["sidewalk_w"]) * 0.55) * (1.0 if fwd else -1.0)
					var rlen: float = float(rsg["length"])
					remain_m += rlen
					var rn: int = clampi(int(ceil(rlen / 8.0)), 3, 24)
					for j in range(1, rn + 1):
						var u: float = float(j) / float(rn)
						if not fwd:
							u = 1.0 - u
						var c := roads.sample_pos(rsg, u)
						var tv := roads.sample_tangent(rsg, u)
						var r := Vector3(-tv.z, 0.0, tv.x).normalized()
						var wp := c + r * roff
						if not rsg["is_bridge"] and int(rsg.get("elev", 0)) == 0:
							wp.y = RoadNetwork.deck_y(rsg, c, r)
						pts.append(wp)
	return {"pts": pts, "remain_m": int(round(remain_m))}

# Live trips passing through road segment `sid` (for Traffic Routes view + road inspector)
func routes_for_segment(sid: int, max_routes: int = 36) -> Dictionary:
	var counts := {"commute": 0, "cargo": 0, "bus": 0, "service": 0}
	var trips: Array = []
	for v in buses:
		if (v["segs"] as Array).has(sid):
			counts["bus"] += 1
			if trips.size() < max_routes:
				trips.append({"kind": "bus", "segs": v["segs"], "color": v.get("bus_color", ROUTE_COLORS["bus"])})
	for u in fleet.units:
		if (u["segs"] as Array).has(sid):
			var k := "cargo" if str(u.get("svc", "")) == "cargo" else "service"
			counts[k] += 1
			if trips.size() < max_routes:
				trips.append({"kind": k, "segs": u["segs"], "color": ROUTE_COLORS[k]})
	for v in vehicles:
		if (v["segs"] as Array).has(sid):
			var k := "cargo" if v.get("is_truck", false) else "commute"
			counts[k] += 1
			if trips.size() < max_routes:
				trips.append({"kind": k, "segs": v["segs"], "color": ROUTE_COLORS[k]})
	return {"trips": trips, "counts": counts, "total": counts["commute"] + counts["cargo"] + counts["bus"] + counts["service"]}

# Live trips starting/ending at building `bid` (falls back to trips passing its frontage road if none currently active)
func routes_for_building(bid: int, max_routes: int = 32) -> Dictionary:
	var counts := {"commute": 0, "cargo": 0, "bus": 0, "service": 0}
	var trips: Array = []
	for u in fleet.units:
		if int(u.get("home", -1)) == bid or int(u.get("target", -1)) == bid:
			var k := "cargo" if str(u.get("svc", "")) == "cargo" else "service"
			counts[k] += 1
			if trips.size() < max_routes:
				trips.append({"kind": k, "segs": u["segs"], "color": ROUTE_COLORS[k]})
	for v in vehicles:
		if int(v.get("from_bid", -1)) == bid or int(v.get("to_bid", -1)) == bid:
			var k := "cargo" if v.get("is_truck", false) else "commute"
			counts[k] += 1
			if trips.size() < max_routes:
				trips.append({"kind": k, "segs": v["segs"], "color": ROUTE_COLORS[k]})
	var direct := not trips.is_empty()
	var b := get_building(bid)
	if not direct and not b.is_empty():
		var on := roads.nearest_on_segments(b["pos"], 48.0)
		if not on.is_empty():
			var rr := routes_for_segment(int(on["seg_id"]), max_routes)
			rr["direct"] = false
			return rr
	return {"trips": trips, "counts": counts, "total": counts["commute"] + counts["cargo"] + counts["bus"] + counts["service"], "direct": direct}

# ---------------------------------------------------------------------------
# Road prefabs (회전교차로 & 고속도로 다이아몬드 IC) & Milestone unlock summary
# ---------------------------------------------------------------------------
const ROAD_PREFABS := {
	"roundabout_s": {"name": "소형 회전교차로", "cost": 1800, "ms": 0, "radius": 44.0, "desc": "왕복 2차선 일방통행 순환 · 4방향 접속\n신호 없이 원활한 순환 (R: 회전)"},
	"roundabout_l": {"name": "대형 회전교차로", "cost": 4800, "ms": 1, "radius": 68.0, "desc": "왕복 4차선 일방통행 순환 · 4방향 접속\n간선도로 교차 정체 해소에 효과적 (R: 회전)"},
	"diamond_ic":   {"name": "고속도로 다이아몬드 IC", "cost": 14000, "ms": 3, "radius": 115.0, "desc": "고가 6차선 고속도로 + 지상 4차선 대로 + 1차선 연결 램프 4개\n고속도로와 시내 간선도로를 입체 연결 (R: 회전)"}
}

func is_prefab_unlocked(kind: String) -> bool:
	return is_unlocked_ms(int(ROAD_PREFABS.get(kind, {}).get("ms", 0)))

func _prefab_pt(center: Vector3, yaw: float, lx: float, lz: float) -> Vector3:
	var c := cos(yaw)
	var s := sin(yaw)
	var wx := center.x + lx * c - lz * s
	var wz := center.z + lx * s + lz * c
	return _h(wx, wz)

# Returns list of segment specs: {"a": Vector3, "b": Vector3, "mid": Variant, "rt": int, "elev": int, "ow": int, "yield_a": bool}
func _prefab_specs(kind: String, center: Vector3, yaw: float) -> Array:
	var out: Array = []
	if kind == "roundabout_s" or kind == "roundabout_l":
		var r: float = 26.0 if kind == "roundabout_s" else 42.0
		var spk: float = 18.0 if kind == "roundabout_s" else 24.0
		var rt: int = RoadNetwork.RoadType.TWO_LANE if kind == "roundabout_s" else RoadNetwork.RoadType.FOUR_LANE
		var ring: Array[Vector3] = []
		for k in range(4):
			var a := float(k) * PI * 0.5
			ring.append(_prefab_pt(center, yaw, cos(a) * r, sin(a) * r))
		for k in range(4):
			var a_mid := (float(k) + 0.5) * PI * 0.5
			var mid := _prefab_pt(center, yaw, cos(a_mid) * r * 1.358, sin(a_mid) * r * 1.358)
			out.append({"a": ring[k], "b": ring[(k + 1) % 4], "mid": mid, "rt": rt, "elev": 0, "ow": 1, "yield_a": true})
		for k in range(4):
			var a := float(k) * PI * 0.5
			var tip := _prefab_pt(center, yaw, cos(a) * (r + spk), sin(a) * (r + spk))
			out.append({"a": ring[k], "b": tip, "mid": null, "rt": rt, "elev": 0, "ow": 0, "yield_a": false})
	elif kind == "diamond_ic":
		# Elevated 6-lane highway overpass along X axis + ground 4-lane arterial along Z axis + 4 1-lane one-way ramps
		var hw_w := _prefab_pt(center, yaw, -116.0, 0.0)
		var r_w := _prefab_pt(center, yaw, -94.0, 0.0)
		var hw_wl := _prefab_pt(center, yaw, -46.0, 0.0)
		var hw_el := _prefab_pt(center, yaw, 46.0, 0.0)
		var r_e := _prefab_pt(center, yaw, 94.0, 0.0)
		var hw_e := _prefab_pt(center, yaw, 116.0, 0.0)
		out.append({"a": hw_w, "b": r_w, "mid": null, "rt": RoadNetwork.RoadType.SIX_LANE_HIGHWAY, "elev": 0, "ow": 0, "yield_a": false})
		out.append({"a": r_w, "b": hw_wl, "mid": null, "rt": RoadNetwork.RoadType.SIX_LANE_HIGHWAY, "elev": 0, "ow": 0, "yield_a": false})
		out.append({"a": hw_wl, "b": hw_el, "mid": null, "rt": RoadNetwork.RoadType.SIX_LANE_HIGHWAY, "elev": 1, "ow": 0, "yield_a": false})
		out.append({"a": hw_el, "b": r_e, "mid": null, "rt": RoadNetwork.RoadType.SIX_LANE_HIGHWAY, "elev": 0, "ow": 0, "yield_a": false})
		out.append({"a": r_e, "b": hw_e, "mid": null, "rt": RoadNetwork.RoadType.SIX_LANE_HIGHWAY, "elev": 0, "ow": 0, "yield_a": false})
		var ar_n := _prefab_pt(center, yaw, 0.0, -86.0)
		var ar_nm := _prefab_pt(center, yaw, 0.0, -30.0)
		var ar_sm := _prefab_pt(center, yaw, 0.0, 30.0)
		var ar_s := _prefab_pt(center, yaw, 0.0, 86.0)
		out.append({"a": ar_n, "b": ar_nm, "mid": null, "rt": RoadNetwork.RoadType.FOUR_LANE, "elev": 0, "ow": 0, "yield_a": false})
		out.append({"a": ar_nm, "b": ar_sm, "mid": null, "rt": RoadNetwork.RoadType.FOUR_LANE, "elev": 0, "ow": 0, "yield_a": false})
		out.append({"a": ar_sm, "b": ar_s, "mid": null, "rt": RoadNetwork.RoadType.FOUR_LANE, "elev": 0, "ow": 0, "yield_a": false})
		# 4 one-way ramps sharing exact highway nodes r_w / r_e and arterial nodes ar_nm / ar_sm
		out.append({"a": r_w, "b": ar_sm, "mid": _prefab_pt(center, yaw, -44.0, 22.0), "rt": RoadNetwork.RoadType.RAMP, "elev": 0, "ow": 1, "yield_a": false})
		out.append({"a": ar_sm, "b": r_e, "mid": _prefab_pt(center, yaw, 44.0, 22.0), "rt": RoadNetwork.RoadType.RAMP, "elev": 0, "ow": 1, "yield_a": false})
		out.append({"a": r_e, "b": ar_nm, "mid": _prefab_pt(center, yaw, 44.0, -22.0), "rt": RoadNetwork.RoadType.RAMP, "elev": 0, "ow": 1, "yield_a": false})
		out.append({"a": ar_nm, "b": r_w, "mid": _prefab_pt(center, yaw, -44.0, -22.0), "rt": RoadNetwork.RoadType.RAMP, "elev": 0, "ow": 1, "yield_a": false})
	return out

func evaluate_road_prefab(kind: String, center: Vector3, yaw: float) -> Dictionary:
	var sp: Dictionary = ROAD_PREFABS.get(kind, {})
	if sp.is_empty():
		return {"valid": false, "reason": "알 수 없는 프리팹", "cost": 0, "polylines": []}
	var cost: int = int(sp["cost"])
	var specs := _prefab_specs(kind, center, yaw)
	var polylines: Array = []
	for s in specs:
		var a: Vector3 = s["a"]
		var b: Vector3 = s["b"]
		var c := RoadNetwork.controls_from_mid(a, b, s["mid"])
		var pts: Array[Vector3] = []
		var elev: int = int(s["elev"])
		for i in range(13):
			var t := float(i) / 12.0
			var pt := RoadNetwork.eval_cubic(a, c[0], c[1], b, t)
			var gy := TerrainField.sample_height(pt.x, pt.z)
			if elev > 0:
				pt.y = maxf(gy, TerrainField.WATER_LEVEL) + RoadNetwork.ELEV_HEIGHT * clampf(minf(t, 1.0 - t) * 5.0, 0.0, 1.0)
			else:
				pt.y = maxf(pt.y, gy) + 0.35
			pts.append(pt)
		polylines.append([pts, RoadNetwork.half_total_width(int(s["rt"]))])
	if not is_prefab_unlocked(kind):
		return {"valid": false, "reason": "인구 %s명 달성 시 해금" % MILESTONES[int(sp["ms"])]["pop"], "cost": cost, "polylines": polylines}
	if int(state["treasury"]) < cost:
		return {"valid": false, "reason": "자금 부족", "cost": cost, "polylines": polylines}
	var hmin := INF
	var hmax := -INF
	for s in specs:
		for p in [s["a"], s["b"]]:
			var vp: Vector3 = p
			if not is_owned(vp):
				return {"valid": false, "reason": "소유하지 않은 토지입니다", "cost": cost, "polylines": polylines}
			var gy := TerrainField.sample_height(vp.x, vp.z)
			if gy < TerrainField.WATER_LEVEL + 0.5:
				return {"valid": false, "reason": "물 위에는 배치할 수 없습니다", "cost": cost, "polylines": polylines}
			hmin = minf(hmin, gy); hmax = maxf(hmax, gy)
	if hmax - hmin > 24.0:
		return {"valid": false, "reason": "경사가 너무 급합니다", "cost": cost, "polylines": polylines}
	return {"valid": true, "reason": "", "cost": cost, "polylines": polylines}

func place_road_prefab(kind: String, center: Vector3, yaw: float) -> bool:
	var ev := evaluate_road_prefab(kind, center, yaw)
	if not ev["valid"]:
		notify.emit(ev["reason"], "error")
		return false
	var specs := _prefab_specs(kind, center, yaw)
	var created: Array = []
	var yield_nodes: Array[int] = []
	for s in specs:
		var seg := roads.add_segment(s["a"], s["b"], int(s["rt"]), s["mid"], 6.0, int(s["elev"]))
		if not seg.is_empty():
			if int(s["ow"]) != 0:
				roads.set_oneway(int(seg["id"]), int(s["ow"]))
			if bool(s["yield_a"]):
				yield_nodes.append(int(seg["start_id"]))
			created.append(int(seg["id"]))
	if created.is_empty():
		return false
	for nid in yield_nodes:
		roads.set_signal_mode(nid, RoadNetwork.SIG_OFF)
	state["treasury"] -= int(ev["cost"])
	_after_road_change(created, [])
	notify.emit("%s 건설 완료 (-₩%s)" % [ROAD_PREFABS[kind]["name"], _fmt(int(ev["cost"]))], "info")
	return true

# Summary of everything newly unlocked at milestone index `idx` (drives Milestone Celebration popup)
func milestone_unlocks(idx: int) -> Dictionary:
	var ci := clampi(idx, 0, MILESTONES.size() - 1)
	var m: Dictionary = MILESTONES[ci]
	var prev_tiles: int = TILE_LIMITS[clampi(ci - 1, 0, TILE_LIMITS.size() - 1)] if ci > 0 else TILE_LIMITS[0]
	var now_tiles: int = TILE_LIMITS[clampi(ci, 0, TILE_LIMITS.size() - 1)]
	var r_names: Array[String] = []
	for rt in ROAD_MS.keys():
		if int(ROAD_MS[rt]) == ci:
			r_names.append(str(RoadNetwork.ROAD_SPECS[rt]["name"]))
	for pk in ROAD_PREFABS.keys():
		if int(ROAD_PREFABS[pk]["ms"]) == ci:
			r_names.append(str(ROAD_PREFABS[pk]["name"]))
	var z_names: Array[String] = []
	for z in ZONE_MS.keys():
		if int(ZONE_MS[z]) == ci and ZoneGrid.ZONE_INFO.has(z):
			z_names.append(str(ZoneGrid.ZONE_INFO[z]["name"]))
	var b_names: Array[String] = []
	for bk in BUILDING_SPECS.keys():
		var bsp: Dictionary = BUILDING_SPECS[bk]
		if int(bsp.get("ms", 0)) == ci and (int(bsp.get("cost", 0)) > 0 or bool(bsp.get("complex", false))):
			b_names.append(str(bsp["name"]))
	var p_names: Array[String] = []
	for pk in POLICIES.keys():
		if int(POLICIES[pk]["ms"]) == ci:
			p_names.append(str(POLICIES[pk]["name"]))
	var extras: Array[String] = []
	if ci == BUS_MS:
		extras.append("시내버스 노선")
	if ci == int(BUILDING_SPECS["metro_station"].get("ms", 4)):
		extras.append("지하철 노선")
	return {
		"idx": ci, "name": str(m["name"]), "pop": int(m["pop"]), "reward": int(m["reward"]),
		"prev_tiles": prev_tiles, "now_tiles": now_tiles,
		"roads": r_names, "zones": z_names, "buildings": b_names, "policies": p_names, "extras": extras
	}

# ---------------------------------------------------------------------------
# Stage 4: Terraforming brushes, tree brush & waterfront quays (지형 편집 · 조경)
# ---------------------------------------------------------------------------
const TREE_COST := 20
const QUAY_COST_10M := 120
const MAX_PLANTED_TREES := 6000

# Protects existing roads and buildings while terraforming
func _terrain_protected(wx: float, wz: float) -> bool:
	var p := Vector3(wx, 0.0, wz)
	if not is_owned(p):
		return true
	var on := roads.nearest_on_segments(p, 22.0)
	if not on.is_empty():
		var sg: Dictionary = roads.segments[on["seg_id"]]
		if float(on["dist"]) < RoadNetwork.half_total_width(sg["type"]) + 9.0:
			return true
	for b in buildings_near(p, 48.0):
		var bp: Vector3 = b["pos"]
		var r := Vector2(float(b["w"]), float(b["d"])).length() * 0.5 + 10.0
		if Vector2(bp.x - wx, bp.z - wz).length() < r:
			return true
	return false

func terraform(pos: Vector3, radius: float, mode: String, target_h: float = 0.0, strength: float = -1.0) -> int:
	if not is_owned(pos):
		return 0
	var s := strength
	if s <= 0.0:
		s = 3.2 if (mode == "raise" or mode == "lower") else (0.55 if mode == "flatten" else 0.50)
	var changed := TerrainField.sculpt(pos, radius, mode, s, target_h, Callable(self, "_terrain_protected"))
	if changed > 0:
		var cost := mini(int(state["treasury"]), changed * 4)
		state["treasury"] = maxi(0, int(state["treasury"]) - cost)
		# Keep planted trees seated on edited terrain
		var r2 := (radius + 20.0) * (radius + 20.0)
		var trees_moved := false
		for tr in planted_trees:
			var tp: Vector3 = tr["pos"]
			var dx := tp.x - pos.x; var dz := tp.z - pos.z
			if dx * dx + dz * dz <= r2:
				tr["pos"] = Vector3(tp.x, TerrainField.sample_height(tp.x, tp.z), tp.z)
				trees_moved = true
		if trees_moved:
			landscape_changed.emit()
	return changed

# kind: 0 = 소나무 (pine), 1 = 활엽수 (broadleaf), 2 = 벚나무 (cherry blossom)
func plant_trees(center: Vector3, radius: float, kind: int = 0) -> int:
	if not is_owned(center):
		notify.emit("소유하지 않은 토지입니다", "error")
		return 0
	if planted_trees.size() >= MAX_PLANTED_TREES:
		notify.emit("나무 최대 배치 수(%d그루)에 도달했습니다" % MAX_PLANTED_TREES, "error")
		return 0
	var target := clampi(int(round(radius * radius / 180.0)), 1, 14)
	var added := 0
	var min_sep := 7.5
	for _attempt in range(target * 4):
		if added >= target or planted_trees.size() >= MAX_PLANTED_TREES or int(state["treasury"]) < TREE_COST:
			break
		var ang := rng.randf() * TAU
		var rr := sqrt(rng.randf()) * radius
		var px := center.x + cos(ang) * rr
		var pz := center.z + sin(ang) * rr
		var p := Vector3(px, 0.0, pz)
		if not is_owned(p) or TerrainField.is_water(px, pz):
			continue
		var gy := TerrainField.sample_height(px, pz)
		if gy < TerrainField.WATER_LEVEL + 0.5:
			continue
		var on := roads.nearest_on_segments(p, 18.0)
		if not on.is_empty():
			var sg: Dictionary = roads.segments[on["seg_id"]]
			if float(on["dist"]) < RoadNetwork.half_total_width(sg["type"]) + 2.5 and int(sg.get("elev", 0)) >= 0:
				continue
		var blocked := false
		for b in buildings_near(p, 52.0):
			var bp: Vector3 = b["pos"]
			var br := Vector2(float(b["w"]), float(b["d"])).length() * 0.5 + 2.5
			if Vector2(bp.x - px, bp.z - pz).length() < br:
				blocked = true
				break
		if blocked:
			continue
		for tr in planted_trees:
			var tp: Vector3 = tr["pos"]
			if Vector2(tp.x - px, tp.z - pz).length() < min_sep:
				blocked = true
				break
		if blocked:
			continue
		state["treasury"] -= TREE_COST
		planted_trees.append({"pos": Vector3(px, gy, pz), "kind": clampi(kind, 0, 2), "scale": rng.randf_range(0.85, 1.30), "yaw": rng.randf() * TAU})
		added += 1
	if added > 0:
		landscape_changed.emit()
	return added

func erase_trees(center: Vector3, radius: float) -> int:
	var r2 := radius * radius
	var kept: Array = []
	var removed := 0
	for tr in planted_trees:
		var tp: Vector3 = tr["pos"]
		var dx := tp.x - center.x; var dz := tp.z - center.z
		if dx * dx + dz * dz <= r2:
			removed += 1
		else:
			kept.append(tr)
	if removed > 0:
		planted_trees = kept
		landscape_changed.emit()
	return removed

func evaluate_quay(a: Vector3, b: Vector3) -> Dictionary:
	var ab := Vector2(b.x - a.x, b.z - a.z)
	var L := ab.length()
	var cost := maxi(200, int(round(L / 10.0 * float(QUAY_COST_10M))))
	if L < 16.0:
		return {"valid": false, "reason": "길이가 너무 짧습니다 (최소 16m)", "cost": cost, "length": L, "deck_h": TerrainField.WATER_LEVEL + 3.2, "water_side": 1.0}
	if L > 360.0:
		return {"valid": false, "reason": "한 번에 최대 360m까지 건설할 수 있습니다", "cost": cost, "length": L, "deck_h": TerrainField.WATER_LEVEL + 3.2, "water_side": 1.0}
	if not is_owned(a) or not is_owned(b):
		return {"valid": false, "reason": "소유하지 않은 토지입니다", "cost": cost, "length": L, "deck_h": TerrainField.WATER_LEVEL + 3.2, "water_side": 1.0}
	if int(state["treasury"]) < cost:
		return {"valid": false, "reason": "자금 부족", "cost": cost, "length": L, "deck_h": TerrainField.WATER_LEVEL + 3.2, "water_side": 1.0}
	# Detect which side faces lower ground / water
	var dir := ab / L
	var rgt := Vector2(-dir.y, dir.x)
	var h_r := 0.0
	var h_l := 0.0
	for k in range(5):
		var t := float(k) / 4.0
		var mx := lerpf(a.x, b.x, t)
		var mz := lerpf(a.z, b.z, t)
		h_r += TerrainField.sample_height(mx + rgt.x * 16.0, mz + rgt.y * 16.0)
		h_l += TerrainField.sample_height(mx - rgt.x * 16.0, mz - rgt.y * 16.0)
	var water_side := 1.0 if h_r <= h_l else -1.0
	var land_h := maxf(h_r, h_l) / 5.0
	var deck_h := clampf(maxf(TerrainField.WATER_LEVEL + 3.4, land_h), TerrainField.WATER_LEVEL + 3.0, TerrainField.WATER_LEVEL + 14.0)
	return {"valid": true, "reason": "", "cost": cost, "length": L, "deck_h": deck_h, "water_side": water_side}

func build_quay(a: Vector3, b: Vector3) -> Dictionary:
	var ev := evaluate_quay(a, b)
	if not ev["valid"]:
		notify.emit(str(ev["reason"]), "error")
		return {}
	var dh: float = float(ev["deck_h"])
	var ws: float = float(ev["water_side"])
	var qa := Vector3(a.x, dh, a.z)
	var qb := Vector3(b.x, dh, b.z)
	TerrainField.grade_quay(qa, qb, dh, ws)
	var q := {"id": _next_quay_id, "a": qa, "b": qb, "deck_h": dh, "water_side": ws}
	_next_quay_id += 1
	quays.append(q)
	state["treasury"] -= int(ev["cost"])
	landscape_changed.emit()
	notify.emit("강변 호안 %dm 건설 완료 (-₩%s)" % [int(ev["length"]), _fmt(int(ev["cost"]))], "info")
	return q

func bulldoze_quay_near(pos: Vector3, r: float = 16.0) -> bool:
	var p2 := Vector2(pos.x, pos.z)
	for i in range(quays.size()):
		var q: Dictionary = quays[i]
		var a2 := Vector2((q["a"] as Vector3).x, (q["a"] as Vector3).z)
		var b2 := Vector2((q["b"] as Vector3).x, (q["b"] as Vector3).z)
		var ab := b2 - a2
		var l2 := maxf(ab.length_squared(), 0.01)
		var t := clampf((p2 - a2).dot(ab) / l2, 0.0, 1.0)
		var d := p2.distance_to(a2 + ab * t)
		if d <= r:
			quays.remove_at(i)
			landscape_changed.emit()
			return true
	return false

# ---------------------------------------------------------------------------
# City Simulator: ordinances, fare, deterministic seed & stress-test shocks
# ---------------------------------------------------------------------------
func set_sim_seed(seed_val: int) -> void:
	state["sim_seed"] = seed_val
	rng.seed = seed_val

func set_transit_fare(mult: float) -> void:
	state["transit_fare"] = clampf(mult, 0.5, 2.0)
	_instant_tick()

func set_traffic_control(key: String, on: bool) -> void:
	if key != "signal_opt" and key != "bus_priority":
		return
	state[key] = on
	_instant_tick()

func set_district_ordinance(id: int, k: String, val: float) -> bool:
	if not districts.set_ordinance(id, k, val):
		return false
	if k == "far_cap" or k == "height_cap":
		for b in buildings:
			if int(b.get("did", 0)) == id and b["zoned"] and not b.has("h_real"):
				var old_h: float = float(b["h"])
				_apply_level_stats(b)
				if absf(float(b["h"]) - old_h) > 0.4:
					building_updated.emit(b)
	_district_changed()
	return true

func _tick_shocks_day() -> void:
	if int(state.get("heatwave_days", 0)) > 0:
		state["heatwave_days"] = int(state["heatwave_days"]) - 1
		if int(state["heatwave_days"]) == 0:
			push_news("[기후] 폭염·열섬 경보가 해제되었습니다.", Vector3(TerrainField.WORLD_CENTER, 24.0, TerrainField.WORLD_CENTER), -1, "info")
	if int(state.get("outage_days", 0)) > 0:
		state["outage_days"] = int(state["outage_days"]) - 1
		if int(state["outage_days"]) == 0:
			state["outage_bid"] = -1
			push_news("[전력] 고장 발전소 복구가 완료되었습니다.", Vector3(TerrainField.WORLD_CENTER, 24.0, TerrainField.WORLD_CENTER), -1, "info")
	if int(state.get("closed_road_days", 0)) > 0:
		state["closed_road_days"] = int(state["closed_road_days"]) - 1
		if int(state["closed_road_days"]) == 0:
			var sid: int = int(state.get("closed_road_sid", -1))
			if sid >= 0:
				roads.set_segment_closed(sid, false)
			state["closed_road_sid"] = -1
			roads_changed.emit()
			push_news("[교통] 통제되었던 간선도로가 재개통되었습니다.", Vector3(TerrainField.WORLD_CENTER, 24.0, TerrainField.WORLD_CENTER), -1, "info")
	if int(state.get("aging_shock_days", 0)) > 0:
		state["aging_shock_days"] = int(state["aging_shock_days"]) - 1
		state["fertility"] = minf(float(state.get("fertility", 0.65)), 0.52)
		var nw: float = float(state.get("n_work", 0.0))
		var no: float = float(state.get("n_old", 0.0))
		var shift: float = nw * 0.0022
		state["n_work"] = maxf(0.0, nw - shift)
		state["n_old"] = no + shift
