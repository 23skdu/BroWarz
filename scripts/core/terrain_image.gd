# scripts/core/terrain_image.gd
class_name TerrainImage
extends RefCounted

## Terrain map-image rasterization extracted from unit_visual.gd:
## per-terrain base colors and the detailed px-per-tile terrain
## painter (shorelines, biome detail, roads/urban detail). Pure
## statics over MapData.

static func terrain_base_color(terrain: int, variation: float = 0.0) -> Color:
	var c := Color(0.28, 0.44, 0.23, 1.0)
	match terrain:
		MapData.Terrain.PLAINS:
			c = Color(0.30, 0.47, 0.24, 1.0)
		MapData.Terrain.FOREST:
			c = Color(0.16, 0.34, 0.16, 1.0)
		MapData.Terrain.SWAMP:
			c = Color(0.23, 0.32, 0.21, 1.0)
		MapData.Terrain.RIVER:
			c = Color(0.14, 0.39, 0.62, 1.0)
		MapData.Terrain.SEA:
			c = Color(0.08, 0.26, 0.48, 1.0)
		MapData.Terrain.MOUNTAIN:
			c = Color(0.43, 0.42, 0.40, 1.0)
		MapData.Terrain.URBAN:
			c = Color(0.37, 0.37, 0.40, 1.0)
		MapData.Terrain.ROAD:
			c = Color(0.50, 0.47, 0.40, 1.0)
		MapData.Terrain.BRIDGE:
			c = Color(0.56, 0.47, 0.33, 1.0)
		MapData.Terrain.WASTELAND:
			c = Color(0.33, 0.23, 0.17, 1.0)
		MapData.Terrain.DESERT:
			c = Color(0.76, 0.65, 0.38, 1.0)
		MapData.Terrain.HILLS:
			c = Color(0.45, 0.50, 0.28, 1.0)
	if variation >= 0.0:
		return c.lightened(clampf(variation * 0.08, 0.0, 0.11))
	return c.darkened(clampf(-variation * 0.08, 0.0, 0.11))

static func _is_water_tile(t: int) -> bool:
	return t == MapData.Terrain.SEA or t == MapData.Terrain.RIVER

static func _set_rgba(bytes: PackedByteArray, w: int, x: int, y: int, r: int, g: int, b: int, a: int = 255) -> void:
	var idx := (y * w + x) * 4
	bytes[idx] = clampi(r, 0, 255)
	bytes[idx + 1] = clampi(g, 0, 255)
	bytes[idx + 2] = clampi(b, 0, 255)
	bytes[idx + 3] = clampi(a, 0, 255)

static func build_terrain_map_image(map: MapData, px_per_tile: int = 4) -> Image:
	var ppt := maxi(2, px_per_tile)
	var mw := map.width
	var mh := map.height
	var img_w := mw * ppt
	var img_h := mh * ppt
	var bytes := PackedByteArray()
	bytes.resize(img_w * img_h * 4)
	var tiles := map.tiles

	for ty in range(mh):
		var row_off := ty * mw
		for tx in range(mw):
			var t := int(tiles[row_off + tx])
			var hash_v := ((tx * 73856093) ^ (ty * 19349663)) & 255
			var h_noise := float(hash_v) / 127.5 - 1.0
			var base_c := terrain_base_color(t, h_noise)
			var br := int(round(base_c.r * 255.0))
			var bg := int(round(base_c.g * 255.0))
			var bb := int(round(base_c.b * 255.0))
			var bx := tx * ppt
			var by := ty * ppt

			# Fill tile base block with subtle per-subpixel micro-variation.
			for py in range(ppt):
				var wy := by + py
				var line_idx := (wy * img_w + bx) * 4
				for px in range(ppt):
					var grain := (((tx * 31 + px * 17) ^ (ty * 47 + py * 29)) & 7) - 3
					bytes[line_idx] = clampi(br + grain, 0, 255)
					bytes[line_idx + 1] = clampi(bg + grain, 0, 255)
					bytes[line_idx + 2] = clampi(bb + grain, 0, 255)
					bytes[line_idx + 3] = 255
					line_idx += 4

			if ppt < 4:
				continue

			# Biome-specific crisp detail + neighbor-aware shorelines & road lines.
			match t:
				MapData.Terrain.SEA, MapData.Terrain.RIVER:
					var land_n := ty > 0 and not _is_water_tile(int(tiles[row_off - mw + tx]))
					var land_s := ty < mh - 1 and not _is_water_tile(int(tiles[row_off + mw + tx]))
					var land_w := tx > 0 and not _is_water_tile(int(tiles[row_off + tx - 1]))
					var land_e := tx < mw - 1 and not _is_water_tile(int(tiles[row_off + tx + 1]))
					if land_n or land_s or land_w or land_e:
						# Shallow turquoise shelf + bright coastal surf rim
						for py in range(ppt):
							for px in range(ppt):
								var on_edge := (land_n and py == 0) or (land_s and py == ppt - 1) \
									or (land_w and px == 0) or (land_e and px == ppt - 1)
								var near_edge := (land_n and py == 1) or (land_s and py == ppt - 2) \
									or (land_w and px == 1) or (land_e and px == ppt - 2)
								if on_edge:
									_set_rgba(bytes, img_w, bx + px, by + py, 198, 232, 244)
								elif near_edge:
									_set_rgba(bytes, img_w, bx + px, by + py, br + 36, bg + 46, bb + 34)
					elif ((tx + ty) % 3) == 0:
						var wy_off := 1 + (hash_v % maxi(1, ppt - 2))
						_set_rgba(bytes, img_w, bx + 1, by + wy_off, br + 38, bg + 46, bb + 52)
						if ppt >= 6:
							_set_rgba(bytes, img_w, bx + 2, by + wy_off, br + 46, bg + 54, bb + 60)
							_set_rgba(bytes, img_w, bx + 3, by + wy_off, br + 28, bg + 36, bb + 44)
				MapData.Terrain.FOREST:
					# Dappled moss understory + shaded canopy specks
					_set_rgba(bytes, img_w, bx + 1, by + 1, 58, 126, 54)
					_set_rgba(bytes, img_w, bx + 2, by + 1, 22, 58, 25)
					_set_rgba(bytes, img_w, bx + 1, by + 2, 22, 58, 25)
					if ppt >= 6:
						_set_rgba(bytes, img_w, bx + ppt - 2, by + ppt - 2, 20, 52, 22)
						_set_rgba(bytes, img_w, bx + ppt - 3, by + ppt - 3, 64, 134, 58)
						if (hash_v & 1) == 0:
							_set_rgba(bytes, img_w, bx + 3, by + ppt - 2, 46, 108, 44)
				MapData.Terrain.MOUNTAIN:
					# NW sunlit rocky crags, snow peak crest & dark SE cliff shadow
					var mid := ppt >> 1
					for py in range(ppt):
						for px in range(ppt):
							var diag := px + py
							if diag < ppt - 1:
								_set_rgba(bytes, img_w, bx + px, by + py, br + 34, bg + 34, bb + 32)
							elif diag > ppt:
								_set_rgba(bytes, img_w, bx + px, by + py, br - 36, bg - 36, bb - 34)
					_set_rgba(bytes, img_w, bx + mid, by + mid - 1, 212, 216, 222)
					_set_rgba(bytes, img_w, bx + mid - 1, by + mid, 198, 202, 208)
					if ppt >= 6:
						_set_rgba(bytes, img_w, bx + mid, by + mid, 226, 230, 236)
				MapData.Terrain.HILLS:
					# Rolling elevation highlight (NW) & soft shadow contour (SE)
					for px in range(1, ppt - 1):
						_set_rgba(bytes, img_w, bx + px, by + 1, br + 28, bg + 30, bb + 18)
						_set_rgba(bytes, img_w, bx + px, by + ppt - 2, br - 24, bg - 24, bb - 16)
					if ppt >= 6:
						_set_rgba(bytes, img_w, bx + 2, by + 2, br + 34, bg + 36, bb + 22)
						_set_rgba(bytes, img_w, bx + 3, by + 2, br + 26, bg + 28, bb + 18)
				MapData.Terrain.URBAN:
					# Concrete grid avenues + shaded rooftop structures + lit windows
					for py in range(ppt):
						_set_rgba(bytes, img_w, bx, by + py, br - 26, bg - 26, bb - 24)
					for px in range(ppt):
						_set_rgba(bytes, img_w, bx + px, by, br - 26, bg - 26, bb - 24)
					for py in range(1, ppt - 1):
						for px in range(1, ppt - 1):
							var roof := 24 if (px == 1 or py == 1) else (8 if (px < ppt - 2 and py < ppt - 2) else -18)
							_set_rgba(bytes, img_w, bx + px, by + py, br + roof, bg + roof, bb + roof + 4)
					if ppt >= 6 and (hash_v % 3) == 0:
						_set_rgba(bytes, img_w, bx + 2, by + 2, 228, 240, 250)
						_set_rgba(bytes, img_w, bx + ppt - 3, by + 2, 244, 214, 130)
				MapData.Terrain.ROAD:
					# Asphalt curbs + dashed yellow-white center stripe
					var mid := ppt >> 1
					var conn_v := (ty > 0 and int(tiles[row_off - mw + tx]) in [MapData.Terrain.ROAD, MapData.Terrain.BRIDGE]) \
						or (ty < mh - 1 and int(tiles[row_off + mw + tx]) in [MapData.Terrain.ROAD, MapData.Terrain.BRIDGE])
					for i in range(ppt):
						if conn_v:
							_set_rgba(bytes, img_w, bx, by + i, br - 24, bg - 22, bb - 18)
							_set_rgba(bytes, img_w, bx + ppt - 1, by + i, br - 24, bg - 22, bb - 18)
							if (i % 3) != 0:
								_set_rgba(bytes, img_w, bx + mid, by + i, 214, 200, 146)
						else:
							_set_rgba(bytes, img_w, bx + i, by, br - 24, bg - 22, bb - 18)
							_set_rgba(bytes, img_w, bx + i, by + ppt - 1, br - 24, bg - 22, bb - 18)
							if (i % 3) != 0:
								_set_rgba(bytes, img_w, bx + i, by + mid, 214, 200, 146)
				MapData.Terrain.BRIDGE:
					# Steel girders on top/bottom + plank seams
					for px in range(ppt):
						_set_rgba(bytes, img_w, bx + px, by, 178, 184, 194)
						_set_rgba(bytes, img_w, bx + px, by + ppt - 1, 120, 126, 136)
						if (px % 2) == 0:
							for py in range(1, ppt - 1):
								_set_rgba(bytes, img_w, bx + px, by + py, br - 16, bg - 14, bb - 12)
				MapData.Terrain.SWAMP:
					# Murky bog pools + dark reed tufts
					_set_rgba(bytes, img_w, bx + 1, by + 2, 34, 68, 56)
					_set_rgba(bytes, img_w, bx + 2, by + 2, 38, 76, 62)
					if ppt >= 6:
						_set_rgba(bytes, img_w, bx + 2, by + 3, 28, 60, 50)
						_set_rgba(bytes, img_w, bx + ppt - 2, by + 1, 32, 62, 26)
						_set_rgba(bytes, img_w, bx + ppt - 3, by + 2, 46, 84, 34)
				MapData.Terrain.DESERT:
					# Wind-swept sand dune ripples
					for i in range(1, ppt - 1):
						if ((tx + ty + i) & 1) == 0:
							_set_rgba(bytes, img_w, bx + i, by + ((i + 1) % ppt), br + 22, bg + 18, bb + 12)
							if ppt >= 6:
								_set_rgba(bytes, img_w, bx + i, by + ((i + 2) % ppt), br - 18, bg - 16, bb - 12)
				MapData.Terrain.WASTELAND:
					# Scorched cracked crust + radioactive amber/green fissure
					var mid := ppt >> 1
					for i in range(1, ppt - 1):
						_set_rgba(bytes, img_w, bx + i, by + mid, 36, 26, 20)
					if (hash_v % 3) == 0:
						_set_rgba(bytes, img_w, bx + mid, by + mid, 140, 186, 64)
				_: # PLAINS
					if (hash_v % 3) == 0:
						_set_rgba(bytes, img_w, bx + 1, by + 2, br + 16, bg + 22, bb + 10)
						if ppt >= 6:
							_set_rgba(bytes, img_w, bx + ppt - 2, by + 1, br - 12, bg - 10, bb - 8)
	return Image.create_from_data(img_w, img_h, false, Image.FORMAT_RGBA8, bytes)
