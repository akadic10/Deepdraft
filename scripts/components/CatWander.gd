extends "res://scripts/components/CatBehavior.gd"

## The cat's lowest behaviour (doc 321), last in its list: left to itself it strolls a few blocks
## about its home, stops to sit and look around, and curls up for a long nap, most often in the
## rest hours. It always has the cat, so anything above it must take the frame to stop it.
## Its tuning is `wander` in cat.json. It keeps no state of its own: it draws on the cat's own
## random numbers and reads what the cat was doing last, so a saved cat carries on the same way.


func tick(cat: Node3D, _seconds: float, _hours: float) -> bool:
	if not cat.is_free(): return true   # it keeps doing what it is doing
	var settings: Dictionary = cat.definition.wander
	var before: String = cat.activity
	# A stroll takes another step more often than not.
	if before == "wandering" and cat.rng.randf() < float(settings.stroll_continue) and _stroll(cat, settings): return true
	# A cat that has just woken does not curl up again at once.
	var nap_chance := 0.0 if before == "napping" else float(settings.nap_chance_resting if cat.is_rest_time() else settings.nap_chance)
	var roll: float = cat.rng.randf()
	if roll < nap_chance:
		cat.hold("napping", _between(cat, settings.nap_seconds))
	elif roll < nap_chance + float(settings.sit_chance) or not _stroll(cat, settings):
		cat.hold("sitting", _between(cat, settings.sit_seconds))
	return true


## One step of a stroll: the legal hop that scores best for a little chance, carrying on the way
## the cat faces and staying about home. False when the cat has nowhere to step.
func _stroll(cat: Node3D, settings: Dictionary) -> bool:
	var ahead: Vector3i = cat.heading()
	var best: Vector3i = cat.cell
	var best_score := -INF
	for next: Vector3i in cat.hop_cells():
		var away := Vector2(next.x - cat.home.x, next.z - cat.home.z).length()
		var score: float = cat.rng.randf() * 2.0 - maxf(0.0, away - float(settings.stay_within)) * float(settings.home_pull)
		# Past the species' home radius the cat is called back hard, as the other animals are.
		if away > float(cat.definition.navigation.home_radius): score -= away
		if next.x - cat.cell.x == ahead.x and next.z - cat.cell.z == ahead.z: score += float(settings.keep_heading)
		if score > best_score:
			best_score = score
			best = next
	if best == cat.cell: return false
	cat.hop_to(best, "wandering", _between(cat, settings.step_pause_seconds))
	return true


## A time in a range of seconds the data gives, drawn from the cat's random numbers.
func _between(cat: Node3D, seconds: Array) -> float:
	return cat.rng.randf_range(float(seconds[0]), float(seconds[1]))
