# scripts/core/tutorial.gd
class_name Tutorial
extends RefCounted

## Pure onboarding step data + progress evaluation for the guided
## tutorial match. The game scene latches boolean flags from live play
## (selection made, unit trained, building placed, attack-move issued)
## and asks here which step is current — no scene state lives in core.

const STEP_IDS: Array[String] = ["select", "train", "build", "attack"]

static func steps() -> Array:
	return [
		{
			"id": "select",
			"title": "Select your squad",
			"text": "Left-click or drag a box around your units at the HQ.",
		},
		{
			"id": "train",
			"title": "Train a unit",
			"text": "Press 1 (Riflebot) or click Train Riflebot. Watch the queue at the Barracks/HQ.",
		},
		{
			"id": "build",
			"title": "Expand your base",
			"text": "Press B for an Extractor and left-click a highlighted deposit near your HQ.",
		},
		{
			"id": "attack",
			"title": "Attack-move",
			"text": "Hold A (attack-move hotkey) and right-click toward the enemy to advance weapons-ready.",
		},
	]

static func is_step_complete(step_id: String, flags: Dictionary) -> bool:
	return bool(flags.get(step_id, false))

static func completed_count(flags: Dictionary) -> int:
	var done := 0
	for step_id in STEP_IDS:
		if is_step_complete(step_id, flags):
			done += 1
	return done

static func is_complete(flags: Dictionary) -> bool:
	return completed_count(flags) >= STEP_IDS.size()

## First incomplete step as {id,title,text}, or {} when all are done.
static func current_step(flags: Dictionary) -> Dictionary:
	for step in steps():
		if not is_step_complete(String(step.get("id", "")), flags):
			return step
	return {}
