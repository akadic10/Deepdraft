extends RefCounted

## Worker-owned geometry only. The snapshot contains copied values, never live
## scene nodes, solver state, textures or materials. GPU upload stays on the main thread.
##
## What a quad hands the water shader (scripts/shaders/water_surface.gdshaderinc):
##   UV       its own square. On the body of a fall or a step x runs down from the brink the
##            water drops from (0) to its foot (1), so a fall whose top the cut hides starts
##            part of the way down. On the body's crest, the part lit from above, x runs back
##            from the brink, under zero, and y is the place along the lip in blocks.
##   UV2      x = kind (SURFACE, FALL, STEP, EDGE, CUT); y = the water's depth, or a fall's, a
##            step's or a cut's height in blocks.
##   COLOR    rgb = the ground under a film of water; a = which of the eight columns
##            around are not this water (one bit each, in the order of RING, over 255).
##   CUSTOM0  the motion slots of the columns of this water that meet at the vertex.
##   CUSTOM1  how far the quad's four corners are from the nearest bank and from the nearest
##            shallower water of its own (its shallows): two bytes to a number, the bank's
##            plus 256 times the shallows',
##   CUSTOM2  from the foot of the nearest fall, and
##   CUSTOM3  from the lip of the nearest fall, each as a share of its reach.
##
## The result holds two meshes: `arrays`, the water, and `skirts`, the faces that hang under a
## tile's borders (see `_margin`). A skirt lies under the next tile's surface, which clear water
## lets the eye through, so WaterRenderer draws the skirts after every surface.
const Flow := preload("res://scripts/components/WaterFlow.gd")
const WorldSize := preload("res://scripts/systems/WorldSize.gd")
const Palette := preload("res://scripts/components/WaterPalette.gd")
## A FALL and a STEP are the parts of a body of falling water (`_body`); an EDGE is a step too
## small to be one. A CUT is the water in section where the world ends, from its surface to
## its floor.
enum {SURFACE, FALL, STEP, EDGE, CUT}
## Columns beyond a tile that its banks, falls and foam are worked out over.
const HALO := 5
## Neighbouring columns whose levels are closer than this are one water: they share
## corners, so the surface slopes from one to the next instead of stepping.
const JOIN_STEP := 0.6
## Water shallower than this is a film the ground shows through.
const FILM_DEPTH := 0.35
const BANK_REACH := 4.0
const FOOT_REACH := 5.0
const LIP_REACH := 4.0
const FORMAT := (Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT) \
	| (Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM1_SHIFT) \
	| (Mesh.ARRAY_CUSTOM_RGBA8_UNORM << Mesh.ARRAY_FORMAT_CUSTOM2_SHIFT) \
	| (Mesh.ARRAY_CUSTOM_RGBA8_UNORM << Mesh.ARRAY_FORMAT_CUSTOM3_SHIFT)
const NONE := Vector3i(-1,-1,-1)
const EMPTY: Array = []
## West, east, north, south, then the four diagonals. A side is one of the first four.
const RING: Array[Vector2i] = [Vector2i(-1,0),Vector2i(1,0),Vector2i(0,-1),Vector2i(0,1),
	Vector2i(-1,-1),Vector2i(1,-1),Vector2i(-1,1),Vector2i(1,1)]
## A quad's corners a, b, c, d, and the two of them on each side in the order of RING.
const CORNERS: Array[Vector2i] = [Vector2i(0,0),Vector2i(0,1),Vector2i(1,1),Vector2i(1,0)]
const SIDE_CORNERS: Array[Vector2i] = [Vector2i(1,0),Vector2i(3,2),Vector2i(0,3),Vector2i(2,1)]
## Which corner of a column a point is, by its offset from the column (x*2+z).
const CORNER_AT: Array[int] = [0,1,3,2]
## The four columns that meet at a corner point.
const MEETING: Array[Vector2i] = [Vector2i(-1,-1),Vector2i(0,-1),Vector2i(-1,0),Vector2i(0,0)]
## Neighbours already measured when sweeping north-west to south-east, and back.
const SWEEP_DOWN: Array[int] = [0,2,4,5]
const SWEEP_UP: Array[int] = [1,3,7,6]
## An upright face that stands before the ground's own leans this far off it at its foot, so
## the two never flicker against each other.
const LEAN := 0.025
## A water shallower than this at the world's edge shows no section.
const CUT_MIN := 0.02
## A fall's foot dips this far under the pool it lands in, whose surface slopes.
const FOOT_DIP := 0.05
## A body's crest sinks this share of how far it runs out, from the lip to the brink.
const CREST_SLOPE := 0.25
## How deep a wash is drawn: the sheet of water a fall leaves on a ledge that holds none
## (WaterRenderer._washes). It is under `small_step_height`, so its edge on dry ground is a
## rim of the surface and no white water of its own.
const WASH_DEPTH := 0.1
const FAR := [255,255,255,255]
## The same for a bank and its shallows together: both bytes full at every corner.
const FAR_BANKS := [65535.0,65535.0,65535.0,65535.0]
## The deepest of the tones (WaterPalette.TONES). It alone has two bands along a shore.
const ABYSS := 3

var snapshot: Dictionary
var result: Dictionary = {}
var _water: RefCounted
var _cut := 0.0
var _origin := Vector2i.ZERO
var _margin := 0.0
var _small_step := 0.0
var _fall_body := 0.0            # the most a body of falling water stands out from its lip,
var _body_share := 0.0           # and the share of its drop it stands out
var _slots: Dictionary = {}      # drawn water space -> motion slot
var _level: Dictionary = {}      # drawn water space -> the level it shows
var _columns: Dictionary = {}    # column -> its drawn water spaces
var _near: Dictionary = {}       # drawn water space -> the same water in the eight columns around
var _bank: Dictionary = {}       # drawn water space -> blocks from its middle to the nearest bank
var _tone: Dictionary = {}       # drawn water space -> the tone of its depth, 0 (shallow) to ABYSS; empty where all is one tone
var _depth_low := INF            # the shallowest water drawn here,
var _depth_high := 0.0           # and the deepest
## For each tone but the shallowest: drawn water space of that tone or deeper -> blocks from its
## middle to the nearest water of its own that is shallower than that tone.
var _under: Array[Dictionary] = [{},{},{},{}]
var _stepped := false            # some water here lies beside shallower water of its own
var _deep_band := 0.0
var _order: Array[Vector3i] = [] # the drawn water of the tile and its halo, north-west to south-east
var _washes: Dictionary = {}     # a wash -> the water that feeds it
var _foot_seeds: Dictionary = {}
var _lip_seeds: Dictionary = {}
var _cut_falls: Array = []
var _skirts: Array = []          # [the two points a skirt hangs from, the side's normal, the colour, the depth, the floor]
var _foot: Dictionary = {}
var _lip: Dictionary = {}
var _fall_sites: Array = []
var _corner_of: Dictionary = {}  # Vector4i(water space, corner) -> index into the lists below
var _corner_heights := PackedFloat32Array()
var _corner_banks := PackedFloat32Array()
var _corner_slots := PackedFloat32Array()
var _corner_members: Array = []  # the water spaces that meet at each corner
var _corner_under := PackedFloat32Array()   # each corner's reading of `_under` for each tone, once asked
var _side_found := false
var _side_falling := false
var _side_lower := 0.0
var _side_receiver := NONE
var _verts := PackedVector3Array()
var _norms := PackedVector3Array()
var _colors := PackedColorArray()
var _indices := PackedInt32Array()
var _uvs := PackedVector2Array()
var _surface_data := PackedVector2Array()
var _corner_data := PackedFloat32Array()
var _bank_data := PackedFloat32Array()
var _foot_data := PackedByteArray()
var _lip_data := PackedByteArray()

func build() -> void:
	var started := Time.get_ticks_usec()
	var flow := Flow.new()
	# The snapshot leaves out dry ground that no water has reached; to these rules that is
	# solid. The table is a copy, so what the worker looks up never changes the snapshot
	# the next capture is compared with.
	flow._spans = (snapshot.spans as Dictionary).duplicate()
	flow.spans_at = func(_column: Vector2i) -> Array: return []
	flow.mass = snapshot.mass
	flow.epsilon = snapshot.epsilon
	# A wash holds no water. Here, and nowhere else, it is given the depth it is drawn with,
	# in a table of the builder's own.
	_washes = snapshot.washes
	if not _washes.is_empty():
		flow.mass = (snapshot.mass as Dictionary).duplicate()
		for key: Vector3i in _washes: flow.mass[key] = roundi(WASH_DEPTH*Flow.UNITS)
	_water = flow
	_cut = int(snapshot.slice)+1.0
	_origin = Vector2i(snapshot.tile)*32
	var palette: Dictionary = snapshot.palette
	# A neighbouring tile may still show its water up to one redraw step off
	# (WaterRenderer). A skirt on the tile border reaches that far below where the two
	# meet, under the neighbour's surface, so the seam never opens a crack.
	_margin = float(palette.get("redraw_level_step",0.0))
	_small_step = float(palette.get("small_step_height",0.125))
	_fall_body = float(palette.fall_body)
	_body_share = float(palette.fall_body_share)
	var bands: Array = palette.shore_bands
	_deep_band = float(bands[1])-float(bands[0])
	_gather()
	_measure_banks()
	_measure_shallows()
	for key: Vector3i in _level: _find_falls(key,float(_level[key]),true)
	for key: Vector3i in snapshot.cut: _find_falls(key,_water.level(key),false)
	_foot = _spread(_foot_seeds,FOOT_REACH)
	_lip = _spread(_lip_seeds,LIP_REACH)
	for key: Vector3i in snapshot.visible: _draw(key)
	for fall: Dictionary in _cut_falls: _draw_cut_fall(fall)
	var arrays := _take()
	for skirt: Array in _skirts:
		var first: Vector3 = skirt[0]
		var second: Vector3 = skirt[1]
		# Lit as surface, like any tiny step. Below the water's own floor the ground's face stands behind it.
		_face(first,second,first.y-_margin,second.y-_margin,skirt[2],Vector3.UP,skirt[3],EDGE,skirt[4],maxf(first.y,second.y),
			minf(first.y,second.y)-_margin < float(skirt[5])-0.0001)
	result = {"arrays":arrays,"skirts":_take(),"falls":_fall_sites,"build_usec":Time.get_ticks_usec()-started}

## Hands over the quads drawn so far as one mesh's arrays, and starts the next mesh empty.
func _take() -> Array:
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = _verts
	arrays[Mesh.ARRAY_NORMAL] = _norms
	arrays[Mesh.ARRAY_COLOR] = _colors
	arrays[Mesh.ARRAY_INDEX] = _indices
	arrays[Mesh.ARRAY_TEX_UV] = _uvs
	arrays[Mesh.ARRAY_TEX_UV2] = _surface_data
	arrays[Mesh.ARRAY_CUSTOM0] = _corner_data
	arrays[Mesh.ARRAY_CUSTOM1] = _bank_data
	arrays[Mesh.ARRAY_CUSTOM2] = _foot_data
	arrays[Mesh.ARRAY_CUSTOM3] = _lip_data
	# A packed array is shared, not copied: the next mesh needs arrays of its own.
	_verts = PackedVector3Array()
	_norms = PackedVector3Array()
	_colors = PackedColorArray()
	_indices = PackedInt32Array()
	_uvs = PackedVector2Array()
	_surface_data = PackedVector2Array()
	_corner_data = PackedFloat32Array()
	_bank_data = PackedFloat32Array()
	_foot_data = PackedByteArray()
	_lip_data = PackedByteArray()
	return arrays

## The water this tile draws and the drawn water around it, with the same water in each
## of the eight columns around every space.
func _gather() -> void:
	for source: Dictionary in [snapshot.visible,snapshot.around]:
		for key: Vector3i in source:
			_slots[key] = int(source[key])
			var depth: float = _water.volume(key)
			_level[key] = minf(key.y+depth,_cut)
			if depth < _depth_low: _depth_low = depth
			if depth > _depth_high: _depth_high = depth
			var col := Vector2i(key.x,key.z)
			if _columns.has(col): (_columns[col] as Array).append(key)
			else: _columns[col] = [key]
	for key: Vector3i in _level:
		var level: float = _level[key]
		var near: Array[Vector3i] = []
		near.resize(8)
		for i in 8:
			var col := Vector2i(key.x,key.z)+RING[i]
			# Where the world ends the water goes on as far as anyone can tell: no bank, no foam.
			near[i] = key if _outside(col) else _same(col,level)
		_near[key] = near

func _outside(col: Vector2i) -> bool:
	return col.x < 0 or col.y < 0 or col.x >= WorldSize.WORLD_SIZE_X or col.y >= WorldSize.WORLD_SIZE_Z

func _same(col: Vector2i, level: float) -> Vector3i:
	var best := NONE
	var gap := JOIN_STEP
	for other: Vector3i in _columns.get(col,EMPTY):
		var apart := absf(float(_level[other])-level)
		if apart < gap:
			gap = apart
			best = other
	return best

## Blocks from the middle of each column to the nearest bank: half a block where a side
## has no water of its own, and on from there by two sweeps over the columns.
func _measure_banks() -> void:
	for z in range(_origin.y-HALO,_origin.y+32+HALO):
		for x in range(_origin.x-HALO,_origin.x+32+HALO):
			for key: Vector3i in _columns.get(Vector2i(x,z),EMPTY): _order.append(key)
	for key: Vector3i in _order:
		var near: Array[Vector3i] = _near[key]
		var value := BANK_REACH
		for i in 8:
			if near[i] != NONE: continue
			if i < 4:
				value = 0.5
				break
			value = 0.7071
		_bank[key] = value
	for sweep in 2:
		var steps := SWEEP_DOWN if sweep == 0 else SWEEP_UP
		for n in _order.size():
			var key := _order[n] if sweep == 0 else _order[_order.size()-1-n]
			var best: float = _bank[key]
			if best <= 0.5: continue
			var near: Array[Vector3i] = _near[key]
			for i: int in steps:
				if near[i] != NONE: best = minf(best,float(_bank[near[i]])+(1.0 if i < 4 else 1.4142))
			_bank[key] = best

## Blocks from the middle of each column to the nearest shallower water of its own, once for
## each tone such water may lie under. Deeper water lightens toward it as toward a bank (the
## shader's rule), so a tone never ends along the square edge of a column: a river runs into
## its lake's shore band, and a shelf under a lake is a soft patch.
func _measure_shallows() -> void:
	# Water of one tone, as most tiles hold, has no shallows to measure.
	var depths: Array = snapshot.palette.tone_depths
	var deepest := Palette.tone_index(depths,_depth_high)
	if Palette.tone_index(depths,_depth_low) >= deepest: return
	for key: Vector3i in _level: _tone[key] = Palette.tone_index(depths,_water.volume(key))
	var fronts: Array = [[],[],[],[]]
	# Counted out from the shallower water: under a lake that is a few shelves and a river's
	# mouth, where the deeper water is the lake itself.
	for key: Vector3i in _order:
		var tone: int = _tone[key]
		if tone == deepest: continue
		var near: Array[Vector3i] = _near[key]
		for i in 8:
			if near[i] == NONE: continue
			# This water lies under every tone from the one above its own up to its neighbour's.
			for level in range(tone+1,int(_tone[near[i]])+1): _reach(level,near[i],0.5 if i < 4 else 0.7071,fronts[level])
	# And on from column to column, through the water of each tone or deeper.
	for level in range(1,ABYSS+1):
		var front: Array = fronts[level]
		var table: Dictionary = _under[level]
		var head := 0
		while head < front.size():
			var key: Vector3i = front[head]
			head += 1
			var from: float = table[key]
			var near: Array[Vector3i] = _near[key]
			for i in 8:
				var other := near[i]
				var away := from+(1.0 if i < 4 else 1.4142)
				if other == NONE or away >= float(table.get(other,BANK_REACH)) or int(_tone[other]) < level: continue
				table[other] = away
				front.append(other)

## Notes that `key` is `away` blocks from water shallower than `level`, if that is nearer than
## it knew, and has its neighbours hear of it.
func _reach(level: int, key: Vector3i, away: float, front: Array) -> void:
	var table: Dictionary = _under[level]
	if away >= float(table.get(key,BANK_REACH)): return
	table[key] = away
	front.append(key)
	_stepped = true

## How far a corner is from water shallower than the tone `level`: nothing where such water of
## its own meets it there, else on from the nearest column that meets there. Every water at a
## corner reads the same, so a band's edge runs from deep water into the deepest with no jog.
func _under_at(corner: int, level: int) -> float:
	var known := _corner_under[corner*4+level]
	if known >= 0.0: return known
	var away := BANK_REACH
	var table: Dictionary = _under[level]
	for member: Vector3i in _corner_members[corner]:
		if int(_tone[member]) < level:
			away = 0.0
			break
		away = minf(away,float(table.get(member,BANK_REACH))+0.5)
	_corner_under[corner*4+level] = away
	return away

## How far a corner is from shallower water in the bands of water of the tone `tone`. The
## deepest water has two bands: water a tone up stands where its second starts, so that band
## runs on from it, and anything shallower at the start of its first, as a bank does.
func _shallows_at(tone: int, corner: int) -> float:
	if tone < ABYSS: return _under_at(corner,tone)
	return minf(_under_at(corner,ABYSS-1),_under_at(corner,ABYSS)+_deep_band)

## What the water of `key` meets on one side: the space it opens into there, and whether it
## falls into it, which is a drop of more than a block onto a lower floor. Every such side
## falls. The solver pours a water down its lowest side only (WaterFlow.run_cells), and drawn
## so a river three wide leaves a ledge as strands with bare rock between them; the picture
## covers the whole drop (doc 33, "Falls").
func _side(key: Vector3i, col: Vector2i, top: float) -> void:
	_side_found = false
	_side_falling = false
	_side_lower = float(key.y)
	_side_receiver = NONE
	for next: Vector2i in _water.spans(col):
		if next.x >= top or next.y <= key.y: continue
		_side_found = true
		_side_receiver = Vector3i(col.x,next.x,col.y)
		_side_lower = minf(top,_water.level(_side_receiver))
		_side_falling = next.x < key.y and top-_side_lower > 1.0
		break

## Every fall this tile can see: its foot foams the pool it lands in and its lip
## quickens the water above it, whichever tile draws its body. A fall whose top the
## cut hides is drawn by the tile it lands in.
func _find_falls(key: Vector3i, top: float, drawn: bool) -> void:
	var near: Array = _near.get(key,EMPTY)
	for i in 4:
		var col := Vector2i(key.x,key.z)+RING[i]
		if drawn and near[i] != NONE and _water.spans(col).size() == 1: continue
		_side(key,col,top)
		if not _side_falling or _side_lower >= _cut: continue
		if _level.has(_side_receiver) and absf(float(_level[_side_receiver])-_side_lower) < JOIN_STEP:
			_foot_seeds[_side_receiver] = true
		if drawn: _lip_seeds[key] = true
		elif _inside(col): _cut_falls.append({"key":key,"side":i,"top":top,"lower":_side_lower,"receiver":_side_receiver})

func _inside(col: Vector2i) -> bool:
	return col.x >= _origin.x and col.x < _origin.x+32 and col.y >= _origin.y and col.y < _origin.y+32

## How far each corner of the water around a seed column is from that column, out to
## `reach` blocks and only through water that joins it.
func _spread(seeds: Dictionary, reach: float) -> Dictionary:
	var found := {}
	var limit := ceili(reach)
	for start: Vector3i in seeds:
		var seen := {start:true}
		var queue: Array[Vector3i] = [start]
		var head := 0
		while head < queue.size():
			var key := queue[head]
			head += 1
			var apart: PackedFloat32Array = found[key] if found.has(key) else PackedFloat32Array([reach,reach,reach,reach])
			for i in 4:
				var dx := maxf(maxf(start.x-key.x-CORNERS[i].x,key.x+CORNERS[i].x-start.x-1),0.0)
				var dz := maxf(maxf(start.z-key.z-CORNERS[i].y,key.z+CORNERS[i].y-start.z-1),0.0)
				apart[i] = minf(apart[i],sqrt(dx*dx+dz*dz))
			found[key] = apart
			var near: Array[Vector3i] = _near[key]
			for i in 4:
				var other := near[i]
				if other == NONE or seen.has(other) or absi(other.x-start.x) > limit or absi(other.z-start.z) > limit: continue
				seen[other] = true
				queue.append(other)
	return found

## The water that meets at one corner of a column: its own, and that of the other three
## columns whose level joins it directly or through another. They share one height
## there (the mean of their levels), so their surfaces meet with no step or crack.
func _corner(key: Vector3i, index: int) -> int:
	var id := Vector4i(key.x,key.y,key.z,index)
	if _corner_of.has(id): return _corner_of[id]
	var point := Vector2i(key.x,key.z)+CORNERS[index]
	var members: Array[Vector3i] = [key]
	var others: Array[Vector3i] = []
	var beyond := 0
	for offset: Vector2i in MEETING:
		var col := point+offset
		if col.x == key.x and col.y == key.z: continue
		if _outside(col):
			beyond += 1
			continue
		for other: Vector3i in _columns.get(col,EMPTY): others.append(other)
	var grew := not others.is_empty()
	while grew:
		grew = false
		for n in range(others.size()-1,-1,-1):
			var level: float = _level[others[n]]
			for member: Vector3i in members:
				if absf(level-float(_level[member])) >= JOIN_STEP: continue
				members.append(others[n])
				others.remove_at(n)
				grew = true
				break
	var sum := 0.0
	var bank := BANK_REACH
	for member: Vector3i in members:
		sum += float(_level[member])
		bank = minf(bank,float(_bank.get(member,BANK_REACH)))
	var slot := _corner_heights.size()
	_corner_heights.append(sum/members.size())
	# Fewer than four columns of this water: the corner stands on a bank. Columns beyond the world's
	# edge count as water, so the edge of the world is not a shore.
	_corner_banks.append(minf(bank+0.5,BANK_REACH) if members.size()+beyond >= 4 else 0.0)
	if _stepped:
		_corner_members.append(members)
		for _level in 4: _corner_under.append(-1.0)
	for n in 4: _corner_slots.append(float(_slots[members[n]]) if n < members.size() else 0.0)
	for member: Vector3i in members:
		_corner_of[Vector4i(member.x,member.y,member.z,CORNER_AT[(point.x-member.x)*2+point.y-member.z])] = slot
	return slot

func _draw(key: Vector3i) -> void:
	var depth: float = _water.volume(key)
	var top: float = _level[key]
	var near: Array[Vector3i] = _near[key]
	var mask := 0
	for i in 8:
		if near[i] == NONE: mask |= 1 << i
	var bed: Color = snapshot.beds.get(key,Color.WHITE)
	var colour := Color(bed.r,bed.g,bed.b,mask/255.0)
	var corners: Array[int] = [_corner(key,0),_corner(key,1),_corner(key,2),_corner(key,3)]
	var points: Array[Vector3] = []
	var banks := PackedFloat32Array()
	# Water with no measure of its own is past the reach of any shallows, as most of a lake is.
	var tone: int = _tone[key] if _stepped else 0
	var shelved := tone > 0 and ((_under[tone] as Dictionary).has(key) or (tone == ABYSS and (_under[ABYSS-1] as Dictionary).has(key)))
	for i in 4:
		points.append(Vector3(key.x+CORNERS[i].x,_corner_heights[corners[i]],key.z+CORNERS[i].y))
		var shallows := roundi(clampf(_shallows_at(tone,corners[i])/BANK_REACH,0.0,1.0)*255.0) if shelved else 255
		banks.append(roundi(clampf(_corner_banks[corners[i]]/BANK_REACH,0.0,1.0)*255.0)+shallows*256.0)
	var feet := _shares(_foot,key,FOOT_REACH)
	var lips := _shares(_lip,key,LIP_REACH)
	var base := _verts.size()
	for i in 4:
		_verts.append(points[i])
		_norms.append(Vector3.UP)
		_colors.append(colour)
		_uvs.append(Vector2(CORNERS[i]))
		_surface_data.append(Vector2(SURFACE,depth))
		for n in 4: _corner_data.append(_corner_slots[corners[i]*4+n])
		_bank_data.append_array(banks)
		_foot_data.append_array(feet)
		_lip_data.append_array(lips)
	_indices.append_array(PackedInt32Array([base,base+2,base+1,base,base+3,base+2]))
	for i in 4:
		var col := Vector2i(key.x,key.z)+RING[i]
		if _outside(col):
			_cut_face(key,i,points)
			continue
		_side(key,col,top)
		# Solid ground stands against this side: nothing of the water shows there.
		if not _side_found: continue
		var normal := Vector3(RING[i].x,0,RING[i].y)
		var first := points[SIDE_CORNERS[i].x]
		var second := points[SIDE_CORNERS[i].y]
		var receiver := _side_receiver
		var joined := _level.has(receiver)
		var low_first := minf(first.y,_height(receiver,first) if joined else _side_lower)
		var low_second := minf(second.y,_height(receiver,second) if joined else _side_lower)
		# Water the cut runs through shows no lip: what falls from it is cut level with it.
		var real_top: float = _water.level(key)
		var capped := real_top > top+0.0001
		if _side_falling:
			var out := _body(first,second,capped,low_first,low_second,_landing(receiver,_side_lower),normal,colour,FALL,real_top)
			_add_site(key,first.lerp(second,0.5),normal,_side_lower,top-_side_lower,out)
			continue
		if _margin > 0.0 and not _inside(col) and _water.volume(receiver) > 0.0:
			_skirts.append([Vector3(first.x,low_first,first.z),Vector3(second.x,low_second,second.z),normal,colour,depth,key.y])
		var high := maxf(first.y-low_first,second.y-low_second)
		# The same water on both sides: the two surfaces meet at their shared corners.
		if high <= 0.00001: continue
		# A tiny step is part of the surface, not a wall: below the water's own floor the
		# ground's face stands behind it. A real one is white water, with a body as a fall has.
		if high < _small_step:
			_face(first,second,low_first,low_second,normal,Vector3.UP,colour,EDGE,depth,maxf(first.y,second.y),minf(low_first,low_second) < key.y-0.0001)
		else:
			_body(first,second,capped,low_first,low_second,_landing(receiver,minf(low_first,low_second)),normal,colour,STEP,real_top)

## Water that reaches the world's edge is cut there, as a lake in a glass: a wall from its surface
## down to its floor. Without it the sheet ends over the ground's grey face and the lake has no
## depth where the world ends. The wall leans out a hair, so it stands clear of the ground's own face.
func _cut_face(key: Vector3i, side: int, points: Array[Vector3]) -> void:
	var first := points[SIDE_CORNERS[side].x]
	var second := points[SIDE_CORNERS[side].y]
	var floor_y := float(key.y)
	var top := maxf(first.y,second.y)
	if top-floor_y < CUT_MIN: return
	var normal := Vector3(RING[side].x,0,RING[side].y)
	_face(first,second,floor_y,floor_y,normal,normal,Color.WHITE,CUT,top-floor_y,top,true)

## The height of `key`'s surface at the corner point a neighbour shares with it.
func _height(key: Vector3i, point: Vector3) -> float:
	return _corner_heights[_corner(key,CORNER_AT[(roundi(point.x)-key.x)*2+roundi(point.z)-key.z])]

func _shares(table: Dictionary, key: Vector3i, reach: float) -> PackedByteArray:
	if not table.has(key): return PackedByteArray(FAR)
	var apart: PackedFloat32Array = table[key]
	var shares := PackedByteArray()
	for i in 4: shares.append(roundi(clampf(apart[i]/reach,0.0,1.0)*255.0))
	return shares

## A fall whose top the cut hides: its body from the cut down to where it lands.
func _draw_cut_fall(fall: Dictionary) -> void:
	var key: Vector3i = fall.key
	var side: int = fall.side
	var normal := Vector3(RING[side].x,0,RING[side].y)
	var first := Vector3(key.x+CORNERS[SIDE_CORNERS[side].x].x,_cut,key.z+CORNERS[SIDE_CORNERS[side].x].y)
	var second := Vector3(key.x+CORNERS[SIDE_CORNERS[side].y].x,_cut,key.z+CORNERS[SIDE_CORNERS[side].y].y)
	var lower: float = fall.lower
	var receiver: Vector3i = fall.receiver
	var joined := _level.has(receiver)
	var out := _body(first,second,true,minf(lower,_height(receiver,first)) if joined else lower,
		minf(lower,_height(receiver,second)) if joined else lower,_landing(receiver,lower),normal,Color.WHITE,FALL,fall.top)
	_add_site(key,first.lerp(second,0.5),normal,lower,_cut-lower,out)

## Where a fall's mist lifts off and its voice is: a quarter of a block before its body, which
## stands `out` from the cliff. A fall that leaves a wash is listed under the water that feeds
## the wash: a wash has no current of its own for the mist and the voice to follow.
func _add_site(key: Vector3i, edge: Vector3, normal: Vector3, lower: float, height: float, out: float) -> void:
	_fall_sites.append({"point":Vector3(edge.x,lower,edge.z)+normal*(out+0.25),"key":_washes.get(key,key),"normal":normal,
		"side":Vector3(-normal.z,0,normal.x),"height":height})

## Where a body of falling water ends: a little under where it lands, and under every corner
## of the pool it lands in, whose surface slopes.
func _landing(receiver: Vector3i, lower: float) -> float:
	var bottom := lower
	if _level.has(receiver):
		for n in 4: bottom = minf(bottom,_corner_heights[_corner(receiver,n)])
	return bottom-FOOT_DIP

## A body of falling water: a fall's, or the white water of a step (`kind`). A sheet on the
## cliff's face is a line to a camera that looks down on it or along it, so the water stands
## out from the lip `first`..`second` as a block: a crest out to the brink it drops from,
## sinking a little on the way, the face under the brink and an end at each side, all down to
## `bottom`. It stands out a share of its drop, `fall_body` at most. That is worked out at
## each end of the lip, from where the water lands there (`low_first`, `low_second`), so
## bodies side by side meet, and one whose drop runs out at a corner runs out with it.
## A `capped` body is one the cut runs through: its crest is the cut itself, level, and its
## brink is hidden above, under `real_top`, where the water stands. Returns how far the body
## stands out.
func _body(first: Vector3, second: Vector3, capped: bool, low_first: float, low_second: float, bottom: float,
		normal: Vector3, colour: Color, kind: int, real_top: float) -> float:
	var thick_first := clampf(((real_top if capped else first.y)-low_first)*_body_share,0.0,_fall_body)
	var thick_second := clampf(((real_top if capped else second.y)-low_second)*_body_share,0.0,_fall_body)
	var sink := 0.0 if capped else CREST_SLOPE
	var far_first := first+normal*thick_first+Vector3.DOWN*(thick_first*sink)
	var far_second := second+normal*thick_second+Vector3.DOWN*(thick_second*sink)
	# The brink at each end: the crest's far edge, or where that edge is above a cut.
	var brink_first := real_top-thick_first*CREST_SLOPE if capped else far_first.y
	var brink_second := real_top-thick_second*CREST_SLOPE if capped else far_second.y
	var high := maxf(maxf(brink_first-low_first,brink_second-low_second),0.00001)
	# The crest lies flat, so it says itself where along the lip each corner is and how far
	# back from the brink: the white that runs down the face runs on over the crest.
	var place_first := first.z if absf(normal.x) > 0.5 else first.x
	var place_second := second.z if absf(normal.x) > 0.5 else second.x
	var down_first := brink_first-far_first.y
	var down_second := brink_second-far_second.y
	var back_first := 0.0 if capped else thick_first
	var back_second := 0.0 if capped else thick_second
	_quad(PackedVector3Array([first,second,far_second,far_first]),PackedVector2Array([
		Vector2((down_first-back_first)/high,place_first),Vector2((down_second-back_second)/high,place_second),
		Vector2(down_second/high,place_second),Vector2(down_first/high,place_first)]),Vector3.UP,colour,kind,high)
	var along := Vector3(second.x-first.x,0,second.z-first.z)
	_upright(far_first,far_second,brink_first,brink_second,bottom,normal,colour,kind,high)
	if thick_first > 0.001: _upright(first,far_first,brink_first,brink_first,bottom,-along,colour,kind,high)
	if thick_second > 0.001: _upright(far_second,second,brink_second,brink_second,bottom,along,colour,kind,high)
	return (thick_first+thick_second)*0.5

## An upright part of a body, from the edge `a`..`b` down to `bottom`, looking out along
## `normal`. UV x counts down from the brink at each end, in shares of `high`.
func _upright(a: Vector3, b: Vector3, brink_a: float, brink_b: float, bottom: float, normal: Vector3, colour: Color, kind: int, high: float) -> void:
	_quad(PackedVector3Array([a,b,Vector3(b.x,bottom,b.z),Vector3(a.x,bottom,a.z)]),PackedVector2Array([
		Vector2((brink_a-a.y)/high,0),Vector2((brink_b-b.y)/high,1),Vector2((brink_b-bottom)/high,1),Vector2((brink_a-bottom)/high,0)]),
		normal,colour,kind,high)

## An upright quad from the edge `first`..`second` down to `low_first` and `low_second`: a
## step too small for a body, a skirt, or the water's section at the world's edge. With
## `lean` its foot stands a hair off the edge, so it never flickers against the ground
## behind it. UV x counts down from `real_top`, the top of the edge.
func _face(first: Vector3, second: Vector3, low_first: float, low_second: float, normal: Vector3, shading: Vector3,
		colour: Color, kind: int, value: float, real_top: float, lean: bool) -> void:
	var out := normal*LEAN if lean else Vector3.ZERO
	var third := Vector3(second.x,low_second,second.z)+out
	var fourth := Vector3(first.x,low_first,first.z)+out
	var high := maxf(real_top-minf(low_first,low_second),0.00001)
	_quad(PackedVector3Array([first,second,third,fourth]),PackedVector2Array([Vector2((real_top-first.y)/high,0),Vector2((real_top-second.y)/high,1),
		Vector2((real_top-third.y)/high,1),Vector2((real_top-fourth.y)/high,0)]),shading,colour,kind,value)

## One quad that carries no measures of its own corners: a wall, or a part of a body.
func _quad(points: PackedVector3Array, uvs: PackedVector2Array, shading: Vector3, colour: Color, kind: int, value: float) -> void:
	var base := _verts.size()
	_verts.append_array(points)
	_uvs.append_array(uvs)
	for _i in 4:
		_norms.append(shading)
		_colors.append(colour)
		_surface_data.append(Vector2(kind,value))
		_corner_data.append_array(PackedFloat32Array([0.0,0.0,0.0,0.0]))
		_bank_data.append_array(PackedFloat32Array(FAR_BANKS))
		_foot_data.append_array(PackedByteArray(FAR))
		_lip_data.append_array(PackedByteArray(FAR))
	_indices.append_array(PackedInt32Array([base,base+2,base+1,base,base+3,base+2]))
