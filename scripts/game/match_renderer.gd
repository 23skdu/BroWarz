# scripts/game/match_renderer.gd
class_name MatchRenderer
extends RefCounted

## In-match CanvasItem drawing extracted from game.gd _draw: deposits,
## scorch marks, sonar buoys, wildlife, tracers, particles, nuke
## warnings, VFX, clouds and the placement ghost. Statics take the
## owning game scene (duck-typed) and issue draw calls on it while
## game.gd's _draw() callback is on the stack.

const TILE_SIZE: float = 16.0
const WildlifeRef := preload("res://scripts/core/wildlife.gd")



static func draw(game) -> void:
	var gfx: Dictionary = UnitVisual.graphics_profile(String(SettingsManager.graphics_quality()))
	var draw_shadows := bool(gfx.get("shadows", true))
	var glow_tracers := bool(gfx.get("glow_tracers", true))
	var reduced: bool = bool(SettingsManager.reduced_motion())
	var has_cull: bool = game.camera != null and game.get_viewport_rect().size.x > 0.0
	var view_rect: Rect2 = UnitVisual.camera_world_rect(game.camera.position, game.get_viewport_rect().size, game.camera.zoom, 160.0) if has_cull else Rect2()

	# All trees and shrubs are GPU-batched by `forest_multimesh` with a shaded canopy texture.

	draw_deposits(game, has_cull, view_rect, reduced)
	draw_scorch_marks(game, has_cull, view_rect)
	draw_sonar_buoys(game, has_cull, view_rect, reduced)
	draw_wildlife(game, has_cull, view_rect)
	draw_tracers(game, has_cull, view_rect, glow_tracers)
	draw_particles(game, has_cull, view_rect)
	draw_nuke_warnings(game, has_cull, view_rect, reduced)
	draw_vfx(game, has_cull, view_rect)

	if game.drag_selecting:
		var r := Rect2(game.drag_start, game.drag_current - game.drag_start).abs()
		game.draw_rect(r, Color(0.2, 0.9, 0.3, 0.18), true)
		game.draw_rect(r, Color(0.2, 0.95, 0.3, 0.9), false, 2.0)

	draw_clouds(game, has_cull, view_rect, draw_shadows)
	draw_placement_ghost(game)

static func draw_deposits(game, has_cull: bool, view_rect: Rect2, reduced: bool) -> void:
	# On-map finite resource deposits (distinct iconic glyphs per resource)
	var pulse := 0.0 if reduced else sin(game.elapsed_time * 3.0) * 1.4
	for rd in game.resource_deposits:
		var dep: ResourceDeposit = rd["deposit"]
		if dep.is_depleted():
			continue
		var rpos: Vector2 = rd["pos"]
		if has_cull and not view_rect.has_point(rpos):
			continue
		match dep.type:
			Economy.Res.OIL:
				game.draw_circle(rpos + Vector2(1.5, 2.0), 10.5, Color(0.03, 0.04, 0.05, 0.55))
				game.draw_circle(rpos, 9.0, Color(0.10, 0.12, 0.16, 0.94))
				game.draw_circle(rpos + Vector2(-2.2, -2.0), 4.2, Color(0.24, 0.36, 0.48, 0.65))
				game.draw_arc(rpos, 10.5, 0, TAU, 16, Color(0.35, 0.55, 0.72, 0.7), 1.4)
			Economy.Res.IRON:
				game.draw_circle(rpos + Vector2(1.5, 2.0), 9.5, Color(0.05, 0.06, 0.08, 0.45))
				game.draw_rect(Rect2(rpos + Vector2(-6.5, -5.5), Vector2(8.0, 9.0)), Color(0.54, 0.62, 0.76, 0.95), true)
				game.draw_rect(Rect2(rpos + Vector2(-1.0, -7.5), Vector2(7.5, 11.0)), Color(0.76, 0.84, 0.94, 0.95), true)
				game.draw_arc(rpos, 10.5, 0, TAU, 16, Color(0.84, 0.90, 0.98, 0.75), 1.4)
			Economy.Res.GEOTHERMAL:
				game.draw_circle(rpos, 11.0 + pulse, Color(1.0, 0.35, 0.08, 0.28))
				game.draw_circle(rpos, 8.2, Color(0.95, 0.42, 0.12, 0.94))
				game.draw_circle(rpos, 4.2 + pulse * 0.3, Color(1.0, 0.88, 0.42, 0.95))
				game.draw_arc(rpos, 10.5, 0, TAU, 16, Color(1.0, 0.68, 0.25, 0.8), 1.5)
			_:
				game.draw_circle(rpos + Vector2(1.5, 2.0), 9.5, Color(0.04, 0.10, 0.04, 0.45))
				game.draw_circle(rpos, 8.5, Color(0.24, 0.74, 0.30, 0.92))
				game.draw_circle(rpos + Vector2(-2.0, -2.0), 4.0, Color(0.55, 0.94, 0.42, 0.90))
				game.draw_arc(rpos, 10.2, 0, TAU, 16, Color(0.62, 0.96, 0.52, 0.75), 1.4)

static func draw_scorch_marks(game, has_cull: bool, view_rect: Rect2) -> void:
	# Layered blast craters from blown-up units and buildings
	for s in game.scorch_marks:
		var spos: Vector2 = s["pos"]
		if has_cull and not view_rect.has_point(spos):
			continue
		var srad := float(s["radius"])
		var salpha := float(s["alpha"])
		game.draw_circle(spos, srad * 1.15, Color(0.09, 0.08, 0.07, salpha * 0.55))
		game.draw_circle(spos, srad * 0.75, Color(0.05, 0.04, 0.04, salpha * 0.85))
		game.draw_arc(spos, srad * 0.80, 0, TAU, 14, Color(0.22, 0.18, 0.14, salpha * 0.45), 1.2)

static func draw_sonar_buoys(game, has_cull: bool, view_rect: Rect2, reduced: bool) -> void:
	# Active sonar buoys: the deploying side sees the sweep; rivals do not.
	for buoy in game.sonar_buoys:
		var buoy_owner := int(buoy.get("owner_team", -1))
		if not GameManager.is_spectator and not GameManager.is_allied(GameManager.local_team, buoy_owner):
			continue
		var bpos: Vector2 = buoy.get("pos", Vector2.ZERO)
		var brad := float(buoy.get("radius_px", SonarBuoy.RADIUS_PX))
		if has_cull and not view_rect.grow(brad).has_point(bpos):
			continue
		var life := clampf(
			(float(buoy.get("expires_at", 0.0)) - game.elapsed_time) / SonarBuoy.LIFETIME_SEC, 0.0, 1.0
		)
		var bcol := Faction.colorblind_color_of(
			GameManager.faction_for_team(buoy_owner), SettingsManager.colorblind_palette()
		)
		game.draw_arc(bpos, brad, 0, TAU, 48,
			Color(bcol.r, bcol.g, bcol.b, 0.18 + life * 0.35), 2.0)
		if not reduced:
			var sweep_r := fmod(game.elapsed_time * 90.0, brad)
			game.draw_arc(bpos, sweep_r, 0, TAU, 28, Color(bcol.r, bcol.g, bcol.b, (1.0 - sweep_r / maxf(1.0, brad)) * 0.35), 1.4)
		game.draw_circle(bpos, 5.0, Color(bcol.r, bcol.g, bcol.b, 0.55 + life * 0.45))

static func draw_wildlife(game, has_cull: bool, view_rect: Rect2) -> void:
	# Ambient non-combatant wildlife (Deer, Dolphins, Squid, Birds)
	for cr in game.wildlife_herd:
		var wpos: Vector2 = cr["pos"]
		if has_cull and not view_rect.has_point(wpos):
			continue
		draw_wildlife_critter(game, cr)

static func draw_tracers(game, has_cull: bool, view_rect: Rect2, glow_tracers: bool) -> void:
	# Weapon projectile tracers & dual-core glow sparks
	for tracer in game.active_tracers:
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
			game.draw_line(tail, head, Color(tcol.r, tcol.g, tcol.b, tcol.a * 0.32), tw * 2.4)
			game.draw_line(tail, head, tcol, tw)
			game.draw_line(tail.lerp(head, 0.35), head, Color(1.0, 0.99, 0.92, 0.95), maxf(1.0, tw * 0.45))
			game.draw_circle(head, tw * 1.4, Color(tcol.r, tcol.g, tcol.b, 0.42))
			game.draw_circle(head, tw * 0.85, Color(1.0, 0.99, 0.90, 0.96))
		else:
			game.draw_line(tail, head, tcol, tw)
			game.draw_circle(head, tw * 1.0, Color(1.0, 0.98, 0.85, 0.95))

static func draw_particles(game, has_cull: bool, view_rect: Rect2) -> void:
	# Pooled hit sparks & rising damage smoke puffs
	for p in game.particle_pool:
		if not bool(p["active"]):
			continue
		var ppos: Vector2 = p["pos"]
		if has_cull and not view_rect.has_point(ppos):
			continue
		var pfrac := clampf(float(p["timer"]) / maxf(0.05, float(p["duration"])), 0.0, 1.0)
		var pcol: Color = p["color"]
		var psz := float(p["size"]) * (1.0 + (1.0 - pfrac) * 0.65 if String(p["kind"]) == "smoke" else pfrac)
		game.draw_circle(ppos, maxf(0.8, psz), Color(pcol.r, pcol.g, pcol.b, pcol.a * pfrac))

static func draw_nuke_warnings(game, has_cull: bool, view_rect: Rect2, reduced: bool) -> void:
	# Nuclear launch early-warning target reticles & countdown arcs
	for nk in game.pending_nukes:
		var npos: Vector2 = nk["pos"]
		var nrad := float(nk.get("radius", 180.0))
		if has_cull and not view_rect.grow(nrad + 24.0).has_point(npos):
			continue
		var ndur := maxf(0.1, float(nk.get("duration", Strategic.NUKE_WARNING_SECONDS)))
		var nrem := maxf(0.0, float(nk.get("timer", 0.0)))
		var nprog := clampf(1.0 - nrem / ndur, 0.0, 1.0)
		var flash := 0.72 if reduced else (0.55 + 0.45 * absf(sin(game.elapsed_time * 9.0)))
		game.draw_arc(npos, nrad, 0.0, TAU, 48, Color(1.0, 0.22, 0.14, 0.85 * flash), 3.0)
		game.draw_arc(npos, nrad * (1.0 - nprog), -PI * 0.5, -PI * 0.5 + TAU * nprog, 36, Color(1.0, 0.85, 0.2, 0.92), 3.5)
		game.draw_line(npos + Vector2(-24, 0), npos + Vector2(24, 0), Color(1.0, 0.3, 0.2, 0.9), 2.0)
		game.draw_line(npos + Vector2(0, -24), npos + Vector2(0, 24), Color(1.0, 0.3, 0.2, 0.9), 2.0)
		game.draw_string(ThemeDB.fallback_font, npos + Vector2(-32, -26), "NUKE %.1fs" % nrem, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(1.0, 0.92, 0.35, 1.0))

static func draw_vfx(game, has_cull: bool, view_rect: Rect2) -> void:
	# Explosions, Orbital Laser Beams, and Nuclear Mushrooms
	for v in game.active_vfx:
		var pos: Vector2 = v["pos"]
		var rad := float(v["radius"])
		if has_cull and not view_rect.grow(rad + 48.0).has_point(pos):
			continue
		var dur := maxf(0.01, float(v.get("duration", 1.0)))
		var prog := clampf(1.0 - float(v["timer"]) / dur, 0.0, 1.0)
		match String(v.get("type", "explosion")):
			"laser":
				game.draw_line(pos - Vector2(0, 600), pos, Color(0.15, 0.85, 1.0, (1.0 - prog) * 0.42), 24.0 * (1.0 - prog * 0.45))
				game.draw_line(pos - Vector2(0, 600), pos, Color(0.45, 0.98, 1.0, 1.0 - prog), 10.0 * (1.0 - prog * 0.5))
				game.draw_line(pos - Vector2(0, 600), pos, Color(0.95, 1.0, 1.0, 1.0 - prog), 3.5)
				game.draw_circle(pos, rad * sin(prog * PI), v["color"])
				game.draw_arc(pos, rad * (0.4 + prog * 0.9), 0, TAU, 28, Color(0.75, 1.0, 1.0, (1.0 - prog) * 0.85), 2.5)
			"nuke":
				game.draw_arc(pos, rad * prog * 1.35, 0, TAU, 36, Color(1.0, 0.85, 0.3, 1.0 - prog), 5.5)
				game.draw_arc(pos, rad * prog * 0.95, 0, TAU, 32, Color(1.0, 0.45, 0.12, (1.0 - prog) * 0.8), 3.0)
				game.draw_circle(pos, rad * sin(prog * PI), v["color"])
				game.draw_circle(pos, rad * 0.55 * sin(prog * PI), Color(1.0, 0.96, 0.75, 1.0 - prog))
			_:
				game.draw_arc(pos, rad * prog * 1.40, 0, TAU, 24, Color(1.0, 0.82, 0.35, 1.0 - prog), 2.5)
				game.draw_circle(pos, rad * sin(prog * PI), Color(1.0, 0.45, 0.1, 0.72 * (1.0 - prog)))
				game.draw_circle(pos, rad * 0.52 * sin(prog * PI), Color(1.0, 0.95, 0.7, 0.85 * (1.0 - prog)))

static func draw_clouds(game, has_cull: bool, view_rect: Rect2, draw_shadows: bool) -> void:
	# Drifting cloud formations (affecting only aerial units). Weather in
	# unexplored territory must not reveal the map through the game.fog overlay.
	var weather_known := not GameManager.fog_enabled or game.fog == null
	for cl in GameManager.active_clouds:
		var cpos: Vector2 = cl["pos"]
		var rad := float(cl.get("radius", 90.0))
		if has_cull and not view_rect.grow(rad + 24.0).has_point(cpos):
			continue
		if not weather_known:
			var cx := int(cpos.x / TILE_SIZE)
			var cy := int(cpos.y / TILE_SIZE)
			if not game.fog.is_visible(cx, cy) and not game.fog.is_explored(cx, cy):
				continue
		var calpha := float(cl.get("alpha", 0.32))
		# Soft altitude-offset ground shadow + layered sunlit cloud canopy
		if draw_shadows:
			game.draw_circle(cpos + Vector2(18, 22), rad * 0.84, Color(0.02, 0.04, 0.07, calpha * 0.34))
			game.draw_circle(cpos + Vector2(18 - rad * 0.30, 22 + rad * 0.10), rad * 0.54, Color(0.02, 0.04, 0.07, calpha * 0.28))
		game.draw_circle(cpos + Vector2(3, 5), rad * 0.78, Color(0.76, 0.82, 0.90, calpha * 0.72))
		game.draw_circle(cpos, rad * 0.76, Color(0.94, 0.97, 1.0, calpha))
		game.draw_circle(cpos + Vector2(-rad * 0.35, rad * 0.12), rad * 0.56, Color(0.92, 0.96, 1.0, calpha * 0.92))
		game.draw_circle(cpos + Vector2(rad * 0.36, -rad * 0.10), rad * 0.58, Color(0.96, 0.98, 1.0, calpha * 0.92))
		game.draw_circle(cpos + Vector2(-rad * 0.12, -rad * 0.24), rad * 0.50, Color(1.0, 1.0, 1.0, calpha * 0.96))

static func draw_placement_ghost(game) -> void:
	# Interactive placement ghost & tactical cursor/pings
	if not game.pending_build_id.is_empty() and game.map_data != null:
		var mpos: Vector2 = game._world_mouse_pos(game.get_viewport().get_mouse_position())
		var bs := GameManager.registry.get_building(game.pending_build_id)
		var fp := bs.footprint if bs != null else Vector2i(2, 2)
		var origin: Vector2i = game._building_origin(mpos, fp)
		var ok := Placement.can_place_building(game.map_data, game.pending_build_id, fp, origin, game.occupied_tiles)
		var gcol := Color(0.2, 1.0, 0.35, 0.45) if ok else Color(1.0, 0.2, 0.2, 0.45)
		game.draw_rect(Rect2(float(origin.x) * TILE_SIZE, float(origin.y) * TILE_SIZE, float(fp.x) * TILE_SIZE, float(fp.y) * TILE_SIZE), gcol, true)
	if not game.pending_target_action.is_empty():
		var tpos: Vector2 = game._world_mouse_pos(game.get_viewport().get_mouse_position())
		var r_sz := 95.0 if game.pending_target_action == "laser" else 180.0
		var ring_col := Color(1.0, 0.3, 0.2, 0.85)
		if game.pending_target_action == "sonar_buoy":
			r_sz = SonarBuoy.RADIUS_PX
			ring_col = Color(0.25, 0.85, 1.0, 0.85)
		elif game.pending_target_action == "patrol":
			r_sz = 28.0
			ring_col = Color(0.35, 0.95, 0.55, 0.85)
		elif game.pending_target_action == "guard":
			r_sz = 240.0
			ring_col = Color(0.95, 0.82, 0.25, 0.85)
		game.draw_arc(tpos, r_sz, 0, TAU, 32, ring_col, 2.5)
	for ping in game.tactical_pings:
		var ppos: Vector2 = ping["pos"]
		var pt := float(ping["timer"])
		game.draw_arc(ppos, 18.0 + (4.0 - pt) * 8.0, 0, TAU, 20, Color(0.2, 0.95, 1.0, clampf(pt * 0.25, 0.0, 1.0)), 2.5)

static func draw_wildlife_critter(game, cr: Dictionary) -> void:
	var cpos: Vector2 = cr["pos"]
	var tx := clampi(int(cpos.x / TILE_SIZE), 0, 127)
	var ty := clampi(int(cpos.y / TILE_SIZE), 0, 127)
	if game.fog != null and not game.fog.is_visible(tx, ty):
		return
	var alive := bool(cr.get("alive", true))
	var kind := int(cr.get("kind", WildlifeRef.Kind.DEER))
	var vel: Vector2 = cr.get("vel", Vector2.RIGHT)
	var dir := vel.normalized() if vel.length_squared() > 0.01 else Vector2.RIGHT
	var perp := Vector2(-dir.y, dir.x)
	var phase := float(cr.get("anim_phase", 0.0))

	if not alive:
		var alpha := clampf(float(cr.get("death_timer", 0.0)), 0.0, 1.0)
		game.draw_circle(cpos, 4.2, Color(0.55, 0.14, 0.12, alpha))
		return

	match kind:
		WildlifeRef.Kind.BIRD:
			var flap := sin(phase * 1.8) * 4.5
			game.draw_circle(cpos + Vector2(6, 10), 2.4, Color(0, 0, 0, 0.24))
			var wing_l := cpos - dir * 2.0 + perp * (6.2 + flap * 0.4)
			var wing_r := cpos - dir * 2.0 - perp * (6.2 + flap * 0.4)
			game.draw_line(wing_l, cpos + dir * 2.5, Color(0.95, 0.96, 0.98, 0.95), 1.8)
			game.draw_line(wing_r, cpos + dir * 2.5, Color(0.95, 0.96, 0.98, 0.95), 1.8)
		WildlifeRef.Kind.DOLPHIN:
			var breach := sin(phase) * 2.0
			game.draw_arc(cpos, 6.0 + absf(breach), 0, TAU, 16, Color(0.75, 0.95, 1.0, 0.45), 1.2)
			game.draw_line(cpos - dir * 6.0, cpos + dir * 6.0, Color(0.45, 0.78, 0.92, 0.95), 3.2)
			game.draw_circle(cpos + dir * 2.0, 2.2, Color(0.32, 0.62, 0.80, 1.0))
		WildlifeRef.Kind.SQUID:
			var pulse := sin(phase * 1.3) * 1.8
			game.draw_circle(cpos + dir * 3.0, 3.8, Color(0.88, 0.42, 0.58, 0.92))
			for t_i in [-1.0, 0.0, 1.0]:
				var t_end: Vector2 = cpos - dir * (6.5 + pulse) + perp * (float(t_i) * 2.5)
				game.draw_line(cpos, t_end, Color(0.92, 0.55, 0.68, 0.85), 1.3)
		_:
			var stride := sin(phase * 1.5) * 1.5
			game.draw_circle(cpos + Vector2(1, 2), 3.2, Color(0, 0, 0, 0.28))
			game.draw_line(cpos - dir * 4.2, cpos + dir * 4.0, Color(0.68, 0.48, 0.28, 0.96), 3.0)
			game.draw_circle(cpos + dir * (4.8 + stride * 0.3), 2.2, Color(0.78, 0.58, 0.35, 1.0))
			game.draw_circle(cpos - dir * 4.8, 1.3, Color(0.95, 0.92, 0.85, 0.95))

## Screenshot capture moved from game.gd (F41).

static func capture_screenshot(game) -> void:
	var img: Image = game.get_viewport().get_texture().get_image()
	if img == null:
		return
	var dir_path := "user://screenshots"
	DirAccess.make_dir_recursive_absolute(dir_path)
	var path := "%s/screenshot_%d.png" % [dir_path, int(Time.get_unix_time_from_system())]
	var err := img.save_png(path)
	if err == OK and is_instance_valid(game.status_label):
		game.status_label.text = "Screenshot saved: %s" % path
