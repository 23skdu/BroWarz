# scripts/game/strategic_service.gd
class_name StrategicService
extends RefCounted

## Strategic weapons extracted from game.gd: orbital laser and nuke
## launch (costs, cooldowns, warnings) and detonation/AOE damage.
## Statics take the owning game scene (duck-typed).

const WildlifeRef := preload("res://scripts/core/wildlife.gd")



static func team_laser_cooldown(game, team: int) -> float:
	if game.laser_cooldowns.has(team):
		return float(game.laser_cooldowns[team])
	return game.laser_cooldown if team == maxi(0, GameManager.local_team) else 0.0

static func team_nuke_cooldown(game, team: int) -> float:
	if game.nuke_cooldowns.has(team):
		return float(game.nuke_cooldowns[team])
	return game.nuke_cooldown if team == maxi(0, GameManager.local_team) else 0.0

static func player_fire_orbital_laser(game, world_target: Vector2 = Vector2.INF, team: int = -1) -> bool:
	var actor := team if team >= 0 else GameManager.local_team
	if team_laser_cooldown(game, actor) > 0.0:
		return false
	var wallet := ResourceManager.get_wallet(actor)
	var uplifted: bool = game.team_has_tech(actor, "strategic_uplinks")
	var uplink_mult := 0.75 if uplifted else 1.0
	if not Economy.spend(wallet, {
		Economy.Res.GEOTHERMAL: int(round(100.0 * uplink_mult)),
		Economy.Res.OIL: int(round(60.0 * uplink_mult)),
	}):
		return false
	var mods := Faction.modifiers(GameManager.faction_for_team(actor))
	var cd := 25.0 * float(mods.get("orbital_cooldown", 1.0)) * uplink_mult
	game.laser_cooldowns[actor] = cd
	if actor == maxi(0, GameManager.local_team):
		game.laser_cooldown = cd
	var target_pos := world_target
	if target_pos == Vector2.INF:
		target_pos = Vector2(1060, 860)
		var enemy: Node2D = game._find_priority_target_for_team(actor)
		if enemy != null:
			target_pos = enemy.global_position
	var dmg := Strategic.orbital_laser_damage(180.0, float(wallet.get(Economy.Res.GEOTHERMAL, 0)))
	if uplifted:
		dmg *= 1.2
	apply_aoe_damage(game, target_pos, 95.0, dmg, actor)
	game.active_vfx.append({"type": "laser", "pos": target_pos, "radius": 95.0, "color": Color(0.2, 0.95, 1.0, 0.75), "timer": 1.2, "duration": 1.2})
	AudioManager.play_bark("orbital_laser", GameManager.faction_for_team(actor))
	return true

static func player_fire_nuke(game, world_target: Vector2 = Vector2.INF, team: int = -1) -> bool:
	var actor := team if team >= 0 else GameManager.local_team
	if team_nuke_cooldown(game, actor) > 0.0:
		return false
	var wallet := ResourceManager.get_wallet(actor)
	var uplink_mult := 0.75 if game.team_has_tech(actor, "strategic_uplinks") else 1.0
	if not Economy.spend(wallet, {
		Economy.Res.GEOTHERMAL: int(round(200.0 * uplink_mult)),
		Economy.Res.IRON: int(round(300.0 * uplink_mult)),
		Economy.Res.OIL: int(round(180.0 * uplink_mult)),
	}):
		return false
	var cd := 45.0 * uplink_mult
	game.nuke_cooldowns[actor] = cd
	if actor == maxi(0, GameManager.local_team):
		game.nuke_cooldown = cd
	var target_pos := world_target
	if target_pos == Vector2.INF:
		target_pos = Vector2(1100, 900)
		var enemy_hq: Node2D = game._find_team_hq(1 if actor == 0 else 0)
		if enemy_hq != null:
			target_pos = enemy_hq.global_position
	var warn_dur := Strategic.NUKE_WARNING_SECONDS
	game.pending_nukes.append({
		"team": actor,
		"pos": target_pos,
		"timer": warn_dur,
		"duration": warn_dur,
		"radius": 180.0,
	})
	AudioManager.play_bark("nuke_warning", GameManager.faction_for_team(actor))
	if is_instance_valid(game.status_label):
		game.status_label.text = "WARNING: Nuclear launch detected — impact in %.1fs! Scatter forces!" % warn_dur
	game.queue_redraw()
	return true

static func detonate_nuke(game, nk: Dictionary) -> void:
	var actor := int(nk.get("team", 0))
	var target_pos: Vector2 = nk.get("pos", Vector2.ZERO)
	var blast_radius := float(nk.get("radius", 180.0))
	apply_aoe_damage(game, target_pos, blast_radius, 650.0, actor)
	if Strategic.creates_fallout("nuke") and game.map_data != null:
		var rad := Strategic.nuke_fallout_radius(4, 1.0)
		var cx := clampi(int(target_pos.x / 16.0), 0, game.map_data.width - 1)
		var cy := clampi(int(target_pos.y / 16.0), 0, game.map_data.height - 1)
		for dy in range(-rad, rad + 1):
			for dx in range(-rad, rad + 1):
				game.map_data.set_terrain(cx + dx, cy + dy, MapData.Terrain.WASTELAND)
		game._update_terrain_image()
	game.active_vfx.append({"type": "nuke", "pos": target_pos, "radius": blast_radius, "color": Color(1.0, 0.45, 0.1, 0.8), "timer": 2.0, "duration": 2.0})
	game.spawn_explosion_vfx(target_pos, blast_radius * 0.45)
	AudioManager.play_sfx("unit_explode")

static func apply_aoe_damage(game, center: Vector2, radius: float, dmg: float, attacker_team: int) -> void:
	for u in game.get_tree().get_nodes_in_group("units"):
		if is_instance_valid(u) and not u.is_exploding and not GameManager.is_allied(attacker_team, int(u.team)) and u.global_position.distance_to(center) <= radius:
			u.take_damage(dmg)
	for b in game.get_tree().get_nodes_in_group("buildings"):
		if is_instance_valid(b) and not b.is_exploding and not GameManager.is_allied(attacker_team, int(b.team)) and b.global_position.distance_to(center) <= radius:
			b.take_damage(dmg)
	for cr in game.wildlife_herd:
		if bool(cr.get("alive", true)) and Vector2(cr["pos"]).distance_to(center) <= radius:
			WildlifeRef.apply_damage(cr, dmg, center)
