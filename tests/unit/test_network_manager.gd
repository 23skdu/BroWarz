# tests/unit/test_network_manager.gd
extends GutTest

## Unit coverage for NetworkManager's pure-ish validation pipeline
## (previously only touched indirectly through integration tests).
## Every test leaves the singleton lobby/session reset via after_each.

func after_each() -> void:
	NetworkManager.leave()
	GameManager.ai_enabled = false
	GameManager.ai_teams = []
	GameManager.start_single_player(AI.Difficulty.NORMAL, null, 0, 1, 2)

func _stage_four_player_lobby() -> void:
	NetworkManager.leave()
	assert_true(NetworkManager.lobby.update_settings(1, {"num_teams": 4}))
	for pid in [1, 2, 3, 4]:
		NetworkManager.lobby.add_player(pid, "P%d" % pid, "1.2.3.%d" % pid)

func test_validate_hello_payload_paths():
	NetworkManager.leave()
	NetworkManager.passcode = "secret"
	var ok: Dictionary = NetworkManager.validate_hello_payload(
		NetSecurity.PROTOCOL_VERSION, "secret", "Commander", "1.2.3.4", "", 0)
	assert_true(bool(ok["ok"]))
	assert_eq(String(ok.get("name", "")), "Commander")
	# Wrong passcode / protocol / address all fail closed.
	assert_false(bool(NetworkManager.validate_hello_payload(
		NetSecurity.PROTOCOL_VERSION, "wrong", "Commander", "1.2.3.4", "", 0)["ok"]))
	assert_false(bool(NetworkManager.validate_hello_payload(
		999, "secret", "Commander", "1.2.3.4", "", 0)["ok"]))
	assert_false(bool(NetworkManager.validate_hello_payload(
		NetSecurity.PROTOCOL_VERSION, "secret", "Commander", "bad/address", "", 0)["ok"]))
	NetworkManager.passcode = ""

func test_validate_hello_payload_resume_token():
	NetworkManager.leave()
	NetworkManager.lobby.add_player(1, "Host", "1.2.3.4")
	NetworkManager.lobby.add_player(2, "Guest", "5.6.7.8")
	var token: String = str(NetworkManager.lobby.players[2]["token"])
	assert_false(token.is_empty())
	var ok: Dictionary = NetworkManager.validate_hello_payload(
		NetSecurity.PROTOCOL_VERSION, "", "Guest", "5.6.7.8", token, 2)
	assert_true(bool(ok["ok"]))
	# Forged token and unknown seat are rejected.
	assert_false(bool(NetworkManager.validate_hello_payload(
		NetSecurity.PROTOCOL_VERSION, "", "Guest", "5.6.7.8", "forged-token", 2)["ok"]))
	assert_false(bool(NetworkManager.validate_hello_payload(
		NetSecurity.PROTOCOL_VERSION, "", "Guest", "5.6.7.8", token, 99)["ok"]))

func test_prepare_inbound_command_pipeline():
	_stage_four_player_lobby()
	# Team is overwritten from the sender's lobby seat (sender 3 -> team 2);
	# the payload's claimed team is ignored.
	var clean: Dictionary = NetworkManager.prepare_inbound_command(3, {
		"type": "diplomacy", "seq": 7, "team": 0, "action": "propose", "target_team": 3,
	}, 1000.0)
	assert_eq(int(clean.get("team", -1)), 2)
	assert_eq(int(clean.get("seq", -1)), 7)
	# Anti-replay: a lower seq from the same sender is dropped.
	var replayed: Dictionary = NetworkManager.prepare_inbound_command(3, {
		"type": "diplomacy", "seq": 3, "action": "propose", "target_team": 3,
	}, 1001.0)
	assert_true(replayed.is_empty())
	# Unknown sender and unknown command types fail closed.
	assert_true(NetworkManager.prepare_inbound_command(99, {
		"type": "ping", "seq": 1, "target_x": 1.0, "target_y": 1.0,
	}, 1002.0).is_empty())
	assert_true(NetworkManager.prepare_inbound_command(2, {
		"type": "launch_missiles", "seq": 1,
	}, 1003.0).is_empty())
	assert_false(NetworkManager.sender_is_banned(2))

func test_handle_expired_peers_ai_takeover():
	_stage_four_player_lobby()
	GameManager.teams = [0, 1, 2, 3]
	GameManager.ai_enabled = false
	GameManager.ai_teams = []
	var taken: Array = LobbyLifecycle.handle_expired_peers(NetworkManager, NetworkManager.lobby, [
		{"peer_id": 3, "team": 2, "team_empty": true},
		{"peer_id": 2, "team": 1, "team_empty": false},
		"garbage",
	])
	assert_eq(taken, [2])
	assert_true(GameManager.is_ai_team(2))
	assert_false(GameManager.is_ai_team(1))

func test_webrtc_ice_config_sources():
	NetworkManager.leave()
	NetworkManager.lobby.add_player(1, "Host", "1.2.3.4")
	# Default STUN from SettingsManager flows into the ICE config.
	var cfg: Dictionary = IceConfig.build_config(String(NetworkManager.lobby.setting("stun_url", "")), String(NetworkManager.lobby.setting("turn_url", "")), SettingsManager)
	assert_true(cfg.has("iceServers"))
	var urls: Array = (cfg["iceServers"] as Array)[0].get("urls", [])
	assert_gt(urls.size(), 0)
	# A lobby-pinned valid STUN wins over the default.
	assert_true(NetworkManager.lobby.update_settings(1, {"stun_url": "stun:stun.example.org:3478"}))
	var cfg2: Dictionary = IceConfig.build_config(String(NetworkManager.lobby.setting("stun_url", "")), String(NetworkManager.lobby.setting("turn_url", "")), SettingsManager)
	var urls2: Array = (cfg2["iceServers"] as Array)[0].get("urls", [])
	assert_true(urls2.has("stun:stun.example.org:3478"))
