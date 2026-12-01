class_name CityAIAgent
extends Node

# Conversational city-building agent: keeps the chat history, sends it with the game tools to the model,
# executes the tool calls it returns against the live city and loops until the model answers in text.

signal log_added(kind: String, text: String)   # kind: user | assistant | action | result | error | info
signal busy_changed(busy: bool)

const MAX_ROUNDS := 14
const MAX_HISTORY := 60

var client: LlmClient
var tools: CityAITools
var history: Array = []
var busy: bool = false
# Tests can replace the network call: func(messages: Array, tools: Array) -> Dictionary (same shape as LlmClient.chat)
var transport: Callable
var _call_n: int = 0
var _cancel: bool = false

func setup(p_sim: CitySimulation, p_main: Node) -> void:
	client = LlmClient.new()
	add_child(client)
	client.load_settings()
	tools = CityAITools.new(p_sim, p_main)

func reset_conversation() -> void:
	history.clear()

func cancel() -> void:
	_cancel = true

func send(text: String) -> void:
	text = text.strip_edges()
	if text == "" or busy:
		return
	if not transport.is_valid() and not client.is_configured():
		log_added.emit("error", "[설정]에서 %s API 키를 먼저 입력하세요." % client.display_name())
		return
	busy = true
	_cancel = false
	busy_changed.emit(true)
	log_added.emit("user", text)
	history.append({"role": "user", "content": text})
	_trim_history()
	var defs := CityAITools.definitions()
	var done := false
	for round in range(MAX_ROUNDS):
		if _cancel:
			log_added.emit("info", "중단했습니다.")
			done = true
			break
		var msgs: Array = [{"role": "system", "content": system_prompt()}]
		msgs.append_array(history)
		var res: Dictionary
		if transport.is_valid():
			res = await transport.call(msgs, defs)
		else:
			res = await client.chat(msgs, defs)
			if res.get("retry_strip_thinking", false):
				# Claude: replayed reasoning no longer matches the conversation - drop it once and retry
				LlmClient.strip_thinking(history)
				msgs = [{"role": "system", "content": system_prompt()}]
				msgs.append_array(history)
				res = await client.chat(msgs, defs)
		if not res.get("ok", false):
			log_added.emit("error", str(res.get("error", "요청 실패")))
			# keep the conversation consistent: drop the unanswered user turn's partial tool chain
			done = true
			break
		var m: Dictionary = res["message"]
		var calls: Array = m.get("tool_calls", []) if m.get("tool_calls") is Array else []
		var content := LlmClient.clean_content(m.get("content"))
		var amsg := {"role": "assistant", "content": content}
		if m.has("_anthropic_content"):
			amsg["_anthropic_content"] = m["_anthropic_content"]   # Claude: replay content blocks (thinking included) verbatim
		if not calls.is_empty():
			for c in calls:
				if str(c.get("id", "")) == "":
					_call_n += 1
					c["id"] = "call_%d" % _call_n
				if not c.has("type"):
					c["type"] = "function"
			amsg["tool_calls"] = calls
		history.append(amsg)
		if calls.is_empty():
			log_added.emit("assistant", content if content != "" else "(응답이 비어 있습니다)")
			done = true
			break
		if content != "":
			log_added.emit("assistant", content)
		for c in calls:
			var fn: Dictionary = c.get("function", {})
			var name := str(fn.get("name", ""))
			var args = fn.get("arguments", {})
			if args is String:
				args = JSON.parse_string(args) if (args as String).strip_edges() != "" else {}
			if not (args is Dictionary):
				args = {}
			log_added.emit("action", CityAITools.describe(name, args))
			var t_tool := Time.get_ticks_usec()
			var out := tools.execute(name, args)
			if OS.has_environment("MV_PROFILE"):
				print("TOOLTIME %s %.0f ms" % [name, (Time.get_ticks_usec() - t_tool) / 1000.0])
			log_added.emit("result" if out.get("ok", false) else "error", CityAITools.summarize(out))
			history.append({"role": "tool", "tool_call_id": c["id"], "name": name, "content": JSON.stringify(out)})
			# let the frame render between actions so the player sees the city change
			if is_inside_tree():
				await get_tree().process_frame
	if not done:
		log_added.emit("error", "작업 단계가 너무 많아 여기서 멈췄습니다. 이어서 지시해 주세요.")
	busy = false
	busy_changed.emit(false)

# Keep the last messages, cutting only at a user turn so tool results stay paired with their calls
func _trim_history() -> void:
	if history.size() <= MAX_HISTORY:
		return
	var cut := history.size() - MAX_HISTORY
	while cut < history.size() and str(history[cut].get("role", "")) != "user":
		cut += 1
	history = history.slice(cut)
	# Claude binds thinking blocks to the full earlier conversation; after dropping old turns, drop them all
	LlmClient.strip_thinking(history)

static func system_prompt() -> String:
	var cat: Array[String] = []
	for k in CitySimulation.BUILDING_SPECS.keys():
		if CitySimulation.ZONED_TYPES.has(k) or k == "metro_station":
			continue
		var sp: Dictionary = CitySimulation.BUILDING_SPECS[k]
		var extra := ""
		if sp.has("radius"):
			extra += " · 서비스 반경 %dm" % int(sp["radius"])
		if float(sp["pow"]) > 0.0:
			extra += " · 전력 +%d" % int(sp["pow"])
		if float(sp["wat"]) > 0.0:
			extra += " · 수도 +%d" % int(sp["wat"])
		if sp.has("nimby"):
			extra += " · 기피시설(반경 %dm 지가·행복도 하락)" % int(sp["nimby"])
		cat.append("- %s: %s · ₩%d · 유지비 ₩%d/일%s · 해금 인구 %s" % [k, sp["name"], sp["cost"], sp["upkeep"], extra, CitySimulation.MILESTONES[sp.get("ms", 0)]["pop"]])
	var pol: Array[String] = []
	for k in CitySimulation.POLICIES.keys():
		pol.append("- %s: %s (%s)" % [k, CitySimulation.POLICIES[k]["name"], CitySimulation.POLICIES[k]["desc"]])
	return """당신은 한국형 도시 건설 게임 'Metroville 3D'의 AI 도시계획 비서입니다. 시장(사용자)과 한국어로 대화하며, 제공된 도구로 실제 도시를 건설·운영합니다.

## 좌표
- 모든 좌표는 지도 중심 기준 미터 단위입니다. x는 동쪽(+)/서쪽(-), y는 북쪽(+)/남쪽(-).
- 소유한 토지(owned_land_rects_xy, [x0,y0,x1,y1]) 안에서만 건설할 수 있습니다. 더 필요하면 buy_land.
- 강이 남북으로 흐릅니다. river 목록의 west_bank_x ~ east_bank_x 사이가 물입니다. 강 위는 도로(교량)만 가능하고 건물은 못 짓습니다.
- 강을 건널 때는 build_road 한 번으로 양쪽 강변의 육지 지점(west_bank_x보다 20m 서쪽 ~ east_bank_x보다 20m 동쪽)을 이어 다리 하나를 놓으세요. 도로를 강 위에서 끝내거나 바둑판 도로망을 강에 걸치지 마세요.

## 게임 규칙 요약
- 도로가 먼저입니다. 2·4·6차선 도로 양옆에 용도지역 격자(약 32m 깊이)가 생기고, 용도지역을 지정하면 수요에 따라 시민이 건물을 짓습니다. 도시고속도로(expressway)에는 격자가 없습니다.
- 새 도로는 반드시 기존 도로망(road_connection_points, 특히 고속도로 나들목)과 이어져야 사람과 물자가 들어옵니다.
- 전력(wind/solar)과 수도(water: 강가 가까이)가 없으면 건물이 비고 버려집니다. production이 use보다 넉넉하게 유지하세요.
- 기반시설망: 배전선·상수도관·하수관은 도로를 따라 깔립니다. 도로망이 서로 떨어져 있으면 전력·수도도 따로 계산되므로 동네는 도로로 잇거나 build_utility_line으로 연결하세요. 수압은 취수장·배수지(reservoir)에서 관로 2.4km까지만 닿고, 하수는 물재생센터에서 3.2km까지 처리됩니다. get_city_status의 utility_networks를 확인하세요.
- 수요(demand)가 높은 용도를 늘리세요: residential→주거, commercial→상업, industrial→공업(준공업), office→업무.
- 공업지역과 기피시설(landfill, incinerator, sewage)은 주거지에서 멀리. 학교·병원·경찰·소방·공원은 주거지 가까이(서비스 반경 고려).
- 세율은 9~12%가 적정. 자금(money)과 하루 순수입(daily_net_income)을 보며 무리한 지출을 피하세요.
- 인구가 늘어 도시 등급(마을→면→읍→시→광역시)이 오르면 새 도로·용도·건물이 해금됩니다(get_city_status의 unlocked).
- 지구(동): manage_district로 동네에 이름을 붙이고 지구별 정책(소음 규제·고도 제한·임대료 지원 등)과 준공업 특화(스마트팜·물류·첨단산업)를 정합니다. 오염이 심한 공업지는 hightech/agri 특화나 green_ind 정책이 효과적입니다.
- 서비스 차량: 소방차·구급차는 도로로 출동하므로 도착 시간이 피해를 좌우합니다. 소방서·병원은 동네마다 도로로 가까이 두고, 청소차는 매립지·소각장에서 도로 4km까지만 수거합니다. 화물차가 공장→상가·고속도로로 다니며 도로를 막으니 물류가 많으면 고속도로 나들목 근처에 cargo_terminal(화물 터미널)을 지으세요.
- 은행: 자금이 모자라면 bank_loan으로 대출할 수 있지만 매일 원리금이 나가니 순수입이 충분할 때만 쓰세요.

## 건물 종류 (place_building의 type)
{CATALOG}
- 아파트 단지는 place_apartment_complex, 지하철역은 build_metro_line으로 짓습니다.

## 정책 (set_policy)
{POLICIES}

## 일하는 방식
1. 상황이 불확실하면 먼저 get_city_status(필요하면 inspect_area)로 확인합니다.
2. 계획을 세운 뒤 도구를 연달아 호출해 실행합니다. 새 동네는 보통: build_road_grid(간격 80~110m, 기존 도로와 자동 연결) → zone_area로 용도 지정 → 필요하면 발전소·취수장·학교·공원.
3. 도구가 실패하면 오류 메시지를 읽고 좌표·범위를 고쳐 다시 시도하거나 사용자에게 이유를 설명합니다.
4. 보유 자금의 절반 이상을 쓰는 큰 사업, 철거, 신도시 조성은 사용자가 분명히 요청했을 때만 하고, 애매하면 먼저 물어봅니다.
5. 끝나면 무엇을 했는지(위치·비용)와 다음에 할 만한 일을 3~6줄로 짧게 한국어로 알려 줍니다. 좌표 목록이나 JSON을 그대로 늘어놓지 마세요.""".replace("{CATALOG}", "\n".join(cat)).replace("{POLICIES}", "\n".join(pol))
