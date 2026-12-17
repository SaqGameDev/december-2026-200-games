# Garden Gnome Putt — mini golf where garden gnomes stand on the green
# as rotating gates: their arms sweep round like windmills, blocking and
# deflecting putts. Time your shot for the gap (the ring under a gnome
# turns green when its arms clear your line), bank off hedges, and keep
# out of the flowerbeds, which grab the ball. 9 holes, beat par.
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
	var clk := _round_float(cf, "clock", 0.0, 100000.0)
	if start == -9999 or hole_v == -9999 or stk == -9999 or tot == -9999 or scr == -9999 or snk == -9999 or bx == -99999.0 or by == -99999.0 or clk == -99999.0 or start > hole_v:
		return {}
	return {"start": start, "hole": hole_v, "strokes": stk, "total": tot, "score": scr, "sunk": snk, "ball": Vector2(bx, by), "clock": clk}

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
	cf.set_value("round", "clock", clock)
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
	clock = float(sv["clock"])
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
var gnomes: Array = []      # {p, phase, speed, arm, wob, cool}
var beds: Array = []        # flowerbeds {p, rx, ry, seed}
var hedges: Array = []      # Rect2 bank walls
var strokes: int = 0
var total_strokes: int = 0
var par: int = 3
var aiming: bool = false
var aim_from := Vector2.ZERO
var aim_to := Vector2.ZERO
var sunk: bool = false
var sunk_t: float = 0.0
var clock: float = 0.0      # own clock: gnome arms freeze on pause
var trail: Array = []
var lip_warned: bool = false
var msg: String = ""
var msg_t: float = 0.0
var bot_pull := Vector2.ZERO
var bot_wait: float = 0.0

const FRIC := 300.0
const BED_FRIC := 920.0
const BALL_R := 15.0

func game_config() -> Dictionary:
	return {
		"title": "Garden Gnome Putt",
		"subtitle": "Time the gnomes. Sink the putt.",
		"howto": "Drag back from the ball to aim and set power, then release to putt.\n\nGarden gnomes guard the green, arms sweeping round like windmills. A swinging arm will block and deflect your ball, so time the putt for the gap — the ring under a gnome turns green when its arms clear your line to the cup.\n\nFlowerbeds grab the ball and slow it right down. Bank shots off the hedges to bend around trouble. Play through to hole 9: sink each in as few strokes as you can and beat par for bonus points. Still out at five over par, your ball is picked up and you move on.",
		"hint": "Time the gnome arms, then putt",
		"motif": "gardengnome",
		"has_levels": true,
		"bg_top": Color(0.42, 0.76, 0.98), "bg_bot": Color(0.55, 0.88, 0.55),
		"accent": Color(0.90, 0.28, 0.26), "accent2": Color(0.20, 0.52, 0.85),
		"panel": Color(0.14, 0.40, 0.26, 0.95),
	}

func _green() -> Rect2:
	return Rect2(56, 126, W() - 112, H() - 226)

func reset_game() -> void:
	var _sv := _round_take()
	hole = clampi(level, 1, 9)
	total_strokes = 0
	clock = 0.0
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
	r.seed = 10000 + hole * 887
	tee = Vector2(g.position.x + 118, g.get_center().y + r.randf_range(-112, 112))
	cup = Vector2(g.position.x + g.size.x - 128,
		g.get_center().y + r.randf_range(-128, 128))
	var n_gnomes: int = mini(1 + (hole - 1) / 3, 3)
	par = 2 + mini(n_gnomes, 2)
	strokes = 0
	sunk = false
	lip_warned = false
	ball = tee
	ball_v = Vector2.ZERO
	trail.clear()
	gnomes.clear()
	beds.clear()
	hedges.clear()
	bot_pull = Vector2.ZERO
	bot_wait = 0.0
	var dirv := (cup - tee).normalized()
	var perp := Vector2(-dirv.y, dirv.x)
	for i in n_gnomes:
		var f: float = 0.34 + 0.32 * (float(i) / float(maxi(n_gnomes - 1, 1))) \
			if n_gnomes > 1 else 0.5
		var side: float = 1.0 if i % 2 == 0 else -1.0
		var gp: Vector2 = tee.lerp(cup, f) + perp * side * r.randf_range(54.0, 88.0)
		gp.x = clampf(gp.x, g.position.x + 120, g.position.x + g.size.x - 120)
		gp.y = clampf(gp.y, g.position.y + 96, g.position.y + g.size.y - 96)
		gnomes.append({"p": gp, "phase": r.randf() * TAU,
			"speed": (0.85 + float(hole) * 0.09) * (1.0 if i % 2 == 0 else -1.0),
			"arm": 84.0, "wob": 0.0, "cool": 0.0})
	for i in mini(2 + hole / 4, 4):
		var f2: float = 0.22 + 0.2 * float(i) + r.randf_range(-0.04, 0.04)
		var side2: float = -1.0 if i % 2 == 0 else 1.0
		var bp: Vector2 = tee.lerp(cup, f2) + perp * side2 * r.randf_range(120.0, 175.0)
		bp.x = clampf(bp.x, g.position.x + 110, g.position.x + g.size.x - 110)
		bp.y = clampf(bp.y, g.position.y + 80, g.position.y + g.size.y - 80)
		if bp.distance_to(tee) > 180.0 and bp.distance_to(cup) > 170.0:
			beds.append({"p": bp, "rx": r.randf_range(78, 108),
				"ry": r.randf_range(46, 62), "seed": r.randi() % 997})
	for i in mini(1 + hole / 5, 2):
		var f3: float = 0.26 if i == 0 else 0.74
		var side3: float = 1.0 if i == 0 else -1.0
		var hp: Vector2 = tee.lerp(cup, f3) + perp * side3 * 168.0
		var vertical: bool = r.randf() < 0.65
		var len_h: float = r.randf_range(130, 190)
		var rect := Rect2(hp.x - 15, hp.y - len_h / 2, 30, len_h) if vertical \
			else Rect2(hp.x - len_h / 2, hp.y - 15, len_h, 30)
		rect.position.x = clampf(rect.position.x, g.position.x + 30,
			g.position.x + g.size.x - 30 - rect.size.x)
		rect.position.y = clampf(rect.position.y, g.position.y + 30,
			g.position.y + g.size.y - 30 - rect.size.y)
		if not rect.grow(96).has_point(tee) and not rect.grow(96).has_point(cup):
			hedges.append(rect)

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
	lip_warned = false
	sfx("hit", 0.9)
	buzz(16)
	_rest_ball = ball
	_round_save()

func _gnome_angle(gn: Dictionary, t: float) -> float:
	return float(gn["phase"]) + float(gn["speed"]) * t

func _seg_closest(p: Vector2, a: Vector2, b: Vector2) -> Vector2:
	var ab := b - a
	var tt: float = clampf((p - a).dot(ab) / maxf(ab.length_squared(), 0.001), 0.0, 1.0)
	return a + ab * tt

# One physics step, shared by the live ball and the bot's planning sim.
# Returns [pos, vel, event, gnome_index]; event: "", "bounce", "arm", "body"
func _phys(p: Vector2, v: Vector2, t: float, dt: float) -> Array:
	var prev := p
	p += v * dt
	var fric := FRIC
	for bd in beds:
		var bp: Vector2 = bd["p"]
		var q := Vector2((p.x - bp.x) / float(bd["rx"]), (p.y - bp.y) / float(bd["ry"]))
		if q.length_squared() < 1.0:
			fric = BED_FRIC
	var sp := v.length()
	sp = maxf(0.0, sp - fric * dt)
	v = v.normalized() * sp if sp > 0.0 else Vector2.ZERO
	var event := ""
	var gidx := -1
	var g := _green()
	if p.x < g.position.x + BALL_R:
		p.x = g.position.x + BALL_R
		v.x = absf(v.x) * 0.85
		event = "bounce"
	if p.x > g.position.x + g.size.x - BALL_R:
		p.x = g.position.x + g.size.x - BALL_R
		v.x = -absf(v.x) * 0.85
		event = "bounce"
	if p.y < g.position.y + BALL_R:
		p.y = g.position.y + BALL_R
		v.y = absf(v.y) * 0.85
		event = "bounce"
	if p.y > g.position.y + g.size.y - BALL_R:
		p.y = g.position.y + g.size.y - BALL_R
		v.y = -absf(v.y) * 0.85
		event = "bounce"
	for hr in hedges:
		var rect: Rect2 = hr
		if rect.grow(BALL_R).has_point(p):
			if prev.x + BALL_R <= rect.position.x \
					or prev.x - BALL_R >= rect.position.x + rect.size.x:
				v.x = -v.x * 0.85
				p.x = prev.x
			else:
				v.y = -v.y * 0.85
				p.y = prev.y
			event = "bounce"
	for i in gnomes.size():
		var gn: Dictionary = gnomes[i]
		var gp: Vector2 = gn["p"]
		# body: solid round gnome
		var bd2 := p.distance_to(gp)
		if bd2 < 30.0 + BALL_R and bd2 > 0.01:
			var n := (p - gp) / bd2
			p = gp + n * (30.0 + BALL_R)
			if v.dot(n) < 0.0:
				v = (v - 2.0 * v.dot(n) * n) * 0.80
			event = "body"
			gidx = i
		# swinging arms: rotating capsule through the pivot
		var ang := _gnome_angle(gn, t)
		var adir := Vector2(cos(ang), sin(ang))
		var arm_len: float = float(gn["arm"])
		var closest := _seg_closest(p, gp - adir * arm_len, gp + adir * arm_len)
		var ad := p.distance_to(closest)
		if ad < BALL_R + 11.0 and ad > 0.01:
			var n2 := (p - closest) / ad
			p = closest + n2 * (BALL_R + 11.0)
			if v.dot(n2) < 0.0:
				v = (v - 2.0 * v.dot(n2) * n2) * 0.82
			var rvec := closest - gp
			var surface := Vector2(-rvec.y, rvec.x) * float(gn["speed"])
			v += surface * 0.38
			if v.length() > 1150.0:
				v = v.normalized() * 1150.0
			event = "arm"
			gidx = i
	return [p, v, event, gidx]

func tick_game(delta: float) -> void:
	clock += delta
	msg_t = maxf(0.0, msg_t - delta)
	for gn in gnomes:
		gn["wob"] = maxf(0.0, float(gn["wob"]) - delta * 2.2)
		gn["cool"] = maxf(0.0, float(gn["cool"]) - delta)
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
		var res := _phys(ball, ball_v, clock, delta / float(steps))
		ball = res[0]
		ball_v = res[1]
		var event: String = res[2]
		var gidx: int = res[3]
		if event == "bounce":
			sfx("bounce", 0.95)
		elif (event == "arm" or event == "body") and gidx >= 0:
			if float(gnomes[gidx]["cool"]) <= 0.0:
				gnomes[gidx]["cool"] = 0.22
				gnomes[gidx]["wob"] = 1.0
				sfx("bounce", 1.25)
				buzz(24)
				burst(ball, Color(1.0, 0.85, 0.45), 8, 170.0)
				if msg_t <= 0.0:
					msg = "The gnome bats it away!"
					msg_t = 1.3
		trail.append(ball)
		if trail.size() > 26:
			trail.pop_front()
		if ball.distance_to(cup) < 24.0:
			if ball_v.length() < 520.0:
				_sink()
				return
			elif not lip_warned:
				lip_warned = true
				msg = "Too hot — it lips out!"
				msg_t = 1.4
		if ball_v.length() <= 6.0:
			ball_v = Vector2.ZERO
			trail.clear()
			_rest_ball = ball
			_check_stroke_limit()
			return

func _check_stroke_limit() -> void:
	if strokes >= par + 5 and not sunk:
		msg = "Picked up after %d strokes" % strokes
		msg_t = 1.8
		total_strokes += strokes
		add_score(40, cup + Vector2(0, 70), Color.WHITE)
		sunk = true
		sunk_t = 1.5
	_round_save()

func _sink() -> void:
	sunk = true
	sunk_t = 1.7
	ball = cup
	ball_v = Vector2.ZERO
	trail.clear()
	total_strokes += strokes
	var diff: int = par - strokes
	var label := "Par"
	var pts := 300
	if strokes == 1:
		label = "★★ HOLE IN ONE!"
		pts = 1000
	elif diff >= 2:
		label = "★ Eagle!"
		pts = 800
	elif diff == 1:
		label = "✓ Birdie!"
		pts = 600
	elif diff == -1:
		label = "Bogey"
		pts = 180
	elif diff <= -2:
		label = "Double bogey+"
		pts = 90
	add_score(pts, cup + Vector2(0, 70), accent())
	msg = "%s  Hole %d in %d (par %d)" % [label, hole, strokes, par]
	msg_t = 1.9
	burst(cup, Color(1.0, 0.88, 0.40), 30, 320.0)
	sfx("success", 1.05)
	buzz(40)
	_round_save()

func _next_hole() -> void:
	if hole >= 9:
		_round_finish()
		game_over(true, "Round complete: %d strokes over %d holes." \
				% [total_strokes, 10 - _round_start])
		return
	hole += 1
	level = hole
	_setup_hole()
	_rest_ball = ball
	_round_save()

func hud_text() -> String:
	return "Hole %d/9 • Par %d" % [hole, par]

func _gate_open(gn: Dictionary) -> bool:
	# green ring when the swinging arms clear the ball-to-cup line
	var gp: Vector2 = gn["p"]
	if (gp - ball).dot(cup - ball) <= 0.0:
		return true
	var ang := _gnome_angle(gn, clock)
	var adir := Vector2(cos(ang), sin(ang))
	var arm_len: float = float(gn["arm"])
	var best := 1e9
	for k in 9:
		var ap: Vector2 = gp + adir * lerpf(-arm_len, arm_len, float(k) / 8.0)
		best = minf(best, ap.distance_to(_seg_closest(ap, ball, cup)))
	return best > 48.0

func _draw_gnome(c: Control, gn: Dictionary) -> void:
	var gp: Vector2 = gn["p"]
	var wob: float = float(gn["wob"])
	var lean: float = sin(clock * 26.0) * wob * 5.0
	var base := gp + Vector2(lean, 44)
	# gate ring under the gnome
	var open_gate := _gate_open(gn)
	var ring_pts := PackedVector2Array()
	for k in 33:
		var a: float = float(k) / 32.0 * TAU
		ring_pts.append(base + Vector2(cos(a) * 56.0, sin(a) * 17.0))
	c.draw_polyline(ring_pts, Color(0.30, 0.95, 0.45, 0.95) if open_gate \
		else Color(0.95, 0.35, 0.30, 0.80), 5.0, true)
	# shadow + boots
	c.draw_circle(base + Vector2(0, 4), 30.0, Color(0, 0, 0, 0.16))
	rrect(c, Rect2(base + Vector2(-30, -8), Vector2(26, 14)), 6, Color(0.30, 0.19, 0.12))
	rrect(c, Rect2(base + Vector2(5, -8), Vector2(26, 14)), 6, Color(0.30, 0.19, 0.12))
	# coat body
	var body_pts := PackedVector2Array()
	for k in 26:
		var a2: float = float(k) / 26.0 * TAU
		body_pts.append(gp + Vector2(lean + cos(a2) * 33.0, 14.0 + sin(a2) * 36.0))
	c.draw_polygon(body_pts, PackedColorArray([accent2()]))
	c.draw_rect(Rect2(gp + Vector2(lean - 31, 24), Vector2(62, 11)), Color(0.32, 0.20, 0.12))
	rrect(c, Rect2(gp + Vector2(lean - 9, 22), Vector2(18, 15)), 3,
		Color(1.0, 0.80, 0.30), Color(0.55, 0.38, 0.12), 3)
	# face + beard + nose
	c.draw_circle(gp + Vector2(lean, -26), 24.0, Color(0.98, 0.80, 0.64))
	var beard := PackedVector2Array([gp + Vector2(lean - 25, -22), gp + Vector2(lean + 25, -22),
		gp + Vector2(lean + 15, 20), gp + Vector2(lean, 34), gp + Vector2(lean - 15, 20)])
	c.draw_polygon(beard, PackedColorArray([Color(0.96, 0.96, 0.98)]))
	c.draw_circle(gp + Vector2(lean, -20), 10.0, Color(0.98, 0.72, 0.56))
	c.draw_circle(gp + Vector2(lean - 11, -34), 4.0, Color(0.14, 0.12, 0.16))
	c.draw_circle(gp + Vector2(lean + 11, -34), 4.0, Color(0.14, 0.12, 0.16))
	c.draw_circle(gp + Vector2(lean - 19, -26), 6.0, Color(1.0, 0.62, 0.58, 0.75))
	c.draw_circle(gp + Vector2(lean + 19, -26), 6.0, Color(1.0, 0.62, 0.58, 0.75))
	# pointy hat
	var tip := gp + Vector2(lean + 13.0 + lean * 0.8, -108)
	c.draw_polygon(PackedVector2Array([gp + Vector2(lean - 30, -44),
		gp + Vector2(lean + 30, -44), tip]), PackedColorArray([accent()]))
	c.draw_polygon(PackedVector2Array([gp + Vector2(lean - 30, -44),
		gp + Vector2(lean + 2, -44), tip]), PackedColorArray([accent().lightened(0.22)]))
	rrect(c, Rect2(gp + Vector2(lean - 33, -50), Vector2(66, 13)), 6, accent().darkened(0.18))
	c.draw_circle(tip, 8.0, Color(1.0, 0.85, 0.35))
	# swinging arms over everything: the moving gate itself
	var ang := _gnome_angle(gn, clock)
	var adir := Vector2(cos(ang), sin(ang))
	var arm_len: float = float(gn["arm"])
	var pivot := gp + Vector2(lean, 2)
	for sgn in [-1.0, 1.0]:
		var hand: Vector2 = gp + adir * arm_len * sgn
		c.draw_line(pivot, hand, accent2().darkened(0.12), 17.0, true)
		c.draw_line(pivot, hand, accent2().lightened(0.15), 9.0, true)
		c.draw_circle(hand, 14.0, Color(0.98, 0.80, 0.64))
		c.draw_circle(hand + adir * sgn * 6.0, 6.0, Color(0.98, 0.72, 0.56))
	c.draw_circle(pivot, 10.0, Color(1.0, 0.80, 0.30))

func draw_game(c: Control) -> void:
	var g := _green()
	# sky dressing: clouds and a picket fence (HUD owns the corners)
	for i in 4:
		var cx: float = 330.0 + float(i) * 270.0 + sin(clock * 0.24 + float(i) * 1.7) * 16.0
		c.draw_circle(Vector2(cx, 66), 30, Color(1, 1, 1, 0.92))
		c.draw_circle(Vector2(cx + 34, 76), 23, Color(1, 1, 1, 0.92))
		c.draw_circle(Vector2(cx - 34, 78), 21, Color(1, 1, 1, 0.92))
	for x in range(26, int(W()) - 10, 52):
		rrect(c, Rect2(x, 92, 30, 44), 6, Color(0.97, 0.95, 0.90), Color(0.78, 0.74, 0.66), 2)
	c.draw_rect(Rect2(0, 112, W(), 9), Color(0.88, 0.84, 0.76))
	# green with mow stripes
	rrect(c, g.grow(14), 34, Color(0.30, 0.68, 0.34), Color(0.52, 0.36, 0.20), 8)
	var stripe_w: float = g.size.x / 10.0
	for i in 10:
		if i % 2 == 0:
			c.draw_rect(Rect2(g.position.x + float(i) * stripe_w, g.position.y,
				stripe_w, g.size.y), Color(1, 1, 1, 0.07))
	# flowerbeds
	for bd in beds:
		var bp: Vector2 = bd["p"]
		var pts := PackedVector2Array()
		for k in 30:
			var a: float = float(k) / 30.0 * TAU
			pts.append(bp + Vector2(cos(a) * float(bd["rx"]), sin(a) * float(bd["ry"])))
		c.draw_polygon(pts, PackedColorArray([Color(0.42, 0.28, 0.17)]))
		var pts2 := PackedVector2Array()
		for k in 30:
			var a2: float = float(k) / 30.0 * TAU
			pts2.append(bp + Vector2(cos(a2) * float(bd["rx"]) * 0.86,
				sin(a2) * float(bd["ry"]) * 0.82))
		c.draw_polygon(pts2, PackedColorArray([Color(0.50, 0.34, 0.21)]))
		var cols: Array = [Color(1.0, 0.45, 0.62), Color(1.0, 0.82, 0.30),
			Color(0.72, 0.55, 1.0), Color(1.0, 0.55, 0.35)]
		for k in 14:
			var fx: float = sin(float(int(bd["seed"]) + k * 37) * 1.37) * float(bd["rx"]) * 0.72
			var fy: float = cos(float(int(bd["seed"]) + k * 53) * 1.91) * float(bd["ry"]) * 0.66
			var fp := bp + Vector2(fx, fy)
			c.draw_circle(fp + Vector2(0, 5), 7.0, Color(0.22, 0.58, 0.28))
			for petal in 5:
				var pa: float = float(petal) / 5.0 * TAU
				c.draw_circle(fp + Vector2(cos(pa) * 5.5, sin(pa) * 5.5),
					4.4, cols[k % 4])
			c.draw_circle(fp, 3.2, Color(1.0, 0.92, 0.55))
	# hedges
	for hr in hedges:
		var rect: Rect2 = hr
		rrect(c, rect, 15, Color(0.16, 0.48, 0.24), Color(0.10, 0.34, 0.16), 4)
		var horiz: bool = rect.size.x > rect.size.y
		var n: int = int((rect.size.x if horiz else rect.size.y) / 34.0)
		for i in range(n + 1):
			var lp: Vector2 = rect.position + (Vector2(float(i) * 34.0, 15) if horiz \
				else Vector2(15, float(i) * 34.0))
			c.draw_circle(lp, 13.0, Color(0.22, 0.58, 0.30))
			c.draw_circle(lp + Vector2(-4, -4), 6.0, Color(0.34, 0.72, 0.38))
	# tee markers, cup and flag
	c.draw_circle(tee + Vector2(0, -34), 9, accent2())
	c.draw_circle(tee + Vector2(0, 34), 9, accent2())
	c.draw_circle(cup, 23, Color(0.10, 0.24, 0.14))
	c.draw_arc(cup, 23, 0, TAU, 30, Color(1, 1, 1, 0.85), 3.0, true)
	var wave := sin(clock * 5.0) * 5.0
	c.draw_line(cup, cup + Vector2(0, -104), Color(1, 1, 1), 5.0, true)
	c.draw_polygon(PackedVector2Array([cup + Vector2(0, -104),
		cup + Vector2(58, -90 + wave), cup + Vector2(0, -74)]),
		PackedColorArray([accent()]))
	dtext(c, str(hole), cup + Vector2(24, -90), 26, Color.WHITE)
	# aim guide + power bar
	if aiming and ball_v.length() <= 4.0 and not sunk:
		var pull := aim_from - aim_to
		if pull.length() > 16.0:
			var dirv := pull.normalized()
			var power := clampf(pull.length() * 4.6, 120.0, 1150.0)
			var reach: float = power * power / (2.0 * FRIC)
			var dots: int = int(clampf(reach / 46.0, 3, 22))
			for i in range(1, dots + 1):
				var q: Vector2 = ball + dirv * float(i) * 46.0
				if not g.grow(10).has_point(q):
					break
				c.draw_circle(q, 6.5 - float(i) * 0.18, Color(1, 1, 1, 0.80 - float(i) * 0.03))
			rrect(c, Rect2(ball.x - 95, ball.y + 44, 190, 20), 10, Color(0, 0, 0, 0.42))
			rrect(c, Rect2(ball.x - 91, ball.y + 48, 182.0 * power / 1150.0, 12), 6,
				Color(0.45, 0.95, 0.50) if power < 700 else Color(1.0, 0.55, 0.40))
	# trail + ball
	for i in trail.size():
		c.draw_circle(trail[i], 4.0 + float(i) * 0.28, Color(1, 1, 1, 0.10 + float(i) * 0.012))
	if not sunk:
		c.draw_circle(ball + Vector2(3, 5), BALL_R, Color(0, 0, 0, 0.25))
		c.draw_circle(ball, BALL_R, Color.WHITE)
		c.draw_circle(ball + Vector2(-5, -5), 5, Color(0.88, 0.90, 0.94))
		c.draw_circle(ball + Vector2(5, 4), 3.4, Color(0.88, 0.90, 0.94))
	# gnomes last so their arms sweep over the ball's line
	for gn in gnomes:
		_draw_gnome(c, gn)
	# status / message pill (backing) + strokes pill
	if msg_t > 0.0 and msg != "":
		rrect(c, Rect2(W() / 2 - 350, 138, 700, 60), 30, Color(0, 0, 0, 0.48))
		dtext(c, msg, Vector2(W() / 2, 169), 34, Color(1.0, 0.96, 0.84))
	elif ball_v.length() <= 4.0 and not sunk:
		var all_open := true
		for gn in gnomes:
			if not _gate_open(gn):
				all_open = false
		rrect(c, Rect2(W() / 2 - 240, 138, 480, 56), 28, Color(0, 0, 0, 0.42))
		dtext(c, "● Gate open — putt!" if all_open else "● Wait for the arms…",
			Vector2(W() / 2, 167), 32, Color(0.45, 1.0, 0.55) if all_open else Color(1.0, 0.45, 0.42))
	rrect(c, Rect2(34, H() - 72, 210, 52), 26, Color(0, 0, 0, 0.42))
	dtext(c, "Strokes %d" % strokes, Vector2(139, H() - 45), 30, Color(1, 1, 1))

func _sim_putt(pull: Vector2, delay: float) -> float:
	# bot planning: roll the shared physics forward from a future launch
	# time; cost = final distance to cup (sunk is a huge win), plus small
	# penalties for waiting and for clipping a gnome's arms
	var power := clampf(pull.length() * 4.6, 120.0, 1150.0)
	var p := ball
	var v: Vector2 = pull.normalized() * power
	var hits := 0
	var dt := 1.0 / 60.0
	for step in 330:
		var res := _phys(p, v, clock + delay + float(step) * dt, dt)
		p = res[0]
		v = res[1]
		if res[2] == "arm" or res[2] == "body":
			hits += 1
		if p.distance_to(cup) < 24.0 and v.length() < 520.0:
			return -1000.0 + delay * 12.0 + float(hits) * 30.0
		if v.length() <= 6.0:
			break
	return p.distance_to(cup) + delay * 16.0 + float(hits) * 26.0

func selftest_step(_i: int) -> void:
	if ball_v.length() > 4.0 or sunk or aiming:
		return
	if bot_pull == Vector2.ZERO:
		# plan once per stop: search launch delay (timing the arms),
		# aim offset and power against the real physics
		var d := ball.distance_to(cup)
		var base_power := clampf(sqrt(2.0 * FRIC * d) * 1.05, 175.0, 1080.0)
		var base_dir := (cup - ball).normalized()
		var best_cost := 1e12
		var delay := 0.0
		while delay <= 2.41:
			var off := -0.12
			while off <= 0.121:
				for factor in [0.95, 1.05, 1.15]:
					var pull: Vector2 = base_dir.rotated(off) \
						* (base_power * float(factor) / 4.6)
					var cost := _sim_putt(pull, delay)
					if cost < best_cost:
						best_cost = cost
						bot_pull = pull
						bot_wait = delay
				off += 0.04
			delay += 0.16
	if bot_wait > 0.001:
		bot_wait -= 1.0 / 30.0
		if bot_wait > 0.001:
			return
	var pull := bot_pull
	bot_pull = Vector2.ZERO
	bot_wait = 0.0
	press(ball)
	drag(ball - pull, Vector2.ZERO)
	release(ball - pull)

# Menu motif (extracted verbatim from core draw_menu_art, "gardengnome" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	# gnome gatekeeper centre stage, arms sweeping; ball and
	# dotted putt line run through to the cup and flag
	var gg_sun := center + Vector2(-132, -104)
	c.draw_circle(gg_sun, 52.0, Color(1.0, 0.88, 0.45, 0.28))
	c.draw_circle(gg_sun, 36.0, Color(1.0, 0.88, 0.45))
	for gg_k in 3:
		var gg_cx: float = -30.0 + float(gg_k) * 96.0 \
			+ sin(time_alive * 0.3 + float(gg_k) * 1.9) * 10.0
		c.draw_circle(center + Vector2(gg_cx, -116), 24.0, Color(1, 1, 1, 0.92))
		c.draw_circle(center + Vector2(gg_cx + 26, -108), 18.0, Color(1, 1, 1, 0.92))
		c.draw_circle(center + Vector2(gg_cx - 26, -106), 16.0, Color(1, 1, 1, 0.92))
	# picket fence behind the green
	for gg_k in 8:
		var gg_fx: float = -154.0 + float(gg_k) * 44.0
		rrect(c, Rect2(center + Vector2(gg_fx, -66), Vector2(26, 40)), 6,
			Color(0.97, 0.95, 0.90), Color(0.78, 0.74, 0.66), 2)
	c.draw_rect(Rect2(center + Vector2(-168, -48), Vector2(336, 8)),
		Color(0.88, 0.84, 0.76))
	# green with mow stripes
	rrect(c, Rect2(center + Vector2(-168, -24), Vector2(336, 168)), 30,
		Color(0.30, 0.68, 0.34), Color(0.52, 0.36, 0.20), 7)
	for gg_k in 6:
		if gg_k % 2 == 0:
			c.draw_rect(Rect2(center + Vector2(-168.0 + float(gg_k) * 56.0, -24),
				Vector2(56, 168)), Color(1, 1, 1, 0.07))
	# flowerbed, lower left
	var gg_bed := center + Vector2(-104, 104)
	var gg_bed_pts := PackedVector2Array()
	for gg_k in 26:
		var gg_a: float = float(gg_k) / 26.0 * TAU
		gg_bed_pts.append(gg_bed + Vector2(cos(gg_a) * 62.0, sin(gg_a) * 30.0))
	c.draw_polygon(gg_bed_pts, PackedColorArray([Color(0.46, 0.31, 0.19)]))
	for gg_k in 10:
		var gg_fxp: float = sin(float(gg_k * 37) * 1.37) * 46.0
		var gg_fyp: float = cos(float(gg_k * 53) * 1.91) * 18.0
		var gg_fc: Color = [Color(1.0, 0.45, 0.62), Color(1.0, 0.82, 0.30),
			Color(0.72, 0.55, 1.0)][gg_k % 3]
		c.draw_circle(gg_bed + Vector2(gg_fxp, gg_fyp + 4), 7.0, Color(0.22, 0.58, 0.28))
		c.draw_circle(gg_bed + Vector2(gg_fxp, gg_fyp), 5.5, gg_fc)
		c.draw_circle(gg_bed + Vector2(gg_fxp, gg_fyp), 2.4, Color(1.0, 0.92, 0.55))
	# hedge block, upper right
	rrect(c, Rect2(center + Vector2(96, -14), Vector2(58, 30)), 14,
		Color(0.16, 0.48, 0.24), Color(0.10, 0.34, 0.16), 4)
	for gg_k in 3:
		var gg_lx: float = 108.0 + float(gg_k) * 20.0
		c.draw_circle(center + Vector2(gg_lx, 1), 12.0, Color(0.22, 0.58, 0.30))
		c.draw_circle(center + Vector2(gg_lx - 4, -3), 5.5, Color(0.34, 0.72, 0.38))
	# dotted putt line from ball to cup, threading the gate
	var gg_ball := center + Vector2(-138, 44)
	var gg_cup := center + Vector2(128, 88)
	for gg_k in range(1, 11):
		var gg_t: float = float(gg_k) / 11.0
		var gg_dp: Vector2 = gg_ball.lerp(gg_cup, gg_t)
		c.draw_circle(gg_dp, 5.0 - gg_t * 1.6, Color(1, 1, 1, 0.85 - gg_t * 0.35))
	# cup and flag
	c.draw_circle(gg_cup, 20.0, Color(0.10, 0.24, 0.14)); c.draw_arc(gg_cup, 20.0, 0, TAU, 28, Color(1, 1, 1, 0.85), 3.0, true)
	var gg_wave: float = sin(time_alive * 5.0) * 4.0
	c.draw_line(gg_cup, gg_cup + Vector2(0, -92), Color(1, 1, 1), 5.0, true)
	c.draw_polygon(PackedVector2Array([gg_cup + Vector2(0, -92),
		gg_cup + Vector2(52, -79 + gg_wave), gg_cup + Vector2(0, -65)]),
		PackedColorArray([accent()]))
	# the gnome gatekeeper
	var gg_p := center + Vector2(-6, 34)
	var gg_base := gg_p + Vector2(0, 58)
	var gg_ring := PackedVector2Array()
	for gg_k in 33:
		var gg_a2: float = float(gg_k) / 32.0 * TAU
		gg_ring.append(gg_base + Vector2(cos(gg_a2) * 66.0, sin(gg_a2) * 19.0))
	c.draw_polyline(gg_ring, Color(0.30, 0.95, 0.45, 0.95), 6.0, true)
	c.draw_circle(gg_base + Vector2(0, 4), 34.0, Color(0, 0, 0, 0.16))
	rrect(c, Rect2(gg_base + Vector2(-36, -9), Vector2(31, 16)), 7, Color(0.30, 0.19, 0.12))
	rrect(c, Rect2(gg_base + Vector2(6, -9), Vector2(31, 16)), 7, Color(0.30, 0.19, 0.12))
	var gg_body := PackedVector2Array()
	for gg_k in 26:
		var gg_a3: float = float(gg_k) / 26.0 * TAU
		gg_body.append(gg_p + Vector2(cos(gg_a3) * 40.0, 18.0 + sin(gg_a3) * 43.0))
	c.draw_polygon(gg_body, PackedColorArray([accent2()]))
	c.draw_rect(Rect2(gg_p + Vector2(-38, 30), Vector2(76, 13)), Color(0.32, 0.20, 0.12))
	rrect(c, Rect2(gg_p + Vector2(-11, 28), Vector2(22, 18)), 4,
		Color(1.0, 0.80, 0.30), Color(0.55, 0.38, 0.12), 3)
	c.draw_circle(gg_p + Vector2(0, -32), 29.0, Color(0.98, 0.80, 0.64))
	c.draw_polygon(PackedVector2Array([gg_p + Vector2(-30, -27), gg_p + Vector2(30, -27),
		gg_p + Vector2(18, 24), gg_p + Vector2(0, 41), gg_p + Vector2(-18, 24)]),
		PackedColorArray([Color(0.96, 0.96, 0.98)]))
	c.draw_circle(gg_p + Vector2(0, -24), 12.0, Color(0.98, 0.72, 0.56))
	c.draw_circle(gg_p + Vector2(-13, -41), 4.8, Color(0.14, 0.12, 0.16)); c.draw_circle(gg_p + Vector2(13, -41), 4.8, Color(0.14, 0.12, 0.16))
	c.draw_circle(gg_p + Vector2(-23, -31), 7.0, Color(1.0, 0.62, 0.58, 0.75)); c.draw_circle(gg_p + Vector2(23, -31), 7.0, Color(1.0, 0.62, 0.58, 0.75))
	var gg_tip := gg_p + Vector2(16, -132)
	c.draw_polygon(PackedVector2Array([gg_p + Vector2(-37, -53),
		gg_p + Vector2(37, -53), gg_tip]), PackedColorArray([accent()]))
	c.draw_polygon(PackedVector2Array([gg_p + Vector2(-37, -53),
		gg_p + Vector2(2, -53), gg_tip]), PackedColorArray([accent().lightened(0.22)]))
	rrect(c, Rect2(gg_p + Vector2(-40, -60), Vector2(80, 15)), 7, accent().darkened(0.18))
	c.draw_circle(gg_tip, 9.5, Color(1.0, 0.85, 0.35))
	# sweeping arms: the moving gate
	var gg_ang: float = time_alive * 1.15 + 0.6
	var gg_dir := Vector2(cos(gg_ang), sin(gg_ang))
	var gg_pivot := gg_p + Vector2(0, 4)
	for gg_sgn in [-1.0, 1.0]:
		var gg_hand: Vector2 = gg_p + gg_dir * 102.0 * gg_sgn
		c.draw_line(gg_pivot, gg_hand, accent2().darkened(0.12), 20.0, true)
		c.draw_line(gg_pivot, gg_hand, accent2().lightened(0.15), 11.0, true)
		c.draw_circle(gg_hand, 16.0, Color(0.98, 0.80, 0.64))
		c.draw_circle(gg_hand + gg_dir * gg_sgn * 7.0, 7.0, Color(0.98, 0.72, 0.56))
	c.draw_circle(gg_pivot, 12.0, Color(1.0, 0.80, 0.30))
	# ball waiting for its moment
	c.draw_circle(gg_ball + Vector2(3, 5), 16.0, Color(0, 0, 0, 0.25))
	c.draw_circle(gg_ball, 16.0, Color.WHITE)
	c.draw_circle(gg_ball + Vector2(-5, -5), 5.5, Color(0.88, 0.90, 0.94)); c.draw_circle(gg_ball + Vector2(6, 4), 3.8, Color(0.88, 0.90, 0.94))
