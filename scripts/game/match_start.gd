# scripts/game/match_start.gd
class_name MatchStart
extends RefCounted

## Match-start sequencing extracted from NetworkManager: lobby-phase
## staging, WebRTC readiness gating, and match entry (shared by the
## ENet-relayed and pure-manual flows). Statics take the owning
## NetworkManager (duck-typed) for session state.



static func on_match_starting(nm) -> void:
	stage_from_lobby(nm)
	if not nm.is_host():
		_cli_match_ready.rpc_id(1)

## Copy host-pinned match settings into GameManager (single source of truth).

static func stage_from_lobby(nm) -> void:
	nm._stage_match_settings()
	if (
		nm.lobby.phase == LobbyState.Phase.STARTING
		and nm._wants_rtc()
		and not nm.is_host() and nm._rtc == null and not nm._rtc_failed and not nm._rtc_promoted
	):
		RtcTransportRef.begin_webrtc_client(nm)

static func if_all_ready(nm) -> void:
	if nm.state != State.HOSTING or nm.lobby.phase != LobbyState.Phase.STARTING:
		return
	for pid in nm.lobby.connected_ids():
		if not nm._match_ready.has(pid):
			return
	if nm._wants_rtc():
		if nm._rtc == null and not nm._rtc_failed:
			RtcTransportRef.begin_webrtc_host(nm)
			return
		if not nm._rtc_failed and not RtcTransportRef.all_rtc_connected(nm):
			return
		if nm._rtc != null:
			if nm._has_peer():
				nm._srv_promote.rpc()
			RtcTransportRef.promote_rtc(nm)
	finish_start(nm)

static func finish_start(nm) -> void:
	if not nm._i_am_server() or nm.lobby.phase != LobbyState.Phase.STARTING:
		return
	nm.lobby.mark_in_match()
	nm.state = State.MATCH
	nm._schedule_sync()
	nm._stage_match_settings()
	if nm._has_peer():
		_srv_begin_match.rpc()
	enter_match(nm)

static func enter_match(nm) -> void:
	nm.state = State.MATCH
	if nm.lobby.host_id == _my_id() and nm._i_am_server():
		nm._schedule_sync()
	if not nm._has_game():
		SceneManager.goto_scene("res://scenes/game.tscn")

## Host-pinned alliance graph forwarded to the match. FFA remains empty;
## paired sides group teams 0+2 and 1+3 when four teams are in play.

static func finish_start_pure(nm) -> bool:
	if not nm._manual_pure_host or int(nm.lobby.phase) != int(LobbyState.Phase.STARTING):
		return false
	nm.lobby.mark_in_match()
	nm.state = State.MATCH
	nm._stage_match_settings()
	nm._pure_begin_at_ms = nm._now() + 500.0
	enter_match(nm)
	return true
