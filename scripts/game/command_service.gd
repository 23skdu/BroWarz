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
			ok = embark_units_for_team(game, team, command_units(game, team, cmd)) > 0
		"disembark":
			ok = disembark_units_for_team(game, team, command_units(game, team, cmd)) > 0
		"move":
			var target := cmd_world_target(cmd)
			var am := bool(cmd.get("attack_move", true))
			var units: Array = command_units(game, team, cmd)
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
			var p_units: Array = command_units(game, team, cmd)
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
			var g_units: Array = command_units(game, team, cmd)
			if g_target != Vector2.INF and not g_units.is_empty():
				var g_offsets := Formation.grid_offsets(g_units.size(), 28.0)
				for i in range(g_units.size()):
					if g_units[i].has_method("guard_at"):
						g_units[i].guard_at(g_target + g_offsets[i])
					else:
						g_units[i].move_to(g_target + g_offsets[i], true)
				ok = true
		"hold", "stop":
			for u in command_units(game, team, cmd):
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
			var a_units: Array = command_units(game, team, cmd)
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
			ok = capture_with_workers(game, team, command_units(game, team, cmd), cmd_world_target(cmd))
		"demolish":
			ok = demolish_building_for_team(game, team, cmd_world_target(cmd))
		"diplomacy":
			ok = apply_diplomacy(game, team, String(cmd.get("action", "")), int(cmd.get("target_team", -1)))
		"sonar_buoy":
			ok = deploy_sonar_buoys(game, team, command_units(game, team, cmd), cmd_world_target(cmd))
		"rally":
			var rally_pos := Vector2(float(cmd.get("rally_x", 0.0)), float(cmd.get("rally_y", 0.0)))
			ok = set_building_rally_for_team(game, team, cmd_world_target(cmd), rally_pos, bool(cmd.get("reset", false)))
		"cancel_queue":
			ok = cancel_building_queue_for_team(game, team, cmd_world_target(cmd), int(cmd.get("index", -1)))
		"ping":
			var ping_pos := cmd_world_target(cmd)
			if ping_pos != Vector2.INF:
				game.tactical_pings.append({"pos": ping_pos, "timer": 4.0})
				while game.tactical_pings.size() > 12:
					game.tactical_pings.pop_front()
				game.queue_redraw()
				ok = true
		"chat":
			ok = receive_chat_message(game, team, String(cmd.get("text", "")), String(cmd.get("scope", "all")))
		"surrender":
			ok = apply_surrender(game, team, String(cmd.get("action", "propose")))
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

## Per-type command handlers moved from game.gd (F25): embark/
## disembark, sonar deployment, capture, demolish, diplomacy,
## rally/cancel-queue, chat and surrender.
static func embark_units_for_team(game, team: int, candidates: Array) -> int:
	var transports: Array = []
	for u in game._get_team_units(team):
		if u.has_method("transport_capacity") and u.transport_capacity() > 0:
			transports.append(u)
	if transports.is_empty():
		return 0
	var loaded := 0
	for u in candidates.duplicate():
		if not is_instance_valid(u) or u.is_exploding or u.team != team:
			continue
		if u.has_method("transport_capacity") and u.transport_capacity() > 0:
			continue
		var best_t: Node2D = null
		var best_d := 140.0
		for t in transports:
			var t_node: Node2D = t
			if t_node.can_load_passenger(u):
				var d: float = (u as Node2D).global_position.distance_to(t_node.global_position)
				if d <= best_d:
					best_d = d
					best_t = t_node
		if best_t != null and best_t.embark_passenger(u):
			game.selected_units.erase(u)
			loaded += 1
	if loaded > 0 and is_instance_valid(game.status_label):
		game.status_label.text = "Embarked %d unit(s) into transport" % loaded
	return loaded

static func disembark_units_for_team(game, team: int, candidates: Array) -> int:
	var unloaded := 0
	var list: Array = candidates if not candidates.is_empty() else game._get_team_units(team)
	for u in list:
		if is_instance_valid(u) and not u.is_exploding and u.team == team and u.has_method("disembark_all"):
			unloaded += u.disembark_all()
	if unloaded > 0 and is_instance_valid(game.status_label):
		game.status_label.text = "Disembarked %d unit(s)" % unloaded
	return unloaded

static func command_units(game, team: int, cmd: Dictionary) -> Array:
	var ids: Array = cmd.get("unit_ids", [])
	if ids.is_empty():
		return game._get_team_units(team)
	var by_id: Dictionary = {}
	for u in game._get_team_units(team):
		by_id[int(u.net_id)] = u
	var out: Array = []
	for value in ids:
		var unit: Node2D = by_id.get(int(value), null)
		if unit != null:
			out.append(unit)
	return out

## Corvettes lay a finite-lifetime sonar buoy at the ordered point. The
## command still travels through the host pipeline; this function only mutates
## host-side match state after validation.
static func deploy_sonar_buoys(game, team: int, units: Array, world_pos: Vector2) -> bool:
	if world_pos == Vector2.INF:
		return false
	var deployed := 0
	for value in units:
		var u: Node2D = value
		if not is_instance_valid(u) or u.is_exploding or u.stats == null:
			continue
		if not UnitRegistry.can_deploy_sonar_buoy(u.stats.id):
			continue
		if u.global_position.distance_to(world_pos) > SonarBuoy.DEPLOY_RANGE_PX:
			continue
		var net_id := int(u.net_id)
		if game.elapsed_time < float(game.sonar_cooldowns.get(net_id, -INF)):
			continue
		game.sonar_buoys.append(SonarBuoy.make(team, net_id, world_pos, game.elapsed_time))
		game.sonar_cooldowns[net_id] = game.elapsed_time + SonarBuoy.COOLDOWN_SEC
		deployed += 1
	if deployed > 0 and team == GameManager.local_team:
		AudioManager.play_bark("sonar_buoy", GameManager.faction_for_team(team))
		if is_instance_valid(game.status_label):
			game.status_label.text = "Deployed %d sonar buoy(s): submerged contacts are visible for %.0fs" % [
				deployed, SonarBuoy.LIFETIME_SEC,
			]
	return deployed > 0

static func capture_with_workers(game, team: int, units: Array, world_pos: Vector2) -> bool:
	var target: Node2D = game._building_at(world_pos)
	if target == null or GameManager.is_allied(team, int(target.team)) or target.stats == null:
		return false
	if not UnitRegistry.is_production_building(target.stats.id):
		if is_instance_valid(game.status_label) and team == GameManager.local_team:
			game.status_label.text = "Only damaged production buildings can be captured"
		return false
	if not game._is_constructed(target):
		return false
	var ordered := 0
	for u in units:
		if not is_instance_valid(u) or u.stats == null or not UnitRegistry.is_worker_unit(u.stats.id):
			continue
		u.stop_command()
		u.move_to(target.global_position + Vector2(18, 0), false)
		ordered += 1
	return ordered > 0

static func demolish_building_for_team(game, team: int, world_pos: Vector2) -> bool:
	var target: Node2D = game._building_at(world_pos)
	if target == null or int(target.team) != team or target.stats == null:
		return false
	if target.stats.is_hq:
		if is_instance_valid(game.status_label) and team == GameManager.local_team:
			game.status_label.text = "HQ cannot be demolished"
		return false
	var wallet := ResourceManager.get_wallet(team)
	var refund: Dictionary = game._wallet_cost(target.stats.cost_dict())
	for res in refund.keys():
		var value := int(refund[res])
		wallet[int(res)] = int(wallet.get(int(res), 0)) + maxi(1, int(float(value) * 0.25))
	var pos := target.global_position
	target.take_damage(float(target.hp))
	if is_instance_valid(game.status_label) and team == GameManager.local_team:
		game.status_label.text = "Demolished %s at (%.0f, %.0f); 25%% refunded" % [target.stats.display_name, pos.x, pos.y]
	return true

static func apply_diplomacy(game, team: int, action: String, target_team: int) -> bool:
	var ok := GameManager.apply_diplomacy(team, action, target_team)
	if ok and team == GameManager.local_team and is_instance_valid(game.status_label):
		game.status_label.text = "Diplomacy %s with Team %d" % [action, target_team]
	return ok

## Funnel every human command through the secure host pipeline in P2P matches.
## The team is always derived from this client's lobby seat, and coordinates
## are mirrored into the `x`/`y` fields expected by `NetSecurity.sanitize_command`.
## Single-player still applies immediately; a relayed client verdict is async.
static func prepare_player_command(game, cmd: Dictionary) -> Dictionary:
	var full := cmd.duplicate()
	full["team"] = GameManager.local_team
	var target := cmd_world_target(full)
	if is_finite(target.x) and is_finite(target.y):
		full["x"] = target.x
		full["y"] = target.y
	if String(full.get("type", "")) == "capture" and not full.has("unit_ids"):
		var workers: Array = []
		for u in game.selected_units:
			if is_instance_valid(u) and u.stats != null and UnitRegistry.is_worker_unit(u.stats.id):
				workers.append(int(u.net_id))
		full["unit_ids"] = workers
	return full

static func set_building_rally_for_team(game, team: int, building_pos: Vector2, rally_pos: Vector2, reset: bool) -> bool:
	var target: Node2D = game._building_at(building_pos)
	if target == null or int(target.team) != team or not target.has_method("set_rally"):
		return false
	if reset:
		target.has_rally = false
		target.rally_point = target.global_position + (Vector2(56, 56) if team == 0 else Vector2(-56, -56))
	else:
		target.set_rally(rally_pos)
	if team == GameManager.local_team and is_instance_valid(game.status_label) and target.stats != null:
		game.status_label.text = "Reset rally point for %s" % target.stats.display_name if reset else "Rally point set for %s" % target.stats.display_name
	return true

## Host-side queue cancellation (index -1 cancels the last queued item).
## The paid cost is refunded: in full for queued items, proportionally
## for the item currently building (design §11 cancellation rule).
static func cancel_building_queue_for_team(game, team: int, building_pos: Vector2, index: int) -> bool:
	var target: Node2D = game._building_at(building_pos)
	if target == null or int(target.team) != team or not target.has_method("cancel_last_queued"):
		return false
	if not ("production_queue" in target) or target.production_queue.is_empty():
		return false
	var idx: int = index if index >= 0 else target.production_queue.size() - 1
	if idx < 0 or idx >= target.production_queue.size():
		return false
	var item: Dictionary = target.production_queue[idx]
	var unit_id := String(item.get("id", ""))
	var fallback := {}
	var us := GameManager.registry.get_unit(unit_id)
	if us != null:
		fallback = game._wallet_cost(Faction.effective_unit_cost(GameManager.faction_for_team(team), us))
	var refund: Dictionary = Production.cancel_refund(target.production_queue, idx, fallback)
	var cancelled: String = target.cancel_queued_at(idx) if target.has_method("cancel_queued_at") else target.cancel_last_queued()
	if cancelled.is_empty():
		return false
	if not refund.is_empty():
		Economy.grant(ResourceManager.get_wallet(team), refund)
	if team == GameManager.local_team and is_instance_valid(game.status_label):
		game.status_label.text = "Cancelled queued %s (refunded)" % cancelled
	return true

static func receive_chat_message(game, team: int, raw_text: String, scope: String = "all") -> bool:
	var text := NetSecurity.sanitize_chat(raw_text)
	if text.is_empty():
		return false
	var norm_scope := "team" if scope == "team" else "all"
	var entry := {"team": team, "scope": norm_scope, "text": text, "time": game.elapsed_time}
	game.chat_messages.append(entry)
	if game.chat_messages.size() > 64:
		game.chat_messages.pop_front()
	var can_see := norm_scope == "all" or GameManager.is_spectator or GameManager.is_allied(GameManager.local_team, team)
	if can_see:
		var prefix := "[TEAM T%d]" % team if norm_scope == "team" else "[ALL T%d]" % team
		var line := "%s %s" % [prefix, text]
		game._append_chat_line(line)
		if is_instance_valid(game.status_label):
			game.status_label.text = line
	return true

static func apply_surrender(game, team: int, action: String = "propose") -> bool:
	if game.match_over or not GameManager.teams.has(team):
		return false
	if action == "cancel":
		game.surrender_votes.erase(team)
		game._append_chat_line("[SYSTEM] Team %d cancelled surrender vote." % team)
		return true
	if action != "propose" and action != "accept":
		return false
	game.surrender_votes[team] = true
	var side_key: String = game._alliance_side_key(team)
	var members: Array = game._side_members(side_key)
	var human_members: Array[int] = []
	for m in members:
		if not GameManager.is_ai_team(m):
			human_members.append(m)
	var all_agreed := not human_members.is_empty()
	for m in human_members:
		if not bool(game.surrender_votes.get(m, false)):
			all_agreed = false
			break
	if not all_agreed:
		game._append_chat_line("[SYSTEM] Team %d voted to surrender (%d/%d teammates)." % [team, game.surrender_votes.size(), human_members.size()])
		return true
	var winner := -1
	for t in GameManager.teams:
		var tid := int(t)
		if not GameManager.is_allied(team, tid):
			winner = tid
			break
	var local_surrendered := GameManager.is_allied(GameManager.local_team, team)
	var title := ("DEFEAT — SURRENDERED" if local_surrendered else "VICTORY — OPPONENT SURRENDERED")
	if GameManager.is_spectator:
		title = "SPECTATOR — TEAM %d SURRENDERED" % team
	var detail := "Team %d conceded | Duration %.1fs" % [team, game.elapsed_time]
	game._show_match_end(title, detail)
	if not GameManager.is_spectator:
		AudioManager.play_bark("defeat" if local_surrendered else "victory", GameManager.faction_for_team(GameManager.local_team))
	game.match_over = true
	GameManager.end_match(winner)
	return true
