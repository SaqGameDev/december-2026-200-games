# Beach Penalty Shootout — penalties on sand into a driftwood goal,
# guarded by a lifeguard keeper. The ball BOBBLES on the uneven sand:
# kicking while the bobble meter is high adds random lift and veer.
# Tap SETTLE (or tap the ball) to pat it still — but every moment you
# spend settling lets the keeper READY himself, growing his reach.
# Sand shots balloon: the power sweet-spot is LOW, overpower sails
# over the driftwood bar. Sea wind pushes shots at higher levels.
extends "res://scripts/core.gd"

const PH_AIM := 0
const PH_FLIGHT := 1
const PH_RESULT := 2
const PH_DONE := 3

var phase: int = PH_AIM
var kick_no: int = 1
var kicks_total: int = 6
var goals: int = 0
var target_goals: int = 4
var sudden: bool = false
var bobble: float = 0.85        # 0 still .. 1 bouncing on the sand
var readiness: float = 0.0      # keeper readiness 0..1, grows while you wait
var settle_count: int = 0
var wind: float = 0.0           # -1..1 sea wind, pushes the shot sideways
var keeper_side: int = 0        # -1 left, 0 centre, 1 right (no telegraph)
var keeper_row_y: float = 250.0
var aim_pos := Vector2(640, 300)
var holding: bool = false
var power: float = 0.0
var shot_pos := Vector2.ZERO
var ball_pos := Vector2(640, 604)
var ball_t: float = 0.0
var outcome: int = 0            # 1 goal, 0 miss, -1 saved
var outcome_pts: int = 0
var result_text: String = ""
var result_t: float = 0.0
var history: Array[int] = []
var shells: Array = []          # deterministic beach deco {x,y,c,r}
var msg: String = ""
var msg_t: float = 0.0

func game_config() -> Dictionary:
	return {
		"title": "Beach Penalty Shootout",
		"subtitle": "Settle the bobble. Keep it low.",
		"howto": "The ball BOBBLES on the uneven sand. Kick while the BOBBLE meter is high and the shot veers and lifts at random.\n\nTap SETTLE (or tap the ball) to pat it still — but settling takes time, and the lifeguard keeper READIES himself: the fuller his READY meter, the further he reaches.\n\nPress and hold on the driftwood goal to aim and charge, release to shoot. Sand shots BALLOON: the green power band is LOW, and overpower sails over the bar. Corners score most. From level 2 a sea WIND pushes shots sideways — watch the flag.\n\n6 kicks: score the target number of goals to win. One short? Sudden death.",
		"hint": "Tap SETTLE, then hold the goal — keep power low",
		"motif": "beachpenalty",
		"has_levels": true,
		"bg_top": Color(0.18, 0.62, 0.85), "bg_bot": Color(0.95, 0.83, 0.57),
		"accent": Color(0.82, 0.20, 0.13), "accent2": Color(1.0, 0.82, 0.25),
		"panel": Color(0.04, 0.24, 0.30, 0.94),
		"ink": Color(1, 1, 1),
	}

func _goal() -> Rect2:
	return Rect2(350, 150, 580, 300)

func _settle_rect() -> Rect2:
	return Rect2(30, 588, 236, 96)

func _spot() -> Vector2:
	return Vector2(640, 604)

func reset_game() -> void:
	kick_no = 1
	kicks_total = 6
	goals = 0
	sudden = false
	target_goals = 4 if level < 4 else 5
	history.clear()
	msg = ""
	msg_t = 0.0
	shells.clear()
	var r := RandomNumberGenerator.new()
	r.seed = 7331 + level
	var cols: Array[Color] = [Color(1, 0.85, 0.80), Color(1, 0.95, 0.88),
		Color(0.98, 0.70, 0.62), Color(0.85, 0.92, 0.95)]
	for i in 90:
		shells.append({"x": r.randf_range(14.0, W() - 14.0),
			"y": r.randf_range(470.0, 700.0),
			"c": cols[r.randi_range(0, cols.size() - 1)],
			"r": r.randf_range(3.0, 7.0)})
	_new_kick()

func _new_kick() -> void:
	phase = PH_AIM
	holding = false
	power = 0.0
	settle_count = 0
	bobble = rng.randf_range(0.68, 0.98)
	readiness = 0.0
	ball_pos = _spot()
	ball_t = 0.0
	aim_pos = Vector2(640, 300)
	var roll := rng.randf()
	keeper_side = -1 if roll < 0.4 else (1 if roll > 0.6 else 0)
	keeper_row_y = 232.0 if rng.randf() < 0.5 else 368.0
	if level >= 2:
		var wmax := minf(0.35 + float(level - 2) * 0.16, 1.0)
		wind = rng.randf_range(0.25, wmax) * (1.0 if rng.randf() < 0.5 else -1.0)
	else:
		wind = 0.0

func press(pos: Vector2) -> void:
	if phase != PH_AIM:
		return
	if _settle_rect().has_point(pos) or pos.distance_to(_spot()) < 96.0:
		_do_settle()
		return
	holding = true
	power = 0.0
	aim_pos = _clamp_aim(pos)
	sfx("tap", 1.15)

func drag(pos: Vector2, _rel: Vector2) -> void:
	if holding and phase == PH_AIM:
		aim_pos = _clamp_aim(pos)

func release(_pos: Vector2) -> void:
	if not holding or phase != PH_AIM:
		return
	holding = false
	_shoot()

func _clamp_aim(pos: Vector2) -> Vector2:
	var g := _goal()
	return Vector2(clampf(pos.x, g.position.x - 80.0, g.position.x + g.size.x + 80.0),
		clampf(pos.y, g.position.y - 70.0, g.position.y + g.size.y + 30.0))

func _do_settle() -> void:
	if holding:
		return
	if bobble <= 0.06:
		popup(_spot() + Vector2(0, -84), "Already still!", Color.WHITE)
		sfx("tap", 0.9)
		return
	# patting the ball still works, but the keeper uses the moment
	bobble = maxf(0.0, bobble - 0.36)
	settle_count += 1
	readiness = minf(1.0, readiness + 0.13)
	sfx("bounce", 0.7)
	buzz(15)
	burst(_spot() + Vector2(0, 26), Color(0.93, 0.80, 0.55), 10, 130.0)
	# keep only the latest settle popup so they don't stack over each other
	for pi in range(popups.size() - 1, -1, -1):
		var pt := str(popups[pi]["text"])
		if pt == "Settled…" or pt == "Ball still!":
			popups.remove_at(pi)
	popup(_spot() + Vector2(0, -96),
		"Settled…" if bobble > 0.25 else "Ball still!", accent2())

func _zone_points(p: Vector2) -> int:
	var g := _goal()
	var col_i := clampi(int((p.x - g.position.x) / (g.size.x / 3.0)), 0, 2)
	var row_i := 0 if p.y < g.position.y + g.size.y * 0.5 else 1
	var table: Array = [[300, 150, 300], [200, 100, 200]]
	return int(table[row_i][col_i])

func _shoot() -> void:
	# bobble scatter: veer sideways, lift upward — sand is unforgiving
	var veer := rng.randf_range(-1.0, 1.0) * bobble * 88.0
	var lift := rng.randf_range(0.0, 1.0) * bobble * 74.0
	# overpower balloons over the driftwood bar (sweet-spot is low)
	if power > 0.62:
		lift += (power - 0.62) * 430.0
		veer += rng.randf_range(-1.0, 1.0) * (power - 0.62) * 90.0
	shot_pos = aim_pos + Vector2(veer + wind * 44.0, -lift)
	var g := _goal()
	var inside := g.has_point(shot_pos)
	# keeper reach grows with readiness and level; a sweet-band strike
	# is struck cleanly and trims his reach, a dribbler feeds it
	var reach := 66.0 + readiness * 92.0 + float(mini(level - 1, 9)) * 5.0  # cap keeper reach growth at L10, as #75 (Pass 10)
	if power >= 0.34 and power <= 0.60:
		reach -= 14.0
	elif power < 0.24:
		reach += 34.0
	if not inside:
		outcome = 0
	elif shot_pos.distance_to(_dive_point()) <= reach:
		outcome = -1
	else:
		outcome = 1
	outcome_pts = 0
	if outcome == 1:
		outcome_pts = _zone_points(shot_pos)
		if power >= 0.34 and power <= 0.60:
			outcome_pts += 50
		if bobble <= 0.25:
			outcome_pts += 25
	phase = PH_FLIGHT
	ball_t = 0.0
	sfx("shoot", 0.7 + power * 0.45)
	buzz(30)
	burst(_spot() + Vector2(0, 24), Color(0.93, 0.80, 0.55), 16, 200.0)

func _dive_point() -> Vector2:
	return Vector2(640.0 + keeper_side * 172.0, keeper_row_y)

func tick_game(delta: float) -> void:
	msg_t = maxf(0.0, msg_t - delta)
	if phase == PH_AIM:
		# waiting calms the ball a little, but readies the keeper more
		bobble = maxf(0.0, bobble - delta * 0.045)
		readiness = minf(1.0, readiness + delta * (0.045 + float(mini(level, 10)) * 0.008))  # cap readiness rate growth at L10 (Pass 10)
		if holding:
			power = minf(1.0, power + delta * 1.25)
	elif phase == PH_FLIGHT:
		ball_t += delta / 0.55
		var t := clampf(ball_t, 0.0, 1.0)
		var e := 1.0 - pow(1.0 - t, 2.0)
		ball_pos = _spot().lerp(shot_pos, e)
		ball_pos.y -= sin(t * PI) * (20.0 + power * 34.0)
		if ball_t >= 1.0:
			_resolve()
	elif phase == PH_RESULT:
		result_t -= delta
		if outcome == -1:
			ball_pos += Vector2(-keeper_side * 120.0 - 30.0, 170.0) * delta
		elif outcome == 0:
			ball_pos += Vector2(signf(shot_pos.x - 640.0) * 80.0, -50.0) * delta
		if result_t <= 0.0:
			_next_kick()

func _resolve() -> void:
	phase = PH_RESULT
	result_t = 0.95
	history.append(outcome)
	if outcome == 1:
		goals += 1
		result_text = "GOAL!"
		add_score(outcome_pts, shot_pos + Vector2(0, -48), accent2())
		burst(shot_pos, accent2(), 28, 320.0)
		burst(shot_pos, Color.WHITE, 14, 210.0)
		sfx("success", 1.05)
		buzz(45)
	elif outcome == -1:
		result_text = "SAVED!"
		popup(shot_pos + Vector2(0, -48),
			"He was ready for that!" if readiness > 0.55 else "The lifeguard saves!",
			accent())
		burst(shot_pos, accent(), 16, 230.0)
		sfx("hit", 0.8)
		do_shake(5.0)
	else:
		var g := _goal()
		var over := shot_pos.y < g.position.y - 6.0
		result_text = "BALLOONED OVER!" if over and power > 0.62 else \
			("OVER THE BAR!" if over else "WIDE!")
		sfx("fail", 1.1)
		popup(shot_pos + Vector2(0, -48),
			"Too much power!" if power > 0.62 else
			("The bobble got you!" if bobble > 0.45 else "No goal"),
			Color(1, 1, 1, 0.92))

func _next_kick() -> void:
	if sudden:
		phase = PH_DONE
		if outcome == 1:
			game_over(true, "Sudden-death hero on the sand! %d goals." % goals)
		else:
			game_over(false, "Sudden death denied you. %d goals, target was %d." % [goals, target_goals])
		return
	if kick_no >= kicks_total:
		if goals >= target_goals:
			phase = PH_DONE
			game_over(true, "Beach shootout won: %d goals from %d kicks!" % [goals, kicks_total])
		elif goals == target_goals - 1:
			sudden = true
			kick_no += 1
			msg = "SUDDEN DEATH — score to win!"
			msg_t = 2.2
			sfx("levelup", 0.8)
			_new_kick()
		else:
			phase = PH_DONE
			game_over(false, "%d goals — the target was %d. Settle, then keep it low!" % [goals, target_goals])
		return
	kick_no += 1
	_new_kick()

func hud_text() -> String:
	return "Kick %d/%d • %d/%d" % [mini(kick_no, kicks_total), kicks_total, goals, target_goals]

# ---------------------------------------------------------------- drawing
# NOTE: no draw_set_transform anywhere in this game, so menu art is safe
# under core's landscape two-column transform.
func _draw_keeper(c: Control, center: Vector2, lean: float, arms_up: float) -> void:
	var skin := Color(0.72, 0.48, 0.32)
	var shirt := Color(0.92, 0.22, 0.18)
	var top := center + Vector2(lean * 46.0, -56)
	# legs (bare, beach shorts)
	c.draw_line(center + Vector2(-10, 30), center + Vector2(-34 - lean * 20.0, 94), skin, 15.0, true)
	c.draw_line(center + Vector2(10, 30), center + Vector2(34 - lean * 20.0, 94), skin, 15.0, true)
	c.draw_circle(center + Vector2(-36 - lean * 20.0, 97), 9, skin)
	c.draw_circle(center + Vector2(36 - lean * 20.0, 97), 9, skin)
	rrect(c, Rect2(center + Vector2(-28, 4), Vector2(56, 36)), 10, Color(0.10, 0.35, 0.55))
	# torso: red lifeguard shirt with white cross
	rrect(c, Rect2(top + Vector2(-31, 0), Vector2(62, 66)), 15, shirt, Color(1, 1, 1, 0.55), 2)
	c.draw_rect(Rect2(top + Vector2(-6, 18), Vector2(12, 34)), Color.WHITE)
	c.draw_rect(Rect2(top + Vector2(-17, 29), Vector2(34, 12)), Color.WHITE)
	# arms with rescue-buoy orange gloves, reaching with the dive lean
	var hand_l := top + Vector2(-80 + lean * 30.0, 16 - arms_up * 52.0)
	var hand_r := top + Vector2(80 + lean * 30.0, 16 - arms_up * 52.0)
	c.draw_line(top + Vector2(-26, 12), hand_l, skin, 15.0, true)
	c.draw_line(top + Vector2(26, 12), hand_r, skin, 15.0, true)
	c.draw_circle(hand_l, 15, Color(1, 0.48, 0.16))
	c.draw_circle(hand_r, 15, Color(1, 0.48, 0.16))
	c.draw_arc(hand_l, 15, 0, TAU, 20, Color.WHITE, 4.0, true)
	c.draw_arc(hand_r, 15, 0, TAU, 20, Color.WHITE, 4.0, true)
	# head with lifeguard cap + shades
	var head := top + Vector2(0, -26)
	c.draw_circle(head, 24, skin)
	c.draw_arc(head + Vector2(0, -6), 24, PI, TAU, 20, shirt, 14.0, true)
	c.draw_line(head + Vector2(-24, -10), head + Vector2(30, -10), shirt, 8.0, true)
	rrect(c, Rect2(head + Vector2(-19, -6), Vector2(38, 11)), 5, Color(0.08, 0.10, 0.16))
	c.draw_arc(head + Vector2(0, 10), 8, 0.15 * PI, 0.85 * PI, 14, Color(0.30, 0.16, 0.10), 3.5, true)

func _keeper_pose() -> Array:
	# returns [center, lean, arms_up]
	var base := Vector2(640, 352)
	if phase == PH_AIM:
		var crouch := 8.0 + sin(time_alive * 5.0) * 3.0
		# readiness is visible: he bounces higher and spreads wider
		var bounce := absf(sin(time_alive * (4.0 + readiness * 5.0))) * readiness * 14.0
		return [base + Vector2(0, crouch - bounce), 0.0, 0.15 + readiness * 0.55]
	if phase == PH_FLIGHT or phase == PH_RESULT:
		var t := clampf(ball_t, 0.0, 1.0)
		var e := 1.0 - pow(1.0 - t, 2.4)
		# a ready keeper gets across faster and further
		var dive := _dive_point() + Vector2(keeper_side * readiness * 26.0, 30)
		var center := base.lerp(dive, e)
		if keeper_side == 0:
			center.y = base.y - e * 36.0
		return [center, float(keeper_side) * e, e]
	return [base, 0.0, 0.0]

func _draw_ball(c: Control, p: Vector2, r: float) -> void:
	c.draw_circle(p + Vector2(0, r * 0.62), r * 0.92, Color(0.55, 0.40, 0.18, 0.35))
	c.draw_circle(p, r, Color(0.99, 0.97, 0.92))
	c.draw_arc(p, r, 0, TAU, 32, Color(0.45, 0.38, 0.30), 2.5, true)
	var spin := time_alive * 1.6 + ball_t * 9.0
	c.draw_circle(p, r * 0.34, accent())
	for i in 5:
		var a := spin + i * TAU / 5.0
		c.draw_circle(p + Vector2(cos(a), sin(a)) * r * 0.78, r * 0.20, Color(0.10, 0.42, 0.62))
	c.draw_circle(p + Vector2(-r * 0.36, -r * 0.4), r * 0.22, Color(1, 1, 1, 0.85))
	# sand grains stuck to it
	for i in 6:
		var a2 := spin * 0.7 + i * 1.13
		c.draw_circle(p + Vector2(cos(a2), sin(a2)) * r * 0.58, 2.4, Color(0.85, 0.68, 0.40))

func _draw_umbrella(c: Control, base: Vector2, col_a: Color, col_b: Color) -> void:
	c.draw_line(base, base + Vector2(16, -128), Color(0.55, 0.42, 0.28), 7.0, true)
	var top := base + Vector2(16, -128)
	for i in 6:
		var a0 := PI + float(i) * PI / 6.0
		var a1 := PI + float(i + 1) * PI / 6.0
		c.draw_polygon(PackedVector2Array([top,
			top + Vector2(cos(a0) * 92.0, sin(a0) * 52.0),
			top + Vector2(cos(a1) * 92.0, sin(a1) * 52.0)]),
			PackedColorArray([col_a if i % 2 == 0 else col_b]))
	c.draw_circle(top + Vector2(0, -8), 6, col_a)

func draw_game(c: Control) -> void:
	var w := W()
	# dark backing behind the white/red core HUD labels so the sky
	# cannot swallow the Score/kick text (Patch Pass 7)
	rrect(c, Rect2(14.0, 10.0, w - 146.0, 64.0), 20,
		Color(0.04, 0.24, 0.30, 0.88), Color(1, 1, 1, 0.45), 2)
	var h := H()
	var g := _goal()
	# --- sky, sun, sea
	c.draw_rect(Rect2(0, 96, w, 150), Color(0.42, 0.78, 0.95))
	c.draw_circle(Vector2(112, 150), 40, Color(1, 0.90, 0.45))
	c.draw_circle(Vector2(112, 150), 54, Color(1, 0.90, 0.45, 0.30))
	for i in 3:
		var cx := 300.0 + i * 330.0 + sin(time_alive * 0.24 + i * 2.0) * 12.0
		c.draw_circle(Vector2(cx, 138 + (i % 2) * 26), 24, Color(1, 1, 1, 0.9))
		c.draw_circle(Vector2(cx + 30, 146 + (i % 2) * 26), 18, Color(1, 1, 1, 0.9))
	c.draw_rect(Rect2(0, 246, w, 150), Color(0.10, 0.58, 0.78))
	for lane in 4:
		var pts := PackedVector2Array()
		for k in 33:
			var t := float(k) / 32.0
			pts.append(Vector2(t * w, 272.0 + lane * 32.0 +
				sin(t * PI * 9.0 + time_alive * 2.2 + lane * 1.7) * 4.0))
		c.draw_polyline(pts, Color(1, 1, 1, 0.55 - lane * 0.09), 4.0, true)
	# sailboat bobbing out at sea
	var boat := Vector2(1052, 300 + sin(time_alive * 1.8) * 5.0)
	c.draw_polygon(PackedVector2Array([boat + Vector2(-34, 16), boat + Vector2(34, 16),
		boat + Vector2(20, 30), boat + Vector2(-20, 30)]), PackedColorArray([Color(0.85, 0.30, 0.24)]))
	c.draw_line(boat + Vector2(0, 16), boat + Vector2(0, -44), Color(0.45, 0.32, 0.20), 4.0, true)
	c.draw_polygon(PackedVector2Array([boat + Vector2(3, -44), boat + Vector2(3, 12),
		boat + Vector2(32, 12)]), PackedColorArray([Color.WHITE]))
	c.draw_polygon(PackedVector2Array([boat + Vector2(-3, -34), boat + Vector2(-3, 12),
		boat + Vector2(-26, 12)]), PackedColorArray([accent2()]))
	# --- sand
	c.draw_rect(Rect2(0, 396, w, h - 396), Color(0.96, 0.85, 0.60))
	c.draw_rect(Rect2(0, 396, w, 26), Color(0.90, 0.76, 0.50))
	var foam := PackedVector2Array()
	for k in 33:
		var t := float(k) / 32.0
		foam.append(Vector2(t * w, 402.0 + sin(t * PI * 11.0 + time_alive * 2.6) * 5.0))
	c.draw_polyline(foam, Color(1, 1, 1, 0.85), 6.0, true)
	for s in shells:
		c.draw_circle(Vector2(float(s["x"]), float(s["y"])), float(s["r"]), s["c"])
	# uneven sand mound at the spot — the source of the bobble
	c.draw_circle(_spot() + Vector2(0, 30), 74, Color(0.90, 0.76, 0.48))
	c.draw_circle(_spot() + Vector2(-38, 38), 40, Color(0.93, 0.80, 0.54))
	c.draw_circle(_spot() + Vector2(42, 40), 36, Color(0.88, 0.73, 0.45))
	# umbrellas + towels flanking the goal
	_draw_umbrella(c, Vector2(128, 560), accent(), Color.WHITE)
	_draw_umbrella(c, Vector2(1146, 566), Color(0.10, 0.62, 0.72), Color.WHITE)
	rrect(c, Rect2(66, 478, 150, 54), 10, Color(0.98, 0.55, 0.45), Color.WHITE, 2)
	rrect(c, Rect2(1066, 478, 150, 54), 10, Color(0.30, 0.75, 0.85), Color.WHITE, 2)
	for i in 3:
		c.draw_line(Vector2(66, 493 + i * 15), Vector2(216, 493 + i * 15), Color(1, 1, 1, 0.7), 5.0, true)
		c.draw_line(Vector2(1066, 493 + i * 15), Vector2(1216, 493 + i * 15), Color(1, 1, 1, 0.7), 5.0, true)
	# crab scuttling along the waterline
	var crab_x := 180.0 + fmod(time_alive * 34.0, 920.0)
	var crab := Vector2(crab_x, 452 + sin(time_alive * 9.0) * 2.0)
	for i in 3:
		c.draw_line(crab + Vector2(-14 + i * 12, 6), crab + Vector2(-26 + i * 12, 18), Color(0.88, 0.36, 0.22), 4.0, true)
		c.draw_line(crab + Vector2(14 - i * 12, 6), crab + Vector2(26 - i * 12, 18), Color(0.88, 0.36, 0.22), 4.0, true)
	c.draw_circle(crab, 17, Color(0.94, 0.42, 0.26))
	c.draw_circle(crab + Vector2(-24, -8), 10, Color(0.94, 0.42, 0.26))
	c.draw_circle(crab + Vector2(24, -8), 10, Color(0.94, 0.42, 0.26))
	c.draw_circle(crab + Vector2(-6, -14), 4.5, Color.WHITE)
	c.draw_circle(crab + Vector2(6, -14), 4.5, Color.WHITE)
	c.draw_circle(crab + Vector2(-6, -14), 2.2, Color(0.12, 0.10, 0.10))
	c.draw_circle(crab + Vector2(6, -14), 2.2, Color(0.12, 0.10, 0.10))
	# --- driftwood goal: zone tints, sagging rope net, crooked posts
	c.draw_rect(g, Color(0.06, 0.38, 0.52, 0.55))
	if phase == PH_AIM:
		var zw := g.size.x / 3.0
		var zh := g.size.y / 2.0
		var tints: Array = [[0.20, 0.06, 0.20], [0.12, 0.03, 0.12]]
		for row_i in 2:
			for col_i in 3:
				c.draw_rect(Rect2(g.position + Vector2(col_i * zw, row_i * zh), Vector2(zw, zh)),
					Color(accent2(), float(tints[row_i][col_i])))
				dtext(c, str(_zone_points(g.position + Vector2(col_i * zw + zw / 2, row_i * zh + zh / 2))),
					g.position + Vector2(col_i * zw + zw / 2, row_i * zh + 30), 27, Color(1, 1, 1, 0.85))
	for i in range(0, 13):
		var x := g.position.x + i * g.size.x / 12.0
		var pts2 := PackedVector2Array()
		for k in 9:
			var t := float(k) / 8.0
			pts2.append(Vector2(x + sin(t * PI) * 7.0, g.position.y + t * g.size.y))
		c.draw_polyline(pts2, Color(0.96, 0.90, 0.74, 0.55), 2.2, true)
	for i in range(0, 7):
		var y := g.position.y + i * g.size.y / 6.0
		var pts3 := PackedVector2Array()
		for k in 13:
			var t := float(k) / 12.0
			pts3.append(Vector2(g.position.x + t * g.size.x, y + sin(t * PI) * 6.0))
		c.draw_polyline(pts3, Color(0.96, 0.90, 0.74, 0.5), 2.2, true)
	# keeper in front of the net
	var pose := _keeper_pose()
	_draw_keeper(c, pose[0], float(pose[1]), float(pose[2]))
	# crooked driftwood frame (drawn over keeper edges)
	var wood := Color(0.52, 0.40, 0.28)
	var wood_d := Color(0.38, 0.28, 0.19)
	c.draw_line(g.position + Vector2(-4, g.size.y + 16), g.position + Vector2(6, -12), wood, 17.0, true)
	c.draw_line(g.position + Vector2(-4, g.size.y + 16), g.position + Vector2(6, -12), wood_d, 6.0, true)
	c.draw_line(g.position + Vector2(g.size.x + 4, g.size.y + 16), g.position + Vector2(g.size.x - 6, -12), wood, 17.0, true)
	c.draw_line(g.position + Vector2(g.size.x + 4, g.size.y + 16), g.position + Vector2(g.size.x - 6, -12), wood_d, 6.0, true)
	var bar_pts := PackedVector2Array()
	for k in 13:
		var t := float(k) / 12.0
		bar_pts.append(Vector2(g.position.x - 14.0 + t * (g.size.x + 28.0),
			g.position.y - 8.0 + sin(t * PI) * 10.0))
	c.draw_polyline(bar_pts, wood, 16.0, true)
	c.draw_polyline(bar_pts, wood_d, 5.0, true)
	for kx in [g.position.x, g.position.x + g.size.x]:
		c.draw_circle(Vector2(kx, g.position.y), 13, Color(0.78, 0.64, 0.42))
		c.draw_arc(Vector2(kx, g.position.y), 13, 0, TAU, 20, wood_d, 3.0, true)
	# wind flag on the right post
	if level >= 2:
		var flag_base := g.position + Vector2(g.size.x - 6, -12)
		c.draw_line(flag_base, flag_base + Vector2(0, -52), wood_d, 5.0, true)
		var fl := 30.0 + absf(wind) * 44.0
		var fw := sin(time_alive * 9.0) * 5.0
		c.draw_polygon(PackedVector2Array([flag_base + Vector2(0, -52),
			flag_base + Vector2(signf(wind) * fl, -42 + fw),
			flag_base + Vector2(0, -30)]), PackedColorArray([accent()]))
	# --- kicker in beach kit beside the spot
	var kp := Vector2(516, 600)
	c.draw_circle(kp + Vector2(0, -116), 23, Color(0.55, 0.36, 0.24))
	c.draw_arc(kp + Vector2(0, -124), 23, PI, TAU, 18, Color(0.10, 0.10, 0.12), 11.0, true)
	rrect(c, Rect2(kp + Vector2(-24, -96), Vector2(52, 64)), 14, Color(0.10, 0.62, 0.72), Color(1, 1, 1, 0.5), 2)
	c.draw_line(kp + Vector2(-20, -82), kp + Vector2(-46, -36), Color(0.55, 0.36, 0.24), 14.0, true)
	c.draw_line(kp + Vector2(24, -82), kp + Vector2(50, -44), Color(0.55, 0.36, 0.24), 14.0, true)
	var kick_swing := sin(clampf(ball_t, 0.0, 1.0) * PI) * 46.0 if phase == PH_FLIGHT else 0.0
	c.draw_line(kp + Vector2(4, -34), kp + Vector2(-14, 32), Color(0.55, 0.36, 0.24), 16.0, true)
	c.draw_line(kp + Vector2(4, -34), kp + Vector2(38 + kick_swing, 20 - kick_swing * 0.5), Color(0.55, 0.36, 0.24), 16.0, true)
	rrect(c, Rect2(kp + Vector2(-22, -36), Vector2(50, 26)), 9, accent2())
	# --- ball (jitters with the bobble while aiming)
	var br := 30.0
	var bp := ball_pos
	if phase == PH_AIM:
		bp = _spot() + Vector2(sin(time_alive * 17.0) * bobble * 7.0,
			-absf(sin(time_alive * 13.0)) * bobble * 13.0)
	elif phase == PH_FLIGHT:
		br = lerpf(30.0, 17.0, clampf(ball_t, 0.0, 1.0))
	elif phase == PH_RESULT:
		br = 17.0
	_draw_ball(c, bp, br)
	# --- aim reticle (wobbles with the bobble)
	if phase == PH_AIM and holding:
		var wob := Vector2(sin(time_alive * 15.0), cos(time_alive * 12.0)) * bobble * 26.0
		var rp := aim_pos + wob
		var rc := accent() if power > 0.62 else accent2()
		c.draw_arc(rp, 34, 0, TAU, 36, rc, 5.0, true)
		c.draw_arc(rp, 12, 0, TAU, 24, rc, 4.0, true)
		c.draw_line(rp + Vector2(-48, 0), rp + Vector2(-20, 0), rc, 5.0, true)
		c.draw_line(rp + Vector2(20, 0), rp + Vector2(48, 0), rc, 5.0, true)
		c.draw_line(rp + Vector2(0, -48), rp + Vector2(0, -20), rc, 5.0, true)
		c.draw_line(rp + Vector2(0, 20), rp + Vector2(0, 48), rc, 5.0, true)
	# --- SETTLE button + bobble / readiness meters (bottom left)
	var sr := _settle_rect()
	var settle_ready := phase == PH_AIM and bobble > 0.06
	rrect(c, sr, 24, Color(0.07, 0.48, 0.58) if settle_ready else Color(0.32, 0.40, 0.44, 0.9),
		Color(1, 1, 1, 0.75), 3)
	dtext(c, "SETTLE", sr.get_center() + Vector2(0, -16), 36, Color.WHITE)
	dtext(c, "pat the ball still", sr.get_center() + Vector2(0, 24), 26, Color(1, 1, 1, 0.95), false)
	var bb := Rect2(30, 540, 236, 30)
	rrect(c, bb, 15, Color(0, 0, 0, 0.45))
	var bob_col := Color(0.30, 0.90, 0.55) if bobble <= 0.25 else \
		(accent2() if bobble <= 0.55 else accent())
	rrect(c, Rect2(bb.position + Vector2(4, 4), Vector2((bb.size.x - 8) * bobble, 22)), 11, bob_col)
	rrect(c, Rect2(bb.get_center() - Vector2(65, 15), Vector2(130, 26)), 13, Color(0, 0, 0, 0.55))
	dtext(c, "BOBBLE", bb.get_center() + Vector2(0, -2), 26, Color.WHITE)
	var rb := Rect2(1014, 540, 236, 30)
	rrect(c, rb, 15, Color(0, 0, 0, 0.45))
	rrect(c, Rect2(rb.position + Vector2(4, 4), Vector2((rb.size.x - 8) * readiness, 22)), 11,
		accent() if readiness > 0.55 else accent2())
	rrect(c, Rect2(rb.get_center() - Vector2(115, 15), Vector2(230, 26)), 13, Color(0, 0, 0, 0.55))
	dtext(c, "KEEPER READY", rb.get_center() + Vector2(0, -2), 25, Color.WHITE)
	# --- power bar (bottom centre) — sweet band is LOW: 0.34..0.60
	var pb := Rect2(470, 666, 340, 34)
	rrect(c, pb, 17, Color(0, 0, 0, 0.45))
	rrect(c, Rect2(pb.position + Vector2(pb.size.x * 0.34, 4), Vector2(pb.size.x * 0.26, 26)), 8,
		Color(0.30, 0.90, 0.55, 0.60))
	rrect(c, Rect2(pb.position + Vector2(pb.size.x * 0.62, 4), Vector2(pb.size.x * 0.38 - 4, 26)), 8,
		Color(0.95, 0.30, 0.24, 0.45))
	if holding or phase == PH_FLIGHT:
		rrect(c, Rect2(pb.position + Vector2(4, 4), Vector2((pb.size.x - 8) * power, 26)), 13,
			accent() if power > 0.62 else accent2())
	rrect(c, Rect2(pb.get_center() - Vector2(166, 15), Vector2(332, 28)), 14, Color(0, 0, 0, 0.55))
	dtext(c, "POWER — KEEP IT LOW", pb.get_center() + Vector2(0, -1), 24, Color.WHITE)
	# --- kick history pips (bottom right)
	for i in kicks_total:
		var p := Vector2(w - 316.0 + i * 50.0, 640)
		var colr := Color(0.25, 0.30, 0.34, 0.55)
		var label := "•"
		if i < history.size():
			if history[i] == 1:
				colr = Color(0.30, 0.90, 0.55)
				label = "✓"
			elif history[i] == -1:
				colr = accent2()
				label = "⊘"
			else:
				colr = accent()
				label = "✗"
		c.draw_circle(p, 21, colr)
		c.draw_arc(p, 21, 0, TAU, 28, Color(1, 1, 1, 0.85), 3.0, true)
		dtext(c, label, p, 26, Color.WHITE)
	if sudden:
		dtext(c, "SUDDEN DEATH", Vector2(w - 148, 596), 28, Color(0.62, 0.12, 0.08))
	# --- messages
	if phase == PH_RESULT and result_text != "":
		var scale_p := 1.0 + maxf(0.0, result_t - 0.72) * 1.2
		rrect(c, Rect2(340, 218, 600, 92), 26, Color(0, 0, 0, 0.42))
		dtext(c, result_text, Vector2(640, 264), int(58.0 * scale_p),
			Color(0.45, 1.0, 0.62) if outcome == 1 else accent())
	elif msg_t > 0.0 and msg != "":
		rrect(c, Rect2(326, 102, 628, 46), 20, Color(0, 0, 0, 0.5))
		dtext(c, msg, Vector2(640, 125), 27, accent2())
	elif phase == PH_AIM and not holding:
		var wind_txt := ""
		if level >= 2:
			wind_txt = "  •  Wind %s" % ("→→" if wind > 0.55 else
				("→" if wind > 0 else ("←←" if wind < -0.55 else "←")))
		var tip := "Ball bobbling — settle it, but he readies…" if bobble > 0.4 else \
			("Nearly still — pick your corner!" if bobble > 0.12 else "Still ball — shoot before he readies!")
		rrect(c, Rect2(230, 102, 820, 46), 20, Color(0, 0, 0, 0.42))
		dtext(c, tip + wind_txt, Vector2(640, 125), 26, Color(1, 1, 1, 0.95))

func draw_menu_art(c: Control) -> void:
	# centre-relative only; never resets the canvas transform, so core's
	# landscape two-column menu transform stays intact.
	var center := Vector2(W() * 0.5, H() * 0.36 + sin(time_alive * 2.2) * 6.0)
	c.draw_circle(center, 122, Color(accent2(), 0.18))
	c.draw_arc(center, 122, 0, TAU, 48, Color(1, 1, 1, 0.4), 3.0, true)
	# sea + sand sliver
	rrect(c, Rect2(center + Vector2(-118, 44), Vector2(236, 34)), 8, Color(0.10, 0.58, 0.78))
	rrect(c, Rect2(center + Vector2(-118, 78), Vector2(236, 40)), 8, Color(0.96, 0.85, 0.60))
	# mini driftwood goal
	var g := Rect2(center + Vector2(-104, -74), Vector2(208, 122))
	c.draw_rect(g, Color(0.06, 0.38, 0.52, 0.6))
	for i in range(1, 7):
		var x := g.position.x + i * g.size.x / 7.0
		c.draw_line(Vector2(x, g.position.y), Vector2(x, g.position.y + g.size.y),
			Color(0.96, 0.90, 0.74, 0.55), 2.0, true)
	for i in range(1, 4):
		var y := g.position.y + i * g.size.y / 4.0
		c.draw_line(Vector2(g.position.x, y), Vector2(g.position.x + g.size.x, y),
			Color(0.96, 0.90, 0.74, 0.5), 2.0, true)
	var wood := Color(0.52, 0.40, 0.28)
	c.draw_line(g.position + Vector2(0, g.size.y), g.position + Vector2(4, -8), wood, 13.0, true)
	c.draw_line(g.position + Vector2(g.size.x, g.size.y), g.position + Vector2(g.size.x - 4, -8), wood, 13.0, true)
	c.draw_line(g.position + Vector2(-10, -6), g.position + Vector2(g.size.x + 10, 2), wood, 13.0, true)
	# lifeguard keeper diving, ball in the top corner
	_draw_keeper(c, center + Vector2(-38, -6), -0.85, 0.9)
	_draw_ball(c, center + Vector2(76, -48), 21)
	c.draw_polygon(star_points(center + Vector2(102, -96), 22, 10), PackedColorArray([accent2()]))
	# crab at the waterline
	var crab := center + Vector2(-84, 96)
	c.draw_circle(crab, 15, Color(0.94, 0.42, 0.26))
	c.draw_circle(crab + Vector2(-21, -7), 9, Color(0.94, 0.42, 0.26))
	c.draw_circle(crab + Vector2(21, -7), 9, Color(0.94, 0.42, 0.26))
	c.draw_circle(crab + Vector2(-5, -12), 4, Color.WHITE)
	c.draw_circle(crab + Vector2(5, -12), 4, Color.WHITE)

func selftest_step(_i: int) -> void:
	if phase != PH_AIM:
		return
	if holding:
		if power >= 0.46:
			release(aim_pos)
		return
	# settle the bobble first (twice is plenty), then a low-power corner
	if bobble > 0.30 and settle_count < 2:
		press(_settle_rect().get_center())
		return
	var g := _goal()
	var left := kick_no % 2 == 1
	var tx := g.position.x + 56.0 if left else g.position.x + g.size.x - 56.0
	tx -= wind * 44.0    # compensate the sea wind
	press(Vector2(tx, g.position.y + 52.0))
