# scripts/game/map_editor.gd
extends Node2D

const MapEditorUIRef := preload("res://scripts/game/map_editor_ui.gd")
const MapEditorFilesRef := preload("res://scripts/game/map_editor_files.gd")
const CameraBoundsRef := preload("res://scripts/core/camera_bounds.gd")

var map_data: MapData
var terrain_image: Image
var terrain_texture: ImageTexture
var terrain_sprite: Sprite2D
var camera: Camera2D
var selected_terrain: int = MapData.Terrain.PLAINS
var brush_radius: int = 1
var painting: bool = false
var hover_tile: Vector2i = Vector2i(-1, -1)

enum Tool { TERRAIN, FLOOD_FILL, HQ, DEPOSIT, ERASE }
var selected_tool: int = Tool.TERRAIN
var selected_team: int = 0
var selected_resource: int = 0

var mirror_x: bool = false
var mirror_y: bool = false
var show_grid: bool = false
var dirty: bool = false
var undo_stack: Array[Dictionary] = []
var redo_stack: Array[Dictionary] = []
var _stroke_recorded: bool = false
var _pending_confirm_action: String = ""
var _pending_save_path: String = ""
var _pending_confirm_callable: Callable = Callable()
var width_spin: SpinBox
var height_spin: SpinBox

const MAX_UNDO_STEPS: int = 30
const MIN_ZOOM: float = 0.45
const MAX_ZOOM: float = 2.0
const TILE_SIZE: float = 16.0
const TERRAIN_PPT: int = 4
const RESOURCE_NAMES := ["Oil", "Iron", "Geothermal", "Food"]
const RESOURCE_COLORS := [
	Color(0.15, 0.65, 1.0), Color(0.85, 0.85, 0.9),
	Color(0.35, 0.95, 0.55), Color(1.0, 0.75, 0.25),
]
const STATUS_INFO := 0
const STATUS_OK := 1
const STATUS_WARN := 2
const STATUS_ERROR := 3
const STATUS_COLORS := [
	Color(0.85, 0.89, 0.95), Color(0.48, 0.94, 0.62),
	Color(1.0, 0.82, 0.38), Color(1.0, 0.45, 0.42),
]

var workspace_split: HSplitContainer
var editor_title_label: Label
var map_name_edit: LineEdit
var author_edit: LineEdit
var map_path_edit: LineEdit
var saved_map_picker: OptionButton
var recent_maps_picker: OptionButton
var share_code_edit: LineEdit
var status_label: Label
var brush_btn: Button
var brush_slider: HSlider
var zoom_label: Label
var stats_label: Label
var validation_panel: PanelContainer
var validation_label: Label
var undo_btn: Button
var redo_btn: Button
var file_dialog: FileDialog
var confirm_dialog: ConfirmationDialog
var _file_dialog_mode: String = "save"

func _ready() -> void:
	if GameManager.current_map != null and GameManager.match_mode == GameManager.Mode.MAP_EDITOR:
		map_data = GameManager.current_map
	else:
		map_data = MapData.new(128, 128)
		map_data.name = "Custom Battlefield"
		map_data.author = "Commander"
	camera = Camera2D.new()
	add_child(camera)
	_center_camera_on_map()

	terrain_image = UnitVisual.build_terrain_map_image(map_data, TERRAIN_PPT)
	terrain_texture = ImageTexture.create_from_image(terrain_image)
	terrain_sprite = Sprite2D.new()
	terrain_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	terrain_sprite.texture = terrain_texture
	terrain_sprite.scale = Vector2(TILE_SIZE / float(TERRAIN_PPT), TILE_SIZE / float(TERRAIN_PPT))
	terrain_sprite.centered = false
	terrain_sprite.z_index = -5
	add_child(terrain_sprite)

	_build_ui()
	_refresh_inspector()
	_refresh_undo_buttons()

func _exit_tree() -> void:
	undo_stack.clear()
	redo_stack.clear()

func _build_ui() -> void:
	MapEditorUIRef.build(self)

func _set_status(msg: String, severity: int = STATUS_INFO) -> void:
	if is_instance_valid(status_label):
		status_label.text = msg
		var tint: Color = STATUS_COLORS[clampi(severity, 0, STATUS_COLORS.size() - 1)]
		status_label.modulate = tint

func _mark_dirty() -> void:
	dirty = true
	_refresh_title()

func _clear_dirty() -> void:
	dirty = false
	_refresh_title()

func _refresh_title() -> void:
	if is_instance_valid(editor_title_label):
		var mname := map_name_edit.text.strip_edges() if is_instance_valid(map_name_edit) and not map_name_edit.text.strip_edges().is_empty() else map_data.name
		editor_title_label.text = "Map Editor — %s%s" % [mname, " *" if dirty else ""]

func _capture_snapshot() -> Dictionary:
	return {
		"tiles": map_data.tiles.duplicate(),
		"hq_spawns": map_data.hq_spawns.duplicate(true),
		"deposits": map_data.deposits.duplicate(true),
	}

func _restore_snapshot(snap: Dictionary) -> void:
	if snap.is_empty():
		return
	map_data.tiles = (snap["tiles"] as PackedByteArray).duplicate()
	map_data.hq_spawns = (snap["hq_spawns"] as Array).duplicate(true)
	map_data.deposits = (snap["deposits"] as Array).duplicate(true)
	_refresh_image()
	_refresh_inspector()

func push_undo_snapshot() -> void:
	undo_stack.append(_capture_snapshot())
	if undo_stack.size() > MAX_UNDO_STEPS:
		undo_stack.pop_front()
	redo_stack.clear()
	_refresh_undo_buttons()

func undo() -> bool:
	if undo_stack.is_empty():
		_set_status("Nothing to undo.", STATUS_WARN)
		return false
	redo_stack.append(_capture_snapshot())
	if redo_stack.size() > MAX_UNDO_STEPS:
		redo_stack.pop_front()
	var prev: Dictionary = undo_stack.pop_back()
	_restore_snapshot(prev)
	_mark_dirty()
	_refresh_undo_buttons()
	_set_status("Undid last map edit (%d undo left)." % undo_stack.size(), STATUS_INFO)
	return true

func redo() -> bool:
	if redo_stack.is_empty():
		_set_status("Nothing to redo.", STATUS_WARN)
		return false
	undo_stack.append(_capture_snapshot())
	if undo_stack.size() > MAX_UNDO_STEPS:
		undo_stack.pop_front()
	var nxt: Dictionary = redo_stack.pop_back()
	_restore_snapshot(nxt)
	_mark_dirty()
	_refresh_undo_buttons()
	_set_status("Redid map edit (%d redo left)." % redo_stack.size(), STATUS_INFO)
	return true

func _refresh_undo_buttons() -> void:
	if is_instance_valid(undo_btn):
		undo_btn.disabled = undo_stack.is_empty()
	if is_instance_valid(redo_btn):
		redo_btn.disabled = redo_stack.is_empty()

func _refresh_inspector() -> void:
	_refresh_title()
	var res := MapData.validate_map(map_data)
	var valid := bool(res["ok"])
	if is_instance_valid(stats_label):
		stats_label.text = "Size: %dx%d | Land: %d | Water: %d\nSpawns: %d | Deposits: %d" % [
			map_data.width, map_data.height, int(res["land_tiles"]), int(res["water_tiles"]),
			int(res["spawns"]), int(res["deposits"]),
		]
	if is_instance_valid(validation_label):
		var dim_ok := map_data.width >= 16 and map_data.height >= 16 and map_data.tiles.size() == map_data.width * map_data.height
		var land_ok := int(res["land_tiles"]) >= 64
		var spawns_ok := int(res["spawns"]) >= 2
		var path_ok := bool(res["connected"])
		var bal_ok := bool(res["balanced"])
		var lines := PackedStringArray([
			"[%s] Dimensions %dx%d" % ["PASS" if dim_ok else "FAIL", map_data.width, map_data.height],
			"[%s] Playable Land >= 64 (%d)" % ["PASS" if land_ok else "FAIL", int(res["land_tiles"])],
			"[%s] HQ Spawns >= 2 (%d)" % ["PASS" if spawns_ok else "FAIL", int(res["spawns"])],
			"[%s] Spawn Connectivity" % ("PASS" if path_ok else "FAIL"),
			"[%s] Resource Balance" % ("PASS" if bal_ok else "FAIL"),
			"Summary: %s" % String(res["reason"]),
		])
		validation_label.text = "\n".join(lines)
		validation_label.modulate = STATUS_COLORS[STATUS_OK] if valid else STATUS_COLORS[STATUS_WARN]

func _cycle_brush_size() -> void:
	brush_radius = 1 if brush_radius >= 4 else (brush_radius + 1)
	if is_instance_valid(brush_btn):
		brush_btn.text = "Tile Brush: %d" % brush_radius
	if is_instance_valid(brush_slider):
		brush_slider.set_value_no_signal(float(brush_radius))

## Keep the camera center over the map (shared math with the game scene).
func _clamp_camera_pan() -> void:
	if camera == null or map_data == null:
		return
	var world := Vector2(float(map_data.width) * TILE_SIZE, float(map_data.height) * TILE_SIZE)
	camera.position = CameraBoundsRef.clamp_position(camera.position, world, get_viewport_rect().size, camera.zoom.x)

func _center_camera_on_map() -> void:
	if camera == null or map_data == null:
		return
	camera.position = Vector2(float(map_data.width) * TILE_SIZE * 0.5, float(map_data.height) * TILE_SIZE * 0.5)
	_clamp_camera_pan()

func _set_zoom(z: float) -> void:
	if camera == null:
		return
	var clamped := clampf(z, MIN_ZOOM, MAX_ZOOM)
	camera.zoom = Vector2(clamped, clamped)
	_clamp_camera_pan()
	if is_instance_valid(zoom_label):
		zoom_label.text = "%d%%" % int(round(clamped * 100.0))
	queue_redraw()

func _adjust_zoom(factor: float) -> void:
	if camera == null:
		return
	_set_zoom(camera.zoom.x * factor)

func _select_tool(tool: int, team: int, resource: int) -> void:
	selected_tool = tool
	selected_team = team
	selected_resource = resource
	match tool:
		Tool.TERRAIN:
			_set_status("Terrain brush selected (%s)." % MapData.terrain_name(selected_terrain))
		Tool.FLOOD_FILL:
			_set_status("Flood fill selected (%s). Click any region to fill." % MapData.terrain_name(selected_terrain))
		Tool.HQ:
			_set_status("Click a tile to place Team %d's HQ spawn." % team)
		Tool.DEPOSIT:
			_set_status("Click a tile to place a %s deposit." % RESOURCE_NAMES[resource])
		Tool.ERASE:
			_set_status("Click a tile to erase an HQ spawn or deposit marker.")

func _symmetric_coords(tx: int, ty: int) -> Array[Vector2i]:
	var pts: Array[Vector2i] = [Vector2i(tx, ty)]
	var mx := map_data.width - 1 - tx
	var my := map_data.height - 1 - ty
	if mirror_x:
		var p := Vector2i(mx, ty)
		if not pts.has(p):
			pts.append(p)
	if mirror_y:
		var p2 := Vector2i(tx, my)
		if not pts.has(p2):
			pts.append(p2)
	if mirror_x and mirror_y:
		var p3 := Vector2i(mx, my)
		if not pts.has(p3):
			pts.append(p3)
	return pts

func flood_fill(start_x: int, start_y: int, new_terrain: int) -> int:
	if map_data == null or not map_data.in_bounds(start_x, start_y):
		return 0
	var seeds := _symmetric_coords(start_x, start_y)
	var total_filled := 0
	for seed_pt in seeds:
		var target_terrain := map_data.get_terrain(seed_pt.x, seed_pt.y)
		if target_terrain == new_terrain:
			continue
		var queue: Array[Vector2i] = [seed_pt]
		var visited: Dictionary = {seed_pt: true}
		var head := 0
		while head < queue.size():
			var cur := queue[head]
			head += 1
			if map_data.set_terrain(cur.x, cur.y, new_terrain):
				total_filled += 1
			for nb in [
				Vector2i(cur.x + 1, cur.y), Vector2i(cur.x - 1, cur.y),
				Vector2i(cur.x, cur.y + 1), Vector2i(cur.x, cur.y - 1),
			]:
				if visited.has(nb) or not map_data.in_bounds(nb.x, nb.y):
					continue
				if map_data.get_terrain(nb.x, nb.y) == target_terrain:
					visited[nb] = true
					queue.append(nb)
	if total_filled > 0:
		_refresh_image()
		_mark_dirty()
		_refresh_inspector()
	return total_filled

func _fill_entire_map() -> void:
	# No-op suppression: filling with the already-everywhere terrain must
	# not push an undo snapshot, clear redo, or re-mark the map dirty.
	var any_different := false
	for t in map_data.tiles:
		if int(t) != selected_terrain:
			any_different = true
			break
	if not any_different:
		_set_status("Map is already filled with %s." % MapData.terrain_name(selected_terrain))
		return
	push_undo_snapshot()
	for i in range(map_data.tiles.size()):
		map_data.tiles[i] = selected_terrain
	_refresh_image()
	_mark_dirty()
	_refresh_inspector()
	_set_status("Filled entire map with %s." % MapData.terrain_name(selected_terrain))

func _screen_to_world(screen_pos: Vector2) -> Vector2:
	if camera == null:
		return screen_pos
	var offset := screen_pos - get_viewport_rect().size * 0.5
	return camera.position + Vector2(offset.x / maxf(0.01, camera.zoom.x), offset.y / maxf(0.01, camera.zoom.y))

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if Input.is_key_pressed(KEY_CTRL):
			if event.keycode == KEY_Z:
				if Input.is_key_pressed(KEY_SHIFT):
					redo()
				else:
					undo()
				return
			if event.keycode == KEY_Y:
				redo()
				return
			if event.keycode == KEY_S:
				_save_map()
				return
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP and event.pressed:
			_adjust_zoom(1.12)
			return
		if event.button_index == MOUSE_BUTTON_WHEEL_DOWN and event.pressed:
			_adjust_zoom(0.89)
			return
		if event.button_index == MOUSE_BUTTON_LEFT:
			painting = event.pressed
			if painting:
				_stroke_recorded = false
				_paint_at_screen(event.position)
			else:
				_stroke_recorded = false
	elif event is InputEventMouseMotion:
		var world_pos := _screen_to_world(event.position)
		hover_tile = Vector2i(int(world_pos.x / TILE_SIZE), int(world_pos.y / TILE_SIZE))
		if painting and selected_tool == Tool.TERRAIN:
			_paint_at_screen(event.position)
		queue_redraw()

func _process(delta: float) -> void:
	var pan := Vector2.ZERO
	if Input.is_key_pressed(SettingsManager.hotkey("camera_up")) or Input.is_key_pressed(KEY_UP): pan.y -= 1
	if Input.is_key_pressed(SettingsManager.hotkey("camera_down")) or Input.is_key_pressed(KEY_DOWN): pan.y += 1
	if Input.is_key_pressed(SettingsManager.hotkey("camera_left")) or Input.is_key_pressed(KEY_LEFT): pan.x -= 1
	if Input.is_key_pressed(SettingsManager.hotkey("camera_right")) or Input.is_key_pressed(KEY_RIGHT): pan.x += 1
	if pan != Vector2.ZERO and camera != null:
		camera.position += pan * float(SettingsManager.get_setting("camera_speed", 420.0)) * delta / maxf(0.25, camera.zoom.x)
		_clamp_camera_pan()
		if show_grid:
			queue_redraw()

func _paint_at_screen(screen_pos: Vector2) -> void:
	var world_pos := _screen_to_world(screen_pos)
	var center_tx := int(world_pos.x / TILE_SIZE)
	var center_ty := int(world_pos.y / TILE_SIZE)
	if not map_data.in_bounds(center_tx, center_ty):
		return
	if selected_tool == Tool.FLOOD_FILL:
		# No-op suppression: only record undo when some seed region would
		# actually change terrain.
		var would_change := false
		for seed_pt in _symmetric_coords(center_tx, center_ty):
			if map_data.get_terrain(seed_pt.x, seed_pt.y) != selected_terrain:
				would_change = true
				break
		if not would_change:
			return
		push_undo_snapshot()
		var filled := flood_fill(center_tx, center_ty, selected_terrain)
		if filled > 0:
			_set_status("Flood-filled %d tile(s) with %s." % [filled, MapData.terrain_name(selected_terrain)], STATUS_OK)
		return
	if selected_tool != Tool.TERRAIN:
		# No-op suppression for markers (re-placing an identical HQ/deposit
		# or erasing nothing must not pollute the undo stack).
		if not _marker_will_change(_symmetric_coords(center_tx, center_ty)):
			return
		push_undo_snapshot()
		_place_marker(center_tx, center_ty)
		return
	var changed := false
	var r := brush_radius - 1
	for dy in range(-r, r + 1):
		for dx in range(-r, r + 1):
			if dx * dx + dy * dy <= r * r + 1:
				for pt in _symmetric_coords(center_tx + dx, center_ty + dy):
					if not map_data.in_bounds(pt.x, pt.y):
						continue
					if map_data.get_terrain(pt.x, pt.y) == selected_terrain:
						continue
					if not _stroke_recorded:
						push_undo_snapshot()
						_stroke_recorded = true
					if map_data.set_terrain(pt.x, pt.y, selected_terrain):
						_update_tile_pixels(pt.x, pt.y)
						changed = true
	if changed:
		terrain_texture.update(terrain_image)
		_mark_dirty()
		_refresh_inspector()
		queue_redraw()

## Would placing/erasing the current tool at `pts` change anything?
## Mirrors _symmetric_coords ordering: [primary, mirror-x, mirror-y, diag].
func _marker_will_change(pts: Array[Vector2i]) -> bool:
	match selected_tool:
		Tool.HQ:
			for idx in range(pts.size()):
				var team := (selected_team + idx) % MapData.MAX_TEAMS
				if map_data.get_hq_spawn(team) != pts[idx]:
					return true
		Tool.DEPOSIT:
			for pt in pts:
				var exists := false
				for d in map_data.deposits:
					if int(d.get("x", -1)) == pt.x and int(d.get("y", -1)) == pt.y and int(d.get("type", -1)) == selected_resource:
						exists = true
						break
				if not exists:
					return true
		Tool.ERASE:
			for pt in pts:
				for team in range(MapData.MAX_TEAMS):
					if map_data.get_hq_spawn(team) == pt:
						return true
				for d in map_data.deposits:
					if int(d.get("x", -1)) == pt.x and int(d.get("y", -1)) == pt.y:
						return true
	return false

func _place_marker(tx: int, ty: int) -> void:
	if not map_data.in_bounds(tx, ty):
		return
	var pts := _symmetric_coords(tx, ty)
	var changed := false
	match selected_tool:
		Tool.HQ:
			# Per-corner teams in _symmetric_coords order: primary gets the
			# selected team, mirror-x +1, mirror-y +2, diagonal +3 (mod 4).
			# The old code only ever placed the LAST point for (team+1),
			# so both-axes mirroring lost the side corners entirely.
			for idx in range(pts.size()):
				var corner_team := (selected_team + idx) % MapData.MAX_TEAMS
				var pt: Vector2i = pts[idx]
				if map_data.set_hq_spawn(corner_team, pt.x, pt.y):
					changed = true
			if changed:
				_set_status("Team %d HQ spawn placed at (%d, %d)." % [selected_team, tx, ty])
		Tool.DEPOSIT:
			for pt in pts:
				if map_data.add_deposit(selected_resource, pt.x, pt.y):
					changed = true
			if changed:
				_set_status("%s deposit placed at (%d, %d)." % [RESOURCE_NAMES[selected_resource], tx, ty])
		Tool.ERASE:
			var removed := false
			for pt in pts:
				for team in range(MapData.MAX_TEAMS):
					if map_data.get_hq_spawn(team) == pt:
						removed = map_data.remove_hq_spawn(team) or removed
				removed = map_data.clear_deposits_at(pt.x, pt.y) or removed
			if removed:
				changed = true
				_set_status("Marker erased at (%d, %d)." % [tx, ty])
	if changed:
		_mark_dirty()
		_refresh_inspector()
	queue_redraw()

func _update_tile_pixels(tx: int, ty: int) -> void:
	var t := map_data.get_terrain(tx, ty)
	var h_noise := float(((tx * 73856093) ^ (ty * 19349663)) & 255) / 127.5 - 1.0
	var base_c := UnitVisual.terrain_base_color(t, h_noise)
	var bx := tx * TERRAIN_PPT
	var by := ty * TERRAIN_PPT
	for py in range(TERRAIN_PPT):
		for px in range(TERRAIN_PPT):
			terrain_image.set_pixel(bx + px, by + py, base_c)

func _refresh_image() -> void:
	terrain_image = UnitVisual.build_terrain_map_image(map_data, TERRAIN_PPT)
	terrain_texture = ImageTexture.create_from_image(terrain_image)
	terrain_sprite.texture = terrain_texture
	queue_redraw()

func _refresh_saved_map_picker() -> void:
	MapEditorFilesRef.refresh_saved_map_picker(self)

func _refresh_recent_maps_picker() -> void:
	MapEditorFilesRef.refresh_recent_maps_picker(self)

func _record_recent_map(path: String) -> void:
	MapEditorFilesRef.record_recent_map(self, path)

func _on_saved_map_selected(index: int) -> void:
	MapEditorFilesRef.on_saved_map_selected(self, index)

func _on_recent_map_selected(index: int) -> void:
	MapEditorFilesRef.on_recent_map_selected(self, index)

func _confirm_discard(message: String, action: String) -> bool:
	return MapEditorFilesRef.confirm_discard(self, message, action)

func _guard_discard(message: String, continuation: Callable) -> bool:
	return MapEditorFilesRef.guard_discard(self, message, continuation)

func _request_main_menu() -> void:
	MapEditorFilesRef.request_main_menu(self)

func _goto_main_menu() -> void:
	MapEditorFilesRef.goto_main_menu(self)

func _request_new_map() -> void:
	MapEditorFilesRef.request_new_map(self)

func _create_new_map(new_w: int = -1, new_h: int = -1) -> void:
	MapEditorFilesRef.create_new_map(self, new_w, new_h)

func _open_save_dialog() -> void:
	MapEditorFilesRef.open_save_dialog(self)

func _open_load_dialog() -> void:
	MapEditorFilesRef.open_load_dialog(self)

func _do_open_load_dialog() -> void:
	MapEditorFilesRef.do_open_load_dialog(self)

func _on_file_dialog_selected(path: String) -> void:
	MapEditorFilesRef.on_file_dialog_selected(self, path)

func _on_confirm_accepted() -> void:
	MapEditorFilesRef.on_confirm_accepted(self)

func _default_map_path(map_name: String = "") -> String:
	return MapEditorFilesRef.default_map_path(self, map_name)

func _map_path() -> String:
	return MapEditorFilesRef.map_path(self)

func _sync_metadata() -> void:
	MapEditorFilesRef.sync_metadata(self)

func _apply_loaded_map(loaded: MapData, message: String, loaded_path: String = "") -> void:
	MapEditorFilesRef.apply_loaded_map(self, loaded, message, loaded_path)

func _save_map() -> void:
	MapEditorFilesRef.save_map(self)

func _load_map() -> void:
	MapEditorFilesRef.load_map(self)

func _do_load_map() -> void:
	MapEditorFilesRef.do_load_map(self)

func _load_default_map() -> void:
	MapEditorFilesRef.load_default_map(self)

func _do_load_default_map() -> void:
	MapEditorFilesRef.do_load_default_map(self)

func _export_share_code() -> void:
	MapEditorFilesRef.export_share_code(self)

func _import_share_code() -> void:
	MapEditorFilesRef.import_share_code(self)

func _do_import_share_code() -> void:
	MapEditorFilesRef.do_import_share_code(self)

func _validate_current_map() -> void:
	MapEditorFilesRef.validate_current_map(self)

func _test_play_map() -> void:
	MapEditorFilesRef.test_play_map(self)

func _do_test_play() -> void:
	MapEditorFilesRef.do_test_play(self)

func _draw() -> void:
	# Optional tile grid overlay culled to the visible camera viewport
	if show_grid and map_data != null and camera != null:
		var vr: Rect2 = UnitVisual.camera_world_rect(camera.position, get_viewport_rect().size, camera.zoom, 32.0)
		var x0 := clampi(int(floor(vr.position.x / TILE_SIZE)), 0, map_data.width)
		var x1 := clampi(int(ceil((vr.position.x + vr.size.x) / TILE_SIZE)), 0, map_data.width)
		var y0 := clampi(int(floor(vr.position.y / TILE_SIZE)), 0, map_data.height)
		var y1 := clampi(int(ceil((vr.position.y + vr.size.y) / TILE_SIZE)), 0, map_data.height)
		var gcol := Color(1.0, 1.0, 1.0, 0.16)
		for tx in range(x0, x1 + 1):
			var wx := float(tx) * TILE_SIZE
			draw_line(Vector2(wx, float(y0) * TILE_SIZE), Vector2(wx, float(y1) * TILE_SIZE), gcol, 1.0)
		for ty in range(y0, y1 + 1):
			var wy := float(ty) * TILE_SIZE
			draw_line(Vector2(float(x0) * TILE_SIZE, wy), Vector2(float(x1) * TILE_SIZE, wy), gcol, 1.0)

	# HQ spawn markers: team-colored diamonds with a team label.
	for s in map_data.hq_spawns:
		var team := int(s.get("team", 0))
		var center := Vector2((int(s.get("x", 0)) + 0.5) * TILE_SIZE, (int(s.get("y", 0)) + 0.5) * TILE_SIZE)
		var color := Faction.colorblind_color_of(team % 4, SettingsManager.colorblind_palette())
		var pts := PackedVector2Array([
			center + Vector2(0, -11), center + Vector2(11, 0),
			center + Vector2(0, 11), center + Vector2(-11, 0),
		])
		draw_colored_polygon(pts, color)
		draw_polyline(pts, Color(1, 1, 1, 1), 1.5, true)
		draw_string(ThemeDB.fallback_font, center + Vector2(-5, 4), str(team), HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color(0, 0, 0, 1))

	# Resource deposit markers: colored discs with the resource initial.
	for d in map_data.deposits:
		var type := clampi(int(d.get("type", 0)), 0, RESOURCE_COLORS.size() - 1)
		var center := Vector2((int(d.get("x", 0)) + 0.5) * TILE_SIZE, (int(d.get("y", 0)) + 0.5) * TILE_SIZE)
		draw_circle(center, 7.0, RESOURCE_COLORS[type])
		draw_arc(center, 7.0, 0.0, TAU, 16, Color(0, 0, 0, 1), 1.0)
		draw_string(ThemeDB.fallback_font, center + Vector2(-3, 4), RESOURCE_NAMES[type].substr(0, 1), HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color(0, 0, 0, 1))

	# Draw the tile footprint (plus mirrored cursors when symmetry is active).
	if hover_tile.x >= 0 and hover_tile.y >= 0 and map_data.in_bounds(hover_tile.x, hover_tile.y):
		var half := TILE_SIZE * (0.5 if selected_tool != Tool.TERRAIN else maxf(0.5, float(brush_radius) - 0.5))
		for pt in _symmetric_coords(hover_tile.x, hover_tile.y):
			var center := Vector2((float(pt.x) + 0.5) * TILE_SIZE, (float(pt.y) + 0.5) * TILE_SIZE)
			var col := Color(1.0, 0.95, 0.3, 0.9) if pt == hover_tile else Color(0.35, 0.95, 1.0, 0.75)
			draw_rect(Rect2(center - Vector2(half, half), Vector2(half * 2.0, half * 2.0)), col, false, 2.0)
