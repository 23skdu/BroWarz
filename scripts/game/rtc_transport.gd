# scripts/game/rtc_transport.gd
class_name RtcTransport
extends RefCounted

const WEBRTC_TIMEOUT_MS: float = 15000.0

const IceConfigRef := preload("res://scripts/core/ice_config.gd")
const ManualSignalRef := preload("res://scripts/core/manual_signal.gd")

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
