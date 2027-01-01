# scripts/game/command_service.gd
class_name CommandService
extends RefCounted

## Command dispatch + replay recording extracted from game.gd:
## apply_command's type switch, world-target parsing, replay record
## encoding and replay-command decoding. Statics take the owning game
## scene (duck-typed) for the per-type handlers that stay game-side.



static func apply(game, cmd: Dictionary, internal: bool = false) -> bool:
	if GameManager.is_spectator and not internal:
		return false
	var ctype := String(cmd.get("type", ""))
	var team := int(cmd.get("team", GameManager.local_team))
	var ok := false
	match ctype:
		"train":
			ok = game._train_unit_for_team(team, String(cmd.get("id", "")))
		"build", "fortify":
			ok = game._build_structure_for_team(team, String(cmd.get("id", "")), cmd_world_target(cmd))
		"embark":
			ok = game._embark_units_for_team(team, game._command_units(team, cmd)) > 0
		"disembark":
			ok = game._disembark_units_for_team(team, game._command_units(team, cmd)) > 0
		"move":
			var target := cmd_world_target(cmd)
			var am := bool(cmd.get("attack_move", true))
			var units: Array = game._command_units(team, cmd)
			if not units.is_empty():
				var centroid := Vector2.ZERO
				var roles: Array[String] = []
				for u in units:
					centroid += (u as Node2D).global_position
					if u.stats != null:
						roles.append(AI.unit_role(u.stats.id, u.stats.unit_class, float(u.stats.range_px), bool(u.stats.stealth)))
					else:
						roles.append("infantry")
				centroid /= float(units.size())
				var style := int(cmd.get("formation", game.formation_style))
				var offsets := Formation.tactical_offsets(roles, target - centroid, style, 28.0)
				var queued := bool(cmd.get("queue", false))
				for i in range(units.size()):
					units[i].move_to(target + offsets[i], am, true, true, queued)
			ok = not units.is_empty()
		"patrol":
			var p_target := cmd_world_target(cmd)
			var p_units: Array = game._command_units(team, cmd)
			if p_target != Vector2.INF and not p_units.is_empty():
				var p_offsets := Formation.grid_offsets(p_units.size(), 28.0)
				var p_queued := bool(cmd.get("queue", false))
				for i in range(p_units.size()):
					if p_units[i].has_method("patrol_to"):
						p_units[i].patrol_to(p_target + p_offsets[i], p_queued)
					else:
						p_units[i].move_to(p_target + p_offsets[i], true)
				ok = true
		"guard":
			var g_target := cmd_world_target(cmd)
			var g_units: Array = game._command_units(team, cmd)
			if g_target != Vector2.INF and not g_units.is_empty():
				var g_offsets := Formation.grid_offsets(g_units.size(), 28.0)
				for i in range(g_units.size()):
					if g_units[i].has_method("guard_at"):
						g_units[i].guard_at(g_target + g_offsets[i])
					else:
						g_units[i].move_to(g_target + g_offsets[i], true)
				ok = true
		"hold", "stop":
			for u in game._command_units(team, cmd):
				u.stop_command()
				u.hold_position = (ctype == "hold")
			ok = true
		"tech":
			ok = game._research_node(team, String(cmd.get("id", "")))
		"attack":
			# Focus fire on the specific enemy at the target point (unit
			# first, then building); if it already moved/died, fall back
			# to an attack-move onto the point so the order is not lost.
			var a_pos := cmd_world_target(cmd)
			var a_units: Array = game._command_units(team, cmd)
			var a_target: Node2D = null
			if a_pos != Vector2.INF:
				var clicked_unit = game._unit_at(a_pos)
				if clicked_unit != null and not GameManager.is_allied(team, int(clicked_unit.team)):
					a_target = clicked_unit
				else:
					var clicked_bld: Node2D = game._building_at(a_pos)
					if clicked_bld != null and not GameManager.is_allied(team, int(clicked_bld.team)):
						a_target = clicked_bld
			if not a_units.is_empty():
				for u in a_units:
					if a_target != null and u.has_method("attack_specific"):
						u.attack_specific(a_target)
					else:
						u.move_to(a_pos, true)
				ok = true
		"capture":
			ok = game._capture_with_workers(team, game._command_units(team, cmd), cmd_world_target(cmd))
		"demolish":
			ok = game._demolish_building_for_team(team, cmd_world_target(cmd))
		"diplomacy":
			ok = game._apply_diplomacy(team, String(cmd.get("action", "")), int(cmd.get("target_team", -1)))
		"sonar_buoy":
			ok = game._deploy_sonar_buoys(team, game._command_units(team, cmd), cmd_world_target(cmd))
		"rally":
			var rally_pos := Vector2(float(cmd.get("rally_x", 0.0)), float(cmd.get("rally_y", 0.0)))
			ok = game._set_building_rally_for_team(team, cmd_world_target(cmd), rally_pos, bool(cmd.get("reset", false)))
		"cancel_queue":
			ok = game._cancel_building_queue_for_team(team, cmd_world_target(cmd), int(cmd.get("index", -1)))
		"ping":
			var ping_pos := cmd_world_target(cmd)
			if ping_pos != Vector2.INF:
				game.tactical_pings.append({"pos": ping_pos, "timer": 4.0})
				while game.tactical_pings.size() > 12:
					game.tactical_pings.pop_front()
				game.queue_redraw()
				ok = true
		"chat":
			ok = game._receive_chat_message(team, String(cmd.get("text", "")), String(cmd.get("scope", "all")))
		"surrender":
			ok = game._apply_surrender(team, String(cmd.get("action", "propose")))
		"laser", "nuke":
			# Team ownership is enforced by the host pipeline for relayed input;
			# local input always carries this client's authoritative team.
			# The Strategic Uplinks tech is necessary but not sufficient: the
			# weapon system itself must exist — a live orbital_uplink for the
			# laser, a live silo (or ballistic submarine) for the nuke.
			if not game.team_has_tech(team, "strategic_uplinks"):
				if is_instance_valid(game.status_label):
					game.status_label.text = "Research Strategic Uplinks (Orbital & Nuke) first"
				return false
			if ctype == "laser" and not game._team_has_completed_building(team, "orbital_uplink"):
				if is_instance_valid(game.status_label):
					game.status_label.text = "Build an Orbital Laser Uplink first"
				return false
			if ctype == "nuke" and not game._team_has_completed_building(team, "silo") and not game._team_has_ballistic_sub(team):
				if is_instance_valid(game.status_label):
					game.status_label.text = "Build a Nuclear Silo first"
				return false
			var target := cmd_world_target(cmd)
			ok = game._player_fire_orbital_laser(target, team) if ctype == "laser" else game._player_fire_nuke(target, team)
	if ok and not internal and team == GameManager.local_team:
		if ctype == "attack" or (ctype == "move" and bool(cmd.get("attack_move", true))):
			game.tutorial_flags["attack"] = true
	if ok:
		record_replay_command(game, cmd, ctype, team)
	return ok

static func cmd_world_target(cmd: Dictionary) -> Vector2:
	if cmd.has("target_x") and cmd.has("target_y"):
		return Vector2(float(cmd.get("target_x", 0.0)), float(cmd.get("target_y", 0.0)))
	if cmd.has("x") and cmd.has("y"):
		return Vector2(float(cmd.get("x", 0.0)), float(cmd.get("y", 0.0)))
	return Vector2.INF

## Record accepted commands into the Replay log (Step 15).

static func record_replay_command(game, cmd: Dictionary, ctype: String, team: int) -> void:
	game.replay_log.seed = int(GameManager.match_seed)
	game.replay_log.map_name = ["Desert", "Island Chain", "Forest", "Custom"][clampi(GameManager.map_type, 0, 3)]
	var c := Command.new()
	match ctype:
		"train": c.type = Command.Type.TRAIN
		"build": c.type = Command.Type.BUILD
		"fortify": c.type = Command.Type.FORTIFY
		"embark": c.type = Command.Type.EMBARK
		"disembark": c.type = Command.Type.DISEMBARK
		"move": c.type = Command.Type.ATTACK_MOVE if bool(cmd.get("attack_move", true)) else Command.Type.MOVE
		"patrol": c.type = Command.Type.PATROL
		"guard": c.type = Command.Type.GUARD
		"hold": c.type = Command.Type.HOLD
		"stop": c.type = Command.Type.STOP
		"tech": c.type = Command.Type.TECH
		"attack": c.type = Command.Type.ATTACK
		"capture": c.type = Command.Type.CAPTURE
		"demolish": c.type = Command.Type.DEMOLISH
		"laser": c.type = Command.Type.ORBITAL
		"nuke": c.type = Command.Type.NUKE
		"diplomacy": c.type = Command.Type.DIPLOMACY
		"sonar_buoy": c.type = Command.Type.SONAR_BUOY
		"chat": c.type = Command.Type.CHAT
		"surrender": c.type = Command.Type.SURRENDER
		"rally": c.type = Command.Type.RALLY
		"cancel_queue": c.type = Command.Type.CANCEL_QUEUE
		"ping": c.type = Command.Type.PING
	c.tick = int(game.elapsed_time * 60.0)
	c.player_id = team
	c.target_pos = cmd_world_target(cmd)
	if c.target_pos == Vector2.INF:
		c.target_pos = Vector2.ZERO
	if ctype == "diplomacy" or ctype == "surrender":
		c.build_type = String(cmd.get("action", ""))
	elif ctype == "chat":
		c.build_type = String(cmd.get("text", ""))
	else:
		c.build_type = String(cmd.get("id", ""))
	if ctype == "diplomacy":
		c.target_id = int(cmd.get("target_team", -1))
	if ctype == "rally":
		# target_pos carries the rally point; build_type carries the building
		# position + reset flag ("bx,by,reset") so playback can resolve it.
		var bpos := cmd_world_target(cmd)
		c.target_pos = Vector2(float(cmd.get("rally_x", bpos.x)), float(cmd.get("rally_y", bpos.y)))
		c.build_type = "%d,%d,%d" % [int(bpos.x), int(bpos.y), 1 if bool(cmd.get("reset", false)) else 0]
	if ctype == "cancel_queue":
		c.build_type = str(int(cmd.get("index", -1)))
	if ctype == "move":
		# Preserve formation + shift-queue through replay (build_type was
		# unused for moves); old replays have "" and decode as defaults.
		c.build_type = "%d,%d" % [int(cmd.get("formation", game.formation_style)), 1 if bool(cmd.get("queue", false)) else 0]
	if ctype == "patrol":
		c.build_type = "q%d" % (1 if bool(cmd.get("queue", false)) else 0)
	var ids: Array = cmd.get("unit_ids", [])
	# Non-unit orders must not inherit whatever happened to be selected.
	if ids.is_empty() and ctype in ["move", "patrol", "guard", "hold", "stop", "embark", "disembark"]:
		for u in game.selected_units:
			if is_instance_valid(u):
				ids.append(u.net_id)
	for v in ids:
		c.unit_ids.append(int(v))
	game.replay_log.record(c)

## Save the replay log to user://replays/match.json.

static func decode_move_replay_extras(encoded: String, d: Dictionary) -> void:
	var parts := encoded.split(",")
	if parts.size() >= 2 and parts[0].is_valid_int() and parts[1].is_valid_int():
		d["formation"] = clampi(int(parts[0]), 0, 3)
		d["queue"] = parts[1] == "1"

static func command_to_dict(c: Command) -> Dictionary:
	var d: Dictionary = {"team": c.player_id, "unit_ids": Array(c.unit_ids)}
	if c.target_pos != Vector2.ZERO:
		d["target_x"] = c.target_pos.x
		d["target_y"] = c.target_pos.y
		d["x"] = c.target_pos.x
		d["y"] = c.target_pos.y
	match c.type:
		Command.Type.MOVE:
			d["type"] = "move"
			d["attack_move"] = false
			decode_move_replay_extras(c.build_type, d)
		Command.Type.ATTACK:
			d["type"] = "attack"
		Command.Type.ATTACK_MOVE:
			d["type"] = "move"
			d["attack_move"] = true
			decode_move_replay_extras(c.build_type, d)
		Command.Type.PATROL:
			d["type"] = "patrol"
			d["queue"] = c.build_type == "q1"
		Command.Type.GUARD: d["type"] = "guard"
		Command.Type.HOLD: d["type"] = "hold"
		Command.Type.STOP: d["type"] = "stop"
		Command.Type.TRAIN:
			d["type"] = "train"
			d["id"] = c.build_type
		Command.Type.BUILD:
			d["type"] = "build"
			d["id"] = c.build_type
		Command.Type.FORTIFY:
			d["type"] = "fortify"
			d["id"] = c.build_type
		Command.Type.EMBARK: d["type"] = "embark"
		Command.Type.DISEMBARK: d["type"] = "disembark"
		Command.Type.TECH:
			d["type"] = "tech"
			d["id"] = c.build_type
		Command.Type.ORBITAL: d["type"] = "laser"
		Command.Type.NUKE: d["type"] = "nuke"
		Command.Type.CAPTURE: d["type"] = "capture"
		Command.Type.DEMOLISH: d["type"] = "demolish"
		Command.Type.SONAR_BUOY: d["type"] = "sonar_buoy"
		Command.Type.DIPLOMACY:
			d["type"] = "diplomacy"
			d["action"] = c.build_type
			d["target_team"] = c.target_id
		Command.Type.CHAT:
			d["type"] = "chat"
			d["text"] = c.build_type
			d["scope"] = "all"
		Command.Type.SURRENDER:
			d["type"] = "surrender"
			d["action"] = c.build_type if not c.build_type.is_empty() else "propose"
		Command.Type.RALLY:
			d["type"] = "rally"
			var parts := c.build_type.split(",")
			if parts.size() >= 3:
				d["x"] = float(parts[0])
				d["y"] = float(parts[1])
				d["target_x"] = float(parts[0])
				d["target_y"] = float(parts[1])
				d["reset"] = parts[2] == "1"
			d["rally_x"] = c.target_pos.x
			d["rally_y"] = c.target_pos.y
		Command.Type.CANCEL_QUEUE:
			d["type"] = "cancel_queue"
			d["index"] = int(c.build_type) if c.build_type.is_valid_int() else -1
		Command.Type.PING:
			d["type"] = "ping"
		_:
			return {}
	return d
