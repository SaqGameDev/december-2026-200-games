# Beach Bowling Pins — bowling on packed sand with coconut pins.
# The beach lane SLOPES sideways: tide-line arrows show which way is
# downhill, the slope flips every frame, and the ball curves downhill
# the whole way — compensate with your start position and spin.
# Coconut pins are round: knocked coconuts ROLL and can chain-topple
# their neighbours. Dark wet-sand patches grab the ball and slow it.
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
	var ssign := _round_int(cf, "slope_start_sign", -1, 1)
	var sdir := _round_int(cf, "slope_dir", -1, 1)
	var sstr := _round_float(cf, "slope_strength", 0.0, 1.0)
	var pins_s := _round_pins_load(cf)
	var raw_p: Variant = cf.get_value("round", "patches", null)
	if lvl == -9999 or frame == -9999 or balln == -9999 or scr == -9999 \
			or ssign == 0 or ssign == -9999 or sdir == 0 or sdir == -9999 \
			or sstr == -99999.0 or pins_s.is_empty() \
			or not (raw_p is Array) or (raw_p as Array).size() > 4:
		return {}
	var patches_s: Array = []
	for e_v in raw_p:
		if not (e_v is Array) or (e_v as Array).size() != 4:
			return {}
		var e: Array = e_v
		var px := _round_efloat(e, 0, -1.0, 1.0)
		var pt := _round_efloat(e, 1, 0.0, 1.0)
		var prx := _round_efloat(e, 2, 0.0, 1.0)
		var prt := _round_efloat(e, 3, 0.0, 0.5)
		if px == -99999.0 or pt == -99999.0 or prx == -99999.0 \
				or prt == -99999.0:
			return {}
		patches_s.append([px, pt, prx, prt])
	if balln == 1:
		for e in pins_s:
			if int(e[2]) != 1:
				return {}  # ball 1 always faces a full rack
	return {"level": lvl, "frame": frame, "ball": balln, "score": scr,
		"slope_start_sign": ssign, "slope_dir": sdir,
		"slope_strength": sstr, "patches": patches_s, "pins": pins_s}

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
	var patches_s: Array = []
	for pa in patches:
		patches_s.append([float(pa["x"]), float(pa["t"]),
			float(pa["rx"]), float(pa["rt"])])
	var cf := ConfigFile.new()
	cf.set_value("round", "v", 1)
	cf.set_value("round", "level", level)
	cf.set_value("round", "frame", frame_no)
	cf.set_value("round", "ball", ball_no)
	cf.set_value("round", "score", score)
	cf.set_value("round", "slope_start_sign", int(slope_start_sign))
	cf.set_value("round", "slope_dir", int(slope_dir))
	cf.set_value("round", "slope_strength", slope_strength)
	cf.set_value("round", "patches", patches_s)
	cf.set_value("round", "pins", pins_s)
	cf.save("user://round.cfg")

func _round_apply(sv: Dictionary) -> void:
	frame_no = int(sv["frame"])
	ball_no = int(sv["ball"])
	score = int(sv["score"])
	slope_start_sign = float(int(sv["slope_start_sign"]))
	slope_dir = float(int(sv["slope_dir"]))
	slope_strength = float(sv["slope_strength"])
	patches.clear()
	for e in sv["patches"]:
		patches.append({"x": float(e[0]), "t": float(e[1]),
			"rx": float(e[2]), "rt": float(e[3])})
	_rack_pins()
	for i in pins.size():
		var e: Array = sv["pins"][i]
		pins[i]["x"] = float(e[0])
		pins[i]["t"] = float(e[1])
		pins[i]["rx"] = float(e[0])
		pins[i]["rt"] = float(e[1])
		pins[i]["standing"] = int(e[2]) == 1
		pins[i]["cleared"] = int(e[3]) == 1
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
var target_score: int = 280
var pins: Array = []            # coconut dicts (see _rack_pins)
var slope_dir: float = 1.0      # +1 downhill to the right, -1 to the left
var slope_strength: float = 0.4
var slope_start_sign: float = 1.0
var patches: Array = []         # wet-sand patches {x, t, rx, rt}
var ball_lx: float = 0.0        # lane coords: -1..1 across, t 0..1 down lane
var ball_t: float = 0.02
var ball_vx: float = 0.0
var ball_speed: float = 0.0
var spin: float = 0.0
var power: float = 0.0
var gutter: bool = false
var stopped: bool = false
var roll_time: float = 0.0
var settle_t: float = 0.0
var dragging: bool = false
var drag_start := Vector2.ZERO
var drag_now := Vector2.ZERO
var msg: String = ""
var msg_t: float = 0.0
var shells: Array = []

func game_config() -> Dictionary:
	return {
		"title": "Beach Bowling Pins",
		"subtitle": "Mind the slope. Roll the coconuts.",
		"howto": "Bowling on packed sand — and the beach SLOPES. Tide-line arrows on the lane point downhill, and your ball curves that way for the whole roll. The slope flips direction every frame and steepens as levels rise, so start uphill or spin against it.\n\nTap to position the ball, SWIPE UP to bowl; swipe sideways for spin. The pins are COCONUTS: round, wobbly, and they ROLL when knocked — a rolling coconut can chain-topple its neighbours. Dark wet-sand patches grab the ball and slow it down; arrive too slowly and it stops in the sand.\n\n10 coconuts, two balls per frame. Strike = +50, spare = +30. Beat the target over 5 frames.",
		"hint": "Swipe up — the slope curves your ball",
		"motif": "coconutpins",
		"has_levels": true,
		"bg_top": Color(0.11, 0.50, 0.66), "bg_bot": Color(0.91, 0.79, 0.54),
		"accent": Color(1.0, 0.48, 0.27), "accent2": Color(0.18, 0.77, 0.65),
		"panel": Color(0.03, 0.22, 0.29, 0.94),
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
	target_score = 240 + mini(level, 4) * 40  # cap 400: 5-frame absolute max is 750; 720 at L12 was 96% of max, 1240 at L25 unwinnable (Pass 10)
	msg = ""
	msg_t = 0.0
	slope_start_sign = 1.0 if rng.randf() < 0.5 else -1.0
	shells.clear()
	var r := RandomNumberGenerator.new()
	r.seed = 5150 + level
	for i in 70:
		shells.append({"x": r.randf(), "y": r.randf_range(0.30, 0.98),
			"r": r.randf_range(2.5, 5.5), "side": 1.0 if r.randf() < 0.5 else -1.0})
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
				"wobble": 0.0, "will_fall": false, "phase": rng.randf() * TAU,
			})

func _new_frame() -> void:
	_rack_pins()
	ball_no = 1
	# the beach tilts the other way each frame, a touch steeper each time
	slope_dir = slope_start_sign if frame_no % 2 == 1 else -slope_start_sign
	slope_strength = minf(0.26 + float(level) * 0.055 + float(frame_no - 1) * 0.035, 0.85)
	patches.clear()
	var n_patch := 2 + (1 if level >= 3 else 0)
	for i in n_patch:
		patches.append({
			"x": rng.randf_range(-0.62, 0.62),
			"t": 0.30 + float(i) * 0.19 + rng.randf_range(-0.04, 0.04),
			"rx": rng.randf_range(0.24, 0.34), "rt": 0.065,
		})
	_reset_ball()

func _reset_ball() -> void:
	phase = PH_AIM
	ball_lx = 0.0
	ball_t = 0.02
	ball_vx = 0.0
	ball_speed = 0.0
	spin = 0.0
	power = 0.0
	gutter = false
	stopped = false
	roll_time = 0.0
	dragging = false
	_round_save()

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
	if power < 0.22:
		spin = 0.0
		power = 0.0
		sfx("tap", 1.0)
		return
	phase = PH_ROLL
	ball_vx = 0.0
	ball_speed = 0.58 + power * 0.58
	roll_time = 0.0
	sfx("shoot", 0.65 + power * 0.5)
	buzz(25)
	burst(_screen(ball_lx, ball_t) + Vector2(0, 30), Color(0.93, 0.80, 0.55), 12, 150.0)

# ------------------------------------------------------------ simulation
func _in_patch(lx: float, t: float) -> bool:
	for p in patches:
		var dx := (lx - float(p["x"])) / float(p["rx"])
		var dt := (t - float(p["t"])) / float(p["rt"])
		if dx * dx + dt * dt < 1.0:
			return true
	return false

func tick_game(delta: float) -> void:
	msg_t = maxf(0.0, msg_t - delta)
	_update_coconuts(delta)
	if phase == PH_ROLL:
		roll_time += delta
		var wet := _in_patch(ball_lx, ball_t) and not gutter
		ball_speed = maxf(0.0, ball_speed - delta * (0.85 if wet else 0.05))
		ball_t += ball_speed * delta
		if not gutter:
			# the slope pulls downhill for the whole roll; spin hooks late
			ball_vx += slope_dir * slope_strength * 0.40 * delta
			var hook := clampf((ball_t - 0.42) / 0.42, 0.0, 1.0)
			ball_vx += spin * 0.72 * hook * delta
			ball_lx += ball_vx * delta
			if absf(ball_lx) > 1.04 and ball_t < 0.80:
				gutter = true
				ball_lx = signf(ball_lx) * 1.16
				ball_vx = 0.0
				msg = "INTO THE DUNES!"
				msg_t = 1.5
				sfx("fail", 0.9)
			_check_ball_hits()
		if ball_speed < 0.16 and ball_t < 0.80 and not gutter:
			stopped = true
			msg = "STUCK IN THE SAND!"
			msg_t = 1.5
			sfx("fail", 0.8)
			phase = PH_SETTLE
			settle_t = 0.9
		elif ball_t >= 1.04 or roll_time > 3.4:
			phase = PH_SETTLE
			settle_t = 1.0
	elif phase == PH_SETTLE:
		settle_t -= delta
		if settle_t <= 0.0:
			_after_ball()

func _check_ball_hits() -> void:
	var reach := 0.23 + power * 0.05
	for i in pins.size():
		var p: Dictionary = pins[i]
		if not bool(p["standing"]):
			continue
		if ball_t < float(p["t"]) - 0.012:
			continue
		var dx := absf(ball_lx - float(p["x"]))
		if dx < reach:
			var dir := signf(float(p["x"]) - ball_lx)
			_knock(i, dir if dir != 0.0 else slope_dir, 0.55 + power * 0.6)
			ball_vx += -dir * 0.10
			ball_speed = maxf(0.30, ball_speed - 0.05)
		elif dx < reach + 0.14 and float(p["wobble"]) <= 0.0:
			# grazed: the coconut rocks on its round bottom…
			p["wobble"] = 0.65
			p["will_fall"] = dx < reach + 0.055 and power > 0.55
			sfx("bounce", 1.3)

func _knock(i: int, dir: float, strength: float) -> void:
	var p: Dictionary = pins[i]
	if not bool(p["standing"]):
		return
	p["standing"] = false
	p["wobble"] = 0.0
	p["rx"] = float(p["x"])
	p["rt"] = float(p["t"])
	# round coconuts roll off — sideways, and a little down the lane
	p["vx"] = dir * (0.30 + strength * 0.45)
	p["vt"] = 0.10 + strength * 0.10
	var at := _screen(float(p["x"]), float(p["t"])) + Vector2(0, -34)
	add_score(10, at, accent2())
	burst(at, Color(0.85, 0.70, 0.48), 10, 180.0)
	sfx("hit", rng.randf_range(0.85, 1.2))
	buzz(18)

func _update_coconuts(delta: float) -> void:
	for i in pins.size():
		var p: Dictionary = pins[i]
		if bool(p["cleared"]):
			continue
		if bool(p["standing"]):
			if float(p["wobble"]) > 0.0:
				p["wobble"] = float(p["wobble"]) - delta
				if float(p["wobble"]) <= 0.0 and bool(p["will_fall"]):
					_knock(i, slope_dir, 0.35)   # …and topples downhill
			continue
		# rolling coconut: friction, slope pull, chain-topples neighbours
		var vx := float(p["vx"])
		var vt := float(p["vt"])
		if absf(vx) < 0.03 and vt < 0.02:
			continue
		vx += slope_dir * slope_strength * 0.16 * delta
		vx = move_toward(vx, 0.0, delta * 0.55)
		vt = move_toward(vt, 0.0, delta * 0.30)
		p["vx"] = vx
		p["vt"] = vt
		p["rx"] = float(p["rx"]) + vx * delta
		p["rt"] = float(p["rt"]) + vt * delta
		p["phase"] = float(p["phase"]) + vx * delta * 9.0
		if absf(vx) > 0.14:
			for j in pins.size():
				var q: Dictionary = pins[j]
				if not bool(q["standing"]):
					continue
				var dx := float(q["x"]) - float(p["rx"])
				var dt := (float(q["t"]) - float(p["rt"])) * 3.0
				if sqrt(dx * dx + dt * dt) < 0.35:
					_knock(j, signf(dx) if dx != 0.0 else signf(vx), 0.45)
					p["vx"] = vx * 0.45

func _standing_count() -> int:
	var n := 0
	for p in pins:
		if bool(p["standing"]):
			n += 1
	return n

func _after_ball() -> void:
	var down := 10 - _standing_count()
	if ball_no == 1 and down == 10:
		add_score(50, Vector2(W() * 0.5, 440), accent())
		msg = "STRIKE! +50"
		msg_t = 1.8
		sfx("levelup", 1.0)
		burst(Vector2(W() * 0.5, 410), accent(), 34, 350.0)
		do_shake(6.0)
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
		add_score(30, Vector2(W() * 0.5, 440), accent())
		msg = "SPARE! +30"
		msg_t = 1.8
		sfx("success", 1.0)
	_end_frame()

func _end_frame() -> void:
	if frame_no >= frames_total:
		_round_finish()
		phase = PH_DONE
		if score >= target_score:
			game_over(true, "Beach bowling champion! %d points, target was %d." % [score, target_score])
		else:
			game_over(false, "%d points — the target was %d. Bowl uphill of the slope!" % [score, target_score])
		return
	frame_no += 1
	_new_frame()
	msg = "Slope flips %s!" % ("RIGHT" if slope_dir > 0.0 else "LEFT")
	msg_t = 1.6

func hud_text() -> String:
	return "Frame %d/%d • B%d" % [frame_no, frames_total, ball_no]

# ------------------------------------------------------------ drawing
func _draw_coconut(c: Control, center: Vector2, r: float, phase_a: float, alpha: float) -> void:
	c.draw_circle(center + Vector2(0, r * 0.72), r * 0.9, Color(0.45, 0.32, 0.14, 0.35 * alpha))
	c.draw_circle(center, r, Color(0.42, 0.27, 0.15, alpha))
	c.draw_circle(center + Vector2(-r * 0.28, -r * 0.34), r * 0.62, Color(0.55, 0.37, 0.21, alpha))
	c.draw_arc(center, r, 0, TAU, 36, Color(0.28, 0.17, 0.09, alpha), 3.0, true)
	# fibrous husk arcs
	for i in 3:
		var a := phase_a + i * TAU / 3.0
		c.draw_arc(center + Vector2(cos(a), sin(a)) * r * 0.45, r * 0.5,
			a + 0.4, a + 2.2, 14, Color(0.30, 0.19, 0.10, 0.7 * alpha), 2.5, true)
	# the three dark eyes, rotating as it rolls / rocking as it wobbles
	for i in 3:
		var a2 := phase_a + i * TAU / 3.0 + 0.5
		c.draw_circle(center + Vector2(cos(a2), sin(a2)) * r * 0.34, r * 0.13,
			Color(0.16, 0.09, 0.05, alpha))
	c.draw_circle(center + Vector2(-r * 0.36, -r * 0.44), r * 0.18, Color(1, 1, 1, 0.55 * alpha))

func _draw_ball(c: Control, p: Vector2, r: float) -> void:
	c.draw_circle(p + Vector2(0, r * 0.62), r * 0.92, Color(0.45, 0.32, 0.14, 0.35))
	c.draw_circle(p, r, Color(0.08, 0.48, 0.55))
	c.draw_arc(p, r, 0, TAU, 40, accent2(), 3.5, true)
	var rot := ball_t * 14.0
	for i in 3:
		var a := rot + i * TAU / 3.0
		c.draw_circle(p + Vector2(cos(a), sin(a)) * r * 0.54, r * 0.20, accent())
	c.draw_circle(p + Vector2(-r * 0.34, -r * 0.38), r * 0.24, Color(1, 1, 1, 0.85))
	for i in 3:
		var a2 := rot * 0.7 + i * 0.55
		c.draw_circle(p + Vector2(cos(a2), sin(a2)) * r * 0.30, r * 0.09, Color(0.03, 0.20, 0.24))

func _draw_palm(c: Control, base: Vector2, lean: float, sc: float) -> void:
	var top := base + Vector2(lean * 54.0 * sc, -210.0 * sc)
	var pts := PackedVector2Array()
	for k in 9:
		var t := float(k) / 8.0
		pts.append(base.lerp(top, t) + Vector2(sin(t * PI) * lean * 18.0 * sc, 0))
	c.draw_polyline(pts, Color(0.52, 0.38, 0.24), 15.0 * sc, true)
	for i in 6:
		var a := -PI * 0.92 + float(i) * PI / 5.2
		var frond := PackedVector2Array()
		for k in 7:
			var t := float(k) / 6.0
			frond.append(top + Vector2(cos(a) * 104.0 * sc * t,
				sin(a) * 62.0 * sc * t + t * t * 56.0 * sc))
		c.draw_polyline(frond, Color(0.16, 0.62, 0.34), 7.0 * sc, true)
	c.draw_circle(top + Vector2(-12 * sc, 10 * sc), 13.0 * sc, Color(0.42, 0.27, 0.15))
	c.draw_circle(top + Vector2(13 * sc, 12 * sc), 11.0 * sc, Color(0.48, 0.31, 0.17))

func draw_game(c: Control) -> void:
	var w := W()
	var h := H()
	var cx := w * 0.5
	# --- sea + sky behind the pins
	c.draw_rect(Rect2(0, 96, w, 150), Color(0.45, 0.80, 0.95))
	c.draw_circle(Vector2(w - 66, 150), 30, Color(1, 0.90, 0.45))
	c.draw_circle(Vector2(w - 66, 150), 42, Color(1, 0.90, 0.45, 0.30))
	c.draw_rect(Rect2(0, 246, w, 120), Color(0.10, 0.58, 0.78))
	for lane in 3:
		var pts := PackedVector2Array()
		for k in 25:
			var t := float(k) / 24.0
			pts.append(Vector2(t * w, 272.0 + lane * 30.0 +
				sin(t * PI * 8.0 + time_alive * 2.2 + lane * 1.7) * 4.0))
		c.draw_polyline(pts, Color(1, 1, 1, 0.55 - lane * 0.12), 4.0, true)
	# --- surrounding dry sand + shells
	c.draw_rect(Rect2(0, 366, w, h - 366), Color(0.96, 0.85, 0.60))
	for s in shells:
		var sx := cx + float(s["side"]) * (262.0 + float(s["x"]) * 84.0)
		c.draw_circle(Vector2(sx, float(s["y"]) * h), float(s["r"]), Color(1, 0.90, 0.84, 0.9))
	_draw_palm(c, Vector2(52, 640), 1.0, 1.0)
	_draw_palm(c, Vector2(w - 46, 700), -1.0, 0.88)
	# --- sign
	rrect(c, Rect2(104, 108, w - 268, 76), 20, Color(0.44, 0.31, 0.19, 0.96), accent2(), 3)
	dtext(c, "COCONUT COVE", Vector2(cx - 26, 136), 38, Color(1, 0.95, 0.85))
	dtext(c, "Target %d  •  Lv %d" % [target_score, level], Vector2(cx - 26, 168), 26, Color(1, 1, 1, 0.92), false)
	# slope pill: direction + strength pips
	var slope_word := "SLOPE  →" if slope_dir > 0.0 else "←  SLOPE"
	rrect(c, Rect2(cx - 168, 196, 300, 48), 22, Color(0, 0, 0, 0.62))
	dtext(c, slope_word, Vector2(cx - 72, 220), 30, Color(1.0, 0.62, 0.42))
	var pips := clampi(int(round(slope_strength * 5.0)), 1, 5)
	for i in 5:
		c.draw_circle(Vector2(cx + 26 + i * 22, 220), 8.5,
			accent() if i < pips else Color(1, 1, 1, 0.28))
	# --- packed-sand lane (darker, raked) with dune gutters
	c.draw_polygon(PackedVector2Array([
		Vector2(_sx(-1, 0), _lane_y(0) + 76), Vector2(_sx(1, 0), _lane_y(0) + 76),
		Vector2(_sx(1, 1), _lane_y(1)), Vector2(_sx(-1, 1), _lane_y(1))]),
		PackedColorArray([Color(0.88, 0.72, 0.46)]))
	for side in [-1.0, 1.0]:
		c.draw_polygon(PackedVector2Array([
			Vector2(_sx(side * 1.0, 0), _lane_y(0) + 76), Vector2(_sx(side * 1.26, 0), _lane_y(0) + 76),
			Vector2(_sx(side * 1.26, 1), _lane_y(1)), Vector2(_sx(side * 1.0, 1), _lane_y(1))]),
			PackedColorArray([Color(0.93, 0.79, 0.53)]))
		# driftwood lane edging
		c.draw_line(_screen(side * 1.0, 0.0) + Vector2(0, 72), _screen(side * 1.0, 1.0),
			Color(0.52, 0.40, 0.28), 7.0, true)
		for i in 7:
			var t := 0.06 + float(i) * 0.14
			c.draw_circle(_screen(side * 1.13, t), lerpf(15.0, 8.0, t), Color(0.90, 0.75, 0.49))
	# rake lines down the lane
	for i in range(-4, 5):
		var lx := float(i) * 0.22
		c.draw_line(_screen(lx, 0.0) + Vector2(0, 72), _screen(lx, 1.0),
			Color(0.70, 0.54, 0.32, 0.35 if i % 2 == 0 else 0.18), 3.0, true)
	# tide-line arrows: chevrons marching downhill across the lane
	for row in 3:
		var t := 0.24 + float(row) * 0.20
		var drift := fmod(time_alive * 0.22 + float(row) * 0.33, 1.0)
		for i in 3:
			var lx := -0.78 + fmod(float(i) / 3.0 + drift, 1.0) * 1.56
			if slope_dir < 0.0:
				lx = -lx
			var p := _screen(lx, t)
			var s := lerpf(21.0, 12.0, t)
			c.draw_polyline(PackedVector2Array([
				p + Vector2(-slope_dir * s * 0.7, -s), p + Vector2(slope_dir * s * 0.7, 0),
				p + Vector2(-slope_dir * s * 0.7, s)]), Color(accent(), 0.85), 6.0, true)
	# wet-sand patches
	for p in patches:
		var center := _screen(float(p["x"]), float(p["t"]))
		var rw := float(p["rx"]) * _half_w(float(p["t"]))
		var rh := rw * 0.34
		var blob := PackedVector2Array()
		for k in 20:
			var a := float(k) / 20.0 * TAU
			var wob := 1.0 + 0.14 * sin(a * 3.0 + float(p["x"]) * 9.0)
			blob.append(center + Vector2(cos(a) * rw * wob, sin(a) * rh * wob))
		c.draw_polygon(blob, PackedColorArray([Color(0.62, 0.48, 0.30, 0.85)]))
		c.draw_arc(center, rw * 0.55, 0.2, PI - 0.2, 20, Color(1, 1, 1, 0.35), 3.0, true)
	# foul line of shells
	for i in range(-6, 7):
		c.draw_circle(_screen(float(i) * 0.17, 0.045), 6.0, Color(1, 0.92, 0.86))
	# aim preview (simulated slope + spin + patch drag)
	if phase == PH_AIM and dragging and power > 0.05:
		var lx := ball_lx
		var vx := 0.0
		var t := 0.02
		var speed := 0.58 + power * 0.58
		var dt := 1.0 / 45.0
		for step in 60:
			speed = maxf(0.0, speed - dt * (0.85 if _in_patch(lx, t) else 0.05))
			t += speed * dt
			vx += slope_dir * slope_strength * 0.40 * dt
			var hook := clampf((t - 0.42) / 0.42, 0.0, 1.0)
			vx += spin * 0.72 * hook * dt
			lx += vx * dt
			if step % 2 == 0:
				c.draw_circle(_screen(clampf(lx, -1.2, 1.2), minf(t, 1.0)),
					6.5 - step * 0.06, Color(accent2(), 0.85 - step * 0.011))
			if t > 0.98 or speed < 0.16:
				break
	# coconut pins (back row first)
	for i in range(pins.size() - 1, -1, -1):
		var p: Dictionary = pins[i]
		if bool(p["cleared"]):
			continue
		if bool(p["standing"]):
			var base := _screen(float(p["x"]), float(p["t"]))
			var r := lerpf(40.0, 27.0, float(p["t"]))
			# little sand mound it sits in
			c.draw_circle(base + Vector2(0, r * 0.78), r * 0.85, Color(0.82, 0.66, 0.40))
			var rock := 0.0
			if float(p["wobble"]) > 0.0:
				rock = sin(time_alive * 26.0) * 0.30 * clampf(float(p["wobble"]) / 0.65, 0.0, 1.0)
			_draw_coconut(c, base + Vector2(sin(rock) * r * 0.7, -absf(cos(rock)) * 2.0),
				r, float(p["phase"]) + rock, 1.0)
		else:
			var pos := _screen(clampf(float(p["rx"]), -1.3, 1.3), clampf(float(p["rt"]), 0.0, 1.05))
			var r2 := lerpf(40.0, 27.0, clampf(float(p["rt"]), 0.0, 1.0))
			_draw_coconut(c, pos, r2, float(p["phase"]), 0.92)
	# ball
	if phase != PH_DONE:
		var bp := _screen(ball_lx, ball_t)
		var br := lerpf(46.0, 21.0, clampf(ball_t, 0.0, 1.0))
		if phase == PH_AIM:
			c.draw_arc(bp, br + 12.0 + sin(time_alive * 5.0) * 3.0, 0, TAU, 40, Color(accent2(), 0.85), 4.0, true)
		_draw_ball(c, bp, br)
	# spare coconuts in a bucket (bottom left)
	rrect(c, Rect2(16, h - 190, 116, 162), 20, Color(0.44, 0.31, 0.19, 0.95), accent2(), 3)
	dtext(c, "SPARES", Vector2(74, h - 164), 24, Color(1, 0.95, 0.85))
	for i in 3:
		_draw_coconut(c, Vector2(74, h - 132 + i * 40), 19.0, float(i) * 1.3, 1.0)
	# meters while dragging
	if phase == PH_AIM and dragging:
		var pb := Rect2(w - 148, h - 330, 44, 270)
		rrect(c, pb, 20, Color(0, 0, 0, 0.5))
		rrect(c, Rect2(pb.position + Vector2(5, pb.size.y * (1.0 - power) + 5),
			Vector2(34, maxf(0.0, pb.size.y * power - 10))), 15, accent() if power > 0.9 else accent2())
		rrect(c, Rect2(pb.get_center().x - 42, pb.position.y - 40, 84, 36),
			18, Color(0, 0, 0, 0.55))
		dtext(c, "PWR", Vector2(pb.get_center().x, pb.position.y - 22), 25, Color.WHITE)
		var sb := Rect2(cx - 150, h - 62, 300, 30)
		rrect(c, sb, 15, Color(0, 0, 0, 0.5))
		c.draw_line(sb.get_center() + Vector2(0, -12), sb.get_center() + Vector2(0, 12), Color.WHITE, 3.0, true)
		c.draw_circle(sb.get_center() + Vector2(spin * 132.0, 0), 13, accent())
		rrect(c, Rect2(sb.get_center().x - 43, sb.position.y - 38, 86, 36),
			18, Color(0, 0, 0, 0.55))
		dtext(c, "SPIN", Vector2(sb.get_center().x, sb.position.y - 20), 25, Color.WHITE)
	elif phase == PH_AIM:
		rrect(c, Rect2(cx - 272, h - 78, 544, 52), 24, Color(0, 0, 0, 0.58))
		dtext(c, "Tap to position • swipe up to bowl", Vector2(cx, h - 51), 27, Color(1, 1, 1, 0.95))
	# frame pips
	for i in frames_total:
		var p := Vector2(w - 178.0 + i * 36.0, 220)
		var colr := Color(accent(), 0.95) if i + 1 == frame_no else \
			(Color(0.35, 0.95, 0.6, 0.9) if i + 1 < frame_no else Color(1, 1, 1, 0.30))
		c.draw_circle(p, 13.5, colr)
		dtext(c, str(i + 1), p, 23, Color(0.10, 0.16, 0.18))
	if msg_t > 0.0 and msg != "":
		rrect(c, Rect2(60, 366, w - 120, 54), 24, Color(0, 0, 0, 0.68))
		dtext(c, msg, Vector2(cx, 393), 31, Color(0.45, 0.92, 0.78))

func draw_menu_art(c: Control) -> void:
	var center := Vector2(W() * 0.5, H() * 0.365 + sin(time_alive * 2.2) * 6.0)
	c.draw_circle(center, 122, Color(accent2(), 0.16))
	c.draw_arc(center, 122, 0, TAU, 48, Color(1, 1, 1, 0.4), 3.0, true)
	# sand lane sliver with downhill arrows
	c.draw_polygon(PackedVector2Array([center + Vector2(-104, 118), center + Vector2(104, 118),
		center + Vector2(72, 6), center + Vector2(-72, 6)]),
		PackedColorArray([Color(0.88, 0.72, 0.46)]))
	for i in 3:
		var p := center + Vector2(-52 + i * 52, 84)
		c.draw_polyline(PackedVector2Array([p + Vector2(-9, -13), p + Vector2(11, 0),
			p + Vector2(-9, 13)]), Color(accent(), 0.9), 6.0, true)
	# coconut rack
	var spots: Array = [Vector2(0, -16), Vector2(-46, -48), Vector2(46, -48),
		Vector2(-88, -80), Vector2(0, -80), Vector2(88, -80)]
	for i in range(spots.size() - 1, -1, -1):
		var sp: Vector2 = spots[i]
		_draw_coconut(c, center + sp, 30.0, float(i) * 0.9, 1.0)
	_draw_ball(c, center + Vector2(-8, 96), 32)
	# palm fronds overhead
	for i in 5:
		var a := -PI * 0.9 + float(i) * PI / 4.6
		var frond := PackedVector2Array()
		for k in 7:
			var t := float(k) / 6.0
			frond.append(center + Vector2(-96, -104) + Vector2(cos(a) * 96.0 * t,
				sin(a) * 54.0 * t + t * t * 44.0))
		c.draw_polyline(frond, Color(0.16, 0.62, 0.34), 6.0, true)
	c.draw_polygon(star_points(center + Vector2(104, -100), 22, 10), PackedColorArray([accent()]))

func selftest_step(_i: int) -> void:
	if phase != PH_AIM or dragging:
		return
	# search start + spin, simulating slope curve and wet-sand drag,
	# so the bot bowls uphill and lets the beach bring it back
	var best_start := 0.0
	var best_spin := 0.0
	var best_value := -1e9
	var try_power := 0.88
	for si in range(-10, 11):
		var start_lx := float(si) * 0.08
		for spi in range(-10, 11):
			var try_spin := float(spi) * 0.1
			var lx := start_lx
			var vx := 0.0
			var t := 0.02
			var speed := 0.58 + try_power * 0.58
			var dt := 1.0 / 60.0
			var hit_set: Array[int] = []
			for step in 110:
				speed = maxf(0.0, speed - dt * (0.85 if _in_patch(lx, t) else 0.05))
				t += speed * dt
				vx += slope_dir * slope_strength * 0.40 * dt
				var hook := clampf((t - 0.42) / 0.42, 0.0, 1.0)
				vx += try_spin * 0.72 * hook * dt
				lx += vx * dt
				if absf(lx) > 1.04 and t < 0.80:
					break
				if speed < 0.16 and t < 0.80:
					break
				for pi in pins.size():
					var p: Dictionary = pins[pi]
					if not bool(p["standing"]) or pi in hit_set:
						continue
					if t >= float(p["t"]) - 0.012 and absf(lx - float(p["x"])) < 0.275:
						hit_set.append(pi)
				if t > 1.0:
					break
			# chain estimate: rolling coconuts reach their neighbours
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
						if sqrt(dx * dx + dtt * dtt) < 0.42:
							reached.append(pi)
							grew = true
							break
			var value := float(reached.size()) * 10.0 + float(hit_set.size())
			if value > best_value:
				best_value = value
				best_start = start_lx
				best_spin = try_spin
	var press_pos := Vector2(_sx(best_start, 0.02), 1080)
	press(press_pos)
	drag(press_pos + Vector2(best_spin * 170.0, -try_power * 300.0), Vector2.ZERO)
	release(press_pos)
