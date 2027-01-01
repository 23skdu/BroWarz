# scripts/game/team_queries.gd
class_name TeamQueries
extends RefCounted

## Team/unit/building queries extracted from game.gd: team unit and
## building inventories, unit classification counts, spatial-radius
## queries and economy team ids. Statics take the owning game scene
## (duck-typed) for live containers.



static func economy_team_ids() -> Array:
	var ids: Dictionary = {}
	for value in GameManager.teams:
		ids[int(value)] = true
	for value in ResourceManager.wallets.keys():
		ids[int(value)] = true
	var out: Array = ids.keys()
	out.sort()
	return out

static func is_constructed(b: Node2D) -> bool:
	if b == null or not is_instance_valid(b):
		return true
	if not bool(b.get("constructing")):
		return true
	if b.has_method("_check_construction_complete"):
		b._check_construction_complete()
	return not bool(b.get("constructing"))

static func team_has_completed_building(game, team: int, bid: String) -> bool:
	for b in game.get_tree().get_nodes_in_group("buildings"):
		if is_instance_valid(b) and not b.is_exploding and int(b.team) == team and b.stats != null and String(b.stats.id) == bid:
			if is_constructed(b):
				return true
	return false

## Construction finished: grant economy bonuses and fortification blocks
## that were deferred while the building was under construction.

static func enemy_units(game, team: int) -> Array:
	var out: Array = []
	for u in game.units_container.get_children():
		if is_instance_valid(u) and not u.is_exploding and int(u.team) != team and not GameManager.is_allied(team, int(u.team)):
			out.append(u)
	return out

static func get_team_units(game, team: int) -> Array:
	var res: Array = []
	for u in game.units_container.get_children():
		if is_instance_valid(u) and not u.is_exploding and u.team == team:
			res.append(u)
	return res

static func classify_units(unit_list: Array) -> Dictionary:
	var counts := {
		"infantry": 0, "vehicle": 0, "naval": 0, "air": 0,
		"stealth": 0, "submerged": 0, "worker": 0, "scout": 0,
		"anti_air": 0, "siege": 0, "total": 0, "adv_engineer": 0,
	}
	for u in unit_list:
		if not is_instance_valid(u) or u.stats == null:
			counts["infantry"] += 1
			counts["total"] += 1
			continue
		counts["total"] += 1
		var uid := String(u.stats.id)
		var uclass := int(u.stats.unit_class)
		match uclass:
			1, 7: counts["vehicle"] += 1
			2, 4: counts["naval"] += 1
			3: counts["air"] += 1
			_: counts["infantry"] += 1
		if bool(u.stats.stealth):
			counts["stealth"] += 1
		if int(u.stats.armor_class) == Damage.ArmorClass.SUBMERGED:
			counts["submerged"] += 1
		var role := AI.unit_role(uid, uclass, float(u.stats.range_px), bool(u.stats.stealth))
		if uid == "adv_engineerbot":
			counts["adv_engineer"] += 1
		if role == "worker":
			counts["worker"] += 1
		elif role == "scout":
			counts["scout"] += 1
		elif role == "anti_air":
			counts["anti_air"] += 1
		elif role == "standoff":
			counts["siege"] += 1
	return counts

static func get_team_building_counts(game, team: int) -> Dictionary:
	var d: Dictionary = {}
	for b in game.get_tree().get_nodes_in_group("buildings"):
		if is_instance_valid(b) and not b.is_exploding and b.team == team and b.stats:
			var bid: String = b.stats.id
			d[bid] = int(d.get(bid, 0)) + 1
	return d

static func count_team_buildings(game, team: int, bid: String) -> int:
	return int(get_team_building_counts(game, team).get(bid, 0))

## Live power grid: each building has a power delta (production/consumption);
## a deficit applies Power.efficiency() to that team's rates.
static func units_near(game, center: Vector2, radius: float) -> Array:
	var out: Array = []
	for i in UnitVisual.query_spatial_radius(game.spatial_unit_grid, game.spatial_unit_positions, center, radius):
		if i >= 0 and i < game.spatial_unit_nodes.size():
			out.append(game.spatial_unit_nodes[i])
	return out

static func units_near_meta(game, center: Vector2, radius: float) -> Array[int]:
	var out: Array[int] = []
	for i in UnitVisual.query_spatial_radius(game.spatial_unit_grid, game.spatial_unit_positions, center, radius):
		out.append(i)
	return out

static func get_team_building_ids(game, team: int) -> Array:
	var out: Array = []
	for b in game.get_tree().get_nodes_in_group("buildings"):
		if is_instance_valid(b) and not b.is_exploding and b.team == team and b.stats:
			out.append(str(b.stats.id))
	return out
