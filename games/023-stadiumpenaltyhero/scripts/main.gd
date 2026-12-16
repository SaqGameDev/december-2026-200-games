# Stadium Penalty Hero — penalty shootout. The keeper visibly leans toward
# his dive side before every kick (sometimes a fake lean at higher levels).
# Press/hold on a goal zone to aim and charge power, release to shoot.
# Corners pay most but risk the post; overcharging power scatters placement.
# FEINT wrong-foots the keeper (he commits to his lean) but drains
# composure — low composure makes the aim wobble. 5 kicks + sudden death.
extends "res://scripts/core.gd"

const PH_AIM := 0
const PH_FLIGHT := 1
const PH_RESULT := 2
const PH_DONE := 3

var phase: int = PH_AIM
var kick_no: int = 1
var goals: int = 0
var target_goals: int = 3
var sudden: bool = false
var keeper_side: int = 0        # -1 left, 0 centre, 1 right (actual dive)
var lean_side: int = 0          # telegraphed lean (may be fake)
var fake_lean: bool = false
var keeper_row_y: float = 310.0 # dive height the keeper has picked
var feinted: bool = false
var feint_t: float = 0.0
var composure: float = 100.0
var aim_pos := Vector2(640, 310)
var holding: bool = false
var power: float = 0.0
var shot_pos := Vector2.ZERO
var ball_pos := Vector2(640, 602)
var ball_t: float = 0.0
var outcome: int = 0            # 1 goal, 0 miss, -1 saved
var outcome_pts: int = 0
var result_text: String = ""
var result_t: float = 0.0
var net_ripple: float = 0.0
var history: Array[int] = []    # 1 goal, 0 miss, -1 saved
var crowd: Array = []           # {x, y, c} deterministic dots
var msg: String = ""
var msg_t: float = 0.0

func game_config() -> Dictionary:
	return {
		"title": "Stadium Penalty Hero",
		"subtitle": "Read the keeper. Pick your corner.",
		"howto": "The keeper LEANS toward his dive side before each kick — shoot the other way! At higher levels the lean is sometimes a FAKE.\n\nPress and hold on the goal to aim and charge power, release to shoot. Corners score most but flirt with the post. Power in the green band is sweet; overcharging scatters your placement.\n\nFEINT makes the keeper commit to his lean, but drains COMPOSURE. Low composure = wobbly aim.\n\n5 kicks: score the target number of goals to win. One short? Sudden death — next goal wins, a save or miss loses.",
		"hint": "Hold on the goal to aim, release to shoot",
		"motif": "goal",
		"has_levels": true,
		"bg_top": Color(0.04, 0.16, 0.37), "bg_bot": Color(0.08, 0.40, 0.24),
		"accent": Color(1.0, 0.82, 0.25), "accent2": Color(1.0, 0.36, 0.36),
		"panel": Color(0.04, 0.13, 0.30, 0.94),
		"ink": Color(1, 1, 1),
	}

func _goal() -> Rect2:
	return Rect2(340, 150, 600, 320)

func _feint_rect() -> Rect2:
	return Rect2(34, 596, 232, 92)

func _spot() -> Vector2:
	return Vector2(640, 602)

func reset_game() -> void:
	kick_no = 1
	goals = 0
	sudden = false
	composure = 100.0
	target_goals = 3 if level < 4 else 4
	history.clear()
	msg = ""
	msg_t = 0.0
	# deterministic crowd
	crowd.clear()
	var r := RandomNumberGenerator.new()
	r.seed = 90210 + level
	var cols: Array[Color] = [Color(0.95, 0.85, 0.6), Color(0.55, 0.75, 1), Color(1, 0.55, 0.5),
		Color(0.95, 0.95, 0.95), Color(0.6, 0.95, 0.7), Color(1, 0.82, 0.25)]
	for i in 520:
		crowd.append({"x": r.randf_range(8.0, W() - 8.0), "y": r.randf_range(108.0, 196.0),
			"c": cols[r.randi_range(0, cols.size() - 1)]})
	_new_kick()

func _new_kick() -> void:
	phase = PH_AIM
	holding = false
	power = 0.0
	feinted = false
	feint_t = 0.0
	ball_pos = _spot()
	ball_t = 0.0
	net_ripple = 0.0
	aim_pos = Vector2(640, 310)
	var roll := rng.randf()
	keeper_side = -1 if roll < 0.4 else (1 if roll > 0.6 else 0)
	keeper_row_y = 232.0 if rng.randf() < 0.5 else 392.0
	lean_side = keeper_side
	fake_lean = false
	if keeper_side == 0:
		# centre dive but he still shifts his weight — a soft tell either way
		lean_side = -1 if rng.randf() < 0.5 else 1
		fake_lean = true
	elif level >= 3 and rng.randf() < minf(0.10 + level * 0.035, 0.42):
		lean_side = -keeper_side
		fake_lean = true

func press(pos: Vector2) -> void:
	if phase != PH_AIM:
		return
	if _feint_rect().has_point(pos):
		_do_feint()
		return
	holding = true
	power = 0.0
	aim_pos = _clamp_aim(pos)
	sfx("tap", 1.1)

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
	return Vector2(clampf(pos.x, g.position.x - 70.0, g.position.x + g.size.x + 70.0),
		clampf(pos.y, g.position.y - 56.0, g.position.y + g.size.y + 40.0))

func _do_feint() -> void:
	if feinted or holding:
		return
	if composure < 30.0:
		popup(_feint_rect().get_center() + Vector2(0, -70), "NO COMPOSURE!", accent2())
		sfx("fail", 1.2)
		return
	composure -= 30.0
	feinted = true
	feint_t = 0.55
	keeper_side = lean_side     # wrong-footed: he commits to the lean
	fake_lean = false
	sfx("pop", 0.8)
	buzz(20)
	popup(Vector2(640, 128), "FEINT! Keeper commits!", accent())
	msg = "He bought it — now pick the far corner!"
	msg_t = 1.6

func _zone_points(p: Vector2) -> int:
	var g := _goal()
	var col_i := clampi(int((p.x - g.position.x) / (g.size.x / 3.0)), 0, 2)
	var row_i := 0 if p.y < g.position.y + g.size.y * 0.5 else 1
	var table: Array = [[300, 150, 300], [200, 100, 200]]
	return int(table[row_i][col_i])

func _shoot() -> void:
	# placement error: overcharged power + low composure scatter the shot
	var err := 5.0 + maxf(0.0, power - 0.82) * 300.0
	if composure < 35.0:
		err += (35.0 - composure) * 1.7
	var ang := rng.randf() * TAU
	shot_pos = aim_pos + Vector2(cos(ang), sin(ang)) * rng.randf_range(0.0, err)
	var g := _goal()
	var inside := g.has_point(shot_pos)
	# keeper reach shrinks with power; a feinted keeper is already committed
	var reach := 122.0 - power * 42.0 - (26.0 if feinted else 0.0)
	var dive := _dive_point()
	if not inside:
		outcome = 0
	elif shot_pos.distance_to(dive) <= reach:
		outcome = -1
	else:
		outcome = 1
	outcome_pts = 0
	if outcome == 1:
		outcome_pts = _zone_points(shot_pos)
		if power >= 0.5 and power <= 0.85:
			outcome_pts += 25
	phase = PH_FLIGHT
	ball_t = 0.0
	sfx("shoot", 0.75 + power * 0.4)
	buzz(30)

func _dive_point() -> Vector2:
	return Vector2(640.0 + keeper_side * 196.0, keeper_row_y)

func tick_game(delta: float) -> void:
	msg_t = maxf(0.0, msg_t - delta)
	feint_t = maxf(0.0, feint_t - delta)
	net_ripple = maxf(0.0, net_ripple - delta * 1.4)
	if phase == PH_AIM and holding:
		power = minf(1.0, power + delta * 1.35)
	elif phase == PH_FLIGHT:
		ball_t += delta / 0.55
		var t := clampf(ball_t, 0.0, 1.0)
		var e := 1.0 - pow(1.0 - t, 2.0)
		ball_pos = _spot().lerp(shot_pos, e)
		ball_pos.y -= sin(t * PI) * 26.0
		if ball_t >= 1.0:
			_resolve()
	elif phase == PH_RESULT:
		result_t -= delta
		if outcome == -1:
			ball_pos += Vector2(-keeper_side * 130.0 - 40.0, 190.0) * delta
		elif outcome == 0:
			ball_pos += Vector2(signf(shot_pos.x - 640.0) * 90.0, -60.0) * delta
		if result_t <= 0.0:
			_next_kick()

func _resolve() -> void:
	phase = PH_RESULT
	result_t = 0.95
	history.append(outcome)
	if outcome == 1:
		goals += 1
		composure = minf(100.0, composure + 10.0)
		net_ripple = 1.0
		result_text = "GOAL!"
		add_score(outcome_pts, shot_pos + Vector2(0, -46), accent())
		burst(shot_pos, accent(), 30, 330.0)
		burst(shot_pos, Color.WHITE, 14, 220.0)
		sfx("success", 1.05)
		buzz(45)
	elif outcome == -1:
		result_text = "SAVED!"
		popup(shot_pos + Vector2(0, -46), "Keeper read it!", accent2())
		burst(shot_pos, accent2(), 16, 240.0)
		sfx("hit", 0.8)
		do_shake(5.0)
	else:
		var g := _goal()
		var near_post := absf(shot_pos.x - g.position.x) < 20.0 or \
			absf(shot_pos.x - (g.position.x + g.size.x)) < 20.0 or \
			absf(shot_pos.y - g.position.y) < 20.0
		result_text = "OFF THE POST!" if near_post else "WIDE!"
		if near_post:
			sfx("hit", 1.7)
			do_shake(7.0)
			burst(shot_pos, Color(1, 0.9, 0.5), 18, 280.0)
		else:
			sfx("fail", 1.1)
		popup(shot_pos + Vector2(0, -46), "No goal", Color(1, 1, 1, 0.9))
	if fake_lean and outcome != 1:
		msg = "That lean was a fake!"
		msg_t = 1.6

func _next_kick() -> void:
	composure = minf(100.0, composure + 6.0)
	if sudden:
		phase = PH_DONE
		if outcome == 1:
			game_over(true, "Sudden-death hero! %d goals from %d kicks." % [goals, kick_no])
		else:
			game_over(false, "Sudden death denied you. %d goals, target was %d." % [goals, target_goals])
		return
	if kick_no >= 5:
		if goals >= target_goals:
			phase = PH_DONE
			game_over(true, "Shootout won: %d goals from 5 kicks!" % goals)
		elif goals == target_goals - 1:
			sudden = true
			kick_no += 1
			msg = "SUDDEN DEATH — score to win!"
			msg_t = 2.2
			sfx("levelup", 0.8)
			_new_kick()
		else:
			phase = PH_DONE
			game_over(false, "%d goals — the target was %d. Read the lean!" % [goals, target_goals])
		return
	kick_no += 1
	_new_kick()

func hud_text() -> String:
	if sudden:
		return "Lv %d  •  SUDDEN DEATH  •  Goals %d/%d" % [level, goals, target_goals]
	return "Lv %d  •  Kick %d/5  •  Goals %d/%d" % [level, mini(kick_no, 5), goals, target_goals]

# ---------------------------------------------------------------- drawing
func _draw_keeper(c: Control, center: Vector2, rot: float, arms_up: float) -> void:
	c.draw_set_transform(center, rot, Vector2.ONE)
	var skin := Color(0.98, 0.80, 0.64)
	var jersey := accent2()
	var shorts := Color(0.08, 0.10, 0.28)
	# legs
	c.draw_line(Vector2(-10, 34), Vector2(-30, 92), skin, 15.0, true)
	c.draw_line(Vector2(10, 34), Vector2(30, 92), skin, 15.0, true)
	c.draw_circle(Vector2(-32, 96), 10, Color(0.12, 0.12, 0.16))
	c.draw_circle(Vector2(32, 96), 10, Color(0.12, 0.12, 0.16))
	# shorts + torso
	rrect(c, Rect2(-27, 8, 54, 38), 10, shorts)
	rrect(c, Rect2(-31, -56, 62, 72), 16, jersey, Color(1, 1, 1, 0.5), 2)
	c.draw_line(Vector2(-31, -34), Vector2(31, -34), Color.WHITE, 6.0, true)
	dtext(c, "1", Vector2(0, -8), 34, Color.WHITE)
	# arms reaching out/up with gloves
	var hand_l := Vector2(-78, -34 - arms_up * 46.0)
	var hand_r := Vector2(78, -34 - arms_up * 46.0)
	c.draw_line(Vector2(-26, -44), hand_l, jersey.darkened(0.12), 16.0, true)
	c.draw_line(Vector2(26, -44), hand_r, jersey.darkened(0.12), 16.0, true)
	c.draw_circle(hand_l, 15, Color(1, 0.92, 0.35))
	c.draw_circle(hand_r, 15, Color(1, 0.92, 0.35))
	c.draw_arc(hand_l, 15, 0, TAU, 20, Color(0.2, 0.16, 0.1), 3.0, true)
	c.draw_arc(hand_r, 15, 0, TAU, 20, Color(0.2, 0.16, 0.1), 3.0, true)
	# head
	c.draw_circle(Vector2(0, -82), 24, skin)
	c.draw_arc(Vector2(0, -90), 24, PI, TAU, 20, Color(0.16, 0.12, 0.10), 13.0, true)
	c.draw_circle(Vector2(-8, -80), 3.2, Color(0.12, 0.1, 0.1))
	c.draw_circle(Vector2(8, -80), 3.2, Color(0.12, 0.1, 0.1))
	c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

func _keeper_pose() -> Array:
	# returns [center, rotation, arms_up]
	var base := Vector2(640, 374)
	if phase == PH_AIM:
		var crouch := 10.0 + sin(time_alive * 5.0) * 3.0
		if feinted:
			# committed early: already sliding toward the lean side
			var slide := lean_side * 74.0
			return [base + Vector2(slide, crouch + 8.0), lean_side * 0.34, 0.55]
		var lean_off := lean_side * 30.0
		return [base + Vector2(lean_off, crouch), lean_side * 0.16, 0.12]
	if phase == PH_FLIGHT or phase == PH_RESULT:
		var t := clampf(ball_t, 0.0, 1.0)
		var e := 1.0 - pow(1.0 - t, 2.4)
		var dive := _dive_point() + Vector2(0, 26)
		var center := base.lerp(dive, e)
		if keeper_side == 0:
			center.y = base.y - e * 34.0
		return [center, keeper_side * 1.15 * e, e]
	return [base, 0.0, 0.0]

func _draw_ball(c: Control, p: Vector2, r: float) -> void:
	c.draw_circle(p + Vector2(0, r * 0.55), r * 0.9, Color(0, 0, 0, 0.25))
	c.draw_circle(p, r, Color(0.98, 0.98, 0.99))
	c.draw_arc(p, r, 0, TAU, 32, Color(0.25, 0.28, 0.38), 2.5, true)
	var spin := time_alive * 2.0 + ball_t * 9.0
	c.draw_circle(p, r * 0.34, Color(0.14, 0.16, 0.26))
	for i in 5:
		var a := spin + i * TAU / 5.0
		c.draw_circle(p + Vector2(cos(a), sin(a)) * r * 0.78, r * 0.20, Color(0.14, 0.16, 0.26))
	c.draw_circle(p + Vector2(-r * 0.36, -r * 0.4), r * 0.22, Color(1, 1, 1, 0.8))

func draw_game(c: Control) -> void:
	var w := W()
	var h := H()
	var g := _goal()
	# --- stands + crowd (behind goal, below HUD)
	c.draw_rect(Rect2(0, 100, w, 108), Color(0.05, 0.10, 0.28))
	c.draw_rect(Rect2(0, 100, w, 14), Color(0.10, 0.20, 0.48))
	for d in crowd:
		var bob := sin(time_alive * 6.0 + float(d["x"]) * 0.05) * (2.6 if phase == PH_RESULT and outcome == 1 else 1.1)
		c.draw_circle(Vector2(float(d["x"]), float(d["y"]) + bob), 4.6, d["c"])
	# side stands with crowd
	for sx0 in [0.0, w - 322.0]:
		c.draw_rect(Rect2(sx0, 208, 322, 196), Color(0.05, 0.10, 0.28))
		for row_i in 7:
			for col_i in 16:
				var jx := sin(float(row_i * 31 + col_i * 17)) * 5.0
				var jy := cos(float(row_i * 13 + col_i * 29)) * 3.0
				var cc: Color = crowd[(row_i * 16 + col_i) % crowd.size()]["c"]
				c.draw_circle(Vector2(sx0 + 16 + col_i * 19.5 + jx, 228 + row_i * 25 + jy), 5.2, cc)
		c.draw_rect(Rect2(sx0, 208, 322, 10), Color(0.10, 0.20, 0.48))
	# banners
	rrect(c, Rect2(70, 118, 230, 44), 10, accent(), Color.WHITE, 2)
	dtext(c, "HOME", Vector2(185, 140), 30, Color(0.10, 0.14, 0.34))
	rrect(c, Rect2(w - 300, 118, 230, 44), 10,
		Color(0.80, 0.24, 0.24), Color.WHITE, 2)
	dtext(c, "AWAY", Vector2(w - 185, 140), 30, Color.WHITE)
	# floodlights
	for fx in [56.0, w - 56.0]:
		c.draw_line(Vector2(fx, 208), Vector2(fx, 112), Color(0.75, 0.82, 0.95), 7.0, true)
		c.draw_circle(Vector2(fx, 108), 34, Color(1, 0.97, 0.8, 0.30))
		for i in 4:
			c.draw_circle(Vector2(fx - 15 + (i % 2) * 30, 98 + (i / 2) * 20), 8, Color(1, 0.98, 0.88))
	# --- pitch
	c.draw_rect(Rect2(0, 470, w, h - 470), Color(0.10, 0.52, 0.28))
	for i in 8:
		if i % 2 == 0:
			var x0 := i * w / 8.0
			c.draw_polygon(PackedVector2Array([Vector2(x0 + 60, 470), Vector2(x0 + w / 8.0 + 60, 470),
				Vector2(x0 + w / 8.0 - 40, h), Vector2(x0 - 40, h)]),
				PackedColorArray([Color(0.13, 0.60, 0.32)]))
	# penalty box lines
	c.draw_line(Vector2(180, 470), Vector2(110, h), Color(1, 1, 1, 0.75), 5.0, true)
	c.draw_line(Vector2(w - 180, 470), Vector2(w - 110, h), Color(1, 1, 1, 0.75), 5.0, true)
	c.draw_line(Vector2(150, 540), Vector2(w - 150, 540), Color(1, 1, 1, 0.45), 4.0, true)
	c.draw_arc(_spot(), 92, PI * 0.08, PI * 0.92, 36, Color(1, 1, 1, 0.6), 4.0, true)
	c.draw_circle(_spot() + Vector2(0, 16), 7, Color.WHITE)
	# ad boards flanking the goal
	for bx in [26.0, w - 306.0]:
		rrect(c, Rect2(bx, 404, 280, 58), 10, Color(0.06, 0.16, 0.42), accent(), 3)
	dtext(c, "PENALTY HERO", Vector2(166, 433), 30, accent())
	dtext(c, "TOP BINS = 300", Vector2(w - 166, 433), 30, Color.WHITE)
	# --- goal: net, zone tints, frame
	c.draw_rect(g, Color(0.05, 0.22, 0.16, 0.85))
	if phase == PH_AIM:
		var zw := g.size.x / 3.0
		var zh := g.size.y / 2.0
		var tints: Array = [[0.20, 0.06, 0.20], [0.12, 0.03, 0.12]]
		for row_i in 2:
			for col_i in 3:
				c.draw_rect(Rect2(g.position + Vector2(col_i * zw, row_i * zh), Vector2(zw, zh)),
					Color(accent(), float(tints[row_i][col_i])))
				dtext(c, str(_zone_points(g.position + Vector2(col_i * zw + zw / 2, row_i * zh + zh / 2))),
					g.position + Vector2(col_i * zw + zw / 2, row_i * zh + 30), 27, Color(1, 1, 1, 0.75))
	# net grid with ripple
	var ripple := net_ripple * 14.0
	for i in range(0, 21):
		var x := g.position.x + i * g.size.x / 20.0
		var pts := PackedVector2Array()
		for k in 9:
			var y := g.position.y + k * g.size.y / 8.0
			var off := sin(y * 0.05 - time_alive * 18.0) * ripple * \
				maxf(0.0, 1.0 - Vector2(x, y).distance_to(shot_pos) / 260.0)
			pts.append(Vector2(x + off, y))
		c.draw_polyline(pts, Color(1, 1, 1, 0.34), 1.6, true)
	for i in range(0, 11):
		var y := g.position.y + i * g.size.y / 10.0
		c.draw_line(Vector2(g.position.x, y), Vector2(g.position.x + g.size.x, y), Color(1, 1, 1, 0.30), 1.6, true)
	# keeper (behind frame front, in front of net)
	var pose := _keeper_pose()
	_draw_keeper(c, pose[0], float(pose[1]), float(pose[2]))
	# lean tell: chevrons at the keeper's feet pointing his lean way
	if phase == PH_AIM and not feinted:
		var dir_s := float(lean_side)
		var pulse := 0.55 + 0.35 * sin(time_alive * 6.0)
		for i in 2:
			var cx := 640.0 + dir_s * (58.0 + i * 30.0)
			c.draw_polyline(PackedVector2Array([Vector2(cx - dir_s * 10, 448),
				Vector2(cx + dir_s * 12, 462), Vector2(cx - dir_s * 10, 476)]),
				Color(accent(), pulse), 6.0, true)
	# goal frame
	c.draw_line(g.position, g.position + Vector2(0, g.size.y), Color.WHITE, 11.0, true)
	c.draw_line(g.position + Vector2(g.size.x, 0), g.position + g.size, Color.WHITE, 11.0, true)
	c.draw_line(g.position, g.position + Vector2(g.size.x, 0), Color.WHITE, 11.0, true)
	c.draw_line(g.position + Vector2(0, g.size.y), g.position + g.size, Color(1, 1, 1, 0.55), 4.0, true)
	# --- kicker silhouette beside the spot
	var kp := Vector2(522, 596)
	c.draw_circle(kp + Vector2(0, -118), 23, Color(0.98, 0.80, 0.64))
	c.draw_arc(kp + Vector2(0, -126), 23, PI, TAU, 18, Color(0.12, 0.10, 0.10), 11.0, true)
	rrect(c, Rect2(kp + Vector2(-24, -98), Vector2(52, 68)), 14, accent(), Color(1, 1, 1, 0.5), 2)
	c.draw_line(kp + Vector2(-20, -84), kp + Vector2(-46, -38), Color(0.98, 0.80, 0.64), 14.0, true)
	c.draw_line(kp + Vector2(24, -84), kp + Vector2(50, -46), Color(0.98, 0.80, 0.64), 14.0, true)
	var kick_swing := sin(clampf(ball_t, 0.0, 1.0) * PI) * 46.0 if phase == PH_FLIGHT else 0.0
	c.draw_line(kp + Vector2(4, -34), kp + Vector2(-16, 34), Color(0.08, 0.10, 0.28), 17.0, true)
	c.draw_line(kp + Vector2(4, -34), kp + Vector2(38 + kick_swing, 22 - kick_swing * 0.5), Color(0.08, 0.10, 0.28), 17.0, true)
	# --- ball
	var br := 30.0
	if phase == PH_FLIGHT:
		br = lerpf(30.0, 17.0, clampf(ball_t, 0.0, 1.0))
	elif phase == PH_RESULT:
		br = 17.0
	_draw_ball(c, ball_pos, br)
	# --- aim reticle
	if phase == PH_AIM and holding:
		var wob := Vector2.ZERO
		if composure < 35.0:
			wob = Vector2(sin(time_alive * 13.0), cos(time_alive * 11.0)) * (35.0 - composure) * 0.55
		var rp := aim_pos + wob
		var rc := accent2() if power > 0.85 else accent()
		c.draw_arc(rp, 34, 0, TAU, 36, rc, 5.0, true)
		c.draw_arc(rp, 12, 0, TAU, 24, rc, 4.0, true)
		c.draw_line(rp + Vector2(-48, 0), rp + Vector2(-20, 0), rc, 5.0, true)
		c.draw_line(rp + Vector2(20, 0), rp + Vector2(48, 0), rc, 5.0, true)
		c.draw_line(rp + Vector2(0, -48), rp + Vector2(0, -20), rc, 5.0, true)
		c.draw_line(rp + Vector2(0, 20), rp + Vector2(0, 48), rc, 5.0, true)
	# --- FEINT button + composure
	var fr := _feint_rect()
	var feint_ready := phase == PH_AIM and not feinted and composure >= 30.0
	rrect(c, fr, 24, Color(0.75, 0.24, 0.24) if feint_ready else Color(0.30, 0.32, 0.42, 0.9),
		Color(1, 1, 1, 0.7), 3)
	dtext(c, "FEINT" if not feinted else "FEINTED!", fr.get_center() + Vector2(0, -14), 34, Color.WHITE)
	dtext(c, "-30 composure", fr.get_center() + Vector2(0, 24), 25, Color.WHITE, false)
	# composure bar
	var cb := Rect2(34, 556, 232, 30)
	rrect(c, cb, 15, Color(0, 0, 0, 0.45))
	var comp_col := Color(0.30, 0.90, 0.55) if composure >= 35.0 else accent2()
	rrect(c, Rect2(cb.position + Vector2(4, 4), Vector2((cb.size.x - 8) * composure / 100.0, 22)), 11, comp_col)
	# Patch Pass 8: label pill above the bar (white on the green/red
	# fill was CR 1.62/3.03; a pill inside would hide the fill level)
	rrect(c, Rect2(cb.get_center() + Vector2(-96, -52),
		Vector2(192, 34)), 17, Color(0, 0, 0, 0.55))
	dtext(c, "COMPOSURE", cb.get_center() + Vector2(0, -35), 24,
		Color.WHITE)
	# --- power bar (bottom centre)
	var pb := Rect2(470, 664, 340, 34)
	rrect(c, pb, 17, Color(0, 0, 0, 0.45))
	# sweet band 0.50-0.85
	rrect(c, Rect2(pb.position + Vector2(pb.size.x * 0.5, 4), Vector2(pb.size.x * 0.35, 26)), 8,
		Color(0.30, 0.90, 0.55, 0.55))
	if holding or phase == PH_FLIGHT:
		var pc := accent2() if power > 0.85 else accent()
		rrect(c, Rect2(pb.position + Vector2(4, 4), Vector2((pb.size.x - 8) * power, 26)), 13, pc)
	# Patch Pass 8: label pill left of the bar, clear of the fill and
	# the sweet band (white on the gold fill was CR 1.45)
	rrect(c, Rect2(pb.position + Vector2(-124, 0), Vector2(112, 34)),
		17, Color(0, 0, 0, 0.55))
	dtext(c, "POWER", pb.position + Vector2(-68, 17), 24, Color.WHITE)
	# --- kick history pips
	for i in 5:
		var p := Vector2(w - 250.0 + i * 52.0, 640)
		var colr := Color(1, 1, 1, 0.25)
		var label := "•"
		if i < history.size():
			if history[i] == 1:
				colr = Color(0.30, 0.90, 0.55)
				label = "✓"
			elif history[i] == -1:
				colr = accent()
				label = "⊘"
			else:
				colr = accent2()
				label = "✗"
		c.draw_circle(p, 22, colr)
		c.draw_arc(p, 22, 0, TAU, 28, Color(1, 1, 1, 0.8), 3.0, true)
		dtext(c, label, p, 26, Color.WHITE)
	if sudden:
		rrect(c, Rect2(w - 277, 574, 262, 36), 18, Color(0, 0, 0, 0.55))
		dtext(c, "SUDDEN DEATH", Vector2(w - 146, 592), 28,
			Color(1.0, 0.55, 0.50))
	# --- messages
	if phase == PH_RESULT and result_text != "":
		var scale_p := 1.0 + maxf(0.0, result_t - 0.72) * 1.2
		dtext(c, result_text, Vector2(640, 262), int(72.0 * scale_p),
			Color(0.45, 1.0, 0.62) if outcome == 1 else accent2())
	elif msg_t > 0.0 and msg != "":
		rrect(c, Rect2(306, 104, 668, 46), 20, Color(0, 0, 0, 0.5))
		dtext(c, msg, Vector2(640, 127), 26, accent())
	elif phase == PH_AIM and not holding:
		dtext(c, "He leans %s — where are you putting it?" % ("LEFT" if lean_side < 0 else "RIGHT"),
			Vector2(640, 127), 29, Color(1, 1, 1, 0.92))

func draw_menu_art(c: Control) -> void:
	var center := Vector2(W() * 0.5, H() * 0.36 + sin(time_alive * 2.2) * 6.0)
	c.draw_circle(center, 122, Color(accent(), 0.15))
	c.draw_arc(center, 122, 0, TAU, 48, Color(1, 1, 1, 0.35), 3.0, true)
	# mini goal
	var g := Rect2(center + Vector2(-118, -78), Vector2(236, 132))
	c.draw_rect(g, Color(0.05, 0.22, 0.16, 0.9))
	for i in range(1, 8):
		var x := g.position.x + i * g.size.x / 8.0
		c.draw_line(Vector2(x, g.position.y), Vector2(x, g.position.y + g.size.y), Color(1, 1, 1, 0.35), 1.5, true)
	for i in range(1, 5):
		var y := g.position.y + i * g.size.y / 5.0
		c.draw_line(Vector2(g.position.x, y), Vector2(g.position.x + g.size.x, y), Color(1, 1, 1, 0.35), 1.5, true)
	c.draw_line(g.position, g.position + Vector2(0, g.size.y), Color.WHITE, 8.0, true)
	c.draw_line(g.position + Vector2(g.size.x, 0), g.position + g.size, Color.WHITE, 8.0, true)
	c.draw_line(g.position, g.position + Vector2(g.size.x, 0), Color.WHITE, 8.0, true)
	# diving keeper + ball in the top corner (screen space: _draw_keeper
	# resets the canvas transform, so position these absolutely)
	_draw_keeper(c, Vector2(W() * 0.25, H() * 0.60), -0.9, 0.92)
	_draw_ball(c, Vector2(W() * 0.27 + 86, H() * 0.65 - 68), 22)
	c.draw_polygon(star_points(Vector2(W() * 0.27 + 112, H() * 0.65 + 78), 24, 11), PackedColorArray([accent()]))

func selftest_step(_i: int) -> void:
	if phase != PH_AIM:
		return
	if kick_no == 1 and not feinted and not holding:
		press(_feint_rect().get_center())   # show off the feint once
		return
	if holding:
		if power >= 0.55:
			release(aim_pos)
		return
	# shoot the top corner opposite the keeper's lean
	var g := _goal()
	var tx := g.position.x + 58.0 if lean_side > 0 else g.position.x + g.size.x - 58.0
	press(Vector2(tx, g.position.y + 56.0))
