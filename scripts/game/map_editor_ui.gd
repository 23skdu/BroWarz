# scripts/game/map_editor_ui.gd
class_name MapEditorUI
extends RefCounted

## Map editor UI construction extracted from map_editor.gd. Builds the
## top bar, tool rail, inspector pane, status bar and dialogs on the
## owning editor via duck-typed references, preserving every historic
## node name/var the editor and tests rely on.

const TOOL_TERRAIN: int = 0
const TOOL_FLOOD_FILL: int = 1
const TOOL_HQ: int = 2
const TOOL_DEPOSIT: int = 3
const TOOL_ERASE: int = 4
const RESOURCE_NAMES: Array[String] = ["Oil", "Iron", "Geothermal", "Food"]

static func add_btn(parent: Node, label_text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = label_text
	b.pressed.connect(cb)
	parent.add_child(b)
	return b

static func add_heading(parent: Node, text: String) -> Label:
	var lbl := Label.new()
	lbl.text = text
	lbl.modulate = Color(0.76, 0.88, 1.0, 1.0)
	parent.add_child(lbl)
	return lbl

static func build(editor) -> void:
	var ui := CanvasLayer.new()
	ui.name = "EditorUI"
	editor.add_child(ui)

	var root := VBoxContainer.new()
	root.name = "EditorRoot"
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.add_child(root)

	# --- Top Menu & Action Bar ------------------------------------------------
	var top_panel := PanelContainer.new()
	top_panel.name = "TopBar"
	root.add_child(top_panel)

	var top_bar := HBoxContainer.new()
	top_bar.add_theme_constant_override("separation", 6)
	top_panel.add_child(top_bar)

	editor.editor_title_label = Label.new()
	editor.editor_title_label.name = "EditorTitleLabel"
	editor.editor_title_label.text = "Map Editor — %s" % editor.map_data.name
	top_bar.add_child(editor.editor_title_label)

	add_btn(top_bar, "New", Callable(editor, "_request_new_map"))
	var w_label := Label.new()
	w_label.text = "W"
	top_bar.add_child(w_label)
	editor.width_spin = SpinBox.new()
	editor.width_spin.name = "WidthSpin"
	editor.width_spin.min_value = 16.0
	editor.width_spin.max_value = 512.0
	editor.width_spin.step = 16.0
	editor.width_spin.value = float(editor.map_data.width) if editor.map_data != null else 128.0
	editor.width_spin.custom_minimum_size = Vector2(74, 0)
	top_bar.add_child(editor.width_spin)
	var h_label := Label.new()
	h_label.text = "H"
	top_bar.add_child(h_label)
	editor.height_spin = SpinBox.new()
	editor.height_spin.name = "HeightSpin"
	editor.height_spin.min_value = 16.0
	editor.height_spin.max_value = 512.0
	editor.height_spin.step = 16.0
	editor.height_spin.value = float(editor.map_data.height) if editor.map_data != null else 128.0
	editor.height_spin.custom_minimum_size = Vector2(74, 0)
	top_bar.add_child(editor.height_spin)
	add_btn(top_bar, "Save", Callable(editor, "_save_map"))
	add_btn(top_bar, "Save As…", Callable(editor, "_open_save_dialog"))
	add_btn(top_bar, "Browse…", Callable(editor, "_open_load_dialog"))
	add_btn(top_bar, "Load", Callable(editor, "_load_map"))
	add_btn(top_bar, "Quick Map", Callable(editor, "_load_default_map"))

	editor.undo_btn = add_btn(top_bar, "Undo [Ctrl+Z]", Callable(editor, "undo"))
	editor.undo_btn.name = "UndoButton"
	editor.redo_btn = add_btn(top_bar, "Redo [Ctrl+Y]", Callable(editor, "redo"))
	editor.redo_btn.name = "RedoButton"

	add_btn(top_bar, "Validate", Callable(editor, "_validate_current_map"))
	add_btn(top_bar, "Play vs AI", Callable(editor, "_test_play_map"))
	add_btn(top_bar, "Main Menu", Callable(editor, "_request_main_menu"))

	# --- Three-Pane HSplitContainer Workspace ---------------------------------
	editor.workspace_split = HSplitContainer.new()
	editor.workspace_split.name = "WorkspaceSplit"
	editor.workspace_split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	editor.workspace_split.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(editor.workspace_split)

	# Left Pane: Tool Rail
	var left_panel := PanelContainer.new()
	left_panel.name = "ToolRail"
	left_panel.custom_minimum_size = Vector2(226, 0)
	editor.workspace_split.add_child(left_panel)

	var left_scroll := ScrollContainer.new()
	left_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left_panel.add_child(left_scroll)

	var left_box := VBoxContainer.new()
	left_box.custom_minimum_size = Vector2(210, 0)
	left_box.add_theme_constant_override("separation", 6)
	left_scroll.add_child(left_box)

	add_heading(left_box, "Tools")
	var tool_grid := GridContainer.new()
	tool_grid.columns = 2
	left_box.add_child(tool_grid)
	add_btn(tool_grid, "Terrain Brush", func(): editor._select_tool(TOOL_TERRAIN, 0, 0))
	add_btn(tool_grid, "Flood Fill", func(): editor._select_tool(TOOL_FLOOD_FILL, 0, 0))
	add_btn(tool_grid, "Erase Marker", func(): editor._select_tool(TOOL_ERASE, 0, 0))
	add_btn(tool_grid, "Fill All", Callable(editor, "_fill_entire_map"))

	add_heading(left_box, "Terrain Palette")
	var terrain_grid := GridContainer.new()
	terrain_grid.columns = 2
	left_box.add_child(terrain_grid)
	var terrains := [
		["Plains", MapData.Terrain.PLAINS],
		["Forest", MapData.Terrain.FOREST],
		["Desert", MapData.Terrain.DESERT],
		["Water (Sea)", MapData.Terrain.SEA],
		["River", MapData.Terrain.RIVER],
		["Mountain", MapData.Terrain.MOUNTAIN],
		["Hills", MapData.Terrain.HILLS],
		["Swamp", MapData.Terrain.SWAMP],
		["Urban", MapData.Terrain.URBAN],
		["Road", MapData.Terrain.ROAD],
		["Bridge", MapData.Terrain.BRIDGE],
		["Wasteland", MapData.Terrain.WASTELAND],
	]
	for t in terrains:
		var tid: int = int(t[1])
		add_btn(terrain_grid, String(t[0]), func():
			editor.selected_terrain = tid
			if editor.selected_tool != TOOL_FLOOD_FILL:
				editor.selected_tool = TOOL_TERRAIN
			editor._set_status("Selected terrain: %s" % MapData.terrain_name(tid))
		)

	add_heading(left_box, "Brush & Symmetry")
	editor.brush_btn = add_btn(left_box, "Tile Brush: 1", Callable(editor, "_cycle_brush_size"))
	editor.brush_slider = HSlider.new()
	editor.brush_slider.name = "BrushSizeSlider"
	editor.brush_slider.min_value = 1.0
	editor.brush_slider.max_value = 4.0
	editor.brush_slider.step = 1.0
	editor.brush_slider.value = float(editor.brush_radius)
	editor.brush_slider.value_changed.connect(func(v: float):
		editor.brush_radius = clampi(int(round(v)), 1, 4)
		if is_instance_valid(editor.brush_btn):
			editor.brush_btn.text = "Tile Brush: %d" % editor.brush_radius
	)
	left_box.add_child(editor.brush_slider)

	var mirror_x_btn := CheckButton.new()
	mirror_x_btn.name = "MirrorXToggle"
	mirror_x_btn.text = "Mirror-X Symmetry"
	mirror_x_btn.toggled.connect(func(on: bool):
		editor.mirror_x = on
		editor._set_status("Mirror-X symmetry %s." % ("enabled" if on else "disabled"))
	)
	left_box.add_child(mirror_x_btn)

	var mirror_y_btn := CheckButton.new()
	mirror_y_btn.name = "MirrorYToggle"
	mirror_y_btn.text = "Mirror-Y Symmetry"
	mirror_y_btn.toggled.connect(func(on: bool):
		editor.mirror_y = on
		editor._set_status("Mirror-Y symmetry %s." % ("enabled" if on else "disabled"))
	)
	left_box.add_child(mirror_y_btn)

	var grid_btn := CheckButton.new()
	grid_btn.name = "GridOverlayToggle"
	grid_btn.text = "Tile Grid Overlay"
	grid_btn.toggled.connect(func(on: bool):
		editor.show_grid = on
		editor.queue_redraw()
	)
	left_box.add_child(grid_btn)

	add_heading(left_box, "Zoom Controls")
	var zoom_row := HBoxContainer.new()
	left_box.add_child(zoom_row)
	add_btn(zoom_row, "-", func(): editor._adjust_zoom(0.85))
	editor.zoom_label = Label.new()
	editor.zoom_label.name = "ZoomLabel"
	editor.zoom_label.text = "100%"
	editor.zoom_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	editor.zoom_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	zoom_row.add_child(editor.zoom_label)
	add_btn(zoom_row, "+", func(): editor._adjust_zoom(1.18))
	add_btn(zoom_row, "1:1", func(): editor._set_zoom(1.0))

	add_heading(left_box, "HQ Spawns & Deposits")
	var hq_grid := GridContainer.new()
	hq_grid.columns = 2
	left_box.add_child(hq_grid)
	for team in range(MapData.MAX_TEAMS):
		var t_idx: int = team
		add_btn(hq_grid, "HQ Team %d" % team, func(): editor._select_tool(TOOL_HQ, t_idx, 0))
	var dep_grid := GridContainer.new()
	dep_grid.columns = 2
	left_box.add_child(dep_grid)
	for resource in range(RESOURCE_NAMES.size()):
		var r_idx: int = resource
		add_btn(dep_grid, RESOURCE_NAMES[resource], func(): editor._select_tool(TOOL_DEPOSIT, 0, r_idx))

	# Center + Right split so the center canvas stays click-through and right inspector docks cleanly
	var right_split := HSplitContainer.new()
	right_split.name = "CanvasInspectorSplit"
	right_split.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right_split.mouse_filter = Control.MOUSE_FILTER_IGNORE
	editor.workspace_split.add_child(right_split)

	var canvas_spacer := Control.new()
	canvas_spacer.name = "CanvasViewport"
	canvas_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	canvas_spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	canvas_spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	right_split.add_child(canvas_spacer)

	# Right Pane: Inspector (Metadata, Stats, Live Validation, Files, Recent Maps)
	var right_panel := PanelContainer.new()
	right_panel.name = "InspectorPane"
	right_panel.custom_minimum_size = Vector2(280, 0)
	right_split.add_child(right_panel)

	var right_scroll := ScrollContainer.new()
	right_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right_panel.add_child(right_scroll)

	var right_box := VBoxContainer.new()
	right_box.custom_minimum_size = Vector2(262, 0)
	right_box.add_theme_constant_override("separation", 6)
	right_scroll.add_child(right_box)

	add_heading(right_box, "Metadata")
	editor.map_name_edit = LineEdit.new()
	editor.map_name_edit.name = "MapNameEdit"
	editor.map_name_edit.placeholder_text = "Map Name"
	editor.map_name_edit.text = editor.map_data.name
	editor.map_name_edit.text_changed.connect(func(_v: String): editor._mark_dirty())
	right_box.add_child(editor.map_name_edit)

	editor.author_edit = LineEdit.new()
	editor.author_edit.name = "AuthorEdit"
	editor.author_edit.placeholder_text = "Author"
	editor.author_edit.text = editor.map_data.author
	editor.author_edit.text_changed.connect(func(_v: String): editor._mark_dirty())
	right_box.add_child(editor.author_edit)

	add_heading(right_box, "Map File & Recent Maps")
	editor.map_path_edit = LineEdit.new()
	editor.map_path_edit.name = "MapPathEdit"
	editor.map_path_edit.placeholder_text = "user://maps/my_map.bwm"
	editor.map_path_edit.text = "%s/%s.bwm" % [MapSerializer.MAPS_DIR, MapSerializer.sanitize_filename(editor.map_data.name)]
	right_box.add_child(editor.map_path_edit)

	editor.saved_map_picker = OptionButton.new()
	editor.saved_map_picker.name = "SavedMapPicker"
	editor.saved_map_picker.item_selected.connect(Callable(editor, "_on_saved_map_selected"))
	right_box.add_child(editor.saved_map_picker)
	editor._refresh_saved_map_picker()

	editor.recent_maps_picker = OptionButton.new()
	editor.recent_maps_picker.name = "RecentMapsPicker"
	editor.recent_maps_picker.item_selected.connect(Callable(editor, "_on_recent_map_selected"))
	right_box.add_child(editor.recent_maps_picker)
	editor._refresh_recent_maps_picker()

	add_heading(right_box, "Share Code (BWM1)")
	editor.share_code_edit = LineEdit.new()
	editor.share_code_edit.name = "ShareCodeEdit"
	editor.share_code_edit.placeholder_text = "Paste or Copy Share Code (BWM1:...)"
	right_box.add_child(editor.share_code_edit)
	var share_row := HBoxContainer.new()
	right_box.add_child(share_row)
	add_btn(share_row, "Copy Code", Callable(editor, "_export_share_code"))
	add_btn(share_row, "Import Code", Callable(editor, "_import_share_code"))

	add_heading(right_box, "Map Stats")
	editor.stats_label = Label.new()
	editor.stats_label.name = "MapStatsLabel"
	editor.stats_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	right_box.add_child(editor.stats_label)

	add_heading(right_box, "Live Validation")
	editor.validation_panel = PanelContainer.new()
	editor.validation_panel.name = "ValidationPanel"
	right_box.add_child(editor.validation_panel)
	editor.validation_label = Label.new()
	editor.validation_label.name = "ValidationChecklistLabel"
	editor.validation_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	editor.validation_panel.add_child(editor.validation_label)

	# --- Bottom Status Bar ----------------------------------------------------
	var status_panel := PanelContainer.new()
	status_panel.name = "StatusBar"
	root.add_child(status_panel)
	editor.status_label = Label.new()
	editor.status_label.name = "StatusLabel"
	editor.status_label.text = "Map Editor — LMB Paint/Place | Wheel Zoom | WASD/Arrows Pan | Ctrl+Z/Y Undo/Redo"
	status_panel.add_child(editor.status_label)

	# --- Native FileDialog & ConfirmationDialog -------------------------------
	editor.file_dialog = FileDialog.new()
	editor.file_dialog.name = "MapFileDialog"
	editor.file_dialog.access = FileDialog.ACCESS_USERDATA
	editor.file_dialog.filters = PackedStringArray(["*.bwm ; BroWarz Map"])
	editor.file_dialog.current_dir = MapSerializer.MAPS_DIR
	editor.file_dialog.file_selected.connect(Callable(editor, "_on_file_dialog_selected"))
	ui.add_child(editor.file_dialog)

	editor.confirm_dialog = ConfirmationDialog.new()
	editor.confirm_dialog.name = "EditorConfirmDialog"
	editor.confirm_dialog.confirmed.connect(Callable(editor, "_on_confirm_accepted"))
	ui.add_child(editor.confirm_dialog)
