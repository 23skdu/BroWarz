# gdlint: disable = max-file-lines, max-public-methods
# Legacy god-object exemption (see gdlintrc).
# scripts/game/unit.gd
extends CharacterBody2D

var stats: UnitStats
var team: int = 0
var hp: int = 100
var selected: bool = false
var faction: int = -1
var net_id: int = 0
var target_pos: Vector2 = Vector2.ZERO
var has_target: bool = false
var eel_timer: float = 0.0
var hex_grid: HexGrid = HexGrid.new(16.0)
var hex_path: Array[Vector2] = []
var path_index: int = 0
var attack_move: bool = false
var hold_position: bool = false
var order_queue: Array = [] # queued {pos, attack_move} orders behind the current one
var patrol_points: Array[Vector2] = []
var patrol_index: int = 0
var patrol_active: bool = false
var guard_anchor: Vector2 = Vector2.ZERO
var guard_active: bool = false
const GUARD_LEASH_PX: float = 240.0
var lod_batched: bool = false
var attack_timer: float = 0.0
var attack_cooldown: float = 0.8
var emp_timer: float = 0.0
var cloak_timer: float = 0.0
var focus_target: Node2D = null
var _focus_repath_timer: float = 0.0
var cargo: Array = [] # Array of Unit nodes currently embarked inside this transport
var embarked_in: Node2D = null

# Animation & visual combat state
var anim_state: int = UnitVisual.AnimState.IDLE
var anim_elapsed: float = 0.0
var fire_anim_timer: float = 0.0
var hit_flash_timer: float = 0.0
var is_exploding: bool = false
var explode_timer: float = 0.0
var facing_angle: float = 0.0
var turret_angle: float = 0.0
var explosion_debris: Array[Dictionary] = []
var sprite_node: Sprite2D = null
var deck_label: Label = null
var capture_progress: Dictionary = {} # building instance id -> seconds nearby
var _frame_cache: Dictionary = {} # "state:frame" -> ImageTexture
var _last_tex_state: int = -1
var _last_tex_frame: int = -1
var _last_tex_lod: int = -1
var _last_tex_cloaked: bool = false
var _last_draw_selected: bool = false
var _last_draw_emp: bool = false
var _last_draw_cargo: int = -1
var _last_draw_turret: float = -999.0
var _last_draw_facing: float = -999.0

@onready var body = $Body
@onready var hp_bar = $HpBar

func _ready():
	if stats:
		hp = effective_max_hp()
		if stats.stealth:
			cloak_timer = effective_cloak_duration()
	target_pos = global_position
	facing_angle = 0.0 if team == 0 else PI
	turret_angle = facing_angle
	if body:
		body.visible = false
	_setup_animated_sprite()
	add_to_group("units")
	if net_id == 0:
		net_id = GameManager.next_net_id()

func setup(s: UnitStats, t: int, f: int = -1) -> void:
	stats = s
	attack_cooldown = float(s.cooldown) if s != null else 0.8
	team = t
	faction = f if f >= 0 else GameManager.faction_for_team(t)
	hp = effective_max_hp()
	facing_angle = 0.0 if t == 0 else PI
	turret_angle = facing_angle
	if s.stealth:
		cloak_timer = effective_cloak_duration()
	_frame_cache.clear()
	_reset_visual_dirty_cache()
	_update_visual()

## Find the owning game scene even when this node is not the engine's
## current_scene (GUT instantiates scenes under its own test root).
func _game_root() -> Node:
	var node: Node = self
	while node != null:
		if node.has_method("team_tech_bonus") and node.has_method("units_near"):
			return node
		node = node.get_parent()
	if not is_inside_tree():
		return null
	var tree := get_tree()
	if tree == null:
		return null
	var scene = tree.current_scene
	if scene != null and scene.has_method("team_tech_bonus") and scene.has_method("units_near"):
		return scene
	return null

func _scene_tech_bonus(key: String) -> float:
	# setup() is called before the unit enters the scene tree in some spawners,
	# so the owning game may not be reachable yet.
	var game := _game_root()
	if game != null:
		return float(game.team_tech_bonus(team, key))
	return 0.0

## Live recolor after the colorblind palette changes in the settings dialog.
func refresh_colorblind() -> void:
	_frame_cache.clear()
	_reset_visual_dirty_cache()
	_refresh_sprite_texture()
	if deck_label != null:
		_update_deck_label()
	queue_redraw()

func _reset_visual_dirty_cache() -> void:
	_last_tex_state = -1
	_last_tex_frame = -1
	_last_tex_lod = -1
	_last_draw_cargo = -1
	_last_draw_turret = -999.0
	_last_draw_facing = -999.0

func _exit_tree() -> void:
	_frame_cache.clear()
	capture_progress.clear()
	hex_path.clear()
	patrol_points.clear()
	explosion_debris.clear()
	cargo.clear()
	focus_target = null
	embarked_in = null

func set_lod_batched(batched: bool) -> void:
	if lod_batched == batched:
		return
	lod_batched = batched
	if sprite_node != null:
		sprite_node.visible = not batched
	queue_redraw()

func effective_max_hp() -> int:
	if stats == null:
		return 100
	var fac_id := faction if faction >= 0 else GameManager.faction_for_team(team)
	var base := Faction.effective_max_hp(fac_id, stats.id, stats.hp, stats.unit_class)
	return int(round(float(base) * (1.0 + _scene_tech_bonus("armor_hp"))))

func effective_speed() -> float:
	if stats == null:
		return 100.0
	var fac_id := faction if faction >= 0 else GameManager.faction_for_team(team)
	return Faction.effective_speed(fac_id, stats.id, stats.speed, stats.unit_class)

func effective_sight() -> float:
	if stats == null:
		return 300.0
	var fac_id := faction if faction >= 0 else GameManager.faction_for_team(team)
	return stats.sight * Faction.sight_multiplier(fac_id, stats.id, stats.unit_class)

func effective_cloak_duration() -> float:
	var fac_id := faction if faction >= 0 else GameManager.faction_for_team(team)
	var base := Faction.effective_cloak_duration(fac_id, 10.0)
	return base * (1.0 + _scene_tech_bonus("cloak_duration"))

func _setup_animated_sprite() -> void:
	if sprite_node != null:
		return
	sprite_node = Sprite2D.new()
	sprite_node.name = "AnimatedUnitSprite"
	sprite_node.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	add_child(sprite_node)
	if transport_capacity() > 0:
		deck_label = Label.new()
		deck_label.name = "DroneDeckLabel"
		deck_label.position = Vector2(-14, -30)
		deck_label.add_theme_font_size_override("font_size", 10)
		add_child(deck_label)
		_update_deck_label()
	_refresh_sprite_texture()

func _update_deck_label() -> void:
	if deck_label == null:
		return
	deck_label.text = "Deck %d/%d" % [cargo.size(), transport_capacity()]

func _team_base_color() -> Color:
	var fac_id := faction if faction >= 0 else GameManager.faction_for_team(team)
	var variant := 0
	var scene = get_tree().current_scene
	if scene != null and scene.has_method("color_variant_for_team"):
		variant = int(scene.color_variant_for_team(team))
	return Faction.colorblind_color_of(fac_id, SettingsManager.colorblind_palette(), variant)

func _refresh_sprite_texture() -> void:
	if sprite_node == null:
		return
	var f_idx := UnitVisual.frame_index(anim_state, anim_elapsed, anim_state != UnitVisual.AnimState.EXPLODE)
	var uid := stats.id if stats else ""
	var uclass := stats.unit_class if stats else 0
	var zoom := 1.0
	var active_units := 0
	var game := _game_root()
	if game != null:
		if game.camera != null:
			zoom = maxf(0.01, float(game.camera.zoom.x))
		var nodes: Variant = game.get("spatial_unit_nodes")
		if nodes is Array:
			active_units = (nodes as Array).size()
	var sprite_size := UnitVisual.lod_sprite_size(zoom, active_units)
	var cloaked := is_cloaked()
	if anim_state != _last_tex_state or f_idx != _last_tex_frame or sprite_size != _last_tex_lod:
		_last_tex_state = anim_state
		_last_tex_frame = f_idx
		_last_tex_lod = sprite_size
		sprite_node.texture = UnitVisual.get_cached_unit_texture(uclass, anim_state, f_idx, _team_base_color(), sprite_size, uid)
	var target_rot := 0.0 if is_exploding else facing_angle
	if absf(sprite_node.rotation - target_rot) > 0.005:
		sprite_node.rotation = target_rot
	if cloaked != _last_tex_cloaked or sprite_node.modulate.a == 0.0:
		_last_tex_cloaked = cloaked
		var alpha := 0.42 if cloaked else 1.0
		sprite_node.modulate = Color(1, 1, 1, alpha)

func _needs_redraw() -> bool:
	var uclass := stats.unit_class if stats else 0
	if is_exploding or anim_state == UnitVisual.AnimState.MOVE or fire_anim_timer > 0.0 or hit_flash_timer > 0.0:
		return true
	if uclass == 3 and not bool(SettingsManager.reduced_motion()):
		return true
	var emp_on := EMP.is_disabled(emp_timer)
	if selected != _last_draw_selected or emp_on != _last_draw_emp or cargo.size() != _last_draw_cargo:
		return true
	if absf(turret_angle - _last_draw_turret) > 0.01 or absf(facing_angle - _last_draw_facing) > 0.01:
		return true
	return false

func _mark_drawn() -> void:
	_last_draw_selected = selected
	_last_draw_emp = EMP.is_disabled(emp_timer)
	_last_draw_cargo = cargo.size()
	_last_draw_turret = turret_angle
	_last_draw_facing = facing_angle

func _update_visual() -> void:
	if body:
		body.visible = false
	_refresh_sprite_texture()

func is_cloaked() -> bool:
	return not is_exploding and stats != null and stats.stealth and Stealth.is_cloaked(cloak_timer)

func apply_emp(duration: float) -> void:
	if is_exploding:
		return
	var ac := stats.armor_class if stats else 0
	emp_timer = maxf(emp_timer, EMP.disable_duration(duration, ac))

func transport_capacity() -> int:
	return UnitRegistry.transport_capacity(stats.id) if stats else 0

func can_load_passenger(unit: Node2D) -> bool:
	if unit == null or unit == self or not is_instance_valid(unit) or is_exploding:
		return false
	if unit.team != team or ("is_exploding" in unit and unit.is_exploding):
		return false
	if "embarked_in" in unit and unit.embarked_in != null:
		return false
	var cap := transport_capacity()
	if cap <= 0 or cargo.size() >= cap:
		return false
	var p_stats: UnitStats = unit.stats if "stats" in unit else null
	if p_stats == null:
		return false
	return UnitRegistry.can_embark(stats.id, p_stats.id, p_stats.unit_class)

func embark_passenger(unit: Node2D) -> bool:
	if not can_load_passenger(unit):
		return false
	cargo.append(unit)
	unit.embarked_in = self
	unit.selected = false
	unit.stop_command()
	unit.visible = false
	unit.set_physics_process(false)
	unit.remove_from_group("units")
	_update_deck_label()
	return true

func disembark_all(drop_origin: Vector2 = Vector2.INF) -> int:
	if cargo.is_empty():
		return 0
	var base_pos := global_position if drop_origin == Vector2.INF else drop_origin
	var offsets := Formation.grid_offsets(cargo.size(), 22.0)
	var unloaded := 0
	for i in range(cargo.size()):
		var p = cargo[i]
		if not is_instance_valid(p):
			continue
		p.embarked_in = null
		var drop_pos := base_pos + offsets[i] + Vector2(20.0, 0.0)
		if GameManager.current_map != null and p.stats:
			var tx := clampi(int(drop_pos.x / 16.0), 0, GameManager.current_map.width - 1)
			var ty := clampi(int(drop_pos.y / 16.0), 0, GameManager.current_map.height - 1)
			var heavy: bool = p.stats.unit_class in [6, 7]
			if not MapData.is_passable(GameManager.current_map.get_terrain(tx, ty), p.stats.unit_class, heavy):
				# Find nearest passable shoreline/land tile within 4 tiles
				for r in range(1, 5):
					var found := false
					for dy in range(-r, r + 1):
						for dx in range(-r, r + 1):
							if GameManager.current_map.in_bounds(tx + dx, ty + dy):
								var tt := GameManager.current_map.get_terrain(tx + dx, ty + dy)
								if MapData.is_passable(tt, p.stats.unit_class, heavy):
									drop_pos = Vector2(float(tx + dx) * 16.0 + 8.0, float(ty + dy) * 16.0 + 8.0)
									found = true
									break
						if found:
							break
					if found:
						break
		p.global_position = drop_pos
		p.visible = true
		p.set_physics_process(true)
		p.add_to_group("units")
		unloaded += 1
	cargo.clear()
	_update_deck_label()
	return unloaded

func _physics_process(delta):
	anim_elapsed += delta
	fire_anim_timer = maxf(0.0, fire_anim_timer - delta)
	hit_flash_timer = maxf(0.0, hit_flash_timer - delta)

	if is_exploding:
		explode_timer += delta
		anim_state = UnitVisual.AnimState.EXPLODE
		_refresh_sprite_texture()
		queue_redraw()
		if explode_timer >= UnitVisual.explosion_duration():
			queue_free()
		return

	emp_timer = EMP.tick(emp_timer, delta)
	if EMP.is_disabled(emp_timer):
		velocity = Vector2.ZERO
		anim_state = UnitVisual.AnimState.IDLE
		_refresh_sprite_texture()
		queue_redraw()
		return

	attack_timer -= delta
	# Hovercraft eel hazard
	if stats and stats.id == "hovercraft":
		eel_timer = maxf(0.0, eel_timer - delta)
		if eel_timer > 0.0:
			velocity = Vector2.ZERO
			anim_state = UnitVisual.AnimState.IDLE
			_refresh_sprite_texture()
			queue_redraw()
			return
	if stats and stats.stealth and not has_target and attack_timer <= 0.0:
		cloak_timer = minf(cloak_timer + delta, effective_cloak_duration())

	# Worker bots auto-repair nearby friendly units/structures (sapperbot is
	# the unified role; engineer/medic/adv bots share it at their own rates).
	if stats and UnitRegistry.is_worker_unit(stats.id):
		_auto_repair_allies(delta)
	if stats and UnitRegistry.is_worker_unit(stats.id):
		_try_capture_enemy_building(delta)
	if stats and stats.id in ["aircraft_carrier", "leviathan_carrier"] and not cargo.is_empty():
		_repair_carrier_drones(delta)

	if guard_active and global_position.distance_to(guard_anchor) > GUARD_LEASH_PX:
		focus_target = null
		move_to(guard_anchor, true, false)

	if has_target:
		if focus_target != null:
			if not is_instance_valid(focus_target) or ("is_exploding" in focus_target and focus_target.is_exploding):
				focus_target = null
				has_target = false
				velocity = Vector2.ZERO
				_update_anim_state()
				queue_redraw()
				return
			var focus_dist: float = global_position.distance_to(focus_target.global_position)
			var focus_range: float = float(stats.range_px) if stats else 200.0
			if focus_dist <= focus_range:
				velocity = Vector2.ZERO
				_perform_attack(focus_target)
				_update_anim_state()
				queue_redraw()
				return
			# Pursue the specific target, repathing on a throttle rather
			# than every physics frame.
			_focus_repath_timer -= delta
			if _focus_repath_timer <= 0.0:
				_focus_repath_timer = 0.5
				move_to(focus_target.global_position, true, false, false)
		elif attack_move:
			var enemy = _nearest_enemy_in_range()
			if enemy != null:
				velocity = Vector2.ZERO
				_perform_attack(enemy)
				_update_anim_state()
				queue_redraw()
				return
		if path_index < hex_path.size():
			target_pos = hex_path[path_index]
		var dir = (target_pos - global_position)
		if dir.length() > 4.0:
			var spd := effective_speed()
			var terrain_mult := _terrain_speed_multiplier()
			velocity = dir.normalized() * spd * terrain_mult
			# Soft separation: blend a push away from crowding neighbours
			# into the steering velocity so stacked units fan out instead
			# of tracing the exact same path points.
			var sep := _separation_vector()
			if sep != Vector2.ZERO:
				velocity = (velocity + sep * spd * 0.6).limit_length(spd * terrain_mult)
			facing_angle = lerp_angle(facing_angle, velocity.angle(), minf(1.0, delta * 14.0))
			if fire_anim_timer <= 0.0:
				turret_angle = lerp_angle(turret_angle, facing_angle, minf(1.0, delta * 10.0))
			move_and_slide()
		else:
			path_index += 1
			if path_index >= hex_path.size():
				has_target = false
				attack_move = false
				velocity = Vector2.ZERO
				hex_path.clear()
				if not patrol_active and not order_queue.is_empty():
					var nxt: Dictionary = order_queue.pop_front()
					move_to(nxt.get("pos", global_position), bool(nxt.get("attack_move", true)), false)
				elif patrol_active and patrol_points.size() >= 2:
					patrol_index = (patrol_index + 1) % patrol_points.size()
					move_to(patrol_points[patrol_index], true, false)
			else:
				target_pos = hex_path[path_index]
	else:
		velocity = Vector2.ZERO
		_try_attack()
		if guard_active and not has_target and global_position.distance_to(guard_anchor) > 28.0:
			move_to(guard_anchor, true, false)

	_update_anim_state()
	_update_visual()
	if _needs_redraw():
		_mark_drawn()
		queue_redraw()

## Push-away vector from nearby units (magnitude ~0..1 per overlapping
## neighbour within 20px). Uses the game's spatial grid when available;
## falls back to a group scan for isolated/test contexts. Coincident
## units split along a deterministic angle from their net_ids.
func _separation_vector() -> Vector2:
	var root := _game_root()
	var neighbors: Array = []
	if root != null and root.has_method("units_near"):
		neighbors = root.units_near(global_position, 24.0)
	else:
		for u in get_tree().get_nodes_in_group("units"):
			if u != self and global_position.distance_to(u.global_position) <= 24.0:
				neighbors.append(u)
	var push := Vector2.ZERO
	for n in neighbors:
		if n == self or not is_instance_valid(n) or ("is_exploding" in n and n.is_exploding):
			continue
		var delta: Vector2 = global_position - n.global_position
		var dist := delta.length()
		if dist > 20.0:
			continue
		if dist > 0.01:
			push += delta.normalized() * ((20.0 - dist) / 20.0)
		else:
			var angle := deg_to_rad(float((int(net_id) * 31 + int(n.get("net_id")) * 17) % 360))
			push += Vector2(cos(angle), sin(angle))
	return push

func _update_anim_state() -> void:
	var next_state := UnitVisual.select_state(is_exploding, fire_anim_timer, hit_flash_timer, velocity.length_squared())
	if next_state != anim_state:
		anim_state = next_state
		anim_elapsed = 0.0

func is_in_cloud() -> bool:
	return stats != null and stats.unit_class == 3 and GameManager.is_in_cloud(global_position)

func _terrain_speed_multiplier() -> float:
	if stats == null:
		return 1.0
	if stats.unit_class == 3:
		return MapData.speed_multiplier(MapData.Terrain.PLAINS, 3, false, is_in_cloud())
	if GameManager.current_map == null:
		return 1.0
	var tx := clampi(int(global_position.x / 16.0), 0, GameManager.current_map.width - 1)
	var ty := clampi(int(global_position.y / 16.0), 0, GameManager.current_map.height - 1)
	var t := GameManager.current_map.get_terrain(tx, ty)
	var heavy := stats.unit_class == 6 or stats.unit_class == 7
	return MapData.speed_multiplier(t, stats.unit_class, heavy, false)

func _auto_repair_allies(delta: float) -> void:
	# Per-role repair rates matching the documented roster: the advanced
	# construction bot and the sapperbot repair at 18 HP/s, engineer/medic
	# bots at 12 HP/s.
	var rate := 18.0 if (stats and stats.id in ["sapperbot", "adv_engineerbot"]) else 12.0
	for u in get_tree().get_nodes_in_group("units"):
		if u == self or not is_instance_valid(u) or not GameManager.is_allied(team, int(u.team)) or u.is_exploding:
			continue
		var max_hp: int = u.effective_max_hp() if u.has_method("effective_max_hp") else (u.stats.hp if u.stats else 100)
		if u.stats and Repair.can_repair(u.hp, max_hp):
			if global_position.distance_to(u.global_position) <= 100.0:
				var amt := int(ceil(Repair.repair_amount(rate, delta)))
				u.hp = mini(max_hp, u.hp + amt)
				if u.hp_bar:
					u.hp_bar.value = float(u.hp) / float(max_hp) * 100.0
				return
	if stats and stats.can_build:
		for b in get_tree().get_nodes_in_group("buildings"):
			if not is_instance_valid(b) or not GameManager.is_allied(team, int(b.team)) or ("is_exploding" in b and b.is_exploding):
				continue
			if ("constructing" in b and b.constructing):
				continue
			if b.stats and Repair.can_repair(b.hp, b.stats.hp) and global_position.distance_to(b.global_position) <= 110.0:
				var b_amt := int(ceil(Repair.repair_amount(rate, delta)))
				b.hp = mini(b.stats.hp, b.hp + b_amt)
				if b.hp_bar:
					b.hp_bar.value = float(b.hp) / float(b.stats.hp) * 100.0
				return

func _try_capture_enemy_building(delta: float) -> void:
	# Only the unified worker role can capture, and only damaged production
	# structures. Holding a worker nearby for two seconds completes the flip.
	if stats == null or not UnitRegistry.is_worker_unit(stats.id):
		return
	var active_keys: Dictionary = {}
	for b in get_tree().get_nodes_in_group("buildings"):
		if not is_instance_valid(b) or GameManager.is_allied(team, int(b.team)) or ("is_exploding" in b and b.is_exploding):
			continue
		if b.stats == null or not UnitRegistry.is_production_building(b.stats.id):
			continue
		if "constructing" in b and b.constructing:
			continue
		if b.hp > int(float(b.stats.hp) * 0.5) or global_position.distance_to(b.global_position) > 44.0:
			continue
		var key := b.get_instance_id()
		active_keys[key] = true
		var progress := float(capture_progress.get(key, 0.0)) + delta
		if progress < 2.0:
			capture_progress[key] = progress
			continue
		capture_progress.erase(key)
		b.team = team
		if b.has_method("refresh_colorblind"):
			b.refresh_colorblind()
		if team == GameManager.local_team:
			AudioManager.play_bark("capture", GameManager.faction_for_team(team), b.stats.display_name)
		else:
			AudioManager.play_sfx("capture")
		return
	# Prune stale keys for buildings we moved away from or that were freed.
	for k in capture_progress.keys():
		if not active_keys.has(k):
			capture_progress.erase(k)

func _repair_carrier_drones(delta: float) -> void:
	for i in range(cargo.size() - 1, -1, -1):
		var p = cargo[i]
		if not is_instance_valid(p):
			cargo.remove_at(i)
			continue
		var max_hp: int = p.effective_max_hp() if p.has_method("effective_max_hp") else (p.stats.hp if p.stats else 100)
		if p.stats and Repair.can_repair(p.hp, max_hp):
			var amt := int(ceil(Repair.repair_amount(15.0, delta)))
			p.hp = mini(max_hp, p.hp + amt)

func _try_attack():
	if attack_timer > 0:
		return
	var enemy = focus_target if (is_instance_valid(focus_target) and not ("is_exploding" in focus_target and focus_target.is_exploding)) else _nearest_enemy()
	if enemy == null:
		return
	var rng := stats.range_px if stats else 200.0
	var dist := global_position.distance_to(enemy.global_position)
	if dist <= rng:
		_perform_attack(enemy)
	elif not hold_position and dist <= effective_sight():
		if guard_active and enemy.global_position.distance_to(guard_anchor) > GUARD_LEASH_PX:
			return
		target_pos = enemy.global_position
		has_target = true
		attack_move = true

func _perform_attack(enemy: Node2D) -> void:
	attack_timer = attack_cooldown
	fire_anim_timer = 0.26
	anim_state = UnitVisual.AnimState.FIRE
	anim_elapsed = 0.0
	var aim_dir := (enemy.global_position - global_position)
	if aim_dir.length_squared() > 0.01:
		turret_angle = aim_dir.angle()
		if stats == null or stats.unit_class != 1:
			facing_angle = turret_angle

	if stats and stats.stealth and Stealth.break_on_action(true, false, false):
		cloak_timer = 0.0
	var base_dmg := float(stats.base_damage if stats else 10)
	var dmg_type: int = stats.damage_type if stats else Damage.DamageType.KINETIC
	var target_armor: int = Damage.ArmorClass.LIGHT
	if "stats" in enemy and enemy.stats != null:
		if "armor_class" in enemy.stats:
			target_armor = enemy.stats.armor_class
		else:
			target_armor = Damage.ArmorClass.STRUCTURE
	var cover_mod := 1.0
	var atk_mod := 1.0
	var attacker_class := stats.unit_class if stats else 0
	var attacker_in_cloud := is_in_cloud()
	var target_class := 0
	var target_in_cloud := false
	if "stats" in enemy and enemy.stats != null and "unit_class" in enemy.stats:
		target_class = enemy.stats.unit_class
		if target_class == 3:
			target_in_cloud = GameManager.is_in_cloud(enemy.global_position)
	if GameManager.current_map != null:
		var ax := clampi(int(global_position.x / 16.0), 0, GameManager.current_map.width - 1)
		var ay := clampi(int(global_position.y / 16.0), 0, GameManager.current_map.height - 1)
		var tx := clampi(int(enemy.global_position.x / 16.0), 0, GameManager.current_map.width - 1)
		var ty := clampi(int(enemy.global_position.y / 16.0), 0, GameManager.current_map.height - 1)
		atk_mod = Cover.attack_modifier_for_unit(GameManager.current_map.get_terrain(ax, ay), attacker_class, attacker_in_cloud)
		cover_mod = Cover.defense_modifier_for_unit(GameManager.current_map.get_terrain(tx, ty), target_class, target_in_cloud)
	elif attacker_class == 3 or target_class == 3:
		atk_mod = Cover.attack_modifier_for_unit(MapData.Terrain.PLAINS, attacker_class, attacker_in_cloud)
		cover_mod = Cover.defense_modifier_for_unit(MapData.Terrain.PLAINS, target_class, target_in_cloud)
	var uid := stats.id if stats else ""
	var fac_id := faction if faction >= 0 else GameManager.faction_for_team(team)
	var fac_dmg := Faction.damage_multiplier(fac_id, uid, attacker_class)
	var dmg_mult := (1.0 + _scene_tech_bonus("weapon_damage")) * fac_dmg
	var final_dmg := Damage.compute_for_unit(uid, base_dmg * atk_mod * dmg_mult, dmg_type, target_armor, 0.0, cover_mod)

	# Spawn projectile tracer & muzzle flash in active game scene
	var game_root := _game_root()
	if game_root != null and game_root.has_method("spawn_combat_tracer"):
		var muzzle_pos := global_position + Vector2.RIGHT.rotated(turret_angle) * 14.0
		game_root.spawn_combat_tracer(muzzle_pos, enemy.global_position, dmg_type, team)
	if game_root != null and game_root.has_method("record_match_stat"):
		game_root.record_match_stat(team, "damage_dealt", int(round(final_dmg)))

	enemy.take_damage(final_dmg)
	if dmg_type == Damage.DamageType.EMP and enemy.has_method("apply_emp"):
		enemy.apply_emp(2.5)
	AudioManager.play_weapon_sfx(dmg_type)

func _nearest_enemy_in_range() -> Node2D:
	var rng := stats.range_px if stats else 200.0
	if is_instance_valid(focus_target) and not ("is_exploding" in focus_target and focus_target.is_exploding):
		if not GameManager.is_allied(team, int(focus_target.team)):
			if global_position.distance_to(focus_target.global_position) <= rng:
				return focus_target
	else:
		focus_target = null
	var e = _nearest_enemy()
	if e != null and global_position.distance_to(e.global_position) <= rng:
		return e
	return null

func _nearest_enemy() -> Node2D:
	var best_in_range: Node2D = null
	var best_range_score := 0.0
	var best_chase: Node2D = null
	var best_chase_d := INF
	var sgt := effective_sight()
	var rng := stats.range_px if stats else 200.0
	var uid := stats.id if stats else ""
	var uclass := stats.unit_class if stats else 0
	var dmg_type: int = stats.damage_type if stats else Damage.DamageType.KINETIC
	var attacker_role := AI.unit_role(uid, uclass, rng, stats != null and stats.stealth)
	var attacker_info := {
		"id": uid,
		"role": attacker_role,
		"damage_type": dmg_type,
		"range_px": rng,
		"pos": global_position,
	}
	var has_radar := Vision.is_radar_unit(uid)
	var has_sonar := Vision.is_sonar_unit(uid)
	var unit_candidates: Array = get_tree().get_nodes_in_group("units")
	var game := _game_root()
	var radar_support: float = 0.0
	if game != null and game.has_method("radar_support_range"):
		radar_support = float(game.radar_support_range(team, global_position))
	if game != null:
		var nearby: Array = game.units_near(global_position, maxf(sgt, 600.0))
		if not nearby.is_empty():
			unit_candidates = nearby
	for u in unit_candidates:
		if u == self or not is_instance_valid(u) or GameManager.is_allied(team, int(u.team)):
			continue
		if "is_exploding" in u and u.is_exploding:
			continue
		var d := global_position.distance_to(u.global_position)
		if u.stats and u.stats.armor_class == Damage.ArmorClass.SUBMERGED:
			var buoy_reveal := game != null and game.has_method("sonar_reveals") \
				and bool(game.sonar_reveals(team, u.global_position))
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
	for b in get_tree().get_nodes_in_group("buildings"):
		if not is_instance_valid(b) or GameManager.is_allied(team, b.team):
			continue
		if "is_exploding" in b and b.is_exploding:
			continue
		var d := global_position.distance_to(b.global_position)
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

func move_to(pos: Vector2, is_attack_move: bool = false, clear_orders: bool = true, clear_focus: bool = true, append_order: bool = false) -> void:
	if is_exploding:
		return
	if append_order and (has_target or not order_queue.is_empty()):
		# Shift-queued order: park it behind the current one; it becomes
		# active when the current path completes (see _physics_process).
		order_queue.append({"pos": pos, "attack_move": is_attack_move})
		return
	if clear_orders:
		patrol_active = false
		patrol_points.clear()
		guard_active = false
		order_queue.clear()
	if clear_focus:
		focus_target = null
	has_target = true
	attack_move = is_attack_move
	hold_position = false
	var goal := _goal_avoiding_fortifications(pos)
	_build_hex_path(goal)
	if hex_path.size() > 0:
		path_index = 0
		target_pos = hex_path[0]
	else:
		# Unreachable destination: cancel the order rather than beelining
		# through impassable terrain/buildings toward the raw goal point.
		has_target = false
		attack_move = false
		target_pos = global_position

## Focus fire: chase one specific enemy unit/building until it dies or a
## new explicit order supersedes this one.
func attack_specific(target: Node2D) -> void:
	if is_exploding or target == null or not is_instance_valid(target):
		return
	focus_target = target
	_focus_repath_timer = 0.0
	order_queue.clear()
	move_to(target.global_position, true, false, false)

func patrol_to(destination: Vector2, append_point: bool = false) -> void:
	if is_exploding:
		return
	if append_point and patrol_active and patrol_points.size() >= 2:
		# Multi-point patrol: add the point to the existing loop.
		patrol_points.append(destination)
		return
	patrol_points = [global_position, destination]
	patrol_index = 1
	patrol_active = true
	guard_active = false
	order_queue.clear()
	hold_position = false
	move_to(destination, true, false)

func guard_at(anchor: Vector2) -> void:
	if is_exploding:
		return
	guard_anchor = anchor
	guard_active = true
	patrol_active = false
	patrol_points.clear()
	order_queue.clear()
	hold_position = false
	move_to(anchor, true, false)

## Walls and barbed wire stop ground units: nudge the order onto the
## nearest tile the unit can actually stand on.
func _goal_avoiding_fortifications(pos: Vector2) -> Vector2:
	if GameManager.current_map == null or stats == null:
		return pos
	var tx := clampi(int(pos.x / 16.0), 0, GameManager.current_map.width - 1)
	var ty := clampi(int(pos.y / 16.0), 0, GameManager.current_map.height - 1)
	if not GameManager.is_tile_blocked(tx, ty, stats.unit_class):
		return pos
	var free := GameManager.nearest_free_tile(tx, ty, stats.unit_class)
	return Vector2(free.x * 16.0 + 8.0, free.y * 16.0 + 8.0)

func _build_hex_path(goal_world: Vector2) -> void:
	hex_path.clear()
	path_index = 0
	if GameManager.current_map == null:
		hex_path.append(hex_grid.hex_to_world(hex_grid.world_to_hex(goal_world)))
		return
	var heavy := stats != null and (stats.unit_class == 6 or stats.unit_class == 7)
	var uclass := stats.unit_class if stats else 0
	var start_hex := hex_grid.world_to_hex(global_position)
	var goal_hex := hex_grid.world_to_hex(goal_world)
	var passable := func(h: Vector2i) -> bool:
		var wpos := hex_grid.hex_to_world(h)
		var tx := int(wpos.x / 16.0)
		var ty := int(wpos.y / 16.0)
		if not GameManager.current_map.in_bounds(tx, ty):
			return false
		# Sapper fortifications are hard terrain for ground units.
		if GameManager.is_tile_blocked(tx, ty, uclass):
			return false
		return MapData.is_passable(GameManager.current_map.get_terrain(tx, ty), uclass, heavy)
	# Terrain-weighted A*: roads/bridges (0.8) are preferred over swamp/
	# forest shortcuts when the detour is cheaper overall.
	var cost := func(h: Vector2i) -> float:
		var wpos := hex_grid.hex_to_world(h)
		var tx := int(wpos.x / 16.0)
		var ty := int(wpos.y / 16.0)
		if not GameManager.current_map.in_bounds(tx, ty):
			return INF
		return MapData.movement_cost(GameManager.current_map.get_terrain(tx, ty), uclass, heavy)
	var hexes := hex_grid.hex_path(start_hex, goal_hex, passable, cost, 0.8)
	if hexes.is_empty() and passable.call(goal_hex) == false:
		# Goal tile itself is unreachable terrain (e.g. tank ordered onto
		# sea): retarget the nearest standable tile and retry once.
		var gtx := clampi(int(goal_world.x / 16.0), 0, GameManager.current_map.width - 1)
		var gty := clampi(int(goal_world.y / 16.0), 0, GameManager.current_map.height - 1)
		var free_tile := GameManager.nearest_free_tile(gtx, gty, uclass)
		if free_tile != Vector2i(gtx, gty) or not MapData.is_passable(GameManager.current_map.get_terrain(gtx, gty), uclass, heavy):
			var free_hex := hex_grid.world_to_hex(Vector2(float(free_tile.x) * 16.0 + 8.0, float(free_tile.y) * 16.0 + 8.0))
			if passable.call(free_hex):
				hexes = hex_grid.hex_path(start_hex, free_hex, passable, cost, 0.8)
	for h in hexes:
		hex_path.append(hex_grid.hex_to_world(h))
	# No beeline fallback: an empty path means unreachable — move_to
	# cancels the order instead of driving through impassable terrain.

func stop_command() -> void:
	has_target = false
	attack_move = false
	hold_position = false
	patrol_active = false
	patrol_points.clear()
	guard_active = false
	order_queue.clear()
	hex_path.clear()
	path_index = 0
	focus_target = null
	velocity = Vector2.ZERO

func trigger_eels() -> void:
	eel_timer = 5.0

func take_damage(amount: float) -> void:
	if is_exploding or amount <= 0.0:
		# Non-positive damage is a true no-op: the old maxf(1.0) floor let
		# 0.0x-matrix hits (e.g. Kinetic vs submerged) chip for 1 HP.
		return
	hp -= int(maxf(1.0, round(amount)))
	hit_flash_timer = 0.14
	if team == GameManager.local_team and not GameManager.is_spectator:
		AudioManager.play_bark("under_attack", GameManager.faction_for_team(team))
	if hp_bar:
		var ratio := clampf(float(hp) / maxf(1.0, float(effective_max_hp())), 0.0, 1.0)
		hp_bar.value = ratio * 100.0
		hp_bar.modulate = UnitVisual.hp_bar_color(ratio)
	if hp <= 0:
		_trigger_explosion()

func _trigger_explosion() -> void:
	if is_exploding:
		return
	if not cargo.is_empty():
		disembark_all()
	is_exploding = true
	has_target = false
	selected = false
	velocity = Vector2.ZERO
	explode_timer = 0.0
	anim_state = UnitVisual.AnimState.EXPLODE
	anim_elapsed = 0.0
	if hp_bar:
		hp_bar.visible = false
	remove_from_group("units")
	explosion_debris = UnitVisual.generate_explosion_debris(int(get_instance_id()), 10)
	var game_root := _game_root()
	if game_root != null and game_root.has_method("spawn_explosion_vfx"):
		var rad := 26.0 if (stats and stats.unit_class == 1) else 18.0
		game_root.spawn_explosion_vfx(global_position, rad)
	if game_root != null and game_root.has_method("record_match_stat"):
		game_root.record_match_stat(team, "units_lost", 1)
	AudioManager.play_sfx("unit_explode")

func _draw():
	if lod_batched and not is_exploding:
		if selected:
			draw_arc(Vector2.ZERO, 18, 0, TAU, 20, Color.YELLOW, 2.0)
		return
	var uclass := stats.unit_class if stats else 0
	var kin := UnitVisual.compute_kinematics(anim_state, anim_elapsed, uclass)

	if is_exploding:
		var prog := float(kin["explosion_progress"])
		var max_r := 26.0 if uclass == 1 else 18.0
		# Shockwave ring
		draw_arc(Vector2.ZERO, lerpf(4.0, max_r * 1.45, prog), 0, TAU, 24, Color(1.0, 0.75, 0.25, 1.0 - prog), 2.5)
		# Expanding fireball + smoke core
		draw_circle(Vector2.ZERO, lerpf(6.0, max_r, sin(prog * PI)), Color(1.0, 0.45, 0.1, 0.85 * (1.0 - prog * 0.7)))
		draw_circle(Vector2.ZERO, lerpf(3.0, max_r * 0.55, sin(prog * PI)), Color(1.0, 0.95, 0.65, 0.9 * (1.0 - prog)))
		# Flying shrapnel debris
		for p in explosion_debris:
			var d_pos: Vector2 = p["dir"] * float(p["speed"]) * explode_timer
			var c_heat := Color(1.0, 0.65, 0.2, 1.0 - prog).lerp(Color(0.25, 0.25, 0.25, 1.0 - prog), prog)
			draw_circle(d_pos, float(p["size"]) * (1.0 - prog * 0.5), c_heat)
		return

	# Ground contact shadow (or altitude-offset shadow for airborne craft)
	var gfx: Dictionary = UnitVisual.graphics_profile(String(SettingsManager.graphics_quality()))
	if bool(gfx.get("shadows", true)):
		if uclass == 3:
			draw_circle(Vector2(10.0, 14.0), 11.5, Color(0.02, 0.03, 0.05, 0.24))
		elif uclass == 2:
			draw_circle(Vector2(2.0, 3.0), 13.0, Color(0.01, 0.05, 0.10, 0.22))
		else:
			var sh_r := 13.5 if uclass in [1, 7] else 10.0
			draw_circle(Vector2(2.5, 4.0), sh_r, Color(0.02, 0.03, 0.04, 0.30))

	# Moving dust/wake/exhaust puffs
	if anim_state == UnitVisual.AnimState.MOVE:
		var back_dir := -Vector2.RIGHT.rotated(facing_angle)
		var puff_offset := back_dir * (11.0 + absf(float(kin["stride"])) * 5.0)
		var puff_col := Color(0.75, 0.95, 1.0, 0.45) if uclass == 2 else Color(0.65, 0.62, 0.55, 0.38)
		draw_circle(puff_offset + Vector2(0, 3), 3.0 + absf(float(kin["stride"])) * 2.0, puff_col)
		draw_circle(puff_offset - Vector2(0, 3), 2.5 + (1.0 - absf(float(kin["stride"]))) * 2.0, puff_col)

	# Air drone spinning rotor blades (UFO saucers & Lumen Oracle use energy rings)
	if uclass == 3:
		var uid_draw := stats.id if stats else ""
		var r_ang := float(kin["rotor_angle"])
		if uid_draw in ["ufo_wisp", "ufo_talon", "ufo_nova"]:
			var pulse_r := 13.0 + sin(r_ang * 0.5) * 1.5
			draw_arc(Vector2.ZERO, pulse_r, 0, TAU, 20, Color(0.78, 1.0, 0.31, 0.45), 1.5)
		elif uid_draw == "lumen_oracle":
			draw_arc(Vector2.ZERO, 15.0, r_ang, r_ang + PI * 1.35, 16, Color(0.95, 0.84, 0.36, 0.55), 1.6)
		else:
			var blade := Vector2.RIGHT.rotated(r_ang) * 11.0
			draw_line(-blade, blade, Color(0.9, 0.95, 1.0, 0.55), 1.8)
			var blade2 := Vector2.RIGHT.rotated(r_ang + PI * 0.5) * 11.0
			draw_line(-blade2, blade2, Color(0.9, 0.95, 1.0, 0.55), 1.8)

	# Independent rotating turret & recoil barrel for vehicles/mechs
	if uclass == 1:
		var recoil_vec := -Vector2.RIGHT.rotated(turret_angle) * float(kin["recoil"])
		var barrel_end := Vector2.RIGHT.rotated(turret_angle) * 16.0 + recoil_vec
		draw_line(recoil_vec, barrel_end, Color(0.82, 0.85, 0.9, 1.0), 3.2)

	# Muzzle flash burst when firing
	var m_alpha := float(kin["muzzle_alpha"])
	if m_alpha > 0.05:
		var muzzle_dir := Vector2.RIGHT.rotated(turret_angle)
		var muzzle_tip := muzzle_dir * (16.0 - float(kin["recoil"]))
		draw_circle(muzzle_tip, 5.5 * m_alpha, Color(1.0, 0.65, 0.15, m_alpha))
		draw_circle(muzzle_tip + muzzle_dir * 3.0, 3.2 * m_alpha, Color(1.0, 0.98, 0.75, m_alpha))

	if selected:
		draw_arc(Vector2.ZERO, 18, 0, TAU, 24, Color.YELLOW, 2.0)
	if EMP.is_disabled(emp_timer):
		draw_arc(Vector2.ZERO, 14, 0, TAU, 16, Color.CYAN, 2.0)
	if not cargo.is_empty():
		for ci in range(cargo.size()):
			draw_rect(Rect2(-12.0 + float(ci) * 6.0, 14.0, 4.0, 4.0), Color(0.2, 1.0, 0.45, 0.95), true)
