extends "res://scripts/components/CatBehavior.gd"

## The cat's company (doc 321, step 3), above the wander in its list. From the moment a dwarf sets out to play
## with the cat, and while one plays with it, the cat stays where it is: while the dwarf is coming it sits and
## faces it, and while it is played with it holds still ("being_petted"), faces the dwarf and purrs in motion
## (CatAgent._pose; there are no sounds until step 5). It lets go when the play ends, when the dwarf is called
## away, or when it has business of its own (`wants_company()` turns false).
## The dwarf is the cat's partner and is never claimed: nothing is reserved and nobody is stopped, so two
## dwarves may come to the same cat. The dwarf's side is DwarfPetPlay, which tells the cat through `welcome`,
## `begin_play`, `finish_play` and `release`; it also asks `is_with`, and leaves a cat that has let go.
## Tuning is `company` in cat.json. Nothing here is saved: a loaded cat has no guests.
const HOLD_SECONDS := 1.0   # the hold the cat is given each frame it has a guest, so it never runs out under one

var _guests := {}     # dwarf id -> {"dwarf": WeakRef, "playing": bool, "waited": float}
var _holding := false  # the cat was held for a guest on the last frame
var _cat: WeakRef      # the cat this is the company of, whose bond a completed play adds to


## Made by the cat (CatAgent._make_behaviors), which it keeps no strong hold on.
func _init(cat: Node3D) -> void:
	_cat = weakref(cat)


func tick(cat: Node3D, seconds: float, _hours: float) -> bool:
	_drop_gone(cat, seconds)
	if _guests.is_empty():
		if _holding:
			_holding = false
			cat.hold("sitting", 0.0)   # the visit is over: the cat is its own again and the wander chooses what next
		return false
	_holding = true
	var nearest: Node3D = null
	var playing := false
	for guest: Dictionary in _guests.values():
		var dwarf: Node3D = guest.dwarf.get_ref()
		playing = playing or bool(guest.playing)
		if nearest == null or dwarf.global_position.distance_squared_to(cat.global_position) < nearest.global_position.distance_squared_to(cat.global_position): nearest = dwarf
	cat.turn_toward(nearest.global_position, seconds)
	cat.hold("being_petted" if playing else "sitting", HOLD_SECONDS)
	return true


## A dwarf has set out to play with the cat: the cat sits and faces it until it comes, for at most
## `wait_seconds`.
func welcome(dwarf: Node3D) -> void:
	_guests[dwarf.dwarf_id] = {"dwarf": weakref(dwarf), "playing": false, "waited": 0.0}


## The dwarf has come: the play begins.
func begin_play(dwarf: Node3D) -> void:
	_guests[dwarf.dwarf_id] = {"dwarf": weakref(dwarf), "playing": true, "waited": 0.0}


## A play COMPLETED: it lasted `seconds`, long enough to count. The one place a play completes, where the cat lets
## the dwarf go and the play's points go to the dwarf's bond (a rise to Friend or Best friend is said in Events). Gives
## back the dwarf's tier with the cat AFTER them, for the thought the play leaves (DwarfMood.record_pet), so a play
## that makes a Friend is thanked as one.
func finish_play(dwarf_id: int, _seconds: float) -> int:
	_guests.erase(dwarf_id)
	var cat: Node3D = _cat.get_ref() as Node3D
	return int(cat.add_bond(dwarf_id, "play")) if cat != null else 0


## The dwarf has left without a completed play (called away, or the cat had gone): the cat lets it go.
func release(dwarf_id: int) -> void:
	_guests.erase(dwarf_id)


## Whether the cat still has this dwarf for a guest.
func is_with(dwarf_id: int) -> bool:
	return _guests.has(dwarf_id)


## How many dwarves the cat is holding still for.
func guest_count() -> int:
	return _guests.size()


## A loaded cat starts with nobody.
func restore(_saved: Dictionary) -> void:
	_guests.clear()
	_holding = false


## The cat leaves the scene (a load replaces it): its guests are let go.
func let_go() -> void:
	_guests.clear()
	_holding = false


## Guests that are gone (freed), or have kept the cat waiting longer than `wait_seconds`, are let go, and all of
## them when the cat has business of its own.
func _drop_gone(cat: Node3D, seconds: float) -> void:
	var wait := float(cat.definition.company.wait_seconds)
	for id: int in _guests.keys():
		var guest: Dictionary = _guests[id]
		if not bool(guest.playing): guest.waited = float(guest.waited) + seconds
		if guest.dwarf.get_ref() == null or float(guest.waited) > wait: _guests.erase(id)
	if not cat.wants_company(): _guests.clear()
