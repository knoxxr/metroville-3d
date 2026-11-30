extends SceneTree
# Headless checks for the AI city assistant: tool executors on a new city, and the agent loop with a scripted model.

var sim: CitySimulation
var tools: CityAITools

func run_days(days: int) -> void:
	for d in range(days):
		for i in range(int(CitySimulation.DAY_SECONDS)):
			sim.step_frame(1.0, 1.0)

func call_tool(name: String, args: Dictionary) -> Dictionary:
	var out := tools.execute(name, args)
	print("TOOL %s %s -> %s" % [name, JSON.stringify(args).substr(0, 90), CityAITools.summarize(out)])
	return out

func _init() -> void:
	sim = CitySimulation.new()
	sim.new_city()
	tools = CityAITools.new(sim, null)
	var st := call_tool("get_city_status", {})
	print("  owned_bounds=", st["owned_bounds"], " conn=", st["road_connection_points"].slice(0, 3), " river0=", st["river"].slice(0, 2))
	print("  unlocked=", st["unlocked"])
	var cp: Dictionary = st["road_connection_points"][0]
	# A starter neighbourhood next to the access road
	var gx: float = float(cp["x"]) - 60.0
	var gy: float = float(cp["y"]) + 260.0
	call_tool("inspect_area", {"x": gx, "y": gy, "radius": 250})
	call_tool("build_road_grid", {"x": gx, "y": gy, "width": 380, "height": 300, "spacing": 95})
	call_tool("zone_area", {"x": gx - 60.0, "y": gy, "radius": 170, "zone": "res_low"})
	call_tool("zone_area", {"x": gx + 140.0, "y": gy + 100.0, "radius": 70, "zone": "com_low"})
	call_tool("zone_area", {"x": gx + 140.0, "y": gy - 120.0, "radius": 80, "zone": "ind"})
	call_tool("place_building", {"type": "wind", "x": gx + 240.0, "y": gy - 160.0})
	# water pump: by the river at the grid's latitude
	var rv: Dictionary = st["river"][0]
	for r in st["river"]:
		if absf(float(r["y"]) - gy) < absf(float(rv["y"]) - gy):
			rv = r
	var wx: float = float(rv["center_x"]) + (float(rv["half_width"]) + 40.0) * (1.0 if gx > float(rv["center_x"]) else -1.0)
	call_tool("place_building", {"type": "water", "x": wx, "y": gy})
	call_tool("place_building", {"type": "park", "x": gx - 40.0, "y": gy + 20.0})
	call_tool("place_building", {"type": "res_low", "x": gx, "y": gy})          # must refuse (zoned type)
	call_tool("place_building", {"type": "university", "x": gx, "y": gy})       # must refuse (locked)
	call_tool("build_road", {"points": [[gx + 190.0, gy], [gx + 400.0, gy + 30.0]]})
	call_tool("build_road", {"points": [[9000.0, 9000.0], [9200.0, 9000.0]]})   # must refuse (not owned)
	call_tool("set_tax", {"category": "res", "percent": 10})
	call_tool("bulldoze", {"x": gx + 400.0, "y": gy + 30.0, "radius": 40, "target": "roads"})
	run_days(6)
	var st2 := call_tool("get_city_status", {})
	print("AFTER6 pop=%d money=%d power=%s water=%s demand=%s buildings=%s" % [st2["population"], st2["money"], st2["power"], st2["water"], st2["demand"], st2["buildings"]])

	# --- agent loop with a scripted model
	var agent := CityAIAgent.new()
	root.add_child(agent)
	agent.setup(sim, null)
	var script := [
		{"ok": true, "message": {"role": "assistant", "content": "", "tool_calls": [
			{"id": "c1", "type": "function", "function": {"name": "get_city_status", "arguments": "{}"}}]}},
		{"ok": true, "message": {"role": "assistant", "content": "<think>계획</think>학교와 공원을 짓겠습니다.", "tool_calls": [
			{"id": "c2", "type": "function", "function": {"name": "place_building", "arguments": JSON.stringify({"type": "park", "x": gx + 60.0, "y": gy - 60.0})}},
			{"id": "c3", "type": "function", "function": {"name": "zone_area", "arguments": {"x": gx, "y": gy - 100.0, "radius": 60, "zone": "res_low"}}}]}},
		{"ok": true, "message": {"role": "assistant", "content": "공원을 짓고 주거지를 넓혔습니다."}}
	]
	var seen: Array = []
	agent.transport = func(msgs: Array, defs: Array) -> Dictionary:
		seen.append(msgs.size())
		return script[mini(seen.size() - 1, script.size() - 1)]
	agent.log_added.connect(func(kind, text): print("  LOG[%s] %s" % [kind, text]))
	await agent.send("공원 하나 짓고 주거지 넓혀줘")
	print("AGENT rounds=%d history=%d last_role=%s tool_msgs=%d defs=%d" % [seen.size(), agent.history.size(), agent.history[agent.history.size() - 1]["role"],
		agent.history.filter(func(m): return m["role"] == "tool").size(), CityAITools.definitions().size()])
	print("SYSTEM_PROMPT_CHARS ", agent.system_prompt().length())
	# response parsing
	print("PARSE ok=", ExaoneClient.parse_response(HTTPRequest.RESULT_SUCCESS, 200, '{"choices":[{"message":{"role":"assistant","content":"hi","reasoning_content":"..."},"finish_reason":"stop"}]}')["ok"],
		" 401=", ExaoneClient.parse_response(HTTPRequest.RESULT_SUCCESS, 401, '{"error":{"message":"invalid api key"}}')["error"],
		" net=", ExaoneClient.parse_response(HTTPRequest.RESULT_CANT_CONNECT, 0, "")["error"])
	quit()
