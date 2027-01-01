# scripts/game/lobby_rpc.gd
class_name LobbyRpc
extends RefCounted

const LobbyLifecycleRef := preload("res://scripts/core/lobby_lifecycle.gd")
const RtcTransportRef := preload("res://scripts/game/rtc_transport.gd")

## Peer lifecycle + watchdog/reconnect handling extracted from
## NetworkManager: SceneMultiplayer signal handlers, host migration,
## hello timeouts, grace sweeping and the per-frame process tick.
## Statics take the owning NetworkManager (duck-typed); the autoload
## keeps thin stubs so its signal hookups and RPC surface are unchanged.

static func on_peer_connected(nm, id: int) -> void:
	if nm.state == nm.State.HOSTING:
		nm._pending_hello[id] = nm._now() + nm.HELLO_TIMEOUT_MS
		nm.peer_status.emit(id, "connecting")

static func on_peer_disconnected(nm, id: int) -> void:
	if nm.state != nm.State.HOSTING:
		return
	nm._pending_hello.erase(id)
	nm._match_ready.erase(id)
	nm._rtc_remote_ready.erase(id)
	if nm.lobby.has_player(id):
		if nm.lobby.phase == LobbyState.Phase.LOBBY:
			nm.lobby.remove_player(id)
		else:
			LobbyLifecycleRef.mark_disconnected(nm.lobby, id, nm._now())
			nm.peer_status.emit(id, "dropped — grace period running")
		nm._schedule_sync()

static func on_connected_to_server(nm) -> void:
	nm.state = nm.State.HELLO_WAIT
	nm._handshake_deadline_ms = nm._now() + nm.HELLO_TIMEOUT_MS
	nm._cli_hello.rpc_id(
		1, NetSecurity.PROTOCOL_VERSION, nm.passcode, nm.my_name,
		nm._local_ip(), nm.resume_token, nm.resume_seat,
	)

static func on_connection_failed(nm) -> void:
	var was_reconnect: bool = nm._reconnect_deadline_ms > 0.0
	nm.leave()
	if was_reconnect:
		nm.server_left.emit("reconnect failed")
	else:
		nm.connection_failed.emit("connection failed")

static func on_server_disconnected(nm) -> void:
	if nm.state == nm.State.HOSTING:
		return
	var was_match: bool = nm.state == nm.State.MATCH or nm.lobby.phase == LobbyState.Phase.STARTING
	var was_reconnect: bool = nm._reconnect_deadline_ms > 0.0
	# Mid-match host loss: migrate to the elected successor over ENet. The
	# WebRTC transport cannot re-signal after promotion (documented limit).
	if was_match and not was_reconnect and not nm._rtc_promoted and not nm._reconnect_tried:
		begin_host_migration(nm)
		return
	nm.leave()
	if was_reconnect or was_match:
		nm.server_left.emit("connection to host lost")
	else:
		nm.server_left.emit("server closed")

# =====================================================================
# Reconnect grace & host migration (client side)
# =====================================================================

static func begin_host_migration(nm) -> void:
	nm._reconnect_tried = true
	var successor: int = nm.lobby.next_host_id
	var my_seat: int = nm.resume_seat
	if successor == my_seat or successor == nm._my_id():
		become_host_after_migration(nm)
		return
	var rec = nm.lobby.players.get(successor, null)
	var addr := str(rec["addr"]) if rec != null else ""
	if addr.is_empty() or not NetSecurity.is_valid_address(addr):
		nm.leave()
		nm.server_left.emit("host lost — successor unreachable")
		return
	nm.host_address = addr
	nm._reconnect_at_ms = nm._now() + nm.RECONNECT_DELAY_MS + randf() * 1500.0
	nm._reconnect_deadline_ms = nm._now() + nm.RECONNECT_TIMEOUT_MS
	nm.state = nm.State.CONNECTING
	nm.peer_status.emit(successor, "host lost — migrating to %s" % NetSecurity.mask_address(addr))

## The elected successor re-hosts on the same port with the same nm.lobby.
static func become_host_after_migration(nm) -> void:
	var old_seat: int = nm.resume_seat
	var old_token: String = nm.resume_token
	var old_passcode: String = nm.passcode
	var old_name: String = nm.my_name
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_server(nm.host_port, NetSecurity.MAX_PLAYERS)
	if err != OK:
		nm.leave()
		nm.server_left.emit("host migration failed (port busy)")
		return
	nm.multiplayer.multiplayer_peer = peer
	nm.passcode = old_passcode
	nm.my_name = old_name
	nm.state = nm.State.HOSTING
	var migrated := LobbyLifecycleRef.migrate_to(nm.lobby, old_seat, old_token, nm._now())
	if not migrated["ok"]:
		nm.lobby.reset()
		nm.lobby.add_player(1, nm.my_name, nm._local_ip())
	nm.resume_seat = 1
	if nm.lobby.has_player(1):
		nm.resume_token = str(nm.lobby.players[1]["token"])
	nm._handshake_deadline_ms = -1.0
	nm._reconnect_at_ms = -1.0
	nm._reconnect_deadline_ms = -1.0
	nm.peer_status.emit(1, "you are now the host")
	nm._schedule_sync()

# =====================================================================
# Per-frame watchdogs
# =====================================================================

static func process_frame(nm, _delta: float) -> void:
	var now: float = nm._now()
	if nm.state == nm.State.HOSTING:
		host_watchdog(nm, now)
	elif nm.state == nm.State.CONNECTING and nm._reconnect_at_ms > 0.0 and now >= nm._reconnect_at_ms:
		nm._reconnect_at_ms = -1.0
		attempt_reconnect(nm)
	if nm._handshake_deadline_ms > 0.0 and now > nm._handshake_deadline_ms:
		nm._handshake_deadline_ms = -1.0
		var was_reconnect: bool = nm._reconnect_tried
		nm.leave()
		if was_reconnect:
			nm.server_left.emit("reconnect handshake timeout")
		else:
			nm.connection_failed.emit("handshake timeout")
	if nm._pure_begin_at_ms > 0.0 and now >= nm._pure_begin_at_ms:
		nm._pure_begin_at_ms = -1.0
		nm._srv_begin_match.rpc()
	if nm._rtc != null:
		RtcTransportRef.rtc_poll(nm, now)

static func host_watchdog(nm, now: float) -> void:
	if nm._dedicated_expected > 0 and int(nm.lobby.phase) == int(LobbyState.Phase.LOBBY):
		var connected: Array = nm.lobby.connected_ids()
		if connected.size() >= nm._dedicated_expected:
			var all_ready := true
			for pid in connected:
				if not nm.lobby.ready_of(int(pid)):
					all_ready = false
					break
			if all_ready:
				nm.request_start()
	for pid in nm._pending_hello.keys():
		if now > float(nm._pending_hello[pid]):
			nm._pending_hello.erase(pid)
			nm._kick_peer(int(pid), "hello timeout")
	if nm.lobby.phase == LobbyState.Phase.IN_MATCH:
		if now - nm._last_sweep_ms >= nm.SWEEP_INTERVAL_MS:
			nm._last_sweep_ms = now
			var expired_recs: Array = LobbyLifecycleRef.sweep_detailed(nm.lobby, now)
			LobbyLifecycleRef.handle_expired_peers(nm, nm.lobby, expired_recs)
			if not expired_recs.is_empty() or nm.lobby.changed.get_connections().size() > 0:
				nm._schedule_sync()

## Process expired peers after disconnect grace ends; hands empty human teams
## over to the skirmish AI so the match continues cleanly without stalling.

static func attempt_reconnect(nm) -> void:
	if nm._now() > nm._reconnect_deadline_ms:
		nm.leave()
		nm.server_left.emit("reconnect timed out")
		return
	if nm.join_game(nm.host_address, nm.host_port, nm.my_name, nm.passcode, nm.resume_token, nm.resume_seat) != OK:
		nm.leave()
		nm.server_left.emit("reconnect failed")
