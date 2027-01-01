# scripts/game/scene_lifecycle.gd
class_name SceneLifecycle
extends RefCounted

## Match-scene lifecycle extracted from game.gd _ready/_exit_tree:
## scene construction (terrain/fog/camera/HUD/economies/spawns,
## signal wiring) and teardown (signal disconnects, autoload sink
## clearing, per-match state reset). Statics take the owning game
## scene (duck-typed).

const TILE_SIZE: float = 16.0
const WildlifeRef := preload("res://scripts/core/wildlife.gd")
const TerrainSetupRef := preload("res://scripts/game/terrain_setup.gd")



static func ready(game) -> void:
	game.add_to_group("game_scenes")
	if GameManager.registry.units.is_empty():
		GameManager.registry.populate_defaults()
	game.map_data = MapData.new(128, 128)
	game._generate_map(GameManager.map_type)
	game.replay_log.seed = GameManager.match_seed
	game.replay_log.map_name = game.map_data.name
	TerrainSetupRef.setup_terrain_sprite(game)
	game._setup_unit_lod_multimesh()
	game._init_particle_pool()
	game._rebuild_forest_decorations()
	game._spawn_resource_deposits()
	game.wildlife_herd = WildlifeRef.spawn_ambient_herd(game.map_data, GameManager.match_seed, 10)
	GameManager.active_clouds = Cover.spawn_clouds(float(game.map_data.width) * TILE_SIZE, float(game.map_data.height) * TILE_SIZE, GameManager.match_seed, 8)
	game.fog = FogOfWar.new(game.map_data.width, game.map_data.height, game.map_data)
	game.fog_image = Image.create(game.map_data.width, game.map_data.height, false, Image.FORMAT_RGBA8)
	game.fog_texture = ImageTexture.create_from_image(game.fog_image)
	game.fog_sprite = Sprite2D.new()
	game.fog_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	game.fog_sprite.texture = game.fog_texture
	game.fog_sprite.scale = Vector2(TILE_SIZE, TILE_SIZE)
	game.fog_sprite.centered = false
	game.fog_sprite.z_index = 10
	game.add_child(game.fog_sprite)
	game.camera = game.get_node("Camera2D")
	game._apply_camera_bounds()
	if game.get_viewport() != null and not game.get_viewport().size_changed.is_connected(Callable(game, "_on_viewport_resized")):
		game.get_viewport().size_changed.connect(Callable(game, "_on_viewport_resized"))
	# Final position follows the resolved player HQ in game._spawn_starting_bases().
	game.camera.position = game._clamp_camera(Vector2(360, 300))
	game._setup_hud()
	game._init_economies()
	game._init_match_stats()
	game._stats_recording = false
	game._spawn_starting_bases()
	game._stats_recording = true
	game._init_team_fogs()
	game._update_fog()
	GameManager.start_match(game.map_data)
	NetworkManager.attach_game(game)
	if not NetworkManager.state_hash_received.is_connected(Callable(game, "_on_remote_state_hash")):
		NetworkManager.state_hash_received.connect(Callable(game, "_on_remote_state_hash"))
	if NetworkManager.has_signal("peer_ai_takeover") and not NetworkManager.is_connected("peer_ai_takeover", Callable(game, "_on_peer_ai_takeover")):
		NetworkManager.connect("peer_ai_takeover", Callable(game, "_on_peer_ai_takeover"))
	AudioManager.reset_bark_cooldowns()
	if not AudioManager.bark_subtitle.is_connected(Callable(game, "_on_bark_subtitle")):
		AudioManager.bark_subtitle.connect(Callable(game, "_on_bark_subtitle"))
	AudioManager.set_music("battle")

static func exit_tree(game) -> void:
	# Autoloads outlive the match scene. Drop the command sink and per-match
	# state here so a later session cannot observe a freed node or stale map.
	var viewport: Viewport = game.get_viewport()
	if viewport != null and viewport.size_changed.is_connected(Callable(game, "_on_viewport_resized")):
		viewport.size_changed.disconnect(Callable(game, "_on_viewport_resized"))
	if NetworkManager.state_hash_received.is_connected(Callable(game, "_on_remote_state_hash")):
		NetworkManager.state_hash_received.disconnect(Callable(game, "_on_remote_state_hash"))
	if NetworkManager.has_signal("peer_ai_takeover") and NetworkManager.is_connected("peer_ai_takeover", Callable(game, "_on_peer_ai_takeover")):
		NetworkManager.disconnect("peer_ai_takeover", Callable(game, "_on_peer_ai_takeover"))
	if AudioManager.bark_subtitle.is_connected(Callable(game, "_on_bark_subtitle")):
		AudioManager.bark_subtitle.disconnect(Callable(game, "_on_bark_subtitle"))
	if NetworkManager.game_node == game:
		NetworkManager.attach_game(null)
	GameManager.clear_match_state()
	UnitVisual.clear_shared_cache()
	BuildingVisual.clear_cache()
	game.team_fogs.clear()
	game._fog_pixels.clear()
	game.sonar_buoys.clear()
	game.sonar_cooldowns.clear()
	game.selected_units.clear()
	game.selected_building = null
	game.control_groups.clear()
	game.occupied_tiles.clear()
	game.resource_deposits.clear()
	game.team_unlocked_tech.clear()
	game.building_bonuses.clear()
	game.tactical_pings.clear()
	game.ai_retreat_until.clear()
	game.ai_order_until.clear()
	game.ai_states.clear()
	game.laser_cooldowns.clear()
	game.nuke_cooldowns.clear()
	game.spatial_unit_positions.clear()
	game.spatial_unit_nodes.clear()
	game.spatial_unit_grid.clear()
	game.active_vfx.clear()
	game.active_tracers.clear()
	game.scorch_marks.clear()
	game.pending_nukes.clear()
	game.particle_pool.clear()
	game.chat_messages.clear()
	game.surrender_votes.clear()
	game.match_stats.clear()
	game.live_replay = null
	game.live_replay_active = false
	game.forest_decorations.clear()
	game.wildlife_herd.clear()
	game.terrain_shader_mat = null
	game.unit_lod_multimesh = null
	game.formation_btn = null
	if game.chat_panel != null and is_instance_valid(game.chat_panel):
		if game.chat_panel.message_submitted.is_connected(Callable(game, "_on_chat_submitted")):
			game.chat_panel.message_submitted.disconnect(Callable(game, "_on_chat_submitted"))
		game.chat_panel = null
	game.chat_log = null
	game.chat_input = null
	game.chat_scope_btn = null
	if game.minimap != null and is_instance_valid(game.minimap):
		game.minimap.game = null
		if game.minimap.camera_requested.is_connected(Callable(game, "_on_minimap_camera")):
			game.minimap.camera_requested.disconnect(Callable(game, "_on_minimap_camera"))
		if game.minimap.move_requested.is_connected(Callable(game, "_on_minimap_order")):
			game.minimap.move_requested.disconnect(Callable(game, "_on_minimap_order"))
		if game.minimap.ping_requested.is_connected(Callable(game, "_on_minimap_ping")):
			game.minimap.ping_requested.disconnect(Callable(game, "_on_minimap_ping"))
	if game.building_inspector != null and is_instance_valid(game.building_inspector):
		if game.building_inspector.train_requested.is_connected(Callable(game, "_player_train_unit")):
			game.building_inspector.train_requested.disconnect(Callable(game, "_player_train_unit"))
		if game.building_inspector.cancel_queue_requested.is_connected(Callable(game, "_cancel_selected_building_queue")):
			game.building_inspector.cancel_queue_requested.disconnect(Callable(game, "_cancel_selected_building_queue"))
		if game.building_inspector.reset_rally_requested.is_connected(Callable(game, "_reset_selected_building_rally")):
			game.building_inspector.reset_rally_requested.disconnect(Callable(game, "_reset_selected_building_rally"))
		if game.building_inspector.demolish_requested.is_connected(Callable(game, "_demolish_selected_building")):
			game.building_inspector.demolish_requested.disconnect(Callable(game, "_demolish_selected_building"))
		game.building_inspector = null
	if game.unit_inspector != null and is_instance_valid(game.unit_inspector):
		if game.unit_inspector.stance_requested.is_connected(Callable(game, "_on_unit_stance_requested")):
			game.unit_inspector.stance_requested.disconnect(Callable(game, "_on_unit_stance_requested"))
		game.unit_inspector = null
	game.lockstep_dialog = null
