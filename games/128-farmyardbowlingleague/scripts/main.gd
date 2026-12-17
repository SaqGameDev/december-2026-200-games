# Farmyard Bowling League — league bowling down a packed-earth lane
# lined with HAY BALES instead of gutters: stray wide and you bounce
# off the bales back into play, slower and scrambled. The pins are
# heavy MILK CHURNS that clank and topple onto their neighbours.
# And a CHICKEN wanders the lane — she crosses, pauses to peck,
# turns back — a moving obstacle mid-lane. Clip her and the ball
# deflects (she flutters off squawking); slip past close for a
# dodge bonus. Time your throw or bend it around her.
extends "res://scripts/core.gd"

# --- Patch Pass 3: mid-session save/resume (game-local, user://round.cfg) ---
# Checkpoint semantics: progress is written on meaningful state changes
# (shot taken, ball/arrow/kick settled, stage advanced) and on core
# save_game() calls (pause/background/menu/quit). Quitting mid-flight
# resumes at the last rest/aim checkpoint with the shot already counted.
# Pressing PLAY untouched resumes; changing the level with the menu
# arrows, Restart, or Play Again starts fresh and abandons the save.
# Reset progress (core settings) clears it. Corrupt/stale saves are
# validated field by field and discarded, never trusted blindly.
var _round_active: bool = false
var _round_from_menu: bool = false
var _round_wiped: bool = false
var _menu_seen: bool = false
var _menu_changed: bool = false
var _menu_level: int = -1

func start_game() -> void:
	_round_from_menu = state == ST_MENU and not _menu_changed
	super.start_game()
	_menu_changed = false

func _show_menu() -> void:
	if _menu_seen and state == ST_MENU and level != _menu_level:
		_menu_changed = true  # level arrows re-show the menu from the menu
	_menu_seen = true
	_menu_level = level
	super._show_menu()
	if not _menu_changed:
		var sv := _round_load()
		if not sv.is_empty():
			for ch in ui.get_children():
				if ch is Button and (ch as Button).text.begins_with("▶"):
					(ch as Button).text = _round_resume_label(sv)
					break

func save_game() -> void:
	super.save_game()
	if total_plays == 0 and total_wins == 0 and best_score == 0 and unlocked_level == 1:
		# Only core's Reset progress zeroes all four at once (a live round
		# implies total_plays >= 1), so this is a reset: drop the round.
		_round_clear()
		_round_wiped = true
	elif _round_active:
		_round_save()

func resume_game() -> void:
	if _round_wiped:
		_round_wiped = false
		_round_active = false
		_show_menu()
		return
	super.resume_game()

func _round_clear() -> void:
	var d := DirAccess.open("user://")
	if d != null and d.file_exists("round.cfg"):
		d.remove("round.cfg")

func _round_finish() -> void:
	_round_active = false
	_round_clear()

func _round_take() -> Dictionary:
	if _test_mode or not _round_from_menu:
		_round_clear()
		return {}
	var sv := _round_load()
	if sv.is_empty():
		_round_clear()  # missing/corrupt/stale: start clean
	return sv

func _round_int(cf: ConfigFile, key: String, lo: int, hi: int) -> int:
	if not cf.has_section_key("round", key):
		return -9999
	var v: Variant = cf.get_value("round", key)
	if v is int or v is float:
		var n := int(v)
		if n >= lo and n <= hi and float(n) == float(v):
			return n
	return -9999

func _round_float(cf: ConfigFile, key: String, lo: float, hi: float) -> float:
	if not cf.has_section_key("round", key):
		return -99999.0
	var v: Variant = cf.get_value("round", key)
	if v is int or v is float:
		var f := float(v)
		if f >= lo and f <= hi:
			return f
	return -99999.0

func _round_resume_label(sv: Dictionary) -> String:
	return "▶  RESUME FRAME %d" % int(sv["frame"])

func _round_load() -> Dictionary:
	var cf := ConfigFile.new()
	if cf.load("user://round.cfg") != OK or _round_int(cf, "v", 1, 1) == -9999:
		return {}
	var lvl := _round_int(cf, "level", 1, 999)
	var frame := _round_int(cf, "frame", 1, 6)
	var balln := _round_int(cf, "ball", 1, 2)
	var scr := _round_int(cf, "score", 0, 60000)
	var standing: Variant = cf.get_value("round", "standing", "")
	var cleared: Variant = cf.get_value("round", "cleared", "")
	if lvl == -9999 or frame == -9999 or balln == -9999 or scr == -9999 \
			or not (standing is String) or (standing as String).length() != 10 \
			or not (cleared is String) or (cleared as String).length() != 10:
		return {}
	for ch in (standing as String) + (cleared as String):
		if ch != "0" and ch != "1":
			return {}
	if balln == 1 and standing != "1111111111":
		return {}  # ball 1 always faces a full rack
	return {"level": lvl, "frame": frame, "ball": balln, "score": scr,
		"standing": standing, "cleared": cleared}

func _round_save() -> void:
	if not _round_active or phase != PH_AIM:
		return  # checkpoint is ball-start; mid-roll keeps the last one
	if frame_no == 1 and ball_no == 1 and score == 0:
		return
	var standing := ""
	var cleared := ""
	for p in pins:
		standing += "1" if bool(p["standing"]) else "0"
		cleared += "1" if bool(p["cleared"]) else "0"
	var cf := ConfigFile.new()
	cf.set_value("round", "v", 1)
	cf.set_value("round", "level", level)
	cf.set_value("round", "frame", frame_no)
	cf.set_value("round", "ball", ball_no)
	cf.set_value("round", "score", score)
	cf.set_value("round", "standing", standing)
	cf.set_value("round", "cleared", cleared)
	cf.save("user://round.cfg")

func _round_apply(sv: Dictionary) -> void:
	frame_no = int(sv["frame"])
	ball_no = int(sv["ball"])
	score = int(sv["score"])
	_rack_pins()
	var standing := str(sv["standing"])
	var cleared := str(sv["cleared"])
	for i in pins.size():
		pins[i]["standing"] = standing[i] == "1"
		pins[i]["cleared"] = cleared[i] == "1"
		if not bool(pins[i]["standing"]):
			pins[i]["fall"] = 1.0
	_reset_ball()  # aim phase + fresh chicken; pins/ball_no untouched
	msg = "Resumed — frame %d, ball %d" % [frame_no, ball_no]
	msg_t = 1.8

const PH_AIM := 0
const PH_ROLL := 1
const PH_SETTLE := 2
const PH_DONE := 3
const WALK_TIMES: Array = [2.6, 1.8, 3.1, 2.2]
const FRAME_NAMES: Array = ["Barn Door", "Hayloft", "Pig Pen",
	"Orchard Gate", "Mill Pond", "Harvest Final"]

var phase: int = PH_AIM
var frame_no: int = 1
var frames_total: int = 6
var ball_no: int = 1
var target_score: int = 545
var pins: Array = []
var ball_lx: float = 0.0
var ball_t: float = 0.02
var ball_vx: float = 0.0
var ball_speed: float = 0.0
var spin: float = 0.0
var power: float = 0.0
var roll_time: float = 0.0
var settle_t: float = 0.0
var dragging: bool = false
var drag_start := Vector2.ZERO
var drag_now := Vector2.ZERO
var ball_down_before: int = 0
var hay_bounces: int = 0
var msg: String = ""
var msg_t: float = 0.0
# the chicken: deterministic wander so her crossing can be timed
var chicken_present: bool = false
var chicken_lx: float = 1.15
var chicken_dir: float = -1.0
var chicken_t: float = 0.52
var chicken_pecking: bool = false
var chicken_walk_left: float = 2.6
var chicken_peck_left: float = 0.0
var chicken_seg: int = 0
var chicken_flutter: float = 0.0
var chicken_resolved: bool = false
var bot_stage: int = 0
var bot_wait: int = 0
var bot_waited_total: int = 0
var bot_start: float = 0.0
var bot_spin: float = 0.0
var bot_power: float = 0.6
var straw: Array = []

func game_config() -> Dictionary:
	return {
		"title": "Farmyard\nBowling League",
		"subtitle": "Mind the chicken on lane three.",
		"howto": "League bowling down a packed-earth farm lane. There are no gutters — HAY BALES line the lane, so a stray ball bounces back into play, slower and off line. The pins are heavy MILK CHURNS: hit the pocket and they clank over onto each other.\n\nA chicken wanders the lane on many throws. She crosses, pauses to peck, and turns back. Clip her and your ball deflects while she flutters off squawking; slip past close for a dodge bonus. The dotted preview shows where she will be when your ball reaches her — time the throw or bend it around her.\n\nTap to position the pumpkin ball, swipe up to bowl: swipe length is power, sideways swipe adds hook. Churns are heavy — a gentle ball leaves the corners standing, so drive it into the pocket. 10 churns, two balls per frame, six frames. Strike = +40, spare = +25. Beat the league target.",
		"hint": "Time it past the chicken",
		"motif": "farmyardbowl",
		"has_levels": true,
		"bg_top": Color(0.475, 0.780, 0.890), "bg_bot": Color(0.247, 0.490, 0.200),
		"accent": Color(0.886, 0.231, 0.180), "accent2": Color(0.949, 0.659, 0.114),
		"panel": Color(0.18, 0.12, 0.09, 0.94),
		"ink": Color(1, 1, 1),
	}

# ------------------------------------------------------------ lane mapping
func _lane_y(t: float) -> float:
	return lerpf(1120.0, 360.0, pow(clampf(t, 0.0, 1.0), 0.94))

func _half_w(t: float) -> float:
	return lerpf(240.0, 150.0, clampf(t, 0.0, 1.0))

func _sx(lx: float, t: float) -> float:
	return W() * 0.5 + lx * _half_w(t)

func _screen(lx: float, t: float) -> Vector2:
	return Vector2(_sx(lx, t), _lane_y(t))

func reset_game() -> void:
	var _sv := _round_take()
	if not _sv.is_empty():
		level = int(_sv["level"])
	frame_no = 1
	ball_no = 1
	frames_total = 6
	# Patch 10: cap target — 6 frames max ~930 (pins+strike+chicken);
	# uncapped passed the maximum at L12 (1040), L25 asked 1625.
	target_score = 545 + mini(level - 1, 2) * 45
	msg = ""
	msg_t = 0.0
	straw.clear()
	var r := RandomNumberGenerator.new()
	r.seed = 12802 + level
	for i in 52:
		straw.append({"lx": r.randf_range(-0.95, 0.95),
			"t": r.randf_range(0.03, 0.97), "a": r.randf_range(0.0, TAU)})
	_new_frame()
	_round_active = true
	_round_wiped = false
	if not _sv.is_empty():
		_round_apply(_sv)
	_round_save()

func _rack_pins() -> void:
	pins.clear()
	for row in 4:
		for i in row + 1:
			var px := (float(i) - float(row) * 0.5) * 0.36
			var pt := 0.845 + float(row) * 0.038
			pins.append({
				"x": px, "t": pt, "standing": true, "cleared": false,
				"wobble": 0.0, "will_fall": false, "fall": 0.0, "dir": 1.0, "str": 0.8,
			})

func _new_frame() -> void:
	_rack_pins()
	ball_no = 1
	_reset_ball()
	msg = "Frame %d: %s" % [frame_no, FRAME_NAMES[frame_no - 1]]
	msg_t = 1.7

func _reset_ball() -> void:
	phase = PH_AIM
	ball_lx = 0.0
	ball_t = 0.02
	ball_vx = 0.0
	ball_speed = 0.0
	spin = 0.0
	power = 0.0
	roll_time = 0.0
	dragging = false
	hay_bounces = 0
	bot_stage = 0
	bot_wait = 0
	bot_waited_total = 0
	_setup_chicken()
	_round_save()

func _setup_chicken() -> void:
	var chance := minf(0.85, 0.62 + float(level) * 0.03)
	chicken_present = (frame_no == 1 and ball_no == 1) or rng.randf() < chance
	var side := 1.0 if rng.randf() < 0.5 else -1.0
	chicken_lx = side * 1.15
	chicken_dir = -side
	chicken_t = rng.randf_range(0.44, 0.60)
	chicken_pecking = false
	chicken_seg = rng.randi_range(0, 3)
	chicken_walk_left = float(WALK_TIMES[chicken_seg]) * rng.randf_range(0.55, 1.0)
	chicken_peck_left = 0.0
	chicken_flutter = 0.0
	chicken_resolved = false

func _standing_count() -> int:
	var n := 0
	for p in pins:
		if bool(p["standing"]):
			n += 1
	return n

# ------------------------------------------------------------ the chicken
func _chicken_speed() -> float:
	return minf(0.55, 0.34 + float(level) * 0.025)

func _peck_dur() -> float:
	return maxf(0.45, 0.85 - float(level - 1) * 0.05)

# Pure state step: [lx, dir, pecking, walk_left, peck_left, seg].
# The game and the bot's prediction run this exact code, so a
# crossing can be timed honestly from what is on screen.
func _step_chicken(st: Array, dt: float) -> Array:
	var lx := float(st[0])
	var dir := float(st[1])
	var pecking := bool(st[2])
	var walk_left := float(st[3])
	var peck_left := float(st[4])
	var seg := int(st[5])
	if pecking:
		peck_left -= dt
		if peck_left <= 0.0:
			pecking = false
			seg += 1
			walk_left = float(WALK_TIMES[seg % 4])
	else:
		lx += dir * _chicken_speed() * dt
		walk_left -= dt
		if lx > 1.28:
			lx = 1.28
			dir = -1.0
		elif lx < -1.28:
			lx = -1.28
			dir = 1.0
		if walk_left <= 0.0:
			pecking = true
			peck_left = _peck_dur()
	return [lx, dir, pecking, walk_left, peck_left, seg]

func _chicken_state() -> Array:
	return [chicken_lx, chicken_dir, chicken_pecking,
		chicken_walk_left, chicken_peck_left, chicken_seg]

func _tick_chicken(delta: float) -> void:
	if not chicken_present:
		return
	if chicken_flutter > 0.0:
		chicken_flutter -= delta
		chicken_lx = move_toward(chicken_lx,
			signf(chicken_lx) * 1.5, delta * 1.6)
		if chicken_flutter <= 0.0:
			chicken_present = false
		return
	var st := _step_chicken(_chicken_state(), delta)
	chicken_lx = float(st[0])
	chicken_dir = float(st[1])
	chicken_pecking = bool(st[2])
	chicken_walk_left = float(st[3])
	chicken_peck_left = float(st[4])
	chicken_seg = int(st[5])

# ------------------------------------------------------------ input
func press(pos: Vector2) -> void:
	if phase != PH_AIM:
		return
	dragging = true
	drag_start = pos
	drag_now = pos
	ball_lx = clampf((pos.x - W() * 0.5) / _half_w(0.02), -0.85, 0.85)
	spin = 0.0
	power = 0.0

func drag(pos: Vector2, _rel: Vector2) -> void:
	if not dragging or phase != PH_AIM:
		return
	drag_now = pos
	spin = clampf((pos.x - drag_start.x) / 170.0, -1.0, 1.0)
	power = clampf((drag_start.y - pos.y) / 300.0, 0.0, 1.0)

func release(_pos: Vector2) -> void:
	if not dragging or phase != PH_AIM:
		return
	dragging = false
	if power < 0.14:
		spin = 0.0
		power = 0.0
		sfx("tap", 1.0)
		return
	phase = PH_ROLL
	ball_vx = spin * 0.12
	ball_speed = 0.40 + power * 0.58
	ball_down_before = 10 - _standing_count()
	hay_bounces = 0
	roll_time = 0.0
	sfx("shoot", 0.55 + power * 0.5)
	buzz(22)
	burst(_screen(ball_lx, ball_t) + Vector2(0, 36),
		Color(0.85, 0.70, 0.45), 14, 170.0)

# ------------------------------------------------------------ simulation
func tick_game(delta: float) -> void:
	msg_t = maxf(0.0, msg_t - delta)
	_tick_chicken(delta)
	_update_pins(delta)
	if phase == PH_ROLL:
		roll_time += delta
		var prev_t := ball_t
		ball_speed = maxf(0.30, ball_speed - delta * 0.045)
		ball_t += ball_speed * delta
		# hook bites late on packed earth
		if ball_t > 0.42:
			ball_vx += spin * 1.15 * delta
		ball_vx *= exp(-0.6 * delta)
		ball_lx += ball_vx * delta
		# hay bales instead of gutters: bounce back, slower, scrambled
		if absf(ball_lx) > 1.02 and ball_t < 0.80:
			var side := signf(ball_lx)
			ball_lx = side * 1.0
			ball_vx = -side * maxf(0.20, absf(ball_vx) * 0.5)
			ball_speed *= 0.86
			hay_bounces += 1
			if hay_bounces == 1:
				msg = "Off the hay bales!"
				msg_t = 1.3
			sfx("bounce", 0.65)
			buzz(18)
			burst(_screen(ball_lx, ball_t), Color(0.95, 0.80, 0.40), 16, 210.0)
		_check_chicken(prev_t)
		_check_ball_hits()
		if ball_t >= 1.05 or roll_time > 3.4:
			phase = PH_SETTLE
			settle_t = 1.0
	elif phase == PH_SETTLE:
		settle_t -= delta
		if settle_t <= 0.0:
			_after_ball()

func _check_chicken(prev_t: float) -> void:
	if not chicken_present or chicken_resolved or chicken_flutter > 0.0:
		return
	if prev_t >= chicken_t or ball_t < chicken_t:
		return
	chicken_resolved = true
	var dist := absf(ball_lx - chicken_lx)
	if dist < 0.20:
		var dir := signf(ball_lx - chicken_lx)
		if dir == 0.0:
			dir = 1.0
		ball_vx += dir * 0.62
		ball_speed *= 0.70
		chicken_flutter = 0.9
		var at := _screen(ball_lx, ball_t)
		popup(Vector2(clampf(at.x, 200.0, 520.0), at.y - 78.0),
			"Chicken! Deflected", Color.WHITE)
		burst(at + Vector2(0, -30), Color(1, 1, 1), 20, 240.0)
		sfx("pop", 1.7)
		buzz(42)
		do_shake(4.0)
	elif dist < 0.44:
		add_score(15)
		var side_x := 168.0 if ball_lx < chicken_lx else 552.0
		popup(Vector2(side_x, 700), "Dodged! +15", accent2())
		sfx("collect", 1.25)

func _check_ball_hits() -> void:
	var reach := 0.205
	for i in pins.size():
		var p: Dictionary = pins[i]
		if not bool(p["standing"]):
			continue
		if ball_t < float(p["t"]) - 0.012:
			continue
		var dx := absf(ball_lx - float(p["x"]))
		if dx < reach:
			var dir := signf(float(p["x"]) - ball_lx)
			var strength := clampf((ball_speed - 0.30) / 0.52, 0.25, 1.0)
			_knock(i, dir if dir != 0.0 else 1.0, strength)
			ball_vx += -dir * 0.09
			ball_speed = maxf(0.30, ball_speed - 0.035)
		elif dx < reach + 0.10 and float(p["wobble"]) <= 0.0:
			p["wobble"] = 0.5
			p["will_fall"] = dx < reach + 0.02
			sfx("bounce", 1.2)

func _knock(i: int, dir: float, strength: float) -> void:
	var p: Dictionary = pins[i]
	if not bool(p["standing"]):
		return
	p["standing"] = false
	p["wobble"] = 0.0
	p["fall"] = 0.0
	p["dir"] = dir
	add_score(10)
	var at := _screen(float(p["x"]), float(p["t"]))
	burst(at + Vector2(0, -34), Color(0.85, 0.88, 0.92), 10, 190.0)
	sfx("hit", rng.randf_range(0.8, 1.15))
	buzz(16)
	# a toppling churn leans on its neighbours: they wobble, and
	# the close ones go over a beat later (the chain reaction)
	for j in pins.size():
		var q: Dictionary = pins[j]
		if not bool(q["standing"]) or float(q["wobble"]) > 0.0:
			continue
		var dx := float(q["x"]) - float(p["x"])
		var dt := (float(q["t"]) - float(p["t"])) * 3.0
		var dist := sqrt(dx * dx + dt * dt)
		if dist < 0.40 and dx * dir > -0.12:
			q["wobble"] = 0.20
			# heavy churns: only a driven ball's chain carries far
			q["will_fall"] = dist < 0.16 + 0.28 * strength
			q["dir"] = dir
			q["str"] = strength * 0.65

func _update_pins(delta: float) -> void:
	for i in pins.size():
		var p: Dictionary = pins[i]
		if bool(p["cleared"]):
			continue
		if bool(p["standing"]):
			if float(p["wobble"]) > 0.0:
				p["wobble"] = float(p["wobble"]) - delta
				if float(p["wobble"]) <= 0.0 and bool(p["will_fall"]):
					_knock(i, float(p["dir"]), float(p["str"]))
			continue
		p["fall"] = minf(1.0, float(p["fall"]) + delta * 3.2)

func _after_ball() -> void:
	var down := 10 - _standing_count()
	var this_ball := down - ball_down_before
	if this_ball > 0:
		popup(Vector2(W() * 0.5, 560), "+%d churns" % (this_ball * 10), accent2())
	if ball_no == 1 and down == 10:
		add_score(40)
		msg = "STRIKE! +40"
		msg_t = 1.9
		sfx("levelup", 1.0)
		burst(Vector2(W() * 0.5, 430), accent2(), 34, 350.0)
		burst(Vector2(W() * 0.5, 430), Color.WHITE, 22, 280.0)
		do_shake(5.0)
		_end_frame()
		return
	if ball_no == 1:
		ball_no = 2
		for p in pins:
			if not bool(p["standing"]):
				p["cleared"] = true
		msg = "%d down — %d standing. Ball 2!" % [down, _standing_count()]
		msg_t = 1.6
		_reset_ball()
		return
	if down == 10:
		add_score(25)
		msg = "SPARE! +25"
		msg_t = 1.8
		sfx("success", 1.0)
	_end_frame()

func _end_frame() -> void:
	if frame_no >= frames_total:
		phase = PH_DONE
		_round_finish()
		if score >= target_score:
			game_over(true, "League champion! %d points, target was %d." % [score, target_score])
		else:
			game_over(false, "%d points — the league target was %d. Time it past the chicken!" % [score, target_score])
		return
	frame_no += 1
	_new_frame()

func hud_text() -> String:
	return "Frame %d/6 • B%d" % [frame_no, ball_no]

# ---------------------------------------------------------------- drawing
func _draw_churn(c: Control, base: Vector2, s: float, tilt: float,
		alpha: float) -> void:
	var body := Color(0.82, 0.86, 0.90, alpha)
	var shade := Color(0.55, 0.62, 0.70, alpha)
	c.draw_circle(base + Vector2(0, 4), s * 0.66, Color(0.15, 0.20, 0.10, 0.30 * alpha))
	var lean := Vector2(sin(tilt), 0) * s * 1.05
	var profile: Array = [[-0.58, 0.0], [-0.62, -0.35], [-0.55, -1.05],
		[-0.38, -1.42], [-0.34, -1.78], [-0.42, -1.94], [-0.40, -2.12],
		[0.40, -2.12], [0.42, -1.94], [0.34, -1.78], [0.38, -1.42],
		[0.55, -1.05], [0.62, -0.35], [0.58, 0.0]]
	var pts := PackedVector2Array()
	for pt in profile:
		var pv: Array = pt
		var frac := -float(pv[1]) / 2.12
		pts.append(base + Vector2(float(pv[0]) * s, float(pv[1]) * s) + lean * frac)
	c.draw_polygon(pts, PackedColorArray([body]))
	for i in pts.size():
		c.draw_line(pts[i], pts[(i + 1) % pts.size()], shade, 2.5, true)
	# lid, red band, side handles, metal sheen
	var lid_c := base + Vector2(0, -2.16 * s) + lean
	rrect(c, Rect2(lid_c + Vector2(-0.46 * s, -0.14 * s), Vector2(0.92 * s, 0.28 * s)),
		int(s * 0.10), Color(accent(), alpha))
	var band_c := base + Vector2(0, -1.22 * s) + lean * 0.58
	rrect(c, Rect2(band_c + Vector2(-0.50 * s, -0.13 * s), Vector2(1.0 * s, 0.26 * s)),
		int(s * 0.08), Color(accent(), alpha))
	for side in [-1.0, 1.0]:
		var hc := base + Vector2(side * 0.62 * s, -1.55 * s) + lean * 0.73
		c.draw_arc(hc, s * 0.24, -PI * 0.55, PI * 0.55, 14, shade, 4.5, true)
	c.draw_line(base + Vector2(-0.34 * s, -0.18 * s),
		base + Vector2(-0.24 * s, -1.85 * s) + lean * 0.87,
		Color(1, 1, 1, 0.85 * alpha), 4.5, true)

func _draw_ball(c: Control, p: Vector2, r: float) -> void:
	# the league pumpkin ball
	c.draw_circle(p + Vector2(0, r * 0.68), r * 0.92, Color(0.10, 0.16, 0.06, 0.40))
	c.draw_circle(p, r, Color(0.94, 0.48, 0.12))
	c.draw_arc(p, r, 0, TAU, 40, Color(0.72, 0.32, 0.06), 3.5, true)
	var rot := ball_t * 9.0
	for i in 5:
		var off := sin(rot + float(i) * TAU / 5.0) * r * 0.72
		var pts := PackedVector2Array()
		for k in 13:
			var a := -PI * 0.5 + float(k) / 12.0 * PI
			pts.append(p + Vector2(off * cos(a), sin(a) * r * 0.96))
		c.draw_polyline(pts, Color(0.78, 0.36, 0.07, 0.8), 3.5, true)
	rrect(c, Rect2(p + Vector2(-r * 0.13, -r * 1.18), Vector2(r * 0.26, r * 0.30)),
		int(r * 0.10), Color(0.30, 0.52, 0.22))
	c.draw_circle(p + Vector2(-r * 0.34, -r * 0.40), r * 0.22,
		Color(1, 1, 1, 0.55))

func _draw_chicken(c: Control, pos: Vector2, s: float, dir: float,
		peck: float, flutter: float) -> void:
	var white := Color(0.98, 0.97, 0.94)
	var shade := Color(0.88, 0.85, 0.78)
	c.draw_circle(pos + Vector2(0, s * 0.62), s * 0.72, Color(0, 0, 0, 0.22))
	var lift := flutter * s * 0.9
	var body_c := pos + Vector2(0, -lift)
	# tail feathers
	for i in 3:
		var a := -0.7 + float(i) * 0.45
		c.draw_line(body_c + Vector2(-dir * s * 0.55, -s * 0.25),
			body_c + Vector2(-dir * s * (0.95 + 0.25 * cos(a)),
				-s * (0.55 + 0.35 * sin(a + 0.7))),
			shade, s * 0.20, true)
	# body
	var body := PackedVector2Array()
	for i in 24:
		var a := TAU * float(i) / 24.0
		body.append(body_c + Vector2(cos(a) * s * 0.72, sin(a) * s * 0.54 - s * 0.18))
	c.draw_polygon(body, PackedColorArray([white]))
	c.draw_arc(body_c + Vector2(0, -s * 0.18), s * 0.66, 0.15 * PI, 0.85 * PI,
		20, shade, 3.0, true)
	# wing: folded, or flapping hard when fluttering
	if flutter > 0.0:
		var flap := sin(time_alive * 34.0) * s * 0.5
		c.draw_polygon(PackedVector2Array([
			body_c + Vector2(-dir * s * 0.1, -s * 0.35),
			body_c + Vector2(-dir * s * 0.95, -s * 0.95 - flap),
			body_c + Vector2(dir * s * 0.25, -s * 0.55)]),
			PackedColorArray([shade]))
	else:
		c.draw_arc(body_c + Vector2(-dir * s * 0.08, -s * 0.20), s * 0.38,
			0.1 * PI, 0.95 * PI, 18, shade, 4.0, true)
	# head on a neck that dips to peck
	var head := body_c + Vector2(dir * s * (0.62 + peck * 0.30),
		-s * (0.78 - peck * 0.62))
	c.draw_line(body_c + Vector2(dir * s * 0.42, -s * 0.42), head, white, s * 0.30, true)
	c.draw_circle(head, s * 0.34, white)
	c.draw_circle(head + Vector2(-s * 0.10, -s * 0.34), s * 0.16, accent())
	c.draw_circle(head + Vector2(s * 0.12, -s * 0.36), s * 0.18, accent())
	c.draw_circle(head + Vector2(dir * s * 0.10, s * 0.22), s * 0.13, accent())
	c.draw_polygon(PackedVector2Array([
		head + Vector2(dir * s * 0.28, -s * 0.08),
		head + Vector2(dir * s * 0.62, s * 0.06),
		head + Vector2(dir * s * 0.26, s * 0.18)]),
		PackedColorArray([accent2()]))
	c.draw_circle(head + Vector2(dir * s * 0.08, -s * 0.08), s * 0.07,
		Color(0.10, 0.10, 0.12))
	# legs: stepping while she walks, dangling in a flutter
	var step := sin(time_alive * 11.0) * s * 0.22 if flutter <= 0.0 else 0.0
	for i in 2:
		var lx := (float(i) - 0.5) * s * 0.5
		var foot := pos + Vector2(lx + step * (1.0 if i == 0 else -1.0),
			s * 0.62 - lift * 0.55)
		c.draw_line(body_c + Vector2(lx, s * 0.30), foot, accent2(), 4.5, true)
		c.draw_line(foot, foot + Vector2(dir * s * 0.20, 0), accent2(), 4.0, true)

func _draw_bale(c: Control, center: Vector2, wdt: float, hgt: float) -> void:
	rrect(c, Rect2(center - Vector2(wdt, hgt) * 0.5, Vector2(wdt, hgt)),
		int(hgt * 0.42), Color(0.93, 0.76, 0.36), Color(0.72, 0.54, 0.20), 3)
	for i in 3:
		var rr := hgt * (0.34 - float(i) * 0.10)
		c.draw_arc(center, rr, 0, TAU, 28, Color(0.78, 0.59, 0.22), 3.5, true)
	c.draw_line(center + Vector2(-wdt * 0.42, -hgt * 0.30),
		center + Vector2(wdt * 0.42, -hgt * 0.30), Color(0.72, 0.54, 0.20), 3.0, true)
	c.draw_line(center + Vector2(-wdt * 0.42, hgt * 0.30),
		center + Vector2(wdt * 0.42, hgt * 0.30), Color(0.72, 0.54, 0.20), 3.0, true)

func draw_game(c: Control) -> void:
	var w := W()
	var h := H()
	var cx := w * 0.5
	# --- sky, sun, clouds
	c.draw_rect(Rect2(0, 96, w, 260), Color(0.55, 0.82, 0.94))
	c.draw_circle(Vector2(96, 168), 34, Color(1.0, 0.88, 0.48))
	c.draw_circle(Vector2(96, 168), 48, Color(1.0, 0.90, 0.55, 0.35))
	for i in 3:
		var clx := fmod(140.0 + float(i) * 260.0 + time_alive * 9.0, 860.0) - 70.0
		var cly := 150.0 + float(i % 2) * 52.0
		for k in 3:
			c.draw_circle(Vector2(clx + float(k - 1) * 34.0, cly + absf(float(k - 1)) * 7.0),
				26.0 - absf(float(k - 1)) * 6.0, Color(1, 1, 1, 0.92))
	# --- silo + barn behind the churns
	rrect(c, Rect2(56, 232, 84, 244), 10, Color(0.72, 0.76, 0.80),
		Color(0.52, 0.57, 0.62), 3)
	c.draw_arc(Vector2(98, 236), 42, PI, TAU, 24, Color(0.60, 0.65, 0.70), 20.0, true)
	for i in 4:
		c.draw_line(Vector2(56, 292 + i * 48), Vector2(140, 292 + i * 48),
			Color(0.58, 0.63, 0.68), 4.0, true)
	c.draw_rect(Rect2(176, 318, 368, 164), Color(0.78, 0.24, 0.19))
	for i in 6:
		c.draw_line(Vector2(196 + i * 62, 318), Vector2(196 + i * 62, 482),
			Color(0.68, 0.19, 0.15), 5.0, true)
	c.draw_polygon(PackedVector2Array([Vector2(156, 322), Vector2(268, 238),
		Vector2(452, 238), Vector2(564, 322)]),
		PackedColorArray([Color(0.45, 0.28, 0.18)]))
	c.draw_line(Vector2(156, 322), Vector2(564, 322), Color(0.97, 0.94, 0.88), 8.0, true)
	rrect(c, Rect2(316, 268, 88, 64), 8, Color(0.97, 0.94, 0.88),
		Color(0.68, 0.19, 0.15), 5)
	c.draw_line(Vector2(316, 268), Vector2(404, 332), Color(0.68, 0.19, 0.15), 6.0, true)
	c.draw_line(Vector2(404, 268), Vector2(316, 332), Color(0.68, 0.19, 0.15), 6.0, true)
	for wx in [214.0, 470.0]:
		rrect(c, Rect2(wx, 356, 52, 52), 6, Color(0.62, 0.80, 0.92),
			Color(0.97, 0.94, 0.88), 5)
	# apple tree right
	c.draw_line(Vector2(642, 482), Vector2(642, 372), Color(0.42, 0.28, 0.16), 17.0, true)
	for i in 5:
		var tp := Vector2(642, 330) + Vector2(sin(float(i) * 2.4) * 44.0,
			cos(float(i) * 1.9) * 30.0)
		c.draw_circle(tp, 42, Color(0.24, 0.58, 0.30))
	for i in 7:
		c.draw_circle(Vector2(642, 330) + Vector2(sin(float(i) * 3.1) * 52.0,
			cos(float(i) * 2.3) * 40.0), 8, accent())
	# sign
	rrect(c, Rect2(80, 108, w - 160, 76), 20, Color(0.30, 0.19, 0.11, 0.97),
		accent2(), 3)
	dtext(c, "FARMYARD LEAGUE", Vector2(cx, 136), 36, Color(1.0, 0.92, 0.78))
	dtext(c, "Target %d  •  Lv %d  •  mind the chicken" % [target_score, level],
		Vector2(cx, 168), 25, Color.WHITE, false)
	# --- grass + fence
	c.draw_rect(Rect2(0, 470, w, h - 470), Color(0.36, 0.66, 0.30))
	for i in 6:
		c.draw_rect(Rect2(i * w / 6.0, 470, w / 6.0, h - 470),
			Color(0.38, 0.68, 0.32) if i % 2 == 0 else Color(0.34, 0.63, 0.28))
	for i in 9:
		var fx := 26.0 + float(i) * 84.0
		if fx > 150.0 and fx < 570.0:
			continue
		rrect(c, Rect2(fx - 7, 452, 14, 74), 5, Color(0.52, 0.36, 0.20))
	c.draw_line(Vector2(0, 478), Vector2(168, 478), Color(0.58, 0.41, 0.24), 9.0, true)
	c.draw_line(Vector2(552, 478), Vector2(w, 478), Color(0.58, 0.41, 0.24), 9.0, true)
	# --- straw troughs + packed-earth lane
	for side in [-1.0, 1.0]:
		c.draw_polygon(PackedVector2Array([
			Vector2(_sx(side * 1.0, 0), _lane_y(0) + 76),
			Vector2(_sx(side * 1.34, 0), _lane_y(0) + 76),
			Vector2(_sx(side * 1.34, 1), _lane_y(1)),
			Vector2(_sx(side * 1.0, 1), _lane_y(1))]),
			PackedColorArray([Color(0.88, 0.72, 0.38)]))
	c.draw_polygon(PackedVector2Array([
		Vector2(_sx(-1, 0), _lane_y(0) + 76), Vector2(_sx(1, 0), _lane_y(0) + 76),
		Vector2(_sx(1, 1), _lane_y(1)), Vector2(_sx(-1, 1), _lane_y(1))]),
		PackedColorArray([Color(0.76, 0.58, 0.38)]))
	for i in range(-2, 3):
		c.draw_line(_screen(float(i) * 0.4, 0.0) + Vector2(0, 70),
			_screen(float(i) * 0.4, 1.0), Color(0.68, 0.50, 0.32, 0.65), 4.0, true)
	for st in straw:
		var p := _screen(float(st["lx"]), float(st["t"]))
		var d := Vector2(cos(float(st["a"])), sin(float(st["a"]))) \
			* lerpf(17.0, 9.0, float(st["t"]))
		c.draw_line(p - d, p + d, Color(0.92, 0.78, 0.44, 0.8), 3.0, true)
	for i in range(-2, 3):
		var p := _screen(float(i) * 0.36, 0.30)
		c.draw_polygon(PackedVector2Array([p + Vector2(-9, 16), p + Vector2(9, 16),
			p + Vector2(0, -18)]), PackedColorArray([Color(0.97, 0.94, 0.86, 0.75)]))
	# churn deck
	c.draw_polygon(PackedVector2Array([
		Vector2(_sx(-1.05, 0.80), _lane_y(0.80)), Vector2(_sx(1.05, 0.80), _lane_y(0.80)),
		Vector2(_sx(1.05, 1.0), _lane_y(1.0)), Vector2(_sx(-1.05, 1.0), _lane_y(1.0))]),
		PackedColorArray([Color(0.70, 0.52, 0.33)]))
	# hay bales lining both sides (the bumpers)
	for side in [-1.0, 1.0]:
		for k in 6:
			var bt := 0.06 + float(k) * 0.17
			var bp := _screen(side * 1.24, bt)
			_draw_bale(c, bp, lerpf(98.0, 56.0, bt), lerpf(66.0, 40.0, bt))
	# chicken crossing band
	if chicken_present and phase != PH_DONE:
		var by := _lane_y(chicken_t)
		var x0 := _sx(-1.05, chicken_t)
		var x1 := _sx(1.05, chicken_t)
		var dash_x := x0
		while dash_x < x1:
			c.draw_line(Vector2(dash_x, by), Vector2(minf(dash_x + 22.0, x1), by),
				Color(accent2(), 0.75), 5.0, true)
			dash_x += 36.0
	# --- churns, back row first
	for i in range(pins.size() - 1, -1, -1):
		var p: Dictionary = pins[i]
		if bool(p["cleared"]):
			continue
		var base := _screen(float(p["x"]), float(p["t"]))
		var s := lerpf(34.0, 27.0, float(p["t"]))
		if bool(p["standing"]):
			var tilt := 0.0
			if float(p["wobble"]) > 0.0:
				tilt = sin(time_alive * 26.0) * 0.15 \
					* clampf(float(p["wobble"]) / 0.5, 0.0, 1.0)
			_draw_churn(c, base, s, tilt, 1.0)
		else:
			_draw_churn(c, base, s, float(p["fall"]) * 1.30 * float(p["dir"]), 0.95)
	# --- the chicken herself
	if chicken_present and phase != PH_DONE:
		var cp := _screen(clampf(chicken_lx, -1.5, 1.5), chicken_t)
		var cs := lerpf(52.0, 34.0, chicken_t)
		var peck := 0.0
		if chicken_pecking:
			peck = 0.5 + 0.5 * sin(time_alive * 9.0)
		var flutter := clampf(chicken_flutter / 0.9, 0.0, 1.0)
		_draw_chicken(c, cp, cs, chicken_dir, peck, flutter)
		if chicken_flutter > 0.0:
			dtext(c, "!", cp + Vector2(0, -cs * 1.9), 44, accent())
	# aim preview: hook, hay bounce and where the chicken will be
	if phase == PH_AIM and dragging and power > 0.05:
		var lx := ball_lx
		var vx := spin * 0.12
		var t := 0.02
		var speed := 0.40 + power * 0.58
		var st := _chicken_state()
		var ghost_shown := false
		var dt := 1.0 / 45.0
		for step in 80:
			var prev_t := t
			speed = maxf(0.30, speed - dt * 0.045)
			t += speed * dt
			if t > 0.42:
				vx += spin * 1.15 * dt
			vx *= exp(-0.6 * dt)
			lx += vx * dt
			if absf(lx) > 1.02 and t < 0.80:
				var side := signf(lx)
				lx = side * 1.0
				vx = -side * maxf(0.20, absf(vx) * 0.5)
				speed *= 0.86
			if chicken_present and not ghost_shown:
				st = _step_chicken(st, dt)
				if prev_t < chicken_t and t >= chicken_t:
					ghost_shown = true
					var gp := _screen(clampf(float(st[0]), -1.3, 1.3), chicken_t)
					var danger := absf(lx - float(st[0])) < 0.20
					c.draw_arc(gp + Vector2(0, -26), 40, 0, TAU, 36,
						accent() if danger else Color(0.35, 0.95, 0.55), 5.0, true)
					if danger:
						c.draw_line(gp + Vector2(-26, -52), gp + Vector2(26, 0),
							accent(), 6.0, true)
						c.draw_line(gp + Vector2(26, -52), gp + Vector2(-26, 0),
							accent(), 6.0, true)
			if step % 2 == 0:
				c.draw_circle(_screen(clampf(lx, -1.2, 1.2), minf(t, 1.0)),
					6.5 - step * 0.06, Color(accent2(), 0.92 - step * 0.011))
			if t > 0.98:
				break
	# ball
	if phase != PH_DONE:
		var bp := _screen(ball_lx, ball_t)
		var br := lerpf(46.0, 21.0, clampf(ball_t, 0.0, 1.0))
		if phase == PH_AIM:
			c.draw_arc(bp, br + 12.0 + sin(time_alive * 5.0) * 3.0, 0, TAU, 40,
				Color(accent2(), 0.9), 4.0, true)
		_draw_ball(c, bp, br)
	# --- meters / prompts
	if phase == PH_AIM and dragging:
		var pb := Rect2(w - 94, 740, 44, 270)
		rrect(c, pb, 20, Color(0, 0, 0, 0.5))
		rrect(c, Rect2(pb.position + Vector2(5, pb.size.y * (1.0 - power) + 5),
			Vector2(34, maxf(0.0, pb.size.y * power - 10))), 15, accent())
		rrect(c, Rect2(pb.get_center().x - 42, pb.position.y - 40, 84, 36), 18,
			Color(0, 0, 0, 0.55))
		dtext(c, "PWR", Vector2(pb.get_center().x, pb.position.y - 22), 25, Color.WHITE)
		var sb := Rect2(50, 740, 44, 270)
		rrect(c, sb, 20, Color(0, 0, 0, 0.5))
		c.draw_line(sb.get_center() + Vector2(-12, 0), sb.get_center() + Vector2(12, 0),
			Color.WHITE, 3.0, true)
		c.draw_circle(sb.get_center() + Vector2(0, spin * 118.0), 14, accent2())
		rrect(c, Rect2(sb.get_center().x - 50, sb.position.y - 40, 100, 36), 18,
			Color(0, 0, 0, 0.55))
		dtext(c, "HOOK", Vector2(sb.get_center().x, sb.position.y - 22), 25, Color.WHITE)
	elif phase == PH_AIM:
		rrect(c, Rect2(cx - 276, 1006, 552, 52), 24, Color(0, 0, 0, 0.45))
		dtext(c, "Tap to position • swipe up to bowl", Vector2(cx, 1033), 28, Color.WHITE)
	elif phase == PH_ROLL and chicken_present and not chicken_resolved:
		rrect(c, Rect2(cx - 196, 1006, 392, 52), 24, Color(0, 0, 0, 0.58))
		dtext(c, "Mind the chicken!", Vector2(cx, 1033), 29, accent2())
	# frame pips
	for i in frames_total:
		var p := Vector2(w - 212.0 + float(i) * 36.0, 216)
		var colr := Color(accent2(), 0.95) if i + 1 == frame_no else \
			(Color(0.35, 0.95, 0.6, 0.9) if i + 1 < frame_no else Color(1, 1, 1, 0.55))
		c.draw_circle(p, 15.0, colr)
		dtext(c, str(i + 1), p, 23, Color(0.16, 0.12, 0.06))
	if msg_t > 0.0 and msg != "":
		rrect(c, Rect2(50, 240, w - 100, 50), 24, Color(0, 0, 0, 0.58))
		dtext(c, msg, Vector2(cx, 265), 30, accent2())

func draw_menu_art(c: Control) -> void:
	var center := Vector2(W() * 0.5, H() * 0.365 + sin(time_alive * 2.2) * 6.0)
	c.draw_circle(center, 126, Color(accent2(), 0.20))
	c.draw_arc(center, 126, 0, TAU, 48, Color(1, 1, 1, 0.4), 3.0, true)
	# mini barn
	c.draw_rect(Rect2(center + Vector2(-150, -66), Vector2(300, 132)),
		Color(0.78, 0.24, 0.19))
	c.draw_polygon(PackedVector2Array([center + Vector2(-168, -62),
		center + Vector2(-84, -128), center + Vector2(84, -128),
		center + Vector2(168, -62)]), PackedColorArray([Color(0.45, 0.28, 0.18)]))
	c.draw_line(center + Vector2(-168, -62), center + Vector2(168, -62),
		Color(0.97, 0.94, 0.88), 7.0, true)
	rrect(c, Rect2(center + Vector2(-34, -108), Vector2(68, 50)), 7,
		Color(0.97, 0.94, 0.88), Color(0.68, 0.19, 0.15), 4)
	c.draw_line(center + Vector2(-34, -108), center + Vector2(34, -58),
		Color(0.68, 0.19, 0.15), 5.0, true)
	c.draw_line(center + Vector2(34, -108), center + Vector2(-34, -58),
		Color(0.68, 0.19, 0.15), 5.0, true)
	# earth lane sliver with hay bales
	c.draw_polygon(PackedVector2Array([center + Vector2(-92, 146),
		center + Vector2(92, 146), center + Vector2(58, 40),
		center + Vector2(-58, 40)]), PackedColorArray([Color(0.76, 0.58, 0.38)]))
	_draw_bale(c, center + Vector2(-112, 116), 76, 52)
	_draw_bale(c, center + Vector2(112, 116), 76, 52)
	_draw_bale(c, center + Vector2(-84, 52), 54, 38)
	_draw_bale(c, center + Vector2(84, 52), 54, 38)
	# churn rack, one toppled
	var spots: Array = [Vector2(0, 62), Vector2(-44, 36), Vector2(44, 36),
		Vector2(-82, 12), Vector2(0, 12), Vector2(82, 12)]
	for i in range(spots.size() - 1, -1, -1):
		var sp: Vector2 = spots[i]
		_draw_churn(c, center + sp, 25.0, 0.0, 1.0)
	_draw_churn(c, center + Vector2(104, 84), 23.0, 1.25, 0.95)
	# the chicken, mid-crossing, and the pumpkin ball
	_draw_chicken(c, center + Vector2(-58, 108), 40.0, 1.0,
		0.5 + 0.5 * sin(time_alive * 3.0), 0.0)
	_draw_ball(c, center + Vector2(38, 122), 29)
	c.draw_polygon(star_points(center + Vector2(-150, -138), 17, 8),
		PackedColorArray([accent2()]))

func selftest_step(_i: int) -> void:
	if phase == PH_ROLL or phase == PH_SETTLE or phase == PH_DONE:
		return
	if phase != PH_AIM:
		return
	bot_wait += 1
	if bot_stage == 0:
		if bot_wait < 8:
			return
		# search start + hook + power, simulating the earth-lane
		# hook, hay-bale bounces and the chicken's exact wander
		# (advanced by the hold time before release)
		var best_value := -1e9
		var best_hit := false
		for si in range(-8, 9):
			var start_lx := float(si) * 0.1
			for spi in range(-4, 5):
				var try_spin := float(spi) * 0.25
				for pw in [0.45, 0.65, 0.85]:
					var lx := start_lx
					var vx := try_spin * 0.12
					var t := 0.02
					var speed: float = 0.40 + float(pw) * 0.58
					var st := _chicken_state()
					var dt := 1.0 / 60.0
					for pre in 12:
						st = _step_chicken(st, dt)
					var hit_set: Array[int] = []
					var chicken_hit := false
					var dodged := false
					var bounces := 0
					var resolved := not chicken_present
					for step in 120:
						var prev_t := t
						speed = maxf(0.30, speed - dt * 0.045)
						t += speed * dt
						if t > 0.42:
							vx += try_spin * 1.15 * dt
						vx *= exp(-0.6 * dt)
						lx += vx * dt
						if absf(lx) > 1.02 and t < 0.80:
							var side := signf(lx)
							lx = side * 1.0
							vx = -side * maxf(0.20, absf(vx) * 0.5)
							speed *= 0.86
							bounces += 1
						if not resolved:
							st = _step_chicken(st, dt)
							if prev_t < chicken_t and t >= chicken_t:
								resolved = true
								var dist := absf(lx - float(st[0]))
								if dist < 0.26:
									chicken_hit = true
									var dir := signf(lx - float(st[0]))
									vx += (dir if dir != 0.0 else 1.0) * 0.62
									speed *= 0.70
								elif dist < 0.44:
									dodged = true
						for pi in pins.size():
							var p: Dictionary = pins[pi]
							if not bool(p["standing"]) or pi in hit_set:
								continue
							if t >= float(p["t"]) - 0.012 \
									and absf(lx - float(p["x"])) < 0.215:
								hit_set.append(pi)
						if t > 1.02:
							break
					# churn topple-chain closure
					var reached: Array[int] = hit_set.duplicate()
					var grew := true
					while grew:
						grew = false
						for pi in pins.size():
							if pi in reached or not bool(pins[pi]["standing"]):
								continue
							for qi in reached:
								var dx := float(pins[pi]["x"]) - float(pins[qi]["x"])
								var dtt := (float(pins[pi]["t"])
									- float(pins[qi]["t"])) * 3.0
								if sqrt(dx * dx + dtt * dtt) < 0.37:
									reached.append(pi)
									grew = true
									break
					var value := float(reached.size()) * 10.0 \
						+ float(hit_set.size())
					if reached.size() >= 10 and ball_no == 1:
						value += 40.0
					if dodged:
						value += 15.0
					if chicken_hit:
						value -= 35.0
					value -= float(bounces) * 4.0
					value += float(pw) * 6.0  # heavy churns want pace
					if value > best_value:
						best_value = value
						best_hit = chicken_hit
						bot_start = start_lx
						bot_spin = try_spin
						bot_power = pw
		# if every line clips her, wait for her to wander clear
		if best_hit and bot_waited_total < 70:
			bot_waited_total += 14
			bot_wait = 0
			return
		var press_pos := Vector2(_sx(bot_start, 0.02), 1080)
		press(press_pos)
		drag(press_pos + Vector2(bot_spin * 170.0, -bot_power * 300.0),
			Vector2.ZERO)
		bot_stage = 1
		bot_wait = 0
	elif bot_stage == 1 and bot_wait >= 6:
		release(drag_now)
		bot_stage = 2
