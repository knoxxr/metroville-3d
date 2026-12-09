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
const IMPORT_SLOT := "imported"
const CODE_PREFIX := "MV3D1:"

static func path_for(slot: String) -> String:
	if slot.contains("://"):
		return slot          # a full path (the baked real-city snapshots in res://data/maps/)
	return "%s/%s%s" % [DIR, slot, EXT]

static func _build_payload(sim: CitySimulation, extra: Dictionary = {}) -> Dictionary:
	return {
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

static func _write_payload_to_path(abs_path: String, data: Dictionary) -> String:
	DirAccess.make_dir_recursive_absolute(abs_path.get_base_dir())
	var f := FileAccess.open_compressed(abs_path, FileAccess.WRITE, FileAccess.COMPRESSION_GZIP)
	if f == null:
		return "저장 실패: %s" % error_string(FileAccess.get_open_error())
	f.store_string(JSON.stringify(data))
	f.close()
	return ""

static func _read_path(abs_path: String) -> Dictionary:
	if not FileAccess.file_exists(abs_path):
		return {}
	var f := FileAccess.open_compressed(abs_path, FileAccess.READ, FileAccess.COMPRESSION_GZIP)
	if f == null:
		return {}
	var txt := f.get_as_text()
	f.close()
	var parsed = JSON.parse_string(txt)
	return parsed if parsed is Dictionary else {}

static func _validate_dict(d: Dictionary) -> String:
	if d.is_empty():
		return "세이브 파일이 없거나 손상되었습니다"
	if d.get("game", "") != "Metroville3D":
		return "Metroville 3D 세이브 파일이 아닙니다"
	var fmt := int(d.get("save_format", 0))
	if fmt > GameVersion.SAVE_FORMAT:
		return "더 새로운 버전(v%s)에서 저장된 파일입니다. 게임을 업데이트하세요" % d.get("version", "?")
	if not (d.get("sim", null) is Dictionary):
		return "세이브 데이터가 손상되었습니다"
	return ""

static func save(sim: CitySimulation, slot: String, extra: Dictionary = {}) -> String:
	return _write_payload_to_path(path_for(slot), _build_payload(sim, extra))

static func read(slot: String) -> Dictionary:
	return _read_path(path_for(slot))

static func info(slot: String) -> Dictionary:
	var d := read(slot)
	if d.is_empty():
		return {}
	var m: Dictionary = d.get("meta", {}).duplicate()
	m["version"] = d.get("version", "?")
	m["save_format"] = int(d.get("save_format", 0))
	m["saved_at"] = int(d.get("saved_at", 0))
	m["map"] = str(d.get("map", "default"))
	return m

# Returns "" on success or an error message. `extra` (camera etc.) is returned via out_extra.
static func load_into(sim: CitySimulation, slot: String, out_extra: Dictionary) -> String:
	var d := read(slot)
	var verr := _validate_dict(d)
	if verr != "":
		return verr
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

# ---------------------------------------------------------------------------
# Backup / restore: external .mvsave files and clipboard-safe MV3D1 codes
# ---------------------------------------------------------------------------
static func _dir_writable(dir_path: String) -> bool:
	if dir_path.is_empty():
		return false
	var mk := DirAccess.make_dir_recursive_absolute(dir_path)
	if mk != OK and mk != ERR_ALREADY_EXISTS:
		return false
	var probe := dir_path.path_join(".mv_probe")
	var f := FileAccess.open(probe, FileAccess.WRITE)
	if f == null:
		return false
	f.close()
	DirAccess.remove_absolute(probe)
	return true

static func _candidate_backup_dirs() -> Array[String]:
	var dirs: Array[String] = []
	for sys_dir in [OS.SYSTEM_DIR_DOWNLOADS, OS.SYSTEM_DIR_DOCUMENTS]:
		var base := OS.get_system_dir(sys_dir)
		if not base.is_empty():
			var sub := base.path_join("Metroville3D")
			if not (sub in dirs):
				dirs.append(sub)
	var fallback := ProjectSettings.globalize_path("user://backups")
	if not (fallback in dirs):
		dirs.append(fallback)
	return dirs

static func backup_dir() -> String:
	for cand in _candidate_backup_dirs():
		if _dir_writable(cand):
			return cand
	var fallback := ProjectSettings.globalize_path("user://backups")
	DirAccess.make_dir_recursive_absolute(fallback)
	return fallback

static func suggested_filename(sim: CitySimulation) -> String:
	var raw_name := str(sim.state.get("city_name", "city")).strip_edges()
	var safe := ""
	for i in range(raw_name.length()):
		var ch := raw_name.substr(i, 1)
		if ch in ["/", "\\", ":", "*", "?", "\"", "<", ">", "|", "\n", "\r", "\t", " "]:
			safe += "_"
		else:
			safe += ch
	if safe.is_empty():
		safe = "city"
	var dt := Time.get_datetime_dict_from_unix_time(int(Time.get_unix_time_from_system()) + 9 * 3600)
	return "metroville_%s_%04d%02d%02d_%02d%02d%02d%s" % [
		safe, int(dt["year"]), int(dt["month"]), int(dt["day"]),
		int(dt["hour"]), int(dt["minute"]), int(dt["second"]), EXT
	]

static func export_to_file(sim: CitySimulation, abs_path: String, extra: Dictionary = {}) -> String:
	var target := abs_path
	if not target.to_lower().ends_with(EXT):
		target += EXT
	return _write_payload_to_path(target, _build_payload(sim, extra))

static func export_backup_file(sim: CitySimulation, extra: Dictionary = {}) -> Dictionary:
	var bdir := backup_dir()
	var user_root := ProjectSettings.globalize_path("user://")
	var is_shared := not bdir.begins_with(user_root)
	var path := bdir.path_join(suggested_filename(sim))
	var err := export_to_file(sim, path, extra)
	if err != "":
		return {"ok": false, "error": err}
	var bytes := FileAccess.get_file_as_bytes(path).size()
	return {"ok": true, "path": path, "shared": is_shared, "bytes": bytes}

static func list_backup_files() -> Array:
	var out: Array = []
	var seen := {}
	for dpath in _candidate_backup_dirs():
		if not DirAccess.dir_exists_absolute(dpath):
			continue
		var da := DirAccess.open(dpath)
		if da == null:
			continue
		da.list_dir_begin()
		var fname := da.get_next()
		while fname != "":
			if not da.current_is_dir() and fname.to_lower().ends_with(EXT):
				var full := dpath.path_join(fname)
				if not seen.has(full):
					seen[full] = true
					var d := _read_path(full)
					if _validate_dict(d) == "":
						var meta: Dictionary = d.get("meta", {})
						out.append({
							"path": full,
							"name": fname,
							"city": str(meta.get("city", "?")),
							"population": int(meta.get("population", 0)),
							"day": int(meta.get("day", 0)),
							"version": str(d.get("version", "?")),
							"map": str(d.get("map", "default")),
							"saved_at": int(d.get("saved_at", 0)),
							"bytes": FileAccess.get_file_as_bytes(full).size()
						})
			fname = da.get_next()
		da.list_dir_end()
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a["saved_at"]) > int(b["saved_at"]))
	return out

static func export_code(sim: CitySimulation, extra: Dictionary = {}) -> String:
	var tmp := path_for("_export_tmp")
	var err := _write_payload_to_path(tmp, _build_payload(sim, extra))
	if err != "":
		return ""
	var raw := FileAccess.get_file_as_bytes(tmp)
	DirAccess.remove_absolute(tmp)
	if raw.is_empty():
		return ""
	return CODE_PREFIX + Marshalls.raw_to_base64(raw)

static func stage_bytes_to_slot(raw: PackedByteArray, slot: String = IMPORT_SLOT) -> Dictionary:
	if raw.is_empty():
		return {"ok": false, "error": "백업 데이터가 비어 있습니다"}
	var tmp := path_for("_import_tmp")
	DirAccess.make_dir_recursive_absolute(tmp.get_base_dir())
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		return {"ok": false, "error": "임시 파일 생성 실패: %s" % error_string(FileAccess.get_open_error())}
	f.store_buffer(raw)
	f.close()
	var d := _read_path(tmp)
	var verr := _validate_dict(d)
	DirAccess.remove_absolute(tmp)
	if verr != "":
		return {"ok": false, "error": verr}
	var dst := path_for(slot)
	var out := FileAccess.open(dst, FileAccess.WRITE)
	if out == null:
		return {"ok": false, "error": "복원 슬롯 저장 실패: %s" % error_string(FileAccess.get_open_error())}
	out.store_buffer(raw)
	out.close()
	return {"ok": true, "meta": info(slot)}

static func stage_code_to_slot(code: String, slot: String = IMPORT_SLOT) -> Dictionary:
	var clean := code.replace(" ", "").replace("\n", "").replace("\r", "").replace("\t", "")
	if clean.is_empty():
		return {"ok": false, "error": "백업 코드를 먼저 입력하거나 붙여넣으세요"}
	if not clean.begins_with(CODE_PREFIX):
		return {"ok": false, "error": "올바른 백업 코드가 아닙니다 (%s 로 시작해야 합니다)" % CODE_PREFIX}
	var b64 := clean.substr(CODE_PREFIX.length())
	if b64.is_empty():
		return {"ok": false, "error": "백업 코드 내용이 비어 있습니다"}
	var raw := Marshalls.base64_to_raw(b64)
	if raw.is_empty():
		return {"ok": false, "error": "백업 코드 형식이 손상되었습니다"}
	return stage_bytes_to_slot(raw, slot)

static func stage_file_to_slot(abs_path: String, slot: String = IMPORT_SLOT) -> Dictionary:
	if abs_path.is_empty() or not FileAccess.file_exists(abs_path):
		return {"ok": false, "error": "선택한 세이브 파일을 찾을 수 없습니다"}
	var raw := FileAccess.get_file_as_bytes(abs_path)
	return stage_bytes_to_slot(raw, slot)

