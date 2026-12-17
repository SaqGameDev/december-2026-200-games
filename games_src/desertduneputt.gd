# Desert Dune Putt — mini golf across dune fields. Slope zones (contour
# arrows point downhill) continuously curve a rolling ball, deep sand traps
# brake it hard enough to stop dead, and cacti are springy bumpers that
# bounce the ball away with extra energy.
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
	var start := _round_int(cf, "start", 1, 18)
	var hole_v := _round_int(cf, "hole", 1, 18)
	var stk := _round_int(cf, "strokes", 0, 14)
	var tot := _round_int(cf, "total", 0, 252)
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
	var at_rest := ball_v.length() <= 0.0 and not (false)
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
var slopes: Array = []   # {p, rx, ry, dir, str} downhill accel zones
var sands: Array = []    # {p, rx, ry} deep sand traps
var cacti: Array = []    # {p, r, hit, wob}
var tufts: Array = []    # Vector2 dry grass decoration
var trail: Array = []    # recent ball positions
var strokes: int = 0
var total_strokes: int = 0
var par: int = 3
var aiming: bool = false
var aim_from := Vector2.ZERO
var aim_to := Vector2.ZERO
var sunk: bool = false
var sunk_t: float = 0.0
var roll_time: float = 0.0
var lip_warned: bool = false
var msg: String = ""
var msg_t: float = 0.0

const FRIC := 255.0        # packed-sand fairway friction (px/s^2)
const SAND_FRIC := 1300.0  # deep sand brakes ~5x harder
const BALL_R := 14.0

func game_config() -> Dictionary:
	return {
		"title": "Desert Dune Putt",
		"subtitle": "18 holes where the dunes bend every putt.",
		"howto": "Drag back from the ball to aim and set power, then release to putt. The dotted guide shows your starting line only.\n\nDune slope zones are marked with contour lines and arrows pointing downhill — a rolling ball keeps curving that way, so aim uphill of the cup and let the slope feed it in.\n\nDeep sand traps brake the ball hard; it can stop dead, so power right out of them. Cacti are springy bumpers: they bounce the ball away with extra energy, and the first cactus you hit each hole earns bonus points.\n\nSink the ball in as few strokes as you can across all 18 holes.",
		"hint": "Arrows point downhill — slopes curve putts",
		"motif": "desertdune",
		"has_levels": true,
		"bg_top": Color(0.36, 0.16, 0.43), "bg_bot": Color(0.89, 0.44, 0.23),
		"accent": Color(0.95, 0.62, 0.35), "accent2": Color(0.18, 0.55, 0.43),
		"panel": Color(0.48, 0.23, 0.12, 0.94),
	}

func _course() -> Rect2:
	return Rect2(56, 132, W() - 112, H() - 224)

func reset_game() -> void:
	var _sv := _round_take()
	hole = clampi(level, 1, 18)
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
	r.seed = 48000 + hole * 733
	tee = Vector2(g.position.x + 118, g.get_center().y + r.randf_range(-130, 130))
	cup = Vector2(g.position.x + g.size.x - 128, g.get_center().y + r.randf_range(-150, 150))
	par = 2 + (hole % 3)
	strokes = 0
	sunk = false
	ball = tee
	ball_v = Vector2.ZERO
	roll_time = 0.0
	lip_warned = false
	trail.clear()
	slopes.clear(); sands.clear(); cacti.clear(); tufts.clear()
	# dune slope zones between tee and cup; arrows point downhill
	var n_slopes := mini(2 + hole / 5, 4)
	for i in n_slopes:
		var p := Vector2(
			g.position.x + g.size.x * (0.30 + 0.16 * i) + r.randf_range(-50, 50),
			g.get_center().y + r.randf_range(-140, 140))
		# mostly cross-slope so putts curve; sometimes with/against play
		var base_ang := (PI / 2.0 if r.randf() < 0.5 else -PI / 2.0) + r.randf_range(-0.65, 0.65)
		if hole == 1 and i == 0:
			base_ang = PI / 2.0 + 0.35  # gentle first lesson
		slopes.append({
			"p": p, "rx": r.randf_range(150, 205), "ry": r.randf_range(105, 150),
			"dir": Vector2(cos(base_ang), sin(base_ang)),
			"str": minf(300.0 + hole * 11.0, 460.0) * (0.8 if hole == 1 else 1.0),
		})
	# deep sand traps
	for i in mini(1 + hole / 5, 3):
		for attempt in 12:
			var p := Vector2(r.randf_range(g.position.x + 280, g.position.x + g.size.x - 280),
				r.randf_range(g.position.y + 95, g.position.y + g.size.y - 95))
			if p.distance_to(tee) < 210 or p.distance_to(cup) < 185:
				continue
			sands.append({"p": p, "rx": r.randf_range(78, 118), "ry": r.randf_range(52, 78)})
			break
	# cactus bumpers
	for i in mini(2 + hole / 4, 5):
		for attempt in 16:
			var p := Vector2(r.randf_range(g.position.x + 240, g.position.x + g.size.x - 240),
				r.randf_range(g.position.y + 80, g.position.y + g.size.y - 80))
			if p.distance_to(tee) < 190 or p.distance_to(cup) < 165:
				continue
			var clash := false
			for ct in cacti:
				if p.distance_to(ct["p"]) < 130:
					clash = true
			if clash:
				continue
			cacti.append({"p": p, "r": r.randf_range(25, 33), "hit": false, "wob": 0.0})
			break
	for i in 16:
		tufts.append(Vector2(r.randf_range(g.position.x + 30, g.position.x + g.size.x - 30),
			r.randf_range(g.position.y + 26, g.position.y + g.size.y - 26)))

func _in_ellipse(p: Vector2, e: Dictionary) -> bool:
	var c: Vector2 = e["p"]
	var dx := (p.x - c.x) / float(e["rx"])
	var dy := (p.y - c.y) / float(e["ry"])
	return dx * dx + dy * dy <= 1.0

func _in_sand(p: Vector2) -> bool:
	for sd in sands:
		if _in_ellipse(p, sd):
			return true
	return false

func _slope_accel(p: Vector2) -> Vector2:
	var acc := Vector2.ZERO
	for sl in slopes:
		if _in_ellipse(p, sl):
			acc += (sl["dir"] as Vector2) * float(sl["str"])
	return acc

func press(pos: Vector2) -> void:
	if ball_v.length() > 4.0 or sunk:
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
	var power := clampf(pull.length() * 4.6, 120.0, 1180.0)
	ball_v = pull.normalized() * power
	strokes += 1
	roll_time = 0.0
	lip_warned = false
	sfx("hit", 0.85)
	buzz(16)
	if _in_sand(ball):
		msg = "Powering out of the deep sand…"
		msg_t = 1.2
	_rest_ball = ball
	_round_save()

func tick_game(delta: float) -> void:
	msg_t = maxf(0.0, msg_t - delta)
	for ct in cacti:
		ct["wob"] = maxf(0.0, float(ct["wob"]) - delta * 2.2)
	if sunk:
		sunk_t -= delta
		if sunk_t <= 0.0:
			_next_hole()
		return
	if ball_v.length() <= 0.0:
		return
	roll_time += delta
	trail.push_front(ball)
	if trail.size() > 16:
		trail.pop_back()
	var steps := 5
	for s in steps:
		if state != ST_PLAYING or sunk:
			return
		var dt := delta / steps
		var in_sand := _in_sand(ball)
		# dune slope keeps pulling the rolling ball downhill (not in deep sand)
		if not in_sand:
			ball_v += _slope_accel(ball) * dt
		ball += ball_v * dt
		# friction; long rolls settle so a slope can't trap the ball forever
		var fric := SAND_FRIC if in_sand else FRIC
		if roll_time > 6.0:
			fric += (roll_time - 6.0) * 160.0
		var sp := ball_v.length()
		sp = maxf(0.0, sp - fric * dt)
		if sp <= 10.0 and (in_sand or _slope_accel(ball).length() < FRIC + 15.0 or roll_time > 7.5):
			ball_v = Vector2.ZERO
			trail.clear()
			if in_sand:
				msg = "Stopped dead in deep sand — power out!"
				msg_t = 1.6
			_rest_ball = ball
			_check_stroke_limit()
			return
		if sp > 0.0:
			ball_v = ball_v.normalized() * sp
		# adobe rim
		var g := _course()
		if ball.x < g.position.x + BALL_R:
			ball.x = g.position.x + BALL_R
			ball_v.x = absf(ball_v.x) * 0.62
			sfx("bounce", 0.8)
		if ball.x > g.position.x + g.size.x - BALL_R:
			ball.x = g.position.x + g.size.x - BALL_R
			ball_v.x = -absf(ball_v.x) * 0.62
			sfx("bounce", 0.8)
		if ball.y < g.position.y + BALL_R:
			ball.y = g.position.y + BALL_R
			ball_v.y = absf(ball_v.y) * 0.62
			sfx("bounce", 0.8)
		if ball.y > g.position.y + g.size.y - BALL_R:
			ball.y = g.position.y + g.size.y - BALL_R
			ball_v.y = -absf(ball_v.y) * 0.62
			sfx("bounce", 0.8)
		# cactus bumpers: springy, extra energy out
		for ct in cacti:
			var cp: Vector2 = ct["p"]
			var rr := float(ct["r"]) + BALL_R
			if ball.distance_to(cp) < rr:
				var n := (ball - cp).normalized()
				if n == Vector2.ZERO:
					n = Vector2.UP
				ball = cp + n * rr
				var out_v := ball_v.bounce(n) * 1.16
				if out_v.length() < 300.0:
					out_v = out_v.normalized() * 300.0 if out_v.length() > 1.0 else n * 300.0
				ball_v = out_v
				ct["wob"] = 1.0
				burst(ball, accent2().lightened(0.3), 14, 240.0)
				sfx("bounce", 1.35)
				buzz(24)
				if not bool(ct["hit"]):
					ct["hit"] = true
					add_score(25, cp + Vector2(0, -64), accent2().lightened(0.45))
					msg = "Cactus bumper! +25"
					msg_t = 1.3
		# cup
		if ball.distance_to(cup) < 23.0:
			if ball_v.length() < 560.0:
				_sink()
				return
			elif not lip_warned:
				lip_warned = true
				msg = "Too hot — lipped out!"
				msg_t = 1.3
				sfx("fail", 1.2)

func _check_stroke_limit() -> void:
	if strokes >= par + 6 and not sunk:
		msg = "Picked up after %d strokes" % strokes
		msg_t = 1.6
		total_strokes += strokes
		add_score(40, cup, Color.WHITE)
		sunk = true
		sunk_t = 1.5
	_round_save()

func _sink() -> void:
	sunk = true
	sunk_t = 1.8
	ball = cup
	ball_v = Vector2.ZERO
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
	add_score(pts, cup + Vector2(0, -58), accent().lightened(0.35))
	msg = "%s  Hole %d in %d (par %d)" % [label, hole, strokes, par]
	msg_t = 1.95
	burst(cup, Color(1, 0.85, 0.45), 32, 330.0)
	burst(cup, accent2().lightened(0.4), 16, 240.0)
	sfx("success", 1.05)
	buzz(40)
	_round_save()

func _next_hole() -> void:
	if hole >= 18:
		_round_finish()
		game_over(true, "Round complete: %d strokes over 18 dune holes." % total_strokes)
		return
	hole += 1
	level = hole
	_setup_hole()
	_rest_ball = ball
	_round_save()

func hud_text() -> String:
	return "H%d Par%d St%d" % [hole, par, strokes]

# ---------------------------------------------------------------- drawing
func _ellipse_pts(p: Vector2, rx: float, ry: float, n: int = 36) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for k in n + 1:
		var a := float(k) / float(n) * TAU
		pts.append(p + Vector2(cos(a) * rx, sin(a) * ry))
	return pts

func _draw_cactus(c: Control, ct: Dictionary) -> void:
	var p: Vector2 = ct["p"]
	var r := float(ct["r"])
	var wob := sin(float(ct["wob"]) * 14.0) * float(ct["wob"]) * 0.10
	var lean := Vector2(sin(wob), 0) * r
	# shadow + base mound
	c.draw_polygon(_ellipse_pts(p + Vector2(4, r * 0.72), r * 1.05, r * 0.34),
		PackedColorArray([Color(0.45, 0.25, 0.12, 0.35)]))
	var green := accent2()
	var dark := green.darkened(0.25)
	# arms
	rrect(c, Rect2(p + lean + Vector2(-r * 0.95, -r * 0.55), Vector2(r * 0.42, r * 0.95)), int(r * 0.2), dark)
	rrect(c, Rect2(p + lean + Vector2(-r * 0.95, -r * 0.55), Vector2(r * 0.75, r * 0.4)), int(r * 0.2), dark)
	rrect(c, Rect2(p + lean + Vector2(r * 0.55, -r * 0.85), Vector2(r * 0.42, r * 1.05)), int(r * 0.2), dark)
	rrect(c, Rect2(p + lean + Vector2(r * 0.25, -r * 0.45), Vector2(r * 0.72, r * 0.4)), int(r * 0.2), dark)
	# trunk
	rrect(c, Rect2(p + lean + Vector2(-r * 0.42, -r * 1.35), Vector2(r * 0.84, r * 2.15)),
		int(r * 0.4), green, dark, 2)
	for k in 3:
		var x := p.x + lean.x - r * 0.22 + k * r * 0.22
		c.draw_line(Vector2(x, p.y - r * 1.15), Vector2(x, p.y + r * 0.55),
			Color(1, 1, 1, 0.28), 2.5, true)
	# spines + flower (gold once its bonus is claimed)
	for k in 6:
		var sp := p + lean + Vector2(sin(k * 2.4) * r * 0.3, -r * 1.0 + k * r * 0.3)
		c.draw_circle(sp, 2.2, Color(1, 0.95, 0.8, 0.9))
	var flower := Color(1, 0.82, 0.3) if bool(ct["hit"]) else Color(1, 0.45, 0.6)
	for k in 5:
		var a := -PI / 2.0 + k * TAU / 5.0
		c.draw_circle(p + lean + Vector2(0, -r * 1.42) + Vector2(cos(a), sin(a)) * r * 0.2,
			r * 0.17, flower)
	c.draw_circle(p + lean + Vector2(0, -r * 1.42), r * 0.15, Color(1, 0.9, 0.5))

func draw_game(c: Control) -> void:
	var w := W(); var h := H()
	var g := _course()
	# low sun + distant mesas above the course rim
	c.draw_circle(Vector2(w * 0.5, 118), 52, Color(1.0, 0.78, 0.45, 0.9))
	c.draw_circle(Vector2(w * 0.5, 118), 76, Color(1.0, 0.78, 0.45, 0.28))
	for spec in [[40.0, 66.0, 210.0], [w - 300.0, 54.0, 260.0]]:
		var mx := float(spec[0]); var my := float(spec[1]); var mw := float(spec[2])
		c.draw_polygon(PackedVector2Array([Vector2(mx, 140), Vector2(mx + 26, my),
			Vector2(mx + mw - 26, my), Vector2(mx + mw, 140)]),
			PackedColorArray([Color(0.52, 0.26, 0.30, 0.85)]))
		c.draw_line(Vector2(mx + 26, my), Vector2(mx + mw - 26, my), Color(0.72, 0.40, 0.34, 0.9), 5.0, true)
	# course: adobe rim, packed-sand fairway
	rrect(c, g.grow(16), 38, Color(0.62, 0.36, 0.20), Color(0.45, 0.25, 0.14), 5)
	rrect(c, g, 28, Color(0.96, 0.80, 0.55))
	# wind-ripple lines on the fairway
	for row in 7:
		var pts := PackedVector2Array()
		for k in 25:
			var t := float(k) / 24.0
			pts.append(Vector2(g.position.x + 26 + t * (g.size.x - 52),
				g.position.y + 44 + row * 64 + sin(t * PI * 5.0 + row * 1.7) * 7.0))
		c.draw_polyline(pts, Color(0.88, 0.68, 0.42, 0.55), 3.5, true)
	# dry tufts
	for t in tufts:
		for k in 5:
			var a := -PI / 2.0 + (k - 2) * 0.34
			c.draw_line(t, t + Vector2(cos(a), sin(a)) * 17.0, Color(0.72, 0.58, 0.28), 3.0, true)
	# slope zones: tint, contour rings, downhill chevrons
	for sl in slopes:
		var p: Vector2 = sl["p"]
		var rx := float(sl["rx"]); var ry := float(sl["ry"])
		var dirv: Vector2 = sl["dir"]
		c.draw_polygon(_ellipse_pts(p, rx, ry), PackedColorArray([Color(0.93, 0.64, 0.36, 0.55)]))
		for ring in 3:
			var f := 0.82 - ring * 0.24
			c.draw_polyline(_ellipse_pts(p + dirv * ring * 13.0, rx * f, ry * f, 40),
				Color(0.72, 0.42, 0.20, 0.65), 3.0, true)
		var n := dirv.rotated(PI / 2.0)
		for k in 3:
			var base := p + dirv * (-64.0 + k * 58.0)
			var chev := PackedVector2Array([base - n * 30 - dirv * 14, base + dirv * 22,
				base + n * 30 - dirv * 14])
			c.draw_polyline(chev, Color(0.58, 0.30, 0.14, 0.9), 8.0, true)
	# deep sand traps: darker, speckled, raked arcs
	for sd in sands:
		var p: Vector2 = sd["p"]
		var rx := float(sd["rx"]); var ry := float(sd["ry"])
		c.draw_polygon(_ellipse_pts(p, rx, ry), PackedColorArray([Color(0.85, 0.55, 0.28)]))
		c.draw_polygon(_ellipse_pts(p, rx * 0.74, ry * 0.74), PackedColorArray([Color(0.80, 0.48, 0.22)]))
		for ring in 2:
			c.draw_polyline(_ellipse_pts(p, rx * (0.88 - ring * 0.22), ry * (0.88 - ring * 0.22), 36),
				Color(0.66, 0.38, 0.17, 0.7), 3.0, true)
		var sr := RandomNumberGenerator.new()
		sr.seed = int(p.x * 7.0 + p.y * 13.0)
		for k in 22:
			var a := sr.randf() * TAU
			var d := sr.randf_range(0.1, 0.9)
			c.draw_circle(p + Vector2(cos(a) * rx * d, sin(a) * ry * d), 3.0,
				Color(0.62, 0.36, 0.16, 0.8))
		rrect(c, Rect2(p.x - 92, p.y - 19, 184, 38), 19, Color(0, 0, 0, 0.55))
		dtext(c, "DEEP SAND", p, 25, Color(1, 0.92, 0.75))
	# cacti bumpers
	for ct in cacti:
		_draw_cactus(c, ct)
	# tee markers + cup and flag
	c.draw_circle(tee + Vector2(0, -36), 9, accent2())
	c.draw_circle(tee + Vector2(0, 36), 9, accent2())
	c.draw_circle(cup, 23, Color(0.30, 0.18, 0.10))
	c.draw_arc(cup, 23, 0, TAU, 30, Color(1, 1, 1, 0.85), 3.0, true)
	var wave := sin(time_alive * 5.0) * 5.0
	c.draw_line(cup, cup + Vector2(0, -106), Color(1, 1, 1), 5.0, true)
	c.draw_polygon(PackedVector2Array([cup + Vector2(0, -106), cup + Vector2(60, -91 + wave),
		cup + Vector2(0, -74)]), PackedColorArray([accent()]))
	dtext(c, str(hole), cup + Vector2(25, -91), 26, Color(0.25, 0.12, 0.04))
	# aim guide: honest starting line only — the slope does the rest
	if aiming and ball_v.length() <= 4.0 and not sunk:
		var pull := aim_from - aim_to
		if pull.length() > 16.0:
			var dirv := pull.normalized()
			var power := clampf(pull.length() * 4.6, 120.0, 1180.0)
			var dots := int(clampf(power / 62.0, 3, 17))
			for i in range(1, dots + 1):
				var q := ball + dirv * i * 44.0
				if not g.grow(8).has_point(q):
					break
				c.draw_circle(q, maxf(2.4, 6.5 - i * 0.22), Color(0.35, 0.20, 0.12, 0.85 - i * 0.035))
			rrect(c, Rect2(ball.x - 95, ball.y + 42, 190, 20), 10, Color(0, 0, 0, 0.42))
			rrect(c, Rect2(ball.x - 91, ball.y + 46, 182.0 * power / 1180.0, 12), 6,
				Color(0.45, 0.95, 0.5) if power < 720 else Color(1.0, 0.55, 0.4))
	# ball trail + ball
	for i in trail.size():
		var tp: Vector2 = trail[i]
		c.draw_circle(tp, BALL_R * (1.0 - float(i) / 22.0), Color(1, 1, 1, 0.16))
	if not sunk:
		c.draw_circle(ball + Vector2(3, 6), BALL_R, Color(0.45, 0.25, 0.12, 0.35))
		c.draw_circle(ball, BALL_R, Color.WHITE)
		c.draw_arc(ball, BALL_R, 0, TAU, 24, Color(0.75, 0.62, 0.45), 2.0, true)
		c.draw_circle(ball + Vector2(-5, -5), 4.6, Color(0.88, 0.84, 0.78))
		c.draw_circle(ball + Vector2(5, 4), 3.2, Color(0.88, 0.84, 0.78))
		if ball_v.length() <= 4.0 and _in_sand(ball):
			rrect(c, Rect2(ball.x - 86, ball.y - 74, 172, 40), 20, Color(0, 0, 0, 0.5))
			dtext(c, "DEEP SAND!", ball + Vector2(0, -54), 26, Color(1, 0.85, 0.6))
	if msg_t > 0.0 and msg != "":
		rrect(c, Rect2(w / 2 - 360, 84, 720, 56), 28, Color(0, 0, 0, 0.5))
		dtext(c, msg, Vector2(w / 2, 112), 34, Color(1, 0.95, 0.82))

# ---------------------------------------------------------------- bot
func _simulate(dirv: Vector2, power: float) -> float:
	# replica of the roll physics (no side effects); returns a cost where
	# lower is better: closest approach + where the ball finally rests
	var p := ball
	var v := dirv * power
	var g := _course()
	var best := p.distance_to(cup)
	var dt := 1.0 / 60.0
	for step in 420:
		var in_sand := _in_sand(p)
		if not in_sand:
			v += _slope_accel(p) * dt
		p += v * dt
		var fric := SAND_FRIC if in_sand else FRIC
		var sp := maxf(0.0, v.length() - fric * dt)
		if sp <= 10.0 and (in_sand or _slope_accel(p).length() < FRIC + 15.0):
			break
		if sp > 0.0:
			v = v.normalized() * sp
		if p.x < g.position.x + BALL_R:
			p.x = g.position.x + BALL_R; v.x = absf(v.x) * 0.62
		if p.x > g.position.x + g.size.x - BALL_R:
			p.x = g.position.x + g.size.x - BALL_R; v.x = -absf(v.x) * 0.62
		if p.y < g.position.y + BALL_R:
			p.y = g.position.y + BALL_R; v.y = absf(v.y) * 0.62
		if p.y > g.position.y + g.size.y - BALL_R:
			p.y = g.position.y + g.size.y - BALL_R; v.y = -absf(v.y) * 0.62
		for ct in cacti:
			var cp: Vector2 = ct["p"]
			var rr := float(ct["r"]) + BALL_R
			if p.distance_to(cp) < rr:
				var n := (p - cp).normalized()
				p = cp + n * rr
				v = v.bounce(n) * 1.16
				if v.length() < 300.0 and v.length() > 1.0:
					v = v.normalized() * 300.0
		best = minf(best, p.distance_to(cup))
		if best < 23.0 and v.length() < 560.0:
			return -1000.0 + v.length() * 0.1  # sunk: prefer a gentle arrival
	return best * 0.35 + p.distance_to(cup)

func selftest_step(_i: int) -> void:
	if ball_v.length() > 4.0 or sunk or aiming:
		return
	# putt at the cup, searching angle/power around the direct line so the
	# bot accounts for slope curve, sand braking and cactus bounces
	var to_cup := cup - ball
	var d := to_cup.length()
	var base_ang := to_cup.angle()
	var base_power := clampf(sqrt(2.0 * FRIC * d) * 1.10, 170.0, 1120.0)
	var best_dir := to_cup.normalized()
	var best_power := base_power
	var best_cost := 1e12
	for ang_i in range(-7, 8):
		for pow_i in range(-3, 5):
			var dirv := Vector2.from_angle(base_ang + float(ang_i) * 0.045)
			var power := clampf(base_power * (1.0 + pow_i * 0.07), 140.0, 1160.0)
			var cost := _simulate(dirv, power)
			if cost < best_cost:
				best_cost = cost
				best_dir = dirv
				best_power = power
	var pull := best_dir * (best_power / 4.6)
	press(ball)
	drag(ball - pull, Vector2.ZERO)
	release(ball - pull)

# Menu motif (extracted verbatim from core draw_menu_art, "desertdune" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	# low sun + distant mesas
	c.draw_circle(center + Vector2(58, -84), 34, Color(1.0, 0.78, 0.45, 0.95))
	c.draw_circle(center + Vector2(58, -84), 50, Color(1.0, 0.78, 0.45, 0.28))
	c.draw_polygon(PackedVector2Array([center + Vector2(-122, -34),
		center + Vector2(-104, -78), center + Vector2(-38, -78),
		center + Vector2(-22, -34)]), PackedColorArray([Color(0.52, 0.26, 0.30, 0.9)]))
	c.draw_polygon(PackedVector2Array([center + Vector2(84, -30),
		center + Vector2(98, -62), center + Vector2(122, -62),
		center + Vector2(130, -30)]), PackedColorArray([Color(0.52, 0.26, 0.30, 0.9)]))
	# dune field with a cresting ridge
	var dd_dune := PackedVector2Array()
	for dd_k in 25:
		var dd_t := float(dd_k) / 24.0
		dd_dune.append(center + Vector2(-114 + dd_t * 228.0,
			-6.0 - sin(dd_t * PI) * 34.0 + sin(dd_t * PI * 3.0) * 5.0))
	dd_dune.append(center + Vector2(114, 112))
	dd_dune.append(center + Vector2(-114, 112))
	c.draw_polygon(dd_dune, PackedColorArray([Color(0.96, 0.80, 0.55)]))
	c.draw_polyline(dd_dune.slice(0, 25), Color(0.88, 0.64, 0.36), 4.0, true)
	# slope zone: contour rings + downhill chevrons
	var dd_zone := center + Vector2(-34, 34)
	var dd_dir := Vector2(0.45, 0.89).normalized()
	var dd_n := dd_dir.rotated(PI / 2.0)
	for dd_ring in 3:
		var dd_f := 0.92 - dd_ring * 0.26
		var dd_pts := PackedVector2Array()
		for dd_k in 33:
			var dd_a := float(dd_k) / 32.0 * TAU
			dd_pts.append(dd_zone + dd_dir * dd_ring * 9.0
				+ Vector2(cos(dd_a) * 76.0 * dd_f, sin(dd_a) * 48.0 * dd_f))
		c.draw_polyline(dd_pts, Color(0.72, 0.42, 0.20, 0.75), 3.0, true)
	for dd_k in 3:
		var dd_base := dd_zone + dd_dir * (-40.0 + dd_k * 38.0)
		c.draw_polyline(PackedVector2Array([dd_base - dd_n * 16 - dd_dir * 8,
			dd_base + dd_dir * 13, dd_base + dd_n * 16 - dd_dir * 8]),
			Color(0.58, 0.30, 0.14, 0.95), 6.0, true)
	# deep sand trap, lower left
	var dd_sand := center + Vector2(-78, 82)
	var dd_spts := PackedVector2Array()
	for dd_k in 25:
		var dd_a2 := float(dd_k) / 24.0 * TAU
		dd_spts.append(dd_sand + Vector2(cos(dd_a2) * 46.0, sin(dd_a2) * 24.0))
	c.draw_polygon(dd_spts, PackedColorArray([Color(0.85, 0.55, 0.28)]))
	for dd_k in 9:
		c.draw_circle(dd_sand + Vector2(sin(dd_k * 2.7) * 30.0, cos(dd_k * 1.9) * 13.0),
			3.0, Color(0.62, 0.36, 0.16, 0.85))
	# cactus bumper, right
	var dd_cp := center + Vector2(96, 44) + Vector2(0, sin(time_alive * 2.2) * 2.0)
	c.draw_circle(dd_cp + Vector2(3, 52), 26, Color(0.45, 0.25, 0.12, 0.35))
	rrect(c, Rect2(dd_cp + Vector2(-34, -18), Vector2(15, 36)), 7, accent2().darkened(0.22))
	rrect(c, Rect2(dd_cp + Vector2(-34, -18), Vector2(26, 14)), 7, accent2().darkened(0.22))
	rrect(c, Rect2(dd_cp + Vector2(20, -30), Vector2(15, 40)), 7, accent2().darkened(0.22))
	rrect(c, Rect2(dd_cp + Vector2(9, -14), Vector2(26, 14)), 7, accent2().darkened(0.22))
	rrect(c, Rect2(dd_cp + Vector2(-15, -52), Vector2(30, 104)), 15,
		accent2(), accent2().darkened(0.3), 2)
	for dd_k in 3:
		var dd_x := dd_cp.x - 7.0 + dd_k * 7.0
		c.draw_line(Vector2(dd_x, dd_cp.y - 42), Vector2(dd_x, dd_cp.y + 40),
			Color(1, 1, 1, 0.3), 2.5, true)
	for dd_k in 5:
		var dd_a3 := -PI / 2.0 + dd_k * TAU / 5.0
		c.draw_circle(dd_cp + Vector2(0, -56) + Vector2(cos(dd_a3), sin(dd_a3)) * 7.0,
			6.0, Color(1, 0.45, 0.6))
	c.draw_circle(dd_cp + Vector2(0, -56), 5.0, Color(1, 0.9, 0.5))
	# cup, flag and a putt line curving downhill toward it
	var dd_cup := center + Vector2(16, 90)
	for dd_k in 7:
		var dd_t2 := float(dd_k) / 6.0
		var dd_p := center + Vector2(-92, 18).lerp(dd_cup - center, dd_t2) \
			+ Vector2(0, sin(dd_t2 * PI) * 26.0)
		c.draw_circle(dd_p, 5.0 - dd_k * 0.4, Color(0.35, 0.20, 0.12, 0.8))
	c.draw_circle(dd_cup, 17, Color(0.30, 0.18, 0.10))
	c.draw_arc(dd_cup, 17, 0, TAU, 26, Color(1, 1, 1, 0.85), 3.0, true)
	var dd_wave := sin(time_alive * 5.0) * 4.0
	c.draw_line(dd_cup, dd_cup + Vector2(0, -78), Color.WHITE, 5.0, true)
	c.draw_polygon(PackedVector2Array([dd_cup + Vector2(0, -78),
		dd_cup + Vector2(46, -66 + dd_wave), dd_cup + Vector2(0, -52)]),
		PackedColorArray([accent()]))
	c.draw_circle(center + Vector2(-92, 18), 14, Color.WHITE)
	c.draw_circle(center + Vector2(-97, 13), 4.5, Color(0.88, 0.84, 0.78))
	c.draw_polygon(star_points(center + Vector2(-96, -96), 20, 9),
		PackedColorArray([accent()]))
