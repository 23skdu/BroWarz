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


## Section 9 squad maneuvers (naval/AA/standoff/raider/vanguard) over a
## plain context dictionary built by _run_ai_turn_for_team.
static func run_squad_maneuvers(game, ctx: Dictionary) -> void:
	var ai_team: int = int(ctx["ai_team"])
	var difficulty: int = int(ctx["difficulty"])
	var state: Dictionary = ctx["state"]
	var tactical: String = str(ctx["tactical"])
	var healthy_naval: Array = ctx["healthy_naval"]
	var healthy_aa: Array = ctx["healthy_aa"]
	var healthy_standoff: Array = ctx["healthy_standoff"]
	var healthy_raiders: Array = ctx["healthy_raiders"]
	var healthy_vanguard: Array = ctx["healthy_vanguard"]
	var target_entries: Array = ctx["target_entries"]
	var rally_inf: Vector2 = ctx["rally_inf"]
	var rally_veh: Vector2 = ctx["rally_veh"]
	var rally_naval: Vector2 = ctx["rally_naval"]
	var primary_target_pos: Vector2 = ctx["primary_target_pos"]
	var known_enemy_pos: Vector2 = ctx["known_enemy_pos"]
	var enemy_hint_pos: Vector2 = ctx["enemy_hint_pos"]
	var closest_intruder = ctx.get("closest_intruder", null)
	var force_order: bool = bool(ctx["force_order"])
	var ai_base_pos: Vector2 = ctx["ai_base_pos"]
	var world_size: Vector2 = ctx["world_size"]
	var enemy_comp: Dictionary = ctx["enemy_comp"]
	var own_comp: Dictionary = ctx["own_comp"]
	# 9a. Naval task force & corvette sonar buoys.
	if not healthy_naval.is_empty():
		var naval_center := group_centroid(healthy_naval, ai_base_pos)
		var naval_goal := rally_naval
		var naval_am := true
		if tactical == "defend" and closest_intruder != null:
			naval_goal = closest_intruder.global_position
		elif tactical in ["attack", "harass"]:
			var best_naval := AI.choose_best_target({
				"id": "corvette", "role": "naval",
				"damage_type": Damage.DamageType.EXPLOSIVE, "range_px": 320.0, "pos": naval_center,
			}, target_entries)
			if not best_naval.is_empty():
				naval_goal = Vector2(best_naval["pos"])
			elif known_enemy_pos != Vector2.INF:
				naval_goal = known_enemy_pos
		else:
			naval_am = false
		var naval_ids := collect_ready_ids(game, healthy_naval, state, difficulty, force_order)
		issue_ai_move(game, ai_team, naval_ids, naval_goal, naval_am)
		if difficulty >= AI.Difficulty.NORMAL:
			for ship in healthy_naval:
				if ship.stats != null and UnitRegistry.can_deploy_sonar_buoy(String(ship.stats.id)):
					var buoy_pos := AI.should_deploy_sonar(
						ship.global_position, enemy_hint_pos, game.sonar_buoys, ai_team, enemy_comp
					)
					if buoy_pos != Vector2.INF:
						game._issue_ai_command(ai_team, {
							"type": "sonar_buoy", "unit_ids": [int(ship.net_id)],
							"target_x": clampf(buoy_pos.x, 0.0, NetSecurity.MAX_COORD),
							"target_y": clampf(buoy_pos.y, 0.0, NetSecurity.MAX_COORD),
						})
						break

	# 9b. Anti-air detachment prioritizes enemy air wings, otherwise escorts vanguard.
	if not healthy_aa.is_empty():
		var aa_center := group_centroid(healthy_aa, ai_base_pos)
		var aa_goal := rally_veh
		var aa_am := true
		var best_aa := AI.choose_best_target({
			"id": "aa_vehicle", "role": "anti_air",
			"damage_type": Damage.DamageType.KINETIC, "range_px": 300.0, "pos": aa_center,
		}, target_entries)
		if not best_aa.is_empty() and (int(best_aa.get("unit_class", 0)) == 3 or tactical in ["defend", "attack", "harass"]):
			aa_goal = Vector2(best_aa["pos"])
		elif tactical == "defend" and closest_intruder != null:
			aa_goal = closest_intruder.global_position
		elif tactical == "attack":
			aa_goal = primary_target_pos
		else:
			aa_am = false
		var aa_ids := collect_ready_ids(game, healthy_aa, state, difficulty, force_order)
		issue_ai_move(game, ai_team, aa_ids, aa_goal, aa_am)

	# 9c. Long-range standoff support (artillery, siege mechs, snipers) keeps range & kites.
	if not healthy_standoff.is_empty():
		var st_center := group_centroid(healthy_standoff, ai_base_pos)
		var st_goal := rally_inf
		var st_am := true
		var best_st := AI.choose_best_target({
			"id": "artillery", "role": "standoff",
			"damage_type": Damage.DamageType.EXPLOSIVE, "range_px": 400.0, "pos": st_center,
		}, target_entries)
		if tactical == "defend" and closest_intruder != null:
			st_goal = AI.standoff_position(st_center, closest_intruder.global_position, 360.0, world_size)
		elif tactical in ["attack", "harass"] and not best_st.is_empty():
			var st_target_pos := Vector2(best_st["pos"])
			var avg_rng := 380.0
			if difficulty >= AI.Difficulty.NORMAL:
				st_goal = AI.standoff_position(st_center, st_target_pos, avg_rng, world_size)
				# Kite backward without stopping to fire if enemies closed inside half range.
				st_am = st_center.distance_to(st_target_pos) >= avg_rng * 0.55
			else:
				st_goal = st_target_pos
		elif tactical == "attack":
			st_goal = primary_target_pos
		else:
			st_am = false
		var st_ids := collect_ready_ids(game, healthy_standoff, state, difficulty, force_order)
		issue_ai_move(game, ai_team, st_ids, st_goal, st_am)

	# 9d. Fast raiders / stealth infiltrators / strike bombers execute flanking economy raids.
	if not healthy_raiders.is_empty():
		var r_center := group_centroid(healthy_raiders, ai_base_pos)
		var r_goal := rally_inf
		var r_am := true
		match tactical:
			"defend":
				r_goal = closest_intruder.global_position if closest_intruder != null else ai_base_pos
			"attack", "harass":
				var best_raid := AI.choose_best_target({
					"id": "stealthbot", "role": "raider",
					"damage_type": Damage.DamageType.ENERGY, "range_px": 220.0, "pos": r_center,
				}, target_entries)
				var raid_target := Vector2(best_raid["pos"]) if not best_raid.is_empty() else primary_target_pos
				if difficulty >= AI.Difficulty.NORMAL and r_center.distance_to(raid_target) > 320.0:
					var flank_side := 1 if (int(game.elapsed_time / 35.0) + ai_team) % 2 == 0 else -1
					r_goal = AI.flank_waypoint(r_center, raid_target, world_size, flank_side, 240.0)
				else:
					r_goal = raid_target
			_:
				r_am = false
		var r_ids := collect_ready_ids(game, healthy_raiders, state, difficulty, force_order)
		issue_ai_move(game, ai_team, r_ids, r_goal, r_am)

	# 9e. Main vanguard pushes prioritized primary target or holds cover-rich rally.
	if not healthy_vanguard.is_empty():
		var v_center := group_centroid(healthy_vanguard, ai_base_pos)
		var v_goal := rally_inf
		var v_am := true
		match tactical:
			"defend":
				v_goal = closest_intruder.global_position if closest_intruder != null else ai_base_pos
			"attack":
				var best_v := AI.choose_best_target({
					"id": "mbt", "role": "vanguard",
					"damage_type": Damage.DamageType.EXPLOSIVE, "range_px": 220.0, "pos": v_center,
				}, target_entries)
				v_goal = Vector2(best_v["pos"]) if not best_v.is_empty() else primary_target_pos
			"harass":
				# During harass, if raiders exist let raiders probe while vanguard pressures forward;
				# if no dedicated raiders exist, vanguard itself probes the contact point.
				if healthy_raiders.is_empty():
					v_goal = primary_target_pos
				else:
					v_goal = rally_inf.lerp(primary_target_pos, 0.45)
			"regroup":
				v_goal = rally_veh if own_comp.get("vehicle", 0) > own_comp.get("infantry", 0) else rally_inf
				v_am = false
			_:
				v_goal = rally_veh if own_comp.get("vehicle", 0) > own_comp.get("infantry", 0) else rally_inf
				v_am = false
		var v_ids := collect_ready_ids(game, healthy_vanguard, state, difficulty, force_order)
		issue_ai_move(game, ai_team, v_ids, v_goal, v_am)
