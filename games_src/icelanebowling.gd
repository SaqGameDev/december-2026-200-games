# Ice Lane Bowling — bowling on a frozen lake lane with almost no
# friction. The ball barely slows down, so POWER is nearly useless:
# throw it hard and it skids past before your spin can bite, or
# rockets into the snow gutter. Spin is the real control — swipe
# with a curve to set it, then keep dragging left/right WHILE the
# ball glides to steer the curl all the way down the ice. Pins
# slide forever on the ice too, so one good clip starts long
# chain reactions (+5 per chain pin) and pins bounce off the
# rink boards back into the rack.
extends "res://scripts/core.gd"

# --- Patch Pass 3 (worker G): mid-session save/resume (game-local,
# user://round.cfg; no core change). Checkpoint semantics: BALL-START only, as #128 Farmyard Bowling
# League. Written when a ball is ready to throw (and on core
# save_game() calls in that phase): level, frame, ball, score and the
# standing/cleared pin rack. Quitting mid-roll resumes at the start
# of that ball with the rack as it was; pin points already banked in
# score stay banked.
# Pressing PLAY untouched resumes (the menu button relabels to
# RESUME ... so it is never silent); changing the level with the menu
# arrows, pause->Restart, and Play Again / Next Level all start fresh
# and abandon the save. Core Reset progress clears it. Corrupt/stale
# saves are validated field by field and discarded, never trusted.
# Completion (win or loss) clears it before game_over. Pristine
# sessions are not saved. Self-test mode bypasses resume.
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
		# Only core's Reset progress zeroes all four at once (a live
		# session implies total_plays >= 1), so this is a reset.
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
		if f >= lo and f <= hi and not is_nan(f) and not is_inf(f):
			return f
	return -99999.0

func _round_num(v: Variant, lo: float, hi: float) -> float:
	if v is int or v is float:
		var f := float(v)
		if f >= lo and f <= hi and not is_nan(f) and not is_inf(f):
			return f
	return -99999.0

func _round_eint(e: Array, i: int, lo: int, hi: int) -> int:
	if i < 0 or i >= e.size():
		return -9999
	var f := _round_num(e[i], float(lo), float(hi))
	if f == -99999.0 or float(int(f)) != f:
		return -9999
	return int(f)

func _round_efloat(e: Array, i: int, lo: float, hi: float) -> float:
	if i < 0 or i >= e.size():
		return -99999.0
	return _round_num(e[i], lo, hi)

func _round_pins_load(cf: ConfigFile) -> Array:
	var raw: Variant = cf.get_value("round", "pins", null)
	if not (raw is Array) or (raw as Array).size() != 10:
		return []
	var pins_s: Array = []
	for e_v in raw:
		if not (e_v is Array) or (e_v as Array).size() != 4:
			return []
		var e: Array = e_v
		var px := _round_efloat(e, 0, -1.5, 1.5)
		var pt := _round_efloat(e, 1, 0.0, 1.2)
		var standing := _round_eint(e, 2, 0, 1)
		var cleared := _round_eint(e, 3, 0, 1)
		if px == -99999.0 or pt == -99999.0 or standing == -9999 \
				or cleared == -9999 or (standing == 1 and cleared == 1):
			return []
		pins_s.append([px, pt, standing, cleared])
	return pins_s

func _round_resume_label(sv: Dictionary) -> String:
	return "▶  RESUME FRAME %d" % int(sv["frame"])

func _round_load() -> Dictionary:
	var cf := ConfigFile.new()
	if cf.load("user://round.cfg") != OK or _round_int(cf, "v", 1, 1) == -9999:
		return {}
	var lvl := _round_int(cf, "level", 1, 999)
	var frame := _round_int(cf, "frame", 1, 5)
	var balln := _round_int(cf, "ball", 1, 2)
	var scr := _round_int(cf, "score", 0, 1000000)
	var pins_s := _round_pins_load(cf)
	if lvl == -9999 or frame == -9999 or balln == -9999 or scr == -9999 \
			or pins_s.is_empty():
		return {}
	if balln == 1:
		for e in pins_s:
			if int(e[2]) != 1:
				return {}
	return {"level": lvl, "frame": frame, "ball": balln, "score": scr,
		"pins": pins_s}

func _round_save() -> void:
	if not _round_active or phase != PH_AIM:
		return
	if frame_no == 1 and ball_no == 1 and score == 0:
		return
	var pins_s: Array = []
	for p in pins:
		pins_s.append([float(p["x"]), float(p["t"]),
			1 if bool(p["standing"]) else 0,
			1 if bool(p["cleared"]) else 0])
	var cf := ConfigFile.new()
	cf.set_value("round", "v", 1)
	cf.set_value("round", "level", level)
	cf.set_value("round", "frame", frame_no)
	cf.set_value("round", "ball", ball_no)
	cf.set_value("round", "score", score)
	cf.set_value("round", "pins", pins_s)
	cf.save("user://round.cfg")

func _round_apply(sv: Dictionary) -> void:
	frame_no = int(sv["frame"])
	ball_no = int(sv["ball"])
	score = int(sv["score"])
	_rack_pins()
	for i in pins.size():
		var e: Array = sv["pins"][i]
		pins[i]["x"] = float(e[0])
		pins[i]["t"] = float(e[1])
		pins[i]["rx"] = float(e[0])
		pins[i]["rt"] = float(e[1])
		pins[i]["standing"] = int(e[2]) == 1
		pins[i]["cleared"] = int(e[3]) == 1
		if not bool(pins[i]["standing"]):
			pins[i]["fall"] = 1.0
	_reset_ball()
	msg = "Resumed — frame %d, ball %d" % [frame_no, ball_no]
	msg_t = 1.8

const PH_AIM := 0
const PH_ROLL := 1
const PH_SETTLE := 2
const PH_DONE := 3

var phase: int = PH_AIM
var frame_no: int = 1
var frames_total: int = 5
var ball_no: int = 1
var target_score: int = 300
var pins: Array = []            # pin dicts (see _rack_pins)
var ball_lx: float = 0.0        # lane coords: -1..1 across, t 0..1 down lane
var ball_t: float = 0.02
var ball_vx: float = 0.0
var ball_speed: float = 0.0
var spin: float = 0.0           # current steering spin -1..1
var power: float = 0.0
var gutter: bool = false
var roll_time: float = 0.0
var settle_t: float = 0.0
var dragging: bool = false
var drag_start := Vector2.ZERO
var drag_now := Vector2.ZERO
var steer_anchor := Vector2.ZERO
var steering: bool = false
var ball_down_before: int = 0   # pins already down when this ball was thrown
var chain_count: int = 0        # pins felled by sliding pins this ball
var msg: String = ""
var msg_t: float = 0.0
var bot_spin: float = 0.0
var scratches: Array = []

func game_config() -> Dictionary:
	return {
		"title": "Ice Lane Bowling",
		"subtitle": "Spin beats power on the ice.",
		"howto": "Bowling on a frozen lane with almost no friction. The ball barely slows down, so power is nearly useless: throw it hard and it skids straight past before your spin can bite — or rockets into the snow gutter.\n\nSpin is the real control. Tap to position the ball, SWIPE UP to bowl, curving the swipe for spin — then keep DRAGGING left and right while the ball glides to steer its curl all the way down the ice. A gentle throw with strong spin bends far more than a fast one.\n\nPins slide forever on the ice, so one good clip starts long chain reactions worth +5 a pin, and sliding pins bounce off the rink boards back into the rack.\n\n10 pins at 10 points each, two balls per frame. Strike = +40, spare = +25. Beat the target over 5 frames.",
		"hint": "Gentle throw, steer the spin",
		"motif": "icelane",
		"has_levels": true,
		"bg_top": Color(0.043, 0.165, 0.337), "bg_bot": Color(0.122, 0.392, 0.561),
		"accent": Color(0.373, 0.878, 1.0), "accent2": Color(1.0, 0.322, 0.431),
		"panel": Color(0.03, 0.10, 0.22, 0.94),
		"ink": Color(1, 1, 1),
	}

# ------------------------------------------------------------ lane mapping
func _lane_y(t: float) -> float:
	return lerpf(1152.0, 336.0, pow(clampf(t, 0.0, 1.0), 0.94))

func _half_w(t: float) -> float:
	return lerpf(238.0, 150.0, clampf(t, 0.0, 1.0))

func _sx(lx: float, t: float) -> float:
	return W() * 0.5 + lx * _half_w(t)

func _screen(lx: float, t: float) -> Vector2:
	return Vector2(_sx(lx, t), _lane_y(t))

func reset_game() -> void:
	var _sv := _round_take()
	if not _sv.is_empty():
		level = int(_sv["level"])
	_round_active = false
	frame_no = 1
	ball_no = 1
	frames_total = 5
	# Patch 10: cap target — 5 frames max ~925 (10x10+chain5+strike40
	# per frame); uncapped L25 target 1385 was unwinnable.
	target_score = 260 + mini(level, 6) * 45
	msg = ""
	msg_t = 0.0
	scratches.clear()
	var r := RandomNumberGenerator.new()
	r.seed = 10202 + level
	for i in 46:
		scratches.append({"lx": r.randf_range(-0.95, 0.95),
			"t": r.randf_range(0.03, 0.97), "a": r.randf_range(-0.5, 0.5),
			"len": r.randf_range(0.04, 0.13)})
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
				"x": px, "t": pt, "rx": px, "rt": pt,
				"vx": 0.0, "vt": 0.0, "standing": true, "cleared": false,
				"wobble": 0.0, "will_fall": false, "fall": 0.0,
			})

func _new_frame() -> void:
	_rack_pins()
	ball_no = 1
	_reset_ball()
	msg = "Frame %d — gentle, and steer!" % frame_no
	msg_t = 1.7

func _reset_ball() -> void:
	phase = PH_AIM
	ball_lx = 0.0
	ball_t = 0.02
	ball_vx = 0.0
	ball_speed = 0.0
	spin = 0.0
	power = 0.0
	gutter = false
	roll_time = 0.0
	dragging = false
	steering = false
	chain_count = 0
	_round_save()

func _standing_count() -> int:
	var n := 0
	for p in pins:
		if bool(p["standing"]):
			n += 1
	return n

# ------------------------------------------------------------ input
func press(pos: Vector2) -> void:
	if phase == PH_ROLL:
		# touch down to steer: drag left/right to curl the ball
		steering = true
		steer_anchor = pos
		return
	if phase != PH_AIM:
		return
	dragging = true
	drag_start = pos
	drag_now = pos
	ball_lx = clampf((pos.x - W() * 0.5) / _half_w(0.02), -0.85, 0.85)
	spin = 0.0
	power = 0.0

func drag(pos: Vector2, _rel: Vector2) -> void:
	if phase == PH_ROLL and steering:
		spin = clampf((pos.x - steer_anchor.x) / 150.0, -1.0, 1.0)
		return
	if not dragging or phase != PH_AIM:
		return
	drag_now = pos
	spin = clampf((pos.x - drag_start.x) / 170.0, -1.0, 1.0)
	power = clampf((drag_start.y - pos.y) / 300.0, 0.0, 1.0)

func release(_pos: Vector2) -> void:
	if phase == PH_ROLL:
		steering = false
		spin *= 0.35        # let go and the curl mostly dies
		return
	if not dragging or phase != PH_AIM:
		return
	dragging = false
	if power < 0.14:
		spin = 0.0
		power = 0.0
		sfx("tap", 1.0)
		return
	phase = PH_ROLL
	ball_vx = 0.0
	# ice: speed is set at release and barely decays from here
	ball_speed = 0.42 + power * 0.62
	ball_down_before = 10 - _standing_count()
	chain_count = 0
	roll_time = 0.0
	sfx("shoot", 0.55 + power * 0.5)
	buzz(22)
	burst(_screen(ball_lx, ball_t) + Vector2(0, 34), Color(0.85, 0.95, 1.0), 14, 160.0)
	if power > 0.78:
		msg = "Too hot! Spin can't bite!"
		msg_t = 1.3

# ------------------------------------------------------------ simulation
func _spin_authority() -> float:
	# the faster the ball skids, the less the spin can bend it
	return 1.30 / (0.55 + ball_speed)

func tick_game(delta: float) -> void:
	msg_t = maxf(0.0, msg_t - delta)
	_update_pins(delta)
	if phase == PH_ROLL:
		roll_time += delta
		# almost no friction: a whisper of decay, pins barely slow it
		ball_speed = maxf(0.30, ball_speed - delta * 0.012)
		ball_t += ball_speed * delta
		if not gutter:
			# spin curls from the very start on ice — no late hook
			ball_vx += spin * _spin_authority() * delta
			ball_vx *= exp(-0.25 * delta)
			ball_lx += ball_vx * delta
			if absf(ball_lx) > 1.04 and ball_t < 0.80:
				gutter = true
				ball_lx = signf(ball_lx) * 1.17
				ball_vx = 0.0
				msg = "INTO THE SNOW GUTTER!"
				msg_t = 1.5
				sfx("fail", 0.9)
				burst(_screen(ball_lx, ball_t), Color(1, 1, 1), 18, 200.0)
			_check_ball_hits()
		if ball_t >= 1.05 or roll_time > 3.6:
			phase = PH_SETTLE
			settle_t = 1.05
	elif phase == PH_SETTLE:
		settle_t -= delta
		if settle_t <= 0.0:
			_after_ball()

func _check_ball_hits() -> void:
	var reach := 0.235
	for i in pins.size():
		var p: Dictionary = pins[i]
		if not bool(p["standing"]):
			continue
		if ball_t < float(p["t"]) - 0.012:
			continue
		var dx := absf(ball_lx - float(p["x"]))
		if dx < reach:
			var dir := signf(float(p["x"]) - ball_lx)
			_knock(i, dir if dir != 0.0 else 1.0, 0.55 + ball_speed * 0.55, false)
			# ice: the ball ploughs on, barely deflected or slowed
			ball_vx += -dir * 0.05
			ball_speed = maxf(0.34, ball_speed - 0.018)
		elif dx < reach + 0.11 and float(p["wobble"]) <= 0.0:
			p["wobble"] = 0.55
			p["will_fall"] = dx < reach + 0.025
			sfx("bounce", 1.15)

func _knock(i: int, dir: float, strength: float, by_pin: bool) -> void:
	var p: Dictionary = pins[i]
	if not bool(p["standing"]):
		return
	p["standing"] = false
	p["wobble"] = 0.0
	p["fall"] = 0.0
	p["rx"] = float(p["x"])
	p["rt"] = float(p["t"])
	# pins SLIDE on the ice: fast, far, and into their neighbours
	p["vx"] = dir * (0.42 + strength * 0.55)
	p["vt"] = 0.10 + strength * 0.13
	add_score(10)
	if by_pin:
		chain_count += 1
		add_score(5)
	var at := _screen(float(p["x"]), float(p["t"])) + Vector2(0, -58)
	burst(at + Vector2(0, 24), Color(0.80, 0.93, 1.0), 10, 190.0)
	sfx("hit", rng.randf_range(0.95, 1.35))
	buzz(16)

func _update_pins(delta: float) -> void:
	for i in pins.size():
		var p: Dictionary = pins[i]
		if bool(p["cleared"]):
			continue
		if bool(p["standing"]):
			if float(p["wobble"]) > 0.0:
				p["wobble"] = float(p["wobble"]) - delta
				if float(p["wobble"]) <= 0.0 and bool(p["will_fall"]):
					_knock(i, 1.0 if float(p["x"]) >= 0.0 else -1.0, 0.35, true)
			continue
		p["fall"] = minf(1.0, float(p["fall"]) + delta * 3.4)
		var vx := float(p["vx"])
		var vt := float(p["vt"])
		if absf(vx) < 0.015 and vt < 0.008:
			continue
		# ice friction is tiny: pins glide a long way before stopping
		vx = move_toward(vx, 0.0, delta * 0.30)
		vt = move_toward(vt, 0.0, delta * 0.16)
		p["vx"] = vx
		p["vt"] = vt
		p["rx"] = float(p["rx"]) + vx * delta
		p["rt"] = float(p["rt"]) + vt * delta
		# rink boards bounce sliding pins back into the rack
		if absf(float(p["rx"])) > 1.14:
			p["rx"] = signf(float(p["rx"])) * 1.14
			p["vx"] = -vx * 0.72
			sfx("bounce", 0.8)
		if absf(vx) > 0.13:
			for j in pins.size():
				var q: Dictionary = pins[j]
				if not bool(q["standing"]):
					continue
				var dx := float(q["x"]) - float(p["rx"])
				var dt := (float(q["t"]) - float(p["rt"])) * 3.0
				if sqrt(dx * dx + dt * dt) < 0.32:
					_knock(j, signf(dx) if dx != 0.0 else signf(vx), 0.5, true)
					p["vx"] = vx * 0.45

func _after_ball() -> void:
	var down := 10 - _standing_count()
	var this_ball := down - ball_down_before
	if this_ball > 0:
		popup(Vector2(W() * 0.5, 516), "+%d pins" % (this_ball * 10), accent())
	if chain_count > 0:
		popup(Vector2(W() * 0.5, 586), "Ice chain x%d +%d" % [chain_count, chain_count * 5],
			accent2())
	if ball_no == 1 and down == 10:
		add_score(40)
		msg = "STRIKE! +40"
		msg_t = 1.9
		sfx("levelup", 1.0)
		burst(Vector2(W() * 0.5, 430), accent(), 34, 350.0)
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
		_round_finish()
		phase = PH_DONE
		if score >= target_score:
			game_over(true, "Ice champion! %d points, target was %d." % [score, target_score])
		else:
			game_over(false, "%d points — the target was %d. Less power, more spin!" % [score, target_score])
		return
	frame_no += 1
	_new_frame()

func hud_text() -> String:
	return "Frame %d/%d • B%d" % [frame_no, frames_total, ball_no]

# ---------------------------------------------------------------- drawing
func _draw_pin(c: Control, base: Vector2, s: float, tilt: float, alpha: float) -> void:
	var body := Color(0.97, 0.98, 1.0, alpha)
	var shade := Color(0.78, 0.87, 0.97, alpha)
	c.draw_circle(base + Vector2(0, 4), s * 0.62, Color(0.10, 0.25, 0.45, 0.30 * alpha))
	var lean := Vector2(sin(tilt), 0) * s * 0.9
	var pts := PackedVector2Array()
	var profile: Array = [[-0.52, 0.0], [-0.58, -0.55], [-0.40, -1.15],
		[-0.24, -1.55], [-0.30, -1.95], [-0.20, -2.30], [0.0, -2.42],
		[0.20, -2.30], [0.30, -1.95], [0.24, -1.55], [0.40, -1.15],
		[0.58, -0.55], [0.52, 0.0]]
	for pt in profile:
		var pv: Array = pt
		var frac := -float(pv[1]) / 2.42
		pts.append(base + Vector2(float(pv[0]) * s, float(pv[1]) * s) + lean * frac)
	c.draw_polygon(pts, PackedColorArray([body]))
	for i in pts.size():
		c.draw_line(pts[i], pts[(i + 1) % pts.size()], shade, 2.5, true)
	# icy sheen + red neck stripes
	c.draw_line(base + Vector2(-0.30 * s, -0.15 * s),
		base + Vector2(-0.16 * s, -1.9 * s) + lean * 0.78, Color(1, 1, 1, 0.85 * alpha), 4.0, true)
	for k in 2:
		var band_c := base + Vector2(0, (-1.62 - k * 0.24) * s) + lean * (0.67 + k * 0.10)
		rrect(c, Rect2(band_c + Vector2(-0.28 * s, -0.09 * s), Vector2(0.56 * s, 0.18 * s)),
			int(s * 0.08), Color(accent2(), alpha))

func _draw_ball(c: Control, p: Vector2, r: float) -> void:
	c.draw_circle(p + Vector2(0, r * 0.66), r * 0.92, Color(0.05, 0.18, 0.35, 0.40))
	c.draw_circle(p, r, Color(0.10, 0.28, 0.62))
	c.draw_arc(p, r, 0, TAU, 40, Color(0.65, 0.90, 1.0), 3.5, true)
	var rot := ball_t * 15.0 + spin * 2.0
	# frost swirl that visibly winds with the spin
	for i in 3:
		var a0 := rot + i * TAU / 3.0
		c.draw_arc(p, r * 0.66, a0, a0 + 1.7, 20, Color(0.55, 0.90, 1.0, 0.9), 6.0, true)
		c.draw_circle(p + Vector2(cos(a0 + 1.7), sin(a0 + 1.7)) * r * 0.66, r * 0.11,
			Color(0.90, 0.98, 1.0))
	for i in 3:
		var a2 := rot + i * 0.6
		c.draw_circle(p + Vector2(cos(a2), sin(a2)) * r * 0.32, r * 0.10, Color(0.04, 0.10, 0.24))
	c.draw_circle(p + Vector2(-r * 0.34, -r * 0.40), r * 0.23, Color(1, 1, 1, 0.85))
	# spin direction chevrons while steering
	if phase == PH_ROLL and absf(spin) > 0.12:
		var dir := signf(spin)
		for i in 2:
			var cp := p + Vector2(dir * (r + 20.0 + i * 22.0), 0)
			c.draw_polyline(PackedVector2Array([cp + Vector2(-dir * 10, -16), cp,
				cp + Vector2(-dir * 10, 16)]), Color(accent(), 0.9 - i * 0.35), 6.0, true)

func _draw_pine(c: Control, base: Vector2, s: float) -> void:
	c.draw_rect(Rect2(base + Vector2(-5 * s, -26 * s), Vector2(10 * s, 28 * s)),
		Color(0.36, 0.24, 0.14))
	for i in 3:
		var wdt := (52.0 - i * 13.0) * s
		var y0 := base.y - (18.0 + i * 34.0) * s
		c.draw_polygon(PackedVector2Array([Vector2(base.x - wdt, y0),
			Vector2(base.x + wdt, y0), Vector2(base.x, y0 - 52.0 * s)]),
			PackedColorArray([Color(0.10, 0.38, 0.30)]))
		c.draw_polygon(PackedVector2Array([Vector2(base.x - wdt * 0.55, y0 - 26.0 * s),
			Vector2(base.x + wdt * 0.55, y0 - 26.0 * s), Vector2(base.x, y0 - 52.0 * s)]),
			PackedColorArray([Color(0.92, 0.97, 1.0, 0.85)]))

func draw_game(c: Control) -> void:
	var w := W()
	var h := H()
	var cx := w * 0.5
	# --- night sky, moon, aurora ribbons
	c.draw_rect(Rect2(0, 96, w, 300), Color(0.05, 0.14, 0.30))
	for band in 3:
		var pts := PackedVector2Array()
		for k in 25:
			var x := float(k) / 24.0 * w
			pts.append(Vector2(x, 150.0 + band * 34.0
				+ sin(x * 0.012 + time_alive * 0.7 + band * 1.3) * 20.0))
		c.draw_polyline(pts, Color(0.35, 0.95, 0.70, 0.20 - band * 0.05), 17.0, true)
	c.draw_circle(Vector2(cx + 218, 196), 34, Color(0.94, 0.97, 1.0))
	c.draw_circle(Vector2(cx + 202, 188), 29, Color(0.05, 0.14, 0.30))
	# sign
	rrect(c, Rect2(104, 108, w - 268, 76), 20, Color(0.06, 0.22, 0.42, 0.97), accent(), 3)
	dtext(c, "ICE LANE BOWLING", Vector2(cx - 26, 136), 36, Color(0.90, 0.98, 1.0))
	dtext(c, "Target %d  •  Lv %d  •  spin > power" % [target_score, level],
		Vector2(cx - 26, 168), 24, Color(1, 1, 1, 0.92), false)
	# snowfield + pines + string lights
	c.draw_rect(Rect2(0, 330, w, h - 330), Color(0.88, 0.93, 0.99))
	_draw_pine(c, Vector2(52, 560), 1.15)
	_draw_pine(c, Vector2(w - 52, 560), 1.15)
	_draw_pine(c, Vector2(40, 900), 1.35)
	_draw_pine(c, Vector2(w - 40, 900), 1.35)
	for i in 13:
		var lx := 30.0 + i * (w - 60.0) / 12.0
		var ly := 262.0 + sin(float(i) / 12.0 * PI) * 30.0
		var bulb: Color = [accent(), accent2(), Color(1.0, 0.85, 0.35)][i % 3]
		c.draw_circle(Vector2(lx, ly), 13, Color(bulb, 0.30))
		c.draw_circle(Vector2(lx, ly), 6.5, bulb)
	# --- frozen lane: pale ice, snow gutters, rink boards
	c.draw_polygon(PackedVector2Array([
		Vector2(_sx(-1, 0), _lane_y(0) + 76), Vector2(_sx(1, 0), _lane_y(0) + 76),
		Vector2(_sx(1, 1), _lane_y(1)), Vector2(_sx(-1, 1), _lane_y(1))]),
		PackedColorArray([Color(0.74, 0.89, 0.99)]))
	for side in [-1.0, 1.0]:
		c.draw_polygon(PackedVector2Array([
			Vector2(_sx(side * 1.0, 0), _lane_y(0) + 76), Vector2(_sx(side * 1.30, 0), _lane_y(0) + 76),
			Vector2(_sx(side * 1.30, 1), _lane_y(1)), Vector2(_sx(side * 1.0, 1), _lane_y(1))]),
			PackedColorArray([Color(0.96, 0.98, 1.0)]))
		# boards the sliding pins bounce off
		c.draw_line(_screen(side * 1.30, 0.0) + Vector2(0, 70), _screen(side * 1.30, 1.0),
			Color(0.20, 0.45, 0.75), 10.0, true)
		c.draw_line(_screen(side * 1.30, 0.0) + Vector2(0, 58), _screen(side * 1.30, 1.0) + Vector2(0, -8),
			Color(1, 1, 1, 0.9), 5.0, true)
	# skate scratches + lane arrows under the ice
	for sc in scratches:
		var p := _screen(float(sc["lx"]), float(sc["t"]))
		var d := Vector2(sin(float(sc["a"])), -cos(float(sc["a"]))) * float(sc["len"]) * 620.0
		c.draw_line(p, p + d, Color(1, 1, 1, 0.55), 2.5, true)
	for i in range(-2, 3):
		var p := _screen(float(i) * 0.36, 0.30)
		c.draw_polygon(PackedVector2Array([p + Vector2(-9, 16), p + Vector2(9, 16),
			p + Vector2(0, -18)]), PackedColorArray([Color(0.25, 0.55, 0.90, 0.55)]))
	# pin deck, slightly deeper blue
	c.draw_polygon(PackedVector2Array([
		Vector2(_sx(-1.05, 0.80), _lane_y(0.80)), Vector2(_sx(1.05, 0.80), _lane_y(0.80)),
		Vector2(_sx(1.05, 1.0), _lane_y(1.0)), Vector2(_sx(-1.05, 1.0), _lane_y(1.0))]),
		PackedColorArray([Color(0.62, 0.83, 0.98)]))
	# --- pins (back row first)
	for i in range(pins.size() - 1, -1, -1):
		var p: Dictionary = pins[i]
		if bool(p["cleared"]):
			continue
		if bool(p["standing"]):
			var base := _screen(float(p["x"]), float(p["t"]))
			var s := lerpf(34.0, 26.0, float(p["t"]))
			var tilt := 0.0
			if float(p["wobble"]) > 0.0:
				tilt = sin(time_alive * 24.0) * 0.16 * clampf(float(p["wobble"]) / 0.55, 0.0, 1.0)
			_draw_pin(c, base, s, tilt, 1.0)
		else:
			var pos := _screen(clampf(float(p["rx"]), -1.3, 1.3), clampf(float(p["rt"]), 0.0, 1.05))
			var s2 := lerpf(34.0, 26.0, clampf(float(p["rt"]), 0.0, 1.0))
			var fall_tilt := float(p["fall"]) * 1.35 * (1.0 if float(p["vx"]) >= 0.0 else -1.0)
			_draw_pin(c, pos, s2, fall_tilt, 0.94)
	# aim preview: the curl a gentle spin will carve (steering bends more)
	if phase == PH_AIM and dragging and power > 0.05:
		var lx := ball_lx
		var vx := 0.0
		var t := 0.02
		var speed := 0.42 + power * 0.62
		var dt := 1.0 / 45.0
		for step in 70:
			speed = maxf(0.30, speed - dt * 0.012)
			t += speed * dt
			vx += spin * (1.30 / (0.55 + speed)) * dt
			vx *= exp(-0.25 * dt)
			lx += vx * dt
			if step % 2 == 0:
				c.draw_circle(_screen(clampf(lx, -1.2, 1.2), minf(t, 1.0)),
					6.5 - step * 0.06, Color(accent(), 0.9 - step * 0.011))
			if t > 0.98 or absf(lx) > 1.15:
				break
	# ball + ice spray while gliding
	if phase != PH_DONE:
		var bp := _screen(ball_lx, ball_t)
		var br := lerpf(46.0, 21.0, clampf(ball_t, 0.0, 1.0))
		if phase == PH_AIM:
			c.draw_arc(bp, br + 12.0 + sin(time_alive * 5.0) * 3.0, 0, TAU, 40,
				Color(accent(), 0.9), 4.0, true)
		_draw_ball(c, bp, br)
	# spare balls in a snow rack (bottom left)
	rrect(c, Rect2(16, h - 196, 116, 168), 20, Color(0.10, 0.30, 0.55, 0.96), accent(), 3)
	dtext(c, "SPARES", Vector2(74, h - 170), 23, Color(0.90, 0.98, 1.0))
	for i in 3:
		_draw_ball(c, Vector2(74, h - 132 + i * 42), 19.0)
	# --- meters / prompts
	if phase == PH_AIM and dragging:
		var pb := Rect2(w - 148, h - 330, 44, 270)
		rrect(c, pb, 20, Color(0, 0, 0, 0.5))
		# sweet zone: gentle power lets the spin bite
		rrect(c, Rect2(pb.position + Vector2(5, pb.size.y * 0.55),
			Vector2(34, pb.size.y * 0.30)), 12, Color(0.35, 0.95, 0.60, 0.55))
		rrect(c, Rect2(pb.position + Vector2(5, pb.size.y * (1.0 - power) + 5),
			Vector2(34, maxf(0.0, pb.size.y * power - 10))), 15,
			accent2() if power > 0.78 else accent())
		dtext(c, "PWR", Vector2(pb.get_center().x, pb.position.y - 22), 26, Color(0.06, 0.16, 0.30))
		var sb := Rect2(cx - 150, h - 62, 300, 30)
		rrect(c, sb, 15, Color(0, 0, 0, 0.5))
		c.draw_line(sb.get_center() + Vector2(0, -12), sb.get_center() + Vector2(0, 12), Color.WHITE, 3.0, true)
		c.draw_circle(sb.get_center() + Vector2(spin * 132.0, 0), 13, accent2())
		dtext(c, "SPIN", Vector2(sb.get_center().x, sb.position.y - 20), 26, Color(0.06, 0.16, 0.30))
	elif phase == PH_ROLL and not gutter:
		rrect(c, Rect2(cx - 252, h - 78, 504, 52), 24, Color(0, 0, 0, 0.45))
		dtext(c, "◀  DRAG TO STEER THE SPIN  ▶", Vector2(cx, h - 51), 27, accent())
	elif phase == PH_AIM:
		rrect(c, Rect2(cx - 272, h - 78, 544, 52), 24, Color(0, 0, 0, 0.45))
		dtext(c, "Tap to position • swipe up gently", Vector2(cx, h - 51), 27, Color.WHITE)
	# frame pips
	for i in frames_total:
		var p := Vector2(w - 178.0 + i * 36.0, 220)
		var colr := Color(accent(), 0.95) if i + 1 == frame_no else \
			(Color(0.35, 0.95, 0.6, 0.9) if i + 1 < frame_no else Color(1, 1, 1, 0.55))
		c.draw_circle(p, 13.5, colr)
		dtext(c, str(i + 1), p, 23, Color(0.06, 0.16, 0.30))
	if msg_t > 0.0 and msg != "":
		rrect(c, Rect2(50, 256, w - 100, 50), 24, Color(0, 0, 0, 0.58))
		dtext(c, msg, Vector2(cx, 281), 30, accent())

func draw_menu_art(c: Control) -> void:
	var center := Vector2(W() * 0.5, H() * 0.365 + sin(time_alive * 2.2) * 6.0)
	c.draw_circle(center, 124, Color(accent(), 0.16))
	c.draw_arc(center, 124, 0, TAU, 48, Color(1, 1, 1, 0.4), 3.0, true)
	_draw_pine(c, center + Vector2(-112, 78), 0.85)
	_draw_pine(c, center + Vector2(112, 78), 0.85)
	# frozen lane sliver with a curling dotted line
	c.draw_polygon(PackedVector2Array([center + Vector2(-86, 118), center + Vector2(86, 118),
		center + Vector2(58, -6), center + Vector2(-58, -6)]),
		PackedColorArray([Color(0.74, 0.89, 0.99)]))
	for k in range(1, 10):
		var t := float(k) / 10.0
		var px := center.x - 44.0 + sin(t * PI * 0.9) * 52.0
		var py := center.y + 96.0 - t * 128.0
		c.draw_circle(Vector2(px, py), 5.5 - t * 2.0, Color(0.20, 0.55, 0.90, 0.85))
	# pin rack, one pin sliding away on the ice
	var spots: Array = [Vector2(0, -16), Vector2(-42, -46), Vector2(42, -46),
		Vector2(-80, -76), Vector2(0, -76), Vector2(80, -76)]
	for i in range(spots.size() - 1, -1, -1):
		var sp: Vector2 = spots[i]
		_draw_pin(c, center + sp, 26.0, 0.0, 1.0)
	_draw_pin(c, center + Vector2(96, 30), 24.0, 1.15, 0.95)
	_draw_ball(c, center + Vector2(-48, 88), 30)
	c.draw_polygon(star_points(center + Vector2(-104, -104), 18, 8.5), PackedColorArray([accent()]))

func selftest_step(_i: int) -> void:
	if phase == PH_ROLL:
		# keep steering with the chosen spin for the whole glide
		if not steering:
			press(Vector2(W() * 0.5, 900))
		drag(Vector2(W() * 0.5 + bot_spin * 150.0, 900), Vector2.ZERO)
		return
	if phase != PH_AIM or dragging:
		return
	# search start + gentle power + constant steering spin, simulating
	# the frictionless curl and the pins' long ice-slide chains
	var best_start := 0.0
	var best_spin := 0.0
	var best_power := 0.35
	var best_value := -1e9
	for si in range(-10, 11):
		var start_lx := float(si) * 0.08
		for spi in range(-10, 11):
			var try_spin := float(spi) * 0.1
			for pw in [0.28, 0.42]:
				var lx := start_lx
				var vx := 0.0
				var t := 0.02
				var speed: float = 0.42 + float(pw) * 0.62
				var dt := 1.0 / 60.0
				var hit_set: Array[int] = []
				for step in 130:
					speed = maxf(0.30, speed - dt * 0.012)
					t += speed * dt
					vx += try_spin * (1.30 / (0.55 + speed)) * dt
					vx *= exp(-0.25 * dt)
					lx += vx * dt
					if absf(lx) > 1.04 and t < 0.80:
						break
					for pi in pins.size():
						var p: Dictionary = pins[pi]
						if not bool(p["standing"]) or pi in hit_set:
							continue
						if t >= float(p["t"]) - 0.012 and absf(lx - float(p["x"])) < 0.25:
							hit_set.append(pi)
					if t > 1.02:
						break
				# chain closure: sliding pins travel far on ice
				var reached: Array[int] = hit_set.duplicate()
				var grew := true
				while grew:
					grew = false
					for pi in pins.size():
						if pi in reached or not bool(pins[pi]["standing"]):
							continue
						for qi in reached:
							var dx := float(pins[pi]["x"]) - float(pins[qi]["x"])
							var dtt := (float(pins[pi]["t"]) - float(pins[qi]["t"])) * 3.0
							if sqrt(dx * dx + dtt * dtt) < 0.44:
								reached.append(pi)
								grew = true
								break
				var value := float(reached.size()) * 10.0 + float(hit_set.size())
				if value > best_value:
					best_value = value
					best_start = start_lx
					best_spin = try_spin
					best_power = pw
	bot_spin = best_spin
	var press_pos := Vector2(_sx(best_start, 0.02), 1080)
	press(press_pos)
	drag(press_pos + Vector2(best_spin * 170.0, -best_power * 300.0), Vector2.ZERO)
	release(press_pos)
