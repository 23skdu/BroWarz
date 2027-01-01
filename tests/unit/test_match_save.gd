# tests/unit/test_match_save.gd
extends GutTest

func after_each() -> void:
	GameManager.start_single_player(AI.Difficulty.NORMAL, null, 0, 1, 2)

func test_normalized_wallet_coerces_and_defaults():
	var w: Dictionary = MatchSave.normalized_wallet({"0": 10, "2": 5.9})
	assert_eq(int(w[Economy.Res.OIL]), 10)
	assert_eq(int(w[Economy.Res.GEOTHERMAL]), 5)
	assert_eq(int(w[Economy.Res.IRON]), 0)
	assert_eq(MatchSave.normalized_wallet("junk"), Economy.empty_wallet())

func test_fog_explored_indices_roundtrip():
	var fog := FogOfWar.new(4, 4)
	fog.explored[3] = 1
	fog.explored[9] = 1
	var indices: Array = MatchSave.fog_explored_indices(fog)
	assert_eq(indices, [3, 9])
	var restored := FogOfWar.new(4, 4)
	MatchSave.restore_fog_explored(restored, indices)
	assert_true(restored.is_explored(3, 0))
	assert_true(restored.is_explored(1, 2))
	assert_false(restored.is_explored(0, 0))
	# Out-of-range indices are ignored, never fatal.
	MatchSave.restore_fog_explored(restored, [9999, -3])
	assert_true(MatchSave.fog_explored_indices(null).is_empty())
	var team_map: Dictionary = MatchSave.team_fog_indices({1: fog})
	assert_eq(team_map["1"], [3, 9])

func test_economy_snapshot_shape():
	GameManager.start_single_player(AI.Difficulty.NORMAL, null, 0, 1, 2)
	ResourceManager.set_rate(0, Economy.Res.OIL, 42)
	var snap: Dictionary = MatchSave.economy_snapshot([0, 1], {0: ["reactive_armor"]})
	assert_eq(int((snap["base_rates"]["0"] as Dictionary)[Economy.Res.OIL]), 42)
	assert_eq((snap["tech"]["0"] as Array), ["reactive_armor"])
	assert_true(snap["caps"].has("1"))
	assert_true(snap["power_efficiency"].has("0"))
