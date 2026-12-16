# Meadow Mini Putt — drag-aim putting over 18 meadow holes: sand slows you,
# ponds send you back, walls bank shots. Beat par for bonus points.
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
var walls: Array = []       # Rect2
var sands: Array = []       # {p, r}
var ponds: Array = []       # {p, r}
var trees: Array = []       # Vector2 decoration
var strokes: int = 0
var total_strokes: int = 0
var par: int = 3
var aiming: bool = false
var aim_from := Vector2.ZERO
var aim_to := Vector2.ZERO
var sunk: bool = false
var sunk_t: float = 0.0
var msg: String = ""
var msg_t: float = 0.0
const GREEN := Rect2(60, 130, 1160, 500)

func game_config() -> Dictionary:
	return {
		"title": "Meadow Mini Putt",
		"subtitle": "18 holes of sunny meadow putting.",
		"howto": "Drag back from the ball to aim and set power, then release to putt.\n\nSand bunkers slow your ball right down. Ponds send you back to your last spot with a penalty stroke. Bank off the wooden rails to bend shots around corners.\n\nSink the ball in as few strokes as you can — birdies and eagles earn big bonus points across all 18 holes.",
		"hint": "Drag back from the ball, release to putt",
		"motif": "golf",
		"has_levels": true,
		"bg_top": Color(0.45, 0.78, 0.98), "bg_bot": Color(0.62, 0.90, 0.62),
		"accent": Color(0.92, 0.34, 0.36), "accent2": Color(0.22, 0.62, 0.34),
		"panel": Color(0.16, 0.42, 0.30, 0.94),
	}

func _green() -> Rect2:
	return Rect2(56, 126, W() - 112, H() - 226)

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
	var g := _green()
	var r := RandomNumberGenerator.new()
	r.seed = 9000 + hole * 613
	tee = Vector2(g.position.x + 120, g.get_center().y + r.randf_range(-120, 120))
	cup = Vector2(g.position.x + g.size.x - 130, g.get_center().y + r.randf_range(-140, 140))
	par = 2 + (hole % 3)
	strokes = 0
	sunk = false
	ball = tee
	ball_v = Vector2.ZERO
	walls.clear(); sands.clear(); ponds.clear(); trees.clear()
	var n_walls := mini(1 + hole / 3, 6)
	for i in n_walls:
		var vertical := r.randf() < 0.6
		var len_w := r.randf_range(130, 250)
		var wp := Vector2(r.randf_range(g.position.x + 300, g.position.x + g.size.x - 320),
			r.randf_range(g.position.y + 80, g.position.y + g.size.y - 80))
		var rect := Rect2(wp.x, wp.y - len_w / 2, 26, len_w) if vertical else Rect2(wp.x - len_w / 2, wp.y, len_w, 26)
		if rect.grow(90).has_point(tee) or rect.grow(90).has_point(cup):
			continue
		walls.append(rect)
	for i in mini(1 + hole / 4, 4):
		var p := Vector2(r.randf_range(g.position.x + 240, g.position.x + g.size.x - 240),
			r.randf_range(g.position.y + 90, g.position.y + g.size.y - 90))
		if p.distance_to(tee) < 190 or p.distance_to(cup) < 170:
			continue
		if i % 2 == 0:
			sands.append({"p": p, "r": r.randf_range(58, 92)})
		else:
			ponds.append({"p": p, "r": r.randf_range(52, 84)})
	for i in 12:
		trees.append(Vector2(r.randf_range(30, W() - 30), r.randf_range(96, 120) if i % 2 == 0 else r.randf_range(H() - 92, H() - 40)))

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
	var power := clampf(pull.length() * 4.6, 120.0, 1150.0)
	ball_v = pull.normalized() * power
	strokes += 1
	sfx("hit", 0.9)
	buzz(16)
	_rest_ball = ball
	_round_save()

func tick_game(delta: float) -> void:
	msg_t = maxf(0.0, msg_t - delta)
	if sunk:
		sunk_t -= delta
		if sunk_t <= 0.0:
			_next_hole()
		return
	if ball_v.length() <= 0.0:
		return
	var steps := 4
	for s in steps:
		if state != ST_PLAYING or sunk:
			return
		var dt := delta / steps
		var prev := ball
		ball += ball_v * dt
		# friction (sand much stronger)
		var fric := 300.0
		for sd in sands:
			if ball.distance_to(sd["p"]) < float(sd["r"]):
				fric = 980.0
		var sp := ball_v.length()
		sp = maxf(0.0, sp - fric * dt)
		if sp <= 6.0:
			ball_v = Vector2.ZERO
			_rest_ball = ball
			_check_stroke_limit()
			return
		ball_v = ball_v.normalized() * sp
		var g := _green()
		var br := 15.0
		if ball.x < g.position.x + br:
			ball.x = g.position.x + br; ball_v.x = absf(ball_v.x); sfx("bounce", 0.9)
		if ball.x > g.position.x + g.size.x - br:
			ball.x = g.position.x + g.size.x - br; ball_v.x = -absf(ball_v.x); sfx("bounce", 0.9)
		if ball.y < g.position.y + br:
			ball.y = g.position.y + br; ball_v.y = absf(ball_v.y); sfx("bounce", 0.9)
		if ball.y > g.position.y + g.size.y - br:
			ball.y = g.position.y + g.size.y - br; ball_v.y = -absf(ball_v.y); sfx("bounce", 0.9)
		for wrect in walls:
			if (wrect as Rect2).grow(br).has_point(ball):
				if prev.x + br <= wrect.position.x or prev.x - br >= wrect.position.x + wrect.size.x:
					ball_v.x = -ball_v.x
					ball.x = prev.x
				else:
					ball_v.y = -ball_v.y
					ball.y = prev.y
				sfx("bounce", 1.05)
		for pd in ponds:
			if ball.distance_to(pd["p"]) < float(pd["r"]) - 8.0:
				strokes += 1
				msg = "Splash! +1 penalty stroke"
				msg_t = 1.8
				sfx("fail", 1.1)
				burst(ball, Color(0.45, 0.80, 1.0), 24, 280.0)
				ball = tee if strokes <= 2 else _last_safe(prev)
				ball_v = Vector2.ZERO
				_rest_ball = ball
				_check_stroke_limit()
				return
		if ball.distance_to(cup) < 24.0 and ball_v.length() < 520.0:
			_sink()
			return

func _last_safe(_prev: Vector2) -> Vector2:
	# simple: return to tee (clear, fair, no soft-locks)
	return tee

func _check_stroke_limit() -> void:
	if strokes >= par + 6 and not sunk:
		msg = "Picked up after %d strokes" % strokes
		total_strokes += strokes
		add_score(40, cup, Color.WHITE)
		sunk = true
		sunk_t = 1.4
	_round_save()

func _sink() -> void:
	sunk = true
	sunk_t = 1.7
	ball = cup
	ball_v = Vector2.ZERO
	total_strokes += strokes
	var diff := par - strokes
	var label := "Par"
	var pts := 300
	if strokes == 1:
		label = "★★ HOLE IN ONE!"; pts = 1000
	elif diff >= 2:
		label = "★ Eagle!"; pts = 800
	elif diff == 1:
		label = "✓ Birdie!"; pts = 600
	elif diff == -1:
		label = "Bogey"; pts = 180
	elif diff <= -2:
		label = "Double bogey+"; pts = 90
	add_score(pts, cup + Vector2(0, -56), accent())
	msg = "%s  Hole %d in %d (par %d)" % [label, hole, strokes, par]
	msg_t = 1.9
	burst(cup, Color(1, 0.88, 0.4), 30, 320.0)
	sfx("success", 1.05)
	buzz(40)
	_round_save()

func _next_hole() -> void:
	if hole >= 18:
		_round_finish()
		game_over(true, "Round complete: %d strokes over 18 holes." % total_strokes)
		return
	hole += 1
	level = hole
	_setup_hole()
	_rest_ball = ball
	_round_save()

func hud_text() -> String:
	return "Hole %d/18  •  Par %d  •  Strokes %d" % [hole, par, strokes]

func draw_game(c: Control) -> void:
	var g := _green()
	# trees behind
	for t in trees:
		c.draw_rect(Rect2(t.x - 5, t.y, 10, 26), Color(0.45, 0.32, 0.20))
		c.draw_circle(t + Vector2(0, -16), 30, Color(0.24, 0.62, 0.34))
		c.draw_circle(t + Vector2(-20, -4), 21, Color(0.30, 0.70, 0.38))
		c.draw_circle(t + Vector2(20, -4), 21, Color(0.30, 0.70, 0.38))
	# green with mow stripes
	rrect(c, g.grow(14), 34, Color(0.30, 0.66, 0.36), Color(0.55, 0.38, 0.22), 8)
	var stripe_w := g.size.x / 10.0
	for i in 10:
		if i % 2 == 0:
			c.draw_rect(Rect2(g.position.x + i * stripe_w, g.position.y, stripe_w, g.size.y),
				Color(1, 1, 1, 0.07))
	# sands + ponds
	for sd in sands:
		c.draw_circle(sd["p"], float(sd["r"]), Color(0.95, 0.85, 0.58))
		c.draw_circle(sd["p"], float(sd["r"]) * 0.72, Color(0.97, 0.89, 0.66))
		for k in 8:
			var a := float(k) * 2.4
			c.draw_circle((sd["p"] as Vector2) + Vector2(cos(a), sin(a)) * float(sd["r"]) * 0.5, 4.0, Color(0.88, 0.76, 0.48))
	for pd in ponds:
		c.draw_circle(pd["p"], float(pd["r"]), Color(0.30, 0.68, 0.96))
		c.draw_circle(pd["p"], float(pd["r"]) * 0.74, Color(0.42, 0.78, 1.0))
		c.draw_arc(pd["p"], float(pd["r"]) * 0.5, 0.4, 2.4, 20, Color(1, 1, 1, 0.65), 4.0, true)
		c.draw_arc(pd["p"], float(pd["r"]) * 0.30, 2.8, 5.2, 20, Color(1, 1, 1, 0.5), 3.5, true)
	# walls (wooden rails)
	for wrect in walls:
		rrect(c, wrect, 10, Color(0.62, 0.42, 0.26), Color(0.42, 0.27, 0.16), 3)
		var horiz := (wrect as Rect2).size.x > (wrect as Rect2).size.y
		var n := int((wrect.size.x if horiz else wrect.size.y) / 44.0)
		for i in range(1, n):
			var p: Vector2 = wrect.position + (Vector2(i * 44.0, 13) if horiz else Vector2(13, i * 44.0))
			c.draw_circle(p, 4.5, Color(0.42, 0.27, 0.16))
	# tee markers
	c.draw_circle(tee + Vector2(0, -34), 9, accent2())
	c.draw_circle(tee + Vector2(0, 34), 9, accent2())
	# cup + flag
	c.draw_circle(cup, 23, Color(0.10, 0.22, 0.14))
	c.draw_arc(cup, 23, 0, TAU, 30, Color(1, 1, 1, 0.8), 3.0, true)
	var wave := sin(time_alive * 5.0) * 5.0
	c.draw_line(cup, cup + Vector2(0, -104), Color(1, 1, 1), 5.0, true)
	c.draw_polygon(PackedVector2Array([cup + Vector2(0, -104), cup + Vector2(58, -90 + wave),
		cup + Vector2(0, -74)]), PackedColorArray([accent()]))
	dtext(c, str(hole), cup + Vector2(24, -90), 26, Color.WHITE)
	# aim guide
	if aiming and ball_v.length() <= 4.0 and not sunk:
		var pull := aim_from - aim_to
		if pull.length() > 16.0:
			var dirv := pull.normalized()
			var power := clampf(pull.length() * 4.6, 120.0, 1150.0)
			var reach := power * power / (2.0 * 300.0)
			var dots := int(clampf(reach / 46.0, 3, 22))
			for i in range(1, dots + 1):
				var q := ball + dirv * i * 46.0
				if not g.grow(10).has_point(q):
					break
				c.draw_circle(q, 6.5 - i * 0.18, Color(1, 1, 1, 0.80 - i * 0.03))
			rrect(c, Rect2(ball.x - 95, ball.y + 44, 190, 20), 10, Color(0, 0, 0, 0.42))
			rrect(c, Rect2(ball.x - 91, ball.y + 48, 182.0 * power / 1150.0, 12), 6,
				Color(0.45, 0.95, 0.5) if power < 700 else Color(1.0, 0.55, 0.4))
	# ball
	if not sunk:
		c.draw_circle(ball + Vector2(3, 5), 15, Color(0, 0, 0, 0.25))
		c.draw_circle(ball, 15, Color.WHITE)
		c.draw_circle(ball + Vector2(-5, -5), 5, Color(0.88, 0.90, 0.94))
		c.draw_circle(ball + Vector2(5, 4), 3.4, Color(0.88, 0.90, 0.94))
	if msg_t > 0.0 and msg != "":
		rrect(c, Rect2(W() / 2 - 360, 92, 720, 62), 30, Color(0, 0, 0, 0.48))
		dtext(c, msg, Vector2(W() / 2, 124), 36, Color(1, 0.95, 0.8))

func selftest_step(_i: int) -> void:
	if ball_v.length() > 4.0 or sunk or aiming:
		return
	# putt toward cup with distance-based power (+ a little extra each retry)
	var d := ball.distance_to(cup)
	var power := clampf(sqrt(2.0 * 300.0 * d) * 1.06, 160.0, 1100.0)
	var pull := (cup - ball).normalized() * (power / 4.6)
	press(ball)
	drag(ball - pull, Vector2.ZERO)
	release(ball - pull)

# Menu motif (extracted verbatim from core draw_menu_art, "golf" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	c.draw_circle(center + Vector2(0, 62), 86, Color(0.35, 0.78, 0.42))
	c.draw_circle(center + Vector2(0, 62), 60, Color(0.45, 0.86, 0.5))
	c.draw_line(center + Vector2(18, 58), center + Vector2(18, -72), Color.WHITE, 6.0, true)
	var wave := sin(time_alive * 5.0) * 5.0
	c.draw_polygon(PackedVector2Array([center + Vector2(18, -72), center + Vector2(84, -58 + wave),
		center + Vector2(18, -42)]), PackedColorArray([accent()]))
	c.draw_circle(center + Vector2(-52, 66), 17, Color.WHITE)
	c.draw_circle(center + Vector2(-58, 60), 5, Color(0.85, 0.88, 0.92))
