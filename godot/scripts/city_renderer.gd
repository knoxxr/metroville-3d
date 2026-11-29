class_name CityRenderer
extends Node3D

const MAX_VEHICLES: int = 240

var B: BuildingBuilder
var roads_root: Node3D
var buildings_root: Node3D
var forest_root: Node3D
var icons_root: Node3D
var terrain_mat: ShaderMaterial

var vehicles_body_mm: MultiMeshInstance3D
var vehicles_cabin_mm: MultiMeshInstance3D
var vehicles_wheels_mm: MultiMeshInstance3D
var vehicles_head_mm: MultiMeshInstance3D
var vehicles_tail_mm: MultiMeshInstance3D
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

func _ready() -> void:
	B = BuildingBuilder.new()
	roads_root = Node3D.new(); roads_root.name = "RoadsRoot"; add_child(roads_root)
	buildings_root = Node3D.new(); buildings_root.name = "BuildingsRoot"; add_child(buildings_root)
	forest_root = Node3D.new(); forest_root.name = "ForestRoot"; add_child(forest_root)
	icons_root = Node3D.new(); icons_root.name = "ProblemIcons"; add_child(icons_root)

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

	_init_vehicle_multimeshes()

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

func set_night_factor(night_val: float) -> void:
	B.set_night_factor(night_val)

func set_traffic_overlay(enabled: bool, sim: CitySimulation) -> void:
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
	_clear_children(roads_root)
	_clear_children(buildings_root)
	_clear_children(icons_root)
	_clear_children(forest_root)
	_bnodes.clear()
	_icons.clear()
	_rotors.clear()
	_road_mesh_entries.clear()
	_hover_target = null
	_build_all_roads(sim.roads)
	_build_valley_forest(sim)
	for b in sim.buildings:
		add_building(b)
	_zones_version = -1
	refresh_zones(sim)
	sync_vehicles(sim)

func rebuild_roads(sim: CitySimulation) -> void:
	_hover_target = null
	_clear_children(roads_root)
	_road_mesh_entries.clear()
	_build_all_roads(sim.roads)
	for seg in sim.roads.segments.values():
		var hw: float = RoadNetwork.half_total_width(seg["type"]) + 3.0
		for p in seg["poly"]:
			_clear_trees_circle(p, hw)
	if _info_mode == "traffic":
		set_traffic_overlay(true, sim)

func add_building(b: Dictionary) -> void:
	remove_building(b["id"])
	var node := B.build_building(b)
	buildings_root.add_child(node)
	_bnodes[b["id"]] = node
	var rotor = node.get_meta("rotor") if node.has_meta("rotor") else null
	if rotor != null:
		_rotors[b["id"]] = rotor
	_clear_trees_circle(b["pos"], Vector2(b["w"], b["d"]).length() * 0.5 + 2.0)
	_update_icon(b)
	if _info_mode != "none":
		_apply_building_overlay(b)

func update_building(b: Dictionary) -> void:
	add_building(b)

func remove_building(bid: int) -> void:
	if _bnodes.has(bid):
		var n: Node3D = _bnodes[bid]
		if _hover_target != null and is_instance_valid(_hover_target) and n.is_ancestor_of(_hover_target):
			_hover_target = null
		n.queue_free()
		_bnodes.erase(bid)
	_rotors.erase(bid)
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
	if b["status"] == "abandoned":
		kind = "abandoned"
	else:
		var probs: Array = b.get("problems", [])
		if not b["has_power"]: kind = "power"
		elif not b["has_water"]: kind = "water"
		elif probs.has("goods"): kind = "goods"
		elif probs.has("pollution"): kind = "pollution"
	if kind == "":
		if _icons.has(bid):
			(_icons[bid] as Node).queue_free()
			_icons.erase(bid)
		return
	var sp: Sprite3D
	if _icons.has(bid):
		sp = _icons[bid]
	else:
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
		set_infoview(_info_mode, sim)

func clear_hover(sim: CitySimulation) -> void:
	if _hover_target != null and is_instance_valid(_hover_target):
		_hover_target.material_overlay = null
	_hover_target = null
	if _info_mode != "none":
		set_infoview(_info_mode, sim)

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
const SVC_TYPES := {
	"fire": ["fire"], "police": ["police"], "health": ["hospital"], "edu": ["school", "university"], "park": ["park", "landmark"]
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
			return Color(0.40, 0.84, 0.40) if b["has_power"] else Color(0.95, 0.24, 0.20)
		"water":
			if spec["wat"] > 0.0: return Color(0.25, 0.85, 0.95)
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
			if b["zoned"]:
				for z in ZoneGrid.ZONE_INFO.keys():
					if ZoneGrid.ZONE_INFO[z]["btype"] == b["type"]:
						return ZoneGrid.ZONE_INFO[z]["color"]
			return neutral
		"pollution":
			return Color(0.62, 0.44, 0.18) if b["type"] == "ind" else neutral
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
	for b in sim.buildings:
		_apply_building_overlay(b)
	set_traffic_overlay(mode == "traffic", sim)
	set_zones_visible(mode == "zoning" or _zones_visible and mode == "none" and zone_mmi.visible, sim)
	if terrain_mat != null:
		if mode == "none":
			terrain_mat.set_shader_parameter("overlay_strength", 0.0)
		else:
			_paint_overlay(mode, sim)
			terrain_mat.set_shader_parameter("overlay_tex", _overlay_tex)
			terrain_mat.set_shader_parameter("overlay_strength", 1.0)

func _paint_overlay(mode: String, sim: CitySimulation) -> void:
	var res := CitySimulation.MAP_RES
	var near := PackedByteArray()
	near.resize(res * res)
	for c in sim.zones.cells.values():
		near[CitySimulation.map_index(c["pos"].x, c["pos"].z)] = 1
	for b in sim.buildings:
		near[CitySimulation.map_index(b["pos"].x, b["pos"].z)] = 1
	var near2 := near.duplicate()
	for z in range(1, res - 1):
		for x in range(1, res - 1):
			if near[z * res + x] == 1:
				for dz in [-1, 0, 1]:
					for dx in [-1, 0, 1]:
						near2[(z + dz) * res + x + dx] = 1
	var key := ""
	match mode:
		"landvalue": key = "lv"
		"pollution": key = "poll"
		"fire", "police", "health", "edu", "park": key = mode
	for z in range(res):
		for x in range(res):
			var i := z * res + x
			var col := Color(0, 0, 0, 0)
			if key != "":
				var v: float = sim.maps[key][i]
				if key == "lv":
					col = _ramp(v / 80.0)
					col.a = 0.72 if near2[i] == 1 else 0.0
				elif key == "poll":
					col = Color(0.55, 0.36, 0.12)
					col.a = clampf(v, 0.0, 1.0) * 0.9
				else:
					col = SVC_COLORS[key]
					col.a = clampf(v, 0.0, 1.0) * 0.78
			_overlay_img.set_pixel(x, z, col)
	_overlay_tex.update(_overlay_img)

func refresh_infoview(sim: CitySimulation) -> void:
	if _info_mode == "none":
		return
	for b in sim.buildings:
		_apply_building_overlay(b)
	if _info_mode == "traffic":
		set_traffic_overlay(true, sim)

func refresh_icons(sim: CitySimulation) -> void:
	for b in sim.buildings:
		_update_icon(b)

func get_info_mode() -> String:
	return _info_mode

# ---------------------------------------------------------------------------
# Vehicles
# ---------------------------------------------------------------------------
func sync_vehicles(sim: CitySimulation) -> void:
	if vehicles_body_mm == null:
		return
	var count: int = mini(sim.vehicles.size(), MAX_VEHICLES)
	vehicles_body_mm.multimesh.visible_instance_count = count
	vehicles_cabin_mm.multimesh.visible_instance_count = count
	vehicles_wheels_mm.multimesh.visible_instance_count = count * 4
	vehicles_head_mm.multimesh.visible_instance_count = count * 2
	vehicles_tail_mm.multimesh.visible_instance_count = count * 2

	for i in range(count):
		var v: Dictionary = sim.vehicles[i]
		var pos: Vector3 = v["pos"]
		var dir: Vector3 = v["dir"]
		if dir.length_squared() < 1e-4:
			dir = Vector3.FORWARD
		dir = dir.normalized()
		var yaw: float = atan2(dir.x, dir.z)
		var is_truck: bool = v["is_truck"]
		var basis := Basis(Vector3.UP, yaw)
		var right := basis.x

		var b_scale := Vector3(2.25, 1.05, 6.4) if is_truck else Vector3(1.88, 0.78, 4.35)
		var b_pos := pos + Vector3(0.0, 0.34 + b_scale.y * 0.5, 0.0)
		vehicles_body_mm.multimesh.set_instance_transform(i, Transform3D(basis.scaled(b_scale), b_pos))
		vehicles_body_mm.multimesh.set_instance_color(i, CAR_PALETTE[v["color_idx"] % CAR_PALETTE.size()])

		if is_truck:
			var c_scale := Vector3(2.30, 1.95, 4.45)
			var c_pos := pos - dir * 0.85 + Vector3(0.0, 1.20 + c_scale.y * 0.5, 0.0)
			vehicles_cabin_mm.multimesh.set_instance_transform(i, Transform3D(basis.scaled(c_scale), c_pos))
			vehicles_cabin_mm.multimesh.set_instance_color(i, Color(0.92, 0.94, 0.96))
		else:
			var c_scale := Vector3(1.56, 0.62, 2.18)
			var c_pos := pos - dir * 0.18 + Vector3(0.0, 1.05 + c_scale.y * 0.45, 0.0)
			vehicles_cabin_mm.multimesh.set_instance_transform(i, Transform3D(basis.scaled(c_scale), c_pos))
			vehicles_cabin_mm.multimesh.set_instance_color(i, Color(0.11, 0.16, 0.24))

		var w_lat: float = 1.08 if is_truck else 0.90
		var w_fwd: float = 2.05 if is_truck else 1.32
		var w_rad: float = 0.44 if is_truck else 0.34
		var w_basis := (basis * Basis(Vector3.FORWARD, PI * 0.5)).scaled(Vector3(w_rad * 2.0, 0.28, w_rad * 2.0))
		var w_idx := i * 4
		vehicles_wheels_mm.multimesh.set_instance_transform(w_idx + 0, Transform3D(w_basis, pos + dir * w_fwd + right * w_lat + Vector3(0, w_rad, 0)))
		vehicles_wheels_mm.multimesh.set_instance_transform(w_idx + 1, Transform3D(w_basis, pos + dir * w_fwd - right * w_lat + Vector3(0, w_rad, 0)))
		vehicles_wheels_mm.multimesh.set_instance_transform(w_idx + 2, Transform3D(w_basis, pos - dir * w_fwd + right * w_lat + Vector3(0, w_rad, 0)))
		vehicles_wheels_mm.multimesh.set_instance_transform(w_idx + 3, Transform3D(w_basis, pos - dir * w_fwd - right * w_lat + Vector3(0, w_rad, 0)))

		var l_lat: float = 0.78 if is_truck else 0.64
		var front_z: float = b_scale.z * 0.505
		var light_y: float = 0.78 if is_truck else 0.68
		var l_basis := basis.scaled(Vector3(0.34, 0.20, 0.14))
		var l_idx := i * 2
		vehicles_head_mm.multimesh.set_instance_transform(l_idx + 0, Transform3D(l_basis, pos + dir * front_z + right * l_lat + Vector3(0, light_y, 0)))
		vehicles_head_mm.multimesh.set_instance_transform(l_idx + 1, Transform3D(l_basis, pos + dir * front_z - right * l_lat + Vector3(0, light_y, 0)))
		vehicles_tail_mm.multimesh.set_instance_transform(l_idx + 0, Transform3D(l_basis, pos - dir * front_z + right * l_lat + Vector3(0, light_y, 0)))
		vehicles_tail_mm.multimesh.set_instance_transform(l_idx + 1, Transform3D(l_basis, pos - dir * front_z - right * l_lat + Vector3(0, light_y, 0)))

# ---------------------------------------------------------------------------
# Forest
# ---------------------------------------------------------------------------
func _build_valley_forest(sim: CitySimulation) -> void:
	_tree_layers.clear()
	_tree_groups.clear()
	_tree_buckets.clear()
	var rng := RandomNumberGenerator.new()
	rng.seed = 9091
	# Building occupancy buckets for quick rejection
	var bbk: Dictionary = {}
	for b in sim.buildings:
		var k := Vector2i(int(b["pos"].x / 64.0), int(b["pos"].z / 64.0))
		if not bbk.has(k): bbk[k] = []
		bbk[k].append(b)

	var chunk := 1024.0
	var groups: Dictionary = {}   # "species:cx:cz" -> {"xfs": [], "cols": []}
	var placed := 0
	var attempts := 0
	while placed < 7200 and attempts < 30000:
		attempts += 1
		var x := rng.randf_range(160.0, TerrainField.WORLD_SIZE - 160.0)
		var z := rng.randf_range(160.0, TerrainField.WORLD_SIZE - 420.0)
		var y := TerrainField.sample_height(x, z)
		if y < TerrainField.WATER_LEVEL + 1.4 or y > 122.0:
			continue
		var grove_n := sin(x * 0.0042) * cos(z * 0.0045) + sin((x + z) * 0.008) * 0.5 + sin(x * 0.019 + z * 0.013) * 0.3
		if grove_n < -0.15 and y < 40.0:
			continue
		var dcen := Vector2(x - TerrainField.WORLD_CENTER, z - TerrainField.WORLD_CENTER).length()
		if dcen < 560.0 and grove_n < 0.35:
			continue
		var p := Vector3(x, y, z)
		if not sim.zones.query_radius(p, 9.0).is_empty():
			continue
		if not sim.roads.nearest_on_segments(p, 17.0).is_empty():
			continue
		var blocked := false
		var bk := Vector2i(int(x / 64.0), int(z / 64.0))
		for dz in [-1, 0, 1]:
			for dx in [-1, 0, 1]:
				for b in bbk.get(bk + Vector2i(dx, dz), []):
					if Vector2(b["pos"].x - x, b["pos"].z - z).length() < Vector2(b["w"], b["d"]).length() * 0.5 + 3.0:
						blocked = true
		if blocked:
			continue
		var sc := rng.randf_range(0.85, 1.75)
		var b_xf := Basis(Vector3.UP, rng.randf_range(0.0, TAU)) * Basis(Vector3.RIGHT, rng.randf_range(-0.04, 0.04))
		var xf := Transform3D(b_xf.scaled(Vector3(sc, sc * rng.randf_range(0.9, 1.18), sc)), Vector3(x, y - 0.35, z))
		var is_pine := y > 34.0 or rng.randf() < 0.55
		var key := "%s:%d:%d" % ["p" if is_pine else "o", int(x / chunk), int(z / chunk)]
		if not groups.has(key):
			groups[key] = {"pine": is_pine, "xfs": [] as Array[Transform3D], "cols": [] as Array[Color]}
		groups[key]["xfs"].append(xf)
		groups[key]["cols"].append(PINE_PALETTE[rng.randi() % PINE_PALETTE.size()] if is_pine else OAK_PALETTE[rng.randi() % OAK_PALETTE.size()])
		placed += 1

	var trunk_p := B.make_cyl(0.30, 0.55, 4.6)
	var trunk_o := B.make_cyl(0.36, 0.62, 5.0)
	var cone1 := B.make_cone(3.9, 5.8); cone1.radial_segments = 9
	var cone2 := B.make_cone(3.0, 5.0); cone2.radial_segments = 9
	var cone3 := B.make_cone(2.0, 4.4); cone3.radial_segments = 8
	var sp_main := SphereMesh.new(); sp_main.radius = 3.5; sp_main.height = 5.6; sp_main.radial_segments = 12; sp_main.rings = 7
	var sp_sub := SphereMesh.new(); sp_sub.radius = 2.5; sp_sub.height = 4.0; sp_sub.radial_segments = 10; sp_sub.rings = 6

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
		if g["pine"]:
			_add_tree_layer(gi, trunk_p, B.mat_trunk, g, Vector3(0, 2.3, 0), 0.0, false)
			_add_tree_layer(gi, cone1, B.mat_pine, g, Vector3(0, 5.2, 0), 0.0, true)
			_add_tree_layer(gi, cone2, B.mat_pine, g, Vector3(0.12, 8.2, -0.1), 0.7, true)
			_add_tree_layer(gi, cone3, B.mat_pine, g, Vector3(-0.1, 10.9, 0.1), 1.4, true)
		else:
			_add_tree_layer(gi, trunk_o, B.mat_trunk, g, Vector3(0, 2.5, 0), 0.0, false)
			_add_tree_layer(gi, sp_main, B.mat_oak, g, Vector3(0, 7.0, 0), 0.0, true)
			_add_tree_layer(gi, sp_sub, B.mat_oak, g, Vector3(1.9, 6.1, 1.1), 0.0, true)
			_add_tree_layer(gi, sp_sub, B.mat_oak, g, Vector3(-1.7, 6.4, -1.2), 0.0, true)

func _add_tree_layer(gi: int, mesh: Mesh, mat: Material, g: Dictionary, local_off: Vector3, twist_y: float, colored: bool) -> void:
	var xfs: Array = g["xfs"]
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = colored
	mm.mesh = mesh
	mm.instance_count = xfs.size()
	var twist_b := Basis(Vector3.UP, twist_y)
	for i in range(xfs.size()):
		var xf: Transform3D = xfs[i]
		xf.origin += xf.basis * local_off
		if absf(twist_y) > 0.01:
			xf.basis = xf.basis * twist_b
		mm.set_instance_transform(i, xf)
		if colored:
			mm.set_instance_color(i, g["cols"][i])
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.material_override = mat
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

func _build_all_roads(net: RoadNetwork) -> void:
	var node_trim: Dictionary = {}
	var node_max_w: Dictionary = {}
	var node_has_sidewalk: Dictionary = {}
	for node in net.nodes.values():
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
			node_trim[nid] = max_w * 0.56 + 1.8
		elif deg == 2:
			node_trim[nid] = max_w * 0.42
		else:
			node_trim[nid] = 0.0

	for seg in net.segments.values():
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

		var slices: int = clampi(int(ceil(trimmed_len / 4.0)), 8, 56)
		var base_mat: ShaderMaterial = B.mat_road_2 if seg["type"] == 0 else (B.mat_road_4 if seg["type"] == 1 else B.mat_road_6)
		var seg_mat: ShaderMaterial = base_mat.duplicate()
		seg_mat.set_shader_parameter("seg_length", trimmed_len)
		seg_mat.set_shader_parameter("has_start_xwalk", 1.0 if (start_deg >= 3 and spec["sidewalks"]) else 0.0)
		seg_mat.set_shader_parameter("has_end_xwalk", 1.0 if (end_deg >= 3 and spec["sidewalks"]) else 0.0)

		var asph_mesh := _extrude_ribbon(net, seg, slices, -spec["asphalt_w"] * 0.5, spec["asphalt_w"] * 0.5, 0.16, 0.55, t_start, t_end)
		var road_node := B.add_mesh_node(roads_root, "Road_%d" % seg["id"], asph_mesh, seg_mat)
		road_node.set_meta("keep", true)
		_road_mesh_entries.append({"seg_id": seg["id"], "mat": seg_mat, "node": road_node})

		if spec["sidewalks"]:
			var hw: float = spec["asphalt_w"] * 0.5
			var outer: float = hw + spec["sidewalk_w"]
			B.add_mesh_node(roads_root, "WalkR_%d" % seg["id"], _extrude_ribbon(net, seg, slices, hw, outer, 0.32, 0.70, t_start, t_end), B.mat_sidewalk)
			B.add_mesh_node(roads_root, "WalkL_%d" % seg["id"], _extrude_ribbon(net, seg, slices, -outer, -hw, 0.32, 0.70, t_start, t_end), B.mat_sidewalk)

		if seg["is_bridge"]:
			_build_suspension_bridge(net, seg, spec)
		elif spec["sidewalks"]:
			_build_streetlamps(net, seg, spec, t_start, t_end)

	# Clean unmarked weathered-asphalt intersection aprons + curbs + detailed 3-color traffic signal poles
	for node in net.nodes.values():
		var deg: int = node["segments"].size()
		if deg < 2:
			continue
		var nid: int = node["id"]
		var apron_r: float = node_trim[nid] + 1.4

		var j_mat: ShaderMaterial = B.mat_junction
		var cyl := CylinderMesh.new()
		cyl.top_radius = apron_r
		cyl.bottom_radius = apron_r + 0.5
		cyl.height = 0.52
		cyl.radial_segments = 28
		var pad := B.add_mesh_node(roads_root, "Junction_%d" % nid, cyl, j_mat)
		pad.position = Vector3(node["pos"].x, maxf(node["pos"].y, TerrainField.sample_height(node["pos"].x, node["pos"].z)) - 0.115, node["pos"].z)

		if deg >= 3 and node_has_sidewalk[nid]:
			var curb_cyl := CylinderMesh.new()
			curb_cyl.top_radius = apron_r + 3.2
			curb_cyl.bottom_radius = apron_r + 3.8
			curb_cyl.height = 0.44
			curb_cyl.radial_segments = 28
			var curb_pad := B.add_mesh_node(roads_root, "JunctionCurb_%d" % nid, curb_cyl, B.mat_sidewalk)
			curb_pad.position = Vector3(pad.position.x, pad.position.y - 0.10, pad.position.z)

			# Detailed 3-Light Cantilever Traffic Signal Poles on diagonal corners
			var corner: float = apron_r + 1.15
			for sgn in [1.0, -1.0]:
				var pole_pos := Vector3(pad.position.x + corner * 0.72 * sgn, pad.position.y + 0.25, pad.position.z + corner * 0.72 * sgn)
				var mast := B.make_cyl(0.14, 0.22, 6.8)
				var mn := B.add_mesh_node(roads_root, "SigMast", mast, B.mat_roof_dark)
				mn.position = pole_pos + Vector3(0, 3.4, 0)
				B.spawn_box(roads_root, pole_pos + Vector3(-1.7 * sgn, 6.55, 0), Vector3(3.5, 0.20, 0.20), 0.0, B.mat_roof_dark)
				# 3-aspect vertical signal head (Red / Amber / Green lenses inside dark housing!)
				var hx: float = pole_pos.x - 2.6 * float(sgn)
				B.spawn_box(roads_root, Vector3(hx, pole_pos.y + 6.05, pole_pos.z), Vector3(0.42, 1.15, 0.34), 0.0, B.mat_granite_dark)
				B.spawn_box(roads_root, Vector3(hx, pole_pos.y + 6.38, pole_pos.z), Vector3(0.24, 0.22, 0.38), 0.0, B.mat_signal_red)
				B.spawn_box(roads_root, Vector3(hx, pole_pos.y + 6.05, pole_pos.z), Vector3(0.24, 0.22, 0.38), 0.0, B.mat_signal_amber)
				B.spawn_box(roads_root, Vector3(hx, pole_pos.y + 5.72, pole_pos.z), Vector3(0.24, 0.22, 0.38), 0.0, B.mat_signal_green)
				# Pedestrian walk indicator box lower on the pole
				B.spawn_box(roads_root, pole_pos + Vector3(0, 3.1, 0), Vector3(0.32, 0.48, 0.36), 0.0, B.mat_granite_dark)

	B.batch(roads_root, 256.0)

func _extrude_ribbon(net: RoadNetwork, seg: Dictionary, slices: int, off_l: float, off_r: float, top_y: float, skirt_d: float, t_start: float = 0.0, t_end: float = 1.0) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var dist_acc := 0.0
	var prev_c := Vector3.ZERO
	var ring_p: Array[Array] = []

	for i in range(slices + 1):
		var t: float = lerpf(t_start, t_end, float(i) / float(slices))
		var c: Vector3 = net.sample_pos(seg, t)
		if not seg["is_bridge"]:
			c.y = maxf(c.y, TerrainField.sample_height(c.x, c.z) + 0.16)
		var r: Vector3 = net.sample_right(seg, t)
		if i > 0:
			dist_acc += prev_c.distance_to(c)
		prev_c = c
		var p_l := c + r * off_l + Vector3(0, top_y, 0)
		var p_r := c + r * off_r + Vector3(0, top_y, 0)
		var p_lb := p_l - Vector3(0, skirt_d, 0)
		var p_rb := p_r - Vector3(0, skirt_d, 0)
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
	var count := maxi(1, int(floor(usable_len / 28.0)))
	var side_off: float = spec["asphalt_w"] * 0.5 + spec["sidewalk_w"] * 0.58
	var is_four: bool = (seg["type"] == RoadNetwork.RoadType.FOUR_LANE)

	for i in range(1, count):
		var t := lerpf(t_start, t_end, float(i) / float(count))
		var c := net.sample_pos(seg, t)
		c.y = maxf(c.y, TerrainField.sample_height(c.x, c.z) + 0.30)
		var r := net.sample_right(seg, t)
		var tan_v := net.sample_tangent(seg, t)
		var yaw := atan2(tan_v.x, tan_v.z)

		_spawn_arched_lamp(c + r * side_off, -r, yaw)
		if is_four:
			_spawn_arched_lamp(c - r * side_off, r, yaw)

		# Neat Boulevard Street Trees tucked neatly between lamps on 4-lane avenues!
		if is_four and i % 2 == 1:
			var tp := c + r * (side_off + 0.75)
			_spawn_street_tree(tp)
			_spawn_street_tree(c - r * (side_off + 0.75))

func _spawn_arched_lamp(base_pos: Vector3, inward: Vector3, yaw: float) -> void:
	var pole := B.make_cyl(0.09, 0.16, 7.4)
	var pn := B.add_mesh_node(roads_root, "LampPole", pole, B.mat_aluminum)
	pn.position = base_pos + Vector3(0, 3.7, 0)
	B.spawn_box(roads_root, base_pos + Vector3(0, 0.4, 0), Vector3(0.42, 0.8, 0.42), yaw, B.mat_granite_dark)
	B.spawn_beam(roads_root, base_pos + Vector3(0, 7.25, 0), base_pos + Vector3(0, 7.65, 0) + inward * 1.9, 0.14, B.mat_aluminum)
	B.spawn_box(roads_root, base_pos + Vector3(0, 7.55, 0) + inward * 1.95, Vector3(0.55, 0.18, 0.90), yaw, B.mat_lamp_glow)

func _spawn_street_tree(pos: Vector3) -> void:
	B.spawn_box(roads_root, pos + Vector3(0, 0.18, 0), Vector3(1.5, 0.32, 1.5), 0.0, B.mat_granite_dark)
	var tr := B.add_mesh_node(roads_root, "StTreeTrk", B.make_cyl(0.14, 0.22, 2.4), B.mat_trunk)
	tr.position = pos + Vector3(0, 1.2, 0)
	var sp := SphereMesh.new(); sp.radius = 1.65; sp.height = 2.9; sp.radial_segments = 10; sp.rings = 6
	var cn := B.add_mesh_node(roads_root, "StTreeCan", sp, B.mat_street_tree_fol)
	cn.position = pos + Vector3(0, 3.3, 0)

func _init_vehicle_multimeshes() -> void:
	# 1. Painted Metallic Vehicle Chassis
	var body_mm := MultiMesh.new()
	body_mm.transform_format = MultiMesh.TRANSFORM_3D
	body_mm.use_colors = true
	body_mm.mesh = BoxMesh.new()
	body_mm.instance_count = 240
	body_mm.visible_instance_count = 0
	vehicles_body_mm = MultiMeshInstance3D.new()
	vehicles_body_mm.multimesh = body_mm
	var car_mat := StandardMaterial3D.new()
	car_mat.vertex_color_use_as_albedo = true
	car_mat.metallic = 0.58
	car_mat.roughness = 0.20
	vehicles_body_mm.material_override = car_mat
	add_child(vehicles_body_mm)

	# 2. Reflective Tinted Glass Cabins / White Cargo Containers
	var cab_mm := MultiMesh.new()
	cab_mm.transform_format = MultiMesh.TRANSFORM_3D
	cab_mm.use_colors = true
	cab_mm.mesh = BoxMesh.new()
	cab_mm.instance_count = 240
	cab_mm.visible_instance_count = 0
	vehicles_cabin_mm = MultiMeshInstance3D.new()
	vehicles_cabin_mm.multimesh = cab_mm
	var glass_mat := StandardMaterial3D.new()
	glass_mat.vertex_color_use_as_albedo = true
	glass_mat.metallic = 0.52
	glass_mat.roughness = 0.16
	vehicles_cabin_mm.material_override = glass_mat
	add_child(vehicles_cabin_mm)

	# 3. Four Rubber Tires per Vehicle (640 instances!)
	var wheel_mm := MultiMesh.new()
	wheel_mm.transform_format = MultiMesh.TRANSFORM_3D
	var w_cyl := CylinderMesh.new(); w_cyl.top_radius = 0.5; w_cyl.bottom_radius = 0.5; w_cyl.height = 1.0; w_cyl.radial_segments = 10
	wheel_mm.mesh = w_cyl
	wheel_mm.instance_count = 960
	wheel_mm.visible_instance_count = 0
	vehicles_wheels_mm = MultiMeshInstance3D.new()
	vehicles_wheels_mm.multimesh = wheel_mm
	vehicles_wheels_mm.material_override = B.std_mat(Color(0.08, 0.09, 0.10), 0.88, 0.08)
	add_child(vehicles_wheels_mm)

	# 4. Warm-White Glowing Headlights
	var head_mm := MultiMesh.new()
	head_mm.transform_format = MultiMesh.TRANSFORM_3D
	head_mm.mesh = BoxMesh.new()
	head_mm.instance_count = 480
	head_mm.visible_instance_count = 0
	vehicles_head_mm = MultiMeshInstance3D.new()
	vehicles_head_mm.multimesh = head_mm
	var h_mat := B.std_mat(Color(1.0, 0.96, 0.82), 0.15, 0.0)
	h_mat.emission_enabled = true; h_mat.emission = Color(1.0, 0.95, 0.78); h_mat.emission_energy_multiplier = 2.4
	vehicles_head_mm.material_override = h_mat
	vehicles_head_mm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(vehicles_head_mm)

	# 5. Ruby-Red Glowing Taillights
	var tail_mm := MultiMesh.new()
	tail_mm.transform_format = MultiMesh.TRANSFORM_3D
	tail_mm.mesh = BoxMesh.new()
	tail_mm.instance_count = 480
	tail_mm.visible_instance_count = 0
	vehicles_tail_mm = MultiMeshInstance3D.new()
	vehicles_tail_mm.multimesh = tail_mm
	var t_mat := B.std_mat(Color(0.95, 0.12, 0.12), 0.18, 0.0)
	t_mat.emission_enabled = true; t_mat.emission = Color(1.0, 0.12, 0.10); t_mat.emission_energy_multiplier = 2.2
	vehicles_tail_mm.material_override = t_mat
	vehicles_tail_mm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(vehicles_tail_mm)


static func _clear_children(node: Node) -> void:
	for c in node.get_children():
		node.remove_child(c)
		c.queue_free()
