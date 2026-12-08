class_name BgmDropdown
extends VBoxContainer
## Dropdown for picking a music track.  Shows the current pick on a button;
## clicking it slides the list of choices open downwards (and pushes whatever
## is below it down with it).  Click the button again, pick a row, or click
## anywhere else to close it.
##
##   var dd := BgmDropdown.new()
##   dd.setup([["default", "Default BGM"], ["shattered_dream", "Shattered Dream"]], "default")
##   dd.chosen.connect(func(key: String) -> void: ...)

signal chosen(key: String)

const BTN_H := 44.0
const ROW_H := 40.0
const GAP := 4.0
const SLIDE := 0.18   # seconds

var _items: Array = []        # [[key, name], ...]
var _selected := ""
var _open := false
var _btn: Button
var _arrow: Control
var _clip: Control            # its height is what slides
var _list: VBoxContainer
var _tween: Tween


func _init() -> void:
	add_theme_constant_override("separation", 4)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_SHRINK_BEGIN

	_btn = UiKit.btn("", Vector2(0, BTN_H), false, 19)
	_btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	for st in ["normal", "hover", "pressed"]:
		(_btn.get_theme_stylebox(st) as StyleBoxFlat).content_margin_left = 14
	_btn.pressed.connect(func() -> void: _set_open(not _open))
	add_child(_btn)

	_arrow = Control.new()   # drawn by hand: the default font has no arrow glyph
	_arrow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_arrow.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_arrow.draw.connect(_draw_arrow)
	_btn.add_child(_arrow)

	_clip = Control.new()
	_clip.clip_contents = true
	_clip.custom_minimum_size = Vector2(0, 0)
	_clip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_clip)

	_list = VBoxContainer.new()
	_list.add_theme_constant_override("separation", int(GAP))
	_list.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	_clip.add_child(_list)

	visibility_changed.connect(func() -> void:
		if not is_visible_in_tree():
			_snap_closed())


## items: [[key, display name], ...]; selected: the key shown on the button.
func setup(items: Array, selected: String) -> void:
	_items = items
	_selected = selected
	_rebuild()


func set_selected(key: String) -> void:
	if key == _selected:
		return
	_selected = key
	_rebuild()


func _input(event: InputEvent) -> void:
	# a click anywhere outside the dropdown closes it
	if _open and event is InputEventMouseButton and event.pressed:
		if not get_global_rect().has_point(event.position):
			_set_open(false)


func _rebuild() -> void:
	for c in _list.get_children():
		_list.remove_child(c)
		c.queue_free()
	_btn.text = ""
	for item in _items:
		var key: String = item[0]
		var label: String = item[1]
		if key == _selected:
			_btn.text = label
		var row := UiKit.btn(label, Vector2(0, ROW_H), key == _selected, 18)
		row.alignment = HORIZONTAL_ALIGNMENT_LEFT
		for st in ["normal", "hover", "pressed"]:
			(row.get_theme_stylebox(st) as StyleBoxFlat).content_margin_left = 14
		row.pressed.connect(_on_row.bind(key))
		_list.add_child(row)


func _on_row(key: String) -> void:
	var changed := key != _selected
	_selected = key
	_rebuild()
	_set_open(false)
	if changed:
		chosen.emit(key)


func _full_height() -> float:
	return float(_items.size()) * ROW_H + maxf(float(_items.size()) - 1.0, 0.0) * GAP


func _set_open(on: bool) -> void:
	if on == _open:
		return
	_open = on
	_arrow.queue_redraw()
	if _tween:
		_tween.kill()
	_tween = create_tween()
	_tween.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_tween.tween_property(_clip, "custom_minimum_size:y", _full_height() if on else 0.0, SLIDE)


func _snap_closed() -> void:
	_open = false
	if _tween:
		_tween.kill()
	_clip.custom_minimum_size = Vector2(0, 0)
	if _arrow:
		_arrow.queue_redraw()


func _draw_arrow() -> void:
	var cx := _arrow.size.x - 24.0
	var cy := _arrow.size.y * 0.5
	var pts := PackedVector2Array()
	if _open:   # points up
		pts = PackedVector2Array([Vector2(cx - 7, cy + 3), Vector2(cx + 7, cy + 3), Vector2(cx, cy - 4)])
	else:       # points down
		pts = PackedVector2Array([Vector2(cx - 7, cy - 3), Vector2(cx + 7, cy - 3), Vector2(cx, cy + 4)])
	_arrow.draw_colored_polygon(pts, Color(1.0, 0.85, 0.35))
