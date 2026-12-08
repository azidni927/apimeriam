extends SceneTree
## Build the Android launcher icons from the tank mascot art:
##   godot --headless --path . --script res://tools/make_icons.gd
## Writes res://assets/icon_192.png (legacy icon), icon_432_fg.png and
## icon_432_bg.png (adaptive layers), then re-import with:
##   godot --headless --path . --import
## SRC is the tank illustration on a TRANSPARENT square
## (assets/app_icon.png, 1024x1024).  The launcher icon stays transparent -
## no white box behind the tank.  0.92 keeps every part of the art -
## flag tip, barrel muzzle - inside a perfect circular launcher mask.

const SRC := "res://assets/app_icon.png"
const OUT_MAIN := "res://assets/icon_192.png"
const OUT_FG := "res://assets/icon_432_fg.png"
const OUT_BG := "res://assets/icon_432_bg.png"
const BG := Color(0, 0, 0, 0)          # transparent: no background plate


func _initialize() -> void:
	var logo := _logo_img()
	if logo == null:
		print("FAIL: cannot load ", SRC)
		quit(1)
		return
	var jobs := [
		[OUT_MAIN, 192, 0.92, BG],      # transparent square
		[OUT_FG, 432, 0.92, Color(0, 0, 0, 0)],   # adaptive fg
		[OUT_BG, 432, 0.0, BG],         # adaptive bg: transparent plate
	]
	var failed := false
	for j in jobs:
		var path: String = j[0]
		var size: int = j[1]
		var frac: float = j[2]
		var bg: Color = j[3]
		var img := _compose(logo, size, frac, bg)
		var err := img.save_png(path)
		if err != OK:
			print("FAIL: save ", path, " -> ", err)
			failed = true
			continue
		print("wrote ", path, " ", size, "x", size)
	quit(1 if failed else 0)


func _logo_img() -> Image:
	var t := load(SRC) as Texture2D
	if t == null:
		return null
	var img := t.get_image()
	if img == null:
		return null
	if img.is_compressed() and img.decompress() != OK:
		return null
	return img


func _compose(logo: Image, size: int, frac: float, bg: Color) -> Image:
	var out := Image.create(size, size, false, Image.FORMAT_RGBA8)
	out.fill(bg)
	if frac <= 0.0:
		return out
	# keep the emblem's aspect ratio: fit it into a frac*size box
	var box := float(size) * frac
	var scale := box / float(maxi(logo.get_width(), logo.get_height()))
	var w := maxi(1, int(round(float(logo.get_width()) * scale)))
	var h := maxi(1, int(round(float(logo.get_height()) * scale)))
	var scaled := logo.duplicate() as Image
	scaled.resize(w, h, Image.INTERPOLATE_LANCZOS)
	out.blit_rect(scaled, Rect2i(0, 0, w, h),
			Vector2i((size - w) / 2, (size - h) / 2))
	return out
