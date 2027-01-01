# scripts/game/terrain_setup.gd
class_name TerrainSetup
extends RefCounted

## Terrain/map presentation setup extracted from game.gd: map
## generation, terrain sprite + water shader, unit LOD multimesh,
## terrain-image refresh, forest decoration/multimesh rebuilds and
## graphics-quality refresh. Statics take the owning game scene
## (duck-typed).

const TILE_SIZE: float = 16.0
const TERRAIN_PPT: int = 8

static func setup_terrain_sprite(game) -> void:
	game.terrain_ppt = int(UnitVisual.graphics_profile(String(SettingsManager.graphics_quality())).get("terrain_ppt", TERRAIN_PPT))
	game.terrain_image = UnitVisual.build_terrain_map_image(game.map_data, game.terrain_ppt)
	game.terrain_texture = ImageTexture.create_from_image(game.terrain_image)
	game.terrain_sprite = Sprite2D.new()
	game.terrain_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	game.terrain_sprite.texture = game.terrain_texture
	game.terrain_sprite.scale = Vector2(TILE_SIZE / float(game.terrain_ppt), TILE_SIZE / float(game.terrain_ppt))
	game.terrain_sprite.centered = false
	game.terrain_sprite.z_index = -5
	var water_shader := Shader.new()
	water_shader.code = UnitVisual.water_shimmer_shader_code()
	game.terrain_shader_mat = ShaderMaterial.new()
	game.terrain_shader_mat.shader = water_shader
	game.terrain_sprite.material = game.terrain_shader_mat
	apply_terrain_shader_uniforms(game)
	game.add_child(game.terrain_sprite)



static func generate_map(game, map_type: int = 2) -> void:
	# Only an explicitly supplied custom map may override generated terrain.
	# No silent disk fallback: that let an old editor session leak into matches.
	if map_type == 3 and GameManager.current_map != null:
		var authored: MapData = GameManager.current_map.duplicate(true)
		var check: Dictionary = MapData.validate_map(authored)
		if bool(check.get("ok", false)):
			game.map_data = authored
			return
		if is_instance_valid(game.status_label):
			game.status_label.text = "Custom map invalid (%s); using Forest." % str(check.get("reason", "unknown error"))
	var gen := TerrainGenerator.generate_forest(128, 128, GameManager.match_seed)
	match map_type:
		0:
			gen = TerrainGenerator.generate_desert(128, 128, GameManager.match_seed)
		1:
			gen = TerrainGenerator.generate_islands(128, 128, GameManager.match_seed)
		_:
			gen = TerrainGenerator.generate_forest(128, 128, GameManager.match_seed)
	game.map_data = gen

static func apply_terrain_shader_uniforms(game) -> void:
	if game.terrain_shader_mat == null:
		return
	var profile: Dictionary = UnitVisual.graphics_profile(String(SettingsManager.graphics_quality()))
	var reduced: bool = bool(SettingsManager.reduced_motion())
	var shimmer := 0.0 if reduced else float(profile.get("water_shimmer", 0.08))
	game.terrain_shader_mat.set_shader_parameter("u_shimmer_strength", shimmer)
	var cloud_tint := Vector3(0.97, 0.99, 1.02) if not GameManager.active_clouds.is_empty() else Vector3(1.0, 1.0, 1.0)
	game.terrain_shader_mat.set_shader_parameter("u_weather_tint", cloud_tint)

static func setup_unit_lod_multimesh(game) -> void:
	if game.unit_lod_multimesh != null:
		return
	game.unit_lod_multimesh = MultiMeshInstance2D.new()
	game.unit_lod_multimesh.name = "UnitLodMultiMesh"
	game.unit_lod_multimesh.z_index = 2
	game.unit_lod_multimesh.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	game.unit_lod_multimesh.texture = UnitVisual.get_unit_lod_texture(UnitVisual.LOD_ICON_SIZE)
	var quad := QuadMesh.new()
	quad.size = Vector2(20.0, 20.0)
	var mm := MultiMesh.new()
	mm.mesh = quad
	mm.transform_format = MultiMesh.TRANSFORM_2D
	mm.use_colors = true
	mm.instance_count = 0
	game.unit_lod_multimesh.multimesh = mm
	game.unit_lod_multimesh.visible = false
	game.add_child(game.unit_lod_multimesh)

static func refresh_graphics_quality(game) -> void:
	var profile: Dictionary = UnitVisual.graphics_profile(String(SettingsManager.graphics_quality()))
	var next_ppt := int(profile.get("terrain_ppt", TERRAIN_PPT))
	if next_ppt != game.terrain_ppt:
		game.terrain_ppt = next_ppt
		update_terrain_image(game)
	else:
		rebuild_forest_multimesh(game)
	apply_terrain_shader_uniforms(game)
	var tree: SceneTree = game.get_tree()
	if tree != null:
		tree.call_group("units", "queue_redraw")
		tree.call_group("buildings", "queue_redraw")
	game.queue_redraw()

static func update_terrain_image(game) -> void:
	if game.map_data == null:
		return
	game.terrain_image = UnitVisual.build_terrain_map_image(game.map_data, game.terrain_ppt)
	if game.terrain_texture != null and game.terrain_texture.get_width() == game.terrain_image.get_width() \
			and game.terrain_texture.get_height() == game.terrain_image.get_height():
		game.terrain_texture.update(game.terrain_image)
	else:
		game.terrain_texture = ImageTexture.create_from_image(game.terrain_image)
		if game.terrain_sprite != null:
			game.terrain_sprite.texture = game.terrain_texture
	if game.terrain_sprite != null:
		game.terrain_sprite.scale = Vector2(TILE_SIZE / float(game.terrain_ppt), TILE_SIZE / float(game.terrain_ppt))
	rebuild_forest_decorations(game)

static func rebuild_forest_decorations(game) -> void:
	game.forest_decorations.clear()
	if game.map_data == null:
		return
	for ty in range(2, game.map_data.height - 2):
		for tx in range(2, game.map_data.width - 2):
			if game.map_data.get_terrain(tx, ty) == MapData.Terrain.FOREST:
				var h := ((tx * 374761393) ^ (ty * 668265263)) & 255
				if (h % 4) == 0:
					var wpos := Vector2(float(tx * 16 + 4 + (h % 8)), float(ty * 16 + 4 + ((h >> 3) % 8)))
					game.forest_decorations.append({
						"pos": wpos,
						"kind": "tree" if (h % 2 == 0) else "shrub",
						"radius": 7.6 if (h % 2 == 0) else 4.8,
						"shade": float(h % 10) * 0.015,
					})
	rebuild_forest_multimesh(game)

## Batch-render every tree AND shrub canopy in one GPU MultiMesh draw call
## using a cached shaded circular canopy texture (zero per-shrub _draw loops).
static func rebuild_forest_multimesh(game) -> void:
	if game.forest_multimesh == null:
		game.forest_multimesh = MultiMeshInstance2D.new()
		game.forest_multimesh.name = "ForestMultiMesh"
		game.forest_multimesh.z_index = -4
		game.forest_multimesh.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
		game.add_child(game.forest_multimesh)
	game.forest_multimesh.texture = UnitVisual.get_canopy_texture(32)
	var density := clampf(float(UnitVisual.graphics_profile(String(SettingsManager.graphics_quality())).get("foliage_density", 1.0)), 0.25, 1.0)
	var items: Array = []
	for i in range(game.forest_decorations.size()):
		if density < 1.0 and ((i * 73) % 100) >= int(round(density * 100.0)):
			continue
		items.append(game.forest_decorations[i])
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
	game.forest_multimesh.multimesh = mm
