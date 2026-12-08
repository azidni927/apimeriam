class_name UiKit
extends RefCounted
## Small UI helpers shared by the Options panel and the in-battle pause menu,
## styled to match the main menu (navy panels, gold primary buttons).

const GOLD := Color(1.0, 0.85, 0.35)
const TEXT := Color(0.88, 0.91, 0.98)

## CONTROLS list for both control screens (main menu and the in-battle menu),
## built as real rows so the two columns line up at any width:
##   [action, gold]  [what it does, white]
## Phone wording only - no keyboard keys, and no "BACK Android" line.
static func controls_box(font_size: int) -> VBoxContainer:
	var rows := [
		["Seret medan perang", "atur sudut laras"],
		["Panah di layar", "gerakkan tank"],
		["FIRE (tahan)", "isi daya, lepas untuk menembak"],
		["DEFENCE", "akhiri giliran, setengah damage"],
		["MENU", "jeda / kembali saat bertarung"],
	]
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 16)
	for r in rows:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 20)
		# fixed-width first column => every description starts on the same x
		var what := label(r[0], font_size, Color(0.97, 0.85, 0.45))
		what.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		what.custom_minimum_size = Vector2(font_size * 12.0, 0)
		var how := label(r[1], font_size, TEXT)
		how.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		row.add_child(what)
		row.add_child(how)
		box.add_child(row)
	return box


static func panel(bg: Color, radius: int = 8, border: Color = Color(0, 0, 0, 0), bw: int = 0) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.set_corner_radius_all(radius)
	if bw > 0:
		sb.border_color = border
		sb.set_border_width_all(bw)
	return sb


static func label(text: String, font_size: int, col: Color = TEXT) -> Label:
	var l := Label.new()
	l.text = text
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", col)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


static func title(text: String, font_size: int = 36) -> Label:
	var l := label(text, font_size, GOLD)
	l.add_theme_color_override("font_outline_color", Color(0.05, 0.06, 0.12))
	l.add_theme_constant_override("outline_size", 8)
	return l


## Button in the main menu's look.  focus_mode is NONE on purpose: SPACE is the
## fire key, so a focused button would otherwise be "clicked" by every shot.
static func btn(text: String, sz: Vector2, gold: bool = false, font_size: int = 20) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = sz
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", font_size)
	if gold:
		b.add_theme_stylebox_override("normal", panel(Color(0.75, 0.55, 0.16), 10, Color(1.0, 0.9, 0.55), 2))
		b.add_theme_stylebox_override("hover", panel(Color(0.87, 0.66, 0.22), 10, Color(1.0, 0.95, 0.70), 2))
		b.add_theme_stylebox_override("pressed", panel(Color(0.60, 0.44, 0.12), 10, Color(1.0, 0.9, 0.55), 2))
		b.add_theme_color_override("font_color", Color.WHITE)
		b.add_theme_color_override("font_hover_color", Color(1.0, 0.97, 0.80))
	else:
		b.add_theme_stylebox_override("normal", panel(Color(0.13, 0.17, 0.30), 8, Color(0.30, 0.36, 0.52), 1))
		b.add_theme_stylebox_override("hover", panel(Color(0.19, 0.24, 0.40), 8, Color(0.42, 0.50, 0.70), 1))
		b.add_theme_stylebox_override("pressed", panel(Color(0.26, 0.32, 0.52), 8))
		b.add_theme_color_override("font_color", TEXT)
	b.add_theme_stylebox_override("disabled", panel(Color(0.16, 0.17, 0.22, 0.8), 10, Color(0.28, 0.30, 0.38), 1))
	b.add_theme_color_override("font_disabled_color", Color(0.55, 0.58, 0.66))
	return b


## Round slider handle (a gold dot with a light rim).
static func knob(r: int, col: Color) -> ImageTexture:
	var d := r * 2
	var img := Image.create_empty(d, d, false, Image.FORMAT_RGBA8)
	var c := Vector2(r - 0.5, r - 0.5)
	for y in d:
		for x in d:
			var dist := Vector2(x, y).distance_to(c)
			var a := clampf(r - dist, 0.0, 1.0)
			var px := Color(1.0, 0.97, 0.80, a) if dist > r - 3.0 else Color(col.r, col.g, col.b, a)
			img.set_pixel(x, y, px)
	return ImageTexture.create_from_image(img)
