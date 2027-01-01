# scripts/game/spawn_service.gd
class_name SpawnService
extends RefCounted

## Match setup + placement services extracted from game.gd: economy
## initialization, starting bases, HQ tile resolution, entity spawns,
## placement anchor/search, and deposit claiming. Statics take the
## owning game scene (duck-typed) where live state is needed.

const TILE_SIZE: float = 16.0
const MIN_SPAWN_SEPARATION: int = 24 # tiles; prevents instant base-to-base contact


static func init_economies(game) -> void:
	var start_res := {
		Economy.Res.OIL: 200,
		Economy.Res.IRON: 320,
		Economy.Res.GEOTHERMAL: 100,
		Economy.Res.FOOD: 150,
	}
	for pid in game._economy_team_ids():
		ResourceManager.init_player(pid, start_res)
		var mult := 1.0
		if GameManager.is_ai_team(pid):
			mult = AI.income_multiplier(GameManager.difficulty_for_team(pid))
		set_base_rates(pid, mult)
		ResourceManager.caps[pid] = 20

static func set_base_rates(pid: int, mult: float) -> void:
	# Slower income gives both sides time to scout and field a first wave.
	ResourceManager.set_rate(pid, Economy.Res.OIL, int(round(9.0 * mult)))
	ResourceManager.set_rate(pid, Economy.Res.IRON, int(round(16.0 * mult)))
	ResourceManager.set_rate(pid, Economy.Res.GEOTHERMAL, int(round(5.0 * mult)))
	ResourceManager.set_rate(pid, Economy.Res.FOOD, int(round(8.0 * mult)))

static func spawn_starting_bases(game) -> void:
	var spawns := resolve_hq_tiles(game)
	var starters: Array = []
	# Every team, including multiplayer seats 2/3, begins with exactly one HQ.
	# Production, economy and defense structures must be built or captured.
	for team in GameManager.teams:
		var team_tile: Vector2i = spawns.get(team, Vector2i(4, 4))
		var facing := 1 if team % 2 == 0 else -1
		starters.append(spawn_building_by_id(game, "hq", tile_world(game, team_tile), team))
		# A small escort lets new players scout and defend while they expand;
		# these are units, not additional starting buildings.
		spawn_unit_by_id(game, "riflebot", tile_world(game, team_tile + Vector2i(4 * facing, 4 * facing)), team)
		spawn_unit_by_id(game, "riflebot", tile_world(game, team_tile + Vector2i(6 * facing, 4 * facing)), team)
		spawn_unit_by_id(game, "rocketbot", tile_world(game, team_tile + Vector2i(4 * facing, 6 * facing)), team)
		spawn_unit_by_id(game, "sapperbot", tile_world(game, team_tile + Vector2i(2 * facing, 4 * facing)), team)
		# A starting recon platform gives both human and AI sides a way to
		# pierce fog immediately without granting any extra starting building.
		spawn_unit_by_id(game, "scout_drone", tile_world(game, team_tile + Vector2i(2 * facing, 8 * facing)), team)

	# Starting buildings occupy their tiles so players cannot build on top of them.
	for b in starters:
		if is_instance_valid(b) and b.stats != null:
			Placement.occupy(game.occupied_tiles, b.stats.footprint, building_origin(b.global_position, b.stats.footprint))

	# Open the game.camera on the player's actual spawn rather than a fixed corner.
	if game.camera != null:
		game.camera.position = game._clamp_camera(tile_world(game, spawns.get(0, Vector2i(4, 4))))

static func tile_world(game, tile: Vector2i) -> Vector2:
	var t := tile
	if game.map_data != null:
		t.x = clampi(t.x, 0, game.map_data.width - 1)
		t.y = clampi(t.y, 0, game.map_data.height - 1)
	return Vector2((float(t.x) + 0.5) * TILE_SIZE, (float(t.y) + 0.5) * TILE_SIZE)

static func resolve_hq_tiles(game) -> Dictionary:
	if game.map_data == null:
		return {0: Vector2i(4, 4), 1: Vector2i(64, 52)}
	var player_fallback := Vector2i(4, 4)
	var ai_fallback := Vector2i(maxi(5, game.map_data.width - 5), maxi(5, game.map_data.height - 5))
	var authored_player: Vector2i = game.map_data.get_hq_spawn(0)
	var authored_ai: Vector2i = game.map_data.get_hq_spawn(1)
	if authored_player.x >= 0 and authored_player.y >= 0:
		player_fallback = authored_player
	if authored_ai.x >= 0 and authored_ai.y >= 0:
		ai_fallback = authored_ai
	var player_tile := nearest_vehicle_tile(game.map_data, player_fallback)
	var reachable := reachable_vehicle_tiles(game.map_data, player_tile)
	var ai_tile := choose_ai_tile(game.map_data, ai_fallback, player_tile, reachable)
	var result := {0: player_tile, 1: ai_tile}
	for team in GameManager.teams:
		if int(team) in [0, 1] or result.has(int(team)):
			continue
		var preferred: Vector2i = game.map_data.get_hq_spawn(int(team)) if game.map_data != null else Vector2i(-1, -1)
		if preferred.x < 0 or preferred.y < 0:
			preferred = Vector2i(
				game.map_data.width - 5 - int(team) * 4 if game.map_data != null else 16,
				5 + int(team) * 4
			)
		var team_tile := nearest_vehicle_tile(game.map_data, preferred)
		var team_reachable := reachable_vehicle_tiles(game.map_data, team_tile)
		if team_reachable.is_empty() and game.map_data != null:
			for y in range(game.map_data.height):
				for x in range(game.map_data.width):
					if MapData.is_passable(game.map_data.get_terrain(x, y), 1):
						team_reachable[Vector2i(x, y)] = true
		var best: Vector2i = team_tile
		var best_score := -1.0
		for tile in team_reachable.keys():
			var min_sep := 9999
			for used in result.values():
				min_sep = mini(min_sep, tile_separation(tile, used))
			var score := float(min_sep) - float(tile_separation(tile, preferred)) * 0.01
			if score > best_score:
				best_score = score
				best = tile
		result[int(team)] = best
	return result

static func choose_ai_tile(map_data, preferred: Vector2i, player_tile: Vector2i, reachable: Dictionary) -> Vector2i:
	# Honour authored spawns when they are already valid and well separated.
	if reachable.has(preferred) and tile_separation(preferred, player_tile) >= MIN_SPAWN_SEPARATION:
		return preferred
	var pool: Array = []
	var far_enough := false
	for tile in reachable.keys():
		pool.append(tile)
		if tile_separation(tile, player_tile) >= MIN_SPAWN_SEPARATION:
			far_enough = true
	# Disconnected or tiny passable regions: pick any passable tile far away.
	if not far_enough and map_data != null:
		pool.clear()
		for y in range(map_data.height):
			for x in range(map_data.width):
				if MapData.is_passable(map_data.get_terrain(x, y), 1):
					pool.append(Vector2i(x, y))
	var best: Vector2i = preferred
	var best_score := -1.0
	for tile in pool:
		var score := float(tile_separation(tile, player_tile)) - float(tile_separation(tile, preferred)) * 0.01
		if score > best_score:
			best_score = score
			best = tile
	return best

static func tile_separation(a: Vector2i, b: Vector2i) -> int:
	return maxi(absi(a.x - b.x), absi(a.y - b.y))

static func reachable_vehicle_tiles(map_data, origin: Vector2i) -> Dictionary:
	var seen := {}
	if map_data == null or not is_vehicle_tile(map_data, origin):
		return seen
	var queue: Array[Vector2i] = [origin]
	seen[origin] = true
	var head := 0
	var dirs := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
	while head < queue.size():
		var cur: Vector2i = queue[head]
		head += 1
		for d in dirs:
			var nb: Vector2i = cur + d
			if seen.has(nb) or not is_vehicle_tile(map_data, nb):
				continue
			seen[nb] = true
			queue.append(nb)
	return seen

static func is_vehicle_tile(map_data, tile: Vector2i) -> bool:
	return map_data != null and map_data.in_bounds(tile.x, tile.y) \
		and MapData.is_passable(map_data.get_terrain(tile.x, tile.y), 1)

static func nearest_vehicle_tile(map_data, origin: Vector2i) -> Vector2i:
	if map_data == null:
		return origin
	var max_radius := maxi(map_data.width, map_data.height)
	for radius in range(0, max_radius):
		for dy in range(-radius, radius + 1):
			for dx in range(-radius, radius + 1):
				if maxi(absi(dx), absi(dy)) != radius:
					continue
				var t := origin + Vector2i(dx, dy)
				if is_vehicle_tile(map_data, t):
					return t
	return origin

static func spawn_unit(game, pos: Vector2, team: int) -> void:
	spawn_unit_by_id(game, "riflebot", pos, team)

## Chess-style variant used for mirrored corporations (black/white).

static func spawn_unit_by_id(game, uid: String, pos: Vector2, team: int) -> Node2D:
	var u = preload("res://scenes/unit.tscn").instantiate()
	var s: UnitStats = GameManager.registry.get_unit(uid)
	if s == null:
		s = UnitStats.new()
		s.id = uid
		s.display_name = uid.capitalize()
	u.setup(s, team)
	var uf = GameManager.faction_for_team(team)
	var variant: int = game.color_variant_for_team(team)
	var body = u.get_node_or_null("Body")
	if body:
		body.color = Faction.colorblind_color_of(uf, SettingsManager.colorblind_palette(), variant)
	u.global_position = pos
	game.units_container.add_child(u)
	if game._stats_recording:
		game.record_match_stat(team, "units_trained", 1)
	return u

static func spawn_building_by_id(game, bid: String, pos: Vector2, team: int, constructing: bool = false) -> Node2D:
	var b = preload("res://scenes/building.tscn").instantiate()
	var s: BuildingStats = GameManager.registry.get_building(bid)
	if s == null:
		s = BuildingStats.new()
		s.id = bid
		s.display_name = bid.capitalize()
		s.is_hq = (bid == "hq")
	b.setup(s, team)
	var bf = GameManager.faction_for_team(team)
	var variant: int = game.color_variant_for_team(team)
	var bbody = b.get_node_or_null("Body")
	if bbody:
		bbody.color = Faction.colorblind_color_of(bf, SettingsManager.colorblind_palette(), variant)
	b.global_position = pos
	game.add_child(b)
	if constructing:
		b.constructing = true
		b.construction_total = float(s.build_time)
		b.construction_start = game.elapsed_time
	else:
		# Fortification blocks only register once the structure stands.
		FortRegistry.register(GameManager.fort_blocks, b)
	if game._stats_recording:
		game.record_match_stat(team, "buildings_built", 1)
	return b

## True when `b` is finished constructing (lazily completing it first
## when its elapsed-time budget has expired). Completed/test spawns and
## nulls count as constructed.

static func building_anchor(game, team: int) -> Vector2:
	var hq := find_team_hq(game, team)
	if hq != null:
		return hq.global_position
	var count := 0
	var sum := Vector2.ZERO
	for b in game.get_tree().get_nodes_in_group("buildings"):
		if is_instance_valid(b) and int(b.team) == team:
			sum += b.global_position
			count += 1
	if count > 0:
		return sum / float(count)
	return Vector2(160, 160) if team == 0 else Vector2(1080, 880)

## Deterministic ring search around a base. Every candidate must satisfy the
## same placement rules as a human click, so auto-placed AI structures never
## land on water, mountains or tiles occupied by another building.

static func find_free_build_tile(game,
	team: int, bid: String, footprint: Vector2i, anchor: Vector2,
	min_ring: int = 3, max_ring: int = -1
) -> Vector2i:
	if game.map_data == null:
		return Vector2i(-1, -1)
	var base := Vector2i(int(anchor.x / TILE_SIZE), int(anchor.y / TILE_SIZE))
	var start := wrapi(team * 5 + game._count_team_buildings(team, bid) * 3, 0, 16)
	var limit := mini(game.map_data.width, game.map_data.height)
	if max_ring > 0:
		limit = mini(limit, max_ring + 1)
	for ring in range(maxi(1, min_ring), limit):
		for step in range(16):
			var angle := TAU * float((step + start) % 16) / 16.0
			var tile := base + Vector2i(
				roundi(cos(angle) * float(ring)), roundi(sin(angle) * float(ring))
			)
			if Placement.can_place_building(game.map_data, bid, footprint, tile, game.occupied_tiles):
				return tile
	return Vector2i(-1, -1)

## Tile origin (top-left footprint tile) for a building CENTERED at `pos`.
## Every occupancy site (click placement, ghost preview, starting bases,
## quickload, destruction freeing) derives the origin this way so the
## tiles reserved are exactly the tiles later freed — the old code
## occupied from the center tile toward +x/+y at spawn/load sites while
## click-placement reserved from the clicked tile, shifting footprints.

static func building_origin(pos: Vector2, footprint: Vector2i) -> Vector2i:
	var tile := Vector2i(int(pos.x / TILE_SIZE), int(pos.y / TILE_SIZE))
	return tile - Vector2i(footprint.x / 2, footprint.y / 2)

static func find_team_hq(game, team: int) -> Node2D:
	for b in game.get_tree().get_nodes_in_group("buildings"):
		if is_instance_valid(b) and not b.is_exploding and b.team == team and b.stats and b.stats.is_hq:
			return b
	return null

static func find_unclaimed_deposit_pos(game, _team: int, anchor: Vector2, visible_enemies: Array) -> Vector2:
	var best_pos := Vector2.INF
	var best_dist := INF
	for rd in game.resource_deposits:
		var dep: ResourceDeposit = rd.get("deposit", null)
		if dep == null or dep.is_depleted():
			continue
		var pos: Vector2 = rd.get("pos", Vector2.INF)
		if pos == Vector2.INF:
			continue
		# Skip deposits already harvested by any extractor.
		var claimed := false
		for b in game.get_tree().get_nodes_in_group("buildings"):
			if is_instance_valid(b) and not b.is_exploding and b.stats != null and b.stats.id == "extractor":
				if b.global_position.distance_to(pos) <= 112.0:
					claimed = true
					break
		if claimed:
			continue
		# Avoid walking into an actively contested deposit with visible hostiles on it.
		var contested := false
		for eu in visible_enemies:
			if is_instance_valid(eu) and eu.global_position.distance_to(pos) <= 180.0:
				contested = true
				break
		if contested:
			continue
		var d := anchor.distance_to(pos)
		if d < best_dist:
			best_dist = d
			best_pos = pos
	return best_pos
