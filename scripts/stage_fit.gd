class_name StageFit
extends Node
## Full-screen on any screen shape.
##
## The battlefield is a fixed 1152x648 stage (terrain, tanks and shells all live in
## those coordinates, and both online players must see the same one).  Phones are
## ~20:9, so project.godot uses stretch aspect "expand": the viewport simply grows to
## fill the screen instead of showing black bars.  This node
##   * keeps the stage centred (canvas_transform shifts only the world; the HUD and
##     menus are CanvasLayers that anchor to the real screen edges), and
##   * paints the WHOLE screen with one full-bleed copy of the map art at full
##     brightness, so a phone shows the map edge to edge with no side strips
##     (main.gd's battle sprite stands down - this backdrop IS the background).

const STAGE := Vector2(1152.0, 648.0)

var _backdrop: TextureRect


func _ready() -> void:
	var layer := CanvasLayer.new()
	layer.layer = -10   # behind the world
	add_child(layer)
	_backdrop = TextureRect.new()
	_backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	_backdrop.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_backdrop.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_backdrop.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	_backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_backdrop.modulate = Color(1, 1, 1)   # the map art, undimmed: full-bleed background
	_backdrop.visible = true
	layer.add_child(_backdrop)
	get_viewport().size_changed.connect(_refit)
	_refit()


## The map art for the side strips (main.gd keeps it equal to the battle backdrop).
func set_texture(tex: Texture2D) -> void:
	if _backdrop:
		_backdrop.texture = tex


func _refit() -> void:
	var vp := get_viewport().get_visible_rect().size
	var off := Vector2(maxf((vp.x - STAGE.x) * 0.5, 0.0), maxf((vp.y - STAGE.y) * 0.5, 0.0))
	get_viewport().canvas_transform = Transform2D(0.0, off)
	# always on: this full-rect copy is the battlefield background on every
	# screen shape (there are no side strips to guard any more)
