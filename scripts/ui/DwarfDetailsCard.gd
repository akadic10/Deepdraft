extends "res://scripts/ui/RosterDetailsCard.gd"

## Colony dwarves' Details card for a dwarf (doc 261), after Stonehearth's Citizens: who the selected
## dwarf is, and the ways into more.
## - The portrait on the people tile, the name, the profession with its level and the way
##   to the next, and the traits as tags.
## - Character sheet (the main action), Change profession, Crafting while the profession
##   crafts today, and Follow.
## Everything live (what the dwarf is doing, rest, mood) is on the roster's rows. The layout and
## the hosting are the shared card's (RosterDetailsCard).
const Portrait = preload("res://scripts/ui/DwarfPortrait.gd")
const ACTIONS := [
	["character_sheet", "Character sheet", "Everything about this dwarf: work, mood, traits, equipment and profession."],
	["profession", "Change profession", "Explore career paths and choose this dwarf's profession."],
	["crafting", "Crafting", "Open this profession's crafting."],
	["follow", "Follow", "Follow this dwarf. Moving the camera manually stops following."],
]


func hosts(data: Dictionary) -> bool:
	return String(data.get("presentation", "")) == "dwarf"


func show_data(data: Dictionary, following: bool) -> void:
	var experience: Dictionary = data.get("experience", {})
	var tags: Array = []
	for entry: Dictionary in data.get("trait_details", []):
		tags.append({"name": entry.name, "description": entry.description, "tone": "fine" if bool(entry.get("positive", true)) else "blocked"})
	_show(data.agent, {"title": data.title, "role_icon": data.get("profession_icon", ""),
		"role": "%s · Level %d" % [data.get("profession_name", "Worker"), int(experience.get("level", 1))],
		"bar": float(experience.get("progress", 0.0)), "line": experience.get("line", ""), "tags": tags,
		# Crafting shows while the profession has recipes today (a Worker's Rudimentary).
		"hidden": [] if not String(data.get("crafting_section", "")).is_empty() else ["crafting"]}, following)


func _actions() -> Array:
	return ACTIONS


func _make_viewport(picture: TextureRect) -> SubViewport:
	return Portrait.create_viewport(picture)


func _make_model() -> Node3D:
	return Portrait.create_model(_portrait, _agent)
