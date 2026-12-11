class_name CityAITools
extends RefCounted

# Game actions exposed to the language model as OpenAI-style function tools.
# Coordinates are metres relative to the map centre: x = east(+)/west(-), y = north(+)/south(-).

var sim: CitySimulation
var main: Node            # MainCity (camera, speed); null in headless tests
var follow_camera: bool = true
var _last_error: String = ""

const ZONE_KEYS := {
	"res_low": ZoneGrid.Zone.RES_LOW, "res_mid": ZoneGrid.Zone.RES_MID, "res_high": ZoneGrid.Zone.RES_HIGH,
	"mixed": ZoneGrid.Zone.MIXED, "com_low": ZoneGrid.Zone.COM_LOW, "com_high": ZoneGrid.Zone.COM_HIGH,
	"office": ZoneGrid.Zone.OFFICE, "ind": ZoneGrid.Zone.IND, "none": ZoneGrid.Zone.NONE
}
const ZONE_LABELS := {"res_low": "1종 일반주거(단독·다가구)", "res_mid": "2종 일반주거(빌라)", "res_high": "3종 일반주거(아파트)",
	"mixed": "준주거(주상복합)", "com_low": "근린상업", "com_high": "일반상업", "office": "업무", "ind": "준공업", "none": "용도 해제"}
const ROAD_KEYS := {"two_lane": RoadNetwork.RoadType.TWO_LANE, "four_lane": RoadNetwork.RoadType.FOUR_LANE,
	"six_lane": RoadNetwork.RoadType.SIX_LANE_HIGHWAY, "expressway": RoadNetwork.RoadType.EXPRESSWAY}
const ELEV_KEYS := {"ground": RoadNetwork.Elev.GROUND, "elevated": RoadNetwork.Elev.ELEVATED, "tunnel": RoadNetwork.Elev.TUNNEL}
const TAX_KEYS := {"res": "tax_res", "com": "tax_com", "ind": "tax_ind", "office": "tax_off"}
const SPEEDS := [0.0, 1.0, 2.5, 5.0]

func _init(p_sim: CitySimulation, p_main: Node = null) -> void:
	sim = p_sim
	main = p_main
	sim.notify.connect(func(text: String, kind: String): if kind == "error": _last_error = text)

# ---------------------------------------------------------------------------
# Coordinates
# ---------------------------------------------------------------------------
static func to_world(x: float, y: float) -> Vector3:
	var wx := TerrainField.WORLD_CENTER + x
	var wz := TerrainField.WORLD_CENTER - y
	return Vector3(wx, TerrainField.sample_height(wx, wz) + 0.22, wz)

static func to_local(p: Vector3) -> Array:
	return [int(round(p.x - TerrainField.WORLD_CENTER)), int(round(TerrainField.WORLD_CENTER - p.z))]

static func _num(args: Dictionary, k: String, def: float) -> float:
	var v = args.get(k, def)
	if v == null:
		return def
	return float(v)

static func _pts(v) -> Array:
	var out: Array = []
	if v is Array:
		for p in v:
			if p is Array and p.size() >= 2:
				out.append(Vector2(float(p[0]), float(p[1])))
			elif p is Dictionary and p.has("x") and p.has("y"):
				out.append(Vector2(float(p["x"]), float(p["y"])))
	return out

func _focus(world: Vector3, dist: float = 420.0) -> void:
	if follow_camera and main != null and main.get("cam") != null:
		main.cam.focus_on(world, dist)

func _money() -> int:
	return int(sim.state["treasury"])

# ---------------------------------------------------------------------------
# Tool definitions (OpenAI "tools" format)
# ---------------------------------------------------------------------------
static func _fn(name: String, desc: String, props: Dictionary, required: Array = []) -> Dictionary:
	return {"type": "function", "function": {"name": name, "description": desc,
		"parameters": {"type": "object", "properties": props, "required": required}}}

static func _xy(desc: String = "") -> Dictionary:
	return {"x": {"type": "number", "description": "동(+)/서(-) 방향 좌표, 미터. " + desc}, "y": {"type": "number", "description": "북(+)/남(-) 방향 좌표, 미터"}}

static func definitions() -> Array:
	var pts := {"type": "array", "description": "[[x, y], ...] 좌표 목록 (미터)", "items": {"type": "array", "items": {"type": "number"}, "minItems": 2, "maxItems": 2}}
	var road_enum := {"type": "string", "enum": ROAD_KEYS.keys(), "description": "two_lane 2차선(용도지역 생김) · four_lane 4차선 대로 · six_lane 6차선 · expressway 도시고속도로(용도지역 없음)"}
	var defs: Array = []
	defs.append(_fn("get_city_status", "도시 현황: 날짜·인구·자금·수요(RCI)·전력/수도·세율·해금 항목·소유 토지 범위·강 위치·도로 연결 지점·건물 수. 계획 전에 먼저 호출하세요.", {}))
	defs.append(_fn("inspect_area", "특정 지점 주변 조사: 소유 여부, 지형 높이, 강(물) 포함 여부, 주변 도로·건물·용도지역, 지가·오염.",
		_merge(_xy(), {"radius": {"type": "number", "description": "조사 반경 (m, 50~800, 기본 250)"}}), ["x", "y"]))
	defs.append(_fn("build_road", "점들을 차례로 잇는 도로를 건설. 기존 도로와 만나면 교차로가 자동 생성되고 강을 건너면 교량이 됩니다.",
		{"points": pts, "road_type": road_enum, "elevation": {"type": "string", "enum": ELEV_KEYS.keys(), "description": "ground 지상(기본) · elevated 고가 · tunnel 터널"}}, ["points"]))
	defs.append(_fn("build_road_grid", "사각형 구역에 바둑판 도로망을 건설하고 가장 가까운 기존 도로와 자동 연결. 새 동네를 만들 때 가장 편리합니다.",
		_merge(_xy("구역 중심"), {"width": {"type": "number", "description": "동서 폭 m (100~1600)"}, "height": {"type": "number", "description": "남북 길이 m (100~1600)"},
			"spacing": {"type": "number", "description": "도로 간격 m (64~300, 기본 96)"}, "road_type": road_enum,
			"avenue_type": {"type": "string", "enum": ROAD_KEYS.keys(), "description": "외곽 도로 종류 (기본 four_lane, 잠겨 있으면 road_type)"},
			"rotation": {"type": "number", "description": "회전 각도(도), 기본 0"}}), ["x", "y", "width", "height"]))
	defs.append(_fn("zone_area", "원 안의 도로변 격자에 용도지역을 지정. 건물은 수요에 따라 시민이 자동으로 짓습니다.",
		_merge(_xy(), {"radius": {"type": "number", "description": "반경 m (20~600)"}, "zone": {"type": "string", "enum": ZONE_KEYS.keys(), "description": "res_low 1종주거 · res_mid 2종주거 · res_high 3종주거(아파트) · mixed 준주거 · com_low 근린상업 · com_high 일반상업 · office 업무 · ind 준공업 · none 해제"}}),
		["x", "y", "radius", "zone"]))
	defs.append(_fn("place_building", "공공시설·발전소 등 건물을 지정 위치 근처의 건설 가능한 곳에 배치 (도로변에 자동 정렬, 반경 250m 안에서 자리 탐색).",
		_merge(_xy(), {"type": {"type": "string", "description": "건물 종류 키 (예: wind, water, school, park, hospital, fire, police, landfill, solar ...)"},
			"rotation": {"type": "number", "description": "회전 각도(도), 기본 0"}}), ["type", "x", "y"]))
	defs.append(_fn("place_apartment_complex", "아파트 단지 부지를 지정 (주거 수요가 높으면 시장이 착공). 인구 2,800명 이후 해금.",
		_merge(_xy(), {"size": {"type": "string", "enum": ["S", "M", "L"], "description": "S 소단지 · M 중단지 · L 대단지"}}), ["x", "y", "size"]))
	defs.append(_fn("build_metro_line", "지하철 노선 건설: 좌표마다 역을 짓고(기존 역이 있으면 재사용) 순서대로 연결. 역 간격 최소 180m. 인구 6,000명 이후 해금.",
		{"stations": pts}, ["stations"]))
	defs.append(_fn("build_bus_line", "버스 노선: 좌표에서 가장 가까운 보도 있는 도로에 정류장을 만들고 순환 노선 개설. 정류장 간격 최소 100m.",
		{"stops": pts}, ["stops"]))
	defs.append(_fn("set_tax", "세율 설정 (%). 9~12%가 적정, 12% 초과 시 수요·행복도 급감.",
		{"category": {"type": "string", "enum": TAX_KEYS.keys()}, "percent": {"type": "number", "description": "0~29"}}, ["category", "percent"]))
	defs.append(_fn("set_budget", "서비스별 예산 배정 (50~150%). 유지비는 비례, 발전·처리 용량·차량 수는 완만하게(^0.7), 서비스 반경은 √예산으로 변함. 서비스: " + \
		", ".join(CitySimulation.BUDGET_KEYS.map(func(k): return "%s=%s" % [k, CitySimulation.BUDGET_NAMES[k]])),
		{"service": {"type": "string", "enum": CitySimulation.BUDGET_KEYS}, "percent": {"type": "number", "description": "50~150"}}, ["service", "percent"]))
	defs.append(_fn("set_policy", "도시 정책 시행/폐지.", {"policy": {"type": "string", "enum": CitySimulation.POLICIES.keys()}, "enabled": {"type": "boolean"}}, ["policy", "enabled"]))
	defs.append(_fn("buy_land", "좌표가 속한 1km×1km 토지 구역을 매입 (소유 토지와 맞닿아야 함). 소유하지 않은 땅에는 아무것도 지을 수 없습니다.", _xy(), ["x", "y"]))
	defs.append(_fn("bulldoze", "반경 안의 건물 또는 도로를 철거. 사용자가 철거를 원할 때만 사용하세요.",
		_merge(_xy(), {"radius": {"type": "number", "description": "반경 m (10~200)"}, "target": {"type": "string", "enum": ["buildings", "roads"]}}), ["x", "y", "radius", "target"]))
	defs.append(_fn("build_new_town", "660m×660m 신도시 택지개발: 간선도로·아파트 단지 4곳·중심상업지·학교·공원을 한 번에 조성 (비싼 사업).",
		_merge(_xy("신도시 중심"), {"rotation": {"type": "number", "description": "회전 각도(도)"}}), ["x", "y"]))
	defs.append(_fn("bank_loan", "은행 대출 받기/조기 상환. small 소액(₩30,000) · mid 기반시설(₩120,000, 인구 1,100+) · large 도시개발(₩400,000, 인구 6,000+). 매일 원리금이 예산에서 나가며 신용등급이 낮으면 거절됩니다.",
		{"loan": {"type": "string", "enum": ["small", "mid", "large"]}, "action": {"type": "string", "enum": ["take", "repay"]}}, ["loan", "action"]))
	defs.append(_fn("manage_district", "지구(동) 관리. create: 원 영역으로 새 지구 지정(name 선택) · paint: 기존 지구(name)를 원 영역만큼 확장 · erase: 원 영역의 지구 해제 · policy: 지구 정책 시행/해제(policy, enabled) · specialize: 지구 준공업 특화(spec) · rename: 이름 변경(new_name). 지구 정책: " + \
		", ".join(Districts.POLICIES.keys().map(func(k): return "%s=%s(%s)" % [k, Districts.POLICIES[k]["name"], Districts.POLICIES[k]["desc"]])) + ". 특화: " + \
		", ".join(Districts.SPECS.keys().filter(func(k): return k != "").map(func(k): return "%s=%s(%s)" % [k, Districts.SPECS[k]["name"], Districts.SPECS[k]["desc"]])) + ", none=일반.",
		_merge(_xy("원 중심 (create/paint/erase)"), {"action": {"type": "string", "enum": ["create", "paint", "erase", "policy", "specialize", "rename"]},
			"name": {"type": "string", "description": "지구 이름"}, "radius": {"type": "number", "description": "반경 m (30~600, 기본 200)"},
			"policy": {"type": "string", "enum": Districts.POLICIES.keys()}, "enabled": {"type": "boolean"},
			"spec": {"type": "string", "enum": ["none", "agri", "logistics", "hightech"]}, "new_name": {"type": "string"}}), ["action"]))
	defs.append(_fn("build_utility_line", "송전선(power) 또는 광역 상수도관(water)을 points 순서대로 잇습니다. 배전선·상수도관은 도로를 따라 자동으로 깔리므로, 도로와 떨어진 발전소·취수장이나 도로로 이어지지 않은 동네를 연결할 때만 쓰세요. 각 끝점은 발전·취수 시설, 도로, 또는 다른 선의 끝에서 40m 이내여야 합니다.",
		{"kind": {"type": "string", "enum": ["power", "water"]}, "points": {"type": "array", "items": {"type": "array", "items": {"type": "number"}}, "description": "[[x,y],[x,y],...] 2개 이상"}}, ["kind", "points"]))
	defs.append(_fn("set_game_speed", "게임 속도: 0 일시정지 · 1 보통 · 2 빠르게 · 3 매우 빠르게", {"speed": {"type": "integer", "enum": [0, 1, 2, 3]}}, ["speed"]))
	defs.append(_fn("move_camera", "카메라를 좌표로 이동해 사용자에게 보여 줌.", _merge(_xy(), {"distance": {"type": "number", "description": "카메라 거리 m (80~3000, 기본 450)"}}), ["x", "y"]))
	# City Simulator Lab tools (What-If, 4-step transport OD/V/C, Isochrone, Stress Tests, Reports)
	defs.append(_fn("baseline_snapshot", "What-If 정책 실험용 기준선(Baseline) 스냅샷을 저장하거나 기준선으로 복원합니다.",
		{"action": {"type": "string", "enum": ["capture", "restore"]}, "label": {"type": "string", "description": "기준선 이름 (선택)"}}, ["action"]))
	defs.append(_fn("step_simulation", "결정론적 시드로 시뮬레이션을 지정 일수만큼 고속 진행하고 기준선 대비 변화량(Δ)을 반환합니다.",
		{"days": {"type": "integer", "description": "진행 일수 (1~365)"}, "seed": {"type": "integer", "description": "결정론적 난수 시드 (선택)"}}, ["days"]))
	defs.append(_fn("compare_baseline", "현재 도시 상태를 기준선(Baseline)과 A/B 비교하고 지표별 변화량과 요인 분해를 반환합니다.", {}))
	defs.append(_fn("get_od_matrix", "4단계 거시 교통모형: 지구(권역) 간 OD 통행 행렬, 승용차/버스/지하철 분담률, 평균 통근시간을 계산합니다.",
		{"limit": {"type": "integer", "description": "상위 OD 통행쌍 개수 (기본 12)"}}))
	defs.append(_fn("get_bottlenecks", "BPR 링크 혼잡도(V/C) 기준 도로 병목 구간 Top 10과 좌표를 반환합니다.", {}))
	defs.append(_fn("analyze_isochrone", "지정 좌표에서 도보/대중교통/차량으로 N분 내 도달 가능한 인구·일자리·학교·병원·공원·지하철역을 분석합니다.",
		_merge(_xy("분석 기준점"), {"mode": {"type": "string", "enum": ["walk", "transit", "car"]}, "minutes": {"type": "number", "description": "도달 시간(분, 기본 30)"}}), ["x", "y"]))
	defs.append(_fn("inject_shock", "복원력 스트레스 테스트용 충격 시나리오를 주입하거나 해제합니다.",
		{"kind": {"type": "string", "enum": ["extreme_rain", "heatwave", "road_closure", "power_outage", "aging_shock", "clear"]},
			"days": {"type": "integer", "description": "충격 지속 일수 (기본 14)"}}, ["kind"]))
	defs.append(_fn("export_report", "시뮬레이션 시계열(csv), 공간 데이터(geojson), A/B 비교 보고서(html)를 파일로 내보냅니다.",
		{"format": {"type": "string", "enum": ["csv", "geojson", "html"]}, "path": {"type": "string", "description": "저장 경로 (비우면 기본 백업 폴더)"}}, ["format"]))
	defs.append(_fn("save_compare_scenario", "현재 도시 상태를 대안 슬롯(A/B/C)에 저장하고 기준선 대비 비용편익비(B/C)·30년 NPV 비교표를 반환합니다.",
		{"action": {"type": "string", "enum": ["save", "compare"]}, "slot": {"type": "string", "enum": ["A", "B", "C"]}, "label": {"type": "string", "description": "대안 이름 (선택)"}}, ["action"]))
	defs.append(_fn("run_policy_sweep", "세율·요금·혼잡통행료·용적률 중 하나를 5단계 자동 고속 시뮬레이션하고 파레토 최적점을 반환합니다.",
		{"param": {"type": "string", "enum": ["tax", "transit_fare", "congestion_toll", "far_cap"]}, "days": {"type": "integer", "description": "단계별 진행 일수 (기본 20)"}}, ["param"]))
	defs.append(_fn("analyze_peak_traffic", "시간대별(일평균/출근 AM/퇴근 PM/비첨두) 방향별 OD 통행과 교차로 HCM LOS(A~F) 등급을 분석하고 신호·버스 우선신호를 제어합니다.",
		{"period": {"type": "string", "enum": ["daily", "am_peak", "pm_peak", "off_peak"]},
			"signal_opt": {"type": "boolean", "description": "스마트 신호 최적화 켜기/끄기 (선택)"},
			"bus_priority": {"type": "boolean", "description": "버스 우선신호 켜기/끄기 (선택)"}}, []))
	defs.append(_fn("audit_city_health", "인구 피라미드·젠트리피케이션·탄소중립(Net-Zero)·에너지 덕 커브·불투수 침수 위험도와 상위 5대 AI 도시 처방전을 반환합니다. apply_action을 지정하면 처방을 즉시 적용합니다.",
		{"apply_action": {"type": "string", "enum": ["", "enable_signal_opt", "enable_bus_priority_fare", "expand_public_housing", "enable_congestion_toll", "green_netzero_package", "balance_tax_rate"]}}, []))
	return defs

static func _merge(a: Dictionary, b: Dictionary) -> Dictionary:
	var o := a.duplicate()
	o.merge(b, true)
	return o

# Short Korean label for the chat log
static func describe(name: String, args: Dictionary) -> String:
	var at := ""
	if args.has("x") and args.has("y"):
		at = " (%d, %d)" % [int(_num(args, "x", 0)), int(_num(args, "y", 0))]
	match name:
		"get_city_status": return "도시 현황 확인"
		"inspect_area": return "지역 조사" + at
		"build_road": return "도로 건설 · %d개 지점" % _pts(args.get("points", [])).size()
		"build_road_grid": return "바둑판 도로망 %dx%dm%s" % [int(_num(args, "width", 0)), int(_num(args, "height", 0)), at]
		"zone_area": return "용도지역 지정: %s%s" % [ZONE_LABELS.get(str(args.get("zone", "")), str(args.get("zone", ""))), at]
		"place_building":
			var t := str(args.get("type", ""))
			return "건설: %s%s" % [CitySimulation.BUILDING_SPECS[t]["name"] if CitySimulation.BUILDING_SPECS.has(t) else t, at]
		"place_apartment_complex": return "아파트 단지 부지 지정%s" % at
		"build_metro_line": return "지하철 노선 건설 · 역 %d곳" % _pts(args.get("stations", [])).size()
		"build_bus_line": return "버스 노선 개설 · 정류장 %d곳" % _pts(args.get("stops", [])).size()
		"set_tax": return "세율 조정: %s %s%%" % [str(args.get("category", "")), str(args.get("percent", ""))]
		"set_budget": return "예산 배정: %s %s%%" % [CitySimulation.BUDGET_NAMES.get(str(args.get("service", "")), str(args.get("service", ""))), str(args.get("percent", ""))]
		"set_policy": return "정책 %s: %s" % ["시행" if args.get("enabled", true) else "폐지", CitySimulation.POLICIES.get(str(args.get("policy", "")), {}).get("name", str(args.get("policy", "")))]
		"buy_land": return "토지 매입" + at
		"bulldoze": return "철거 (%s)%s" % ["건물" if str(args.get("target", "")) == "buildings" else "도로", at]
		"build_new_town": return "신도시 택지개발" + at
		"set_game_speed": return "게임 속도 %s" % str(args.get("speed", ""))
		"manage_district":
			var nm := str(args.get("name", ""))
			match str(args.get("action", "")):
				"create": return "지구 지정: %s%s" % [nm if nm != "" else "새 지구", at]
				"paint": return "지구 확장: %s%s" % [nm, at]
				"erase": return "지구 해제" + at
				"policy": return "[%s] 지구 정책 %s: %s" % [nm, "시행" if args.get("enabled", true) else "해제", Districts.POLICIES.get(str(args.get("policy", "")), {}).get("name", str(args.get("policy", "")))]
				"specialize": return "[%s] 산업 특화: %s" % [nm, str(args.get("spec", ""))]
				"rename": return "지구 이름 변경: %s → %s" % [nm, str(args.get("new_name", ""))]
			return "지구 관리"
		"build_utility_line": return "%s 설치 · %d개 지점" % ["송전선" if str(args.get("kind", "")) == "power" else "상수도관", _pts(args.get("points", [])).size()]
		"bank_loan": return "은행 대출 %s: %s" % ["받기" if str(args.get("action", "take")) == "take" else "조기 상환", str(args.get("loan", ""))]
		"move_camera": return "카메라 이동" + at
		"baseline_snapshot": return "시뮬레이터 기준선 %s" % ("고정" if str(args.get("action", "capture")) == "capture" else "복원")
		"step_simulation": return "고속 시뮬레이션 +%d일" % int(_num(args, "days", 30.0))
		"compare_baseline": return "기준선 대비 A/B 비교"
		"get_od_matrix": return "OD 통행 행렬 분석"
		"get_bottlenecks": return "도로 병목 Top 10 분석"
		"analyze_isochrone": return "등시선 도달권 분석" + at
		"inject_shock": return "스트레스 충격: %s" % str(args.get("kind", ""))
		"export_report": return "시뮬레이션 리포트 내보내기 (%s)" % str(args.get("format", "html"))
		"save_compare_scenario": return "대안 시나리오 %s (%s)" % ["저장" if str(args.get("action", "compare")) == "save" else "비교", str(args.get("slot", "A"))]
		"run_policy_sweep": return "정책 민감도 스윕 (%s)" % str(args.get("param", "tax"))
		"analyze_peak_traffic": return "첨두 교통 · 교차로 LOS 분석 (%s)" % str(args.get("period", "daily"))
		"audit_city_health": return "도시 종합 진단 · 처방 (%s)" % (str(args.get("apply_action", "")) if str(args.get("apply_action", "")) != "" else "진단")
	return name

# ---------------------------------------------------------------------------
# Dispatch
# ---------------------------------------------------------------------------
var _local_lab: SimLab

func _lab() -> SimLab:
	if main != null and main.get("sim_lab") != null:
		return main.sim_lab
	if _local_lab == null:
		_local_lab = SimLab.new()
	return _local_lab

func execute(name: String, args: Dictionary) -> Dictionary:
	_last_error = ""
	var out: Dictionary
	sim.begin_batch()   # many edits in one tool call → one stats refresh at the end
	match name:
		"get_city_status": out = get_city_status()
		"inspect_area": out = inspect_area(args)
		"build_road": out = build_road(args)
		"build_road_grid": out = build_road_grid(args)
		"zone_area": out = zone_area(args)
		"place_building": out = place_building(args)
		"place_apartment_complex": out = place_complex(args)
		"build_metro_line": out = build_metro_line(args)
		"build_bus_line": out = build_bus_line(args)
		"set_tax": out = set_tax(args)
		"set_budget": out = set_budget(args)
		"set_policy": out = set_policy(args)
		"buy_land": out = buy_land(args)
		"bulldoze": out = bulldoze(args)
		"build_new_town": out = build_new_town(args)
		"set_game_speed": out = set_game_speed(args)
		"bank_loan": out = bank_loan(args)
		"manage_district": out = manage_district(args)
		"build_utility_line": out = build_utility_line(args)
		"move_camera": out = move_camera(args)
		"baseline_snapshot": out = tool_baseline_snapshot(args)
		"step_simulation": out = tool_step_simulation(args)
		"compare_baseline": out = tool_compare_baseline()
		"get_od_matrix": out = tool_get_od_matrix(args)
		"get_bottlenecks": out = tool_get_bottlenecks()
		"analyze_isochrone": out = tool_analyze_isochrone(args)
		"inject_shock": out = tool_inject_shock(args)
		"export_report": out = tool_export_report(args)
		"save_compare_scenario": out = tool_save_compare_scenario(args)
		"run_policy_sweep": out = tool_run_policy_sweep(args)
		"analyze_peak_traffic": out = tool_analyze_peak_traffic(args)
		"audit_city_health": out = tool_audit_city_health(args)
		_: out = {"ok": false, "error": "알 수 없는 도구: " + name}
	sim.end_batch()
	if not out.has("money"):
		out["money"] = _money()
	return out

# One-line Korean result for the chat log
static func summarize(out: Dictionary) -> String:
	if not out.get("ok", false):
		return "실패: " + str(out.get("error", "알 수 없는 오류"))
	return str(out.get("summary", "완료"))

# ---------------------------------------------------------------------------
# Read-only tools
# ---------------------------------------------------------------------------
func get_city_status() -> Dictionary:
	var st := sim.state
	var ms: int = st["milestone"]
	var next_ms := {}
	if ms + 1 < CitySimulation.MILESTONES.size():
		next_ms = {"name": CitySimulation.MILESTONES[ms + 1]["name"], "population": CitySimulation.MILESTONES[ms + 1]["pop"]}
	# Owned land as rectangles in local coordinates
	var owned: Array = []
	var bmin := Vector2(INF, INF)
	var bmax := Vector2(-INF, -INF)
	for t in sim.owned_tiles.keys():
		var a := to_local(Vector3(t.x * CitySimulation.TILE, 0, (t.y + 1) * CitySimulation.TILE))
		var b := to_local(Vector3((t.x + 1) * CitySimulation.TILE, 0, t.y * CitySimulation.TILE))
		owned.append([a[0], a[1], b[0], b[1]])
		bmin = Vector2(minf(bmin.x, a[0]), minf(bmin.y, a[1]))
		bmax = Vector2(maxf(bmax.x, b[0]), maxf(bmax.y, b[1]))
	# River centre line across the owned area
	var river: Array = []
	if bmin.x < INF:
		var y := bmin.y
		while y <= bmax.y + 1.0:
			var wz := TerrainField.WORLD_CENTER - y
			var cxw := TerrainField.river_center_x(wz)
			# actual water edges at this latitude (the floodplain can be much wider than the channel)
			var wb := cxw
			while wb > cxw - 3000.0 and RoadNetwork.is_water(Vector3(wb, 0, wz)):
				wb -= 4.0
			var eb := cxw
			while eb < cxw + 3000.0 and RoadNetwork.is_water(Vector3(eb, 0, wz)):
				eb += 4.0
			river.append({"y": int(y), "center_x": int(round(cxw - TerrainField.WORLD_CENTER)),
				"west_bank_x": int(round(wb - TerrainField.WORLD_CENTER)), "east_bank_x": int(round(eb - TerrainField.WORLD_CENTER))})
			y += 256.0
	# Road ends to connect new roads to (dead ends and regional highway interchanges inside owned land)
	var conn: Array = []
	for n in sim.roads.nodes.values():
		var deg: int = (n["segments"] as Array).size()
		if (deg == 1 or n.get("hw_conn", false)) and sim.is_owned(n["pos"]):
			var l := to_local(n["pos"])
			conn.append({"x": l[0], "y": l[1], "kind": "고속도로 나들목" if n.get("hw_conn", false) else "막다른 도로 끝"})
	conn.sort_custom(func(a, b): return Vector2(a["x"], a["y"]).length() < Vector2(b["x"], b["y"]).length())
	if conn.size() > 16:
		conn.resize(16)
	var counts := {}
	var probs := {}
	for b in sim.buildings:
		counts[b["type"]] = int(counts.get(b["type"], 0)) + 1
		for p in b.get("problems", []):
			probs[p] = int(probs.get(p, 0)) + 1
	var zc := {}
	var empty_cells := 0
	for c in sim.zones.cells.values():
		var zk := _zone_key(int(c["zone"]))
		zc[zk] = int(zc.get(zk, 0)) + 1
		if int(c["zone"]) != 0 and int(c["bid"]) < 0:
			empty_cells += 1
	var unl_z: Array = []
	for k in ZONE_KEYS.keys():
		if k != "none" and sim.is_zone_unlocked(ZONE_KEYS[k]):
			unl_z.append(k)
	var unl_r: Array = []
	for k in ROAD_KEYS.keys():
		if sim.is_road_unlocked(ROAD_KEYS[k]):
			unl_r.append(k)
	var unl_b: Array = []
	for k in CitySimulation.BUILDING_SPECS.keys():
		if not CitySimulation.ZONED_TYPES.has(k) and sim.is_building_unlocked(k):
			unl_b.append(k)
	var road_len := 0.0
	for s in sim.roads.segments.values():
		if not s.get("regional", false):
			road_len += float(s["length"])
	return {"ok": true, "summary": "인구 %d명 · 자금 ₩%d" % [st["population"], _money()],
		"date": sim.date_string(), "city_name": st["city_name"], "population": st["population"], "money": _money(),
		"daily_net_income": st["daily_net"], "happiness": snappedf(float(st["happiness"]), 0.01), "unemployment": snappedf(float(st["unemployment"]), 0.01),
		"milestone": CitySimulation.MILESTONES[ms]["name"], "next_milestone": next_ms,
		"demand": {"residential": snappedf(float(st["demand_r"]), 0.01), "commercial": snappedf(float(st["demand_c"]), 0.01), "industrial": snappedf(float(st["demand_i"]), 0.01), "office": snappedf(float(st["demand_o"]), 0.01)},
		"power": {"production": int(st["power_prod"]), "use": int(st["power_use"])}, "water": {"production": int(st["water_prod"]), "use": int(st["water_use"])},
		"garbage_handled_ratio": snappedf(float(st["garbage_ratio"]), 0.01), "sewage_untreated_ratio": snappedf(float(st["sewage_untreated"]), 0.01),
		"pm25": int(st["pm25"]), "traffic_flow": snappedf(float(st["traffic_flow"]), 0.01),
		"tax_percent": {"res": int(round(float(st["tax_res"]) * 100.0)), "com": int(round(float(st["tax_com"]) * 100.0)), "ind": int(round(float(st["tax_ind"]) * 100.0)), "office": int(round(float(st["tax_off"]) * 100.0))},
		"owned_land_rects_xy": owned, "owned_bounds": [int(bmin.x), int(bmin.y), int(bmax.x), int(bmax.y)] if bmin.x < INF else [],
		"land_tiles": {"owned": sim.owned_tiles.size(), "max": sim.max_tiles()},
		"river": river, "road_connection_points": conn, "road_length_m": int(road_len),
		"buildings": counts, "building_problems": probs, "zone_cells": zc, "zoned_cells_without_building": empty_cells,
		"unlocked": {"zones": unl_z, "roads": unl_r, "buildings": unl_b},
		"service_budget_percent": _budget_pcts(),
		"policies_on": (st["policies"] as Dictionary).keys(), "metro_lines": sim.metro_lines.size(), "bus_lines": sim.bus_lines.size(),
		"bank": {"credit_grade": sim.credit_grade(), "debt": sim.total_debt(), "daily_repayment": int(st["upkeep_loans"]),
			"loans": (st["loans"] as Array).map(func(l): return {"loan": l["id"], "days_left": int(l["left"]), "daily": int(l["daily"])})},
		"districts": _district_list(),
		"traffic": {"flow": snappedf(float(st["traffic_flow"]), 0.01), "signalized_junctions": _count_signals(), "cars_waiting_at_red": sim.signal_waits,
			"oneway_streets": sim.roads.segments.values().filter(func(s): return int(s.get("oneway", 0)) != 0).size(), "most_congested": _congested(4)},
		"service_vehicles": {"fire_avg_response_s": int(sim.fleet.avg("fire")), "fires_without_engine": int(sim.fleet.stats["fire_unreached"]),
			"ambulance_avg_response_s": int(sim.fleet.avg("ems")), "ambulance_failed_calls": int(sim.fleet.stats["ems_failed"]),
			"cargo_trucks": sim.fleet.count("cargo"), "cargo_terminals": int(sim.state.get("cargo_terminals", 0)),
			"garbage_reach_m": int(UtilityNet.GARBAGE_REACH)},
		"utility_networks": {"power_grids_with_plants": int(st["power_grids"]), "buildings_off_grid": int(st["util_nogrid"]), "buildings_low_water_pressure": int(st["util_lowpress"]),
			"sewage_out_of_plant_reach_m3": int(st["sewage_unserved"]), "lines": sim.util.lines.size(), "water_reach_m": int(UtilityNet.WATER_REACH), "sewer_reach_m": int(UtilityNet.SEWER_REACH)}}

func _budget_pcts() -> Dictionary:
	var o := {}
	for k in CitySimulation.BUDGET_KEYS:
		o[k] = int(round(sim.budget(k) * 100.0))
	return o

func _count_signals() -> int:
	var n := 0
	for nid in sim.roads.nodes.keys():
		if sim.roads.is_signalized(nid):
			n += 1
	return n

func _congested(k: int) -> Array:
	var segs: Array = sim.roads.segments.values().filter(func(s): return not s.get("regional", false))
	segs.sort_custom(func(x, y): return float(x["congestion"]) > float(y["congestion"]))
	var out: Array = []
	for s in segs.slice(0, k):
		if float(s["congestion"]) < 0.6:
			break
		var m := to_local(sim.roads.sample_pos(s, 0.5))
		out.append({"x": m[0], "y": m[1], "road": RoadNetwork.ROAD_SPECS[s["type"]]["name"], "congestion": snappedf(float(s["congestion"]), 0.01), "segment_id": s["id"]})
	return out

func _district_list() -> Array:
	var out: Array = []
	for d in sim.districts.list:
		var id := int(d["id"])
		var c := to_local(sim.districts.centroid(id))
		var s: Dictionary = sim.district_stats.get(id, {})
		out.append({"name": d["name"], "center": c, "area_cells": sim.districts.cell_count(id), "population": int(s.get("pop", 0)),
			"jobs": int(s.get("jobs", 0)), "policies": (d["policies"] as Dictionary).keys(), "specialization": d["spec"]})
	return out

static func _zone_key(z: int) -> String:
	for k in ZONE_KEYS.keys():
		if int(ZONE_KEYS[k]) == z:
			return k
	return str(z)

func inspect_area(args: Dictionary) -> Dictionary:
	var x := _num(args, "x", 0.0)
	var y := _num(args, "y", 0.0)
	var r := clampf(_num(args, "radius", 250.0), 50.0, 800.0)
	var c := to_world(x, y)
	var hmin := INF
	var hmax := -INF
	var water := 0
	var owned := 0
	var n := 0
	for i in range(-4, 5):
		for j in range(-4, 5):
			var off := Vector2(i, j) * (r / 4.0)
			if off.length() > r:
				continue
			var wx := c.x + off.x
			var wz := c.z + off.y
			var h := TerrainField.sample_height(wx, wz)
			hmin = minf(hmin, h)
			hmax = maxf(hmax, h)
			if h < TerrainField.WATER_LEVEL + 0.5:
				water += 1
			if sim.is_owned(Vector3(wx, 0, wz)):
				owned += 1
			n += 1
	var segs := sim.roads.segments_near(Rect2(c.x - r, c.z - r, r * 2.0, r * 2.0))
	var road_types := {}
	for sg in segs:
		var nm: String = RoadNetwork.ROAD_SPECS[sg["type"]]["name"]
		road_types[nm] = int(road_types.get(nm, 0)) + 1
	var near := sim.roads.nearest_on_segments(c, 1500.0)
	var nearest := {}
	if not near.is_empty():
		var l := to_local(near["pos"])
		nearest = {"x": l[0], "y": l[1], "distance": int(near["dist"])}
	var bcount := {}
	for b in sim.buildings:
		if Vector2(b["pos"].x - c.x, b["pos"].z - c.z).length() <= r:
			bcount[b["type"]] = int(bcount.get(b["type"], 0)) + 1
	var zc := {}
	for cell in sim.zones.cells.values():
		if Vector2(cell["pos"].x - c.x, cell["pos"].z - c.z).length() <= r:
			var zk := _zone_key(int(cell["zone"]))
			zc[zk] = int(zc.get(zk, 0)) + 1
	var res := {"ok": true, "center": [int(x), int(y)], "radius": int(r),
		"owned_ratio": snappedf(float(owned) / float(maxi(n, 1)), 0.01), "water_ratio": snappedf(float(water) / float(maxi(n, 1)), 0.01),
		"height_min": int(hmin), "height_max": int(hmax), "roads": road_types, "nearest_road": nearest,
		"buildings": bcount, "zone_cells": zc,
		"land_value": int(sim.sample_map("lv", c)), "pollution": snappedf(sim.sample_map("poll", c), 0.01), "nimby": snappedf(sim.sample_map("nimby", c), 0.01)}
	res["summary"] = "소유 %d%% · 물 %d%% · 도로 %d개 · 건물 %d동" % [int(res["owned_ratio"] * 100), int(res["water_ratio"] * 100), segs.size(), _sum(bcount)]
	return res

static func _sum(d: Dictionary) -> int:
	var s := 0
	for v in d.values():
		s += int(v)
	return s

# ---------------------------------------------------------------------------
# Roads
# ---------------------------------------------------------------------------
# Dry-land pieces (>= 30 m) of the straight line a-b, in local coordinates
func _land_runs(a: Vector2, b: Vector2) -> Array:
	var L := a.distance_to(b)
	var n := maxi(2, int(L / 6.0))
	var runs: Array = []
	var start = null
	var last := a
	for i in range(n + 1):
		var p := a.lerp(b, float(i) / float(n))
		var dry := not RoadNetwork.is_water(to_world(p.x, p.y))
		if dry and start == null:
			start = p
		elif not dry and start != null:
			if (start as Vector2).distance_to(last) >= 30.0:
				runs.append([start, last])
			start = null
		if dry:
			last = p
	if start != null and (start as Vector2).distance_to(last) >= 30.0:
		runs.append([start, last])
	return runs

func _road_type(args: Dictionary, key: String, def: String) -> int:
	return int(ROAD_KEYS.get(str(args.get(key, def)), ROAD_KEYS[def]))

# A road end the model placed on the river is carried on along the road's direction to the bank
# (AI coordinates are approximate); gives up after 600 m
static func _to_bank(p: Vector3, away: Vector3) -> Vector3:
	if not RoadNetwork.is_water(p):
		return p
	var d := Vector3(away.x, 0.0, away.z).normalized()
	if d.length_squared() < 0.5:
		return p
	var q := p
	for i in range(150):
		q += d * 4.0
		if not RoadNetwork.is_water(q):
			q += d * 12.0
			q.y = TerrainField.sample_height(q.x, q.z) + 0.22
			return q
	return p

func _build_piece(a: Vector3, b: Vector3, rt: int, elev: int) -> Dictionary:
	if not sim.is_road_unlocked(rt):
		return {"ok": false, "error": "이 도로 종류는 아직 잠겨 있습니다"}
	var a2 := _to_bank(a, a - b)
	var b2 := _to_bank(b, b - a)
	a = a2
	b = b2
	for p in [a, b, (a + b) * 0.5]:
		if not sim.is_owned(p):
			var l := to_local(p)
			return {"ok": false, "error": "소유하지 않은 토지입니다 (%d, %d). buy_land로 먼저 매입하세요" % [l[0], l[1]]}
	var cost := sim.road_cost(a, b, rt, null, elev)
	if _money() < cost:
		return {"ok": false, "error": "자금 부족 (₩%d 필요, 보유 ₩%d)" % [cost, _money()]}
	_last_error = ""
	var res := sim.build_road(a, b, rt, null, elev)
	if res.is_empty() or (res.get("created", []) as Array).is_empty():
		return {"ok": false, "error": _last_error if _last_error != "" else "도로를 만들 수 없습니다 (너무 짧거나 이미 있는 도로)"}
	return {"ok": true, "cost": cost, "segments": (res["created"] as Array).size()}

func build_road(args: Dictionary) -> Dictionary:
	var pts := _pts(args.get("points", []))
	if pts.size() < 2:
		return {"ok": false, "error": "points에 좌표가 2개 이상 필요합니다"}
	if pts.size() > 40:
		return {"ok": false, "error": "한 번에 40개 지점까지 가능합니다"}
	var rt := _road_type(args, "road_type", "two_lane")
	var elev := int(ELEV_KEYS.get(str(args.get("elevation", "ground")), 0))
	var built := 0
	var cost := 0
	var errors: Array = []
	for i in range(pts.size() - 1):
		var a: Vector2 = pts[i]
		var b: Vector2 = pts[i + 1]
		# Very long legs are split so the road follows the terrain
		var pieces := maxi(1, int(ceil(a.distance_to(b) / 400.0)))
		for k in range(pieces):
			var pa := a.lerp(b, float(k) / float(pieces))
			var pb := a.lerp(b, float(k + 1) / float(pieces))
			var r := _build_piece(to_world(pa.x, pa.y), to_world(pb.x, pb.y), rt, elev)
			if r["ok"]:
				built += 1
				cost += int(r["cost"])
			else:
				errors.append("구간 %d: %s" % [i + 1, r["error"]])
	if built > 0:
		var mid: Vector2 = (pts[0] + pts[pts.size() - 1]) * 0.5
		_focus(to_world(mid.x, mid.y), clampf(pts[0].distance_to(pts[pts.size() - 1]) * 1.1, 250.0, 2200.0))
	var out := {"ok": built > 0, "pieces_built": built, "cost": cost, "errors": errors}
	if built == 0:
		out["error"] = errors[0] if not errors.is_empty() else "건설 실패"
	out["summary"] = "도로 %d구간 · ₩%d%s" % [built, cost, (" · 실패 %d" % errors.size()) if not errors.is_empty() else ""]
	return out

func build_road_grid(args: Dictionary) -> Dictionary:
	var cx := _num(args, "x", 0.0)
	var cy := _num(args, "y", 0.0)
	var w := clampf(_num(args, "width", 400.0), 100.0, 1600.0)
	var h := clampf(_num(args, "height", 300.0), 100.0, 1600.0)
	var sp := clampf(_num(args, "spacing", 96.0), 64.0, 300.0)
	var rot := deg_to_rad(_num(args, "rotation", 0.0))
	var rt := _road_type(args, "road_type", "two_lane")
	var at := _road_type(args, "avenue_type", "four_lane")
	if not sim.is_road_unlocked(at):
		at = rt
	if not sim.is_road_unlocked(rt):
		return {"ok": false, "error": "이 도로 종류는 아직 잠겨 있습니다"}
	var nx := maxi(1, int(round(w / sp)))
	var ny := maxi(1, int(round(h / sp)))
	var stepx := w / float(nx)
	var stepy := h / float(ny)
	var xf := func(u: float, v: float) -> Vector2:
		return Vector2(cx, cy) + Vector2(u, v).rotated(rot)
	var lines: Array = []   # [Vector2 a, Vector2 b, type]
	for j in range(ny + 1):
		var v := -h * 0.5 + float(j) * stepy
		lines.append([xf.call(-w * 0.5, v), xf.call(w * 0.5, v), at if (j == 0 or j == ny) else rt])
	for i in range(nx + 1):
		var u := -w * 0.5 + float(i) * stepx
		lines.append([xf.call(u, -h * 0.5), xf.call(u, h * 0.5), at if (i == 0 or i == nx) else rt])
	# Grid streets stop at the river bank: each line is clipped to its dry-land runs (no dead-end bridges)
	var wet := 0
	var probes := 0
	for gx in range(-4, 5):
		for gy in range(-4, 5):
			var q: Vector2 = xf.call(w * 0.5 * float(gx) / 4.0, h * 0.5 * float(gy) / 4.0)
			probes += 1
			if RoadNetwork.is_water(to_world(q.x, q.y)):
				wet += 1
	if float(wet) / float(probes) > 0.35:
		return {"ok": false, "error": "구역의 %d%%가 강입니다. 바둑판 도로망은 육지에 두세요 (강을 건너려면 build_road로 양쪽 강변을 잇는 다리 하나를 놓으세요)" % int(100.0 * wet / probes)}
	var clipped: Array = []
	var dropped_water := 0
	for ln in lines:
		var runs := _land_runs(ln[0], ln[1])
		if runs.size() != 1 or (runs[0][0] as Vector2).distance_to(ln[0]) > 1.0 or (runs[0][1] as Vector2).distance_to(ln[1]) > 1.0:
			dropped_water += 1
		for run in runs:
			clipped.append([run[0], run[1], ln[2]])
	lines = clipped
	if lines.is_empty():
		return {"ok": false, "error": "구역 전체가 물 위입니다"}
	# Land & budget check before building anything
	var est := 0
	for ln in lines:
		var a: Vector2 = ln[0]
		var b: Vector2 = ln[1]
		for p in [a, b, (a + b) * 0.5]:
			if not sim.is_owned(to_world(p.x, p.y)):
				return {"ok": false, "error": "구역 일부가 소유하지 않은 토지입니다 (%d, %d). 범위를 줄이거나 buy_land로 매입하세요" % [int(p.x), int(p.y)]}
		est += sim.road_cost(to_world(a.x, a.y), to_world(b.x, b.y), ln[2], null, 0)
	if est > _money():
		return {"ok": false, "error": "예상 비용 ₩%d가 보유 자금 ₩%d보다 많습니다. 범위를 줄이거나 간격을 넓히세요" % [est, _money()]}
	var old_nodes: Array = []
	for nd in sim.roads.nodes.values():
		old_nodes.append(nd["pos"])
	var built := 0
	var cost := 0
	var errors: Array = []
	for ln in lines:
		var a: Vector2 = ln[0]
		var b: Vector2 = ln[1]
		var r := _build_piece(to_world(a.x, a.y), to_world(b.x, b.y), ln[2], 0)
		if r["ok"]:
			built += 1
			cost += int(r["cost"])
		else:
			errors.append(r["error"])
	# Connect the grid to the existing network (nearest old node outside the grid to the nearest grid corner/edge point)
	var connected := false
	var link_len := 0.0
	if built > 0 and not old_nodes.is_empty():
		var edge_pts: Array = []
		for t in range(9):
			var f := float(t) / 8.0
			edge_pts.append(xf.call(-w * 0.5 + w * f, -h * 0.5))
			edge_pts.append(xf.call(-w * 0.5 + w * f, h * 0.5))
			edge_pts.append(xf.call(-w * 0.5, -h * 0.5 + h * f))
			edge_pts.append(xf.call(w * 0.5, -h * 0.5 + h * f))
		var best_d := INF
		var best_a := Vector3.ZERO
		var best_b := Vector3.ZERO
		for op in old_nodes:
			var ol: Array = to_local(op)
			var ov := Vector2(ol[0], ol[1])
			var inside := (ov - Vector2(cx, cy)).rotated(-rot)
			if absf(inside.x) <= w * 0.5 + 4.0 and absf(inside.y) <= h * 0.5 + 4.0:
				continue
			for ep in edge_pts:
				var d: float = ov.distance_to(ep)
				if d < best_d:
					best_d = d
					best_a = to_world(ep.x, ep.y)
					best_b = op
		if best_d < 900.0 and best_d > 6.0:
			var r2 := _build_piece(best_a, best_b, rt, 0)
			if r2["ok"]:
				connected = true
				link_len = best_d
				cost += int(r2["cost"])
		elif best_d <= 6.0:
			connected = true
	_focus(to_world(cx, cy), clampf(maxf(w, h) * 1.3, 300.0, 2400.0))
	if dropped_water > 0:
		errors.append("도로 %d줄은 강에 걸려 강변에서 끊었습니다" % dropped_water)
	var out := {"ok": built > 0, "lines_built": built, "lines_planned": lines.size(), "cost": cost, "connected_to_existing_roads": connected,
		"connector_length_m": int(link_len), "errors": errors}
	if built == 0:
		out["error"] = errors[0] if not errors.is_empty() else "건설 실패"
	out["summary"] = "도로망 %d/%d줄 · ₩%d · %s" % [built, lines.size(), cost, "기존 도로와 연결됨" if connected else "기존 도로와 연결 안 됨"]
	return out

# ---------------------------------------------------------------------------
# Zoning & buildings
# ---------------------------------------------------------------------------
func zone_area(args: Dictionary) -> Dictionary:
	var zk := str(args.get("zone", ""))
	if not ZONE_KEYS.has(zk):
		return {"ok": false, "error": "알 수 없는 용도지역: " + zk}
	var z: int = ZONE_KEYS[zk]
	if not sim.is_zone_unlocked(z):
		return {"ok": false, "error": "%s 용도는 아직 잠겨 있습니다 (도시 등급이 더 올라야 함)" % ZONE_LABELS[zk]}
	var c := to_world(_num(args, "x", 0.0), _num(args, "y", 0.0))
	var r := clampf(_num(args, "radius", 100.0), 20.0, 600.0)
	if not sim.is_owned(c):
		return {"ok": false, "error": "소유하지 않은 토지입니다"}
	var before := 0
	var inside := 0
	for cell in sim.zones.cells.values():
		if Vector2(cell["pos"].x - c.x, cell["pos"].z - c.z).length() <= r:
			inside += 1
			if int(cell["zone"]) == z:
				before += 1
	if inside == 0:
		return {"ok": false, "error": "이 범위에 도로변 격자가 없습니다. 먼저 2·4·6차선 도로를 건설하세요"}
	sim.paint_zone(c, r, z)
	var after := 0
	for cell in sim.zones.cells.values():
		if int(cell["zone"]) == z and Vector2(cell["pos"].x - c.x, cell["pos"].z - c.z).length() <= r:
			after += 1
	_focus(c, clampf(r * 3.0, 250.0, 1800.0))
	return {"ok": true, "cells_in_area": inside, "cells_zoned": after, "newly_zoned": after - before,
		"summary": "%s %d칸 지정 (신규 %d)" % [ZONE_LABELS[zk], after, after - before]}

func _spiral(center: Vector3, max_r: float, try_fn: Callable) -> Dictionary:
	var radii := [0.0, 18.0, 36.0, 60.0, 90.0, 125.0, 165.0, 210.0, 260.0]
	for rr in radii:
		if rr > max_r:
			break
		var steps := 1 if rr == 0.0 else 10
		for k in range(steps):
			var a := TAU * float(k) / float(steps)
			var p: Vector3 = center + Vector3(cos(a), 0.0, sin(a)) * rr
			p.y = TerrainField.sample_height(p.x, p.z)
			var r: Dictionary = try_fn.call(p)
			if r.get("valid", false):
				return r
	return {}

func place_building(args: Dictionary) -> Dictionary:
	var t := str(args.get("type", ""))
	if not CitySimulation.BUILDING_SPECS.has(t):
		return {"ok": false, "error": "알 수 없는 건물 종류: %s" % t}
	if CitySimulation.ZONED_TYPES.has(t):
		return {"ok": false, "error": "%s은(는) 용도지역을 지정하면 시민이 짓습니다 (zone_area 사용)" % CitySimulation.BUILDING_SPECS[t]["name"]}
	if t == "metro_station":
		return {"ok": false, "error": "지하철역은 build_metro_line으로 노선과 함께 지으세요"}
	var spec: Dictionary = CitySimulation.BUILDING_SPECS[t]
	if not sim.is_building_unlocked(t):
		return {"ok": false, "error": "%s은(는) 인구 %s명 달성 시 해금됩니다" % [spec["name"], CitySimulation.MILESTONES[spec.get("ms", 0)]["pop"]]}
	if _money() < int(spec["cost"]):
		return {"ok": false, "error": "자금 부족 (₩%d 필요, 보유 ₩%d)" % [spec["cost"], _money()]}
	var yaw := deg_to_rad(_num(args, "rotation", 0.0))
	var c := to_world(_num(args, "x", 0.0), _num(args, "y", 0.0))
	var first_reason := ""
	var found := _spiral(c, 260.0, func(p: Vector3) -> Dictionary:
		var ev := sim.evaluate_placement(t, p, yaw)
		if not ev["valid"] and first_reason == "":
			first_reason = str(ev.get("reason", ""))
		return ev)
	if found.is_empty():
		return {"ok": false, "error": "반경 260m 안에 지을 곳이 없습니다: %s" % first_reason}
	var n0 := sim.buildings.size()
	_last_error = ""
	if not sim.place_service(t, found["pos"], found["yaw"]):
		return {"ok": false, "error": _last_error if _last_error != "" else "배치 실패"}
	var b: Dictionary = sim.buildings[sim.buildings.size() - 1] if sim.buildings.size() > n0 else {}
	var l := to_local(found["pos"])
	_focus(found["pos"], 260.0)
	var out := {"ok": true, "type": t, "name": spec["name"], "x": l[0], "y": l[1], "cost": spec["cost"], "building_id": b.get("id", -1),
		"coverage_radius_m": int(spec.get("radius", 0)), "summary": "%s 건설 (%d, %d) · ₩%d" % [spec["name"], l[0], l[1], spec["cost"]]}
	if not b.is_empty() and sim.util.access_of(sim, b).is_empty():
		var on := sim.roads.nearest_on_segments(b["pos"], UtilityNet.MAX_LEN)
		var hint := ""
		if not on.is_empty():
			var rl := to_local(on["pos"])
			hint = " build_utility_line로 [[%d,%d],[%d,%d]]를 이으세요." % [l[0], l[1], rl[0], rl[1]]
		out["warning"] = "도로에서 %dm 넘게 떨어져 전력·상수도망에 연결되지 않았습니다.%s" % [int(UtilityNet.LINK_R), hint]
		out["summary"] += " · ⚠ 망 미연결"
	return out

func place_complex(args: Dictionary) -> Dictionary:
	var size := str(args.get("size", "M")).to_upper()
	if not CitySimulation.COMPLEX_SIZES.has(size):
		size = "M"
	var c := to_world(_num(args, "x", 0.0), _num(args, "y", 0.0))
	var first_reason := ""
	var found := _spiral(c, 260.0, func(p: Vector3) -> Dictionary:
		var ev := sim.evaluate_complex(size, p, 0.0)
		if not ev["valid"] and first_reason == "":
			first_reason = str(ev.get("reason", ""))
		return ev)
	if found.is_empty():
		return {"ok": false, "error": "단지를 놓을 곳이 없습니다: %s" % first_reason}
	if not sim.place_complex(size, found["pos"], found["yaw"]):
		return {"ok": false, "error": _last_error if _last_error != "" else "배치 실패"}
	var l := to_local(found["pos"])
	_focus(found["pos"], 420.0)
	return {"ok": true, "x": l[0], "y": l[1], "size": size, "summary": "아파트 %s 부지 지정 (%d, %d) — 주거 수요가 높으면 착공" % [CitySimulation.COMPLEX_SIZES[size]["name"], l[0], l[1]]}

# ---------------------------------------------------------------------------
# Transit
# ---------------------------------------------------------------------------
func build_metro_line(args: Dictionary) -> Dictionary:
	var pts := _pts(args.get("stations", []))
	if pts.size() < 2:
		return {"ok": false, "error": "역 좌표가 2개 이상 필요합니다"}
	if not sim.is_building_unlocked("metro_station"):
		return {"ok": false, "error": "지하철은 인구 %s명 달성 시 해금됩니다" % CitySimulation.MILESTONES[CitySimulation.BUILDING_SPECS["metro_station"]["ms"]]["pop"]}
	var lid := sim.metro_begin_line()
	var placed := 0
	var errors: Array = []
	for i in range(pts.size()):
		var c := to_world(pts[i].x, pts[i].y)
		var ok := false
		var reason := ""
		for rr in [0.0, 25.0, 50.0, 80.0, 120.0]:
			for k in range(1 if rr == 0.0 else 8):
				var a := TAU * float(k) / 8.0
				var p: Vector3 = c + Vector3(cos(a), 0.0, sin(a)) * rr
				_last_error = ""
				if sim.metro_extend(lid, p, 0.0):
					ok = true
					break
				if reason == "":
					reason = _last_error
				if _last_error.begins_with("자금") or _last_error.begins_with("역 간격"):
					break
			if ok:
				break
		if ok:
			placed += 1
		else:
			errors.append("역 %d (%d, %d): %s" % [i + 1, int(pts[i].x), int(pts[i].y), reason])
	sim.metro_finish_line(lid)
	var line := sim.find_line(sim.metro_lines, lid)
	if line.is_empty() or placed < 2:
		return {"ok": false, "error": "노선을 만들지 못했습니다 — " + ("; ".join(errors) if not errors.is_empty() else "역이 2곳 미만"), "errors": errors}
	_focus(to_world((pts[0].x + pts[pts.size() - 1].x) * 0.5, (pts[0].y + pts[pts.size() - 1].y) * 0.5), 1400.0)
	return {"ok": true, "line": line["name"], "stations": placed, "errors": errors, "summary": "%s 개통 · 역 %d곳" % [line["name"], placed]}

func build_bus_line(args: Dictionary) -> Dictionary:
	var pts := _pts(args.get("stops", []))
	if pts.size() < 2:
		return {"ok": false, "error": "정류장 좌표가 2개 이상 필요합니다"}
	var lid := sim.bus_begin_line()
	var placed := 0
	var errors: Array = []
	for i in range(pts.size()):
		var c := to_world(pts[i].x, pts[i].y)
		var on := sim.roads.nearest_on_segments(c, 200.0)
		if on.is_empty():
			errors.append("정류장 %d: 200m 안에 도로가 없습니다" % (i + 1))
			continue
		var e := sim.bus_add_stop(lid, on["pos"])
		if e == "":
			placed += 1
		else:
			errors.append("정류장 %d: %s" % [i + 1, e])
	sim.bus_finish_line(lid)
	var line := sim.find_line(sim.bus_lines, lid)
	if line.is_empty():
		return {"ok": false, "error": "버스 노선을 만들지 못했습니다 — " + "; ".join(errors), "errors": errors}
	return {"ok": true, "line": line["name"], "stops": placed, "errors": errors, "summary": "버스 %s 개통 · 정류장 %d곳" % [line["name"], placed]}

# ---------------------------------------------------------------------------
# Budget, policy, land, demolition, misc
# ---------------------------------------------------------------------------
func set_tax(args: Dictionary) -> Dictionary:
	var k := str(args.get("category", ""))
	if not TAX_KEYS.has(k):
		return {"ok": false, "error": "category는 res/com/ind/office 중 하나입니다"}
	var p := clampf(_num(args, "percent", 9.0), 0.0, 29.0)
	sim.state[TAX_KEYS[k]] = p / 100.0
	sim.run_tick(0.0)
	return {"ok": true, "category": k, "percent": p, "summary": "%s 세율 %d%%" % [{"res": "주거", "com": "상업", "ind": "산업", "office": "업무"}[k], int(p)]}

func set_budget(args: Dictionary) -> Dictionary:
	var k := str(args.get("service", ""))
	if not CitySimulation.BUDGET_KEYS.has(k):
		return {"ok": false, "error": "service는 %s 중 하나입니다" % "/".join(CitySimulation.BUDGET_KEYS)}
	var p := clampf(_num(args, "percent", 100.0), 50.0, 150.0)
	sim.set_budget(k, p / 100.0)
	return {"ok": true, "service": k, "percent": int(round(sim.budget(k) * 100.0)), "daily_upkeep": int(round(sim.budget_base_upkeep(k) * sim.budget(k))),
		"summary": "%s 예산 %d%%" % [CitySimulation.BUDGET_NAMES[k], int(round(sim.budget(k) * 100.0))]}

func set_policy(args: Dictionary) -> Dictionary:
	var k := str(args.get("policy", ""))
	if not CitySimulation.POLICIES.has(k):
		return {"ok": false, "error": "알 수 없는 정책: " + k}
	var on := bool(args.get("enabled", true))
	_last_error = ""
	if not sim.set_policy(k, on):
		return {"ok": false, "error": _last_error if _last_error != "" else "정책을 바꿀 수 없습니다"}
	return {"ok": true, "policy": k, "enabled": on, "daily_cost": sim.policy_cost(k) if on else 0,
		"summary": "%s %s" % [CitySimulation.POLICIES[k]["name"], "시행" if on else "폐지"]}

func buy_land(args: Dictionary) -> Dictionary:
	var c := to_world(_num(args, "x", 0.0), _num(args, "y", 0.0))
	var t := CitySimulation.tile_of(c)
	var why := sim.can_buy_tile(t)
	if why != "":
		return {"ok": false, "error": why}
	var cost := sim.tile_cost(t)
	if not sim.buy_tile(t):
		return {"ok": false, "error": _last_error if _last_error != "" else "매입 실패"}
	var a := to_local(Vector3(t.x * CitySimulation.TILE, 0, (t.y + 1) * CitySimulation.TILE))
	var b := to_local(Vector3((t.x + 1) * CitySimulation.TILE, 0, t.y * CitySimulation.TILE))
	return {"ok": true, "cost": cost, "tile_rect_xy": [a[0], a[1], b[0], b[1]], "summary": "토지 매입 [%d,%d ~ %d,%d] · ₩%d" % [a[0], a[1], b[0], b[1], cost]}

func bulldoze(args: Dictionary) -> Dictionary:
	var c := to_world(_num(args, "x", 0.0), _num(args, "y", 0.0))
	var r := clampf(_num(args, "radius", 30.0), 10.0, 200.0)
	var target := str(args.get("target", "buildings"))
	var n := 0
	if target == "roads":
		var ids: Array = []
		for sg in sim.roads.segments.values():
			if sg.get("regional", false):
				continue
			for pp in sg["poly"]:
				if Vector2(pp.x - c.x, pp.z - c.z).length() <= r:
					ids.append(sg["id"])
					break
		for sid in ids:
			if sim.bulldoze_road(sid):
				n += 1
	else:
		var ids: Array = []
		for b in sim.buildings:
			if Vector2(b["pos"].x - c.x, b["pos"].z - c.z).length() <= r and not b["historical"]:
				ids.append(b["id"])
		for bid in ids:
			if sim.bulldoze_by_id(bid):
				n += 1
	_focus(c, clampf(r * 4.0, 200.0, 900.0))
	return {"ok": true, "removed": n, "summary": "%s %d개 철거" % ["도로" if target == "roads" else "건물", n]}

func build_new_town(args: Dictionary) -> Dictionary:
	var c := to_world(_num(args, "x", 0.0), _num(args, "y", 0.0))
	var yaw := deg_to_rad(_num(args, "rotation", 0.0))
	var plan := sim.plan_new_town(c, yaw)
	if not plan["valid"]:
		return {"ok": false, "error": str(plan["reason"]), "cost": plan["cost"]}
	if not sim.build_new_town(c, yaw):
		return {"ok": false, "error": _last_error if _last_error != "" else "신도시 조성 실패"}
	_focus(c, 1300.0)
	return {"ok": true, "cost": plan["cost"], "summary": "신도시 택지개발 착공 · ₩%d" % int(plan["cost"])}

func bank_loan(args: Dictionary) -> Dictionary:
	var id := str(args.get("loan", "small"))
	if CitySimulation.loan_def(id).is_empty():
		return {"ok": false, "error": "loan은 small/mid/large 중 하나입니다"}
	if str(args.get("action", "take")) == "repay":
		var cost := sim.payoff_amount(id)
		var e := sim.repay_loan(id)
		if e != "":
			return {"ok": false, "error": e}
		return {"ok": true, "paid": cost, "summary": "대출 조기 상환 ₩%d" % cost}
	var o := sim.loan_offer(id)
	var e2 := sim.take_loan(id)
	if e2 != "":
		return {"ok": false, "error": e2}
	return {"ok": true, "amount": o["amount"], "rate_percent": snappedf(float(o["rate"]) * 100.0, 0.1), "days": o["days"], "daily_payment": o["daily"],
		"summary": "대출 ₩%d 실행 · 하루 ₩%d × %d일" % [int(o["amount"]), int(o["daily"]), int(o["days"])]}

func build_utility_line(args: Dictionary) -> Dictionary:
	var kind := str(args.get("kind", "power"))
	if not UtilityNet.KINDS.has(kind):
		return {"ok": false, "error": "kind는 power 또는 water입니다"}
	var pts := _pts(args.get("points", []))
	if pts.size() < 2:
		return {"ok": false, "error": "points에 2개 이상의 지점이 필요합니다"}
	var cost := 0
	var n := 0
	for i in range(pts.size() - 1):
		var a := to_world(pts[i].x, pts[i].y)
		var b := to_world(pts[i + 1].x, pts[i + 1].y)
		var ev := sim.evaluate_utility_line(kind, a, b)
		if not ev["valid"]:
			return {"ok": n > 0, "error": "%d번째 구간: %s" % [i + 1, ev["reason"]], "built": n, "cost": cost,
				"summary": "%d구간 설치 후 중단: %s" % [n, ev["reason"]]}
		sim.build_utility_line(kind, a, b)
		cost += int(ev["cost"])
		n += 1
	_focus(to_world((pts[0].x + pts[pts.size() - 1].x) * 0.5, (pts[0].y + pts[pts.size() - 1].y) * 0.5), 700.0)
	return {"ok": true, "built": n, "cost": cost, "power_grids": int(sim.state["power_grids"]), "buildings_off_grid": int(sim.state["util_nogrid"]),
		"summary": "%s %d구간 · ₩%d" % [UtilityNet.KINDS[kind]["name"], n, cost]}

func manage_district(args: Dictionary) -> Dictionary:
	var act := str(args.get("action", ""))
	var nm := str(args.get("name", "")).strip_edges()
	var c := to_world(_num(args, "x", 0.0), _num(args, "y", 0.0))
	var r := clampf(_num(args, "radius", 200.0), 30.0, 600.0)
	var d: Dictionary = sim.districts.find_by_name(nm) if nm != "" else {}
	if act in ["paint", "policy", "specialize", "rename"] and d.is_empty():
		var names: Array = sim.districts.list.map(func(e): return e["name"])
		return {"ok": false, "error": "'%s' 지구가 없습니다. 현재 지구: %s" % [nm, ", ".join(names) if not names.is_empty() else "없음"]}
	match act:
		"create":
			if args.get("x") == null or args.get("y") == null:
				return {"ok": false, "error": "create에는 x, y가 필요합니다"}
			var id := sim.create_district(c, r, nm)
			if id <= 0:
				return {"ok": false, "error": _last_error if _last_error != "" else "지구를 지정할 수 없습니다"}
			_focus(c, clampf(r * 4.0, 300.0, 1600.0))
			var nd := sim.districts.get_d(id)
			return {"ok": true, "name": nd["name"], "area_cells": sim.districts.cell_count(id), "summary": "'%s' 지정 (반경 %dm)" % [nd["name"], int(r)]}
		"paint", "erase":
			var n := sim.paint_district(c, r, int(d["id"]) if act == "paint" else 0)
			return {"ok": true, "changed_cells": n, "summary": "%s %d칸" % ["지구 확장" if act == "paint" else "지구 해제", n]}
		"policy":
			var p := str(args.get("policy", ""))
			if not Districts.POLICIES.has(p):
				return {"ok": false, "error": "알 수 없는 지구 정책: " + p}
			var on := bool(args.get("enabled", true))
			sim.set_district_policy(int(d["id"]), p, on)
			return {"ok": true, "summary": "[%s] %s %s" % [d["name"], Districts.POLICIES[p]["name"], "시행" if on else "해제"]}
		"specialize":
			var s := str(args.get("spec", "none"))
			if s == "none":
				s = ""
			if not Districts.SPECS.has(s):
				return {"ok": false, "error": "spec은 none/agri/logistics/hightech 중 하나입니다"}
			if not sim.set_district_spec(int(d["id"]), s):
				return {"ok": false, "error": _last_error if _last_error != "" else "특화를 지정할 수 없습니다"}
			return {"ok": true, "summary": "[%s] 산업 특화: %s" % [d["name"], Districts.SPECS[s]["name"]]}
		"rename":
			var nn := str(args.get("new_name", "")).strip_edges()
			if nn == "" or not sim.districts.find_by_name(nn).is_empty():
				return {"ok": false, "error": "새 이름이 비었거나 이미 있습니다"}
			sim.rename_district(int(d["id"]), nn)
			return {"ok": true, "summary": "지구 이름: %s" % nn}
	return {"ok": false, "error": "action은 create/paint/erase/policy/specialize/rename 중 하나입니다"}

func set_game_speed(args: Dictionary) -> Dictionary:
	var s := clampi(int(_num(args, "speed", 1.0)), 0, 3)
	if main != null and main.has_method("_set_speed"):
		main._set_speed(SPEEDS[s])
	return {"ok": true, "speed": s, "summary": ["일시정지", "보통 속도", "빠르게", "매우 빠르게"][s]}

func move_camera(args: Dictionary) -> Dictionary:
	var c := to_world(_num(args, "x", 0.0), _num(args, "y", 0.0))
	var was := follow_camera
	follow_camera = true
	_focus(c, clampf(_num(args, "distance", 450.0), 80.0, 3000.0))
	follow_camera = was
	return {"ok": true, "summary": "카메라 이동"}

# ---------------------------------------------------------------------------
# City Simulator Lab MCP / AI Tools
# ---------------------------------------------------------------------------
func tool_baseline_snapshot(args: Dictionary) -> Dictionary:
	var act := str(args.get("action", "capture"))
	var lab := _lab()
	if act == "capture":
		var lbl := str(args.get("label", "기준선 (Day %d)" % int(sim.state["day"])))
		var b := lab.capture_baseline(sim, lbl)
		if main != null and main.has_method("_refresh_sim_panel"):
			main._refresh_sim_panel()
		return {"ok": true, "day": int(sim.state["day"]), "kpis": b["kpis"], "summary": "기준선 고정 완료 (Day %d)" % int(sim.state["day"])}
	elif act == "restore":
		var err := lab.restore_baseline(sim)
		if err != "" and err != "OK_TERRAIN":
			return {"ok": false, "error": err}
		if main != null and main.get("renderer") != null:
			main.renderer.rebuild_world(sim)
		if main != null and main.has_method("_refresh_sim_panel"):
			main._refresh_sim_panel()
		return {"ok": true, "day": int(sim.state["day"]), "summary": "기준선 복원 완료 (Day %d)" % int(sim.state["day"])}
	return {"ok": false, "error": "action은 capture 또는 restore여야 합니다"}

func tool_step_simulation(args: Dictionary) -> Dictionary:
	var days := clampi(int(_num(args, "days", 30.0)), 1, 365)
	var det_seed := int(_num(args, "seed", -1.0))
	var lab := _lab()
	if not lab.has_baseline():
		lab.capture_baseline(sim, "자동 기준선 (Day %d)" % int(sim.state["day"]))
	var cmp := lab.fast_forward(sim, days, det_seed)
	if main != null and main.get("renderer") != null:
		main.renderer.rebuild_world(sim)
	if main != null and main.has_method("_refresh_sim_panel"):
		main._refresh_sim_panel()
	return {"ok": true, "days": days, "comparison": cmp, "summary": "+%d일 시뮬레이션 완료 (현재 Day %d)" % [days, int(sim.state["day"])]}

func tool_compare_baseline() -> Dictionary:
	var lab := _lab()
	var cmp := lab.compare_with_baseline(sim)
	var exp_m := SimLab.explain_metrics(sim)
	return {"ok": true, "comparison": cmp, "explain": exp_m, "summary": "기준선 대비 A/B 비교 완료"}

func tool_get_od_matrix(args: Dictionary) -> Dictionary:
	var limit := clampi(int(_num(args, "limit", 12.0)), 1, 48)
	var od := TransportAnalytics.compute_od_and_vc(sim, 36)
	_lab().last_od = od
	var top_flows: Array = []
	var fls: Array = od.get("flows", [])
	for i in range(mini(limit, fls.size())):
		var f: Dictionary = fls[i]
		top_flows.append({
			"from": f["from_name"], "to": f["to_name"], "total": f["total"],
			"car": f["car"], "bus": f["bus"], "metro": f["metro"], "commute_min": f["commute_min"]
		})
	return {"ok": true, "summary_stats": od.get("summary", {}), "flows": top_flows, "summary": "OD 통행 분석 완료 (%d쌍)" % top_flows.size()}

func tool_get_bottlenecks() -> Dictionary:
	var od := TransportAnalytics.compute_od_and_vc(sim, 36)
	_lab().last_od = od
	var bns: Array = []
	for bn in od.get("bottlenecks", []):
		var loc := to_local(bn["pos"])
		bns.append({
			"sid": bn["sid"], "name": bn["name"], "vc": bn["vc"], "bpr_mul": bn["bpr_mul"],
			"volume": bn["volume"], "capacity": bn["capacity"], "closed": bn["closed"], "x": loc[0], "y": loc[1]
		})
	return {"ok": true, "bottlenecks": bns, "summary": "도로 병목 Top %d 추출 완료" % bns.size()}

func tool_analyze_isochrone(args: Dictionary) -> Dictionary:
	var p := to_world(_num(args, "x", 0.0), _num(args, "y", 0.0))
	var mode := str(args.get("mode", "transit"))
	var mins := clampf(_num(args, "minutes", 30.0), 5.0, 60.0)
	var iso := TransportAnalytics.compute_isochrone(sim, p, mode, mins)
	if not bool(iso.get("ok", false)):
		return {"ok": false, "error": str(iso.get("error", "등시선 분석 실패"))}
	_lab().last_iso = iso
	if main != null and main.get("renderer") != null:
		main.renderer.set_isochrone_overlay(iso)
	return {
		"ok": true, "mode": mode, "minutes": mins, "max_radius_m": iso["max_radius_m"],
		"population": iso["population"], "pop_share": iso["pop_share"],
		"jobs": iso["jobs"], "jobs_share": iso["jobs_share"],
		"schools": iso["schools"], "hospitals": iso["hospitals"], "parks": iso["parks"], "stations": iso["stations"],
		"summary": "%s %d분 도달권: 인구 %d명(%.1f%%) · 일자리 %d개" % [mode, int(mins), int(iso["population"]), float(iso["pop_share"]) * 100.0, int(iso["jobs"])]
	}

func tool_inject_shock(args: Dictionary) -> Dictionary:
	var kind := str(args.get("kind", "heatwave"))
	var days := clampi(int(_num(args, "days", 14.0)), 3, 180)
	var lab := _lab()
	if kind == "clear":
		lab.clear_shocks(sim)
		if main != null and main.has_method("_refresh_sim_panel"):
			main._refresh_sim_panel()
		return {"ok": true, "report": SimLab.resilience_report(sim), "summary": "모든 스트레스 테스트 충격 해제"}
	var res := lab.inject_shock(sim, kind, days)
	if not bool(res.get("ok", false)):
		return res
	if main != null and main.has_method("_refresh_sim_panel"):
		main._refresh_sim_panel()
	return {"ok": true, "kind": kind, "report": res["report"], "summary": str(res["message"])}

func tool_export_report(args: Dictionary) -> Dictionary:
	var fmt := str(args.get("format", "html"))
	var p := str(args.get("path", ""))
	var lab := _lab()
	var res: Dictionary = {}
	match fmt:
		"csv": res = lab.export_csv(sim, p)
		"geojson": res = lab.export_geojson(sim, p)
		"html": res = lab.export_html_report(sim, p)
		_: return {"ok": false, "error": "format은 csv, geojson, html 중 하나여야 합니다"}
	if not bool(res.get("ok", false)):
		return res
	res["summary"] = "%s 리포트 저장: %s" % [fmt.to_upper(), str(res["path"])]
	return res

func tool_save_compare_scenario(args: Dictionary) -> Dictionary:
	var lab := _lab()
	var act := str(args.get("action", "compare"))
	if act == "save":
		var slot := str(args.get("slot", "A"))
		var lbl := str(args.get("label", ""))
		var rec := lab.save_scenario_slot(sim, slot, lbl)
		var cmp := lab.compare_scenarios(sim)
		return {"ok": true, "saved": rec, "comparison": cmp, "summary": "대안 %s 저장 완료 (B/C %.2f · NPV ₩%d)" % [rec["slot"], float(rec["bc_ratio"]), int(rec["npv"])]}
	var cmp2 := lab.compare_scenarios(sim)
	return {"ok": true, "comparison": cmp2, "summary": "대안 비교 완료 (%d개 슬롯 · 최적 %s)" % [(cmp2["slots"] as Array).size(), str(cmp2.get("best_slot", "-"))]}

func tool_run_policy_sweep(args: Dictionary) -> Dictionary:
	var lab := _lab()
	var param := str(args.get("param", "tax"))
	var days := clampi(int(_num(args, "days", 20.0)), 5, 60)
	var res := lab.run_sensitivity_sweep(sim, param, days)
	if not bool(res.get("ok", false)):
		return res
	var best: Dictionary = res.get("best", {})
	res["summary"] = "%s 5단계 스윕 완료 — 파레토 최적값 %.0f%s (행복 %.1f%% · 수지 ₩%d)" % [
		str(res["label"]), float(best.get("value", 0.0)), str(res["unit"]), float(best.get("happiness", 0.0)), int(best.get("daily_net", 0))
	]
	return res

func tool_analyze_peak_traffic(args: Dictionary) -> Dictionary:
	var lab := _lab()
	if args.has("signal_opt"):
		sim.set_traffic_control("signal_opt", bool(args["signal_opt"]))
	if args.has("bus_priority"):
		sim.set_traffic_control("bus_priority", bool(args["bus_priority"]))
	var period := str(args.get("period", lab.traffic_period))
	if not TransportAnalytics.PERIOD_LABELS.has(period):
		period = "daily"
	lab.traffic_period = period
	TransportAnalytics.invalidate_cache()
	var od := TransportAnalytics.compute_od_and_vc(sim, 36, period)
	lab.last_od = od
	var s: Dictionary = od.get("summary", {})
	return {
		"ok": true, "period": period, "summary_stats": s,
		"intersections": od.get("intersections", []), "bottlenecks": od.get("bottlenecks", []),
		"summary": "%s 분석: 평균 통근 %.1f분 · 최대 V/C %.2f · 교차로 지체 %.1f초 (최악 LOS %s)" % [
			str(s.get("period_label", period)), float(s.get("avg_commute_min", 0.0)),
			float(s.get("max_vc", 0.0)), float(s.get("avg_junction_delay_sec", 0.0)), str(s.get("worst_los", "A"))
		]
	}

func tool_audit_city_health(args: Dictionary) -> Dictionary:
	var lab := _lab()
	var act := str(args.get("apply_action", "")).strip_edges()
	var applied := {}
	if not act.is_empty():
		applied = lab.apply_audit_action(sim, act)
	var od := TransportAnalytics.compute_od_and_vc(sim, 18, lab.traffic_period)
	var demo := SimLab.analyze_demographics(sim)
	var clim := SimLab.analyze_climate_energy(sim)
	var audit := SimLab.audit_city(sim, od)
	return {
		"ok": true, "applied": applied, "demographics": demo, "climate_energy": clim, "audit": audit,
		"summary": "도시 종합 진단: 탄소 %s(%.0f점) · 젠트리피케이션 %.0f · 처방 %d건%s" % [
			str(clim["carbon_grade"]), float(clim["net_zero_score"]), float(demo["gentrification_index"]), audit.size(),
			(" · 적용: " + str(applied.get("message", ""))) if not applied.is_empty() else ""
		]
	}

