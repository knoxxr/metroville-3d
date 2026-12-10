class_name McpServer
extends Node

# Model Context Protocol server (Streamable HTTP transport, JSON responses) so external AI apps
# (Claude Code, Claude Desktop via the stdio bridge, Cursor, ...) can build the city with the same tools
# as the in-game assistant.  Listens on 127.0.0.1 only.
#   POST http://127.0.0.1:<port>/mcp   JSON-RPC 2.0: initialize, ping, tools/list, tools/call

signal client_connected(client_name: String)
signal tool_called(client_name: String, tool_name: String, args: Dictionary, out: Dictionary)
signal status_changed

const SETTINGS_PATH := "user://settings.cfg"
const DEFAULT_PORT := 8770
const PROTOCOL_VERSIONS := ["2025-11-25", "2025-06-18", "2025-03-26", "2024-11-05"]   # handshake-era revisions (newer clients fall back to initialize)
const MAX_REQUEST := 4 * 1024 * 1024
const READ_ONLY := ["get_city_status", "inspect_area", "compare_baseline", "get_od_matrix", "get_bottlenecks", "analyze_isochrone"]
const DESTRUCTIVE := ["bulldoze"]

var enabled: bool = false
var port: int = DEFAULT_PORT
var token: String = ""
var tools: CityAITools
var instructions: String = ""
var can_run: Callable          # returns "" when tools may run now, otherwise a reason (e.g. loading)
var last_error: String = ""
var calls: int = 0

var _srv: TCPServer
var _conns: Array = []          # {peer, buf, t0}
var _sessions: Dictionary = {}  # session id -> client name

func load_settings() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS_PATH) == OK:
		enabled = bool(cfg.get_value("mcp", "enabled", false))
		port = int(cfg.get_value("mcp", "port", DEFAULT_PORT))
		token = str(cfg.get_value("mcp", "token", ""))
	if OS.has_environment("MV_MCP_PORT"):
		enabled = true
		port = int(OS.get_environment("MV_MCP_PORT"))
	if OS.has_environment("MV_MCP_TOKEN"):
		token = OS.get_environment("MV_MCP_TOKEN")

func save_settings() -> void:
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS_PATH)
	cfg.set_value("mcp", "enabled", enabled)
	cfg.set_value("mcp", "port", port)
	cfg.set_value("mcp", "token", token)
	cfg.save(SETTINGS_PATH)

func url() -> String:
	return "http://127.0.0.1:%d/mcp" % port

func is_running() -> bool:
	return _srv != null and _srv.is_listening()

func client_names() -> Array:
	var out: Array = []
	for v in _sessions.values():
		if not out.has(v):
			out.append(v)
	return out

# Starts (or restarts) listening according to `enabled`/`port`. Returns "" or an error message.
func apply() -> String:
	stop()
	last_error = ""
	if not enabled:
		status_changed.emit()
		return ""
	_srv = TCPServer.new()
	var err := _srv.listen(port, "127.0.0.1")
	if err != OK:
		_srv = null
		last_error = "포트 %d를 열 수 없습니다 (다른 프로그램이 사용 중일 수 있습니다)" % port
	print("MCP server %s" % (("listening on " + url()) if last_error == "" else last_error))
	status_changed.emit()
	return last_error

func stop() -> void:
	for c in _conns:
		(c["peer"] as StreamPeerTCP).disconnect_from_host()
	_conns.clear()
	if _srv != null:
		_srv.stop()
		_srv = null

func _exit_tree() -> void:
	stop()

# ---------------------------------------------------------------------------
# HTTP plumbing (one request per connection, Connection: close)
# ---------------------------------------------------------------------------
func _process(_delta: float) -> void:
	if _srv == null:
		return
	while _srv.is_connection_available():
		_conns.append({"peer": _srv.take_connection(), "buf": PackedByteArray(), "t0": Time.get_ticks_msec()})
	for c in _conns.duplicate():
		var p: StreamPeerTCP = c["peer"]
		p.poll()
		if p.get_status() != StreamPeerTCP.STATUS_CONNECTED:
			_conns.erase(c)
			continue
		var n := p.get_available_bytes()
		if n > 0:
			var r: Array = p.get_partial_data(n)
			if int(r[0]) == OK:
				var buf: PackedByteArray = c["buf"]   # packed arrays are values: write the grown copy back
				buf.append_array(r[1])
				c["buf"] = buf
		var req := _parse_http(c["buf"])
		if req.get("error", "") != "":
			_send(p, int(req["status"]), {}, req["error"])
			_close(c)
		elif req.get("complete", false):
			_handle_http(p, req)
			_close(c)
		elif Time.get_ticks_msec() - int(c["t0"]) > 15000:
			_close(c)

func _close(c: Dictionary) -> void:
	(c["peer"] as StreamPeerTCP).disconnect_from_host()
	_conns.erase(c)

static func _parse_http(buf: PackedByteArray) -> Dictionary:
	if buf.size() > MAX_REQUEST:
		return {"error": "Request too large", "status": 413}
	var text := buf.get_string_from_ascii()   # one char per byte, so indices match the byte buffer
	var hend := text.find("\r\n\r\n")
	if hend < 0:
		return {}
	var lines := text.substr(0, hend).split("\r\n")
	var first := lines[0].split(" ")
	if first.size() < 2:
		return {"error": "Bad request", "status": 400}
	var headers := {}
	for i in range(1, lines.size()):
		var k := lines[i].find(":")
		if k > 0:
			headers[lines[i].substr(0, k).strip_edges().to_lower()] = lines[i].substr(k + 1).strip_edges()
	var length := int(headers.get("content-length", "0"))
	if buf.size() < hend + 4 + length:
		return {}
	var path: String = first[1]
	var q := path.find("?")
	if q >= 0:
		path = path.substr(0, q)
	return {"complete": true, "method": first[0].to_upper(), "path": path, "headers": headers,
		"body": buf.slice(hend + 4, hend + 4 + length).get_string_from_utf8()}

func _send(p: StreamPeerTCP, status: int, headers: Dictionary, body: String, ctype: String = "text/plain; charset=utf-8") -> void:
	var reason: String = {200: "OK", 202: "Accepted", 204: "No Content", 400: "Bad Request", 401: "Unauthorized", 403: "Forbidden",
		404: "Not Found", 405: "Method Not Allowed", 413: "Payload Too Large", 500: "Internal Server Error"}.get(status, "OK")
	var bytes := body.to_utf8_buffer()
	var head := "HTTP/1.1 %d %s\r\nContent-Type: %s\r\nContent-Length: %d\r\nConnection: close\r\nCache-Control: no-store\r\n" % [status, reason, ctype, bytes.size()]
	for k in headers.keys():
		head += "%s: %s\r\n" % [k, headers[k]]
	head += "\r\n"
	p.put_data(head.to_utf8_buffer())
	if bytes.size() > 0:
		p.put_data(bytes)

func _origin_ok(origin: String) -> bool:
	# Browsers send Origin; only allow pages served from this machine (DNS-rebinding protection)
	if origin == "" or origin == "null":
		return true
	for ok in ["http://localhost", "http://127.0.0.1", "https://localhost", "https://127.0.0.1"]:
		if origin == ok or origin.begins_with(ok + ":") or origin.begins_with(ok + "/"):
			return true
	return false

func _handle_http(p: StreamPeerTCP, req: Dictionary) -> void:
	var h: Dictionary = req["headers"]
	if req["path"] != "/mcp" and req["path"] != "/":
		_send(p, 404, {}, "Not found. MCP endpoint: /mcp")
		return
	if not _origin_ok(str(h.get("origin", ""))):
		_send(p, 403, {}, "Forbidden origin")
		return
	if token != "" and str(h.get("authorization", "")) != "Bearer " + token:
		_send(p, 401, {"WWW-Authenticate": "Bearer"}, "Unauthorized")
		return
	match str(req["method"]):
		"POST":
			pass
		"DELETE":
			_sessions.erase(str(h.get("mcp-session-id", "")))
			status_changed.emit()
			_send(p, 200, {}, "")
			return
		_:
			_send(p, 405, {"Allow": "POST, DELETE"}, "This server answers POST requests with JSON (no SSE stream)")
			return
	var msg = JSON.parse_string(str(req["body"]))
	if msg == null:
		_send(p, 400, {}, JSON.stringify(_err(null, -32700, "Parse error")), "application/json")
		return
	var sid := str(h.get("mcp-session-id", ""))
	var out_headers := {}
	var responses: Array = []
	var batch: bool = msg is Array
	for m in (msg if batch else [msg]):
		if not (m is Dictionary):
			responses.append(_err(null, -32600, "Invalid Request"))
			continue
		var r = _rpc(m, sid, out_headers)
		if r != null:
			responses.append(r)
	if responses.is_empty():
		_send(p, 202, out_headers, "")
		return
	var protocol := str(h.get("mcp-protocol-version", ""))
	if protocol != "":
		out_headers["MCP-Protocol-Version"] = protocol
	_send(p, 200, out_headers, JSON.stringify(responses if batch else responses[0]), "application/json")

# ---------------------------------------------------------------------------
# JSON-RPC
# ---------------------------------------------------------------------------
static func _err(id, code: int, message: String) -> Dictionary:
	return {"jsonrpc": "2.0", "id": id, "error": {"code": code, "message": message}}

static func _ok(id, result: Dictionary) -> Dictionary:
	return {"jsonrpc": "2.0", "id": id, "result": result}

func _rpc(m: Dictionary, sid: String, out_headers: Dictionary):
	if not m.has("method"):
		return null   # a response from the client (we never send requests)
	var id = m.get("id")
	var is_notification: bool = not m.has("id")
	var method := str(m["method"])
	var params: Dictionary = m.get("params", {}) if m.get("params") is Dictionary else {}
	match method:
		"initialize":
			var asked := str(params.get("protocolVersion", ""))
			var pv: String = asked if PROTOCOL_VERSIONS.has(asked) else PROTOCOL_VERSIONS[0]
			var info: Dictionary = params.get("clientInfo", {}) if params.get("clientInfo") is Dictionary else {}
			var cname := str(info.get("name", "MCP 클라이언트"))
			var new_sid := "%08x%08x" % [randi(), randi()]
			_sessions[new_sid] = cname
			out_headers["Mcp-Session-Id"] = new_sid
			client_connected.emit(cname)
			status_changed.emit()
			return _ok(id, {"protocolVersion": pv,
				"capabilities": {"tools": {"listChanged": false}},
				"serverInfo": {"name": "metroville-3d", "title": "Metroville 3D", "version": GameVersion.display()},
				"instructions": instructions})
		"ping":
			return null if is_notification else _ok(id, {})
		"tools/list":
			return _ok(id, {"tools": tool_list()})
		"tools/call":
			var name := str(params.get("name", ""))
			var args: Dictionary = params.get("arguments", {}) if params.get("arguments") is Dictionary else {}
			var known := false
			for d in CityAITools.definitions():
				if d["function"]["name"] == name:
					known = true
			if not known:
				return _err(id, -32602, "Unknown tool: " + name)
			var why: String = can_run.call() if can_run.is_valid() else ""
			if why != "":
				return _ok(id, {"content": [{"type": "text", "text": why}], "isError": true})
			var out := tools.execute(name, args)
			calls += 1
			tool_called.emit(_sessions.get(sid, "MCP"), name, args, out)
			var text := CityAITools.summarize(out) + "\n" + JSON.stringify(out)
			return _ok(id, {"content": [{"type": "text", "text": text}], "isError": not bool(out.get("ok", false))})
	if method.begins_with("notifications/") or is_notification:
		return null
	return _err(id, -32601, "Method not found: " + method)

static func tool_list() -> Array:
	var out: Array = []
	for d in CityAITools.definitions():
		var f: Dictionary = d["function"]
		var t := {"name": f["name"], "description": f["description"], "inputSchema": f["parameters"]}
		var ann := {"readOnlyHint": READ_ONLY.has(f["name"]), "openWorldHint": false}
		if not READ_ONLY.has(f["name"]):
			ann["destructiveHint"] = DESTRUCTIVE.has(f["name"])
		t["annotations"] = ann
		out.append(t)
	return out
