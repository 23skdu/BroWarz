# scripts/game/match_end_service.gd
class_name MatchEndService
extends RefCounted

## Match-end resolution extracted from game.gd: win checks (skirmish
## production-capacity and campaign objectives), match-end/campaign
## panels, team scores and per-team match-stat telemetry.
## Statics take the owning game scene (duck-typed).

const CampaignRef := preload("res://scripts/core/campaign.gd")



static func team_building_total(game, team: int) -> int:
	var total := 0
	for count in game._get_team_building_counts(team).values():
		total += int(count)
	return total

static func team_score(game, team: int) -> Dictionary:
	var wallet: Dictionary = ResourceManager.get_wallet(team)
	var eco_sum := 0
	for res in [Economy.Res.OIL, Economy.Res.IRON, Economy.Res.GEOTHERMAL, Economy.Res.FOOD]:
		eco_sum += int(wallet.get(res, 0))
	var mil := Score.military_score(game._get_team_units(team).size(), team_building_total(game, team))
	var eco := Score.economic_score(eco_sum)
	return {"military": mil, "economic": eco, "total": Score.total(mil, eco)}

## Team seats are data-driven: co-op and four-seat matches must not leave
## seats 2/3 with an empty wallet or drop their economy on quicksave.

static func init_match_stats(game) -> void:
	game.match_stats.clear()
	for value in GameManager.teams:
		var tid := int(value)
		game.match_stats[tid] = {
			"units_trained": 0,
			"units_lost": 0,
			"buildings_built": 0,
			"buildings_lost": 0,
			"damage_dealt": 0,
			"resources_harvested": 0,
		}

static func record_match_stat(game, team: int, key: String, amount: int) -> void:
	if amount <= 0:
		return
	if not game.match_stats.has(team):
		game.match_stats[team] = {
			"units_trained": 0,
			"units_lost": 0,
			"buildings_built": 0,
			"buildings_lost": 0,
			"damage_dealt": 0,
			"resources_harvested": 0,
		}
	var bucket: Dictionary = game.match_stats[team]
	bucket[key] = int(bucket.get(key, 0)) + amount

static func format_match_telemetry(game) -> String:
	var team_ids: Array[int] = []
	for k in game.match_stats.keys():
		team_ids.append(int(k))
	team_ids.sort()
	var lines: Array[String] = ["Match Telemetry:"]
	for tid in team_ids:
		var st: Dictionary = game.match_stats[tid]
		var fname := Faction.name_of(GameManager.faction_for_team(tid))
		lines.append(
			"Team %d (%s) — Trained: %d | Lost: %d | Built: %d | Lost Bld: %d | Dmg: %d | Harvested: %d" % [
				tid, fname,
				int(st.get("units_trained", 0)), int(st.get("units_lost", 0)),
				int(st.get("buildings_built", 0)), int(st.get("buildings_lost", 0)),
				int(st.get("damage_dealt", 0)), int(st.get("resources_harvested", 0)),
			]
		)
	return "\n".join(lines)

static func alliance_side_key(team: int) -> String:
	var ids: Array[int] = [team]
	for other in GameManager.teams:
		var value := int(other)
		if GameManager.is_allied(team, value) and not ids.has(value):
			ids.append(value)
	ids.sort()
	var parts: Array[String] = []
	for value in ids:
		parts.append(str(value))
	return ",".join(parts)

static func side_members(key: String) -> Array[int]:
	var out: Array[int] = []
	for part in key.split(","):
		if not part.is_empty():
			out.append(int(part))
	return out

static func show_match_end(game, title: String, detail: String) -> void:
	game.match_duration = game.elapsed_time
	if game.victory_panel != null and is_instance_valid(game.victory_panel):
		var result: Node = game.victory_panel.get_node_or_null("VBoxContainer/ResultLabel")
		var score: Node = game.victory_panel.get_node_or_null("VBoxContainer/ScoreLabel")
		if result is Label:
			(result as Label).text = title
		if score is Label:
			(score as Label).text = detail
		var telemetry: Node = game.victory_panel.get_node_or_null("VBoxContainer/TelemetryLabel")
		if telemetry is Label:
			(telemetry as Label).text = format_match_telemetry(game, )
		game.victory_panel.visible = true
	if is_instance_valid(game.campaign_next_btn):
		var show_next := false
		if GameManager.campaign_mode and game._campaign_won_end:
			var next_mission: Dictionary = CampaignRef.mission_at(GameManager.campaign_mission + 1)
			if not next_mission.is_empty():
				game.campaign_next_btn.text = "Next Mission: %s" % String(next_mission.get("title", ""))
				show_next = true
		game.campaign_next_btn.visible = show_next
	if is_instance_valid(game.status_label):
		game.status_label.text = "%s | %s" % [title, detail]

## Campaign mission end: objective decided in _check_win. Wins persist
## progress (SettingsManager) so the menu resumes at the next mission.
static func campaign_end(game, won: bool, mission: Dictionary) -> void:
	game._campaign_won_end = won
	var local_team: int = GameManager.local_team
	var title := "MISSION COMPLETE — %s" % String(mission.get("title", ""))
	if not won:
		title = "MISSION FAILED — %s" % String(mission.get("title", ""))
	var score: Dictionary = team_score(game, local_team)
	var detail := "%s | Score %d | Duration %.1fs" % [
		String(mission.get("briefing", "")), int(score["total"]), game.elapsed_time,
	]
	show_match_end(game, title, detail)
	if not GameManager.is_spectator:
		AudioManager.play_bark("victory" if won else "defeat", GameManager.faction_for_team(local_team))
	game.match_over = true
	if won:
		var completed: int = maxi(SettingsManager.campaign_progress(), GameManager.campaign_mission + 1)
		SettingsManager.set_setting("campaign_progress", completed)
	GameManager.end_match(local_team if won else 1)

static func on_next_campaign_mission(game) -> void:
	var next_idx: int = GameManager.campaign_mission + 1
	var mission: Dictionary = CampaignRef.mission_at(next_idx)
	if mission.is_empty():
		return
	NetworkManager.leave()
	game._resume_game()
	GameManager.start_single_player(
		int(mission.get("difficulty", 1)), null,
		clampi(GameManager.player_faction, 0, 3),
		clampi(int(mission.get("ai_faction", 1)), 0, 7),
		clampi(int(mission.get("map_type", 2)), 0, 3),
		false, next_idx,
	)
	SceneManager.goto_scene("res://scenes/game.tscn")

static func check_win(game) -> void:
	if game.match_over:
		return
	# Production capacity decides the match; unit-only armies cannot rebuild.
	var production_ids := [
		# An HQ-only opening still counts as live production capacity. HQs
		# train engineers and are the primary victory target in a skirmish.
		"hq", "barracks", "factory", "airfield", "shipyard",
		"docks", "mech_factory_1", "mech_factory_2", "mech_factory_3",
		"advanced_shipyard", "aeries_1", "aeries_2",
	]
	var alive_sides: Dictionary = {}
	var all_sides: Dictionary = {}
	for team in GameManager.teams:
		all_sides[alliance_side_key(int(team))] = true
	for b in game.get_tree().get_nodes_in_group("buildings"):
		if is_instance_valid(b) and not b.is_exploding and b.stats and production_ids.has(b.stats.id) and game._is_constructed(b):
			alive_sides[alliance_side_key(int(b.team))] = true
	if GameManager.campaign_mode:
		var mission: Dictionary = CampaignRef.mission_at(GameManager.campaign_mission)
		if not mission.is_empty():
			var local_team: int = GameManager.local_team
			var local_side := alliance_side_key(local_team)
			var local_alive: bool = alive_sides.has(local_side)
			var enemy_alive := false
			for side_key in alive_sides.keys():
				if str(side_key) != local_side:
					enemy_alive = true
			var enemy_team := 1 if local_team == 0 else 0
			var enemy_stats: Dictionary = game.match_stats.get(enemy_team, {})
			var campaign_state := {
				"player_won": local_alive and not enemy_alive,
				"local_alive": local_alive,
				"elapsed": game.elapsed_time,
				"enemy_buildings_lost": int(enemy_stats.get("buildings_lost", 0)),
			}
			if CampaignRef.objective_met(mission, campaign_state):
				campaign_end(game, true, mission)
			elif not local_alive:
				campaign_end(game, false, mission)
			return
	if alive_sides.size() == 1 and all_sides.size() > 1:
		var winning_side: String = alive_sides.keys()[0]
		var members := side_members(winning_side)
		var winner := members[0] if not members.is_empty() else 0
		var s: Dictionary = team_score(game, winner)
		var local_won := alliance_side_key(GameManager.local_team) == winning_side
		var title := "Team %s" % winning_side
		if GameManager.is_spectator:
			title = "SPECTATOR — " + title
		else:
			title = ("VICTORY — " if local_won else "DEFEAT — ") + title
		var detail := "Score %d (Military %d + Economy %d) | Units %d | Buildings %d | Duration %.1fs" % [
			int(s["total"]), int(s["military"]), int(s["economic"]),
			game._get_team_units(winner).size(), team_building_total(game, winner), game.elapsed_time,
		]
		show_match_end(game, title, detail)
		if not GameManager.is_spectator:
			AudioManager.play_bark(
				"victory" if local_won else "defeat",
				GameManager.faction_for_team(GameManager.local_team),
			)
		game.match_over = true
		GameManager.end_match(winner)
	elif alive_sides.is_empty() and all_sides.size() > 1:
		show_match_end(game, "DRAW", "All production capacity destroyed | Duration %.1fs" % game.elapsed_time)
		game.match_over = true
		GameManager.end_match(-1)
