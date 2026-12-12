class_name SkylinesHUD
extends CanvasLayer

signal speed_changed(mult: float)
signal lighting_cycled
signal tool_selected(tool_mode: String, sub_id: String)
signal road_curve_changed(curved: bool)
signal road_grid_changed(grid: bool)
signal road_elev_changed(elev: int)
signal zone_brush_changed(brush: String)
signal land_brush_changed(size: String)
signal infoview_changed(mode: String)
signal bulldoze_building_requested(bid: int)
signal event_clicked(pos: Vector3, bid: int)
signal view_preset_requested(preset: String)
signal new_city_requested
signal demo_requested
signal real_city_requested(id: String)
signal quality_changed(level: int)
signal save_requested(slot: String)
signal load_requested(slot: String)
signal map_mode_toggled
signal scenario_requested(id: String)
signal tutorial_requested
signal tutorial_skip
signal tutorial_quit
signal ai_chat_toggled
signal ui_size_changed(idx: int)
signal cancel_requested
signal rotate_requested
signal confirm_requested
signal touch_pan_toggled(pan_mode: bool)
signal touch_elev_cycled
signal touch_sample_h_requested
signal undo_requested
signal ui_clicked
signal inspector_closed
signal building_routes_toggled(bid: int, show: bool)
signal vehicle_follow_toggled(vid: int, on: bool)
signal citizen_follow_toggled(pid: int, on: bool)
signal focus_building_requested(bid: int)
signal road_oneway_requested(sid: int)
signal road_bulldoze_requested(sid: int)
signal transit_line_focus_requested(pos: Vector3)
signal transit_changed_ui
signal relocate_building_requested(bid: int)
signal backup_file_export_requested
signal backup_file_import_requested(path: String)
signal backup_code_copy_requested
signal backup_code_import_requested(code: String)
signal sim_baseline_capture_requested
signal sim_baseline_restore_requested
signal sim_fast_forward_requested(days: int)
signal sim_diff_overlay_requested(metric: String)
signal sim_od_toggle_requested(on: bool)
signal sim_isochrone_tool_requested(mode: String, minutes: float)
signal sim_shock_requested(kind: String)
signal sim_export_report_requested(fmt: String)
signal sim_focus_pos_requested(pos: Vector3)
signal sim_gis_mode_toggled(on: bool)
signal sim_fast_forward_cancel_requested
signal sim_scenario_save_requested(slot: String)
signal sim_sweep_requested(param: String)
signal sim_period_changed(period: String)
signal sim_traffic_control_toggled(key: String, on: bool)
signal sim_audit_apply_requested(action_id: String)
signal template_map_requested(template_id: String)
signal map_import_file_requested(path: String)
var audio: GameAudio
var _audio_sliders := {}
var _audio_mute: CheckButton
var _btn_undo: Button
var _econ_budget_box: VBoxContainer
var _budget_rows := {}
var _budget_total: Label
var _budget_sync := false
var _econ_set_tab: Callable
var _backup_modal: PanelContainer
var _backup_code_edit: TextEdit
var _backup_status: Label
var _backup_file_list: VBoxContainer
var _backup_dir_lbl: Label
var _sim_panel: PanelContainer
var _sim_tab_btns: Array[Button] = []
var _sim_tabs: Array[Control] = []
var _sim_tab_idx: int = 0
var _sim_base_lbl: Label
var _sim_ab_box: VBoxContainer
var _sim_scenario_box: VBoxContainer
var _sim_sweep_box: VBoxContainer
var _sim_timeline_box: VBoxContainer
var _sim_diff_btns := {}
var _sim_period_btns := {}
var _sim_sig_opt_btn: Button
var _sim_bus_prio_btn: Button
var _sim_od_btn: Button
var _sim_od_summary: Label
var _sim_los_summary: Label
var _sim_los_box: VBoxContainer
var _sim_bn_box: VBoxContainer
var _sim_iso_lbl: Label
var _sim_iso_btns := {}
var _sim_fare_slider: HSlider
var _sim_fare_lbl: Label
var _sim_demo_box: VBoxContainer
var _sim_audit_box: VBoxContainer
var _sim_explain_box: VBoxContainer
var _sim_climate_box: VBoxContainer
var _sim_res_lbl: Label
var _sim_shock_status: Label
var _sim_gis_btn: Button
var _sim_mini_bar: PanelContainer
var _sim_mini_lbl: Label
var _sim_mini_gis_btn: Button
var _sim_prog_box: HBoxContainer
var _sim_prog_bar: ProgressBar
var _sim_prog_lbl: Label
var _map_import_dialog: FileDialog
var _dist_ord_sliders := {}
var _dist_ord_labels := {}

# Menu sliders follow the loaded audio settings
func sync_audio() -> void:
	if audio == null:
		return
	_budget_sync = true
	for k in _audio_sliders.keys():
		(_audio_sliders[k] as HSlider).value = float(audio.vol[k]) * 100.0
	_audio_mute.button_pressed = audio.muted
	_budget_sync = false
	for k in _audio_sliders.keys():
		var sl: HSlider = _audio_sliders[k]
		((sl.get_parent().get_child(2)) as Label).text = "%d%%" % int(sl.value)

func show_budget_tab() -> void:
	if _econ_set_tab.is_valid():
		_econ_set_tab.call(true)

const ACCENT := Color(0.18, 0.66, 0.92)
const PANEL_BG := Color(0.07, 0.10, 0.15, 0.93)
const BTN_BG := Color(0.14, 0.19, 0.27)
const TEXT_DIM := Color(0.66, 0.74, 0.84)

const CATEGORIES := [
	["roads", "도로", "road"], ["zoning", "용도지역", "zone"], ["transit", "대중교통", "bus"], ["urban", "도시개발", "city"], ["power", "전력", "power"], ["water", "수도", "water"],
	["env", "환경", "recycle"], ["health", "의료·복지", "health"], ["safety", "안전", "shield"], ["edu", "교육", "edu"],
	["park", "공원·조경", "park"], ["landmark", "랜드마크", "landmark"]
]
const INFOVIEWS := [
	["none", "기본", "eye"], ["power", "전력", "power"], ["water", "수도", "water"], ["traffic", "교통", "traffic"],
	["landvalue", "지가", "landvalue"], ["happiness", "행복도", "happy"], ["pollution", "오염", "pollution"], ["level", "건물 등급", "level"],
	["fire", "소방", "fire"], ["police", "치안", "police"], ["health", "의료", "health"], ["edu", "교육", "edu"],
	["park", "여가", "park"], ["zoning", "용도지역", "zone"], ["transit", "대중교통", "bus"], ["price", "집값", "price"],
	["school", "학군", "edu"], ["age", "건물 연령", "age"], ["flood", "침수 위험", "water"], ["network", "기반시설망", "power"]
]
const INFO_LEGEND := {
	"none": "", "power": "초록: 전력 공급 · 빨강: 정전 · 보라: 전력망 미연결 · 노랑: 발전소", "water": "파랑: 급수 · 빨강: 단수 · 주황: 수압 부족 · 하늘색: 취수장·배수지",
	"traffic": "도로 색: 초록 원활 → 빨강 정체", "landvalue": "빨강 낮음 → 초록 높음 (서비스·공원↑ 오염↓)",
	"happiness": "빨강 불만 → 초록 행복", "pollution": "갈색: 산업 오염 범위 (주거지 근처 금지)",
	"level": "연보라 1등급 → 진보라 최고 등급", "fire": "주황: 소방서 관할 구역", "police": "파랑: 경찰서 관할 구역",
	"health": "분홍: 병원 진료권", "edu": "보라: 학교·대학 통학권", "park": "초록: 공원·랜드마크 여가 범위",
	"zoning": "용도지역 (도시계획 색상): 노랑 계열 주거 · 주황 준주거 · 분홍~빨강 상업 · 보라 준공업",
	"transit": "지하철·버스 노선. 초록: 역세권 500m (지가↑ · 용적률 최대 +30%) · 하늘색: 버스 정류장 300m",
	"price": "주거 건물 평당 가격: 빨강 저렴 → 초록 고가 (지가·학군·역세권·신축)",
	"school": "학군 점수: 학교·대학 통학권 + 학원가(분홍 상가). 보라: 학교",
	"age": "초록 신축 → 노랑 → 갈색 노후 (재건축 대상)",
	"flood": "파랑: 하천 범람 시 침수 위험 지역 · 초록: 빗물펌프장 보호 범위",
	"network": "같은 색 = 같은 전력망(도로·송전선으로 이어진 구역) · 빨강: 전력망 미연결 · 주황: 수압 부족 · 회색: 하수 처리 구역 밖"
}
const ZONE_ICONS := {1: "res", 7: "villa", 2: "res_high", 8: "mixed", 3: "com", 4: "com_high", 5: "office", 6: "ind"}

var _sim: CitySimulation
var _root: Control
var _ui_panels: Array[Control] = []

var _lbl_city: Label
var _lbl_date: Label
var _lbl_pop: Label
var _lbl_money: Label
var _lbl_income: Label
var _lbl_happy: Label
var _lbl_env: Label
var _stats_panel: PanelContainer
var _stats_lbl: Label
var _stats_graph: Control
var _stats_sim: CitySimulation
var _policy_panel: PanelContainer
var _transit_panel: PanelContainer
var _transit_summary: Label
var _transit_list: VBoxContainer
var _transit_ver_shown: int = -1
var _insp_mode: String = ""     # "", "building", "vehicle", "road"
var _insp_extra: Button
var _insp_del: Button
var _insp_reloc: Button
var _insp_routes_on: bool = false
var _insp_following: bool = false
var _roads_tab: int = 0
var _park_tab: int = 0
var _land_brush: String = "med"
var _ms_popup: PanelContainer
var _ms_pop_title: Label
var _ms_pop_sub: Label
var _ms_pop_body: VBoxContainer
var _policy_rows: Dictionary = {}
var _policy_cost: Label
var _sc_panel: PanelContainer
var _sc_lbl: Label
var _result_panel: PanelContainer
var _result_lbl: Label
var _tut_panel: PanelContainer
var _tut_title: Label
var _tut_text: Label
var _rci_fills: Dictionary = {}
var _spd_buttons: Array[Button] = []
var _cat_buttons: Dictionary = {}
var _btn_bulldoze: Button
var _btn_light: Button

var _news_btn: Button
var _news_icon: Panel
var _news_pos := Vector3.ZERO
var _news_bid := -1

var _tray: PanelContainer
var _tray_items: HBoxContainer
var _tray_opts: HBoxContainer
var _tray_title: Label
var _active_cat: String = ""
var _active_item: String = ""
var _item_buttons: Dictionary = {}
var _opt_buttons: Dictionary = {}
var _curved: bool = false
var _grid_road: bool = false
var _brush: String = "fill"
var _elev: int = 0
var _compact: bool = false
var _ui_size_buttons: Array[Button] = []
# Touch screens have no right-click, Esc or R key: a contextual right-edge floating bar stands in while a tool is active
var _touch_ui: bool = false
var _touch_bar: VBoxContainer
var _touch_confirm: Button
var _touch_pan: Button
var _touch_rotate: Button
var _touch_elev: Button
var _touch_sample_h: Button
var _touch_cancel: Button
var _touch_pan_mode: bool = false
var _cur_tool: String = "inspect"
var _cur_sub: String = ""
var _top_left: Control
var _top_right: Control
var _news_cc: CenterContainer
var _news_vp_w: float = -1.0

var _iv_panel: PanelContainer
var _iv_buttons: Dictionary = {}
var _iv_legend: Label
var _active_iv: String = "none"

var _econ_panel: PanelContainer
var _econ_labels: Dictionary = {}
var _econ_graph: Control
var _ms_panel: PanelContainer
var _ms_box: VBoxContainer
var _ms_progress: ProgressBar
var _ms_label: Label
var _menu_panel: PanelContainer
var _quality_buttons: Array[Button] = []
var _slot_labels: Dictionary = {}
var _btn_map: Button

var _insp: PanelContainer
var _insp_title: Label
var _insp_icon: UiIcons
var _insp_lvl: Label
var _insp_stats: Label
var _insp_bar: ProgressBar
var _insp_hist: Button
var _inspected_id: int = -1

var _tooltip: PanelContainer
var _tooltip_lbl: Label
var _toast_box: VBoxContainer

func setup(sim: CitySimulation) -> void:
	_sim = sim
	_build_ui()
	sim.notify.connect(_on_notify)

# ---------------------------------------------------------------------------
# Public API
# ---------------------------------------------------------------------------
func is_pointer_over_ui(pos: Vector2) -> bool:
	for p in _ui_panels:
		if p.is_visible_in_tree() and p.get_global_rect().has_point(pos):
			return true
	return false

func set_lighting_label(text: String) -> void:
	if _btn_light != null:
		_btn_light.tooltip_text = "조명: %s" % text

func set_speed_highlight(mult: float) -> void:
	var vals := [0.0, 1.0, 2.5, 5.0]
	for i in range(_spd_buttons.size()):
		_style_btn(_spd_buttons[i], ACCENT if is_equal_approx(vals[i], mult) else BTN_BG)

func show_tooltip(text: String, at: Vector2) -> void:
	if text.is_empty():
		_tooltip.visible = false
		return
	_tooltip_lbl.text = text
	_tooltip.visible = true
	_tooltip.reset_size()
	var vp := get_viewport().get_visible_rect().size
	var p := at + Vector2(18, 18)
	p.x = minf(p.x, vp.x - _tooltip.size.x - 8)
	p.y = minf(p.y, vp.y - _tooltip.size.y - 8)
	_tooltip.position = p

func hide_tooltip() -> void:
	_tooltip.visible = false

func show_inspector(b: Dictionary) -> void:
	if b.is_empty():
		close_inspector()
		return
	var same := (_insp_mode == "building" and _inspected_id == int(b["id"]))
	_insp_mode = "building"
	_inspected_id = int(b["id"])
	_insp_following = false
	if not same:
		_insp_routes_on = false
	_insp.visible = true
	_refresh_inspector(b)

func show_vehicle_inspector(v: Dictionary, following: bool = false) -> void:
	if v.is_empty():
		close_inspector()
		return
	_insp_mode = "vehicle"
	_inspected_id = int(v["id"])
	_insp_following = following
	_insp_routes_on = false
	_insp.visible = true
	_refresh_vehicle_inspector(v)

func show_road_inspector(seg: Dictionary, routes_info: Dictionary) -> void:
	if seg.is_empty():
		close_inspector()
		return
	_insp_mode = "road"
	_inspected_id = int(seg["id"])
	_insp_following = false
	_insp_routes_on = true
	_insp.visible = true
	_refresh_road_inspector(seg, routes_info)

var _insp_citizen: Dictionary = {}
var _insp_cit_home_bid: int = -1
var _insp_cit_dest_bid: int = -1

func show_citizen_inspector(p: Dictionary, following: bool = false) -> void:
	if p.is_empty():
		close_inspector()
		return
	_insp_mode = "citizen"
	_inspected_id = int(p.get("id", -1))
	_insp_citizen = p
	_insp_following = following
	_insp_routes_on = false
	_insp.visible = true
	_refresh_citizen_inspector(p)

func set_citizen_following(on: bool) -> void:
	_insp_following = on
	if _insp_mode == "citizen" and _insp.visible and not _insp_citizen.is_empty():
		_refresh_citizen_inspector(_insp_citizen)

func set_vehicle_following(on: bool) -> void:
	_insp_following = on
	if _insp_mode == "vehicle" and _insp.visible and _sim != null:
		var v := _sim.find_vehicle(_inspected_id)
		if not v.is_empty():
			_refresh_vehicle_inspector(v)

func close_inspector() -> void:
	var was := _insp != null and _insp.visible
	_insp_mode = ""
	_inspected_id = -1
	_insp_citizen = {}
	_insp_cit_home_bid = -1
	_insp_cit_dest_bid = -1
	_insp_routes_on = false
	_insp_following = false
	if _insp != null:
		_insp.visible = false
	if was:
		inspector_closed.emit()

func select_tool_external(cat: String) -> void:
	_select_category(cat)

func reset_tools() -> void:
	_select_category("")

func inspector_open() -> bool:
	return _insp != null and _insp.visible

func open_menu() -> void:
	if not _menu_panel.visible:
		_toggle_panel(_menu_panel)

func set_ui_size_label(idx: int) -> void:
	for i in range(_ui_size_buttons.size()):
		_style_btn(_ui_size_buttons[i], ACCENT if i == idx else BTN_BG)

func refresh_telemetry(sim: CitySimulation) -> void:
	var s: Dictionary = sim.state
	if _dist_panel != null and _dist_panel.visible:
		_sync_district()
	var hh: int = int(floor(s["time_hours"])) % 24
	var mm: int = int(floor((s["time_hours"] - floor(s["time_hours"])) * 60.0))
	_lbl_city.text = s["city_name"]
	var pk: String = str(s.get("peak_phase", "평시"))
	var pk_tag := (" · " + pk) if pk != "평시" else ""
	var ev_d: Dictionary = s.get("active_event", {})
	var ev_tag := (" · 🎉 " + str(ev_d.get("title", "")).split("·")[0].strip_edges()) if not ev_d.is_empty() else ""
	_lbl_date.text = "%s · %s · %02d:%02d%s%s" % [sim.date_string(), sim.season_name(), hh, mm, pk_tag, ev_tag]
	var pm: float = s["pm25"]
	var g := CitySimulation.pm_grade(pm)
	var wx := ""
	if s["flood_phase"] != "": wx = " · 홍수 +%.1fm" % float(s["flood_level"])
	elif float(s["rain"]) > 0.2: wx = " · 비"
	elif float(s["snow"]) > 0.3: wx = " · 눈"
	_lbl_env.text = "초미세먼지 %d %s%s" % [int(pm), g, wx]
	_lbl_env.add_theme_color_override("font_color", {"좋음": Color(0.45, 0.75, 1.0), "보통": Color(0.45, 0.92, 0.55), "나쁨": Color(1.0, 0.70, 0.30), "매우나쁨": Color(1.0, 0.40, 0.40)}[g])
	if _stats_panel.visible:
		_refresh_stats(sim)
	refresh_scenario(sim)
	if _policy_panel.visible:
		_refresh_policies()
	_lbl_pop.text = _fmt_num(s["population"])
	_lbl_money.text = "₩" + _fmt_num(s["treasury"])
	var net: int = s["daily_net"]
	_lbl_income.text = "%s₩%s/일" % ["+" if net >= 0 else "", _fmt_num(net)]
	_lbl_income.add_theme_color_override("font_color", Color(0.45, 0.92, 0.55) if net >= 0 else Color(1.0, 0.45, 0.42))
	_lbl_happy.text = "%d%%" % int(s["happiness"] * 100.0)
	for k in ["r", "c", "i", "o"]:
		var f: ColorRect = _rci_fills[k]
		var v: float = s["demand_" + k]
		f.custom_minimum_size.y = clampf(v * 40.0, 2.0, 40.0)
		f.size.y = f.custom_minimum_size.y
		f.position.y = 40.0 - f.size.y

	if not sim.news.is_empty():
		var n: Dictionary = sim.news[0]
		_news_btn.text = "  " + n["text"]
		_news_pos = n["pos"]
		_news_bid = n["bid"]

	if _econ_panel.visible:
		_refresh_econ(s)
	if _ms_panel.visible:
		_refresh_milestones()
	if _active_cat != "":
		_refresh_item_locks()
	if _transit_panel != null and _transit_panel.visible:
		_refresh_transit_panel(false)
	if _inspected_id > 0 and _insp.visible:
		if _insp_mode == "building":
			var b := sim.get_building(_inspected_id)
			if b.is_empty():
				close_inspector()
			else:
				_refresh_inspector(b)
		elif _insp_mode == "vehicle":
			var v := sim.find_vehicle(_inspected_id)
			if v.is_empty():
				close_inspector()
			else:
				_refresh_vehicle_inspector(v)
		elif _insp_mode == "citizen":
			if _insp_citizen.is_empty():
				close_inspector()
			else:
				_refresh_citizen_inspector(_insp_citizen)
		elif _insp_mode == "road":
			if not sim.roads.segments.has(_inspected_id):
				close_inspector()
			else:
				_refresh_road_inspector(sim.roads.segments[_inspected_id], sim.routes_for_segment(_inspected_id))

# ---------------------------------------------------------------------------
# UI construction helpers
# ---------------------------------------------------------------------------
func _panel(bg: Color = PANEL_BG, radius: int = 12, margin: int = 10) -> PanelContainer:
	var p := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = Color(0.45, 0.75, 0.95, 0.22)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(radius)
	sb.set_content_margin_all(margin)
	sb.shadow_color = Color(0, 0, 0, 0.35)
	sb.shadow_size = 6
	p.add_theme_stylebox_override("panel", sb)
	p.mouse_filter = Control.MOUSE_FILTER_STOP
	return p

func _style_btn(b: Button, bg: Color, radius: int = 8) -> void:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = Color(0.6, 0.85, 1.0, 0.22)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(radius)
	sb.set_content_margin_all(4)
	var hsb: StyleBoxFlat = sb.duplicate()
	hsb.bg_color = bg.lightened(0.16)
	hsb.border_color = Color(0.6, 0.9, 1.0, 0.6)
	var dsb: StyleBoxFlat = sb.duplicate()
	dsb.bg_color = bg.darkened(0.3)
	b.add_theme_stylebox_override("normal", sb)
	b.add_theme_stylebox_override("hover", hsb)
	b.add_theme_stylebox_override("pressed", hsb)
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	b.add_theme_stylebox_override("disabled", dsb)
	b.add_theme_color_override("font_color", Color.WHITE)
	b.add_theme_color_override("font_hover_color", Color.WHITE)

func _icon_btn(icon: String, sz: Vector2, tip: String, bg: Color = BTN_BG, icon_col: Color = Color(0.92, 0.96, 1.0)) -> Button:
	var b := Button.new()
	b.button_down.connect(func(): ui_clicked.emit())
	b.custom_minimum_size = sz
	b.tooltip_text = tip
	b.focus_mode = Control.FOCUS_NONE
	_style_btn(b, bg)
	var ic := UiIcons.new()
	ic.set_icon(icon, icon_col)
	ic.set_anchors_preset(Control.PRESET_FULL_RECT)
	ic.offset_left = sz.x * 0.2; ic.offset_right = -sz.x * 0.2
	ic.offset_top = sz.y * 0.2; ic.offset_bottom = -sz.y * 0.2
	b.add_child(ic)
	return b

func _label(text: String, size_px: int = 13, col: Color = Color.WHITE) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size_px)
	l.add_theme_color_override("font_color", col)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l

# Extra full-height panels owned by other systems (e.g. the AI chat) join the HUD theme and pointer test
func add_side_panel(p: Control) -> void:
	_root.add_child(p)
	_ui_panels.append(p)

func _reg(p: Control) -> Control:
	_ui_panels.append(p)
	return p

func _build_touch_bar() -> void:
	_touch_ui = OS.has_feature("mobile") or DisplayServer.is_touchscreen_available() or "--mobile" in OS.get_cmdline_user_args()
	_touch_bar = VBoxContainer.new()
	_touch_bar.set_anchors_preset(Control.PRESET_CENTER_RIGHT)
	_touch_bar.offset_left = -70; _touch_bar.offset_right = -12; _touch_bar.offset_top = -120; _touch_bar.offset_bottom = 60
	_touch_bar.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_touch_bar.grow_vertical = Control.GROW_DIRECTION_BOTH
	_touch_bar.add_theme_constant_override("separation", 8)
	_touch_bar.alignment = BoxContainer.ALIGNMENT_CENTER
	_touch_bar.visible = false
	_root.add_child(_reg(_touch_bar))

	_touch_confirm = _icon_btn("check", Vector2(54, 54), "배치·노선 확정", Color(0.12, 0.56, 0.30, 0.96))
	_touch_confirm.focus_mode = Control.FOCUS_NONE
	_touch_confirm.pressed.connect(func(): confirm_requested.emit())
	_style_btn(_touch_confirm, Color(0.12, 0.56, 0.30, 0.96), 27)
	_touch_confirm.visible = false
	_touch_bar.add_child(_touch_confirm)

	_touch_pan = _icon_btn("pan", Vector2(54, 54), "카메라 이동 / 작업 전환", Color(0.18, 0.24, 0.32, 0.95))
	_touch_pan.focus_mode = Control.FOCUS_NONE
	_touch_pan.pressed.connect(func():
		set_touch_pan_mode(not _touch_pan_mode)
		touch_pan_toggled.emit(_touch_pan_mode)
	)
	_style_btn(_touch_pan, Color(0.18, 0.24, 0.32, 0.95), 27)
	_touch_bar.add_child(_touch_pan)

	_touch_rotate = _icon_btn("rotate", Vector2(54, 54), "회전 (45°)", Color(0.14, 0.30, 0.46, 0.95))
	_touch_rotate.focus_mode = Control.FOCUS_NONE
	_touch_rotate.pressed.connect(func(): rotate_requested.emit())
	_style_btn(_touch_rotate, Color(0.14, 0.30, 0.46, 0.95), 27)
	_touch_bar.add_child(_touch_rotate)

	_touch_elev = _icon_btn("ground", Vector2(54, 54), "도로 높이 전환 (지상·고가·터널)", Color(0.24, 0.30, 0.42, 0.95))
	_touch_elev.focus_mode = Control.FOCUS_NONE
	_touch_elev.pressed.connect(func(): touch_elev_cycled.emit())
	_style_btn(_touch_elev, Color(0.24, 0.30, 0.42, 0.95), 27)
	_touch_elev.visible = false
	_touch_bar.add_child(_touch_elev)

	_touch_sample_h = _icon_btn("sample_h", Vector2(54, 54), "평탄화 기준 고도 선택", Color(0.45, 0.36, 0.14, 0.95))
	_touch_sample_h.focus_mode = Control.FOCUS_NONE
	_touch_sample_h.pressed.connect(func(): touch_sample_h_requested.emit())
	_style_btn(_touch_sample_h, Color(0.45, 0.36, 0.14, 0.95), 27)
	_touch_sample_h.visible = false
	_touch_bar.add_child(_touch_sample_h)

	_touch_cancel = _icon_btn("close", Vector2(54, 54), "취소 · 도구 닫기", Color(0.26, 0.22, 0.26, 0.96))
	_touch_cancel.focus_mode = Control.FOCUS_NONE
	_touch_cancel.pressed.connect(func(): cancel_requested.emit())
	_style_btn(_touch_cancel, Color(0.26, 0.22, 0.26, 0.96), 27)
	_touch_bar.add_child(_touch_cancel)

	tool_selected.connect(func(mode: String, sub_id: String):
		_cur_tool = mode
		_cur_sub = sub_id
		set_touch_pan_mode(false)
		_sync_touch_bar()
	)

func set_touch_pan_mode(on: bool) -> void:
	_touch_pan_mode = on
	if _touch_pan != null:
		_style_btn(_touch_pan, ACCENT if on else Color(0.18, 0.24, 0.32, 0.95), 27)
		_touch_pan.tooltip_text = "작업 모드로 복귀 (현재: 카메라 이동)" if on else "카메라 이동 모드로 전환"

func set_touch_context(can_confirm: bool, confirm_tip: String = "배치 확정", sample_armed: bool = false) -> void:
	if _touch_bar == null:
		return
	_touch_confirm.visible = _touch_ui and _cur_tool != "inspect" and can_confirm
	_touch_confirm.tooltip_text = confirm_tip
	if _touch_sample_h != null:
		_touch_sample_h.visible = _touch_ui and _cur_tool == "terraform" and _cur_sub == "flatten"
		_style_btn(_touch_sample_h, ACCENT if sample_armed else Color(0.45, 0.36, 0.14, 0.95), 27)

func _sync_touch_bar() -> void:
	if _touch_bar == null:
		return
	_touch_bar.visible = _touch_ui and _cur_tool != "inspect"
	_touch_rotate.visible = _cur_tool in ["build", "complex", "prefab", "relocate", "newtown"]
	_touch_elev.visible = _cur_tool == "road"
	_touch_sample_h.visible = _cur_tool == "terraform" and _cur_sub == "flatten"
	if _cur_tool == "inspect":
		_touch_confirm.visible = false
	_sync_touch_elev_icon()

func _sync_touch_elev_icon() -> void:
	if _touch_elev == null or _touch_elev.get_child_count() == 0:
		return
	var ic := _touch_elev.get_child(0) as UiIcons
	if ic == null:
		return
	var icon_name := "ground" if _elev == 0 else ("elevated" if _elev > 0 else "tunnel")
	var col := Color(0.92, 0.96, 1.0) if _elev == 0 else (Color(0.55, 0.92, 1.0) if _elev > 0 else Color(1.0, 0.78, 0.40))
	ic.set_icon(icon_name, col)

# ---------------------------------------------------------------------------
# Small screens: panels laid out for 1280x720 are shrunk (Control.scale) until they fit the visible area.
# The pivot follows the edge a panel is attached to, so docked panels stay docked. Runs every frame but only
# touches visible panels, and does nothing while everything already fits (the usual desktop case).
# ---------------------------------------------------------------------------
const FIT_MARGIN := 4.0

func _process(_delta: float) -> void:
	if _root == null:
		return
	var vp := _root.get_viewport_rect().size
	if _news_cc != null and (vp.x != _news_vp_w or Engine.get_process_frames() % 60 == 0):
		_news_vp_w = vp.x
		_fit_news(vp)
	for p in _ui_panels:
		if is_instance_valid(p) and p.visible:
			_fit_panel(p, vp)

# The news ticker sits between the top-left and top-right button rows; on narrow screens it is centred in the
# gap between them and shortened instead of sliding under the buttons
func _fit_news(vp: Vector2) -> void:
	var left_end := _top_left.position.x + _top_left.get_combined_minimum_size().x + 8.0
	var right_w := _top_right.get_combined_minimum_size().x + 14.0 + 8.0
	var gap := vp.x - left_end - right_w
	var full_w := 44.0 + 500.0
	if vp.x * 0.5 - full_w * 0.5 >= left_end and vp.x * 0.5 + full_w * 0.5 <= vp.x - right_w:
		_news_cc.offset_left = 0.0
		_news_cc.offset_right = 0.0
		_news_btn.custom_minimum_size.x = 500.0
	else:
		_news_cc.offset_left = left_end
		_news_cc.offset_right = -right_w
		_news_btn.custom_minimum_size.x = clampf(gap - 44.0, 0.0, 500.0)
	_news_btn.visible = _news_btn.custom_minimum_size.x >= 90.0

func _fit_panel(p: Control, vp: Vector2) -> void:
	var sz := p.size
	if sz.x < 1.0 or sz.y < 1.0:
		return
	var par := p.get_parent() as Control
	var r := Rect2((par.global_position if par != null else Vector2.ZERO) + p.position, sz)
	var avail := Vector2.ZERO
	var piv := Vector2.ZERO
	for ax in 2:
		var lo: float = r.position[ax]
		var hi: float = r.end[ax]
		var full: float = vp[ax]
		var ctr := (lo + hi) * 0.5
		if absf(ctr - full * 0.5) < full * 0.08 and (lo < FIT_MARGIN or hi > full - FIT_MARGIN or sz[ax] > full * 0.5):
			piv[ax] = sz[ax] * 0.5
			avail[ax] = 2.0 * minf(ctr - FIT_MARGIN, full - FIT_MARGIN - ctr)
		elif lo < full * 0.25 or hi < full * 0.75:
			piv[ax] = 0.0
			avail[ax] = full - FIT_MARGIN - lo
		else:
			piv[ax] = sz[ax]
			avail[ax] = hi - FIT_MARGIN
	var k := minf(1.0, minf(avail.x / sz.x, avail.y / sz.y))
	k = maxf(k, 0.45)
	if not is_equal_approx(p.scale.x, k) or p.pivot_offset != piv:
		p.pivot_offset = piv
		p.scale = Vector2(k, k)

# ---------------------------------------------------------------------------
# Build
# ---------------------------------------------------------------------------
func _build_ui() -> void:
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var theme := Theme.new()
	var font := SystemFont.new()
	font.font_names = PackedStringArray(["Malgun Gothic", "Noto Sans CJK KR", "Noto Sans KR", "SamsungOne", "NanumGothic", "Apple SD Gothic Neo", "Segoe UI", "Roboto", "sans-serif", "DejaVu Sans"])
	theme.default_font = font
	theme.default_font_size = 13
	var tip_sb := StyleBoxFlat.new()
	tip_sb.bg_color = Color(0.05, 0.08, 0.12, 0.96)
	tip_sb.set_corner_radius_all(6)
	tip_sb.set_content_margin_all(6)
	theme.set_stylebox("panel", "TooltipPanel", tip_sb)
	_root.theme = theme
	add_child(_root)

	_touch_ui = OS.has_feature("mobile") or DisplayServer.is_touchscreen_available() or "--mobile" in OS.get_cmdline_user_args()
	_build_top_left()
	_build_news()
	_build_top_right()
	_build_dock()
	_build_tray()
	_build_infoview_panel()
	_build_econ_panel()
	_build_milestone_panel()
	_build_stats_panel()
	_build_policy_panel()
	_build_transit_panel()
	_build_milestone_popup()
	_build_district_panel()
	_build_scenario_panels()
	_build_tutorial_panel()
	_build_menu_panel()
	_build_backup_modal()
	_build_sim_panel()
	_build_inspector()
	_build_touch_bar()

	_tooltip = _panel(Color(0.04, 0.07, 0.11, 0.95), 6, 7)
	_tooltip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tooltip_lbl = _label("", 13)
	_tooltip.add_child(_tooltip_lbl)
	_tooltip.visible = false
	_root.add_child(_tooltip)

	_toast_box = VBoxContainer.new()
	_toast_box.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_toast_box.offset_left = -380; _toast_box.offset_right = -14; _toast_box.offset_top = 64
	_toast_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toast_box.alignment = BoxContainer.ALIGNMENT_BEGIN
	_root.add_child(_toast_box)

func _build_top_left() -> void:
	var hb := HBoxContainer.new()
	_top_left = hb
	hb.position = Vector2(14, 12)
	hb.add_theme_constant_override("separation", 8)
	hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(hb)
	var b_iv := _icon_btn("eye", Vector2(44, 44), "정보 뷰 (I)", Color(0.06, 0.40, 0.62))
	b_iv.pressed.connect(func(): _toggle_panel(_iv_panel))
	hb.add_child(_reg(b_iv))
	var b_econ := _icon_btn("money", Vector2(44, 44), "예산 · 세금 (F1)")
	b_econ.pressed.connect(func(): _toggle_panel(_econ_panel))
	hb.add_child(_reg(b_econ))
	var b_ms := _icon_btn("milestone", Vector2(44, 44), "도시 등급 (F2)")
	b_ms.pressed.connect(func(): _toggle_panel(_ms_panel))
	hb.add_child(_reg(b_ms))
	var b_st := _icon_btn("chart", Vector2(44, 44), "도시 통계: 인구 구조·집값·환경 (F3)")
	b_st.pressed.connect(func(): _toggle_panel(_stats_panel))
	hb.add_child(_reg(b_st))
	var b_po := _icon_btn("policy", Vector2(44, 44), "정책 (P)")
	b_po.pressed.connect(func(): _toggle_panel(_policy_panel))
	hb.add_child(_reg(b_po))
	var b_tr := _icon_btn("bus", Vector2(44, 44), "대중교통 노선 관리 (F4)")
	b_tr.pressed.connect(func(): _toggle_panel(_transit_panel))
	hb.add_child(_reg(b_tr))
	_btn_map = _icon_btn("map", Vector2(44, 44), "지도 · 토지 매입 (M)")
	_btn_map.pressed.connect(func(): map_mode_toggled.emit())
	hb.add_child(_reg(_btn_map))
	var b_ai := _icon_btn("chat", Vector2(44, 44), "AI 도시계획 비서 · EXAONE·Claude·GPT·Gemini (T)", Color(0.32, 0.20, 0.55))
	b_ai.pressed.connect(func(): ai_chat_toggled.emit())
	hb.add_child(_reg(b_ai))
	var b_sim := _icon_btn("level", Vector2(44, 44), "도시 시뮬레이터 · What-If · 교통OD · 등시선 · 스트레스 테스트 (F6)", Color(0.08, 0.46, 0.56))
	b_sim.pressed.connect(func(): _toggle_panel(_sim_panel))
	hb.add_child(_reg(b_sim))
	_btn_undo = _icon_btn("undo", Vector2(44, 44), "실행 취소 (Ctrl+Z)", Color(0.30, 0.34, 0.40))
	_btn_undo.focus_mode = Control.FOCUS_NONE
	_btn_undo.pressed.connect(func(): undo_requested.emit())
	hb.add_child(_reg(_btn_undo))
	set_undo_available(false)

func set_undo_available(on: bool, label: String = "") -> void:
	if _btn_undo == null:
		return
	_btn_undo.disabled = not on
	_btn_undo.modulate = Color(1, 1, 1, 1.0 if on else 0.45)
	_btn_undo.tooltip_text = ("실행 취소: %s (Ctrl+Z)" % label) if on and label != "" else "실행 취소 (Ctrl+Z)"

func _build_news() -> void:
	var cc := CenterContainer.new()
	_news_cc = cc
	cc.set_anchors_preset(Control.PRESET_TOP_WIDE)
	cc.offset_top = 12; cc.offset_bottom = 56
	cc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(cc)
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 0)
	hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cc.add_child(hb)
	var bird := _icon_btn("info", Vector2(44, 44), "시민 소식 피드", Color(0.10, 0.52, 0.80))
	bird.pressed.connect(func(): event_clicked.emit(_news_pos, _news_bid))
	hb.add_child(_reg(bird))
	_news_btn = Button.new()
	_news_btn.custom_minimum_size = Vector2(500, 44)
	_news_btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_news_btn.clip_text = true
	_news_btn.focus_mode = Control.FOCUS_NONE
	_news_btn.tooltip_text = "클릭하면 해당 위치로 카메라 이동"
	_style_btn(_news_btn, Color(0.97, 0.98, 1.0, 0.94), 10)
	_news_btn.add_theme_color_override("font_color", Color(0.10, 0.14, 0.22))
	_news_btn.add_theme_color_override("font_hover_color", Color(0.05, 0.30, 0.55))
	_news_btn.pressed.connect(func(): event_clicked.emit(_news_pos, _news_bid))
	hb.add_child(_reg(_news_btn))

func _build_top_right() -> void:
	var hb := HBoxContainer.new()
	_top_right = hb
	hb.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	hb.offset_left = -170; hb.offset_right = -14; hb.offset_top = 12
	hb.alignment = BoxContainer.ALIGNMENT_END
	hb.add_theme_constant_override("separation", 8)
	hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(hb)
	_btn_light = _icon_btn("sun", Vector2(44, 44), "조명: 주간 (L)")
	_btn_light.pressed.connect(func(): lighting_cycled.emit())
	hb.add_child(_reg(_btn_light))
	var b_view := _icon_btn("view", Vector2(44, 44), "광역 뷰 / 도심 뷰 (V)")
	b_view.pressed.connect(func():
		var sat: bool = not b_view.get_meta("sat", false)
		b_view.set_meta("sat", sat)
		view_preset_requested.emit("satellite" if sat else "downtown")
	)
	hb.add_child(_reg(b_view))
	var b_menu := _icon_btn("menu", Vector2(44, 44), "메뉴")
	b_menu.pressed.connect(func(): _toggle_panel(_menu_panel))
	hb.add_child(_reg(b_menu))

func _build_dock() -> void:
	var dock := _panel(Color(0.06, 0.09, 0.14, 0.95), 14, 8)
	dock.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	dock.offset_left = 10; dock.offset_right = -10; dock.offset_top = -92; dock.offset_bottom = -10
	dock.grow_vertical = Control.GROW_DIRECTION_BEGIN   # taller content (fonts, DPI) pushes it up, not off-screen
	_root.add_child(_reg(dock))
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 10)
	dock.add_child(hb)

	# City info block
	var info := VBoxContainer.new()
	info.add_theme_constant_override("separation", 2)
	info.custom_minimum_size.x = 170
	hb.add_child(info)
	_lbl_city = _label("한빛시", 15)
	info.add_child(_lbl_city)
	_lbl_date = _label("1일차 · 09:00", 12, TEXT_DIM)
	info.add_child(_lbl_date)
	var spd := HBoxContainer.new()
	spd.add_theme_constant_override("separation", 4)
	info.add_child(spd)
	var spd_items := [["pause", 0.0, "일시정지 (Space)"], ["play", 1.0, "보통 (1)"], ["fast", 2.5, "빠르게 (2)"], ["faster", 5.0, "매우 빠르게 (3)"]]
	for it in spd_items:
		var b := _icon_btn(it[0], Vector2(34, 26), it[2], ACCENT if it[1] == 1.0 else BTN_BG)
		var mult: float = it[1]
		b.pressed.connect(func(): speed_changed.emit(mult))
		_spd_buttons.append(b)
		spd.add_child(b)

	hb.add_child(_vsep())

	# KPIs
	var kpi := GridContainer.new()
	kpi.columns = 2
	kpi.add_theme_constant_override("h_separation", 6)
	kpi.add_theme_constant_override("v_separation", 1)
	kpi.custom_minimum_size.x = 170
	hb.add_child(kpi)
	_lbl_pop = _kpi_row(kpi, "res", Color(0.45, 0.85, 1.0), "인구")
	_lbl_money = _kpi_row(kpi, "money", Color(1.0, 0.84, 0.30), "자금")
	_lbl_income = _label("+₩0/일", 12, Color(0.45, 0.92, 0.55))
	kpi.add_child(Control.new())
	kpi.add_child(_lbl_income)
	_lbl_happy = _kpi_row(kpi, "happy", Color(0.55, 0.95, 0.55), "행복도")
	_lbl_env = _label("", 11, TEXT_DIM)
	_lbl_env.tooltip_text = "초미세먼지(PM2.5, ㎍/㎥): 좋음 ≤15 · 보통 ≤35 · 나쁨 ≤75 · 매우나쁨"
	_lbl_env.mouse_filter = Control.MOUSE_FILTER_PASS
	info.add_child(_lbl_env)

	# RCI demand
	var rci := HBoxContainer.new()
	rci.add_theme_constant_override("separation", 4)
	rci.tooltip_text = "용도별 수요 (주거 · 상업 · 공업 · 업무)"
	rci.mouse_filter = Control.MOUSE_FILTER_PASS
	hb.add_child(rci)
	for it in [["r", "주", Color(0.30, 0.86, 0.36)], ["c", "상", Color(0.30, 0.56, 1.0)], ["i", "공", Color(0.98, 0.74, 0.16)], ["o", "업", Color(0.30, 0.86, 0.92)]]:
		var col := VBoxContainer.new()
		col.add_theme_constant_override("separation", 2)
		col.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var bg := ColorRect.new()
		bg.color = Color(0.03, 0.05, 0.08)
		bg.custom_minimum_size = Vector2(14, 40)
		bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var fill := ColorRect.new()
		fill.color = it[2]
		fill.size = Vector2(14, 20)
		fill.position = Vector2(0, 20)
		fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bg.add_child(fill)
		_rci_fills[it[0]] = fill
		col.add_child(bg)
		var l := _label(it[1], 11, it[2])
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		col.add_child(l)
		rci.add_child(col)

	hb.add_child(_vsep())

	# Category toolbar
	var spacer := Control.new(); spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL; spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hb.add_child(spacer)
	var cats := HBoxContainer.new()
	cats.add_theme_constant_override("separation", 3)
	hb.add_child(cats)
	for c in CATEGORIES:
		var b := _cat_button(c[2], c[1])
		var key: String = c[0]
		b.pressed.connect(func(): _select_category("" if _active_cat == key else key))
		_cat_buttons[key] = b
		cats.add_child(b)
	var spacer2 := Control.new(); spacer2.size_flags_horizontal = Control.SIZE_EXPAND_FILL; spacer2.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hb.add_child(spacer2)

	_btn_bulldoze = _cat_button("bulldoze", "철거")
	_style_btn(_btn_bulldoze, Color(0.42, 0.12, 0.14))
	_btn_bulldoze.tooltip_text = "철거 도구 (B) — 건물·도로 클릭/드래그"
	_btn_bulldoze.pressed.connect(func(): _select_category("" if _active_cat == "bulldoze" else "bulldoze"))
	hb.add_child(_btn_bulldoze)

func _vsep() -> Control:
	var s := ColorRect.new()
	s.color = Color(0.5, 0.7, 0.9, 0.18)
	s.custom_minimum_size = Vector2(1, 60)
	s.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return s

func _kpi_row(grid: GridContainer, icon: String, col: Color, tip: String) -> Label:
	var ic := UiIcons.new()
	ic.custom_minimum_size = Vector2(16, 16)
	ic.set_icon(icon, col)
	ic.tooltip_text = tip
	grid.add_child(ic)
	var l := _label("0", 14, col)
	grid.add_child(l)
	return l

func _cat_button(icon: String, text: String) -> Button:
	var b := Button.new()
	b.custom_minimum_size = Vector2(54, 72)
	b.focus_mode = Control.FOCUS_NONE
	b.tooltip_text = text
	_style_btn(b, BTN_BG, 10)
	var vb := VBoxContainer.new()
	vb.set_anchors_preset(Control.PRESET_FULL_RECT)
	vb.alignment = BoxContainer.ALIGNMENT_CENTER
	vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_theme_constant_override("separation", 2)
	b.add_child(vb)
	var ic := UiIcons.new()
	ic.custom_minimum_size = Vector2(30, 30)
	ic.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	ic.set_icon(icon)
	vb.add_child(ic)
	var l := _label(text, 10, Color(0.86, 0.92, 1.0))
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(l)
	return b

func _build_tray() -> void:
	var cc := CenterContainer.new()
	cc.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	cc.offset_top = -246; cc.offset_bottom = -112
	cc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(cc)
	_tray = _panel(PANEL_BG, 12, 8)
	_tray.visible = false
	cc.add_child(_reg(_tray))
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 6)
	_tray.add_child(vb)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 6)
	vb.add_child(head)
	_tray_title = _label("", 14, Color(0.70, 0.88, 1.0))
	_tray_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(_tray_title)
	_tray_opts = HBoxContainer.new()
	_tray_opts.add_theme_constant_override("separation", 4)
	head.add_child(_tray_opts)
	_tray_items = HBoxContainer.new()
	_tray_items.add_theme_constant_override("separation", 6)
	vb.add_child(_tray_items)

func _item_card(key: String, icon: String, name_s: String, cost_s: String, tip: String, icon_col: Color = Color(0.92, 0.96, 1.0)) -> Button:
	var b := Button.new()
	b.button_down.connect(func(): ui_clicked.emit())
	b.custom_minimum_size = Vector2(88, 92) if _compact else Vector2(104, 92)
	b.focus_mode = Control.FOCUS_NONE
	b.tooltip_text = tip
	_style_btn(b, Color(0.12, 0.17, 0.25), 10)
	var vb := VBoxContainer.new()
	vb.set_anchors_preset(Control.PRESET_FULL_RECT)
	vb.alignment = BoxContainer.ALIGNMENT_CENTER
	vb.add_theme_constant_override("separation", 1)
	vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(vb)
	var ic := UiIcons.new()
	ic.custom_minimum_size = Vector2(34, 34)
	ic.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	ic.set_icon(icon, icon_col)
	vb.add_child(ic)
	var l := _label(name_s, 12)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(l)
	var c := _label(cost_s, 11, Color(1.0, 0.84, 0.35))
	c.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	c.name = "Cost"
	vb.add_child(c)
	b.set_meta("cost_lbl", c)
	b.set_meta("cost_text", cost_s)
	_item_buttons[key] = b
	return b

func _opt_button(key: String, icon: String, tip: String, active: bool) -> Button:
	var b := _icon_btn(icon, Vector2(34, 30), tip, ACCENT if active else BTN_BG)
	_opt_buttons[key] = b
	_tray_opts.add_child(b)
	return b

func _select_category(cat: String) -> void:
	_active_cat = cat
	for k in _cat_buttons.keys():
		_style_btn(_cat_buttons[k], ACCENT if k == cat else BTN_BG, 10)
	_style_btn(_btn_bulldoze, Color(0.85, 0.22, 0.20) if cat == "bulldoze" else Color(0.42, 0.12, 0.14), 10)
	for c in _tray_items.get_children():
		c.queue_free()
	for c in _tray_opts.get_children():
		c.queue_free()
	_item_buttons.clear()
	_opt_buttons.clear()
	if cat == "" or cat == "bulldoze":
		_tray.visible = false
		tool_selected.emit("bulldoze" if cat == "bulldoze" else "inspect", "")
		return
	_tray.visible = true
	_compact = cat == "zoning"
	match cat:
		"roads":
			var t_road := _tab_btn("일반 도로", _roads_tab == 0)
			t_road.pressed.connect(func(): _roads_tab = 0; _select_category("roads"))
			_tray_opts.add_child(t_road)
			var t_int := _tab_btn("교차로·도구", _roads_tab == 1)
			t_int.pressed.connect(func(): _roads_tab = 1; _select_category("roads"))
			_tray_opts.add_child(t_int)
			if _roads_tab == 0:
				_tray_title.text = "도로 — 탭으로 시작·끝 지정 · 우측 버튼: 이동/높이/확정" if _touch_ui else "도로 — 클릭으로 시작·끝 지정 (90°/평행 자동 정렬 · 격자 블록 · Shift 자유각)"
				_add_road_card("two_lane", RoadNetwork.RoadType.TWO_LANE, "왕복 2차선")
				_add_road_card("four_lane", RoadNetwork.RoadType.FOUR_LANE, "왕복 4차선")
				_add_road_card("expressway", RoadNetwork.RoadType.EXPRESSWAY, "도시고속도로")
				_add_road_card("highway", RoadNetwork.RoadType.SIX_LANE_HIGHWAY, "고속도로")
				_add_road_card("ramp", RoadNetwork.RoadType.RAMP, "1차선 램프")
				_add_road_card("bus_lane", RoadNetwork.RoadType.BUS_LANE, "버스전용도로")
				_add_road_card("pedestrian", RoadNetwork.RoadType.PEDESTRIAN, "보행자 도로")
				var bs := _opt_button("straight", "straight", "직선 도로", not _curved and not _grid_road)
				bs.pressed.connect(func(): _curved = false; _grid_road = false; _refresh_opts(); road_grid_changed.emit(false); road_curve_changed.emit(false))
				var bc := _opt_button("curve", "curve", "곡선 도로 (시작 → 곡률점 → 끝)", _curved and not _grid_road)
				bc.pressed.connect(func(): _curved = true; _grid_road = false; _refresh_opts(); road_grid_changed.emit(false); road_curve_changed.emit(true))
				var bg := _opt_button("grid", "grid", "격자 블록 도로 (2점 드래그·클릭으로 1~5칸 블록 일괄 건설)", _grid_road)
				bg.pressed.connect(func(): _curved = false; _grid_road = true; _refresh_opts(); road_curve_changed.emit(false); road_grid_changed.emit(true))
				var eg := _opt_button("elev_0", "ground", "지상 도로", _elev == 0)
				eg.pressed.connect(func(): set_elev(0); road_elev_changed.emit(0))
				var ee := _opt_button("elev_1", "elevated", "고가도로 (Page Up) · 건설비 ×%.1f" % RoadNetwork.ELEV_COST_MUL[1], _elev == 1)
				ee.pressed.connect(func(): set_elev(1); road_elev_changed.emit(1))
				var et := _opt_button("elev_-1", "tunnel", "터널 (Page Down) · 건설비 ×%.1f · 산을 관통" % RoadNetwork.ELEV_COST_MUL[-1], _elev == -1)
				et.pressed.connect(func(): set_elev(-1); road_elev_changed.emit(-1))
				_pick_item(_last_road)
				tool_selected.emit("road", _last_road)
			else:
				_tray_title.text = "교차로 프리팹 · 도로 도구 — 위치 확인 후 ✓ 버튼으로 확정 · 우측 회전 버튼" if _touch_ui else "교차로 프리팹 · 도로 도구 — R 키로 프리팹 회전"
				_add_prefab_card("roundabout_s", "소형 회전교차로")
				_add_prefab_card("roundabout_l", "대형 회전교차로")
				_add_prefab_card("diamond_ic", "다이아몬드 IC")
				var up := _item_card("upgrade", "upgrade", "도로 확장", "차액의 60%", "기존 도로를 클릭해 선택한 도로 등급으로 교체")
				up.pressed.connect(func(): _pick_item("upgrade"); tool_selected.emit("upgrade", _last_road))
				_tray_items.add_child(up)
				var ow := _item_card("oneway", "traffic", "일방통행", "₩%d" % CitySimulation.ONEWAY_COST, "도로를 클릭할 때마다 양방향 → 일방통행(정방향) → 일방통행(역방향) → 양방향\n일방통행은 교통 용량 +35%%, 대신 돌아가는 길이 생깁니다")
				ow.pressed.connect(func(): _pick_item("oneway"); tool_selected.emit("oneway", ""))
				_tray_items.add_child(ow)
				var sg := _item_card("signal", "signal", "교차로 신호", "무료", "3갈래 이상 교차로를 클릭할 때마다 자동 → 신호등 → 비신호(양보) → 자동\n신호등: 교대로 정지·출발 · 비신호: 좁은 도로 쪽 차량이 감속·양보")
				sg.pressed.connect(func(): _pick_item("signal"); tool_selected.emit("signal", ""))
				_tray_items.add_child(sg)
				_pick_item("roundabout_s")
				tool_selected.emit("prefab", "roundabout_s")
		"zoning":
			_tray_title.text = "용도지역 — 한 손가락 드래그로 지정 (사각형·채우기·브러시) · 우측 버튼으로 카메라 이동" if _touch_ui else "용도지역 — 드래그로 영역 지정 (사각형·채우기·브러시 · 우클릭: 해제) · 아파트 단지는 도로에 붙여 배치"
			for z in ZoneGrid.ZONE_ORDER:
				var info: Dictionary = ZoneGrid.ZONE_INFO[z]
				var icon: String = ZONE_ICONS.get(z, "res")
				var key := "zone_%d" % z
				var card := _item_card(key, icon, info["short"], "용적률 %d%%" % info["far"],
					"%s\n%s\n용적률 %d%% · 건폐율 %d%%\n역세권(지하철역 500m)에서는 용적률 최대 +30%%" % [info["name"], info["desc"], info["far"], info["bcr"]], info["color"])
				card.set_meta("zone", z)
				var zz: int = z
				card.pressed.connect(func(): _pick_item(key); tool_selected.emit("zone", str(zz)))
				_tray_items.add_child(card)
			var dz := _item_card("zone_0", "dezone", "해제", "무료", "용도지역 지정 해제")
			dz.pressed.connect(func(): _pick_item("zone_0"); tool_selected.emit("zone", "0"))
			_tray_items.add_child(dz)
			for sz in ["S", "M", "L"]:
				var cs: Dictionary = CitySimulation.COMPLEX_SIZES[sz]
				var ck: String = "complex_" + sz
				var hh := int(CitySimulation.BUILDING_SPECS["apt_complex"]["res"] * float(cs["mul"]) / 2.5)
				var cc := _item_card(ck, "complex", "단지 " + {"S": "소", "M": "중", "L": "대"}[sz], "약 %d세대" % hh,
					"아파트 %s (%dm × %dm)\n주거 수요가 높으면 건설사가 착공 → 준공 시 취득세 세입\n도로(2·4차선)에 접해야 합니다 · R: 회전" % [cs["name"], int(cs["w"]), int(cs["d"])], Color(0.95, 0.62, 0.10))
				cc.set_meta("zone", ZoneGrid.Zone.RES_HIGH)
				var szz: String = sz
				cc.pressed.connect(func(): _pick_item(ck); tool_selected.emit("complex", szz))
				_tray_items.add_child(cc)
			var bm := _opt_button("marquee", "marquee", "사각형 드래그 영역 지정", _brush == "marquee")
			bm.pressed.connect(func(): _brush = "marquee"; _refresh_opts(); zone_brush_changed.emit("marquee"))
			var bf := _opt_button("fill", "fill", "블록 채우기 (도로 한쪽 전체)", _brush == "fill")
			bf.pressed.connect(func(): _brush = "fill"; _refresh_opts(); zone_brush_changed.emit("fill"))
			var b1 := _opt_button("small", "brush", "작은 브러시", _brush == "small")
			b1.pressed.connect(func(): _brush = "small"; _refresh_opts(); zone_brush_changed.emit("small"))
			var b2 := _opt_button("large", "brush_big", "큰 브러시", _brush == "large")
			b2.pressed.connect(func(): _brush = "large"; _refresh_opts(); zone_brush_changed.emit("large"))
			_pick_item("zone_1")
			tool_selected.emit("zone", "1")
		"transit":
			_tray_title.text = "대중교통 — 탭으로 역·정류장을 추가하고 우측 ✓ 버튼으로 노선 완성" if _touch_ui else "대중교통 — 노선 그리기: 클릭으로 역·정류장을 차례로 추가 · 우클릭/Esc로 완성"
			var mc := _item_card("metro", "metro", "지하철 노선", "역 ₩%s" % _fmt_num(CitySimulation.BUILDING_SPECS["metro_station"]["cost"]),
				"지하철 (지하 터널)\n클릭: 새 역 건설 또는 기존 역 선택 → 노선 연장\n선로 ₩%d / 10m · 유지비 ₩%d/10m · 역 유지비 ₩%d/일\n역세권 500m: 지가↑ · 용적률↑ · 교통량↓" % [CitySimulation.METRO_TRACK_COST_10M, int(CitySimulation.METRO_TRACK_UPKEEP_10M), CitySimulation.BUILDING_SPECS["metro_station"]["upkeep"]], Color(0.2, 0.85, 0.45))
			mc.set_meta("btype", "metro_station")
			mc.pressed.connect(func(): _pick_item("metro"); tool_selected.emit("metro", ""))
			_tray_items.add_child(mc)
			var bc2 := _item_card("bus", "bus", "버스 노선", "버스 ₩%d/일" % CitySimulation.BUS_UPKEEP,
				"시내버스\n보도가 있는 도로를 클릭해 정류장을 차례로 추가 (순환 운행)\n정류장 300m 커버 · 버스 1대 ₩%d/일" % CitySimulation.BUS_UPKEEP, Color(0.35, 0.65, 1.0))
			bc2.set_meta("ms", CitySimulation.BUS_MS)
			bc2.pressed.connect(func(): _pick_item("bus"); tool_selected.emit("bus", ""))
			_tray_items.add_child(bc2)
			var dl := _item_card("transit_delete", "dezone", "노선 삭제", "", "역이나 정류장을 클릭하면 그 노선을 삭제합니다 (역 건물은 철거 도구로)")
			dl.pressed.connect(func(): _pick_item("transit_delete"); tool_selected.emit("transit_delete", ""))
			_tray_items.add_child(dl)
			var tm := _item_card("transit_mgr", "bus", "노선 관리", "목록 · 배차", "개통된 지하철·버스 노선의 이용객·수지 확인, 이름·색상 변경, 버스 배차 수 조절 (F4)", Color(0.55, 0.90, 0.72))
			tm.pressed.connect(func(): _toggle_panel(_transit_panel))
			_tray_items.add_child(tm)
			_pick_item("bus")
			tool_selected.emit("bus", "")
		"power":
			_tray_title.text = "전력 — 배전선은 도로를 따라 깔립니다. 화력·LNG는 대용량 발전 · 외딴 발전소는 송전선으로 이으세요"
			_add_build_card("wind", "power")
			_add_build_card("coal_plant", "power")
			_add_build_card("solar", "power")
			_add_build_card("gas_plant", "power")
			_add_build_card("substation", "power")
			_add_line_card("power")
		"water":
			_tray_title.text = "수도 — 상수도관은 도로를 따라 깔리고 수압은 취수장·배수지에서 %.1fkm까지 · 외딴 취수장은 상수도관으로" % (UtilityNet.WATER_REACH / 1000.0)
			_add_build_card("water", "water")
			_add_build_card("reservoir", "water")
			_add_build_card("kwater", "water")
			_add_line_card("water")
			_add_build_card("drain_pump", "water")
		"env":
			_tray_title.text = "환경 — 쓰레기·하수 처리 (기피시설: 주변 지가·행복도 하락, 주거지와 떨어뜨리세요)"
			_add_build_card("landfill", "recycle")
			_add_build_card("incinerator", "recycle")
			_add_build_card("sewage", "water")
			_add_build_card("sewage_regional", "water")
		"urban":
			_tray_title.text = "도시개발 — 노후 주거지 재건축·재개발, 신도시 택지개발"
			var rd := _item_card("redevelop", "age", "재건축·재개발", "₩1,500/동", "준공 %d일이 지난 노후 건물을 정비해 한 단계 높은 용도지역으로 다시 짓습니다\n클릭한 반경 70m 안의 노후 건물이 대상" % CitySimulation.OLD_DAYS, Color(0.95, 0.6, 0.25))
			rd.pressed.connect(func(): _pick_item("redevelop"); tool_selected.emit("redevelop", ""))
			_tray_items.add_child(rd)
			var nt := _item_card("newtown", "city", "신도시 개발", "₩20,000+", "660m 정사각형 택지: 간선도로·아파트 단지 4곳·중심상업지·학교·공원을 한 번에 계획\n빈 땅(소유 토지)에만 · R: 회전", Color(0.4, 0.85, 1.0))
			nt.set_meta("zone", ZoneGrid.Zone.RES_HIGH)
			nt.pressed.connect(func(): _pick_item("newtown"); tool_selected.emit("newtown", ""))
			_tray_items.add_child(nt)
			var dc := _item_card("district_paint", "map", "지구(동) 지정", "무료", "땅을 칠해 '○○동' 지구를 만듭니다. 빈 곳에서 시작하면 새 지구, 기존 지구 안에서 시작하면 넓히기\n지구마다 정책·산업 특화를 따로 정할 수 있습니다 (인구 350명부터)", Color(0.85, 0.65, 1.0))
			dc.pressed.connect(func(): _pick_item("district_paint"); tool_selected.emit("district", "paint"))
			_tray_items.add_child(dc)
			_add_build_card("cargo_terminal", "city")
			_add_build_card("cargo_rail", "bus")
			_add_build_card("seaport", "port")
			var de := _item_card("district_erase", "bulldoze", "지구 해제", "", "칠한 곳을 지구에서 뺍니다", Color(0.9, 0.45, 0.45))
			de.pressed.connect(func(): _pick_item("district_erase"); tool_selected.emit("district", "erase"))
			_tray_items.add_child(de)
			_pick_item("redevelop")
			tool_selected.emit("redevelop", "")
		"health":
			_tray_title.text = "의료·복지 — 고령 인구가 늘수록 병원·노인복지관이 중요해집니다"
			_add_build_card("hospital", "health")
			_add_build_card("welfare", "health")
			_add_build_card("community", "health")
		"safety":
			_tray_title.text = "안전 — 소방서·경찰서 관할 구역 안의 행복도·지가 상승"
			_add_build_card("fire", "fire")
			_add_build_card("police", "police")
		"edu":
			_tray_title.text = "교육 — 교육받은 시민이 고급 주거·업무·첨단 산업을 키웁니다"
			_add_build_card("school", "edu")
			_add_build_card("library", "edu")
			_add_build_card("university", "edu")
		"park":
			var tp0 := _tab_btn("공원·광장", _park_tab == 0)
			tp0.pressed.connect(func(): _park_tab = 0; _select_category("park"))
			_tray_opts.add_child(tp0)
			var tp1 := _tab_btn("지형·호안", _park_tab == 1)
			tp1.pressed.connect(func(): _park_tab = 1; _select_category("park"))
			_tray_opts.add_child(tp1)
			var tp2 := _tab_btn("나무 심기", _park_tab == 2)
			tp2.pressed.connect(func(): _park_tab = 2; _select_category("park"))
			_tray_opts.add_child(tp2)
			if _park_tab == 0:
				_tray_title.text = "공원·광장 — 공원·분수 광장·체육공원·수목원으로 주변 지가와 행복도를 높이세요"
				_add_build_card("park", "park")
				_add_build_card("plaza", "park")
				_add_build_card("sports_park", "park")
				_add_build_card("botanical", "park")
				_add_build_card("market", "city")
			elif _park_tab == 1:
				_tray_title.text = "지형·호안 — 좌클릭 드래그로 지형 편집 (도로·건물 자동 보호) · 평탄화 우클릭: 기준 고도 선택 · 호안은 강변을 따라 2점 지정"
				var tr_up := _item_card("tf_raise", "elevated", "지형 올리기", "₩20~", "좌클릭을 누르거나 드래그해 지형을 높입니다\n도로와 건물 주변은 자동으로 보호됩니다", Color(0.55, 0.88, 0.48))
				tr_up.pressed.connect(func(): _pick_item("tf_raise"); tool_selected.emit("terraform", "raise"))
				_tray_items.add_child(tr_up)
				var tr_dn := _item_card("tf_lower", "tunnel", "지형 낮추기", "₩20~", "좌클릭을 누르거나 드래그해 지형을 낮추거나 호수·수로를 팝니다", Color(0.45, 0.78, 0.98))
				tr_dn.pressed.connect(func(): _pick_item("tf_lower"); tool_selected.emit("terraform", "lower"))
				_tray_items.add_child(tr_dn)
				var tr_fl := _item_card("tf_flatten", "ground", "지형 평탄화", "₩20~", "시작 지점(또는 우클릭으로 고른 지점) 높이에 맞춰 평평하게 고릅니다", Color(0.95, 0.82, 0.45))
				tr_fl.pressed.connect(func(): _pick_item("tf_flatten"); tool_selected.emit("terraform", "flatten"))
				_tray_items.add_child(tr_fl)
				var tr_sm := _item_card("tf_smooth", "curve", "경사 완만화", "₩15~", "가파른 절벽이나 울퉁불퉁한 경사를 부드럽게 다듬습니다", Color(0.76, 0.86, 0.96))
				tr_sm.pressed.connect(func(): _pick_item("tf_smooth"); tool_selected.emit("terraform", "smooth"))
				_tray_items.add_child(tr_sm)
				var qy := _item_card("quay", "water", "강변 호안", "₩%d/10m" % CitySimulation.QUAY_COST_10M, "강변·해안을 따라 시작점→끝점을 클릭해 석축 호안과 수변 산책로를 건설합니다\n육지 평탄화 + 수심 확보 자동 적용 · 우클릭/Esc 취소 · 철거 도구로 철거", Color(0.35, 0.82, 1.0))
				qy.pressed.connect(func(): _pick_item("quay"); tool_selected.emit("quay", ""))
				_tray_items.add_child(qy)
				_add_land_brush_opts()
				_pick_item("tf_raise")
				tool_selected.emit("terraform", "raise")
			else:
				_tray_title.text = "나무 심기 — 좌클릭·드래그로 도시 공원과 가로변에 나무를 심거나 지웁니다"
				var t0 := _item_card("tree_pine", "park", "소나무", "₩%d/그루" % CitySimulation.TREE_COST, "사계절 푸른 소나무 숲을 심습니다 (브러시 크기로 범위 조절)", Color(0.28, 0.68, 0.36))
				t0.pressed.connect(func(): _pick_item("tree_pine"); tool_selected.emit("trees", "0"))
				_tray_items.add_child(t0)
				var t1 := _item_card("tree_broad", "park", "활엽수", "₩%d/그루" % CitySimulation.TREE_COST, "풍성한 녹음의 활엽수를 심습니다", Color(0.50, 0.82, 0.32))
				t1.pressed.connect(func(): _pick_item("tree_broad"); tool_selected.emit("trees", "1"))
				_tray_items.add_child(t1)
				var t2 := _item_card("tree_cherry", "park", "벚나무", "₩%d/그루" % CitySimulation.TREE_COST, "화사한 분홍빛 벚나무 가로수·산책로를 꾸밉니다", Color(0.98, 0.72, 0.82))
				t2.pressed.connect(func(): _pick_item("tree_cherry"); tool_selected.emit("trees", "2"))
				_tray_items.add_child(t2)
				var te := _item_card("tree_erase", "dezone", "나무 지우기", "무료", "심은 나무와 자연림을 브러시 범위 안에서 깔끔하게 제거합니다", Color(0.95, 0.45, 0.45))
				te.pressed.connect(func(): _pick_item("tree_erase"); tool_selected.emit("trees", "erase"))
				_tray_items.add_child(te)
				_add_land_brush_opts()
				_pick_item("tree_cherry")
				tool_selected.emit("trees", "2")
		"landmark":
			_tray_title.text = "랜드마크·광역 관문 — 공항·KTX역·야구장·컨벤션센터로 관광·무역 수입과 업무·상업 수요를 끌어올리세요"
			_add_build_card("landmark", "landmark")
			_add_build_card("airport", "plane")
			_add_build_card("ktx", "bus")
			_add_build_card("ballpark", "park")
			_add_build_card("rail_museum", "bus")
			_add_build_card("convention", "city")
	_refresh_item_locks()

var _last_road: String = "two_lane"

func _tab_btn(text: String, active: bool) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(78, 30)
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", 12)
	b.button_down.connect(func(): ui_clicked.emit())
	_style_btn(b, ACCENT if active else BTN_BG, 6)
	return b

func _add_road_card(key: String, rtype: int, name_s: String) -> void:
	var sp: Dictionary = RoadNetwork.ROAD_SPECS[rtype]
	var extra := ""
	if sp.get("bus_only", false):
		extra = " · 버스·공공차량 전용 (일반차 진입 불가)"
	elif sp.get("ped_only", false):
		extra = " · 보행자·공공차량 전용 (일반차·버스 진입 불가)"
	elif int(sp.get("default_oneway", 0)) != 0:
		extra = " · 일방통행 연결로 · 구역 지정 불가"
	elif not sp["zoning"]:
		extra = " · 구역 지정 불가"
	var icon_col := Color(0.92, 0.96, 1.0)
	if sp.get("bus_only", false):
		icon_col = Color(0.45, 0.78, 1.0)
	elif sp.get("ped_only", false):
		icon_col = Color(0.95, 0.78, 0.52)
	var card := _item_card(key, "bus" if sp.get("bus_only", false) else ("park" if sp.get("ped_only", false) else "road"), name_s, "₩%d / 10m" % sp["cost_10m"],
		"%s · 차로 %d · 제한속도 %d · 유지비 ₩%d/10m%s" % [sp["name"], sp["lanes"], int(sp["speed"] * 3.6), sp["upkeep_10m"], extra], icon_col)
	card.set_meta("road", rtype)
	card.pressed.connect(func():
		_last_road = key
		_pick_item(key)
		tool_selected.emit("road", key)
	)
	_tray_items.add_child(card)

func _add_prefab_card(kind: String, name_s: String) -> void:
	var sp: Dictionary = CitySimulation.ROAD_PREFABS[kind]
	var card := _item_card(kind, "curve" if kind.begins_with("roundabout") else "road", name_s, "₩" + _fmt_num(int(sp["cost"])),
		"%s\n%s" % [sp["name"], sp["desc"]], Color(0.55, 0.90, 1.0))
	card.set_meta("prefab", kind)
	card.pressed.connect(func(): _pick_item(kind); tool_selected.emit("prefab", kind))
	_tray_items.add_child(card)

func _add_build_card(btype: String, icon: String) -> void:
	var sp: Dictionary = CitySimulation.BUILDING_SPECS[btype]
	var tip := "%s\n건설비 ₩%s · 유지비 ₩%d/일" % [sp["name"], _fmt_num(sp["cost"]), sp["upkeep"]]
	if sp["pow"] > 0.0: tip += "\n발전량 %d MW" % int(sp["pow"])
	if sp["wat"] > 0.0: tip += "\n취수량 %d ㎥" % int(sp["wat"])
	if sp.has("radius"): tip += "\n서비스 반경 %dm" % int(sp["radius"])
	if sp.has("gar"): tip += "\n쓰레기 처리 %d/일%s" % [int(sp["gar"]), (" · 저장 용량 %d" % int(sp["gar_store"])) if sp.has("gar_store") else ""]
	if sp.has("sew"): tip += "\n하수 처리 %d ㎥" % int(sp["sew"])
	if sp.get("waterfront", false): tip += "\n🌊 해안·강변 인접 배치 필수 · 컨테이너 수출·무역 수입 대폭 증가"
	if sp.get("cargo_rail", false): tip += "\n🚂 철도 화물 분담 +22% (도로 화물트럭 정체 완화) · 수입 원가 절감"
	if sp.get("airport", false): tip += "\n✈️ 광역 관광·무역 수입 급증 · 업무/상업 수요 촉진 · 대규모 국제행사 유치"
	if sp.has("nimby"): tip += "\n⚠ 기피시설: 반경 %dm 지가·행복도 하락" % int(sp["nimby"])
	tip += "\nR: 회전 · 도로 근처에서 자동 정렬"
	var card := _item_card(btype, icon, sp["name"], "₩" + _fmt_num(sp["cost"]), tip)
	card.set_meta("btype", btype)
	card.pressed.connect(func(): _pick_item(btype); tool_selected.emit("build", btype))
	_tray_items.add_child(card)
	if _item_buttons.size() == 1:
		_pick_item(btype)
		tool_selected.emit("build", btype)

func _add_line_card(kind: String) -> void:
	var k: Dictionary = UtilityNet.KINDS[kind]
	var tip := "%s\n두 지점을 클릭해 연결 (발전소·취수장·도로·다른 선 끝에 붙습니다)\n₩%d/m · 유지비 ₩%d/km·일 · 최대 %.0fkm\n오른쪽 클릭: 취소 · 철거 도구로 선을 지울 수 있습니다" % [k["name"], int(k["cost_m"]), int(k["upkeep_km"]), UtilityNet.MAX_LEN / 1000.0]
	if kind == "water":
		tip += "\n관로 길이도 수압 거리에 포함됩니다"
	var card := _item_card("uline_" + kind, "power" if kind == "power" else "water", k["name"], "₩%d/m" % int(k["cost_m"]), tip, Color(0.98, 0.82, 0.25) if kind == "power" else Color(0.35, 0.75, 1.0))
	card.pressed.connect(func(): _pick_item("uline_" + kind); tool_selected.emit("uline", kind))
	_tray_items.add_child(card)

func _pick_item(key: String) -> void:
	_active_item = key
	for k in _item_buttons.keys():
		var b: Button = _item_buttons[k]
		_style_btn(b, Color(0.08, 0.38, 0.58) if k == key else Color(0.12, 0.17, 0.25), 10)

func _add_land_brush_opts() -> void:
	var bs := _opt_button("land_small", "brush", "작은 브러시 (24m)", _land_brush == "small")
	bs.pressed.connect(func(): _land_brush = "small"; _refresh_opts(); land_brush_changed.emit("small"))
	var bm := _opt_button("land_med", "fill", "보통 브러시 (48m)", _land_brush == "med")
	bm.pressed.connect(func(): _land_brush = "med"; _refresh_opts(); land_brush_changed.emit("med"))
	var bl := _opt_button("land_large", "brush_big", "큰 브러시 (90m)", _land_brush == "large")
	bl.pressed.connect(func(): _land_brush = "large"; _refresh_opts(); land_brush_changed.emit("large"))

func _refresh_opts() -> void:
	for k in _opt_buttons.keys():
		var on: bool = (k == "curve" and _curved and not _grid_road) or (k == "straight" and not _curved and not _grid_road) or (k == "grid" and _grid_road) or k == _brush or k == "elev_%d" % _elev or k == "land_" + _land_brush
		_style_btn(_opt_buttons[k], ACCENT if on else BTN_BG)

func set_elev(e: int) -> void:
	_elev = e
	_refresh_opts()
	_sync_touch_elev_icon()

func _refresh_item_locks() -> void:
	if _sim == null:
		return
	for k in _item_buttons.keys():
		var b: Button = _item_buttons[k]
		var locked := false
		var ms := 0
		if b.has_meta("btype"):
			var bt: String = b.get_meta("btype")
			locked = not _sim.is_building_unlocked(bt)
			ms = CitySimulation.BUILDING_SPECS[bt].get("ms", 0)
		elif b.has_meta("road"):
			var rt: int = b.get_meta("road")
			locked = not _sim.is_road_unlocked(rt)
			ms = CitySimulation.ROAD_MS[rt]
		elif b.has_meta("prefab"):
			var pk: String = b.get_meta("prefab")
			locked = not _sim.is_prefab_unlocked(pk)
			ms = int(CitySimulation.ROAD_PREFABS[pk]["ms"])
		elif b.has_meta("zone"):
			var z: int = b.get_meta("zone")
			locked = not _sim.is_zone_unlocked(z)
			ms = CitySimulation.ZONE_MS.get(z, 0)
		elif b.has_meta("ms"):
			ms = b.get_meta("ms")
			locked = not _sim.is_unlocked_ms(ms)
		b.disabled = locked
		var cl: Label = b.get_meta("cost_lbl")
		if locked:
			cl.text = "잠김 · 인구 %s" % _fmt_num(CitySimulation.MILESTONES[ms]["pop"])
			cl.add_theme_color_override("font_color", Color(1.0, 0.5, 0.45))
		else:
			cl.text = b.get_meta("cost_text")
			cl.add_theme_color_override("font_color", Color(1.0, 0.84, 0.35))

# ---------------------------------------------------------------------------
# Info views
# ---------------------------------------------------------------------------
func _build_infoview_panel() -> void:
	_iv_panel = _panel()
	_iv_panel.position = Vector2(14, 64)
	_iv_panel.visible = false
	_root.add_child(_reg(_iv_panel))
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 6)
	_iv_panel.add_child(vb)
	vb.add_child(_label("정보 뷰", 14, Color(0.70, 0.88, 1.0)))
	var grid := GridContainer.new()
	grid.columns = 4
	grid.add_theme_constant_override("h_separation", 5)
	grid.add_theme_constant_override("v_separation", 5)
	vb.add_child(grid)
	for it in INFOVIEWS:
		var b := Button.new()
		b.button_down.connect(func(): ui_clicked.emit())
		b.custom_minimum_size = Vector2(66, 58)
		b.focus_mode = Control.FOCUS_NONE
		b.tooltip_text = it[1]
		_style_btn(b, ACCENT if it[0] == "none" else BTN_BG)
		var ivb := VBoxContainer.new()
		ivb.set_anchors_preset(Control.PRESET_FULL_RECT)
		ivb.alignment = BoxContainer.ALIGNMENT_CENTER
		ivb.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b.add_child(ivb)
		var ic := UiIcons.new()
		ic.custom_minimum_size = Vector2(24, 24)
		ic.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		ic.set_icon(it[2])
		ivb.add_child(ic)
		var l := _label(it[1], 11)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		ivb.add_child(l)
		var key: String = it[0]
		b.pressed.connect(func(): set_active_infoview(key); infoview_changed.emit(key))
		_iv_buttons[key] = b
		grid.add_child(b)
	_iv_legend = _label("", 12, TEXT_DIM)
	_iv_legend.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_iv_legend.custom_minimum_size = Vector2(280, 0)
	vb.add_child(_iv_legend)

func set_active_infoview(key: String) -> void:
	_active_iv = key
	for k in _iv_buttons.keys():
		_style_btn(_iv_buttons[k], ACCENT if k == key else BTN_BG)
	_iv_legend.text = INFO_LEGEND.get(key, "")

# ---------------------------------------------------------------------------
# Economy
# ---------------------------------------------------------------------------
func _build_econ_panel() -> void:
	_econ_panel = _panel()
	_econ_panel.set_anchors_preset(Control.PRESET_CENTER)
	_econ_panel.offset_left = -340; _econ_panel.offset_right = 340; _econ_panel.offset_top = -330; _econ_panel.offset_bottom = 300
	_econ_panel.visible = false
	_root.add_child(_reg(_econ_panel))
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 6)
	_econ_panel.add_child(vb)
	var head := HBoxContainer.new()
	vb.add_child(head)
	var t := _label("예산 · 세금 · 경제", 16, Color(0.70, 0.88, 1.0))
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(t)
	var x := _icon_btn("bulldoze", Vector2(28, 28), "닫기", Color(0.5, 0.16, 0.18))
	x.pressed.connect(func(): _econ_panel.visible = false)
	head.add_child(x)

	# Tabs: 개요 (income/expense/taxes/bank) | 예산 배정 (per-service funding 50–150%)
	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 6)
	vb.add_child(tabs)
	var outer := vb
	vb = VBoxContainer.new()
	vb.add_theme_constant_override("separation", 6)
	outer.add_child(vb)
	var bvb := VBoxContainer.new()
	bvb.add_theme_constant_override("separation", 5)
	bvb.visible = false
	outer.add_child(bvb)
	_econ_budget_box = bvb
	var tab_main := Button.new()
	var tab_bud := Button.new()
	for pair in [[tab_main, "개요"], [tab_bud, "예산 배정"]]:
		var tb: Button = pair[0]
		tb.text = pair[1]
		tb.custom_minimum_size = Vector2(110, 28)
		tb.focus_mode = Control.FOCUS_NONE
		tb.add_theme_font_size_override("font_size", 13)
		tabs.add_child(tb)
	var main_vb := vb
	var set_tab := func(budget_tab: bool):
		main_vb.visible = not budget_tab
		bvb.visible = budget_tab
		_style_btn(tab_main, BTN_BG if budget_tab else ACCENT, 6)
		_style_btn(tab_bud, ACCENT if budget_tab else BTN_BG, 6)
		if budget_tab and _sim != null:
			_refresh_budget()
	tab_main.pressed.connect(func(): set_tab.call(false))
	tab_bud.pressed.connect(func(): set_tab.call(true))
	set_tab.call(false)
	_econ_set_tab = set_tab
	_build_budget_tab(bvb)

	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 20)
	vb.add_child(cols)
	var left := VBoxContainer.new(); left.size_flags_horizontal = Control.SIZE_EXPAND_FILL; cols.add_child(left)
	var right := VBoxContainer.new(); right.size_flags_horizontal = Control.SIZE_EXPAND_FILL; cols.add_child(right)

	left.add_child(_label("수입 (일)", 13, Color(0.45, 0.92, 0.55)))
	for k in [["income_res", "주거세"], ["income_com", "상업세"], ["income_ind", "산업세"], ["income_off", "업무세"], ["income_transit", "대중교통 운임"], ["income_tourism", "관광·행사 수입"], ["income_trade", "광역 무역·수출"]]:
		_econ_labels[k[0]] = _econ_row(left, k[1])
	right.add_child(_label("지출 (일)", 13, Color(1.0, 0.5, 0.48)))
	for k in [["upkeep_roads", "도로 유지비"], ["upkeep_services", "공공시설·발전소·역 유지비"], ["upkeep_transit", "선로·버스 운영비"], ["upkeep_policy", "정책 비용"], ["upkeep_import", "상품 수입 비용"], ["upkeep_loans", "대출 상환"]]:
		_econ_labels[k[0]] = _econ_row(right, k[1])
	_econ_labels["daily_net"] = _econ_row(right, "순이익")

	vb.add_child(_label("세율 (높을수록 수입↑ · 수요·행복도↓)", 13, Color(0.70, 0.88, 1.0)))
	for tr in [["tax_res", "주거", Color(0.30, 0.86, 0.36)], ["tax_com", "상업", Color(0.30, 0.56, 1.0)], ["tax_ind", "산업", Color(0.98, 0.74, 0.16)], ["tax_off", "업무", Color(0.30, 0.86, 0.92)]]:
		var th := HBoxContainer.new()
		vb.add_child(th)
		var tl := _label("%s 9%%" % tr[1], 13, tr[2])
		tl.custom_minimum_size.x = 80
		th.add_child(tl)
		var sl := HSlider.new()
		sl.min_value = 1; sl.max_value = 29; sl.step = 1; sl.value = 9
		sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		sl.focus_mode = Control.FOCUS_NONE
		var key: String = tr[0]
		var nm: String = tr[1]
		sl.value_changed.connect(func(v):
			tl.text = "%s %d%%" % [nm, int(v)]
			if _sim != null:
				_sim.state[key] = v / 100.0
				_sim.run_tick(0.0)
		)
		th.add_child(sl)
		_econ_labels["slider_" + key] = sl

	_econ_labels["supply"] = _label("", 12, TEXT_DIM)
	vb.add_child(_econ_labels["supply"])
	_econ_labels["edu"] = _label("", 12, TEXT_DIM)
	vb.add_child(_econ_labels["edu"])
	_econ_labels["util"] = _label("", 12, TEXT_DIM)
	vb.add_child(_econ_labels["util"])
	vb.add_child(_label("자금 추이 (최근 40일)", 12, Color(0.70, 0.88, 1.0)))
	_econ_graph = Control.new()
	_econ_graph.custom_minimum_size = Vector2(620, 70)
	_econ_graph.draw.connect(_draw_econ_graph)
	vb.add_child(_econ_graph)
	# Bank (은행): credit grade and the three loan products
	var bh := HBoxContainer.new()
	vb.add_child(bh)
	var bt := _label("은행 · 대출", 13, Color(0.70, 0.88, 1.0))
	bt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bh.add_child(bt)
	_econ_labels["credit"] = _label("", 12, TEXT_DIM)
	bh.add_child(_econ_labels["credit"])
	for d in CitySimulation.LOANS:
		var row := HBoxContainer.new()
		vb.add_child(row)
		var lab := _label("", 12, Color.WHITE)
		lab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		lab.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		row.add_child(lab)
		var btn := Button.new()
		btn.custom_minimum_size = Vector2(88, 26)
		btn.focus_mode = Control.FOCUS_NONE
		btn.add_theme_font_size_override("font_size", 12)
		_style_btn(btn, BTN_BG, 6)
		var lid: String = d["id"]
		btn.pressed.connect(func():
			if _sim == null:
				return
			if _sim.active_loan(lid).is_empty():
				if _sim.take_loan(lid) == "":
					toast("%s 실행: ₩%s 입금" % [d["name"], _fmt_num(d["amount"])])
			else:
				if _sim.repay_loan(lid) == "":
					toast("%s 조기 상환 완료" % d["name"])
			_refresh_econ(_sim.state))
		row.add_child(btn)
		_econ_labels["loan_" + lid] = [lab, btn]

const BUDGET_COLORS := {"power": Color(1.0, 0.82, 0.25), "water": Color(0.35, 0.70, 1.0), "garbage": Color(0.72, 0.62, 0.45),
	"fire": Color(1.0, 0.42, 0.30), "police": Color(0.45, 0.60, 1.0), "health": Color(0.95, 0.45, 0.65),
	"edu": Color(0.55, 0.85, 0.45), "transit": Color(0.35, 0.90, 0.80)}

func _build_budget_tab(bvb: VBoxContainer) -> void:
	var hint := _label("서비스별 예산 50–150%: 유지비가 비례해 변하고, 발전·처리 용량과 차량 수는 완만하게(^0.7), 서비스 반경은 √예산으로 변합니다.", 12, TEXT_DIM)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.custom_minimum_size.x = 620
	bvb.add_child(hint)
	for cat in CitySimulation.BUDGET_KEYS:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		bvb.add_child(row)
		var nl := _label(CitySimulation.BUDGET_NAMES[cat], 13, BUDGET_COLORS.get(cat, Color.WHITE))
		nl.custom_minimum_size.x = 82
		row.add_child(nl)
		var sl := HSlider.new()
		sl.min_value = CitySimulation.BUDGET_MIN * 100.0
		sl.max_value = CitySimulation.BUDGET_MAX * 100.0
		sl.step = 5
		sl.value = 100
		sl.custom_minimum_size = Vector2(0, 26)
		sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		sl.focus_mode = Control.FOCUS_NONE
		row.add_child(sl)
		var pl := _label("100%", 13)
		pl.custom_minimum_size.x = 48
		pl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		row.add_child(pl)
		var ul := _label("-₩0", 12, TEXT_DIM)
		ul.custom_minimum_size.x = 120
		ul.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		row.add_child(ul)
		var c: String = cat
		sl.value_changed.connect(func(v: float):
			pl.text = "%d%%" % int(round(v))
			if _sim != null and not _budget_sync:
				_sim.set_budget(c, v / 100.0)
				_refresh_budget()
		)
		_budget_rows[cat] = [sl, pl, ul]
	_budget_total = _label("", 13, Color(0.70, 0.88, 1.0))
	bvb.add_child(_budget_total)
	var reset := Button.new()
	reset.text = "모두 100%로"
	reset.custom_minimum_size = Vector2(120, 28)
	reset.focus_mode = Control.FOCUS_NONE
	reset.add_theme_font_size_override("font_size", 12)
	reset.size_flags_horizontal = Control.SIZE_SHRINK_END
	_style_btn(reset, BTN_BG, 6)
	reset.pressed.connect(func():
		if _sim != null:
			for k in CitySimulation.BUDGET_KEYS:
				_sim.set_budget(k, 1.0)
			_refresh_budget()
	)
	bvb.add_child(reset)

func _refresh_budget() -> void:
	if _sim == null or _econ_budget_box == null:
		return
	var base: Dictionary = _sim.budget_base_upkeeps()
	var tot := 0.0
	var tot_base := 0.0
	_budget_sync = true
	for cat in CitySimulation.BUDGET_KEYS:
		var r: Array = _budget_rows[cat]
		var bv: float = _sim.budget(cat)
		var sl: HSlider = r[0]
		if not is_equal_approx(sl.value, bv * 100.0):
			sl.value = bv * 100.0
		(r[1] as Label).text = "%d%%" % int(round(bv * 100.0))
		(r[1] as Label).add_theme_color_override("font_color", Color(1.0, 0.55, 0.45) if bv < 0.95 else (Color(0.5, 0.95, 0.6) if bv > 1.05 else Color.WHITE))
		var cost := float(base[cat]) * bv
		tot += cost
		tot_base += float(base[cat])
		(r[2] as Label).text = "-₩%s/일" % _fmt_num(int(round(cost)))
	_budget_sync = false
	var d := int(round(tot - tot_base))
	_budget_total.text = "서비스 유지비 합계 -₩%s/일  (100%% 기준 대비 %s₩%s)" % [_fmt_num(int(round(tot))), "+" if d >= 0 else "-", _fmt_num(absi(d))]

func _econ_row(parent: VBoxContainer, name_s: String) -> Label:
	var h := HBoxContainer.new()
	parent.add_child(h)
	var a := _label(name_s, 13, TEXT_DIM)
	a.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(a)
	var v := _label("₩0", 13)
	h.add_child(v)
	return v

func _refresh_econ(s: Dictionary) -> void:
	if _econ_budget_box != null and _econ_budget_box.visible and _econ_panel.visible:
		_refresh_budget()
	for k in ["income_res", "income_com", "income_ind", "income_off", "income_transit", "income_tourism", "income_trade"]:
		(_econ_labels[k] as Label).text = "+₩" + _fmt_num(int(s.get(k, 0)))
	for k in ["upkeep_roads", "upkeep_services", "upkeep_transit", "upkeep_policy", "upkeep_import", "upkeep_loans"]:
		(_econ_labels[k] as Label).text = "-₩" + _fmt_num(s[k])
	var net: int = s["daily_net"]
	var nl: Label = _econ_labels["daily_net"]
	nl.text = ("+₩" if net >= 0 else "-₩") + _fmt_num(absi(net))
	nl.add_theme_color_override("font_color", Color(0.45, 0.92, 0.55) if net >= 0 else Color(1.0, 0.45, 0.42))
	var rail_pct := int(round(float(s.get("freight_rail_share", 0.0)) * 100.0))
	var hub_txt := " · 철도/해운 분담 %d%% (항만 %d · 화물철도 %d · 공항 %d)" % [rail_pct, int(s.get("seaports", 0)), int(s.get("cargo_rails", 0)), int(s.get("airports", 0))]
	var ev_d: Dictionary = s.get("active_event", {})
	var ev_txt := ("  |  🎉 %s (남은 %d일)" % [str(ev_d.get("title", "")), int(ev_d.get("days_left", 0))]) if not ev_d.is_empty() else ""
	(_econ_labels["supply"] as Label).text = "물류: 생산 %.0f / 수요 %.0f · 충족 %d%% (수입 %.0f · 수출 %.0f)%s%s" % [s["goods_prod"], s["goods_demand"], int(s["goods_ratio"] * 100.0), s["goods_import"], s["goods_export"], hub_txt, ev_txt]
	(_econ_labels["edu"] as Label).text = "교육: 미교육 %d%% · 초등 %d%% · 고등 %d%% · 대졸 %d%%  |  고용 %s / 노동력 %s / 일자리 %s · 실업률 %d%%" % [
		int(s["edu_unedu"] * 100.0), int(s["edu_basic"] * 100.0), int(s["edu_well"] * 100.0), int(s["edu_high"] * 100.0),
		_fmt_num(s["employed"]), _fmt_num(s["workforce"]), _fmt_num(s["total_jobs"]), int(s["unemployment"] * 100.0)]
	if _sim != null:
		(_econ_labels["credit"] as Label).text = "신용등급 %s · 대출 잔액 ₩%s%s" % [_sim.credit_grade(), _fmt_num(_sim.total_debt()), (" · 연체 %d일" % int(s["missed"])) if int(s["missed"]) > 0 else ""]
		for d in CitySimulation.LOANS:
			var pair: Array = _econ_labels["loan_" + d["id"]]
			var lab: Label = pair[0]
			var btn: Button = pair[1]
			var ln := _sim.active_loan(d["id"])
			if ln.is_empty():
				var o := _sim.loan_offer(d["id"])
				lab.text = "%s (%s) ₩%s · 연 %.1f%% · %d일 · 하루 ₩%s%s" % [d["name"], d["bank"], _fmt_num(d["amount"]), float(o["rate"]) * 100.0, int(o["days"]), _fmt_num(int(o["daily"])), ("\n  " + str(o["why"])) if str(o["why"]) != "" else ""]
				btn.text = "대출 받기"
				btn.disabled = str(o["why"]) != ""
			else:
				lab.text = "%s 이용 중 · 남은 %d일 · 하루 ₩%s · 잔액 ₩%s" % [d["name"], int(ln["left"]), _fmt_num(int(ln["daily"])), _fmt_num(int(ln["remain"]))]
				btn.text = "조기 상환 ₩%s" % _fmt_num(_sim.payoff_amount(d["id"]))
				btn.disabled = int(s["treasury"]) < _sim.payoff_amount(d["id"])
	(_econ_labels["util"] as Label).text = "전력 %d / %d MW · 수도 %d / %d ㎥ · 평균 지가 %d · 교통 흐름 %d%%\n대중교통 분담률 %d%% · 하루 이용객 %s명 · 지하철 %d개 노선 · 버스 %d개 노선" % [
		int(s["power_use"]), int(s["power_prod"]), int(s["water_use"]), int(s["water_prod"]), int(s["avg_land_value"]), int(s["traffic_flow"] * 100.0),
		int(s["transit_share"] * 100.0), _fmt_num(s["transit_riders"]), _sim.metro_lines.size() if _sim != null else 0, _sim.bus_lines.size() if _sim != null else 0]
	_econ_graph.queue_redraw()

func _draw_econ_graph() -> void:
	var g := _econ_graph
	var sz := g.size
	g.draw_rect(Rect2(Vector2.ZERO, sz), Color(0.03, 0.05, 0.08, 0.8))
	if _sim == null:
		return
	var hist: Array = _sim.state["money_history"]
	if hist.size() < 2:
		g.draw_string(ThemeDB.fallback_font, Vector2(10, sz.y * 0.55), "데이터 수집 중...", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, TEXT_DIM)
		return
	var mn: float = hist.min()
	var mx: float = hist.max()
	if mx - mn < 1.0: mx = mn + 1.0
	var pts := PackedVector2Array()
	for i in range(hist.size()):
		var x := float(i) / float(hist.size() - 1) * (sz.x - 8.0) + 4.0
		var y := sz.y - 6.0 - (float(hist[i]) - mn) / (mx - mn) * (sz.y - 12.0)
		pts.append(Vector2(x, y))
	g.draw_polyline(pts, Color(1.0, 0.84, 0.30), 2.0, true)

# ---------------------------------------------------------------------------
# City statistics: demographics, housing, environment
# ---------------------------------------------------------------------------
func _build_stats_panel() -> void:
	_stats_panel = _panel()
	_stats_panel.set_anchors_preset(Control.PRESET_CENTER)
	_stats_panel.offset_left = -330; _stats_panel.offset_right = 330; _stats_panel.offset_top = -270; _stats_panel.offset_bottom = 200
	_stats_panel.visible = false
	_root.add_child(_reg(_stats_panel))
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 6)
	_stats_panel.add_child(vb)
	var head := HBoxContainer.new()
	vb.add_child(head)
	var t := _label("도시 통계 · 인구 구조 · 주거 · 환경", 16, Color(0.70, 0.88, 1.0))
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(t)
	var x := _icon_btn("bulldoze", Vector2(28, 28), "닫기", Color(0.5, 0.16, 0.18))
	x.pressed.connect(func(): _stats_panel.visible = false)
	head.add_child(x)
	_stats_lbl = _label("", 13)
	_stats_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_stats_lbl.custom_minimum_size = Vector2(620, 0)
	vb.add_child(_stats_lbl)
	_stats_graph = Control.new()
	_stats_graph.custom_minimum_size = Vector2(620, 250)
	_stats_graph.draw.connect(_draw_stats_graph)
	vb.add_child(_stats_graph)

func _refresh_stats(sim: CitySimulation) -> void:
	_stats_sim = sim
	var s: Dictionary = sim.state
	var tot := maxf(1.0, float(s["n_child"]) + float(s["n_work"]) + float(s["n_old"]))
	var oc := float(s["n_old"]) / tot
	var age_tag := "초고령 사회" if oc >= 0.20 else ("고령 사회" if oc >= 0.14 else ("고령화 사회" if oc >= 0.07 else "젊은 도시"))
	var lines: Array[String] = []
	lines.append("%s (%s) · 인구 %s명" % [sim.date_string(), sim.season_name(), _fmt_num(s["population"])])
	lines.append("연령: 유소년(0–14) %d%% · 생산가능(15–64) %d%% · 고령(65+) %d%% — %s" % [int(float(s["n_child"]) / tot * 100.0), int(float(s["n_work"]) / tot * 100.0), int(oc * 100.0), age_tag])
	lines.append("합계출산율 %.2f · 경제활동인구 %s명 · 실업률 %d%%" % [sim.fertility_tfr(), _fmt_num(s["workforce"]), int(float(s["unemployment"]) * 100.0)])
	lines.append("평균 집값 평당 %s만원 · PIR %.1f년 (소득 대비 집값) · 주택시장 지수 %.2f · 평균 학군 %d점" % [_fmt_num(int(s["house_price"])), float(s["pir"]), float(s["market"]), int(float(s["school_avg"]) * 100.0)])
	lines.append("노후 건물 %d동 (준공 %d일 이상, 재건축 가능)" % [s["old_buildings"], sim.old_days()])
	lines.append("초미세먼지 %d㎍/㎥ (%s) · 쓰레기 %d / 처리 %d (%d%%) · 하수 %d / 처리 %d ㎥ · 미처리 %d%%" % [int(s["pm25"]), CitySimulation.pm_grade(float(s["pm25"])),
		int(s["garbage_prod"]), int(s["garbage_cap"]), int(float(s["garbage_ratio"]) * 100.0), int(s["sewage_use"]), int(s["sewage_cap"]), int(float(s["sewage_untreated"]) * 100.0)])
	if s["flood_phase"] != "":
		lines.append("⚠ 홍수 진행 중: 수위 +%.1fm · 침수 건물 %d동" % [float(s["flood_level"]), int(s["flood_hits"])])
	_stats_lbl.text = "\n".join(lines)
	_stats_graph.queue_redraw()

func _draw_series(g: Control, rect: Rect2, hist: Array, col: Color, title: String, fmt: String) -> void:
	g.draw_rect(rect, Color(0.03, 0.05, 0.08, 0.8))
	g.draw_string(ThemeDB.fallback_font, rect.position + Vector2(6, 14), title, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, TEXT_DIM)
	if hist.size() < 2:
		g.draw_string(ThemeDB.fallback_font, rect.position + Vector2(6, rect.size.y * 0.6), "데이터 수집 중...", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, TEXT_DIM)
		return
	var mn: float = hist.min()
	var mx: float = hist.max()
	if mx - mn < 1.0: mx = mn + 1.0
	var pts := PackedVector2Array()
	for i in range(hist.size()):
		var px := rect.position.x + 4.0 + float(i) / float(hist.size() - 1) * (rect.size.x - 8.0)
		var py := rect.end.y - 6.0 - (float(hist[i]) - mn) / (mx - mn) * (rect.size.y - 28.0)
		pts.append(Vector2(px, py))
	g.draw_polyline(pts, col, 2.0, true)
	g.draw_string(ThemeDB.fallback_font, Vector2(rect.end.x - 90, rect.position.y + 14), fmt % float(hist[hist.size() - 1]), HORIZONTAL_ALIGNMENT_RIGHT, 84, 12, col)

func _draw_stats_graph() -> void:
	var g := _stats_graph
	if _stats_sim == null:
		return
	var s: Dictionary = _stats_sim.state
	var w := g.size.x
	var hgt := g.size.y
	# Age structure bar
	var tot := maxf(1.0, float(s["n_child"]) + float(s["n_work"]) + float(s["n_old"]))
	var x0 := 0.0
	var bar_h := 22.0
	for it in [["n_child", Color(0.45, 0.80, 1.0), "유소년"], ["n_work", Color(0.45, 0.88, 0.50), "생산가능"], ["n_old", Color(0.95, 0.65, 0.30), "고령"]]:
		var f := float(s[it[0]]) / tot
		var bw := f * w
		g.draw_rect(Rect2(x0, 0, bw, bar_h), it[1])
		if bw > 60.0:
			g.draw_string(ThemeDB.fallback_font, Vector2(x0 + 6, 16), "%s %d%%" % [it[2], int(f * 100.0)], HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(0.05, 0.08, 0.12))
		x0 += bw
	var gy := bar_h + 8.0
	var gh := hgt - gy
	var half := (w - 8.0) * 0.5
	_draw_series(g, Rect2(0, gy, half, gh), s["price_history"], Color(1.0, 0.80, 0.35), "집값 추이 (만원/평)", "%.0f")
	_draw_series(g, Rect2(half + 8.0, gy, half, gh), s["pm_history"], Color(0.85, 0.70, 0.55), "초미세먼지 추이 (㎍/㎥)", "%.0f")

# ---------------------------------------------------------------------------
# Milestones
# ---------------------------------------------------------------------------
func _build_milestone_panel() -> void:
	_ms_panel = _panel()
	_ms_panel.position = Vector2(14, 64)
	_ms_panel.custom_minimum_size = Vector2(360, 0)
	_ms_panel.visible = false
	_root.add_child(_reg(_ms_panel))
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 6)
	_ms_panel.add_child(vb)
	vb.add_child(_label("도시 등급", 15, Color(0.70, 0.88, 1.0)))
	_ms_label = _label("", 12, TEXT_DIM)
	vb.add_child(_ms_label)
	_ms_progress = ProgressBar.new()
	_ms_progress.custom_minimum_size = Vector2(330, 14)
	_ms_progress.show_percentage = false
	vb.add_child(_ms_progress)
	_ms_box = VBoxContainer.new()
	vb.add_child(_ms_box)

func _refresh_milestones() -> void:
	for c in _ms_box.get_children():
		c.queue_free()
	var cur: int = _sim.state["milestone"]
	var pop: int = _sim.state["population"]
	if cur < CitySimulation.MILESTONES.size() - 1:
		var nxt: Dictionary = CitySimulation.MILESTONES[cur + 1]
		var prev_pop: int = CitySimulation.MILESTONES[cur]["pop"]
		_ms_progress.value = clampf(float(pop - prev_pop) / float(maxi(1, nxt["pop"] - prev_pop)) * 100.0, 0.0, 100.0)
		_ms_label.text = "다음 단계 '%s'까지 인구 %s / %s · 보상 ₩%s" % [nxt["name"], _fmt_num(pop), _fmt_num(nxt["pop"]), _fmt_num(nxt["reward"])]
	else:
		_ms_progress.value = 100
		_ms_label.text = "최고 도시 등급 달성!"
	if _sim.state["unlock_all"]:
		_ms_label.text += "\n(예시 도시: 모든 건물 해금됨)"
	for i in range(CitySimulation.MILESTONES.size()):
		var m: Dictionary = CitySimulation.MILESTONES[i]
		var unlocks: Array[String] = []
		for bt in CitySimulation.BUILDING_SPECS.keys():
			if CitySimulation.BUILDING_SPECS[bt].get("ms", -1) == i:
				unlocks.append(CitySimulation.BUILDING_SPECS[bt]["name"])
		for rt in CitySimulation.ROAD_MS.keys():
			if CitySimulation.ROAD_MS[rt] == i:
				unlocks.append(RoadNetwork.ROAD_SPECS[rt]["name"])
		for z in CitySimulation.ZONE_MS.keys():
			if CitySimulation.ZONE_MS[z] == i:
				unlocks.append(ZoneGrid.ZONE_INFO[z]["name"])
		var done := i <= cur
		var l := _label("%s  %s (인구 %s)%s" % ["✔" if done else "○", m["name"], _fmt_num(m["pop"]), ("\n     해금: " + ", ".join(unlocks)) if not unlocks.is_empty() else ""], 12, Color(0.55, 0.95, 0.6) if done else TEXT_DIM)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.custom_minimum_size.x = 330
		_ms_box.add_child(l)

# ---------------------------------------------------------------------------
# Menu
# ---------------------------------------------------------------------------
func _build_menu_panel() -> void:
	_menu_panel = _panel()
	_menu_panel.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_menu_panel.offset_left = -380; _menu_panel.offset_right = -14; _menu_panel.offset_top = 64
	_menu_panel.visible = false
	_root.add_child(_reg(_menu_panel))
	var sc := ScrollContainer.new()
	sc.scroll_deadzone = 12
	sc.custom_minimum_size = Vector2(350, 540)
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_menu_panel.add_child(sc)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 6)
	vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.custom_minimum_size.x = 330
	sc.add_child(vb)
	vb.add_child(_label("메뉴", 14, Color(0.70, 0.88, 1.0)))
	var b_new := Button.new(); b_new.text = "새 도시 시작 (빈 땅 · ₩60,000)"; b_new.custom_minimum_size = Vector2(220, 36)
	_style_btn(b_new, Color(0.08, 0.40, 0.30))
	b_new.pressed.connect(func(): _menu_panel.visible = false; new_city_requested.emit())
	vb.add_child(b_new)
	var b_demo := Button.new(); b_demo.text = "예시 도시 불러오기"; b_demo.custom_minimum_size = Vector2(220, 36)
	_style_btn(b_demo, BTN_BG)
	b_demo.pressed.connect(func(): _menu_panel.visible = false; demo_requested.emit())
	vb.add_child(b_demo)
	# real cities: only show visible/custom entries (built-in examples hidden from menu)
	var all_rc := RealCities.menu_cities()
	for rid in all_rc.keys():
		var rc: Dictionary = all_rc[rid]
		var b_rc := Button.new(); b_rc.text = str(rc["menu"]); b_rc.custom_minimum_size = Vector2(220, 36)
		b_rc.tooltip_text = str(rc["tip"])
		_style_btn(b_rc, Color(0.10, 0.30, 0.48))
		b_rc.pressed.connect(func(): _menu_panel.visible = false; real_city_requested.emit(rid))
		vb.add_child(b_rc)
	vb.add_child(_label("지형 템플릿으로 새 도시 시작", 12, Color(0.70, 0.88, 1.0)))
	var tpl_grid := GridContainer.new()
	tpl_grid.columns = 2
	tpl_grid.add_theme_constant_override("h_separation", 5)
	tpl_grid.add_theme_constant_override("v_separation", 5)
	vb.add_child(tpl_grid)
	for tpl in TerrainField.TEMPLATES:
		var bt := Button.new()
		bt.text = str(tpl["name"])
		bt.tooltip_text = str(tpl["tip"])
		bt.custom_minimum_size = Vector2(158, 30)
		bt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var tid: String = str(tpl["id"])
		_style_btn(bt, Color(0.12, 0.34, 0.38) if tid == TerrainField.map_id else Color(0.12, 0.22, 0.34))
		bt.pressed.connect(func(): _menu_panel.visible = false; template_map_requested.emit(tid))
		tpl_grid.add_child(bt)
	var b_imp := Button.new(); b_imp.text = "인앱 지도 가져오기 (높이맵 PNG · GeoJSON)"; b_imp.custom_minimum_size = Vector2(220, 32)
	b_imp.tooltip_text = "회색조 높이맵 PNG로 커스텀 지형을 생성하거나, GeoJSON 도로·지구 파일을 현재 도시에 바로 불러옵니다."
	_style_btn(b_imp, Color(0.16, 0.30, 0.46))
	b_imp.pressed.connect(func():
		_menu_panel.visible = false
		_open_map_import_dialog()
	)
	vb.add_child(b_imp)
	var b_tut := Button.new(); b_tut.text = "튜토리얼 시작 (처음 하는 분께 추천)"; b_tut.custom_minimum_size = Vector2(220, 36)
	_style_btn(b_tut, Color(0.40, 0.30, 0.06))
	b_tut.pressed.connect(func(): _menu_panel.visible = false; tutorial_requested.emit())
	vb.add_child(b_tut)
	vb.add_child(_label("시나리오", 12, Color(0.70, 0.88, 1.0)))
	for scd in CitySimulation.SCENARIOS:
		var bsc := Button.new()
		bsc.text = "%s (%d개월)" % [scd["name"], int(scd["days"]) / CitySimulation.DAYS_PER_MONTH]
		bsc.tooltip_text = scd["brief"]
		bsc.custom_minimum_size = Vector2(220, 32)
		bsc.alignment = HORIZONTAL_ALIGNMENT_LEFT
		_style_btn(bsc, Color(0.12, 0.22, 0.34))
		var sid: String = scd["id"]
		bsc.pressed.connect(func(): _menu_panel.visible = false; scenario_requested.emit(sid))
		vb.add_child(bsc)
	vb.add_child(_label("저장 · 불러오기 (F5 빠른 저장 · F9 빠른 열기)", 12, Color(0.70, 0.88, 1.0)))
	for slot in SaveSystem.SLOTS + [SaveSystem.QUICK, SaveSystem.AUTO]:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 4)
		vb.add_child(row)
		var lab := _label("", 11, TEXT_DIM)
		lab.custom_minimum_size = Vector2(220, 0)
		lab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		lab.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		row.add_child(lab)
		_slot_labels[slot] = lab
		var sl: String = slot
		if slot in SaveSystem.SLOTS:
			var bs := Button.new(); bs.text = "저장"; bs.custom_minimum_size = Vector2(46, 28); bs.focus_mode = Control.FOCUS_NONE
			_style_btn(bs, Color(0.08, 0.40, 0.30))
			bs.pressed.connect(func(): save_requested.emit(sl))
			row.add_child(bs)
		var bl := Button.new(); bl.text = "열기"; bl.custom_minimum_size = Vector2(46, 28); bl.focus_mode = Control.FOCUS_NONE
		_style_btn(bl, BTN_BG)
		bl.pressed.connect(func(): load_requested.emit(sl))
		row.add_child(bl)
	vb.add_child(_label("세이브 백업 · 복원 (재설치 · 기기 이동 대비)", 12, Color(0.70, 0.88, 1.0)))
	var bhint := _label("현재 도시를 외부 파일(.mvsave)이나 백업 코드로 보관·복원합니다.", 11, TEXT_DIM)
	bhint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	bhint.custom_minimum_size.x = 320
	vb.add_child(bhint)
	var b_row1 := HBoxContainer.new()
	b_row1.add_theme_constant_override("separation", 6)
	vb.add_child(b_row1)
	var b_exp_f := Button.new(); b_exp_f.text = "파일 내보내기"; b_exp_f.custom_minimum_size = Vector2(0, 32)
	b_exp_f.size_flags_horizontal = Control.SIZE_EXPAND_FILL; b_exp_f.focus_mode = Control.FOCUS_NONE
	_style_btn(b_exp_f, Color(0.10, 0.36, 0.54))
	b_exp_f.pressed.connect(func(): backup_file_export_requested.emit())
	b_row1.add_child(b_exp_f)
	var b_imp_f := Button.new(); b_imp_f.text = "파일 불러오기"; b_imp_f.custom_minimum_size = Vector2(0, 32)
	b_imp_f.size_flags_horizontal = Control.SIZE_EXPAND_FILL; b_imp_f.focus_mode = Control.FOCUS_NONE
	_style_btn(b_imp_f, BTN_BG)
	b_imp_f.pressed.connect(func(): backup_file_import_requested.emit(""))
	b_row1.add_child(b_imp_f)
	var b_row2 := HBoxContainer.new()
	b_row2.add_theme_constant_override("separation", 6)
	vb.add_child(b_row2)
	var b_exp_c := Button.new(); b_exp_c.text = "백업 코드 복사"; b_exp_c.custom_minimum_size = Vector2(0, 32)
	b_exp_c.size_flags_horizontal = Control.SIZE_EXPAND_FILL; b_exp_c.focus_mode = Control.FOCUS_NONE
	_style_btn(b_exp_c, Color(0.08, 0.40, 0.30))
	b_exp_c.pressed.connect(func(): backup_code_copy_requested.emit())
	b_row2.add_child(b_exp_c)
	var b_imp_c := Button.new(); b_imp_c.text = "백업 관리 · 복원"; b_imp_c.custom_minimum_size = Vector2(0, 32)
	b_imp_c.size_flags_horizontal = Control.SIZE_EXPAND_FILL; b_imp_c.focus_mode = Control.FOCUS_NONE
	_style_btn(b_imp_c, Color(0.22, 0.28, 0.42))
	b_imp_c.pressed.connect(func(): _menu_panel.visible = false; show_backup_modal())
	b_row2.add_child(b_imp_c)
	vb.add_child(_label("그래픽 품질 (낮음: 대규모 도시 최적화 · 그림자 끄기)" if _touch_ui else "그래픽 품질 (최고: SDFGI 전역 조명)", 12, Color(0.70, 0.88, 1.0)))
	var qh := HBoxContainer.new()
	qh.add_theme_constant_override("separation", 4)
	vb.add_child(qh)
	for qi in range(4):
		var qb := Button.new()
		qb.text = ["낮음", "중간", "높음", "최고"][qi]
		qb.custom_minimum_size = Vector2(52, 30)
		qb.focus_mode = Control.FOCUS_NONE
		_style_btn(qb, BTN_BG)
		var lv := qi
		qb.pressed.connect(func(): quality_changed.emit(lv))
		qh.add_child(qb)
		_quality_buttons.append(qb)
	vb.add_child(_label("화면 UI 크기 (휴대폰은 화면 밀도에 맞춰 자동 확대)", 12, Color(0.70, 0.88, 1.0)))
	var uh := HBoxContainer.new()
	uh.add_theme_constant_override("separation", 4)
	vb.add_child(uh)
	for ui_i in range(4):
		var ub := Button.new()
		ub.text = ["작게", "보통", "크게", "아주 크게"][ui_i]
		ub.custom_minimum_size = Vector2(52, 30)
		ub.focus_mode = Control.FOCUS_NONE
		_style_btn(ub, BTN_BG)
		var ui_lv := ui_i
		ub.pressed.connect(func(): ui_size_changed.emit(ui_lv))
		uh.add_child(ub)
		_ui_size_buttons.append(ub)
	vb.add_child(_label("소리 (효과음 · 도시 환경음)", 12, Color(0.70, 0.88, 1.0)))
	for pair in [["master", "전체"], ["sfx", "효과음"], ["ambience", "환경음"]]:
		var ah := HBoxContainer.new()
		ah.add_theme_constant_override("separation", 6)
		vb.add_child(ah)
		var al := _label(pair[1], 12, TEXT_DIM)
		al.custom_minimum_size.x = 52
		ah.add_child(al)
		var asl := HSlider.new()
		asl.min_value = 0; asl.max_value = 100; asl.step = 5; asl.value = 80
		asl.custom_minimum_size = Vector2(0, 24)
		asl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		asl.focus_mode = Control.FOCUS_NONE
		ah.add_child(asl)
		var apl := _label("80%", 12)
		apl.custom_minimum_size.x = 40
		apl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		ah.add_child(apl)
		var kind: String = pair[0]
		asl.value_changed.connect(func(v: float):
			apl.text = "%d%%" % int(v)
			if audio != null and not _budget_sync:
				audio.set_volume(kind, v / 100.0)
		)
		_audio_sliders[kind] = asl
	_audio_mute = CheckButton.new()
	_audio_mute.text = "음소거"
	_audio_mute.focus_mode = Control.FOCUS_NONE
	_audio_mute.add_theme_font_size_override("font_size", 12)
	_audio_mute.toggled.connect(func(on: bool):
		if audio != null and not _budget_sync:
			audio.set_muted(on)
	)
	vb.add_child(_audio_mute)
	var ver := _label("Metroville 3D %s · 세이브 포맷 %d · 지형 v%d" % [GameVersion.display(), GameVersion.SAVE_FORMAT, TerrainField.TERRAIN_VERSION], 11, Color(0.5, 0.6, 0.7))
	ver.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	ver.custom_minimum_size.x = 320
	vb.add_child(ver)
	var help := _label("팁: 지도(M)에서 1km 토지를 매입해 도시를 넓힐 수 있습니다. 세율 12% 이상은 수요·행복도가 급감하고, 실업·화재·치안 부족은 인구 유출로 이어집니다.\n\n조작법\n· 좌클릭 드래그 / WASD: 이동\n· 우클릭·휠클릭 드래그 / Q·E: 회전\n· 휠 / Z·X: 확대·축소 (커서 방향)\n· Space 일시정지 · 1/2/3 속도 · Ctrl+Z 실행 취소\n· B 철거 · I 정보뷰 · R 회전 · F1~F4 예산·등급·통계·노선\n· 차량·도로 클릭: 경로 보기·차량 추적 · Esc: 취소\n\n터치 (휴대폰·태블릿)\n· 한 손가락 드래그: 이동 (도구 선택 시 드래그 칠하기·사각형 지정)\n· 우측 ✥ 버튼: 도구 유지한 채 카메라 이동/작업 즉시 전환\n· 우측 ✓ / ↻ / 높이 버튼: 건물·도로 미리보기 확정·회전·고가/터널\n· 두 손가락 벌리기/모으기: 확대·축소 · 함께 끌기: 회전·기울기\n· 오른쪽 ✕ 버튼 / 뒤로 가기: 도구·창 닫기", 12, TEXT_DIM)
	help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	help.custom_minimum_size.x = 320
	vb.add_child(help)

func refresh_save_slots() -> void:
	var names := {"slot1": "슬롯 1", "slot2": "슬롯 2", "slot3": "슬롯 3", "quick": "빠른 저장", "autosave": "자동 저장"}
	for slot in _slot_labels.keys():
		var info := SaveSystem.info(slot)
		var lab: Label = _slot_labels[slot]
		if info.is_empty():
			lab.text = "%s: 비어 있음" % names[slot]
		else:
			var dt := Time.get_datetime_dict_from_unix_time(int(info["saved_at"]) + 9 * 3600)
			lab.text = "%s: %s · 인구 %s · %d일차\n  v%s · %02d/%02d %02d:%02d" % [names[slot], info.get("city", "?"), _fmt_num(int(info.get("population", 0))),
				int(info.get("day", 0)), info.get("version", "?"), dt["month"], dt["day"], dt["hour"], dt["minute"]]

func set_map_active(on: bool) -> void:
	_style_btn(_btn_map, ACCENT if on else BTN_BG)

func set_quality_label(_name: String, q: int) -> void:
	for i in range(_quality_buttons.size()):
		_style_btn(_quality_buttons[i], ACCENT if i == q else BTN_BG)

func toast(text: String) -> void:
	_on_notify(text, "milestone")

func _toggle_panel(p: Control) -> void:
	var show := not p.visible
	for other in [_iv_panel, _econ_panel, _ms_panel, _menu_panel, _stats_panel, _policy_panel, _transit_panel, _backup_modal, _sim_panel, _sim_mini_bar]:
		if other != null:
			other.visible = false
	p.visible = show
	if p == _policy_panel and show:
		_refresh_policies()
	if p == _transit_panel and show:
		_refresh_transit_panel(true)
	if p == _stats_panel and show and _sim != null:
		_refresh_stats(_sim)
	if p == _econ_panel and show:
		_refresh_econ(_sim.state)
	if p == _ms_panel and show:
		_refresh_milestones()
	if p == _menu_panel and show:
		refresh_save_slots()
	if p == _sim_panel and show:
		_fit_panel(_sim_panel, get_viewport().get_visible_rect().size)

func toggle_infoview_panel() -> void:
	_toggle_panel(_iv_panel)

func toggle_econ_panel() -> void:
	_toggle_panel(_econ_panel)

func toggle_milestone_panel() -> void:
	_toggle_panel(_ms_panel)

func toggle_stats_panel() -> void:
	_toggle_panel(_stats_panel)

func toggle_policy_panel() -> void:
	_toggle_panel(_policy_panel)

func toggle_transit_panel() -> void:
	_toggle_panel(_transit_panel)

func toggle_sim_panel() -> void:
	_toggle_panel(_sim_panel)

func is_econ_open() -> bool:
	return _econ_panel.visible

func is_policy_or_stats_open() -> bool:
	return _policy_panel.visible or _stats_panel.visible

# ---------------------------------------------------------------------------
# Policies (정책)
# ---------------------------------------------------------------------------
# ---------------------------------------------------------------------------
# District (동) panel: name, statistics, district policies and industry specialisation
# ---------------------------------------------------------------------------
var _dist_panel: PanelContainer
var _dist_id: int = 0
var _dist_name: LineEdit
var _dist_stats: Label
var _dist_checks: Dictionary = {}
var _dist_spec: OptionButton
var _dist_preview: Label
var _dist_syncing: bool = false

func _build_district_panel() -> void:
	_dist_panel = _panel()
	_dist_panel.anchor_left = 0.0; _dist_panel.anchor_top = 0.0
	_dist_panel.offset_left = 14; _dist_panel.offset_top = 70; _dist_panel.offset_right = 414; _dist_panel.offset_bottom = 640
	_dist_panel.visible = false
	_root.add_child(_reg(_dist_panel))
	var sc := ScrollContainer.new()
	sc.scroll_deadzone = 12
	sc.custom_minimum_size = Vector2(376, 540)
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_dist_panel.add_child(sc)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 5)
	vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(vb)
	var head := HBoxContainer.new()
	vb.add_child(head)
	head.add_child(_label("지구", 15, Color(0.85, 0.75, 1.0)))
	_dist_name = LineEdit.new()
	_dist_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_dist_name.max_length = 12
	_dist_name.tooltip_text = "이름을 바꾸고 Enter"
	_dist_name.text_submitted.connect(func(t):
		if _sim != null and _dist_id > 0:
			_sim.rename_district(_dist_id, t)
		_dist_name.release_focus())
	head.add_child(_dist_name)
	var x := _icon_btn("bulldoze", Vector2(28, 28), "닫기", Color(0.5, 0.16, 0.18))
	x.pressed.connect(func(): _dist_panel.visible = false)
	head.add_child(x)
	_dist_stats = _label("", 12, TEXT_DIM)
	_dist_stats.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vb.add_child(_dist_stats)
	vb.add_child(_label("지구 정책 (이 지구에만 적용 · 비용은 지구 인구에 비례)", 13, Color(0.70, 0.88, 1.0)))
	for k in Districts.POLICIES.keys():
		var p: Dictionary = Districts.POLICIES[k]
		var cb := CheckBox.new()
		cb.text = "%s — %s" % [p["name"], p["desc"]]
		cb.add_theme_font_size_override("font_size", 12)
		cb.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		cb.custom_minimum_size = Vector2(356, 0)
		cb.focus_mode = Control.FOCUS_NONE
		var pk: String = k
		cb.toggled.connect(func(on):
			if not _dist_syncing and _sim != null and _dist_id > 0:
				_sim.set_district_policy(_dist_id, pk, on))
		vb.add_child(cb)
		_dist_checks[k] = cb
	vb.add_child(_label("도시계획 조례 (용적률 · 고도 · 혼잡통행료 · 재건축 · 공공임대)", 13, Color(0.58, 0.94, 0.78)))
	for ospec in [
		["far_cap", "용적률 상한", 100.0, 800.0, 50.0, 500.0],
		["height_cap", "고도 제한", 0.0, 120.0, 15.0, 0.0],
		["congestion_toll", "혼잡통행료", 0.0, 5000.0, 500.0, 0.0],
		["redev_age", "재건축 연한", 20.0, 40.0, 2.0, 30.0],
		["public_housing", "공공임대 비율", 0.0, 50.0, 5.0, 0.0]
	]:
		var oh := HBoxContainer.new()
		oh.add_theme_constant_override("separation", 6)
		vb.add_child(oh)
		var ol := _label(str(ospec[1]), 11, TEXT_DIM)
		ol.custom_minimum_size.x = 84
		oh.add_child(ol)
		var sl := HSlider.new()
		sl.min_value = float(ospec[2]); sl.max_value = float(ospec[3]); sl.step = float(ospec[4]); sl.value = float(ospec[5])
		sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL; sl.custom_minimum_size = Vector2(0, 22); sl.focus_mode = Control.FOCUS_NONE
		oh.add_child(sl)
		var vl := _label("", 11)
		vl.custom_minimum_size.x = 62
		vl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		oh.add_child(vl)
		var ok: String = str(ospec[0])
		sl.value_changed.connect(func(v: float):
			_fmt_ord_label(ok, v, vl)
			if not _dist_syncing and _sim != null and _dist_id > 0:
				var sv := v / 100.0 if (ok == "far_cap" or ok == "public_housing") else v
				_sim.set_district_ordinance(_dist_id, ok, sv)
		)
		_dist_ord_sliders[ok] = sl
		_dist_ord_labels[ok] = vl
	vb.add_child(_label("산업 특화 (지구 안 준공업 지역)", 13, Color(0.70, 0.88, 1.0)))
	_dist_spec = OptionButton.new()
	_dist_spec.focus_mode = Control.FOCUS_NONE
	_dist_spec.add_theme_font_size_override("font_size", 12)
	for sk in Districts.SPECS.keys():
		_dist_spec.add_item("%s%s" % [Districts.SPECS[sk]["name"], (" — " + Districts.SPECS[sk]["desc"]) if sk != "" else ""])
		_dist_spec.set_item_metadata(_dist_spec.item_count - 1, sk)
	_dist_spec.item_selected.connect(func(i):
		if not _dist_syncing and _sim != null and _dist_id > 0:
			if not _sim.set_district_spec(_dist_id, str(_dist_spec.get_item_metadata(i))):
				_sync_district())
	vb.add_child(_dist_spec)
	_dist_preview = _label("", 12, TEXT_DIM)
	_dist_preview.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_dist_preview.custom_minimum_size = Vector2(356, 0)
	vb.add_child(_dist_preview)

static func _fmt_ord_label(k: String, v: float, lbl: Label) -> void:
	match k:
		"far_cap": lbl.text = "%d%%" % int(round(v))
		"height_cap": lbl.text = "무제한" if v < 10.0 else "%dm" % int(round(v))
		"congestion_toll": lbl.text = "무료" if v < 1.0 else "₩%s" % _fmt_num(int(round(v)))
		"redev_age": lbl.text = "%d년" % int(round(v))
		"public_housing": lbl.text = "%d%%" % int(round(v))

static func _signed(v: int) -> String:
	return ("+" if v > 0 else "") + _fmt_num(v)

func show_district(id: int) -> void:
	_dist_id = id
	_dist_panel.visible = id > 0
	_sync_district()

func _sync_district() -> void:
	if _sim == null or _dist_id <= 0 or not _dist_panel.visible:
		return
	var d := _sim.districts.get_d(_dist_id)
	if d.is_empty():
		_dist_panel.visible = false
		return
	_dist_syncing = true
	if not _dist_name.has_focus():
		_dist_name.text = d["name"]
	for k in _dist_checks.keys():
		(_dist_checks[k] as CheckBox).button_pressed = (d["policies"] as Dictionary).has(k)
	for ok in _dist_ord_sliders.keys():
		var raw: float = _sim.districts.ordinance(_dist_id, ok)
		var ui_v: float = raw * 100.0 if (ok == "far_cap" or ok == "public_housing") else raw
		(_dist_ord_sliders[ok] as HSlider).value = ui_v
		_fmt_ord_label(ok, ui_v, _dist_ord_labels[ok] as Label)
	for i in range(_dist_spec.item_count):
		if str(_dist_spec.get_item_metadata(i)) == str(d["spec"]):
			_dist_spec.select(i)
	_dist_syncing = false
	# expected effects: policy cost for this district, and what each industry specialisation would change
	var pv := _sim.district_preview(_dist_id)
	if not pv.is_empty():
		for k in _dist_checks.keys():
			var p: Dictionary = Districts.POLICIES[k]
			var c: int = int(pv["policy_cost"][k])
			(_dist_checks[k] as CheckBox).text = "%s — %s%s" % [p["name"], p["desc"], (" · ₩%s/일" % _fmt_num(c)) if c > 0 else " · 무료"]
		var lines: Array = []
		if int(pv["factories"]) == 0:
			lines.append("이 지구에는 아직 공장이 없습니다 (준공업 지역을 지정하면 특화 효과가 생깁니다)")
		else:
			lines.append("특화를 바꾸면 (공장 %d동 기준 · 하루 예상)" % int(pv["factories"]))
			for sk in Districts.SPECS.keys():
				if sk == str(pv["current_spec"]):
					continue
				var e: Dictionary = pv["specs"][sk]
				lines.append("· %s: 일자리 %s · 상품 %s · 산업 세수 %s₩%s · 공장 오염 %s%%" % [Districts.SPECS[sk]["name"], _signed(int(e["jobs"])),
					("%+.1f" % float(e["goods"])), "+" if int(e["tax"]) >= 0 else "-", _fmt_num(absi(int(e["tax"]))), _signed(int(e["poll_pct"]))])
		_dist_preview.text = "\n".join(lines)
	var st: Dictionary = _sim.district_stats.get(_dist_id, {})
	var nb: int = int(st.get("buildings", 0))
	_dist_stats.text = "면적 %.2f㎢ · 건물 %d동 · 인구 %s명 · 일자리 %s개\n평균 행복도 %d%% · 평균 지가 %d" % [
		float(_sim.districts.cell_count(_dist_id)) * Districts.CELL * Districts.CELL / 1000000.0, nb, _fmt_num(int(st.get("pop", 0))), _fmt_num(int(st.get("jobs", 0))),
		int(100.0 * float(st.get("happy_sum", 0.0)) / float(maxi(nb, 1))), int(float(st.get("lv_sum", 0.0)) / float(maxi(nb, 1)))]

func _build_policy_panel() -> void:
	_policy_panel = _panel()
	_policy_panel.set_anchors_preset(Control.PRESET_CENTER)
	_policy_panel.offset_left = -330; _policy_panel.offset_right = 330; _policy_panel.offset_top = -260; _policy_panel.offset_bottom = 120
	_policy_panel.visible = false
	_root.add_child(_reg(_policy_panel))
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 5)
	_policy_panel.add_child(vb)
	var head := HBoxContainer.new()
	vb.add_child(head)
	var t := _label("도시 정책 — 시행 비용은 인구 1,000명당 일일 비용", 16, Color(0.70, 0.88, 1.0))
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(t)
	var x := _icon_btn("bulldoze", Vector2(28, 28), "닫기", Color(0.5, 0.16, 0.18))
	x.pressed.connect(func(): _policy_panel.visible = false)
	head.add_child(x)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 5)
	vb.add_child(grid)
	for k in CitySimulation.POLICIES.keys():
		var p: Dictionary = CitySimulation.POLICIES[k]
		var cb := CheckButton.new()
		cb.text = p["name"]
		cb.focus_mode = Control.FOCUS_NONE
		cb.custom_minimum_size = Vector2(310, 0)
		cb.tooltip_text = p["desc"]
		var kk: String = k
		cb.toggled.connect(func(on):
			if _sim != null and _sim.policy(kk) != on:
				if not _sim.set_policy(kk, on):
					cb.set_pressed_no_signal(false)
				_refresh_policies()
		)
		var row := VBoxContainer.new()
		row.add_theme_constant_override("separation", 0)
		row.add_child(cb)
		var dl := _label("", 11, TEXT_DIM)
		dl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		dl.custom_minimum_size = Vector2(300, 0)
		row.add_child(dl)
		grid.add_child(row)
		_policy_rows[k] = [cb, dl]
	_policy_cost = _label("", 13, Color(1.0, 0.84, 0.35))
	vb.add_child(_policy_cost)

func _refresh_policies() -> void:
	if _sim == null:
		return
	for k in _policy_rows.keys():
		var cb: CheckButton = _policy_rows[k][0]
		var dl: Label = _policy_rows[k][1]
		var p: Dictionary = CitySimulation.POLICIES[k]
		var locked := not _sim.is_unlocked_ms(p["ms"])
		cb.set_pressed_no_signal(_sim.policy(k))
		cb.disabled = locked and not _sim.policy(k)
		dl.text = "%s · ₩%s/일%s" % [p["desc"], _fmt_num(_sim.policy_cost(k)), (" · 잠김 (인구 %s)" % _fmt_num(CitySimulation.MILESTONES[p["ms"]]["pop"])) if locked else ""]
	_policy_cost.text = "시행 중인 정책 %d개 · 정책 비용 ₩%s/일" % [(_sim.state["policies"] as Dictionary).size(), _fmt_num(_sim.state["upkeep_policy"])]

# ---------------------------------------------------------------------------
# Scenario objectives & result, tutorial
# ---------------------------------------------------------------------------
func _build_scenario_panels() -> void:
	_sc_panel = _panel(Color(0.06, 0.10, 0.16, 0.92), 10, 8)
	_sc_panel.position = Vector2(14, 66)
	_sc_panel.visible = false
	_root.add_child(_reg(_sc_panel))
	_sc_lbl = _label("", 12)
	_sc_lbl.custom_minimum_size = Vector2(300, 0)
	_sc_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_sc_panel.add_child(_sc_lbl)
	_result_panel = _panel(Color(0.05, 0.08, 0.13, 0.97), 14, 16)
	_result_panel.set_anchors_preset(Control.PRESET_CENTER)
	_result_panel.offset_left = -240; _result_panel.offset_right = 240; _result_panel.offset_top = -110; _result_panel.offset_bottom = 110
	_result_panel.visible = false
	_root.add_child(_reg(_result_panel))
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 10)
	_result_panel.add_child(vb)
	_result_lbl = _label("", 16)
	_result_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_result_lbl.custom_minimum_size = Vector2(440, 0)
	_result_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(_result_lbl)
	var ok := Button.new()
	ok.text = "계속 플레이"
	ok.custom_minimum_size = Vector2(160, 36)
	_style_btn(ok, ACCENT)
	ok.pressed.connect(func(): _result_panel.visible = false)
	vb.add_child(ok)

func show_scenario_result(won: bool, text: String) -> void:
	_result_lbl.text = ("시나리오 성공!" if won else "시나리오 실패") + "\n\n" + text
	_result_lbl.add_theme_color_override("font_color", Color(0.55, 0.95, 0.60) if won else Color(1.0, 0.55, 0.50))
	_result_panel.visible = true

func refresh_scenario(sim: CitySimulation) -> void:
	if sim.state["scenario"] == "":
		_sc_panel.visible = false
		return
	var sc := CitySimulation.scenario_def(sim.state["scenario"])
	_sc_panel.visible = not _iv_panel.visible
	var lines: Array[String] = ["[시나리오] %s · 남은 기간 %d일 (%d개월)" % [sc["name"], sim.scenario_days_left(), int(ceil(float(sim.scenario_days_left()) / float(CitySimulation.DAYS_PER_MONTH)))]]
	for g in sim.scenario_status():
		var mark: String = {"done": "✔", "ok": "●", "pending": "○", "failed": "✖"}[g["state"]]
		var v: float = g["value"]
		var vs := ("%.2f" % v) if absf(v) < 10.0 and v != floor(v) else _fmt_num(int(v))
		lines.append("%s %s  (현재 %s)" % [mark, g["label"], vs])
	if sim.state["sc_result"] != "":
		lines.append("결과: %s" % ("성공" if sim.state["sc_result"] == "win" else "실패"))
	_sc_lbl.text = "\n".join(lines)

func _build_tutorial_panel() -> void:
	_tut_panel = _panel(Color(0.05, 0.12, 0.20, 0.95), 12, 10)
	_tut_panel.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_tut_panel.offset_left = -250; _tut_panel.offset_right = 250; _tut_panel.offset_top = 74
	_tut_panel.visible = false
	_root.add_child(_reg(_tut_panel))
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 6)
	_tut_panel.add_child(vb)
	_tut_title = _label("", 15, Color(1.0, 0.86, 0.40))
	vb.add_child(_tut_title)
	_tut_text = _label("", 13)
	_tut_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_tut_text.custom_minimum_size = Vector2(480, 0)
	vb.add_child(_tut_text)
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 8)
	hb.alignment = BoxContainer.ALIGNMENT_END
	vb.add_child(hb)
	var sk := Button.new(); sk.text = "다음 단계 ▶"; sk.custom_minimum_size = Vector2(110, 30); sk.focus_mode = Control.FOCUS_NONE
	_style_btn(sk, BTN_BG)
	sk.pressed.connect(func(): tutorial_skip.emit())
	hb.add_child(sk)
	var q := Button.new(); q.text = "튜토리얼 종료"; q.custom_minimum_size = Vector2(110, 30); q.focus_mode = Control.FOCUS_NONE
	_style_btn(q, Color(0.42, 0.12, 0.14))
	q.pressed.connect(func(): tutorial_quit.emit())
	hb.add_child(q)

func show_tutorial_step(i: int, n: int, step: Dictionary) -> void:
	_tut_panel.visible = true
	_tut_title.text = "튜토리얼 %d / %d — %s" % [i + 1, n, step["title"]]
	_tut_text.text = step["text"]

func hide_tutorial() -> void:
	_tut_panel.visible = false

func close_panels() -> bool:
	var any := false
	for other in [_iv_panel, _econ_panel, _ms_panel, _menu_panel, _stats_panel, _policy_panel, _transit_panel, _result_panel, _ms_popup, _backup_modal, _sim_panel, _sim_mini_bar]:
		if other != null and other.visible:
			any = true
		if other != null:
			other.visible = false
	return any

# ---------------------------------------------------------------------------
# Inspector
# ---------------------------------------------------------------------------
func _build_inspector() -> void:
	_insp = _panel()
	_insp.set_anchors_preset(Control.PRESET_CENTER_RIGHT)
	_insp.offset_left = -346; _insp.offset_right = -14; _insp.offset_top = -170; _insp.offset_bottom = 130
	_insp.visible = false
	_root.add_child(_reg(_insp))
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 6)
	_insp.add_child(vb)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 8)
	vb.add_child(head)
	_insp_icon = UiIcons.new()
	_insp_icon.custom_minimum_size = Vector2(30, 30)
	head.add_child(_insp_icon)
	_insp_title = _label("", 15)
	_insp_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(_insp_title)
	var x := _icon_btn("bulldoze", Vector2(26, 26), "닫기", Color(0.5, 0.16, 0.18))
	x.pressed.connect(func(): show_inspector({}))
	head.add_child(x)
	_insp_lvl = _label("", 13, Color(1.0, 0.82, 0.25))
	vb.add_child(_insp_lvl)
	_insp_bar = ProgressBar.new()
	_insp_bar.custom_minimum_size = Vector2(306, 10)
	_insp_bar.show_percentage = false
	vb.add_child(_insp_bar)
	_insp_stats = _label("", 12, Color(0.86, 0.92, 1.0))
	_insp_stats.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_insp_stats.custom_minimum_size.x = 306
	vb.add_child(_insp_stats)
	var act := HBoxContainer.new()
	act.add_theme_constant_override("separation", 6)
	vb.add_child(act)
	_insp_extra = Button.new()
	_insp_extra.custom_minimum_size = Vector2(96, 32)
	_insp_extra.focus_mode = Control.FOCUS_NONE
	_style_btn(_insp_extra, BTN_BG)
	_insp_extra.pressed.connect(func():
		if _insp_mode == "building" and _inspected_id > 0:
			_insp_routes_on = not _insp_routes_on
			building_routes_toggled.emit(_inspected_id, _insp_routes_on)
			_style_btn(_insp_extra, ACCENT if _insp_routes_on else BTN_BG)
			_insp_extra.text = "경로 숨기기" if _insp_routes_on else "통행 경로"
		elif _insp_mode == "vehicle" and _inspected_id > 0:
			_insp_following = not _insp_following
			vehicle_follow_toggled.emit(_inspected_id, _insp_following)
			_style_btn(_insp_extra, ACCENT if _insp_following else BTN_BG)
			_insp_extra.text = "추적 해제" if _insp_following else "카메라 추적"
		elif _insp_mode == "citizen" and _inspected_id > 0:
			_insp_following = not _insp_following
			citizen_follow_toggled.emit(_inspected_id, _insp_following)
			_style_btn(_insp_extra, ACCENT if _insp_following else BTN_BG)
			_insp_extra.text = "추적 해제" if _insp_following else "카메라 추적"
		elif _insp_mode == "road" and _inspected_id > 0:
			road_oneway_requested.emit(_inspected_id)
	)
	act.add_child(_insp_extra)
	_insp_hist = Button.new()
	_insp_hist.custom_minimum_size = Vector2(114, 32)
	_insp_hist.focus_mode = Control.FOCUS_NONE
	_style_btn(_insp_hist, BTN_BG)
	_insp_hist.pressed.connect(func():
		if _insp_mode == "citizen":
			if _insp_cit_home_bid > 0:
				focus_building_requested.emit(_insp_cit_home_bid)
			return
		var b := _sim.get_building(_inspected_id)
		if not b.is_empty():
			b["historical"] = not b["historical"]
			_refresh_inspector(b)
	)
	act.add_child(_insp_hist)
	_insp_reloc = Button.new()
	_insp_reloc.text = "이전"
	_insp_reloc.custom_minimum_size = Vector2(114, 32)
	_insp_reloc.focus_mode = Control.FOCUS_NONE
	_style_btn(_insp_reloc, Color(0.16, 0.36, 0.56))
	_insp_reloc.tooltip_text = "건설비의 20% 비용으로 이 시설을 다른 위치로 옮깁니다"
	_insp_reloc.pressed.connect(func():
		if _insp_mode == "citizen":
			if _insp_cit_dest_bid > 0:
				focus_building_requested.emit(_insp_cit_dest_bid)
			return
		if _insp_mode == "building" and _inspected_id > 0:
			var bid := _inspected_id
			close_inspector()
			relocate_building_requested.emit(bid)
	)
	act.add_child(_insp_reloc)
	_insp_del = Button.new()
	_insp_del.text = "철거"
	_insp_del.custom_minimum_size = Vector2(64, 32)
	_insp_del.focus_mode = Control.FOCUS_NONE
	_style_btn(_insp_del, Color(0.70, 0.18, 0.20))
	_insp_del.pressed.connect(func():
		if _inspected_id > 0:
			if _insp_mode == "building":
				bulldoze_building_requested.emit(_inspected_id)
			elif _insp_mode == "road":
				road_bulldoze_requested.emit(_inspected_id)
			close_inspector()
	)
	act.add_child(_insp_del)

func _refresh_inspector(b: Dictionary) -> void:
	var sp: Dictionary = CitySimulation.BUILDING_SPECS[b["type"]]
	_insp_title.text = ("%s (%s)" % [b["name"], sp["name"]]) if String(b.get("name", "")) != "" else "%s  #%d" % [sp["name"], b["id"]]
	var icon := "res"
	match b["type"]:
		"res_mid": icon = "villa"
		"mixed": icon = "mixed"
		"apt_complex": icon = "complex"
		"metro_station": icon = "metro"
		"res_high": icon = "res_high"
		"com_low": icon = "com"
		"com_high": icon = "com_high"
		"office": icon = "office"
		"ind": icon = "ind"
		"wind", "solar", "coal_plant", "gas_plant", "substation": icon = "power"
		"water": icon = "water"
		"fire": icon = "fire"
		"police": icon = "police"
		"hospital": icon = "health"
		"school", "university": icon = "edu"
		"park", "plaza", "sports_park", "botanical": icon = "park"
		"landmark": icon = "landmark"
	_insp_icon.set_icon(icon, Color(0.5, 0.85, 1.0))
	var mx: int = sp.get("max_lvl", 1)
	if b["zoned"]:
		_insp_lvl.text = "%s   %d등급 / 최고 %d등급" % ["★".repeat(b["level"]) + "☆".repeat(mx - b["level"]), b["level"], mx]
		_insp_bar.visible = true
		_insp_bar.value = b["lvl_progress"] * 100.0 if b["level"] < mx else 100.0
	else:
		_insp_lvl.text = "공공 시설"
		_insp_bar.visible = false
	var status := "운영 중"
	if b["status"] == "planned": status = "사업 승인 · 착공 대기 (주거 수요 필요)"
	elif b["status"] == "building": status = "건설 중..."
	elif b["status"] == "burning": status = "화재 발생! (소방서 관할 밖)"
	elif b["status"] == "abandoned": status = "버려짐"
	var lines: Array[String] = []
	lines.append("상태: %s" % status)
	if sp["res"] > 0:
		lines.append("거주민 %d / %d명" % [b["residents"], b["cap_res"]])
	if sp["jobs"] > 0:
		lines.append("근로자 %d / %d명" % [b["jobs"] if b["zoned"] else b["cap_jobs"], b["cap_jobs"]])
	if b["zoned"]:
		lines.append("지가 %d · 행복도 %d%%" % [int(b["land_value"]), int(b["happy"] * 100.0)])
		if sp.has("far"):
			var zz := ZoneGrid.zone_of_btype(b["type"])
			var zname: String = ZoneGrid.ZONE_INFO[zz]["name"] if zz != ZoneGrid.Zone.NONE else ZoneGrid.ZONE_INFO[ZoneGrid.Zone.RES_HIGH]["name"]
			var allowed := int(float(sp["far"]) * float(b.get("far_mult", 1.0)))
			lines.append("%s · 용적률 %d%% / 허용 %d%%%s" % [zname, int(CitySimulation.far_used(b)), allowed, " (역세권 상향)" if float(b.get("far_mult", 1.0)) > 1.05 else ""])
			lines.append("높이 %dm · 약 %d층" % [int(b["h"]), maxi(1, int((float(b["h"]) - float(sp.get("h_extra", 0.0))) / CitySimulation.FLOOR_H))])
	if _sim != null and b["zoned"]:
		var ghint := _sim.level_gate_hint(b)
		if ghint != "":
			lines.append(ghint)
		var age := _sim.building_age(b)
		var yrs := float(age) / float(CitySimulation.DAYS_PER_YEAR) * CitySimulation.DEMO_SPEED
		lines.append("준공 %d년차%s" % [maxi(1, int(yrs)), " · 노후 (재건축 가능)" if age >= _sim.old_days() else ""])
		if CitySimulation.is_res_type(b["type"]):
			lines.append("집값 평당 %s만원 · 학군 %d점" % [_fmt_num(int(b.get("price", 0.0))), int(float(b.get("school_q", 0.0)) * 100.0)])
		if b.get("hagwon", false):
			lines.append("학원가 (주변 학군 상승)")
	if b["type"] == "landfill":
		lines.append("매립 용량 %d%% 사용" % int(float(b["fill_amt"]) / CitySimulation.BUILDING_SPECS["landfill"]["gar_store"] * 100.0))
	if b["status"] == "flooded":
		lines.append("침수 — 물이 빠지면 복구됩니다")
	if b["type"] == "metro_station" and _sim != null:
		var ls: Array = _sim.station_lines(b["id"])
		var names: Array[String] = []
		for l in ls:
			names.append("%s (일 %s명)" % [l["name"], _fmt_num(l["riders"])])
		lines.append("노선: %s" % (", ".join(names) if not names.is_empty() else "없음 — 지하철 노선 도구로 연결하세요"))
	if sp["pow"] > 0.0:
		lines.append("발전량 %d MW" % int(sp["pow"]))
	if sp["wat"] > 0.0:
		lines.append("취수량 %d ㎥" % int(sp["wat"]))
	if sp.has("radius"):
		lines.append("서비스 반경 %dm · 유지비 ₩%d/일" % [int(sp["radius"]), sp["upkeep"]])
	if ServiceFleet.UNITS.has(b["type"]) and _sim != null:
		var vname: String = {"fire": "소방차", "hospital": "구급차", "police": "순찰차", "landfill": "청소차", "incinerator": "청소차"}[b["type"]]
		var line := "%s %d/%d대 운행 중" % [vname, _sim.fleet.busy_units(int(b["id"])), ServiceFleet.unit_cap(_sim, b["type"])]
		if b["type"] == "fire" and int(_sim.fleet.stats["fire_resp_n"]) > 0:
			line += " · 도시 평균 출동 %d초" % int(_sim.fleet.avg("fire"))
		if b["type"] == "hospital" and int(_sim.fleet.stats["ems_resp_n"]) > 0:
			line += " · 평균 도착 %d초" % int(_sim.fleet.avg("ems"))
		lines.append(line)
	if b["type"] == "cargo_terminal":
		lines.append("화물차 %d대 운행 · 수입 물류비 -30%% · 정체 시 배송 안정" % _sim.fleet.count("cargo") if _sim != null else "")
	elif b["type"] == "cargo_rail" and _sim != null:
		lines.append("🚂 철도 화물 분담 %d%% · 도로 트럭 정체 완화 · 일 광역무역 ₩%s" % [int(round(float(_sim.state.get("freight_rail_share", 0.0)) * 100.0)), _fmt_num(int(_sim.state.get("income_trade", 0)))])
	elif b["type"] == "seaport" and _sim != null:
		lines.append("🚢 국제 컨테이너 항만 · 수입한도 +20%% · 일 광역무역 ₩%s" % _fmt_num(int(_sim.state.get("income_trade", 0))))
	elif b["type"] == "airport" and _sim != null:
		lines.append("✈️ 국제·지역공항 · 일 관광 ₩%s · 광역무역 ₩%s · 소음반경 420m" % [_fmt_num(int(_sim.state.get("income_tourism", 0))), _fmt_num(int(_sim.state.get("income_trade", 0)))])
	if _sim != null:
		var act_ev: Dictionary = _sim.state.get("active_event", {})
		if not act_ev.is_empty() and int(act_ev.get("bid", -1)) == int(b["id"]):
			lines.append("🎉 행사 진행 중: %s (남은 %d일 · 전력 +%.0fMW)" % [str(act_ev.get("title", "")), int(act_ev.get("days_left", 0)), float(act_ev.get("power_mw", 0.0))])
	if b["status"] == "burning" and _sim != null:
		lines.append("🔥 화재 진행 %d초 · %s" % [int(b["burn_t"]), "소방차 출동 중" if b.has("fire_unit") and not b.get("fire_lost", false) else "출동 가능한 소방차 없음"])
	lines.append("전력 %s · 수도 %s%s" % ["✔" if b["has_power"] else "✖ 부족", "✔" if b["has_water"] else "✖ 부족", (" · 상품 " + ("✔" if b["has_goods"] else "✖ 부족")) if CitySimulation.is_com_type(b["type"]) else ""])
	match str(b.get("util_why", "")):
		"nogrid": lines.append("⚠ 전력망 미연결 — 도로가 끊겼거나 발전소와 이어지지 않았습니다 (송전선으로 연결)")
		"pressure": lines.append("⚠ 수압 부족 — 취수장·배수지에서 관로 %.1fkm 밖 (배수지를 가까이 지으세요)" % (_sim.util.water_reach() / 1000.0))
		"nowater_net": lines.append("⚠ 상수도망 미연결 — 이 도로망에 연결된 취수장이 없습니다 (상수도관으로 연결)")
	if sp.get("reservoir", false):
		lines.append("배수지: 관로 %.1fkm까지 수압 공급 %s" % [_sim.util.water_reach() / 1000.0, "✔" if float(b.get("wd", INF)) <= 0.5 else "✖ 취수장과 이어진 상수도망이 아닙니다"])
	if float(b.get("sd", 0.0)) > _sim.util.sewer_reach() and float(CitySimulation.BUILDING_SPECS[b["type"]]["wat"]) < 0.0:
		lines.append("하수: 물재생센터 처리 구역 밖 (미처리 방류)")
	var probs: Array = b["problems"]
	if probs.has("pollution"):
		lines.append("⚠ 산업 오염 피해")
	_insp_stats.text = "\n".join(lines)
	_insp_extra.visible = true
	_insp_extra.text = "경로 숨기기" if _insp_routes_on else "통행 경로"
	_style_btn(_insp_extra, ACCENT if _insp_routes_on else BTN_BG)
	_insp_hist.visible = b["zoned"]
	_insp_hist.text = "역사 건물: %s" % ("ON" if b["historical"] else "OFF")
	_insp_hist.tooltip_text = "역사 건물로 지정하면 등급이 고정되고 버려지지 않습니다"
	var can_rel: bool = _sim != null and _sim.can_relocate(b)
	_insp_reloc.visible = can_rel
	if can_rel:
		_insp_reloc.text = "이전 ₩%s" % _fmt_num(_sim.relocate_cost(b))
	_insp_del.visible = true

# ---------------------------------------------------------------------------
# Toasts
# ---------------------------------------------------------------------------
func _on_notify(text: String, kind: String) -> void:
	if kind == "chirp" or kind == "info":
		return
	var p := _panel(Color(0.08, 0.12, 0.18, 0.95), 8, 8)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var col := Color(1.0, 0.55, 0.45) if kind == "error" else (Color(1.0, 0.85, 0.35) if kind == "milestone" else Color(1.0, 0.75, 0.40))
	var l := _label(text, 13, col)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size.x = 340
	p.add_child(l)
	_toast_box.add_child(p)
	while _toast_box.get_child_count() > 4:
		var old := _toast_box.get_child(0)
		_toast_box.remove_child(old)
		old.queue_free()
	var tw := p.create_tween()
	tw.tween_interval(3.2 if kind != "milestone" else 6.0)
	tw.tween_property(p, "modulate:a", 0.0, 0.6)
	tw.tween_callback(p.queue_free)

static func _fmt_num(n: int) -> String:
	var neg := n < 0
	var s := str(absi(n))
	var out := ""
	var cnt := 0
	for i in range(s.length() - 1, -1, -1):
		if cnt > 0 and cnt % 3 == 0:
			out = "," + out
		out = s[i] + out
		cnt += 1
	return ("-" + out) if neg else out

func _refresh_vehicle_inspector(v: Dictionary) -> void:
	if _sim == null:
		return
	var info := _sim.vehicle_summary(v)
	_insp_title.text = "%s  #%d" % [info["title"], info["id"]]
	var ic := "bus" if info["kind"] == "bus" else ("fire" if str(v.get("svc", "")) == "fire" else ("health" if str(v.get("svc", "")) == "ambulance" else ("police" if str(v.get("svc", "")) == "police" else "traffic")))
	_insp_icon.set_icon(ic, info["color"])
	_insp_lvl.text = str(info["purpose"])
	_insp_bar.visible = false
	var lines: Array[String] = []
	if str(info["origin"]) != "":
		lines.append("출발: %s" % info["origin"])
	if str(info["dest"]) != "":
		lines.append("도착: %s" % info["dest"])
	var rem_m: int = int(info.get("remain_m", info["route_m"]))
	var rem_s: String = ("%.1f km" % (float(rem_m) / 1000.0)) if rem_m >= 1000 else ("%dm" % rem_m)
	var tot_s: String = ("%.1f km" % (float(info["route_m"]) / 1000.0)) if int(info["route_m"]) >= 1000 else ("%dm" % int(info["route_m"]))
	lines.append("현재 속도: 약 %d km/h · 남은 경로 %s (전체 %s)" % [int(info["speed_kmh"]), rem_s, tot_s])
	if _insp_following:
		lines.append("카메라 추적 중 (이동/WASD·Esc로 해제)")
	_insp_stats.text = "\n".join(lines)
	_insp_extra.visible = true
	_insp_extra.text = "추적 해제" if _insp_following else "카메라 추적"
	_style_btn(_insp_extra, ACCENT if _insp_following else BTN_BG)
	_insp_hist.visible = false
	_insp_reloc.visible = false
	_insp_del.visible = false

func _refresh_citizen_inspector(p: Dictionary) -> void:
	if _sim == null:
		return
	var info := _sim.citizen_summary(p)
	_insp_title.text = "%s  (%d세)" % [str(info["name"]), int(info["age"])]
	var col: Color = info.get("color", Color(0.24, 0.94, 0.64))
	_insp_icon.set_icon("person", Color(col.r, col.g, col.b, 1.0))
	_insp_lvl.text = "%s · %s · 행복도 %d%%" % [str(info["role"]), str(info["activity"]), int(info["happiness"])]
	_insp_bar.visible = true
	_insp_bar.value = float(info["happiness"])
	var lines: Array[String] = [
		"학력: %s · 보행 속도 약 %d km/h" % [str(info["edu"]), int(info["speed_kmh"])],
		"거주지: %s" % str(info["home"]),
		"%s: %s" % ["학교" if str(info["age_group"]) == "child" else ("활동지" if str(info["age_group"]) == "elderly" else "직장"), str(info["work"])],
		"목적지: %s%s" % [str(info["dest"]), (" (약 %dm)" % int(info["dist_m"])) if int(info["dist_m"]) > 0 else ""],
		"💬 \"%s\"" % str(info["mood"])
	]
	if _insp_following:
		lines.append("카메라 추적 중 (이동/WASD·Esc로 해제)")
	_insp_stats.text = "\n".join(lines)
	_insp_extra.visible = true
	_insp_extra.text = "추적 해제" if _insp_following else "카메라 추적"
	_style_btn(_insp_extra, ACCENT if _insp_following else BTN_BG)
	_insp_cit_home_bid = int(info.get("home_bid", -1))
	_insp_cit_dest_bid = int(info.get("dest_bid", -1))
	_insp_hist.visible = _insp_cit_home_bid > 0
	if _insp_hist.visible:
		_insp_hist.text = "집 보기"
		_insp_hist.tooltip_text = "이 시민의 거주지 건물로 카메라 이동"
		_style_btn(_insp_hist, BTN_BG)
	_insp_reloc.visible = _insp_cit_dest_bid > 0 and _insp_cit_dest_bid != _insp_cit_home_bid
	if _insp_reloc.visible:
		_insp_reloc.text = "목적지 보기"
		_insp_reloc.tooltip_text = "이 시민의 목적지 건물로 카메라 이동"
		_style_btn(_insp_reloc, Color(0.16, 0.36, 0.56))
	_insp_del.visible = false

func _refresh_road_inspector(seg: Dictionary, routes_info: Dictionary) -> void:
	var sp: Dictionary = RoadNetwork.ROAD_SPECS[seg["type"]]
	_insp_title.text = "%s  #%d" % [sp["name"], int(seg["id"])]
	_insp_icon.set_icon("traffic", Color(0.5, 0.85, 1.0))
	var elev := int(seg.get("elev", 0))
	var elev_s := "교량" if seg.get("is_bridge", false) else str(RoadNetwork.ELEV_NAMES.get(elev, "지상"))
	var ow := int(seg.get("oneway", 0))
	var ow_s := "양방향" if ow == 0 else ("일방통행 (정방향)" if ow > 0 else "일방통행 (역방향)")
	var cong_pct := clampi(int(round(float(seg["congestion"]) * 100.0)), 0, 100)
	_insp_lvl.text = "%s · %s · 혼잡도 %d%%" % [elev_s, ow_s, cong_pct]
	_insp_bar.visible = true
	_insp_bar.value = cong_pct
	var c: Dictionary = routes_info.get("counts", {})
	var lines: Array[String] = [
		"길이 %dm · %d차선 · 제한속도 %d km/h" % [int(seg["length"]), int(sp["lanes"]), int(round(float(sp["speed"]) * 3.6))],
		"통과 중인 통행 경로: 총 %d건" % int(routes_info.get("total", 0)),
		"  승용차 %d · 화물 %d · 버스 %d · 공공 %d" % [int(c.get("commute", 0)), int(c.get("cargo", 0)), int(c.get("bus", 0)), int(c.get("service", 0))],
		"노선 색: 파랑(승용) · 주황(화물) · 초록(버스) · 빨강(공공)"
	]
	_insp_stats.text = "\n".join(lines)
	var can_ow: bool = int(seg["type"]) != RoadNetwork.RoadType.SIX_LANE_HIGHWAY and not bool(seg.get("regional", false))
	_insp_extra.visible = can_ow
	_insp_extra.text = "일방통행 전환"
	_style_btn(_insp_extra, BTN_BG)
	_insp_hist.visible = false
	_insp_reloc.visible = false
	_insp_del.visible = not bool(seg.get("regional", false))

# ---------------------------------------------------------------------------
# Transit Line Manager (대중교통 노선 관리, Stage 3)
# ---------------------------------------------------------------------------
func _build_transit_panel() -> void:
	_transit_panel = _panel()
	_transit_panel.set_anchors_preset(Control.PRESET_CENTER)
	_transit_panel.offset_left = -350; _transit_panel.offset_right = 350; _transit_panel.offset_top = -270; _transit_panel.offset_bottom = 260
	_transit_panel.visible = false
	_root.add_child(_reg(_transit_panel))
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 6)
	_transit_panel.add_child(vb)
	var head := HBoxContainer.new()
	vb.add_child(head)
	var t := _label("대중교통 노선 관리", 16, Color(0.55, 0.90, 0.78))
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(t)
	var x := _icon_btn("bulldoze", Vector2(28, 28), "닫기", Color(0.5, 0.16, 0.18))
	x.pressed.connect(func(): _transit_panel.visible = false)
	head.add_child(x)
	_transit_summary = _label("", 12, TEXT_DIM)
	_transit_summary.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_transit_summary.custom_minimum_size.x = 640
	vb.add_child(_transit_summary)
	var sc := ScrollContainer.new()
	sc.scroll_deadzone = 12
	sc.custom_minimum_size = Vector2(650, 410)
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	vb.add_child(sc)
	_transit_list = VBoxContainer.new()
	_transit_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_transit_list.add_theme_constant_override("separation", 6)
	sc.add_child(_transit_list)

func _refresh_transit_panel(force: bool) -> void:
	if _sim == null or _transit_panel == null:
		return
	var s := _sim.state
	var inc := int(s.get("income_transit", 0))
	var up := int(s.get("upkeep_transit", 0))
	var net := inc - up
	_transit_summary.text = "지하철 %d개 · 버스 %d개  |  일일 이용객 %s명 (분담률 %d%%)  |  운임 +₩%s · 운영비 -₩%s (순수지 %s₩%s)" % [
		_sim.metro_lines.size(), _sim.bus_lines.size(), _fmt_num(int(s.get("transit_riders", 0))),
		int(round(float(s.get("transit_share", 0.0)) * 100.0)), _fmt_num(inc), _fmt_num(up),
		"+" if net >= 0 else "-", _fmt_num(absi(net))]
	var focused := get_viewport().gui_get_focus_owner()
	if not force and _transit_ver_shown == _sim.transit_version:
		return
	if not force and focused is LineEdit and _transit_panel.is_ancestor_of(focused):
		return
	_transit_ver_shown = _sim.transit_version
	for ch in _transit_list.get_children():
		ch.queue_free()
	if _sim.metro_lines.is_empty() and _sim.bus_lines.is_empty():
		_transit_list.add_child(_label("아직 개통된 대중교통 노선이 없습니다.\n하단 「대중교통」 도구에서 버스나 지하철 노선을 개설해 보세요.", 13, TEXT_DIM))
		return
	if not _sim.metro_lines.is_empty():
		_transit_list.add_child(_label("지하철 노선 (%d)" % _sim.metro_lines.size(), 13, Color(0.45, 0.92, 0.62)))
		for l in _sim.metro_lines:
			_add_transit_row(l, true)
	if not _sim.bus_lines.is_empty():
		_transit_list.add_child(_label("시내버스 노선 (%d)" % _sim.bus_lines.size(), 13, Color(0.45, 0.76, 1.0)))
		for l in _sim.bus_lines:
			if not l.get("open", false):
				_add_transit_row(l, false)

static func _next_palette_color(cur: Color) -> Color:
	var pal := CitySimulation.LINE_PALETTE
	var best := 0
	var bd := INF
	for i in range(pal.size()):
		var c: Color = pal[i]
		var d := Vector3(c.r - cur.r, c.g - cur.g, c.b - cur.b).length_squared()
		if d < bd:
			bd = d
			best = i
	return pal[(best + 1) % pal.size()]

func _add_transit_row(l: Dictionary, is_metro: bool) -> void:
	var card := _panel(Color(0.10, 0.14, 0.21, 0.92), 8, 7)
	_transit_list.add_child(card)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	card.add_child(row)
	var lid: int = int(l["id"])
	var cbtn := Button.new()
	cbtn.custom_minimum_size = Vector2(26, 26)
	cbtn.focus_mode = Control.FOCUS_NONE
	cbtn.tooltip_text = "클릭: 노선 색상 변경"
	_style_btn(cbtn, l["color"], 13)
	cbtn.pressed.connect(func():
		var nc := _next_palette_color(l["color"])
		if is_metro:
			_sim.metro_set_color(lid, nc)
		else:
			_sim.bus_set_color(lid, nc)
		transit_changed_ui.emit()
		_refresh_transit_panel(true)
	)
	row.add_child(cbtn)
	var ed := LineEdit.new()
	ed.text = str(l["name"])
	ed.custom_minimum_size = Vector2(138, 28)
	ed.max_length = 20
	ed.tooltip_text = "노선 이름 변경 (Enter)"
	var commit_name := func(t: String):
		if is_metro:
			_sim.metro_rename_line(lid, t)
		else:
			_sim.bus_rename_line(lid, t)
		transit_changed_ui.emit()
	ed.text_submitted.connect(func(t): commit_name.call(t); ed.release_focus())
	ed.focus_exited.connect(func(): commit_name.call(ed.text))
	row.add_child(ed)
	var ln_km := (_sim.metro_line_length(l) if is_metro else float(l.get("length", 0.0))) / 1000.0
	var n_stops := (l["stations"] as Array).size() if is_metro else (l["stops"] as Array).size()
	var up := _sim.line_daily_upkeep(l, is_metro)
	var stat_s := "%s %d곳 · %.1fkm · 일 %s명 · -₩%s" % [
		"역" if is_metro else "정류장", n_stops, ln_km, _fmt_num(int(l.get("riders", 0))), _fmt_num(up)]
	if not is_metro and not l.get("ok", false):
		stat_s = "⚠ 노선 단절 · 정류장 %d곳" % n_stops
	var sl := _label(stat_s, 12, Color(1.0, 0.55, 0.45) if (not is_metro and not l.get("ok", false)) else TEXT_DIM)
	sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sl.clip_text = true
	row.add_child(sl)
	if not is_metro:
		var nb := _sim.line_bus_count(l)
		var bm := Button.new(); bm.text = "-"; bm.custom_minimum_size = Vector2(26, 26); bm.focus_mode = Control.FOCUS_NONE; _style_btn(bm, BTN_BG, 5)
		bm.tooltip_text = "배차 대수 줄이기"
		bm.pressed.connect(func():
			_sim.bus_set_count(lid, maxi(1, _sim.line_bus_count(l) - 1))
			transit_changed_ui.emit()
			_refresh_transit_panel(true))
		row.add_child(bm)
		var bl := _label("%d대" % nb, 12, Color(0.75, 0.92, 1.0))
		bl.custom_minimum_size.x = 34
		bl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		row.add_child(bl)
		var bp := Button.new(); bp.text = "+"; bp.custom_minimum_size = Vector2(26, 26); bp.focus_mode = Control.FOCUS_NONE; _style_btn(bp, BTN_BG, 5)
		bp.tooltip_text = "배차 대수 늘리기 (최대 16대)"
		bp.pressed.connect(func():
			_sim.bus_set_count(lid, mini(16, _sim.line_bus_count(l) + 1))
			transit_changed_ui.emit()
			_refresh_transit_panel(true))
		row.add_child(bp)
	var go := Button.new(); go.text = "이동"; go.custom_minimum_size = Vector2(46, 26); go.focus_mode = Control.FOCUS_NONE; _style_btn(go, Color(0.14, 0.36, 0.56), 5)
	go.pressed.connect(func():
		var pos := _sim.line_focus_pos(l, is_metro)
		_transit_panel.visible = false
		transit_line_focus_requested.emit(pos)
	)
	row.add_child(go)
	var del := Button.new(); del.text = "삭제"; del.custom_minimum_size = Vector2(46, 26); del.focus_mode = Control.FOCUS_NONE; _style_btn(del, Color(0.62, 0.16, 0.18), 5)
	del.pressed.connect(func():
		if is_metro:
			_sim.metro_delete_line(lid)
		else:
			_sim.bus_delete_line(lid)
		transit_changed_ui.emit()
		_refresh_transit_panel(true)
	)
	row.add_child(del)

func set_roads_tab(tab: int) -> void:
	_roads_tab = clampi(tab, 0, 1)

func set_park_tab(tab: int) -> void:
	_park_tab = clampi(tab, 0, 2)

# ---------------------------------------------------------------------------
# Milestone Celebration & Unlock Summary Popup (마일스톤 달성 축하 창)
# ---------------------------------------------------------------------------
func _build_milestone_popup() -> void:
	_ms_popup = _panel(Color(0.06, 0.09, 0.14, 0.96), 14, 16)
	_ms_popup.set_anchors_preset(Control.PRESET_CENTER)
	_ms_popup.offset_left = -270; _ms_popup.offset_right = 270; _ms_popup.offset_top = -225; _ms_popup.offset_bottom = 225
	_ms_popup.visible = false
	_root.add_child(_reg(_ms_popup))
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 8)
	_ms_popup.add_child(vb)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 10)
	vb.add_child(head)
	var ic := UiIcons.new()
	ic.custom_minimum_size = Vector2(36, 36)
	ic.set_icon("milestone", Color(1.0, 0.84, 0.28))
	head.add_child(ic)
	var tbox := VBoxContainer.new()
	tbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(tbox)
	_ms_pop_title = _label("도시 등급 달성!", 18, Color(1.0, 0.86, 0.30))
	tbox.add_child(_ms_pop_title)
	_ms_pop_sub = _label("", 12, Color(0.74, 0.88, 1.0))
	tbox.add_child(_ms_pop_sub)
	var x := _icon_btn("bulldoze", Vector2(28, 28), "닫기", Color(0.5, 0.16, 0.18))
	x.pressed.connect(func(): _ms_popup.visible = false)
	head.add_child(x)
	var sep := HSeparator.new()
	vb.add_child(sep)
	var sc := ScrollContainer.new()
	sc.scroll_deadzone = 12
	sc.custom_minimum_size = Vector2(490, 260)
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vb.add_child(sc)
	_ms_pop_body = VBoxContainer.new()
	_ms_pop_body.add_theme_constant_override("separation", 6)
	_ms_pop_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(_ms_pop_body)
	var foot := HBoxContainer.new()
	foot.add_theme_constant_override("separation", 8)
	foot.alignment = BoxContainer.ALIGNMENT_END
	vb.add_child(foot)
	var b_map := Button.new()
	b_map.text = "토지 매입 (M)"
	b_map.custom_minimum_size = Vector2(120, 34)
	b_map.focus_mode = Control.FOCUS_NONE
	_style_btn(b_map, Color(0.16, 0.42, 0.62), 7)
	b_map.pressed.connect(func():
		_ms_popup.visible = false
		map_mode_toggled.emit()
	)
	foot.add_child(b_map)
	var b_ok := Button.new()
	b_ok.text = "확인"
	b_ok.custom_minimum_size = Vector2(96, 34)
	b_ok.focus_mode = Control.FOCUS_NONE
	_style_btn(b_ok, ACCENT, 7)
	b_ok.pressed.connect(func(): _ms_popup.visible = false)
	foot.add_child(b_ok)

func show_milestone_popup(idx: int) -> void:
	if _sim == null or _ms_popup == null:
		return
	var u := _sim.milestone_unlocks(idx)
	_ms_pop_title.text = "★ %s 달성!" % u["name"]
	var tile_s := ""
	if int(u["now_tiles"]) > int(u["prev_tiles"]):
		tile_s = " · 토지 상한 %d → %d칸" % [int(u["prev_tiles"]), int(u["now_tiles"])]
	_ms_pop_sub.text = "인구 %s명 돌파 · 축하 지원금 +₩%s%s" % [_fmt_num(int(u["pop"])), _fmt_num(int(u["reward"])), tile_s]
	for ch in _ms_pop_body.get_children():
		_ms_pop_body.remove_child(ch)
		ch.queue_free()
	var groups := [
		["새 도로 · 교차로", u["roads"], Color(0.55, 0.88, 1.0)],
		["새 용도지역", u["zones"], Color(0.55, 0.94, 0.65)],
		["새 공공 시설 · 랜드마크", u["buildings"], Color(0.98, 0.82, 0.45)],
		["대중교통 · 시스템", u["extras"], Color(0.45, 0.92, 0.82)],
		["새 도시 정책", u["policies"], Color(0.84, 0.72, 1.0)]
	]
	var any := false
	for g in groups:
		var arr: Array = g[1]
		if arr.is_empty():
			continue
		any = true
		var card := _panel(Color(0.10, 0.14, 0.20, 0.85), 8, 8)
		_ms_pop_body.add_child(card)
		var cvb := VBoxContainer.new()
		cvb.add_theme_constant_override("separation", 3)
		card.add_child(cvb)
		cvb.add_child(_label(str(g[0]), 13, g[2]))
		var body_l := _label(" · ".join(arr), 12, Color(0.90, 0.94, 0.98))
		body_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		body_l.custom_minimum_size.x = 460
		cvb.add_child(body_l)
	if not any:
		var l := _label("새로운 도시 등급에 올랐습니다! 지원금과 확장된 토지로 도시를 더 키워 보세요.", 13, TEXT_DIM)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.custom_minimum_size.x = 460
		_ms_pop_body.add_child(l)
	_ms_popup.visible = true
	_fit_panel(_ms_popup, get_viewport().get_visible_rect().size)

# ---------------------------------------------------------------------------
# Save Backup & Restore modal (clipboard code + .mvsave files)
# ---------------------------------------------------------------------------
func _build_backup_modal() -> void:
	_backup_modal = _panel(Color(0.06, 0.09, 0.14, 0.96), 14, 16)
	_backup_modal.set_anchors_preset(Control.PRESET_CENTER)
	_backup_modal.offset_left = -280; _backup_modal.offset_right = 280; _backup_modal.offset_top = -255; _backup_modal.offset_bottom = 255
	_backup_modal.visible = false
	_root.add_child(_reg(_backup_modal))
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 8)
	_backup_modal.add_child(vb)

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 8)
	vb.add_child(head)
	var title := _label("세이브 백업 · 복원", 17, Color(0.70, 0.90, 1.0))
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	var x := _icon_btn("bulldoze", Vector2(28, 28), "닫기", Color(0.5, 0.16, 0.18))
	x.pressed.connect(hide_backup_modal)
	head.add_child(x)

	var intro := _label("앱을 삭제하거나 기기를 바꿀 때도 도시를 잃지 않도록 백업 코드나 .mvsave 파일로 저장·복원할 수 있습니다.", 11, TEXT_DIM)
	intro.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	intro.custom_minimum_size.x = 500
	vb.add_child(intro)
	vb.add_child(HSeparator.new())

	# Section 1: Clipboard backup code (works permission-free on Android & PC)
	vb.add_child(_label("1. 백업 코드 (안드로이드 · PC 공통 · 메모장/카톡에 보관 가능)", 12, Color(0.58, 0.94, 0.78)))
	_backup_code_edit = TextEdit.new()
	_backup_code_edit.custom_minimum_size = Vector2(500, 92)
	_backup_code_edit.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	_backup_code_edit.placeholder_text = "복원할 MV3D1:... 백업 코드를 여기에 붙여넣으세요"
	_backup_code_edit.add_theme_font_size_override("font_size", 11)
	var edit_sb := StyleBoxFlat.new()
	edit_sb.bg_color = Color(0.04, 0.06, 0.10, 0.95)
	edit_sb.border_color = Color(0.24, 0.34, 0.48)
	edit_sb.set_border_width_all(1)
	edit_sb.set_corner_radius_all(6)
	edit_sb.set_content_margin_all(6)
	_backup_code_edit.add_theme_stylebox_override("normal", edit_sb)
	vb.add_child(_backup_code_edit)

	var crow := HBoxContainer.new()
	crow.add_theme_constant_override("separation", 6)
	vb.add_child(crow)
	var b_copy := Button.new(); b_copy.text = "현재 도시 코드 복사"; b_copy.custom_minimum_size = Vector2(0, 32)
	b_copy.size_flags_horizontal = Control.SIZE_EXPAND_FILL; b_copy.focus_mode = Control.FOCUS_NONE
	_style_btn(b_copy, Color(0.08, 0.40, 0.30))
	b_copy.pressed.connect(func(): backup_code_copy_requested.emit())
	crow.add_child(b_copy)
	var b_paste := Button.new(); b_paste.text = "클립보드 붙여넣기"; b_paste.custom_minimum_size = Vector2(0, 32)
	b_paste.size_flags_horizontal = Control.SIZE_EXPAND_FILL; b_paste.focus_mode = Control.FOCUS_NONE
	_style_btn(b_paste, Color(0.14, 0.34, 0.52))
	b_paste.pressed.connect(func():
		var clip := DisplayServer.clipboard_get().strip_edges()
		if clip.is_empty():
			set_backup_status("클립보드가 비어 있습니다.", true)
		else:
			_backup_code_edit.text = clip
			var kb := maxi(1, int(ceil(float(clip.length()) / 1024.0)))
			var valid := clip.replace(" ", "").replace("\n", "").replace("\r", "").begins_with(SaveSystem.CODE_PREFIX)
			set_backup_status("클립보드에서 %d KB 불러옴%s — '코드로 복원'을 누르세요." % [kb, "" if valid else " (주의: MV3D1: 형식 아님)"], not valid)
	)
	crow.add_child(b_paste)
	var b_apply := Button.new(); b_apply.text = "코드로 복원"; b_apply.custom_minimum_size = Vector2(110, 32)
	b_apply.focus_mode = Control.FOCUS_NONE
	_style_btn(b_apply, ACCENT)
	b_apply.pressed.connect(func(): backup_code_import_requested.emit(_backup_code_edit.text))
	crow.add_child(b_apply)

	_backup_status = _label("", 11, Color(0.65, 0.90, 0.72))
	_backup_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_backup_status.custom_minimum_size.x = 500
	vb.add_child(_backup_status)
	vb.add_child(HSeparator.new())

	# Section 2: Backup .mvsave files
	var fhead := HBoxContainer.new()
	fhead.add_theme_constant_override("separation", 6)
	vb.add_child(fhead)
	var flbl := _label("2. 백업 파일 (.mvsave)", 12, Color(0.70, 0.88, 1.0))
	flbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	fhead.add_child(flbl)
	var b_exp := Button.new(); b_exp.text = "파일 내보내기"; b_exp.custom_minimum_size = Vector2(104, 28)
	b_exp.focus_mode = Control.FOCUS_NONE
	_style_btn(b_exp, Color(0.10, 0.36, 0.54))
	b_exp.pressed.connect(func(): backup_file_export_requested.emit())
	fhead.add_child(b_exp)
	if not _touch_ui:
		var b_browse := Button.new(); b_browse.text = "파일 선택…"; b_browse.custom_minimum_size = Vector2(92, 28)
		b_browse.focus_mode = Control.FOCUS_NONE
		_style_btn(b_browse, BTN_BG)
		b_browse.pressed.connect(func(): backup_file_import_requested.emit(""))
		fhead.add_child(b_browse)

	_backup_dir_lbl = _label("", 10, Color(0.55, 0.66, 0.78))
	_backup_dir_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_backup_dir_lbl.custom_minimum_size.x = 500
	vb.add_child(_backup_dir_lbl)

	var fsc := ScrollContainer.new()
	fsc.scroll_deadzone = 12
	fsc.custom_minimum_size = Vector2(500, 140)
	fsc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	fsc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	vb.add_child(fsc)
	_backup_file_list = VBoxContainer.new()
	_backup_file_list.add_theme_constant_override("separation", 5)
	_backup_file_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	fsc.add_child(_backup_file_list)

func show_backup_modal() -> void:
	if _backup_modal == null:
		return
	for other in [_iv_panel, _econ_panel, _ms_panel, _menu_panel, _stats_panel, _policy_panel, _transit_panel]:
		if other != null:
			other.visible = false
	set_backup_status("", false)
	refresh_backup_files()
	_backup_modal.visible = true
	_fit_panel(_backup_modal, get_viewport().get_visible_rect().size)

func hide_backup_modal() -> void:
	if _backup_modal != null:
		_backup_modal.visible = false

func set_backup_status(msg: String, is_err: bool = false) -> void:
	if _backup_status == null:
		return
	_backup_status.text = msg
	_backup_status.add_theme_color_override("font_color", Color(1.0, 0.56, 0.52) if is_err else Color(0.60, 0.94, 0.72))

func refresh_backup_files() -> void:
	if _backup_file_list == null:
		return
	if _backup_dir_lbl != null:
		_backup_dir_lbl.text = "백업 폴더: %s" % SaveSystem.backup_dir()
	for ch in _backup_file_list.get_children():
		_backup_file_list.remove_child(ch)
		ch.queue_free()
	var files := SaveSystem.list_backup_files()
	if files.is_empty():
		var empty_l := _label("저장된 .mvsave 백업 파일이 없습니다. 위 '파일 내보내기' 또는 '현재 도시 코드 복사'로 백업해 두세요.", 11, TEXT_DIM)
		empty_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		empty_l.custom_minimum_size.x = 470
		_backup_file_list.add_child(empty_l)
		return
	for item in files:
		var rec: Dictionary = item
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 6)
		_backup_file_list.add_child(row)
		var dt := Time.get_datetime_dict_from_unix_time(int(rec["saved_at"]) + 9 * 3600)
		var kb := maxi(1, int(ceil(float(int(rec["bytes"])) / 1024.0)))
		var lbl := _label("%s · 인구 %s · %d일차 (v%s · %02d/%02d %02d:%02d · %d KB)\n  %s" % [
			str(rec["city"]), _fmt_num(int(rec["population"])), int(rec["day"]),
			str(rec["version"]), int(dt["month"]), int(dt["day"]), int(dt["hour"]), int(dt["minute"]), kb,
			str(rec["name"])
		], 11, Color(0.86, 0.92, 0.98))
		lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		lbl.custom_minimum_size.x = 380
		row.add_child(lbl)
		var fpath: String = str(rec["path"])
		var br := Button.new(); br.text = "복원"; br.custom_minimum_size = Vector2(56, 30); br.focus_mode = Control.FOCUS_NONE
		_style_btn(br, Color(0.14, 0.44, 0.64))
		br.pressed.connect(func(): backup_file_import_requested.emit(fpath))
		row.add_child(br)

func _open_map_import_dialog() -> void:
	if _map_import_dialog == null:
		_map_import_dialog = FileDialog.new()
		_map_import_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
		_map_import_dialog.access = FileDialog.ACCESS_FILESYSTEM
		_map_import_dialog.title = "높이맵 PNG 또는 GeoJSON 파일 선택"
		_map_import_dialog.filters = PackedStringArray(["*.png, *.jpg, *.webp ; 높이맵 이미지", "*.geojson, *.json ; GeoJSON 도로·지구"])
		_map_import_dialog.current_dir = SaveSystem.backup_dir()
		_map_import_dialog.file_selected.connect(func(p: String): map_import_file_requested.emit(p))
		_root.add_child(_map_import_dialog)
	_map_import_dialog.popup_centered_ratio(0.72)

# ---------------------------------------------------------------------------
# City Simulator Lab 2.0 Panel (5 Tabs: What-If·대안 / 교통·첨두 / 인구·진단 / 탄소·기후 / 스트레스)
# ---------------------------------------------------------------------------
func _build_sim_panel() -> void:
	_sim_panel = _panel(Color(0.06, 0.09, 0.14, 0.95), 12, 12)
	_sim_panel.anchor_left = 0.0; _sim_panel.anchor_top = 0.0
	_sim_panel.offset_left = 14; _sim_panel.offset_top = 64; _sim_panel.offset_right = 532; _sim_panel.offset_bottom = 620
	_sim_panel.visible = false
	_root.add_child(_reg(_sim_panel))

	var root_vb := VBoxContainer.new()
	root_vb.add_theme_constant_override("separation", 6)
	_sim_panel.add_child(root_vb)

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 6)
	root_vb.add_child(head)
	var title := _label("도시 시뮬레이터 실험실 (F6)", 15, Color(0.45, 0.90, 1.0))
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	_sim_gis_btn = Button.new()
	_sim_gis_btn.text = "2D GIS"
	_sim_gis_btn.tooltip_text = "초경량 2D GIS 분석 뷰 (모바일 대도시 최적화 · 3D 건물/차량 숨김)"
	_sim_gis_btn.custom_minimum_size = Vector2(72, 26)
	_sim_gis_btn.focus_mode = Control.FOCUS_NONE
	_style_btn(_sim_gis_btn, BTN_BG, 6)
	_sim_gis_btn.pressed.connect(func():
		var on := not bool(_sim_gis_btn.get_meta("on", false))
		sim_gis_mode_toggled.emit(on)
	)
	head.add_child(_sim_gis_btn)
	var b_min := Button.new()
	b_min.text = "지도"
	b_min.tooltip_text = "패널을 미니 바로 접어 지도 전체 보기"
	b_min.custom_minimum_size = Vector2(48, 26)
	b_min.focus_mode = Control.FOCUS_NONE
	_style_btn(b_min, Color(0.16, 0.28, 0.42), 6)
	b_min.pressed.connect(func(): set_sim_minimized(true))
	head.add_child(b_min)
	var b_close := _icon_btn("bulldoze", Vector2(26, 26), "닫기", Color(0.5, 0.16, 0.18))
	b_close.pressed.connect(func(): _sim_panel.visible = false; if _sim_mini_bar != null: _sim_mini_bar.visible = false)
	head.add_child(b_close)

	# 5 Tabs
	var th := HBoxContainer.new()
	th.add_theme_constant_override("separation", 3)
	root_vb.add_child(th)
	var tab_names := ["What-If·대안", "교통·첨두", "인구·진단", "탄소·기후", "스트레스"]
	for ti in range(tab_names.size()):
		var tb := Button.new()
		tb.text = tab_names[ti]
		tb.custom_minimum_size = Vector2(0, 29)
		tb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tb.focus_mode = Control.FOCUS_NONE
		tb.add_theme_font_size_override("font_size", 11)
		_style_btn(tb, ACCENT if ti == 0 else BTN_BG, 6)
		var idx := ti
		tb.pressed.connect(func(): select_sim_tab(idx))
		th.add_child(tb)
		_sim_tab_btns.append(tb)

	# Async fast-forward / sweep progress row
	_sim_prog_box = HBoxContainer.new()
	_sim_prog_box.add_theme_constant_override("separation", 6)
	_sim_prog_box.visible = false
	root_vb.add_child(_sim_prog_box)
	_sim_prog_lbl = _label("시뮬레이션 중…", 11, Color(0.55, 0.94, 0.78))
	_sim_prog_lbl.custom_minimum_size.x = 132
	_sim_prog_box.add_child(_sim_prog_lbl)
	_sim_prog_bar = ProgressBar.new()
	_sim_prog_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_sim_prog_bar.custom_minimum_size = Vector2(0, 18)
	_sim_prog_bar.show_percentage = false
	_sim_prog_box.add_child(_sim_prog_bar)
	var b_stop := Button.new(); b_stop.text = "중단"; b_stop.custom_minimum_size = Vector2(54, 24)
	b_stop.focus_mode = Control.FOCUS_NONE
	_style_btn(b_stop, Color(0.54, 0.18, 0.18), 5)
	b_stop.pressed.connect(func(): sim_fast_forward_cancel_requested.emit())
	_sim_prog_box.add_child(b_stop)

	var sc := ScrollContainer.new()
	sc.scroll_deadzone = 12
	sc.custom_minimum_size = Vector2(490, 446)
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	root_vb.add_child(sc)
	var content_holder := VBoxContainer.new()
	content_holder.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(content_holder)

	# --- Tab 0: What-If A/B, Multi-Scenario A/B/C (B/C·NPV), Policy Sweep, Timeline & Reports ---
	var t0 := VBoxContainer.new()
	t0.add_theme_constant_override("separation", 6)
	t0.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content_holder.add_child(t0)
	_sim_tabs.append(t0)

	_sim_base_lbl = _label("기준선(Baseline)을 고정한 뒤 정책·인프라를 변경하고 고속 시뮬레이션으로 순효과(Δ)를 비교하세요.", 11, TEXT_DIM)
	_sim_base_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_sim_base_lbl.custom_minimum_size.x = 468
	t0.add_child(_sim_base_lbl)

	var r_base := HBoxContainer.new()
	r_base.add_theme_constant_override("separation", 5)
	t0.add_child(r_base)
	var b_cap := Button.new(); b_cap.text = "기준선 고정"; b_cap.custom_minimum_size = Vector2(0, 29)
	b_cap.size_flags_horizontal = Control.SIZE_EXPAND_FILL; b_cap.focus_mode = Control.FOCUS_NONE
	_style_btn(b_cap, Color(0.08, 0.44, 0.34))
	b_cap.pressed.connect(func(): sim_baseline_capture_requested.emit())
	r_base.add_child(b_cap)
	var b_rev := Button.new(); b_rev.text = "기준선 복원"; b_rev.custom_minimum_size = Vector2(0, 29)
	b_rev.size_flags_horizontal = Control.SIZE_EXPAND_FILL; b_rev.focus_mode = Control.FOCUS_NONE
	_style_btn(b_rev, Color(0.42, 0.28, 0.10))
	b_rev.pressed.connect(func(): sim_baseline_restore_requested.emit())
	r_base.add_child(b_rev)

	var r_ff := HBoxContainer.new()
	r_ff.add_theme_constant_override("separation", 5)
	t0.add_child(r_ff)
	r_ff.add_child(_label("고속 진행:", 11, Color(0.70, 0.88, 1.0)))
	for pair in [[30, "+30일"], [90, "+90일"], [180, "+6개월"], [365, "+1년"]]:
		var bf := Button.new(); bf.text = str(pair[1]); bf.custom_minimum_size = Vector2(0, 27)
		bf.size_flags_horizontal = Control.SIZE_EXPAND_FILL; bf.focus_mode = Control.FOCUS_NONE
		_style_btn(bf, Color(0.14, 0.34, 0.54))
		var dd: int = int(pair[0])
		bf.pressed.connect(func(): sim_fast_forward_requested.emit(dd))
		r_ff.add_child(bf)

	t0.add_child(_label("다중 대안(A/B/C) 비용편익(B/C · 30년 NPV) 병렬 비교", 11, Color(0.70, 0.88, 1.0)))
	var r_sc := HBoxContainer.new()
	r_sc.add_theme_constant_override("separation", 4)
	t0.add_child(r_sc)
	for sk in ["A", "B", "C"]:
		var bsc := Button.new(); bsc.text = "대안 %s 저장" % sk; bsc.custom_minimum_size = Vector2(0, 26)
		bsc.size_flags_horizontal = Control.SIZE_EXPAND_FILL; bsc.focus_mode = Control.FOCUS_NONE
		_style_btn(bsc, Color(0.16, 0.32, 0.44))
		var slot_k: String = sk
		bsc.pressed.connect(func(): sim_scenario_save_requested.emit(slot_k))
		r_sc.add_child(bsc)
	_sim_scenario_box = VBoxContainer.new()
	_sim_scenario_box.add_theme_constant_override("separation", 2)
	t0.add_child(_sim_scenario_box)

	t0.add_child(_label("1-클릭 정책 민감도 스윕 (5단계 자동 실험 · 파레토 최적점)", 11, Color(0.70, 0.88, 1.0)))
	var r_sw := HBoxContainer.new()
	r_sw.add_theme_constant_override("separation", 4)
	t0.add_child(r_sw)
	for swp in [["tax", "세율"], ["transit_fare", "요금"], ["congestion_toll", "통행료"], ["far_cap", "용적률"]]:
		var bsw := Button.new(); bsw.text = "%s 스윕" % str(swp[1]); bsw.custom_minimum_size = Vector2(0, 26)
		bsw.size_flags_horizontal = Control.SIZE_EXPAND_FILL; bsw.focus_mode = Control.FOCUS_NONE
		_style_btn(bsw, Color(0.24, 0.24, 0.44))
		var p_key: String = str(swp[0])
		bsw.pressed.connect(func(): sim_sweep_requested.emit(p_key))
		r_sw.add_child(bsw)
	_sim_sweep_box = VBoxContainer.new()
	_sim_sweep_box.add_theme_constant_override("separation", 2)
	t0.add_child(_sim_sweep_box)

	t0.add_child(_label("지도 차이(Diff) · 침수 위험 오버레이", 11, Color(0.70, 0.88, 1.0)))
	var r_diff := HBoxContainer.new()
	r_diff.add_theme_constant_override("separation", 3)
	t0.add_child(r_diff)
	for dp in [["", "끄기"], ["lv", "지가"], ["price", "집값"], ["traffic", "혼잡"], ["poll", "오염"], ["flood_risk", "침수위험"]]:
		var db := Button.new(); db.text = str(dp[1]); db.custom_minimum_size = Vector2(0, 25)
		db.size_flags_horizontal = Control.SIZE_EXPAND_FILL; db.focus_mode = Control.FOCUS_NONE
		db.add_theme_font_size_override("font_size", 11)
		var dk: String = str(dp[0])
		_style_btn(db, ACCENT if dk == "" else BTN_BG)
		db.pressed.connect(func(): sim_diff_overlay_requested.emit(dk))
		r_diff.add_child(db)
		_sim_diff_btns[dk] = db

	t0.add_child(_label("기준선 대비 지표 변화 (A/B 비교)", 12, Color(0.58, 0.94, 0.78)))
	_sim_ab_box = VBoxContainer.new()
	_sim_ab_box.add_theme_constant_override("separation", 3)
	t0.add_child(_sim_ab_box)

	t0.add_child(_label("정책 개입 타임라인 (최근 이력 · HTML 리포트에 SVG 차트 포함)", 11, Color(0.98, 0.85, 0.48)))
	_sim_timeline_box = VBoxContainer.new()
	_sim_timeline_box.add_theme_constant_override("separation", 2)
	t0.add_child(_sim_timeline_box)

	t0.add_child(HSeparator.new())
	var r_exp := HBoxContainer.new()
	r_exp.add_theme_constant_override("separation", 5)
	t0.add_child(r_exp)
	for ep in [["csv", "CSV 시계열"], ["geojson", "GeoJSON 공간"], ["html", "HTML 리포트 (SVG)"]]:
		var eb := Button.new(); eb.text = str(ep[1]); eb.custom_minimum_size = Vector2(0, 28)
		eb.size_flags_horizontal = Control.SIZE_EXPAND_FILL; eb.focus_mode = Control.FOCUS_NONE
		_style_btn(eb, Color(0.18, 0.26, 0.38))
		var ef: String = str(ep[0])
		eb.pressed.connect(func(): sim_export_report_requested.emit(ef))
		r_exp.add_child(eb)

	# --- Tab 1: Dynamic Peak OD (AM/PM/Off-Peak), HCM Intersection LOS A-F, Bottlenecks & Isochrone ---
	var t1 := VBoxContainer.new()
	t1.add_theme_constant_override("separation", 6)
	t1.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	t1.visible = false
	content_holder.add_child(t1)
	_sim_tabs.append(t1)

	var od_top := HBoxContainer.new()
	od_top.add_theme_constant_override("separation", 6)
	t1.add_child(od_top)
	var od_lbl := _label("시간대별 동적 OD · BPR 혼잡 & 교차로 LOS", 12, Color(0.70, 0.88, 1.0))
	od_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	od_top.add_child(od_lbl)
	_sim_od_btn = Button.new(); _sim_od_btn.text = "3D 욕구선 OFF"; _sim_od_btn.custom_minimum_size = Vector2(114, 27)
	_sim_od_btn.focus_mode = Control.FOCUS_NONE
	_style_btn(_sim_od_btn, BTN_BG)
	_sim_od_btn.pressed.connect(func():
		var on := not bool(_sim_od_btn.get_meta("on", false))
		sim_od_toggle_requested.emit(on)
	)
	od_top.add_child(_sim_od_btn)

	# Time-of-day selector (Daily / AM Peak / PM Peak / Off-Peak)
	var r_per := HBoxContainer.new()
	r_per.add_theme_constant_override("separation", 4)
	t1.add_child(r_per)
	for pp in [["daily", "일평균"], ["am_peak", "출근 AM"], ["pm_peak", "퇴근 PM"], ["off_peak", "비첨두"]]:
		var bp := Button.new(); bp.text = str(pp[1]); bp.custom_minimum_size = Vector2(0, 26)
		bp.size_flags_horizontal = Control.SIZE_EXPAND_FILL; bp.focus_mode = Control.FOCUS_NONE
		var pk: String = str(pp[0])
		_style_btn(bp, ACCENT if pk == "daily" else BTN_BG)
		bp.pressed.connect(func(): sim_period_changed.emit(pk))
		r_per.add_child(bp)
		_sim_period_btns[pk] = bp

	# Traffic engineering policy toggles
	var r_teng := HBoxContainer.new()
	r_teng.add_theme_constant_override("separation", 5)
	t1.add_child(r_teng)
	_sim_sig_opt_btn = Button.new(); _sim_sig_opt_btn.text = "스마트 신호 최적화: OFF"; _sim_sig_opt_btn.custom_minimum_size = Vector2(0, 26)
	_sim_sig_opt_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL; _sim_sig_opt_btn.focus_mode = Control.FOCUS_NONE
	_style_btn(_sim_sig_opt_btn, BTN_BG)
	_sim_sig_opt_btn.pressed.connect(func():
		var on := not bool(_sim_sig_opt_btn.get_meta("on", false))
		sim_traffic_control_toggled.emit("signal_opt", on)
	)
	r_teng.add_child(_sim_sig_opt_btn)
	_sim_bus_prio_btn = Button.new(); _sim_bus_prio_btn.text = "버스 우선신호: OFF"; _sim_bus_prio_btn.custom_minimum_size = Vector2(0, 26)
	_sim_bus_prio_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL; _sim_bus_prio_btn.focus_mode = Control.FOCUS_NONE
	_style_btn(_sim_bus_prio_btn, BTN_BG)
	_sim_bus_prio_btn.pressed.connect(func():
		var on := not bool(_sim_bus_prio_btn.get_meta("on", false))
		sim_traffic_control_toggled.emit("bus_priority", on)
	)
	r_teng.add_child(_sim_bus_prio_btn)

	_sim_od_summary = _label("분석 대기 중…", 11, Color(0.86, 0.94, 1.0))
	_sim_od_summary.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_sim_od_summary.custom_minimum_size.x = 468
	t1.add_child(_sim_od_summary)

	t1.add_child(_label("교차로 서비스수준 (HCM LOS A~F · 클릭 시 이동)", 12, Color(0.58, 0.90, 1.0)))
	_sim_los_summary = _label("교차로 분석 중…", 11, TEXT_DIM)
	_sim_los_summary.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_sim_los_summary.custom_minimum_size.x = 468
	t1.add_child(_sim_los_summary)
	_sim_los_box = VBoxContainer.new()
	_sim_los_box.add_theme_constant_override("separation", 3)
	t1.add_child(_sim_los_box)

	t1.add_child(_label("도로 혼잡 병목 Top 6 (클릭 시 이동)", 12, Color(1.0, 0.74, 0.45)))
	_sim_bn_box = VBoxContainer.new()
	_sim_bn_box.add_theme_constant_override("separation", 3)
	t1.add_child(_sim_bn_box)

	t1.add_child(HSeparator.new())
	t1.add_child(_label("도달권 등시선 (Isochrone) 분석 — 버튼 선택 후 지도 클릭", 12, Color(0.58, 0.94, 0.78)))
	var r_iso := HBoxContainer.new()
	r_iso.add_theme_constant_override("separation", 4)
	t1.add_child(r_iso)
	for ip in [["walk", 10.0, "도보 10분"], ["transit", 30.0, "대중교통 30분"], ["car", 30.0, "차량 30분"], ["", 0.0, "해제"]]:
		var ib := Button.new(); ib.text = str(ip[2]); ib.custom_minimum_size = Vector2(0, 27)
		ib.size_flags_horizontal = Control.SIZE_EXPAND_FILL; ib.focus_mode = Control.FOCUS_NONE
		var im: String = str(ip[0]); var imin: float = float(ip[1])
		_style_btn(ib, BTN_BG)
		ib.pressed.connect(func(): sim_isochrone_tool_requested.emit(im, imin))
		r_iso.add_child(ib)
		_sim_iso_btns[im] = ib
	_sim_iso_lbl = _label("위 수단을 선택한 뒤 지도에서 역·병원·학교 후보지를 클릭하면 도달권과 수혜 인구가 표시됩니다.", 11, TEXT_DIM)
	_sim_iso_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_sim_iso_lbl.custom_minimum_size.x = 468
	t1.add_child(_sim_iso_lbl)

	# --- Tab 2: Demographics, Income, Gentrification, AI City Audit & Explainable Factors ---
	var t2 := VBoxContainer.new()
	t2.add_theme_constant_override("separation", 6)
	t2.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	t2.visible = false
	content_holder.add_child(t2)
	_sim_tabs.append(t2)

	t2.add_child(_label("인구 코호트 (연령 피라미드) · 소득 계층 · 젠트리피케이션", 12, Color(0.58, 0.94, 0.78)))
	_sim_demo_box = VBoxContainer.new()
	_sim_demo_box.add_theme_constant_override("separation", 4)
	t2.add_child(_sim_demo_box)

	t2.add_child(HSeparator.new())
	t2.add_child(_label("AI 자동 도시 진단 · 원클릭 정책 처방전 (Top 5)", 12, Color(1.0, 0.80, 0.44)))
	_sim_audit_box = VBoxContainer.new()
	_sim_audit_box.add_theme_constant_override("separation", 5)
	t2.add_child(_sim_audit_box)

	t2.add_child(HSeparator.new())
	var fh := HBoxContainer.new()
	fh.add_theme_constant_override("separation", 6)
	t2.add_child(fh)
	fh.add_child(_label("대중교통 요금", 11, TEXT_DIM))
	_sim_fare_slider = HSlider.new()
	_sim_fare_slider.min_value = 50; _sim_fare_slider.max_value = 200; _sim_fare_slider.step = 10; _sim_fare_slider.value = 100
	_sim_fare_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL; _sim_fare_slider.custom_minimum_size = Vector2(0, 24)
	_sim_fare_slider.focus_mode = Control.FOCUS_NONE
	fh.add_child(_sim_fare_slider)
	_sim_fare_lbl = _label("100%", 11)
	_sim_fare_lbl.custom_minimum_size.x = 46
	_sim_fare_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	fh.add_child(_sim_fare_lbl)
	_sim_fare_slider.value_changed.connect(func(v: float):
		_sim_fare_lbl.text = "%d%%" % int(round(v))
		if _sim != null:
			_sim.set_transit_fare(v / 100.0)
	)
	t2.add_child(_label("지표별 인과관계 요인 분해 (Explainable Simulation)", 12, Color(0.70, 0.88, 1.0)))
	_sim_explain_box = VBoxContainer.new()
	_sim_explain_box.add_theme_constant_override("separation", 6)
	t2.add_child(_sim_explain_box)

	# --- Tab 3: Carbon Net-Zero Scorecard, 24h Energy Duck Curve & Impervious Flood Risk ---
	var t3_clim := VBoxContainer.new()
	t3_clim.add_theme_constant_override("separation", 6)
	t3_clim.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	t3_clim.visible = false
	content_holder.add_child(t3_clim)
	_sim_tabs.append(t3_clim)

	t3_clim.add_child(_label("탄소중립(Net-Zero) · 24시간 에너지 덕 커브 · 불투수 침수 위험", 12, Color(0.55, 0.95, 0.72)))
	_sim_climate_box = VBoxContainer.new()
	_sim_climate_box.add_theme_constant_override("separation", 6)
	t3_clim.add_child(_sim_climate_box)
	var b_fl_map := Button.new(); b_fl_map.text = "지도에 불투수 · 국지 침수 위험도 표시"; b_fl_map.custom_minimum_size = Vector2(0, 30)
	b_fl_map.focus_mode = Control.FOCUS_NONE
	_style_btn(b_fl_map, Color(0.14, 0.36, 0.56))
	b_fl_map.pressed.connect(func(): sim_diff_overlay_requested.emit("flood_risk"))
	t3_clim.add_child(b_fl_map)

	# --- Tab 4: Resilience Stress Test (Shock Injector) ---
	var t4 := VBoxContainer.new()
	t4.add_theme_constant_override("separation", 6)
	t4.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	t4.visible = false
	content_holder.add_child(t4)
	_sim_tabs.append(t4)

	_sim_res_lbl = _label("도시 복원력 등급: A (100.0점)", 14, Color(0.50, 0.95, 0.65))
	t4.add_child(_sim_res_lbl)
	_sim_shock_status = _label("활성 충격 없음 (정상 운영 중)", 11, TEXT_DIM)
	_sim_shock_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_sim_shock_status.custom_minimum_size.x = 468
	t4.add_child(_sim_shock_status)
	t4.add_child(HSeparator.new())
	t4.add_child(_label("충격 시나리오 주입 (Shock Injector)", 12, Color(1.0, 0.72, 0.45)))
	for sp in [
		["extreme_rain", "100년 빈도 집중호우 (+3.4m 홍수 · 배수펌프 검증)", Color(0.14, 0.34, 0.56)],
		["heatwave", "극한 폭염 · 도시열섬 14일 (냉방 전력 피크 +25~38%)", Color(0.52, 0.24, 0.12)],
		["road_closure", "최대 병목 간선도로 14일 전면 통제 (우회 교통량 검증)", Color(0.46, 0.30, 0.10)],
		["power_outage", "주력 발전소 10일 고장 (전력망 예비율 · 연쇄 정전 검증)", Color(0.48, 0.16, 0.24)],
		["aging_shock", "초저출산(0.52명) · 급속 고령화 90일 (노동력·세수 검증)", Color(0.32, 0.22, 0.48)]
	]:
		var sb := Button.new(); sb.text = str(sp[1]); sb.custom_minimum_size = Vector2(0, 34)
		sb.alignment = HORIZONTAL_ALIGNMENT_LEFT; sb.focus_mode = Control.FOCUS_NONE
		_style_btn(sb, sp[2])
		var sk: String = str(sp[0])
		sb.pressed.connect(func(): sim_shock_requested.emit(sk))
		t4.add_child(sb)
	var b_clr := Button.new(); b_clr.text = "모든 충격 해제 · 정상 복구"; b_clr.custom_minimum_size = Vector2(0, 32)
	b_clr.focus_mode = Control.FOCUS_NONE
	_style_btn(b_clr, Color(0.10, 0.40, 0.30))
	b_clr.pressed.connect(func(): sim_shock_requested.emit("clear"))
	t4.add_child(b_clr)

	# Floating compact mini-drawer (gives mobile & small screens 100% map visibility during analysis)
	_sim_mini_bar = _panel(Color(0.06, 0.09, 0.14, 0.92), 10, 8)
	_sim_mini_bar.anchor_left = 0.0; _sim_mini_bar.anchor_top = 0.0
	_sim_mini_bar.offset_left = 14; _sim_mini_bar.offset_top = 64; _sim_mini_bar.offset_right = 408; _sim_mini_bar.offset_bottom = 136
	_sim_mini_bar.visible = false
	_root.add_child(_reg(_sim_mini_bar))
	var mvb := VBoxContainer.new()
	mvb.add_theme_constant_override("separation", 4)
	_sim_mini_bar.add_child(mvb)
	var mtop := HBoxContainer.new()
	mtop.add_theme_constant_override("separation", 6)
	mvb.add_child(mtop)
	var mtitle := _label("시뮬레이터 지도 분석", 12, Color(0.45, 0.90, 1.0))
	mtitle.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mtop.add_child(mtitle)
	_sim_mini_gis_btn = Button.new(); _sim_mini_gis_btn.text = "2D GIS"; _sim_mini_gis_btn.custom_minimum_size = Vector2(68, 24)
	_sim_mini_gis_btn.focus_mode = Control.FOCUS_NONE
	_style_btn(_sim_mini_gis_btn, BTN_BG, 5)
	_sim_mini_gis_btn.pressed.connect(func():
		var on := not bool(_sim_gis_btn.get_meta("on", false))
		sim_gis_mode_toggled.emit(on)
	)
	mtop.add_child(_sim_mini_gis_btn)
	var b_exp := Button.new(); b_exp.text = "실험실 열기"; b_exp.custom_minimum_size = Vector2(84, 24)
	b_exp.focus_mode = Control.FOCUS_NONE
	_style_btn(b_exp, ACCENT, 5)
	b_exp.pressed.connect(func(): set_sim_minimized(false))
	mtop.add_child(b_exp)
	var b_mx := _icon_btn("bulldoze", Vector2(24, 24), "닫기", Color(0.5, 0.16, 0.18))
	b_mx.pressed.connect(func(): _sim_mini_bar.visible = false)
	mtop.add_child(b_mx)
	_sim_mini_lbl = _label("지도를 터치해 분석하거나 '실험실 열기'로 돌아가세요.", 11, Color(0.86, 0.93, 0.98))
	_sim_mini_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_sim_mini_lbl.custom_minimum_size.x = 368
	mvb.add_child(_sim_mini_lbl)

func select_sim_tab(idx: int) -> void:
	_sim_tab_idx = clampi(idx, 0, _sim_tabs.size() - 1)
	for i in range(_sim_tabs.size()):
		_sim_tabs[i].visible = (i == _sim_tab_idx)
		_style_btn(_sim_tab_btns[i], ACCENT if i == _sim_tab_idx else BTN_BG, 6)

func set_sim_gis_active(on: bool) -> void:
	if _sim_gis_btn != null:
		_sim_gis_btn.set_meta("on", on)
		_sim_gis_btn.text = "2D GIS ON" if on else "2D GIS"
		_style_btn(_sim_gis_btn, Color(0.08, 0.56, 0.50) if on else BTN_BG, 6)
	if _sim_mini_gis_btn != null:
		_sim_mini_gis_btn.text = "2D GIS ON" if on else "2D GIS"
		_style_btn(_sim_mini_gis_btn, Color(0.08, 0.56, 0.50) if on else BTN_BG, 5)

func set_sim_minimized(min_on: bool, summary: String = "") -> void:
	if _sim_panel == null or _sim_mini_bar == null:
		return
	_sim_panel.visible = not min_on
	_sim_mini_bar.visible = min_on
	if summary != "" and _sim_mini_lbl != null:
		_sim_mini_lbl.text = summary
	if not min_on:
		_fit_panel(_sim_panel, get_viewport().get_visible_rect().size)

func set_sim_progress(done: int, total: int) -> void:
	if _sim_prog_box == null:
		return
	var active := total > 0 and done < total
	_sim_prog_box.visible = active
	if active:
		_sim_prog_bar.max_value = float(total)
		_sim_prog_bar.value = float(done)
		_sim_prog_lbl.text = "진행 중: %d / %d일" % [done, total]
		if _sim_mini_bar != null and _sim_mini_bar.visible and _sim_mini_lbl != null:
			_sim_mini_lbl.text = "고속 시뮬레이션 진행 중: %d / %d일…" % [done, total]

func set_sim_diff_active(metric: String) -> void:
	for k in _sim_diff_btns.keys():
		_style_btn(_sim_diff_btns[k], ACCENT if str(k) == metric else BTN_BG)

func set_sim_period_active(period: String) -> void:
	for k in _sim_period_btns.keys():
		_style_btn(_sim_period_btns[k], ACCENT if str(k) == period else BTN_BG)

func set_sim_od_active(on: bool) -> void:
	if _sim_od_btn == null:
		return
	_sim_od_btn.set_meta("on", on)
	_sim_od_btn.text = "3D 욕구선 ON" if on else "3D 욕구선 OFF"
	_style_btn(_sim_od_btn, ACCENT if on else BTN_BG)

func set_sim_iso_active(mode: String) -> void:
	for k in _sim_iso_btns.keys():
		_style_btn(_sim_iso_btns[k], ACCENT if (str(k) == mode and mode != "") else BTN_BG)

func show_isochrone_result(iso: Dictionary) -> void:
	if _sim_iso_lbl == null:
		return
	if not bool(iso.get("ok", false)):
		_sim_iso_lbl.text = str(iso.get("error", "등시선 분석 실패"))
		if _sim_mini_lbl != null:
			_sim_mini_lbl.text = _sim_iso_lbl.text
		return
	var m_txt := "도보" if str(iso["mode"]) == "walk" else ("대중교통" if str(iso["mode"]) == "transit" else "차량")
	_sim_iso_lbl.text = "[%s %d분 도달권 · 최대 반경 %dm]\n• 도달 인구: %s명 (전체 %.1f%%) · 일자리: %s개 (%.1f%%)\n• 도달 시설: 학교 %d · 병원 %d · 공원 %d · 지하철역 %d" % [
		m_txt, int(iso["minutes"]), int(iso["max_radius_m"]),
		_fmt_num(int(iso["population"])), float(iso["pop_share"]) * 100.0,
		_fmt_num(int(iso["jobs"])), float(iso["jobs_share"]) * 100.0,
		int(iso["schools"]), int(iso["hospitals"]), int(iso["parks"]), int(iso["stations"])
	]
	if _sim_mini_lbl != null:
		_sim_mini_lbl.text = "%s %d분 도달권: 인구 %s명(%.0f%%) · 일자리 %s개 · 반경 %dm" % [
			m_txt, int(iso["minutes"]), _fmt_num(int(iso["population"])), float(iso["pop_share"]) * 100.0,
			_fmt_num(int(iso["jobs"])), int(iso["max_radius_m"])
		]

func _clear_box(box: Control) -> void:
	if box == null:
		return
	for ch in box.get_children():
		box.remove_child(ch); ch.queue_free()

func update_sim_panel(cmp: Dictionary, od: Dictionary, explain: Dictionary, res: Dictionary, demo: Dictionary = {}, clim: Dictionary = {}, audit: Array = []) -> void:
	if _sim_panel == null:
		return
	# --- Tab 0: What-If A/B, Multi-Scenario A/B/C, Policy Sweep & Timeline ---
	if bool(cmp.get("has_baseline", false)):
		_sim_base_lbl.text = "기준선 Day %d → 현재 Day %d (동일 시드 %d · 정책/인프라 개입 순효과 비교)" % [
			int(cmp["day_before"]), int(cmp["day_after"]), int(_sim.state.get("sim_seed", 42)) if _sim != null else 42
		]
	else:
		_sim_base_lbl.text = "기준선 미설정 — '기준선 고정' 후 정책·인프라를 변경하고 고속 진행으로 순효과와 B/C를 비교하세요."

	_clear_box(_sim_scenario_box)
	var sc_cmp: Dictionary = cmp.get("scenarios", {})
	var sc_slots: Array = sc_cmp.get("slots", [])
	var best_sl := str(sc_cmp.get("best_slot", ""))
	if sc_slots.size() <= 1:
		_sim_scenario_box.add_child(_label("정책을 달리해 '대안 A/B/C 저장'을 누르면 B/C 비율·30년 NPV가 나란히 비교됩니다.", 10, TEXT_DIM))
	else:
		for sl_v in sc_slots:
			var sl: Dictionary = sl_v
			var sk: Dictionary = sl.get("kpis", {})
			var is_best := (str(sl["slot"]) == best_sl and best_sl != "")
			var col := Color(0.45, 0.96, 0.65) if is_best else Color(0.86, 0.92, 0.98)
			var txt := "%s[%s] 인구 %s · 행복 %.1f%% · 수지 ₩%s · B/C %.2f · NPV ₩%s" % [
				"★ " if is_best else "", str(sl["slot"]), _fmt_num(int(sk.get("population", 0))),
				float(sk.get("happiness", 0.0)), _fmt_num(int(sk.get("daily_net", 0))),
				float(sl.get("bc_ratio", 1.0)), _fmt_num(int(sl.get("npv", 0)))
			]
			_sim_scenario_box.add_child(_label(txt, 10, col))

	_clear_box(_sim_sweep_box)
	var sw: Dictionary = cmp.get("last_sweep", {})
	if bool(sw.get("ok", false)):
		var b_sw: Dictionary = sw.get("best", {})
		_sim_sweep_box.add_child(_label("★ %s 파레토 최적점: %.0f%s (행복 %.1f%% · 수지 ₩%s · 최대V/C %.2f)" % [
			str(sw["label"]), float(b_sw.get("value", 0.0)), str(sw["unit"]),
			float(b_sw.get("happiness", 0.0)), _fmt_num(int(b_sw.get("daily_net", 0))), float(b_sw.get("max_vc", 0.0))
		], 11, Color(0.45, 0.96, 0.65)))
		for i in range((sw["rows"] as Array).size()):
			var sr: Dictionary = sw["rows"][i]
			var is_opt := (i == int(sw.get("best_idx", -1)))
			var tag := " [최적]" if is_opt else (" [파레토]" if bool(sr.get("pareto", false)) else "")
			_sim_sweep_box.add_child(_label("  %.0f%s → 행복 %.1f%% · 수지 ₩%s · 대중교통 %.1f%% · V/C %.2f%s" % [
				float(sr["value"]), str(sw["unit"]), float(sr["happiness"]), _fmt_num(int(sr["daily_net"])),
				float(sr["transit_share"]), float(sr["max_vc"]), tag
			], 10, Color(0.82, 0.96, 0.88) if is_opt else TEXT_DIM))

	_clear_box(_sim_ab_box)
	for r_v in cmp.get("rows", []):
		var r: Dictionary = r_v
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 4)
		_sim_ab_box.add_child(row)
		var l_name := _label(str(r["label"]), 11, TEXT_DIM)
		l_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(l_name)
		var unit := str(r["unit"])
		var b_s := ("%s%s" % [_fmt_num(int(round(float(r["before"])))), unit]) if unit in ["명", "개", "₩", "만"] else ("%.1f%s" % [float(r["before"]), unit])
		var a_s := ("%s%s" % [_fmt_num(int(round(float(r["after"])))), unit]) if unit in ["명", "개", "₩", "만"] else ("%.1f%s" % [float(r["after"]), unit])
		var l_ba := _label("%s → %s" % [b_s, a_s], 11, Color(0.88, 0.93, 0.98))
		l_ba.custom_minimum_size.x = 175
		l_ba.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		row.add_child(l_ba)
		var dv := float(r["delta"])
		var d_col := TEXT_DIM
		if str(r["status"]) == "good": d_col = Color(0.35, 0.94, 0.58)
		elif str(r["status"]) == "bad": d_col = Color(1.0, 0.45, 0.42)
		var d_str := "0" if absf(dv) < 0.05 else ("%+.0f" % dv if unit in ["명", "개", "₩", "만"] else "%+.1f" % dv)
		var l_d := _label(d_str, 11, d_col)
		l_d.custom_minimum_size.x = 76
		l_d.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		row.add_child(l_d)

	_clear_box(_sim_timeline_box)
	var ivs: Array = cmp.get("interventions", [])
	if ivs.is_empty():
		_sim_timeline_box.add_child(_label("기록된 정책 개입 없음", 10, TEXT_DIM))
	else:
		var start_i := maxi(0, ivs.size() - 5)
		for i in range(ivs.size() - 1, start_i - 1, -1):
			var iv: Dictionary = ivs[i]
			_sim_timeline_box.add_child(_label("• Day %d — %s" % [int(iv["day"]), str(iv["label"])], 10, Color(0.95, 0.88, 0.68)))

	# --- Tab 1: Peak OD, Traffic Controls, HCM LOS & Bottlenecks ---
	var osum: Dictionary = od.get("summary", {})
	set_sim_period_active(str(osum.get("period", "daily")))
	if _sim != null:
		var so := bool(_sim.state.get("signal_opt", false))
		var bp := bool(_sim.state.get("bus_priority", false))
		_sim_sig_opt_btn.set_meta("on", so)
		_sim_sig_opt_btn.text = "스마트 신호 최적화: ON" if so else "스마트 신호 최적화: OFF"
		_style_btn(_sim_sig_opt_btn, Color(0.10, 0.50, 0.36) if so else BTN_BG)
		_sim_bus_prio_btn.set_meta("on", bp)
		_sim_bus_prio_btn.text = "버스 우선신호: ON" if bp else "버스 우선신호: OFF"
		_style_btn(_sim_bus_prio_btn, Color(0.10, 0.50, 0.36) if bp else BTN_BG)
	_sim_od_summary.text = "[%s] 통근 %s명 · 승용차 %.1f%% · 버스 %.1f%% · 지하철 %.1f%%\n평균 통근 %.1f분 · 최대 V/C %.2f · 혼잡 구간 %d개" % [
		str(osum.get("period_label", "일평균")), _fmt_num(int(osum.get("total_commuters", 0))),
		float(osum.get("car_share", 0.0)) * 100.0, float(osum.get("bus_share", 0.0)) * 100.0, float(osum.get("metro_share", 0.0)) * 100.0,
		float(osum.get("avg_commute_min", 0.0)), float(osum.get("max_vc", 0.0)), int(osum.get("congested_links", 0))
	]
	var lc: Dictionary = osum.get("los_counts", {})
	_sim_los_summary.text = "평균 교차로 지체 %.1f초 · 최악 등급 LOS %s  (A:%d  B:%d  C:%d  D:%d  E:%d  F:%d)" % [
		float(osum.get("avg_junction_delay_sec", 0.0)), str(osum.get("worst_los", "A")),
		int(lc.get("A", 0)), int(lc.get("B", 0)), int(lc.get("C", 0)), int(lc.get("D", 0)), int(lc.get("E", 0)), int(lc.get("F", 0))
	]
	_clear_box(_sim_los_box)
	var juncs: Array = od.get("intersections", [])
	if juncs.is_empty():
		_sim_los_box.add_child(_label("분석된 3지 이상 교차로 없음", 11, TEXT_DIM))
	else:
		for i in range(mini(5, juncs.size())):
			var jn: Dictionary = juncs[i]
			var lg := str(jn["los"])
			var jcol := Color(0.52, 0.14, 0.14) if (lg == "F" or lg == "E") else (Color(0.42, 0.28, 0.10) if lg == "D" else BTN_BG)
			var jb := Button.new()
			jb.text = "[LOS %s] %s · 지체 %.1f초 (포화도 X=%.2f)" % [lg, str(jn["name"]), float(jn["delay_sec"]), float(jn["vc"])]
			jb.alignment = HORIZONTAL_ALIGNMENT_LEFT; jb.custom_minimum_size = Vector2(0, 25); jb.focus_mode = Control.FOCUS_NONE
			_style_btn(jb, jcol)
			var jpos: Vector3 = jn["pos"]
			jb.pressed.connect(func(): sim_focus_pos_requested.emit(jpos))
			_sim_los_box.add_child(jb)

	_clear_box(_sim_bn_box)
	var bns: Array = od.get("bottlenecks", [])
	if bns.is_empty():
		_sim_bn_box.add_child(_label("혼잡 병목 구간 없음", 11, TEXT_DIM))
	else:
		for i in range(mini(6, bns.size())):
			var bn: Dictionary = bns[i]
			var vc := float(bn["vc"])
			var col := Color(0.50, 0.14, 0.14) if (vc >= 1.0 or bool(bn.get("closed", false))) else (Color(0.42, 0.28, 0.10) if vc >= 0.7 else BTN_BG)
			var b := Button.new()
			b.text = "%d. %s · V/C %.2f (%d/%d%s)" % [
				i + 1, str(bn["name"]), vc, int(bn["volume"]), int(bn["capacity"]),
				" · 통제" if bool(bn.get("closed", false)) else ""
			]
			b.alignment = HORIZONTAL_ALIGNMENT_LEFT; b.custom_minimum_size = Vector2(0, 25); b.focus_mode = Control.FOCUS_NONE
			_style_btn(b, col)
			var pos: Vector3 = bn["pos"]
			b.pressed.connect(func(): sim_focus_pos_requested.emit(pos))
			_sim_bn_box.add_child(b)

	# --- Tab 2: Demographics, Gentrification, AI City Audit & Explainable ---
	_clear_box(_sim_demo_box)
	if not demo.is_empty():
		var dcard := _panel(Color(0.10, 0.14, 0.20, 0.86), 8, 8)
		_sim_demo_box.add_child(dcard)
		var dvb := VBoxContainer.new(); dvb.add_theme_constant_override("separation", 4); dcard.add_child(dvb)
		for row_p in demo.get("pyramid", []):
			var rh := HBoxContainer.new(); rh.add_theme_constant_override("separation", 6); dvb.add_child(rh)
			var rl := _label(str(row_p["label"]), 11, TEXT_DIM); rl.custom_minimum_size.x = 96; rh.add_child(rl)
			var pb := ProgressBar.new(); pb.max_value = 60.0; pb.value = float(row_p["pct"]); pb.show_percentage = false
			pb.size_flags_horizontal = Control.SIZE_EXPAND_FILL; pb.custom_minimum_size = Vector2(0, 12); rh.add_child(pb)
			var rv := _label("%.1f%% (%s명)" % [float(row_p["pct"]), _fmt_num(int(row_p["count"]))], 10, Color(0.88, 0.94, 1.0))
			rv.custom_minimum_size.x = 112; rv.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT; rh.add_child(rv)
		var inc: Dictionary = demo.get("income", {})
		dvb.add_child(_label("소득 3분위: 저소득 %.1f%% · 중산층 %.1f%% · 고소득 %.1f%%" % [
			float(inc.get("low_pct", 0.0)), float(inc.get("mid_pct", 0.0)), float(inc.get("high_pct", 0.0))
		], 11, Color(0.76, 0.88, 1.0)))
		dvb.add_child(_label("학교 부하 %.1f%% (%s) · 고령 의료 부하 %.1f%% (%s) · 젠트리피케이션 %.1f/100" % [
			float(demo.get("school_load_pct", 0.0)), str(demo.get("school_status", "적정")),
			float(demo.get("care_load_pct", 0.0)), str(demo.get("care_status", "적정")),
			float(demo.get("gentrification_index", 0.0))
		], 11, Color(0.98, 0.78, 0.45) if float(demo.get("gentrification_index", 0.0)) >= 50.0 else Color(0.62, 0.94, 0.78)))
		for gz in (demo.get("gentrification_zones", []) as Array).slice(0, 4):
			var gc := Color(1.0, 0.48, 0.44) if str(gz["level"]) == "위험" else (Color(0.98, 0.82, 0.42) if str(gz["level"]) == "주의" else TEXT_DIM)
			dvb.add_child(_label("  • %s: 젠트리 %.0f (%s) · 평당 %s만 · 공공임대 %d%%" % [
				str(gz["name"]), float(gz["risk"]), str(gz["level"]), _fmt_num(int(gz["avg_price"])), int(gz["public_housing_pct"])
			], 10, gc))

	_clear_box(_sim_audit_box)
	if audit.is_empty():
		_sim_audit_box.add_child(_label("현재 도시 지표가 전반적으로 균형 상태입니다.", 11, Color(0.55, 0.94, 0.72)))
	else:
		for a_v in audit:
			var a: Dictionary = a_v
			var acard := _panel(Color(0.11, 0.14, 0.21, 0.90), 8, 7)
			_sim_audit_box.add_child(acard)
			var avb := VBoxContainer.new(); avb.add_theme_constant_override("separation", 3); acard.add_child(avb)
			var ah := HBoxContainer.new(); ah.add_theme_constant_override("separation", 6); avb.add_child(ah)
			var at := _label("[%s] %s" % [str(a["domain"]), str(a["title"])], 11, Color(1.0, 0.86, 0.54))
			at.size_flags_horizontal = Control.SIZE_EXPAND_FILL; ah.add_child(at)
			var ba := Button.new(); ba.text = "처방 적용"; ba.custom_minimum_size = Vector2(72, 23); ba.focus_mode = Control.FOCUS_NONE
			_style_btn(ba, Color(0.10, 0.44, 0.34), 5)
			var aid: String = str(a["action_id"])
			ba.pressed.connect(func(): sim_audit_apply_requested.emit(aid))
			ah.add_child(ba)
			var ad := _label("%s\n기대 효과: %s (%s)" % [str(a["diagnosis"]), str(a["expected_impact"]), str(a["cost_text"])], 10, TEXT_DIM)
			ad.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART; ad.custom_minimum_size.x = 446
			avb.add_child(ad)

	if _sim != null and _sim_fare_slider != null:
		var fv := float(_sim.state.get("transit_fare", 1.0)) * 100.0
		if absf(_sim_fare_slider.value - fv) > 0.5:
			_sim_fare_slider.set_value_no_signal(fv)
		_sim_fare_lbl.text = "%d%%" % int(round(fv))
	_clear_box(_sim_explain_box)
	for grp in [
		["집값 구성 요인 (현재 %s만/평)" % _fmt_num(int(explain.get("house_price", {}).get("value", 0))), explain.get("house_price", {}).get("factors", [])],
		["행복도 구성 요인 (현재 %.1f%%)" % float(explain.get("happiness", {}).get("value", 0.0)), explain.get("happiness", {}).get("factors", [])],
		["도시 복원력 요인 (현재 %.1f점)" % float(explain.get("resilience", {}).get("value", 0.0)), explain.get("resilience", {}).get("factors", [])]
	]:
		var card := _panel(Color(0.10, 0.14, 0.20, 0.86), 8, 8)
		_sim_explain_box.add_child(card)
		var cvb := VBoxContainer.new()
		cvb.add_theme_constant_override("separation", 3)
		card.add_child(cvb)
		cvb.add_child(_label(str(grp[0]), 12, Color(0.74, 0.90, 1.0)))
		for fv2 in grp[1]:
			var f: Dictionary = fv2
			var fh2 := HBoxContainer.new()
			fh2.add_theme_constant_override("separation", 6)
			cvb.add_child(fh2)
			var fl := _label("%s (%s)" % [str(f["label"]), str(f["text"])], 11, TEXT_DIM)
			fl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			fh2.add_child(fl)
			var v := float(f["val"])
			var vc2 := Color(0.35, 0.94, 0.58) if v > 0.5 else (Color(1.0, 0.45, 0.42) if v < -0.5 else TEXT_DIM)
			var vl := _label("%+.1f" % v, 11, vc2)
			vl.custom_minimum_size.x = 52
			vl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
			fh2.add_child(vl)

	# --- Tab 3: Climate, Carbon Net-Zero & 24h Energy Duck Curve ---
	_clear_box(_sim_climate_box)
	if not clim.is_empty():
		var ccard := _panel(Color(0.10, 0.14, 0.20, 0.88), 8, 8)
		_sim_climate_box.add_child(ccard)
		var cvb := VBoxContainer.new(); cvb.add_theme_constant_override("separation", 4); ccard.add_child(cvb)
		var nz := float(clim.get("net_zero_score", 0.0))
		var gcol := Color(0.38, 0.94, 0.62) if nz >= 70.0 else (Color(0.98, 0.80, 0.36) if nz >= 48.0 else Color(1.0, 0.45, 0.42))
		cvb.add_child(_label("탄소중립 등급: %s (%.1f / 100점) · 무탄소·재생 비중 %.1f%%" % [
			str(clim.get("carbon_grade", "C")), nz, float(clim.get("renewable_pct", 0.0))
		], 13, gcol))
		cvb.add_child(_label("연간 총 배출량: %s tCO₂ (1인당 %.1ft) — 발전 %s · 교통 %s · 건물 %s" % [
			_fmt_num(int(clim.get("total_co2_t", 0))), float(clim.get("per_capita_t", 0.0)),
			_fmt_num(int(clim.get("power_co2", 0))), _fmt_num(int(clim.get("transport_co2", 0))), _fmt_num(int(clim.get("building_co2", 0)))
		], 11, Color(0.86, 0.92, 0.98)))
		cvb.add_child(_label("불투수면적 비율: %.1f%% · 국지 침수 고위험 구역: %d셀 · 연쇄 정전 위험: %.1f%%" % [
			float(clim.get("impervious_pct", 0.0)), int(clim.get("high_risk_flood_cells", 0)), float(clim.get("cascading_outage_risk_pct", 0.0))
		], 11, Color(0.98, 0.78, 0.45) if float(clim.get("impervious_pct", 0.0)) >= 65.0 else Color(0.70, 0.88, 1.0)))

		var dcard2 := _panel(Color(0.10, 0.14, 0.20, 0.88), 8, 8)
		_sim_climate_box.add_child(dcard2)
		var dvb2 := VBoxContainer.new(); dvb2.add_theme_constant_override("separation", 4); dcard2.add_child(dvb2)
		dvb2.add_child(_label("24시간 에너지 덕 커브 (순부하 피크 %.0f MW · 저녁 램프 +%.0f MW · ESS 필요 %.0f MW)" % [
			float(clim.get("peak_net_mw", 0.0)), float(clim.get("duck_ramp_mw", 0.0)), float(clim.get("ess_needed_mw", 0.0))
		], 11, Color(0.70, 0.88, 1.0)))
		var bar_row := HBoxContainer.new()
		bar_row.add_theme_constant_override("separation", 2)
		bar_row.custom_minimum_size = Vector2(0, 66)
		dvb2.add_child(bar_row)
		var peak_ref := maxf(1.0, float(clim.get("peak_net_mw", 1.0)))
		for hr in clim.get("hourly", []):
			var col_v := VBoxContainer.new()
			col_v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			col_v.alignment = BoxContainer.ALIGNMENT_END
			bar_row.add_child(col_v)
			var net_v := float(hr["net"])
			var sol_v := float(hr["solar"])
			var h_px := clampf(net_v / peak_ref * 54.0, 4.0, 54.0)
			var bar := ColorRect.new()
			bar.custom_minimum_size = Vector2(0, h_px)
			bar.color = Color(0.98, 0.56, 0.26) if int(hr["hour"]) >= 18 and int(hr["hour"]) <= 21 else (Color(0.96, 0.82, 0.30) if sol_v > 1.0 else Color(0.28, 0.72, 0.96))
			col_v.add_child(bar)
		dvb2.add_child(_label("00시 ────── 06시(주간 태양광) ────── 12시 ────── 18~21시(저녁 피크) ── 23시", 9, TEXT_DIM))

	# --- Tab 4: Resilience summary ---
	var score := float(res.get("score", 100.0))
	var rcol := Color(0.40, 0.94, 0.58) if score >= 80.0 else (Color(0.98, 0.80, 0.35) if score >= 60.0 else Color(1.0, 0.44, 0.40))
	_sim_res_lbl.text = "도시 복원력 등급: %s (%.1f / 100점)" % [str(res.get("grade", "A")), score]
	_sim_res_lbl.add_theme_color_override("font_color", rcol)
	var acts: Array = res.get("active_shocks", [])
	_sim_shock_status.text = ("활성 충격: " + " · ".join(acts)) if not acts.is_empty() else "활성 충격 없음 (정상 운영 중 · 전력 %s · 수도 %s · UHI +%.1f°C)" % [
		"안정" if bool(res.get("power_ok", true)) else "부족",
		"안정" if bool(res.get("water_ok", true)) else "부족",
		float(res.get("uhi_delta", 0.0))
	]

