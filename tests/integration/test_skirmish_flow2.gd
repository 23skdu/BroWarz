# tests/integration/test_skirmish_flow.gd
extends GutTest

const GAME_SCENE := preload("res://scenes/game.tscn")
const MAIN_MENU_SCENE := preload("res://scenes/main_menu.tscn")

## The main menu must expose a logo and wire the skirmish button to the
## single-player handler that starts the AI match.

func _queued_units(team: int) -> int:
	var total := 0
	for b in get_tree().get_nodes_in_group("buildings"):
		if is_instance_valid(b) and b.team == team:
			total += int(b.production_queue.size())
	return total

func _building_count(team: int) -> int:
	var total := 0
	for b in get_tree().get_nodes_in_group("buildings"):
		if is_instance_valid(b) and b.team == team:
			total += 1
	return total

func test_spectator_stages_two_ai_sides_with_chosen_factions():
	GameManager.start_spectator(
		AI.Difficulty.NORMAL, null, Faction.Id.PELAGIC, Faction.Id.VANGUARD, 2,
	)
	assert_eq(GameManager.match_mode, GameManager.Mode.SPECTATOR)
	assert_true(GameManager.is_spectator)
	assert_eq(GameManager.teams, [0, 1])
	assert_eq(GameManager.ai_teams, [0, 1])
	assert_eq(GameManager.local_team, -1)
	assert_false(GameManager.fog_enabled)
	assert_eq(GameManager.faction_for_team(0), Faction.Id.PELAGIC)
	assert_eq(GameManager.faction_for_team(1), Faction.Id.VANGUARD)
	var game: Node2D = GAME_SCENE.instantiate()
	add_child_autofree(game)
	NetworkManager.attach_game(null)
	var units_a: Array = game._get_team_units(0)
	var units_b: Array = game._get_team_units(1)
	assert_gt(units_a.size(), 0)
	assert_gt(units_b.size(), 0)
	assert_eq(units_a[0].faction, Faction.Id.PELAGIC)
	assert_eq(units_b[0].faction, Faction.Id.VANGUARD)
	var command_bar := game.ui.get_node_or_null("CommandBar") as CanvasItem
	assert_not_null(command_bar)
	assert_false(command_bar.visible)

func test_spectator_blocks_external_commands_but_allows_ai_internal_orders():
	GameManager.start_spectator(AI.Difficulty.NORMAL, null, 0, 1, 2)
	var game: Node2D = GAME_SCENE.instantiate()
	add_child_autofree(game)
	NetworkManager.attach_game(null)
	var cmd := {"type": "stop", "team": 0, "unit_ids": [999999]}
	assert_false(game.apply_command(cmd))
	assert_true(game.apply_command(cmd, true))

func test_spectator_runs_both_ai_teams():
	GameManager.start_spectator(AI.Difficulty.NORMAL, MapData.new(128, 128), 0, 1, 3)
	var game: Node2D = GAME_SCENE.instantiate()
	add_child_autofree(game)
	NetworkManager.attach_game(null)
	for team in [0, 1]:
		var wallet: Dictionary = ResourceManager.get_wallet(team)
		wallet[Economy.Res.OIL] = 3000
		wallet[Economy.Res.IRON] = 3000
		wallet[Economy.Res.GEOTHERMAL] = 1200
	var before_a := _queued_units(0)
	var before_b := _queued_units(1)
	for i in range(8):
		game.elapsed_time += 2.0
		game._tick_power()
		game._run_skirmish_ai_turn()
	assert_gt(_queued_units(0), before_a)
	assert_gt(_queued_units(1), before_b)
	assert_gt(game._get_team_units(0).size(), 0)
	assert_gt(game._get_team_units(1).size(), 0)

func test_spectator_ai_attacks_sooner_and_dispatches_scouts():
	GameManager.start_spectator(AI.Difficulty.NORMAL, MapData.new(128, 128), 0, 1)
	var game: Node2D = GAME_SCENE.instantiate()
	add_child_autofree(game)
	NetworkManager.attach_game(null)
	game.elapsed_time = 40.0
	game._run_skirmish_ai_turn()
	for team in [0, 1]:
		var state: Dictionary = game._ai_state(team)
		assert_ne(String(state["tactical_state"]), "rally")
		assert_gt(float(state["scout_order_until"]), game.elapsed_time)

func test_ai_ignores_enemies_hidden_by_fog():
	GameManager.start_single_player(AI.Difficulty.NORMAL, MapData.new(128, 128), 0, 1)
	var game: Node2D = GAME_SCENE.instantiate()
	add_child_autofree(game)
	NetworkManager.attach_game(null)
	game.elapsed_time = 80.0
	var intruder = game._spawn_unit_by_id("riflebot", Vector2(80, 80), 0)
	game._run_skirmish_ai_turn()
	assert_ne(String(game._ai_state(1)["tactical_state"]), "defend")
	var hq = game._find_team_hq(1)
	assert_not_null(hq)
	intruder.global_position = hq.global_position + Vector2(32, 0)
	game._run_skirmish_ai_turn()
	assert_eq(String(game._ai_state(1)["tactical_state"]), "defend")

func test_four_team_economies_are_initialized_and_saved():
	GameManager.start_single_player(AI.Difficulty.NORMAL, MapData.new(128, 128), 0, 1)
	GameManager.teams = [0, 1, 2, 3]
	GameManager.set_diplomacy_state({}, {}, GameManager.teams)
	var game: Node2D = GAME_SCENE.instantiate()
	add_child_autofree(game)
	NetworkManager.attach_game(null)
	for team in [0, 1, 2, 3]:
		assert_gt(int(ResourceManager.get_wallet(team).get(Economy.Res.IRON, 0)), 0)
		assert_gt(int(ResourceManager.rates.get(team, {}).get(Economy.Res.IRON, 0)), 0)
		assert_eq(int(ResourceManager.caps.get(team, 0)), 20)
	var path := "user://saves/four_team_roundtrip.bws"
	assert_eq(game.quicksave_match(path), OK)
	assert_true(game.quickload_match(path))
	for team in [0, 1, 2, 3]:
		assert_gt(int(ResourceManager.get_wallet(team).get(Economy.Res.IRON, 0)), 0)
		assert_gt(int(ResourceManager.rates.get(team, {}).get(Economy.Res.IRON, 0)), 0)
		assert_eq(int(ResourceManager.caps.get(team, 0)), 20)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))

func test_game_scene_detaches_from_network_manager_on_exit():
	GameManager.start_single_player(AI.Difficulty.NORMAL, MapData.new(16, 16), 0, 1, 2)
	var game: Node2D = GAME_SCENE.instantiate()
	add_child(game)
	assert_eq(NetworkManager.game_node, game)
	game.free()
	assert_null(NetworkManager.game_node)

func test_begin_net_session_clears_stale_team_economies():
	var saved := {
		"wallets": ResourceManager.wallets.duplicate(true),
		"base_rates": ResourceManager.base_rates.duplicate(true),
		"rates": ResourceManager.rates.duplicate(true),
		"caps": ResourceManager.caps.duplicate(true),
		"power_efficiency": ResourceManager.power_efficiency.duplicate(true),
	}
	ResourceManager.init_player(3, {Economy.Res.OIL: 999})
	assert_true(ResourceManager.wallets.has(3))
	GameManager.begin_net_session()
	assert_false(ResourceManager.wallets.has(3))
	assert_eq(ResourceManager.wallets.size(), 0)
	assert_eq(ResourceManager.rates.size(), 0)
	for key in saved.keys():
		ResourceManager.set(key, saved[key])

func test_player_commands_are_prepared_for_host_sanitizer():
	GameManager.start_single_player(AI.Difficulty.NORMAL, MapData.new(16, 16), 0, 1, 2)
	var game: Node2D = GAME_SCENE.instantiate()
	add_child_autofree(game)
	var original_team := GameManager.local_team
	GameManager.local_team = 2
	var prepared: Dictionary = game.call("_prepare_player_command", {
		"type": "build", "team": 0, "id": "extractor",
		"target_x": 64.0, "target_y": 80.0,
	})
	assert_eq(prepared["team"], 2)
	prepared["seq"] = 0
	var clean := NetSecurity.sanitize_command(prepared)
	assert_false(clean.is_empty())
	assert_eq(clean["team"], 2)
	assert_almost_eq(float(clean["x"]), 64.0, 0.001)
	assert_almost_eq(float(clean["y"]), 80.0, 0.001)
	GameManager.local_team = original_team

func test_player_commands_record_authoritative_local_team():
	GameManager.start_single_player(AI.Difficulty.NORMAL, MapData.new(16, 16), 0, 1, 2)
	var game: Node2D = GAME_SCENE.instantiate()
	add_child_autofree(game)
	var original_team := GameManager.local_team
	GameManager.local_team = 1
	assert_true(game.submit_player_command({"type": "hold", "team": 0, "unit_ids": []}))
	assert_eq(game.replay_log.commands.back()["player_id"], 1)
	GameManager.local_team = original_team

func test_npc_factions_are_ai_only_and_apply_live_combat_modifiers():
	# Human seat attempting to pick Vesper (4) is clamped back to 0..3; AI keeps Vesper (4).
	GameManager.start_single_player(AI.Difficulty.NORMAL, MapData.new(64, 64), Faction.Id.VESPER, Faction.Id.VESPER, 3)
	assert_false(Faction.is_npc(GameManager.faction_for_team(0)))
	assert_eq(GameManager.faction_for_team(1), Faction.Id.VESPER)
	var game: Node2D = GAME_SCENE.instantiate()
	add_child_autofree(game)
	NetworkManager.attach_game(null)

	# FullPalette must hide all 12 AI-only units from the human player.
	var palette: Node = game.ui.get_node_or_null("FullPaletteScroll/FullPalette")
	assert_not_null(palette)
	assert_null(palette.get_node_or_null("Train_ufo_wisp"))
	assert_null(palette.get_node_or_null("Train_lumen_enforcer"))
	assert_not_null(palette.get_node_or_null("Train_riflebot"))

	# Human cannot train an AI-only unit even with an airfield and resources.
	var hq0: Node2D = game._find_team_hq(0)
	game._spawn_building_by_id("airfield", hq0.global_position + Vector2(96, 0), 0)
	ResourceManager.get_wallet(0)[Economy.Res.OIL] = 1000
	ResourceManager.get_wallet(0)[Economy.Res.IRON] = 1000
	ResourceManager.get_wallet(0)[Economy.Res.GEOTHERMAL] = 1000
	assert_false(game.apply_command({"type": "train", "team": 0, "id": "ufo_talon"}))

	# Vesper AI CAN train its own UFO units, but NOT Thalassa's units.
	var hq1: Node2D = game._find_team_hq(1)
	game._spawn_building_by_id("airfield", hq1.global_position + Vector2(-96, 0), 1)
	game._spawn_building_by_id("shipyard", hq1.global_position + Vector2(-140, 0), 1)
	ResourceManager.get_wallet(1)[Economy.Res.OIL] = 1000
	ResourceManager.get_wallet(1)[Economy.Res.IRON] = 1000
	ResourceManager.get_wallet(1)[Economy.Res.GEOTHERMAL] = 1000
	assert_true(game.apply_command({"type": "train", "team": 1, "id": "ufo_talon"}, true))
	assert_false(game.apply_command({"type": "train", "team": 1, "id": "abyssal_trireme"}, true))

	# Verify live combat modifiers on spawned units (clear clouds for deterministic skies).
	GameManager.active_clouds.clear()
	var talon = game._spawn_unit_by_id("ufo_talon", Vector2(400, 400), 1)
	var target_air = game._spawn_unit_by_id("bomber_drone", Vector2(460, 400), 0)
	assert_almost_eq(talon.effective_speed(), talon.stats.speed * 1.3, 0.01)
	var hp_before: int = int(target_air.hp)
	talon._perform_attack(target_air)
	var vesper_dealt := hp_before - int(target_air.hp)
	# Compare against an identical attacker without Vesper's 1.2x air damage bonus.
	var target_air2 = game._spawn_unit_by_id("bomber_drone", Vector2(460, 460), 0)
	var neutral_talon = game._spawn_unit_by_id("ufo_talon", Vector2(400, 460), 1)
	neutral_talon.faction = Faction.Id.AERODYNE
	var hp_before2: int = int(target_air2.hp)
	neutral_talon._perform_attack(target_air2)
	var base_dealt := hp_before2 - int(target_air2.hp)
	assert_gt(vesper_dealt, base_dealt)

	# Verify sight multiplier (Lumen 1.25x vs Gravebound 0.85x).
	var op = game._spawn_unit_by_id("lumen_operative", Vector2(520, 400), 1)
	op.faction = Faction.Id.LUMEN
	assert_almost_eq(op.effective_sight(), op.stats.sight * 1.25, 0.01)
	var bone = game._spawn_unit_by_id("bone_legionary", Vector2(560, 400), 1)
	bone.faction = Faction.Id.GRAVEBOUND
	assert_almost_eq(bone.effective_sight(), bone.stats.sight * 0.85, 0.01)

func test_spectator_npc_vs_npc_persists_through_quicksave_and_trains_unique_units():
	GameManager.start_spectator(AI.Difficulty.NORMAL, MapData.new(64, 64), Faction.Id.VESPER, Faction.Id.GRAVEBOUND, 3)
	assert_eq(GameManager.faction_for_team(0), Faction.Id.VESPER)
	assert_eq(GameManager.faction_for_team(1), Faction.Id.GRAVEBOUND)
	var game: Node2D = GAME_SCENE.instantiate()
	add_child_autofree(game)
	NetworkManager.attach_game(null)

	for team in [0, 1]:
		var w := ResourceManager.get_wallet(team)
		w[Economy.Res.OIL] = 2000
		w[Economy.Res.IRON] = 2000
		w[Economy.Res.GEOTHERMAL] = 1000
	for i in range(6):
		game.elapsed_time += 15.0
		game._tick_power()
		game._run_skirmish_ai_turn()
	assert_gt(_building_count(0), 1)
	assert_gt(_building_count(1), 1)
	assert_gt(_queued_units(0), 0)
	assert_gt(_queued_units(1), 0)

	var path := "user://saves/test_npc_spectator.bws"
	assert_eq(game.quicksave_match(path), OK)
	GameManager.start_single_player(AI.Difficulty.NORMAL, null, 0, 1, 2)
	assert_true(game.quickload_match(path))
	assert_eq(GameManager.faction_for_team(0), Faction.Id.VESPER)
	assert_eq(GameManager.faction_for_team(1), Faction.Id.GRAVEBOUND)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))

func test_research_dialog_repopulate_does_not_leak_tree_nodes():
	var dialog := ResearchDialog.new()
	add_child_autofree(dialog)
	var wallet := {
		Economy.Res.OIL: 500, Economy.Res.IRON: 500,
		Economy.Res.GEOTHERMAL: 500, Economy.Res.FOOD: 500,
	}
	dialog.populate([], wallet, true)
	var initial_count := dialog.get_child_count()
	dialog.populate(["reactive_armor"], wallet, true)
	dialog.populate(["reactive_armor", "railgun_cal"], wallet, true)
	assert_eq(dialog.get_child_count(), initial_count)

func test_ai_retreat_is_isolated_to_wounded_units_and_does_not_pull_healthy_squad():
	GameManager.start_single_player(AI.Difficulty.NORMAL, MapData.new(64, 64), 0, 1, 3)
	var game: Node2D = GAME_SCENE.instantiate()
	add_child_autofree(game)
	NetworkManager.attach_game(null)
	game.elapsed_time = 90.0
	var hq1: Node2D = game._find_team_hq(1)
	assert_not_null(hq1)
	var enemy_pos := hq1.global_position + Vector2(-420, 0)
	# Give AI a visible enemy cluster + an attacking squad where only one unit is wounded.
	game._spawn_unit_by_id("riflebot", enemy_pos, 0)
	var wounded: Node2D = game._spawn_unit_by_id("mbt", enemy_pos + Vector2(120, 0), 1)
	wounded.hp = 10
	var healthy: Array = []
	for i in range(6):
		healthy.append(game._spawn_unit_by_id("mbt", enemy_pos + Vector2(140, float(i) * 20.0), 1))
	game._run_skirmish_ai_turn()
	assert_eq(String(game._ai_state(1)["tactical_state"]), "attack")
	# Wounded unit retreats without attack_move; healthy vanguard continues attack_moving forward.
	assert_false(bool(wounded.attack_move))
	assert_true(bool(healthy[0].attack_move))
	assert_lt(healthy[0].target_pos.distance_to(enemy_pos), wounded.target_pos.distance_to(enemy_pos))

func test_ai_builds_power_plant_extractors_on_deposits_and_executes_combined_arms_tactics():
	var custom := MapData.new(64, 64)
	custom.set_hq_spawn(0, 8, 8)
	custom.set_hq_spawn(1, 52, 52)
	for t in range(4):
		custom.add_deposit(t, 12 + t * 2, 10, 1500, 10.0)
		custom.add_deposit(t, 46 - t * 2, 50, 1500, 10.0)
	GameManager.start_single_player(AI.Difficulty.HARD, custom, 0, 1, 3)
	var game: Node2D = GAME_SCENE.instantiate()
	add_child_autofree(game)
	NetworkManager.attach_game(null)
	var wallet: Dictionary = ResourceManager.get_wallet(1)
	wallet[Economy.Res.OIL] = 4000
	wallet[Economy.Res.IRON] = 4000
	wallet[Economy.Res.GEOTHERMAL] = 2000
	wallet[Economy.Res.FOOD] = 1000
	var hq1: Node2D = game._find_team_hq(1)
	# Force brownout with factories, then verify AI builds a power_plant.
	game._spawn_building_by_id("barracks", hq1.global_position + Vector2(-80, 0), 1)
	game._spawn_building_by_id("factory", hq1.global_position + Vector2(-140, 0), 1)
	game._tick_power()
	game.elapsed_time = 20.0
	game._run_skirmish_ai_turn()
	assert_gt(game._count_team_buildings(1, "power_plant"), 0)

	# Next build (extractor) should land within harvest radius (112 px) of a deposit.
	game._tick_power()
	game.elapsed_time = 40.0
	game._run_skirmish_ai_turn()
	var extractor_near_deposit := false
	for b in get_tree().get_nodes_in_group("buildings"):
		if is_instance_valid(b) and int(b.team) == 1 and b.stats != null and b.stats.id == "extractor":
			if game._near_resource_deposit(b.global_position):
				extractor_near_deposit = true
				break
	assert_true(extractor_near_deposit, "AI extractor must be placed within deposit harvest radius")

	# Anti-air unit prefers aircraft in range over a closer riflebot.
	var aa: Node2D = game._spawn_unit_by_id("aa_vehicle", Vector2(500, 500), 1)
	var close_inf: Node2D = game._spawn_unit_by_id("riflebot", Vector2(580, 500), 0)
	var bomber: Node2D = game._spawn_unit_by_id("bomber_drone", Vector2(680, 500), 0)
	assert_eq(aa._nearest_enemy(), bomber)
	assert_ne(aa._nearest_enemy(), close_inf)

	# Hard AI with strategic_uplinks fires Orbital Laser at dense visible enemy cluster
	# without locking out the human player's laser_cooldown.
	game.team_unlocked_tech[1] = ["reactive_armor", "railgun_cal", "super_heavy", "strategic_uplinks"]
	# Strategic weapons now require the physical weapon system, not just tech.
	game._spawn_building_by_id("orbital_uplink", hq1.global_position + Vector2(120, 120), 1)
	var cluster_pos := hq1.global_position + Vector2(-180, -120)
	var target_hq_proxy: Node2D = game._spawn_building_by_id("factory", cluster_pos, 0)
	game._spawn_building_by_id("barracks", cluster_pos + Vector2(32, 0), 0)
	var hp_before_laser: int = int(target_hq_proxy.hp)
	game.laser_cooldown = 0.0
	game.elapsed_time = 95.0
	game._run_skirmish_ai_turn()
	assert_true(game.pending_nukes.size() > 0 or int(target_hq_proxy.hp) < hp_before_laser, "AI should launch strategic strike at dense visible cluster")
	game._step_pending_nukes(Strategic.NUKE_WARNING_SECONDS + 0.1)
	assert_lt(int(target_hq_proxy.hp), hp_before_laser, "AI strategic strike should damage dense visible cluster upon impact")
	assert_almost_eq(game.laser_cooldown, 0.0, 0.001, "AI laser must not put human player's laser on cooldown")

	# Corvette AI deploys a sonar buoy when enemy submarine is detected/present.
	var corvette: Node2D = game._spawn_unit_by_id("corvette", Vector2(300, 300), 1)
	game._spawn_unit_by_id("attack_sub", Vector2(400, 300), 0)
	var buoys_before: int = int(game.sonar_buoys.size())
	game.elapsed_time = 110.0
	game._run_skirmish_ai_turn()
	assert_gt(game.sonar_buoys.size(), buoys_before)
	assert_true(is_instance_valid(corvette))
