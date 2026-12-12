class_name CityRenderer
extends Node3D

const MAX_VEHICLES: int = 240

var B: BuildingBuilder
var roads_root: Node3D
var buildings_root: Node3D
var forest_root: Node3D
var landscape_root: Node3D
var _cherry_mm_mat: StandardMaterial3D
var icons_root: Node3D
var transit_root: Node3D          # bus stop shelters (always visible)
var transit_overlay: Node3D       # line ribbons, station markers & trains (transit view / map mode)
var terrain_mat: ShaderMaterial
var _transit_version: int = -1
var _train_paths: Array = []      # [{pts: PackedVector3Array, cum: PackedFloat32Array, len, color, nodes: [MeshInstance3D]}]
var _overlay_line_mats: Dictionary = {}
var _sim_ref: CitySimulation

const VEH_KINDS := ["sedan", "suv", "truck", "bus", "fire", "ambulance", "police", "garbage"]
const SVC_PAINT := {"fire": Color(0.80, 0.08, 0.06), "ambulance": Color(0.95, 0.95, 0.93), "police": Color(0.93, 0.94, 0.96), "garbage": Color(0.20, 0.55, 0.30)}
const MAX_PEDS: int = 520
# Live caps (<= the MAX_ constants above); lowered on phones by the quality preset
var veh_cap: int = MAX_VEHICLES
var ped_cap: int = MAX_PEDS
# Large-city mobile performance knobs (untouched defaults on desktop)
var batched_roads: bool = false          # merge road ribbons per 256 m chunk (uses 4 shared materials, ~50-100x fewer draw calls)
var road_detail: int = 2                 # 2 = full street furniture, 1 = sparse lamps only, 0 = none
var road_vis_range: float = 0.0
var road_stream_cap: float = 0.0         # > 0: only stream/keep road chunks within this ground radius of cam.target          # > 0: hide road chunks beyond this distance (m)
var bld_vis_range: float = 0.0           # > 0: hide building chunks/nodes beyond this distance (m)
var simple_buildings_from: int = SIMPLE_BUILDINGS_FROM
var forest_scale: float = 1.0            # 1.0 = full forest; < 1 = reduced density & simpler canopies
var forest_vis_range: float = 5200.0
var road_stream_near: float = ROAD_STREAM_NEAR
var max_icons: int = 400
var _traffic_mesh: MeshInstance3D
var _route_mesh: MeshInstance3D
var _guide_mesh: MeshInstance3D
const BOAT_COUNT: int = 7
var _veh_mm: Dictionary = {}
var _veh_mat: ShaderMaterial
var _ped_mm: MultiMesh
var _peds: Array = []
var _boat_mm: MultiMesh
var _wake_mm: MultiMesh
var _boats: Array = []
var _anim_t: float = 0.0
# Real dynamic street lighting: a pool of OmniLights assigned to the lamps nearest the camera focus
var _lamp_pos: PackedVector3Array = PackedVector3Array()
var _lamp_lights: Array[OmniLight3D] = []
var _night: float = 0.0
var _lamp_timer: float = 0.0
var street_lights_max: int = 48
var preview_mesh_inst: MeshInstance3D
var preview_marker: MeshInstance3D

var zone_mmi: MultiMeshInstance3D
var _zones_visible: bool = false
var _zones_version: int = -1

var ghost_box: MeshInstance3D
var ghost_mat: StandardMaterial3D
var coverage_ring: MeshInstance3D
var brush_ring: MeshInstance3D
var _ring_mat_cov: ShaderMaterial
var _ring_mat_brush: ShaderMaterial
var marquee_fill: MeshInstance3D
var marquee_border: MeshInstance3D
var _marquee_fill_mat: StandardMaterial3D
var _marquee_border_mat: StandardMaterial3D

var _world_gen: int = 0
var _paint_mat: StandardMaterial3D   # road paint inside junctions (guide lines)
# Building shadow proxies: buildings in a SHADOW_CHUNK cell share one merged shadow-only mesh, so the shadow
# passes cost one draw per cell instead of one per building surface (the shadow pass was ~3/4 of all draws).
const SHADOW_CHUNK := 192.0
var bshadow_root: Node3D
var shadow_proxies: bool = true
var _shadow_chunks: Dictionary = {}    # Vector2i -> MeshInstance3D
var _shadow_members: Dictionary = {}   # Vector2i -> {bid: true}
var _shadow_of: Dictionary = {}        # bid -> Vector2i
var _shadow_dirty: Dictionary = {}     # Vector2i -> msec when it became dirty
var _shadow_mat: StandardMaterial3D
var _bnodes: Dictionary = {}     # bid -> Node3D
var _icons: Dictionary = {}      # bid -> Sprite3D
var _rotors: Dictionary = {}     # bid -> Node3D
var _icon_tex: Dictionary = {}
var _road_mesh_entries: Array[Dictionary] = []
var _overlay_mats: Dictionary = {}
var _hover_mat: StandardMaterial3D
var _hover_target: GeometryInstance3D
var _info_mode: String = "none"
var _overlay_img: Image
var _overlay_tex: ImageTexture
var _tiles_img: Image
var _tiles_tex: ImageTexture
var map_mode: bool = false
var _event_fx: Node3D = null
var _event_beam: MeshInstance3D = null
var _event_ring: MeshInstance3D = null
var _event_mat: StandardMaterial3D = null
var _event_ring_mat: StandardMaterial3D = null
var _sel_ring: MeshInstance3D = null
var _dest_ring: MeshInstance3D = null

# Forest bookkeeping (so trees can be cleared when roads/buildings arrive)
var _tree_layers: Array = []      # Array of {"mm": MultiMesh, "group": int, "off": Vector3, "twist": float}
var _tree_groups: Array = []      # Array of {"xfs": Array[Transform3D], "alive": PackedByteArray}
var _tree_buckets: Dictionary = {}  # Vector2i -> Array of Vector2i(group, index)
const TREE_BUCKET: float = 48.0

const CAR_PALETTE := [
	Color(0.94, 0.96, 0.98), Color(0.14, 0.19, 0.27), Color(0.76, 0.16, 0.19), Color(0.16, 0.40, 0.72),
	Color(0.92, 0.72, 0.14), Color(0.58, 0.62, 0.68), Color(0.15, 0.48, 0.36), Color(0.84, 0.38, 0.15),
	Color(0.28, 0.32, 0.38)
]
const PINE_PALETTE := [
	Color(0.11, 0.26, 0.13), Color(0.14, 0.31, 0.15), Color(0.09, 0.23, 0.15), Color(0.17, 0.33, 0.14), Color(0.12, 0.28, 0.17)
]
const OAK_PALETTE := [
	Color(0.22, 0.42, 0.15), Color(0.27, 0.47, 0.17), Color(0.18, 0.38, 0.14), Color(0.33, 0.48, 0.17),
	Color(0.44, 0.46, 0.17), Color(0.25, 0.40, 0.12)
]
const CHERRY_PALETTE := [
	Color(0.98, 0.74, 0.83), Color(0.99, 0.82, 0.88), Color(0.95, 0.64, 0.76), Color(1.0, 0.88, 0.92),
	Color(0.94, 0.70, 0.80)
]

func _ready() -> void:
	B = BuildingBuilder.new()
	roads_root = Node3D.new(); roads_root.name = "RoadsRoot"; add_child(roads_root)
	buildings_root = Node3D.new(); buildings_root.name = "BuildingsRoot"; add_child(buildings_root)
	bshadow_root = Node3D.new(); bshadow_root.name = "BuildingShadows"; add_child(bshadow_root)
	_shadow_mat = StandardMaterial3D.new()
	_shadow_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	forest_root = Node3D.new(); forest_root.name = "ForestRoot"; add_child(forest_root)
	landscape_root = Node3D.new(); landscape_root.name = "LandscapeRoot"; add_child(landscape_root)
	_cherry_mm_mat = StandardMaterial3D.new()
	_cherry_mm_mat.vertex_color_use_as_albedo = true
	_cherry_mm_mat.roughness = 0.78
	_cherry_mm_mat.metallic = 0.0
	icons_root = Node3D.new(); icons_root.name = "ProblemIcons"; add_child(icons_root)
	transit_root = Node3D.new(); transit_root.name = "TransitStops"; add_child(transit_root)
	transit_overlay = Node3D.new(); transit_overlay.name = "TransitOverlay"; transit_overlay.visible = false; add_child(transit_overlay)

	preview_mesh_inst = MeshInstance3D.new()
	preview_mesh_inst.name = "RoadPreview"
	preview_mesh_inst.material_override = B.mat_preview
	preview_mesh_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(preview_mesh_inst)
	preview_marker = MeshInstance3D.new()
	var mk := CylinderMesh.new(); mk.top_radius = 2.2; mk.bottom_radius = 2.2; mk.height = 0.6
	preview_marker.mesh = mk
	preview_marker.material_override = B.mat_preview
	preview_marker.visible = false
	add_child(preview_marker)

	ghost_mat = StandardMaterial3D.new()
	ghost_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ghost_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ghost_mat.albedo_color = Color(0.3, 0.9, 1.0, 0.45)
	ghost_box = MeshInstance3D.new()
	ghost_box.mesh = BoxMesh.new()
	ghost_box.material_override = ghost_mat
	ghost_box.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ghost_box.visible = false
	add_child(ghost_box)

	var ring_sh: Shader = load("res://shaders/ring.gdshader")
	_ring_mat_cov = ShaderMaterial.new(); _ring_mat_cov.shader = ring_sh
	_ring_mat_brush = ShaderMaterial.new(); _ring_mat_brush.shader = ring_sh
	coverage_ring = _make_ring(_ring_mat_cov)
	brush_ring = _make_ring(_ring_mat_brush)

	_marquee_fill_mat = StandardMaterial3D.new()
	_marquee_fill_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_marquee_fill_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_marquee_fill_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_marquee_fill_mat.no_depth_test = false
	marquee_fill = MeshInstance3D.new()
	marquee_fill.name = "MarqueeFill"
	marquee_fill.material_override = _marquee_fill_mat
	marquee_fill.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	marquee_fill.visible = false
	add_child(marquee_fill)

	_marquee_border_mat = StandardMaterial3D.new()
	_marquee_border_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_marquee_border_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_marquee_border_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	marquee_border = MeshInstance3D.new()
	marquee_border.name = "MarqueeBorder"
	marquee_border.material_override = _marquee_border_mat
	marquee_border.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	marquee_border.visible = false
	add_child(marquee_border)

	_hover_mat = StandardMaterial3D.new()
	_hover_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_hover_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_hover_mat.albedo_color = Color(1.0, 0.25, 0.2, 0.45)

	zone_mmi = MultiMeshInstance3D.new()
	zone_mmi.name = "ZoneCells"
	var zm := ShaderMaterial.new(); zm.shader = load("res://shaders/zone_cell.gdshader")
	zone_mmi.material_override = zm
	zone_mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	zone_mmi.visible = false
	add_child(zone_mmi)

	_overlay_img = Image.create(CitySimulation.MAP_RES, CitySimulation.MAP_RES, false, Image.FORMAT_RGBA8)
	_overlay_tex = ImageTexture.create_from_image(_overlay_img)
	_tiles_img = Image.create(CitySimulation.TILES_N, CitySimulation.TILES_N, false, Image.FORMAT_RGBA8)
	_tiles_tex = ImageTexture.create_from_image(_tiles_img)

	_init_vehicle_multimeshes()
	set_street_light_budget(street_lights_max)

func _make_ring(mat: ShaderMaterial) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var pm := PlaneMesh.new(); pm.size = Vector2(2, 2)
	mi.mesh = pm
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visible = false
	add_child(mi)
	return mi

func _process(delta: float) -> void:
	var ft := Time.get_ticks_usec()
	_flush_roads()
	_flush_road_areas()
	flush_build_queue(false)
	flush_shadow_proxies(false)
	flush_usec = Time.get_ticks_usec() - ft
	_update_street_lights(delta)
	if transit_overlay.visible:
		_animate_trains()
	for bid in _rotors.keys():
		var rotor: Node3D = _rotors[bid]
		if is_instance_valid(rotor):
			rotor.rotate_z(delta * 2.2)
	# gentle bob of problem icons
	var t := Time.get_ticks_msec() * 0.001
	for bid in _icons.keys():
		var ic: Sprite3D = _icons[bid]
		if is_instance_valid(ic):
			ic.position.y = ic.get_meta("base_y") + sin(t * 2.4 + float(bid)) * 0.8
	if _event_fx != null and _event_fx.visible:
		var pulse := 0.88 + 0.14 * sin(t * 3.1)
		if _event_ring != null:
			_event_ring.rotation.y = t * 0.9
			_event_ring.scale = Vector3(pulse, 1.0, pulse)
		if _event_beam != null:
			_event_beam.scale = Vector3(0.92 + 0.10 * sin(t * 2.3), 1.0, 0.92 + 0.10 * sin(t * 2.3))

func set_night_factor(night_val: float) -> void:
	B.set_night_factor(night_val)
	_night = night_val

func set_street_light_budget(n: int) -> void:
	street_lights_max = n
	while _lamp_lights.size() < n:
		var l := OmniLight3D.new()
		l.light_color = Color(1.0, 0.78, 0.52)
		l.omni_range = 24.0
		l.omni_attenuation = 1.4
		l.light_energy = 0.0
		l.shadow_enabled = false
		l.light_specular = 0.6
		l.visible = false
		add_child(l)
		_lamp_lights.append(l)
	for i in range(_lamp_lights.size()):
		if i >= n:
			_lamp_lights[i].visible = false
	_lamp_timer = 1.0

func _update_street_lights(delta: float) -> void:
	_lamp_timer += delta
	if _lamp_timer < 0.25:
		return
	_lamp_timer = 0.0
	var cam := get_viewport().get_camera_3d()
	var active := _night > 0.08 and cam != null and street_lights_max > 0 and _lamp_pos.size() > 0
	var focus := Vector3.ZERO
	if active:
		var cp := cam.global_position
		var dir := -cam.global_basis.z
		var gy := TerrainField.sample_height(cp.x, cp.z)
		if cp.y - gy > 650.0 or dir.y > -0.05:
			active = false
		else:
			focus = cp + dir * ((cp.y - gy - 4.0) / -dir.y)
	if not active:
		for l in _lamp_lights:
			l.visible = false
		return
	var near: Array = []
	var r2 := 380.0 * 380.0
	for i in range(_lamp_pos.size()):
		var p := _lamp_pos[i]
		var d2 := (p.x - focus.x) * (p.x - focus.x) + (p.z - focus.z) * (p.z - focus.z)
		if d2 < r2:
			near.append(Vector2(d2, float(i)))
	near.sort_custom(func(a, b): return a.x < b.x)
	for i in range(street_lights_max):
		var l := _lamp_lights[i]
		if i < near.size():
			l.visible = true
			l.global_position = _lamp_pos[int(near[i].y)] - Vector3(0, 0.6, 0)
			l.light_energy = 2.6 * clampf(_night * 1.3, 0.0, 1.0)
		else:
			l.visible = false

# School zones (red pavement near schools) and bus lanes (blue lines on routes) per road segment
var _road_flags_key: String = ""
func refresh_road_flags(sim: CitySimulation) -> void:
	var schools: Array = []
	for b in sim.buildings:
		if b["type"] == "school":
			schools.append(b["pos"])
	var bus_segs: Dictionary = {}
	for l in sim.bus_lines:
		if l["ok"]:
			for sid in l["segs"]:
				bus_segs[sid] = true
	var key := "%d:%d:%d:%d" % [schools.size(), bus_segs.size(), _road_mesh_entries.size(), sim.transit_version]
	if key == _road_flags_key:
		return
	_road_flags_key = key
	for entry in _road_mesh_entries:
		var sid: int = entry["seg_id"]
		if not sim.roads.segments.has(sid):
			continue
		var seg: Dictionary = sim.roads.segments[sid]
		var sz := 0.0
		# 어린이 보호구역: only roads passing right by a school get the red pavement
		if RoadNetwork.ROAD_SPECS[seg["type"]]["sidewalks"] and not seg["is_bridge"]:
			for sp in schools:
				for pp in seg["poly"]:
					if Vector2(pp.x - sp.x, pp.z - sp.z).length() < 70.0:
						sz = 1.0
						break
				if sz > 0.0:
					break
		var mat: ShaderMaterial = entry["mat"]
		mat.set_shader_parameter("school_zone", sz)
		mat.set_shader_parameter("bus_lane", 1.0 if (bus_segs.has(sid) and seg["type"] == RoadNetwork.RoadType.FOUR_LANE) else 0.0)

func set_traffic_overlay(enabled: bool, sim: CitySimulation) -> void:
	if batched_roads:
		if _traffic_mesh != null and is_instance_valid(_traffic_mesh):
			_traffic_mesh.queue_free()
			_traffic_mesh = null
		if not enabled:
			return
		# Single merged ribbon mesh for traffic heat map when road surfaces share materials
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var focus := Vector2(stream_focus.x, stream_focus.z)
		var rmax := road_vis_range if road_vis_range > 0.0 else 4500.0
		var added := 0
		for seg in sim.roads.segments.values():
			var aabb: Rect2 = seg["aabb"]
			if aabb.get_center().distance_to(focus) > rmax:
				continue
			var poly: Array = seg["poly"]
			if poly.size() < 2:
				continue
			var hw: float = RoadNetwork.ROAD_SPECS[seg["type"]]["asphalt_w"] * 0.48
			var cong: float = clampf(float(seg["congestion"]), 0.05, 1.0)
			var col := Color(0.14, 0.80, 0.36).lerp(Color(0.96, 0.24, 0.22), cong)
			st.set_color(col)
			var step_i := maxi(1, poly.size() / 6)
			var prev: Vector3 = poly[0]
			for i in range(step_i, poly.size(), step_i):
				var cur: Vector3 = poly[i]
				var d := Vector3(cur.x - prev.x, 0.0, cur.z - prev.z)
				var l := d.length()
				if l > 0.5:
					var r := Vector3(-d.z / l, 0.0, d.x / l) * hw
					var y0 := prev.y + 0.55
					var y1 := cur.y + 0.55
					var p0 := Vector3(prev.x, y0, prev.z) - r
					var p1 := Vector3(prev.x, y0, prev.z) + r
					var p2 := Vector3(cur.x, y1, cur.z) - r
					var p3 := Vector3(cur.x, y1, cur.z) + r
					st.add_vertex(p0); st.add_vertex(p2); st.add_vertex(p1)
					st.add_vertex(p1); st.add_vertex(p2); st.add_vertex(p3)
					added += 1
				prev = cur
		if added == 0:
			return
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.vertex_color_use_as_albedo = true
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.albedo_color = Color(1, 1, 1, 0.72)
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		_traffic_mesh = MeshInstance3D.new()
		_traffic_mesh.mesh = st.commit()
		_traffic_mesh.material_override = mat
		_traffic_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		roads_root.add_child(_traffic_mesh)
		return
	for entry in _road_mesh_entries:
		var mat: ShaderMaterial = entry["mat"]
		var sid: int = entry["seg_id"]
		if enabled and sim.roads.segments.has(sid):
			var cong: float = clampf(sim.roads.segments[sid]["congestion"], 0.05, 1.0)
			mat.set_shader_parameter("congestion_tint", cong)
		else:
			mat.set_shader_parameter("congestion_tint", 0.0)

# ---------------------------------------------------------------------------
# World (re)building
# ---------------------------------------------------------------------------
func rebuild_world(sim: CitySimulation) -> void:
	_world_gen += 1
	_clear_children(roads_root)
	_clear_children(buildings_root)
	_clear_children(icons_root)
	_clear_children(forest_root)
	_clear_shadow_proxies()
	_build_queue.clear()
	_bsig.clear()
	_bnodes.clear()
	_schunks.clear()
	_schunk_of.clear()
	_schunk_dirty.clear()
	_icons.clear()
	_rotors.clear()
	_road_mesh_entries.clear()
	_traffic_mesh = null
	clear_routes()
	_hover_target = null
	var t0 := Time.get_ticks_msec()
	_build_all_roads(sim.roads)
	var t1 := Time.get_ticks_msec()
	respawn_pedestrians(sim.roads)
	_build_valley_forest(sim)
	rebuild_landscape(sim)
	_build_power_lines(sim)
	_build_railways()
	_road_flags_key = ""
	var t2 := Time.get_ticks_msec()
	B.simple = B.mobile_simple or sim.buildings.size() > simple_buildings_from
	for b in sim.buildings:
		add_building(b)
	_flush_schunks()
	var t3 := Time.get_ticks_msec()
	_zones_version = -1
	refresh_zones(sim)
	sync_vehicles(sim)
	flush_shadow_proxies(true)
	_district_ver = -1
	refresh_districts(sim)
	build_map_labels()
	_util_ver = -1
	refresh_utility(sim)
	if OS.has_environment("MV_PROFILE"):
		print("PROFILE roads=%d forest=%d buildings=%d zones+veh=%d" % [t1 - t0, t2 - t1, t3 - t2, Time.get_ticks_msec() - t3])

# ---------------------------------------------------------------------------
# Live traffic-signal lamps
# ---------------------------------------------------------------------------
var _sig_heads: Dictionary = {}     # node id -> [{sid, lens: [red, amber, green, arrow], yaw, dir}]
var _sig_dirty: bool = true
var _sig_mm: MultiMesh
var _sig_frame: int = 0
const SIG_COLORS := [Color(1.0, 0.16, 0.12), Color(1.0, 0.70, 0.10), Color(0.20, 1.0, 0.45)]

func _update_signal_lamps(sim: CitySimulation) -> void:
	_sig_frame += 1
	if not _sig_dirty and _sig_frame % 6 != 0:
		return
	if _sig_mm == null:
		_sig_mm = MultiMesh.new()
		_sig_mm.transform_format = MultiMesh.TRANSFORM_3D
		_sig_mm.use_colors = true
		var bm := BoxMesh.new()
		bm.size = Vector3(0.34, 0.34, 0.44)
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.vertex_color_use_as_albedo = true
		bm.material = m
		_sig_mm.mesh = bm
		var mmi := MultiMeshInstance3D.new()
		mmi.name = "SignalLamps"
		mmi.multimesh = _sig_mm
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mmi)
	var net := sim.roads
	var total := 0
	for nid in _sig_heads.keys():
		total += (_sig_heads[nid] as Array).size()
	if _sig_mm.instance_count < total:
		_sig_mm.instance_count = total + 64
	var half := sim.signal_half()
	var i := 0
	for nid in _sig_heads.keys():
		if not net.nodes.has(nid) or not net.is_signalized(nid):
			continue
		var ph := fposmod(sim.sig_clock + float(nid) * 3.7, half * 2.0)
		var green_grp := 0 if ph < half else 1
		var amber := fmod(ph, half) > half - RoadNetwork.SIGNAL_AMBER
		for h in _sig_heads[nid]:
			var sid: int = h["sid"]
			if not net.segments.has(sid):
				continue
			var st := 0
			if net.signal_group(nid, sid) == green_grp:
				st = 1 if amber else 2
			var lp: Vector3 = h["lens"][[0, 1, 2][st]]
			_sig_mm.set_instance_transform(i, Transform3D(Basis(Vector3.UP, float(h["yaw"])), lp))
			_sig_mm.set_instance_color(i, SIG_COLORS[st])
			i += 1
	_sig_mm.visible_instance_count = i
	_sig_dirty = false
	_sig_dirty = false

# Same as rebuild_world but spread over frames so a loading screen can animate and report progress.
# progress(fraction, text). Aborts quietly if another rebuild starts meanwhile.
const SIMPLE_BUILDINGS_FROM := 9000

func rebuild_world_async(sim: CitySimulation, progress: Callable) -> void:
	_world_gen += 1
	var gen := _world_gen
	_stream_hold = true
	_clear_children(roads_root)
	_clear_children(buildings_root)
	_clear_children(icons_root)
	_clear_children(forest_root)
	_clear_shadow_proxies()
	_build_queue.clear()
	_bsig.clear()
	_bnodes.clear()
	_schunks.clear()
	_schunk_of.clear()
	_schunk_dirty.clear()
	_icons.clear()
	_rotors.clear()
	_road_mesh_entries.clear()
	_traffic_mesh = null
	clear_routes()
	_hover_target = null
	progress.call(0.0, "도로망 생성 중…")
	await get_tree().process_frame
	if gen != _world_gen: return
	if sim.roads.segments.size() >= ROAD_STREAM_FROM and not OS.has_environment("MV_NO_STREAM"):
		# metropolis maps: the roads around the camera now, the rest streams in over the next frames
		_roads_sim = sim
		_sig_heads.clear()
		_sig_dirty = true
		_road_chunks.clear()
		_chunk_lamps.clear()
		_area_queue.clear()
		_seg_sig = {}
		_node_sig = {}
		var all_areas: Array = _roads_diff(sim.roads).keys()
		var near: Array = []
		var far: Array = []
		for k in all_areas:
			if _area_dist(k, stream_focus) < road_stream_near:
				near.append(k)
			else:
				far.append(k)
		for i in range(0, near.size(), 48):
			var part: Dictionary = {}
			for k in near.slice(i, i + 48):
				part[k] = true
			_build_all_roads(sim.roads, part)
			progress.call(0.2 * float(i + 48) / float(maxi(near.size(), 1)), "도로망 생성 중… (카메라 주변 %d / %d 구역)" % [mini(i + 48, near.size()), near.size()])
			await get_tree().process_frame
			if gen != _world_gen: return
		for k in far:
			_area_queue[k] = true
		_queue_focus = Vector3(INF, 0, INF)
	else:
		_build_all_roads(sim.roads)
	progress.call(0.2, "가로수·숲·송전선 배치 중…")
	await get_tree().process_frame
	if gen != _world_gen: return
	respawn_pedestrians(sim.roads)
	_build_valley_forest(sim)
	rebuild_landscape(sim)
	_build_power_lines(sim)
	_build_railways()
	_road_flags_key = ""
	B.simple = B.mobile_simple or sim.buildings.size() > simple_buildings_from
	var list: Array = sim.buildings.duplicate()
	var n := list.size()
	var slice_t := Time.get_ticks_msec()
	for i in range(n):
		if Time.get_ticks_msec() - slice_t > 100:
			progress.call(0.4 + 0.55 * float(i) / float(maxi(n, 1)), "건물 짓는 중… (%d / %d)" % [i, n])
			await get_tree().process_frame
			if gen != _world_gen: return
			slice_t = Time.get_ticks_msec()
		add_building(list[i])
	_flush_schunks()
	progress.call(0.96, "용도지역·교통 정리 중…")
	await get_tree().process_frame
	if gen != _world_gen: return
	_zones_version = -1
	refresh_zones(sim)
	sync_vehicles(sim)
	flush_shadow_proxies(true)
	_district_ver = -1
	refresh_districts(sim)
	build_map_labels()
	_util_ver = -1
	refresh_utility(sim)
	if OS.has_environment("MV_PROFILE"):
		print("ADDPROF ", prof_add)
	_stream_hold = false
	progress.call(1.0, "")

func _clear_shadow_proxies() -> void:
	_clear_children(bshadow_root)
	_shadow_chunks.clear()
	_shadow_members.clear()
	_shadow_of.clear()
	_shadow_dirty.clear()

# Rebuild dirty shadow cells. Changes are coalesced for a moment (new buildings cast their own shadow until
# their cell is merged), and only a couple of cells are rebuilt per frame unless forced.
func flush_shadow_proxies(force: bool) -> void:
	if _shadow_dirty.is_empty():
		return
	var now := Time.get_ticks_msec()
	var done := 0
	for k in _shadow_dirty.keys():
		if not force and (now - int(_shadow_dirty[k]) < 400 or done >= 2):
			continue
		_shadow_dirty.erase(k)
		_rebuild_shadow_chunk(k)
		done += 1

func _rebuild_shadow_chunk(k: Vector2i) -> void:
	if _shadow_chunks.has(k):
		var old: Node = _shadow_chunks[k]
		if is_instance_valid(old):
			old.queue_free()
		_shadow_chunks.erase(k)
	var members: Dictionary = _shadow_members.get(k, {})
	if members.is_empty():
		_shadow_members.erase(k)
		return
	var org := Vector3((float(k.x) + 0.5) * SHADOW_CHUNK, 0.0, (float(k.y) + 0.5) * SHADOW_CHUNK)
	var to_local := Transform3D(Basis(), -org)
	# Position-only triangle soup: transforming and concatenating packed arrays stays in native code
	var verts := PackedVector3Array()
	for bid in members.keys():
		var node: Node3D = _bnodes.get(bid)
		if node == null or not is_instance_valid(node) or not node.has_meta("merged"):
			continue
		var mi: MeshInstance3D = node.get_meta("merged")
		if not is_instance_valid(mi) or mi.mesh == null:
			continue
		if not node.has_meta("shadow_verts"):
			continue
		var sv: PackedVector3Array = node.get_meta("shadow_verts")
		verts.append_array((to_local * node.transform) * sv)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if verts.is_empty():
		return
	var am := ArrayMesh.new()
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var proxy := MeshInstance3D.new()
	proxy.mesh = am
	proxy.material_override = _shadow_mat
	proxy.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
	proxy.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	proxy.position = org
	bshadow_root.add_child(proxy)
	_shadow_chunks[k] = proxy

# Live road edits (player tools, AI, MCP): all changes made in one frame are merged into one partial rebuild
# of just the affected areas, done at the start of the next frame.
var _roads_dirty: bool = false
var _roads_sim: CitySimulation

func request_roads_rebuild(sim: CitySimulation) -> void:
	_roads_dirty = true
	_roads_sim = sim

func roads_rebuild_pending() -> bool:
	if _roads_dirty:
		return true
	if _area_queue.is_empty():
		return false
	if batched_roads and road_stream_cap > 0.0:
		var max_r := road_stream_cap
		for k in _area_queue.keys():
			if _area_dist(k, stream_focus) <= max_r:
				return true
		return false
	return true

func _flush_roads() -> void:
	if not _roads_dirty or _roads_sim == null:
		return
	_roads_dirty = false
	for k in _roads_diff(_roads_sim.roads).keys():
		_area_queue[k] = true

# Rebuild queued road areas: at least one per frame, more while under the frame budget
var _area_queue: Dictionary = {}
var road_area_budget_usec: int = 8000
# Metropolis maps stream their roads in: nearest the camera first
const ROAD_STREAM_FROM := 6000      # segments
const ROAD_STREAM_NEAR := 2200.0    # m around the camera built while loading
var stream_focus: Vector3 = Vector3(8192, 0, 8192)   # set by the scene to the camera target
var _queue_focus: Vector3 = Vector3(INF, 0, INF)
var _stream_hold: bool = false      # no streaming while the world is being (re)built behind the loading screen

static func _area_dist(k: Vector2i, p: Vector3) -> float:
	return Vector2((float(k.x) + 0.5) * ROAD_CHUNK - p.x, (float(k.y) + 0.5) * ROAD_CHUNK - p.z).length()

# Queued areas reordered nearest-first when the camera has moved on
func _sort_area_queue() -> void:
	if _area_queue.size() < 2 or Vector2(stream_focus.x - _queue_focus.x, stream_focus.z - _queue_focus.z).length() < 300.0:
		return
	_queue_focus = stream_focus
	var keys: Array = _area_queue.keys()
	var f := stream_focus
	keys.sort_custom(func(a, b): return _area_dist(a, f) < _area_dist(b, f))
	_area_queue.clear()
	for k in keys:
		_area_queue[k] = true

# Scripted screenshots: the queued road areas now (all of them, or at most max_areas, nearest first)
func flush_all_road_areas(max_areas: int = 1 << 30) -> void:
	_flush_roads()
	_sort_area_queue()
	var done := 0
	var max_r := road_stream_cap if (batched_roads and road_stream_cap > 0.0) else 0.0
	while not _area_queue.is_empty() and _roads_sim != null and done < max_areas:
		var areas: Dictionary = {}
		for k in _area_queue.keys():
			if max_r > 0.0 and _area_dist(k, stream_focus) > max_r:
				break
			areas[k] = true
			_area_queue.erase(k)
			if areas.size() >= mini(64, max_areas - done):
				break
		if areas.is_empty():
			break
		done += areas.size()
		_rebuild_areas(_roads_sim, areas)

func _flush_road_areas() -> void:
	if _roads_sim == null or _stream_hold:
		return
	# Mobile VRAM guard: evict far road chunks beyond the visibility range back into the queue
	var max_r := road_stream_cap if (batched_roads and road_stream_cap > 0.0) else 0.0
	if max_r > 0.0 and _road_chunks.size() > 260:
		var evict_r := road_stream_cap + 900.0
		var evicted := 0
		for k in _road_chunks.keys():
			if _area_dist(k, stream_focus) > evict_r:
				var n: Node = _road_chunks[k]
				if is_instance_valid(n):
					n.queue_free()
				_road_chunks.erase(k)
				_chunk_lamps.erase(k)
				_area_queue[k] = true
				evicted += 1
				if evicted >= 16:
					break
	if _area_queue.is_empty():
		return
	_sort_area_queue()
	var t0 := Time.get_ticks_usec()
	var areas: Dictionary = {}
	for k in _area_queue.keys():
		if max_r > 0.0 and _area_dist(k, stream_focus) > max_r:
			break
		areas[k] = true
		_area_queue.erase(k)
		if areas.size() >= _areas_per_frame:
			break
	if areas.is_empty():
		return
	_rebuild_areas(_roads_sim, areas)
	var spent := Time.get_ticks_usec() - t0
	# adapt how many areas we take per frame to the measured cost
	var per_area := float(spent) / float(areas.size())
	_area_cost = lerpf(_area_cost, per_area, 0.35) if _area_cost > 0.0 else per_area
	# plan on the larger of the average and the latest cost so one cheap area doesn't invite a big batch
	_areas_per_frame = clampi(int(float(road_area_budget_usec) / maxf(maxf(_area_cost, per_area), 1.0)), 1, 32)

var _areas_per_frame: int = 1
var _area_cost: float = 0.0

func _rebuild_areas(sim: CitySimulation, areas: Dictionary) -> void:
	var existed := false
	for k in areas.keys():
		if _road_chunks.has(k):
			existed = true
			var n: Node = _road_chunks[k]
			if is_instance_valid(n):
				n.queue_free()
			_road_chunks.erase(k)
		_chunk_lamps.erase(k)
	if existed:   # (areas streamed in for the first time have nothing to replace)
		_road_mesh_entries = _road_mesh_entries.filter(func(e): return not areas.has(e.get("home", Vector2i(-99999, -99999))))
	_hover_target = null
	var t_rb := Time.get_ticks_usec()
	_build_all_roads(sim.roads, areas)
	if OS.has_environment("MV_PROFILE"):
		print("ROADFLUSH areas=%d (queued %d) ms=%.0f" % [areas.size(), _area_queue.size(), (Time.get_ticks_usec() - t_rb) / 1000.0])
	_road_flags_key = ""
	if _area_queue.is_empty():
		respawn_pedestrians(sim.roads)   # once the whole change has landed
	if existed:   # the forest was planted around the roads already there
		for seg in sim.roads.segments.values():
			if areas.has(_seg_home(seg)):
				_clear_trees_seg(seg)
	if _info_mode == "traffic":
		set_traffic_overlay(true, sim)

func _clear_trees_seg(seg: Dictionary) -> void:
	var hw: float = RoadNetwork.half_total_width(seg["type"]) + 3.0
	var tun: bool = int(seg.get("elev", 0)) < 0 or int(seg.get("elev", 0)) == 2
	for p in seg["poly"]:
		if tun and TerrainField.sample_height(p.x, p.z) - p.y > 3.0:
			continue
		_clear_trees_circle(p, hw)

func _clear_trees_along_roads(sim: CitySimulation) -> void:
	for seg in sim.roads.segments.values():
		var hw: float = RoadNetwork.half_total_width(seg["type"]) + 3.0
		var tun: bool = int(seg.get("elev", 0)) < 0 or int(seg.get("elev", 0)) == 2
		for p in seg["poly"]:
			if tun and TerrainField.sample_height(p.x, p.z) - p.y > 3.0:
				continue
			_clear_trees_circle(p, hw)

func rebuild_roads(sim: CitySimulation) -> void:
	_road_flags_key = ""
	_hover_target = null
	_clear_children(roads_root)
	_road_mesh_entries.clear()
	_traffic_mesh = null
	clear_routes()
	_build_all_roads(sim.roads)
	respawn_pedestrians(sim.roads)
	for seg in sim.roads.segments.values():
		var hw: float = RoadNetwork.half_total_width(seg["type"]) + 3.0
		var tun: bool = int(seg.get("elev", 0)) < 0 or int(seg.get("elev", 0)) == 2
		for p in seg["poly"]:
			if tun and TerrainField.sample_height(p.x, p.z) - p.y > 3.0:
				continue
			_clear_trees_circle(p, hw)
	if _info_mode == "traffic":
		set_traffic_overlay(true, sim)

var prof_add: Dictionary = {}
func _pa(k: String, t0: int) -> int:
	var now := Time.get_ticks_usec()
	prof_add[k] = int(prof_add.get(k, 0)) + now - t0
	return now

# Live changes (growth, level-ups, new services) are queued and rebuilt within a per-frame time budget,
# so a burst of updates in one simulation tick no longer stalls that frame.
var _build_queue: Dictionary = {}   # bid -> building dict (insertion ordered)
var build_budget_usec: int = 4000

var _bsig: Dictionary = {}   # bid -> visual signature of the mesh currently shown

# ---------------------------------------------------------------------------
# Districts: names floating over the map, and a tinted overlay while the district tool is active
# ---------------------------------------------------------------------------
var _district_root: Node3D
var _district_overlay: MeshInstance3D
var _district_overlay_on: bool = false
var _district_ver: int = -1

func set_district_overlay(on: bool, sim: CitySimulation) -> void:
	_district_overlay_on = on
	_district_ver = -1
	refresh_districts(sim)

var _rails: RailLayer

func _build_railways() -> void:
	if _rails != null and is_instance_valid(_rails):
		_rails.queue_free()
	_rails = null
	if not RealCities.is_real() or RealCities.rails().is_empty():
		return
	_rails = RailLayer.new()
	_rails.name = "Railways"
	add_child(_rails)
	_rails.build(self, RealCities.rails(), RealCities.rail_stations())

# Names of mountains, lakes and streams on real-city maps
var _map_labels: Node3D

func build_map_labels() -> void:
	if _map_labels != null and is_instance_valid(_map_labels):
		_map_labels.queue_free()
	_map_labels = null
	if not RealCities.is_real():
		return
	_map_labels = Node3D.new()
	_map_labels.name = "MapLabels"
	add_child(_map_labels)
	var items: Array = []
	var geo := RealCities.geo()
	for pk in geo.get("peaks", []):
		var p2 := RealCities.to_world(pk[0], pk[1])
		var h := TerrainField.sample_height(p2.x, p2.y)
		items.append([str(pk[3]) + "\n%dm" % int(pk[2]), Vector3(p2.x, h + 60.0, p2.y), Color(0.85, 1.0, 0.8)])
	for lk in geo.get("lakes", []):
		if float(lk[2]) < 150000.0:
			continue          # ponds stay unlabelled
		var p3 := RealCities.to_world(lk[0], lk[1])
		items.append([str(lk[3]), Vector3(p3.x, TerrainField.WATER_LEVEL + 25.0, p3.y), Color(0.75, 0.9, 1.0)])
	for s in geo.get("streams", []):
		var pts: Array = s[1]
		for f in [0.3, 0.75]:
			var m: Array = pts[int(pts.size() * f)]
			var p4 := RealCities.to_world(m[0], m[1])
			items.append([str(s[0]), Vector3(p4.x, TerrainField.sample_height(p4.x, p4.y) + 20.0, p4.y), Color(0.7, 0.85, 1.0)])
	for lb0 in geo.get("labels", []):
		var p5 := RealCities.to_world(lb0[0], lb0[1])
		items.append([str(lb0[2]), Vector3(p5.x, maxf(TerrainField.sample_height(p5.x, p5.y), TerrainField.WATER_LEVEL) + 40.0, p5.y), Color(0.8, 0.92, 1.0)])
	for it in items:
		var lb := Label3D.new()
		lb.text = it[0]
		lb.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		lb.fixed_size = true
		lb.pixel_size = 0.0009
		lb.font_size = 28
		lb.outline_size = 8
		lb.modulate = it[2]
		lb.outline_modulate = Color(0, 0, 0, 0.7)
		lb.no_depth_test = true
		lb.position = it[1]
		_map_labels.add_child(lb)

func refresh_districts(sim: CitySimulation) -> void:
	if _district_root == null:
		_district_root = Node3D.new()
		_district_root.name = "Districts"
		add_child(_district_root)
	var ds := sim.districts
	if ds.version == _district_ver and (_district_overlay != null) == _district_overlay_on:
		return
	_district_ver = ds.version
	_clear_children(_district_root)
	_district_overlay = null
	for d in ds.list:
		var c := ds.centroid(int(d["id"]))
		var lb := Label3D.new()
		lb.text = str(d["name"])
		lb.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		lb.fixed_size = true
		lb.pixel_size = 0.0011
		lb.font_size = 30
		lb.outline_size = 9
		lb.modulate = Districts.COLORS[int(d["color_idx"])].lightened(0.35)
		lb.outline_modulate = Color(0, 0, 0, 0.75)
		lb.no_depth_test = true
		lb.position = Vector3(c.x, TerrainField.sample_height(c.x, c.z) + 40.0, c.z)
		_district_root.add_child(lb)
	if not _district_overlay_on or ds.cells.is_empty():
		return
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var h := Districts.CELL * 0.5
	for k in ds.cells.keys():
		var d := ds.get_d(int(ds.cells[k]))
		var col: Color = Districts.COLORS[int(d.get("color_idx", 0))]
		col.a = 0.32
		var cx := (float(k.x) + 0.5) * Districts.CELL
		var cz := (float(k.y) + 0.5) * Districts.CELL
		var corners: Array = []
		for o in [Vector2(-h, -h), Vector2(h, -h), Vector2(h, h), Vector2(-h, h)]:
			var px: float = cx + o.x
			var pz: float = cz + o.y
			corners.append(Vector3(px, maxf(TerrainField.sample_height(px, pz), TerrainField.WATER_LEVEL) + 1.2, pz))
		for idx in [0, 1, 2, 0, 2, 3]:
			st.set_color(col)
			st.add_vertex(corners[idx])
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.vertex_color_use_as_albedo = true
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	_district_overlay = MeshInstance3D.new()
	_district_overlay.mesh = st.commit()
	_district_overlay.material_override = m
	_district_overlay.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_district_root.add_child(_district_overlay)

# ---------------------------------------------------------------------------
# Utility lines: 송전선 on lattice pylons, 광역 상수도관 as a pipe on low saddles
# ---------------------------------------------------------------------------
var _util_root: Node3D
var _util_ver: int = -1

func refresh_utility(sim: CitySimulation) -> void:
	if _util_root == null:
		_util_root = Node3D.new()
		_util_root.name = "UtilityLines"
		add_child(_util_root)
	if sim.util.lines_version == _util_ver:
		return
	_util_ver = sim.util.lines_version
	_clear_children(_util_root)
	_bucket_buildings(sim)
	_util_paths.clear()
	var u_bases: Array = []
	var u_dirs: Array = []
	var u_tip_groups: Array = []
	var u_risers: Array = []   # [tower index, direction toward the line end]
	var saddle_st := SurfaceTool.new()
	saddle_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var pipe_st := SurfaceTool.new()
	pipe_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for l in sim.util.lines:
		_util_paths.append([Vector2(l["a"].x, l["a"].z), Vector2(l["b"].x, l["b"].z)])
		var a: Vector3 = l["a"]
		var b: Vector3 = l["b"]
		var a2 := Vector2(a.x, a.z)
		var b2 := Vector2(b.x, b.z)
		var ln := a2.distance_to(b2)
		var dir := Vector3(b.x - a.x, 0, b.z - a.z).normalized()
		var side := Vector3(-dir.z, 0, dir.x)
		if l["kind"] == "power":
			# towers stand on open ground only: the end towers step back from the plant / road they serve,
			# the ones in between shift along the line to dodge roads, bridges and buildings (or are left out)
			var ad := (b2 - a2).normalized()
			var spots: Array = []
			var n := maxi(1, int(ceil(ln / 160.0)))
			for i in range(n + 1):
				var t := float(i) / float(n)
				var nominal := a2.lerp(b2, t)
				var sp := Vector2.INF
				if i == 0 or i == n:
					# walk inward from the end
					var into := ad if i == 0 else -ad
					var dd := 0.0
					while dd <= minf(120.0, ln * 0.45):
						if _pylon_spot_ok(sim, nominal + into * dd, 6.0):
							sp = nominal + into * dd
							break
						dd += 6.0
				else:
					sp = _free_pylon_spot(sim, nominal, ad, 6.0, 60.0)
				if sp != Vector2.INF and (spots.is_empty() or (spots[spots.size() - 1] as Vector2).distance_to(sp) > 25.0):
					spots.append(sp)
			# where a tower had to step back from the end (dense city), the line drops to an underground
			# cable at a riser pole (지중화 케이블 접속)
			if not spots.is_empty():
				var s0: Vector2 = spots[0]
				var s1: Vector2 = spots[spots.size() - 1]
				if s0.distance_to(a2) > 12.0:
					u_risers.append([u_bases.size(), -ad])
				if s1.distance_to(b2) > 12.0 or spots.size() == 1:
					u_risers.append([u_bases.size() + spots.size() - 1, ad if s1.distance_to(b2) > 12.0 else -ad])
			for p2 in spots:
				var base := Vector3(p2.x, TerrainField.sample_height(p2.x, p2.y), p2.y)
				u_bases.append(base)
				u_dirs.append(dir)
				tower_spots.append(base)
				_clear_trees_circle(base, 7.0)
			u_tip_groups.append(spots.size())
		else:
			var n := maxi(1, int(ceil(ln / 24.0)))
			var last := Vector3.INF
			for i in range(n + 1):
				var p2 := a2.lerp(b2, float(i) / float(n))
				# the main dips underground under roads, buildings and rivers; only open stretches show
				if not _pylon_spot_ok(sim, p2, 1.5):
					last = Vector3.INF
					continue
				var gy := TerrainField.sample_height(p2.x, p2.y)
				var cur := Vector3(p2.x, gy + 1.4, p2.y)
				_st_cuboid(saddle_st, Vector3(p2.x, gy + 0.45, p2.y), Vector3(1.6, 0.9, 0.7), atan2(dir.x, dir.z))
				if last != Vector3.INF:
					_st_beam(pipe_st, last, cur, 1.1)
				last = cur
	if not u_bases.is_empty():
		var tips := _place_towers(_util_root, u_bases, u_dirs, 30.0)
		var wst := SurfaceTool.new()
		wst.begin(Mesh.PRIMITIVE_TRIANGLES)
		var idx := 0
		for cnt in u_tip_groups:
			for i in range(1, int(cnt)):
				_string_wires_st(wst, tips[idx + i - 1], tips[idx + i], 4.0, 0.16)
			idx += int(cnt)
		for rs in u_risers:
			var ti: int = rs[0]
			var tow: Vector3 = u_bases[ti]
			var to: Vector2 = rs[1]
			var rp := Vector2(tow.x, tow.z) + to * 11.0
			if not _pylon_spot_ok(sim, rp, 1.0):
				rp = Vector2(tow.x, tow.z) + Vector2(-to.y, to.x) * 9.0
			var gy := TerrainField.sample_height(rp.x, rp.y)
			var top := Vector3(rp.x, gy + 12.0, rp.y)
			_st_beam(saddle_st, Vector3(rp.x, gy, rp.y), top, 0.45)          # riser pole
			_st_cuboid(saddle_st, Vector3(rp.x, gy + 0.6, rp.y) + Vector3(to.x, 0, to.y) * 1.2, Vector3(1.4, 1.2, 0.9), atan2(to.x, to.y))   # cable box
			_st_beam(saddle_st, top + Vector3(-1.2, 0, 0), top + Vector3(1.2, 0, 0), 0.25)
			for k in range(mini(3, (tips[ti] as Array).size())):
				var tip: Vector3 = tips[ti][k * 2 + 1] if (tips[ti] as Array).size() > k * 2 + 1 else tips[ti][k]
				var end := top + Vector3(float(k - 1) * 1.0, 0, 0)
				var last := tip
				for s in range(1, 5):
					var u := float(s) / 4.0
					var cur := tip.lerp(end, u)
					cur.y -= 1.2 * u * (1.0 - u)
					_st_beam(wst, last, cur, 0.14)
					last = cur
		_commit_st(_util_root, wst, B.mat_granite_dark, "Wires")
	_commit_st(_util_root, saddle_st, B.mat_concrete, "PipeSaddles")
	_commit_st(_util_root, pipe_st, B.mat_bridge_steel, "Pipes")

# Everything the building mesh depends on. Updates that only change problems, occupancy or prices keep the mesh.
static func _vis_sig(b: Dictionary) -> String:
	var fill_b := 0
	if b["type"] == "landfill":
		fill_b = int(10.0 * float(b.get("fill_amt", 0.0)) / float(CitySimulation.BUILDING_SPECS["landfill"]["gar_store"]))
	return "%s|%s|%d|%d|%.2f|%.2f|%.2f|%.3f|%s|%s|%s|%d" % [b["type"], b["status"], int(b["level"]), int(b["style"]), float(b["w"]), float(b["d"]),
		float(b["h"]), float(b["yaw"]), str(b["pos"]), str(b.get("hagwon", false)) + str(b.get("dspec", "")) + str(b.get("hanok", false)), str(b.get("name", "")), fill_b]

func queue_building(b: Dictionary) -> void:
	var bid: int = b["id"]
	if (_bnodes.has(bid) or _schunk_of.has(bid)) and not _build_queue.has(bid) and _bsig.get(bid, "") == _vis_sig(b):
		_update_icon(b)
		if _info_mode != "none":
			_apply_building_overlay(b)
		return
	if OS.has_environment("MV_PROFILE") and _bsig.has(bid):
		var a: PackedStringArray = String(_bsig[bid]).split("|")
		var c: PackedStringArray = _vis_sig(b).split("|")
		for i in range(mini(a.size(), c.size())):
			if a[i] != c[i]:
				var why: String = ["type", "status", "level", "style", "w", "d", "h", "yaw", "pos", "hagwon", "name", "fill"][i]
				if why == "status": why += ":" + a[i] + ">" + c[i]
				prof_add["why_" + why] = int(prof_add.get("why_" + why, 0)) + 1
	_build_queue[bid] = b

var flush_usec: int = 0   # time spent on queued rebuilds + shadow cells this frame (profiling)

func flush_build_queue(force: bool) -> void:
	if gis_mode:
		return
	if not _schunk_dirty.is_empty():
		_flush_schunks()
	if _build_queue.is_empty():
		return
	var t0 := Time.get_ticks_usec()
	for bid in _build_queue.keys():
		var b: Dictionary = _build_queue[bid]
		_build_queue.erase(bid)
		add_building(b)
		if not force and Time.get_ticks_usec() - t0 > build_budget_usec:
			break

func pending_builds() -> int:
	return _build_queue.size()

func pending_shadow_cells() -> int:
	return _shadow_dirty.size()

# ---------------------------------------------------------------------------
# Metropolis maps: ordinary buildings are merged per 256 m chunk (one mesh per material) instead of one node each
const SIMPLE_CHUNK := 256.0
var _schunks: Dictionary = {}       # Vector2i -> {"members": {bid: b}, "node": MeshInstance3D}
var _schunk_of: Dictionary = {}     # bid -> Vector2i
var _schunk_dirty: Dictionary = {}

func _simple_ok(b: Dictionary) -> bool:
	if b["status"] != "active":
		return false
	if B.mobile_simple and BuildingBuilder.MOBILE_SIMPLE_TYPES.has(b["type"]):
		return true
	return B.simple and b["zoned"] and BuildingBuilder.SIMPLE_TYPES.has(b["type"])

func _flush_schunks() -> void:
	for k in _schunk_dirty.keys():
		var ch: Dictionary = _schunks.get(k, {})
		if ch.is_empty():
			continue
		if ch["node"] != null and is_instance_valid(ch["node"]):
			(ch["node"] as Node).queue_free()
		ch["node"] = null
		var members: Dictionary = ch["members"]
		if members.is_empty():
			_schunks.erase(k)
			continue
		var cs := 512.0 if B.mobile_simple else SIMPLE_CHUNK
		var origin := Vector3((float(k.x) + 0.5) * cs, 0.0, (float(k.y) + 0.5) * cs)
		var acc: Dictionary = {}        # material -> merged arrays
		B.collect_out = acc
		for b in members.values():
			B.collect_xf = Transform3D(Basis(Vector3.UP, float(b["yaw"])), Vector3(b["pos"]) - origin)
			var node := B.build_building(b)
			node.free()
		B.collect_out = null
		var am := ArrayMesh.new()
		for mat in acc.keys():
			am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, BuildingBuilder.arrays_of(acc[mat]))
			am.surface_set_material(am.get_surface_count() - 1, mat)
		var cm := MeshInstance3D.new()
		cm.name = "City_%d_%d" % [k.x, k.y]
		cm.mesh = am
		cm.position = origin

		if not shadow_proxies:
			cm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		buildings_root.add_child(cm)
		ch["node"] = cm
	_schunk_dirty.clear()

func add_building(b: Dictionary) -> void:
	var t := Time.get_ticks_usec()
	remove_building(b["id"])
	t = _pa("remove", t)
	if _simple_ok(b):
		var cs := 512.0 if B.mobile_simple else SIMPLE_CHUNK
		var k := Vector2i(int(floor(b["pos"].x / cs)), int(floor(b["pos"].z / cs)))
		if not _schunks.has(k):
			_schunks[k] = {"members": {}, "node": null}
		_schunks[k]["members"][b["id"]] = b
		_schunk_of[b["id"]] = k
		_schunk_dirty[k] = true
		_bsig[b["id"]] = _vis_sig(b)
		_clear_trees_circle(b["pos"], Vector2(b["w"], b["d"]).length() * 0.5 + 2.0)
		_update_icon(b)
		return
	var node := B.build_building(b)
	_bsig[b["id"]] = _vis_sig(b)
	t = _pa("build", t)
	if bld_vis_range > 0.0 or not shadow_proxies:
		var vr := bld_vis_range * (1.6 if float(b["h"]) > 40.0 else 1.0)
		for ch in node.get_children():
			if ch is GeometryInstance3D:
				var gi := ch as GeometryInstance3D
				if bld_vis_range > 0.0:
					gi.visibility_range_end = vr
					gi.visibility_range_end_margin = 200.0
				if not shadow_proxies:
					gi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	buildings_root.add_child(node)
	t = _pa("add_child", t)
	_bnodes[b["id"]] = node
	var rotor = node.get_meta("rotor") if node.has_meta("rotor") else null
	if rotor != null:
		_rotors[b["id"]] = rotor
	_clear_trees_circle(b["pos"], Vector2(b["w"], b["d"]).length() * 0.5 + 2.0)
	t = _pa("trees", t)
	prof_add["n"] = int(prof_add.get("n", 0)) + 1
	if shadow_proxies and node.has_meta("merged") and node.has_meta("shadow_verts"):
		var k := Vector2i(int(floor(float(b["pos"].x) / SHADOW_CHUNK)), int(floor(float(b["pos"].z) / SHADOW_CHUNK)))
		_shadow_of[b["id"]] = k
		if not _shadow_members.has(k):
			_shadow_members[k] = {}
		_shadow_members[k][b["id"]] = true
		if not _shadow_dirty.has(k):
			_shadow_dirty[k] = Time.get_ticks_msec()
	_update_icon(b)
	if _info_mode != "none":
		_apply_building_overlay(b)

func update_building(b: Dictionary) -> void:
	add_building(b)

func remove_building(bid: int) -> void:
	_build_queue.erase(bid)
	_bsig.erase(bid)
	if _schunk_of.has(bid):
		var k: Vector2i = _schunk_of[bid]
		_schunk_of.erase(bid)
		if _schunks.has(k):
			(_schunks[k]["members"] as Dictionary).erase(bid)
			_schunk_dirty[k] = true
	if _bnodes.has(bid):
		var n: Node3D = _bnodes[bid]
		if _hover_target != null and is_instance_valid(_hover_target) and n.is_ancestor_of(_hover_target):
			_hover_target = null
		n.queue_free()
		_bnodes.erase(bid)
	_rotors.erase(bid)
	if _shadow_of.has(bid):
		var k: Vector2i = _shadow_of[bid]
		_shadow_of.erase(bid)
		(_shadow_members[k] as Dictionary).erase(bid)
		if not _shadow_dirty.has(k):
			_shadow_dirty[k] = Time.get_ticks_msec()
	if _icons.has(bid):
		(_icons[bid] as Node).queue_free()
		_icons.erase(bid)

func get_building_mesh(bid: int) -> MeshInstance3D:
	if not _bnodes.has(bid):
		return null
	var n: Node3D = _bnodes[bid]
	return n.get_meta("merged") if n.has_meta("merged") else null

# ---------------------------------------------------------------------------
# Problem notification icons
# ---------------------------------------------------------------------------
func _update_icon(b: Dictionary) -> void:
	var bid: int = b["id"]
	var kind := ""
	if b["status"] == "burning":
		kind = "fire"
	elif b["status"] == "abandoned":
		kind = "abandoned"
	else:
		var probs: Array = b.get("problems", [])
		if not b["has_power"]: kind = "power"
		elif not b["has_water"]: kind = "water"
		elif probs.has("goods"): kind = "goods"
		elif probs.has("pollution"): kind = "pollution"
		elif probs.has("garbage"): kind = "garbage"
	if b["status"] == "flooded":
		kind = "flood"
	if kind == "":
		if _icons.has(bid):
			(_icons[bid] as Node).queue_free()
			_icons.erase(bid)
		return
	var sp: Sprite3D
	if _icons.has(bid):
		sp = _icons[bid]
	else:
		if _icons.size() >= max_icons:
			return
		sp = Sprite3D.new()
		sp.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		sp.fixed_size = true
		sp.pixel_size = 0.00026
		sp.no_depth_test = true
		sp.render_priority = 10
		sp.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		sp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		icons_root.add_child(sp)
		_icons[bid] = sp
	sp.texture = _get_icon_texture(kind)
	var by: float = b["pos"].y + b["h"] + 9.0
	sp.position = Vector3(b["pos"].x, by, b["pos"].z)
	sp.set_meta("base_y", by)

func _get_icon_texture(kind: String) -> Texture2D:
	if _icon_tex.has(kind):
		return _icon_tex[kind]
	var tex := ImageTexture.create_from_image(UiIcons.make_problem_icon(kind, 96))
	_icon_tex[kind] = tex
	return tex

# ---------------------------------------------------------------------------
# Zoning grid
# ---------------------------------------------------------------------------
func set_zones_visible(v: bool, sim: CitySimulation) -> void:
	_zones_visible = v
	zone_mmi.visible = v
	if v:
		refresh_zones(sim)

func refresh_zones(sim: CitySimulation) -> void:
	if not _zones_visible or sim.zones.version == _zones_version:
		return
	_zones_version = sim.zones.version
	var cells: Array = sim.zones.cells.values()
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	var q := QuadMesh.new()
	q.size = Vector2(ZoneGrid.CELL - 0.4, ZoneGrid.CELL - 0.4)
	q.orientation = PlaneMesh.FACE_Y
	mm.mesh = q
	mm.instance_count = cells.size()
	for i in range(cells.size()):
		var c: Dictionary = cells[i]
		var p: Vector3 = c["pos"]
		var nrm := TerrainField.sample_normal(p.x, p.z)
		var fwd := Vector3(sin(c["yaw"]), 0, cos(c["yaw"]))
		var xax := nrm.cross(fwd).normalized()
		var zax := xax.cross(nrm).normalized()
		var basis := Basis(xax, nrm, zax)
		mm.set_instance_transform(i, Transform3D(basis, Vector3(p.x, TerrainField.sample_height(p.x, p.z) + 0.55, p.z)))
		var col := Color(1, 1, 1, 0.20)
		if c["zone"] != ZoneGrid.Zone.NONE:
			col = ZoneGrid.ZONE_INFO[c["zone"]]["color"]
			col.a = 0.16 if c["bid"] > 0 else 0.62
		elif c["bid"] > 0:
			col.a = 0.0
		mm.set_instance_color(i, col)
	zone_mmi.multimesh = mm

# ---------------------------------------------------------------------------
# Tool previews
# ---------------------------------------------------------------------------
func show_ghost(ev: Dictionary, h: float, radius: float) -> void:
	var w: float = ev["w"]
	var d: float = ev["d"]
	(ghost_box.mesh as BoxMesh).size = Vector3(w, h, d)
	var p: Vector3 = ev["pos"]
	ghost_box.transform = Transform3D(Basis(Vector3.UP, ev["yaw"]), p + Vector3(0, h * 0.5 + 0.3, 0))
	ghost_mat.albedo_color = Color(0.25, 0.92, 0.55, 0.42) if ev["valid"] else Color(1.0, 0.25, 0.22, 0.45)
	ghost_box.visible = true
	if radius > 0.0:
		coverage_ring.visible = true
		coverage_ring.transform = Transform3D(Basis().scaled(Vector3(radius, 1, radius)), p + Vector3(0, 2.0, 0))
		_ring_mat_cov.set_shader_parameter("ring_color", Color(0.35, 0.85, 1.0, 0.9) if ev["valid"] else Color(1.0, 0.35, 0.3, 0.9))
		_ring_mat_cov.set_shader_parameter("fill_alpha", 0.10)
	else:
		coverage_ring.visible = false

func hide_ghost() -> void:
	ghost_box.visible = false
	coverage_ring.visible = false

func show_brush(pos: Vector3, radius: float, col: Color) -> void:
	brush_ring.visible = true
	brush_ring.transform = Transform3D(Basis().scaled(Vector3(radius, 1, radius)), pos + Vector3(0, 1.0, 0))
	_ring_mat_brush.set_shader_parameter("ring_color", col)
	_ring_mat_brush.set_shader_parameter("fill_alpha", 0.18)

func hide_brush() -> void:
	brush_ring.visible = false

func show_marquee_box(a: Vector3, b: Vector3, col: Color) -> void:
	var min_x := minf(a.x, b.x)
	var max_x := maxf(a.x, b.x)
	var min_z := minf(a.z, b.z)
	var max_z := maxf(a.z, b.z)
	if max_x - min_x < 1.5 and max_z - min_z < 1.5:
		hide_marquee_box()
		return
	var nx := clampi(int(ceil((max_x - min_x) / 16.0)), 1, 12)
	var nz := clampi(int(ceil((max_z - min_z) / 16.0)), 1, 12)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for ix in range(nx):
		var x0 := lerpf(min_x, max_x, float(ix) / float(nx))
		var x1 := lerpf(min_x, max_x, float(ix + 1) / float(nx))
		for iz in range(nz):
			var z0 := lerpf(min_z, max_z, float(iz) / float(nz))
			var z1 := lerpf(min_z, max_z, float(iz + 1) / float(nz))
			var p00 := Vector3(x0, TerrainField.sample_height(x0, z0) + 0.85, z0)
			var p10 := Vector3(x1, TerrainField.sample_height(x1, z0) + 0.85, z0)
			var p11 := Vector3(x1, TerrainField.sample_height(x1, z1) + 0.85, z1)
			var p01 := Vector3(x0, TerrainField.sample_height(x0, z1) + 0.85, z1)
			st.add_vertex(p00); st.add_vertex(p10); st.add_vertex(p11)
			st.add_vertex(p00); st.add_vertex(p11); st.add_vertex(p01)
	marquee_fill.mesh = st.commit()
	_marquee_fill_mat.albedo_color = Color(col.r, col.g, col.b, 0.24)
	marquee_fill.visible = true

	# Crisp perimeter border ribbon draped slightly above fill
	var sb := SurfaceTool.new()
	sb.begin(Mesh.PRIMITIVE_TRIANGLES)
	var bw := clampf(minf(max_x - min_x, max_z - min_z) * 0.06, 0.9, 2.2)
	var edges := [
		[Vector2(min_x, min_z), Vector2(max_x, min_z), nx],
		[Vector2(max_x, min_z), Vector2(max_x, max_z), nz],
		[Vector2(max_x, max_z), Vector2(min_x, max_z), nx],
		[Vector2(min_x, max_z), Vector2(min_x, min_z), nz],
	]
	for e in edges:
		var e0: Vector2 = e[0]
		var e1: Vector2 = e[1]
		var segs: int = int(e[2])
		var dir := (e1 - e0).normalized()
		var nrm := Vector2(-dir.y, dir.x) * (bw * 0.5)
		for k in range(segs):
			var q0 := e0.lerp(e1, float(k) / float(segs))
			var q1 := e0.lerp(e1, float(k + 1) / float(segs))
			var v0 := Vector3(q0.x - nrm.x, TerrainField.sample_height(q0.x - nrm.x, q0.y - nrm.y) + 1.15, q0.y - nrm.y)
			var v1 := Vector3(q0.x + nrm.x, TerrainField.sample_height(q0.x + nrm.x, q0.y + nrm.y) + 1.15, q0.y + nrm.y)
			var v2 := Vector3(q1.x + nrm.x, TerrainField.sample_height(q1.x + nrm.x, q1.y + nrm.y) + 1.15, q1.y + nrm.y)
			var v3 := Vector3(q1.x - nrm.x, TerrainField.sample_height(q1.x - nrm.x, q1.y - nrm.y) + 1.15, q1.y - nrm.y)
			sb.add_vertex(v0); sb.add_vertex(v1); sb.add_vertex(v2)
			sb.add_vertex(v0); sb.add_vertex(v2); sb.add_vertex(v3)
	marquee_border.mesh = sb.commit()
	_marquee_border_mat.albedo_color = Color(col.r, col.g, col.b, 0.92)
	marquee_border.visible = true

func hide_marquee_box() -> void:
	if marquee_fill != null:
		marquee_fill.visible = false
	if marquee_border != null:
		marquee_border.visible = false

func set_hover(sim: CitySimulation, bid: int, seg_id: int) -> void:
	var target: GeometryInstance3D = null
	if bid > 0:
		target = get_building_mesh(bid)
	elif seg_id > 0:
		for e in _road_mesh_entries:
			if e["seg_id"] == seg_id:
				target = e["node"]
				break
	if target == _hover_target:
		return
	if _hover_target != null and is_instance_valid(_hover_target):
		_hover_target.material_overlay = null
		if _info_mode != "none" and bid > 0:
			pass
	_hover_target = target
	if target != null:
		target.material_overlay = _hover_mat
	elif _info_mode != "none":
		refresh_infoview(sim)

func clear_hover(sim: CitySimulation) -> void:
	if _hover_target != null and is_instance_valid(_hover_target):
		_hover_target.material_overlay = null
	_hover_target = null
	if _info_mode != "none":
		refresh_infoview(sim)

func update_road_preview(points: Array[Vector3], half_w: float = 4.5, valid: bool = true) -> void:
	if points.size() < 2:
		preview_mesh_inst.mesh = null
		return
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in range(points.size() - 1):
		var a := points[i] + Vector3(0, 0.9, 0)
		var b := points[i + 1] + Vector3(0, 0.9, 0)
		var d := (b - a).normalized()
		var r := Vector3(-d.z, 0.0, d.x).normalized() * half_w
		st.add_vertex(a - r); st.add_vertex(a + r); st.add_vertex(b + r)
		st.add_vertex(a - r); st.add_vertex(b + r); st.add_vertex(b - r)
	st.generate_normals()
	preview_mesh_inst.mesh = st.commit()
	B.mat_preview.albedo_color = Color(0.25, 0.80, 1.0, 0.55) if valid else Color(1.0, 0.3, 0.25, 0.55)

func update_prefab_preview(polylines: Array, valid: bool = true) -> void:
	if polylines.is_empty():
		preview_mesh_inst.mesh = null
		return
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var added := 0
	for item in polylines:
		var pts: Array = item[0]
		var half_w: float = float(item[1])
		for i in range(pts.size() - 1):
			var a: Vector3 = (pts[i] as Vector3) + Vector3(0, 0.9, 0)
			var b: Vector3 = (pts[i + 1] as Vector3) + Vector3(0, 0.9, 0)
			var d := Vector3(b.x - a.x, 0.0, b.z - a.z)
			if d.length_squared() < 0.01:
				continue
			var r := Vector3(-d.z, 0.0, d.x).normalized() * half_w
			st.add_vertex(a - r); st.add_vertex(a + r); st.add_vertex(b + r)
			st.add_vertex(a - r); st.add_vertex(b + r); st.add_vertex(b - r)
			added += 1
	if added == 0:
		preview_mesh_inst.mesh = null
		return
	st.generate_normals()
	preview_mesh_inst.mesh = st.commit()
	B.mat_preview.albedo_color = Color(0.25, 0.85, 0.98, 0.56) if valid else Color(1.0, 0.3, 0.25, 0.56)

# Dashed glowing 3D alignment guide lines for 90° perpendicular / 180° collinear / parallel road snapping
func update_road_guides(lines: Array) -> void:
	if _guide_mesh != null and is_instance_valid(_guide_mesh):
		_guide_mesh.queue_free()
	_guide_mesh = null
	if lines.is_empty():
		return
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var added := 0
	for item in lines:
		var p0: Vector3 = item[0]
		var p1: Vector3 = item[1]
		var col: Color = item[2]
		var dv := Vector3(p1.x - p0.x, 0.0, p1.z - p0.z)
		var L := dv.length()
		if L < 1.0:
			continue
		var dir := dv / L
		var right := Vector3(-dir.z, 0.0, dir.x) * 0.65
		st.set_color(col)
		var pos := 0.0
		while pos < L:
			var seg_end := minf(pos + 6.0, L)
			var a := p0.lerp(p1, pos / L)
			var b := p0.lerp(p1, seg_end / L)
			a.y = TerrainField.sample_height(a.x, a.z) + 0.75
			b.y = TerrainField.sample_height(b.x, b.z) + 0.75
			st.add_vertex(a - right); st.add_vertex(b - right); st.add_vertex(a + right)
			st.add_vertex(a + right); st.add_vertex(b - right); st.add_vertex(b + right)
			added += 1
			pos += 10.5
	if added == 0:
		return
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.vertex_color_use_as_albedo = true
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.render_priority = 5
	_guide_mesh = MeshInstance3D.new()
	_guide_mesh.name = "RoadGuides"
	_guide_mesh.mesh = st.commit()
	_guide_mesh.material_override = mat
	_guide_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_guide_mesh)

func show_snap_marker(pos: Vector3, visible_flag: bool) -> void:
	preview_marker.visible = visible_flag
	if visible_flag:
		preview_marker.position = pos + Vector3(0, 0.9, 0)

# ---------------------------------------------------------------------------
# Info views
# ---------------------------------------------------------------------------
const SVC_COLORS := {
	"fire": Color(0.98, 0.42, 0.18), "police": Color(0.25, 0.48, 1.0), "health": Color(0.95, 0.28, 0.42),
	"edu": Color(0.62, 0.42, 0.98), "park": Color(0.25, 0.85, 0.35)
}
const NET_COLORS := [Color(0.30, 0.75, 0.95), Color(0.45, 0.85, 0.40), Color(0.80, 0.55, 0.95), Color(0.95, 0.85, 0.30),
	Color(0.35, 0.90, 0.80), Color(0.95, 0.55, 0.75), Color(0.60, 0.70, 1.0)]
const SVC_TYPES := {
	"fire": ["fire"], "police": ["police"], "health": ["hospital"], "edu": ["school", "university", "library"], "park": ["park", "landmark", "market"]
}

static func _ramp(t: float) -> Color:
	t = clampf(t, 0.0, 1.0)
	if t < 0.5:
		return Color(0.92, 0.22, 0.18).lerp(Color(0.98, 0.84, 0.20), t * 2.0)
	return Color(0.98, 0.84, 0.20).lerp(Color(0.22, 0.82, 0.30), (t - 0.5) * 2.0)

func _overlay_mat(col: Color) -> StandardMaterial3D:
	var key := col.to_html(false)
	if _overlay_mats.has(key):
		return _overlay_mats[key]
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(col.r, col.g, col.b, 0.86)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.roughness = 0.9
	_overlay_mats[key] = m
	return m

func _building_overlay_color(b: Dictionary, mode: String) -> Color:
	var neutral := Color(0.86, 0.87, 0.88)
	var spec: Dictionary = CitySimulation.BUILDING_SPECS[b["type"]]
	match mode:
		"power":
			if spec["pow"] > 0.0: return Color(0.98, 0.86, 0.22)
			if not b["has_power"] and str(b.get("util_why", "")) == "nogrid": return Color(0.70, 0.30, 0.95)
			return Color(0.40, 0.84, 0.40) if b["has_power"] else Color(0.95, 0.24, 0.20)
		"water":
			if spec["wat"] > 0.0 or spec.get("reservoir", false): return Color(0.25, 0.85, 0.95)
			if not b["has_water"] and str(b.get("util_why", "")) == "pressure": return Color(1.0, 0.58, 0.15)
			return Color(0.30, 0.58, 1.0) if b["has_water"] else Color(0.95, 0.24, 0.20)
		"landvalue":
			return _ramp(float(b["land_value"]) / 80.0) if b["zoned"] else neutral
		"happiness":
			return _ramp((float(b["happy"]) - 0.25) / 0.7) if b["zoned"] else neutral
		"level":
			if not b["zoned"]: return neutral
			var mx: int = spec.get("max_lvl", 1)
			return Color(0.75, 0.80, 0.95).lerp(Color(0.40, 0.20, 0.85), float(b["level"] - 1) / maxf(1.0, float(mx - 1)))
		"zoning":
			if b["type"] == "apt_complex":
				return ZoneGrid.ZONE_INFO[ZoneGrid.Zone.RES_HIGH]["color"]
			if b["zoned"]:
				var zz := ZoneGrid.zone_of_btype(b["type"])
				if zz != ZoneGrid.Zone.NONE:
					return ZoneGrid.ZONE_INFO[zz]["color"]
			return neutral
		"pollution":
			return Color(0.62, 0.44, 0.18) if b["type"] == "ind" else neutral
		"price":
			if b["zoned"] and CitySimulation.is_res_type(b["type"]):
				return _ramp(float(b.get("price", 0.0)) / 2600.0)
			return neutral
		"school":
			if b["type"] == "school" or b["type"] == "university": return Color(0.55, 0.35, 0.95)
			if b.get("hagwon", false): return Color(0.95, 0.45, 0.85)
			if b["zoned"] and CitySimulation.is_res_type(b["type"]):
				return _ramp(float(b.get("school_q", 0.0)))
			return neutral
		"age":
			if not b["zoned"] or _sim_ref == null: return neutral
			var a := float(_sim_ref.building_age(b)) / float(_sim_ref.old_days())
			return Color(0.35, 0.85, 0.45).lerp(Color(0.95, 0.80, 0.30), clampf(a, 0.0, 1.0)).lerp(Color(0.55, 0.30, 0.15), clampf(a - 1.0, 0.0, 1.0))
		"network":
			var why := str(b.get("util_why", ""))
			if why == "nogrid": return Color(0.95, 0.20, 0.18)
			if why != "": return Color(1.0, 0.58, 0.12)
			if float(b.get("sd", 0.0)) > UtilityNet.SEWER_REACH * (_sim_ref.util.reach if _sim_ref != null else 1.0) and float(spec["wat"]) < 0.0: return Color(0.45, 0.45, 0.47)
			var pg: int = int(b.get("pg", 0))
			if pg == 0: return neutral
			return NET_COLORS[absi(pg * 2654435761) % NET_COLORS.size()]
		"flood":
			if b["status"] == "flooded": return Color(0.15, 0.40, 0.95)
			if b["type"] == "drain_pump": return Color(0.25, 0.85, 0.55)
			return neutral
		"transit":
			if b["type"] == "metro_station": return Color(0.15, 0.85, 0.45)
			if b["zoned"] and CitySimulation.is_res_type(b["type"]):
				return _ramp(float(b.get("transit_acc", 0.0)))
			return neutral
		"fire", "police", "health", "edu", "park":
			return SVC_COLORS[mode] if SVC_TYPES[mode].has(b["type"]) else neutral
	return neutral

func _apply_building_overlay(b: Dictionary) -> void:
	var mi := get_building_mesh(b["id"])
	if mi == null or mi == _hover_target:
		return
	if _info_mode == "none":
		mi.material_overlay = null
	else:
		mi.material_overlay = _overlay_mat(_building_overlay_color(b, _info_mode))

func set_infoview(mode: String, sim: CitySimulation) -> void:
	_info_mode = mode
	_sim_ref = sim
	for b in sim.buildings:
		_apply_building_overlay(b)
	set_traffic_overlay(mode == "traffic", sim)
	set_transit_overlay(mode == "transit" or map_mode)
	set_zones_visible(mode == "zoning" or _zones_visible and mode == "none" and zone_mmi.visible, sim)
	if terrain_mat != null:
		if mode == "none":
			terrain_mat.set_shader_parameter("overlay_strength", 0.0)
		else:
			_paint_overlay(mode, sim)
			terrain_mat.set_shader_parameter("overlay_tex", _overlay_tex)
			terrain_mat.set_shader_parameter("overlay_strength", 1.0)

func _paint_overlay(mode: String, sim: CitySimulation) -> void:
	# Only the developed footprint is painted (the map is 512 x 512 over 16 km)
	var res := CitySimulation.MAP_RES
	_overlay_img.fill(Color(0, 0, 0, 0))
	var near := {}
	var lo := Vector2i(res, res)
	var hi := Vector2i(-1, -1)
	for c in sim.zones.cells.values():
		var g := Vector2i(clampi(int(c["pos"].x / CitySimulation.MAP_CELL), 0, res - 1), clampi(int(c["pos"].z / CitySimulation.MAP_CELL), 0, res - 1))
		near[g] = true
	for b in sim.buildings:
		var g := Vector2i(clampi(int(b["pos"].x / CitySimulation.MAP_CELL), 0, res - 1), clampi(int(b["pos"].z / CitySimulation.MAP_CELL), 0, res - 1))
		near[g] = true
	for g in near.keys():
		lo = Vector2i(mini(lo.x, g.x), mini(lo.y, g.y))
		hi = Vector2i(maxi(hi.x, g.x), maxi(hi.y, g.y))
	if hi.x < 0:
		_overlay_tex.update(_overlay_img)
		return
	var pad := 20
	lo = Vector2i(maxi(0, lo.x - pad), maxi(0, lo.y - pad))
	hi = Vector2i(mini(res - 1, hi.x + pad), mini(res - 1, hi.y + pad))
	var key := ""
	match mode:
		"landvalue": key = "lv"
		"pollution": key = "poll"
		"fire", "police", "health", "edu", "park": key = mode
		"transit": key = "transit"
		"flood": key = "flood"
	if key == "":
		_overlay_tex.update(_overlay_img)
		return
	for z in range(lo.y, hi.y + 1):
		for x in range(lo.x, hi.x + 1):
			var v: float = sim.map_at(key, z * res + x) if (key != "transit" and key != "flood") else 0.0
			var col := Color(0, 0, 0, 0)
			if key == "flood":
				var wx := (float(x) + 0.5) * CitySimulation.MAP_CELL
				var wz := (float(z) + 0.5) * CitySimulation.MAP_CELL
				var gh := TerrainField.sample_height(wx, wz)
				var risk := TerrainField.WATER_LEVEL + 3.2 - gh
				var dr := minf(sim.map_at("drain", z * res + x), 1.0)
				if risk > 0.0 and gh > TerrainField.WATER_LEVEL:
					col = Color(0.15, 0.35, 0.95, clampf(risk / 3.2, 0.25, 0.85)).lerp(Color(0.25, 0.85, 0.50, 0.6), dr)
				elif dr > 0.05:
					col = Color(0.25, 0.85, 0.50, dr * 0.35)
			elif key == "transit":
				var mv := minf(sim.map_at("metro", z * res + x), 1.0)
				var bv := minf(sim.map_at("bus", z * res + x), 1.0)
				if mv > 0.02:
					col = Color(0.20, 0.80, 0.42, mv * 0.7)
				elif bv > 0.02:
					col = Color(0.35, 0.68, 1.0, bv * 0.55)
			elif key == "lv":
				var nearby := near.has(Vector2i(x, z)) or near.has(Vector2i(x + 1, z)) or near.has(Vector2i(x - 1, z)) or near.has(Vector2i(x, z + 1)) or near.has(Vector2i(x, z - 1))
				if nearby:
					col = _ramp(v / 80.0)
					col.a = 0.72
			elif key == "poll":
				col = Color(0.55, 0.36, 0.12)
				col.a = clampf(v, 0.0, 1.0) * 0.9
				var nb := minf(sim.map_at("nimby", z * res + x), 1.0)
				if nb > col.a:
					col = Color(0.60, 0.25, 0.70, nb * 0.6)
			else:
				col = SVC_COLORS[key]
				col.a = clampf(v, 0.0, 1.0) * 0.78
			if col.a > 0.0:
				_overlay_img.set_pixel(x, z, col)
	_overlay_tex.update(_overlay_img)

func refresh_infoview(sim: CitySimulation) -> void:
	if _info_mode == "none":
		return
	for b in sim.buildings:
		_apply_building_overlay(b)
	if _info_mode == "traffic":
		set_traffic_overlay(true, sim)

func _ensure_event_fx() -> void:
	if _event_fx != null:
		return
	_event_fx = Node3D.new()
	_event_fx.name = "CityEventBeacon"
	_event_fx.visible = false
	add_child(_event_fx)
	_event_mat = StandardMaterial3D.new()
	_event_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_event_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_event_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_event_mat.albedo_color = Color(1.0, 0.78, 0.25, 0.24)
	_event_beam = MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 12.0
	cm.bottom_radius = 4.2
	cm.height = 130.0
	cm.radial_segments = 20
	cm.cap_top = false
	cm.cap_bottom = false
	_event_beam.mesh = cm
	_event_beam.position = Vector3(0.0, 65.0, 0.0)
	_event_beam.material_override = _event_mat
	_event_beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_event_fx.add_child(_event_beam)
	_event_ring_mat = StandardMaterial3D.new()
	_event_ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_event_ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_event_ring_mat.albedo_color = Color(1.0, 0.86, 0.35, 0.72)
	_event_ring = MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 14.0
	tm.outer_radius = 17.5
	tm.rings = 24
	tm.ring_segments = 12
	_event_ring.mesh = tm
	_event_ring.position = Vector3(0.0, 12.0, 0.0)
	_event_ring.material_override = _event_ring_mat
	_event_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_event_fx.add_child(_event_ring)

func update_event_beacon(sim: CitySimulation) -> void:
	var ev: Dictionary = sim.state.get("active_event", {})
	if ev.is_empty() or map_mode:
		if _event_fx != null:
			_event_fx.visible = false
		return
	var bid: int = int(ev.get("bid", -1))
	var b := sim.get_building(bid)
	if b.is_empty():
		if _event_fx != null:
			_event_fx.visible = false
		return
	_ensure_event_fx()
	var pos: Vector3 = b["pos"]
	var bh: float = float(b.get("h", 18.0))
	_event_fx.position = Vector3(pos.x, pos.y + bh * 0.5 + 3.0, pos.z)
	var col: Color = ev.get("color", Color(1.0, 0.78, 0.25))
	_event_mat.albedo_color = Color(col.r, col.g, col.b, 0.28 if _night > 0.35 else 0.19)
	_event_ring_mat.albedo_color = Color(col.r, col.g, col.b, 0.82)
	_event_fx.visible = true

func refresh_icons(sim: CitySimulation) -> void:
	update_event_beacon(sim)
	var big := sim.buildings.size() > 800
	var focus := Vector2(stream_focus.x, stream_focus.z)
	var r2 := 1500.0 * 1500.0
	if big:
		# Drop icons that moved far from the camera before adding nearby ones
		for bid in _icons.keys():
			var sp: Node3D = _icons[bid]
			if not is_instance_valid(sp) or Vector2(sp.position.x - focus.x, sp.position.z - focus.y).length_squared() > r2:
				if is_instance_valid(sp):
					sp.queue_free()
				_icons.erase(bid)
		for b in sim.buildings_near(stream_focus, 1500.0):
			_update_icon(b)
		return
	for b in sim.buildings:
		_update_icon(b)

func set_map_mode(on: bool, sim: CitySimulation) -> void:
	map_mode = on
	set_transit_overlay(on or _info_mode == "transit")
	refresh_tiles(sim)
	if terrain_mat != null:
		terrain_mat.set_shader_parameter("map_mode", 1.0 if on else 0.0)
		terrain_mat.set_shader_parameter("tiles_tex", _tiles_tex)
		terrain_mat.set_shader_parameter("tile_size", CitySimulation.TILE)
	icons_root.visible = not on

func refresh_tiles(sim: CitySimulation) -> void:
	for tz in range(CitySimulation.TILES_N):
		for tx in range(CitySimulation.TILES_N):
			var t := Vector2i(tx, tz)
			var owned := sim.owned_tiles.has(t)
			var why := sim.can_buy_tile(t)
			var buyable := not owned and (why == "" or why.begins_with("자금"))
			_tiles_img.set_pixel(tx, tz, Color(1.0 if owned else 0.0, 1.0 if buyable else 0.0, 0.0, 1.0))
	_tiles_tex.update(_tiles_img)

func get_info_mode() -> String:
	return _info_mode

# ---------------------------------------------------------------------------
# Vehicles
# ---------------------------------------------------------------------------
func _veh_kind(v: Dictionary) -> String:
	if v.has("bus_line"):
		return "bus"
	if v.has("svc"):
		return "truck" if v["svc"] == "cargo" else str(v["svc"])
	if v["is_truck"]:
		return "truck"
	var h: int = int(v["id"]) % 23
	return "suv" if h < 8 else "sedan"

var _veh_vis: Dictionary = {}     # vehicle id -> [pos, dir, frame]
var _veh_last_us: int = 0
var _veh_frame: int = 0

func sync_vehicles(sim: CitySimulation) -> void:
	if gis_mode:
		return
	_update_signal_lamps(sim)
	refresh_lines_if_needed(sim)
	if _veh_mm.is_empty():
		return
	var now := Time.get_ticks_usec()
	var dt := clampf(float(now - _veh_last_us) / 1000000.0, 0.0, 0.1) if _veh_last_us > 0 else 0.0
	_veh_last_us = now
	_veh_frame += 1
	var kp := 1.0 - exp(-dt * 9.0)
	var kd := 1.0 - exp(-dt * 7.0)
	var counts := {}
	for k in VEH_KINDS:
		counts[k] = 0
	var nb: int = mini(sim.buses.size(), 60)
	var ns: int = mini(sim.fleet.units.size(), 160)
	nb = mini(nb, veh_cap / 4)
	ns = mini(ns, veh_cap * 2 / 3)
	var n: int = mini(sim.vehicles.size(), maxi(veh_cap - nb, 0)) + nb + ns
	for i in range(n):
		var v: Dictionary = sim.buses[i] if i < nb else (sim.fleet.units[i - nb] if i < nb + ns else sim.vehicles[i - nb - ns])
		var dir: Vector3 = v["dir"]
		if dir.length_squared() < 1e-4:
			dir = Vector3.FORWARD
		var tpos: Vector3 = v["pos"]
		# Exponential smoothing hides the lane/heading switch where a car moves onto the next segment;
		# teleports (respawn, rerouting far away) snap immediately
		var vid: int = v["id"]
		var vis: Array = _veh_vis.get(vid, [])
		if vis.is_empty() or (vis[0] as Vector3).distance_squared_to(tpos) > 400.0:
			vis = [tpos, dir.normalized(), _veh_frame]
		else:
			var sp: Vector3 = (vis[0] as Vector3).lerp(tpos, kp)
			var sd: Vector3 = (vis[1] as Vector3).lerp(dir.normalized(), kd)
			if sd.length_squared() < 1e-4:
				sd = dir.normalized()
			vis = [sp, sd.normalized(), _veh_frame]
		_veh_vis[vid] = vis
		dir = vis[1]
		var k := _veh_kind(v)
		var idx: int = counts[k]
		if idx >= MAX_VEHICLES:
			continue
		counts[k] = idx + 1
		var mm: MultiMesh = _veh_mm[k]
		var flat := Vector3(dir.x, 0.0, dir.z).normalized()
		var pitch := asin(clampf(dir.normalized().y, -0.25, 0.25))
		var basis := Basis(Vector3.UP, atan2(flat.x, flat.z)) * Basis(Vector3.RIGHT, -pitch)
		var pos: Vector3 = (vis[0] as Vector3) - Vector3(0, 0.35, 0)
		mm.set_instance_transform(idx, Transform3D(basis, pos))
		var col: Color = CAR_PALETTE[int(v["color_idx"]) % CAR_PALETTE.size()]
		if k == "bus":
			col = v.get("bus_color", Color(0.20, 0.42, 0.85))
		elif SVC_PAINT.has(k):
			col = SVC_PAINT[k]
		mm.set_instance_custom_data(idx, col)
	for k in VEH_KINDS:
		(_veh_mm[k] as MultiMesh).visible_instance_count = counts[k]
	if _veh_frame % 120 == 0:
		for vid in _veh_vis.keys():
			if _veh_frame - int(_veh_vis[vid][2]) > 30:
				_veh_vis.erase(vid)

# GL Compatibility drops vertex colours on MultiMeshes without per-instance colours, so give every instance white
static func _white_colors(mm: MultiMesh) -> void:
	for i in range(mm.instance_count):
		mm.set_instance_color(i, Color.WHITE)

func _init_vehicle_multimeshes() -> void:
	_veh_mat = ShaderMaterial.new()
	_veh_mat.shader = load("res://shaders/vehicle.gdshader")
	for k in VEH_KINDS:
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_custom_data = true
		mm.use_colors = true
		mm.mesh = DetailMeshes.vehicle(k)
		mm.instance_count = MAX_VEHICLES
		_white_colors(mm)
		mm.visible_instance_count = 0
		var mmi := MultiMeshInstance3D.new()
		mmi.name = "Vehicles_%s" % k
		mmi.multimesh = mm
		mmi.material_override = _veh_mat
		add_child(mmi)
		_veh_mm[k] = mm
	# Pedestrians
	_ped_mm = MultiMesh.new()
	_ped_mm.transform_format = MultiMesh.TRANSFORM_3D
	_ped_mm.use_custom_data = true
	_ped_mm.use_colors = true
	_ped_mm.mesh = DetailMeshes.person_detailed()
	_ped_mm.instance_count = MAX_PEDS
	_white_colors(_ped_mm)
	_ped_mm.visible_instance_count = 0
	var pmi := MultiMeshInstance3D.new()
	pmi.name = "Pedestrians"
	pmi.multimesh = _ped_mm
	var ped_mat := ShaderMaterial.new()
	ped_mat.shader = load("res://shaders/pedestrian.gdshader")
	pmi.material_override = ped_mat
	pmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(pmi)
	# Boats & wakes
	_boat_mm = MultiMesh.new()
	_boat_mm.transform_format = MultiMesh.TRANSFORM_3D
	_boat_mm.use_custom_data = true
	_boat_mm.use_colors = true
	_boat_mm.mesh = DetailMeshes.boat()
	_boat_mm.instance_count = BOAT_COUNT
	_white_colors(_boat_mm)
	var bmi := MultiMeshInstance3D.new()
	bmi.name = "Boats"
	bmi.multimesh = _boat_mm
	bmi.material_override = _veh_mat
	add_child(bmi)
	_wake_mm = MultiMesh.new()
	_wake_mm.transform_format = MultiMesh.TRANSFORM_3D
	_wake_mm.mesh = DetailMeshes.wake()
	_wake_mm.instance_count = BOAT_COUNT
	var wmi := MultiMeshInstance3D.new()
	wmi.name = "BoatWakes"
	wmi.multimesh = _wake_mm
	var wm := ShaderMaterial.new()
	wm.shader = load("res://shaders/wake.gdshader")
	wmi.material_override = wm
	wmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(wmi)
	var rng := RandomNumberGenerator.new()
	rng.seed = 77
	var boat_cols := [Color(0.95, 0.96, 0.97), Color(0.78, 0.16, 0.14), Color(0.12, 0.30, 0.58), Color(0.95, 0.80, 0.20)]
	for i in range(BOAT_COUNT if TerrainField.has_river() else 0):
		_boats.append({"z": TerrainField.WORLD_CENTER + rng.randf_range(-700.0, 4800.0), "dir": 1.0 if i % 2 == 0 else -1.0, "speed": rng.randf_range(5.0, 9.0), "col": boat_cols[i % boat_cols.size()]})

# ---------------------------------------------------------------------------
# Ambient life: pedestrians on sidewalks & boats on the river
# ---------------------------------------------------------------------------
func respawn_pedestrians(net: RoadNetwork) -> void:
	_peds.clear()
	if ped_cap <= 0:
		if _ped_mm != null:
			_ped_mm.visible_instance_count = 0
		return
	var segs: Array = []
	var total := 0.0
	for seg in net.segments.values():
		if RoadNetwork.ROAD_SPECS[seg["type"]]["sidewalks"] and seg["length"] > 20.0 and int(seg.get("elev", 0)) >= 0:
			segs.append(seg)
			total += seg["length"]
	if segs.is_empty():
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = net.segments.size() * 13 + 5
	var n := mini(ped_cap, int(total / 11.0))
	var shirts := [Color(0.85, 0.20, 0.18), Color(0.20, 0.42, 0.80), Color(0.95, 0.95, 0.95), Color(0.15, 0.15, 0.17),
		Color(0.95, 0.75, 0.15), Color(0.25, 0.60, 0.35), Color(0.60, 0.35, 0.65), Color(0.90, 0.55, 0.30), Color(0.55, 0.62, 0.70),
		Color(0.92, 0.88, 0.80), Color(0.30, 0.32, 0.38), Color(0.98, 0.62, 0.70)]
	var pants := [Color(0.12, 0.14, 0.22), Color(0.10, 0.10, 0.11), Color(0.30, 0.38, 0.55), Color(0.55, 0.50, 0.42), Color(0.20, 0.22, 0.25),
		Color(0.70, 0.68, 0.62)]
	for i in range(n):
		var pick := rng.randf() * total
		var seg: Dictionary = segs[0]
		for sg in segs:
			pick -= sg["length"]
			if pick <= 0.0:
				seg = sg
				break
		var t0 := rng.randf_range(0.08, 0.92)
		# a mix of adults, children (smaller, quicker steps), elderly (slower) and people standing still
		var kind := rng.randf()
		var age_g := "adult" if kind < 0.72 else ("child" if kind < 0.86 else "elderly")
		var sc := 1.0 if kind < 0.72 else (0.72 if kind < 0.86 else 0.95)
		var spd := rng.randf_range(1.0, 1.6) * (1.0 if kind < 0.72 else (1.1 if kind < 0.86 else 0.7))
		if rng.randf() < 0.1:
			spd = 0.0
		var shirt: Color = shirts[rng.randi_range(0, shirts.size() - 1)]
		var phase := rng.randf()
		var side_v := 1.0 if rng.randf() < 0.5 else -1.0
		var lat_v := rng.randf_range(0.25, 0.85)
		var c0 := net.sample_pos(seg, t0)
		var tan0 := net.sample_tangent(seg, t0)
		var r0 := Vector3(-tan0.z, 0.0, tan0.x).normalized()
		var sp0: Dictionary = RoadNetwork.ROAD_SPECS[seg["type"]]
		var wp0 := c0 + r0 * side_v * (float(sp0["asphalt_w"]) * 0.5 + float(sp0["sidewalk_w"]) * lat_v)
		if not seg["is_bridge"] and int(seg.get("elev", 0)) == 0:
			wp0.y = RoadNetwork.deck_y(seg, c0, r0)
		wp0.y += 0.32
		_peds.append({"id": i + 1, "age_group": age_g, "seg": seg["id"], "t": t0, "pos": c0, "wpos": wp0, "side": side_v,
			"dir": 1.0 if rng.randf() < 0.5 else -1.0, "speed": spd, "lat": lat_v, "scale": sc * rng.randf_range(0.94, 1.06),
			"col": Color(shirt.r, shirt.g, shirt.b, phase), "pants": pants[rng.randi_range(0, pants.size() - 1)], "ph": phase * TAU})

func update_ambient(dt: float, net: RoadNetwork, selected_ped_id: int = -1) -> void:
	if gis_mode:
		return
	_anim_t += dt
	if _rails != null:
		_rails.update(dt)
	var cam := get_viewport().get_camera_3d()
	var cam_h := 9999.0
	if cam != null:
		cam_h = cam.global_position.y - TerrainField.sample_height(cam.global_position.x, cam.global_position.z)
	# Pedestrians only matter up close (unless a specific citizen is currently inspected/followed)
	if (cam_h > 520.0 and selected_ped_id <= 0) or _peds.is_empty():
		_ped_mm.visible_instance_count = 0
	else:
		var count := 0
		var cp: Vector3 = cam.global_position if cam != null else Vector3.ZERO
		var cull_r := clampf(cam_h * 1.3 + 160.0, 240.0, 760.0)
		var cull_r2 := cull_r * cull_r
		for p in _peds:
			var is_sel := selected_ped_id > 0 and int(p.get("id", -1)) == selected_ped_id
			var lp: Vector3 = p["pos"]
			if not is_sel and Vector2(lp.x - cp.x, lp.z - cp.z).length_squared() > cull_r2:
				continue
			if not net.segments.has(p["seg"]):
				continue
			var seg: Dictionary = net.segments[p["seg"]]
			var spec: Dictionary = RoadNetwork.ROAD_SPECS[seg["type"]]
			var t: float = p["t"] + p["dir"] * p["speed"] * dt / maxf(10.0, seg["length"])
			if t > 0.94 or t < 0.06:
				p["dir"] = -p["dir"]
				t = clampf(t, 0.06, 0.94)
			p["t"] = t
			var c := net.sample_pos(seg, t)
			var tan_v := net.sample_tangent(seg, t)
			var r := Vector3(-tan_v.z, 0.0, tan_v.x).normalized()
			var off: float = spec["asphalt_w"] * 0.5 + spec["sidewalk_w"] * float(p["lat"])
			var pos: Vector3 = c + r * float(p["side"]) * off
			p["pos"] = c
			if not seg["is_bridge"] and int(seg.get("elev", 0)) == 0:
				pos.y = RoadNetwork.deck_y(seg, c, r)
			pos.y += 0.32
			var fwd: Vector3 = tan_v * float(p["dir"])
			var sc: float = float(p.get("scale", 1.0))
			p["wpos"] = pos
			_ped_mm.set_instance_transform(count, Transform3D(Basis(Vector3.UP, atan2(fwd.x, fwd.z)).scaled(Vector3(sc, sc, sc)), pos))
			_ped_mm.set_instance_custom_data(count, p["col"])
			var pc: Color = p.get("pants", Color(0.15, 0.15, 0.2))
			_ped_mm.set_instance_color(count, Color(pc.r, pc.g, pc.b, 1.0 if float(p["speed"]) > 0.0 else 0.0))
			count += 1
			if count >= MAX_PEDS:
				break
		_ped_mm.visible_instance_count = count
	# Boats cruise the river and turn around at its ends
	for i in range(_boats.size()):
		var b: Dictionary = _boats[i]
		var z: float = b["z"] + b["dir"] * b["speed"] * dt
		var zmin := TerrainField.WORLD_CENTER - 800.0
		var zmax := TerrainField.WORLD_CENTER + 5200.0
		if z > zmax or z < zmin:
			b["dir"] = -b["dir"]
			z = clampf(z, zmin, zmax)
		b["z"] = z
		var lane: float = 14.0 * b["dir"]
		var x := TerrainField.river_center_x(z) + lane
		var x2 := TerrainField.river_center_x(z + b["dir"] * 6.0) + lane
		var fwd := Vector3(x2 - x, 0.0, b["dir"] * 6.0).normalized()
		var roll := sin(_anim_t * 1.3 + float(i)) * 0.03
		var basis := Basis(Vector3.UP, atan2(fwd.x, fwd.z)) * Basis(Vector3.FORWARD, roll)
		var bp := Vector3(x, TerrainField.WATER_LEVEL - 0.35, z)
		_boat_mm.set_instance_transform(i, Transform3D(basis, bp))
		_boat_mm.set_instance_custom_data(i, b["col"])
		_wake_mm.set_instance_transform(i, Transform3D(Basis(Vector3.UP, atan2(fwd.x, fwd.z)), bp + Vector3(0, 0.42, 0)))

# ---------------------------------------------------------------------------
# Forest
# ---------------------------------------------------------------------------
const POPLAR_PALETTE := [Color(0.30, 0.46, 0.16), Color(0.36, 0.50, 0.18), Color(0.26, 0.42, 0.14), Color(0.42, 0.50, 0.20)]
const BUSH_PALETTE := [Color(0.16, 0.32, 0.11), Color(0.20, 0.36, 0.12), Color(0.24, 0.38, 0.13), Color(0.30, 0.40, 0.14)]
const ROCK_PALETTE := [Color(0.48, 0.47, 0.45), Color(0.40, 0.40, 0.41), Color(0.55, 0.52, 0.48), Color(0.36, 0.35, 0.34)]

func _forest_spot_ok(sim: CitySimulation, bbk: Dictionary, p: Vector3, clear_r: float) -> bool:
	if not sim.zones.query_radius(p, 6.0 + clear_r).is_empty():
		return false
	if not sim.roads.nearest_on_segments(p, 14.0 + clear_r).is_empty():
		return false
	var bk := Vector2i(int(p.x / 64.0), int(p.z / 64.0))
	for dz in [-1, 0, 1]:
		for dx in [-1, 0, 1]:
			for b in bbk.get(bk + Vector2i(dx, dz), []):
				if Vector2(b["pos"].x - p.x, b["pos"].z - p.z).length() < Vector2(b["w"], b["d"]).length() * 0.5 + 2.0 + clear_r:
					return false
	return true

func _build_valley_forest(sim: CitySimulation) -> void:
	_tree_layers.clear()
	_tree_groups.clear()
	_tree_buckets.clear()
	var rng := RandomNumberGenerator.new()
	rng.seed = 9091
	var bbk: Dictionary = {}
	for b in sim.buildings:
		var k := Vector2i(int(b["pos"].x / 64.0), int(b["pos"].z / 64.0))
		if not bbk.has(k): bbk[k] = []
		bbk[k].append(b)

	var chunk := 1024.0
	var groups: Dictionary = {}
	var add := func(species: String, xf: Transform3D, col: Color) -> void:
		var key := "%s:%d:%d" % [species, int(xf.origin.x / chunk), int(xf.origin.z / chunk)]
		if not groups.has(key):
			var org := Vector3((floor(xf.origin.x / chunk) + 0.5) * chunk, 0.0, (floor(xf.origin.z / chunk) + 0.5) * chunk)
			groups[key] = {"species": species, "xfs": [] as Array[Transform3D], "cols": [] as Array[Color], "origin": org}
		groups[key]["xfs"].append(xf)
		groups[key]["cols"].append(col)

	# Korean countryside: rice paddies, greenhouse rows, riverside bike paths, hilltop pavilions
	var farm := {} if forest_scale <= 0.15 else _place_korean_landscape(sim, bbk, rng, add)

	# Real-city maps: the mountains are densely wooded (pine and oak), like Korea's forested hills
	var fs := clampf(forest_scale, 0.0, 1.0)
	var lite_forest := fs <= 0.25
	if TerrainField.map_id != "default" and fs > 0.0:
		var mp := 0
		var ma := 0
		var mp_max := int(26000.0 * fs)
		var ma_max := int(120000.0 * maxf(fs, 0.12))
		while mp < mp_max and ma < ma_max:
			ma += 1
			var x := rng.randf_range(160.0, TerrainField.WORLD_SIZE - 160.0)
			var z := rng.randf_range(160.0, TerrainField.WORLD_SIZE - 160.0)
			var y := TerrainField.sample_height(x, z)
			if y < 56.0 + rng.randf() * 18.0 or y > 620.0:
				continue
			var p := Vector3(x, y, z)
			if not _forest_spot_ok(sim, bbk, p, 2.0):
				continue
			var sc := rng.randf_range(0.9, 1.7)
			var xf := Transform3D(Basis(Vector3.UP, rng.randf_range(0.0, TAU)).scaled(Vector3(sc, sc * rng.randf_range(0.9, 1.2), sc)), Vector3(x, y - 0.35, z))
			if rng.randf() < (0.7 if y > 140.0 else 0.45):
				add.call("pine", xf, PINE_PALETTE[rng.randi() % PINE_PALETTE.size()])
			else:
				add.call("oak", xf, OAK_PALETTE[rng.randi() % OAK_PALETTE.size()])
			mp += 1

	# Trees: groves of conifers, broadleaf oaks and columnar poplars
	var placed := 0
	var attempts := 0
	var v_max := int(38000.0 * fs)
	var a_max := int(110000.0 * maxf(fs, 0.12))
	while placed < v_max and attempts < a_max:
		attempts += 1
		var x := rng.randf_range(120.0, TerrainField.WORLD_SIZE - 120.0)
		var z := rng.randf_range(120.0, TerrainField.WORLD_SIZE - 120.0)
		if farm.has(Vector2i(int(x / 32.0), int(z / 32.0))):
			continue
		var y := TerrainField.sample_height(x, z)
		if y < TerrainField.WATER_LEVEL + 1.4 or y > 540.0:
			continue
		var grove_n := sin(x * 0.0042) * cos(z * 0.0045) + sin((x + z) * 0.008) * 0.5 + sin(x * 0.019 + z * 0.013) * 0.3
		if grove_n < -0.15 and y < 40.0:
			continue
		var dcen := Vector2(x - TerrainField.WORLD_CENTER, z - TerrainField.WORLD_CENTER).length()
		if dcen < 560.0 and grove_n < -0.05:
			continue
		var p := Vector3(x, y, z)
		if not _forest_spot_ok(sim, bbk, p, 2.0):
			continue
		var sc := rng.randf_range(0.85, 1.75)
		var b_xf := Basis(Vector3.UP, rng.randf_range(0.0, TAU)) * Basis(Vector3.RIGHT, rng.randf_range(-0.04, 0.04))
		var xf := Transform3D(b_xf.scaled(Vector3(sc, sc * rng.randf_range(0.9, 1.18), sc)), Vector3(x, y - 0.35, z))
		var r := rng.randf()
		if y > 90.0 or r < 0.5:
			add.call("pine", xf, PINE_PALETTE[rng.randi() % PINE_PALETTE.size()])
		elif r < 0.84:
			add.call("oak", xf, OAK_PALETTE[rng.randi() % OAK_PALETTE.size()])
		else:
			add.call("poplar", xf, POPLAR_PALETTE[rng.randi() % POPLAR_PALETTE.size()])
		placed += 1
		# understory shrubs around grove trees
		if not lite_forest and rng.randf() < 0.55:
			for _k in range(rng.randi_range(1, 3)):
				var bp := p + Vector3(rng.randf_range(-6.0, 6.0), 0.0, rng.randf_range(-6.0, 6.0))
				bp.y = TerrainField.sample_height(bp.x, bp.z)
				if bp.y > TerrainField.WATER_LEVEL + 1.0 and _forest_spot_ok(sim, bbk, bp, 0.5):
					var bs := rng.randf_range(0.6, 1.4)
					add.call("bush", Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(bs, bs * rng.randf_range(0.7, 1.0), bs)), bp), BUSH_PALETTE[rng.randi() % BUSH_PALETTE.size()])

	# Scattered meadow shrubs and hedgerow clumps
	for _i in range(0 if lite_forest else int(16000.0 * fs)):
		var x := rng.randf_range(200.0, TerrainField.WORLD_SIZE - 200.0)
		var z := rng.randf_range(200.0, TerrainField.WORLD_SIZE - 200.0)
		var y := TerrainField.sample_height(x, z)
		if y < TerrainField.WATER_LEVEL + 1.0 or y > 300.0:
			continue
		var p := Vector3(x, y, z)
		if not _forest_spot_ok(sim, bbk, p, 0.5):
			continue
		var bs := rng.randf_range(0.6, 1.6)
		add.call("bush", Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(bs, bs * rng.randf_range(0.65, 1.0), bs)), p), BUSH_PALETTE[rng.randi() % BUSH_PALETTE.size()])

	# Boulders on slopes, mountainsides and river banks
	var rocks := 0
	var ra := 0
	while not lite_forest and rocks < int(6500.0 * fs) and ra < int(60000.0 * fs):
		ra += 1
		var x := rng.randf_range(160.0, TerrainField.WORLD_SIZE - 160.0)
		var z := rng.randf_range(160.0, TerrainField.WORLD_SIZE - 160.0)
		var y := TerrainField.sample_height(x, z)
		var nrm := TerrainField.sample_normal(x, z)
		var shore := y > TerrainField.WATER_LEVEL - 0.5 and y < TerrainField.WATER_LEVEL + 2.5
		if not (nrm.y < 0.93 or y > 200.0 or shore):
			continue
		var p := Vector3(x, y, z)
		if not _forest_spot_ok(sim, bbk, p, 1.0):
			continue
		var rs := rng.randf_range(0.5, 2.6) * (1.8 if y > 200.0 else 1.0)
		var rb := Basis(Vector3.UP, rng.randf() * TAU) * Basis(Vector3.RIGHT, rng.randf_range(-0.3, 0.3))
		add.call("rock", Transform3D(rb.scaled(Vector3(rs * rng.randf_range(0.8, 1.4), rs * rng.randf_range(0.5, 0.9), rs)), p - Vector3(0, rs * 0.15, 0)), ROCK_PALETTE[rng.randi() % ROCK_PALETTE.size()])
		rocks += 1

	var trunk_p := B.make_cyl(0.30, 0.55, 4.6)
	var trunk_o := B.make_cyl(0.36, 0.62, 5.0)
	var trunk_pop := B.make_cyl(0.22, 0.38, 4.0)
	var cone1 := B.make_cone(3.9, 8.2 if lite_forest else 5.8); cone1.radial_segments = 5 if lite_forest else 9
	var cone2 := B.make_cone(3.0, 5.0); cone2.radial_segments = 9
	var cone3 := B.make_cone(2.0, 4.4); cone3.radial_segments = 8
	var sp_main := SphereMesh.new(); sp_main.radius = 3.6; sp_main.height = 6.0 if lite_forest else 5.6; sp_main.radial_segments = 6 if lite_forest else 12; sp_main.rings = 4 if lite_forest else 7
	var sp_sub := SphereMesh.new(); sp_sub.radius = 2.5; sp_sub.height = 4.0; sp_sub.radial_segments = 10; sp_sub.rings = 6
	var sp_pop := SphereMesh.new(); sp_pop.radius = 1.9; sp_pop.height = 8.5; sp_pop.radial_segments = 6 if lite_forest else 9; sp_pop.rings = 4 if lite_forest else 7
	var sp_bush := SphereMesh.new(); sp_bush.radius = 1.3; sp_bush.height = 1.9; sp_bush.radial_segments = 8; sp_bush.rings = 5
	var rock_mesh := DetailMeshes.rock()
	var rock_mat := B.std_mat(Color(1, 1, 1), 0.92, 0.0)
	rock_mat.vertex_color_use_as_albedo = true
	var land_mat := B.std_mat(Color(1, 1, 1), 0.9, 0.0)
	land_mat.vertex_color_use_as_albedo = true
	land_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var paddy_mesh := DetailMeshes.paddy()
	var vinyl_mesh := DetailMeshes.vinyl_house()
	var jeongja_mesh := DetailMeshes.jeongja()
	var path_mesh := BoxMesh.new()
	path_mesh.size = Vector3(1, 1, 1)

	for key in groups.keys():
		var g: Dictionary = groups[key]
		var gi := _tree_groups.size()
		var alive := PackedByteArray(); alive.resize(g["xfs"].size()); alive.fill(1)
		_tree_groups.append({"xfs": g["xfs"], "alive": alive})
		for i in range(g["xfs"].size()):
			var o: Vector3 = g["xfs"][i].origin
			var bk := Vector2i(int(floor(o.x / TREE_BUCKET)), int(floor(o.z / TREE_BUCKET)))
			if not _tree_buckets.has(bk): _tree_buckets[bk] = []
			_tree_buckets[bk].append(Vector2i(gi, i))
		match g["species"]:
			"pine":
				_add_tree_layer(gi, trunk_p, B.mat_trunk, g, Vector3(0, 2.3, 0), 0.0, false)
				_add_tree_layer(gi, cone1, B.mat_pine, g, Vector3(0, 6.4 if lite_forest else 5.2, 0), 0.0, true)
				if not lite_forest:
					_add_tree_layer(gi, cone2, B.mat_pine, g, Vector3(0.12, 8.2, -0.1), 0.7, true)
					_add_tree_layer(gi, cone3, B.mat_pine, g, Vector3(-0.1, 10.9, 0.1), 1.4, true)
			"oak":
				_add_tree_layer(gi, trunk_o, B.mat_trunk, g, Vector3(0, 2.5, 0), 0.0, false)
				_add_tree_layer(gi, sp_main, B.mat_oak, g, Vector3(0, 7.0, 0), 0.0, true)
				if not lite_forest:
					_add_tree_layer(gi, sp_sub, B.mat_oak, g, Vector3(1.9, 6.1, 1.1), 0.0, true)
					_add_tree_layer(gi, sp_sub, B.mat_oak, g, Vector3(-1.7, 6.4, -1.2), 0.0, true)
			"poplar":
				_add_tree_layer(gi, trunk_pop, B.mat_trunk, g, Vector3(0, 2.0, 0), 0.0, false)
				_add_tree_layer(gi, sp_pop, B.mat_oak, g, Vector3(0, 7.6, 0), 0.0, true)
			"bush":
				_add_tree_layer(gi, sp_bush, B.mat_oak, g, Vector3(0, 0.55, 0), 0.0, true)
			"rock":
				_add_tree_layer(gi, rock_mesh, rock_mat, g, Vector3.ZERO, 0.0, true)
			"paddy":
				_add_tree_layer(gi, paddy_mesh, land_mat, g, Vector3.ZERO, 0.0, true)
			"vinyl":
				_add_tree_layer(gi, vinyl_mesh, land_mat, g, Vector3.ZERO, 0.0, true)
			"jeongja":
				_add_tree_layer(gi, jeongja_mesh, land_mat, g, Vector3.ZERO, 0.0, true)
			"bikepath":
				_add_tree_layer(gi, path_mesh, land_mat, g, Vector3.ZERO, 0.0, true)

const PADDY_COLS := [Color(0.24, 0.42, 0.10), Color(0.30, 0.47, 0.12), Color(0.20, 0.36, 0.09), Color(0.36, 0.48, 0.16), Color(0.22, 0.34, 0.26)]

# Places the countryside decoration through the same instancing as trees, so roads and buildings clear it.
# Returns the 32 m cells taken by fields (trees skip them).
# Bike / walking paths along polylines given in map-local coordinates (x east, y north), set a little off the water
func _paths_along(sim: CitySimulation, bbk: Dictionary, add: Callable, polys: Array) -> void:
	for poly in polys:
		var pts: Array = []
		for i in range(poly.size() - 1):
			var a := Vector2(TerrainField.WORLD_CENTER + float(poly[i][0]), TerrainField.WORLD_CENTER - float(poly[i][1]))
			var b := Vector2(TerrainField.WORLD_CENTER + float(poly[i + 1][0]), TerrainField.WORLD_CENTER - float(poly[i + 1][1]))
			var n := maxi(1, int(a.distance_to(b) / 10.0))
			var side := Vector2(-(b - a).y, (b - a).x).normalized()
			for k in range(n):
				var q := a.lerp(b, float(k) / float(n)) + side * 24.0
				pts.append(q)
		var prev := Vector3.INF
		for q2 in pts:
			var q: Vector2 = q2
			var hy := TerrainField.sample_height(q.x, q.y)
			var p := Vector3(q.x, hy + 0.08, q.y)
			if hy < TerrainField.WATER_LEVEL + 0.3 or sim.roads.distance_to_roads(p, 10.0) < 10.0 or not _forest_spot_ok(sim, bbk, p, 2.0):
				prev = Vector3.INF
				continue
			if prev != Vector3.INF:
				var fwd := p - prev
				var ln := fwd.length()
				if ln > 0.5 and ln < 30.0:
					fwd = fwd / ln
					var rgt := Vector3.UP.cross(fwd).normalized()
					add.call("bikepath", Transform3D(Basis(rgt * 3.0, fwd.cross(rgt) * 0.3, fwd * (ln + 0.6)), (p + prev) * 0.5), Color(0.50, 0.20, 0.16))
			prev = p

var landscape_spots: Dictionary = {}   # first farm / pavilion / bike path position (screenshots, camera jumps)

func _place_korean_landscape(sim: CitySimulation, bbk: Dictionary, rng: RandomNumberGenerator, add: Callable) -> Dictionary:
	var farm: Dictionary = {}
	landscape_spots.clear()
	var cxw := TerrainField.WORLD_CENTER
	var czw := TerrainField.WORLD_CENTER
	# 논: clusters of paddies on flat lowland around the river valley, outside the downtown
	var clusters := 0
	var tries := 0
	while clusters < 70 and tries < 4000:
		tries += 1
		var x := rng.randf_range(600.0, TerrainField.WORLD_SIZE - 600.0)
		var z := rng.randf_range(600.0, TerrainField.WORLD_SIZE - 600.0)
		var dc := Vector2(x - cxw, z - czw).length()
		if dc < 1100.0 or dc > 6500.0:
			continue
		var y := TerrainField.sample_height(x, z)
		if y < TerrainField.WATER_LEVEL + 1.2 or y > TerrainField.WATER_LEVEL + 30.0 or TerrainField.sample_normal(x, z).y < 0.992:
			continue
		clusters += 1
		var yaw := rng.randf_range(0.0, PI)
		var fx := Vector3(cos(yaw), 0, -sin(yaw))
		var fz := Vector3(sin(yaw), 0, cos(yaw))
		var nx := rng.randi_range(3, 7)
		var nz := rng.randi_range(3, 6)
		var fw := rng.randf_range(24.0, 32.0)
		var fd := rng.randf_range(14.0, 20.0)
		var tint: Color = PADDY_COLS[rng.randi() % PADDY_COLS.size()]
		for ix in range(nx):
			for iz in range(nz):
				var p := Vector3(x, 0, z) + fx * (float(ix) - nx * 0.5) * fw + fz * (float(iz) - nz * 0.5) * fd
				var py := TerrainField.sample_height(p.x, p.z)
				if py < TerrainField.WATER_LEVEL + 0.8 or TerrainField.sample_normal(p.x, p.z).y < 0.985:
					continue
				# sit on the highest corner so the slope never cuts through the field
				var top := py
				for cc in [Vector2(-0.5, -0.5), Vector2(0.5, -0.5), Vector2(0.5, 0.5), Vector2(-0.5, 0.5)]:
					var qc: Vector3 = p + fx * (cc.x * fw) + fz * (cc.y * fd)
					top = maxf(top, TerrainField.sample_height(qc.x, qc.z))
				if top - py > 1.2:
					continue
				p.y = top + 0.04
				if not _forest_spot_ok(sim, bbk, p, fw * 0.5):
					continue
				var col: Color = tint.lerp(PADDY_COLS[rng.randi() % PADDY_COLS.size()], 0.35)
				add.call("paddy", Transform3D(Basis(fx * fw, Vector3.UP * 1.6, fz * fd), p), col)
				if not landscape_spots.has("farm") and nx * nz >= 16:
					landscape_spots["farm"] = p
				for oz in [-0.5, 0.0, 0.5]:
					for ox in [-0.5, 0.0, 0.5]:
						var q: Vector3 = p + fx * (ox * fw) + fz * (oz * fd)
						farm[Vector2i(int(q.x / 32.0), int(q.z / 32.0))] = true
		# 비닐하우스 rows next to some clusters
		if rng.randf() < 0.45:
			var gp := Vector3(x, 0, z) + fz * (float(nz) * 0.5 + 0.6) * fd + fz * 18.0
			for k in range(rng.randi_range(4, 9)):
				var q := gp + fx * (float(k) - 4.0) * 8.5
				var qy := TerrainField.sample_height(q.x, q.z)
				if qy < TerrainField.WATER_LEVEL + 0.8 or TerrainField.sample_normal(q.x, q.z).y < 0.98:
					continue
				q.y = qy
				if not _forest_spot_ok(sim, bbk, q, 22.0):
					continue
				add.call("vinyl", Transform3D(Basis(fx * 3.2, Vector3.UP * 3.0, fz * 34.0), q), Color(1, 1, 1))
				farm[Vector2i(int(q.x / 32.0), int(q.z / 32.0))] = true
	# 둔치 자전거길: red-surfaced bike path along both river banks through and beyond the city.
	# Real-city maps have paths along their streams and around their lakes instead.
	if RealCities.is_real():
		_paths_along(sim, bbk, add, RealCities.paths())
	for side in ([-1.0, 1.0] if TerrainField.has_river() else []):
		# bank offsets from the river centre, smoothed so the path runs in long gentle curves
		var zs: Array = []
		var offs: Array = []
		var zz := czw - 4200.0
		while zz < czw + 4200.0:
			var rcx := TerrainField.river_center_x(zz)
			var bx := rcx
			var steps := 0
			while TerrainField.is_water(bx, zz) and steps < 120:
				bx += side * 2.0
				steps += 1
			zs.append(zz)
			offs.append(bx - rcx if steps < 120 else NAN)
			zz += 10.0
		var run: Array = []
		var runs: Array = []
		for i in range(zs.size()):
			var acc := 0.0
			var cnt := 0
			for k in range(maxi(0, i - 14), mini(zs.size(), i + 15)):
				if not is_nan(float(offs[k])):
					acc += float(offs[k])
					cnt += 1
			if cnt == 0:
				runs.append(run)
				run = []
				continue
			var off: float = acc / float(cnt) + side * 18.0
			var z0: float = zs[i]
			var x0: float = TerrainField.river_center_x(z0) + off
			var hy := maxf(TerrainField.sample_height(x0, z0), maxf(TerrainField.sample_height(x0 - 2.0, z0), TerrainField.sample_height(x0 + 2.0, z0)))
			var p := Vector3(x0, hy + 0.08, z0)
			if p.y < TerrainField.WATER_LEVEL + 0.3 or TerrainField.is_water(x0, z0) or sim.roads.distance_to_roads(p, 12.0) < 12.0 or not _forest_spot_ok(sim, bbk, p, 2.0):
				runs.append(run)
				run = []
				continue
			run.append(p)
		runs.append(run)
		# only continuous stretches (≥ 120 m) become path, so no stray fragments
		for rn in runs:
			if (rn as Array).size() < 13:
				continue
			var prev := Vector3.INF
			for p in rn:
				if prev == Vector3.INF:
					prev = p
					continue
				var z0: float = p.z
				var fwd: Vector3 = p - prev
				var ln := fwd.length()
				fwd = fwd / maxf(ln, 0.01)
				var rgt := Vector3.UP.cross(fwd).normalized()
				var upv := fwd.cross(rgt)
				if not landscape_spots.has("path") and absf(z0 - czw) < 400.0:
					landscape_spots["path"] = p
				add.call("bikepath", Transform3D(Basis(rgt * 3.4, upv * 0.3, fwd * (ln + 0.6)), (p + prev) * 0.5), Color(0.50, 0.20, 0.16))
				prev = p
	# 정자: a pavilion on hilltops overlooking the city
	var pav := 0
	tries = 0
	while pav < 16 and tries < 6000:
		tries += 1
		var x := rng.randf_range(cxw - 5000.0, cxw + 5000.0)
		var z := rng.randf_range(czw - 5000.0, czw + 5000.0)
		var y := TerrainField.sample_height(x, z)
		if y < 60.0 or y > 380.0:
			continue
		var peak := true
		for k in range(8):
			var a := TAU * float(k) / 8.0
			if TerrainField.sample_height(x + cos(a) * 40.0, z + sin(a) * 40.0) > y - 1.0:
				peak = false
				break
		if not peak:
			continue
		var p := Vector3(x, y - 0.2, z)
		add.call("jeongja", Transform3D(Basis(Vector3.UP, rng.randf() * TAU), p), Color(1, 1, 1))
		if not landscape_spots.has("pavilion") or Vector2(x - cxw, z - czw).length() < Vector2(landscape_spots["pavilion"].x - cxw, landscape_spots["pavilion"].z - czw).length():
			landscape_spots["pavilion"] = p
		pav += 1
	return farm

func _add_tree_layer(gi: int, mesh: Mesh, mat: Material, g: Dictionary, local_off: Vector3, twist_y: float, colored: bool) -> void:
	var xfs: Array = g["xfs"]
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = colored
	mm.mesh = mesh
	mm.instance_count = xfs.size()
	var twist_b := Basis(Vector3.UP, twist_y)
	var org: Vector3 = g["origin"]
	for i in range(xfs.size()):
		var xf: Transform3D = xfs[i]
		xf.origin += xf.basis * local_off - org
		if absf(twist_y) > 0.01:
			xf.basis = xf.basis * twist_b
		mm.set_instance_transform(i, xf)
		if colored:
			mm.set_instance_color(i, g["cols"][i])
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.material_override = mat
	mmi.position = org
	# Engine HLOD: chunks fade out with distance (the terrain shader paints far forests as canopy colour)
	var small: bool = mesh is ArrayMesh or (mesh is SphereMesh and (mesh as SphereMesh).radius < 1.5)
	mmi.visibility_range_end = minf(2600.0, forest_vis_range * 0.65) if small else forest_vis_range
	mmi.visibility_range_end_margin = 200.0
	mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED
	if small or forest_scale <= 0.25 or not shadow_proxies:
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	forest_root.add_child(mmi)
	_tree_layers.append({"mm": mm, "group": gi})

func _clear_trees_circle(pos: Vector3, r: float) -> void:
	if _tree_groups.is_empty():
		return
	var b0 := Vector2i(int(floor((pos.x - r) / TREE_BUCKET)), int(floor((pos.z - r) / TREE_BUCKET)))
	var b1 := Vector2i(int(floor((pos.x + r) / TREE_BUCKET)), int(floor((pos.z + r) / TREE_BUCKET)))
	var dead: Array = []
	for bx in range(b0.x, b1.x + 1):
		for bz in range(b0.y, b1.y + 1):
			var k := Vector2i(bx, bz)
			if not _tree_buckets.has(k):
				continue
			for gi_i in _tree_buckets[k]:
				var g: Dictionary = _tree_groups[gi_i.x]
				if g["alive"][gi_i.y] == 0:
					continue
				var o: Vector3 = g["xfs"][gi_i.y].origin
				if Vector2(o.x - pos.x, o.z - pos.z).length() < r + 2.5:
					g["alive"][gi_i.y] = 0
					dead.append(gi_i)
	if dead.is_empty():
		return
	var zero := Transform3D(Basis().scaled(Vector3(0.0001, 0.0001, 0.0001)), Vector3(0, -500, 0))
	for layer in _tree_layers:
		var mm: MultiMesh = layer["mm"]
		for gi_i in dead:
			if gi_i.x == layer["group"]:
				mm.set_instance_transform(gi_i.y, zero)

func clear_wild_trees(pos: Vector3, radius: float) -> void:
	_clear_trees_circle(pos, radius)

# Player-placed landscaping: batched MultiMesh trees (pine / broadleaf / cherry) + batched waterfront quays
func rebuild_landscape(sim: CitySimulation) -> void:
	if landscape_root == null:
		return
	_clear_children(landscape_root)
	# 1) Planted trees (batched MultiMesh per species)
	if not sim.planted_trees.is_empty():
		var troot := Node3D.new()
		troot.name = "PlantedTreesRoot"
		landscape_root.add_child(troot)
		var all_trunks: Array = []
		var pines: Array = []
		var broads: Array = []
		var cherries: Array = []
		for tr in sim.planted_trees:
			var p: Vector3 = tr["pos"]
			var sc: float = float(tr.get("scale", 1.0))
			var yaw: float = float(tr.get("yaw", 0.0))
			var kind: int = int(tr.get("kind", 0))
			var b := Basis(Vector3.UP, yaw).scaled(Vector3.ONE * sc)
			all_trunks.append(Transform3D(b, p + Vector3(0.0, 2.2 * sc, 0.0)))
			if kind == 0:
				pines.append([p, sc, yaw])
			elif kind == 2:
				cherries.append([p, sc, yaw])
			else:
				broads.append([p, sc, yaw])
		# Shared trunks MultiMesh
		var tr_mesh := CylinderMesh.new()
		tr_mesh.top_radius = 0.24; tr_mesh.bottom_radius = 0.42; tr_mesh.height = 4.6; tr_mesh.radial_segments = 6
		_add_landscape_mm(troot, "PlantedTrunks", tr_mesh, B.mat_trunk, all_trunks, [], false)
		# Kind 0: Pines (two-tier cones with PINE_PALETTE)
		if not pines.is_empty():
			var xfs1: Array = []
			var xfs2: Array = []
			var cols: Array = []
			for i in range(pines.size()):
				var p: Vector3 = pines[i][0]; var sc: float = pines[i][1]; var yaw: float = pines[i][2]
				var b := Basis(Vector3.UP, yaw).scaled(Vector3.ONE * sc)
				xfs1.append(Transform3D(b, p + Vector3(0.0, 5.4 * sc, 0.0)))
				xfs2.append(Transform3D(b, p + Vector3(0.0, 8.6 * sc, 0.0)))
				cols.append(PINE_PALETTE[i % PINE_PALETTE.size()])
			var c1 := CylinderMesh.new(); c1.top_radius = 0.15; c1.bottom_radius = 3.2; c1.height = 6.2; c1.radial_segments = 7
			var c2 := CylinderMesh.new(); c2.top_radius = 0.08; c2.bottom_radius = 2.2; c2.height = 4.8; c2.radial_segments = 7
			_add_landscape_mm(troot, "PlantedPinesLow", c1, B.mat_pine, xfs1, cols, true)
			_add_landscape_mm(troot, "PlantedPinesTop", c2, B.mat_pine, xfs2, cols, true)
		# Kind 1: Broadleaf (lush rounded crowns with OAK_PALETTE)
		if not broads.is_empty():
			var xfs: Array = []
			var cols: Array = []
			for i in range(broads.size()):
				var p: Vector3 = broads[i][0]; var sc: float = broads[i][1]; var yaw: float = broads[i][2]
				var b := Basis(Vector3.UP, yaw).scaled(Vector3(1.08, 0.86, 1.04) * sc)
				xfs.append(Transform3D(b, p + Vector3(0.0, 5.6 * sc, 0.0)))
				cols.append(OAK_PALETTE[i % OAK_PALETTE.size()])
			var sph := SphereMesh.new(); sph.radius = 3.3; sph.height = 5.6; sph.radial_segments = 9; sph.rings = 5
			_add_landscape_mm(troot, "PlantedBroads", sph, B.mat_oak, xfs, cols, true)
		# Kind 2: Cherry blossom (soft pink crowns with CHERRY_PALETTE)
		if not cherries.is_empty():
			var xfs: Array = []
			var cols: Array = []
			for i in range(cherries.size()):
				var p: Vector3 = cherries[i][0]; var sc: float = cherries[i][1]; var yaw: float = cherries[i][2]
				var b := Basis(Vector3.UP, yaw).scaled(Vector3(1.16, 0.78, 1.12) * sc)
				xfs.append(Transform3D(b, p + Vector3(0.0, 5.3 * sc, 0.0)))
				cols.append(CHERRY_PALETTE[i % CHERRY_PALETTE.size()])
			var sph := SphereMesh.new(); sph.radius = 3.4; sph.height = 5.2; sph.radial_segments = 10; sph.rings = 5
			_add_landscape_mm(troot, "PlantedCherries", sph, _cherry_mm_mat, xfs, cols, true)

	# 2) Waterfront Quays (concrete retaining wall + stone promenade deck + railing + waterfront lamps)
	if not sim.quays.is_empty():
		var qroot := Node3D.new()
		qroot.name = "QuaysRoot"
		landscape_root.add_child(qroot)
		var bot_y := TerrainField.WATER_LEVEL - 4.5
		for q in sim.quays:
			var qa: Vector3 = q["a"]
			var qb: Vector3 = q["b"]
			var dh: float = float(q.get("deck_h", TerrainField.WATER_LEVEL + 3.4))
			var ws: float = float(q.get("water_side", 1.0))
			var dvec := Vector3(qb.x - qa.x, 0.0, qb.z - qa.z)
			var L := dvec.length()
			if L < 1.0:
				continue
			var dir := dvec / L
			var rgt := Vector3(-dir.z, 0.0, dir.x)
			var wdir := rgt * ws
			var mid := Vector3((qa.x + qb.x) * 0.5, 0.0, (qa.z + qb.z) * 0.5)
			var yaw := atan2(dir.x, dir.z)
			var wall_h := maxf(2.4, dh - bot_y)
			# Main concrete seawall block (shifted slightly landward so outer face is crisp along water edge)
			var wall_c := mid - wdir * 1.6 + Vector3(0.0, bot_y + wall_h * 0.5, 0.0)
			B.spawn_box(qroot, wall_c, Vector3(5.6, wall_h, L + 0.8), yaw, B.mat_concrete)
			# Dark waterline coping strip along water face
			var cope_c := mid + wdir * 1.22 + Vector3(0.0, TerrainField.WATER_LEVEL + 0.45, 0.0)
			B.spawn_box(qroot, cope_c, Vector3(0.35, 1.3, L + 0.8), yaw, B.mat_stone_base)
			# Light stone promenade deck on top
			var deck_c := mid - wdir * 1.55 + Vector3(0.0, dh + 0.14, 0.0)
			B.spawn_box(qroot, deck_c, Vector3(5.9, 0.34, L + 0.9), yaw, B.mat_sidewalk)
			# Waterfront safety parapet/curb & steel top handrail
			var curb_c := mid + wdir * 1.15 + Vector3(0.0, dh + 0.48, 0.0)
			B.spawn_box(qroot, curb_c, Vector3(0.42, 0.38, L + 0.8), yaw, B.mat_stone_base)
			var rail_c := mid + wdir * 1.18 + Vector3(0.0, dh + 1.28, 0.0)
			B.spawn_box(qroot, rail_c, Vector3(0.14, 0.12, L + 0.6), yaw, B.mat_granite_dark)
			# Vertical railing balusters every 4.5 m
			var n_posts := maxi(2, int(floor(L / 4.5)))
			for i in range(n_posts + 1):
				var t := float(i) / float(n_posts)
				var pp := qa.lerp(qb, t) + wdir * 1.18
				B.spawn_box(qroot, Vector3(pp.x, dh + 0.88, pp.z), Vector3(0.14, 0.82, 0.14), yaw, B.mat_granite_dark)
			# Warm promenade lamps every 24 m
			var n_lamps := maxi(1, int(floor(L / 24.0)))
			for i in range(n_lamps):
				var t := (float(i) + 0.5) / float(n_lamps)
				var lp := qa.lerp(qb, t) - wdir * 0.4
				B.spawn_box(qroot, Vector3(lp.x, dh + 2.35, lp.z), Vector3(0.16, 4.3, 0.16), yaw, B.mat_granite_dark)
				B.spawn_box(qroot, Vector3(lp.x, dh + 4.65, lp.z), Vector3(0.55, 0.45, 0.55), yaw, B.mat_lamp_glow)
		B.batch(qroot)

func _add_landscape_mm(parent: Node3D, node_name: String, mesh: Mesh, mat: Material, xfs: Array, cols: Array, use_col: bool) -> void:
	if xfs.is_empty():
		return
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = use_col
	mm.mesh = mesh
	mm.instance_count = xfs.size()
	for i in range(xfs.size()):
		mm.set_instance_transform(i, xfs[i])
		if use_col and i < cols.size():
			mm.set_instance_color(i, cols[i])
	var mmi := MultiMeshInstance3D.new()
	mmi.name = node_name
	mmi.multimesh = mm
	mmi.material_override = mat
	mmi.visibility_range_end = minf(3600.0, forest_vis_range)
	mmi.visibility_range_end_margin = 200.0
	if forest_scale <= 0.25 or not shadow_proxies:
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mmi)

# Road geometry lives in 256 m area containers. A full build fills them all; a partial build (only = set of
# area keys) rebuilds just those areas, so editing one street in a big city costs a fraction of a full rebuild.
func _build_all_roads(net: RoadNetwork, only: Dictionary = {}) -> void:
	var full := only.is_empty()
	if full:
		_sig_heads.clear()
		_sig_dirty = true
		_road_chunks.clear()
		_chunk_lamps.clear()
		_area_queue.clear()
	var node_trim: Dictionary = {}
	var node_max_w: Dictionary = {}
	var node_has_sidewalk: Dictionary = {}
	# trims only for the junctions the requested areas need (all of them on a full build)
	var need_nodes: Array = []
	var segs: Array = []        # the segments and junctions to build (all, or those of the requested areas)
	var nodes: Array = []
	if full:
		need_nodes = net.nodes.values()
		segs = net.segments.values()
		nodes = need_nodes
	else:
		_index_areas(net)
		var seen: Dictionary = {}
		for k in only.keys():
			for seg in _area_segs.get(k, []):
				segs.append(seg)
				seen[seg["start_id"]] = true
				seen[seg["end_id"]] = true
			for node in _area_nodes.get(k, []):
				nodes.append(node)
				seen[node["id"]] = true
		for nid in seen.keys():
			need_nodes.append(net.nodes[nid])
	for node in need_nodes:
		var nid: int = node["id"]
		var deg: int = node["segments"].size()
		var max_w := 8.0
		var any_sw := false
		for sid in node["segments"]:
			var sp: Dictionary = RoadNetwork.ROAD_SPECS[net.segments[sid]["type"]]
			max_w = maxf(max_w, sp["asphalt_w"])
			if sp["sidewalks"]:
				any_sw = true
		node_max_w[nid] = max_w
		node_has_sidewalk[nid] = any_sw
		if deg >= 3:
			var max_sw := 0.0
			for sid in node["segments"]:
				max_sw = maxf(max_sw, RoadNetwork.ROAD_SPECS[net.segments[sid]["type"]]["sidewalk_w"])
			# skewed / acute junctions need a longer setback so neighbouring approaches and their curb fillets don't overlap
			node_trim[nid] = maxf(max_w * 0.5 + max_sw + 3.0, _acute_trim(net, node))
		elif deg == 2:
			node_trim[nid] = _bend_trim(net, node) if _is_plain_bend(net, node) else max_w * 0.42
		else:
			node_trim[nid] = 0.0

	var base := roads_root
	var touched: Dictionary = {}
	for seg in segs:
		var home := _seg_home(seg)
		roads_root = _chunk_node(base, home)
		touched[home] = true
		_cur_chunk = home
		var spec: Dictionary = RoadNetwork.ROAD_SPECS[seg["type"]]
		var seg_len: float = maxf(8.0, seg["length"])
		var start_id: int = seg["start_id"]
		var end_id: int = seg["end_id"]
		var start_deg: int = net.nodes[start_id]["segments"].size()
		var end_deg: int = net.nodes[end_id]["segments"].size()

		var trim_s: float = minf(node_trim.get(start_id, 0.0), seg_len * 0.32)
		var trim_e: float = minf(node_trim.get(end_id, 0.0), seg_len * 0.32)
		var t_start: float = trim_s / seg_len
		var t_end: float = 1.0 - (trim_e / seg_len)
		if t_end <= t_start + 0.04:
			t_start = 0.0
			t_end = 1.0
		var trimmed_len: float = maxf(4.0, seg_len * (t_end - t_start))

		var slices: int = clampi(int(ceil(trimmed_len / 8.0)), 3, 24) if batched_roads else clampi(int(ceil(trimmed_len / 4.0)), 8, 56)
		var base_mat: ShaderMaterial = B.mat_road[seg["type"]]
		var elev: int = int(seg.get("elev", 0))
		var asph_mesh := _extrude_ribbon(net, seg, slices, -spec["asphalt_w"] * 0.5, spec["asphalt_w"] * 0.5, 0.16, 0.55, t_start, t_end)
		if batched_roads:
			var road_node := B.add_mesh_node(roads_root, "Road_%d" % seg["id"], asph_mesh, base_mat)
			road_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		else:
			var seg_mat: ShaderMaterial = base_mat.duplicate()
			seg_mat.set_shader_parameter("seg_length", trimmed_len)
			seg_mat.set_shader_parameter("has_start_xwalk", 1.0 if (start_deg >= 3 and spec["sidewalks"]) else 0.0)
			seg_mat.set_shader_parameter("has_end_xwalk", 1.0 if (end_deg >= 3 and spec["sidewalks"]) else 0.0)
			seg_mat.set_shader_parameter("has_start_stop", 1.0 if net.is_signalized(start_id) else 0.0)
			seg_mat.set_shader_parameter("has_end_stop", 1.0 if net.is_signalized(end_id) else 0.0)
			seg_mat.set_shader_parameter("oneway", float(int(seg.get("oneway", 0))))
			var road_node := B.add_mesh_node(roads_root, "Road_%d" % seg["id"], asph_mesh, seg_mat)
			road_node.set_meta("keep", true)
			if elev <= 0 and not seg["is_bridge"]:
				road_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF   # lies on the ground: no visible shadow
			_road_mesh_entries.append({"seg_id": seg["id"], "mat": seg_mat, "node": road_node, "home": home})

		if spec["sidewalks"]:
			var hw: float = spec["asphalt_w"] * 0.5
			var outer: float = hw + spec["sidewalk_w"]
			B.add_mesh_node(roads_root, "WalkR_%d" % seg["id"], _extrude_ribbon(net, seg, slices, hw, outer, 0.32, 0.70, t_start, t_end), B.mat_sidewalk_paver[seg["type"]])
			B.add_mesh_node(roads_root, "WalkL_%d" % seg["id"], _extrude_ribbon(net, seg, slices, -outer, -hw, 0.32, 0.70, t_start, t_end), B.mat_sidewalk_paver[seg["type"]])

		if elev == 1:
			_build_viaduct(net, seg, spec, slices, t_start, t_end)
		elif elev < 0:
			_build_tunnel_portals(net, seg, spec)
		elif elev == 2:
			_build_viaduct(net, seg, spec, slices, t_start, t_end)
			_build_grade_portals(net, seg, spec)
		if spec.get("walls", false) and not seg["is_bridge"] and elev >= 0:
			_build_sound_walls(net, seg, spec, slices, t_start, t_end)
		if seg["is_bridge"]:
			var span := RoadNetwork.water_span(net.nodes[seg["start_id"]]["pos"], seg["p1"], seg["p2"], net.nodes[seg["end_id"]]["pos"])
			if span >= 140.0:
				_build_suspension_bridge(net, seg, spec)
			else:
				_build_girder_bridge(net, seg, spec, slices, t_start, t_end)   # short crossings: plain beam bridge
		elif spec["sidewalks"] and elev >= 0 and road_detail > 0:
			_build_streetlamps(net, seg, spec, t_start, t_end)

	# Intersections: polygon surface following each road's edges, filleted curb corners with sidewalks,
	# and per-approach traffic signals (replaces the old round asphalt pads)
	for hk in touched.keys():
		if not _chunk_lamps.has(hk):
			_chunk_lamps[hk] = PackedVector3Array()
	for node in nodes:
		var nh := _road_key(node["pos"])
		roads_root = _chunk_node(base, nh)
		touched[nh] = true
		if node["segments"].size() == 2 and _is_plain_bend(net, node):
			_build_bend(net, node, node_trim)   # the road simply continues round the corner
		elif node["segments"].size() >= 2:
			_build_junction(net, node, node_trim, node_has_sidewalk[node["id"]])

	roads_root = base
	for k in touched.keys():
		var ch: Node3D = _road_chunks[k]
		B.batch(ch, 1.0e6)   # one merged mesh per material in each area
		if road_vis_range > 0.0 or batched_roads or not shadow_proxies:
			for c in ch.get_children():
				if c is GeometryInstance3D:
					var gi := c as GeometryInstance3D
					if road_vis_range > 0.0:
						gi.visibility_range_end = road_vis_range
						gi.visibility_range_end_margin = 200.0
					if batched_roads or not shadow_proxies:
						gi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_lamp_pos = PackedVector3Array()
	for lp in _chunk_lamps.values():
		_lamp_pos.append_array(lp)
	if full:
		_roads_diff(net)   # remember the current state for later partial rebuilds

const ROAD_CHUNK := 256.0
# Segments and junctions per area, for partial rebuilds (re-indexed whenever the network changed)
var _area_segs: Dictionary = {}
var _area_nodes: Dictionary = {}
var _area_index_sig: String = ""

func _index_areas(net: RoadNetwork) -> void:
	var sig := "%d|%d|%d|%d|%d" % [net.get_instance_id(), net._next_seg_id, net._next_node_id, net.segments.size(), net.nodes.size()]
	if sig == _area_index_sig:
		return
	_area_index_sig = sig
	_area_segs.clear()
	_area_nodes.clear()
	for seg in net.segments.values():
		var k := _seg_home(seg)
		if not _area_segs.has(k):
			_area_segs[k] = []
		_area_segs[k].append(seg)
	for node in net.nodes.values():
		var k := _road_key(node["pos"])
		if not _area_nodes.has(k):
			_area_nodes[k] = []
		_area_nodes[k].append(node)

var _road_chunks: Dictionary = {}   # area key -> Node3D container under roads_root
var _chunk_lamps: Dictionary = {}   # area key -> street lamp light positions
var _seg_sig: Dictionary = {}       # sid -> [signature, area]
var _cur_chunk := Vector2i.ZERO     # area currently being built (street lamps register there)
var _node_sig: Dictionary = {}      # nid -> [signature, area]

static func _road_key(p: Vector3) -> Vector2i:
	return Vector2i(int(floor(p.x / ROAD_CHUNK)), int(floor(p.z / ROAD_CHUNK)))

static func _seg_home(seg: Dictionary) -> Vector2i:
	var poly: Array = seg["poly"]
	return _road_key(poly[poly.size() / 2])

func _chunk_node(base: Node3D, k: Vector2i) -> Node3D:
	if _road_chunks.has(k) and is_instance_valid(_road_chunks[k]):
		return _road_chunks[k]
	var n := Node3D.new()
	n.name = "RC_%d_%d" % [k.x, k.y]
	base.add_child(n)
	_road_chunks[k] = n
	return n

# Areas whose roads or junctions changed since the last call (and records the new state)
func _roads_diff(net: RoadNetwork) -> Dictionary:
	var new_seg: Dictionary = {}
	for seg in net.segments.values():
		new_seg[seg["id"]] = ["%d|%d|%d|%d|%s|%s|%s|%.2f|%d" % [seg["start_id"], seg["end_id"], seg["type"], int(seg.get("elev", 0)), seg["is_bridge"], seg["p1"], seg["p2"], seg["length"], int(seg.get("oneway", 0))], _seg_home(seg)]
	var new_node: Dictionary = {}
	for node in net.nodes.values():
		var parts: Array = []
		for sid in node["segments"]:
			parts.append("%d:%s" % [sid, new_seg[sid][0]])
		parts.sort()
		new_node[node["id"]] = ["%s|%s|%d" % [node["pos"], ",".join(parts), int(node.get("sig_mode", 0))], _road_key(node["pos"])]
	var areas: Dictionary = {}
	for sid in _seg_sig.keys():
		if not new_seg.has(sid) or new_seg[sid][0] != _seg_sig[sid][0]:
			areas[_seg_sig[sid][1]] = true
	for sid in new_seg.keys():
		if not _seg_sig.has(sid) or _seg_sig[sid][0] != new_seg[sid][0]:
			areas[new_seg[sid][1]] = true
	for nid in _node_sig.keys():
		if not new_node.has(nid) or new_node[nid][0] != _node_sig[nid][0]:
			areas[_node_sig[nid][1]] = true
	for nid in new_node.keys():
		if not _node_sig.has(nid) or _node_sig[nid][0] != new_node[nid][0]:
			areas[new_node[nid][1]] = true
			# a changed junction changes how far its roads are trimmed back
			for sid in net.nodes[nid]["segments"]:
				areas[new_seg[sid][1]] = true
	_seg_sig = new_seg
	_node_sig = new_node
	return areas

# Same trimming rule as the road ribbons (so junction edges meet the ribbons exactly)
# Outward approach directions at a node (2D, x/z), sorted by angle, with half the full road width
func _approach_dirs(net: RoadNetwork, node: Dictionary) -> Array:
	var out: Array = []
	for sid in node["segments"]:
		var seg: Dictionary = net.segments[sid]
		var at_start: bool = seg["start_id"] == node["id"]
		var tan := net.sample_tangent(seg, 0.0 if at_start else 1.0) * (1.0 if at_start else -1.0)
		var d := Vector2(tan.x, tan.z).normalized()
		var sp: Dictionary = RoadNetwork.ROAD_SPECS[seg["type"]]
		var w: float = float(sp["asphalt_w"]) * 0.5 + (float(sp["sidewalk_w"]) if sp["sidewalks"] else 0.6)
		out.append({"d": d, "w": w, "ang": atan2(d.y, d.x)})
	out.sort_custom(func(x, y): return x["ang"] < y["ang"])
	return out

# Distance from the node centre at which the facing road edges of each pair of neighbouring approaches meet
func _acute_trim(net: RoadNetwork, node: Dictionary) -> float:
	var ap := _approach_dirs(net, node)
	var n := ap.size()
	var need := 0.0
	for i in range(n):
		var a: Dictionary = ap[i]
		var b: Dictionary = ap[(i + 1) % n]
		var gap := fposmod(float(b["ang"]) - float(a["ang"]), TAU)
		if gap >= PI - 0.03:
			continue
		var da: Vector2 = a["d"]
		var db: Vector2 = b["d"]
		var ra := Vector2(-da.y, da.x)
		var rb := Vector2(-db.y, db.x)
		var rhs := -rb * float(b["w"]) - ra * float(a["w"])
		var det := -da.x * db.y + db.x * da.y
		if absf(det) < 0.02:
			continue
		var s := (-rhs.x * db.y + db.x * rhs.y) / det
		var u := (da.x * rhs.y - rhs.x * da.y) / det
		need = maxf(need, maxf(s, u) + 3.0)
	return minf(need, 48.0)

# A 2-way node where the same ground-level road just changes direction (no real intersection)
func _is_plain_bend(net: RoadNetwork, node: Dictionary) -> bool:
	var s: Array = node["segments"]
	if s.size() != 2:
		return false
	var a: Dictionary = net.segments[s[0]]
	var b: Dictionary = net.segments[s[1]]
	return a["type"] == b["type"] and int(a.get("elev", 0)) == 0 and int(b.get("elev", 0)) == 0 \
		and not a["is_bridge"] and not b["is_bridge"] and not a.get("regional", false) and not b.get("regional", false)

func _bend_trim(net: RoadNetwork, node: Dictionary) -> float:
	var ap := _approach_dirs(net, node)
	var dev := PI - acos(clampf((ap[0]["d"] as Vector2).dot(ap[1]["d"]), -1.0, 1.0))   # how far the road turns
	var w := maxf(float(ap[0]["w"]), float(ap[1]["w"])) + 1.0
	return clampf(w * tan(clampf(dev, 0.0, 2.6) * 0.5) * 1.15 + 0.8, 0.8, 40.0)

func _seg_trim_t(net: RoadNetwork, seg: Dictionary, node_trim: Dictionary) -> Vector2:
	var seg_len: float = maxf(8.0, seg["length"])
	var trim_s: float = minf(node_trim.get(seg["start_id"], 0.0), seg_len * 0.32)
	var trim_e: float = minf(node_trim.get(seg["end_id"], 0.0), seg_len * 0.32)
	var t0: float = trim_s / seg_len
	var t1: float = 1.0 - trim_e / seg_len
	if t1 <= t0 + 0.04:
		return Vector2(0.0, 1.0)
	return Vector2(t0, t1)

static func _line_isect(p: Vector2, d: Vector2, q: Vector2, e: Vector2) -> Variant:
	var den := d.x * e.y - d.y * e.x
	if absf(den) < 1e-3:
		return null
	var w := q - p
	var s := (w.x * e.y - w.y * e.x) / den
	return p + d * s

# Quadratic fillet from a to b around the curb corner (intersection of the two edge lines)
static func _corner_curve(a: Vector3, da: Vector3, b: Vector3, db: Vector3, center: Vector3, n: int) -> Array:
	var ctrl := Vector3((a.x + b.x) * 0.5, (a.y + b.y) * 0.5, (a.z + b.z) * 0.5)
	var hit = _line_isect(Vector2(a.x, a.z), Vector2(da.x, da.z), Vector2(b.x, b.z), Vector2(db.x, db.z))
	if hit != null:
		var h: Vector2 = hit
		var lim := Vector2(a.x - center.x, a.z - center.z).length() + Vector2(b.x - center.x, b.z - center.z).length()
		if Vector2(h.x - center.x, h.y - center.z).length() < lim:
			ctrl = Vector3(h.x, ctrl.y, h.y)
	var out: Array = []
	for k in range(1, n):
		var u := float(k) / float(n)
		var p: Vector3 = a * (1.0 - u) * (1.0 - u) + ctrl * 2.0 * u * (1.0 - u) + b * u * u
		p.y = lerpf(a.y, b.y, u)
		out.append(p)
	return out

func _build_junction(net: RoadNetwork, node: Dictionary, node_trim: Dictionary, any_sw: bool) -> void:
	var nid: int = node["id"]
	if net.node_level_full(nid, RoadNetwork.Elev.TUNNEL):
		return
	var center: Vector3 = node["pos"]
	var apps: Array = []
	for sid in node["segments"]:
		var seg: Dictionary = net.segments[sid]
		var sp: Dictionary = RoadNetwork.ROAD_SPECS[seg["type"]]
		var tt := _seg_trim_t(net, seg, node_trim)
		var at_start: bool = seg["start_id"] == nid
		var t: float = tt.x if at_start else tt.y
		var p := net.sample_pos(seg, t)
		var ground: bool = not seg["is_bridge"] and int(seg.get("elev", 0)) == 0
		if ground:
			p.y = RoadNetwork.deck_y(seg, p, net.sample_right(seg, t))
		p.y += 0.16
		var dir := net.sample_tangent(seg, t) * (1.0 if at_start else -1.0)
		dir.y = 0.0
		dir = dir.normalized()
		var right := Vector3(-dir.z, 0.0, dir.x)
		var hw: float = sp["asphalt_w"] * 0.5
		var sw: float = sp["sidewalk_w"] if sp["sidewalks"] else 0.0
		apps.append({"p": p, "dir": dir, "right": right, "hw": hw, "sw": sw, "ang": atan2(dir.z, dir.x),
			"type": seg["type"], "ground": ground, "sidewalks": sp["sidewalks"], "sid": sid})
	apps.sort_custom(func(x, y): return x["ang"] < y["ang"])
	var n := apps.size()
	var cy := 0.0
	for a in apps:
		cy += a["p"].y
	var c := Vector3(center.x, cy / float(n), center.z)
	# Boundary loop: each approach's left & right edge (slightly overlapping the ribbon), then the corner fillet
	var ring: Array = []
	var corners: Array = []   # per corner i (between approach i and i+1): [inner points]
	for i in range(n):
		var a: Dictionary = apps[i]
		var b: Dictionary = apps[(i + 1) % n]
		var la: Vector3 = a["p"] - a["right"] * a["hw"] + a["dir"] * 0.25
		var ra: Vector3 = a["p"] + a["right"] * a["hw"] + a["dir"] * 0.25
		var lb: Vector3 = b["p"] - b["right"] * b["hw"]
		ring.append(la)
		ring.append(ra)
		var curve := _corner_curve(a["p"] + a["right"] * a["hw"], a["dir"], lb, b["dir"], c, 8)
		corners.append(curve)
		ring.append_array(curve)
	# Asphalt surface (fan from the centre) with a skirt hiding any terrain seams
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for k in range(ring.size()):
		var p0: Vector3 = ring[k]
		var p1: Vector3 = ring[(k + 1) % ring.size()]
		for v in [c, p0, p1]:
			st.set_normal(Vector3.UP)
			st.set_uv(Vector2(v.x, v.z) * 0.1)
			st.add_vertex(v)
		var d0 := p0 - Vector3(0, 0.6, 0)
		var d1 := p1 - Vector3(0, 0.6, 0)
		for v in [p0, p1, d1, p0, d1, d0]:
			st.set_normal(Vector3.UP)
			st.set_uv(Vector2(v.x, v.z) * 0.1)
			st.add_vertex(v)
	B.add_mesh_node(roads_root, "Junction_%d" % nid, st.commit(), B.mat_junction)
	if n >= 3:
		_build_junction_markings(apps, nid, c, net.is_signalized(nid))
	# Curb corners: sidewalk strips around each fillet, joining the approaches' sidewalks
	if any_sw:
		for i in range(n):
			var a: Dictionary = apps[i]
			var b: Dictionary = apps[(i + 1) % n]
			var swa: float = a["sw"]
			var swb: float = b["sw"]
			if swa <= 0.0 and swb <= 0.0:
				continue
			var ia: Vector3 = a["p"] + a["right"] * a["hw"]
			var ib: Vector3 = b["p"] - b["right"] * b["hw"]
			var oa: Vector3 = ia + a["right"] * maxf(swa, 0.3)
			var ob: Vector3 = ib - b["right"] * maxf(swb, 0.3)
			var inner: Array = [ia] + corners[i] + [ib]
			var outer: Array = [oa] + _corner_curve(oa, a["dir"], ob, b["dir"], c, 8) + [ob]
			if outer.size() != inner.size():
				continue
			_curb_strip(inner, outer, B.mat_sidewalk_paver[a["type"] if a["sidewalks"] else b["type"]])
	# Traffic signals: one horizontal head per approach, on a mast reaching over the approaching lanes.
	# The lenses are dark; lit lamps (MultiMesh) follow the simulated phases.
	_sig_heads.erase(nid)
	_sig_dirty = true
	if n >= 3 and any_sw and net.is_signalized(nid):
		var heads: Array = []
		for a in apps:
			if not a["sidewalks"] or not a["ground"]:
				continue
			var base: Vector3 = a["p"] - a["right"] * (a["hw"] + a["sw"] * 0.55) + a["dir"] * 0.6
			base.y = TerrainField.sample_height(base.x, base.z) + 0.3
			var mast := B.make_cyl(0.14, 0.22, 6.8)
			var mn := B.add_mesh_node(roads_root, "SigMast", mast, B.mat_roof_dark)
			mn.position = base + Vector3(0, 3.4, 0)
			var reach: float = a["hw"] * 0.85 + a["sw"] * 0.55
			var arm_end: Vector3 = base + a["right"] * reach + Vector3(0, 6.55, 0)
			B.spawn_beam(roads_root, base + Vector3(0, 6.55, 0), arm_end, 0.2, B.mat_roof_dark)
			var yaw := atan2(a["right"].x, a["right"].z) + PI * 0.5
			var head: Vector3 = arm_end - a["right"] * 0.9 + Vector3(0, -0.35, 0)
			B.spawn_box(roads_root, head, Vector3(1.55, 0.42, 0.34), yaw, B.mat_granite_dark)
			var lens_pos: Array = []
			for li in range(4):
				var lp: Vector3 = head + a["right"] * (-0.56 + float(li) * 0.373) + a["dir"] * 0.03
				lens_pos.append(lp)
				B.spawn_box(roads_root, lp, Vector3(0.24, 0.24, 0.36), yaw, B.mat_roof_dark)
			heads.append({"sid": a["sid"], "lens": lens_pos, "yaw": yaw, "dir": a["dir"]})
			# Pedestrian signal & push-button box on the pole
			B.spawn_box(roads_root, base + Vector3(0, 2.9, 0) + a["right"] * 0.25, Vector3(0.36, 0.6, 0.30), yaw, B.mat_granite_dark)
			B.spawn_box(roads_root, base + Vector3(0, 3.05, 0) + a["right"] * 0.25 + a["dir"] * 0.16, Vector3(0.22, 0.18, 0.04), yaw, B.mat_signal_green)
		if not heads.is_empty():
			_sig_heads[nid] = heads

# Curved continuation of one road round a 2-way corner: asphalt with the road's own lane markings,
# sidewalks and (on urban expressways) sound walls & median, instead of a plain junction pad
func _build_bend(net: RoadNetwork, node: Dictionary, node_trim: Dictionary) -> void:
	var nid: int = node["id"]
	var sa: Dictionary = net.segments[node["segments"][0]]
	var sb: Dictionary = net.segments[node["segments"][1]]
	var spec: Dictionary = RoadNetwork.ROAD_SPECS[sa["type"]]
	var ends: Array = []
	for seg in [sa, sb]:
		var tt := _seg_trim_t(net, seg, node_trim)
		var t: float = tt.x if seg["start_id"] == nid else tt.y
		var p := net.sample_pos(seg, t)
		p.y = RoadNetwork.deck_y(seg, p, net.sample_right(seg, t))
		ends.append(p)
	var pa: Vector3 = ends[0]
	var pb: Vector3 = ends[1]
	if pa.distance_to(pb) < 0.05:
		return
	var ctrl: Vector3 = node["pos"]
	ctrl.y = (pa.y + pb.y) * 0.5
	var n := clampi(int(pa.distance_to(pb) / 4.5) + 2, 2, 10) if batched_roads else clampi(int(pa.distance_to(pb) / 1.5) + 2, 3, 40)
	var pts: Array = []
	var rights: Array = []
	var length := 0.0
	for i in range(n + 1):
		var u := float(i) / float(n)
		var q: Vector3 = pa * (1.0 - u) * (1.0 - u) + ctrl * 2.0 * u * (1.0 - u) + pb * u * u
		var dv: Vector3 = (ctrl - pa) * 2.0 * (1.0 - u) + (pb - ctrl) * 2.0 * u
		if dv.length_squared() < 1e-6:
			dv = pb - pa
		var rgt := Vector3(-dv.z, 0.0, dv.x).normalized()
		q.y = maxf(lerpf(pa.y, pb.y, u), RoadNetwork.ground_under(sa["type"], q, rgt) + 0.16)
		if i > 0:
			length += (pts[i - 1] as Vector3).distance_to(q)
		pts.append(q)
		rights.append(rgt)
	var hw: float = spec["asphalt_w"] * 0.5
	var bbase: ShaderMaterial = B.mat_road[sa["type"]]
	var mat: ShaderMaterial = bbase if batched_roads else bbase.duplicate()
	if not batched_roads:
		mat.set_shader_parameter("seg_length", maxf(length, 1.0))
		mat.set_shader_parameter("has_start_xwalk", 0.0)
		mat.set_shader_parameter("has_end_xwalk", 0.0)
	var road := B.add_mesh_node(roads_root, "Bend_%d" % nid, _extrude_path(pts, rights, -hw, hw, 0.16, 0.55), mat)
	if not batched_roads:
		road.set_meta("keep", true)
	road.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if spec["sidewalks"]:
		var outer: float = hw + spec["sidewalk_w"]
		B.add_mesh_node(roads_root, "BendWalkR_%d" % nid, _extrude_path(pts, rights, hw, outer, 0.32, 0.70), B.mat_sidewalk_paver[sa["type"]])
		B.add_mesh_node(roads_root, "BendWalkL_%d" % nid, _extrude_path(pts, rights, -outer, -hw, 0.32, 0.70), B.mat_sidewalk_paver[sa["type"]])
	if spec.get("walls", false):
		var off: float = spec["asphalt_w"] * 0.5 + spec["sidewalk_w"] - 0.2
		for sgn in [-1.0, 1.0]:
			var lo := minf(sgn * off, sgn * (off + 0.35))
			var hi := maxf(sgn * off, sgn * (off + 0.35))
			B.add_mesh_node(roads_root, "BendWallBase_%d" % nid, _extrude_path(pts, rights, lo, hi, 1.1, 1.3), B.mat_concrete)
			var panel := B.add_mesh_node(roads_root, "BendWallPanel_%d" % nid, _extrude_path(pts, rights, lo + 0.08, hi - 0.08, 4.4, 3.3), B.mat_sound_wall)
			if not batched_roads:
				panel.set_meta("keep", true)
			panel.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			B.add_mesh_node(roads_root, "BendWallRail_%d" % nid, _extrude_path(pts, rights, lo - 0.05, hi + 0.05, 4.6, 0.25), B.mat_aluminum)
		B.add_mesh_node(roads_root, "BendMedian_%d" % nid, _extrude_path(pts, rights, -0.35, 0.35, 0.95, 0.8), B.mat_concrete)

# Dashed guide lines inside a signalised junction (교차로 유도선): left-turn paths from each multi-lane approach
# and straight-ahead lane continuations between opposite approaches, as painted at real Korean intersections
# Paint inside the junction, kept sparse like a real crossroads: lane dividers of the through lanes continue as
# short dashes, and at signalized junctions one dashed guide marks the left-turn path of each avenue approach.
func _build_junction_markings(apps: Array, nid: int, center: Vector3, signalized: bool) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var any := false
	for a in apps:
		if not a["ground"]:
			continue
		var lanes_a: int = RoadNetwork.ROAD_SPECS[a["type"]]["lanes"]
		if lanes_a < 4:
			continue
		var lw: float = a["hw"] * 2.0 / float(lanes_a)
		var h: Vector3 = -a["dir"]                       # heading of traffic entering the junction
		var left_h := Vector3(h.z, 0.0, -h.x)
		# Left turn → the approach lying to the left of the entering traffic
		var best = null
		var best_dot := 0.55
		for b in apps:
			if b == a or not b["ground"]:
				continue
			var dd: float = (b["dir"] as Vector3).dot(left_h)
			if dd > best_dot:
				best_dot = dd
				best = b
		if best != null and signalized:
			var lanes_b: int = RoadNetwork.ROAD_SPECS[best["type"]]["lanes"]
			var lwb: float = best["hw"] * 2.0 / float(maxi(lanes_b, 2))
			# outer edge of the left-turn path (the inner edge would cross the opposite guide in the middle)
			var s: Vector3 = a["p"] - a["right"] * (lw - 0.2)
			var e: Vector3 = best["p"] + best["right"] * (lwb - 0.2)
			_dash_curve(st, s, h, e, best["dir"], 0.18, 1.0, 1.6, center)
			any = true
		# Straight ahead → lane dividers continue to the opposite approach (T-junctions only: on a crossroads
		# two such grids would cross each other in the middle)
		var per_dir := lanes_a / 2
		for b in (apps if apps.size() == 3 else []):
			if b == a or not b["ground"] or int(RoadNetwork.ROAD_SPECS[b["type"]]["lanes"]) != lanes_a:
				continue
			if (b["dir"] as Vector3).dot(h) < 0.93:
				continue
			for k in range(1, per_dir):
				var s2: Vector3 = a["p"] - a["right"] * (lw * float(k))
				var e2: Vector3 = b["p"] + b["right"] * (lw * float(k))
				_dash_curve(st, s2, h, e2, b["dir"], 0.15, 1.0, 2.0, center)
				any = true
	if any:
		if _paint_mat == null:
			_paint_mat = StandardMaterial3D.new()
			_paint_mat.albedo_color = Color(0.90, 0.91, 0.92)
			_paint_mat.roughness = 0.75
			_paint_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		var mi := B.add_mesh_node(roads_root, "JunctionMarks_%d" % nid, st.commit(), _paint_mat)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

# Dashed paint line along a cubic curve from s (heading hs) to e (leaving along he)
func _dash_curve(st: SurfaceTool, s: Vector3, hs: Vector3, e: Vector3, he: Vector3, width: float, dash: float, gap: float, center: Vector3) -> void:
	var k := s.distance_to(e) * 0.42
	var c1 := s + hs * k
	var c2 := e - he * k
	var pts: Array = []
	var n := clampi(int(s.distance_to(e) / 0.5), 8, 160)
	for i in range(n + 1):
		var u := float(i) / float(n)
		var iu := 1.0 - u
		var p: Vector3 = s * iu * iu * iu + c1 * 3.0 * iu * iu * u + c2 * 3.0 * iu * u * u + e * u * u * u
		# follow the junction surface: a fan from the centre height out to each approach's edge height
		var ring_y: float = s.y if u < 0.5 else e.y
		var end_p: Vector3 = s if u < 0.5 else e
		var rr := maxf(Vector2(end_p.x - center.x, end_p.z - center.z).length(), 0.5)
		var fr := clampf(Vector2(p.x - center.x, p.z - center.z).length() / rr, 0.0, 1.0)
		p.y = maxf(lerpf(s.y, e.y, u), lerpf(center.y, ring_y, fr)) + 0.06
		pts.append(p)
	var along := 0.0
	for i in range(pts.size() - 1):
		var p0: Vector3 = pts[i]
		var p1: Vector3 = pts[i + 1]
		var seg_len := p0.distance_to(p1)
		var mid := along + seg_len * 0.5
		along += seg_len
		if fmod(mid, dash + gap) > dash:
			continue
		var d := p1 - p0
		var side := Vector3(-d.z, 0.0, d.x).normalized() * (width * 0.5)
		for v in [p0 - side, p1 + side, p0 + side, p0 - side, p1 - side, p1 + side]:
			st.set_normal(Vector3.UP)
			st.set_uv(Vector2.ZERO)
			st.add_vertex(v)

func _curb_strip(inner: Array, outer: Array, mat: Material) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var along := 0.0
	for k in range(inner.size() - 1):
		var i0: Vector3 = inner[k]
		var i1: Vector3 = inner[k + 1]
		var o0: Vector3 = outer[k]
		var o1: Vector3 = outer[k + 1]
		var lift := Vector3(0, 0.16, 0)
		var v0 := along
		along += i0.distance_to(i1) * 0.1
		var v1 := along
		var tops := [[i0 + lift, Vector2(0, v0)], [o1 + lift, Vector2(1, v1)], [o0 + lift, Vector2(1, v0)],
			[i0 + lift, Vector2(0, v0)], [i1 + lift, Vector2(0, v1)], [o1 + lift, Vector2(1, v1)]]
		for tv in tops:
			st.set_normal(Vector3.UP)
			st.set_uv(tv[1])
			st.add_vertex(tv[0])
		# Curb face towards the road and a skirt on the outside
		for quad in [[i0 + lift, i1 + lift, i1 - Vector3(0, 0.55, 0), i0 - Vector3(0, 0.55, 0)], [o1 + lift, o0 + lift, o0 - Vector3(0, 0.55, 0), o1 - Vector3(0, 0.55, 0)]]:
			for idx in [0, 1, 2, 0, 2, 3]:
				st.set_normal(Vector3.UP)
				st.set_uv(Vector2(0.02, v0))
				st.add_vertex(quad[idx])
	st.generate_normals()
	B.add_mesh_node(roads_root, "CurbCorner", st.commit(), mat)

func _extrude_ribbon(net: RoadNetwork, seg: Dictionary, slices: int, off_l: float, off_r: float, top_y: float, skirt_d: float, t_start: float = 0.0, t_end: float = 1.0) -> ArrayMesh:
	var pts: Array = []
	var rights: Array = []
	for i in range(slices + 1):
		var t: float = lerpf(t_start, t_end, float(i) / float(slices))
		var c: Vector3 = net.sample_pos(seg, t)
		var rv := net.sample_right(seg, t)
		c.y = RoadNetwork.deck_y(seg, c, rv)
		pts.append(c)
		rights.append(rv)
	return _extrude_path(pts, rights, off_l, off_r, top_y, skirt_d)

# Ribbon along an explicit centre line (points + right vectors): top face between two lateral offsets plus side skirts
func _extrude_path(pts: Array, rights: Array, off_l: float, off_r: float, top_y: float, skirt_d: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var dist_acc := 0.0
	var prev_c := Vector3.ZERO
	var ring_p: Array[Array] = []

	for i in range(pts.size()):
		var c: Vector3 = pts[i]
		var r: Vector3 = rights[i]
		if i > 0:
			dist_acc += prev_c.distance_to(c)
		prev_c = c
		var p_l := c + r * off_l + Vector3(0, top_y, 0)
		var p_r := c + r * off_r + Vector3(0, top_y, 0)
		var p_lb := p_l - Vector3(0, skirt_d, 0)
		var p_rb := p_r - Vector3(0, skirt_d, 0)
		# near the ground (not bridges/viaducts) the side skirts extend down into the terrain so no gap shows
		var g_l := TerrainField.sample_height(p_l.x, p_l.z)
		var g_r := TerrainField.sample_height(p_r.x, p_r.z)
		if p_l.y - g_l < 3.0:
			p_lb.y = minf(p_lb.y, g_l - 0.25)
		if p_r.y - g_r < 3.0:
			p_rb.y = minf(p_rb.y, g_r - 0.25)
		ring_p.append([p_l, p_r, p_lb, p_rb, dist_acc * 0.1])

	for i in range(1, ring_p.size()):
		var a := ring_p[i - 1]
		var b := ring_p[i]
		var va: float = a[4]
		var vb: float = b[4]
		st.set_uv(Vector2(0, va)); st.add_vertex(a[0])
		st.set_uv(Vector2(1, vb)); st.add_vertex(b[1])
		st.set_uv(Vector2(1, va)); st.add_vertex(a[1])
		st.set_uv(Vector2(0, va)); st.add_vertex(a[0])
		st.set_uv(Vector2(0, vb)); st.add_vertex(b[0])
		st.set_uv(Vector2(1, vb)); st.add_vertex(b[1])
		st.set_uv(Vector2(0, va)); st.add_vertex(a[2])
		st.set_uv(Vector2(0, vb)); st.add_vertex(b[0])
		st.set_uv(Vector2(0, va)); st.add_vertex(a[0])
		st.set_uv(Vector2(0, va)); st.add_vertex(a[2])
		st.set_uv(Vector2(0, vb)); st.add_vertex(b[2])
		st.set_uv(Vector2(0, vb)); st.add_vertex(b[0])
		st.set_uv(Vector2(1, va)); st.add_vertex(a[1])
		st.set_uv(Vector2(1, vb)); st.add_vertex(b[3])
		st.set_uv(Vector2(1, va)); st.add_vertex(a[3])
		st.set_uv(Vector2(1, va)); st.add_vertex(a[1])
		st.set_uv(Vector2(1, vb)); st.add_vertex(b[1])
		st.set_uv(Vector2(1, vb)); st.add_vertex(b[3])

	st.generate_normals()
	return st.commit()

func _build_suspension_bridge(net: RoadNetwork, seg: Dictionary, spec: Dictionary) -> void:
	var total_w: float = spec["asphalt_w"] + spec["sidewalk_w"] * 2.0
	var hw: float = total_w * 0.5
	var tops_l: Array[Vector3] = []
	var tops_r: Array[Vector3] = []

	for t in [0.27, 0.73]:
		var c := net.sample_pos(seg, t)
		var tan_v := net.sample_tangent(seg, t)
		var r := net.sample_right(seg, t)
		var yaw := atan2(tan_v.x, tan_v.z)
		var gy := TerrainField.sample_height(c.x, c.z)
		var pier_h := maxf(4.0, c.y - gy + 2.0)

		# Stepped concrete bridge pier & waterline collar
		B.spawn_box(roads_root, Vector3(c.x, gy + pier_h * 0.5 - 1.5, c.z), Vector3(total_w * 0.82, pier_h, 3.8), yaw, B.mat_concrete)
		B.spawn_box(roads_root, Vector3(c.x, TerrainField.WATER_LEVEL + 0.8, c.z), Vector3(total_w * 0.90, 2.2, 4.6), yaw, B.mat_granite_dark)

		# Iconic H-Frame cross-braced steel pylons with aviation beacons
		var tower_h := 28.5
		var pl := c - r * (hw - 0.65) + Vector3(0, tower_h * 0.5, 0)
		var pr := c + r * (hw - 0.65) + Vector3(0, tower_h * 0.5, 0)
		B.spawn_box(roads_root, pl, Vector3(1.25, tower_h, 1.45), yaw, B.mat_bridge_steel)
		B.spawn_box(roads_root, pr, Vector3(1.25, tower_h, 1.45), yaw, B.mat_bridge_steel)
		B.spawn_box(roads_root, c + Vector3(0, tower_h - 1.5, 0), Vector3(total_w, 1.20, 1.20), yaw, B.mat_bridge_steel)
		B.spawn_box(roads_root, c + Vector3(0, tower_h * 0.56, 0), Vector3(total_w, 0.90, 0.95), yaw, B.mat_bridge_steel)
		B.spawn_box(roads_root, c - r * (hw - 0.65) + Vector3(0, tower_h + 0.55, 0), Vector3(0.45, 0.45, 0.45), yaw, B.mat_beacon_red)
		B.spawn_box(roads_root, c + r * (hw - 0.65) + Vector3(0, tower_h + 0.55, 0), Vector3(0.45, 0.45, 0.45), yaw, B.mat_beacon_red)

		tops_l.append(c - r * (hw - 0.65) + Vector3(0, tower_h - 0.9, 0))
		tops_r.append(c + r * (hw - 0.65) + Vector3(0, tower_h - 0.9, 0))

	if tops_l.size() == 2:
		_build_cable_span(tops_l[0], tops_l[1], 8.2, net, seg, -hw + 0.65)
		_build_cable_span(tops_r[0], tops_r[1], 8.2, net, seg, hw - 0.65)

# Short river crossing: concrete box girder under the deck, round piers in the water, parapets on both sides
func _build_girder_bridge(net: RoadNetwork, seg: Dictionary, spec: Dictionary, slices: int, t0: float, t1: float) -> void:
	var total_hw: float = spec["asphalt_w"] * 0.5 + spec["sidewalk_w"]
	B.add_mesh_node(roads_root, "Girder_%d" % seg["id"], _extrude_ribbon(net, seg, slices, -total_hw * 0.8, total_hw * 0.8, -0.3, 1.6, t0, t1), B.mat_concrete)
	for sgn in [-1.0, 1.0]:
		var lo := minf(sgn * total_hw, sgn * (total_hw - 0.35))
		var hi := maxf(sgn * total_hw, sgn * (total_hw - 0.35))
		B.add_mesh_node(roads_root, "Parapet_%d" % seg["id"], _extrude_ribbon(net, seg, slices, lo, hi, 1.25, 0.95, t0, t1), B.mat_concrete)
	var L: float = seg["length"]
	var n := maxi(1, int(L / 32.0))
	for i in range(1, n):
		var t := lerpf(t0, t1, float(i) / float(n))
		var c := net.sample_pos(seg, t)
		var gy := TerrainField.sample_height(c.x, c.z)
		if gy > TerrainField.WATER_LEVEL + 0.6 or c.y - gy < 3.0:
			continue
		var h := c.y - 1.9 - gy + 1.5
		var pier := B.add_mesh_node(roads_root, "Pier", B.make_cyl(1.1, 1.3, h), B.mat_concrete)
		pier.position = Vector3(c.x, gy - 1.5 + h * 0.5, c.z)
		var tan_v := net.sample_tangent(seg, t)
		B.spawn_box(roads_root, Vector3(c.x, c.y - 2.0, c.z), Vector3(total_hw * 1.5, 0.9, 2.2), atan2(tan_v.x, tan_v.z), B.mat_concrete)

func _build_cable_span(a: Vector3, b: Vector3, sag: float, net: RoadNetwork, seg: Dictionary, lat_off: float) -> void:
	var steps := 12
	var prev := a
	for i in range(1, steps + 1):
		var u := float(i) / float(steps)
		var cur := a.lerp(b, u)
		cur.y -= 4.0 * sag * u * (1.0 - u)
		B.spawn_beam(roads_root, prev, cur, 0.44, B.mat_bridge_steel)
		if i < steps:
			var t_seg := lerpf(0.27, 0.73, u)
			var deck_p := net.sample_pos(seg, t_seg) + net.sample_right(seg, t_seg) * lat_off
			if cur.y > deck_p.y + 1.0:
				B.spawn_beam(roads_root, cur, deck_p, 0.16, B.mat_bridge_steel)
		prev = cur

func _build_streetlamps(net: RoadNetwork, seg: Dictionary, spec: Dictionary, t_start: float, t_end: float) -> void:
	var usable_len: float = seg["length"] * (t_end - t_start)
	var spacing := 28.0 if road_detail >= 2 else 68.0
	var count := maxi(1, int(floor(usable_len / spacing)))
	var sw: float = spec["sidewalk_w"]
	var hw: float = spec["asphalt_w"] * 0.5
	var side_off: float = hw + sw * 0.30
	var is_four: bool = (seg["type"] == RoadNetwork.RoadType.FOUR_LANE)
	var sid: int = seg["id"]

	for i in range(1, count):
		var t := lerpf(t_start, t_end, float(i) / float(count))
		var c := net.sample_pos(seg, t)
		var r := net.sample_right(seg, t)
		c.y = RoadNetwork.deck_y(seg, c, r) + 0.32
		var tan_v := net.sample_tangent(seg, t)
		var yaw := atan2(tan_v.x, tan_v.z)

		_spawn_arched_lamp(c + r * side_off - Vector3(0, 0.30, 0), -r, yaw)
		if is_four or i % 2 == 0:
			_spawn_arched_lamp(c - r * side_off - Vector3(0, 0.30, 0), r, yaw)

		if road_detail < 2:
			continue
		# Street trees in sidewalk tree pits (both sides on avenues, alternating on local streets)
		var mid_t := lerpf(t_start, t_end, (float(i) + 0.5) / float(count))
		var mc := net.sample_pos(seg, mid_t)
		mc.y = maxf(mc.y, TerrainField.sample_height(mc.x, mc.z) + 0.16) + 0.32
		var mr := net.sample_right(seg, mid_t)
		var tree_off: float = hw + sw * 0.32
		if is_four or (i + sid) % 2 == 0:
			_spawn_street_tree(mc + mr * tree_off - Vector3(0, 0.30, 0))
		if is_four or (i + sid) % 2 == 1:
			_spawn_street_tree(mc - mr * tree_off - Vector3(0, 0.30, 0))

		# Street furniture
		var fwd := tan_v
		var edge: float = hw + sw * 0.82
		match (i + sid) % 4:
			0:
				_spawn_bench(c + r * edge + fwd * 4.0, yaw + PI * 0.5)
				_spawn_bin(c - r * (hw + sw * 0.25) + fwd * 1.2)
			1:
				_spawn_hydrant(c + r * (hw + 0.55) - fwd * 3.0)
			2:
				_spawn_bin(c + r * (hw + sw * 0.25) + fwd * 1.2)
				_spawn_bench(c - r * edge - fwd * 4.0, yaw - PI * 0.5)
			3:
				_spawn_bollards(c - r * (hw + 0.35), fwd)

func _spawn_bench(p: Vector3, yaw: float) -> void:
	var fwd := Vector3(sin(yaw), 0, cos(yaw))
	B.spawn_box(roads_root, p + Vector3(0, 0.45, 0), Vector3(1.8, 0.08, 0.5), yaw, B.mat_wood_bench)
	B.spawn_box(roads_root, p + Vector3(0, 0.75, 0) - fwd * 0.24, Vector3(1.8, 0.4, 0.06), yaw, B.mat_wood_bench)
	B.spawn_box(roads_root, p + Vector3(0, 0.22, 0), Vector3(1.6, 0.44, 0.08), yaw, B.mat_granite_dark)

func _spawn_bin(p: Vector3) -> void:
	var b := B.add_mesh_node(roads_root, "Bin", B.make_cyl(0.26, 0.22, 0.9), B.mat_granite_dark)
	b.position = p + Vector3(0, 0.45, 0)

func _spawn_hydrant(p: Vector3) -> void:
	var h := B.add_mesh_node(roads_root, "Hydrant", B.make_cyl(0.13, 0.16, 0.7), B.mat_red_accent)
	h.position = p + Vector3(0, 0.35, 0)
	B.spawn_box(roads_root, p + Vector3(0, 0.45, 0), Vector3(0.42, 0.1, 0.1), 0.0, B.mat_red_accent)

func _spawn_bollards(p: Vector3, fwd: Vector3) -> void:
	for k in range(3):
		var bo := B.add_mesh_node(roads_root, "Bollard", B.make_cyl(0.09, 0.11, 0.8), B.mat_granite_dark)
		bo.position = p + fwd * (float(k) - 1.0) * 1.4 + Vector3(0, 0.4, 0)

func _spawn_bus_stop(p: Vector3, yaw: float, parent: Node3D = null, col_mat: Material = null) -> void:
	var root: Node3D = parent if parent != null else roads_root
	var fwd := Vector3(sin(yaw), 0, cos(yaw))
	var side := Vector3(cos(yaw), 0, -sin(yaw))
	B.spawn_box(root, p + Vector3(0, 2.5, 0), Vector3(3.6, 0.12, 1.6), yaw, B.mat_aluminum)
	B.spawn_box(root, p + Vector3(0, 1.25, 0) - fwd * 0.75, Vector3(3.4, 2.4, 0.06), yaw, B.mat_car_glass)
	for sx in [-1.7, 1.7]:
		B.spawn_box(root, p + side * sx + Vector3(0, 1.25, 0) - fwd * 0.7, Vector3(0.08, 2.5, 0.08), yaw, B.mat_aluminum)
	B.spawn_box(root, p + Vector3(0, 0.45, 0) - fwd * 0.45, Vector3(2.4, 0.08, 0.45), yaw, B.mat_wood_bench)
	B.spawn_box(root, p + side * 1.95 + Vector3(0, 1.4, 0), Vector3(0.12, 2.8, 0.12), yaw, B.mat_aluminum)
	B.spawn_box(root, p + side * 1.95 + Vector3(0, 2.6, 0), Vector3(0.62, 0.62, 0.06), yaw, col_mat if col_mat != null else B.mat_blue_accent)

func _spawn_arched_lamp(base_pos: Vector3, inward: Vector3, yaw: float) -> void:
	var pole := B.make_cyl(0.09, 0.16, 7.4)
	var pn := B.add_mesh_node(roads_root, "LampPole", pole, B.mat_aluminum)
	pn.position = base_pos + Vector3(0, 3.7, 0)
	B.spawn_box(roads_root, base_pos + Vector3(0, 0.4, 0), Vector3(0.42, 0.8, 0.42), yaw, B.mat_granite_dark)
	B.spawn_beam(roads_root, base_pos + Vector3(0, 7.25, 0), base_pos + Vector3(0, 7.65, 0) + inward * 1.9, 0.14, B.mat_aluminum)
	B.spawn_box(roads_root, base_pos + Vector3(0, 7.55, 0) + inward * 1.95, Vector3(0.55, 0.18, 0.90), yaw, B.mat_lamp_glow)
	var lamps: PackedVector3Array = _chunk_lamps.get(_cur_chunk, PackedVector3Array())
	lamps.append(base_pos + Vector3(0, 7.45, 0) + inward * 1.95)
	_chunk_lamps[_cur_chunk] = lamps

func _spawn_street_tree(pos: Vector3) -> void:
	var h := fposmod(pos.x * 0.37 + pos.z * 0.23, 1.0)
	var sc := 0.85 + h * 0.35
	B.spawn_box(roads_root, pos + Vector3(0, 0.33, 0), Vector3(1.4, 0.04, 1.4), 0.0, B.mat_granite_dark)
	B.spawn_box(roads_root, pos + Vector3(0, 0.345, 0), Vector3(1.1, 0.04, 1.1), 0.0, B.mat_dirt)
	var tr := B.add_mesh_node(roads_root, "StTreeTrk", B.make_cyl(0.12 * sc, 0.18 * sc, 3.0 * sc), B.mat_trunk)
	tr.position = pos + Vector3(0, 0.3 + 1.5 * sc, 0)
	var sp := SphereMesh.new(); sp.radius = 1.75 * sc; sp.height = 3.1 * sc; sp.radial_segments = 10; sp.rings = 6
	var cn := B.add_mesh_node(roads_root, "StTreeCan", sp, B.mat_street_tree_fol)
	cn.position = pos + Vector3(0, 0.3 + 3.9 * sc, 0)
	var sp2 := SphereMesh.new(); sp2.radius = 1.2 * sc; sp2.height = 2.1 * sc; sp2.radial_segments = 8; sp2.rings = 5
	var cn2 := B.add_mesh_node(roads_root, "StTreeCan2", sp2, B.mat_street_tree_fol)
	cn2.position = pos + Vector3(0.7 * sc, 0.3 + 4.9 * sc, -0.4 * sc)

# ---------------------------------------------------------------------------
# Grade-separated roads: viaducts (고가), tunnel portals (터널), expressway sound walls (방음벽)
# ---------------------------------------------------------------------------
func _build_viaduct(net: RoadNetwork, seg: Dictionary, spec: Dictionary, slices: int, t0: float, t1: float) -> void:
	var tw: float = spec["asphalt_w"] * 0.5 + spec["sidewalk_w"] + 0.4
	# Box girder under the deck and concrete parapets
	B.add_mesh_node(roads_root, "Girder_%d" % seg["id"], _extrude_ribbon(net, seg, slices, -tw * 0.86, tw * 0.86, -0.1, 2.0, t0, t1), B.mat_concrete)
	B.add_mesh_node(roads_root, "DeckEdge_%d" % seg["id"], _extrude_ribbon(net, seg, slices, -tw, tw, 0.05, 0.6, t0, t1), B.mat_concrete)
	B.add_mesh_node(roads_root, "ParapetL_%d" % seg["id"], _extrude_ribbon(net, seg, slices, -tw, -tw + 0.35, 1.25, 1.2, t0, t1), B.mat_concrete)
	B.add_mesh_node(roads_root, "ParapetR_%d" % seg["id"], _extrude_ribbon(net, seg, slices, tw - 0.35, tw, 1.25, 1.2, t0, t1), B.mat_concrete)
	# Piers every ~34 m wherever the deck is clear of the ground
	var L: float = seg["length"]
	var n := maxi(1, int(L / 34.0))
	for i in range(n + 1):
		var t := (float(i) + 0.5) / float(n + 1)
		var c := net.sample_pos(seg, t)
		var gy := TerrainField.sample_height(c.x, c.z)
		var base_y := maxf(gy, TerrainField.WATER_LEVEL - 2.0)
		var clear := c.y - 2.0 - base_y
		if clear < 2.5:
			continue
		var tan_v := net.sample_tangent(seg, t)
		var yaw := atan2(tan_v.x, tan_v.z)
		B.spawn_box(roads_root, Vector3(c.x, base_y + clear * 0.5 - 0.5, c.z), Vector3(2.4, clear + 1.0, 2.0), yaw, B.mat_concrete)
		B.spawn_box(roads_root, Vector3(c.x, c.y - 2.6, c.z), Vector3(tw * 1.5, 1.3, 2.6), yaw, B.mat_concrete)
		B.spawn_box(roads_root, Vector3(c.x, base_y + 0.4, c.z), Vector3(4.0, 0.8, 3.6), yaw, B.mat_granite_dark)

func _tunnel_depth(net: RoadNetwork, seg: Dictionary, t: float) -> float:
	var c := net.sample_pos(seg, t)
	return TerrainField.sample_height(c.x, c.z) - c.y

func _build_tunnel_portals(net: RoadNetwork, seg: Dictionary, spec: Dictionary) -> void:
	var steps := 80
	var portals: Array = []
	for ends in [[0, 1], [steps, -1]]:
		var i: int = ends[0]
		while i >= 0 and i <= steps:
			if _tunnel_depth(net, seg, float(i) / float(steps)) > 1.2:
				portals.append([float(i) / float(steps), ends[1]])
				break
			i += ends[1]
	if portals.size() < 2 or portals[0][0] >= portals[1][0]:
		return
	var ow: float = spec["asphalt_w"] + 2.6
	for pt in portals:
		var t: float = pt[0]
		var c := net.sample_pos(seg, t)
		var tan_v := net.sample_tangent(seg, t) * float(pt[1])
		var right := Vector3(-tan_v.z, 0, tan_v.x).normalized()
		var yaw := atan2(tan_v.x, tan_v.z)
		var face := c - tan_v * 0.5
		var oh := 7.2
		var wall_h := oh + 3.0
		var side_w := 3.2
		# Portal face with an arched-look opening (piers + lintel + dark recess)
		B.spawn_box(roads_root, face + right * (ow * 0.5 + side_w * 0.5) + Vector3(0, wall_h * 0.5 - 1.0, 0), Vector3(side_w, wall_h, 1.8), yaw, B.mat_concrete)
		B.spawn_box(roads_root, face - right * (ow * 0.5 + side_w * 0.5) + Vector3(0, wall_h * 0.5 - 1.0, 0), Vector3(side_w, wall_h, 1.8), yaw, B.mat_concrete)
		B.spawn_box(roads_root, face + Vector3(0, oh + (wall_h - oh) * 0.5 - 1.0, 0), Vector3(ow, wall_h - oh, 1.8), yaw, B.mat_concrete)
		B.spawn_box(roads_root, face + Vector3(0, oh - 0.6, 0), Vector3(ow, 0.5, 2.2), yaw, B.mat_granite_dark)
		B.spawn_box(roads_root, c + tan_v * 3.0 + Vector3(0, oh * 0.5 - 0.6, 0), Vector3(ow, oh, 6.0), yaw, B.mat_tunnel_dark)
		# Wing walls holding back the cut slope, stepping down towards the approach
		for sgn in [-1.0, 1.0]:
			for k in range(3):
				var wl := 5.0
				var hk := wall_h * (0.8 - float(k) * 0.25)
				var wp: Vector3 = face + right * sgn * (ow * 0.5 + side_w * 0.6 + float(k) * 1.6) - tan_v * (wl * 0.5 + float(k) * wl)
				B.spawn_box(roads_root, wp + Vector3(0, hk * 0.5 - 1.0, 0), Vector3(1.0, hk, wl), yaw, B.mat_concrete)

		# Tunnel lights band
		B.spawn_box(roads_root, face + Vector3(0, oh + 1.4, -0.0) - tan_v * 0.95, Vector3(ow * 0.5, 0.6, 0.1), yaw, B.mat_lamp_glow)

# Grade alignments dive in and out of ridges: put a portal at every entry/exit along the segment
func _build_grade_portals(net: RoadNetwork, seg: Dictionary, spec: Dictionary) -> void:
	var steps := maxi(24, int(seg["length"] / 12.0))
	var under := _tunnel_depth(net, seg, 0.0) > 1.2
	for i in range(1, steps + 1):
		var t := float(i) / float(steps)
		var u := _tunnel_depth(net, seg, t) > 1.2
		if u != under:
			# Facing out of the hill: entering means the portal faces back along the road
			_spawn_portal(net, seg, spec, t if u else float(i - 1) / float(steps), -1.0 if u else 1.0)
		under = u

func _spawn_portal(net: RoadNetwork, seg: Dictionary, spec: Dictionary, t: float, sgn: float) -> void:
	var ow: float = spec["asphalt_w"] + 2.6
	var c := net.sample_pos(seg, t)
	var tan_v := net.sample_tangent(seg, t) * sgn
	tan_v.y = 0.0
	tan_v = tan_v.normalized()
	var right := Vector3(-tan_v.z, 0, tan_v.x)
	var yaw := atan2(tan_v.x, tan_v.z)
	var face := c - tan_v * 0.5
	var oh := 7.6
	var wall_h := oh + 3.0
	var side_w := 3.2
	B.spawn_box(roads_root, face + right * (ow * 0.5 + side_w * 0.5) + Vector3(0, wall_h * 0.5 - 1.0, 0), Vector3(side_w, wall_h, 1.8), yaw, B.mat_concrete)
	B.spawn_box(roads_root, face - right * (ow * 0.5 + side_w * 0.5) + Vector3(0, wall_h * 0.5 - 1.0, 0), Vector3(side_w, wall_h, 1.8), yaw, B.mat_concrete)
	B.spawn_box(roads_root, face + Vector3(0, oh + (wall_h - oh) * 0.5 - 1.0, 0), Vector3(ow, wall_h - oh, 1.8), yaw, B.mat_concrete)
	B.spawn_box(roads_root, c + tan_v * 3.0 + Vector3(0, oh * 0.5 - 0.6, 0), Vector3(ow, oh, 6.0), yaw, B.mat_tunnel_dark)

func _build_sound_walls(net: RoadNetwork, seg: Dictionary, spec: Dictionary, slices: int, t0: float, t1: float) -> void:
	var off: float = spec["asphalt_w"] * 0.5 + spec["sidewalk_w"] - 0.2
	for sgn in [-1.0, 1.0]:
		var a: float = sgn * off
		var b: float = sgn * (off + 0.35)
		var lo := minf(a, b)
		var hi := maxf(a, b)
		B.add_mesh_node(roads_root, "WallBase_%d" % seg["id"], _extrude_ribbon(net, seg, slices, lo, hi, 1.1, 1.3, t0, t1), B.mat_concrete)
		var panel := B.add_mesh_node(roads_root, "WallPanel_%d" % seg["id"], _extrude_ribbon(net, seg, slices, lo + 0.08, hi - 0.08, 4.4, 3.3, t0, t1), B.mat_sound_wall)
		# translucent glass would otherwise drop solid, jagged shadow wedges beside the road
		if not batched_roads:
			panel.set_meta("keep", true)
		panel.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		B.add_mesh_node(roads_root, "WallRail_%d" % seg["id"], _extrude_ribbon(net, seg, slices, lo - 0.05, hi + 0.05, 4.6, 0.25, t0, t1), B.mat_aluminum)
	# Median barrier
	B.add_mesh_node(roads_root, "Median_%d" % seg["id"], _extrude_ribbon(net, seg, slices, -0.35, 0.35, 0.95, 0.8, t0, t1), B.mat_concrete)

# ---------------------------------------------------------------------------
# Public transit visuals
# ---------------------------------------------------------------------------
func _line_mat(col: Color, alpha: float = 0.92) -> StandardMaterial3D:
	var key := col.to_html(false) + str(alpha)
	if _overlay_line_mats.has(key):
		return _overlay_line_mats[key]
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = Color(col.r, col.g, col.b, alpha)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.no_depth_test = true
	m.render_priority = 2
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	_overlay_line_mats[key] = m
	return m

# Flat ribbon draped over the terrain through the given points (overlay only)
func _strip_mesh(pts: PackedVector3Array, width: float, lift: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var dense := PackedVector3Array()
	for i in range(pts.size() - 1):
		var a := pts[i]
		var b := pts[i + 1]
		var n := maxi(1, int(Vector2(b.x - a.x, b.z - a.z).length() / 24.0))
		for k in range(n):
			dense.append(a.lerp(b, float(k) / float(n)))
	dense.append(pts[pts.size() - 1])
	for i in range(dense.size() - 1):
		var a := dense[i]
		var b := dense[i + 1]
		var d := Vector3(b.x - a.x, 0, b.z - a.z)
		if d.length_squared() < 1e-4:
			continue
		var rr := Vector3(-d.z, 0, d.x).normalized() * width * 0.5
		var ya := maxf(TerrainField.sample_height(a.x, a.z), maxf(a.y, TerrainField.WATER_LEVEL)) + lift
		var yb := maxf(TerrainField.sample_height(b.x, b.z), maxf(b.y, TerrainField.WATER_LEVEL)) + lift
		var a0 := Vector3(a.x, ya, a.z) - rr
		var a1 := Vector3(a.x, ya, a.z) + rr
		var b0 := Vector3(b.x, yb, b.z) - rr
		var b1 := Vector3(b.x, yb, b.z) + rr
		for v in [a0, b0, b1, a0, b1, a1]:
			st.add_vertex(v)
	return st.commit()

func rebuild_transit(sim: CitySimulation) -> void:
	if sim.transit_version == _transit_version:
		return
	_transit_version = sim.transit_version
	_clear_children(transit_root)
	_clear_children(transit_overlay)
	_train_paths.clear()
	# Metro lines: straight bored tunnels between stations, drawn above ground in the overlay
	for l in sim.metro_lines:
		var pts := PackedVector3Array()
		for bid in l["stations"]:
			var b := sim.get_building(bid)
			if not b.is_empty():
				pts.append(b["pos"])
		if pts.size() < 1:
			continue
		var col: Color = l["color"]
		if pts.size() >= 2:
			B.add_mesh_node(transit_overlay, "MetroCasing", _strip_mesh(pts, 22.0, 3.0), _line_mat(Color(1, 1, 1), 0.85))
			B.add_mesh_node(transit_overlay, "Metro_%d" % l["id"], _strip_mesh(pts, 15.0, 3.2), _line_mat(col))
			var cum := PackedFloat32Array([0.0])
			for i in range(1, pts.size()):
				cum.append(cum[i - 1] + pts[i - 1].distance_to(pts[i]))
			var trains: Array = []
			var nt := clampi(int(cum[cum.size() - 1] / 900.0) + 1, 1, 6)
			for k in range(nt):
				var box := BoxMesh.new()
				box.size = Vector3(9.0, 4.0, 46.0)
				var tn := B.add_mesh_node(transit_overlay, "Train", box, _line_mat(col.lightened(0.25), 1.0))
				tn.set_meta("phase", float(k) / float(nt))
				trains.append(tn)
			_train_paths.append({"pts": pts, "cum": cum, "len": cum[cum.size() - 1], "nodes": trains})
		for p in pts:
			var ring := B.add_mesh_node(transit_overlay, "StationRing", B.make_cyl(19.0, 19.0, 1.2), _line_mat(col, 1.0))
			ring.position = Vector3(p.x, TerrainField.sample_height(p.x, p.z) + 3.6, p.z)
			var dot := B.add_mesh_node(transit_overlay, "StationDot", B.make_cyl(12.0, 12.0, 1.4), _line_mat(Color(1, 1, 1), 1.0))
			dot.position = ring.position + Vector3(0, 0.3, 0)
	# Bus lines follow their road route
	for l in sim.bus_lines:
		var col: Color = l["color"]
		var cm := B.std_mat(col, 0.5, 0.1)
		for p in l["stops"]:
			var sn := sim.snap_bus_stop(p)
			if not sn.is_empty():
				_spawn_bus_stop(sn["pos"] + Vector3(0, 0.3, 0), sn["yaw"] + PI * 0.5, transit_root, cm)
			var mk := B.add_mesh_node(transit_overlay, "BusStop", B.make_cyl(7.0, 7.0, 1.0), _line_mat(col, 1.0))
			mk.position = Vector3(p.x, TerrainField.sample_height(p.x, p.z) + 2.6, p.z)
		if not l["ok"]:
			continue
		var bp := PackedVector3Array()
		var nodes_l: Array = l["nodes"]
		for k in range((l["segs"] as Array).size()):
			var sid: int = l["segs"][k]
			if not sim.roads.segments.has(sid):
				continue
			var sg: Dictionary = sim.roads.segments[sid]
			var poly: PackedVector3Array = sg["poly"]
			var fwd: bool = sg["start_id"] == nodes_l[k]
			for j in range(poly.size()):
				bp.append(poly[j] if fwd else poly[poly.size() - 1 - j])
		if bp.size() >= 2:
			B.add_mesh_node(transit_overlay, "Bus_%d" % l["id"], _strip_mesh(bp, 6.0, 2.2), _line_mat(col, 0.85))
	B.batch(transit_root, 256.0)

func set_transit_overlay(on: bool) -> void:
	transit_overlay.visible = on

func _animate_trains() -> void:
	var t := Time.get_ticks_msec() * 0.001
	for tp in _train_paths:
		var L: float = tp["len"]
		if L < 1.0:
			continue
		var pts: PackedVector3Array = tp["pts"]
		var cum: PackedFloat32Array = tp["cum"]
		for tn in tp["nodes"]:
			# Ping-pong along the line at ~90 km/h (sped up for readability)
			var u: float = fposmod(t * 60.0 / L + float(tn.get_meta("phase")) * 2.0, 2.0)
			var s: float = (u if u <= 1.0 else 2.0 - u) * L
			var i := 1
			while i < cum.size() - 1 and cum[i] < s:
				i += 1
			var a := pts[i - 1]
			var b := pts[i]
			var seg_l := maxf(0.01, cum[i] - cum[i - 1])
			var p := a.lerp(b, clampf((s - cum[i - 1]) / seg_l, 0.0, 1.0))
			var d := Vector3(b.x - a.x, 0, b.z - a.z)
			p.y = maxf(TerrainField.sample_height(p.x, p.z), TerrainField.WATER_LEVEL) + 6.0
			(tn as Node3D).position = p
			if d.length_squared() > 0.01:
				(tn as Node3D).rotation = Vector3(0, atan2(d.x, d.z), 0)

# Transmission lines (송전탑) striding over the hills towards the city's substations
# Transmission lines (송전탑) stride over the hills and end at a substation (변전소) at the edge of the
# built-up area; towers only stand on open ground (never on water, a road, a bridge or a building).
var _deco_lines: Node3D

func _build_power_lines(sim: CitySimulation) -> void:
	_bucket_buildings(sim)
	_line_paths.clear()
	var cx := TerrainField.WORLD_CENTER
	var cz := TerrainField.WORLD_CENTER
	if _deco_lines != null and is_instance_valid(_deco_lines):
		_deco_lines.queue_free()
	var root := Node3D.new()
	root.name = "PowerLines"
	forest_root.add_child(root)
	_deco_lines = root
	tower_spots.clear()
	var wire_st := SurfaceTool.new()
	wire_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var sub_st := SurfaceTool.new()
	sub_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for line in [[Vector2(cx + 3400.0, cz - 3200.0), Vector2(cx + 950.0, cz - 700.0)], [Vector2(cx - 4200.0, cz - 2600.0), Vector2(cx - 1300.0, cz - 650.0)],
			[Vector2(cx + 1500.0, cz + 4200.0), Vector2(cx + 900.0, cz + 900.0)]]:
		var a: Vector2 = line[0]
		var b: Vector2 = line[1]
		_line_paths.append([a, b])
		var dir := Vector3(b.x - a.x, 0, b.y - a.y).normalized()
		var side := Vector3(-dir.z, 0, dir.x)
		var n := maxi(2, int(a.distance_to(b) / 330.0))
		var spots: Array = []
		for i in range(n + 1):
			var nominal := a.lerp(b, float(i) / float(n)) + Vector2(sin(float(i) * 1.7) * 30.0, cos(float(i) * 1.3) * 30.0)
			# stop before the city: the line ends at a substation outside the developed area
			if _near_development(sim, nominal, 160.0):
				break
			var p2 := _free_pylon_spot(sim, nominal, Vector2(dir.x, dir.z), 9.0, 90.0)
			if p2 != Vector2.INF:
				spots.append(p2)
		var bases: Array = []
		var dirs: Array = []
		for p2 in spots:
			var base := Vector3(p2.x, TerrainField.sample_height(p2.x, p2.y), p2.y)
			bases.append(base)
			dirs.append(dir)
			tower_spots.append(base)
			_clear_trees_circle(base, 9.0)
		if not bases.is_empty():
			var tips := _place_towers(root, bases, dirs, 54.0)
			for i in range(1, tips.size()):
				_string_wires_st(wire_st, tips[i - 1], tips[i], 9.0, 0.22)
		if spots.size() >= 2:
			var last: Vector2 = spots[spots.size() - 1]
			var sub := last + Vector2(dir.x, dir.z) * 26.0
			if _pylon_spot_ok(sim, sub, 18.0):
				_build_substation(sub_st, Vector3(sub.x, TerrainField.sample_height(sub.x, sub.y), sub.y), dir)
	_commit_st(root, wire_st, B.mat_granite_dark, "Wires")
	_commit_st(root, sub_st, B.mat_aluminum, "Substations")

# Fast line geometry: towers are instances of one cached tower mesh, wires and pipes are written straight into
# a SurfaceTool (no per-beam nodes to merge), so a re-layout costs a few milliseconds.
var _pylon_cache: Dictionary = {}   # height -> [mesh, local arm tips]

func _pylon_proto(th: float) -> Array:
	if _pylon_cache.has(th):
		return _pylon_cache[th]
	var tmp := Node3D.new()
	var tops: Array = _spawn_pylon(tmp, Vector3.ZERO, Vector3(0, 0, 1), Vector3(1, 0, 0), th)
	B.batch(tmp, 0.0)
	var mesh: Mesh = null
	for c in tmp.find_children("*", "MeshInstance3D", true, false):
		mesh = (c as MeshInstance3D).mesh
		break
	tmp.free()
	_pylon_cache[th] = [mesh, tops]
	return _pylon_cache[th]

# Places towers (one MultiMesh) and returns each tower's world arm tips
func _place_towers(root: Node3D, bases: Array, dirs: Array, th: float) -> Array:
	var proto := _pylon_proto(th)
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = proto[0]
	mm.instance_count = bases.size()
	var out: Array = []
	for i in range(bases.size()):
		var d: Vector3 = dirs[i]
		var sd := Vector3(-d.z, 0, d.x)
		var xf := Transform3D(Basis(sd, Vector3.UP, d), bases[i])
		mm.set_instance_transform(i, xf)
		var tips: Array = []
		for t in proto[1]:
			tips.append(xf * (t as Vector3))
		out.append(tips)
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.material_override = B.mat_aluminum
	root.add_child(mmi)
	return out

static func _st_beam(st: SurfaceTool, a: Vector3, b: Vector3, thick: float) -> void:
	var d := b - a
	if d.length_squared() < 1e-4:
		return
	var f := d.normalized()
	var up := Vector3.UP if absf(f.y) < 0.99 else Vector3.RIGHT
	var x := f.cross(up).normalized() * (thick * 0.5)
	var y := x.cross(f).normalized() * (thick * 0.5)
	var c := [a - x - y, a + x - y, a + x + y, a - x + y, b - x - y, b + x - y, b + x + y, b - x + y]
	for q in [[0, 1, 5, 4], [1, 2, 6, 5], [2, 3, 7, 6], [3, 0, 4, 7], [3, 2, 1, 0], [4, 5, 6, 7]]:
		var n: Vector3 = ((c[q[1]] - c[q[0]]) as Vector3).cross(c[q[2]] - c[q[0]]).normalized()
		for k in [0, 1, 2, 0, 2, 3]:
			st.set_normal(n)
			st.add_vertex(c[q[k]])

static func _st_cuboid(st: SurfaceTool, center: Vector3, size: Vector3, yaw: float) -> void:
	var f := Vector3(sin(yaw), 0, cos(yaw)) * (size.z * 0.5)
	var r := Vector3(cos(yaw), 0, -sin(yaw)) * (size.x * 0.5)
	var u := Vector3(0, size.y * 0.5, 0)
	var c := [center - r - u - f, center + r - u - f, center + r + u - f, center - r + u - f,
		center - r - u + f, center + r - u + f, center + r + u + f, center - r + u + f]
	for q in [[0, 1, 5, 4], [1, 2, 6, 5], [2, 3, 7, 6], [3, 0, 4, 7], [3, 2, 1, 0], [4, 5, 6, 7]]:
		var n: Vector3 = ((c[q[1]] - c[q[0]]) as Vector3).cross(c[q[2]] - c[q[0]]).normalized()
		for k in [0, 1, 2, 0, 2, 3]:
			st.set_normal(n)
			st.add_vertex(c[q[k]])

static func _commit_st(root: Node3D, st: SurfaceTool, mat: Material, name: String) -> void:
	var mi := MeshInstance3D.new()
	mi.name = name
	mi.mesh = st.commit()
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	root.add_child(mi)

# Sagging conductors between two towers' arm tips
static func _string_wires_st(st: SurfaceTool, a_tops: Array, b_tops: Array, sag: float, thick: float) -> void:
	for k in range(mini(a_tops.size(), b_tops.size())):
		var p0: Vector3 = a_tops[k]
		var p1: Vector3 = b_tops[k]
		var last := p0
		for s in range(1, 7):
			var u := float(s) / 6.0
			var cur := p0.lerp(p1, u)
			cur.y -= 4.0 * sag * u * (1.0 - u)
			_st_beam(st, last, cur, thick)
			last = cur

# 변전소: fenced yard with transformers and gantries
func _build_substation(st: SurfaceTool, c: Vector3, dir: Vector3) -> void:
	var yaw := atan2(dir.x, dir.z)
	_st_cuboid(st, c + Vector3(0, 0.15, 0), Vector3(26, 0.3, 22), yaw)
	var right := Vector3(cos(yaw), 0, -sin(yaw))
	var fwd := Vector3(sin(yaw), 0, cos(yaw))
	for k in range(3):
		var p := c + right * (float(k) - 1.0) * 6.0
		_st_cuboid(st, p + Vector3(0, 1.5, 0), Vector3(3.0, 3.0, 4.0), yaw)
		_st_cuboid(st, p + Vector3(0, 6.5, 0) - fwd * 6.0, Vector3(0.4, 13.0, 0.4), yaw)
	_st_cuboid(st, c + Vector3(0, 12.8, 0) - fwd * 6.0, Vector3(16.0, 0.4, 0.4), yaw)
	for s in [-1.0, 1.0]:
		_st_cuboid(st, c + right * s * 13.0 + Vector3(0, 1.1, 0), Vector3(0.12, 2.2, 22), yaw)
		_st_cuboid(st, c + fwd * s * 11.0 + Vector3(0, 1.1, 0), Vector3(26, 2.2, 0.12), yaw)
	_clear_trees_circle(c, 16.0)

# Buildings bucketed on a 64 m grid while towers are being laid (rebuilt per layout pass)
var _tb: Dictionary = {}

func _bucket_buildings(sim: CitySimulation) -> void:
	_tb.clear()
	for b in sim.buildings:
		var k := Vector2i(int(floor(b["pos"].x / 64.0)), int(floor(b["pos"].z / 64.0)))
		if not _tb.has(k):
			_tb[k] = []
		_tb[k].append(b)

func _buildings_near(p: Vector3, r: float) -> Array:
	var out: Array = []
	var k0 := Vector2i(int(floor((p.x - r) / 64.0)), int(floor((p.z - r) / 64.0)))
	var k1 := Vector2i(int(floor((p.x + r) / 64.0)), int(floor((p.z + r) / 64.0)))
	for kx in range(k0.x, k1.x + 1):
		for kz in range(k0.y, k1.y + 1):
			out.append_array(_tb.get(Vector2i(kx, kz), []))
	return out

# Open ground for a tower: dry land, clear of roads (incl. bridges and viaducts) and buildings
func _pylon_spot_ok(sim: CitySimulation, p2: Vector2, clear: float) -> bool:
	var p := Vector3(p2.x, 0, p2.y)
	if TerrainField.is_water(p.x, p.z) or TerrainField.sample_height(p.x, p.z) < TerrainField.WATER_LEVEL + 0.6:
		return false
	var on := sim.roads.nearest_on_segments(p, 45.0)
	if not on.is_empty() and float(on["dist"]) < RoadNetwork.half_total_width(sim.roads.segments[on["seg_id"]]["type"]) + clear:
		return false
	for b in _buildings_near(p, 60.0 + clear):
		var bp: Vector3 = b["pos"]
		var rr: float = maxf(float(b["w"]), float(b["d"])) * 0.72 + clear
		if absf(bp.x - p.x) < rr and absf(bp.z - p.z) < rr and Vector2(bp.x - p.x, bp.z - p.z).length() < rr:
			return false
	return true

# Nearest free spot to `nominal`, searching along the line direction (then sideways) up to `reach` metres
func _free_pylon_spot(sim: CitySimulation, nominal: Vector2, along: Vector2, clear: float, reach: float) -> Vector2:
	var lat := Vector2(-along.y, along.x)
	var d := 0.0
	while d <= reach:
		for cand in [nominal + along * d, nominal - along * d, nominal + lat * d, nominal - lat * d]:
			if _pylon_spot_ok(sim, cand, clear):
				return cand
		d += 8.0
	return Vector2.INF

func _near_development(sim: CitySimulation, p2: Vector2, r: float) -> bool:
	var p := Vector3(p2.x, 0, p2.y)
	if sim.roads.distance_to_roads(p, r) < r:
		# lone highways through the countryside don't count, only streets with buildings near them
		for b in _buildings_near(p, r * 1.5):
			if Vector2(b["pos"].x - p.x, b["pos"].z - p.z).length() < r * 1.5:
				return true
	for b in _buildings_near(p, r):
		if Vector2(b["pos"].x - p.x, b["pos"].z - p.z).length() < r:
			return true
	return false

# Re-lays the towers when a road changes or a building goes up next to a line (at most twice a second)
var tower_spots: Array = []     # every tower placed (profiling / tests)
var _line_paths: Array = []     # [a2, b2] of every transmission line, to test new buildings against
var _util_paths: Array = []     # same for the city's own power lines / water mains
var _lines_dirty: bool = false
var _lines_check: int = 0

func mark_lines_dirty() -> void:
	_lines_dirty = true

func note_building(b: Dictionary) -> void:
	if _lines_dirty:
		return
	var p := Vector2(b["pos"].x, b["pos"].z)
	var r: float = maxf(float(b["w"]), float(b["d"])) * 0.75 + 20.0
	for ln in _line_paths + _util_paths:
		if Geometry2D.get_closest_point_to_segment(p, ln[0], ln[1]).distance_to(p) < r:
			_lines_dirty = true
			return

func refresh_lines_if_needed(sim: CitySimulation) -> void:
	_lines_check += 1
	if not _lines_dirty or _lines_check % 30 != 0:
		return
	_lines_dirty = false
	var t0 := Time.get_ticks_usec()
	_build_power_lines(sim)
	var t1 := Time.get_ticks_usec()
	_util_ver = -1
	refresh_utility(sim)
	if OS.has_environment("MV_PROFILE"):
		print("TOWER_LAYOUT deco=%.1f util=%.1f ms" % [(t1 - t0) / 1000.0, (Time.get_ticks_usec() - t1) / 1000.0])
		var bad := 0
		for p in tower_spots:
			var on := sim.roads.nearest_on_segments(p, 40.0)
			if TerrainField.is_water(p.x, p.z) or not sim.find_building_at(p, 0.5).is_empty() or (not on.is_empty() and float(on["dist"]) < RoadNetwork.half_total_width(sim.roads.segments[on["seg_id"]]["type"]) + 1.0):
				bad += 1
		print("TOWERS total=%d bad=%d" % [tower_spots.size(), bad])

func _spawn_pylon(root: Node3D, base: Vector3, dir: Vector3, side: Vector3, th: float) -> Array:
	if batched_roads:
		B.spawn_box(root, base + Vector3(0, th * 0.5, 0), Vector3(1.1, th, 1.1), 0.0, B.mat_aluminum)
		var out_s: Array = []
		var y := th * 0.82
		B.spawn_beam(root, base - side * 6.5 + Vector3(0, y, 0), base + side * 6.5 + Vector3(0, y, 0), 0.45, B.mat_aluminum)
		out_s.append(base - side * 6.0 + Vector3(0, y - 1.2, 0))
		out_s.append(base + side * 6.0 + Vector3(0, y - 1.2, 0))
		return out_s
	var bw := 4.5
	var tw := 1.2
	var corners := [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]
	var tops_c: Array = []
	for c in corners:
		var bot: Vector3 = base + side * c.x * bw + dir * c.y * bw
		var top: Vector3 = base + side * c.x * tw + dir * c.y * tw + Vector3(0, th, 0)
		B.spawn_beam(root, bot, top, 0.65, B.mat_aluminum)
		tops_c.append(top)
	# Lattice bracing
	for lvl in [0.25, 0.5, 0.75]:
		var w: float = lerpf(bw, tw, lvl)
		var y: float = th * float(lvl)
		for k in range(4):
			var c0: Vector2 = corners[k]
			var c1: Vector2 = corners[(k + 1) % 4]
			B.spawn_beam(root, base + side * c0.x * w + dir * c0.y * w + Vector3(0, y, 0), base + side * c1.x * w + dir * c1.y * w + Vector3(0, y, 0), 0.32, B.mat_aluminum)
	# Three cross-arms carrying the conductors
	var out: Array = []
	for k in range(3):
		var y := th * (0.72 + float(k) * 0.12)
		var arm := 7.5 - float(k) * 1.5
		B.spawn_beam(root, base + side * -arm + Vector3(0, y, 0), base + side * arm + Vector3(0, y, 0), 0.5, B.mat_aluminum)
		out.append(base + side * -arm + Vector3(0, y - 1.6, 0))
		out.append(base + side * arm + Vector3(0, y - 1.6, 0))
	B.spawn_beam(root, base + Vector3(0, th, 0), base + Vector3(0, th + 4.0, 0), 0.2, B.mat_aluminum)
	return out

static func _clear_children(node: Node) -> void:
	for c in node.get_children():
		node.remove_child(c)
		c.queue_free()

# ---------------------------------------------------------------------------
# Traffic routes 3D overlay & vehicle picking (Stage 3)
# ---------------------------------------------------------------------------
func clear_routes() -> void:
	if _route_mesh != null and is_instance_valid(_route_mesh):
		_route_mesh.queue_free()
	_route_mesh = null
	if _sel_ring != null and is_instance_valid(_sel_ring):
		_sel_ring.queue_free()
	_sel_ring = null
	if _dest_ring != null and is_instance_valid(_dest_ring):
		_dest_ring.queue_free()
	_dest_ring = null

func _make_ring_marker(inner_r: float, outer_r: float, col: Color, pos: Vector3) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = inner_r
	tm.outer_radius = outer_r
	tm.rings = 24
	tm.ring_segments = 10
	mi.mesh = tm
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = col
	mat.render_priority = 5
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.position = pos
	add_child(mi)
	return mi

func update_selection_ring(pos: Vector3) -> void:
	if _sel_ring != null and is_instance_valid(_sel_ring) and pos != Vector3.INF:
		_sel_ring.position = Vector3(pos.x, pos.y + 0.35, pos.z)

# Draws a crisp Cities: Skylines-style single-entity path line (NO full-road yellow slab!)
func show_entity_path(pts: PackedVector3Array, col: Color, entity_pos: Vector3, is_ped: bool = false) -> void:
	clear_routes()
	if entity_pos != Vector3.INF:
		var ir := 0.85 if is_ped else 2.2
		var or_ := 1.20 if is_ped else 2.75
		_sel_ring = _make_ring_marker(ir, or_, Color(col.r, col.g, col.b, 0.92), Vector3(entity_pos.x, entity_pos.y + 0.35, entity_pos.z))
	if pts.size() < 2:
		return
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var hw: float = 0.28 if is_ped else 0.50
	var core_hw: float = 0.11 if is_ped else 0.18
	var y_off: float = 0.55 if is_ped else 0.95
	var added := 0
	var outer_c := Color(col.r, col.g, col.b, 0.88)
	var core_c := Color(minf(1.0, col.r + 0.45), minf(1.0, col.g + 0.45), minf(1.0, col.b + 0.45), 0.96)
	for pass_i in range(2):
		var w_now := hw if pass_i == 0 else core_hw
		var y_now := y_off if pass_i == 0 else (y_off + 0.08)
		st.set_color(outer_c if pass_i == 0 else core_c)
		for i in range(pts.size() - 1):
			var a := pts[i]
			var b := pts[i + 1]
			var d := Vector3(b.x - a.x, 0.0, b.z - a.z)
			var l := d.length()
			if l < 0.25:
				continue
			var r := Vector3(-d.z / l, 0.0, d.x / l) * w_now
			var p0 := Vector3(a.x, a.y + y_now, a.z) - r
			var p1 := Vector3(a.x, a.y + y_now, a.z) + r
			var p2 := Vector3(b.x, b.y + y_now, b.z) - r
			var p3 := Vector3(b.x, b.y + y_now, b.z) + r
			st.add_vertex(p0); st.add_vertex(p2); st.add_vertex(p1)
			st.add_vertex(p1); st.add_vertex(p2); st.add_vertex(p3)
			added += 1
	if added > 0:
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.vertex_color_use_as_albedo = true
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		mat.render_priority = 4
		_route_mesh = MeshInstance3D.new()
		_route_mesh.name = "EntityPathLine"
		_route_mesh.mesh = st.commit()
		_route_mesh.material_override = mat
		_route_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(_route_mesh)
		var end_p := pts[pts.size() - 1]
		_dest_ring = _make_ring_marker(1.0 if is_ped else 1.8, 1.55 if is_ped else 2.6, Color(1.0, 0.92, 0.35, 0.90), Vector3(end_p.x, end_p.y + y_off, end_p.z))

# Draws active trip routes (Array of {"kind", "segs", "color"}) as a single batched glowing ribbon mesh
func show_routes(sim: CitySimulation, trips: Array, highlight_seg: int = -1) -> void:
	clear_routes()
	if trips.is_empty() and highlight_seg <= 0:
		return
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var added := 0
	# Deduplicate identical (seg_id, kind) so overlapping routes stay clean & fast (1 draw call)
	var drawn := {}
	var kind_y := {"commute": 2.2, "cargo": 2.5, "bus": 2.8, "service": 3.1, "selected": 2.9}
	var kind_w := {"commute": 1.35, "cargo": 1.45, "bus": 1.55, "service": 1.45, "selected": 1.8}
	var kind_lat := {"commute": -2.4, "cargo": 2.4, "bus": 0.0, "service": 0.8, "selected": 0.0}
	if highlight_seg > 0 and sim.roads.segments.has(highlight_seg):
		var hsg: Dictionary = sim.roads.segments[highlight_seg]
		var hhw: float = RoadNetwork.ROAD_SPECS[hsg["type"]]["asphalt_w"] * 0.56
		added += _add_route_ribbon(st, hsg, hhw, 1.25, 0.0, Color(1.0, 0.96, 0.38, 0.82))
	for tr in trips:
		var kind: String = str(tr.get("kind", "commute"))
		var col: Color = tr.get("color", CitySimulation.ROUTE_COLORS.get(kind, Color(0.22, 0.74, 0.98)))
		var y_off: float = float(kind_y.get(kind, 2.2))
		var hw: float = float(kind_w.get(kind, 1.35))
		var lat: float = float(kind_lat.get(kind, 0.0))
		for sid in tr.get("segs", []):
			var dk := "%d:%s" % [int(sid), kind]
			if drawn.has(dk) or not sim.roads.segments.has(sid):
				continue
			drawn[dk] = true
			var seg: Dictionary = sim.roads.segments[sid]
			var aw: float = float(RoadNetwork.ROAD_SPECS[seg["type"]]["asphalt_w"])
			var clat := clampf(lat, -aw * 0.35, aw * 0.35)
			added += _add_route_ribbon(st, seg, hw, y_off, clat, Color(col.r, col.g, col.b, 0.90))
	if added == 0:
		return
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.vertex_color_use_as_albedo = true
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.render_priority = 4
	_route_mesh = MeshInstance3D.new()
	_route_mesh.name = "RouteOverlay"
	_route_mesh.mesh = st.commit()
	_route_mesh.material_override = mat
	_route_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_route_mesh)

func _add_route_ribbon(st: SurfaceTool, seg: Dictionary, hw: float, y_off: float, lat_off: float, col: Color) -> int:
	var poly: Array = seg["poly"]
	if poly.size() < 2:
		return 0
	var count := 0
	st.set_color(col)
	var step_i := maxi(1, poly.size() / 12)
	var prev: Vector3 = poly[0]
	var n := poly.size()
	var i := step_i
	while true:
		var idx := mini(i, n - 1)
		var cur: Vector3 = poly[idx]
		var d := Vector3(cur.x - prev.x, 0.0, cur.z - prev.z)
		var l := d.length()
		if l > 0.3:
			var rn := Vector3(-d.z / l, 0.0, d.x / l)
			var r := rn * hw
			var lo := rn * lat_off
			var p0 := Vector3(prev.x, prev.y + y_off, prev.z) + lo - r
			var p1 := Vector3(prev.x, prev.y + y_off, prev.z) + lo + r
			var p2 := Vector3(cur.x, cur.y + y_off, cur.z) + lo - r
			var p3 := Vector3(cur.x, cur.y + y_off, cur.z) + lo + r
			st.add_vertex(p0); st.add_vertex(p2); st.add_vertex(p1)
			st.add_vertex(p1); st.add_vertex(p2); st.add_vertex(p3)
			count += 1
		prev = cur
		if idx >= n - 1:
			break
		i += step_i
	return count

func vehicle_visual_pos(sim: CitySimulation, vid: int) -> Vector3:
	if _veh_vis.has(vid):
		return (_veh_vis[vid] as Array)[0]
	var v := sim.find_vehicle(vid)
	return v["pos"] if not v.is_empty() else Vector3.INF

func find_pedestrian(pid: int) -> Dictionary:
	for p in _peds:
		if int(p.get("id", -1)) == pid:
			return p
	return {}

# Ray-vs-sphere picking against visible sidewalk pedestrians
func pick_pedestrian(ray_origin: Vector3, ray_dir: Vector3, max_dist: float = 540.0) -> Dictionary:
	if _peds.is_empty():
		return {}
	var best: Dictionary = {}
	var best_t := max_dist
	for p in _peds:
		var wp: Vector3 = p.get("wpos", Vector3.INF)
		if wp == Vector3.INF:
			continue
		var center := wp + Vector3(0.0, 0.95, 0.0)
		var oc := center - ray_origin
		var proj := oc.dot(ray_dir)
		if proj < 1.5 or proj > best_t:
			continue
		var r := 2.0 + proj * 0.013
		var d2 := oc.length_squared() - proj * proj
		if d2 <= r * r:
			best_t = proj
			best = p
	return best

# Ray-vs-sphere picking against live vehicles (uses smoothed rendered positions)
func pick_vehicle(sim: CitySimulation, ray_origin: Vector3, ray_dir: Vector3, max_dist: float = 1600.0) -> Dictionary:
	var best: Dictionary = {}
	var best_t := max_dist
	var lists: Array = [sim.buses, sim.fleet.units, sim.vehicles]
	for arr in lists:
		for v in arr:
			var vid: int = int(v["id"])
			var p: Vector3 = (_veh_vis[vid] as Array)[0] if _veh_vis.has(vid) else (v["pos"] as Vector3)
			p.y += 1.4
			var oc := p - ray_origin
			var proj := oc.dot(ray_dir)
			if proj < 2.0 or proj > best_t:
				continue
			# Slightly larger pick sphere at mid distance so moving cars are easy to click
			var base_r := 6.5 if (v.has("bus_line") or v.get("is_truck", false) or v.has("svc")) else 4.8
			var r := base_r + proj * 0.008
			var d2 := oc.length_squared() - proj * proj
			if d2 <= r * r:
				best_t = proj
				best = v
	return best

# ---------------------------------------------------------------------------
# City Simulator 3D Overlays: Diff Heatmap, OD Desire Lines & Isochrone
# ---------------------------------------------------------------------------
var _od_mi: MeshInstance3D
var _iso_mi: MeshInstance3D

func _sim_overlay_mat(alpha: float = 0.85, no_depth: bool = false) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.vertex_color_use_as_albedo = true
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.no_depth_test = no_depth
	m.albedo_color = Color(1, 1, 1, alpha)
	return m

func clear_sim_overlays(sim: CitySimulation = null) -> void:
	if _od_mi != null:
		_od_mi.visible = false
	if _iso_mi != null:
		_iso_mi.visible = false
	if terrain_mat != null and _info_mode == "none":
		terrain_mat.set_shader_parameter("overlay_strength", 0.0)
	elif sim != null and _info_mode != "none":
		set_infoview(_info_mode, sim)

func set_diff_overlay(diff_data: Dictionary) -> void:
	if terrain_mat == null or _overlay_img == null:
		return
	var cells: Dictionary = diff_data.get("cells", {})
	if cells.is_empty():
		if _info_mode == "none":
			terrain_mat.set_shader_parameter("overlay_strength", 0.0)
		return
	var res := CitySimulation.MAP_RES
	_overlay_img.fill(Color(0, 0, 0, 0))
	for g_v in cells.keys():
		var g: Vector2i = g_v
		var v: float = clampf(float(cells[g_v]), -1.0, 1.0)
		var mag := absf(v)
		var base_c := Color(0.16, 0.88, 0.44) if v > 0.0 else Color(0.96, 0.24, 0.22)
		for dx in range(-1, 2):
			for dz in range(-1, 2):
				var nx := g.x + dx
				var nz := g.y + dz
				if nx < 0 or nx >= res or nz < 0 or nz >= res:
					continue
				var fall := 1.0 if (dx == 0 and dz == 0) else 0.55
				var col := Color(base_c.r, base_c.g, base_c.b, clampf(mag * 0.88 * fall, 0.14, 0.86))
				var old := _overlay_img.get_pixel(nx, nz)
				if col.a > old.a:
					_overlay_img.set_pixel(nx, nz, col)
	_overlay_tex.update(_overlay_img)
	terrain_mat.set_shader_parameter("overlay_tex", _overlay_tex)
	terrain_mat.set_shader_parameter("overlay_strength", 1.0)

func set_od_overlay(od_result: Dictionary) -> void:
	if _od_mi == null:
		_od_mi = MeshInstance3D.new()
		_od_mi.name = "SimODDesireLines"
		_od_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(_od_mi)
	var flows: Array = od_result.get("flows", [])
	if flows.is_empty():
		_od_mi.visible = false
		return
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var max_n := mini(24, flows.size())
	var top_vol := maxf(1.0, float((flows[0] as Dictionary).get("total", 1)))
	for i in range(max_n):
		var fl: Dictionary = flows[i]
		var a: Vector3 = fl["from_pos"]
		var b: Vector3 = fl["to_pos"]
		var dist := Vector2(b.x - a.x, b.z - a.z).length()
		if dist < 40.0:
			continue
		var frac := clampf(float(fl["total"]) / top_vol, 0.15, 1.0)
		var tr_sh: float = clampf(float(fl.get("transit_share", 0.0)), 0.0, 1.0)
		# Color: amber-orange (car-heavy) -> vibrant cyan-emerald (transit-heavy)
		var col := Color(0.98, 0.44, 0.16, 0.90).lerp(Color(0.14, 0.88, 0.96, 0.92), tr_sh)
		var hw := 3.5 + frac * 11.0
		var apex := 32.0 + minf(dist * 0.22, 180.0) + frac * 28.0
		var dir2 := Vector2(b.x - a.x, b.z - a.z).normalized()
		var right := Vector3(-dir2.y, 0.0, dir2.x) * hw
		var steps := 14
		var prev := Vector3.ZERO
		for s in range(steps + 1):
			var t := float(s) / float(steps)
			var p := a.lerp(b, t)
			p.y = maxf(p.y, TerrainField.sample_height(p.x, p.z)) + 8.0 + 4.0 * t * (1.0 - t) * apex
			if s > 0:
				st.set_color(col)
				st.add_vertex(prev - right); st.add_vertex(p - right); st.add_vertex(prev + right)
				st.add_vertex(prev + right); st.add_vertex(p - right); st.add_vertex(p + right)
			prev = p
	# Zone centroid discs
	for z in od_result.get("zones", []):
		var zp: Vector3 = z["pos"]
		var cy := TerrainField.sample_height(zp.x, zp.z) + 10.0
		var r := 18.0 + clampf(float(int(z["pop"]) + int(z["jobs"])) / 4000.0, 0.0, 26.0)
		var c := Color(0.28, 0.84, 1.0, 0.95)
		st.set_color(c)
		for k in range(12):
			var a0 := float(k) / 12.0 * TAU
			var a1 := float(k + 1) / 12.0 * TAU
			st.add_vertex(Vector3(zp.x, cy, zp.z))
			st.add_vertex(Vector3(zp.x + cos(a0) * r, cy, zp.z + sin(a0) * r))
			st.add_vertex(Vector3(zp.x + cos(a1) * r, cy, zp.z + sin(a1) * r))
	_od_mi.mesh = st.commit()
	_od_mi.material_override = _sim_overlay_mat(0.92, false)
	_od_mi.visible = true

func set_isochrone_overlay(iso: Dictionary) -> void:
	if _iso_mi == null:
		_iso_mi = MeshInstance3D.new()
		_iso_mi.name = "SimIsochroneOverlay"
		_iso_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(_iso_mi)
	if not bool(iso.get("ok", false)):
		_iso_mi.visible = false
		return
	var poly: Array = iso.get("polygon", [])
	var origin: Vector3 = iso["origin"]
	if poly.size() < 3:
		_iso_mi.visible = false
		return
	var mode := str(iso.get("mode", "transit"))
	var base_c := Color(0.18, 0.88, 0.56) if mode == "walk" else (Color(0.20, 0.72, 1.0) if mode == "transit" else Color(1.0, 0.66, 0.20))
	var fill_c := Color(base_c.r, base_c.g, base_c.b, 0.30)
	var edge_c := Color(base_c.r, base_c.g, base_c.b, 0.95)
	var center := Vector3(origin.x, origin.y + 3.2, origin.z)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n := poly.size()
	for i in range(n):
		var p0: Vector3 = poly[i]
		var p1: Vector3 = poly[(i + 1) % n]
		p0.y = maxf(p0.y, TerrainField.sample_height(p0.x, p0.z) + 2.6)
		p1.y = maxf(p1.y, TerrainField.sample_height(p1.x, p1.z) + 2.6)
		# Translucent coverage fan
		st.set_color(fill_c)
		st.add_vertex(center); st.add_vertex(p0); st.add_vertex(p1)
		# Bright perimeter ribbon
		var d := Vector3(p1.x - p0.x, 0.0, p1.z - p0.z)
		var l := d.length()
		if l > 0.2:
			var rn := Vector3(-d.z / l, 0.0, d.x / l) * 3.8
			var q0 := p0 + Vector3(0, 1.0, 0)
			var q1 := p1 + Vector3(0, 1.0, 0)
			st.set_color(edge_c)
			st.add_vertex(q0 - rn); st.add_vertex(q1 - rn); st.add_vertex(q0 + rn)
			st.add_vertex(q0 + rn); st.add_vertex(q1 - rn); st.add_vertex(q1 + rn)
	# Vertical beacon spire at clicked origin
	var top := center + Vector3(0, 88.0, 0)
	for k in range(4):
		var a0 := float(k) * PI * 0.5
		var a1 := float(k + 1) * PI * 0.5
		var b0 := center + Vector3(cos(a0) * 6.0, 0, sin(a0) * 6.0)
		var b1 := center + Vector3(cos(a1) * 6.0, 0, sin(a1) * 6.0)
		st.set_color(Color(1.0, 0.96, 0.45, 0.95))
		st.add_vertex(b0); st.add_vertex(b1); st.add_vertex(top)
	_iso_mi.mesh = st.commit()
	_iso_mi.material_override = _sim_overlay_mat(0.95, false)
	_iso_mi.visible = true

var gis_mode: bool = false

func set_gis_mode(on: bool, sim: CitySimulation = null) -> void:
	gis_mode = on
	for n in [buildings_root, bshadow_root, forest_root, landscape_root, icons_root, transit_root]:
		if n != null:
			n.visible = not on
	if on:
		for k in _veh_mm.keys():
			(_veh_mm[k] as MultiMesh).visible_instance_count = 0
		if _ped_mm != null:
			_ped_mm.visible_instance_count = 0
		if sim != null:
			set_zones_visible(true, sim)
			set_traffic_overlay(true, sim)
			set_transit_overlay(true)
	else:
		if sim != null:
			set_zones_visible(_info_mode == "zoning" or _zones_visible, sim)
			set_traffic_overlay(_info_mode == "traffic", sim)
			set_transit_overlay(_info_mode == "transit" or map_mode)

