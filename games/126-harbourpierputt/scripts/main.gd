# Harbour Pier Putt — mini golf along a wooden pier over the harbour.
# Missing planks leave gaps in the deck: roll into one and the ball
# splashes into the water for a penalty stroke. Every few seconds the
# tide washes over one third of the pier — the wet planks turn slippery
# and the ball barely slows until they dry, so time putts around the
# wash or use the slick section to reach a far cup. 9 holes, beat par.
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
	var tpar := _round_int(cf, "total_par", 0, 54)
	var clk := _round_float(cf, "clock", 0.0, 100000.0)
	if start == -9999 or hole_v == -9999 or stk == -9999 or tot == -9999 or scr == -9999 or snk == -9999 or bx == -99999.0 or by == -99999.0 or tpar == -9999 or clk == -99999.0 or start > hole_v:
		return {}
	return {"start": start, "hole": hole_v, "strokes": stk, "total": tot, "score": scr, "sunk": snk, "ball": Vector2(bx, by), "total_par": tpar, "clock": clk}

func _round_save() -> void:
	if not _round_active:
		return
	var at_rest := ball_v.length() <= 0.0 and not (splash_t > 0.0)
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
	total_par = int(sv["total_par"])
	clock = float(sv["clock"])
	last_shot = ball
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
var last_shot := Vector2.ZERO
var cup := Vector2.ZERO
var tee := Vector2.ZERO
var gaps: Array = []        # Rect2 missing-plank holes in the deck
var crates: Array = []      # Rect2 bank obstacles
var barrels: Array = []     # {p: Vector2, r: float}
var posts: Array = []       # mooring posts {p, r} (visual + solid)
var strokes: int = 0
var total_strokes: int = 0
var total_par: int = 0
var par: int = 3
var aiming: bool = false
var aim_from := Vector2.ZERO
var aim_to := Vector2.ZERO
var sunk: bool = false
var sunk_t: float = 0.0
var splash_t: float = 0.0   # ball is in the water, waiting to be fished out
var clock: float = 0.0      # own clock: tide and waves freeze on pause
var tide_order: Array = [1, 0, 2]
var trail: Array = []
var lip_warned: bool = false
var msg: String = ""
var msg_t: float = 0.0
var bot_pull := Vector2.ZERO
var bot_wait: float = 0.0

const FRIC := 330.0
const WET_FRIC := 62.0
const DRYING_FRIC := 175.0
const BALL_R := 15.0
const TIDE_CYCLE := 11.0

func game_config() -> Dictionary:
	return {
		"title": "Harbour Pier Putt",
		"subtitle": "Mind the gaps. Ride the tide.",
		"howto": "Drag back from the ball to aim and set power, then release to putt along the pier.\n\nMissing planks leave gaps in the deck — roll into one and your ball splashes into the harbour, costing a penalty stroke before it is fished back to where you played from. Bank shots off crates, barrels and mooring posts.\n\nEvery few seconds the tide washes over one third of the pier. Wet planks are slippery and the ball barely slows until they dry, so watch the warning foam: wait for dry boards, or use the slick section to reach a far cup. Play through to hole 9 — finish at or under the par allowance (six over par in total) to win. Still out at five over par on a hole, your ball is picked up and you move on.",
		"hint": "Mind gaps and the tide wash",
		"motif": "harbourpier",
		"has_levels": true,
		"bg_top": Color(0.10, 0.42, 0.62), "bg_bot": Color(0.05, 0.26, 0.45),
		"accent": Color(0.96, 0.45, 0.30), "accent2": Color(1.0, 0.80, 0.35),
		"panel": Color(0.08, 0.24, 0.36, 0.95),
	}

func _deck() -> Rect2:
	return Rect2(56, 148, W() - 112, H() - 248)

func reset_game() -> void:
	var _sv := _round_take()
	hole = clampi(level, 1, 9)
	total_strokes = 0
	total_par = 0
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
	var d := _deck()
	var r := RandomNumberGenerator.new()
	r.seed = 12600 + hole * 941
	tee = Vector2(d.position.x + 116, d.get_center().y + r.randf_range(-118, 118))
	cup = Vector2(d.position.x + d.size.x - 126,
		d.get_center().y + r.randf_range(-132, 132))
	par = 3 + (1 if hole >= 6 else 0)
	strokes = 0
	sunk = false
	splash_t = 0.0
	lip_warned = false
	ball = tee
	ball_v = Vector2.ZERO
	last_shot = tee
	trail.clear()
	gaps.clear()
	crates.clear()
	barrels.clear()
	posts.clear()
	bot_pull = Vector2.ZERO
	bot_wait = 0.0
	var orders: Array = [[1, 0, 2], [2, 1, 0], [0, 2, 1]]
	tide_order = orders[hole % 3]
	var dirv := (cup - tee).normalized()
	var perp := Vector2(-dirv.y, dirv.x)
	# missing-plank gaps: long slots offset from the direct line so a
	# straight putt can thread past, a careless one splashes
	var n_gaps: int = mini(3 + hole / 3, 5)
	for i in n_gaps:
		var f: float = 0.20 + 0.62 * (float(i) / float(maxi(n_gaps - 1, 1)))
		var side: float = 1.0 if i % 2 == 0 else -1.0
		var gp: Vector2 = tee.lerp(cup, f) + perp * side * r.randf_range(86.0, 150.0)
		var gw: float = r.randf_range(104.0, 148.0)
		var rect := Rect2(gp.x - gw / 2, gp.y - 19, gw, 38)
		rect.position.x = clampf(rect.position.x, d.position.x + 36,
			d.position.x + d.size.x - 36 - rect.size.x)
		rect.position.y = clampf(rect.position.y, d.position.y + 30,
			d.position.y + d.size.y - 30 - rect.size.y)
		if not rect.grow(120).has_point(tee) and not rect.grow(120).has_point(cup):
			gaps.append(rect)
	for i in mini(2 + hole / 4, 3):
		var f2: float = 0.30 + 0.24 * float(i)
		var side2: float = -1.0 if i % 2 == 0 else 1.0
		var cp: Vector2 = tee.lerp(cup, f2) + perp * side2 * r.randf_range(118.0, 168.0)
		var crect := Rect2(cp.x - 33, cp.y - 33, 66, 66)
		crect.position.x = clampf(crect.position.x, d.position.x + 40,
			d.position.x + d.size.x - 40 - 66)
		crect.position.y = clampf(crect.position.y, d.position.y + 40,
			d.position.y + d.size.y - 40 - 66)
		if not crect.grow(110).has_point(tee) and not crect.grow(110).has_point(cup):
			crates.append(crect)
	for i in 2:
		var f3: float = 0.42 if i == 0 else 0.68
		var side3: float = 1.0 if i == 0 else -1.0
		var bp: Vector2 = tee.lerp(cup, f3) + perp * side3 * r.randf_range(96.0, 142.0)
		bp.x = clampf(bp.x, d.position.x + 70, d.position.x + d.size.x - 70)
		bp.y = clampf(bp.y, d.position.y + 64, d.position.y + d.size.y - 64)
		if bp.distance_to(tee) > 190.0 and bp.distance_to(cup) > 180.0:
			barrels.append({"p": bp, "r": 31.0})
	for i in 4:
		var px: float = d.position.x + 90.0 + float(i) * (d.size.x - 180.0) / 3.0
		var py: float = d.position.y + 26.0 if i % 2 == 0 \
			else d.position.y + d.size.y - 26.0
		posts.append({"p": Vector2(px, py), "r": 17.0})

func press(pos: Vector2) -> void:
	if ball_v.length() > 4.0 or sunk or splash_t > 0.0:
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
	last_shot = ball
	ball_v = pull.normalized() * power
	strokes += 1
	lip_warned = false
	sfx("hit", 0.9)
	buzz(16)
	_rest_ball = ball
	_round_save()

func _tide_at(t: float) -> Array:
	# [section 0/1/2, phase] phase: 0 dry, 1 warning foam, 2 slippery,
	# 3 drying. Pure function of time so the bot can plan around it.
	var tt: float = t + float(hole) * 2.3
	var cycle: int = int(floor(tt / TIDE_CYCLE))
	var phase_t: float = fmod(tt, TIDE_CYCLE)
	var section: int = int(tide_order[cycle % 3])
	var phase := 0
	if phase_t >= 4.6 and phase_t < 6.1:
		phase = 1
	elif phase_t >= 6.1 and phase_t < 10.1:
		phase = 2
	elif phase_t >= 10.1:
		phase = 3
	return [section, phase]

func _section_rect(section: int) -> Rect2:
	var d := _deck()
	var w3: float = d.size.x / 3.0
	return Rect2(d.position.x + w3 * float(section), d.position.y, w3, d.size.y)

func _fric_at(p: Vector2, t: float) -> float:
	var tide := _tide_at(t)
	if _section_rect(int(tide[0])).has_point(p):
		if int(tide[1]) == 2:
			return WET_FRIC
		if int(tide[1]) == 3:
			return DRYING_FRIC
	return FRIC

# One physics step, shared by the live ball and the bot's planning sim.
# Returns [pos, vel, event]; event: "", "bounce" or "gap".
func _phys(p: Vector2, v: Vector2, t: float, dt: float) -> Array:
	var prev := p
	p += v * dt
	var sp := v.length()
	sp = maxf(0.0, sp - _fric_at(p, t) * dt)
	v = v.normalized() * sp if sp > 0.0 else Vector2.ZERO
	var event := ""
	var d := _deck()
	if p.x < d.position.x + BALL_R:
		p.x = d.position.x + BALL_R
		v.x = absf(v.x) * 0.82
		event = "bounce"
	if p.x > d.position.x + d.size.x - BALL_R:
		p.x = d.position.x + d.size.x - BALL_R
		v.x = -absf(v.x) * 0.82
		event = "bounce"
	if p.y < d.position.y + BALL_R:
		p.y = d.position.y + BALL_R
		v.y = absf(v.y) * 0.82
		event = "bounce"
	if p.y > d.position.y + d.size.y - BALL_R:
		p.y = d.position.y + d.size.y - BALL_R
		v.y = -absf(v.y) * 0.82
		event = "bounce"
	for cr in crates:
		var rect: Rect2 = cr
		if rect.grow(BALL_R).has_point(p):
			if prev.x + BALL_R <= rect.position.x \
					or prev.x - BALL_R >= rect.position.x + rect.size.x:
				v.x = -v.x * 0.84
				p.x = prev.x
			else:
				v.y = -v.y * 0.84
				p.y = prev.y
			event = "bounce"
	for ob in barrels + posts:
		var op: Vector2 = ob["p"]
		var orad: float = float(ob["r"])
		var dist := p.distance_to(op)
		if dist < orad + BALL_R and dist > 0.01:
			var n := (p - op) / dist
			p = op + n * (orad + BALL_R)
			if v.dot(n) < 0.0:
				v = (v - 2.0 * v.dot(n) * n) * 0.84
			event = "bounce"
	for gr in gaps:
		var grect: Rect2 = gr
		if grect.grow(-4).has_point(p):
			return [p, Vector2.ZERO, "gap"]
	return [p, v, event]

func tick_game(delta: float) -> void:
	clock += delta
	msg_t = maxf(0.0, msg_t - delta)
	if sunk:
		sunk_t -= delta
		if sunk_t <= 0.0:
			_next_hole()
		return
	if splash_t > 0.0:
		splash_t -= delta
		if splash_t <= 0.0:
			ball = last_shot
			ball_v = Vector2.ZERO
			trail.clear()
			_rest_ball = ball
			_check_stroke_limit()
		return
	if ball_v.length() <= 0.0:
		return
	var steps := 4
	for s in steps:
		if state != ST_PLAYING or sunk or splash_t > 0.0:
			return
		var res := _phys(ball, ball_v, clock, delta / float(steps))
		ball = res[0]
		ball_v = res[1]
		var event: String = res[2]
		if event == "gap":
			_splash()
			return
		if event == "bounce":
			sfx("bounce", 0.9)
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

func _splash() -> void:
	splash_t = 1.25
	strokes += 1
	burst(ball, Color(0.55, 0.85, 1.0), 26, 280.0)
	burst(ball, Color(1, 1, 1), 14, 190.0)
	sfx("fail", 0.85)
	buzz(46)
	do_shake(4.0)
	msg = "Splash! +1 penalty stroke"
	msg_t = 1.9
	_rest_ball = last_shot
	_round_save()

func _check_stroke_limit() -> void:
	if strokes >= par + 5 and not sunk:
		msg = "Picked up after %d strokes" % strokes
		msg_t = 1.8
		total_strokes += strokes
		total_par += par
		add_score(60, cup + Vector2(0, 72), Color.WHITE)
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
	total_par += par
	var diff: int = par - strokes
	var label := "Par"
	var pts := 320
	if strokes == 1:
		label = "★★ HOLE IN ONE!"
		pts = 900
	elif diff >= 2:
		label = "★ Eagle!"
		pts = 700
	elif diff == 1:
		label = "✓ Birdie!"
		pts = 550
	elif diff == -1:
		label = "Bogey"
		pts = 190
	elif diff <= -2:
		label = "Double bogey+"
		pts = 100
	add_score(pts, cup + Vector2(0, 72), accent2())
	msg = "%s  Hole %d in %d (par %d)" % [label, hole, strokes, par]
	msg_t = 1.9
	burst(cup, Color(1.0, 0.88, 0.40), 30, 320.0)
	sfx("success", 1.05)
	buzz(40)
	_round_save()

func _next_hole() -> void:
	if hole >= 9:
		_round_finish()
		var allowance: int = total_par + 6
		# Patch 11: report holes actually played (level = start hole)
		var played: int = 10 - _round_start
		if total_strokes <= allowance:
			game_over(true, "Round complete: %d strokes over %d holes (par %d)." \
				% [total_strokes, played, total_par])
		else:
			game_over(false, "Round complete: %d strokes over %d holes, over the %d allowance." \
				% [total_strokes, played, allowance])
		return
	hole += 1
	level = hole
	_setup_hole()
	_rest_ball = ball
	_round_save()

func hud_text() -> String:
	return "Hole %d/9 • Par %d" % [hole, par]

func _tide_text() -> String:
	var tide := _tide_at(clock)
	var names: Array = ["left", "middle", "right"]
	var where: String = str(names[int(tide[0])])
	match int(tide[1]):
		1:
			return "Tide coming to the %s…" % where
		2:
			return "%s planks slippery!" % where.capitalize()
		3:
			return "%s planks drying…" % where.capitalize()
		_:
			return "★ Deck dry — putt away"

func draw_game(c: Control) -> void:
	var d := _deck()
	# harbour water: wave dashes drifting past the pier
	for row in 7:
		var wy: float = 108.0 + float(row) * 92.0
		for i in 9:
			var wx: float = fmod(float(i) * 168.0 + float(row) * 57.0 \
				+ clock * 26.0, W() + 120.0) - 60.0
			var wpts := PackedVector2Array()
			for k in 9:
				var t: float = float(k) / 8.0
				wpts.append(Vector2(wx + t * 74.0, wy + sin(t * PI * 2.0) * 5.0))
			c.draw_polyline(wpts, Color(1, 1, 1, 0.20), 3.5, true)
	# a moored boat and gulls above the pier
	var boat := Vector2(196.0, 96.0 + sin(clock * 1.4) * 3.0)
	c.draw_polygon(PackedVector2Array([boat + Vector2(-72, 0), boat + Vector2(72, 0),
		boat + Vector2(48, 26), boat + Vector2(-48, 26)]),
		PackedColorArray([accent().darkened(0.08)]))
	c.draw_line(boat + Vector2(0, 0), boat + Vector2(0, -58), Color(0.42, 0.30, 0.18), 6.0, true)
	c.draw_polygon(PackedVector2Array([boat + Vector2(4, -56), boat + Vector2(4, -6),
		boat + Vector2(46, -6)]), PackedColorArray([Color(0.97, 0.95, 0.88)]))
	for i in 3:
		var gx: float = 880.0 + float(i) * 118.0 + sin(clock * 0.7 + float(i)) * 14.0
		var gy2: float = 66.0 + float(i % 2) * 26.0
		var flap: float = sin(clock * 6.0 + float(i) * 2.0) * 6.0
		c.draw_arc(Vector2(gx - 15, gy2 + flap * 0.4), 16, PI * 1.08, PI * 1.92, 12,
			Color(1, 1, 1, 0.9), 4.0, true)
		c.draw_arc(Vector2(gx + 15, gy2 + flap * 0.4), 16, PI * 1.08, PI * 1.92, 12,
			Color(1, 1, 1, 0.9), 4.0, true)
	# pier shadow and support posts into the water
	rrect(c, Rect2(d.position + Vector2(10, 18), d.size), 26, Color(0, 0, 0, 0.22))
	for i in 6:
		var px: float = d.position.x + 60.0 + float(i) * (d.size.x - 120.0) / 5.0
		rrect(c, Rect2(px - 13, d.position.y + d.size.y - 6, 26, 58), 8,
			Color(0.36, 0.26, 0.17))
		c.draw_arc(Vector2(px, d.position.y + d.size.y + 52), 30, 0.15, PI - 0.15,
			16, Color(1, 1, 1, 0.35), 4.0, true)
	# deck planks: horizontal boards with seams and nails
	rrect(c, d.grow(12), 26, Color(0.46, 0.34, 0.21), Color(0.32, 0.23, 0.14), 6)
	var row_h: float = d.size.y / 12.0
	for row2 in 12:
		var ry: float = d.position.y + float(row2) * row_h
		var shade: float = 0.60 + float(row2 % 3) * 0.045
		c.draw_rect(Rect2(d.position.x, ry, d.size.x, row_h - 3),
			Color(shade, shade * 0.72, shade * 0.46))
		c.draw_line(Vector2(d.position.x, ry + row_h - 2),
			Vector2(d.position.x + d.size.x, ry + row_h - 2),
			Color(0.38, 0.27, 0.16), 3.0, true)
		var seam_off: float = float((row2 * 173) % 320)
		for sx in range(int(d.position.x + seam_off), int(d.position.x + d.size.x), 320):
			c.draw_line(Vector2(sx, ry + 3), Vector2(sx, ry + row_h - 6),
				Color(0.42, 0.30, 0.18, 0.75), 3.0, true)
			c.draw_circle(Vector2(sx + 12, ry + row_h / 2), 3.2, Color(0.30, 0.24, 0.18))
	# tide wash: wet sheen and foam on the washed section
	var tide := _tide_at(clock)
	var sec := _section_rect(int(tide[0]))
	var phase: int = int(tide[1])
	if phase == 1:
		var foam_a: float = 0.35 + 0.30 * sin(clock * 7.0)
		c.draw_rect(Rect2(sec.position.x, d.position.y + d.size.y - 26, sec.size.x, 26),
			Color(0.75, 0.92, 1.0, foam_a))
		for i in 12:
			var fx: float = sec.position.x + 24.0 + float(i) * (sec.size.x - 48.0) / 11.0
			c.draw_circle(Vector2(fx, d.position.y + d.size.y - 28.0 \
				+ sin(clock * 6.0 + float(i)) * 4.0), 9.0, Color(1, 1, 1, 0.75))
	elif phase == 2 or phase == 3:
		var wet_a: float = 0.34 if phase == 2 else 0.18
		c.draw_rect(sec, Color(0.30, 0.62, 0.88, wet_a))
		c.draw_rect(Rect2(sec.position.x, sec.position.y, 5, sec.size.y),
			Color(1, 1, 1, 0.55))
		c.draw_rect(Rect2(sec.position.x + sec.size.x - 5, sec.position.y, 5, sec.size.y),
			Color(1, 1, 1, 0.55))
		for i in 26:
			var fx2: float = sec.position.x + 20.0 \
				+ fmod(float(i * 137) + clock * 34.0, sec.size.x - 40.0)
			var fy2: float = sec.position.y + 24.0 + float((i * 89) % int(sec.size.y - 48.0))
			c.draw_circle(Vector2(fx2, fy2), 5.0 + float(i % 3) * 2.0,
				Color(1, 1, 1, 0.42 if phase == 2 else 0.22))
		if phase == 2:
			var wave_y: float = d.position.y + d.size.y - 14.0 + sin(clock * 5.0) * 5.0
			c.draw_rect(Rect2(sec.position.x, wave_y, sec.size.x, 20),
				Color(0.65, 0.88, 1.0, 0.65))
	# gaps: dark harbour water showing through missing planks
	for gr in gaps:
		var grect: Rect2 = gr
		rrect(c, grect, 9, Color(0.04, 0.22, 0.38), Color(0.30, 0.21, 0.12), 5)
		for i in 3:
			var wy3: float = grect.position.y + 10.0 + float(i) * 10.0
			var wpts2 := PackedVector2Array()
			for k in 9:
				var t2: float = float(k) / 8.0
				wpts2.append(Vector2(grect.position.x + 12.0 + t2 * (grect.size.x - 24.0),
					wy3 + sin(t2 * PI * 2.0 + clock * 3.0) * 2.6))
			c.draw_polyline(wpts2, Color(0.65, 0.88, 1.0, 0.55), 3.0, true)
		c.draw_line(grect.position + Vector2(6, 2), grect.position + Vector2(22, 8),
			Color(0.72, 0.54, 0.33), 6.0, true)
		c.draw_line(grect.position + Vector2(grect.size.x - 6, grect.size.y - 2),
			grect.position + Vector2(grect.size.x - 24, grect.size.y - 9),
			Color(0.72, 0.54, 0.33), 6.0, true)
	# crates with cross bracing
	for cr in crates:
		var rect: Rect2 = cr
		c.draw_circle(rect.get_center() + Vector2(4, 8), 42, Color(0, 0, 0, 0.18))
		rrect(c, rect, 8, Color(0.74, 0.56, 0.34), Color(0.48, 0.35, 0.20), 5)
		c.draw_line(rect.position + Vector2(6, 6),
			rect.position + rect.size - Vector2(6, 6), Color(0.56, 0.41, 0.24), 7.0, true)
		c.draw_line(rect.position + Vector2(rect.size.x - 6, 6),
			rect.position + Vector2(6, rect.size.y - 6), Color(0.56, 0.41, 0.24), 7.0, true)
		rrect(c, rect.grow(-9), 6, Color(0, 0, 0, 0), Color(0.56, 0.41, 0.24), 4)
	# barrels and mooring posts
	for ob in barrels:
		var bp: Vector2 = ob["p"]
		c.draw_circle(bp + Vector2(4, 7), 33, Color(0, 0, 0, 0.20))
		c.draw_circle(bp, 31, Color(0.58, 0.40, 0.24))
		c.draw_circle(bp, 24, Color(0.68, 0.48, 0.30))
		c.draw_arc(bp, 28, 0, TAU, 30, Color(0.34, 0.34, 0.38), 5.0, true)
		c.draw_arc(bp, 17, 0, TAU, 24, Color(0.34, 0.34, 0.38), 4.0, true)
		c.draw_circle(bp, 6, Color(0.48, 0.33, 0.20))
	for ob2 in posts:
		var pp: Vector2 = ob2["p"]
		c.draw_circle(pp + Vector2(3, 5), 19, Color(0, 0, 0, 0.20))
		c.draw_circle(pp, 17, Color(0.40, 0.29, 0.18))
		c.draw_circle(pp, 11, Color(0.52, 0.38, 0.24))
		c.draw_arc(pp, 14, 0, TAU, 22, Color(0.86, 0.78, 0.58), 4.0, true)
	# lifebuoy on a post near the tee end
	var buoy := Vector2(d.position.x + 44, d.position.y + 46)
	c.draw_circle(buoy, 27, Color(0.97, 0.95, 0.90))
	for i in 4:
		var ba: float = float(i) * PI / 2.0 + 0.4
		c.draw_arc(buoy, 27, ba, ba + 0.85, 12, accent(), 15.0, true)
	c.draw_circle(buoy, 14, Color(0.62, 0.45, 0.28))
	# tee markers, cup and flag
	c.draw_circle(tee + Vector2(0, -34), 9, accent2())
	c.draw_circle(tee + Vector2(0, 34), 9, accent2())
	c.draw_circle(cup, 23, Color(0.10, 0.16, 0.20))
	c.draw_arc(cup, 23, 0, TAU, 30, Color(1, 1, 1, 0.85), 3.0, true)
	var wave := sin(clock * 5.0) * 5.0
	c.draw_line(cup, cup + Vector2(0, -104), Color(1, 1, 1), 5.0, true)
	c.draw_polygon(PackedVector2Array([cup + Vector2(0, -104),
		cup + Vector2(58, -90 + wave), cup + Vector2(0, -74)]),
		PackedColorArray([accent()]))
	dtext(c, str(hole), cup + Vector2(24, -90), 26, Color(0.25, 0.12, 0.04))
	# aim guide + power bar; reach uses the friction under the ball now
	if aiming and ball_v.length() <= 4.0 and not sunk and splash_t <= 0.0:
		var pull := aim_from - aim_to
		if pull.length() > 16.0:
			var dirv := pull.normalized()
			var power := clampf(pull.length() * 4.6, 120.0, 1150.0)
			var reach: float = power * power / (2.0 * _fric_at(ball, clock))
			var dots: int = int(clampf(reach / 46.0, 3, 24))
			for i in range(1, dots + 1):
				var q: Vector2 = ball + dirv * float(i) * 46.0
				if not d.grow(6).has_point(q):
					break
				c.draw_circle(q, 6.5 - float(i) * 0.18, Color(1, 1, 1, 0.82 - float(i) * 0.03))
			rrect(c, Rect2(ball.x - 95, ball.y + 44, 190, 20), 10, Color(0, 0, 0, 0.42))
			rrect(c, Rect2(ball.x - 91, ball.y + 48, 182.0 * power / 1150.0, 12), 6,
				Color(0.45, 0.95, 0.50) if power < 700 else Color(1.0, 0.55, 0.40))
	for i in trail.size():
		c.draw_circle(trail[i], 4.0 + float(i) * 0.28, Color(1, 1, 1, 0.10 + float(i) * 0.012))
	if not sunk and splash_t <= 0.0:
		c.draw_circle(ball + Vector2(3, 5), BALL_R, Color(0, 0, 0, 0.25))
		c.draw_circle(ball, BALL_R, Color.WHITE)
		c.draw_circle(ball + Vector2(-5, -5), 5, Color(0.88, 0.90, 0.94))
		c.draw_circle(ball + Vector2(5, 4), 3.4, Color(0.88, 0.90, 0.94))
	if splash_t > 0.0:
		var ring_r: float = 16.0 + (1.25 - splash_t) * 44.0
		c.draw_arc(ball, ring_r, 0, TAU, 30, Color(1, 1, 1, 0.65), 4.0, true)
		c.draw_arc(ball, ring_r * 0.62, 0, TAU, 26, Color(1, 1, 1, 0.5), 3.5, true)
	# tide status / message pill with backing, clear of the HUD
	if msg_t > 0.0 and msg != "":
		rrect(c, Rect2(W() / 2 - 340, 86, 680, 56), 28, Color(0, 0, 0, 0.50))
		dtext(c, msg, Vector2(W() / 2, 115), 33, Color(1.0, 0.97, 0.88))
	else:
		rrect(c, Rect2(W() / 2 - 300, 86, 600, 56), 28, Color(0, 0, 0, 0.44))
		dtext(c, _tide_text(), Vector2(W() / 2, 115), 32, Color.WHITE)
	rrect(c, Rect2(34, H() - 72, 220, 52), 26, Color(0, 0, 0, 0.42))
	dtext(c, "Strokes %d" % strokes, Vector2(144, H() - 45), 30, Color.WHITE)
	rrect(c, Rect2(W() - 300, H() - 72, 266, 52), 26, Color(0, 0, 0, 0.42))
	dtext(c, "Total %d" % (total_strokes + strokes), Vector2(W() - 167, H() - 45),
		30, Color.WHITE)

func _sim_putt(pull: Vector2, delay: float) -> float:
	# bot planning: roll the shared physics forward from a future launch
	# time, so tide wash, gaps and banks are all priced in
	var power := clampf(pull.length() * 4.6, 120.0, 1150.0)
	var p := ball
	var v: Vector2 = pull.normalized() * power
	var dt := 1.0 / 60.0
	for step in 420:
		var res := _phys(p, v, clock + delay + float(step) * dt, dt)
		p = res[0]
		v = res[1]
		if str(res[2]) == "gap":
			return 1400.0 + delay * 14.0
		if p.distance_to(cup) < 24.0 and v.length() < 520.0:
			return -1000.0 + delay * 12.0
		if v.length() <= 6.0:
			break
	return p.distance_to(cup) + delay * 15.0

func selftest_step(_i: int) -> void:
	if ball_v.length() > 4.0 or sunk or aiming or splash_t > 0.0:
		return
	if bot_pull == Vector2.ZERO:
		# plan once per stop: search launch delay (timing the tide wash),
		# aim offset and power against the real physics
		var dist := ball.distance_to(cup)
		var base_power := clampf(sqrt(2.0 * FRIC * dist) * 1.05, 175.0, 1080.0)
		var base_dir := (cup - ball).normalized()
		var best_cost := 1e12
		var delay := 0.0
		while delay <= 3.21:
			var off := -0.14
			while off <= 0.141:
				for factor in [0.92, 1.0, 1.08, 1.17]:
					var pull: Vector2 = base_dir.rotated(off) \
						* (base_power * float(factor) / 4.6)
					var cost := _sim_putt(pull, delay)
					if cost < best_cost:
						best_cost = cost
						bot_pull = pull
						bot_wait = delay + 0.35
				off += 0.035
			delay += 0.4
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

# Menu motif (extracted verbatim from core draw_menu_art, "harbourpier" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	center.y += 30.0  # clear the menu subtitle
	# pier deck over harbour water: plank gaps, a tide-washed
	# slippery section, ball rolling to the flagged cup
	var hpp_water := Rect2(center + Vector2(-198, -124),
		Vector2(396, 248))
	rrect(c, hpp_water, 30, Color(0.10, 0.42, 0.62))
	for hpp_row in 4:
		var hpp_wy: float = -104.0 + float(hpp_row) * 64.0
		for hpp_i in 3:
			var hpp_wx: float = -178.0 + float(hpp_i) * 150.0 \
				+ fmod(time_alive * 22.0 + float(hpp_row) * 40.0, 60.0)
			if hpp_wx < 150.0:
				var hpp_wpts := PackedVector2Array()
				for hpp_k in 9:
					var hpp_t: float = float(hpp_k) / 8.0
					hpp_wpts.append(center + Vector2(
						hpp_wx + hpp_t * 62.0,
						hpp_wy + sin(hpp_t * PI * 2.0) * 4.0))
				c.draw_polyline(hpp_wpts, Color(1, 1, 1, 0.22), 3.0, true)
	# moored boat top-left, gulls top-right
	var hpp_boat: Vector2 = center + Vector2(-138, -88) \
		+ Vector2(0, sin(time_alive * 1.4) * 3.0)
	c.draw_polygon(PackedVector2Array([
		hpp_boat + Vector2(-52, 0), hpp_boat + Vector2(52, 0),
		hpp_boat + Vector2(34, 19), hpp_boat + Vector2(-34, 19)]),
		PackedColorArray([accent().darkened(0.08)]))
	c.draw_line(hpp_boat, hpp_boat + Vector2(0, -44),
		Color(0.42, 0.30, 0.18), 5.0, true)
	c.draw_polygon(PackedVector2Array([
		hpp_boat + Vector2(3, -42), hpp_boat + Vector2(3, -4),
		hpp_boat + Vector2(34, -4)]),
		PackedColorArray([Color(0.97, 0.95, 0.88)]))
	for hpp_gi in 2:
		var hpp_gx: float = 96.0 + float(hpp_gi) * 66.0 \
			+ sin(time_alive * 0.7 + float(hpp_gi)) * 8.0
		var hpp_gy: float = -104.0 + float(hpp_gi % 2) * 22.0
		var hpp_flap: float = sin(time_alive * 6.0
			+ float(hpp_gi) * 2.0) * 4.0
		c.draw_arc(center + Vector2(hpp_gx - 13, hpp_gy + hpp_flap),
			14, PI * 1.08, PI * 1.92, 12, Color(1, 1, 1, 0.9), 3.5, true)
		c.draw_arc(center + Vector2(hpp_gx + 13, hpp_gy + hpp_flap),
			14, PI * 1.08, PI * 1.92, 12, Color(1, 1, 1, 0.9), 3.5, true)
	# support posts under the deck
	for hpp_pi in 4:
		var hpp_px: float = -150.0 + float(hpp_pi) * 100.0
		rrect(c, Rect2(center + Vector2(hpp_px - 10, 88),
			Vector2(20, 44)), 7, Color(0.36, 0.26, 0.17))
		c.draw_arc(center + Vector2(hpp_px, 130), 24, 0.15,
			PI - 0.15, 14, Color(1, 1, 1, 0.35), 3.5, true)
	# deck planks
	var hpp_deck := Rect2(center + Vector2(-184, -52),
		Vector2(368, 148))
	rrect(c, hpp_deck.grow(9), 22, Color(0.46, 0.34, 0.21),
		Color(0.32, 0.23, 0.14), 5)
	for hpp_r2 in 6:
		var hpp_ry: float = hpp_deck.position.y \
			+ float(hpp_r2) * hpp_deck.size.y / 6.0
		var hpp_shade: float = 0.60 + float(hpp_r2 % 3) * 0.045
		c.draw_rect(Rect2(hpp_deck.position.x, hpp_ry,
			hpp_deck.size.x, hpp_deck.size.y / 6.0 - 3),
			Color(hpp_shade, hpp_shade * 0.72, hpp_shade * 0.46))
		c.draw_line(Vector2(hpp_deck.position.x,
			hpp_ry + hpp_deck.size.y / 6.0 - 2),
			Vector2(hpp_deck.position.x + hpp_deck.size.x,
			hpp_ry + hpp_deck.size.y / 6.0 - 2),
			Color(0.38, 0.27, 0.16), 3.0, true)
		var hpp_seam: float = float((hpp_r2 * 131) % 240)
		c.draw_line(Vector2(hpp_deck.position.x + 40.0 + hpp_seam,
			hpp_ry + 3),
			Vector2(hpp_deck.position.x + 40.0 + hpp_seam,
			hpp_ry + hpp_deck.size.y / 6.0 - 6),
			Color(0.42, 0.30, 0.18, 0.75), 3.0, true)
	# tide-washed slippery section on the right third
	var hpp_wet := Rect2(hpp_deck.position + Vector2(245, 0),
		Vector2(123, 148))
	c.draw_rect(hpp_wet, Color(0.30, 0.62, 0.88, 0.36))
	c.draw_rect(Rect2(hpp_wet.position, Vector2(5, 148)),
		Color(1, 1, 1, 0.55))
	for hpp_fi in 14:
		var hpp_fx: float = hpp_wet.position.x + 14.0 \
			+ fmod(float(hpp_fi * 67) + time_alive * 26.0, 96.0)
		var hpp_fy: float = hpp_wet.position.y + 16.0 \
			+ float((hpp_fi * 41) % 116)
		c.draw_circle(Vector2(hpp_fx, hpp_fy),
			4.5 + float(hpp_fi % 3) * 1.8, Color(1, 1, 1, 0.45))
	var hpp_wave_y: float = hpp_deck.position.y + 132.0 \
		+ sin(time_alive * 5.0) * 4.0
	c.draw_rect(Rect2(hpp_wet.position.x, hpp_wave_y, 123, 16),
		Color(0.65, 0.88, 1.0, 0.65))
	# missing-plank gap with water showing through
	var hpp_gap := Rect2(center + Vector2(-96, 38), Vector2(104, 30))
	rrect(c, hpp_gap, 8, Color(0.04, 0.22, 0.38),
		Color(0.30, 0.21, 0.12), 5)
	for hpp_wi in 2:
		var hpp_wy2: float = hpp_gap.position.y + 10.0 \
			+ float(hpp_wi) * 11.0
		var hpp_wpts2 := PackedVector2Array()
		for hpp_k2 in 9:
			var hpp_t2: float = float(hpp_k2) / 8.0
			hpp_wpts2.append(Vector2(
				hpp_gap.position.x + 10.0 + hpp_t2 * 84.0,
				hpp_wy2 + sin(hpp_t2 * PI * 2.0
				+ time_alive * 3.0) * 2.2))
		c.draw_polyline(hpp_wpts2, Color(0.65, 0.88, 1.0, 0.55), 3.0, true)
	# crate, barrel and lifebuoy
	var hpp_crate := Rect2(center + Vector2(-168, 30), Vector2(54, 54))
	rrect(c, hpp_crate, 7, Color(0.74, 0.56, 0.34),
		Color(0.48, 0.35, 0.20), 5)
	c.draw_line(hpp_crate.position + Vector2(5, 5),
		hpp_crate.position + hpp_crate.size - Vector2(5, 5),
		Color(0.56, 0.41, 0.24), 6.0, true)
	c.draw_line(hpp_crate.position + Vector2(49, 5),
		hpp_crate.position + Vector2(5, 49),
		Color(0.56, 0.41, 0.24), 6.0, true)
	var hpp_barrel: Vector2 = center + Vector2(16, -18)
	c.draw_circle(hpp_barrel + Vector2(3, 6), 28, Color(0, 0, 0, 0.20))
	c.draw_circle(hpp_barrel, 26, Color(0.58, 0.40, 0.24))
	c.draw_circle(hpp_barrel, 20, Color(0.68, 0.48, 0.30))
	c.draw_arc(hpp_barrel, 23, 0, TAU, 26, Color(0.34, 0.34, 0.38), 4.5, true)
	c.draw_arc(hpp_barrel, 14, 0, TAU, 20, Color(0.34, 0.34, 0.38), 3.5, true)
	var hpp_buoy: Vector2 = center + Vector2(-156, -26)
	c.draw_circle(hpp_buoy, 23, Color(0.97, 0.95, 0.90))
	for hpp_bi in 4:
		var hpp_ba: float = float(hpp_bi) * PI / 2.0 + 0.4
		c.draw_arc(hpp_buoy, 23, hpp_ba, hpp_ba + 0.85, 12,
			accent(), 13.0, true)
	c.draw_circle(hpp_buoy, 12, Color(0.62, 0.45, 0.28))
	# ball with trail rolling through the wet section to the cup
	var hpp_cup: Vector2 = center + Vector2(142, 34)
	var hpp_ball: Vector2 = center + Vector2(
		-58.0 + fmod(time_alive * 30.0, 150.0), 8.0)
	for hpp_ti in 5:
		c.draw_circle(hpp_ball - Vector2(16.0 + float(hpp_ti) * 17.0,
			-2.0 - float(hpp_ti) * 2.0),
			6.0 - float(hpp_ti) * 0.8,
			Color(1, 1, 1, 0.34 - float(hpp_ti) * 0.055))
	c.draw_circle(hpp_cup, 19, Color(0.10, 0.16, 0.20))
	c.draw_arc(hpp_cup, 19, 0, TAU, 26, Color(1, 1, 1, 0.85), 3.0, true)
	var hpp_wave: float = sin(time_alive * 5.0) * 4.0
	c.draw_line(hpp_cup, hpp_cup + Vector2(0, -88), Color(1, 1, 1), 5.0, true)
	c.draw_polygon(PackedVector2Array([
		hpp_cup + Vector2(0, -88),
		hpp_cup + Vector2(50, -76 + hpp_wave),
		hpp_cup + Vector2(0, -62)]), PackedColorArray([accent()]))
	dtext(c, "9", hpp_cup + Vector2(20, -76), 26, Color(0.25, 0.12, 0.04))
	c.draw_circle(hpp_ball + Vector2(3, 5), 14, Color(0, 0, 0, 0.25))
	c.draw_circle(hpp_ball, 14, Color.WHITE)
	c.draw_circle(hpp_ball + Vector2(-5, -5), 4.6,
		Color(0.88, 0.90, 0.94))
	c.draw_circle(hpp_ball + Vector2(5, 4), 3.2,
		Color(0.88, 0.90, 0.94))
	rrect(c, hpp_water, 30, Color(0, 0, 0, 0),
		Color(0.05, 0.26, 0.45), 8)
