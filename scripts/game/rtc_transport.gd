# scripts/game/rtc_transport.gd
class_name RtcTransport
extends RefCounted

const WEBRTC_TIMEOUT_MS: float = 15000.0

const IceConfigRef := preload("res://scripts/core/ice_config.gd")
const ManualSignalRef := preload("res://scripts/core/manual_signal.gd")
const LobbyLifecycleRef := preload("res://scripts/core/lobby_lifecycle.gd")

## WebRTC transport operations extracted from NetworkManager: peer
## creation, SDP/ICE routing (relay or manual queue), polling,
## promotion to the RTC multiplayer peer, and give-up/discard. Statics
## take the owning NetworkManager (duck-typed) for live session state;
## RPC entry points themselves stay on the autoload.



static func begin_webrtc_host(nm) -> void:
	nm._rtc = WebRTCMultiplayerPeer.new()
	if nm._rtc.create_server() != OK:
		webrtc_give_up(nm)
		return
	for pid in nm.lobby.connected_ids():
		if pid == 1:
			continue
		rtc_add_conn(nm, pid)
	nm._rtc_deadline_ms = nm._now() + WEBRTC_TIMEOUT_MS
	if nm._is_manual_rtc() and nm.lobby.connected_ids().size() != 2:
		# Copy/paste signaling is a 2-peer mesh only; degrade to ENet.
		webrtc_give_up(nm)

static func begin_webrtc_client(nm) -> void:
	nm._rtc = WebRTCMultiplayerPeer.new()
	if nm._rtc.create_client(nm._my_id()) != OK:
		webrtc_give_up(nm)
		return
	rtc_add_conn(nm, 1)
	nm._rtc_deadline_ms = nm._now() + WEBRTC_TIMEOUT_MS
	if nm._is_manual_rtc() and nm.lobby.connected_ids().size() != 2:
		webrtc_give_up(nm)

static func rtc_add_conn(nm, pid: int) -> void:
	var conn := WebRTCPeerConnection.new()
	var cfg: Dictionary = IceConfigRef.build_config(String(nm.lobby.setting("stun_url", "")), String(nm.lobby.setting("turn_url", "")), SettingsManager if is_instance_valid(SettingsManager) else null)
	if not cfg.is_empty():
		conn.initialize(cfg)
	conn.session_description_created.connect(Callable(nm, "_on_rtc_sdp").bind(pid))
	conn.ice_candidate_created.connect(Callable(nm, "_on_rtc_ice").bind(pid))
	nm._rtc.add_peer(conn, pid)
	nm._rtc_conns[pid] = conn
	# The lower peer id initiates the offer (host = 1 always offers).
	if nm._my_id() < pid:
		conn.create_offer()

static func on_rtc_sdp(nm, type: String, sdp: String, pid: int) -> void:
	if nm._rtc == null or not nm._rtc_conns.has(pid):
		return
	var conn: WebRTCPeerConnection = nm._rtc_conns[pid]
	conn.set_local_description(type, sdp)
	if nm._is_manual_rtc():
		nm._manual_queue(pid, "desc", {"type": type, "sdp": sdp})
	elif nm._i_am_server():
		nm._srv_rtc.rpc_id(pid, 1, "desc", {"type": type, "sdp": sdp})
	else:
		nm._cli_rtc.rpc_id(1, "desc", pid, {"type": type, "sdp": sdp})

static func on_rtc_ice(nm, media: String, index: int, sdp_name: String, pid: int) -> void:
	if nm._rtc == null or not nm._rtc_conns.has(pid):
		return
	var payload := {"media": media, "index": index, "name": sdp_name}
	if nm._is_manual_rtc():
		nm._manual_queue(pid, "ice", payload)
	elif nm._i_am_server():
		nm._srv_rtc.rpc_id(pid, 1, "ice", payload)
	else:
		nm._cli_rtc.rpc_id(1, "ice", pid, payload)

static func handle_rtc_signal(nm, from_id: int, kind: String, payload: Dictionary) -> void:
	if nm._rtc == null or not nm._rtc_conns.has(from_id):
		return
	var conn: WebRTCPeerConnection = nm._rtc_conns[from_id]
	if not ManualSignalRef.payload_ok(kind, payload):
		return
	match kind:
		"desc":
			conn.set_remote_description(str(payload.get("type", "")), str(payload.get("sdp", "")))
		"ice":
			conn.add_ice_candidate(str(payload.get("media", "")), int(payload.get("index", -1)), str(payload.get("name", "")))

static func rtc_poll(nm, now: float) -> void:
	if nm._rtc == null:
		return
	nm._rtc.poll()
	for pid in nm._rtc_conns.keys():
		var conn: WebRTCPeerConnection = nm._rtc_conns[pid]
		var st := conn.get_connection_state()
		if st == WebRTCPeerConnection.STATE_FAILED:
			webrtc_give_up(nm)
			return
	if (nm._manual_pure_host or nm._manual_pure_guest) and not nm._rtc_promoted and all_rtc_connected(nm):
		promote_rtc(nm)
		if nm._manual_pure_host:
			nm._finish_start_pure()
		return
	if not nm._rtc_ready_reported and all_rtc_connected(nm):
		nm._rtc_ready_reported = true
		if nm._i_am_server():
			nm._rtc_remote_ready[1] = true
			nm._if_all_ready_begin_webrtc_or_finish()
		else:
			nm._cli_rtc_ready.rpc_id(1)
	if now > nm._rtc_deadline_ms:
		webrtc_give_up(nm)

static func all_rtc_connected(nm) -> bool:
	if nm._rtc == null or nm._rtc_conns.is_empty():
		return false
	for pid in nm._rtc_conns.keys():
		var conn: WebRTCPeerConnection = nm._rtc_conns[pid]
		if conn.get_connection_state() != WebRTCPeerConnection.STATE_CONNECTED:
			return false
	return true

static func webrtc_give_up(nm) -> void:
	# Degrade gracefully: the match runs on ENet instead.
	if nm._rtc == null:
		return
	discard_rtc(nm)
	if nm._manual_pure_host or nm._manual_pure_guest:
		# Pure manual has no ENet fallback transport to degrade to.
		nm._manual_pure_host = false
		nm._manual_pure_guest = false
		nm._pure_begin_at_ms = -1.0
		print("[BroWarz] Manual WebRTC timed out/failed; exchange fresh signal lines to retry.")
		return
	if nm._i_am_server():
		nm._srv_rtc_abort.rpc()
		if nm.lobby.phase == LobbyState.Phase.STARTING:
			nm._finish_start()
	else:
		nm._cli_rtc_abort.rpc_id(1)

static func promote_rtc(nm) -> void:
	if nm._rtc == null:
		return
	nm._old_enet_peer = nm.multiplayer.multiplayer_peer
	nm.multiplayer.multiplayer_peer = nm._rtc
	nm._rtc = null
	nm._rtc_conns.clear()
	nm._rtc_promoted = true
	if nm._old_enet_peer != null:
		nm._old_enet_peer.close()
	nm._old_enet_peer = null

static func discard_rtc(nm) -> void:
	if nm._rtc == null:
		return
	for pid in nm._rtc_conns.keys():
		var conn: WebRTCPeerConnection = nm._rtc_conns[pid]
		conn.close()
	nm._rtc_conns.clear()
	nm._rtc.close()
	nm._rtc = null
	nm._rtc_ready_reported = false
	nm._rtc_remote_ready.clear()
	nm._rtc_deadline_ms = -1.0
	nm._rtc_failed = true

static func close_rtc(nm) -> void:
	nm._rtc_failed = false
	discard_rtc(nm)
	nm._rtc_failed = false

# =====================================================================
# Delivery helpers
# =====================================================================

## Manual copy/paste signaling moved from NetworkManager (F39).

static func manual_queue(nm, to_id: int, kind: String, payload: Dictionary) -> void:
	nm._manual_outbox.append(ManualSignalRef.encode(
		nm._manual_guest_id if nm._manual_pure_guest else nm._my_id(), to_id, kind, payload))
	nm.manual_signal_available.emit()

## Drain queued manual-signaling lines for the user to copy out.
static func manual_signal_take(nm) -> String:
	if nm._manual_outbox.is_empty():
		return ""
	var out := "\n".join(nm._manual_outbox)
	nm._manual_outbox.clear()
	return out

## Apply pasted manual-signaling text. Fail-closed per line: version,
## addressing (to == me, from != me), kind whitelist and the existing
## _handle_rtc_signal payload caps all must pass. Returns true when at
## least one line was applied to a live RTC connection.
static func manual_signal_apply(nm, text: String) -> bool:
	if text.strip_edges().is_empty() or text.length() > 262144:
		return false
	var applied := false
	for raw_line in text.split("\n"):
		var line := raw_line.strip_edges()
		if line.is_empty():
			continue
		var d: Dictionary = ManualSignalRef.decode(line)
		if d.is_empty():
			continue
		var kind_early := str(d.get("kind", ""))
		var expected_to: int = nm._manual_guest_id if nm._manual_pure_guest else nm._my_id()
		if kind_early == "snapshot" and not nm._manual_pure_guest:
			expected_to = int(d.get("to", -1))
		if int(d.get("to", -1)) != expected_to:
			continue
		var from_id := int(d.get("from", 0))
		var self_id: int = nm._manual_guest_id if nm._manual_pure_guest else expected_to
		if from_id <= 0 or from_id == self_id:
			continue
		var kind := str(d.get("kind", ""))
		if kind not in ["desc", "ice", "snapshot"]:
			continue
		var payload = d.get("payload", {})
		if not (payload is Dictionary):
			continue
		if kind == "snapshot":
			# Pure-manual bootstrap: adopt the host nm.lobby snapshot and
			# bring up our RTC client half (offer lines follow in-band).
			if nm._manual_pure_guest or nm._rtc != null:
				continue
			var snap = payload.get("lobby", {})
			if not (snap is Dictionary) or not LobbyLifecycleRef.apply_snapshot_to(nm.lobby, snap):
				continue
			nm._manual_pure_guest = true
			nm._manual_guest_id = int(d.get("to", 2))
			nm._rtc = WebRTCMultiplayerPeer.new()
			if nm._rtc.create_client(int(d.get("to", 2))) != OK:
				nm._manual_pure_guest = false
				nm._rtc = null
				continue
			rtc_add_conn(nm, 1)
			nm._rtc_deadline_ms = nm._now() + WEBRTC_TIMEOUT_MS
			applied = true
			continue
		if nm._rtc == null or not nm._rtc_conns.has(from_id):
			continue
		handle_rtc_signal(nm, from_id, kind, payload)
		applied = true
	return applied

## Start a pure manual WebRTC host (no ENet listener): pre-seats the
## single Guest, starts the nm.lobby, queues the snapshot line, then the
## RTC offer. The other player pastes the queued lines into their
## manual panel; their reply lines come back the same way.
static func start_manual_host(nm, pname: String = "Host") -> Error:
	nm.leave()
	nm.my_name = pname
	nm.lobby.add_player(1, pname, "manual")
	nm.lobby.add_player(2, "Guest", "manual")
	nm.lobby.update_settings(1, {"transport": "webrtc_manual", "num_teams": 2})
	nm.lobby.set_ready(1, true)
	nm.lobby.set_ready(2, true)
	var seed_value: int = int(Crypto.new().generate_random_bytes(4).decode_u32(0))
	var started: Dictionary = nm.lobby.start(1, seed_value)
	if not bool(started.get("ok", false)):
		return ERR_INVALID_DATA
	nm._manual_pure_host = true
	manual_queue(nm, 2, "snapshot", {"lobby": LobbyLifecycleRef.snapshot_of(nm.lobby)})
	nm._rtc = WebRTCMultiplayerPeer.new()
	var err: Error = nm._rtc.create_server()
	if err != OK:
		nm._manual_pure_host = false
		nm._rtc = null
		return err
	nm._rtc_deadline_ms = nm._now() + WEBRTC_TIMEOUT_MS
	rtc_add_conn(nm, 2)
	nm.state = nm.State.HOSTING
	print("[BroWarz] Manual WebRTC host up: copy the signal lines from the nm.lobby panel to your guest.")
	return OK
