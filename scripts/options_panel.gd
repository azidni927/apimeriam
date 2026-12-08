class_name OptionsPanel
extends PanelContainer
## The three volume sliders (VOLUME = master, SFX, BGM).  Used by the main
## menu's OPTIONS screen and by the in-battle menu; both edit the same global
## AudioSettings, so they always agree.
##
## Below the sliders sits one BGM dropdown: OptionsPanel.new("menu") picks the
## menu music (main menu + campaign), OptionsPanel.new("match") the battle music.

const ROWS := [["master", "VOLUME"], ["sfx", "SFX"], ["bgm", "BGM"]]

var _kind := "menu"          # "menu" | "match": which music the dropdown picks
var _sliders: Dictionary = {}
var _values: Dictionary = {}
var _dropdown: BgmDropdown


func _init(kind: String = "menu") -> void:
	_kind = kind
	add_theme_stylebox_override("panel",
		UiKit.panel(Color(0.04, 0.06, 0.13, 0.90), 8, Color(0.30, 0.36, 0.50), 1))


func _ready() -> void:
	var margin := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 28)
	add_child(margin)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 18)
	margin.add_child(box)

	var track := UiKit.panel(Color(0.13, 0.17, 0.30), 4, Color(0.30, 0.36, 0.52), 1)
	track.content_margin_top = 5
	track.content_margin_bottom = 5
	var fill := UiKit.panel(Color(0.87, 0.66, 0.22), 4)
	fill.content_margin_top = 5
	fill.content_margin_bottom = 5
	var knob := UiKit.knob(12, Color(0.87, 0.66, 0.22))

	for row in ROWS:
		var key: String = row[0]
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 16)
		box.add_child(h)

		var name_l := UiKit.label(String(row[1]), 22)
		name_l.custom_minimum_size = Vector2(140, 0)
		name_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		h.add_child(name_l)

		var s := HSlider.new()
		s.min_value = 0
		s.max_value = 100
		s.step = 1
		s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		s.custom_minimum_size = Vector2(220, 30)
		s.focus_mode = Control.FOCUS_CLICK
		s.add_theme_stylebox_override("slider", track)
		s.add_theme_stylebox_override("grabber_area", fill)
		s.add_theme_stylebox_override("grabber_area_highlight", fill)
		s.add_theme_icon_override("grabber", knob)
		s.add_theme_icon_override("grabber_highlight", knob)
		h.add_child(s)
		_sliders[key] = s

		var v := UiKit.label("100", 22)
		v.custom_minimum_size = Vector2(56, 0)
		v.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		h.add_child(v)
		_values[key] = v

		s.value_changed.connect(_on_changed.bind(key))
		s.drag_ended.connect(_on_drag_ended.bind(key))

	# music pick (last row, so the list slides open into free space)
	var aud := get_node_or_null("/root/AudioSettings")
	if aud:
		var dh := HBoxContainer.new()
		dh.add_theme_constant_override("separation", 16)
		box.add_child(dh)
		var dl := UiKit.label("MENU BGM" if _kind == "menu" else "MATCH BGM", 22)
		dl.custom_minimum_size = Vector2(140, BgmDropdown.BTN_H)
		dl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		dl.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		dl.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		dh.add_child(dl)
		_dropdown = BgmDropdown.new()
		_dropdown.setup(aud.choices(_kind), aud.selected_track(_kind))
		_dropdown.chosen.connect(func(key: String) -> void: aud.select_track(_kind, key))
		dh.add_child(_dropdown)

	visibility_changed.connect(func() -> void:
		if is_visible_in_tree():
			refresh())
	refresh()


## Pull the sliders from AudioSettings (without echoing the change back).
func refresh() -> void:
	var aud := get_node_or_null("/root/AudioSettings")
	for key in _sliders:
		var lvl: int = 100
		if aud:
			lvl = int(aud.get_level(key))
		(_sliders[key] as HSlider).set_value_no_signal(lvl)
		(_values[key] as Label).text = str(lvl)
	if _dropdown and aud:
		_dropdown.set_selected(aud.selected_track(_kind))


func _on_changed(value: float, key: String) -> void:
	(_values[key] as Label).text = str(int(value))
	var aud := get_node_or_null("/root/AudioSettings")
	if aud:
		aud.set_level(key, int(value))


func _on_drag_ended(_value_changed: bool, key: String) -> void:
	# let go of VOLUME / SFX: play a sample so the level can be judged by ear
	if key == "bgm":
		return
	var sfx := get_node_or_null("/root/Sfx")
	if sfx:
		sfx.play("hit")
