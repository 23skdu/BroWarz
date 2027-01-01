# scripts/core/camera_bounds.gd
class_name CameraBounds
extends RefCounted

## Pure camera math extracted from game.gd: cover-zoom limits and
## center clamping as functions of explicit sizes, so the rules are
## unit-testable without a live viewport/camera.

## Zooming out past this level would expose empty space beyond terrain.
static func min_cover_zoom(view: Vector2, world: Vector2) -> float:
	if view.x <= 0.0 or view.y <= 0.0 or world.x <= 0.0 or world.y <= 0.0:
		return 0.45
	return maxf(0.45, maxf(view.x / world.x, view.y / world.y))

static func clamp_zoom(zoom: Vector2, view: Vector2, world: Vector2) -> Vector2:
	var minimum := min_cover_zoom(view, world)
	var maximum := maxf(2.0, minimum)
	return Vector2(clampf(zoom.x, minimum, maximum), clampf(zoom.y, minimum, maximum))

static func clamp_position(pos: Vector2, world: Vector2, view: Vector2, zoom_x: float) -> Vector2:
	var half_view := view * 0.5 / maxf(zoom_x, 0.01)
	return Vector2(
		clampf(pos.x, half_view.x, world.x - half_view.x),
		clampf(pos.y, half_view.y, world.y - half_view.y)
	)
