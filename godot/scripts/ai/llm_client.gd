class_name LlmClient
extends Node

# Chat client for the AI city assistant. One conversation format inside the game (OpenAI-style messages with
# tool_calls / role "tool"); each provider is reached in its own protocol:
#   - EXAONE, GPT (OpenAI), Gemini (Google's OpenAI-compatible endpoint), custom servers: POST {base}/chat/completions
#   - Claude (Anthropic): POST {base}/messages (native Messages API; content blocks are kept verbatim so
#     thinking blocks are replayed unchanged on the next turn)

const SETTINGS_PATH := "user://settings.cfg"
const PROVIDERS := {
	"exaone": {"name": "EXAONE", "vendor": "LG AI연구원", "kind": "openai", "base_url": "https://api.exaone.ai/v1", "model": "k-exaone_v2.5",
		"key_url": "https://exaone.ai", "env": "EXAONE_API_KEY"},
	"claude": {"name": "Claude", "vendor": "Anthropic", "kind": "anthropic", "base_url": "https://api.anthropic.com/v1", "model": "claude-opus-5-5",
		"key_url": "https://platform.claude.com", "env": "ANTHROPIC_API_KEY"},
	"gpt": {"name": "GPT", "vendor": "OpenAI", "kind": "openai", "base_url": "https://api.openai.com/v1", "model": "gpt-6.2-sol",
		"key_url": "https://platform.openai.com/api-keys", "env": "OPENAI_API_KEY"},
	"gemini": {"name": "Gemini", "vendor": "Google", "kind": "openai", "base_url": "https://generativelanguage.googleapis.com/v1beta/openai", "model": "gemini-3.5-flash",
		"key_url": "https://aistudio.google.com/apikey", "env": "GEMINI_API_KEY"},
	"custom": {"name": "직접 입력", "vendor": "OpenAI 호환 서버", "kind": "openai", "base_url": "http://127.0.0.1:8000/v1", "model": "",
		"key_url": "", "env": ""}
}
const PROVIDER_ORDER := ["exaone", "claude", "gpt", "gemini", "custom"]
# Claude models that accept the server-side refusal fallback ("default" routing)
const CLAUDE_FALLBACK_MODELS := ["claude-opus-5-5", "claude-opus-5", "claude-fable-5-2", "claude-fable-5-1", "claude-sonnet-5-5"]

var provider: String = "exaone"
var base_url: String = ""
var model: String = ""
var api_key: String = ""
var _per: Dictionary = {}      # provider id -> {"base_url", "model", "api_key"}
var _http: HTTPRequest

func _ready() -> void:
	_http = HTTPRequest.new()
	_http.use_threads = true
	add_child(_http)

# ---------------------------------------------------------------------------
# Settings (one section per provider; switching keeps each provider's own key/model)
# ---------------------------------------------------------------------------
func load_settings() -> void:
	var cfg := ConfigFile.new()
	var have := cfg.load(SETTINGS_PATH) == OK
	for id in PROVIDER_ORDER:
		var p: Dictionary = PROVIDERS[id]
		_per[id] = {"base_url": p["base_url"], "model": p["model"], "api_key": ""}
		if have and cfg.has_section("ai_" + id):
			_per[id]["base_url"] = str(cfg.get_value("ai_" + id, "base_url", p["base_url"]))
			_per[id]["model"] = str(cfg.get_value("ai_" + id, "model", p["model"]))
			_per[id]["api_key"] = str(cfg.get_value("ai_" + id, "api_key", ""))
		if p["env"] != "" and OS.has_environment(p["env"]) and str(_per[id]["api_key"]) == "":
			_per[id]["api_key"] = OS.get_environment(p["env"])
	if have:
		provider = str(cfg.get_value("ai", "provider", "exaone"))
		# v1.6 kept a single EXAONE configuration in [ai]
		if not cfg.has_section("ai_exaone") and cfg.has_section_key("ai", "api_key"):
			_per["exaone"] = {"base_url": str(cfg.get_value("ai", "base_url", PROVIDERS["exaone"]["base_url"])),
				"model": str(cfg.get_value("ai", "model", PROVIDERS["exaone"]["model"])), "api_key": str(cfg.get_value("ai", "api_key", ""))}
	# Development / testing overrides
	if OS.has_environment("EXAONE_BASE_URL"):
		_per["exaone"]["base_url"] = OS.get_environment("EXAONE_BASE_URL")
	if OS.has_environment("EXAONE_MODEL"):
		_per["exaone"]["model"] = OS.get_environment("EXAONE_MODEL")
	if OS.has_environment("LLM_PROVIDER") and PROVIDERS.has(OS.get_environment("LLM_PROVIDER")):
		provider = OS.get_environment("LLM_PROVIDER")
	if not PROVIDERS.has(provider):
		provider = "exaone"
	for pair in [["LLM_BASE_URL", "base_url"], ["LLM_MODEL", "model"], ["LLM_API_KEY", "api_key"]]:
		if OS.has_environment(pair[0]):
			_per[provider][pair[1]] = OS.get_environment(pair[0])
	select_provider(provider)

func select_provider(id: String) -> void:
	if not PROVIDERS.has(id):
		return
	provider = id
	if not _per.has(id):
		_per[id] = {"base_url": PROVIDERS[id]["base_url"], "model": PROVIDERS[id]["model"], "api_key": ""}
	base_url = str(_per[id]["base_url"])
	model = str(_per[id]["model"])
	api_key = str(_per[id]["api_key"])

func provider_settings(id: String) -> Dictionary:
	return _per.get(id, {"base_url": PROVIDERS[id]["base_url"], "model": PROVIDERS[id]["model"], "api_key": ""})

func set_provider_settings(id: String, url: String, mdl: String, key: String) -> void:
	_per[id] = {"base_url": url, "model": mdl, "api_key": key}
	if id == provider:
		select_provider(id)

func save_settings() -> void:
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS_PATH)
	for k in ["base_url", "model", "api_key"]:
		if cfg.has_section_key("ai", k):
			cfg.erase_section_key("ai", k)
	cfg.set_value("ai", "provider", provider)
	for id in _per.keys():
		for k in ["base_url", "model", "api_key"]:
			cfg.set_value("ai_" + id, k, _per[id][k])
	cfg.save(SETTINGS_PATH)

func is_busy_request() -> bool:
	return _http != null and _http.get_http_client_status() != HTTPClient.STATUS_DISCONNECTED

func display_name() -> String:
	return str(PROVIDERS[provider]["name"])

func kind() -> String:
	return str(PROVIDERS[provider]["kind"])

func is_configured() -> bool:
	return api_key.strip_edges() != "" or base_url.begins_with("http://127.0.0.1") or base_url.begins_with("http://localhost")

func _base() -> String:
	var u := base_url.strip_edges()
	while u.ends_with("/"):
		u = u.substr(0, u.length() - 1)
	for suffix in ["/chat/completions", "/messages"]:
		if u.ends_with(suffix):
			u = u.substr(0, u.length() - suffix.length())
	return u

func _headers() -> PackedStringArray:
	var h := PackedStringArray(["Content-Type: application/json", "Accept: application/json"])
	var key := api_key.strip_edges()
	if kind() == "anthropic":
		h.append("anthropic-version: 2023-06-01")
		if key != "":
			h.append("x-api-key: " + key)
	elif key != "":
		h.append("Authorization: Bearer " + key)
	return h

func _timeout() -> float:
	return 300.0 if kind() == "anthropic" else 180.0

# ---------------------------------------------------------------------------
# Chat
# ---------------------------------------------------------------------------
# messages: [{"role": "system"|"user"|"assistant"|"tool", ...}] in OpenAI style; tools: OpenAI "tools" array.
# Returns {"ok": true, "message": {role, content, tool_calls?, ...}, "finish_reason"} or {"ok": false, "error", ...}.
func chat(messages: Array, tools: Array = []) -> Dictionary:
	var url: String
	var body: Dictionary
	var headers := _headers()
	if kind() == "anthropic":
		url = _base() + "/messages"
		body = anthropic_body(messages, tools, model)
		if CLAUDE_FALLBACK_MODELS.has(model):
			# Server-side refusal fallback: a declined request is re-run on a fallback model in the same call
			body["fallbacks"] = "default"
			headers.append("anthropic-beta: server-side-fallback-2026-07-01")
	else:
		url = _base() + "/chat/completions"
		body = openai_body(messages, tools, model, provider)
	_http.timeout = _timeout()
	var err := _http.request(url, headers, HTTPClient.METHOD_POST, JSON.stringify(body))
	if err != OK:
		return {"ok": false, "error": "요청을 보낼 수 없습니다 (오류 %d). API 주소를 확인하세요." % err}
	var res: Array = await _http.request_completed
	var text := (res[3] as PackedByteArray).get_string_from_utf8()
	if kind() == "anthropic":
		return parse_anthropic(int(res[0]), int(res[1]), text)
	return parse_response(int(res[0]), int(res[1]), text)

# Fetches the provider's model list (GET {base}/models) so the player can pick a current model name
func list_models() -> Dictionary:
	_http.timeout = 30.0
	var err := _http.request(_base() + "/models", _headers(), HTTPClient.METHOD_GET)
	if err != OK:
		return {"ok": false, "error": "요청을 보낼 수 없습니다 (오류 %d)" % err}
	var res: Array = await _http.request_completed
	var text := (res[3] as PackedByteArray).get_string_from_utf8()
	var chk := _http_error(int(res[0]), int(res[1]), text)
	if not chk.is_empty():
		return chk
	var data = JSON.parse_string(text)
	var ids: Array = []
	if data is Dictionary:
		for m in data.get("data", data.get("models", [])):
			if m is Dictionary:
				var id := str(m.get("id", m.get("name", "")))
				if id.begins_with("models/"):
					id = id.substr(7)
				if id != "":
					ids.append(id)
	ids.sort()
	return {"ok": true, "models": ids}

# ---------------------------------------------------------------------------
# OpenAI-compatible protocol
# ---------------------------------------------------------------------------
static func openai_body(messages: Array, tools: Array, mdl: String, prov: String) -> Dictionary:
	var clean: Array = []
	for m in messages:
		var c := {}
		for k in (m as Dictionary).keys():
			if not String(k).begins_with("_"):
				c[k] = m[k]
		if c.get("role") == "assistant" and c.has("tool_calls") and str(c.get("content", "")) == "":
			c["content"] = null
		clean.append(c)
	var body := {"model": mdl, "messages": clean}
	if not tools.is_empty():
		body["tools"] = tools
		body["tool_choice"] = "auto"
	match prov:
		"gpt":
			body["max_completion_tokens"] = 16000   # reasoning models: no max_tokens / temperature
		"gemini":
			body["max_tokens"] = 16000
		_:
			body["max_tokens"] = 4096
			body["temperature"] = 0.3
	return body

static func _http_error(result: int, code: int, text: String) -> Dictionary:
	if result != HTTPRequest.RESULT_SUCCESS:
		var why: String = {HTTPRequest.RESULT_CANT_CONNECT: "서버에 연결할 수 없습니다", HTTPRequest.RESULT_CANT_RESOLVE: "주소를 찾을 수 없습니다",
			HTTPRequest.RESULT_TIMEOUT: "응답 시간이 초과되었습니다", HTTPRequest.RESULT_TLS_HANDSHAKE_ERROR: "보안 연결(TLS)에 실패했습니다",
			HTTPRequest.RESULT_CONNECTION_ERROR: "연결이 끊어졌습니다"}.get(result, "네트워크 오류 (%d)" % result)
		return {"ok": false, "error": why}
	if code >= 200 and code < 300:
		return {}
	var data = JSON.parse_string(text)
	var msg := text.substr(0, 300)
	if data is Dictionary and data.has("error"):
		var e = data["error"]
		msg = str(e.get("message", e)) if e is Dictionary else str(e)
	elif data is Array and not data.is_empty() and data[0] is Dictionary and data[0].has("error"):
		msg = str(data[0]["error"].get("message", data[0]["error"]))
	var hint := ""
	if code == 401 or code == 403:
		hint = " — API 키를 확인하세요"
	elif code == 404:
		hint = " — API 주소 또는 모델 이름을 확인하세요 ([모델 목록]으로 확인)"
	elif code == 429:
		hint = " — 요청 한도를 초과했습니다. 잠시 후 다시 시도하세요"
	elif code == 529 or code == 503:
		hint = " — 서버가 혼잡합니다. 잠시 후 다시 시도하세요"
	return {"ok": false, "error": "HTTP %d: %s%s" % [code, msg, hint], "status": code, "raw_error": msg}

static func parse_response(result: int, code: int, text: String) -> Dictionary:
	var chk := _http_error(result, code, text)
	if not chk.is_empty():
		return chk
	var data = JSON.parse_string(text)
	if not (data is Dictionary) or not data.has("choices") or (data["choices"] as Array).is_empty():
		return {"ok": false, "error": "응답 형식을 해석할 수 없습니다: " + text.substr(0, 200)}
	var choice: Dictionary = data["choices"][0]
	var msg: Dictionary = choice.get("message", {})
	return {"ok": true, "message": msg, "finish_reason": str(choice.get("finish_reason", "")), "usage": data.get("usage", {})}

# ---------------------------------------------------------------------------
# Anthropic Messages protocol
# ---------------------------------------------------------------------------
static func _tool_id(s: String) -> String:
	var out := ""
	for ch in s:
		var ok := (ch >= "a" and ch <= "z") or (ch >= "A" and ch <= "Z") or (ch >= "0" and ch <= "9") or ch == "_" or ch == "-"
		out += ch if ok else "_"
	return out if out != "" else "call"

static func anthropic_body(messages: Array, tools: Array, mdl: String) -> Dictionary:
	var system := ""
	var out: Array = []
	var push_user := func(block: Dictionary) -> void:
		if not out.is_empty() and out[out.size() - 1]["role"] == "user":
			(out[out.size() - 1]["content"] as Array).append(block)
		else:
			out.append({"role": "user", "content": [block]})
	for m in messages:
		match str(m.get("role", "")):
			"system":
				system += ("\n\n" if system != "" else "") + str(m.get("content", ""))
			"user":
				push_user.call({"type": "text", "text": str(m.get("content", ""))})
			"assistant":
				var blocks: Array = []
				if m.has("_anthropic_content"):
					blocks = (m["_anthropic_content"] as Array).duplicate(true)   # replayed verbatim (thinking included)
				else:
					var txt := str(m.get("content", "")) if m.get("content") != null else ""
					if txt != "":
						blocks.append({"type": "text", "text": txt})
					for c in m.get("tool_calls", []):
						var fn: Dictionary = c.get("function", {})
						var args = fn.get("arguments", {})
						if args is String:
							args = JSON.parse_string(args) if (args as String).strip_edges() != "" else {}
						blocks.append({"type": "tool_use", "id": _tool_id(str(c.get("id", ""))), "name": str(fn.get("name", "")), "input": args if args is Dictionary else {}})
				if blocks.is_empty():
					blocks.append({"type": "text", "text": "(응답 없음)"})
				out.append({"role": "assistant", "content": blocks})
			"tool":
				var content := str(m.get("content", ""))
				var parsed = JSON.parse_string(content)
				var block := {"type": "tool_result", "tool_use_id": _tool_id(str(m.get("tool_call_id", ""))), "content": content}
				if parsed is Dictionary and not bool(parsed.get("ok", true)):
					block["is_error"] = true
				push_user.call(block)
	var atools: Array = []
	for t in tools:
		var f: Dictionary = t.get("function", t)
		atools.append({"name": f["name"], "description": f.get("description", ""), "input_schema": f.get("parameters", {"type": "object", "properties": {}})})
	var body := {"model": mdl, "max_tokens": 16000, "messages": out}
	if system != "":
		body["system"] = system
	if not atools.is_empty():
		body["tools"] = atools
	return body

static func parse_anthropic(result: int, code: int, text: String) -> Dictionary:
	var chk := _http_error(result, code, text)
	if not chk.is_empty():
		var raw := str(chk.get("raw_error", ""))
		# Replayed thinking no longer matches the conversation (e.g. after history trimming): strip and retry once
		if code == 400 and raw.contains("signature") and raw.contains("thinking"):
			chk["retry_strip_thinking"] = true
		return chk
	var data = JSON.parse_string(text)
	if not (data is Dictionary) or not data.has("content"):
		return {"ok": false, "error": "응답 형식을 해석할 수 없습니다: " + text.substr(0, 200)}
	var content: Array = data["content"]
	var texts: Array[String] = []
	var calls: Array = []
	for b in content:
		match str(b.get("type", "")):
			"text":
				texts.append(str(b.get("text", "")))
			"tool_use":
				calls.append({"id": str(b["id"]), "type": "function", "function": {"name": str(b["name"]), "arguments": JSON.stringify(b.get("input", {}))}})
	var stop := str(data.get("stop_reason", ""))
	var msg := {"role": "assistant", "content": "\n".join(texts).strip_edges(), "_anthropic_content": content}
	if stop == "refusal":
		var det = data.get("stop_details")
		var why := str(det.get("explanation", "")) if det is Dictionary and det.get("explanation") != null else ""
		msg["content"] = "요청이 안전 정책에 따라 거절되었습니다." + ((" (" + why + ")") if why != "" else "")
		calls.clear()
	elif stop == "max_tokens" and not calls.is_empty():
		# a tool call cut off mid-way would carry incomplete input: don't run it
		calls.clear()
		msg["content"] = (str(msg["content"]) + "\n(응답이 길이 제한에 걸려 중단되었습니다)").strip_edges()
	if not calls.is_empty():
		msg["tool_calls"] = calls
	return {"ok": true, "message": msg, "finish_reason": stop, "usage": data.get("usage", {})}

# Removes thinking blocks from stored Claude turns (allowed edit: removing all of them keeps the rest valid)
static func strip_thinking(history: Array) -> void:
	for m in history:
		if m is Dictionary and m.has("_anthropic_content"):
			m["_anthropic_content"] = (m["_anthropic_content"] as Array).filter(func(b): return not (str(b.get("type", "")) in ["thinking", "redacted_thinking"]))

# Assistant text without reasoning blocks some models put inline
static func clean_content(content) -> String:
	if content == null:
		return ""
	var s := str(content)
	for tag in ["think", "thought", "thinking"]:
		var rx := RegEx.new()
		rx.compile("(?s)<%s>.*?</%s>" % [tag, tag])
		s = rx.sub(s, "", true)
	return s.strip_edges()
