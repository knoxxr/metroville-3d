class_name SaveSystem
extends RefCounted

# Versioned, gzip-compressed JSON save files in user://saves/.
# Header fields: game version (GameVersion), save_format (GameVersion.SAVE_FORMAT) and terrain_version.
# Older save formats are upgraded step by step in migrate(); saves from a newer format are refused.

const DIR := "user://saves"
const EXT := ".mvsave"
const SLOTS := ["slot1", "slot2", "slot3"]
const QUICK := "quick"
const AUTO := "autosave"

static func path_for(slot: String) -> String:
	if slot.contains("://"):
		return slot          # a full path (the baked real-city snapshots in res://data/maps/)
	return "%s/%s%s" % [DIR, slot, EXT]

static func save(sim: CitySimulation, slot: String, extra: Dictionary = {}) -> String:
	DirAccess.make_dir_recursive_absolute(path_for(slot).get_base_dir())
	var data := {
		"game": "Metroville3D",
		"version": GameVersion.string(),
		"save_format": GameVersion.SAVE_FORMAT,
		"terrain_version": TerrainField.TERRAIN_VERSION,
		"map": TerrainField.map_id,
		"saved_at": int(Time.get_unix_time_from_system()),
		"meta": {
			"city": sim.state["city_name"], "population": sim.state["population"], "day": sim.state["day"],
			"treasury": sim.state["treasury"], "mode": sim.state["mode"]
		},
		"sim": sim.to_dict(),
		"extra": extra
	}
	var f := FileAccess.open_compressed(path_for(slot), FileAccess.WRITE, FileAccess.COMPRESSION_GZIP)
	if f == null:
		return "저장 실패: %s" % error_string(FileAccess.get_open_error())
	f.store_string(JSON.stringify(data))
	f.close()
	return ""

static func read(slot: String) -> Dictionary:
	if not FileAccess.file_exists(path_for(slot)):
		return {}
	var f := FileAccess.open_compressed(path_for(slot), FileAccess.READ, FileAccess.COMPRESSION_GZIP)
	if f == null:
		return {}
	var txt := f.get_as_text()
	f.close()
	var parsed = JSON.parse_string(txt)
	return parsed if parsed is Dictionary else {}

static func info(slot: String) -> Dictionary:
	var d := read(slot)
	if d.is_empty():
		return {}
	var m: Dictionary = d.get("meta", {})
	m["version"] = d.get("version", "?")
	m["save_format"] = int(d.get("save_format", 0))
	m["saved_at"] = int(d.get("saved_at", 0))
	m["map"] = str(d.get("map", "default"))
	return m

# Returns "" on success or an error message. `extra` (camera etc.) is returned via out_extra.
static func load_into(sim: CitySimulation, slot: String, out_extra: Dictionary) -> String:
	var d := read(slot)
	if d.is_empty():
		return "세이브 파일이 없거나 손상되었습니다"
	if d.get("game", "") != "Metroville3D":
		return "Metroville 3D 세이브 파일이 아닙니다"
	var fmt := int(d.get("save_format", 0))
	if fmt > GameVersion.SAVE_FORMAT:
		return "더 새로운 버전(v%s)에서 저장된 파일입니다. 게임을 업데이트하세요" % d.get("version", "?")
	var smap := str(d.get("map", "default"))
	if smap != TerrainField.map_id:
		return "MAP:" + smap   # the caller switches terrain (scene reload) and loads again
	d = migrate(d)
	sim.load_dict(d.get("sim", {}))
	out_extra.merge(d.get("extra", {}), true)
	if int(d.get("terrain_version", TerrainField.TERRAIN_VERSION)) != TerrainField.TERRAIN_VERSION:
		return "OK_TERRAIN"   # loaded, but the terrain changed since this save
	return ""

# Step-wise upgrades: add `if fmt == N: ...; fmt = N + 1` blocks when SAVE_FORMAT increases.
static func migrate(d: Dictionary) -> Dictionary:
	var fmt := int(d.get("save_format", 0))
	if fmt == 0:
		# pre-release saves had no format field; nothing to transform
		fmt = 1
	if fmt == 1:
		# v1.2: road segments gain an elevation field (index 12) and the city gains transit lines.
		# Missing values default to "at grade" / "no lines" in the loaders, so only the
		# renamed zone colours/semantics change (zone ids are unchanged).
		var sim: Dictionary = d.get("sim", {})
		if not sim.has("metro_lines"):
			sim["metro_lines"] = []
		if not sim.has("bus_lines"):
			sim["bus_lines"] = []
		d["sim"] = sim
		fmt = 2
	if fmt == 2:
		# v1.3: calendar, demographics, housing market, environment and building ages.
		# New state keys fall back to defaults; building construction dates are spread out
		# in CitySimulation.load_dict() so older cities have redevelopment candidates.
		fmt = 3
	if fmt == 3:
		# v1.4: policies and scenario progress live in the state dictionary (defaults: none / free play)
		fmt = 4
	if fmt == 4:
		# v1.8: bank loans (state), districts ("districts" block) and utility networks; all default to empty
		fmt = 5
	d["save_format"] = fmt
	return d

static func delete(slot: String) -> void:
	if FileAccess.file_exists(path_for(slot)):
		DirAccess.remove_absolute(path_for(slot))
