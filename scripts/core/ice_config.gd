# scripts/core/ice_config.gd
class_name IceConfig
extends RefCounted

## Pure STUN/TURN URL resolution for WebRTC: lobby-pinned URLs win when
## valid; otherwise the SettingsManager defaults (already validated by
## its getters) fill in. NetworkManager wraps these for its diagnostics
## and RTC peer setup.

static func resolve_urls(lobby_stun: String, lobby_turn: String, settings) -> Array[String]:
	var stun := lobby_stun
	if stun.is_empty() and settings != null:
		stun = String(settings.webrtc_stun_url())
	var turn := lobby_turn
	if turn.is_empty() and settings != null:
		turn = String(settings.webrtc_turn_url())
	var urls: Array[String] = []
	if NetSecurity.is_valid_ice_url(stun):
		urls.append(stun.strip_edges())
	if NetSecurity.is_valid_ice_url(turn):
		urls.append(turn.strip_edges())
	return urls

static func build_config(lobby_stun: String, lobby_turn: String, settings) -> Dictionary:
	var urls: Array[String] = resolve_urls(lobby_stun, lobby_turn, settings)
	if urls.is_empty():
		return {}
	return {"iceServers": [{"urls": urls}]}

## Full diagnostics payload for the lobby ICE panel.
static func diagnostics(lobby, settings, manual: bool, promoted: bool, failed: bool, peers: int) -> Dictionary:
	var resolved: Dictionary = resolve_display(
		String(lobby.setting("stun_url", "")), String(lobby.setting("turn_url", "")), settings)
	return {
		"transport": String(lobby.setting("transport", "enet")),
		"stun_url": String(resolved.get("stun_url", "")),
		"turn_url": String(resolved.get("turn_url", "")),
		"signaling": "Manual SDP copy/paste (2 players)" if manual else "ENet lobby relay (auto-fallback to ENet on ICE failure)",
		"promoted": promoted,
		"failed": failed,
		"peers": peers,
	}

static func resolve_display(lobby_stun: String, lobby_turn: String, settings) -> Dictionary:
	var stun := lobby_stun
	if stun.is_empty() and settings != null:
		stun = String(settings.webrtc_stun_url())
	var turn := lobby_turn
	if turn.is_empty() and settings != null:
		turn = String(settings.webrtc_turn_url())
	return {"stun_url": stun, "turn_url": turn}
