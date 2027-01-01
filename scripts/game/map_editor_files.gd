# scripts/game/map_editor_files.gd
class_name MapEditorFiles
extends RefCounted

## Map-editor file workflows extracted from map_editor.gd: saved/
## recent map pickers, discard confirmation guards, new/save/load
## dialogs, share-code import/export, validation and test play.
## Statics take the owning editor scene (duck-typed).

const STATUS_OK := 1
const STATUS_WARN := 2
const STATUS_ERROR := 3

static func refresh_saved_map_picker(editor) -> void:
	if not is_instance_valid(editor.saved_map_picker):
		return
	var paths := MapSerializer.list_saved_maps()
	editor.saved_map_picker.clear()
	editor.saved_map_picker.add_item("Saved maps…")
	for path in paths:
		editor.saved_map_picker.add_item(path.get_file())
	editor.saved_map_picker.set_item_metadata(0, "")

static func refresh_recent_maps_picker(editor) -> void:
	if not is_instance_valid(editor.recent_maps_picker):
		return
	var recents: Array = SettingsManager.recent_maps()
	editor.recent_maps_picker.clear()
	editor.recent_maps_picker.add_item("Recent maps…")
	for item in recents:
		var path := String(item)
		editor.recent_maps_picker.add_item(path.get_file())
		editor.recent_maps_picker.set_item_metadata(editor.recent_maps_picker.item_count - 1, path)

static func record_recent_map(editor, path: String) -> void:
	SettingsManager.add_recent_map(path)
	SettingsManager.save_settings()
	refresh_recent_maps_picker(editor)

static func on_saved_map_selected(editor, index: int) -> void:
	if index <= 0 or not is_instance_valid(editor.saved_map_picker):
		return
	var paths := MapSerializer.list_saved_maps()
	if index > paths.size():
		return
	if is_instance_valid(editor.map_path_edit):
		editor.map_path_edit.text = paths[index - 1]
	load_map(editor)

static func on_recent_map_selected(editor, index: int) -> void:
	if index <= 0 or not is_instance_valid(editor.recent_maps_picker):
		return
	var path := String(editor.recent_maps_picker.get_item_metadata(index))
	if path.is_empty():
		return
	if is_instance_valid(editor.map_path_edit):
		editor.map_path_edit.text = path
	load_map(editor)

## Show the discard-changes confirmation for `action` (see
## _on_confirm_accepted). Returns true when the dialog was shown.
static func confirm_discard(editor, message: String, action: String) -> bool:
	if not is_instance_valid(editor.confirm_dialog):
		return false
	editor._pending_confirm_action = action
	editor.confirm_dialog.title = "Discard Unsaved Changes?"
	editor.confirm_dialog.dialog_text = message
	editor.confirm_dialog.popup_centered(Vector2i(460, 160))
	return true

## Dirty guard for actions that abandon the current map: shows the
## confirmation and defers `continuation` until accepted.
static func guard_discard(editor, message: String, continuation: Callable) -> bool:
	if not editor.dirty:
		return false
	editor._pending_confirm_callable = continuation
	return confirm_discard(editor, message, "callable")

static func request_main_menu(editor) -> void:
	if guard_discard(editor, "You have unsaved map edits. Leave for the main menu and discard changes?", Callable(editor, "_goto_main_menu")):
		return
	goto_main_menu(editor)

static func goto_main_menu(editor) -> void:
	SceneManager.goto_scene("res://scenes/main_menu.tscn")

static func request_new_map(editor) -> void:
	if editor.dirty and is_instance_valid(editor.confirm_dialog):
		editor._pending_confirm_action = "new"
		editor.confirm_dialog.title = "Discard Unsaved Changes?"
		editor.confirm_dialog.dialog_text = "You have unsaved map edits. Create a fresh blank map and discard changes?"
		editor.confirm_dialog.popup_centered(Vector2i(420, 150))
		return
	create_new_map(editor)

static func create_new_map(editor, new_w: int = -1, new_h: int = -1) -> void:
	var w := new_w
	var h := new_h
	if w < 0:
		w = int(round(float(editor.width_spin.value))) if is_instance_valid(editor.width_spin) else 128
	if h < 0:
		h = int(round(float(editor.height_spin.value))) if is_instance_valid(editor.height_spin) else 128
	w = clampi(w, 16, 512)
	h = clampi(h, 16, 512)
	var fresh := MapData.new(w, h)
	fresh.name = "Untitled Battlefield"
	fresh.author = "Commander"
	editor.undo_stack.clear()
	editor.redo_stack.clear()
	apply_loaded_map(editor, fresh, "Created new %dx%d blank map." % [w, h])
	editor._refresh_undo_buttons()

static func open_save_dialog(editor) -> void:
	if not is_instance_valid(editor.file_dialog):
		save_map(editor)
		return
	DirAccess.make_dir_recursive_absolute(MapSerializer.MAPS_DIR)
	editor._file_dialog_mode = "save"
	editor.file_dialog.file_mode = FileDialog.FILE_MODE_SAVE_FILE
	editor.file_dialog.title = "Save BroWarz Map As…"
	editor.file_dialog.current_path = map_path(editor)
	editor.file_dialog.popup_centered(Vector2i(640, 440))

static func open_load_dialog(editor) -> void:
	if guard_discard(editor, "You have unsaved map edits. Open another map and discard changes?", Callable(editor, "_do_open_load_dialog")):
		return
	do_open_load_dialog(editor)

static func do_open_load_dialog(editor) -> void:
	if not is_instance_valid(editor.file_dialog):
		load_map(editor)
		return
	DirAccess.make_dir_recursive_absolute(MapSerializer.MAPS_DIR)
	editor._file_dialog_mode = "load"
	editor.file_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	editor.file_dialog.title = "Open BroWarz Map…"
	editor.file_dialog.current_dir = MapSerializer.MAPS_DIR
	editor.file_dialog.popup_centered(Vector2i(640, 440))

static func on_file_dialog_selected(editor, path: String) -> void:
	if editor._file_dialog_mode == "save":
		var target := path if path.to_lower().ends_with(".bwm") else (path + ".bwm")
		if FileAccess.file_exists(target) and is_instance_valid(editor.confirm_dialog):
			editor._pending_confirm_action = "overwrite"
			editor._pending_save_path = target
			editor.confirm_dialog.title = "Overwrite Existing Map?"
			editor.confirm_dialog.dialog_text = "Overwrite '%s'?" % target.get_file()
			editor.confirm_dialog.popup_centered(Vector2i(400, 140))
			return
		if is_instance_valid(editor.map_path_edit):
			editor.map_path_edit.text = target
		save_map(editor)
	else:
		if is_instance_valid(editor.map_path_edit):
			editor.map_path_edit.text = path
		# Browse was already editor.dirty-guarded; loading now is the confirmed path.
		do_load_map(editor)

static func on_confirm_accepted(editor) -> void:
	var action: String = editor._pending_confirm_action
	editor._pending_confirm_action = ""
	if action == "callable" and editor._pending_confirm_callable.is_valid():
		var continuation: Callable = editor._pending_confirm_callable
		editor._pending_confirm_callable = Callable()
		continuation.call()
		return
	if action == "main_menu":
		goto_main_menu(editor)
	elif action == "test_play":
		do_test_play(editor)
	elif action == "new":
		create_new_map(editor)
	elif action == "overwrite" and not editor._pending_save_path.is_empty():
		if is_instance_valid(editor.map_path_edit):
			editor.map_path_edit.text = editor._pending_save_path
		editor._pending_save_path = ""
		save_map(editor)

static func default_map_path(editor, map_name: String = "") -> String:
	var title: String = map_name if not map_name.is_empty() else editor.map_data.name
	return "%s/%s.bwm" % [MapSerializer.MAPS_DIR, MapSerializer.sanitize_filename(title)]

static func map_path(editor) -> String:
	if is_instance_valid(editor.map_path_edit):
		var typed: String = editor.map_path_edit.text.strip_edges()
		if not typed.is_empty():
			return typed
	return default_map_path(editor)

static func sync_metadata(editor) -> void:
	var previous_name: String = editor.map_data.name
	if is_instance_valid(editor.map_name_edit) and not editor.map_name_edit.text.strip_edges().is_empty():
		editor.map_data.name = editor.map_name_edit.text.strip_edges()
	if is_instance_valid(editor.author_edit) and not editor.author_edit.text.strip_edges().is_empty():
		editor.map_data.author = editor.author_edit.text.strip_edges()
	if editor.map_data.name != previous_name and is_instance_valid(editor.map_path_edit):
		if editor.map_path_edit.text.strip_edges().is_empty() or editor.map_path_edit.text.strip_edges() == default_map_path(editor, previous_name):
			editor.map_path_edit.text = default_map_path(editor)

static func apply_loaded_map(editor, loaded: MapData, message: String, loaded_path: String = "") -> void:
	editor.map_data = loaded
	GameManager.current_map = loaded
	if is_instance_valid(editor.map_name_edit):
		editor.map_name_edit.text = editor.map_data.name
	if is_instance_valid(editor.author_edit):
		editor.author_edit.text = editor.map_data.author
	if is_instance_valid(editor.map_path_edit):
		editor.map_path_edit.text = loaded_path if not loaded_path.is_empty() else default_map_path(editor)
	editor._clear_dirty()
	if is_instance_valid(editor.width_spin):
		editor.width_spin.set_value_no_signal(float(editor.map_data.width))
	if is_instance_valid(editor.height_spin):
		editor.height_spin.set_value_no_signal(float(editor.map_data.height))
	editor._center_camera_on_map()
	editor._refresh_image()
	editor._refresh_inspector()
	editor._set_status(message, STATUS_OK)

static func save_map(editor) -> void:
	sync_metadata(editor)
	var path := map_path(editor)
	var result := MapSerializer.save_with_result(editor.map_data, path)
	if not bool(result.get("ok", false)):
		editor._set_status("Save failed: %s" % str(result.get("reason", "unknown error")), STATUS_ERROR)
		return
	var saved_path := str(result.get("path", path))
	if is_instance_valid(editor.map_path_edit):
		editor.map_path_edit.text = saved_path
	editor._clear_dirty()
	refresh_saved_map_picker(editor)
	record_recent_map(editor, saved_path)
	editor._set_status("%s (quick-load map updated)." % str(result.get("reason", "Map saved.")), STATUS_OK)

static func load_map(editor) -> void:
	if guard_discard(editor, "You have unsaved map edits. Load a map from disk and discard changes?", Callable(editor, "_do_load_map")):
		return
	do_load_map(editor)

static func do_load_map(editor) -> void:
	sync_metadata(editor)
	var path := map_path(editor)
	var result := MapSerializer.load_with_result(path)
	if not bool(result.get("ok", false)):
		editor._set_status("Load failed: %s" % str(result.get("reason", "unknown error")), STATUS_ERROR)
		return
	var loaded: MapData = result.get("map", null) as MapData
	if loaded == null:
		editor._set_status("Load failed: map data could not be reconstructed.", STATUS_ERROR)
		return
	editor.undo_stack.clear()
	editor.redo_stack.clear()
	apply_loaded_map(editor, loaded, str(result.get("reason", "Map loaded.")), path)
	editor._refresh_undo_buttons()
	record_recent_map(editor, path)
	if not bool(result.get("playable", false)):
		editor._set_status("Loaded '%s', but it is not playable: %s" % [
			loaded.name, str(result.get("playability_reason", "unknown issue")),
		], STATUS_WARN)

static func load_default_map(editor) -> void:
	if guard_discard(editor, "You have unsaved map edits. Load the quick map and discard changes?", Callable(editor, "_do_load_default_map")):
		return
	do_load_default_map(editor)

static func do_load_default_map(editor) -> void:
	var result := MapSerializer.load_with_result("user://custom_map.bwm")
	if not bool(result.get("ok", false)):
		editor._set_status("Quick map unavailable: %s" % str(result.get("reason", "unknown error")), STATUS_ERROR)
		return
	editor.undo_stack.clear()
	editor.redo_stack.clear()
	apply_loaded_map(editor, result.get("map") as MapData, str(result.get("reason", "Quick map loaded.")), "user://custom_map.bwm")
	editor._refresh_undo_buttons()

static func export_share_code(editor) -> void:
	sync_metadata(editor)
	var code := MapSerializer.to_share_code(editor.map_data)
	if code.is_empty():
		editor._set_status("Could not generate a share code for this map.", STATUS_ERROR)
		return
	if is_instance_valid(editor.share_code_edit):
		editor.share_code_edit.text = code
	var copied := false
	if DisplayServer.has_feature(DisplayServer.FEATURE_CLIPBOARD):
		DisplayServer.clipboard_set(code)
		copied = true
	editor._set_status("Share code generated (%d chars)%s." % [
		code.length(), " and copied to clipboard" if copied else " (clipboard unavailable)",
	], STATUS_OK if copied else STATUS_WARN)

static func import_share_code(editor) -> void:
	if guard_discard(editor, "You have unsaved map edits. Import a shared map and discard changes?", Callable(editor, "_do_import_share_code")):
		return
	do_import_share_code(editor)

static func do_import_share_code(editor) -> void:
	var code := ""
	if is_instance_valid(editor.share_code_edit) and not editor.share_code_edit.text.strip_edges().is_empty():
		code = editor.share_code_edit.text.strip_edges()
	elif DisplayServer.has_feature(DisplayServer.FEATURE_CLIPBOARD):
		code = DisplayServer.clipboard_get().strip_edges()
	var result := MapSerializer.from_share_code_detailed(code)
	if not bool(result.get("ok", false)):
		editor._set_status("Import failed: %s" % str(result.get("reason", "unknown error")), STATUS_ERROR)
		return
	var imported := result.get("map") as MapData
	editor.undo_stack.clear()
	editor.redo_stack.clear()
	apply_loaded_map(editor, imported, "Imported shared map '%s'." % imported.name)
	editor._refresh_undo_buttons()
	var check: Dictionary = MapData.validate_map(imported)
	if not bool(check.get("ok", false)):
		editor._set_status("Imported '%s' is not playable: %s" % [
			imported.name, String(check.get("reason", "unknown issue")),
		], STATUS_WARN)

static func validate_current_map(editor) -> void:
	sync_metadata(editor)
	editor._refresh_inspector()
	var res := MapData.validate_map(editor.map_data)
	var valid := bool(res["ok"])
	var prefix := "VALID" if valid else "INVALID"
	editor._set_status("%s: %s (Land: %d, Water: %d, Spawns: %d, Deposits: %d, Path: %s, Balance: %s)" % [
		prefix, String(res["reason"]), int(res["land_tiles"]), int(res["water_tiles"]),
		int(res["spawns"]), int(res["deposits"]),
		"OK" if bool(res["connected"]) else "FAIL",
		"OK" if bool(res["balanced"]) else "FAIL",
	], STATUS_OK if valid else STATUS_ERROR)

static func test_play_map(editor) -> void:
	sync_metadata(editor)
	var check: Dictionary = MapData.validate_map(editor.map_data)
	if not bool(check.get("ok", false)):
		editor._set_status("Cannot test play: %s" % String(check.get("reason", "unknown issue")), STATUS_ERROR)
		return
	# Test-play saves to disk and leaves the editor: confirm discarding
	# the in-editor editor.dirty state first (the save is the derived-path copy).
	if editor.dirty and is_instance_valid(editor.confirm_dialog):
		editor._pending_confirm_action = "test_play"
		editor.confirm_dialog.title = "Leave Editor to Test Play?"
		editor.confirm_dialog.dialog_text = "You have unsaved map edits. Test-play will save a derived copy and leave the editor — continue?"
		editor.confirm_dialog.popup_centered(Vector2i(460, 160))
		return
	do_test_play(editor)

static func do_test_play(editor) -> void:
	var result := MapSerializer.save_with_result(editor.map_data, "", false)
	if not bool(result.get("ok", false)):
		editor._set_status("Cannot test play: %s" % str(result.get("reason", "unknown error")), STATUS_ERROR)
		return
	editor._clear_dirty()
	GameManager.start_single_player(
		GameManager.ai_difficulty, editor.map_data,
		clampi(GameManager.player_faction, 0, 3),
		clampi(GameManager.ai_faction, 0, 7), 3,
	)
	SceneManager.goto_scene("res://scenes/game.tscn")
