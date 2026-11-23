extends RefCounted

## Where the guide points (doc 319): a `point` is a dock button (`dock`) and, optionally, one entry of
## its menu (`entry`). The first steps and the tips both point this way, so the pictures of the
## buttons to press are worked out here, once.
## Used as: const Point = preload("res://scripts/components/GuidePoint.gd")


## The picture a dock button, or one entry of its menu, wears; "" when it has none.
static func icon_path(dock_id: String, entry_id := "") -> String:
	var items: Array = UIRegistry.get_menu(dock_id).get("items", []) if not entry_id.is_empty() else UIRegistry.get_dock_items()
	var wanted := entry_id if not entry_id.is_empty() else dock_id
	for item: Dictionary in items:
		if String(item.id) == wanted: return String(item.get("icon", ""))
	return ""


## The pictures of the buttons a point asks to press, in order: the dock's, then its menu's entry.
static func pictures(point: Dictionary) -> Array:
	var paths: Array = []
	if not point.has("dock"): return paths
	paths.append(icon_path(String(point.dock)))
	if point.has("entry"): paths.append(icon_path(String(point.dock), String(point.entry)))
	return paths


## The picture a point is known by: its menu entry's, else its dock button's; "" for a point with no dock.
static func picture(point: Dictionary) -> String:
	if not point.has("dock"): return ""
	return icon_path(String(point.dock), String(point.get("entry", "")))
