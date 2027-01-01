# scripts/core/ai_tactics.gd
class_name AiTactics
extends RefCounted

## Pure per-turn tactical computations extracted from game.gd's
## _run_ai_turn_for_team: threat scanning around the base, combined-
## arms role partitioning, force-power totals, and stale cooldown-key
## pruning. Inputs are plain dictionaries built by the game scene from
## live nodes, so every function here is unit-testable without a scene.

## Enemy entries: [{pos:Vector2, base_damage:int}]. Friendly: [Vector2].
## Returns {enemy_near_base:int, closest_index:int (-1 none), hq_under_attack:bool}.
static func threat_scan(enemy_entries: Array, friendly_positions: Array, base_pos: Vector2) -> Dictionary:
	var enemy_near_base := 0
	var closest_index := -1
	var best_score := -INF
	var hq_under_attack := false
	for idx in range(enemy_entries.size()):
		var entry: Dictionary = enemy_entries[idx]
		var epos: Vector2 = entry.get("pos", Vector2.ZERO)
		var d_hq: float = epos.distance_to(base_pos)
		var threatens := d_hq <= 340.0
		if d_hq <= 240.0:
			hq_under_attack = true
		if not threatens:
			for fpos_v in friendly_positions:
				var fpos: Vector2 = fpos_v
				if epos.distance_to(fpos) <= 240.0:
					threatens = true
					break
		if threatens:
			enemy_near_base += 1
			var threat_val: float = float(entry.get("base_damage", 12)) * 4.0 - d_hq * 0.25
			if threat_val > best_score:
				best_score = threat_val
				closest_index = idx
	return {
		"enemy_near_base": enemy_near_base,
		"closest_index": closest_index,
		"hq_under_attack": hq_under_attack,
	}

## Unit entries: [{id, unit_class, range_px, stealth, hp, base_damage, pos}].
## Returns role buckets of entry INDICES plus repair positions and the
## combat power of combat-role units.
static func partition_roles(unit_entries: Array) -> Dictionary:
	var workers: Array = []
	var scouts: Array = []
	var combat: Array = []
	var naval: Array = []
	var anti_air: Array = []
	var standoff: Array = []
	var raider: Array = []
	var vanguard: Array = []
	var repair_positions: Array = []
	var own_power := 0.0
	for idx in range(unit_entries.size()):
		var e: Dictionary = unit_entries[idx]
		var role := AI.unit_role(
			String(e.get("id", "")), int(e.get("unit_class", 0)),
			float(e.get("range_px", 0.0)), bool(e.get("stealth", false)))
		match role:
			"worker":
				workers.append(idx)
				repair_positions.append(e.get("pos", Vector2.ZERO))
			"scout":
				scouts.append(idx)
			_:
				combat.append(idx)
				own_power += AI.unit_combat_power(
					float(e.get("hp", 0)), float(e.get("base_damage", 0)),
					float(e.get("range_px", 0.0)), int(e.get("unit_class", 0)))
				match role:
					"naval": naval.append(idx)
					"anti_air": anti_air.append(idx)
					"standoff": standoff.append(idx)
					"raider": raider.append(idx)
					_: vanguard.append(idx)
	return {
		"workers": workers, "scouts": scouts, "combat": combat,
		"naval": naval, "anti_air": anti_air, "standoff": standoff,
		"raider": raider, "vanguard": vanguard,
		"repair_positions": repair_positions, "own_power": own_power,
	}

## Total combat power of enemy unit entries plus a flat value per
## defense building id present (mirrors the in-game valuation).
static func force_power(unit_entries: Array, building_ids: Array, defense_ids: Array) -> float:
	var total := 0.0
	for e_v in unit_entries:
		var e: Dictionary = e_v
		total += AI.unit_combat_power(
			float(e.get("hp", 0)), float(e.get("base_damage", 0)),
			float(e.get("range_px", 0.0)), int(e.get("unit_class", 0)))
	for bid_v in building_ids:
		if defense_ids.has(String(bid_v)):
			total += 140.0
	return total

## Erase keys from `target` that are not live (dead units' cooldowns).
static func prune_dead_keys(live_keys: Dictionary, target: Dictionary) -> void:
	for key in target.keys():
		if not live_keys.has(key):
			target.erase(key)
