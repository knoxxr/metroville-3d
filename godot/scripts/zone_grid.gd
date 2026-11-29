class_name ZoneGrid
extends RefCounted

# Road-side zoning cells (8m x 8m, up to 4 rows deep) generated automatically along every
# zonable road segment — the core of district-style growth city builders.

enum Zone { NONE = 0, RES_LOW = 1, RES_HIGH = 2, COM_LOW = 3, COM_HIGH = 4, OFFICE = 5, IND = 6 }

const CELL: float = 8.0
const DEPTH: int = 4
const END_CLEAR: float = 9.0
const BUCKET: float = 32.0

const ZONE_INFO := {
	Zone.RES_LOW:  {"name": "저밀도 주거", "btype": "res_low",  "color": Color(0.36, 0.86, 0.36), "fw": [2], "fd": [2]},
	Zone.RES_HIGH: {"name": "고밀도 주거", "btype": "res_high", "color": Color(0.10, 0.62, 0.22), "fw": [2, 3], "fd": [3, 3]},
	Zone.COM_LOW:  {"name": "저밀도 상업", "btype": "com_low",  "color": Color(0.36, 0.62, 1.00), "fw": [2], "fd": [2]},
	Zone.COM_HIGH: {"name": "고밀도 상업", "btype": "com_high", "color": Color(0.12, 0.34, 0.86), "fw": [3, 2], "fd": [3, 3]},
	Zone.OFFICE:   {"name": "업무 지구",   "btype": "office",   "color": Color(0.32, 0.86, 0.92), "fw": [3], "fd": [3]},
	Zone.IND:      {"name": "산업 지구",   "btype": "ind",      "color": Color(0.96, 0.74, 0.16), "fw": [3, 2], "fd": [4, 3]}
}

var cells: Dictionary = {}       # id -> cell dict
var seg_cells: Dictionary = {}   # seg_id -> Array[int]
var key_index: Dictionary = {}   # "seg:side:col:row" -> id
var _buckets: Dictionary = {}    # Vector2i -> Array[int]
var _next_id: int = 1
var version: int = 0

func clear() -> void:
	cells.clear()
	seg_cells.clear()
	key_index.clear()
	_buckets.clear()
	_next_id = 1
	version += 1

static func _bkey(x: float, z: float) -> Vector2i:
	return Vector2i(int(floor(x / BUCKET)), int(floor(z / BUCKET)))

static func cell_key(seg_id: int, side: int, col: int, row: int) -> String:
	return "%d:%d:%d:%d" % [seg_id, side, col, row]

func query_radius(pos: Vector3, r: float) -> Array[int]:
	var out: Array[int] = []
	var b0 := _bkey(pos.x - r, pos.z - r)
	var b1 := _bkey(pos.x + r, pos.z + r)
	var r2 := r * r
	for bx in range(b0.x, b1.x + 1):
		for bz in range(b0.y, b1.y + 1):
			var k := Vector2i(bx, bz)
			if not _buckets.has(k):
				continue
			for cid in _buckets[k]:
				var c: Dictionary = cells[cid]
				var p: Vector3 = c["pos"]
				if (p.x - pos.x) * (p.x - pos.x) + (p.z - pos.z) * (p.z - pos.z) <= r2:
					out.append(cid)
	return out

func cell_at(pos: Vector3) -> Dictionary:
	var best: Dictionary = {}
	var best_d := CELL * 0.75
	for cid in query_radius(pos, CELL):
		var c: Dictionary = cells[cid]
		var d := Vector2(c["pos"].x - pos.x, c["pos"].z - pos.z).length()
		if d < best_d:
			best_d = d
			best = c
	return best

func _insert(c: Dictionary) -> void:
	cells[c["id"]] = c
	var k := _bkey(c["pos"].x, c["pos"].z)
	if not _buckets.has(k):
		_buckets[k] = []
	_buckets[k].append(c["id"])
	key_index[cell_key(c["seg_id"], c["side"], c["col"], c["row"])] = c["id"]
	if not seg_cells.has(c["seg_id"]):
		seg_cells[c["seg_id"]] = []
	seg_cells[c["seg_id"]].append(c["id"])

func _erase(cid: int) -> void:
	if not cells.has(cid):
		return
	var c: Dictionary = cells[cid]
	var k := _bkey(c["pos"].x, c["pos"].z)
	if _buckets.has(k):
		_buckets[k].erase(cid)
	key_index.erase(cell_key(c["seg_id"], c["side"], c["col"], c["row"]))
	if seg_cells.has(c["seg_id"]):
		seg_cells[c["seg_id"]].erase(cid)
	cells.erase(cid)

# Removes cells of the given segments; returns [{pos, zone, bid}] so zoning can be restored afterwards.
func remove_segment_cells(seg_ids: Array) -> Array:
	var saved: Array = []
	for sid in seg_ids:
		if not seg_cells.has(sid):
			continue
		for cid in seg_cells[sid].duplicate():
			var c: Dictionary = cells[cid]
			saved.append({"pos": c["pos"], "zone": c["zone"], "bid": c["bid"]})
			_erase(cid)
		seg_cells.erase(sid)
	version += 1
	return saved

func _road_clear(net: RoadNetwork, pos: Vector3, own_seg: int) -> bool:
	var p2 := Vector2(pos.x, pos.z)
	for seg in net.segments_near(Rect2(p2 - Vector2(40, 40), Vector2(80, 80))):
		var hw: float = RoadNetwork.half_total_width(seg["type"]) + CELL * 0.5 - 0.6
		var bb: Rect2 = seg["aabb"]
		if not bb.grow(hw).has_point(p2):
			continue
		var poly: PackedVector3Array = seg["poly"]
		for i in range(poly.size() - 1):
			var a := Vector2(poly[i].x, poly[i].z)
			var b := Vector2(poly[i + 1].x, poly[i + 1].z)
			var ab := b - a
			var l2 := ab.length_squared()
			var u := 0.0 if l2 < 1e-6 else clampf((p2 - a).dot(ab) / l2, 0.0, 1.0)
			if (a + ab * u).distance_to(p2) < hw:
				return false
	return true

func _spot_free(pos: Vector3, min_d: float) -> bool:
	for cid in query_radius(pos, min_d):
		return false
	return true

func generate_for_segment(net: RoadNetwork, seg: Dictionary) -> void:
	var spec: Dictionary = RoadNetwork.ROAD_SPECS[seg["type"]]
	if not spec["zoning"] or seg["is_bridge"]:
		return
	var length: float = seg["length"]
	var usable: float = length - END_CLEAR * 2.0
	var cols: int = int(floor(usable / CELL))
	if cols < 1:
		return
	var start_d: float = (length - float(cols) * CELL) * 0.5 + CELL * 0.5
	var off0: float = RoadNetwork.half_total_width(seg["type"]) + CELL * 0.5 + 0.4
	for col in range(cols):
		var t := net.t_at_distance(seg, start_d + float(col) * CELL)
		var center := net.sample_pos(seg, t)
		var tan_v := net.sample_tangent(seg, t)
		var right := Vector3(-tan_v.z, 0.0, tan_v.x).normalized()
		for side in [1, -1]:
			for row in range(DEPTH):
				var p: Vector3 = center + right * float(side) * (off0 + float(row) * CELL)
				var gy := TerrainField.sample_height(p.x, p.z)
				if gy < TerrainField.WATER_LEVEL + 0.8:
					break
				# steep slopes cannot be zoned
				var slope := absf(TerrainField.sample_height(p.x + 4.0, p.z) - TerrainField.sample_height(p.x - 4.0, p.z)) \
					+ absf(TerrainField.sample_height(p.x, p.z + 4.0) - TerrainField.sample_height(p.x, p.z - 4.0))
				if slope > 5.5:
					break
				p.y = gy
				if not _spot_free(p, CELL * 0.74):
					break
				if not _road_clear(net, p, seg["id"]):
					break
				var front: Vector3 = -right * float(side)
				var c := {
					"id": _next_id,
					"pos": p,
					"yaw": atan2(front.x, front.z),
					"dir": tan_v,
					"seg_id": seg["id"],
					"side": side,
					"col": col,
					"row": row,
					"zone": Zone.NONE,
					"bid": -1
				}
				_next_id += 1
				_insert(c)
	version += 1

# Removes cells (from any segment) which now collide with the given road segments. Returns removed cell infos.
func invalidate_near_segments(net: RoadNetwork, seg_ids: Array) -> Array:
	var removed: Array = []
	for sid in seg_ids:
		if not net.segments.has(sid):
			continue
		var seg: Dictionary = net.segments[sid]
		var bb: Rect2 = seg["aabb"]
		var hw: float = RoadNetwork.half_total_width(seg["type"]) + CELL
		var center := Vector3(bb.get_center().x, 0.0, bb.get_center().y)
		var r := bb.size.length() * 0.5 + hw
		for cid in query_radius(center, r):
			if not cells.has(cid):
				continue
			var c: Dictionary = cells[cid]
			if c["seg_id"] == sid:
				continue
			if not _road_clear(net, c["pos"], c["seg_id"]):
				removed.append({"pos": c["pos"], "zone": c["zone"], "bid": c["bid"]})
				# also remove deeper rows behind it
				for rr in range(c["row"] + 1, DEPTH):
					var k := cell_key(c["seg_id"], c["side"], c["col"], rr)
					if key_index.has(k):
						var dc: Dictionary = cells[key_index[k]]
						removed.append({"pos": dc["pos"], "zone": dc["zone"], "bid": dc["bid"]})
						_erase(key_index[k])
				_erase(cid)
	version += 1
	return removed

func restore_zones(saved: Array) -> void:
	for s in saved:
		if s["zone"] == Zone.NONE:
			continue
		var c := cell_at(s["pos"])
		if not c.is_empty() and c["zone"] == Zone.NONE:
			c["zone"] = s["zone"]
	version += 1

func paint(pos: Vector3, radius: float, zone: int, only_empty_or_same: bool = false) -> Array[int]:
	var changed_bids: Array[int] = []
	for cid in query_radius(pos, radius):
		var c: Dictionary = cells[cid]
		if c["zone"] == zone:
			continue
		if c["bid"] > 0:
			# Re-zoning an occupied cell evicts the building (handled by the simulation)
			if only_empty_or_same:
				continue
			if not changed_bids.has(c["bid"]):
				changed_bids.append(c["bid"])
		c["zone"] = zone
	version += 1
	return changed_bids

# Flood-fill an entire road-side block (same segment & side)
func fill_block(pos: Vector3, zone: int) -> Array[int]:
	var changed_bids: Array[int] = []
	var start := cell_at(pos)
	if start.is_empty():
		return changed_bids
	for cid in seg_cells.get(start["seg_id"], []):
		var c: Dictionary = cells[cid]
		if c["side"] != start["side"]:
			continue
		if c["bid"] > 0 and c["zone"] != zone and not changed_bids.has(c["bid"]):
			changed_bids.append(c["bid"])
		c["zone"] = zone
	version += 1
	return changed_bids

func get_cell(seg_id: int, side: int, col: int, row: int) -> Dictionary:
	var k := cell_key(seg_id, side, col, row)
	if key_index.has(k):
		return cells[key_index[k]]
	return {}

# Finds a free W x D footprint whose front-left cell is `c` (row 0). Returns the cell list or [].
func footprint_from(c: Dictionary, fw: int, fd: int) -> Array:
	var out: Array = []
	if c["row"] != 0:
		return out
	for i in range(fw):
		for j in range(fd):
			var cc := get_cell(c["seg_id"], c["side"], c["col"] + i, j)
			if cc.is_empty() or cc["zone"] != c["zone"] or cc["bid"] > 0:
				return []
			out.append(cc)
	return out

func release_building(bid: int) -> void:
	for c in cells.values():
		if c["bid"] == bid:
			c["bid"] = -1
	version += 1

# Marks every cell whose center falls inside the oriented building rectangle as occupied
func claim_rect(bid: int, pos: Vector3, yaw: float, w: float, d: float) -> Array[int]:
	var ids: Array[int] = []
	var r := Vector2(w, d).length() * 0.5 + 1.0
	var cs := cos(-yaw)
	var sn := sin(-yaw)
	for cid in query_radius(pos, r):
		var c: Dictionary = cells[cid]
		var dx: float = c["pos"].x - pos.x
		var dz: float = c["pos"].z - pos.z
		var lx := dx * cs + dz * sn
		var lz := -dx * sn + dz * cs
		if absf(lx) < w * 0.5 - 0.5 and absf(lz) < d * 0.5 - 0.5:
			c["bid"] = bid
			ids.append(cid)
	version += 1
	return ids
