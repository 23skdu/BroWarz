# tests/unit/test_ai_tactics.gd
extends GutTest

func test_threat_scan_detects_base_and_perimeter_threats():
	var base := Vector2(100, 100)
	var entries := [
		{"pos": Vector2(150, 100), "base_damage": 20}, # within 240 of HQ
		{"pos": Vector2(900, 900), "base_damage": 50}, # far away, ignored
		{"pos": Vector2(500, 100), "base_damage": 10}, # near friendly building
	]
	var result: Dictionary = AiTactics.threat_scan(entries, [Vector2(480, 100)], base)
	assert_eq(int(result["enemy_near_base"]), 2)
	assert_true(bool(result["hq_under_attack"]))
	# Entry 0: 20*4 - 50*0.25 = 67.5 beats entry 2: 10*4 - 400*0.25 < 0.
	assert_eq(int(result["closest_index"]), 0)
	var calm: Dictionary = AiTactics.threat_scan([], [], base)
	assert_eq(int(calm["enemy_near_base"]), 0)
	assert_eq(int(calm["closest_index"]), -1)
	assert_false(bool(calm["hq_under_attack"]))

func test_partition_roles_buckets_and_power():
	var entries := [
		{"id": "sapperbot", "unit_class": 0, "range_px": 100.0, "stealth": false, "hp": 110, "base_damage": 35, "pos": Vector2(1, 1)},
		{"id": "scout_drone", "unit_class": 3, "range_px": 190.0, "stealth": false, "hp": 120, "base_damage": 10, "pos": Vector2(2, 2)},
		{"id": "mbt", "unit_class": 1, "range_px": 250.0, "stealth": false, "hp": 420, "base_damage": 42, "pos": Vector2(3, 3)},
		{"id": "aa_vehicle", "unit_class": 1, "range_px": 300.0, "stealth": false, "hp": 260, "base_damage": 30, "pos": Vector2(4, 4)},
		{"id": "corvette", "unit_class": 2, "range_px": 320.0, "stealth": false, "hp": 420, "base_damage": 46, "pos": Vector2(5, 5)},
	]
	var part: Dictionary = AiTactics.partition_roles(entries)
	assert_eq(part["workers"], [0])
	assert_eq(part["scouts"], [1])
	assert_eq(part["combat"], [2, 3, 4])
	assert_eq(part["vanguard"], [2])
	assert_eq(part["anti_air"], [3])
	assert_eq(part["naval"], [4])
	assert_eq((part["repair_positions"] as Array).size(), 1)
	assert_gt(float(part["own_power"]), 0.0)

func test_force_power_and_prune():
	var entries := [
		{"hp": 100, "base_damage": 10, "range_px": 100.0, "unit_class": 0},
	]
	var total: float = AiTactics.force_power(entries, ["turret", "hq", "missile_tower"], AI.DEFENSE_BUILDINGS)
	# Unit power (positive) + 140 per defense building (turret + missile_tower).
	assert_gt(total, 280.0)
	assert_lt(total, 400.0)
	var target := {1: true, 2: true, 3: true}
	AiTactics.prune_dead_keys({2: true}, target)
	assert_eq(target.keys(), [2])
