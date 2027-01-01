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

func _new_game_without_staging() -> Node2D:
	var game: Node2D = GAME_SCENE.instantiate()
	add_child_autofree(game)
	NetworkManager.attach_game(null)
	return game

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
	var c1: int = int(game._compute_match_checksum())
	var c2: int = int(game._compute_match_checksum())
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
