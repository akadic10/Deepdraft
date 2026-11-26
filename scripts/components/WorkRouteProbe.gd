extends RefCounted

## Unknown after a finite search is not proof of disconnection: the search may widen its
## allowance up to `supervision.maximum_search_nodes`, retaining its frontier and the per-wake
## CPU cap. NavGrid doubles the limit each time it is reached (`search_ceiling`).
static func advance(query: Dictionary, from: Vector3i, goal: Vector3i, nodes: int,
		deadline: int, adjacent := true, goals: Dictionary = {}) -> int:
	var maximum := int(TaskManager.get_config_section("supervision").get("maximum_search_nodes",24000))
	query["search_ceiling"] = maximum
	# A search that stopped at its own limit before it was allowed to widen takes up again.
	var limit := int(query.get("search_limit",NavGrid.DEFAULT_MAX_NODES))
	if int(query.get("status",-1)) == NavGrid.ProbeResult.BUDGET_EXHAUSTED and limit < maximum and not query.has("answered"):
		query.search_limit = mini(limit*2,maximum)
		query.status = NavGrid.ProbeResult.SEARCHING
	return NavGrid.advance_reachability(query,from,goal,nodes,deadline,adjacent,goals)


## A search for a job. It needs a way a dwarf can walk, not the shortest there is, so it may
## ride a known way; and it takes turns with the other long searches, so that one of them
## ends and leaves its way for the rest (doc 32, "Known ways").
static func advance_job(query: Dictionary, from: Vector3i, goal: Vector3i, nodes: int,
		deadline: int, adjacent := true, goals: Dictionary = {}) -> int:
	query["ways"] = true
	query["turns"] = true
	return advance(query,from,goal,nodes,deadline,adjacent,goals)


## A search for a walk a dwarf is about to make for itself: to a meal, to bed, home. It may
## ride a known way. It keeps its own pace, so a need never waits behind the scheduler's work.
static func advance_walk(query: Dictionary, from: Vector3i, goal: Vector3i, nodes: int,
		deadline: int, adjacent := true, goals: Dictionary = {}) -> int:
	query["ways"] = true
	return advance(query,from,goal,nodes,deadline,adjacent,goals)
