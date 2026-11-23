extends Node

## Sole owner of item quality (doc 318): the tiers, the rule that gives a crafter's work its
## tier, what a tier does to a tool, and the words for all of it (data/items/quality.json).
## A tier is a code in logic and in saves ("fine") and a word only when shown ("Fine").
##
## A good keeps its tier in its make (ItemMake), the value its `material_id` holds. A good with
## no tier recorded is Standard, so a good from the DEV stamper, a test or an older save behaves
## as it did before quality. Only goods that say so carry quality (`quality` in items.json).
const DATA_PATH := "res://data/items/quality.json"
const JsonData = preload("res://scripts/registries/JsonData.gd")
const Wording = preload("res://scripts/components/Wording.gd")
const ItemMake = preload("res://scripts/components/ItemMake.gd")
const TOP_LEVEL := 5   # a trade's highest level (DwarfAssets.profession_level)
## Blocks a tier of quality counts for in a search for a good (the quotes' `quality_margin`): any
## better piece before any nearer one. A promotion's tool and a placement's piece are found so.
const BEST_FIRST := 100000.0

var _data: Dictionary = {}
var _codes: Array[String] = []   # the tiers' codes, lowest first
var _tiers: Dictionary = {}   # code -> its entry
var _standard := ""


func _ready() -> void:
	_data = JsonData.read_dict(DATA_PATH)
	for entry: Dictionary in _data.get("tiers", []):
		_codes.append(String(entry.code))
		_tiers[String(entry.code)] = entry
	_standard = String(_data.get("standard", ""))
	assert(_tiers.has(_standard), "Invalid item quality definitions")


## Every tier's code, lowest first.
func tiers() -> Array[String]:
	return _codes


## The tier of a good with none recorded, and the one a name leaves unsaid.
func standard() -> String:
	return _standard


## The tiers a save may name on a good: every one but Standard, which is never written.
func save_codes() -> Dictionary:
	var codes := {}
	for code: String in _codes:
		if code != _standard: codes[code] = true
	return codes


## A good's make from its material and its tier. A Standard good's make is its material alone.
func make(material_id: String, tier: String) -> String:
	return ItemMake.of(material_id, "" if tier == _standard or not _tiers.has(tier) else tier)


## The tier a make records; Standard for none.
func tier_of(id: String) -> String:
	var code := ItemMake.quality(id)
	return code if _tiers.has(code) else _standard


## The tier of a loose, carried, stored or equipped good.
func of_item(item: Node) -> String:
	return tier_of(CraftMaterials.of_item(item))


## How many tiers above Standard: -1 for Poor, 0 for Standard and for a code the game lacks.
func step(tier: String) -> int:
	var at := _codes.find(tier)
	return 0 if at < 0 else at - _codes.find(_standard)


## A tier's word: "Fine".
func word(tier: String) -> String:
	return String(_tiers.get(tier, {}).get("word", tier.capitalize()))


## A good's name with its tier's word leading it: "Fine pine copper pick". Standard has no word.
func named(base_name: String, tier: String) -> String:
	if tier == _standard or not _tiers.has(tier) or base_name.is_empty(): return base_name
	return Wording.of(_data.get("lines", {}), "named", {"quality": word(tier), "name": base_name.to_lower()})


## A line of quality's words by its code in quality.json's `lines`, filled: for a window's
## caption about quality that no function here words already.
func line(code: String, fields: Dictionary = {}) -> String:
	return Wording.of(_data.get("lines", {}), code, fields)


## A tier with a count, for a hover: "Fine · 2".
func counted(tier: String, count: int) -> String:
	return Wording.of(_data.get("lines", {}), "counted", {"quality": word(tier), "count": count})


## The colour a tier's picture tile takes in a window (the owner's pick, doc 318 "The mark");
## transparent for a tier that keeps the window's own, as Standard does.
func tile(tier: String) -> Color:
	var colour := String(_tiers.get(tier, {}).get("tile", ""))
	return Color(colour) if not colour.is_empty() else Color.TRANSPARENT


## What a piece of furniture of a tier adds to its appeal, beside its design and its wood (doc
## 318, "What it does to furniture"): a point off for Poor, up to four for Legendary.
func appeal(tier: String) -> float:
	return float(_tiers.get(tier, {}).get("appeal", 0.0))


## Whether a good carries quality at all: the Blacksmith's tools and the trades' furniture, never
## a material or a food.
func carries(item_key: String) -> bool:
	return bool(ContentRegistry.item_def(item_key).get("quality", false))


## The tier of work at a level (1 to 5) by a dwarf of a fit (Poor 1 to Excellent 5): the two
## added together pick it, with no dice (doc 318, "What decides it").
func tier_for(level: int, fit: int) -> String:
	var sum := clampi(level, 1, TOP_LEVEL) + clampi(fit, 1, maxi(1, DwarfAssets.stat_steps()))
	var found := _codes[0]
	for code: String in _codes:
		if sum >= int(_tiers[code].get("from", 0)): found = code
	return found


## The tier of a dwarf's work in a trade at a level. A trade that names no stats counts as an
## Average fit.
func tier_at(profession: String, stats: Dictionary, level: int) -> String:
	var fit := DwarfAssets.profession_fit(profession, stats)
	return tier_for(level, fit if fit > 0 else int(DwarfAssets.get_stat_data().get("average", 3)))


## The tier of a dwarf's work in a trade now.
func tier_in(profession: String, stats: Dictionary, experience: Dictionary) -> String:
	return tier_at(profession, stats, DwarfAssets.profession_level(profession, experience))


## The tier of a dwarf's work in its own trade now.
func work_of(agent: DwarfAgent) -> String:
	return tier_in(agent.profession, agent.stats, agent.profession_experience)


## The make a crafter gives a good it finishes: its material, and the tier of the crafter's work
## when the good carries quality.
func stamp(item_key: String, material_id: String, agent: DwarfAgent) -> String:
	if not carries(item_key) or not is_instance_valid(agent): return material_id
	return make(material_id, work_of(agent))


## The goods a trade makes that carry quality, as its page names them ("tools"); "" for a trade
## whose work has no tier to speak of.
func trade_goods(profession: String) -> String:
	return String(DwarfAssets.profession_definition(profession).get("quality_goods", ""))


## What a dwarf's work in a trade is worth and when that changes, for the Profession tab:
## "Makes Standard tools · Fine at level 4". For a dwarf not in the trade (`current` false) the
## career map says what it would make there: "Would make Poor tools · Standard at level 2".
## "" for a trade whose work has no tier.
func work_line(profession: String, stats: Dictionary, experience: Dictionary, current := true) -> String:
	var goods := trade_goods(profession)
	if goods.is_empty(): return ""
	var level := DwarfAssets.profession_level(profession, experience)
	var now := tier_at(profession, stats, level)
	var fields := {"quality": word(now), "goods": goods}
	for later in range(level + 1, TOP_LEVEL + 1):
		var next := tier_at(profession, stats, later)
		if next == now: continue
		fields.merge({"next": word(next), "level": later})
		return Wording.of(_data.get("lines", {}), "makes_until" if current else "would_make_until", fields)
	return Wording.of(_data.get("lines", {}), "makes" if current else "would_make", fields)


## The Equipment tab's word that a better tool of the dwarf's kind lies free, and the line
## while the dwarf fetches it (doc 318, "Tools find better hands"). `name` is the tool's.
func better_free_line(name: String) -> String:
	return Wording.of(_data.get("lines", {}), "better_free", {"name": name})


func fetching_line(name: String) -> String:
	return Wording.of(_data.get("lines", {}), "fetching_better", {"name": name})


## How long a dwarf waits before it looks again for a better tool, in game seconds: "check"
## between looks, "retry" after a fetch that failed.
func swap_seconds(kind: String) -> float:
	return float(_data.get("swap", {}).get(kind + "_seconds", 10.0))


## An order's line while it waits for the best of its trade: "Waiting for Durin".
func waiting_for(names: Array) -> String:
	return Wording.of(_data.get("lines", {}), "waiting_for", {"names": " or ".join(PackedStringArray(names))})


## The share of its work's time a tool's make adds or takes off: 5% less for each tier above
## Standard, 5% more for one below (doc 318, "What it does to a tool").
func time_shift(id: String) -> float:
	return -step(tier_of(id)) * float(_data.get("time_per_tier", 0.0))


## What a tool of this make does to the work it names, worked out: "25% less digging time".
## "" for a tool that names no work, such as the stone hammer.
func tool_effect(tool: String, id: String) -> String:
	var work := String(ContentRegistry.item_def(tool).get("equipment", {}).get("work", ""))
	var words: Dictionary = _data.get("work_time", {}).get(work, {})
	if words.is_empty(): return ""
	var share := DwarfAssets.tool_share(tool, id)
	var percent := roundi(absf(1.0 - share) * 100.0)
	return Wording.of(words, "same" if percent == 0 else ("less" if share < 1.0 else "more"), {"percent": percent})
