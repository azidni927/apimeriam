extends Node
## Sound effects for the whole game.  Registered as the autoload "Sfx"
## (project.godot), so any script can call  Sfx.play("shoot").
##   "start" - a battle begins       "shoot" - a tank fires
##   "hit"   - a tank takes damage     "explode" - a shell lands (hit or miss)
##   "click" - a button is pressed (every Button in the game, see _on_node_added)
## The wav files are built by make_audio.py from art_src/audio.

const SOUNDS := {
	"start": "res://assets/audio/game_start.wav",
	"shoot": "res://assets/audio/tank_shoot.wav",
	"hit": "res://assets/audio/tank_hit.wav",
	"explode": "res://assets/audio/explosion.wav",
	"click": "res://assets/audio/ui_click.wav",
}
## per-sound level in dB (0 = the file as is).  The files peak near -1 dBFS, so
## this leaves headroom for several sounds overlapping.
const LEVEL_DB := {"start": -5.0, "shoot": -5.0, "hit": -6.0, "explode": -9.0, "click": -13.0}
## random pitch spread, so repeated shots / hits do not sound identical
const PITCH_JITTER := {"start": 0.0, "shoot": 0.04, "hit": 0.06, "explode": 0.05, "click": 0.03}
## minimum seconds between two plays of the same sound (one splash that hits
## two tanks plays one thud, not two stacked ones)
const MIN_GAP := {"start": 0.5, "shoot": 0.05, "hit": 0.08, "explode": 0.08, "click": 0.04}
const VOICES := 8      # sounds that can play at the same time

var enabled := true    # false mutes every effect
var master_db := 0.0   # extra gain (dB) on top of LEVEL_DB for all effects

var _streams: Dictionary = {}
var _players: Array[AudioStreamPlayer] = []
var _last_ms: Dictionary = {}


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	for key in SOUNDS:
		var path: String = SOUNDS[key]
		if ResourceLoader.exists(path):
			_streams[key] = load(path)
		else:
			push_warning("Sfx: missing sound file %s" % path)
	for i in VOICES:
		var p := AudioStreamPlayer.new()
		p.bus = &"SFX"   # created by the AudioSettings autoload (volume option)
		add_child(p)
		_players.append(p)
	# every Button created from now on clicks when pressed
	get_tree().node_added.connect(_on_node_added)


func _on_node_added(node: Node) -> void:
	if node is BaseButton:
		var cb := _on_button_pressed.bind(node)
		if not (node as BaseButton).pressed.is_connected(cb):
			(node as BaseButton).pressed.connect(cb)


func _on_button_pressed(button: BaseButton) -> void:
	# hold-to-act battle controls (move / aim / fire) opt out with the "no_click" meta
	if is_instance_valid(button) and not button.has_meta("no_click"):
		play("click")


func play(sound: String) -> void:
	if not enabled or not _streams.has(sound):
		return
	var now := Time.get_ticks_msec()
	var gap_ms := int(float(MIN_GAP.get(sound, 0.0)) * 1000.0)
	if _last_ms.has(sound) and now - int(_last_ms[sound]) < gap_ms:
		return
	_last_ms[sound] = now
	var player := _free_player()
	player.stream = _streams[sound]
	player.volume_db = float(LEVEL_DB.get(sound, 0.0)) + master_db
	var jitter := float(PITCH_JITTER.get(sound, 0.0))
	player.pitch_scale = 1.0 + randf_range(-jitter, jitter)
	player.play()


func _free_player() -> AudioStreamPlayer:
	for p in _players:
		if not p.playing:
			return p
	# every voice is busy: reuse the one that has been playing the longest
	var oldest := _players[0]
	for p in _players:
		if p.get_playback_position() > oldest.get_playback_position():
			oldest = p
	return oldest
