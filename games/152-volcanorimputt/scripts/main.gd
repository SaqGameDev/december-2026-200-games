# Volcano Rim Putt — mini golf on a green ringed by lava, inside the
# crater of a restless volcano. Heat vents stud the green and erupt on
# a timer: the grate glows, rumbles and hisses, then blasts steam. A
# ball that stops above a vent when it erupts is launched into the air
# and dumped down the green with a penalty stroke, so the skill is
# timing putts and never parking the ball on a glowing grate — roll
# through vents while you still have pace, or wait for the blast.
# Roll off the rim into the lava and that costs a stroke too.
# 9 holes, finish inside the par allowance.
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
	var at_rest := ball_v.length() <= 0.0 and not (lava_t > 0.0 or air_t >= 0.0)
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
var vents: Array = []       # {p: Vector2, off: float} heat vents
var rocks: Array = []       # {p: Vector2, r: float} basalt boulders
var strokes: int = 0
var total_strokes: int = 0
var total_par: int = 0
var par: int = 3
var aiming: bool = false
var aim_from := Vector2.ZERO
var aim_to := Vector2.ZERO
var sunk: bool = false
var sunk_t: float = 0.0
var lava_t: float = 0.0     # ball is melting, waiting for a drop
var air_t: float = -1.0     # >=0 while a vent launch is airborne
var air_from := Vector2.ZERO
var air_to := Vector2.ZERO
var air_dir := Vector2.RIGHT
var clock: float = 0.0      # own clock: vents/lava freeze on pause
var trail: Array = []
var lip_warned: bool = false
var msg: String = ""
var msg_t: float = 0.0
var steam_cd: float = 0.0
var bot_pull := Vector2.ZERO
var bot_wait: float = 0.0
var launch_rng := RandomNumberGenerator.new()

const FRIC := 330.0
const BALL_R := 15.0
const VENT_R := 48.0        # launch zone radius around a vent centre
const WARN_T := 1.3         # glow/rumble telegraph before eruption
const ERUPT_T := 0.8        # eruption duration
const AIR_DUR := 0.85

func game_config() -> Dictionary:
	return {
		"title": "Volcano Rim Putt",
		"subtitle": "Putt the rim. Dodge the vents.",
		"howto": "Drag back from the ball to aim and set power, then release to putt around the crater green. Bank shots off the basalt boulders, and mind the rim — roll off the edge into the lava and it costs a penalty stroke.\n\nHeat vents stud the green and erupt on a timer. A vent first glows orange, rumbles and hisses, then blasts steam skyward. If your ball stops above a vent when it erupts, the blast launches it into the air and dumps it down the green with a penalty stroke.\n\nSo never park the ball on a glowing grate: putt through vents while you still have pace, wait for the eruption to pass, or lay up well clear of them. Nine holes — finish inside the par allowance to win.",
		"hint": "Don't park on a glowing vent",
		"motif": "volcanorim",
		"has_levels": true,
		"bg_top": Color(0.141, 0.063, 0.098), "bg_bot": Color(0.341, 0.122, 0.078),
		"accent": Color(1.0, 0.478, 0.184), "accent2": Color(1.0, 0.824, 0.243),
		"panel": Color(0.13, 0.06, 0.08, 0.95),
	}

func _green() -> Rect2:
	return Rect2(70, 150, W() - 140, H() - 250)

func _vent_period() -> float:
	return maxf(6.5, 9.5 - float(hole) * 0.35)

func reset_game() -> void:
	var _sv := _round_take()
	hole = clampi(level, 1, 9)
	total_strokes = 0
	total_par = 0
	clock = 0.0
	launch_rng.seed = 15200 + hole * 389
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
	r.seed = 15200 + hole * 941
	tee = Vector2(g.position.x + 118, g.get_center().y + r.randf_range(-110, 110))
	cup = Vector2(g.position.x + g.size.x - 128,
		g.get_center().y + r.randf_range(-126, 126))
	par = 3 + (1 if hole >= 6 else 0)
	strokes = 0
	sunk = false
	lava_t = 0.0
	air_t = -1.0
	lip_warned = false
	ball = tee
	ball_v = Vector2.ZERO
	last_shot = tee
	trail.clear()
	vents.clear()
	rocks.clear()
	bot_pull = Vector2.ZERO
	bot_wait = 0.0
	msg = ""
	msg_t = 0.0
	var dirv := (cup - tee).normalized()
	var perp := Vector2(-dirv.y, dirv.x)
	# heat vents near the putting line: the spots you would naturally
	# lay up are exactly where a vent may be about to blow
	var n_vents: int = 2 + mini(3, hole / 3)
	var period := _vent_period()
	for i in n_vents:
		var f: float = 0.26 + 0.52 * (float(i) / float(maxi(n_vents - 1, 1)))
		var side: float = 1.0 if i % 2 == 0 else -1.0
		var vp: Vector2 = tee.lerp(cup, f) \
			+ perp * side * r.randf_range(34.0, 118.0)
		vp.x = clampf(vp.x, g.position.x + 120, g.position.x + g.size.x - 120)
		vp.y = clampf(vp.y, g.position.y + 92, g.position.y + g.size.y - 92)
		if vp.distance_to(tee) < 210.0 or vp.distance_to(cup) < 200.0:
			continue
		var clear := true
		for ov in vents:
			if vp.distance_to(ov["p"]) < 200.0:
				clear = false
		if not clear:
			continue
		# stagger eruptions; the first vent blows a few seconds in so
		# the telegraph is seen early on every hole
		var erupt_at: float = 3.6 + float(vents.size()) * period \
			/ float(n_vents) + r.randf_range(-0.4, 0.4)
		var off: float = fmod(period - ERUPT_T - erupt_at, period)
		if off < 0.0:
			off += period
		vents.append({"p": vp, "off": off})
	for i in mini(2 + hole / 4, 3):
		var f2: float = 0.34 + 0.22 * float(i)
		var side2: float = -1.0 if i % 2 == 0 else 1.0
		var rp: Vector2 = tee.lerp(cup, f2) \
			+ perp * side2 * r.randf_range(104.0, 164.0)
		rp.x = clampf(rp.x, g.position.x + 84, g.position.x + g.size.x - 84)
		rp.y = clampf(rp.y, g.position.y + 76, g.position.y + g.size.y - 76)
		if rp.distance_to(tee) > 200.0 and rp.distance_to(cup) > 190.0:
			var clear2 := true
			for ov2 in vents:
				if rp.distance_to(ov2["p"]) < 118.0:
					clear2 = false
			if clear2:
				rocks.append({"p": rp, "r": r.randf_range(29.0, 39.0)})

func press(pos: Vector2) -> void:
	if ball_v.length() > 4.0 or sunk or lava_t > 0.0 or air_t >= 0.0:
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

# Vent state at time t: [state, frac] — 0 idle, 1 warning (frac =
# progress to eruption), 2 erupting (frac = progress through blast).
# Pure function of time so the bot can plan around eruptions.
func _vent_state(v: Dictionary, t: float) -> Array:
	var period := _vent_period()
	var ct: float = fmod(t + float(v["off"]), period)
	var erupt_start: float = period - ERUPT_T
	var warn_start: float = erupt_start - WARN_T
	if ct >= erupt_start:
		return [2, (ct - erupt_start) / ERUPT_T]
	if ct >= warn_start:
		return [1, (ct - warn_start) / WARN_T]
	return [0, ct / warn_start]

func _time_to_erupt(v: Dictionary, t: float) -> float:
	var period := _vent_period()
	var ct: float = fmod(t + float(v["off"]), period)
	var erupt_start: float = period - ERUPT_T
	if ct >= erupt_start:
		return 0.0
	return erupt_start - ct

func _on_green(p: Vector2) -> bool:
	# rounded-rect containment for the crater green
	var g := _green()
	var rad := 92.0
	var q := Vector2(
		clampf(p.x, g.position.x + rad, g.position.x + g.size.x - rad),
		clampf(p.y, g.position.y + rad, g.position.y + g.size.y - rad))
	return p.distance_to(q) <= rad + 4.0

# One physics step, shared by the live ball and the bot's planning sim.
# Returns [pos, vel, event]; event: "", "bounce" or "lava".
func _phys(p: Vector2, v: Vector2, dt: float) -> Array:
	p += v * dt
	var sp := v.length()
	sp = maxf(0.0, sp - FRIC * dt)
	v = v.normalized() * sp if sp > 0.0 else Vector2.ZERO
	var event := ""
	for ob in rocks:
		var op: Vector2 = ob["p"]
		var orad: float = float(ob["r"])
		var dist := p.distance_to(op)
		if dist < orad + BALL_R and dist > 0.01:
			var n := (p - op) / dist
			p = op + n * (orad + BALL_R)
			if v.dot(n) < 0.0:
				v = (v - 2.0 * v.dot(n) * n) * 0.84
			event = "bounce"
	if not _on_green(p):
		return [p, Vector2.ZERO, "lava"]
	return [p, v, event]

func tick_game(delta: float) -> void:
	clock += delta
	msg_t = maxf(0.0, msg_t - delta)
	steam_cd = maxf(0.0, steam_cd - delta)
	_vent_fx(delta)
	if sunk:
		sunk_t -= delta
		if sunk_t <= 0.0:
			_next_hole()
		return
	if lava_t > 0.0:
		lava_t -= delta
		if lava_t <= 0.0:
			ball = last_shot
			ball_v = Vector2.ZERO
			trail.clear()
			_rest_ball = ball
			_check_stroke_limit()
		return
	if air_t >= 0.0:
		air_t += delta / AIR_DUR
		if air_t >= 1.0:
			air_t = -1.0
			ball = air_to
			ball_v = air_dir * 205.0
			burst(ball, Color(0.85, 0.78, 0.70), 14, 190.0)
			sfx("bounce", 0.8)
			buzz(24)
		else:
			ball = air_from.lerp(air_to, air_t)
		return
	# a ball settled above an erupting vent gets launched
	if ball_v.length() <= 45.0:
		for v in vents:
			if int(_vent_state(v, clock)[0]) == 2 \
					and ball.distance_to(v["p"]) <= VENT_R:
				_launch(v)
				return
	if ball_v.length() <= 0.0:
		return
	var steps := 4
	for s in steps:
		if state != ST_PLAYING or sunk or lava_t > 0.0 or air_t >= 0.0:
			return
		var res := _phys(ball, ball_v, delta / float(steps))
		ball = res[0]
		ball_v = res[1]
		var event: String = res[2]
		if event == "lava":
			_melt()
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

func _vent_fx(_delta: float) -> void:
	# steam wisps while warning, a proper blast while erupting
	if steam_cd > 0.0:
		return
	steam_cd = 0.09
	for v in vents:
		var st := _vent_state(v, clock)
		var vp: Vector2 = v["p"]
		if int(st[0]) == 1 and float(st[1]) > 0.35:
			burst(vp + Vector2(launch_rng.randf_range(-16, 16), -8),
				Color(0.92, 0.90, 0.88, 0.8), 2, 90.0)
		elif int(st[0]) == 2:
			burst(vp + Vector2(launch_rng.randf_range(-20, 20), -14),
				Color(0.95, 0.93, 0.90), 5, 300.0)
			burst(vp, Color(1.0, 0.62, 0.28), 3, 240.0)

func _launch(v: Dictionary) -> void:
	aiming = false  # Patch 13: a held drag must not putt mid-flight
	strokes += 1
	var vp: Vector2 = v["p"]
	var g := _green()
	var centre := g.get_center()
	air_dir = (centre - ball).normalized().rotated(
		launch_rng.randf_range(-0.55, 0.55))
	if air_dir.length() < 0.1:
		air_dir = Vector2.RIGHT
	var dist: float = launch_rng.randf_range(175.0, 245.0)
	air_from = ball
	air_to = ball + air_dir * dist
	air_to.x = clampf(air_to.x, g.position.x + 74, g.position.x + g.size.x - 74)
	air_to.y = clampf(air_to.y, g.position.y + 74, g.position.y + g.size.y - 74)
	air_t = 0.0
	ball_v = Vector2.ZERO
	trail.clear()
	burst(vp, Color(0.96, 0.94, 0.92), 30, 380.0)
	burst(vp, Color(1.0, 0.66, 0.30), 18, 320.0)
	popup(ball + Vector2(0, -76), "+1 stroke", Color(1.0, 0.55, 0.42))
	sfx("fail", 0.7)
	sfx("pop", 1.5)
	buzz(60)
	do_shake(6.0)
	msg = "Vent launch! +1 penalty stroke"
	msg_t = 2.0
	_rest_ball = air_to
	_round_save()

func _melt() -> void:
	lava_t = 1.25
	strokes += 1
	burst(ball, Color(1.0, 0.58, 0.24), 26, 300.0)
	burst(ball, Color(0.35, 0.30, 0.30), 12, 170.0)
	sfx("fail", 0.8)
	buzz(46)
	do_shake(4.0)
	msg = "Into the lava! +1 penalty stroke"
	msg_t = 1.9
	_rest_ball = last_shot
	_round_save()

func _check_stroke_limit() -> void:
	if strokes >= par + 5 and not sunk:
		msg = "Picked up after %d strokes" % strokes
		msg_t = 1.8
		total_strokes += strokes
		total_par += par
		add_score(60, cup + Vector2(0, -64), Color.WHITE)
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
	add_score(pts, cup + Vector2(0, -64), accent2())
	msg = "%s  Hole %d in %d (par %d)" % [label, hole, strokes, par]
	msg_t = 1.9
	burst(cup, Color(1.0, 0.82, 0.38), 30, 320.0)
	sfx("success", 1.05)
	buzz(40)
	_round_save()

func _next_hole() -> void:
	if hole >= 9:
		_round_finish()
		var allowance: int = total_par + 6
		if total_strokes <= allowance:
			game_over(true, "Round complete: %d strokes (par %d)." \
				% [total_strokes, total_par])
		else:
			game_over(false, "Round complete: %d strokes, over the %d allowance." \
				% [total_strokes, allowance])
		return
	hole += 1
	level = hole
	_setup_hole()
	_rest_ball = ball
	_round_save()

func hud_text() -> String:
	return "Hole %d/9 • Par %d" % [hole, par]

func _vent_text() -> String:
	var soonest := 99.0
	var erupting := false
	for v in vents:
		if int(_vent_state(v, clock)[0]) == 2:
			erupting = true
		soonest = minf(soonest, _time_to_erupt(v, clock))
	if erupting:
		return "Vent erupting — keep clear!"
	if soonest <= WARN_T:
		return "▲ A vent is about to blow…"
	return "✓ Vents quiet — putt away"

func draw_game(c: Control) -> void:
	var g := _green()
	# volcano cone and ridge silhouettes behind the crater
	var ridge := PackedVector2Array([
		Vector2(0, 168), Vector2(180, 118), Vector2(420, 142),
		Vector2(560, 66), Vector2(640, 38), Vector2(724, 66),
		Vector2(880, 138), Vector2(1090, 112), Vector2(W(), 164),
		Vector2(W(), 0), Vector2(0, 0)])
	c.draw_polygon(ridge, PackedColorArray([Color(0.16, 0.09, 0.13)]))
	# crater glow and a lava flow down the cone
	var glow: float = 0.75 + 0.25 * sin(clock * 2.3)
	c.draw_circle(Vector2(640, 44), 34, Color(1.0, 0.52, 0.22, 0.35 * glow))
	c.draw_circle(Vector2(640, 44), 17, Color(1.0, 0.66, 0.30, 0.9))
	var flow := PackedVector2Array([
		Vector2(632, 52), Vector2(650, 52), Vector2(668, 104),
		Vector2(690, 150), Vector2(664, 150), Vector2(646, 106)])
	c.draw_polygon(flow, PackedColorArray([Color(0.92, 0.42, 0.18, 0.85)]))
	for i in 4:
		var smoke_y: float = 30.0 - fmod(clock * 16.0 + float(i) * 26.0, 104.0)
		var smoke_x: float = 640.0 + sin(clock * 0.8 + float(i) * 1.7) * 16.0 \
			+ (30.0 - smoke_y) * 0.35
		c.draw_circle(Vector2(smoke_x, smoke_y),
			13.0 + (30.0 - smoke_y) * 0.16, Color(0.72, 0.68, 0.70, 0.20))
	# lava lake around the green: crust plates and bubbles
	c.draw_rect(Rect2(0, 128, W(), H() - 128), Color(0.62, 0.22, 0.10))
	for i in 46:
		var lx: float = fmod(float(i * 173) + 40.0, W())
		var ly: float = 140.0 + fmod(float(i * 97), H() - 160.0)
		if g.grow(26).has_point(Vector2(lx, ly)):
			continue
		var plate_r: float = 22.0 + float(i % 4) * 9.0
		var plate := PackedVector2Array()
		for k in 7:
			var a: float = float(k) / 7.0 * TAU + float(i)
			plate.append(Vector2(lx + cos(a) * plate_r,
				ly + sin(a) * plate_r * 0.55))
		c.draw_polygon(plate, PackedColorArray([Color(0.30, 0.16, 0.14)]))
	for i in 22:
		var bx: float = fmod(float(i * 211) + 70.0, W())
		var by: float = 150.0 + fmod(float(i * 131), H() - 180.0)
		if g.grow(18).has_point(Vector2(bx, by)):
			continue
		var bub: float = 0.5 + 0.5 * sin(clock * 2.6 + float(i) * 1.93)
		c.draw_circle(Vector2(bx, by), 4.0 + bub * 6.0,
			Color(1.0, 0.66, 0.28, 0.55 + bub * 0.4))
	# the crater green: ash-moss with mow stripes and a basalt rim
	rrect(c, g.grow(16), 108, Color(0.20, 0.17, 0.18))
	rrect(c, g.grow(7), 99, Color(0.32, 0.26, 0.24))
	rrect(c, g, 92, Color(0.24, 0.46, 0.30))
	for i in 10:
		if i % 2 == 0:
			var sx: float = g.position.x + float(i) * g.size.x / 10.0
			c.draw_rect(Rect2(sx, g.position.y + 42, g.size.x / 10.0,
				g.size.y - 84), Color(1, 1, 1, 0.05))
	# scorched patches and ash drifts on the green
	for i in 9:
		var px: float = g.position.x + 90.0 \
			+ fmod(float(i * 149), g.size.x - 180.0)
		var py: float = g.position.y + 60.0 \
			+ fmod(float(i * 83), g.size.y - 120.0)
		c.draw_circle(Vector2(px, py), 26.0 + float(i % 3) * 10.0,
			Color(0.18, 0.20, 0.16, 0.35))
	# heat vents: stone ring, iron grate, glow by state
	for v in vents:
		_draw_vent(c, v)
	# basalt boulders
	for ob in rocks:
		var rp: Vector2 = ob["p"]
		var rr: float = float(ob["r"])
		c.draw_circle(rp + Vector2(4, 7), rr, Color(0, 0, 0, 0.28))
		var rock_pts := PackedVector2Array()
		for k in 9:
			var a2: float = float(k) / 9.0 * TAU
			var wob: float = 1.0 + 0.13 * sin(float(k) * 2.7 + rp.x * 0.05)
			rock_pts.append(rp + Vector2(cos(a2), sin(a2)) * rr * wob)
		c.draw_polygon(rock_pts, PackedColorArray([Color(0.30, 0.28, 0.32)]))
		c.draw_circle(rp + Vector2(-rr * 0.3, -rr * 0.34), rr * 0.42,
			Color(0.42, 0.40, 0.46))
		c.draw_line(rp + Vector2(-rr * 0.5, rr * 0.2),
			rp + Vector2(rr * 0.1, -rr * 0.1), Color(1.0, 0.55, 0.26, 0.7), 3.5, true)
	# tee markers, cup and flag
	c.draw_circle(tee + Vector2(0, -34), 9, accent2())
	c.draw_circle(tee + Vector2(0, 34), 9, accent2())
	c.draw_circle(cup, 23, Color(0.08, 0.10, 0.10))
	c.draw_arc(cup, 23, 0, TAU, 30, Color(1, 1, 1, 0.85), 3.0, true)
	var wave := sin(clock * 5.0) * 5.0
	c.draw_line(cup, cup + Vector2(0, -104), Color(1, 1, 1), 5.0, true)
	c.draw_polygon(PackedVector2Array([cup + Vector2(0, -104),
		cup + Vector2(58, -90 + wave), cup + Vector2(0, -74)]),
		PackedColorArray([accent()]))
	dtext(c, str(hole), cup + Vector2(24, -90), 26, Color.WHITE)
	# aim guide + power bar; dots turn red over a vent about to blow
	if aiming and ball_v.length() <= 4.0 and not sunk and lava_t <= 0.0 \
			and air_t < 0.0:
		var pull := aim_from - aim_to
		if pull.length() > 16.0:
			var dirv := pull.normalized()
			var power := clampf(pull.length() * 4.6, 120.0, 1150.0)
			var reach: float = power * power / (2.0 * FRIC)
			var dots: int = int(clampf(reach / 46.0, 3, 24))
			for i in range(1, dots + 1):
				var q: Vector2 = ball + dirv * float(i) * 46.0
				if not _on_green(q):
					break
				var danger := false
				for v2 in vents:
					if q.distance_to(v2["p"]) <= VENT_R \
							and _time_to_erupt(v2, clock) <= WARN_T + 0.6:
						danger = true
				c.draw_circle(q, 6.5 - float(i) * 0.18,
					Color(1.0, 0.42, 0.32, 0.9) if danger
					else Color(1, 1, 1, 0.82 - float(i) * 0.03))
			rrect(c, Rect2(ball.x - 95, ball.y + 44, 190, 20), 10,
				Color(0, 0, 0, 0.42))
			rrect(c, Rect2(ball.x - 91, ball.y + 48,
				182.0 * power / 1150.0, 12), 6,
				Color(0.45, 0.95, 0.50) if power < 700
				else Color(1.0, 0.55, 0.40))
	for i in trail.size():
		c.draw_circle(trail[i], 4.0 + float(i) * 0.28,
			Color(1, 1, 1, 0.10 + float(i) * 0.012))
	# ball, with launch hop: shadow stays, ball rises and grows
	if not sunk and lava_t <= 0.0:
		var hop: float = 0.0
		var bscale: float = 1.0
		if air_t >= 0.0:
			hop = sin(air_t * PI) * 132.0
			bscale = 1.0 + sin(air_t * PI) * 0.55
		c.draw_circle(ball + Vector2(3, 5), BALL_R * (1.0 - hop / 340.0),
			Color(0, 0, 0, 0.30 - hop / 900.0))
		var bp: Vector2 = ball + Vector2(0, -hop)
		c.draw_circle(bp, BALL_R * bscale, Color.WHITE)
		c.draw_circle(bp + Vector2(-5, -5) * bscale, 5.0 * bscale,
			Color(0.88, 0.90, 0.94))
		c.draw_circle(bp + Vector2(5, 4) * bscale, 3.4 * bscale,
			Color(0.88, 0.90, 0.94))
	if lava_t > 0.0:
		var ring_r: float = 16.0 + (1.25 - lava_t) * 46.0
		c.draw_arc(ball, ring_r, 0, TAU, 30, Color(1.0, 0.72, 0.36, 0.8), 4.5, true)
		c.draw_arc(ball, ring_r * 0.62, 0, TAU, 26,
			Color(1.0, 0.55, 0.26, 0.7), 4.0, true)
	# eruption jets drawn over the green and ball
	for v3 in vents:
		var st3 := _vent_state(v3, clock)
		if int(st3[0]) == 2:
			_draw_jet(c, v3["p"], float(st3[1]))
	# drifting embers
	for i in 18:
		var ex: float = fmod(float(i * 167) + clock * (14.0 + float(i % 5) * 5.0), W())
		var ey: float = H() - fmod(float(i * 113) + clock * 26.0, H() - 90.0)
		c.draw_circle(Vector2(ex, ey), 2.6,
			Color(1.0, 0.68, 0.32, 0.35 + 0.3 * sin(clock * 3.0 + float(i))))
	# vent status / message pill with backing, clear of the HUD
	if msg_t > 0.0 and msg != "":
		rrect(c, Rect2(W() / 2 - 360, 86, 720, 56), 28, Color(0, 0, 0, 0.52))
		dtext(c, msg, Vector2(W() / 2, 115), 32, Color(1.0, 0.95, 0.86))
	else:
		rrect(c, Rect2(W() / 2 - 320, 86, 640, 56), 28, Color(0, 0, 0, 0.46))
		dtext(c, _vent_text(), Vector2(W() / 2, 115), 32, Color.WHITE)
	rrect(c, Rect2(34, H() - 72, 220, 52), 26, Color(0, 0, 0, 0.46))
	dtext(c, "Strokes %d" % strokes, Vector2(144, H() - 45), 30, Color.WHITE)
	# Patch 13: show the par allowance, not just the running total
	var allowance: int = total_par + 6
	for h in range(hole + (1 if sunk else 0), 10):
		allowance += 3 + (1 if h >= 6 else 0)
	rrect(c, Rect2(W() - 360, H() - 72, 326, 52), 26, Color(0, 0, 0, 0.46))
	dtext(c, "Total %d / %d" % [total_strokes + strokes, allowance],
		Vector2(W() - 197, H() - 45), 30, Color.WHITE)

func _draw_vent(c: Control, v: Dictionary) -> void:
	var vp: Vector2 = v["p"]
	var st := _vent_state(v, clock)
	var state_i: int = int(st[0])
	var frac: float = float(st[1])
	# rumble jitter while warning, stronger just before the blast
	var jit := Vector2.ZERO
	if state_i == 1:
		var amp: float = 1.0 + frac * 3.2
		jit = Vector2(sin(clock * 47.0 + vp.x) * amp,
			cos(clock * 53.0 + vp.y) * amp * 0.7)
	var p: Vector2 = vp + jit
	# launch-zone ring: faint idle, pulsing orange when dangerous
	if state_i == 0:
		c.draw_arc(vp, VENT_R, 0, TAU, 40, Color(1.0, 0.62, 0.30, 0.28), 3.5, true)
	elif state_i == 1:
		var pulse: float = 0.55 + 0.45 * sin(clock * (6.0 + frac * 9.0))
		c.draw_arc(vp, VENT_R, 0, TAU, 44,
			Color(1.0, 0.50, 0.22, 0.45 + pulse * 0.5), 5.5, true)
		# countdown arc filling toward the eruption
		c.draw_arc(vp, VENT_R + 11.0, -PI / 2.0,
			-PI / 2.0 + frac * TAU, 44, accent2(), 6.0, true)
	else:
		c.draw_arc(vp, VENT_R, 0, TAU, 44, Color(1.0, 0.72, 0.36, 0.95), 6.0, true)
	# stone ring and iron grate over the glowing throat
	c.draw_circle(p + Vector2(3, 5), 44, Color(0, 0, 0, 0.30))
	c.draw_circle(p, 43, Color(0.34, 0.30, 0.32))
	for k in 8:
		var a: float = float(k) / 8.0 * TAU + 0.4
		c.draw_circle(p + Vector2(cos(a), sin(a)) * 38.0, 8.5,
			Color(0.44, 0.40, 0.43))
	var throat := Color(0.24, 0.10, 0.08)
	if state_i == 1:
		throat = Color(0.55 + frac * 0.45, 0.22 + frac * 0.28, 0.10)
	elif state_i == 2:
		throat = Color(1.0, 0.72, 0.34)
	c.draw_circle(p, 33, throat)
	if state_i > 0:
		c.draw_circle(p, 33.0 + frac * 10.0,
			Color(1.0, 0.58, 0.24, 0.22 + frac * 0.2))
	for i in 4:
		var gy: float = -21.0 + float(i) * 14.0
		var half: float = sqrt(maxf(33.0 * 33.0 - gy * gy, 1.0))
		c.draw_line(p + Vector2(-half, gy), p + Vector2(half, gy),
			Color(0.16, 0.15, 0.18), 7.0, true)
	c.draw_line(p + Vector2(0, -33), p + Vector2(0, 33),
		Color(0.16, 0.15, 0.18), 7.0, true)
	if state_i == 0:
		# faint ember cracks so idle vents still read as vents
		c.draw_line(p + Vector2(-18, 8), p + Vector2(-4, 2),
			Color(1.0, 0.55, 0.26, 0.75), 3.0, true)
		c.draw_line(p + Vector2(6, 14), p + Vector2(20, 6),
			Color(1.0, 0.55, 0.26, 0.65), 3.0, true)

func _draw_jet(c: Control, vp: Vector2, frac: float) -> void:
	# steam column: stacked puffs, tallest mid-eruption
	var height: float = sin(minf(frac * 1.15, 1.0) * PI) * 168.0 + 30.0
	for i in 7:
		var t: float = float(i) / 6.0
		var sway: float = sin(clock * 9.0 + t * 5.0) * 9.0 * t
		var pr: float = 17.0 + t * 30.0
		c.draw_circle(vp + Vector2(sway, -12.0 - t * height), pr,
			Color(0.94, 0.92, 0.90, 0.52 - t * 0.30))
	c.draw_circle(vp + Vector2(0, -16), 24, Color(1.0, 0.80, 0.48, 0.75))

func _sim_putt(pull: Vector2, delay: float) -> float:
	# bot planning: roll the shared physics from a future launch time
	# and price in where the ball parks relative to vent eruptions
	var power := clampf(pull.length() * 4.6, 120.0, 1150.0)
	var p := ball
	var v: Vector2 = pull.normalized() * power
	var dt := 1.0 / 60.0
	var stop_t: float = clock + delay
	for step in 420:
		var res := _phys(p, v, dt)
		p = res[0]
		v = res[1]
		if str(res[2]) == "lava":
			return 1400.0 + delay * 14.0
		if p.distance_to(cup) < 24.0 and v.length() < 520.0:
			return -1000.0 + delay * 12.0
		if v.length() <= 6.0:
			stop_t = clock + delay + float(step) * dt
			break
	var cost: float = p.distance_to(cup) + delay * 15.0
	for vent in vents:
		var d: float = p.distance_to(vent["p"])
		if d <= VENT_R + 16.0:
			# parking on or beside a vent: disastrous if it blows soon,
			# still unwise if the next putt would start above it
			var tte: float = _time_to_erupt(vent, stop_t)
			if tte <= 3.2:
				cost += 620.0 - tte * 90.0
			else:
				cost += 150.0
	return cost

func selftest_step(_i: int) -> void:
	if ball_v.length() > 4.0 or sunk or aiming or lava_t > 0.0 \
			or air_t >= 0.0:
		return
	if bot_pull == Vector2.ZERO:
		# plan once per stop: search launch delay (waiting out an
		# eruption), aim offset and power against the real physics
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

# Menu motif (extracted verbatim from core draw_menu_art, "volcanorim" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	center.y += 30
	# crater green ringed by lava: vents stud the green,
	# one erupting and launching the ball skyward
	var vrp_panel := Rect2(center + Vector2(-196, -152),
		Vector2(392, 304))
	rrect(c, vrp_panel, 30, Color(0.16, 0.09, 0.13))
	# volcano cone with crater glow, lava flow and smoke
	c.draw_polygon(PackedVector2Array([
		center + Vector2(-196, 34), center + Vector2(-92, -62),
		center + Vector2(-30, -128), center + Vector2(30, -128),
		center + Vector2(96, -58), center + Vector2(196, 34)]),
		PackedColorArray([Color(0.24, 0.14, 0.18)]))
	var vrp_glow: float = 0.75 + 0.25 * sin(time_alive * 2.3)
	c.draw_circle(center + Vector2(0, -126), 30,
		Color(1.0, 0.52, 0.22, 0.32 * vrp_glow))
	c.draw_circle(center + Vector2(0, -126), 15,
		Color(1.0, 0.66, 0.30))
	c.draw_polygon(PackedVector2Array([
		center + Vector2(-7, -118), center + Vector2(9, -118),
		center + Vector2(26, -58), center + Vector2(44, -6),
		center + Vector2(20, -6), center + Vector2(8, -60)]),
		PackedColorArray([Color(0.92, 0.42, 0.18, 0.9)]))
	for vrp_k in 4:
		var vrp_sy: float = -140.0 \
			- fmod(time_alive * 15.0 + float(vrp_k) * 24.0, 52.0)
		var vrp_sx: float = sin(time_alive * 0.8
			+ float(vrp_k) * 1.7) * 13.0 + (-140.0 - vrp_sy) * 0.3
		c.draw_circle(center + Vector2(vrp_sx, vrp_sy),
			11.0 + (-140.0 - vrp_sy) * 0.22,
			Color(0.72, 0.68, 0.70, 0.22))
	# lava lake with crust plates and bubbles
	rrect(c, Rect2(center + Vector2(-196, 44), Vector2(392, 108)),
		30, Color(0.62, 0.22, 0.10))
	c.draw_rect(Rect2(center + Vector2(-196, 44), Vector2(392, 80)),
		Color(0.62, 0.22, 0.10))
	for vrp_k2 in 12:
		var vrp_lx: float = -178.0 + float((vrp_k2 * 67) % 356)
		var vrp_ly: float = 58.0 + float((vrp_k2 * 41) % 84)
		if absf(vrp_lx) < 150.0 and vrp_ly < 118.0:
			continue
		var vrp_plate := PackedVector2Array()
		for vrp_pk in 7:
			var vrp_pa: float = float(vrp_pk) / 7.0 * TAU \
				+ float(vrp_k2)
			vrp_plate.append(center + Vector2(
				vrp_lx + cos(vrp_pa) * 19.0,
				vrp_ly + sin(vrp_pa) * 10.0))
		c.draw_polygon(vrp_plate,
			PackedColorArray([Color(0.30, 0.16, 0.14)]))
	for vrp_k3 in 9:
		var vrp_bx: float = -172.0 + float((vrp_k3 * 83) % 344)
		var vrp_by: float = 56.0 + float((vrp_k3 * 53) % 88)
		if absf(vrp_bx) < 146.0 and vrp_by < 116.0:
			continue
		var vrp_bub: float = 0.5 \
			+ 0.5 * sin(time_alive * 2.6 + float(vrp_k3) * 1.93)
		c.draw_circle(center + Vector2(vrp_bx, vrp_by),
			3.5 + vrp_bub * 5.0,
			Color(1.0, 0.66, 0.28, 0.55 + vrp_bub * 0.4))
	# the crater green: basalt rim, ash-moss island
	var vrp_gc: Vector2 = center + Vector2(0, 72)
	var vrp_rim := PackedVector2Array()
	var vrp_green := PackedVector2Array()
	for vrp_gk in 40:
		var vrp_ga: float = float(vrp_gk) / 40.0 * TAU
		vrp_rim.append(vrp_gc + Vector2(cos(vrp_ga) * 178.0,
			sin(vrp_ga) * 70.0))
		vrp_green.append(vrp_gc + Vector2(cos(vrp_ga) * 166.0,
			sin(vrp_ga) * 60.0))
	c.draw_polygon(vrp_rim, PackedColorArray([Color(0.20, 0.17, 0.18)]))
	c.draw_polygon(vrp_green,
		PackedColorArray([Color(0.24, 0.46, 0.30)]))
	for vrp_k4 in 5:
		var vrp_mx: float = -132.0 + float(vrp_k4) * 66.0
		c.draw_line(vrp_gc + Vector2(vrp_mx, -34),
			vrp_gc + Vector2(vrp_mx, 34), Color(1, 1, 1, 0.07), 30.0, true)
	# heat vents: idle, warning and erupting
	var vrp_vents: Array = [
		[Vector2(-104, 58), 0], [Vector2(28, 92), 2],
		[Vector2(116, 50), 1],
	]
	for vrp_vi in vrp_vents.size():
		var vrp_vp: Vector2 = center \
			+ (vrp_vents[vrp_vi][0] as Vector2)
		var vrp_state: int = int(vrp_vents[vrp_vi][1])
		if vrp_state == 1:
			var vrp_pulse: float = 0.55 \
				+ 0.45 * sin(time_alive * 8.0)
			c.draw_arc(vrp_vp, 30, 0, TAU, 32,
				Color(1.0, 0.50, 0.22, 0.45 + vrp_pulse * 0.5), 4.5, true)
			c.draw_arc(vrp_vp, 37, -PI / 2.0,
				-PI / 2.0 + fmod(time_alive * 0.55, 1.0) * TAU,
				32, accent2(), 5.0, true)
		elif vrp_state == 2:
			c.draw_arc(vrp_vp, 30, 0, TAU, 32,
				Color(1.0, 0.72, 0.36, 0.95), 5.0, true)
		else:
			c.draw_arc(vrp_vp, 30, 0, TAU, 32,
				Color(1.0, 0.62, 0.30, 0.30), 3.0, true)
		c.draw_circle(vrp_vp + Vector2(2, 3), 27,
			Color(0, 0, 0, 0.30))
		c.draw_circle(vrp_vp, 26, Color(0.34, 0.30, 0.32))
		for vrp_sk in 8:
			var vrp_sa: float = float(vrp_sk) / 8.0 * TAU + 0.4
			c.draw_circle(vrp_vp + Vector2(cos(vrp_sa),
				sin(vrp_sa)) * 23.0, 5.5, Color(0.44, 0.40, 0.43))
		var vrp_throat := Color(0.24, 0.10, 0.08)
		if vrp_state == 1:
			vrp_throat = Color(0.88, 0.42, 0.12)
		elif vrp_state == 2:
			vrp_throat = Color(1.0, 0.72, 0.34)
		c.draw_circle(vrp_vp, 20, vrp_throat)
		for vrp_gi in 3:
			var vrp_gy: float = -12.0 + float(vrp_gi) * 12.0
			var vrp_half: float = sqrt(maxf(400.0
				- vrp_gy * vrp_gy, 1.0))
			c.draw_line(vrp_vp + Vector2(-vrp_half, vrp_gy),
				vrp_vp + Vector2(vrp_half, vrp_gy),
				Color(0.16, 0.15, 0.18), 5.0, true)
		c.draw_line(vrp_vp + Vector2(0, -20), vrp_vp + Vector2(0, 20),
			Color(0.16, 0.15, 0.18), 5.0, true)
	# basalt boulder and tee markers
	var vrp_rock: Vector2 = center + Vector2(-38, 44)
	c.draw_circle(vrp_rock + Vector2(3, 5), 21, Color(0, 0, 0, 0.28))
	var vrp_rock_pts := PackedVector2Array()
	for vrp_rk in 9:
		var vrp_ra: float = float(vrp_rk) / 9.0 * TAU
		var vrp_wob: float = 1.0 + 0.13 * sin(float(vrp_rk) * 2.7)
		vrp_rock_pts.append(vrp_rock
			+ Vector2(cos(vrp_ra), sin(vrp_ra)) * 21.0 * vrp_wob)
	c.draw_polygon(vrp_rock_pts,
		PackedColorArray([Color(0.30, 0.28, 0.32)]))
	c.draw_circle(vrp_rock + Vector2(-6, -7), 9,
		Color(0.42, 0.40, 0.46))
	c.draw_circle(center + Vector2(-152, 62), 6, accent2())
	c.draw_circle(center + Vector2(-152, 102), 6, accent2())
	c.draw_circle(center + Vector2(-146, 92), 11, Color.WHITE)
	c.draw_circle(center + Vector2(-150, 88), 4,
		Color(0.88, 0.90, 0.94))
	# cup and flag
	var vrp_cup: Vector2 = center + Vector2(152, 84)
	c.draw_circle(vrp_cup, 15, Color(0.08, 0.10, 0.10))
	c.draw_arc(vrp_cup, 15, 0, TAU, 24, Color(1, 1, 1, 0.85), 2.5, true)
	c.draw_line(vrp_cup, vrp_cup + Vector2(0, -68), Color.WHITE, 4.0, true)
	c.draw_polygon(PackedVector2Array([
		vrp_cup + Vector2(0, -68),
		vrp_cup + Vector2(38, -58 + sin(time_alive * 5.0) * 3.5),
		vrp_cup + Vector2(0, -48)]), PackedColorArray([accent()]))
	# eruption jet over the middle vent, ball launched skyward
	var vrp_jet: Vector2 = center + Vector2(28, 92)
	for vrp_ji in 6:
		var vrp_jt: float = float(vrp_ji) / 5.0
		var vrp_sway: float = sin(time_alive * 9.0
			+ vrp_jt * 5.0) * 7.0 * vrp_jt
		c.draw_circle(vrp_jet + Vector2(vrp_sway,
			-10.0 - vrp_jt * 104.0), 13.0 + vrp_jt * 21.0,
			Color(0.94, 0.92, 0.90, 0.50 - vrp_jt * 0.28))
	c.draw_circle(vrp_jet + Vector2(0, -12), 17,
		Color(1.0, 0.80, 0.48, 0.75))
	var vrp_air: float = fmod(time_alive * 0.42, 1.0)
	var vrp_ball: Vector2 = vrp_jet + Vector2(
		-64.0 + vrp_air * 128.0,
		-118.0 - sin(vrp_air * PI) * 44.0)
	for vrp_tk in 5:
		var vrp_tt: float = maxf(vrp_air - float(vrp_tk) * 0.05, 0.0)
		c.draw_circle(vrp_jet + Vector2(-64.0 + vrp_tt * 128.0,
			-118.0 - sin(vrp_tt * PI) * 44.0),
			5.0 - float(vrp_tk) * 0.7, Color(1, 1, 1, 0.35))
	c.draw_circle(vrp_ball, 12, Color.WHITE)
	c.draw_circle(vrp_ball + Vector2(-4, -4), 4,
		Color(0.88, 0.90, 0.94))
	# drifting embers
	for vrp_k5 in 12:
		var vrp_ex: float = -186.0 \
			+ fmod(float(vrp_k5 * 61) + time_alive * 18.0, 372.0)
		var vrp_ey: float = 140.0 \
			- fmod(float(vrp_k5 * 47) + time_alive * 24.0, 260.0)
		c.draw_circle(center + Vector2(vrp_ex, vrp_ey), 2.4,
			Color(1.0, 0.68, 0.32,
				0.35 + 0.3 * sin(time_alive * 3.0 + float(vrp_k5))))
	rrect(c, vrp_panel, 30, Color(0, 0, 0, 0),
		Color(0.10, 0.05, 0.07), 8)
