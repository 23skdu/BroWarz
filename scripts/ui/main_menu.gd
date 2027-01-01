# scripts/ui/main_menu.gd
extends Control

const LockstepDialogRef := preload("res://scripts/ui/lockstep_dialog.gd")
const CampaignRef := preload("res://scripts/core/campaign.gd")
const MAP_OPTIONS := ["Desert", "Island Chain", "Forest", "Custom Map (.bwm)"]

const PLAY_COLUMN := "MenuPanel/Margin/VBox/Columns/PlayColumn"
const OPTIONS_COLUMN := "MenuPanel/Margin/VBox/Columns/OptionsColumn"

@onready var play_column: VBoxContainer = $MenuPanel/Margin/VBox/Columns/PlayColumn
@onready var options_column: VBoxContainer = $MenuPanel/Margin/VBox/Columns/OptionsColumn
@onready var skirmish_btn = $MenuPanel/Margin/VBox/Columns/PlayColumn/SkirmishButton
@onready var difficulty_btn = $MenuPanel/Margin/VBox/Columns/OptionsColumn/DifficultyButton
@onready var faction_btn = $MenuPanel/Margin/VBox/Columns/OptionsColumn/FactionButton
@onready var spectator_btn = get_node_or_null("%s/SpectatorButton" % PLAY_COLUMN)
@onready var spectator_side_a_btn = get_node_or_null("%s/SpectatorSideAFactionButton" % OPTIONS_COLUMN)
@onready var spectator_faction_btn = get_node_or_null("%s/SpectatorFactionButton" % OPTIONS_COLUMN)
@onready var map_btn = get_node_or_null("%s/MapButton" % OPTIONS_COLUMN)
@onready var soundtrack_btn = get_node_or_null("%s/SoundtrackButton" % OPTIONS_COLUMN)
@onready var host_btn = $MenuPanel/Margin/VBox/Columns/PlayColumn/HostButton
@onready var join_btn = $MenuPanel/Margin/VBox/Columns/PlayColumn/JoinButton
@onready var editor_btn = $MenuPanel/Margin/VBox/Columns/PlayColumn/EditorButton
@onready var ip_edit = $MenuPanel/Margin/VBox/Columns/OptionsColumn/IpEdit
@onready var name_edit = $MenuPanel/Margin/VBox/Columns/OptionsColumn/NameEdit
@onready var passcode_edit = $MenuPanel/Margin/VBox/Columns/OptionsColumn/PasscodeEdit
@onready var status = $MenuPanel/Margin/VBox/Status

var selected_difficulty: int = AI.Difficulty.NORMAL
var selected_faction: int = Faction.Id.AERODYNE
var selected_spectator_side_a: int = Faction.Id.AERODYNE
var selected_spectator_faction: int = Faction.Id.VANGUARD
var selected_map_type: int = 2  # 0 Desert, 1 Island Chain, 2 Forest, 3 Custom Map
var custom_map_path: String = "user://custom_map.bwm"
var custom_map_picker: OptionButton = null
var faction_blurb_label: Label = null
var campaign_btn: Button = null

func _ready():
	SettingsManager.apply_to_scene()
	AudioManager.set_music("menu")
	if is_instance_valid(skirmish_btn):
		skirmish_btn.pressed.connect(_on_skirmish)
	if is_instance_valid(difficulty_btn):
		difficulty_btn.pressed.connect(_on_cycle_difficulty)
	if is_instance_valid(faction_btn):
		faction_btn.pressed.connect(_on_cycle_faction)
	spectator_btn = _ensure_menu_button("SpectatorButton", "Watch AI vs AI (View Only)", play_column)
	spectator_side_a_btn = _ensure_menu_button("SpectatorSideAFactionButton", "Spectator AI Side A: AeroDyne", options_column)
	if is_instance_valid(faction_btn):
		options_column.move_child(spectator_side_a_btn, faction_btn.get_index() + 1)
	spectator_faction_btn = _ensure_menu_button("SpectatorFactionButton", "AI Opponent / Side B: Vanguard", options_column)
	if is_instance_valid(spectator_side_a_btn):
		options_column.move_child(spectator_faction_btn, spectator_side_a_btn.get_index() + 1)
	var tutorial_btn := _ensure_menu_button("TutorialButton", "Tutorial Match (guided, Easy AI)", play_column)
	if is_instance_valid(skirmish_btn):
		play_column.move_child(tutorial_btn, skirmish_btn.get_index() + 1)
	tutorial_btn.pressed.connect(_on_tutorial)
	campaign_btn = _ensure_menu_button("CampaignButton", "Campaign", play_column)
	play_column.move_child(campaign_btn, tutorial_btn.get_index() + 1)
	campaign_btn.pressed.connect(_on_campaign)
	if is_instance_valid(faction_btn):
		faction_blurb_label = Label.new()
		faction_blurb_label.name = "FactionBlurbLabel"
		faction_blurb_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		faction_blurb_label.custom_minimum_size = Vector2(280, 0)
		options_column.add_child(faction_blurb_label)
		options_column.move_child(faction_blurb_label, faction_btn.get_index() + 1)
	spectator_btn.pressed.connect(_on_spectator)
	spectator_side_a_btn.pressed.connect(_on_cycle_spectator_side_a_faction)
	spectator_faction_btn.pressed.connect(_on_cycle_spectator_faction)
	if is_instance_valid(map_btn):
		map_btn.pressed.connect(_on_cycle_map)
	soundtrack_btn = _ensure_menu_button("SoundtrackButton", "Soundtrack: %s" % AudioManager.soundtrack_label(), options_column)
	soundtrack_btn.pressed.connect(_on_cycle_soundtrack)
	var host_manual_btn := _ensure_menu_button("HostManualButton", "Host WebRTC (no server)", play_column)
	play_column.move_child(host_manual_btn, host_btn.get_index() + 1)
	host_manual_btn.pressed.connect(_on_host_manual)
	var join_manual_btn := _ensure_menu_button("JoinManualButton", "Join WebRTC (paste offer)", play_column)
	play_column.move_child(join_manual_btn, host_manual_btn.get_index() + 1)
	join_manual_btn.pressed.connect(_on_join_manual)
	host_btn.pressed.connect(_on_host)
	join_btn.pressed.connect(_on_join)
	if is_instance_valid(editor_btn):
		editor_btn.pressed.connect(_on_editor)
	var settings_btn := _ensure_menu_button("SettingsButton", "Settings (Audio, Access & Controls)", options_column)
	settings_btn.pressed.connect(_open_settings)
	var replay_btn := _ensure_menu_button("ReplayButton", "Watch Saved Replay", options_column)
	replay_btn.pressed.connect(_open_replay)
	var lockstep_btn := _ensure_menu_button("LockstepButton", "Lockstep Net Self-Test", options_column)
	lockstep_btn.pressed.connect(_open_lockstep_dialog)
	_refresh_labels()
	_build_custom_map_picker()
	var version_label := get_node_or_null("MenuPanel/Margin/VBox/VersionLabel") as Label
	if version_label != null:
		version_label.text = "v%s (%s)" % [VersionInfo.version(), VersionInfo.commit_sha()]
		if GameManager.mods_loaded > 0:
			version_label.text += " · %d modded unit(s)" % GameManager.mods_loaded

func _build_custom_map_picker() -> void:
	if not is_instance_valid(options_column):
		return
	var paths := MapSerializer.list_saved_maps()
	if paths.is_empty():
		return
	custom_map_picker = OptionButton.new()
	custom_map_picker.name = "CustomMapPicker"
	custom_map_picker.add_item("Custom Map: quick map")
	for path in paths:
		custom_map_picker.add_item(path.get_file())
	custom_map_picker.item_selected.connect(_on_custom_map_selected)
	options_column.add_child(custom_map_picker)
	var map_button := options_column.get_node_or_null("MapButton")
	if map_button != null:
		options_column.move_child(custom_map_picker, map_button.get_index() + 1)

func _on_custom_map_selected(index: int) -> void:
	var paths := MapSerializer.list_saved_maps()
	custom_map_path = paths[index - 1] if index > 0 and index <= paths.size() else "user://custom_map.bwm"

func _open_settings() -> void:
	var existing := get_node_or_null("SettingsDialog")
	if existing != null and is_instance_valid(existing):
		(existing as AcceptDialog).popup_centered(Vector2i(620, 640))
		return
	var dialog := SettingsDialog.new()
	dialog.name = "SettingsDialog"
	add_child(dialog)
	dialog.popup_centered(Vector2i(620, 640))

func _open_replay() -> void:
	var viewer := get_node_or_null("ReplayViewer")
	if viewer == null:
		viewer = ReplayViewer.new()
		viewer.name = "ReplayViewer"
		add_child(viewer)
	viewer.popup_centered(Vector2i(720, 560))

func _open_lockstep_dialog() -> void:
	var dialog: LockstepDialogRef = get_node_or_null("LockstepDialog") as LockstepDialogRef
	if dialog == null or not is_instance_valid(dialog):
		dialog = LockstepDialogRef.new()
		dialog.name = "LockstepDialog"
		add_child(dialog)
	dialog.refresh_live_status()
	dialog.popup_centered(Vector2i(600, 340))

func _ensure_menu_button(node_name: String, text: String, parent: VBoxContainer) -> Button:
	var btn := parent.get_node_or_null(node_name) as Button
	if btn == null:
		btn = Button.new()
		btn.name = node_name
		btn.text = text
		parent.add_child(btn)
	return btn

func _refresh_labels() -> void:
	if is_instance_valid(difficulty_btn):
		difficulty_btn.text = "AI Difficulty: %s" % AI.difficulty_name(selected_difficulty)
	if is_instance_valid(faction_btn):
		faction_btn.text = "Your Corp: %s" % Faction.name_of(selected_faction)
	if is_instance_valid(faction_blurb_label):
		var pc: Dictionary = Faction.pros_cons(selected_faction)
		var parts: Array[String] = []
		for pro in pc.get("pros", []):
			parts.append("+ %s" % String(pro))
		for con in pc.get("cons", []):
			parts.append("− %s" % String(con))
		faction_blurb_label.text = " · ".join(parts)
	if is_instance_valid(spectator_side_a_btn):
		spectator_side_a_btn.text = "Spectator AI Side A: %s" % Faction.name_of(selected_spectator_side_a)
	if is_instance_valid(spectator_faction_btn):
		spectator_faction_btn.text = "AI Opponent / Side B: %s" % Faction.name_of(selected_spectator_faction)
	if is_instance_valid(map_btn):
		map_btn.text = "Map: %s" % MAP_OPTIONS[selected_map_type % MAP_OPTIONS.size()]
	if is_instance_valid(soundtrack_btn):
		soundtrack_btn.text = "Soundtrack: %s" % AudioManager.soundtrack_label(AudioManager.soundtrack)
	if is_instance_valid(campaign_btn):
		var completed: int = SettingsManager.campaign_progress()
		var next_idx: int = CampaignRef.next_mission_index(completed)
		if next_idx < 0:
			campaign_btn.text = "Campaign: Complete! (replay M1)"
		else:
			campaign_btn.text = "Campaign M%d: %s" % [next_idx + 1, String(CampaignRef.mission_at(next_idx).get("title", ""))]

func _on_cycle_difficulty() -> void:
	selected_difficulty = (selected_difficulty + 1) % 3
	_refresh_labels()

func _on_cycle_faction() -> void:
	# Human seats are strictly limited to the four corporations (IDs 0-3).
	selected_faction = (selected_faction + 1) % Faction.human_ids().size()
	_refresh_labels()

func _on_cycle_spectator_side_a_faction() -> void:
	selected_spectator_side_a = (selected_spectator_side_a + 1) % Faction.ai_ids().size()
	_refresh_labels()

func _on_cycle_spectator_faction() -> void:
	# AI opponent / spectator Side B may play any corporation or NPC faction (IDs 0-7).
	selected_spectator_faction = (selected_spectator_faction + 1) % Faction.ai_ids().size()
	_refresh_labels()

func _on_cycle_map() -> void:
	# Browsing the menu must not change global match state; the skirmish
	# handler pins the map type when the match actually starts.
	selected_map_type = (selected_map_type + 1) % MAP_OPTIONS.size()
	_refresh_labels()

func _on_cycle_soundtrack() -> void:
	# Persist through SettingsManager so the live stream, the next match and
	# user://settings.cfg all agree on the selected faction bed.
	SettingsManager.set_setting("soundtrack", AudioManager.next_soundtrack())
	_refresh_labels()

func _load_selected_map() -> Dictionary:
	if selected_map_type != 3:
		return {"ok": true, "map": null}
	var result := MapSerializer.load_with_result(custom_map_path)
	if not bool(result.get("ok", false)):
		status.text = "Cannot load %s: %s" % [custom_map_path, String(result.get("reason", "unknown error"))]
		return {"ok": false, "map": null}
	var custom_map := result.get("map", null) as MapData
	if not bool(result.get("playable", false)):
		status.text = "Custom map is not playable: %s" % String(result.get("playability_reason", "unknown issue"))
		return {"ok": false, "map": null}
	return {"ok": true, "map": custom_map}

func _on_skirmish() -> void:
	NetworkManager.leave()
	var loaded := _load_selected_map()
	if not bool(loaded["ok"]):
		return
	var human_fac := clampi(selected_faction, 0, 3)
	var ai_fac := clampi(selected_spectator_faction, 0, 7)
	GameManager.start_single_player(selected_difficulty, loaded["map"], human_fac, ai_fac, selected_map_type)
	status.text = "Starting Single Player vs %s (%s AI)..." % [
		Faction.name_of(ai_fac), AI.difficulty_name(selected_difficulty),
	]
	_start_game()

## Guided onboarding match: Easy AI opponent plus the in-game objective
## label (see Tutorial core module). Uses the menu's faction/map picks.
func _on_tutorial() -> void:
	NetworkManager.leave()
	var loaded := _load_selected_map()
	if not bool(loaded["ok"]):
		return
	var human_fac := clampi(selected_faction, 0, 3)
	var ai_fac := clampi(selected_spectator_faction, 0, 7)
	GameManager.start_single_player(AI.Difficulty.EASY, loaded["map"], human_fac, ai_fac, selected_map_type, true)
	status.text = "Starting Tutorial vs %s (Easy AI)..." % Faction.name_of(ai_fac)
	_start_game()

## Campaign entry: resumes at the first uncompleted mission (persisted
## in SettingsManager.campaign_progress); a finished campaign replays M1.
func _on_campaign() -> void:
	NetworkManager.leave()
	var idx: int = CampaignRef.next_mission_index(SettingsManager.campaign_progress())
	var replaying := false
	if idx < 0:
		idx = 0
		replaying = true
	var mission: Dictionary = CampaignRef.mission_at(idx)
	if mission.is_empty():
		return
	var human_fac := clampi(selected_faction, 0, 3)
	GameManager.start_single_player(
		int(mission.get("difficulty", 1)), null, human_fac,
		clampi(int(mission.get("ai_faction", 1)), 0, 7),
		clampi(int(mission.get("map_type", 2)), 0, 3),
		false, idx,
	)
	status.text = "Campaign M%d: %s%s — %s" % [
		idx + 1, String(mission.get("title", "")),
		" (replay)" if replaying else "",
		String(mission.get("briefing", "")),
	]
	_start_game()

func _on_spectator() -> void:
	NetworkManager.leave()
	var loaded := _load_selected_map()
	if not bool(loaded["ok"]):
		return
	GameManager.start_spectator(
		selected_difficulty, loaded["map"], selected_spectator_side_a,
		selected_spectator_faction, selected_map_type,
	)
	status.text = "Spectating %s vs %s (%s AI, view only)..." % [
		Faction.name_of(selected_spectator_side_a), Faction.name_of(selected_spectator_faction),
		AI.difficulty_name(selected_difficulty),
	]
	_start_game()

func _on_host():
	var err = NetworkManager.host_game(NetworkManager.DEFAULT_PORT, _player_name(), _passcode())
	if err == OK:
		GameManager.match_mode = GameManager.Mode.MULTIPLAYER
		status.text = "Hosting on %d..." % NetworkManager.DEFAULT_PORT
		SceneManager.goto_scene("res://scenes/lobby.tscn")
	else:
		status.text = "Host failed (is port %d already in use?)" % NetworkManager.DEFAULT_PORT

## Pure manual WebRTC host: no listening port needed. The lobby scene's
## manual panel carries the copy/paste offer exchange with the guest.
func _on_host_manual() -> void:
	var err: Error = NetworkManager.start_manual_host(_player_name())
	if err != OK:
		status.text = "Manual host failed (error %d)" % err
		return
	status.text = "Manual WebRTC host up — copy YOUR signal lines (lobby) to the guest."
	SceneManager.goto_scene("res://scenes/lobby.tscn")

## Pure manual guest: open the lobby scene and paste the host's signal
## lines (snapshot + offer) into the manual panel to bootstrap.
func _on_join_manual() -> void:
	NetworkManager.leave()
	status.text = "Paste the host's signal lines into Manual Signal In, then Apply."
	SceneManager.goto_scene("res://scenes/lobby.tscn")

func _on_join():
	var address: String = ip_edit.text.strip_edges()
	if not NetSecurity.is_valid_address(address):
		status.text = "Enter a valid host address"
		return
	var err = NetworkManager.join_game(address, NetworkManager.DEFAULT_PORT, _player_name(), _passcode())
	if err == OK:
		GameManager.match_mode = GameManager.Mode.MULTIPLAYER
		status.text = "Connecting to %s..." % NetSecurity.mask_address(address)
		SceneManager.goto_scene("res://scenes/lobby.tscn")
	else:
		status.text = "Join failed"

func _player_name() -> String:
	var raw: String = "Commander"
	if is_instance_valid(name_edit) and not name_edit.text.strip_edges().is_empty():
		raw = name_edit.text
	var clean := NetSecurity.sanitize_name(raw)
	return clean if not clean.is_empty() else "Commander"

func _passcode() -> String:
	if not is_instance_valid(passcode_edit):
		return ""
	return String(passcode_edit.text.strip_edges())

func _start_game():
	SceneManager.goto_scene("res://scenes/game.tscn")

func _on_editor() -> void:
	GameManager.match_mode = GameManager.Mode.MAP_EDITOR
	SceneManager.goto_scene("res://scenes/map_editor.tscn")
