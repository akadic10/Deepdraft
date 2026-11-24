extends "res://scripts/components/CatBehavior.gd"

## The colony cat sleeps beside its person (doc 321, step 4), above the wander in its list, below its meals and its
## company. While the cat's person (CatBonds.person: the dwarf with the most points, a Friend or better) is settling
## down to sleep, asleep or waking, in a bed or on the ground (DwarfRestBehavior.lying_place), the cat goes to a
## cell near where they lie, curls up there (`napping`) and stays until they have woken, when the wander has it again
## and the day goes on. Its cell is the nearest by the way it walks within `sleep.within` blocks of the cells they lie
## over and `sleep.near` of the cell they wake on (when there is none, any within `within`), never a doorway and never
## the dwarf's own cell. It walks by CatRoute (the cat's own navigation, never the dwarves'), so it finds its way round
## walls and through a bedroom's doorway: an animal cannot stand on furniture and knows nothing of rooms or privacy.
## It yields by the contract: a hungry cat goes to its dinner and a cat a dwarf plays with stays for the play, and this
## carries on from wherever the cat is when they let go. With no way to the bed it waits `sleep.retry_hours` and looks
## again. Tuning is `sleep` in cat.json. Nothing is saved: a loaded cat looks for its person's bed afresh.

const Route = preload("res://scripts/components/CatRoute.gd")
const Navigation = preload("res://scripts/components/AnimalNavigation.gd")
const HOLD_SECONDS := 1.0   # the nap held each frame the cat is beside its person, so it never runs out under it
const NOWHERE := Vector3i(-1, -1, -1)

var _stand := NOWHERE                 # the cell the sleeper wakes on, the place this was made for
var _over: Array = []                 # the cells the sleeper lies over
var _goals: Array[Vector3i] = []      # the cells the cat may curl up on (its own cells: feet on the floor's top)
var _route: RefCounted                # the search for the way to a goal, then the way
var _wait := 0.0                      # game hours until a search that found nothing is tried again


func tick(cat: Node3D, _seconds: float, hours: float) -> bool:
	_wait = maxf(0.0, _wait - hours)
	var place := _place_of_person(cat)
	if place.is_empty():
		_forget()
		return false
	if place.stand != _stand or place.cells != _over: _begin(cat, place)
	if cat.cell in _goals:
		_route = null
		if cat.is_at_ease(): cat.hold("napping", HOLD_SECONDS)
		return true
	if _goals.is_empty() or (_route == null and _wait > 0.0): return false
	if _route == null:
		# Business of its own in hand (a hop, a sit): the wander sees it through and this begins after.
		if not cat.is_at_ease(): return false
		var settings: Dictionary = cat.definition.sleep
		_route = Route.new(cat.cell, int(cat.definition.navigation.clearance), float(settings.radius), int(settings.route.nodes), _goals, Callable(), float(settings.route.greed))
		cat.hold("going_to_bed", 0.0)
	var route: Dictionary = cat.definition.sleep.route
	match _route.advance(int(route.per_tick), Time.get_ticks_usec() + int(route.usec)):
		Route.State.NONE:
			_route = null
			_wait = float(cat.definition.sleep.retry_hours)
			cat.hold("sitting", 0.0)
			return false
		Route.State.FOUND:
			if _route.walk(cat, "going_to_bed") == Route.Walk.LOST: _route = null
	return true


func let_go() -> void:
	_forget()


## Where the cat's person lies ({"stand", "cells"}, DwarfRestBehavior.lying_place), or {} while the cat has no person
## or they are not lying down.
func _place_of_person(cat: Node3D) -> Dictionary:
	var person: Node = TaskManager.get_agent(cat.bonds.person())
	if person == null or not person.is_sleeping() or person.get_rest_behavior() == null: return {}
	return person.get_rest_behavior().lying_place()


## A new place to lie beside: the cells the cat may curl up on, and no route yet.
func _begin(cat: Node3D, place: Dictionary) -> void:
	_stand = place.stand
	_over = place.cells
	_route = null
	_wait = 0.0
	_goals = _cells_beside(cat, place)


## The person is up (or has no bed): nothing is kept of the place.
func _forget() -> void:
	_stand = NOWHERE
	_over = []
	_goals = []
	_route = null
	_wait = 0.0


## The cells beside where the dwarf lies that the cat can stand on: within `sleep.within` blocks of the cells they lie
## over and not the cells themselves, the cell they wake on or a doorway; of those the ones within `sleep.near` of the
## cell they wake on, so that the cat is near them when they wake, or all of them when none is.
func _cells_beside(cat: Node3D, place: Dictionary) -> Array[Vector3i]:
	var settings: Dictionary = cat.definition.sleep
	var clearance := int(cat.definition.navigation.clearance)
	var within := float(settings.within)
	var stand: Vector3i = place.stand
	var over: Array = place.cells
	var beside: Array[Vector3i] = []
	var close: Array[Vector3i] = []
	var seen := {}
	for bed_cell: Vector3i in over:
		for dx in range(-ceili(within), ceili(within) + 1):
			for dz in range(-ceili(within), ceili(within) + 1):
				var floor_cell := Vector3i(bed_cell.x + dx, stand.y, bed_cell.z + dz)
				if seen.has(floor_cell): continue
				seen[floor_cell] = true
				if floor_cell == stand or floor_cell in over or _gap(floor_cell, over) > within or RoomManager.is_door_cell(floor_cell): continue
				var feet := floor_cell + Vector3i.UP
				if not Navigation.standable(feet, clearance): continue
				beside.append(feet)
				if Vector2(floor_cell.x - stand.x, floor_cell.z - stand.z).length() <= float(settings.near): close.append(feet)
	return close if not close.is_empty() else beside


## How far a floor cell is from the nearest of the cells `over`, along the ground.
func _gap(floor_cell: Vector3i, over: Array) -> float:
	var nearest := INF
	for other: Vector3i in over: nearest = minf(nearest, Vector2(floor_cell.x - other.x, floor_cell.z - other.z).length())
	return nearest
