# Winter Penalty Final — a cup-final shootout in deep snow under
# floodlights. Two honest twists, both visible on screen:
#  1. SNOW RUN-UP: power builds slowly as you trudge through the
#     snow (footprints, spray, a runner who labours). Push past the
#     sweet zone and your FOOTING drains — hold too long and you
#     slip, scuffing the shot weakly toward the middle.
#  2. OVERSIZED GLOVES: the keeper wears comically huge orange
#     mitts. His glove-reach danger ellipse covers most of the
#     goal, shrinking the corners you can beat. A firmer strike
#     shrinks the ellipse (he has less time to get those mitts
#     across), so only a well-placed corner hit with real power
#     beats him. Weak shots are swallowed even in the corners.
extends "res://scripts/core.gd"

const PH_AIM := 0
const PH_RUNUP := 1
const PH_FLIGHT := 2
const PH_RESULT := 3
const PH_DONE := 4

var phase: int = PH_AIM
var clock_t: float = 0.0
var kick_no: int = 1
var kicks_total: int = 6
var goals: int = 0
var target_goals: int = 4
var aiming: bool = false
var aim_pos := Vector2(460, 195)
var power: float = 0.0
var footing: float = 1.0
var slipped: bool = false
var shot_pos := Vector2.ZERO
var shot_power: float = 0.0
var ball_pos := Vector2(640, 545)
var ball_t: float = 0.0
var outcome: int = 0            # 1 goal, 0 miss/post, -1 saved
var outcome_pts: int = 0
var bonus_pts: int = 0
var hit_post: bool = false
var result_text: String = ""
var result_t: float = 0.0
var msg: String = ""
var msg_t: float = 0.0
var flakes: Array = []
var crowd: Array = []
var bot_stage: int = 0
var bot_wait: int = 0

func game_config() -> Dictionary:
	return {
		"title": "Winter Penalty Final",
		"subtitle": "Giant gloves. Deep snow.",
		"howto": "A cup-final shootout in deep snow. The keeper wears comically oversized gloves — the red ellipse is his glove reach, and it covers most of the goal. Only a well-placed corner struck with real power beats those mitts; a weak shot is swallowed even in the corner.\n\nDrag on the goal to place your shot, then press and hold the RUN-UP pad. Snow slows the run-up, so power builds slowly — but push past the sweet zone and your footing drains. Hold too long and you slip, scuffing the shot toward the middle. Release to strike: firmer shots shrink his glove reach.\n\nScore 4 goals from 6 kicks. Top corners and sweet-zone releases pay bonus points.",
		"hint": "Drag aim, hold run-up, release",
		"motif": "winterpenalty",
		"has_levels": true,
		"bg_top": Color(0.055, 0.133, 0.259), "bg_bot": Color(0.161, 0.314, 0.490),
		"accent": Color(1.0, 0.549, 0.149), "accent2": Color(0.451, 0.851, 1.0),
		"panel": Color(0.05, 0.10, 0.20, 0.94),
		"ink": Color(1, 1, 1),
	}

func _goal() -> Rect2:
	return Rect2(370, 140, 540, 290)

func _spot() -> Vector2:
	return Vector2(640, 545)

func _pad() -> Rect2:
	return Rect2(956, 500, 300, 160)

func _snow_depth() -> float:
	return minf(1.45, 1.0 + float(level - 1) * 0.09)

func _glove_scale() -> float:
	return minf(1.16, 1.0 + float(level - 1) * 0.03)

# Glove-reach ellipse radii at a given strike power. At zero power
# the mitts cover nearly the whole goal; a firm strike shrinks the
# reach because he cannot get them across in time.
func _reach(pw: float) -> Vector2:
	var s := _glove_scale()
	return Vector2((318.0 - pw * 108.0) * s, (170.0 - pw * 54.0) * s)

func _ellipse_d(p: Vector2, pw: float) -> float:
	var r := _reach(pw)
	var dx := (p.x - 640.0) / r.x
	var dy := (p.y - 285.0) / r.y
	return sqrt(dx * dx + dy * dy)

func reset_game() -> void:
	kick_no = 1
	goals = 0
	clock_t = 0.0
	msg = ""
	msg_t = 0.0
	flakes.clear()
	crowd.clear()
	var r := RandomNumberGenerator.new()
	r.seed = 15301 + level * 17
	for i in 110:
		flakes.append({"x": r.randf() * 1280.0, "y": r.randf() * 720.0,
			"r": r.randf_range(2.0, 5.0), "v": r.randf_range(38.0, 95.0),
			"ph": r.randf() * TAU})
	var cols: Array[Color] = [Color(0.85, 0.30, 0.32), Color(0.25, 0.55, 0.90),
		Color(0.95, 0.80, 0.35), Color(0.35, 0.75, 0.55), Color(0.92, 0.92, 0.95),
		Color(0.65, 0.45, 0.85)]
	var skins: Array[Color] = [Color(0.62, 0.42, 0.30), Color(0.80, 0.58, 0.42),
		Color(0.92, 0.72, 0.55), Color(0.50, 0.34, 0.24)]
	for i in 36:
		var left_side := i < 18
		var row := (i % 18) / 6
		var col_i := (i % 18) % 6
		crowd.append({
			"x": 58.0 + float(col_i) * 46.0 + r.randf_range(-6.0, 6.0)
				if left_side else 1222.0 - float(col_i) * 46.0 + r.randf_range(-6.0, 6.0),
			"y": 372.0 + float(row) * 62.0 + r.randf_range(-4.0, 4.0),
			"c": cols[r.randi_range(0, 5)], "s": skins[r.randi_range(0, 3)],
			"ph": r.randf() * TAU})
	_new_kick()

func _new_kick() -> void:
	phase = PH_AIM
	aiming = false
	aim_pos = Vector2(460 if kick_no % 2 == 1 else 820, 195)
	power = 0.0
	footing = 1.0
	slipped = false
	ball_pos = _spot()
	ball_t = 0.0
	hit_post = false
	result_text = ""
	bot_stage = 0
	bot_wait = 0
	msg = "Kick %d — mind the giant gloves!" % kick_no
	msg_t = 1.7

# ---------------------------------------------------------------- input
func press(pos: Vector2) -> void:
	pos -= _scene_off()  # Patch Pass 3 viewport
	if phase != PH_AIM:
		return
	if _pad().has_point(pos):
		phase = PH_RUNUP
		power = 0.0
		footing = 1.0
		sfx("tap", 0.9)
		return
	if pos.y > 480.0:
		return
	aiming = true
	aim_pos = _clamp_aim(pos)
	sfx("tap", 1.15)

func drag(pos: Vector2, _rel: Vector2) -> void:
	pos -= _scene_off()  # Patch Pass 3 viewport
	if aiming and phase == PH_AIM:
		aim_pos = _clamp_aim(pos)

func release(_pos: Vector2) -> void:
	if phase == PH_RUNUP:
		_shoot(false)
	elif aiming and phase == PH_AIM:
		aiming = false
		sfx("select", 1.1)

func _clamp_aim(pos: Vector2) -> Vector2:
	return Vector2(clampf(pos.x, 330.0, 950.0), clampf(pos.y, 105.0, 475.0))

func _shoot(did_slip: bool) -> void:
	slipped = did_slip
	shot_power = power
	var scatter_r := 6.0 + power * power * 30.0
	var target := aim_pos
	if did_slip:
		# scuffed: dragged weakly toward the middle, big scatter
		target = aim_pos.lerp(Vector2(640, 350), 0.48)
		scatter_r = 58.0
		shot_power = power * 0.35
	shot_pos = target + Vector2(rng.randf_range(-1.0, 1.0),
		rng.randf_range(-0.7, 0.7)) * scatter_r
	var g := _goal()
	var inside := g.has_point(shot_pos)
	hit_post = inside and (shot_pos.x < g.position.x + 15.0
		or shot_pos.x > g.position.x + g.size.x - 15.0
		or shot_pos.y < g.position.y + 14.0)
	if not inside or hit_post:
		outcome = 0
	elif _ellipse_d(shot_pos, shot_power) < 1.0:
		outcome = -1
	else:
		outcome = 1
	outcome_pts = 0
	bonus_pts = 0
	if outcome == 1:
		outcome_pts = 150 if _ellipse_d(shot_pos, shot_power) > 1.28 else 100
		bonus_pts = int(shot_power * 30.0)
		if power >= 0.68 and power <= 0.90 and not did_slip:
			bonus_pts += 25
	phase = PH_FLIGHT
	ball_t = 0.0
	sfx("shoot", 0.8 + shot_power * 0.45)
	buzz(30)
	burst(_spot() + Vector2(0, 22), Color(0.95, 0.97, 1.0), 18, 220.0)
	if did_slip:
		popup(Vector2(430, 462), "SLIPPED!", Color(1.0, 0.55, 0.45))
		sfx("fail", 0.75)
		buzz(70)
		do_shake(5.0)

func tick_game(delta: float) -> void:
	clock_t += delta
	msg_t = maxf(0.0, msg_t - delta)
	if phase == PH_RUNUP:
		# snow drag: power builds slowly at first, then the legs
		# find some rhythm — deeper snow at higher levels
		power = minf(1.0, power + delta * (0.40 + power * 0.78) / _snow_depth())
		if power > 0.72:
			footing -= delta * (1.45 + float(mini(level, 8)) * 0.16)  # Patch 10: cap footing drain (release window was 0.18s at L25)
			if footing <= 0.0 or power >= 1.0:
				footing = 0.0
				_shoot(true)
		# snow spray from the trudging boots
		if rng.randf() < 0.55:
			burst(_runner_pos() + Vector2(-14, 34), Color(0.95, 0.97, 1.0), 2, 90.0)
	elif phase == PH_FLIGHT:
		ball_t += delta / 0.5
		var t := clampf(ball_t, 0.0, 1.0)
		var e := 1.0 - pow(1.0 - t, 1.8)
		ball_pos = _spot().lerp(shot_pos, e)
		ball_pos.y -= sin(t * PI) * 26.0
		if ball_t >= 1.0:
			_resolve()
	elif phase == PH_RESULT:
		result_t -= delta
		if outcome == -1:
			ball_pos += Vector2(signf(shot_pos.x - 640.0) * 150.0 + 24.0, 210.0) * delta
		elif outcome == 0 and hit_post:
			ball_pos += Vector2(-signf(shot_pos.x - 640.0) * 190.0, 170.0) * delta
		if result_t <= 0.0:
			_after_kick()

func _runner_pos() -> Vector2:
	if phase == PH_RUNUP or phase == PH_FLIGHT or phase == PH_RESULT:
		var t := clampf(power / 0.9, 0.0, 1.0)
		return Vector2(lerpf(352.0, 578.0, t * t * (3.0 - 2.0 * t)), 552.0)
	return Vector2(352.0, 552.0)

func _resolve() -> void:
	phase = PH_RESULT
	result_t = 1.0
	var pop := Vector2(clampf(shot_pos.x, 470.0, 810.0),
		maxf(shot_pos.y - 66.0, 205.0))
	if outcome == 1:
		goals += 1
		result_text = "GOAL!"
		add_score(outcome_pts, pop, accent2())
		if bonus_pts > 0:
			add_score(bonus_pts)
			popup(Vector2(190, 438), "Power bonus +%d" % bonus_pts, accent())
		burst(shot_pos, accent2(), 28, 330.0)
		burst(shot_pos, Color.WHITE, 18, 240.0)
		sfx("success", 1.05)
		sfx("collect", 1.3)
		buzz(45)
	elif outcome == -1:
		result_text = "SAVED BY THE MITTS!"
		popup(pop, "Those gloves cover everything!", Color.WHITE)
		burst(shot_pos, accent(), 16, 230.0)
		sfx("hit", 0.8)
		do_shake(4.0)
	else:
		result_text = "OFF THE POST!" if hit_post else "WIDE!"
		popup(pop, "Clang! Too much power." if hit_post else "Into the snowdrift!",
			Color.WHITE)
		if hit_post:
			sfx("bounce", 0.7)
			do_shake(5.0)
			burst(shot_pos, Color(1, 0.9, 0.5), 16, 260.0)
		else:
			sfx("fail", 1.1)

func _after_kick() -> void:
	var remaining := kicks_total - kick_no
	if goals + remaining < target_goals:
		phase = PH_DONE
		game_over(false, "%d goals — the final needed %d. Corners, struck firmly, beat the mitts." % [goals, target_goals])
		return
	if kick_no >= kicks_total:
		phase = PH_DONE
		if goals >= target_goals:
			game_over(true, "Winter champions! %d goals past the giant gloves." % goals)
		else:
			game_over(false, "%d goals — you needed %d. Mind your footing in the snow." % [goals, target_goals])
		return
	kick_no += 1
	_new_kick()

func hud_text() -> String:
	return "Kick %d/6 • G%d/4" % [kick_no, goals]

# ---------------------------------------------------------------- drawing
func _draw_glove(c: Control, p: Vector2, r: float, flip: float) -> void:
	# comically oversized orange mitt with stubby fingers
	for i in 4:
		var fx := p.x + flip * (float(i) - 1.5) * r * 0.42
		c.draw_circle(Vector2(fx, p.y - r * 0.88), r * 0.34, accent().darkened(0.08))
	c.draw_circle(p + Vector2(flip * r * 0.95, r * 0.18), r * 0.40,
		accent().darkened(0.08))
	c.draw_circle(p, r, accent())
	c.draw_arc(p, r, 0, TAU, 36, accent().darkened(0.35), 4.0, true)
	c.draw_circle(p + Vector2(-r * 0.32, -r * 0.38), r * 0.30,
		Color(1, 1, 1, 0.35))
	rrect(c, Rect2(p + Vector2(-r * 0.72, r * 0.62), Vector2(r * 1.44, r * 0.42)),
		int(r * 0.18), Color(0.16, 0.20, 0.34))

func _draw_keeper(c: Control, center: Vector2, glove_l: Vector2,
		glove_r: Vector2, glove_rad: float) -> void:
	var skin := Color(0.80, 0.58, 0.42)
	var shirt := Color(0.16, 0.62, 0.42)
	var bounce := absf(sin(clock_t * 4.4)) * 5.0 if phase == PH_AIM else 0.0
	var top := center + Vector2(0, -58 - bounce)
	# legs in snow trousers, boots buried in drifts
	c.draw_line(center + Vector2(-11, 22), center + Vector2(-40, 92),
		Color(0.14, 0.16, 0.28), 17.0, true)
	c.draw_line(center + Vector2(11, 22), center + Vector2(40, 92),
		Color(0.14, 0.16, 0.28), 17.0, true)
	c.draw_circle(center + Vector2(-42, 98), 15, Color(0.95, 0.97, 1.0))
	c.draw_circle(center + Vector2(42, 98), 15, Color(0.95, 0.97, 1.0))
	# arms out to the giant mitts
	c.draw_line(top + Vector2(-28, 14), glove_l, shirt.darkened(0.18), 16.0, true)
	c.draw_line(top + Vector2(28, 14), glove_r, shirt.darkened(0.18), 16.0, true)
	rrect(c, Rect2(top + Vector2(-34, 0), Vector2(68, 70)), 16, shirt,
		Color(1, 1, 1, 0.55), 2)
	c.draw_circle(top + Vector2(0, 32), 13, Color(1.0, 0.85, 0.35))
	c.draw_circle(top + Vector2(0, 32), 7, accent())
	# scarf + bobble hat
	var head := top + Vector2(0, -28)
	c.draw_circle(head, 25, skin)
	c.draw_arc(head + Vector2(0, -6), 25, PI, TAU, 20, Color(0.85, 0.25, 0.30), 15.0, true)
	c.draw_circle(head + Vector2(0, -36), 10, Color(0.97, 0.97, 0.97))
	rrect(c, Rect2(head + Vector2(-26, 12), Vector2(52, 15)), 7,
		Color(0.85, 0.25, 0.30))
	c.draw_line(head + Vector2(18, 24),
		head + Vector2(26 + sin(clock_t * 5.0) * 4.0, 52),
		Color(0.85, 0.25, 0.30), 11.0, true)
	c.draw_circle(head + Vector2(-9, -2), 3.5, Color(0.10, 0.10, 0.14))
	c.draw_circle(head + Vector2(9, -2), 3.5, Color(0.10, 0.10, 0.14))
	c.draw_arc(head + Vector2(0, 8), 9, 0.15 * PI, 0.85 * PI, 14,
		Color(0.35, 0.18, 0.12), 3.5, true)
	# breath puff in the cold
	var bp := head + Vector2(30 + fmod(clock_t * 22.0, 26.0), 6)
	c.draw_circle(bp, 6.0 + fmod(clock_t * 22.0, 26.0) * 0.35,
		Color(1, 1, 1, 0.35))
	_draw_glove(c, glove_l, glove_rad, -1.0)
	_draw_glove(c, glove_r, glove_rad, 1.0)

func _keeper_pose() -> Array:
	# [body center, left glove, right glove] — idle gloves wide;
	# on the shot he hurls the near mitt to the ellipse boundary
	# (covering the ball if it is inside his reach).
	var base := Vector2(640, 352)
	var sway := sin(clock_t * 2.6) * 14.0
	if phase == PH_AIM or phase == PH_RUNUP:
		return [base + Vector2(sway * 0.4, 0),
			Vector2(640 - 168 + sway, 268), Vector2(640 + 168 + sway, 268)]
	var t := clampf(ball_t, 0.0, 1.0)
	var e := 1.0 - pow(1.0 - t, 2.0)
	var d := maxf(_ellipse_d(shot_pos, shot_power), 0.001)
	var edge := Vector2(640, 285) + (shot_pos - Vector2(640, 285)) / d
	var near := shot_pos if outcome == -1 else edge
	var side := signf(shot_pos.x - 640.0)
	if side == 0.0:
		side = 1.0
	var body := base.lerp(Vector2(640 + side * 120.0, 330), e)
	var gl := Vector2(472, 268).lerp(near if side < 0.0 else Vector2(560, 300), e)
	var gr := Vector2(808, 268).lerp(near if side > 0.0 else Vector2(720, 300), e)
	return [body, gl, gr]

func _draw_runner(c: Control) -> void:
	var p := _runner_pos()
	var running := phase == PH_RUNUP
	var stride := sin(clock_t * (7.0 + power * 6.0)) if running else 0.0
	var lean := power * 14.0 if running else 0.0
	var wobble := 0.0
	if running and footing < 0.55:
		wobble = sin(clock_t * 16.0) * (0.55 - footing) * 26.0
	if slipped and (phase == PH_FLIGHT or phase == PH_RESULT):
		# flat on his back in the snow, legs in the air
		c.draw_line(p + Vector2(-34, 30), p + Vector2(26, 22),
			Color(0.85, 0.25, 0.30), 19.0, true)
		c.draw_circle(p + Vector2(-48, 26), 16, Color(0.62, 0.42, 0.30))
		c.draw_line(p + Vector2(24, 24), p + Vector2(52, -16),
			Color(0.14, 0.16, 0.28), 13.0, true)
		c.draw_line(p + Vector2(24, 28), p + Vector2(66, 2),
			Color(0.14, 0.16, 0.28), 13.0, true)
		c.draw_circle(p + Vector2(54, -18), 9, Color(0.10, 0.10, 0.14))
		c.draw_circle(p + Vector2(68, 0), 9, Color(0.10, 0.10, 0.14))
		return
	var hip := p + Vector2(lean + wobble, -6)
	var shoulder := hip + Vector2(lean * 0.7, -44)
	# legs churning through the snow
	c.draw_line(hip, p + Vector2(stride * 30.0, 34), Color(0.14, 0.16, 0.28), 14.0, true)
	c.draw_line(hip, p + Vector2(-stride * 30.0, 34), Color(0.20, 0.22, 0.38), 14.0, true)
	c.draw_circle(p + Vector2(stride * 30.0, 38), 9, Color(0.10, 0.10, 0.14))
	c.draw_circle(p + Vector2(-stride * 30.0, 38), 9, Color(0.10, 0.10, 0.14))
	# torso, arms pumping (windmilling when footing goes)
	c.draw_line(hip, shoulder, Color(0.85, 0.25, 0.30), 22.0, true)
	var arm_swing := stride * 26.0
	if running and footing < 0.55:
		arm_swing = sin(clock_t * 18.0) * 34.0
	c.draw_line(shoulder, shoulder + Vector2(arm_swing, 30),
		Color(0.72, 0.20, 0.25), 12.0, true)
	c.draw_line(shoulder, shoulder + Vector2(-arm_swing, 30),
		Color(0.72, 0.20, 0.25), 12.0, true)
	var head := shoulder + Vector2(4, -20)
	c.draw_circle(head, 17, Color(0.62, 0.42, 0.30))
	c.draw_arc(head + Vector2(0, -4), 17, PI, TAU, 16, accent2().darkened(0.15), 11.0, true)
	c.draw_circle(head + Vector2(0, -24), 7, Color(0.97, 0.97, 0.97))

func _draw_ball(c: Control, p: Vector2, r: float) -> void:
	c.draw_circle(p + Vector2(0, r * 0.75), r * 0.95, Color(0.10, 0.18, 0.34, 0.35))
	c.draw_circle(p, r, Color(0.99, 0.60, 0.16))
	c.draw_arc(p, r, 0, TAU, 32, Color(0.70, 0.36, 0.06), 2.5, true)
	var spin := clock_t * 1.2 + ball_t * 12.0
	c.draw_circle(p, r * 0.32, Color(0.14, 0.20, 0.38))
	for i in 5:
		var a := spin + i * TAU / 5.0
		c.draw_circle(p + Vector2(cos(a), sin(a)) * r * 0.78, r * 0.18,
			Color(0.14, 0.20, 0.38))
	c.draw_circle(p + Vector2(-r * 0.36, -r * 0.42), r * 0.20,
		Color(1, 1, 1, 0.85))

# Patch Pass 3 viewport: fixed 1280x720 scene centred on tall/wide/
# tablet screens. draw_game draws at +_scene_off(), press/drag/release
# subtract it, and burst/popup positions (scene coords) gain it here.
# Strict no-op at base size, where ox() == oy() == 0.
func _scene_off() -> Vector2:
	return Vector2(ox(), oy())
func burst(pos: Vector2, color: Color, count: int = 18,
		speed: float = 260.0) -> void:
	super.burst(pos + _scene_off(), color, count, speed)
func popup(pos: Vector2, text: String,
		color: Color = Color(1, 0.9, 0.4)) -> void:
	super.popup(pos + _scene_off(), text, color)

func draw_game(c: Control) -> void:
	if ox() > 0.0 or oy() > 0.0:
		# stretch night sky + snow pitch to the screen edges
		c.draw_rect(Rect2(0, 96 + oy(), W(), 250), Color(0.10, 0.20, 0.42))
		c.draw_rect(Rect2(0, 430 + oy(), W(), H() - 430 - oy()),
			Color(0.90, 0.94, 1.0))
	c.draw_set_transform(scene_off(), 0.0, Vector2.ONE)
	var w := 1280.0  # fixed scene width, Patch Pass 3
	var h := 720.0  # fixed scene height, Patch Pass 3
	var g := _goal()
	# --- night sky, moon, floodlights
	c.draw_rect(Rect2(0, 96, w, 250), Color(0.10, 0.20, 0.42))
	c.draw_circle(Vector2(640, 122), 26, Color(0.95, 0.96, 0.90))
	c.draw_circle(Vector2(630, 116), 22, Color(0.10, 0.20, 0.42))
	for side in 2:
		var fx := 70.0 if side == 0 else w - 70.0
		c.draw_line(Vector2(fx, 330), Vector2(fx, 150), Color(0.22, 0.26, 0.36), 10.0, true)
		rrect(c, Rect2(fx - 42, 108, 84, 44), 8, Color(0.16, 0.20, 0.30))
		for i in 6:
			c.draw_circle(Vector2(fx - 26 + (i % 3) * 26, 121 + (i / 3) * 18),
				8, Color(1.0, 0.96, 0.80))
		c.draw_polygon(PackedVector2Array([Vector2(fx, 152),
			Vector2(640 + (240.0 if side == 0 else -240.0), 470),
			Vector2(640 + (-60.0 if side == 0 else 60.0), 470)]),
			PackedColorArray([Color(1.0, 0.96, 0.75, 0.07)]))
	# distant snowy rooftops behind the stands
	for i in 7:
		var bx := float(i) * 190.0 - 40.0
		var bh := 66.0 + float((i * 37) % 3) * 26.0
		c.draw_rect(Rect2(bx, 346 - bh, 170, bh), Color(0.13, 0.22, 0.40))
		c.draw_polygon(PackedVector2Array([Vector2(bx - 6, 346 - bh),
			Vector2(bx + 85, 316 - bh), Vector2(bx + 176, 346 - bh)]),
			PackedColorArray([Color(0.92, 0.95, 1.0)]))
		for k in 4:
			c.draw_rect(Rect2(bx + 22 + (k % 2) * 74, 330 - bh + (k / 2) * 30, 20, 16),
				Color(1.0, 0.82, 0.45, 0.9))
	# --- snow pitch
	c.draw_rect(Rect2(0, 430, w, h - 430), Color(0.90, 0.94, 1.0))
	for i in 8:
		c.draw_rect(Rect2(i * w / 8.0, 430, w / 8.0, h - 430),
			Color(0.92, 0.95, 1.0) if i % 2 == 0 else Color(0.86, 0.91, 0.99))
	c.draw_polygon(PackedVector2Array([Vector2(250, 448), Vector2(1030, 448),
		Vector2(1160, 720), Vector2(120, 720)]),
		PackedColorArray([Color(0.94, 0.97, 1.0)]))
	var chalk := Color(0.30, 0.55, 0.95, 0.85)
	c.draw_line(Vector2(250, 448), Vector2(1030, 448), chalk, 5.0, true)
	c.draw_line(Vector2(250, 448), Vector2(120, 720), chalk, 5.0, true)
	c.draw_line(Vector2(1030, 448), Vector2(1160, 720), chalk, 5.0, true)
	c.draw_arc(_spot() + Vector2(0, 24), 112, PI * 0.08, PI * 0.92, 36, chalk, 5.0, true)
	c.draw_circle(_spot() + Vector2(0, 28), 7, chalk)
	# drifts piled in the bottom corners
	for side in 2:
		var dc := Vector2(96 if side == 0 else w - 96, 688)
		for i in 4:
			c.draw_circle(dc + Vector2(float(i - 2) * 52.0, -float(i % 2) * 16.0),
				52.0 - float(i) * 6.0, Color(0.96, 0.98, 1.0))
	# footprints along the run-up lane
	for i in 9:
		var fx2 := 330.0 + float(i) * 32.0
		var fy2 := 596.0 + (10.0 if i % 2 == 0 else -6.0)
		var trod := phase != PH_AIM and _runner_pos().x > fx2
		c.draw_circle(Vector2(fx2, fy2), 9, Color(0.72, 0.82, 0.98, 0.9 if trod else 0.45))
	# --- crowd in scarves, either side
	for fan in crowd:
		var bounce := absf(sin(clock_t * 4.6 + float(fan["ph"]))) * 6.0
		var kp := Vector2(float(fan["x"]), float(fan["y"]) - bounce)
		rrect(c, Rect2(kp + Vector2(-16, -4), Vector2(32, 40)), 11, fan["c"])
		c.draw_circle(kp + Vector2(0, -20), 15, fan["s"])
		c.draw_arc(kp + Vector2(0, -24), 15, PI, TAU, 14, fan["c"], 9.0, true)
		rrect(c, Rect2(kp + Vector2(-15, -10), Vector2(30, 9)), 4,
			(fan["c"] as Color).lightened(0.35))
		c.draw_line(kp + Vector2(-14, 4), kp + Vector2(-27, -20), fan["s"], 9.0, true)
		c.draw_line(kp + Vector2(14, 4), kp + Vector2(27, -20), fan["s"], 9.0, true)
	# --- the goal
	c.draw_rect(g, Color(0.07, 0.16, 0.34, 0.85))
	for i in range(1, 12):
		var x := g.position.x + i * g.size.x / 12.0
		c.draw_line(Vector2(x, g.position.y), Vector2(x, g.position.y + g.size.y),
			Color(1, 1, 1, 0.28), 2.0, true)
	for i in range(1, 6):
		var y := g.position.y + i * g.size.y / 6.0
		c.draw_line(Vector2(g.position.x, y), Vector2(g.position.x + g.size.x, y),
			Color(1, 1, 1, 0.24), 2.0, true)
	# glove-reach danger ellipse: the corners outside it are beatable
	if phase == PH_AIM or phase == PH_RUNUP:
		var pw := power if phase == PH_RUNUP else 0.0
		var r := _reach(pw)
		var pts := PackedVector2Array()
		for i in 44:
			var a := TAU * float(i) / 44.0
			pts.append(Vector2(640 + cos(a) * r.x, 285 + sin(a) * r.y))
		c.draw_polygon(pts, PackedColorArray([Color(0.95, 0.30, 0.25, 0.20)]))
		var edge := PackedVector2Array(pts)
		edge.append(pts[0])
		c.draw_polyline(edge, Color(0.98, 0.42, 0.32, 0.85), 4.0, true)
		# beatable corner markers
		for cx2 in [408.0, 872.0]:
			for cy2 in [178.0, 392.0]:
				var beatable := _ellipse_d(Vector2(cx2, cy2), pw) >= 1.0
				c.draw_arc(Vector2(cx2, cy2), 21, 0, TAU, 28,
					Color(0.35, 0.95, 0.55, 0.95) if beatable
					else Color(1, 1, 1, 0.30), 4.5, true)
	# keeper + giant mitts
	var pose := _keeper_pose()
	_draw_keeper(c, pose[0], pose[1], pose[2], 47.0)
	# frame with snow piled on the bar
	var frame_col := Color(0.98, 0.98, 0.99)
	c.draw_line(g.position + Vector2(0, g.size.y + 6), g.position + Vector2(0, -4),
		frame_col, 13.0, true)
	c.draw_line(g.position + Vector2(g.size.x, g.size.y + 6),
		g.position + Vector2(g.size.x, -4), frame_col, 13.0, true)
	c.draw_line(g.position + Vector2(-8, 0), g.position + Vector2(g.size.x + 8, 0),
		frame_col, 13.0, true)
	for i in 9:
		c.draw_circle(g.position + Vector2(20.0 + float(i) * 62.0, -12),
			17.0 - float(i % 3) * 3.0, Color(0.96, 0.98, 1.0))
	# sign plate
	rrect(c, Rect2(478, 100, 324, 40), 18, Color(0, 0, 0, 0.55))
	dtext(c, "WINTER FINAL", Vector2(640, 120), 29, Color(0.75, 0.92, 1.0))
	# --- left panel: glove reach
	var lp := Rect2(24, 116, 300, 158)
	rrect(c, lp, 18, Color(0, 0, 0, 0.55))
	dtext(c, "GLOVE REACH", Vector2(174, 142), 26, accent())
	var pw_now := power if phase == PH_RUNUP else 0.0
	var cover := clampf(_reach(pw_now).x / 270.0, 0.0, 1.0)
	var gbar := Rect2(48, 162, 252, 26)
	rrect(c, gbar, 13, Color(1, 1, 1, 0.22))
	rrect(c, Rect2(gbar.position, Vector2(gbar.size.x * cover, 26)), 13,
		Color(0.95, 0.35, 0.25))
	dtext(c, "Covers %d%% of the goal" % int(cover * 100.0), Vector2(174, 214),
		21, Color(1.0, 0.78, 0.66))
	dtext(c, "Strike firm to shrink it", Vector2(174, 248), 25, Color.WHITE, false)
	# --- right panel: snow + footing status
	var rp := Rect2(956, 116, 300, 158)
	rrect(c, rp, 18, Color(0, 0, 0, 0.55))
	dtext(c, "SNOW DEPTH", Vector2(1106, 142), 26, accent2())
	var sbar := Rect2(980, 162, 252, 26)
	rrect(c, sbar, 13, Color(1, 1, 1, 0.22))
	rrect(c, Rect2(sbar.position,
		Vector2(sbar.size.x * clampf(_snow_depth() / 1.6, 0.0, 1.0), 26)), 13,
		accent2())
	var snow_txt := "Ankle deep" if level <= 1 else \
		("Knee deep!" if level <= 3 else "Waist deep!!")
	dtext(c, snow_txt, Vector2(1106, 214), 27, accent2())
	dtext(c, "Goals %d of %d needed" % [goals, target_goals],
		Vector2(1106, 248), 25, Color.WHITE, false)
	# kick pips under the left panel
	for i in kicks_total:
		var p := Vector2(84.0 + float(i) * 40.0, 300)
		var done := i + 1 < kick_no or phase == PH_DONE
		var cur := i + 1 == kick_no and phase != PH_DONE
		c.draw_circle(p, 14, accent2() if cur else
			(Color(1, 1, 1, 0.75) if done else Color(1, 1, 1, 0.28)))
		dtext(c, str(i + 1), p, 21, Color(0.08, 0.16, 0.30))
	# --- aim reticle + dotted path
	if phase == PH_AIM or phase == PH_RUNUP:
		for k in range(1, 13):
			var t := float(k) / 15.0
			c.draw_circle(_spot().lerp(aim_pos, t), 6.5 - t * 2.5,
				Color(Color(1.0, 0.85, 0.40), 0.9 - t * 0.4))
		var d_now := _ellipse_d(aim_pos, pw_now)
		var ring_col := Color(0.35, 0.95, 0.55) if d_now >= 1.0 else \
			Color(0.98, 0.42, 0.32)
		c.draw_arc(aim_pos, 26, 0, TAU, 36, ring_col, 4.5, true)
		c.draw_circle(aim_pos, 6, Color.WHITE)
		var aim_label := aim_pos + Vector2(0, -46)
		if aim_label.y < 156.0:
			aim_label.y = aim_pos.y + 54.0
		aim_label.x = clampf(aim_label.x, 440.0, 840.0)
		dtext(c, "BEATS THE MITTS" if d_now >= 1.0 else "INSIDE GLOVE REACH",
			aim_label, 23, ring_col)
	# runner + ball
	_draw_runner(c)
	var br := 29.0
	if phase == PH_FLIGHT:
		br = lerpf(29.0, 17.0, clampf(ball_t, 0.0, 1.0))
	elif phase == PH_RESULT:
		br = 17.0
	_draw_ball(c, ball_pos if phase != PH_AIM and phase != PH_RUNUP else _spot(), br)
	if phase == PH_AIM and not aiming:
		c.draw_arc(_spot(), 45.0 + sin(clock_t * 5.0) * 4.0, 0, TAU, 40,
			Color(Color(1.0, 0.85, 0.40), 0.85), 4.0, true)
	# --- bottom-left meters: power (with sweet zone) + footing
	var mp := Rect2(24, 486, 300, 174)
	rrect(c, mp, 18, Color(0, 0, 0, 0.55))
	dtext(c, "POWER", Vector2(174, 512), 26, Color(1.0, 0.88, 0.50))
	var pbar := Rect2(48, 528, 252, 28)
	rrect(c, pbar, 14, Color(1, 1, 1, 0.22))
	# sweet zone band
	rrect(c, Rect2(pbar.position + Vector2(pbar.size.x * 0.68, 0),
		Vector2(pbar.size.x * 0.22, 28)), 8, Color(0.35, 0.95, 0.55, 0.45))
	if power > 0.02:
		var pcol := Color(0.35, 0.95, 0.55) if power >= 0.68 and power <= 0.90 \
			else (Color(0.98, 0.42, 0.32) if power > 0.90 else accent2())
		rrect(c, Rect2(pbar.position, Vector2(pbar.size.x * power, 28)), 14, pcol)
	dtext(c, "FOOTING", Vector2(174, 584), 26, Color(1.0, 0.88, 0.50))
	var fbar := Rect2(48, 600, 252, 28)
	rrect(c, fbar, 14, Color(1, 1, 1, 0.22))
	if footing > 0.02:
		var fcol := Color(0.35, 0.95, 0.55) if footing > 0.55 else \
			(Color(1.0, 0.80, 0.30) if footing > 0.25 else Color(0.98, 0.42, 0.32))
		rrect(c, Rect2(fbar.position, Vector2(fbar.size.x * footing, 28)), 14, fcol)
	var foot_txt := "Firm snow" if footing > 0.55 else \
		("Slipping..." if footing > 0.0 else "DOWN!")
	dtext(c, foot_txt, Vector2(174, 644), 25, Color.WHITE, false)
	# --- RUN-UP pad (hold)
	var pad := _pad()
	var pad_col := Color(0.16, 0.55, 0.34, 0.92)
	var pad_txt := "HOLD: RUN-UP"
	if phase == PH_RUNUP:
		pad_col = Color(0.35, 0.95, 0.55, 0.95) if power >= 0.68 and power <= 0.90 \
			else (Color(0.95, 0.35, 0.25, 0.95) if footing < 0.4
			else Color(0.85, 0.55, 0.16, 0.95))
		pad_txt = "RELEASE TO STRIKE!" if power >= 0.55 else "TRUDGING..."
	elif phase != PH_AIM:
		pad_col = Color(0.25, 0.30, 0.42, 0.85)
		pad_txt = "RUN-UP"
	rrect(c, pad, 26, pad_col, Color(1, 1, 1, 0.65), 3)
	dtext(c, pad_txt, pad.get_center() + Vector2(0, -18), 31, Color.WHITE)
	dtext(c, "snow slows you down", pad.get_center() + Vector2(0, 26), 25,
		Color(1, 1, 1, 0.9), false)
	# --- result / message banner below the goal
	if phase == PH_RESULT and result_text != "":
		rrect(c, Rect2(390, 442, 500, 66), 24, Color(0, 0, 0, 0.52))
		dtext(c, result_text, Vector2(640, 475), 44,
			Color(0.45, 1.0, 0.62) if outcome == 1 else Color(1.0, 0.85, 0.40))
	elif msg_t > 0.0 and msg != "":
		rrect(c, Rect2(390, 448, 500, 52), 24, Color(0, 0, 0, 0.55))
		dtext(c, msg, Vector2(640, 474), 27, Color(0.75, 0.92, 1.0))
	# falling snow over everything
	for f in flakes:
		var fy := fmod(float(f["y"]) + clock_t * float(f["v"]), 720.0)
		var fx3 := float(f["x"]) + sin(clock_t * 1.4 + float(f["ph"])) * 16.0
		c.draw_circle(Vector2(fx3, fy), float(f["r"]), Color(1, 1, 1, 0.75))
	c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

func selftest_step(_i: int) -> void:
	bot_wait += 1
	# play the twist: place a top corner, trudge through the snow
	# and release inside the sweet zone before the footing goes
	if phase == PH_AIM:
		if bot_stage == 0 and bot_wait >= 16:
			var tx := 448.0 if kick_no % 2 == 1 else 832.0
			press(_scene_off() + (Vector2(tx, 192)))
			bot_stage = 1
			bot_wait = 0
		elif bot_stage == 1 and bot_wait >= 5:
			release(_scene_off() + (aim_pos))
			bot_stage = 2
			bot_wait = 0
		elif bot_stage == 2 and bot_wait >= 7:
			press(_scene_off() + (_pad().get_center()))
			bot_stage = 3
			bot_wait = 0
	elif phase == PH_RUNUP and bot_stage == 3 and power >= 0.80:
		release(_scene_off() + (_pad().get_center()))
		bot_stage = 4

# Menu motif (extracted verbatim from core draw_menu_art, "winterpenalty" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	center.y += 30
	# snow final: goal with the red glove-reach ellipse,
	# keeper in giant orange mitts, ball in the corner
	var wpf_panel := Rect2(center + Vector2(-196, -152),
		Vector2(392, 304))
	rrect(c, wpf_panel, 30, Color(0.10, 0.20, 0.42))
	# moon + floodlight glows
	c.draw_circle(center + Vector2(150, -118), 20,
		Color(0.95, 0.96, 0.90))
	c.draw_circle(center + Vector2(142, -124), 17,
		Color(0.10, 0.20, 0.42))
	for wpf_side in [-1.0, 1.0]:
		var wpf_fx: float = wpf_side * 158.0
		c.draw_line(center + Vector2(wpf_fx, -20),
			center + Vector2(wpf_fx, -112),
			Color(0.22, 0.26, 0.36), 7.0, true)
		rrect(c, Rect2(center + Vector2(wpf_fx - 30, -140),
			Vector2(60, 32)), 6, Color(0.16, 0.20, 0.30))
		for wpf_i in 6:
			c.draw_circle(center + Vector2(
				wpf_fx - 18.0 + float(wpf_i % 3) * 18.0,
				-131.0 + float(wpf_i / 3) * 13.0), 6.0,
				Color(1.0, 0.96, 0.80))
		c.draw_polygon(PackedVector2Array([
			center + Vector2(wpf_fx, -108),
			center + Vector2(wpf_side * 40.0, 96),
			center + Vector2(-wpf_side * 90.0, 96)]),
			PackedColorArray([Color(1.0, 0.96, 0.75, 0.08)]))
	# snowy rooftops behind the goal
	for wpf_k in 3:
		var wpf_bx: float = -196.0 + float(wpf_k) * 140.0
		var wpf_bh: float = 52.0 + float(wpf_k % 2) * 22.0
		c.draw_rect(Rect2(center + Vector2(wpf_bx, 44.0 - wpf_bh),
			Vector2(126, wpf_bh)), Color(0.13, 0.22, 0.40))
		c.draw_polygon(PackedVector2Array([
			center + Vector2(wpf_bx - 5, 44.0 - wpf_bh),
			center + Vector2(wpf_bx + 63, 20.0 - wpf_bh),
			center + Vector2(wpf_bx + 131, 44.0 - wpf_bh)]),
			PackedColorArray([Color(0.92, 0.95, 1.0)]))
		for wpf_w in 4:
			c.draw_rect(Rect2(center + Vector2(
				wpf_bx + 18.0 + float(wpf_w % 2) * 58.0,
				30.0 - wpf_bh + float(wpf_w / 2) * 24.0),
				Vector2(16, 13)), Color(1.0, 0.82, 0.45, 0.9))
	# snow pitch with drifts and footprints
	c.draw_rect(Rect2(center + Vector2(-196, 44),
		Vector2(392, 108)), Color(0.90, 0.94, 1.0))
	c.draw_polygon(PackedVector2Array([
		center + Vector2(-150, 58), center + Vector2(150, 58),
		center + Vector2(196, 152), center + Vector2(-196, 152)]),
		PackedColorArray([Color(0.94, 0.97, 1.0)]))
	for wpf_k2 in 5:
		c.draw_circle(center + Vector2(
			-152.0 + float(wpf_k2) * 76.0,
			128.0 - float(wpf_k2 % 2) * 10.0),
			24.0 - float(wpf_k2 % 3) * 4.0,
			Color(0.96, 0.98, 1.0))
	for wpf_k3 in 6:
		c.draw_circle(center + Vector2(
			-118.0 + float(wpf_k3) * 24.0,
			128.0 + (7.0 if wpf_k3 % 2 == 0 else -4.0)), 6.5,
			Color(0.72, 0.82, 0.98, 0.8))
	# the goal
	var wpf_goal := Rect2(center + Vector2(-128, -86),
		Vector2(256, 142))
	c.draw_rect(wpf_goal, Color(0.07, 0.16, 0.34, 0.88))
	for wpf_i2 in range(1, 8):
		var wpf_nx: float = wpf_goal.position.x \
			+ float(wpf_i2) * wpf_goal.size.x / 8.0
		c.draw_line(Vector2(wpf_nx, wpf_goal.position.y),
			Vector2(wpf_nx, wpf_goal.position.y + wpf_goal.size.y),
			Color(1, 1, 1, 0.28), 2.0, true)
	for wpf_i3 in range(1, 4):
		var wpf_ny: float = wpf_goal.position.y \
			+ float(wpf_i3) * wpf_goal.size.y / 4.0
		c.draw_line(Vector2(wpf_goal.position.x, wpf_ny),
			Vector2(wpf_goal.position.x + wpf_goal.size.x, wpf_ny),
			Color(1, 1, 1, 0.24), 2.0, true)
	# red glove-reach ellipse + beatable corner markers
	var wpf_ell := PackedVector2Array()
	for wpf_i4 in 40:
		var wpf_a: float = TAU * float(wpf_i4) / 40.0
		wpf_ell.append(center + Vector2(cos(wpf_a) * 104.0,
			-15.0 + sin(wpf_a) * 58.0))
	c.draw_polygon(wpf_ell,
		PackedColorArray([Color(0.95, 0.30, 0.25, 0.22)]))
	var wpf_edge := PackedVector2Array(wpf_ell)
	wpf_edge.append(wpf_ell[0])
	c.draw_polyline(wpf_edge, Color(0.98, 0.42, 0.32, 0.9), 3.5, true)
	for wpf_cx in [-108.0, 108.0]:
		for wpf_cy in [-66.0, 36.0]:
			c.draw_arc(center + Vector2(wpf_cx, wpf_cy), 13.0,
				0, TAU, 24, Color(0.35, 0.95, 0.55, 0.95), 3.5, true)
	# keeper: green shirt, scarf, bobble hat, giant mitts
	var wpf_kc: Vector2 = center + Vector2(-16, 22)
	var wpf_gl: Vector2 = center + Vector2(-96, -34)
	var wpf_gr: Vector2 = center + Vector2(66, -40)
	c.draw_line(wpf_kc + Vector2(-8, 12), wpf_kc + Vector2(-28, 52),
		Color(0.14, 0.16, 0.28), 13.0, true)
	c.draw_line(wpf_kc + Vector2(8, 12), wpf_kc + Vector2(28, 52),
		Color(0.14, 0.16, 0.28), 13.0, true)
	c.draw_circle(wpf_kc + Vector2(-30, 56), 11,
		Color(0.95, 0.97, 1.0))
	c.draw_circle(wpf_kc + Vector2(30, 56), 11,
		Color(0.95, 0.97, 1.0))
	c.draw_line(wpf_kc + Vector2(-20, -30), wpf_gl,
		Color(0.13, 0.50, 0.34), 13.0, true)
	c.draw_line(wpf_kc + Vector2(20, -30), wpf_gr,
		Color(0.13, 0.50, 0.34), 13.0, true)
	rrect(c, Rect2(wpf_kc + Vector2(-26, -44), Vector2(52, 56)),
		13, Color(0.16, 0.62, 0.42), Color(1, 1, 1, 0.55), 2)
	c.draw_circle(wpf_kc + Vector2(0, -18), 10,
		Color(1.0, 0.85, 0.35))
	var wpf_head: Vector2 = wpf_kc + Vector2(0, -66)
	c.draw_circle(wpf_head, 19, Color(0.80, 0.58, 0.42))
	c.draw_arc(wpf_head + Vector2(0, -4), 19, PI, TAU, 18,
		Color(0.85, 0.25, 0.30), 12.0, true)
	c.draw_circle(wpf_head + Vector2(0, -27), 8,
		Color(0.97, 0.97, 0.97))
	rrect(c, Rect2(wpf_head + Vector2(-20, 9), Vector2(40, 12)),
		6, Color(0.85, 0.25, 0.30))
	c.draw_circle(wpf_head + Vector2(-7, -1), 3.0,
		Color(0.10, 0.10, 0.14))
	c.draw_circle(wpf_head + Vector2(7, -1), 3.0,
		Color(0.10, 0.10, 0.14))
	for wpf_gp in [wpf_gl, wpf_gr]:
		for wpf_f in 4:
			c.draw_circle(wpf_gp + Vector2(
				(float(wpf_f) - 1.5) * 15.0, -31.0), 12.0,
				accent().darkened(0.08))
		c.draw_circle(wpf_gp, 35.0, accent())
		c.draw_arc(wpf_gp, 35.0, 0, TAU, 32,
			accent().darkened(0.35), 3.5, true)
		c.draw_circle(wpf_gp + Vector2(-11, -13), 10.0,
			Color(1, 1, 1, 0.35))
		rrect(c, Rect2(wpf_gp + Vector2(-25, 22), Vector2(50, 15)),
			6, Color(0.16, 0.20, 0.34))
	# frame with snow on the bar, ball beaten into the corner
	c.draw_line(wpf_goal.position + Vector2(0, wpf_goal.size.y + 4),
		wpf_goal.position + Vector2(0, -3), Color.WHITE, 10.0, true)
	c.draw_line(wpf_goal.position + Vector2(wpf_goal.size.x,
		wpf_goal.size.y + 4),
		wpf_goal.position + Vector2(wpf_goal.size.x, -3),
		Color.WHITE, 10.0, true)
	c.draw_line(wpf_goal.position + Vector2(-6, 0),
		wpf_goal.position + Vector2(wpf_goal.size.x + 6, 0),
		Color.WHITE, 10.0, true)
	for wpf_k4 in 6:
		c.draw_circle(wpf_goal.position + Vector2(
			18.0 + float(wpf_k4) * 44.0, -9),
			13.0 - float(wpf_k4 % 3) * 2.5, Color(0.96, 0.98, 1.0))
	var wpf_ball: Vector2 = center + Vector2(108, 36)
	c.draw_circle(wpf_ball, 17.0, Color(0.99, 0.60, 0.16))
	c.draw_arc(wpf_ball, 17.0, 0, TAU, 28,
		Color(0.70, 0.36, 0.06), 2.5, true)
	c.draw_circle(wpf_ball, 6.0, Color(0.14, 0.20, 0.38))
	for wpf_i5 in 5:
		var wpf_ba: float = time_alive * 1.2 + float(wpf_i5) * TAU / 5.0
		c.draw_circle(wpf_ball + Vector2(cos(wpf_ba), sin(wpf_ba)) * 12.5,
			3.4, Color(0.14, 0.20, 0.38))
	# runner mid-trudge, snow spraying from his boots
	var wpf_rp: Vector2 = center + Vector2(-96, 104)
	var wpf_stride: float = sin(time_alive * 8.0) * 16.0
	c.draw_line(wpf_rp, wpf_rp + Vector2(wpf_stride, 34),
		Color(0.14, 0.16, 0.28), 11.0, true)
	c.draw_line(wpf_rp, wpf_rp + Vector2(-wpf_stride, 34),
		Color(0.20, 0.22, 0.38), 11.0, true)
	c.draw_line(wpf_rp, wpf_rp + Vector2(8, -36),
		Color(0.85, 0.25, 0.30), 18.0, true)
	c.draw_line(wpf_rp + Vector2(8, -34),
		wpf_rp + Vector2(8 - wpf_stride, -8),
		Color(0.72, 0.20, 0.25), 10.0, true)
	c.draw_line(wpf_rp + Vector2(8, -34),
		wpf_rp + Vector2(8 + wpf_stride, -8),
		Color(0.72, 0.20, 0.25), 10.0, true)
	c.draw_circle(wpf_rp + Vector2(11, -52), 14,
		Color(0.62, 0.42, 0.30))
	c.draw_arc(wpf_rp + Vector2(11, -55), 14, PI, TAU, 14,
		accent2().darkened(0.15), 9.0, true)
	c.draw_circle(wpf_rp + Vector2(11, -71), 6,
		Color(0.97, 0.97, 0.97))
	for wpf_i6 in 6:
		c.draw_circle(wpf_rp + Vector2(-16.0 - float(wpf_i6) * 7.0,
			30.0 - float(wpf_i6 % 3) * 8.0), 4.5,
			Color(1, 1, 1, 0.85))
	# falling snow
	for wpf_i7 in 26:
		var wpf_sx: float = -178.0 + fmod(float(wpf_i7) * 61.0
			+ sin(time_alive * 1.4 + float(wpf_i7)) * 8.0, 356.0)
		var wpf_sy: float = -140.0 + fmod(float(wpf_i7) * 47.0
			+ time_alive * (26.0 + float(wpf_i7 % 5) * 7.0), 276.0)
		c.draw_circle(center + Vector2(wpf_sx, wpf_sy),
			2.5 + float(wpf_i7 % 3), Color(1, 1, 1, 0.8))
	rrect(c, wpf_panel, 30, Color(0, 0, 0, 0),
		Color(0.08, 0.16, 0.32), 8)
