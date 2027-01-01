# scripts/core/fort_registry.gd
class_name FortRegistry
extends RefCounted

## Sapper fortification movement-block registry extracted from
## GameManager: statics over the shared fort_blocks dictionary
## (tile -> {building instance id -> block mask}).

static func fort_tiles(building) -> Array:
	var out: Array = []
	var stats = building.get("stats")
	if stats == null:
		return out
	var fp: Vector2i = stats.footprint
	var cx := int(floor(building.global_position.x / 16.0))
	var cy := int(floor(building.global_position.y / 16.0))
	var ox := cx - int(floor(float(fp.x - 1) / 2.0))
	var oy := cy - int(floor(float(fp.y - 1) / 2.0))
	for dy in range(fp.y):
		for dx in range(fp.x):
			out.append(Vector2i(ox + dx, oy + dy))
	return out

## Register the footprint of a sapper-built wall/wire as impassable.
static func register(fort_blocks: Dictionary, building) -> void:
	if building == null or not is_instance_valid(building):
		return
	var stats = building.get("stats")
	if stats == null or not Fortification.blocks_movement(str(stats.id)):
		return
	var mask: int = Fortification.block_mask(str(stats.id))
	for tile in fort_tiles(building):
		var entry: Dictionary = fort_blocks.get(tile, {})
		entry[building.get_instance_id()] = mask
		fort_blocks[tile] = entry

## Remove every block contributed by `building`.
static func unregister(fort_blocks: Dictionary, building) -> void:
	if building == null:
		return
	for tile in fort_tiles(building):
		if not fort_blocks.has(tile):
			continue
		var entry: Dictionary = fort_blocks[tile]
		entry.erase(building.get_instance_id())
		if entry.is_empty():
			fort_blocks.erase(tile)
		else:
			fort_blocks[tile] = entry

## True when a fortification stops `unit_class` on (tx, ty).
static func is_blocked(fort_blocks: Dictionary, tx: int, ty: int, unit_class: int) -> bool:
	var entry = fort_blocks.get(Vector2i(tx, ty), null)
	if entry == null or not (entry is Dictionary) or (entry as Dictionary).is_empty():
		return false
	var mask := 0
	for m in (entry as Dictionary).values():
		mask |= int(m)
	return Fortification.mask_blocks_unit(mask, unit_class)

## Nearest tile not blocked for `unit_class` within `radius` rings; returns
## the original tile when nothing better exists (best-effort goal adjust).
static func nearest_free(fort_blocks: Dictionary, current_map, tx: int, ty: int, unit_class: int, radius: int = 6) -> Vector2i:
	if not is_blocked(fort_blocks, tx, ty, unit_class):
		return Vector2i(tx, ty)
	for r in range(1, radius + 1):
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if maxi(absi(dx), absi(dy)) != r:
					continue
				var t := Vector2i(tx + dx, ty + dy)
				if current_map != null and not current_map.in_bounds(t.x, t.y):
					continue
				if not is_blocked(fort_blocks, t.x, t.y, unit_class):
					return t
	return Vector2i(tx, ty)
