extends RefCounted

## A fed fire, read from a piece's definition: a fire that burns what workers bring it. A piece
## has one of two kinds, or none (a torch burns on its own):
##   nightly_fire  lit with one log at dusk, or at bedtime, and out at dawn (doc 279): the
##                 campfire and the fire stone.
##   kept_fire     keeps its own fuel and burns by day too (doc 34, "The hearth"): the hearth.
## Both say where the burning piece lies (log_position, log_scale, log_yaw_degrees) and where its
## worker stands (light_from). FurnitureFires runs them; a room counts either as a fire, lit or
## cold, and its heat only while it burns.
## This script reads definitions and names no autoload, so RoomManager can preload it.
## Used as: const FedFire = preload("res://scripts/components/FedFire.gd")


## Whether the piece is a fed fire.
static func applies(def: Dictionary) -> bool:
	return def.has("nightly_fire") or def.has("kept_fire")


## Whether it keeps its own fuel.
static func keeps_fuel(def: Dictionary) -> bool:
	return def.has("kept_fire")


## The piece's fire, of either kind; {} when it has none.
static func of(def: Dictionary) -> Dictionary:
	return def.get("nightly_fire", def.get("kept_fire", {}))
