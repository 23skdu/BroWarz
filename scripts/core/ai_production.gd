# scripts/core/ai_production.gd
class_name AiProduction
extends RefCounted

## AI build-order/production selection extracted from ai.gd:
## counter-pick unit production, next-building selection and tech
## node choice. Pure statics over plain dictionaries.

static func can_produce(uid: String, available_producers: Array) -> bool:
	if available_producers.is_empty():
		return true
	var uclass: int = Faction.unit_class_for_id(uid)
	for prod_id in UnitRegistry.producer_ids_for_unit(uid, uclass):
		if available_producers.has(prod_id):
			return true
	return false

## Faction-adjusted registry cost for a unit id (single source of truth:
## UnitRegistry). The AI used to embed hand-copied magic costs that had
## drifted from the registry, so it believed it could afford units the
## real economy would reject (and vice versa).
static func unit_cost(uid: String, faction_id: int) -> Dictionary:
	var s := GameManager.registry.get_unit(uid)
	if s == null:
		return {}
	return Faction.effective_unit_cost(faction_id, s)

static func can_train(
	uid: String, oil: int, iron: int, geo: int, food: int,
	faction_id: int, available_producers: Array
) -> bool:
	var cost := unit_cost(uid, faction_id)
	if cost.is_empty():
		return false
	return oil >= int(cost.get("oil", 0)) and iron >= int(cost.get("iron", 0)) \
		and geo >= int(cost.get("geo", 0)) and food >= int(cost.get("food", 0)) \
		and can_produce(uid, available_producers)

static func choose_production_unit(
	wallet: Dictionary, enemy_counts: Dictionary, tech_tier: int = 1, faction_id: int = -1,
	own_counts: Dictionary = {}, available_producers: Array = []
) -> String:
	# Counter-pick against enemy army composition while respecting budget,
	# faction doctrine, existing producers, and tech tier.
	var oil: int = int(wallet.get(Economy.Res.OIL, wallet.get("oil", 0)))
	var iron: int = int(wallet.get(Economy.Res.IRON, wallet.get("iron", 0)))
	var geo: int = int(wallet.get(Economy.Res.GEOTHERMAL, wallet.get("geo", 0)))
	var food: int = int(wallet.get(Economy.Res.FOOD, wallet.get("food", 0)))
	var enemy_air: int = int(enemy_counts.get("air", 0))
	var enemy_veh: int = int(enemy_counts.get("vehicle", 0))
	var enemy_inf: int = int(enemy_counts.get("infantry", 0))
	var enemy_naval: int = int(enemy_counts.get("naval", 0))
	var enemy_sub: int = int(enemy_counts.get("submerged", 0))
	var enemy_stealth: int = int(enemy_counts.get("stealth", 0))
	var enemy_bld: int = int(enemy_counts.get("fortifications", 0))

	var own_workers: int = int(own_counts.get("worker", 1))
	var own_scouts: int = int(own_counts.get("scout", 1))
	var own_aa: int = int(own_counts.get("anti_air", 0))
	var own_naval: int = int(own_counts.get("naval", 0))
	var own_total: int = int(own_counts.get("total", 0))

	# Tier-3 construction (mech_factory_3 / advanced_shipyard / aeries_2)
	# legally requires an advanced construction bot. Once the AI owns a
	# tier-2 mech factory and fields no adv_engineerbot, training one
	# outranks discretionary production (workers still come first).
	if own_counts.has("worker") and own_workers < 1 and own_total >= 2 \
			and can_train("sapperbot", oil, iron, geo, food, faction_id, available_producers):
		return "sapperbot"
	if tech_tier >= 2 and int(own_counts.get("adv_engineer", 0)) < 1 \
			and available_producers.has("mech_factory_2") \
			and can_train("adv_engineerbot", oil, iron, geo, food, faction_id, available_producers):
		return "adv_engineerbot"
	if own_counts.has("scout") and own_scouts < 1 and own_total >= 3:
		if faction_id == Faction.Id.VESPER and can_train("ufo_wisp", oil, iron, geo, food, faction_id, available_producers):
			return "ufo_wisp"
		if faction_id == Faction.Id.LUMEN and can_train("lumen_oracle", oil, iron, geo, food, faction_id, available_producers):
			return "lumen_oracle"
		if can_train("scout_drone", oil, iron, geo, food, faction_id, available_producers):
			return "scout_drone"

	# Urgent threat counters (applied even for NPCs when an enemy force threatens
	# a hard counter gap; skipped when enemy_counts is empty).
	if enemy_air >= 2 and own_aa < enemy_air:
		if faction_id == Faction.Id.VESPER and can_train("ufo_talon", oil, iron, geo, food, faction_id, available_producers):
			return "ufo_talon"
		if can_train("aa_vehicle", oil, iron, geo, food, faction_id, available_producers):
			return "aa_vehicle"
		if can_train("fighter_drone", oil, iron, geo, food, faction_id, available_producers):
			return "fighter_drone"
	if enemy_sub >= 1 and own_naval < enemy_sub + 1 \
			and can_train("corvette", oil, iron, geo, food, faction_id, available_producers):
		return "corvette"
	if enemy_stealth >= 1 and own_scouts < 2:
		if faction_id == Faction.Id.LUMEN and can_train("lumen_oracle", oil, iron, geo, food, faction_id, available_producers):
			return "lumen_oracle"
		if can_train("awacs", oil, iron, geo, food, faction_id, available_producers):
			return "awacs"
	if enemy_naval >= 2 and own_naval < enemy_naval:
		if faction_id == Faction.Id.THALASSA and tech_tier >= 2 \
				and can_train("abyssal_trireme", oil, iron, geo, food, faction_id, available_producers):
			return "abyssal_trireme"
		if can_train("attack_sub", oil, iron, geo, food, faction_id, available_producers):
			return "attack_sub"
		if can_train("corvette", oil, iron, geo, food, faction_id, available_producers):
			return "corvette"

	# AI-only NPC factions prioritize their signature hulls when affordable & producible.
	match faction_id:
		Faction.Id.VESPER:
			if tech_tier >= 2 and can_train("ufo_nova", oil, iron, geo, food, faction_id, available_producers):
				return "ufo_nova"
			if can_train("ufo_talon", oil, iron, geo, food, faction_id, available_producers):
				return "ufo_talon"
			if can_train("ufo_wisp", oil, iron, geo, food, faction_id, available_producers):
				return "ufo_wisp"
		Faction.Id.THALASSA:
			if tech_tier >= 3 and can_train("leviathan_carrier", oil, iron, geo, food, faction_id, available_producers):
				return "leviathan_carrier"
			if tech_tier >= 2 and can_train("abyssal_trireme", oil, iron, geo, food, faction_id, available_producers):
				return "abyssal_trireme"
			if can_train("nereid_raider", oil, iron, geo, food, faction_id, available_producers):
				return "nereid_raider"
		Faction.Id.GRAVEBOUND:
			if tech_tier >= 3 and can_train("lichen_colossus", oil, iron, geo, food, faction_id, available_producers):
				return "lichen_colossus"
			if can_train("ghoul_stalker", oil, iron, geo, food, faction_id, available_producers):
				return "ghoul_stalker"
			if can_train("bone_legionary", oil, iron, geo, food, faction_id, available_producers):
				return "bone_legionary"
		Faction.Id.LUMEN:
			if tech_tier >= 2 and can_train("lumen_enforcer", oil, iron, geo, food, faction_id, available_producers):
				return "lumen_enforcer"
			if can_train("lumen_oracle", oil, iron, geo, food, faction_id, available_producers):
				return "lumen_oracle"
			if can_train("lumen_operative", oil, iron, geo, food, faction_id, available_producers):
				return "lumen_operative"
		Faction.Id.AERODYNE:
			if tech_tier >= 2 and can_train("bomber_drone", oil, iron, geo, food, faction_id, available_producers):
				return "bomber_drone"
			if can_train("fighter_drone", oil, iron, geo, food, faction_id, available_producers):
				return "fighter_drone"
		Faction.Id.FERROCORE:
			if tech_tier >= 3 and can_train("heavy_tank", oil, iron, geo, food, faction_id, available_producers):
				return "heavy_tank"
			if enemy_bld >= 2 and can_train("artillery", oil, iron, geo, food, faction_id, available_producers):
				return "artillery"
			if tech_tier >= 2 and can_train("mbt", oil, iron, geo, food, faction_id, available_producers):
				return "mbt"
		Faction.Id.PELAGIC:
			if tech_tier >= 3 and can_train("battleship", oil, iron, geo, food, faction_id, available_producers):
				return "battleship"
			if tech_tier >= 2 and can_train("attack_sub", oil, iron, geo, food, faction_id, available_producers):
				return "attack_sub"
			if can_train("corvette", oil, iron, geo, food, faction_id, available_producers):
				return "corvette"
		Faction.Id.VANGUARD:
			if enemy_veh >= 3 and can_train("rocketbot", oil, iron, geo, food, faction_id, available_producers):
				return "rocketbot"
			if can_train("stealthbot", oil, iron, geo, food, faction_id, available_producers):
				return "stealthbot"
			if can_train("sniperbot", oil, iron, geo, food, faction_id, available_producers):
				return "sniperbot"
			if can_train("light_mech", oil, iron, geo, food, faction_id, available_producers):
				return "light_mech"

	if tech_tier >= 3 and can_train("heavy_mech", oil, iron, geo, food, faction_id, available_producers):
		return "heavy_mech"
	if enemy_air >= 2 and can_train("aa_vehicle", oil, iron, geo, food, faction_id, available_producers):
		return "aa_vehicle"
	if enemy_veh >= 3:
		if tech_tier >= 2 and can_train("bomber_drone", oil, iron, geo, food, faction_id, available_producers):
			return "bomber_drone"
		if can_train("rocketbot", oil, iron, geo, food, faction_id, available_producers):
			return "rocketbot"
	if enemy_bld >= 2 and can_train("artillery", oil, iron, geo, food, faction_id, available_producers):
		return "artillery"
	if tech_tier >= 2 and can_train("mbt", oil, iron, geo, food, faction_id, available_producers):
		return "mbt"
	if enemy_inf >= 3 and can_train("light_tank", oil, iron, geo, food, faction_id, available_producers):
		return "light_tank"
	if can_train("stealthbot", oil, iron, geo, food, faction_id, available_producers):
		return "stealthbot"
	if can_train("heavybot", oil, iron, geo, food, faction_id, available_producers):
		return "heavybot"
	if can_train("riflebot", oil, iron, geo, food, faction_id, available_producers):
		return "riflebot"
	# Fallback if only specialized producers exist (e.g. airfield-only or docks-only).
	if can_train("light_tank", oil, iron, geo, food, faction_id, available_producers):
		return "light_tank"
	if can_train("scout_drone", oil, iron, geo, food, faction_id, available_producers):
		return "scout_drone"
	if can_train("patrol_boat", oil, iron, geo, food, faction_id, available_producers):
		return "patrol_boat"
	# Nothing affordable/producible right now: report honestly instead of
	# naming riflebot, which the host pipeline would reject anyway.
	return ""

static func select_next_building(
	building_counts: Dictionary, pop_used: int, pop_cap: int, faction_id: int = -1,
	power_balance: float = 999.0, enemy_counts: Dictionary = {}, has_water: bool = true,
	tech_tier: int = 1
) -> String:
	if pop_used + 2 >= pop_cap:
		return "farm"

	var barracks := int(building_counts.get("barracks", 0))
	var factory := int(building_counts.get("factory", 0))
	var airfield := int(building_counts.get("airfield", 0))
	var shipyard := int(building_counts.get("shipyard", 0))
	var docks := int(building_counts.get("docks", 0))
	var extractors := int(building_counts.get("extractor", 0))
	var lab := int(building_counts.get("research_lab", 0))
	var radar := int(building_counts.get("radar", 0))
	var turrets := int(building_counts.get("turret", 0))
	var missile_towers := int(building_counts.get("missile_tower", 0))
	var power_plants := int(building_counts.get("power_plant", 0))
	var has_basic_prod := (barracks + factory + airfield + shipyard + docks) >= 1

	# Prevent and recover from power brownouts once opening production is online.
	if power_balance < 0.0:
		return "power_plant"
	if has_basic_prod and power_balance <= 5.0 and power_plants < 6:
		return "power_plant"

	# Reactive counter-buildings against observed enemy threats.
	if has_basic_prod:
		if int(enemy_counts.get("stealth", 0)) > 0 and radar < 1:
			return "radar"
		if int(enemy_counts.get("air", 0)) >= 2 and turrets + missile_towers < 2:
			return "turret"

	# Tier-3 apex chain: once a tier-2 mech factory (canonical or the legacy
	# "factory" alias) exists and tech tier allows, apex production needs
	# mech_factory_3 first. Building it legally requires an
	# adv_engineerbot, which choose_production_unit trains as soon as a
	# tier-2 factory exists; until then the game-side builder check
	# rejects placement and the AI retries next tick.
	var mf2_count := int(building_counts.get("mech_factory_2", 0)) + factory
	if tech_tier >= 2 and mf2_count >= 1:
		if int(building_counts.get("mech_factory_3", 0)) < 1:
			return "mech_factory_3"
		if faction_id in [Faction.Id.THALASSA, Faction.Id.PELAGIC] and has_water \
				and int(building_counts.get("advanced_shipyard", 0)) < 1:
			return "advanced_shipyard"
		if faction_id in [Faction.Id.AERODYNE, Faction.Id.VESPER] \
				and int(building_counts.get("aeries_2", 0)) < 1:
			return "aeries_2"

	# Faction-aware build orders (NPCs 4-7 and corporations 0-3).
	match faction_id:
		Faction.Id.VESPER:
			if airfield < 1:
				return "airfield"
			if extractors < 2:
				return "extractor"
			if barracks < 1:
				return "barracks"
			if extractors < 4:
				return "extractor"
			if lab < 1:
				return "research_lab"
			if radar < 1:
				return "radar"
			if turrets < 2:
				return "turret"
			return "extractor"
		Faction.Id.THALASSA:
			if has_water and shipyard < 1:
				return "shipyard"
			if barracks < 1:
				return "barracks"
			if extractors < 2:
				return "extractor"
			if has_water and docks < 1:
				return "docks"
			if factory < 1:
				return "factory"
			if extractors < 4:
				return "extractor"
			if lab < 1:
				return "research_lab"
			if radar < 1:
				return "radar"
			if turrets < 2:
				return "turret"
			return "extractor"
		Faction.Id.GRAVEBOUND:
			if barracks < 1:
				return "barracks"
			if extractors < 2:
				return "extractor"
			if radar < 1:
				return "radar"  # Offsets Gravebound's -15% sight penalty.
			if factory < 1:
				return "factory"
			if extractors < 4:
				return "extractor"
			if lab < 1:
				return "research_lab"
			if airfield < 1:
				return "airfield"
			if turrets < 2:
				return "turret"
			return "extractor"
		Faction.Id.LUMEN:
			if barracks < 1:
				return "barracks"
			if extractors < 2:
				return "extractor"
			if lab < 1:
				return "research_lab"
			if factory < 1:
				return "factory"
			if airfield < 1:
				return "airfield"
			if radar < 1:
				return "radar"
			if extractors < 4:
				return "extractor"
			if turrets < 2:
				return "turret"
			return "extractor"
		Faction.Id.AERODYNE:
			if barracks < 1:
				return "barracks"
			if extractors < 2:
				return "extractor"
			if airfield < 1:
				return "airfield"
			if lab < 1:
				return "research_lab"
			if factory < 1:
				return "factory"
			if extractors < 4:
				return "extractor"
			if radar < 1:
				return "radar"
			if turrets < 2:
				return "turret"
			return "extractor"
		Faction.Id.FERROCORE:
			if barracks < 1:
				return "barracks"
			if extractors < 2:
				return "extractor"
			if factory < 1:
				return "factory"
			if lab < 1:
				return "research_lab"
			if turrets < 2:
				return "turret"
			if extractors < 4:
				return "extractor"
			if airfield < 1:
				return "airfield"
			if radar < 1:
				return "radar"
			return "extractor"
		Faction.Id.PELAGIC:
			if barracks < 1:
				return "barracks"
			if extractors < 2:
				return "extractor"
			if has_water and shipyard < 1:
				return "shipyard"
			if factory < 1:
				return "factory"
			if has_water and docks < 1:
				return "docks"
			if extractors < 4:
				return "extractor"
			if lab < 1:
				return "research_lab"
			if airfield < 1:
				return "airfield"
			if turrets < 2:
				return "turret"
			return "extractor"
		Faction.Id.VANGUARD:
			if barracks < 1:
				return "barracks"
			if extractors < 2:
				return "extractor"
			if lab < 1:
				return "research_lab"
			if factory < 1:
				return "factory"
			if extractors < 4:
				return "extractor"
			if radar < 1:
				return "radar"
			if airfield < 1:
				return "airfield"
			if turrets < 2:
				return "turret"
			return "extractor"

	# Matches open with an HQ only: the first expansion restores basic
	# unit production before the AI invests in economy buildings.
	if barracks < 1:
		return "barracks"
	if extractors < 2:
		return "extractor"
	if factory < 1:
		return "factory"
	if extractors < 4:
		return "extractor"
	if airfield < 1:
		return "airfield"
	if lab < 1:
		return "research_lab"
	if tech_tier >= 2 and radar < 1:
		return "radar"
	if turrets < 2:
		return "turret"
	return "extractor"

## Select the next research node according to faction doctrine and enemy threats.
static func choose_tech_node(available_nodes: Array, faction_id: int = -1, enemy_counts: Dictionary = {}) -> String:
	if available_nodes.is_empty():
		return ""
	# If enemy fields heavy armor/air, prioritize firepower or armor early.
	if int(enemy_counts.get("vehicle", 0)) >= 3 and available_nodes.has("railgun_cal"):
		return "railgun_cal"
	var priority: Array = AiDoctrine.doctrine(faction_id).get("tech_priority", [])
	for nid in priority:
		if available_nodes.has(nid):
			return str(nid)
	return str(available_nodes[0])

## Opening grace period (seconds) before the AI may leave its rally point.
## Starting squads must not be thrown across the map on the first AI tick.
