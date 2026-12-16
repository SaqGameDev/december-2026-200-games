# Ice Lake Putt — mini golf on a frozen lake. The ice is nearly
# frictionless, so a normal putt slides far past the cup and lips out;
# snow patches and curved snow banks are the brakes and backstops you
# plan around. Cracks in the ice deflect a rolling ball, and open
# ice-fishing holes swallow it for a penalty stroke. 9 holes.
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
	var start := _round_int(cf, "start", 1, 9)
	var hole_v := _round_int(cf, "hole", 1, 9)
	var stk := _round_int(cf, "strokes", 0, 14)
	var tot := _round_int(cf, "total", 0, 126)
	var scr := _round_int(cf, "score", 0, 60000)
	var snk := _round_int(cf, "sunk", 0, 1)
	var bx := _round_float(cf, "ball_x", -60.0, W() + 60.0)
	var by := _round_float(cf, "ball_y", 0.0, H() + 60.0)
	if start == -9999 or hole_v == -9999 or stk == -9999 or tot == -9999 or scr == -9999 or snk == -9999 or bx == -99999.0 or by == -99999.0 or start > hole_v:
		return {}
	return {"start": start, "hole": hole_v, "strokes": stk, "total": tot, "score": scr, "sunk": snk, "ball": Vector2(bx, by)}

func _round_save() -> void:
	if not _round_active:
		return
	var at_rest := ball_v.length() <= 0.0 and not (holed_t > 0.0)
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
	cf.save("user://round.cfg")

func _round_apply(sv: Dictionary) -> void:
	_round_start = int(sv["start"])
	hole = int(sv["hole"])
	level = hole
	_setup_hole()
	strokes = int(sv["strokes"])
	total_strokes = int(sv["total"])
	score = int(sv["score"])
	_ckpt_score = score
	ball = sv["ball"]
	ball_v = Vector2.ZERO
	_rest_ball = ball
	last_shot_pos = ball
	if int(sv["sunk"]) == 1:
		# Quit during the sunk/picked-up transition: totals already
		# include this hole, so replay the transition into the next
		# hole (or the round-complete screen on the last hole).
		sunk = true
		sunk_t = 0.9
		ball = cup
		_rest_ball = ball
		msg = "Hole %d complete" % hole
	else:
		msg = "Resumed — hole %d" % hole
	msg_t = 1.6

var hole: int = 1
var ball := Vector2.ZERO
var ball_v := Vector2.ZERO
var cup := Vector2.ZERO
var tee := Vector2.ZERO
var snows: Array = []    # {p, rx, ry} braking snow patches
var banks: Array = []    # {a, b, r} snow-bank capsule walls (backstops)
var cracks: Array = []   # {a, b, pts} deflecting ice cracks
var fishholes: Array = []  # {p, r} ice-fishing holes (hazard)
var sparkles: Array = []   # Vector2 ice glints
var trail: Array = []
var strokes: int = 0
var total_strokes: int = 0
var par: int = 3
var aiming: bool = false
var aim_from := Vector2.ZERO
var aim_to := Vector2.ZERO
var sunk: bool = false
var sunk_t: float = 0.0
var holed_t: float = 0.0     # ball down a fishing hole, about to respawn
var last_shot_pos := Vector2.ZERO
var roll_state: Dictionary = {}  # live physics state while rolling
var acc: float = 0.0
var sfx_cd: float = 0.0
var msg: String = ""
var msg_t: float = 0.0

const BALL_R := 14.0
const SINK_SPEED := 235.0    # faster than this lips out over the cup
const SNOW_DECEL := 980.0    # snow brakes ~6x harder than the ice

func game_config() -> Dictionary:
	return {
		"title": "Ice Lake Putt",
		"subtitle": "Nine holes on a frozen lake. Brake with snow.",
		"howto": "Drag back from the ball to aim and set power, then release to putt. The dotted guide honestly simulates the first part of the slide — after that, the ice decides.\n\nFrozen-lake ice is nearly frictionless: a putt hit at normal golf power slides far past the cup and lips out. Feather it, or brake with snow: patches stop the ball, banks are backstops.\n\nCracks in the ice deflect a rolling ball sideways, and open ice-fishing holes swallow it for a penalty stroke. Sink each hole in as few strokes as you can — at 5 over par the ball is picked up. Levels start you at that hole; play through to hole 9.",
		"hint": "Ice slides — brake with snow banks",
		"motif": "icelakeputt",
		"has_levels": true,
		"bg_top": Color(0.17, 0.30, 0.49), "bg_bot": Color(0.75, 0.89, 0.95),
		"accent": Color(0.90, 0.22, 0.27), "accent2": Color(0.11, 0.47, 0.45),
		"panel": Color(0.13, 0.25, 0.42, 0.94),
	}

func _course() -> Rect2:
	return Rect2(56, 132, W() - 112, H() - 224)

func reset_game() -> void:
	var _sv := _round_take()
	hole = clampi(level, 1, 9)
	total_strokes = 0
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
	var g := _course()
	var r := RandomNumberGenerator.new()
	r.seed = 74000 + hole * 887
	tee = Vector2(g.position.x + 112, g.get_center().y + r.randf_range(-120, 120))
	cup = Vector2(g.position.x + g.size.x - 172, g.get_center().y + r.randf_range(-140, 140))
	par = 2 if hole % 3 == 1 else 3
	strokes = 0
	sunk = false
	holed_t = 0.0
	ball = tee
	ball_v = Vector2.ZERO
	last_shot_pos = tee
	roll_state.clear()
	trail.clear()
	snows.clear(); banks.clear(); cracks.clear(); fishholes.clear(); sparkles.clear()
	# snow patches: the brakes. One often sits just past the cup.
	var n_snow := mini(2 + hole / 3, 4)
	for i in n_snow:
		for attempt in 14:
			var p: Vector2
			if i == 0 and hole > 1:
				p = cup + Vector2(r.randf_range(120, 210), r.randf_range(-90, 90))
			else:
				p = Vector2(r.randf_range(g.position.x + 260, g.position.x + g.size.x - 240),
					r.randf_range(g.position.y + 85, g.position.y + g.size.y - 85))
			p.x = clampf(p.x, g.position.x + 90, g.position.x + g.size.x - 90)
			p.y = clampf(p.y, g.position.y + 70, g.position.y + g.size.y - 70)
			if p.distance_to(tee) < 200 or p.distance_to(cup) < 150:
				continue
			snows.append({"p": p, "rx": r.randf_range(88, 142), "ry": r.randf_range(54, 82)})
			break
	# curved snow bank behind the cup: a backstop to brake against
	var back_ang := (tee - cup).angle() + PI + r.randf_range(-0.35, 0.35)
	var back_dist := r.randf_range(108, 146)
	var arc_pts: Array = []
	for k in 5:
		var a := back_ang + (float(k) / 4.0 - 0.5) * 1.9
		var q := cup + Vector2(cos(a), sin(a)) * back_dist
		q.x = clampf(q.x, g.position.x + 34, g.position.x + g.size.x - 34)
		q.y = clampf(q.y, g.position.y + 34, g.position.y + g.size.y - 34)
		arc_pts.append(q)
	for k in 4:
		banks.append({"a": arc_pts[k], "b": arc_pts[k + 1], "r": 17.0})
	# extra free-standing banks on later holes
	for i in mini(hole / 3, 2):
		for attempt in 14:
			var p := Vector2(r.randf_range(g.position.x + 300, g.position.x + g.size.x - 320),
				r.randf_range(g.position.y + 100, g.position.y + g.size.y - 100))
			if p.distance_to(tee) < 230 or p.distance_to(cup) < 210:
				continue
			var ang := r.randf_range(0, PI)
			var half := Vector2(cos(ang), sin(ang)) * r.randf_range(70, 105)
			banks.append({"a": p - half, "b": p + half, "r": 17.0})
			break
	# cracks that deflect the ball
	for i in mini(1 + hole / 3, 3):
		for attempt in 14:
			var p := Vector2(r.randf_range(g.position.x + 280, g.position.x + g.size.x - 300),
				r.randf_range(g.position.y + 90, g.position.y + g.size.y - 90))
			if p.distance_to(tee) < 210 or p.distance_to(cup) < 180:
				continue
			var ang := r.randf_range(0, PI)
			var half := Vector2(cos(ang), sin(ang)) * r.randf_range(85, 140)
			var a := p - half
			var b := p + half
			var pts := PackedVector2Array()
			for k in 9:
				var t := float(k) / 8.0
				var jitter := Vector2.ZERO
				if k > 0 and k < 8:
					jitter = Vector2(-sin(ang), cos(ang)) * r.randf_range(-13, 13)
				pts.append(a.lerp(b, t) + jitter)
			cracks.append({"a": a, "b": b, "pts": pts})
			break
	# ice-fishing holes from hole 2 on; kept off the direct line
	if hole >= 2:
		for i in mini(1 + hole / 4, 3):
			for attempt in 16:
				var p := Vector2(r.randf_range(g.position.x + 280, g.position.x + g.size.x - 280),
					r.randf_range(g.position.y + 80, g.position.y + g.size.y - 80))
				if p.distance_to(tee) < 200 or p.distance_to(cup) < 190:
					continue
				if _dist_to_segment(p, tee, cup) < 78:
					continue
				var clash := false
				for fh in fishholes:
					if p.distance_to(fh["p"]) < 150:
						clash = true
				if clash:
					continue
				fishholes.append({"p": p, "r": 30.0})
				break
	_update_hud()
	for i in 26:
		sparkles.append(Vector2(r.randf_range(g.position.x + 24, g.position.x + g.size.x - 24),
			r.randf_range(g.position.y + 20, g.position.y + g.size.y - 20)))

func _dist_to_segment(p: Vector2, a: Vector2, b: Vector2) -> float:
	var ab := b - a
	var t := clampf((p - a).dot(ab) / maxf(ab.length_squared(), 0.001), 0.0, 1.0)
	return p.distance_to(a + ab * t)

func _in_ellipse(p: Vector2, e: Dictionary) -> bool:
	var c: Vector2 = e["p"]
	var dx := (p.x - c.x) / float(e["rx"])
	var dy := (p.y - c.y) / float(e["ry"])
	return dx * dx + dy * dy <= 1.0

func _in_snow(p: Vector2) -> bool:
	for sd in snows:
		if _in_ellipse(p, sd):
			return true
	return false

# ------------------------------------------------------------ physics
# One shared stepper for the live roll, the aim guide and the bot, so
# the guide is honest. st: {p, v, t, cds, sunk, holed, lip, quiet}
func _new_state(p: Vector2, v: Vector2, quiet: bool) -> Dictionary:
	var cds: Array = []
	for i in cracks.size():
		cds.append(0.0)
	return {"p": p, "v": v, "t": 0.0, "cds": cds, "sunk": false,
		"holed": false, "lip": false, "quiet": quiet}

func _ball_step(st: Dictionary, dt: float, events: Array) -> void:
	var p: Vector2 = st["p"]
	var v: Vector2 = st["v"]
	if v.length() <= 0.0 or bool(st["sunk"]) or bool(st["holed"]):
		return
	st["t"] = float(st["t"]) + dt
	var cds: Array = st["cds"]
	for i in cds.size():
		cds[i] = maxf(0.0, float(cds[i]) - dt)
	var quiet := bool(st["quiet"])
	var prev := p
	p += v * dt
	# friction: ice barely slows the ball; snow grabs it hard.
	# Frost drag grows on very long rolls so the ball always settles.
	var decel: float
	if _in_snow(p):
		decel = SNOW_DECEL
	else:
		decel = 70.0 + 0.30 * v.length() + maxf(0.0, float(st["t"]) - 3.5) * 140.0
	var sp := maxf(0.0, v.length() - decel * dt)
	if sp < 9.0:
		sp = 0.0
	v = v.normalized() * sp if sp > 0.0 else Vector2.ZERO
	# cracks deflect the rolling ball toward the crack's direction
	if sp > 70.0:
		for i in cracks.size():
			if float(cds[i]) > 0.0:
				continue
			var cr: Dictionary = cracks[i]
			var hit = Geometry2D.segment_intersects_segment(prev, p, cr["a"], cr["b"])
			if hit != null:
				var cdir: Vector2 = ((cr["b"] as Vector2) - (cr["a"] as Vector2)).normalized()
				if cdir.dot(v) < 0.0:
					cdir = -cdir
				var turn := v.angle_to(cdir) * 0.45
				v = v.rotated(turn) * 0.93
				cds[i] = 0.6
				if not quiet:
					events.append({"kind": "crack", "p": p})
	# snow banks: soft walls, most of the energy dies in the snow
	for bk in banks:
		var a: Vector2 = bk["a"]
		var b: Vector2 = bk["b"]
		var rr := float(bk["r"]) + BALL_R
		var ab := b - a
		var t := clampf((p - a).dot(ab) / maxf(ab.length_squared(), 0.001), 0.0, 1.0)
		var closest := a + ab * t
		var d := p.distance_to(closest)
		if d < rr and d > 0.001:
			var n := (p - closest) / d
			p = closest + n * rr
			var vn := v.dot(n)
			if vn < 0.0:
				var vt := v - n * vn
				v = vt * 0.72 - n * vn * 0.22
				if not quiet and -vn > 70.0:
					events.append({"kind": "bank", "p": p, "amt": -vn})
	# snowy shore rim
	var g := _course()
	if p.x < g.position.x + BALL_R:
		p.x = g.position.x + BALL_R
		if v.x < 0.0:
			v.x = -v.x * 0.38
			if not quiet:
				events.append({"kind": "rim", "p": p})
	if p.x > g.position.x + g.size.x - BALL_R:
		p.x = g.position.x + g.size.x - BALL_R
		if v.x > 0.0:
			v.x = -v.x * 0.38
			if not quiet:
				events.append({"kind": "rim", "p": p})
	if p.y < g.position.y + BALL_R:
		p.y = g.position.y + BALL_R
		if v.y < 0.0:
			v.y = -v.y * 0.38
			if not quiet:
				events.append({"kind": "rim", "p": p})
	if p.y > g.position.y + g.size.y - BALL_R:
		p.y = g.position.y + g.size.y - BALL_R
		if v.y > 0.0:
			v.y = -v.y * 0.38
			if not quiet:
				events.append({"kind": "rim", "p": p})
	# ice-fishing holes swallow a slow ball; a fast one skips over
	for fh in fishholes:
		var fp: Vector2 = fh["p"]
		if p.distance_to(fp) < float(fh["r"]) - 6.0:
			if v.length() < 520.0:
				st["holed"] = true
				v = Vector2.ZERO
				if not quiet:
					events.append({"kind": "fishhole", "p": fp})
			elif not quiet:
				events.append({"kind": "skip", "p": p})
	# the cup: too hot and it lips out and keeps sliding
	if p.distance_to(cup) < 23.0:
		if v.length() < SINK_SPEED:
			st["sunk"] = true
			p = cup
			v = Vector2.ZERO
		elif not bool(st["lip"]):
			st["lip"] = true
			if not quiet:
				events.append({"kind": "lip", "p": cup})
	elif p.distance_to(cup) > 70.0:
		st["lip"] = false
	st["p"] = p
	st["v"] = v

func press(pos: Vector2) -> void:
	if ball_v.length() > 4.0 or sunk or holed_t > 0.0:
		return
	aiming = true
	aim_from = pos
	aim_to = pos
func drag(pos: Vector2, _rel: Vector2) -> void:
	if aiming:
		aim_to = pos
func release(_pos: Vector2) -> void:
	if not aiming:
		return
	aiming = false
	var pull := aim_from - aim_to
	if pull.length() < 22.0:
		return
	var power := clampf(pull.length() * 3.4, 90.0, 640.0)
	last_shot_pos = ball
	ball_v = pull.normalized() * power
	roll_state = _new_state(ball, ball_v, false)
	acc = 0.0
	strokes += 1
	_update_hud()
	sfx("hit", 0.9)
	buzz(14)
	if _in_snow(ball):
		msg = "Digging out of the snow…"
		msg_t = 1.2
	_rest_ball = ball
	_round_save()

func tick_game(delta: float) -> void:
	msg_t = maxf(0.0, msg_t - delta)
	sfx_cd = maxf(0.0, sfx_cd - delta)
	if sunk:
		sunk_t -= delta
		if sunk_t <= 0.0:
			_next_hole()
		return
	if holed_t > 0.0:
		holed_t -= delta
		if holed_t <= 0.0:
			ball = last_shot_pos
			ball_v = Vector2.ZERO
			roll_state.clear()
			_rest_ball = ball
		_check_stroke_limit()
		return
	if roll_state.is_empty():
		return
	trail.push_front(ball)
	if trail.size() > 18:
		trail.pop_back()
	acc += delta
	var events: Array = []
	while acc >= 1.0 / 240.0:
		acc -= 1.0 / 240.0
		_ball_step(roll_state, 1.0 / 240.0, events)
		if bool(roll_state["sunk"]) or bool(roll_state["holed"]):
			break
	ball = roll_state["p"]
	ball_v = roll_state["v"]
	for ev in events:
		_on_event(ev)
	if bool(roll_state["sunk"]):
		_sink()
	elif bool(roll_state["holed"]):
		strokes += 1  # penalty stroke
		msg = "Down the fishing hole! +1"
		msg_t = 1.8
		sfx("pop", 0.6)
		buzz(30)
		holed_t = 1.0
		trail.clear()
		_rest_ball = last_shot_pos
		_round_save()
	elif ball_v.length() <= 0.0:
		roll_state.clear()
		trail.clear()
		if _in_snow(ball):
			msg = "Snow brakes! Stopped dead."
			msg_t = 1.5
		_rest_ball = ball
		_check_stroke_limit()

func _on_event(ev: Dictionary) -> void:
	var kind := str(ev["kind"])
	var p: Vector2 = ev["p"]
	if kind == "crack":
		burst(p, Color(0.85, 0.95, 1.0), 10, 180.0)
		if sfx_cd <= 0.0:
			sfx("bounce", 1.6)
			sfx_cd = 0.25
		msg = "Crack deflects the ball!"
		msg_t = 1.2
	elif kind == "bank":
		burst(p, Color.WHITE, 16, 220.0)
		if sfx_cd <= 0.0:
			sfx("pop", 0.55)
			sfx_cd = 0.25
		buzz(18)
		msg = "Snow bank brakes it!"
		msg_t = 1.2
	elif kind == "rim":
		burst(p, Color.WHITE, 8, 160.0)
		if sfx_cd <= 0.0:
			sfx("pop", 0.7)
			sfx_cd = 0.25
	elif kind == "fishhole":
		burst(p, Color(0.55, 0.80, 0.95), 22, 260.0)
	elif kind == "skip":
		msg = "Skipped over the fishing hole!"
		msg_t = 1.2
	elif kind == "lip":
		msg = "Too hot — lipped out!"
		msg_t = 1.4
		sfx("fail", 1.2)

func _check_stroke_limit() -> void:
	if strokes >= par + 5 and not sunk:
		msg = "Picked up after %d strokes" % strokes
		msg_t = 1.6
		total_strokes += strokes
		add_score(40, cup + Vector2(0, -58), Color.WHITE)
		sunk = true
		sunk_t = 1.5
		ball_v = Vector2.ZERO
		roll_state.clear()
	_round_save()

func _sink() -> void:
	sunk = true
	sunk_t = 1.7
	ball = cup
	ball_v = Vector2.ZERO
	roll_state.clear()
	trail.clear()
	total_strokes += strokes
	var diff := par - strokes
	var label := "Par"
	var pts := 300
	if strokes == 1:
		label = "HOLE IN ONE!"; pts = 1000
	elif diff >= 2:
		label = "Eagle!"; pts = 800
	elif diff == 1:
		label = "Birdie!"; pts = 600
	elif diff == -1:
		label = "Bogey"; pts = 180
	elif diff <= -2:
		label = "Double bogey+"; pts = 90
	add_score(pts, cup + Vector2(0, -62), Color(1, 0.88, 0.45))
	msg = "%s  Hole %d in %d (par %d)" % [label, hole, strokes, par]
	msg_t = 1.85
	burst(cup, Color(1, 0.85, 0.45), 30, 320.0)
	burst(cup, Color(0.85, 0.95, 1.0), 18, 240.0)
	sfx("success", 1.05)
	buzz(40)
	_round_save()

func _next_hole() -> void:
	if hole >= 9:
		_round_finish()
		game_over(true, "Round complete: %d strokes over %d ice holes." % [total_strokes, 10 - _round_start])
		return
	hole += 1
	level = hole
	_setup_hole()
	_rest_ball = ball
	_round_save()

func hud_text() -> String:
	return "Hole %d  Par %d  Strokes %d" % [hole, par, strokes]

# ---------------------------------------------------------------- drawing
func _ellipse_pts(p: Vector2, rx: float, ry: float, n: int = 36) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for k in n + 1:
		var a := float(k) / float(n) * TAU
		pts.append(p + Vector2(cos(a) * rx, sin(a) * ry))
	return pts

func draw_game(c: Control) -> void:
	var w := W(); var h := H()
	var g := _course()
	# winter sky: pale sun, pine ridge, falling snow specks
	c.draw_circle(Vector2(w * 0.30, 104), 40, Color(1.0, 0.92, 0.72, 0.9))
	c.draw_circle(Vector2(w * 0.30, 104), 62, Color(1.0, 0.92, 0.72, 0.28))
	for i in 14:
		var px := 30.0 + float(i) * (w - 60.0) / 13.0
		var ph := 44.0 + fmod(float(i) * 37.0, 30.0)
		c.draw_polygon(PackedVector2Array([Vector2(px - 20, 140), Vector2(px + 20, 140),
			Vector2(px, 140 - ph)]), PackedColorArray([Color(0.16, 0.38, 0.36, 0.85)]))
		c.draw_polygon(PackedVector2Array([Vector2(px - 9, 140 - ph * 0.62),
			Vector2(px + 9, 140 - ph * 0.62), Vector2(px, 140 - ph)]),
			PackedColorArray([Color(1, 1, 1, 0.85)]))
	for i in 40:
		var sx := fmod(float(i) * 211.0 + time_alive * 18.0, w)
		var sy := fmod(float(i) * 97.0 + time_alive * 34.0, h)
		c.draw_circle(Vector2(sx, sy), 2.6, Color(1, 1, 1, 0.55))
	# the frozen lake: snowy shore rim, pale ice, glints and streaks
	rrect(c, g.grow(18), 42, Color(0.94, 0.97, 1.0), Color(0.72, 0.84, 0.94), 5)
	rrect(c, g, 30, Color(0.78, 0.90, 0.97))
	rrect(c, Rect2(g.position + Vector2(14, 12), Vector2(g.size.x - 28, g.size.y * 0.30)),
		26, Color(0.88, 0.95, 0.99, 0.38))
	for row in 5:
		var pts := PackedVector2Array()
		for k in 25:
			var t := float(k) / 24.0
			pts.append(Vector2(g.position.x + 30 + t * (g.size.x - 60),
				g.position.y + 52 + float(row) * 92.0 + sin(t * PI * 4.0 + float(row) * 2.1) * 8.0))
		c.draw_polyline(pts, Color(1, 1, 1, 0.5), 4.0, true)
	for s in sparkles:
		var sp: Vector2 = s
		var tw := 0.5 + 0.5 * sin(time_alive * 2.6 + sp.x * 0.05 + sp.y * 0.03)
		c.draw_line(sp + Vector2(-7, 0), sp + Vector2(7, 0), Color(1, 1, 1, 0.35 + tw * 0.5), 2.5, true)
		c.draw_line(sp + Vector2(0, -7), sp + Vector2(0, 7), Color(1, 1, 1, 0.35 + tw * 0.5), 2.5, true)
	# cracks: jagged white lines with a dark core
	for cr in cracks:
		var pts: PackedVector2Array = cr["pts"]
		c.draw_polyline(pts, Color(0.45, 0.66, 0.82, 0.9), 6.0, true)
		c.draw_polyline(pts, Color(1, 1, 1, 0.95), 2.6, true)
	# snow patches: fluffy braking zones
	for sd in snows:
		var p: Vector2 = sd["p"]
		var rx := float(sd["rx"]); var ry := float(sd["ry"])
		c.draw_polygon(_ellipse_pts(p + Vector2(0, 7), rx, ry),
			PackedColorArray([Color(0.72, 0.84, 0.94, 0.8)]))
		c.draw_polygon(_ellipse_pts(p, rx, ry), PackedColorArray([Color(0.98, 0.99, 1.0)]))
		c.draw_polygon(_ellipse_pts(p + Vector2(-rx * 0.18, -ry * 0.22), rx * 0.62, ry * 0.58),
			PackedColorArray([Color(1, 1, 1)]))
		var sr := RandomNumberGenerator.new()
		sr.seed = int(p.x * 7.0 + p.y * 13.0)
		for k in 14:
			var a := sr.randf() * TAU
			var d := sr.randf_range(0.15, 0.88)
			c.draw_circle(p + Vector2(cos(a) * rx * d, sin(a) * ry * d), 3.2,
				Color(0.82, 0.90, 0.97))
		dtext(c, "SNOW", p, 24, Color(0.20, 0.40, 0.60))
	# snow banks: thick soft walls with a shaded base
	for bk in banks:
		var a: Vector2 = bk["a"]
		var b: Vector2 = bk["b"]
		c.draw_line(a + Vector2(0, 9), b + Vector2(0, 9), Color(0.72, 0.84, 0.94), 36.0, true)
		c.draw_circle(a + Vector2(0, 9), 18, Color(0.72, 0.84, 0.94))
		c.draw_circle(b + Vector2(0, 9), 18, Color(0.72, 0.84, 0.94))
		c.draw_line(a, b, Color(0.99, 1.0, 1.0), 34.0, true)
		c.draw_circle(a, 17, Color(0.99, 1.0, 1.0))
		c.draw_circle(b, 17, Color(0.99, 1.0, 1.0))
		c.draw_line(a + Vector2(0, -8), b + Vector2(0, -8), Color(1, 1, 1), 10.0, true)
	# ice-fishing holes with bucket and rod
	for fh in fishholes:
		var p: Vector2 = fh["p"]
		var rr := float(fh["r"])
		c.draw_circle(p, rr + 7, Color(0.88, 0.94, 0.99))
		c.draw_circle(p, rr, Color(0.08, 0.22, 0.38))
		c.draw_arc(p, rr - 6, 0.4, 2.4, 20, Color(0.55, 0.80, 0.95, 0.8), 4.0, true)
		for k in 5:
			var a := float(k) * TAU / 5.0 + 0.5
			c.draw_circle(p + Vector2(cos(a), sin(a)) * (rr + 10), 6.0, Color(0.94, 0.98, 1.0))
		var bucket := p + Vector2(rr + 22, 6)
		rrect(c, Rect2(bucket + Vector2(-13, -16), Vector2(26, 30)), 5,
			accent2(), accent2().darkened(0.3), 2)
		c.draw_line(p + Vector2(rr + 8, -4), p + Vector2(rr + 44, -42),
			Color(0.45, 0.30, 0.16), 4.0, true)
		c.draw_line(p + Vector2(rr + 44, -42), p + Vector2(6, -6),
			Color(1, 1, 1, 0.75), 1.8, true)
	# tee markers + cup and flag
	c.draw_circle(tee + Vector2(0, -36), 9, accent2())
	c.draw_circle(tee + Vector2(0, 36), 9, accent2())
	c.draw_circle(cup, 23, Color(0.10, 0.24, 0.40))
	c.draw_arc(cup, 23, 0, TAU, 30, Color(1, 1, 1, 0.9), 3.0, true)
	var wave := sin(time_alive * 5.0) * 5.0
	c.draw_line(cup, cup + Vector2(0, -106), Color(1, 1, 1), 5.0, true)
	c.draw_polygon(PackedVector2Array([cup + Vector2(0, -106), cup + Vector2(60, -91 + wave),
		cup + Vector2(0, -74)]), PackedColorArray([accent()]))
	dtext(c, str(hole), cup + Vector2(25, -91), 27, Color.WHITE)
	# aim guide: honest simulation of the first 2.4 s of the slide,
	# dots spaced by time so their spread shows the speed
	if aiming and ball_v.length() <= 4.0 and not sunk and holed_t <= 0.0:
		var pull := aim_from - aim_to
		if pull.length() > 16.0:
			var power := clampf(pull.length() * 3.4, 90.0, 640.0)
			var st := _new_state(ball, pull.normalized() * power, true)
			var events: Array = []
			var dot_i := 0
			for step in 288:
				_ball_step(st, 1.0 / 120.0, events)
				if step % 19 == 18:
					dot_i += 1
					var q: Vector2 = st["p"]
					c.draw_circle(q, maxf(2.6, 7.0 - float(dot_i) * 0.3),
						Color(0.16, 0.34, 0.52, 0.88 - float(dot_i) * 0.04))
				if bool(st["sunk"]) or bool(st["holed"]) or (st["v"] as Vector2).length() <= 0.0:
					break
			var bar_y := minf(ball.y + 44.0, h - 76.0)
			rrect(c, Rect2(ball.x - 95, bar_y, 190, 20), 10, Color(0, 0, 0, 0.42))
			rrect(c, Rect2(ball.x - 91, bar_y + 4, 182.0 * power / 640.0, 12), 6,
				Color(0.35, 0.85, 0.75) if power < 430 else Color(0.95, 0.45, 0.35))
	# ball trail + ball (red stripe so it reads on white ice)
	for i in trail.size():
		var tp: Vector2 = trail[i]
		c.draw_circle(tp, BALL_R * (1.0 - float(i) / 24.0), Color(1, 1, 1, 0.20))
	if holed_t <= 0.0 and not sunk:
		c.draw_circle(ball + Vector2(3, 6), BALL_R, Color(0.45, 0.62, 0.78, 0.4))
		c.draw_circle(ball, BALL_R, Color.WHITE)
		c.draw_arc(ball, BALL_R, 0, TAU, 24, Color(0.62, 0.74, 0.86), 2.0, true)
		c.draw_arc(ball, BALL_R - 3.5, -0.5, 2.2, 16, accent(), 4.5, true)
		c.draw_circle(ball + Vector2(-5, -5), 4.4, Color(0.90, 0.94, 0.98))
		if ball_v.length() <= 4.0 and _in_snow(ball):
			rrect(c, Rect2(ball.x - 114, ball.y - 76, 228, 40), 20, Color(0, 0, 0, 0.58))
			dtext(c, "IN THE SNOW!", ball + Vector2(0, -56), 26, Color(1, 0.92, 0.75))
	if msg_t > 0.0 and msg != "":
		rrect(c, Rect2(w / 2 - 330, 80, 660, 54), 27, Color(0, 0, 0, 0.5))
		dtext(c, msg, Vector2(w / 2, 107), 33, Color(1, 0.97, 0.88))

# ---------------------------------------------------------------- bot
func _simulate(dirv: Vector2, power: float) -> float:
	# replica of the slide physics; lower is better. Plans around snow
	# brakes/backstops and avoids fishing holes like a player would.
	var st := _new_state(ball, dirv * power, true)
	var events: Array = []
	var best := ball.distance_to(cup)
	for step in 540:
		_ball_step(st, 1.0 / 90.0, events)
		var p: Vector2 = st["p"]
		best = minf(best, p.distance_to(cup))
		if bool(st["sunk"]):
			return -1000.0 + power * 0.05  # sunk; prefer the gentler putt
		if bool(st["holed"]):
			return 700.0 + best
		if (st["v"] as Vector2).length() <= 0.0:
			break
	var end_p: Vector2 = st["p"]
	return best * 0.35 + end_p.distance_to(cup)

func selftest_step(_i: int) -> void:
	if ball_v.length() > 4.0 or sunk or holed_t > 0.0 or aiming:
		return
	var to_cup := cup - ball
	var base_ang := to_cup.angle()
	var best_dir := to_cup.normalized()
	var best_power := 360.0
	var best_cost := 1e12
	for ang_i in range(-8, 9):
		var dirv := Vector2.from_angle(base_ang + float(ang_i) * 0.04)
		for pow_i in range(0, 15):
			var power := 150.0 + float(pow_i) * 36.0
			var cost := _simulate(dirv, power)
			if cost < best_cost:
				best_cost = cost
				best_dir = dirv
				best_power = power
	var pull := best_dir * (best_power / 3.4)
	press(ball)
	drag(ball - pull, Vector2.ZERO)
	release(ball - pull)

# Menu motif (extracted verbatim from core draw_menu_art, "icelakeputt" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	# pine ridge, frozen lake, snow patch, crack, fishing hole,
	# cup with snow-bank backstop, sliding ball with dotted trail
	for ilp_i in 7:
		var ilp_px: float = -108.0 + float(ilp_i) * 36.0
		var ilp_ph: float = 40.0 + fmod(float(ilp_i) * 29.0, 22.0)
		c.draw_polygon(PackedVector2Array([
			center + Vector2(ilp_px - 17, -52),
			center + Vector2(ilp_px + 17, -52),
			center + Vector2(ilp_px, -52 - ilp_ph)]),
			PackedColorArray([Color(0.16, 0.38, 0.36)]))
		c.draw_polygon(PackedVector2Array([
			center + Vector2(ilp_px - 8, -52 - ilp_ph * 0.62),
			center + Vector2(ilp_px + 8, -52 - ilp_ph * 0.62),
			center + Vector2(ilp_px, -52 - ilp_ph)]),
			PackedColorArray([Color(1, 1, 1, 0.9)]))
	rrect(c, Rect2(center + Vector2(-128, -56), Vector2(256, 164)),
		30, Color(0.94, 0.97, 1.0), Color(0.72, 0.84, 0.94), 4)
	rrect(c, Rect2(center + Vector2(-116, -46), Vector2(232, 144)),
		24, Color(0.78, 0.90, 0.97))
	# crack across the ice
	c.draw_polyline(PackedVector2Array([center + Vector2(-112, 62),
		center + Vector2(-72, 48), center + Vector2(-44, 66),
		center + Vector2(-8, 52), center + Vector2(26, 70)]),
		Color(0.45, 0.66, 0.82, 0.9), 5.0, true)
	c.draw_polyline(PackedVector2Array([center + Vector2(-112, 62),
		center + Vector2(-72, 48), center + Vector2(-44, 66),
		center + Vector2(-8, 52), center + Vector2(26, 70)]),
		Color(1, 1, 1, 0.95), 2.2, true)
	# snow patch brake, bottom left
	var ilp_snow := PackedVector2Array()
	for ilp_k in 25:
		var ilp_a: float = float(ilp_k) / 24.0 * TAU
		ilp_snow.append(center + Vector2(-78.0 + cos(ilp_a) * 42.0,
			84.0 + sin(ilp_a) * 17.0))
	c.draw_polygon(ilp_snow, PackedColorArray([Color(0.99, 1.0, 1.0)]))
	dtext(c, "SNOW", center + Vector2(-78, 84), 20,
		Color(0.20, 0.40, 0.60))
	# ice-fishing hole with bucket
	c.draw_circle(center + Vector2(-34, -14), 24, Color(0.88, 0.94, 0.99))
	c.draw_circle(center + Vector2(-34, -14), 19, Color(0.08, 0.22, 0.38))
	c.draw_arc(center + Vector2(-34, -14), 13, 0.4, 2.4, 16,
		Color(0.55, 0.80, 0.95, 0.85), 3.5, true)
	rrect(c, Rect2(center + Vector2(-2, -22), Vector2(20, 24)), 4,
		accent2(), accent2().darkened(0.3), 2)
	c.draw_line(center + Vector2(-4, -18), center + Vector2(22, -48),
		Color(0.45, 0.30, 0.16), 3.5, true)
	c.draw_line(center + Vector2(22, -48), center + Vector2(-28, -18),
		Color(1, 1, 1, 0.8), 1.6, true)
	# snow-bank backstop curving behind the cup
	var ilp_cup: Vector2 = center + Vector2(58, 30)
	c.draw_arc(ilp_cup + Vector2(0, 7), 56, -1.25, 1.25, 28,
		Color(0.72, 0.84, 0.94), 22.0, true)
	c.draw_arc(ilp_cup, 56, -1.25, 1.25, 28,
		Color(0.99, 1.0, 1.0), 20.0, true)
	c.draw_arc(ilp_cup + Vector2(0, -6), 56, -1.1, 1.1, 24,
		Color(1, 1, 1), 7.0, true)
	# cup, flag and hole number
	c.draw_circle(ilp_cup, 17, Color(0.10, 0.24, 0.40))
	c.draw_arc(ilp_cup, 17, 0, TAU, 24, Color(1, 1, 1, 0.9), 2.5, true)
	var ilp_wave: float = sin(time_alive * 5.0) * 4.0
	c.draw_line(ilp_cup, ilp_cup + Vector2(0, -82), Color(1, 1, 1), 4.5, true)
	c.draw_polygon(PackedVector2Array([ilp_cup + Vector2(0, -82),
		ilp_cup + Vector2(48, -69 + ilp_wave),
		ilp_cup + Vector2(0, -56)]), PackedColorArray([accent()]))
	dtext(c, "9", ilp_cup + Vector2(20, -69), 24, Color.WHITE)
	# dotted slide trail, dots spreading as the ball speeds up
	for ilp_d in 8:
		var ilp_t: float = float(ilp_d) / 7.0
		var ilp_q: Vector2 = center + Vector2(-96.0 + ilp_t * ilp_t * 138.0,
			26.0 + sin(ilp_t * 2.6) * 7.0 + ilp_t * 4.0)
		c.draw_circle(ilp_q, 5.4 - ilp_t * 2.2,
			Color(0.16, 0.34, 0.52, 0.85 - ilp_t * 0.35))
	# the ball, red stripe so it reads on white ice
	var ilp_ball: Vector2 = center + Vector2(-100, 26)
	c.draw_circle(ilp_ball + Vector2(3, 5), 15, Color(0.45, 0.62, 0.78, 0.4))
	c.draw_circle(ilp_ball, 15, Color.WHITE)
	c.draw_arc(ilp_ball, 15, 0, TAU, 24, Color(0.62, 0.74, 0.86), 2.0, true)
	c.draw_arc(ilp_ball, 11.5, -0.5, 2.2, 16, accent(), 4.5, true)
	c.draw_circle(ilp_ball + Vector2(-5, -5), 4.4, Color(0.90, 0.94, 0.98))
	c.draw_polygon(star_points(center + Vector2(96, -88), 14, 6.5),
		PackedColorArray([accent2()]))
