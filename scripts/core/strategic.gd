# scripts/core/strategic.gd
class_name Strategic
extends RefCounted

const NUKE_WARNING_SECONDS: float = 5.0

static func nuke_fallout_radius(base_radius: int, yield_mult: float = 1.0) -> int:
	return int(round(base_radius * yield_mult))

static func orbital_laser_damage(base: float, geothermal: float) -> float:
	# More geothermal -> stronger beam, but capped at +200%: hoarded stockpile
	# must not scale the strike without bound.
	return base * (1.0 + clampf(geothermal, 0.0, 2000.0) / 1000.0)

static func creates_fallout(weapon: String) -> bool:
	return weapon == "nuke"
