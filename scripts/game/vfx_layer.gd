# scripts/game/vfx_layer.gd
class_name VfxLayer
extends RefCounted

## Pooled combat VFX state extracted from game.gd: hit-spark/smoke
## particle pool, weapon tracers and explosion/laser/nuke entries.
## The game scene aliases these arrays (same objects) for drawing and
## delegates spawn/step calls here; smoke-spawn policy stays in game.gd
## because it needs camera/spatial context.

const POOL_SIZE: int = 160

var particle_pool: Array[Dictionary] = []
var active_tracers: Array = []
var active_vfx: Array = []
var _cursor: int = 0

func init_pool() -> void:
	particle_pool.clear()
	particle_pool.resize(POOL_SIZE)
	for i in range(POOL_SIZE):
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
	_cursor = 0

func spawn_particle(kind: String, pos: Vector2, vel: Vector2, col: Color, psize: float, dur: float) -> void:
	if particle_pool.is_empty():
		return
	var cap := mini(
		particle_pool.size(),
		int(UnitVisual.graphics_profile(String(SettingsManager.graphics_quality())).get("max_particles", POOL_SIZE))
	)
	if cap <= 0:
		return
	var slot: Dictionary = particle_pool[_cursor % cap]
	_cursor = (_cursor + 1) % cap
	slot["active"] = true
	slot["kind"] = kind
	slot["pos"] = pos
	slot["vel"] = vel
	slot["color"] = col
	slot["size"] = psize
	slot["timer"] = dur
	slot["duration"] = maxf(0.05, dur)

func step_pool(delta: float) -> void:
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

func spawn_tracer(from_pos: Vector2, to_pos: Vector2, dmg_type: int) -> void:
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

func spawn_explosion(world_pos: Vector2, max_radius: float, scorch_marks: Array) -> void:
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

## Tick tracer/VFX lifetimes (removes expired entries in place).
func step_timers(delta: float) -> void:
	for i in range(active_vfx.size() - 1, -1, -1):
		active_vfx[i]["timer"] = float(active_vfx[i]["timer"]) - delta
		if float(active_vfx[i]["timer"]) <= 0.0:
			active_vfx.remove_at(i)
	for i in range(active_tracers.size() - 1, -1, -1):
		active_tracers[i]["timer"] = float(active_tracers[i]["timer"]) - delta
		if float(active_tracers[i]["timer"]) <= 0.0:
			active_tracers.remove_at(i)

func clear_all() -> void:
	active_vfx.clear()
	active_tracers.clear()
	particle_pool.clear()
