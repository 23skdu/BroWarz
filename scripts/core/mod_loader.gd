# scripts/core/mod_loader.gd
class_name ModLoader
extends RefCounted

## User mod loader: JSON files in user://mods/*.json may override unit
## stats from the registry. Format:
##   {"units": {"riflebot": {"hp": 120, "cost_iron": 40, "speed": 140.0}}}
## Allowed fields (all clamped): hp, base_damage (alias "damage"),
## speed, range_px (alias "range"), sight, build_time,
## cost_oil/cost_iron/cost_geo/cost_food. Unknown units are skipped;
## unknown fields ignored. Malformed files are skipped, never fatal.

const MODS_DIR: String = "user://mods"
const MAX_MOD_FILES: int = 32
const MAX_MOD_BYTES: int = 262144

const INT_FIELDS := {
	"hp": [1, 100000],
	"base_damage": [0, 10000],
	"sight": [0, 4000],
	"cost_oil": [0, 100000],
	"cost_iron": [0, 100000],
	"cost_geo": [0, 100000],
	"cost_food": [0, 100000],
}
const FLOAT_FIELDS := {
	"speed": [1.0, 1000.0],
	"range_px": [10.0, 2000.0],
	"build_time": [0.1, 120.0],
}
const FIELD_ALIASES := {"damage": "base_damage", "range": "range_px"}

static func list_mod_files(dir: String = MODS_DIR) -> Array[String]:
	var out: Array[String] = []
	var access := DirAccess.open(dir)
	if access == null:
		return out
	for name in access.get_files():
		if name.to_lower().ends_with(".json"):
			out.append(name)
	out.sort()
	if out.size() > MAX_MOD_FILES:
		out.resize(MAX_MOD_FILES)
	return out

static func parse_mod_text(text: String) -> Dictionary:
	if text.length() > MAX_MOD_BYTES:
		return {"ok": false, "reason": "mod file too large (%d bytes)" % text.length()}
	var json := JSON.new()
	if json.parse(text) != OK:
		return {"ok": false, "reason": "invalid JSON"}
	if not (json.data is Dictionary):
		return {"ok": false, "reason": "mod root must be a JSON object"}
	return {"ok": true, "data": json.data}

## Apply one parsed mod document to `registry`. Returns
## {applied: int (units modified), errors: Array[String]}.
static func apply_mod_dict(registry: UnitRegistry, data: Dictionary) -> Dictionary:
	var errors: Array[String] = []
	var applied := 0
	if registry == null:
		return {"applied": 0, "errors": ["no registry"]}
	var units_variant = data.get("units", {})
	if not (units_variant is Dictionary):
		return {"applied": 0, "errors": ["'units' must be an object"]}
	for uid_raw in (units_variant as Dictionary).keys():
		var uid := str(uid_raw)
		var stats := registry.get_unit(uid)
		if stats == null:
			errors.append("unknown unit '%s' skipped" % uid)
			continue
		var overrides = units_variant[uid_raw]
		if not (overrides is Dictionary):
			errors.append("unit '%s' overrides must be an object" % uid)
			continue
		var changed := false
		for key_raw in (overrides as Dictionary).keys():
			var key := str(key_raw)
			var canonical: String = FIELD_ALIASES.get(key, key)
			var value = overrides[key_raw]
			if INT_FIELDS.has(canonical):
				if not ((value is int) or (value is float)):
					errors.append("unit '%s' field '%s' must be a number" % [uid, key])
					continue
				var bounds: Array = INT_FIELDS[canonical]
				stats.set(canonical, clampi(int(value), int(bounds[0]), int(bounds[1])))
				changed = true
			elif FLOAT_FIELDS.has(canonical):
				if not ((value is int) or (value is float)):
					errors.append("unit '%s' field '%s' must be a number" % [uid, key])
					continue
				var fbounds: Array = FLOAT_FIELDS[canonical]
				stats.set(canonical, clampf(float(value), float(fbounds[0]), float(fbounds[1])))
				changed = true
		if changed:
			applied += 1
	return {"applied": applied, "errors": errors}

## Load and apply every mod file in `dir` (sorted, capped). Returns
## {files: int, applied: int, errors: Array[String]}.
static func load_mods(registry: UnitRegistry, dir: String = MODS_DIR) -> Dictionary:
	var errors: Array[String] = []
	var applied_total := 0
	var files := list_mod_files(dir)
	for name in files:
		var path := "%s/%s" % [dir, name]
		var f := FileAccess.open(path, FileAccess.READ)
		if f == null:
			errors.append("%s: cannot open" % name)
			continue
		var text := f.get_as_text()
		f.close()
		var parsed := parse_mod_text(text)
		if not bool(parsed.get("ok", false)):
			errors.append("%s: %s" % [name, str(parsed.get("reason", "invalid mod"))])
			continue
		var result: Dictionary = apply_mod_dict(registry, parsed.get("data", {}))
		applied_total += int(result.get("applied", 0))
		for err in result.get("errors", []):
			errors.append("%s: %s" % [name, str(err)])
	return {"files": files.size(), "applied": applied_total, "errors": errors}
