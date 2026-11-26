extends "res://tools/StarterSettlement.gd"

## The starter settlement still builds (doc 13, "The starter settlement"). This is the builder
## itself, run as tools/build_starter_settlement.py runs it, in the test's own profile: first it
## builds the colony from tools/starter_settlement.json and saves it, failing if a piece is
## refused where the plan draws it, a good finds no room or a room comes out as another type;
## then, with --check (the suite's second phase), it loads that save as the game does at
## startup, finds every room and dwarf as they were built and plays the colony for a while.
## It prints STARTER_SETTLEMENT_OK. Nothing reaches the player's saves.
##
## It is here so a renamed function or a changed rule shows up in a test run, and not only when
## the save is next rebuilt. When it fails after a change to the game, mend the builder or the
## plan; the save itself is rebuilt by the tool, never by a test.
##
## Before it builds, it checks that a slip in the drawing is refused: the owner's "the starter
## bedrooms shifted a bit" (2026-11-24) was one dot too many in a row, which built sealed rooms
## of the right types a block out of line.


func _run() -> void:
	if not "--check" in OS.get_cmdline_user_args():
		var slips := _map_slips()
		if not slips.is_empty():
			for slip in slips: push_error("StarterSettlementTest: " + slip)
			print("STARTER_SETTLEMENT_FAILED the map's own check")
			quit(1)
			return
	await super()


## What the map's check gets wrong, "" for nothing: the plan's map passes, and each of three
## slips made in a copy of it is named by its row or its cell.
func _map_slips() -> Array[String]:
	var wrong: Array[String] = []
	var map: Array = JsonData.read_dict(PLAN_PATH).get("map", [])
	var hall := -1   # a row with floor in it, away from the mouth
	for r in map.size():
		if hall < 0 and String(map[r]).begins_with(" ") and String(map[r]).contains("."): hall = r
	if hall < 0 or not map_problems(map).is_empty():
		wrong.append("the plan's own map is refused: %s" % str(map_problems(map)))
		return wrong
	# One dot too many: the row is a character longer than the others.
	var longer := map.duplicate()
	var dot := String(longer[hall]).find(".")
	longer[hall] = String(longer[hall]).insert(dot, ".")
	if not _names(map_problems(longer), "row %d " % hall): wrong.append("a row a character too long is not named: %s" % str(map_problems(longer)))
	# A wall row cut short.
	var shorter := map.duplicate()
	shorter[hall - 1] = String(shorter[hall - 1]).left(String(shorter[hall - 1]).length() - 3)
	if not _names(map_problems(shorter), "row %d " % (hall - 1)): wrong.append("a row three characters short is not named: %s" % str(map_problems(shorter)))
	# Rock left undrawn beside a floor: the rows are still the same length.
	var open := map.duplicate()
	var wall := String(open[hall - 1])
	open[hall - 1] = wall.left(dot) + " " + wall.substr(dot + 1)
	if String(map[hall - 1])[dot] != "#" or not _names(map_problems(open), "(%d, %d)" % [dot, hall]):
		wrong.append("a floor beside undrawn rock is not named: %s" % str(map_problems(open)))
	return wrong


func _names(problems_found: Array[String], what: String) -> bool:
	return problems_found.any(func(problem: String) -> bool: return problem.contains(what))
