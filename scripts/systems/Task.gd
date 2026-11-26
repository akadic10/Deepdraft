class_name Task
extends RefCounted

## One unit of colony work-INTENT (doc 16 §2.2 — refines doc 31's schema).
##
## Tasks are first-class entities owned exclusively by the TaskManager autoload.
## A dwarf holds only a task id (int), never the object — lookups go through
## TaskManager, so a cancelled task can be freed safely while a dwarf still
## remembers its id.
##
## SCALING RULE (doc 16 §2.1): task count is O(intents), not O(blocks). A mining
## zone posts at most MAX_WORKERS zone-LEASE tasks; the per-block work never
## exists as a queued Task object. Do not create per-block tasks — ever.
##
## `priority` stores only the STATIC base value (doc 31 priority table).

## FETCH_BUILD / UNINSTALL: the furniture pipeline (doc 19 §3.3/§3.4 — a ghost
## posts ONE fetch-and-build lease; a 📤-flagged piece posts ONE uninstall
## lease). First-class types per SH parity (dedicated placement_task_group).
enum Type { MINE, HAUL, FETCH_BUILD, UNINSTALL, FELL_TREE, CRAFT, CLEAR_BOULDER, GATHER_SCREE, HARVEST_SHRUB, CLEAR_SHRUB, CLEAR_PLANT, UPROOT_SHRUB, HARVEST_TREE, FISH, COLLECT, FARM }   # SMELT/FORGE later (doc 44)
enum Status { PENDING, ASSIGNED, IN_PROGRESS, BLOCKED, COMPLETED, FAILED, CANCELLED }

## What wait_reason says until a scheduler pass has looked at the task. Code asks whether the
## reason is still this one by the constant, never by its words.
const NOT_ASSESSED := "Waiting for assessment"
## What wait_reason says when no dwarf who may do the job found a way to it: a search that ran
## out of ground, or one that reached the jobs' ceiling (doc 31, "No way found"). The job list
## shows it, and the event log says so once (EventLog). Code asks by the constant too.
const NO_WAY := "No way found"

## Task-type categories: the one place each grouping is listed (read-only).
## Work on a surface source (tree, boulder, scree, shrub, plant, a fishing spot, a finished
## batch on a workshop, a field's tile): one executor, the specialized surface-work matcher.
const SURFACE_WORK := [Type.FELL_TREE, Type.CLEAR_BOULDER, Type.GATHER_SCREE, Type.HARVEST_SHRUB,
	Type.CLEAR_SHRUB, Type.CLEAR_PLANT, Type.UPROOT_SHRUB, Type.HARVEST_TREE, Type.FISH, Type.COLLECT, Type.FARM]
## Surface work done by hand: gather pose and gather contact (no axe or pick). COLLECT takes
## a finished batch down from its workshop: the dried fish off the drying rack (doc 292).
const GATHER_WORK := [Type.GATHER_SCREE, Type.HARVEST_SHRUB, Type.CLEAR_SHRUB,
	Type.CLEAR_PLANT, Type.UPROOT_SHRUB, Type.HARVEST_TREE, Type.COLLECT]
const SHRUB_WORK := [Type.HARVEST_SHRUB, Type.CLEAR_SHRUB]
## Work every career takes unless it names its own (professions.json `work`), before
## permissions: all but fishing, which is the Ranger's (doc 292), and a field's work, which is
## the Farmer's (doc 309: its `work_first` adds FARM). Careers with a craft section add CRAFT.
const COMMON_WORK := [Type.MINE, Type.HAUL, Type.FETCH_BUILD, Type.UNINSTALL, Type.FELL_TREE, Type.CLEAR_BOULDER,
	Type.GATHER_SCREE, Type.HARVEST_SHRUB, Type.CLEAR_SHRUB, Type.CLEAR_PLANT, Type.UPROOT_SHRUB, Type.HARVEST_TREE]

## Release reasons (doc 16 §2.8) — passed through task_released for logging/AI.
enum ReleaseReason { NEED_INTERRUPT, COMBAT, PLAYER, PATH_INVALID, SOURCE_EMPTY, NO_PROGRESS, MATERIAL_UNAVAILABLE, PLAN_CHANGED, SEARCH_BUDGET_EXHAUSTED }

var id: int = -1                       # unique, assigned by TaskManager
var type: int = Type.MINE              # Task.Type
var status: int = Status.PENDING       # Task.Status
var priority: int = 1                  # STATIC base priority (1 lowest – 100 highest)
var target_pos: Vector3i = Vector3i.ZERO   # representative position (zone centroid for leases)
var payload: Dictionary = {}           # type data; MINE lease: { "zone_id": int }
var source_id: int = -1                # owning work source (zone id, workshop id), or -1
var assigned_to: int = -1              # dwarf id, or -1
var created_at: int = 0                # Time.get_ticks_msec()
var retry_at: int = 0                  # msec; BLOCKED until then (scheduler skips, never polls)
var blocked_count: int = 0             # consecutive blocked probes -> backoff + task_unreachable
var order_key := ""
var order_locator := ""
var wait_reason := NOT_ASSESSED         # why it waits, in words; NOT_ASSESSED until a pass looks
var attempt: RefCounted
var planning_context: Dictionary = {}
var recovery_paused := false


func _init(p_type: int = Type.MINE, p_priority: int = 1,
		p_target: Vector3i = Vector3i.ZERO, p_payload: Dictionary = {},
		p_source_id: int = -1) -> void:
	type = p_type
	priority = p_priority
	target_pos = p_target
	payload = p_payload
	source_id = p_source_id
	created_at = Time.get_ticks_msec()


## True when the scheduler may consider this task right now.
func is_available(now_msec: int) -> bool:
	return status == Status.PENDING and not recovery_paused and now_msec >= retry_at


## Human-readable type name (UI / debug overlay / task log).
static func type_name(t: int) -> String:
	match t:
		Type.MINE:   return "MINE"
		Type.HAUL:   return "HAUL"
		Type.FETCH_BUILD: return "FETCH_BUILD"
		Type.UNINSTALL:  return "UNINSTALL"
		Type.FELL_TREE: return "FELL_TREE"
		Type.CRAFT: return "CRAFT"
		Type.CLEAR_BOULDER: return "CLEAR_BOULDER"
		Type.GATHER_SCREE: return "GATHER_SCREE"
		Type.HARVEST_SHRUB: return "HARVEST_SHRUB"
		Type.CLEAR_SHRUB: return "CLEAR_SHRUB"
		Type.CLEAR_PLANT: return "CLEAR_PLANT"
		Type.HARVEST_TREE: return "HARVEST_TREE"
		Type.UPROOT_SHRUB: return "UPROOT_SHRUB"
		Type.FISH: return "FISH"
		Type.COLLECT: return "COLLECT"
		Type.FARM: return "FARM"
	return "UNKNOWN"
