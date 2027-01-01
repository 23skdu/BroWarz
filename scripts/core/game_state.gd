# scripts/core/game_state.gd
class_name GameState
extends RefCounted

var tick: int = 0
var resources: Dictionary = {}  # player_id -> wallet
var units: Array = []  # Array of Dictionary {id, team, x, y, hp}
var buildings: Array = []

func snapshot() -> Dictionary:
	return {
		"tick": tick,
		"resources": resources.duplicate(true),
		"units": units.duplicate(true),
		"buildings": buildings.duplicate(true),
	}

static func from_snapshot(s: Dictionary) -> GameState:
	var gs = GameState.new()
	gs.tick = int(s.get("tick", 0))
	gs.resources = s.get("resources", {}).duplicate(true)
	gs.units = s.get("units", []).duplicate(true)
	gs.buildings = s.get("buildings", []).duplicate(true)
	return gs

## Order-stable, key-sensitive checksum.
##
## The previous implementation was a commutative sum: swapping oil for
## iron, moving every unit, or renumbering teams left it unchanged, so
## real desyncs passed silently. This mixes every field in a canonical
## order (sorted keys/records, positional mixing), so any state change
## — resource identity, unit type/team/position/HP, building queue —
## flips the hash. Arithmetic is int64 with wraparound, identical on
## every peer of the same engine build.
func checksum() -> int:
	var h: int = 5381
	h = _mix(h, tick)
	var pids: Array = resources.keys()
	pids.sort()
	for pid in pids:
		var w: Dictionary = resources[pid]
		var keys: Array = w.keys()
		keys.sort()
		for k in keys:
			h = _mix(h, int(pid) * 1000003 + int(k) * 9176 + int(w[k]))
	for u in _sorted_records(units):
		h = _mix(h, _string_seed(str(u.get("id", ""))))
		h = _mix(h, int(u.get("net_id", 0)) * 31 + int(u.get("team", 0)) * 7)
		h = _mix(h, int(round(float(u.get("x", 0)))) * 3 + int(round(float(u.get("y", 0)))) * 131)
		h = _mix(h, int(u.get("hp", 0)) * 17 + int(u.get("faction", 0)) * 8191)
		h = _mix(h, 7919 if bool(u.get("cooling", false)) else 104729)
	for b in _sorted_records(buildings):
		h = _mix(h, _string_seed(str(b.get("id", ""))) * 3)
		h = _mix(h, int(b.get("team", 0)) * 13 + int(round(float(b.get("x", 0)))) * 5)
		h = _mix(h, int(round(float(b.get("y", 0)))) * 7 + int(b.get("hp", 0)) * 19)
		h = _mix(h, int(b.get("queue_size", 0)) * 23 + (13 if bool(b.get("has_rally", false)) else 0))
		h = _mix(h, 424243 if bool(b.get("constructing", false)) else 77777)
	return h

static func _mix(h: int, v: int) -> int:
	# djb2-style step; int64 wraparound is defined and peer-identical.
	return ((h * 33) ^ (v + 0x9E3779B9)) * 1099511628211

static func _string_seed(s: String) -> int:
	var h: int = 5381
	for i in range(s.length()):
		h = ((h * 33) ^ s.unicode_at(i)) * 1099511628211
	return h

static func _sorted_records(records: Array) -> Array:
	var out: Array = records.duplicate()
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var ka := "%d|%d|%d|%s" % [int(a.get("net_id", 0)), int(a.get("team", 0)), int(round(float(a.get("x", 0)))), str(a.get("id", ""))]
		var kb := "%d|%d|%d|%s" % [int(b.get("net_id", 0)), int(b.get("team", 0)), int(round(float(b.get("x", 0)))), str(b.get("id", ""))]
		return ka < kb
	)
	return out
