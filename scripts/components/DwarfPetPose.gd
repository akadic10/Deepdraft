extends RefCounted

## How a dwarf holds itself while it pets the colony's cat (doc 41, "Company"; doc 321, step 3). Like
## DwarfTalkPose these are plain functions of the time and the dwarf, so nothing is saved and two dwarves
## never move as one. `stroking` answers a pose to lay over the clip that wrote the frame
## (DwarfBodyRig.pet_overlay): the dwarf squats BESIDE the cat, not over it (the body sinks and sits a touch
## back, the head tips down, and the whole drawn dwarf stands off to its left and a little back from the cat,
## so a 2-block head and a broad back do not cover a cat half a block high from the camera), the right hand
## reaches the longer way to the cat's head and strokes, the left rests on a knee. Every dwarf is drawn the
## same way round, so the pose turns with the dwarf and favours no side of the world, and the cat shows
## whichever side the dwarf comes from. It is only how the dwarf is drawn: the logical dwarf keeps its one cell
## and its height of three blocks (Hard Rules 4 and 6). A hand's move is (in, up, forward) from where it
## rests, as DwarfTalkPose's.
const EASE := .7                       # seconds to get down, and to rise again
const DROP := .6                       # how far the body sinks, in blocks
const LEAN := -.1                      # how far it leans forward about its belt (a touch back), in radians
const NOD := .2                        # how far the head tips down beyond the lean, in radians
const HEAD_REACH := .3                 # how far the head turns to the cat, in radians
const SIDE := 1.0                      # how far to the side of its place the dwarf is drawn, in blocks
const BACK := .5                       # and how far back from the cat
const PALM := .875                     # how far from the middle of the body a resting palm hangs
const REACH := Vector3(0, .25, -.31)   # the stroking hand: over the cat's head, its height and how far short of the cat's middle
const STROKE := Vector3(0, .04, .24)   # and how far it travels each way along the cat's back
const KNEE := Vector3(.3, -.28, .4)    # the other hand, on its knee
const STROKES := .8                    # strokes a second


static func still() -> Dictionary:
	return {"yaw": 0.0, "nod": 0.0, "tilt": 0.0, "lean": 0.0, "drop": 0.0, "shift": Vector3.ZERO, "ease": 0.0,
		"left": Vector3.ZERO, "right": Vector3.ZERO, "left_turn": 0.0, "right_turn": 0.0}


## The dwarf `t` seconds into a play of `length` seconds. `yaw` is how far the cat lies to either side of the
## way the dwarf faces, and `gap` how far off it is. The `shift` is not eased: the rig's crossfade
## (DwarfBodyRig.blend_pose) takes the dwarf there, a step at a time, and back; `ease` says how far the rest
## of the pose has come.
static func stroking(t: float, length: float, dwarf_seed: int, yaw: float, gap := 1.0) -> Dictionary:
	var pose := still()
	var weight := smoothstep(0.0, EASE, t) * smoothstep(0.0, EASE, length - t)
	var stroke := sin(t * TAU * STROKES + dwarf_seed)
	pose.shift = Vector3(SIDE, 0.0, -BACK)   # +x is the dwarf's left
	pose.ease = weight
	pose.drop = DROP * weight
	pose.lean = (LEAN + .03 * stroke) * weight
	pose.nod = (NOD + .04 * stroke) * weight
	pose.tilt = .06 * sin(t * .9 + dwarf_seed) * weight
	pose.yaw = clampf(yaw + atan2(-SIDE, gap + BACK), -HEAD_REACH, HEAD_REACH) * weight
	pose.left = KNEE * weight
	pose.right = (Vector3(PALM - SIDE + REACH.x, REACH.y, gap + BACK + REACH.z) + STROKE * stroke) * weight
	return pose
