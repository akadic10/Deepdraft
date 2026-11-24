extends RefCounted

## The colony cat's bonds (doc 321, step 4): how well each dwarf knows it, kept on the cat (CatAgent.bonds). A bond
## is 0 to `max_points` for each dwarf, by the dwarf's id, and it never falls: nothing to neglect. A play that
## lasted and a night with the cat curled up beside the bed give points (`points.play` and `points.night`), and the
## points fall into tiers by the points each begins at: Acquaintance, Friend from 20 and Best friend from 60. All of
## it is cat.json's `bond`; a tier is named by its code ("friend") and WildlifeManager has the words for it.
## The cat's person is the dwarf with the most points who is a Friend or better (`person_tier`); on a tie it is the
## one who reached those points first, and the entries are kept in the order each last gained points to say who.
## Autoload-free: what a rise says in Events is the cat's (CatAgent.add_bond) and the words are WildlifeManager's.

var _config: Dictionary
var _entries: Array[Dictionary] = []   # {"dwarf": id, "points": n}, the dwarf who gained points longest ago first


func _init(config: Dictionary) -> void:
	_config = config


## The dwarf's points with the cat, 0 for one who has none.
func points(dwarf_id: int) -> int:
	var index := _index_of(dwarf_id)
	return int(_entries[index].points) if index >= 0 else 0


## The dwarf's tier with the cat, its place in cat.json's tiers: 0 Acquaintance, 1 Friend, 2 Best friend.
func tier(dwarf_id: int) -> int:
	return tier_of(points(dwarf_id))


## The tier that `earned` points are: the last of the tiers whose `from` they reach.
func tier_of(earned: int) -> int:
	var result := 0
	for index in range(_tiers().size()):
		if earned >= int(_tiers()[index].from): result = index
	return result


## The code of a tier ("friend"), the key of its words and of its entry in the cat's `bond.tiers`.
func code_of(tier_index: int) -> String:
	return String(_tiers()[clampi(tier_index, 0, _tiers().size() - 1)].code)


## The Events line said once when a dwarf reaches this tier, or "" when it is none that is said (Acquaintance).
func rise_line(tier_index: int) -> String:
	return String(_tiers()[clampi(tier_index, 0, _tiers().size() - 1)].get("rise", ""))


## The points a dwarf earns for `reason`, a key of `points` in cat.json's bond ("play", "night").
func points_for(reason: String) -> int:
	return int(_config.points[reason])


## Gives the dwarf `amount` points (never past the most a bond holds) and says which tier that makes it, when that
## is higher than before: the tier reached, or -1 when none was. The dwarf then counts as the latest to gain.
func add(dwarf_id: int, amount: int) -> int:
	var before := points(dwarf_id)
	var now := mini(int(_config.max_points), before + maxi(0, amount))
	if now == before: return -1
	var index := _index_of(dwarf_id)
	if index >= 0: _entries.remove_at(index)
	_entries.append({"dwarf": dwarf_id, "points": now})
	var reached := tier_of(now)
	return reached if reached > tier_of(before) else -1


## The dwarf id of the cat's person, or -1 while no dwarf is a Friend or better.
func person() -> int:
	var found := -1
	var most := 0
	for entry: Dictionary in _entries:   # the longest since a gain first, so a tie keeps the one who got there first
		if tier_of(int(entry.points)) < int(_config.person_tier): continue
		if found < 0 or int(entry.points) > most:
			found = int(entry.dwarf)
			most = int(entry.points)
	return found


## Every dwarf the cat has a bond with, as {"dwarf", "points", "tier"}: the person first, then the rest by
## their points and, on a tie, by the dwarf's id.
func known() -> Array[Dictionary]:
	var list: Array[Dictionary] = []
	for entry: Dictionary in _entries: list.append({"dwarf": int(entry.dwarf), "points": int(entry.points), "tier": tier_of(int(entry.points))})
	var first := person()
	list.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if (a.dwarf == first) != (b.dwarf == first): return a.dwarf == first
		return a.points > b.points or (a.points == b.points and a.dwarf < b.dwarf))
	return list


## What the bonds keep across a save, for the cat's saved `pet`: the optional `bonds`, each dwarf's points in the
## order they last gained them (which decides a tie), and nothing while no dwarf has a bond.
func serialize() -> Dictionary:
	if _entries.is_empty(): return {}
	return {"bonds": _entries.map(func(entry: Dictionary) -> Dictionary: return {"dwarf": int(entry.dwarf), "points": int(entry.points)})}


## Takes back what `serialize` kept, from the saved `pet`. A dwarf listed twice keeps its first entry, and points
## are held between none and the most a bond holds.
func restore(saved: Dictionary) -> void:
	_entries.clear()
	for entry: Dictionary in saved.get("bonds", []):
		var dwarf_id := int(entry.get("dwarf", -1))
		var earned := clampi(int(entry.get("points", 0)), 0, int(_config.max_points))
		if dwarf_id < 0 or earned <= 0 or _index_of(dwarf_id) >= 0: continue
		_entries.append({"dwarf": dwarf_id, "points": earned})


func _index_of(dwarf_id: int) -> int:
	for index in range(_entries.size()):
		if int(_entries[index].dwarf) == dwarf_id: return index
	return -1


func _tiers() -> Array:
	return _config.tiers
