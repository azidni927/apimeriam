class_name Tank
extends CharacterBody2D

signal died(tank: Tank)

# default hull geometry (the original three tanks); overridden per scene via exports
const HULL_W := 72.0
const HULL_H := 37.0
const MOVE_SPEED := 80.0
const FUEL_COST := 10.0
const PIVOT_OFF := Vector2(10.5, -8.0)    # turret socket vs hull center (facing right); INSIDE the turret
const BARREL_LEN := 34.0                  # barrel texture width; its first ~5px hide under the hull
# per-frame offsets baked into the frame strips (game px).
# dy >= 0 so tracks never lift off the ground; dx = recoil, local space (art faces right).
const WALK_DY := [0.0, 1.0, 2.0, 1.0, 0.0, 1.0, 2.0, 1.0]
const IDLE_DY := [0.0, 1.0, 1.0, 0.0]
const SHOOT_DX := [0.0, -2.0, -1.0, -0.5, 0.0]
const SHOOT_DY := [0.0, 1.0, 1.0, 0.0, 0.0]
const SHOOT_TIME := 0.3125    # shoot frames / 16 fps
const HIT_TIME := 0.25        # hit frames / 16 fps
const FLASH_TIME := 0.08      # muzzle flash visible time
const SMOKE_TIME := 0.55      # muzzle smoke puff lifetime
# the barrel slides back along its own axis while the shoot animation plays (px per frame)
const SHOOT_BARREL_RECOIL := [0.0, 3.0, 2.0, 1.0, 0.0]
# white mix of the hit frames baked into the hull art; the barrel copies it so the
# whole tank flashes together (hull frames: 0.89 / 0.50 / 0.22 / 0.0)
const HIT_FLASH := [0.89, 0.5, 0.22, 0.0]
const FLASH_SHADER := "shader_type canvas_item;\nuniform float flash : hint_range(0.0, 1.0) = 0.0;\nvoid fragment() {\n\tCOLOR.rgb = mix(COLOR.rgb, vec3(1.0), flash);\n}\n"
# ---- end-of-match mood (result screen): alive tanks hop, wrecks sulk ----
const HAPPY_PERIOD := 0.55   # seconds per celebration hop
const HOP_H := 20.0          # apex height of the hop (px)
const SAD_SWAY := 0.10       # rad: slow dejected rock
const SAD_DROOP := -32.0     # deg: barrel sag while sulking
const TEAR_PERIOD := 0.7     # seconds per tear drop slide

# --- stats, set per tank type in the .tscn (Inspector) ---
@export var display_name := "Tank"
@export var team := 0
@export var max_hp := 100.0
@export var facing := 1
@export var angle_deg := 0.0      # start pose: barrel level, pointing forward
# --- geometry, set per tank type in the .tscn (defaults = original tanks) ---
@export var hull_w := HULL_W
@export var hull_h := HULL_H
@export var pivot_off := PIVOT_OFF     # turret socket vs hull center (facing right)
@export var barrel_len := BARREL_LEN   # must equal the barrel texture width (px)

var hp := 100.0
var fuel := 100.0
var fuel_use := 1.0      # consumption multiplier (roguelite engine upgrade)
var braced := false
var alive := true
var stunned := false        # critically damaged: loses its next turn
var stun_t := 0.0           # stun animation clock (wobble/pulse/orbit)
var terrain: Terrain
var vel := Vector2.ZERO
var grounded := true
var move_t := 0.0          # > 0 shortly after driving -> walk cycle
var shoot_t := 0.0         # > 0 while the fire animation plays
var hit_t := 0.0           # > 0 while the hit animation plays
var flash_t := 0.0         # > 0 while the muzzle flash shows
var smoke_t := 0.0         # > 0 while the muzzle smoke puff drifts
var _muzzle_local := Vector2.ZERO   # barrel tip in node space (for the smoke puff)
var _barrel_mat: ShaderMaterial
var _flash_amt := -1.0
var dust: Array = []       # [{p: Vector2(world), t: float, dur: float}]
var dust_acc := 0.0
var show_labels := true    # false while baking menu previews (no name/hp bar)
var mood := 0              # result screen: 0 off, 1 happy (hop), 2 sad (sulk)
var mood_t := 0.0          # mood clock
var _mood_dy := 0.0        # current hop lift; the name/hp label rides it too

@onready var body_sprite: AnimatedSprite2D = $Body
@onready var barrel_sprite: Sprite2D = $Barrel
@onready var muzzle_flash: Sprite2D = $MuzzleFlash


func _ready() -> void:
	hp = max_hp
	if barrel_sprite.texture:
		# barrel base sits at the node origin, vertically centered on the texture
		barrel_sprite.offset = Vector2(0.0, -barrel_sprite.texture.get_height() * 0.5)
	# tiny shader so the barrel can flash white together with the hull on a hit
	var sh := Shader.new()
	sh.code = FLASH_SHADER
	_barrel_mat = ShaderMaterial.new()
	_barrel_mat.shader = sh
	barrel_sprite.material = _barrel_mat
	muzzle_flash.visible = false
	# loop flags enforced from code so they never depend on file encoding
	var sf := body_sprite.sprite_frames
	if sf:
		for a in sf.get_animation_names():
			sf.set_animation_loop(a, a == &"idle" or a == &"walk")
		if sf.has_animation(&"idle"):
			body_sprite.play(&"idle")
	_sync_visuals()


func center_pos() -> Vector2:
	return position

func turret_pivot() -> Vector2:
	return position + Vector2(pivot_off.x * facing, pivot_off.y)

func aim_dir() -> Vector2:
	var a := deg_to_rad(angle_deg)
	return Vector2(cos(a) * facing, -sin(a)).normalized()

func muzzle_pos() -> Vector2:
	return turret_pivot() + aim_dir() * barrel_len

func set_aim_toward(mouse: Vector2) -> void:
	var tp := turret_pivot()
	var dx := absf(mouse.x - tp.x)
	var dy := tp.y - mouse.y
	if dx < 2.0 and dy < 2.0:
		return
	angle_deg = clampf(rad_to_deg(atan2(maxf(dy, 0.0), maxf(dx, 2.0))), 0.0, 90.0)

func adjust_angle(delta_deg: float) -> void:
	angle_deg = clampf(angle_deg + delta_deg, 0.0, 90.0)

func _has_anim(a: StringName) -> bool:
	return body_sprite.sprite_frames != null and body_sprite.sprite_frames.has_animation(a)

## State machine with explicit priority: hit > shoot > walk > idle.
## Only calls play() when the animation actually changes (no restart spam).
func _sync_animation() -> void:
	if not alive:
		return
	var want: StringName = &"idle"
	if hit_t > 0.0 and _has_anim(&"hit"):
		want = &"hit"
	elif shoot_t > 0.0 and _has_anim(&"shoot"):
		want = &"shoot"
	elif move_t > 0.0 and _has_anim(&"walk"):
		want = &"walk"
	if body_sprite.animation != want:
		body_sprite.play(want)

## Per-frame offset of the current animation (local space, art faces right).
func _anim_off() -> Vector2:
	if not alive:
		return Vector2.ZERO   # a wreck does not bob
	var anim := body_sprite.animation
	var frame := body_sprite.frame
	if anim == &"hit":
		return Vector2.ZERO
	if anim == &"shoot":
		var i := clampi(frame, 0, SHOOT_DX.size() - 1)
		return Vector2(SHOOT_DX[i], SHOOT_DY[i])
	if anim == &"walk" and move_t > 0.0:
		return Vector2(0.0, WALK_DY[frame % WALK_DY.size()])
	if anim == &"idle":
		return Vector2(0.0, IDLE_DY[frame % IDLE_DY.size()])
	return Vector2.ZERO

## Keep sprite nodes in sync: facing flip, bob/recoil, barrel aim, muzzle flash seat.
func _sync_visuals() -> void:
	var off := _anim_off()
	var f := float(facing)
	# end-of-match mood: the celebration hop lifts (and squashes) the whole
	# hull, the sad pose rocks the hull and lets the barrel hang low
	var hop := 0.0
	var mood_rot := 0.0
	var sx := 1.0
	var sy := 1.0
	if mood == 1 and alive:
		var ph := fmod(mood_t, HAPPY_PERIOD) / HAPPY_PERIOD
		var k := sin(ph * PI)                     # 0 at touchdown .. 1 at apex
		hop = -HOP_H * k
		sy = 0.88 + 0.20 * k                      # squash on landing, stretch at apex
		sx = 1.10 - 0.15 * k
		hop += (1.0 - sy) * hull_h * 0.5          # keep the tracks planted while squashed
	elif mood == 2:
		mood_rot = sin(mood_t * 2.4) * SAD_SWAY   # slow dejected rock
	_mood_dy = hop
	body_sprite.scale = Vector2(f * sx, sy)       # mirror the hull when facing left
	var body_pos := Vector2(off.x * f, off.y + hop)
	body_sprite.position = body_pos
	# dizzy wobble while stunned (works for every tank type).  The hull tilts about its
	# own centre, so the turret socket and the barrel must ride the same rotation or
	# the barrel would drift off the turret.
	var wob := sin(stun_t * 16.0) * 0.05 if stunned and alive else 0.0
	wob += mood_rot
	body_sprite.rotation = wob
	var pivot := body_pos + Vector2(pivot_off.x * f, pivot_off.y).rotated(wob)
	var a := deg_to_rad(angle_deg)
	if mood == 2:
		a = deg_to_rad(SAD_DROOP)                 # the loser's barrel hangs low
	var dir := Vector2(cos(a) * f, -sin(a)).rotated(wob)
	# firing: the barrel slides back along its axis (its base is hidden under the hull)
	var recoil := 0.0
	if body_sprite.animation == &"shoot":
		recoil = SHOOT_BARREL_RECOIL[clampi(body_sprite.frame, 0, SHOOT_BARREL_RECOIL.size() - 1)]
	barrel_sprite.scale = Vector2(f, 1.0)
	barrel_sprite.position = pivot - dir * recoil
	barrel_sprite.rotation = -a * f + wob
	# hit: the barrel flashes white in step with the hull frames
	var flash := 0.0
	if alive and body_sprite.animation == &"hit":
		flash = HIT_FLASH[clampi(body_sprite.frame, 0, HIT_FLASH.size() - 1)]
	if _barrel_mat and not is_equal_approx(flash, _flash_amt):
		_flash_amt = flash
		_barrel_mat.set_shader_parameter("flash", flash)
	# muzzle flash + smoke ride the barrel tip
	_muzzle_local = pivot + dir * barrel_len
	muzzle_flash.position = _muzzle_local

## A destroyed tank is a still wreck: stop the sprite on its neutral frame so the
## idle bob / walk cycle / recoil never plays again.
func _freeze_wreck() -> void:
	if _has_anim(&"idle"):
		body_sprite.animation = &"idle"
		body_sprite.set_frame_and_progress(0, 0.0)
	body_sprite.stop()

## Play a sound effect through the Sfx autoload (silently skipped where it is absent, e.g. tools).
func _sfx(sound: String) -> void:
	if not is_inside_tree():
		return
	var sfx := get_tree().root.get_node_or_null("Sfx")
	if sfx:
		sfx.play(sound)

## Called by main when this tank fires: recoil + muzzle flash + fire animation + gunshot.
func play_shoot() -> void:
	if not alive:
		return
	_sfx("shoot")
	shoot_t = SHOOT_TIME
	flash_t = FLASH_TIME
	smoke_t = SMOKE_TIME
	muzzle_flash.visible = true
	muzzle_flash.rotation = randf() * TAU
	var s := randf_range(0.85, 1.3)
	muzzle_flash.scale = Vector2(s, s)
	_sync_animation()

## Result screen: the winning hull hops on the spot (squash + stretch).
func play_happy() -> void:
	if not alive:
		return
	mood = 1
	mood_t = 0.0


## Result screen: the beaten hull sulks — drooped barrel, slow dejected sway
## and a couple of tears.  Wrecks keep their frozen frames; only the pose moves.
func play_sad() -> void:
	mood = 2
	mood_t = 0.0


## Leave the result screen: back to the plain idle pose.
func clear_mood() -> void:
	mood = 0
	mood_t = 0.0
	_mood_dy = 0.0


func try_move(dir: int, delta: float) -> bool:
	if not alive or not grounded or fuel <= 0.0 or terrain == null:
		return false
	var nx := clampf(position.x + dir * MOVE_SPEED * delta, 40.0, 1112.0)
	var cur_g := terrain.ground_y(position.x)
	var new_g := terrain.ground_y(nx)
	if new_g < cur_g - 14.0:
		return false
	var moved := absf(nx - position.x)
	position.x = nx
	fuel = maxf(fuel - FUEL_COST * fuel_use * delta, 0.0)
	if moved > 0.0:
		move_t = 0.3
	# dust kicked up at the rear contact patch while driving
	dust_acc += moved
	if dust_acc >= 14.0 and dust.size() < 20:
		dust_acc = 0.0
		var local := Vector2(-float(facing) * 30.0, hull_h * 0.5 + 1.0)
		local.x += randf_range(-4.0, 4.0)
		dust.append({"p": position + local, "t": 0.0, "dur": randf_range(0.4, 0.65)})
	var target := new_g - hull_h * 0.5
	if position.y < target - 1.0:
		grounded = false
	else:
		position.y = target
	return true

func apply_knock(k: Vector2) -> void:
	if not alive:
		return
	vel += k
	grounded = false

## Online sync: adopt the host's authoritative HP/alive.  Death runs the
## same side effects take_damage() would (wreck state, raycast layer...).
func sync_state(new_hp: float, new_alive: bool) -> void:
	if not alive:
		return
	if not new_alive:
		_sfx("hit")
		hp = 0.0
		alive = false
		braced = false
		stunned = false
		stun_t = 0.0
		hit_t = 0.0
		shoot_t = 0.0
		flash_t = 0.0
		smoke_t = 0.0
		muzzle_flash.visible = false
		collision_layer = 0
		modulate = Color(0.55, 0.55, 0.6, 0.85)
		_freeze_wreck()
		died.emit(self)
	else:
		if new_hp < hp - 0.01:
			_sfx("hit")   # the host says we lost HP
		hp = maxf(new_hp, 0.0)

func take_damage(raw: float) -> float:
	if not alive:
		return 0.0
	var dmg := raw
	if braced:
		dmg *= 0.5
	hp = maxf(hp - dmg, 0.0)
	if dmg > 0.0:
		_sfx("hit")
	if hp <= 0.0:
		alive = false
		braced = false
		stunned = false
		stun_t = 0.0
		hit_t = 0.0
		shoot_t = 0.0
		flash_t = 0.0
		smoke_t = 0.0
		muzzle_flash.visible = false
		collision_layer = 0        # wreck no longer blocks shell raycasts
		modulate = Color(0.55, 0.55, 0.6, 0.85)
		_freeze_wreck()
		died.emit(self)
	elif _has_anim(&"hit"):
		hit_t = HIT_TIME
		body_sprite.play(&"hit")
	return dmg

func _process(delta: float) -> void:
	if not grounded:
		vel.y += 750.0 * delta
		position += vel * delta
		position.x = clampf(position.x, 40.0, 1112.0)
		if terrain:
			var floor_y := terrain.ground_y(position.x) - hull_h * 0.5
			if position.y >= floor_y:
				position.y = floor_y
				vel = Vector2.ZERO
				grounded = true
		if position.y > 700.0:
			position.y = 700.0
			vel = Vector2.ZERO
			grounded = true
	if move_t > 0.0:
		move_t -= delta
	if shoot_t > 0.0:
		shoot_t -= delta
	if mood != 0:
		mood_t += delta
	if hit_t > 0.0:
		hit_t -= delta
	if smoke_t > 0.0:
		smoke_t -= delta
	if flash_t > 0.0:
		flash_t -= delta
		if flash_t <= 0.0:
			muzzle_flash.visible = false
	if alive and stunned:
		stun_t += delta
		# dizzy blue pulse while the stars circle overhead
		var pulse := (sin(stun_t * 7.0) + 1.0) * 0.5
		modulate = Color(0.72, 0.78, 1.0).lerp(Color.WHITE, pulse * 0.65)
	elif alive and modulate != Color.WHITE:
		modulate = Color.WHITE   # stun wore off (the death tint lives elsewhere)
	_sync_animation()
	_sync_visuals()
	if dust.size() > 0:
		var kept: Array = []
		for d in dust:
			var t: float = d["t"] + delta
			var p: Vector2 = d["p"]
			p.y -= 14.0 * delta
			p.x -= float(facing) * 10.0 * delta
			if t < d["dur"]:
				kept.append({"p": p, "t": t, "dur": d["dur"]})
		dust = kept
	queue_redraw()

func team_color() -> Color:
	return Color(0.55, 0.9, 0.55) if team == 0 else Color(1.0, 0.6, 0.5)

## Hull, barrel, flash and dust are child nodes / baked frames now;
## only the overlays that change every frame are drawn here.
func _draw() -> void:
	# dust drifts behind the hull (world positions -> local)
	for d in dust:
		var dp: Vector2 = d["p"] - position
		var dt: float = clampf(float(d["t"]) / maxf(float(d["dur"]), 0.001), 0.0, 1.0)
		draw_circle(dp, 3.0 + 5.0 * dt, Color(0.75, 0.7, 0.6, 0.42 * (1.0 - dt)))
	# muzzle smoke: a few puffs drift up and away from the barrel tip after a shot
	if smoke_t > 0.0 and alive:
		var k := 1.0 - smoke_t / SMOKE_TIME   # 0 -> 1 over the puff's life
		for i in 3:
			var drift := Vector2(float(facing) * (3.0 + 4.0 * i) * k, -9.0 * k * (1.0 + 0.3 * i))
			var r := 2.5 + 4.0 * k + float(i)
			draw_circle(_muzzle_local + drift, r, Color(0.82, 0.80, 0.76, 0.5 * (1.0 - k)))
	# brace shield
	if braced and alive:
		draw_arc(Vector2.ZERO, 30.0, 0.0, TAU, 32, Color(0.45, 0.75, 1.0, 0.65), 2.0)
		draw_arc(Vector2.ZERO, 26.0, 0.0, TAU, 32, Color(0.45, 0.75, 1.0, 0.25), 1.0)
	# dizzy stars orbit above a stunned hull (shared by every tank type)
	if stunned and alive:
		var sy := -hull_h * 0.5 - 54.0
		for i in 3:
			var a := stun_t * 6.0 + TAU * float(i) / 3.0
			var sp := Vector2(cos(a) * 15.0, sy + sin(a) * 5.0)
			draw_circle(sp, 4.0, Color(1.0, 0.85, 0.25, 0.92))
			draw_circle(sp, 2.0, Color(1.0, 1.0, 0.75, 1.0))
	# the loser cries: two blue tears slide down the front of the hull
	if mood == 2:
		for i in 2:
			var ph := fmod(mood_t / TEAR_PERIOD + float(i) * 0.5, 1.0)
			var tp := Vector2(float(facing) * (8.0 + float(i) * 13.0),
				-hull_h * 0.5 - 6.0 + ph * (hull_h + 16.0))
			draw_circle(tp, 3.2, Color(0.45, 0.7, 1.0, 0.9 * (1.0 - ph)))
			draw_circle(tp + Vector2(-0.8, -1.2), 1.2, Color(0.8, 0.92, 1.0, 0.9 * (1.0 - ph)))
	# name + hp above (skipped when baking menu previews; the label rides the hop)
	if show_labels:
		var f := ThemeDB.fallback_font
		var y0 := -hull_h * 0.5 - 26.0 + _mood_dy
		var w := 110.0
		var p := Vector2(-w * 0.5, y0)
		draw_string_outline(f, p, display_name, HORIZONTAL_ALIGNMENT_CENTER, int(w), 11, 3, Color(0, 0, 0, 0.9))
		draw_string(f, p, display_name, HORIZONTAL_ALIGNMENT_CENTER, int(w), 11, team_color())
		var bw := 44.0
		var bx := -bw * 0.5
		var by := y0 + 5.0
		draw_rect(Rect2(bx - 1, by - 1, bw + 2, 7), Color(0, 0, 0, 0.75), true)
		var ratio := clampf(hp / maxf(max_hp, 1.0), 0.0, 1.0)
		var hc := Color(0.35, 0.85, 0.35)
		if ratio <= 0.5:
			hc = Color(0.95, 0.8, 0.25)
		if ratio <= 0.25:
			hc = Color(0.95, 0.3, 0.25)
		draw_rect(Rect2(bx, by, bw * ratio, 5), hc, true)
		var hpt := str(int(ceil(hp)))
		draw_string_outline(f, Vector2(-24, by + 17), hpt, HORIZONTAL_ALIGNMENT_CENTER, 48, 10, 3, Color(0, 0, 0, 0.9))
		draw_string(f, Vector2(-24, by + 17), hpt, HORIZONTAL_ALIGNMENT_CENTER, 48, 10, Color.WHITE)
