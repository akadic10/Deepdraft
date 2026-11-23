extends RefCounted

## A good's make (doc 318): what it is of and how well it was made, in one value. It is the
## material's id and, for a good that is not Standard, "#" and its quality's code:
##   "base:material:pine"        a pine good of Standard make, as every good was before quality
##   "base:material:pine#fine"   a Fine one
##   "#poor"                     a Poor good of no material
## A make travels wherever a good's `material_id` does: on the item, in a storage slot, in a
## hauler's claim and in the save. So no path can keep the wood and drop the workmanship, and two
## goods share a stack only when their makes are the same.
## Only this script knows the form. ItemQuality gives a make its tier and reads it back, and
## CraftMaterials reads the material from any make it is handed.
## No autoload is named here, so SaveSnapshotValidator can use it on a worker thread.
## Used as: const ItemMake = preload("res://scripts/components/ItemMake.gd")
const MARK := "#"


## The make of a material ("" for none) and a quality's code ("" for a good with none recorded).
static func of(material_id: String, quality: String = "") -> String:
	return material_id if quality.is_empty() else material_id + MARK + quality


## The material a make names, "" for none.
static func material(make: String) -> String:
	return make.get_slice(MARK, 0)


## The quality's code a make records, "" for none: such a good is Standard.
static func quality(make: String) -> String:
	var at := make.find(MARK)
	return "" if at < 0 else make.substr(at + 1)
