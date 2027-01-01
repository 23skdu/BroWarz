# scripts/game/input_controller.gd
class_name InputController
extends RefCounted

## Mouse/keyboard input handling extracted from game.gd: world-space
## mouse mapping, selection, control groups, move orders, hotkeys and
## build/target-mode entry. Statics take the owning game scene
## (duck-typed); game.gd keeps same-named delegating wrappers.


static func world_mouse_pos(game, screen_pos: Vector2) -> Vector2:
	if game.camera == null:
		return screen_pos
	var offset: Vector2 = screen_pos - game.get_viewport_rect().size * 0.5
	# Undo the game.camera transform so orders/placement stay accurate while zoomed.
	return game.camera.position + Vector2(offset.x / game.camera.zoom.x, offset.y / game.camera.zoom.y)

static func handle_unhandled(game, event):
	if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		game._toggle_pause()
		return
	if game.get_tree().paused:
		return
	if event is InputEventKey and event.pressed and event.keycode == KEY_F12:
		game._capture_screenshot()
		return
	if event is InputEventMouseButton:
		var world_pos := world_mouse_pos(game, event.position)
		if event.button_index == MOUSE_BUTTON_WHEEL_UP and event.pressed and game.camera:
			game.camera.zoom = game._clamp_camera_zoom(game.camera.zoom * 1.12)
			game.camera.position = game._clamp_camera(game.camera.position)
			return
		if event.button_index == MOUSE_BUTTON_WHEEL_DOWN and event.pressed and game.camera:
			game.camera.zoom = game._clamp_camera_zoom(game.camera.zoom * 0.89)
			game.camera.position = game._clamp_camera(game.camera.position)
			return
		# Spectators keep game.camera controls but cannot select, order or place.
		if GameManager.is_spectator:
			return
		if event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed and Input.is_key_pressed(KEY_ALT):
				game._on_minimap_ping(world_pos)
				return
			if event.pressed and not game.pending_build_id.is_empty():
				var bid: String = game.pending_build_id
				var ctype := "fortify" if Fortification.is_fortification(bid) else "build"
				if game.submit_player_command({"type": ctype, "id": bid, "target_x": world_pos.x, "target_y": world_pos.y}):
					game.pending_build_id = ""
				return
			if event.pressed and not game.pending_target_action.is_empty():
				var action: String = game.pending_target_action
				var payload := {"type": action, "target_x": world_pos.x, "target_y": world_pos.y}
				if action in ["sonar_buoy", "patrol", "guard"]:
					payload["unit_ids"] = game._selected_unit_ids()
				if action == "patrol":
					# Shift-click appends another patrol point and keeps
					# the targeting mode armed for the next click.
					payload["queue"] = Input.is_key_pressed(KEY_SHIFT)
				game.submit_player_command(payload)
				if not (action == "patrol" and Input.is_key_pressed(KEY_SHIFT)):
					game.pending_target_action = ""
				return
			if event.pressed:
				game.drag_selecting = true
				game.drag_start = world_pos
				game.drag_current = world_pos
			else:
				game.drag_selecting = false
				complete_selection(game, game.drag_start, world_pos, Input.is_key_pressed(KEY_SHIFT), event.double_click)
				game.queue_redraw()
		elif event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
			if not game.pending_build_id.is_empty() or not game.pending_target_action.is_empty():
				game.pending_build_id = ""
				game.pending_target_action = ""
				return
			if is_instance_valid(game.selected_building) and game.selected_building.team == GameManager.local_team:
				game.submit_player_command({
					"type": "rally",
					"x": game.selected_building.global_position.x,
					"y": game.selected_building.global_position.y,
					"rally_x": world_pos.x, "rally_y": world_pos.y,
				})
			else:
				# Right-click on a visible enemy is a targeted attack;
				# anywhere else it is a (formation) move. The attack-move
				# modifier is the remappable cmd_attack_move hotkey, not a
				# hardcoded key that collides with game.camera-left.
				var clicked_enemy = game._unit_at(world_pos)
				var is_enemy_click := clicked_enemy != null and int(clicked_enemy.team) != GameManager.local_team \
					and not GameManager.is_allied(GameManager.local_team, int(clicked_enemy.team))
				if not is_enemy_click:
					var clicked_bld: Node2D = game._building_at(world_pos)
					is_enemy_click = clicked_bld != null and int(clicked_bld.team) != GameManager.local_team \
						and not GameManager.is_allied(GameManager.local_team, int(clicked_bld.team))
				var sel_ids: Array = game._selected_unit_ids()
				if is_enemy_click and not sel_ids.is_empty():
					game.submit_player_command({
						"type": "attack", "unit_ids": sel_ids,
						"target_x": world_pos.x, "target_y": world_pos.y,
					})
				else:
					issue_move_order(game, world_pos, Input.is_key_pressed(int(SettingsManager.hotkey("cmd_attack_move"))), Input.is_key_pressed(KEY_SHIFT))
	elif event is InputEventMouseMotion and game.drag_selecting:
		game.drag_current = world_mouse_pos(game, event.position)
		game.queue_redraw()
	elif event is InputEventKey and event.pressed and not event.echo:
		handle_hotkey(game, event)

static func complete_selection(game, start_p: Vector2, end_p: Vector2, additive: bool, double_click: bool = false) -> void:
	if not additive:
		for u in game.selected_units:
			if is_instance_valid(u):
				u.selected = false
		game.selected_units.clear()
		if is_instance_valid(game.selected_building):
			game.selected_building.selected = false
		game.selected_building = null

	if start_p.distance_to(end_p) < 12.0:
		var clicked = game._unit_at(end_p)
		if clicked and int(clicked.team) == GameManager.local_team:
			if double_click and clicked.stats:
				for u in game._get_team_units(GameManager.local_team):
					if u.stats and u.stats.id == clicked.stats.id:
						u.selected = true
						if not game.selected_units.has(u):
							game.selected_units.append(u)
				if game.camera != null:
					game.camera.position = game._clamp_camera(clicked.global_position)
			else:
				clicked.selected = true
				if not game.selected_units.has(clicked):
					game.selected_units.append(clicked)
		else:
			var bld: Node2D = game._building_at(end_p)
			if bld and int(bld.team) == GameManager.local_team:
				game.selected_building = bld
				bld.selected = true
	else:
		var rect := Rect2(start_p, end_p - start_p).abs()
		for u in game.units_container.get_children():
			if is_instance_valid(u) and not u.is_exploding and int(u.team) == GameManager.local_team and rect.has_point(u.global_position):
				u.selected = true
				if not game.selected_units.has(u):
					game.selected_units.append(u)
	if not game.selected_units.is_empty():
		AudioManager.play_bark("select", GameManager.faction_for_team(GameManager.local_team))

static func issue_move_order(game, target: Vector2, is_attack_move: bool = true, queued: bool = false) -> void:
	var ids: Array = game._selected_unit_ids()
	if ids.is_empty():
		return
	var cmd := {
		"type": "move", "team": GameManager.local_team, "unit_ids": ids,
		"target_x": target.x, "target_y": target.y,
		"attack_move": is_attack_move,
		"formation": game.formation_style,
		"queue": queued,
	}
	if game.submit_player_command(cmd):
		AudioManager.play_bark(
			"attack" if is_attack_move else "move",
			GameManager.faction_for_team(GameManager.local_team),
		)

static func set_control_group(game, index: int) -> void:
	game.control_groups[index] = game.selected_units.duplicate()
	if is_instance_valid(game.status_label):
		game.status_label.text = "Control group %d: %d units" % [index, game.control_groups[index].size()]

static func recall_control_group(game, index: int) -> void:
	if not game.control_groups.has(index):
		return
	for u in game.selected_units:
		if is_instance_valid(u):
			u.selected = false
	game.selected_units.clear()
	var centroid := Vector2.ZERO
	var count := 0
	var live_group: Array = []
	for u in game.control_groups[index]:
		if is_instance_valid(u) and not u.is_exploding:
			u.selected = true
			game.selected_units.append(u)
			live_group.append(u)
			centroid += u.global_position
			count += 1
	game.control_groups[index] = live_group
	if count > 0 and game.camera != null:
		game.camera.position = game._clamp_camera(centroid / float(count))

static func handle_hotkey(game, event: InputEventKey) -> void:
	if is_instance_valid(game.chat_input) and game.chat_input.has_focus():
		return
	if event.keycode == KEY_ENTER or event.keycode == KEY_KP_ENTER:
		game._toggle_chat_panel()
		return
	if GameManager.is_spectator:
		return
	if event.keycode >= KEY_0 and event.keycode <= KEY_9 and Input.is_key_pressed(KEY_CTRL):
		var grp := int(event.keycode - KEY_0)
		if Input.is_key_pressed(KEY_SHIFT):
			recall_control_group(game, grp)
		else:
			set_control_group(game, grp)
		return
	var kc := int(event.keycode)
	var matched := true
	match kc:
		KEY_1: game._player_train_unit("riflebot")
		KEY_2: game._player_train_unit("rocketbot")
		KEY_3: game._player_train_unit("stealthbot")
		KEY_4: game._player_train_unit("mbt")
		KEY_5: game._player_train_unit("aa_vehicle")
		KEY_6: game._player_train_unit("fighter_drone")
		KEY_7: game._player_train_unit("hovercraft")
		KEY_X: game._cancel_selected_building_queue()
		KEY_F5: game.quicksave_match()
		KEY_F9: game.quickload_match()
		KEY_DELETE:
			if is_instance_valid(game.selected_building):
				game.submit_player_command({
					"type": "demolish",
					"target_x": game.selected_building.global_position.x,
					"target_y": game.selected_building.global_position.y,
				})
		_: matched = false
	if matched:
		return
	if kc == int(SettingsManager.hotkey("cmd_capture")):
		enter_target_mode(game, "capture")
	elif kc == int(SettingsManager.hotkey("cmd_embark")):
		game._player_embark_selected()
	elif kc == int(SettingsManager.hotkey("cmd_disembark")):
		game._player_disembark_selected()
	elif kc == int(SettingsManager.hotkey("build_extractor")):
		enter_build_mode(game, "extractor")
	elif kc == int(SettingsManager.hotkey("build_turret")):
		enter_build_mode(game, "turret")
	elif kc == int(SettingsManager.hotkey("build_power")):
		enter_build_mode(game, "power_plant")
	elif kc == int(SettingsManager.hotkey("build_wall")):
		enter_build_mode(game, "wall")
	elif kc == int(SettingsManager.hotkey("build_wire")):
		enter_build_mode(game, "barbed_wire")
	elif kc == int(SettingsManager.hotkey("build_missile_tower")):
		enter_build_mode(game, "missile_tower")
	elif kc == int(SettingsManager.hotkey("cmd_tech")):
		game._player_upgrade_tech()
	elif kc == int(SettingsManager.hotkey("cmd_research")):
		game._open_research_dialog()
	elif kc == int(SettingsManager.hotkey("cmd_sonar_buoy")):
		enter_target_mode(game, "sonar_buoy")
	elif kc == int(SettingsManager.hotkey("cmd_laser")):
		enter_target_mode(game, "laser")
	elif kc == int(SettingsManager.hotkey("cmd_nuke")):
		enter_target_mode(game, "nuke")
	elif kc == int(SettingsManager.hotkey("cmd_patrol")):
		enter_target_mode(game, "patrol")
	elif kc == int(SettingsManager.hotkey("cmd_guard")):
		enter_target_mode(game, "guard")
	elif kc == int(SettingsManager.hotkey("cmd_formation")):
		game._cycle_formation_style()
	elif kc == int(SettingsManager.hotkey("cmd_hold")):
		var ids: Array = game._selected_unit_ids()
		if not ids.is_empty():
			game.submit_player_command({"type": "hold", "unit_ids": ids})
	elif kc == int(SettingsManager.hotkey("cmd_stop")):
		var stop_ids: Array = game._selected_unit_ids()
		if not stop_ids.is_empty():
			game.submit_player_command({"type": "stop", "unit_ids": stop_ids})

## Compact "Oil 50 · Iron 25 · Food 3" rendering of a wallet-cost dict.

static func enter_build_mode(game, bid: String) -> void:
	game.pending_target_action = ""
	game.pending_build_id = bid
	if is_instance_valid(game.status_label):
		game.status_label.text = "Place %s: Left-Click map to build, Right-Click to cancel" % bid

static func enter_target_mode(game, action: String) -> void:
	game.pending_build_id = ""
	game.pending_target_action = action
	if is_instance_valid(game.status_label):
		game.status_label.text = "Target %s: Left-Click coordinates, Right-Click to cancel" % action.to_upper()
