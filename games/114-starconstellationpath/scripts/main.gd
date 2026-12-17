# Star Constellation Path — a star chart shows a constellation and the
# order to draw it in. Tap (or drag through) the matching stars in the
# night sky, in chart order, to connect the glowing line. Decoy stars
# crowd the sky, and touching a wrong star makes the line fade: the last
# segment unravels and the sky's clarity dims. Complete three
# constellations before dawn, and do not let the clarity run out.
# Constellations are generated with well-separated stars and decoys kept
# clear of every true star, so a chart can always be drawn.
extends "res://scripts/core.gd"

const NAMES := ["The Lantern", "The Kite", "The Heron", "The Anchor",
	"The Fox", "The Crown", "The Sail", "The Owl"]

var stars: Array = []        # true stars in chart order {p, r, phase}
var decoys: Array = []       # decoy stars {p, r, phase}
var progress: int = 0        # stars connected; next chart star = progress
var scored_upto: int = 0     # Patch 11: stars already paid for (clear/unravel cannot re-farm +60)
var clarity: int = 5
var done_count: int = 0
var goal_count: int = 3
var chart_name: String = ""
var time_left: float = 130.0
var time_total: float = 130.0
var transition_t: float = 0.0
var line_fade_t: float = 0.0
var hint_t: float = 0.0
var fade_segs: Array = []    # {a, b, t} unravelled segments fading out
var pressing: bool = false
var drag_pos := Vector2.ZERO
var last_attempt: int = -999  # star code: true idx, or 100+decoy idx
var msg: String = ""
var msg_t: float = 0.0
var bot_t: int = 0

func game_config() -> Dictionary:
	return {
		"title": "Star Constellation\nPath",
		"subtitle": "Draw the constellations before dawn.",
		"howto": "The chart at the top shows a constellation and the order to draw it in, numbered 1, 2, 3 and so on. Tap the matching stars in the night sky in that order — or press and drag through them — to connect the glowing line. The next star glimmers faintly.\n\nDecoy stars crowd the sky. Touch a wrong star and the line fades: your last segment unravels and the sky's clarity dims. Lose all five clarity and the stars vanish; finishing a constellation restores one clarity.\n\nComplete three constellations before dawn. Stuck? The HINT button makes the next star shine, for 30 points.",
		"hint": "Tap stars in chart order",
		"motif": "starpath",
		"has_levels": true,
		"bg_top": Color(0.043, 0.063, 0.180), "bg_bot": Color(0.106, 0.078, 0.271),
		"accent": Color(1.0, 0.812, 0.373), "accent2": Color(0.498, 0.812, 1.0),
		"panel": Color(0.063, 0.086, 0.220, 0.94),
	}

# ---------------------------------------------------------------- layout
func _sky_rect() -> Rect2:
	return Rect2(28, 352, 720.0 - 56, 640)

func _chart_rect() -> Rect2:
	return Rect2(36, 186, 320, 150)

func _info_rect() -> Rect2:
	return Rect2(372, 186, 720.0 - 408, 150)

func _button_rect(i: int) -> Rect2:
	# 0 hint, 1 clear line
	if i == 0:
		return Rect2(36, 1016, 312, 92)
	return Rect2(372, 1016, 720.0 - 408, 92)

func _say(text: String) -> void:
	msg = text
	msg_t = 2.8

# ---------------------------------------------------------------- setup
func reset_game() -> void:
	clarity = 5
	done_count = 0
	goal_count = 3
	transition_t = 0.0
	line_fade_t = 0.0
	hint_t = 0.0
	fade_segs.clear()
	pressing = false
	last_attempt = -999
	msg = ""
	msg_t = 0.0
	bot_t = 0
	time_total = clampf(150.0 - float(level) * 10.0, 92.0, 140.0)
	time_left = time_total
	_generate()

func _generate() -> void:
	# Seeded per level + constellation, so charts are stable; stars are
	# placed with generous separation and decoys kept clear of true stars,
	# which guarantees the chart can always be drawn as shown.
	var r := RandomNumberGenerator.new()
	r.seed = 11400 + level * 131 + done_count * 977
	chart_name = NAMES[(level + done_count * 3) % NAMES.size()]
	var sky := _sky_rect()
	var inner := sky.grow(-58.0)
	var n := mini(5 + level, 8)
	stars.clear()
	var tries := 0
	while stars.size() < n and tries < 3000:
		tries += 1
		var p := Vector2(r.randf_range(inner.position.x, inner.position.x + inner.size.x),
			r.randf_range(inner.position.y, inner.position.y + inner.size.y))
		var ok := true
		for s in stars:
			if p.distance_to(s["p"]) < 108.0:
				ok = false
				break
		if ok and not stars.is_empty():
			# keep each new segment a drawable length, not a sky-crossing leap
			var d := p.distance_to(stars[stars.size() - 1]["p"])
			if d < 120.0 or d > 360.0:
				ok = false
		if ok:
			stars.append({"p": p, "r": r.randf_range(13.0, 18.0),
				"phase": r.randf() * TAU})
	if stars.size() < n:
		# fallback: a fixed well-spread shape, valid by construction
		stars.clear()
		var shape := [Vector2(0.16, 0.78), Vector2(0.34, 0.52), Vector2(0.30, 0.24),
			Vector2(0.55, 0.38), Vector2(0.72, 0.18), Vector2(0.84, 0.46),
			Vector2(0.66, 0.70), Vector2(0.86, 0.84)]
		for k in n:
			var f: Vector2 = shape[k]
			stars.append({"p": inner.position + f * inner.size,
				"r": 15.0, "phase": float(k) * 1.3})
	decoys.clear()
	var decoy_goal := mini(4 + level + done_count, 11)
	tries = 0
	while decoys.size() < decoy_goal and tries < 3000:
		tries += 1
		var p2 := Vector2(r.randf_range(inner.position.x, inner.position.x + inner.size.x),
			r.randf_range(inner.position.y, inner.position.y + inner.size.y))
		var ok2 := true
		for s in stars:
			if p2.distance_to(s["p"]) < 98.0:
				ok2 = false
				break
		if ok2:
			for s in decoys:
				if p2.distance_to(s["p"]) < 74.0:
					ok2 = false
					break
		if ok2:
			decoys.append({"p": p2, "r": r.randf_range(12.0, 17.0),
				"phase": r.randf() * TAU})
	progress = 0
	scored_upto = 0
	hint_t = 0.0
	last_attempt = -999

# ---------------------------------------------------------------- play
func _star_at(pos: Vector2) -> int:
	# nearest star within reach; true stars win ties over decoys
	var best := -1
	var best_d := 56.0
	for i in stars.size():
		var d := pos.distance_to(stars[i]["p"])
		if d < best_d:
			best_d = d
			best = i
	for i in decoys.size():
		var d2 := pos.distance_to(decoys[i]["p"])
		if d2 < best_d - 6.0:
			best_d = d2
			best = 100 + i
	return best

func press(pos: Vector2) -> void:
	pos -= _scene_off()  # Patch Pass 4 viewport
	for i in 2:
		if _button_rect(i).grow(6.0).has_point(pos):
			if i == 0:
				_use_hint()
			else:
				_clear_line()
			return
	pressing = true
	drag_pos = pos
	last_attempt = -999
	var code := _star_at(pos)
	if code >= 0:
		last_attempt = code
		_attempt(code)

func drag(pos: Vector2, _rel: Vector2) -> void:
	pos -= _scene_off()  # Patch Pass 4 viewport
	if not pressing:
		return
	drag_pos = pos
	var code := _star_at(pos)
	if code >= 0 and code != last_attempt:
		last_attempt = code
		_attempt(code)

func release(_pos: Vector2) -> void:
	pressing = false
	last_attempt = -999

func _attempt(code: int) -> void:
	if state != ST_PLAYING or transition_t > 0.0:
		return
	if code < progress:
		return  # already part of the line; brushing it is harmless
	if code == progress:
		var p: Vector2 = stars[code]["p"]
		progress += 1
		hint_t = 0.0
		if code >= scored_upto:
			scored_upto = code + 1
			add_score(60, p + Vector2(0, -54), accent())
		burst(p, accent(), 14, 220.0)
		sfx("collect", 0.9 + float(progress) * 0.07)
		buzz(14)
		if progress >= stars.size():
			_complete()
		else:
			_say("Star %d lit — find star %d." % [progress, progress + 1])
		return
	# wrong star: the line fades and the last segment unravels
	var wp: Vector2 = decoys[code - 100]["p"] if code >= 100 else stars[code]["p"]
	clarity -= 1
	line_fade_t = 0.9
	if progress >= 2:
		fade_segs.append({"a": stars[progress - 2]["p"],
			"b": stars[progress - 1]["p"], "t": 0.0})
		progress -= 1
	elif progress == 1:
		fade_segs.append({"a": stars[0]["p"], "b": stars[0]["p"], "t": 0.0})
		progress = 0
	add_score(-20, wp + Vector2(0, -54), Color(1.0, 0.50, 0.44))
	popup(wp + Vector2(0, 58), "Line faded!", Color(1.0, 0.62, 0.55))
	do_shake(8.0)
	buzz(65)
	sfx("fail", 0.95)
	_say("Wrong star — the line faded.")
	if clarity <= 0 and state == ST_PLAYING:
		game_over(false, "The sky lost its clarity. Drew %d of %d constellations." % [
			done_count, goal_count])

func _complete() -> void:
	done_count += 1
	clarity = mini(5, clarity + 1)
	var bonus := 250 + clarity * 20
	add_score(bonus)
	popup(_sky_rect().get_center(), "%s complete!" % chart_name, accent())
	burst(_sky_rect().get_center(), accent2(), 30, 320.0)
	sfx("success", 1.1)
	buzz(40)
	if done_count >= goal_count:
		var dawn_bonus := int(time_left) * 5
		add_score(dawn_bonus)
		game_over(true, "Three constellations drawn before dawn, clarity %d/5. Bonus +%d." % [
			clarity, bonus + dawn_bonus])
	else:
		transition_t = 0.45
		_say("%s drawn! %d to go." % [chart_name, goal_count - done_count])

func _use_hint() -> void:
	if state != ST_PLAYING or transition_t > 0.0 or progress >= stars.size():
		return
	hint_t = 2.5
	add_score(-30, Vector2(_button_rect(0).get_center().x, 1004), accent2())
	sfx("select", 1.3)
	_say("Star %d is shining for you." % (progress + 1))

func _clear_line() -> void:
	if state != ST_PLAYING or transition_t > 0.0 or progress == 0:
		return
	for k in range(1, progress):
		fade_segs.append({"a": stars[k - 1]["p"], "b": stars[k]["p"], "t": 0.0})
	progress = 0
	line_fade_t = 0.9
	sfx("tap", 0.75)
	_say("Line cleared — start from star 1.")

func tick_game(delta: float) -> void:
	if msg_t > 0.0:
		msg_t -= delta
	line_fade_t = maxf(0.0, line_fade_t - delta)
	hint_t = maxf(0.0, hint_t - delta)
	var i := fade_segs.size() - 1
	while i >= 0:
		fade_segs[i]["t"] = float(fade_segs[i]["t"]) + delta
		if float(fade_segs[i]["t"]) > 0.9:
			fade_segs.remove_at(i)
		i -= 1
	if state != ST_PLAYING:
		return
	if transition_t > 0.0:
		transition_t -= delta
		if transition_t <= 0.0:
			_generate()
	time_left -= delta
	if time_left <= 0.0:
		time_left = 0.0
		sfx("gameover", 0.9)
		game_over(false, "Dawn broke with %d of %d constellations drawn." % [
			done_count, goal_count])

func hud_text() -> String:
	return "Lv%d Sky %d/%d ★%d/%d" % [level, done_count, goal_count,
		progress, stars.size()]

# ---------------------------------------------------------------- drawing
func _draw_star_shape(c: Control, center: Vector2, r: float, colr: Color) -> void:
	# four-point sparkle star
	var pts := PackedVector2Array()
	for k in 8:
		var a := -PI / 2.0 + float(k) * PI / 4.0
		var rr := r if k % 2 == 0 else r * 0.38
		pts.append(center + Vector2(cos(a), sin(a)) * rr)
	c.draw_polygon(pts, PackedColorArray([colr]))
	c.draw_circle(center, r * 0.30, Color(1, 1, 1, 0.95))

func _chart_point(p: Vector2) -> Vector2:
	var sky := _sky_rect()
	var chart := _chart_rect()
	var inner := Rect2(chart.position + Vector2(26, 52),
		Vector2(chart.size.x - 52, chart.size.y - 72))
	var f := Vector2((p.x - sky.position.x) / sky.size.x,
		(p.y - sky.position.y) / sky.size.y)
	return inner.position + f * inner.size

func _draw_chart(c: Control) -> void:
	var rect := _chart_rect()
	rrect(c, rect, 18, Color(0.05, 0.08, 0.24, 0.92), Color(1, 1, 1, 0.30), 2)
	dtext(c, "FOLLOW THE NUMBERS", rect.position + Vector2(rect.size.x / 2.0, 24),
		24, accent2())
	for k in range(1, stars.size()):
		var a := _chart_point(stars[k - 1]["p"])
		var b := _chart_point(stars[k]["p"])
		var lit: bool = k < progress
		c.draw_line(a, b, accent() if lit else Color(0.62, 0.76, 1.0, 0.55),
			4.0 if lit else 3.0, true)
	for k in stars.size():
		var p := _chart_point(stars[k]["p"])
		var colr := accent() if k < progress else Color(0.88, 0.93, 1.0)
		if k == progress and transition_t <= 0.0:
			var pulse := 13.0 + sin(time_alive * 5.0) * 3.0
			c.draw_arc(p, pulse, 0, TAU, 28, Color(1.0, 0.85, 0.40, 0.9), 3.5, true)
		c.draw_circle(p, 13.0, colr)
		dtext(c, str(k + 1), p, 21, Color(0.08, 0.10, 0.30))

func _draw_info(c: Control) -> void:
	var rect := _info_rect()
	rrect(c, rect, 18, Color(0.05, 0.08, 0.24, 0.92), Color(1, 1, 1, 0.30), 2)
	dtext(c, chart_name, rect.position + Vector2(rect.size.x / 2.0, 32), 34,
		accent())
	dtext(c, "Stars %d/%d  •  Sky %d/%d" % [progress, stars.size(),
		done_count, goal_count],
		rect.position + Vector2(rect.size.x / 2.0, 74), 26, Color.WHITE, false)
	# clarity moons
	dtext(c, "Clarity", rect.position + Vector2(58, 118), 26,
		Color(1, 1, 1, 0.95), false)
	for k in 5:
		var mp := rect.position + Vector2(140 + float(k) * 38.0, 118)
		var full: bool = k < clarity
		c.draw_circle(mp, 13.0, Color(0.96, 0.92, 0.78) if full
			else Color(1, 1, 1, 0.18))
		c.draw_circle(mp + Vector2(6, -4), 11.0, Color(0.05, 0.08, 0.24, 0.92)
			if full else Color(0, 0, 0, 0))

# Patch Pass 4 viewport: fixed 720x1280 scene centred on tall/tablet
# screens. draw_game draws at +_scene_off(), press/drag/release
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
	c.draw_set_transform(scene_off(), 0.0, Vector2.ONE)
	var w := 720.0
	dtext(c, "Connect the stars in chart order", Vector2(w / 2, 120), 27,
		Color.WHITE, false)
	# dawn bar
	var bar := Rect2(40, 138, w - 80, 34)
	rrect(c, bar, 17, Color(0, 0, 0, 0.35))
	var frac := clampf(time_left / maxf(time_total, 1.0), 0.0, 1.0)
	if frac > 0.01:
		var bar_col := accent2() if time_left > 25.0 else Color(0.98, 0.55, 0.36)
		rrect(c, Rect2(bar.position, Vector2(bar.size.x * frac, bar.size.y)), 17,
			bar_col)
	var mins := int(time_left) / 60
	var secs := int(time_left) % 60
	rrect(c, Rect2(bar.get_center() - Vector2(112, 14), Vector2(224, 28)), 14,
		Color(0.05, 0.08, 0.24, 0.88))
	dtext(c, "Dawn in %d:%02d" % [mins, secs], bar.get_center(), 27, Color.WHITE)
	_draw_chart(c)
	_draw_info(c)
	# night sky panel
	var sky := _sky_rect()
	rrect(c, sky, 24, Color(0.03, 0.05, 0.18, 0.96), Color(0.55, 0.68, 1.0, 0.55), 3)
	# faint background stars (deterministic)
	for k in 70:
		var fx := fposmod(sin(float(k * 127 + 31)) * 43758.5453, 1.0)
		var fy := fposmod(sin(float(k * 311 + 17)) * 24634.6345, 1.0)
		var tw := 0.25 + 0.35 * (0.5 + 0.5 * sin(time_alive * 2.0 + float(k) * 1.7))
		c.draw_circle(sky.position + Vector2(18 + fx * (sky.size.x - 36),
			18 + fy * (sky.size.y - 90)), 2.2, Color(1, 1, 1, tw))
	# crescent moon, top-right of the sky
	var moon := sky.position + Vector2(sky.size.x - 64, 62)
	c.draw_circle(moon, 30.0, Color(0.96, 0.93, 0.80, 0.95))
	c.draw_circle(moon + Vector2(14, -8), 26.0, Color(0.03, 0.05, 0.18, 0.96))
	# hill silhouette along the bottom
	var hills := PackedVector2Array()
	hills.append(sky.position + Vector2(0, sky.size.y))
	for k in 13:
		var hx := float(k) / 12.0 * sky.size.x
		var hy := sky.size.y - 34.0 - 26.0 * (0.5 + 0.5 * sin(float(k) * 1.35))
		hills.append(sky.position + Vector2(hx, hy))
	hills.append(sky.position + Vector2(sky.size.x, sky.size.y))
	c.draw_polygon(hills, PackedColorArray([Color(0.05, 0.10, 0.16)]))
	# unravelled segments fading out
	for seg in fade_segs:
		var a: Vector2 = seg["a"]
		var b: Vector2 = seg["b"]
		var alpha := clampf(0.85 - float(seg["t"]), 0.0, 0.85)
		if a.distance_to(b) < 2.0:
			c.draw_arc(a, 20.0 + float(seg["t"]) * 26.0, 0, TAU, 32,
				Color(1.0, 0.62, 0.55, alpha), 4.0, true)
		else:
			c.draw_line(a, b, Color(1.0, 0.70, 0.60, alpha), 6.0, true)
	# the drawn line (dims while it is fading)
	var line_alpha := 1.0 - line_fade_t * 0.65
	for k in range(1, progress):
		var a2: Vector2 = stars[k - 1]["p"]
		var b2: Vector2 = stars[k]["p"]
		c.draw_line(a2, b2, Color(1.0, 0.78, 0.35, 0.30 * line_alpha), 15.0, true)
		c.draw_line(a2, b2, Color(1.0, 0.86, 0.45, line_alpha), 6.0, true)
	# drag preview from the last lit star
	if pressing and progress >= 1 and progress < stars.size() \
			and transition_t <= 0.0:
		c.draw_line(stars[progress - 1]["p"], drag_pos,
			Color(1, 1, 1, 0.45), 4.0, true)
	# decoy stars
	for s in decoys:
		var tw2 := 0.75 + 0.25 * sin(time_alive * 3.0 + float(s["phase"]))
		_draw_star_shape(c, s["p"], float(s["r"]) * tw2,
			Color(0.78, 0.86, 1.0, 0.92))
	# true stars
	for k in stars.size():
		var s2: Dictionary = stars[k]
		var p: Vector2 = s2["p"]
		var tw3 := 0.78 + 0.22 * sin(time_alive * 3.4 + float(s2["phase"]))
		if k < progress:
			c.draw_circle(p, float(s2["r"]) + 9.0, Color(1.0, 0.82, 0.40, 0.30))
			_draw_star_shape(c, p, float(s2["r"]) + 5.0, accent())
			dtext(c, str(k + 1), p + Vector2(0, -float(s2["r"]) - 16.0), 26,
				accent())
		elif k == progress and transition_t <= 0.0:
			# the next star glimmers; a hint makes it shine
			var ring := 30.0 + sin(time_alive * 5.0) * 5.0
			var ring_a := 0.38 + 0.20 * sin(time_alive * 5.0)
			if hint_t > 0.0:
				ring = 44.0 + sin(time_alive * 7.0) * 6.0
				ring_a = 0.95
				c.draw_circle(p, 52.0, Color(1.0, 0.86, 0.45, 0.22))
			c.draw_arc(p, ring, 0, TAU, 40, Color(1.0, 0.88, 0.50, ring_a), 4.0, true)
			_draw_star_shape(c, p, float(s2["r"]) * tw3,
				Color(0.94, 0.96, 1.0))
		else:
			_draw_star_shape(c, p, float(s2["r"]) * tw3,
				Color(0.88, 0.92, 1.0, 0.95))
	# buttons
	var labels := ["★ HINT −30", "Clear line"]
	var btn_cols: Array[Color] = [Color(0.72, 0.52, 0.14), Color(0.30, 0.36, 0.62)]
	for i in 2:
		var rect := _button_rect(i)
		rrect(c, Rect2(rect.position + Vector2(0, 6), rect.size), 24,
			Color(0, 0, 0, 0.30))
		rrect(c, rect, 24, btn_cols[i], Color(1, 1, 1, 0.55), 3)
		rrect(c, Rect2(rect.position + Vector2(10, 8),
			Vector2(rect.size.x - 20, 26)), 13, Color(1, 1, 1, 0.20))
		dtext(c, labels[i], rect.get_center() + Vector2(0, 4), 34, Color.WHITE)
	# message / hint line
	var line := msg if msg_t > 0.0 else \
		"Wrong stars fade the line"
	var pill_w := 560.0
	rrect(c, Rect2(w / 2.0 - pill_w / 2.0, 1140, pill_w, 52), 26,
		Color(0, 0, 0, 0.42))
	dtext(c, line, Vector2(w / 2.0, 1166), 27,
		Color(1.0, 0.78, 0.62) if msg_t > 0.0 else Color.WHITE, msg_t > 0.0)
	c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

func selftest_step(_i: int) -> void:
	bot_t += 1
	# Paced at one star per 10 steps: three constellations need 18+ taps,
	# so the screenshot sequence catches the second sky mid-draw with a
	# pause screen, while the full self-test still finishes the third.
	if bot_t % 10 != 0 or transition_t > 0.0:
		return
	if progress < stars.size():
		var target: Vector2 = stars[progress]["p"]
		press(_scene_off() + (target))
		release(_scene_off() + (target))

# Menu motif (extracted verbatim from core draw_menu_art, "starpath" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	# night sky panel: a half-drawn constellation with numbered
	# stars, decoys, crescent moon, hills and a telescope
	rrect(c, Rect2(center + Vector2(-176, -140), Vector2(352, 280)),
		26, Color(0.03, 0.05, 0.18, 0.96),
		Color(0.55, 0.68, 1.0, 0.55), 3)
	for scp_k in 26:
		var scp_fx: float = fposmod(sin(float(scp_k * 127 + 31))
			* 43758.5453, 1.0)
		var scp_fy: float = fposmod(sin(float(scp_k * 311 + 17))
			* 24634.6345, 1.0)
		var scp_tw: float = 0.30 + 0.40 * (0.5 + 0.5
			* sin(time_alive * 2.4 + float(scp_k) * 1.7))
		c.draw_circle(center + Vector2(-158 + scp_fx * 316.0,
			-122 + scp_fy * 196.0), 2.4, Color(1, 1, 1, scp_tw))
	var scp_moon: Vector2 = center + Vector2(128, -96)
	c.draw_circle(scp_moon, 30.0, Color(0.96, 0.93, 0.80))
	c.draw_circle(scp_moon + Vector2(14, -8), 26.0,
		Color(0.03, 0.05, 0.18))
	# decoy stars
	for scp_d in [Vector2(-128, -88), Vector2(-38, -108),
			Vector2(52, -62), Vector2(112, 18), Vector2(-146, 34),
			Vector2(24, 66)]:
		var scp_dp: Vector2 = center + (scp_d as Vector2)
		c.draw_polygon(star_points(scp_dp, 13, 6),
			PackedColorArray([Color(0.78, 0.86, 1.0, 0.92)]))
		c.draw_circle(scp_dp, 3.5, Color.WHITE)
	# the constellation, first four stars connected
	var scp_pts: Array = [Vector2(-118, 62), Vector2(-72, 6),
		Vector2(-88, -62), Vector2(-18, -28), Vector2(38, -78),
		Vector2(84, -18)]
	for scp_k in range(1, 4):
		var scp_a: Vector2 = center + (scp_pts[scp_k - 1] as Vector2)
		var scp_b: Vector2 = center + (scp_pts[scp_k] as Vector2)
		c.draw_line(scp_a, scp_b, Color(1.0, 0.78, 0.35, 0.30), 15.0, true)
		c.draw_line(scp_a, scp_b, Color(1.0, 0.86, 0.45), 6.0, true)
	# faint guide to the stars still to come
	for scp_k in range(4, 6):
		var scp_a2: Vector2 = center + (scp_pts[scp_k - 1] as Vector2)
		var scp_b2: Vector2 = center + (scp_pts[scp_k] as Vector2)
		c.draw_line(scp_a2, scp_b2, Color(0.62, 0.76, 1.0, 0.40), 3.5, true)
	for scp_k in 6:
		var scp_p: Vector2 = center + (scp_pts[scp_k] as Vector2)
		if scp_k < 4:
			c.draw_circle(scp_p, 24.0, Color(1.0, 0.82, 0.40, 0.30))
			c.draw_polygon(star_points(scp_p, 20, 9),
				PackedColorArray([accent()]))
			c.draw_circle(scp_p, 5.5, Color.WHITE)
			dtext(c, str(scp_k + 1), scp_p + Vector2(0, -30), 26,
				accent())
		elif scp_k == 4:
			var scp_ring: float = 30.0 + sin(time_alive * 5.0) * 5.0
			c.draw_arc(scp_p, scp_ring, 0, TAU, 40,
				Color(1.0, 0.88, 0.50, 0.85), 4.0, true)
			c.draw_polygon(star_points(scp_p, 17, 8),
				PackedColorArray([Color(0.94, 0.96, 1.0)]))
			c.draw_circle(scp_p, 5.0, Color.WHITE)
			dtext(c, "5", scp_p + Vector2(0, -42), 26, accent())
		else:
			c.draw_polygon(star_points(scp_p, 16, 7),
				PackedColorArray([Color(0.88, 0.92, 1.0, 0.95)]))
			c.draw_circle(scp_p, 4.5, Color.WHITE)
	# chart card, top-left
	var scp_card := Rect2(center + Vector2(-166, -132), Vector2(96, 72))
	rrect(c, scp_card, 12, Color(0.05, 0.08, 0.24, 0.94),
		Color(1, 1, 1, 0.45), 2)
	for scp_k in range(1, 6):
		var scp_ca: Vector2 = scp_card.position + Vector2(14, 58) \
			+ ((scp_pts[scp_k - 1] as Vector2) + Vector2(118, -62)) \
			* Vector2(0.30, 0.30)
		var scp_cb: Vector2 = scp_card.position + Vector2(14, 58) \
			+ ((scp_pts[scp_k] as Vector2) + Vector2(118, -62)) \
			* Vector2(0.30, 0.30)
		c.draw_line(scp_ca, scp_cb,
			accent() if scp_k < 4 else Color(0.62, 0.76, 1.0, 0.7),
			3.0, true)
	for scp_k in 6:
		var scp_cp: Vector2 = scp_card.position + Vector2(14, 58) \
			+ ((scp_pts[scp_k] as Vector2) + Vector2(118, -62)) \
			* Vector2(0.30, 0.30)
		c.draw_circle(scp_cp, 6.5,
			accent() if scp_k < 4 else Color(0.88, 0.93, 1.0))
	# hills and a telescope silhouette
	var scp_hills := PackedVector2Array()
	scp_hills.append(center + Vector2(-176, 140))
	for scp_k in 13:
		var scp_hx: float = -176.0 + float(scp_k) / 12.0 * 352.0
		var scp_hy: float = 106.0 - 22.0 * (0.5 + 0.5
			* sin(float(scp_k) * 1.35))
		scp_hills.append(center + Vector2(scp_hx, scp_hy))
	scp_hills.append(center + Vector2(176, 140))
	c.draw_polygon(scp_hills, PackedColorArray([Color(0.05, 0.10, 0.16)]))
	var scp_tel: Vector2 = center + Vector2(104, 108)
	c.draw_line(scp_tel + Vector2(-34, -34), scp_tel + Vector2(16, 2),
		Color(0.16, 0.20, 0.38), 17.0, true)
	c.draw_line(scp_tel + Vector2(-38, -38), scp_tel + Vector2(-26, -26),
		accent2(), 19.0, true)
	c.draw_line(scp_tel + Vector2(2, 2), scp_tel + Vector2(-14, 34),
		Color(0.10, 0.12, 0.26), 7.0, true)
	c.draw_line(scp_tel + Vector2(2, 2), scp_tel + Vector2(18, 34),
		Color(0.10, 0.12, 0.26), 7.0, true)
	c.draw_circle(scp_tel + Vector2(2, 2), 7.0, Color(0.20, 0.24, 0.44))
	# clarity moons along the bottom-left hill
	for scp_k in 5:
		var scp_mp: Vector2 = center + Vector2(-140 + float(scp_k) * 36.0,
			120)
		c.draw_circle(scp_mp, 11.0, Color(0.96, 0.92, 0.78)
			if scp_k < 4 else Color(1, 1, 1, 0.20))
		if scp_k < 4:
			c.draw_circle(scp_mp + Vector2(5, -3), 9.0,
				Color(0.05, 0.10, 0.16))
