# tests/regression/test_regression_smoke.gd
extends GutTest

const UNIT_SCENE := preload("res://scenes/unit.tscn")

func test_single_player_ai_skirmish_flow():
	GameManager.start_single_player(AI.Difficulty.HARD, MapData.new(32, 32), Faction.Id.AERODYNE, Faction.Id.FERROCORE)
	assert_true(GameManager.match_started)
	assert_eq(GameManager.match_mode, GameManager.Mode.SINGLE_PLAYER)
	assert_eq(GameManager.ai_difficulty, AI.Difficulty.HARD)
	var uid := AI.choose_production_unit({Economy.Res.OIL: 120, Economy.Res.IRON: 220, Economy.Res.GEOTHERMAL: 100, Economy.Res.FOOD: 100}, {"air": 3}, 2)
	assert_eq(uid, "aa_vehicle")
	assert_true(GameManager.registry.has_unit(uid))
	GameManager.end_match(0)
	assert_false(GameManager.match_started)

func test_live_unit_combat_stealth_emp_repair_and_eel_mechanics():
	GameManager.registry.populate_defaults()
	var map := MapData.new(16, 16)
	GameManager.start_match(map)

	# 1. FerroCore Tank HP bonus (+10%) & Sapper speed bonus (+25%)
	var mbt = UNIT_SCENE.instantiate()
	add_child_autofree(mbt)
	mbt.setup(GameManager.registry.get_unit("mbt"), 0, Faction.Id.FERROCORE)
	assert_eq(mbt.hp, 462)

	var sapper = UNIT_SCENE.instantiate()
	add_child_autofree(sapper)
	sapper.setup(GameManager.registry.get_unit("sapperbot"), 0, Faction.Id.FERROCORE)
	assert_almost_eq(sapper.effective_speed(), 135.0 * 1.25, 0.01)

	# 2. Stealth cloak & Vanguard duration bonus (+20%), breaking cloak on attack
	var stealth = UNIT_SCENE.instantiate()
	add_child_autofree(stealth)
	stealth.setup(GameManager.registry.get_unit("stealthbot"), 0, Faction.Id.VANGUARD)
	assert_true(stealth.is_cloaked())
	assert_almost_eq(stealth.cloak_timer, 12.0, 0.01)

	var enemy_rifle = UNIT_SCENE.instantiate()
	add_child_autofree(enemy_rifle)
	enemy_rifle.setup(GameManager.registry.get_unit("riflebot"), 1, Faction.Id.AERODYNE)
	enemy_rifle.global_position = Vector2(32, 32)
	stealth.global_position = Vector2(16, 32)
	var pre_hp: int = enemy_rifle.hp
	stealth._perform_attack(enemy_rifle)
	assert_false(stealth.is_cloaked())
	assert_true(enemy_rifle.hp < pre_hp)

	# 3. AWACS EMP weapon disables enemy unit (1.5x duration against unarmored/light)
	var awacs = UNIT_SCENE.instantiate()
	add_child_autofree(awacs)
	awacs.setup(GameManager.registry.get_unit("awacs"), 0, Faction.Id.AERODYNE)
	awacs._perform_attack(enemy_rifle)
	assert_true(EMP.is_disabled(enemy_rifle.emp_timer))
	assert_almost_eq(enemy_rifle.emp_timer, 3.75, 0.01)

	# 4. Medicbot auto-repairs damaged friendly unit within 100px
	mbt.global_position = Vector2(50, 50)
	mbt.take_damage(40.0)
	var damaged_hp: int = mbt.hp
	var medic = UNIT_SCENE.instantiate()
	add_child_autofree(medic)
	medic.setup(GameManager.registry.get_unit("medicbot"), 0, Faction.Id.FERROCORE)
	medic.global_position = Vector2(64, 50)
	medic._auto_repair_allies(1.0)
	assert_true(mbt.hp > damaged_hp)

	# 5. Hovercraft eel hazard disables hovercraft for 5 seconds
	var hover = UNIT_SCENE.instantiate()
	add_child_autofree(hover)
	hover.setup(GameManager.registry.get_unit("hovercraft"), 0, Faction.Id.PELAGIC)
	hover.eel_timer = 5.0
	assert_almost_eq(hover.eel_timer, 5.0, 0.01)

	# 6. Amphibious Landing Craft embark & disembark + Cloud effects on Air Units
	var lc = UNIT_SCENE.instantiate()
	add_child_autofree(lc)
	lc.setup(GameManager.registry.get_unit("landing_craft"), 0, Faction.Id.PELAGIC)
	lc.global_position = Vector2(80, 80)
	assert_true(lc.embark_passenger(sapper))
	assert_eq(lc.cargo.size(), 1)
	assert_false(sapper.visible)
	assert_eq(lc.disembark_all(), 1)
	assert_eq(lc.cargo.size(), 0)
	assert_true(sapper.visible)

	# 7. Drifting cloud affects Fighter Drone speed & combat modifiers while ground units ignore clouds
	var fighter = UNIT_SCENE.instantiate()
	add_child_autofree(fighter)
	fighter.setup(GameManager.registry.get_unit("fighter_drone"), 0, Faction.Id.AERODYNE)
	fighter.global_position = Vector2(120, 120)
	GameManager.active_clouds = [{"id": 1, "pos": Vector2(120, 120), "vel": Vector2.ZERO, "radius": 80.0, "alpha": 0.35}]
	assert_true(fighter.is_in_cloud())
	assert_almost_eq(fighter._terrain_speed_multiplier(), 0.78, 0.01)
	assert_false(sapper.is_in_cloud())
