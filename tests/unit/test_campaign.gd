# tests/unit/test_campaign.gd
extends GutTest

func test_mission_catalog():
	assert_eq(Campaign.mission_count(), 3)
	assert_eq(String(Campaign.mission_at(0).get("id", "")), "first_blood")
	assert_eq(String(Campaign.mission_at(1).get("objective", "")), "survive")
	assert_eq(String(Campaign.mission_at(2).get("objective", "")), "destroy_buildings")
	assert_true(Campaign.mission_at(3).is_empty())
	assert_true(Campaign.mission_at(-1).is_empty())

func test_next_mission_index():
	assert_eq(Campaign.next_mission_index(0), 0)
	assert_eq(Campaign.next_mission_index(2), 2)
	assert_eq(Campaign.next_mission_index(3), -1)
	assert_eq(Campaign.next_mission_index(99), -1)

func test_objective_evaluation():
	var eliminate: Dictionary = Campaign.mission_at(0)
	assert_false(Campaign.objective_met(eliminate, {"player_won": false}))
	assert_true(Campaign.objective_met(eliminate, {"player_won": true}))
	var survive: Dictionary = Campaign.mission_at(1)
	assert_false(Campaign.objective_met(survive, {"local_alive": true, "elapsed": 239.0}))
	assert_true(Campaign.objective_met(survive, {"local_alive": true, "elapsed": 240.0}))
	assert_false(Campaign.objective_met(survive, {"local_alive": false, "elapsed": 999.0}))
	var destroy: Dictionary = Campaign.mission_at(2)
	assert_false(Campaign.objective_met(destroy, {"enemy_buildings_lost": 2}))
	assert_true(Campaign.objective_met(destroy, {"enemy_buildings_lost": 3}))
	assert_false(Campaign.objective_met({}, {"player_won": true}))
