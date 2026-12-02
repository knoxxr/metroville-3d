class_name Tutorial
extends RefCounted

# Step-by-step guided tutorial for a fresh city. Each step has a check evaluated against the running game;
# the HUD shows the current step and the player can also skip ahead.

var steps: Array = []
var idx: int = 0
var _base: Dictionary = {}

func _init() -> void:
	steps = [
		{"title": "환영합니다!", "text": "Metroville에서 한국형 도시를 직접 만들어 봅니다.\n마우스 휠로 확대·축소, 우클릭 드래그로 회전, WASD(또는 좌클릭 드래그)로 이동해 보세요.", "check": "camera"},
		{"title": "도로 깔기", "text": "하단의 [도로]를 누르고 땅을 두 번 클릭해 도로를 만드세요. 고속도로 진입로에 이어 도로를 2개 이상 건설하세요.\n(도로 양옆에 용도지역 격자가 생깁니다)", "check": "roads"},
		{"title": "주거지 지정", "text": "[용도지역]에서 '1종 주거'를 고르고 도로변 격자를 클릭해 칠하세요. 격자 16칸 이상이 목표입니다.", "check": "res"},
		{"title": "일자리와 상가", "text": "주민에게는 일터와 가게가 필요합니다. '근린상업'과 '준공업'도 각각 6칸 이상 지정하세요.", "check": "jobs"},
		{"title": "전력 공급", "text": "[전력]에서 풍력 발전기를 지으세요. 전기는 도로를 따라 깔린 배전선으로 퍼지므로, 도로와 이어진 곳에 지으세요.\n(도로에서 멀면 자동으로 송전선이 놓이고, 떨어진 동네는 [전력]의 송전선으로 직접 이을 수 있습니다)", "check": "power"},
		{"title": "수도 공급", "text": "[수도]에서 취수장을 강가에 지으세요. 상수도관도 도로를 따라 깔리고, 수압은 취수장에서 2.4km까지 닿습니다.\n(멀리까지 물을 보내려면 배수지를 지으세요)", "check": "water"},
		{"title": "도시가 자라요", "text": "하단 왼쪽 ▶▶ 버튼(키 2·3)으로 시간을 빠르게 하고 건물이 들어서는 모습을 지켜보세요. 인구 150명이 목표입니다.", "check": "pop"},
		{"title": "정보 뷰", "text": "좌측 상단의 눈 아이콘(I)으로 정보 뷰를 열고 '지가'나 '행복도'를 눌러 보세요.", "check": "infoview"},
		{"title": "예산과 세금", "text": "₩ 아이콘(F1)으로 예산 창을 열어 수입·지출과 세율을 확인하세요. 세율 12%를 넘기면 수요와 행복도가 급격히 떨어집니다.", "check": "econ"},
		{"title": "정책과 통계", "text": "정책(P)과 도시 통계(F3) 창도 열어 보세요. 분리수거·출산지원 같은 정책으로 도시를 운영합니다.", "check": "policy"},
		{"title": "튜토리얼 완료", "text": "잘하셨습니다! 인구가 늘어 도시 등급(마을→면→읍→시…)이 오르면 새 건물·도로·토지(지도 M)가 해금됩니다.\n· 돈이 모자라면 예산 창(F1)의 은행에서 대출 · [도시개발]에서 동네를 '○○동' 지구로 묶고 지구 정책 지정\n· 교차로 신호와 [도로]의 일방통행으로 교통 정리 · 소방서·병원은 차가 도로로 출동하니 동네 가까이에\n메뉴의 시나리오(신도시 건설, 홍수 대비 등)에도 도전해 보세요.", "check": "end"}
	]

func start(main: Node) -> void:
	idx = 0
	_capture(main)

func current() -> Dictionary:
	return steps[clampi(idx, 0, steps.size() - 1)]

func finished() -> bool:
	return idx >= steps.size()

func advance(main: Node) -> void:
	idx += 1
	_capture(main)

func _capture(main: Node) -> void:
	var sim: CitySimulation = main.sim
	_base = {"segs": sim.roads.segments.size(), "cam_t": main.cam.target, "cam_d": main.cam.distance, "cam_y": main.cam.yaw_deg}

func _zone_cells(sim: CitySimulation, zones: Array) -> int:
	var n := 0
	for c in sim.zones.cells.values():
		if zones.has(c["zone"]):
			n += 1
	return n

# True when the current step's goal is met
func check(main: Node) -> bool:
	if finished():
		return false
	var sim: CitySimulation = main.sim
	match current()["check"]:
		"camera":
			return (main.cam.target as Vector3).distance_to(_base["cam_t"]) > 40.0 or absf(main.cam.distance - float(_base["cam_d"])) > 60.0 \
				or absf(main.cam.yaw_deg - float(_base["cam_y"])) > 20.0
		"roads":
			return sim.roads.segments.size() >= int(_base["segs"]) + 2
		"res":
			return _zone_cells(sim, [ZoneGrid.Zone.RES_LOW, ZoneGrid.Zone.RES_MID, ZoneGrid.Zone.RES_HIGH]) >= 16
		"jobs":
			return _zone_cells(sim, [ZoneGrid.Zone.COM_LOW, ZoneGrid.Zone.COM_HIGH, ZoneGrid.Zone.MIXED]) >= 6 and _zone_cells(sim, [ZoneGrid.Zone.IND]) >= 6
		"power":
			return float(sim.state["power_prod"]) > 0.0
		"water":
			return float(sim.state["water_prod"]) > 0.0
		"pop":
			return int(sim.state["population"]) >= 150
		"infoview":
			return main.renderer.get_info_mode() != "none"
		"econ":
			return main.hud.is_econ_open()
		"policy":
			return main.hud.is_policy_or_stats_open()
	return false
