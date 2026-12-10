class_name Hud
extends CanvasLayer

signal fire_down
signal fire_up
signal move_down(dir: int)
signal move_up(dir: int)
signal aim_down(dir: int)
signal aim_up(dir: int)
signal brace_pressed
signal restart_pressed
signal stay_pressed          # online result screen: STAY IN ROOM

## Height of the bottom control panel (virtual px). Terrain never drops below ~y=530.
const BAR_H := 116
## Touch screens: a taller bar with thumb-sized buttons (terrain rarely goes below y=510).
const BAR_H_TOUCH := 140
## The result screen plays its camera zoom + tank moods for a beat first;
## the dim panel and the splash art fade in after this delay.
const RESULT_INTRO_DELAY := 0.7
## The splash art is fitted inside this box, top-centred above the buttons.
const BANNER_BOX := Vector2(660.0, 296.0)

var root: Control
var touch := false     # touch screen: bigger buttons
var battle_ui: Control
var result_overlay: Control

var name_label: Label
var hp_label: Label
var dot: ColorRect
var wind_label: Label
var angle_dial: Dial
var power_bar: Bar
var fuel_bar: Bar
var time_bar: Bar
var brace_btn: Button
var fire_btn: FireBtn
var again_btn: Button
var stay_btn: Button
var order_box: VBoxContainer
var order_panel: Panel
var order_rows: Dictionary = {}
var message_label: Label
var viewer_badge: ViewerBadge   # eye + spectator count (online matches)
var result_label: Label
var banner: TextureRect         # VICTORY / DEFEAT splash art (replaces the headline)
var _intro_tween: Tween         # dim panel fade-in
var _banner_tween: Tween        # splash slam-in
var _bob_tween: Tween           # endless gentle pulse after the slam

var msg_tween: Tween


class Bar:
	extends Control
	var caption := "Power"
	var fill_color := Color(1, 0.8, 0.25)
	var value := 0.0
	var text := "0"

	func _init(p_caption: String, p_col: Color) -> void:
		caption = p_caption
		fill_color = p_col
		custom_minimum_size = Vector2(0, 20)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func set_val(v: float, txt: String) -> void:
		value = v
		text = txt
		queue_redraw()

	func _draw() -> void:
		var f := ThemeDB.fallback_font
		var base_y := size.y * 0.5 + 5.5
		draw_string(f, Vector2(0, base_y), caption, HORIZONTAL_ALIGNMENT_LEFT, 58, 15, Color(0.72, 0.78, 0.90))
		var tx := 60.0
		var tw := maxf(size.x - tx - 52.0, 40.0)
		var bh := size.y - 4.0
		var track := Rect2(tx, 2, tw, bh)
		draw_rect(track, Color(0.06, 0.08, 0.16), true)
		var w := (tw - 2.0) * clampf(value, 0.0, 1.0)
		if w > 0.0:
			draw_rect(Rect2(tx + 1, 3, w, bh - 2.0), fill_color, true)
		for i in range(1, 10):
			var x := tx + tw * float(i) / 10.0
			draw_line(Vector2(x, 3), Vector2(x, 1.0 + bh), Color(0, 0, 0, 0.25), 1.0)
		draw_rect(track, Color(0.30, 0.36, 0.52), false, 1.0)
		draw_string(f, Vector2(tx + tw + 6, base_y), text, HORIZONTAL_ALIGNMENT_RIGHT, 46, 16, Color.WHITE)


class Dial:
	extends Control
	var value := 45.0

	func _init() -> void:
		custom_minimum_size = Vector2(96, 96)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func set_val(v: float) -> void:
		value = v
		queue_redraw()

	func _draw() -> void:
		var c := size * 0.5
		var r := minf(size.x, size.y) * 0.5 - 3.0
		draw_circle(c, r + 2.0, Color(0.30, 0.36, 0.52))
		draw_circle(c, r, Color(0.07, 0.10, 0.19))
		var ar := r - 6.0
		for i in range(0, 90, 15):
			var col := Color(0.3, 0.85, 0.4)
			if i >= 45:
				col = Color(0.95, 0.8, 0.3)
			if i >= 75:
				col = Color(0.95, 0.4, 0.3)
			var a1 := deg_to_rad(-float(i))
			var a0 := deg_to_rad(-float(i + 15))
			draw_arc(c, ar, a0, a1, 8, col, 5.0)
		var na := deg_to_rad(-value)
		var tip := c + Vector2(cos(na), sin(na)) * (ar - 8.0)
		draw_line(c, tip, Color(1.0, 0.85, 0.35), 3.0)
		draw_circle(c, 5.0, Color(0.85, 0.88, 0.95))
		var f := ThemeDB.fallback_font
		draw_string(f, Vector2(0, c.y + r * 0.66), "%d\u00b0" % int(value), HORIZONTAL_ALIGNMENT_CENTER, int(size.x), 18, Color.WHITE)


class ArrowBtn:
	extends Button
	var vec := Vector2.RIGHT

	func _init(p_vec: Vector2, p_size: Vector2 = Vector2(60, 54)) -> void:
		vec = p_vec.normalized()
		custom_minimum_size = p_size
		focus_mode = Control.FOCUS_NONE   # otherwise SPACE would "click" this button
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0.13, 0.17, 0.30)
		sb.set_corner_radius_all(10)
		sb.border_color = Color(0.30, 0.36, 0.52)
		sb.set_border_width_all(2)
		add_theme_stylebox_override("normal", sb)
		var h := sb.duplicate() as StyleBoxFlat
		h.bg_color = Color(0.19, 0.24, 0.40)
		add_theme_stylebox_override("hover", h)
		var p := sb.duplicate() as StyleBoxFlat
		p.bg_color = Color(0.30, 0.37, 0.60)
		p.border_color = Color(1.0, 0.85, 0.4)
		add_theme_stylebox_override("pressed", p)

	func _draw() -> void:
		var c := size * 0.5
		var v := vec
		var s := minf(size.x, size.y) * 0.26
		var tip := c + v * s
		var perp := Vector2(-v.y, v.x) * s * 0.95
		var back := c - v * s * 0.55
		draw_colored_polygon(PackedVector2Array([tip, back + perp, back - perp]), Color(0.88, 0.91, 0.98))


class FireBtn:
	extends Button

	func _init() -> void:
		custom_minimum_size = Vector2(96, 96)
		text = "FIRE"
		focus_mode = Control.FOCUS_NONE   # otherwise SPACE would "click" this button
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0.90, 0.30, 0.18)
		sb.set_corner_radius_all(100)
		sb.border_color = Color(1.0, 0.82, 0.45)
		sb.set_border_width_all(4)
		sb.shadow_color = Color(0.95, 0.35, 0.15, 0.40)
		sb.shadow_size = 8
		add_theme_stylebox_override("normal", sb)
		var h := sb.duplicate() as StyleBoxFlat
		h.bg_color = Color(0.96, 0.38, 0.22)
		add_theme_stylebox_override("hover", h)
		var p := sb.duplicate() as StyleBoxFlat
		p.bg_color = Color(0.70, 0.18, 0.10)
		p.shadow_size = 2
		add_theme_stylebox_override("pressed", p)
		add_theme_color_override("font_color", Color.WHITE)
		add_theme_color_override("font_hover_color", Color.WHITE)
		add_theme_color_override("font_pressed_color", Color(1.0, 0.92, 0.7))
		add_theme_font_size_override("font_size", 22)


func _ready() -> void:
	layer = 10
	touch = DisplayServer.is_touchscreen_available()
	root = Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)
	_build_battle_ui()
	_build_result()
	set_battle_visible(false)
	result_overlay.visible = false


func _mk_panel_style(bg: Color, radius: int = 8, border: Color = Color(0, 0, 0, 0), bw: int = 0) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.set_corner_radius_all(radius)
	if bw > 0:
		sb.border_color = border
		sb.set_border_width_all(bw)
	return sb


## Pin a control to the viewport with anchors (x=left, y=top, z=right, w=bottom)
## plus pixel offsets, so the HUD hugs the right edges on any window shape.
func _place(c: Control, anchors: Vector4, offsets: Vector4) -> void:
	c.anchor_left = anchors.x
	c.anchor_top = anchors.y
	c.anchor_right = anchors.z
	c.anchor_bottom = anchors.w
	c.offset_left = offsets.x
	c.offset_top = offsets.y
	c.offset_right = offsets.z
	c.offset_bottom = offsets.w


func _build_battle_ui() -> void:
	battle_ui = Control.new()
	battle_ui.set_anchors_preset(Control.PRESET_FULL_RECT)
	battle_ui.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(battle_ui)

	# wind box (top center)
	var wind_box := Panel.new()
	_place(wind_box, Vector4(0.5, 0, 0.5, 0), Vector4(-110, 8, 110, 50))
	wind_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	wind_box.add_theme_stylebox_override("panel", _mk_panel_style(Color(0.06, 0.09, 0.18, 0.93), 10, Color(0.25, 0.30, 0.45), 1))
	battle_ui.add_child(wind_box)
	wind_label = Label.new()
	wind_label.set_anchors_preset(Control.PRESET_FULL_RECT)
	wind_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	wind_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	wind_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	wind_label.add_theme_font_size_override("font_size", 19)
	wind_label.add_theme_color_override("font_color", Color(0.85, 0.9, 1.0))
	wind_box.add_child(wind_label)

	# spectator badge (top right, just left of the MENU button)
	viewer_badge = ViewerBadge.new()
	var vb_shift := 24.0 if DisplayServer.is_touchscreen_available() else 0.0   # the MENU button is wider on touch
	_place(viewer_badge, Vector4(1, 0, 1, 0), Vector4(-212 - vb_shift, 8, -120 - vb_shift, 50))
	viewer_badge.visible = false
	battle_ui.add_child(viewer_badge)

	# current turn box (top left)
	var turn_box := Panel.new()
	_place(turn_box, Vector4(0, 0, 0, 0), Vector4(12, 8, 280, 64))
	turn_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	turn_box.add_theme_stylebox_override("panel", _mk_panel_style(Color(0.06, 0.09, 0.18, 0.93), 10, Color(0.25, 0.30, 0.45), 1))
	battle_ui.add_child(turn_box)
	dot = ColorRect.new()
	dot.position = Vector2(14, 23)
	dot.size = Vector2(12, 12)
	turn_box.add_child(dot)
	name_label = Label.new()
	name_label.position = Vector2(36, 6)
	name_label.size = Vector2(224, 24)
	name_label.add_theme_font_size_override("font_size", 17)
	name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	turn_box.add_child(name_label)
	hp_label = Label.new()
	hp_label.position = Vector2(36, 30)
	hp_label.size = Vector2(224, 20)
	hp_label.add_theme_font_size_override("font_size", 15)
	hp_label.add_theme_color_override("font_color", Color(0.7, 0.95, 0.7))
	hp_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	turn_box.add_child(hp_label)

	# turn order panel (top right, below the corner)
	order_panel = Panel.new()
	_place(order_panel, Vector4(1, 0, 1, 0), Vector4(-224, 72, -12, 132))
	order_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	order_panel.add_theme_stylebox_override("panel", _mk_panel_style(Color(0.05, 0.08, 0.16, 0.88), 10))
	battle_ui.add_child(order_panel)
	order_box = VBoxContainer.new()
	order_box.position = Vector2(10, 10)
	order_box.add_theme_constant_override("separation", 6)
	order_panel.add_child(order_box)

	# ---- bottom control bar (same layout as the reference: left = brace/move,
	# dial, centre = bars + weapon, right = aim up/down + FIRE) ----
	var bar := PanelContainer.new()
	var bar_h := BAR_H_TOUCH if touch else BAR_H
	_place(bar, Vector4(0, 1, 1, 1), Vector4(0, -bar_h, 0, 0))
	bar.custom_minimum_size = Vector2(0, bar_h)
	var bar_sb := _mk_panel_style(Color(0.055, 0.08, 0.17, 0.96), 12, Color(0.22, 0.27, 0.42), 1)
	bar_sb.set_content_margin_all(10)
	bar.add_theme_stylebox_override("panel", bar_sb)
	battle_ui.add_child(bar)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	bar.add_child(row)

	# left: BRACE on top, move arrows below
	var left := VBoxContainer.new()
	left.add_theme_constant_override("separation", 6)
	left.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_child(left)

	brace_btn = Button.new()
	brace_btn.custom_minimum_size = Vector2(172, 46) if touch else Vector2(124, 36)
	brace_btn.focus_mode = Control.FOCUS_NONE
	brace_btn.text = "DEFENCE"
	brace_btn.add_theme_font_size_override("font_size", 20 if touch else 16)
	brace_btn.add_theme_stylebox_override("normal", _mk_panel_style(Color(0.13, 0.17, 0.30), 10, Color(0.30, 0.36, 0.52), 2))
	brace_btn.add_theme_stylebox_override("hover", _mk_panel_style(Color(0.19, 0.24, 0.40), 10, Color(0.30, 0.36, 0.52), 2))
	brace_btn.add_theme_stylebox_override("pressed", _mk_panel_style(Color(0.30, 0.37, 0.60), 10, Color(1.0, 0.85, 0.4), 2))
	brace_btn.button_down.connect(func() -> void: brace_pressed.emit())
	left.add_child(brace_btn)

	var mv_row := HBoxContainer.new()
	mv_row.add_theme_constant_override("separation", 4)
	left.add_child(mv_row)
	var mv_size := Vector2(84, 70) if touch else Vector2(60, 54)
	var mv_l := ArrowBtn.new(Vector2.LEFT, mv_size)
	mv_row.add_child(mv_l)
	var mv_r := ArrowBtn.new(Vector2.RIGHT, mv_size)
	mv_row.add_child(mv_r)
	mv_l.button_down.connect(func() -> void: move_down.emit(-1))
	mv_l.button_up.connect(func() -> void: move_up.emit(-1))
	mv_r.button_down.connect(func() -> void: move_down.emit(1))
	mv_r.button_up.connect(func() -> void: move_up.emit(1))

	# angle dial
	angle_dial = Dial.new()
	if touch:
		angle_dial.custom_minimum_size = Vector2(108, 108)
	angle_dial.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(angle_dial)

	# centre: Power / Fuel / Delay + weapon chip (stretches with the window)
	var mid := VBoxContainer.new()
	mid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mid.alignment = BoxContainer.ALIGNMENT_CENTER
	mid.add_theme_constant_override("separation", 3)
	row.add_child(mid)

	power_bar = Bar.new("Power", Color(1.0, 0.85, 0.25))
	mid.add_child(power_bar)
	fuel_bar = Bar.new("Fuel", Color(0.35, 0.85, 0.4))
	mid.add_child(fuel_bar)
	time_bar = Bar.new("Delay", Color(0.35, 0.6, 1.0))
	mid.add_child(time_bar)

	var wrow := HBoxContainer.new()
	wrow.custom_minimum_size = Vector2(0, 26)
	wrow.add_theme_constant_override("separation", 10)
	mid.add_child(wrow)

	var chip := PanelContainer.new()
	chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var chip_sb := _mk_panel_style(Color(0.86, 0.42, 0.16), 8, Color(1.0, 0.72, 0.42), 1)
	chip_sb.content_margin_left = 10
	chip_sb.content_margin_right = 8
	chip_sb.content_margin_top = 2
	chip_sb.content_margin_bottom = 2
	chip.add_theme_stylebox_override("panel", chip_sb)
	wrow.add_child(chip)
	var chip_row := HBoxContainer.new()
	chip_row.add_theme_constant_override("separation", 10)
	chip.add_child(chip_row)
	var w1 := Label.new()
	w1.text = "1  AP Shell"
	w1.add_theme_font_size_override("font_size", 14)
	chip_row.add_child(w1)
	var w2 := Label.new()
	w2.text = "Impact  D45"
	w2.add_theme_font_size_override("font_size", 12)
	w2.add_theme_color_override("font_color", Color(1.0, 0.92, 0.8))
	chip_row.add_child(w2)

	var hint := Label.new()
	if DisplayServer.is_touchscreen_available() \
			or OS.get_environment("IRONCLAD_TOUCH") == "1":
		hint.text = "drag to aim  ·  hold FIRE"
	else:
		hint.text = "hold SPACE"
	hint.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	hint.add_theme_font_size_override("font_size", 13)
	hint.add_theme_color_override("font_color", Color(0.55, 0.61, 0.76))
	wrow.add_child(hint)

	# right: aim up / down
	var aim_col := VBoxContainer.new()
	aim_col.add_theme_constant_override("separation", 4)
	aim_col.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_child(aim_col)
	var aim_size := Vector2(92, 56) if touch else Vector2(64, 46)
	var au := ArrowBtn.new(Vector2.UP, aim_size)
	aim_col.add_child(au)
	var ad := ArrowBtn.new(Vector2.DOWN, aim_size)
	aim_col.add_child(ad)
	au.button_down.connect(func() -> void: aim_down.emit(-1))
	au.button_up.connect(func() -> void: aim_up.emit(-1))
	ad.button_down.connect(func() -> void: aim_down.emit(1))
	ad.button_up.connect(func() -> void: aim_up.emit(1))

	# FIRE
	fire_btn = FireBtn.new()
	if touch:
		fire_btn.custom_minimum_size = Vector2(120, 120)
		fire_btn.add_theme_font_size_override("font_size", 26)
	fire_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	fire_btn.button_down.connect(func() -> void: fire_down.emit())
	fire_btn.button_up.connect(func() -> void: fire_up.emit())
	row.add_child(fire_btn)
	for hold_btn in [mv_l, mv_r, au, ad, fire_btn]:
		hold_btn.set_meta("no_click", true)   # held, not clicked: no click sound

	# message label (centre, upper third)
	message_label = Label.new()
	_place(message_label, Vector4(0, 0, 1, 0), Vector4(0, 130, 0, 194))
	message_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	message_label.add_theme_font_size_override("font_size", 40)
	message_label.add_theme_color_override("font_color", Color.WHITE)
	message_label.add_theme_color_override("font_outline_color", Color(0.05, 0.08, 0.15))
	message_label.add_theme_constant_override("outline_size", 8)
	message_label.visible = false
	message_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	battle_ui.add_child(message_label)


func _build_result() -> void:
	result_overlay = Control.new()
	result_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(result_overlay)

	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.68)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	result_overlay.add_child(dim)

	# VICTORY / DEFEAT splash art: sized + shown by set_result(); the text
	# headline below stays as the fallback if the texture is missing
	banner = TextureRect.new()
	banner.name = "ResultBanner"
	banner.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	banner.visible = false
	result_overlay.add_child(banner)

	result_label = Label.new()
	_place(result_label, Vector4(0, 0, 1, 0), Vector4(0, 200, 0, 290))
	result_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	result_label.add_theme_font_size_override("font_size", 58)
	result_label.add_theme_color_override("font_outline_color", Color(0.05, 0.03, 0.01))
	result_label.add_theme_constant_override("outline_size", 9)
	result_overlay.add_child(result_label)

	var again := Button.new()
	again_btn = again
	_place(again, Vector4(0.5, 0, 0.5, 0), Vector4(-140, 336, 140, 404))
	again.focus_mode = Control.FOCUS_NONE
	again.text = "PLAY AGAIN"
	again.add_theme_font_size_override("font_size", 24)
	again.add_theme_stylebox_override("normal", _mk_panel_style(Color(0.75, 0.55, 0.16), 12, Color(1.0, 0.9, 0.55), 2))
	again.add_theme_stylebox_override("hover", _mk_panel_style(Color(0.87, 0.66, 0.22), 12, Color(1.0, 0.95, 0.7), 2))
	again.add_theme_stylebox_override("pressed", _mk_panel_style(Color(0.6, 0.44, 0.12), 12, Color(1.0, 0.9, 0.55), 2))
	again.add_theme_color_override("font_color", Color.WHITE)
	again.pressed.connect(func() -> void: restart_pressed.emit())
	result_overlay.add_child(again)

	# online only: STAY IN ROOM sits above the (relabelled) LEAVE ROOM button
	var stay := Button.new()
	stay_btn = stay
	_place(stay, Vector4(0.5, 0, 0.5, 0), Vector4(-140, 336, 140, 396))
	stay.focus_mode = Control.FOCUS_NONE
	stay.text = "STAY IN ROOM"
	stay.add_theme_font_size_override("font_size", 24)
	stay.add_theme_stylebox_override("normal", _mk_panel_style(Color(0.20, 0.55, 0.32), 12, Color(0.65, 1.0, 0.75), 2))
	stay.add_theme_stylebox_override("hover", _mk_panel_style(Color(0.27, 0.66, 0.40), 12, Color(0.75, 1.0, 0.82), 2))
	stay.add_theme_stylebox_override("pressed", _mk_panel_style(Color(0.15, 0.42, 0.25), 12, Color(0.65, 1.0, 0.75), 2))
	stay.add_theme_color_override("font_color", Color.WHITE)
	stay.pressed.connect(func() -> void: stay_pressed.emit())
	stay.visible = false
	result_overlay.add_child(stay)


# ------------------------------------------------------------------ public API

func set_battle_visible(v: bool) -> void:
	battle_ui.visible = v


## Online match: show the eye badge with n spectators.  n < 0 hides it (campaign).
func set_viewers(n: int) -> void:
	if viewer_badge == null:
		return
	viewer_badge.visible = n >= 0
	if n >= 0:
		viewer_badge.set_count(n)

func set_result_visible(v: bool) -> void:
	result_overlay.visible = v
	if _intro_tween:
		_intro_tween.kill()
		_intro_tween = null
	if v:
		# the camera zoom + tank moods play first: hold the panel invisible,
		# then fade the dim, splash art and buttons in together
		result_overlay.modulate.a = 0.0
		_intro_tween = create_tween()
		_intro_tween.tween_interval(RESULT_INTRO_DELAY)
		_intro_tween.tween_property(result_overlay, "modulate:a", 1.0, 0.35) \
			.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	else:
		result_overlay.modulate.a = 1.0
		_kill_banner_tweens()

func set_result(win: bool) -> void:
	result_label.text = "VICTORY!" if win else "DEFEAT"
	result_label.add_theme_color_override("font_color", Color(1.0, 0.84, 0.3) if win else Color(0.95, 0.35, 0.3))
	_show_banner(win)


## Fit the splash art above the buttons and slam it in (scale 2 -> 1 with an
## overshoot) as the panel fades up; afterwards it pulses gently forever.
func _show_banner(win: bool) -> void:
	_kill_banner_tweens()
	var path := "res://assets/victory_banner.png" if win else "res://assets/defeat_banner.png"
	var tex := load(path) as Texture2D
	if tex == null:
		banner.visible = false
		result_label.visible = true   # fall back to the text headline
		return
	banner.texture = tex
	var s := minf(BANNER_BOX.x / float(tex.get_width()), BANNER_BOX.y / float(tex.get_height()))
	var w := float(tex.get_width()) * s
	var h := float(tex.get_height()) * s
	_place(banner, Vector4(0.5, 0.0, 0.5, 0.0), Vector4(-w * 0.5, 18.0, w * 0.5, 18.0 + h))
	banner.pivot_offset = Vector2(w, h) * 0.5
	banner.visible = true
	result_label.visible = false    # the art IS the headline now
	banner.scale = Vector2(2.0, 2.0)
	_banner_tween = create_tween()
	_banner_tween.tween_interval(RESULT_INTRO_DELAY)
	_banner_tween.tween_property(banner, "scale", Vector2.ONE, 0.5) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_banner_tween.tween_callback(_start_banner_bob)


## Endless gentle pulse once the slam has landed (start value = the settled 1.0).
func _start_banner_bob() -> void:
	if banner == null or not banner.visible:
		return
	_bob_tween = create_tween()
	_bob_tween.set_loops(-1)
	_bob_tween.tween_property(banner, "scale", Vector2(1.02, 1.02), 0.5) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_bob_tween.tween_property(banner, "scale", Vector2.ONE, 0.5) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)


func _kill_banner_tweens() -> void:
	if _banner_tween:
		_banner_tween.kill()
		_banner_tween = null
	if _bob_tween:
		_bob_tween.kill()
		_bob_tween = null


## Override the result headline (spectators get a neutral "BATTLE OVER").
## Hidden while the splash art is up — it stays as the fallback headline.
func set_result_text(text: String, col: Color) -> void:
	result_label.text = text
	result_label.add_theme_color_override("font_color", col)


## Online result screen: show STAY IN ROOM and move LEAVE ROOM below it (red).
## on = false restores the single centred button used by the campaign.
func set_online_result(on: bool) -> void:
	if stay_btn:
		stay_btn.visible = on
	if again_btn == null:
		return
	if on:
		_place(again_btn, Vector4(0.5, 0, 0.5, 0), Vector4(-140, 408, 140, 466))
		again_btn.add_theme_stylebox_override("normal", _mk_panel_style(Color(0.62, 0.22, 0.20), 12, Color(1.0, 0.6, 0.55), 2))
		again_btn.add_theme_stylebox_override("hover", _mk_panel_style(Color(0.74, 0.28, 0.25), 12, Color(1.0, 0.68, 0.62), 2))
		again_btn.add_theme_stylebox_override("pressed", _mk_panel_style(Color(0.48, 0.16, 0.15), 12, Color(1.0, 0.6, 0.55), 2))
	else:
		_place(again_btn, Vector4(0.5, 0, 0.5, 0), Vector4(-140, 336, 140, 404))
		again_btn.add_theme_stylebox_override("normal", _mk_panel_style(Color(0.75, 0.55, 0.16), 12, Color(1.0, 0.9, 0.55), 2))
		again_btn.add_theme_stylebox_override("hover", _mk_panel_style(Color(0.87, 0.66, 0.22), 12, Color(1.0, 0.95, 0.7), 2))
		again_btn.add_theme_stylebox_override("pressed", _mk_panel_style(Color(0.6, 0.44, 0.12), 12, Color(1.0, 0.9, 0.55), 2))


## Relabel the result button (roguelite: CONTINUE / END RUN).
func set_restart_text(t: String) -> void:
	if again_btn:
		again_btn.text = t

func set_active(tank: Tank) -> void:
	dot.color = tank.team_color()
	name_label.text = tank.display_name
	hp_label.text = "%d / %d" % [int(ceil(tank.hp)), int(tank.max_hp)]

func set_wind(v: float) -> void:
	var iv := int(v)
	var arrow := "·"
	if iv > 0:
		arrow = ">"
	elif iv < 0:
		arrow = "<"
	wind_label.text = "ANGIN  %s %d" % [arrow, abs(iv)]

func set_power(v: float) -> void:
	power_bar.fill_color = Color(1.0, 0.85, 0.25).lerp(Color(0.95, 0.3, 0.25), clampf(v / 100.0, 0.0, 1.0))
	power_bar.set_val(clampf(v / 100.0, 0.0, 1.0), str(int(round(v))))

func set_fuel(v: float) -> void:
	fuel_bar.set_val(clampf(v / 100.0, 0.0, 1.0), str(int(round(v))))

func set_time(v: float) -> void:
	time_bar.set_val(clampf(v / 20.0, 0.0, 1.0), str(int(ceil(maxf(v, 0.0)))))

func set_angle(v: float) -> void:
	angle_dial.set_val(v)

func set_brace_visual(on: bool) -> void:
	brace_btn.text = "DEFENDING" if on else "DEFENCE"
	brace_btn.modulate = Color(0.55, 0.85, 1.0) if on else Color.WHITE

func show_message(text: String, dur: float = 1.0) -> void:
	if msg_tween and msg_tween.is_valid():
		msg_tween.kill()
	message_label.text = text
	message_label.modulate = Color(1, 1, 1, 1)
	message_label.visible = true
	msg_tween = create_tween()
	msg_tween.tween_interval(dur)
	msg_tween.tween_property(message_label, "modulate:a", 0.0, 0.35)
	msg_tween.tween_callback(func() -> void: message_label.visible = false)

func set_turn_order(tanks: Array, active: Tank) -> void:
	for c in order_box.get_children():
		c.queue_free()
	order_rows.clear()
	for t in tanks:
		var tk := t as Tank
		var row := Control.new()
		row.custom_minimum_size = Vector2(190, 46)
		row.size = Vector2(190, 46)
		var p := Panel.new()
		p.set_anchors_preset(Control.PRESET_FULL_RECT)
		p.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var is_active := tk == active
		var bg := Color(0.16, 0.21, 0.38) if is_active else Color(0.09, 0.12, 0.24)
		var bd := Color(1.0, 0.84, 0.35) if is_active else Color(0.2, 0.25, 0.38)
		p.add_theme_stylebox_override("panel", _mk_panel_style(bg, 6, bd, 2 if is_active else 1))
		row.add_child(p)
		var d := ColorRect.new()
		d.position = Vector2(10, 18)
		d.size = Vector2(9, 9)
		d.color = tk.team_color()
		d.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(d)
		var nm := Label.new()
		nm.position = Vector2(25, 4)
		nm.size = Vector2(120, 18)
		nm.text = tk.display_name
		nm.add_theme_font_size_override("font_size", 14)
		nm.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(nm)
		var num := Label.new()
		num.position = Vector2(150, 4)
		num.size = Vector2(34, 18)
		num.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		num.add_theme_font_size_override("font_size", 15)
		num.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(num)
		var hbg := ColorRect.new()
		hbg.position = Vector2(25, 29)
		hbg.size = Vector2(140, 10)
		hbg.color = Color(0.04, 0.05, 0.1)
		hbg.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(hbg)
		var fill := ColorRect.new()
		fill.position = Vector2(26, 30)
		fill.size = Vector2(138, 8)
		fill.color = tk.team_color()
		fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(fill)
		var hpt := Label.new()
		hpt.position = Vector2(166, 26)
		hpt.size = Vector2(24, 16)
		hpt.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		hpt.add_theme_font_size_override("font_size", 12)
		hpt.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(hpt)
		order_box.add_child(row)
		order_rows[tk] = {"panel": p, "fill": fill, "hp": hpt, "num": num, "name": nm}
	order_panel.offset_bottom = order_panel.offset_top + tanks.size() * 52 + 18
	refresh_order(tanks, active)

func refresh_order(tanks: Array, active: Tank) -> void:
	var idx := 0
	for t in tanks:
		var tk := t as Tank
		if not order_rows.has(tk):
			continue
		var r: Dictionary = order_rows[tk]
		if tk.alive:
			(r["fill"] as ColorRect).size.x = 138.0 * clampf(tk.hp / maxf(tk.max_hp, 1.0), 0.0, 1.0)
			(r["hp"] as Label).text = str(int(ceil(tk.hp)))
			(r["panel"] as Panel).modulate = Color.WHITE if tk == active else Color(0.88, 0.9, 0.95)
			(r["name"] as Label).modulate = Color.WHITE if tk == active else Color(0.75, 0.79, 0.88)
		else:
			(r["panel"] as Panel).modulate = Color(0.45, 0.45, 0.5, 0.75)
			(r["hp"] as Label).text = "X"
		if tk == active:
			(r["num"] as Label).text = "*"
		else:
			(r["num"] as Label).text = str(idx + 1)
		idx += 1
