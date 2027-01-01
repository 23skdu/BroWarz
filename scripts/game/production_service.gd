# scripts/game/production_service.gd
class_name ProductionService
extends RefCounted

## Unit/building production extracted from game.gd: training with
## producer/population gates, timed construction placement, builder
## eligibility, and research. Statics take the owning game scene
## (duck-typed) for live state.

const TILE_SIZE: float = 16.0



static func train_unit_for_team(game, team: int, uid: String) -> bool:
	var s := GameManager.registry.get_unit(uid)
	if s == null:
		return false
	var fac_id := GameManager.faction_for_team(team)
	if s.ai_only:
		if not GameManager.is_ai_team(team) or fac_id != s.native_faction:
			if team == GameManager.local_team and is_instance_valid(game.status_label):
				game.status_label.text = "%s is exclusive to %s (AI only)" % [
					s.display_name, Faction.name_of(s.native_faction),
				]
			return false
	# Production tiers are enforced before spending: no free fallback spawn at
	# fixed coordinates when the required factory is missing.
	var valid_producers := UnitRegistry.producer_ids_for_unit(uid, s.unit_class)
	var producer: Node2D = null
	var best_q_len := 999999
	for b in game.get_tree().get_nodes_in_group("buildings"):
		if is_instance_valid(b) and not b.is_exploding and b.team == team and b.stats != null and game._is_constructed(b):
			if String(b.stats.id) in valid_producers and b.has_method("enqueue_unit"):
				var q_len: int = b.production_queue.size() if "production_queue" in b else 0
				if q_len < best_q_len:
					best_q_len = q_len
					producer = b
	if producer == null:
		if team == GameManager.local_team and is_instance_valid(game.status_label):
			game.status_label.text = "%s requires: %s" % [uid, ", ".join(PackedStringArray(valid_producers))]
		return false
	# Population cap is enforced, not just displayed: alive units plus
	# queued production must fit under the team's cap (farms raise it).
	var cap := int(ResourceManager.caps.get(team, 20))
	if team_population(game, team) + int(s.pop_cost) > cap:
		if team == GameManager.local_team and is_instance_valid(game.status_label):
			game.status_label.text = "Population cap reached (%d/%d) — build Hydroponic Farms for +8 each" % [team_population(game, team), cap]
		return false
	var wallet := ResourceManager.get_wallet(team)
	var cost: Dictionary = game._wallet_cost(Faction.effective_unit_cost(fac_id, s))
	if not Economy.spend(wallet, cost):
		return false
	producer.enqueue_unit(uid, s.build_time, cost)
	return true

## Population slots in use: every live unit plus everything still queued.

static func team_population(game, team: int) -> int:
	var total := 0
	for u in game._get_team_units(team):
		if is_instance_valid(u) and u.stats != null and not u.is_exploding:
			total += int(u.stats.pop_cost)
	for b in game.get_tree().get_nodes_in_group("buildings"):
		if is_instance_valid(b) and not b.is_exploding and int(b.team) == team and "production_queue" in b:
			for item in b.production_queue:
				var qs := GameManager.registry.get_unit(String(item.get("id", "")))
				if qs != null:
					total += int(qs.pop_cost)
	return total

static func team_has_builder_for(game, team: int, bid: String) -> bool:
	if not UnitRegistry.requires_advanced_builder(bid):
		return true
	for u in game._get_team_units(team):
		if u.stats and UnitRegistry.can_unit_construct(u.stats.id, bid):
			return true
	return false

static func team_has_worker_near(game, team: int, pos: Vector2) -> bool:
	for u in game._get_team_units(team):
		if u.stats and UnitRegistry.is_worker_unit(u.stats.id) and u.global_position.distance_to(pos) <= 96.0:
			return true
	return false

static func build_structure_for_team(game, team: int, bid: String, world_pos: Vector2 = Vector2.INF) -> bool:
	var bs := GameManager.registry.get_building(bid)
	if bs == null:
		return false
	if bid in ["mech_factory_3", "advanced_shipyard", "aeries_2"] and not game.team_has_tech(team, "super_heavy"):
		if team == 0 and is_instance_valid(game.status_label):
			game.status_label.text = "Research Super-Heavy Chassis before building %s" % bid
		return false
	if not team_has_builder_for(game, team, bid):
		return false
	var target_pos := world_pos
	var reserve_origin := Vector2i(-1, -1)
	if target_pos == Vector2.INF:
		var origin: Vector2i = game._find_free_build_tile(team, bid, bs.footprint, game._building_anchor(team))
		if origin.x < 0 or origin.y < 0:
			return false
		reserve_origin = origin
		target_pos = Vector2(
			float(origin.x) + float(bs.footprint.x) * 0.5,
			float(origin.y) + float(bs.footprint.y) * 0.5
		) * TILE_SIZE
	elif game.map_data != null:
		if Fortification.is_fortification(bid) and not team_has_worker_near(game, team, target_pos):
			if team == 0 and is_instance_valid(game.status_label):
				game.status_label.text = "Move a sapper near the site to build %s" % bid
			return false
		var origin: Vector2i = game._building_origin(target_pos, bs.footprint)
		if not Placement.can_place_building(game.map_data, bid, bs.footprint, origin, game.occupied_tiles):
			if team == 0 and is_instance_valid(game.status_label):
				game.status_label.text = "Cannot place %s here (blocked or invalid terrain)" % bid
			return false
		reserve_origin = origin
	var wallet := ResourceManager.get_wallet(team)
	var cost: Dictionary = game._wallet_cost(bs.cost_dict())
	if not Economy.spend(wallet, cost):
		return false
	# Reserve tiles only after the cost is paid; a rejected order leaves no
	# invisible occupancy behind for later placement checks.
	if reserve_origin.x >= 0 and reserve_origin.y >= 0:
		Placement.occupy(game.occupied_tiles, bs.footprint, reserve_origin)
	# Placed buildings construct over build_time seconds (elapsed-driven);
	# bonuses/fort blocks land in on_building_constructed. Tiles are
	# already reserved above so the site stays blocked meanwhile.
	game._spawn_building_by_id(bid, target_pos, team, true)
	if team == GameManager.local_team and is_instance_valid(game.status_label):
		game.status_label.text = "Constructing %s (%.1fs)..." % [bs.display_name, float(bs.build_time)]
	return true

static func team_has_research_lab(game, team: int) -> bool:
	for b in game.get_tree().get_nodes_in_group("buildings"):
		if is_instance_valid(b) and not b.is_exploding and b.team == team and b.stats and b.stats.id == "research_lab":
			if game._is_constructed(b):
				return true
	return false

static func research_node(game, team: int, node_id: String) -> bool:
	var local_feedback := team == GameManager.local_team
	var info: Dictionary = Tech.node_info(node_id)
	if info.is_empty():
		if local_feedback and is_instance_valid(game.status_label):
			game.status_label.text = "Unknown research node: %s" % node_id
		return false
	if not team_has_research_lab(game, team):
		if local_feedback and is_instance_valid(game.status_label):
			game.status_label.text = "Build a Research Lab before researching %s" % String(info.get("name", node_id))
		return false
	var unlocked: Array = game.team_unlocked_tech.get(team, [])
	if unlocked.has(node_id):
		return false
	if not Tech.can_research(unlocked, info.get("requires", [])):
		if local_feedback and is_instance_valid(game.status_label):
			game.status_label.text = "Prerequisites missing for %s" % String(info.get("name", node_id))
		return false
	var cost: Dictionary = info.get("cost", {})
	var wallet := ResourceManager.get_wallet(team)
	if not Tech.research_cost_affordable(wallet, cost):
		if local_feedback and is_instance_valid(game.status_label):
			game.status_label.text = "Not enough resources for %s" % String(info.get("name", node_id))
		return false
	Economy.spend(wallet, cost)
	Tech.unlock(unlocked, node_id)
	game.team_unlocked_tech[team] = unlocked
	if team == 0:
		game.player_tech_tier = mini(4, game.player_tech_tier + 1)
	elif team == 1:
		game.ai_tech_tier = mini(4, game.ai_tech_tier + 1)
	# Reactive armor also tops up existing units so the bonus is immediate.
	if node_id == "reactive_armor":
		for u in game._get_team_units(team):
			if u.stats:
				u.hp = mini(u.effective_max_hp(), u.hp + maxi(1, int(float(u.stats.hp) * 0.15)))
	if local_feedback:
		AudioManager.play_bark("tech_complete", GameManager.faction_for_team(team), String(info.get("name", node_id)))
		if is_instance_valid(game.status_label):
			game.status_label.text = "Researched %s!" % String(info.get("name", node_id))
	else:
		AudioManager.play_sfx("tech_up")
	return true

static func player_upgrade_tech(game) -> void:
	var unlocked: Array = game.team_unlocked_tech.get(GameManager.local_team, [])
	var avail := Tech.available_nodes(unlocked)
	if avail.is_empty():
		if is_instance_valid(game.status_label):
			game.status_label.text = "Research tree complete"
		return
	game.submit_player_command({"type": "tech", "id": str(avail[0])})
