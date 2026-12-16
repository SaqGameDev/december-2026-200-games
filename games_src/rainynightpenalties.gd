# Rainy Night Penalties — penalties on a rain-soaked pitch under
# floodlights. FLICK from the ball toward your corner: flick direction
# is placement, flick length is power. The wet ball SKIDS: struck in
# the green skid band it races low past the keeper, whose dive SLIPS
# short on low shots — he smothers anything central or high instead.
# PUDDLES aquaplane the ball sideways mid-flight (preview dots show
# the bend starting). Sometimes he stays low and guards the corners —
# watch his crouch and go top bins. Overhit and it skids wide.
extends "res://scripts/core.gd"

const PH_AIM := 0
const PH_FLIGHT := 1
const PH_RESULT := 2
const PH_DONE := 3
const FLICK_SCALE := 2.4        # drag px -> target px multiplier
const SWEET_LO := 0.34          # skid band: fast enough to slip him
const SWEET_HI := 0.82          # beyond this it skids wide / long

var phase: int = PH_AIM
var kick_no: int = 1
var kicks_total: int = 6
var goals: int = 0
var target_goals: int = 4
var sudden: bool = false
var keeper_side: int = 0        # -1 left, 0 centre, 1 right (secret)
var keeper_row_y: float = 250.0
var low_guard: bool = false     # he stays low: corners guarded, top open
var puddles: Array = []         # {x, y, rx, ry} aquaplane zones
var dragging: bool = false
var drag_start := Vector2.ZERO
var drag_now := Vector2.ZERO
var power: float = 0.0
var aim_target := Vector2(640, 300)
var shot_pos := Vector2.ZERO
var bend_total: float = 0.0     # lateral aquaplane shift, px
var bend_start_t: float = 2.0   # flight fraction where the bend begins
var aquaplaned: bool = false
var slipped: bool = false
var ball_pos := Vector2(640, 612)
var ball_t: float = 0.0
var flight_dur: float = 0.55
var splashed: bool = false
var outcome: int = 0            # 1 goal, 0 miss, -1 saved
var outcome_pts: int = 0
var bonus_pts: int = 0
var bonus_text: String = ""
var result_text: String = ""
var result_t: float = 0.0
var history: Array[int] = []
var crowd: Array = []           # deterministic stand dots {x, y, c}
var rain_drops: Array = []      # {x, y, v} screen-space streaks
var ripples: Array = []         # {x, y, phase} puddle rain rings
var msg: String = ""
var msg_t: float = 0.0
var bot_wait: int = 0

func game_config() -> Dictionary:
	return {
		"title": "Rainy Night Penalties",
		"subtitle": "Skid it low. He slips.",
		"howto": "FLICK from the ball toward your corner — flick direction is placement, flick length is power. The preview dots show where the skid starts.\n\nThe wet ball SKIDS. Strike it in the green skid band and it races low past the keeper, whose dive SLIPS short on low shots. Central or high shots he smothers with those big wet gloves. Too soft and the ball dies in front of him; too hard and it skids wide off the slick turf.\n\nPUDDLES aquaplane the ball sideways mid-flight — bend one round him for a bonus. Sometimes he stays LOW and guards the corners: watch his crouch, then go top bins instead.\n\n6 kicks: score 4 goals to win (5 from level 4). One short? Sudden death.",
		"hint": "Flick up: low corners slip him",
		"motif": "rainpenalty",
		"has_levels": true,
		"bg_top": Color(0.043, 0.118, 0.227), "bg_bot": Color(0.051, 0.200, 0.122),
		"accent": Color(1.0, 0.824, 0.247), "accent2": Color(0.35, 0.76, 1.0),
		"panel": Color(0.03, 0.08, 0.16, 0.94),
		"ink": Color(1, 1, 1),
	}

func _goal() -> Rect2:
	return Rect2(350, 150, 580, 300)

func _spot() -> Vector2:
	return Vector2(640, 612)

func reset_game() -> void:
	kick_no = 1
	kicks_total = 6
	goals = 0
	sudden = false
	target_goals = 4 if level < 4 else 5
	history.clear()
	msg = ""
	msg_t = 0.0
	crowd.clear()
	var r := RandomNumberGenerator.new()
	r.seed = 7575 + level
	var cols: Array[Color] = [Color(0.85, 0.35, 0.32), Color(0.30, 0.55, 0.95),
		Color(0.95, 0.85, 0.45), Color(0.75, 0.80, 0.88), Color(0.35, 0.80, 0.55)]
	for i in 260:
		crowd.append({"x": r.randf_range(16.0, W() - 16.0),
			"y": r.randf_range(104.0, 146.0),
			"c": cols[r.randi_range(0, cols.size() - 1)]})
	rain_drops.clear()
	for i in 110:
		rain_drops.append({"x": r.randf_range(0.0, W()), "y": r.randf_range(0.0, H()),
			"v": r.randf_range(620.0, 980.0)})
	ripples.clear()
	for i in 26:
		ripples.append({"x": r.randf_range(60.0, W() - 60.0),
			"y": r.randf_range(470.0, 700.0), "phase": r.randf()})
	_new_kick()

func _new_kick() -> void:
	phase = PH_AIM
	dragging = false
	power = 0.0
	ball_pos = _spot()
	ball_t = 0.0
	aim_target = Vector2(640, 300)
	bot_wait = 0
	var roll := rng.randf()
	keeper_side = -1 if roll < 0.4 else (1 if roll > 0.6 else 0)
	keeper_row_y = 238.0 if rng.randf() < 0.5 else 392.0
	var guard_p := minf(0.12 + float(level) * 0.05, 0.40)
	low_guard = rng.randf() < guard_p
	# fresh puddles every kick — read the pitch before you flick
	puddles.clear()
	var n_pud := mini(2 + level, 5)
	for i in n_pud:
		var px := 400.0 + float(i) * (480.0 / float(maxi(n_pud - 1, 1))) \
			+ rng.randf_range(-46.0, 46.0)
		puddles.append({"x": clampf(px, 360.0, 920.0),
			"y": rng.randf_range(482.0, 556.0),
			"rx": rng.randf_range(58.0, 92.0), "ry": rng.randf_range(13.0, 19.0)})

# ---------------------------------------------------------------- input
func press(pos: Vector2) -> void:
	if phase != PH_AIM:
		return
	if pos.y < 380.0:
		return                      # flicks start low, from the ball end
	dragging = true
	drag_start = pos
	drag_now = pos
	power = 0.0
	_update_aim()

func drag(pos: Vector2, _rel: Vector2) -> void:
	if not dragging or phase != PH_AIM:
		return
	drag_now = pos
	_update_aim()

func release(_pos: Vector2) -> void:
	if not dragging or phase != PH_AIM:
		return
	dragging = false
	if power < 0.10:
		power = 0.0
		sfx("tap", 0.9)
		return
	_shoot()

func _update_aim() -> void:
	var v := drag_now - drag_start
	power = clampf(v.length() / 300.0, 0.0, 1.0)
	aim_target = _spot() + v * FLICK_SCALE

# ------------------------------------------------------------ shot model
func _bend_for(target: Vector2) -> Array:
	# sample the straight skid line; first puddle crossed bends the ball
	# away from the puddle centre, harder the faster it aquaplanes
	var bend := 0.0
	var start_t := 2.0
	for k in range(4, 40):
		var t := float(k) / 40.0
		var p := _spot().lerp(target, t)
		for pud in puddles:
			var dx := (p.x - float(pud["x"])) / float(pud["rx"])
			var dy := (p.y - float(pud["y"])) / float(pud["ry"])
			if dx * dx + dy * dy < 1.0:
				var side := signf(p.x - float(pud["x"]))
				if side == 0.0:
					side = signf(target.x - 640.0)
				if side == 0.0:
					side = 1.0
				var strength := minf(30.0 + float(level) * 4.0, 52.0)
				bend = side * strength * (0.55 + power * 0.65)
				start_t = t
				return [bend, start_t]
	return [bend, start_t]

func _zone_points(p: Vector2) -> int:
	var g := _goal()
	var col_i := clampi(int((p.x - g.position.x) / (g.size.x / 3.0)), 0, 2)
	var row_i := 0 if p.y < g.position.y + g.size.y * 0.5 else 1
	var table: Array = [[300, 150, 300], [350, 200, 350]]
	return int(table[row_i][col_i])

func _glove_point(shot: Vector2) -> Vector2:
	# where his gloves end up, after the slip physics of a wet pitch
	if low_guard:
		return Vector2(640.0 + float(keeper_side) * 128.0, 404.0)
	var gx := 640.0 + float(keeper_side) * 188.0
	var gy := keeper_row_y
	var low := shot.y > 372.0
	if low and power >= SWEET_LO and keeper_side != 0:
		# feet go from under him: the dive falls short of the corner
		var slip := maxf(95.0 - float(level) * 8.0, 50.0)
		gx -= float(keeper_side) * slip
		gy = 404.0
	return Vector2(gx, gy)

func _shoot() -> void:
	var target := aim_target
	# underhit dies on the wet turf; overhit skids long and wide
	if power < 0.30:
		target.y += (0.30 - power) * 300.0
	elif power > SWEET_HI:
		var over := power - SWEET_HI
		target.x += rng.randf_range(-1.0, 1.0) * over * 420.0
		target.y -= over * 190.0
	var bend_info := _bend_for(target)
	bend_total = float(bend_info[0])
	bend_start_t = float(bend_info[1])
	aquaplaned = bend_start_t < 1.5
	shot_pos = target + Vector2(bend_total, 0)
	var g := _goal()
	var inside := g.has_point(shot_pos)
	var low := shot_pos.y > 372.0
	var central := absf(shot_pos.x - 640.0) < 98.0
	slipped = low and power >= SWEET_LO and keeper_side != 0 and not low_guard
	# Patch9 fresh-eyes: cap keeper reach growth (was unbounded; every
	# other difficulty term already caps by L10).
	var reach := 76.0 + float(mini(level, 10)) * 4.0
	if central:
		reach += 48.0               # smothered by the big wet gloves
	elif shot_pos.y < 300.0:
		reach += 16.0               # high shots he plucks out
	if low_guard and low:
		reach += 52.0
	elif low_guard and shot_pos.y < 280.0:
		reach -= 34.0               # stayed low: top bins are open
	if power >= SWEET_LO and power <= SWEET_HI:
		reach -= 14.0               # skid speed beats his reaction
	elif power < 0.30:
		reach += 42.0
	if slipped:
		reach = 56.0 + float(mini(level, 10)) * 3.0
	if not inside:
		outcome = 0
	elif shot_pos.distance_to(_glove_point(shot_pos)) <= reach:
		outcome = -1
	else:
		outcome = 1
	outcome_pts = 0
	bonus_pts = 0
	bonus_text = ""
	if outcome == 1:
		outcome_pts = _zone_points(shot_pos)
		if slipped:
			bonus_pts += 50
			bonus_text = "He slipped! +50"
		if aquaplaned:
			bonus_pts += 50
			bonus_text = "Aquaplane! +50" if bonus_text == "" else "Slip + aquaplane +100"
	phase = PH_FLIGHT
	ball_t = 0.0
	splashed = false
	flight_dur = clampf(0.66 - power * 0.30, 0.36, 0.66)
	sfx("shoot", 0.75 + power * 0.5)
	buzz(30)
	burst(_spot() + Vector2(0, 22), Color(0.65, 0.82, 1.0), 18, 230.0)

func tick_game(delta: float) -> void:
	msg_t = maxf(0.0, msg_t - delta)
	if phase == PH_FLIGHT:
		ball_t += delta / flight_dur
		var t := clampf(ball_t, 0.0, 1.0)
		var e := 1.0 - pow(1.0 - t, 1.7)
		var base := _spot().lerp(shot_pos - Vector2(bend_total, 0), e)
		var bend_frac := 0.0
		if aquaplaned and t > bend_start_t:
			bend_frac = clampf((t - bend_start_t) / maxf(1.0 - bend_start_t, 0.05), 0.0, 1.0)
			bend_frac = bend_frac * bend_frac
			if not splashed:
				splashed = true
				burst(ball_pos, Color(0.70, 0.88, 1.0), 22, 280.0)
				sfx("pop", 1.25)
		ball_pos = base + Vector2(bend_total * bend_frac, 0)
		ball_pos.y -= sin(t * PI) * (8.0 + power * 16.0)
		if rng.randf() < 0.55:
			burst(ball_pos + Vector2(0, 12), Color(0.70, 0.88, 1.0, 0.8), 2, 90.0)
		if ball_t >= 1.0:
			_resolve()
	elif phase == PH_RESULT:
		result_t -= delta
		if outcome == -1:
			ball_pos += Vector2(-float(keeper_side) * 90.0 - 20.0, 150.0) * delta
		elif outcome == 0:
			ball_pos += Vector2(signf(shot_pos.x - 640.0) * 70.0, -36.0) * delta
		if result_t <= 0.0:
			_next_kick()

func _resolve() -> void:
	phase = PH_RESULT
	result_t = 0.95
	history.append(outcome)
	if outcome == 1:
		goals += 1
		result_text = "GOAL! HE SLIPPED!" if slipped else "GOAL!"
		add_score(outcome_pts, shot_pos + Vector2(0, -52), accent())
		if bonus_pts > 0:
			add_score(bonus_pts)
			popup(shot_pos + Vector2(0, 84), bonus_text, accent2())
		burst(shot_pos, accent(), 28, 330.0)
		burst(shot_pos, Color(0.70, 0.88, 1.0), 18, 240.0)
		sfx("success", 1.05)
		buzz(45)
		if slipped:
			burst(_glove_point(shot_pos) + Vector2(0, 46), Color(0.70, 0.88, 1.0), 24, 300.0)
			do_shake(4.0)
	elif outcome == -1:
		var central := absf(shot_pos.x - 640.0) < 98.0
		result_text = "SMOTHERED!" if central or power < 0.30 else "SAVED!"
		popup(shot_pos + Vector2(0, -52),
			"He stayed low!" if low_guard and shot_pos.y > 372.0 else
			("Too soft — it died!" if power < 0.30 else "Big wet gloves!"),
			accent2())
		burst(shot_pos, accent2(), 16, 230.0)
		sfx("hit", 0.8)
		do_shake(5.0)
	else:
		var g := _goal()
		var over := shot_pos.y < g.position.y - 6.0
		result_text = "SKIDDED OVER!" if over and power > SWEET_HI else \
			("OVER THE BAR!" if over else
			("SKIDDED WIDE!" if power > SWEET_HI else "WIDE!"))
		sfx("fail", 1.1)
		popup(shot_pos + Vector2(0, -52),
			"Too much skid!" if power > SWEET_HI else
			("The puddle bent it!" if aquaplaned else "No goal"),
			Color(1, 1, 1, 0.92))

func _next_kick() -> void:
	if sudden:
		phase = PH_DONE
		if outcome == 1:
			game_over(true, "Sudden-death hero in the rain! %d goals." % goals)
		else:
			game_over(false, "Sudden death denied you. %d goals, target was %d." % [goals, target_goals])
		return
	if kick_no >= kicks_total:
		if goals >= target_goals:
			phase = PH_DONE
			game_over(true, "Rainy-night shootout won: %d goals from %d kicks!" % [goals, kicks_total])
		elif goals == target_goals - 1:
			sudden = true
			kick_no += 1
			msg = "SUDDEN DEATH — score to win!"
			msg_t = 2.2
			sfx("levelup", 0.8)
			_new_kick()
		else:
			phase = PH_DONE
			game_over(false, "%d goals — the target was %d. Skid it low, in the band!" % [goals, target_goals])
		return
	kick_no += 1
	_new_kick()

func hud_text() -> String:
	return "Kick %d/%d • %d/%d" % [mini(kick_no, kicks_total), kicks_total, goals, target_goals]

# ---------------------------------------------------------------- drawing
# NOTE: no draw_set_transform anywhere in this game, so menu art is safe
# under core's landscape two-column transform.
func _draw_keeper(c: Control, center: Vector2, lean: float, arms_up: float, slip: float) -> void:
	var skin := Color(0.80, 0.58, 0.42)
	var shirt := Color(1.0, 0.80, 0.16)          # floodlight-yellow kit
	var top := center + Vector2(lean * 44.0, -54 + slip * 22.0)
	# legs: slip splays them wide on the slick turf
	var splay := 34.0 + slip * 46.0
	c.draw_line(center + Vector2(-10, 28), center + Vector2(-splay - lean * 16.0, 92), Color(0.12, 0.12, 0.18), 16.0, true)
	c.draw_line(center + Vector2(10, 28), center + Vector2(splay - lean * 16.0, 92), Color(0.12, 0.12, 0.18), 16.0, true)
	c.draw_circle(center + Vector2(-splay - lean * 16.0, 96), 10, Color(0.10, 0.10, 0.14))
	c.draw_circle(center + Vector2(splay - lean * 16.0, 96), 10, Color(0.10, 0.10, 0.14))
	# torso
	rrect(c, Rect2(top + Vector2(-31, 0), Vector2(62, 66)), 15, shirt, Color(1, 1, 1, 0.55), 2)
	c.draw_rect(Rect2(top + Vector2(-31, 30), Vector2(62, 10)), Color(0.10, 0.16, 0.34))
	dtext(c, "1", top + Vector2(0, 20), 30, Color(0.10, 0.16, 0.34))
	# arms + big wet gloves
	var hand_l := top + Vector2(-82 + lean * 30.0, 18 - arms_up * 54.0 + slip * 30.0)
	var hand_r := top + Vector2(82 + lean * 30.0, 18 - arms_up * 54.0 + slip * 30.0)
	c.draw_line(top + Vector2(-26, 12), hand_l, shirt.darkened(0.12), 15.0, true)
	c.draw_line(top + Vector2(26, 12), hand_r, shirt.darkened(0.12), 15.0, true)
	c.draw_circle(hand_l, 16, Color(0.96, 0.96, 0.98))
	c.draw_circle(hand_r, 16, Color(0.96, 0.96, 0.98))
	c.draw_arc(hand_l, 16, 0, TAU, 20, accent2(), 4.0, true)
	c.draw_arc(hand_r, 16, 0, TAU, 20, accent2(), 4.0, true)
	# head, wet hair, grin or grimace
	var head := top + Vector2(0, -26)
	c.draw_circle(head, 24, skin)
	c.draw_arc(head + Vector2(0, -5), 24, PI * 1.02, PI * 1.98, 20, Color(0.16, 0.12, 0.10), 13.0, true)
	c.draw_circle(head + Vector2(-9, -2), 3.2, Color(0.10, 0.10, 0.12))
	c.draw_circle(head + Vector2(9, -2), 3.2, Color(0.10, 0.10, 0.12))
	if slip > 0.4:
		c.draw_arc(head + Vector2(0, 16), 8, PI * 1.15, PI * 1.85, 14, Color(0.35, 0.18, 0.12), 3.5, true)
	else:
		c.draw_arc(head + Vector2(0, 8), 8, 0.15 * PI, 0.85 * PI, 14, Color(0.35, 0.18, 0.12), 3.5, true)

func _keeper_pose() -> Array:
	# returns [center, lean, arms_up, slip]
	var base := Vector2(640, 354)
	if phase == PH_AIM:
		if low_guard:
			# the tell: deep crouch, gloves low, guarding the corners
			return [base + Vector2(0, 30 + sin(time_alive * 6.0) * 2.0), 0.0, -0.35, 0.0]
		var bounce := absf(sin(time_alive * 4.6)) * 9.0
		return [base + Vector2(0, 6 - bounce), sin(time_alive * 2.3) * 0.08, 0.30, 0.0]
	if phase == PH_FLIGHT or phase == PH_RESULT:
		var t := clampf(ball_t, 0.0, 1.0)
		var e := 1.0 - pow(1.0 - t, 2.2)
		var glove := _glove_point(shot_pos)
		var dive := glove + Vector2(-float(keeper_side) * 30.0, 26)
		var center := base.lerp(dive, e)
		if keeper_side == 0 and not low_guard:
			center.y = base.y - e * 30.0
		var slip_amt := e if slipped else 0.0
		return [center, float(keeper_side) * e, e, slip_amt]
	return [base, 0.0, 0.0, 0.0]

func _draw_ball(c: Control, p: Vector2, r: float) -> void:
	c.draw_circle(p + Vector2(0, r * 0.66), r * 0.95, Color(0.02, 0.10, 0.16, 0.45))
	c.draw_circle(p, r, Color(0.97, 0.98, 1.0))
	c.draw_arc(p, r, 0, TAU, 32, Color(0.35, 0.45, 0.60), 2.5, true)
	var spin := time_alive * 1.2 + ball_t * 11.0
	c.draw_circle(p, r * 0.34, Color(0.10, 0.16, 0.34))
	for i in 5:
		var a := spin + i * TAU / 5.0
		c.draw_circle(p + Vector2(cos(a), sin(a)) * r * 0.78, r * 0.20, accent2())
	c.draw_circle(p + Vector2(-r * 0.36, -r * 0.42), r * 0.24, Color(1, 1, 1, 0.95))
	# rain beads on the wet ball
	for i in 5:
		var a2 := spin * 0.6 + i * 1.31
		c.draw_circle(p + Vector2(cos(a2), sin(a2)) * r * 0.56, 2.6, Color(0.75, 0.90, 1.0))

func draw_game(c: Control) -> void:
	var w := W()
	var h := H()
	var g := _goal()
	# --- night stands with crowd + banners
	c.draw_rect(Rect2(0, 96, w, 58), Color(0.07, 0.13, 0.26))
	for d in crowd:
		var bob_y := sin(time_alive * 5.0 + float(d["x"]) * 0.05) * 1.6
		c.draw_circle(Vector2(float(d["x"]), float(d["y"]) + bob_y), 4.6, d["c"])
	rrect(c, Rect2(140, 100, 252, 34), 8, Color(0.10, 0.30, 0.62, 0.95))
	dtext(c, "RAIN OR SHINE", Vector2(266, 117), 26, Color.WHITE)
	rrect(c, Rect2(888, 100, 252, 34), 8, Color(0.62, 0.16, 0.22, 0.95))
	dtext(c, "NIGHT OWLS FC", Vector2(1014, 117), 26, Color.WHITE)
	# --- floodlights with light cones through the rain
	for fx in [92.0, w - 92.0]:
		c.draw_line(Vector2(fx, 300), Vector2(fx, 128), Color(0.45, 0.52, 0.62), 9.0, true)
		rrect(c, Rect2(fx - 44, 96, 88, 40), 8, Color(0.16, 0.20, 0.30), Color(1, 1, 1, 0.5), 2)
		for i in 4:
			c.draw_circle(Vector2(fx - 30 + i * 20, 116), 8, Color(1, 0.97, 0.82))
		var inward := 1.0 if fx < w * 0.5 else -1.0
		c.draw_polygon(PackedVector2Array([Vector2(fx, 136),
			Vector2(fx + inward * 330.0, 470), Vector2(fx + inward * 60.0, 500)]),
			PackedColorArray([Color(1, 0.96, 0.78, 0.07)]))
	# --- wet pitch: mowing stripes with a slick sheen
	c.draw_rect(Rect2(0, 450, w, h - 450), Color(0.07, 0.30, 0.16))
	for i in 8:
		if i % 2 == 0:
			c.draw_rect(Rect2(i * w / 8.0, 450, w / 8.0, h - 450), Color(0.09, 0.36, 0.19))
	c.draw_rect(Rect2(0, 450, w, 10), Color(0.55, 0.80, 1.0, 0.20))
	# penalty box lines, glistening
	var line_col := Color(0.92, 0.97, 1.0, 0.75)
	c.draw_line(Vector2(250, 470), Vector2(1030, 470), line_col, 5.0, true)
	c.draw_line(Vector2(250, 470), Vector2(150, 720), line_col, 5.0, true)
	c.draw_line(Vector2(1030, 470), Vector2(1130, 720), line_col, 5.0, true)
	c.draw_arc(_spot() + Vector2(0, 26), 120, PI * 0.08, PI * 0.92, 36, line_col, 5.0, true)
	c.draw_circle(_spot() + Vector2(0, 30), 7, line_col)
	# --- puddles with rain ripples
	for pud in puddles:
		var pc := Vector2(float(pud["x"]), float(pud["y"]))
		var prx := float(pud["rx"])
		var pry := float(pud["ry"])
		var blob := PackedVector2Array()
		for k in 24:
			var a := float(k) / 24.0 * TAU
			var wob := 1.0 + 0.10 * sin(a * 3.0 + float(pud["x"]) * 0.07)
			blob.append(pc + Vector2(cos(a) * prx * wob, sin(a) * pry * wob))
		c.draw_polygon(blob, PackedColorArray([Color(0.36, 0.58, 0.85, 0.62)]))
		c.draw_arc(pc, prx * 0.55, 0.25, PI - 0.25, 22, Color(1, 1, 1, 0.45), 3.0, true)
		c.draw_circle(pc + Vector2(-prx * 0.4, -pry * 0.3), 4.0, Color(1, 0.97, 0.82, 0.8))
	for rp in ripples:
		var ph := fmod(time_alive * 0.9 + float(rp["phase"]), 1.0)
		var rr := 4.0 + ph * 17.0
		c.draw_arc(Vector2(float(rp["x"]), float(rp["y"])), rr, 0, TAU, 22,
			Color(0.75, 0.90, 1.0, 0.5 * (1.0 - ph)), 2.2, true)
	# --- goal: dark net mouth, zone tints, white frame
	c.draw_rect(g, Color(0.04, 0.09, 0.18, 0.88))
	if phase == PH_AIM:
		var zw := g.size.x / 3.0
		var zh := g.size.y / 2.0
		var tints: Array = [[0.16, 0.04, 0.16], [0.24, 0.05, 0.24]]
		for row_i in 2:
			for col_i in 3:
				var gold := row_i == 1 and col_i != 1
				c.draw_rect(Rect2(g.position + Vector2(col_i * zw, row_i * zh), Vector2(zw, zh)),
					Color(accent() if gold else accent2(), float(tints[row_i][col_i])))
				dtext(c, str(_zone_points(g.position + Vector2(col_i * zw + zw / 2, row_i * zh + zh / 2))),
					g.position + Vector2(col_i * zw + zw / 2, row_i * zh + 30), 27,
					accent() if gold else Color(1, 1, 1, 0.85))
		if low_guard:
			dtext(c, "HE'S STAYING LOW!", Vector2(640, g.position.y + g.size.y - 24), 27, accent())
	for i in range(0, 13):
		var x := g.position.x + i * g.size.x / 12.0
		c.draw_line(Vector2(x, g.position.y), Vector2(x, g.position.y + g.size.y),
			Color(0.85, 0.92, 1.0, 0.34), 2.0, true)
	for i in range(0, 7):
		var y := g.position.y + i * g.size.y / 6.0
		c.draw_line(Vector2(g.position.x, y), Vector2(g.position.x + g.size.x, y),
			Color(0.85, 0.92, 1.0, 0.30), 2.0, true)
	# keeper in front of the net
	var pose := _keeper_pose()
	_draw_keeper(c, pose[0], float(pose[1]), float(pose[2]), float(pose[3]))
	# white frame over keeper edges
	var frame_col := Color(0.96, 0.98, 1.0)
	c.draw_line(g.position + Vector2(0, g.size.y + 8), g.position + Vector2(0, -4), frame_col, 13.0, true)
	c.draw_line(g.position + Vector2(g.size.x, g.size.y + 8), g.position + Vector2(g.size.x, -4), frame_col, 13.0, true)
	c.draw_line(g.position + Vector2(-8, 0), g.position + Vector2(g.size.x + 8, 0), frame_col, 13.0, true)
	c.draw_circle(g.position, 11, frame_col)
	c.draw_circle(g.position + Vector2(g.size.x, 0), 11, frame_col)
	# --- kicker in a soaked kit beside the spot
	var kp := Vector2(512, 608)
	c.draw_circle(kp + Vector2(0, -114), 23, Color(0.62, 0.42, 0.30))
	c.draw_arc(kp + Vector2(0, -122), 23, PI, TAU, 18, Color(0.10, 0.08, 0.08), 12.0, true)
	rrect(c, Rect2(kp + Vector2(-25, -94), Vector2(54, 64)), 14, Color(0.10, 0.30, 0.68), Color(1, 1, 1, 0.5), 2)
	c.draw_rect(Rect2(kp + Vector2(-25, -62), Vector2(54, 9)), accent())
	c.draw_line(kp + Vector2(-21, -80), kp + Vector2(-48, -34), Color(0.62, 0.42, 0.30), 14.0, true)
	c.draw_line(kp + Vector2(25, -80), kp + Vector2(52, -42), Color(0.62, 0.42, 0.30), 14.0, true)
	var kick_swing := sin(clampf(ball_t, 0.0, 1.0) * PI) * 48.0 if phase == PH_FLIGHT else 0.0
	c.draw_line(kp + Vector2(4, -32), kp + Vector2(-16, 34), Color(0.62, 0.42, 0.30), 16.0, true)
	c.draw_line(kp + Vector2(4, -32), kp + Vector2(40 + kick_swing, 22 - kick_swing * 0.5), Color(0.62, 0.42, 0.30), 16.0, true)
	rrect(c, Rect2(kp + Vector2(-23, -34), Vector2(52, 26)), 9, Color(0.08, 0.10, 0.20))
	# --- flick preview: skid dots, bend included, fading out early
	if phase == PH_AIM and dragging and power > 0.04:
		var bend_info := _bend_for(aim_target)
		var pv_bend := float(bend_info[0])
		var pv_start := float(bend_info[1])
		for k in range(1, 17):
			var t := float(k) / 26.0
			var p := _spot().lerp(aim_target, t)
			if pv_start < 1.5 and t > pv_start:
				var bf := clampf((t - pv_start) / maxf(1.0 - pv_start, 0.05), 0.0, 1.0)
				p.x += pv_bend * bf * bf
			var in_band := power >= SWEET_LO and power <= SWEET_HI
			c.draw_circle(p, 7.5 - float(k) * 0.22,
				Color(accent() if in_band else accent2(), 0.9 - float(k) * 0.045))
		# reticle at the projected placement
		var rp := aim_target + Vector2(pv_bend, 0)
		var rc := accent() if power >= SWEET_LO and power <= SWEET_HI else \
			(Color(1, 0.45, 0.40) if power > SWEET_HI else accent2())
		c.draw_arc(rp, 30, 0, TAU, 36, rc, 5.0, true)
		c.draw_circle(rp, 6, rc)
	# --- ball
	var br := 30.0
	if phase == PH_FLIGHT:
		br = lerpf(30.0, 17.0, clampf(ball_t, 0.0, 1.0))
	elif phase == PH_RESULT:
		br = 17.0
	_draw_ball(c, ball_pos if phase != PH_AIM else _spot(), br)
	if phase == PH_AIM and not dragging:
		c.draw_arc(_spot(), 46.0 + sin(time_alive * 5.0) * 4.0, 0, TAU, 40,
			Color(accent(), 0.75), 4.0, true)
	# --- skid power bar (bottom centre): green band is the sweet spot
	var pb := Rect2(455, 668, 370, 34)
	rrect(c, pb, 17, Color(0, 0, 0, 0.50))
	rrect(c, Rect2(pb.position + Vector2(pb.size.x * SWEET_LO, 4),
		Vector2(pb.size.x * (SWEET_HI - SWEET_LO), 26)), 8, Color(0.30, 0.90, 0.55, 0.55))
	rrect(c, Rect2(pb.position + Vector2(pb.size.x * SWEET_HI, 4),
		Vector2(pb.size.x * (1.0 - SWEET_HI) - 4, 26)), 8, Color(0.95, 0.30, 0.24, 0.45))
	if dragging or phase == PH_FLIGHT:
		rrect(c, Rect2(pb.position + Vector2(4, 4), Vector2((pb.size.x - 8) * power, 26)), 13,
			Color(1, 0.45, 0.40) if power > SWEET_HI else accent())
	rrect(c, Rect2(pb.get_center() - Vector2(183, 15), Vector2(366, 30)),
		15, Color(0, 0, 0, 0.68))
	dtext(c, "SKID POWER — GREEN = SLIP", pb.get_center() + Vector2(0, -1), 21, Color.WHITE)
	# --- kick history pips (bottom right)
	for i in kicks_total:
		var p := Vector2(w - 316.0 + i * 50.0, 640)
		var colr := Color(0.16, 0.24, 0.36, 0.75)
		var label := "•"
		if i < history.size():
			if history[i] == 1:
				colr = Color(0.30, 0.90, 0.55)
				label = "✓"
			elif history[i] == -1:
				colr = accent()
				label = "⊘"
			else:
				colr = Color(1, 0.45, 0.40)
				label = "✗"
		c.draw_circle(p, 21, colr)
		c.draw_arc(p, 21, 0, TAU, 28, Color(1, 1, 1, 0.85), 3.0, true)
		dtext(c, label, p, 26, Color.WHITE if label == "•" else Color(0.08, 0.14, 0.10))
	if sudden:
		dtext(c, "SUDDEN DEATH", Vector2(w - 148, 596), 28, accent())
	# --- messages
	if phase == PH_RESULT and result_text != "":
		var scale_p := 1.0 + maxf(0.0, result_t - 0.72) * 1.1
		rrect(c, Rect2(310, 222, 660, 92), 26, Color(0, 0, 0, 0.45))
		dtext(c, result_text, Vector2(640, 268), int(56.0 * scale_p),
			Color(0.45, 1.0, 0.62) if outcome == 1 else accent2())
	elif msg_t > 0.0 and msg != "":
		rrect(c, Rect2(326, 102, 628, 46), 20, Color(0, 0, 0, 0.55))
		dtext(c, msg, Vector2(640, 125), 26, accent())
	elif phase == PH_AIM and not dragging:
		var tip := "He's staying low — go top bins!" if low_guard else \
			"Flick low into a gold corner!"
		rrect(c, Rect2(356, 102, 568, 46), 20, Color(0, 0, 0, 0.48))
		dtext(c, tip, Vector2(640, 125), 26, Color(1, 1, 1, 0.95))
	# --- rain streaks over everything
	var slant := 130.0
	for d in rain_drops:
		var ry := fmod(float(d["y"]) + time_alive * float(d["v"]), h + 40.0) - 20.0
		var rx := fmod(float(d["x"]) + time_alive * slant, w + 60.0) - 30.0
		c.draw_line(Vector2(rx, ry), Vector2(rx - 5.0, ry + 26.0),
			Color(0.72, 0.86, 1.0, 0.42), 2.4, true)

func draw_menu_art(c: Control) -> void:
	# centre-relative only; never resets the canvas transform, so core's
	# landscape two-column menu transform stays intact.
	var center := Vector2(W() * 0.5, H() * 0.36 + sin(time_alive * 2.2) * 6.0)
	c.draw_circle(center, 122, Color(accent2(), 0.16))
	c.draw_arc(center, 122, 0, TAU, 48, Color(1, 1, 1, 0.4), 3.0, true)
	# wet pitch sliver + puddle
	rrect(c, Rect2(center + Vector2(-118, 62), Vector2(236, 52)), 10, Color(0.08, 0.34, 0.18))
	c.draw_circle(center + Vector2(38, 92), 30, Color(0.36, 0.58, 0.85, 0.65))
	c.draw_circle(center + Vector2(-58, 100), 20, Color(0.36, 0.58, 0.85, 0.55))
	# mini goal
	var g := Rect2(center + Vector2(-104, -80), Vector2(208, 128))
	c.draw_rect(g, Color(0.04, 0.09, 0.18, 0.88))
	for i in range(1, 7):
		var x := g.position.x + i * g.size.x / 7.0
		c.draw_line(Vector2(x, g.position.y), Vector2(x, g.position.y + g.size.y),
			Color(0.85, 0.92, 1.0, 0.4), 2.0, true)
	for i in range(1, 4):
		var y := g.position.y + i * g.size.y / 4.0
		c.draw_line(Vector2(g.position.x, y), Vector2(g.position.x + g.size.x, y),
			Color(0.85, 0.92, 1.0, 0.36), 2.0, true)
	c.draw_line(g.position + Vector2(0, g.size.y), g.position + Vector2(0, -4), Color.WHITE, 11.0, true)
	c.draw_line(g.position + Vector2(g.size.x, g.size.y), g.position + Vector2(g.size.x, -4), Color.WHITE, 11.0, true)
	c.draw_line(g.position + Vector2(-8, 0), g.position + Vector2(g.size.x + 8, 0), Color.WHITE, 11.0, true)
	# keeper slipped short, ball skidding into the low corner
	_draw_keeper(c, center + Vector2(-30, -2), -0.8, 0.4, 0.9)
	_draw_ball(c, center + Vector2(78, 34), 20)
	# skid spray + rain
	for i in 6:
		var sx := center.x + 30.0 + float(i) * 9.0
		c.draw_circle(Vector2(sx, center.y + 52.0 - float(i % 3) * 6.0), 3.6,
			Color(0.75, 0.90, 1.0, 0.85))
	for i in 14:
		var rx := center.x - 108.0 + fmod(float(i) * 37.0 + time_alive * 130.0, 216.0)
		var ry := center.y - 112.0 + fmod(float(i) * 53.0 + time_alive * 640.0, 220.0)
		c.draw_line(Vector2(rx, ry), Vector2(rx - 4.0, ry + 20.0),
			Color(0.72, 0.86, 1.0, 0.5), 2.4, true)
	c.draw_polygon(star_points(center + Vector2(104, -98), 20, 9.5), PackedColorArray([accent()]))

func selftest_step(_i: int) -> void:
	if phase != PH_AIM:
		return
	if dragging:
		bot_wait += 1
		if bot_wait >= 5:
			release(drag_now)
		return
	# flick into a low gold corner (top corner if he stays low),
	# pre-compensating the puddle aquaplane bend
	var g := _goal()
	var left := kick_no % 2 == 1
	var tx := g.position.x + 54.0 if left else g.position.x + g.size.x - 54.0
	var ty := 212.0 if low_guard else 406.0
	power = 0.45
	var base_tx := tx
	for iter in 3:
		var info := _bend_for(Vector2(tx, ty))
		tx = base_tx - float(info[0])
	var target := Vector2(tx, ty)
	var vec := (target - _spot()) / FLICK_SCALE
	press(_spot())
	drag(_spot() + vec, Vector2.ZERO)
	bot_wait = 0
