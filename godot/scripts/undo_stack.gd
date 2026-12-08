class_name UndoStack
extends RefCounted

# 실행 취소 (Ctrl+Z): every player action records just the part of the city it can touch — the road
# segments & junctions, buildings and zone cells inside its area (plus the utility lines when asked) —
# before it runs. Undo removes what the action created and puts the recorded pieces back with their
# original ids, then refunds (or takes back) the money the action moved. Work is proportional to the
# area touched, never to the city size, so it stays instant on 30k-segment real-city maps.

const MAX_STEPS := 20

# Emitted when an action that changed the city is recorded (label, created road pieces, created buildings)
signal committed(label: String, new_segs: int, new_blds: int)

var sim: CitySimulation
var steps: Array = []          # oldest first
var _cur: Dictionary = {}      # open transaction (empty = none)

func _init(s: CitySimulation) -> void:
	sim = s

func clear() -> void:
	steps.clear()
	_cur = {}

func can_undo() -> bool:
	return not steps.is_empty()

func last_label() -> String:
	return str(steps[steps.size() - 1]["label"]) if not steps.is_empty() else ""

func is_open() -> bool:
	return not _cur.is_empty()

# Opens a transaction (an already open one is committed first). util: also snapshot the utility lines.
func begin(label: String, util: bool = false) -> void:
	if not _cur.is_empty():
		commit()
	_cur = {"label": label, "segs": {}, "nodes": {}, "blds": {}, "cells": {}, "cost": 0,
		"seg0": sim.roads._next_seg_id, "b0": sim._next_b_id, "util": sim.util.to_dict() if util else null,
		"util_v": sim.util.lines_version}

# Records everything inside rect (x/z) that this transaction has not recorded yet
func capture(rect: Rect2) -> void:
	if _cur.is_empty():
		return
	var segs: Dictionary = _cur["segs"]
	var nodes: Dictionary = _cur["nodes"]
	var net := sim.roads
	for seg in net.segments_near(rect):
		var sid: int = seg["id"]
		if segs.has(sid) or not rect.intersects(seg["aabb"]):
			continue
		segs[sid] = RoadNetwork.seg_record(seg)
		for nid in [seg["start_id"], seg["end_id"]]:
			if not nodes.has(nid) and net.nodes.has(nid):
				nodes[nid] = RoadNetwork.node_record(net.nodes[nid])
	var c := rect.get_center()
	var r := rect.size.length() * 0.5
	var blds: Dictionary = _cur["blds"]
	var grown := rect.grow(40.0)
	for b in sim.buildings_near(Vector3(c.x, 0.0, c.y), r + 60.0):
		var bid: int = b["id"]
		if blds.has(bid) or not grown.has_point(Vector2(b["pos"].x, b["pos"].z)):
			continue
		var cp: Dictionary = b.duplicate(true)
		cp.erase("cells")
		blds[bid] = cp
	var cells: Dictionary = _cur["cells"]
	for cid in sim.zones.query_radius(Vector3(c.x, 0.0, c.y), r + 12.0):
		var cell: Dictionary = sim.zones.cells[cid]
		var k := _cell_key(cell["pos"])
		if not cells.has(k):
			cells[k] = [cell["pos"], int(cell["zone"])]

# Runs fn inside the open transaction after recording rect; tracks the money it moved
func act(rect: Rect2, fn: Callable) -> Variant:
	capture(rect)
	var t0 := int(sim.state["treasury"])
	var res: Variant = fn.call()
	if not _cur.is_empty():
		_cur["cost"] = int(_cur["cost"]) + t0 - int(sim.state["treasury"])
	return res

# One-shot action: begin + act + commit
func single(label: String, rect: Rect2, fn: Callable, util: bool = false) -> Variant:
	begin(label, util)
	var res: Variant = act(rect, fn)
	commit()
	return res

func cancel() -> void:
	_cur = {}

# Closes the transaction; it is kept only if the action actually changed something
func commit() -> void:
	if _cur.is_empty():
		return
	var t := _cur
	_cur = {}
	var new_segs: Array = []
	for sid in range(int(t["seg0"]), sim.roads._next_seg_id):
		if sim.roads.segments.has(sid):
			new_segs.append(sid)
	var new_blds: Array = []
	for bid in range(int(t["b0"]), sim._next_b_id):
		if sim._b_index.has(bid):
			new_blds.append(bid)
	t["new_segs"] = new_segs
	t["new_blds"] = new_blds
	if not _changed(t):
		return
	steps.append(t)
	while steps.size() > MAX_STEPS:
		steps.pop_front()
	committed.emit(str(t["label"]), (t["new_segs"] as Array).size(), (t["new_blds"] as Array).size())

func _changed(t: Dictionary) -> bool:
	if not (t["new_segs"] as Array).is_empty() or not (t["new_blds"] as Array).is_empty() or int(t["cost"]) != 0:
		return true
	if t["util"] != null and sim.util.lines_version != int(t["util_v"]):
		return true
	var net := sim.roads
	for rec in (t["segs"] as Dictionary).values():
		var sg: Dictionary = net.segments.get(rec["id"], {})
		if sg.is_empty() or int(sg["type"]) != int(rec["type"]) or int(sg.get("oneway", 0)) != int(rec["oneway"]):
			return true
	for rec in (t["nodes"] as Dictionary).values():
		if net.nodes.has(rec["id"]) and net.signal_mode(rec["id"]) != int(rec["sig_mode"]):
			return true
	for bid in (t["blds"] as Dictionary).keys():
		if not sim._b_index.has(bid):
			return true
		var cur_b: Dictionary = sim._b_index[bid]
		var rec_b: Dictionary = t["blds"][bid]
		if (cur_b["pos"] as Vector3).distance_squared_to(rec_b["pos"] as Vector3) > 0.01 or absf(float(cur_b["yaw"]) - float(rec_b["yaw"])) > 0.001:
			return true
	for rec in (t["cells"] as Dictionary).values():
		var c := sim.zones.cell_at(rec[0])
		if not c.is_empty() and int(c["zone"]) != int(rec[1]):
			return true
	return false

static func _cell_key(p: Vector3) -> Vector2i:
	return Vector2i(int(round(p.x * 4.0)), int(round(p.z * 4.0)))

# Reverts the most recent action. Returns its label ("" when there was nothing to undo).
func undo() -> String:
	if not _cur.is_empty():
		commit()
	if steps.is_empty():
		return ""
	var t: Dictionary = steps.pop_back()
	var net := sim.roads
	# 1. buildings the action created
	for bid in t["new_blds"]:
		if sim._b_index.has(bid):
			sim._remove_building(bid, true)
	# 2. road pieces the action created
	var road_dirty := false
	for sid in t["new_segs"]:
		if net.segments.has(sid):
			sim.zones.remove_segment_cells([sid])
			net.remove_segment(sid)
			road_dirty = true
	# 3. recorded road pieces: put back the ones that are gone, reset the type / one-way of the rest
	var touched_nodes: Array = []
	var changed: Array = []
	for rec in (t["segs"] as Dictionary).values():
		var sid: int = rec["id"]
		if net.segments.has(sid):
			var sg: Dictionary = net.segments[sid]
			if int(sg["type"]) != int(rec["type"]):
				sg["type"] = rec["type"]
				changed.append(sid)
				road_dirty = true
			if int(sg.get("oneway", 0)) != int(rec["oneway"]):
				net.set_oneway(sid, int(rec["oneway"]))
				road_dirty = true
			continue
		for nid in [rec["start_id"], rec["end_id"]]:
			var nrec: Dictionary = (t["nodes"] as Dictionary).get(nid, {})
			if not net.nodes.has(nid) and not nrec.is_empty():
				net.restore_node(nrec)
		if not net.restore_segment(rec).is_empty():
			changed.append(sid)
			road_dirty = true
			touched_nodes.append(rec["start_id"])
			touched_nodes.append(rec["end_id"])
	# 4. junction signal modes
	for nrec in (t["nodes"] as Dictionary).values():
		var nid: int = nrec["id"]
		if net.nodes.has(nid) and net.signal_mode(nid) != int(nrec["sig_mode"]):
			net.set_signal_mode(nid, int(nrec["sig_mode"]))
			road_dirty = true
	net.refresh_ramps(touched_nodes)
	var roads_changed := road_dirty
	if road_dirty:
		# regenerate the zoning strips along every recorded road (a removed road may have cut through a
		# neighbour's strip) and refresh traffic, buses & maps
		var others: Array = []
		for sid in (t["segs"] as Dictionary).keys():
			if net.segments.has(sid) and not changed.has(sid):
				others.append(sid)
		var saved := sim.zones.remove_segment_cells(others)
		for sid in others:
			sim.zones.generate_for_segment(net, net.segments[sid])
		sim.zones.restore_zones(saved)
		sim._reclaim_near(saved)
		sim._sig_q.clear()
		sim._after_road_change(changed, [])
	# 5. recorded buildings that are gone or relocated
	for bid in (t["blds"] as Dictionary).keys():
		var rec_b: Dictionary = t["blds"][bid]
		if sim._b_index.has(bid):
			var cur_b: Dictionary = sim._b_index[bid]
			if (cur_b["pos"] as Vector3).distance_squared_to(rec_b["pos"] as Vector3) > 0.01 or absf(float(cur_b["yaw"]) - float(rec_b["yaw"])) > 0.001:
				sim._move_building_record(cur_b, rec_b["pos"], float(rec_b["yaw"]))
			continue
		var b: Dictionary = rec_b.duplicate(true)
		b["problems"] = [] as Array[String]
		sim._register(b)
		var pad := 0.0 if b["zoned"] else 2.0
		b["cells"] = sim.zones.claim_rect(bid, b["pos"], b["yaw"], float(b["w"]) + pad, float(b["d"]) + pad)
		sim.building_added.emit(b)
	# 6. zone colours
	for rec in (t["cells"] as Dictionary).values():
		var c := sim.zones.cell_at(rec[0])
		if not c.is_empty() and int(c["zone"]) != int(rec[1]):
			sim.zones.set_cell_zone(c, int(rec[1]))
	sim.zones.version += 1
	# 7. utility lines
	if t["util"] != null and sim.util.lines_version != int(t["util_v"]):
		sim.util.from_dict(t["util"])
		sim.utility_changed.emit()
	# 8. money
	sim.state["treasury"] = int(sim.state["treasury"]) + int(t["cost"])
	sim._maps_dirty = true
	sim._instant_tick()
	sim.zones_changed.emit()
	if roads_changed:
		sim.roads_changed.emit()
	return str(t["label"])
