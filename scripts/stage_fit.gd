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
var _cam_on := false       # result screen: the world is zoomed onto a tank
var _cam_zoom := 1.0
var _cam_focus := Vector2.ZERO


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
	_apply()


## Result screen: one camera move.  The world scales around `focus` while the
## full-bleed backdrop scales with it (from the screen centre, so a cover-fit
## texture never shows an edge) — main.gd animates the two values each frame.
func set_camera(zoom: float, focus: Vector2) -> void:
	_cam_on = true
	_cam_zoom = zoom
	_cam_focus = focus
	_apply()


## Back to the flat stage view (when the result screen is left).
func clear_camera() -> void:
	if not _cam_on:
		return
	_cam_on = false
	_apply()


func camera_on() -> bool:
	return _cam_on


func _apply() -> void:
	var vp := get_viewport().get_visible_rect().size
	var off := Vector2(maxf((vp.x - STAGE.x) * 0.5, 0.0), maxf((vp.y - STAGE.y) * 0.5, 0.0))
	_backdrop.pivot_offset = vp * 0.5   # full-rect: its size IS the viewport
	if _cam_on:
		var z := _cam_zoom
		# screen = (world - focus) * z + viewport centre
		get_viewport().canvas_transform = Transform2D(
			Vector2(z, 0.0), Vector2(0.0, z), vp * 0.5 - _cam_focus * z)
		_backdrop.scale = Vector2(z, z)
		_backdrop.position = Vector2.ZERO
	else:
		get_viewport().canvas_transform = Transform2D(0.0, off)
		_backdrop.scale = Vector2.ONE
		_backdrop.position = Vector2.ZERO
