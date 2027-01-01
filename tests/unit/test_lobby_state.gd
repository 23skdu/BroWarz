# tests/unit/test_lobby_state.gd
extends GutTest

func _make_lobby() -> LobbyState:
	var l := LobbyState.new()
	l.add_player(1, "Host", "1.2.3.4")
	l.add_player(2, "Guest", "5.6.7.8")
	return l

func test_add_player_assigns_teams():
	var l := _make_lobby()
	assert_eq(l.team_of(1), 0)
	assert_eq(l.team_of(2), 1)

func test_ready_gating():
	var l := _make_lobby()
	assert_false(l.can_start(1)["ok"])
	l.set_ready(1, true)
	l.set_ready(2, true)
	assert_true(l.can_start(1)["ok"])

func test_host_only_settings():
	var l := _make_lobby()
	assert_false(l.update_settings(2, {"map_type": 1}))
	assert_true(l.update_settings(1, {"map_type": 1}))
	assert_eq(l.setting("map_type"), 1)

func test_grace_and_sweep():
	var l := _make_lobby()
	LobbyLifecycle.mark_disconnected(l, 2, 1000.0)
	assert_true(LobbyLifecycle.in_grace(l, 2, 1000.0 + 1000.0))
	var expired := LobbyLifecycle.sweep(l, 1000.0 + 40000.0)
	assert_true(expired.has(2))
	assert_false(l.has_player(2))

func test_transfer_rejoin():
	var l := _make_lobby()
	LobbyLifecycle.mark_disconnected(l, 2, 1000.0)
	var tok := str(l.players[2]["token"]) if l.has_player(2) else ""
	# token still present after mark_disconnected
	assert_false(tok.is_empty())
	var res := l.transfer(2, 9, tok, 2000.0)
	assert_true(res["ok"])
	assert_true(l.has_player(9))
	assert_false(l.has_player(2))

func test_snapshot_roundtrip():
	var l := _make_lobby()
	l.set_ready(1, true)
	var snap := LobbyLifecycle.snapshot_of(l)
	var l2 := LobbyState.new()
	LobbyLifecycle.apply_snapshot_to(l2, snap)
	assert_eq(l2.players.size(), 2)
	assert_true(l2.ready_of(1))

func test_next_host_id():
	var l := _make_lobby()
	assert_eq(l.next_host_id, 2)

func test_coop_vs_ai_assigns_both_humans_to_shared_side():
	var l := _make_lobby()
	assert_true(l.update_settings(1, {"coop_vs_ai": true}))
	assert_true(l.is_coop())
	assert_eq(l.team_of(1), 0)
	assert_eq(l.team_of(2), 0)
	l.set_ready(1, true)
	l.set_ready(2, true)
	assert_true(l.can_start(1)["ok"])

func test_coop_rejects_third_human_and_restores_teams_when_disabled():
	var l := _make_lobby()
	assert_true(l.update_settings(1, {"coop_vs_ai": true}))
	l.add_player(3, "Third", "9.9.9.9")
	l.set_ready(1, true)
	l.set_ready(2, true)
	l.set_ready(3, true)
	assert_false(l.can_start(1)["ok"])
	assert_true(l.update_settings(1, {"coop_vs_ai": false}))
	assert_eq(l.team_of(1), 0)
	assert_eq(l.team_of(2), 1)
	assert_eq(l.team_of(3), 0)

func test_coop_settings_survive_snapshot_roundtrip():
	var l := _make_lobby()
	assert_true(l.update_settings(1, {
		"coop_vs_ai": true, "human_faction": 2, "ai_difficulty": 2, "ai_faction": 3,
	}))
	var l2 := LobbyState.new()
	assert_true(LobbyLifecycle.apply_snapshot_to(l2, LobbyLifecycle.snapshot_of(l)))
	assert_true(l2.is_coop())
	assert_eq(l2.setting("human_faction"), 2)
	assert_eq(l2.setting("ai_difficulty"), 2)
	assert_eq(l2.setting("ai_faction"), 3)

func test_sweep_detailed_reports_empty_team_for_ai_takeover():
	var l := _make_lobby()
	LobbyLifecycle.mark_disconnected(l, 2, 1000.0)
	var detailed := LobbyLifecycle.sweep_detailed(l, 1000.0 + 40000.0)
	assert_eq(detailed.size(), 1)
	assert_eq(int(detailed[0]["peer_id"]), 2)
	assert_eq(int(detailed[0]["team"]), 1)
	assert_true(bool(detailed[0]["team_empty"]), "solo team 1 should be empty after drop")

	var coop := _make_lobby()
	assert_true(coop.update_settings(1, {"coop_vs_ai": true}))
	LobbyLifecycle.mark_disconnected(coop, 2, 1000.0)
	var coop_det := LobbyLifecycle.sweep_detailed(coop, 1000.0 + 40000.0)
	assert_eq(coop_det.size(), 1)
	assert_false(bool(coop_det[0]["team_empty"]), "co-op team 0 still has connected host")