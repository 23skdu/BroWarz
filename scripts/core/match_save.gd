# scripts/core/match_save.gd
class_name MatchSave
extends RefCounted

## Quicksave record builders/restorers extracted from game.gd. These
## operate on duck-typed live units/buildings/fogs (scene objects) and
## plain dictionaries, so the format stays identical while game.gd
## keeps the file IO + scene orchestration. Optional order fields are
## backward-compatible: legacy saves without them load as before.

static func unit_record(u) -> Dictionary:
	var rec := {
		"id": u.stats.id, "team": u.team, "x": u.global_position.x,
		"y": u.global_position.y, "hp": u.hp, "faction": u.faction,
		"net_id": u.net_id,
	}
	if u.has_target:
		var goal: Vector2 = u.hex_path[u.hex_path.size() - 1] if u.hex_path.size() > 0 else u.target_pos
		rec["has_move"] = true
		rec["move_x"] = goal.x
		rec["move_y"] = goal.y
		rec["attack_move"] = bool(u.attack_move)
	if bool(u.hold_position):
		rec["hold"] = true
	if bool(u.patrol_active) and u.patrol_points.size() >= 2:
		var pts: Array = []
		for p in u.patrol_points:
			pts.append([p.x, p.y])
		rec["patrol"] = pts
		rec["patrol_index"] = int(u.patrol_index)
	if bool(u.guard_active):
		rec["guard_active"] = true
		rec["guard_x"] = u.guard_anchor.x
		rec["guard_y"] = u.guard_anchor.y
	if not u.order_queue.is_empty():
		var queued: Array = []
		for q in u.order_queue:
			var qp: Vector2 = q.get("pos", u.global_position)
			queued.append([qp.x, qp.y, bool(q.get("attack_move", true))])
		rec["queue"] = queued
	if float(u.emp_timer) > 0.0:
		rec["emp"] = float(u.emp_timer)
	if u.stats.stealth:
		rec["cloak"] = float(u.cloak_timer)
	return rec

static func building_record(b, elapsed_now: float) -> Dictionary:
	var rec := {
		"id": b.stats.id, "team": b.team, "x": b.global_position.x,
		"y": b.global_position.y, "hp": b.hp,
		"queue": b.production_queue.duplicate(true),
		"rally_x": b.rally_point.x, "rally_y": b.rally_point.y,
		"has_rally": b.has_rally,
	}
	if bool(b.get("constructing")):
		rec["constructing"] = true
		rec["construction_elapsed"] = clampf(elapsed_now - float(b.get("construction_start")), 0.0, float(b.get("construction_total")))
	return rec

## Per-team economy snapshot for the save settings block.
static func economy_snapshot(team_ids: Array, tech_by_team: Dictionary) -> Dictionary:
	var rates: Dictionary = {}
	var base_rates: Dictionary = {}
	var power_efficiency: Dictionary = {}
	var caps: Dictionary = {}
	var tech: Dictionary = {}
	for pid_raw in team_ids:
		var pid := int(pid_raw)
		rates[str(pid)] = ResourceManager.rates.get(pid, Economy.empty_wallet()).duplicate()
		base_rates[str(pid)] = ResourceManager.base_rates.get(pid, Economy.empty_wallet()).duplicate()
		power_efficiency[str(pid)] = clampf(float(ResourceManager.power_efficiency.get(pid, 1.0)), 0.0, 1.0)
		caps[str(pid)] = int(ResourceManager.caps.get(pid, 20))
		var unlocked: Array = tech_by_team.get(pid, [])
		tech[str(pid)] = unlocked.duplicate()
	return {
		"rates": rates,
		"base_rates": base_rates,
		"power_efficiency": power_efficiency,
		"caps": caps,
		"tech": tech,
	}

static func normalized_wallet(raw: Variant) -> Dictionary:
	var out := Economy.empty_wallet()
	if not (raw is Dictionary):
		return out
	for k in (raw as Dictionary).keys():
		out[int(k)] = int((raw as Dictionary)[k])
	return out

## Explored-tile indices for a fog grid (only explored tiles stored).
static func fog_explored_indices(fog_grid) -> Array:
	var out: Array = []
	if fog_grid == null:
		return out
	for i in range(fog_grid.explored.size()):
		if int(fog_grid.explored[i]) == 1:
			out.append(i)
	return out

static func team_fog_indices(team_fogs: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for team_key in team_fogs.keys():
		out[str(int(team_key))] = fog_explored_indices(team_fogs[team_key])
	return out

static func restore_fog_explored(fog_grid, raw: Variant) -> void:
	if fog_grid == null or not (raw is Array):
		return
	for v in raw as Array:
		var idx := int(v)
		if idx >= 0 and idx < fog_grid.explored.size():
			fog_grid.explored[idx] = 1

## Restore a loaded unit's orders/stance from optional save fields.
## Malformed optional data is ignored field-by-field, never fatal.
static func restore_unit_orders(u, rec: Dictionary) -> void:
	if u == null or not is_instance_valid(u):
		return
	u.emp_timer = clampf(float(rec.get("emp", 0.0)), 0.0, 60.0)
	if u.stats != null and bool(u.stats.stealth) and rec.has("cloak"):
		u.cloak_timer = clampf(float(rec.get("cloak", u.cloak_timer)), 0.0, u.effective_cloak_duration())
	var patrol_raw = rec.get("patrol", [])
	var restored_patrol := false
	if patrol_raw is Array and (patrol_raw as Array).size() >= 2:
		var pts: Array[Vector2] = []
		var valid := true
		for p in patrol_raw as Array:
			if p is Array and (p as Array).size() >= 2:
				pts.append(Vector2(float((p as Array)[0]), float((p as Array)[1])))
			else:
				valid = false
				break
		if valid and pts.size() >= 2:
			u.patrol_points = pts
			u.patrol_active = true
			u.patrol_index = clampi(int(rec.get("patrol_index", 1)), 0, pts.size() - 1)
			u.move_to(pts[u.patrol_index], true, false)
			restored_patrol = true
	if not restored_patrol:
		if bool(rec.get("guard_active", false)) and rec.has("guard_x") and rec.has("guard_y"):
			u.guard_at(Vector2(float(rec.get("guard_x", 0.0)), float(rec.get("guard_y", 0.0))))
		elif bool(rec.get("has_move", false)):
			u.move_to(
				Vector2(float(rec.get("move_x", u.global_position.x)), float(rec.get("move_y", u.global_position.y))),
				bool(rec.get("attack_move", false)),
			)
	if bool(rec.get("hold", false)):
		u.hold_position = true
	var queue_raw = rec.get("queue", [])
	if queue_raw is Array:
		for q in queue_raw as Array:
			if q is Array and (q as Array).size() >= 2:
				u.order_queue.append({
					"pos": Vector2(float((q as Array)[0]), float((q as Array)[1])),
					"attack_move": bool((q as Array)[2]) if (q as Array).size() >= 3 else true,
				})
