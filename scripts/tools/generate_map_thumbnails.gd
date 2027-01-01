extends SceneTree

# Terrain colors come from the canonical UnitVisual palette (the old
# local copy here had drifted and lacked DESERT/HILLS entirely).

func _init():
	DirAccess.make_dir_recursive_absolute("res://docs/map_thumbnails")
	var maps := {
		"desert": TerrainGenerator.generate_desert(128, 128, 1),
		"islands": TerrainGenerator.generate_islands(128, 128, 2),
		"forest": TerrainGenerator.generate_forest(128, 128, 3),
	}
	for name in maps.keys():
		var m: MapData = maps[name]
		var img := Image.create(m.width, m.height, false, Image.FORMAT_RGBA8)
		for y in range(m.height):
			for x in range(m.width):
				img.set_pixel(x, y, UnitVisual.terrain_base_color(m.get_terrain(x, y)))
		img.save_png("res://docs/map_thumbnails/%s.png" % name)
		print("saved ", name)
	quit()
