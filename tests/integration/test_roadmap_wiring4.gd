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

func _new_editor(w: int = 32, h: int = 32):
	GameManager.match_mode = GameManager.Mode.MAP_EDITOR
	var editor = MAP_EDITOR_SCENE.instantiate()
	add_child_autofree(editor)
	editor.map_data = MapData.new(w, h)
	editor._refresh_image()
	return editor

func _new_campaign_game(mission_idx: int) -> Node2D:
	var mission: Dictionary = Campaign.mission_at(mission_idx)
	GameManager.start_single_player(int(mission.get("difficulty", 1)), null, 0, int(mission.get("ai_faction", 1)), int(mission.get("map_type", 2)), false, mission_idx)
	var game: Node2D = GAME_SCENE.instantiate()
	add_child_autofree(game)
	NetworkManager.attach_game(null)
	return game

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
