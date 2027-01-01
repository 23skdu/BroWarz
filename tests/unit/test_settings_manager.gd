# tests/unit/test_settings_manager.gd
extends GutTest

var _original: Dictionary = {}

func before_each() -> void:
	_original = SettingsManager.settings.duplicate(true)

func after_each() -> void:
	SettingsManager.settings = _original.duplicate(true)
	SettingsManager.store.data = _original.duplicate(true)
	SettingsManager.apply_to_scene()

func test_defaults_and_setting_access():
	assert_eq(SettingsManager.get_setting("master_volume"), 1.0)
	assert_eq(SettingsManager.get_setting("colorblind"), "none")
	assert_eq(SettingsManager.get_setting("soundtrack"), "aerodyne")
	assert_true(SettingsManager.get_setting("missing", 42) == 42)
	SettingsManager.set_setting("camera_speed", 640.0)
	assert_eq(SettingsManager.store.get_value("camera_speed"), 640.0)
	assert_eq(SettingsManager.get_setting("camera_speed"), 640.0)

func test_hotkeys_and_palette():
	assert_eq(SettingsManager.hotkey("camera_up"), KEY_W)
	SettingsManager.bind_hotkey("camera_up", KEY_I)
	assert_eq(SettingsManager.hotkey("camera_up"), KEY_I)
	SettingsManager.bind_hotkey("bogus", KEY_Z)
	assert_eq(SettingsManager.hotkey("bogus"), KEY_W)
	SettingsManager.set_setting("colorblind", "invalid")
	assert_eq(SettingsManager.colorblind_palette(), "none")
	SettingsManager.set_setting("colorblind", "tritanopia")
	assert_eq(SettingsManager.colorblind_palette(), "tritanopia")

func test_save_load_and_reset():
	var path := "user://browarz_test_settings.cfg"
	SettingsManager.set_setting("sfx_volume", 0.25)
	SettingsManager.set_setting("colorblind", "protanopia")
	SettingsManager.set_setting("soundtrack", "vanguard")
	assert_eq(SettingsManager.save_settings(path), OK)
	SettingsManager.reset_defaults()
	assert_eq(SettingsManager.get_setting("sfx_volume"), 1.0)
	assert_eq(SettingsManager.get_setting("soundtrack"), "aerodyne")
	SettingsManager.load_settings(path)
	assert_eq(SettingsManager.get_setting("sfx_volume"), 0.25)
	assert_eq(SettingsManager.colorblind_palette(), "protanopia")
	assert_eq(SettingsManager.get_setting("soundtrack"), "vanguard")
	assert_eq(AudioManager.soundtrack, "vanguard")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))

func test_settings_dialog_builds_and_frees():
	var dialog := SettingsDialog.new()
	add_child_autofree(dialog)
	assert_gt(dialog.get_children().size(), 0)
	assert_eq(dialog.get_ok_button().text, "Save & Close")
	assert_true(SettingsManager.subtitles_enabled())
	SettingsManager.set_setting("subtitles", false)
	assert_false(SettingsManager.subtitles_enabled())
	SettingsManager.reset_defaults()
	assert_true(SettingsManager.subtitles_enabled())
	assert_eq(SettingsManager.graphics_quality(), "high")
	assert_false(SettingsManager.reduced_motion())
	SettingsManager.set_setting("graphics_quality", "low")
	assert_eq(SettingsManager.graphics_quality(), "low")
	SettingsManager.set_setting("graphics_quality", "ultra_bogus")
	assert_eq(SettingsManager.graphics_quality(), "high")
	SettingsManager.set_setting("reduced_motion", true)
	assert_true(SettingsManager.reduced_motion())
	SettingsManager.reset_defaults()
	assert_false(SettingsManager.reduced_motion())

func test_command_hotkeys_recent_maps_and_webrtc_ice_urls():
	assert_eq(int(SettingsManager.hotkey("cmd_patrol")), KEY_Y)
	assert_eq(int(SettingsManager.hotkey("cmd_attack_move")), KEY_A)
	SettingsManager.bind_hotkey("cmd_attack_move", KEY_T)
	assert_eq(int(SettingsManager.hotkey("cmd_attack_move")), KEY_T)
	SettingsManager.bind_hotkey("cmd_attack_move", KEY_A)
	assert_eq(int(SettingsManager.hotkey("cmd_guard")), KEY_J)
	assert_eq(int(SettingsManager.hotkey("build_extractor")), KEY_B)
	SettingsManager.bind_hotkey("cmd_patrol", KEY_O)
	assert_eq(int(SettingsManager.hotkey("cmd_patrol")), KEY_O)

	SettingsManager.add_recent_map("user://maps/alpha.bwm")
	SettingsManager.add_recent_map("user://maps/beta.bwm")
	SettingsManager.add_recent_map("user://maps/alpha.bwm")
	var recents: Array = SettingsManager.recent_maps()
	assert_eq(recents.size(), 2)
	assert_eq(String(recents[0]), "user://maps/alpha.bwm")

	SettingsManager.set_setting("webrtc_stun_url", "stun:stun.example.net:3478")
	assert_eq(String(SettingsManager.webrtc_stun_url()), "stun:stun.example.net:3478")
	SettingsManager.set_setting("webrtc_stun_url", "http://bad")
	assert_true(String(SettingsManager.webrtc_stun_url()).begins_with("stun:"))
	SettingsManager.set_setting("webrtc_turn_url", "turn:relay.example.net:3478")
	assert_eq(String(SettingsManager.webrtc_turn_url()), "turn:relay.example.net:3478")
