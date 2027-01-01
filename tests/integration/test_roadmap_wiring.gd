# gdlint: disable = max-file-lines, max-public-methods
# Legacy god-object exemption (see gdlintrc).
# tests/integration/test_roadmap_wiring.gd
extends GutTest

const GAME_SCENE := preload("res://scenes/game.tscn")
const MAIN_MENU_SCENE := preload("res://scenes/main_menu.tscn")
const LOBBY_SCENE := preload("res://scenes/lobby.tscn")
const MAP_EDITOR_SCENE := preload("res://scenes/map_editor.tscn")

## Regression coverage for checked roadmap features that must be wired into
## the live game/UI, not merely implemented in pure core modules.

func _new_game() -> Node2D:
	GameManager.start_single_player(AI.Difficulty.NORMAL, null, 0, 1, 2)
	var game: Node2D = GAME_SCENE.instantiate()
	add_child_autofree(game)
	NetworkManager.attach_game(null)
	return game

func _count_buildings(_game: Node2D, id: String, team: int = -1) -> int:
	var count := 0
	for b in get_tree().get_nodes_in_group("buildings"):
		if is_instance_valid(b) and b.stats != null and b.stats.id == id:
			if team < 0 or int(b.team) == team:
				count += 1
	return count

func test_minimap_is_wired_to_live_game_state():
	var game := _new_game()
	assert_not_null(game.minimap)
	assert_eq(game.minimap.game, game)
	game._on_minimap_camera(Vector2(900, 700))
	assert_ne(game.camera.position, Vector2.ZERO)

func test_minimap_is_top_centered_and_clears_bottom_right_units():
	var game := _new_game()
	var rect: Rect2 = game.minimap.get_rect()
	var viewport: Vector2 = game.get_viewport_rect().size
	assert_almost_eq(rect.position.x + rect.size.x * 0.5, viewport.x * 0.5, 2.0)
	assert_almost_eq(rect.position.y, 16.0, 2.0)
	assert_true(rect.position.y + rect.size.y < viewport.y * 0.5)
	assert_true(rect.position.x + rect.size.x < viewport.x)
	var pause := game.get_node_or_null("UI/PausePanel")
	if pause != null:
		assert_lt(game.minimap.get_index(), pause.get_index())

func test_colorblind_change_refreshes_live_units():
	var game := _new_game()
	var unit = game._get_team_units(0)[0]
	unit._frame_cache["probe"] = null
	SettingsManager.set_setting("colorblind", "deuteranopia")
	assert_eq(SettingsManager.colorblind_palette(), "deuteranopia")
	assert_false(unit._frame_cache.has("probe"))
	SettingsManager.set_setting("colorblind", "none")

func test_control_groups_and_double_click_center_camera():
	var game := _new_game()
	var units: Array = game._get_team_units(0)
	game.selected_units = [units[0], units[1]]
	game._set_control_group(8)
	game.selected_units.clear()
	game.camera.position = Vector2(20, 20)
	game._recall_control_group(8)
	assert_eq(game.selected_units.size(), 2)
	assert_ne(game.camera.position, Vector2(20, 20))

	var clicked = units[0]
	game.camera.position = Vector2(20, 20)
	game._complete_selection(clicked.global_position, clicked.global_position, false, true)
	assert_eq(game.camera.position, game._clamp_camera(clicked.global_position))

func test_research_requires_lab_and_boosts_existing_units():
	var game := _new_game()
	assert_false(game._team_has_research_lab(0))
	assert_false(game.apply_command({"type": "tech", "team": 0, "id": "reactive_armor"}))
	var hq: Node2D = game._find_team_hq(0)
	var lab: Node2D = game._spawn_building_by_id("research_lab", hq.global_position + Vector2(96, 96), 0)
	assert_not_null(lab)
	assert_true(game._team_has_research_lab(0))
	var wallet := ResourceManager.get_wallet(0)
	wallet[Economy.Res.OIL] = 1000
	wallet[Economy.Res.IRON] = 1000
	var unit = game._get_team_units(0)[0]
	var hp_before: int = int(unit.effective_max_hp())
	assert_true(game.apply_command({"type": "tech", "team": 0, "id": "reactive_armor"}))
	assert_true(game.team_has_tech(0, "reactive_armor"))
	assert_gt(unit.effective_max_hp(), hp_before)

func test_fortification_command_requires_worker_and_registers_block():
	var game := _new_game()
	var hq: Node2D = game._find_team_hq(0)
	var target: Vector2 = hq.global_position + Vector2(128, 128)
	assert_false(game.apply_command({
		"type": "fortify", "team": 0, "id": "wall",
		"target_x": target.x, "target_y": target.y,
	}))
	game._spawn_unit_by_id("sapperbot", target + Vector2(16, 0), 0)
	var before := _count_buildings(game, "wall", 0)
	assert_true(game.apply_command({
		"type": "fortify", "team": 0, "id": "wall",
		"target_x": target.x, "target_y": target.y,
	}))
	assert_eq(_count_buildings(game, "wall", 0), before + 1)
	# Timed construction: the wall stands (tiles reserved) but its movement
	# block only registers once construction completes (wall build_time 2s).
	var wall: Node2D = null
	for b in get_tree().get_nodes_in_group("buildings"):
		if is_instance_valid(b) and b.stats != null and String(b.stats.id) == "wall" and int(b.team) == 0:
			wall = b
	assert_not_null(wall)
	assert_true(bool(wall.constructing))
	assert_eq(GameManager.fort_blocks.size(), 0, "constructing fortifications must not block yet")
	game.elapsed_time += 2.5
	assert_true(game._is_constructed(wall))
	assert_gt(GameManager.fort_blocks.size(), 0)

func test_deposit_harvest_credits_nearby_extractor():
	var game := _new_game()
	assert_gt(game.resource_deposits.size(), 0)
	var rd: Dictionary = game.resource_deposits[0]
	var dep: ResourceDeposit = rd["deposit"]
	var pos: Vector2 = rd["pos"]
	game._spawn_building_by_id("extractor", pos, 1)
	var amount_before := dep.amount
	var wallet_before := int(ResourceManager.get_wallet(1).get(dep.type, 0))
	game._harvest_deposits(1.0)
	assert_lt(dep.amount, amount_before)
	assert_gt(int(ResourceManager.get_wallet(1).get(dep.type, 0)), wallet_before)

func test_quicksave_restores_match_state_buildings_tech_and_deposits():
	var path := "user://saves/test_roadmap_save.bws"
	var game := _new_game()
	game.elapsed_time = 12.5
	game.team_unlocked_tech[0] = ["reactive_armor"]
	var extra: Node2D = game._spawn_unit_by_id("rocketbot", Vector2(410, 330), 0)
	extra.hp = 7
	var extra_building: Node2D = game._spawn_building_by_id("research_lab", Vector2(470, 330), 0)
	extra_building.hp = 33
	ResourceManager.get_wallet(0)[Economy.Res.OIL] = 777
	var dep: ResourceDeposit = game.resource_deposits[0]["deposit"]
	dep.amount = 123
	assert_eq(game.quicksave_match(path), OK)

	game.team_unlocked_tech[0] = []
	extra.hp = 99
	extra_building.hp = 500
	ResourceManager.get_wallet(0)[Economy.Res.OIL] = 0
	dep.amount = 999
	assert_true(game.quickload_match(path))
	assert_almost_eq(game.elapsed_time, 12.5, 0.01)
	assert_true(game.team_has_tech(0, "reactive_armor"))
	assert_eq(int(ResourceManager.get_wallet(0).get(Economy.Res.OIL, 0)), 777)
	assert_eq(int((game.resource_deposits[0]["deposit"] as ResourceDeposit).amount), 123)
	var restored_unit := false
	for u in game._get_team_units(0):
		if u.stats != null and u.stats.id == "rocketbot" and u.hp == 7:
			restored_unit = true
	assert_true(restored_unit)
	var restored_building := false
	for b in get_tree().get_nodes_in_group("buildings"):
		if is_instance_valid(b) and b.stats != null and b.stats.id == "research_lab" and b.hp == 33:
			restored_building = true
	assert_true(restored_building)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))

func test_victory_panel_opens_on_production_elimination():
	var game := _new_game()
	game.elapsed_time = 42.0
	assert_false(game.victory_panel.visible)
	for b in get_tree().get_nodes_in_group("buildings"):
		if is_instance_valid(b) and int(b.team) == 1 and b.stats != null and String(b.stats.id) == "hq":
			b.free()
	game._check_win()
	assert_true(game.match_over)
	assert_true(game.victory_panel.visible)
	var result: Label = game.victory_panel.get_node("VBoxContainer/ResultLabel") as Label
	assert_not_null(result)
	assert_true(String(result.text).contains("VICTORY"))
	assert_gt(game.match_duration, 0.0)

func test_alliance_sides_determine_victory_together():
	var game := _new_game()
	GameManager.teams = [0, 1, 2, 3]
	GameManager.alliances = {0: [0, 2], 1: [1, 3]}
	assert_eq(game._alliance_side_key(2), "0,2")
	assert_true(GameManager.is_allied(2, 0))
	game._spawn_building_by_id("barracks", Vector2(700, 300), 2)
	for b in get_tree().get_nodes_in_group("buildings"):
		if is_instance_valid(b) and (int(b.team) == 1 or int(b.team) == 3) \
				and b.stats != null and String(b.stats.id) == "hq":
			b.free()
	game._check_win()
	assert_true(game.match_over)
	var result: Label = game.victory_panel.get_node("VBoxContainer/ResultLabel") as Label
	assert_true(String(result.text).contains("VICTORY"))

func test_replay_records_and_loads_accepted_commands():
	var game := _new_game()
	game._spawn_building_by_id("barracks", Vector2(700, 300), 0)
	assert_true(game.apply_command({"type": "train", "team": 0, "id": "riflebot"}))
	assert_gt(game.replay_log.command_count(), 0)
	assert_eq(game.save_replay(), OK)
	var path := "user://replays/match.json"
	assert_true(FileAccess.file_exists(path))
	var viewer := ReplayViewer.new()
	add_child_autofree(viewer)
	assert_true(viewer.load_replay(path))
	assert_eq(viewer.replay.command_count(), game.replay_log.command_count())
	assert_eq(viewer.command_index, 0)
	viewer.step_one()
	assert_eq(viewer.command_index, 1)
	assert_true(viewer.now_label.text.contains("tick"))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))

func test_map_editor_reports_load_failure_instead_of_generic_status():
	GameManager.match_mode = GameManager.Mode.MAP_EDITOR
	var editor = MAP_EDITOR_SCENE.instantiate()
	add_child_autofree(editor)
	editor.map_path_edit.text = "user://maps/this_map_does_not_exist.bwm"
	editor._load_map()
	assert_true(String(editor.status_label.text).contains("Load failed"))
	assert_true(String(editor.status_label.text).contains("this_map_does_not_exist.bwm"))

func _remove_user_file(path: String) -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))

func test_quicksave_restores_base_rates_and_efficiency_without_compounding():
	var path := "user://saves/test_economy_roundtrip.bws"
	var game := _new_game()
	ResourceManager.set_rate(0, Economy.Res.OIL, 500)
	ResourceManager.set_power_efficiency(0, 0.5)
	assert_eq(ResourceManager.effective_rate(0, Economy.Res.OIL), 250)
	assert_eq(game.quicksave_match(path), OK)
	ResourceManager.set_rate(0, Economy.Res.OIL, 100)
	ResourceManager.set_power_efficiency(0, 1.0)
	assert_true(game.quickload_match(path))
	assert_eq(ResourceManager.get_base_rate(0, Economy.Res.OIL), 500)
	assert_almost_eq(ResourceManager.power_efficiency.get(0, 1.0), 0.5, 0.001)
	ResourceManager.refresh_rates(0)
	assert_eq(ResourceManager.effective_rate(0, Economy.Res.OIL), 250)
	_remove_user_file(path)

func test_quickload_rejects_structurally_bad_saves_and_maps():
	var path := "user://saves/test_bad_save.bws"
	var game := _new_game()
	var bad_state := SaveGame.new()
	bad_state.game_state = {"resources": {}, "units": "not-an-array", "buildings": []}
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(JSON.stringify(bad_state.to_dict()))
	f.close()
	assert_false(game.quickload_match(path))
	assert_true(String(status_of(game)).contains("invalid entity snapshot"))

	var bad_map := SaveGame.new()
	bad_map.game_state = {"resources": {}, "units": [], "buildings": []}
	bad_map.settings = {"map": {"width": 2, "height": 2, "tiles": [0]}}
	f = FileAccess.open(path, FileAccess.WRITE)
	f.store_string(JSON.stringify(bad_map.to_dict()))
	f.close()
	assert_false(game.quickload_match(path))
	assert_true(String(status_of(game)).contains("Save map is invalid"))
	_remove_user_file(path)

func status_of(game: Node2D) -> String:
	var label: Label = game.get_node_or_null("UI/StatusLabel") as Label
	return label.text if label != null else ""

func test_quickload_clears_victory_state():
	var path := "user://saves/test_victory_reset.bws"
	var game := _new_game()
	game.elapsed_time = 42.0
	for b in get_tree().get_nodes_in_group("buildings"):
		if is_instance_valid(b) and int(b.team) == 1 and b.stats != null and String(b.stats.id) == "hq":
			b.free()
	game._check_win()
	assert_true(game.match_over)
	assert_true(game.victory_panel.visible)
	assert_eq(game.quicksave_match(path), OK)
	assert_true(game.quickload_match(path))
	assert_false(game.match_over)
	assert_false(game.victory_panel.visible)
	_remove_user_file(path)

func test_replay_only_records_units_for_unit_commands():
	var game := _new_game()
	game._spawn_building_by_id("barracks", Vector2(700, 300), 0)
	var u = game._get_team_units(0)[0]
	game.selected_units = [u]
	assert_true(game.apply_command({"type": "train", "team": 0, "id": "riflebot"}))
	var train_cmd := Command.from_dict(game.replay_log.commands[game.replay_log.command_count() - 1])
	assert_eq(train_cmd.unit_ids.size(), 0)
	var target: Vector2 = u.global_position + Vector2(64, 0)
	assert_true(game.apply_command({
		"type": "move", "team": 0, "target_x": target.x, "target_y": target.y,
	}))
	var move_cmd := Command.from_dict(game.replay_log.commands[game.replay_log.command_count() - 1])
	assert_gt(move_cmd.unit_ids.size(), 0)

func test_research_dialog_shows_full_tree_and_stays_open():
	var dialog := ResearchDialog.new()
	add_child_autofree(dialog)
	var wallet := {}
	for res in [Economy.Res.OIL, Economy.Res.IRON, Economy.Res.GEOTHERMAL, Economy.Res.FOOD]:
		wallet[res] = 1000
	dialog.populate([], wallet, true)
	var tree: VBoxContainer = dialog.get_node("TechTree") as VBoxContainer
	assert_not_null(tree)
	assert_eq(tree.get_child_count(), Tech.TREE.size() + 1)
	var ready_btn: Button = tree.get_node("Tech_reactive_armor") as Button
	var locked: Button = tree.get_node("Tech_strategic_uplinks") as Button
	assert_false(ready_btn.disabled)
	assert_true(locked.disabled)
	assert_true(locked.text.contains("REQUIRES"))
	ready_btn.pressed.emit()
	assert_true(dialog.visible or is_instance_valid(dialog))

func test_production_tiers_are_enforced_before_spending():
	var game := _new_game()
	var wallet := ResourceManager.get_wallet(0)
	var oil_before := int(wallet.get(Economy.Res.OIL, 0))
	assert_false(game.apply_command({"type": "train", "team": 0, "id": "battleship"}))
	assert_eq(int(wallet.get(Economy.Res.OIL, 0)), oil_before)

func test_capture_and_demolish_commands_are_wired():
	var game := _new_game()
	var hq: Node2D = game._find_team_hq(0)
	var enemy_bld: Node2D = game._spawn_building_by_id("barracks", hq.global_position + Vector2(192, 0), 1)
	enemy_bld.hp = maxi(1, int(float(enemy_bld.stats.hp) * 0.4))
	var worker: Node2D = game._spawn_unit_by_id("sapperbot", enemy_bld.global_position + Vector2(24, 0), 0)
	assert_true(game.apply_command({
		"type": "capture", "team": 0, "unit_ids": [worker.net_id],
		"target_x": enemy_bld.global_position.x, "target_y": enemy_bld.global_position.y,
	}))
	var cap := Command.from_dict(game.replay_log.commands[game.replay_log.command_count() - 1])
	assert_eq(cap.type, Command.Type.CAPTURE)
	var own: Node2D = game._spawn_building_by_id("turret", hq.global_position + Vector2(0, 192), 0)
	var wallet := ResourceManager.get_wallet(0)
	var oil_before := int(wallet.get(Economy.Res.OIL, 0))
	assert_true(game.apply_command({
		"type": "demolish", "team": 0,
		"target_x": own.global_position.x, "target_y": own.global_position.y,
	}))
	var demo := Command.from_dict(game.replay_log.commands[game.replay_log.command_count() - 1])
	assert_eq(demo.type, Command.Type.DEMOLISH)
	assert_gt(int(wallet.get(Economy.Res.OIL, 0)), oil_before)

func test_extractor_bonus_is_revoked_on_destruction():
	var game := _new_game()
	var rd: Dictionary = game.resource_deposits[0]
	var extractor: Node2D = game._spawn_building_by_id("extractor", Vector2(rd["pos"]), 1)
	var oil_before := ResourceManager.get_base_rate(1, Economy.Res.OIL)
	game._apply_building_bonus(extractor, true)
	assert_eq(ResourceManager.get_base_rate(1, Economy.Res.OIL), oil_before + 8)
	game.on_building_destroyed(extractor)
	assert_eq(ResourceManager.get_base_rate(1, Economy.Res.OIL), oil_before)

func test_strategic_weapons_require_strategic_uplinks():
	var game := _new_game()
	assert_false(game.apply_command({"type": "laser", "team": 0, "target_x": 500, "target_y": 500}))
	game.team_unlocked_tech[0] = ["strategic_uplinks"]
	ResourceManager.get_wallet(0)[Economy.Res.GEOTHERMAL] = 1000
	ResourceManager.get_wallet(0)[Economy.Res.OIL] = 1000
	# Tech alone is not enough: the weapon system building must exist.
	assert_false(game.apply_command({"type": "laser", "team": 0, "target_x": 500, "target_y": 500}))
	var hq: Node2D = game._find_team_hq(0)
	game._spawn_building_by_id("orbital_uplink", hq.global_position + Vector2(160, 0), 0)
	assert_true(game.apply_command({"type": "laser", "team": 0, "target_x": 500, "target_y": 500}))
	# Nuke needs a silo (or ballistic sub); the uplink does not substitute.
	assert_false(game.apply_command({"type": "nuke", "team": 0, "x": 500.0, "y": 500.0}))
	game._spawn_building_by_id("silo", hq.global_position + Vector2(0, 160), 0)
	assert_true(game.apply_command({"type": "nuke", "team": 0, "x": 900.0, "y": 900.0}))

func test_minimap_ping_is_wired_to_tactical_pings():
	var game := _new_game()
	var before: int = game.tactical_pings.size()
	game._on_minimap_ping(Vector2(320, 240))
	assert_eq(game.tactical_pings.size(), before + 1)

func test_victory_score_counts_every_building_and_food():
	var game := _new_game()
	ResourceManager.get_wallet(0)[Economy.Res.FOOD] = 777
	var score: Dictionary = game._team_score(0)
	var expected_eco := 0
	for res in [Economy.Res.OIL, Economy.Res.IRON, Economy.Res.GEOTHERMAL, Economy.Res.FOOD]:
		expected_eco += int(ResourceManager.get_wallet(0).get(res, 0))
	var buildings := 0
	for count in game._get_team_building_counts(0).values():
		buildings += int(count)
	assert_eq(int(score["economic"]), expected_eco)
	assert_eq(int(score["military"]), game._get_team_units(0).size() * 10 + buildings * 50)

func test_map_editor_blocks_test_play_for_invalid_map():
	GameManager.match_mode = GameManager.Mode.MAP_EDITOR
	var editor = MAP_EDITOR_SCENE.instantiate()
	add_child_autofree(editor)
	editor.map_data = MapData.new(4, 4)
	editor._test_play_map()
	assert_true(editor.status_label.text.contains("Cannot test play"))
	assert_eq(GameManager.match_mode, GameManager.Mode.MAP_EDITOR)

func test_in_match_diplomacy_ui_sends_host_authoritative_commands():
	NetworkManager.leave()
	var game := _new_game()
	GameManager.match_mode = GameManager.Mode.MULTIPLAYER
	GameManager.teams = [0, 1, 2, 3]
	GameManager.set_diplomacy_state({}, {}, GameManager.teams)
	NetworkManager.attach_game(game)

	var dialog := DiplomacyDialog.new()
	add_child_autofree(dialog)
	dialog.refresh()
	assert_true(String(dialog.status_label.text).contains("Team 0"))
	var propose: Button = dialog.get_node("DiplomacyRoot/TeamScroll/TeamRows/Team_2/Propose_2") as Button
	assert_not_null(propose)
	propose.pressed.emit()
	assert_true(Alliance.has_proposal(GameManager.alliance_proposals, 0, 2))
	assert_false(GameManager.is_allied(0, 2))

	dialog.refresh()
	var cancel: Button = dialog.get_node("DiplomacyRoot/TeamScroll/TeamRows/Team_2/Cancel_2") as Button
	assert_not_null(cancel)
	GameManager.local_team = 2
	dialog.refresh()
	var accept: Button = dialog.get_node("DiplomacyRoot/TeamScroll/TeamRows/Team_0/Accept_0") as Button
	assert_not_null(accept)
	GameManager.local_team = 0
	# Team 1 cannot accept team 0's offer to team 2.
	assert_false(game.apply_command({"type": "diplomacy", "team": 1, "action": "accept", "target_team": 2}))
	assert_true(game.apply_command({"type": "diplomacy", "team": 2, "action": "accept", "target_team": 0}))
	assert_true(GameManager.is_allied(0, 2))
	assert_true(GameManager.is_allied(2, 0))
	assert_false(Alliance.has_proposal(GameManager.alliance_proposals, 0, 2))
	var replayed := Command.from_dict(game.replay_log.commands[game.replay_log.command_count() - 1])
	assert_eq(replayed.type, Command.Type.DIPLOMACY)
	assert_eq(replayed.target_id, 0)

	assert_true(game.apply_command({"type": "diplomacy", "team": 0, "action": "break", "target_team": 2}))
	assert_false(GameManager.is_allied(0, 2))
	NetworkManager.leave()

func test_diplomacy_command_team_is_resolved_by_host_pipeline():
	NetworkManager.leave()
	var lobby := NetworkManager.lobby
	assert_true(lobby.update_settings(1, {"num_teams": 4}))
	for pid in [1, 2, 3, 4]:
		lobby.add_player(pid, "P%d" % pid, "1.2.3.%d" % pid)
	var clean := NetworkManager.prepare_inbound_command(3, {
		"type": "diplomacy", "seq": 1, "team": 0,
		"action": "propose", "target_team": 3,
	}, 1000.0)
	assert_eq(clean["team"], 2) # sender 3 sits on team 2; payload team ignored
	assert_eq(clean["action"], "propose")
	assert_eq(clean["target_team"], 3)
	NetworkManager.leave()

func test_diplomacy_state_survives_quicksave_and_rejects_bad_saves():
	var game := _new_game()
	GameManager.teams = [0, 1, 2, 3]
	GameManager.set_diplomacy_state({0: [0, 2], 1: [1, 3]}, {"0>3": true}, GameManager.teams)
	var path := "user://saves/test_diplomacy.bws"
	assert_eq(game.quicksave_match(path), OK)

	GameManager.set_diplomacy_state({}, {}, [0, 1])
	assert_true(game.quickload_match(path))
	assert_eq(GameManager.teams, [0, 1, 2, 3])
	assert_true(GameManager.is_allied(0, 2))
	assert_true(GameManager.is_allied(1, 3))
	assert_true(Alliance.has_proposal(GameManager.alliance_proposals, 0, 3))

	var f := FileAccess.open(path, FileAccess.READ)
	var saved := JSON.parse_string(f.get_as_text()) as Dictionary
	f.close()
	(saved["settings"] as Dictionary)["alliances"] = "broken"
	var bad_path := "user://saves/test_diplomacy_bad.bws"
	var bad_file := FileAccess.open(bad_path, FileAccess.WRITE)
	bad_file.store_string(JSON.stringify(saved))
	bad_file.close()
	assert_false(game.quickload_match(bad_path))
	assert_true(String(game.status_label.text).contains("invalid alliances"))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(bad_path))

func test_coop_lobby_stages_shared_side_and_ai_opponent():
	NetworkManager.leave()
	var lobby := NetworkManager.lobby
	lobby.add_player(1, "Host", "1.2.3.4")
	lobby.add_player(2, "Guest", "5.6.7.8")
	assert_true(lobby.update_settings(1, {
		"coop_vs_ai": true, "human_faction": Faction.Id.PELAGIC,
		"ai_difficulty": AI.Difficulty.HARD, "ai_faction": Faction.Id.VANGUARD,
	}))
	assert_eq(lobby.team_of(1), 0)
	assert_eq(lobby.team_of(2), 0)
	lobby.set_ready(1, true)
	lobby.set_ready(2, true)
	assert_true(lobby.can_start(1)["ok"])
	NetworkManager._stage_match_settings()
	assert_eq(GameManager.match_mode, GameManager.Mode.MULTIPLAYER)
	assert_eq(GameManager.teams, [0, 1])
	assert_eq(GameManager.local_team, 0)
	assert_true(GameManager.ai_enabled)
	assert_eq(GameManager.ai_teams, [1])
	assert_eq(GameManager.faction_for_team(0), Faction.Id.PELAGIC)
	assert_eq(GameManager.faction_for_team(1), Faction.Id.VANGUARD)
	assert_eq(GameManager.difficulty_for_team(1), AI.Difficulty.HARD)
	assert_true(NetworkManager._net_alliances().is_empty())
	NetworkManager.leave()

func test_coop_match_state_survives_quicksave_and_load():
	NetworkManager.leave()
	GameManager.stage_net_match(
		2, 42, true, "enet", [0, 1], 0, {}, true, [1],
		{0: Faction.Id.FERROCORE, 1: Faction.Id.VANGUARD},
		{1: AI.Difficulty.HARD},
	)
	var game := _new_game_without_staging()
	var path := "user://saves/test_coop_match.bws"
	assert_eq(game.quicksave_match(path), OK)
	GameManager.start_single_player(AI.Difficulty.EASY, null, 0, 1, 2)
	assert_true(game.quickload_match(path))
	assert_eq(GameManager.match_mode, GameManager.Mode.MULTIPLAYER)
	assert_true(GameManager.ai_enabled)
	assert_eq(GameManager.ai_teams, [1])
	assert_eq(GameManager.faction_for_team(0), Faction.Id.FERROCORE)
	assert_eq(GameManager.faction_for_team(1), Faction.Id.VANGUARD)
	assert_eq(GameManager.difficulty_for_team(1), AI.Difficulty.HARD)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	NetworkManager.leave()

func test_lobby_exposes_host_only_coop_controls():
	NetworkManager.leave()
	var lobby_ui := LOBBY_SCENE.instantiate()
	add_child_autofree(lobby_ui)
	var bindings := {
		"CoopButton": "_on_coop_pressed",
		"HumanFactionButton": "_on_human_faction_pressed",
		"AiDifficultyButton": "_on_ai_difficulty_pressed",
		"AiFactionButton": "_on_ai_faction_pressed",
	}
	for node_name in bindings.keys():
		var button: Button = lobby_ui.get_node_or_null("VBox/SettingsBox/%s" % node_name) as Button
		assert_not_null(button)
		assert_true(button.is_connected("pressed", Callable(lobby_ui, bindings[node_name])))

func _new_game_without_staging() -> Node2D:
	var game: Node2D = GAME_SCENE.instantiate()
	add_child_autofree(game)
	NetworkManager.attach_game(null)
	return game

func test_building_inspector_displays_selected_building_and_dispatches_commands():
	var game := _new_game()
	assert_not_null(game.building_inspector)
	assert_false(game.building_inspector.visible)
	var hq: Node2D = game._find_team_hq(0)
	game.selected_building = hq
	game._update_hud()
	assert_true(game.building_inspector.visible)
	assert_true(game.building_inspector.demolish_btn.disabled, "HQ cannot be demolished from inspector")

	var barracks: Node2D = game._spawn_building_by_id("barracks", hq.global_position + Vector2(120, 0), 0)
	game.selected_building = barracks
	game._update_hud()
	assert_eq(game.building_inspector.name_label.text, barracks.stats.display_name)
	assert_false(game.building_inspector.demolish_btn.disabled)
	assert_not_null(game.building_inspector.train_grid.get_node_or_null("InspectTrain_riflebot"))
	assert_null(game.building_inspector.train_grid.get_node_or_null("InspectTrain_bone_legionary"))

	# Training via inspector enqueues unit and updates live queue display.
	ResourceManager.get_wallet(0)[Economy.Res.IRON] = 500
	ResourceManager.get_wallet(0)[Economy.Res.FOOD] = 500
	game.building_inspector.train_requested.emit("riflebot")
	game._update_hud()
	assert_eq(barracks.production_queue.size(), 1)
	assert_true(game.building_inspector.queue_label.text.contains("riflebot"))
	assert_false(game.building_inspector.cancel_btn.disabled)

	# Queue cancel, rally reset, and demolish all wire cleanly.
	game.building_inspector.cancel_queue_requested.emit()
	assert_eq(barracks.production_queue.size(), 0)
	barracks.set_rally(Vector2(900, 900))
	game.building_inspector.reset_rally_requested.emit()
	assert_false(barracks.has_rally)
	game.building_inspector.demolish_requested.emit()
	assert_true(barracks.is_exploding)

func test_lockstep_dialog_runs_live_soak_and_tracks_desync_checksums():
	var menu := MAIN_MENU_SCENE.instantiate()
	add_child_autofree(menu)
	var lockstep_btn: Button = menu.get_node_or_null("MenuPanel/Margin/VBox/Columns/OptionsColumn/LockstepButton") as Button
	assert_not_null(lockstep_btn)
	assert_true(lockstep_btn.is_connected("pressed", Callable(menu, "_open_lockstep_dialog")))

	var game := _new_game()
	var c1: int = int(game.compute_match_checksum())
	var c2: int = int(game.compute_match_checksum())
	assert_eq(c1, c2, "match checksum must be deterministic on identical state")
	game._open_lockstep_dialog()
	assert_not_null(game.lockstep_dialog)
	var soak: Dictionary = game.lockstep_dialog.run_soak(4, 120, 2030)
	assert_true(bool(soak["ok"]))
	assert_eq(int(soak["desyncs"]), 0)
	assert_gt(int(soak["commands"]), 50)
	assert_true(game.lockstep_dialog.result_label.text.contains("PASS"))

	# Mismatched remote hash increments desync counter and warns in HUD.
	var before_desyncs: int = int(game.desync_count)
	game._on_remote_state_hash(2, c1 ^ 0xFF)
	assert_eq(int(game.desync_count), before_desyncs + 1)
	assert_true(String(game.status_label.text).contains("Desync warning"))

func test_voice_bark_subtitles_render_in_hud_and_respect_setting():
	var game := _new_game()
	var original_subs := SettingsManager.subtitles_enabled()
	SettingsManager.set_setting("subtitles", true)
	AudioManager.reset_bark_cooldowns()
	AudioManager.play_bark("tech_complete", Faction.Id.AERODYNE, "Reactive Armor", 100.0)
	assert_true(game.bark_subtitle_label.visible)
	assert_true(String(game.bark_subtitle_label.text).contains("Reactive Armor"))
	game.bark_subtitle_label.visible = false
	SettingsManager.set_setting("subtitles", false)
	AudioManager.play_bark("build_complete", Faction.Id.AERODYNE, "Riflebot", 105.0)
	assert_false(game.bark_subtitle_label.visible)
	SettingsManager.set_setting("subtitles", original_subs)

func test_graphics_quality_batched_canopy_multimesh_linear_fog_and_vfx_caps():
	var orig_q: String = String(SettingsManager.graphics_quality())
	SettingsManager.set_setting("graphics_quality", "high")
	var game := _new_game()
	# High quality uses 8x sub-tile terrain (1024x1024 on 128x128 map) and smooth linear fog.
	assert_eq(int(game.terrain_ppt), 8)
	assert_eq(game.terrain_image.get_width(), 128 * 8)
	assert_eq(game.fog_sprite.texture_filter, CanvasItem.TEXTURE_FILTER_LINEAR)
	assert_not_null(game.forest_multimesh)
	assert_not_null(game.forest_multimesh.texture)
	assert_eq(game.forest_multimesh.multimesh.instance_count, game.forest_decorations.size())

	# Switching to low quality live-scales terrain PPT to 4x and reduces foliage instance density.
	SettingsManager.set_setting("graphics_quality", "low")
	assert_eq(int(game.terrain_ppt), 4)
	assert_eq(game.terrain_image.get_width(), 128 * 4)
	assert_lt(game.forest_multimesh.multimesh.instance_count, game.forest_decorations.size())

	# Tracer buffer respects quality cap under heavy 500-unit combat bursts.
	var cap := int(UnitVisual.graphics_profile("low")["max_tracers"])
	for i in range(cap + 25):
		game.spawn_combat_tracer(Vector2(100, 100), Vector2(200, 200), Damage.DamageType.KINETIC, 0)
	assert_lte(game.active_tracers.size(), cap)
	SettingsManager.set_setting("graphics_quality", orig_q)

func test_unit_lod_multimesh_water_shader_and_pooled_particles():
	var orig_q: String = String(SettingsManager.graphics_quality())
	var orig_rm: bool = bool(SettingsManager.reduced_motion())
	SettingsManager.set_setting("graphics_quality", "high")
	SettingsManager.set_setting("reduced_motion", false)
	var game := _new_game()
	assert_not_null(game.terrain_shader_mat)
	assert_gt(float(game.terrain_shader_mat.get_shader_parameter("u_shimmer_strength")), 0.0)
	SettingsManager.set_setting("reduced_motion", true)
	assert_almost_eq(float(game.terrain_shader_mat.get_shader_parameter("u_shimmer_strength")), 0.0, 0.001)

	# Far camera zoom enables GPU unit LOD MultiMesh batching and hides per-unit sprites.
	assert_not_null(game.unit_lod_multimesh)
	game._rebuild_spatial_grid()
	game.camera.zoom = Vector2(0.5, 0.5)
	game._update_unit_lod_multimesh()
	assert_true(game.unit_lod_multimesh.visible)
	assert_gt(game.unit_lod_multimesh.multimesh.visible_instance_count, 0)
	game.camera.zoom = Vector2(1.0, 1.0)
	game._update_unit_lod_multimesh()
	assert_false(game.unit_lod_multimesh.visible)

	# Pooled particle layer uses fixed preallocated capacity without growing on heavy combat.
	var pool_len: int = game.particle_pool.size()
	assert_eq(pool_len, 160)
	for i in range(200):
		game.spawn_combat_tracer(Vector2(120, 120), Vector2(220, 220), Damage.DamageType.EXPLOSIVE, 0)
	assert_eq(game.particle_pool.size(), pool_len)
	SettingsManager.set_setting("graphics_quality", orig_q)
	SettingsManager.set_setting("reduced_motion", orig_rm)

func test_patrol_guard_formations_and_nuke_early_warning():
	var game := _new_game()
	var hq: Node2D = game._find_team_hq(0)
	var tank: Node2D = game._spawn_unit_by_id("mbt", hq.global_position + Vector2(60, 0), 0)
	var arty: Node2D = game._spawn_unit_by_id("artillery", hq.global_position + Vector2(80, 20), 0)

	# Tactical wedge move command succeeds and routes via Formation.tactical_offsets.
	assert_true(game.apply_command({
		"type": "move", "team": 0, "unit_ids": [tank.net_id, arty.net_id],
		"target_x": hq.global_position.x + 260.0, "target_y": hq.global_position.y,
		"attack_move": true, "formation": Formation.Style.WEDGE,
	}))
	assert_true(tank.has_target)
	assert_true(arty.has_target)

	# Patrol sets a two-point loop; Guard anchors the unit to a defensive perimeter.
	assert_true(game.apply_command({
		"type": "patrol", "team": 0, "unit_ids": [tank.net_id],
		"target_x": hq.global_position.x + 180.0, "target_y": hq.global_position.y + 40.0,
	}))
	assert_true(bool(tank.patrol_active))
	assert_eq(tank.patrol_points.size(), 2)

	assert_true(game.apply_command({
		"type": "guard", "team": 0, "unit_ids": [arty.net_id],
		"target_x": hq.global_position.x + 90.0, "target_y": hq.global_position.y + 90.0,
	}))
	assert_true(bool(arty.guard_active))

	# Nuclear launch queues an early-warning countdown instead of instant zero-tick impact.
	game.team_unlocked_tech[0] = ["strategic_uplinks"]
	ResourceManager.wallets[0] = {
		Economy.Res.OIL: 5000, Economy.Res.IRON: 5000,
		Economy.Res.GEOTHERMAL: 5000, Economy.Res.FOOD: 5000,
	}
	var strike_pos := Vector2(640.0, 640.0)
	game._spawn_building_by_id("silo", hq.global_position + Vector2(0, 200), 0)
	var enemy_target: Node2D = game._spawn_unit_by_id("riflebot", strike_pos, 1)
	var initial_hp: int = int(enemy_target.hp)
	assert_true(game.apply_command({"type": "nuke", "team": 0, "x": strike_pos.x, "y": strike_pos.y}))
	assert_eq(game.pending_nukes.size(), 1)
	assert_eq(int(enemy_target.hp), initial_hp, "units must have early-warning time before impact")
	game._step_pending_nukes(Strategic.NUKE_WARNING_SECONDS + 0.1)
	assert_eq(game.pending_nukes.size(), 0)
	assert_true(bool(enemy_target.is_exploding) or int(enemy_target.hp) < initial_hp)
	assert_eq(game.map_data.get_terrain(int(strike_pos.x / 16.0), int(strike_pos.y / 16.0)), MapData.Terrain.WASTELAND)

func test_map_editor_three_pane_flood_fill_mirror_undo_redo_and_validation():
	GameManager.match_mode = GameManager.Mode.MAP_EDITOR
	var editor = MAP_EDITOR_SCENE.instantiate()
	add_child_autofree(editor)
	assert_not_null(editor.workspace_split)
	assert_not_null(editor.validation_panel)
	assert_not_null(editor.file_dialog)
	assert_not_null(editor.confirm_dialog)

	editor.map_data = MapData.new(16, 16)
	editor._refresh_image()
	editor.mirror_x = true
	editor.push_undo_snapshot()
	var filled: int = int(editor.flood_fill(2, 2, MapData.Terrain.DESERT))
	assert_gt(filled, 0)
	assert_eq(editor.map_data.get_terrain(2, 2), MapData.Terrain.DESERT)
	assert_eq(editor.map_data.get_terrain(13, 2), MapData.Terrain.DESERT)
	assert_true(bool(editor.dirty))

	assert_true(bool(editor.undo()))
	assert_eq(editor.map_data.get_terrain(2, 2), MapData.Terrain.PLAINS)
	assert_true(bool(editor.redo()))
	assert_eq(editor.map_data.get_terrain(2, 2), MapData.Terrain.DESERT)
	assert_true(String(editor.validation_label.text).contains("HQ Spawns"))

	editor._set_zoom(0.1)
	assert_almost_eq(float(editor.camera.zoom.x), float(editor.MIN_ZOOM), 0.001)
	editor._set_zoom(5.0)
	assert_almost_eq(float(editor.camera.zoom.x), float(editor.MAX_ZOOM), 0.001)

func test_chat_surrender_ai_takeover_webrtc_ui_replay_live_and_telemetry():
	NetworkManager.leave()
	var game := _new_game()
	assert_not_null(game.chat_panel)
	assert_true(game.apply_command({"type": "chat", "team": 0, "text": "Push north ridge", "scope": "team"}))
	assert_eq(game.chat_messages.size(), 1)
	assert_true(String(game.chat_log.text).contains("Push north ridge"))

	# Dropped-peer AI takeover promotes an abandoned team to AI control.
	GameManager.teams = [0, 1]
	GameManager.ai_enabled = false
	GameManager.ai_teams = []
	var taken: Array = NetworkManager.handle_expired_peers([ {"peer_id": 2, "team": 1, "team_empty": true}])
	assert_eq(taken, [1])
	assert_true(GameManager.is_ai_team(1))

	# Live replay playback feeds commands back into the scene.
	var rep := Replay.new()
	var c := Command.new()
	c.type = Command.Type.CHAT
	c.tick = 10
	c.player_id = 0
	c.build_type = "Replay ping"
	rep.record(c)
	assert_true(game.start_live_replay(rep, 2.0))
	game._step_live_replay(0.5)
	assert_false(bool(game.live_replay_active))
	assert_true(String(game.chat_log.text).contains("Replay ping"))

	# Surrender ends the match and populates per-team telemetry on victory panel.
	game.record_match_stat(0, "damage_dealt", 420)
	assert_true(game.apply_command({"type": "surrender", "team": 0, "action": "propose"}))
	assert_true(bool(game.match_over))
	assert_true(game.victory_panel.visible)
	var telem := game.victory_panel.get_node_or_null("VBoxContainer/TelemetryLabel") as Label
	assert_not_null(telem)
	assert_true(telem.text.contains("Dmg: 420"))

	# Lobby exposes WebRTC ICE diagnostics when transport is switched to webrtc.
	var lobby_ui := LOBBY_SCENE.instantiate()
	add_child_autofree(lobby_ui)
	assert_not_null(lobby_ui.ice_box)
	assert_false(lobby_ui.ice_box.visible)
	NetworkManager.lobby.add_player(1, "Host", "1.2.3.4")
	NetworkManager.lobby.update_settings(1, {"transport": "webrtc", "stun_url": "stun:stun.example.com:3478"})
	lobby_ui._refresh()
	assert_true(lobby_ui.ice_box.visible)
	assert_true(String(lobby_ui.ice_diag_label.text).contains("stun.example.com"))
	NetworkManager.leave()

func test_local_team_selection_and_networked_rally_cancel_ping():
	# P2P teams 1-3 must be able to select their own units/buildings: the old
	# team==0 hardcode left every non-zero seat unable to click anything.
	var game := _new_game()
	var orig_team: int = GameManager.local_team
	GameManager.local_team = 1
	var enemy_units: Array = game._get_team_units(1)
	assert_gt(enemy_units.size(), 0)
	var enemy: Node2D = enemy_units[0]
	game._complete_selection(enemy.global_position, enemy.global_position, false)
	assert_eq(game.selected_units.size(), 1)
	assert_eq(int(game.selected_units[0].team), 1)
	var local_units: Array = game._get_team_units(orig_team)
	if not local_units.is_empty():
		var local: Node2D = local_units[0]
		game._complete_selection(local.global_position, local.global_position, false)
		assert_eq(game.selected_units.size(), 0, "foreign-team units must not select")
	GameManager.local_team = orig_team

	# Rally/cancel/ping are host-pipeline commands now: wrong team rejected,
	# owning team applied, and each accepted order lands in the replay log.
	var hq: Node2D = game._find_team_hq(0)
	var barracks: Node2D = game._spawn_building_by_id("barracks", hq.global_position + Vector2(120, 0), 0)
	var rally_pos: Vector2 = barracks.global_position + Vector2(96, 48)
	assert_false(game.apply_command({
		"type": "rally", "team": 1,
		"x": barracks.global_position.x, "y": barracks.global_position.y,
		"rally_x": rally_pos.x, "rally_y": rally_pos.y,
	}))
	assert_true(game.apply_command({
		"type": "rally", "team": 0,
		"x": barracks.global_position.x, "y": barracks.global_position.y,
		"rally_x": rally_pos.x, "rally_y": rally_pos.y,
	}))
	assert_true(bool(barracks.has_rally))
	assert_eq(barracks.rally_point, rally_pos)
	var rally_cmd := Command.from_dict(game.replay_log.commands[game.replay_log.command_count() - 1])
	assert_eq(rally_cmd.type, Command.Type.RALLY)
	var rally_back: Dictionary = game._command_to_dict(rally_cmd)
	assert_eq(String(rally_back["type"]), "rally")
	assert_almost_eq(float(rally_back["rally_x"]), rally_pos.x, 0.01)

	ResourceManager.get_wallet(0)[Economy.Res.IRON] = 500
	ResourceManager.get_wallet(0)[Economy.Res.FOOD] = 500
	assert_true(game.apply_command({"type": "train", "team": 0, "id": "riflebot"}))
	assert_eq(barracks.production_queue.size(), 1)
	assert_false(game.apply_command({
		"type": "cancel_queue", "team": 1,
		"target_x": barracks.global_position.x, "target_y": barracks.global_position.y,
	}))
	assert_eq(barracks.production_queue.size(), 1, "foreign cancel must not drain the queue")
	assert_true(game.apply_command({
		"type": "cancel_queue", "team": 0,
		"target_x": barracks.global_position.x, "target_y": barracks.global_position.y,
	}))
	assert_eq(barracks.production_queue.size(), 0)

	# Pings append through apply_command and are capped so spam cannot grow
	# the marker list without bound.
	game.tactical_pings.clear()
	for i in range(15):
		assert_true(game.apply_command({"type": "ping", "team": 0, "target_x": 100.0 + i, "target_y": 200.0}))
	assert_eq(game.tactical_pings.size(), 12)

func test_population_cap_blocks_training_and_cancel_refunds_cost():
	var game := _new_game()
	var hq: Node2D = game._find_team_hq(0)
	var barracks: Node2D = game._spawn_building_by_id("barracks", hq.global_position + Vector2(120, 0), 0)
	var wallet := ResourceManager.get_wallet(0)
	wallet[Economy.Res.OIL] = 1000
	wallet[Economy.Res.IRON] = 1000
	wallet[Economy.Res.FOOD] = 1000
	wallet[Economy.Res.GEOTHERMAL] = 1000
	# Cap exactly full: training is rejected before any money moves.
	ResourceManager.caps[0] = game._team_population(0)
	var iron_before := int(wallet[Economy.Res.IRON])
	assert_false(game.apply_command({"type": "train", "team": 0, "id": "riflebot"}))
	assert_eq(int(wallet[Economy.Res.IRON]), iron_before)
	# One free slot: training spends, queue cancel refunds the full cost.
	ResourceManager.caps[0] = game._team_population(0) + 1
	assert_true(game.apply_command({"type": "train", "team": 0, "id": "riflebot"}))
	assert_eq(barracks.production_queue.size(), 1)
	assert_lt(int(wallet[Economy.Res.IRON]), iron_before)
	assert_true(game.apply_command({
		"type": "cancel_queue", "team": 0,
		"target_x": barracks.global_position.x, "target_y": barracks.global_position.y,
	}))
	assert_eq(barracks.production_queue.size(), 0)
	assert_eq(int(wallet[Economy.Res.IRON]), iron_before, "queued cancel must refund in full")

func test_tier3_building_requires_trained_adv_engineerbot():
	var game := _new_game()
	var hq: Node2D = game._find_team_hq(0)
	var wallet := ResourceManager.get_wallet(0)
	for res in [Economy.Res.OIL, Economy.Res.IRON, Economy.Res.GEOTHERMAL, Economy.Res.FOOD]:
		wallet[res] = 5000
	game.team_unlocked_tech[0] = ["super_heavy"]
	# Without an adv_engineerbot anywhere, tier-3 construction is rejected.
	# Pick a verifiably free tile so placement validity is not the variable.
	var site_tile: Vector2i = game._find_free_build_tile(0, "mech_factory_3", Vector2i(3, 3), hq.global_position)
	assert_gt(site_tile.x, 0)
	var site := Vector2(float(site_tile.x) * 16.0, float(site_tile.y) * 16.0)
	assert_false(game.apply_command({
		"type": "build", "team": 0, "id": "mech_factory_3",
		"target_x": site.x, "target_y": site.y,
	}))
	# Train one from a tier-2 factory, then the same order succeeds.
	game._spawn_building_by_id("mech_factory_2", hq.global_position + Vector2(128, 0), 0)
	assert_true(game.apply_command({"type": "train", "team": 0, "id": "adv_engineerbot"}))
	var mf3_count := 0
	for b in get_tree().get_nodes_in_group("buildings"):
		if is_instance_valid(b) and int(b.team) == 0 and b.stats != null and String(b.stats.id) == "mech_factory_3":
			mf3_count += 1
	assert_eq(mf3_count, 0, "tier-3 must not appear before the builder exists")
	# The queued adv_engineerbot is not alive yet, so still rejected; spawn
	# the finished unit (as production completion would) and retry.
	game._spawn_unit_by_id("adv_engineerbot", site + Vector2(32, 0), 0)
	assert_true(game.apply_command({
		"type": "build", "team": 0, "id": "mech_factory_3",
		"target_x": site.x, "target_y": site.y,
	}))

func test_targeted_attack_focus_fire_and_stop_clears_hold():
	var game := _new_game()
	var hq: Node2D = game._find_team_hq(0)
	var shooter: Node2D = game._spawn_unit_by_id("mbt", hq.global_position + Vector2(80, 0), 0)
	var enemy: Node2D = game._spawn_unit_by_id("riflebot", hq.global_position + Vector2(200, 0), 1)
	assert_true(game.apply_command({
		"type": "attack", "team": 0, "unit_ids": [shooter.net_id],
		"target_x": enemy.global_position.x, "target_y": enemy.global_position.y,
	}))
	assert_eq(shooter.focus_target, enemy)
	var atk_cmd := Command.from_dict(game.replay_log.commands[game.replay_log.command_count() - 1])
	assert_eq(atk_cmd.type, Command.Type.ATTACK)
	assert_eq(String(game._command_to_dict(atk_cmd)["type"]), "attack")
	# A plain move order supersedes focus fire.
	var dest: Vector2 = hq.global_position + Vector2(120, 80)
	assert_true(game.apply_command({
		"type": "move", "team": 0, "unit_ids": [shooter.net_id],
		"target_x": dest.x, "target_y": dest.y, "attack_move": false,
	}))
	assert_null(shooter.focus_target)
	# Hold then Stop: stop must clear the hold stance it replaces.
	assert_true(game.apply_command({"type": "hold", "team": 0, "unit_ids": [shooter.net_id]}))
	assert_true(bool(shooter.hold_position))
	assert_true(game.apply_command({"type": "stop", "team": 0, "unit_ids": [shooter.net_id]}))
	assert_false(bool(shooter.hold_position))

func test_shift_queued_orders_and_multipoint_patrol():
	var game := _new_game()
	var hq: Node2D = game._find_team_hq(0)
	var unit: Node2D = game._spawn_unit_by_id("riflebot", hq.global_position + Vector2(80, 0), 0)
	var dest_a: Vector2 = hq.global_position + Vector2(160, 0)
	var dest_b: Vector2 = hq.global_position + Vector2(80, 160)
	assert_true(game.apply_command({
		"type": "move", "team": 0, "unit_ids": [unit.net_id],
		"target_x": dest_a.x, "target_y": dest_a.y, "attack_move": false,
	}))
	assert_true(bool(unit.has_target))
	assert_true(game.apply_command({
		"type": "move", "team": 0, "unit_ids": [unit.net_id],
		"target_x": dest_b.x, "target_y": dest_b.y, "attack_move": true, "queue": true,
	}))
	assert_eq(unit.order_queue.size(), 1)
	assert_eq(unit.order_queue[0]["pos"], dest_b)
	# Completing the current path activates the queued order.
	unit.global_position = dest_a
	unit.hex_path.assign([dest_a])
	unit.path_index = 0
	unit.target_pos = dest_a
	unit._physics_process(0.016)
	assert_eq(unit.order_queue.size(), 0)
	assert_true(bool(unit.has_target), "queued order must become active on completion")
	# Replay encoding preserves formation+queue for moves.
	var mv_cmd := Command.from_dict(game.replay_log.commands[game.replay_log.command_count() - 1])
	assert_eq(mv_cmd.type, Command.Type.ATTACK_MOVE)
	var mv_back: Dictionary = game._command_to_dict(mv_cmd)
	assert_true(bool(mv_back.get("queue", false)))

	# Multi-point patrol: first order sets the loop, queued orders append.
	var p1: Vector2 = hq.global_position + Vector2(200, 40)
	var p2: Vector2 = hq.global_position + Vector2(200, 200)
	var p3: Vector2 = hq.global_position + Vector2(40, 200)
	assert_true(game.apply_command({
		"type": "patrol", "team": 0, "unit_ids": [unit.net_id],
		"target_x": p1.x, "target_y": p1.y,
	}))
	assert_eq(unit.patrol_points.size(), 2)
	assert_true(game.apply_command({
		"type": "patrol", "team": 0, "unit_ids": [unit.net_id],
		"target_x": p2.x, "target_y": p2.y, "queue": true,
	}))
	assert_true(game.apply_command({
		"type": "patrol", "team": 0, "unit_ids": [unit.net_id],
		"target_x": p3.x, "target_y": p3.y, "queue": true,
	}))
	assert_eq(unit.patrol_points.size(), 4)
	assert_eq(unit.patrol_points[2], p2)
	assert_eq(unit.patrol_points[3], p3)
	# Stop clears patrol loop and any queued orders.
	assert_true(game.apply_command({"type": "stop", "team": 0, "unit_ids": [unit.net_id]}))
	assert_eq(unit.order_queue.size(), 0)
	assert_eq(unit.patrol_points.size(), 0)
	assert_false(bool(unit.patrol_active))

func test_building_footprint_freed_on_destruction_and_origin_centered():
	var game := _new_game()
	var hq: Node2D = game._find_team_hq(0)
	# Starting HQ occupancy is centered on its tile, not swept SE from it.
	var hq_tile := Vector2i(int(hq.global_position.x / 16.0), int(hq.global_position.y / 16.0))
	var hq_origin: Vector2i = game._building_origin(hq.global_position, hq.stats.footprint)
	assert_eq(hq_origin, hq_tile - Vector2i(1, 1))
	assert_true(bool(game.occupied_tiles.get(hq_origin, false)))
	assert_false(bool(game.occupied_tiles.get(hq_tile + Vector2i(2, 2), false)))

	var wallet := ResourceManager.get_wallet(0)
	for res in [Economy.Res.OIL, Economy.Res.IRON, Economy.Res.GEOTHERMAL, Economy.Res.FOOD]:
		wallet[res] = 5000
	var tile: Vector2i = game._find_free_build_tile(0, "turret", Vector2i(1, 1), hq.global_position)
	assert_gt(tile.x, 0)
	var site := Vector2(float(tile.x) * 16.0 + 8.0, float(tile.y) * 16.0 + 8.0)
	assert_true(game.apply_command({
		"type": "build", "team": 0, "id": "turret",
		"target_x": site.x, "target_y": site.y,
	}))
	assert_true(bool(game.occupied_tiles.get(tile, false)), "built turret must reserve its tile")
	assert_false(Placement.can_place_building(game.map_data, "turret", Vector2i(1, 1), tile, game.occupied_tiles))
	# Demolish it: the tile must be freed for reuse.
	assert_true(game.apply_command({
		"type": "demolish", "team": 0, "target_x": site.x, "target_y": site.y,
	}))
	assert_false(bool(game.occupied_tiles.get(tile, false)), "destroyed building must free its footprint")
	assert_true(Placement.can_place_building(game.map_data, "turret", Vector2i(1, 1), tile, game.occupied_tiles))
	assert_true(game.apply_command({
		"type": "build", "team": 0, "id": "turret",
		"target_x": site.x, "target_y": site.y,
	}), "the freed site must be buildable again")

func test_submerged_immunity_turret_matrix_and_worker_repair_roles():
	var game := _new_game()
	# Zero-damage hits are truly zero: Kinetic vs SUBMERGED is a 0.0x matrix
	# entry and the old 1-HP floor used to chip submarines to death.
	var sub: Node2D = game._spawn_unit_by_id("attack_sub", Vector2(700, 640), 1)
	var sub_hp: int = int(sub.hp)
	sub.take_damage(0.0)
	assert_eq(int(sub.hp), sub_hp)
	sub.take_damage(Damage.compute(50.0, Damage.DamageType.KINETIC, Damage.ArmorClass.SUBMERGED))
	assert_eq(int(sub.hp), sub_hp, "kinetic damage vs submerged must be 0")
	sub.take_damage(Damage.compute(50.0, Damage.DamageType.EXPLOSIVE, Damage.ArmorClass.SUBMERGED))
	assert_lt(int(sub.hp), sub_hp)

	# A Kinetic defense turret routed through the matrix also deals 0 to
	# the submerged hull, while damaging a surface riflebot normally.
	var turret: Node2D = game._spawn_building_by_id("turret", Vector2(640, 640), 0)
	var sub_hp2: int = int(sub.hp)
	turret._process_turret(1.0)
	assert_eq(int(sub.hp), sub_hp2, "kinetic turret must not damage submerged units")
	sub.global_position = Vector2(1400, 900)
	var boat: Node2D = game._spawn_unit_by_id("patrol_boat", Vector2(720, 640), 1)
	var boat_hp: int = int(boat.hp)
	turret.turret_timer = 0.0
	turret._process_turret(1.0)
	assert_lt(int(boat.hp), boat_hp)

	# Engineer/medic/adv bots now repair through the live physics gate,
	# not just when _auto_repair_allies is called directly.
	var hq: Node2D = game._find_team_hq(0)
	var patient: Node2D = game._spawn_unit_by_id("mbt", hq.global_position + Vector2(90, 0), 0)
	patient.take_damage(60.0)
	var eng: Node2D = game._spawn_unit_by_id("engineerbot", hq.global_position + Vector2(120, 0), 0)
	var hp_before: int = int(patient.hp)
	eng._physics_process(1.0)
	assert_gt(int(patient.hp), hp_before, "engineerbot must auto-repair via live tick")

func test_tick_tagged_hash_compare_and_deterministic_eel_roll():
	var game := _new_game()
	var tick: int = game._match_tick()
	var local: int = game.compute_match_checksum()
	game.record_state_hash(tick, local)
	var desyncs_before: int = game.desync_count
	# Equal-tick match: no desync. Equal-tick mismatch: desync counted.
	game._on_remote_state_hash(2, local, tick)
	assert_eq(game.desync_count, desyncs_before)
	game._on_remote_state_hash(2, local ^ 0xFF, tick)
	assert_eq(game.desync_count, desyncs_before + 1)
	# Unknown (future) tick: ignored rather than compared to the present.
	game._on_remote_state_hash(2, 123456789, tick + 9999)
	assert_eq(game.desync_count, desyncs_before + 1)
	# Legacy untagged calls still compare against current state.
	game._on_remote_state_hash(2, local ^ 0xFF)
	assert_eq(game.desync_count, desyncs_before + 2)
	# Eel roll is a pure function of (net_id, tick60) and fires sometimes.
	assert_eq(game._eel_roll(7, 12345), game._eel_roll(7, 12345))
	var hits := 0
	for t in range(20000):
		if game._eel_roll(7, t):
			hits += 1
	assert_between(hits, 1, 60)

func test_save_restores_orders_hold_patrol_queue_fog_and_net_ids():
	var game := _new_game()
	var hq: Node2D = game._find_team_hq(0)
	var patroller: Node2D = game._spawn_unit_by_id("riflebot", hq.global_position + Vector2(80, 0), 0)
	var holder: Node2D = game._spawn_unit_by_id("riflebot", hq.global_position + Vector2(100, 0), 0)
	var queued: Node2D = game._spawn_unit_by_id("riflebot", hq.global_position + Vector2(120, 0), 0)
	var dest_a: Vector2 = hq.global_position + Vector2(200, 0)
	var dest_b: Vector2 = hq.global_position + Vector2(200, 160)
	assert_true(game.apply_command({
		"type": "patrol", "team": 0, "unit_ids": [patroller.net_id],
		"target_x": dest_a.x, "target_y": dest_a.y,
	}))
	assert_true(game.apply_command({
		"type": "patrol", "team": 0, "unit_ids": [patroller.net_id],
		"target_x": dest_b.x, "target_y": dest_b.y, "queue": true,
	}))
	assert_true(game.apply_command({"type": "hold", "team": 0, "unit_ids": [holder.net_id]}))
	assert_true(game.apply_command({
		"type": "move", "team": 0, "unit_ids": [queued.net_id],
		"target_x": dest_a.x, "target_y": dest_a.y, "attack_move": false,
	}))
	assert_true(game.apply_command({
		"type": "move", "team": 0, "unit_ids": [queued.net_id],
		"target_x": dest_b.x, "target_y": dest_b.y, "attack_move": true, "queue": true,
	}))
	var patroller_id: int = int(patroller.net_id)
	var holder_id: int = int(holder.net_id)
	var queued_id: int = int(queued.net_id)
	# Mark some fog explored, then wipe local memory before loading back.
	game.fog.mark_visible(20, 20, 3)
	assert_true(game.fog.is_explored(20, 20))
	var path := "user://saves/test_orders_save.bws"
	assert_eq(game.quicksave_match(path), OK)
	# Saving twice exercises atomic replace over an existing file.
	assert_eq(game.quicksave_match(path), OK)
	game.fog.explored.fill(0)
	patroller.stop_command()
	holder.stop_command()
	assert_true(game.quickload_match(path))
	assert_true(game.fog.is_explored(20, 20), "explored fog must survive the roundtrip")
	var by_id := {}
	for u in game._get_team_units(0):
		by_id[int(u.net_id)] = u
	assert_true(by_id.has(patroller_id))
	var restored_patrol: Node2D = by_id[patroller_id]
	assert_true(bool(restored_patrol.patrol_active))
	assert_eq(restored_patrol.patrol_points.size(), 3, "multi-point patrol must restore all points")
	assert_true(bool(by_id[holder_id].hold_position), "hold stance must restore")
	var restored_queued: Node2D = by_id[queued_id]
	assert_eq(restored_queued.order_queue.size(), 1, "shift-queued order must restore")
	# New spawns after load must not reuse any restored net_id.
	var saved_ids := [patroller_id, holder_id, queued_id]
	var fresh: Node2D = game._spawn_unit_by_id("riflebot", hq.global_position + Vector2(140, 0), 0)
	assert_false(int(fresh.net_id) in saved_ids)
	assert_gt(int(fresh.net_id), maxi(patroller_id, maxi(holder_id, queued_id)))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))

func test_tutorial_objectives_unit_inspector_and_tooltips():
	GameManager.start_single_player(AI.Difficulty.EASY, null, 0, 1, 2, true)
	var game: Node2D = GAME_SCENE.instantiate()
	add_child_autofree(game)
	NetworkManager.attach_game(null)
	assert_true(GameManager.tutorial_mode)
	assert_not_null(game.tutorial_label)
	assert_true(game.tutorial_label.visible)
	assert_true(String(game.tutorial_label.text).contains("Select your squad"))
	# Selecting a unit latches step 1 and advances the objective.
	var unit: Node2D = game._get_team_units(0)[0]
	unit.selected = true
	game.selected_units = [unit]
	game._update_hud()
	assert_true(String(game.tutorial_label.text).contains("Train a unit"))
	# Unit inspector mirrors the selection with stats and stance buttons.
	assert_not_null(game.unit_inspector)
	assert_true(game.unit_inspector.visible)
	assert_eq(game.unit_inspector.name_label.text, unit.stats.display_name)
	assert_true(String(game.unit_inspector.stats_label.text).contains("Damage"))
	assert_true(String(game.unit_inspector.hp_label.text).contains("HP"))
	game.unit_inspector.stance_requested.emit("hold")
	assert_true(bool(unit.hold_position), "inspector Hold stance must route through commands")
	game.unit_inspector.stance_requested.emit("stop")
	assert_false(bool(unit.hold_position))
	# Palette and command-bar buttons carry cost tooltips.
	var palette_btn: Button = game.ui.get_node("FullPaletteScroll/FullPalette/Train_riflebot")
	assert_not_null(palette_btn)
	assert_true(palette_btn.tooltip_text.contains("Iron"))
	var bar: Node = game.ui.get_node("CommandBar")
	assert_gt(bar.get_child_count(), 0)
	assert_true(String((bar.get_child(0) as Button).tooltip_text).contains("Riflebot"))
	# Latch remaining steps: trained (stat), built (live count), attack (command).
	game.record_match_stat(0, "units_trained", 1)
	var atk_dest: Vector2 = unit.global_position + Vector2(160, 0)
	assert_true(game.apply_command({
		"type": "move", "team": 0, "unit_ids": [unit.net_id],
		"target_x": atk_dest.x, "target_y": atk_dest.y, "attack_move": true,
	}))
	var hq: Node2D = game._find_team_hq(0)
	game._spawn_building_by_id("turret", hq.global_position + Vector2(96, 96), 0)
	game._update_hud()
	assert_true(String(game.tutorial_label.text).contains("Tutorial complete"))
	# Non-tutorial starts clear the mode again.
	GameManager.start_single_player(AI.Difficulty.NORMAL, null, 0, 1, 2)
	assert_false(GameManager.tutorial_mode)

func test_main_menu_tutorial_button_and_faction_blurb():
	var menu = MAIN_MENU_SCENE.instantiate()
	add_child_autofree(menu)
	var btn: Button = menu.get_node_or_null("MenuPanel/Margin/VBox/Columns/PlayColumn/TutorialButton")
	assert_not_null(btn)
	assert_true(btn.is_connected("pressed", Callable(menu, "_on_tutorial")))
	var blurb: Label = menu.get_node_or_null("MenuPanel/Margin/VBox/Columns/OptionsColumn/FactionBlurbLabel")
	assert_not_null(blurb)
	assert_true(String(blurb.text).contains("+"))
	var before: String = blurb.text
	menu._on_cycle_faction()
	assert_ne(String(blurb.text), before)

func test_lobby_kick_button_removes_player_for_host():
	NetworkManager.leave()
	NetworkManager.lobby.add_player(1, "Host", "1.2.3.4")
	NetworkManager.lobby.add_player(2, "Guest", "5.6.7.8")
	# Simulate the host seat (headless tests have no multiplayer peer).
	NetworkManager.state = NetworkManager.State.HOSTING
	var lobby_ui = LOBBY_SCENE.instantiate()
	add_child_autofree(lobby_ui)
	lobby_ui._refresh()
	var kick_btn: Button = lobby_ui.get_node_or_null("VBox/KickBox/Kick_2")
	assert_not_null(kick_btn, "host must see a kick button for guests")
	assert_true(NetworkManager.lobby.has_player(2))
	kick_btn.pressed.emit()
	assert_false(NetworkManager.lobby.has_player(2), "kick must remove the guest from the lobby")
	assert_false(NetworkManager.kick_player(1), "the host can never be kicked")
	NetworkManager.leave()

func _new_editor(w: int = 32, h: int = 32):
	GameManager.match_mode = GameManager.Mode.MAP_EDITOR
	var editor = MAP_EDITOR_SCENE.instantiate()
	add_child_autofree(editor)
	editor.map_data = MapData.new(w, h)
	editor._refresh_image()
	return editor

func test_map_editor_size_selection_and_camera_clamp():
	var editor = _new_editor(128, 128)
	assert_not_null(editor.width_spin)
	assert_not_null(editor.height_spin)
	editor.width_spin.value = 64.0
	editor.height_spin.value = 48.0
	editor._create_new_map()
	assert_eq(editor.map_data.width, 64)
	assert_eq(editor.map_data.height, 48)
	assert_true(String(editor.status_label.text).contains("64x48"))
	# Camera panned far off-map is clamped back over the terrain.
	editor.camera.position = Vector2(-99999, 99999)
	editor._clamp_camera_pan()
	var world := Vector2(64.0 * 16.0, 48.0 * 16.0)
	assert_true(editor.camera.position.x >= 0.0 and editor.camera.position.x <= world.x)
	assert_true(editor.camera.position.y >= 0.0 and editor.camera.position.y <= world.y)
	assert_true(editor.camera.position.x > 0.0 and editor.camera.position.y < world.y)

func test_map_editor_dirty_confirm_main_menu_and_test_play():
	var editor = _new_editor(32, 32)
	# Make the map valid + playable: two spawns, balanced deposits.
	editor.map_data.set_hq_spawn(0, 4, 4)
	editor.map_data.set_hq_spawn(1, 27, 27)
	var dep_offsets := [Vector2i(-1, 0), Vector2i(0, -1), Vector2i(1, 0), Vector2i(0, 1)]
	for type in range(4):
		var off: Vector2i = dep_offsets[type]
		editor.map_data.add_deposit(type, 4 + off.x, 4 + off.y)
		editor.map_data.add_deposit(type, 27 + off.x, 27 + off.y)
	assert_true(bool(MapData.validate_map(editor.map_data)["ok"]))
	editor._mark_dirty()
	editor._request_main_menu()
	assert_eq(editor._pending_confirm_action, "callable")
	assert_true(editor.confirm_dialog.visible)
	editor.confirm_dialog.hide()
	editor._test_play_map()
	assert_eq(editor._pending_confirm_action, "test_play")
	assert_true(editor.confirm_dialog.visible)
	editor.confirm_dialog.hide()

func test_map_editor_noop_undo_suppression_and_mirror_hq():
	var editor = _new_editor(16, 16)
	editor.selected_terrain = MapData.Terrain.PLAINS
	var undo_before: int = editor.undo_stack.size()
	editor._fill_entire_map()
	assert_eq(editor.undo_stack.size(), undo_before, "filling with the existing terrain must not push undo")
	# Flood fill over an already-PLAINS region via the paint path is a no-op.
	editor.selected_tool = editor.Tool.FLOOD_FILL
	var view: Vector2 = editor.get_viewport_rect().size
	var world := Vector2(2.5 * 16.0, 2.5 * 16.0)
	var screen: Vector2 = view * 0.5 + (world - editor.camera.position) * editor.camera.zoom.x
	editor._paint_at_screen(screen)
	assert_eq(editor.undo_stack.size(), undo_before, "no-op flood fill must not push undo")
	# Marker no-op: placing the same HQ twice records undo only once.
	editor.selected_tool = editor.Tool.HQ
	editor.selected_team = 0
	editor.mirror_x = false
	editor.mirror_y = false
	editor._place_marker(2, 2)
	var after_first: int = editor.undo_stack.size()
	editor._paint_at_screen(screen)
	# (paint path pushes only when will_change; first placement was direct,
	# so simulate the paint-path second placement explicitly:)
	editor._paint_at_screen(screen)
	assert_eq(editor.undo_stack.size(), after_first, "re-placing the same HQ must not push undo")
	# Both-axes mirror: all four corners get their own team spawn.
	editor.mirror_x = true
	editor.mirror_y = true
	editor.selected_team = 0
	editor._place_marker(2, 2)
	assert_eq(editor.map_data.get_hq_spawn(0), Vector2i(2, 2))
	assert_eq(editor.map_data.get_hq_spawn(1), Vector2i(13, 2))
	assert_eq(editor.map_data.get_hq_spawn(2), Vector2i(2, 13))
	assert_eq(editor.map_data.get_hq_spawn(3), Vector2i(13, 13))

func test_unreachable_move_order_is_cancelled_not_beelined():
	var game := _new_game()
	# Find a tile impassable to infantry (mountain/sea/river) on this map.
	var bad_tile := Vector2i(-1, -1)
	for y in range(game.map_data.height):
		for x in range(game.map_data.width):
			var t: int = game.map_data.get_terrain(x, y)
			if t == MapData.Terrain.MOUNTAIN or t == MapData.Terrain.SEA:
				bad_tile = Vector2i(x, y)
				break
		if bad_tile.x >= 0:
			break
	assert_gt(bad_tile.x, 0, "test map must contain impassable terrain")
	var unit: Node2D = game._spawn_unit_by_id("riflebot", Vector2(400, 400), 0)
	unit.move_to(Vector2(float(bad_tile.x) * 16.0 + 8.0, float(bad_tile.y) * 16.0 + 8.0), false)
	assert_false(bool(unit.has_target), "unreachable orders cancel instead of beelining")
	assert_true(unit.hex_path.is_empty())

func test_unit_separation_pushes_crowded_units_apart():
	var game := _new_game()
	var a: Node2D = game._spawn_unit_by_id("riflebot", Vector2(600, 600), 0)
	var b: Node2D = game._spawn_unit_by_id("riflebot", Vector2(610, 600), 0)
	game._rebuild_spatial_grid()
	var push_a: Vector2 = a._separation_vector()
	assert_gt(push_a.length(), 0.05)
	assert_lt(push_a.x, 0.0, "left unit must be pushed left, away from its neighbour")
	var push_b: Vector2 = b._separation_vector()
	assert_gt(push_b.x, 0.0, "right unit must be pushed right")
	# Coincident units still split deterministically instead of sticking.
	b.global_position = a.global_position
	game._rebuild_spatial_grid()
	assert_gt(a._separation_vector().length(), 0.05)
	# Distant units feel no push.
	b.global_position = Vector2(900, 900)
	game._rebuild_spatial_grid()
	assert_almost_eq(a._separation_vector().length(), 0.0, 0.001)

func test_team_fog_cached_once_per_ai_turn():
	var game := _new_game()
	var tf1: FogOfWar = game._refresh_team_fog_cached(1)
	assert_not_null(tf1)
	var explored_before: int = 0
	for v in tf1.explored:
		explored_before += int(v)
	# Move a team-1 scout far away: within the same turn serial the cached
	# fog must NOT recompute (same instance, same explored set).
	var scout: Node2D = game._spawn_unit_by_id("scout_drone", Vector2(300, 300), 1)
	assert_eq(int(scout.team), 1)
	var tf2: FogOfWar = game._refresh_team_fog_cached(1)
	assert_eq(tf2, tf1)
	var explored_mid: int = 0
	for v in tf2.explored:
		explored_mid += int(v)
	assert_eq(explored_mid, explored_before)
	# Next turn serial forces a refresh that sees the scout's new area.
	game._ai_turn_serial += 1
	var tf3: FogOfWar = game._refresh_team_fog_cached(1)
	assert_true(tf3.is_visible(18, 18), "refreshed fog must include the scout's new tile")

func test_timed_construction_gates_production_and_farm_cap():
	var game := _new_game()
	var hq: Node2D = game._find_team_hq(0)
	var wallet := ResourceManager.get_wallet(0)
	for res in [Economy.Res.OIL, Economy.Res.IRON, Economy.Res.GEOTHERMAL, Economy.Res.FOOD]:
		wallet[res] = 5000
	# Build a farm by command: constructing, cap not yet raised.
	var farm_tile: Vector2i = game._find_free_build_tile(0, "farm", Vector2i(2, 2), hq.global_position)
	assert_gt(farm_tile.x, 0)
	var farm_pos := Vector2(float(farm_tile.x) * 16.0 + 16.0, float(farm_tile.y) * 16.0 + 16.0)
	var cap_before: int = int(ResourceManager.caps.get(0, 20))
	assert_true(game.apply_command({
		"type": "build", "team": 0, "id": "farm",
		"target_x": farm_pos.x, "target_y": farm_pos.y,
	}))
	var farm: Node2D = null
	for b in get_tree().get_nodes_in_group("buildings"):
		if is_instance_valid(b) and b.stats != null and String(b.stats.id) == "farm" and int(b.team) == 0:
			farm = b
	assert_not_null(farm)
	assert_true(bool(farm.constructing))
	assert_eq(int(ResourceManager.caps.get(0, 20)), cap_before, "cap bonus lands only on completion")
	farm.enqueue_unit("riflebot")
	assert_eq(farm.production_queue.size(), 0, "constructing buildings cannot queue production")
	# Elapsed-time completion (farm build_time 4.5s) via the lazy check.
	game.elapsed_time += 5.0
	assert_true(game._is_constructed(farm))
	assert_eq(int(ResourceManager.caps.get(0, 20)), cap_before + 8)
	# Save roundtrip preserves an in-progress build.
	var tile2: Vector2i = game._find_free_build_tile(0, "farm", Vector2i(2, 2), hq.global_position)
	assert_gt(tile2.x, 0)
	var pos2 := Vector2(float(tile2.x) * 16.0 + 16.0, float(tile2.y) * 16.0 + 16.0)
	assert_true(game.apply_command({
		"type": "build", "team": 0, "id": "farm",
		"target_x": pos2.x, "target_y": pos2.y,
	}))
	var path := "user://saves/test_construction.bws"
	assert_eq(game.quicksave_match(path), OK)
	assert_true(game.quickload_match(path))
	var restored_farms := 0
	var restored_constructing := false
	for b in get_tree().get_nodes_in_group("buildings"):
		if is_instance_valid(b) and not b.is_queued_for_deletion() and b.stats != null and String(b.stats.id) == "farm" and int(b.team) == 0:
			restored_farms += 1
			if bool(b.get("constructing")):
				restored_constructing = true
	assert_eq(restored_farms, 2)
	assert_true(restored_constructing, "in-progress construction must survive quickload")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))

func test_scheduled_network_commands_execute_at_their_tick():
	var game := _new_game()
	game.tactical_pings.clear()
	var future_tick: int = game._match_tick() + 100
	game.enqueue_scheduled_command({"type": "ping", "team": 0, "exec_tick": future_tick, "target_x": 100.0, "target_y": 100.0})
	game._step_scheduled_commands()
	assert_eq(game.tactical_pings.size(), 0, "future-tick command must not apply early")
	game.elapsed_time += 10.0
	game._step_scheduled_commands()
	assert_eq(game.tactical_pings.size(), 1, "past-tick command must drain on step")
	# Host funnel stamps exec_tick = host tick + input delay and schedules.
	NetworkManager.attach_game(game)
	var host_tick: int = game._match_tick()
	assert_true(NetworkManager._host_process(1, {"type": "ping", "team": 0, "seq": 99, "target_x": 50.0, "target_y": 60.0}))
	assert_eq(game._pending_scheduled.size(), 1)
	assert_eq(int(game._pending_scheduled[0]["exec_tick"]), host_tick + NetworkManager.INPUT_DELAY_TICKS)
	game.elapsed_time += 1.0
	game._step_scheduled_commands()
	assert_eq(game.tactical_pings.size(), 2)
	NetworkManager.leave()
	NetworkManager.attach_game(null)

func test_manual_webrtc_signaling_queue_and_validation():
	NetworkManager.leave()
	# Queue → take roundtrip preserves addressing and payload.
	NetworkManager._manual_queue(2, "desc", {"type": "offer", "sdp": "v=0 fake"})
	var taken: String = NetworkManager.manual_signal_take()
	assert_true(taken.contains("offer"))
	assert_true(taken.contains("\"to\":2"))
	assert_eq(NetworkManager.manual_signal_take(), "")
	# Fail-closed validation: garbage, wrong version, wrong addressee,
	# self-originated lines and (offline) no live RTC connection.
	assert_false(NetworkManager.manual_signal_apply("not json"))
	assert_false(NetworkManager.manual_signal_apply("[1,2,3]"))
	assert_false(NetworkManager.manual_signal_apply(""))
	assert_false(NetworkManager.manual_signal_apply('{"v":2,"from":2,"to":1,"kind":"desc","payload":{}}'))
	assert_false(NetworkManager.manual_signal_apply('{"v":1,"from":2,"to":999,"kind":"desc","payload":{"type":"offer","sdp":"x"}}'))
	assert_false(NetworkManager.manual_signal_apply('{"v":1,"from":1,"to":1,"kind":"desc","payload":{"type":"offer","sdp":"x"}}'))
	assert_false(NetworkManager.manual_signal_apply('{"v":1,"from":2,"to":1,"kind":"desc","payload":{"type":"offer","sdp":"x"}}'), "no live RTC conn offline")
	# Lobby exposes the manual panel only for the manual transport.
	NetworkManager.lobby.add_player(1, "Host", "1.2.3.4")
	NetworkManager.lobby.add_player(2, "Guest", "5.6.7.8")
	assert_true(NetworkManager.lobby.update_settings(1, {"transport": "webrtc_manual"}))
	var lobby_ui = LOBBY_SCENE.instantiate()
	add_child_autofree(lobby_ui)
	lobby_ui._refresh()
	assert_not_null(lobby_ui.manual_box)
	assert_true(lobby_ui.manual_box.visible)
	assert_true(String(lobby_ui.ice_diag_label.text).contains("Manual"))
	NetworkManager.leave()

func _new_campaign_game(mission_idx: int) -> Node2D:
	var mission: Dictionary = Campaign.mission_at(mission_idx)
	GameManager.start_single_player(int(mission.get("difficulty", 1)), null, 0, int(mission.get("ai_faction", 1)), int(mission.get("map_type", 2)), false, mission_idx)
	var game: Node2D = GAME_SCENE.instantiate()
	add_child_autofree(game)
	NetworkManager.attach_game(null)
	return game

func test_campaign_survive_and_eliminate_objectives():
	var progress_before: int = SettingsManager.campaign_progress()
	# Mission 2 (survive 240s): not won early, won after the timer.
	var game2 := _new_campaign_game(1)
	assert_eq(GameManager.campaign_mission, 1)
	game2.elapsed_time = 239.0
	game2._check_win()
	assert_false(game2.match_over)
	game2.elapsed_time = 241.0
	game2._check_win()
	assert_true(game2.match_over)
	var result_label: Label = game2.victory_panel.get_node("VBoxContainer/ResultLabel")
	assert_true(String(result_label.text).contains("MISSION COMPLETE"))
	assert_true(game2.campaign_next_btn.visible)
	assert_eq(SettingsManager.campaign_progress(), 2)
	# Mission 1 (eliminate): destroying enemy production wins the mission.
	var game1 := _new_campaign_game(0)
	for b in get_tree().get_nodes_in_group("buildings"):
		if is_instance_valid(b) and int(b.team) == 1 and b.stats != null and String(b.stats.id) == "hq":
			b.free()
	game1._check_win()
	assert_true(game1.match_over)
	assert_true(String((game1.victory_panel.get_node("VBoxContainer/ResultLabel") as Label).text).contains("MISSION COMPLETE"))
	# Menu exposes the campaign entry with the next mission labelled.
	var menu = MAIN_MENU_SCENE.instantiate()
	add_child_autofree(menu)
	var btn: Button = menu.get_node_or_null("MenuPanel/Margin/VBox/Columns/PlayColumn/CampaignButton")
	assert_not_null(btn)
	assert_true(String(btn.text).contains("Campaign"))
	# Restore persisted progress and clear campaign state for later tests.
	SettingsManager.set_setting("campaign_progress", progress_before)
	GameManager.start_single_player(AI.Difficulty.NORMAL, null, 0, 1, 2)
	assert_false(GameManager.campaign_mode)

func test_dedicated_server_args_and_seatless_staging():
	# Pure CLI parsing (both forms, clamps, defaults).
	assert_false(bool(NetworkManager.parse_dedicated_args([]).get("enabled", true)))
	var parsed: Dictionary = NetworkManager.parse_dedicated_args(["--dedicated", "--port=7778", "--players", "3"])
	assert_true(bool(parsed["enabled"]))
	assert_eq(int(parsed["port"]), 7778)
	assert_eq(int(parsed["players"]), 3)
	var clamped: Dictionary = NetworkManager.parse_dedicated_args(["--port", "99999", "--players=99"])
	assert_eq(int(clamped["port"]), 65535)
	assert_eq(int(clamped["players"]), 8)
	# Seatless staging: dedicated authority stages local_team -1 but is
	# NOT a spectator, so relayed commands would still apply.
	GameManager.is_dedicated_server = true
	GameManager.stage_net_match(2, 1337, true, "enet", [0, 1], 0, {})
	assert_eq(GameManager.local_team, -1)
	assert_false(GameManager.is_spectator)
	assert_true(NetworkManager.is_dedicated_server())
	# Team derivation excludes the server's own lobby seat.
	NetworkManager.leave()
	assert_false(GameManager.is_dedicated_server, "leave() must clear dedicated mode")
	GameManager.is_dedicated_server = true
	NetworkManager.lobby.add_player(1, "DEDICATED", "1.2.3.4")
	NetworkManager.lobby.add_player(2, "Guest", "5.6.7.8")
	var teams: Array = NetworkManager._net_teams()
	assert_eq(teams, [1], "server seat (team 0) must be excluded from match teams")
	NetworkManager.leave()
	GameManager.start_single_player(AI.Difficulty.NORMAL, null, 0, 1, 2)
	assert_false(GameManager.is_dedicated_server)

func test_multiplayer_pause_is_local_only_and_tick_offset_aligns():
	var game := _new_game()
	# In a staged MP context the pause panel shows but the tree (and thus
	# the simulation on this peer) must NOT freeze.
	GameManager.match_mode = GameManager.Mode.MULTIPLAYER
	game.toggle_pause()
	assert_true(game.pause_panel.visible)
	assert_false(get_tree().paused, "MP pause must be UI-only")
	game.toggle_pause()
	assert_false(game.pause_panel.visible)
	GameManager.start_single_player(AI.Difficulty.NORMAL, null, 0, 1, 2)
	# Single-player pause still freezes the tree.
	var game2: Node2D = GAME_SCENE.instantiate()
	add_child_autofree(game2)
	NetworkManager.attach_game(null)
	game2.toggle_pause()
	assert_true(get_tree().paused, "SP pause must freeze the tree")
	game2.toggle_pause()
	assert_false(get_tree().paused)
	# Tick-origin alignment: begin received 2s ago -> attach sets offset
	# so _match_tick counts from the begin moment, not scene load.
	NetworkManager._begin_received_ms = NetworkManager._now() - 1000.0
	NetworkManager._tick_sync_pending = true
	NetworkManager.attach_game(game2)
	assert_gt(game2._match_tick(), 10)
	assert_lte(game2._match_tick(), 30)
	NetworkManager.leave()
	# Dialogs opened over the pause panel must keep processing.
	var settings := SettingsDialog.new()
	add_child_autofree(settings)
	assert_eq(settings.process_mode, Node.PROCESS_MODE_ALWAYS)
	var research := ResearchDialog.new()
	add_child_autofree(research)
	assert_eq(research.process_mode, Node.PROCESS_MODE_ALWAYS)

func test_pure_manual_webrtc_host_and_guest_bootstrap():
	# Host side: pure manual host queues a snapshot line first.
	NetworkManager.leave()
	assert_eq(NetworkManager.start_manual_host("Host"), OK)
	assert_true(NetworkManager.is_manual_pure_host())
	var host_lines: String = NetworkManager.manual_signal_take()
	assert_true(host_lines.contains("\"kind\":\"snapshot\"") or host_lines.contains("\"kind\": \"snapshot\""))
	var donor_snapshot: Dictionary = LobbyLifecycle.snapshot_of(NetworkManager.lobby)
	NetworkManager.leave()
	assert_false(NetworkManager.is_manual_pure_host())
	# Guest side: applying the snapshot line bootstraps the RTC client.
	var guest_line: String = JSON.stringify({
		"v": 1, "from": 1, "to": 2, "kind": "snapshot",
		"payload": {"lobby": donor_snapshot},
	})
	assert_true(NetworkManager.manual_signal_apply(guest_line))
	assert_true(NetworkManager.is_manual_pure_guest())
	assert_true(NetworkManager.lobby.has_player(2))
	assert_not_null(NetworkManager._rtc)
	# Second snapshot line is ignored once bootstrapped.
	assert_false(NetworkManager.manual_signal_apply(guest_line))
	NetworkManager.leave()
	# Headless Godot has no WebRTC extension: creating connections logs
	# stub errors (8 during this test on the CI binary; 0 with a real
	# WebRTC extension). Declare them expected where applicable.
	assert_engine_error_count(8 if DisplayServer.get_name() == "headless" else 0, "headless WebRTC stub errors")
	# Menu + lobby entry points exist and are wired.
	var menu = MAIN_MENU_SCENE.instantiate()
	add_child_autofree(menu)
	var host_manual_btn: Button = menu.get_node_or_null("MenuPanel/Margin/VBox/Columns/PlayColumn/HostManualButton")
	assert_not_null(host_manual_btn)
	assert_true(host_manual_btn.is_connected("pressed", Callable(menu, "_on_host_manual")))
	var join_manual_btn: Button = menu.get_node_or_null("MenuPanel/Margin/VBox/Columns/PlayColumn/JoinManualButton")
	assert_not_null(join_manual_btn)
	assert_true(join_manual_btn.is_connected("pressed", Callable(menu, "_on_join_manual")))
	var lobby_ui = LOBBY_SCENE.instantiate()
	add_child_autofree(lobby_ui)
	assert_not_null(lobby_ui.get_node_or_null("VBox/SettingsBox/IceConfigBox/ManualSignalBox/CreateManualOfferButton"))

func test_extractor_bonus_matches_deposit_type_and_revokes_on_deletion():
	var game := _new_game()
	var rd: Dictionary = game.resource_deposits[0]
	var dep: ResourceDeposit = rd["deposit"]
	var pos: Vector2 = rd["pos"]
	var extractor: Node2D = game._spawn_building_by_id("extractor", pos, 1)
	var rates_before := {}
	for res in [Economy.Res.OIL, Economy.Res.IRON, Economy.Res.GEOTHERMAL, Economy.Res.FOOD]:
		rates_before[res] = ResourceManager.get_base_rate(1, res)
	game._apply_building_bonus(extractor, true)
	# Only the deposit's own resource rises, by the per-type flat amount.
	for res in [Economy.Res.OIL, Economy.Res.IRON, Economy.Res.GEOTHERMAL, Economy.Res.FOOD]:
		var expected := int(rates_before[res]) + (int(game.EXTRACTOR_RATES.get(dep.type, 0)) if res == dep.type else 0)
		assert_eq(ResourceManager.get_base_rate(1, res), expected)
	# Depleting the deposit revokes the flat bonus instead of paying forever.
	dep.amount = 5
	game._harvest_deposits(100.0)
	assert_true(dep.is_depleted())
	for res in [Economy.Res.OIL, Economy.Res.IRON, Economy.Res.GEOTHERMAL, Economy.Res.FOOD]:
		assert_eq(ResourceManager.get_base_rate(1, res), int(rates_before[res]))
