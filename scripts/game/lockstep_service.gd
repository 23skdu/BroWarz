# scripts/game/lockstep_service.gd
class_name LockstepService
extends RefCounted

## Lockstep determinism extracted from game.gd: match-tick clock,
## host-stamped scheduled commands, state-hash recording and the
## snapshot checksum used for live P2P desync detection.
## Statics take the owning game scene (duck-typed); the tick/hash/
## pending vars themselves stay on the game scene.



static func match_tick(game) -> int:
	return int((game.elapsed_time + game.tick_offset) * 20.0)

static func enqueue_scheduled_command(game, cmd: Dictionary) -> void:
	var tick: int = int(cmd.get("exec_tick", match_tick(game)))
	game._pending_scheduled.append({"exec_tick": tick, "cmd": cmd.duplicate(true)})
	game._pending_scheduled.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a["exec_tick"]) < int(b["exec_tick"]))
	while game._pending_scheduled.size() > 256:
		game._pending_scheduled.pop_front()

static func step_scheduled_commands(game) -> void:
	var now: int = match_tick(game)
	while not game._pending_scheduled.is_empty() and int(game._pending_scheduled[0]["exec_tick"]) <= now:
		var entry: Dictionary = game._pending_scheduled.pop_front()
		game.apply_command(entry["cmd"])

static func record_state_hash(game, tick: int, value: int) -> void:
	game._hash_by_tick[tick] = value
	while game._hash_by_tick.size() > 600:
		var oldest: int = game._hash_by_tick.keys().min()
		game._hash_by_tick.erase(oldest)

static func compute_match_checksum(game) -> int:
	var gs := GameState.new()
	gs.tick = match_tick(game)
	for pid in game._economy_team_ids():
		gs.resources[pid] = ResourceManager.get_wallet(pid).duplicate()
	var unit_records: Array = []
	for u in game.units_container.get_children():
		if is_instance_valid(u) and not u.is_exploding and u.stats != null:
			unit_records.append({
				"net_id": int(u.net_id), "id": u.stats.id, "team": int(u.team),
				"x": roundi(u.global_position.x), "y": roundi(u.global_position.y),
				"hp": int(u.hp), "faction": int(u.faction),
				"cooling": bool(u.attack_timer > 0.0),
			})
	unit_records.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a["net_id"]) < int(b["net_id"]))
	gs.units = unit_records
	var bld_records: Array = []
	for b in game.get_tree().get_nodes_in_group("buildings"):
		if is_instance_valid(b) and not b.is_exploding and b.stats != null:
			bld_records.append({
				"id": b.stats.id, "team": int(b.team),
				"x": roundi(b.global_position.x), "y": roundi(b.global_position.y),
				"hp": int(b.hp),
				"queue_size": int(b.production_queue.size()) if "production_queue" in b else 0,
				"constructing": bool(b.get("constructing")) if "constructing" in b else false,
				"has_rally": bool(b.has_rally) if "has_rally" in b else false,
			})
	bld_records.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if int(a["x"]) != int(b["x"]):
			return int(a["x"]) < int(b["x"])
		return int(a["y"]) < int(b["y"])
	)
	gs.buildings = bld_records
	return gs.checksum()

static func on_remote_state_hash(game, peer_id: int, remote_hash: int, tick: int = -1) -> void:
	var local_hash := compute_match_checksum(game)
	game.last_state_checksum = local_hash
	var expected: int = local_hash
	if tick >= 0:
		if not game._hash_by_tick.has(tick):
			# Stale/future tick we never recorded: comparing against the
			# present state would be meaningless, so ignore this sample.
			refresh_lockstep_status(game, local_hash)
			return
		expected = int(game._hash_by_tick[tick])
	if remote_hash != expected:
		game.desync_count += 1
		if is_instance_valid(game.status_label):
			game.status_label.text = "Desync warning vs peer %d (local 0x%X != remote 0x%X)" % [
				peer_id, expected, remote_hash,
			]
	refresh_lockstep_status(game, local_hash)

static func refresh_lockstep_status(game, local_hash: int) -> void:
	if is_instance_valid(game.lockstep_dialog):
		game.lockstep_dialog.refresh_live_status(local_hash, game.desync_count)
