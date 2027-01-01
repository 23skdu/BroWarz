# gdlint: disable = max-file-lines, max-public-methods
# Legacy god-object exemption (see gdlintrc).
# scripts/game/game.gd
extends Node2D

const WildlifeRef := preload("res://scripts/core/wildlife.gd")
const BuildingInspectorRef := preload("res://scripts/ui/building_inspector.gd")
const UnitInspectorRef := preload("res://scripts/ui/unit_inspector.gd")
const TutorialRef := preload("res://scripts/core/tutorial.gd")
const CameraBoundsRef := preload("res://scripts/core/camera_bounds.gd")
const CampaignRef := preload("res://scripts/core/campaign.gd")
const ChatPanelRef := preload("res://scripts/ui/chat_panel.gd")
const LockstepDialogRef := preload("res://scripts/ui/lockstep_dialog.gd")

var map_data: MapData
var selected_units: Array = []
var selected_building: Node2D = null
var control_groups: Dictionary = {} # key 0..9 -> Array of Unit
var occupied_tiles: Dictionary = {} # Vector2i -> bool for Placement.can_place_building
var pending_build_id: String = ""
var pending_target_action: String = ""
var resource_deposits: Array[Dictionary] = []
var team_unlocked_tech: Dictionary = {0: [], 1: []}
# instance id -> {team, rates: Dictionary, cap: int}: production bonuses that
# must be revoked if the granting structure is destroyed or overwritten.
var building_bonuses: Dictionary = {}
var tactical_pings: Array[Dictionary] = []
# Corvette-dropped sonar buoys and their per-ship cooldown timestamps.
var sonar_buoys: Array[Dictionary] = []
var sonar_cooldowns: Dictionary = {}
# Per-team knowledge state: each AI sees only what its own side can observe.
var team_fogs: Dictionary = {}
var camera: Camera2D
var match_over: bool = false
var elapsed_time: float = 0.0
var economy_timer: float = 0.0
var ai_timer: float = 0.0
var ai_tech_tier: int = 1
var player_tech_tier: int = 1
var ai_tactical_state: String = "rally"
# Last time (elapsed seconds) each AI unit was ordered to retreat, so damaged
# units rejoin the fight instead of being re-ordered home on every AI tick.
var ai_retreat_until: Dictionary = {}
# Next elapsed times at which the AI may build/train/issue fresh orders.
var ai_next_build_time: float = 0.0
var ai_next_train_time: float = 0.0
var ai_order_until: Dictionary = {}
# Per-team AI state for co-op and AI-vs-AI spectator matches. Team 1 keeps the
# legacy fields above synchronized for existing saves/tests.
var ai_states: Dictionary = {}
var ai_command_seq: int = 0
var replay_log := Replay.new() # match command record (Step 15)
var match_duration: float = 0.0
var drag_selecting: bool = false
var drag_start: Vector2 = Vector2.ZERO
var drag_current: Vector2 = Vector2.ZERO
# Single spatial hash grid shared by scene combat, turrets and AOE queries.
var spatial_unit_positions: Array = []
var spatial_unit_nodes: Array = []
var spatial_unit_grid: Dictionary = {}
var minimap: Minimap = null
var building_inspector: BuildingInspectorRef = null
var unit_inspector: UnitInspectorRef = null
var tutorial_label: Label = null
var tutorial_flags: Dictionary = {}
var campaign_next_btn: Button = null
var _campaign_won_end: bool = false
var lockstep_dialog: LockstepDialogRef = null
var bark_subtitle_label: Label = null
var bark_subtitle_timer: float = 0.0
var desync_count: int = 0
var last_state_checksum: int = 0
var _checksum_timer: float = 0.0
var pause_panel: Control = null
var victory_panel: Control = null
var research_dialog: ResearchDialog = null
var diplomacy_dialog: DiplomacyDialog = null
var laser_cooldown: float = 0.0
var nuke_cooldown: float = 0.0
var laser_cooldowns: Dictionary = {} # team -> remaining seconds
var nuke_cooldowns: Dictionary = {} # team -> remaining seconds
var active_vfx: Array = [] # Array of Dictionary {type, pos, radius, max_radius, color, timer, duration}
var active_tracers: Array = [] # Array of Dictionary {from, to, color, width, timer, duration}
var scorch_marks: Array = [] # Array of Dictionary {pos, radius, alpha}
var pending_nukes: Array[Dictionary] = [] # {team, pos, timer, duration, radius}
var particle_pool: Array[Dictionary] = [] # preallocated pooled hit sparks & smoke puffs
var _particle_cursor: int = 0
var _smoke_spawn_timer: float = 0.0
const PARTICLE_POOL_SIZE: int = 160
var formation_style: int = Formation.Style.WEDGE
var formation_btn: Button = null
var chat_panel: ChatPanelRef = null
var chat_log: RichTextLabel = null
var chat_input: LineEdit = null
var chat_scope_btn: Button = null
var chat_messages: Array[Dictionary] = []
var surrender_votes: Dictionary = {} # team -> bool
var match_stats: Dictionary = {} # team -> {units_trained, units_lost, buildings_built, buildings_lost, damage_dealt, resources_harvested}
var _stats_recording: bool = false
var live_replay: Replay = null
var live_replay_active: bool = false
var live_replay_tick: float = 0.0
var live_replay_index: int = 0
var live_replay_speed: float = 1.0

var terrain_image: Image
var terrain_texture: ImageTexture
var terrain_sprite: Sprite2D
var terrain_shader_mat: ShaderMaterial = null
var unit_lod_multimesh: MultiMeshInstance2D = null
var _unit_lod_batched: bool = false
var forest_multimesh: MultiMeshInstance2D = null
var forest_decorations: Array = [] # Array of Dictionary {pos, kind, radius, shade}
var wildlife_herd: Array[Dictionary] = []

const TILE_SIZE: float = 16.0
const TERRAIN_PPT: int = 8
var terrain_ppt: int = TERRAIN_PPT
var fog: FogOfWar
var fog_image: Image
var fog_texture: ImageTexture
var fog_sprite: Sprite2D
var _fog_pixels: PackedByteArray = PackedByteArray()
var _fog_timer: float = 0.0

@onready var units_container = $Units
@onready var ui = $UI
@onready var status_label = $UI/StatusLabel

var hud_label: Label
var ai_status_label: Label
var help_label: Label

func _ready():
	add_to_group("game_scenes")
	if GameManager.registry.units.is_empty():
		GameManager.registry.populate_defaults()
	map_data = MapData.new(128, 128)
	_generate_map(GameManager.map_type)
	replay_log.seed = GameManager.match_seed
	replay_log.map_name = map_data.name
	terrain_ppt = int(UnitVisual.graphics_profile(String(SettingsManager.graphics_quality())).get("terrain_ppt", TERRAIN_PPT))
	terrain_image = UnitVisual.build_terrain_map_image(map_data, terrain_ppt)
	terrain_texture = ImageTexture.create_from_image(terrain_image)
	terrain_sprite = Sprite2D.new()
	terrain_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	terrain_sprite.texture = terrain_texture
	terrain_sprite.scale = Vector2(TILE_SIZE / float(terrain_ppt), TILE_SIZE / float(terrain_ppt))
	terrain_sprite.centered = false
	terrain_sprite.z_index = -5
	var water_shader := Shader.new()
	water_shader.code = UnitVisual.water_shimmer_shader_code()
	terrain_shader_mat = ShaderMaterial.new()
	terrain_shader_mat.shader = water_shader
	terrain_sprite.material = terrain_shader_mat
	_apply_terrain_shader_uniforms()
	add_child(terrain_sprite)
	_setup_unit_lod_multimesh()
	_init_particle_pool()
	_rebuild_forest_decorations()
	_spawn_resource_deposits()
	wildlife_herd = WildlifeRef.spawn_ambient_herd(map_data, GameManager.match_seed, 10)
	GameManager.active_clouds = Cover.spawn_clouds(float(map_data.width) * TILE_SIZE, float(map_data.height) * TILE_SIZE, GameManager.match_seed, 8)
	fog = FogOfWar.new(map_data.width, map_data.height, map_data)
	fog_image = Image.create(map_data.width, map_data.height, false, Image.FORMAT_RGBA8)
	fog_texture = ImageTexture.create_from_image(fog_image)
	fog_sprite = Sprite2D.new()
	fog_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	fog_sprite.texture = fog_texture
	fog_sprite.scale = Vector2(TILE_SIZE, TILE_SIZE)
	fog_sprite.centered = false
	fog_sprite.z_index = 10
	add_child(fog_sprite)
	camera = $Camera2D
	_apply_camera_bounds()
	if get_viewport() != null and not get_viewport().size_changed.is_connected(_on_viewport_resized):
		get_viewport().size_changed.connect(_on_viewport_resized)
	# Final position follows the resolved player HQ in _spawn_starting_bases().
	camera.position = _clamp_camera(Vector2(360, 300))
	_setup_hud()
	_init_economies()
	_init_match_stats()
	_stats_recording = false
	_spawn_starting_bases()
	_stats_recording = true
	_init_team_fogs()
	_update_fog()
	GameManager.start_match(map_data)
	NetworkManager.attach_game(self)
	if not NetworkManager.state_hash_received.is_connected(_on_remote_state_hash):
		NetworkManager.state_hash_received.connect(_on_remote_state_hash)
	if NetworkManager.has_signal("peer_ai_takeover") and not NetworkManager.is_connected("peer_ai_takeover", _on_peer_ai_takeover):
		NetworkManager.connect("peer_ai_takeover", _on_peer_ai_takeover)
	AudioManager.reset_bark_cooldowns()
	if not AudioManager.bark_subtitle.is_connected(_on_bark_subtitle):
		AudioManager.bark_subtitle.connect(_on_bark_subtitle)
	AudioManager.set_music("battle")

func _exit_tree() -> void:
	# Autoloads outlive the match scene. Drop the command sink and per-match
	# state here so a later session cannot observe a freed node or stale map.
	var viewport := get_viewport()
	if viewport != null and viewport.size_changed.is_connected(_on_viewport_resized):
		viewport.size_changed.disconnect(_on_viewport_resized)
	if NetworkManager.state_hash_received.is_connected(_on_remote_state_hash):
		NetworkManager.state_hash_received.disconnect(_on_remote_state_hash)
	if NetworkManager.has_signal("peer_ai_takeover") and NetworkManager.is_connected("peer_ai_takeover", _on_peer_ai_takeover):
		NetworkManager.disconnect("peer_ai_takeover", _on_peer_ai_takeover)
	if AudioManager.bark_subtitle.is_connected(_on_bark_subtitle):
		AudioManager.bark_subtitle.disconnect(_on_bark_subtitle)
	if NetworkManager.game_node == self:
		NetworkManager.attach_game(null)
	GameManager.clear_match_state()
	UnitVisual.clear_shared_cache()
	BuildingVisual.clear_cache()
	team_fogs.clear()
	_fog_pixels.clear()
	sonar_buoys.clear()
	sonar_cooldowns.clear()
	selected_units.clear()
	selected_building = null
	control_groups.clear()
	occupied_tiles.clear()
	resource_deposits.clear()
	team_unlocked_tech.clear()
	building_bonuses.clear()
	tactical_pings.clear()
	ai_retreat_until.clear()
	ai_order_until.clear()
	ai_states.clear()
	laser_cooldowns.clear()
	nuke_cooldowns.clear()
	spatial_unit_positions.clear()
	spatial_unit_nodes.clear()
	spatial_unit_grid.clear()
	active_vfx.clear()
	active_tracers.clear()
	scorch_marks.clear()
	pending_nukes.clear()
	particle_pool.clear()
	chat_messages.clear()
	surrender_votes.clear()
	match_stats.clear()
	live_replay = null
	live_replay_active = false
	forest_decorations.clear()
	wildlife_herd.clear()
	terrain_shader_mat = null
	unit_lod_multimesh = null
	formation_btn = null
	if chat_panel != null and is_instance_valid(chat_panel):
		if chat_panel.message_submitted.is_connected(_on_chat_submitted):
			chat_panel.message_submitted.disconnect(_on_chat_submitted)
		chat_panel = null
	chat_log = null
	chat_input = null
	chat_scope_btn = null
	if minimap != null and is_instance_valid(minimap):
		minimap.game = null
		if minimap.camera_requested.is_connected(_on_minimap_camera):
			minimap.camera_requested.disconnect(_on_minimap_camera)
		if minimap.move_requested.is_connected(_on_minimap_order):
			minimap.move_requested.disconnect(_on_minimap_order)
		if minimap.ping_requested.is_connected(_on_minimap_ping):
			minimap.ping_requested.disconnect(_on_minimap_ping)
	if building_inspector != null and is_instance_valid(building_inspector):
		if building_inspector.train_requested.is_connected(_player_train_unit):
			building_inspector.train_requested.disconnect(_player_train_unit)
		if building_inspector.cancel_queue_requested.is_connected(_cancel_selected_building_queue):
			building_inspector.cancel_queue_requested.disconnect(_cancel_selected_building_queue)
		if building_inspector.reset_rally_requested.is_connected(_reset_selected_building_rally):
			building_inspector.reset_rally_requested.disconnect(_reset_selected_building_rally)
		if building_inspector.demolish_requested.is_connected(_demolish_selected_building):
			building_inspector.demolish_requested.disconnect(_demolish_selected_building)
		building_inspector = null
	if unit_inspector != null and is_instance_valid(unit_inspector):
		if unit_inspector.stance_requested.is_connected(_on_unit_stance_requested):
			unit_inspector.stance_requested.disconnect(_on_unit_stance_requested)
		unit_inspector = null
	lockstep_dialog = null

func _generate_map(map_type: int = 2) -> void:
	# Only an explicitly supplied custom map may override generated terrain.
	# No silent disk fallback: that let an old editor session leak into matches.
	if map_type == 3 and GameManager.current_map != null:
		var authored: MapData = GameManager.current_map.duplicate(true)
		var check: Dictionary = MapData.validate_map(authored)
		if bool(check.get("ok", false)):
			map_data = authored
			return
		if is_instance_valid(status_label):
			status_label.text = "Custom map invalid (%s); using Forest." % str(check.get("reason", "unknown error"))
	var gen := TerrainGenerator.generate_forest(128, 128, GameManager.match_seed)
	match map_type:
		0:
			gen = TerrainGenerator.generate_desert(128, 128, GameManager.match_seed)
		1:
			gen = TerrainGenerator.generate_islands(128, 128, GameManager.match_seed)
		_:
			gen = TerrainGenerator.generate_forest(128, 128, GameManager.match_seed)
	map_data = gen

func _apply_terrain_shader_uniforms() -> void:
	if terrain_shader_mat == null:
		return
	var profile: Dictionary = UnitVisual.graphics_profile(String(SettingsManager.graphics_quality()))
	var reduced: bool = bool(SettingsManager.reduced_motion())
	var shimmer := 0.0 if reduced else float(profile.get("water_shimmer", 0.08))
	terrain_shader_mat.set_shader_parameter("u_shimmer_strength", shimmer)
	var cloud_tint := Vector3(0.97, 0.99, 1.02) if not GameManager.active_clouds.is_empty() else Vector3(1.0, 1.0, 1.0)
	terrain_shader_mat.set_shader_parameter("u_weather_tint", cloud_tint)

func _setup_unit_lod_multimesh() -> void:
	if unit_lod_multimesh != null:
		return
	unit_lod_multimesh = MultiMeshInstance2D.new()
	unit_lod_multimesh.name = "UnitLodMultiMesh"
	unit_lod_multimesh.z_index = 2
	unit_lod_multimesh.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	unit_lod_multimesh.texture = UnitVisual.get_unit_lod_texture(UnitVisual.LOD_ICON_SIZE)
	var quad := QuadMesh.new()
	quad.size = Vector2(20.0, 20.0)
	var mm := MultiMesh.new()
	mm.mesh = quad
	mm.transform_format = MultiMesh.TRANSFORM_2D
	mm.use_colors = true
	mm.instance_count = 0
	unit_lod_multimesh.multimesh = mm
	unit_lod_multimesh.visible = false
	add_child(unit_lod_multimesh)

func _update_unit_lod_multimesh() -> void:
	if unit_lod_multimesh == null or unit_lod_multimesh.multimesh == null:
		return
	var zoom := maxf(0.01, float(camera.zoom.x)) if camera != null else 1.0
	var use_batch := UnitVisual.should_batch_unit_lod(zoom, spatial_unit_nodes.size())
	if not use_batch:
		if _unit_lod_batched:
			_unit_lod_batched = false
			unit_lod_multimesh.visible = false
			for u in units_container.get_children():
				if is_instance_valid(u) and u.has_method("set_lod_batched"):
					u.set_lod_batched(false)
		return
	_unit_lod_batched = true
	var mm := unit_lod_multimesh.multimesh
	var visible_units: Array = []
	for u in spatial_unit_nodes:
		if is_instance_valid(u) and not u.is_exploding and u.visible:
			visible_units.append(u)
	if mm.instance_count < visible_units.size():
		mm.instance_count = maxi(visible_units.size(), 64)
	mm.visible_instance_count = visible_units.size()
	var palette := SettingsManager.colorblind_palette()
	for i in range(visible_units.size()):
		var u: Node2D = visible_units[i]
		if u.has_method("set_lod_batched"):
			u.set_lod_batched(true)
		var uclass := int(u.stats.unit_class) if u.stats != null else 0
		var s := 1.25 if uclass in [1, 2, 7] else (1.15 if uclass == 3 else 0.92)
		var xform := Transform2D(float(u.facing_angle), Vector2(s, s), 0.0, u.global_position)
		mm.set_instance_transform_2d(i, xform)
		var fac_id := int(u.faction) if int(u.faction) >= 0 else GameManager.faction_for_team(int(u.team))
		var col := Faction.colorblind_color_of(fac_id, palette, color_variant_for_team(int(u.team)))
		if u.has_method("is_cloaked") and bool(u.is_cloaked()):
			col.a = 0.45
		mm.set_instance_color(i, col)
	unit_lod_multimesh.visible = visible_units.size() > 0

func _init_particle_pool() -> void:
	particle_pool.clear()
	particle_pool.resize(PARTICLE_POOL_SIZE)
	for i in range(PARTICLE_POOL_SIZE):
		particle_pool[i] = {
			"active": false,
			"kind": "spark",
			"pos": Vector2.ZERO,
			"vel": Vector2.ZERO,
			"color": Color.WHITE,
			"size": 2.0,
			"timer": 0.0,
			"duration": 0.3,
		}
	_particle_cursor = 0

func spawn_particle(kind: String, pos: Vector2, vel: Vector2, col: Color, psize: float, dur: float) -> void:
	if particle_pool.is_empty():
		return
	var cap := mini(
		particle_pool.size(),
		int(UnitVisual.graphics_profile(String(SettingsManager.graphics_quality())).get("max_particles", PARTICLE_POOL_SIZE))
	)
	if cap <= 0:
		return
	var slot: Dictionary = particle_pool[_particle_cursor % cap]
	_particle_cursor = (_particle_cursor + 1) % cap
	slot["active"] = true
	slot["kind"] = kind
	slot["pos"] = pos
	slot["vel"] = vel
	slot["color"] = col
	slot["size"] = psize
	slot["timer"] = dur
	slot["duration"] = maxf(0.05, dur)

func _step_particles(delta: float) -> void:
	for p in particle_pool:
		if not bool(p["active"]):
			continue
		var rem := float(p["timer"]) - delta
		if rem <= 0.0:
			p["active"] = false
			continue
		p["timer"] = rem
		var vel: Vector2 = p["vel"]
		p["pos"] = Vector2(p["pos"]) + vel * delta
		if String(p["kind"]) == "spark":
			p["vel"] = vel * maxf(0.0, 1.0 - delta * 3.5)
	if bool(SettingsManager.reduced_motion()):
		return
	_smoke_spawn_timer -= delta
	if _smoke_spawn_timer > 0.0:
		return
	_smoke_spawn_timer = 0.28
	var has_cull := camera != null and get_viewport_rect().size.x > 0.0
	var view_rect: Rect2 = UnitVisual.camera_world_rect(camera.position, get_viewport_rect().size, camera.zoom, 96.0) if has_cull else Rect2()
	var spawned := 0
	for b in get_tree().get_nodes_in_group("buildings"):
		if spawned >= 6:
			break
		if not is_instance_valid(b) or ("is_exploding" in b and b.is_exploding) or b.stats == null:
			continue
		if b.visible and b.hp < int(float(b.stats.hp) * 0.5):
			if not has_cull or view_rect.has_point(b.global_position):
				spawn_particle(
					"smoke", b.global_position + Vector2(0.0, -6.0),
					Vector2(6.0, -18.0), Color(0.16, 0.16, 0.18, 0.52), 5.0, 0.95
				)
				spawned += 1
	for u in spatial_unit_nodes:
		if spawned >= 10:
			break
		if not is_instance_valid(u) or u.is_exploding or not u.visible or u.stats == null:
			continue
		if u.stats.unit_class in [1, 2, 7] and u.hp < int(float(u.effective_max_hp()) * 0.5):
			if not has_cull or view_rect.has_point(u.global_position):
				spawn_particle(
					"smoke", u.global_position + Vector2(0.0, -4.0),
					Vector2(4.0, -14.0), Color(0.20, 0.20, 0.22, 0.45), 3.8, 0.75
				)
				spawned += 1

func refresh_graphics_quality() -> void:
	var profile: Dictionary = UnitVisual.graphics_profile(String(SettingsManager.graphics_quality()))
	var next_ppt := int(profile.get("terrain_ppt", TERRAIN_PPT))
	if next_ppt != terrain_ppt:
		terrain_ppt = next_ppt
		_update_terrain_image()
	else:
		_rebuild_forest_multimesh()
	_apply_terrain_shader_uniforms()
	var tree := get_tree()
	if tree != null:
		tree.call_group("units", "queue_redraw")
		tree.call_group("buildings", "queue_redraw")
	queue_redraw()

func spawn_combat_tracer(from_pos: Vector2, to_pos: Vector2, dmg_type: int, _team: int) -> void:
	var col := Color(1.0, 0.92, 0.4, 0.95)
	var w := 2.2
	var dur := 0.14
	match dmg_type:
		Damage.DamageType.EXPLOSIVE:
			col = Color(1.0, 0.55, 0.15, 0.95)
			w = 3.2
			dur = 0.22
		Damage.DamageType.ENERGY:
			col = Color(0.25, 0.95, 1.0, 0.95)
			w = 2.8
			dur = 0.18
		Damage.DamageType.EMP:
			col = Color(0.55, 0.8, 1.0, 0.95)
			w = 2.6
			dur = 0.2
		Damage.DamageType.THERMAL:
			col = Color(1.0, 0.3, 0.1, 0.95)
			w = 3.6
			dur = 0.24
	var max_tracers := int(UnitVisual.graphics_profile(String(SettingsManager.graphics_quality())).get("max_tracers", 180))
	if active_tracers.size() >= max_tracers:
		active_tracers.pop_front()
	active_tracers.append({
		"from": from_pos,
		"to": to_pos,
		"color": col,
		"width": w,
		"timer": dur,
		"duration": dur,
	})
	var impact_dir := (from_pos - to_pos).normalized()
	if impact_dir.length_squared() < 0.01:
		impact_dir = Vector2.UP
	spawn_particle("spark", to_pos, impact_dir.rotated(0.55) * 48.0, col, 2.2, 0.26)
	spawn_particle("spark", to_pos, impact_dir.rotated(-0.55) * 42.0, Color(1.0, 0.96, 0.78, 0.95), 1.8, 0.22)
	_affect_wildlife_from_fire(from_pos, to_pos, 14.0)
	queue_redraw()

func _affect_wildlife_from_fire(from_pos: Vector2, to_pos: Vector2, dmg: float) -> void:
	for cr in wildlife_herd:
		if not bool(cr.get("alive", true)):
			continue
		var cpos: Vector2 = cr["pos"]
		if cpos.distance_to(to_pos) <= 20.0:
			var died: bool = WildlifeRef.apply_damage(cr, dmg, from_pos)
			if died:
				spawn_explosion_vfx(cpos, 10.0)
		elif cpos.distance_to(to_pos) <= 130.0 or cpos.distance_to(from_pos) <= 130.0:
			cr["flee_timer"] = 3.0
			var away := (cpos - to_pos).normalized()
			if away.length_squared() < 0.01:
				away = Vector2.RIGHT
			cr["vel"] = away * WildlifeRef.flee_speed(int(cr["kind"]))

func spawn_explosion_vfx(world_pos: Vector2, max_radius: float = 24.0) -> void:
	var max_vfx := int(UnitVisual.graphics_profile(String(SettingsManager.graphics_quality())).get("max_vfx", 90))
	if active_vfx.size() >= max_vfx:
		active_vfx.pop_front()
	active_vfx.append({
		"type": "explosion",
		"pos": world_pos,
		"radius": max_radius,
		"color": Color(1.0, 0.5, 0.12, 0.85),
		"timer": 0.55,
		"duration": 0.55,
	})
	scorch_marks.append({
		"pos": world_pos,
		"radius": max_radius * 0.65,
		"alpha": 0.45,
	})
	if scorch_marks.size() > 64:
		scorch_marks.pop_front()
	for pi in range(4):
		var ang := TAU * float(pi) * 0.25 + 0.35
		spawn_particle(
			"spark", world_pos, Vector2(cos(ang), sin(ang)) * 55.0,
			Color(1.0, 0.72, 0.22, 0.92), 2.8, 0.38
		)
	spawn_particle("smoke", world_pos, Vector2(4.0, -22.0), Color(0.15, 0.14, 0.14, 0.58), 7.0, 1.0)
	queue_redraw()

func _setup_hud() -> void:
	hud_label = Label.new()
	hud_label.name = "HudLabel"
	hud_label.position = Vector2(20, 50)
	ui.add_child(hud_label)

	ai_status_label = Label.new()
	ai_status_label.name = "AiStatusLabel"
	ai_status_label.position = Vector2(20, 80)
	ui.add_child(ai_status_label)

	help_label = Label.new()
	help_label.name = "HelpLabel"
	help_label.position = Vector2(20, 110)
	help_label.text = (
		"[LMB/Drag] Select | [RMB] Move (hold A: Attack) | [1-7] Train | [Ctrl+0-9] Set group | "
		+"[Ctrl+Shift+0-9] Recall group | [F/G/M] Fortify | [C] Capture | [Del] Demolish | "
		+"[E/U] Embark/Disembark | [B/V/P] Build | [K] Sonar Buoy | [T/R] Tech | [L/N] Orbital/Nuke | [Esc] Pause"
	)
	ui.add_child(help_label)

	var btn_bar := HBoxContainer.new()
	btn_bar.name = "CommandBar"
	btn_bar.position = Vector2(20, 140)
	ui.add_child(btn_bar)

	_add_cmd_button(btn_bar, "Train Riflebot [1]", func(): _player_train_unit("riflebot"))
	_add_cmd_button(btn_bar, "Train Rocketbot [2]", func(): _player_train_unit("rocketbot"))
	_add_cmd_button(btn_bar, "Train Stealthbot [3]", func(): _player_train_unit("stealthbot"))
	_add_cmd_button(btn_bar, "Train Tank [4]", func(): _player_train_unit("mbt"))
	_add_cmd_button(btn_bar, "Train AA [5]", func(): _player_train_unit("aa_vehicle"))
	_add_cmd_button(btn_bar, "Train Fighter [6]", func(): _player_train_unit("fighter_drone"))
	_add_cmd_button(btn_bar, "Train Hovercraft [7]", func(): _player_train_unit("hovercraft"))
	_add_cmd_button(btn_bar, "Wall [F]", func(): _enter_build_mode("wall"))
	_add_cmd_button(btn_bar, "Barbed Wire [G]", func(): _enter_build_mode("barbed_wire"))
	_add_cmd_button(btn_bar, "Missile Tower [M]", func(): _enter_build_mode("missile_tower"))
	_add_cmd_button(btn_bar, "Embark [E]", func(): _player_embark_selected())
	_add_cmd_button(btn_bar, "Disembark [U]", func(): _player_disembark_selected())
	_add_cmd_button(btn_bar, "Sonar Buoy [K]", func(): _enter_target_mode("sonar_buoy"))
	_add_cmd_button(btn_bar, "Build Extractor [B]", func(): _enter_build_mode("extractor"))
	_add_cmd_button(btn_bar, "Build Turret [V]", func(): _enter_build_mode("turret"))
	_add_cmd_button(btn_bar, "Build Power [P]", func(): _enter_build_mode("power_plant"))
	_add_cmd_button(btn_bar, "Cancel Queue [X]", func(): _cancel_selected_building_queue())
	_add_cmd_button(btn_bar, "Tech Up [T]", func(): _player_upgrade_tech())
	_add_cmd_button(btn_bar, "Research [R]", func(): _open_research_dialog())
	_add_cmd_button(btn_bar, "Orbital Laser [L]", func(): _enter_target_mode("laser"))
	_add_cmd_button(btn_bar, "Nuclear Strike [N]", func(): _enter_target_mode("nuke"))
	_add_cmd_button(btn_bar, "Patrol [Y]", func(): _enter_target_mode("patrol"))
	_add_cmd_button(btn_bar, "Guard [J]", func(): _enter_target_mode("guard"))
	formation_btn = _add_cmd_button(btn_bar, "Formation: %s [Q]" % Formation.style_name(formation_style), func(): _cycle_formation_style())
	_add_cmd_button(btn_bar, "Diplomacy", func(): _open_diplomacy_dialog())
	_add_cmd_button(btn_bar, "Chat [Enter]", func(): toggle_chat_panel())
	_add_cmd_button(btn_bar, "Save [F5]", func(): quicksave_match())
	_add_cmd_button(btn_bar, "Load [F9]", func(): quickload_match())
	_add_cmd_button(btn_bar, "Settings", func(): _open_settings())
	_add_cmd_button(btn_bar, "Pause [Esc]", func(): toggle_pause())

	_build_full_palette()
	_build_chat_panel()
	_build_pause_panel()
	_build_victory_panel()

	minimap = Minimap.new()
	minimap.name = "Minimap"
	minimap.game = self
	ui.add_child(minimap)
	# Modal panels are created before the minimap; keep the minimap below them
	# so pause/victory dimming still covers the whole screen.
	var pause_node := ui.get_node_or_null("PausePanel")
	if pause_node != null:
		ui.move_child(minimap, pause_node.get_index())
	minimap.camera_requested.connect(_on_minimap_camera)
	minimap.move_requested.connect(_on_minimap_order)
	minimap.ping_requested.connect(_on_minimap_ping)

	building_inspector = BuildingInspectorRef.new()
	ui.add_child(building_inspector)
	if pause_node != null:
		ui.move_child(building_inspector, pause_node.get_index())
	building_inspector.train_requested.connect(_player_train_unit)
	building_inspector.cancel_queue_requested.connect(_cancel_selected_building_queue)
	building_inspector.reset_rally_requested.connect(_reset_selected_building_rally)
	building_inspector.demolish_requested.connect(_demolish_selected_building)

	unit_inspector = UnitInspectorRef.new()
	ui.add_child(unit_inspector)
	if pause_node != null:
		ui.move_child(unit_inspector, pause_node.get_index())
	unit_inspector.stance_requested.connect(_on_unit_stance_requested)

	tutorial_label = Label.new()
	tutorial_label.name = "TutorialLabel"
	tutorial_label.position = Vector2(20, 545)
	tutorial_label.custom_minimum_size = Vector2(430, 0)
	tutorial_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	tutorial_label.add_theme_color_override("font_color", Color(0.55, 0.95, 1.0))
	tutorial_label.visible = GameManager.tutorial_mode and not GameManager.is_spectator
	ui.add_child(tutorial_label)
	if pause_node != null:
		ui.move_child(tutorial_label, pause_node.get_index())
	_apply_train_button_tooltips(btn_bar)
	_update_tutorial_hud()

	bark_subtitle_label = Label.new()
	bark_subtitle_label.name = "BarkSubtitleLabel"
	bark_subtitle_label.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	bark_subtitle_label.offset_left = -320.0
	bark_subtitle_label.offset_top = -54.0
	bark_subtitle_label.offset_right = 320.0
	bark_subtitle_label.offset_bottom = -18.0
	bark_subtitle_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	bark_subtitle_label.visible = false
	ui.add_child(bark_subtitle_label)
	if pause_node != null:
		ui.move_child(bark_subtitle_label, pause_node.get_index())
	if GameManager.is_spectator:
		help_label.text = "SPECTATOR — VIEW ONLY | Camera: drag/wheel | [F12] Screenshot | [Esc] Pause"
		var bar := ui.get_node_or_null("CommandBar")
		if bar != null:
			bar.visible = false
		var palette := ui.get_node_or_null("FullPaletteScroll")
		if palette != null:
			palette.visible = false

func _build_full_palette() -> void:
	var scroll := ScrollContainer.new()
	scroll.name = "FullPaletteScroll"
	scroll.position = Vector2(20, 190)
	scroll.custom_minimum_size = Vector2(215, 340)
	ui.add_child(scroll)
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
		var b := _add_cmd_button(vbox, "Train %s" % label, func(): _player_train_unit(str(uid)))
		b.name = "Train_%s" % str(uid)
		b.tooltip_text = _unit_tooltip(str(uid))
	var building_ids: Array = GameManager.registry.buildings.keys()
	building_ids.sort()
	for bid in building_ids:
		var bs: BuildingStats = GameManager.registry.get_building(str(bid))
		var label := bs.display_name if bs != null else str(bid)
		var b := _add_cmd_button(vbox, "Place %s" % label, func(): _enter_build_mode(str(bid)))
		b.name = "Build_%s" % str(bid)
		b.tooltip_text = _building_tooltip(str(bid))

func _build_pause_panel() -> void:
	pause_panel = Control.new()
	pause_panel.name = "PausePanel"
	pause_panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	pause_panel.process_mode = Node.PROCESS_MODE_ALWAYS
	pause_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	pause_panel.visible = false
	ui.add_child(pause_panel)
	var dim := ColorRect.new()
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0.0, 0.0, 0.0, 0.78)
	pause_panel.add_child(dim)
	var vbox := VBoxContainer.new()
	vbox.set_anchors_preset(Control.PRESET_CENTER)
	vbox.offset_left = -170.0
	vbox.offset_top = -190.0
	vbox.offset_right = 170.0
	vbox.offset_bottom = 190.0
	vbox.add_theme_constant_override("separation", 8)
	pause_panel.add_child(vbox)
	var title := Label.new()
	title.text = "SYSTEM MENU — PAUSED"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title)
	_add_cmd_button(vbox, "Resume", func(): toggle_pause())
	_add_cmd_button(vbox, "Save Match [F5]", func(): quicksave_match())
	_add_cmd_button(vbox, "Load Match [F9]", func(): quickload_match())
	_add_cmd_button(vbox, "Diplomacy", func(): _open_diplomacy_dialog())
	_add_cmd_button(vbox, "Settings", func(): _open_settings())
	_add_cmd_button(vbox, "Lockstep Soak Check", func(): _open_lockstep_dialog())
	_add_cmd_button(vbox, "Save Replay", func(): save_replay())
	_add_cmd_button(vbox, "Watch Replay", func(): _open_replay_viewer())
	_add_cmd_button(vbox, "Surrender Match", func():
		resume_game()
		submit_player_command({"type": "surrender", "action": "propose"})
	)
	_add_cmd_button(vbox, "Main Menu", func():
		resume_game()
		SceneManager.goto_scene("res://scenes/main_menu.tscn")
	)

func _build_chat_panel() -> void:
	chat_panel = ChatPanelRef.new()
	ui.add_child(chat_panel)
	# Aliases keep historic game.chat_log/chat_input/chat_scope_btn refs valid.
	chat_log = chat_panel.chat_log
	chat_input = chat_panel.chat_input
	chat_scope_btn = chat_panel.chat_scope_btn
	chat_panel.message_submitted.connect(_on_chat_submitted)
	chat_panel.surrender_requested.connect(func(): submit_player_command({"type": "surrender", "action": "propose"}))

func toggle_chat_panel() -> void:
	if is_instance_valid(chat_panel):
		chat_panel.toggle()

func _on_chat_submitted(raw_text: String, scope: String = "all") -> void:
	var clean := NetSecurity.sanitize_chat(raw_text)
	if is_instance_valid(chat_input):
		chat_input.text = ""
	if clean.is_empty():
		return
	submit_player_command({
		"type": "chat",
		"text": clean,
		"scope": "team" if scope == "team" else "all",
	})

func _cycle_formation_style() -> void:
	formation_style = (formation_style + 1) % Formation.STYLE_NAMES.size()
	var fname := Formation.style_name(formation_style)
	if is_instance_valid(formation_btn):
		formation_btn.text = "Formation: %s [Q]" % fname
	if is_instance_valid(status_label):
		status_label.text = "Formation set to %s" % fname

func _build_victory_panel() -> void:
	var panel := Control.new()
	victory_panel = panel
	panel.name = "MatchEndPanel"
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.offset_left = -360.0
	panel.offset_top = -210.0
	panel.offset_right = 360.0
	panel.offset_bottom = 210.0
	panel.process_mode = Node.PROCESS_MODE_ALWAYS
	panel.visible = false
	ui.add_child(panel)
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
	_add_cmd_button(vbox, "Save Replay", func(): save_replay())
	_add_cmd_button(vbox, "Watch Replay", func(): _open_replay_viewer())
	campaign_next_btn = _add_cmd_button(vbox, "Next Mission", func(): _on_next_campaign_mission())
	campaign_next_btn.name = "NextMissionButton"
	campaign_next_btn.visible = false
	_add_cmd_button(vbox, "Main Menu", func():
		resume_game()
		SceneManager.goto_scene("res://scenes/main_menu.tscn")
	)

func _add_cmd_button(parent: Node, label_text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = label_text
	b.pressed.connect(cb)
	parent.add_child(b)
	return b

func _open_settings() -> void:
	var existing := ui.get_node_or_null("SettingsDialog")
	if existing != null and is_instance_valid(existing):
		(existing as AcceptDialog).popup_centered(Vector2i(620, 640))
		return
	var dialog := SettingsDialog.new()
	dialog.name = "SettingsDialog"
	ui.add_child(dialog)
	dialog.popup_centered(Vector2i(620, 640))

func _open_replay_viewer() -> void:
	var viewer := ui.get_node_or_null("ReplayViewer")
	if viewer == null:
		viewer = ReplayViewer.new()
		viewer.name = "ReplayViewer"
		ui.add_child(viewer)
	if viewer.has_signal("live_playback_requested") and not viewer.is_connected("live_playback_requested", _on_live_replay_requested):
		viewer.connect("live_playback_requested", _on_live_replay_requested)
	viewer.popup_centered(Vector2i(760, 580))

func _on_live_replay_requested(rep: Replay, speed_mult: float) -> void:
	start_live_replay(rep, speed_mult)

func _on_peer_ai_takeover(team_id: int, peer_id: int) -> void:
	if is_instance_valid(status_label):
		status_label.text = "Peer %d dropped — AI Commander took over Team %d" % [peer_id, team_id]
	_append_chat_line("[SYSTEM] AI Commander took over Team %d (peer %d timed out)." % [team_id, peer_id])

func _open_research_dialog() -> void:
	if research_dialog != null and is_instance_valid(research_dialog):
		research_dialog.queue_free()
	research_dialog = ResearchDialog.new()
	ui.add_child(research_dialog)
	research_dialog.populate(
		team_unlocked_tech.get(GameManager.local_team, []),
		ResourceManager.get_wallet(GameManager.local_team),
		_team_has_research_lab(GameManager.local_team),
	)
	research_dialog.research_selected.connect(_on_research_selected)
	research_dialog.popup_centered(Vector2i(620, 560))

func _open_diplomacy_dialog() -> void:
	if diplomacy_dialog != null and is_instance_valid(diplomacy_dialog):
		diplomacy_dialog.queue_free()
	diplomacy_dialog = DiplomacyDialog.new()
	ui.add_child(diplomacy_dialog)
	diplomacy_dialog.refresh()
	diplomacy_dialog.popup_centered(Vector2i(620, 520))

func _open_lockstep_dialog() -> void:
	if lockstep_dialog == null or not is_instance_valid(lockstep_dialog):
		lockstep_dialog = LockstepDialogRef.new()
		lockstep_dialog.name = "LockstepDialog"
		ui.add_child(lockstep_dialog)
	last_state_checksum = compute_match_checksum()
	lockstep_dialog.refresh_live_status(last_state_checksum, desync_count)
	lockstep_dialog.popup_centered(Vector2i(600, 340))

func _on_bark_subtitle(text: String) -> void:
	if is_instance_valid(bark_subtitle_label) and SettingsManager.subtitles_enabled():
		bark_subtitle_label.text = text
		bark_subtitle_label.visible = true
		bark_subtitle_timer = 3.2

## Deterministic snapshot checksum for live P2P desync detection and the
## in-game Lockstep Verification dialog.
## Seconds added to local elapsed_time so _match_tick tracks the
## host's clock origin (set by NetworkManager at match start; the
## host begins its clock at its own scene load, clients align theirs
## to the begin-match receipt instead of their scene-load time).
var tick_offset: float = 0.0

func _match_tick() -> int:
	return int((elapsed_time + tick_offset) * 20.0)

## Deterministic eel-hazard roll: integer hash of (net_id, tick60).
## Pure function of stable inputs — no global RNG, no frame-rate skew.
func _eel_roll(net_id: int, tick60: int) -> bool:
	var h: int = (net_id * 2654435761 + tick60 * 40503) & 0x7FFFFFFF
	h = ((h ^ (h >> 13)) * 1274126177) & 0x7FFFFFFF
	return (h % 100000) < 80

## Record a locally computed hash under its tick so equal-tick remote
## hashes can be compared like-for-like (the old untagged comparison
## compared the sender's past against the receiver's present and
## guaranteed false desync warnings).
var _hash_by_tick: Dictionary = {}

## Host-stamped network commands waiting for their exec tick:
## [{exec_tick:int, cmd:Dictionary}] sorted by exec_tick (FIFO within a tick).
var _pending_scheduled: Array = []

func enqueue_scheduled_command(cmd: Dictionary) -> void:
	var tick: int = int(cmd.get("exec_tick", _match_tick()))
	_pending_scheduled.append({"exec_tick": tick, "cmd": cmd.duplicate(true)})
	_pending_scheduled.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a["exec_tick"]) < int(b["exec_tick"]))
	while _pending_scheduled.size() > 256:
		_pending_scheduled.pop_front()

## Apply every scheduled command whose tick has arrived, in tick order.
func _step_scheduled_commands() -> void:
	var now: int = _match_tick()
	while not _pending_scheduled.is_empty() and int(_pending_scheduled[0]["exec_tick"]) <= now:
		var entry: Dictionary = _pending_scheduled.pop_front()
		apply_command(entry["cmd"])

func record_state_hash(tick: int, value: int) -> void:
	_hash_by_tick[tick] = value
	while _hash_by_tick.size() > 600:
		var oldest: int = _hash_by_tick.keys().min()
		_hash_by_tick.erase(oldest)

func compute_match_checksum() -> int:
	var gs := GameState.new()
	gs.tick = _match_tick()
	for pid in _economy_team_ids():
		gs.resources[pid] = ResourceManager.get_wallet(pid).duplicate()
	var unit_records: Array = []
	for u in units_container.get_children():
		if is_instance_valid(u) and not u.is_exploding and u.stats != null:
			unit_records.append({
				"net_id": int(u.net_id), "id": u.stats.id, "team": int(u.team),
				"x": roundi(u.global_position.x), "y": roundi(u.global_position.y),
				"hp": int(u.hp), "faction": int(u.faction),
				"cooling": bool(u.attack_timer > 0.0),
			})
	unit_records.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a["net_id"]) < int(b["net_id"]))
	gs.units = unit_records
	var bld_records: Array = []
	for b in get_tree().get_nodes_in_group("buildings"):
		if is_instance_valid(b) and not b.is_exploding and b.stats != null:
			bld_records.append({
				"id": b.stats.id, "team": int(b.team),
				"x": roundi(b.global_position.x), "y": roundi(b.global_position.y),
				"hp": int(b.hp),
				"queue_size": int(b.production_queue.size()) if "production_queue" in b else 0,
				"constructing": bool(b.get("constructing")) if "constructing" in b else false,
				"has_rally": bool(b.has_rally) if "has_rally" in b else false,
			})
	bld_records.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if int(a["x"]) != int(b["x"]):
			return int(a["x"]) < int(b["x"])
		return int(a["y"]) < int(b["y"])
	)
	gs.buildings = bld_records
	return gs.checksum()

func _on_remote_state_hash(peer_id: int, remote_hash: int, tick: int = -1) -> void:
	var local_hash := compute_match_checksum()
	last_state_checksum = local_hash
	var expected: int = local_hash
	if tick >= 0:
		if not _hash_by_tick.has(tick):
			# Stale/future tick we never recorded: comparing against the
			# present state would be meaningless, so ignore this sample.
			_refresh_lockstep_status(local_hash)
			return
		expected = int(_hash_by_tick[tick])
	if remote_hash != expected:
		desync_count += 1
		if is_instance_valid(status_label):
			status_label.text = "Desync warning vs peer %d (local 0x%X != remote 0x%X)" % [
				peer_id, expected, remote_hash,
			]
	_refresh_lockstep_status(local_hash)

func _refresh_lockstep_status(local_hash: int) -> void:
	if is_instance_valid(lockstep_dialog):
		lockstep_dialog.refresh_live_status(local_hash, desync_count)

func _on_research_selected(node_id: String) -> void:
	if not submit_player_command({"type": "tech", "id": node_id}):
		return
	if is_instance_valid(research_dialog):
		research_dialog.call_deferred("populate",
			team_unlocked_tech.get(GameManager.local_team, []),
			ResourceManager.get_wallet(GameManager.local_team),
			_team_has_research_lab(GameManager.local_team),
		)

func _on_minimap_camera(world_pos: Vector2) -> void:
	if camera != null:
		camera.position = _clamp_camera(world_pos)

func _on_minimap_order(world_pos: Vector2) -> void:
	_issue_move_order(world_pos, Input.is_key_pressed(int(SettingsManager.hotkey("cmd_attack_move"))), Input.is_key_pressed(KEY_SHIFT))

func _on_minimap_ping(world_pos: Vector2) -> void:
	# Pings travel the host pipeline like every other order so all peers
	# (and replays) see the same tactical markers, not just the sender.
	submit_player_command({"type": "ping", "target_x": world_pos.x, "target_y": world_pos.y})

func _map_world_size() -> Vector2:
	if map_data == null:
		return Vector2.ONE
	return Vector2(float(map_data.width) * TILE_SIZE, float(map_data.height) * TILE_SIZE)

## Zooming out past this level would expose empty space beyond the terrain.
## (Math lives in CameraBounds; wrappers keep their historic names.)
func _min_cover_zoom() -> float:
	return CameraBoundsRef.min_cover_zoom(get_viewport_rect().size, _map_world_size())

func _clamp_camera_zoom(zoom: Vector2) -> Vector2:
	return CameraBoundsRef.clamp_zoom(zoom, get_viewport_rect().size, _map_world_size())

func _apply_camera_bounds() -> void:
	if camera == null:
		return
	camera.zoom = _clamp_camera_zoom(camera.zoom)
	var world := _map_world_size()
	camera.limit_left = 0
	camera.limit_top = 0
	camera.limit_right = int(world.x)
	camera.limit_bottom = int(world.y)
	camera.position = _clamp_camera(camera.position)

func _on_viewport_resized() -> void:
	_apply_camera_bounds()

func _clamp_camera(pos: Vector2) -> Vector2:
	if map_data == null or camera == null:
		return pos
	return CameraBoundsRef.clamp_position(pos, _map_world_size(), get_viewport_rect().size, camera.zoom.x)

## True in a networked match (live peer or staged MP context). Pause
## must never freeze the local simulation there: peers keep playing,
## elapsed/hash ticks diverge, and scheduled commands misfire.
func _in_network_match() -> bool:
	return NetworkManager.is_network_match() or GameManager.match_mode == GameManager.Mode.MULTIPLAYER

func toggle_pause() -> void:
	if pause_panel == null:
		return
	pause_panel.visible = not pause_panel.visible
	if _in_network_match():
		get_tree().paused = false
		if pause_panel.visible and is_instance_valid(status_label):
			status_label.text = "Multiplayer pause is local only — the match continues"
	else:
		get_tree().paused = pause_panel.visible
	pending_build_id = ""
	pending_target_action = ""

func resume_game() -> void:
	if pause_panel != null:
		pause_panel.visible = false
	get_tree().paused = false

func _team_building_total(team: int) -> int:
	var total := 0
	for count in _get_team_building_counts(team).values():
		total += int(count)
	return total

func _team_score(team: int) -> Dictionary:
	var wallet := ResourceManager.get_wallet(team)
	var eco_sum := 0
	for res in [Economy.Res.OIL, Economy.Res.IRON, Economy.Res.GEOTHERMAL, Economy.Res.FOOD]:
		eco_sum += int(wallet.get(res, 0))
	var mil := Score.military_score(_get_team_units(team).size(), _team_building_total(team))
	var eco := Score.economic_score(eco_sum)
	return {"military": mil, "economic": eco, "total": Score.total(mil, eco)}

## Team seats are data-driven: co-op and four-seat matches must not leave
## seats 2/3 with an empty wallet or drop their economy on quicksave.
func _economy_team_ids() -> Array:
	var ids: Dictionary = {}
	for value in GameManager.teams:
		ids[int(value)] = true
	for value in ResourceManager.wallets.keys():
		ids[int(value)] = true
	var out: Array = ids.keys()
	out.sort()
	return out

func _init_economies() -> void:
	var start_res := {
		Economy.Res.OIL: 200,
		Economy.Res.IRON: 320,
		Economy.Res.GEOTHERMAL: 100,
		Economy.Res.FOOD: 150,
	}
	for pid in _economy_team_ids():
		ResourceManager.init_player(pid, start_res)
		var mult := 1.0
		if GameManager.is_ai_team(pid):
			mult = AI.income_multiplier(GameManager.difficulty_for_team(pid))
		_set_base_rates(pid, mult)
		ResourceManager.caps[pid] = 20

func _set_base_rates(pid: int, mult: float) -> void:
	# Slower income gives both sides time to scout and field a first wave.
	ResourceManager.set_rate(pid, Economy.Res.OIL, int(round(9.0 * mult)))
	ResourceManager.set_rate(pid, Economy.Res.IRON, int(round(16.0 * mult)))
	ResourceManager.set_rate(pid, Economy.Res.GEOTHERMAL, int(round(5.0 * mult)))
	ResourceManager.set_rate(pid, Economy.Res.FOOD, int(round(8.0 * mult)))

const MIN_SPAWN_SEPARATION: int = 24 # tiles; prevents instant base-to-base contact

func _spawn_starting_bases() -> void:
	var spawns := _resolve_hq_tiles()
	var starters: Array = []
	# Every team, including multiplayer seats 2/3, begins with exactly one HQ.
	# Production, economy and defense structures must be built or captured.
	for team in GameManager.teams:
		var team_tile: Vector2i = spawns.get(team, Vector2i(4, 4))
		var facing := 1 if team % 2 == 0 else -1
		starters.append(_spawn_building_by_id("hq", _tile_world(team_tile), team))
		# A small escort lets new players scout and defend while they expand;
		# these are units, not additional starting buildings.
		_spawn_unit_by_id("riflebot", _tile_world(team_tile + Vector2i(4 * facing, 4 * facing)), team)
		_spawn_unit_by_id("riflebot", _tile_world(team_tile + Vector2i(6 * facing, 4 * facing)), team)
		_spawn_unit_by_id("rocketbot", _tile_world(team_tile + Vector2i(4 * facing, 6 * facing)), team)
		_spawn_unit_by_id("sapperbot", _tile_world(team_tile + Vector2i(2 * facing, 4 * facing)), team)
		# A starting recon platform gives both human and AI sides a way to
		# pierce fog immediately without granting any extra starting building.
		_spawn_unit_by_id("scout_drone", _tile_world(team_tile + Vector2i(2 * facing, 8 * facing)), team)

	# Starting buildings occupy their tiles so players cannot build on top of them.
	for b in starters:
		if is_instance_valid(b) and b.stats != null:
			Placement.occupy(occupied_tiles, b.stats.footprint, _building_origin(b.global_position, b.stats.footprint))

	# Open the camera on the player's actual spawn rather than a fixed corner.
	if camera != null:
		camera.position = _clamp_camera(_tile_world(spawns.get(0, Vector2i(4, 4))))

func _tile_world(tile: Vector2i) -> Vector2:
	var t := tile
	if map_data != null:
		t.x = clampi(t.x, 0, map_data.width - 1)
		t.y = clampi(t.y, 0, map_data.height - 1)
	return Vector2((float(t.x) + 0.5) * TILE_SIZE, (float(t.y) + 0.5) * TILE_SIZE)

func _resolve_hq_tiles() -> Dictionary:
	if map_data == null:
		return {0: Vector2i(4, 4), 1: Vector2i(64, 52)}
	var player_fallback := Vector2i(4, 4)
	var ai_fallback := Vector2i(maxi(5, map_data.width - 5), maxi(5, map_data.height - 5))
	var authored_player := map_data.get_hq_spawn(0)
	var authored_ai := map_data.get_hq_spawn(1)
	if authored_player.x >= 0 and authored_player.y >= 0:
		player_fallback = authored_player
	if authored_ai.x >= 0 and authored_ai.y >= 0:
		ai_fallback = authored_ai
	var player_tile := _nearest_vehicle_tile(player_fallback)
	var reachable := _reachable_vehicle_tiles(player_tile)
	var ai_tile := _choose_ai_tile(ai_fallback, player_tile, reachable)
	var result := {0: player_tile, 1: ai_tile}
	for team in GameManager.teams:
		if int(team) in [0, 1] or result.has(int(team)):
			continue
		var preferred := map_data.get_hq_spawn(int(team)) if map_data != null else Vector2i(-1, -1)
		if preferred.x < 0 or preferred.y < 0:
			preferred = Vector2i(
				map_data.width - 5 - int(team) * 4 if map_data != null else 16,
				5 + int(team) * 4
			)
		var team_tile := _nearest_vehicle_tile(preferred)
		var team_reachable := _reachable_vehicle_tiles(team_tile)
		if team_reachable.is_empty() and map_data != null:
			for y in range(map_data.height):
				for x in range(map_data.width):
					if MapData.is_passable(map_data.get_terrain(x, y), 1):
						team_reachable[Vector2i(x, y)] = true
		var best: Vector2i = team_tile
		var best_score := -1.0
		for tile in team_reachable.keys():
			var min_sep := 9999
			for used in result.values():
				min_sep = mini(min_sep, _tile_separation(tile, used))
			var score := float(min_sep) - float(_tile_separation(tile, preferred)) * 0.01
			if score > best_score:
				best_score = score
				best = tile
		result[int(team)] = best
	return result

func _choose_ai_tile(preferred: Vector2i, player_tile: Vector2i, reachable: Dictionary) -> Vector2i:
	# Honour authored spawns when they are already valid and well separated.
	if reachable.has(preferred) and _tile_separation(preferred, player_tile) >= MIN_SPAWN_SEPARATION:
		return preferred
	var pool: Array = []
	var far_enough := false
	for tile in reachable.keys():
		pool.append(tile)
		if _tile_separation(tile, player_tile) >= MIN_SPAWN_SEPARATION:
			far_enough = true
	# Disconnected or tiny passable regions: pick any passable tile far away.
	if not far_enough and map_data != null:
		pool.clear()
		for y in range(map_data.height):
			for x in range(map_data.width):
				if MapData.is_passable(map_data.get_terrain(x, y), 1):
					pool.append(Vector2i(x, y))
	var best: Vector2i = preferred
	var best_score := -1.0
	for tile in pool:
		var score := float(_tile_separation(tile, player_tile)) - float(_tile_separation(tile, preferred)) * 0.01
		if score > best_score:
			best_score = score
			best = tile
	return best

func _tile_separation(a: Vector2i, b: Vector2i) -> int:
	return maxi(absi(a.x - b.x), absi(a.y - b.y))

func _reachable_vehicle_tiles(origin: Vector2i) -> Dictionary:
	var seen := {}
	if map_data == null or not _is_vehicle_tile(origin):
		return seen
	var queue: Array[Vector2i] = [origin]
	seen[origin] = true
	var head := 0
	var dirs := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
	while head < queue.size():
		var cur: Vector2i = queue[head]
		head += 1
		for d in dirs:
			var nb: Vector2i = cur + d
			if seen.has(nb) or not _is_vehicle_tile(nb):
				continue
			seen[nb] = true
			queue.append(nb)
	return seen

func _is_vehicle_tile(tile: Vector2i) -> bool:
	return map_data != null and map_data.in_bounds(tile.x, tile.y) \
		and MapData.is_passable(map_data.get_terrain(tile.x, tile.y), 1)

func _nearest_vehicle_tile(origin: Vector2i) -> Vector2i:
	if map_data == null:
		return origin
	var max_radius := maxi(map_data.width, map_data.height)
	for radius in range(0, max_radius):
		for dy in range(-radius, radius + 1):
			for dx in range(-radius, radius + 1):
				if maxi(absi(dx), absi(dy)) != radius:
					continue
				var t := origin + Vector2i(dx, dy)
				if _is_vehicle_tile(t):
					return t
	return origin

func _spawn_unit(pos: Vector2, team: int) -> void:
	_spawn_unit_by_id("riflebot", pos, team)

## Chess-style variant used for mirrored corporations (black/white).
func color_variant_for_team(team: int) -> int:
	var fac_id := GameManager.faction_for_team(team)
	return Faction.color_for_team(fac_id, _color_variant_count(team))

func _color_variant_count(team: int) -> int:
	# When several teams run the same corporation, later teams get a
	# black-or-white variant so players can tell them apart (chess colors).
	var count := 0
	var uf := GameManager.faction_for_team(team)
	for t in GameManager.teams:
		if int(t) >= team:
			break
		var other := GameManager.faction_for_team(int(t))
		if other == uf:
			count += 1
	return count

func _spawn_unit_by_id(uid: String, pos: Vector2, team: int) -> Node2D:
	var u = preload("res://scenes/unit.tscn").instantiate()
	var s: UnitStats = GameManager.registry.get_unit(uid)
	if s == null:
		s = UnitStats.new()
		s.id = uid
		s.display_name = uid.capitalize()
	u.setup(s, team)
	var uf = GameManager.faction_for_team(team)
	var variant := color_variant_for_team(team)
	var body = u.get_node_or_null("Body")
	if body:
		body.color = Faction.colorblind_color_of(uf, SettingsManager.colorblind_palette(), variant)
	u.global_position = pos
	units_container.add_child(u)
	if _stats_recording:
		record_match_stat(team, "units_trained", 1)
	return u

func _spawn_building_by_id(bid: String, pos: Vector2, team: int, constructing: bool = false) -> Node2D:
	var b = preload("res://scenes/building.tscn").instantiate()
	var s: BuildingStats = GameManager.registry.get_building(bid)
	if s == null:
		s = BuildingStats.new()
		s.id = bid
		s.display_name = bid.capitalize()
		s.is_hq = (bid == "hq")
	b.setup(s, team)
	var bf = GameManager.faction_for_team(team)
	var variant := color_variant_for_team(team)
	var bbody = b.get_node_or_null("Body")
	if bbody:
		bbody.color = Faction.colorblind_color_of(bf, SettingsManager.colorblind_palette(), variant)
	b.global_position = pos
	add_child(b)
	if constructing:
		b.constructing = true
		b.construction_total = float(s.build_time)
		b.construction_start = elapsed_time
	else:
		# Fortification blocks only register once the structure stands.
		GameManager.register_fort_block(b)
	if _stats_recording:
		record_match_stat(team, "buildings_built", 1)
	return b

## True when `b` is finished constructing (lazily completing it first
## when its elapsed-time budget has expired). Completed/test spawns and
## nulls count as constructed.
func _is_constructed(b: Node2D) -> bool:
	if b == null or not is_instance_valid(b):
		return true
	if not bool(b.get("constructing")):
		return true
	if b.has_method("_check_construction_complete"):
		b._check_construction_complete()
	return not bool(b.get("constructing"))

func _team_has_completed_building(team: int, bid: String) -> bool:
	for b in get_tree().get_nodes_in_group("buildings"):
		if is_instance_valid(b) and not b.is_exploding and int(b.team) == team and b.stats != null and String(b.stats.id) == bid:
			if _is_constructed(b):
				return true
	return false

## Construction finished: grant economy bonuses and fortification blocks
## that were deferred while the building was under construction.
func on_building_constructed(b: Node2D) -> void:
	if not is_instance_valid(b):
		return
	_apply_building_bonus(b, true)
	GameManager.register_fort_block(b)
	if b.stats != null and b.stats.id == "extractor" and not building_bonuses.has(b.get_instance_id()) \
			and int(b.team) == GameManager.local_team and is_instance_valid(status_label):
		status_label.text = "Extractor built away from a deposit: no collection bonus or payout."

func _world_mouse_pos(screen_pos: Vector2) -> Vector2:
	if camera == null:
		return screen_pos
	var offset := screen_pos - get_viewport_rect().size * 0.5
	# Undo the camera transform so orders/placement stay accurate while zoomed.
	return camera.position + Vector2(offset.x / camera.zoom.x, offset.y / camera.zoom.y)

func _unhandled_input(event):
	if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		toggle_pause()
		return
	if get_tree().paused:
		return
	if event is InputEventKey and event.pressed and event.keycode == KEY_F12:
		_capture_screenshot()
		return
	if event is InputEventMouseButton:
		var world_pos := _world_mouse_pos(event.position)
		if event.button_index == MOUSE_BUTTON_WHEEL_UP and event.pressed and camera:
			camera.zoom = _clamp_camera_zoom(camera.zoom * 1.12)
			camera.position = _clamp_camera(camera.position)
			return
		if event.button_index == MOUSE_BUTTON_WHEEL_DOWN and event.pressed and camera:
			camera.zoom = _clamp_camera_zoom(camera.zoom * 0.89)
			camera.position = _clamp_camera(camera.position)
			return
		# Spectators keep camera controls but cannot select, order or place.
		if GameManager.is_spectator:
			return
		if event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed and Input.is_key_pressed(KEY_ALT):
				_on_minimap_ping(world_pos)
				return
			if event.pressed and not pending_build_id.is_empty():
				var bid := pending_build_id
				var ctype := "fortify" if Fortification.is_fortification(bid) else "build"
				if submit_player_command({"type": ctype, "id": bid, "target_x": world_pos.x, "target_y": world_pos.y}):
					pending_build_id = ""
				return
			if event.pressed and not pending_target_action.is_empty():
				var action := pending_target_action
				var payload := {"type": action, "target_x": world_pos.x, "target_y": world_pos.y}
				if action in ["sonar_buoy", "patrol", "guard"]:
					payload["unit_ids"] = _selected_unit_ids()
				if action == "patrol":
					# Shift-click appends another patrol point and keeps
					# the targeting mode armed for the next click.
					payload["queue"] = Input.is_key_pressed(KEY_SHIFT)
				submit_player_command(payload)
				if not (action == "patrol" and Input.is_key_pressed(KEY_SHIFT)):
					pending_target_action = ""
				return
			if event.pressed:
				drag_selecting = true
				drag_start = world_pos
				drag_current = world_pos
			else:
				drag_selecting = false
				_complete_selection(drag_start, world_pos, Input.is_key_pressed(KEY_SHIFT), event.double_click)
				queue_redraw()
		elif event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
			if not pending_build_id.is_empty() or not pending_target_action.is_empty():
				pending_build_id = ""
				pending_target_action = ""
				return
			if is_instance_valid(selected_building) and selected_building.team == GameManager.local_team:
				submit_player_command({
					"type": "rally",
					"x": selected_building.global_position.x,
					"y": selected_building.global_position.y,
					"rally_x": world_pos.x, "rally_y": world_pos.y,
				})
			else:
				# Right-click on a visible enemy is a targeted attack;
				# anywhere else it is a (formation) move. The attack-move
				# modifier is the remappable cmd_attack_move hotkey, not a
				# hardcoded key that collides with camera-left.
				var clicked_enemy = _unit_at(world_pos)
				var is_enemy_click := clicked_enemy != null and int(clicked_enemy.team) != GameManager.local_team \
					and not GameManager.is_allied(GameManager.local_team, int(clicked_enemy.team))
				if not is_enemy_click:
					var clicked_bld := _building_at(world_pos)
					is_enemy_click = clicked_bld != null and int(clicked_bld.team) != GameManager.local_team \
						and not GameManager.is_allied(GameManager.local_team, int(clicked_bld.team))
				var sel_ids := _selected_unit_ids()
				if is_enemy_click and not sel_ids.is_empty():
					submit_player_command({
						"type": "attack", "unit_ids": sel_ids,
						"target_x": world_pos.x, "target_y": world_pos.y,
					})
				else:
					_issue_move_order(world_pos, Input.is_key_pressed(int(SettingsManager.hotkey("cmd_attack_move"))), Input.is_key_pressed(KEY_SHIFT))
	elif event is InputEventMouseMotion and drag_selecting:
		drag_current = _world_mouse_pos(event.position)
		queue_redraw()
	elif event is InputEventKey and event.pressed and not event.echo:
		_handle_hotkey(event)

func _complete_selection(start_p: Vector2, end_p: Vector2, additive: bool, double_click: bool = false) -> void:
	if not additive:
		for u in selected_units:
			if is_instance_valid(u):
				u.selected = false
		selected_units.clear()
		if is_instance_valid(selected_building):
			selected_building.selected = false
		selected_building = null

	if start_p.distance_to(end_p) < 12.0:
		var clicked = _unit_at(end_p)
		if clicked and int(clicked.team) == GameManager.local_team:
			if double_click and clicked.stats:
				for u in _get_team_units(GameManager.local_team):
					if u.stats and u.stats.id == clicked.stats.id:
						u.selected = true
						if not selected_units.has(u):
							selected_units.append(u)
				if camera != null:
					camera.position = _clamp_camera(clicked.global_position)
			else:
				clicked.selected = true
				if not selected_units.has(clicked):
					selected_units.append(clicked)
		else:
			var bld := _building_at(end_p)
			if bld and int(bld.team) == GameManager.local_team:
				selected_building = bld
				bld.selected = true
	else:
		var rect := Rect2(start_p, end_p - start_p).abs()
		for u in units_container.get_children():
			if is_instance_valid(u) and not u.is_exploding and int(u.team) == GameManager.local_team and rect.has_point(u.global_position):
				u.selected = true
				if not selected_units.has(u):
					selected_units.append(u)
	if not selected_units.is_empty():
		AudioManager.play_bark("select", GameManager.faction_for_team(GameManager.local_team))

func _issue_move_order(target: Vector2, is_attack_move: bool = true, queued: bool = false) -> void:
	var ids := _selected_unit_ids()
	if ids.is_empty():
		return
	var cmd := {
		"type": "move", "team": GameManager.local_team, "unit_ids": ids,
		"target_x": target.x, "target_y": target.y,
		"attack_move": is_attack_move,
		"formation": formation_style,
		"queue": queued,
	}
	if submit_player_command(cmd):
		AudioManager.play_bark(
			"attack" if is_attack_move else "move",
			GameManager.faction_for_team(GameManager.local_team),
		)

func _set_control_group(index: int) -> void:
	control_groups[index] = selected_units.duplicate()
	if is_instance_valid(status_label):
		status_label.text = "Control group %d: %d units" % [index, control_groups[index].size()]

func _recall_control_group(index: int) -> void:
	if not control_groups.has(index):
		return
	for u in selected_units:
		if is_instance_valid(u):
			u.selected = false
	selected_units.clear()
	var centroid := Vector2.ZERO
	var count := 0
	var live_group: Array = []
	for u in control_groups[index]:
		if is_instance_valid(u) and not u.is_exploding:
			u.selected = true
			selected_units.append(u)
			live_group.append(u)
			centroid += u.global_position
			count += 1
	control_groups[index] = live_group
	if count > 0 and camera != null:
		camera.position = _clamp_camera(centroid / float(count))

func _handle_hotkey(event: InputEventKey) -> void:
	if is_instance_valid(chat_input) and chat_input.has_focus():
		return
	if event.keycode == KEY_ENTER or event.keycode == KEY_KP_ENTER:
		toggle_chat_panel()
		return
	if GameManager.is_spectator:
		return
	if event.keycode >= KEY_0 and event.keycode <= KEY_9 and Input.is_key_pressed(KEY_CTRL):
		var grp := int(event.keycode - KEY_0)
		if Input.is_key_pressed(KEY_SHIFT):
			_recall_control_group(grp)
		else:
			_set_control_group(grp)
		return
	var kc := int(event.keycode)
	var matched := true
	match kc:
		KEY_1: _player_train_unit("riflebot")
		KEY_2: _player_train_unit("rocketbot")
		KEY_3: _player_train_unit("stealthbot")
		KEY_4: _player_train_unit("mbt")
		KEY_5: _player_train_unit("aa_vehicle")
		KEY_6: _player_train_unit("fighter_drone")
		KEY_7: _player_train_unit("hovercraft")
		KEY_X: _cancel_selected_building_queue()
		KEY_F5: quicksave_match()
		KEY_F9: quickload_match()
		KEY_DELETE:
			if is_instance_valid(selected_building):
				submit_player_command({
					"type": "demolish",
					"target_x": selected_building.global_position.x,
					"target_y": selected_building.global_position.y,
				})
		_: matched = false
	if matched:
		return
	if kc == int(SettingsManager.hotkey("cmd_capture")):
		_enter_target_mode("capture")
	elif kc == int(SettingsManager.hotkey("cmd_embark")):
		_player_embark_selected()
	elif kc == int(SettingsManager.hotkey("cmd_disembark")):
		_player_disembark_selected()
	elif kc == int(SettingsManager.hotkey("build_extractor")):
		_enter_build_mode("extractor")
	elif kc == int(SettingsManager.hotkey("build_turret")):
		_enter_build_mode("turret")
	elif kc == int(SettingsManager.hotkey("build_power")):
		_enter_build_mode("power_plant")
	elif kc == int(SettingsManager.hotkey("build_wall")):
		_enter_build_mode("wall")
	elif kc == int(SettingsManager.hotkey("build_wire")):
		_enter_build_mode("barbed_wire")
	elif kc == int(SettingsManager.hotkey("build_missile_tower")):
		_enter_build_mode("missile_tower")
	elif kc == int(SettingsManager.hotkey("cmd_tech")):
		_player_upgrade_tech()
	elif kc == int(SettingsManager.hotkey("cmd_research")):
		_open_research_dialog()
	elif kc == int(SettingsManager.hotkey("cmd_sonar_buoy")):
		_enter_target_mode("sonar_buoy")
	elif kc == int(SettingsManager.hotkey("cmd_laser")):
		_enter_target_mode("laser")
	elif kc == int(SettingsManager.hotkey("cmd_nuke")):
		_enter_target_mode("nuke")
	elif kc == int(SettingsManager.hotkey("cmd_patrol")):
		_enter_target_mode("patrol")
	elif kc == int(SettingsManager.hotkey("cmd_guard")):
		_enter_target_mode("guard")
	elif kc == int(SettingsManager.hotkey("cmd_formation")):
		_cycle_formation_style()
	elif kc == int(SettingsManager.hotkey("cmd_hold")):
		var ids := _selected_unit_ids()
		if not ids.is_empty():
			submit_player_command({"type": "hold", "unit_ids": ids})
	elif kc == int(SettingsManager.hotkey("cmd_stop")):
		var stop_ids := _selected_unit_ids()
		if not stop_ids.is_empty():
			submit_player_command({"type": "stop", "unit_ids": stop_ids})

## Compact "Oil 50 · Iron 25 · Food 3" rendering of a wallet-cost dict.
func _cost_text(cost: Dictionary) -> String:
	var names := {Economy.Res.OIL: "Oil", Economy.Res.IRON: "Iron", Economy.Res.GEOTHERMAL: "Geo", Economy.Res.FOOD: "Food"}
	var parts: Array[String] = []
	for res in [Economy.Res.OIL, Economy.Res.IRON, Economy.Res.GEOTHERMAL, Economy.Res.FOOD]:
		var amt := int(cost.get(res, 0))
		if amt > 0:
			parts.append("%s %d" % [names[res], amt])
	return " · ".join(parts) if not parts.is_empty() else "Free"

func _unit_tooltip(uid: String) -> String:
	var s := GameManager.registry.get_unit(uid)
	if s == null:
		return uid
	var cost := _wallet_cost(Faction.effective_unit_cost(GameManager.faction_for_team(GameManager.local_team), s))
	return "%s\nCost: %s\nHP %d · Dmg %d · Range %.0f · Build %.1fs · Pop %d" % [
		s.display_name, _cost_text(cost), int(s.hp), int(s.base_damage), float(s.range_px), float(s.build_time), int(s.pop_cost),
	]

func _building_tooltip(bid: String) -> String:
	var bs := GameManager.registry.get_building(bid)
	if bs == null:
		return bid
	return "%s\nCost: %s\nHP %d · Build %.1fs" % [
		bs.display_name, _cost_text(_wallet_cost(bs.cost_dict())), int(bs.hp), float(bs.build_time),
	]

## The first seven command-bar buttons are the 1-7 train hotkeys.
func _apply_train_button_tooltips(btn_bar: Container) -> void:
	var hotkey_units := ["riflebot", "rocketbot", "stealthbot", "mbt", "aa_vehicle", "fighter_drone", "hovercraft"]
	var idx := 0
	for child in btn_bar.get_children():
		if idx >= hotkey_units.size():
			break
		if child is Button:
			(child as Button).tooltip_text = _unit_tooltip(hotkey_units[idx])
			idx += 1

## UnitInspector stance buttons route through the normal pipelines.
func _on_unit_stance_requested(stance: String) -> void:
	var ids := _selected_unit_ids()
	if ids.is_empty():
		return
	match stance:
		"hold":
			submit_player_command({"type": "hold", "unit_ids": ids})
		"stop":
			submit_player_command({"type": "stop", "unit_ids": ids})
		"patrol":
			_enter_target_mode("patrol")
		"guard":
			_enter_target_mode("guard")

## Refresh the tutorial objective label from latched live-play flags.
func _update_tutorial_hud() -> void:
	if not GameManager.tutorial_mode or not is_instance_valid(tutorial_label):
		return
	var local := GameManager.local_team
	if not selected_units.is_empty():
		tutorial_flags["select"] = true
	var stats: Dictionary = match_stats.get(local, {})
	if int(stats.get("units_trained", 0)) > 0:
		tutorial_flags["train"] = true
	var building_total := 0
	for count in _get_team_building_counts(local).values():
		building_total += int(count)
	if building_total > 1:
		tutorial_flags["build"] = true
	if TutorialRef.is_complete(tutorial_flags):
		tutorial_label.text = "Tutorial complete — good hunting, Commander!"
		return
	var step: Dictionary = TutorialRef.current_step(tutorial_flags)
	tutorial_label.text = "Tutorial (%d/%d): %s — %s" % [
		TutorialRef.completed_count(tutorial_flags), TutorialRef.STEP_IDS.size(),
		String(step.get("title", "")), String(step.get("text", "")),
	]

func _wallet_cost(s_cost: Dictionary) -> Dictionary:
	return {
		Economy.Res.OIL: int(s_cost.get("oil", 0)),
		Economy.Res.IRON: int(s_cost.get("iron", 0)),
		Economy.Res.GEOTHERMAL: int(s_cost.get("geo", 0)),
		Economy.Res.FOOD: int(s_cost.get("food", 0)),
	}

func _player_train_unit(uid: String) -> void:
	submit_player_command({"type": "train", "id": uid})

func _selected_unit_ids() -> Array:
	var ids: Array = []
	for u in selected_units:
		if is_instance_valid(u):
			ids.append(int(u.net_id))
	return ids

func _player_embark_selected() -> int:
	var ids := _selected_unit_ids()
	if ids.is_empty():
		return 0
	return ids.size() if submit_player_command({"type": "embark", "unit_ids": ids}) else 0

func _player_disembark_selected() -> int:
	var ids := _selected_unit_ids()
	if ids.is_empty():
		return 0
	return ids.size() if submit_player_command({"type": "disembark", "unit_ids": ids}) else 0

func _embark_units_for_team(team: int, candidates: Array) -> int:
	var transports: Array = []
	for u in _get_team_units(team):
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
			selected_units.erase(u)
			loaded += 1
	if loaded > 0 and is_instance_valid(status_label):
		status_label.text = "Embarked %d unit(s) into transport" % loaded
	return loaded

func _disembark_units_for_team(team: int, candidates: Array) -> int:
	var unloaded := 0
	var list := candidates if not candidates.is_empty() else _get_team_units(team)
	for u in list:
		if is_instance_valid(u) and not u.is_exploding and u.team == team and u.has_method("disembark_all"):
			unloaded += u.disembark_all()
	if unloaded > 0 and is_instance_valid(status_label):
		status_label.text = "Disembarked %d unit(s)" % unloaded
	return unloaded

func _command_units(team: int, cmd: Dictionary) -> Array:
	var ids: Array = cmd.get("unit_ids", [])
	if ids.is_empty():
		return _get_team_units(team)
	var by_id: Dictionary = {}
	for u in _get_team_units(team):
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
func _deploy_sonar_buoys(team: int, units: Array, world_pos: Vector2) -> bool:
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
		if elapsed_time < float(sonar_cooldowns.get(net_id, -INF)):
			continue
		sonar_buoys.append(SonarBuoy.make(team, net_id, world_pos, elapsed_time))
		sonar_cooldowns[net_id] = elapsed_time + SonarBuoy.COOLDOWN_SEC
		deployed += 1
	if deployed > 0 and team == GameManager.local_team:
		AudioManager.play_bark("sonar_buoy", GameManager.faction_for_team(team))
		if is_instance_valid(status_label):
			status_label.text = "Deployed %d sonar buoy(s): submerged contacts are visible for %.0fs" % [
				deployed, SonarBuoy.LIFETIME_SEC,
			]
	return deployed > 0

func _cleanup_sonar_buoys() -> void:
	for i in range(sonar_buoys.size() - 1, -1, -1):
		if not SonarBuoy.is_active(sonar_buoys[i], elapsed_time):
			sonar_buoys.remove_at(i)
	# Cooldowns are keyed by ship net_id; expired keys must not accumulate
	# across a long match with many destroyed/rebuilt corvettes.
	for net_id in sonar_cooldowns.keys():
		if elapsed_time >= float(sonar_cooldowns[net_id]):
			sonar_cooldowns.erase(net_id)

## Called by unit targeting and fog rendering so a buoy reveals submarines to
## its owner and that owner's allies, never to the opposing side.
func sonar_reveals(observer_team: int, target_pos: Vector2) -> bool:
	for buoy in sonar_buoys:
		if SonarBuoy.reveals_sub(buoy, observer_team, target_pos, true):
			return true
	return false

func _capture_with_workers(team: int, units: Array, world_pos: Vector2) -> bool:
	var target := _building_at(world_pos)
	if target == null or GameManager.is_allied(team, int(target.team)) or target.stats == null:
		return false
	if not UnitRegistry.is_production_building(target.stats.id):
		if is_instance_valid(status_label) and team == GameManager.local_team:
			status_label.text = "Only damaged production buildings can be captured"
		return false
	if not _is_constructed(target):
		return false
	var ordered := 0
	for u in units:
		if not is_instance_valid(u) or u.stats == null or not UnitRegistry.is_worker_unit(u.stats.id):
			continue
		u.stop_command()
		u.move_to(target.global_position + Vector2(18, 0), false)
		ordered += 1
	return ordered > 0

func _demolish_building_for_team(team: int, world_pos: Vector2) -> bool:
	var target := _building_at(world_pos)
	if target == null or int(target.team) != team or target.stats == null:
		return false
	if target.stats.is_hq:
		if is_instance_valid(status_label) and team == GameManager.local_team:
			status_label.text = "HQ cannot be demolished"
		return false
	var wallet := ResourceManager.get_wallet(team)
	var refund := _wallet_cost(target.stats.cost_dict())
	for res in refund.keys():
		var value := int(refund[res])
		wallet[int(res)] = int(wallet.get(int(res), 0)) + maxi(1, int(float(value) * 0.25))
	var pos := target.global_position
	target.take_damage(float(target.hp))
	if is_instance_valid(status_label) and team == GameManager.local_team:
		status_label.text = "Demolished %s at (%.0f, %.0f); 25%% refunded" % [target.stats.display_name, pos.x, pos.y]
	return true

func _apply_diplomacy(team: int, action: String, target_team: int) -> bool:
	var ok := GameManager.apply_diplomacy(team, action, target_team)
	if ok and team == GameManager.local_team and is_instance_valid(status_label):
		status_label.text = "Diplomacy %s with Team %d" % [action, target_team]
	return ok

## Funnel every human command through the secure host pipeline in P2P matches.
## The team is always derived from this client's lobby seat, and coordinates
## are mirrored into the `x`/`y` fields expected by `NetSecurity.sanitize_command`.
## Single-player still applies immediately; a relayed client verdict is async.
func _prepare_player_command(cmd: Dictionary) -> Dictionary:
	var full := cmd.duplicate()
	full["team"] = GameManager.local_team
	var target := _cmd_world_target(full)
	if is_finite(target.x) and is_finite(target.y):
		full["x"] = target.x
		full["y"] = target.y
	if String(full.get("type", "")) == "capture" and not full.has("unit_ids"):
		var workers: Array = []
		for u in selected_units:
			if is_instance_valid(u) and u.stats != null and UnitRegistry.is_worker_unit(u.stats.id):
				workers.append(int(u.net_id))
		full["unit_ids"] = workers
	return full

func submit_player_command(cmd: Dictionary) -> bool:
	var full := _prepare_player_command(cmd)
	if NetworkManager.is_network_match():
		return NetworkManager.send_command(full)
	return apply_command(full)

## `internal` is reserved for simulation-controlled AI commands: spectators
## have no human command authority, but the match still needs AI decisions.
func apply_command(cmd: Dictionary, internal: bool = false) -> bool:
	if GameManager.is_spectator and not internal:
		return false
	var ctype := String(cmd.get("type", ""))
	var team := int(cmd.get("team", GameManager.local_team))
	var ok := false
	match ctype:
		"train":
			ok = _train_unit_for_team(team, String(cmd.get("id", "")))
		"build", "fortify":
			ok = _build_structure_for_team(team, String(cmd.get("id", "")), _cmd_world_target(cmd))
		"embark":
			ok = _embark_units_for_team(team, _command_units(team, cmd)) > 0
		"disembark":
			ok = _disembark_units_for_team(team, _command_units(team, cmd)) > 0
		"move":
			var target := _cmd_world_target(cmd)
			var am := bool(cmd.get("attack_move", true))
			var units := _command_units(team, cmd)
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
				var style := int(cmd.get("formation", formation_style))
				var offsets := Formation.tactical_offsets(roles, target - centroid, style, 28.0)
				var queued := bool(cmd.get("queue", false))
				for i in range(units.size()):
					units[i].move_to(target + offsets[i], am, true, true, queued)
			ok = not units.is_empty()
		"patrol":
			var p_target := _cmd_world_target(cmd)
			var p_units := _command_units(team, cmd)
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
			var g_target := _cmd_world_target(cmd)
			var g_units := _command_units(team, cmd)
			if g_target != Vector2.INF and not g_units.is_empty():
				var g_offsets := Formation.grid_offsets(g_units.size(), 28.0)
				for i in range(g_units.size()):
					if g_units[i].has_method("guard_at"):
						g_units[i].guard_at(g_target + g_offsets[i])
					else:
						g_units[i].move_to(g_target + g_offsets[i], true)
				ok = true
		"hold", "stop":
			for u in _command_units(team, cmd):
				u.stop_command()
				u.hold_position = (ctype == "hold")
			ok = true
		"tech":
			ok = _research_node(team, String(cmd.get("id", "")))
		"attack":
			# Focus fire on the specific enemy at the target point (unit
			# first, then building); if it already moved/died, fall back
			# to an attack-move onto the point so the order is not lost.
			var a_pos := _cmd_world_target(cmd)
			var a_units := _command_units(team, cmd)
			var a_target: Node2D = null
			if a_pos != Vector2.INF:
				var clicked_unit = _unit_at(a_pos)
				if clicked_unit != null and not GameManager.is_allied(team, int(clicked_unit.team)):
					a_target = clicked_unit
				else:
					var clicked_bld := _building_at(a_pos)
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
			ok = _capture_with_workers(team, _command_units(team, cmd), _cmd_world_target(cmd))
		"demolish":
			ok = _demolish_building_for_team(team, _cmd_world_target(cmd))
		"diplomacy":
			ok = _apply_diplomacy(team, String(cmd.get("action", "")), int(cmd.get("target_team", -1)))
		"sonar_buoy":
			ok = _deploy_sonar_buoys(team, _command_units(team, cmd), _cmd_world_target(cmd))
		"rally":
			var rally_pos := Vector2(float(cmd.get("rally_x", 0.0)), float(cmd.get("rally_y", 0.0)))
			ok = _set_building_rally_for_team(team, _cmd_world_target(cmd), rally_pos, bool(cmd.get("reset", false)))
		"cancel_queue":
			ok = _cancel_building_queue_for_team(team, _cmd_world_target(cmd), int(cmd.get("index", -1)))
		"ping":
			var ping_pos := _cmd_world_target(cmd)
			if ping_pos != Vector2.INF:
				tactical_pings.append({"pos": ping_pos, "timer": 4.0})
				while tactical_pings.size() > 12:
					tactical_pings.pop_front()
				queue_redraw()
				ok = true
		"chat":
			ok = _receive_chat_message(team, String(cmd.get("text", "")), String(cmd.get("scope", "all")))
		"surrender":
			ok = _apply_surrender(team, String(cmd.get("action", "propose")))
		"laser", "nuke":
			# Team ownership is enforced by the host pipeline for relayed input;
			# local input always carries this client's authoritative team.
			# The Strategic Uplinks tech is necessary but not sufficient: the
			# weapon system itself must exist — a live orbital_uplink for the
			# laser, a live silo (or ballistic submarine) for the nuke.
			if not team_has_tech(team, "strategic_uplinks"):
				if is_instance_valid(status_label):
					status_label.text = "Research Strategic Uplinks (Orbital & Nuke) first"
				return false
			if ctype == "laser" and not _team_has_completed_building(team, "orbital_uplink"):
				if is_instance_valid(status_label):
					status_label.text = "Build an Orbital Laser Uplink first"
				return false
			if ctype == "nuke" and not _team_has_completed_building(team, "silo") and not _team_has_ballistic_sub(team):
				if is_instance_valid(status_label):
					status_label.text = "Build a Nuclear Silo first"
				return false
			var target := _cmd_world_target(cmd)
			ok = _player_fire_orbital_laser(target, team) if ctype == "laser" else _player_fire_nuke(target, team)
	if ok and not internal and team == GameManager.local_team:
		if ctype == "attack" or (ctype == "move" and bool(cmd.get("attack_move", true))):
			tutorial_flags["attack"] = true
	if ok:
		_record_replay_command(cmd, ctype, team)
	return ok

func _cmd_world_target(cmd: Dictionary) -> Vector2:
	if cmd.has("target_x") and cmd.has("target_y"):
		return Vector2(float(cmd.get("target_x", 0.0)), float(cmd.get("target_y", 0.0)))
	if cmd.has("x") and cmd.has("y"):
		return Vector2(float(cmd.get("x", 0.0)), float(cmd.get("y", 0.0)))
	return Vector2.INF

## Record accepted commands into the Replay log (Step 15).
func _record_replay_command(cmd: Dictionary, ctype: String, team: int) -> void:
	replay_log.seed = int(GameManager.match_seed)
	replay_log.map_name = ["Desert", "Island Chain", "Forest", "Custom"][clampi(GameManager.map_type, 0, 3)]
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
	c.tick = int(elapsed_time * 60.0)
	c.player_id = team
	c.target_pos = _cmd_world_target(cmd)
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
		var bpos := _cmd_world_target(cmd)
		c.target_pos = Vector2(float(cmd.get("rally_x", bpos.x)), float(cmd.get("rally_y", bpos.y)))
		c.build_type = "%d,%d,%d" % [int(bpos.x), int(bpos.y), 1 if bool(cmd.get("reset", false)) else 0]
	if ctype == "cancel_queue":
		c.build_type = str(int(cmd.get("index", -1)))
	if ctype == "move":
		# Preserve formation + shift-queue through replay (build_type was
		# unused for moves); old replays have "" and decode as defaults.
		c.build_type = "%d,%d" % [int(cmd.get("formation", formation_style)), 1 if bool(cmd.get("queue", false)) else 0]
	if ctype == "patrol":
		c.build_type = "q%d" % (1 if bool(cmd.get("queue", false)) else 0)
	var ids: Array = cmd.get("unit_ids", [])
	# Non-unit orders must not inherit whatever happened to be selected.
	if ids.is_empty() and ctype in ["move", "patrol", "guard", "hold", "stop", "embark", "disembark"]:
		for u in selected_units:
			if is_instance_valid(u):
				ids.append(u.net_id)
	for v in ids:
		c.unit_ids.append(int(v))
	replay_log.record(c)

## Save the replay log to user://replays/match.json.
func save_replay() -> Error:
	DirAccess.make_dir_recursive_absolute("user://replays")
	var path := "user://replays/match.json"
	var werr := SaveGame.atomic_write(path, JSON.stringify(replay_log.to_dict()))
	if werr != OK:
		return werr
	if is_instance_valid(status_label):
		status_label.text = "Replay saved (%d commands)" % replay_log.command_count()
	return OK

func _train_unit_for_team(team: int, uid: String) -> bool:
	var s := GameManager.registry.get_unit(uid)
	if s == null:
		return false
	var fac_id := GameManager.faction_for_team(team)
	if s.ai_only:
		if not GameManager.is_ai_team(team) or fac_id != s.native_faction:
			if team == GameManager.local_team and is_instance_valid(status_label):
				status_label.text = "%s is exclusive to %s (AI only)" % [
					s.display_name, Faction.name_of(s.native_faction),
				]
			return false
	# Production tiers are enforced before spending: no free fallback spawn at
	# fixed coordinates when the required factory is missing.
	var valid_producers := UnitRegistry.producer_ids_for_unit(uid, s.unit_class)
	var producer: Node2D = null
	var best_q_len := 999999
	for b in get_tree().get_nodes_in_group("buildings"):
		if is_instance_valid(b) and not b.is_exploding and b.team == team and b.stats != null and _is_constructed(b):
			if String(b.stats.id) in valid_producers and b.has_method("enqueue_unit"):
				var q_len: int = b.production_queue.size() if "production_queue" in b else 0
				if q_len < best_q_len:
					best_q_len = q_len
					producer = b
	if producer == null:
		if team == GameManager.local_team and is_instance_valid(status_label):
			status_label.text = "%s requires: %s" % [uid, ", ".join(PackedStringArray(valid_producers))]
		return false
	# Population cap is enforced, not just displayed: alive units plus
	# queued production must fit under the team's cap (farms raise it).
	var cap := int(ResourceManager.caps.get(team, 20))
	if _team_population(team) + int(s.pop_cost) > cap:
		if team == GameManager.local_team and is_instance_valid(status_label):
			status_label.text = "Population cap reached (%d/%d) — build Hydroponic Farms for +8 each" % [_team_population(team), cap]
		return false
	var wallet := ResourceManager.get_wallet(team)
	var cost := _wallet_cost(Faction.effective_unit_cost(fac_id, s))
	if not Economy.spend(wallet, cost):
		return false
	producer.enqueue_unit(uid, s.build_time, cost)
	return true

## Population slots in use: every live unit plus everything still queued.
func _team_population(team: int) -> int:
	var total := 0
	for u in _get_team_units(team):
		if is_instance_valid(u) and u.stats != null and not u.is_exploding:
			total += int(u.stats.pop_cost)
	for b in get_tree().get_nodes_in_group("buildings"):
		if is_instance_valid(b) and not b.is_exploding and int(b.team) == team and "production_queue" in b:
			for item in b.production_queue:
				var qs := GameManager.registry.get_unit(String(item.get("id", "")))
				if qs != null:
					total += int(qs.pop_cost)
	return total

func _enter_build_mode(bid: String) -> void:
	pending_target_action = ""
	pending_build_id = bid
	if is_instance_valid(status_label):
		status_label.text = "Place %s: Left-Click map to build, Right-Click to cancel" % bid

func _enter_target_mode(action: String) -> void:
	pending_build_id = ""
	pending_target_action = action
	if is_instance_valid(status_label):
		status_label.text = "Target %s: Left-Click coordinates, Right-Click to cancel" % action.to_upper()

func _cancel_selected_building_queue() -> void:
	if is_instance_valid(selected_building) and int(selected_building.team) == GameManager.local_team:
		submit_player_command({
			"type": "cancel_queue",
			"target_x": selected_building.global_position.x,
			"target_y": selected_building.global_position.y,
		})

func _reset_selected_building_rally() -> void:
	if is_instance_valid(selected_building) and int(selected_building.team) == GameManager.local_team:
		submit_player_command({
			"type": "rally", "reset": true,
			"x": selected_building.global_position.x,
			"y": selected_building.global_position.y,
		})

## Host-side rally application: the building is resolved by position and
## must belong to the commanding team. Returns true when applied.
func _set_building_rally_for_team(team: int, building_pos: Vector2, rally_pos: Vector2, reset: bool) -> bool:
	var target := _building_at(building_pos)
	if target == null or int(target.team) != team or not target.has_method("set_rally"):
		return false
	if reset:
		target.has_rally = false
		target.rally_point = target.global_position + (Vector2(56, 56) if team == 0 else Vector2(-56, -56))
	else:
		target.set_rally(rally_pos)
	if team == GameManager.local_team and is_instance_valid(status_label) and target.stats != null:
		status_label.text = "Reset rally point for %s" % target.stats.display_name if reset else "Rally point set for %s" % target.stats.display_name
	return true

## Host-side queue cancellation (index -1 cancels the last queued item).
## The paid cost is refunded: in full for queued items, proportionally
## for the item currently building (design §11 cancellation rule).
func _cancel_building_queue_for_team(team: int, building_pos: Vector2, index: int) -> bool:
	var target := _building_at(building_pos)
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
		fallback = _wallet_cost(Faction.effective_unit_cost(GameManager.faction_for_team(team), us))
	var refund := Production.cancel_refund(target.production_queue, idx, fallback)
	var cancelled: String = target.cancel_queued_at(idx) if target.has_method("cancel_queued_at") else target.cancel_last_queued()
	if cancelled.is_empty():
		return false
	if not refund.is_empty():
		Economy.grant(ResourceManager.get_wallet(team), refund)
	if team == GameManager.local_team and is_instance_valid(status_label):
		status_label.text = "Cancelled queued %s (refunded)" % cancelled
	return true

func _demolish_selected_building() -> void:
	if is_instance_valid(selected_building) and selected_building.team == GameManager.local_team:
		submit_player_command({
			"type": "demolish",
			"target_x": selected_building.global_position.x,
			"target_y": selected_building.global_position.y,
		})

## A ballistic submarine counts as a mobile nuclear launch platform.
func _team_has_ballistic_sub(team: int) -> bool:
	for u in _get_team_units(team):
		if is_instance_valid(u) and not u.is_exploding and u.stats != null and String(u.stats.id) == "ballistic_sub":
			return true
	return false

func _team_has_builder_for(team: int, bid: String) -> bool:
	if not UnitRegistry.requires_advanced_builder(bid):
		return true
	for u in _get_team_units(team):
		if u.stats and UnitRegistry.can_unit_construct(u.stats.id, bid):
			return true
	return false

func _team_has_worker_near(team: int, pos: Vector2) -> bool:
	for u in _get_team_units(team):
		if u.stats and UnitRegistry.is_worker_unit(u.stats.id) and u.global_position.distance_to(pos) <= 96.0:
			return true
	return false

func _near_resource_deposit(pos: Vector2) -> bool:
	for rd in resource_deposits:
		if pos.distance_to(Vector2(rd.get("pos", Vector2.ZERO))) <= 112.0:
			return true
	return false

## Flat rate an extractor adds for each deposit type. A live extractor is
## credited for its nearest undepleted deposit's resource only — the old
## behaviour paid all three resources for any nearby deposit forever.
const EXTRACTOR_RATES := {
	Economy.Res.OIL: 8, Economy.Res.IRON: 12, Economy.Res.GEOTHERMAL: 5, Economy.Res.FOOD: 8,
}

func _nearest_live_deposit(pos: Vector2) -> Dictionary:
	var best := {}
	var best_dist := 112.0
	for rd in resource_deposits:
		var dep: ResourceDeposit = rd.get("deposit", null)
		if dep == null or dep.is_depleted():
			continue
		var dpos: Vector2 = rd.get("pos", Vector2.ZERO)
		var dist := pos.distance_to(dpos)
		if dist <= best_dist:
			best_dist = dist
			best = rd
	return best

func _bonus_for_building(b: Node2D) -> Dictionary:
	if not is_instance_valid(b) or b.stats == null:
		return {}
	if not _is_constructed(b):
		return {}
	var team := int(b.team)
	if b.stats.id == "extractor":
		var rd := _nearest_live_deposit(b.global_position)
		if not rd.is_empty():
			var dep_type := int((rd["deposit"] as ResourceDeposit).type)
			return {
				"team": team, "cap": 0,
				"rates": {dep_type: int(EXTRACTOR_RATES.get(dep_type, 0))},
			}
	if b.stats.id == "farm":
		return {"team": team, "cap": 8, "rates": {}}
	return {}

func _apply_building_bonus(b: Node2D, apply: bool) -> void:
	if not is_instance_valid(b):
		return
	var key := b.get_instance_id()
	if not apply:
		if not building_bonuses.has(key):
			return
		var old: Dictionary = building_bonuses[key]
		building_bonuses.erase(key)
		var old_team := int(old.get("team", b.team))
		for res in (old.get("rates", {}) as Dictionary).keys():
			var amount := int((old["rates"] as Dictionary)[res])
			ResourceManager.set_rate(old_team, int(res), maxi(0, ResourceManager.get_base_rate(old_team, int(res)) - amount))
		ResourceManager.caps[old_team] = maxi(0, int(ResourceManager.caps.get(old_team, 20)) - int(old.get("cap", 0)))
		return
	if building_bonuses.has(key):
		return
	var bonus := _bonus_for_building(b)
	if bonus.is_empty():
		return
	building_bonuses[key] = bonus
	var team := int(bonus.get("team", b.team))
	for res in (bonus.get("rates", {}) as Dictionary).keys():
		var amount := int((bonus["rates"] as Dictionary)[res])
		ResourceManager.set_rate(team, int(res), ResourceManager.get_base_rate(team, int(res)) + amount)
	ResourceManager.caps[team] = int(ResourceManager.caps.get(team, 20)) + int(bonus.get("cap", 0))

func _rebuild_building_bonuses() -> void:
	# Called after quickload: restored base rates already include building
	# bonuses, so rates are re-tracked (not re-applied) for exact future
	# revocation. Caps, however, are recomputed absolutely from building
	# counts (20 base + 8 per farm) instead of trusting incremental drift.
	building_bonuses.clear()
	for pid in _economy_team_ids():
		ResourceManager.caps[int(pid)] = 20
	for b in get_tree().get_nodes_in_group("buildings"):
		if not is_instance_valid(b) or ("is_exploding" in b and b.is_exploding):
			continue
		var bonus := _bonus_for_building(b)
		if not bonus.is_empty():
			building_bonuses[b.get_instance_id()] = bonus
			var bteam := int(bonus.get("team", b.team))
			ResourceManager.caps[bteam] = int(ResourceManager.caps.get(bteam, 20)) + int(bonus.get("cap", 0))

func on_building_destroyed(b: Node2D) -> void:
	_apply_building_bonus(b, false)
	if is_instance_valid(b):
		record_match_stat(int(b.team), "buildings_lost", 1)
		# Free the footprint tiles so the site can be rebuilt on; previously
		# Placement.free_footprint was never called and destroyed buildings
		# blocked their tiles for the rest of the match.
		if b.stats != null:
			Placement.free_footprint(occupied_tiles, b.stats.footprint, _building_origin(b.global_position, b.stats.footprint))

func _init_match_stats() -> void:
	match_stats.clear()
	for value in GameManager.teams:
		var tid := int(value)
		match_stats[tid] = {
			"units_trained": 0,
			"units_lost": 0,
			"buildings_built": 0,
			"buildings_lost": 0,
			"damage_dealt": 0,
			"resources_harvested": 0,
		}

func record_match_stat(team: int, key: String, amount: int) -> void:
	if amount <= 0:
		return
	if not match_stats.has(team):
		match_stats[team] = {
			"units_trained": 0,
			"units_lost": 0,
			"buildings_built": 0,
			"buildings_lost": 0,
			"damage_dealt": 0,
			"resources_harvested": 0,
		}
	var bucket: Dictionary = match_stats[team]
	bucket[key] = int(bucket.get(key, 0)) + amount

func _format_match_telemetry() -> String:
	var team_ids: Array[int] = []
	for k in match_stats.keys():
		team_ids.append(int(k))
	team_ids.sort()
	var lines: Array[String] = ["Match Telemetry:"]
	for tid in team_ids:
		var st: Dictionary = match_stats[tid]
		var fname := Faction.name_of(GameManager.faction_for_team(tid))
		lines.append(
			"Team %d (%s) — Trained: %d | Lost: %d | Built: %d | Lost Bld: %d | Dmg: %d | Harvested: %d" % [
				tid, fname,
				int(st.get("units_trained", 0)), int(st.get("units_lost", 0)),
				int(st.get("buildings_built", 0)), int(st.get("buildings_lost", 0)),
				int(st.get("damage_dealt", 0)), int(st.get("resources_harvested", 0)),
			]
		)
	return "\n".join(lines)

func _append_chat_line(line: String) -> void:
	if is_instance_valid(chat_log):
		chat_log.text += line + "\n"

func _receive_chat_message(team: int, raw_text: String, scope: String = "all") -> bool:
	var text := NetSecurity.sanitize_chat(raw_text)
	if text.is_empty():
		return false
	var norm_scope := "team" if scope == "team" else "all"
	var entry := {"team": team, "scope": norm_scope, "text": text, "time": elapsed_time}
	chat_messages.append(entry)
	if chat_messages.size() > 64:
		chat_messages.pop_front()
	var can_see := norm_scope == "all" or GameManager.is_spectator or GameManager.is_allied(GameManager.local_team, team)
	if can_see:
		var prefix := "[TEAM T%d]" % team if norm_scope == "team" else "[ALL T%d]" % team
		var line := "%s %s" % [prefix, text]
		_append_chat_line(line)
		if is_instance_valid(status_label):
			status_label.text = line
	return true

func _apply_surrender(team: int, action: String = "propose") -> bool:
	if match_over or not GameManager.teams.has(team):
		return false
	if action == "cancel":
		surrender_votes.erase(team)
		_append_chat_line("[SYSTEM] Team %d cancelled surrender vote." % team)
		return true
	if action != "propose" and action != "accept":
		return false
	surrender_votes[team] = true
	var side_key := _alliance_side_key(team)
	var members := _side_members(side_key)
	var human_members: Array[int] = []
	for m in members:
		if not GameManager.is_ai_team(m):
			human_members.append(m)
	var all_agreed := not human_members.is_empty()
	for m in human_members:
		if not bool(surrender_votes.get(m, false)):
			all_agreed = false
			break
	if not all_agreed:
		_append_chat_line("[SYSTEM] Team %d voted to surrender (%d/%d teammates)." % [team, surrender_votes.size(), human_members.size()])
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
	var detail := "Team %d conceded | Duration %.1fs" % [team, elapsed_time]
	_show_match_end(title, detail)
	if not GameManager.is_spectator:
		AudioManager.play_bark("defeat" if local_surrendered else "victory", GameManager.faction_for_team(GameManager.local_team))
	match_over = true
	GameManager.end_match(winner)
	return true

func start_live_replay(rep: Replay, speed_mult: float = 1.0) -> bool:
	if rep == null or rep.command_count() <= 0:
		return false
	live_replay = rep
	live_replay_active = true
	live_replay_tick = 0.0
	live_replay_index = 0
	live_replay_speed = clampf(speed_mult, 0.25, 8.0)
	resume_game()
	if is_instance_valid(status_label):
		status_label.text = "Live Replay active (%d commands @ %.1fx)" % [rep.command_count(), live_replay_speed]
	return true

func stop_live_replay() -> void:
	live_replay_active = false
	live_replay = null

## Decode the "formation,queue" replay extras written by _record_replay_command.
func _decode_move_replay_extras(encoded: String, d: Dictionary) -> void:
	var parts := encoded.split(",")
	if parts.size() >= 2 and parts[0].is_valid_int() and parts[1].is_valid_int():
		d["formation"] = clampi(int(parts[0]), 0, 3)
		d["queue"] = parts[1] == "1"

func _command_to_dict(c: Command) -> Dictionary:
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
			_decode_move_replay_extras(c.build_type, d)
		Command.Type.ATTACK:
			d["type"] = "attack"
		Command.Type.ATTACK_MOVE:
			d["type"] = "move"
			d["attack_move"] = true
			_decode_move_replay_extras(c.build_type, d)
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

func _step_live_replay(delta: float) -> void:
	if not live_replay_active or live_replay == null:
		return
	live_replay_tick += delta * 60.0 * live_replay_speed
	while live_replay_index < live_replay.command_count():
		var c := Command.from_dict(live_replay.commands[live_replay_index])
		if float(c.tick) > live_replay_tick:
			break
		live_replay_index += 1
		var payload := _command_to_dict(c)
		if not payload.is_empty():
			apply_command(payload, true)
	if live_replay_index >= live_replay.command_count():
		live_replay_active = false
		if is_instance_valid(status_label):
			status_label.text = "Live Replay finished (%d commands)." % live_replay.command_count()

## Anchor unplaced buildings to the team's own HQ. Fixed corner coordinates
## used to drop structures into unrelated terrain, which looked like random
## buildings appearing across the map once matches started with only an HQ.
func _building_anchor(team: int) -> Vector2:
	var hq := _find_team_hq(team)
	if hq != null:
		return hq.global_position
	var count := 0
	var sum := Vector2.ZERO
	for b in get_tree().get_nodes_in_group("buildings"):
		if is_instance_valid(b) and int(b.team) == team:
			sum += b.global_position
			count += 1
	if count > 0:
		return sum / float(count)
	return Vector2(160, 160) if team == 0 else Vector2(1080, 880)

## Deterministic ring search around a base. Every candidate must satisfy the
## same placement rules as a human click, so auto-placed AI structures never
## land on water, mountains or tiles occupied by another building.
func _find_free_build_tile(
	team: int, bid: String, footprint: Vector2i, anchor: Vector2,
	min_ring: int = 3, max_ring: int = -1
) -> Vector2i:
	if map_data == null:
		return Vector2i(-1, -1)
	var base := Vector2i(int(anchor.x / TILE_SIZE), int(anchor.y / TILE_SIZE))
	var start := wrapi(team * 5 + _count_team_buildings(team, bid) * 3, 0, 16)
	var limit := mini(map_data.width, map_data.height)
	if max_ring > 0:
		limit = mini(limit, max_ring + 1)
	for ring in range(maxi(1, min_ring), limit):
		for step in range(16):
			var angle := TAU * float((step + start) % 16) / 16.0
			var tile := base + Vector2i(
				roundi(cos(angle) * float(ring)), roundi(sin(angle) * float(ring))
			)
			if Placement.can_place_building(map_data, bid, footprint, tile, occupied_tiles):
				return tile
	return Vector2i(-1, -1)

## Tile origin (top-left footprint tile) for a building CENTERED at `pos`.
## Every occupancy site (click placement, ghost preview, starting bases,
## quickload, destruction freeing) derives the origin this way so the
## tiles reserved are exactly the tiles later freed — the old code
## occupied from the center tile toward +x/+y at spawn/load sites while
## click-placement reserved from the clicked tile, shifting footprints.
func _building_origin(pos: Vector2, footprint: Vector2i) -> Vector2i:
	var tile := Vector2i(int(pos.x / TILE_SIZE), int(pos.y / TILE_SIZE))
	return tile - Vector2i(footprint.x / 2, footprint.y / 2)

func _build_structure_for_team(team: int, bid: String, world_pos: Vector2 = Vector2.INF) -> bool:
	var bs := GameManager.registry.get_building(bid)
	if bs == null:
		return false
	if bid in ["mech_factory_3", "advanced_shipyard", "aeries_2"] and not team_has_tech(team, "super_heavy"):
		if team == 0 and is_instance_valid(status_label):
			status_label.text = "Research Super-Heavy Chassis before building %s" % bid
		return false
	if not _team_has_builder_for(team, bid):
		return false
	var target_pos := world_pos
	var reserve_origin := Vector2i(-1, -1)
	if target_pos == Vector2.INF:
		var origin := _find_free_build_tile(team, bid, bs.footprint, _building_anchor(team))
		if origin.x < 0 or origin.y < 0:
			return false
		reserve_origin = origin
		target_pos = Vector2(
			float(origin.x) + float(bs.footprint.x) * 0.5,
			float(origin.y) + float(bs.footprint.y) * 0.5
		) * TILE_SIZE
	elif map_data != null:
		if Fortification.is_fortification(bid) and not _team_has_worker_near(team, target_pos):
			if team == 0 and is_instance_valid(status_label):
				status_label.text = "Move a sapper near the site to build %s" % bid
			return false
		var origin := _building_origin(target_pos, bs.footprint)
		if not Placement.can_place_building(map_data, bid, bs.footprint, origin, occupied_tiles):
			if team == 0 and is_instance_valid(status_label):
				status_label.text = "Cannot place %s here (blocked or invalid terrain)" % bid
			return false
		reserve_origin = origin
	var wallet := ResourceManager.get_wallet(team)
	var cost := _wallet_cost(bs.cost_dict())
	if not Economy.spend(wallet, cost):
		return false
	# Reserve tiles only after the cost is paid; a rejected order leaves no
	# invisible occupancy behind for later placement checks.
	if reserve_origin.x >= 0 and reserve_origin.y >= 0:
		Placement.occupy(occupied_tiles, bs.footprint, reserve_origin)
	# Placed buildings construct over build_time seconds (elapsed-driven);
	# bonuses/fort blocks land in on_building_constructed. Tiles are
	# already reserved above so the site stays blocked meanwhile.
	var placed := _spawn_building_by_id(bid, target_pos, team, true)
	if team == GameManager.local_team and is_instance_valid(status_label):
		status_label.text = "Constructing %s (%.1fs)..." % [bs.display_name, float(bs.build_time)]
	return true

func _team_has_research_lab(team: int) -> bool:
	for b in get_tree().get_nodes_in_group("buildings"):
		if is_instance_valid(b) and not b.is_exploding and b.team == team and b.stats and b.stats.id == "research_lab":
			if _is_constructed(b):
				return true
	return false

func team_has_tech(team: int, node_id: String) -> bool:
	var unlocked: Array = team_unlocked_tech.get(team, [])
	return unlocked.has(node_id)

## Numeric combat modifiers granted by researched nodes, applied in unit.gd.
func team_tech_bonus(team: int, key: String) -> float:
	var bonus := 0.0
	if team_has_tech(team, "reactive_armor") and key == "armor_hp":
		bonus += 0.15
	if team_has_tech(team, "railgun_cal") and key == "weapon_damage":
		bonus += 0.15
	if team_has_tech(team, "cloak_caps") and key == "cloak_duration":
		bonus += 0.25
	return bonus

func _research_node(team: int, node_id: String) -> bool:
	var local_feedback := team == GameManager.local_team
	var info: Dictionary = Tech.node_info(node_id)
	if info.is_empty():
		if local_feedback and is_instance_valid(status_label):
			status_label.text = "Unknown research node: %s" % node_id
		return false
	if not _team_has_research_lab(team):
		if local_feedback and is_instance_valid(status_label):
			status_label.text = "Build a Research Lab before researching %s" % String(info.get("name", node_id))
		return false
	var unlocked: Array = team_unlocked_tech.get(team, [])
	if unlocked.has(node_id):
		return false
	if not Tech.can_research(unlocked, info.get("requires", [])):
		if local_feedback and is_instance_valid(status_label):
			status_label.text = "Prerequisites missing for %s" % String(info.get("name", node_id))
		return false
	var cost: Dictionary = info.get("cost", {})
	var wallet := ResourceManager.get_wallet(team)
	if not Tech.research_cost_affordable(wallet, cost):
		if local_feedback and is_instance_valid(status_label):
			status_label.text = "Not enough resources for %s" % String(info.get("name", node_id))
		return false
	Economy.spend(wallet, cost)
	Tech.unlock(unlocked, node_id)
	team_unlocked_tech[team] = unlocked
	if team == 0:
		player_tech_tier = mini(4, player_tech_tier + 1)
	elif team == 1:
		ai_tech_tier = mini(4, ai_tech_tier + 1)
	# Reactive armor also tops up existing units so the bonus is immediate.
	if node_id == "reactive_armor":
		for u in _get_team_units(team):
			if u.stats:
				u.hp = mini(u.effective_max_hp(), u.hp + maxi(1, int(float(u.stats.hp) * 0.15)))
	if local_feedback:
		AudioManager.play_bark("tech_complete", GameManager.faction_for_team(team), String(info.get("name", node_id)))
		if is_instance_valid(status_label):
			status_label.text = "Researched %s!" % String(info.get("name", node_id))
	else:
		AudioManager.play_sfx("tech_up")
	return true

func _player_upgrade_tech() -> void:
	var unlocked: Array = team_unlocked_tech.get(GameManager.local_team, [])
	var avail := Tech.available_nodes(unlocked)
	if avail.is_empty():
		if is_instance_valid(status_label):
			status_label.text = "Research tree complete"
		return
	submit_player_command({"type": "tech", "id": str(avail[0])})

func _team_laser_cooldown(team: int) -> float:
	if laser_cooldowns.has(team):
		return float(laser_cooldowns[team])
	return laser_cooldown if team == maxi(0, GameManager.local_team) else 0.0

func _team_nuke_cooldown(team: int) -> float:
	if nuke_cooldowns.has(team):
		return float(nuke_cooldowns[team])
	return nuke_cooldown if team == maxi(0, GameManager.local_team) else 0.0

func _player_fire_orbital_laser(world_target: Vector2 = Vector2.INF, team: int = -1) -> bool:
	var actor := team if team >= 0 else GameManager.local_team
	if _team_laser_cooldown(actor) > 0.0:
		return false
	var wallet := ResourceManager.get_wallet(actor)
	var uplifted := team_has_tech(actor, "strategic_uplinks")
	var uplink_mult := 0.75 if uplifted else 1.0
	if not Economy.spend(wallet, {
		Economy.Res.GEOTHERMAL: int(round(100.0 * uplink_mult)),
		Economy.Res.OIL: int(round(60.0 * uplink_mult)),
	}):
		return false
	var mods := Faction.modifiers(GameManager.faction_for_team(actor))
	var cd := 25.0 * float(mods.get("orbital_cooldown", 1.0)) * uplink_mult
	laser_cooldowns[actor] = cd
	if actor == maxi(0, GameManager.local_team):
		laser_cooldown = cd
	var target_pos := world_target
	if target_pos == Vector2.INF:
		target_pos = Vector2(1060, 860)
		var enemy := _find_priority_target_for_team(actor)
		if enemy != null:
			target_pos = enemy.global_position
	var dmg := Strategic.orbital_laser_damage(180.0, float(wallet.get(Economy.Res.GEOTHERMAL, 0)))
	if uplifted:
		dmg *= 1.2
	_apply_aoe_damage(target_pos, 95.0, dmg, actor)
	active_vfx.append({"type": "laser", "pos": target_pos, "radius": 95.0, "color": Color(0.2, 0.95, 1.0, 0.75), "timer": 1.2, "duration": 1.2})
	AudioManager.play_bark("orbital_laser", GameManager.faction_for_team(actor))
	return true

func _player_fire_nuke(world_target: Vector2 = Vector2.INF, team: int = -1) -> bool:
	var actor := team if team >= 0 else GameManager.local_team
	if _team_nuke_cooldown(actor) > 0.0:
		return false
	var wallet := ResourceManager.get_wallet(actor)
	var uplink_mult := 0.75 if team_has_tech(actor, "strategic_uplinks") else 1.0
	if not Economy.spend(wallet, {
		Economy.Res.GEOTHERMAL: int(round(200.0 * uplink_mult)),
		Economy.Res.IRON: int(round(300.0 * uplink_mult)),
		Economy.Res.OIL: int(round(180.0 * uplink_mult)),
	}):
		return false
	var cd := 45.0 * uplink_mult
	nuke_cooldowns[actor] = cd
	if actor == maxi(0, GameManager.local_team):
		nuke_cooldown = cd
	var target_pos := world_target
	if target_pos == Vector2.INF:
		target_pos = Vector2(1100, 900)
		var enemy_hq := _find_team_hq(1 if actor == 0 else 0)
		if enemy_hq != null:
			target_pos = enemy_hq.global_position
	var warn_dur := Strategic.NUKE_WARNING_SECONDS
	pending_nukes.append({
		"team": actor,
		"pos": target_pos,
		"timer": warn_dur,
		"duration": warn_dur,
		"radius": 180.0,
	})
	AudioManager.play_bark("nuke_warning", GameManager.faction_for_team(actor))
	if is_instance_valid(status_label):
		status_label.text = "WARNING: Nuclear launch detected — impact in %.1fs! Scatter forces!" % warn_dur
	queue_redraw()
	return true

func _step_pending_nukes(delta: float) -> void:
	for i in range(pending_nukes.size() - 1, -1, -1):
		var nk: Dictionary = pending_nukes[i]
		var rem := float(nk["timer"]) - delta
		nk["timer"] = rem
		if rem <= 0.0:
			pending_nukes.remove_at(i)
			_detonate_nuke(nk)

func _detonate_nuke(nk: Dictionary) -> void:
	var actor := int(nk.get("team", 0))
	var target_pos: Vector2 = nk.get("pos", Vector2.ZERO)
	var blast_radius := float(nk.get("radius", 180.0))
	_apply_aoe_damage(target_pos, blast_radius, 650.0, actor)
	if Strategic.creates_fallout("nuke") and map_data != null:
		var rad := Strategic.nuke_fallout_radius(4, 1.0)
		var cx := clampi(int(target_pos.x / 16.0), 0, map_data.width - 1)
		var cy := clampi(int(target_pos.y / 16.0), 0, map_data.height - 1)
		for dy in range(-rad, rad + 1):
			for dx in range(-rad, rad + 1):
				map_data.set_terrain(cx + dx, cy + dy, MapData.Terrain.WASTELAND)
		_update_terrain_image()
	active_vfx.append({"type": "nuke", "pos": target_pos, "radius": blast_radius, "color": Color(1.0, 0.45, 0.1, 0.8), "timer": 2.0, "duration": 2.0})
	spawn_explosion_vfx(target_pos, blast_radius * 0.45)
	AudioManager.play_sfx("unit_explode")

func _apply_aoe_damage(center: Vector2, radius: float, dmg: float, attacker_team: int) -> void:
	for u in get_tree().get_nodes_in_group("units"):
		if is_instance_valid(u) and not u.is_exploding and not GameManager.is_allied(attacker_team, int(u.team)) and u.global_position.distance_to(center) <= radius:
			u.take_damage(dmg)
	for b in get_tree().get_nodes_in_group("buildings"):
		if is_instance_valid(b) and not b.is_exploding and not GameManager.is_allied(attacker_team, int(b.team)) and b.global_position.distance_to(center) <= radius:
			b.take_damage(dmg)
	for cr in wildlife_herd:
		if bool(cr.get("alive", true)) and Vector2(cr["pos"]).distance_to(center) <= radius:
			WildlifeRef.apply_damage(cr, dmg, center)

func _find_team_hq(team: int) -> Node2D:
	for b in get_tree().get_nodes_in_group("buildings"):
		if is_instance_valid(b) and not b.is_exploding and b.team == team and b.stats and b.stats.is_hq:
			return b
	return null

func _find_priority_target_for_team(attacker_team: int) -> Node2D:
	var candidates: Array = []
	var node_map: Dictionary = {}
	for b in get_tree().get_nodes_in_group("buildings"):
		if is_instance_valid(b) and not b.is_exploding and not GameManager.is_allied(attacker_team, int(b.team)):
			var id := b.get_instance_id()
			node_map[id] = b
			candidates.append({"id": id, "strength": float(b.hp)})
	for u in get_tree().get_nodes_in_group("units"):
		if is_instance_valid(u) and not u.is_exploding and not GameManager.is_allied(attacker_team, int(u.team)):
			var id := u.get_instance_id()
			node_map[id] = u
			candidates.append({"id": id, "strength": float(u.hp)})
	var picked_id := AI.choose_weakest_target(candidates)
	return node_map.get(picked_id, null)

var _ai_turn_serial: int = 0
var _team_fog_serial: Dictionary = {}

func _init_team_fogs() -> void:
	team_fogs.clear()
	_team_fog_serial.clear()
	if map_data == null:
		return
	for value in GameManager.teams:
		var team := int(value)
		team_fogs[team] = FogOfWar.new(map_data.width, map_data.height, map_data)

## Each AI side gets its own knowledge fog. Spectator mode disables the human
## fog overlay, but AIs must still discover enemies through their own scouts.
## Team fog refreshed at most once per AI turn serial; all visibility
## queries inside one turn share the same grid (positions are frozen
## for decision-making within a turn anyway).
func _refresh_team_fog_cached(team: int) -> FogOfWar:
	if int(_team_fog_serial.get(team, -999999)) == _ai_turn_serial and team_fogs.get(team, null) != null:
		return team_fogs[team]
	var tf := _refresh_team_fog(team)
	_team_fog_serial[team] = _ai_turn_serial
	return tf

func _refresh_team_fog(team: int) -> FogOfWar:
	var tf: FogOfWar = team_fogs.get(team, null)
	if tf == null and map_data != null:
		tf = FogOfWar.new(map_data.width, map_data.height, map_data)
		team_fogs[team] = tf
	if tf == null:
		return null
	tf.reset_visibility()
	for u in units_container.get_children():
		if not is_instance_valid(u) or u.is_exploding or not GameManager.is_allied(team, int(u.team)):
			continue
		var sight_tiles := 8
		if u.has_method("effective_sight"):
			sight_tiles = maxi(1, int(float(u.effective_sight()) / TILE_SIZE))
		elif u.stats:
			sight_tiles = maxi(1, int(u.stats.sight / TILE_SIZE))
		tf.mark_visible(
			int(u.global_position.x / TILE_SIZE), int(u.global_position.y / TILE_SIZE), sight_tiles
		)
	for b in get_tree().get_nodes_in_group("buildings"):
		if not is_instance_valid(b) or b.is_exploding or not GameManager.is_allied(team, int(b.team)):
			continue
		var range_px := _building_vision_px(b, team)
		if range_px <= 0.0:
			continue
		tf.mark_visible(
			int(b.global_position.x / TILE_SIZE), int(b.global_position.y / TILE_SIZE),
			maxi(1, ceili(range_px / TILE_SIZE)),
		)
	for buoy in sonar_buoys:
		if not SonarBuoy.is_active(buoy, elapsed_time):
			continue
		if not GameManager.is_allied(team, int(buoy.get("owner_team", -1))):
			continue
		var bpos: Vector2 = buoy.get("pos", Vector2.ZERO)
		tf.mark_visible(
			int(bpos.x / TILE_SIZE), int(bpos.y / TILE_SIZE),
			maxi(1, ceili(float(buoy.get("radius_px", SonarBuoy.RADIUS_PX)) / TILE_SIZE)),
		)
	return tf

## Structures normally see a short perimeter. Radar buildings (radar and
## sapper missile towers) sweep a limited range that collapses when unpowered.
func _building_vision_px(b: Node2D, team: int) -> float:
	if not is_instance_valid(b) or b.stats == null:
		return 80.0
	if not _is_constructed(b):
		return 0.0
	if b.stats.radar_range <= 0.0:
		return 80.0
	return b.stats.radar_range * clampf(get_team_power_efficiency(team), 0.0, 1.0)

## Best powered radar sweep covering an observer. Units use this to acquire
## cloaked contacts in the same limited area the radar reveals on the map.
func radar_support_range(observer_team: int, observer_pos: Vector2) -> float:
	var best := 0.0
	for b in get_tree().get_nodes_in_group("buildings"):
		if not is_instance_valid(b) or b.is_exploding or not GameManager.is_allied(observer_team, int(b.team)):
			continue
		if b.stats == null or b.stats.radar_range <= 0.0:
			continue
		var sweep_range := _building_vision_px(b, observer_team)
		if sweep_range > 0.0 and b.global_position.distance_to(observer_pos) <= sweep_range:
			best = maxf(best, sweep_range)
	return best

## `team_units` optionally pre-fetches the observer team's unit list so
## cloaked/submerged candidate checks don't rescan it per candidate.
func _node_visible_to_team(team: int, node: Node2D, tf: FogOfWar, team_units: Array = []) -> bool:
	var allies: Array = team_units if not team_units.is_empty() else _get_team_units(team)
	var node_team := int(node.get("team"))
	if node_team == team or GameManager.is_allied(team, node_team):
		return true
	var pos: Vector2 = node.global_position
	if tf != null:
		if not tf.is_visible(int(pos.x / TILE_SIZE), int(pos.y / TILE_SIZE)):
			return false
	if not node.is_in_group("units"):
		return true
	if node.stats and node.stats.armor_class == Damage.ArmorClass.SUBMERGED:
		if sonar_reveals(team, pos):
			return true
		for ally in allies:
			if ally.stats == null:
				continue
			var has_sonar := Vision.is_sonar_unit(ally.stats.id)
			var ally_sight: float = float(ally.effective_sight()) if ally.has_method("effective_sight") else float(ally.stats.sight)
			if Vision.sub_detected(ally_sight, ally.global_position.distance_to(pos), has_sonar):
				return true
		return false
	if node.has_method("is_cloaked") and node.is_cloaked():
		for ally in allies:
			if ally.stats == null:
				continue
			var has_radar: bool = Vision.is_sonar_unit(ally.stats.id) or Vision.is_radar_unit(ally.stats.id)
			var ally_sight: float = float(ally.effective_sight()) if ally.has_method("effective_sight") else float(ally.stats.sight)
			if Vision.stealth_detected(ally_sight, ally.global_position.distance_to(pos), true, has_radar):
				return true
		for b in get_tree().get_nodes_in_group("buildings"):
			if not is_instance_valid(b) or b.is_exploding or not GameManager.is_allied(team, int(b.team)):
				continue
			if b.stats == null or b.stats.radar_range <= 0.0:
				continue
			var radar_px := _building_vision_px(b, team)
			if radar_px > 0.0 and Vision.stealth_detected(radar_px, b.global_position.distance_to(pos), true, true):
				return true
		return false
	return true

## Enemy units this side can actually observe. AI defense and counter-
## production must not use spectator knowledge or hidden enemy movements.
func _visible_enemy_units(team: int) -> Array:
	var knowledge_fog: FogOfWar = fog
	if GameManager.is_ai_team(team):
		knowledge_fog = _refresh_team_fog_cached(team)
	var team_units := _get_team_units(team)
	var out: Array = []
	for u in _enemy_units(team):
		if _node_visible_to_team(team, u, knowledge_fog, team_units):
			out.append(u)
	return out

## Nearest enemy the team can currently see. Fog of war must not reveal
## unit/node positions to the AI, and distant weak targets must not override
## nearby contacts.
func _find_nearest_visible_enemy(team: int, from_pos: Vector2, max_dist: float) -> Node2D:
	var best: Node2D = null
	var best_dist := max_dist
	var knowledge_fog: FogOfWar = fog
	if GameManager.is_ai_team(team):
		knowledge_fog = _refresh_team_fog_cached(team)
	var team_units := _get_team_units(team)
	var groups := ["units", "buildings"]
	for group_name in groups:
		for node in get_tree().get_nodes_in_group(group_name):
			if not is_instance_valid(node) or node.is_exploding:
				continue
			if int(node.get("team")) == team or GameManager.is_allied(team, int(node.get("team"))):
				continue
			if not _node_visible_to_team(team, node, knowledge_fog, team_units):
				continue
			var d := from_pos.distance_to(node.global_position)
			if d < best_dist:
				best_dist = d
				best = node
	return best

func _unit_at(pos: Vector2):
	for u in units_container.get_children():
		if is_instance_valid(u) and not u.is_exploding and u.global_position.distance_to(pos) < 18:
			return u
	return null

func _building_at(pos: Vector2) -> Node2D:
	# Footprint-aware: a click anywhere inside the building rect counts, not
	# just within 28px of its center (large tier-3 hulls are 48px+ wide).
	var best: Node2D = null
	var best_dist := INF
	for b in get_tree().get_nodes_in_group("buildings"):
		if not is_instance_valid(b) or ("is_exploding" in b and b.is_exploding):
			continue
		var dist: float = b.global_position.distance_to(pos)
		var half := Vector2(14.0, 14.0)
		if "stats" in b and b.stats != null:
			half = Vector2(float(b.stats.footprint.x) * TILE_SIZE, float(b.stats.footprint.y) * TILE_SIZE) * 0.5
		var inside := absf(pos.x - b.global_position.x) <= half.x and absf(pos.y - b.global_position.y) <= half.y
		if (inside or dist < 28.0) and dist < best_dist:
			best_dist = dist
			best = b
	return best

func get_team_power_summary(team: int) -> Dictionary:
	var bids: Array = []
	for b in get_tree().get_nodes_in_group("buildings"):
		if is_instance_valid(b) and not ("is_exploding" in b and b.is_exploding) and b.team == team and b.stats and _is_constructed(b):
			bids.append(b.stats.id)
	return Power.team_power_summary(bids)

func get_team_power_efficiency(team: int) -> float:
	return float(get_team_power_summary(team).get("efficiency", 1.0))

func _spawn_resource_deposits() -> void:
	resource_deposits.clear()
	if map_data == null:
		return
	# Authored editor deposits take precedence; random deposits are only for
	# generated maps and must sit on passable tiles.
	if not map_data.deposits.is_empty():
		for d in map_data.deposits:
			var dep := ResourceDeposit.new()
			dep.type = clampi(int(d.get("type", 0)), 0, 3)
			dep.amount = maxi(1, int(d.get("amount", 1500)))
			dep.harvest_rate = maxf(0.1, float(d.get("rate", 10.0)))
			resource_deposits.append({
				"pos": _tile_world(Vector2i(int(d.get("x", 0)), int(d.get("y", 0)))),
				"deposit": dep,
			})
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = GameManager.match_seed ^ 0x10B4
	var min_x := mini(6, maxi(1, map_data.width - 2))
	var max_x := maxi(min_x, map_data.width - 7)
	var min_y := mini(6, maxi(1, map_data.height - 2))
	var max_y := maxi(min_y, map_data.height - 7)
	for i in range(16):
		var tx := rng.randi_range(min_x, max_x)
		var ty := rng.randi_range(min_y, max_y)
		if not MapData.is_passable(map_data.get_terrain(tx, ty), 1):
			var alt := _nearest_vehicle_tile(Vector2i(tx, ty))
			tx = alt.x
			ty = alt.y
		var dep := ResourceDeposit.new()
		dep.type = i % 4
		dep.amount = 1500
		dep.harvest_rate = 10.0
		resource_deposits.append({"pos": _tile_world(Vector2i(tx, ty)), "deposit": dep})

func _install_saved_map(raw: Variant) -> void:
	if not (raw is Dictionary) or map_data == null:
		return
	var saved := MapSerializer.from_dict(raw as Dictionary)
	if saved == null or saved.width <= 0 or saved.height <= 0:
		return
	map_data = saved
	GameManager.current_map = saved
	_update_terrain_image()
	_apply_camera_bounds()
	if fog != null:
		fog = FogOfWar.new(map_data.width, map_data.height, map_data)
		fog_image = Image.create(map_data.width, map_data.height, false, Image.FORMAT_RGBA8)
		fog_texture = ImageTexture.create_from_image(fog_image)
		if fog_sprite != null:
			fog_sprite.texture = fog_texture
	team_fogs.clear()

## Extractors pull a finite bonus from nearby deposits; depleted nodes stop
## paying out and disappear from the map (Step 2).
func _harvest_deposits(delta: float) -> void:
	for rd in resource_deposits:
		var dep: ResourceDeposit = rd["deposit"]
		if dep == null or dep.is_depleted():
			continue
		var collector_team := -1
		var pos: Vector2 = rd["pos"]
		for b in get_tree().get_nodes_in_group("buildings"):
			if not is_instance_valid(b) or b.is_exploding or b.stats == null or b.stats.id != "extractor" or not _is_constructed(b):
				continue
			if b.global_position.distance_to(pos) <= 112.0:
				collector_team = int(b.team)
				break
		if collector_team < 0:
			continue
		var amount := dep.harvest(delta)
		if amount <= 0:
			continue
		if not ResourceManager.wallets.has(collector_team):
			ResourceManager.init_player(collector_team)
		ResourceManager.wallets[collector_team][dep.type] = int(ResourceManager.wallets[collector_team].get(dep.type, 0)) + amount
		record_match_stat(collector_team, "resources_harvested", amount)
		if dep.is_depleted():
			# The deposit is gone: every extractor ranked on it loses its
			# flat rate bonus immediately instead of paying out forever.
			for b in get_tree().get_nodes_in_group("buildings"):
				if is_instance_valid(b) and b.stats != null and b.stats.id == "extractor" and b.global_position.distance_to(pos) <= 112.0:
					_apply_building_bonus(b, false)
			if is_instance_valid(status_label) and GameManager.is_allied(GameManager.local_team, collector_team):
				status_label.text = "%s deposit depleted near your extractor" % ["Oil", "Iron", "Geo", "Food"][clampi(dep.type, 0, 3)]

func quicksave_match(path: String = "user://saves/quicksave.bws") -> Error:
	DirAccess.make_dir_recursive_absolute("user://saves")
	var gs := GameState.new()
	gs.tick = int(elapsed_time * 20.0)
	for pid in _economy_team_ids():
		gs.resources[str(pid)] = ResourceManager.get_wallet(pid).duplicate()
	for u in units_container.get_children():
		if is_instance_valid(u) and not u.is_exploding and u.stats:
			var rec := {
				"id": u.stats.id, "team": u.team, "x": u.global_position.x,
				"y": u.global_position.y, "hp": u.hp, "faction": u.faction,
				"net_id": u.net_id,
			}
			# Optional order/stance fidelity (absent in legacy saves):
			# current destination, patrol loop, guard anchor, hold stance,
			# shift-queued orders, EMP and cloak timers.
			if u.has_target:
				var goal: Vector2 = u.hex_path[u.hex_path.size() - 1] if u.hex_path.size() > 0 else u.target_pos
				rec["has_move"] = true
				rec["move_x"] = goal.x
				rec["move_y"] = goal.y
				rec["attack_move"] = bool(u.attack_move)
			if bool(u.hold_position):
				rec["hold"] = true
			if bool(u.patrol_active) and u.patrol_points.size() >= 2:
				var pts: Array = []
				for p in u.patrol_points:
					pts.append([p.x, p.y])
				rec["patrol"] = pts
				rec["patrol_index"] = int(u.patrol_index)
			if bool(u.guard_active):
				rec["guard_active"] = true
				rec["guard_x"] = u.guard_anchor.x
				rec["guard_y"] = u.guard_anchor.y
			if not u.order_queue.is_empty():
				var queued: Array = []
				for q in u.order_queue:
					var qp: Vector2 = q.get("pos", u.global_position)
					queued.append([qp.x, qp.y, bool(q.get("attack_move", true))])
				rec["queue"] = queued
			if float(u.emp_timer) > 0.0:
				rec["emp"] = float(u.emp_timer)
			if u.stats.stealth:
				rec["cloak"] = float(u.cloak_timer)
			gs.units.append(rec)
	for b in get_tree().get_nodes_in_group("buildings"):
		if is_instance_valid(b) and not b.is_exploding and b.stats:
			var brec := {
				"id": b.stats.id, "team": b.team, "x": b.global_position.x,
				"y": b.global_position.y, "hp": b.hp,
				"queue": b.production_queue.duplicate(true),
				"rally_x": b.rally_point.x, "rally_y": b.rally_point.y,
				"has_rally": b.has_rally,
			}
			if bool(b.get("constructing")):
				brec["constructing"] = true
				brec["construction_elapsed"] = clampf(elapsed_time - float(b.get("construction_start")), 0.0, float(b.get("construction_total")))
			gs.buildings.append(brec)
	var rates: Dictionary = {}
	var base_rates: Dictionary = {}
	var power_efficiency: Dictionary = {}
	var caps: Dictionary = {}
	var tech: Dictionary = {}
	for pid in _economy_team_ids():
		rates[str(pid)] = ResourceManager.rates.get(pid, Economy.empty_wallet()).duplicate()
		base_rates[str(pid)] = ResourceManager.base_rates.get(pid, Economy.empty_wallet()).duplicate()
		power_efficiency[str(pid)] = clampf(float(ResourceManager.power_efficiency.get(pid, 1.0)), 0.0, 1.0)
		caps[str(pid)] = int(ResourceManager.caps.get(pid, 20))
		tech[str(pid)] = team_unlocked_tech.get(pid, []).duplicate()
	var deposits: Array = []
	for i in range(resource_deposits.size()):
		deposits.append(int((resource_deposits[i]["deposit"] as ResourceDeposit).amount))
	var saved_buoys: Array = []
	for buoy in sonar_buoys:
		var bpos: Vector2 = buoy.get("pos", Vector2.ZERO)
		saved_buoys.append({
			"owner_team": int(buoy.get("owner_team", 0)),
			"owner_id": int(buoy.get("owner_id", 0)),
			"x": bpos.x, "y": bpos.y,
			"deployed_at": float(buoy.get("deployed_at", elapsed_time)),
			"expires_at": float(buoy.get("expires_at", elapsed_time)),
		})
	var sg := SaveGame.new()
	sg.game_state = gs.snapshot()
	sg.settings = {
		"elapsed_time": elapsed_time,
		"match_duration": match_duration,
		"player_tech_tier": player_tech_tier,
		"ai_tech_tier": ai_tech_tier,
		"tech": tech,
		"rates": rates,
		"base_rates": base_rates,
		"power_efficiency": power_efficiency,
		"caps": caps,
		"map_type": GameManager.map_type,
		"match_seed": GameManager.match_seed,
		"teams": GameManager.teams.duplicate(),
		"alliances": GameManager.alliances.duplicate(true),
		"alliance_proposals": GameManager.alliance_proposals.duplicate(true),
		"match_mode": GameManager.match_mode,
		"ai_enabled": GameManager.ai_enabled,
		"ai_teams": GameManager.ai_teams.duplicate(),
		"team_factions": GameManager.team_factions.duplicate(),
		"team_difficulties": GameManager.team_difficulties.duplicate(),
		"is_spectator": GameManager.is_spectator,
		"local_team": GameManager.local_team,
		"map": MapSerializer.to_dict(map_data) if map_data != null else {},
		"deposits": deposits,
		"sonar_buoys": saved_buoys,
		"fog_local": _fog_explored_indices(fog),
		"team_fogs": _team_fog_indices(),
	}
	var werr := SaveGame.atomic_write(path, JSON.stringify(sg.to_dict()))
	if werr != OK:
		return werr
	if is_instance_valid(status_label):
		status_label.text = "Match saved (%d units, %d buildings)" % [gs.units.size(), gs.buildings.size()]
	return OK

## Explored-tile indices for a fog grid (JSON-friendly; only explored
## tiles are stored, so typical saves stay small). Legacy saves without
## these fields simply start unexplored, as before.
func _fog_explored_indices(fog_grid) -> Array:
	var out: Array = []
	if fog_grid == null:
		return out
	for i in range(fog_grid.explored.size()):
		if int(fog_grid.explored[i]) == 1:
			out.append(i)
	return out

func _team_fog_indices() -> Dictionary:
	var out: Dictionary = {}
	for team_key in team_fogs.keys():
		out[str(int(team_key))] = _fog_explored_indices(team_fogs[team_key])
	return out

func _restore_fog_explored(fog_grid, raw: Variant) -> void:
	if fog_grid == null or not (raw is Array):
		return
	for v in raw as Array:
		var idx := int(v)
		if idx >= 0 and idx < fog_grid.explored.size():
			fog_grid.explored[idx] = 1

## Restore a loaded unit's orders/stance from its optional save fields.
## Malformed optional data is ignored field-by-field, never fatal.
func _restore_unit_orders(u: Node2D, rec: Dictionary) -> void:
	if u == null or not is_instance_valid(u):
		return
	u.emp_timer = clampf(float(rec.get("emp", 0.0)), 0.0, 60.0)
	if u.stats != null and bool(u.stats.stealth) and rec.has("cloak"):
		u.cloak_timer = clampf(float(rec.get("cloak", u.cloak_timer)), 0.0, u.effective_cloak_duration())
	var patrol_raw = rec.get("patrol", [])
	var restored_patrol := false
	if patrol_raw is Array and (patrol_raw as Array).size() >= 2:
		var pts: Array[Vector2] = []
		var valid := true
		for p in patrol_raw as Array:
			if p is Array and (p as Array).size() >= 2:
				pts.append(Vector2(float((p as Array)[0]), float((p as Array)[1])))
			else:
				valid = false
				break
		if valid and pts.size() >= 2:
			u.patrol_points = pts
			u.patrol_active = true
			u.patrol_index = clampi(int(rec.get("patrol_index", 1)), 0, pts.size() - 1)
			u.move_to(pts[u.patrol_index], true, false)
			restored_patrol = true
	if not restored_patrol:
		if bool(rec.get("guard_active", false)) and rec.has("guard_x") and rec.has("guard_y"):
			u.guard_at(Vector2(float(rec.get("guard_x", 0.0)), float(rec.get("guard_y", 0.0))))
		elif bool(rec.get("has_move", false)):
			u.move_to(
				Vector2(float(rec.get("move_x", u.global_position.x)), float(rec.get("move_y", u.global_position.y))),
				bool(rec.get("attack_move", false)),
			)
	if bool(rec.get("hold", false)):
		u.hold_position = true
	var queue_raw = rec.get("queue", [])
	if queue_raw is Array:
		for q in queue_raw as Array:
			if q is Array and (q as Array).size() >= 2:
				u.order_queue.append({
					"pos": Vector2(float((q as Array)[0]), float((q as Array)[1])),
					"attack_move": bool((q as Array)[2]) if (q as Array).size() >= 3 else true,
				})

func _normalized_wallet(raw: Variant) -> Dictionary:
	var out := Economy.empty_wallet()
	if not (raw is Dictionary):
		return out
	for k in (raw as Dictionary).keys():
		out[int(k)] = int((raw as Dictionary)[k])
	return out

func _reset_match_transients() -> void:
	match_over = false
	pending_build_id = ""
	pending_target_action = ""
	drag_selecting = false
	laser_cooldown = 0.0
	nuke_cooldown = 0.0
	laser_cooldowns.clear()
	nuke_cooldowns.clear()
	_hash_by_tick.clear()
	_pending_scheduled.clear()
	tick_offset = 0.0
	tutorial_flags.clear()
	economy_timer = 0.0
	ai_timer = 0.0
	ai_tactical_state = "rally"
	ai_retreat_until.clear()
	ai_next_build_time = 0.0
	ai_next_train_time = 0.0
	ai_order_until.clear()
	ai_states.clear()
	ai_command_seq = 0
	sonar_buoys.clear()
	sonar_cooldowns.clear()
	control_groups.clear()
	active_vfx.clear()
	active_tracers.clear()
	tactical_pings.clear()
	scorch_marks.clear()
	pending_nukes.clear()
	surrender_votes.clear()
	stop_live_replay()
	_init_particle_pool()
	_init_match_stats()
	replay_log = Replay.new()
	if is_instance_valid(victory_panel):
		victory_panel.hide()
	if is_instance_valid(pause_panel):
		pause_panel.hide()
	if is_instance_valid(research_dialog):
		research_dialog.hide()
	if is_instance_valid(diplomacy_dialog):
		diplomacy_dialog.hide()
	get_tree().paused = false

func quickload_match(path: String = "user://saves/quicksave.bws") -> bool:
	if not FileAccess.file_exists(path):
		if is_instance_valid(status_label):
			status_label.text = "No save file found at %s" % path
		return false
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		if is_instance_valid(status_label):
			status_label.text = "Cannot open save: %s" % error_string(FileAccess.get_open_error())
		return false
	var text := f.get_as_text()
	f.close()
	var parsed = JSON.parse_string(text)
	if not (parsed is Dictionary):
		if is_instance_valid(status_label):
			status_label.text = "Save file is corrupt (invalid JSON)"
		return false
	var sg := SaveGame.from_dict(parsed as Dictionary)
	if sg.version != 1:
		if is_instance_valid(status_label):
			status_label.text = "Unsupported save version %d" % sg.version
		return false
	if not (sg.game_state is Dictionary) or not (sg.settings is Dictionary):
		if is_instance_valid(status_label):
			status_label.text = "Save file is corrupt (missing game state)"
		return false
	var snap := sg.game_state as Dictionary
	var settings := sg.settings as Dictionary
	if not (snap.get("units", []) is Array) or not (snap.get("buildings", []) is Array) or not (snap.get("resources", {}) is Dictionary):
		if is_instance_valid(status_label):
			status_label.text = "Save file is corrupt (invalid entity snapshot)"
		return false
	for section in ["rates", "base_rates", "power_efficiency", "caps", "tech", "deposits", "team_factions", "team_difficulties"]:
		if settings.has(section) and not (settings[section] is Array or settings[section] is Dictionary):
			if is_instance_valid(status_label):
				status_label.text = "Save file is corrupt (invalid %s)" % String(section)
			return false
	if settings.has("teams") and not (settings["teams"] is Array):
		if is_instance_valid(status_label):
			status_label.text = "Save file is corrupt (invalid teams)"
		return false
	if settings.has("ai_teams") and not (settings["ai_teams"] is Array):
		if is_instance_valid(status_label):
			status_label.text = "Save file is corrupt (invalid ai_teams)"
		return false
	for section in ["alliances", "alliance_proposals"]:
		if settings.has(section) and not (settings[section] is Dictionary):
			if is_instance_valid(status_label):
				status_label.text = "Save file is corrupt (invalid %s)" % String(section)
			return false
	var map_check := MapSerializer.validate_detailed(settings.get("map", {}))
	if not bool(map_check.get("ok", false)):
		if is_instance_valid(status_label):
			status_label.text = "Save map is invalid: %s" % String(map_check.get("reason", "unknown error"))
		return false
	var gs := GameState.from_snapshot(snap)

	# Clear transient match state before replaying the snapshot; loading after
	# a victory must not leave the end panel or stale orders active.
	_reset_match_transients()
	_install_saved_map(settings.get("map", {}))
	resource_deposits.clear()
	_spawn_resource_deposits()

	# Clear the live match before replaying the snapshot.
	for u in units_container.get_children():
		u.queue_free()
	for b in get_tree().get_nodes_in_group("buildings"):
		GameManager.unregister_fort_block(b)
		b.queue_free()
	occupied_tiles.clear()
	GameManager.fort_blocks.clear()
	building_bonuses.clear()
	selected_units.clear()
	selected_building = null

	for key in gs.resources.keys():
		var pid := int(key)
		ResourceManager.wallets[pid] = _normalized_wallet(gs.resources[key])
	var restored_rates: Dictionary = settings.get("rates", {})
	var restored_base: Dictionary = settings.get("base_rates", restored_rates)
	var restored_eff: Dictionary = settings.get("power_efficiency", {})
	for key in restored_base.keys():
		var pid2 := int(key)
		if not ResourceManager.wallets.has(pid2):
			ResourceManager.init_player(pid2)
		ResourceManager.base_rates[pid2] = _normalized_wallet(restored_base[key])
		ResourceManager.power_efficiency[pid2] = clampf(float(restored_eff.get(key, 1.0)), 0.0, 1.0)
		ResourceManager.refresh_rates(pid2)
	for key in settings.get("caps", {}).keys():
		ResourceManager.caps[int(key)] = int(settings["caps"][key])

	var saved_teams: Array = []
	for value in settings.get("teams", GameManager.teams):
		var saved_team := Alliance.team_id(value)
		if saved_team >= 0:
			saved_teams.append(saved_team)
	GameManager.set_diplomacy_state(
		settings.get("alliances", {}),
		settings.get("alliance_proposals", {}),
		saved_teams if not saved_teams.is_empty() else GameManager.teams,
	)
	GameManager.match_mode = clampi(int(settings.get("match_mode", GameManager.match_mode)), 0, 3)
	GameManager.is_spectator = bool(settings.get("is_spectator", false))
	GameManager.local_team = clampi(int(settings.get("local_team", GameManager.local_team)), -1, 7)
	GameManager.ai_enabled = bool(settings.get("ai_enabled", false))
	GameManager.ai_teams = []
	for value in settings.get("ai_teams", []):
		var ai_team := Alliance.team_id(value)
		if ai_team >= 0 and not GameManager.ai_teams.has(ai_team):
			GameManager.ai_teams.append(ai_team)
	GameManager.team_factions = {}
	for key in (settings.get("team_factions", {}) as Dictionary).keys():
		var fac_team := Alliance.team_id(key)
		if fac_team >= 0:
			var max_fac := 7 if (GameManager.ai_enabled and GameManager.ai_teams.has(fac_team)) else 3
			GameManager.team_factions[fac_team] = clampi(int((settings["team_factions"] as Dictionary)[key]), 0, max_fac)
	GameManager.team_difficulties = {}
	for key in (settings.get("team_difficulties", {}) as Dictionary).keys():
		var diff_team := Alliance.team_id(key)
		if diff_team >= 0:
			GameManager.team_difficulties[diff_team] = clampi(int((settings["team_difficulties"] as Dictionary)[key]), 0, 2)
	if not GameManager.team_factions.is_empty():
		GameManager.player_faction = GameManager.team_factions.get(0, GameManager.player_faction)
		GameManager.ai_faction = GameManager.team_factions.get(1, GameManager.ai_faction)
	ai_states.clear()

	team_unlocked_tech.clear()
	for value in GameManager.teams:
		team_unlocked_tech[int(value)] = []
	for key in sg.settings.get("tech", {}).keys():
		var list: Array = []
		for node_id in sg.settings["tech"][key]:
			list.append(str(node_id))
		team_unlocked_tech[int(key)] = list

	var max_restored_net_id := 0
	for rec in gs.units:
		var uid := str(rec.get("id", ""))
		if not GameManager.registry.has_unit(uid):
			continue
		var u := _spawn_unit_by_id(uid, Vector2(float(rec.get("x", 0)), float(rec.get("y", 0))), int(rec.get("team", 0)))
		var max_u_fac := 7 if GameManager.is_ai_team(int(u.team)) else 3
		u.faction = clampi(int(rec.get("faction", u.faction)), 0, max_u_fac)
		u.hp = clampi(int(rec.get("hp", u.hp)), 1, u.effective_max_hp())
		u.net_id = int(rec.get("net_id", 0))
		max_restored_net_id = maxi(max_restored_net_id, int(u.net_id))
		_restore_unit_orders(u, rec)
	# Future spawns must never reuse a restored (possibly sparse) net_id.
	GameManager.advance_net_id_counter(max_restored_net_id)
	for rec in gs.buildings:
		var bid := str(rec.get("id", ""))
		if not GameManager.registry.has_building(bid):
			continue
		var pos := Vector2(float(rec.get("x", 0)), float(rec.get("y", 0)))
		var b := _spawn_building_by_id(bid, pos, int(rec.get("team", 0)))
		b.hp = clampi(int(rec.get("hp", b.hp)), 1, b.stats.hp)
		b.production_queue = (rec.get("queue", []) as Array).duplicate(true)
		if bool(rec.get("constructing", false)):
			b.constructing = true
			b.construction_total = float(b.stats.build_time)
			var saved_elapsed := float(rec.get("construction_elapsed", 0.0))
			b.construction_start = float(sg.settings.get("elapsed_time", elapsed_time)) - saved_elapsed
			# Fortification blocks re-register on completion, not while building.
			GameManager.unregister_fort_block(b)
		b.rally_point = Vector2(float(rec.get("rally_x", pos.x)), float(rec.get("rally_y", pos.y)))
		b.has_rally = bool(rec.get("has_rally", false))
		if b.has_method("_refresh_queue_label"):
			b._refresh_queue_label()
		Placement.occupy(occupied_tiles, b.stats.footprint, _building_origin(pos, b.stats.footprint))
	# Base rates in the save already include these bonuses; re-track them so a
	# later demolition revokes exactly what was restored.
	_rebuild_building_bonuses()

	var saved_deposits: Array = sg.settings.get("deposits", [])
	for i in range(mini(saved_deposits.size(), resource_deposits.size())):
		(resource_deposits[i]["deposit"] as ResourceDeposit).amount = maxi(0, int(saved_deposits[i]))

	elapsed_time = float(sg.settings.get("elapsed_time", 0.0))
	match_duration = float(sg.settings.get("match_duration", 0.0))
	player_tech_tier = int(sg.settings.get("player_tech_tier", 1))
	ai_tech_tier = int(sg.settings.get("ai_tech_tier", 1))
	GameManager.match_seed = int(sg.settings.get("match_seed", GameManager.match_seed))
	sonar_buoys.clear()
	sonar_cooldowns.clear()
	for raw_buoy in sg.settings.get("sonar_buoys", []):
		if not (raw_buoy is Dictionary):
			continue
		var rec := raw_buoy as Dictionary
		var deployed_at := float(rec.get("deployed_at", elapsed_time))
		var buoy := SonarBuoy.make(
			int(rec.get("owner_team", 0)), int(rec.get("owner_id", 0)),
			Vector2(float(rec.get("x", 0.0)), float(rec.get("y", 0.0))), deployed_at,
		)
		if rec.has("expires_at"):
			buoy["expires_at"] = float(rec["expires_at"])
		if SonarBuoy.is_active(buoy, elapsed_time):
			sonar_buoys.append(buoy)
			var ready_at := deployed_at + SonarBuoy.COOLDOWN_SEC
			if ready_at > elapsed_time:
				sonar_cooldowns[int(buoy["owner_id"])] = ready_at
	_init_team_fogs()
	_restore_fog_explored(fog, sg.settings.get("fog_local", []))
	var saved_team_fogs: Dictionary = sg.settings.get("team_fogs", {})
	for team_key in saved_team_fogs.keys():
		var tg = team_fogs.get(int(team_key), null)
		if tg != null:
			_restore_fog_explored(tg, saved_team_fogs[team_key])
	_rebuild_spatial_grid()
	queue_redraw()
	var hq := _find_team_hq(GameManager.local_team)
	if hq != null and camera != null:
		camera.position = _clamp_camera(hq.global_position)
	if is_instance_valid(status_label):
		status_label.text = "Loaded save (tick %d, %d units, %d buildings)" % [gs.tick, gs.units.size(), gs.buildings.size()]
	return true

func _process(delta):
	elapsed_time += delta
	_step_scheduled_commands()
	_rebuild_spatial_grid()
	laser_cooldown = maxf(0.0, laser_cooldown - delta)
	nuke_cooldown = maxf(0.0, nuke_cooldown - delta)
	for tid in laser_cooldowns.keys():
		var rem: float = float(laser_cooldowns[tid]) - delta
		if rem <= 0.0:
			laser_cooldowns.erase(tid)
		else:
			laser_cooldowns[tid] = rem
	for tid in nuke_cooldowns.keys():
		var rem_n: float = float(nuke_cooldowns[tid]) - delta
		if rem_n <= 0.0:
			nuke_cooldowns.erase(tid)
		else:
			nuke_cooldowns[tid] = rem_n
	var local_t := maxi(0, GameManager.local_team)
	if laser_cooldowns.has(local_t):
		laser_cooldown = float(laser_cooldowns[local_t])
	if nuke_cooldowns.has(local_t):
		nuke_cooldown = float(nuke_cooldowns[local_t])
	_cleanup_sonar_buoys()
	_step_pending_nukes(delta)
	_step_particles(delta)
	_update_unit_lod_multimesh()
	_step_live_replay(delta)

	for i in range(active_vfx.size() - 1, -1, -1):
		active_vfx[i]["timer"] = float(active_vfx[i]["timer"]) - delta
		if float(active_vfx[i]["timer"]) <= 0.0:
			active_vfx.remove_at(i)

	for i in range(active_tracers.size() - 1, -1, -1):
		active_tracers[i]["timer"] = float(active_tracers[i]["timer"]) - delta
		if float(active_tracers[i]["timer"]) <= 0.0:
			active_tracers.remove_at(i)

	_update_wildlife(delta)
	if map_data != null:
		Cover.step_clouds(GameManager.active_clouds, float(map_data.width) * TILE_SIZE, float(map_data.height) * TILE_SIZE, delta)
	for i in range(tactical_pings.size() - 1, -1, -1):
		tactical_pings[i]["timer"] = float(tactical_pings[i]["timer"]) - delta
		if float(tactical_pings[i]["timer"]) <= 0.0:
			tactical_pings.remove_at(i)
	queue_redraw()

	# Prune destroyed units from live selection so stale references never accumulate.
	for i in range(selected_units.size() - 1, -1, -1):
		var su = selected_units[i]
		if not is_instance_valid(su) or su.is_exploding:
			selected_units.remove_at(i)
	if selected_building != null and (not is_instance_valid(selected_building) or selected_building.is_exploding):
		selected_building = null

	if bark_subtitle_timer > 0.0:
		bark_subtitle_timer = maxf(0.0, bark_subtitle_timer - delta)
		if bark_subtitle_timer <= 0.0 and is_instance_valid(bark_subtitle_label):
			bark_subtitle_label.visible = false

	# Periodic lockstep state checksum broadcast in P2P matches.
	if NetworkManager.is_network_match():
		_checksum_timer += delta
		if _checksum_timer >= 3.0:
			_checksum_timer = 0.0
			last_state_checksum = compute_match_checksum()
			var now_tick := _match_tick()
			record_state_hash(now_tick, last_state_checksum)
			NetworkManager.broadcast_hash(last_state_checksum, now_tick)

	# Economy 1s tick
	economy_timer += delta
	if economy_timer >= 1.0:
		ResourceManager.tick(1.0)
		_harvest_deposits(1.0)
		_tick_power()
		economy_timer -= 1.0

	# Host-driven AI tick: single player, co-op and local AI-vs-AI spectator.
	var ai_authority := not NetworkManager.is_network_match() or NetworkManager.is_host()
	if not match_over and ai_authority and GameManager.ai_enabled and not GameManager.ai_teams.is_empty():
		ai_timer += delta
		var interval := AI.decision_interval(GameManager.ai_difficulty)
		if ai_timer >= interval:
			ai_timer = 0.0
			_run_skirmish_ai_turn()

	# Hovercraft eel hazard: deterministic per-unit roll keyed by net_id
	# and the 60 Hz tick, replacing the frame-rate-dependent global
	# randf() (same ~0.08% per tick, but peer-reproducible).
	for u in units_container.get_children():
		if is_instance_valid(u) and not u.is_exploding and u.stats and u.stats.id == "hovercraft":
			if u.eel_timer <= 0.0 and _eel_roll(int(u.net_id), int(elapsed_time * 60.0)):
				u.trigger_eels()
				if is_instance_valid(status_label):
					status_label.text = "My Hovercraft is full of eels!"
				AudioManager.play_bark("eel_hazard", GameManager.faction_for_team(int(u.team)))
	_fog_timer -= delta
	if _fog_timer <= 0.0:
		var fog_int := float(UnitVisual.graphics_profile(String(SettingsManager.graphics_quality())).get("fog_interval", 0.10))
		_fog_timer = fog_int
		_update_fog()
	_update_hud()
	_check_win()
	var pan = Vector2.ZERO
	if Input.is_key_pressed(SettingsManager.hotkey("camera_up")) or Input.is_key_pressed(KEY_UP): pan.y -= 1
	if Input.is_key_pressed(SettingsManager.hotkey("camera_down")) or Input.is_key_pressed(KEY_DOWN): pan.y += 1
	if Input.is_key_pressed(SettingsManager.hotkey("camera_left")) or Input.is_key_pressed(KEY_LEFT): pan.x -= 1
	if Input.is_key_pressed(SettingsManager.hotkey("camera_right")) or Input.is_key_pressed(KEY_RIGHT): pan.x += 1
	camera.position += pan * float(SettingsManager.get_setting("camera_speed", 420.0)) * delta
	camera.position = _clamp_camera(camera.position)

## One decision tick for every AI side. Co-op and spectator use the same
## per-team path; single player simply has one AI team (team 1).
func _run_skirmish_ai_turn() -> void:
	for value in GameManager.ai_teams.duplicate():
		var team := int(value)
		if GameManager.is_ai_team(team):
			_run_ai_turn_for_team(team)

func _visible_enemy_buildings(team: int) -> Array:
	var knowledge_fog: FogOfWar = fog
	if GameManager.is_ai_team(team):
		knowledge_fog = _refresh_team_fog_cached(team)
	var team_units := _get_team_units(team)
	var out: Array = []
	for b in get_tree().get_nodes_in_group("buildings"):
		if not is_instance_valid(b) or ("is_exploding" in b and b.is_exploding):
			continue
		if int(b.team) == team or GameManager.is_allied(team, int(b.team)):
			continue
		if _node_visible_to_team(team, b, knowledge_fog, team_units):
			out.append(b)
	return out

func _team_available_producers(team: int) -> Array:
	var out: Array = []
	for b in get_tree().get_nodes_in_group("buildings"):
		if is_instance_valid(b) and not b.is_exploding and int(b.team) == team and b.stats != null and _is_constructed(b):
			if b.has_method("enqueue_unit") and not out.has(String(b.stats.id)):
				out.append(String(b.stats.id))
	return out

func _map_has_water_near(anchor: Vector2, radius_tiles: int = 28) -> bool:
	if map_data == null:
		return false
	var cx := clampi(int(anchor.x / TILE_SIZE), 0, map_data.width - 1)
	var cy := clampi(int(anchor.y / TILE_SIZE), 0, map_data.height - 1)
	var min_x := maxi(0, cx - radius_tiles)
	var max_x := mini(map_data.width - 1, cx + radius_tiles)
	var min_y := maxi(0, cy - radius_tiles)
	var max_y := mini(map_data.height - 1, cy + radius_tiles)
	for ty in range(min_y, max_y + 1, 2):
		for tx in range(min_x, max_x + 1, 2):
			var t := map_data.get_terrain(tx, ty)
			if t == MapData.Terrain.SEA or t == MapData.Terrain.RIVER:
				return true
	return false

func _find_unclaimed_deposit_pos(_team: int, anchor: Vector2, visible_enemies: Array) -> Vector2:
	var best_pos := Vector2.INF
	var best_dist := INF
	for rd in resource_deposits:
		var dep: ResourceDeposit = rd.get("deposit", null)
		if dep == null or dep.is_depleted():
			continue
		var pos: Vector2 = rd.get("pos", Vector2.INF)
		if pos == Vector2.INF:
			continue
		# Skip deposits already harvested by any extractor.
		var claimed := false
		for b in get_tree().get_nodes_in_group("buildings"):
			if is_instance_valid(b) and not b.is_exploding and b.stats != null and b.stats.id == "extractor":
				if b.global_position.distance_to(pos) <= 112.0:
					claimed = true
					break
		if claimed:
			continue
		# Avoid walking into an actively contested deposit with visible hostiles on it.
		var contested := false
		for eu in visible_enemies:
			if is_instance_valid(eu) and eu.global_position.distance_to(pos) <= 180.0:
				contested = true
				break
		if contested:
			continue
		var d := anchor.distance_to(pos)
		if d < best_dist:
			best_dist = d
			best_pos = pos
	return best_pos

func _build_ai_structure(ai_team: int, bid: String, ai_base_pos: Vector2, enemy_units: Array) -> bool:
	if bid == "extractor":
		var bs := GameManager.registry.get_building("extractor")
		var dep_pos := _find_unclaimed_deposit_pos(ai_team, ai_base_pos, enemy_units)
		if bs != null and dep_pos != Vector2.INF:
			var tile := _find_free_build_tile(ai_team, "extractor", bs.footprint, dep_pos, 1, 6)
			if tile.x >= 0 and tile.y >= 0:
				var world_pos := Vector2(
					float(tile.x) + float(bs.footprint.x) * 0.5,
					float(tile.y) + float(bs.footprint.y) * 0.5
				) * TILE_SIZE
				if _issue_ai_command(ai_team, {
					"type": "build", "id": "extractor",
					"x": clampf(world_pos.x, 0.0, NetSecurity.MAX_COORD),
					"y": clampf(world_pos.y, 0.0, NetSecurity.MAX_COORD),
				}):
					return true
	return _issue_ai_command(ai_team, {"type": "build", "id": bid})

func _build_target_entries(enemy_units: Array, enemy_buildings: Array) -> Array:
	var entries: Array = []
	for eu in enemy_units:
		if not is_instance_valid(eu) or eu.is_exploding or eu.stats == null:
			continue
		var max_hp: float = float(eu.effective_max_hp()) if eu.has_method("effective_max_hp") else float(eu.stats.hp)
		var threat: float = AI.unit_combat_power(max_hp, float(eu.stats.base_damage), float(eu.stats.range_px), int(eu.stats.unit_class))
		entries.append({
			"node": eu,
			"id": String(eu.stats.id),
			"pos": eu.global_position,
			"hp": float(eu.hp),
			"max_hp": max_hp,
			"armor_class": int(eu.stats.armor_class),
			"unit_class": int(eu.stats.unit_class),
			"is_building": false,
			"is_hq": false,
			"is_production": false,
			"is_economy": false,
			"is_defense": false,
			"threat": threat,
		})
	for eb in enemy_buildings:
		if not is_instance_valid(eb) or eb.is_exploding or eb.stats == null:
			continue
		var bid := String(eb.stats.id)
		var b_threat := 65.0 if bid in AI.DEFENSE_BUILDINGS else (55.0 if eb.stats.is_hq else 30.0)
		entries.append({
			"node": eb,
			"id": bid,
			"pos": eb.global_position,
			"hp": float(eb.hp),
			"max_hp": float(eb.stats.hp),
			"armor_class": Damage.ArmorClass.STRUCTURE,
			"unit_class": 0,
			"is_building": true,
			"is_hq": bool(eb.stats.is_hq),
			"is_production": UnitRegistry.is_production_building(bid),
			"is_economy": bid in AI.ECONOMY_BUILDINGS,
			"is_defense": bid in AI.DEFENSE_BUILDINGS,
			"threat": b_threat,
		})
	return entries

func _issue_ai_move(ai_team: int, unit_ids: Array, target: Vector2, attack_move: bool) -> bool:
	if unit_ids.is_empty():
		return false
	return _issue_ai_command(ai_team, {
		"type": "move", "unit_ids": unit_ids,
		"target_x": clampf(target.x, 0.0, NetSecurity.MAX_COORD),
		"target_y": clampf(target.y, 0.0, NetSecurity.MAX_COORD),
		"attack_move": attack_move,
	})

func _collect_ready_ids(units: Array, state: Dictionary, difficulty: int, force: bool) -> Array:
	var ids: Array = []
	var order_until: Dictionary = state["order_until"]
	for u in units:
		var key := int(u.get_instance_id())
		if not force and elapsed_time < float(order_until.get(key, 0.0)):
			continue
		ids.append(int(u.net_id))
		order_until[key] = elapsed_time + AI.order_interval(difficulty)
	return ids

func _group_centroid(units: Array, fallback: Vector2) -> Vector2:
	if units.is_empty():
		return fallback
	var sum := Vector2.ZERO
	for u in units:
		sum += u.global_position
	return sum / float(units.size())

func _run_ai_worker_tactics(
	ai_team: int, workers: Array, ai_base_pos: Vector2, enemy_hint_pos: Vector2,
	enemy_buildings: Array, enemy_units: Array, enemy_comp: Dictionary,
	b_counts: Dictionary, ai_fac: int, difficulty: int, state: Dictionary
) -> void:
	if workers.is_empty() or difficulty < AI.Difficulty.NORMAL:
		return
	var order_until: Dictionary = state["order_until"]
	# 1. Opportunistically capture visible damaged enemy production buildings.
	for eb in enemy_buildings:
		if not is_instance_valid(eb) or eb.is_exploding or eb.stats == null:
			continue
		if not UnitRegistry.is_production_building(String(eb.stats.id)):
			continue
		if eb.hp > int(float(eb.stats.hp) * 0.5):
			continue
		var best_w: Node2D = null
		var best_d := 560.0
		for w in workers:
			var d: float = w.global_position.distance_to(eb.global_position)
			if d < best_d:
				best_d = d
				best_w = w
		if best_w != null:
			var wkey := int(best_w.get_instance_id())
			if elapsed_time >= float(order_until.get(wkey, 0.0)):
				if _issue_ai_command(ai_team, {
					"type": "capture", "unit_ids": [int(best_w.net_id)],
					"target_x": clampf(eb.global_position.x, 0.0, NetSecurity.MAX_COORD),
					"target_y": clampf(eb.global_position.y, 0.0, NetSecurity.MAX_COORD),
				}):
					order_until[wkey] = elapsed_time + AI.order_interval(difficulty) * 1.5
				return

	# 2. Repair damaged friendly structures near base.
	var repair_target: Node2D = null
	var lowest_ratio := 0.90
	for b in get_tree().get_nodes_in_group("buildings"):
		if not is_instance_valid(b) or b.is_exploding or int(b.team) != ai_team or b.stats == null:
			continue
		var ratio := float(b.hp) / maxf(1.0, float(b.stats.hp))
		if ratio < lowest_ratio:
			lowest_ratio = ratio
			repair_target = b
	if repair_target != null:
		var w_ids := _collect_ready_ids(workers, state, difficulty, false)
		_issue_ai_move(ai_team, w_ids, repair_target.global_position + Vector2(28, 0), false)
		return

	# 3. Construct forward perimeter fortifications (Hard, or FerroCore on Normal).
	var wants_fort := difficulty >= AI.Difficulty.HARD or ai_fac == Faction.Id.FERROCORE
	if wants_fort and elapsed_time >= 40.0 and enemy_units.is_empty():
		var fort_id := "missile_tower" if int(enemy_comp.get("air", 0)) >= 1 else str(AI.doctrine(ai_fac).get("fortify_pref", "missile_tower"))
		var existing_forts := int(b_counts.get("missile_tower", 0)) + int(b_counts.get("wall", 0))
		if existing_forts < 2:
			var site := AI.choose_fortification_site(map_data, ai_base_pos, enemy_hint_pos, occupied_tiles, fort_id)
			if site != Vector2.INF:
				var sapper: Node2D = workers[0]
				if sapper.global_position.distance_to(site) <= 92.0:
					_issue_ai_command(ai_team, {
						"type": "fortify", "id": fort_id,
						"target_x": clampf(site.x, 0.0, NetSecurity.MAX_COORD),
						"target_y": clampf(site.y, 0.0, NetSecurity.MAX_COORD),
					})
				else:
					var w_ids := _collect_ready_ids([sapper], state, difficulty, false)
					_issue_ai_move(ai_team, w_ids, site, false)

func _run_ai_strategic_weapons(
	ai_team: int, difficulty: int, enemy_units: Array, enemy_buildings: Array, state: Dictionary
) -> void:
	if difficulty < AI.Difficulty.NORMAL or not team_has_tech(ai_team, "strategic_uplinks"):
		return
	if elapsed_time < float(state.get("next_strategic_time", 0.0)):
		return
	var strike_entries: Array = []
	for eu in enemy_units:
		if not is_instance_valid(eu) or eu.is_exploding or eu.stats == null:
			continue
		var val := AI.unit_combat_power(float(eu.hp), float(eu.stats.base_damage), float(eu.stats.range_px), int(eu.stats.unit_class))
		strike_entries.append({"pos": eu.global_position, "value": val})
	for eb in enemy_buildings:
		if not is_instance_valid(eb) or eb.is_exploding or eb.stats == null:
			continue
		var bid := String(eb.stats.id)
		var val := 500.0 if eb.stats.is_hq else (260.0 if UnitRegistry.is_production_building(bid) else (180.0 if bid in AI.DEFENSE_BUILDINGS else 140.0))
		strike_entries.append({"pos": eb.global_position, "value": val})
	if strike_entries.is_empty():
		return
	if difficulty >= AI.Difficulty.HARD and _team_nuke_cooldown(ai_team) <= 0.0:
		var nuke_pos := AI.choose_strategic_strike_target(strike_entries, 180.0, 480.0)
		if nuke_pos != Vector2.INF:
			if _issue_ai_command(ai_team, {
				"type": "nuke",
				"x": clampf(nuke_pos.x, 0.0, NetSecurity.MAX_COORD),
				"y": clampf(nuke_pos.y, 0.0, NetSecurity.MAX_COORD),
			}):
				state["next_strategic_time"] = elapsed_time + 12.0
				return
	if _team_laser_cooldown(ai_team) <= 0.0:
		var laser_pos := AI.choose_strategic_strike_target(strike_entries, 95.0, 240.0)
		if laser_pos != Vector2.INF:
			if _issue_ai_command(ai_team, {
				"type": "laser",
				"x": clampf(laser_pos.x, 0.0, NetSecurity.MAX_COORD),
				"y": clampf(laser_pos.y, 0.0, NetSecurity.MAX_COORD),
			}):
				state["next_strategic_time"] = elapsed_time + 10.0

func _run_ai_turn_for_team(ai_team: int) -> void:
	# One fog computation per AI turn, shared by every visibility query
	# below (previously each recomputed the team's whole LOS grid).
	_ai_turn_serial += 1
	var state := _ai_state(ai_team)
	var difficulty := GameManager.difficulty_for_team(ai_team)
	var spectator: bool = GameManager.is_spectator
	var ai_wallet := ResourceManager.get_wallet(ai_team)
	var b_counts := _get_team_building_counts(ai_team)
	var ai_units := _get_team_units(ai_team)
	# Enemy knowledge comes strictly from this side's own fog, never spectator vision.
	var enemy_units := _visible_enemy_units(ai_team)
	var enemy_buildings := _visible_enemy_buildings(ai_team)
	var pop_cap := int(ResourceManager.caps.get(ai_team, 20))
	var ai_fac := GameManager.faction_for_team(ai_team)
	var doctrine_cfg := AI.doctrine(ai_fac)
	var world_size := _map_world_size()

	var ai_hq := _find_team_hq(ai_team)
	var fallback_base := Vector2(1100, 900) if ai_team == 1 else Vector2(160, 160)
	var ai_base_pos := ai_hq.global_position if ai_hq != null else fallback_base
	var has_water := _map_has_water_near(ai_base_pos)

	var enemy_comp := _classify_units(enemy_units)
	var visible_forts := 0
	for eb in enemy_buildings:
		if is_instance_valid(eb) and eb.stats != null and (String(eb.stats.id) in AI.DEFENSE_BUILDINGS or String(eb.stats.id) == "wall"):
			visible_forts += 1
	enemy_comp["fortifications"] = visible_forts

	# 1. Power-aware, deposit-targeted, threat-reactive base expansion.
	var power_bal := float(get_team_power_summary(ai_team).get("balance", 0.0))
	var next_bld := AI.select_next_building(
		b_counts, ai_units.size(), pop_cap, ai_fac, power_bal, enemy_comp, has_water, int(state["tech_tier"])
	)
	if elapsed_time >= float(state["next_build_time"]) \
			and AI.should_expand(float(ResourceManager.rates[ai_team].get(Economy.Res.IRON, 0)), 10.0):
		var built := _build_ai_structure(ai_team, next_bld, ai_base_pos, enemy_units)
		if not built:
			var fallback_bld := AI.select_next_building(
				b_counts, ai_units.size(), pop_cap, -1, power_bal, enemy_comp, false, int(state["tech_tier"])
			)
			if fallback_bld != next_bld:
				built = _build_ai_structure(ai_team, fallback_bld, ai_base_pos, enemy_units)
		if built:
			state["next_build_time"] = elapsed_time + AI.build_interval(difficulty)

	# 2. Doctrine-guided tech progression (Easy caps at T2; Normal/Hard climb to T4).
	var unlocked: Array = team_unlocked_tech.get(ai_team, [])
	var available := Tech.available_nodes(unlocked)
	var max_tier := 2 if difficulty == AI.Difficulty.EASY else 4
	var tier_pace := 18.0 if difficulty == AI.Difficulty.HARD else 24.0
	if int(state["tech_tier"]) < max_tier and elapsed_time > tier_pace * float(state["tech_tier"]) and not available.is_empty():
		var tech_id := AI.choose_tech_node(available, ai_fac, enemy_comp)
		if not tech_id.is_empty() and _issue_ai_command(ai_team, {"type": "tech", "id": tech_id}):
			state["tech_tier"] = mini(4, int(state["tech_tier"]) + 1)

	# 3. Producer-aware counter-production (with dual-queue macro on Hard).
	var own_comp := _classify_units(ai_units)
	var producers := _team_available_producers(ai_team)
	var chosen_uid := AI.choose_production_unit(ai_wallet, enemy_comp, int(state["tech_tier"]), ai_fac, own_comp, producers)
	if elapsed_time >= float(state["next_train_time"]):
		var trained := _issue_ai_command(ai_team, {"type": "train", "id": chosen_uid})
		if not trained:
			var fallback_uid := AI.choose_production_unit(ai_wallet, enemy_comp, int(state["tech_tier"]), -1, own_comp, producers)
			if fallback_uid != chosen_uid:
				trained = _issue_ai_command(ai_team, {"type": "train", "id": fallback_uid})
		if trained:
			# Hard AI leverages parallel production across distinct factories when wealthy.
			if difficulty >= AI.Difficulty.HARD and producers.size() >= 2 \
					and int(ai_wallet.get(Economy.Res.IRON, 0)) >= 280:
				var used_prods := UnitRegistry.producer_ids_for_unit(chosen_uid, Faction.unit_class_for_id(chosen_uid))
				var alt_producers: Array = []
				for pid in producers:
					if not used_prods.has(pid):
						alt_producers.append(pid)
				if not alt_producers.is_empty():
					var second_uid := AI.choose_production_unit(
						ai_wallet, enemy_comp, int(state["tech_tier"]), ai_fac, own_comp, alt_producers
					)
					_issue_ai_command(ai_team, {"type": "train", "id": second_uid})
			state["next_train_time"] = elapsed_time + AI.train_interval(difficulty)

	# 4. Base & perimeter threat scan (protects HQ and all friendly structures).
	var friendly_buildings: Array = []
	for b in get_tree().get_nodes_in_group("buildings"):
		if is_instance_valid(b) and not b.is_exploding and int(b.team) == ai_team:
			friendly_buildings.append(b)

	var enemy_near_base := 0
	var closest_intruder: Node2D = null
	var best_intruder_score := -INF
	var hq_under_attack := false
	for eu in enemy_units:
		var d_hq: float = eu.global_position.distance_to(ai_base_pos)
		var threatens := d_hq <= 340.0
		if d_hq <= 240.0:
			hq_under_attack = true
		if not threatens:
			for fb in friendly_buildings:
				if eu.global_position.distance_to(fb.global_position) <= 240.0:
					threatens = true
					break
		if threatens:
			enemy_near_base += 1
			var threat_val: float = float(eu.stats.base_damage if eu.stats else 12) * 4.0 - d_hq * 0.25
			if threat_val > best_intruder_score:
				best_intruder_score = threat_val
				closest_intruder = eu

	# 5. Partition friendly units by combined-arms role.
	var workers: Array = []
	var scouts: Array = []
	var combat_units: Array = []
	var naval_units: Array = []
	var anti_air_units: Array = []
	var standoff_units: Array = []
	var raider_units: Array = []
	var vanguard_units: Array = []
	var repair_positions: Array = []
	var own_power := 0.0

	for u in ai_units:
		if u.stats == null:
			continue
		var role := AI.unit_role(String(u.stats.id), int(u.stats.unit_class), float(u.stats.range_px), bool(u.stats.stealth))
		match role:
			"worker":
				workers.append(u)
				repair_positions.append(u.global_position)
			"scout":
				scouts.append(u)
			_:
				combat_units.append(u)
				own_power += AI.unit_combat_power(
					float(u.hp), float(u.stats.base_damage), float(u.stats.range_px), int(u.stats.unit_class)
				)
				match role:
					"naval": naval_units.append(u)
					"anti_air": anti_air_units.append(u)
					"standoff": standoff_units.append(u)
					"raider": raider_units.append(u)
					_: vanguard_units.append(u)

	var enemy_power := 0.0
	for eu in enemy_units:
		if is_instance_valid(eu) and eu.stats != null:
			enemy_power += AI.unit_combat_power(
				float(eu.hp), float(eu.stats.base_damage), float(eu.stats.range_px), int(eu.stats.unit_class)
			)
	for eb in enemy_buildings:
		if is_instance_valid(eb) and eb.stats != null and String(eb.stats.id) in AI.DEFENSE_BUILDINGS:
			enemy_power += 140.0

	# Drop stale cooldown keys for units that died since the previous tick.
	var live_keys: Dictionary = {}
	for u in ai_units:
		live_keys[int(u.get_instance_id())] = true
	for key in (state["retreat_until"] as Dictionary).keys():
		if not live_keys.has(key):
			(state["retreat_until"] as Dictionary).erase(key)
	for key in (state["order_until"] as Dictionary).keys():
		if not live_keys.has(key):
			(state["order_until"] as Dictionary).erase(key)

	var wave_size := AI.attack_wave_threshold(difficulty, elapsed_time / 60.0, spectator, ai_fac)
	if enemy_near_base == 0 and elapsed_time < AI.rally_grace(difficulty, spectator):
		state["tactical_state"] = "rally"
	else:
		state["tactical_state"] = AI.choose_tactical_state(
			combat_units.size(), enemy_near_base, wave_size, own_power, enemy_power, ai_fac, difficulty
		)

	# Maintain fog-compliant last-known enemy contact memory (45 s TTL).
	var squad_pos := _group_centroid(combat_units, ai_base_pos)
	var target := _find_nearest_visible_enemy(ai_team, squad_pos, 1100.0)
	var memory: Dictionary = state["last_known_enemy"]
	if target != null:
		memory["x"] = target.global_position.x
		memory["y"] = target.global_position.y
		memory["expires_at"] = elapsed_time + 45.0
	elif not memory.is_empty() and elapsed_time >= float(memory.get("expires_at", 0.0)):
		memory.clear()

	var known_enemy_pos := Vector2.INF
	if target != null:
		known_enemy_pos = target.global_position
	elif not memory.is_empty():
		known_enemy_pos = Vector2(float(memory["x"]), float(memory["y"]))
	var default_far := Vector2(
		world_size.x * (0.8 if ai_base_pos.x < world_size.x * 0.5 else 0.2),
		world_size.y * (0.8 if ai_base_pos.y < world_size.y * 0.5 else 0.2),
	)
	var enemy_hint_pos := known_enemy_pos if known_enemy_pos != Vector2.INF else default_far

	# 6. Multi-sector scouting (with damaged-scout preservation).
	if not scouts.is_empty() and elapsed_time >= float(state["scout_order_until"]):
		var deposit_positions: Array = []
		for rd in resource_deposits:
			var dep: ResourceDeposit = rd.get("deposit", null)
			if dep != null and not dep.is_depleted():
				deposit_positions.append(Vector2(rd.get("pos", Vector2.ZERO)))
		var waypoints := AI.scout_waypoints(ai_base_pos, world_size, deposit_positions, known_enemy_pos)
		var active_scouts: Array = []
		var hurt_scouts: Array = []
		for scout in scouts:
			var smax := float(scout.effective_max_hp()) if scout.has_method("effective_max_hp") else float(scout.stats.hp)
			if float(scout.hp) / maxf(1.0, smax) < 0.40:
				hurt_scouts.append(int(scout.net_id))
			else:
				active_scouts.append(int(scout.net_id))
		var sent := false
		if not active_scouts.is_empty():
			var wp_idx := int(elapsed_time / 20.0) % waypoints.size()
			sent = _issue_ai_move(ai_team, active_scouts, waypoints[wp_idx], false)
		if not hurt_scouts.is_empty():
			var retreat_pt := AI.choose_retreat_point(
				ai_base_pos, ai_base_pos, 3, repair_positions, GameManager.active_clouds, world_size
			)
			sent = _issue_ai_move(ai_team, hurt_scouts, retreat_pt, false) or sent
		if sent:
			state["scout_order_until"] = elapsed_time + AI.order_interval(difficulty) * 2.0

	# 7. Worker tactics: capture damaged enemy factories, repair allies, fortify perimeter.
	_run_ai_worker_tactics(
		ai_team, workers, ai_base_pos, enemy_hint_pos, enemy_buildings, enemy_units,
		enemy_comp, b_counts, ai_fac, difficulty, state
	)

	# 8. Separate wounded units for independent retreat (never overwrites healthy squads!).
	var retreat_ratio := float(doctrine_cfg.get("retreat_hp", 0.28)) if difficulty >= AI.Difficulty.NORMAL else 0.25
	var retreat_until: Dictionary = state["retreat_until"]
	var healthy_vanguard: Array = []
	var healthy_raiders: Array = []
	var healthy_standoff: Array = []
	var healthy_aa: Array = []
	var healthy_naval: Array = []
	var retreat_ground_ids: Array = []
	var retreat_air_ids: Array = []
	var retreat_air_anchor := ai_base_pos
	var retreat_ground_anchor := ai_base_pos

	for role_pair in [
		[vanguard_units, healthy_vanguard],
		[raider_units, healthy_raiders],
		[standoff_units, healthy_standoff],
		[anti_air_units, healthy_aa],
		[naval_units, healthy_naval],
	]:
		var src: Array = role_pair[0]
		var dst: Array = role_pair[1]
		for u in src:
			var max_hp := float(u.effective_max_hp()) if u.has_method("effective_max_hp") else float(u.stats.hp)
			var hp_ratio := float(u.hp) / maxf(1.0, max_hp)
			var rkey := int(u.get_instance_id())
			var allow_retreat := not hq_under_attack
			if allow_retreat and AI.retreat_threshold(hp_ratio, retreat_ratio):
				if elapsed_time >= float(retreat_until.get(rkey, 0.0)):
					retreat_until[rkey] = elapsed_time + 8.0
					if int(u.stats.unit_class) == 3:
						retreat_air_ids.append(int(u.net_id))
						retreat_air_anchor = u.global_position
					else:
						retreat_ground_ids.append(int(u.net_id))
						retreat_ground_anchor = u.global_position
				continue
			retreat_until.erase(rkey)
			dst.append(u)

	if not retreat_ground_ids.is_empty():
		var g_retreat := AI.choose_retreat_point(
			retreat_ground_anchor, ai_base_pos, 0, repair_positions, [], world_size
		)
		_issue_ai_move(ai_team, retreat_ground_ids, g_retreat, false)
	if not retreat_air_ids.is_empty():
		var clouds_for_retreat: Array = GameManager.active_clouds if (difficulty >= AI.Difficulty.NORMAL or bool(doctrine_cfg.get("prefer_clouds", false))) else []
		var a_retreat := AI.choose_retreat_point(
			retreat_air_anchor, ai_base_pos, 3, repair_positions, clouds_for_retreat, world_size
		)
		_issue_ai_move(ai_team, retreat_air_ids, a_retreat, false)

	# 9. Role-coordinated squad maneuvers (terrain rally, flanking, standoff, AA, naval).
	var tactical := str(state["tactical_state"])
	var target_entries := _build_target_entries(enemy_units, enemy_buildings)
	var rally_inf := AI.choose_tactical_rally(map_data, ai_base_pos, enemy_hint_pos, 0, world_size)
	var rally_veh := AI.choose_tactical_rally(map_data, ai_base_pos, enemy_hint_pos, 1, world_size)
	var rally_naval := AI.choose_tactical_rally(map_data, ai_base_pos, enemy_hint_pos, 2, world_size)
	var primary_target_pos := known_enemy_pos if known_enemy_pos != Vector2.INF else rally_inf
	var force_order := tactical == "defend"

	# 9a. Naval task force & corvette sonar buoys.
	if not healthy_naval.is_empty():
		var naval_center := _group_centroid(healthy_naval, ai_base_pos)
		var naval_goal := rally_naval
		var naval_am := true
		if tactical == "defend" and closest_intruder != null:
			naval_goal = closest_intruder.global_position
		elif tactical in ["attack", "harass"]:
			var best_naval := AI.choose_best_target({
				"id": "corvette", "role": "naval",
				"damage_type": Damage.DamageType.EXPLOSIVE, "range_px": 320.0, "pos": naval_center,
			}, target_entries)
			if not best_naval.is_empty():
				naval_goal = Vector2(best_naval["pos"])
			elif known_enemy_pos != Vector2.INF:
				naval_goal = known_enemy_pos
		else:
			naval_am = false
		var naval_ids := _collect_ready_ids(healthy_naval, state, difficulty, force_order)
		_issue_ai_move(ai_team, naval_ids, naval_goal, naval_am)
		if difficulty >= AI.Difficulty.NORMAL:
			for ship in healthy_naval:
				if ship.stats != null and UnitRegistry.can_deploy_sonar_buoy(String(ship.stats.id)):
					var buoy_pos := AI.should_deploy_sonar(
						ship.global_position, enemy_hint_pos, sonar_buoys, ai_team, enemy_comp
					)
					if buoy_pos != Vector2.INF:
						_issue_ai_command(ai_team, {
							"type": "sonar_buoy", "unit_ids": [int(ship.net_id)],
							"target_x": clampf(buoy_pos.x, 0.0, NetSecurity.MAX_COORD),
							"target_y": clampf(buoy_pos.y, 0.0, NetSecurity.MAX_COORD),
						})
						break

	# 9b. Anti-air detachment prioritizes enemy air wings, otherwise escorts vanguard.
	if not healthy_aa.is_empty():
		var aa_center := _group_centroid(healthy_aa, ai_base_pos)
		var aa_goal := rally_veh
		var aa_am := true
		var best_aa := AI.choose_best_target({
			"id": "aa_vehicle", "role": "anti_air",
			"damage_type": Damage.DamageType.KINETIC, "range_px": 300.0, "pos": aa_center,
		}, target_entries)
		if not best_aa.is_empty() and (int(best_aa.get("unit_class", 0)) == 3 or tactical in ["defend", "attack", "harass"]):
			aa_goal = Vector2(best_aa["pos"])
		elif tactical == "defend" and closest_intruder != null:
			aa_goal = closest_intruder.global_position
		elif tactical == "attack":
			aa_goal = primary_target_pos
		else:
			aa_am = false
		var aa_ids := _collect_ready_ids(healthy_aa, state, difficulty, force_order)
		_issue_ai_move(ai_team, aa_ids, aa_goal, aa_am)

	# 9c. Long-range standoff support (artillery, siege mechs, snipers) keeps range & kites.
	if not healthy_standoff.is_empty():
		var st_center := _group_centroid(healthy_standoff, ai_base_pos)
		var st_goal := rally_inf
		var st_am := true
		var best_st := AI.choose_best_target({
			"id": "artillery", "role": "standoff",
			"damage_type": Damage.DamageType.EXPLOSIVE, "range_px": 400.0, "pos": st_center,
		}, target_entries)
		if tactical == "defend" and closest_intruder != null:
			st_goal = AI.standoff_position(st_center, closest_intruder.global_position, 360.0, world_size)
		elif tactical in ["attack", "harass"] and not best_st.is_empty():
			var st_target_pos := Vector2(best_st["pos"])
			var avg_rng := 380.0
			if difficulty >= AI.Difficulty.NORMAL:
				st_goal = AI.standoff_position(st_center, st_target_pos, avg_rng, world_size)
				# Kite backward without stopping to fire if enemies closed inside half range.
				st_am = st_center.distance_to(st_target_pos) >= avg_rng * 0.55
			else:
				st_goal = st_target_pos
		elif tactical == "attack":
			st_goal = primary_target_pos
		else:
			st_am = false
		var st_ids := _collect_ready_ids(healthy_standoff, state, difficulty, force_order)
		_issue_ai_move(ai_team, st_ids, st_goal, st_am)

	# 9d. Fast raiders / stealth infiltrators / strike bombers execute flanking economy raids.
	if not healthy_raiders.is_empty():
		var r_center := _group_centroid(healthy_raiders, ai_base_pos)
		var r_goal := rally_inf
		var r_am := true
		match tactical:
			"defend":
				r_goal = closest_intruder.global_position if closest_intruder != null else ai_base_pos
			"attack", "harass":
				var best_raid := AI.choose_best_target({
					"id": "stealthbot", "role": "raider",
					"damage_type": Damage.DamageType.ENERGY, "range_px": 220.0, "pos": r_center,
				}, target_entries)
				var raid_target := Vector2(best_raid["pos"]) if not best_raid.is_empty() else primary_target_pos
				if difficulty >= AI.Difficulty.NORMAL and r_center.distance_to(raid_target) > 320.0:
					var flank_side := 1 if (int(elapsed_time / 35.0) + ai_team) % 2 == 0 else -1
					r_goal = AI.flank_waypoint(r_center, raid_target, world_size, flank_side, 240.0)
				else:
					r_goal = raid_target
			_:
				r_am = false
		var r_ids := _collect_ready_ids(healthy_raiders, state, difficulty, force_order)
		_issue_ai_move(ai_team, r_ids, r_goal, r_am)

	# 9e. Main vanguard pushes prioritized primary target or holds cover-rich rally.
	if not healthy_vanguard.is_empty():
		var v_center := _group_centroid(healthy_vanguard, ai_base_pos)
		var v_goal := rally_inf
		var v_am := true
		match tactical:
			"defend":
				v_goal = closest_intruder.global_position if closest_intruder != null else ai_base_pos
			"attack":
				var best_v := AI.choose_best_target({
					"id": "mbt", "role": "vanguard",
					"damage_type": Damage.DamageType.EXPLOSIVE, "range_px": 220.0, "pos": v_center,
				}, target_entries)
				v_goal = Vector2(best_v["pos"]) if not best_v.is_empty() else primary_target_pos
			"harass":
				# During harass, if raiders exist let raiders probe while vanguard pressures forward;
				# if no dedicated raiders exist, vanguard itself probes the contact point.
				if healthy_raiders.is_empty():
					v_goal = primary_target_pos
				else:
					v_goal = rally_inf.lerp(primary_target_pos, 0.45)
			"regroup":
				v_goal = rally_veh if own_comp.get("vehicle", 0) > own_comp.get("infantry", 0) else rally_inf
				v_am = false
			_:
				v_goal = rally_veh if own_comp.get("vehicle", 0) > own_comp.get("infantry", 0) else rally_inf
				v_am = false
		var v_ids := _collect_ready_ids(healthy_vanguard, state, difficulty, force_order)
		_issue_ai_move(ai_team, v_ids, v_goal, v_am)

	# 10. Late-game fog-compliant Orbital Laser / Nuclear strikes on high-value clusters.
	_run_ai_strategic_weapons(ai_team, difficulty, enemy_units, enemy_buildings, state)
	_sync_legacy_ai_state(ai_team, state)

## AI decisions always leave the host through the normal command pipeline so
## co-op peers receive the same builds, research and orders.
func _issue_ai_command(team: int, cmd: Dictionary) -> bool:
	ai_command_seq += 1
	var full := cmd.duplicate()
	full["team"] = team
	full["seq"] = ai_command_seq
	var clean := NetSecurity.sanitize_command(full)
	if clean.is_empty():
		return false
	if NetworkManager.is_network_match() and NetworkManager.is_host():
		return NetworkManager.apply_host_command(clean)
	return apply_command(clean, true)

func _ai_state(team: int) -> Dictionary:
	if ai_states.has(team):
		return ai_states[team]
	var state: Dictionary = {
		"tech_tier": 1,
		"tactical_state": "rally",
		"retreat_until": {},
		"next_build_time": 0.0,
		"next_train_time": 0.0,
		"next_strategic_time": 0.0,
		"order_until": {},
		"scout_order_until": 0.0,
		"last_known_enemy": {},
	}
	if team == 1:
		state["tech_tier"] = ai_tech_tier
		state["tactical_state"] = ai_tactical_state
		state["retreat_until"] = ai_retreat_until
		state["next_build_time"] = ai_next_build_time
		state["next_train_time"] = ai_next_train_time
		state["order_until"] = ai_order_until
	ai_states[team] = state
	return state

func _sync_legacy_ai_state(team: int, state: Dictionary) -> void:
	if team != 1:
		return
	ai_tech_tier = int(state["tech_tier"])
	ai_tactical_state = str(state["tactical_state"])
	ai_retreat_until = state["retreat_until"]
	ai_next_build_time = float(state["next_build_time"])
	ai_next_train_time = float(state["next_train_time"])
	ai_order_until = state["order_until"]

func _enemy_units(team: int) -> Array:
	var out: Array = []
	for u in units_container.get_children():
		if is_instance_valid(u) and not u.is_exploding and int(u.team) != team and not GameManager.is_allied(team, int(u.team)):
			out.append(u)
	return out

func _get_team_units(team: int) -> Array:
	var res: Array = []
	for u in units_container.get_children():
		if is_instance_valid(u) and not u.is_exploding and u.team == team:
			res.append(u)
	return res

func _classify_units(unit_list: Array) -> Dictionary:
	var counts := {
		"infantry": 0, "vehicle": 0, "naval": 0, "air": 0,
		"stealth": 0, "submerged": 0, "worker": 0, "scout": 0,
		"anti_air": 0, "siege": 0, "total": 0, "adv_engineer": 0,
	}
	for u in unit_list:
		if not is_instance_valid(u) or u.stats == null:
			counts["infantry"] += 1
			counts["total"] += 1
			continue
		counts["total"] += 1
		var uid := String(u.stats.id)
		var uclass := int(u.stats.unit_class)
		match uclass:
			1, 7: counts["vehicle"] += 1
			2, 4: counts["naval"] += 1
			3: counts["air"] += 1
			_: counts["infantry"] += 1
		if bool(u.stats.stealth):
			counts["stealth"] += 1
		if int(u.stats.armor_class) == Damage.ArmorClass.SUBMERGED:
			counts["submerged"] += 1
		var role := AI.unit_role(uid, uclass, float(u.stats.range_px), bool(u.stats.stealth))
		if uid == "adv_engineerbot":
			counts["adv_engineer"] += 1
		if role == "worker":
			counts["worker"] += 1
		elif role == "scout":
			counts["scout"] += 1
		elif role == "anti_air":
			counts["anti_air"] += 1
		elif role == "standoff":
			counts["siege"] += 1
	return counts

func _get_team_building_counts(team: int) -> Dictionary:
	var d: Dictionary = {}
	for b in get_tree().get_nodes_in_group("buildings"):
		if is_instance_valid(b) and not b.is_exploding and b.team == team and b.stats:
			var bid: String = b.stats.id
			d[bid] = int(d.get(bid, 0)) + 1
	return d

func _count_team_buildings(team: int, bid: String) -> int:
	return int(_get_team_building_counts(team).get(bid, 0))

## Live power grid: each building has a power delta (production/consumption);
## a deficit applies Power.efficiency() to that team's rates.
func _tick_power() -> void:
	for t in GameManager.teams:
		var bids := _get_team_building_ids(t)
		var summary := Power.team_power_summary(bids)
		var eff := Power.efficiency(float(summary["balance"]))
		ResourceManager.set_power_efficiency(t, eff)

## Spatial hash over unit positions for fast radius queries (Step 20).
## Positions and nodes stay index-aligned so callers receive actual units.
func _rebuild_spatial_grid() -> void:
	spatial_unit_positions.clear()
	spatial_unit_nodes.clear()
	for u in units_container.get_children():
		if is_instance_valid(u) and not u.is_exploding:
			spatial_unit_positions.append(u.global_position)
			spatial_unit_nodes.append(u)
	spatial_unit_grid = UnitVisual.build_spatial_grid(spatial_unit_positions)

## Units within `radius` of `center`, using the shared spatial grid. Combat,
## repair and turret callers ask for nodes; `_units_near` keeps the index API
## used by headless tests.
func units_near(center: Vector2, radius: float) -> Array:
	var out: Array = []
	for i in UnitVisual.query_spatial_radius(spatial_unit_grid, spatial_unit_positions, center, radius):
		if i >= 0 and i < spatial_unit_nodes.size():
			out.append(spatial_unit_nodes[i])
	return out

func _units_near(center: Vector2, radius: float) -> Array[int]:
	var out: Array[int] = []
	for i in UnitVisual.query_spatial_radius(spatial_unit_grid, spatial_unit_positions, center, radius):
		out.append(i)
	return out

func _get_team_building_ids(team: int) -> Array:
	var out: Array = []
	for b in get_tree().get_nodes_in_group("buildings"):
		if is_instance_valid(b) and not b.is_exploding and b.team == team and b.stats:
			out.append(str(b.stats.id))
	return out

func _update_hud() -> void:
	if is_instance_valid(unit_inspector):
		var lead: Node2D = null
		for u in selected_units:
			if is_instance_valid(u) and not u.is_exploding:
				lead = u
				break
		if GameManager.is_spectator or lead == null or selected_building != null:
			unit_inspector.inspect(null)
		else:
			unit_inspector.inspect(lead, selected_units.size())
	if GameManager.tutorial_mode:
		_update_tutorial_hud()
	if is_instance_valid(building_inspector):
		if GameManager.is_spectator or selected_building == null or not is_instance_valid(selected_building):
			building_inspector.inspect(null)
		else:
			building_inspector.inspect(selected_building, get_team_power_efficiency(int(selected_building.team)))
	if GameManager.is_spectator:
		if is_instance_valid(hud_label):
			hud_label.text = "SPECTATOR | Team 0 %s: %d units | Team 1 %s: %d units" % [
				Faction.name_of(GameManager.faction_for_team(0)), _get_team_units(0).size(),
				Faction.name_of(GameManager.faction_for_team(1)), _get_team_units(1).size(),
			]
		if is_instance_valid(ai_status_label):
			var s0 := _ai_state(0)
			var s1 := _ai_state(1)
			ai_status_label.text = "AI vs AI (%s) | VIEW ONLY | Posture: %s / %s | Tech: T%d / T%d" % [
				AI.difficulty_name(GameManager.ai_difficulty),
				str(s0["tactical_state"]).to_upper(), str(s1["tactical_state"]).to_upper(),
				int(s0["tech_tier"]), int(s1["tech_tier"]),
			]
		return
	if is_instance_valid(hud_label):
		var view_team := maxi(0, GameManager.local_team)
		var w := ResourceManager.get_wallet(view_team)
		var r: Dictionary = ResourceManager.rates.get(view_team, {})
		var p_units := _get_team_units(view_team).size()
		var p_cap := int(ResourceManager.caps.get(view_team, 20))
		var pwr := get_team_power_summary(view_team)
		var pwr_pct := int(round(float(pwr["efficiency"]) * 100.0))
		var view_tech := player_tech_tier if view_team == 0 else int(_ai_state(view_team)["tech_tier"])
		hud_label.text = "Corp: %s | Tech: T%d | Pwr: %+d (%d%%) | Oil: %d (+%d/s) | Iron: %d (+%d/s) | Geo: %d (+%d/s) | Food: %d | Units: %d/%d" % [
			Faction.name_of(GameManager.faction_for_team(view_team)),
			view_tech,
			int(round(float(pwr["balance"]))), pwr_pct,
			int(w.get(Economy.Res.OIL, 0)), int(r.get(Economy.Res.OIL, 0)),
			int(w.get(Economy.Res.IRON, 0)), int(r.get(Economy.Res.IRON, 0)),
			int(w.get(Economy.Res.GEOTHERMAL, 0)), int(r.get(Economy.Res.GEOTHERMAL, 0)),
			int(w.get(Economy.Res.FOOD, 0)),
			p_units, p_cap
		]
	if is_instance_valid(ai_status_label):
		var ai_units := _get_team_units(1).size()
		var mode_str := "Single Player vs %s AI (%s)" % [
			AI.difficulty_name(GameManager.ai_difficulty),
			Faction.name_of(GameManager.ai_faction),
		] if GameManager.match_mode == GameManager.Mode.SINGLE_PLAYER else (
			"Co-op vs %s AI (%s)" % [
				AI.difficulty_name(GameManager.difficulty_for_team(1)),
				Faction.name_of(GameManager.faction_for_team(1)),
			] if GameManager.ai_enabled else "Multiplayer P2P"
		)
		ai_status_label.text = "%s | AI Posture: %s | AI Units: %d | AI Tech: T%d" % [
			mode_str, ai_tactical_state.to_upper(), ai_units, ai_tech_tier
		]

func _alliance_side_key(team: int) -> String:
	var ids: Array[int] = [team]
	for other in GameManager.teams:
		var value := int(other)
		if GameManager.is_allied(team, value) and not ids.has(value):
			ids.append(value)
	ids.sort()
	var parts: Array[String] = []
	for value in ids:
		parts.append(str(value))
	return ",".join(parts)

func _side_members(key: String) -> Array[int]:
	var out: Array[int] = []
	for part in key.split(","):
		if not part.is_empty():
			out.append(int(part))
	return out

func _show_match_end(title: String, detail: String) -> void:
	match_duration = elapsed_time
	if victory_panel != null and is_instance_valid(victory_panel):
		var result := victory_panel.get_node_or_null("VBoxContainer/ResultLabel")
		var score := victory_panel.get_node_or_null("VBoxContainer/ScoreLabel")
		if result is Label:
			(result as Label).text = title
		if score is Label:
			(score as Label).text = detail
		var telemetry := victory_panel.get_node_or_null("VBoxContainer/TelemetryLabel")
		if telemetry is Label:
			(telemetry as Label).text = _format_match_telemetry()
		victory_panel.visible = true
	if is_instance_valid(campaign_next_btn):
		var show_next := false
		if GameManager.campaign_mode and _campaign_won_end:
			var next_mission: Dictionary = CampaignRef.mission_at(GameManager.campaign_mission + 1)
			if not next_mission.is_empty():
				campaign_next_btn.text = "Next Mission: %s" % String(next_mission.get("title", ""))
				show_next = true
		campaign_next_btn.visible = show_next
	if is_instance_valid(status_label):
		status_label.text = "%s | %s" % [title, detail]

## Campaign mission end: objective decided in _check_win. Wins persist
## progress (SettingsManager) so the menu resumes at the next mission.
func _campaign_end(won: bool, mission: Dictionary) -> void:
	_campaign_won_end = won
	var local_team: int = GameManager.local_team
	var title := "MISSION COMPLETE — %s" % String(mission.get("title", ""))
	if not won:
		title = "MISSION FAILED — %s" % String(mission.get("title", ""))
	var score := _team_score(local_team)
	var detail := "%s | Score %d | Duration %.1fs" % [
		String(mission.get("briefing", "")), int(score["total"]), elapsed_time,
	]
	_show_match_end(title, detail)
	if not GameManager.is_spectator:
		AudioManager.play_bark("victory" if won else "defeat", GameManager.faction_for_team(local_team))
	match_over = true
	if won:
		var completed: int = maxi(SettingsManager.campaign_progress(), GameManager.campaign_mission + 1)
		SettingsManager.set_setting("campaign_progress", completed)
	GameManager.end_match(local_team if won else 1)

func _on_next_campaign_mission() -> void:
	var next_idx: int = GameManager.campaign_mission + 1
	var mission: Dictionary = CampaignRef.mission_at(next_idx)
	if mission.is_empty():
		return
	NetworkManager.leave()
	resume_game()
	GameManager.start_single_player(
		int(mission.get("difficulty", 1)), null,
		clampi(GameManager.player_faction, 0, 3),
		clampi(int(mission.get("ai_faction", 1)), 0, 7),
		clampi(int(mission.get("map_type", 2)), 0, 3),
		false, next_idx,
	)
	SceneManager.goto_scene("res://scenes/game.tscn")

func _check_win():
	if match_over:
		return
	# Production capacity decides the match; unit-only armies cannot rebuild.
	var production_ids := [
		# An HQ-only opening still counts as live production capacity. HQs
		# train engineers and are the primary victory target in a skirmish.
		"hq", "barracks", "factory", "airfield", "shipyard",
		"docks", "mech_factory_1", "mech_factory_2", "mech_factory_3",
		"advanced_shipyard", "aeries_1", "aeries_2",
	]
	var alive_sides: Dictionary = {}
	var all_sides: Dictionary = {}
	for team in GameManager.teams:
		all_sides[_alliance_side_key(int(team))] = true
	for b in get_tree().get_nodes_in_group("buildings"):
		if is_instance_valid(b) and not b.is_exploding and b.stats and production_ids.has(b.stats.id) and _is_constructed(b):
			alive_sides[_alliance_side_key(int(b.team))] = true
	if GameManager.campaign_mode:
		var mission: Dictionary = CampaignRef.mission_at(GameManager.campaign_mission)
		if not mission.is_empty():
			var local_team: int = GameManager.local_team
			var local_side := _alliance_side_key(local_team)
			var local_alive: bool = alive_sides.has(local_side)
			var enemy_alive := false
			for side_key in alive_sides.keys():
				if str(side_key) != local_side:
					enemy_alive = true
			var enemy_team := 1 if local_team == 0 else 0
			var enemy_stats: Dictionary = match_stats.get(enemy_team, {})
			var campaign_state := {
				"player_won": local_alive and not enemy_alive,
				"local_alive": local_alive,
				"elapsed": elapsed_time,
				"enemy_buildings_lost": int(enemy_stats.get("buildings_lost", 0)),
			}
			if CampaignRef.objective_met(mission, campaign_state):
				_campaign_end(true, mission)
			elif not local_alive:
				_campaign_end(false, mission)
			return
	if alive_sides.size() == 1 and all_sides.size() > 1:
		var winning_side: String = alive_sides.keys()[0]
		var members := _side_members(winning_side)
		var winner := members[0] if not members.is_empty() else 0
		var s := _team_score(winner)
		var local_won := _alliance_side_key(GameManager.local_team) == winning_side
		var title := "Team %s" % winning_side
		if GameManager.is_spectator:
			title = "SPECTATOR — " + title
		else:
			title = ("VICTORY — " if local_won else "DEFEAT — ") + title
		var detail := "Score %d (Military %d + Economy %d) | Units %d | Buildings %d | Duration %.1fs" % [
			int(s["total"]), int(s["military"]), int(s["economic"]),
			_get_team_units(winner).size(), _team_building_total(winner), elapsed_time,
		]
		_show_match_end(title, detail)
		if not GameManager.is_spectator:
			AudioManager.play_bark(
				"victory" if local_won else "defeat",
				GameManager.faction_for_team(GameManager.local_team),
			)
		match_over = true
		GameManager.end_match(winner)
	elif alive_sides.is_empty() and all_sides.size() > 1:
		_show_match_end("DRAW", "All production capacity destroyed | Duration %.1fs" % elapsed_time)
		match_over = true
		GameManager.end_match(-1)

func _draw():
	var gfx: Dictionary = UnitVisual.graphics_profile(String(SettingsManager.graphics_quality()))
	var draw_shadows := bool(gfx.get("shadows", true))
	var glow_tracers := bool(gfx.get("glow_tracers", true))
	var reduced: bool = bool(SettingsManager.reduced_motion())
	var has_cull := camera != null and get_viewport_rect().size.x > 0.0
	var view_rect: Rect2 = UnitVisual.camera_world_rect(camera.position, get_viewport_rect().size, camera.zoom, 160.0) if has_cull else Rect2()

	# All trees and shrubs are GPU-batched by `forest_multimesh` with a shaded canopy texture.

	_draw_deposits(has_cull, view_rect, reduced)
	_draw_scorch_marks(has_cull, view_rect)
	_draw_sonar_buoys(has_cull, view_rect, reduced)
	_draw_wildlife(has_cull, view_rect)
	_draw_tracers(has_cull, view_rect, glow_tracers)
	_draw_particles(has_cull, view_rect)
	_draw_nuke_warnings(has_cull, view_rect, reduced)
	_draw_vfx(has_cull, view_rect)

	if drag_selecting:
		var r := Rect2(drag_start, drag_current - drag_start).abs()
		draw_rect(r, Color(0.2, 0.9, 0.3, 0.18), true)
		draw_rect(r, Color(0.2, 0.95, 0.3, 0.9), false, 2.0)

	_draw_clouds(has_cull, view_rect, draw_shadows)
	_draw_placement_ghost()

func _draw_deposits(has_cull: bool, view_rect: Rect2, reduced: bool) -> void:
	# On-map finite resource deposits (distinct iconic glyphs per resource)
	var pulse := 0.0 if reduced else sin(elapsed_time * 3.0) * 1.4
	for rd in resource_deposits:
		var dep: ResourceDeposit = rd["deposit"]
		if dep.is_depleted():
			continue
		var rpos: Vector2 = rd["pos"]
		if has_cull and not view_rect.has_point(rpos):
			continue
		match dep.type:
			Economy.Res.OIL:
				draw_circle(rpos + Vector2(1.5, 2.0), 10.5, Color(0.03, 0.04, 0.05, 0.55))
				draw_circle(rpos, 9.0, Color(0.10, 0.12, 0.16, 0.94))
				draw_circle(rpos + Vector2(-2.2, -2.0), 4.2, Color(0.24, 0.36, 0.48, 0.65))
				draw_arc(rpos, 10.5, 0, TAU, 16, Color(0.35, 0.55, 0.72, 0.7), 1.4)
			Economy.Res.IRON:
				draw_circle(rpos + Vector2(1.5, 2.0), 9.5, Color(0.05, 0.06, 0.08, 0.45))
				draw_rect(Rect2(rpos + Vector2(-6.5, -5.5), Vector2(8.0, 9.0)), Color(0.54, 0.62, 0.76, 0.95), true)
				draw_rect(Rect2(rpos + Vector2(-1.0, -7.5), Vector2(7.5, 11.0)), Color(0.76, 0.84, 0.94, 0.95), true)
				draw_arc(rpos, 10.5, 0, TAU, 16, Color(0.84, 0.90, 0.98, 0.75), 1.4)
			Economy.Res.GEOTHERMAL:
				draw_circle(rpos, 11.0 + pulse, Color(1.0, 0.35, 0.08, 0.28))
				draw_circle(rpos, 8.2, Color(0.95, 0.42, 0.12, 0.94))
				draw_circle(rpos, 4.2 + pulse * 0.3, Color(1.0, 0.88, 0.42, 0.95))
				draw_arc(rpos, 10.5, 0, TAU, 16, Color(1.0, 0.68, 0.25, 0.8), 1.5)
			_:
				draw_circle(rpos + Vector2(1.5, 2.0), 9.5, Color(0.04, 0.10, 0.04, 0.45))
				draw_circle(rpos, 8.5, Color(0.24, 0.74, 0.30, 0.92))
				draw_circle(rpos + Vector2(-2.0, -2.0), 4.0, Color(0.55, 0.94, 0.42, 0.90))
				draw_arc(rpos, 10.2, 0, TAU, 16, Color(0.62, 0.96, 0.52, 0.75), 1.4)

func _draw_scorch_marks(has_cull: bool, view_rect: Rect2) -> void:
	# Layered blast craters from blown-up units and buildings
	for s in scorch_marks:
		var spos: Vector2 = s["pos"]
		if has_cull and not view_rect.has_point(spos):
			continue
		var srad := float(s["radius"])
		var salpha := float(s["alpha"])
		draw_circle(spos, srad * 1.15, Color(0.09, 0.08, 0.07, salpha * 0.55))
		draw_circle(spos, srad * 0.75, Color(0.05, 0.04, 0.04, salpha * 0.85))
		draw_arc(spos, srad * 0.80, 0, TAU, 14, Color(0.22, 0.18, 0.14, salpha * 0.45), 1.2)

func _draw_sonar_buoys(has_cull: bool, view_rect: Rect2, reduced: bool) -> void:
	# Active sonar buoys: the deploying side sees the sweep; rivals do not.
	for buoy in sonar_buoys:
		var buoy_owner := int(buoy.get("owner_team", -1))
		if not GameManager.is_spectator and not GameManager.is_allied(GameManager.local_team, buoy_owner):
			continue
		var bpos: Vector2 = buoy.get("pos", Vector2.ZERO)
		var brad := float(buoy.get("radius_px", SonarBuoy.RADIUS_PX))
		if has_cull and not view_rect.grow(brad).has_point(bpos):
			continue
		var life := clampf(
			(float(buoy.get("expires_at", 0.0)) - elapsed_time) / SonarBuoy.LIFETIME_SEC, 0.0, 1.0
		)
		var bcol := Faction.colorblind_color_of(
			GameManager.faction_for_team(buoy_owner), SettingsManager.colorblind_palette()
		)
		draw_arc(bpos, brad, 0, TAU, 48,
			Color(bcol.r, bcol.g, bcol.b, 0.18 + life * 0.35), 2.0)
		if not reduced:
			var sweep_r := fmod(elapsed_time * 90.0, brad)
			draw_arc(bpos, sweep_r, 0, TAU, 28, Color(bcol.r, bcol.g, bcol.b, (1.0 - sweep_r / maxf(1.0, brad)) * 0.35), 1.4)
		draw_circle(bpos, 5.0, Color(bcol.r, bcol.g, bcol.b, 0.55 + life * 0.45))

func _draw_wildlife(has_cull: bool, view_rect: Rect2) -> void:
	# Ambient non-combatant wildlife (Deer, Dolphins, Squid, Birds)
	for cr in wildlife_herd:
		var wpos: Vector2 = cr["pos"]
		if has_cull and not view_rect.has_point(wpos):
			continue
		_draw_wildlife_critter(cr)

func _draw_tracers(has_cull: bool, view_rect: Rect2, glow_tracers: bool) -> void:
	# Weapon projectile tracers & dual-core glow sparks
	for tracer in active_tracers:
		var from_p: Vector2 = tracer["from"]
		var to_p: Vector2 = tracer["to"]
		if has_cull and not view_rect.has_point(from_p) and not view_rect.has_point(to_p):
			continue
		var frac := clampf(1.0 - float(tracer["timer"]) / maxf(0.01, float(tracer["duration"])), 0.0, 1.0)
		var head: Vector2 = from_p.lerp(to_p, minf(1.0, frac * 1.35))
		var tail: Vector2 = from_p.lerp(to_p, maxf(0.0, frac - 0.35))
		var tcol: Color = tracer["color"]
		var tw := float(tracer["width"])
		if glow_tracers:
			draw_line(tail, head, Color(tcol.r, tcol.g, tcol.b, tcol.a * 0.32), tw * 2.4)
			draw_line(tail, head, tcol, tw)
			draw_line(tail.lerp(head, 0.35), head, Color(1.0, 0.99, 0.92, 0.95), maxf(1.0, tw * 0.45))
			draw_circle(head, tw * 1.4, Color(tcol.r, tcol.g, tcol.b, 0.42))
			draw_circle(head, tw * 0.85, Color(1.0, 0.99, 0.90, 0.96))
		else:
			draw_line(tail, head, tcol, tw)
			draw_circle(head, tw * 1.0, Color(1.0, 0.98, 0.85, 0.95))

func _draw_particles(has_cull: bool, view_rect: Rect2) -> void:
	# Pooled hit sparks & rising damage smoke puffs
	for p in particle_pool:
		if not bool(p["active"]):
			continue
		var ppos: Vector2 = p["pos"]
		if has_cull and not view_rect.has_point(ppos):
			continue
		var pfrac := clampf(float(p["timer"]) / maxf(0.05, float(p["duration"])), 0.0, 1.0)
		var pcol: Color = p["color"]
		var psz := float(p["size"]) * (1.0 + (1.0 - pfrac) * 0.65 if String(p["kind"]) == "smoke" else pfrac)
		draw_circle(ppos, maxf(0.8, psz), Color(pcol.r, pcol.g, pcol.b, pcol.a * pfrac))

func _draw_nuke_warnings(has_cull: bool, view_rect: Rect2, reduced: bool) -> void:
	# Nuclear launch early-warning target reticles & countdown arcs
	for nk in pending_nukes:
		var npos: Vector2 = nk["pos"]
		var nrad := float(nk.get("radius", 180.0))
		if has_cull and not view_rect.grow(nrad + 24.0).has_point(npos):
			continue
		var ndur := maxf(0.1, float(nk.get("duration", Strategic.NUKE_WARNING_SECONDS)))
		var nrem := maxf(0.0, float(nk.get("timer", 0.0)))
		var nprog := clampf(1.0 - nrem / ndur, 0.0, 1.0)
		var flash := 0.72 if reduced else (0.55 + 0.45 * absf(sin(elapsed_time * 9.0)))
		draw_arc(npos, nrad, 0.0, TAU, 48, Color(1.0, 0.22, 0.14, 0.85 * flash), 3.0)
		draw_arc(npos, nrad * (1.0 - nprog), -PI * 0.5, -PI * 0.5 + TAU * nprog, 36, Color(1.0, 0.85, 0.2, 0.92), 3.5)
		draw_line(npos + Vector2(-24, 0), npos + Vector2(24, 0), Color(1.0, 0.3, 0.2, 0.9), 2.0)
		draw_line(npos + Vector2(0, -24), npos + Vector2(0, 24), Color(1.0, 0.3, 0.2, 0.9), 2.0)
		draw_string(ThemeDB.fallback_font, npos + Vector2(-32, -26), "NUKE %.1fs" % nrem, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(1.0, 0.92, 0.35, 1.0))

func _draw_vfx(has_cull: bool, view_rect: Rect2) -> void:
	# Explosions, Orbital Laser Beams, and Nuclear Mushrooms
	for v in active_vfx:
		var pos: Vector2 = v["pos"]
		var rad := float(v["radius"])
		if has_cull and not view_rect.grow(rad + 48.0).has_point(pos):
			continue
		var dur := maxf(0.01, float(v.get("duration", 1.0)))
		var prog := clampf(1.0 - float(v["timer"]) / dur, 0.0, 1.0)
		match String(v.get("type", "explosion")):
			"laser":
				draw_line(pos - Vector2(0, 600), pos, Color(0.15, 0.85, 1.0, (1.0 - prog) * 0.42), 24.0 * (1.0 - prog * 0.45))
				draw_line(pos - Vector2(0, 600), pos, Color(0.45, 0.98, 1.0, 1.0 - prog), 10.0 * (1.0 - prog * 0.5))
				draw_line(pos - Vector2(0, 600), pos, Color(0.95, 1.0, 1.0, 1.0 - prog), 3.5)
				draw_circle(pos, rad * sin(prog * PI), v["color"])
				draw_arc(pos, rad * (0.4 + prog * 0.9), 0, TAU, 28, Color(0.75, 1.0, 1.0, (1.0 - prog) * 0.85), 2.5)
			"nuke":
				draw_arc(pos, rad * prog * 1.35, 0, TAU, 36, Color(1.0, 0.85, 0.3, 1.0 - prog), 5.5)
				draw_arc(pos, rad * prog * 0.95, 0, TAU, 32, Color(1.0, 0.45, 0.12, (1.0 - prog) * 0.8), 3.0)
				draw_circle(pos, rad * sin(prog * PI), v["color"])
				draw_circle(pos, rad * 0.55 * sin(prog * PI), Color(1.0, 0.96, 0.75, 1.0 - prog))
			_:
				draw_arc(pos, rad * prog * 1.40, 0, TAU, 24, Color(1.0, 0.82, 0.35, 1.0 - prog), 2.5)
				draw_circle(pos, rad * sin(prog * PI), Color(1.0, 0.45, 0.1, 0.72 * (1.0 - prog)))
				draw_circle(pos, rad * 0.52 * sin(prog * PI), Color(1.0, 0.95, 0.7, 0.85 * (1.0 - prog)))

func _draw_clouds(has_cull: bool, view_rect: Rect2, draw_shadows: bool) -> void:
	# Drifting cloud formations (affecting only aerial units). Weather in
	# unexplored territory must not reveal the map through the fog overlay.
	var weather_known := not GameManager.fog_enabled or fog == null
	for cl in GameManager.active_clouds:
		var cpos: Vector2 = cl["pos"]
		var rad := float(cl.get("radius", 90.0))
		if has_cull and not view_rect.grow(rad + 24.0).has_point(cpos):
			continue
		if not weather_known:
			var cx := int(cpos.x / TILE_SIZE)
			var cy := int(cpos.y / TILE_SIZE)
			if not fog.is_visible(cx, cy) and not fog.is_explored(cx, cy):
				continue
		var calpha := float(cl.get("alpha", 0.32))
		# Soft altitude-offset ground shadow + layered sunlit cloud canopy
		if draw_shadows:
			draw_circle(cpos + Vector2(18, 22), rad * 0.84, Color(0.02, 0.04, 0.07, calpha * 0.34))
			draw_circle(cpos + Vector2(18 - rad * 0.30, 22 + rad * 0.10), rad * 0.54, Color(0.02, 0.04, 0.07, calpha * 0.28))
		draw_circle(cpos + Vector2(3, 5), rad * 0.78, Color(0.76, 0.82, 0.90, calpha * 0.72))
		draw_circle(cpos, rad * 0.76, Color(0.94, 0.97, 1.0, calpha))
		draw_circle(cpos + Vector2(-rad * 0.35, rad * 0.12), rad * 0.56, Color(0.92, 0.96, 1.0, calpha * 0.92))
		draw_circle(cpos + Vector2(rad * 0.36, -rad * 0.10), rad * 0.58, Color(0.96, 0.98, 1.0, calpha * 0.92))
		draw_circle(cpos + Vector2(-rad * 0.12, -rad * 0.24), rad * 0.50, Color(1.0, 1.0, 1.0, calpha * 0.96))

func _draw_placement_ghost() -> void:
	# Interactive placement ghost & tactical cursor/pings
	if not pending_build_id.is_empty() and map_data != null:
		var mpos := _world_mouse_pos(get_viewport().get_mouse_position())
		var bs := GameManager.registry.get_building(pending_build_id)
		var fp := bs.footprint if bs != null else Vector2i(2, 2)
		var origin := _building_origin(mpos, fp)
		var ok := Placement.can_place_building(map_data, pending_build_id, fp, origin, occupied_tiles)
		var gcol := Color(0.2, 1.0, 0.35, 0.45) if ok else Color(1.0, 0.2, 0.2, 0.45)
		draw_rect(Rect2(float(origin.x) * TILE_SIZE, float(origin.y) * TILE_SIZE, float(fp.x) * TILE_SIZE, float(fp.y) * TILE_SIZE), gcol, true)
	if not pending_target_action.is_empty():
		var tpos := _world_mouse_pos(get_viewport().get_mouse_position())
		var r_sz := 95.0 if pending_target_action == "laser" else 180.0
		var ring_col := Color(1.0, 0.3, 0.2, 0.85)
		if pending_target_action == "sonar_buoy":
			r_sz = SonarBuoy.RADIUS_PX
			ring_col = Color(0.25, 0.85, 1.0, 0.85)
		elif pending_target_action == "patrol":
			r_sz = 28.0
			ring_col = Color(0.35, 0.95, 0.55, 0.85)
		elif pending_target_action == "guard":
			r_sz = 240.0
			ring_col = Color(0.95, 0.82, 0.25, 0.85)
		draw_arc(tpos, r_sz, 0, TAU, 32, ring_col, 2.5)
	for ping in tactical_pings:
		var ppos: Vector2 = ping["pos"]
		var pt := float(ping["timer"])
		draw_arc(ppos, 18.0 + (4.0 - pt) * 8.0, 0, TAU, 20, Color(0.2, 0.95, 1.0, clampf(pt * 0.25, 0.0, 1.0)), 2.5)

func _update_fog() -> void:
	if fog == null:
		return
	var team := GameManager.local_team
	if not GameManager.fog_enabled:
		fog_sprite.visible = false
		for u in units_container.get_children():
			if is_instance_valid(u):
				u.visible = true
		for b in get_tree().get_nodes_in_group("buildings"):
			if is_instance_valid(b):
				b.visible = true
		return
	fog_sprite.visible = true
	fog.reset_visibility()
	for u in units_container.get_children():
		if is_instance_valid(u) and GameManager.is_allied(team, u.team):
			var tx := int(u.global_position.x / TILE_SIZE)
			var ty := int(u.global_position.y / TILE_SIZE)
			var sight_tiles := 8
			if u.has_method("effective_sight"):
				sight_tiles = maxi(1, int(float(u.effective_sight()) / TILE_SIZE))
			elif u.stats:
				sight_tiles = maxi(1, int(u.stats.sight / TILE_SIZE))
			fog.mark_visible(tx, ty, sight_tiles)
	for b in get_tree().get_nodes_in_group("buildings"):
		if is_instance_valid(b) and GameManager.is_allied(team, b.team):
			var tx := int(b.global_position.x / TILE_SIZE)
			var ty := int(b.global_position.y / TILE_SIZE)
			# Most structures see 5 tiles. Radar buildings (including sapper
			# missile towers) sweep only their powered, limited range.
			var range_px := _building_vision_px(b, team)
			if range_px > 0.0:
				fog.mark_visible(tx, ty, maxi(1, ceili(range_px / TILE_SIZE)))
	_fog_pixels = UnitVisual.fog_rgba_bytes(fog, _fog_pixels)
	fog_image.set_data(fog.width, fog.height, false, Image.FORMAT_RGBA8, _fog_pixels)
	fog_texture.update(fog_image)
	for u in units_container.get_children():
		if is_instance_valid(u):
			u.visible = _node_visible_to_team(team, u, fog)
	for b in get_tree().get_nodes_in_group("buildings"):
		if is_instance_valid(b):
			b.visible = _node_visible_to_team(team, b, fog)

func _update_terrain_image() -> void:
	if map_data == null:
		return
	terrain_image = UnitVisual.build_terrain_map_image(map_data, terrain_ppt)
	if terrain_texture != null and terrain_texture.get_width() == terrain_image.get_width() \
			and terrain_texture.get_height() == terrain_image.get_height():
		terrain_texture.update(terrain_image)
	else:
		terrain_texture = ImageTexture.create_from_image(terrain_image)
		if terrain_sprite != null:
			terrain_sprite.texture = terrain_texture
	if terrain_sprite != null:
		terrain_sprite.scale = Vector2(TILE_SIZE / float(terrain_ppt), TILE_SIZE / float(terrain_ppt))
	_rebuild_forest_decorations()

func _rebuild_forest_decorations() -> void:
	forest_decorations.clear()
	if map_data == null:
		return
	for ty in range(2, map_data.height - 2):
		for tx in range(2, map_data.width - 2):
			if map_data.get_terrain(tx, ty) == MapData.Terrain.FOREST:
				var h := ((tx * 374761393) ^ (ty * 668265263)) & 255
				if (h % 4) == 0:
					var wpos := Vector2(float(tx * 16 + 4 + (h % 8)), float(ty * 16 + 4 + ((h >> 3) % 8)))
					forest_decorations.append({
						"pos": wpos,
						"kind": "tree" if (h % 2 == 0) else "shrub",
						"radius": 7.6 if (h % 2 == 0) else 4.8,
						"shade": float(h % 10) * 0.015,
					})
	_rebuild_forest_multimesh()

## Batch-render every tree AND shrub canopy in one GPU MultiMesh draw call
## using a cached shaded circular canopy texture (zero per-shrub _draw loops).
func _rebuild_forest_multimesh() -> void:
	if forest_multimesh == null:
		forest_multimesh = MultiMeshInstance2D.new()
		forest_multimesh.name = "ForestMultiMesh"
		forest_multimesh.z_index = -4
		forest_multimesh.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
		add_child(forest_multimesh)
	forest_multimesh.texture = UnitVisual.get_canopy_texture(32)
	var density := clampf(float(UnitVisual.graphics_profile(String(SettingsManager.graphics_quality())).get("foliage_density", 1.0)), 0.25, 1.0)
	var items: Array = []
	for i in range(forest_decorations.size()):
		if density < 1.0 and ((i * 73) % 100) >= int(round(density * 100.0)):
			continue
		items.append(forest_decorations[i])
	var quad := QuadMesh.new()
	quad.size = Vector2(2.0, 2.0)
	var mm := MultiMesh.new()
	mm.mesh = quad
	mm.transform_format = MultiMesh.TRANSFORM_2D
	mm.use_colors = true
	mm.instance_count = items.size()
	for i in range(items.size()):
		var dec: Dictionary = items[i]
		var radius := float(dec.get("radius", 7.6))
		var shade := float(dec.get("shade", 0.0))
		var is_tree := String(dec.get("kind", "tree")) == "tree"
		var xform := Transform2D().scaled(Vector2(radius, radius))
		xform.origin = dec["pos"]
		mm.set_instance_transform_2d(i, xform)
		var tint := Color(0.26 + shade, 0.62 + shade, 0.28 + shade, 0.96) if is_tree \
			else Color(0.34 + shade, 0.72 + shade, 0.32 + shade, 0.90)
		mm.set_instance_color(i, tint)
	forest_multimesh.multimesh = mm

func _update_wildlife(delta: float) -> void:
	var threats: Array = []
	for u in units_container.get_children():
		if is_instance_valid(u) and not u.is_exploding:
			threats.append(u.global_position)
	for i in range(wildlife_herd.size() - 1, -1, -1):
		var cr: Dictionary = wildlife_herd[i]
		WildlifeRef.step_critter(cr, map_data, threats, delta, int(elapsed_time * 10.0) + i)
		if not bool(cr.get("alive", true)) and float(cr.get("death_timer", 0.0)) <= 0.0:
			wildlife_herd.remove_at(i)

func _draw_wildlife_critter(cr: Dictionary) -> void:
	var cpos: Vector2 = cr["pos"]
	var tx := clampi(int(cpos.x / TILE_SIZE), 0, 127)
	var ty := clampi(int(cpos.y / TILE_SIZE), 0, 127)
	if fog != null and not fog.is_visible(tx, ty):
		return
	var alive := bool(cr.get("alive", true))
	var kind := int(cr.get("kind", WildlifeRef.Kind.DEER))
	var vel: Vector2 = cr.get("vel", Vector2.RIGHT)
	var dir := vel.normalized() if vel.length_squared() > 0.01 else Vector2.RIGHT
	var perp := Vector2(-dir.y, dir.x)
	var phase := float(cr.get("anim_phase", 0.0))

	if not alive:
		var alpha := clampf(float(cr.get("death_timer", 0.0)), 0.0, 1.0)
		draw_circle(cpos, 4.2, Color(0.55, 0.14, 0.12, alpha))
		return

	match kind:
		WildlifeRef.Kind.BIRD:
			var flap := sin(phase * 1.8) * 4.5
			draw_circle(cpos + Vector2(6, 10), 2.4, Color(0, 0, 0, 0.24))
			var wing_l := cpos - dir * 2.0 + perp * (6.2 + flap * 0.4)
			var wing_r := cpos - dir * 2.0 - perp * (6.2 + flap * 0.4)
			draw_line(wing_l, cpos + dir * 2.5, Color(0.95, 0.96, 0.98, 0.95), 1.8)
			draw_line(wing_r, cpos + dir * 2.5, Color(0.95, 0.96, 0.98, 0.95), 1.8)
		WildlifeRef.Kind.DOLPHIN:
			var breach := sin(phase) * 2.0
			draw_arc(cpos, 6.0 + absf(breach), 0, TAU, 16, Color(0.75, 0.95, 1.0, 0.45), 1.2)
			draw_line(cpos - dir * 6.0, cpos + dir * 6.0, Color(0.45, 0.78, 0.92, 0.95), 3.2)
			draw_circle(cpos + dir * 2.0, 2.2, Color(0.32, 0.62, 0.80, 1.0))
		WildlifeRef.Kind.SQUID:
			var pulse := sin(phase * 1.3) * 1.8
			draw_circle(cpos + dir * 3.0, 3.8, Color(0.88, 0.42, 0.58, 0.92))
			for t_i in [-1.0, 0.0, 1.0]:
				var t_end: Vector2 = cpos - dir * (6.5 + pulse) + perp * (float(t_i) * 2.5)
				draw_line(cpos, t_end, Color(0.92, 0.55, 0.68, 0.85), 1.3)
		_:
			var stride := sin(phase * 1.5) * 1.5
			draw_circle(cpos + Vector2(1, 2), 3.2, Color(0, 0, 0, 0.28))
			draw_line(cpos - dir * 4.2, cpos + dir * 4.0, Color(0.68, 0.48, 0.28, 0.96), 3.0)
			draw_circle(cpos + dir * (4.8 + stride * 0.3), 2.2, Color(0.78, 0.58, 0.35, 1.0))
			draw_circle(cpos - dir * 4.8, 1.3, Color(0.95, 0.92, 0.85, 0.95))

func _capture_screenshot() -> void:
	var img := get_viewport().get_texture().get_image()
	if img == null:
		return
	var dir_path := "user://screenshots"
	DirAccess.make_dir_recursive_absolute(dir_path)
	var path := "%s/screenshot_%d.png" % [dir_path, int(Time.get_unix_time_from_system())]
	var err := img.save_png(path)
	if err == OK and is_instance_valid(status_label):
		status_label.text = "Screenshot saved: %s" % path
