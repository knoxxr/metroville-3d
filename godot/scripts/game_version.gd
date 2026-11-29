class_name GameVersion
extends RefCounted

# Single source of truth for the game version: project.godot -> application/config/version (semantic x.y.z).
# Bump with:  godot --headless --path godot -s res://tools/bump_version.gd -- <x.y.z|major|minor|patch>

# Save-file format revision. Increment when the save schema changes and add a step to SaveSystem.migrate().
const SAVE_FORMAT: int = 4

static func string() -> String:
	return str(ProjectSettings.get_setting("application/config/version", "0.0.0"))

static func display() -> String:
	return "v" + string()

static func parts(v: String = "") -> Array[int]:
	var s := v if v != "" else string()
	var out: Array[int] = [0, 0, 0]
	var p := s.split(".")
	for i in range(mini(3, p.size())):
		out[i] = int(p[i])
	return out

# Integer build code (Android versionCode style): 1.2.3 -> 10203
static func code(v: String = "") -> int:
	var p := parts(v)
	return p[0] * 10000 + p[1] * 100 + p[2]

static func compare(a: String, b: String) -> int:
	return signi(code(a) - code(b))
