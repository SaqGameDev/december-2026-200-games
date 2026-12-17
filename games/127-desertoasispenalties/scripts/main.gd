# Desert Oasis Penalties — penalties at a desert oasis under a
# brutal midday sun. HEAT SHIMMER bends the whole goal view: the
# frame, net and keeper wobble, your aim ring shows the scatter
# you will really get, and the keeper's honest lean (he shifts his
# weight toward his dive side) is hidden in the wobble. Wait and
# the shimmer settles — scatter shrinks, the lean reads clearly —
# but the CROWD TIMER runs the whole time: goals pay a time bonus,
# a clear-view "cool head" bonus, and if the timer empties the
# kick is forfeited. Strike early and wild, or wait and be sure.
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
var keeper_side: int = 0        # -1 left, 0 stays centre, 1 right
var keeper_row: int = 0         # 0 dives high, 1 dives low
var aim_t: float = 0.0          # seconds spent on this kick
var crowd_total: float = 8.5
var crowd_left: float = 8.5
var last_tick_sec: int = 99
var aiming: bool = false
var aim_pos := Vector2(640, 300)
var shot_pos := Vector2.ZERO
var amp_at_shot: float = 0.0
var ball_pos := Vector2(640, 568)
var ball_t: float = 0.0
var outcome: int = 0            # 1 goal, 0 miss/post/late, -1 saved
var outcome_pts: int = 0
var bonus_pts: int = 0
var hit_post: bool = false
var late: bool = false
var result_text: String = ""
var result_t: float = 0.0
var msg: String = ""
var msg_t: float = 0.0
var crowd: Array = []
var bot_stage: int = 0
var bot_wait: int = 0

func game_config() -> Dictionary:
	return {
		"title": "Desert Oasis Penalties",
		"subtitle": "Beat the shimmer. Beat the crowd.",
		"howto": "Penalties at a desert oasis under a brutal sun. Heat shimmer bends the goal view: the frame and keeper wobble, and your aim ring shows the real scatter on your shot. The keeper leans honestly toward his dive side, but the shimmer hides it.\n\nWait and the shimmer settles — scatter shrinks and his lean reads clearly. But the crowd timer runs while you wait: goals pay a time bonus plus a clear-view cool-head bonus, and if the timer empties your kick is forfeited.\n\nDrag on the goal to place your shot, release to strike. Score 4 goals from 6 kicks. Corners pay most — mind the posts, especially while the view still swims.",
		"hint": "Wait for shimmer to clear",
		"motif": "desertoasis",
		"has_levels": true,
		"bg_top": Color(0.180, 0.498, 0.761), "bg_bot": Color(0.851, 0.557, 0.290),
		"accent": Color(1.0, 0.478, 0.161), "accent2": Color(0.071, 0.710, 0.651),
		"panel": Color(0.07, 0.19, 0.23, 0.94),
		"ink": Color(1, 1, 1),
	}

func _goal() -> Rect2:
	return Rect2(370, 150, 540, 300)

func _spot() -> Vector2:
	return Vector2(640, 568)

# Shimmer amplitude in pixels: wild at the whistle, settling as you
# wait. This one number drives the visual wobble, the aim ring and
# the real scatter applied to the shot on release.
func _amp() -> float:
	# Patch 10: cap shimmer growth at L8 — crowd timer floors at 5s,
	# uncapped scatter was still ~27px when the timer emptied at L25.
	var start := 46.0 + float(mini(level, 8)) * 4.0
	var tau := 1.02 + float(mini(level, 8)) * 0.07
	return 3.0 + start * exp(-aim_t / tau)

func _crowd_total() -> float:
	return maxf(5.0, 8.5 - float(level - 1) * 0.45)

func _glove() -> Vector2:
	if keeper_side == 0:
		return Vector2(640, 300)
	return Vector2(640.0 + float(keeper_side) * 185.0,
		238.0 if keeper_row == 0 else 362.0)

func _save_radius() -> float:
	var base := 128.0 if keeper_side == 0 else 112.0
	return minf(140.0, base + float(level) * 3.0)

func reset_game() -> void:
	kick_no = 1
	goals = 0
	msg = ""
	msg_t = 0.0
	crowd.clear()
	var r := RandomNumberGenerator.new()
	r.seed = 12701 + level
	var cols: Array[Color] = [Color(0.90, 0.35, 0.32), Color(0.16, 0.62, 0.62),
		Color(0.95, 0.80, 0.35), Color(0.45, 0.55, 0.90), Color(0.92, 0.92, 0.88),
		Color(0.55, 0.75, 0.40)]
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
	aim_pos = Vector2(640, 300)
	aim_t = 0.0
	crowd_total = _crowd_total()
	crowd_left = crowd_total
	last_tick_sec = 99
	ball_pos = _spot()
	ball_t = 0.0
	hit_post = false
	late = false
	result_text = ""
	var pick := rng.randi_range(0, 4)
	keeper_side = [-1, -1, 0, 1, 1][pick]
	keeper_row = rng.randi_range(0, 1)
	bot_stage = 0
	bot_wait = 0
	msg = "Kick %d — shimmer is wild!" % kick_no
	msg_t = 1.6

# ---------------------------------------------------------------- input
func press(pos: Vector2) -> void:
	if phase != PH_AIM or pos.y > 540.0:
		return
	aiming = true
	aim_pos = _clamp_aim(pos)
	sfx("tap", 1.1)

func drag(pos: Vector2, _rel: Vector2) -> void:
	if aiming and phase == PH_AIM:
		aim_pos = _clamp_aim(pos)

func release(_pos: Vector2) -> void:
	if not aiming or phase != PH_AIM:
		return
	aiming = false
	_shoot()

func _clamp_aim(pos: Vector2) -> Vector2:
	return Vector2(clampf(pos.x, 286.0, 994.0), clampf(pos.y, 78.0, 520.0))

func _shoot() -> void:
	amp_at_shot = _amp()
	# the scatter is real: uniform inside the ring the player saw
	var scatter := Vector2(rng.randf_range(-1.0, 1.0),
		rng.randf_range(-0.65, 0.65)) * amp_at_shot * 0.9
	shot_pos = aim_pos + scatter
	var g := _goal()
	var inside := g.has_point(shot_pos)
	hit_post = inside and (shot_pos.x < g.position.x + 16.0
		or shot_pos.x > g.position.x + g.size.x - 16.0
		or shot_pos.y < g.position.y + 15.0)
	late = false
	if not inside or hit_post:
		outcome = 0
	elif shot_pos.distance_to(_glove()) < _save_radius():
		outcome = -1
	else:
		outcome = 1
	outcome_pts = 0
	bonus_pts = 0
	if outcome == 1:
		var corner := absf(shot_pos.x - 640.0) > 170.0 \
			and (shot_pos.y < 242.0 or shot_pos.y > 358.0)
		outcome_pts = 150 if corner else 100
		bonus_pts = mini(48, int(crowd_left) * 6)
		if amp_at_shot <= 12.0:
			bonus_pts += 25
	phase = PH_FLIGHT
	ball_t = 0.0
	sfx("shoot", 0.95)
	buzz(28)
	burst(_spot() + Vector2(0, 18), Color(0.96, 0.85, 0.62), 14, 190.0)

func tick_game(delta: float) -> void:
	msg_t = maxf(0.0, msg_t - delta)
	if phase == PH_AIM:
		aim_t += delta
		crowd_left -= delta
		var sec := int(ceil(crowd_left))
		if sec != last_tick_sec:
			last_tick_sec = sec
			if sec <= 3 and sec >= 1:
				sfx("tap", 1.5)
		if crowd_left <= 0.0:
			_timeout()
	elif phase == PH_FLIGHT:
		aim_t += delta * 2.0
		ball_t += delta / 0.48
		var t := clampf(ball_t, 0.0, 1.0)
		var e := 1.0 - pow(1.0 - t, 1.8)
		ball_pos = _spot().lerp(shot_pos, e)
		ball_pos.y -= sin(t * PI) * 24.0
		if ball_t >= 1.0:
			_resolve()
	elif phase == PH_RESULT:
		aim_t += delta * 2.0
		result_t -= delta
		if outcome == -1:
			ball_pos += Vector2(signf(shot_pos.x - 640.0) * 140.0 + 30.0, 200.0) * delta
		elif outcome == 0 and hit_post:
			ball_pos += Vector2(-signf(shot_pos.x - 640.0) * 180.0, 160.0) * delta
		if result_t <= 0.0:
			_after_kick()

func _timeout() -> void:
	aiming = false
	late = true
	outcome = 0
	hit_post = false
	shot_pos = aim_pos
	phase = PH_RESULT
	result_t = 1.0
	result_text = "TOO LATE!"
	popup(Vector2(640, 404), "The crowd groans!", Color.WHITE)
	sfx("fail", 0.8)
	buzz(60)
	do_shake(4.0)

func _resolve() -> void:
	phase = PH_RESULT
	result_t = 0.95
	var pop := Vector2(clampf(shot_pos.x, 440.0, 840.0),
		maxf(shot_pos.y - 64.0, 198.0))
	if outcome == 1:
		goals += 1
		result_text = "GOAL!"
		add_score(outcome_pts, pop, accent2())
		if bonus_pts > 0:
			add_score(bonus_pts)
			var side_x := 190.0 if shot_pos.x >= 640.0 else 1090.0
			popup(Vector2(side_x, 520), "Bonuses +%d" % bonus_pts, accent())
		burst(shot_pos, accent2(), 26, 320.0)
		burst(shot_pos, Color(1.0, 0.85, 0.45), 16, 240.0)
		sfx("success", 1.05)
		buzz(45)
	elif outcome == -1:
		result_text = "SAVED!"
		popup(pop, "He read it through the heat!", Color.WHITE)
		burst(shot_pos, Color.WHITE, 14, 220.0)
		sfx("hit", 0.85)
		do_shake(4.0)
	else:
		result_text = "OFF THE POST!" if hit_post else "WIDE!"
		popup(pop, "Clang! Shimmer got you." if hit_post else "Into the dunes!",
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
		game_over(false, "%d goals — the oasis crowd wanted %d. Wait for the clear view, but not too long!" % [goals, target_goals])
		return
	if kick_no >= kicks_total:
		phase = PH_DONE
		if goals >= target_goals:
			game_over(true, "Oasis champion! %d goals past the shimmer." % goals)
		else:
			game_over(false, "%d goals — you needed %d. Let it settle, then strike." % [goals, target_goals])
		return
	kick_no += 1
	_new_kick()

func hud_text() -> String:
	return "Kick %d/6 • G%d/4" % [kick_no, goals]

# ---------------------------------------------------------------- drawing
# No draw_set_transform anywhere: menu art stays centre-relative so
# core's landscape two-column menu transform remains intact.
func _wob(y: float) -> float:
	# visual bend of the goal view, scaled by the live shimmer
	return sin(time_alive * 10.0 + y * 0.045) * _amp() * 0.32

func _draw_palm(c: Control, base: Vector2, s: float, flip: float) -> void:
	var trunk := Color(0.48, 0.34, 0.20)
	var top := base + Vector2(flip * 34.0 * s, -190.0 * s)
	var prev := base
	for i in range(1, 7):
		var t := float(i) / 6.0
		var p := base.lerp(top, t) + Vector2(flip * sin(t * PI) * 14.0 * s, 0)
		c.draw_line(prev, p, trunk, 15.0 * s * (1.0 - t * 0.4), true)
		prev = p
	for i in 7:
		var a := -PI * 0.95 + float(i) * PI * 0.16
		var end := top + Vector2(cos(a) * 104.0 * s, sin(a) * 58.0 * s + 30.0 * s)
		var mid := top + Vector2(cos(a) * 58.0 * s, sin(a) * 44.0 * s - 16.0 * s)
		c.draw_polyline(PackedVector2Array([top, mid, end]),
			Color(0.16, 0.55, 0.32), 9.0 * s, true)
	c.draw_circle(top + Vector2(-10 * s, 10 * s), 11.0 * s, Color(0.55, 0.38, 0.18))
	c.draw_circle(top + Vector2(12 * s, 12 * s), 10.0 * s, Color(0.62, 0.44, 0.20))

func _draw_keeper(c: Control, center: Vector2, lean: float, dive: float,
		glance: float) -> void:
	var skin := Color(0.62, 0.42, 0.30)
	var shirt := accent2().darkened(0.12)
	var top := center + Vector2(lean * 30.0, -54.0 + dive * 26.0)
	var splay := 34.0 + dive * 66.0
	c.draw_line(center + Vector2(-10, 24), center + Vector2(-splay, 92),
		Color(0.14, 0.16, 0.26), 16.0, true)
	c.draw_line(center + Vector2(10, 24), center + Vector2(splay, 92),
		Color(0.14, 0.16, 0.26), 16.0, true)
	c.draw_circle(center + Vector2(-splay, 96), 10, Color(0.96, 0.96, 0.96))
	c.draw_circle(center + Vector2(splay, 96), 10, Color(0.96, 0.96, 0.96))
	rrect(c, Rect2(top + Vector2(-32, 0), Vector2(64, 66)), 15, shirt,
		Color(1, 1, 1, 0.55), 2)
	c.draw_circle(top + Vector2(0, 30), 13, Color(1.0, 0.82, 0.35))
	c.draw_circle(top + Vector2(0, 30), 7, accent())
	var hand_l := top + Vector2(-84 + lean * 40.0 - dive * 30.0,
		8.0 - dive * 34.0)
	var hand_r := top + Vector2(84 + lean * 40.0 + dive * 30.0,
		8.0 - dive * 34.0)
	c.draw_line(top + Vector2(-27, 12), hand_l, shirt.darkened(0.15), 15.0, true)
	c.draw_line(top + Vector2(27, 12), hand_r, shirt.darkened(0.15), 15.0, true)
	c.draw_circle(hand_l, 16, Color(0.98, 0.80, 0.30))
	c.draw_circle(hand_r, 16, Color(0.98, 0.80, 0.30))
	c.draw_arc(hand_l, 16, 0, TAU, 24, Color(0.75, 0.55, 0.15), 3.0, true)
	c.draw_arc(hand_r, 16, 0, TAU, 24, Color(0.75, 0.55, 0.15), 3.0, true)
	var head := top + Vector2(glance * 6.0, -26)
	c.draw_circle(head, 24, skin)
	# sun cap + shades: he is dressed for the glare
	c.draw_arc(head + Vector2(0, -5), 24, PI, TAU, 20, accent(), 14.0, true)
	c.draw_rect(Rect2(head + Vector2(-30, -14), Vector2(60, 7)), accent().darkened(0.15))
	rrect(c, Rect2(head + Vector2(-19, -4), Vector2(38, 13)), 6,
		Color(0.08, 0.10, 0.16))
	c.draw_arc(head + Vector2(0, 13), 9, 0.15 * PI, 0.85 * PI, 14,
		Color(0.30, 0.16, 0.10), 3.5, true)

func _keeper_pose() -> Array:
	# [center, lean, dive, glance] — the lean is honest; the shimmer
	# wobble added by the caller is what hides it early on.
	var base := Vector2(640, 354)
	var bounce := absf(sin(time_alive * 4.2)) * 6.0
	if phase == PH_AIM:
		return [base + Vector2(float(keeper_side) * 24.0, -bounce),
			float(keeper_side), 0.0, float(keeper_side)]
	if phase == PH_FLIGHT or phase == PH_RESULT:
		var t := clampf(ball_t, 0.0, 1.0)
		var e := 1.0 - pow(1.0 - t, 2.0)
		if keeper_side == 0:
			return [base, 0.0, e * 0.4, signf(shot_pos.x - 640.0)]
		var dive_c := Vector2(640.0 + float(keeper_side) * 148.0,
			332.0 if keeper_row == 0 else 374.0)
		return [base.lerp(dive_c, e), float(keeper_side) * e, e,
			float(keeper_side)]
	return [base, 0.0, 0.0, 0.0]

func _draw_ball(c: Control, p: Vector2, r: float) -> void:
	c.draw_circle(p + Vector2(0, r * 0.72), r * 0.95, Color(0, 0, 0, 0.25))
	c.draw_circle(p, r, Color(0.98, 0.97, 0.94))
	c.draw_arc(p, r, 0, TAU, 32, Color(0.40, 0.36, 0.30), 2.5, true)
	var spin := time_alive * 1.1 + ball_t * 12.0
	c.draw_circle(p, r * 0.33, accent2())
	for i in 5:
		var a := spin + i * TAU / 5.0
		c.draw_circle(p + Vector2(cos(a), sin(a)) * r * 0.78, r * 0.19,
			Color(0.16, 0.30, 0.38))
	c.draw_circle(p + Vector2(-r * 0.36, -r * 0.42), r * 0.22,
		Color(1, 1, 1, 0.9))

func draw_game(c: Control) -> void:
	var w := W()
	var h := H()
	var g := _goal()
	var amp := _amp()
	# --- sky, sun, dunes
	c.draw_rect(Rect2(0, 96, w, 240), Color(0.45, 0.76, 0.92))
	c.draw_rect(Rect2(0, 240, w, 140), Color(0.78, 0.86, 0.90))
	c.draw_circle(Vector2(640, 132), 58, Color(1.0, 0.90, 0.55, 0.45))
	c.draw_circle(Vector2(640, 132), 40, Color(1.0, 0.88, 0.48))
	var dune := PackedVector2Array()
	for i in 33:
		var x := float(i) / 32.0 * w
		dune.append(Vector2(x, 356.0 + sin(x * 0.006 + 1.2) * 34.0
			+ sin(x * 0.017) * 10.0))
	dune.append(Vector2(w, 470))
	dune.append(Vector2(0, 470))
	c.draw_polygon(dune, PackedColorArray([Color(0.93, 0.74, 0.46)]))
	# --- sand pitch
	c.draw_rect(Rect2(0, 450, w, h - 450), Color(0.90, 0.70, 0.42))
	for i in 8:
		c.draw_rect(Rect2(i * w / 8.0, 450, w / 8.0, h - 450),
			Color(0.92, 0.72, 0.45) if i % 2 == 0 else Color(0.88, 0.68, 0.40))
	c.draw_polygon(PackedVector2Array([Vector2(250, 478), Vector2(1030, 478),
		Vector2(1160, 720), Vector2(120, 720)]),
		PackedColorArray([Color(0.94, 0.76, 0.48)]))
	var chalk := Color(1, 1, 1, 0.85)
	c.draw_line(Vector2(250, 478), Vector2(1030, 478), chalk, 5.0, true)
	c.draw_line(Vector2(250, 478), Vector2(120, 720), chalk, 5.0, true)
	c.draw_line(Vector2(1030, 478), Vector2(1160, 720), chalk, 5.0, true)
	c.draw_arc(_spot() + Vector2(0, 22), 112, PI * 0.08, PI * 0.92, 36, chalk, 5.0, true)
	c.draw_circle(_spot() + Vector2(0, 26), 7, chalk)
	# oasis pools in the bottom corners
	for side in 2:
		var pc := Vector2(118 if side == 0 else w - 118, 664)
		var pool := PackedVector2Array()
		for i in 28:
			var a := TAU * float(i) / 28.0
			pool.append(pc + Vector2(cos(a) * 104.0, sin(a) * 34.0))
		c.draw_polygon(pool, PackedColorArray([Color(0.10, 0.68, 0.72)]))
		var pool2 := PackedVector2Array()
		for i in 28:
			var a2 := TAU * float(i) / 28.0
			pool2.append(pc + Vector2(cos(a2) * 78.0, sin(a2) * 23.0 - 3.0))
		c.draw_polygon(pool2, PackedColorArray([Color(0.25, 0.82, 0.85)]))
		for i in 4:
			var sx := pc.x - 54.0 + float(i) * 36.0 \
				+ sin(time_alive * 2.4 + float(i) * 1.7 + side * 3.0) * 7.0
			c.draw_line(Vector2(sx - 11, pc.y - 6 + (i % 2) * 14),
				Vector2(sx + 11, pc.y - 6 + (i % 2) * 14),
				Color(1, 1, 1, 0.75), 3.5, true)
		for i in 5:
			var gx := pc.x - 88.0 + float(i) * 44.0
			c.draw_line(Vector2(gx, pc.y - 26), Vector2(gx - 7, pc.y - 52),
				Color(0.20, 0.58, 0.34), 5.0, true)
			c.draw_line(Vector2(gx, pc.y - 26), Vector2(gx + 7, pc.y - 56),
				Color(0.25, 0.66, 0.38), 5.0, true)
	# palms framing the scene (panels draw over their crowns)
	_draw_palm(c, Vector2(96, 612), 1.05, 1.0)
	_draw_palm(c, Vector2(w - 96, 612), 1.05, -1.0)
	# --- crowd under awnings, bouncing harder as patience thins
	var impatience := clampf(1.0 - crowd_left / maxf(crowd_total, 0.01), 0.0, 1.0)
	for side in 2:
		var ax := 24.0 if side == 0 else w - 324.0
		for i in 6:
			var stripe: Color = accent() if i % 2 == 0 else Color(0.97, 0.94, 0.86)
			c.draw_polygon(PackedVector2Array([
				Vector2(ax + i * 50.0, 330), Vector2(ax + (i + 1) * 50.0, 330),
				Vector2(ax + (i + 1) * 50.0 + 12.0, 362),
				Vector2(ax + i * 50.0 + 12.0, 362)]),
				PackedColorArray([stripe]))
	for fan in crowd:
		var bounce := absf(sin(time_alive * (4.0 + impatience * 5.0)
			+ float(fan["ph"]))) * (4.0 + impatience * 8.0)
		var kp := Vector2(float(fan["x"]), float(fan["y"]) - bounce)
		rrect(c, Rect2(kp + Vector2(-16, -4), Vector2(32, 40)), 11, fan["c"])
		c.draw_circle(kp + Vector2(0, -20), 15, fan["s"])
		c.draw_arc(kp + Vector2(0, -24), 15, PI, TAU, 14, fan["c"], 8.0, true)
		c.draw_line(kp + Vector2(-14, 4), kp + Vector2(-27, -20), fan["s"], 9.0, true)
		c.draw_line(kp + Vector2(14, 4), kp + Vector2(27, -20), fan["s"], 9.0, true)
	# --- the goal, bent by the shimmer
	if amp > 14.0 and phase == PH_AIM:
		var ghost := Rect2(g.position + Vector2(_wob(300.0) * 1.7, 7.0), g.size)
		rrect(c, ghost, 6, Color(0, 0, 0, 0), Color(1, 1, 1, 0.20), 5)
	c.draw_rect(g, Color(0.08, 0.24, 0.30, 0.78))
	if phase == PH_AIM:
		var zw := g.size.x / 3.0
		var zh := g.size.y / 2.0
		for row_i in 2:
			for col_i in 3:
				var gold := col_i != 1
				c.draw_rect(Rect2(g.position + Vector2(col_i * zw, row_i * zh),
					Vector2(zw, zh)),
					Color(Color(1.0, 0.82, 0.35) if gold else accent(),
						0.13 if gold else 0.10))
	for i in range(0, 13):
		var x := g.position.x + i * g.size.x / 12.0
		var pts := PackedVector2Array()
		for k in 13:
			var y := g.position.y + float(k) / 12.0 * g.size.y
			pts.append(Vector2(x + _wob(y), y))
		c.draw_polyline(pts, Color(1, 1, 1, 0.30), 2.0, true)
	for i in range(0, 7):
		var y := g.position.y + i * g.size.y / 6.0
		var pts2 := PackedVector2Array()
		for k in 25:
			var x2 := g.position.x + float(k) / 24.0 * g.size.x
			pts2.append(Vector2(x2, y + sin(time_alive * 9.0 + x2 * 0.03)
				* amp * 0.10))
		c.draw_polyline(pts2, Color(1, 1, 1, 0.26), 2.0, true)
	# keeper, his whole body swimming in the wobble
	var pose := _keeper_pose()
	var kcenter: Vector2 = pose[0]
	kcenter.x += _wob(kcenter.y)
	_draw_keeper(c, kcenter, float(pose[1]), float(pose[2]), float(pose[3]))
	# wavy white frame over the net
	var frame_col := Color(0.98, 0.98, 0.99)
	for px in [g.position.x, g.position.x + g.size.x]:
		var post := PackedVector2Array()
		for k in 13:
			var y := g.position.y - 4.0 + float(k) / 12.0 * (g.size.y + 12.0)
			post.append(Vector2(px + _wob(y), y))
		c.draw_polyline(post, frame_col, 13.0, true)
	var bar := PackedVector2Array()
	for k in 25:
		var x3 := g.position.x - 8.0 + float(k) / 24.0 * (g.size.x + 16.0)
		bar.append(Vector2(x3, g.position.y
			+ sin(time_alive * 9.0 + x3 * 0.03) * amp * 0.10))
	c.draw_polyline(bar, frame_col, 13.0, true)
	# rising heat waves over the sand in front of the goal
	if amp > 6.0:
		for i in 9:
			var hx := 400.0 + float(i) * 60.0
			var wave := PackedVector2Array()
			for k in 9:
				var t := float(k) / 8.0
				wave.append(Vector2(hx + sin(time_alive * 6.0 + t * 7.0
					+ float(i) * 1.3) * amp * 0.22, 486.0 - t * 120.0))
			c.draw_polyline(wave, Color(1, 1, 1, clampf(amp / 160.0, 0.0, 0.34)), 4.0, true)
	# --- sign plate
	rrect(c, Rect2(470, 102, 340, 42), 18, Color(0, 0, 0, 0.55))
	dtext(c, "OASIS CUP", Vector2(640, 123), 30, Color(1.0, 0.88, 0.50))
	# --- shimmer panel (left)
	var lp := Rect2(24, 116, 300, 158)
	rrect(c, lp, 18, Color(0, 0, 0, 0.55))
	dtext(c, "HEAT SHIMMER", Vector2(174, 142), 26, Color(1.0, 0.88, 0.50))
	var sbar := Rect2(48, 162, 252, 26)
	rrect(c, sbar, 13, Color(1, 1, 1, 0.22))
	var sfrac := clampf((amp - 3.0) / 54.0, 0.0, 1.0)
	var scol := Color(1.0, 0.48, 0.38) if amp > 30.0 else \
		(Color(1.0, 0.80, 0.30) if amp > 12.0 else Color(0.35, 0.95, 0.55))
	if sfrac > 0.02:
		rrect(c, Rect2(sbar.position, Vector2(sbar.size.x * sfrac, 26)), 13, scol)
	var status := "WILD — view distorted" if amp > 30.0 else \
		("SETTLING..." if amp > 12.0 else "CLEAR — strike now!")
	dtext(c, status, Vector2(174, 214), 25, scol)
	dtext(c, "Keeper lean: %s" % ("readable" if amp <= 16.0 else "hidden"),
		Vector2(174, 248), 25, Color.WHITE, false)
	# --- crowd timer panel (right)
	var rp := Rect2(956, 116, 300, 158)
	rrect(c, rp, 18, Color(0, 0, 0, 0.55))
	dtext(c, "CROWD TIMER", Vector2(1106, 142), 26, Color(1.0, 0.88, 0.50))
	var cbar := Rect2(980, 162, 252, 26)
	rrect(c, cbar, 13, Color(1, 1, 1, 0.22))
	var cfrac := clampf(crowd_left / maxf(crowd_total, 0.01), 0.0, 1.0)
	var ccol := Color(0.35, 0.95, 0.55) if crowd_left > 3.0 else \
		Color(1.0, 0.48, 0.38)
	if crowd_left <= 2.5 and phase == PH_AIM:
		ccol = ccol.lightened(0.25 + 0.25 * sin(time_alive * 10.0))
	if cfrac > 0.02:
		rrect(c, Rect2(cbar.position, Vector2(cbar.size.x * cfrac, 26)), 13, ccol)
	dtext(c, "%.1fs — bonus +%d" % [maxf(crowd_left, 0.0),
		mini(48, int(maxf(crowd_left, 0.0)) * 6)], Vector2(1106, 214), 26, ccol)
	dtext(c, "Goals %d of %d needed" % [goals, target_goals],
		Vector2(1106, 248), 25, Color.WHITE, false)
	# kick pips under the panels
	for i in kicks_total:
		var p := Vector2(84.0 + float(i) * 40.0, 300)
		var done := i + 1 < kick_no or phase == PH_DONE
		var cur := i + 1 == kick_no and phase != PH_DONE
		c.draw_circle(p, 14, accent2() if cur else
			(Color(1, 1, 1, 0.75) if done else Color(1, 1, 1, 0.28)))
		dtext(c, str(i + 1), p, 22, Color(0.10, 0.20, 0.24))
	# --- aim reticle: ghost centre swims, ring = true scatter
	if phase == PH_AIM and aiming:
		for k in range(1, 13):
			var t := float(k) / 15.0
			c.draw_circle(_spot().lerp(aim_pos, t), 6.5 - t * 2.5,
				Color(Color(1.0, 0.85, 0.40), 0.9 - t * 0.4))
		var ghost_c := aim_pos + Vector2(
			sin(time_alive * 13.0) * amp * 0.45,
			cos(time_alive * 11.0) * amp * 0.28)
		c.draw_arc(ghost_c, 18.0 + amp, 0, TAU, 40, Color(scol, 0.85), 4.5, true)
		c.draw_arc(aim_pos, 24, 0, TAU, 36, Color.WHITE, 4.0, true)
		c.draw_circle(aim_pos, 6, Color.WHITE)
	# ball
	var br := 29.0
	if phase == PH_FLIGHT:
		br = lerpf(29.0, 17.0, clampf(ball_t, 0.0, 1.0))
	elif phase == PH_RESULT:
		br = 17.0
	_draw_ball(c, ball_pos if phase != PH_AIM else _spot(), br)
	if phase == PH_AIM and not aiming:
		c.draw_arc(_spot(), 45.0 + sin(time_alive * 5.0) * 4.0, 0, TAU, 40,
			Color(Color(1.0, 0.85, 0.40), 0.85), 4.0, true)
	# --- result / message banner below the goal
	if phase == PH_RESULT and result_text != "":
		rrect(c, Rect2(415, 468, 450, 72), 24, Color(0, 0, 0, 0.52))
		dtext(c, result_text, Vector2(640, 504), 52,
			Color(0.45, 1.0, 0.62) if outcome == 1 else Color(1.0, 0.85, 0.40))
	elif msg_t > 0.0 and msg != "":
		rrect(c, Rect2(390, 474, 500, 52), 24, Color(0, 0, 0, 0.55))
		dtext(c, msg, Vector2(640, 500), 27, Color(1.0, 0.88, 0.50))

func draw_menu_art(c: Control) -> void:
	# centre-relative only; never resets the canvas transform.
	var center := Vector2(W() * 0.5, H() * 0.36 + sin(time_alive * 2.2) * 6.0)
	c.draw_circle(center, 126, Color(accent(), 0.18))
	c.draw_arc(center, 126, 0, TAU, 48, Color(1, 1, 1, 0.4), 3.0, true)
	c.draw_circle(center + Vector2(118, -104), 30, Color(1.0, 0.88, 0.48))
	c.draw_circle(center + Vector2(118, -104), 44, Color(1.0, 0.90, 0.55, 0.35))
	# dune + oasis pool
	var dune := PackedVector2Array()
	for i in 17:
		var x := -190.0 + float(i) / 16.0 * 380.0
		dune.append(center + Vector2(x, 92.0 + sin(x * 0.02) * 14.0))
	dune.append(center + Vector2(190, 150))
	dune.append(center + Vector2(-190, 150))
	c.draw_polygon(dune, PackedColorArray([Color(0.93, 0.74, 0.46)]))
	var pool := PackedVector2Array()
	for i in 28:
		var a := TAU * float(i) / 28.0
		pool.append(center + Vector2(-108.0 + cos(a) * 76.0, 124.0 + sin(a) * 22.0))
	c.draw_polygon(pool, PackedColorArray([Color(0.14, 0.74, 0.78)]))
	_draw_palm(c, center + Vector2(-158, 118), 0.72, 1.0)
	_draw_palm(c, center + Vector2(162, 118), 0.72, -1.0)
	# mini goal with a heat-wavy frame, keeper leaning, ball in corner
	var g := Rect2(center + Vector2(-104, -78), Vector2(208, 132))
	c.draw_rect(g, Color(0.08, 0.24, 0.30, 0.82))
	for i in range(1, 6):
		var x := g.position.x + i * g.size.x / 6.0
		var pts := PackedVector2Array()
		for k in 9:
			var y := g.position.y + float(k) / 8.0 * g.size.y
			pts.append(Vector2(x + sin(time_alive * 9.0 + y * 0.06) * 5.0, y))
		c.draw_polyline(pts, Color(1, 1, 1, 0.35), 2.0, true)
	for i in range(1, 4):
		var y := g.position.y + i * g.size.y / 4.0
		c.draw_line(Vector2(g.position.x, y), Vector2(g.position.x + g.size.x, y),
			Color(1, 1, 1, 0.30), 2.0, true)
	_draw_keeper(c, center + Vector2(-34, 16), -1.0, 0.25, -1.0)
	c.draw_line(g.position + Vector2(0, g.size.y), g.position + Vector2(0, -4),
		Color.WHITE, 11.0, true)
	c.draw_line(g.position + Vector2(g.size.x, g.size.y),
		g.position + Vector2(g.size.x, -4), Color.WHITE, 11.0, true)
	c.draw_line(g.position + Vector2(-8, 0), g.position + Vector2(g.size.x + 8, 0),
		Color.WHITE, 11.0, true)
	_draw_ball(c, center + Vector2(76, 30), 19)
	# heat waves rising off the sand
	for i in 5:
		var hx := center.x - 70.0 + float(i) * 36.0
		var wave := PackedVector2Array()
		for k in 7:
			var t := float(k) / 6.0
			wave.append(Vector2(hx + sin(time_alive * 6.0 + t * 7.0
				+ float(i) * 1.4) * 7.0, center.y + 96.0 - t * 56.0))
		c.draw_polyline(wave, Color(1, 1, 1, 0.45), 3.5, true)

func selftest_step(_i: int) -> void:
	if phase != PH_AIM:
		return
	bot_wait += 1
	# play the twist: wait for the shimmer to settle until the lean
	# is readable and scatter is small, then take the far corner
	# away from the keeper's dive (low if he dives high, and back).
	if bot_stage == 0 and _amp() <= 11.0 and crowd_left > 2.0:
		var side := -keeper_side if keeper_side != 0 else -1
		var tx := 640.0 + float(side) * 195.0
		var ty := 405.0 if keeper_row == 0 else 205.0
		press(Vector2(tx, ty))
		bot_stage = 1
		bot_wait = 0
	elif bot_stage == 1 and bot_wait >= 3:
		release(aim_pos)
