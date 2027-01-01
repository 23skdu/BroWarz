# tests/unit/test_network_cores.gd
extends GutTest

## Coverage for the pure core modules extracted from NetworkManager:
## ManualSignal codec/caps, IceConfig URL resolution, DedicatedArgs
## parsing, and LobbyStaging team/alliance derivation.

func test_manual_signal_codec_roundtrip():
	var line: String = ManualSignal.encode(2, 1, "ice", {"media": "audio", "index": 0, "name": "cand"})
	var decoded: Dictionary = ManualSignal.decode(line)
	assert_eq(int(decoded.get("from", 0)), 2)
	assert_eq(int(decoded.get("to", 0)), 1)
	assert_eq(String(decoded.get("kind", "")), "ice")
	assert_true(ManualSignal.payload_ok("ice", decoded.get("payload", {})))

func test_manual_signal_rejects_malformed():
	assert_true(ManualSignal.decode("not json").is_empty())
	assert_true(ManualSignal.decode("[1,2]").is_empty())
	assert_true(ManualSignal.decode('{"v":2,"from":1,"to":2,"kind":"ice","payload":{}}').is_empty())
	assert_true(ManualSignal.decode('{"v":1,"from":1,"to":2,"kind":"bogus","payload":{}}').is_empty())
	assert_true(ManualSignal.decode('{"v":1,"from":0,"to":2,"kind":"ice","payload":{}}').is_empty())
	assert_true(ManualSignal.decode('{"v":1,"from":1,"to":2,"kind":"ice","payload":[]}').is_empty())

func test_manual_signal_payload_caps():
	assert_true(ManualSignal.payload_ok("desc", {"type": "offer", "sdp": "v=0"}))
	assert_false(ManualSignal.payload_ok("desc", {"type": "pranswer", "sdp": "v=0"}))
	assert_false(ManualSignal.payload_ok("desc", {"type": "offer", "sdp": "x".repeat(70000)}))
	assert_false(ManualSignal.payload_ok("ice", {"media": "a".repeat(40), "index": 0, "name": "c"}))
	assert_false(ManualSignal.payload_ok("ice", {"media": "a", "index": -1, "name": "c"}))
	assert_false(ManualSignal.payload_ok("snapshot", {}))

func test_ice_config_resolution():
	# Lobby-pinned valid URLs win; invalid ones are dropped.
	var urls: Array = IceConfig.resolve_urls("stun:stun.example.org:3478", "http://bad", null)
	assert_eq(urls, ["stun:stun.example.org:3478"])
	assert_eq(IceConfig.build_config("bad", "also-bad", null), {})
	var display: Dictionary = IceConfig.resolve_display("stun:a.example.org:3478", "", null)
	assert_eq(String(display["stun_url"]), "stun:a.example.org:3478")

func test_dedicated_args_parse():
	var parsed: Dictionary = DedicatedArgs.parse(["--dedicated", "--port=7778", "--players", "3"])
	assert_true(bool(parsed["enabled"]))
	assert_eq(int(parsed["port"]), 7778)
	assert_eq(int(parsed["players"]), 3)
	var clamped: Dictionary = DedicatedArgs.parse(["--port", "0", "--players=99"])
	assert_eq(int(clamped["port"]), 1)
	assert_eq(int(clamped["players"]), NetSecurity.MAX_PLAYERS)
	assert_false(bool(DedicatedArgs.parse([])["enabled"]))

func test_lobby_staging_teams_and_alliances():
	var lobby := LobbyState.new()
	lobby.add_player(1, "Host", "1.2.3.4")
	lobby.add_player(2, "Guest", "5.6.7.8")
	lobby.add_player(3, "Third", "9.9.9.9")
	# Excluding a seat removes its team when nobody else holds it:
	# p1/p3 share team 0, p2 alone holds team 1.
	assert_eq(LobbyStaging.net_teams(lobby, 2), [0])
	assert_eq(LobbyStaging.net_teams(lobby), [0, 1])
	assert_eq(LobbyStaging.net_alliances(lobby), {})
