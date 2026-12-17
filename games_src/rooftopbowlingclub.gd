# Rooftop Bowling Club — tenpin bowling on a short rooftop lane
# at dusk, high above the street. Two honest twists, both visible:
#  1. WIND GUSTS: a crosswind blows across the roof and curves the
#     ball mid-roll. Rooftop flags on poles along the lane stream
#     with the wind — direction and strength readable at a glance —
#     and a wind meter shows the gust building and easing. The
#     dotted preview bends with the forecast wind, then fades at
#     mid-lane where the gusts take over. Aim off, or hook against
#     the gust.
#  2. THE LONG DROP: there are no gutters, just the roof edge.
#     A ball that leaves the lane falls past the lit windows to
#     the street below — splash, honk, and no pins.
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
	var frame := _round_int(cf, "frame", 1, 6)
	var balln := _round_int(cf, "ball", 1, 2)
	var scr := _round_int(cf, "score", 0, 1000000)
	var wbase := _round_float(cf, "wind_base", -1.0, 1.0)
	var wphase := _round_float(cf, "wind_phase", 0.0, 7.0)
	var clock := _round_float(cf, "clock_t", 0.0, 100000.0)
	var pins_s := _round_pins_load(cf)
	if lvl == -9999 or frame == -9999 or balln == -9999 or scr == -9999 \
			or wbase == -99999.0 or wphase == -99999.0 \
			or clock == -99999.0 or pins_s.is_empty():
		return {}
	if balln == 1:
		for e in pins_s:
			if int(e[2]) != 1:
				return {}
	return {"level": lvl, "frame": frame, "ball": balln, "score": scr,
		"wind_base": wbase, "wind_phase": wphase, "clock_t": clock,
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
	cf.set_value("round", "wind_base", wind_base)
	cf.set_value("round", "wind_phase", wind_phase)
	cf.set_value("round", "clock_t", clock_t)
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
		pins[i]["standing"] = int(e[2]) == 1
		pins[i]["cleared"] = int(e[3]) == 1
		if not bool(pins[i]["standing"]):
			pins[i]["fall"] = 1.0
	_reset_ball()  # rolls a fresh wind; saved wind restored below
	wind_base = float(sv["wind_base"])
	wind_phase = float(sv["wind_phase"])
	clock_t = float(sv["clock_t"])
	msg = "Resumed — frame %d, ball %d" % [frame_no, ball_no]
	msg_t = 1.8

const PH_AIM := 0
const PH_ROLL := 1
const PH_FALL := 2
const PH_SETTLE := 3
const PH_DONE := 4
const FRAME_NAMES: Array = ["Sunset Lane", "Water Tower", "Pigeon Loft",
	"Neon Sign", "Chimney Pots", "Skyline Final"]

var phase: int = PH_AIM
var clock_t: float = 0.0
var frame_no: int = 1
var frames_total: int = 6
var ball_no: int = 1
var target_score: int = 470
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
var guttered: bool = false
var fall_pos := Vector2.ZERO
var fall_vel := Vector2.ZERO
var fall_t: float = 0.0
var splashed: bool = false
var msg: String = ""
var msg_t: float = 0.0
# wind: base strength for this throw + a gust phase; the wind at
# any moment is a pure function of the game clock, so the flags,
# the preview and the ball all read the same honest forecast
var wind_base: float = 0.4
var wind_phase: float = 0.0
var bot_stage: int = 0
var bot_wait: int = 0
var bot_start: float = 0.0
var bot_spin: float = 0.0
var bot_power: float = 0.7
var stars: Array = []
var windows_lit: Array = []

func game_config() -> Dictionary:
	return {
		"title": "Rooftop\nBowling Club",
		"subtitle": "Wind, flags and a long drop.",
		"howto": "Tenpin bowling on a short rooftop lane at dusk, high above the street. A crosswind blows across the roof and curves your ball mid-roll. The flags along the lane stream with the wind — direction and strength at a glance — and the meter shows the gust building and easing. The dotted preview bends with the forecast, then fades at mid-lane where the gusts take over.\n\nThere are no gutters, just the roof edge: a ball that leaves the lane drops past the lit windows to the street below. Splash, honk, no pins.\n\nTap to position the ball, swipe up to bowl: swipe length is power, sideways swipe adds hook. Aim off for the wind or hook against it. 10 pins, two balls per frame, six frames. Strike = +40, spare = +25. Beat the club target.",
		"hint": "Read the flags, then swipe",
		"motif": "rooftopbowling",
		"has_levels": true,
		"bg_top": Color(0.161, 0.102, 0.322), "bg_bot": Color(0.851, 0.451, 0.302),
		"accent": Color(1.0, 0.420, 0.290), "accent2": Color(0.184, 0.847, 0.784),
		"panel": Color(0.10, 0.07, 0.20, 0.94),
		"ink": Color(1, 1, 1),
	}

# ------------------------------------------------------------ lane mapping
# Short rooftop lane: the deck ends at the parapet behind the pins
# and the roof edge runs along both sides.
func _lane_y(t: float) -> float:
	return lerpf(1120.0, 372.0, pow(clampf(t, 0.0, 1.0), 0.94))

func _half_w(t: float) -> float:
	return lerpf(238.0, 148.0, clampf(t, 0.0, 1.0))

func _sx(lx: float, t: float) -> float:
	return W() * 0.5 + lx * _half_w(t)

func _screen(lx: float, t: float) -> Vector2:
	return Vector2(_sx(lx, t), _lane_y(t))

# ------------------------------------------------------------ wind
func _wind_max() -> float:
	return minf(1.0, 0.55 + float(level) * 0.07)

# Wind strength at a clock time: -1..1, gusting around the base.
func _wind_at(at: float) -> float:
	var gust := 0.68 + 0.32 * sin(at * 1.9 + wind_phase) \
		+ 0.18 * sin(at * 4.7 + wind_phase * 2.3)
	return clampf(wind_base * gust, -1.0, 1.0)

func _new_wind() -> void:
	var m := _wind_max()
	wind_base = rng.randf_range(-m, m)
	if absf(wind_base) < 0.22:
		wind_base = 0.30 * (1.0 if wind_base >= 0.0 else -1.0)
	wind_phase = rng.randf() * TAU

func reset_game() -> void:
	var _sv := _round_take()
	if not _sv.is_empty():
		level = int(_sv["level"])
	_round_active = false
	frame_no = 1
	ball_no = 1
	frames_total = 6
	# Patch 10: cap target — 6 frames max 840 (10 pins + strike 40);
	# uncapped passed the maximum at L12 (910), L25 asked 1430.
	target_score = 470 + mini(level - 1, 3) * 40
	clock_t = 0.0
	msg = ""
	msg_t = 0.0
	stars.clear()
	windows_lit.clear()
	var r := RandomNumberGenerator.new()
	r.seed = 15401 + level * 23
	for i in 46:
		stars.append({"x": r.randf() * 720.0, "y": 100.0 + r.randf() * 210.0,
			"r": r.randf_range(1.5, 3.2), "ph": r.randf() * TAU})
	for i in 60:
		windows_lit.append(r.randf() < 0.55)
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
	guttered = false
	splashed = false
	bot_stage = 0
	bot_wait = 0
	_new_wind()
	_round_save()

func _standing_count() -> int:
	var n := 0
	for p in pins:
		if bool(p["standing"]):
			n += 1
	return n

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
	sfx("tap", 1.05)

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
	ball_speed = 0.42 + power * 0.56
	ball_down_before = 10 - _standing_count()
	roll_time = 0.0
	sfx("shoot", 0.55 + power * 0.5)
	buzz(22)
	burst(_screen(ball_lx, ball_t) + Vector2(0, 36),
		Color(0.85, 0.72, 0.55), 12, 160.0)

# ------------------------------------------------------------ simulation
func tick_game(delta: float) -> void:
	clock_t += delta
	msg_t = maxf(0.0, msg_t - delta)
	_update_pins(delta)
	if phase == PH_ROLL:
		roll_time += delta
		ball_speed = maxf(0.32, ball_speed - delta * 0.04)
		ball_t += ball_speed * delta
		# the rooftop crosswind curves the ball, harder as it
		# slows and the gust catches it broadside
		ball_vx += _wind_at(clock_t) * 0.85 * delta
		if ball_t > 0.42:
			ball_vx += spin * 1.05 * delta
		ball_vx *= exp(-0.55 * delta)
		ball_lx += ball_vx * delta
		# no gutters — just the roof edge and the long drop
		if absf(ball_lx) > 1.04 and ball_t < 0.82:
			_start_fall()
		else:
			_check_ball_hits()
			if ball_t >= 1.05 or roll_time > 3.4:
				phase = PH_SETTLE
				settle_t = 1.0
	elif phase == PH_FALL:
		fall_t += delta
		fall_vel.y += 1500.0 * delta
		fall_pos += fall_vel * delta
		if not splashed and fall_pos.y >= 1226.0:
			splashed = true
			fall_pos.y = 1226.0
			popup(Vector2(clampf(fall_pos.x, 150.0, 570.0), 1152),
				"HONK! Splash!", Color(1.0, 0.85, 0.45))
			burst(fall_pos + Vector2(0, -6), Color(0.55, 0.80, 1.0), 26, 300.0)
			sfx("bounce", 0.55)
			sfx("pop", 0.7)
			buzz(55)
			do_shake(4.0)
		if fall_t > 1.25:
			phase = PH_SETTLE
			settle_t = 0.55
	elif phase == PH_SETTLE:
		settle_t -= delta
		if settle_t <= 0.0:
			_after_ball()

func _start_fall() -> void:
	guttered = true
	phase = PH_FALL
	fall_t = 0.0
	splashed = false
	fall_pos = _screen(ball_lx, ball_t)
	fall_vel = Vector2(signf(ball_lx) * 130.0, -60.0)
	msg = "Off the roof edge!"
	msg_t = 1.5
	popup(Vector2(clampf(fall_pos.x, 170.0, 550.0),
		maxf(fall_pos.y - 84.0, 300.0)), "It's going over!", Color.WHITE)
	sfx("fail", 1.15)
	buzz(40)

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
			ball_speed = maxf(0.32, ball_speed - 0.035)
		elif dx < reach + 0.10 and float(p["wobble"]) <= 0.0:
			p["wobble"] = 0.5
			p["will_fall"] = dx < reach + 0.02
			sfx("bounce", 1.25)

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
	burst(at + Vector2(0, -34), Color(0.95, 0.92, 0.88), 10, 190.0)
	sfx("hit", rng.randf_range(0.85, 1.2))
	buzz(16)
	# toppling pins lean on their neighbours: the close ones go
	# over a beat later (the chain reaction)
	for j in pins.size():
		var q: Dictionary = pins[j]
		if not bool(q["standing"]) or float(q["wobble"]) > 0.0:
			continue
		var dx := float(q["x"]) - float(p["x"])
		var dt := (float(q["t"]) - float(p["t"])) * 3.0
		var dist := sqrt(dx * dx + dt * dt)
		if dist < 0.40 and dx * dir > -0.12:
			q["wobble"] = 0.20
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
	if this_ball > 0 and not guttered:
		popup(Vector2(W() * 0.5, 618), "+%d pins" % (this_ball * 10), accent2())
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
		_round_finish()
		phase = PH_DONE
		if score >= target_score:
			game_over(true, "Rooftop champion! %d points, target was %d." % [score, target_score])
		else:
			game_over(false, "%d points — the club target was %d. Read the flags!" % [score, target_score])
		return
	frame_no += 1
	_new_frame()

func hud_text() -> String:
	return "Frame %d/6 • B%d" % [frame_no, ball_no]

# ---------------------------------------------------------------- drawing
func _draw_pin(c: Control, base: Vector2, s: float, tilt: float,
		alpha: float) -> void:
	var body := Color(0.97, 0.96, 0.93, alpha)
	var shade := Color(0.78, 0.76, 0.72, alpha)
	c.draw_circle(base + Vector2(0, 4), s * 0.62, Color(0.08, 0.06, 0.16, 0.35 * alpha))
	var lean := Vector2(sin(tilt), 0) * s * 1.05
	var profile: Array = [[-0.52, 0.0], [-0.60, -0.38], [-0.52, -0.95],
		[-0.30, -1.38], [-0.26, -1.66], [-0.34, -1.92], [-0.30, -2.18],
		[0.30, -2.18], [0.34, -1.92], [0.26, -1.66], [0.30, -1.38],
		[0.52, -0.95], [0.60, -0.38], [0.52, 0.0]]
	var pts := PackedVector2Array()
	for pt in profile:
		var pv: Array = pt
		var frac := -float(pv[1]) / 2.18
		pts.append(base + Vector2(float(pv[0]) * s, float(pv[1]) * s) + lean * frac)
	c.draw_polygon(pts, PackedColorArray([body]))
	for i in pts.size():
		c.draw_line(pts[i], pts[(i + 1) % pts.size()], shade, 2.5, true)
	# twin red neck stripes
	for k in 2:
		var ny := -1.52 - float(k) * 0.22
		var nc := base + Vector2(0, ny * s) + lean * (-ny / 2.18)
		rrect(c, Rect2(nc + Vector2(-0.30 * s, -0.07 * s), Vector2(0.60 * s, 0.14 * s)),
			int(s * 0.06), Color(accent(), alpha))
	c.draw_line(base + Vector2(-0.30 * s, -0.16 * s),
		base + Vector2(-0.18 * s, -1.95 * s) + lean * 0.89,
		Color(1, 1, 1, 0.9 * alpha), 4.0, true)

func _draw_ball(c: Control, p: Vector2, r: float, shadow: bool) -> void:
	if shadow:
		c.draw_circle(p + Vector2(0, r * 0.68), r * 0.92, Color(0.08, 0.05, 0.16, 0.40))
	c.draw_circle(p, r, Color(0.30, 0.22, 0.62))
	c.draw_arc(p, r, 0, TAU, 40, Color(0.18, 0.12, 0.42), 3.5, true)
	var rot := ball_t * 9.0 + clock_t * 0.6
	c.draw_arc(p, r * 0.72, rot, rot + PI * 1.25, 24, accent2(), 5.0, true)
	c.draw_arc(p, r * 0.48, rot + 2.2, rot + 2.2 + PI * 1.1, 20, accent(), 4.5, true)
	for i in 3:
		var a := rot * 1.4 + float(i) * 0.55
		c.draw_circle(p + Vector2(cos(a), sin(a)) * r * 0.30, r * 0.11,
			Color(0.10, 0.07, 0.24))
	c.draw_circle(p + Vector2(-r * 0.34, -r * 0.40), r * 0.20,
		Color(1, 1, 1, 0.55))

func _draw_flag(c: Control, pole_base: Vector2, pole_h: float, s: float) -> void:
	# flag streams with the live wind: direction + strength
	var wind := _wind_at(clock_t)
	var top := pole_base + Vector2(0, -pole_h)
	c.draw_line(pole_base, top, Color(0.30, 0.28, 0.34), 5.0, true)
	c.draw_circle(top, 5.0, Color(0.95, 0.85, 0.45))
	var dir := signf(wind)
	if dir == 0.0:
		dir = 1.0
	var flen := (26.0 + absf(wind) * 62.0) * s
	var droop := (1.0 - absf(wind)) * 20.0 * s
	var wave := sin(clock_t * (6.0 + absf(wind) * 9.0) + pole_base.y * 0.05) \
		* (3.0 + absf(wind) * 6.0) * s
	var fh := 24.0 * s
	c.draw_polygon(PackedVector2Array([
		top + Vector2(0, 3),
		top + Vector2(dir * flen * 0.55, 3 + droop * 0.4 + wave),
		top + Vector2(dir * flen, 3 + droop + wave * 1.6),
		top + Vector2(dir * flen * 0.55, 3 + fh + droop * 0.4 - wave),
		top + Vector2(0, 3 + fh)]),
		PackedColorArray([accent()]))
	c.draw_polygon(PackedVector2Array([
		top + Vector2(0, 3 + fh * 0.45),
		top + Vector2(dir * flen * 0.55, 3 + fh * 0.45 + droop * 0.4),
		top + Vector2(dir * flen, 3 + droop + wave * 1.6),
		top + Vector2(dir * flen * 0.55, 3 + fh + droop * 0.4 - wave),
		top + Vector2(0, 3 + fh)]),
		PackedColorArray([accent2()]))

func draw_game(c: Control) -> void:
	var w := W()
	var h := H()
	var cx := w * 0.5
	var wind := _wind_at(clock_t)
	# --- dusk sky, stars, skyline with lit windows
	c.draw_rect(Rect2(0, 96, w, 330), Color(0.30, 0.20, 0.48))
	c.draw_rect(Rect2(0, 300, w, 126), Color(0.72, 0.38, 0.34))
	c.draw_circle(Vector2(612, 168), 30, Color(0.96, 0.94, 0.86))
	c.draw_circle(Vector2(600, 160), 26, Color(0.30, 0.20, 0.48))
	for st in stars:
		var tw := 0.45 + 0.55 * absf(sin(clock_t * 1.6 + float(st["ph"])))
		c.draw_circle(Vector2(float(st["x"]), float(st["y"])), float(st["r"]),
			Color(1, 1, 1, tw * 0.8))
	var wi := 0
	for i in 6:
		var bx := float(i) * 124.0 - 18.0
		var bh := 120.0 + float((i * 53) % 4) * 34.0
		c.draw_rect(Rect2(bx, 426 - bh, 112, bh), Color(0.16, 0.13, 0.30))
		for row in 5:
			for col_i in 3:
				wi += 1
				if windows_lit[wi % windows_lit.size()]:
					c.draw_rect(Rect2(bx + 14 + col_i * 34, 440 - bh + row * 30, 16, 20),
						Color(1.0, 0.80, 0.42, 0.92))
	# water tower silhouette left, chimney pots right
	c.draw_line(Vector2(74, 426), Vector2(92, 330), Color(0.14, 0.11, 0.26), 9.0, true)
	c.draw_line(Vector2(142, 426), Vector2(124, 330), Color(0.14, 0.11, 0.26), 9.0, true)
	rrect(c, Rect2(66, 262, 84, 72), 10, Color(0.20, 0.16, 0.36))
	c.draw_polygon(PackedVector2Array([Vector2(58, 266), Vector2(108, 222),
		Vector2(158, 266)]), PackedColorArray([Color(0.14, 0.11, 0.26)]))
	for i in 3:
		rrect(c, Rect2(596 + i * 34, 330, 24, 96), 5, Color(0.36, 0.22, 0.24))
		rrect(c, Rect2(592 + i * 34, 318, 32, 16), 5, Color(0.46, 0.30, 0.30))
	# sign + wind meter
	rrect(c, Rect2(84, 108, w - 220, 76), 20, Color(0.10, 0.07, 0.20, 0.97),
		accent2(), 3)
	dtext(c, "ROOFTOP BOWLING CLUB", Vector2(cx - 26, 134), 33, Color(1.0, 0.92, 0.78))
	dtext(c, "Target %d  •  Lv %d  •  mind the drop" % [target_score, level],
		Vector2(cx - 26, 166), 25, Color(1, 1, 1, 0.92), false)
	var wm := Rect2(120, 196, w - 240, 54)
	rrect(c, wm, 16, Color(0, 0, 0, 0.52))
	dtext(c, "WIND", Vector2(172, 223), 26, accent2())
	var track := Rect2(226, 212, 300, 22)
	rrect(c, track, 11, Color(1, 1, 1, 0.22))
	var mid_x := track.position.x + track.size.x * 0.5
	c.draw_line(Vector2(mid_x, 208), Vector2(mid_x, 238), Color.WHITE, 3.0, true)
	var fill_w := absf(wind) * track.size.x * 0.5
	if fill_w > 3.0:
		var fx := mid_x if wind > 0.0 else mid_x - fill_w
		rrect(c, Rect2(fx, 212, fill_w, 22), 11,
			Color(0.98, 0.42, 0.32) if absf(wind) > 0.62 else accent2())
	var arrow := ">>>" if wind > 0.35 else ("<<<" if wind < -0.35 else "calm")
	dtext(c, arrow, Vector2(560, 223), 26, Color.WHITE)
	# --- building facade either side of the deck, street below
	c.draw_rect(Rect2(0, 420, w, h - 420), Color(0.24, 0.18, 0.34))
	wi = 7
	for row in 9:
		for col_i in 8:
			wi += 1
			var wx := 18.0 + float(col_i) * 88.0
			var wy := 470.0 + float(row) * 82.0
			# keep windows off the lane deck trapezoid
			var deck_half := lerpf(252.0, 160.0, clampf((1196.0 - wy) / 824.0, 0.0, 1.0))
			if absf(wx + 17.0 - cx) < deck_half + 6.0:
				continue
			c.draw_rect(Rect2(wx, wy, 34, 44),
				Color(1.0, 0.80, 0.42, 0.95) if windows_lit[wi % windows_lit.size()]
				else Color(0.13, 0.16, 0.30))
	# street strip at the very bottom with tiny cars
	c.draw_rect(Rect2(0, 1196, w, 84), Color(0.13, 0.13, 0.20))
	for i in 9:
		c.draw_rect(Rect2(16 + i * 82, 1234, 44, 7), Color(0.95, 0.90, 0.60, 0.8))
	for i in 3:
		var car_x := fmod(clock_t * (52.0 + float(i) * 21.0) + float(i) * 260.0,
			860.0) - 80.0
		var car_y := 1214.0 if i % 2 == 0 else 1248.0
		var car_col: Color = [accent(), accent2(), Color(0.95, 0.80, 0.35)][i]
		rrect(c, Rect2(car_x, car_y, 58, 17), 6, car_col)
		rrect(c, Rect2(car_x + 12, car_y - 11, 32, 13), 5, car_col.darkened(0.15))
		c.draw_circle(Vector2(car_x + 13, car_y + 18), 6, Color(0.06, 0.06, 0.10))
		c.draw_circle(Vector2(car_x + 45, car_y + 18), 6, Color(0.06, 0.06, 0.10))
		c.draw_circle(Vector2(car_x + 60, car_y + 7), 4, Color(1.0, 0.96, 0.75))
	# --- roof deck + short wooden lane
	c.draw_polygon(PackedVector2Array([
		Vector2(_sx(-1.30, 0), _lane_y(0) + 76), Vector2(_sx(1.30, 0), _lane_y(0) + 76),
		Vector2(_sx(1.30, 1), _lane_y(1) - 34), Vector2(_sx(-1.30, 1), _lane_y(1) - 34)]),
		PackedColorArray([Color(0.34, 0.28, 0.40)]))
	# parapet behind the pins + string lights
	rrect(c, Rect2(_sx(-1.30, 1), _lane_y(1) - 66, _half_w(1) * 2.6, 36), 8,
		Color(0.42, 0.30, 0.34), Color(0.28, 0.19, 0.22), 3)
	for i in 11:
		var lx2 := -1.22 + float(i) * 0.244
		var lp := _screen(lx2, 1.0) + Vector2(0, -52 + sin(float(i) * 1.7) * 5.0)
		c.draw_circle(lp, 6, Color(1.0, 0.85, 0.45))
		c.draw_circle(lp, 11, Color(1.0, 0.85, 0.45, 0.25))
	# lane boards
	c.draw_polygon(PackedVector2Array([
		Vector2(_sx(-1, 0), _lane_y(0) + 76), Vector2(_sx(1, 0), _lane_y(0) + 76),
		Vector2(_sx(1, 1), _lane_y(1)), Vector2(_sx(-1, 1), _lane_y(1))]),
		PackedColorArray([Color(0.82, 0.62, 0.38)]))
	for i in range(-2, 3):
		c.draw_line(_screen(float(i) * 0.4, 0.0) + Vector2(0, 70),
			_screen(float(i) * 0.4, 1.0), Color(0.70, 0.50, 0.28, 0.7), 4.0, true)
	for k in 7:
		var tt := 0.10 + float(k) * 0.135
		c.draw_line(_screen(-1, tt), _screen(1, tt), Color(0.70, 0.50, 0.28, 0.45), 3.0, true)
	for i in range(-2, 3):
		var p := _screen(float(i) * 0.36, 0.30)
		c.draw_polygon(PackedVector2Array([p + Vector2(-9, 16), p + Vector2(9, 16),
			p + Vector2(0, -18)]), PackedColorArray([Color(0.45, 0.28, 0.16, 0.8)]))
	# roof-edge warning stripes where the gutters would be
	for side in [-1.0, 1.0]:
		for k in 9:
			var tt2 := 0.04 + float(k) * 0.11
			var ep := _screen(side * 1.09, tt2)
			var ew := lerpf(30.0, 18.0, tt2)
			c.draw_polygon(PackedVector2Array([
				ep + Vector2(-ew * 0.5, 10), ep + Vector2(ew * 0.5, 10),
				ep + Vector2(ew * 0.5, -10), ep + Vector2(-ew * 0.5, -10)]),
				PackedColorArray([Color(0.95, 0.78, 0.25) if k % 2 == 0
					else Color(0.16, 0.14, 0.22)]))
	# AC units + pigeon on the deck corners
	for side in [-1.0, 1.0]:
		var ac := _screen(side * 1.22, 0.30)
		rrect(c, Rect2(ac - Vector2(38, 52), Vector2(76, 62)), 8,
			Color(0.55, 0.58, 0.64), Color(0.36, 0.38, 0.44), 3)
		c.draw_arc(ac + Vector2(0, -22), 20, 0, TAU, 24, Color(0.36, 0.38, 0.44), 4.0, true)
		for i in 3:
			var a := clock_t * 7.0 + float(i) * TAU / 3.0
			c.draw_line(ac + Vector2(0, -22),
				ac + Vector2(cos(a) * 17.0, -22 + sin(a) * 17.0),
				Color(0.36, 0.38, 0.44), 5.0, true)
	var pig := _screen(-1.22, 0.72) + Vector2(sin(clock_t * 1.3) * 12.0, -64)
	c.draw_circle(pig, 13, Color(0.62, 0.64, 0.72))
	c.draw_circle(pig + Vector2(11, -9), 8, Color(0.55, 0.58, 0.68))
	c.draw_polygon(PackedVector2Array([pig + Vector2(17, -11), pig + Vector2(26, -7),
		pig + Vector2(17, -4)]), PackedColorArray([Color(0.95, 0.65, 0.25)]))
	c.draw_line(pig + Vector2(-3, 11), pig + Vector2(-3, 20), Color(0.85, 0.40, 0.30), 3.5, true)
	c.draw_line(pig + Vector2(4, 11), pig + Vector2(4, 20), Color(0.85, 0.40, 0.30), 3.5, true)
	# flags along both edges — the wind, readable at a glance
	for side in [-1.0, 1.0]:
		for k in 3:
			var tt3 := 0.14 + float(k) * 0.34
			var fp := _screen(side * 1.24, tt3)
			_draw_flag(c, fp, lerpf(128.0, 84.0, tt3), lerpf(1.0, 0.68, tt3))
	# --- pins, back row first
	for i in range(pins.size() - 1, -1, -1):
		var p: Dictionary = pins[i]
		if bool(p["cleared"]):
			continue
		var base := _screen(float(p["x"]), float(p["t"]))
		var s := lerpf(34.0, 27.0, float(p["t"]))
		if bool(p["standing"]):
			var tilt := 0.0
			if float(p["wobble"]) > 0.0:
				tilt = sin(clock_t * 26.0) * 0.15 \
					* clampf(float(p["wobble"]) / 0.5, 0.0, 1.0)
			_draw_pin(c, base, s, tilt, 1.0)
		else:
			_draw_pin(c, base, s, float(p["fall"]) * 1.30 * float(p["dir"]), 0.95)
	# aim preview: bends with the forecast wind, fades at mid-lane
	if phase == PH_AIM and dragging and power > 0.05:
		var lx := ball_lx
		var vx := spin * 0.12
		var t := 0.02
		var speed := 0.42 + power * 0.56
		var dt := 1.0 / 45.0
		var sim_clock := clock_t + 0.15
		for step in 80:
			sim_clock += dt
			speed = maxf(0.32, speed - dt * 0.04)
			t += speed * dt
			vx += _wind_at(sim_clock) * 0.85 * dt
			if t > 0.42:
				vx += spin * 1.05 * dt
			vx *= exp(-0.55 * dt)
			lx += vx * dt
			if absf(lx) > 1.04 and t < 0.82:
				var ep2 := _screen(clampf(lx, -1.25, 1.25), t)
				c.draw_arc(ep2, 20, 0, TAU, 28, accent(), 5.0, true)
				c.draw_line(ep2 + Vector2(-13, -13), ep2 + Vector2(13, 13), accent(), 6.0, true)
				c.draw_line(ep2 + Vector2(13, -13), ep2 + Vector2(-13, 13), accent(), 6.0, true)
				break
			if step % 2 == 0:
				var fade := clampf(1.15 - t * 1.25, 0.0, 1.0)
				if fade > 0.03:
					c.draw_circle(_screen(clampf(lx, -1.2, 1.2), minf(t, 1.0)),
						6.5 - step * 0.06, Color(accent2(), 0.92 * fade))
			if t > 0.98:
				break
	# ball (on the lane, or falling to the street)
	if phase == PH_FALL or (phase == PH_SETTLE and guttered):
		var fr := lerpf(30.0, 17.0, clampf(fall_t, 0.0, 1.0))
		if not splashed:
			_draw_ball(c, fall_pos, fr, false)
			# motion streaks past the windows
			for i in 3:
				c.draw_line(fall_pos + Vector2(float(i - 1) * 16.0, -fr - 8.0),
					fall_pos + Vector2(float(i - 1) * 16.0, -fr - 44.0),
					Color(1, 1, 1, 0.45), 4.0, true)
	elif phase != PH_DONE:
		var bp := _screen(ball_lx, ball_t)
		var br := lerpf(46.0, 21.0, clampf(ball_t, 0.0, 1.0))
		if phase == PH_AIM:
			c.draw_arc(bp, br + 12.0 + sin(clock_t * 5.0) * 3.0, 0, TAU, 40,
				Color(accent2(), 0.9), 4.0, true)
		_draw_ball(c, bp, br, true)
	# wind streaks drifting across the roof
	for i in 7:
		var wy2 := 470.0 + float(i) * 96.0
		var wx2 := fmod(clock_t * (60.0 + wind * 260.0) + float(i) * 173.0, 900.0) - 90.0
		if wind < 0.0:
			wx2 = 720.0 - wx2
		var wlen := 26.0 + absf(wind) * 66.0
		c.draw_line(Vector2(wx2, wy2),
			Vector2(wx2 + signf(wind) * wlen, wy2),
			Color(1, 1, 1, 0.10 + absf(wind) * 0.22), 4.0, true)
	# --- meters / prompts
	if phase == PH_AIM and dragging:
		var pb := Rect2(w - 94, 740, 44, 270)
		rrect(c, pb, 20, Color(0, 0, 0, 0.5))
		rrect(c, Rect2(pb.position + Vector2(5, pb.size.y * (1.0 - power) + 5),
			Vector2(34, maxf(0.0, pb.size.y * power - 10))), 15, accent())
		rrect(c, Rect2(pb.get_center().x - 42, pb.position.y - 40, 84, 36),
			18, Color(0, 0, 0, 0.55))
		dtext(c, "PWR", Vector2(pb.get_center().x, pb.position.y - 22), 25, Color.WHITE)
		var sb := Rect2(50, 740, 44, 270)
		rrect(c, sb, 20, Color(0, 0, 0, 0.5))
		c.draw_line(sb.get_center() + Vector2(-12, 0), sb.get_center() + Vector2(12, 0),
			Color.WHITE, 3.0, true)
		c.draw_circle(sb.get_center() + Vector2(0, spin * 118.0), 14, accent2())
		rrect(c, Rect2(sb.get_center().x - 50, sb.position.y - 40, 100, 36),
			18, Color(0, 0, 0, 0.55))
		dtext(c, "HOOK", Vector2(sb.get_center().x, sb.position.y - 22), 25, Color.WHITE)
	elif phase == PH_AIM:
		rrect(c, Rect2(cx - 276, 1006, 552, 52), 24, Color(0, 0, 0, 0.45))
		dtext(c, "Tap to position • swipe up to bowl", Vector2(cx, 1033), 27, Color.WHITE)
	elif phase == PH_ROLL:
		rrect(c, Rect2(cx - 220, 1006, 440, 52), 24, Color(0, 0, 0, 0.45))
		dtext(c, "The gust has it!" if absf(wind) > 0.55 else "Rolling...",
			Vector2(cx, 1033), 28, accent2())
	# frame pips
	for i in frames_total:
		var p := Vector2(w - 212.0 + float(i) * 36.0, 282)
		var colr := Color(accent2(), 0.95) if i + 1 == frame_no else \
			(Color(0.35, 0.95, 0.6, 0.9) if i + 1 < frame_no else Color(1, 1, 1, 0.35))
		c.draw_circle(p, 13.5, colr)
		dtext(c, str(i + 1), p, 23, Color(0.10, 0.07, 0.20))
	if msg_t > 0.0 and msg != "":
		rrect(c, Rect2(50, 306, w - 100, 50), 24, Color(0, 0, 0, 0.58))
		dtext(c, msg, Vector2(cx, 331), 30, accent2())

func selftest_step(_i: int) -> void:
	if phase != PH_AIM:
		return
	bot_wait += 1
	if bot_stage == 0:
		if bot_wait < 9:
			return
		# search start + hook + power, simulating the exact wind
		# forecast the flags are showing (advanced by the hold
		# time before release); gutter lines are heavily fined
		var best_value := -1e9
		for si in range(-8, 9):
			var start_lx := float(si) * 0.1
			for spi in range(-4, 5):
				var try_spin := float(spi) * 0.25
				for pw in [0.5, 0.7, 0.9]:
					var lx := start_lx
					var vx := try_spin * 0.12
					var t := 0.02
					var speed: float = 0.42 + float(pw) * 0.56
					var sim_clock := clock_t + 0.22
					var dt := 1.0 / 60.0
					var hit_set: Array[int] = []
					var gutter := false
					for step in 130:
						sim_clock += dt
						speed = maxf(0.32, speed - dt * 0.04)
						t += speed * dt
						vx += _wind_at(sim_clock) * 0.85 * dt
						if t > 0.42:
							vx += try_spin * 1.05 * dt
						vx *= exp(-0.55 * dt)
						lx += vx * dt
						if absf(lx) > 1.04 and t < 0.82:
							gutter = true
							break
						for pi in pins.size():
							var p: Dictionary = pins[pi]
							if not bool(p["standing"]) or pi in hit_set:
								continue
							if t >= float(p["t"]) - 0.012 \
									and absf(lx - float(p["x"])) < 0.215:
								hit_set.append(pi)
						if t > 1.02:
							break
					# pin topple-chain closure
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
					if gutter:
						value -= 90.0
					value += float(pw) * 5.0
					if value > best_value:
						best_value = value
						bot_start = start_lx
						bot_spin = try_spin
						bot_power = pw
		var press_pos := Vector2(_sx(bot_start, 0.02), 1080)
		press(press_pos)
		drag(press_pos + Vector2(bot_spin * 170.0, -bot_power * 300.0),
			Vector2.ZERO)
		bot_stage = 1
		bot_wait = 0
	elif bot_stage == 1 and bot_wait >= 7:
		release(drag_now)
		bot_stage = 2

# Menu motif (extracted verbatim from core draw_menu_art, "rooftopbowling" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	center.y += 30
	# rooftop lane at dusk: flags streaming with the wind,
	# pins on the deck, street and a car far below
	var rbc_panel := Rect2(center + Vector2(-196, -152),
		Vector2(392, 304))
	rrect(c, rbc_panel, 30, Color(0.30, 0.20, 0.48))
	c.draw_rect(Rect2(center + Vector2(-196, -40),
		Vector2(392, 64)), Color(0.72, 0.38, 0.34))
	c.draw_circle(center + Vector2(142, -116), 21,
		Color(0.96, 0.94, 0.86))
	c.draw_circle(center + Vector2(133, -122), 18,
		Color(0.30, 0.20, 0.48))
	for rbc_i in 18:
		var rbc_sx: float = -182.0 + fmod(float(rbc_i) * 83.0, 364.0)
		var rbc_sy: float = -142.0 + fmod(float(rbc_i) * 37.0, 84.0)
		c.draw_circle(center + Vector2(rbc_sx, rbc_sy),
			2.2, Color(1, 1, 1, 0.75))
	# skyline silhouettes with lit windows
	for rbc_k in 4:
		var rbc_bx: float = -196.0 + float(rbc_k) * 104.0
		var rbc_bh: float = 74.0 + float((rbc_k * 53) % 3) * 24.0
		c.draw_rect(Rect2(center + Vector2(rbc_bx, 24.0 - rbc_bh),
			Vector2(92, rbc_bh)), Color(0.16, 0.13, 0.30))
		for rbc_w in 6:
			if (rbc_k + rbc_w) % 3 != 0:
				c.draw_rect(Rect2(center + Vector2(
					rbc_bx + 12.0 + float(rbc_w % 3) * 28.0,
					34.0 - rbc_bh + float(rbc_w / 3) * 30.0),
					Vector2(14, 17)), Color(1.0, 0.80, 0.42, 0.92))
	# water tower left, chimney pots right
	c.draw_line(center + Vector2(-168, 24), center + Vector2(-156, -44),
		Color(0.14, 0.11, 0.26), 7.0, true)
	c.draw_line(center + Vector2(-118, 24), center + Vector2(-130, -44),
		Color(0.14, 0.11, 0.26), 7.0, true)
	rrect(c, Rect2(center + Vector2(-172, -96), Vector2(58, 54)),
		8, Color(0.20, 0.16, 0.36))
	c.draw_polygon(PackedVector2Array([
		center + Vector2(-178, -94), center + Vector2(-143, -126),
		center + Vector2(-108, -94)]),
		PackedColorArray([Color(0.14, 0.11, 0.26)]))
	for rbc_k2 in 3:
		rrect(c, Rect2(center + Vector2(118.0 + float(rbc_k2) * 26.0,
			-52), Vector2(18, 76)), 4, Color(0.36, 0.22, 0.24))
		rrect(c, Rect2(center + Vector2(115.0 + float(rbc_k2) * 26.0,
			-62), Vector2(24, 12)), 4, Color(0.46, 0.30, 0.30))
	# building facade + street far below the deck
	c.draw_rect(Rect2(center + Vector2(-196, 24),
		Vector2(392, 128)), Color(0.24, 0.18, 0.34))
	for rbc_row in 3:
		for rbc_col in 8:
			var rbc_wx: float = -182.0 + float(rbc_col) * 48.0
			var rbc_wy: float = 40.0 + float(rbc_row) * 34.0
			if absf(rbc_wx + 10.0) < 118.0 - float(rbc_row) * 14.0:
				continue
			c.draw_rect(Rect2(center + Vector2(rbc_wx, rbc_wy),
				Vector2(20, 24)),
				Color(1.0, 0.80, 0.42, 0.95)
				if (rbc_row + rbc_col) % 3 != 1
				else Color(0.13, 0.16, 0.30))
	c.draw_rect(Rect2(center + Vector2(-196, 118),
		Vector2(392, 34)), Color(0.13, 0.13, 0.20))
	for rbc_k3 in 5:
		c.draw_rect(Rect2(center + Vector2(
			-180.0 + float(rbc_k3) * 78.0, 132), Vector2(36, 6)),
			Color(0.95, 0.90, 0.60, 0.8))
	var rbc_car_x: float = -170.0 + fmod(time_alive * 46.0, 340.0)
	rrect(c, Rect2(center + Vector2(rbc_car_x, 122), Vector2(46, 14)),
		5, accent())
	rrect(c, Rect2(center + Vector2(rbc_car_x + 10, 113),
		Vector2(26, 11)), 4, accent().darkened(0.15))
	c.draw_circle(center + Vector2(rbc_car_x + 11, 137), 5,
		Color(0.06, 0.06, 0.10))
	c.draw_circle(center + Vector2(rbc_car_x + 36, 137), 5,
		Color(0.06, 0.06, 0.10))
	c.draw_circle(center + Vector2(rbc_car_x + 48, 128), 3.5,
		Color(1.0, 0.96, 0.75))
	# roof deck + short wooden lane
	c.draw_polygon(PackedVector2Array([
		center + Vector2(-128, 118), center + Vector2(128, 118),
		center + Vector2(86, -8), center + Vector2(-86, -8)]),
		PackedColorArray([Color(0.34, 0.28, 0.40)]))
	rrect(c, Rect2(center + Vector2(-86, -34), Vector2(172, 26)),
		6, Color(0.42, 0.30, 0.34), Color(0.28, 0.19, 0.22), 3)
	for rbc_k4 in 7:
		var rbc_lx: float = -72.0 + float(rbc_k4) * 24.0
		c.draw_circle(center + Vector2(rbc_lx,
			-26.0 + sin(float(rbc_k4) * 1.7) * 3.5), 4.5,
			Color(1.0, 0.85, 0.45))
		c.draw_circle(center + Vector2(rbc_lx,
			-26.0 + sin(float(rbc_k4) * 1.7) * 3.5), 8.5,
			Color(1.0, 0.85, 0.45, 0.25))
	c.draw_polygon(PackedVector2Array([
		center + Vector2(-104, 118), center + Vector2(104, 118),
		center + Vector2(64, 6), center + Vector2(-64, 6)]),
		PackedColorArray([Color(0.82, 0.62, 0.38)]))
	for rbc_i2 in range(-2, 3):
		c.draw_line(center + Vector2(float(rbc_i2) * 40.0, 114),
			center + Vector2(float(rbc_i2) * 24.0, 8),
			Color(0.70, 0.50, 0.28, 0.7), 3.5, true)
	for rbc_k5 in 4:
		var rbc_tt: float = 0.18 + float(rbc_k5) * 0.22
		var rbc_hw: float = lerpf(104.0, 64.0, rbc_tt)
		var rbc_ly: float = lerpf(118.0, 6.0, rbc_tt)
		c.draw_line(center + Vector2(-rbc_hw, rbc_ly),
			center + Vector2(rbc_hw, rbc_ly),
			Color(0.70, 0.50, 0.28, 0.45), 3.0, true)
	# roof-edge warning stripes
	for rbc_side in [-1.0, 1.0]:
		for rbc_k6 in 5:
			var rbc_tt2: float = 0.08 + float(rbc_k6) * 0.21
			var rbc_ex: float = rbc_side * lerpf(114.0, 72.0, rbc_tt2)
			var rbc_ey: float = lerpf(112.0, 12.0, rbc_tt2)
			rrect(c, Rect2(center + Vector2(rbc_ex - 11, rbc_ey - 7),
				Vector2(22, 14)), 3,
				Color(0.95, 0.78, 0.25) if rbc_k6 % 2 == 0
				else Color(0.16, 0.14, 0.22))
	# flags streaming with the wind along both edges
	var rbc_wind: float = 0.55 + 0.35 * sin(time_alive * 1.9)
	for rbc_side2 in [-1.0, 1.0]:
		for rbc_k7 in 2:
			var rbc_tt3: float = 0.22 + float(rbc_k7) * 0.52
			var rbc_fp: Vector2 = center + Vector2(
				rbc_side2 * lerpf(122.0, 82.0, rbc_tt3),
				lerpf(104.0, 16.0, rbc_tt3))
			var rbc_ph: float = lerpf(84.0, 58.0, rbc_tt3)
			var rbc_top: Vector2 = rbc_fp + Vector2(0, -rbc_ph)
			c.draw_line(rbc_fp, rbc_top, Color(0.30, 0.28, 0.34), 4.5, true)
			c.draw_circle(rbc_top, 4.5, Color(0.95, 0.85, 0.45))
			var rbc_flen: float = 20.0 + absf(rbc_wind) * 34.0
			var rbc_wave: float = sin(time_alive * 9.0
				+ rbc_fp.y * 0.05) * 5.0
			c.draw_polygon(PackedVector2Array([
				rbc_top + Vector2(0, 2),
				rbc_top + Vector2(rbc_flen * 0.55, 2 + rbc_wave),
				rbc_top + Vector2(rbc_flen, 2 + rbc_wave * 1.6),
				rbc_top + Vector2(rbc_flen * 0.55, 20 - rbc_wave),
				rbc_top + Vector2(0, 20)]),
				PackedColorArray([accent()]))
			c.draw_polygon(PackedVector2Array([
				rbc_top + Vector2(0, 11),
				rbc_top + Vector2(rbc_flen * 0.55, 11 + rbc_wave * 0.5),
				rbc_top + Vector2(rbc_flen, 2 + rbc_wave * 1.6),
				rbc_top + Vector2(rbc_flen * 0.55, 20 - rbc_wave),
				rbc_top + Vector2(0, 20)]),
				PackedColorArray([accent2()]))
	# wind streaks bending across the lane
	for rbc_k8 in 4:
		var rbc_wy2: float = 6.0 + float(rbc_k8) * 30.0
		var rbc_wx2: float = -150.0 + fmod(time_alive * 130.0
			+ float(rbc_k8) * 97.0, 300.0)
		c.draw_line(center + Vector2(rbc_wx2, rbc_wy2),
			center + Vector2(rbc_wx2 + 34.0 + rbc_wind * 30.0, rbc_wy2),
			Color(1, 1, 1, 0.35), 4.0, true)
	# pin rack, one toppled toward the edge
	var rbc_spots: Array = [Vector2(0, 34), Vector2(-34, 16),
		Vector2(34, 16), Vector2(-62, -2), Vector2(0, -2),
		Vector2(62, -2)]
	for rbc_i3 in range(rbc_spots.size() - 1, -1, -1):
		var rbc_sp: Vector2 = rbc_spots[rbc_i3]
		var rbc_base: Vector2 = center + rbc_sp
		var rbc_s: float = 21.0
		c.draw_circle(rbc_base + Vector2(0, 3), rbc_s * 0.62,
			Color(0.08, 0.06, 0.16, 0.35))
		var rbc_profile: Array = [[-0.52, 0.0], [-0.60, -0.38],
			[-0.52, -0.95], [-0.30, -1.38], [-0.26, -1.66],
			[-0.34, -1.92], [-0.30, -2.18], [0.30, -2.18],
			[0.34, -1.92], [0.26, -1.66], [0.30, -1.38],
			[0.52, -0.95], [0.60, -0.38], [0.52, 0.0]]
		var rbc_pts := PackedVector2Array()
		for rbc_pt in rbc_profile:
			var rbc_pv: Array = rbc_pt
			rbc_pts.append(rbc_base + Vector2(
				float(rbc_pv[0]) * rbc_s, float(rbc_pv[1]) * rbc_s))
		c.draw_polygon(rbc_pts,
			PackedColorArray([Color(0.97, 0.96, 0.93)]))
		for rbc_i4 in rbc_pts.size():
			c.draw_line(rbc_pts[rbc_i4],
				rbc_pts[(rbc_i4 + 1) % rbc_pts.size()],
				Color(0.78, 0.76, 0.72), 2.0, true)
		for rbc_k9 in 2:
			var rbc_ny2: float = -1.52 - float(rbc_k9) * 0.22
			rrect(c, Rect2(rbc_base + Vector2(-0.30 * rbc_s,
				rbc_ny2 * rbc_s - 1.5), Vector2(0.60 * rbc_s, 3.5)),
				2, accent())
	# the ball, curving with the gust; a second one falling
	# off the edge toward the street
	var rbc_ball: Vector2 = center + Vector2(
		-38.0 + sin(time_alive * 1.4) * 10.0, 88)
	c.draw_circle(rbc_ball + Vector2(0, 17), 23,
		Color(0.08, 0.05, 0.16, 0.40))
	c.draw_circle(rbc_ball, 25.0, Color(0.30, 0.22, 0.62))
	c.draw_arc(rbc_ball, 25.0, 0, TAU, 36,
		Color(0.18, 0.12, 0.42), 3.0, true)
	c.draw_arc(rbc_ball, 18.0, time_alive * 2.0,
		time_alive * 2.0 + PI * 1.25, 22, accent2(), 4.5, true)
	c.draw_arc(rbc_ball, 12.0, time_alive * 2.0 + 2.2,
		time_alive * 2.0 + 2.2 + PI * 1.1, 18, accent(), 4.0, true)
	c.draw_circle(rbc_ball + Vector2(-8, -10), 5,
		Color(1, 1, 1, 0.55))
	var rbc_fall_y: float = 58.0 + fmod(time_alive * 62.0, 58.0)
	var rbc_fall: Vector2 = center + Vector2(152, rbc_fall_y)
	for rbc_i5 in 3:
		c.draw_line(rbc_fall + Vector2(float(rbc_i5 - 1) * 11.0, -20),
			rbc_fall + Vector2(float(rbc_i5 - 1) * 11.0, -42),
			Color(1, 1, 1, 0.45), 3.5, true)
	c.draw_circle(rbc_fall, 14.0, Color(0.30, 0.22, 0.62))
	c.draw_arc(rbc_fall, 10.0, 0.6, 0.6 + PI * 1.2, 18, accent2(), 3.5, true)
	c.draw_circle(rbc_fall + Vector2(-5, -6), 3,
		Color(1, 1, 1, 0.55))
	rrect(c, rbc_panel, 30, Color(0, 0, 0, 0),
		Color(0.14, 0.10, 0.30), 8)
