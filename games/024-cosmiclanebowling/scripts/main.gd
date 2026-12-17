# Cosmic Lane Bowling — glow bowling down a neon perspective lane.
# Tap to position the ball, swipe up to bowl: swipe length is power,
# sideways swipe bends spin/hook into the ball. 10 pins with chain-knock
# physics. Each frame one pin LIGHTS UP — knock it down FIRST and the
# frame's pin points double. Strikes and spares pay real bonuses.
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
	var lit := _round_int(cf, "lit_idx", 0, 9)
	var litb := _round_int(cf, "lit_bonus", 0, 1)
	var firstk := _round_int(cf, "first_knock_done", 0, 1)
	var fpts := _round_int(cf, "frame_pin_pts", 0, 100)
	var fdown := _round_int(cf, "frame_pins_down", 0, 10)
	var pins_s := _round_pins_load(cf)
	if lvl == -9999 or frame == -9999 or balln == -9999 or scr == -9999 \
			or lit == -9999 or litb == -9999 or firstk == -9999 \
			or fpts == -9999 or fdown == -9999 or pins_s.is_empty() \
			or fpts != fdown * 10 or (litb == 1 and firstk == 0):
		return {}
	var standing_n := 0
	for e in pins_s:
		standing_n += int(e[2])
	if fdown != 10 - standing_n:
		return {}
	if balln == 1 and standing_n != 10:
		return {}  # ball 1 always faces a full rack
	return {"level": lvl, "frame": frame, "ball": balln, "score": scr,
		"lit_idx": lit, "lit_bonus": litb, "first_knock_done": firstk,
		"frame_pin_pts": fpts, "frame_pins_down": fdown, "pins": pins_s}

func _round_save() -> void:
	if not _round_active or phase != PH_AIM:
		return  # checkpoint is ball-start; mid-roll keeps the last one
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
	cf.set_value("round", "lit_idx", lit_idx)
	cf.set_value("round", "lit_bonus", 1 if lit_bonus else 0)
	cf.set_value("round", "first_knock_done", 1 if first_knock_done else 0)
	cf.set_value("round", "frame_pin_pts", frame_pin_pts)
	cf.set_value("round", "frame_pins_down", frame_pins_down)
	cf.set_value("round", "pins", pins_s)
	cf.save("user://round.cfg")

func _round_apply(sv: Dictionary) -> void:
	frame_no = int(sv["frame"])
	ball_no = int(sv["ball"])
	score = int(sv["score"])
	lit_idx = int(sv["lit_idx"])
	lit_bonus = int(sv["lit_bonus"]) == 1
	first_knock_done = int(sv["first_knock_done"]) == 1
	frame_pin_pts = int(sv["frame_pin_pts"])
	frame_pins_down = int(sv["frame_pins_down"])
	_rack_pins()
	for i in pins.size():
		var e: Array = sv["pins"][i]
		pins[i]["x"] = float(e[0])
		pins[i]["t"] = float(e[1])
		pins[i]["standing"] = int(e[2]) == 1
		pins[i]["cleared"] = int(e[3]) == 1
		if not bool(pins[i]["standing"]):
			pins[i]["fall_t"] = 1.0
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
var ball_no: int = 1            # 1 or 2 within the frame
var target_score: int = 300
var pins: Array = []            # {x, t, standing, fall_t, dir, cleared}
var lit_idx: int = 0
var lit_bonus: bool = false     # lit pin was knocked first this frame
var first_knock_done: bool = false
var frame_pin_pts: int = 0
var frame_pins_down: int = 0
var ball_lx: float = 0.0        # lane coords: -1..1 across, t 0..1 down lane
var ball_t: float = 0.02
var ball_vx: float = 0.0
var spin: float = 0.0
var power: float = 0.0
var gutter: bool = false
var roll_time: float = 0.0
var settle_t: float = 0.0
var dragging: bool = false
var drag_start := Vector2.ZERO
var drag_now := Vector2.ZERO
var msg: String = ""
var msg_t: float = 0.0
var stars: Array = []

func game_config() -> Dictionary:
	return {
		"title": "Cosmic Lane Bowling",
		"subtitle": "Hook it into the pocket. Chase the lit pin.",
		"howto": "Tap to position the ball, then SWIPE UP to bowl. A longer swipe means more power; swiping sideways adds SPIN, so the ball hooks as it travels.\n\nEach frame one pin LIGHTS UP pink. Knock that pin down FIRST and the frame's pin points DOUBLE.\n\n10 pins, two balls per frame. Strike = +50, spare = +30. Stray too wide and you will find the gutter.\n\nBeat the target score over 5 frames to win the level.",
		"hint": "Swipe up to bowl — sideways for spin",
		"motif": "pins",
		"has_levels": true,
		"bg_top": Color(0.07, 0.03, 0.18), "bg_bot": Color(0.18, 0.06, 0.40),
		"accent": Color(0.18, 0.90, 1.0), "accent2": Color(1.0, 0.30, 0.82),
		"panel": Color(0.10, 0.05, 0.26, 0.94),
		"ink": Color(1, 1, 1),
	}

# ------------------------------------------------------------ lane mapping
func _lane_y(t: float) -> float:
	return lerpf(1152.0, 322.0, pow(clampf(t, 0.0, 1.0), 0.94))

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
	target_score = 250 + mini(level, 5) * 50  # cap 500: 5-frame absolute max is 1250 (lit-first strike every frame); 1500 at L25 was unwinnable (Pass 10)
	msg = ""
	msg_t = 0.0
	stars.clear()
	var r := RandomNumberGenerator.new()
	r.seed = 4242 + level
	for i in 90:
		stars.append({"x": r.randf(), "y": r.randf_range(0.08, 0.55), "r": r.randf_range(1.5, 3.6)})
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
			pins.append({
				"x": (float(i) - float(row) * 0.5) * 0.36,
				"t": 0.845 + float(row) * 0.038,
				"standing": true, "fall_t": 0.0, "dir": 1.0, "cleared": false,
			})

func _new_frame() -> void:
	_rack_pins()
	ball_no = 1
	frame_pin_pts = 0
	frame_pins_down = 0
	first_knock_done = false
	lit_bonus = false
	# light one pin — bias toward the front so the chase is fair
	var pool: Array[int] = [0, 0, 1, 2, 1, 2, 4, 3, 5, 6, 7, 8, 9]
	lit_idx = pool[rng.randi_range(0, pool.size() - 1)]
	_reset_ball()

func _reset_ball() -> void:
	phase = PH_AIM
	ball_lx = 0.0
	ball_t = 0.02
	ball_vx = 0.0
	spin = 0.0
	power = 0.0
	gutter = false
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
	# tap position sets where the ball starts across the lane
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
		# a tap: just reposition, stay in aim phase
		spin = 0.0
		power = 0.0
		sfx("tap", 1.0)
		return
	phase = PH_ROLL
	ball_vx = 0.0
	roll_time = 0.0
	sfx("shoot", 0.65 + power * 0.5)
	buzz(25)

# ------------------------------------------------------------ simulation
func tick_game(delta: float) -> void:
	msg_t = maxf(0.0, msg_t - delta)
	_update_pins(delta)
	if phase == PH_ROLL:
		roll_time += delta
		var speed := 0.52 + power * 0.52
		ball_t += speed * delta
		if not gutter:
			var hook := clampf((ball_t - 0.42) / 0.42, 0.0, 1.0)
			ball_vx += spin * 0.95 * hook * delta
			ball_lx += ball_vx * delta
			if absf(ball_lx) > 1.04 and ball_t < 0.80:
				gutter = true
				ball_lx = signf(ball_lx) * 1.16
				ball_vx = 0.0
				msg = "GUTTER BALL!"
				msg_t = 1.5
				sfx("fail", 0.9)
			_check_ball_hits()
		if ball_t >= 1.04 or roll_time > 3.2:
			phase = PH_SETTLE
			settle_t = 0.95
	elif phase == PH_SETTLE:
		settle_t -= delta
		if settle_t <= 0.0:
			_after_ball()

func _check_ball_hits() -> void:
	var reach := 0.23 + power * 0.06
	for i in pins.size():
		var p: Dictionary = pins[i]
		if not bool(p["standing"]):
			continue
		if ball_t >= float(p["t"]) - 0.012 and absf(ball_lx - float(p["x"])) < reach:
			_knock(i, signf(float(p["x"]) - ball_lx) if float(p["x"]) != ball_lx else 1.0)
			ball_vx += -signf(float(p["x"]) - ball_lx) * 0.10   # deflect

func _knock(i: int, dir: float) -> void:
	var p: Dictionary = pins[i]
	if not bool(p["standing"]):
		return
	p["standing"] = false
	p["fall_t"] = 0.0001
	p["dir"] = dir if dir != 0.0 else 1.0
	frame_pins_down += 1
	frame_pin_pts += 10
	var at := _screen(float(p["x"]), float(p["t"])) + Vector2(0, -46)
	if not first_knock_done:
		first_knock_done = true
		if i == lit_idx:
			lit_bonus = true
			msg = "LIT PIN FIRST — frame x2!"
			msg_t = 1.8
			popup(at + Vector2(0, -40), "x2 FRAME!", accent2())
			burst(at, accent2(), 26, 300.0)
			sfx("success", 1.15)
			buzz(40)
	add_score(10, at, accent())
	burst(at, Color(0.75, 0.95, 1.0), 10, 190.0)
	sfx("hit", rng.randf_range(0.9, 1.25))

func _update_pins(delta: float) -> void:
	# falling pins chain-knock their neighbours
	for i in pins.size():
		var p: Dictionary = pins[i]
		if bool(p["standing"]) or bool(p["cleared"]):
			continue
		var ft := float(p["fall_t"])
		if ft <= 0.0:
			continue
		ft += delta
		p["fall_t"] = ft
		if ft > 0.07 and ft < 0.38:
			for j in pins.size():
				var q: Dictionary = pins[j]
				if not bool(q["standing"]):
					continue
				var dx := float(q["x"]) - float(p["x"])
				var dt := (float(q["t"]) - float(p["t"])) * 3.0
				var dist := sqrt(dx * dx + dt * dt)
				if dist < 0.40 or (dist < 0.47 and rng.randf() < 0.65):
					_knock(j, signf(dx) if dx != 0.0 else float(p["dir"]))

func _standing_count() -> int:
	var n := 0
	for p in pins:
		if bool(p["standing"]):
			n += 1
	return n

func _after_ball() -> void:
	var down := 10 - _standing_count()
	if ball_no == 1 and down == 10:
		add_score(50, Vector2(W() * 0.5, 430), accent())
		msg = "STRIKE! +50"
		msg_t = 1.8
		sfx("levelup", 1.0)
		burst(Vector2(W() * 0.5, 400), accent(), 34, 360.0)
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
	# second ball done
	if down == 10:
		add_score(30, Vector2(W() * 0.5, 430), accent())
		msg = "SPARE! +30"
		msg_t = 1.8
		sfx("success", 1.0)
	_end_frame()

func _end_frame() -> void:
	if lit_bonus and frame_pin_pts > 0:
		add_score(frame_pin_pts, Vector2(W() * 0.5, 500), accent2())
		popup(Vector2(W() * 0.5, 452), "LIT BONUS +%d" % frame_pin_pts, accent2())
		sfx("collect", 1.1)
	if frame_no >= frames_total:
		_round_finish()
		phase = PH_DONE
		if score >= target_score:
			game_over(true, "Cosmic champion! %d points, target was %d." % [score, target_score])
		else:
			game_over(false, "%d points — the target was %d. Chase the lit pin!" % [score, target_score])
		return
	frame_no += 1
	_new_frame()

func hud_text() -> String:
	return "Frame %d/%d • Ball %d" % [frame_no, frames_total, ball_no]

# ------------------------------------------------------------ drawing
func _draw_pin(c: Control, base: Vector2, hgt: float, lit: bool, alpha: float) -> void:
	var wdt := hgt * 0.42
	if lit:
		var pulse := 0.5 + 0.3 * sin(time_alive * 7.0)
		c.draw_circle(base + Vector2(0, -hgt * 0.5), hgt * 0.72, Color(accent2(), pulse * 0.35 * alpha))
		c.draw_arc(base + Vector2(0, -hgt * 0.5), hgt * 0.66, 0, TAU, 36, Color(accent2(), alpha), 4.0, true)
		c.draw_polygon(star_points(base + Vector2(0, -hgt - 16), 15, 7), PackedColorArray([Color(accent2(), alpha)]))
	# body: bulb + neck + head
	var body := Color(0.96, 0.98, 1.0, alpha)
	var pts := PackedVector2Array()
	var prof: Array = [[0.50, 0.0], [0.52, 0.14], [0.44, 0.34], [0.26, 0.52], [0.24, 0.64],
		[0.34, 0.80], [0.30, 0.94], [0.0, 1.0]]
	for k in prof.size():
		pts.append(base + Vector2(-float(prof[k][0]) * wdt, -float(prof[k][1]) * hgt))
	for k in range(prof.size() - 2, -1, -1):
		pts.append(base + Vector2(float(prof[k][0]) * wdt, -float(prof[k][1]) * hgt))
	c.draw_polygon(pts, PackedColorArray([body]))
	var stripe := accent2() if lit else Color(0.95, 0.25, 0.45, alpha)
	c.draw_line(base + Vector2(-wdt * 0.25, -hgt * 0.60), base + Vector2(wdt * 0.25, -hgt * 0.60), stripe, hgt * 0.07, true)
	c.draw_line(base + Vector2(-wdt * 0.27, -hgt * 0.70), base + Vector2(wdt * 0.27, -hgt * 0.70), stripe, hgt * 0.07, true)
	c.draw_circle(base + Vector2(-wdt * 0.18, -hgt * 0.30), wdt * 0.13, Color(1, 1, 1, 0.75 * alpha))

func _draw_ball(c: Control, p: Vector2, r: float) -> void:
	c.draw_circle(p + Vector2(0, r * 0.6), r * 0.92, Color(0, 0, 0, 0.35))
	c.draw_circle(p, r, Color(0.16, 0.08, 0.38))
	c.draw_arc(p, r, 0, TAU, 40, accent(), 3.5, true)
	var rot := ball_t * 14.0
	for i in 3:
		var a := rot + i * TAU / 3.0
		c.draw_circle(p + Vector2(cos(a), sin(a)) * r * 0.52, r * 0.20, accent2())
	c.draw_circle(p + Vector2(-r * 0.34, -r * 0.38), r * 0.24, Color(1, 1, 1, 0.85))
	# finger holes
	for i in 3:
		var a2 := rot * 0.7 + i * 0.55
		c.draw_circle(p + Vector2(cos(a2), sin(a2)) * r * 0.30, r * 0.09, Color(0.05, 0.03, 0.12))

func draw_game(c: Control) -> void:
	var w := W()
	var h := H()
	var cx := w * 0.5
	# cosmic backdrop: stars + ringed planet
	for s in stars:
		var tw := 0.45 + 0.4 * sin(time_alive * 2.4 + float(s["x"]) * 40.0)
		c.draw_circle(Vector2(float(s["x"]) * w, float(s["y"]) * h), float(s["r"]), Color(1, 1, 1, tw))
	var planet := Vector2(88, 216)
	c.draw_circle(planet, 42, Color(0.45, 0.30, 0.85))
	c.draw_circle(planet + Vector2(-13, -13), 30, Color(0.58, 0.42, 0.98))
	c.draw_arc(planet, 64, PI * 0.12, PI * 0.88, 30, Color(accent(), 0.8), 6.0, true)
	c.draw_arc(planet, 64, PI * 1.12, PI * 1.88, 30, Color(accent2(), 0.55), 5.0, true)
	c.draw_circle(Vector2(w - 62, 156), 23, Color(0.92, 0.94, 1.0))
	c.draw_circle(Vector2(w - 72, 148), 6, Color(0.75, 0.78, 0.88))
	c.draw_circle(Vector2(w - 52, 166), 4.5, Color(0.75, 0.78, 0.88))
	# masking sign
	rrect(c, Rect2(120, 112, w - 240, 76), 20, Color(0.10, 0.05, 0.30, 0.92), accent(), 3)
	dtext(c, "COSMIC LANES", Vector2(cx, 140), 38, accent())
	dtext(c, "Target %d  •  Lv %d" % [target_score, level], Vector2(cx, 172), 27, Color(1, 1, 1, 0.9), false)
	# neighbouring lanes (dark, neon edges)
	for side in [-1.0, 1.0]:
		var near_x: float = cx + float(side) * (_half_w(0.0) + 74.0)
		var far_x: float = cx + float(side) * (_half_w(1.0) + 52.0)
		c.draw_polygon(PackedVector2Array([
			Vector2(near_x - side * 66, _lane_y(0.0) + 60), Vector2(near_x + side * 66, _lane_y(0.0) + 60),
			Vector2(far_x + side * 44, _lane_y(1.0)), Vector2(far_x - side * 44, _lane_y(1.0))]),
			PackedColorArray([Color(0.13, 0.08, 0.34)]))
		c.draw_line(Vector2(near_x - side * 66, _lane_y(0.0) + 60), Vector2(far_x - side * 44, _lane_y(1.0)),
			Color(accent2(), 0.5), 3.0, true)
	# pin deck back wall
	c.draw_rect(Rect2(_sx(-1.28, 1.0), 268, _half_w(1.0) * 2.56, 92), Color(0.08, 0.04, 0.26))
	c.draw_line(Vector2(_sx(-1.28, 1.0), 268), Vector2(_sx(1.28, 1.0), 268), accent2(), 4.0, true)
	dtext(c, "★ LIT PIN FIRST = FRAME x2 ★", Vector2(cx, 250), 25, accent2())
	# main lane surface
	c.draw_polygon(PackedVector2Array([
		Vector2(_sx(-1, 0), _lane_y(0) + 70), Vector2(_sx(1, 0), _lane_y(0) + 70),
		Vector2(_sx(1, 1), _lane_y(1)), Vector2(_sx(-1, 1), _lane_y(1))]),
		PackedColorArray([Color(0.30, 0.20, 0.62)]))
	# lane planks + sheen
	for i in range(-4, 5):
		var lx := float(i) * 0.22
		c.draw_line(_screen(lx, 0.0) + Vector2(0, 66), _screen(lx, 1.0),
			Color(1, 1, 1, 0.10 if i % 2 == 0 else 0.05), 3.0, true)
	c.draw_polygon(PackedVector2Array([
		Vector2(_sx(-0.34, 0), _lane_y(0) + 70), Vector2(_sx(0.10, 0), _lane_y(0) + 70),
		Vector2(_sx(0.02, 1), _lane_y(1)), Vector2(_sx(-0.24, 1), _lane_y(1))]),
		PackedColorArray([Color(1, 1, 1, 0.07)]))
	# gutters
	for side in [-1.0, 1.0]:
		c.draw_polygon(PackedVector2Array([
			Vector2(_sx(side * 1.0, 0), _lane_y(0) + 70), Vector2(_sx(side * 1.24, 0), _lane_y(0) + 70),
			Vector2(_sx(side * 1.24, 1), _lane_y(1)), Vector2(_sx(side * 1.0, 1), _lane_y(1))]),
			PackedColorArray([Color(0.10, 0.06, 0.30)]))
		c.draw_line(_screen(side * 1.12, 0.0) + Vector2(0, 66), _screen(side * 1.12, 1.0),
			Color(accent(), 0.75), 4.0, true)
		c.draw_line(_screen(side * 1.0, 0.0) + Vector2(0, 66), _screen(side * 1.0, 1.0),
			Color(accent2(), 0.85), 4.0, true)
	# lane arrows + dots
	for i in range(-2, 3):
		var lx := float(i) * 0.36
		var at := 0.40 - absf(float(i)) * 0.035
		var p := _screen(lx, at)
		c.draw_polygon(PackedVector2Array([p + Vector2(0, -17), p + Vector2(10, 12), p + Vector2(-10, 12)]),
			PackedColorArray([Color(accent(), 0.8)]))
	for i in range(-3, 4):
		c.draw_circle(_screen(float(i) * 0.26, 0.22), 5.5, Color(accent2(), 0.75))
	# foul line + approach
	c.draw_line(_screen(-1.24, 0.045), _screen(1.24, 0.045), Color(1, 1, 1, 0.8), 5.0, true)
	# aim preview (simulated hook path)
	if phase == PH_AIM and dragging and power > 0.05:
		var lx := ball_lx
		var vx := 0.0
		var t := 0.02
		var dt := 1.0 / 45.0
		for step in 46:
			t += (0.52 + power * 0.52) * dt
			var hook := clampf((t - 0.42) / 0.42, 0.0, 1.0)
			vx += spin * 0.95 * hook * dt
			lx += vx * dt
			if step % 2 == 0:
				var fade := 0.85 - step * 0.014
				c.draw_circle(_screen(clampf(lx, -1.2, 1.2), minf(t, 1.0)), 6.5 - step * 0.07,
					Color(accent(), fade))
			if t > 0.98:
				break
	# pins (back row first so front pins overlap)
	for i in range(pins.size() - 1, -1, -1):
		var p: Dictionary = pins[i]
		if bool(p["cleared"]):
			continue
		var base := _screen(float(p["x"]), float(p["t"]))
		var hgt := lerpf(96.0, 58.0, float(p["t"]))
		if bool(p["standing"]):
			c.draw_circle(base + Vector2(0, 3), hgt * 0.24, Color(0, 0, 0, 0.30))
			_draw_pin(c, base, hgt, i == lit_idx and not first_knock_done, 1.0)
		else:
			var ft := clampf(float(p["fall_t"]) / 0.45, 0.0, 1.0)
			var slide := float(p["dir"]) * ft * 52.0
			var alpha := 1.0 - ft * 0.55
			c.draw_set_transform(base + Vector2(slide, -ft * 8.0), float(p["dir"]) * ft * 1.45, Vector2.ONE)
			_draw_pin(c, Vector2.ZERO, hgt, false, alpha)
			c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	# ball
	if phase != PH_DONE:
		var bp := _screen(ball_lx, ball_t)
		var br := lerpf(46.0, 21.0, clampf(ball_t, 0.0, 1.0))
		if phase == PH_AIM:
			c.draw_arc(bp, br + 12.0 + sin(time_alive * 5.0) * 3.0, 0, TAU, 40, Color(accent(), 0.8), 4.0, true)
		_draw_ball(c, bp, br)
	# ball return + spare balls
	rrect(c, Rect2(18, h - 196, 118, 168), 22, Color(0.10, 0.06, 0.32, 0.95), accent(), 3)
	dtext(c, "RETURN", Vector2(77, h - 168), 24, accent())
	for i in 3:
		var sp := Vector2(77, h - 132 + i * 42)
		c.draw_circle(sp, 19, [Color(0.16, 0.08, 0.38), Color(0.38, 0.08, 0.30), Color(0.06, 0.30, 0.34)][i])
		c.draw_arc(sp, 19, 0, TAU, 28, accent() if i == 0 else accent2(), 3.0, true)
		c.draw_circle(sp + Vector2(-6, -7), 5, Color(1, 1, 1, 0.8))
	# meters while dragging
	if phase == PH_AIM and dragging:
		var pb := Rect2(w - 150, h - 330, 44, 270)
		rrect(c, pb, 20, Color(0, 0, 0, 0.5))
		rrect(c, Rect2(pb.position + Vector2(5, pb.size.y * (1.0 - power) + 5),
			Vector2(34, pb.size.y * power - 10)), 15, accent2() if power > 0.9 else accent())
		dtext(c, "PWR", Vector2(pb.get_center().x, pb.position.y - 22), 26, Color.WHITE)
		var sb := Rect2(cx - 150, h - 62, 300, 30)
		rrect(c, sb, 15, Color(0, 0, 0, 0.5))
		c.draw_line(sb.get_center() + Vector2(0, -12), sb.get_center() + Vector2(0, 12), Color.WHITE, 3.0, true)
		c.draw_circle(sb.get_center() + Vector2(spin * 132.0, 0), 13, accent2())
		dtext(c, "SPIN", Vector2(sb.get_center().x, sb.position.y - 20), 26, Color.WHITE)
	elif phase == PH_AIM:
		dtext(c, "Tap to position • swipe up to bowl", Vector2(cx, h - 44), 27, Color(1, 1, 1, 0.92))
	# frame pips
	for i in frames_total:
		var p := Vector2(w - 196.0 + i * 40.0, 226)
		var colr := Color(accent(), 0.95) if i + 1 == frame_no else \
			(Color(0.35, 0.95, 0.6, 0.9) if i + 1 < frame_no else Color(1, 1, 1, 0.55))
		c.draw_circle(p, 15, colr)
		dtext(c, str(i + 1), p, 22, Color(0.08, 0.05, 0.22))
	if msg_t > 0.0 and msg != "":
		rrect(c, Rect2(60, 356, w - 120, 54), 24, Color(0, 0, 0, 0.55))
		dtext(c, msg, Vector2(cx, 383), 31, accent())

func draw_menu_art(c: Control) -> void:
	var center := Vector2(W() * 0.5, H() * 0.365 + sin(time_alive * 2.2) * 6.0)
	c.draw_circle(center, 122, Color(accent(), 0.14))
	c.draw_arc(center, 122, 0, TAU, 48, Color(1, 1, 1, 0.35), 3.0, true)
	# mini pin rack
	var spots: Array = [Vector2(0, -6), Vector2(-40, -34), Vector2(40, -34),
		Vector2(-80, -62), Vector2(0, -62), Vector2(80, -62)]
	for i in range(spots.size() - 1, -1, -1):
		var sp: Vector2 = spots[i]
		_draw_pin(c, center + sp + Vector2(0, 62), 92.0, i == 0, 1.0)
	_draw_ball(c, center + Vector2(-6, 96), 34)
	c.draw_polygon(star_points(center + Vector2(104, -92), 24, 11), PackedColorArray([accent2()]))

func selftest_step(_i: int) -> void:
	if phase != PH_AIM or dragging:
		return
	# search start position + spin: hit the lit pin first, maximise chain
	var best_start := 0.0
	var best_spin := 0.0
	var best_value := -1e9
	var try_power := 0.85
	for si in range(-10, 11):
		var start_lx := float(si) * 0.08
		for spi in range(-10, 11):
			var try_spin := float(spi) * 0.1
			var lx := start_lx
			var vx := 0.0
			var t := 0.02
			var dt := 1.0 / 60.0
			var first_hit := -1
			var hit_set: Array[int] = []
			for step in 90:
				t += (0.52 + try_power * 0.52) * dt
				var hook := clampf((t - 0.42) / 0.42, 0.0, 1.0)
				vx += try_spin * 0.95 * hook * dt
				lx += vx * dt
				if absf(lx) > 1.04 and t < 0.80:
					break
				for pi in pins.size():
					var p: Dictionary = pins[pi]
					if not bool(p["standing"]) or pi in hit_set:
						continue
					if t >= float(p["t"]) - 0.012 and absf(lx - float(p["x"])) < 0.28:
						if first_hit < 0:
							first_hit = pi
						hit_set.append(pi)
				if t > 1.0:
					break
			# chain estimate: pins reachable from any direct hit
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
						if sqrt(dx * dx + dtt * dtt) < 0.43:
							reached.append(pi)
							grew = true
							break
			var value := float(reached.size()) * 10.0
			if first_hit == lit_idx and not first_knock_done:
				value += 1000.0
			elif first_hit >= 0:
				value += 5.0
			if value > best_value:
				best_value = value
				best_start = start_lx
				best_spin = try_spin
	var press_pos := Vector2(_sx(best_start, 0.02), 1080)
	press(press_pos)
	drag(press_pos + Vector2(best_spin * 170.0, -try_power * 300.0), Vector2.ZERO)
	release(press_pos)
