extends CanvasLayer

## The marks over dwarves' heads (doc 23): a need badge for a serious concern (DwarfConcern) and a
## speech bubble while a dwarf has something to say (DwarfAgent.speech; doc 41, "Company").
## Projected 2D pictures, below windows and hidden by the normal loading gate. They never
## intercept clicks, alter needs, or create simulation agents.
## Both marks stand on one point over the head and share its sight test behind terrain and the
## slice and its fade at far zoom (_place). A bubble stands above the badge when a dwarf has both.
const Concern = preload("res://scripts/components/DwarfConcern.gd")
const Picking = preload("res://scripts/components/ObjectPicking.gd")
@export var dwarf_director_path: NodePath
## What a dwarf is saying, asked every frame: the dwarf's own speech() unless a test or a capture
## puts its own here. It takes the dwarf and returns what speech() returns.
var speech_source := Callable()
var _director: Node
var _config: Dictionary
var _bubble: Dictionary
var _entries: Dictionary = {}
var _roster: Array = []   # the dwarves as of the last refresh; one may have been freed since
var _remaining := 0.0
var _pictures: Dictionary = {}   # a bubble picture's path -> its texture; the dots for one that is missing


func _ready() -> void:
	layer = 19
	_director = get_node_or_null(dwarf_director_path)
	_config = UIRegistry.get_dwarf_indicators()
	_bubble = _config.bubble
	process_priority = 10 # Project after the camera/actors have moved.


func _process(delta: float) -> void:
	if not visible:
		_remaining = 0.0
		return
	_remaining -= delta
	var check_visibility := _remaining <= 0.0
	if check_visibility:
		_remaining = float(_config.refresh_seconds)
		refresh()
	listen()
	var camera := get_viewport().get_camera_3d()
	for entry: Dictionary in _entries.values():
		_update_marks(entry,camera,delta,check_visibility)


## Reads every dwarf's concern again, and forgets the dwarves that have left.
func refresh() -> void:
	var present := {}
	_roster = _director.get_roster() if is_instance_valid(_director) else []
	for agent: DwarfAgent in _roster:
		var id := agent.get_instance_id()
		present[id] = true
		var issue := Concern.describe(agent)
		if not _entries.has(id):
			if issue.is_empty(): continue
			_entries[id] = _entry(agent)
		var entry: Dictionary = _entries[id]
		var key := String(issue.kind)+String(issue.title) if not issue.is_empty() else ""
		if key != entry.key:
			entry.key = key
			entry.pulse = 0.0
			if not issue.is_empty(): entry.picture.texture = UIRegistry.get_need_icon(issue.kind)
		entry.issue = issue
	for id: int in _entries.keys():
		if present.has(id): continue
		_entries[id].icon.queue_free()
		_entries[id].bubble.queue_free()
		_entries.erase(id)


## Asks every dwarf what it is saying. Each new thing said pops its bubble with the new picture
## and tone; a dwarf that falls silent lets its bubble fade with the last picture still in it.
func listen() -> void:
	for member: Variant in _roster:
		if not is_instance_valid(member): continue
		var agent: DwarfAgent = member
		var said: Dictionary = speech_source.call(agent) if speech_source.is_valid() else agent.speech()
		var id := agent.get_instance_id()
		if not _entries.has(id):
			if said.is_empty(): continue
			_entries[id] = _entry(agent)
		var entry: Dictionary = _entries[id]
		var turn := int(said.get("turn",0))
		if said.is_empty() or (entry.speaking and turn == int(entry.turn)):
			entry.speaking = not said.is_empty()
			continue
		entry.speaking = true
		entry.turn = turn
		entry.pop = 0.0
		entry.tone = String(said.get("tone","plain"))
		entry.cell = 0   # dressed again in the new tone when it is next drawn
		entry.said_picture.texture = _picture(String(said.get("picture","")))


## A dwarf's marks, made the first time it has a concern or something to say. The badge is the
## concern's Hearthblock icon on a family tile, as the world order markers; the bubble is a body
## with the picture in it and a tail under it.
func _entry(agent: DwarfAgent) -> Dictionary:
	var icon := PanelContainer.new()
	icon.name = "Need_%d" % agent.dwarf_id
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	icon.add_theme_stylebox_override("panel", UITheme.icon_tile_style(UIRegistry.get_icon_family_color(String(_config.family))))
	var picture := _picture_rect()
	icon.add_child(picture)
	icon.hide()
	add_child(icon)
	var bubble := Control.new()
	bubble.name = "Speech_%d" % agent.dwarf_id
	bubble.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var body := Panel.new()   # laid out by hand each frame, so nothing waits on a container's sort
	body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bubble.add_child(body)
	var said_picture := _picture_rect()
	body.add_child(said_picture)
	var tail := TextureRect.new()
	tail.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bubble.add_child(tail)
	bubble.hide()
	add_child(bubble)
	return {"agent":agent,"clear":false,"checked":false,
		"icon":icon,"picture":picture,"issue":{},"key":"","pulse":0.0,"alpha":0.0,
		"bubble":bubble,"body":body,"said_picture":said_picture,"tail":tail,
		"speaking":false,"turn":0,"tone":"plain","cell":0,"pop":0.0,"said":0.0}


func _picture_rect() -> TextureRect:
	var picture := TextureRect.new()
	picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
	picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	return picture


## A bubble's picture by its path, cut down to what is drawn in it: a good's picture leaves room
## round a small good, and in a bubble the good should fill the space whatever its size. No path,
## or a path with no picture behind it, gives the dots: a bubble never fails to show because of
## what is in it.
func _picture(path: String) -> Texture2D:
	if not _pictures.has(path):
		var texture: Texture2D = null
		if not path.is_empty():
			if ResourceLoader.exists(path): texture = load(path) as Texture2D
			if texture == null: push_warning("DwarfIndicators: no picture at '%s'; the bubble shows its dots." % path)
		_pictures[path] = _trimmed(texture) if texture != null else UITheme.bubble_dots()
	return _pictures[path]


## The part of a picture that has something drawn in it, with a pixel or two to spare.
func _trimmed(texture: Texture2D) -> Texture2D:
	var image := texture.get_image()
	if image == null or image.is_empty(): return texture
	if image.is_compressed(): image.decompress()
	var used := image.get_used_rect()
	if used.size.x <= 0 or used.size.y <= 0: return texture
	var part := AtlasTexture.new()
	part.atlas = texture
	part.region = Rect2(used.grow(int(_bubble.trim_margin_pixels)).intersection(Rect2i(Vector2i.ZERO,image.get_size())))
	part.filter_clip = true
	return part


func _update_marks(entry: Dictionary, camera: Camera3D, delta: float, check_visibility: bool) -> void:
	var icon: PanelContainer = entry.icon
	var bubble: Control = entry.bubble
	entry.alpha = move_toward(float(entry.alpha),0.0 if entry.issue.is_empty() else 1.0,delta/float(_config.fade_seconds))
	entry.said = move_toward(float(entry.said),1.0 if entry.speaking else 0.0,delta/float(_bubble.fade_seconds))
	entry.pulse += delta
	entry.pop += delta
	icon.hide()
	bubble.hide()
	if entry.alpha<=0.0 and entry.said<=0.0:
		entry.checked = false   # the next mark looks for itself whether the head can be seen
		return
	if camera == null or not is_instance_valid(entry.agent): return
	var place := _place(entry,camera,check_visibility)
	if place.is_empty(): return
	var screen := Rect2(Vector2.ZERO,get_viewport().get_visible_rect().size)
	var screen_scale: float = place.scale
	var gap := float(_config.gap_pixels)*screen_scale
	var foot: Vector2 = place.at-Vector2(0,gap)   # where the next mark stands
	if entry.alpha > 0.0:
		var pulse := 1.0+0.12*sin(PI*clampf(float(entry.pulse)/float(_config.pulse_seconds),0.0,1.0))
		var width := float(_config.icon_pixels)*screen_scale*pulse
		icon.size = Vector2.ONE*width
		icon.position = foot-Vector2(width*.5,width)
		if screen.encloses(icon.get_rect()):
			icon.modulate.a = float(entry.alpha)*float(place.zoom)
			icon.show()
		# The bubble stands clear of the badge, and slides as the badge comes and goes.
		foot.y -= (width+gap)*float(entry.alpha)
	if entry.said > 0.0: _show_bubble(entry,foot,screen_scale,float(place.zoom),screen)


## Where a dwarf's marks stand this frame: {} when none may show (the dwarf is hidden or sliced
## away, behind the camera, off the screen, too small at this zoom, or its head is behind
## terrain), else the point over its head on the screen (`at`), the screen's own scale and how
## far the zoom has faded the marks. The sight test is the costly part: it is made again only
## when the concerns are read again.
func _place(entry: Dictionary, camera: Camera3D, check_visibility: bool) -> Dictionary:
	var agent: DwarfAgent = entry.agent
	if not agent.is_visible_in_tree() or agent.is_queued_for_deletion(): return {}
	var bounds := Picking.visible_world_bounds(agent.get_head())
	if bounds.size == Vector3.ZERO: return {}
	var head := bounds.get_center()
	var anchor := Vector3(head.x,bounds.end.y,head.z)
	if camera.is_position_behind(anchor): return {}
	var at := camera.unproject_position(anchor)
	if not Rect2(Vector2.ZERO,get_viewport().get_visible_rect().size).has_point(at): return {}
	# By the screen's own height, so the marks grow with the UI scale too (doc 23).
	var screen_scale := clampf(float(get_window().size.y)/1080.0,0.8,2.0)
	var projected_height := camera.unproject_position(agent.global_position).distance_to(camera.unproject_position(agent.global_position+Vector3.UP*3.3))
	var minimum := float(_config.minimum_dwarf_pixels)*screen_scale
	if projected_height<=minimum: return {}
	if check_visibility or not entry.checked:
		entry.clear = _head_visible(camera,head,agent.get_slice_y())
		entry.checked = true
	if not entry.clear: return {}
	return {"at":at,"scale":screen_scale,"zoom":smoothstep(minimum,minimum*1.8,projected_height)}


## The bubble, standing on `foot`: its body round the picture, its tail under the middle, in cells
## that keep whole pixels (one size up on a tall screen). It swells for a moment at each new
## thing said, about the tail's point.
func _show_bubble(entry: Dictionary, foot: Vector2, screen_scale: float, zoom: float, screen: Rect2) -> void:
	var bubble: Control = entry.bubble
	var body: Panel = entry.body
	var picture: TextureRect = entry.said_picture
	var tail: TextureRect = entry.tail
	var cell := int(_bubble.cell_pixels)*maxi(1,roundi(screen_scale))
	if cell != int(entry.cell):
		entry.cell = cell
		body.add_theme_stylebox_override("panel", UITheme.bubble_style(String(entry.tone),cell))
		tail.texture = UITheme.bubble_tail(String(entry.tone),cell)
		tail.size = tail.texture.get_size()
	var style := body.get_theme_stylebox("panel")
	var side := roundf(float(_bubble.picture_pixels)*screen_scale)
	picture.position = Vector2(style.content_margin_left,style.content_margin_top)
	picture.size = Vector2.ONE*side
	body.size = picture.position+picture.size+Vector2(style.content_margin_right,style.content_margin_bottom)
	# The tail's top row lies over the body's bottom edge, so the two are one shape.
	tail.position = Vector2(roundf((body.size.x-tail.size.x)*.5),body.size.y-cell)
	bubble.size = Vector2(body.size.x,tail.position.y+tail.size.y)
	bubble.pivot_offset = Vector2(bubble.size.x*.5,bubble.size.y)
	bubble.scale = Vector2.ONE*(1.0+float(_bubble.pop_scale)*sin(PI*clampf(float(entry.pop)/float(_bubble.pop_seconds),0.0,1.0)))
	bubble.position = (foot-Vector2(bubble.size.x*.5,bubble.size.y)).round()
	if not screen.encloses(Rect2(bubble.position,bubble.size)): return
	bubble.modulate.a = float(entry.said)*zoom
	bubble.show()


func _head_visible(camera: Camera3D, head: Vector3, slice_y: int) -> bool:
	var screen := camera.unproject_position(head)
	var start := camera.project_ray_origin(screen)
	var direction := camera.project_ray_normal(screen).normalized()
	var distance := start.distance_to(head)
	var visible_face := Callable()
	var underground := get_tree().get_first_node_in_group("underground_view")
	if underground != null and underground.is_inspecting(): visible_face = underground.is_terrain_face_visible
	return Picking.terrain_hit(start,direction,slice_y,maxf(0.0,distance-.1),Callable(),visible_face).is_empty()
