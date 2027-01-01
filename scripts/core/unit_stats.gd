# scripts/core/unit_stats.gd
class_name UnitStats
extends Resource

@export var id: String = ""
@export var display_name: String = ""
@export var hp: int = 100
@export var speed: float = 100.0
@export var armor_class: int = 0 # Damage.ArmorClass
@export var damage_type: int = 0 # Damage.DamageType
@export var base_damage: int = 10
@export var range_px: float = 200.0
@export var sight: float = 300.0
@export var cost_oil: int = 0
@export var cost_iron: int = 0
@export var cost_geo: int = 0
@export var cost_food: int = 0
@export var build_time: float = 5.0
@export var unit_class: int = 0 # 0 infantry 1 vehicle 2 naval 3 air
@export var stealth: bool = false
@export var can_build: bool = false
## AI-only hulls belong to the four non-player factions (4-7). They stay in
## the shared registry so saves/replays and combat code can resolve them, but
## human teams must never be able to train them.
@export var ai_only: bool = false
@export var native_faction: int = -1
## Population slots this unit consumes against the team's food-derived cap.
@export var pop_cost: int = 1
## Seconds between shots (per-hull fire rate; artillery/battleships are
## deliberately slower than the old universal 0.8s).
@export var cooldown: float = 0.8

func cost_dict() -> Dictionary:
	return {"oil": cost_oil, "iron": cost_iron, "geo": cost_geo, "food": cost_food}
