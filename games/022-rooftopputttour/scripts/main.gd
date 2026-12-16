# Rooftop Putt Tour — putting across city rooftops at dusk. Roof platforms
# are separated by gaps: carry them with pace or a lob, or fall to the
# street (+1 penalty, reset to the last rooftop). Rooftop vents blow the
# ball sideways inside marked steam zones. 3 holes per level, par scoring.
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
var _round_start: int = 1
var _rest_ball := Vector2.ZERO
var _ckpt_score: int = 0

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
	return "▶  RESUME HOLE %d" % int(sv["hole"])

func _round_load() -> Dictionary:
	var cf := ConfigFile.new()
	if cf.load("user://round.cfg") != OK:
		return {}
	if _round_int(cf, "v", 1, 1) == -9999:
		return {}
	var start := _round_int(cf, "start", 1, 3)
	var hole_v := _round_int(cf, "hole", 1, 3)
	var stk := _round_int(cf, "strokes", 0, 14)
	var tot := _round_int(cf, "total", 0, 42)
	var scr := _round_int(cf, "score", 0, 60000)
	var snk := _round_int(cf, "sunk", 0, 1)
	var bx := _round_float(cf, "ball_x", -60.0, W() + 60.0)
	var by := _round_float(cf, "ball_y", 0.0, H() + 60.0)
	var tpar := _round_int(cf, "total_par", 0, 18)
	var lvl := _round_int(cf, "level", 1, 999)
	var broof := _round_int(cf, "ball_roof", 0, 9)
	var sx := _round_float(cf, "safe_x", -60.0, W() + 60.0)
	var sy := _round_float(cf, "safe_y", 0.0, H() + 60.0)
	var sroof := _round_int(cf, "safe_roof", 0, 9)
	var fur := _round_int(cf, "furthest", 0, 9)
	if start == -9999 or hole_v == -9999 or stk == -9999 or tot == -9999 or scr == -9999 or snk == -9999 or bx == -99999.0 or by == -99999.0 or tpar == -9999 or lvl == -9999 or broof == -9999 or sx == -99999.0 or sy == -99999.0 or sroof == -9999 or fur == -9999 or start > hole_v:
		return {}
	return {"start": start, "hole": hole_v, "strokes": stk, "total": tot, "score": scr, "sunk": snk, "ball": Vector2(bx, by), "total_par": tpar, "level": lvl, "ball_roof": broof, "safe_x": sx, "safe_y": sy, "safe_roof": sroof, "furthest": fur}

func _round_save() -> void:
	if not _round_active:
		return
	var at_rest := ball_v.length() <= 0.0 and not (resetting or not ball_grounded)
	if at_rest or sunk:
		_ckpt_score = score
	if hole == _round_start and strokes == 0 and total_strokes == 0 and score == 0 and not sunk:
		return  # pristine round: nothing worth resuming yet
	var cf := ConfigFile.new()
	cf.set_value("round", "v", 1)
	cf.set_value("round", "start", _round_start)
	cf.set_value("round", "hole", hole)
	cf.set_value("round", "strokes", strokes)
	cf.set_value("round", "total", total_strokes)
	cf.set_value("round", "score", _ckpt_score)
	cf.set_value("round", "sunk", 1 if sunk else 0)
	var bp := ball if sunk else _rest_ball
	cf.set_value("round", "ball_x", bp.x)
	cf.set_value("round", "ball_y", bp.y)
	cf.set_value("round", "total_par", total_par)
	cf.set_value("round", "level", level)
	cf.set_value("round", "ball_roof", ball_roof)
	cf.set_value("round", "safe_x", safe_pos.x)
	cf.set_value("round", "safe_y", safe_pos.y)
	cf.set_value("round", "safe_roof", safe_roof)
	cf.set_value("round", "furthest", furthest_roof)
	cf.save("user://round.cfg")

func _round_apply(sv: Dictionary) -> void:
	_round_start = int(sv["start"])
	hole = int(sv["hole"])
	level = int(sv["level"])
	_setup_hole()
	strokes = int(sv["strokes"])
	total_strokes = int(sv["total"])
	score = int(sv["score"])
	_ckpt_score = score
	ball = sv["ball"]
	ball_v = Vector2.ZERO
	_rest_ball = ball
	total_par = int(sv["total_par"])
	ball_roof = clampi(int(sv["ball_roof"]), 0, roofs.size() - 1)
	safe_roof = clampi(int(sv["safe_roof"]), 0, roofs.size() - 1)
	safe_pos = Vector2(float(sv["safe_x"]), float(sv["safe_y"]))
	furthest_roof = int(sv["furthest"])
	golfer_pos = ball + Vector2(-44, BALL_R)
	if int(sv["sunk"]) == 1:
		# Quit during the sunk/picked-up transition: totals already
		# include this hole, so replay the transition into the next
		# hole (or the round-complete screen on the last hole).
		sunk = true
		sunk_t = 0.9
		ball = cup + Vector2(0, -BALL_R)
		_rest_ball = ball
		msg = "Hole %d complete" % hole
	else:
		msg = "Resumed — hole %d" % hole
	msg_t = 1.6

var hole: int = 1
var roofs: Array = []          # {x, w, top, tint, vent_x(-1 none), vent_dir, vent_str}
var ball := Vector2.ZERO
var ball_v := Vector2.ZERO
var ball_grounded: bool = true
var ball_roof: int = 0
var cup := Vector2.ZERO
var cup_roof: int = 0
var tee := Vector2.ZERO
var par: int = 3
var strokes: int = 0
var total_strokes: int = 0
var total_par: int = 0
var furthest_roof: int = 0
var safe_pos := Vector2.ZERO
var safe_roof: int = 0
var golfer_pos := Vector2.ZERO
var aiming: bool = false
var aim_from := Vector2.ZERO
var aim_to := Vector2.ZERO
var sunk: bool = false
var sunk_t: float = 0.0
var resetting: bool = false
var reset_t: float = 0.0
var shot_t: float = 0.0
var trail: Array = []
var msg: String = ""
var msg_t: float = 0.0

const BALL_R := 14.0
const GRAV := 900.0
const FRICTION := 360.0
const HOLES := 3

func game_config() -> Dictionary:
	return {
		"title": "Rooftop Putt Tour",
		"subtitle": "Putt the skyline. Mind the gaps — and the vents.",
		"howto": "Press and drag back opposite the\nshot, release to putt. Drag\ndown-back to lob; dots preview it.\nCarry the gaps — fall and it is +1\nstroke, restart on the last roof.\nSteam zones shove the ball\nsideways (arrows show the way).\n3 holes: finish within 5 of par on\nlevel 1 (less later) to unlock the\nnext. Holes end at 6 over par.",
		"hint": "Drag back to putt — carry the gaps, dodge the steam!",
		"motif": "rooftopputt",
		"has_levels": true,
		"bg_top": Color(0.16, 0.16, 0.37), "bg_bot": Color(0.48, 0.29, 0.55),
		"accent": Color(1.0, 0.81, 0.36), "accent2": Color(0.35, 0.85, 0.55),
		"panel": Color(0.13, 0.13, 0.32, 0.94),
	}

func _street_y() -> float:
	return H() - 58.0

func reset_game() -> void:
	var _sv := _round_take()
	hole = 1
	total_strokes = 0
	total_par = 0
	msg = ""
	msg_t = 0.0
	_setup_hole()
	_round_active = true
	_round_wiped = false
	if _sv.is_empty():
		_round_start = hole
		_ckpt_score = 0
	else:
		_round_apply(_sv)
	_rest_ball = ball
	_round_save()

func _setup_hole() -> void:
	var r := RandomNumberGenerator.new()
	r.seed = 31000 + level * 104729 + hole * 7919
	roofs.clear()
	var n_roofs := 4 if (hole + level) % 3 != 0 else 5
	par = 3 if n_roofs == 4 else 4
	# build raw layout, then fit to screen width
	var raw: Array = []
	var top := r.randf_range(430.0, 490.0)
	for i in n_roofs:
		var wdt := r.randf_range(200.0, 270.0)
		if i == 0:
			wdt = r.randf_range(230.0, 270.0)
		if i == n_roofs - 1:
			wdt = r.randf_range(250.0, 300.0)
		var gap := 0.0
		if i > 0:
			gap = r.randf_range(74.0, 104.0) + minf(float(level), 8.0) * 5.0
			top = clampf(top + r.randf_range(-78.0, 82.0), 308.0, 528.0)
		raw.append({"w": wdt, "gap": gap, "top": top})
	var total := 0.0
	for item in raw:
		total += float(item["w"]) + float(item["gap"])
	var avail := W() - 72.0
	var scale := avail / total
	var x := 36.0
	var tints := [Color(0.30, 0.27, 0.48), Color(0.36, 0.28, 0.50), Color(0.27, 0.30, 0.52),
		Color(0.40, 0.30, 0.46), Color(0.31, 0.33, 0.55)]
	for i in raw.size():
		var item: Dictionary = raw[i]
		x += float(item["gap"]) * scale
		var wdt := float(item["w"]) * scale
		roofs.append({"x": x, "w": wdt, "top": float(item["top"]),
			"tint": tints[i % tints.size()], "vent_x": -1.0, "vent_dir": 1.0, "vent_str": 0.0})
		x += wdt
	# vents on middle roofs (and the cup roof on later levels)
	var vent_count := mini(1 + int(level / 2) + (hole - 1), n_roofs - 1)
	var placed := 0
	for i in range(1, n_roofs):
		if placed >= vent_count:
			break
		if i == n_roofs - 1 and level < 2:
			continue
		var roof: Dictionary = roofs[i]
		roof["vent_x"] = float(roof["x"]) + float(roof["w"]) * r.randf_range(0.32, 0.68)
		roof["vent_dir"] = 1.0 if r.randf() < 0.5 else -1.0
		roof["vent_str"] = minf(500.0 + level * 28.0, 720.0)
		roofs[i] = roof
		placed += 1
	cup_roof = n_roofs - 1
	var first: Dictionary = roofs[0]
	var last: Dictionary = roofs[cup_roof]
	tee = Vector2(float(first["x"]) + 72.0, float(first["top"]) - BALL_R)
	cup = Vector2(float(last["x"]) + float(last["w"]) - 84.0, float(last["top"]))
	strokes = 0
	furthest_roof = 0
	sunk = false
	resetting = false
	aiming = false
	shot_t = 0.0
	trail.clear()
	ball = tee
	ball_v = Vector2.ZERO
	ball_grounded = true
	ball_roof = 0
	safe_pos = tee
	safe_roof = 0
	golfer_pos = tee + Vector2(-44, BALL_R)
	_msg("Hole %d of %d — par %d. %d rooftops to cross!" % [hole, HOLES, par, n_roofs])

func _msg(text: String) -> void:
	msg = text
	msg_t = 2.2

func _ball_stopped() -> bool:
	return ball_grounded and absf(ball_v.x) <= 1.0 and not sunk and not resetting

func press(pos: Vector2) -> void:
	if not _ball_stopped():
		return
	aiming = true
	aim_from = pos
	aim_to = pos

func drag(pos: Vector2, _rel: Vector2) -> void:
	if aiming:
		aim_to = pos

func _launch_state(pull: Vector2) -> Dictionary:
	var power := clampf(pull.length() * 4.8, 170.0, 1380.0)
	var v := pull.normalized() * power
	var grounded := v.y > -30.0
	if grounded:
		v.y = 0.0
	return {"p": ball, "v": v, "grounded": grounded, "roof": ball_roof, "ev": "", "lip": false}

func release(_pos: Vector2) -> void:
	if not aiming:
		return
	aiming = false
	var pull := aim_from - aim_to
	if pull.length() < 22.0:
		return
	var st := _launch_state(pull)
	ball_v = st["v"]
	ball_grounded = bool(st["grounded"])
	strokes += 1
	shot_t = 0.0
	trail.clear()
	golfer_pos = ball + Vector2(-44.0 * (1.0 if pull.x >= 0.0 else -1.0), BALL_R)
	sfx("hit", 0.95)
	buzz(16)
	_rest_ball = ball
	_round_save()

func _vent_accel(p: Vector2, grounded: bool) -> float:
	var acc := 0.0
	for roof in roofs:
		var vx := float(roof["vent_x"])
		if vx < 0.0:
			continue
		var top := float(roof["top"])
		if absf(p.x - vx) <= 66.0 and p.y <= top + 4.0 and p.y >= top - 205.0:
			acc += float(roof["vent_dir"]) * float(roof["vent_str"]) * (0.42 if grounded else 1.0)
	return acc

# One physics step on a state dict {p, v, grounded, roof, ev, lip}.
# Returns "", "sink", "fall" or "stop". Shared by the game, aim guide, bot.
func _step_ball(st: Dictionary, dt: float) -> String:
	var p: Vector2 = st["p"]
	var v: Vector2 = st["v"]
	st["ev"] = ""
	if bool(st["grounded"]):
		var roof: Dictionary = roofs[int(st["roof"])]
		var top := float(roof["top"])
		p.y = top - BALL_R
		v.y = 0.0
		v.x += _vent_accel(p, true) * dt
		var fric := FRICTION * dt
		if absf(v.x) <= fric and absf(_vent_accel(p, true)) <= FRICTION:
			v.x = 0.0
			st["p"] = p
			st["v"] = v
			# cup capture at rest / slow roll
			if int(st["roof"]) == cup_roof and absf(p.x - cup.x) < 22.0:
				return "sink"
			return "stop"
		v.x -= signf(v.x) * fric
		p.x += v.x * dt
		if int(st["roof"]) == cup_roof and absf(p.x - cup.x) < 22.0 and absf(v.x) < 640.0:
			st["p"] = Vector2(cup.x, top - BALL_R)
			st["v"] = Vector2.ZERO
			return "sink"
		if p.x < float(roof["x"]) + 5.0 or p.x > float(roof["x"]) + float(roof["w"]) - 5.0:
			st["grounded"] = false
			v.y = 0.0
		st["p"] = p
		st["v"] = v
		return ""
	# airborne
	var prev := p
	v.y += GRAV * dt
	v.x += _vent_accel(p, false) * dt
	p += v * dt
	# drop straight into the cup
	if p.distance_to(cup + Vector2(0, -BALL_R)) < 21.0 and v.y > -120.0:
		st["p"] = cup + Vector2(0, -BALL_R)
		st["v"] = Vector2.ZERO
		st["grounded"] = true
		st["roof"] = cup_roof
		return "sink"
	# landing on a roof
	if v.y >= 0.0:
		for i in roofs.size():
			var roof: Dictionary = roofs[i]
			var top := float(roof["top"])
			if p.x >= float(roof["x"]) + 3.0 and p.x <= float(roof["x"]) + float(roof["w"]) - 3.0 \
					and prev.y + BALL_R <= top + 18.0 and p.y + BALL_R >= top:
				p.y = top - BALL_R
				if v.y > 430.0:
					v.y = -v.y * 0.34
					v.x *= 0.84
					st["ev"] = "bounce"
				else:
					v.y = 0.0
					v.x *= 0.92
					st["grounded"] = true
					st["roof"] = i
					st["ev"] = "land"
				st["p"] = p
				st["v"] = v
				return ""
	# building side collision (below roof level, inside the block)
	for i in roofs.size():
		var roof: Dictionary = roofs[i]
		var top := float(roof["top"])
		var rx := float(roof["x"])
		var rw := float(roof["w"])
		if p.y > top + 10.0 and p.y < _street_y() and p.x > rx - BALL_R and p.x < rx + rw + BALL_R:
			if p.x < rx + rw * 0.5:
				p.x = rx - BALL_R
			else:
				p.x = rx + rw + BALL_R
			v.x = -v.x * 0.42
			st["ev"] = "side"
			break
	st["p"] = p
	st["v"] = v
	if p.y >= _street_y() - BALL_R:
		st["p"] = Vector2(p.x, _street_y() - BALL_R)
		return "fall"
	return ""

func tick_game(delta: float) -> void:
	msg_t = maxf(0.0, msg_t - delta)
	if sunk:
		sunk_t -= delta
		if sunk_t <= 0.0:
			_next_hole()
		return
	if resetting:
		reset_t -= delta
		if reset_t <= 0.0:
			resetting = false
			ball = safe_pos
			ball_v = Vector2.ZERO
			ball_grounded = true
			ball_roof = safe_roof
			golfer_pos = ball + Vector2(-44, BALL_R)
			burst(ball, accent2(), 12, 180.0)
			sfx("pop", 1.0)
			_rest_ball = ball
			_check_pickup()
		return
	if _ball_stopped():
		return
	shot_t += delta
	var st := {"p": ball, "v": ball_v, "grounded": ball_grounded, "roof": ball_roof, "ev": "", "lip": false}
	var steps := 4
	for s in steps:
		var result := _step_ball(st, delta / float(steps))
		ball = st["p"]
		ball_v = st["v"]
		ball_grounded = bool(st["grounded"])
		ball_roof = int(st["roof"])
		var ev := str(st["ev"])
		if ev == "bounce" or ev == "side":
			sfx("bounce", 0.9)
			burst(ball + Vector2(0, BALL_R), Color(1, 1, 1, 0.8), 6, 130.0)
		elif ev == "land":
			sfx("bounce", 0.7)
			_on_land()
		if result == "sink":
			_sink()
			return
		if result == "fall":
			_fall()
			return
		if result == "stop":
			_on_stop()
			return
	trail.append(ball)
	if trail.size() > 16:
		trail.pop_front()
	# soft-lock guard: a shot may never roll forever
	if shot_t > 7.0:
		ball_v = Vector2.ZERO
		if not ball_grounded:
			ball = safe_pos
			ball_roof = safe_roof
			ball_grounded = true
		_on_stop()

func _on_land() -> void:
	if ball_roof > furthest_roof:
		furthest_roof = ball_roof
		add_score(40, ball + Vector2(0, -44), accent2())
		popup(ball + Vector2(0, -78), "Rooftop %d!" % (ball_roof + 1), accent2())
		sfx("collect", 1.05)
	var roof: Dictionary = roofs[ball_roof]
	safe_pos = Vector2(clampf(ball.x, float(roof["x"]) + 40.0, float(roof["x"]) + float(roof["w"]) - 40.0),
		float(roof["top"]) - BALL_R)
	safe_roof = ball_roof
	_rest_ball = safe_pos
	_ckpt_score = score
	_round_save()

func _on_stop() -> void:
	ball_v = Vector2.ZERO
	_rest_ball = ball
	if ball_grounded:
		var roof: Dictionary = roofs[ball_roof]
		safe_pos = Vector2(clampf(ball.x, float(roof["x"]) + 36.0, float(roof["x"]) + float(roof["w"]) - 36.0),
			float(roof["top"]) - BALL_R)
		safe_roof = ball_roof
		if ball_roof > furthest_roof:
			_on_land()
	trail.clear()
	_check_pickup()

func _fall() -> void:
	strokes += 1
	resetting = true
	reset_t = 0.9
	ball_v = Vector2.ZERO
	_msg("Street! +1 penalty — back to the last rooftop.")
	burst(ball, Color(1.0, 0.72, 0.45), 24, 280.0)
	sfx("fail", 1.05)
	buzz(45)
	do_shake(5.0)
	_rest_ball = safe_pos
	_round_save()

func _check_pickup() -> void:
	if strokes >= par + 6 and not sunk:
		total_strokes += strokes
		total_par += par
		add_score(30, cup + Vector2(0, -60), Color.WHITE)
		_msg("Picked up after %d strokes on hole %d." % [strokes, hole])
		sunk = true
		sunk_t = 1.5
		ball = cup + Vector2(0, -BALL_R)
	_round_save()

func _sink() -> void:
	sunk = true
	sunk_t = 1.7
	ball = cup + Vector2(0, -BALL_R)
	ball_v = Vector2.ZERO
	total_strokes += strokes
	total_par += par
	var diff := par - strokes
	var label := "Par"
	var pts := 220
	if strokes == 1:
		label = "★★ HOLE IN ONE!"
		pts = 500
	elif diff >= 2:
		label = "★ Eagle!"
		pts = 400
	elif diff == 1:
		label = "✓ Birdie!"
		pts = 300
	elif diff == -1:
		label = "Bogey"
		pts = 140
	elif diff <= -2:
		label = "Double bogey+"
		pts = 80
	add_score(pts, cup + Vector2(0, -64), accent())
	_msg("%s  Hole %d in %d (par %d)" % [label, hole, strokes, par])
	burst(cup + Vector2(0, -30), accent(), 30, 320.0)
	burst(cup + Vector2(0, -30), accent2(), 18, 240.0)
	sfx("success", 1.05)
	buzz(40)
	_round_save()

func _next_hole() -> void:
	if hole >= HOLES:
		_round_finish()
		var allowance := clampi(6 - level, 2, 5)
		if total_strokes <= total_par + allowance:
			game_over(true, "Tour complete: %d strokes, par %d. The skyline is yours!" % [total_strokes, total_par])
		else:
			game_over(false, "Tour over: %d strokes vs par %d. Needed %d or fewer." % [total_strokes, total_par, total_par + allowance])
		return
	hole += 1
	_setup_hole()
	_rest_ball = ball
	_round_save()

func hud_text() -> String:
	return "Hole %d/%d  •  Par %d  •  Strokes %d  •  Tour %d" % [hole, HOLES, par, strokes, total_strokes + strokes]

# ---------------------------------------------------------------- drawing
func _ellipse(c: Control, center: Vector2, rx: float, ry: float, colr: Color) -> void:
	var pts := PackedVector2Array()
	for i in 28:
		var a := float(i) / 28.0 * TAU
		pts.append(center + Vector2(cos(a) * rx, sin(a) * ry))
	c.draw_polygon(pts, PackedColorArray([colr]))

func draw_game(c: Control) -> void:
	var w := W()
	var h := H()
	var street := _street_y()
	# moon + glow
	c.draw_circle(Vector2(w - 170, 158), 74, Color(1.0, 0.92, 0.72, 0.18))
	c.draw_circle(Vector2(w - 170, 158), 44, Color(0.98, 0.94, 0.82))
	c.draw_circle(Vector2(w - 186, 146), 9, Color(0.90, 0.85, 0.72))
	c.draw_circle(Vector2(w - 152, 172), 7, Color(0.90, 0.85, 0.72))
	# far skyline silhouette
	for i in 11:
		var bw := 92.0 + fmod(float(i) * 53.0, 70.0)
		var bx := float(i) * (w / 10.5) - 30.0
		var bh := 190.0 + fmod(float(i) * 97.0, 210.0)
		c.draw_rect(Rect2(bx, street - bh, bw, bh), Color(0.13, 0.13, 0.34, 0.75))
		for wy in range(0, int(bh) - 30, 34):
			for wx in range(10, int(bw) - 14, 26):
				if (i * 7 + wy + wx) % 4 == 0:
					c.draw_rect(Rect2(bx + wx, street - bh + 16 + wy, 9, 12),
						Color(1.0, 0.82, 0.45, 0.75))
	# street
	c.draw_rect(Rect2(0, street, w, h - street), Color(0.16, 0.15, 0.26))
	c.draw_rect(Rect2(0, street, w, 7), Color(0.42, 0.40, 0.55))
	for i in 16:
		c.draw_rect(Rect2(24.0 + float(i) * 82.0, street + 26, 42, 6), Color(1.0, 0.85, 0.40, 0.8))
	# buildings + roofs
	for i in roofs.size():
		var roof: Dictionary = roofs[i]
		var rx := float(roof["x"])
		var rw := float(roof["w"])
		var top := float(roof["top"])
		var tint: Color = roof["tint"]
		c.draw_rect(Rect2(rx, top, rw, street - top), tint)
		c.draw_rect(Rect2(rx, top, 10, street - top), tint.lightened(0.13))
		c.draw_rect(Rect2(rx + rw - 10, top, 10, street - top), tint.darkened(0.16))
		# lit windows
		var row := 0
		var wy := top + 34.0
		while wy < street - 26.0:
			var col_i := 0
			var wx := rx + 22.0
			while wx < rx + rw - 30.0:
				var lit := (i * 11 + row * 5 + col_i * 3) % 4 == 0
				c.draw_rect(Rect2(wx, wy, 20, 26),
					Color(1.0, 0.82, 0.45, 0.95) if lit else Color(0.16, 0.20, 0.40, 0.9))
				wx += 44.0
				col_i += 1
			wy += 48.0
			row += 1
		# roof slab + green putting surface
		rrect(c, Rect2(rx - 5, top - 9, rw + 10, 20), 7, Color(0.55, 0.50, 0.62), Color(0.30, 0.27, 0.42), 2)
		rrect(c, Rect2(rx + 3, top - 13, rw - 6, 12), 6, Color(0.24, 0.66, 0.38))
		rrect(c, Rect2(rx + 3, top - 13, rw - 6, 5), 3, Color(0.34, 0.78, 0.45))
		# roof props by index
		if i % 3 == 0:
			# water tower
			var tx := rx + rw * 0.22
			c.draw_line(Vector2(tx - 20, top - 12), Vector2(tx - 12, top - 52), Color(0.35, 0.26, 0.20), 6.0, true)
			c.draw_line(Vector2(tx + 20, top - 12), Vector2(tx + 12, top - 52), Color(0.35, 0.26, 0.20), 6.0, true)
			rrect(c, Rect2(tx - 30, top - 98, 60, 48), 9, Color(0.52, 0.36, 0.28), Color(0.36, 0.24, 0.18), 3)
			c.draw_polygon(PackedVector2Array([Vector2(tx - 36, top - 96), Vector2(tx + 36, top - 96),
				Vector2(tx, top - 122)]), PackedColorArray([Color(0.38, 0.26, 0.22)]))
		elif i % 3 == 1:
			# AC unit + antenna
			rrect(c, Rect2(rx + rw * 0.62, top - 46, 58, 36), 6, Color(0.62, 0.66, 0.74), Color(0.40, 0.43, 0.52), 3)
			c.draw_arc(Vector2(rx + rw * 0.62 + 29, top - 28), 13, 0, TAU, 24, Color(0.40, 0.43, 0.52), 4.0, true)
			var ax := rx + 34.0
			c.draw_line(Vector2(ax, top - 10), Vector2(ax, top - 96), Color(0.75, 0.78, 0.88), 4.0, true)
			c.draw_line(Vector2(ax - 20, top - 78), Vector2(ax + 20, top - 78), Color(0.75, 0.78, 0.88), 3.0, true)
			c.draw_line(Vector2(ax - 14, top - 60), Vector2(ax + 14, top - 60), Color(0.75, 0.78, 0.88), 3.0, true)
			if sin(time_alive * 3.0 + float(i)) > 0.2:
				c.draw_circle(Vector2(ax, top - 100), 5.5, Color(1.0, 0.35, 0.35))
		else:
			# pigeons on the parapet
			for k in 3:
				var px := rx + rw * (0.18 + 0.13 * float(k)) + sin(time_alive * 2.0 + float(k * 2 + i)) * 3.0
				var py := top - 24.0
				_ellipse(c, Vector2(px, py), 15, 10, Color(0.62, 0.66, 0.78))
				c.draw_circle(Vector2(px + 13, py - 8), 7.5, Color(0.52, 0.58, 0.74))
				c.draw_polygon(PackedVector2Array([Vector2(px + 19, py - 8), Vector2(px + 27, py - 5),
					Vector2(px + 19, py - 3)]), PackedColorArray([Color(1.0, 0.62, 0.30)]))
				c.draw_circle(Vector2(px + 15, py - 9), 2.0, Color(0.10, 0.10, 0.16))
	# vent zones + steam (drawn over roofs, under ball)
	for roof in roofs:
		var vx := float(roof["vent_x"])
		if vx < 0.0:
			continue
		var top := float(roof["top"])
		var dirv := float(roof["vent_dir"])
		var zone := Rect2(vx - 66, top - 205, 132, 205)
		c.draw_rect(zone, Color(0.65, 0.92, 1.0, 0.10))
		# dashed border
		var dash := 16.0
		var yy := zone.position.y
		while yy < zone.position.y + zone.size.y - 4.0:
			c.draw_line(Vector2(zone.position.x, yy), Vector2(zone.position.x, minf(yy + dash, zone.position.y + zone.size.y)),
				Color(0.75, 0.95, 1.0, 0.55), 3.0, true)
			c.draw_line(Vector2(zone.position.x + zone.size.x, yy),
				Vector2(zone.position.x + zone.size.x, minf(yy + dash, zone.position.y + zone.size.y)),
				Color(0.75, 0.95, 1.0, 0.55), 3.0, true)
			yy += dash * 2.0
		dtext(c, "≫≫" if dirv > 0.0 else "≪≪", Vector2(vx, top - 222), 34, Color(0.80, 0.96, 1.0))
		# steam puffs bending with the blast
		for k in 15:
			var ph := fmod(time_alive * 0.85 + float(k) / 15.0, 1.0)
			var px := vx + dirv * ph * ph * 88.0 + sin(ph * 9.0 + float(k)) * 9.0
			var py := top - 34.0 - ph * 168.0
			c.draw_circle(Vector2(px, py), 9.0 + ph * 27.0, Color(1, 1, 1, (1.0 - ph) * 0.34))
		# vent unit
		rrect(c, Rect2(vx - 30, top - 52, 60, 42), 7, Color(0.58, 0.62, 0.72), Color(0.38, 0.41, 0.52), 3)
		rrect(c, Rect2(vx - 18, top - 72, 36, 22), 6, Color(0.68, 0.72, 0.82), Color(0.38, 0.41, 0.52), 3)
		for k in 3:
			c.draw_line(Vector2(vx - 20, top - 40 + k * 11), Vector2(vx + 20, top - 40 + k * 11),
				Color(0.38, 0.41, 0.52), 4.0, true)
	# tee markers
	c.draw_circle(tee + Vector2(-26, 4), 8, accent())
	c.draw_circle(tee + Vector2(26, 4), 8, accent())
	# cup + flag
	_ellipse(c, cup + Vector2(0, -4), 24, 9, Color(0.06, 0.16, 0.10))
	c.draw_arc(cup + Vector2(0, -4), 24, 0.15, PI - 0.15, 24, Color(1, 1, 1, 0.75), 3.0, true)
	var wave := sin(time_alive * 5.0) * 5.0
	c.draw_line(cup + Vector2(0, -4), cup + Vector2(0, -112), Color(1, 1, 1), 5.0, true)
	c.draw_polygon(PackedVector2Array([cup + Vector2(0, -112), cup + Vector2(62, -97 + wave),
		cup + Vector2(0, -80)]), PackedColorArray([accent()]))
	dtext(c, str(hole), cup + Vector2(26, -96), 27, Color(0.25, 0.18, 0.08))
	# golfer at the last shot spot
	_draw_golfer(c)
	# aim guide: real simulated trajectory
	if aiming and _ball_stopped():
		var pull := aim_from - aim_to
		if pull.length() > 16.0:
			var st := _launch_state(pull)
			var dt := 1.0 / 50.0
			for i in 90:
				var result := _step_ball(st, dt)
				if i % 3 == 0:
					var q: Vector2 = st["p"]
					c.draw_circle(q, 6.0, Color(1, 1, 1, 0.85 - float(i) * 0.007))
				if result != "":
					if result == "sink":
						c.draw_arc(cup + Vector2(0, -16), 34.0 + sin(time_alive * 7.0) * 4.0, 0, TAU, 36, accent(), 5.0, true)
					elif result == "fall":
						dtext(c, "✕", st["p"] + Vector2(0, -36), 40, Color(1.0, 0.45, 0.42))
					break
			var power := clampf(pull.length() * 4.8, 170.0, 1380.0)
			rrect(c, Rect2(ball.x - 95, ball.y - 92, 190, 20), 10, Color(0, 0, 0, 0.45))
			rrect(c, Rect2(ball.x - 91, ball.y - 88, 182.0 * power / 1380.0, 12), 6,
				Color(0.45, 0.95, 0.55) if power < 850.0 else Color(1.0, 0.58, 0.40))
	# trail + ball
	for i in trail.size():
		var tp: Vector2 = trail[i]
		c.draw_circle(tp, BALL_R * 0.55, Color(1, 1, 1, 0.05 + 0.012 * float(i)))
	if not sunk:
		# shadow on the roof below
		for roof in roofs:
			if ball.x >= float(roof["x"]) and ball.x <= float(roof["x"]) + float(roof["w"]) \
					and ball.y <= float(roof["top"]):
				var sh := clampf(1.0 - (float(roof["top"]) - ball.y) / 330.0, 0.25, 1.0)
				_ellipse(c, Vector2(ball.x, float(roof["top"]) - 3), BALL_R * sh, 5.0 * sh,
					Color(0, 0, 0, 0.30 * sh))
				break
		c.draw_circle(ball + Vector2(3, 4), BALL_R, Color(0, 0, 0, 0.25))
		c.draw_circle(ball, BALL_R, Color.WHITE)
		c.draw_circle(ball + Vector2(-5, -5), 4.6, Color(0.86, 0.89, 0.94))
		c.draw_circle(ball + Vector2(5, 4), 3.2, Color(0.86, 0.89, 0.94))
		c.draw_arc(ball, BALL_R, 0, TAU, 28, Color(0.55, 0.58, 0.68, 0.6), 2.0, true)
	if msg_t > 0.0 and msg != "":
		rrect(c, Rect2(w / 2.0 - 400, 104, 800, 56), 28, Color(0, 0, 0, 0.50))
		dtext(c, msg, Vector2(w / 2.0, 132), 31, Color(1, 0.96, 0.84))

func _draw_golfer(c: Control) -> void:
	var feet := golfer_pos
	var hip := feet + Vector2(0, -62)
	var shoulder := feet + Vector2(2, -118)
	var face := 1.0
	if cup.x < feet.x:
		face = -1.0
	c.draw_line(hip, feet + Vector2(-17, 0), Color(0.20, 0.22, 0.42), 15.0, true)
	c.draw_line(hip, feet + Vector2(19, 0), Color(0.20, 0.22, 0.42), 15.0, true)
	c.draw_line(hip + Vector2(0, 4), shoulder, accent2().darkened(0.12), 27.0, true)
	c.draw_circle(shoulder + Vector2(3 * face, -26), 22, Color(0.98, 0.80, 0.64))
	# cap
	c.draw_arc(shoulder + Vector2(3 * face, -30), 23, PI, TAU, 18, accent(), 11.0, true)
	c.draw_line(shoulder + Vector2(3 * face, -34), shoulder + Vector2(30 * face, -30), accent(), 7.0, true)
	c.draw_circle(shoulder + Vector2(11 * face, -24), 3.2, Color(0.16, 0.12, 0.10))
	# arms + putter toward the ball when it is near, else watching pose
	var hand := shoulder + Vector2(20 * face, 34)
	if ball.distance_to(feet + Vector2(44 * face, -BALL_R)) < 90.0 and not sunk:
		hand = ball + Vector2(-16 * face, -42)
		c.draw_line(shoulder + Vector2(2, 8), hand, Color(0.98, 0.80, 0.64), 13.0, true)
		c.draw_line(hand, ball + Vector2(-8 * face, 8), Color(0.80, 0.83, 0.90), 5.0, true)
		rrect(c, Rect2(ball.x - 16 * face - 4, ball.y + 4, 22, 9), 4, Color(0.55, 0.58, 0.68))
	else:
		c.draw_line(shoulder + Vector2(2, 8), hand, Color(0.98, 0.80, 0.64), 13.0, true)
		c.draw_line(hand, hand + Vector2(8 * face, 52), Color(0.80, 0.83, 0.90), 5.0, true)

# ---------------------------------------------------------------- self-test
func _sim_value(pull: Vector2) -> float:
	var st := _launch_state(pull)
	var roof_max := ball_roof
	var min_cup := 1e9
	var dt := 1.0 / 45.0
	for i in 240:
		var result := _step_ball(st, dt)
		var p: Vector2 = st["p"]
		min_cup = minf(min_cup, p.distance_to(cup + Vector2(0, -BALL_R)))
		if bool(st["grounded"]):
			roof_max = maxi(roof_max, int(st["roof"]))
		if result == "sink":
			return 10000.0 - pull.length() * 0.6
		if result == "fall":
			return -900.0 + float(roof_max) * 160.0 - min_cup * 0.3
		if result == "stop":
			var dist := p.distance_to(cup + Vector2(0, -BALL_R))
			return float(roof_max) * 460.0 - dist * 1.35 - min_cup * 0.25
	return float(roof_max) * 460.0 - min_cup

func selftest_step(_i: int) -> void:
	if aiming or not _ball_stopped():
		return
	var dir_sign := 1.0 if cup.x >= ball.x else -1.0
	var best_pull := Vector2(dir_sign * 170.0, -40.0)
	var best_val := -1e12
	for px in range(36, 317, 16):
		for py in range(-176, 49, 16):
			var pull := Vector2(dir_sign * float(px), float(py))
			var val := _sim_value(pull)
			if val > best_val:
				best_val = val
				best_pull = pull
	for dx in range(-14, 15, 7):
		for dy in range(-14, 15, 7):
			var pull := best_pull + Vector2(dir_sign * float(dx), float(dy))
			if absf(pull.x) < 24.0:
				continue
			var val := _sim_value(pull)
			if val > best_val:
				best_val = val
				best_pull = pull
	press(ball)
	drag(ball - best_pull, Vector2.ZERO)
	release(ball - best_pull)

# Menu motif (extracted verbatim from core draw_menu_art, "rooftopputt" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	rrect(c, Rect2(center + Vector2(-116, 18), Vector2(88, 84)), 4, Color(0.20, 0.19, 0.38), Color.WHITE, 2)
	rrect(c, Rect2(center + Vector2(28, -4), Vector2(90, 106)), 4, Color(0.26, 0.23, 0.45), Color.WHITE, 2)
	rrect(c, Rect2(center + Vector2(-116, 18), Vector2(88, 15)), 4, Color(0.30, 0.77, 0.41))
	rrect(c, Rect2(center + Vector2(28, -4), Vector2(90, 15)), 4, Color(0.30, 0.77, 0.41))
	for i in 6:
		rrect(c, Rect2(center + Vector2(-102 + (i % 2) * 40, 48 + (i / 2) * 22), Vector2(22, 15)), 3, Color(1, 0.86, 0.51))
		rrect(c, Rect2(center + Vector2(44 + (i % 2) * 40, 30 + (i / 2) * 24), Vector2(22, 15)), 3, Color(1, 0.86, 0.51))
	c.draw_line(center + Vector2(88, -4), center + Vector2(88, -88), Color.WHITE, 6.0, true)
	var wave := sin(time_alive * 5.0) * 4.0
	c.draw_polygon(PackedVector2Array([center + Vector2(88, -88), center + Vector2(140, -74 + wave),
		center + Vector2(88, -58)]), PackedColorArray([accent()]))
	c.draw_circle(center + Vector2(-70, 2), 16, Color.WHITE)
	for k in 7:
		var t := float(k) / 6.0
		var p := center + Vector2(-44 + t * 78.0, -22.0 - sin(t * PI) * 38.0)
		c.draw_circle(p, 4.5, Color(1, 1, 1, 0.85))
	for k in 3:
		c.draw_circle(center + Vector2(52, -30 - k * 24), 11.0 + k * 4.0, Color(0.90, 0.95, 1, 0.55))
	c.draw_circle(center + Vector2(-88, -84), 26, Color(1, 0.88, 0.51))
