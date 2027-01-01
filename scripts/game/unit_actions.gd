# scripts/game/unit_actions.gd
class_name UnitActions
extends RefCounted

## Worker/carrier support actions extracted from unit.gd: auto-repair
## of allies and structures, building capture, and carrier drone
## repair. Statics operate on the owning unit (duck-typed).
## Also hosts physics/combat/targeting moved from unit.gd (F36).

const GUARD_LEASH_PX: float = 240.0



static func auto_repair_allies(unit, delta: float) -> void:
	# Per-role repair rates matching the documented roster: the advanced
	# construction bot and the sapperbot repair at 18 HP/s, engineer/medic
	# bots at 12 HP/s.
	var rate := 18.0 if (unit.stats and unit.stats.id in ["sapperbot", "adv_engineerbot"]) else 12.0
	for u in unit.get_tree().get_nodes_in_group("units"):
		if u == unit or not is_instance_valid(u) or not GameManager.is_allied(unit.team, int(u.team)) or u.is_exploding:
			continue
		var max_hp: int = u.effective_max_hp() if u.has_method("effective_max_hp") else (u.stats.hp if u.stats else 100)
		if u.stats and Repair.can_repair(u.hp, max_hp):
			if unit.global_position.distance_to(u.global_position) <= 100.0:
				var amt := int(ceil(Repair.repair_amount(rate, delta)))
				u.hp = mini(max_hp, u.hp + amt)
				if u.hp_bar:
					u.hp_bar.value = float(u.hp) / float(max_hp) * 100.0
				return
	if unit.stats and unit.stats.can_build:
		for b in unit.get_tree().get_nodes_in_group("buildings"):
			if not is_instance_valid(b) or not GameManager.is_allied(unit.team, int(b.team)) or ("is_exploding" in b and b.is_exploding):
				continue
			if ("constructing" in b and b.constructing):
				continue
			if b.stats and Repair.can_repair(b.hp, b.stats.hp) and unit.global_position.distance_to(b.global_position) <= 110.0:
				var b_amt := int(ceil(Repair.repair_amount(rate, delta)))
				b.hp = mini(b.stats.hp, b.hp + b_amt)
				if b.hp_bar:
					b.hp_bar.value = float(b.hp) / float(b.stats.hp) * 100.0
				return

static func try_capture_enemy_building(unit, delta: float) -> void:
	# Only the unified worker role can capture, and only damaged production
	# structures. Holding a worker nearby for two seconds completes the flip.
	if unit.stats == null or not UnitRegistry.is_worker_unit(unit.stats.id):
		return
	var active_keys: Dictionary = {}
	for b in unit.get_tree().get_nodes_in_group("buildings"):
		if not is_instance_valid(b) or GameManager.is_allied(unit.team, int(b.team)) or ("is_exploding" in b and b.is_exploding):
			continue
		if b.stats == null or not UnitRegistry.is_production_building(b.stats.id):
			continue
		if "constructing" in b and b.constructing:
			continue
		if b.hp > int(float(b.stats.hp) * 0.5) or unit.global_position.distance_to(b.global_position) > 44.0:
			continue
		var key: int = b.get_instance_id()
		active_keys[key] = true
		var progress := float(unit.capture_progress.get(key, 0.0)) + delta
		if progress < 2.0:
			unit.capture_progress[key] = progress
			continue
		unit.capture_progress.erase(key)
		b.team = unit.team
		if b.has_method("refresh_colorblind"):
			b.refresh_colorblind()
		if unit.team == GameManager.local_team:
			AudioManager.play_bark("capture", GameManager.faction_for_team(unit.team), b.stats.display_name)
		else:
			AudioManager.play_sfx("capture")
		return
	# Prune stale keys for buildings we moved away from or that were freed.
	for k in unit.capture_progress.keys():
		if not active_keys.has(k):
			unit.capture_progress.erase(k)

static func repair_carrier_drones(unit, delta: float) -> void:
	for i in range(unit.cargo.size() - 1, -1, -1):
		var p = unit.cargo[i]
		if not is_instance_valid(p):
			unit.cargo.remove_at(i)
			continue
		var max_hp: int = p.effective_max_hp() if p.has_method("effective_max_hp") else (p.stats.hp if p.stats else 100)
		if p.stats and Repair.can_repair(p.hp, max_hp):
			var amt := int(ceil(Repair.repair_amount(15.0, delta)))
			p.hp = mini(max_hp, p.hp + amt)

static func physics_process(unit, delta: float) -> void:
	unit.anim_elapsed += delta
	unit.fire_anim_timer = maxf(0.0, unit.fire_anim_timer - delta)
	unit.hit_flash_timer = maxf(0.0, unit.hit_flash_timer - delta)

	if unit.is_exploding:
		unit.explode_timer += delta
		unit.anim_state = UnitVisual.AnimState.EXPLODE
		unit._refresh_sprite_texture()
		unit.queue_redraw()
		if unit.explode_timer >= UnitVisual.explosion_duration():
			unit.queue_free()
		return

	unit.emp_timer = EMP.tick(unit.emp_timer, delta)
	if EMP.is_disabled(unit.emp_timer):
		unit.velocity = Vector2.ZERO
		unit.anim_state = UnitVisual.AnimState.IDLE
		unit._refresh_sprite_texture()
		unit.queue_redraw()
		return

	unit.attack_timer -= delta
	# Hovercraft eel hazard
	if unit.stats and unit.stats.id == "hovercraft":
		unit.eel_timer = maxf(0.0, unit.eel_timer - delta)
		if unit.eel_timer > 0.0:
			unit.velocity = Vector2.ZERO
			unit.anim_state = UnitVisual.AnimState.IDLE
			unit._refresh_sprite_texture()
			unit.queue_redraw()
			return
	if unit.stats and unit.stats.stealth and not unit.has_target and unit.attack_timer <= 0.0:
		unit.cloak_timer = minf(unit.cloak_timer + delta, unit.effective_cloak_duration())

	# Worker bots auto-repair nearby friendly units/structures (sapperbot is
	# the unified role; engineer/medic/adv bots share it at their own rates).
	if unit.stats and UnitRegistry.is_worker_unit(unit.stats.id):
		unit._auto_repair_allies(delta)
	if unit.stats and UnitRegistry.is_worker_unit(unit.stats.id):
		unit._try_capture_enemy_building(delta)
	if unit.stats and unit.stats.id in ["aircraft_carrier", "leviathan_carrier"] and not unit.cargo.is_empty():
		unit._repair_carrier_drones(delta)

	if unit.guard_active and unit.global_position.distance_to(unit.guard_anchor) > GUARD_LEASH_PX:
		unit.focus_target = null
		unit.move_to(unit.guard_anchor, true, false)

	if unit.has_target:
		if unit.focus_target != null:
			if not is_instance_valid(unit.focus_target) or ("unit.is_exploding" in unit.focus_target and unit.focus_target.is_exploding):
				unit.focus_target = null
				unit.has_target = false
				unit.velocity = Vector2.ZERO
				unit._update_anim_state()
				unit.queue_redraw()
				return
			var focus_dist: float = unit.global_position.distance_to(unit.focus_target.global_position)
			var focus_range: float = float(unit.stats.range_px) if unit.stats else 200.0
			if focus_dist <= focus_range:
				unit.velocity = Vector2.ZERO
				unit._perform_attack(unit.focus_target)
				unit._update_anim_state()
				unit.queue_redraw()
				return
			# Pursue the specific target, repathing on a throttle rather
			# than every physics frame.
			unit._focus_repath_timer -= delta
			if unit._focus_repath_timer <= 0.0:
				unit._focus_repath_timer = 0.5
				unit.move_to(unit.focus_target.global_position, true, false, false)
		elif unit.attack_move:
			var enemy = unit._nearest_enemy_in_range()
			if enemy != null:
				unit.velocity = Vector2.ZERO
				unit._perform_attack(enemy)
				unit._update_anim_state()
				unit.queue_redraw()
				return
		if unit.path_index < unit.hex_path.size():
			unit.target_pos = unit.hex_path[unit.path_index]
		var dir = (unit.target_pos - unit.global_position)
		if dir.length() > 4.0:
			var spd: float = unit.effective_speed()
			var terrain_mult: float = unit._terrain_speed_multiplier()
			unit.velocity = dir.normalized() * spd * terrain_mult
			# Soft separation: blend a push away from crowding neighbours
			# into the steering unit.velocity so stacked units fan out instead
			# of tracing the exact same path points.
			var sep: Vector2 = unit._separation_vector()
			if sep != Vector2.ZERO:
				unit.velocity = (unit.velocity + sep * spd * 0.6).limit_length(spd * terrain_mult)
			unit.facing_angle = lerp_angle(unit.facing_angle, unit.velocity.angle(), minf(1.0, delta * 14.0))
			if unit.fire_anim_timer <= 0.0:
				unit.turret_angle = lerp_angle(unit.turret_angle, unit.facing_angle, minf(1.0, delta * 10.0))
			unit.move_and_slide()
		else:
			unit.path_index += 1
			if unit.path_index >= unit.hex_path.size():
				unit.has_target = false
				unit.attack_move = false
				unit.velocity = Vector2.ZERO
				unit.hex_path.clear()
				if not unit.patrol_active and not unit.order_queue.is_empty():
					var nxt: Dictionary = unit.order_queue.pop_front()
					unit.move_to(nxt.get("pos", unit.global_position), bool(nxt.get("unit.attack_move", true)), false)
				elif unit.patrol_active and unit.patrol_points.size() >= 2:
					unit.patrol_index = (unit.patrol_index + 1) % unit.patrol_points.size()
					unit.move_to(unit.patrol_points[unit.patrol_index], true, false)
			else:
				unit.target_pos = unit.hex_path[unit.path_index]
	else:
		unit.velocity = Vector2.ZERO
		unit._try_attack()
		if unit.guard_active and not unit.has_target and unit.global_position.distance_to(unit.guard_anchor) > 28.0:
			unit.move_to(unit.guard_anchor, true, false)

	unit._update_anim_state()
	unit._update_visual()
	if unit._needs_redraw():
		unit._mark_drawn()
		unit.queue_redraw()

## Push-away vector from nearby units (magnitude ~0..1 per overlapping
## neighbour within 20px). Uses the game's spatial grid when available;
## falls back to a group scan for isolated/test contexts. Coincident
## units split along a deterministic angle from their net_ids.

static func try_attack(unit) -> void:
	if unit.attack_timer > 0:
		return
	var enemy = unit.focus_target if (is_instance_valid(unit.focus_target) and not ("unit.is_exploding" in unit.focus_target and unit.focus_target.is_exploding)) else unit._nearest_enemy()
	if enemy == null:
		return
	var rng: float = unit.stats.range_px if unit.stats else 200.0
	var dist: float = unit.global_position.distance_to(enemy.global_position)
	if dist <= rng:
		unit._perform_attack(enemy)
	elif not unit.hold_position and dist <= unit.effective_sight():
		if unit.guard_active and enemy.global_position.distance_to(unit.guard_anchor) > GUARD_LEASH_PX:
			return
		unit.target_pos = enemy.global_position
		unit.has_target = true
		unit.attack_move = true

static func perform_attack(unit, enemy: Node2D) -> void:
	unit.attack_timer = unit.attack_cooldown
	unit.fire_anim_timer = 0.26
	unit.anim_state = UnitVisual.AnimState.FIRE
	unit.anim_elapsed = 0.0
	var aim_dir: Vector2 = (enemy.global_position - unit.global_position)
	if aim_dir.length_squared() > 0.01:
		unit.turret_angle = aim_dir.angle()
		if unit.stats == null or unit.stats.unit_class != 1:
			unit.facing_angle = unit.turret_angle

	if unit.stats and unit.stats.stealth and Stealth.break_on_action(true, false, false):
		unit.cloak_timer = 0.0
	var base_dmg := float(unit.stats.base_damage if unit.stats else 10)
	var dmg_type: int = unit.stats.damage_type if unit.stats else Damage.DamageType.KINETIC
	var target_armor: int = Damage.ArmorClass.LIGHT
	if "unit.stats" in enemy and enemy.stats != null:
		if "armor_class" in enemy.stats:
			target_armor = enemy.stats.armor_class
		else:
			target_armor = Damage.ArmorClass.STRUCTURE
	var cover_mod := 1.0
	var atk_mod := 1.0
	var attacker_class: int = unit.stats.unit_class if unit.stats else 0
	var attacker_in_cloud: bool = unit.is_in_cloud()
	var target_class := 0
	var target_in_cloud := false
	if "unit.stats" in enemy and enemy.stats != null and "unit_class" in enemy.stats:
		target_class = enemy.stats.unit_class
		if target_class == 3:
			target_in_cloud = GameManager.is_in_cloud(enemy.global_position)
	if GameManager.current_map != null:
		var ax := clampi(int(unit.global_position.x / 16.0), 0, GameManager.current_map.width - 1)
		var ay := clampi(int(unit.global_position.y / 16.0), 0, GameManager.current_map.height - 1)
		var tx := clampi(int(enemy.global_position.x / 16.0), 0, GameManager.current_map.width - 1)
		var ty := clampi(int(enemy.global_position.y / 16.0), 0, GameManager.current_map.height - 1)
		atk_mod = Cover.attack_modifier_for_unit(GameManager.current_map.get_terrain(ax, ay), attacker_class, attacker_in_cloud)
		cover_mod = Cover.defense_modifier_for_unit(GameManager.current_map.get_terrain(tx, ty), target_class, target_in_cloud)
	elif attacker_class == 3 or target_class == 3:
		atk_mod = Cover.attack_modifier_for_unit(MapData.Terrain.PLAINS, attacker_class, attacker_in_cloud)
		cover_mod = Cover.defense_modifier_for_unit(MapData.Terrain.PLAINS, target_class, target_in_cloud)
	var uid: String = unit.stats.id if unit.stats else ""
	var fac_id: int = unit.faction if unit.faction >= 0 else GameManager.faction_for_team(unit.team)
	var fac_dmg := Faction.damage_multiplier(fac_id, uid, attacker_class)
	var dmg_mult: float = (1.0 + unit._scene_tech_bonus("weapon_damage")) * fac_dmg
	var final_dmg := Damage.compute_for_unit(uid, base_dmg * atk_mod * dmg_mult, dmg_type, target_armor, 0.0, cover_mod)

	# Spawn projectile tracer & muzzle flash in active game scene
	var game_root: Node = unit._game_root()
	if game_root != null and game_root.has_method("spawn_combat_tracer"):
		var muzzle_pos: Vector2 = unit.global_position + Vector2.RIGHT.rotated(unit.turret_angle) * 14.0
		game_root.spawn_combat_tracer(muzzle_pos, enemy.global_position, dmg_type, unit.team)
	if game_root != null and game_root.has_method("record_match_stat"):
		game_root.record_match_stat(unit.team, "damage_dealt", int(round(final_dmg)))

	enemy.take_damage(final_dmg)
	if dmg_type == Damage.DamageType.EMP and enemy.has_method("apply_emp"):
		enemy.apply_emp(2.5)
	AudioManager.play_weapon_sfx(dmg_type)

static func nearest_enemy_in_range(unit) -> Node2D:
	var rng: float = unit.stats.range_px if unit.stats else 200.0
	if is_instance_valid(unit.focus_target) and not ("unit.is_exploding" in unit.focus_target and unit.focus_target.is_exploding):
		if not GameManager.is_allied(unit.team, int(unit.focus_target.team)):
			if unit.global_position.distance_to(unit.focus_target.global_position) <= rng:
				return unit.focus_target
	else:
		unit.focus_target = null
	var e = unit._nearest_enemy()
	if e != null and unit.global_position.distance_to(e.global_position) <= rng:
		return e
	return null

static func nearest_enemy(unit) -> Node2D:
	var best_in_range: Node2D = null
	var best_range_score := 0.0
	var best_chase: Node2D = null
	var best_chase_d := INF
	var sgt: float = unit.effective_sight()
	var rng: float = unit.stats.range_px if unit.stats else 200.0
	var uid: String = unit.stats.id if unit.stats else ""
	var uclass: int = unit.stats.unit_class if unit.stats else 0
	var dmg_type: int = unit.stats.damage_type if unit.stats else Damage.DamageType.KINETIC
	var attacker_role := AI.unit_role(uid, uclass, rng, unit.stats != null and unit.stats.stealth)
	var attacker_info := {
		"id": uid,
		"role": attacker_role,
		"damage_type": dmg_type,
		"range_px": rng,
		"pos": unit.global_position,
	}
	var has_radar := Vision.is_radar_unit(uid)
	var has_sonar := Vision.is_sonar_unit(uid)
	var unit_candidates: Array = unit.get_tree().get_nodes_in_group("units")
	var game: Node = unit._game_root()
	var radar_support: float = 0.0
	if game != null and game.has_method("radar_support_range"):
		radar_support = float(game.radar_support_range(unit.team, unit.global_position))
	if game != null:
		var nearby: Array = game.units_near(unit.global_position, maxf(sgt, 600.0))
		if not nearby.is_empty():
			unit_candidates = nearby
	for u in unit_candidates:
		if u == unit or not is_instance_valid(u) or GameManager.is_allied(unit.team, int(u.team)):
			continue
		if "unit.is_exploding" in u and u.is_exploding:
			continue
		var d: float = unit.global_position.distance_to(u.global_position)
		if u.stats and u.stats.armor_class == Damage.ArmorClass.SUBMERGED:
			var buoy_reveal := game != null and game.has_method("sonar_reveals") \
				and bool(game.sonar_reveals(unit.team, u.global_position))
			if not buoy_reveal and not Vision.sub_detected(sgt, d, has_sonar):
				continue
		if u.has_method("is_cloaked") and u.is_cloaked():
			var stealth_range := maxf(sgt, radar_support)
			if not Vision.stealth_detected(stealth_range, d, true, has_radar or radar_support > 0.0):
				continue
		var target_armor: int = u.stats.armor_class if u.stats else Damage.ArmorClass.LIGHT
		if Damage.multiplier(dmg_type as Damage.DamageType, target_armor as Damage.ArmorClass) <= 0.0:
			continue
		if d <= rng:
			var max_hp_u: float = float(u.effective_max_hp()) if u.has_method("effective_max_hp") else float(u.stats.hp if u.stats else 100)
			var threat_u: float = float(u.stats.base_damage) if u.stats else 12.0
			var sc := AI.score_target(attacker_info, {
				"id": u.stats.id if u.stats else "",
				"pos": u.global_position,
				"hp": float(u.hp),
				"max_hp": max_hp_u,
				"armor_class": target_armor,
				"unit_class": u.stats.unit_class if u.stats else 0,
				"is_building": false,
				"threat": threat_u,
			})
			if sc > best_range_score:
				best_range_score = sc
				best_in_range = u
		if d < best_chase_d:
			best_chase_d = d
			best_chase = u
	for b in unit.get_tree().get_nodes_in_group("buildings"):
		if not is_instance_valid(b) or GameManager.is_allied(unit.team, b.team):
			continue
		if "unit.is_exploding" in b and b.is_exploding:
			continue
		var d: float = unit.global_position.distance_to(b.global_position)
		if d <= rng:
			var bid: String = b.stats.id if b.stats else ""
			var b_max_hp: float = float(b.stats.hp if b.stats else 500)
			var sc := AI.score_target(attacker_info, {
				"id": bid,
				"pos": b.global_position,
				"hp": float(b.hp),
				"max_hp": b_max_hp,
				"armor_class": Damage.ArmorClass.STRUCTURE,
				"unit_class": 0,
				"is_building": true,
				"is_hq": b.stats != null and b.stats.is_hq,
				"is_production": UnitRegistry.is_production_building(bid),
				"is_economy": bid in AI.ECONOMY_BUILDINGS,
				"is_defense": bid in AI.DEFENSE_BUILDINGS,
				"threat": 42.0 if bid in AI.DEFENSE_BUILDINGS else 25.0,
			})
			if sc > best_range_score:
				best_range_score = sc
				best_in_range = b
		if d < best_chase_d:
			best_chase_d = d
			best_chase = b
	return best_in_range if best_in_range != null else best_chase
