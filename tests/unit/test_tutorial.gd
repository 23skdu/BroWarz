# tests/unit/test_tutorial.gd
extends GutTest

func test_steps_are_ordered_and_complete():
	assert_eq(Tutorial.STEP_IDS.size(), 4)
	assert_eq(Tutorial.steps().size(), 4)
	assert_false(Tutorial.is_complete({}))
	assert_eq(Tutorial.completed_count({}), 0)
	var first: Dictionary = Tutorial.current_step({})
	assert_eq(String(first.get("id", "")), "select")
	assert_false(String(first.get("text", "")).is_empty())

func test_current_step_advances_with_flags():
	assert_eq(String(Tutorial.current_step({"select": true}).get("id", "")), "train")
	assert_eq(String(Tutorial.current_step({"select": true, "train": true}).get("id", "")), "build")
	var flags := {"select": true, "train": true, "build": true, "attack": true}
	assert_true(Tutorial.is_complete(flags))
	assert_eq(Tutorial.completed_count(flags), 4)
	assert_true(Tutorial.current_step(flags).is_empty())

func test_missing_flags_count_as_incomplete():
	assert_false(Tutorial.is_step_complete("train", {"select": true}))
	assert_false(Tutorial.is_step_complete("nope", {"nope": false}))
