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
	var taken: Array = LobbyLifecycle.handle_expired_peers(NetworkManager, NetworkManager.lobby, [ {"peer_id": 2, "team": 1, "team_empty": true}])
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
	var local: int = game._compute_match_checksum()
	game._record_state_hash(tick, local)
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
