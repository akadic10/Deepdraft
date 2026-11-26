extends "res://scripts/tests/WorkerCraftingTest.gd"

## Item quality on furniture (doc 318, step 4; ItemQualityTest has the tiers, the make and the
## tools). Ten pieces carry quality: the Carpenter's seven plank pieces and the Stonemason's
## stone stool, fire stone and hearth. A piece's quality is the third part of its appeal, beside its design
## and its wood: a point off for Poor, up to four for Legendary. The bench stamps the tier of its
## crafter's work, and Events tells a better one. A placement that asks for a wood takes any
## quality of it, the best-made piece first and not the nearest; the piece keeps its make
## installed, saved and packed again. Stock is counted by wood whatever the quality, so a Keep
## order counts every tier.
const TABLE := "base:furniture:dining_table"
const STOOL := "base:furniture:log_stool"
const TABLE_ITEM := "base:item:dining_table"
const TABLE_RECIPE := "base:recipe:dining_table"
const STONE_STOOL := "base:furniture:stone_stool"
const STONE_STOOL_ITEM := "base:item:stone_stool"
const STONE_STOOL_RECIPE := "base:recipe:stone_stool"
const STONEMASON := "base:profession:stonemason"
const CARPENTER := "base:profession:carpenter"
const OAK_WOOD := "base:material:oak"
const PINE_WOOD := "base:material:pine"
const CARRIES := ["dining_table", "bench", "board_game_table", "tool_rack", "raw_materials_crate", "finished_goods_pallet", "food_shelf", "stone_stool", "fire_stone"]
const PLAIN := ["log_bed", "door_2", "log_stool", "torch", "campfire", "crude_ladder", "crude_workbench", "carpenter_bench", "mason_bench", "log_fence",
	"log_gate", "basic_smelter", "anvil_stone", "drying_rack"]
var quality
var materials
var assets


func _run() -> void:
	create_timer(150).timeout.connect(func(): push_error("Furniture quality test timed out"); quit(1))
	await _setup_crafting_fixture()
	worker.sleep = 1.0
	quality = root.get_node("ItemQuality")
	materials = root.get_node("CraftMaterials")
	assets = root.get_node("DwarfAssets")
	_check_data()
	await _check_crafting()
	await _check_placing()
	for failure in failures: push_error(failure)
	if failures.is_empty(): print("FURNITURE_QUALITY_OK: ten pieces carry quality, it is the third part of a piece's appeal, the bench stamps it and Events tells a better tier, a placement takes the best piece of its wood, a piece keeps its make installed, saved and packed, and stock counts every tier of a wood")
	quit(0 if failures.is_empty() else 1)


## Which pieces carry quality, and what a tier does to a piece's appeal.
func _check_data() -> void:
	for name: String in CARRIES: _expect(quality.carries("base:item:" + name), "the %s carries quality" % name.replace("_", " "))
	for name: String in PLAIN: _expect(not quality.carries("base:item:" + name), "a Worker's camp good, a work station and a fence carry none: %s" % name)
	_expect(quality.trade_goods(CARPENTER) == "furniture" and quality.trade_goods(STONEMASON) == "furniture"
		and quality.work_line(CARPENTER, _stats(3), {}) == "Makes Poor furniture · Standard at level 2",
		"the Carpenter's and the Stonemason's work has a tier, which their sheets tell: %s" % quality.work_line(CARPENTER, _stats(3), {}))
	var table: Dictionary = furniture.get_defs()[TABLE]
	var totals: Array = []
	for tier: String in quality.tiers(): totals.append(float(materials.appeal(table, quality.make(OAK_WOOD, tier)).total))
	_expect(totals == [2.0, 3.0, 4.0, 5.0, 7.0], "an oak plank dining table's appeal by tier, Poor to Legendary: design 2, oak 1, and its workmanship: %s" % [totals])
	var fine: String = quality.make(OAK_WOOD, "fine")
	var parts: Dictionary = materials.appeal(table, fine)
	_expect(float(parts.design) == 2.0 and float(parts.material) == 1.0 and float(parts.quality) == 1.0, "workmanship is the third part of a piece's appeal: %s" % [parts])
	_expect(String(materials.appeal_badge(table, fine).tooltip) == "Appeal 4: 2 design + 1 material + 1 workmanship"
		and String(materials.appeal_badge(table, quality.make(OAK_WOOD, "poor")).tooltip) == "Appeal 2: 2 design + 1 material − 1 workmanship"
		and String(materials.appeal_badge(table, OAK_WOOD).tooltip) == "Appeal 3: 2 design + 1 material",
		"the badge names the third part, and a Standard piece reads as before: %s" % materials.appeal_badge(table, fine).tooltip)
	_expect(float(materials.appeal(furniture.get_defs()[STONE_STOOL], "#fine").total) == 2.0, "a Fine stone stool, which has no wood, gives its design's 1 and 1 more")
	var rows: Array = materials.inspection_rows(table, fine)
	_expect(rows.any(func(row: Array) -> bool: return row[0] == "Quality" and row[1] == "Fine") and rows.any(func(row: Array) -> bool: return row[0] == "Material" and row[1] == "Oak")
		and materials.inspection_rows(table, OAK_WOOD).any(func(row: Array) -> bool: return row[0] == "Quality" and row[1] == "Standard")
		and not materials.inspection_rows(furniture.get_defs()[STOOL], OAK_WOOD).any(func(row: Array) -> bool: return row[0] == "Quality"),
		"a piece that carries quality says how well it was made, Standard too, and a log stool says nothing: %s" % [rows])
	_expect(materials.is_of(fine, OAK_WOOD) and materials.is_of(OAK_WOOD, OAK_WOOD) and materials.is_of(fine, "") and materials.is_of(fine, fine)
		and not materials.is_of(fine, PINE_WOOD) and not materials.is_of(OAK_WOOD, fine) and not materials.is_of(quality.make(OAK_WOOD, "poor"), fine),
		"a wanted wood is met by any quality of it, and a wanted make only by that make")


## The mason's bench stamps the tier of its Stonemason's work, and Events tells a better tier.
func _check_crafting() -> void:
	_mason_bench_at(Vector3i(45, 20, 42))
	worker.stats = _stats(3)   # an Average fit: Poor work at level 1, Standard from level 2
	worker.profession_experience[STONEMASON] = 9
	_expect(await _stool() and _count(STONE_STOOL_ITEM) == 1, "a level-one Stonemason of Average fit makes a stone stool")
	var poor: Node3D = drops.nearest_loose_of_key(STONE_STOOL_ITEM, worker.current_cell())
	_expect(poor != null and materials.of_item(poor) == "#poor" and String(drops.get_explorer_data(poor).title) == "Poor stone stool (packed)",
		"and it is a Poor stone stool, a make with no wood: %s" % (drops.get_explorer_data(poor).title if poor != null else "none"))
	var told: Array = root.get_node("EventLog").entries().filter(func(entry: Dictionary) -> bool: return String(entry.get("line", "")) == "work_better")
	_expect(told.size() == 1 and String(told[0].text) == "%s's work is now Standard." % worker.dwarf_name, "Events tells that the Stonemason's work is now Standard")
	_expect(await _stool() and _count(STONE_STOOL_ITEM) == 2, "the Stonemason, now level two, makes a second")
	var plain: Node3D = drops.nearest_loose_of_key(STONE_STOOL_ITEM, worker.current_cell(), {poor: true})
	_expect(plain != null and materials.of_item(plain) == "" and String(drops.get_explorer_data(plain).title) == "Stone stool (packed)" and drops.quantity_of(plain) == 1,
		"and it is a Standard one, named as every stool was, a good of its own beside the Poor one")


## A placement takes the best piece of the wood it asks for; the piece keeps its make.
func _check_placing() -> void:
	var fine: String = quality.make(OAK_WOOD, "fine")
	var legendary: String = quality.make(PINE_WOOD, "legendary")
	# The Fine oak table lies farthest. Pine's best is better than any oak.
	drops.spawn_drop(TABLE_ITEM, 1, Vector3i(42, 21, 40), quality.make(OAK_WOOD, "poor"))
	drops.spawn_drop(TABLE_ITEM, 1, Vector3i(43, 21, 40), OAK_WOOD)
	drops.spawn_drop(TABLE_ITEM, 1, Vector3i(44, 21, 40), legendary)
	drops.spawn_drop(TABLE_ITEM, 1, Vector3i(50, 21, 46), fine)
	_expect(furniture.get_material_stock(TABLE) == {OAK_WOOD: 3, PINE_WOOD: 1}, "Place counts the tables by wood, whatever their quality: %s" % [furniture.get_material_stock(TABLE)])
	_expect(furniture.get_quality_stock(TABLE, OAK_WOOD) == {"poor": 1, "standard": 1, "fine": 1} and int(furniture.get_quality_stock(TABLE).get("legendary", 0)) == 1,
		"and by quality within a wood: %s" % [furniture.get_quality_stock(TABLE, OAK_WOOD)])
	# Three oak tables and a Keep order for three: every quality of the wood counts.
	var keep: int = crafting.queue_order(TABLE_RECIPE, 3, true, ["base:item:oak_plank"])
	var status: String = crafting.status(crafting.get_order(keep), inventory_script.snapshot(drops, furniture))
	_expect(status == "Stock target met", "a Keep order counts every quality of its wood: %s" % status)
	crafting.remove_order(keep)
	# Oak is asked for: the Fine oak table is installed, past the nearer Poor and Standard ones and the better pine one.
	var oak = await _placed(OAK_WOOD, Vector3i(52, 20, 40))
	_expect(oak != null and oak.material_id == fine and oak.display_name() == "Fine oak plank dining table"
		and float(materials.appeal(oak.def, oak.material_id).total) == 4.0,
		"a placement that asks for oak takes the best oak table, the Fine one: %s" % (oak.display_name() if oak != null else "none"))
	# Any wood: the best of all, the Legendary pine one.
	var any = await _placed("", Vector3i(52, 20, 46))
	_expect(any != null and any.material_id == legendary and any.display_name() == "Legendary pine plank dining table",
		"a placement of any wood takes the best table there is: %s" % (any.display_name() if any != null else "none"))
	_expect(furniture.get_quality_stock(TABLE) == {"poor": 1, "standard": 1}, "the Poor and the Standard oak tables are what is left: %s" % [furniture.get_quality_stock(TABLE)])
	if oak == null or any == null: return
	# Its window, its save, and packing it again.
	var window: Dictionary = furniture.get_explorer_data("installed:%d" % oak.installed_id)
	_expect(String(window.title) == "Fine oak plank dining table" and window.get("tile") == quality.tile("fine")
		and String(window.badge.tooltip) == "Appeal 4: 2 design + 1 material + 1 workmanship"
		and window.rows.any(func(row: Array) -> bool: return row[0] == "Quality" and row[1] == "Fine"),
		"the installed table's panel names its quality, takes its tile colour and counts its workmanship: %s" % window.badge.tooltip)
	var saved: Dictionary = JSON.parse_string(JSON.stringify(furniture.serialize_state()))
	var validator = load("res://scripts/components/SaveSnapshotValidator.gd")
	var catalogs: Dictionary = root.get_node("SaveManager")._capture_catalogs()
	_expect(saved.installed.any(func(entry: Dictionary) -> bool: return entry.key == TABLE and entry.material_id == fine)
		and validator._validate(saved, validator.SCENE.furniture, "furniture", catalogs).is_empty(),
		"an installed Fine table saves with its make, and the save check takes it")
	_expect(validator._carries(TABLE_ITEM, fine, catalogs) and not validator._carries("base:item:log_stool", fine, catalogs),
		"a save that gives a tier to a piece that carries none is rejected")
	furniture._teardown_installed(oak.installed_id, true)
	await _frames(2)
	_expect(drops.nearest_loose_of_key(TABLE_ITEM, Vector3i.ZERO, {}, "", -1, fine) != null and furniture.get_quality_stock(TABLE, OAK_WOOD).get("fine", 0) == 1,
		"packed again it is the same Fine oak table")


## Places a dining table of a wood ("" for any) at a cell and waits for it; the installed piece.
func _placed(wood: String, cell: Vector3i):
	furniture.material_choices[TABLE] = wood
	furniture.activate_for(TABLE, true)
	furniture._hover_cell = cell
	furniture._confirm_ghost()
	furniture.deactivate()
	for i in range(1500):
		for piece in furniture._installed.values():
			if piece.furniture_key == TABLE and piece.origin_cell == cell: return piece
		await _tick()
	return null


## Has the Stonemason make one stone stool; true once its order is done.
func _stool() -> bool:
	drops.spawn_drop(STONE, 1, Vector3i(42, 21, 40))
	return await _completed(crafting.queue_order(STONE_STOOL_RECIPE, 1))


## Every stat at one step, so a dwarf's fit for any trade is that step.
func _stats(step: int) -> Dictionary:
	var stats := {}
	for id: String in assets.stat_ids(): stats[id] = step
	return stats
