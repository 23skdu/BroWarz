# scripts/game/vision_service.gd
class_name VisionService
extends RefCounted

## Fog-of-war visibility service extracted from game.gd: per-team
## knowledge fogs (cached once per AI turn), building vision ranges,
## radar support, and fog-gated enemy visibility queries. Statics take
## the owning game scene (duck-typed) for live state.

const TILE_SIZE: float = 16.0



static func sonar_reveals(game, observer_team: int, target_pos: Vector2) -> bool:
	for buoy in game.sonar_buoys:
		if SonarBuoy.reveals_sub(buoy, observer_team, target_pos, true):
			return true
	return false

static func init_team_fogs(game) -> void:
	game.team_fogs.clear()
	game._team_fog_serial.clear()
	if game.map_data == null:
		return
	for value in GameManager.teams:
		var team := int(value)
		game.team_fogs[team] = FogOfWar.new(game.map_data.width, game.map_data.height, game.map_data)

## Each AI side gets its own knowledge fog. Spectator mode disables the human
## fog overlay, but AIs must still discover enemies through their own scouts.
## Team fog refreshed at most once per AI turn serial; all visibility
## queries inside one turn share the same grid (positions are frozen
## for decision-making within a turn anyway).

static func refresh_team_fog_cached(game, team: int) -> FogOfWar:
	if int(game._team_fog_serial.get(team, -999999)) == game._ai_turn_serial and game.team_fogs.get(team, null) != null:
		return game.team_fogs[team]
	var tf := refresh_team_fog(game, team)
	game._team_fog_serial[team] = game._ai_turn_serial
	return tf

static func refresh_team_fog(game, team: int) -> FogOfWar:
	var tf: FogOfWar = game.team_fogs.get(team, null)
	if tf == null and game.map_data != null:
		tf = FogOfWar.new(game.map_data.width, game.map_data.height, game.map_data)
		game.team_fogs[team] = tf
	if tf == null:
		return null
	tf.reset_visibility()
	for u in game.units_container.get_children():
		if not is_instance_valid(u) or u.is_exploding or not GameManager.is_allied(team, int(u.team)):
			continue
		var sight_tiles := 8
		if u.has_method("effective_sight"):
			sight_tiles = maxi(1, int(float(u.effective_sight()) / TILE_SIZE))
		elif u.stats:
			sight_tiles = maxi(1, int(u.stats.sight / TILE_SIZE))
		tf.mark_visible(
			int(u.global_position.x / TILE_SIZE), int(u.global_position.y / TILE_SIZE), sight_tiles
		)
	for b in game.get_tree().get_nodes_in_group("buildings"):
		if not is_instance_valid(b) or b.is_exploding or not GameManager.is_allied(team, int(b.team)):
			continue
		var range_px := building_vision_px(game, b, team)
		if range_px <= 0.0:
			continue
		tf.mark_visible(
			int(b.global_position.x / TILE_SIZE), int(b.global_position.y / TILE_SIZE),
			maxi(1, ceili(range_px / TILE_SIZE)),
		)
	for buoy in game.sonar_buoys:
		if not SonarBuoy.is_active(buoy, game.elapsed_time):
			continue
		if not GameManager.is_allied(team, int(buoy.get("owner_team", -1))):
			continue
		var bpos: Vector2 = buoy.get("pos", Vector2.ZERO)
		tf.mark_visible(
			int(bpos.x / TILE_SIZE), int(bpos.y / TILE_SIZE),
			maxi(1, ceili(float(buoy.get("radius_px", SonarBuoy.RADIUS_PX)) / TILE_SIZE)),
		)
	return tf

## Structures normally see a short perimeter. Radar buildings (radar and
## sapper missile towers) sweep a limited range that collapses when unpowered.

static func building_vision_px(game, b: Node2D, team: int) -> float:
	if not is_instance_valid(b) or b.stats == null:
		return 80.0
	if not game._is_constructed(b):
		return 0.0
	if b.stats.radar_range <= 0.0:
		return 80.0
	return b.stats.radar_range * clampf(game.get_team_power_efficiency(team), 0.0, 1.0)

## Best powered radar sweep covering an observer. Units use this to acquire
## cloaked contacts in the same limited area the radar reveals on the map.

static func radar_support_range(game, observer_team: int, observer_pos: Vector2) -> float:
	var best := 0.0
	for b in game.get_tree().get_nodes_in_group("buildings"):
		if not is_instance_valid(b) or b.is_exploding or not GameManager.is_allied(observer_team, int(b.team)):
			continue
		if b.stats == null or b.stats.radar_range <= 0.0:
			continue
		var sweep_range := building_vision_px(game, b, observer_team)
		if sweep_range > 0.0 and b.global_position.distance_to(observer_pos) <= sweep_range:
			best = maxf(best, sweep_range)
	return best

## `team_units` optionally pre-fetches the observer team's unit list so
## cloaked/submerged candidate checks don't rescan it per candidate.

static func node_visible_to_team(game, team: int, node: Node2D, tf: FogOfWar, team_units: Array = []) -> bool:
	var allies: Array = team_units if not team_units.is_empty() else game._get_team_units(team)
	var node_team := int(node.get("team"))
	if node_team == team or GameManager.is_allied(team, node_team):
		return true
	var pos: Vector2 = node.global_position
	if tf != null:
		if not tf.is_visible(int(pos.x / TILE_SIZE), int(pos.y / TILE_SIZE)):
			return false
	if not node.is_in_group("units"):
		return true
	if node.stats and node.stats.armor_class == Damage.ArmorClass.SUBMERGED:
		if sonar_reveals(game, team, pos):
			return true
		for ally in allies:
			if ally.stats == null:
				continue
			var has_sonar := Vision.is_sonar_unit(ally.stats.id)
			var ally_sight: float = float(ally.effective_sight()) if ally.has_method("effective_sight") else float(ally.stats.sight)
			if Vision.sub_detected(ally_sight, ally.global_position.distance_to(pos), has_sonar):
				return true
		return false
	if node.has_method("is_cloaked") and node.is_cloaked():
		for ally in allies:
			if ally.stats == null:
				continue
			var has_radar: bool = Vision.is_sonar_unit(ally.stats.id) or Vision.is_radar_unit(ally.stats.id)
			var ally_sight: float = float(ally.effective_sight()) if ally.has_method("effective_sight") else float(ally.stats.sight)
			if Vision.stealth_detected(ally_sight, ally.global_position.distance_to(pos), true, has_radar):
				return true
		for b in game.get_tree().get_nodes_in_group("buildings"):
			if not is_instance_valid(b) or b.is_exploding or not GameManager.is_allied(team, int(b.team)):
				continue
			if b.stats == null or b.stats.radar_range <= 0.0:
				continue
			var radar_px := building_vision_px(game, b, team)
			if radar_px > 0.0 and Vision.stealth_detected(radar_px, b.global_position.distance_to(pos), true, true):
				return true
		return false
	return true

## Enemy units this side can actually observe. AI defense and counter-
## production must not use spectator knowledge or hidden enemy movements.

static func visible_enemy_units(game, team: int) -> Array:
	var knowledge_fog: FogOfWar = game.fog
	if GameManager.is_ai_team(team):
		knowledge_fog = refresh_team_fog_cached(game, team)
	var team_units: Array = game._get_team_units(team)
	var out: Array = []
	for u in game._enemy_units(team):
		if node_visible_to_team(game, team, u, knowledge_fog, team_units):
			out.append(u)
	return out

## Nearest enemy the team can currently see. Fog of war must not reveal
## unit/node positions to the AI, and distant weak targets must not override
## nearby contacts.

static func find_nearest_visible_enemy(game, team: int, from_pos: Vector2, max_dist: float) -> Node2D:
	var best: Node2D = null
	var best_dist := max_dist
	var knowledge_fog: FogOfWar = game.fog
	if GameManager.is_ai_team(team):
		knowledge_fog = refresh_team_fog_cached(game, team)
	var team_units: Array = game._get_team_units(team)
	var groups := ["units", "buildings"]
	for group_name in groups:
		for node in game.get_tree().get_nodes_in_group(group_name):
			if not is_instance_valid(node) or node.is_exploding:
				continue
			if int(node.get("team")) == team or GameManager.is_allied(team, int(node.get("team"))):
				continue
			if not node_visible_to_team(game, team, node, knowledge_fog, team_units):
				continue
			var d := from_pos.distance_to(node.global_position)
			if d < best_dist:
				best_dist = d
				best = node
	return best

static func visible_enemy_buildings(game, team: int) -> Array:
	var knowledge_fog: FogOfWar = game.fog
	if GameManager.is_ai_team(team):
		knowledge_fog = refresh_team_fog_cached(game, team)
	var team_units: Array = game._get_team_units(team)
	var out: Array = []
	for b in game.get_tree().get_nodes_in_group("buildings"):
		if not is_instance_valid(b) or ("is_exploding" in b and b.is_exploding):
			continue
		if int(b.team) == team or GameManager.is_allied(team, int(b.team)):
			continue
		if node_visible_to_team(game, team, b, knowledge_fog, team_units):
			out.append(b)
	return out
