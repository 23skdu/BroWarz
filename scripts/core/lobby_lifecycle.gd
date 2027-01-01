# scripts/core/lobby_lifecycle.gd
class_name LobbyLifecycle
extends RefCounted

## Disconnect-grace, sweep, host-migration and snapshot lifecycle
## operations extracted from LobbyState (statics over a LobbyState).

## Process grace-expired peers (moved from NetworkManager): emits the
## manager's peer_status/peer_ai_takeover signals via `nm` and hands
## empty human teams to the AI. Returns teams taken over.
static func handle_expired_peers(nm, lobby, expired_recs: Array) -> Array[int]:
	var taken_over: Array[int] = []
	for raw_rec in expired_recs:
		if not (raw_rec is Dictionary):
			continue
		var rec := raw_rec as Dictionary
		var pid := int(rec.get("peer_id", 0))
		var tid := int(rec.get("team", -1))
		nm.peer_status.emit(pid, "grace expired — removed")
		if bool(rec.get("team_empty", false)) and tid >= 0:
			var took_over: bool = bool(GameManager.enable_ai_takeover(tid))
			if took_over:
				taken_over.append(tid)
				nm.peer_ai_takeover.emit(tid, pid)
				nm.peer_status.emit(pid, "AI took over Team %d" % tid)
	return taken_over

static func mark_disconnected(state, peer_id: int, now_ms: float) -> void:
	if not state.players.has(peer_id):
		return
	state.players[peer_id]["connected"] = false
	state.players[peer_id]["dropped_at"] = now_ms
	state.players[peer_id]["ready"] = false
	state.changed.emit()

static func is_peer_connected(state, peer_id: int) -> bool:
	return state.players.has(peer_id) and bool(state.players[peer_id]["connected"])

## Seats still inside the reconnect grace window.
static func in_grace(state, peer_id: int, now_ms: float) -> bool:
	if not state.players.has(peer_id):
		return false
	var rec: Dictionary = state.players[peer_id]
	if bool(rec["connected"]):
		return false
	var dropped_at := float(rec["dropped_at"])
	return now_ms - dropped_at <= float(state.grace_ms)

## Expire grace windows; returns detailed records including whether each dropped
## peer's team now has zero remaining human peers (triggering AI takeover).
static func sweep_detailed(state, now_ms: float) -> Array[Dictionary]:
	var expired_recs: Array[Dictionary] = []
	for pid in state.players.keys():
		var rec: Dictionary = state.players[pid]
		if bool(rec["connected"]):
			continue
		if now_ms - float(rec["dropped_at"]) > float(state.grace_ms):
			expired_recs.append({
				"peer_id": int(pid),
				"team": int(rec["team"]),
				"name": String(rec["name"]),
			})
	for item in expired_recs:
		state.players.erase(int(item["peer_id"]))
		state._refresh_next_host()
	for item in expired_recs:
		var tid := int(item["team"])
		var has_human := false
		for remaining_pid in state.players.keys():
			if int(state.players[remaining_pid]["team"]) == tid:
				has_human = true
				break
		item["team_empty"] = not has_human
	if not expired_recs.is_empty():
		state.changed.emit()
	return expired_recs

## Expire grace windows; returns the peer ids that were dropped for good.
static func sweep(state, now_ms: float) -> Array:
	var expired: Array = []
	for item in sweep_detailed(state, now_ms):
		expired.append(int(item["peer_id"]))
	return expired

## Successor for host migration: the lowest currently connected peer id.
static func migrate_host(state) -> int:
	var connected: Array = state.connected_ids()
	if connected.is_empty():
		state.host_id = 0
		state.next_host_id = 0
		return 0
	state.host_id = int(connected[0])
	state._refresh_next_host()
	state.changed.emit()
	return state.host_id

static func migrate_to(state, old_seat: int, token: String, now_ms: float) -> Dictionary:
	if not state.players.has(old_seat):
		return {"ok": false, "reason": "unknown seat"}
	var mine: Dictionary = state.players[old_seat]
	if not NetSecurity.constant_time_equal(str(mine["token"]), token):
		return {"ok": false, "reason": "token rejected"}
	var kept: Dictionary = {}
	for pid in state.players.keys():
		if int(pid) == 1 and int(pid) != int(old_seat):
			continue  # dead host seat
		var rec: Dictionary = state.players[pid]
		if int(pid) == int(old_seat):
			rec["connected"] = true
			rec["dropped_at"] = -1.0
		else:
			rec["connected"] = false
			rec["dropped_at"] = now_ms
		kept[pid] = rec
	state.players = kept
	if int(old_seat) != 1:
		var moved: Dictionary = state.players[old_seat]
		state.players.erase(old_seat)
		state.players[1] = moved
	state.host_id = 1
	state._refresh_next_host()
	state.changed.emit()
	return {"ok": true, "reason": "", "team": int(state.players[1]["team"])}

# --- Team assignment ------------------------------------------------------

static func snapshot_of(state) -> Dictionary:
	var plist: Array = []
	for pid in state.all_ids():
		var rec: Dictionary = state.players[pid]
		plist.append({
			"id": pid,
			"name": rec["name"],
			"team": rec["team"],
			"ready": rec["ready"],
			"addr": rec["addr"],
			"token": rec["token"],
			"connected": rec["connected"],
			"dropped_at": rec["dropped_at"],
		})
	return {
		"state.phase": state.phase,
		"state.host_id": state.host_id,
		"state.next_host_id": state.next_host_id,
		"state.settings": state.settings.duplicate(),
		"state.players": plist,
		"state.grace_ms": state.grace_ms,
	}

## Client side: adopt a host snapshot wholesale (single source of truth).
static func apply_snapshot_to(state, snap: Variant) -> bool:
	if not (snap is Dictionary):
		return false
	var d := snap as Dictionary
	if not d.has("state.players") or not (d["state.players"] is Array):
		return false
	var new_settings := NetSecurity.sanitize_settings(d.get("state.settings", {}))
	var snap_settings = d.get("state.settings", {})
	var raw_seed = null
	if snap_settings is Dictionary:
		raw_seed = snap_settings.get("seed", null)
	state.phase = int(d.get("state.phase", LobbyState.Phase.LOBBY))
	state.host_id = int(d.get("state.host_id", 1))
	state.next_host_id = int(d.get("state.next_host_id", state.host_id))
	state.grace_ms = clampi(int(d.get("state.grace_ms", LobbyState.DEFAULT_GRACE_MS)), 1000, 300000)
	state.settings = LobbyState.DEFAULT_SETTINGS.duplicate()
	for k in new_settings.keys():
		state.settings[k] = new_settings[k]
	if (raw_seed is int) or (raw_seed is float):
		state.settings["seed"] = int(raw_seed)
	state.players.clear()
	for entry in d["state.players"]:
		if not (entry is Dictionary):
			continue
		var e := entry as Dictionary
		var pid := int(e.get("id", 0))
		if pid <= 0:
			continue
		state.players[pid] = {
			"name": NetSecurity.sanitize_name(e.get("name", "")),
			"team": clampi(int(e.get("team", 0)), 0, 7),
			"ready": bool(e.get("ready", false)),
			"addr": str(e.get("addr", "")),
			"token": str(e.get("token", "")),
			"connected": bool(e.get("connected", true)),
			"dropped_at": float(e.get("dropped_at", -1.0)),
		}
	state.changed.emit()
	return true
