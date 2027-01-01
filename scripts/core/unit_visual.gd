# scripts/core/unit_visual.gd
class_name UnitVisual
extends RefCounted

# Procedural sprite animation state machine, 48x48 high-detail uniform faction-styled
# unit-type sprite generator, and high-resolution terrain + foliage helpers.

enum AnimState {IDLE = 0, MOVE = 1, FIRE = 2, HIT = 3, EXPLODE = 4}

const DEFAULT_SPRITE_SIZE: int = 48
const LOD_ICON_SIZE: int = 24
const SPATIAL_CELL_SIZE: float = 128.0

static var _shared_texture_cache: Dictionary = {} # "uid:uclass:state:frame:color_hex:size" -> ImageTexture
static var _canopy_texture_cache: ImageTexture = null
static var _unit_lod_texture_cache: ImageTexture = null

static func clear_shared_cache() -> void:
	_shared_texture_cache.clear()
	_canopy_texture_cache = null
	_unit_lod_texture_cache = null

static func shared_cache_size() -> int:
	return _shared_texture_cache.size()

## Render-budget profile keyed by SettingsManager.graphics_quality().
static func graphics_profile(quality: String) -> Dictionary:
	match quality.to_lower():
		"low":
			return {
				"terrain_ppt": 4,
				"shadows": false,
				"glow_tracers": false,
				"fog_interval": 0.16,
				"max_tracers": 64,
				"max_vfx": 32,
				"foliage_density": 0.5,
				"water_shimmer": 0.0,
				"max_particles": 48,
			}
		"medium":
			return {
				"terrain_ppt": 6,
				"shadows": true,
				"glow_tracers": true,
				"fog_interval": 0.12,
				"max_tracers": 120,
				"max_vfx": 60,
				"foliage_density": 0.8,
				"water_shimmer": 0.05,
				"max_particles": 100,
			}
		_:
			return {
				"terrain_ppt": 8,
				"shadows": true,
				"glow_tracers": true,
				"fog_interval": 0.10,
				"max_tracers": 180,
				"max_vfx": 90,
				"foliage_density": 1.0,
				"water_shimmer": 0.08,
				"max_particles": 160,
			}

## True when far camera zoom or high unit density should render units via GPU MultiMesh LOD icons.
static func should_batch_unit_lod(camera_zoom: float = 1.0, active_unit_count: int = 0) -> bool:
	return camera_zoom < 0.65 or active_unit_count >= 300

## Crisp tactical directional diamond-chevron icon texture shared by `unit_lod_multimesh`.
## Uses bright neutral shading so MultiMesh per-instance faction colors tint cleanly.
static func get_unit_lod_texture(size: int = LOD_ICON_SIZE) -> ImageTexture:
	if _unit_lod_texture_cache != null and _unit_lod_texture_cache.get_width() == size:
		return _unit_lod_texture_cache
	var s := maxi(16, size)
	var bytes := PackedByteArray()
	bytes.resize(s * s * 4)
	var half := float(s) * 0.5
	var inv_r := 1.0 / maxf(1.0, half - 1.5)
	for py in range(s):
		for px in range(s):
			var nx := (float(px) + 0.5 - half) * inv_r
			var ny := (float(py) + 0.5 - half) * inv_r
			# Forward-pointing tactical chevron/diamond oriented along +X
			var diamond := absf(nx) * 0.92 + absf(ny) * 1.12
			var tail_notch := nx < -0.22 and absf(ny) < 0.30
			var idx := (py * s + px) * 4
			if diamond <= 0.98 and not tail_notch:
				var border := diamond > 0.76
				var highlight := nx > 0.05 and absf(ny) < 0.35
				var shade := 0.35 if border else (1.18 if highlight else clampf(0.95 - ny * 0.22 + nx * 0.12, 0.68, 1.08))
				bytes[idx] = clampi(int(round(235.0 * shade)), 0, 255)
				bytes[idx + 1] = clampi(int(round(238.0 * shade)), 0, 255)
				bytes[idx + 2] = clampi(int(round(244.0 * shade)), 0, 255)
				bytes[idx + 3] = 248
			else:
				bytes[idx] = 0
				bytes[idx + 1] = 0
				bytes[idx + 2] = 0
				bytes[idx + 3] = 0
	var img := Image.create_from_data(s, s, false, Image.FORMAT_RGBA8, bytes)
	_unit_lod_texture_cache = ImageTexture.create_from_image(img)
	return _unit_lod_texture_cache

## Lightweight Compatibility/WebGL2-safe terrain shader for subtle animated water shimmer
## and atmospheric weather tinting. Set u_shimmer_strength = 0.0 on Low or Reduced Motion.
static func water_shimmer_shader_code() -> String:
	return """shader_type canvas_item;
uniform float u_shimmer_strength = 0.08;
uniform vec3 u_weather_tint = vec3(1.0, 1.0, 1.0);
void fragment() {
	vec4 tex = texture(TEXTURE, UV);
	float water_mask = step(tex.r + 0.10, tex.b) * step(tex.g + 0.03, tex.b);
	if (u_shimmer_strength > 0.001 && water_mask > 0.5) {
		float w1 = sin(UV.x * 190.0 + TIME * 1.65 + UV.y * 42.0);
		float w2 = cos(UV.y * 165.0 - TIME * 1.35 + UV.x * 36.0);
		float shimmer = (w1 * 0.55 + w2 * 0.45) * u_shimmer_strength;
		tex.rgb += vec3(shimmer * 0.45, shimmer * 0.78, shimmer);
	}
	tex.rgb *= u_weather_tint;
	COLOR = tex;
}
"""

## Visible world-space camera rectangle padded for frustum culling in `_draw()`.
static func camera_world_rect(
	cam_pos: Vector2, view_size: Vector2, cam_zoom: Vector2, pad: float = 128.0
) -> Rect2:
	var zx := maxf(0.01, cam_zoom.x)
	var zy := maxf(0.01, cam_zoom.y)
	var half := Vector2(view_size.x * 0.5 / zx + pad, view_size.y * 0.5 / zy + pad)
	return Rect2(cam_pos - half, half * 2.0)

## Color-coded health bar tint (green -> amber -> red).
static func hp_bar_color(ratio: float) -> Color:
	var r := clampf(ratio, 0.0, 1.0)
	if r >= 0.6:
		return Color(0.28, 0.92, 0.40, 1.0)
	if r >= 0.3:
		return Color(0.98, 0.76, 0.20, 1.0)
	return Color(0.96, 0.28, 0.22, 1.0)

## Procedural soft shaded circular canopy texture shared by `forest_multimesh`
## so all trees and shrubs render as organic shaded crowns in a single GPU call.
static func get_canopy_texture(size: int = 32) -> ImageTexture:
	if _canopy_texture_cache != null and _canopy_texture_cache.get_width() == size:
		return _canopy_texture_cache
	var s := maxi(16, size)
	var bytes := PackedByteArray()
	bytes.resize(s * s * 4)
	var half := float(s) * 0.5
	var inv_r := 1.0 / maxf(1.0, half - 2.0)
	for py in range(s):
		for px in range(s):
			var nx := (float(px) + 0.5 - half) * inv_r
			var ny := (float(py) + 0.5 - half) * inv_r
			var d := sqrt(nx * nx + ny * ny)
			# Offset ground drop shadow toward bottom-right
			var sx := nx - 0.16
			var sy := ny - 0.18
			var sd := sqrt(sx * sx + sy * sy)
			var idx := (py * s + px) * 4
			# Scalloped organic foliage silhouette via subtle angular wave
			var ang := atan2(ny, nx)
			var edge := 0.92 + 0.07 * sin(ang * 5.0) + 0.04 * cos(ang * 3.0)
			if d <= edge:
				# Directional NW sunlight shading (multiplied by MultiMesh instance color)
				var light := clampf(1.08 - (nx * 0.32 + ny * 0.36) - d * 0.28, 0.48, 1.25)
				var crown_boost := 1.14 if ((nx + 0.24) * (nx + 0.24) + (ny + 0.24) * (ny + 0.24)) < 0.22 else 1.0
				var shade := clampf(light * crown_boost, 0.45, 1.30)
				var alpha := clampf((edge - d) * 6.5, 0.0, 1.0)
				bytes[idx] = clampi(int(round(220.0 * shade)), 0, 255)
				bytes[idx + 1] = clampi(int(round(238.0 * shade)), 0, 255)
				bytes[idx + 2] = clampi(int(round(215.0 * shade)), 0, 255)
				bytes[idx + 3] = clampi(int(round(alpha * 245.0)), 0, 255)
			elif sd <= 0.94:
				var sa := clampf((0.94 - sd) * 2.4, 0.0, 0.42)
				bytes[idx] = 18
				bytes[idx + 1] = 28
				bytes[idx + 2] = 18
				bytes[idx + 3] = clampi(int(round(sa * 255.0)), 0, 255)
			else:
				bytes[idx] = 0
				bytes[idx + 1] = 0
				bytes[idx + 2] = 0
				bytes[idx + 3] = 0
	var img := Image.create_from_data(s, s, false, Image.FORMAT_RGBA8, bytes)
	_canopy_texture_cache = ImageTexture.create_from_image(img)
	return _canopy_texture_cache

## Fast PackedByteArray fog buffer writer (avoids 16,384 GDScript set_pixel calls).
static func fog_rgba_bytes(fog: FogOfWar, out_bytes: PackedByteArray = PackedByteArray()) -> PackedByteArray:
	if fog == null:
		return out_bytes
	var count := fog.width * fog.height
	if out_bytes.size() != count * 4:
		out_bytes.resize(count * 4)
	var vis := fog.visible
	var exp_arr := fog.explored
	for i in range(count):
		var o := i * 4
		out_bytes[o] = 0
		out_bytes[o + 1] = 0
		out_bytes[o + 2] = 0
		if vis[i] == 1:
			out_bytes[o + 3] = 0
		elif exp_arr[i] == 1:
			out_bytes[o + 3] = 140
		else:
			out_bytes[o + 3] = 255
	return out_bytes

const MINIMAP_TERRAIN_RGB := [
	[89, 140, 64], # PLAINS
	[46, 102, 46], # FOREST
	[76, 89, 51], # SWAMP
	[51, 102, 191], # RIVER
	[26, 64, 140], # SEA
	[128, 128, 128], # MOUNTAIN
	[115, 102, 89], # URBAN
	[153, 140, 102], # ROAD
	[153, 128, 76], # BRIDGE
	[89, 51, 38], # WASTELAND
	[194, 166, 97], # DESERT
	[115, 128, 71], # HILLS
]

## Fast PackedByteArray minimap terrain+fog compositor (zero per-pixel set_pixel).
static func minimap_rgba_bytes(
	map: MapData, fog: FogOfWar, fog_enabled: bool, out_bytes: PackedByteArray = PackedByteArray()
) -> PackedByteArray:
	if map == null:
		return out_bytes
	var count := map.width * map.height
	if out_bytes.size() != count * 4:
		out_bytes.resize(count * 4)
	var tiles := map.tiles
	var has_fog := fog != null and fog_enabled and fog.visible.size() == count
	var vis := fog.visible if has_fog else PackedByteArray()
	var exp_arr := fog.explored if has_fog else PackedByteArray()
	for i in range(count):
		var o := i * 4
		if has_fog and exp_arr[i] == 0:
			out_bytes[o] = 8
			out_bytes[o + 1] = 8
			out_bytes[o + 2] = 10
			out_bytes[o + 3] = 255
			continue
		var t := clampi(int(tiles[i]), 0, MINIMAP_TERRAIN_RGB.size() - 1)
		var rgb: Array = MINIMAP_TERRAIN_RGB[t]
		var r := int(rgb[0])
		var g := int(rgb[1])
		var b := int(rgb[2])
		if has_fog and vis[i] == 0:
			r = int(float(r) * 0.45)
			g = int(float(g) * 0.45)
			b = int(float(b) * 0.45)
		out_bytes[o] = r
		out_bytes[o + 1] = g
		out_bytes[o + 2] = b
		out_bytes[o + 3] = 255
	return out_bytes

static func lod_sprite_size(camera_zoom: float = 1.0, active_unit_count: int = 0) -> int:
	if camera_zoom < 0.65 or active_unit_count >= 500:
		return LOD_ICON_SIZE
	return DEFAULT_SPRITE_SIZE

static func get_cached_unit_texture(
	unit_class: int, state: int, frame: int, team_color: Color,
	size: int = DEFAULT_SPRITE_SIZE, unit_id: String = ""
) -> ImageTexture:
	var key := "%s:%d:%d:%d:%s:%d" % [unit_id, unit_class, state, frame, team_color.to_html(false), size]
	if not _shared_texture_cache.has(key):
		var img := build_unit_frame_image(unit_class, state, frame, team_color, size, unit_id)
		_shared_texture_cache[key] = ImageTexture.create_from_image(img)
	return _shared_texture_cache[key]

static func build_spatial_grid(unit_positions: Array, cell_size: float = SPATIAL_CELL_SIZE) -> Dictionary:
	# Spatial hash grid for 500+ unit nearest-neighbor queries: Vector2i(cx, cy) -> Array[int] (indices)
	var grid: Dictionary = {}
	var inv := 1.0 / maxf(16.0, cell_size)
	for i in range(unit_positions.size()):
		var p: Vector2 = unit_positions[i]
		var cell := Vector2i(int(floor(p.x * inv)), int(floor(p.y * inv)))
		if not grid.has(cell):
			grid[cell] = []
		(grid[cell] as Array).append(i)
	return grid

static func query_spatial_radius(grid: Dictionary, unit_positions: Array, center: Vector2, radius: float, cell_size: float = SPATIAL_CELL_SIZE) -> Array[int]:
	var out: Array[int] = []
	var inv := 1.0 / maxf(16.0, cell_size)
	var min_c := Vector2i(int(floor((center.x - radius) * inv)), int(floor((center.y - radius) * inv)))
	var max_c := Vector2i(int(floor((center.x + radius) * inv)), int(floor((center.y + radius) * inv)))
	var r2 := radius * radius
	for cy in range(min_c.y, max_c.y + 1):
		for cx in range(min_c.x, max_c.x + 1):
			var bucket: Array = grid.get(Vector2i(cx, cy), [])
			for idx in bucket:
				var p: Vector2 = unit_positions[int(idx)]
				if center.distance_squared_to(p) <= r2:
					out.append(int(idx))
	return out

const FRAME_COUNTS := {
	AnimState.IDLE: 4,
	AnimState.MOVE: 6,
	AnimState.FIRE: 4,
	AnimState.HIT: 2,
	AnimState.EXPLODE: 8,
}

const FRAME_FPS := {
	AnimState.IDLE: 4.0,
	AnimState.MOVE: 12.0,
	AnimState.FIRE: 16.0,
	AnimState.HIT: 14.0,
	AnimState.EXPLODE: 14.0,
}

static func state_name(state: int) -> String:
	match state:
		AnimState.IDLE: return "idle"
		AnimState.MOVE: return "move"
		AnimState.FIRE: return "fire"
		AnimState.HIT: return "hit"
		AnimState.EXPLODE: return "explode"
		_: return "idle"

static func select_state(is_exploding: bool, fire_anim_timer: float, hit_flash_timer: float, speed_sq: float) -> int:
	if is_exploding:
		return AnimState.EXPLODE
	if fire_anim_timer > 0.0:
		return AnimState.FIRE
	if hit_flash_timer > 0.0:
		return AnimState.HIT
	if speed_sq > 4.0:
		return AnimState.MOVE
	return AnimState.IDLE

static func frame_count(state: int) -> int:
	return int(FRAME_COUNTS.get(state, 4))

static func frame_index(state: int, elapsed: float, loop: bool = true) -> int:
	var count := frame_count(state)
	var fps := float(FRAME_FPS.get(state, 8.0))
	var raw := int(floor(maxf(0.0, elapsed) * fps))
	if loop and state != AnimState.EXPLODE:
		return raw % count
	return clampi(raw, 0, count - 1)

static func explosion_duration() -> float:
	return float(FRAME_COUNTS[AnimState.EXPLODE]) / float(FRAME_FPS[AnimState.EXPLODE])

static func compute_kinematics(state: int, elapsed: float, unit_class: int) -> Dictionary:
	var phase := elapsed * float(FRAME_FPS.get(state, 8.0))
	var stride := 0.0
	var bob := 0.0
	var recoil := 0.0
	var muzzle := 0.0
	var exp_prog := 0.0
	if state == AnimState.MOVE:
		stride = sin(phase * 1.4)
		bob = absf(cos(phase * 1.4)) * (1.8 if unit_class == 0 else 0.7)
	elif state == AnimState.IDLE:
		bob = sin(phase * 0.8) * 0.6
	elif state == AnimState.FIRE:
		var f := frame_index(state, elapsed, false)
		recoil = 4.5 if f <= 1 else (2.0 if f == 2 else 0.5)
		muzzle = 1.0 if f <= 1 else (0.45 if f == 2 else 0.0)
	elif state == AnimState.EXPLODE:
		exp_prog = clampf(elapsed / explosion_duration(), 0.0, 1.0)
	return {
		"stride": stride,
		"bob": bob,
		"recoil": recoil,
		"muzzle_alpha": muzzle,
		"rotor_angle": fmod(elapsed * 18.0, TAU),
		"explosion_progress": exp_prog,
	}

static func generate_explosion_debris(seed_val: int, count: int = 8) -> Array[Dictionary]:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_val
	var particles: Array[Dictionary] = []
	for i in range(maxi(1, count)):
		var angle := (TAU / float(maxi(1, count))) * float(i) + rng.randf_range(-0.25, 0.25)
		var speed := rng.randf_range(28.0, 78.0)
		var size := rng.randf_range(2.2, 5.2)
		particles.append({
			"dir": Vector2(cos(angle), sin(angle)),
			"speed": speed,
			"size": size,
			"heat": rng.randf_range(0.3, 1.0),
		})
	return particles

static func terrain_base_color(terrain: int, variation: float = 0.0) -> Color:
	return TerrainImage.terrain_base_color(terrain, variation)

static func build_terrain_map_image(map: MapData, px_per_tile: int = 4) -> Image:
	return TerrainImage.build_terrain_map_image(map, px_per_tile)

static func build_unit_frame_image(
	unit_class: int, state: int, frame: int, team_color: Color,
	size: int = DEFAULT_SPRITE_SIZE, unit_id: String = "", _accent_color: Color = Color.WHITE
) -> Image:
	# Generates a uniform, high-detail pixel-art sprite frame (default 48x48).
	# Every corporation uses the exact same geometry, structural shading, and luminance ramps
	# derived purely from `team_color` so the same unit looks 100% uniform across all factions.
	var target_size := maxi(16, size)
	var base_size := 48
	var img := Image.create(base_size, base_size, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var c := 24

	# Strictly uniform palette derived solely from `team_color`
	var outline := Color(0.05, 0.06, 0.08, 0.98)
	var dark := team_color.darkened(0.45)
	var mid := team_color
	var bright := team_color.lightened(0.32)
	var trim := team_color.lightened(0.62)
	var steel := Color(0.76, 0.80, 0.86, 1.0)
	var gunmetal := Color(0.26, 0.29, 0.34, 1.0)
	var tread := Color(0.14, 0.16, 0.19, 1.0)
	var visor := Color(0.88, 0.97, 1.0, 1.0)

	if state == AnimState.EXPLODE:
		var rad := int(lerpf(6.0, float(c - 2), float(frame + 1) / float(frame_count(state))))
		var fire_c := Color(1.0, 0.9, 0.3, 1.0).lerp(Color(0.9, 0.2, 0.05, 0.75), float(frame) / 7.0)
		_fill_circle(img, c, c, rad, fire_c)
		_fill_circle(img, c, c, maxi(3, int(float(rad) * 0.5)), Color(1.0, 0.98, 0.8, 1.0 - float(frame) * 0.1))
		return _finalize_size(img, target_size)

	var recoil := 3 if (state == AnimState.FIRE and frame < 2) else 0
	var leg_shift := ((frame % 2) * 2 - 1) * 3 if state == AnimState.MOVE else 0

	if not UnitVisualDetail.draw_detailed_unit(img, unit_id, unit_class, state, c, outline, dark, mid, bright, trim, steel, gunmetal, tread, visor, recoil, leg_shift):
		_draw_fallback_domain(img, unit_class, state, c, outline, dark, mid, bright, trim, steel, tread, recoil, leg_shift)

	if state == AnimState.FIRE and frame < 2:
		_fill_circle(img, c + 19, c, 4, Color(1.0, 0.92, 0.35, 1.0))
		_fill_circle(img, c + 20, c, 2, Color(1.0, 1.0, 0.85, 1.0))
	elif state == AnimState.HIT:
		_fill_circle(img, c, c, 10, Color(1.0, 1.0, 1.0, 0.65))

	return _finalize_size(img, target_size)

static func _finalize_size(img: Image, target_size: int) -> Image:
	if img.get_width() == target_size and img.get_height() == target_size:
		return img
	var out := img.duplicate()
	out.resize(target_size, target_size, Image.INTERPOLATE_NEAREST)
	return out

static func _draw_fallback_domain(
	img: Image, unit_class: int, state: int, c: int,
	outline: Color, dark: Color, mid: Color, bright: Color, trim: Color,
	steel: Color, tread: Color, recoil: int, leg_shift: int
) -> void:
	match unit_class:
		1, 4, 7:
			_fill_rect(img, c - 16, c - 13, 32, 26, outline)
			_fill_rect(img, c - 15, c - 12, 30, 4, tread)
			_fill_rect(img, c - 15, c + 8, 30, 4, tread)
			_fill_rect(img, c - 13, c - 8, 26, 16, dark)
			_fill_rect(img, c - 10, c - 6, 20, 12, mid)
			_fill_rect(img, c - 8, c - 5, 4, 10, trim)
			_fill_circle(img, c - recoil, c, 6, bright)
			_fill_rect(img, c + 3 - recoil, c - 2, 15, 4, steel)
		2:
			_fill_rect(img, c - 18, c - 8, 36, 16, outline)
			_fill_rect(img, c - 16, c - 6, 32, 12, dark)
			_fill_rect(img, c - 12, c - 4, 24, 8, mid)
			_fill_rect(img, c - 6, c - 3, 5, 6, trim)
			_fill_rect(img, c + 2 - recoil, c - 2, 12, 4, steel)
			if state == AnimState.MOVE:
				_fill_rect(img, c - 20, c - 4 + leg_shift, 3, 8, Color(0.8, 0.95, 1.0, 0.85))
		3:
			_fill_rect(img, c - 6, c - 17, 12, 34, outline)
			_fill_rect(img, c - 15, c - 5, 30, 10, outline)
			_fill_rect(img, c - 4, c - 15, 8, 30, dark)
			_fill_rect(img, c - 13, c - 3, 26, 6, mid)
			_fill_circle(img, c, c, 5, bright)
			_fill_rect(img, c + 4 - recoil, c - 1, 10, 2, steel)
		_:
			_fill_rect(img, c - 8, c - 11, 16, 22, outline)
			_fill_rect(img, c - 6, c - 9, 12, 18, dark)
			_fill_circle(img, c, c, 6, mid)
			_fill_rect(img, c + 2, c - 3, 3, 6, trim)
			_fill_rect(img, c + 3 - recoil, c + 2, 12, 3, steel)

static func _fill_rect(img: Image, rx: int, ry: int, rw: int, rh: int, col: Color) -> void:
	var w := img.get_width()
	var h := img.get_height()
	for y in range(maxi(0, ry), mini(h, ry + rh)):
		for x in range(maxi(0, rx), mini(w, rx + rw)):
			img.set_pixel(x, y, col)

static func _fill_circle(img: Image, cx: int, cy: int, radius: int, col: Color) -> void:
	var w := img.get_width()
	var h := img.get_height()
	var r2 := radius * radius
	for y in range(maxi(0, cy - radius), mini(h, cy + radius + 1)):
		for x in range(maxi(0, cx - radius), mini(w, cx + radius + 1)):
			var dx := x - cx
			var dy := y - cy
			if dx * dx + dy * dy <= r2:
				img.set_pixel(x, y, col)
