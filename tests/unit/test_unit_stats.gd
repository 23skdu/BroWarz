extends GutTest

func test_defaults_and_cost_dict():
	var s := UnitStats.new()
	assert_eq(s.hp, 100)
	assert_eq(s.build_time, 5.0)
	assert_false(s.stealth)
	var cost := s.cost_dict()
	assert_eq(cost["oil"], 0)
	s.cost_oil = 12
	s.cost_food = 4
	cost = s.cost_dict()
	assert_eq(cost["oil"], 12)
	assert_eq(cost["food"], 4)

func test_registry_population_costs_by_class():
	var reg := UnitRegistry.new()
	reg.populate_defaults()
	assert_eq(reg.get_unit("riflebot").pop_cost, 1)
	assert_eq(reg.get_unit("sapperbot").pop_cost, 1)
	assert_eq(reg.get_unit("mbt").pop_cost, 2)
	assert_eq(reg.get_unit("battleship").pop_cost, 3)
	assert_eq(reg.get_unit("heavy_mech").pop_cost, 5)
	assert_eq(reg.get_unit("siege_mech").pop_cost, 5)
	assert_gt(reg.get_unit("fighter_drone").pop_cost, 0)

func test_registry_fire_cooldowns():
	var reg := UnitRegistry.new()
	reg.populate_defaults()
	assert_almost_eq(reg.get_unit("riflebot").cooldown, 0.8, 0.001)
	assert_gt(reg.get_unit("artillery").cooldown, reg.get_unit("riflebot").cooldown)
	assert_gt(reg.get_unit("siege_mech").cooldown, reg.get_unit("artillery").cooldown)
	assert_gt(reg.get_unit("ballistic_sub").cooldown, 3.0)
	assert_lt(reg.get_unit("scout_drone").cooldown, 0.8)
	var s := UnitStats.new()
	assert_almost_eq(s.cooldown, 0.8, 0.001)
