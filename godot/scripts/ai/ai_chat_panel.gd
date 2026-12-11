class_name AiChatPanel
extends PanelContainer

# Right-side chat window for the AI city-planning assistant (EXAONE / Claude / GPT / Gemini / custom server).

var hud: SkylinesHUD
var agent: CityAIAgent

var _log: RichTextLabel
var _entry: LineEdit
var _send: Button
var _stop: Button
var _status: Label
var _settings: VBoxContainer
var _settings_box: ScrollContainer
var _suggest: HFlowContainer
var _f_url: LineEdit
var _f_model: LineEdit
var _f_key: LineEdit
var _f_follow: CheckBox
var _prov: OptionButton
var _sub: Label
var _key_hint: Label
var _models_popup: PopupMenu
var _dots_t: float = 0.0
var mcp: McpServer
var _m_on: CheckBox
var _m_port: LineEdit
var _m_token: LineEdit
var _m_status: Label
var _m_cmd: LineEdit

const SUGGESTIONS := ["도시 현황을 요약해 줘", "고속도로 근처에 주택가를 만들어 줘", "전력과 수도 부족을 해결해 줘", "상업·공업 지역도 균형 있게 넣어 줘", "학교·병원·공원을 배치해 줘"]
const COLORS := {"user": "#9fd8ff", "assistant": "#ffffff", "action": "#ffd27a", "result": "#8fe39a", "error": "#ff8a80", "info": "#b0bccc"}

func setup(p_hud: SkylinesHUD, p_agent: CityAIAgent) -> void:
	hud = p_hud
	agent = p_agent
	var sb := StyleBoxFlat.new()
	sb.bg_color = SkylinesHUD.PANEL_BG
	sb.border_color = Color(0.45, 0.75, 0.95, 0.30)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(12)
	sb.set_content_margin_all(10)
	sb.shadow_color = Color(0, 0, 0, 0.35)
	sb.shadow_size = 6
	add_theme_stylebox_override("panel", sb)
	mouse_filter = Control.MOUSE_FILTER_STOP
	anchor_left = 1.0; anchor_right = 1.0; anchor_top = 0.0; anchor_bottom = 1.0
	offset_left = -420; offset_right = -12; offset_top = 66; offset_bottom = -132
	visible = false

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 6)
	add_child(vb)
	# Header
	var head := HBoxContainer.new()
	vb.add_child(head)
	var title := hud._label("AI 비서", 15, Color.WHITE)
	head.add_child(title)
	_prov = OptionButton.new()
	_prov.tooltip_text = "대화할 AI 선택"
	_prov.focus_mode = Control.FOCUS_NONE
	_prov.add_theme_font_size_override("font_size", 12)
	_prov.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for id in LlmClient.PROVIDER_ORDER:
		var p: Dictionary = LlmClient.PROVIDERS[id]
		_prov.add_item("%s · %s" % [p["name"], p["vendor"]])
		_prov.set_item_metadata(_prov.item_count - 1, id)
	_prov.item_selected.connect(func(i): _set_provider(str(_prov.get_item_metadata(i))))
	head.add_child(_prov)
	var b_set := _btn("설정", "API 주소·모델·키 설정")
	b_set.pressed.connect(func(): show_settings(not _settings_box.visible))
	head.add_child(b_set)
	var b_new := _btn("새 대화", "대화 기록을 지웁니다")
	b_new.pressed.connect(_new_conversation)
	head.add_child(b_new)
	var b_close := _btn("닫기", "AI 창 닫기 (T)")
	b_close.pressed.connect(func(): toggle(false))
	head.add_child(b_close)
	_sub = hud._label("", 11, SkylinesHUD.TEXT_DIM)
	_sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vb.add_child(_sub)

	# Settings (hidden by default)
	# Settings live in a scroll area that shares the height with the conversation log
	_settings_box = ScrollContainer.new()
	_settings_box.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_settings_box.scroll_deadzone = 12
	_settings_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_settings_box.size_flags_stretch_ratio = 1.3
	_settings_box.visible = false
	vb.add_child(_settings_box)
	_settings = VBoxContainer.new()
	_settings.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_settings.add_theme_constant_override("separation", 4)
	_settings_box.add_child(_settings)
	_f_url = _field("API 주소", agent.client.base_url, false)
	_f_model = _field("모델", agent.client.model, false)
	var b_models := _btn("목록", "서버에서 사용할 수 있는 모델 목록을 불러옵니다")
	b_models.pressed.connect(_fetch_models)
	_f_model.get_parent().add_child(b_models)
	_models_popup = PopupMenu.new()
	_models_popup.id_pressed.connect(func(i): _f_model.text = _models_popup.get_item_text(_models_popup.get_item_index(i)))
	add_child(_models_popup)
	_f_key = _field("API 키", agent.client.api_key, true)
	_key_hint = hud._label("", 11, SkylinesHUD.TEXT_DIM)
	_key_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_settings.add_child(_key_hint)
	_f_follow = CheckBox.new()
	_f_follow.text = "AI가 작업하는 곳으로 카메라 이동"
	_f_follow.button_pressed = agent.tools.follow_camera
	_f_follow.add_theme_font_size_override("font_size", 12)
	_f_follow.toggled.connect(func(on): agent.tools.follow_camera = on)
	_settings.add_child(_f_follow)
	var srow := HBoxContainer.new()
	_settings.add_child(srow)
	var note := hud._label("키는 이 기기의 사용자 설정 파일에 저장됩니다.", 11, SkylinesHUD.TEXT_DIM)
	note.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	srow.add_child(note)
	var b_save := _btn("저장", "설정 저장", SkylinesHUD.ACCENT)
	b_save.pressed.connect(_save_settings)
	srow.add_child(b_save)
	var b_def := _btn("기본값", "선택한 AI의 기본 주소·모델로 되돌리기")
	b_def.pressed.connect(func():
		var p: Dictionary = LlmClient.PROVIDERS[agent.client.provider]
		_f_url.text = p["base_url"]
		_f_model.text = p["model"])
	srow.add_child(b_def)

	# Conversation log
	_log = RichTextLabel.new()
	_log.bbcode_enabled = true
	_log.scroll_following = true
	_log.selection_enabled = true
	_log.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_log.custom_minimum_size = Vector2(0, 120)
	_log.add_theme_font_size_override("normal_font_size", 13)
	_log.add_theme_font_size_override("bold_font_size", 13)
	var lsb := StyleBoxFlat.new()
	lsb.bg_color = Color(0.03, 0.05, 0.08, 0.6)
	lsb.set_corner_radius_all(8)
	lsb.set_content_margin_all(8)
	_log.add_theme_stylebox_override("normal", lsb)
	vb.add_child(_log)

	_suggest = HFlowContainer.new()
	_suggest.add_theme_constant_override("h_separation", 4)
	_suggest.add_theme_constant_override("v_separation", 4)
	vb.add_child(_suggest)
	for s in SUGGESTIONS:
		var b := _btn(s, "")
		b.add_theme_font_size_override("font_size", 11)
		b.pressed.connect(func(): _submit(s))
		_suggest.add_child(b)

	var srow2 := HBoxContainer.new()
	vb.add_child(srow2)
	_status = hud._label("", 12, SkylinesHUD.TEXT_DIM)
	_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	srow2.add_child(_status)
	_stop = _btn("중단", "진행 중인 작업을 멈춥니다")
	_stop.visible = false
	_stop.pressed.connect(func(): agent.cancel())
	srow2.add_child(_stop)

	var irow := HBoxContainer.new()
	irow.add_theme_constant_override("separation", 6)
	vb.add_child(irow)
	_entry = LineEdit.new()
	_entry.placeholder_text = "무엇을 만들까요? (Enter로 보내기)"
	_entry.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_entry.custom_minimum_size = Vector2(0, 34)
	_entry.text_submitted.connect(func(t): _submit(t))
	irow.add_child(_entry)
	_send = _btn("보내기", "", SkylinesHUD.ACCENT)
	_send.custom_minimum_size = Vector2(64, 34)
	_send.pressed.connect(func(): _submit(_entry.text))
	irow.add_child(_send)

	_sync_provider_ui()
	agent.log_added.connect(_on_log)
	agent.busy_changed.connect(_on_busy)
	_welcome()

# External AI apps over MCP: settings block + their actions shown in this log
func attach_mcp(p_mcp: McpServer) -> void:
	mcp = p_mcp
	var sep := HSeparator.new()
	_settings.add_child(sep)
	_settings.add_child(hud._label("외부 AI 연결 (MCP 서버)", 13, Color.WHITE))
	var desc := hud._label("Claude·Cursor 같은 MCP 지원 앱이 이 게임의 도시 건설 도구를 쓸 수 있게 합니다. 이 컴퓨터(127.0.0.1)에서만 접속됩니다.", 11, SkylinesHUD.TEXT_DIM)
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_settings.add_child(desc)
	_m_on = CheckBox.new()
	_m_on.text = "MCP 서버 켜기"
	_m_on.button_pressed = mcp.enabled
	_m_on.add_theme_font_size_override("font_size", 12)
	_settings.add_child(_m_on)
	_m_port = _field("포트", str(mcp.port), false)
	_m_token = _field("토큰(선택)", mcp.token, true)
	_m_token.placeholder_text = "비워 두면 인증 없음"
	_m_status = hud._label("", 11, SkylinesHUD.TEXT_DIM)
	_m_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_settings.add_child(_m_status)
	_m_cmd = LineEdit.new()
	_m_cmd.editable = false
	_m_cmd.select_all_on_focus = true
	_m_cmd.add_theme_font_size_override("font_size", 11)
	_m_cmd.tooltip_text = "Claude Code에서 이 명령으로 연결 (클릭 후 Ctrl+C)"
	_settings.add_child(_m_cmd)
	var row := HBoxContainer.new()
	_settings.add_child(row)
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(sp)
	var b := _btn("MCP 적용", "MCP 서버 설정을 저장하고 적용", SkylinesHUD.ACCENT)
	b.pressed.connect(_apply_mcp)
	row.add_child(b)
	mcp.status_changed.connect(_refresh_mcp)
	mcp.tool_called.connect(func(cn: String, name: String, args: Dictionary, out: Dictionary):
		_append("action", "[%s] %s" % [cn, CityAITools.describe(name, args)])
		_append("result" if out.get("ok", false) else "error", CityAITools.summarize(out)))
	mcp.client_connected.connect(func(cn: String): _append("info", "외부 AI가 MCP로 연결했습니다: %s" % cn))
	_refresh_mcp()

func _apply_mcp() -> void:
	mcp.enabled = _m_on.button_pressed
	mcp.port = clampi(int(_m_port.text), 1024, 65535) if _m_port.text.is_valid_int() else McpServer.DEFAULT_PORT
	mcp.token = _m_token.text.strip_edges()
	mcp.save_settings()
	var e := mcp.apply()
	_append("error" if e != "" else "info", e if e != "" else ("MCP 서버 %s" % (("실행 중: " + mcp.url()) if mcp.enabled else "꺼짐")))

func _refresh_mcp() -> void:
	if mcp == null or _m_status == null:
		return
	_m_port.text = str(mcp.port)
	if mcp.is_running():
		var names := mcp.client_names()
		_m_status.text = "실행 중 · %s%s" % [mcp.url(), (" · 연결: " + ", ".join(names)) if not names.is_empty() else ""]
	elif mcp.last_error != "":
		_m_status.text = "오류: " + mcp.last_error
	else:
		_m_status.text = "꺼져 있음"
	var auth := (" --header \"Authorization: Bearer %s\"" % mcp.token) if mcp.token != "" else ""
	_m_cmd.text = "claude mcp add --transport http metroville %s%s" % [mcp.url(), auth]

func _btn(text: String, tip: String, bg: Color = SkylinesHUD.BTN_BG) -> Button:
	var b := Button.new()
	b.text = text
	b.tooltip_text = tip
	b.focus_mode = Control.FOCUS_NONE
	hud._style_btn(b, bg, 6)
	b.add_theme_font_size_override("font_size", 12)
	return b

func _field(label: String, value: String, secret: bool) -> LineEdit:
	var row := HBoxContainer.new()
	_settings.add_child(row)
	var l := hud._label(label, 12, SkylinesHUD.TEXT_DIM)
	l.custom_minimum_size = Vector2(60, 0)
	row.add_child(l)
	var e := LineEdit.new()
	e.text = value
	e.secret = secret
	e.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	e.add_theme_font_size_override("font_size", 12)
	row.add_child(e)
	return e

func _welcome() -> void:
	_log.clear()
	_append("info", "안녕하세요, 시장님! 원하는 도시를 말로 설명해 주시면 도로·용도지역·시설을 대신 건설합니다.")
	if not agent.client.is_configured():
		_append("info", "먼저 [설정]에서 %s API 키를 입력하세요. (위쪽 목록에서 EXAONE·Claude·GPT·Gemini 중 고를 수 있습니다)" % agent.client.display_name())
	_suggest.visible = true

func _new_conversation() -> void:
	if agent.busy:
		return
	agent.reset_conversation()
	_welcome()

func _save_settings() -> void:
	_apply_fields()
	agent.client.save_settings()
	show_settings(false)
	_append("info", "설정을 저장했습니다. (%s · %s)" % [agent.client.display_name(), agent.client.model])
	_sync_provider_ui()

func _apply_fields() -> void:
	agent.client.set_provider_settings(agent.client.provider, _f_url.text.strip_edges(), _f_model.text.strip_edges(), _f_key.text.strip_edges())

func _set_provider(id: String) -> void:
	if agent.busy:
		_sync_provider_ui()
		return
	agent.client.select_provider(id)
	agent.client.save_settings()
	_sync_provider_ui()
	var p: Dictionary = LlmClient.PROVIDERS[id]
	_append("info", "AI를 %s(%s)로 바꿨습니다 · 모델 %s" % [p["name"], p["vendor"], agent.client.model if agent.client.model != "" else "(미입력)"])
	if not agent.client.is_configured():
		show_settings(true)
		_append("info", "[설정]에 %s API 키를 입력하고 저장하세요." % p["name"])

func _sync_provider_ui() -> void:
	var c := agent.client
	for i in range(_prov.item_count):
		if str(_prov.get_item_metadata(i)) == c.provider:
			_prov.select(i)
	_f_url.text = c.base_url
	_f_model.text = c.model
	_f_key.text = c.api_key
	var p: Dictionary = LlmClient.PROVIDERS[c.provider]
	_key_hint.text = ("키 발급: " + p["key_url"]) if p["key_url"] != "" else "OpenAI 호환(chat/completions + tool calling) 서버 주소를 입력하세요. 키가 필요 없으면 비워 두세요."
	_sub.text = "%s와(과) 대화하며 도시를 만드세요. 예) \"강 서쪽에 주거지 만들고 학교 지어 줘\"" % c.display_name()

func _fetch_models() -> void:
	if agent.busy or agent.client.is_busy_request():
		return
	_apply_fields()
	_append("info", "%s 모델 목록을 불러오는 중…" % agent.client.display_name())
	var r: Dictionary = await agent.client.list_models()
	if not r.get("ok", false):
		_append("error", "모델 목록을 불러오지 못했습니다: " + str(r.get("error", "")))
		return
	var ids: Array = r["models"]
	if ids.is_empty():
		_append("error", "사용할 수 있는 모델이 없습니다")
		return
	_models_popup.clear()
	for i in range(mini(ids.size(), 60)):
		_models_popup.add_item(str(ids[i]), i)
	_models_popup.popup(Rect2i(Vector2i(get_global_mouse_position()), Vector2i(260, 0)))

func show_settings(on: bool) -> void:
	_settings_box.visible = on
	if on:
		_suggest.visible = false

func toggle(on: bool) -> void:
	visible = on
	if on:
		_entry.grab_focus()
	else:
		_entry.release_focus()

func _submit(text: String) -> void:
	text = text.strip_edges()
	if text == "" or agent.busy:
		return
	_entry.text = ""
	_suggest.visible = false
	agent.send(text)

func _on_log(kind: String, text: String) -> void:
	if kind == "user":
		_suggest.visible = false
	_append(kind, text)

func _append(kind: String, text: String) -> void:
	var col: String = COLORS.get(kind, "#ffffff")
	var safe := text.replace("[", "[lb]")
	match kind:
		"user":
			_log.append_text("\n[color=%s][b]나[/b]  %s[/color]\n" % [col, safe])
		"assistant":
			_log.append_text("[color=%s][b]AI[/b]  %s[/color]\n" % [col, safe])
		"action":
			_log.append_text("[color=%s]  ▸ %s[/color]\n" % [col, safe])
		"result":
			_log.append_text("[color=%s]     %s[/color]\n" % [col, safe])
		"error":
			_log.append_text("[color=%s]  ! %s[/color]\n" % [col, safe])
		_:
			_log.append_text("[color=%s]%s[/color]\n" % [col, safe])

func _on_busy(b: bool) -> void:
	_send.disabled = b
	_stop.visible = b
	_status.text = ("%s 응답 대기 중…" % agent.client.display_name()) if b else ""
	_prov.disabled = b
	if not b and visible:
		_entry.grab_focus()

func _process(delta: float) -> void:
	if agent != null and agent.busy:
		_dots_t += delta
		_status.text = "%s 응답 대기 중" % agent.client.display_name() + ".".repeat(1 + int(_dots_t * 2.5) % 3)

func _input(event: InputEvent) -> void:
	# Esc leaves the text box (so game shortcuts work again); T in the box is just a letter
	if visible and _entry != null and _entry.has_focus() and event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		_entry.release_focus()
		get_viewport().set_input_as_handled()

func _gui_input(event: InputEvent) -> void:
	# keep wheel scrolling inside the panel from zooming the camera
	if event is InputEventMouseButton:
		accept_event()
