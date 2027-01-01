# scripts/game/hud_builder.gd
class_name HudBuilder
extends RefCounted

const BuildingInspectorRef := preload("res://scripts/ui/building_inspector.gd")
const UnitInspectorRef := preload("res://scripts/ui/unit_inspector.gd")
const ChatPanelRef := preload("res://scripts/ui/chat_panel.gd")
const TutorialRef := preload("res://scripts/core/tutorial.gd")
const LockstepDialogRef := preload("res://scripts/ui/lockstep_dialog.gd")

## HUD construction extracted from game.gd: command bar, full
## palette, pause/victory panels, chat drawer wiring, game.minimap and
## inspectors. Operates on the owning game scene via duck-typed
## references (game.ui, game._player_train_unit, ...) and assigns
## the labelled controls back onto it, preserving every historic
## node name and signal connection.

static func add_button(parent: Node, label_text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = label_text
	b.pressed.connect(cb)
	parent.add_child(b)
	return b

static func build(game) -> void:
	game.hud_label = Label.new()
	game.hud_label.name = "HudLabel"
	game.hud_label.position = Vector2(20, 50)
	game.ui.add_child(game.hud_label)

	game.ai_status_label = Label.new()
	game.ai_status_label.name = "AiStatusLabel"
	game.ai_status_label.position = Vector2(20, 80)
	game.ui.add_child(game.ai_status_label)

	game.help_label = Label.new()
	game.help_label.name = "HelpLabel"
	game.help_label.position = Vector2(20, 110)
	game.help_label.text = (
		"[LMB/Drag] Select | [RMB] Move (hold A: Attack) | [1-7] Train | [Ctrl+0-9] Set group | "
		+"[Ctrl+Shift+0-9] Recall group | [F/G/M] Fortify | [C] Capture | [Del] Demolish | "
		+"[E/U] Embark/Disembark | [B/V/P] Build | [K] Sonar Buoy | [T/R] Tech | [L/N] Orbital/Nuke | [Esc] Pause"
	)
	game.ui.add_child(game.help_label)

	var btn_bar := HBoxContainer.new()
	btn_bar.name = "CommandBar"
	btn_bar.position = Vector2(20, 140)
	game.ui.add_child(btn_bar)

	add_button(btn_bar, "Train Riflebot [1]", func(): game._player_train_unit("riflebot"))
	add_button(btn_bar, "Train Rocketbot [2]", func(): game._player_train_unit("rocketbot"))
	add_button(btn_bar, "Train Stealthbot [3]", func(): game._player_train_unit("stealthbot"))
	add_button(btn_bar, "Train Tank [4]", func(): game._player_train_unit("mbt"))
	add_button(btn_bar, "Train AA [5]", func(): game._player_train_unit("aa_vehicle"))
	add_button(btn_bar, "Train Fighter [6]", func(): game._player_train_unit("fighter_drone"))
	add_button(btn_bar, "Train Hovercraft [7]", func(): game._player_train_unit("hovercraft"))
	add_button(btn_bar, "Wall [F]", func(): game._enter_build_mode("wall"))
	add_button(btn_bar, "Barbed Wire [G]", func(): game._enter_build_mode("barbed_wire"))
	add_button(btn_bar, "Missile Tower [M]", func(): game._enter_build_mode("missile_tower"))
	add_button(btn_bar, "Embark [E]", func(): game._player_embark_selected())
	add_button(btn_bar, "Disembark [U]", func(): game._player_disembark_selected())
	add_button(btn_bar, "Sonar Buoy [K]", func(): game._enter_target_mode("sonar_buoy"))
	add_button(btn_bar, "Build Extractor [B]", func(): game._enter_build_mode("extractor"))
	add_button(btn_bar, "Build Turret [V]", func(): game._enter_build_mode("turret"))
	add_button(btn_bar, "Build Power [P]", func(): game._enter_build_mode("power_plant"))
	add_button(btn_bar, "Cancel Queue [X]", func(): game._cancel_selected_building_queue())
	add_button(btn_bar, "Tech Up [T]", func(): game._player_upgrade_tech())
	add_button(btn_bar, "Research [R]", func(): game._open_research_dialog())
	add_button(btn_bar, "Orbital Laser [L]", func(): game._enter_target_mode("laser"))
	add_button(btn_bar, "Nuclear Strike [N]", func(): game._enter_target_mode("nuke"))
	add_button(btn_bar, "Patrol [Y]", func(): game._enter_target_mode("patrol"))
	add_button(btn_bar, "Guard [J]", func(): game._enter_target_mode("guard"))
	game.formation_btn = add_button(btn_bar, "Formation: %s [Q]" % Formation.style_name(game.formation_style), func(): game._cycle_formation_style())
	add_button(btn_bar, "Diplomacy", func(): game._open_diplomacy_dialog())
	add_button(btn_bar, "Chat [Enter]", func(): game._toggle_chat_panel())
	add_button(btn_bar, "Save [F5]", func(): game.quicksave_match())
	add_button(btn_bar, "Load [F9]", func(): game.quickload_match())
	add_button(btn_bar, "Settings", func(): game._open_settings())
	add_button(btn_bar, "Pause [Esc]", func(): game._toggle_pause())

	build_full_palette(game)
	build_chat_panel(game)
	build_pause_panel(game)
	build_victory_panel(game)

	game.minimap = Minimap.new()
	game.minimap.name = "Minimap"
	game.minimap.game = game
	game.ui.add_child(game.minimap)
	# Modal panels are created before the game.minimap; keep the game.minimap below them
	# so pause/victory dimming still covers the whole screen.
	var pause_node: Node = game.ui.get_node_or_null("PausePanel")
	if pause_node != null:
		game.ui.move_child(game.minimap, pause_node.get_index())
	game.minimap.camera_requested.connect(Callable(game, "_on_minimap_camera"))
	game.minimap.move_requested.connect(Callable(game, "_on_minimap_order"))
	game.minimap.ping_requested.connect(Callable(game, "_on_minimap_ping"))

	game.building_inspector = BuildingInspectorRef.new()
	game.ui.add_child(game.building_inspector)
	if pause_node != null:
		game.ui.move_child(game.building_inspector, pause_node.get_index())
	game.building_inspector.train_requested.connect(Callable(game, "_player_train_unit"))
	game.building_inspector.cancel_queue_requested.connect(Callable(game, "_cancel_selected_building_queue"))
	game.building_inspector.reset_rally_requested.connect(Callable(game, "_reset_selected_building_rally"))
	game.building_inspector.demolish_requested.connect(Callable(game, "_demolish_selected_building"))

	game.unit_inspector = UnitInspectorRef.new()
	game.ui.add_child(game.unit_inspector)
	if pause_node != null:
		game.ui.move_child(game.unit_inspector, pause_node.get_index())
	game.unit_inspector.stance_requested.connect(Callable(game, "_on_unit_stance_requested"))

	game.tutorial_label = Label.new()
	game.tutorial_label.name = "TutorialLabel"
	game.tutorial_label.position = Vector2(20, 545)
	game.tutorial_label.custom_minimum_size = Vector2(430, 0)
	game.tutorial_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	game.tutorial_label.add_theme_color_override("font_color", Color(0.55, 0.95, 1.0))
	game.tutorial_label.visible = GameManager.tutorial_mode and not GameManager.is_spectator
	game.ui.add_child(game.tutorial_label)
	if pause_node != null:
		game.ui.move_child(game.tutorial_label, pause_node.get_index())
	game._apply_train_button_tooltips(btn_bar)
	game._update_tutorial_hud()

	game.bark_subtitle_label = Label.new()
	game.bark_subtitle_label.name = "BarkSubtitleLabel"
	game.bark_subtitle_label.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	game.bark_subtitle_label.offset_left = -320.0
	game.bark_subtitle_label.offset_top = -54.0
	game.bark_subtitle_label.offset_right = 320.0
	game.bark_subtitle_label.offset_bottom = -18.0
	game.bark_subtitle_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	game.bark_subtitle_label.visible = false
	game.ui.add_child(game.bark_subtitle_label)
	if pause_node != null:
		game.ui.move_child(game.bark_subtitle_label, pause_node.get_index())
	if GameManager.is_spectator:
		game.help_label.text = "SPECTATOR — VIEW ONLY | Camera: drag/wheel | [F12] Screenshot | [Esc] Pause"
		var bar: Node = game.ui.get_node_or_null("CommandBar")
		if bar != null:
			bar.visible = false
		var palette: Node = game.ui.get_node_or_null("FullPaletteScroll")
		if palette != null:
			palette.visible = false

static func build_full_palette(game) -> void:
	var scroll := ScrollContainer.new()
	scroll.name = "FullPaletteScroll"
	scroll.position = Vector2(20, 190)
	scroll.custom_minimum_size = Vector2(215, 340)
	game.ui.add_child(scroll)
	var vbox := VBoxContainer.new()
	vbox.name = "FullPalette"
	scroll.add_child(vbox)
	var unit_ids: Array = GameManager.registry.units.keys()
	unit_ids.sort()
	for uid in unit_ids:
		var s: UnitStats = GameManager.registry.get_unit(str(uid))
		if s != null and s.ai_only:
			continue
		var label := s.display_name if s != null else str(uid)
		var b := add_button(vbox, "Train %s" % label, func(): game._player_train_unit(str(uid)))
		b.name = "Train_%s" % str(uid)
		b.tooltip_text = game._unit_tooltip(str(uid))
	var building_ids: Array = GameManager.registry.buildings.keys()
	building_ids.sort()
	for bid in building_ids:
		var bs: BuildingStats = GameManager.registry.get_building(str(bid))
		var label := bs.display_name if bs != null else str(bid)
		var b := add_button(vbox, "Place %s" % label, func(): game._enter_build_mode(str(bid)))
		b.name = "Build_%s" % str(bid)
		b.tooltip_text = game._building_tooltip(str(bid))

static func build_pause_panel(game) -> void:
	game.pause_panel = Control.new()
	game.pause_panel.name = "PausePanel"
	game.pause_panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	game.pause_panel.process_mode = Node.PROCESS_MODE_ALWAYS
	game.pause_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	game.pause_panel.visible = false
	game.ui.add_child(game.pause_panel)
	var dim := ColorRect.new()
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0.0, 0.0, 0.0, 0.78)
	game.pause_panel.add_child(dim)
	var vbox := VBoxContainer.new()
	vbox.set_anchors_preset(Control.PRESET_CENTER)
	vbox.offset_left = -170.0
	vbox.offset_top = -190.0
	vbox.offset_right = 170.0
	vbox.offset_bottom = 190.0
	vbox.add_theme_constant_override("separation", 8)
	game.pause_panel.add_child(vbox)
	var title := Label.new()
	title.text = "SYSTEM MENU — PAUSED"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title)
	add_button(vbox, "Resume", func(): game._toggle_pause())
	add_button(vbox, "Save Match [F5]", func(): game.quicksave_match())
	add_button(vbox, "Load Match [F9]", func(): game.quickload_match())
	add_button(vbox, "Diplomacy", func(): game._open_diplomacy_dialog())
	add_button(vbox, "Settings", func(): game._open_settings())
	add_button(vbox, "Lockstep Soak Check", func(): game._open_lockstep_dialog())
	add_button(vbox, "Save Replay", func(): game.save_replay())
	add_button(vbox, "Watch Replay", func(): game._open_replay_viewer())
	add_button(vbox, "Surrender Match", func():
		game._resume_game()
		game.submit_player_command({"type": "surrender", "action": "propose"})
	)
	add_button(vbox, "Main Menu", func():
		game._resume_game()
		SceneManager.goto_scene("res://scenes/main_menu.tscn")
	)

static func build_chat_panel(game) -> void:
	game.chat_panel = ChatPanelRef.new()
	game.ui.add_child(game.chat_panel)
	# Aliases keep historic game.chat_log/game.chat_input/game.chat_scope_btn refs valid.
	game.chat_log = game.chat_panel.chat_log
	game.chat_input = game.chat_panel.chat_input
	game.chat_scope_btn = game.chat_panel.chat_scope_btn
	game.chat_panel.message_submitted.connect(Callable(game, "_on_chat_submitted"))
	game.chat_panel.surrender_requested.connect(func(): game.submit_player_command({"type": "surrender", "action": "propose"}))

static func build_victory_panel(game) -> void:
	var panel := Control.new()
	game.victory_panel = panel
	panel.name = "MatchEndPanel"
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.offset_left = -360.0
	panel.offset_top = -210.0
	panel.offset_right = 360.0
	panel.offset_bottom = 210.0
	panel.process_mode = Node.PROCESS_MODE_ALWAYS
	panel.visible = false
	game.ui.add_child(panel)
	var bg := ColorRect.new()
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.color = Color(0.02, 0.03, 0.05, 0.94)
	panel.add_child(bg)
	var vbox := VBoxContainer.new()
	vbox.name = "VBoxContainer"
	vbox.set_anchors_preset(Control.PRESET_FULL_RECT)
	vbox.offset_left = 18.0
	vbox.offset_top = 14.0
	vbox.offset_right = -18.0
	vbox.offset_bottom = -14.0
	vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	vbox.add_theme_constant_override("separation", 8)
	panel.add_child(vbox)
	var title := Label.new()
	title.name = "ResultLabel"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 24)
	vbox.add_child(title)
	var detail := Label.new()
	detail.name = "ScoreLabel"
	detail.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(detail)
	var telemetry := Label.new()
	telemetry.name = "TelemetryLabel"
	telemetry.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	telemetry.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(telemetry)
	add_button(vbox, "Save Replay", func(): game.save_replay())
	add_button(vbox, "Watch Replay", func(): game._open_replay_viewer())
	game.campaign_next_btn = add_button(vbox, "Next Mission", func(): game._on_next_campaign_mission())
	game.campaign_next_btn.name = "NextMissionButton"
	game.campaign_next_btn.visible = false
	add_button(vbox, "Main Menu", func():
		game._resume_game()
		SceneManager.goto_scene("res://scenes/main_menu.tscn")
	)

## HUD refresh + tooltip/stance callbacks moved from game.gd (F32).
static func cost_text(cost: Dictionary) -> String:
	var names := {Economy.Res.OIL: "Oil", Economy.Res.IRON: "Iron", Economy.Res.GEOTHERMAL: "Geo", Economy.Res.FOOD: "Food"}
	var parts: Array[String] = []
	for res in [Economy.Res.OIL, Economy.Res.IRON, Economy.Res.GEOTHERMAL, Economy.Res.FOOD]:
		var amt := int(cost.get(res, 0))
		if amt > 0:
			parts.append("%s %d" % [names[res], amt])
	return " · ".join(parts) if not parts.is_empty() else "Free"

static func unit_tooltip(game, uid: String) -> String:
	var s := GameManager.registry.get_unit(uid)
	if s == null:
		return uid
	var cost: Dictionary = game._wallet_cost(Faction.effective_unit_cost(GameManager.faction_for_team(GameManager.local_team), s))
	return "%s\nCost: %s\nHP %d · Dmg %d · Range %.0f · Build %.1fs · Pop %d" % [
		s.display_name, cost_text(cost), int(s.hp), int(s.base_damage), float(s.range_px), float(s.build_time), int(s.pop_cost),
	]

static func building_tooltip(game, bid: String) -> String:
	var bs := GameManager.registry.get_building(bid)
	if bs == null:
		return bid
	return "%s\nCost: %s\nHP %d · Build %.1fs" % [
		bs.display_name, cost_text(game._wallet_cost(bs.cost_dict())), int(bs.hp), float(bs.build_time),
	]

## The first seven command-bar buttons are the 1-7 train hotkeys.
static func apply_train_button_tooltips(game, btn_bar: Container) -> void:
	var hotkey_units := ["riflebot", "rocketbot", "stealthbot", "mbt", "aa_vehicle", "fighter_drone", "hovercraft"]
	var idx := 0
	for child in btn_bar.get_children():
		if idx >= hotkey_units.size():
			break
		if child is Button:
			(child as Button).tooltip_text = unit_tooltip(game, hotkey_units[idx])
			idx += 1

## UnitInspector stance buttons route through the normal pipelines.
static func on_unit_stance_requested(game, stance: String) -> void:
	var ids: Array = game._selected_unit_ids()
	if ids.is_empty():
		return
	match stance:
		"hold":
			game.submit_player_command({"type": "hold", "unit_ids": ids})
		"stop":
			game.submit_player_command({"type": "stop", "unit_ids": ids})
		"patrol":
			game._enter_target_mode("patrol")
		"guard":
			game._enter_target_mode("guard")

## Refresh the tutorial objective label from latched live-play flags.
static func update_tutorial_hud(game) -> void:
	if not GameManager.tutorial_mode or not is_instance_valid(game.tutorial_label):
		return
	var local := GameManager.local_team
	if not game.selected_units.is_empty():
		game.tutorial_flags["select"] = true
	var stats: Dictionary = game.match_stats.get(local, {})
	if int(stats.get("units_trained", 0)) > 0:
		game.tutorial_flags["train"] = true
	var building_total := 0
	for count in game._get_team_building_counts(local).values():
		building_total += int(count)
	if building_total > 1:
		game.tutorial_flags["build"] = true
	if TutorialRef.is_complete(game.tutorial_flags):
		game.tutorial_label.text = "Tutorial complete — good hunting, Commander!"
		return
	var step: Dictionary = TutorialRef.current_step(game.tutorial_flags)
	game.tutorial_label.text = "Tutorial (%d/%d): %s — %s" % [
		TutorialRef.completed_count(game.tutorial_flags), TutorialRef.STEP_IDS.size(),
		String(step.get("title", "")), String(step.get("text", "")),
	]

static func update_hud(game) -> void:
	if is_instance_valid(game.unit_inspector):
		var lead: Node2D = null
		for u in game.selected_units:
			if is_instance_valid(u) and not u.is_exploding:
				lead = u
				break
		if GameManager.is_spectator or lead == null or game.selected_building != null:
			game.unit_inspector.inspect(null)
		else:
			game.unit_inspector.inspect(lead, game.selected_units.size())
	if GameManager.tutorial_mode:
		update_tutorial_hud(game)
	if is_instance_valid(game.building_inspector):
		if GameManager.is_spectator or game.selected_building == null or not is_instance_valid(game.selected_building):
			game.building_inspector.inspect(null)
		else:
			game.building_inspector.inspect(game.selected_building, game.get_team_power_efficiency(int(game.selected_building.team)))
	if GameManager.is_spectator:
		if is_instance_valid(game.hud_label):
			game.hud_label.text = "SPECTATOR | Team 0 %s: %d units | Team 1 %s: %d units" % [
				Faction.name_of(GameManager.faction_for_team(0)), game._get_team_units(0).size(),
				Faction.name_of(GameManager.faction_for_team(1)), game._get_team_units(1).size(),
			]
		if is_instance_valid(game.ai_status_label):
			var s0: Dictionary = game._ai_state(0)
			var s1: Dictionary = game._ai_state(1)
			game.ai_status_label.text = "AI vs AI (%s) | VIEW ONLY | Posture: %s / %s | Tech: T%d / T%d" % [
				AI.difficulty_name(GameManager.ai_difficulty),
				str(s0["tactical_state"]).to_upper(), str(s1["tactical_state"]).to_upper(),
				int(s0["tech_tier"]), int(s1["tech_tier"]),
			]
		return
	if is_instance_valid(game.hud_label):
		var view_team := maxi(0, GameManager.local_team)
		var w: Dictionary = ResourceManager.get_wallet(view_team)
		var r: Dictionary = ResourceManager.rates.get(view_team, {})
		var p_units: int = game._get_team_units(view_team).size()
		var p_cap := int(ResourceManager.caps.get(view_team, 20))
		var pwr: Dictionary = game.get_team_power_summary(view_team)
		var pwr_pct := int(round(float(pwr["efficiency"]) * 100.0))
		var view_tech: int = game.player_tech_tier if view_team == 0 else int(game._ai_state(view_team)["tech_tier"])
		game.hud_label.text = "Corp: %s | Tech: T%d | Pwr: %+d (%d%%) | Oil: %d (+%d/s) | Iron: %d (+%d/s) | Geo: %d (+%d/s) | Food: %d | Units: %d/%d" % [
			Faction.name_of(GameManager.faction_for_team(view_team)),
			view_tech,
			int(round(float(pwr["balance"]))), pwr_pct,
			int(w.get(Economy.Res.OIL, 0)), int(r.get(Economy.Res.OIL, 0)),
			int(w.get(Economy.Res.IRON, 0)), int(r.get(Economy.Res.IRON, 0)),
			int(w.get(Economy.Res.GEOTHERMAL, 0)), int(r.get(Economy.Res.GEOTHERMAL, 0)),
			int(w.get(Economy.Res.FOOD, 0)),
			p_units, p_cap
		]
	if is_instance_valid(game.ai_status_label):
		var ai_units: int = game._get_team_units(1).size()
		var mode_str := "Single Player vs %s AI (%s)" % [
			AI.difficulty_name(GameManager.ai_difficulty),
			Faction.name_of(GameManager.ai_faction),
		] if GameManager.match_mode == GameManager.Mode.SINGLE_PLAYER else (
			"Co-op vs %s AI (%s)" % [
				AI.difficulty_name(GameManager.difficulty_for_team(1)),
				Faction.name_of(GameManager.faction_for_team(1)),
			] if GameManager.ai_enabled else "Multiplayer P2P"
		)
		game.ai_status_label.text = "%s | AI Posture: %s | AI Units: %d | AI Tech: T%d" % [
			mode_str, game.ai_tactical_state.to_upper(), ai_units, game.ai_tech_tier
		]

## Dialog/UI callbacks moved from game.gd (F34).
static func toggle_chat_panel(game) -> void:
	if is_instance_valid(game.chat_panel):
		game.chat_panel.toggle()

static func on_chat_submitted(game, raw_text: String, scope: String = "all") -> void:
	var clean := NetSecurity.sanitize_chat(raw_text)
	if is_instance_valid(game.chat_input):
		game.chat_input.text = ""
	if clean.is_empty():
		return
	game.submit_player_command({
		"type": "chat",
		"text": clean,
		"scope": "team" if scope == "team" else "all",
	})

static func cycle_formation_style(game) -> void:
	game.formation_style = (game.formation_style + 1) % Formation.STYLE_NAMES.size()
	var fname := Formation.style_name(game.formation_style)
	if is_instance_valid(game.formation_btn):
		game.formation_btn.text = "Formation: %s [Q]" % fname
	if is_instance_valid(game.status_label):
		game.status_label.text = "Formation set to %s" % fname

func _add_cmd_button(parent: Node, label_text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = label_text
	b.pressed.connect(cb)
	parent.add_child(b)
	return b

static func open_settings(game) -> void:
	var existing: Node = game.ui.get_node_or_null("SettingsDialog")
	if existing != null and is_instance_valid(existing):
		(existing as AcceptDialog).popup_centered(Vector2i(620, 640))
		return
	var dialog := SettingsDialog.new()
	dialog.name = "SettingsDialog"
	game.ui.add_child(dialog)
	dialog.popup_centered(Vector2i(620, 640))

static func open_replay_viewer(game) -> void:
	var viewer: Node = game.ui.get_node_or_null("ReplayViewer")
	if viewer == null:
		viewer = ReplayViewer.new()
		viewer.name = "ReplayViewer"
		game.ui.add_child(viewer)
	if viewer.has_signal("live_playback_requested") and not viewer.is_connected("live_playback_requested", Callable(game, "_on_live_replay_requested")):
		viewer.connect("live_playback_requested", Callable(game, "_on_live_replay_requested"))
	viewer.popup_centered(Vector2i(760, 580))

static func on_live_replay_requested(game, rep: Replay, speed_mult: float) -> void:
	game.start_live_replay(rep, speed_mult)

static func on_peer_ai_takeover(game, team_id: int, peer_id: int) -> void:
	if is_instance_valid(game.status_label):
		game.status_label.text = "Peer %d dropped — AI Commander took over Team %d" % [peer_id, team_id]
	game._append_chat_line("[SYSTEM] AI Commander took over Team %d (peer %d timed out)." % [team_id, peer_id])

static func open_research_dialog(game) -> void:
	if game.research_dialog != null and is_instance_valid(game.research_dialog):
		game.research_dialog.queue_free()
	game.research_dialog = ResearchDialog.new()
	game.ui.add_child(game.research_dialog)
	game.research_dialog.populate(
		game.team_unlocked_tech.get(GameManager.local_team, []),
		ResourceManager.get_wallet(GameManager.local_team),
		game._team_has_research_lab(GameManager.local_team),
	)
	game.research_dialog.research_selected.connect(Callable(game, "_on_research_selected"))
	game.research_dialog.popup_centered(Vector2i(620, 560))

static func open_diplomacy_dialog(game) -> void:
	if game.diplomacy_dialog != null and is_instance_valid(game.diplomacy_dialog):
		game.diplomacy_dialog.queue_free()
	game.diplomacy_dialog = DiplomacyDialog.new()
	game.ui.add_child(game.diplomacy_dialog)
	game.diplomacy_dialog.refresh()
	game.diplomacy_dialog.popup_centered(Vector2i(620, 520))

static func open_lockstep_dialog(game) -> void:
	if game.lockstep_dialog == null or not is_instance_valid(game.lockstep_dialog):
		game.lockstep_dialog = LockstepDialogRef.new()
		game.lockstep_dialog.name = "LockstepDialog"
		game.ui.add_child(game.lockstep_dialog)
	game.last_state_checksum = game._compute_match_checksum()
	game.lockstep_dialog.refresh_live_status(game.last_state_checksum, game.desync_count)
	game.lockstep_dialog.popup_centered(Vector2i(600, 340))

static func on_bark_subtitle(game, text: String) -> void:
	if is_instance_valid(game.bark_subtitle_label) and SettingsManager.subtitles_enabled():
		game.bark_subtitle_label.text = text
		game.bark_subtitle_label.visible = true
		game.bark_subtitle_timer = 3.2

static func on_research_selected(game, node_id: String) -> void:
	if not game.submit_player_command({"type": "tech", "id": node_id}):
		return
	if is_instance_valid(game.research_dialog):
		game.research_dialog.call_deferred("populate",
			game.team_unlocked_tech.get(GameManager.local_team, []),
			ResourceManager.get_wallet(GameManager.local_team),
			game._team_has_research_lab(GameManager.local_team),
		)

## Pause/resume moved from game.gd (F41).

static func toggle_pause(game) -> void:
	if game.pause_panel == null:
		return
	game.pause_panel.visible = not game.pause_panel.visible
	if game._in_network_match():
		game.get_tree().paused = false
		if game.pause_panel.visible and is_instance_valid(game.status_label):
			game.status_label.text = "Multiplayer pause is local only — the match continues"
	else:
		game.get_tree().paused = game.pause_panel.visible
	game.pending_build_id = ""
	game.pending_target_action = ""

static func resume_game(game) -> void:
	if game.pause_panel != null:
		game.pause_panel.visible = false
	game.get_tree().paused = false
