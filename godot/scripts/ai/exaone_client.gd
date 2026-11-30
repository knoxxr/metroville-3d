class_name ExaoneClient
extends Node

# Minimal OpenAI-compatible chat-completions client (LG AI Research EXAONE API by default).
# Any server speaking the same protocol works too (self-hosted vLLM with EXAONE, etc.).
#   POST {base_url}/chat/completions   Authorization: Bearer <api_key>

const DEFAULT_BASE_URL := "https://api.exaone.ai/v1"
const DEFAULT_MODEL := "k-exaone_v2.5"
const SETTINGS_PATH := "user://settings.cfg"

var base_url: String = DEFAULT_BASE_URL
var model: String = DEFAULT_MODEL
var api_key: String = ""
var temperature: float = 0.3
var max_tokens: int = 4096
var timeout_sec: float = 120.0

var _http: HTTPRequest

func _ready() -> void:
	_http = HTTPRequest.new()
	_http.timeout = timeout_sec
	_http.use_threads = true
	add_child(_http)

func load_settings() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS_PATH) == OK:
		base_url = str(cfg.get_value("ai", "base_url", DEFAULT_BASE_URL))
		model = str(cfg.get_value("ai", "model", DEFAULT_MODEL))
		api_key = str(cfg.get_value("ai", "api_key", ""))
	# Environment variables override (handy for development / CI)
	if OS.has_environment("EXAONE_API_KEY"):
		api_key = OS.get_environment("EXAONE_API_KEY")
	if OS.has_environment("EXAONE_BASE_URL"):
		base_url = OS.get_environment("EXAONE_BASE_URL")
	if OS.has_environment("EXAONE_MODEL"):
		model = OS.get_environment("EXAONE_MODEL")

func save_settings() -> void:
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS_PATH)
	cfg.set_value("ai", "base_url", base_url)
	cfg.set_value("ai", "model", model)
	cfg.set_value("ai", "api_key", api_key)
	cfg.save(SETTINGS_PATH)

func is_configured() -> bool:
	return api_key.strip_edges() != "" or base_url.begins_with("http://127.0.0.1") or base_url.begins_with("http://localhost")

func is_busy() -> bool:
	return _http != null and _http.get_http_client_status() != HTTPClient.STATUS_DISCONNECTED

func _endpoint() -> String:
	var u := base_url.strip_edges()
	while u.ends_with("/"):
		u = u.substr(0, u.length() - 1)
	if u.ends_with("/chat/completions"):
		return u
	return u + "/chat/completions"

# Sends one chat request. Returns {"ok": true, "message": {...assistant message...}, "finish_reason": "..."}
# or {"ok": false, "error": "..."}.
func chat(messages: Array, tools: Array = []) -> Dictionary:
	var body := {"model": model, "messages": messages, "temperature": temperature, "max_tokens": max_tokens}
	if not tools.is_empty():
		body["tools"] = tools
		body["tool_choice"] = "auto"
	var headers := PackedStringArray(["Content-Type: application/json", "Accept: application/json"])
	if api_key.strip_edges() != "":
		headers.append("Authorization: Bearer " + api_key.strip_edges())
	var err := _http.request(_endpoint(), headers, HTTPClient.METHOD_POST, JSON.stringify(body))
	if err != OK:
		return {"ok": false, "error": "요청을 보낼 수 없습니다 (오류 %d). API 주소를 확인하세요." % err}
	var res: Array = await _http.request_completed
	return parse_response(int(res[0]), int(res[1]), (res[3] as PackedByteArray).get_string_from_utf8())

static func parse_response(result: int, code: int, text: String) -> Dictionary:
	if result != HTTPRequest.RESULT_SUCCESS:
		var why: String = {HTTPRequest.RESULT_CANT_CONNECT: "서버에 연결할 수 없습니다", HTTPRequest.RESULT_CANT_RESOLVE: "주소를 찾을 수 없습니다",
			HTTPRequest.RESULT_TIMEOUT: "응답 시간이 초과되었습니다", HTTPRequest.RESULT_TLS_HANDSHAKE_ERROR: "보안 연결(TLS)에 실패했습니다",
			HTTPRequest.RESULT_CONNECTION_ERROR: "연결이 끊어졌습니다"}.get(result, "네트워크 오류 (%d)" % result)
		return {"ok": false, "error": why}
	var data = JSON.parse_string(text)
	if code < 200 or code >= 300:
		var msg := text.substr(0, 300)
		if data is Dictionary and data.has("error"):
			var e = data["error"]
			msg = str(e.get("message", e)) if e is Dictionary else str(e)
		var hint := ""
		if code == 401 or code == 403:
			hint = " — API 키를 확인하세요"
		elif code == 404:
			hint = " — API 주소 또는 모델 이름을 확인하세요"
		elif code == 429:
			hint = " — 요청 한도를 초과했습니다. 잠시 후 다시 시도하세요"
		return {"ok": false, "error": "HTTP %d: %s%s" % [code, msg, hint]}
	if not (data is Dictionary) or not data.has("choices") or (data["choices"] as Array).is_empty():
		return {"ok": false, "error": "응답 형식을 해석할 수 없습니다: " + text.substr(0, 200)}
	var choice: Dictionary = data["choices"][0]
	var msg: Dictionary = choice.get("message", {})
	return {"ok": true, "message": msg, "finish_reason": str(choice.get("finish_reason", "")), "usage": data.get("usage", {})}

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
