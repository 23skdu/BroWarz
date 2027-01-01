# scripts/game/game_loop.gd
class_name GameLoop
extends RefCounted

## Per-frame match loop extracted from game.gd's _process: cooldowns,
## scheduled commands, spatial grid, fog refresh, wildlife/Live-replay
## stepping, checksum broadcast, economy/AI ticks, eel hazard and
## camera pan. Statics take the owning game scene (duck-typed).

const TILE_SIZE: float = 16.0

const WildlifeRef := preload("res://scripts/core/wildlife.gd")



static func step(game, delta: float) -> void:
	game.elapsed_time += delta
	game._step_scheduled_commands()
	rebuild_spatial_grid(game)
	game.laser_cooldown = maxf(0.0, game.laser_cooldown - delta)
	game.nuke_cooldown = maxf(0.0, game.nuke_cooldown - delta)
	for tid in game.laser_cooldowns.keys():
		var rem: float = float(game.laser_cooldowns[tid]) - delta
		if rem <= 0.0:
			game.laser_cooldowns.erase(tid)
		else:
			game.laser_cooldowns[tid] = rem
	for tid in game.nuke_cooldowns.keys():
		var rem_n: float = float(game.nuke_cooldowns[tid]) - delta
		if rem_n <= 0.0:
			game.nuke_cooldowns.erase(tid)
		else:
			game.nuke_cooldowns[tid] = rem_n
	var local_t := maxi(0, GameManager.local_team)
	if game.laser_cooldowns.has(local_t):
		game.laser_cooldown = float(game.laser_cooldowns[local_t])
	if game.nuke_cooldowns.has(local_t):
		game.nuke_cooldown = float(game.nuke_cooldowns[local_t])
	cleanup_sonar_buoys(game)
	step_pending_nukes(game, delta)
	game._step_particles(delta)
	update_unit_lod_multimesh(game)
	step_live_replay(game, delta)

	game.vfx.step_timers(delta)

	update_wildlife(game, delta)
	if game.map_data != null:
		Cover.step_clouds(GameManager.active_clouds, float(game.map_data.width) * TILE_SIZE, float(game.map_data.height) * TILE_SIZE, delta)
	for i in range(game.tactical_pings.size() - 1, -1, -1):
		game.tactical_pings[i]["timer"] = float(game.tactical_pings[i]["timer"]) - delta
		if float(game.tactical_pings[i]["timer"]) <= 0.0:
			game.tactical_pings.remove_at(i)
	game.queue_redraw()

	# Prune destroyed units from live selection so stale references never accumulate.
	for i in range(game.selected_units.size() - 1, -1, -1):
		var su = game.selected_units[i]
		if not is_instance_valid(su) or su.is_exploding:
			game.selected_units.remove_at(i)
	if game.selected_building != null and (not is_instance_valid(game.selected_building) or game.selected_building.is_exploding):
		game.selected_building = null

	if game.bark_subtitle_timer > 0.0:
		game.bark_subtitle_timer = maxf(0.0, game.bark_subtitle_timer - delta)
		if game.bark_subtitle_timer <= 0.0 and is_instance_valid(game.bark_subtitle_label):
			game.bark_subtitle_label.visible = false

	# Periodic lockstep state checksum broadcast in P2P matches.
	if NetworkManager.is_network_match():
		game._checksum_timer += delta
		if game._checksum_timer >= 3.0:
			game._checksum_timer = 0.0
			game.last_state_checksum = game._compute_match_checksum()
			var now_tick: int = game._match_tick()
			game._record_state_hash(now_tick, game.last_state_checksum)
			NetworkManager.broadcast_hash(game.last_state_checksum, now_tick)

	# Economy 1s tick
	game.economy_timer += delta
	if game.economy_timer >= 1.0:
		ResourceManager.tick(1.0)
		game._harvest_deposits(1.0)
		game._tick_power()
		game.economy_timer -= 1.0

	# Host-driven AI tick: single player, co-op and local AI-vs-AI spectator.
	var ai_authority := not NetworkManager.is_network_match() or NetworkManager.is_host()
	if not game.match_over and ai_authority and GameManager.ai_enabled and not GameManager.ai_teams.is_empty():
		game.ai_timer += delta
		var interval := AI.decision_interval(GameManager.ai_difficulty)
		if game.ai_timer >= interval:
			game.ai_timer = 0.0
			game._run_skirmish_ai_turn()

	# Hovercraft eel hazard: deterministic per-unit roll keyed by net_id
	# and the 60 Hz tick, replacing the frame-rate-dependent global
	# randf() (same ~0.08% per tick, but peer-reproducible).
	for u in game.units_container.get_children():
		if is_instance_valid(u) and not u.is_exploding and u.stats and u.stats.id == "hovercraft":
			if u.eel_timer <= 0.0 and eel_roll(int(u.net_id), int(game.elapsed_time * 60.0)):
				u.eel_timer = 5.0
				if is_instance_valid(game.status_label):
					game.status_label.text = "My Hovercraft is full of eels!"
				AudioManager.play_bark("eel_hazard", GameManager.faction_for_team(int(u.team)))
	game._fog_timer -= delta
	if game._fog_timer <= 0.0:
		var fog_int := float(UnitVisual.graphics_profile(String(SettingsManager.graphics_quality())).get("fog_interval", 0.10))
		game._fog_timer = fog_int
		update_fog(game)
	game._update_hud()
	game._check_win()
	var pan = Vector2.ZERO
	if Input.is_key_pressed(SettingsManager.hotkey("camera_up")) or Input.is_key_pressed(KEY_UP): pan.y -= 1
	if Input.is_key_pressed(SettingsManager.hotkey("camera_down")) or Input.is_key_pressed(KEY_DOWN): pan.y += 1
	if Input.is_key_pressed(SettingsManager.hotkey("camera_left")) or Input.is_key_pressed(KEY_LEFT): pan.x -= 1
	if Input.is_key_pressed(SettingsManager.hotkey("camera_right")) or Input.is_key_pressed(KEY_RIGHT): pan.x += 1
	game.camera.position += pan * float(SettingsManager.get_setting("camera_speed", 420.0)) * delta
	game.camera.position = game._clamp_camera(game.camera.position)

## One decision tick for every AI side. Co-op and spectator use the same
## per-team path; single player simply has one AI team (team 1).

static func update_unit_lod_multimesh(game) -> void:
	if game.unit_lod_multimesh == null or game.unit_lod_multimesh.multimesh == null:
		return
	var zoom := maxf(0.01, float(game.camera.zoom.x)) if game.camera != null else 1.0
	var use_batch := UnitVisual.should_batch_unit_lod(zoom, game.spatial_unit_nodes.size())
	if not use_batch:
		if game._unit_lod_batched:
			game._unit_lod_batched = false
			game.unit_lod_multimesh.visible = false
			for u in game.units_container.get_children():
				if is_instance_valid(u) and u.has_method("set_lod_batched"):
					u.set_lod_batched(false)
		return
	game._unit_lod_batched = true
	var mm: MultiMesh = game.unit_lod_multimesh.multimesh
	var visible_units: Array = []
	for u in game.spatial_unit_nodes:
		if is_instance_valid(u) and not u.is_exploding and u.visible:
			visible_units.append(u)
	if mm.instance_count < visible_units.size():
		mm.instance_count = maxi(visible_units.size(), 64)
	mm.visible_instance_count = visible_units.size()
	var palette := SettingsManager.colorblind_palette()
	for i in range(visible_units.size()):
		var u: Node2D = visible_units[i]
		if u.has_method("set_lod_batched"):
			u.set_lod_batched(true)
		var uclass := int(u.stats.unit_class) if u.stats != null else 0
		var s := 1.25 if uclass in [1, 2, 7] else (1.15 if uclass == 3 else 0.92)
		var xform := Transform2D(float(u.facing_angle), Vector2(s, s), 0.0, u.global_position)
		mm.set_instance_transform_2d(i, xform)
		var fac_id := int(u.faction) if int(u.faction) >= 0 else GameManager.faction_for_team(int(u.team))
		var col := Faction.colorblind_color_of(fac_id, palette, game.color_variant_for_team(int(u.team)))
		if u.has_method("is_cloaked") and bool(u.is_cloaked()):
			col.a = 0.45
		mm.set_instance_color(i, col)
	game.unit_lod_multimesh.visible = visible_units.size() > 0

static func eel_roll(net_id: int, tick60: int) -> bool:
	var h: int = (net_id * 2654435761 + tick60 * 40503) & 0x7FFFFFFF
	h = ((h ^ (h >> 13)) * 1274126177) & 0x7FFFFFFF
	return (h % 100000) < 80

## Record a locally computed hash under its tick so equal-tick remote
## hashes can be compared like-for-like (the old untagged comparison
## compared the sender's past against the receiver's present and
## guaranteed false desync warnings).
var _hash_by_tick: Dictionary = {}

## Host-stamped network commands waiting for their exec tick:
## [{exec_tick:int, cmd:Dictionary}] sorted by exec_tick (FIFO within a tick).
var _pending_scheduled: Array = []

static func cleanup_sonar_buoys(game) -> void:
	for i in range(game.sonar_buoys.size() - 1, -1, -1):
		if not SonarBuoy.is_active(game.sonar_buoys[i], game.elapsed_time):
			game.sonar_buoys.remove_at(i)
	# Cooldowns are keyed by ship net_id; expired keys must not accumulate
	# across a long match with many destroyed/rebuilt corvettes.
	for net_id in game.sonar_cooldowns.keys():
		if game.elapsed_time >= float(game.sonar_cooldowns[net_id]):
			game.sonar_cooldowns.erase(net_id)

## Called by unit targeting and game.fog rendering so a buoy reveals submarines to
## its owner and that owner's allies, never to the opposing side.

static func step_live_replay(game, delta: float) -> void:
	if not game.live_replay_active or game.live_replay == null:
		return
	game.live_replay_tick += delta * 60.0 * game.live_replay_speed
	while game.live_replay_index < game.live_replay.command_count():
		var c := Command.from_dict(game.live_replay.commands[game.live_replay_index])
		if float(c.tick) > game.live_replay_tick:
			break
		game.live_replay_index += 1
		var payload: Dictionary = game._command_to_dict(c)
		if not payload.is_empty():
			game.apply_command(payload, true)
	if game.live_replay_index >= game.live_replay.command_count():
		game.live_replay_active = false
		if is_instance_valid(game.status_label):
			game.status_label.text = "Live Replay finished (%d commands)." % game.live_replay.command_count()

## Anchor unplaced buildings to the team's own HQ. Fixed corner coordinates
## used to drop structures into unrelated terrain, which looked like random
## buildings appearing across the map once matches started with only an HQ.

static func step_pending_nukes(game, delta: float) -> void:
	for i in range(game.pending_nukes.size() - 1, -1, -1):
		var nk: Dictionary = game.pending_nukes[i]
		var rem := float(nk["timer"]) - delta
		nk["timer"] = rem
		if rem <= 0.0:
			game.pending_nukes.remove_at(i)
			game._detonate_nuke(nk)

static func rebuild_spatial_grid(game) -> void:
	game.spatial_unit_positions.clear()
	game.spatial_unit_nodes.clear()
	for u in game.units_container.get_children():
		if is_instance_valid(u) and not u.is_exploding:
			game.spatial_unit_positions.append(u.global_position)
			game.spatial_unit_nodes.append(u)
	game.spatial_unit_grid = UnitVisual.build_spatial_grid(game.spatial_unit_positions)

## Units within `radius` of `center`, using the shared spatial grid. Combat,
## repair and turret callers ask for nodes; `_units_near` keeps the index API
## used by headless tests.

static func update_fog(game) -> void:
	if game.fog == null:
		return
	var team := GameManager.local_team
	if not GameManager.fog_enabled:
		game.fog_sprite.visible = false
		for u in game.units_container.get_children():
			if is_instance_valid(u):
				u.visible = true
		for b in game.get_tree().get_nodes_in_group("buildings"):
			if is_instance_valid(b):
				b.visible = true
		return
	game.fog_sprite.visible = true
	game.fog.reset_visibility()
	for u in game.units_container.get_children():
		if is_instance_valid(u) and GameManager.is_allied(team, u.team):
			var tx := int(u.global_position.x / TILE_SIZE)
			var ty := int(u.global_position.y / TILE_SIZE)
			var sight_tiles := 8
			if u.has_method("effective_sight"):
				sight_tiles = maxi(1, int(float(u.effective_sight()) / TILE_SIZE))
			elif u.stats:
				sight_tiles = maxi(1, int(u.stats.sight / TILE_SIZE))
			game.fog.mark_visible(tx, ty, sight_tiles)
	for b in game.get_tree().get_nodes_in_group("buildings"):
		if is_instance_valid(b) and GameManager.is_allied(team, b.team):
			var tx := int(b.global_position.x / TILE_SIZE)
			var ty := int(b.global_position.y / TILE_SIZE)
			# Most structures see 5 tiles. Radar buildings (including sapper
			# missile towers) sweep only their powered, limited range.
			var range_px: float = game._building_vision_px(b, team)
			if range_px > 0.0:
				game.fog.mark_visible(tx, ty, maxi(1, ceili(range_px / TILE_SIZE)))
	game._fog_pixels = UnitVisual.fog_rgba_bytes(game.fog, game._fog_pixels)
	game.fog_image.set_data(game.fog.width, game.fog.height, false, Image.FORMAT_RGBA8, game._fog_pixels)
	game.fog_texture.update(game.fog_image)
	for u in game.units_container.get_children():
		if is_instance_valid(u):
			u.visible = game._node_visible_to_team(team, u, game.fog)
	for b in game.get_tree().get_nodes_in_group("buildings"):
		if is_instance_valid(b):
			b.visible = game._node_visible_to_team(team, b, game.fog)

static func update_wildlife(game, delta: float) -> void:
	var threats: Array = []
	for u in game.units_container.get_children():
		if is_instance_valid(u) and not u.is_exploding:
			threats.append(u.global_position)
	for i in range(game.wildlife_herd.size() - 1, -1, -1):
		var cr: Dictionary = game.wildlife_herd[i]
		WildlifeRef.step_critter(cr, game.map_data, threats, delta, int(game.elapsed_time * 10.0) + i)
		if not bool(cr.get("alive", true)) and float(cr.get("death_timer", 0.0)) <= 0.0:
			game.wildlife_herd.remove_at(i)

## Ambient FX + live-replay control moved from game.gd (F33).
## Ambient smoke from heavily damaged buildings/units (game.camera-culled).
static func step_smoke_spawning(game, delta: float) -> void:
	if bool(SettingsManager.reduced_motion()):
		return
	game._smoke_spawn_timer -= delta
	if game._smoke_spawn_timer > 0.0:
		return
	game._smoke_spawn_timer = 0.28
	var has_cull: bool = game.camera != null and game.get_viewport_rect().size.x > 0.0
	var view_rect: Rect2 = UnitVisual.camera_world_rect(game.camera.position, game.get_viewport_rect().size, game.camera.zoom, 96.0) if has_cull else Rect2()
	var spawned := 0
	for b in game.get_tree().get_nodes_in_group("buildings"):
		if spawned >= 6:
			break
		if not is_instance_valid(b) or ("is_exploding" in b and b.is_exploding) or b.stats == null:
			continue
		if b.visible and b.hp < int(float(b.stats.hp) * 0.5):
			if not has_cull or view_rect.has_point(b.global_position):
				game._spawn_particle(
					"smoke", b.global_position + Vector2(0.0, -6.0),
					Vector2(6.0, -18.0), Color(0.16, 0.16, 0.18, 0.52), 5.0, 0.95
				)
				spawned += 1
	for u in game.spatial_unit_nodes:
		if spawned >= 10:
			break
		if not is_instance_valid(u) or u.is_exploding or not u.visible or u.stats == null:
			continue
		if u.stats.unit_class in [1, 2, 7] and u.hp < int(float(u.effective_max_hp()) * 0.5):
			if not has_cull or view_rect.has_point(u.global_position):
				game._spawn_particle(
					"smoke", u.global_position + Vector2(0.0, -4.0),
					Vector2(4.0, -14.0), Color(0.20, 0.20, 0.22, 0.45), 3.8, 0.75
				)
				spawned += 1

static func affect_wildlife_from_fire(game, from_pos: Vector2, to_pos: Vector2, dmg: float) -> void:
	for cr in game.wildlife_herd:
		if not bool(cr.get("alive", true)):
			continue
		var cpos: Vector2 = cr["pos"]
		if cpos.distance_to(to_pos) <= 20.0:
			var died: bool = WildlifeRef.apply_damage(cr, dmg, from_pos)
			if died:
				game.spawn_explosion_vfx(cpos, 10.0)
		elif cpos.distance_to(to_pos) <= 130.0 or cpos.distance_to(from_pos) <= 130.0:
			cr["flee_timer"] = 3.0
			var away := (cpos - to_pos).normalized()
			if away.length_squared() < 0.01:
				away = Vector2.RIGHT
			cr["vel"] = away * WildlifeRef.flee_speed(int(cr["kind"]))

static func start_live_replay(game, rep: Replay, speed_mult: float = 1.0) -> bool:
	if rep == null or rep.command_count() <= 0:
		return false
	game.live_replay = rep
	game.live_replay_active = true
	game.live_replay_tick = 0.0
	game.live_replay_index = 0
	game.live_replay_speed = clampf(speed_mult, 0.25, 8.0)
	game._resume_game()
	if is_instance_valid(game.status_label):
		game.status_label.text = "Live Replay active (%d commands @ %.1fx)" % [rep.command_count(), game.live_replay_speed]
	return true

static func stop_live_replay(game) -> void:
	game.live_replay_active = false
	game.live_replay = null

## Decode the "formation,queue" replay extras written by _record_replay_command.
