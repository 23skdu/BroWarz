# scripts/core/dedicated_args.gd
class_name DedicatedArgs
extends RefCounted

## Pure parsing for `--dedicated [--port N] [--players N]` launch flags
## (both `--flag value` and `--flag=value` forms).

static func parse(args: Array) -> Dictionary:
	var result := {"enabled": false, "port": 7777, "players": 0}
	var i := 0
	while i < args.size():
		var arg := str(args[i])
		if arg == "--dedicated":
			result["enabled"] = true
		elif arg.begins_with("--port="):
			result["port"] = clampi(int(arg.substr(7)), 1, 65535)
		elif arg == "--port" and i + 1 < args.size():
			i += 1
			result["port"] = clampi(int(str(args[i])), 1, 65535)
		elif arg.begins_with("--players="):
			result["players"] = clampi(int(arg.substr(10)), 0, NetSecurity.MAX_PLAYERS)
		elif arg == "--players" and i + 1 < args.size():
			i += 1
			result["players"] = clampi(int(str(args[i])), 0, NetSecurity.MAX_PLAYERS)
		i += 1
	return result
