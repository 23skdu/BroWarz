# scripts/core/ai_doctrine.gd
class_name AiDoctrine
extends RefCounted

## Per-faction AI doctrine tables extracted from AI (data only).

## Per-faction tactical doctrine parameters (corporations 0-3 and NPCs 4-7).
## Controls retreat discipline, wave aggression, flanking share, tech order,
## cloud usage, and defensive fortification preference.
static func doctrine(faction_id: int) -> Dictionary:
	match faction_id:
		Faction.Id.AERODYNE:
			return {
				"retreat_hp": 0.30,
				"wave_bias": 0,
				"flank_ratio": 0.40,
				"commit_ratio": 0.72,
				"prefer_clouds": true,
				"fortify_pref": "missile_tower",
				"tech_priority": ["railgun_cal", "super_heavy", "strategic_uplinks", "reactive_armor", "cloak_caps"],
			}
		Faction.Id.FERROCORE:
			return {
				"retreat_hp": 0.24,
				"wave_bias": 1,
				"flank_ratio": 0.20,
				"commit_ratio": 0.65,
				"prefer_clouds": false,
				"fortify_pref": "wall",
				"tech_priority": ["reactive_armor", "super_heavy", "railgun_cal", "strategic_uplinks", "cloak_caps"],
			}
		Faction.Id.PELAGIC:
			return {
				"retreat_hp": 0.28,
				"wave_bias": 0,
				"flank_ratio": 0.35,
				"commit_ratio": 0.70,
				"prefer_clouds": false,
				"fortify_pref": "missile_tower",
				"tech_priority": ["reactive_armor", "cloak_caps", "railgun_cal", "super_heavy", "strategic_uplinks"],
			}
		Faction.Id.VANGUARD:
			return {
				"retreat_hp": 0.32,
				"wave_bias": 0,
				"flank_ratio": 0.50,
				"commit_ratio": 0.75,
				"prefer_clouds": false,
				"fortify_pref": "missile_tower",
				"tech_priority": ["railgun_cal", "cloak_caps", "reactive_armor", "super_heavy", "strategic_uplinks"],
			}
		Faction.Id.VESPER:
			return {
				"retreat_hp": 0.34,
				"wave_bias": -1,
				"flank_ratio": 0.50,
				"commit_ratio": 0.72,
				"prefer_clouds": true,
				"fortify_pref": "missile_tower",
				"tech_priority": ["railgun_cal", "super_heavy", "strategic_uplinks", "reactive_armor", "cloak_caps"],
			}
		Faction.Id.THALASSA:
			return {
				"retreat_hp": 0.26,
				"wave_bias": 0,
				"flank_ratio": 0.35,
				"commit_ratio": 0.68,
				"prefer_clouds": false,
				"fortify_pref": "missile_tower",
				"tech_priority": ["reactive_armor", "railgun_cal", "super_heavy", "strategic_uplinks", "cloak_caps"],
			}
		Faction.Id.GRAVEBOUND:
			return {
				"retreat_hp": 0.15,
				"wave_bias": -1,
				"flank_ratio": 0.25,
				"commit_ratio": 0.50,
				"prefer_clouds": false,
				"fortify_pref": "wall",
				"tech_priority": ["reactive_armor", "super_heavy", "railgun_cal", "strategic_uplinks", "cloak_caps"],
			}
		Faction.Id.LUMEN:
			return {
				"retreat_hp": 0.38,
				"wave_bias": 0,
				"flank_ratio": 0.55,
				"commit_ratio": 0.85,
				"prefer_clouds": true,
				"fortify_pref": "missile_tower",
				"tech_priority": ["railgun_cal", "cloak_caps", "reactive_armor", "super_heavy", "strategic_uplinks"],
			}
	return {
		"retreat_hp": 0.28,
		"wave_bias": 0,
		"flank_ratio": 0.30,
		"commit_ratio": 0.68,
		"prefer_clouds": false,
		"fortify_pref": "missile_tower",
		"tech_priority": ["reactive_armor", "railgun_cal", "super_heavy", "cloak_caps", "strategic_uplinks"],
	}
