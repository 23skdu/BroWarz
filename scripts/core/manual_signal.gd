# scripts/core/manual_signal.gd
class_name ManualSignal
extends RefCounted

## Pure codec + payload validation for manual WebRTC signaling lines
## (one JSON object per line: {v, from, to, kind, payload}). NetworkManager
## owns transport state and addressing; this module owns the wire format
## and the desc/ice payload caps previously inline in _handle_rtc_signal.

const VERSION: int = 1
const KINDS: Array[String] = ["desc", "ice", "snapshot"]

static func encode(from_id: int, to_id: int, kind: String, payload: Dictionary) -> String:
	return JSON.stringify({
		"v": VERSION, "from": from_id, "to": to_id, "kind": kind, "payload": payload,
	})

## Parse + envelope-validate one line. Returns {} on any malformation
## (bad JSON, wrong version, unknown kind, non-object payload, missing
## addressing) — callers treat {} as "skip this line".
static func decode(line: String) -> Dictionary:
	var json := JSON.new()
	if json.parse(line) != OK:
		return {}
	if not (json.data is Dictionary):
		return {}
	var d: Dictionary = json.data
	if int(d.get("v", 0)) != VERSION:
		return {}
	var kind := str(d.get("kind", ""))
	if kind not in KINDS:
		return {}
	if int(d.get("from", 0)) <= 0 or int(d.get("to", 0)) <= 0:
		return {}
	if not (d.get("payload", {}) is Dictionary):
		return {}
	return d

## desc/ice payload caps (fail-closed), shared by the RPC relay path
## and manual pasting.
static func payload_ok(kind: String, payload: Dictionary) -> bool:
	match kind:
		"desc":
			var stype := str(payload.get("type", ""))
			if stype != "offer" and stype != "answer":
				return false
			return str(payload.get("sdp", "")).length() <= 65536
		"ice":
			var media := str(payload.get("media", ""))
			var idx := int(payload.get("index", -1))
			var cand := str(payload.get("name", ""))
			return media.length() <= 32 and cand.length() <= 4096 and idx >= 0
	return false
