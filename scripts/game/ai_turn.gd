# scripts/game/ai_turn.gd
class_name AiTurn
extends RefCounted

## AI turn subsystems extracted from game.gd: per-team AI state,
## structure placement, target-entry building, ready-id collection,
## worker tactics and strategic-weapon decisions. Statics take the
## owning game scene (duck-typed) for the commands/queries they need.

const TILE_SIZE: float = 16.0

const AiTacticsRef := preload("res://scripts/core/ai_tactics.gd")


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

static func team_available_producers(game, team: int) -> Array:
	var out: Array = []
	for b in game.get_tree().get_nodes_in_group("buildings"):
		if is_instance_valid(b) and not b.is_exploding and int(b.team) == team and b.stats != null and game._is_constructed(b):
			if b.has_method("enqueue_unit") and not out.has(String(b.stats.id)):
				out.append(String(b.stats.id))
	return out

static func map_has_water_near(game, anchor: Vector2, radius_tiles: int = 28) -> bool:
	if game.map_data == null:
		return false
	var cx := clampi(int(anchor.x / TILE_SIZE), 0, game.map_data.width - 1)
	var cy := clampi(int(anchor.y / TILE_SIZE), 0, game.map_data.height - 1)
	var min_x := maxi(0, cx - radius_tiles)
	var max_x := mini(game.map_data.width - 1, cx + radius_tiles)
	var min_y := maxi(0, cy - radius_tiles)
	var max_y := mini(game.map_data.height - 1, cy + radius_tiles)
	for ty in range(min_y, max_y + 1, 2):
		for tx in range(min_x, max_x + 1, 2):
			var t: int = game.map_data.get_terrain(tx, ty)
			if t == MapData.Terrain.SEA or t == MapData.Terrain.RIVER:
				return true
	return false

static func run_turn(game, ai_team: int) -> void:
	# One fog computation per AI turn, shared by every visibility query
	# below (previously each recomputed the team's whole LOS grid).
	game._ai_turn_serial += 1
	var state := ai_state(game, ai_team)
	var difficulty := GameManager.difficulty_for_team(ai_team)
	var spectator: bool = GameManager.is_spectator
	var ai_wallet := ResourceManager.get_wallet(ai_team)
	var b_counts: Dictionary = game._get_team_building_counts(ai_team)
	var ai_units: Array = game._get_team_units(ai_team)
	# Enemy knowledge comes strictly from this side's own fog, never spectator vision.
	var enemy_units: Array = game._visible_enemy_units(ai_team)
	var enemy_buildings: Array = game._visible_enemy_buildings(ai_team)
	var pop_cap := int(ResourceManager.caps.get(ai_team, 20))
	var ai_fac := GameManager.faction_for_team(ai_team)
	var doctrine_cfg := AI.doctrine(ai_fac)
	var world_size: Vector2 = game._map_world_size()

	var ai_hq: Node2D = game._find_team_hq(ai_team)
	var fallback_base := Vector2(1100, 900) if ai_team == 1 else Vector2(160, 160)
	var ai_base_pos: Vector2 = ai_hq.global_position if ai_hq != null else fallback_base
	var has_water := map_has_water_near(game, ai_base_pos)

	var enemy_comp: Dictionary = game._classify_units(enemy_units)
	var visible_forts := 0
	for eb in enemy_buildings:
		if is_instance_valid(eb) and eb.stats != null and (String(eb.stats.id) in AI.DEFENSE_BUILDINGS or String(eb.stats.id) == "wall"):
			visible_forts += 1
	enemy_comp["fortifications"] = visible_forts

	# 1. Power-aware, deposit-targeted, threat-reactive base expansion.
	var power_bal := float(game.get_team_power_summary(ai_team).get("balance", 0.0))
	var next_bld := AI.select_next_building(
		b_counts, ai_units.size(), pop_cap, ai_fac, power_bal, enemy_comp, has_water, int(state["tech_tier"])
	)
	if game.elapsed_time >= float(state["next_build_time"]) \
			and AI.should_expand(float(ResourceManager.rates[ai_team].get(Economy.Res.IRON, 0)), 10.0):
		var built := build_ai_structure(game, ai_team, next_bld, ai_base_pos, enemy_units)
		if not built:
			var fallback_bld := AI.select_next_building(
				b_counts, ai_units.size(), pop_cap, -1, power_bal, enemy_comp, false, int(state["tech_tier"])
			)
			if fallback_bld != next_bld:
				built = build_ai_structure(game, ai_team, fallback_bld, ai_base_pos, enemy_units)
		if built:
			state["next_build_time"] = game.elapsed_time + AI.build_interval(difficulty)

	# 2. Doctrine-guided tech progression (Easy caps at T2; Normal/Hard climb to T4).
	var unlocked: Array = game.team_unlocked_tech.get(ai_team, [])
	var available := Tech.available_nodes(unlocked)
	var max_tier := 2 if difficulty == AI.Difficulty.EASY else 4
	var tier_pace := 18.0 if difficulty == AI.Difficulty.HARD else 24.0
	if int(state["tech_tier"]) < max_tier and game.elapsed_time > tier_pace * float(state["tech_tier"]) and not available.is_empty():
		var tech_id := AI.choose_tech_node(available, ai_fac, enemy_comp)
		if not tech_id.is_empty() and game._issue_ai_command(ai_team, {"type": "tech", "id": tech_id}):
			state["tech_tier"] = mini(4, int(state["tech_tier"]) + 1)

	# 3. Producer-aware counter-production (with dual-queue macro on Hard).
	var own_comp: Dictionary = game._classify_units(ai_units)
	var producers := team_available_producers(game, ai_team)
	var chosen_uid := AI.choose_production_unit(ai_wallet, enemy_comp, int(state["tech_tier"]), ai_fac, own_comp, producers)
	if game.elapsed_time >= float(state["next_train_time"]):
		var trained: bool = game._issue_ai_command(ai_team, {"type": "train", "id": chosen_uid})
		if not trained:
			var fallback_uid := AI.choose_production_unit(ai_wallet, enemy_comp, int(state["tech_tier"]), -1, own_comp, producers)
			if fallback_uid != chosen_uid:
				trained = game._issue_ai_command(ai_team, {"type": "train", "id": fallback_uid})
		if trained:
			# Hard AI leverages parallel production across distinct factories when wealthy.
			if difficulty >= AI.Difficulty.HARD and producers.size() >= 2 \
					and int(ai_wallet.get(Economy.Res.IRON, 0)) >= 280:
				var used_prods := UnitRegistry.producer_ids_for_unit(chosen_uid, Faction.unit_class_for_id(chosen_uid))
				var alt_producers: Array = []
				for pid in producers:
					if not used_prods.has(pid):
						alt_producers.append(pid)
				if not alt_producers.is_empty():
					var second_uid := AI.choose_production_unit(
						ai_wallet, enemy_comp, int(state["tech_tier"]), ai_fac, own_comp, alt_producers
					)
					game._issue_ai_command(ai_team, {"type": "train", "id": second_uid})
			state["next_train_time"] = game.elapsed_time + AI.train_interval(difficulty)

	# 4. Base & perimeter threat scan (protects HQ and all friendly structures).
	var friendly_buildings: Array = []
	for b in game.get_tree().get_nodes_in_group("buildings"):
		if is_instance_valid(b) and not b.is_exploding and int(b.team) == ai_team:
			friendly_buildings.append(b)

	var enemy_entries: Array = []
	for eu in enemy_units:
		enemy_entries.append({"pos": eu.global_position, "base_damage": int(eu.stats.base_damage) if eu.stats else 12})
	var friendly_positions: Array = []
	for fb in friendly_buildings:
		friendly_positions.append(fb.global_position)
	var threat: Dictionary = AiTacticsRef.threat_scan(enemy_entries, friendly_positions, ai_base_pos)
	var enemy_near_base: int = int(threat["enemy_near_base"])
	var closest_intruder: Node2D = enemy_units[int(threat["closest_index"])] if int(threat["closest_index"]) >= 0 else null
	var hq_under_attack: bool = bool(threat["hq_under_attack"])

	# 5. Partition friendly units by combined-arms role (AiTactics).
	var unit_entries: Array = []
	var valid_units: Array = []
	for u in ai_units:
		if u.stats != null:
			valid_units.append(u)
			unit_entries.append({
				"id": String(u.stats.id), "unit_class": int(u.stats.unit_class),
				"range_px": float(u.stats.range_px), "stealth": bool(u.stats.stealth),
				"hp": float(u.hp), "base_damage": float(u.stats.base_damage),
				"pos": u.global_position,
			})
	var part: Dictionary = AiTacticsRef.partition_roles(unit_entries)
	var by_index := func(indices: Array) -> Array:
		var picked: Array = []
		for idx in indices:
			picked.append(valid_units[idx])
		return picked
	var workers: Array = by_index.call(part["workers"])
	var scouts: Array = by_index.call(part["scouts"])
	var combat_units: Array = by_index.call(part["combat"])
	var naval_units: Array = by_index.call(part["naval"])
	var anti_air_units: Array = by_index.call(part["anti_air"])
	var standoff_units: Array = by_index.call(part["standoff"])
	var raider_units: Array = by_index.call(part["raider"])
	var vanguard_units: Array = by_index.call(part["vanguard"])
	var repair_positions: Array = part["repair_positions"]
	var own_power: float = float(part["own_power"])

	var enemy_power_entries: Array = []
	for eu in enemy_units:
		if is_instance_valid(eu) and eu.stats != null:
			enemy_power_entries.append({
				"hp": float(eu.hp), "base_damage": float(eu.stats.base_damage),
				"range_px": float(eu.stats.range_px), "unit_class": int(eu.stats.unit_class),
			})
	var enemy_building_ids: Array = []
	for eb in enemy_buildings:
		if is_instance_valid(eb) and eb.stats != null:
			enemy_building_ids.append(String(eb.stats.id))
	var enemy_power: float = AiTacticsRef.force_power(enemy_power_entries, enemy_building_ids, AI.DEFENSE_BUILDINGS)

	# Drop stale cooldown keys for units that died since the previous tick.
	var live_keys: Dictionary = {}
	for u in ai_units:
		live_keys[int(u.get_instance_id())] = true
	AiTacticsRef.prune_dead_keys(live_keys, state["retreat_until"])
	AiTacticsRef.prune_dead_keys(live_keys, state["order_until"])

	var wave_size := AI.attack_wave_threshold(difficulty, game.elapsed_time / 60.0, spectator, ai_fac)
	if enemy_near_base == 0 and game.elapsed_time < AI.rally_grace(difficulty, spectator):
		state["tactical_state"] = "rally"
	else:
		state["tactical_state"] = AI.choose_tactical_state(
			combat_units.size(), enemy_near_base, wave_size, own_power, enemy_power, ai_fac, difficulty
		)

	# Maintain fog-compliant last-known enemy contact memory (45 s TTL).
	var squad_pos := group_centroid(combat_units, ai_base_pos)
	var target: Node2D = game._find_nearest_visible_enemy(ai_team, squad_pos, 1100.0)
	var memory: Dictionary = state["last_known_enemy"]
	if target != null:
		memory["x"] = target.global_position.x
		memory["y"] = target.global_position.y
		memory["expires_at"] = game.elapsed_time + 45.0
	elif not memory.is_empty() and game.elapsed_time >= float(memory.get("expires_at", 0.0)):
		memory.clear()

	var known_enemy_pos := Vector2.INF
	if target != null:
		known_enemy_pos = target.global_position
	elif not memory.is_empty():
		known_enemy_pos = Vector2(float(memory["x"]), float(memory["y"]))
	var default_far := Vector2(
		world_size.x * (0.8 if ai_base_pos.x < world_size.x * 0.5 else 0.2),
		world_size.y * (0.8 if ai_base_pos.y < world_size.y * 0.5 else 0.2),
	)
	var enemy_hint_pos := known_enemy_pos if known_enemy_pos != Vector2.INF else default_far

	# 6. Multi-sector scouting (with damaged-scout preservation).
	if not scouts.is_empty() and game.elapsed_time >= float(state["scout_order_until"]):
		var deposit_positions: Array = []
		for rd in game.resource_deposits:
			var dep: ResourceDeposit = rd.get("deposit", null)
			if dep != null and not dep.is_depleted():
				deposit_positions.append(Vector2(rd.get("pos", Vector2.ZERO)))
		var waypoints := AI.scout_waypoints(ai_base_pos, world_size, deposit_positions, known_enemy_pos)
		var active_scouts: Array = []
		var hurt_scouts: Array = []
		for scout in scouts:
			var smax := float(scout.effective_max_hp()) if scout.has_method("effective_max_hp") else float(scout.stats.hp)
			if float(scout.hp) / maxf(1.0, smax) < 0.40:
				hurt_scouts.append(int(scout.net_id))
			else:
				active_scouts.append(int(scout.net_id))
		var sent := false
		if not active_scouts.is_empty():
			var wp_idx := int(game.elapsed_time / 20.0) % waypoints.size()
			sent = issue_ai_move(game, ai_team, active_scouts, waypoints[wp_idx], false)
		if not hurt_scouts.is_empty():
			var retreat_pt := AI.choose_retreat_point(
				ai_base_pos, ai_base_pos, 3, repair_positions, GameManager.active_clouds, world_size
			)
			sent = issue_ai_move(game, ai_team, hurt_scouts, retreat_pt, false) or sent
		if sent:
			state["scout_order_until"] = game.elapsed_time + AI.order_interval(difficulty) * 2.0

	# 7. Worker tactics: capture damaged enemy factories, repair allies, fortify perimeter.
	run_worker_tactics(game,
		ai_team, workers, ai_base_pos, enemy_hint_pos, enemy_buildings, enemy_units,
		enemy_comp, b_counts, ai_fac, difficulty, state
	)

	# 8. Separate wounded units for independent retreat (never overwrites healthy squads!).
	var retreat_ratio := float(doctrine_cfg.get("retreat_hp", 0.28)) if difficulty >= AI.Difficulty.NORMAL else 0.25
	var retreat_until: Dictionary = state["retreat_until"]
	var healthy_vanguard: Array = []
	var healthy_raiders: Array = []
	var healthy_standoff: Array = []
	var healthy_aa: Array = []
	var healthy_naval: Array = []
	var retreat_ground_ids: Array = []
	var retreat_air_ids: Array = []
	var retreat_air_anchor := ai_base_pos
	var retreat_ground_anchor := ai_base_pos

	for role_pair in [
		[vanguard_units, healthy_vanguard],
		[raider_units, healthy_raiders],
		[standoff_units, healthy_standoff],
		[anti_air_units, healthy_aa],
		[naval_units, healthy_naval],
	]:
		var src: Array = role_pair[0]
		var dst: Array = role_pair[1]
		for u in src:
			var max_hp := float(u.effective_max_hp()) if u.has_method("effective_max_hp") else float(u.stats.hp)
			var hp_ratio := float(u.hp) / maxf(1.0, max_hp)
			var rkey := int(u.get_instance_id())
			var allow_retreat := not hq_under_attack
			if allow_retreat and AI.retreat_threshold(hp_ratio, retreat_ratio):
				if game.elapsed_time >= float(retreat_until.get(rkey, 0.0)):
					retreat_until[rkey] = game.elapsed_time + 8.0
					if int(u.stats.unit_class) == 3:
						retreat_air_ids.append(int(u.net_id))
						retreat_air_anchor = u.global_position
					else:
						retreat_ground_ids.append(int(u.net_id))
						retreat_ground_anchor = u.global_position
				continue
			retreat_until.erase(rkey)
			dst.append(u)

	if not retreat_ground_ids.is_empty():
		var g_retreat := AI.choose_retreat_point(
			retreat_ground_anchor, ai_base_pos, 0, repair_positions, [], world_size
		)
		issue_ai_move(game, ai_team, retreat_ground_ids, g_retreat, false)
	if not retreat_air_ids.is_empty():
		var clouds_for_retreat: Array = GameManager.active_clouds if (difficulty >= AI.Difficulty.NORMAL or bool(doctrine_cfg.get("prefer_clouds", false))) else []
		var a_retreat := AI.choose_retreat_point(
			retreat_air_anchor, ai_base_pos, 3, repair_positions, clouds_for_retreat, world_size
		)
		issue_ai_move(game, ai_team, retreat_air_ids, a_retreat, false)

	# 9. Role-coordinated squad maneuvers (terrain rally, flanking, standoff, AA, naval).
	var tactical := str(state["tactical_state"])
	var target_entries := build_target_entries(enemy_units, enemy_buildings)
	var rally_inf := AI.choose_tactical_rally(game.map_data, ai_base_pos, enemy_hint_pos, 0, world_size)
	var rally_veh := AI.choose_tactical_rally(game.map_data, ai_base_pos, enemy_hint_pos, 1, world_size)
	var rally_naval := AI.choose_tactical_rally(game.map_data, ai_base_pos, enemy_hint_pos, 2, world_size)
	var primary_target_pos := known_enemy_pos if known_enemy_pos != Vector2.INF else rally_inf
	var force_order := tactical == "defend"

	var squad_ctx := {
		"ai_team": ai_team, "difficulty": difficulty, "state": state,
		"tactical": tactical, "healthy_naval": healthy_naval,
		"healthy_aa": healthy_aa, "healthy_standoff": healthy_standoff,
		"healthy_raiders": healthy_raiders, "healthy_vanguard": healthy_vanguard,
		"target_entries": target_entries, "rally_inf": rally_inf,
		"rally_veh": rally_veh, "rally_naval": rally_naval,
		"primary_target_pos": primary_target_pos, "known_enemy_pos": known_enemy_pos,
		"enemy_hint_pos": enemy_hint_pos, "closest_intruder": closest_intruder,
		"force_order": force_order, "ai_base_pos": ai_base_pos,
		"world_size": world_size, "enemy_comp": enemy_comp, "own_comp": own_comp,
	}
	run_squad_maneuvers(game, squad_ctx)

	# 10. Late-game fog-compliant Orbital Laser / Nuclear strikes on high-value clusters.
	run_strategic_weapons(game, ai_team, difficulty, enemy_units, enemy_buildings, state)
	sync_legacy_ai_state(game, ai_team, state)

## AI decisions always leave the host through the normal command pipeline so
## co-op peers receive the same builds, research and orders.
