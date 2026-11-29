extends SceneTree
# Version bump tool. Usage (from repo root):
#   godot --headless --path godot -s res://tools/bump_version.gd -- 1.2.0     # explicit
#   godot --headless --path godot -s res://tools/bump_version.gd -- minor     # major | minor | patch
#   godot --headless --path godot -s res://tools/bump_version.gd -- --sync    # only sync export presets & installer
# Updates project.godot, export_presets.cfg (Windows file/product version, Android version name/code),
# installer/MetrovilleGodotSetup.iss and rolls CHANGELOG.md "## [Unreleased]" into the new version heading.

func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var cur := str(ProjectSettings.get_setting("application/config/version", "0.0.0"))
	var p := cur.split(".")
	var maj := int(p[0]) if p.size() > 0 else 0
	var mnr := int(p[1]) if p.size() > 1 else 0
	var pat := int(p[2]) if p.size() > 2 else 0
	var target := cur
	var sync_only := args.has("--sync")
	if not sync_only:
		if args.is_empty():
			push_error("usage: -- <x.y.z|major|minor|patch|--sync>")
			quit(1)
			return
		match args[0]:
			"major": target = "%d.0.0" % (maj + 1)
			"minor": target = "%d.%d.0" % [maj, mnr + 1]
			"patch": target = "%d.%d.%d" % [maj, mnr, pat + 1]
			_: target = args[0]
		var rx := RegEx.create_from_string("^\\d+\\.\\d+\\.\\d+$")
		if rx.search(target) == null:
			push_error("invalid version: " + target)
			quit(1)
			return
		_replace_in("res://project.godot", "config/version=\"[^\"]*\"", "config/version=\"%s\"" % target)
		_roll_changelog(target)
	var tp := target.split(".")
	var code := int(tp[0]) * 10000 + int(tp[1]) * 100 + int(tp[2])
	_replace_in("res://export_presets.cfg", "application/file_version=\"[^\"]*\"", "application/file_version=\"%s.0\"" % target)
	_replace_in("res://export_presets.cfg", "application/product_version=\"[^\"]*\"", "application/product_version=\"%s.0\"" % target)
	_replace_in("res://export_presets.cfg", "version/name=\"[^\"]*\"", "version/name=\"%s\"" % target)
	_replace_in("res://export_presets.cfg", "version/code=\\d+", "version/code=%d" % code)
	_replace_in("res://installer/MetrovilleGodotSetup.iss", "#define MyAppVersion \"[^\"]*\"", "#define MyAppVersion \"%s\"" % target)
	print("VERSION %s -> %s (code %d)" % [cur, target, code])
	quit(0)

func _replace_in(path: String, pattern: String, repl: String) -> void:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		push_warning("missing " + path)
		return
	var txt := f.get_as_text()
	f.close()
	var rx := RegEx.create_from_string(pattern)
	var out := rx.sub(txt, repl, true)
	var w := FileAccess.open(path, FileAccess.WRITE)
	w.store_string(out)
	w.close()

func _roll_changelog(ver: String) -> void:
	var abs := ProjectSettings.globalize_path("res://").path_join("../CHANGELOG.md")
	var f := FileAccess.open(abs, FileAccess.READ)
	if f == null:
		return
	var txt := f.get_as_text()
	f.close()
	if txt.contains("## [%s]" % ver):
		return
	var date := Time.get_date_string_from_system()
	txt = txt.replace("## [Unreleased]", "## [Unreleased]\n\n## [%s] - %s" % [ver, date])
	var w := FileAccess.open(abs, FileAccess.WRITE)
	w.store_string(txt)
	w.close()
