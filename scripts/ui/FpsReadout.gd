extends Label

## The frame rate while DEV tools are on (doc 23, "The frame rate"): the engine's count of the frames
## drawn in the last second, as "60 fps", in the bottom right corner, in the strip the dock leaves
## under itself. Nothing else stands there at any screen size and no window opens there. DockUI adds
## it to the toast layer (24) with the switch on, so it shows over a window dragged there. The mouse
## passes through it.

# Text sizes come from the type scale (doc 23, "Type").
const MEDIUM := UITheme.TYPE_MEDIUM
const SIDE := 16.0   # from the screen's right edge, as the Sky Dial
const OUTLINE := 4   # it stands over the world

var _shown := -1


## `strip` is the height the dock leaves under itself.
func _init(strip: float) -> void:
	name = "FpsReadout"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	# The right edge and the strip are fixed; the words grow to the left.
	set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	grow_horizontal = Control.GROW_DIRECTION_BEGIN
	grow_vertical = Control.GROW_DIRECTION_BEGIN
	offset_left = -SIDE
	offset_right = -SIDE
	offset_top = -strip
	offset_bottom = 0.0
	horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	UITheme.format_label(self, false, MEDIUM.body, UITheme.DEV_ORANGE, OUTLINE)
	# The number changes while you watch: figures of one width keep it still.
	add_theme_font_override("font", UITheme.font("figures"))
	show_rate(0)


func _process(_delta: float) -> void:
	show_rate(roundi(Engine.get_frames_per_second()))


## Shows `rate` frames a second.
func show_rate(rate: int) -> void:
	if rate == _shown: return
	_shown = rate
	text = "%d fps" % rate
