extends GutTest

func test_world_hex_roundtrip():
	var grid := HexGrid.new(16.0)
	var cell := Vector2i(3, -2)
	var world: Vector2 = grid.hex_to_world(cell)
	assert_eq(grid.world_to_hex(world), cell)
	assert_eq(grid.neighbors(cell).size(), 6)

func test_distance_and_path():
	var grid := HexGrid.new(16.0)
	assert_eq(grid.distance(Vector2i(0, 0), Vector2i(2, 1)), 3)
	var passable := func(_h: Vector2i) -> bool:
		return true
	var blocked := func(_h: Vector2i) -> bool:
		return false
	var path: Array[Vector2i] = grid.hex_path(Vector2i(0, 0), Vector2i(2, 0), passable)
	assert_gt(path.size(), 0)
	assert_eq(path[path.size() - 1], Vector2i(2, 0))
	assert_eq(grid.hex_path(Vector2i(0, 0), Vector2i(2, 0), blocked).size(), 0)

func test_cost_weighted_path_avoids_expensive_tiles():
	var grid := HexGrid.new(16.0)
	var passable := func(_h: Vector2i) -> bool:
		return true
	# The direct corridor (1,0)-(3,0) costs 10/step; detouring costs 1/step.
	var cost := func(h: Vector2i) -> float:
		return 10.0 if h.y == 0 and h.x >= 1 and h.x <= 3 else 1.0
	var weighted: Array[Vector2i] = grid.hex_path(Vector2i(0, 0), Vector2i(4, 0), passable, cost, 1.0)
	assert_gt(weighted.size(), 0)
	assert_eq(weighted[weighted.size() - 1], Vector2i(4, 0))
	assert_false(weighted.has(Vector2i(2, 0)), "weighted path must detour around the expensive corridor")
	var plain: Array[Vector2i] = grid.hex_path(Vector2i(0, 0), Vector2i(4, 0), passable)
	assert_true(plain.has(Vector2i(2, 0)), "uniform path takes the direct corridor")
	# Infinite cost is impassable even when passable() allows the tile.
	var inf_cost := func(h: Vector2i) -> float:
		return INF if h == Vector2i(2, 0) else 1.0
	var around: Array[Vector2i] = grid.hex_path(Vector2i(0, 0), Vector2i(4, 0), passable, inf_cost, 1.0)
	assert_false(around.has(Vector2i(2, 0)))
