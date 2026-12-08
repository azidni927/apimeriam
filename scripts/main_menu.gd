class_name MainMenu
extends CanvasLayer
## Front-end menu shell:
##   main       ->  campaign / online / controls / exit
##   campaign   ->  START BATTLE (emits campaign_start)
##   online     ->  action row, filter tabs, search and the room list
##                  (map thumb, status dot, JOIN / spectate actions)
##   createroom ->  pick map + room type + name/PIN, then emit online_create
##   pin        ->  private-room gate: type the room PIN, then join/spectate
##   room       ->  waiting room (host shares the code) until the 2nd player
##   draft      ->  tank pick + READY phase between the two players
##   controls   ->  key reference
## ESC returns to the main screen (or leaves the room/draft phase).

signal campaign_start
signal online_create(opts: Dictionary)   # {map, type, name, pin, hp}
signal online_join(code: String, pin: String)
signal online_spectate(code: String, pin: String)  # watch an in-progress duel
signal online_quick                     # join the first open LAN room
signal room_pin_submit(pin: String)     # PIN typed on a live connection
signal room_pin_cancel                  # back out of the PIN prompt
signal rooms_scan                       # the online screen wants fresh rooms (and keeps them fresh)
signal rooms_scan_stop                  # the online screen was left: stop pinging
signal room_leave
signal draft_pick(idx: int)             # draft phase: request a tank
signal draft_ready(flag: bool)          # draft phase: ready / un-ready
signal upgrade_pick(idx: int)   # roguelite interlude: card chosen

const ART_MAIN := "res://assets/menu_bg_main.png"   # backdrop of the main menu
const ART_SUB := "res://assets/menu_bg_sub.png"     # backdrop of every other menu screen
const LOGO := "res://assets/title_logo.png"         # gold "MERIAM API" title
const UIN_LOGO := "res://assets/logo_uin.png"       # UIN Prof. K.H. Saifuddin Zuhri emblem (main / online / campaign)
const SUB_DIM := 0.45   # extra darkening on sub-screens so their text stays readable
# selectable player tanks (index 0 = the original campaign tank)
const TANK_SCENES := [
	"res://scenes/tank_player.tscn",
	"res://scenes/tank_enemy.tscn",
	"res://scenes/tank_enemy2.tscn",
	"res://scenes/tank_enemy3.tscn",
	"res://scenes/tank_bronze.tscn",
	"res://scenes/tank_violet.tscn",
	"res://scenes/tank_teal.tscn",
]
const SETTINGS := "user://settings.cfg"
# selectable battle backdrops (campaign map picker; index 0 = classic valley)
const MAPS := [
	{"name": "ALPINE VALLEY", "tex": "res://assets/maps/map_valley.png"},
	{"name": "BURNED CITY", "tex": "res://assets/maps/map_ruins.png"},
	{"name": "NEON HARBOR", "tex": "res://assets/maps/map_night.png"},
	{"name": "MOONLIT HILLS", "tex": "res://assets/maps/map_rural.png"},
	{"name": "SUNSET COAST", "tex": "res://assets/maps/map_sunset.png"},
]

var root: Control
var screens: Dictionary = {}
var bg_main: TextureRect   # main menu backdrop
var bg_sub: TextureRect    # backdrop of all other screens
var bg_dim: ColorRect      # dims bg_sub
var current := "main"
var selected_tank := 0
var tank_cards: Array = []
var selected_map := 0
var map_cards: Array = []
var best_run := 0              # roguelite: most battles won in one run
var up_name_labels: Array = []
var up_desc_labels: Array = []
var up_btns: Array = []
var room_list: VBoxContainer   # online screen: discovered LAN rooms
var room_empty: Label          # "no rooms" hint shown when the list is empty
# ---- online screen: filter tabs + search over the discovered rooms
var room_filter := "ALL"       # ALL | WAITING | WATCH (which tab is active)
var room_query := ""           # search box: matches room name / map name
var _rooms_all: Array = []     # last full list from the lobby (before filtering)
var _tab_buttons: Array = []   # [{id, label, btn}] for _style_tabs / live counts
# ---- create-room screen
const HP_CHOICES := [200, 250, 300]   # online match HP, picked by the host on the create screen

var _room_sig := ""            # last room list shown (see set_room_list)
# ---- waiting room + draft: shared top-right meta line and card routing
var _room_code := ""           # code on the waiting room (COPY CODE button)
var _room_pin := ""            # PIN of a private room (COPY PIN / invite)
var _room_is_host := true      # host: statuses talk about the opponent card
var _code_panel: Panel         # gold ROOM CODE panel (centered when public)
var _pin_panel: Panel          # purple PIN panel (hidden for public rooms)
var _invite_btn: Button        # COPY INVITE (CODE + PIN)
var _meta_net := "LAN ONLY"    # "LAN ONLY" | "ONLINE" | "LAN + INTERNET"
var _meta_net_col := Color(0.37, 0.70, 0.94)
var _meta_players := "1 / 2 PLAYERS"
var _meta_viewers := "WATCHING 0 / 5"
var _meta_viewers_col := Color(0.62, 0.68, 0.80)
var _uin_tex: Texture2D        # the UIN emblem with mipmaps (smooth when shrunk)
var create_hp := 200
var create_hp_btns: Dictionary = {}
var draft_hp_label: Label
var create_map_cards: Array = []
var create_type := "PUBLIC"    # PUBLIC | PRIVATE chosen on the create screen
var create_type_btns: Dictionary = {}
var create_name: LineEdit
var create_pin_row: Control    # PIN row, only visible for PRIVATE rooms
var create_pin: LineEdit
var create_error: Label
# ---- private-room PIN prompt
var pin_input: LineEdit
var pin_error: Label
var pin_room: Label
var pin_action_label: Label
var pin_code := ""             # target room code (set by show_pin_prompt)
var pin_intent := "PLAY"       # PLAY | SPECTATE
var pin_connected := false     # true: re-auth an open connection, not join
# ---- draft phase
var draft_cards: Array = []
var draft_turn_label: Label
var draft_note_label: Label
var draft_ready_btn: Button
var draft_slots: Array = []    # the two player panels (0 = host, 1 = guest)
var draft_picks: Array = ["", ""]
var draft_ready_flags: Array = [false, false]
var draft_turn := 0
var draft_my_seat := -1
var draft_note := ""
var _tank_meta_cache: Dictionary = {}   # scene path -> {name, hp}
var _exit_confirm: Control              # "leave the game?" overlay (see below)


func _ready() -> void:
	layer = 11
	_load_settings()
	root = Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)
	_build_background()
	_build_main_screen()
	_build_campaign_screen()
	_build_online_screen()
	_build_create_screen()
	_build_pin_screen()
	_build_room_screen()
	_build_draft_screen()
	_build_upgrade_screen()
	_build_controls_screen()
	_build_options_screen()
	_build_exit_confirm()
	show_screen("main")


func show_screen(id: String) -> void:
	current = id
	for k in screens:
		(screens[k] as Control).visible = String(k) == id
	bg_main.visible = id == "main"
	bg_sub.visible = id != "main"
	bg_dim.visible = id != "main"
	_set_music_context(id)
	if id == "online":
		rooms_scan.emit()   # refresh the LAN room list every visit
	else:
		rooms_scan_stop.emit()


## Music follows the screen: menu BGM on the main / campaign screens, the online
## track on every online screen; the upgrade interlude belongs to the campaign
## run, so the battle music just keeps playing there.
const ONLINE_SCREENS := ["online", "createroom", "pin", "room", "draft"]

func _set_music_context(id: String) -> void:
	var aud := get_node_or_null("/root/AudioSettings")
	if aud == null:
		return
	if id == "upgrade":
		aud.set_context("match")
	elif ONLINE_SCREENS.has(id):
		aud.set_context("online")
	else:
		aud.set_context("menu")


## Scene path of the tank the player picked on the campaign screen.
func selected_scene() -> String:
	return TANK_SCENES[selected_tank]


func select_tank(idx: int) -> void:
	selected_tank = clampi(idx, 0, TANK_SCENES.size() - 1)
	_refresh_cards()
	_save_setting("tank", selected_tank)


## Backdrop texture of the map picked on the campaign screen.
func selected_map_tex() -> String:
	return String(MAPS[clampi(selected_map, 0, MAPS.size() - 1)]["tex"])


func selected_map_name() -> String:
	return String(MAPS[clampi(selected_map, 0, MAPS.size() - 1)]["name"])


func select_map(idx: int) -> void:
	var prev := selected_map
	selected_map = clampi(idx, 0, MAPS.size() - 1)
	_refresh_map_cards_in(map_cards)
	_refresh_map_cards_in(create_map_cards)   # the create-room picker mirrors it
	# keep the create-screen default room name in step with the map
	if create_name != null:
		var typed := create_name.text.strip_edges()
		if typed.is_empty() or typed == default_room_name(prev):
			create_name.text = default_room_name(selected_map)
	_save_setting("map", selected_map)


## Write one settings key without clobbering the others (tank/map/best
## all share user://settings.cfg).
func _save_setting(key: String, value: Variant) -> void:
	var cf := ConfigFile.new()
	cf.load(SETTINGS)   # keep the other persisted values; fine if new
	cf.set_value("menu", key, value)
	cf.save(SETTINGS)


func _load_settings() -> void:
	var cf := ConfigFile.new()
	if cf.load(SETTINGS) == OK:
		selected_tank = clampi(int(cf.get_value("menu", "tank", 0)), 0, TANK_SCENES.size() - 1)
		selected_map = clampi(int(cf.get_value("menu", "map", 0)), 0, MAPS.size() - 1)
		best_run = maxi(0, int(cf.get_value("menu", "best", 0)))


## One step back (ESC and the handheld BACK button share this).  Returns
## false when there is no previous screen: the root screen and the upgrade
## interlude must not be skipped.
func go_back() -> bool:
	if not visible or current == "main" or current == "upgrade":
		return false
	if current == "room" or current == "draft":
		# leaving the room requires the lobby to tear the peer down
		room_leave.emit()
	elif current == "pin":
		# cancel: main.gd leaves the connection only if we have one
		room_pin_cancel.emit()
	elif current == "createroom":
		show_screen("online")
	else:
		show_screen("main")
	return true


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		if go_back():
			get_viewport().set_input_as_handled()


# ------------------------------------------------------------------ builders

func _backdrop(path: String) -> TextureRect:
	var art := TextureRect.new()
	art.texture = load(path)
	art.set_anchors_preset(Control.PRESET_FULL_RECT)
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	art.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR   # painted art: smooth scaling
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(art)
	return art


## UIN emblem, top-left of a screen: `px` square at `pos`, with a soft drop shadow.
## The art is 219 px; mipmaps keep the small text clean when it is drawn at 50-100 px.
func _add_uin_logo(parent: Control, px: float, pos: Vector2) -> void:
	if _uin_tex == null:
		var src := load(UIN_LOGO) as Texture2D
		if src == null:
			return
		var img := src.get_image()
		if img != null and not img.is_compressed():
			img.generate_mipmaps()
			_uin_tex = ImageTexture.create_from_image(img)
		else:
			_uin_tex = src
	for pass_i in 2:   # 0 = shadow, 1 = emblem
		var tr := TextureRect.new()
		tr.texture = _uin_tex
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		tr.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tr.size = Vector2(px, px)
		if pass_i == 0:
			tr.modulate = Color(0, 0, 0, 0.35)
			tr.position = pos + Vector2(2, 3)
		else:
			tr.position = pos
		tr.name = "UinLogoShadow" if pass_i == 0 else "UinLogo"
		parent.add_child(tr)


func _build_background() -> void:
	bg_main = _backdrop(ART_MAIN)
	bg_sub = _backdrop(ART_SUB)
	bg_dim = ColorRect.new()
	bg_dim.color = Color(0, 0, 0, 0.30)
	bg_dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg_dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(bg_dim)


func _build_main_screen() -> void:
	# title lockup sits in the clear sky above the tank; the four buttons run along
	# the dark ground band at the bottom so the whole painting stays visible
	var s := _screen("main")
	_add_uin_logo(s, 96.0, Vector2(24, 22))

	# title lockup, centred on the screen (same axis as the button row below):
	# logo, a small gap, then the tagline framed by two fading gold rules
	var logo_h := 236.0
	var logo_w := logo_h * 1031.0 / 655.0     # logo art is 1031x655, transparent (kept in proportion)
	var logo_y := 10.0
	var logo := TextureRect.new()
	logo.texture = load(LOGO)
	# expand_mode must be set BEFORE size: otherwise the TextureRect keeps the texture's
	# own size (1031x655) as its minimum and ignores the size we ask for
	logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	logo.custom_minimum_size = Vector2(logo_w, logo_h)
	logo.position = Vector2((1152.0 - logo_w) * 0.5, logo_y)
	logo.size = Vector2(logo_w, logo_h)
	logo.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	logo.mouse_filter = Control.MOUSE_FILTER_IGNORE
	s.add_child(logo)

	var tag_text := "TURN-BASED TANK ARTILLERY"
	var tag_size := 20
	var tag_y := logo_y + logo_h + 8.0       # sits right under the logo's cannon
	var tw := ThemeDB.fallback_font.get_string_size(tag_text,
		HORIZONTAL_ALIGNMENT_LEFT, -1, tag_size).x

	# soft dark pill so the tagline stays readable over the busy sky / sea
	var pill := Panel.new()
	pill.add_theme_stylebox_override("panel", _panel(Color(0.05, 0.02, 0.10, 0.55), 15))
	pill.position = Vector2(576.0 - tw * 0.5 - 18.0, tag_y - 2.0)
	pill.size = Vector2(tw + 36.0, 32.0)
	pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	s.add_child(pill)

	var tag := _label(tag_text, Vector2(0, tag_y), Vector2(1152, 30), tag_size)
	tag.add_theme_color_override("font_color", Color(1.0, 0.97, 0.88))
	tag.add_theme_color_override("font_outline_color", Color(0.10, 0.05, 0.12))
	tag.add_theme_constant_override("outline_size", 6)
	s.add_child(tag)

	# fading gold rules left and right of the tagline
	var rule_len := 90.0
	var rule_gap := 30.0
	var rule_y := tag_y + 14.0
	var fade := Gradient.new()
	fade.colors = PackedColorArray([Color(1.0, 0.82, 0.35, 0.0), Color(1.0, 0.82, 0.35, 0.95)])
	var fade_tex := GradientTexture1D.new()
	fade_tex.gradient = fade
	fade_tex.width = 128
	for side in 2:
		var rule := TextureRect.new()
		rule.texture = fade_tex
		rule.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		rule.stretch_mode = TextureRect.STRETCH_SCALE
		rule.flip_h = side == 1               # right rule fades the other way
		rule.size = Vector2(rule_len, 2.0)
		rule.position = Vector2(
			576.0 - tw * 0.5 - rule_gap - rule_len if side == 0 else 576.0 + tw * 0.5 + rule_gap,
			rule_y)
		rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
		s.add_child(rule)

	# soft dark band behind the button row (fades in from transparent, no hard edge)
	var shade := Gradient.new()
	shade.colors = PackedColorArray([Color(0.04, 0.02, 0.08, 0.0), Color(0.04, 0.02, 0.08, 0.82)])
	var shade_tex := GradientTexture2D.new()
	shade_tex.gradient = shade
	shade_tex.fill_from = Vector2(0, 0)
	shade_tex.fill_to = Vector2(0, 1)
	shade_tex.width = 8
	shade_tex.height = 128
	var shade_rect := TextureRect.new()
	shade_rect.texture = shade_tex
	shade_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	shade_rect.stretch_mode = TextureRect.STRETCH_SCALE
	shade_rect.position = Vector2(0, 436)
	shade_rect.size = Vector2(1152, 212)
	shade_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	s.add_child(shade_rect)

	# phone-friendly stack, both rows centred on the stage:
	# the two main modes on top (bigger, gold), the small utilities below
	var bw := 270.0
	var gap := 20.0
	var bh := 62.0
	var x0 := (1152.0 - (bw * 2.0 + gap)) * 0.5
	var y := 468.0   # raised: room under the rows so the bottom edge breathes

	var campaign := _btn("CAMPAIGN", Vector2(x0, y), Vector2(bw, bh), true, 23)
	campaign.pressed.connect(func() -> void: show_screen("campaign"))
	s.add_child(campaign)

	var online := _btn("ONLINE", Vector2(x0 + bw + gap, y), Vector2(bw, bh), true, 23)
	online.pressed.connect(func() -> void: show_screen("online"))
	s.add_child(online)

	var bw2 := 188.0
	var gap2 := 12.0
	var bh2 := 52.0
	var x2 := (1152.0 - (bw2 * 3.0 + gap2 * 2.0)) * 0.5
	var y2 := 542.0

	var options := _btn("OPTIONS", Vector2(x2, y2), Vector2(bw2, bh2), false, 19)
	options.pressed.connect(func() -> void: show_screen("options"))
	s.add_child(options)

	var controls := _btn("CONTROLS", Vector2(x2 + bw2 + gap2, y2), Vector2(bw2, bh2), false, 19)
	controls.pressed.connect(func() -> void: show_screen("controls"))
	s.add_child(controls)

	var exit_btn := _btn("EXIT", Vector2(x2 + (bw2 + gap2) * 2.0, y2), Vector2(bw2, bh2), false, 19)
	exit_btn.pressed.connect(func() -> void: open_exit_confirm())
	s.add_child(exit_btn)


func _build_campaign_screen() -> void:
	var s := _screen("campaign")
	_add_uin_logo(s, 64.0, Vector2(16, 8))

	var title := _label("CAMPAIGN", Vector2(0, 10), Vector2(1152, 44), 34)
	title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	title.add_theme_color_override("font_color", Color(1.0, 0.85, 0.35))
	title.add_theme_color_override("font_outline_color", Color(0.05, 0.06, 0.12))
	title.add_theme_constant_override("outline_size", 8)
	s.add_child(title)

	var pick := _label("SELECT YOUR TANK", Vector2(0, 58), Vector2(1152, 22), 16)
	pick.add_theme_color_override("font_color", Color(0.72, 0.78, 0.90))
	pick.add_theme_color_override("font_outline_color", Color(0.05, 0.06, 0.12))
	pick.add_theme_constant_override("outline_size", 4)
	s.add_child(pick)

	# tank cards (fixed scale so relative hull sizes read truthfully)
	tank_cards.clear()
	# one row for any number of tanks: cards shrink to fit (240 wide for 4 or fewer)
	var n := TANK_SCENES.size()
	var gap := 16.0 if n <= 4 else 10.0
	var cw := minf(240.0, (1152.0 - 48.0 - gap * float(n - 1)) / float(n))
	var x0 := (1152.0 - (cw * float(n) + gap * float(n - 1))) * 0.5
	for i in n:
		var idx := i   # per-iteration copy for the closure below
		var card := _tank_card(idx, Vector2(x0 + float(idx) * (cw + gap), 84.0),
			Vector2(cw, 168.0), tank_cards, func() -> void: select_tank(idx))
		s.add_child(card)

	# one-line flavor text (the space goes to the map picker below)
	var info := _label(
		"Turn-based artillery duel against the AI — win battles, pick upgrades, survive.",
		Vector2(0, 258), Vector2(1152, 24), 14)
	info.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	info.add_theme_color_override("font_color", Color(0.72, 0.78, 0.90))
	info.add_theme_color_override("font_outline_color", Color(0.05, 0.06, 0.12))
	info.add_theme_constant_override("outline_size", 4)
	s.add_child(info)

	var mlabel := _label("SELECT YOUR MAP", Vector2(0, 290), Vector2(1152, 22), 16)
	mlabel.name = "MapPick"
	mlabel.add_theme_color_override("font_color", Color(0.72, 0.78, 0.90))
	mlabel.add_theme_color_override("font_outline_color", Color(0.05, 0.06, 0.12))
	mlabel.add_theme_constant_override("outline_size", 4)
	s.add_child(mlabel)

	# map cards: live backdrop thumbnail + name (shared with online battles)
	map_cards.clear()
	var mw := 200.0
	var mgap := 14.0
	var mx0 := (1152.0 - (mw * 5.0 + mgap * 4.0)) * 0.5
	for i in MAPS.size():
		var mc := _map_card(i, Vector2(mx0 + float(i) * (mw + mgap), 316.0),
			Vector2(mw, 104.0), map_cards)
		s.add_child(mc)

	var start := _btn("START BATTLE", Vector2(416, 434), Vector2(320, 56), true, 24)
	start.pressed.connect(func() -> void: campaign_start.emit())
	s.add_child(start)

	var best := _label("BEST RUN: 0 battles won", Vector2(0, 500), Vector2(1152, 26), 17)
	best.name = "CampaignBest"
	best.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	best.add_theme_color_override("font_color", Color(1.0, 0.85, 0.35))
	best.add_theme_color_override("font_outline_color", Color(0.05, 0.06, 0.12))
	best.add_theme_constant_override("outline_size", 5)
	s.add_child(best)
	set_campaign_best()

	var back := _btn("BACK", Vector2(416, 534), Vector2(320, 50), false, 18)
	back.pressed.connect(func() -> void: show_screen("main"))
	s.add_child(back)

	_refresh_cards()
	_refresh_map_cards()


## One selectable tank: full-tank preview art (hull + barrel, fit to the card)
## + name + hp.  `sink` collects the buttons (campaign picker vs draft phase)
## and `on_press` is what a click does on each screen.
func _tank_card(idx: int, pos: Vector2, sz: Vector2, sink: Array,
		on_press: Callable, show_hp := true) -> Button:
	var scene_path: String = TANK_SCENES[idx]
	var base := scene_path.get_file().get_basename()
	# preview_* is the composed hull+barrel bake; tank_*.png is hull-only
	var art_path := "res://assets/preview_%s.png" % base
	var tex := load(art_path) as Texture2D
	if tex == null:
		tex = load("res://assets/%s.png" % base) as Texture2D

	var meta := (load(scene_path) as PackedScene).instantiate() as Tank
	var tank_name := meta.display_name
	var tank_hp := int(meta.max_hp)
	meta.free()

	var b := Button.new()
	b.position = pos
	b.size = sz
	b.text = ""
	b.pressed.connect(on_press)

	var tr := TextureRect.new()
	tr.texture = tex
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	# fit inside the 8..112 art region (max 200 wide) keeping aspect ratio
	var box := Vector2(minf(200.0, sz.x - 16.0), 94.0)
	var sc := minf(box.x / float(tex.get_width()), box.y / float(tex.get_height()))
	tr.size = Vector2(float(tex.get_width()) * sc, float(tex.get_height()) * sc)
	tr.position = Vector2((sz.x - tr.size.x) * 0.5, 8.0 + (104.0 - tr.size.y) * 0.5)
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(tr)

	var nm := _label(tank_name, Vector2(4, 116), Vector2(sz.x - 8.0, 24), 17)
	nm.name = "Name"
	b.add_child(nm)

	if show_hp:   # online draft: every tank gets the room's HP, so no per-tank number
		var hp := _label("HP %d" % tank_hp, Vector2(4, 142), Vector2(sz.x - 8.0, 18), 13)
		hp.name = "Hp"
		hp.add_theme_color_override("font_color", Color(0.62, 0.85, 0.62))
		b.add_child(hp)

	# draft phase stamps "P1"/"P2"/"YOU" here; hidden on the campaign picker
	var lock := _label("", Vector2(4, 8), Vector2(sz.x - 8.0, 22), 14)
	lock.name = "Lock"
	lock.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	lock.visible = false
	b.add_child(lock)

	b.set_meta("card_index", idx)
	sink.append(b)
	return b


## Gold border + gold name on the picked card.
func _refresh_cards() -> void:
	for c in tank_cards:
		var b := c as Button
		var sel := int(b.get_meta("card_index")) == selected_tank
		var bd := Color(1.0, 0.85, 0.35) if sel else Color(0.26, 0.31, 0.46)
		var bg := Color(0.14, 0.15, 0.20, 0.96) if sel else Color(0.05, 0.07, 0.14, 0.92)
		b.add_theme_stylebox_override("normal", _panel(bg, 8, bd, 3 if sel else 1))
		b.add_theme_stylebox_override("hover", _panel(bg.lightened(0.05), 8, bd, 3 if sel else 1))
		b.add_theme_stylebox_override("pressed", _panel(bg.lightened(0.10), 8, bd, 3 if sel else 1))
		b.add_theme_stylebox_override("focus", _panel(bg, 8, bd, 3 if sel else 1))
		var nm := b.get_node_or_null("Name") as Label
		if nm:
			nm.add_theme_color_override("font_color",
				Color(1.0, 0.85, 0.35) if sel else Color(0.85, 0.89, 0.97))


## One selectable map: the live backdrop as a thumbnail + its name.
func _map_card(idx: int, pos: Vector2, sz: Vector2, sink: Array) -> Button:
	var b := Button.new()
	b.position = pos
	b.size = sz
	b.text = ""
	b.pressed.connect(func() -> void: select_map(idx))

	var tr := TextureRect.new()
	tr.texture = load(String(MAPS[idx]["tex"])) as Texture2D
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	tr.size = Vector2(sz.x, sz.y - 26.0)
	tr.position = Vector2.ZERO
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(tr)

	var nm := _label(String(MAPS[idx]["name"]), Vector2(4, sz.y - 25.0),
		Vector2(sz.x - 8.0, 22), 14)
	nm.name = "Name"
	b.add_child(nm)

	b.set_meta("map_index", idx)
	sink.append(b)
	return b


## Gold border + gold name on the picked map card.
func _refresh_map_cards() -> void:
	_refresh_map_cards_in(map_cards)


func _refresh_map_cards_in(arr: Array) -> void:
	for c in arr:
		var b := c as Button
		var sel := int(b.get_meta("map_index")) == selected_map
		var bd := Color(1.0, 0.85, 0.35) if sel else Color(0.26, 0.31, 0.46)
		var bg := Color(0.14, 0.15, 0.20, 0.96) if sel else Color(0.05, 0.07, 0.14, 0.92)
		b.add_theme_stylebox_override("normal", _panel(bg, 8, bd, 3 if sel else 1))
		b.add_theme_stylebox_override("hover", _panel(bg.lightened(0.05), 8, bd, 3 if sel else 1))
		b.add_theme_stylebox_override("pressed", _panel(bg.lightened(0.10), 8, bd, 3 if sel else 1))
		b.add_theme_stylebox_override("focus", _panel(bg, 8, bd, 3 if sel else 1))
		var nm := b.get_node_or_null("Name") as Label
		if nm:
			nm.add_theme_color_override("font_color",
				Color(1.0, 0.85, 0.35) if sel else Color(0.85, 0.89, 0.97))


func _build_online_screen() -> void:
	# reference-style lobby: action row, filter tabs, table header, room list
	var s := _screen("online")

	# solid navy page like the reference: the table, header and buttons all sit
	# on opaque colour, never over the backdrop art (mouse passes through)
	_solid_page(s)

	# emblem inset top-left exactly like the reference (x = 37, y = 23, 52 px)
	_add_uin_logo(s, 52.0, Vector2(37, 23))

	var title := _label("ONLINE BATTLE", Vector2(0, 14), Vector2(1152, 50), 40)
	title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	title.add_theme_color_override("font_color", Color(1.0, 0.85, 0.35))
	title.add_theme_color_override("font_outline_color", Color(0.05, 0.06, 0.12))
	title.add_theme_constant_override("outline_size", 8)
	s.add_child(title)

	# ---- action row: create a room | join with a code | quick join
	# geometry follows the reference (scaled 2000x1125 -> 1152x648)
	var create := _btn("+ BUAT ROOM", Vector2(37, 86), Vector2(150, 50), true, 17)
	create.name = "CreateRoomBtn"
	create.pressed.connect(func() -> void: show_create_screen())
	s.add_child(create)

	# ---- join row: code entry + join + quick join.
	# reference order: field, GABUNG right beside it, QUICK JOIN at the far right
	var code := LineEdit.new()
	code.name = "CodeInput"
	code.position = Vector2(197, 86)
	code.size = Vector2(673, 50)
	code.placeholder_text = "Masukkan kode room  ·  XXXX-XXXX-XXX"
	code.max_length = 13  # XXXX-XXXX-XXX
	code.add_theme_font_size_override("font_size", 17)
	code.add_theme_color_override("font_placeholder_color", Color(0.45, 0.50, 0.62))
	code.add_theme_color_override("font_color", Color.WHITE)
	var cbs := _panel(Color(0.06, 0.08, 0.16), 8, Color(0.30, 0.36, 0.52), 1)
	code.add_theme_stylebox_override("normal", cbs)
	code.add_theme_stylebox_override("focus", _panel(Color(0.09, 0.12, 0.24), 8, Color(0.85, 0.70, 0.30), 2))
	s.add_child(code)

	var join := _btn("GABUNG", Vector2(873, 86), Vector2(112, 50), false, 16)
	join.name = "JoinCodeBtn"
	join.pressed.connect(func() -> void: online_join.emit(code.text, ""))
	s.add_child(join)
	code.text_submitted.connect(func(_t: String) -> void: join.pressed.emit())

	var quick := _btn("QUICK JOIN", Vector2(1005, 86), Vector2(111, 50), false, 14)
	quick.name = "QuickJoinBtn"
	quick.pressed.connect(func() -> void: online_quick.emit())
	s.add_child(quick)

	# ---- filter tabs + search + refresh (the design's second row)
	var tabs := [
		{"id": "ALL", "label": "Semua", "x": 36.0, "w": 100.0},
		{"id": "WAITING", "label": "Menunggu", "x": 144.0, "w": 116.0},
		{"id": "WATCH", "label": "Bisa ditonton", "x": 268.0, "w": 150.0},
	]
	for t in tabs:
		var b := _btn(String(t["label"]), Vector2(float(t["x"]), 154),
			Vector2(float(t["w"]), 36), false, 14)
		b.name = "Tab%s" % String(t["id"])
		var tab_id := String(t["id"])
		b.pressed.connect(func() -> void: _set_room_filter(tab_id))
		s.add_child(b)
		_tab_buttons.append({"id": tab_id, "label": String(t["label"]), "btn": b})

	var search := LineEdit.new()
	search.name = "SearchInput"
	search.position = Vector2(753, 154)
	search.size = Vector2(245, 36)
	search.placeholder_text = "Cari nama room atau peta"
	search.max_length = 32
	search.add_theme_font_size_override("font_size", 13)
	search.add_theme_color_override("font_placeholder_color", Color(0.45, 0.50, 0.62))
	search.add_theme_color_override("font_color", Color.WHITE)
	search.add_theme_stylebox_override("normal", _panel(Color(0.06, 0.08, 0.16), 8, Color(0.30, 0.36, 0.52), 1))
	search.add_theme_stylebox_override("focus", _panel(Color(0.09, 0.12, 0.24), 8, Color(0.85, 0.70, 0.30), 2))
	search.text_changed.connect(func(t: String) -> void: _set_room_query(t))
	s.add_child(search)

	var refresh := _btn("REFRESH", Vector2(1005, 154), Vector2(111, 36), false, 14)
	refresh.pressed.connect(func() -> void: rooms_scan.emit())
	s.add_child(refresh)

	# ---- column headers on an opaque strip: the table head is solid colour,
	# never transparent over the page (as in the design)
	var hdr := Panel.new()
	hdr.name = "TableHeader"
	hdr.position = Vector2(36, 199)
	hdr.size = Vector2(1080, 30)
	hdr.add_theme_stylebox_override("panel",
		_panel(Color(0.09, 0.115, 0.225), 8, Color(0.24, 0.30, 0.48), 1))
	hdr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	s.add_child(hdr)

	var cols := [
		{"t": "PETA", "x": 48.0, "w": 105.0, "a": HORIZONTAL_ALIGNMENT_LEFT},
		{"t": "ROOM", "x": 153.0, "w": 300.0, "a": HORIZONTAL_ALIGNMENT_LEFT},
		{"t": "STATUS", "x": 683.0, "w": 130.0, "a": HORIZONTAL_ALIGNMENT_LEFT},
		{"t": "PEMAIN", "x": 812.0, "w": 100.0, "a": HORIZONTAL_ALIGNMENT_LEFT},
		{"t": "AKSI", "x": 966.0, "w": 150.0, "a": HORIZONTAL_ALIGNMENT_RIGHT},
	]
	for c in cols:
		var h := _label(String(c["t"]), Vector2(float(c["x"]), 204),
			Vector2(float(c["w"]), 20), 12)
		h.horizontal_alignment = int(c["a"])
		h.add_theme_color_override("font_color", Color(0.62, 0.67, 0.80))
		s.add_child(h)

	var scroll := ScrollContainer.new()
	scroll.position = Vector2(36, 230)
	scroll.size = Vector2(1080, 338)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.mouse_filter = Control.MOUSE_FILTER_PASS
	s.add_child(scroll)
	room_list = VBoxContainer.new()
	room_list.name = "RoomListBox"
	room_list.add_theme_constant_override("separation", 14)
	room_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	room_list.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	scroll.add_child(room_list)

	room_empty = _label("", Vector2(36, 320), Vector2(1080, 60), 16)
	room_empty.name = "RoomEmpty"
	room_empty.add_theme_color_override("font_color", Color(0.62, 0.68, 0.80))
	s.add_child(room_empty)

	# error line under the list (network failures land here)
	var err := _label("", Vector2(210, 598), Vector2(732, 26), 15)
	err.name = "OnlineError"
	err.add_theme_color_override("font_color", Color(1.0, 0.55, 0.45))
	err.add_theme_color_override("font_outline_color", Color(0.05, 0.06, 0.12))
	err.add_theme_constant_override("outline_size", 4)
	s.add_child(err)

	var back := _btn("< KEMBALI", Vector2(36, 588), Vector2(132, 36), false, 15)
	back.name = "BackBtn"
	back.pressed.connect(func() -> void: show_screen("main"))
	s.add_child(back)

	_style_tabs()
	_render_rooms()


## Rebuild the LAN room list: [{code, players, state, map, type, name}, ...]
## where state is WAITING (JOIN) or BATTLE (SPECTATE).  Keys beyond the
## classic four are read with .get() so older peers still render.
func set_room_list(rooms: Array) -> void:
	if room_list == null:
		return
	# the scan reports every 2 s: only touch the cards when something really changed,
	# so the list doesn't blink and rooms don't jump around under the mouse
	var sig := JSON.stringify(rooms)
	if sig == _room_sig:
		return
	_room_sig = sig
	_rooms_all = rooms.duplicate()
	_render_rooms()


## Rebuild the visible cards from the last full list, applying the active
## filter tab and the search box; the tab labels carry their live counts.
func _render_rooms() -> void:
	if room_list == null:
		return
	for c in room_list.get_children():
		room_list.remove_child(c)
		c.queue_free()
	var q := room_query.strip_edges().to_lower()
	var waiting := 0
	var watchable := 0
	var shown := 0
	for r in _rooms_all:
		var st := String(r.get("state", "WAITING"))
		var watchers := int(r.get("spectators", 0))
		var can_watch := watchers < OnlineLobby.MAX_SPECTATORS
		if st == "WAITING":
			waiting += 1
		if can_watch:
			watchable += 1
		if room_filter == "WAITING" and st != "WAITING":
			continue
		if room_filter == "WATCH" and not can_watch:
			continue
		if not q.is_empty():
			var mi := clampi(int(r.get("map", 0)), 0, MAPS.size() - 1)
			var nm := String(r.get("name", "")).to_lower()
			var mp := String(MAPS[mi]["name"]).to_lower()
			if not nm.contains(q) and not mp.contains(q):
				continue
		room_list.add_child(_room_card(r))
		shown += 1
	if room_empty:
		room_empty.visible = shown == 0
		if _rooms_all.is_empty():
			room_empty.text = "Belum ada room di jaringan ini.\n" + \
				"Buat room, atau gabung pakai kode temanmu."
		else:
			room_empty.text = "Tidak ada room yang cocok dengan filter atau pencarianmu."
	var counts := {"ALL": _rooms_all.size(), "WAITING": waiting, "WATCH": watchable}
	for e in _tab_buttons:
		var b: Button = e["btn"]
		b.text = "%s (%d)" % [String(e["label"]), int(counts[String(e["id"])])]


## A filter tab was pressed: repaint the tabs and re-filter the list.
func _set_room_filter(id: String) -> void:
	room_filter = id
	_style_tabs()
	_render_rooms()


## The search box changed: re-filter by room name / map name.
func _set_room_query(q: String) -> void:
	room_query = q
	_render_rooms()


## Active tab = the design's filled chip; the others are plain text.
func _style_tabs() -> void:
	for e in _tab_buttons:
		var b: Button = e["btn"]
		if String(e["id"]) == room_filter:
			b.add_theme_stylebox_override("normal",
				_panel(Color(0.13, 0.17, 0.30), 8, Color(0.36, 0.46, 0.72), 1))
			b.add_theme_stylebox_override("hover",
				_panel(Color(0.16, 0.21, 0.36), 8, Color(0.42, 0.52, 0.78), 1))
			b.add_theme_color_override("font_color", Color.WHITE)
		else:
			# inactive tabs stay opaque too: solid chip, never see-through
			b.add_theme_stylebox_override("normal",
				_panel(Color(0.07, 0.09, 0.19), 8, Color(0.22, 0.28, 0.44), 1))
			b.add_theme_stylebox_override("hover",
				_panel(Color(0.12, 0.15, 0.28), 8, Color(0.36, 0.44, 0.66), 1))
			b.add_theme_color_override("font_color", Color(0.66, 0.71, 0.84))


## Display name for a room that did not advertise one.
func default_room_name(map_idx: int) -> String:
	return "%s DUEL" % String(MAPS[clampi(map_idx, 0, MAPS.size() - 1)]["name"])


## Title Case for display, like the design's room list: an ALL-CAPS word is
## folded to "Word", a word that already has lowercase keeps its shape and
## only gets its first letter raised.  Digits and codes pass through.
func _title_case(s: String) -> String:
	var out := ""
	var i := 0
	var n := s.length()
	while i < n:
		var ch := s[i]
		var alpha := (ch >= "a" and ch <= "z") or (ch >= "A" and ch <= "Z")
		if not alpha:
			out += ch
			i += 1
			continue
		var j := i
		while j < n:
			var cj := s[j]
			if not ((cj >= "a" and cj <= "z") or (cj >= "A" and cj <= "Z")):
				break
			j += 1
		var word := s.substr(i, j - i)
		if word == word.to_upper():
			out += word.substr(0, 1).to_upper() + word.substr(1).to_lower()
		else:
			out += word.substr(0, 1).to_upper() + word.substr(1)
		i = j
	return out


func _room_card(r: Dictionary) -> Control:
	var rcode := String(r.get("code", ""))
	var players := int(r.get("players", 1))
	var watchers := int(r.get("spectators", 0))
	var battling := String(r.get("state", "WAITING")) == "BATTLE"
	var map_idx := clampi(int(r.get("map", 0)), 0, MAPS.size() - 1)
	var priv := String(r.get("type", "PUBLIC")).to_upper() == "PRIVATE"
	var rname := String(r.get("name", "")).strip_edges()
	if rname.is_empty():
		rname = default_room_name(map_idx)
	rname = _title_case(rname)
	var dot_col := Color(0.98, 0.62, 0.17) if battling else Color(0.30, 0.80, 0.45)

	var card := Panel.new()
	card.custom_minimum_size = Vector2(1080, 78)
	card.size = Vector2(1080, 78)
	card.add_theme_stylebox_override("panel",
		_panel(Color(0.07, 0.10, 0.20), 10, Color(0.24, 0.30, 0.48), 1))

	# map preview: the actual battlefield backdrop this room will fight on
	var frame := Panel.new()
	frame.position = Vector2(12, 10)
	frame.size = Vector2(94, 56)
	frame.add_theme_stylebox_override("panel",
		_panel(Color(0, 0, 0, 0), 8, Color(0.30, 0.36, 0.52), 1))
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(frame)
	var thumb := TextureRect.new()
	thumb.name = "MapPreview"
	thumb.position = Vector2(13, 11)
	thumb.size = Vector2(92, 54)
	thumb.texture = load(String(MAPS[map_idx]["tex"])) as Texture2D
	thumb.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	thumb.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	thumb.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	thumb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(thumb)

	var nm := _label(rname, Vector2(117, 14), Vector2(330, 26), 18)
	nm.name = "RoomName"
	nm.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	nm.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	nm.add_theme_color_override("font_color", Color.WHITE)
	card.add_child(nm)

	# subtitle reads like the design: map · HP · code
	var room_hp := int(r.get("hp", 0))
	var sub_text := _title_case(String(MAPS[map_idx]["name"]))
	if room_hp > 0:
		sub_text += "  ·  HP %d" % room_hp
	sub_text += "  ·  %s" % rcode
	var sub := _label(sub_text, Vector2(117, 40), Vector2(360, 22), 13)
	sub.name = "RoomMeta"
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	sub.add_theme_color_override("font_color", Color(0.62, 0.68, 0.80))
	card.add_child(sub)

	# private rooms carry a chip by the name (public rooms need no badge)
	var tb := Panel.new()
	tb.name = "TypeBadge"
	tb.position = Vector2(455, 15)
	tb.size = Vector2(74, 24)
	tb.visible = priv
	tb.add_theme_stylebox_override("panel",
		_panel(Color(0.14, 0.10, 0.24), 12, Color(0.86, 0.55, 0.98), 1))
	tb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(tb)
	var tt := _label("PRIVAT" if priv else "PUBLIK", Vector2(0, 2), Vector2(74, 20), 12)
	tt.name = "TypeText"
	tt.visible = priv   # the local flag too, so callers can read it directly
	tt.add_theme_color_override("font_color", Color(0.94, 0.74, 1.0))
	tb.add_child(tt)

	# status: coloured dot + word, as in the design
	var badge := Panel.new()
	badge.name = "StatusBadge"
	badge.position = Vector2(645, 24)
	badge.size = Vector2(130, 30)
	badge.add_theme_stylebox_override("panel", _panel(Color(0, 0, 0, 0), 0))
	badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(badge)
	var dot := Panel.new()
	dot.position = Vector2(2, 11)
	dot.size = Vector2(8, 8)
	dot.add_theme_stylebox_override("panel", _panel(dot_col, 4))
	dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	badge.add_child(dot)
	var bt := _label("Bertanding" if battling else "Menunggu",
		Vector2(16, 3), Vector2(112, 24), 13)
	bt.name = "StatusText"
	bt.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	bt.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	bt.add_theme_color_override("font_color", Color(0.92, 0.94, 0.99))
	badge.add_child(bt)

	var pl := _label("%d / 2" % players, Vector2(780, 18), Vector2(96, 26), 17)
	pl.name = "Players"
	pl.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	pl.add_theme_color_override("font_color", Color.WHITE)
	card.add_child(pl)

	# how many people are watching this room, out of the allowed viewers
	var spec_full := watchers >= OnlineLobby.MAX_SPECTATORS
	var wl := _label("%d/%d menonton" % [watchers, OnlineLobby.MAX_SPECTATORS],
		Vector2(780, 44), Vector2(120, 20), 11)
	wl.name = "Watching"
	wl.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	wl.add_theme_color_override("font_color", Color(1.0, 0.6, 0.4) if spec_full \
		else (Color(1.0, 0.85, 0.35) if watchers > 0 else Color(0.55, 0.60, 0.72)))
	card.add_child(wl)

	# JOIN is only offered while a duel slot is still open (the design hides it)
	var full := players >= 2 or battling
	var act := _btn("JOIN", Vector2(906, 22), Vector2(76, 34), not full, 14)
	act.name = "JoinBtn"
	act.disabled = full
	act.visible = not full
	act.add_theme_stylebox_override("disabled",
		_panel(Color(0.16, 0.17, 0.22), 8, Color(0.28, 0.30, 0.38), 1))
	act.add_theme_color_override("font_disabled_color", Color(0.55, 0.58, 0.66))
	if priv:
		act.pressed.connect(func() -> void: show_pin_prompt(rcode, "PLAY", false, rname))
	else:
		act.pressed.connect(func() -> void: online_join.emit(rcode, ""))
	card.add_child(act)

	# viewers never take a duel slot: waiting rooms get JOIN + TONTON side by
	# side, a running duel gets the wide TONTON button (text, no eye glyph)
	var spec := _btn("TONTON",
		Vector2(990, 22) if not full else Vector2(933, 22),
		Vector2(76, 34) if not full else Vector2(133, 34), false, 14)
	spec.name = "SpectateBtn"
	spec.disabled = spec_full   # every viewer slot is taken
	spec.tooltip_text = "Tonton duel ini"
	spec.add_theme_stylebox_override("disabled",
		_panel(Color(0.16, 0.17, 0.22), 8, Color(0.28, 0.30, 0.38), 1))
	spec.add_theme_color_override("font_disabled_color", Color(0.55, 0.58, 0.66))
	if priv:
		spec.pressed.connect(func() -> void: show_pin_prompt(rcode, "SPECTATE", false, rname))
	else:
		spec.pressed.connect(func() -> void: online_spectate.emit(rcode, ""))
	card.add_child(spec)
	return card


## The waiting room shown after CREATE/JOIN: big code to share, player
## count, status line, and LEAVE (styled like a lobby room card).
func _build_room_screen() -> void:
	var s := _screen("room")

	# solid navy page + soft red glow, like the reference design
	_solid_page(s)
	_top_glow(s)

	# heading top-left, meta line (net · players · watching) top-right
	var title := _label("WAITING ROOM", Vector2(37, 22), Vector2(500, 38), 32)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	title.add_theme_color_override("font_color", Color(1.0, 0.85, 0.35))
	title.add_theme_color_override("font_outline_color", Color(0.05, 0.06, 0.12))
	title.add_theme_constant_override("outline_size", 8)
	s.add_child(title)
	_meta_row(s, "RoomMeta")

	# ---- two player cards with VS between them (reference geometry)
	for i in 2:
		var c := Panel.new()
		c.position = Vector2(36.0 if i == 0 else 612.0, 99)
		c.size = Vector2(504, 108)
		c.add_theme_stylebox_override("panel",
			_panel(Color(0.06, 0.09, 0.20), 8, Color(0.35, 0.72, 1.0), 2))
		c.mouse_filter = Control.MOUSE_FILTER_IGNORE
		s.add_child(c)

		var tt := _label("PLAYER 1 — HOST (YOU)" if i == 0 else "PLAYER 2",
			Vector2(22, 21), Vector2(455, 16), 14)
		tt.name = "MyTitle" if i == 0 else "OppTitle"
		tt.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		tt.add_theme_color_override("font_color",
			Color(0.45, 0.72, 1.0) if i == 0 else Color(0.62, 0.68, 0.80))
		c.add_child(tt)

		var big := _label("In room" if i == 0 else "Waiting for opponent...",
			Vector2(22, 44), Vector2(455, 32), 20)
		big.name = "RoomMyStatus" if i == 0 else "RoomStatus"
		big.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		big.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		big.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		big.clip_text = true
		big.add_theme_color_override("font_color", Color.WHITE)
		c.add_child(big)

		var sub := _label("Pick your tank after P2 joins" if i == 0
			else "LAN friends can join now.", Vector2(22, 76), Vector2(455, 18), 13)
		sub.name = "RoomMyHint" if i == 0 else "RoomHint"
		sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		sub.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		sub.add_theme_color_override("font_color", Color(0.62, 0.68, 0.80))
		c.add_child(sub)

	var vs := _label("VS", Vector2(540, 133), Vector2(72, 40), 30)
	vs.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	vs.add_theme_color_override("font_color", Color(1.0, 0.62, 0.15))
	vs.add_theme_color_override("font_outline_color", Color(0.05, 0.06, 0.12))
	vs.add_theme_constant_override("outline_size", 6)
	s.add_child(vs)

	# ---- share-code panel: gold block with the room code + COPY CODE
	var panel := Panel.new()
	panel.position = Vector2(117, 250)
	panel.size = Vector2(450, 90)
	panel.add_theme_stylebox_override("panel",
		_panel(Color(0.067, 0.094, 0.188), 10, Color(0.79, 0.59, 0.23), 2))
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	s.add_child(panel)
	_code_panel = panel

	var share := _label("1 · ROOM CODE — to find the room", Vector2(25, 20),
		Vector2(400, 16), 13)
	share.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	share.add_theme_color_override("font_color", Color.WHITE)
	panel.add_child(share)

	var cl := _label("----", Vector2(23, 36), Vector2(300, 44), 38)
	cl.name = "RoomCode"
	cl.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	cl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	cl.add_theme_color_override("font_color", Color(1.0, 0.85, 0.35))
	panel.add_child(cl)

	# COPY CODE: solid yellow with dark text (reference button)
	var copy := _btn("COPY CODE", Vector2(330, 34), Vector2(100, 40), false, 13)
	copy.name = "CopyCodeBtn"
	copy.add_theme_stylebox_override("normal",
		_panel(Color(0.98, 0.83, 0.35), 8, Color(1.0, 0.92, 0.60), 1))
	copy.add_theme_stylebox_override("hover",
		_panel(Color(1.0, 0.89, 0.47), 8, Color(1.0, 0.96, 0.75), 1))
	copy.add_theme_stylebox_override("pressed",
		_panel(Color(0.87, 0.72, 0.26), 8, Color(1.0, 0.92, 0.60), 1))
	copy.add_theme_color_override("font_color", Color(0.12, 0.09, 0.02))
	copy.add_theme_color_override("font_hover_color", Color(0.05, 0.04, 0.01))
	copy.pressed.connect(func() -> void:
		if not _room_code.is_empty():
			DisplayServer.clipboard_set(_room_code)
			copy.text = "COPIED!")
	panel.add_child(copy)

	# ---- PIN panel (private rooms): purple twin of the code panel
	var pin_panel := Panel.new()
	pin_panel.name = "PinPanel"
	pin_panel.position = Vector2(584, 250)
	pin_panel.size = Vector2(450, 90)
	pin_panel.add_theme_stylebox_override("panel",
		_panel(Color(0.067, 0.094, 0.188), 10, Color(0.85, 0.63, 1.0), 2))
	pin_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	s.add_child(pin_panel)
	_pin_panel = pin_panel

	var pin_cap := _label("2 · PIN — to enter (private)", Vector2(25, 20),
		Vector2(400, 16), 13)
	pin_cap.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	pin_cap.add_theme_color_override("font_color", Color.WHITE)
	pin_panel.add_child(pin_cap)

	var pin := _label("", Vector2(23, 36), Vector2(300, 44), 38)
	pin.name = "RoomPin"
	pin.visible = false
	pin.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	pin.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	pin.add_theme_color_override("font_color", Color(0.85, 0.63, 1.0))
	pin_panel.add_child(pin)

	var copy_pin := _btn("COPY PIN", Vector2(330, 34), Vector2(100, 40), false, 13)
	copy_pin.name = "CopyPinBtn"
	copy_pin.add_theme_stylebox_override("normal",
		_panel(Color(0.85, 0.63, 1.0), 8, Color(0.94, 0.82, 1.0), 1))
	copy_pin.add_theme_stylebox_override("hover",
		_panel(Color(0.91, 0.73, 1.0), 8, Color(1.0, 0.92, 1.0), 1))
	copy_pin.add_theme_stylebox_override("pressed",
		_panel(Color(0.74, 0.53, 0.92), 8, Color(0.94, 0.82, 1.0), 1))
	copy_pin.add_theme_color_override("font_color", Color(0.13, 0.06, 0.20))
	copy_pin.add_theme_color_override("font_hover_color", Color(0.07, 0.03, 0.12))
	copy_pin.pressed.connect(func() -> void:
		if not _room_pin.is_empty():
			DisplayServer.clipboard_set(_room_pin)
			copy_pin.text = "COPIED!")
	pin_panel.add_child(copy_pin)

	# ---- COPY INVITE: one tap for the whole invite (code + PIN)
	var invite := _btn("COPY INVITE (CODE + PIN)", Vector2(479, 351),
		Vector2(194, 32), false, 12)
	invite.name = "InviteBtn"
	invite.add_theme_stylebox_override("normal",
		_panel(Color(0.07, 0.08, 0.16), 8, Color(0.55, 0.59, 0.72), 1))
	invite.add_theme_stylebox_override("hover",
		_panel(Color(0.11, 0.13, 0.24), 8, Color(0.72, 0.76, 0.88), 1))
	invite.add_theme_stylebox_override("pressed",
		_panel(Color(0.05, 0.06, 0.12), 8, Color(0.55, 0.59, 0.72), 1))
	invite.add_theme_color_override("font_color", Color.WHITE)
	invite.add_theme_color_override("font_hover_color", Color(1.0, 1.0, 1.0))
	invite.pressed.connect(func() -> void:
		var msg := "Gabung room tank saya! Kode: %s" % _room_code
		if not _room_pin.is_empty():
			msg += "  PIN: %s" % _room_pin
		DisplayServer.clipboard_set(msg)
		invite.text = "COPIED!")
	s.add_child(invite)
	_invite_btn = invite

	# ---- tank strip: every hull in this battle, as thumbnails
	var tanks_lab := _label("TANKS IN THIS BATTLE · %d HP EACH" % create_hp,
		Vector2(36, 430), Vector2(500, 20), 14)
	tanks_lab.name = "RoomTanks"
	tanks_lab.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	tanks_lab.add_theme_color_override("font_color", Color(0.72, 0.78, 0.90))
	s.add_child(tanks_lab)

	for i in TANK_SCENES.size():
		var cell := Panel.new()
		cell.position = Vector2(36.0 + 160.0 * float(i), 449)
		cell.size = Vector2(120, 83)
		cell.add_theme_stylebox_override("panel",
			_panel(Color(0.082, 0.094, 0.157), 6, Color(0.16, 0.20, 0.34), 1))
		cell.mouse_filter = Control.MOUSE_FILTER_IGNORE
		s.add_child(cell)
		var base := String(TANK_SCENES[i]).get_file().get_basename()
		var th := TextureRect.new()
		th.texture = load("res://assets/preview_%s.png" % base) as Texture2D
		if th.texture == null:
			th.texture = load("res://assets/%s.png" % base) as Texture2D
		th.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		th.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		th.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
		th.position = Vector2(6, 6)
		th.size = Vector2(108, 71)
		th.mouse_filter = Control.MOUSE_FILTER_IGNORE
		cell.add_child(th)

	# what happens next, bottom-right like the design
	var flow := _label("Draft starts automatically when your opponent joins.",
		Vector2(476, 594), Vector2(640, 22), 15)
	flow.name = "RoomFlow"
	flow.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	flow.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	flow.add_theme_color_override("font_color", Color(0.72, 0.78, 0.90))
	s.add_child(flow)

	# LEAVE: solid dark red with a red outline (design button)
	var leave := _btn("LEAVE ROOM", Vector2(36, 575), Vector2(196, 52), false, 15)
	leave.add_theme_stylebox_override("normal",
		_panel(Color(0.30, 0.11, 0.13), 8, Color(0.86, 0.36, 0.36), 1))
	leave.add_theme_stylebox_override("hover",
		_panel(Color(0.38, 0.14, 0.16), 8, Color(0.95, 0.45, 0.45), 1))
	leave.add_theme_stylebox_override("pressed",
		_panel(Color(0.24, 0.09, 0.10), 8, Color(0.86, 0.36, 0.36), 1))
	leave.add_theme_color_override("font_color", Color(0.96, 0.55, 0.55))
	leave.add_theme_color_override("font_hover_color", Color(1.0, 0.75, 0.75))
	leave.pressed.connect(func() -> void: room_leave.emit())
	s.add_child(leave)

	_refresh_meta()


## Host/join flow updates (called by main.gd).  `pin`/`room_type` describe
## the room so a private one shows its PIN next to the share code.
## `manual_hint` is set while the internet code still needs a manual port
## forward: it replaces the plain hint and flips the badge to LAN + INTERNET.
func show_room(code: String, lan_only: bool, hosting: bool,
		pin := "", room_type := "PUBLIC", manual_hint := "") -> void:
	show_screen("room")
	_room_code = code
	_room_pin = pin
	_room_is_host = hosting
	var cl := _find_label("room", "RoomCode")
	if cl:
		cl.text = code if not code.is_empty() else "----"
	var copy := _find_btn("room", "CopyCodeBtn")
	if copy:
		copy.text = "COPY CODE"
	var copy_pin := _find_btn("room", "CopyPinBtn")
	if copy_pin:
		copy_pin.text = "COPY PIN"
	if _invite_btn:
		_invite_btn.text = "COPY INVITE (CODE + PIN)"

	# my card (left) vs the opponent card (right): the reference shows the
	# host's own seat as "In room" and the opponent slot as "Waiting..."
	var my_title := _find_label("room", "MyTitle")
	if my_title:
		my_title.text = "PLAYER 1 — HOST (YOU)" if hosting else "PLAYER 2 (YOU)"
	var opp_title := _find_label("room", "OppTitle")
	if opp_title:
		opp_title.text = "PLAYER 2" if hosting else "PLAYER 1 — HOST"

	var base := ""
	if not manual_hint.is_empty():
		base = manual_hint
	elif not hosting:
		base = "Connecting to the room..."
	elif lan_only:
		base = "LAN friends can join now."
	else:
		base = "Internet friends can join with this code."
	if hosting and room_type == "PRIVATE":
		base += " Share the PIN too — it is private."

	var my_st := _find_label("room", "RoomMyStatus")
	var my_hint := _find_label("room", "RoomMyHint")
	var st := _find_label("room", "RoomStatus")
	var hint := _find_label("room", "RoomHint")
	if hosting:
		if my_st:
			my_st.text = "In room"
			my_st.add_theme_color_override("font_color", Color.WHITE)
		if my_hint:
			my_hint.text = "Pick your tank after P2 joins"
		if st:
			st.text = "Waiting for opponent..."
			st.add_theme_color_override("font_color", Color.WHITE)
		if hint:
			hint.text = base
	else:
		if my_st:
			my_st.text = "Joining…"
			my_st.add_theme_color_override("font_color", Color.WHITE)
		if my_hint:
			my_hint.text = base
		if st:
			st.text = "In room"
			st.add_theme_color_override("font_color", Color.WHITE)
		if hint:
			hint.text = "The host is already in this room."

	var pin_lab := _find_label("room", "RoomPin")
	var show_pin := room_type == "PRIVATE" and not pin.is_empty()
	if pin_lab:
		pin_lab.visible = show_pin
		pin_lab.text = pin if show_pin else ""
	if _pin_panel:
		_pin_panel.visible = show_pin
	# public: no PIN panel, so the code panel sits centred on its own
	if _code_panel:
		_code_panel.position.x = 117.0 if show_pin else 351.0

	# top-right meta line: scope, seats, viewers
	_meta_net = "LAN + INTERNET" if not manual_hint.is_empty() \
		else ("LAN ONLY" if lan_only else "ONLINE")
	_meta_net_col = Color(1.0, 0.85, 0.35) if not manual_hint.is_empty() \
		else Color(0.37, 0.70, 0.94)
	_meta_players = "%d / 2 PLAYERS" % (2 if not hosting else 1)
	_meta_viewers = "WATCHING 0 / %d" % OnlineLobby.MAX_SPECTATORS
	_meta_viewers_col = Color(0.62, 0.68, 0.80)
	_refresh_meta()

	var tn := _find_label("room", "RoomTanks")
	if tn:
		tn.text = "TANKS IN THIS BATTLE · %d HP EACH" % create_hp


## Network scope on the meta line (LAN ONLY / ONLINE / LAN + INTERNET).
func set_room_net(text: String) -> void:
	_meta_net = text
	_meta_net_col = Color(1.0, 0.85, 0.35) if text == "LAN + INTERNET" \
		else Color(0.37, 0.70, 0.94)
	_refresh_meta()


## Spectator count on the meta line: "WATCHING n / max".
func set_room_viewers(n: int) -> void:
	_meta_viewers = "WATCHING %d / %d" % [n, OnlineLobby.MAX_SPECTATORS]
	_meta_viewers_col = Color(1.0, 0.6, 0.4) if n >= OnlineLobby.MAX_SPECTATORS \
		else (Color(1.0, 0.85, 0.35) if n > 0 else Color(0.62, 0.68, 0.80))
	_refresh_meta()


## Player count on the meta line (host counts as one).
func set_room_players(n: int) -> void:
	_meta_players = "%d / 2 PLAYERS" % n
	_refresh_meta()


## Status line in the waiting room: a host's statuses describe the opponent
## card ("Opponent joined!", errors), a guest's describe their own seat.
func set_room_status(text: String, ok := true) -> void:
	var st := _find_label("room", "RoomStatus" if _room_is_host else "RoomMyStatus")
	if st:
		st.text = text
		st.add_theme_color_override("font_color",
			Color(0.55, 0.95, 0.60) if ok else Color(1.0, 0.55, 0.45))


## Caption under the status line (same card routing as set_room_status).
func set_room_hint(text: String) -> void:
	var hint := _find_label("room", "RoomHint" if _room_is_host else "RoomMyHint")
	if hint:
		hint.text = text


## Legacy hook kept for tools: the waiting room no longer has a manual
## START BATTLE button - the draft phase starts the match when both
## players are ready, so this is intentionally a no-op.
func set_room_start_visible(_v: bool) -> void:
	pass


# ------------------------------------------- create room / pin / draft

## Dedicated Create Room screen: pick the map, choose Public/Private,
## name the room and (for Private) set the PIN a friend must type.
func _build_create_screen() -> void:
	var s := _screen("createroom")

	var title := _label("CREATE ROOM", Vector2(0, 12), Vector2(1152, 44), 32)
	title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	title.add_theme_color_override("font_color", Color(1.0, 0.85, 0.35))
	title.add_theme_color_override("font_outline_color", Color(0.05, 0.06, 0.12))
	title.add_theme_constant_override("outline_size", 8)
	s.add_child(title)

	# ---- map picker (same live thumbnails as the campaign screen)
	var mlabel := _label("SELECT MAP", Vector2(0, 66), Vector2(1152, 22), 16)
	mlabel.add_theme_color_override("font_color", Color(0.72, 0.78, 0.90))
	mlabel.add_theme_color_override("font_outline_color", Color(0.05, 0.06, 0.12))
	mlabel.add_theme_constant_override("outline_size", 4)
	s.add_child(mlabel)

	create_map_cards.clear()
	var mw := 200.0
	var mgap := 14.0
	var mx0 := (1152.0 - (mw * 5.0 + mgap * 4.0)) * 0.5
	for i in MAPS.size():
		var mc := _map_card(i, Vector2(mx0 + float(i) * (mw + mgap), 94.0),
			Vector2(mw, 104.0), create_map_cards)
		s.add_child(mc)

	# ---- room type: Public (anyone on the list can walk in) vs Private
	var tlabel := _label("ROOM TYPE", Vector2(60, 214), Vector2(480, 22), 16)
	tlabel.add_theme_color_override("font_color", Color(0.72, 0.78, 0.90))
	tlabel.add_theme_color_override("font_outline_color", Color(0.05, 0.06, 0.12))
	tlabel.add_theme_constant_override("outline_size", 4)
	s.add_child(tlabel)

	create_type_btns.clear()
	var pub := _btn("PUBLIC", Vector2(130, 244), Vector2(160, 46), true, 18)
	pub.pressed.connect(func() -> void: _set_room_type("PUBLIC"))
	s.add_child(pub)
	create_type_btns["PUBLIC"] = pub
	var prv := _btn("PRIVATE", Vector2(310, 244), Vector2(160, 46), false, 18)
	prv.pressed.connect(func() -> void: _set_room_type("PRIVATE"))
	s.add_child(prv)
	create_type_btns["PRIVATE"] = prv

	# ---- match HP: every tank in this duel starts with this much
	var hlabel := _label("MATCH HP", Vector2(612, 214), Vector2(480, 22), 16)
	hlabel.add_theme_color_override("font_color", Color(0.72, 0.78, 0.90))
	hlabel.add_theme_color_override("font_outline_color", Color(0.05, 0.06, 0.12))
	hlabel.add_theme_constant_override("outline_size", 4)
	s.add_child(hlabel)
	create_hp_btns.clear()
	for i in HP_CHOICES.size():
		var hv: int = HP_CHOICES[i]
		var hb := _btn(str(hv), Vector2(658.0 + float(i) * 134.0, 244), Vector2(120, 46), false, 18)
		hb.pressed.connect(func() -> void: _set_room_hp(hv))
		s.add_child(hb)
		create_hp_btns[hv] = hb
	_set_room_hp(create_hp)

	# ---- room name
	var nlabel := _label("ROOM NAME", Vector2(0, 306), Vector2(1152, 22), 16)
	nlabel.add_theme_color_override("font_color", Color(0.72, 0.78, 0.90))
	nlabel.add_theme_color_override("font_outline_color", Color(0.05, 0.06, 0.12))
	nlabel.add_theme_constant_override("outline_size", 4)
	s.add_child(nlabel)

	create_name = LineEdit.new()
	create_name.name = "RoomNameInput"
	create_name.position = Vector2(326, 334)
	create_name.size = Vector2(500, 44)
	create_name.placeholder_text = "ALPINE VALLEY DUEL"
	create_name.max_length = 24
	create_name.alignment = HORIZONTAL_ALIGNMENT_CENTER
	create_name.add_theme_font_size_override("font_size", 18)
	create_name.add_theme_color_override("font_placeholder_color", Color(0.45, 0.50, 0.62))
	create_name.add_theme_stylebox_override("normal",
		_panel(Color(0.06, 0.08, 0.16), 8, Color(0.30, 0.36, 0.52), 1))
	create_name.add_theme_stylebox_override("focus",
		_panel(Color(0.09, 0.12, 0.24), 8, Color(0.85, 0.70, 0.30), 2))
	s.add_child(create_name)

	# ---- PIN row: only shown for PRIVATE rooms
	create_pin_row = Control.new()
	create_pin_row.position = Vector2(176, 394)
	create_pin_row.size = Vector2(800, 46)
	create_pin_row.visible = false
	s.add_child(create_pin_row)

	var plabel := _label("ROOM PIN", Vector2(0, 8), Vector2(140, 30), 16)
	plabel.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	plabel.add_theme_color_override("font_color", Color(0.86, 0.55, 0.98))
	create_pin_row.add_child(plabel)

	create_pin = LineEdit.new()
	create_pin.name = "RoomPinInput"
	create_pin.position = Vector2(150, 0)
	create_pin.size = Vector2(240, 46)
	create_pin.placeholder_text = "XXXXXX"
	create_pin.max_length = 8
	create_pin.alignment = HORIZONTAL_ALIGNMENT_CENTER
	create_pin.add_theme_font_size_override("font_size", 19)
	create_pin.add_theme_stylebox_override("normal",
		_panel(Color(0.06, 0.08, 0.16), 8, Color(0.30, 0.36, 0.52), 1))
	create_pin.add_theme_stylebox_override("focus",
		_panel(Color(0.09, 0.12, 0.24), 8, Color(0.86, 0.55, 0.98), 2))
	create_pin_row.add_child(create_pin)

	var gen := _btn("GENERATE", Vector2(404, 0), Vector2(150, 46), false, 16)
	gen.pressed.connect(func() -> void:
		create_pin.text = OnlineLobby.random_pin())
	create_pin_row.add_child(gen)

	var phint := _label("Friends must type this PIN to join",
		Vector2(566, 10), Vector2(240, 26), 13)
	phint.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	phint.add_theme_color_override("font_color", Color(0.62, 0.68, 0.80))
	create_pin_row.add_child(phint)

	create_error = _label("", Vector2(0, 450), Vector2(1152, 26), 15)
	create_error.name = "CreateError"
	create_error.add_theme_color_override("font_color", Color(1.0, 0.55, 0.45))
	s.add_child(create_error)

	var create := _btn("CREATE ROOM", Vector2(416, 492), Vector2(320, 56), true, 22)
	create.name = "CreateConfirm"
	create.pressed.connect(_on_create_confirm)
	s.add_child(create)

	var back := _btn("BACK", Vector2(416, 562), Vector2(320, 46), false, 18)
	back.pressed.connect(func() -> void: show_screen("online"))
	s.add_child(back)


## Entry point for the online screen's CREATE ROOM button: refresh the
## defaults (name follows the map, PIN exists) and show the screen.
func show_create_screen() -> void:
	if create_name and create_name.text.strip_edges().is_empty():
		create_name.text = default_room_name(selected_map)
	if create_pin and OnlineLobby.normalize_pin(create_pin.text).is_empty():
		create_pin.text = OnlineLobby.random_pin()
	if create_error:
		create_error.text = ""
	_set_room_type(create_type)
	show_screen("createroom")


## HP picker: gold on the chosen value, navy on the others.
func _set_room_hp(v: int) -> void:
	create_hp = v if HP_CHOICES.has(v) else HP_CHOICES[0]
	for k in create_hp_btns:
		var b := create_hp_btns[k] as Button
		if int(k) == create_hp:
			b.add_theme_stylebox_override("normal",
				_panel(Color(0.75, 0.55, 0.16), 10, Color(1.0, 0.9, 0.55), 2))
			b.add_theme_stylebox_override("hover",
				_panel(Color(0.87, 0.66, 0.22), 10, Color(1.0, 0.95, 0.70), 2))
			b.add_theme_stylebox_override("pressed",
				_panel(Color(0.60, 0.44, 0.12), 10, Color(1.0, 0.9, 0.55), 2))
			b.add_theme_color_override("font_color", Color.WHITE)
		else:
			b.add_theme_stylebox_override("normal",
				_panel(Color(0.13, 0.17, 0.30), 8, Color(0.30, 0.36, 0.52), 1))
			b.add_theme_stylebox_override("hover",
				_panel(Color(0.19, 0.24, 0.40), 8, Color(0.42, 0.50, 0.70), 1))
			b.add_theme_stylebox_override("pressed",
				_panel(Color(0.26, 0.32, 0.52), 8))
			b.add_theme_color_override("font_color", Color(0.88, 0.91, 0.98))


## Toggle the Public/Private pair and reveal the PIN row for Private.
func _set_room_type(t: String) -> void:
	create_type = "PRIVATE" if t == "PRIVATE" else "PUBLIC"
	for k in create_type_btns:
		var b := create_type_btns[k] as Button
		var on := String(k) == create_type
		if on:
			b.add_theme_stylebox_override("normal",
				_panel(Color(0.75, 0.55, 0.16), 10, Color(1.0, 0.9, 0.55), 2))
			b.add_theme_stylebox_override("hover",
				_panel(Color(0.87, 0.66, 0.22), 10, Color(1.0, 0.95, 0.70), 2))
			b.add_theme_stylebox_override("pressed",
				_panel(Color(0.60, 0.44, 0.12), 10, Color(1.0, 0.9, 0.55), 2))
			b.add_theme_color_override("font_color", Color.WHITE)
		else:
			b.add_theme_stylebox_override("normal",
				_panel(Color(0.13, 0.17, 0.30), 8, Color(0.30, 0.36, 0.52), 1))
			b.add_theme_stylebox_override("hover",
				_panel(Color(0.19, 0.24, 0.40), 8, Color(0.42, 0.50, 0.70), 1))
			b.add_theme_stylebox_override("pressed",
				_panel(Color(0.26, 0.32, 0.52), 8))
			b.add_theme_color_override("font_color", Color(0.88, 0.91, 0.98))
	if create_pin_row:
		create_pin_row.visible = create_type == "PRIVATE"
	if create_error:
		create_error.text = ""


## CREATE pressed: hand main.gd {map, type, name, pin} to open the room.
func _on_create_confirm() -> void:
	var pin := OnlineLobby.normalize_pin(create_pin.text) if create_pin else ""
	if create_type == "PRIVATE" and pin.is_empty():
		create_error.text = "A private room needs a PIN — press GENERATE."
		return
	create_error.text = ""
	online_create.emit({
		"map": selected_map,
		"type": create_type,
		"name": create_name.text if create_name else "",
		"pin": pin,
		"hp": create_hp,
	})


# ------------------------------------------------------------ PIN prompt

## Private-room gate.  Shown before connecting (JOIN/SPECTATE from the
## list) or right after connecting when the host demands the PIN (the
## connection stays open and room_pin_submit re-authenticates).
func _build_pin_screen() -> void:
	var s := _screen("pin")

	var title := _label("PRIVATE ROOM", Vector2(0, 92), Vector2(1152, 46), 34)
	title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	title.add_theme_color_override("font_color", Color(0.86, 0.55, 0.98))
	title.add_theme_color_override("font_outline_color", Color(0.05, 0.06, 0.12))
	title.add_theme_constant_override("outline_size", 8)
	s.add_child(title)

	pin_room = _label("", Vector2(0, 156), Vector2(1152, 30), 20)
	pin_room.name = "PinRoom"
	pin_room.add_theme_color_override("font_color", Color.WHITE)
	s.add_child(pin_room)

	pin_action_label = _label("", Vector2(0, 194), Vector2(1152, 26), 16)
	pin_action_label.name = "PinAction"
	pin_action_label.add_theme_color_override("font_color", Color(0.72, 0.78, 0.90))
	s.add_child(pin_action_label)

	var box := Panel.new()
	box.position = Vector2(326, 248)
	box.size = Vector2(500, 124)
	box.add_theme_stylebox_override("panel",
		_panel(Color(0.10, 0.14, 0.28, 0.96), 12, Color(0.86, 0.55, 0.98), 2))
	s.add_child(box)

	pin_input = LineEdit.new()
	pin_input.name = "PinInput"
	pin_input.position = Vector2(30, 22)
	pin_input.size = Vector2(440, 48)
	pin_input.placeholder_text = "ROOM PIN  —  XXXXXX"
	pin_input.max_length = 8
	pin_input.alignment = HORIZONTAL_ALIGNMENT_CENTER
	pin_input.add_theme_font_size_override("font_size", 21)
	pin_input.add_theme_color_override("font_placeholder_color", Color(0.45, 0.50, 0.62))
	pin_input.add_theme_stylebox_override("normal",
		_panel(Color(0.06, 0.08, 0.16), 8, Color(0.30, 0.36, 0.52), 1))
	pin_input.add_theme_stylebox_override("focus",
		_panel(Color(0.09, 0.12, 0.24), 8, Color(0.86, 0.55, 0.98), 2))
	box.add_child(pin_input)
	pin_input.text_submitted.connect(func(_t: String) -> void: _on_pin_confirm())

	pin_error = _label("", Vector2(30, 82), Vector2(440, 30), 15)
	pin_error.name = "PinError"
	pin_error.add_theme_color_override("font_color", Color(1.0, 0.55, 0.45))
	box.add_child(pin_error)

	var ok := _btn("CONFIRM", Vector2(326, 396), Vector2(240, 52), true, 20)
	ok.pressed.connect(_on_pin_confirm)
	s.add_child(ok)

	var cancel := _btn("CANCEL", Vector2(586, 396), Vector2(240, 52), false, 20)
	cancel.pressed.connect(func() -> void: room_pin_cancel.emit())
	s.add_child(cancel)

	var where := _label("The PIN is shown in the host's waiting room.",
		Vector2(0, 466), Vector2(1152, 26), 14)
	where.add_theme_color_override("font_color", Color(0.62, 0.68, 0.80))
	s.add_child(where)


## Open the PIN gate for one room/action.
func show_pin_prompt(code: String, intent: String, connected: bool, room_label := "") -> void:
	pin_code = code
	pin_intent = "SPECTATE" if intent == "SPECTATE" else "PLAY"
	pin_connected = connected
	if pin_input:
		pin_input.text = ""
	if pin_error:
		pin_error.text = ""
	if pin_room:
		if room_label.is_empty():
			pin_room.text = "PRIVATE ROOM"
		elif code.is_empty():
			pin_room.text = room_label
		else:
			pin_room.text = "%s  ·  %s" % [room_label, code]
	if pin_action_label:
		pin_action_label.text = ("JOINING AS SPECTATOR" if pin_intent == "SPECTATE" \
			else "JOINING AS PLAYER") + ("  —  enter the PIN to continue" if connected else "")
	show_screen("pin")
	if pin_input:
		pin_input.grab_focus()


func set_pin_error(text: String) -> void:
	if pin_error:
		pin_error.text = text


func _on_pin_confirm() -> void:
	var pin := OnlineLobby.normalize_pin(pin_input.text) if pin_input else ""
	if pin.is_empty():
		set_pin_error("Enter the room PIN first.")
		return
	if pin_connected:
		room_pin_submit.emit(pin)
	elif pin_intent == "SPECTATE":
		online_spectate.emit(pin_code, pin)
	else:
		online_join.emit(pin_code, pin)


# ------------------------------------------------------------- draft phase

## Tank-draft screen shown once both players are in the room: turn-based
## pick (host first), a picked tank locks for BOTH players, then READY.
## main.gd owns the rules; this screen only renders and emits intents.
func _build_draft_screen() -> void:
	var s := _screen("draft")

	# solid navy page + soft red glow, like the reference design
	_solid_page(s)
	_top_glow(s)

	# heading top-left, meta line top-right (same row as the waiting room)
	var title := _label("DRAFT — CHOOSE YOUR TANK", Vector2(37, 22),
		Vector2(760, 38), 32)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	title.add_theme_color_override("font_color", Color(1.0, 0.85, 0.35))
	title.add_theme_color_override("font_outline_color", Color(0.05, 0.06, 0.12))
	title.add_theme_constant_override("outline_size", 8)
	s.add_child(title)
	_meta_row(s, "DraftMeta")

	# instruction line: sits where the design puts its hint (under the cards)
	draft_turn_label = _label("", Vector2(0, 484), Vector2(1152, 26), 15)
	draft_turn_label.name = "DraftTurn"
	draft_turn_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	draft_turn_label.add_theme_color_override("font_color", Color(0.72, 0.78, 0.90))
	s.add_child(draft_turn_label)

	# two player cards: seat title, big tank line, ready text, tank preview
	draft_slots.clear()
	for seat in 2:
		var x := 36.0 if seat == 0 else 614.0
		var w := 503.0 if seat == 0 else 502.0
		var slot_col := Color(0.35, 0.72, 1.0) if seat == 0 else Color(0.30, 0.85, 0.45)
		var panel := Panel.new()
		panel.position = Vector2(x, 107)
		panel.size = Vector2(w, 100)
		panel.add_theme_stylebox_override("panel",
			_panel(Color(0.06, 0.09, 0.20), 8, slot_col, 2))
		panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
		s.add_child(panel)

		var tt := _label("PLAYER 1 — HOST" if seat == 0 else "PLAYER 2",
			Vector2(24, 16), Vector2(330, 18), 15)
		tt.name = "Title"
		tt.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		tt.add_theme_color_override("font_color", slot_col)
		panel.add_child(tt)

		var pk := _label("Choosing…", Vector2(24, 40), Vector2(330, 30), 20)
		pk.name = "Pick"
		pk.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		pk.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		pk.add_theme_color_override("font_color", Color.WHITE)
		panel.add_child(pk)

		var badge := Panel.new()
		badge.name = "Badge"
		badge.position = Vector2(24, 76)
		badge.size = Vector2(160, 20)
		badge.add_theme_stylebox_override("panel", _panel(Color(0, 0, 0, 0), 0))
		badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
		panel.add_child(badge)
		var bt := _label("NOT READY", Vector2(0, 0), Vector2(160, 20), 13)
		bt.name = "BadgeText"
		bt.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		bt.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		bt.add_theme_color_override("font_color", Color(0.62, 0.68, 0.80))
		badge.add_child(bt)

		var prev := TextureRect.new()
		prev.name = "Preview"
		prev.position = Vector2(363, 6)
		prev.size = Vector2(128, 88)
		prev.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		prev.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		prev.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
		prev.mouse_filter = Control.MOUSE_FILTER_IGNORE
		panel.add_child(prev)
		draft_slots.append(panel)

	var vs := _label("VS", Vector2(540, 118), Vector2(72, 40), 26)
	vs.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	vs.add_theme_color_override("font_color", Color(1.0, 0.62, 0.15))
	vs.add_theme_color_override("font_outline_color", Color(0.05, 0.06, 0.12))
	vs.add_theme_constant_override("outline_size", 6)
	s.add_child(vs)

	var slabel := _label("SELECT YOUR TANK", Vector2(0, 256), Vector2(1152, 26), 16)
	slabel.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	slabel.add_theme_color_override("font_color", Color.WHITE)
	s.add_child(slabel)
	draft_hp_label = slabel
	set_draft_hp(create_hp)

	# tank cards: the design's row - seven equal cards margin to margin
	draft_cards.clear()
	var n := TANK_SCENES.size()
	var gap := 12.0
	var cw := (1080.0 - gap * float(n - 1)) / float(n)
	for i in n:
		var idx := i   # per-iteration copy for the closure below
		var card := _tank_card(idx, Vector2(36.0 + float(idx) * (cw + gap), 291.0),
			Vector2(cw, 144.0), draft_cards, func() -> void: select_draft(idx), false)
		s.add_child(card)

	# error / note line above the instruction (only shown when there is one)
	draft_note_label = _label("", Vector2(0, 452), Vector2(1152, 22), 14)
	draft_note_label.name = "DraftNote"
	draft_note_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	draft_note_label.add_theme_color_override("font_color", Color(1.0, 0.72, 0.45))
	s.add_child(draft_note_label)

	# READY: big green block bottom-right (design), LEAVE ROOM bottom-left
	draft_ready_btn = _btn("READY", Vector2(814, 552), Vector2(302, 52), false, 20)
	draft_ready_btn.name = "DraftReady"
	draft_ready_btn.disabled = true
	draft_ready_btn.add_theme_stylebox_override("normal",
		_panel(Color(0.30, 0.82, 0.45), 10, Color(0.55, 0.95, 0.65), 1))
	draft_ready_btn.add_theme_stylebox_override("hover",
		_panel(Color(0.36, 0.88, 0.51), 10, Color(0.70, 1.0, 0.78), 1))
	draft_ready_btn.add_theme_stylebox_override("pressed",
		_panel(Color(0.24, 0.70, 0.37), 10, Color(0.55, 0.95, 0.65), 1))
	draft_ready_btn.add_theme_stylebox_override("disabled",
		_panel(Color(0.14, 0.24, 0.18), 10, Color(0.30, 0.42, 0.34), 1))
	draft_ready_btn.add_theme_color_override("font_color", Color(0.03, 0.17, 0.07))
	draft_ready_btn.add_theme_color_override("font_hover_color", Color(0.02, 0.12, 0.05))
	draft_ready_btn.add_theme_color_override("font_pressed_color", Color(0.03, 0.17, 0.07))
	draft_ready_btn.add_theme_color_override("font_disabled_color", Color(0.50, 0.60, 0.54))
	draft_ready_btn.pressed.connect(_on_ready_pressed)
	s.add_child(draft_ready_btn)

	var leave := _btn("LEAVE ROOM", Vector2(36, 556), Vector2(200, 46), false, 15)
	leave.add_theme_stylebox_override("normal",
		_panel(Color(0.30, 0.11, 0.13), 8, Color(0.86, 0.36, 0.36), 1))
	leave.add_theme_stylebox_override("hover",
		_panel(Color(0.38, 0.14, 0.16), 8, Color(0.95, 0.45, 0.45), 1))
	leave.add_theme_stylebox_override("pressed",
		_panel(Color(0.24, 0.09, 0.10), 8, Color(0.86, 0.36, 0.36), 1))
	leave.add_theme_color_override("font_color", Color(0.96, 0.55, 0.55))
	leave.add_theme_color_override("font_hover_color", Color(1.0, 0.75, 0.75))
	leave.pressed.connect(func() -> void: room_leave.emit())
	s.add_child(leave)

	_refresh_meta()
	_refresh_draft()


## A draft card was clicked: ask main.gd for this tank (it validates turn
## and duplicates on the host before broadcasting the new state).
func select_draft(idx: int) -> void:
	draft_pick.emit(idx)


func _on_ready_pressed() -> void:
	if draft_my_seat < 0 or draft_my_seat > 1:
		return
	if String(draft_picks[draft_my_seat]).is_empty():
		if draft_note_label:
			draft_note_label.text = "Lock a tank before you're ready."
			draft_note_label.visible = true
		return
	draft_ready.emit(not bool(draft_ready_flags[draft_my_seat]))


## The room's HP (host's pick) shown above the tank cards.
func set_draft_hp(hp: int) -> void:
	if draft_hp_label:
		draft_hp_label.text = "SELECT YOUR TANK   ·   EVERY TANK STARTS WITH %d HP" % hp
	# the waiting room strip carries the same number
	var tn := _find_label("room", "RoomTanks")
	if tn:
		tn.text = "TANKS IN THIS BATTLE · %d HP EACH" % hp


## Push the authoritative draft state (from main.gd) into this screen.
func set_draft(picks: Array, ready: Array, turn: int, my_seat: int, note: String) -> void:
	draft_picks = [
		String(picks[0]) if picks.size() > 0 else "",
		String(picks[1]) if picks.size() > 1 else "",
	]
	draft_ready_flags = [
		bool(ready[0]) if ready.size() > 0 else false,
		bool(ready[1]) if ready.size() > 1 else false,
	]
	draft_turn = turn
	draft_my_seat = my_seat
	draft_note = note
	# a draft only exists once both seats are filled
	_meta_players = "2 / 2 PLAYERS"
	_refresh_meta()
	show_screen("draft")
	_refresh_draft()


## Restyle the two slots, the turn banner, the note and every tank card
## from the cached draft state.
func _refresh_draft() -> void:
	if draft_turn_label:
		draft_turn_label.text = _draft_banner()
	if draft_note_label:
		draft_note_label.text = draft_note
		draft_note_label.visible = not draft_note.is_empty()

	for seat in 2:
		if seat >= draft_slots.size():
			break
		var panel := draft_slots[seat] as Panel
		var scene := String(draft_picks[seat])
		var picked := not scene.is_empty()
		var slot_col := Color(0.35, 0.72, 1.0) if seat == 0 else Color(0.30, 0.85, 0.45)
		var title := panel.get_node_or_null("Title") as Label
		if title:
			var t := "PLAYER 1 — HOST" if seat == 0 else "PLAYER 2"
			if seat == draft_my_seat:
				t += " (YOU)"
			title.text = t
			# seat colour always, like the design's blue / green cards
			title.add_theme_color_override("font_color", slot_col)
		var pk := panel.get_node_or_null("Pick") as Label
		if pk:
			pk.text = String(_tank_meta(scene)["name"]) if picked else "Choosing…"
			pk.add_theme_color_override("font_color", Color.WHITE)
		var badge := panel.get_node_or_null("Badge") as Panel
		var bt := panel.get_node_or_null("BadgeText") as Label
		if badge and bt:
			var r := bool(draft_ready_flags[seat])
			var col := Color(0.55, 0.95, 0.60) if r else Color(0.62, 0.68, 0.80)
			bt.text = "READY" if r else "NOT READY"
			bt.add_theme_color_override("font_color", col)
			# plain status word, no chip (reference shows bare text)
			badge.add_theme_stylebox_override("panel", _panel(Color(0, 0, 0, 0), 0))
		var prev := panel.get_node_or_null("Preview") as TextureRect
		if prev:
			prev.texture = load("res://assets/preview_%s.png" % scene.get_file().get_basename()) \
				if picked else null

	_refresh_draft_cards()
	if draft_ready_btn:
		var my := draft_my_seat
		var can := my >= 0 and my <= 1 and not String(draft_picks[my]).is_empty()
		draft_ready_btn.disabled = not can
		draft_ready_btn.text = "UNREADY" if (can and bool(draft_ready_flags[my])) else "READY"


## One-line instruction for the current draft moment.
func _draft_banner() -> String:
	if draft_my_seat < 0 or draft_my_seat > 1:
		return "SPECTATING — waiting for the battle to start"
	var my := draft_my_seat
	var my_pick := String(draft_picks[my])
	if my_pick.is_empty():
		return "PICK YOUR TANK — click any tank below"
	if not bool(draft_ready_flags[my]):
		return "TANK SELECTED — you can still change it. The battle starts when both players are ready."
	if not bool(draft_ready_flags[1 - my]):
		return "YOU'RE READY — waiting for your opponent (pick another tank to cancel READY)"
	return "BOTH READY — starting the battle!"


## Restyle the draft tank cards: free pick - every tank is clickable at any time,
## except the one the OTHER player is currently using.
func _refresh_draft_cards() -> void:
	var my := draft_my_seat
	for c in draft_cards:
		var b := c as Button
		var idx := int(b.get_meta("card_index"))
		var scene := String(TANK_SCENES[idx])
		var owner := -1
		for seat in 2:
			if String(draft_picks[seat]) == scene:
				owner = seat
		var mine := owner == my and my >= 0
		var locked := owner >= 0   # held by somebody (shown with a P1 / P2 / YOU tag)
		var taken := locked and not mine   # held by the opponent: not selectable
		var enabled := my >= 0 and my <= 1 and not taken
		b.disabled = not enabled

		var bd: Color
		var bg: Color
		if mine:
			bd = Color(1.0, 0.85, 0.35)
			bg = Color(0.14, 0.15, 0.20, 0.96)
		elif owner == 0:
			bd = Color(0.45, 0.75, 1.0)
			bg = Color(0.05, 0.07, 0.14, 0.92)
		elif owner == 1:
			bd = Color(0.45, 0.95, 0.55)
			bg = Color(0.05, 0.07, 0.14, 0.92)
		elif enabled:
			# plain open card: neutral dark border, like the reference
			# (only the picked card wears gold; hover still lifts the bg)
			bd = Color(0.26, 0.31, 0.46)
			bg = Color(0.09, 0.11, 0.19)
		else:
			bd = Color(0.26, 0.31, 0.46)
			bg = Color(0.05, 0.07, 0.14, 0.92)
		var bw := 3 if mine else 1
		b.add_theme_stylebox_override("normal", _panel(bg, 8, bd, bw))
		b.add_theme_stylebox_override("hover", _panel(bg.lightened(0.05), 8, bd, bw))
		b.add_theme_stylebox_override("pressed", _panel(bg.lightened(0.10), 8, bd, bw))
		b.add_theme_stylebox_override("focus", _panel(bg, 8, bd, bw))
		b.add_theme_stylebox_override("disabled",
			_panel(Color(0.04, 0.05, 0.10, 0.85), 8, bd, 1))
		var nm := b.get_node_or_null("Name") as Label
		if nm:
			nm.add_theme_color_override("font_color",
				Color(1.0, 0.85, 0.35) if mine else \
				(Color(0.55, 0.60, 0.72) if locked else Color(0.85, 0.89, 0.97)))
		var lock := b.get_node_or_null("Lock") as Label
		if lock:
			lock.visible = locked
			if locked:
				lock.text = "YOU" if mine else ("P1" if owner == 0 else "P2")
				lock.add_theme_color_override("font_color", bd)


## Display name / HP of a tank scene, cached (the draft asks often).
func _tank_meta(scene_path: String) -> Dictionary:
	if scene_path.is_empty():
		return {"name": "No tank yet", "hp": 0}
	if not _tank_meta_cache.has(scene_path):
		var d := {"name": scene_path.get_file().get_basename(), "hp": 0}
		var ps := load(scene_path) as PackedScene
		if ps:
			var m := ps.instantiate() as Tank
			if m:
				d = {"name": m.display_name, "hp": int(m.max_hp)}
				m.free()
		_tank_meta_cache[scene_path] = d
	return _tank_meta_cache[scene_path]


# ------------------------------------------------------- roguelite upgrade

func _build_upgrade_screen() -> void:
	var s := _screen("upgrade")

	var title := _label("CHOOSE AN UPGRADE", Vector2(0, 56), Vector2(1152, 52), 36)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_color_override("font_color", Color(1.0, 0.85, 0.35))
	title.add_theme_color_override("font_outline_color", Color(0.05, 0.06, 0.12))
	title.add_theme_constant_override("outline_size", 8)
	s.add_child(title)

	var sub := _label("BATTLE CLEARED!", Vector2(0, 114), Vector2(1152, 26), 17)
	sub.name = "UpSub"
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub.add_theme_color_override("font_color", Color(0.72, 0.78, 0.90))
	s.add_child(sub)

	up_name_labels.clear()
	up_desc_labels.clear()
	up_btns.clear()
	for i in 3:
		var x := 104.0 + float(i) * 322.0
		var card := Panel.new()
		card.position = Vector2(x, 170)
		card.size = Vector2(300, 300)
		card.add_theme_stylebox_override("panel",
			_panel(Color(0.04, 0.06, 0.13, 0.94), 10, Color(0.85, 0.70, 0.25), 2))
		s.add_child(card)

		var nm := _label("", Vector2(16, 28), Vector2(268, 60), 22)
		nm.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		nm.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		nm.add_theme_color_override("font_color", Color(1.0, 0.85, 0.35))
		card.add_child(nm)
		up_name_labels.append(nm)

		var ds := _label("", Vector2(20, 104), Vector2(260, 110), 16)
		ds.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		ds.vertical_alignment = VERTICAL_ALIGNMENT_TOP
		ds.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		ds.add_theme_color_override("font_color", Color(0.85, 0.89, 0.97))
		card.add_child(ds)
		up_desc_labels.append(ds)

		var pick := _btn("PICK", Vector2(x + 20, 396), Vector2(260, 54), false, 20)
		var idx := i
		pick.pressed.connect(func() -> void: upgrade_pick.emit(idx))
		s.add_child(pick)
		up_btns.append(pick)


## Fill the upgrade cards with [{id, name, desc}, ...] and show the screen.
func show_upgrade(picks: Array, battle_n: int) -> void:
	show_screen("upgrade")
	var sub := _find_label("upgrade", "UpSub")
	if sub:
		sub.text = "BATTLE %d CLEARED — CHOOSE ONE" % battle_n
	for i in 3:
		var has := i < picks.size()
		up_name_labels[i].text = String((picks[i] as Dictionary).get("name", "")) if has else ""
		up_desc_labels[i].text = String((picks[i] as Dictionary).get("desc", "")) if has else ""
		up_btns[i].visible = has


## Persist the best run (battles won) shown on the campaign screen.
func record_run(won: int) -> void:
	if won <= best_run:
		return
	best_run = won
	_save_setting("best", won)
	set_campaign_best()


func set_campaign_best() -> void:
	var l := _find_label("campaign", "CampaignBest")
	if l:
		l.text = "BEST RUN: %d battle%s won" % [best_run, "" if best_run == 1 else "s"]


## Error line on the online screen (bad code, unreachable room, ...).
func set_online_error(text: String) -> void:
	var err := _find_label("online", "OnlineError")
	if err:
		err.text = text


func _find_label(screen: String, label_name: String) -> Label:
	var s := screens.get(screen) as Control
	if s == null:
		return null
	return _find_label_in(s, label_name)


func _find_label_in(node: Node, label_name: String) -> Label:
	for c in node.get_children():
		if c.name == label_name and c is Label:
			return c
		var r := _find_label_in(c, label_name)
		if r:
			return r
	return null


func _find_rich(screen: String, label_name: String) -> RichTextLabel:
	var s := screens.get(screen) as Control
	if s == null:
		return null
	return _find_rich_in(s, label_name)


func _find_rich_in(node: Node, label_name: String) -> RichTextLabel:
	for c in node.get_children():
		if c.name == label_name and c is RichTextLabel:
			return c
		var r := _find_rich_in(c, label_name)
		if r:
			return r
	return null


func _find_btn(screen: String, btn_name: String) -> Button:
	var s := screens.get(screen) as Control
	if s == null:
		return null
	return _find_btn_in(s, btn_name)


func _find_btn_in(node: Node, btn_name: String) -> Button:
	for c in node.get_children():
		if c.name == btn_name and c is Button:
			return c
		var r := _find_btn_in(c, btn_name)
		if r:
			return r
	return null


## EXIT dialog (thumb-sized): ask before leaving the whole game, so a mis-tap
## on a phone cannot close the app.  Built once on root in _ready() so it
## floats above every screen.
func _build_exit_confirm() -> void:
	var ov := ColorRect.new()
	ov.color = Color(0, 0, 0, 0.66)
	ov.set_anchors_preset(Control.PRESET_FULL_RECT)
	ov.mouse_filter = Control.MOUSE_FILTER_STOP
	ov.visible = false
	root.add_child(ov)

	# centred by anchors: on phones the viewport is wider than the 1152x648
	# stage, so a fixed position would drag the dialog off-centre
	var panel := Panel.new()
	panel.anchor_left = 0.5
	panel.anchor_right = 0.5
	panel.anchor_top = 0.5
	panel.anchor_bottom = 0.5
	panel.offset_left = -280.0
	panel.offset_right = 280.0
	panel.offset_top = -124.0
	panel.offset_bottom = 124.0
	panel.add_theme_stylebox_override("panel",
		UiKit.panel(Color(0.05, 0.07, 0.15, 0.97), 12, Color(0.95, 0.82, 0.40), 2))
	ov.add_child(panel)

	# compact and symmetric: title, one note line, then two equal buttons
	# side by side - 30 px padding on every edge
	var q := UiKit.label("KELUAR DARI GAME?", 26, Color(0.95, 0.82, 0.40))
	q.position = Vector2(30, 28)
	q.size = Vector2(500, 40)
	panel.add_child(q)

	var msg := UiKit.label("Progres di sesi ini tidak akan disimpan.", 18)
	msg.position = Vector2(30, 84)
	msg.size = Vector2(500, 44)
	msg.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	panel.add_child(msg)

	var no := UiKit.btn("BATAL", Vector2(245, 64), false, 21)
	no.position = Vector2(30, 156)
	no.pressed.connect(func() -> void: cancel_exit_confirm())
	panel.add_child(no)

	var yes := UiKit.btn("KELUAR", Vector2(245, 64), true, 21)
	yes.position = Vector2(285, 156)
	yes.pressed.connect(func() -> void: get_tree().quit())
	panel.add_child(yes)

	_exit_confirm = ov


## True while the EXIT dialog is on screen: Android BACK then just cancels
## it instead of killing the app.
func confirm_open() -> bool:
	return _exit_confirm != null and _exit_confirm.visible


func open_exit_confirm() -> void:
	if _exit_confirm != null:
		_exit_confirm.visible = true


func cancel_exit_confirm() -> void:
	if _exit_confirm != null:
		_exit_confirm.visible = false


func _build_controls_screen() -> void:
	var s := _screen("controls")

	var title := _label("CONTROLS", Vector2(0, 56), Vector2(1152, 60), 40)
	title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	title.add_theme_color_override("font_color", Color(1.0, 0.85, 0.35))
	title.add_theme_color_override("font_outline_color", Color(0.05, 0.06, 0.12))
	title.add_theme_constant_override("outline_size", 8)
	s.add_child(title)

	var info := Panel.new()
	info.position = Vector2(236, 124)
	info.size = Vector2(680, 344)
	info.add_theme_stylebox_override("panel",
		_panel(Color(0.04, 0.06, 0.13, 0.90), 8, Color(0.30, 0.36, 0.50), 1))
	s.add_child(info)

	var ht := UiKit.controls_box(20)
	ht.position = Vector2(40, 66)
	ht.size = Vector2(600, 220)
	info.add_child(ht)

	# thumb-sized on phones: wide and tall enough to hit without aiming
	var back := _btn("BACK", Vector2(416, 496), Vector2(320, 64), false, 20)
	back.pressed.connect(func() -> void: show_screen("main"))
	s.add_child(back)


func _build_options_screen() -> void:
	var s := _screen("options")

	var title := _label("OPTIONS", Vector2(0, 56), Vector2(1152, 60), 40)
	title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	title.add_theme_color_override("font_color", Color(1.0, 0.85, 0.35))
	title.add_theme_color_override("font_outline_color", Color(0.05, 0.06, 0.12))
	title.add_theme_constant_override("outline_size", 8)
	s.add_child(title)

	var opt := OptionsPanel.new("menu")   # VOLUME / SFX / BGM sliders + MENU BGM dropdown
	opt.position = Vector2(276, 124)
	opt.custom_minimum_size = Vector2(600, 0)
	s.add_child(opt)

	var back := _btn("BACK", Vector2(416, 556), Vector2(320, 52), false, 18)
	back.pressed.connect(func() -> void: show_screen("main"))
	s.add_child(back)


# ------------------------------------------------------------------ helpers

func _screen(id: String) -> Control:
	var s := Control.new()
	# every screen is laid out on a 1152x648 stage; keep it centred when the screen
	# is wider / taller than 16:9 (phones), the backdrop itself already fills it all
	s.anchor_left = 0.5
	s.anchor_right = 0.5
	s.anchor_top = 0.5
	s.anchor_bottom = 0.5
	s.offset_left = -576.0
	s.offset_right = 576.0
	s.offset_top = -324.0
	s.offset_bottom = 324.0
	s.visible = false
	# sub-screens dim the backdrop a little more so their own heading and text win
	if id != "main":
		var extra := ColorRect.new()
		extra.color = Color(0, 0, 0, SUB_DIM)
		extra.set_anchors_preset(Control.PRESET_FULL_RECT)
		extra.offset_left = -3000.0   # the stage is smaller than the screen: dim all of it
		extra.offset_top = -3000.0
		extra.offset_right = 3000.0
		extra.offset_bottom = 3000.0
		extra.mouse_filter = Control.MOUSE_FILTER_IGNORE
		s.add_child(extra)
	root.add_child(s)
	screens[id] = s
	return s


## Full-bleed solid navy page behind a screen: the reference designs sit on
## opaque colour, never over the backdrop art (mouse passes through).
func _solid_page(s: Control) -> void:
	var page := ColorRect.new()
	page.color = Color(0.05, 0.065, 0.155)
	page.set_anchors_preset(Control.PRESET_FULL_RECT)
	page.offset_left = -3000.0
	page.offset_top = -3000.0
	page.offset_right = 3000.0
	page.offset_bottom = 3000.0
	page.mouse_filter = Control.MOUSE_FILTER_IGNORE
	s.add_child(page)


## Soft red glow at the top centre, like the waiting-room and draft designs.
func _top_glow(s: Control) -> void:
	var grad := Gradient.new()
	grad.colors = PackedColorArray([
		Color(0.45, 0.13, 0.11, 0.55), Color(0.45, 0.13, 0.11, 0.0)])
	var tex := GradientTexture2D.new()
	tex.gradient = grad
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5, 0.08)
	tex.fill_to = Vector2(0.5, 0.85)
	tex.width = 900
	tex.height = 460
	var g := TextureRect.new()
	g.texture = tex
	g.position = Vector2(126, -90)
	g.size = Vector2(900, 460)
	g.stretch_mode = TextureRect.STRETCH_SCALE
	g.mouse_filter = Control.MOUSE_FILTER_IGNORE
	s.add_child(g)


## Top-right meta line (net scope - players - watching): one rich label so
## "LAN ONLY" can stay blue while the rest is white, like the designs.
func _meta_row(s: Control, label_name: String) -> void:
	var m := RichTextLabel.new()
	m.name = label_name
	m.bbcode_enabled = true
	m.scroll_active = false
	m.position = Vector2(560, 29)
	m.size = Vector2(556, 24)
	m.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	m.add_theme_font_size_override("normal_font_size", 15)
	m.add_theme_color_override("default_color", Color.WHITE)
	m.mouse_filter = Control.MOUSE_FILTER_IGNORE
	s.add_child(m)
	_refresh_meta_label(m)


func _meta_text() -> String:
	return "[color=#5eb2f2]%s[/color][color=#c9d4ee]  ·  %s  ·  [/color][color=#%s]%s[/color]" % [
		_meta_net, _meta_players, _meta_viewers_col.to_html(false), _meta_viewers]


func _refresh_meta_label(m: RichTextLabel) -> void:
	if m:
		m.text = _meta_text()


## Push the cached meta line into both screens that show it.
func _refresh_meta() -> void:
	_refresh_meta_label(_find_rich("room", "RoomMeta"))
	_refresh_meta_label(_find_rich("draft", "DraftMeta"))


func _label(text: String, pos: Vector2, sz: Vector2, font_size: int) -> Label:
	var l := Label.new()
	l.position = pos
	l.size = sz
	l.text = text
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	l.add_theme_font_size_override("font_size", font_size)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


func _btn(text: String, pos: Vector2, sz: Vector2, gold: bool, font_size: int) -> Button:
	var b := Button.new()
	b.position = pos
	b.size = sz
	b.text = text
	b.add_theme_font_size_override("font_size", font_size)
	if gold:
		b.add_theme_stylebox_override("normal",
			_panel(Color(0.75, 0.55, 0.16), 10, Color(1.0, 0.9, 0.55), 2))
		b.add_theme_stylebox_override("hover",
			_panel(Color(0.87, 0.66, 0.22), 10, Color(1.0, 0.95, 0.70), 2))
		b.add_theme_stylebox_override("pressed",
			_panel(Color(0.60, 0.44, 0.12), 10, Color(1.0, 0.9, 0.55), 2))
		b.add_theme_color_override("font_color", Color.WHITE)
		b.add_theme_color_override("font_hover_color", Color(1.0, 0.97, 0.80))
	else:
		b.add_theme_stylebox_override("normal",
			_panel(Color(0.13, 0.17, 0.30), 8, Color(0.30, 0.36, 0.52), 1))
		b.add_theme_stylebox_override("hover",
			_panel(Color(0.19, 0.24, 0.40), 8, Color(0.42, 0.50, 0.70), 1))
		b.add_theme_stylebox_override("pressed",
			_panel(Color(0.26, 0.32, 0.52), 8))
		b.add_theme_color_override("font_color", Color(0.88, 0.91, 0.98))
	if gold:
		b.add_theme_stylebox_override("disabled",
			_panel(Color(0.16, 0.17, 0.22), 10, Color(0.28, 0.30, 0.38), 1))
		b.add_theme_color_override("font_disabled_color", Color(0.55, 0.58, 0.66))
	return b


func _panel(bg: Color, radius: int, border: Color = Color(0, 0, 0, 0), bw: int = 0) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.set_corner_radius_all(radius)
	if bw > 0:
		sb.border_color = border
		sb.set_border_width_all(bw)
	return sb
