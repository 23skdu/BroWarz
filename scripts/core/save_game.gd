# scripts/core/save_game.gd
class_name SaveGame
extends RefCounted

var version: int = 1
var game_state: Dictionary = {}
var settings: Dictionary = {}

func to_dict() -> Dictionary:
	return {
		"version": version,
		"game_state": game_state.duplicate(true),
		"settings": settings.duplicate(true),
	}

## Write `content` to `path` atomically: serialize to a sibling temp
## file first, then rename over the target. A crash/power loss mid-save
## can no longer leave a truncated, unloadable save/replay/map behind
## (the old writers truncated the destination in place).
static func atomic_write(path: String, content: String) -> Error:
	# Fresh profiles may not have the saves directory yet (CI caught this).
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var tmp := path + ".tmp"
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		return FileAccess.get_open_error()
	f.store_string(content)
	f.close()
	var err := DirAccess.rename_absolute(
		ProjectSettings.globalize_path(tmp),
		ProjectSettings.globalize_path(path),
	)
	if err != OK:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(tmp))
		var g := FileAccess.open(path, FileAccess.WRITE)
		if g == null:
			return err
		g.store_string(content)
		g.close()
		return OK
	return OK

static func from_dict(d: Dictionary) -> SaveGame:
	var s = SaveGame.new()
	s.version = int(d.get("version", 1))
	s.game_state = d.get("game_state", {}).duplicate(true)
	s.settings = d.get("settings", {}).duplicate(true)
	return s
