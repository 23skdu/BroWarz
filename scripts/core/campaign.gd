# scripts/core/campaign.gd
class_name Campaign
extends RefCounted

## Pure campaign definition + objective evaluation. The game scene
## feeds live state ({player_won, hq_alive, elapsed, enemy_buildings_lost})
## and Campaign decides whether the mission objective is met / failed.

static func missions() -> Array:
	return [
		{
			"id": "first_blood",
			"title": "First Blood",
			"briefing": "Destroy all enemy production capacity.",
			"objective": "eliminate",
			"difficulty": 0, # Easy
			"map_type": 0, # Desert
			"ai_faction": 1, # FerroCore
		},
		{
			"id": "hold_the_line",
			"title": "Hold the Line",
			"briefing": "Keep your HQ standing for 4 minutes.",
			"objective": "survive",
			"duration": 240.0,
			"difficulty": 1, # Normal
			"map_type": 2, # Forest
			"ai_faction": 3, # Vanguard
		},
		{
			"id": "break_their_back",
			"title": "Break Their Back",
			"briefing": "Destroy any 3 enemy buildings.",
			"objective": "destroy_buildings",
			"count": 3,
			"difficulty": 2, # Hard
			"map_type": 1, # Islands
			"ai_faction": 2, # Pelagic
		},
	]

static func mission_count() -> int:
	return missions().size()

static func mission_at(index: int) -> Dictionary:
	var all: Array = missions()
	if index < 0 or index >= all.size():
		return {}
	return all[index]

## Index of the next unplayed mission, or -1 when the campaign is done.
static func next_mission_index(completed: int) -> int:
	if completed < 0:
		completed = 0
	if completed >= mission_count():
		return -1
	return completed

## Objective met? `state` keys: player_won (elimination victory),
## local_alive (has completed production), elapsed (seconds),
## enemy_buildings_lost.
static func objective_met(mission: Dictionary, state: Dictionary) -> bool:
	if mission.is_empty():
		return false
	match str(mission.get("objective", "")):
		"eliminate":
			return bool(state.get("player_won", false))
		"survive":
			return bool(state.get("local_alive", false)) and float(state.get("elapsed", 0.0)) >= float(mission.get("duration", 240.0))
		"destroy_buildings":
			return int(state.get("enemy_buildings_lost", 0)) >= int(mission.get("count", 3))
	return false
