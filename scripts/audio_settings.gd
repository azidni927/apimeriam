extends Node
## Volume options for the whole game.  Registered as the autoload "AudioSettings"
## (project.godot, BEFORE Sfx so the buses exist when the sound effects start).
##
##   AudioSettings.set_level("master" | "sfx" | "bgm", 0..100)
##   AudioSettings.get_level("sfx")
##
## Three audio buses: Master (the VOLUME slider), SFX (Sfx autoload plays through
## it) and BGM (the looping background music below).  Levels persist in
## user://settings.cfg under [audio], next to the menu's own settings.
##
## Music plays by CONTEXT (set_context):
##   "menu"   main menu + campaign screens (+ options / controls)  -> menu_track
##   "online" every online screen (list, create, room, draft)       -> ONLINE_TRACK
##   "match"  any battle, campaign or online                        -> match_track
##   ""       silence
## The track picked in the OPTIONS dropdowns lives only in memory: it survives
## every screen / match change but is back to the default after quitting the game.

signal changed

const CFG_PATH := "user://settings.cfg"
## key -> file, name shown in the dropdowns, extra gain in dB.  The three .ogg
## files were loudness-matched to -20 LUFS (the default track is ~3 dB quieter).
const TRACKS := {
	"default": {"path": "res://assets/audio/bgm.wav", "name": "Default BGM", "db": 3.0},
	"shattered_dream": {"path": "res://assets/audio/shattered_dream.ogg", "name": "Shattered Dream", "db": 0.0},
	"the_middle": {"path": "res://assets/audio/the_middle.ogg", "name": "The Middle", "db": -4.0},
	"sanjou": {"path": "res://assets/audio/middle_finger_sanjou.ogg", "name": "Middle Finger Sanjou", "db": 0.0},
}
const MENU_CHOICES := ["default", "shattered_dream"]      # OPTIONS on the main menu
const MATCH_CHOICES := ["sanjou", "the_middle"]           # OPTIONS in the battle menu
const ONLINE_TRACK := "the_middle"                        # fixed: online screens
const BUS_OF := {"master": &"Master", "sfx": &"SFX", "bgm": &"BGM"}
const DEFAULTS := {"master": 100, "sfx": 100, "bgm": 70}

var levels: Dictionary = DEFAULTS.duplicate()

var menu_track := "default"     # session only (not saved on purpose)
var match_track := "sanjou"     # session only

var _bgm: AudioStreamPlayer
var _streams: Dictionary = {}   # track key -> loaded stream
var _context := ""
var _playing_ctx := ""
var _playing_key := ""
var _dirty := false
var _save_cd := 0.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS   # keeps running while a match is paused
	_ensure_bus(&"SFX")
	_ensure_bus(&"BGM")
	_load()
	for key in BUS_OF:
		_apply(key)
	_make_player()


func _process(delta: float) -> void:
	# sliders fire many changes per second: write the file once they settle
	if _dirty:
		_save_cd -= delta
		if _save_cd <= 0.0:
			_save()


func _exit_tree() -> void:
	if _dirty:
		_save()


func get_level(key: String) -> int:
	return int(levels.get(key, 100))


func set_level(key: String, value: int) -> void:
	if not BUS_OF.has(key):
		return
	levels[key] = clampi(value, 0, 100)
	_apply(key)
	_dirty = true
	_save_cd = 0.4
	changed.emit()


func _ensure_bus(bus_name: StringName) -> void:
	if AudioServer.get_bus_index(bus_name) != -1:
		return
	AudioServer.add_bus()
	var idx := AudioServer.bus_count - 1
	AudioServer.set_bus_name(idx, bus_name)
	AudioServer.set_bus_send(idx, &"Master")


func _apply(key: String) -> void:
	var idx := AudioServer.get_bus_index(BUS_OF[key])
	if idx == -1:
		return
	var v := get_level(key)
	AudioServer.set_bus_mute(idx, v == 0)
	AudioServer.set_bus_volume_db(idx, linear_to_db(maxf(float(v) / 100.0, 0.0001)))


func _make_player() -> void:
	_bgm = AudioStreamPlayer.new()
	_bgm.bus = &"BGM"
	add_child(_bgm)
	_bgm.finished.connect(func() -> void: _bgm.play())   # loop the song


## Which situation we are in; the matching track starts (or keeps playing when
## the context did not change).  Called by the menu and by main.gd.
func set_context(ctx: String) -> void:
	_context = ctx
	_refresh_music()


## [[key, name], ...] for the dropdown of kind "menu" or "match".
func choices(kind: String) -> Array:
	var out: Array = []
	var keys: Array = MENU_CHOICES if kind == "menu" else MATCH_CHOICES
	for key in keys:
		var label := String(TRACKS[key]["name"])
		if key == keys[0] and key != "default":
			label += " (default)"   # the match list's first entry is its default
		out.append([key, label])
	return out


func selected_track(kind: String) -> String:
	return menu_track if kind == "menu" else match_track


## Dropdown pick: remember it and switch at once if that music is playing now.
func select_track(kind: String, key: String) -> void:
	if not TRACKS.has(key):
		return
	if kind == "menu":
		menu_track = key
	else:
		match_track = key
	_refresh_music()


func _wanted_track() -> String:
	match _context:
		"menu":
			return menu_track
		"online":
			return ONLINE_TRACK
		"match":
			return match_track
	return ""


func _refresh_music() -> void:
	if _bgm == null:
		return
	var want := _wanted_track()
	if want.is_empty():
		_bgm.stop()
		_playing_ctx = ""
		_playing_key = ""
		return
	# same context + same track: let it keep playing (menu -> campaign, battle -> battle)
	if _bgm.playing and _context == _playing_ctx and want == _playing_key:
		return
	var stream := _stream_for(want)
	if stream == null:
		_bgm.stop()
		return
	_playing_ctx = _context
	_playing_key = want
	_bgm.stop()
	_bgm.stream = stream
	_bgm.volume_db = float(TRACKS[want]["db"])
	_bgm.play()


func _stream_for(key: String) -> AudioStream:
	if _streams.has(key):
		return _streams[key]
	var path: String = TRACKS[key]["path"]
	if not ResourceLoader.exists(path):
		push_warning("AudioSettings: missing music file %s" % path)
		return null
	var stream := load(path) as AudioStream
	_streams[key] = stream
	return stream


func _load() -> void:
	var cf := ConfigFile.new()
	if cf.load(CFG_PATH) != OK:
		return
	for key in DEFAULTS:
		levels[key] = clampi(int(cf.get_value("audio", key, DEFAULTS[key])), 0, 100)


func _save() -> void:
	_dirty = false
	var cf := ConfigFile.new()
	cf.load(CFG_PATH)   # keep the menu's tank/map/best values; fine if new
	for key in levels:
		cf.set_value("audio", key, levels[key])
	cf.save(CFG_PATH)
