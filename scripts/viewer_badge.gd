class_name ViewerBadge
extends Control
## Eye icon + live spectator count, shown in the HUD during an online match so the
## players know they are being watched.  Dim at 0, bright (and a small pop) when
## someone is watching.  Hud.set_viewers() drives it.

const W := 92.0
const H := 42.0

var count := 0
var _tween: Tween


func _init() -> void:
	custom_minimum_size = Vector2(W, H)
	pivot_offset = Vector2(W, H) * 0.5
	mouse_filter = Control.MOUSE_FILTER_STOP   # so the tooltip shows
	_update_tooltip()


func set_count(n: int) -> void:
	n = maxi(n, 0)
	if n == count:
		return
	var grew := n > count
	count = n
	_update_tooltip()
	queue_redraw()
	if grew:
		_pop()   # someone just started watching


func _update_tooltip() -> void:
	tooltip_text = "No spectators (up to %d can watch)" % OnlineLobby.MAX_SPECTATORS if count == 0 \
		else "%d of %d spectator slots in use" % [count, OnlineLobby.MAX_SPECTATORS]


func _pop() -> void:
	if _tween:
		_tween.kill()
	scale = Vector2(1.22, 1.22)
	_tween = create_tween()
	_tween.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)   # animates even while the match is paused
	_tween.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_tween.tween_property(self, "scale", Vector2.ONE, 0.3)


func _draw() -> void:
	var on := count > 0
	var a := 1.0 if on else 0.5
	# plate
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.06, 0.09, 0.18, 0.93)
	sb.set_corner_radius_all(10)
	sb.border_color = Color(1.0, 0.85, 0.35, 0.9) if on else Color(0.25, 0.30, 0.45)
	sb.set_border_width_all(1)
	draw_style_box(sb, Rect2(Vector2.ZERO, Vector2(W, H)))

	# eye (almond outline, white of the eye, iris, pupil, glint)
	var c := Vector2(28.0, H * 0.5)
	var hw := 15.0
	var hh := 9.0
	var pts := PackedVector2Array()
	var steps := 20
	for i in range(steps + 1):
		var t := float(i) / float(steps)
		pts.append(c + Vector2(lerpf(-hw, hw, t), -hh * sin(PI * t)))
	for i in range(steps, -1, -1):
		var t := float(i) / float(steps)
		pts.append(c + Vector2(lerpf(-hw, hw, t), hh * 0.9 * sin(PI * t)))
	draw_colored_polygon(pts, Color(0.93, 0.95, 1.0, a))
	draw_polyline(pts, Color(0.55, 0.62, 0.80, a), 1.5, true)
	draw_circle(c, 6.0, Color(0.30, 0.58, 0.95, a))
	draw_circle(c, 2.8, Color(0.04, 0.05, 0.12, a))
	draw_circle(c + Vector2(-2.0, -2.2), 1.2, Color(1, 1, 1, a))

	# count
	var f := ThemeDB.fallback_font
	var txt := "%d/%d" % [count, OnlineLobby.MAX_SPECTATORS]
	var fs := 20
	var tw := f.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var col := Color(1.0, 0.9, 0.5) if on else Color(0.62, 0.67, 0.78)
	if count >= OnlineLobby.MAX_SPECTATORS:
		col = Color(1.0, 0.6, 0.4)   # every viewer slot is taken
	draw_string(f, Vector2(W - 12.0 - tw, H * 0.5 + 7.0), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)
