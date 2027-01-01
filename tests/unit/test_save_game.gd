# tests/unit/test_save_game.gd
extends GutTest

func test_roundtrip():
	var s = SaveGame.new()
	s.version = 2
	s.game_state = {"tick": 5}
	s.settings = {"vol": 0.5}
	var d = s.to_dict()
	var s2 = SaveGame.from_dict(d)
	assert_eq(s2.version, 2)
	assert_eq(s2.game_state["tick"], 5)
	assert_eq(s2.settings["vol"], 0.5)

func test_atomic_write_roundtrip_and_overwrite():
	var path := "user://saves/test_atomic.bws"
	assert_eq(SaveGame.atomic_write(path, "first"), OK)
	var f := FileAccess.open(path, FileAccess.READ)
	assert_eq(f.get_as_text(), "first")
	f.close()
	# Second write atomically replaces; no .tmp litter remains.
	assert_eq(SaveGame.atomic_write(path, "second-content"), OK)
	f = FileAccess.open(path, FileAccess.READ)
	assert_eq(f.get_as_text(), "second-content")
	f.close()
	assert_false(FileAccess.file_exists(path + ".tmp"))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
