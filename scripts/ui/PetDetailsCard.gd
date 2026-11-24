extends "res://scripts/ui/RosterDetailsCard.gd"

## Colony dwarves' Details card for a pet (doc 322): who the selected pet is, and what can be done for it.
## - A still of the pet as it is now, its name, what kind it is with its own picture on a tile ("Ginger cat"), who it
##   likes best, and the dwarves it knows best as tags ("Hema · Best friend"), the rest counted on a last tag whose
##   hover names them.
## - Follow (the main action) and Rename.
## Everything live (what it is doing, how hungry it is, its person) is on the section's rows. The layout and the
## hosting are the shared card's (RosterDetailsCard); the words are the pet's own (WildlifeManager.pet_summary,
## carried as "pet" by its explorer data).
const Portrait = preload("res://scripts/ui/ObjectPortrait.gd")
const ACTIONS := [
	["follow", "Follow", "Follow this pet. Moving the camera manually stops following."],
	["rename", "Rename…", "Give this pet another name."],
]
const KNOWN_SHOWN := 4   # the tags the card has room for; the rest are counted


func hosts(data: Dictionary) -> bool:
	return data.has("pet")


func show_data(data: Dictionary, following: bool) -> void:
	var pet: Dictionary = data.pet
	var knows: Array = pet.knows
	var tags: Array = []
	var rest: Array[String] = []
	for index in range(knows.size()):
		if index < KNOWN_SHOWN: tags.append({"name": knows[index].line, "description": "", "tone": knows[index].tone})
		else: rest.append(String(knows[index].line))
	if not rest.is_empty():
		tags.append({"name": "and %d more" % rest.size(), "description": "\n".join(rest), "tone": "waiting"})
	_show(data.subject, {"title": pet.title, "role_icon": pet.icon, "role": pet.kind, "line": pet.line, "tags": tags}, following)


func _actions() -> Array:
	return ACTIONS


func _make_viewport(picture: TextureRect) -> SubViewport:
	var viewport := Portrait.create_viewport(picture)
	picture.texture = viewport.get_texture()
	return viewport


## The pet as it stands, turned about to look out of its portrait: the still is framed from behind its shoulder.
func _make_model() -> Node3D:
	var model := Portrait.create_model(_portrait, _agent)
	model.position = model.position.rotated(Vector3.UP, PI)
	model.rotation.y = PI
	return model
