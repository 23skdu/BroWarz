# tests/unit/test_camera_bounds.gd
extends GutTest

func test_min_cover_zoom_fits_terrain():
	# 2048x2048 world in a 1024x1024 view needs zoom >= 0.5 (floor is 0.45).
	assert_almost_eq(CameraBounds.min_cover_zoom(Vector2(1024, 1024), Vector2(2048, 2048)), 0.5, 0.001)
	# Tiny view falls back to the 0.45 floor.
	assert_almost_eq(CameraBounds.min_cover_zoom(Vector2(100, 100), Vector2(2048, 2048)), 0.45, 0.001)
	# Degenerate sizes are safe.
	assert_almost_eq(CameraBounds.min_cover_zoom(Vector2.ZERO, Vector2(2048, 2048)), 0.45, 0.001)
	assert_almost_eq(CameraBounds.min_cover_zoom(Vector2(800, 600), Vector2.ZERO), 0.45, 0.001)

func test_clamp_zoom_bounds():
	var view := Vector2(1024, 1024)
	var world := Vector2(2048, 2048)
	assert_eq(CameraBounds.clamp_zoom(Vector2(0.1, 0.1), view, world), Vector2(0.5, 0.5))
	assert_eq(CameraBounds.clamp_zoom(Vector2(9.0, 9.0), view, world), Vector2(2.0, 2.0))
	assert_eq(CameraBounds.clamp_zoom(Vector2(1.25, 1.25), view, world), Vector2(1.25, 1.25))

func test_clamp_position_keeps_center_on_terrain():
	var view := Vector2(800, 600)
	var world := Vector2(2048, 2048)
	# zoom 1.0: half-view is (400,300); center clamps into [half, world-half].
	assert_eq(CameraBounds.clamp_position(Vector2(-50, 99999), world, view, 1.0), Vector2(400, 1748))
	assert_eq(CameraBounds.clamp_position(Vector2(1024, 1024), world, view, 1.0), Vector2(1024, 1024))
	# zoom 2.0 halves the visible area, widening the allowed center range.
	assert_eq(CameraBounds.clamp_position(Vector2(0, 0), world, view, 2.0), Vector2(200, 150))
