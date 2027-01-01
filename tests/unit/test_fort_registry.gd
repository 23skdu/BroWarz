# tests/unit/test_fort_registry.gd
extends GutTest

class FakeBuilding:
	extends Node2D
	var stats: BuildingStats

var _fakes: Array = []

func after_each() -> void:
	for f in _fakes:
		if is_instance_valid(f):
			f.free()
	_fakes.clear()

func _fake(bid: String, pos: Vector2) -> FakeBuilding:
	var reg := UnitRegistry.new()
	reg.populate_defaults()
	var b := FakeBuilding.new()
	b.stats = reg.get_building(bid)
	b.global_position = pos
	_fakes.append(b)
	return b

func test_wall_blocks_ground_but_not_air():
	var blocks: Dictionary = {}
	var wall := _fake("wall", Vector2(160, 160)) # tile (10,10), 1x1
	FortRegistry.register(blocks, wall)
	assert_true(FortRegistry.is_blocked(blocks, 10, 10, 0))
	assert_true(FortRegistry.is_blocked(blocks, 10, 10, 1))
	assert_false(FortRegistry.is_blocked(blocks, 10, 10, 3))
	assert_false(FortRegistry.is_blocked(blocks, 11, 10, 0))
	FortRegistry.unregister(blocks, wall)
	assert_false(FortRegistry.is_blocked(blocks, 10, 10, 0))

func test_barbed_wire_blocks_infantry_only():
	var blocks: Dictionary = {}
	var wire := _fake("barbed_wire", Vector2(80, 80))
	FortRegistry.register(blocks, wire)
	assert_true(FortRegistry.is_blocked(blocks, 5, 5, 0))
	assert_false(FortRegistry.is_blocked(blocks, 5, 5, 1))

func test_nearest_free_skips_blocked_tile():
	var blocks: Dictionary = {}
	var wall := _fake("wall", Vector2(160, 160))
	FortRegistry.register(blocks, wall)
	var free_tile: Vector2i = FortRegistry.nearest_free(blocks, null, 10, 10, 0)
	assert_ne(free_tile, Vector2i(10, 10))
	assert_false(FortRegistry.is_blocked(blocks, free_tile.x, free_tile.y, 0))
	# Unblocked tiles return themselves.
	assert_eq(FortRegistry.nearest_free(blocks, null, 3, 3, 0), Vector2i(3, 3))

func test_non_fortification_registers_nothing():
	var blocks: Dictionary = {}
	var turret := _fake("turret", Vector2(160, 160))
	FortRegistry.register(blocks, turret)
	assert_true(blocks.is_empty())
