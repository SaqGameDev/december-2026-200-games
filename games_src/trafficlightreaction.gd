# Traffic Light Reaction — tap ONLY on bright green, as fast as you can.
# Twist: the light lies. Amber fakes flash without turning green, a dull
# teal lookalike mimics green, and fake 3-2-1 countdowns stall on red —
# anticipating any of them is a foul. Reaction time is measured fairly
# from the actual green onset.
extends "res://scripts/core.gd"

const PH_RED := 0        # waiting (may include countdown numbers)
const PH_FAKE := 1       # amber fake or teal lookalike flash
const PH_GREEN := 2      # true green: tap now
const PH_RESULT := 3     # showing hit / foul / missed

var phase: int = PH_RED
var phase_t: float = 0.0         # time left in phase (green: time since onset)
var green_t: float = 0.0         # seconds since true green onset
var green_window: float = 1.35
var fake_kind: int = 0           # 0 amber, 1 teal lookalike
var countdown: int = 0           # 3/2/1 shown during fake countdown, 0 = none
var plan: Array = []             # queued phase dicts for this round
var rounds_total: int = 8
var round_no: int = 0
var hits: int = 0
var fouls: int = 0
var lives: int = 3
var streak: int = 0
var best_streak: int = 0
var reaction_sum_ms: int = 0
var last_ms: int = -1
var best_ms: int = -1
var result_text: String = ""
var result_col: Color = Color.WHITE
var flash_t: float = 0.0
var flash_col: Color = Color(1, 1, 1, 0)
var car_x: Array = []            # zooming cars {x, lane, col, speed}
var wait_cars: Array = []        # cars queued at the stop line {lane, col, off}
var bot_delay: float = 0.20

var car_cols: Array[Color] = [Color(0.92, 0.34, 0.32), Color(0.30, 0.58, 0.95),
	Color(1.0, 0.72, 0.26), Color(0.42, 0.85, 0.52), Color(0.78, 0.52, 0.95),
	Color(0.95, 0.60, 0.78)]

func game_config() -> Dictionary:
	return {
		"title": "Traffic Light Reaction",
		"subtitle": "Green means GO. The light will try to trick you.",
		"howto": "Tap anywhere the instant the light turns BRIGHT GREEN — the faster you react, the more you score.\n\nBut this light lies: amber fakes flash and stay red, a dull teal lamp pretends to be green, and fake 3-2-1 countdowns stall before GO. Tapping on red, amber or teal is a FOUL and costs a heart.\n\nWait too long on green and the moment passes. Build streaks for bonus points and keep your average reaction time low.\n\nLater levels add more fakes and a shorter green window.",
		"hint": "Tap ONLY on bright green — beware fakes!",
		"motif": "traffic",
		"has_levels": true,
		"bg_top": Color(0.10, 0.14, 0.20), "bg_bot": Color(0.18, 0.24, 0.32),
		"accent": Color(0.18, 0.90, 0.42), "accent2": Color(1.0, 0.82, 0.25),
		"panel": Color(0.08, 0.11, 0.17, 0.94),
	}

func reset_game() -> void:
	rounds_total = mini(7 + level, 12)
	green_window = maxf(0.95, 1.45 - float(level) * 0.06)
	round_no = 0
	hits = 0
	fouls = 0
	lives = 3
	streak = 0
	best_streak = 0
	reaction_sum_ms = 0
	last_ms = -1
	best_ms = -1
	result_text = ""
	flash_t = 0.0
	car_x.clear()
	_next_round()

func _fake_chance() -> float:
	return minf(0.78, 0.34 + float(level) * 0.06)

# Build one round's phase plan: red wait, maybe fakes / fake countdown,
# then true green. Kept brisk so rounds flow.
func _next_round() -> void:
	round_no += 1
	plan.clear()
	countdown = 0
	wait_cars.clear()
	for lane in 3:
		wait_cars.append({"lane": lane, "col": car_cols[rng.randi() % car_cols.size()],
			"off": rng.randf_range(0.0, 60.0)})
	var roll: float = rng.randf()
	if roll < minf(0.26 + float(level) * 0.02, 0.76):  # cap fake-countdown rate at its L25 value; levels run past 25 (Pass 10)
		# fake countdown 3-2-1 that stalls on red, then (maybe a fake) green
		for n in [3, 2, 1]:
			plan.append({"ph": PH_RED, "dur": 0.34, "count": n})
		plan.append({"ph": PH_RED, "dur": rng.randf_range(0.35, 0.75), "count": 0})
		if rng.randf() < _fake_chance() * 0.7:
			plan.append({"ph": PH_FAKE, "dur": 0.30, "kind": rng.randi() % 2})
			plan.append({"ph": PH_RED, "dur": rng.randf_range(0.30, 0.55), "count": 0})
	else:
		plan.append({"ph": PH_RED, "dur": rng.randf_range(0.45, 0.95), "count": 0})
		var fakes: int = 0
		while rng.randf() < _fake_chance() and fakes < 2:
			plan.append({"ph": PH_FAKE, "dur": rng.randf_range(0.26, 0.36), "kind": rng.randi() % 2})
			plan.append({"ph": PH_RED, "dur": rng.randf_range(0.30, 0.60), "count": 0})
			fakes += 1
	plan.append({"ph": PH_GREEN, "dur": green_window})
	_start_next_phase()

func _start_next_phase() -> void:
	if plan.is_empty():
		return
	var step: Dictionary = plan.pop_front()
	phase = int(step["ph"])
	phase_t = float(step["dur"])
	countdown = int(step.get("count", 0))
	if phase == PH_FAKE:
		fake_kind = int(step.get("kind", 0))
		sfx("pop", 0.75)
	elif phase == PH_GREEN:
		green_t = 0.0
		sfx("select", 1.35)
		buzz(18)
		# queued cars launch
		for wc in wait_cars:
			car_x.append({"x": 120.0 + float(wc["off"]), "lane": int(wc["lane"]),
				"col": wc["col"], "speed": rng.randf_range(620.0, 860.0)})
		wait_cars.clear()
	elif countdown > 0:
		sfx("tap", 0.9 + float(3 - countdown) * 0.12)

func _avg_ms() -> int:
	if hits <= 0:
		return -1
	return reaction_sum_ms / hits

func _finish_round() -> void:
	if lives <= 0:
		game_over(false, "Three fouls — licence revoked! Average reaction: %s." % _avg_text())
		return
	if round_no >= rounds_total:
		var need: int = rounds_total - 2
		if hits >= need:
			add_score(250 + lives * 60, Vector2(W() / 2.0, 300.0), accent())
			game_over(true, "%d/%d greens hit. Average %s, best %d ms, top streak x%d." % [
				hits, rounds_total, _avg_text(), best_ms, best_streak])
		else:
			game_over(false, "Hit %d of %d greens — you needed %d. Average %s." % [
				hits, rounds_total, need, _avg_text()])
		return
	_next_round()

func _avg_text() -> String:
	var a: int = _avg_ms()
	return "%d ms" % a if a >= 0 else "—"

func _show_result(text: String, col: Color, dur: float = 0.62) -> void:
	phase = PH_RESULT
	phase_t = dur
	countdown = 0
	result_text = text
	result_col = col
	plan.clear()

func press(_pos: Vector2) -> void:
	if phase == PH_GREEN:
		var ms: int = int(round(green_t * 1000.0))
		last_ms = ms
		hits += 1
		streak += 1
		best_streak = maxi(best_streak, streak)
		reaction_sum_ms += ms
		if best_ms < 0 or ms < best_ms:
			best_ms = ms
		var pts: int = clampi(430 - ms, 60, 380)
		var label: String = "GO!"
		if ms < 200:
			label = "★ LIGHTNING!"
		elif ms < 280:
			label = "Sharp!"
		elif ms < 400:
			label = "Good"
		else:
			label = "Slow off the line"
		var streak_bonus: int = mini(streak - 1, 5) * 25
		add_score(pts + streak_bonus, Vector2(W() / 2.0, 470.0), accent())
		_show_result("%s  %d ms%s" % [label, ms, "  streak x%d" % streak if streak >= 2 else ""],
			accent(), 0.50)
		burst(Vector2(W() / 2.0, 560.0), accent(), 26, 340.0)
		sfx("success", 1.05 + clampf(300.0 - float(ms), 0.0, 200.0) / 500.0)
		buzz(28)
		flash_t = 0.22
		flash_col = Color(0.18, 0.90, 0.42, 0.30)
	elif phase == PH_RED or phase == PH_FAKE:
		fouls += 1
		lives -= 1
		streak = 0
		var why: String = "FOUL! That was red."
		if phase == PH_FAKE and fake_kind == 0:
			why = "FOUL! Amber fake!"
		elif phase == PH_FAKE:
			why = "FOUL! Teal lookalike!"
		elif countdown > 0:
			why = "FOUL! Countdown trick!"
		_show_result(why, Color(1.0, 0.42, 0.40), 0.78)
		do_shake(9.0)
		sfx("fail", 0.85)
		buzz(80)
		flash_t = 0.30
		flash_col = Color(0.95, 0.25, 0.22, 0.34)
	# taps during RESULT are ignored

func tick_game(delta: float) -> void:
	flash_t = maxf(0.0, flash_t - delta)
	# zooming cars
	var i: int = car_x.size() - 1
	while i >= 0:
		car_x[i]["x"] = float(car_x[i]["x"]) + float(car_x[i]["speed"]) * delta
		if float(car_x[i]["x"]) > W() + 180.0:
			car_x.remove_at(i)
		i -= 1
	match phase:
		PH_GREEN:
			green_t += delta
			phase_t -= delta
			if phase_t <= 0.0:
				streak = 0
				_show_result("Too slow — green's gone!", Color(1.0, 0.72, 0.40), 0.55)
				sfx("fail", 1.1)
		PH_RESULT:
			phase_t -= delta
			if phase_t <= 0.0:
				_finish_round()
		_:
			phase_t -= delta
			if phase_t <= 0.0:
				_start_next_phase()

func hud_text() -> String:
	return "Lv %d  Round %d/%d" % [level, mini(round_no, rounds_total), rounds_total]

# ---------------------------------------------------------------- drawing
func _lamp(c: Control, center: Vector2, r: float, col: Color, lit: bool) -> void:
	c.draw_circle(center, r + 9.0, Color(0.05, 0.06, 0.09))
	if lit:
		c.draw_circle(center, r + 26.0, Color(col, 0.30))
		c.draw_circle(center, r + 13.0, Color(col, 0.38))
		c.draw_circle(center, r, col.lightened(0.18))
		c.draw_circle(center + Vector2(-r * 0.34, -r * 0.38), r * 0.30, Color(1, 1, 1, 0.75))
	else:
		c.draw_circle(center, r, col.darkened(0.72))
		c.draw_circle(center + Vector2(-r * 0.34, -r * 0.38), r * 0.22, Color(1, 1, 1, 0.14))

func _draw_light(c: Control, center: Vector2, scale_s: float) -> void:
	# pole + housing
	c.draw_line(center + Vector2(0, 240.0 * scale_s), center + Vector2(0, 430.0 * scale_s),
		Color(0.16, 0.18, 0.24), 20.0 * scale_s, true)
	rrect(c, Rect2(center + Vector2(-86, -252) * scale_s, Vector2(172, 504) * scale_s), int(42.0 * scale_s),
		Color(0.10, 0.11, 0.16), Color(1, 1, 1, 0.35), 3)
	# visors
	for k in 3:
		var ly: float = center.y + (-168.0 + float(k) * 168.0) * scale_s
		c.draw_arc(Vector2(center.x, ly), 66.0 * scale_s, PI * 1.02, PI * 1.98, 20,
			Color(0.05, 0.06, 0.09), 13.0 * scale_s, true)
	var red_lit: bool = phase == PH_RED or (phase == PH_RESULT and result_col.r > 0.9 and result_col.g < 0.6)
	var amber_lit: bool = phase == PH_FAKE and fake_kind == 0
	var green_lit: bool = phase == PH_GREEN or (phase == PH_RESULT and last_ms >= 0 and result_col == accent())
	var teal_lit: bool = phase == PH_FAKE and fake_kind == 1
	_lamp(c, center + Vector2(0, -168.0 * scale_s), 58.0 * scale_s, Color(0.96, 0.24, 0.22), red_lit)
	_lamp(c, center, 58.0 * scale_s, Color(1.0, 0.72, 0.16), amber_lit)
	if teal_lit:
		# dull teal lookalike in the green slot — clearly not bright green
		_lamp(c, center + Vector2(0, 168.0 * scale_s), 58.0 * scale_s, Color(0.16, 0.62, 0.66), true)
	else:
		_lamp(c, center + Vector2(0, 168.0 * scale_s), 58.0 * scale_s, accent(), green_lit)

func _draw_car(c: Control, pos: Vector2, col: Color, s: float = 1.0) -> void:
	# side-view car facing right
	var wob: float = sin(time_alive * 18.0 + pos.x * 0.05) * 1.4
	var p: Vector2 = pos + Vector2(0, wob)
	rrect(c, Rect2(p + Vector2(-62, -26) * s, Vector2(124, 34) * s), int(14.0 * s), col, Color(0, 0, 0, 0.25), 2)
	c.draw_polygon(PackedVector2Array([p + Vector2(-38, -26) * s, p + Vector2(-18, -52) * s,
		p + Vector2(24, -52) * s, p + Vector2(44, -26) * s]), PackedColorArray([col.darkened(0.10)]))
	rrect(c, Rect2(p + Vector2(-16, -48) * s, Vector2(34, 20) * s), 6, Color(0.72, 0.88, 0.98))
	c.draw_circle(p + Vector2(56, -16) * s, 7.0 * s, Color(1.0, 0.92, 0.55))  # headlight
	for wx in [-38.0, 38.0]:
		c.draw_circle(p + Vector2(wx, 8) * s, 15.0 * s, Color(0.10, 0.10, 0.13))
		c.draw_circle(p + Vector2(wx, 8) * s, 6.5 * s, Color(0.78, 0.80, 0.86))

func draw_game(c: Control) -> void:
	var w: float = W()
	var h: float = H()
	# city skyline (deterministic)
	for i in 9:
		var bw: float = 74.0 + float((i * 37) % 40)
		var bh: float = 190.0 + float((i * 83) % 190)
		var bx: float = float(i) * (w / 8.2) - 26.0
		rrect(c, Rect2(bx, 880.0 - bh, bw, bh), 6, Color(0.13, 0.17, 0.26, 0.92))
		for wy in range(0, int(bh) - 30, 34):
			for wx in range(10, int(bw) - 14, 26):
				if (i * 7 + wy + wx) % 3 != 0:
					c.draw_rect(Rect2(bx + float(wx), 880.0 - bh + 16.0 + float(wy), 13, 17),
						Color(1.0, 0.85, 0.45, 0.75))
	# streetlamp glows
	for lx in [70.0, w - 70.0]:
		c.draw_circle(Vector2(lx, 392.0), 46.0, Color(1.0, 0.88, 0.55, 0.16))
		c.draw_line(Vector2(lx, 392.0), Vector2(lx, 880.0), Color(0.14, 0.16, 0.22), 8.0, true)
		c.draw_circle(Vector2(lx, 384.0), 13.0, Color(1.0, 0.90, 0.60))
	# road
	c.draw_rect(Rect2(0, 880, w, h - 880), Color(0.16, 0.17, 0.22))
	c.draw_rect(Rect2(0, 880, w, 14), Color(0.42, 0.45, 0.52))
	for lane in 3:
		var ly: float = 952.0 + float(lane) * 104.0
		for dx in range(10, int(w), 92):
			c.draw_rect(Rect2(float(dx), ly, 52, 9), Color(1, 1, 1, 0.55))
	# stop line + crossing
	c.draw_rect(Rect2(196, 900, 16, h - 920), Color(1, 1, 1, 0.85))
	for i in 6:
		c.draw_rect(Rect2(226, 906 + i * 62, 74, 34), Color(1, 1, 1, 0.30))
	# queued cars wait at the line; launched cars zoom
	for wc in wait_cars:
		var lane_y: float = 930.0 + float(int(wc["lane"])) * 104.0
		_draw_car(c, Vector2(112.0 - float(wc["off"]) * 0.4, lane_y), wc["col"], 0.92)
	for car in car_x:
		var lane_y2: float = 930.0 + float(int(car["lane"])) * 104.0
		# speed streaks
		for k in 3:
			var sy: float = lane_y2 - 34.0 + float(k) * 26.0
			c.draw_line(Vector2(float(car["x"]) - 150.0, sy), Vector2(float(car["x"]) - 74.0, sy),
				Color(1, 1, 1, 0.35), 5.0, true)
		_draw_car(c, Vector2(float(car["x"]), lane_y2), car["col"], 0.98)
	# the big light
	var light_center := Vector2(w / 2.0, 452.0)
	_draw_light(c, light_center, 1.0)
	# status banner
	var banner := Rect2(w / 2.0 - 300.0, 118.0, 600, 84)
	var status: String = ""
	var status_col: Color = Color.WHITE
	match phase:
		PH_RED:
			if countdown > 0:
				status = "%d …" % countdown
				status_col = accent2()
			else:
				status = "WAIT FOR GREEN…"
				status_col = Color(1.0, 0.62, 0.58)
		PH_FAKE:
			status = "WAIT FOR GREEN…"
			status_col = Color(1.0, 0.80, 0.45)
		PH_GREEN:
			status = "GO! TAP!"
			status_col = accent()
		PH_RESULT:
			status = result_text
			status_col = result_col
	rrect(c, banner, 26, Color(0.05, 0.07, 0.11, 0.88), Color(status_col, 0.75), 3)
	dtext(c, status, banner.get_center(), 40 if status.length() <= 18 else 33, status_col)
	# hearts (composure) + streak + average, under HUD
	for i in 3:
		var hp := Vector2(52.0 + float(i) * 52.0, 238.0)
		var col: Color = Color(0.96, 0.36, 0.44) if i < lives else Color(0.40, 0.42, 0.50, 0.55)
		c.draw_polygon(heart_points(hp, 21.0), PackedColorArray([col]))
	if streak >= 2:
		dtext(c, "♨ x%d" % streak, Vector2(w - 92.0, 238.0), 34, Color(1.0, 0.66, 0.30))
	dtext(c, "Avg %s" % _avg_text(), Vector2(w - 92.0, 284.0), 27, Color(1, 1, 1, 0.85), false)
	if best_ms >= 0:
		dtext(c, "Best %d ms" % best_ms, Vector2(96.0, 284.0), 27, Color(1, 1, 1, 0.85), false)
	# round pips
	var pip_y: float = 742.0
	var total_w: float = float(rounds_total) * 34.0
	for i in rounds_total:
		var px: float = w / 2.0 - total_w / 2.0 + float(i) * 34.0 + 17.0
		var col2: Color = Color(1, 1, 1, 0.28)
		if i < round_no - 1 or (phase == PH_RESULT and i == round_no - 1):
			col2 = accent2()
		elif i == round_no - 1:
			col2 = Color(1, 1, 1, 0.9)
		c.draw_circle(Vector2(px, pip_y), 10.0, col2)
	# big tap pad hint at bottom of the road
	var pad := Rect2(w / 2.0 - 250.0, h - 104.0, 500, 78)
	var pad_col: Color = accent() if phase == PH_GREEN else Color(0.20, 0.26, 0.38, 0.92)
	rrect(c, pad, 26, pad_col, Color(1, 1, 1, 0.55), 2)
	dtext(c, "☝ TAP ON GREEN" if phase != PH_GREEN else "☝ TAP NOW!", pad.get_center(), 34,
		Color(0.06, 0.20, 0.10) if phase == PH_GREEN else Color(1, 1, 1, 0.92))
	# foul / go flash overlay
	if flash_t > 0.0:
		var fc: Color = flash_col
		fc.a = flash_col.a * clampf(flash_t / 0.30, 0.0, 1.0)
		c.draw_rect(Rect2(0, 0, w, h), fc)

func draw_menu_art(c: Control) -> void:
	var center := Vector2(W() * 0.5, H() * 0.365)
	c.draw_circle(center, 118.0, Color(accent(), 0.16))
	c.draw_circle(center, 92.0, Color(accent2(), 0.20))
	c.draw_arc(center, 118.0, 0, TAU, 48, Color(1, 1, 1, 0.35), 3.0, true)
	# mini traffic light, green lit, amber winking as the fake
	var saved_phase: int = phase
	phase = PH_GREEN
	_draw_light(c, center + Vector2(-52, -6), 0.42)
	phase = saved_phase
	_draw_car(c, center + Vector2(58, 66), car_cols[0], 0.85)
	for k in 3:
		var sy: float = center.y + 38.0 + float(k) * 26.0
		c.draw_line(Vector2(center.x - 6.0, sy), Vector2(center.x + 34.0, sy), Color(1, 1, 1, 0.4), 5.0, true)
	dtext(c, "GO!", center + Vector2(66, -58), 40, accent())
	dtext(c, "3…2…?", center + Vector2(70, -108), 28, accent2())

func selftest_step(i: int) -> void:
	# Bot: wait for true green, then tap after a human-like delay
	# (varies per round) so reaction ms and score are realistic.
	if phase == PH_GREEN and green_t >= bot_delay:
		bot_delay = 0.17 + float((i * 7) % 5) * 0.022
		press(Vector2(W() / 2.0, H() / 2.0))
