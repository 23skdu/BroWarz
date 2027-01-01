# scripts/game/ai_turn.gd
class_name AiTurn
extends RefCounted

## AI turn subsystems extracted from game.gd: per-team AI state,
## structure placement, target-entry building, ready-id collection,
## worker tactics and strategic-weapon decisions. Statics take the
## owning game scene (duck-typed) for the commands/queries they need.

const TILE_SIZE: float = 16.0


static func build_ai_structure(game, ai_team: int, bid: String, ai_base_pos: Vector2, enemy_units: Array) -> bool:
	if bid == "extractor":
		var bs := GameManager.registry.get_building("extractor")
		var dep_pos: Vector2 = game._find_unclaimed_deposit_pos(ai_team, ai_base_pos, enemy_units)
		if bs != null and dep_pos != Vector2.INF:
			var tile: Vector2i = game._find_free_build_tile(ai_team, "extractor", bs.footprint, dep_pos, 1, 6)
			if tile.x >= 0 and tile.y >= 0:
				var world_pos := Vector2(
					float(tile.x) + float(bs.footprint.x) * 0.5,
					float(tile.y) + float(bs.footprint.y) * 0.5
				) * TILE_SIZE
				if game._issue_ai_command(ai_team, {
					"type": "build", "id": "extractor",
					"x": clampf(world_pos.x, 0.0, NetSecurity.MAX_COORD),
					"y": clampf(world_pos.y, 0.0, NetSecurity.MAX_COORD),
				}):
					return true
	return game._issue_ai_command(ai_team, {"type": "build", "id": bid})

static func build_target_entries(enemy_units: Array, enemy_buildings: Array) -> Array:
	var entries: Array = []
	for eu in enemy_units:
		if not is_instance_valid(eu) or eu.is_exploding or eu.stats == null:
			continue
		var max_hp: float = float(eu.effective_max_hp()) if eu.has_method("effective_max_hp") else float(eu.stats.hp)
		var threat: float = AI.unit_combat_power(max_hp, float(eu.stats.base_damage), float(eu.stats.range_px), int(eu.stats.unit_class))
		entries.append({
			"node": eu,
			"id": String(eu.stats.id),
			"pos": eu.global_position,
			"hp": float(eu.hp),
			"max_hp": max_hp,
			"armor_class": int(eu.stats.armor_class),
			"unit_class": int(eu.stats.unit_class),
			"is_building": false,
			"is_hq": false,
			"is_production": false,
			"is_economy": false,
			"is_defense": false,
			"threat": threat,
		})
	for eb in enemy_buildings:
		if not is_instance_valid(eb) or eb.is_exploding or eb.stats == null:
			continue
		var bid := String(eb.stats.id)
		var b_threat := 65.0 if bid in AI.DEFENSE_BUILDINGS else (55.0 if eb.stats.is_hq else 30.0)
		entries.append({
			"node": eb,
			"id": bid,
			"pos": eb.global_position,
			"hp": float(eb.hp),
			"max_hp": float(eb.stats.hp),
			"armor_class": Damage.ArmorClass.STRUCTURE,
			"unit_class": 0,
			"is_building": true,
			"is_hq": bool(eb.stats.is_hq),
			"is_production": UnitRegistry.is_production_building(bid),
			"is_economy": bid in AI.ECONOMY_BUILDINGS,
			"is_defense": bid in AI.DEFENSE_BUILDINGS,
			"threat": b_threat,
		})
	return entries

static func issue_ai_move(game, ai_team: int, unit_ids: Array, target: Vector2, attack_move: bool) -> bool:
	if unit_ids.is_empty():
		return false
	return game._issue_ai_command(ai_team, {
		"type": "move", "unit_ids": unit_ids,
		"target_x": clampf(target.x, 0.0, NetSecurity.MAX_COORD),
		"target_y": clampf(target.y, 0.0, NetSecurity.MAX_COORD),
		"attack_move": attack_move,
	})

static func collect_ready_ids(game, units: Array, state: Dictionary, difficulty: int, force: bool) -> Array:
	var ids: Array = []
	var order_until: Dictionary = state["order_until"]
	for u in units:
		var key := int(u.get_instance_id())
		if not force and game.elapsed_time < float(order_until.get(key, 0.0)):
			continue
		ids.append(int(u.net_id))
		order_until[key] = game.elapsed_time + AI.order_interval(difficulty)
	return ids

static func group_centroid(units: Array, fallback: Vector2) -> Vector2:
	if units.is_empty():
		return fallback
	var sum := Vector2.ZERO
	for u in units:
		sum += u.global_position
	return sum / float(units.size())

static func run_worker_tactics(game,
	ai_team: int, workers: Array, ai_base_pos: Vector2, enemy_hint_pos: Vector2,
	enemy_buildings: Array, enemy_units: Array, enemy_comp: Dictionary,
	b_counts: Dictionary, ai_fac: int, difficulty: int, state: Dictionary
) -> void:
	if workers.is_empty() or difficulty < AI.Difficulty.NORMAL:
		return
	var order_until: Dictionary = state["order_until"]
	# 1. Opportunistically capture visible damaged enemy production buildings.
	for eb in enemy_buildings:
		if not is_instance_valid(eb) or eb.is_exploding or eb.stats == null:
			continue
		if not UnitRegistry.is_production_building(String(eb.stats.id)):
			continue
		if eb.hp > int(float(eb.stats.hp) * 0.5):
			continue
		var best_w: Node2D = null
		var best_d := 560.0
		for w in workers:
			var d: float = w.global_position.distance_to(eb.global_position)
			if d < best_d:
				best_d = d
				best_w = w
		if best_w != null:
			var wkey := int(best_w.get_instance_id())
			if game.elapsed_time >= float(order_until.get(wkey, 0.0)):
				if game._issue_ai_command(ai_team, {
					"type": "capture", "unit_ids": [int(best_w.net_id)],
					"target_x": clampf(eb.global_position.x, 0.0, NetSecurity.MAX_COORD),
					"target_y": clampf(eb.global_position.y, 0.0, NetSecurity.MAX_COORD),
				}):
					order_until[wkey] = game.elapsed_time + AI.order_interval(difficulty) * 1.5
				return

	# 2. Repair damaged friendly structures near base.
	var repair_target: Node2D = null
	var lowest_ratio := 0.90
	for b in game.get_tree().get_nodes_in_group("buildings"):
		if not is_instance_valid(b) or b.is_exploding or int(b.team) != ai_team or b.stats == null:
			continue
		var ratio := float(b.hp) / maxf(1.0, float(b.stats.hp))
		if ratio < lowest_ratio:
			lowest_ratio = ratio
			repair_target = b
	if repair_target != null:
		var w_ids := collect_ready_ids(game, workers, state, difficulty, false)
		issue_ai_move(game, ai_team, w_ids, repair_target.global_position + Vector2(28, 0), false)
		return

	# 3. Construct forward perimeter fortifications (Hard, or FerroCore on Normal).
	var wants_fort := difficulty >= AI.Difficulty.HARD or ai_fac == Faction.Id.FERROCORE
	if wants_fort and game.elapsed_time >= 40.0 and enemy_units.is_empty():
		var fort_id := "missile_tower" if int(enemy_comp.get("air", 0)) >= 1 else str(AI.doctrine(ai_fac).get("fortify_pref", "missile_tower"))
		var existing_forts := int(b_counts.get("missile_tower", 0)) + int(b_counts.get("wall", 0))
		if existing_forts < 2:
			var site := AI.choose_fortification_site(game.map_data, ai_base_pos, enemy_hint_pos, game.occupied_tiles, fort_id)
			if site != Vector2.INF:
				var sapper: Node2D = workers[0]
				if sapper.global_position.distance_to(site) <= 92.0:
					game._issue_ai_command(ai_team, {
						"type": "fortify", "id": fort_id,
						"target_x": clampf(site.x, 0.0, NetSecurity.MAX_COORD),
						"target_y": clampf(site.y, 0.0, NetSecurity.MAX_COORD),
					})
				else:
					var w_ids := collect_ready_ids(game, [sapper], state, difficulty, false)
					issue_ai_move(game, ai_team, w_ids, site, false)

static func run_strategic_weapons(game,
	ai_team: int, difficulty: int, enemy_units: Array, enemy_buildings: Array, state: Dictionary
) -> void:
	if difficulty < AI.Difficulty.NORMAL or not game.team_has_tech(ai_team, "strategic_uplinks"):
		return
	if game.elapsed_time < float(state.get("next_strategic_time", 0.0)):
		return
	var strike_entries: Array = []
	for eu in enemy_units:
		if not is_instance_valid(eu) or eu.is_exploding or eu.stats == null:
			continue
		var val := AI.unit_combat_power(float(eu.hp), float(eu.stats.base_damage), float(eu.stats.range_px), int(eu.stats.unit_class))
		strike_entries.append({"pos": eu.global_position, "value": val})
	for eb in enemy_buildings:
		if not is_instance_valid(eb) or eb.is_exploding or eb.stats == null:
			continue
		var bid := String(eb.stats.id)
		var val := 500.0 if eb.stats.is_hq else (260.0 if UnitRegistry.is_production_building(bid) else (180.0 if bid in AI.DEFENSE_BUILDINGS else 140.0))
		strike_entries.append({"pos": eb.global_position, "value": val})
	if strike_entries.is_empty():
		return
	if difficulty >= AI.Difficulty.HARD and game._team_nuke_cooldown(ai_team) <= 0.0:
		var nuke_pos := AI.choose_strategic_strike_target(strike_entries, 180.0, 480.0)
		if nuke_pos != Vector2.INF:
			if game._issue_ai_command(ai_team, {
				"type": "nuke",
				"x": clampf(nuke_pos.x, 0.0, NetSecurity.MAX_COORD),
				"y": clampf(nuke_pos.y, 0.0, NetSecurity.MAX_COORD),
			}):
				state["next_strategic_time"] = game.elapsed_time + 12.0
				return
	if game._team_laser_cooldown(ai_team) <= 0.0:
		var laser_pos := AI.choose_strategic_strike_target(strike_entries, 95.0, 240.0)
		if laser_pos != Vector2.INF:
			if game._issue_ai_command(ai_team, {
				"type": "laser",
				"x": clampf(laser_pos.x, 0.0, NetSecurity.MAX_COORD),
				"y": clampf(laser_pos.y, 0.0, NetSecurity.MAX_COORD),
			}):
				state["next_strategic_time"] = game.elapsed_time + 10.0

static func ai_state(game, team: int) -> Dictionary:
	if game.ai_states.has(team):
		return game.ai_states[team]
	var state: Dictionary = {
		"tech_tier": 1,
		"tactical_state": "rally",
		"retreat_until": {},
		"next_build_time": 0.0,
		"next_train_time": 0.0,
		"next_strategic_time": 0.0,
		"order_until": {},
		"scout_order_until": 0.0,
		"last_known_enemy": {},
	}
	if team == 1:
		state["tech_tier"] = game.ai_tech_tier
		state["tactical_state"] = game.ai_tactical_state
		state["retreat_until"] = game.ai_retreat_until
		state["next_build_time"] = game.ai_next_build_time
		state["next_train_time"] = game.ai_next_train_time
		state["order_until"] = game.ai_order_until
	game.ai_states[team] = state
	return state

static func sync_legacy_ai_state(game, team: int, state: Dictionary) -> void:
	if team != 1:
		return
	game.ai_tech_tier = int(state["tech_tier"])
	game.ai_tactical_state = str(state["tactical_state"])
	game.ai_retreat_until = state["retreat_until"]
	game.ai_next_build_time = float(state["next_build_time"])
	game.ai_next_train_time = float(state["next_train_time"])
	game.ai_order_until = state["order_until"]
