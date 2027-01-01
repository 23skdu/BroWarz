# tests/unit/test_net_security.gd
extends GutTest

func test_sanitize_name_valid():
	assert_eq(NetSecurity.sanitize_name("Alice-01"), "Alice-01")

func test_sanitize_name_strips_bad_chars():
	assert_eq(NetSecurity.sanitize_name("A!l#i%c^e"), "Alice")

func test_sanitize_name_too_short():
	assert_eq(NetSecurity.sanitize_name("A"), "")

func test_is_valid_address_ipv4():
	assert_true(NetSecurity.is_valid_address("192.168.1.10"))

func test_is_valid_address_rejects_slash():
	assert_false(NetSecurity.is_valid_address("1.2.3.4/evil"))

func test_mask_address_ipv4():
	assert_eq(NetSecurity.mask_address("192.168.1.10"), "192.168.1.*")

func test_constant_time_equal():
	assert_true(NetSecurity.constant_time_equal("secret", "secret"))
	assert_false(NetSecurity.constant_time_equal("secret", "Secret"))

func test_sanitize_settings_clamps():
	var out := NetSecurity.sanitize_settings({"map_type": 99, "num_teams": 1, "fog_of_war": true, "transport": "webrtc", "evil": 1})
	assert_eq(out["map_type"], 2)
	assert_eq(out["num_teams"], 2)
	assert_true(out["fog_of_war"])
	assert_eq(out["transport"], "webrtc")
	assert_false(out.has("evil"))
	var coop := NetSecurity.sanitize_settings({
		"coop_vs_ai": true, "human_faction": 99, "ai_difficulty": 7, "ai_faction": -4,
	})
	assert_true(coop["coop_vs_ai"])
	assert_eq(coop["human_faction"], 3)
	assert_eq(coop["ai_difficulty"], 2)
	assert_eq(coop["ai_faction"], 0)
	var npc_coop := NetSecurity.sanitize_settings({
		"coop_vs_ai": true, "human_faction": Faction.Id.VESPER, "ai_faction": Faction.Id.LUMEN,
	})
	assert_eq(npc_coop["human_faction"], 3, "human_faction must remain capped at 0..3")
	assert_eq(npc_coop["ai_faction"], Faction.Id.LUMEN, "ai_faction may select NPC factions 4..7")
	assert_eq(NetSecurity.sanitize_settings({"ai_faction": 99})["ai_faction"], 7)

func test_sanitize_command_move():
	var c := NetSecurity.sanitize_command({"type": "move", "seq": 5, "unit_ids": [1, 2], "target_x": 10.0, "target_y": 20.0, "attack_move": true})
	assert_false(c.is_empty())
	assert_eq(c["type"], "move")
	assert_eq(c["seq"], 5)

func test_sanitize_command_rejects_unknown_type():
	assert_true(NetSecurity.sanitize_command({"type": "hack", "seq": 1}).is_empty())

func test_new_token_length():
	assert_eq(NetSecurity.new_token(8).length(), 16)

func test_validate_hello_protocol_mismatch():
	var v := NetSecurity.validate_hello(999, "x", "Alice", "1.2.3.4", "")
	assert_false(v["ok"])
func test_sanitize_capture_and_demolish_commands():
	var cap := NetSecurity.sanitize_command({
		"type": "capture", "seq": 6, "unit_ids": [1, 2], "target_x": 32.0, "target_y": 48.0,
	})
	assert_false(cap.is_empty())
	assert_eq(cap["unit_ids"].size(), 2)
	assert_eq(cap["x"], 32.0)
	assert_eq(cap["y"], 48.0)
	assert_true(NetSecurity.sanitize_command({
		"type": "capture", "seq": 7, "unit_ids": [], "target_x": 32.0, "target_y": 48.0,
	}).is_empty())
	var demo := NetSecurity.sanitize_command({"type": "demolish", "seq": 8, "x": 20.0, "y": 30.0})
	assert_false(demo.is_empty())
	assert_eq(demo["x"], 20.0)
	assert_eq(demo["y"], 30.0)

func test_sanitize_sonar_buoy_command():
	var cmd := NetSecurity.sanitize_command({
		"type": "sonar_buoy", "seq": 13, "unit_ids": [7],
		"target_x": 240.0, "target_y": 480.0,
	})
	assert_false(cmd.is_empty())
	assert_eq(cmd["unit_ids"].size(), 1)
	assert_eq(cmd["x"], 240.0)
	assert_eq(cmd["y"], 480.0)
	assert_true(NetSecurity.sanitize_command({
		"type": "sonar_buoy", "seq": 14, "unit_ids": [],
		"target_x": 240.0, "target_y": 480.0,
	}).is_empty())
	assert_true(NetSecurity.sanitize_command({
		"type": "sonar_buoy", "seq": 15, "unit_ids": [7],
	}).is_empty())

func test_sanitize_diplomacy_command():
	var cmd := NetSecurity.sanitize_command({
		"type": "diplomacy", "seq": 9, "action": "propose", "target_team": 2,
	})
	assert_false(cmd.is_empty())
	assert_eq(cmd["action"], "propose")
	assert_eq(cmd["target_team"], 2)
	assert_true(NetSecurity.sanitize_command({
		"type": "diplomacy", "seq": 10, "action": "hack", "target_team": 2,
	}).is_empty())
	assert_true(NetSecurity.sanitize_command({
		"type": "diplomacy", "seq": 11, "action": "accept", "target_team": -1,
	}).is_empty())
	assert_true(NetSecurity.sanitize_command({
		"type": "diplomacy", "seq": 12, "action": "accept", "target_team": 0,
	}).has("target_team"))

func test_sanitize_patrol_guard_chat_surrender_and_ice_urls():
	var patrol := NetSecurity.sanitize_command({
		"type": "patrol", "seq": 20, "unit_ids": [3, 4], "target_x": 300.0, "target_y": 400.0,
	})
	assert_eq(patrol["type"], "patrol")
	assert_eq(patrol["target_x"], 300.0)
	var guard := NetSecurity.sanitize_command({
		"type": "guard", "seq": 21, "unit_ids": [5], "x": 150.0, "y": 250.0,
	})
	assert_eq(guard["type"], "guard")
	assert_eq(guard["target_y"], 250.0)
	var move_fmt := NetSecurity.sanitize_command({
		"type": "move", "seq": 22, "unit_ids": [5], "target_x": 100.0, "target_y": 100.0, "formation": 99,
	})
	assert_eq(int(move_fmt["formation"]), 3)
	var chat := NetSecurity.sanitize_command({
		"type": "chat", "seq": 23, "text": "  Hold the bridge!\n\t ", "scope": "team",
	})
	assert_eq(chat["text"], "Hold the bridge!")
	assert_eq(chat["scope"], "team")
	assert_true(NetSecurity.sanitize_command({"type": "chat", "seq": 24, "text": "   "}).is_empty())
	var surr := NetSecurity.sanitize_command({"type": "surrender", "seq": 25, "action": "propose"})
	assert_eq(surr["action"], "propose")
	assert_true(NetSecurity.sanitize_command({"type": "surrender", "seq": 26, "action": "nuke_all"}).is_empty())
	assert_true(NetSecurity.is_valid_ice_url("stun:stun.l.google.com:19302"))
	assert_true(NetSecurity.is_valid_ice_url("turns:relay.example.com:5349"))
	assert_false(NetSecurity.is_valid_ice_url("http://evil.invalid"))
	assert_false(NetSecurity.is_valid_ice_url("stun:bad host/path"))
	var manual_cfg := NetSecurity.sanitize_settings({"transport": "webrtc_manual"})
	assert_eq(manual_cfg.get("transport", ""), "webrtc_manual")
	var ice_cfg := NetSecurity.sanitize_settings({
		"stun_url": "stun:stun.example.org:3478",
		"turn_url": "http://rejected.invalid",
	})
	assert_eq(ice_cfg["stun_url"], "stun:stun.example.org:3478")
	assert_false(ice_cfg.has("turn_url"))

func test_sanitize_rally_cancel_queue_and_ping_commands():
	var rally := NetSecurity.sanitize_command({
		"type": "rally", "seq": 30, "x": 500.0, "y": 600.0, "rally_x": 700.0, "rally_y": 800.0,
	})
	assert_eq(rally["type"], "rally")
	assert_eq(rally["x"], 500.0)
	assert_eq(rally["rally_x"], 700.0)
	assert_false(bool(rally["reset"]))
	# Reset form needs no rally point; set form without one is rejected.
	var reset := NetSecurity.sanitize_command({
		"type": "rally", "seq": 31, "x": 500.0, "y": 600.0, "reset": true,
	})
	assert_true(bool(reset["reset"]))
	assert_true(NetSecurity.sanitize_command({
		"type": "rally", "seq": 32, "x": 500.0, "y": 600.0,
	}).is_empty())
	# Out-of-range rally coordinates are clamped, not trusted.
	var clamped := NetSecurity.sanitize_command({
		"type": "rally", "seq": 33, "x": 500.0, "y": 600.0, "rally_x": 99999.0, "rally_y": -50.0,
	})
	assert_eq(clamped["rally_x"], NetSecurity.MAX_COORD)
	assert_eq(clamped["rally_y"], 0.0)
	var cancel := NetSecurity.sanitize_command({
		"type": "cancel_queue", "seq": 34, "target_x": 500.0, "target_y": 600.0, "index": 999,
	})
	assert_eq(cancel["type"], "cancel_queue")
	assert_eq(int(cancel["index"]), 63)
	var cancel_last := NetSecurity.sanitize_command({
		"type": "cancel_queue", "seq": 35, "target_x": 500.0, "target_y": 600.0,
	})
	assert_eq(int(cancel_last["index"]), -1)
	var ping := NetSecurity.sanitize_command({
		"type": "ping", "seq": 36, "target_x": 123.0, "target_y": 456.0,
	})
	assert_eq(ping["type"], "ping")
	assert_eq(ping["x"], 123.0)
	assert_true(NetSecurity.sanitize_command({
		"type": "ping", "seq": 37, "target_x": 123.0,
	}).is_empty())
	var attack := NetSecurity.sanitize_command({
		"type": "attack", "seq": 38, "unit_ids": [7, 8], "target_x": 300.0, "target_y": 400.0,
	})
	assert_eq(attack["type"], "attack")
	assert_eq(attack["x"], 300.0)
	assert_true(NetSecurity.sanitize_command({
		"type": "attack", "seq": 39, "target_x": 300.0, "target_y": 400.0,
	}).is_empty())
	var stamped := NetSecurity.sanitize_command({
		"type": "ping", "seq": 43, "target_x": 10.0, "target_y": 20.0, "exec_tick": 1234,
	})
	assert_eq(int(stamped["exec_tick"]), 1234)
	var forged := NetSecurity.sanitize_command({
		"type": "ping", "seq": 44, "target_x": 10.0, "target_y": 20.0, "exec_tick": -99,
	})
	assert_eq(int(forged["exec_tick"]), -1)
	var queued_move := NetSecurity.sanitize_command({
		"type": "move", "seq": 40, "unit_ids": [5], "target_x": 100.0, "target_y": 100.0, "queue": true,
	})
	assert_true(bool(queued_move["queue"]))
	var plain_move := NetSecurity.sanitize_command({
		"type": "move", "seq": 41, "unit_ids": [5], "target_x": 100.0, "target_y": 100.0, "queue": "yes",
	})
	assert_false(bool(plain_move["queue"]))
