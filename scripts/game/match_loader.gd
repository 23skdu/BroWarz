# scripts/game/match_loader.gd
class_name MatchLoader
extends RefCounted

const MatchSaveRef := preload("res://scripts/core/match_save.gd")
const SpawnServiceRef := preload("res://scripts/game/spawn_service.gd")
const FortRegistryRef := preload("res://scripts/core/fort_registry.gd")

## Quicksave/load orchestration extracted from game.gd: save-file
## assembly, validation, snapshot replay, transient reset, saved-map
## installation and deposit spawning. Statics take the owning game
## scene (duck-typed); record codecs live in core MatchSave.



static func spawn_resource_deposits(game) -> void:
	game.resource_deposits.clear()
	if game.map_data == null:
		return
	# Authored editor deposits take precedence; random deposits are only for
	# generated maps and must sit on passable tiles.
	if not game.map_data.deposits.is_empty():
		for d in game.map_data.deposits:
			var dep := ResourceDeposit.new()
			dep.type = clampi(int(d.get("type", 0)), 0, 3)
			dep.amount = maxi(1, int(d.get("amount", 1500)))
			dep.harvest_rate = maxf(0.1, float(d.get("rate", 10.0)))
			game.resource_deposits.append({
				"pos": game._tile_world(Vector2i(int(d.get("x", 0)), int(d.get("y", 0)))),
				"deposit": dep,
			})
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = GameManager.match_seed ^ 0x10B4
	var min_x := mini(6, maxi(1, game.map_data.width - 2))
	var max_x := maxi(min_x, game.map_data.width - 7)
	var min_y := mini(6, maxi(1, game.map_data.height - 2))
	var max_y := maxi(min_y, game.map_data.height - 7)
	for i in range(16):
		var tx := rng.randi_range(min_x, max_x)
		var ty := rng.randi_range(min_y, max_y)
		if not MapData.is_passable(game.map_data.get_terrain(tx, ty), 1):
			var alt: Vector2i = SpawnServiceRef.nearest_vehicle_tile(game.map_data, Vector2i(tx, ty))
			tx = alt.x
			ty = alt.y
		var dep := ResourceDeposit.new()
		dep.type = i % 4
		dep.amount = 1500
		dep.harvest_rate = 10.0
		game.resource_deposits.append({"pos": game._tile_world(Vector2i(tx, ty)), "deposit": dep})

static func install_saved_map(game, raw: Variant) -> void:
	if not (raw is Dictionary) or game.map_data == null:
		return
	var saved := MapSerializer.from_dict(raw as Dictionary)
	if saved == null or saved.width <= 0 or saved.height <= 0:
		return
	game.map_data = saved
	GameManager.current_map = saved
	game._update_terrain_image()
	game._apply_camera_bounds()
	if game.fog != null:
		game.fog = FogOfWar.new(game.map_data.width, game.map_data.height, game.map_data)
		game.fog_image = Image.create(game.map_data.width, game.map_data.height, false, Image.FORMAT_RGBA8)
		game.fog_texture = ImageTexture.create_from_image(game.fog_image)
		if game.fog_sprite != null:
			game.fog_sprite.texture = game.fog_texture
	game.team_fogs.clear()

## Extractors pull a finite bonus from nearby deposits; depleted nodes stop
## paying out and disappear from the map (Step 2).

static func save_match(game, path: String = "user://saves/quicksave.bws") -> Error:
	DirAccess.make_dir_recursive_absolute("user://saves")
	var gs := GameState.new()
	gs.tick = int(game.elapsed_time * 20.0)
	for pid in game._economy_team_ids():
		gs.resources[str(pid)] = ResourceManager.get_wallet(pid).duplicate()
	for u in game.units_container.get_children():
		if is_instance_valid(u) and not u.is_exploding and u.stats:
			gs.units.append(MatchSaveRef.unit_record(u))
	for b in game.get_tree().get_nodes_in_group("buildings"):
		if is_instance_valid(b) and not b.is_exploding and b.stats:
			gs.buildings.append(MatchSaveRef.building_record(b, game.elapsed_time))
	var econ: Dictionary = MatchSaveRef.economy_snapshot(game._economy_team_ids(), game.team_unlocked_tech)
	var rates: Dictionary = econ["rates"]
	var base_rates: Dictionary = econ["base_rates"]
	var power_efficiency: Dictionary = econ["power_efficiency"]
	var caps: Dictionary = econ["caps"]
	var tech: Dictionary = econ["tech"]
	var deposits: Array = []
	for i in range(game.resource_deposits.size()):
		deposits.append(int((game.resource_deposits[i]["deposit"] as ResourceDeposit).amount))
	var saved_buoys: Array = []
	for buoy in game.sonar_buoys:
		var bpos: Vector2 = buoy.get("pos", Vector2.ZERO)
		saved_buoys.append({
			"owner_team": int(buoy.get("owner_team", 0)),
			"owner_id": int(buoy.get("owner_id", 0)),
			"x": bpos.x, "y": bpos.y,
			"deployed_at": float(buoy.get("deployed_at", game.elapsed_time)),
			"expires_at": float(buoy.get("expires_at", game.elapsed_time)),
		})
	var sg := SaveGame.new()
	sg.game_state = gs.snapshot()
	sg.settings = {
		"elapsed_time": game.elapsed_time,
		"match_duration": game.match_duration,
		"player_tech_tier": game.player_tech_tier,
		"ai_tech_tier": game.ai_tech_tier,
		"tech": tech,
		"rates": rates,
		"base_rates": base_rates,
		"power_efficiency": power_efficiency,
		"caps": caps,
		"map_type": GameManager.map_type,
		"match_seed": GameManager.match_seed,
		"teams": GameManager.teams.duplicate(),
		"alliances": GameManager.alliances.duplicate(true),
		"alliance_proposals": GameManager.alliance_proposals.duplicate(true),
		"match_mode": GameManager.match_mode,
		"ai_enabled": GameManager.ai_enabled,
		"ai_teams": GameManager.ai_teams.duplicate(),
		"team_factions": GameManager.team_factions.duplicate(),
		"team_difficulties": GameManager.team_difficulties.duplicate(),
		"is_spectator": GameManager.is_spectator,
		"local_team": GameManager.local_team,
		"map": MapSerializer.to_dict(game.map_data) if game.map_data != null else {},
		"deposits": deposits,
		"sonar_buoys": saved_buoys,
		"fog_local": MatchSaveRef.fog_explored_indices(game.fog),
		"team_fogs": MatchSaveRef.team_fog_indices(game.team_fogs),
	}
	var werr := SaveGame.atomic_write(path, JSON.stringify(sg.to_dict()))
	if werr != OK:
		return werr
	if is_instance_valid(game.status_label):
		game.status_label.text = "Match saved (%d units, %d buildings)" % [gs.units.size(), gs.buildings.size()]
	return OK

static func reset_transients(game) -> void:
	game.match_over = false
	game.pending_build_id = ""
	game.pending_target_action = ""
	game.drag_selecting = false
	game.laser_cooldown = 0.0
	game.nuke_cooldown = 0.0
	game.laser_cooldowns.clear()
	game.nuke_cooldowns.clear()
	game._hash_by_tick.clear()
	game._pending_scheduled.clear()
	game.tick_offset = 0.0
	game.tutorial_flags.clear()
	game.economy_timer = 0.0
	game.ai_timer = 0.0
	game.ai_tactical_state = "rally"
	game.ai_retreat_until.clear()
	game.ai_next_build_time = 0.0
	game.ai_next_train_time = 0.0
	game.ai_order_until.clear()
	game.ai_states.clear()
	game.ai_command_seq = 0
	game.sonar_buoys.clear()
	game.sonar_cooldowns.clear()
	game.control_groups.clear()
	game.active_vfx.clear()
	game.active_tracers.clear()
	game.tactical_pings.clear()
	game.scorch_marks.clear()
	game.pending_nukes.clear()
	game.surrender_votes.clear()
	game.stop_live_replay()
	game._init_particle_pool()
	game._init_match_stats()
	game.replay_log = Replay.new()
	if is_instance_valid(game.victory_panel):
		game.victory_panel.hide()
	if is_instance_valid(game.pause_panel):
		game.pause_panel.hide()
	if is_instance_valid(game.research_dialog):
		game.research_dialog.hide()
	if is_instance_valid(game.diplomacy_dialog):
		game.diplomacy_dialog.hide()
	game.get_tree().paused = false

static func load_match(game, path: String = "user://saves/quicksave.bws") -> bool:
	if not FileAccess.file_exists(path):
		if is_instance_valid(game.status_label):
			game.status_label.text = "No save file found at %s" % path
		return false
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		if is_instance_valid(game.status_label):
			game.status_label.text = "Cannot open save: %s" % error_string(FileAccess.get_open_error())
		return false
	var text := f.get_as_text()
	f.close()
	var parsed = JSON.parse_string(text)
	if not (parsed is Dictionary):
		if is_instance_valid(game.status_label):
			game.status_label.text = "Save file is corrupt (invalid JSON)"
		return false
	var sg := SaveGame.from_dict(parsed as Dictionary)
	if sg.version != 1:
		if is_instance_valid(game.status_label):
			game.status_label.text = "Unsupported save version %d" % sg.version
		return false
	if not (sg.game_state is Dictionary) or not (sg.settings is Dictionary):
		if is_instance_valid(game.status_label):
			game.status_label.text = "Save file is corrupt (missing game state)"
		return false
	var snap := sg.game_state as Dictionary
	var settings := sg.settings as Dictionary
	if not (snap.get("units", []) is Array) or not (snap.get("buildings", []) is Array) or not (snap.get("resources", {}) is Dictionary):
		if is_instance_valid(game.status_label):
			game.status_label.text = "Save file is corrupt (invalid entity snapshot)"
		return false
	for section in ["rates", "base_rates", "power_efficiency", "caps", "tech", "deposits", "team_factions", "team_difficulties"]:
		if settings.has(section) and not (settings[section] is Array or settings[section] is Dictionary):
			if is_instance_valid(game.status_label):
				game.status_label.text = "Save file is corrupt (invalid %s)" % String(section)
			return false
	if settings.has("teams") and not (settings["teams"] is Array):
		if is_instance_valid(game.status_label):
			game.status_label.text = "Save file is corrupt (invalid teams)"
		return false
	if settings.has("ai_teams") and not (settings["ai_teams"] is Array):
		if is_instance_valid(game.status_label):
			game.status_label.text = "Save file is corrupt (invalid ai_teams)"
		return false
	for section in ["alliances", "alliance_proposals"]:
		if settings.has(section) and not (settings[section] is Dictionary):
			if is_instance_valid(game.status_label):
				game.status_label.text = "Save file is corrupt (invalid %s)" % String(section)
			return false
	var map_check := MapSerializer.validate_detailed(settings.get("map", {}))
	if not bool(map_check.get("ok", false)):
		if is_instance_valid(game.status_label):
			game.status_label.text = "Save map is invalid: %s" % String(map_check.get("reason", "unknown error"))
		return false
	var gs := GameState.from_snapshot(snap)

	# Clear transient match state before replaying the snapshot; loading after
	# a victory must not leave the end panel or stale orders active.
	reset_transients(game)
	install_saved_map(game, settings.get("map", {}))
	game.resource_deposits.clear()
	spawn_resource_deposits(game)

	# Clear the live match before replaying the snapshot.
	for u in game.units_container.get_children():
		u.queue_free()
	for b in game.get_tree().get_nodes_in_group("buildings"):
		FortRegistryRef.unregister(GameManager.fort_blocks, b)
		b.queue_free()
	game.occupied_tiles.clear()
	GameManager.fort_blocks.clear()
	game.building_bonuses.clear()
	game.selected_units.clear()
	game.selected_building = null

	for key in gs.resources.keys():
		var pid := int(key)
		ResourceManager.wallets[pid] = MatchSaveRef.normalized_wallet(gs.resources[key])
	var restored_rates: Dictionary = settings.get("rates", {})
	var restored_base: Dictionary = settings.get("base_rates", restored_rates)
	var restored_eff: Dictionary = settings.get("power_efficiency", {})
	for key in restored_base.keys():
		var pid2 := int(key)
		if not ResourceManager.wallets.has(pid2):
			ResourceManager.init_player(pid2)
		ResourceManager.base_rates[pid2] = MatchSaveRef.normalized_wallet(restored_base[key])
		ResourceManager.power_efficiency[pid2] = clampf(float(restored_eff.get(key, 1.0)), 0.0, 1.0)
		ResourceManager.refresh_rates(pid2)
	for key in settings.get("caps", {}).keys():
		ResourceManager.caps[int(key)] = int(settings["caps"][key])

	var saved_teams: Array = []
	for value in settings.get("teams", GameManager.teams):
		var saved_team := Alliance.team_id(value)
		if saved_team >= 0:
			saved_teams.append(saved_team)
	GameManager.set_diplomacy_state(
		settings.get("alliances", {}),
		settings.get("alliance_proposals", {}),
		saved_teams if not saved_teams.is_empty() else GameManager.teams,
	)
	GameManager.match_mode = clampi(int(settings.get("match_mode", GameManager.match_mode)), 0, 3)
	GameManager.is_spectator = bool(settings.get("is_spectator", false))
	GameManager.local_team = clampi(int(settings.get("local_team", GameManager.local_team)), -1, 7)
	GameManager.ai_enabled = bool(settings.get("ai_enabled", false))
	GameManager.ai_teams = []
	for value in settings.get("ai_teams", []):
		var ai_team := Alliance.team_id(value)
		if ai_team >= 0 and not GameManager.ai_teams.has(ai_team):
			GameManager.ai_teams.append(ai_team)
	GameManager.team_factions = {}
	for key in (settings.get("team_factions", {}) as Dictionary).keys():
		var fac_team := Alliance.team_id(key)
		if fac_team >= 0:
			var max_fac := 7 if (GameManager.ai_enabled and GameManager.ai_teams.has(fac_team)) else 3
			GameManager.team_factions[fac_team] = clampi(int((settings["team_factions"] as Dictionary)[key]), 0, max_fac)
	GameManager.team_difficulties = {}
	for key in (settings.get("team_difficulties", {}) as Dictionary).keys():
		var diff_team := Alliance.team_id(key)
		if diff_team >= 0:
			GameManager.team_difficulties[diff_team] = clampi(int((settings["team_difficulties"] as Dictionary)[key]), 0, 2)
	if not GameManager.team_factions.is_empty():
		GameManager.player_faction = GameManager.team_factions.get(0, GameManager.player_faction)
		GameManager.ai_faction = GameManager.team_factions.get(1, GameManager.ai_faction)
	game.ai_states.clear()

	game.team_unlocked_tech.clear()
	for value in GameManager.teams:
		game.team_unlocked_tech[int(value)] = []
	for key in sg.settings.get("tech", {}).keys():
		var list: Array = []
		for node_id in sg.settings["tech"][key]:
			list.append(str(node_id))
		game.team_unlocked_tech[int(key)] = list

	var max_restored_net_id := 0
	for rec in gs.units:
		var uid := str(rec.get("id", ""))
		if not GameManager.registry.has_unit(uid):
			continue
		var u: Node2D = game._spawn_unit_by_id(uid, Vector2(float(rec.get("x", 0)), float(rec.get("y", 0))), int(rec.get("team", 0)))
		var max_u_fac := 7 if GameManager.is_ai_team(int(u.team)) else 3
		u.faction = clampi(int(rec.get("faction", u.faction)), 0, max_u_fac)
		u.hp = clampi(int(rec.get("hp", u.hp)), 1, u.effective_max_hp())
		u.net_id = int(rec.get("net_id", 0))
		max_restored_net_id = maxi(max_restored_net_id, int(u.net_id))
		MatchSaveRef.restore_unit_orders(u, rec)
	# Future spawns must never reuse a restored (possibly sparse) net_id.
	GameManager.advance_net_id_counter(max_restored_net_id)
	for rec in gs.buildings:
		var bid := str(rec.get("id", ""))
		if not GameManager.registry.has_building(bid):
			continue
		var pos := Vector2(float(rec.get("x", 0)), float(rec.get("y", 0)))
		var b: Node2D = game._spawn_building_by_id(bid, pos, int(rec.get("team", 0)))
		b.hp = clampi(int(rec.get("hp", b.hp)), 1, b.stats.hp)
		b.production_queue = (rec.get("queue", []) as Array).duplicate(true)
		if bool(rec.get("constructing", false)):
			b.constructing = true
			b.construction_total = float(b.stats.build_time)
			var saved_elapsed := float(rec.get("construction_elapsed", 0.0))
			b.construction_start = float(sg.settings.get("elapsed_time", game.elapsed_time)) - saved_elapsed
			# Fortification blocks re-register on completion, not while building.
			FortRegistryRef.unregister(GameManager.fort_blocks, b)
		b.rally_point = Vector2(float(rec.get("rally_x", pos.x)), float(rec.get("rally_y", pos.y)))
		b.has_rally = bool(rec.get("has_rally", false))
		if b.has_method("_refresh_queue_label"):
			b._refresh_queue_label()
		Placement.occupy(game.occupied_tiles, b.stats.footprint, game._building_origin(pos, b.stats.footprint))
	# Base rates in the save already include these bonuses; re-track them so a
	# later demolition revokes exactly what was restored.
	game._rebuild_building_bonuses()

	var saved_deposits: Array = sg.settings.get("deposits", [])
	for i in range(mini(saved_deposits.size(), game.resource_deposits.size())):
		(game.resource_deposits[i]["deposit"] as ResourceDeposit).amount = maxi(0, int(saved_deposits[i]))

	game.elapsed_time = float(sg.settings.get("elapsed_time", 0.0))
	game.match_duration = float(sg.settings.get("match_duration", 0.0))
	game.player_tech_tier = int(sg.settings.get("player_tech_tier", 1))
	game.ai_tech_tier = int(sg.settings.get("ai_tech_tier", 1))
	GameManager.match_seed = int(sg.settings.get("match_seed", GameManager.match_seed))
	game.sonar_buoys.clear()
	game.sonar_cooldowns.clear()
	for raw_buoy in sg.settings.get("sonar_buoys", []):
		if not (raw_buoy is Dictionary):
			continue
		var rec := raw_buoy as Dictionary
		var deployed_at := float(rec.get("deployed_at", game.elapsed_time))
		var buoy := SonarBuoy.make(
			int(rec.get("owner_team", 0)), int(rec.get("owner_id", 0)),
			Vector2(float(rec.get("x", 0.0)), float(rec.get("y", 0.0))), deployed_at,
		)
		if rec.has("expires_at"):
			buoy["expires_at"] = float(rec["expires_at"])
		if SonarBuoy.is_active(buoy, game.elapsed_time):
			game.sonar_buoys.append(buoy)
			var ready_at := deployed_at + SonarBuoy.COOLDOWN_SEC
			if ready_at > game.elapsed_time:
				game.sonar_cooldowns[int(buoy["owner_id"])] = ready_at
	game._init_team_fogs()
	MatchSaveRef.restore_fog_explored(game.fog, sg.settings.get("fog_local", []))
	var saved_team_fogs: Dictionary = sg.settings.get("team_fogs", {})
	for team_key in saved_team_fogs.keys():
		var tg = game.team_fogs.get(int(team_key), null)
		if tg != null:
			MatchSaveRef.restore_fog_explored(tg, saved_team_fogs[team_key])
	game._rebuild_spatial_grid()
	game.queue_redraw()
	var hq: Node2D = game._find_team_hq(GameManager.local_team)
	if hq != null and game.camera != null:
		game.camera.position = game._clamp_camera(hq.global_position)
	if is_instance_valid(game.status_label):
		game.status_label.text = "Loaded save (tick %d, %d units, %d buildings)" % [gs.tick, gs.units.size(), gs.buildings.size()]
	return true
