# scripts/core/unit_visual_detail.gd
class_name UnitVisualDetail
extends RefCounted

## Per-unit-id detailed sprite drawing (the big match-based painter
## extracted from UnitVisual). Pixel helpers stay on UnitVisual.

static func draw_detailed_unit(
	img: Image, unit_id: String, _unit_class: int, state: int, c: int,
	outline: Color, dark: Color, mid: Color, bright: Color, trim: Color,
	steel: Color, gunmetal: Color, tread: Color, visor: Color,
	recoil: int, leg_shift: int
) -> bool:
	match unit_id:
		"riflebot":
			# Articulated line-infantry combat android with pauldrons, visor & assault rifle
			UnitVisual._fill_rect(img, c - 9, c - 13, 18, 26, outline)
			UnitVisual._fill_rect(img, c - 6 + leg_shift, c - 14, 7, 5, tread)
			UnitVisual._fill_rect(img, c - 6 - leg_shift, c + 9, 7, 5, tread)
			UnitVisual._fill_rect(img, c - 8, c - 11, 15, 22, dark)
			UnitVisual._fill_rect(img, c - 6, c - 9, 11, 4, bright)
			UnitVisual._fill_rect(img, c - 6, c + 5, 11, 4, bright)
			UnitVisual._fill_circle(img, c, c, 7, outline)
			UnitVisual._fill_circle(img, c, c, 6, mid)
			UnitVisual._fill_rect(img, c + 2, c - 3, 4, 6, visor)
			# Assault rifle + barrel
			UnitVisual._fill_rect(img, c + 1 - recoil, c + 3, 17, 5, outline)
			UnitVisual._fill_rect(img, c + 2 - recoil, c + 4, 15, 3, steel)
			UnitVisual._fill_rect(img, c + 4 - recoil, c + 4, 5, 3, gunmetal)
		"heavybot":
			# Heavy mountain-assault juggernaut exo-suit with dual pauldrons & rotary autocannon
			UnitVisual._fill_rect(img, c - 12, c - 15, 24, 30, outline)
			UnitVisual._fill_rect(img, c - 8 + leg_shift, c - 16, 9, 5, tread)
			UnitVisual._fill_rect(img, c - 8 - leg_shift, c + 11, 9, 5, tread)
			UnitVisual._fill_rect(img, c - 10, c - 13, 19, 26, dark)
			UnitVisual._fill_rect(img, c - 8, c - 11, 15, 22, mid)
			UnitVisual._fill_rect(img, c - 6, c - 12, 10, 3, trim)
			UnitVisual._fill_rect(img, c - 6, c + 9, 10, 3, trim)
			UnitVisual._fill_circle(img, c + 1, c, 7, bright)
			UnitVisual._fill_rect(img, c + 3, c - 4, 4, 8, visor)
			UnitVisual._fill_rect(img, c + 3 - recoil, c + 3, 18, 7, outline)
			UnitVisual._fill_rect(img, c + 4 - recoil, c + 4, 16, 5, steel)
		"sapperbot":
			# Combat demolition engineer with hazard charge Satchel & heavy breaching clamp
			UnitVisual._fill_rect(img, c - 13, c - 12, 23, 24, outline)
			UnitVisual._fill_rect(img, c - 5 + leg_shift, c - 13, 6, 4, tread)
			UnitVisual._fill_rect(img, c - 5 - leg_shift, c + 9, 6, 4, tread)
			UnitVisual._fill_rect(img, c - 12, c - 8, 6, 16, Color(0.95, 0.72, 0.15, 1.0))
			UnitVisual._fill_rect(img, c - 11, c - 6, 4, 4, gunmetal)
			UnitVisual._fill_rect(img, c - 11, c + 2, 4, 4, gunmetal)
			UnitVisual._fill_rect(img, c - 6, c - 10, 14, 20, dark)
			UnitVisual._fill_circle(img, c, c, 6, mid)
			UnitVisual._fill_rect(img, c + 2, c - 3, 3, 6, visor)
			UnitVisual._fill_rect(img, c + 4 - recoil, c - 5, 13, 10, outline)
			UnitVisual._fill_rect(img, c + 5 - recoil, c - 4, 11, 3, steel)
			UnitVisual._fill_rect(img, c + 5 - recoil, c + 1, 11, 3, steel)
		"stealthbot":
			# Sleek recon/ambush infiltrator with swept cloak fins & twin energy blades
			UnitVisual._fill_rect(img, c - 9, c - 13, 18, 26, outline)
			UnitVisual._fill_rect(img, c - 7, c - 11, 13, 22, dark)
			UnitVisual._fill_rect(img, c - 5, c - 8, 9, 16, mid)
			UnitVisual._fill_circle(img, c, c, 5, bright)
			UnitVisual._fill_rect(img, c + 1, c - 3, 4, 6, visor)
			UnitVisual._fill_rect(img, c + 3 - recoil, c - 9, 15, 4, outline)
			UnitVisual._fill_rect(img, c + 4 - recoil, c - 8, 13, 2, trim)
			UnitVisual._fill_rect(img, c + 3 - recoil, c + 5, 15, 4, outline)
			UnitVisual._fill_rect(img, c + 4 - recoil, c + 6, 13, 2, trim)
		"sniperbot":
			# Long-range sharpshooter with stabilized bipod rail-rifle & optical scope
			UnitVisual._fill_rect(img, c - 9, c - 11, 18, 22, outline)
			UnitVisual._fill_rect(img, c - 7, c - 9, 14, 18, dark)
			UnitVisual._fill_circle(img, c - 1, c, 6, mid)
			UnitVisual._fill_rect(img, c + 1, c - 4, 4, 4, visor)
			UnitVisual._fill_rect(img, c + 1 - recoil, c - 2, 22, 5, outline)
			UnitVisual._fill_rect(img, c + 2 - recoil, c - 1, 20, 3, steel)
			UnitVisual._fill_rect(img, c + 6 - recoil, c - 4, 6, 2, trim)
		"rocketbot":
			# Anti-armor specialist with shoulder-mounted heavy tandem missile tube
			UnitVisual._fill_rect(img, c - 9, c - 12, 18, 24, outline)
			UnitVisual._fill_rect(img, c - 7, c - 10, 14, 20, dark)
			UnitVisual._fill_circle(img, c, c - 1, 6, mid)
			UnitVisual._fill_rect(img, c + 2, c - 4, 3, 5, visor)
			UnitVisual._fill_rect(img, c - 8 - recoil, c + 1, 24, 9, outline)
			UnitVisual._fill_rect(img, c - 7 - recoil, c + 2, 22, 7, gunmetal)
			UnitVisual._fill_rect(img, c + 11 - recoil, c + 2, 4, 7, Color(0.95, 0.35, 0.18, 1.0))
			UnitVisual._fill_rect(img, c - 2 - recoil, c + 3, 8, 3, trim)
		"medicbot", "engineerbot", "adv_engineerbot":
			# Unified worker: hardening gantry frame, hazard beacon, welding arm,
			# and a high-visibility cross/ledger for field repair, capture and build.
			UnitVisual._fill_rect(img, c - 11, c - 12, 22, 24, outline)
			UnitVisual._fill_rect(img, c - 9, c - 10, 18, 20, dark)
			UnitVisual._fill_rect(img, c - 7, c - 8, 14, 16, mid)
			UnitVisual._fill_rect(img, c - 2, c - 6, 4, 12, Color(0.96, 0.99, 0.98, 1.0))
			UnitVisual._fill_rect(img, c - 6, c - 2, 12, 4, Color(0.96, 0.99, 0.98, 1.0))
			UnitVisual._fill_rect(img, c - 6, c - 10, 10, 3, trim)
			UnitVisual._fill_rect(img, c - 6, c + 8, 10, 3, trim)
		"apc":
			# 6x6 Armored Personnel Carrier with Troop Compartment & roof autocannon
			UnitVisual._fill_rect(img, c - 16, c - 12, 32, 24, outline)
			for wx in [-12, -2, 8]:
				UnitVisual._fill_rect(img, c + wx, c - 14, 6, 3, tread)
				UnitVisual._fill_rect(img, c + wx, c + 11, 6, 3, tread)
			UnitVisual._fill_rect(img, c - 14, c - 10, 28, 20, dark)
			UnitVisual._fill_rect(img, c - 11, c - 8, 22, 16, mid)
			UnitVisual._fill_rect(img, c - 9, c - 5, 6, 10, trim)
			UnitVisual._fill_circle(img, c + 2, c, 5, bright)
			UnitVisual._fill_rect(img, c + 4 - recoil, c - 2, 13, 4, steel)
		"light_mech":
			# Fast bipedal scout walker with reverse-joint legs & twin chin autocannons
			UnitVisual._fill_rect(img, c - 12, c - 14, 24, 28, outline)
			UnitVisual._fill_rect(img, c - 8 + leg_shift, c - 15, 10, 4, gunmetal)
			UnitVisual._fill_rect(img, c - 8 - leg_shift, c + 11, 10, 4, gunmetal)
			UnitVisual._fill_rect(img, c - 10, c - 10, 18, 20, dark)
			UnitVisual._fill_rect(img, c - 7, c - 8, 13, 16, mid)
			UnitVisual._fill_circle(img, c, c, 5, bright)
			UnitVisual._fill_rect(img, c + 2, c - 3, 4, 6, visor)
			UnitVisual._fill_rect(img, c + 5 - recoil, c - 7, 13, 3, steel)
			UnitVisual._fill_rect(img, c + 5 - recoil, c + 4, 13, 3, steel)
		"light_tank":
			# Fast reconnaissance tank with compact tracks, sloped glacis & rapid cannon
			UnitVisual._fill_rect(img, c - 15, c - 12, 30, 24, outline)
			UnitVisual._fill_rect(img, c - 14, c - 11, 28, 4, tread)
			UnitVisual._fill_rect(img, c - 14, c + 7, 28, 4, tread)
			UnitVisual._fill_rect(img, c - 12, c - 7, 24, 14, dark)
			UnitVisual._fill_rect(img, c - 9, c - 5, 18, 10, mid)
			UnitVisual._fill_rect(img, c - 7, c - 4, 3, 8, trim)
			UnitVisual._fill_circle(img, c - 1 - recoil, c, 6, bright)
			UnitVisual._fill_rect(img, c + 3 - recoil, c - 2, 15, 4, steel)
		"mbt":
			# Main Battle Tank with heavy armored skirts, reactive glacis, turret & 120mm cannon
			UnitVisual._fill_rect(img, c - 18, c - 14, 36, 28, outline)
			UnitVisual._fill_rect(img, c - 16, c - 13, 32, 5, tread)
			UnitVisual._fill_rect(img, c - 16, c + 8, 32, 5, tread)
			UnitVisual._fill_rect(img, c - 14, c - 8, 28, 16, dark)
			UnitVisual._fill_rect(img, c - 11, c - 6, 22, 12, mid)
			UnitVisual._fill_rect(img, c - 9, c - 5, 4, 10, trim)
			UnitVisual._fill_circle(img, c - 1 - recoil, c, 7, outline)
			UnitVisual._fill_circle(img, c - 1 - recoil, c, 6, bright)
			UnitVisual._fill_rect(img, c + 3 - recoil, c - 3, 19, 6, outline)
			UnitVisual._fill_rect(img, c + 4 - recoil, c - 2, 17, 4, steel)
		"heavy_tank":
			# Twin-barrel siege mammoth tank with wide armored tracks & reinforced turret
			UnitVisual._fill_rect(img, c - 20, c - 16, 40, 32, outline)
			UnitVisual._fill_rect(img, c - 18, c - 15, 36, 6, tread)
			UnitVisual._fill_rect(img, c - 18, c + 9, 36, 6, tread)
			UnitVisual._fill_rect(img, c - 16, c - 9, 32, 18, dark)
			UnitVisual._fill_rect(img, c - 13, c - 7, 26, 14, mid)
			UnitVisual._fill_rect(img, c - 11, c - 6, 5, 12, trim)
			UnitVisual._fill_rect(img, c - 7 - recoil, c - 6, 14, 12, bright)
			UnitVisual._fill_rect(img, c + 5 - recoil, c - 5, 18, 4, steel)
			UnitVisual._fill_rect(img, c + 5 - recoil, c + 1, 18, 4, steel)
		"artillery":
			# Self-Propelled Siege Howitzer with rear recoil spades & long heavy barrel
			UnitVisual._fill_rect(img, c - 18, c - 13, 34, 26, outline)
			UnitVisual._fill_rect(img, c - 16, c - 12, 30, 4, tread)
			UnitVisual._fill_rect(img, c - 16, c + 8, 30, 4, tread)
			UnitVisual._fill_rect(img, c - 15, c - 8, 26, 16, dark)
			UnitVisual._fill_rect(img, c - 12, c - 6, 18, 12, mid)
			UnitVisual._fill_rect(img, c - 10, c - 4, 5, 8, trim)
			UnitVisual._fill_rect(img, c - 4 - recoil, c - 3, 26, 6, outline)
			UnitVisual._fill_rect(img, c - 3 - recoil, c - 2, 24, 4, steel)
		"aa_vehicle":
			# Mobile Air-Defense Flak platform with quad autocannons & rotating radar dish
			UnitVisual._fill_rect(img, c - 16, c - 13, 32, 26, outline)
			UnitVisual._fill_rect(img, c - 15, c - 12, 30, 4, tread)
			UnitVisual._fill_rect(img, c - 15, c + 8, 30, 4, tread)
			UnitVisual._fill_rect(img, c - 13, c - 8, 26, 16, dark)
			UnitVisual._fill_rect(img, c - 10, c - 6, 20, 12, mid)
			UnitVisual._fill_circle(img, c - 2, c, 6, bright)
			UnitVisual._fill_rect(img, c - 6, c - 5, 3, 10, trim)
			UnitVisual._fill_rect(img, c + 3 - recoil, c - 6, 15, 3, steel)
			UnitVisual._fill_rect(img, c + 3 - recoil, c + 3, 15, 3, steel)
		"heavy_mech":
			# Colossal Assault Killer Mech with shoulder missile pods, reactor core & dual heavy lasers
			UnitVisual._fill_rect(img, c - 16, c - 18, 32, 36, outline)
			UnitVisual._fill_rect(img, c - 10 + leg_shift, c - 19, 12, 5, tread)
			UnitVisual._fill_rect(img, c - 10 - leg_shift, c + 14, 12, 5, tread)
			UnitVisual._fill_rect(img, c - 14, c - 15, 26, 30, dark)
			UnitVisual._fill_rect(img, c - 11, c - 12, 20, 24, mid)
			UnitVisual._fill_rect(img, c - 9, c - 14, 12, 4, trim)
			UnitVisual._fill_rect(img, c - 9, c + 10, 12, 4, trim)
			UnitVisual._fill_circle(img, c, c, 7, outline)
			UnitVisual._fill_circle(img, c, c, 6, bright)
			UnitVisual._fill_circle(img, c, c, 3, visor)
			UnitVisual._fill_rect(img, c + 6 - recoil, c - 11, 16, 5, steel)
			UnitVisual._fill_rect(img, c + 6 - recoil, c + 6, 16, 5, steel)
		"siege_mech":
			# Quad-legged Bombardment Mech with dorsal plasma mortar & twin thermal cannons
			UnitVisual._fill_rect(img, c - 17, c - 17, 34, 34, outline)
			UnitVisual._fill_rect(img, c - 15, c - 15, 30, 30, dark)
			UnitVisual._fill_rect(img, c - 12, c - 12, 24, 24, mid)
			UnitVisual._fill_rect(img, c - 8, c - 10, 14, 4, trim)
			UnitVisual._fill_rect(img, c - 8, c + 6, 14, 4, trim)
			UnitVisual._fill_circle(img, c - 2, c, 7, bright)
			UnitVisual._fill_rect(img, c + 2 - recoil, c - 4, 20, 8, outline)
			UnitVisual._fill_rect(img, c + 3 - recoil, c - 3, 18, 6, steel)
		"patrol_boat":
			# Fast Naval Patrol Gunboat with pointed bow, bridge & bow autocannon
			UnitVisual._fill_rect(img, c - 17, c - 8, 34, 16, outline)
			UnitVisual._fill_rect(img, c - 15, c - 6, 30, 12, dark)
			UnitVisual._fill_rect(img, c - 11, c - 4, 22, 8, mid)
			UnitVisual._fill_rect(img, c - 6, c - 3, 7, 6, trim)
			UnitVisual._fill_rect(img, c + 4 - recoil, c - 2, 12, 4, steel)
			if state == UnitVisual.AnimState.MOVE:
				UnitVisual._fill_rect(img, c - 20, c - 5 + leg_shift, 4, 10, Color(0.82, 0.96, 1.0, 0.88))
		"corvette":
			# Guided-Missile Corvette with VLS cells, stealth superstructure & twin gun mount
			UnitVisual._fill_rect(img, c - 19, c - 9, 38, 18, outline)
			UnitVisual._fill_rect(img, c - 17, c - 7, 34, 14, dark)
			UnitVisual._fill_rect(img, c - 13, c - 5, 26, 10, mid)
			UnitVisual._fill_rect(img, c - 8, c - 4, 8, 8, bright)
			UnitVisual._fill_rect(img, c + 2, c - 3, 6, 6, trim)
			UnitVisual._fill_rect(img, c + 8 - recoil, c - 2, 12, 4, steel)
		"attack_sub":
			# Tear-drop fast attack submarine with diving planes, conning tower & torpedo tubes
			UnitVisual._fill_rect(img, c - 18, c - 6, 36, 12, outline)
			UnitVisual._fill_rect(img, c - 16, c - 5, 32, 10, dark)
			UnitVisual._fill_rect(img, c - 12, c - 3, 24, 6, mid)
			UnitVisual._fill_rect(img, c + 2, c - 8, 5, 16, dark)
			UnitVisual._fill_rect(img, c - 3, c - 2, 8, 4, trim)
		"ballistic_sub":
			# Strategic boomer submarine with elongated missile deck & dual rows of silo hatches
			UnitVisual._fill_rect(img, c - 21, c - 8, 42, 16, outline)
			UnitVisual._fill_rect(img, c - 19, c - 6, 38, 12, dark)
			UnitVisual._fill_rect(img, c - 15, c - 4, 30, 8, mid)
			for sx in [-10, -4, 2, 8]:
				UnitVisual._fill_rect(img, c + sx, c - 3, 3, 2, trim)
				UnitVisual._fill_rect(img, c + sx, c + 1, 3, 2, trim)
			UnitVisual._fill_rect(img, c + 10, c - 2, 6, 4, bright)
		"landing_craft":
			# Amphibious assault transport with bow ramp, open cargo bay & twin stern thrusters
			UnitVisual._fill_rect(img, c - 18, c - 11, 36, 22, outline)
			UnitVisual._fill_rect(img, c - 16, c - 9, 32, 18, dark)
			UnitVisual._fill_rect(img, c - 12, c - 6, 22, 12, gunmetal)
			UnitVisual._fill_rect(img, c - 14, c - 8, 26, 2, mid)
			UnitVisual._fill_rect(img, c - 14, c + 6, 26, 2, mid)
			UnitVisual._fill_rect(img, c + 12, c - 7, 4, 14, steel)
			UnitVisual._fill_rect(img, c - 10, c - 3, 6, 6, trim)
		"hovercraft":
			# Amphibious air-cushion assault craft with rubber skirt, deck cabin & twin rear fans
			UnitVisual._fill_rect(img, c - 18, c - 13, 36, 26, outline)
			UnitVisual._fill_rect(img, c - 16, c - 11, 32, 22, tread)
			UnitVisual._fill_rect(img, c - 13, c - 8, 26, 16, dark)
			UnitVisual._fill_rect(img, c - 10, c - 6, 20, 12, mid)
			UnitVisual._fill_rect(img, c - 14, c - 7, 4, 5, steel)
			UnitVisual._fill_rect(img, c - 14, c + 2, 4, 5, steel)
			UnitVisual._fill_rect(img, c - 2, c - 4, 8, 8, trim)
			UnitVisual._fill_rect(img, c + 6 - recoil, c - 2, 11, 4, steel)
		"cruiser":
			# Naval Guided-Missile Cruiser with helipad, radar mast & fore/aft turrets
			UnitVisual._fill_rect(img, c - 21, c - 9, 42, 18, outline)
			UnitVisual._fill_rect(img, c - 19, c - 7, 38, 14, dark)
			UnitVisual._fill_rect(img, c - 15, c - 5, 30, 10, mid)
			UnitVisual._fill_rect(img, c - 6, c - 4, 12, 8, bright)
			UnitVisual._fill_rect(img, c - 2, c - 3, 4, 6, trim)
			UnitVisual._fill_rect(img, c + 9 - recoil, c - 2, 11, 4, steel)
			UnitVisual._fill_rect(img, c - 16, c - 2, 8, 4, steel)
		"battleship":
			# Heavy dreadnought battleship with broad beam, armored citadel & triple heavy gun turrets
			UnitVisual._fill_rect(img, c - 22, c - 11, 44, 22, outline)
			UnitVisual._fill_rect(img, c - 20, c - 9, 40, 18, dark)
			UnitVisual._fill_rect(img, c - 16, c - 7, 32, 14, mid)
			UnitVisual._fill_rect(img, c - 8, c - 5, 14, 10, bright)
			UnitVisual._fill_rect(img, c - 4, c - 4, 6, 8, trim)
			# Fore and aft multi-barrel turrets
			UnitVisual._fill_rect(img, c + 7 - recoil, c - 5, 14, 3, steel)
			UnitVisual._fill_rect(img, c + 7 - recoil, c - 1, 14, 3, steel)
			UnitVisual._fill_rect(img, c + 7 - recoil, c + 3, 14, 3, steel)
			UnitVisual._fill_rect(img, c - 18, c - 3, 9, 6, steel)
		"aircraft_carrier":
			# Fleet Aircraft Carrier with angled flight deck, runway striping & starboard island
			UnitVisual._fill_rect(img, c - 22, c - 12, 44, 24, outline)
			UnitVisual._fill_rect(img, c - 20, c - 10, 40, 20, dark)
			UnitVisual._fill_rect(img, c - 18, c - 8, 36, 16, gunmetal)
			# Flight deck centerline markings
			for rx in range(-14, 16, 6):
				UnitVisual._fill_rect(img, c + rx, c - 1, 4, 2, Color(0.95, 0.95, 0.95, 0.95))
			# Island superstructure + faction deck stripe
			UnitVisual._fill_rect(img, c - 6, c - 10, 14, 4, mid)
			UnitVisual._fill_rect(img, c - 4, c - 10, 8, 2, trim)
			UnitVisual._fill_rect(img, c - 16, c + 6, 32, 2, mid)
		"frogbot", "frogman":
			# Elite amphibious stealth frogbot with twin hydro-thruster tanks, dive fins & limpet demolition mine
			UnitVisual._fill_rect(img, c - 10, c - 9, 20, 18, outline)
			UnitVisual._fill_rect(img, c - 11 + leg_shift, c - 7, 5, 4, trim)
			UnitVisual._fill_rect(img, c - 11 - leg_shift, c + 3, 5, 4, trim)
			UnitVisual._fill_rect(img, c - 6, c - 7, 12, 14, dark)
			UnitVisual._fill_rect(img, c - 4, c - 5, 8, 10, mid)
			UnitVisual._fill_circle(img, c + 4, c, 4, bright)
			UnitVisual._fill_rect(img, c + 5, c - 2, 3, 4, visor)
		"scout_drone":
			# High-speed reconnaissance UAV with slender high-aspect wings & nose camera pod
			UnitVisual._fill_rect(img, c - 6, c - 18, 12, 36, outline)
			UnitVisual._fill_rect(img, c - 13, c - 4, 26, 8, outline)
			UnitVisual._fill_rect(img, c - 4, c - 16, 8, 32, dark)
			UnitVisual._fill_rect(img, c - 3, c - 14, 6, 28, mid)
			UnitVisual._fill_rect(img, c - 11, c - 3, 22, 6, bright)
			UnitVisual._fill_rect(img, c - 3, c - 16, 6, 3, trim)
			UnitVisual._fill_rect(img, c - 3, c + 13, 6, 3, trim)
			UnitVisual._fill_circle(img, c + 6, c, 3, visor)
		"fighter_drone":
			# Swept forward-delta Air Superiority Fighter with twin wingtip missiles & nose cannon
			UnitVisual._fill_rect(img, c - 10, c - 18, 18, 36, outline)
			UnitVisual._fill_rect(img, c - 16, c - 5, 32, 10, outline)
			UnitVisual._fill_rect(img, c - 8, c - 16, 14, 32, dark)
			UnitVisual._fill_rect(img, c - 6, c - 13, 10, 26, mid)
			UnitVisual._fill_rect(img, c - 14, c - 4, 28, 8, bright)
			UnitVisual._fill_rect(img, c - 8, c - 17, 10, 3, trim)
			UnitVisual._fill_rect(img, c - 8, c + 14, 10, 3, trim)
			UnitVisual._fill_rect(img, c + 3, c - 2, 7, 4, visor)
			UnitVisual._fill_rect(img, c + 12 - recoil, c - 1, 8, 2, steel)
		"bomber_drone":
			# Heavy flying-wing strategic strike bomber with twin engine nacelles & bomb bay
			UnitVisual._fill_rect(img, c - 14, c - 20, 26, 40, outline)
			UnitVisual._fill_rect(img, c - 12, c - 18, 22, 36, dark)
			UnitVisual._fill_rect(img, c - 9, c - 14, 16, 28, mid)
			UnitVisual._fill_rect(img, c - 5, c - 8, 12, 16, bright)
			UnitVisual._fill_rect(img, c - 8, c - 16, 8, 3, trim)
			UnitVisual._fill_rect(img, c - 8, c + 13, 8, 3, trim)
			UnitVisual._fill_rect(img, c + 6 - recoil, c - 3, 10, 6, steel)
		"awacs":
			# Airborne Early-Warning aircraft with large dorsal rotating radar rotodome
			UnitVisual._fill_rect(img, c - 8, c - 19, 16, 38, outline)
			UnitVisual._fill_rect(img, c - 17, c - 5, 34, 10, outline)
			UnitVisual._fill_rect(img, c - 6, c - 17, 12, 34, dark)
			UnitVisual._fill_rect(img, c - 15, c - 3, 30, 6, mid)
			UnitVisual._fill_circle(img, c - 1, c, 11, outline)
			UnitVisual._fill_circle(img, c - 1, c, 9, bright)
			UnitVisual._fill_rect(img, c - 9, c - 2, 16, 4, trim)
		# --- AI-only NPC faction hulls (IDs 4-7) ---
		"ufo_wisp":
			# Vesper Ascendancy: agile scout saucer with luminous lime rim & sensor dome
			var alien_glow := Color(0.78, 1.0, 0.31, 1.0)
			UnitVisual._fill_circle(img, c, c, 14, outline)
			UnitVisual._fill_circle(img, c, c, 12, dark)
			UnitVisual._fill_circle(img, c, c, 9, mid)
			UnitVisual._fill_circle(img, c + 1, c, 5, bright)
			UnitVisual._fill_circle(img, c + 1, c, 3, alien_glow)
			# Orbital sensor nodes around the saucer rim
			for pt in [Vector2i(10, 0), Vector2i(-10, 0), Vector2i(0, -10), Vector2i(0, 10)]:
				UnitVisual._fill_rect(img, c + pt.x - 1, c + pt.y - 1, 3, 3, alien_glow)
			UnitVisual._fill_rect(img, c + 10 - recoil, c - 1, 6, 2, trim)
		"ufo_talon":
			# Vesper Ascendancy: swept crescent-wing interceptor saucer with twin plasma prongs
			var alien_glow := Color(0.78, 1.0, 0.31, 1.0)
			UnitVisual._fill_circle(img, c - 2, c, 13, outline)
			UnitVisual._fill_rect(img, c - 6, c - 18, 18, 7, outline)
			UnitVisual._fill_rect(img, c - 6, c + 11, 18, 7, outline)
			UnitVisual._fill_rect(img, c + 6 - recoil, c - 16, 13, 5, outline)
			UnitVisual._fill_rect(img, c + 6 - recoil, c + 11, 13, 5, outline)
			UnitVisual._fill_circle(img, c - 2, c, 11, dark)
			UnitVisual._fill_rect(img, c - 4, c - 16, 14, 4, mid)
			UnitVisual._fill_rect(img, c - 4, c + 12, 14, 4, mid)
			UnitVisual._fill_rect(img, c + 7 - recoil, c - 15, 10, 3, alien_glow)
			UnitVisual._fill_rect(img, c + 7 - recoil, c + 12, 10, 3, alien_glow)
			UnitVisual._fill_circle(img, c - 1, c, 7, mid)
			UnitVisual._fill_circle(img, c, c, 4, bright)
			UnitVisual._fill_circle(img, c + 1, c, 2, alien_glow)
		"ufo_nova":
			# Vesper Ascendancy: massive ringed dreadnought saucer with 4 outer pylons & plasma core
			var alien_glow := Color(0.78, 1.0, 0.31, 1.0)
			UnitVisual._fill_circle(img, c, c, 20, outline)
			UnitVisual._fill_circle(img, c, c, 18, dark)
			UnitVisual._fill_circle(img, c, c, 15, mid)
			UnitVisual._fill_circle(img, c, c, 11, dark)
			UnitVisual._fill_circle(img, c, c, 9, bright)
			UnitVisual._fill_circle(img, c, c, 5, alien_glow)
			UnitVisual._fill_circle(img, c, c, 2, Color(1.0, 1.0, 0.92, 1.0))
			for px in [-15, 13]:
				UnitVisual._fill_rect(img, c + px, c - 3, 3, 6, trim)
			for py in [-15, 13]:
				UnitVisual._fill_rect(img, c - 3, c + py, 6, 3, trim)
			UnitVisual._fill_rect(img, c + 11 - recoil, c - 5, 10, 3, alien_glow)
			UnitVisual._fill_rect(img, c + 11 - recoil, c + 2, 10, 3, alien_glow)
		"abyssal_trireme":
			# Thalassa Dominion: armored Atlantean prow-ram warship with outrigger hydrofoils
			var aqua := Color(0.39, 1.0, 0.88, 1.0)
			UnitVisual._fill_rect(img, c - 20, c - 10, 38, 20, outline)
			UnitVisual._fill_rect(img, c - 8, c - 16, 16, 32, outline)
			UnitVisual._fill_rect(img, c + 14, c - 4, 9, 8, outline)
			UnitVisual._fill_rect(img, c - 18, c - 8, 34, 16, dark)
			UnitVisual._fill_rect(img, c - 6, c - 14, 12, 28, mid)
			UnitVisual._fill_rect(img, c - 14, c - 5, 26, 10, mid)
			UnitVisual._fill_rect(img, c + 12, c - 2, 10, 4, aqua)
			UnitVisual._fill_circle(img, c - 2, c, 5, bright)
			UnitVisual._fill_rect(img, c - 10, c - 14, 6, 3, aqua)
			UnitVisual._fill_rect(img, c - 10, c + 11, 6, 3, aqua)
			UnitVisual._fill_rect(img, c + 4 - recoil, c - 4, 12, 2, steel)
			UnitVisual._fill_rect(img, c + 4 - recoil, c + 2, 12, 2, steel)
		"leviathan_carrier":
			# Thalassa Dominion: twin-hulled Atlantean catamaran capital carrier with rune flight deck
			var aqua := Color(0.39, 1.0, 0.88, 1.0)
			UnitVisual._fill_rect(img, c - 22, c - 15, 44, 30, outline)
			UnitVisual._fill_rect(img, c - 20, c - 13, 40, 7, dark)
			UnitVisual._fill_rect(img, c - 20, c + 6, 40, 7, dark)
			UnitVisual._fill_rect(img, c - 18, c - 11, 36, 4, mid)
			UnitVisual._fill_rect(img, c - 18, c + 7, 36, 4, mid)
			UnitVisual._fill_rect(img, c - 16, c - 6, 32, 12, gunmetal)
			# Glowing Atlantean trident launch runes on deck
			UnitVisual._fill_rect(img, c - 12, c - 1, 24, 2, aqua)
			UnitVisual._fill_rect(img, c + 4, c - 4, 6, 2, aqua)
			UnitVisual._fill_rect(img, c + 4, c + 2, 6, 2, aqua)
			UnitVisual._fill_rect(img, c - 14, c - 5, 7, 10, bright)
			UnitVisual._fill_rect(img, c - 12, c - 3, 3, 6, trim)
		"nereid_raider":
			# Thalassa Dominion: razor-fast Atlantean hydro-dart skiff with swept fins
			var aqua := Color(0.39, 1.0, 0.88, 1.0)
			UnitVisual._fill_rect(img, c - 17, c - 6, 34, 12, outline)
			UnitVisual._fill_rect(img, c - 14, c - 13, 12, 26, outline)
			UnitVisual._fill_rect(img, c - 15, c - 4, 30, 8, dark)
			UnitVisual._fill_rect(img, c - 12, c - 11, 8, 22, mid)
			UnitVisual._fill_rect(img, c - 8, c - 3, 22, 6, bright)
			UnitVisual._fill_rect(img, c + 8 - recoil, c - 1, 11, 2, aqua)
			UnitVisual._fill_rect(img, c - 12, c - 10, 4, 3, aqua)
			UnitVisual._fill_rect(img, c - 12, c + 7, 4, 3, aqua)
		"bone_legionary":
			# Gravebound Legion: skeletal line soldier with skull helm, bone shield & glaive
			var bone := Color(0.85, 0.79, 0.64, 1.0)
			UnitVisual._fill_rect(img, c - 9, c - 13, 18, 26, outline)
			UnitVisual._fill_rect(img, c - 6 + leg_shift, c - 14, 7, 4, bone)
			UnitVisual._fill_rect(img, c - 6 - leg_shift, c + 10, 7, 4, bone)
			UnitVisual._fill_rect(img, c - 7, c - 10, 13, 20, dark)
			# Ribbed skeletal armor bars
			for ry in [-7, -2, 3]:
				UnitVisual._fill_rect(img, c - 5, c + ry, 9, 2, bone)
			# Left-flank tower shield
			UnitVisual._fill_rect(img, c - 1, c - 14, 12, 6, outline)
			UnitVisual._fill_rect(img, c, c - 13, 10, 4, mid)
			UnitVisual._fill_rect(img, c + 2, c - 12, 6, 2, bone)
			# Skull helmet with glowing olive visor eyes
			UnitVisual._fill_circle(img, c, c, 6, outline)
			UnitVisual._fill_circle(img, c, c, 5, bone)
			UnitVisual._fill_rect(img, c + 2, c - 3, 2, 2, bright)
			UnitVisual._fill_rect(img, c + 2, c + 1, 2, 2, bright)
			# Bone glaive rifle
			UnitVisual._fill_rect(img, c + 2 - recoil, c + 4, 18, 4, outline)
			UnitVisual._fill_rect(img, c + 3 - recoil, c + 5, 16, 2, bone)
		"ghoul_stalker":
			# Gravebound Legion: hunched undead stalker with dorsal bone spikes & toxic claws
			var bone := Color(0.85, 0.79, 0.64, 1.0)
			UnitVisual._fill_rect(img, c - 11, c - 11, 20, 22, outline)
			UnitVisual._fill_rect(img, c - 9, c - 9, 16, 18, dark)
			UnitVisual._fill_rect(img, c - 7, c - 5, 12, 10, mid)
			# Dorsal spine ridges
			for sx in [-8, -4, 0]:
				UnitVisual._fill_rect(img, c + sx, c - 2, 2, 4, bone)
			UnitVisual._fill_circle(img, c + 3, c, 5, bone)
			UnitVisual._fill_rect(img, c + 5, c - 2, 2, 4, bright)
			# Twin toxic scythe-blades
			UnitVisual._fill_rect(img, c + 4 - recoil, c - 12, 16, 4, outline)
			UnitVisual._fill_rect(img, c + 5 - recoil, c - 11, 14, 2, bright)
			UnitVisual._fill_rect(img, c + 4 - recoil, c + 8, 16, 4, outline)
			UnitVisual._fill_rect(img, c + 5 - recoil, c + 9, 14, 2, bright)
		"lichen_colossus":
			# Gravebound Legion: colossal ossuary siege juggernaut with mossy pauldrons & furnace core
			var bone := Color(0.85, 0.79, 0.64, 1.0)
			UnitVisual._fill_rect(img, c - 17, c - 19, 34, 38, outline)
			UnitVisual._fill_rect(img, c - 11 + leg_shift, c - 20, 12, 5, tread)
			UnitVisual._fill_rect(img, c - 11 - leg_shift, c + 15, 12, 5, tread)
			UnitVisual._fill_rect(img, c - 15, c - 16, 28, 32, dark)
			UnitVisual._fill_rect(img, c - 12, c - 14, 22, 28, mid)
			# Bone rib pauldrons
			UnitVisual._fill_rect(img, c - 10, c - 15, 14, 5, bone)
			UnitVisual._fill_rect(img, c - 10, c + 10, 14, 5, bone)
			# Glowing necrotic core
			UnitVisual._fill_circle(img, c - 1, c, 7, outline)
			UnitVisual._fill_circle(img, c - 1, c, 5, bright)
			UnitVisual._fill_circle(img, c - 1, c, 2, trim)
			# Giant siege maul + mortar arm
			UnitVisual._fill_rect(img, c + 6 - recoil, c - 12, 16, 6, outline)
			UnitVisual._fill_rect(img, c + 7 - recoil, c - 11, 14, 4, bone)
			UnitVisual._fill_rect(img, c + 6 - recoil, c + 6, 16, 6, outline)
			UnitVisual._fill_rect(img, c + 7 - recoil, c + 7, 14, 4, gunmetal)
		"lumen_operative":
			# Lumen Cabal: hooded gold-trimmed infiltrator with glowing violet psi-blades
			var violet := Color(0.61, 0.48, 1.0, 1.0)
			UnitVisual._fill_rect(img, c - 10, c - 13, 20, 26, outline)
			UnitVisual._fill_rect(img, c - 8, c - 11, 16, 22, dark)
			UnitVisual._fill_rect(img, c - 6, c - 9, 12, 18, mid)
			UnitVisual._fill_rect(img, c - 8, c - 11, 4, 22, violet)
			# Shrouded cowl with single radiant eye
			UnitVisual._fill_circle(img, c + 1, c, 6, outline)
			UnitVisual._fill_circle(img, c + 1, c, 5, dark)
			UnitVisual._fill_circle(img, c + 3, c, 2, bright)
			# Twin violet energy blades
			UnitVisual._fill_rect(img, c + 4 - recoil, c - 9, 15, 3, violet)
			UnitVisual._fill_rect(img, c + 4 - recoil, c + 6, 15, 3, violet)
		"lumen_oracle":
			# Lumen Cabal: floating gilded All-Seeing Eye construct with cardinal obelisks
			var violet := Color(0.61, 0.48, 1.0, 1.0)
			UnitVisual._fill_circle(img, c, c, 15, outline)
			UnitVisual._fill_circle(img, c, c, 13, dark)
			UnitVisual._fill_rect(img, c - 10, c - 10, 20, 20, mid)
			# All-seeing central eye
			UnitVisual._fill_circle(img, c, c, 8, outline)
			UnitVisual._fill_circle(img, c, c, 7, Color(0.98, 0.96, 0.88, 1.0))
			UnitVisual._fill_circle(img, c + 1, c, 4, violet)
			UnitVisual._fill_circle(img, c + 2, c, 2, outline)
			# Four floating cardinal obelisk pylons
			for pt in [Vector2i(0, -18), Vector2i(0, 16), Vector2i(-18, 0), Vector2i(16, 0)]:
				UnitVisual._fill_rect(img, c + pt.x - 2, c + pt.y - 2, 5, 5, outline)
				UnitVisual._fill_rect(img, c + pt.x - 1, c + pt.y - 1, 3, 3, bright)
		"lumen_enforcer":
			# Lumen Cabal: heavy gilded pyramid-turret shock enforcer with twin energy lances
			var violet := Color(0.61, 0.48, 1.0, 1.0)
			UnitVisual._fill_rect(img, c - 19, c - 15, 38, 30, outline)
			UnitVisual._fill_rect(img, c - 17, c - 14, 34, 5, tread)
			UnitVisual._fill_rect(img, c - 17, c + 9, 34, 5, tread)
			UnitVisual._fill_rect(img, c - 15, c - 9, 30, 18, dark)
			UnitVisual._fill_rect(img, c - 12, c - 7, 24, 14, mid)
			UnitVisual._fill_rect(img, c - 10, c - 5, 6, 10, violet)
			# Pyramid turret cap with radiant eye
			UnitVisual._fill_rect(img, c - 6 - recoil, c - 6, 13, 12, outline)
			UnitVisual._fill_rect(img, c - 5 - recoil, c - 5, 11, 10, bright)
			UnitVisual._fill_circle(img, c - recoil, c, 3, violet)
			# Twin golden energy lances
			UnitVisual._fill_rect(img, c + 6 - recoil, c - 6, 16, 3, trim)
			UnitVisual._fill_rect(img, c + 6 - recoil, c + 3, 16, 3, trim)
		_:
			return false
	return true
