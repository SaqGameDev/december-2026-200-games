# Firefly Catch Reaction — a night-meadow reaction game (portrait).
# Twist: the swarm blinks in a pattern that changes every round —
# a wave sweeping the meadow, alternating pairs, a chase around
# the clearing, one sync pulse, or random twinkle. Tap a firefly
# only while it is lit to catch it in the jar; tapping a dark
# firefly scares the whole swarm: combo lost, every firefly
# scatters and goes dark, and the round clock burns down. Three
# scares cost a heart. Distinct from Traffic Light Reaction
# (single-signal timing), Colour Word Reaction (Stroop), Whack
# Garden Moles (fixed holes), Lightning Reflex Storm (tap the
# strike point), Fruit Slice Reaction (swipe blade) and Signal
# Flag Reaction (match the design): here the skill is reading a
# moving blink pattern and only ever touching lit fireflies.
extends "res://scripts/core.gd"

const PATTERNS: Array = ["Wave", "Pairs", "Chase", "Sync pulse",
	"Twinkle"]
const BOUNDS := Rect2(64, 224, 592, 736)  # meadow flight area

var hearts: int = 3
var rounds_needed: int = 4
var round_idx: int = 0
var catches_needed: int = 8
var catches: int = 0
var total_caught: int = 0
var combo: int = 0
var best_combo: int = 0
var scares: int = 0          # scares this heart (3 = lose a heart)
var scares_total: int = 0
var clock: float = 0.0       # own clock: pause freezes play
var round_clock: float = 0.0
var timer: float = 45.0
var timer_max: float = 45.0
var period: float = 2.6      # seconds per blink cycle
var duty: float = 0.34       # lit fraction of the cycle
var scare_t: float = 0.0     # swarm dark + scattering while > 0
var flies: Array = []        # {p, v, ph, grp, seed, fade}
var msg: String = ""
var msg_t: float = 0.0
var jar_glow: float = 0.0
var ripples: Array = []      # {p, t} harmless empty taps
var srng := RandomNumberGenerator.new()

func game_config() -> Dictionary:
	return {
		"title": "Firefly Catch Reaction",
		"subtitle": "Tap them only while they glow!",
		"howto": "Fireflies blink in a pattern over the meadow. Tap a firefly only while it is lit to catch it in your jar — catching at the brightest moment of the glow scores most, and unbroken catches build your combo.\n\nTap a dark firefly and you scare the swarm: your combo breaks, every firefly scatters and goes dark, and the round clock burns down. Three scares cost a heart. Tapping empty grass is harmless.\n\nEach round blinks a new pattern — a wave, alternating pairs, a chase around the clearing, one sync pulse, or random twinkle. Catch the round's quota before dusk deepens; later rounds blink faster with shorter glows.",
		"hint": "Tap lit fireflies only!",
		"motif": "fireflycatch",
		"has_levels": true,
		"bg_top": Color(0.027, 0.063, 0.145),
		"bg_bot": Color(0.043, 0.122, 0.106),
		"accent": Color(1.0, 0.878, 0.353),
		"accent2": Color(0.451, 0.910, 0.612),
		"panel": Color(0.04, 0.09, 0.12, 0.94),
	}

func _pattern() -> String:
	return str(PATTERNS[(round_idx + level - 1) % PATTERNS.size()])

func _swarm_size() -> int:
	return mini(14, 9 + level + round_idx)

func reset_game() -> void:
	srng.seed = 179000 + level * 97
	hearts = 3
	rounds_needed = 4
	round_idx = 0
	total_caught = 0
	combo = 0
	best_combo = 0
	scares = 0
	scares_total = 0
	clock = 0.0
	jar_glow = 0.0
	ripples.clear()
	_start_round()
	_show_msg("Round 1: %s pattern!" % _pattern())

func _show_msg(t: String) -> void:
	msg = t
	msg_t = 2.6

func _start_round() -> void:
	catches_needed = 7 + round_idx + mini(3, level - 1)
	catches = 0
	round_clock = 0.0
	period = maxf(1.7, 2.7 - float(level - 1) * 0.15
		- float(round_idx) * 0.12)
	duty = maxf(0.24, 0.35 - float(level - 1) * 0.02
		- float(round_idx) * 0.015)
	timer_max = maxf(30.0, 48.0 - float(level - 1) * 2.0
		- float(round_idx) * 2.0)
	timer = timer_max
	scare_t = 0.0
	flies.clear()
	for i in _swarm_size():
		flies.append(_make_fly(false))

func _make_fly(from_edge: bool) -> Dictionary:
	var p: Vector2
	if from_edge:
		var side: int = srng.randi() % 2
		p = Vector2(BOUNDS.position.x + 10.0 if side == 0
			else BOUNDS.position.x + BOUNDS.size.x - 10.0,
			srng.randf_range(BOUNDS.position.y + 40.0,
				BOUNDS.position.y + BOUNDS.size.y - 40.0))
	else:
		p = Vector2(
			srng.randf_range(BOUNDS.position.x + 30.0,
				BOUNDS.position.x + BOUNDS.size.x - 30.0),
			srng.randf_range(BOUNDS.position.y + 30.0,
				BOUNDS.position.y + BOUNDS.size.y - 30.0))
	var ang: float = srng.randf() * TAU
	return {
		"p": p,
		"v": Vector2(cos(ang), sin(ang)) * srng.randf_range(26.0, 52.0),
		"ph": srng.randf(),
		"grp": srng.randi() % 2,
		"seed": srng.randf() * TAU,
		"fade": 0.0 if from_edge else 1.0,
	}

func _phase_of(f: Dictionary) -> float:
	# the round's blink pattern, read off each firefly's place
	var p: Vector2 = f["p"]
	match _pattern():
		"Wave":
			return clampf((p.x - BOUNDS.position.x)
				/ BOUNDS.size.x, 0.0, 1.0) * 0.85
		"Pairs":
			return 0.0 if int(f["grp"]) == 0 else 0.5
		"Chase":
			var c := Vector2(base_w() * 0.5, 592.0)
			return fposmod(atan2(p.y - c.y, p.x - c.x) / TAU, 1.0)
		"Sync pulse":
			return 0.0
		_:
			return float(f["ph"])

func _glow_of(f: Dictionary) -> float:
	# 0 = dark, 1 = brightest point of the lit window
	if scare_t > 0.0 or float(f["fade"]) < 0.6:
		return 0.0
	var u: float = fposmod(round_clock / period + _phase_of(f), 1.0)
	if u >= duty:
		return 0.0
	return sin(PI * u / duty)

func _is_lit(f: Dictionary) -> bool:
	return _glow_of(f) > 0.12

func _catch(idx: int) -> void:
	var f: Dictionary = flies[idx]
	var p: Vector2 = f["p"]
	var glow: float = _glow_of(f)
	combo += 1
	best_combo = maxi(best_combo, combo)
	catches += 1
	total_caught += 1
	jar_glow = 1.0
	var pts: int = 30 + mini(40, combo * 4) + int(glow * 22.0)
	if glow > 0.92:
		pts += 25  # caught at the peak of the glow
	add_score(pts, Vector2(clampf(p.x, 110.0, base_w() - 110.0),
		maxf(232.0, p.y - 64.0)), accent())
	burst(p, Color(1.0, 0.90, 0.45), 20, 270.0)
	burst(p, accent2(), 10, 180.0)
	sfx("collect", 0.95 + minf(float(combo), 12.0) * 0.04)
	sfx("pop", 1.25)
	buzz(16)
	if combo > 0 and combo % 8 == 0:
		popup(Vector2(base_w() * 0.5, 1010.0),
			"COMBO x%d" % combo, accent())
		sfx("success", 1.1)
	flies.remove_at(idx)
	flies.append(_make_fly(true))
	if catches >= catches_needed:
		_round_clear()

func _round_clear() -> void:
	var bonus: int = 100 + int(timer) * 4 + best_combo * 5
	add_score(bonus)
	burst(Vector2(base_w() * 0.5, 420.0), accent(), 34, 350.0)
	burst(Vector2(base_w() * 0.5, 420.0), accent2(), 22, 270.0)
	sfx("levelup", 1.0 + float(round_idx) * 0.06)
	round_idx += 1
	if round_idx >= rounds_needed:
		bonus += hearts * 150
		add_score(hearts * 150)
		game_over(true, "The jar glows with %d fireflies. "
			% total_caught + "Best combo %d, scares %d, bonus +%d."
			% [best_combo, scares_total, bonus])
		return
	_start_round()
	_show_msg("Round %d: %s pattern!" % [round_idx + 1, _pattern()])

func _scare(pos: Vector2) -> void:
	# a dark tap: combo lost, swarm scatters and goes dark,
	# the clock burns, and three scares cost a heart
	combo = 0
	scares += 1
	scares_total += 1
	scare_t = 1.4
	timer = maxf(1.0, timer - 4.0)
	for f in flies:
		var p: Vector2 = f["p"]
		var away: Vector2 = (p - pos)
		if away.length() < 4.0:
			away = Vector2(srng.randf_range(-1.0, 1.0),
				srng.randf_range(-1.0, 1.0))
		f["v"] = away.normalized() * srng.randf_range(230.0, 360.0)
	do_shake(8.0)
	buzz(80)
	sfx("fail", 0.85)
	popup(Vector2(base_w() * 0.5, 1010.0), "SCARED THE SWARM!",
		Color(1.0, 0.58, 0.48))
	if scares >= 3:
		scares = 0
		hearts -= 1
		if hearts <= 0:
			game_over(false, "The meadow went dark and quiet. "
				+ "%d fireflies caught, best combo %d."
				% [total_caught, best_combo])
			return
		_show_msg("Too many scares — heart lost!")
	else:
		_show_msg("Dark tap! Wait for the glow.")

func _time_out() -> void:
	hearts -= 1
	combo = 0
	do_shake(9.0)
	buzz(90)
	sfx("fail", 0.7)
	if hearts <= 0:
		game_over(false, "Dusk deepened over the meadow. "
			+ "%d fireflies caught, best combo %d."
			% [total_caught, best_combo])
		return
	_show_msg("Too slow — the round restarts!")
	_start_round()

func press(pos: Vector2) -> void:
	pos -= _scene_off()  # Patch Pass 4 viewport
	# nearest firefly within reach decides: lit = catch, dark = scare
	var hit: int = -1
	var best: float = 62.0
	var lit_hit: int = -1
	var lit_best: float = 62.0
	for i in flies.size():
		var d: float = pos.distance_to(flies[i]["p"])
		if d < best:
			best = d
			hit = i
		# a tap that reaches a lit firefly catches it, even if a
		# dark one drifts a little nearer the fingertip
		if scare_t <= 0.0 and d < lit_best and _is_lit(flies[i]):
			lit_best = d
			lit_hit = i
	if lit_hit >= 0:
		hit = lit_hit
	if hit < 0:
		ripples.append({"p": pos, "t": 0.0})
		if ripples.size() > 8:
			ripples.pop_front()
		sfx("tap", 1.5)
		return
	if scare_t > 0.0:
		# already scattered: taps only stir the grass
		ripples.append({"p": pos, "t": 0.0})
		return
	if _is_lit(flies[hit]):
		_catch(hit)
	else:
		_scare(pos)

func release(_pos: Vector2) -> void:
	pass

func drag(_pos: Vector2, _rel: Vector2) -> void:
	pass

func tick_game(delta: float) -> void:
	clock += delta
	round_clock += delta
	msg_t = maxf(0.0, msg_t - delta)
	jar_glow = maxf(0.0, jar_glow - delta * 1.6)
	scare_t = maxf(0.0, scare_t - delta)
	timer -= delta
	if timer <= 0.0:
		timer = 0.0
		_time_out()
		return
	for f in flies:
		f["fade"] = minf(1.0, float(f["fade"]) + delta * 1.8)
		var v: Vector2 = f["v"]
		# gentle wander on top of the drift; scatter speed decays
		var wander := Vector2(
			sin(clock * 1.7 + float(f["seed"]) * 3.0),
			cos(clock * 1.3 + float(f["seed"]) * 5.0)) * 30.0
		var speed: float = v.length()
		if speed > 56.0:
			v = v.normalized() * maxf(56.0, speed - delta * 260.0)
		var p: Vector2 = (f["p"] as Vector2) + (v + wander) * delta
		if p.x < BOUNDS.position.x:
			p.x = BOUNDS.position.x
			v.x = absf(v.x)
		elif p.x > BOUNDS.position.x + BOUNDS.size.x:
			p.x = BOUNDS.position.x + BOUNDS.size.x
			v.x = -absf(v.x)
		if p.y < BOUNDS.position.y:
			p.y = BOUNDS.position.y
			v.y = absf(v.y)
		elif p.y > BOUNDS.position.y + BOUNDS.size.y:
			p.y = BOUNDS.position.y + BOUNDS.size.y
			v.y = -absf(v.y)
		f["p"] = p
		f["v"] = v
	var i: int = ripples.size() - 1
	while i >= 0:
		ripples[i]["t"] = float(ripples[i]["t"]) + delta
		if float(ripples[i]["t"]) > 0.55:
			ripples.remove_at(i)
		i -= 1

func hud_text() -> String:
	var hearts_s: String = ""
	for k in 3:
		hearts_s += "♥" if k < hearts else "♡"
	return "Lv%d R%d/%d %s" % [level, mini(round_idx + 1,
		rounds_needed), rounds_needed, hearts_s]

# ---------------------------------------------------------------- drawing
func _ellipse(c: Control, center: Vector2, rx: float, ry: float,
		colr: Color) -> void:
	var pts := PackedVector2Array()
	for i in 32:
		var a: float = float(i) / 32.0 * TAU
		pts.append(center + Vector2(cos(a) * rx, sin(a) * ry))
	c.draw_polygon(pts, PackedColorArray([colr]))

func _draw_fly(c: Control, f: Dictionary) -> void:
	var p: Vector2 = f["p"]
	var glow: float = _glow_of(f)
	var fade: float = float(f["fade"])
	var bob: float = sin(clock * 3.1 + float(f["seed"]) * 7.0) * 4.0
	var ctr: Vector2 = p + Vector2(0, bob)
	if glow > 0.02:
		c.draw_circle(ctr, 30.0 + glow * 34.0,
			Color(1.0, 0.88, 0.38, 0.16 * glow * fade))
		c.draw_circle(ctr, 17.0 + glow * 13.0,
			Color(1.0, 0.90, 0.45, 0.38 * glow * fade))
	# wings, flapping
	var flap: float = 0.55 + 0.45 * sin(clock * 34.0
		+ float(f["seed"]) * 9.0)
	_ellipse(c, ctr + Vector2(-13, -13),
		15.0 * flap + 4.0, 8.0, Color(0.85, 0.93, 1.0, 0.55 * fade))
	_ellipse(c, ctr + Vector2(13, -13),
		15.0 * flap + 4.0, 8.0, Color(0.85, 0.93, 1.0, 0.45 * fade))
	# body: dark shell, glowing tail lamp when lit
	var shell := Color(0.16, 0.13, 0.10, fade)
	_ellipse(c, ctr, 13.0, 17.0, shell)
	c.draw_circle(ctr + Vector2(0, -15), 8.0, shell)
	c.draw_circle(ctr + Vector2(-3, -17), 2.2,
		Color(1, 1, 1, 0.85 * fade))
	var lamp: Color = Color(1.0, 0.86, 0.32, fade) if glow > 0.02 \
		else Color(0.30, 0.28, 0.20, fade)
	_ellipse(c, ctr + Vector2(0, 9), 9.0, 10.0,
		lamp.lightened(glow * 0.35))
	if glow > 0.55:
		c.draw_circle(ctr + Vector2(0, 9), 5.0,
			Color(1.0, 0.98, 0.85, fade))
	# dark fireflies stay readable as dim silhouettes with a
	# faint outline — visible, but clearly not lit
	if glow <= 0.02:
		c.draw_arc(ctr, 21.0, 0, TAU, 24,
			Color(0.75, 0.85, 0.95, 0.28 * fade), 2.5, true)

func _draw_jar(c: Control) -> void:
	# the catch jar, bottom-right of the meadow
	var jar := Rect2(base_w() - 132.0, 872.0, 92.0, 118.0)
	var glow_a: float = 0.25 + jar_glow * 0.55
	c.draw_circle(jar.get_center(), 74.0,
		Color(1.0, 0.88, 0.40, 0.14 * glow_a + 0.05))
	rrect(c, jar, 20, Color(0.75, 0.90, 1.0, 0.16),
		Color(0.85, 0.94, 1.0, 0.75), 3)
	rrect(c, Rect2(jar.position + Vector2(-4, -20),
		Vector2(jar.size.x + 8.0, 24.0)), 9,
		Color(0.55, 0.36, 0.18), Color(0.35, 0.22, 0.10), 3)
	# caught fireflies glowing inside, one dot per catch
	for i in mini(total_caught, 24):
		var dx: float = 18.0 + float(i % 4) * 19.0
		var dy: float = jar.size.y - 20.0 - float(i / 4) * 17.0
		var tw: float = 0.6 + 0.4 * sin(clock * 4.0 + float(i) * 1.7)
		c.draw_circle(jar.position + Vector2(dx, dy), 6.5,
			Color(1.0, 0.88, 0.40, 0.55 + 0.45 * tw))
	rrect(c, Rect2(jar.get_center().x - 52.0,
		jar.position.y + jar.size.y + 7.0, 104.0, 34.0), 17,
		Color(0.03, 0.06, 0.08, 0.78))
	dtext(c, "JAR %d" % total_caught,
		Vector2(jar.get_center().x, jar.position.y + jar.size.y + 24.0),
		25, Color(1.0, 0.92, 0.60))

# Patch Pass 4 viewport: fixed 720x1280 scene centred on tall/tablet
# screens. draw_game draws at +_scene_off(), press/drag/release subtract
# it, burst/popup positions (scene coords) gain it here, and scene
# layout width is pinned to base_w(). Strict no-op at base size, where
# ox() == oy() == 0 and base_w() == W(). Core gradient/deco already
# fills the screen edges behind the centred scene.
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
	var w: float = base_w()
	# moon + distant tree line
	c.draw_circle(Vector2(618, 196), 34.0, Color(0.97, 0.95, 0.86))
	c.draw_circle(Vector2(618, 196), 52.0,
		Color(0.97, 0.95, 0.86, 0.16))
	c.draw_circle(Vector2(604, 186), 7.0, Color(0.88, 0.86, 0.76))
	c.draw_circle(Vector2(630, 208), 5.0, Color(0.88, 0.86, 0.76))
	for k in 7:
		var tx: float = 30.0 + float(k) * 108.0
		var th: float = 120.0 + float((k * 37) % 3) * 34.0
		c.draw_polygon(PackedVector2Array([
			Vector2(tx - 52, 300), Vector2(tx, 300 - th),
			Vector2(tx + 52, 300)]),
			PackedColorArray([Color(0.03, 0.10, 0.09)]))
		c.draw_rect(Rect2(tx - 6, 292, 12, 30),
			Color(0.05, 0.08, 0.06))
	# meadow ground + grass
	_ellipse(c, Vector2(w * 0.5, 1290), 560, 330,
		Color(0.05, 0.16, 0.10))
	_ellipse(c, Vector2(w * 0.5, 1330), 560, 300,
		Color(0.07, 0.22, 0.12))
	for k in 26:
		var gx: float = 18.0 + float(k) * 27.0
		var sway: float = sin(clock * 1.8 + gx * 0.05) * 5.0
		var gh: float = 44.0 + float((k * 53) % 4) * 13.0
		c.draw_line(Vector2(gx, 1086), Vector2(gx + sway, 1086 - gh),
			Color(0.16, 0.42, 0.22, 0.9), 5.0, true)
		if k % 5 == 2:
			c.draw_circle(Vector2(gx + sway, 1086 - gh), 6.0,
				Color(0.95, 0.75, 0.85, 0.9))
	# banner: pattern + quota (below the HUD strip)
	rrect(c, Rect2(24, 96, w - 48.0, 58), 26,
		Color(0.03, 0.08, 0.10, 0.88), Color(1, 1, 1, 0.28), 2)
	var banner: String = "✦ %s pattern" % _pattern()
	if scare_t > 0.0:
		banner = "✦ Scattered! Wait…"
	elif msg_t > 0.0 and msg != "":
		banner = msg
	dtext(c, banner, Vector2(238, 125), 27, ink())
	dtext(c, "caught %d/%d" % [catches, catches_needed],
		Vector2(556, 125), 27, accent())
	# empty-tap ripples
	for r in ripples:
		var t: float = float(r["t"]) / 0.55
		c.draw_arc(r["p"], 12.0 + t * 40.0, 0, TAU, 28,
			Color(1, 1, 1, 0.45 * (1.0 - t)), 3.5, true)
	# the swarm (dark first so lit glows sit on top)
	for f in flies:
		if not _is_lit(f):
			_draw_fly(c, f)
	for f in flies:
		if _is_lit(f):
			_draw_fly(c, f)
	_draw_jar(c)
	# round clock bar (white centre label + shadow via dtext)
	var bar := Rect2(24, 1036, w - 48.0, 36)
	rrect(c, bar, 18, Color(0.03, 0.08, 0.10, 0.90),
		Color(1, 1, 1, 0.32), 2)
	var frac: float = clampf(timer / maxf(timer_max, 0.01), 0.0, 1.0)
	if frac > 0.02:
		var tcol: Color = Color(0.45, 0.85, 0.40) if timer > 10.0 \
			else Color(0.95, 0.45, 0.30)
		if timer <= 10.0 and sin(clock * 10.0) > 0.0:
			tcol = Color(1.0, 0.30, 0.22)
		rrect(c, Rect2(bar.position + Vector2(3, 3),
			Vector2((bar.size.x - 6.0) * frac, bar.size.y - 6.0)),
			15, tcol)
	# dark pill over the fill: white was CR 1.76 on the green fill
	rrect(c, Rect2(bar.get_center() - Vector2(112, 17), Vector2(224, 34)),
		17, Color(0, 0, 0, 0.62))
	dtext(c, "Dusk in %.0fs" % maxf(timer, 0.0), bar.get_center(),
		26, Color.WHITE)
	# info pill above the hint strip: combo + scare meter
	rrect(c, Rect2(w / 2 - 300, 1088, 600, 52), 24,
		Color(0, 0, 0, 0.45))
	var scare_dots: String = ""
	for k in 3:
		scare_dots += "●" if k < scares else "○"
	dtext(c, "Combo x%d  •  best %d  •  scares %s"
		% [combo, best_combo, scare_dots],
		Vector2(w / 2, 1114), 26, Color(1, 1, 1, 0.95), false)
	c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

func selftest_step(i: int) -> void:
	# Bot: watches the pattern and taps a lit firefly about twice
	# a second, brightest first, never touching a dark one — the
	# quota and four rounds pace it well past the screenshots.
	if scare_t > 0.0 or i % 15 != 0:
		return
	var hit: int = -1
	var best_glow: float = 0.35
	for k in flies.size():
		var g: float = _glow_of(flies[k])
		if g > best_glow:
			best_glow = g
			hit = k
	if hit >= 0:
		press(_scene_off() + (flies[hit]["p"]))

# Menu motif (extracted verbatim from core draw_menu_art, "fireflycatch" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	center.y += 30
	# night meadow panel: lit fireflies glow over the
	# grass, dark ones wait as dim silhouettes, and the
	# catch jar fills at the corner
	var ffc_panel := Rect2(center + Vector2(-196, -152),
		Vector2(392, 304))
	rrect(c, ffc_panel, 30, Color(0.04, 0.09, 0.20))
	c.draw_circle(center + Vector2(142, -104), 30,
		Color(0.97, 0.95, 0.86))
	c.draw_circle(center + Vector2(142, -104), 46,
		Color(0.97, 0.95, 0.86, 0.18))
	c.draw_circle(center + Vector2(132, -112), 6,
		Color(0.88, 0.86, 0.76))
	for ffc_k in 5:
		var ffc_tx: float = -168.0 + float(ffc_k) * 72.0
		var ffc_th: float = 74.0 \
			+ float((ffc_k * 37) % 3) * 22.0
		c.draw_polygon(PackedVector2Array([
			center + Vector2(ffc_tx - 34, -18),
			center + Vector2(ffc_tx, -18 - ffc_th),
			center + Vector2(ffc_tx + 34, -18)]),
			PackedColorArray([Color(0.03, 0.11, 0.10)]))
	# meadow mound + grass blades
	var ffc_mound := PackedVector2Array()
	for ffc_m in 33:
		var ffc_ma: float = float(ffc_m) / 32.0 * PI
		ffc_mound.append(center + Vector2(
			cos(ffc_ma) * -192.0, 150.0 - sin(ffc_ma) * 70.0))
	c.draw_polygon(ffc_mound,
		PackedColorArray([Color(0.07, 0.24, 0.13)]))
	for ffc_g in 14:
		var ffc_gx: float = -182.0 + float(ffc_g) * 28.0
		var ffc_sway: float = sin(time_alive * 1.8
			+ ffc_gx * 0.05) * 4.0
		c.draw_line(center + Vector2(ffc_gx, 148),
			center + Vector2(ffc_gx + ffc_sway,
				104.0 - float((ffc_g * 53) % 3) * 12.0),
			Color(0.20, 0.50, 0.26, 0.9), 5.0, true)
	# the wave pattern sweeping left to right: glow
	# strength follows each firefly's place in the wave
	var ffc_flies: Array = [
		Vector2(-150, -52), Vector2(-96, -96),
		Vector2(-44, -34), Vector2(6, -84),
		Vector2(52, -28), Vector2(104, -70),
		Vector2(-122, 26), Vector2(-58, 52),
		Vector2(24, 34), Vector2(84, 58)]
	for ffc_i in ffc_flies.size():
		var ffc_fp: Vector2 = center \
			+ (ffc_flies[ffc_i] as Vector2) \
			+ Vector2(0, sin(time_alive * 2.6
				+ float(ffc_i) * 1.9) * 5.0)
		var ffc_u: float = fposmod(time_alive / 2.6
			+ (float(ffc_i) / 9.0) * 0.85, 1.0)
		var ffc_glow: float = sin(PI * ffc_u / 0.34) \
			if ffc_u < 0.34 else 0.0
		if ffc_glow > 0.03:
			c.draw_circle(ffc_fp, 18.0 + ffc_glow * 18.0,
				Color(1.0, 0.88, 0.38, 0.24 * ffc_glow))
			c.draw_circle(ffc_fp, 10.0 + ffc_glow * 8.0,
				Color(1.0, 0.90, 0.45, 0.42 * ffc_glow))
		var ffc_flap: float = 0.55 + 0.45 \
			* sin(time_alive * 30.0 + float(ffc_i) * 2.4)
		c.draw_circle(ffc_fp + Vector2(-11, -11),
			10.0 * ffc_flap + 4.0,
			Color(0.85, 0.93, 1.0, 0.55))
		c.draw_circle(ffc_fp + Vector2(11, -11),
			10.0 * ffc_flap + 4.0,
			Color(0.85, 0.93, 1.0, 0.45))
		var ffc_body := PackedVector2Array()
		for ffc_b in 24:
			var ffc_ba: float = float(ffc_b) / 24.0 * TAU
			ffc_body.append(ffc_fp + Vector2(
				cos(ffc_ba) * 11.0, sin(ffc_ba) * 15.0))
		c.draw_polygon(ffc_body,
			PackedColorArray([Color(0.16, 0.13, 0.10)]))
		c.draw_circle(ffc_fp + Vector2(0, -13), 7.0,
			Color(0.16, 0.13, 0.10))
		if ffc_glow > 0.03:
			c.draw_circle(ffc_fp + Vector2(0, 8), 8.0,
				Color(1.0, 0.88, 0.36))
			c.draw_circle(ffc_fp + Vector2(0, 8), 4.0,
				Color(1.0, 0.98, 0.85))
		else:
			c.draw_circle(ffc_fp + Vector2(0, 8), 7.0,
				Color(0.30, 0.28, 0.20))
			c.draw_arc(ffc_fp, 19.0, 0, TAU, 24,
				Color(0.75, 0.85, 0.95, 0.30), 2.5, true)
	# catch jar, glowing with caught fireflies
	var ffc_jar := Rect2(center + Vector2(118, 34),
		Vector2(64, 84))
	c.draw_circle(ffc_jar.get_center(), 58.0,
		Color(1.0, 0.88, 0.40, 0.14))
	rrect(c, ffc_jar, 16, Color(0.75, 0.90, 1.0, 0.16),
		Color(0.85, 0.94, 1.0, 0.80), 3)
	rrect(c, Rect2(ffc_jar.position + Vector2(-3, -16),
		Vector2(70, 20)), 8, Color(0.55, 0.36, 0.18),
		Color(0.35, 0.22, 0.10), 3)
	for ffc_j in 8:
		var ffc_jx: float = 15.0 + float(ffc_j % 3) * 17.0
		var ffc_jy: float = 66.0 - float(ffc_j / 3) * 20.0
		var ffc_tw: float = 0.6 + 0.4 * sin(
			time_alive * 4.0 + float(ffc_j) * 1.7)
		c.draw_circle(ffc_jar.position
			+ Vector2(ffc_jx, ffc_jy), 6.0,
			Color(1.0, 0.88, 0.40, 0.55 + 0.45 * ffc_tw))
	c.draw_circle(center + Vector2(-150, 118), 7, accent())
	rrect(c, ffc_panel, 30, Color(0, 0, 0, 0),
		Color(0.10, 0.30, 0.24), 8)
