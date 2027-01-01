# tests/unit/test_mod_loader.gd
extends GutTest

func _registry() -> UnitRegistry:
	var reg := UnitRegistry.new()
	reg.populate_defaults()
	return reg

func test_apply_valid_overrides_and_aliases():
	var reg := _registry()
	var before := reg.get_unit("riflebot")
	assert_eq(before.hp, 100)
	var result: Dictionary = ModLoader.apply_mod_dict(reg, {
		"units": {"riflebot": {"hp": 150, "damage": 20, "cost_iron": 40, "range": 260.0}},
	})
	assert_eq(int(result["applied"]), 1)
	assert_eq(reg.get_unit("riflebot").hp, 150)
	assert_eq(reg.get_unit("riflebot").base_damage, 20)
	assert_eq(reg.get_unit("riflebot").cost_iron, 40)
	assert_almost_eq(reg.get_unit("riflebot").range_px, 260.0, 0.001)

func test_apply_clamps_and_skips_unknown():
	var reg := _registry()
	var result: Dictionary = ModLoader.apply_mod_dict(reg, {
		"units": {
			"riflebot": {"hp": 999999999, "speed": -50.0, "build_time": 0.0, "bogus_field": 3},
			"nonexistent_unit": {"hp": 10},
			"mbt": "not-an-object",
		},
	})
	# Only riflebot was modified (clamped); unknown unit/object reported.
	assert_eq(int(result["applied"]), 1)
	assert_eq(reg.get_unit("riflebot").hp, 100000)
	assert_almost_eq(reg.get_unit("riflebot").speed, 1.0, 0.001)
	assert_almost_eq(reg.get_unit("riflebot").build_time, 0.1, 0.001)
	var errors: Array = result.get("errors", [])
	assert_eq(errors.size(), 2)

func test_parse_mod_text_rejects_bad_json():
	assert_false(bool(ModLoader.parse_mod_text("{not json").get("ok", true)))
	assert_false(bool(ModLoader.parse_mod_text("[1,2,3]").get("ok", true)))
	assert_true(bool(ModLoader.parse_mod_text('{"units":{}}').get("ok", false)))

func test_load_mods_from_directory():
	var dir := "user://modtest"
	DirAccess.make_dir_recursive_absolute(dir)
	var good := FileAccess.open(dir + "/good.json", FileAccess.WRITE)
	good.store_string('{"units": {"riflebot": {"hp": 321}}}')
	good.close()
	var bad := FileAccess.open(dir + "/bad.json", FileAccess.WRITE)
	bad.store_string("{broken")
	bad.close()
	var reg := _registry()
	var result: Dictionary = ModLoader.load_mods(reg, dir)
	assert_eq(int(result["files"]), 2)
	assert_eq(int(result["applied"]), 1)
	assert_eq(reg.get_unit("riflebot").hp, 321)
	assert_gt((result.get("errors", []) as Array).size(), 0)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(dir + "/good.json"))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(dir + "/bad.json"))
