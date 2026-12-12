extends Node3D

enum LightPreset { DAY, SUNSET, NIGHT, AUTO }

var sim := CitySimulation.new()
var undo := UndoStack.new(sim)   # Ctrl+Z history of player actions
var renderer: CityRenderer
var cam: SkylinesCamera
var hud: SkylinesHUD
var sun_light: DirectionalLight3D
var world_env: WorldEnvironment
var sky_mat: ShaderMaterial
var water_mat: ShaderMaterial
var terrain_mat: ShaderMaterial
var cam_attr: CameraAttributesPractical
var probe: ReflectionProbe
var _probe_timer: float = 0.0
var _probe_dirty: bool = false
var _quality: int = 2
var _map_mode: bool = false
var _cam_before_map: Array = []
var _pending_tile := Vector2i(-1, -1)
var flood_mi: MeshInstance3D
var rain_fx: CPUParticles3D
var _weather_t: float = 0.0
var tutorial: Tutorial
var _tut_t: float = 0.0
var _pending_tile_t: float = 0.0
var _autosave_t: float = 0.0
const AUTOSAVE_SECONDS: float = 300.0
const REDEVELOP_R: float = 70.0
const DISTRICT_R: float = 56.0
var _uline_a: Vector3 = Vector3.INF
var _peds_shot: bool = false   # screenshot preset: keep the camera on a walking pedestrian
var audio: GameAudio
var _shot_hover := Vector3.INF  # screenshot preset: world point the virtual mouse hovers
var _district_paint_id: int = 0
const QUALITY_NAMES := ["낮음", "중간", "높음", "최고"]
const SETTINGS_PATH := "user://settings.cfg"

var _speed_mult: float = 1.0
var _light_mode: int = LightPreset.DAY
var _vis_hours: float = 10.0
var _cloud_t: float = 0.0
var _hud_timer: float = 0.0
var _icon_timer: float = 0.0

# Tool state
var _tool: String = "inspect"   # inspect | road | zone | build | bulldoze | upgrade
var _sub: String = ""
var _road_type: int = RoadNetwork.RoadType.TWO_LANE
var _elev: int = 0
var _line_id: int = -1           # transit line being drawn (metro or bus tool)
var _curved: bool = false
var _grid_road: bool = false
var _brush: String = "fill"
var _build_yaw: float = 0.0
var _draw_has_start: bool = false
var _draw_has_mid: bool = false
var _draw_start: Vector3
var _draw_mid: Vector3
var _painting: int = 0          # 0 none, 1 paint, -1 dezone
var _bulldozing: bool = false
var _marquee_active: bool = false
var _marquee_dezone: bool = false
var _marquee_start := Vector3.INF
var _marquee_end := Vector3.INF
var _touch_pan_mode: bool = false
var _staged_active: bool = false
var _staged_pos := Vector3.INF
var _staged_hint_shown: bool = false
var _sample_h_armed: bool = false
var _last_paint_pos := Vector3(INF, 0, INF)
var _mouse_pos := Vector2.ZERO
var _pointer_is_touch: bool = false
var _has_pointer_pos: bool = false
var _active_touch_idx: int = -1
var _hover_world := Vector3.ZERO
var _hover_valid: bool = false

# Stage 3: vehicle/citizen follow-cam & traffic routes 3D overlay
var _follow_veh_id: int = -1
var _follow_ped_id: int = -1
var _route_mode: String = ""      # "" | "road" | "building" | "vehicle" | "citizen"
var _route_id: int = -1
var _route_refresh_t: float = 0.0
var _relocate_bid: int = -1

# Stage 4: terraforming, tree planting & waterfront quays
var _tf_active: bool = false
var _tf_target_h: float = 0.0
var _tf_has_target: bool = false
var _tf_timer: float = 0.0
var _quay_a: Vector3 = Vector3.INF
var _land_brush_r: float = 48.0

# Optional screenshot capture: -- --screenshot=/path.png --preset=day|closeup|sunset|satellite|night|newcity|zoning|infoview
var _shot_path: String = ""
var _shot_frames_left: int = -1
var loading: LoadingScreen
var ai_agent: CityAIAgent
var ai_panel: AiChatPanel
var mcp: McpServer
var _zones_dirty: bool = false
var _busy: bool = true        # startup or a world rebuild in progress: simulation and input paused
var _booting: bool = true
var _load_gen: int = 0
var _backup_file_dialog: FileDialog
var _backup_dialog_mode: String = ""
var sim_lab: SimLab
var _sim_diff_metric: String = ""
var _sim_od_on: bool = false
var _iso_mode: String = ""
var _iso_minutes: float = 30.0
# MV_PROFILE=1: per-section frame cost report every 5 s (--speed=N also sets the sim speed for profiling)
var _prof: bool = OS.has_environment("MV_PROFILE")
var _prof_acc: Dictionary = {}
var _prof_frames: int = 0
var _prof_t: float = 0.0

static var _cli_map_done: bool = false

func _ready() -> void:
	var t_start := Time.get_ticks_msec()
	if not _cli_map_done:
		_cli_map_done = true
		for arg in OS.get_cmdline_user_args():
			if arg.begins_with("--map="):
				TerrainField.set_map(arg.substr(6))
				if TerrainField.boot_action == "" and TerrainField.map_id != "default":
					TerrainField.boot_action = TerrainField.map_id
	_apply_ui_scale(_load_ui_size())
	get_tree().set_quit_on_go_back(false)   # Android back closes panels / opens the menu instead of killing the app
	# Loading screen takes over from the engine boot splash (same artwork); 3D is off until the world exists.
	loading = LoadingScreen.new()
	add_child(loading)
	loading.set_progress(0.02, "환경 설정 중…")
	get_viewport().disable_3d = true
	await get_tree().process_frame
	_setup_environment_and_sun()
	loading.set_progress(0.06, "지형 생성 중… (16 km × 16 km · %s)" % TerrainField.MAP_NAMES[TerrainField.map_id])
	await get_tree().process_frame
	_setup_terrain_and_water()
	var t_terrain := Time.get_ticks_msec()
	loading.set_progress(0.2, "인터페이스 준비 중…")
	await get_tree().process_frame

	renderer = CityRenderer.new()
	add_child(renderer)
	renderer.terrain_mat = terrain_mat
	_setup_reflection_probe()

	cam = SkylinesCamera.new()
	add_child(cam)
	cam.make_current()
	_setup_rain()

	hud = SkylinesHUD.new()
	add_child(hud)
	hud.setup(sim)
	sim_lab = SimLab.new()
	# AI city-planning assistant (EXAONE / Claude / GPT / Gemini): agent + chat panel
	ai_agent = CityAIAgent.new()
	add_child(ai_agent)
	ai_agent.setup(sim, self)
	ai_panel = AiChatPanel.new()
	hud.add_side_panel(ai_panel)
	ai_panel.setup(hud, ai_agent)
	hud.ai_chat_toggled.connect(func(): ai_panel.toggle(not ai_panel.visible))
	# MCP server: lets external AI apps (Claude Code/Desktop, Cursor, ...) use the same city tools
	mcp = McpServer.new()
	add_child(mcp)
	mcp.tools = CityAITools.new(sim, self)
	mcp.instructions = CityAIAgent.system_prompt()
	mcp.can_run = func() -> String: return "게임이 로딩 중입니다. 잠시 후 다시 시도하세요." if _busy else ""
	mcp.load_settings()
	mcp.apply()
	mcp.client_connected.connect(func(n): hud.toast("외부 AI 연결됨: %s (MCP)" % n))
	ai_panel.attach_mcp(mcp)
	hud.speed_changed.connect(_set_speed)
	hud.lighting_cycled.connect(_cycle_lighting)
	hud.new_city_requested.connect(func(): _start_new_city())
	hud.demo_requested.connect(func(): _start_demo())
	hud.real_city_requested.connect(func(id: String): _start_real(id))
	hud.infoview_changed.connect(_set_infoview)
	hud.tool_selected.connect(_on_tool_selected)
	hud.road_curve_changed.connect(func(c): _curved = c; _cancel_draw())
	hud.road_grid_changed.connect(func(g): _grid_road = g; _cancel_draw())
	hud.road_elev_changed.connect(func(e): _elev = e)
	hud.zone_brush_changed.connect(func(b): _brush = b; _marquee_active = false; renderer.hide_marquee_box())
	hud.touch_pan_toggled.connect(_on_touch_pan_toggled)
	hud.confirm_requested.connect(_on_touch_confirm)
	hud.touch_elev_cycled.connect(_on_touch_elev_cycled)
	hud.touch_sample_h_requested.connect(_on_touch_sample_h)
	hud.land_brush_changed.connect(func(sz): _land_brush_r = {"small": 24.0, "med": 48.0, "large": 90.0}.get(sz, 48.0))
	hud.bulldoze_building_requested.connect(func(bid):
		var bb := sim.get_building(bid)
		if not bb.is_empty():
			undo.single("건물 철거", _rect_at(bb["pos"], 30.0), func(): return sim.bulldoze_by_id(bid))
	)
	hud.undo_requested.connect(_undo)
	cam.user_panned.connect(func(): if _follow_veh_id > 0 or _follow_ped_id > 0: _stop_follow(false))
	hud.inspector_closed.connect(func(): _stop_follow(false); _clear_route_view())
	hud.building_routes_toggled.connect(func(bid, show): _set_building_routes(bid, show))
	hud.vehicle_follow_toggled.connect(func(vid, on):
		if on:
			_start_follow(vid)
		else:
			_stop_follow(false)
	)
	hud.citizen_follow_toggled.connect(func(pid, on):
		if on:
			_start_follow_citizen(pid)
		else:
			_stop_follow(false)
	)
	hud.focus_building_requested.connect(func(bid):
		var fb := sim.get_building(bid)
		if not fb.is_empty():
			_focus_event(fb["pos"], bid)
	)
	hud.road_oneway_requested.connect(func(sid):
		if not sim.roads.segments.has(sid):
			return
		var sg: Dictionary = sim.roads.segments[sid]
		undo.single("일방통행 변경", (sg["aabb"] as Rect2).grow(4.0), func(): return sim.toggle_oneway(sid))
		_after_undoable()
		if sim.roads.segments.has(sid):
			_select_road(sid)
	)
	hud.road_bulldoze_requested.connect(func(sid):
		if not sim.roads.segments.has(sid):
			return
		var sg: Dictionary = sim.roads.segments[sid]
		undo.single("도로 철거", (sg["aabb"] as Rect2).grow(30.0), func(): return sim.bulldoze_road(sid))
		_after_undoable()
		hud.close_inspector()
	)
	hud.transit_line_focus_requested.connect(func(pos):
		_stop_follow(false)
		cam.focus_on(pos, clampf(cam.distance, 240.0, 520.0))
		renderer.set_transit_overlay(true)
	)
	hud.transit_changed_ui.connect(func(): renderer.rebuild_transit(sim))
	hud.relocate_building_requested.connect(func(bid):
		var b := sim.get_building(bid)
		if sim.can_relocate(b):
			_relocate_bid = bid
			_build_yaw = float(b["yaw"])
			_on_tool_selected("relocate", str(b["type"]))
			hud.toast("%s 이전할 위치를 클릭하세요 (R: 회전 · 우클릭/Esc: 취소)" % CitySimulation.BUILDING_SPECS[b["type"]]["name"])
	)
	hud.event_clicked.connect(_focus_event)
	hud.view_preset_requested.connect(func(p):
		if p == "satellite": cam.set_satellite_overview()
		else: cam.set_downtown_view()
	)

	sim.world_changed.connect(func(): undo.clear(); hud.set_undo_available(false); _stop_follow(false); _clear_route_view(); _relocate_bid = -1; renderer.update_road_guides([]); hud.close_inspector())
	sim.world_changed.connect(_on_world_changed)
	sim.roads_changed.connect(func(): if not _busy: renderer.request_roads_rebuild(sim); _probe_dirty = true)
	sim.roads_changed.connect(func(): if not _busy: renderer.mark_lines_dirty())
	sim.building_added.connect(func(_b): _probe_dirty = true)
	sim.building_added.connect(func(b): renderer.note_building(b))
	hud.quality_changed.connect(func(q): _auto_q = false; _apply_quality(q, true))
	hud.ui_size_changed.connect(func(i): _apply_ui_scale(i); _save_setting("ui", "size", i); hud.set_ui_size_label(i))
	hud.set_ui_size_label(_load_ui_size())
	hud.cancel_requested.connect(_cancel_action)
	hud.rotate_requested.connect(func(): _build_yaw += PI * 0.25)
	hud.save_requested.connect(_save_slot)
	# sound: synthesized effects + ambience, volumes in the menu
	audio = GameAudio.new()
	add_child(audio)
	hud.audio = audio
	hud.sync_audio()
	hud.ui_clicked.connect(func(): audio.play("click"))
	undo.committed.connect(_on_action_sound)
	sim.notify.connect(func(_t, k): if k == "error": audio.play("error"))
	sim.milestone_reached.connect(func(idx):
		audio.play("milestone")
		if not _busy and not _booting:
			hud.show_milestone_popup(idx)
	)
	hud.load_requested.connect(_load_slot)
	hud.backup_file_export_requested.connect(_on_backup_file_export)
	hud.backup_file_import_requested.connect(_on_backup_file_import)
	hud.backup_code_copy_requested.connect(_on_backup_code_copy)
	hud.backup_code_import_requested.connect(_on_backup_code_import)
	hud.sim_baseline_capture_requested.connect(_on_sim_baseline_capture)
	hud.sim_baseline_restore_requested.connect(_on_sim_baseline_restore)
	hud.sim_fast_forward_requested.connect(_on_sim_fast_forward)
	hud.sim_diff_overlay_requested.connect(_on_sim_diff_overlay)
	hud.sim_od_toggle_requested.connect(_on_sim_od_toggle)
	hud.sim_isochrone_tool_requested.connect(_on_sim_iso_tool)
	hud.sim_shock_requested.connect(_on_sim_shock)
	hud.sim_export_report_requested.connect(_on_sim_export_report)
	hud.sim_focus_pos_requested.connect(func(p: Vector3): _stop_follow(false); cam.focus_on(p, 260.0))
	hud.sim_gis_mode_toggled.connect(_on_sim_gis_mode_toggled)
	hud.sim_fast_forward_cancel_requested.connect(func(): if sim_lab != null: sim_lab.cancel_fast_forward())
	hud.sim_scenario_save_requested.connect(_on_sim_scenario_save)
	hud.sim_sweep_requested.connect(_on_sim_sweep)
	hud.sim_period_changed.connect(_on_sim_period_changed)
	hud.sim_traffic_control_toggled.connect(_on_sim_traffic_control)
	hud.sim_audit_apply_requested.connect(_on_sim_audit_apply)
	hud.template_map_requested.connect(func(tid: String): _switch_map(tid, "new"))
	hud.map_import_file_requested.connect(_on_map_import_file)
	if hud._sim_panel != null:
		hud._sim_panel.visibility_changed.connect(func():
			if hud._sim_panel.visible:
				_refresh_sim_panel()
		)
	hud.map_mode_toggled.connect(func(): _set_map_mode(not _map_mode))
	hud.scenario_requested.connect(_start_scenario)
	hud.tutorial_requested.connect(_start_tutorial)
	hud.tutorial_skip.connect(func(): if tutorial != null: _advance_tutorial())
	hud.tutorial_quit.connect(func(): tutorial = null; hud.hide_tutorial())
	sim.scenario_finished.connect(func(won, text): hud.show_scenario_result(won, text))
	sim.zones_changed.connect(func(): if _map_mode: renderer.refresh_tiles(sim))
	sim.zones_changed.connect(func(): _zones_dirty = true)   # refreshed once per frame in _process
	sim.districts_changed.connect(func(): renderer.refresh_districts(sim))
	sim.utility_changed.connect(func(): if not _busy: renderer.refresh_utility(sim))
	sim.landscape_changed.connect(func(): if not _busy: renderer.rebuild_landscape(sim))
	sim.building_added.connect(func(b): if not _busy: renderer.queue_building(b))
	sim.building_updated.connect(func(b): if not _busy: renderer.queue_building(b))
	sim.building_removed.connect(func(bid): if not _busy: renderer.remove_building(bid))

	_quality = _load_quality()
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--quality="):
			_quality = clampi(int(arg.substr(10)), 0, 3)
	_apply_quality(_quality, false)
	for arg in OS.get_cmdline_user_args():
		if arg == "--notaa": get_viewport().use_taa = false
		if arg == "--novolfog": world_env.environment.volumetric_fog_enabled = false
		if arg == "--noae": cam_attr.auto_exposure_enabled = false
		if arg == "--nodof": cam_attr.dof_blur_far_enabled = false
		if arg == "--noprobe": probe.visible = false
		if arg == "--noshadow": sun_light.shadow_enabled = false
	loading.set_progress(0.24, "도시 시뮬레이션 생성 중…")
	await get_tree().process_frame
	var t_pre := Time.get_ticks_msec()
	var boot_extra := _boot_world()
	var t_sim := Time.get_ticks_msec()
	renderer.stream_focus = _stream_focus()
	await renderer.rebuild_world_async(sim, func(f: float, t: String): loading.set_progress(0.28 + 0.66 * f, t))
	if OS.has_environment("MV_PROFILE"):
		print("PROFILE pre_demo=%d sim=%d world=%d" % [t_pre - t_start, t_sim - t_pre, Time.get_ticks_msec() - t_sim])
	_apply_lighting()
	hud.refresh_telemetry(sim)
	_booting = false
	_after_boot(boot_extra)
	await _end_loading(_load_gen)
	print("STARTUP_MS terrain=%d total=%d (%s)" % [t_terrain - t_start, Time.get_ticks_msec() - t_start, GameVersion.display()])
	_parse_cli_screenshot_args()

# Builds the first city of this scene: the map's example city, a pending action from a map switch, or the demo
func _boot_world() -> Dictionary:
	var act := TerrainField.boot_action
	TerrainField.boot_action = ""
	if act.begins_with("load:"):
		var extra := {}
		var err := SaveSystem.load_into(sim, act.substr(5), extra)
		if err == "" or err == "OK_TERRAIN":
			return {"load": extra}
		act = ""
	if act.begins_with("scenario:"):
		sim.start_scenario(act.substr(9))
		return {"scenario": act.substr(9)}
	match act:
		"new", "tutorial":
			sim.new_city()
			return {"action": act}
	if RealCities.is_real():
		RealCities.build(sim)
		return {"action": "real"}
	sim.reset_and_build_demo()
	return {}

func _after_boot(extra: Dictionary) -> void:
	if extra.has("load"):
		var e: Dictionary = extra["load"]
		if e.has("cam"):
			var c: Array = e["cam"]
			cam.target = Vector3(c[0], c[1], c[2])
			cam.yaw_deg = c[3]; cam.pitch_deg = c[4]; cam.distance = c[5]
			cam.snap_immediately()
		hud.toast("불러오기 완료: %s" % sim.state["city_name"])
	elif extra.has("scenario"):
		cam.set_downtown_view()
	match str(extra.get("action", "")):
		"new":
			cam.target = Vector3(TerrainField.WORLD_CENTER - 175.0, 24.0, TerrainField.WORLD_CENTER + 200.0)
			cam.distance = 340.0
			cam.pitch_deg = 40.0
		"tutorial":
			call_deferred("_start_tutorial")
		"real":
			_real_view()

# Overview of a real-city map
# Where the camera will look once the city is shown (metropolis roads are built nearest it first)
func _stream_focus() -> Vector3:
	if RealCities.is_real():
		var v: Array = RealCities.cfg().get("view", [0, 0, 200, 48, 5200])
		var w := CityAITools.to_world(float(v[0]), float(v[1]))
		return Vector3(w.x, 0.0, w.z)
	return cam.target if cam != null else Vector3(TerrainField.WORLD_CENTER, 0.0, TerrainField.WORLD_CENTER)

func _real_view() -> void:
	var v: Array = RealCities.cfg().get("view", [0, 0, 200, 48, 5200])
	cam.target = CityAITools.to_world(float(v[0]), float(v[1])) + Vector3(0, 30, 0)
	cam.yaw_deg = float(v[2])
	cam.pitch_deg = float(v[3])
	cam.distance = float(v[4])
	cam.snap_immediately()

# Changing the terrain needs a fresh scene (terrain meshes, water, forest are built from the grid once)
func _switch_map(id: String, action: String) -> void:
	TerrainField.set_map(id)
	TerrainField.boot_action = action
	get_tree().call_deferred("reload_current_scene")

func _start_real(id: String) -> void:
	if TerrainField.map_id != id:
		_switch_map(id, "real")
	else:
		_rebuild_real()

func _rebuild_real() -> void:
	_cancel_draw()
	hud.reset_tools()
	hud.show_inspector({})
	RealCities.build(sim)
	_real_view()

func _on_world_changed() -> void:
	_probe_dirty = true
	_probe_timer = 0.5
	if _booting:
		return   # startup builds the world itself, in slices
	if sim.buildings.size() < 250:
		renderer.rebuild_world(sim)
		return
	# Big city (load, demo, scenario): rebuild behind the loading screen so the window stays responsive
	_load_gen += 1
	var g := _load_gen
	_busy = true
	loading.reset("도시 불러오는 중…")
	get_viewport().disable_3d = true
	renderer.stream_focus = _stream_focus()
	await renderer.rebuild_world_async(sim, func(f: float, t: String): loading.set_progress(0.05 + 0.9 * f, t))
	if g != _load_gen:
		return
	hud.refresh_telemetry(sim)
	await _end_loading(g)

# Turn 3D back on, let a few frames compile pipelines under the opaque overlay, then fade out.
func _end_loading(g: int) -> void:
	get_viewport().disable_3d = false
	loading.set_progress(0.97, "그래픽 준비 중…")
	for i in range(3):
		await get_tree().process_frame
	if g != _load_gen:
		return
	_busy = false
	if OS.get_cmdline_user_args().size() > 0:
		loading.visible = false   # scripted runs / screenshots: no fade
	else:
		loading.finish()

func _setup_rain() -> void:
	rain_fx = CPUParticles3D.new()
	rain_fx.name = "Rain"
	rain_fx.amount = 1600
	rain_fx.lifetime = 1.1
	rain_fx.local_coords = false
	rain_fx.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	rain_fx.emission_box_extents = Vector3(90.0, 2.0, 90.0)
	rain_fx.direction = Vector3(0.12, -1.0, 0.05)
	rain_fx.spread = 3.0
	rain_fx.gravity = Vector3(0, -30.0, 0)
	rain_fx.initial_velocity_min = 42.0
	rain_fx.initial_velocity_max = 52.0
	var drop := BoxMesh.new()
	drop.size = Vector3(0.05, 1.8, 0.05)
	var dm := StandardMaterial3D.new()
	dm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	dm.albedo_color = Color(0.78, 0.84, 0.92, 0.35)
	dm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	drop.material = dm
	rain_fx.mesh = drop
	rain_fx.emitting = false
	add_child(rain_fx)

# Weather & seasons on top of the time-of-day lighting
func _update_weather(delta: float) -> void:
	RenderingServer.global_shader_parameter_set("season", sim.season_factors())
	var lvl: float = sim.state["flood_level"]
	flood_mi.visible = lvl > 0.05
	flood_mi.position.y = lvl - 0.03
	var rain: float = sim.state["rain"]
	var cd := cam.current_distance()
	var raining := rain > 0.15 and cd < 1500.0 and not (is_mobile() and _quality == 0)
	rain_fx.emitting = raining
	if raining:
		var f := cam.global_position.lerp(cam.target, 0.65)
		rain_fx.global_position = Vector3(f.x, f.y + 45.0, f.z)
	_weather_t += delta
	if _weather_t > 0.5:
		_weather_t = 0.0
		_apply_lighting()

func _start_scenario(id: String) -> void:
	if TerrainField.map_id != "default":
		_switch_map("default", "scenario:" + id)
		return
	_cancel_draw()
	hud.reset_tools()
	hud.show_inspector({})
	tutorial = null
	hud.hide_tutorial()
	sim.start_scenario(id)
	if CitySimulation.scenario_def(id)["base"] == "new":
		cam.target = Vector3(TerrainField.WORLD_CENTER - 175.0, 24.0, TerrainField.WORLD_CENTER + 200.0)
		cam.distance = 420.0
		cam.pitch_deg = 42.0
	else:
		cam.set_downtown_view()
	hud.refresh_telemetry(sim)

func _start_tutorial() -> void:
	if TerrainField.map_id != "default":
		_switch_map("default", "tutorial")
		return
	_start_new_city()
	sim.state["treasury"] = 90000
	tutorial = Tutorial.new()
	tutorial.start(self)
	hud.show_tutorial_step(0, tutorial.steps.size(), tutorial.current())

func _advance_tutorial() -> void:
	tutorial.advance(self)
	if tutorial.finished():
		tutorial = null
		hud.hide_tutorial()
		hud.toast("튜토리얼을 마쳤습니다. 즐거운 도시 건설 되세요!")
	else:
		hud.show_tutorial_step(tutorial.idx, tutorial.steps.size(), tutorial.current())

func _start_new_city() -> void:
	if TerrainField.map_id != "default":
		_switch_map("default", "new")
		return
	_cancel_draw()
	hud.reset_tools()
	hud.show_inspector({})
	sim.new_city()
	cam.target = Vector3(TerrainField.WORLD_CENTER - 175.0, 24.0, TerrainField.WORLD_CENTER + 200.0)
	cam.distance = 340.0
	cam.pitch_deg = 40.0

func _start_demo() -> void:
	if TerrainField.map_id != "default":
		_switch_map("default", "demo")
		return
	_cancel_draw()
	hud.reset_tools()
	hud.show_inspector({})
	sim.reset_and_build_demo()
	cam.set_downtown_view()

func _set_speed(m: float) -> void:
	_speed_mult = m
	hud.set_speed_highlight(m)

func _focus_event(pos: Vector3, bid: int) -> void:
	_stop_follow(false)
	cam.focus_on(pos, 150.0)
	if bid > 0:
		var b := sim.get_building(bid)
		if not b.is_empty():
			_clear_route_view()
			hud.show_inspector(b)

func _select_vehicle(v: Dictionary) -> void:
	_stop_follow(false)
	var vid := int(v["id"])
	_route_mode = "vehicle"
	_route_id = vid
	_route_refresh_t = 0.0
	hud.show_vehicle_inspector(v, false)
	_refresh_route_view()

func _select_citizen(p: Dictionary) -> void:
	_stop_follow(false)
	var pid := int(p.get("id", -1))
	if pid <= 0:
		return
	_route_mode = "citizen"
	_route_id = pid
	_route_refresh_t = 0.0
	hud.show_citizen_inspector(p, false)
	_refresh_route_view()

func _select_road(sid: int) -> void:
	if not sim.roads.segments.has(sid):
		return
	_stop_follow(false)
	_route_mode = "road"
	_route_id = sid
	_route_refresh_t = 0.0
	var info := sim.routes_for_segment(sid)
	hud.show_road_inspector(sim.roads.segments[sid], info)
	renderer.show_routes(sim, info["trips"], sid)

func _set_building_routes(bid: int, show: bool) -> void:
	if not show:
		_clear_route_view()
		return
	_route_mode = "building"
	_route_id = bid
	_route_refresh_t = 0.0
	var info := sim.routes_for_building(bid)
	renderer.show_routes(sim, info["trips"], int(info.get("seg_id", -1)))
	if int(info["total"]) == 0:
		hud.toast("현재 이 건물 주변을 지나는 차량이 없습니다")
	elif not bool(info.get("direct", false)):
		hud.toast("인접 도로 통행 경로 %d대 표시 중" % int(info["total"]))

func _start_follow(vid: int) -> void:
	var v := sim.find_vehicle(vid)
	if v.is_empty():
		hud.toast("차량을 찾을 수 없습니다")
		hud.set_vehicle_following(false)
		return
	_follow_ped_id = -1
	_follow_veh_id = vid
	hud.set_vehicle_following(true)
	var vp := renderer.vehicle_visual_pos(sim, vid)
	if vp != Vector3.INF:
		cam.target = vp + Vector3(0, 2.0, 0)
	cam.distance = clampf(cam.distance, 35.0, 120.0)
	cam.pitch_deg = clampf(cam.pitch_deg, 18.0, 42.0)

func _start_follow_citizen(pid: int) -> void:
	var p := renderer.find_pedestrian(pid)
	if p.is_empty():
		hud.toast("시민을 찾을 수 없습니다")
		hud.set_citizen_following(false)
		return
	_follow_veh_id = -1
	_follow_ped_id = pid
	hud.set_citizen_following(true)
	var wp: Vector3 = p.get("wpos", p.get("pos", Vector3.INF))
	if wp != Vector3.INF:
		cam.target = wp + Vector3(0, 1.4, 0)
	cam.distance = clampf(cam.distance, 20.0, 65.0)
	cam.pitch_deg = clampf(cam.pitch_deg, 20.0, 42.0)

func _stop_follow(notify: bool) -> void:
	var was_veh := _follow_veh_id > 0
	var was_ped := _follow_ped_id > 0
	if not was_veh and not was_ped:
		return
	_follow_veh_id = -1
	_follow_ped_id = -1
	if was_veh:
		hud.set_vehicle_following(false)
	if was_ped:
		hud.set_citizen_following(false)
	if notify:
		hud.toast("시민 추적 해제" if was_ped else "차량 추적 해제")

func _clear_route_view() -> void:
	_route_mode = ""
	_route_id = -1
	_route_refresh_t = 0.0
	if renderer != null:
		renderer.clear_routes()

func _refresh_route_view() -> void:
	if renderer == null or _route_mode == "":
		return
	match _route_mode:
		"road":
			if not sim.roads.segments.has(_route_id):
				_clear_route_view()
				return
			var info := sim.routes_for_segment(_route_id)
			renderer.show_routes(sim, info["trips"], _route_id)
		"building":
			var b := sim.get_building(_route_id)
			if b.is_empty():
				_clear_route_view()
				return
			var info := sim.routes_for_building(_route_id)
			renderer.show_routes(sim, info["trips"], int(info.get("seg_id", -1)))
		"vehicle":
			var v := sim.find_vehicle(_route_id)
			if v.is_empty():
				_clear_route_view()
				return
			var s := sim.vehicle_summary(v)
			var path := sim.vehicle_remaining_path(v)
			renderer.show_entity_path(path["pts"], s["color"], renderer.vehicle_visual_pos(sim, _route_id), false)
		"citizen":
			var p := renderer.find_pedestrian(_route_id)
			if p.is_empty():
				_clear_route_view()
				return
			var path := sim.citizen_walking_path(p)
			renderer.show_entity_path(path["pts"], Color(0.24, 0.94, 0.64), p.get("wpos", p.get("pos", Vector3.INF)), true)

# ---------------------------------------------------------------------------
# Tools
# ---------------------------------------------------------------------------
func _on_tool_selected(tool_mode: String, sub_id: String) -> void:
	_cancel_draw()
	_finish_line()
	_tool = tool_mode
	_sub = sub_id
	_touch_pan_mode = false
	_staged_active = false
	_staged_pos = Vector3.INF
	_staged_hint_shown = false
	_sample_h_armed = false
	_marquee_active = false
	if _tool != "inspect":
		_stop_follow(false)
		_clear_route_view()
	if _tool != "relocate":
		_relocate_bid = -1
	_tf_has_target = false
	if tool_mode == "road" or tool_mode == "upgrade":
		_road_type = {
			"two_lane": RoadNetwork.RoadType.TWO_LANE,
			"four_lane": RoadNetwork.RoadType.FOUR_LANE,
			"highway": RoadNetwork.RoadType.SIX_LANE_HIGHWAY,
			"expressway": RoadNetwork.RoadType.EXPRESSWAY,
			"ramp": RoadNetwork.RoadType.RAMP,
			"bus_lane": RoadNetwork.RoadType.BUS_LANE,
			"pedestrian": RoadNetwork.RoadType.PEDESTRIAN
		}.get(sub_id, RoadNetwork.RoadType.TWO_LANE)
	cam.allow_left_pan = (_tool == "inspect") or _touch_pan_mode
	cam.allow_right_orbit = not (_tool == "zone" or _tool == "road" or _tool == "prefab" or _tool == "relocate" or _tool == "quay" or (_tool == "terraform" and _sub == "flatten") or _is_line_tool())
	renderer.update_road_preview([])
	renderer.update_road_guides([])
	renderer.set_transit_overlay(_is_line_tool() or _tool == "transit_delete" or renderer.get_info_mode() == "transit" or _map_mode)
	cam.cancel_drags()
	renderer.hide_ghost()
	renderer.hide_brush()
	renderer.hide_marquee_box()
	renderer.clear_hover(sim)
	hud.hide_tooltip()
	# Zoning grid visible whenever placing roads/zones (like classic city builders)
	var show_grid := _tool == "zone" or _tool == "road" or _tool == "prefab" or renderer.get_info_mode() == "zoning"
	renderer.set_zones_visible(show_grid, sim)
	renderer.set_district_overlay(_tool == "district", sim)
	_sync_touch_context()

func _is_touch_placement() -> bool:
	return (_pointer_is_touch or is_mobile()) and (_tool in ["build", "prefab", "complex", "newtown", "relocate"])

func _sync_touch_context() -> void:
	if hud == null:
		return
	var can_ok := false
	var ok_tip := "배치 확정"
	if _line_id >= 0:
		can_ok = true
		ok_tip = "노선 완성"
	elif _staged_active:
		can_ok = true
		ok_tip = "이 위치에 배치 확정"
	elif _tool == "road" and _draw_has_start:
		can_ok = true
		ok_tip = "도로 건설 확정"
	hud.set_touch_context(can_ok, ok_tip, _sample_h_armed)

func _on_touch_pan_toggled(on: bool) -> void:
	_touch_pan_mode = on
	_end_drag_action()
	cam.allow_left_pan = (_tool == "inspect") or _touch_pan_mode
	cam.cancel_drags()
	if _touch_pan_mode:
		hud.toast("카메라 이동 모드 — 한 손가락으로 이동 (✥ 다시 눌러 작업 복귀)")
	else:
		hud.toast("작업 모드로 복귀")

func _on_touch_elev_cycled() -> void:
	var order := [0, 1, -1]
	var idx := order.find(_elev)
	_elev = order[(idx + 1) % order.size()]
	hud.set_elev(_elev)
	hud.toast("도로 높이: %s" % RoadNetwork.ELEV_NAMES[_elev])

func _on_touch_sample_h() -> void:
	_sample_h_armed = not _sample_h_armed
	_sync_touch_context()
	if _sample_h_armed:
		hud.toast("기준 고도를 가져올 지면을 탭하세요")

func _on_touch_confirm() -> void:
	if _busy:
		return
	if _line_id >= 0:
		_finish_line()
		_sync_touch_context()
		return
	if _staged_active and _staged_pos.is_finite():
		_execute_placement(_staged_pos)
		return
	if _tool == "road" and _draw_has_start:
		_road_click()
		_sync_touch_context()

func _execute_placement(pos: Vector3) -> void:
	var placed := false
	match _tool:
		"prefab":
			var pk := _sub
			var py := _build_yaw
			var psp: Dictionary = CitySimulation.ROAD_PREFABS.get(pk, {})
			var rad: float = float(psp.get("radius", 60.0)) + 30.0
			placed = bool(undo.single("%s 건설" % str(psp.get("name", pk)), _rect_at(pos, rad), func(): return sim.place_road_prefab(pk, pos, py)))
			renderer.update_road_preview([])
		"build":
			var bt := _sub
			var by := _build_yaw
			var sp: Dictionary = CitySimulation.BUILDING_SPECS[bt]
			var bres = undo.single("%s 건설" % sp["name"], _rect_at(pos, maxf(float(sp["w"]), float(sp["d"])) + 40.0), func(): return sim.place_service(bt, pos, by), true)
			placed = (bres is Dictionary and not (bres as Dictionary).is_empty()) or (bres is bool and bool(bres))
		"relocate":
			var rbid := _relocate_bid
			var rb := sim.get_building(rbid)
			if not rb.is_empty():
				var by := _build_yaw
				var sp: Dictionary = CitySimulation.BUILDING_SPECS[rb["type"]]
				var r_pad := maxf(float(rb["w"]), float(rb["d"])) + 40.0
				var area := _rect_at(rb["pos"], r_pad).merge(_rect_at(pos, r_pad))
				var moved: bool = undo.single("%s 이전" % sp["name"], area, func(): return sim.relocate_building(rbid, pos, by), true)
				placed = moved
				if moved:
					hud.reset_tools()
		"complex":
			var cz := _sub
			var cy := _build_yaw
			var cres = undo.single("아파트 단지 계획", _rect_at(pos, 130.0), func(): return sim.place_complex(cz, pos, cy))
			placed = (cres is Dictionary and not (cres as Dictionary).is_empty()) or (cres is bool and bool(cres))
		"newtown":
			placed = sim.build_new_town(pos, _build_yaw)
			if placed:
				renderer.update_road_preview([])
	if placed:
		_staged_active = false
		_staged_pos = Vector3.INF
		renderer.hide_ghost()
	_after_undoable()
	_sync_touch_context()

func _is_line_tool() -> bool:
	return _tool == "metro" or _tool == "bus"

func _finish_line() -> void:
	if _line_id < 0:
		return
	if _tool == "metro":
		sim.metro_finish_line(_line_id)
	elif _tool == "bus":
		sim.bus_finish_line(_line_id)
	_line_id = -1
	renderer.update_road_preview([])
	renderer.rebuild_transit(sim)
	_sync_touch_context()

func _line_click(pos: Vector3) -> void:
	if _tool == "metro":
		var fresh := _line_id < 0
		if fresh:
			_line_id = sim.metro_begin_line()
		if not sim.metro_extend(_line_id, pos, _build_yaw) and fresh:
			sim.metro_delete_line(_line_id)
			_line_id = -1
	else:
		if not sim.is_unlocked_ms(CitySimulation.BUS_MS):
			sim.notify.emit("인구 %s명 달성 시 해금" % CitySimulation.MILESTONES[CitySimulation.BUS_MS]["pop"], "error")
			return
		var fresh := _line_id < 0
		if fresh:
			_line_id = sim.bus_begin_line()
		var err := sim.bus_add_stop(_line_id, pos)
		if err != "":
			sim.notify.emit(err, "error")
			if fresh:
				sim.bus_delete_line(_line_id)
				_line_id = -1
	renderer.rebuild_transit(sim)
	_sync_touch_context()

func _delete_line_at(pos: Vector3) -> void:
	var st := sim.find_station_near(pos, 30.0)
	if not st.is_empty():
		for l in sim.station_lines(st["id"]):
			sim.metro_delete_line(l["id"])
			sim.notify.emit("지하철 %s 삭제" % l["name"], "info")
	else:
		var bl := sim.find_bus_line_near(pos)
		if not bl.is_empty():
			sim.bus_delete_line(bl["id"])
	renderer.rebuild_transit(sim)

func _update_line_hover() -> void:
	var lines: Array = sim.metro_lines if _tool == "metro" else sim.bus_lines
	var l := sim.find_line(lines, _line_id) if _line_id >= 0 else {}
	var last := Vector3.INF
	if not l.is_empty():
		if _tool == "metro" and (l["stations"] as Array).size() > 0:
			last = sim.get_building(l["stations"][l["stations"].size() - 1]).get("pos", Vector3.INF)
		elif _tool == "bus" and (l["stops"] as Array).size() > 0:
			last = l["stops"][l["stops"].size() - 1]
	var cursor := _hover_world
	var tip := ""
	var touch_mode := _pointer_is_touch or is_mobile()
	if _tool == "metro":
		var st := sim.find_station_near(_hover_world)
		if not st.is_empty():
			cursor = st["pos"]
			renderer.hide_ghost()
			renderer.show_snap_marker(cursor, true)
			tip = "기존 역 선택: %s" % ", ".join(sim.station_lines(st["id"]).map(func(x): return x["name"])) if not sim.station_lines(st["id"]).is_empty() else "기존 역 선택"
		else:
			var ev := sim.evaluate_placement("metro_station", _hover_world, _build_yaw)
			renderer.show_ghost(ev, 6.0, CitySimulation.METRO_RADIUS)
			renderer.show_snap_marker(Vector3.ZERO, false)
			cursor = ev["pos"]
			tip = "새 역 건설 ₩%s%s" % [SkylinesHUD._fmt_num(CitySimulation.BUILDING_SPECS["metro_station"]["cost"]), "" if ev["valid"] else "\n✖ " + ev["reason"]]
		var head := ("%s · 역 %d개" % [l["name"], (l["stations"] as Array).size()]) if not l.is_empty() else "새 지하철 노선"
		if last != Vector3.INF:
			var dist := Vector2(last.x - cursor.x, last.z - cursor.z).length()
			tip += "\n선로 %dm · ₩%s" % [int(dist), SkylinesHUD._fmt_num(sim.metro_track_cost(last, cursor))]
		if not touch_mode:
			hud.show_tooltip("%s\n%s\n클릭: 역 추가 · 우클릭/Esc: 노선 완성" % [head, tip], _mouse_pos)
	else:
		var sn := sim.snap_bus_stop(_hover_world)
		renderer.hide_ghost()
		if sn.is_empty():
			renderer.show_snap_marker(Vector3.ZERO, false)
			if not touch_mode:
				hud.show_tooltip("보도가 있는 도로 위를 클릭해 정류장을 추가하세요", _mouse_pos)
		else:
			cursor = sn["road_pos"]
			renderer.show_snap_marker(sn["pos"], true)
			var head := ("%s · 정류장 %d곳" % [l["name"], (l["stops"] as Array).size()]) if not l.is_empty() else "새 버스 노선"
			if not touch_mode:
				hud.show_tooltip("%s\n클릭: 정류장 추가 · 우클릭/Esc: 노선 완성 (순환 운행)" % head, _mouse_pos)
	if last != Vector3.INF and cursor != Vector3.INF:
		var pts: Array[Vector3] = []
		for i in range(12):
			var p := last.lerp(cursor, float(i) / 11.0)
			p.y = TerrainField.sample_height(p.x, p.z) + 2.0
			pts.append(p)
		renderer.update_road_preview(pts, 5.0 if _tool == "metro" else 3.0, true)
	else:
		renderer.update_road_preview([])

func _cancel_draw() -> void:
	_uline_a = Vector3.INF
	_quay_a = Vector3.INF
	_tf_active = false
	_draw_has_start = false
	_draw_has_mid = false
	_painting = 0
	_bulldozing = false
	_marquee_active = false
	_staged_active = false
	_staged_pos = Vector3.INF
	_sample_h_armed = false
	if undo != null and undo.is_open():
		undo.commit()
		_after_undoable()
	if renderer != null:
		renderer.update_road_preview([])
		renderer.update_road_guides([])
		renderer.show_snap_marker(Vector3.ZERO, false)
		renderer.hide_marquee_box()
	_sync_touch_context()

func _process(delta: float) -> void:
	if TerrainField.tex_dirty:
		TerrainField.refresh_texture()
	if _busy:
		return
	if _tf_active and _tool == "terraform" and _hover_valid:
		_tf_timer += delta
		if _tf_timer >= 0.06:
			_tf_timer = 0.0
			sim.terraform(_hover_world, _land_brush_r, _sub, _tf_target_h, 1.35)
	if _peds_shot:
		for p in renderer._peds:
			if p.has("wpos") and float(p["speed"]) > 0.0:
				cam.target = (p["wpos"] as Vector3) + Vector3(0, 0.9, 0)
				cam.snap_immediately()
				break
	if _zones_dirty:
		_zones_dirty = false
		renderer.refresh_zones(sim)
	if _auto_q:
		_auto_quality_tick(delta)
	renderer.stream_focus = cam.target
	var pt := Time.get_ticks_usec()
	var p_start := pt
	var cpos := cam.global_position
	sim.pose_focus = cpos
	if audio != null:
		audio.update_ambience(cam.distance, float(sim.state["time_hours"]), clampf(float(sim.vehicles.size()) / 160.0, 0.0, 1.0), _speed_mult <= 0.0)
	var near_r := clampf((cpos.y - TerrainField.sample_height(cpos.x, cpos.z)) * 2.0 + 350.0, 450.0, 1400.0)
	sim.pose_near_r2 = near_r * near_r
	sim.step_frame(delta, _speed_mult)
	pt = _pmark("sim", pt)
	renderer.sync_vehicles(sim)
	pt = _pmark("vehicles", pt)
	if _follow_veh_id > 0:
		var fv := sim.find_vehicle(_follow_veh_id)
		if fv.is_empty():
			_stop_follow(false)
			hud.toast("차량이 목적지에 도착했습니다")
		else:
			var vp := renderer.vehicle_visual_pos(sim, _follow_veh_id)
			if vp != Vector3.INF:
				cam.target = vp + Vector3(0, 2.0, 0)
	var sel_ped_id: int = _follow_ped_id if _follow_ped_id > 0 else (_route_id if _route_mode == "citizen" else -1)
	renderer.update_ambient(delta * maxf(_speed_mult, 0.0), sim.roads, sel_ped_id)
	if _follow_ped_id > 0:
		var fp := renderer.find_pedestrian(_follow_ped_id)
		if fp.is_empty():
			_stop_follow(false)
		else:
			var wp: Vector3 = fp.get("wpos", fp.get("pos", Vector3.INF))
			if wp != Vector3.INF:
				cam.target = wp + Vector3(0, 1.4, 0)
	if _route_mode == "vehicle" and _route_id > 0:
		renderer.update_selection_ring(renderer.vehicle_visual_pos(sim, _route_id))
	elif _route_mode == "citizen" and _route_id > 0:
		var cp_sel := renderer.find_pedestrian(_route_id)
		if not cp_sel.is_empty():
			renderer.update_selection_ring(cp_sel.get("wpos", cp_sel.get("pos", Vector3.INF)))
	if _route_mode != "":
		_route_refresh_t += delta
		if _route_refresh_t >= 0.45:
			_route_refresh_t = 0.0
			_refresh_route_view()
	pt = _pmark("ambient", pt)
	_vis_hours = fmod(_vis_hours + delta * _speed_mult * 24.0 / 480.0, 24.0)
	_cloud_t += delta * 0.004 * (0.5 + _speed_mult)
	if sky_mat != null:
		sky_mat.set_shader_parameter("cloud_time", _cloud_t)
	# Cloud shadows drift across the ground in step with the sky layer
	RenderingServer.global_shader_parameter_set("cloud_offset", Vector2(_cloud_t * 0.9, _cloud_t * 0.32))
	# Reflection probe re-capture (throttled) after the skyline changes
	_probe_timer -= delta
	if _probe_dirty and _probe_timer <= 0.0 and probe != null and probe.visible:
		_probe_dirty = false
		_probe_timer = 20.0
		probe.max_distance = 2600.0 if probe.max_distance < 2600.0 else 2599.0
	if _light_mode == LightPreset.AUTO:
		_apply_lighting()

	# Dynamic shadow range & depth-of-field follow the zoom level for crisp close-ups
	var cd := cam.current_distance()
	if sun_light.shadow_enabled:
		sun_light.directional_shadow_max_distance = clampf(cd * 2.6, 320.0, maxf(320.0, _shadow_cap))
	# Thin the depth fog when zoomed out over the whole region
	var pm_f := clampf((float(sim.state["pm25"]) - 25.0) / 60.0, 0.0, 1.0)
	world_env.environment.fog_density = (0.00006 if _quality >= 2 else 0.00011) * clampf(1800.0 / maxf(cd, 1.0), 0.25, 1.0) \
		* (1.0 + 3.0 * pm_f + 1.5 * float(sim.state["rain"]))
	_update_weather(delta)
	cam_attr.dof_blur_far_distance = cd * 2.4 + 260.0
	cam_attr.dof_blur_far_transition = cd * 1.8 + 200.0

	pt = _pmark("env", pt)
	_hud_timer += delta
	if _hud_timer >= 0.2:
		_hud_timer = 0.0
		hud.refresh_telemetry(sim)
	pt = _pmark("hud", pt)
	_icon_timer += delta
	if _icon_timer >= 1.0:
		_icon_timer = 0.0
		renderer.rebuild_transit(sim)
		pt = _pmark("1s_transit", pt)
		renderer.refresh_road_flags(sim)
		pt = _pmark("1s_roadflags", pt)
		renderer.refresh_icons(sim)
		pt = _pmark("1s_icons", pt)
		renderer.refresh_infoview(sim)
		pt = _pmark("1s_infoview", pt)
		renderer.refresh_zones(sim)
		pt = _pmark("1s_zones", pt)

	_update_hover()
	pt = _pmark("hover", pt)
	if _drawprobe_i >= 0:
		_drawprobe_step()
	if _prof:
		_prof_acc["~max_dt"] = maxi(int(_prof_acc.get("~max_dt", 0)), int(delta * 1000000.0))
		_prof_acc["builds"] = int(_prof_acc.get("builds", 0)) + renderer.flush_usec
		_prof_acc["~max_frame"] = maxi(int(_prof_acc.get("~max_frame", 0)), Time.get_ticks_usec() - p_start + renderer.flush_usec)
		_prof_acc["~max_sim"] = maxi(int(_prof_acc.get("~max_sim", 0)), int(_prof_acc.get("sim", 0)) - int(_prof_acc.get("~sim_prev", 0)))
		_prof_acc["~sim_prev"] = int(_prof_acc.get("sim", 0))
		_prof_report(delta)
	if tutorial != null:
		_tut_t += delta
		if _tut_t > 0.3:
			_tut_t = 0.0
			if tutorial.check(self):
				_advance_tutorial()
	_pending_tile_t -= delta
	if _speed_mult > 0.0:
		_autosave_t += delta
		if _autosave_t >= AUTOSAVE_SECONDS:
			_autosave_t = 0.0
			_save_slot(SaveSystem.AUTO, true)

	if _shot_frames_left > 0:
		_shot_frames_left -= 1
		if _shot_frames_left == 1 and renderer.roads_rebuild_pending():
			# scripted screenshots: finish the streamed road areas first, a slice per frame (one giant upload
			# overwhelms software renderers)
			renderer.flush_all_road_areas(96)
			_shot_frames_left = 2
		elif _shot_frames_left == 1 and (renderer.pending_builds() > 0 or renderer.pending_shadow_cells() > 0):
			# scripted screenshots: finish queued building meshes first
			renderer.flush_build_queue(true)
			renderer.flush_shadow_proxies(true)
			_shot_frames_left = 4
		if _shot_frames_left == 0:
			var img := get_viewport().get_texture().get_image()
			var err := img.save_png(_shot_path)
			print("GODOT_SCREENSHOT_SAVED: ", _shot_path, " err=", err)
			var st: Dictionary = sim.state
			print("STATS pop=%d jobs=%d bld=%d power=%.0f/%.0f water=%.0f/%.0f dR=%.2f dC=%.2f dI=%.2f dO=%.2f net=%d happy=%.2f cells=%d veh=%d" % [st["population"], st["total_jobs"], sim.buildings.size(), st["power_use"], st["power_prod"], st["water_use"], st["water_prod"], st["demand_r"], st["demand_c"], st["demand_i"], st["demand_o"], st["daily_net"], st["happiness"], sim.zones.cells.size(), sim.vehicles.size()])
			get_tree().quit(0)

# --drawprobe: hide one renderer layer at a time and print the frame's draw calls (profiling aid)
var _drawprobe_i: int = -1
var _drawprobe_f: int = 0
const DRAWPROBE := ["", "ForestRoot", "BuildingsRoot", "RoadsRoot", "labels", "shadows_off", ""]
func _drawprobe_set(nm: String, on: bool) -> void:
	if nm == "labels":
		for l in renderer.find_children("*", "Label3D", true, false):
			(l as Node3D).visible = on
	elif nm == "shadows_off":
		sun_light.shadow_enabled = on
	elif nm != "" and renderer.has_node(nm):
		(renderer.get_node(nm) as Node3D).visible = on

func _drawprobe_step() -> void:
	_drawprobe_f += 1
	if _drawprobe_f < 6:
		return
	_drawprobe_f = 0
	var nm: String = DRAWPROBE[_drawprobe_i]
	print("DRAWPROBE hide=%s draws=%d objs=%d prims=%dk" % [nm if nm != "" else "-",
		RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
		RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_OBJECTS_IN_FRAME),
		RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME) / 1000])
	_drawprobe_set(nm, true)
	_drawprobe_i += 1
	if _drawprobe_i >= DRAWPROBE.size():
		_drawprobe_i = -1
		get_tree().quit(0)
		return
	_drawprobe_set(DRAWPROBE[_drawprobe_i], false)

func _pmark(key: String, t0: int) -> int:
	if not _prof:
		return t0
	var now := Time.get_ticks_usec()
	_prof_acc[key] = int(_prof_acc.get(key, 0)) + (now - t0)
	return now

func _prof_report(delta: float) -> void:
	_prof_frames += 1
	_prof_t += delta
	if _prof_t < 5.0:
		return
	var parts: Array[String] = []
	var total := 0
	for k in _prof_acc.keys():
		if String(k).begins_with("~"):
			continue
		total += int(_prof_acc[k])
		parts.append("%s=%.2f" % [k, float(_prof_acc[k]) / 1000.0 / float(_prof_frames)])
	parts.append("MAXframe=%.0f MAXsim=%.0f MAXdelta=%.0f" % [float(_prof_acc.get("~max_frame", 0)) / 1000.0, float(_prof_acc.get("~max_sim", 0)) / 1000.0, float(_prof_acc.get("~max_dt", 0)) / 1000.0])
	print("PERF fps=%.1f script_ms/frame=%.2f [%s] | draws=%d objs=%d prims=%dk nodes=%d proc_ms=%.1f vram=%dMB veh=%d bld=%d pop=%d" % [
		float(_prof_frames) / _prof_t, float(total) / 1000.0 / float(_prof_frames), " ".join(parts),
		RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
		RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_OBJECTS_IN_FRAME),
		RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME) / 1000,
		int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)), Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0,
		int(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_VIDEO_MEM_USED) / 1048576), sim.vehicles.size(), sim.buildings.size(), int(sim.state["population"])])
	var whys := {}
	for k in renderer.prof_add.keys():
		if String(k).begins_with("why_"):
			whys[k] = renderer.prof_add[k]
			renderer.prof_add.erase(k)
	print("REBUILD_WHY ", whys)
	_prof_acc.clear()
	_prof_frames = 0
	_prof_t = 0.0
	if not has_meta("prof_geo"):
		set_meta("prof_geo", true)
		var rep: Array[String] = []
		for child in renderer.get_children():
			var c := {"gi": 0, "surf": 0, "shadow_surf": 0, "mm_inst": 0, "label": 0}
			_prof_geo(child, c)
			if c["gi"] > 0:
				rep.append("%s: gi=%d surf=%d shadow_surf=%d mm_inst=%d label3d=%d" % [child.name, c["gi"], c["surf"], c["shadow_surf"], c["mm_inst"], c["label"]])
		print("GEO ", " | ".join(rep))

func _prof_geo(n: Node, c: Dictionary) -> void:
	if n is GeometryInstance3D and (n as Node3D).is_visible_in_tree():
		c["gi"] += 1
		var s := 1
		if n is MeshInstance3D and (n as MeshInstance3D).mesh != null:
			s = (n as MeshInstance3D).mesh.get_surface_count()
		elif n is MultiMeshInstance3D and (n as MultiMeshInstance3D).multimesh != null and (n as MultiMeshInstance3D).multimesh.mesh != null:
			s = (n as MultiMeshInstance3D).multimesh.mesh.get_surface_count()
			c["mm_inst"] += (n as MultiMeshInstance3D).multimesh.visible_instance_count if (n as MultiMeshInstance3D).multimesh.visible_instance_count >= 0 else (n as MultiMeshInstance3D).multimesh.instance_count
		if n is Label3D:
			c["label"] += 1
		c["surf"] += s
		if (n as GeometryInstance3D).cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
			c["shadow_surf"] += s
	for ch in n.get_children():
		_prof_geo(ch, c)

func _update_hover() -> void:
	if _shot_hover != Vector3.INF:
		_mouse_pos = cam.unproject_position(_shot_hover)
	elif (not _pointer_is_touch and not is_mobile()) or not _has_pointer_pos:
		# On Android/touchscreens get_viewport().get_mouse_position() stays frozen at the
		# viewport center during InputEventScreenDrag, so never overwrite live touch coords.
		_mouse_pos = get_viewport().get_mouse_position()
	var over_ui := hud.is_pointer_over_ui(_mouse_pos)
	if _map_mode:
		renderer.hide_ghost()
		renderer.hide_brush()
		if over_ui:
			hud.hide_tooltip()
			return
		var mh := _raycast_ground(_mouse_pos)
		if mh["hit"]:
			var t := CitySimulation.tile_of(mh["pos"])
			var tip := "토지 (%d, %d)" % [t.x, t.y]
			if sim.owned_tiles.has(t):
				tip += " · 소유"
			else:
				var why := sim.can_buy_tile(t)
				tip += "\n매입가 ₩%s%s" % [SkylinesHUD._fmt_num(sim.tile_cost(t)), ("\n✖ " + why) if why != "" else "\n클릭하여 매입"]
			tip += "\n소유 %d / 최대 %d칸 · 고도 %dm" % [sim.owned_tiles.size(), sim.max_tiles(), int(TerrainField.sample_height(mh["pos"].x, mh["pos"].z))]
			hud.show_tooltip(tip, _mouse_pos)
		return
	if _touch_pan_mode and _tool != "inspect":
		renderer.hide_ghost()
		renderer.hide_brush()
		renderer.hide_marquee_box()
		hud.hide_tooltip()
		return
	if _staged_active and _tool in ["build", "prefab", "complex", "newtown", "relocate"] and _staged_pos.is_finite():
		_hover_valid = true
		_hover_world = _staged_pos
	else:
		if over_ui:
			_hover_valid = false
			renderer.hide_ghost()
			renderer.hide_brush()
			if _tool != "inspect":
				hud.hide_tooltip()
			return
		var hit := _raycast_ground(_mouse_pos)
		_hover_valid = hit["hit"]
		if not _hover_valid:
			return
		_hover_world = hit["pos"]
	match _tool:
		"road":
			_update_road_hover()
		"zone":
			var r := _brush_radius()
			var dezone_now := (_marquee_active and _marquee_dezone) or _painting < 0 or _sub == "0"
			var zc: Color = Color(1, 0.4, 0.35, 0.9) if dezone_now else ZoneGrid.ZONE_INFO.get(int(_sub), {"color": Color.WHITE})["color"]
			if _brush == "marquee":
				if _marquee_active and _marquee_start.is_finite():
					_marquee_end = _hover_world
					renderer.hide_brush()
					renderer.show_marquee_box(_marquee_start, _marquee_end, zc)
					var bw := int(absf(_marquee_end.x - _marquee_start.x))
					var bd := int(absf(_marquee_end.z - _marquee_start.z))
					var act_lbl := "해제 영역" if dezone_now else "지정 영역"
					hud.show_tooltip("%s %dm × %dm" % [act_lbl, bw, bd], _mouse_pos)
				else:
					renderer.hide_marquee_box()
					renderer.show_brush(_hover_world, 6.0, zc)
					if not _pointer_is_touch and not is_mobile():
						hud.show_tooltip("사각형 드래그: 영역 지정 (우클릭 드래그: 해제)", _mouse_pos)
					else:
						hud.hide_tooltip()
			elif _brush == "fill":
				renderer.hide_marquee_box()
				var c := sim.zones.cell_at(_hover_world)
				renderer.show_brush(_hover_world, 6.0, zc)
				if not _pointer_is_touch and not is_mobile():
					hud.show_tooltip("블록 채우기: 클릭·드래그" if not c.is_empty() else "도로변 격자 위에서 클릭·드래그", _mouse_pos)
				else:
					hud.hide_tooltip()
			else:
				renderer.hide_marquee_box()
				renderer.show_brush(_hover_world, r, zc)
				hud.hide_tooltip()
			if _brush != "marquee" and _painting != 0 and _hover_world.distance_to(_last_paint_pos) > 3.0:
				_paint_zone_stroke(_hover_world)
		"uline":
			var kname: String = UtilityNet.KINDS[_sub]["name"]
			var col := Color(0.98, 0.82, 0.25, 0.9) if _sub == "power" else Color(0.35, 0.75, 1.0, 0.9)
			renderer.show_brush(_hover_world, UtilityNet.END_SNAP * 0.5, col)
			var tgt := sim.util.endpoint_target(sim, _hover_world, _sub)
			var tname: String = {"road": "도로", "building": "시설", "line": "다른 선 끝", "": "연결 대상 없음"}[tgt]
			if _uline_a == Vector3.INF:
				renderer.update_road_preview([])
				hud.show_tooltip("%s 시작점 클릭 — %s" % [kname, tname], _mouse_pos)
			else:
				var ev := sim.evaluate_utility_line(_sub, _uline_a, _hover_world)
				var pts: Array[Vector3] = [_uline_a, _hover_world]
				renderer.update_road_preview(pts, 1.4, ev["valid"])
				hud.show_tooltip("%s %.0fm · ₩%s → %s%s\n오른쪽 클릭: 취소" % [kname, Vector2(_uline_a.x - _hover_world.x, _uline_a.z - _hover_world.z).length(),
					SkylinesHUD._fmt_num(int(ev["cost"])), tname, "" if ev["valid"] else "\n✖ " + str(ev["reason"])], _mouse_pos)
		"district":
			var did := sim.districts.at(_hover_world)
			var col: Color = Color(0.95, 0.45, 0.45, 0.9) if _sub == "erase" else (Districts.COLORS[int(sim.districts.get_d(did).get("color_idx", 0))] if did > 0 else Color(0.85, 0.75, 1.0))
			renderer.show_brush(_hover_world, DISTRICT_R, col)
			if _sub == "erase":
				hud.show_tooltip("드래그: 지구 해제", _mouse_pos)
			elif did > 0:
				hud.show_tooltip("%s — 드래그해 넓히기 · 클릭: 지구 정보" % sim.districts.get_d(did)["name"], _mouse_pos)
			else:
				hud.show_tooltip("빈 땅: 클릭·드래그해 새 지구 만들기", _mouse_pos)
			if _painting != 0 and _hover_world.distance_to(_last_paint_pos) > 3.0:
				_paint_district_stroke(_hover_world)
		"terraform":
			var tf_col := Color(0.55, 0.90, 0.45, 0.9)
			var tf_name := "지형 올리기"
			match _sub:
				"lower": tf_col = Color(0.40, 0.78, 1.0, 0.9); tf_name = "지형 낮추기"
				"flatten": tf_col = Color(0.96, 0.84, 0.42, 0.9); tf_name = "지형 평탄화"
				"smooth": tf_col = Color(0.78, 0.88, 0.98, 0.9); tf_name = "경사 완만화"
			renderer.show_brush(_hover_world, _land_brush_r, tf_col)
			var cur_h := TerrainField.sample_height(_hover_world.x, _hover_world.z)
			var tf_tip := "%s · 반경 %dm · 현재 고도 %.1fm" % [tf_name, int(_land_brush_r), cur_h]
			if _sub == "flatten":
				tf_tip += ("\n목표 고도 %.1fm · 좌클릭 드래그: 평탄화 · 우클릭: 기준 고도 선택" % _tf_target_h) if _tf_has_target else "\n좌클릭 드래그: 시작점 높이로 평탄화 · 우클릭: 기준 고도 선택"
			else:
				tf_tip += "\n좌클릭 누르기/드래그: 지형 편집 (도로·건물 자동 보호)"
			hud.show_tooltip(tf_tip, _mouse_pos)
		"trees":
			var t_col := Color(0.95, 0.45, 0.45, 0.9) if _sub == "erase" else (Color(0.98, 0.72, 0.82, 0.9) if _sub == "2" else (Color(0.48, 0.84, 0.34, 0.9) if _sub == "1" else Color(0.24, 0.68, 0.36, 0.9)))
			renderer.show_brush(_hover_world, _land_brush_r, t_col)
			var t_names := ["소나무", "활엽수", "벚나무"]
			var t_label: String = "나무 지우기 (심은 나무 + 자연림)" if _sub == "erase" else (str(t_names[clampi(int(_sub), 0, 2)]) + " 심기 · ₩%d/그루" % CitySimulation.TREE_COST)
			hud.show_tooltip("%s · 반경 %dm\n클릭·드래그: 적용" % [t_label, int(_land_brush_r)], _mouse_pos)
			if _painting != 0 and _hover_world.distance_to(_last_paint_pos) > maxf(8.0, _land_brush_r * 0.35):
				_paint_tree_stroke(_hover_world)
		"quay":
			if _quay_a == Vector3.INF:
				renderer.show_snap_marker(_hover_world, true)
				renderer.update_road_preview([])
				hud.show_tooltip("강변 호안 — 시작점을 클릭하세요 (강변·해안선을 따라 배치)\n비용 ₩%d/10m · 육지 평탄화 + 수심 확보 자동 적용" % CitySimulation.QUAY_COST_10M, _mouse_pos)
			else:
				renderer.show_snap_marker(_quay_a, true)
				var ev := sim.evaluate_quay(_quay_a, _hover_world)
				var qa_p := Vector3(_quay_a.x, float(ev["deck_h"]), _quay_a.z)
				var qb_p := Vector3(_hover_world.x, float(ev["deck_h"]), _hover_world.z)
				renderer.update_road_preview([qa_p, qb_p], 3.2, ev["valid"])
				var qtip := "강변 호안 %dm · ₩%s" % [int(ev["length"]), SkylinesHUD._fmt_num(int(ev["cost"]))]
				qtip += ("\n✖ " + str(ev["reason"])) if not ev["valid"] else "\n클릭: 건설 (이어서 계속 건설) · 우클릭/Esc: 취소"
				hud.show_tooltip(qtip, _mouse_pos)
		"redevelop":
			var cands := sim.redevelop_candidates(_hover_world, REDEVELOP_R)
			renderer.show_brush(_hover_world, REDEVELOP_R, Color(0.95, 0.55, 0.2, 0.9))
			hud.show_tooltip("재건축·재개발: 노후 건물 %d동 (준공 %d일 이상)\n클릭: 정비사업 착수 · 행정비 ₩%s\n1종→2종, 2종→3종, 근린상업→일반상업으로 상향" % [cands.size(), sim.old_days(), SkylinesHUD._fmt_num(1500 * cands.size())], _mouse_pos)
		"newtown":
			var plan := sim.plan_new_town(_hover_world, _build_yaw)
			var ring: Array[Vector3] = []
			for k in range(5):
				var cp: Vector3 = plan["corners"][k % 4]
				ring.append(cp + Vector3(0, 2.0, 0))
			renderer.update_road_preview(ring, 9.0, plan["valid"])
			hud.show_tooltip("신도시 택지개발 (660m × 660m)\n간선도로·아파트 단지 4곳·중심상업지·학교·공원\n사업비 ₩%s%s" % [SkylinesHUD._fmt_num(plan["cost"]), ("\n✖ " + plan["reason"]) if not plan["valid"] else "\n클릭: 착공 · R: 회전"], _mouse_pos)
		"complex":
			var ev := sim.evaluate_complex(_sub, _hover_world, _build_yaw)
			var cs: Dictionary = CitySimulation.COMPLEX_SIZES[_sub]
			renderer.show_ghost(ev, 40.0, 0.0)
			var tip := "아파트 %s · 약 %d세대 · 사업 승인 무료" % [cs["name"], int(CitySimulation.BUILDING_SPECS["apt_complex"]["res"] * float(cs["mul"]) / 2.5)]
			tip += ("\n✖ " + ev["reason"]) if not ev["valid"] else "\n클릭: 단지 계획 승인 · R 회전"
			hud.show_tooltip(tip, _mouse_pos)
		"metro", "bus":
			_update_line_hover()
		"transit_delete":
			var st := sim.find_station_near(_hover_world, 30.0)
			var bl := sim.find_bus_line_near(_hover_world) if st.is_empty() else {}
			if not st.is_empty() and not sim.station_lines(st["id"]).is_empty():
				hud.show_tooltip("클릭: 노선 삭제 (%s)" % ", ".join(sim.station_lines(st["id"]).map(func(x): return x["name"])), _mouse_pos)
			elif not bl.is_empty():
				hud.show_tooltip("클릭: 버스 %s 삭제" % bl["name"], _mouse_pos)
			else:
				hud.show_tooltip("역이나 버스 정류장 위를 클릭하세요", _mouse_pos)
		"build":
			var ev := sim.evaluate_placement(_sub, _hover_world, _build_yaw)
			var sp: Dictionary = CitySimulation.BUILDING_SPECS[_sub]
			renderer.show_ghost(ev, sp["base_h"], sp.get("radius", 0.0))
			var tip := "%s · ₩%s" % [sp["name"], SkylinesHUD._fmt_num(sp["cost"])]
			if not ev["valid"]:
				tip += "\n✖ " + ev["reason"]
			elif ev["snapped"]:
				tip += "\n도로에 정렬됨 · R 회전"
			hud.show_tooltip(tip, _mouse_pos)
		"relocate":
			var rb := sim.get_building(_relocate_bid)
			if rb.is_empty():
				hud.reset_tools()
				return
			var ev := sim.evaluate_relocate(_relocate_bid, _hover_world, _build_yaw)
			var sp: Dictionary = CitySimulation.BUILDING_SPECS[rb["type"]]
			renderer.show_ghost(ev, sp["base_h"], sp.get("radius", 0.0))
			var tip := "이전: %s · ₩%s (건설비의 20%%)" % [sp["name"], SkylinesHUD._fmt_num(int(ev["cost"]))]
			if not ev["valid"]:
				tip += "\n✖ " + ev["reason"]
			else:
				tip += "\n클릭: 이전 확정 · R 회전 · 우클릭/Esc: 취소"
			hud.show_tooltip(tip, _mouse_pos)
		"prefab":
			var ev := sim.evaluate_road_prefab(_sub, _hover_world, _build_yaw)
			var sp: Dictionary = CitySimulation.ROAD_PREFABS.get(_sub, {})
			renderer.update_prefab_preview(ev["polylines"], ev["valid"])
			var tip := "%s · ₩%s" % [str(sp.get("name", _sub)), SkylinesHUD._fmt_num(int(ev["cost"]))]
			if not ev["valid"]:
				tip += "\n✖ " + str(ev["reason"])
			else:
				tip += "\n클릭: 건설 · R 회전 · 우클릭/Esc: 취소"
			hud.show_tooltip(tip, _mouse_pos)
		"oneway":
			var on := sim.roads.nearest_on_segments(_hover_world, 14.0)
			var sid := -1
			if not on.is_empty() and on["dist"] < RoadNetwork.half_total_width(sim.roads.segments[on["seg_id"]]["type"]) + 1.5:
				sid = on["seg_id"]
			renderer.set_hover(sim, -1, sid)
			if sid > 0:
				var sg: Dictionary = sim.roads.segments[sid]
				var ow := int(sg.get("oneway", 0))
				var pts: Array[Vector3] = []
				if ow != 0:
					# preview arrow along the permitted direction
					var t0 := 0.2 if ow == 1 else 0.8
					var t1 := 0.8 if ow == 1 else 0.2
					pts = [sim.roads.sample_pos(sg, t0), sim.roads.sample_pos(sg, t1)]
				renderer.update_road_preview(pts, 0.8, true)
				hud.show_tooltip("%s · 클릭: %s · ₩%d" % [["양방향", "일방통행 (화살표 방향)", "일방통행 (화살표 방향)"][absi(ow)], ["일방통행으로", "반대 방향으로", "양방향으로"][[0, 1, -1].find(ow)], CitySimulation.ONEWAY_COST], _mouse_pos)
			else:
				renderer.update_road_preview([])
				hud.hide_tooltip()
		"signal":
			var jn := sim.roads.junction_near(_hover_world, 24.0)
			if jn >= 0:
				var jp: Vector3 = sim.roads.nodes[jn]["pos"]
				var md := sim.roads.signal_mode(jn)
				var col: Color = [Color(0.45, 0.75, 1.0, 0.45), Color(1.0, 0.35, 0.30, 0.45), Color(1.0, 0.85, 0.25, 0.45)][md]
				renderer.show_brush(jp, 12.0, col)
				var now := "신호등 운영 중" if sim.roads.is_signalized(jn) else "신호 없음"
				hud.show_tooltip("교차로 신호: %s (%s)\n클릭: %s로 변경" % [RoadNetwork.SIG_MODE_NAMES[md], now, RoadNetwork.SIG_MODE_NAMES[(md + 1) % 3]], _mouse_pos)
			else:
				renderer.hide_brush()
				hud.show_tooltip("3갈래 이상 교차로 위에 커서를 올리세요", _mouse_pos)
		"bulldoze", "upgrade":
			var b := _pick_building(_mouse_pos) if _tool == "bulldoze" else {}
			var seg_id := -1
			if b.is_empty():
				var on := sim.roads.nearest_on_segments(_hover_world, 14.0)
				if not on.is_empty():
					var sg: Dictionary = sim.roads.segments[on["seg_id"]]
					if on["dist"] < RoadNetwork.half_total_width(sg["type"]) + 1.5:
						seg_id = on["seg_id"]
			renderer.set_hover(sim, b.get("id", -1), seg_id)
			if not b.is_empty():
				hud.show_tooltip("철거: %s" % CitySimulation.BUILDING_SPECS[b["type"]]["name"], _mouse_pos)
				if _bulldozing:
					var bid: int = b["id"]
					undo.act(_rect_at(b["pos"], 30.0), func(): sim.bulldoze_by_id(bid))
			elif seg_id > 0:
				var sg: Dictionary = sim.roads.segments[seg_id]
				if _tool == "bulldoze":
					hud.show_tooltip("도로 철거 (%dm) · 환급 25%%" % int(sg["length"]), _mouse_pos)
					if _bulldozing:
						undo.act((sg["aabb"] as Rect2).grow(30.0), func(): sim.bulldoze_road(seg_id))
				else:
					var cost := sim.upgrade_cost(sg, _road_type)
					hud.show_tooltip("%s → %s 확장 공사 · ₩%s" % [RoadNetwork.ROAD_SPECS[sg["type"]]["name"], RoadNetwork.ROAD_SPECS[_road_type]["name"], SkylinesHUD._fmt_num(cost)], _mouse_pos)
			else:
				hud.hide_tooltip()
		"inspect":
			pass

func _brush_radius() -> float:
	return 11.0 if _brush == "small" else 26.0

func _paint_at(pos: Vector3) -> void:
	_last_paint_pos = pos
	var z := 0 if _painting < 0 else int(_sub)
	if _brush == "fill":
		var fc := sim.zones.cell_at(pos)
		if fc.is_empty():
			return
		var seg_id: int = int(fc["seg_id"])
		var side: int = int(fc["side"])
		var needs_change := false
		for cid in sim.zones.seg_cells.get(seg_id, []):
			var c: Dictionary = sim.zones.cells[cid]
			if int(c["side"]) == side and int(c["zone"]) != z:
				needs_change = true
				break
		if not needs_change:
			return
		audio.play("zone", 0.08)
		if not undo.is_open():
			undo.begin("용도지역 해제" if z == 0 else "용도지역 지정")
		var fr := _rect_at(pos, 140.0)
		if sim.roads.segments.has(seg_id):
			fr = fr.merge((sim.roads.segments[seg_id]["aabb"] as Rect2).grow(48.0))
		undo.act(fr, func(): sim.fill_zone(pos, z))
	else:
		audio.play("zone", 0.08)
		if not undo.is_open():
			undo.begin("용도지역 해제" if z == 0 else "용도지역 지정")
		var r := _brush_radius()
		undo.act(_rect_at(pos, r + 4.0), func(): sim.paint_zone(pos, r, z))

func _paint_zone_stroke(target: Vector3) -> void:
	if not _last_paint_pos.is_finite():
		_paint_at(target)
		return
	var start := _last_paint_pos
	var dist := Vector2(target.x - start.x, target.z - start.z).length()
	var step := 6.0 if _brush == "fill" else maxf(4.0, _brush_radius() * 0.45)
	var n := clampi(int(ceil(dist / step)), 1, 24)
	for i in range(1, n + 1):
		var p := start.lerp(target, float(i) / float(n))
		p.y = TerrainField.sample_height(p.x, p.z)
		_paint_at(p)

func _paint_district_stroke(target: Vector3) -> void:
	var target_id := 0 if _sub == "erase" else _district_paint_id
	if not _last_paint_pos.is_finite():
		_last_paint_pos = target
		sim.paint_district(target, DISTRICT_R, target_id)
		return
	var start := _last_paint_pos
	var dist := Vector2(target.x - start.x, target.z - start.z).length()
	var step := maxf(12.0, DISTRICT_R * 0.35)
	var n := clampi(int(ceil(dist / step)), 1, 16)
	for i in range(1, n + 1):
		var p := start.lerp(target, float(i) / float(n))
		p.y = TerrainField.sample_height(p.x, p.z)
		sim.paint_district(p, DISTRICT_R, target_id)
	_last_paint_pos = target

func _paint_tree_stroke(target: Vector3) -> void:
	if not _last_paint_pos.is_finite():
		_last_paint_pos = target
		_apply_tree_brush(target)
		return
	var start := _last_paint_pos
	var dist := Vector2(target.x - start.x, target.z - start.z).length()
	var step := maxf(8.0, _land_brush_r * 0.40)
	var n := clampi(int(ceil(dist / step)), 1, 12)
	for i in range(1, n + 1):
		var p := start.lerp(target, float(i) / float(n))
		p.y = TerrainField.sample_height(p.x, p.z)
		_apply_tree_brush(p)
	_last_paint_pos = target

func _end_drag_action() -> void:
	if _marquee_active:
		var a := _marquee_start
		var b := _marquee_end if _marquee_end.is_finite() else _marquee_start
		var dezone := _marquee_dezone
		_marquee_active = false
		_marquee_dezone = false
		_marquee_start = Vector3.INF
		_marquee_end = Vector3.INF
		renderer.hide_marquee_box()
		if a.is_finite():
			var z := 0 if dezone else int(_sub)
			var dx := absf(b.x - a.x)
			var dz := absf(b.z - a.z)
			if dx < 4.0 and dz < 4.0:
				var r := 10.0
				undo.single("용도지역 해제" if z == 0 else "용도지역 지정", _rect_at(a, r + 4.0), func(): sim.paint_zone(a, r, z))
				audio.play("zone", 0.08)
			else:
				var rect := Rect2(minf(a.x, b.x), minf(a.z, b.z), dx, dz).grow(8.0)
				var cnt: int = int(undo.single("용도지역 해제" if z == 0 else "용도지역 지정", rect, func(): return sim.paint_zone_rect(a, b, z)))
				if cnt > 0:
					audio.play("zone", 0.08)
			_after_undoable()
	var was_active := _painting != 0 or _tf_active or _bulldozing
	_painting = 0
	_tf_active = false
	_bulldozing = false
	if was_active:
		undo.commit()
		_after_undoable()

func _drag_step_at(screen_pos: Vector2) -> void:
	if _map_mode or _touch_pan_mode or hud.is_pointer_over_ui(screen_pos):
		return
	var hit := _raycast_ground(screen_pos)
	if not hit["hit"]:
		return
	_hover_valid = true
	_hover_world = hit["pos"]
	if _staged_active and _is_touch_placement():
		_staged_pos = _hover_world
		return
	match _tool:
		"zone":
			if _brush == "marquee" and _marquee_active:
				_marquee_end = _hover_world
				var dezone_now := _marquee_dezone or _sub == "0"
				var zc: Color = Color(1, 0.4, 0.35, 0.9) if dezone_now else ZoneGrid.ZONE_INFO.get(int(_sub), {"color": Color.WHITE})["color"]
				renderer.show_marquee_box(_marquee_start, _marquee_end, zc)
			elif _painting != 0 and _hover_world.distance_to(_last_paint_pos) > 3.0:
				_paint_zone_stroke(_hover_world)
		"district":
			if _painting != 0 and _hover_world.distance_to(_last_paint_pos) > 3.0:
				_paint_district_stroke(_hover_world)
		"trees":
			if _painting != 0 and _hover_world.distance_to(_last_paint_pos) > maxf(8.0, _land_brush_r * 0.35):
				_paint_tree_stroke(_hover_world)
		"bulldoze":
			if _bulldozing:
				var b := _pick_building(screen_pos)
				if not b.is_empty():
					var bid: int = b["id"]
					undo.act(_rect_at(b["pos"], 30.0), func(): sim.bulldoze_by_id(bid))
				else:
					var on := sim.roads.nearest_on_segments(_hover_world, 14.0)
					if not on.is_empty():
						var seg_id: int = on["seg_id"]
						var sg: Dictionary = sim.roads.segments[seg_id]
						if on["dist"] < RoadNetwork.half_total_width(sg["type"]) + 1.5:
							undo.act((sg["aabb"] as Rect2).grow(30.0), func(): sim.bulldoze_road(seg_id))

func _snap_road_point(pos: Vector3) -> Dictionary:
	var near := sim.roads.find_nearest_node(pos, 12.0)
	if not near.is_empty():
		return {"pos": near["pos"], "snapped": true}
	var on := sim.roads.nearest_on_segments(pos, 26.0)
	if not on.is_empty() and on["dist"] <= maxf(RoadNetwork.half_total_width(_road_type), RoadNetwork.half_total_width(sim.roads.segments[on["seg_id"]]["type"])) + 4.0 \
			and RoadNetwork.joinable(int(sim.roads.segments[on["seg_id"]].get("elev", 0)), _elev):
		return {"pos": on["pos"], "snapped": true}
	return {"pos": Vector3(pos.x, TerrainField.sample_height(pos.x, pos.z) + 0.22, pos.z), "snapped": false}

func _update_road_hover() -> void:
	var sn := _snap_road_point(_hover_world)
	var cursor: Vector3 = sn["pos"]
	renderer.show_snap_marker(cursor, true)
	var lvl_s := "" if _elev == 0 else " · %s" % RoadNetwork.ELEV_NAMES[_elev]
	var touch_mode := _pointer_is_touch or is_mobile()
	if not _draw_has_start:
		renderer.update_road_guides([])
		if not touch_mode:
			var mode_s := " (격자 블록 시작 모서리)" if _grid_road else (" (교차로 연결)" if sn["snapped"] else "")
			hud.show_tooltip("%s%s\n클릭: 시작점%s\nPage Up/Down: 고가·지상·터널" % [RoadNetwork.ROAD_SPECS[_road_type]["name"], lvl_s, mode_s], _mouse_pos)
		else:
			hud.hide_tooltip()
		return
	if _grid_road:
		renderer.update_road_guides([])
		var plan := sim.plan_road_grid(_draw_start, cursor, _road_type, _elev)
		renderer.update_prefab_preview(plan["polylines"], bool(plan["valid"]))
		var g_hint := "탭·✓ 버튼: 격자 건설" if touch_mode else "클릭: 격자 건설 · 우클릭/Esc: 취소"
		var g_err := ("\n✖ " + str(plan["reason"])) if not bool(plan["valid"]) else ""
		hud.show_tooltip("격자 블록 %d×%d (%dm×%dm) · ₩%s%s\n%s" % [int(plan["nx"]), int(plan["nz"]), int(plan["w"]), int(plan["d"]), SkylinesHUD._fmt_num(int(plan["cost"])), g_err, g_hint], _mouse_pos)
		return
	# Straight roads: 90°/180°/parallel guide snap first, else 5° & cell-length snap (Shift = free angle)
	var guide_tag := ""
	if not sn["snapped"] and not (_curved and not _draw_has_mid):
		var ref: Vector3 = _draw_mid if (_curved and _draw_has_mid) else _draw_start
		if not Input.is_key_pressed(KEY_SHIFT):
			var g := sim.roads.snap_road_guide(ref, cursor)
			if bool(g["snapped"]):
				cursor = g["pos"]
				guide_tag = " · 📐 " + str(g["label"])
				renderer.update_road_guides(g["guides"])
			else:
				renderer.update_road_guides([])
				var dv := cursor - ref
				dv.y = 0.0
				var L := dv.length()
				if L > 1.0:
					var ang := atan2(dv.z, dv.x)
					ang = round(ang / deg_to_rad(5.0)) * deg_to_rad(5.0)
					L = maxf(ZoneGrid.CELL, round(L / ZoneGrid.CELL) * ZoneGrid.CELL)
					cursor = ref + Vector3(cos(ang), 0, sin(ang)) * L
					cursor.y = TerrainField.sample_height(cursor.x, cursor.z) + 0.22
		else:
			renderer.update_road_guides([])
	else:
		renderer.update_road_guides([])
	_hover_world = cursor
	var pts: Array[Vector3] = []
	var p0 := _draw_start
	var p3 := cursor
	var mid = _draw_mid if (_curved and _draw_has_mid) else null
	if _curved and not _draw_has_mid:
		p3 = cursor
	var c := RoadNetwork.controls_from_mid(p0, p3, mid)
	var max_rise := 0.0
	for i in range(24):
		var t := float(i) / 23.0
		var pt := RoadNetwork.eval_cubic(p0, c[0], c[1], p3, t)
		var gy := TerrainField.sample_height(pt.x, pt.z)
		max_rise = maxf(max_rise, gy - maxf(p0.y, p3.y))
		if _elev > 0:
			pt.y = maxf(gy, TerrainField.WATER_LEVEL) + RoadNetwork.ELEV_HEIGHT * clampf(minf(t, 1.0 - t) * 6.0, 0.0, 1.0)
		elif _elev < 0:
			pt.y = maxf(pt.y, gy) + 0.5
		else:
			pt.y = maxf(pt.y, gy)
		pts.append(pt)
	var cost := sim.road_cost(p0, p3, _road_type, mid, _elev)
	var ok: bool = sim.state["treasury"] >= cost and sim.is_road_unlocked(_road_type)
	renderer.update_road_preview(pts, RoadNetwork.half_total_width(_road_type), ok)
	var length := RoadNetwork.estimate_length(p0, c[0], c[1], p3, 16)
	var hint := ""
	if touch_mode:
		hint = "탭: 곡률점 지정" if (_curved and not _draw_has_mid) else "탭·✓ 버튼: 건설 · ✕: 취소"
	else:
		hint = "클릭: 곡률점 지정" if (_curved and not _draw_has_mid) else "클릭: 건설 · 우클릭/Esc: 취소 · Shift: 자유각"
	if _elev == 0 and max_rise > 22.0:
		hint += "\n산을 넘습니다 — %s" % ("우측 높이 버튼으로 터널 전환" if touch_mode else "Page Down: 터널")
	hud.show_tooltip("%s%s · 길이 %dm%s · ₩%s%s\n%s" % [RoadNetwork.ROAD_SPECS[_road_type]["name"], lvl_s, int(length), guide_tag, SkylinesHUD._fmt_num(cost), "" if ok else " (자금 부족)", hint], _mouse_pos)

# Esc, the touch "cancel" button and Android back: undo the innermost thing that is open
func _cancel_action() -> bool:
	if _map_mode:
		_set_map_mode(false)
	elif _line_id >= 0:
		_finish_line()
	elif _staged_active:
		_staged_active = false
		_staged_pos = Vector3.INF
		renderer.hide_ghost()
		renderer.update_road_preview([])
		_sync_touch_context()
	elif _draw_has_start:
		_cancel_draw()
	elif hud.close_panels():
		pass
	elif _tool != "" and _tool != "inspect":
		hud.reset_tools()
		hud.show_inspector({})
	elif _follow_veh_id > 0 or _follow_ped_id > 0:
		_stop_follow(true)
	elif hud.inspector_open():
		hud.show_inspector({})
	else:
		return false
	return true

func _notification(what: int) -> void:
	match what:
		NOTIFICATION_WM_GO_BACK_REQUEST:
			if _busy:
				return
			if not _cancel_action():
				hud.open_menu()
		NOTIFICATION_APPLICATION_PAUSED:
			_active_touch_idx = -1
			_end_drag_action()
			# Android may kill a backgrounded app without warning: keep the city safe
			if not _busy and sim != null:
				_save_slot(SaveSystem.AUTO, true)
				_autosave_t = 0.0

func _input(event: InputEvent) -> void:
	# Finish any active drag stroke even if the finger/button is released over a HUD panel.
	if event is InputEventScreenTouch:
		var st: InputEventScreenTouch = event
		if not st.pressed or st.canceled:
			if st.index == _active_touch_idx or (cam != null and cam._touches.size() <= 1):
				_active_touch_idx = -1
				_end_drag_action()
	elif event is InputEventMouseButton:
		var mb: InputEventMouseButton = event
		if not mb.pressed and (mb.button_index == MOUSE_BUTTON_LEFT or (mb.button_index == MOUSE_BUTTON_RIGHT and _marquee_active and _marquee_dezone)):
			_end_drag_action()

func _unhandled_input(event: InputEvent) -> void:
	if _busy:
		return
	if event is InputEventScreenTouch:
		var st: InputEventScreenTouch = event
		_pointer_is_touch = true
		_has_pointer_pos = true
		_mouse_pos = st.position
		if st.pressed and not st.canceled:
			if cam.is_multi_touching:
				_active_touch_idx = -1
				_end_drag_action()
			elif _active_touch_idx < 0:
				_active_touch_idx = st.index
		return
	if event is InputEventScreenDrag:
		var sd: InputEventScreenDrag = event
		_pointer_is_touch = true
		_has_pointer_pos = true
		if cam.is_multi_touching:
			_active_touch_idx = -1
			_end_drag_action()
			return
		if _active_touch_idx < 0 or sd.index == _active_touch_idx:
			_active_touch_idx = sd.index
			_mouse_pos = sd.position
			if not _touch_pan_mode and (_painting != 0 or _bulldozing or _marquee_active or (_staged_active and _is_touch_placement())):
				_drag_step_at(_mouse_pos)
		return
	if event is InputEventMouseMotion:
		var mm: InputEventMouseMotion = event
		_pointer_is_touch = (mm.device == InputEvent.DEVICE_ID_EMULATION)
		_has_pointer_pos = true
		_mouse_pos = mm.position
		if not _touch_pan_mode and (_painting != 0 or _bulldozing or _marquee_active or (_staged_active and _is_touch_placement())):
			if not cam.is_multi_touching:
				_drag_step_at(_mouse_pos)
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_Z and (event.ctrl_pressed or event.meta_pressed):
			_undo()
			return
		match event.keycode:
			KEY_SPACE: _set_speed(0.0 if _speed_mult > 0.0 else 1.0)
			KEY_1: _set_speed(1.0)
			KEY_2: _set_speed(2.5)
			KEY_3: _set_speed(5.0)
			KEY_B: hud.select_tool_external("bulldoze")
			KEY_I: hud.toggle_infoview_panel()
			KEY_F1: hud.toggle_econ_panel()
			KEY_F2: hud.toggle_milestone_panel()
			KEY_F3: hud.toggle_stats_panel()
			KEY_F4: hud.toggle_transit_panel()
			KEY_F6: hud.toggle_sim_panel()
			KEY_P: hud.toggle_policy_panel()
			KEY_T: ai_panel.toggle(not ai_panel.visible)
			KEY_L: _cycle_lighting()
			KEY_M: _set_map_mode(not _map_mode)
			KEY_F5: _save_slot(SaveSystem.QUICK)
			KEY_F9: _load_slot(SaveSystem.QUICK)
			KEY_R:
				_build_yaw += PI * 0.25
			KEY_PAGEUP, KEY_PAGEDOWN:
				if _tool == "road":
					_elev = clampi(_elev + (1 if event.keycode == KEY_PAGEUP else -1), -1, 1)
					hud.set_elev(_elev)
			KEY_ESCAPE:
				_cancel_action()
		return
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event
		_pointer_is_touch = (mb.device == InputEvent.DEVICE_ID_EMULATION)
		_has_pointer_pos = true
		_mouse_pos = mb.position
		if not mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
			_end_drag_action()
		if cam.is_multi_touching:
			return
		if _touch_pan_mode and _tool != "inspect":
			return
		if hud.is_pointer_over_ui(mb.position):
			return
		if mb.button_index == MOUSE_BUTTON_RIGHT:
			if (_tool == "road" or _tool == "uline" or _tool == "quay") and mb.pressed:
				_cancel_draw()
			elif _tool == "terraform" and _sub == "flatten" and mb.pressed:
				var hit := _raycast_ground(mb.position)
				if hit["hit"]:
					_tf_target_h = TerrainField.sample_height(hit["pos"].x, hit["pos"].z)
					_tf_has_target = true
					hud.toast("평탄화 기준 고도: %.1fm" % _tf_target_h)
			elif (_tool == "prefab" or _tool == "relocate") and mb.pressed:
				hud.reset_tools()
			elif _is_line_tool() and mb.pressed:
				_finish_line()
			elif _tool == "zone":
				if _brush == "marquee":
					if mb.pressed:
						var hit := _raycast_ground(mb.position)
						if hit["hit"]:
							_marquee_active = true
							_marquee_dezone = true
							_marquee_start = hit["pos"]
							_marquee_end = hit["pos"]
					else:
						_end_drag_action()
				else:
					_painting = -1 if mb.pressed else 0
					if mb.pressed:
						var hit := _raycast_ground(mb.position)
						if hit["hit"]:
							_paint_at(hit["pos"])
					else:
						undo.commit()
						_after_undoable()
			return
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return
		if not mb.pressed:
			_end_drag_action()
			if _tool == "inspect" and cam.left_drag_moved_px < 8.0:
				if _iso_mode != "":
					var ih := _raycast_ground(mb.position)
					if ih["hit"]:
						_run_isochrone_at(ih["pos"])
					return
				var from := cam.project_ray_origin(mb.position)
				var dir := cam.project_ray_normal(mb.position)
				var cam_h := cam.global_position.y - TerrainField.sample_height(cam.global_position.x, cam.global_position.z)
				var ped: Dictionary = renderer.pick_pedestrian(from, dir) if cam_h <= 520.0 else {}
				if not ped.is_empty():
					_select_citizen(ped)
				else:
					var veh := renderer.pick_vehicle(sim, from, dir)
					if not veh.is_empty():
						_select_vehicle(veh)
					else:
						var b := _pick_building(mb.position)
						if not b.is_empty():
							_stop_follow(false)
							_clear_route_view()
							hud.show_inspector(b)
						else:
							var gh := _raycast_ground(mb.position)
							var picked_road := false
							if gh["hit"]:
								var on := sim.roads.nearest_on_segments(gh["pos"], 14.0)
								if not on.is_empty():
									var seg: Dictionary = sim.roads.segments[on["seg_id"]]
									if float(on["dist"]) <= RoadNetwork.half_total_width(seg["type"]) + 3.0:
										_select_road(int(on["seg_id"]))
										picked_road = true
							if not picked_road:
								_stop_follow(false)
								_clear_route_view()
								hud.close_inspector()
								if gh["hit"] and sim.districts.at(gh["pos"]) > 0:
									hud.show_district(sim.districts.at(gh["pos"]))
			return
		var hit := _raycast_ground(mb.position)
		if not hit["hit"]:
			return
		_hover_world = hit["pos"]
		_hover_valid = true
		if _sample_h_armed and _tool == "terraform" and _sub == "flatten":
			_tf_target_h = TerrainField.sample_height(hit["pos"].x, hit["pos"].z)
			_tf_has_target = true
			_sample_h_armed = false
			_sync_touch_context()
			hud.toast("평탄화 기준 고도: %.1fm" % _tf_target_h)
			return
		if _map_mode:
			_map_click(hit["pos"])
			return
		if _is_touch_placement():
			if _staged_active and _staged_pos.is_finite():
				var staged_sp := cam.unproject_position(_staged_pos)
				if staged_sp.distance_to(mb.position) <= 28.0:
					_execute_placement(_staged_pos)
					return
			_staged_active = true
			_staged_pos = hit["pos"]
			_sync_touch_context()
			if not _staged_hint_shown:
				_staged_hint_shown = true
				hud.toast("미리보기 위치 조정 후 우측 ✓ 버튼(또는 재탭)으로 확정")
			return
		match _tool:
			"road":
				_update_road_hover()
				_road_click()
			"prefab", "build", "relocate", "complex", "newtown":
				_execute_placement(hit["pos"])
			"zone":
				if _brush == "marquee":
					_marquee_active = true
					_marquee_dezone = false
					_marquee_start = hit["pos"]
					_marquee_end = hit["pos"]
				else:
					_painting = 1
					_paint_at(hit["pos"])
			"redevelop":
				sim.redevelop_at(hit["pos"], REDEVELOP_R)
			"uline":
				if _uline_a == Vector3.INF:
					if sim.util.endpoint_target(sim, hit["pos"], _sub) == "":
						sim.notify.emit("발전·취수 시설, 도로 또는 다른 선의 끝에서 시작하세요", "error")
					else:
						_uline_a = hit["pos"]
				elif str(undo.single("송전선·상수도관", _rect_at(hit["pos"], 10.0), func(): return sim.build_utility_line(_sub, _uline_a, hit["pos"]), true)) == "":
					# chain: the next line starts where this one ended
					_uline_a = hit["pos"]
			"district":
				_painting = 1
				_last_paint_pos = hit["pos"]
				if _sub == "erase":
					_district_paint_id = 0
					sim.paint_district(hit["pos"], DISTRICT_R, 0)
				else:
					var did := sim.districts.at(hit["pos"])
					if did > 0:
						_district_paint_id = did
						sim.paint_district(hit["pos"], DISTRICT_R, did)
					else:
						_district_paint_id = sim.create_district(hit["pos"], DISTRICT_R)
					if _district_paint_id > 0:
						hud.show_district(_district_paint_id)
			"terraform":
				_tf_active = true
				_tf_timer = 0.0
				if _sub == "flatten" and not _tf_has_target:
					_tf_target_h = TerrainField.sample_height(hit["pos"].x, hit["pos"].z)
				sim.terraform(hit["pos"], _land_brush_r, _sub, _tf_target_h, 1.35)
				audio.play("click", 0.06)
			"trees":
				_painting = 1
				_last_paint_pos = hit["pos"]
				_apply_tree_brush(hit["pos"])
			"quay":
				if _quay_a == Vector3.INF:
					_quay_a = hit["pos"]
				else:
					var qres := sim.build_quay(_quay_a, hit["pos"])
					if not qres.is_empty():
						_quay_a = hit["pos"]
						audio.play("build")
						renderer.update_road_preview([])
			"metro", "bus":
				_line_click(hit["pos"])
			"transit_delete":
				_delete_line_at(hit["pos"])
			"bulldoze":
				_bulldozing = true
				undo.begin("철거", true)
				var b := _pick_building(mb.position)
				var hp: Vector3 = hit["pos"]
				if not b.is_empty():
					var bid: int = b["id"]
					undo.act(_rect_at(b["pos"], 30.0), func(): sim.bulldoze_by_id(bid))
				else:
					var br := _rect_at(hp, 30.0)
					var onb := sim.roads.nearest_on_segments(hp, 12.0)
					if not onb.is_empty():
						br = br.merge((sim.roads.segments[onb["seg_id"]]["aabb"] as Rect2).grow(30.0))
					var b_hit := [false]
					undo.act(br, func(): b_hit[0] = sim.bulldoze_at(hp))
					if not b_hit[0] and sim.bulldoze_quay_near(hp):
						audio.play("bulldoze")
				renderer.clear_hover(sim)
			"oneway":
				var on1 := sim.roads.nearest_on_segments(hit["pos"], 14.0)
				if not on1.is_empty():
					var osid: int = on1["seg_id"]
					undo.single("일방통행 변경", (sim.roads.segments[osid]["aabb"] as Rect2).grow(4.0), func(): return sim.toggle_oneway(osid))
			"signal":
				var jn := sim.roads.junction_near(hit["pos"], 24.0)
				if jn >= 0:
					var jp: Vector3 = sim.roads.nodes[jn]["pos"]
					var m: int = undo.single("교차로 신호 변경", _rect_at(jp, 6.0), func(): return sim.cycle_signal_mode(jn))
					if m >= 0:
						hud.toast("교차로 신호: %s" % RoadNetwork.SIG_MODE_NAMES[m])
				else:
					hud.toast("3갈래 이상 교차로를 클릭하세요")
			"upgrade":
				var on := sim.roads.nearest_on_segments(hit["pos"], 14.0)
				if not on.is_empty():
					var usid: int = on["seg_id"]
					var urt := _road_type
					undo.single("도로 확장", (sim.roads.segments[usid]["aabb"] as Rect2).grow(40.0), func(): return sim.upgrade_road(usid, urt))
					renderer.clear_hover(sim)
		_after_undoable()

func _apply_tree_brush(pos: Vector3) -> void:
	if _sub == "erase":
		sim.erase_trees(pos, _land_brush_r)
		renderer.clear_wild_trees(pos, _land_brush_r)
		audio.play("bulldoze", 0.08)
	else:
		var added := sim.plant_trees(pos, _land_brush_r, int(_sub))
		if added > 0:
			audio.play("zone", 0.08)

func _road_click() -> void:
	var pos := _hover_world
	if not _draw_has_start:
		_draw_start = _snap_road_point(pos)["pos"]
		_draw_has_start = true
		_draw_has_mid = false
		_sync_touch_context()
	elif _grid_road:
		var a := _draw_start
		var rt := _road_type
		var ev := _elev
		var plan := sim.plan_road_grid(a, pos, rt, ev)
		if bool(plan["valid"]):
			var rr: Rect2 = plan["rect"]
			undo.single("격자 블록 도로 건설", rr.grow(60.0), func(): return sim.build_road_grid(a, pos, rt, ev))
			_after_undoable()
			_draw_has_start = false
			renderer.update_road_preview([])
			_sync_touch_context()
		elif str(plan["reason"]) != "":
			hud.toast(str(plan["reason"]))
	elif _curved and not _draw_has_mid:
		_draw_mid = pos
		_draw_has_mid = true
		_sync_touch_context()
	else:
		var mid = _draw_mid if (_curved and _draw_has_mid) else null
		var a := _draw_start
		var rr := Rect2(Vector2(a.x, a.z), Vector2.ZERO).expand(Vector2(pos.x, pos.z))
		if mid != null:
			rr = rr.expand(Vector2(mid.x, mid.z))
		var rt := _road_type
		var ev := _elev
		var res: Dictionary = undo.single("도로 건설", rr.grow(60.0), func(): return sim.build_road(a, pos, rt, mid, ev))
		_after_undoable()
		if not res.is_empty():
			_draw_start = _snap_road_point(pos)["pos"]
		_draw_has_mid = false
		renderer.update_road_preview([])
		_sync_touch_context()

# One effect per recorded player action
func _on_action_sound(label: String, new_segs: int, new_blds: int) -> void:
	if label.contains("철거"):
		audio.play("bulldoze")
	elif label.begins_with("용도지역"):
		pass   # brush strokes already play while painting
	elif new_segs > 0 or new_blds > 0 or label.contains("건설") or label.contains("확장") or label.contains("계획"):
		audio.play("build")
	else:
		audio.play("click")

# x/z rectangle of half-size r around p (the area an action may touch, recorded for undo)
static func _rect_at(p: Vector3, r: float) -> Rect2:
	return Rect2(p.x - r, p.z - r, r * 2.0, r * 2.0)

func _after_undoable() -> void:
	hud.set_undo_available(undo.can_undo(), undo.last_label())

# Ctrl+Z / undo button: revert the most recent player action
func _undo() -> void:
	if _busy:
		return
	_cancel_draw()
	_painting = 0
	_bulldozing = false
	var label := undo.undo()
	if label != "":
		audio.play("undo")
	renderer.clear_hover(sim)
	hud.set_undo_available(undo.can_undo())
	if label == "":
		hud.toast("되돌릴 작업이 없습니다")
	else:
		hud.toast("실행 취소: %s" % label)

# Ray-vs-oriented-box picking so tall towers can be clicked anywhere on their facade
func _pick_building(screen_pos: Vector2) -> Dictionary:
	var from := cam.project_ray_origin(screen_pos)
	var dir := cam.project_ray_normal(screen_pos)
	var best: Dictionary = {}
	var best_t := INF
	for b in sim.buildings:
		var bp: Vector3 = b["pos"]
		var yaw: float = b["yaw"]
		var inv := Basis(Vector3.UP, yaw).inverse()
		var lo: Vector3 = inv * (from - bp)
		var ld: Vector3 = inv * dir
		var hw: float = b["w"] * 0.5
		var hd: float = b["d"] * 0.5
		var hh: float = maxf(4.0, b["h"] + 3.0)
		var tmin := -INF
		var tmax := INF
		var mins := [-hw, -1.0, -hd]
		var maxs := [hw, hh, hd]
		var ok := true
		for ax in range(3):
			var o: float = lo[ax]
			var d: float = ld[ax]
			if absf(d) < 1e-6:
				if o < mins[ax] or o > maxs[ax]:
					ok = false
					break
			else:
				var t1: float = (mins[ax] - o) / d
				var t2: float = (maxs[ax] - o) / d
				tmin = maxf(tmin, minf(t1, t2))
				tmax = minf(tmax, maxf(t1, t2))
		if ok and tmax >= maxf(tmin, 0.0) and tmin < best_t:
			best_t = tmin
			best = b
	return best

func _raycast_ground(screen_pos: Vector2) -> Dictionary:
	var from := cam.project_ray_origin(screen_pos)
	var dir := cam.project_ray_normal(screen_pos)
	return TerrainField.raycast(from, dir)

func _set_infoview(mode: String) -> void:
	renderer.set_infoview(mode, sim)
	renderer.set_transit_overlay(mode == "transit" or _map_mode or _is_line_tool())
	var show_grid := _tool == "zone" or _tool == "road" or mode == "zoning"
	renderer.set_zones_visible(show_grid, sim)

# ---------------------------------------------------------------------------
# Lighting & atmosphere
# ---------------------------------------------------------------------------
func _cycle_lighting() -> void:
	_light_mode = (_light_mode + 1) % 4
	_apply_lighting()

func _apply_lighting() -> void:
	var elev := 42.0
	var azim := 38.0
	match _light_mode:
		LightPreset.DAY:
			elev = 42.0; azim = 38.0; hud.set_lighting_label("주간")
		LightPreset.SUNSET:
			elev = 9.0; azim = 250.0; hud.set_lighting_label("석양")
		LightPreset.NIGHT:
			elev = -16.0; azim = 290.0; hud.set_lighting_label("야경")
		LightPreset.AUTO:
			var ph: float = ((_vis_hours - 6.0) / 24.0) * TAU
			elev = sin(ph) * 58.0
			azim = 90.0 + (_vis_hours / 24.0) * 360.0
			hud.set_lighting_label("자동 (낮·밤 순환)")

	var night := clampf((-elev + 6.0) / 18.0, 0.0, 1.0)
	var sunset := clampf(1.0 - absf(elev - 8.0) / 16.0, 0.0, 1.0) * (1.0 - night)

	sun_light.rotation_degrees = Vector3(-maxf(6.0, absf(elev)) if night < 0.99 else -40.0, azim, 0.0)
	var sun_col := Color(1.0, 0.95, 0.88).lerp(Color(1.0, 0.58, 0.30), sunset).lerp(Color(0.40, 0.52, 0.80), night)
	sun_light.light_color = sun_col
	sun_light.light_energy = lerpf(lerpf(1.45, 1.15, sunset), 0.2, night)

	var top_col := Color(0.15, 0.38, 0.76).lerp(Color(0.20, 0.26, 0.48), sunset).lerp(Color(0.01, 0.025, 0.07), night)
	var hor_col := Color(0.64, 0.79, 0.94).lerp(Color(0.98, 0.62, 0.40), sunset).lerp(Color(0.05, 0.09, 0.17), night)
	sky_mat.set_shader_parameter("zenith_color", top_col)
	sky_mat.set_shader_parameter("horizon_color", hor_col)
	sky_mat.set_shader_parameter("ground_color", hor_col * 0.55)
	sky_mat.set_shader_parameter("sun_glow_color", Color(1.0, 0.88, 0.66).lerp(Color(1.0, 0.55, 0.28), sunset))
	sky_mat.set_shader_parameter("cloud_lit_color", Color(1.0, 0.99, 0.96).lerp(Color(1.0, 0.72, 0.52), sunset))
	sky_mat.set_shader_parameter("cloud_shadow_color", Color(0.58, 0.64, 0.74).lerp(Color(0.46, 0.36, 0.44), sunset))
	sky_mat.set_shader_parameter("night", night)
	sky_mat.set_shader_parameter("sunset", sunset)

	# Weather: overcast rain and yellow-grey fine-dust haze (미세먼지)
	var rain: float = sim.state.get("rain", 0.0)
	var pm_f := clampf((float(sim.state.get("pm25", 20.0)) - 25.0) / 60.0, 0.0, 1.0)
	var grey := Color(0.56, 0.59, 0.63).lerp(Color(0.05, 0.07, 0.10), night)
	var haze := Color(0.80, 0.76, 0.64).lerp(Color(0.12, 0.11, 0.10), night)
	top_col = top_col.lerp(grey, rain * 0.75).lerp(haze, pm_f * 0.55)
	hor_col = hor_col.lerp(grey, rain * 0.6).lerp(haze, pm_f * 0.8)
	sky_mat.set_shader_parameter("zenith_color", top_col)
	sky_mat.set_shader_parameter("horizon_color", hor_col)
	sky_mat.set_shader_parameter("cloud_coverage", lerpf(0.46, 0.95, rain))
	sun_light.light_energy *= 1.0 - 0.6 * rain - 0.2 * pm_f
	var env := world_env.environment
	env.fog_light_color = hor_col.lerp(Color(0.75, 0.82, 0.90), 0.3 * (1.0 - night) * (1.0 - pm_f))
	env.ambient_light_color = Color(0.50, 0.60, 0.75).lerp(Color(0.10, 0.14, 0.26), night)
	env.ambient_light_energy = lerpf(1.0, 0.62, night)
	env.tonemap_exposure = lerpf(lerpf(0.95, 1.0, sunset), 0.95, night)

	water_mat.set_shader_parameter("sky_reflect_color", hor_col * 0.9)
	RenderingServer.global_shader_parameter_set("cloud_shadow", 0.30 * (1.0 - night) * (1.0 - sunset * 0.6))
	sun_light.light_volumetric_fog_energy = lerpf(0.9, 1.5, sunset) * (1.0 - night)
	env.volumetric_fog_albedo = Color(0.92, 0.94, 1.0).lerp(Color(1.0, 0.80, 0.62), sunset).lerp(Color(0.5, 0.55, 0.7), night)
	renderer.set_night_factor(clampf(night * 1.2 + sunset * 0.25, 0.0, 1.0))
	RenderingServer.global_shader_parameter_set("city_night", clampf(night * 1.3 + sunset * 0.2, 0.0, 1.0))

func _setup_environment_and_sun() -> void:
	sun_light = DirectionalLight3D.new()
	sun_light.name = "DirectionalSun"
	sun_light.shadow_enabled = true
	sun_light.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	sun_light.directional_shadow_max_distance = 1200.0
	sun_light.directional_shadow_blend_splits = true
	sun_light.directional_shadow_split_1 = 0.06
	sun_light.directional_shadow_split_2 = 0.18
	sun_light.directional_shadow_split_3 = 0.45
	sun_light.shadow_bias = 0.04
	sun_light.shadow_normal_bias = 1.2
	sun_light.shadow_blur = 1.3
	sun_light.light_angular_distance = 0.6
	add_child(sun_light)

	sky_mat = ShaderMaterial.new()
	sky_mat.shader = load("res://shaders/sky_clouds.gdshader")
	var sky := Sky.new()
	sky.sky_material = sky_mat
	sky.radiance_size = Sky.RADIANCE_SIZE_128
	sky.process_mode = Sky.PROCESS_MODE_INCREMENTAL

	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 0.95
	env.tonemap_white = 6.0
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_sky_contribution = 0.72
	env.ambient_light_color = Color(0.50, 0.60, 0.75)
	env.ambient_light_energy = 1.0
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.ssr_enabled = true
	env.ssr_max_steps = 56
	env.ssr_fade_in = 0.12
	env.ssr_fade_out = 2.2
	env.ssr_depth_tolerance = 0.6
	env.ssao_enabled = true
	env.ssao_radius = 2.4
	env.ssao_intensity = 1.6
	env.ssao_power = 1.4
	env.ssao_detail = 0.6
	env.ssil_enabled = true
	env.ssil_radius = 6.0
	env.ssil_intensity = 0.8
	env.glow_enabled = true
	env.glow_intensity = 0.22
	env.glow_bloom = 0.05
	env.glow_hdr_threshold = 1.25
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SOFTLIGHT
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_EXPONENTIAL
	env.fog_density = 0.00011
	env.fog_aerial_perspective = 0.55
	env.fog_sky_affect = 0.18
	env.fog_sun_scatter = 0.22
	env.adjustment_enabled = true
	env.adjustment_saturation = 1.10
	env.adjustment_contrast = 1.05
	env.adjustment_brightness = 1.0

	# Signed-distance-field global illumination (multi-bounce sky & sun light), toggled by quality preset
	env.sdfgi_use_occlusion = true
	env.sdfgi_read_sky_light = true
	env.sdfgi_cascades = 6
	env.sdfgi_min_cell_size = 0.6
	env.sdfgi_y_scale = Environment.SDFGI_Y_SCALE_50_PERCENT
	env.sdfgi_energy = 1.0
	env.sdfgi_bounce_feedback = 0.45
	env.sdfgi_normal_bias = 1.1
	# Volumetric fog: sun shafts, light halos around street lamps at night, real aerial scattering
	env.volumetric_fog_density = 0.00045
	env.volumetric_fog_albedo = Color(0.92, 0.94, 1.0)
	env.volumetric_fog_anisotropy = 0.55
	env.volumetric_fog_length = 900.0
	env.volumetric_fog_detail_spread = 2.2
	env.volumetric_fog_gi_inject = 0.6
	env.volumetric_fog_ambient_inject = 0.25
	env.volumetric_fog_sky_affect = 0.0
	env.volumetric_fog_temporal_reprojection_enabled = true

	cam_attr = CameraAttributesPractical.new()
	# Eye adaptation (auto exposure) for natural brightness from noon to night
	cam_attr.auto_exposure_scale = 0.38
	cam_attr.auto_exposure_speed = 0.7
	cam_attr.auto_exposure_min_sensitivity = 75.0
	cam_attr.auto_exposure_max_sensitivity = 135.0
	cam_attr.dof_blur_far_enabled = false
	cam_attr.dof_blur_far_distance = 1100.0
	cam_attr.dof_blur_far_transition = 600.0
	cam_attr.dof_blur_amount = 0.05

	world_env = WorldEnvironment.new()
	world_env.environment = env
	world_env.camera_attributes = cam_attr
	add_child(world_env)

const CHUNK_SIZE: float = 1024.0
const LOD_STEPS := [16.0, 32.0, 64.0]
const LOD_RANGES := [[0.0, 2600.0], [2600.0, 6800.0], [6800.0, 0.0]]

func _setup_terrain_and_water() -> void:
	TerrainField.ensure_grid()
	terrain_mat = ShaderMaterial.new()
	terrain_mat.shader = load("res://shaders/terrain_splat.gdshader")
	terrain_mat.set_shader_parameter("water_level", TerrainField.WATER_LEVEL)
	terrain_mat.set_shader_parameter("city_center", Vector2(TerrainField.WORLD_CENTER, TerrainField.WORLD_CENTER))
	terrain_mat.set_shader_parameter("world_size", TerrainField.WORLD_SIZE)
	terrain_mat.set_shader_parameter("grass_normal", TextureKit.grass_normal())
	terrain_mat.set_shader_parameter("rock_normal", TextureKit.rock_normal())
	terrain_mat.set_shader_parameter("ground_detail", TextureKit.ground_detail())
	terrain_mat.set_shader_parameter("height_tex", TerrainField.height_texture())
	terrain_mat.set_shader_parameter("grid_step", TerrainField.GRID_STEP)
	terrain_mat.set_shader_parameter("grid_n", TerrainField.GRID_N)
	terrain_mat.set_shader_parameter("use_heightmap", true)
	terrain_mat.set_shader_parameter("real_map", 0.0 if TerrainField.map_id == "default" else 1.0)

	# 16 x 16 chunks of 1 km, three LODs each switched by engine visibility ranges
	var terrain_root := Node3D.new()
	terrain_root.name = "Terrain"
	add_child(terrain_root)
	var steps: Array = [32.0, 64.0] if is_mobile() else LOD_STEPS
	var ranges: Array = [[0.0, 2600.0], [2600.0, 0.0]] if is_mobile() else LOD_RANGES
	var lod_meshes: Array = []
	for st in steps:
		lod_meshes.append(TerrainField.build_chunk_grid(CHUNK_SIZE, st))
	var n := int(TerrainField.WORLD_SIZE / CHUNK_SIZE)
	for cz in range(n):
		for cx in range(n):
			var x0 := float(cx) * CHUNK_SIZE
			var z0 := float(cz) * CHUNK_SIZE
			var hr := TerrainField.chunk_height_range(x0, z0, CHUNK_SIZE)
			for l in range(steps.size()):
				var mi := MeshInstance3D.new()
				mi.mesh = lod_meshes[l]
				mi.material_override = terrain_mat
				mi.position = Vector3(x0 + CHUNK_SIZE * 0.5, 0.0, z0 + CHUNK_SIZE * 0.5)
				mi.custom_aabb = AABB(Vector3(-CHUNK_SIZE * 0.5, hr.x - 40.0, -CHUNK_SIZE * 0.5), Vector3(CHUNK_SIZE, hr.y - hr.x + 80.0, CHUNK_SIZE))
				var rg: Array = ranges[l]
				mi.visibility_range_begin = rg[0]
				mi.visibility_range_end = rg[1]
				mi.visibility_range_begin_margin = 0.0
				mi.visibility_range_end_margin = 0.0
				if l == steps.size() - 1 or is_mobile():
					mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				terrain_root.add_child(mi)

	# Cosmetic distant land beyond the map edge
	var outer_mat: ShaderMaterial = terrain_mat.duplicate()
	outer_mat.set_shader_parameter("use_heightmap", false)
	var outer := MeshInstance3D.new()
	outer.name = "OuterLand"
	outer.mesh = TerrainField.build_outer_ring()
	outer.material_override = outer_mat
	outer.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(outer)

	var w_mesh := TerrainField.build_water_mesh(4 if is_mobile() else 2)
	water_mat = ShaderMaterial.new()
	water_mat.shader = load("res://shaders/cities_water.gdshader")
	water_mat.set_shader_parameter("ripple_tex", TextureKit.water_ripples())
	water_mat.set_shader_parameter("swell_tex", TextureKit.water_swell())
	var water_mi := MeshInstance3D.new()
	water_mi.name = "RiverAndSeaWater"
	water_mi.mesh = w_mesh
	water_mi.material_override = water_mat
	water_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(water_mi)
	# Flood-plain water layer: raised with the river during 장마/태풍 floods
	flood_mi = MeshInstance3D.new()
	flood_mi.name = "FloodWater"
	flood_mi.mesh = TerrainField.build_water_mesh(4 if is_mobile() else 2, 3.6)
	flood_mi.material_override = water_mat
	flood_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	flood_mi.visible = false
	add_child(flood_mi)

	var outer_sea := MeshInstance3D.new()
	var sea_plane := PlaneMesh.new()
	sea_plane.size = Vector2(90000.0, 90000.0)
	var sea_mat := StandardMaterial3D.new()
	sea_mat.albedo_color = Color(0.05, 0.18, 0.28)
	sea_mat.roughness = 0.08
	sea_mat.metallic = 0.0
	outer_sea.mesh = sea_plane
	outer_sea.material_override = sea_mat
	outer_sea.position = Vector3(TerrainField.WORLD_CENTER, TerrainField.WATER_LEVEL - 0.4, TerrainField.WORLD_CENTER)
	outer_sea.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(outer_sea)

# ---------------------------------------------------------------------------
# Map mode & land purchase
# ---------------------------------------------------------------------------
func _set_map_mode(on: bool) -> void:
	if on == _map_mode:
		return
	_map_mode = on
	_cancel_draw()
	if on:
		hud.reset_tools()
		_cam_before_map = [cam.target, cam.yaw_deg, cam.pitch_deg, cam.distance]
		cam.target = Vector3(TerrainField.WORLD_CENTER, 30.0, TerrainField.WORLD_CENTER)
		cam.yaw_deg = 0.0
		cam.pitch_deg = 80.0
		cam.distance = 10500.0
	elif _cam_before_map.size() == 4:
		cam.target = _cam_before_map[0]
		cam.yaw_deg = _cam_before_map[1]
		cam.pitch_deg = _cam_before_map[2]
		cam.distance = _cam_before_map[3]
	renderer.set_map_mode(on, sim)
	hud.set_map_active(on)
	hud.hide_tooltip()

func _map_click(pos: Vector3) -> void:
	var t := CitySimulation.tile_of(pos)
	if sim.owned_tiles.has(t):
		return
	var why := sim.can_buy_tile(t)
	if why != "":
		hud.toast(why)
		return
	if _pending_tile == t and _pending_tile_t > 0.0:
		if sim.buy_tile(t):
			renderer.refresh_tiles(sim)
			audio.play("coin")
		_pending_tile = Vector2i(-1, -1)
	else:
		_pending_tile = t
		_pending_tile_t = 4.0
		hud.toast("토지 (%d, %d) 매입: ₩%s — 한 번 더 클릭하면 구매합니다" % [t.x, t.y, SkylinesHUD._fmt_num(sim.tile_cost(t))])

# ---------------------------------------------------------------------------
# Save / load
# ---------------------------------------------------------------------------
func _save_extra() -> Dictionary:
	return {
		"cam": [cam.target.x, cam.target.y, cam.target.z, cam.yaw_deg, cam.pitch_deg, cam.distance],
		"light": _light_mode, "speed": _speed_mult
	}

func _save_slot(slot: String, silent: bool = false) -> void:
	var err := SaveSystem.save(sim, slot, _save_extra())
	if err != "":
		hud.toast(err)
	elif not silent:
		hud.toast("저장 완료 (%s) · %s" % [slot, GameVersion.display()])
	hud.refresh_save_slots()

func _load_slot(slot: String) -> void:
	_set_map_mode(false)
	_cancel_draw()
	hud.reset_tools()
	hud.show_inspector({})
	var extra := {}
	var err := SaveSystem.load_into(sim, slot, extra)
	if err.begins_with("MAP:"):
		_switch_map(err.substr(4), "load:" + slot)
		return
	if err != "" and err != "OK_TERRAIN":
		hud.toast(err)
		return
	if extra.has("cam"):
		var c: Array = extra["cam"]
		cam.target = Vector3(c[0], c[1], c[2])
		cam.yaw_deg = c[3]; cam.pitch_deg = c[4]; cam.distance = c[5]
		cam.snap_immediately()
	if extra.has("light"):
		_light_mode = int(extra["light"])
		_apply_lighting()
	_set_speed(float(extra.get("speed", 1.0)))
	_autosave_t = 0.0
	hud.toast("불러오기 완료: %s%s" % [sim.state["city_name"], " (지형이 바뀐 이전 버전 세이브입니다)" if err == "OK_TERRAIN" else ""])

func _ensure_backup_dialog() -> void:
	if _backup_file_dialog != null:
		return
	_backup_file_dialog = FileDialog.new()
	_backup_file_dialog.access = FileDialog.ACCESS_FILESYSTEM
	_backup_file_dialog.use_native_dialog = false
	_backup_file_dialog.filters = PackedStringArray(["*.mvsave ; Metroville 3D 세이브 파일"])
	_backup_file_dialog.size = Vector2i(740, 480)
	_backup_file_dialog.file_selected.connect(_on_backup_file_chosen)
	hud.add_child(_backup_file_dialog)

func _on_backup_file_export() -> void:
	if is_mobile():
		var res := SaveSystem.export_backup_file(sim, _save_extra())
		if not bool(res.get("ok", false)):
			var err := str(res.get("error", "파일 내보내기 실패"))
			hud.toast(err)
			hud.set_backup_status(err, true)
			audio.play("error")
			return
		var kb := maxi(1, int(ceil(float(int(res.get("bytes", 0))) / 1024.0)))
		var p := str(res.get("path", ""))
		var msg := "백업 파일 저장 완료 (%d KB): %s" % [kb, p]
		if not bool(res.get("shared", false)):
			msg += " — 앱 삭제 대비로 '백업 코드 복사'도 함께 보관하세요"
		hud.toast(msg)
		hud.set_backup_status(msg, false)
		hud.refresh_backup_files()
		audio.play("coin")
		return
	_ensure_backup_dialog()
	_backup_dialog_mode = "export"
	_backup_file_dialog.file_mode = FileDialog.FILE_MODE_SAVE_FILE
	_backup_file_dialog.title = "세이브 파일 내보내기 (.mvsave)"
	_backup_file_dialog.current_dir = SaveSystem.backup_dir()
	_backup_file_dialog.current_file = SaveSystem.suggested_filename(sim)
	_backup_file_dialog.popup_centered()

func _on_backup_file_import(path: String) -> void:
	if not path.is_empty():
		_import_backup_file_now(path)
		return
	if is_mobile():
		hud.show_backup_modal()
		return
	_ensure_backup_dialog()
	_backup_dialog_mode = "import"
	_backup_file_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	_backup_file_dialog.title = "세이브 파일 불러오기 (.mvsave)"
	_backup_file_dialog.current_dir = SaveSystem.backup_dir()
	_backup_file_dialog.current_file = ""
	_backup_file_dialog.popup_centered()

func _on_backup_file_chosen(path: String) -> void:
	if _backup_dialog_mode == "export":
		var err := SaveSystem.export_to_file(sim, path, _save_extra())
		if err != "":
			hud.toast(err)
			hud.set_backup_status(err, true)
			audio.play("error")
		else:
			var target := path if path.to_lower().ends_with(SaveSystem.EXT) else path + SaveSystem.EXT
			var kb := maxi(1, int(ceil(float(FileAccess.get_file_as_bytes(target).size()) / 1024.0)))
			var msg := "백업 파일 내보내기 완료 (%d KB): %s" % [kb, target.get_file()]
			hud.toast(msg)
			hud.set_backup_status(msg, false)
			hud.refresh_backup_files()
			audio.play("coin")
	elif _backup_dialog_mode == "import":
		_import_backup_file_now(path)

func _import_backup_file_now(path: String) -> void:
	var res := SaveSystem.stage_file_to_slot(path, SaveSystem.IMPORT_SLOT)
	if not bool(res.get("ok", false)):
		var err := str(res.get("error", "세이브 파일을 불러올 수 없습니다"))
		hud.toast(err)
		hud.set_backup_status(err, true)
		audio.play("error")
		return
	hud.hide_backup_modal()
	_load_slot(SaveSystem.IMPORT_SLOT)
	hud.refresh_save_slots()
	audio.play("milestone")

func _on_backup_code_copy() -> void:
	var code := SaveSystem.export_code(sim, _save_extra())
	if code.is_empty():
		var err := "백업 코드 생성에 실패했습니다"
		hud.toast(err)
		hud.set_backup_status(err, true)
		audio.play("error")
		return
	DisplayServer.clipboard_set(code)
	var kb := maxi(1, int(ceil(float(code.length()) / 1024.0)))
	var msg := "백업 코드가 클립보드에 복사되었습니다 (%d KB) — 메모장·카톡 등에 붙여넣어 보관하세요" % kb
	hud.toast(msg)
	hud.set_backup_status(msg, false)
	audio.play("coin")

func _on_backup_code_import(code: String) -> void:
	var res := SaveSystem.stage_code_to_slot(code, SaveSystem.IMPORT_SLOT)
	if not bool(res.get("ok", false)):
		var err := str(res.get("error", "백업 코드를 복원할 수 없습니다"))
		hud.toast(err)
		hud.set_backup_status(err, true)
		audio.play("error")
		return
	hud.hide_backup_modal()
	_load_slot(SaveSystem.IMPORT_SLOT)
	hud.refresh_save_slots()
	audio.play("milestone")

# ---------------------------------------------------------------------------
# City Simulator Lab (What-If / OD & Isochrone / Shocks / Reports)
# ---------------------------------------------------------------------------
func _refresh_sim_panel() -> void:
	if sim_lab == null or hud == null:
		return
	var cmp := sim_lab.compare_with_baseline(sim)
	var od := sim_lab.last_od
	var exp_m := SimLab.explain_metrics(sim)
	var res := SimLab.resilience_report(sim)
	var demo := SimLab.analyze_demographics(sim)
	var clim := SimLab.analyze_climate_energy(sim)
	var audit := SimLab.audit_city(sim, od)
	hud.update_sim_panel(cmp, od, exp_m, res, demo, clim, audit)
	if _sim_od_on:
		renderer.set_od_overlay(od)
	if _sim_diff_metric != "" and (_sim_diff_metric == "flood_risk" or sim_lab.has_baseline()):
		renderer.set_diff_overlay(sim_lab.diff_grid(sim, _sim_diff_metric))

func _on_sim_baseline_capture() -> void:
	sim_lab.capture_baseline(sim, "기준선 (Day %d)" % int(sim.state["day"]), _save_extra())
	hud.toast("기준선(Baseline) 고정 완료 — 이제 정책·인프라를 바꾸고 고속 진행으로 효과를 비교하세요")
	audio.play("coin")
	_refresh_sim_panel()

func _on_sim_baseline_restore() -> void:
	if sim_lab.is_fast_forwarding:
		hud.toast("고속 시뮬레이션 진행 중입니다 — 먼저 '중단'을 누르세요")
		return
	if not sim_lab.has_baseline():
		hud.toast("먼저 '기준선 고정'을 눌러 스냅샷을 저장하세요")
		audio.play("error")
		return
	var extra := {}
	var err := sim_lab.restore_baseline(sim, extra)
	if err != "" and err != "OK_TERRAIN":
		hud.toast(err)
		audio.play("error")
		return
	_sim_diff_metric = ""
	hud.set_sim_diff_active("")
	renderer.clear_sim_overlays(sim)
	if renderer.gis_mode:
		renderer.set_gis_mode(true, sim)
	else:
		_busy = true
		await renderer.rebuild_world_async(sim, func(_f: float, _t: String): pass)
		_busy = false
	hud.toast("기준선(Day %d) 상태로 복원 완료" % int(sim.state["day"]))
	audio.play("milestone")
	_refresh_sim_panel()

func _on_sim_fast_forward(days: int) -> void:
	if sim_lab.is_fast_forwarding:
		hud.toast("이미 고속 시뮬레이션이 진행 중입니다")
		return
	if not sim_lab.has_baseline():
		sim_lab.capture_baseline(sim, "자동 기준선 (Day %d)" % int(sim.state["day"]), _save_extra())
	_busy = true
	hud.set_sim_progress(0, days)
	var budget_ms := 10 if is_mobile() else 16
	var res: Dictionary = await sim_lab.fast_forward_async(
		sim, days, get_tree(), int(sim.state.get("sim_seed", 42)),
		func(done: int, tot: int): hud.set_sim_progress(done, tot),
		budget_ms
	)
	hud.set_sim_progress(0, 0)
	if renderer.gis_mode:
		# 2D GIS ultralight mode skips 3D building mesh rebuild completely!
		renderer.set_gis_mode(true, sim)
		_busy = false
	else:
		await renderer.rebuild_world_async(sim, func(_f: float, _t: String): pass)
		_busy = false
	var done_d: int = int(res.get("days_done", days))
	var tag := "중단됨 (+%d일 반영)" % done_d if bool(res.get("canceled", false)) else "+%d일 고속 시뮬레이션 완료" % done_d
	hud.toast("%s (현재 Day %d)" % [tag, int(sim.state["day"])])
	audio.play("milestone")
	_refresh_sim_panel()

func _on_sim_scenario_save(slot: String) -> void:
	if not sim_lab.has_baseline():
		sim_lab.capture_baseline(sim, "기준선 (Day %d)" % int(sim.state["day"]), _save_extra())
	var rec := sim_lab.save_scenario_slot(sim, slot)
	hud.toast("대안 %s 저장 완료 — B/C %.2f · 30년 NPV ₩%s" % [str(rec["slot"]), float(rec["bc_ratio"]), SkylinesHUD._fmt_num(int(rec["npv"]))])
	audio.play("coin")
	_refresh_sim_panel()

func _on_sim_sweep(param: String) -> void:
	if sim_lab.is_fast_forwarding:
		hud.toast("이미 고속 시뮬레이션이 진행 중입니다")
		return
	_busy = true
	hud.set_sim_progress(0, 100)
	var res: Dictionary = await sim_lab.run_sensitivity_sweep_async(
		sim, param, get_tree(), 20,
		func(done: int, tot: int): hud.set_sim_progress(done, tot)
	)
	hud.set_sim_progress(0, 0)
	_busy = false
	if bool(res.get("ok", false)):
		var b: Dictionary = res.get("best", {})
		hud.toast("%s 스윕 완료 — 파레토 최적 %.0f%s (행복 %.1f%% · 수지 ₩%s)" % [
			str(res["label"]), float(b.get("value", 0.0)), str(res["unit"]), float(b.get("happiness", 0.0)), SkylinesHUD._fmt_num(int(b.get("daily_net", 0)))
		])
		audio.play("milestone")
	else:
		hud.toast("정책 민감도 스윕이 중단되었습니다")
	_refresh_sim_panel()

func _on_sim_period_changed(period: String) -> void:
	sim_lab.traffic_period = period
	TransportAnalytics.invalidate_cache()
	sim_lab.last_od = TransportAnalytics.compute_od_and_vc(sim, -1, period)
	hud.set_sim_period_active(period)
	hud.toast("교통 분석 시간대 전환: %s" % str(TransportAnalytics.PERIOD_LABELS.get(period, period)))
	audio.play("click")
	_refresh_sim_panel()

func _on_sim_traffic_control(key: String, on: bool) -> void:
	sim.set_traffic_control(key, on)
	TransportAnalytics.invalidate_cache()
	var nm := "스마트 신호 최적화" if key == "signal_opt" else "버스 우선신호"
	sim_lab.record_intervention(sim, "%s %s" % [nm, "ON" if on else "OFF"], "traffic")
	hud.toast("%s %s" % [nm, "활성화" if on else "해제"])
	audio.play("click")
	_refresh_sim_panel()

func _on_sim_audit_apply(action_id: String) -> void:
	if not sim_lab.has_baseline():
		sim_lab.capture_baseline(sim, "처방 전 기준선 (Day %d)" % int(sim.state["day"]), _save_extra())
	var res := sim_lab.apply_audit_action(sim, action_id)
	if bool(res.get("ok", false)):
		hud.toast("[처방 적용] %s" % str(res["message"]))
		audio.play("milestone")
	else:
		hud.toast(str(res.get("error", "처방 적용 실패")))
		audio.play("error")
	_refresh_sim_panel()

func _on_map_import_file(path: String) -> void:
	var low := path.to_lower()
	if low.ends_with(".geojson") or low.ends_with(".json"):
		var res := SimLab.import_geojson_roads(sim, path)
		if bool(res.get("ok", false)):
			renderer.request_roads_rebuild(sim)
			renderer.refresh_districts(sim)
			hud.toast("GeoJSON 가져오기 완료: 도로 %d구간 · 지구 %d개 추가" % [int(res["roads_added"]), int(res["districts_added"])])
			audio.play("milestone")
			_refresh_sim_panel()
		else:
			hud.toast(str(res.get("error", "GeoJSON 가져오기 실패")))
			audio.play("error")
	else:
		var res2 := TerrainField.import_heightmap_png(path)
		if bool(res2.get("ok", false)):
			TerrainField.boot_action = "new"
			get_tree().reload_current_scene()
		else:
			hud.toast(str(res2.get("error", "높이맵 PNG 가져오기 실패")))
			audio.play("error")

func _on_sim_gis_mode_toggled(on: bool) -> void:
	renderer.set_gis_mode(on, sim)
	hud.set_sim_gis_active(on)
	if on:
		sun_light.shadow_enabled = false
		if cam.pitch_deg < 60.0:
			cam.pitch_deg = 66.0
		if cam.distance < 850.0:
			cam.distance = 1100.0
		hud.toast("2D GIS 초경량 분석 모드 ON — 3D 건물·차량을 숨겨 대도시 시뮬레이션 성능을 극대화합니다")
	else:
		sun_light.shadow_enabled = (not is_mobile()) or _quality >= 1
		if renderer.pending_builds() > 0 or renderer.buildings_root.get_child_count() == 0:
			_busy = true
			await renderer.rebuild_world_async(sim, func(_f: float, _t: String): pass)
			_busy = false
		hud.toast("3D 도시 뷰 복귀")
	audio.play("click")
	_refresh_sim_panel()

func _on_sim_diff_overlay(metric: String) -> void:
	_sim_diff_metric = metric
	hud.set_sim_diff_active(metric)
	if metric == "":
		renderer.clear_sim_overlays(sim)
		if _sim_od_on:
			renderer.set_od_overlay(sim_lab.last_od)
		return
	if metric != "flood_risk" and not sim_lab.has_baseline():
		hud.toast("지도 차이(Diff) 오버레이를 보려면 먼저 '기준선 고정' 후 고속 진행하세요")
		_sim_diff_metric = ""
		hud.set_sim_diff_active("")
		return
	var dg := sim_lab.diff_grid(sim, metric)
	renderer.set_diff_overlay(dg)
	if metric == "flood_risk":
		hud.toast("불투수 · 국지 침수 위험도 오버레이 표시 (빨강=침수 고위험 · 초록=투수 녹지)")
	else:
		hud.toast("지도 차이 오버레이 표시: %s (초록=개선 · 빨강=악화)" % metric)
	if is_mobile():
		hud.set_sim_minimized(true, "지도 분석 (%s)" % ("침수위험" if metric == "flood_risk" else metric))

func _on_sim_od_toggle(on: bool) -> void:
	_sim_od_on = on
	hud.set_sim_od_active(on)
	if on:
		sim_lab.last_od = TransportAnalytics.compute_od_and_vc(sim, -1, sim_lab.traffic_period)
		renderer.set_od_overlay(sim_lab.last_od)
		hud.toast("3D OD 통행 욕구선 표시 (주황=승용차 중심 · 시안=대중교통 중심)")
		if is_mobile():
			var s: Dictionary = sim_lab.last_od.get("summary", {})
			hud.set_sim_minimized(true, "OD 욕구선 · 평균 통근 %.1f분 · 최대 V/C %.2f" % [float(s.get("avg_commute_min", 0.0)), float(s.get("max_vc", 0.0))])
	else:
		renderer.set_od_overlay({})
	_refresh_sim_panel()

func _on_sim_iso_tool(mode: String, minutes: float) -> void:
	_iso_mode = mode
	_iso_minutes = minutes
	hud.set_sim_iso_active(mode)
	if mode == "":
		renderer.set_isochrone_overlay({})
		hud.toast("등시선 분석 해제")
		return
	hud.reset_tools()
	var m_txt := "도보" if mode == "walk" else ("대중교통" if mode == "transit" else "차량")
	hud.toast("%s %d분 등시선 분석 활성화 — 지도에서 기준 지점을 클릭하세요" % [m_txt, int(minutes)])
	if is_mobile():
		hud.set_sim_minimized(true, "%s %d분 등시선 — 지도에서 기준 지점을 탭하세요" % [m_txt, int(minutes)])

func _run_isochrone_at(pos: Vector3) -> void:
	var iso := TransportAnalytics.compute_isochrone(sim, pos, _iso_mode, _iso_minutes)
	sim_lab.last_iso = iso
	renderer.set_isochrone_overlay(iso)
	hud.show_isochrone_result(iso)
	if bool(iso.get("ok", false)):
		audio.play("click")
	else:
		hud.toast(str(iso.get("error", "등시선 분석 실패")))
		audio.play("error")

func _on_sim_shock(kind: String) -> void:
	if kind == "clear":
		sim_lab.clear_shocks(sim)
		hud.toast("모든 스트레스 테스트 충격이 해제되었습니다")
		audio.play("coin")
		_refresh_sim_panel()
		return
	var res := sim_lab.inject_shock(sim, kind)
	if not bool(res.get("ok", false)):
		hud.toast(str(res.get("error", "충격 주입 실패")))
		audio.play("error")
		return
	hud.toast(str(res["message"]))
	if res.has("focus"):
		cam.focus_on(res["focus"], 360.0)
	audio.play("error")
	_refresh_sim_panel()

func _on_sim_export_report(fmt: String) -> void:
	var res: Dictionary = {}
	match fmt:
		"csv": res = sim_lab.export_csv(sim)
		"geojson": res = sim_lab.export_geojson(sim)
		"html": res = sim_lab.export_html_report(sim)
	if bool(res.get("ok", false)):
		hud.toast("리포트 저장 완료: %s" % str(res["path"]))
		audio.play("coin")
	else:
		hud.toast(str(res.get("error", "리포트 내보내기 실패")))
		audio.play("error")

# ---------------------------------------------------------------------------
# Graphics quality presets (engine feature toggles) & reflection probe
# ---------------------------------------------------------------------------
func _setup_reflection_probe() -> void:
	# One large probe over the city gives glass towers and cars real reflections of the skyline
	probe = ReflectionProbe.new()
	probe.name = "CityReflectionProbe"
	probe.size = Vector3(3200.0, 900.0, 3200.0)
	probe.position = Vector3(TerrainField.WORLD_CENTER, 70.0, TerrainField.WORLD_CENTER)
	probe.origin_offset = Vector3.ZERO
	probe.max_distance = 2600.0
	probe.update_mode = ReflectionProbe.UPDATE_ONCE
	probe.intensity = 0.85
	probe.box_projection = false
	probe.interior = false
	probe.enable_shadows = true
	probe.ambient_mode = ReflectionProbe.AMBIENT_DISABLED
	add_child(probe)

func _load_quality() -> int:
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS_PATH) == OK and cfg.has_section_key("graphics", "quality"):
		return clampi(int(cfg.get_value("graphics", "quality", 2)), 0, 3)
	# First launch. Scripted runs (screenshots, tests) keep the fixed default so their output is comparable.
	if not OS.get_cmdline_user_args().is_empty():
		return 1 if OS.has_feature("mobile") else 2
	_auto_q = true
	return _detect_quality()

# Starting point from the GPU kind; _auto_quality_tick then measures real frame rate and steps down if needed
func _detect_quality() -> int:
	if is_mobile():
		return 0
	if RenderingServer.get_rendering_device() == null:
		return 1
	match RenderingServer.get_video_adapter_type():
		RenderingDevice.DEVICE_TYPE_DISCRETE_GPU:
			return 2
		RenderingDevice.DEVICE_TYPE_CPU:
			return 0
	return 1

# First-launch auto tuning: after a short warm-up, average the frame rate for a few seconds; below ~28 fps the
# quality drops one level and is measured again. The result is saved; changing quality by hand ends it.
var _auto_q: bool = false
var _auto_t: float = 0.0
var _auto_acc: float = 0.0
var _auto_frames: int = 0
const AUTO_Q_MIN_FPS := 28.0

func _auto_quality_tick(delta: float) -> void:
	_auto_t += delta
	if _auto_t < 4.0:
		return
	_auto_acc += delta
	_auto_frames += 1
	if _auto_acc < 6.0:
		return
	var fps := float(_auto_frames) / _auto_acc
	print("AUTO_QUALITY q=%d fps=%.1f" % [_quality, fps])
	_auto_t = 0.0
	_auto_acc = 0.0
	_auto_frames = 0
	if fps < AUTO_Q_MIN_FPS and _quality > 0:
		_apply_quality(_quality - 1, false)
		hud.toast("프레임이 낮아(%.0f fps) 그래픽 품질을 '%s'(으)로 자동 조정했습니다. 설정에서 바꿀 수 있습니다." % [fps, QUALITY_NAMES[_quality]])
		return
	_auto_q = false
	_save_quality(_quality)

func _save_quality(q: int) -> void:
	_save_setting("graphics", "quality", q)

func _save_setting(section: String, key: String, v) -> void:
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS_PATH)
	cfg.set_value(section, key, v)
	cfg.save(SETTINGS_PATH)

# Phones and tablets (or --mobile on desktop, to preview the phone layout and budgets)
static func is_mobile() -> bool:
	return OS.has_feature("mobile") or "--mobile" in OS.get_cmdline_user_args()

# ---------------------------------------------------------------------------
# UI size. The HUD is laid out for a 1280x720 canvas; on a phone that canvas is stretched over a ~7 cm tall
# screen and every label and button ends up a few millimetres high. The content scale factor enlarges the
# whole UI to a physical size close to Android's recommended touch targets (the 3D view is not affected).
# The player's choice (작게 · 보통 · 크게 · 아주 크게) multiplies the automatic factor.
# ---------------------------------------------------------------------------
const UI_SIZE_MULT := [0.85, 1.0, 1.18, 1.36]

func _load_ui_size() -> int:
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS_PATH) == OK and cfg.has_section_key("ui", "size"):
		return clampi(int(cfg.get_value("ui", "size", 1)), 0, 3)
	return 1

static func auto_ui_scale(screen_px: Vector2, dpi: float) -> float:
	var w := maxf(screen_px.x, screen_px.y)
	var h := minf(screen_px.x, screen_px.y)
	var stretch := minf(w / 1280.0, h / 720.0)
	if stretch <= 0.0:
		return 1.0
	if dpi <= 0.0:
		dpi = 400.0
	# 1 UI unit ≈ 1.15 dp (Android density-independent pixel = dpi/160 px); never shrink, and keep at least
	# ~430 units of height so the dock, tool tray and panels still fit
	var f := 1.15 * dpi / 160.0 / stretch
	return clampf(f, 1.0, h / stretch / 430.0)

func _apply_ui_scale(size_idx: int) -> void:
	var f := 1.0
	var forced := false
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--ui-scale="):
			f = float(arg.substr(11))
			forced = true
	if not forced and is_mobile():
		f = auto_ui_scale(Vector2(DisplayServer.screen_get_size()), float(DisplayServer.screen_get_dpi()))
	if not forced:
		f *= UI_SIZE_MULT[clampi(size_idx, 0, 3)]
	get_window().content_scale_factor = maxf(f, 0.5)

func _apply_quality(q: int, save: bool) -> void:
	_quality = q
	var env := world_env.environment
	env.ssao_enabled = q >= 1
	env.ssr_enabled = q >= 1
	env.ssil_enabled = q >= 2
	env.volumetric_fog_enabled = q >= 2
	env.sdfgi_enabled = q >= 3
	env.fog_density = 0.00006 if q >= 2 else 0.00011
	env.glow_enabled = true
	cam_attr.dof_blur_far_enabled = false
	# Auto exposure stays off: with the dark night sky it over-brightened the scene and clipped lit windows to white
	cam_attr.auto_exposure_enabled = false
	if probe != null:
		probe.visible = q >= 2
		_probe_dirty = true
		_probe_timer = 0.0
	var vp := get_viewport()
	vp.use_taa = q >= 2
	vp.msaa_3d = Viewport.MSAA_2X if q >= 1 else Viewport.MSAA_DISABLED
	vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED if q >= 2 else Viewport.SCREEN_SPACE_AA_FXAA
	# Lower presets render the 3D scene at reduced resolution (FSR upscaling on Forward+; the UI stays sharp)
	if RenderingServer.get_rendering_device() != null:
		vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR if q <= 1 else Viewport.SCALING_3D_MODE_BILINEAR
		vp.scaling_3d_scale = [0.7, 0.85, 1.0, 1.0][q]
	else:
		vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
		vp.scaling_3d_scale = 0.75 if q == 0 else 1.0
	RenderingServer.directional_shadow_atlas_set_size([2048, 4096, 4096, 8192][q], true)
	RenderingServer.directional_soft_shadow_filter_set_quality([RenderingServer.SHADOW_QUALITY_SOFT_LOW, RenderingServer.SHADOW_QUALITY_SOFT_MEDIUM, RenderingServer.SHADOW_QUALITY_SOFT_HIGH, RenderingServer.SHADOW_QUALITY_SOFT_ULTRA][q])
	RenderingServer.positional_soft_shadow_filter_set_quality(RenderingServer.SHADOW_QUALITY_SOFT_MEDIUM)
	RenderingServer.environment_set_ssao_quality([RenderingServer.ENV_SSAO_QUALITY_VERY_LOW, RenderingServer.ENV_SSAO_QUALITY_MEDIUM, RenderingServer.ENV_SSAO_QUALITY_HIGH, RenderingServer.ENV_SSAO_QUALITY_ULTRA][q], true, 0.5, 2, 50, 300)
	RenderingServer.environment_set_volumetric_fog_volume_size(64 if q >= 3 else 48, 64 if q >= 3 else 48)
	sun_light.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS if q >= 1 else DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	sun_light.light_angular_distance = 0.6 if q >= 2 else 0.0
	renderer.set_street_light_budget([0, 16, 48, 96][q])
	renderer.B.particles_enabled = q >= 1
	var prev_sig := "%s|%d|%s|%s|%.2f|%s|%.0f|%.0f" % [renderer.batched_roads, renderer.road_detail, renderer.B.mobile_simple, renderer.B.no_labels, renderer.forest_scale, renderer.shadow_proxies, renderer.road_vis_range, renderer.bld_vis_range]
	sun_light.shadow_enabled = true
	renderer.shadow_proxies = true
	renderer.batched_roads = false
	renderer.road_detail = 2
	renderer.road_vis_range = 0.0
	renderer.road_stream_cap = 0.0
	renderer.bld_vis_range = 0.0
	renderer.simple_buildings_from = CityRenderer.SIMPLE_BUILDINGS_FROM
	renderer.forest_scale = 1.0
	renderer.forest_vis_range = 5200.0
	renderer.road_stream_near = CityRenderer.ROAD_STREAM_NEAR
	renderer.road_area_budget_usec = 8000
	renderer.max_icons = 400
	renderer.B.mobile_simple = false
	renderer.B.no_labels = false
	RenderingServer.global_shader_parameter_set("low_gfx", 0.0)
	if cam != null:
		cam.far = 60000.0
	if sim != null:
		sim.vehicle_limit = 300
		sim.fleet.max_units = 120
		sim.tick_interval_mul = 1.0
	_shadow_cap = 7000.0
	renderer.veh_cap = CityRenderer.MAX_VEHICLES
	var peds := CityRenderer.MAX_PEDS
	Engine.max_fps = 0
	if is_mobile():
		_apply_mobile_quality(q, vp)
		peds = [0, 80, 220, 420][q]
	var new_sig := "%s|%d|%s|%s|%.2f|%s|%.0f|%.0f" % [renderer.batched_roads, renderer.road_detail, renderer.B.mobile_simple, renderer.B.no_labels, renderer.forest_scale, renderer.shadow_proxies, renderer.road_vis_range, renderer.bld_vis_range]
	if peds != renderer.ped_cap:
		renderer.ped_cap = peds
		if sim != null and not _busy and prev_sig == new_sig:
			renderer.respawn_pedestrians(sim.roads)
	hud.set_quality_label(QUALITY_NAMES[q], q)
	if save:
		_save_quality(q)
		hud.toast("그래픽 품질: %s" % QUALITY_NAMES[q])
	if prev_sig != new_sig and sim != null and not _busy and not _booting:
		_rebuild_for_quality()

# Phones render with the Compatibility (OpenGL ES) renderer on a small, hot, battery-powered GPU with a
# 2.5K+ panel. The biggest wins: draw the 3D scene at a fraction of the panel resolution (the UI stays sharp),
# cap the frame rate (120 Hz panels otherwise burn power for nothing), fewer shadow cascades over a shorter
# range, and smaller crowds.
var _shadow_cap: float = 7000.0

func _apply_mobile_quality(q: int, vp: Viewport) -> void:
	vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
	vp.scaling_3d_scale = [0.45, 0.58, 0.75, 1.0][q]
	vp.msaa_3d = Viewport.MSAA_2X if q >= 3 else Viewport.MSAA_DISABLED
	vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA if q == 2 else Viewport.SCREEN_SPACE_AA_DISABLED
	vp.use_taa = false
	Engine.max_fps = [30, 45, 60, 60][q]
	# Mobile large-city priority: q=0 turns off shadows, batches all roads & buildings into 256 m chunks,
	# drops Label3D signs & street furniture, trims forest & shader noise so mega-cities (Seoul/NY) run smoothly.
	sun_light.shadow_enabled = q >= 1
	renderer.shadow_proxies = q >= 1
	RenderingServer.directional_shadow_atlas_set_size([1024, 1024, 2048, 4096][q], true)
	RenderingServer.directional_soft_shadow_filter_set_quality(RenderingServer.SHADOW_QUALITY_HARD if q <= 2 else RenderingServer.SHADOW_QUALITY_SOFT_LOW)
	sun_light.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL if q <= 1 else (DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS if q == 2 else DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS)
	sun_light.light_angular_distance = 0.0
	_shadow_cap = [0.0, 900.0, 1800.0, 4000.0][q]
	world_env.environment.glow_enabled = q >= 2
	RenderingServer.global_shader_parameter_set("low_gfx", 1.0 if q <= 1 else 0.0)
	renderer.batched_roads = q <= 1
	renderer.road_detail = [0, 1, 2, 2][q]
	renderer.road_vis_range = 0.0
	renderer.road_stream_cap = [3000.0, 4500.0, 0.0, 0.0][q]
	renderer.bld_vis_range = [3800.0, 5500.0, 0.0, 0.0][q]
	renderer.simple_buildings_from = [0, 400, 2500, CityRenderer.SIMPLE_BUILDINGS_FROM][q]
	renderer.B.mobile_simple = q <= 1
	renderer.B.no_labels = q <= 1
	renderer.forest_scale = [0.08, 0.22, 0.50, 1.0][q]
	renderer.forest_vis_range = [2200.0, 3200.0, 4200.0, 5200.0][q]
	renderer.road_stream_near = [1800.0, 2000.0, 2200.0, CityRenderer.ROAD_STREAM_NEAR][q]
	renderer.road_area_budget_usec = [4000, 5000, 6500, 8000][q]
	renderer.max_icons = [60, 120, 240, 400][q]
	renderer.veh_cap = [45, 95, 160, 220][q]
	if sim != null:
		sim.vehicle_limit = [50, 100, 170, 260][q]
		sim.fleet.max_units = [24, 48, 80, 120][q]
		sim.tick_interval_mul = [2.4, 1.6, 1.2, 1.0][q]
	renderer.set_street_light_budget([0, 6, 20, 48][q])
	if cam != null:
		cam.far = [16000.0, 24000.0, 40000.0, 60000.0][q]
	if probe != null:
		probe.visible = q >= 3

func _rebuild_for_quality() -> void:
	_busy = true
	loading.set_progress(0.05, "그래픽 설정 적용 중…")
	loading.visible = true
	loading.modulate = Color(1, 1, 1, 1)
	await renderer.rebuild_world_async(sim, func(f: float, t: String): loading.set_progress(0.05 + 0.90 * f, t))
	loading.visible = false
	_busy = false

# ---------------------------------------------------------------------------
# Headless screenshot presets (CI / docs)
# ---------------------------------------------------------------------------
func _parse_cli_screenshot_args() -> void:
	if RealCities.is_real():
		_real_view()
	else:
		cam.set_downtown_view()
	cam.snap_immediately()
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--screenshot="):
			_shot_path = arg.substr(13)
			_shot_frames_left = int(OS.get_environment("MV_SHOT_FRAMES")) if OS.has_environment("MV_SHOT_FRAMES") else 40
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--cam="):
			# --cam=dx,dz,yaw,pitch,dist (offsets from the map centre) for precise debug shots
			var v := arg.substr(6).split(",")
			if v.size() >= 5:
				var tx := TerrainField.WORLD_CENTER + float(v[0])
				var tz := TerrainField.WORLD_CENTER + float(v[1])
				cam.target = Vector3(tx, TerrainField.sample_height(tx, tz), tz)
				cam.yaw_deg = float(v[2]); cam.pitch_deg = float(v[3]); cam.distance = float(v[4])
		if arg == "--nohud":
			hud.visible = false
		if arg == "--drawprobe":
			_drawprobe_i = 0
		if arg.begins_with("--hide="):   # profiling: hide renderer layers by node name ("labels" = Label3D signs)
			for nm in arg.substr(7).split(","):
				if nm == "labels":
					for l in renderer.find_children("*", "Label3D", true, false):
						(l as Node3D).visible = false
				elif renderer.has_node(nm):
					(renderer.get_node(nm) as Node3D).visible = false
		if arg.begins_with("--info="):
			call_deferred("_set_infoview", arg.substr(7))
		if arg.begins_with("--speed="):
			_set_speed(float(arg.substr(8)))
		if arg.begins_with("--month="):
			var mo := clampi(int(arg.substr(8)), 1, 12)
			var base := (int(sim.state["day"]) - 1) / CitySimulation.DAYS_PER_YEAR * CitySimulation.DAYS_PER_YEAR
			sim.state["day"] = base + (mo - 1) * CitySimulation.DAYS_PER_MONTH + 2
			sim.state["snow"] = 0.9 if (mo == 12 or mo <= 2) else 0.0
			sim.run_tick(0.0)
		match arg:
			"--preset=splash_sunset":
				hud.visible = false
				sim.state["day"] = 105
				sim.state["snow"] = 0.0
				sim.state["rain"] = 0.0
				sim.state["pm25"] = 6.0
				sim.state["unlock_all"] = true
				sim.state["treasury"] = 2000000
				_light_mode = LightPreset.SUNSET
				_apply_lighting()
				# Cinema-grade golden twilight: deep royal-indigo zenith melting into amber-coral sunset
				sky_mat.set_shader_parameter("zenith_color", Color(0.07, 0.15, 0.36))
				sky_mat.set_shader_parameter("horizon_color", Color(1.0, 0.54, 0.27))
				sky_mat.set_shader_parameter("sun_glow_color", Color(1.0, 0.72, 0.36))
				sky_mat.set_shader_parameter("cloud_lit_color", Color(1.0, 0.78, 0.56))
				sky_mat.set_shader_parameter("cloud_shadow_color", Color(0.24, 0.22, 0.38))
				sky_mat.set_shader_parameter("cloud_coverage", 0.56)
				water_mat.set_shader_parameter("sky_reflect_color", Color(0.95, 0.56, 0.34))
				renderer.set_night_factor(0.76)
				RenderingServer.global_shader_parameter_set("city_night", 0.82)
				_weather_t = -999.0
				var cx := TerrainField.WORLD_CENTER
				var cz := TerrainField.WORLD_CENTER
				# Lush spring cherry blossoms along the downtown waterfront promenade
				sim.plant_trees(Vector3(cx - 115.0, 24.0, cz - 35.0), 75.0, 2)
				sim.plant_trees(Vector3(cx - 115.0, 24.0, cz + 65.0), 75.0, 2)
				renderer.rebuild_landscape(sim)
				cam.set_process(false)
				cam.fov = 44.0
				cam.near = 2.0
				cam.global_position = Vector3(cx + 158.0, 60.0, cz + 106.0)
				cam.look_at(Vector3(cx - 210.0, 88.0, cz - 14.0), Vector3.UP)
				_speed_mult = 0.0
			"--preset=splash_day":
				hud.visible = false
				sim.state["day"] = 105
				sim.state["snow"] = 0.0
				sim.state["rain"] = 0.0
				sim.state["pm25"] = 8.0
				_light_mode = LightPreset.DAY
				_apply_lighting()
				_weather_t = -999.0
				var cx2 := TerrainField.WORLD_CENTER
				var cz2 := TerrainField.WORLD_CENTER
				cam.set_process(false)
				cam.fov = 44.0
				cam.near = 2.0
				cam.global_position = Vector3(cx2 + 185.0, 74.0, cz2 + 150.0)
				cam.look_at(Vector3(cx2 - 210.0, 72.0, cz2 + 5.0), Vector3.UP)
				_speed_mult = 0.0
			"--preset=splash_loading":
				loading.reset("도시 시뮬레이션 및 3D 도로망 구성 중…")
				loading.set_progress(0.68, "도시 시뮬레이션 및 3D 도로망 구성 중…")
				loading._shown = 0.68
				loading._layout_bar()
				loading.visible = true
				_speed_mult = 0.0
			"--preset=policy":
				sim.state["unlock_all"] = true
				sim.set_policy("recycling", true)
				sim.set_policy("transit_free", true)
				sim.set_policy("birth", true)
				hud.toggle_policy_panel()
			"--preset=scenario":
				_start_scenario("monsoon")
				for i in range(int(CitySimulation.DAY_SECONDS) * 2):
					sim.step_frame(1.0, 1.0)
			"--preset=tutorial":
				_start_tutorial()
			"--preset=aichat":
				_ai_chat_demo()
			"--preset=mcp":
				_start_new_city()
				cam.snap_immediately()
				ai_panel.toggle(true)
				ai_panel.show_settings(true)
				_shot_frames_left = int(OS.get_environment("MV_SHOT_FRAMES")) if OS.has_environment("MV_SHOT_FRAMES") else 300
			"--preset=flood":
				sim.trigger_flood(2.6)
				sim.state["flood_phase"] = "peak"
				sim.state["flood_level"] = 2.6
				sim.run_tick(0.0)
				_speed_mult = 0.0
				var fz: float = TerrainField.WORLD_CENTER + 120.0
				cam.target = Vector3(TerrainField.river_center_x(fz) - 40.0, 20.0, fz)
				cam.yaw_deg = 230.0; cam.pitch_deg = 30.0; cam.distance = 420.0
			"--preset=stats":
				for i in range(int(CitySimulation.DAY_SECONDS) * 10):
					sim.step_frame(1.0, 1.0)
				hud.toggle_stats_panel()
			"--preset=satellite":
				cam.set_satellite_overview()
			"--preset=closeup":
				cam.target = Vector3(TerrainField.WORLD_CENTER - 230.0, 28.0, TerrainField.WORLD_CENTER - 20.0)
				cam.yaw_deg = 46.0; cam.pitch_deg = 30.0; cam.distance = 190.0
			"--preset=street":
				cam.target = Vector3(TerrainField.WORLD_CENTER + 330.0, 28.0, TerrainField.WORLD_CENTER + 50.0)
				cam.yaw_deg = 140.0; cam.pitch_deg = 22.0; cam.distance = 120.0
			"--preset=menu":
				_save_slot("slot1")
				_load_slot("slot1")
				hud._toggle_panel(hud._menu_panel)
			"--preset=map":
				call_deferred("_set_map_mode", true)
			"--preset=region":
				cam.target = Vector3(TerrainField.WORLD_CENTER - 600.0, 30.0, TerrainField.WORLD_CENTER + 800.0)
				cam.yaw_deg = 200.0; cam.pitch_deg = 30.0; cam.distance = 7000.0
			"--preset=river":
				cam.target = Vector3(TerrainField.river_center_x(2400.0), 18.0, 2400.0)
				cam.yaw_deg = 60.0; cam.pitch_deg = 28.0; cam.distance = 110.0
			"--preset=industry":
				cam.target = Vector3(TerrainField.WORLD_CENTER - 330.0, 30.0, TerrainField.WORLD_CENTER - 270.0)
				cam.yaw_deg = 200.0; cam.pitch_deg = 22.0; cam.distance = 170.0
			"--preset=district":
				# industrial land split west→east into three specialised districts, a named residential 동, district tool on
				sim.state["unlock_all"] = true
				var inds: Array = sim.buildings.filter(func(b): return b["type"] == "ind")
				inds.sort_custom(func(a, b): return a["pos"].x < b["pos"].x)
				var specs := ["agri", "logistics", "hightech"]
				var centre := Vector3.ZERO
				for gi in range(3):
					var grp: Array = inds.slice(gi * inds.size() / 3, (gi + 1) * inds.size() / 3)
					if grp.is_empty():
						continue
					var c := Vector3.ZERO
					for b in grp:
						c += b["pos"]
					c /= float(grp.size())
					centre += c / 3.0
					var did := sim.create_district(c, 70.0, "")
					sim.set_district_spec(did, specs[gi])
				var did2 := sim.create_district(Vector3(TerrainField.WORLD_CENTER + 80.0, 0.0, TerrainField.WORLD_CENTER), 200.0, "")
				sim.set_district_policy(did2, "walk", true)
				renderer.flush_build_queue(true)
				_on_tool_selected("district", "paint")
				if not sim.districts.list.is_empty():
					hud.show_district(int(sim.districts.list[1]["id"]) if sim.districts.list.size() > 1 else int(sim.districts.list[0]["id"]))
				cam.target = centre + Vector3(0, 20, 0)
				cam.yaw_deg = 200.0; cam.pitch_deg = 34.0; cam.distance = 330.0
			"--preset=utility":
				# a reservoir and lines across open land, power info view
				sim.state["unlock_all"] = true
				sim.state["treasury"] = 2000000
				var ut := CityAITools.new(sim, null)
				ut.execute("place_building", {"type": "reservoir", "x": 330, "y": -300})
				ut.execute("place_building", {"type": "wind", "x": 520, "y": -620})
				renderer.refresh_utility(sim)
				renderer.flush_build_queue(true)
				cam.target = CityAITools.to_world(380, -560) + Vector3(0, 25, 0)
				cam.yaw_deg = 150.0; cam.pitch_deg = 30.0; cam.distance = 330.0
			"--preset=traffic":
				# one-way street + signal queue at a busy crossroads, seen from street level
				var best := -1
				var cc := Vector3(TerrainField.WORLD_CENTER, 0, TerrainField.WORLD_CENTER)
				for nid in sim.roads.nodes.keys():
					if sim.roads.is_signalized(nid) and (best < 0 or sim.roads.nodes[nid]["pos"].distance_to(cc) < sim.roads.nodes[best]["pos"].distance_to(cc)):
						best = nid
				for s in sim.roads.segments.values():
					if int(s["type"]) == RoadNetwork.RoadType.TWO_LANE and (s["start_id"] == best or s["end_id"] == best):
						sim.set_oneway(s["id"], 1 if s["end_id"] == best else -1)
						break
				for i in range(int(OS.get_environment("MV_SVC_STEPS")) if OS.has_environment("MV_SVC_STEPS") else 120):
					sim.step_frame(0.1, 1.0)
				sim.state["time_hours"] = 13.0
				if best > 0:
					cam.target = sim.roads.nodes[best]["pos"] + Vector3(0, 2, 0)
				cam.yaw_deg = float(OS.get_environment("MV_YAW")) if OS.has_environment("MV_YAW") else 35.0; cam.pitch_deg = float(OS.get_environment("MV_PITCH")) if OS.has_environment("MV_PITCH") else 68.0; cam.distance = float(OS.get_environment("MV_DIST")) if OS.has_environment("MV_DIST") else 110.0
				_speed_mult = 0.0
			"--preset=routes":
				for _i in range(60):
					sim.step_frame(0.15, 1.0)
				renderer.sync_vehicles(sim)
				var best_sid := -1
				var best_n := -1
				var best_pos := Vector3(TerrainField.WORLD_CENTER, 24.0, TerrainField.WORLD_CENTER)
				for sid in sim.roads.segments.keys():
					var info := sim.routes_for_segment(int(sid), 40)
					var tot := int(info["total"])
					if tot > best_n:
						best_n = tot
						best_sid = int(sid)
						best_pos = sim.roads.sample_pos(sim.roads.segments[sid], 0.5)
				if best_sid > 0:
					_select_road(best_sid)
				cam.target = best_pos + Vector3(0, 10, 0)
				cam.yaw_deg = 32.0; cam.pitch_deg = 52.0; cam.distance = 420.0
				_speed_mult = 0.0
			"--preset=transit_mgr":
				for _i in range(25):
					sim.step_frame(0.2, 1.0)
				renderer.set_transit_overlay(true)
				hud.toggle_transit_panel()
				cam.target = Vector3(TerrainField.WORLD_CENTER, 24.0, TerrainField.WORLD_CENTER)
				cam.yaw_deg = 24.0; cam.pitch_deg = 48.0; cam.distance = 860.0
				_speed_mult = 0.0
			"--preset=veh_follow":
				for _i in range(50):
					sim.step_frame(0.15, 1.0)
				renderer.sync_vehicles(sim)
				var chosen: Dictionary = {}
				for b in sim.buses:
					chosen = b
					break
				if chosen.is_empty():
					for v in sim.vehicles:
						if (v.get("segs", []) as Array).size() >= 3:
							chosen = v
							break
				if chosen.is_empty() and not sim.vehicles.is_empty():
					chosen = sim.vehicles[0]
				if not chosen.is_empty():
					_select_vehicle(chosen)
					_start_follow(int(chosen["id"]))
					cam.yaw_deg = rad_to_deg(float(chosen.get("yaw", 0.0))) + 18.0
				cam.pitch_deg = 48.0; cam.distance = 88.0
				_speed_mult = 0.0
			"--preset=sound":
				hud._toggle_panel(hud._menu_panel)
				var msc := hud._menu_panel.get_child(0) as ScrollContainer
				get_tree().create_timer(0.4).timeout.connect(func(): msc.scroll_vertical = 640)
				audio.play("milestone")
			"--preset=backup_menu":
				hud._toggle_panel(hud._menu_panel)
				var bmsc := hud._menu_panel.get_child(0) as ScrollContainer
				get_tree().create_timer(0.3).timeout.connect(func(): bmsc.scroll_vertical = 500)
				_speed_mult = 0.0
			"--preset=backup":
				hud.show_backup_modal()
				_speed_mult = 0.0
			"--preset=sim_whatif":
				sim_lab.capture_baseline(sim, "기준선", _save_extra())
				sim.set_policy("transit_free", true)
				sim.set_policy("dust", true)
				_busy = true
				sim_lab.fast_forward(sim, 30, 42)
				_busy = false
				renderer.rebuild_world(sim)
				hud.toggle_sim_panel()
				hud.select_sim_tab(0)
				_on_sim_diff_overlay("lv")
				_refresh_sim_panel()
				cam.target = Vector3(TerrainField.WORLD_CENTER - 100.0, 24.0, TerrainField.WORLD_CENTER)
				cam.yaw_deg = 25.0; cam.pitch_deg = 48.0; cam.distance = 860.0
				_speed_mult = 0.0
			"--preset=sim_od":
				hud.toggle_sim_panel()
				hud.select_sim_tab(1)
				_on_sim_od_toggle(true)
				cam.target = Vector3(TerrainField.WORLD_CENTER - 140.0, 24.0, TerrainField.WORLD_CENTER)
				cam.yaw_deg = 28.0; cam.pitch_deg = 46.0; cam.distance = 980.0
				_speed_mult = 0.0
			"--preset=sim_isochrone":
				hud.toggle_sim_panel()
				hud.select_sim_tab(1)
				_on_sim_iso_tool("transit", 30.0)
				_run_isochrone_at(Vector3(TerrainField.WORLD_CENTER - 180.0, 24.0, TerrainField.WORLD_CENTER - 40.0))
				cam.target = Vector3(TerrainField.WORLD_CENTER - 180.0, 24.0, TerrainField.WORLD_CENTER - 40.0)
				cam.yaw_deg = 24.0; cam.pitch_deg = 52.0; cam.distance = 1150.0
				_speed_mult = 0.0
			"--preset=sim_shock":
				hud.toggle_sim_panel()
				hud.select_sim_tab(4)
				_on_sim_shock("heatwave")
				_speed_mult = 0.0
			"--preset=sim_v2_overview":
				sim_lab.capture_baseline(sim, "기준선", _save_extra())
				sim.set_traffic_control("signal_opt", true)
				sim.set_policy("transit_free", true)
				sim_lab.fast_forward(sim, 20, 42)
				sim_lab.save_scenario_slot(sim, "A", "대중교통 무료+신호")
				sim_lab.run_sensitivity_sweep(sim, "tax", 10)
				hud.toggle_sim_panel()
				hud.select_sim_tab(0)
				_refresh_sim_panel()
				_speed_mult = 0.0
			"--preset=sim_v2_audit":
				hud.toggle_sim_panel()
				hud.select_sim_tab(2)
				_refresh_sim_panel()
				_speed_mult = 0.0
			"--preset=sim_v2_climate":
				hud.toggle_sim_panel()
				hud.select_sim_tab(3)
				_on_sim_diff_overlay("flood_risk")
				_refresh_sim_panel()
				cam.target = Vector3(TerrainField.WORLD_CENTER - 120.0, 24.0, TerrainField.WORLD_CENTER)
				cam.yaw_deg = 24.0; cam.pitch_deg = 52.0; cam.distance = 1040.0
				_speed_mult = 0.0
			"--preset=sim_gis_mobile":
				_on_sim_gis_mode_toggled(true)
				_on_sim_od_toggle(true)
				_on_sim_iso_tool("transit", 30.0)
				_run_isochrone_at(Vector3(TerrainField.WORLD_CENTER - 160.0, 24.0, TerrainField.WORLD_CENTER - 20.0))
				hud.set_sim_minimized(true)
				cam.target = Vector3(TerrainField.WORLD_CENTER - 120.0, 24.0, TerrainField.WORLD_CENTER)
				cam.yaw_deg = 20.0; cam.pitch_deg = 66.0; cam.distance = 1220.0
				_speed_mult = 0.0
			"--preset=mobile_v123_marquee":
				hud._select_category("zoning")
				hud._brush = "marquee"
				hud._refresh_opts()
				_brush = "marquee"
				_sub = "1"
				cam.target = Vector3(TerrainField.WORLD_CENTER - 130.0, 24.0, TerrainField.WORLD_CENTER + 40.0)
				cam.yaw_deg = 24.0; cam.pitch_deg = 48.0; cam.distance = 440.0
				cam.snap_immediately()
				_marquee_active = true
				_marquee_dezone = false
				_marquee_start = Vector3(TerrainField.WORLD_CENTER - 220.0, 22.0, TerrainField.WORLD_CENTER - 80.0)
				_marquee_end = Vector3(TerrainField.WORLD_CENTER - 70.0, 22.0, TerrainField.WORLD_CENTER + 10.0)
				_shot_hover = _marquee_end
				_speed_mult = 0.0
			"--preset=mobile_v123_grid":
				hud._select_category("roads")
				hud._grid_road = true
				hud._curved = false
				hud._refresh_opts()
				_grid_road = true
				_curved = false
				cam.target = Vector3(TerrainField.WORLD_CENTER - 320.0, 24.0, TerrainField.WORLD_CENTER + 160.0)
				cam.yaw_deg = 22.0; cam.pitch_deg = 52.0; cam.distance = 520.0
				cam.snap_immediately()
				_draw_has_start = true
				_draw_start = Vector3(TerrainField.WORLD_CENTER - 460.0, 22.0, TerrainField.WORLD_CENTER + 40.0)
				_shot_hover = Vector3(TerrainField.WORLD_CENTER - 240.0, 22.0, TerrainField.WORLD_CENTER + 170.0)
				_sync_touch_context()
				_speed_mult = 0.0
			"--preset=budget":
				sim.set_budget("power", 0.8)
				sim.set_budget("police", 1.25)
				sim.set_budget("transit", 1.4)
				sim.set_budget("garbage", 0.6)
				var vb: Dictionary = {}
				for b in sim.buildings:
					if b["zoned"]:
						vb = b
						break
				if not vb.is_empty():
					var vid: int = vb["id"]
					undo.single("건물 철거", _rect_at(vb["pos"], 30.0), func(): return sim.bulldoze_by_id(vid))
					_after_undoable()
				hud.toggle_econ_panel()
				hud.show_budget_tab()
			"--preset=roundabout":
				sim.state["unlock_all"] = true
				sim.state["treasury"] = 2000000
				var rc := CityAITools.to_world(560, 140)
				sim.place_road_prefab("roundabout_l", rc, 0.0)
				sim.place_road_prefab("diamond_ic", CityAITools.to_world(560, -110), 0.0)
				# Also showcase bus-only road & pedestrian cobblestone street branching out of the roundabout
				var b_a := CityAITools.to_world(560 + 66, 140)
				var b_b := CityAITools.to_world(560 + 210, 140)
				sim.build_road(b_a, b_b, RoadNetwork.RoadType.BUS_LANE)
				var p_a := CityAITools.to_world(560, 140 + 66)
				var p_b := CityAITools.to_world(560, 140 + 210)
				sim.build_road(p_a, p_b, RoadNetwork.RoadType.PEDESTRIAN)
				renderer.rebuild_roads(sim)
				hud.set_roads_tab(1)
				hud._select_category("roads")
				cam.target = CityAITools.to_world(560, 60) + Vector3(0, 10, 0)
				cam.yaw_deg = 32.0; cam.pitch_deg = 48.0; cam.distance = 380.0
				_speed_mult = 0.0
			"--preset=milestone":
				hud.show_milestone_popup(2)
				cam.target = Vector3(TerrainField.WORLD_CENTER, 24.0, TerrainField.WORLD_CENTER)
				cam.yaw_deg = 24.0; cam.pitch_deg = 44.0; cam.distance = 620.0
				_speed_mult = 0.0
			"--preset=road_guides":
				sim.state["treasury"] = 500000
				var g_a := CityAITools.to_world(520, 180)
				var g_b := CityAITools.to_world(680, 180)
				sim.build_road(g_a, g_b, RoadNetwork.RoadType.FOUR_LANE)
				renderer.rebuild_roads(sim)
				hud.set_roads_tab(0)
				hud._select_category("roads")
				_draw_start = sim.roads.find_nearest_node(g_b, 15.0).get("pos", g_b)
				_draw_has_start = true
				_draw_has_mid = false
				_shot_hover = _draw_start + Vector3(5.0, 0.0, -96.0)   # ~3° off 90° -> snaps to exact 직각 90° in open upper-right view!
				cam.target = _draw_start + Vector3(-20, 4, -40)
				cam.yaw_deg = 22.0; cam.pitch_deg = 50.0; cam.distance = 240.0
				_speed_mult = 0.0
			"--preset=landscape":
				sim.state["unlock_all"] = true
				sim.state["treasury"] = 2000000
				# Find river east bank inside owned tiles near WORLD_CENTER
				var z0 := TerrainField.WORLD_CENTER - 140.0
				var z1 := TerrainField.WORLD_CENTER + 140.0
				var bank_x := func(zz: float) -> float:
					var rx := TerrainField.river_center_x(zz)
					for step in range(4, 160):
						var xx := rx + float(step) * 3.0
						if TerrainField.sample_height(xx, zz) >= TerrainField.WATER_LEVEL + 0.6:
							return xx
					return rx + 80.0
				var x0: float = bank_x.call(z0)
				var x1: float = bank_x.call(z1)
				var mid_z := (z0 + z1) * 0.5
				var xm: float = bank_x.call(mid_z)
				sim.build_quay(Vector3(x0, 0.0, z0), Vector3(xm, 0.0, mid_z))
				sim.build_quay(Vector3(xm, 0.0, mid_z), Vector3(x1, 0.0, z1))
				# Sculpt a gentle scenic hill behind the promenade + plant cherry blossoms & pines
				var hill_c := Vector3(xm + 78.0, 0.0, mid_z - 28.0)
				for _k in range(6):
					sim.terraform(hill_c, 62.0, "raise", 0.0, 2.2)
				sim.terraform(hill_c, 68.0, "smooth", 0.0, 1.0)
				TerrainField.refresh_texture()
				for oz in [-95.0, -55.0, -15.0, 25.0, 65.0, 100.0]:
					var bx: float = bank_x.call(mid_z + oz)
					sim.plant_trees(Vector3(bx + 20.0, 0.0, mid_z + oz), 26.0, 2)
				sim.plant_trees(hill_c + Vector3(12.0, 0.0, -10.0), 48.0, 0)
				sim.plant_trees(hill_c + Vector3(8.0, 0.0, 48.0), 42.0, 1)
				renderer.rebuild_landscape(sim)
				hud.set_park_tab(1)
				hud._select_category("park")
				cam.target = Vector3(xm + 12.0, TerrainField.WATER_LEVEL + 4.0, mid_z)
				cam.yaw_deg = 248.0; cam.pitch_deg = 34.0; cam.distance = 220.0
				_speed_mult = 0.0
			"--preset=parks_power":
				sim.state["unlock_all"] = true
				sim.state["treasury"] = 2000000
				var ra := CityAITools.to_world(480, 200)
				var rb := CityAITools.to_world(800, 200)
				sim.build_road(ra, rb, RoadNetwork.RoadType.FOUR_LANE)
				renderer.rebuild_roads(sim)
				# Line up all 5 new buildings cleanly along both sides of the avenue
				sim.place_service("plaza", CityAITools.to_world(520, 172), 0.0)
				sim.place_service("sports_park", CityAITools.to_world(600, 170), 0.0)
				sim.place_service("botanical", CityAITools.to_world(700, 166), 0.0)
				sim.place_service("coal_plant", CityAITools.to_world(530, 232), PI)
				sim.place_service("gas_plant", CityAITools.to_world(640, 234), PI)
				renderer.flush_build_queue(true)
				hud.set_park_tab(0)
				hud._select_category("park")
				_tool = "inspect"
				renderer.hide_ghost()
				hud.hide_tooltip()
				cam.target = CityAITools.to_world(612, 166) + Vector3(0, 8, 0)
				cam.yaw_deg = 16.0; cam.pitch_deg = 40.0; cam.distance = 295.0
				_speed_mult = 0.0
			"--preset=signal":
				var cc2 := Vector3(TerrainField.WORLD_CENTER, 0, TerrainField.WORLD_CENTER)
				var js: Array = sim.roads.nodes.keys().filter(func(n): return sim.roads.can_control_signal(n))
				js.sort_custom(func(a, b): return sim.roads.nodes[a]["pos"].distance_to(cc2) < sim.roads.nodes[b]["pos"].distance_to(cc2))
				if js.size() > 1:
					sim.set_signal_mode(js[1], RoadNetwork.SIG_OFF)
					undo.single("교차로 신호 변경", _rect_at(sim.roads.nodes[js[0]]["pos"], 6.0), func(): return sim.set_signal_mode(js[0], RoadNetwork.SIG_ON))
					_after_undoable()
					cam.target = sim.roads.nodes[js[0]]["pos"] + Vector3(0, 2, 0)
					_shot_hover = sim.roads.nodes[js[0]]["pos"]
				hud.set_roads_tab(1)
				hud._select_category("roads")
				hud._pick_item("signal")
				_on_tool_selected("signal", "")
				cam.yaw_deg = 35.0; cam.pitch_deg = 52.0; cam.distance = 150.0
				_speed_mult = 0.0
			"--preset=farm", "--preset=pavilion", "--preset=bikepath":
				var key: String = {"--preset=farm": "farm", "--preset=pavilion": "pavilion", "--preset=bikepath": "path"}[arg]
				if renderer.landscape_spots.has(key):
					cam.target = renderer.landscape_spots[key] + Vector3(0, 2, 0)
				cam.yaw_deg = 30.0; cam.pitch_deg = float({"farm": 35.0, "pavilion": 22.0, "path": 30.0}[key]); cam.distance = float({"farm": 260.0, "pavilion": 45.0, "path": 220.0}[key])
			"--preset=korea":
				# heritage district of hanok + market, community centre and library in the demo city
				sim.state["unlock_all"] = true
				sim.state["treasury"] = 2000000
				var houses: Array = sim.buildings.filter(func(b): return b["type"] == "res_low")
				if not houses.is_empty():
					var hc: Vector3 = houses[0]["pos"]
					var did := sim.create_district(hc, 120.0, "북촌동")
					sim.set_district_policy(did, "heritage", true)
					var kt := CityAITools.new(sim, null)
					var lp := CityAITools.to_local(hc)
					kt.execute("place_building", {"type": "market", "x": lp[0] + 120, "y": lp[1]})
					kt.execute("place_building", {"type": "community", "x": lp[0] - 60, "y": lp[1] + 120})
					kt.execute("place_building", {"type": "library", "x": lp[0] + 60, "y": lp[1] - 120})
					sim.run_tick(0.0)
					renderer.flush_build_queue(true)
					cam.target = hc + Vector3(0, 10, 0)
				cam.yaw_deg = float(OS.get_environment("MV_YAW")) if OS.has_environment("MV_YAW") else 210.0; cam.pitch_deg = 50.0; cam.distance = float(OS.get_environment("MV_DIST")) if OS.has_environment("MV_DIST") else 150.0
			"--preset=late":
				# late-game landmarks on open land east of the river
				sim.state["unlock_all"] = true
				sim.state["treasury"] = 5000000
				var lt := CityAITools.new(sim, null)
				for spec in [["ktx", 520, 200], ["ballpark", 560, -120], ["convention", 380, 320]]:
					print("LATE ", spec[0], " ", CityAITools.summarize(lt.execute("place_building", {"type": spec[0], "x": spec[1], "y": spec[2]})))
				sim.run_tick(0.0)
				renderer.flush_build_queue(true)
				cam.target = CityAITools.to_world(500, 100) + Vector3(0, 20, 0)
				cam.yaw_deg = 200.0; cam.pitch_deg = 38.0; cam.distance = 480.0
			"--preset=peds":
				# close-up on a busy sidewalk downtown
				_peds_shot = true
				cam.yaw_deg = float(OS.get_environment("MV_YAW")) if OS.has_environment("MV_YAW") else 60.0
				cam.pitch_deg = 10.0; cam.distance = float(OS.get_environment("MV_DIST")) if OS.has_environment("MV_DIST") else 9.0
			"--preset=uw_naeson", "--preset=uw_baegun", "--preset=uw_station", "--preset=uw_hall", "--preset=uw_icd", "--preset=uw_sat", \
					"--preset=ny_midtown", "--preset=ny_downtown", "--preset=ny_park", "--preset=ny_sat", "--preset=ny_skyline", \
					"--preset=seoul_cbd", "--preset=seoul_han", "--preset=seoul_gangnam", "--preset=seoul_yeouido", "--preset=seoul_sat":
				# real-city views: [x, y, yaw, pitch, distance]
				var v: Array = {"--preset=uw_naeson": [800, 4500, 210, 40, 1400], "--preset=uw_baegun": [2900, 4100, 200, 30, 1700],
					"--preset=uw_station": [-1700, -2700, 20, 36, 1300], "--preset=uw_hall": [0, 0, 200, 42, 1000],
					"--preset=uw_icd": [-1000, -1350, 330, 40, 1100], "--preset=uw_sat": [1200, 1000, 0, 72, 10500],
					"--preset=ny_midtown": [-760, -1700, 200, 24, 2300], "--preset=ny_downtown": [-3000, -6800, 160, 22, 2400],
					"--preset=ny_park": [-200, 300, 200, 40, 3200], "--preset=ny_sat": [-200, -1200, 0, 72, 10500],
					"--preset=ny_skyline": [-1500, -4000, 110, 12, 5200],
					"--preset=seoul_cbd": [-1768, 3000, 200, 26, 2600], "--preset=seoul_han": [-1000, -800, 160, 18, 5200],
					"--preset=seoul_gangnam": [3800, -3900, 200, 24, 2800], "--preset=seoul_yeouido": [-6400, -1500, 150, 24, 2600],
					"--preset=seoul_sat": [-500, 0, 0, 72, 12000]}[arg]
				cam.target = CityAITools.to_world(float(v[0]), float(v[1])) + Vector3(0, 20, 0)
				cam.yaw_deg = float(v[2]); cam.pitch_deg = float(v[3]); cam.distance = float(v[4])
			"--preset=factory":
				var west: Dictionary = {}
				for b in sim.buildings:
					if b["type"] == "ind" and (west.is_empty() or b["pos"].x < west["pos"].x):
						west = b
				if not west.is_empty():
					cam.target = west["pos"] + Vector3(0, 28, 0)
				cam.yaw_deg = 270.0; cam.pitch_deg = 14.0; cam.distance = 130.0
			"--preset=services":
				# a fire ~500 m from the station: follow the engine on its way, ambulances/patrols/cargo around
				var fs: Dictionary = {}
				for b in sim.buildings:
					if b["type"] == "fire":
						fs = b
						break
				var tgt: Dictionary = {}
				for b in sim.buildings:
					if b["zoned"] and b["status"] == "active" and not fs.is_empty():
						var dd := Vector2(b["pos"].x - fs["pos"].x, b["pos"].z - fs["pos"].z).length()
						if dd > 380.0 and dd < 600.0:
							tgt = b
							break
				if not tgt.is_empty():
					sim.ignite(tgt)
					for i in range(int(OS.get_environment("MV_SVC_STEPS")) if OS.has_environment("MV_SVC_STEPS") else 50):
						sim.step_frame(0.1, 1.0)
					for u in sim.fleet.units:
						if u["svc"] == "fire":
							cam.target = u["pos"] + Vector3(0, 3, 0)
				cam.yaw_deg = 30.0; cam.pitch_deg = 30.0; cam.distance = 75.0
				_speed_mult = 0.0
			"--preset=fire":
				for b in sim.buildings:
					if b["type"] == "res_high" and b["status"] == "active":
						sim.ignite(b)
						renderer.update_building(b)
						cam.target = b["pos"] + Vector3(0, b["h"] * 0.8, 0)
						break
				cam.yaw_deg = 40.0; cam.pitch_deg = 55.0; cam.distance = 190.0
				_speed_mult = 0.0
			"--preset=nightstreet":
				_light_mode = LightPreset.NIGHT
				_apply_lighting()
				cam.target = Vector3(TerrainField.WORLD_CENTER + 236.0, 26.0, TerrainField.WORLD_CENTER - 20.0)
				cam.yaw_deg = 120.0; cam.pitch_deg = 26.0; cam.distance = 70.0
			"--preset=macro":
				cam.target = Vector3(TerrainField.WORLD_CENTER + 236.0, 26.0, TerrainField.WORLD_CENTER - 20.0)
				cam.yaw_deg = 120.0; cam.pitch_deg = 24.0; cam.distance = 46.0
			"--preset=suburb":
				cam.target = Vector3(TerrainField.WORLD_CENTER - 420.0, 28.0, TerrainField.WORLD_CENTER - 20.0)
				cam.yaw_deg = 20.0; cam.pitch_deg = 32.0; cam.distance = 170.0
			"--preset=sunset":
				_light_mode = LightPreset.SUNSET
				_apply_lighting()
				cam.target = Vector3(TerrainField.WORLD_CENTER, 24.0, TerrainField.WORLD_CENTER - 60.0)
				cam.yaw_deg = 22.0; cam.pitch_deg = 24.0; cam.distance = 900.0
			"--preset=forest":
				cam.target = Vector3(TerrainField.WORLD_CENTER - 700.0, 28.0, TerrainField.WORLD_CENTER - 300.0)
				cam.yaw_deg = 20.0; cam.pitch_deg = 26.0; cam.distance = 140.0
			"--preset=autotest":
				_autotest()
			"--preset=complex":
				for b in sim.buildings:
					if b["type"] == "apt_complex":
						cam.target = b["pos"] + Vector3(0, 20, 0)
						cam.yaw_deg = rad_to_deg(b["yaw"]) + 30.0
						break
				cam.pitch_deg = 30.0; cam.distance = 260.0
			"--preset=tunnel":
				cam.target = Vector3(TerrainField.WORLD_CENTER + 420.0, 40.0, TerrainField.WORLD_CENTER - 1000.0)
				cam.yaw_deg = 150.0; cam.pitch_deg = 24.0; cam.distance = 260.0
			"--preset=viaduct":
				cam.target = Vector3(TerrainField.WORLD_CENTER - 760.0, 30.0, TerrainField.WORLD_CENTER - 300.0)
				cam.yaw_deg = 340.0; cam.pitch_deg = 18.0; cam.distance = 190.0
			"--preset=expressway":
				var ez: float = TerrainField.WORLD_CENTER - 300.0
				cam.target = Vector3(TerrainField.river_center_x(ez) - 60.0, 26.0, ez)
				cam.yaw_deg = 250.0; cam.pitch_deg = 22.0; cam.distance = 170.0
			"--preset=villa":
				cam.target = Vector3(TerrainField.WORLD_CENTER - 420.0, 28.0, TerrainField.WORLD_CENTER + 60.0)
				cam.yaw_deg = 60.0; cam.pitch_deg = 28.0; cam.distance = 120.0
			"--preset=station":
				var best: Dictionary = {}
				for b in sim.buildings:
					if b["type"] == "metro_station" and (best.is_empty() or b["pos"].x > best["pos"].x):
						best = b
				if not best.is_empty():
					cam.target = best["pos"] + Vector3(0, 4, 0)
				cam.yaw_deg = 30.0; cam.pitch_deg = 42.0; cam.distance = 85.0
			"--preset=transit":
				hud.set_active_infoview("transit")
				_set_infoview("transit")
				cam.target = Vector3(TerrainField.WORLD_CENTER, 30.0, TerrainField.WORLD_CENTER)
				cam.yaw_deg = 0.0; cam.pitch_deg = 60.0; cam.distance = 1500.0
			"--preset=zonetool":
				hud.select_tool_external("zoning")
				hud.set_active_infoview("zoning")
				_set_infoview("zoning")
			"--preset=transittool":
				hud.select_tool_external("transit")
			"--preset=night":
				_light_mode = LightPreset.NIGHT
				_apply_lighting()
			"--preset=infoview":
				hud.set_active_infoview("landvalue")
				_set_infoview("landvalue")
			"--preset=zoning":
				hud.select_tool_external("zoning")
			"--preset=newcity":
				_start_new_city()
				hud.select_tool_external("roads")
			"--preset=grow":
				# fast-forward simulated growth on a fresh city with zoned land
				_start_new_city()
				var cx: float = TerrainField.WORLD_CENTER
				var cz: float = TerrainField.WORLD_CENTER
				sim.state["treasury"] = 500000
				sim.build_road(Vector3(cx - 175.0, 24.0, cz + 140.0), Vector3(cx - 175.0, 24.0, cz - 60.0), RoadNetwork.RoadType.TWO_LANE)
				sim.build_road(Vector3(cx - 260.0, 24.0, cz + 60.0), Vector3(cx - 90.0, 24.0, cz + 60.0), RoadNetwork.RoadType.TWO_LANE)
				sim.build_road(Vector3(cx - 260.0, 24.0, cz - 20.0), Vector3(cx - 90.0, 24.0, cz - 20.0), RoadNetwork.RoadType.TWO_LANE)
				for c in sim.zones.cells.values():
					c["zone"] = ZoneGrid.Zone.RES_LOW if c["pos"].z > cz + 20.0 else (ZoneGrid.Zone.COM_LOW if c["pos"].x > cx - 175.0 else ZoneGrid.Zone.IND)
				sim.place_service("wind", Vector3(cx - 300.0, 24.0, cz + 180.0), 0.0)
				sim.place_service("wind", Vector3(cx - 330.0, 24.0, cz + 190.0), 0.0)
				sim.place_service("water", Vector3(cx + 25.0, 24.0, cz + 150.0), 0.0)
				for i in range(90):
					sim.step_frame(1.0, 1.0)
					if i % 10 == 0:
						print("grow step ", i, " b=", sim.buildings.size(), " mem=", OS.get_static_memory_usage() / 1000000)
				cam.target = Vector3(cx - 175.0, 24.0, cz + 40.0)
				cam.yaw_deg = 30.0; cam.pitch_deg = 38.0; cam.distance = 300.0
				hud.select_tool_external("zoning")
			"--preset=v124_trade_hubs":
				sim.state["treasury"] = 2000000
				sim.state["milestone"] = 8
				var cz0: float = TerrainField.WORLD_CENTER + 620.0
				var rx0: float = TerrainField.river_center_x(cz0)
				# Place seaport on right riverbank facing river (-Z -> -X with yaw=+PI/2), cargo_rail inland, and airport beside them
				var sp_pos := Vector3(rx0 + TerrainField.river_half_width(cz0) + 52.0, 0.0, cz0)
				sp_pos.y = TerrainField.sample_height(sp_pos.x, sp_pos.z)
				var cr_pos := Vector3(sp_pos.x + 92.0, 0.0, cz0 + 18.0)
				cr_pos.y = TerrainField.sample_height(cr_pos.x, cr_pos.z)
				var ap_pos := Vector3(sp_pos.x + 115.0, 0.0, cz0 - 110.0)
				ap_pos.y = TerrainField.sample_height(ap_pos.x, ap_pos.z)
				sim.place_service("seaport", sp_pos, PI * 0.5)
				sim.place_service("cargo_rail", cr_pos, 0.0)
				sim.place_service("airport", ap_pos, 0.0)
				sim.run_tick(0.0)
				renderer.refresh_icons(sim)
				hud.refresh_telemetry(sim)
				hud.select_tool_external("urban")
				_on_tool_selected("select", "")
				cam.target = Vector3(sp_pos.x + 65.0, sp_pos.y + 8.0, cz0 - 38.0)
				cam.yaw_deg = 42.0; cam.pitch_deg = 32.0; cam.distance = 250.0
			"--preset=v124_city_event":
				sim.state["treasury"] = 2000000
				sim.state["milestone"] = 8
				sim.state["time_hours"] = 18.25
				var bp_b: Dictionary = {}
				for b in sim.buildings:
					if b["type"] == "ballpark":
						bp_b = b
						break
				if bp_b.is_empty():
					var p0 := Vector3(TerrainField.WORLD_CENTER - 320.0, 0.0, TerrainField.WORLD_CENTER + 420.0)
					p0.y = TerrainField.sample_height(p0.x, p0.z)
					if sim.place_service("ballpark", p0, 0.0) and not sim.buildings.is_empty():
						bp_b = sim.buildings[sim.buildings.size() - 1]
				sim.trigger_city_event("ballpark")
				sim.run_tick(0.0)
				_light_mode = LightPreset.SUNSET
				_apply_lighting()
				renderer.refresh_icons(sim)
				hud.refresh_telemetry(sim)
				if not bp_b.is_empty():
					hud.show_inspector(bp_b)
					cam.target = bp_b["pos"] + Vector3(0.0, 18.0, 0.0)
				cam.yaw_deg = 35.0; cam.pitch_deg = 26.0; cam.distance = 220.0
			"--preset=v125_vehicle_path":
				sim.step_frame(0.5, 1.0)
				renderer.sync_vehicles(sim)
				var pick_v: Dictionary = {}
				for v in sim.vehicles:
					if (v.get("segs", []) as Array).size() >= 4:
						pick_v = v
						break
				if pick_v.is_empty() and not sim.vehicles.is_empty():
					pick_v = sim.vehicles[0]
				if not pick_v.is_empty():
					_select_vehicle(pick_v)
					var vp := renderer.vehicle_visual_pos(sim, int(pick_v["id"]))
					cam.target = vp + Vector3(0.0, 3.0, 0.0)
					cam.yaw_deg = 25.0; cam.pitch_deg = 54.0; cam.distance = 185.0
			"--preset=v125_citizen_inspector":
				sim.state["time_hours"] = 8.4
				renderer.update_ambient(0.1, sim.roads)
				var pick_p: Dictionary = {}
				for p in renderer._peds:
					if float(p.get("speed", 0.0)) > 0.5:
						pick_p = p
						break
				if pick_p.is_empty() and not renderer._peds.is_empty():
					pick_p = renderer._peds[0]
				if not pick_p.is_empty():
					var wp: Vector3 = pick_p.get("wpos", pick_p["pos"])
					cam.target = wp + Vector3(0.0, 1.4, 0.0)
					cam.yaw_deg = 32.0; cam.pitch_deg = 26.0; cam.distance = 36.0
					cam.snap_immediately()
					renderer.update_ambient(0.1, sim.roads, int(pick_p["id"]))
					_select_citizen(pick_p)
					hud.refresh_telemetry(sim)
	if cam.is_processing():
		cam.snap_immediately()

# ---------------------------------------------------------------------------
# Scripted input play-test (drives the real mouse event path) — used by CI screenshots
# ---------------------------------------------------------------------------
func _send_click(world: Vector3, button: int = MOUSE_BUTTON_LEFT) -> void:
	# Injected events are in window pixels; the viewport may be stretched (content scale)
	var sp: Vector2 = get_viewport().get_final_transform() * cam.unproject_position(world)
	var mm := InputEventMouseMotion.new()
	mm.position = sp
	mm.global_position = sp
	Input.parse_input_event(mm)
	Input.warp_mouse(sp)
	await get_tree().process_frame
	await get_tree().process_frame
	for pressed in [true, false]:
		var mb := InputEventMouseButton.new()
		mb.button_index = button
		mb.pressed = pressed
		mb.position = sp
		mb.global_position = sp
		Input.parse_input_event(mb)
		await get_tree().process_frame

# Scripted AI conversation (pair with a mock or real endpoint via LLM_PROVIDER / LLM_BASE_URL / LLM_API_KEY)
func _ai_chat_demo() -> void:
	_shot_frames_left = -1
	_start_new_city()
	cam.snap_immediately()
	ai_panel.toggle(true)
	await get_tree().process_frame
	var prompt := OS.get_environment("AI_PROMPT") if OS.has_environment("AI_PROMPT") else "고속도로 근처에 작은 주택가를 만들고 전기와 물도 공급해 줘"
	# frame-gap probe: longest wall-clock time between two frames while the AI works (profiling)
	var gap := {"last": Time.get_ticks_usec(), "max": 0, "n": 0, "over100": 0}
	var probe := func():
		var now := Time.get_ticks_usec()
		var g: int = now - int(gap["last"])
		gap["max"] = maxi(int(gap["max"]), g)
		gap["n"] = int(gap["n"]) + 1
		if g > 100000: gap["over100"] = int(gap["over100"]) + 1
		gap["last"] = now
	get_tree().process_frame.connect(probe)
	var t_ai := Time.get_ticks_msec()
	await ai_agent.send(prompt)
	# wait for queued road/building work to finish too
	for i in range(30):
		await get_tree().process_frame
	get_tree().process_frame.disconnect(probe)
	print("AIGAP total_ms=%d frames=%d max_gap_ms=%d frames_over_100ms=%d" % [Time.get_ticks_msec() - t_ai, gap["n"], int(gap["max"]) / 1000, gap["over100"]])
	print("AICHAT done history=%d segs=%d cells=%d buildings=%d money=%d" % [ai_agent.history.size(), sim.roads.segments.size(), sim.zones.cells.size(), sim.buildings.size(), int(sim.state["treasury"])])
	_set_speed(5.0)
	for i in range(240):
		await get_tree().process_frame
	_set_speed(0.0)
	_shot_frames_left = 6

func _autotest() -> void:
	_shot_frames_left = -1
	_start_new_city()
	cam.snap_immediately()
	await get_tree().process_frame
	var cx: float = TerrainField.WORLD_CENTER
	var cz: float = TerrainField.WORLD_CENTER
	sim.state["treasury"] = 400000
	print("AUTOTEST roads")
	hud.select_tool_external("roads")
	await _send_click(Vector3(cx - 175.0, 24.0, cz + 140.0))
	await _send_click(Vector3(cx - 175.0, 24.0, cz + 20.0))
	await _send_click(Vector3(cx - 260.0, 24.0, cz + 80.0), MOUSE_BUTTON_RIGHT)
	await _send_click(Vector3(cx - 250.0, 24.0, cz + 80.0))
	await _send_click(Vector3(cx - 100.0, 24.0, cz + 80.0))
	print("AUTOTEST segs=", sim.roads.segments.size(), " cells=", sim.zones.cells.size())
	print("AUTOTEST zoning")
	hud.select_tool_external("zoning")
	for c in sim.zones.cells.values().slice(0, 12):
		await _send_click(c["pos"])
	_brush = "large"
	await _send_click(Vector3(cx - 200.0, 24.0, cz + 100.0))
	print("AUTOTEST power")
	hud.select_tool_external("power")
	await _send_click(Vector3(cx - 300.0, 24.0, cz + 180.0))
	hud.select_tool_external("water")
	await _send_click(Vector3(cx + 30.0, 24.0, cz + 150.0))
	for i in range(40):
		sim.step_frame(1.0, 1.0)
		await get_tree().process_frame
	print("AUTOTEST buildings=", sim.buildings.size())
	print("AUTOTEST inspect")
	hud.reset_tools()
	if sim.buildings.size() > 0:
		await _send_click(sim.buildings[sim.buildings.size() - 1]["pos"] + Vector3(0, 3, 0))
	print("AUTOTEST bulldoze")
	hud.select_tool_external("bulldoze")
	if sim.buildings.size() > 2:
		await _send_click(sim.buildings[2]["pos"] + Vector3(0, 2, 0))
	print("AUTOTEST upgrade")
	hud.select_tool_external("roads")
	_on_tool_selected("upgrade", "four_lane")
	await _send_click(Vector3(cx - 175.0, 24.0, cz + 100.0))
	print("AUTOTEST stage2: elevated road")
	sim.state["unlock_all"] = true
	cam.target = Vector3(cx - 170.0, 24.0, cz + 50.0)
	cam.yaw_deg = 0.0; cam.pitch_deg = 70.0; cam.distance = 620.0
	cam.snap_immediately()
	for _f in range(45):
		await get_tree().process_frame
	for wp in [Vector3(cx - 100.0, 24.0, cz + 80.0), Vector3(cx - 100.0, 24.0, cz - 120.0), Vector3(cx - 330.0, 24.0, cz + 160.0)]:
		var spp := cam.unproject_position(wp)
		print("AUTOTEST probe ", spp, " over_ui=", hud.is_pointer_over_ui(spp))
	hud.select_tool_external("roads")
	_elev = 1
	hud.set_elev(1)
	var segs_before := sim.roads.segments.size()
	await _send_click(Vector3(cx - 100.0, 24.0, cz + 80.0))
	await _send_click(Vector3(cx - 100.0, 24.0, cz - 120.0))
	await _send_click(Vector3(cx - 100.0, 24.0, cz - 120.0), MOUSE_BUTTON_RIGHT)
	var elev_n := 0
	for sg in sim.roads.segments.values():
		if int(sg.get("elev", 0)) == 1:
			elev_n += 1
	print("AUTOTEST elevated segs=", elev_n, " (total ", segs_before, "->", sim.roads.segments.size(), ")")
	_elev = 0
	hud.set_elev(0)
	print("AUTOTEST complex")
	hud.select_tool_external("zoning")
	_on_tool_selected("complex", "S")
	var placed_c := false
	for k in range(30):
		var cp := Vector3(cx - 175.0 - 70.0 - float(k % 5) * 6.0, 24.0, cz + 60.0 - float(k / 5) * 12.0)
		if sim.evaluate_complex("S", cp, _build_yaw)["valid"]:
			await _send_click(cp)
			placed_c = true
			break
	var nc := 0
	for b in sim.buildings:
		if b["type"] == "apt_complex": nc += 1
	print("AUTOTEST complex placed=", nc, " tried=", placed_c)
	print("AUTOTEST bus line")
	sim.notify.connect(func(t, k): if k == "error": print("AUTOTEST notify: ", t))
	cam.target = Vector3(cx - 175.0, 24.0, cz + 110.0)
	cam.snap_immediately()
	for _f in range(10):
		await get_tree().process_frame
	hud.select_tool_external("transit")
	print("AUTOTEST tool=", _tool)
	await _send_click(Vector3(cx - 175.0, 24.0, cz + 25.0))
	await _send_click(Vector3(cx - 175.0, 24.0, cz + 135.0))
	await _send_click(Vector3(cx - 175.0, 24.0, cz + 135.0), MOUSE_BUTTON_RIGHT)
	print("AUTOTEST bus lines=", sim.bus_lines.size(), " buses=", sim.buses.size())
	for l in sim.bus_lines:
		print("AUTOTEST   line ok=", l["ok"], " open=", l["open"], " stops=", (l["stops"] as Array).size(), " segs=", (l["segs"] as Array).size(), " len=", int(l["length"]))
	print("AUTOTEST metro line")
	_on_tool_selected("metro", "")
	var last_st := Vector3.ZERO
	for base in [Vector3(cx - 300.0, 24.0, cz + 60.0), Vector3(cx - 40.0, 24.0, cz + 170.0)]:
		for k in range(40):
			var cand: Vector3 = base + Vector3(float(k % 8) * 9.0 - 36.0, 0.0, float(k / 8) * 9.0 - 18.0)
			if sim.evaluate_placement("metro_station", cand, _build_yaw)["valid"]:
				await _send_click(cand)
				last_st = cand
				break
	await _send_click(last_st, MOUSE_BUTTON_RIGHT)
	print("AUTOTEST metro lines=", sim.metro_lines.size(), " stations=", (sim.metro_lines[0]["stations"] as Array).size() if sim.metro_lines.size() > 0 else 0)
	for i in range(20):
		sim.step_frame(1.0, 1.0)
		await get_tree().process_frame
	print("AUTOTEST transit share=%.2f riders=%d" % [sim.state["transit_share"], sim.state["transit_riders"]])
	_on_tool_selected("transit_delete", "")
	if sim.bus_lines.size() > 0:
		await _send_click(sim.bus_lines[0]["stops"][0])
	print("AUTOTEST after delete bus lines=", sim.bus_lines.size())
	print("AUTOTEST stage3: landfill")
	hud.select_tool_external("env")
	var lf_before := sim.buildings.size()
	for k in range(60):
		var lp := Vector3(cx - 260.0 + float(k % 10) * 25.0, 24.0, cz - 40.0 - float(k / 10) * 25.0)
		if sim.evaluate_placement("landfill", lp, _build_yaw)["valid"]:
			cam.target = lp
			cam.snap_immediately()
			for _f in range(10):
				await get_tree().process_frame
			await _send_click(lp)
			break
	print("AUTOTEST landfill placed=", sim.buildings.size() - lf_before)
	print("AUTOTEST redevelop")
	for b in sim.buildings:
		if b["zoned"]:
			b["born"] = int(sim.state["day"]) - 200
	hud.select_tool_external("urban")
	var target_b: Dictionary = {}
	for b in sim.buildings:
		if b["zoned"] and CitySimulation.REDEVELOP_NEXT.has(b["type"]):
			target_b = b
			break
	if not target_b.is_empty():
		cam.target = target_b["pos"]
		cam.snap_immediately()
		for _f in range(10):
			await get_tree().process_frame
		var nb := sim.buildings.size()
		await _send_click(target_b["pos"])
		print("AUTOTEST redeveloped=", nb - sim.buildings.size())
	print("AUTOTEST newtown")
	_on_tool_selected("newtown", "")
	var nt_ok := false
	for tz in range(16):
		for tx in range(16):
			var t := Vector2i(tx, tz)
			if nt_ok or not sim.owned_tiles.has(t):
				continue
			var ctr := Vector3((float(tx) + 0.5) * 1024.0, 0.0, (float(tz) + 0.5) * 1024.0)
			ctr.y = TerrainField.sample_height(ctr.x, ctr.z)
			if sim.plan_new_town(ctr, _build_yaw)["valid"]:
				cam.target = ctr
				cam.distance = 900.0
				cam.snap_immediately()
				for _f in range(10):
					await get_tree().process_frame
				var segs0 := sim.roads.segments.size()
				await _send_click(ctr)
				print("AUTOTEST newtown segs ", segs0, "->", sim.roads.segments.size())
				nt_ok = true
	if not nt_ok:
		print("AUTOTEST newtown: no valid site")
	hud.toggle_stats_panel()
	await get_tree().process_frame
	hud.toggle_stats_panel()
	print("AUTOTEST stage4: policies")
	sim.set_policy("recycling", true)
	hud.toggle_policy_panel()
	await get_tree().process_frame
	hud.toggle_policy_panel()
	print("AUTOTEST policies=", (sim.state["policies"] as Dictionary).keys(), " upkeep_policy=", sim.state["upkeep_policy"])
	hud.reset_tools()
	for mode in ["power", "water", "traffic", "landvalue", "happiness", "pollution", "level", "fire", "edu", "park", "zoning", "transit", "price", "school", "age", "flood", "none"]:
		hud.set_active_infoview(mode)
		_set_infoview(mode)
		await get_tree().process_frame
	hud.select_tool_external("health")
	var mm := InputEventMouseMotion.new()
	mm.position = cam.unproject_position(Vector3(cx - 120.0, 24.0, cz + 40.0))
	Input.parse_input_event(mm)
	Input.warp_mouse(mm.position)
	hud.toggle_econ_panel()
	await get_tree().process_frame
	print("AUTOTEST tutorial")
	_start_tutorial()
	await get_tree().process_frame
	cam.distance += 200.0
	for _f in range(30):
		await get_tree().process_frame
	print("AUTOTEST tutorial step=", tutorial.idx if tutorial != null else -1)
	hud.tutorial_skip.emit()
	hud.tutorial_quit.emit()
	print("AUTOTEST scenario")
	_start_scenario("newtown")
	for _f in range(5):
		await get_tree().process_frame
	print("AUTOTEST scenario=", sim.state["scenario"], " status=", sim.scenario_status().size(), " days_left=", sim.scenario_days_left())
	print("AUTOTEST done pop=", sim.state["population"], " money=", sim.state["treasury"])
	_shot_frames_left = 6
