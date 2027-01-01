# scripts/core/lobby_state.gd
class_name LobbyState
extends RefCounted

const LobbyLifecycleRef := preload("res://scripts/core/lobby_lifecycle.gd")

# Host-authoritative lobby model: players, teams, match settings, ready
# gating, disconnect grace period and host migration. Pure logic — no
# sockets — so every policy below is unit-testable.

enum Phase { LOBBY, STARTING, IN_MATCH }

signal changed

const DEFAULT_GRACE_MS: int = 30000
const DEFAULT_SETTINGS: Dictionary = {
	"map_type": 2,
	"num_teams": 2,
	"fog_of_war": true,
	"transport": "enet",
	"alliance_mode": 0,  # 0 = free-for-all, 1 = paired sides
	"coop_vs_ai": false,
	"human_faction": 0,
	"ai_difficulty": 1,
	"ai_faction": 1,
}

var phase: int = Phase.LOBBY
var host_id: int = 1
var next_host_id: int = 1
var settings: Dictionary = {}
var players: Dictionary = {}  # peer id -> {name, team, ready, addr, token, connected, dropped_at}
var grace_ms: int = DEFAULT_GRACE_MS

func _init() -> void:
	settings = DEFAULT_SETTINGS.duplicate()

func reset() -> void:
	phase = Phase.LOBBY
	host_id = 1
	next_host_id = 1
	settings = DEFAULT_SETTINGS.duplicate()
	players.clear()

# --- Membership -----------------------------------------------------------

## Validate and admit a new peer. Returns {ok: bool, reason: String}.
func add_player(peer_id: int, raw_name: Variant, addr: Variant, _now_ms: float = 0.0) -> Dictionary:
	if peer_id <= 0:
		return {"ok": false, "reason": "bad peer id"}
	if phase != Phase.LOBBY:
		return {"ok": false, "reason": "match in progress"}
	if players.has(peer_id):
		return {"ok": false, "reason": "duplicate peer"}
	if players.size() >= NetSecurity.MAX_PLAYERS:
		return {"ok": false, "reason": "lobby full"}
	var clean := NetSecurity.sanitize_name(raw_name)
	if clean.is_empty():
		clean = "Commander-%d" % (peer_id % 100)
	players[peer_id] = {
		"name": clean,
		"team": 0,
		"ready": false,
		"addr": str(addr) if addr is String else "",
		"token": NetSecurity.new_token(),
		"connected": true,
		"dropped_at": -1.0,
	}
	_reassign_teams()
	_refresh_next_host()
	changed.emit()
	return {"ok": true, "reason": ""}

func remove_player(peer_id: int) -> void:
	if not players.has(peer_id):
		return
	players.erase(peer_id)
	if host_id == peer_id:
		LobbyLifecycleRef.migrate_host(self)
	_refresh_next_host()
	changed.emit()

func has_player(peer_id: int) -> bool:
	return players.has(peer_id)

func connected_ids() -> Array:
	var out: Array = []
	for pid in players.keys():
		if players[pid]["connected"]:
			out.append(pid)
	out.sort()
	return out

func all_ids() -> Array:
	var out: Array = players.keys()
	out.sort()
	return out

func player_name(peer_id: int) -> String:
	if not players.has(peer_id):
		return ""
	return str(players[peer_id]["name"])

func team_of(peer_id: int) -> int:
	if not players.has(peer_id):
		return -1
	return int(players[peer_id]["team"])

func ready_of(peer_id: int) -> bool:
	if not players.has(peer_id):
		return false
	return bool(players[peer_id]["ready"])

func set_ready(peer_id: int, is_ready: bool) -> bool:
	if not players.has(peer_id):
		return false
	if phase != Phase.LOBBY:
		return false
	players[peer_id]["ready"] = bool(is_ready)
	changed.emit()
	return true

## Rejoin path: prove ownership of a dropped seat with the resume token
## issued at admission. Transfers the seat to the new connection's peer id.
func transfer(old_peer_id: int, new_peer_id: int, token: Variant, _now_ms: float = 0.0) -> Dictionary:
	if not (token is String):
		return {"ok": false, "reason": "bad token"}
	if not players.has(old_peer_id):
		return {"ok": false, "reason": "unknown seat"}
	var record: Dictionary = players[old_peer_id]
	if not NetSecurity.constant_time_equal(str(record["token"]), token as String):
		return {"ok": false, "reason": "token rejected"}
	if bool(record["connected"]):
		return {"ok": false, "reason": "seat active"}
	if players.has(new_peer_id):
		return {"ok": false, "reason": "peer already present"}
	players.erase(old_peer_id)
	record["connected"] = true
	record["dropped_at"] = -1.0
	players[new_peer_id] = record
	_refresh_next_host()
	changed.emit()
	return {"ok": true, "reason": "", "team": int(record["team"])}

# --- Settings -------------------------------------------------------------

## Host-only settings update; payload is whitelisted/coerced first.
func update_settings(from_peer: int, raw: Variant) -> bool:
	if from_peer != host_id:
		return false
	if phase != Phase.LOBBY:
		return false
	if not (raw is Dictionary):
		return false
	var clean := NetSecurity.sanitize_settings(raw)
	for k in clean.keys():
		settings[k] = clean[k]
	_reassign_teams()
	changed.emit()
	return true

func setting(key: String, fallback = null):
	return settings.get(key, fallback)

## Two human seats share team 0 against one host-driven AI on team 1.
func is_coop() -> bool:
	return bool(settings.get("coop_vs_ai", false))

# --- Start gate -----------------------------------------------------------

## Host-only start authorization. Returns {ok: bool, reason: String}.
func can_start(from_peer: int) -> Dictionary:
	if from_peer != host_id:
		return {"ok": false, "reason": "host only"}
	if phase != Phase.LOBBY:
		return {"ok": false, "reason": "already started"}
	var connected := connected_ids()
	if connected.size() < NetSecurity.MIN_PLAYERS:
		return {"ok": false, "reason": "need at least %d players" % NetSecurity.MIN_PLAYERS}
	if is_coop() and connected.size() != 2:
		return {"ok": false, "reason": "co-op needs exactly two players"}
	for pid in connected:
		if not ready_of(pid):
			return {"ok": false, "reason": "%s is not ready" % player_name(pid)}
	return {"ok": true, "reason": ""}

## Advance to STARTING, pin the seed and re-assign teams deterministically.
func start(from_peer: int, seed_value: int) -> Dictionary:
	var gate := can_start(from_peer)
	if not gate["ok"]:
		return gate
	phase = Phase.STARTING
	settings["seed"] = seed_value
	_reassign_teams()
	changed.emit()
	return {"ok": true, "reason": ""}

func mark_in_match() -> void:
	if phase == Phase.STARTING:
		phase = Phase.IN_MATCH
		changed.emit()

# --- Disconnect grace & migration -----------------------------------------

func _refresh_next_host() -> void:
	var connected := connected_ids()
	for pid in connected:
		if int(pid) != host_id:
			next_host_id = int(pid)
			return
	next_host_id = host_id

## Host migration: the elected successor adopts the lobby. The dead host's
## seat (id 1) is dropped, every other seat is marked disconnected so the
## surviving peers can rejoin within the grace window using their tokens.

func _team_for_index(index: int) -> int:
	var num_teams := int(settings.get("num_teams", 2))
	return index % clampi(num_teams, 2, 4)

func _reassign_teams() -> void:
	var ids := all_ids()
	for i in range(ids.size()):
		var pid = ids[i]
		players[pid]["team"] = 0 if is_coop() else _team_for_index(i)
	changed.emit()
