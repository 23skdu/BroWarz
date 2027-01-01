# scripts/game/unit_actions.gd
class_name UnitActions
extends RefCounted

## Worker/carrier support actions extracted from unit.gd: auto-repair
## of allies and structures, building capture, and carrier drone
## repair. Statics operate on the owning unit (duck-typed).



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
