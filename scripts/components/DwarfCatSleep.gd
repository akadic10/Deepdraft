extends RefCounted

## A dwarf's morning with the colony's cat (doc 41, "Company"; doc 321, step 4). When a night's sleep ends
## (DwarfAgent), a cat lying within `mood.cat_sleep.near_blocks` of the place the dwarf wakes on leaves "Slept near
## Biscuit" (`mood.cat_sleep`: +3 for 12 game hours, renewed by the next such night and never stacked), the night's
## points of the dwarf's bond with the cat (`bond.points.night`; a rise to Friend or Best friend is said in Events,
## CatAgent.add_bond) and something to talk of. A wake with no cat near leaves nothing and costs nothing. The
## cat's own part is CatSleepBeside, which takes it to its person's bed. A dwarf with no wildlife owner or no cat
## in its scene, as in a test's bare fixture, wakes as it always did.
const Wildlife = preload("res://scripts/systems/WildlifeManager.gd")


## The dwarf's night has just ended where it lay; `agent` is the dwarf.
static func wake(agent: DwarfAgent) -> void:
	if not agent.is_inside_tree(): return
	var wildlife: Node = Wildlife.find(agent.get_tree())
	var cat: Node3D = wildlife.pet() if wildlife != null else null
	var mood: RefCounted = agent.get_mood()
	if cat == null or not cat.is_near(agent.global_position, float(mood.config.cat_sleep.near_blocks)): return
	mood.record_cat_sleep(cat.shown_name())
	cat.add_bond(agent.dwarf_id, "night")
	agent.note_deed("slept_near_cat", {"pet": cat.shown_name(), "pet_picture": cat.icon()})
