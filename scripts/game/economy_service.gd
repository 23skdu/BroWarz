# scripts/game/economy_service.gd
class_name EconomyService
extends RefCounted

## Economy/power upkeep extracted from game.gd: extractor/farm bonuses,
## team power summaries, deposit harvesting with depletion handling,
## and the periodic power-efficiency tick. Statics take the owning
## game scene (duck-typed) for live state.


const FortRegistryRef := preload("res://scripts/core/fort_registry.gd")
const EXTRACTOR_RATES := {
	Economy.Res.OIL: 8, Economy.Res.IRON: 12, Economy.Res.GEOTHERMAL: 5, Economy.Res.FOOD: 8,
}

static func nearest_live_deposit(game, pos: Vector2) -> Dictionary:
	var best := {}
	var best_dist := 112.0
	for rd in game.resource_deposits:
		var dep: ResourceDeposit = rd.get("deposit", null)
		if dep == null or dep.is_depleted():
			continue
		var dpos: Vector2 = rd.get("pos", Vector2.ZERO)
		var dist := pos.distance_to(dpos)
		if dist <= best_dist:
			best_dist = dist
			best = rd
	return best

static func bonus_for_building(game, b: Node2D) -> Dictionary:
	if not is_instance_valid(b) or b.stats == null:
		return {}
	if not game._is_constructed(b):
		return {}
	var team := int(b.team)
	if b.stats.id == "extractor":
		var rd := nearest_live_deposit(game, b.global_position)
		if not rd.is_empty():
			var dep_type := int((rd["deposit"] as ResourceDeposit).type)
			return {
				"team": team, "cap": 0,
				"rates": {dep_type: int(EXTRACTOR_RATES.get(dep_type, 0))},
			}
	if b.stats.id == "farm":
		return {"team": team, "cap": 8, "rates": {}}
	return {}

static func apply_building_bonus(game, b: Node2D, apply: bool) -> void:
	if not is_instance_valid(b):
		return
	var key := b.get_instance_id()
	if not apply:
		if not game.building_bonuses.has(key):
			return
		var old: Dictionary = game.building_bonuses[key]
		game.building_bonuses.erase(key)
		var old_team := int(old.get("team", b.team))
		for res in (old.get("rates", {}) as Dictionary).keys():
			var amount := int((old["rates"] as Dictionary)[res])
			ResourceManager.set_rate(old_team, int(res), maxi(0, ResourceManager.get_base_rate(old_team, int(res)) - amount))
		ResourceManager.caps[old_team] = maxi(0, int(ResourceManager.caps.get(old_team, 20)) - int(old.get("cap", 0)))
		return
	if game.building_bonuses.has(key):
		return
	var bonus := bonus_for_building(game, b)
	if bonus.is_empty():
		return
	game.building_bonuses[key] = bonus
	var team := int(bonus.get("team", b.team))
	for res in (bonus.get("rates", {}) as Dictionary).keys():
		var amount := int((bonus["rates"] as Dictionary)[res])
		ResourceManager.set_rate(team, int(res), ResourceManager.get_base_rate(team, int(res)) + amount)
	ResourceManager.caps[team] = int(ResourceManager.caps.get(team, 20)) + int(bonus.get("cap", 0))

static func rebuild_building_bonuses(game) -> void:
	# Called after quickload: restored base rates already include building
	# bonuses, so rates are re-tracked (not re-applied) for exact future
	# revocation. Caps, however, are recomputed absolutely from building
	# counts (20 base + 8 per farm) instead of trusting incremental drift.
	game.building_bonuses.clear()
	for pid in game._economy_team_ids():
		ResourceManager.caps[int(pid)] = 20
	for b in game.get_tree().get_nodes_in_group("buildings"):
		if not is_instance_valid(b) or ("is_exploding" in b and b.is_exploding):
			continue
		var bonus := bonus_for_building(game, b)
		if not bonus.is_empty():
			game.building_bonuses[b.get_instance_id()] = bonus
			var bteam := int(bonus.get("team", b.team))
			ResourceManager.caps[bteam] = int(ResourceManager.caps.get(bteam, 20)) + int(bonus.get("cap", 0))

static func team_power_summary(game, team: int) -> Dictionary:
	var bids: Array = []
	for b in game.get_tree().get_nodes_in_group("buildings"):
		if is_instance_valid(b) and not ("is_exploding" in b and b.is_exploding) and b.team == team and b.stats and game._is_constructed(b):
			bids.append(b.stats.id)
	return Power.team_power_summary(bids)

static func team_power_efficiency(game, team: int) -> float:
	return float(team_power_summary(game, team).get("efficiency", 1.0))

static func harvest_deposits(game, delta: float) -> void:
	for rd in game.resource_deposits:
		var dep: ResourceDeposit = rd["deposit"]
		if dep == null or dep.is_depleted():
			continue
		var collector_team := -1
		var pos: Vector2 = rd["pos"]
		for b in game.get_tree().get_nodes_in_group("buildings"):
			if not is_instance_valid(b) or b.is_exploding or b.stats == null or b.stats.id != "extractor" or not game._is_constructed(b):
				continue
			if b.global_position.distance_to(pos) <= 112.0:
				collector_team = int(b.team)
				break
		if collector_team < 0:
			continue
		var amount := dep.harvest(delta)
		if amount <= 0:
			continue
		if not ResourceManager.wallets.has(collector_team):
			ResourceManager.init_player(collector_team)
		ResourceManager.wallets[collector_team][dep.type] = int(ResourceManager.wallets[collector_team].get(dep.type, 0)) + amount
		game.record_match_stat(collector_team, "resources_harvested", amount)
		if dep.is_depleted():
			# The deposit is gone: every extractor ranked on it loses its
			# flat rate bonus immediately instead of paying out forever.
			for b in game.get_tree().get_nodes_in_group("buildings"):
				if is_instance_valid(b) and b.stats != null and b.stats.id == "extractor" and b.global_position.distance_to(pos) <= 112.0:
					apply_building_bonus(game, b, false)
			if is_instance_valid(game.status_label) and GameManager.is_allied(GameManager.local_team, collector_team):
				game.status_label.text = "%s deposit depleted near your extractor" % ["Oil", "Iron", "Geo", "Food"][clampi(dep.type, 0, 3)]

static func tick_power(game) -> void:
	for t in GameManager.teams:
		var bids: Array = game._get_team_building_ids(t)
		var summary := Power.team_power_summary(bids)
		var eff := Power.efficiency(float(summary["balance"]))
		ResourceManager.set_power_efficiency(t, eff)

## Spatial hash over unit positions for fast radius queries (Step 20).
## Positions and nodes stay index-aligned so callers receive actual units.

## Building lifecycle callbacks moved from game.gd (F41).

static func on_building_constructed(game, b: Node2D) -> void:
	if not is_instance_valid(b):
		return
	game._apply_building_bonus(b, true)
	FortRegistryRef.register(GameManager.fort_blocks, b)
	if b.stats != null and b.stats.id == "extractor" and not game.building_bonuses.has(b.get_instance_id()) \
			and int(b.team) == GameManager.local_team and is_instance_valid(game.status_label):
		game.status_label.text = "Extractor built away from a deposit: no collection bonus or payout."

static func on_building_destroyed(game, b: Node2D) -> void:
	game._apply_building_bonus(b, false)
	if is_instance_valid(b):
		game.record_match_stat(int(b.team), "buildings_lost", 1)
		# Free the footprint tiles so the site can be rebuilt on; previously
		# Placement.free_footprint was never called and destroyed buildings
		# blocked their tiles for the rest of the match.
		if b.stats != null:
			Placement.free_footprint(game.occupied_tiles, b.stats.footprint, game._building_origin(b.global_position, b.stats.footprint))
