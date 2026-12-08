class_name PauseMenu
extends CanvasLayer
## In-battle menu: a MENU button in the top-right corner that opens
## PAUSE / OPTIONS / CONTROLS / EXIT (campaign and online alike).
##
## This node only draws the UI and reports what the player asked for; main.gd
## owns the actual pausing (it also tells the other peers online, where only
## the host may pause).  Everything here runs while the tree is paused.

signal pause_requested(on: bool)   # PAUSE / RESUME pressed
signal exit_requested              # the player confirmed leaving the match
signal opened                      # the menu popup opened
signal closed

var _btn_menu: Button
var _dim: ColorRect
var _center: CenterContainer
var _box: PanelContainer
var _content: VBoxContainer
var _banner: Control
var _banner_sub: Label
var _banner_resume: Button

var _open := false
var _view := "main"            # main | options | controls | confirm
var _btn_visible := false      # a battle is on screen
var _paused := false
var _can_pause := false        # false for the guest / spectator online

## What the EXIT confirmation says (main.gd fills it in: campaign / host / guest / viewer).
var exit_text := "Anda akan kembali ke menu\npertandingan ini akan hilang."


func _ready() -> void:
	layer = 20   # above the HUD (10) and the main menu (11)
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build()
	_apply()


func is_open() -> bool:
	return _open


## main.gd calls this whenever the battle / pause situation may have changed.
func sync_state(btn_visible: bool, paused: bool, can_pause: bool) -> void:
	if btn_visible == _btn_visible and paused == _paused and can_pause == _can_pause:
		return
	_btn_visible = btn_visible
	_paused = paused
	_can_pause = can_pause
	if not _btn_visible and _open:
		_set_open(false)
	elif _open and _view == "main":
		_show_view("main")   # PAUSE <-> RESUME label
	_apply()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.is_echo() and event.keycode == KEY_ESCAPE:
		if go_back():
			get_viewport().set_input_as_handled()


## One step back (ESC and the handheld BACK button share this): subview ->
## main view, main view -> close, closed -> open - but only while the pause
## button is on screen.  False when there was nothing to step back to.
func go_back() -> bool:
	if not _btn_visible:
		return false
	if not _open:
		_set_open(true)
	elif _view != "main":
		_show_view("main")
	else:
		_set_open(false)
	return true


# ------------------------------------------------------------------ build

func _build() -> void:
	var root := Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	# --- "PAUSED" banner (shows while the game is paused, menu closed or not)
	_banner = Control.new()
	_banner.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_banner.visible = false
	root.add_child(_banner)
	var shade := ColorRect.new()
	shade.color = Color(0, 0, 0, 0.45)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_banner.add_child(shade)
	var bc := CenterContainer.new()
	bc.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_banner.add_child(bc)
	var bv := VBoxContainer.new()
	bv.add_theme_constant_override("separation", 14)
	bv.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bc.add_child(bv)
	bv.add_child(UiKit.title("PAUSED", 72))
	_banner_sub = UiKit.label("", 20)
	bv.add_child(_banner_sub)
	_banner_resume = UiKit.btn("RESUME", Vector2(240, 56), true, 22)
	_banner_resume.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_banner_resume.pressed.connect(func() -> void: pause_requested.emit(false))
	bv.add_child(_banner_resume)

	# --- popup: a click outside the box closes it
	_dim = ColorRect.new()
	_dim.color = Color(0, 0, 0, 0.55)
	_dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_dim.mouse_filter = Control.MOUSE_FILTER_STOP   # also keeps clicks off the HUD
	_dim.visible = false
	_dim.gui_input.connect(_on_dim_input)
	root.add_child(_dim)

	_center = CenterContainer.new()
	_center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_center.visible = false
	root.add_child(_center)
	_box = PanelContainer.new()
	var sb := UiKit.panel(Color(0.04, 0.06, 0.13, 0.96), 12, Color(0.30, 0.36, 0.50), 2)
	sb.set_content_margin_all(26)
	_box.add_theme_stylebox_override("panel", sb)
	_box.custom_minimum_size = Vector2(400, 0)
	_center.add_child(_box)
	_content = VBoxContainer.new()
	_content.add_theme_constant_override("separation", 14)
	_box.add_child(_content)

	# --- the MENU button, top-right corner (added last so it stays on top)
	var touch := DisplayServer.is_touchscreen_available()
	var mw := 124.0 if touch else 100.0   # thumb-sized on touch screens
	var mh := 54.0 if touch else 42.0
	_btn_menu = UiKit.btn("MENU", Vector2(mw, mh), false, 20 if touch else 18)
	_btn_menu.anchor_left = 1.0
	_btn_menu.anchor_right = 1.0
	_btn_menu.anchor_top = 0.0
	_btn_menu.anchor_bottom = 0.0
	_btn_menu.offset_left = -12.0 - mw
	_btn_menu.offset_right = -12.0
	_btn_menu.offset_top = 8.0
	_btn_menu.offset_bottom = 8.0 + mh
	_btn_menu.visible = false
	_btn_menu.pressed.connect(func() -> void: _set_open(not _open))
	root.add_child(_btn_menu)


func _apply() -> void:
	_btn_menu.visible = _btn_visible
	_banner.visible = _btn_visible and _paused
	_banner_resume.visible = _can_pause
	_banner_sub.text = "Take your time." if _can_pause else "The host paused the game."


func _set_open(on: bool) -> void:
	if on == _open:
		return
	_open = on
	_dim.visible = on
	_center.visible = on
	if on:
		_show_view("main")
		opened.emit()
	else:
		closed.emit()


func _on_dim_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		_set_open(false)


# ------------------------------------------------------------------ views

func _show_view(v: String) -> void:
	_view = v
	for c in _content.get_children():
		_content.remove_child(c)
		c.queue_free()
	match v:
		"options":
			_build_options()
		"controls":
			_build_controls()
		"confirm":
			_build_confirm()
		_:
			_build_main()


func _menu_button(text: String, gold: bool = false) -> Button:
	var b := UiKit.btn(text, Vector2(320, 50), gold, 20)
	b.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_content.add_child(b)
	return b


func _build_main() -> void:
	_content.add_child(UiKit.title("MENU", 34))

	var pause_btn := _menu_button("RESUME" if _paused else "PAUSE", true)
	if not _can_pause:
		pause_btn.text = "PAUSE  (HOST ONLY)"
		pause_btn.disabled = true
	pause_btn.pressed.connect(func() -> void:
		pause_requested.emit(not _paused)
		_set_open(false))

	_menu_button("OPTIONS").pressed.connect(func() -> void: _show_view("options"))
	_menu_button("CONTROLS").pressed.connect(func() -> void: _show_view("controls"))
	_menu_button("EXIT").pressed.connect(func() -> void: _show_view("confirm"))


func _build_options() -> void:
	_content.add_child(UiKit.title("OPTIONS", 34))
	var opt := OptionsPanel.new("match")   # sliders + MATCH BGM dropdown
	opt.custom_minimum_size = Vector2(540, 0)
	_content.add_child(opt)
	_menu_button("BACK").pressed.connect(func() -> void: _show_view("main"))


func _build_controls() -> void:
	_content.add_child(UiKit.title("CONTROLS", 34))
	var info := PanelContainer.new()
	info.add_theme_stylebox_override("panel",
		UiKit.panel(Color(0.04, 0.06, 0.13, 0.90), 8, Color(0.30, 0.36, 0.50), 1))
	var m := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		m.add_theme_constant_override("margin_" + side, 24)
	info.add_child(m)
	var t := UiKit.controls_box(19)
	m.add_theme_constant_override("margin_top", 28)
	m.add_theme_constant_override("margin_bottom", 28)
	m.add_child(t)
	_content.add_child(info)
	_menu_button("BACK").pressed.connect(func() -> void: _show_view("main"))


func _build_confirm() -> void:
	_content.add_child(UiKit.title("KELUAR DARI PERTANDINGAN?", 30))
	var msg := UiKit.label(exit_text, 19)
	_content.add_child(msg)
	_menu_button("KELUAR", true).pressed.connect(func() -> void:
		_set_open(false)
		exit_requested.emit())
	_menu_button("BATAL").pressed.connect(func() -> void: _show_view("main"))
