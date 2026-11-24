extends RefCounted

## How a dwarf moves while it talks, listens or says hello (doc 41, "Company"). Like DwarfIdleGesture
## these are plain functions of the time and the dwarf, so nothing is saved and two dwarves never move
## as one. Each answers a pose to lay over the clip that wrote the frame (DwarfBodyRig.talk_overlay):
## the head's turn, nod and tilt, the body's lean and rise, and how far each hand moves from where it
## rests. A hand's move is (in, up, forward): `in` is toward the middle of the body, so one number
## serves both hands, standing or seated.
const EASE := .35
## Hands talk at arm's length, in front of the head's face, so they show from above.
const TALK := Vector3(.05,.8,1.1)
const BEAT := 3.3   # beats of the hands a second while talking
const HEAD_REACH := 1.15   # how far a head turns to another dwarf, in radians

## What a topic's mime is called in data/dwarves/social.json.
const MIMES := ["talk","swing","hammer","this_big","this_bigger","point_up","sleep","belly","arms_crossed","pull","stroke"]


static func still() -> Dictionary:
	return {"yaw":0.0,"nod":0.0,"tilt":0.0,"lean":0.0,"rise":0.0,"left":Vector3.ZERO,"right":Vector3.ZERO,"left_turn":0.0,"right_turn":0.0}


## The dwarf with the turn. `t` is seconds into the turn and `left` seconds until it ends.
static func speaking(t: float, left: float, dwarf_seed: int, mime: String) -> Dictionary:
	var pose := still()
	var weight := smoothstep(0.0,EASE,t)*smoothstep(0.0,EASE,left)
	var beat := t*BEAT*TAU+dwarf_seed
	# The head goes with the words whatever the hands do.
	pose.nod = (.05+.045*sin(beat))*weight
	pose.tilt = .05*sin(t*1.9+dwarf_seed)*weight
	pose.lean = .07*weight
	match mime:
		"swing":
			# One hand up by the head and the other before the chest, then both down and out in front: a
			# pick's or an axe's swing. Neither crosses the face.
			var phase := fposmod(t,1.15)/1.15
			var drop := smoothstep(.5,.72,phase)-smoothstep(.86,1.0,phase)
			pose.right = Vector3(-.3,1.9,.2).lerp(Vector3(.55,.35,1.3),drop)
			pose.left = Vector3(.35,1.0,.9).lerp(Vector3(.55,.45,1.3),drop)
			pose.lean += .12*drop*weight
			pose.nod += .08*drop*weight
		"hammer":
			# One hand holds the work, the other knocks on it.
			var knock := absf(sin(t*PI*2.3))
			pose.left = Vector3(.3,.5,1.1)
			pose.right = Vector3(.3,.5+.7*knock*knock,1.15)
		"this_big", "this_bigger":
			# Hands apart: a fish this big.
			var wide := -.15 if mime == "this_big" else -.5
			var shake := .05*sin(t*9.0)
			pose.left = Vector3(wide+shake,.95,1.0)
			pose.right = Vector3(wide+shake,.95,1.0)
			pose.nod -= .06*weight
		"point_up":
			# A hand at the sky, and a look after it.
			pose.right = Vector3(-.2,2.0+.06*sin(t*6.0),.35)
			pose.left = TALK*Vector3(1,.5,1)
			pose.nod = -.2*weight
		"sleep":
			# A cheek on folded hands.
			pose.left = Vector3(.05,1.4,.95)
			pose.right = Vector3(1.75,1.32,1.0)
			pose.tilt = .28*weight
			pose.nod = .04*weight
		"belly":
			# A hand round and round on a full belly.
			pose.right = Vector3(.62+.13*cos(t*4.2),.2+.13*sin(t*4.2),.8)
			pose.left = TALK*Vector3(1,.35,.6)
		"arms_crossed":
			# Arms folded and a shake of the head.
			pose.left = Vector3(.95,.55,.85)
			pose.right = Vector3(.95,.42,.98)
			pose.yaw = .2*sin(t*5.5)*weight*(1.0 if fposmod(t,2.4) < 1.1 else 0.0)
			pose.lean = -.03*weight
		"pull":
			# Both hands low, hauling something up out of the ground.
			var haul := fposmod(t,.9)/.9
			var up := smoothstep(0.0,.55,haul)-smoothstep(.75,1.0,haul)
			pose.left = Vector3(.4,-.1+.6*up,1.1)
			pose.right = Vector3(.4,-.1+.6*up,1.1)
			pose.lean += .1*(1.0-up)*weight
		"stroke":
			# One hand low and out in front, drawing long slow strokes along a warm back that is not there:
			# the cat. The other hangs loose, and the head leans a little toward it.
			var along := sin(t*TAU*.8)
			pose.right = Vector3(.45,.1,.85+.3*along)
			pose.left = Vector3(.05,.3,.55)
			pose.nod = .1*weight
			pose.lean += .04*weight
		_:
			# Plain talk: the hands come up and beat with the words, and now and then open wide.
			var open := smoothstep(0.0,.3,fposmod(t+dwarf_seed*.37,2.6)-1.9)*(1.0-smoothstep(.45,.7,fposmod(t+dwarf_seed*.37,2.6)-1.9))
			pose.left = TALK+Vector3(-.3*open,.16*sin(beat)+.18*open,0)
			pose.right = TALK+Vector3(-.3*open,.16*sin(beat+PI)+.18*open,0)
	pose.left *= weight
	pose.right *= weight
	return pose


## The dwarf whose turn it is not: it nods, tilts its head and now and then shakes with a laugh.
static func listening(t: float, dwarf_seed: int) -> Dictionary:
	var pose := still()
	var since := fposmod(t+dwarf_seed*.61,2.3)
	pose.nod = .13*sin(clampf(since/.5,0.0,1.0)*PI)
	pose.tilt = .06*sin(t*.8+dwarf_seed)
	# One slot in four, for most of a second.
	var slot := floori((t+dwarf_seed)/3.0)
	if hash(slot*7919+dwarf_seed) % 4 == 0:
		var into := fposmod(t+dwarf_seed,3.0)-1.0
		if into > 0.0 and into < .8:
			var fade := sin(into/.8*PI)
			pose.rise = .05*absf(sin(into*22.0))*fade
			pose.nod = -.1*fade
	return pose


## A hello in passing, `length` seconds long: the head turns `yaw` to the other dwarf, and a dwarf
## with free hands raises the one on that side and waves it. A dwarf with busy hands nods.
static func hello(t: float, length: float, yaw: float, wave: bool) -> Dictionary:
	var pose := still()
	var weight := smoothstep(0.0,.25,t)*smoothstep(0.0,.3,length-t)
	pose.yaw = yaw*weight
	if not wave:
		pose.nod = .22*sin(clampf(t/.6,0.0,1.0)*PI)
		return pose
	var wag := sin(t*15.0)
	var raised := Vector3(-.3+.12*wag,1.75,.35)*weight
	if yaw >= 0.0:
		pose.left = raised
		pose.left_turn = -.35*wag*weight
	else:
		pose.right = raised
		pose.right_turn = .35*wag*weight
	pose.nod = -.05*weight
	return pose
