# tests/unit/test_game_state.gd
extends GutTest

func test_snapshot_roundtrip():
	var gs = GameState.new()
	gs.tick = 5
	gs.resources[1] = Economy.empty_wallet()
	gs.resources[1][Economy.Res.OIL] = 10
	gs.units.append({"id":1,"team":0,"x":1,"y":2,"hp":100})
	var s = gs.snapshot()
	var gs2 = GameState.from_snapshot(s)
	assert_eq(gs2.tick, 5)
	assert_eq(gs2.resources[1][Economy.Res.OIL], 10)
	assert_eq(gs2.units.size(), 1)

func test_checksum_deterministic():
	var gs = GameState.new()
	gs.tick = 3
	gs.units.append({"id":1,"team":0,"x":0,"y":0,"hp":50})
	var c1 = gs.checksum()
	var c2 = gs.checksum()
	assert_eq(c1, c2)

func test_checksum_changes():
	var gs = GameState.new()
	gs.tick = 3
	var c1 = gs.checksum()
	gs.tick = 4
	var c2 = gs.checksum()
	assert_ne(c1, c2)

func _base_state() -> GameState:
	var gs = GameState.new()
	gs.tick = 7
	gs.resources[0] = Economy.empty_wallet()
	gs.resources[0][Economy.Res.OIL] = 100
	gs.resources[0][Economy.Res.IRON] = 50
	gs.units.append({"id": "mbt", "net_id": 3, "team": 0, "x": 100, "y": 200, "hp": 80, "faction": 0})
	gs.units.append({"id": "riflebot", "net_id": 5, "team": 0, "x": 300, "y": 200, "hp": 90, "faction": 0})
	gs.buildings.append({"id": "hq", "team": 0, "x": 64, "y": 64, "hp": 500, "queue_size": 0})
	return gs

func test_checksum_mutation_sensitivity():
	var base := _base_state().checksum()
	# Swapping oil<->iron totals must change the hash (keys are mixed).
	var swapped := _base_state()
	swapped.resources[0][Economy.Res.OIL] = 50
	swapped.resources[0][Economy.Res.IRON] = 100
	assert_ne(swapped.checksum(), base)
	# Moving a unit changes it.
	var moved := _base_state()
	moved.units[0]["x"] = 101
	assert_ne(moved.checksum(), base)
	# Retyping a unit changes it.
	var retyped := _base_state()
	retyped.units[0]["id"] = "heavy_tank"
	assert_ne(retyped.checksum(), base)
	# Team flip changes it.
	var teamed := _base_state()
	teamed.units[0]["team"] = 1
	assert_ne(teamed.checksum(), base)
	# Production queue growth changes it.
	var queued := _base_state()
	queued.buildings[0]["queue_size"] = 2
	assert_ne(queued.checksum(), base)

func test_checksum_order_stable():
	var a := _base_state()
	var b := _base_state()
	b.units.reverse()
	assert_eq(a.checksum(), b.checksum(), "record order must not affect the hash")
