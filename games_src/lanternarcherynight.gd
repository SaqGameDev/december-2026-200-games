# Lantern Archery Night — archery in the dark. The lanterns ahead are
# unlit and hidden: only the nearest one shows as a faint glimmer. Shoot
# it to light it — its glow reveals the garden around it and the sparkle
# trail to the next hidden lantern. Chain lights without a miss for
# growing bonuses; arrows are limited and the night wind pushes shots.
extends "res://scripts/core.gd"

var lanterns: Array = []       # {p: Vector2, phase: float, lit: bool}
var lit_count: int = 0
var arrows_left: int = 9
var wind: float = 0.0          # px/s^2 sideways accel, re-rolled per shot
var arrow: Dictionary = {}     # flying {p, v}
var aiming: bool = false
var aim_from := Vector2.ZERO
var aim_to := Vector2.ZERO
var chain: int = 0
var best_chain: int = 0
var clock: float = 0.0         # own clock: sway/pulse freeze on pause
var end_t: float = -1.0
var end_win: bool = false
var msg: String = ""
var msg_t: float = 0.0
var stars: Array = []          # {p, r, ph}
var blooms: Array = []         # garden details only visible inside light

const GRAV := 620.0
const LIGHT_R := 172.0

func game_config() -> Dictionary:
	return {
		"title": "Lantern Archery Night",
		"subtitle": "Light the dark, one arrow at a time.",
		"howto": "Drag back from the bow to aim, then release to loose the arrow. Gravity pulls it down and the night wind pushes it sideways — check the flag.\n\nThe garden is dark and every lantern is unlit. Only the nearest lantern glimmers faintly. Hit it to light it: its glow reveals the garden around it and a sparkle trail to the next hidden lantern.\n\nLight them all before your arrows run out. Consecutive lights without a miss build a chain bonus, and centre hits pay extra. Later nights hide more lanterns in stronger wind.",
		"hint": "Drag back, release to shoot",
		"motif": "lanternnight",
		"has_levels": true,
		"bg_top": Color(0.03, 0.04, 0.13), "bg_bot": Color(0.08, 0.10, 0.24),
		"accent": Color(1.0, 0.65, 0.24), "accent2": Color(0.45, 0.85, 0.95),
		"panel": Color(0.10, 0.10, 0.26, 0.95),
	}

func _bow() -> Vector2:
	return Vector2(190.0, H() - 228.0)

func _hit_r() -> float:
	return 47.0 - minf(float(level), 6.0) * 1.6

func reset_game() -> void:
	lanterns.clear()
	stars.clear()
	blooms.clear()
	arrow.clear()
	aiming = false
	lit_count = 0
	chain = 0
	best_chain = 0
	clock = 0.0
	end_t = -1.0
	msg = ""
	msg_t = 0.0
	var count: int = mini(4 + level, 10)
	arrows_left = count + 4
	var r := RandomNumberGenerator.new()
	r.seed = 9900 + level * 771
	for i in count:
		var fx: float = float(i) / float(maxi(count - 1, 1))
		var x: float = lerpf(450.0, W() - 130.0, fx) + r.randf_range(-26.0, 26.0)
		var y: float = H() * 0.493 + sin(fx * PI * (1.6 + float(level % 3) * 0.5)) \
			* H() * 0.146 + r.randf_range(-58.0, 58.0)
		lanterns.append({"p": Vector2(x, clampf(y, H() * 0.27, H() * 0.71)),
			"phase": r.randf() * TAU, "lit": false})
	for i in 90:
		stars.append({"p": Vector2(r.randf_range(0.0, W()), r.randf_range(24.0, H() * 0.60)),
			"r": r.randf_range(1.2, 3.0), "ph": r.randf() * TAU})
	for i in 70:
		blooms.append({"p": Vector2(r.randf_range(300.0, W() - 30.0),
			r.randf_range(H() - 150.0, H() - 34.0)),
			"c": [Color(1.0, 0.55, 0.70), Color(1.0, 0.85, 0.40),
				Color(0.75, 0.65, 1.0), Color(1.0, 1.0, 1.0)][i % 4],
			"ph": r.randf() * TAU})
	_roll_wind(r)

func _roll_wind(r: RandomNumberGenerator = null) -> void:
	var rr: RandomNumberGenerator = rng if r == null else r
	# Patch 10: cap wind growth at L8 — count/hit-radius cap by L6, and
	# uncapped wind (359 px/s^2 at L25) made even the search bot score 0.
	var mag: float = (34.0 + float(mini(level, 8)) * 13.0) * rr.randf_range(0.45, 1.0)
	wind = mag if rr.randf() < 0.5 else -mag

func _lantern_pos(i: int) -> Vector2:
	var l: Dictionary = lanterns[i]
	var p: Vector2 = l["p"]
	return p + Vector2(sin(clock * 1.15 + float(l["phase"])) * 6.0,
		cos(clock * 0.9 + float(l["phase"])) * 3.5)

func press(pos: Vector2) -> void:
	if not arrow.is_empty() or arrows_left <= 0 or end_t >= 0.0:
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
	if pull.length() < 26.0:
		return
	var power := clampf(pull.length() * 5.4, 260.0, 1500.0)
	var dirv := pull.normalized()
	if dirv.x < 0.15:
		dirv.x = 0.15
		dirv = dirv.normalized()
	arrow = {"p": _bow() + Vector2(6, -52) + dirv * 40.0, "v": dirv * power}
	arrows_left -= 1
	sfx("shoot", 0.8)

func tick_game(delta: float) -> void:
	clock += delta
	msg_t = maxf(0.0, msg_t - delta)
	if end_t >= 0.0:
		end_t -= delta
		if end_t < 0.0:
			if end_win:
				game_over(true, "Night %d lit: %d lanterns, best chain %d." \
					% [level, lit_count, best_chain])
			else:
				game_over(false, "Lit %d of %d lanterns. Best chain %d." \
					% [lit_count, lanterns.size(), best_chain])
		return
	if arrow.is_empty():
		return
	var steps := 3
	for s in steps:
		if arrow.is_empty():
			return
		var dt := delta / float(steps)
		var p: Vector2 = arrow["p"]
		var v: Vector2 = arrow["v"]
		v.y += GRAV * dt
		v.x += wind * dt
		p += v * dt
		arrow["p"] = p
		arrow["v"] = v
		if lit_count < lanterns.size():
			var tp := _lantern_pos(lit_count)
			if p.distance_to(tp) <= _hit_r():
				arrow.clear()
				_light(tp, p.distance_to(tp))
				return
		if p.y > H() - 102.0:
			arrow.clear()
			_miss("Into the dark grass…")
			return
		if p.x > W() + 50.0 or p.x < -50.0:
			arrow.clear()
			_miss("Lost in the night…")
			return

func _light(tp: Vector2, dist: float) -> void:
	lanterns[lit_count]["lit"] = true
	lit_count += 1
	chain += 1
	best_chain = maxi(best_chain, chain)
	var pts: int = 100 + 25 * (chain - 1) + (50 if dist < 17.0 else 0)
	burst(tp, Color(1.0, 0.78, 0.36), 26, 300.0)
	burst(tp, Color(1.0, 0.95, 0.75), 12, 180.0)
	sfx("success", 0.95 + float(mini(chain, 6)) * 0.07)
	buzz(30)
	if lit_count >= lanterns.size():
		var bonus: int = arrows_left * 50
		add_score(pts + bonus, tp + Vector2(0, 72), Color(1.0, 0.85, 0.42))
		msg = "✦ Every lantern lit! +%d spare arrows" % bonus
		msg_t = 2.2
		end_win = true
		end_t = 1.35
	elif arrows_left <= 0:
		add_score(pts, tp + Vector2(0, 72), Color(1.0, 0.85, 0.42))
		msg = "Lit — but the quiver is empty…"
		msg_t = 2.0
		end_win = false
		end_t = 1.2
	else:
		add_score(pts, tp + Vector2(0, 72), Color(1.0, 0.85, 0.42))
		msg = ("◎ Centre hit! Chain %d" if dist < 17.0 \
			else "✦ Lit! Chain %d — next revealed") % chain
		msg_t = 1.9
		_roll_wind()

func _miss(text: String) -> void:
	chain = 0
	msg = text
	msg_t = 1.7
	sfx("fail", 1.1)
	if arrows_left <= 0:
		end_win = false
		end_t = 1.15
	else:
		_roll_wind()

func hud_text() -> String:
	return "Night %d • %d/%d" % [level, lit_count, lanterns.size()]

func _in_light(p: Vector2) -> float:
	# 0..1 brightness from the archer's lamp and every lit lantern
	var b := 0.0
	var lamp := Vector2(118.0, H() - 128.0)
	b = maxf(b, clampf(1.0 - p.distance_to(lamp) / 210.0, 0.0, 1.0))
	for i in lanterns.size():
		if bool(lanterns[i]["lit"]):
			b = maxf(b, clampf(1.0 - p.distance_to(_lantern_pos(i)) / LIGHT_R, 0.0, 1.0))
	return b

func _draw_arrow(c: Control, p: Vector2, angle: float, colr: Color) -> void:
	var d := Vector2(cos(angle), sin(angle))
	var n := d.rotated(PI / 2.0)
	c.draw_line(p - d * 44, p + d * 30, Color(0.62, 0.44, 0.26), 5.0, true)
	c.draw_polygon(PackedVector2Array([p + d * 44, p + d * 26 + n * 7, p + d * 26 - n * 7]),
		PackedColorArray([Color(0.88, 0.90, 0.95)]))
	c.draw_polygon(PackedVector2Array([p - d * 44, p - d * 28 + n * 13, p - d * 20]),
		PackedColorArray([colr]))
	c.draw_polygon(PackedVector2Array([p - d * 44, p - d * 28 - n * 13, p - d * 20]),
		PackedColorArray([colr.lightened(0.3)]))

func _draw_lantern(c: Control, p: Vector2, lit: bool, faint: float) -> void:
	# hanging paper lantern: cap, ribbed body, tassel. faint 0..1 dims it
	var body := Color(1.0, 0.66, 0.26) if lit else Color(0.30, 0.34, 0.52)
	var rib := Color(0.92, 0.42, 0.16) if lit else Color(0.20, 0.23, 0.40)
	if not lit:
		body.a = 0.35 + faint * 0.55
		rib.a = body.a
	var pts := PackedVector2Array()
	for k in 28:
		var a: float = float(k) / 28.0 * TAU
		pts.append(p + Vector2(cos(a) * 34.0, sin(a) * 40.0))
	c.draw_polygon(pts, PackedColorArray([body]))
	for k in range(-2, 3):
		var fx: float = float(k) * 13.0
		var hh: float = 40.0 * sqrt(maxf(0.05, 1.0 - (fx / 34.0) * (fx / 34.0)))
		c.draw_arc(p + Vector2(fx, 0), hh, -PI / 2.0, PI / 2.0, 14, rib, 2.5, true)
		c.draw_arc(p + Vector2(fx, 0), hh, PI / 2.0, PI * 1.5, 14, rib, 2.5, true)
	c.draw_line(p + Vector2(-34, 0), p + Vector2(34, 0), rib, 2.5, true)
	var cap := Color(0.45, 0.26, 0.14) if lit else Color(0.16, 0.17, 0.30, body.a)
	rrect(c, Rect2(p + Vector2(-17, -50), Vector2(34, 12)), 4, cap)
	rrect(c, Rect2(p + Vector2(-17, 38), Vector2(34, 12)), 4, cap)
	c.draw_line(p + Vector2(0, 50), p + Vector2(0, 72),
		Color(0.92, 0.36, 0.30) if lit else Color(0.35, 0.30, 0.45, body.a), 5.0, true)
	c.draw_circle(p + Vector2(0, 76), 5.0,
		Color(1.0, 0.72, 0.30) if lit else Color(0.35, 0.30, 0.45, body.a))
	if lit:
		var fl := 1.0 + sin(clock * 9.0 + p.x * 0.05) * 0.12
		c.draw_circle(p, 17.0 * fl, Color(1.0, 0.88, 0.50, 0.95))
		c.draw_circle(p + Vector2(0, 3), 9.0 * fl, Color(1.0, 0.97, 0.82))

func draw_game(c: Control) -> void:
	# stars + crescent moon
	for st in stars:
		var tw: float = 0.35 + 0.65 * (0.5 + 0.5 * sin(clock * 2.0 + float(st["ph"])))
		c.draw_circle(st["p"], float(st["r"]), Color(1, 1, 1, tw * 0.85))
	var moon := Vector2(W() - 150.0, 118.0)
	c.draw_circle(moon, 74.0, Color(0.95, 0.92, 0.78, 0.10))
	c.draw_circle(moon, 46.0, Color(0.96, 0.93, 0.80))
	c.draw_circle(moon + Vector2(24, -12), 40.0, bg_top().lerp(bg_bot(), 0.25))
	# far hills + pine silhouettes
	var hill := PackedVector2Array()
	for x in range(0, int(W()) + 60, 60):
		hill.append(Vector2(x, H() - 196.0 + sin(x * 0.005 + 1.4) * 30.0))
	hill.append(Vector2(W(), H()))
	hill.append(Vector2(0, H()))
	c.draw_polygon(hill, PackedColorArray([Color(0.05, 0.08, 0.18)]))
	for i in 9:
		var tx: float = 330.0 + float(i) * 112.0
		var th: float = 120.0 + float((i * 53) % 70)
		var base := Vector2(tx, H() - 118.0)
		c.draw_rect(Rect2(base + Vector2(-6, -26), Vector2(12, 30)), Color(0.04, 0.05, 0.12))
		for tier in 3:
			var tw2: float = 52.0 - float(tier) * 13.0
			var ty: float = base.y - 20.0 - float(tier) * th * 0.30
			c.draw_polygon(PackedVector2Array([base + Vector2(-tw2, ty - base.y),
				base + Vector2(tw2, ty - base.y), base + Vector2(0, ty - base.y - th * 0.42)]),
				PackedColorArray([Color(0.04, 0.10, 0.14)]))
	c.draw_rect(Rect2(0, H() - 118, W(), 118), Color(0.05, 0.12, 0.12))
	c.draw_rect(Rect2(0, H() - 118, W(), 7), Color(0.10, 0.22, 0.18))
	# light pools under lit lanterns
	for i in lanterns.size():
		if bool(lanterns[i]["lit"]):
			var p := _lantern_pos(i)
			c.draw_circle(p, LIGHT_R, Color(1.0, 0.72, 0.30, 0.07))
			c.draw_circle(p, LIGHT_R * 0.66, Color(1.0, 0.76, 0.36, 0.09))
			c.draw_circle(p, LIGHT_R * 0.40, Color(1.0, 0.82, 0.44, 0.11))
			var pool := PackedVector2Array()
			for k in 24:
				var a: float = float(k) / 24.0 * TAU
				pool.append(Vector2(p.x, H() - 96.0) + Vector2(cos(a) * 118.0, sin(a) * 20.0))
			c.draw_polygon(pool, PackedColorArray([Color(1.0, 0.74, 0.34, 0.16)]))
	# garden blooms: only where light reaches
	for bl in blooms:
		var b := _in_light(bl["p"])
		if b <= 0.04:
			continue
		var bp: Vector2 = bl["p"]
		c.draw_line(bp + Vector2(0, 12), bp, Color(0.16, 0.45, 0.24, b), 3.5, true)
		var fc: Color = bl["c"]
		fc.a = b
		for k in 5:
			var a: float = float(k) / 5.0 * TAU + float(bl["ph"])
			c.draw_circle(bp + Vector2(cos(a), sin(a)) * 6.5, 5.0, fc)
		c.draw_circle(bp, 3.6, Color(1.0, 0.85, 0.35, b))
	# sparkle trail from last lit lantern (or the archer's lamp) to the next
	if lit_count < lanterns.size() and end_t < 0.0:
		var from := Vector2(118.0, H() - 150.0) if lit_count == 0 \
			else _lantern_pos(lit_count - 1)
		var to := _lantern_pos(lit_count)
		for k in range(1, 12):
			var t: float = float(k) / 12.0
			var sp: Vector2 = from.lerp(to, t) + Vector2(0, sin(t * PI) * -34.0)
			var tw: float = 0.30 + 0.55 * (0.5 + 0.5 * sin(clock * 4.0 - t * 9.0))
			c.draw_circle(sp, 3.6, Color(1.0, 0.84, 0.45, tw))
	# lanterns: lit ones bright, the next one faint, the rest hidden
	for i in lanterns.size():
		var p := _lantern_pos(i)
		if bool(lanterns[i]["lit"]):
			c.draw_line(Vector2(p.x, p.y - 118.0), p + Vector2(0, -50),
				Color(0.55, 0.42, 0.28, 0.85), 3.0, true)
			_draw_lantern(c, p, true, 1.0)
		elif i == lit_count:
			var pulse: float = 0.5 + 0.5 * sin(clock * 3.2)
			c.draw_circle(p, 66.0 + pulse * 14.0, Color(1.0, 0.76, 0.38, 0.05 + pulse * 0.05))
			c.draw_arc(p, _hit_r() + 12.0, clock * 1.4, clock * 1.4 + PI * 1.25, 26,
				Color(1.0, 0.84, 0.48, 0.35 + pulse * 0.4), 3.5, true)
			c.draw_line(Vector2(p.x, p.y - 118.0), p + Vector2(0, -50),
				Color(0.40, 0.38, 0.55, 0.35 + pulse * 0.3), 3.0, true)
			_draw_lantern(c, p, false, 0.35 + pulse * 0.65)
	# wind flag on a pole, top left clear of the HUD, with backing pill
	var flag_x := 360.0
	c.draw_line(Vector2(flag_x, 104), Vector2(flag_x, 178), Color(0.30, 0.24, 0.34), 6.0, true)
	var fw := clampf(wind * 0.55, -92.0, 92.0)
	var wave := sin(clock * 7.0) * 6.0
	c.draw_polygon(PackedVector2Array([Vector2(flag_x, 106), Vector2(flag_x + fw, 118 + wave),
		Vector2(flag_x, 138)]), PackedColorArray([accent()]))
	rrect(c, Rect2(flag_x - 118, 52, 236, 46), 23, Color(0, 0, 0, 0.45))
	dtext(c, "Wind %s %d" % ["→" if wind > 0 else "←", int(absf(wind) / 14.0)],
		Vector2(flag_x, 76), 29, Color(1.0, 0.92, 0.78))
	# archer, bow and the lamp at her feet
	var bow := _bow()
	var lamp := Vector2(118.0, H() - 128.0)
	c.draw_circle(lamp, 96.0, Color(1.0, 0.74, 0.34, 0.10))
	c.draw_circle(lamp, 58.0, Color(1.0, 0.78, 0.40, 0.12))
	rrect(c, Rect2(lamp + Vector2(-15, -24), Vector2(30, 42)), 7,
		Color(1.0, 0.82, 0.44), Color(0.32, 0.26, 0.20), 4)
	c.draw_circle(lamp + Vector2(0, -3), 8.0, Color(1.0, 0.96, 0.80))
	rrect(c, Rect2(lamp + Vector2(-17, -32), Vector2(34, 10)), 4, Color(0.32, 0.26, 0.20))
	c.draw_circle(bow + Vector2(-34, -118), 27, Color(0.98, 0.80, 0.64))
	c.draw_arc(bow + Vector2(-34, -126), 28, PI, TAU, 20, Color(0.16, 0.12, 0.24), 13.0, true)
	c.draw_line(bow + Vector2(-34, -92), bow + Vector2(-30, 6), Color(0.24, 0.30, 0.62), 26.0, true)
	c.draw_line(bow + Vector2(-30, 6), bow + Vector2(-52, 74), Color(0.16, 0.16, 0.34), 17.0, true)
	c.draw_line(bow + Vector2(-30, 6), bow + Vector2(-4, 74), Color(0.16, 0.16, 0.34), 17.0, true)
	c.draw_line(bow + Vector2(-34, -80), bow + Vector2(6, -52), Color(0.98, 0.80, 0.64), 15.0, true)
	var bow_pts := PackedVector2Array()
	for i in 17:
		var t: float = float(i) / 16.0
		var a: float = lerpf(-1.25, 1.25, t)
		bow_pts.append(bow + Vector2(cos(a) * 30.0, sin(a) * 96.0) + Vector2(0, -52))
	c.draw_polyline(bow_pts, Color(0.58, 0.38, 0.20), 8.0, true)
	var pull_back := Vector2.ZERO
	if aiming:
		pull_back = (aim_to - aim_from).limit_length(90.0)
	c.draw_line(bow_pts[0], bow + Vector2(-6, -52) + pull_back * 0.55, Color(1, 1, 1, 0.8), 2.5, true)
	c.draw_line(bow_pts[16], bow + Vector2(-6, -52) + pull_back * 0.55, Color(1, 1, 1, 0.8), 2.5, true)
	if arrow.is_empty() and arrows_left > 0 and end_t < 0.0:
		var ang := 0.0
		if aiming:
			var pull := aim_from - aim_to
			if pull.length() > 8.0:
				ang = pull.angle()
		_draw_arrow(c, bow + Vector2(6, -52) + pull_back * 0.4, ang, accent())
	if aiming:
		var pull := aim_from - aim_to
		var power := clampf(pull.length() * 5.4, 260.0, 1500.0)
		var dirv := pull.normalized()
		var p: Vector2 = bow + Vector2(6, -52) + dirv * 40.0
		var v: Vector2 = dirv * power
		for i in 15:
			var dt := 0.055
			v.y += GRAV * dt
			v.x += wind * dt
			p += v * dt
			c.draw_circle(p, 5.5 - float(i) * 0.24, Color(1.0, 0.90, 0.62, 0.80 - float(i) * 0.05))
		rrect(c, Rect2(bow.x - 90, bow.y + 92, 200, 22), 11, Color(0, 0, 0, 0.5))
		rrect(c, Rect2(bow.x - 86, bow.y + 96, 192.0 * power / 1500.0, 14), 7, accent())
	if not arrow.is_empty():
		var v: Vector2 = arrow["v"]
		_draw_arrow(c, arrow["p"], v.angle(), accent())
		c.draw_circle(arrow["p"], 20.0, Color(1.0, 0.80, 0.42, 0.14))
	if msg_t > 0.0 and msg != "":
		rrect(c, Rect2(W() / 2 - 330, 150, 660, 60), 30, Color(0, 0, 0, 0.52))
		dtext(c, msg, Vector2(W() / 2, 181), 34, Color(1.0, 0.93, 0.78))
	# arrows remaining icons
	for i in arrows_left:
		_draw_arrow(c, Vector2(66.0 + float(i) * 40.0, H() - 46.0), -0.5, accent2())

func selftest_step(_i: int) -> void:
	if not arrow.is_empty() or aiming or end_t >= 0.0:
		return
	if lit_count >= lanterns.size() or arrows_left <= 0:
		return
	# physics-sim bot: search angle/power, keep the shot whose flight
	# passes closest to the next (faint) lantern under gravity + wind
	var target := _lantern_pos(lit_count)
	var bow := _bow()
	var best_pull := Vector2(190, -60)
	var best_err := 1e12
	var ang := -0.95
	while ang <= 0.36:
		var power := 520.0
		while power <= 1420.0:
			var dirv := Vector2(cos(ang), sin(ang))
			var p: Vector2 = bow + Vector2(6, -52) + dirv * 40.0
			var v: Vector2 = dirv * power
			var err := 1e12
			for step in 110:
				var dt := 1.0 / 60.0
				v.y += GRAV * dt
				v.x += wind * dt
				p += v * dt
				err = minf(err, p.distance_to(target))
				if p.y > H() - 100.0 or p.x > W() + 40.0:
					break
			if err < best_err:
				best_err = err
				best_pull = dirv * (power / 5.4)
			power += 40.0
		ang += 0.025
	press(bow)
	drag(bow - best_pull, Vector2.ZERO)
	release(bow - best_pull)

# Menu motif (extracted verbatim from core draw_menu_art, "lanternnight" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	# night garden: one lit lantern, the next faint, a third
	# still hidden; sparkle trail, crescent moon, bow below
	var la_lit := center + Vector2(-78, -14)
	c.draw_circle(la_lit, 124.0, Color(1.0, 0.72, 0.30, 0.10))
	c.draw_circle(la_lit, 86.0, Color(1.0, 0.76, 0.36, 0.13))
	c.draw_circle(la_lit, 54.0, Color(1.0, 0.82, 0.44, 0.16))
	# stars
	for la_k in 16:
		var la_sx: float = -158.0 + float((la_k * 67) % 316)
		var la_sy: float = -132.0 + float((la_k * 41) % 150)
		var la_tw: float = 0.35 + 0.6 * (0.5 + 0.5 * sin(time_alive * 2.4 + float(la_k) * 1.7))
		c.draw_circle(center + Vector2(la_sx, la_sy), 2.4, Color(1, 1, 1, la_tw))
	# crescent moon
	var la_moon := center + Vector2(124, -104)
	c.draw_circle(la_moon, 44.0, Color(0.96, 0.93, 0.80, 0.14))
	c.draw_circle(la_moon, 30.0, Color(0.96, 0.93, 0.80)); c.draw_circle(la_moon + Vector2(15, -8), 26.0, Color(0.05, 0.07, 0.20))
	# hill + pine silhouettes
	var la_hill := PackedVector2Array()
	for la_k in 9:
		la_hill.append(center + Vector2(-168.0 + float(la_k) * 42.0,
			96.0 + sin(float(la_k) * 1.15) * 13.0))
	la_hill.append(center + Vector2(168, 150)); la_hill.append(center + Vector2(-168, 150))
	c.draw_polygon(la_hill, PackedColorArray([Color(0.05, 0.11, 0.13)]))
	for la_k in 4:
		var la_tx: float = -118.0 + float(la_k) * 82.0
		var la_th: float = 62.0 + float((la_k * 29) % 34)
		for la_tier in 3:
			var la_tw2: float = 30.0 - float(la_tier) * 8.0
			var la_ty: float = 104.0 - float(la_tier) * la_th * 0.30
			c.draw_polygon(PackedVector2Array([
				center + Vector2(la_tx - la_tw2, la_ty),
				center + Vector2(la_tx + la_tw2, la_ty),
				center + Vector2(la_tx, la_ty - la_th * 0.44)]),
				PackedColorArray([Color(0.04, 0.13, 0.15)]))
	# blooms that only show inside the lit lantern's glow
	for la_k in 9:
		var la_bx: float = -150.0 + float((la_k * 37) % 150)
		var la_by: float = 108.0 + float((la_k * 23) % 30)
		var la_bc: Color = [Color(1.0, 0.55, 0.70), Color(1.0, 0.85, 0.40),
			Color(0.75, 0.65, 1.0)][la_k % 3]
		c.draw_circle(center + Vector2(la_bx, la_by), 4.5, la_bc); c.draw_circle(center + Vector2(la_bx, la_by), 2.0, Color(1.0, 0.92, 0.60))
	# sagging string the lanterns hang from
	var la_string := PackedVector2Array()
	for la_k in 17:
		var la_t: float = float(la_k) / 16.0
		la_string.append(center + Vector2(lerpf(-166.0, 166.0, la_t),
			-88.0 + sin(la_t * PI * 3.0) * 13.0))
	c.draw_polyline(la_string, Color(0.45, 0.40, 0.55, 0.75), 3.0, true)
	# sparkle trail from the lit lantern to the faint next one
	for la_k in range(1, 8):
		var la_t2: float = float(la_k) / 8.0
		var la_sp: Vector2 = la_lit.lerp(center + Vector2(30, -42), la_t2) \
			+ Vector2(0, sin(la_t2 * PI) * -22.0)
		var la_pulse: float = 0.35 + 0.55 * (0.5 + 0.5 * sin(time_alive * 4.0 - la_t2 * 9.0))
		c.draw_circle(la_sp, 3.4, Color(1.0, 0.84, 0.45, la_pulse))
	# lanterns: lit, faint next, hidden third
	var la_lamps: Array = [[Vector2(-78, -14), 1.0, 1.0],
		[Vector2(30, -42), 0.82, 0.42], [Vector2(120, -20), 0.66, 0.10]]
	for la_lamp in la_lamps:
		var la_p: Vector2 = center + (la_lamp[0] as Vector2)
		var la_sc: float = float(la_lamp[1])
		var la_on: float = float(la_lamp[2])
		la_p.y += sin(time_alive * 1.3 + (la_lamp[0] as Vector2).x * 0.03) * 3.5
		c.draw_line(Vector2(la_p.x, la_p.y - 74.0 * la_sc), la_p + Vector2(0, -48) * la_sc,
			Color(0.50, 0.45, 0.60, 0.25 + la_on * 0.6), 3.0, true)
		var la_body: Color = Color(0.16, 0.19, 0.38).lerp(Color(1.0, 0.66, 0.26), la_on)
		la_body.a = 0.30 + la_on * 0.70
		var la_pts := PackedVector2Array()
		for la_k in 28:
			var la_a: float = float(la_k) / 28.0 * TAU
			la_pts.append(la_p + Vector2(cos(la_a) * 34.0, sin(la_a) * 40.0) * la_sc)
		c.draw_polygon(la_pts, PackedColorArray([la_body]))
		var la_rib: Color = Color(0.10, 0.12, 0.26).lerp(Color(0.92, 0.42, 0.16), la_on)
		la_rib.a = la_body.a
		for la_k in range(-2, 3):
			var la_fx: float = float(la_k) * 13.0 * la_sc
			var la_hh: float = 40.0 * la_sc * sqrt(maxf(0.05,
				1.0 - pow(la_fx / (34.0 * la_sc), 2.0)))
			c.draw_arc(la_p + Vector2(la_fx, 0), la_hh, -PI / 2.0, PI / 2.0, 14, la_rib, 2.5, true)
			c.draw_arc(la_p + Vector2(la_fx, 0), la_hh, PI / 2.0, PI * 1.5, 14, la_rib, 2.5, true)
		var la_cap := Color(0.14, 0.15, 0.28, la_body.a).lerp(
			Color(0.45, 0.26, 0.14), la_on)
		rrect(c, Rect2(la_p + Vector2(-17, -50) * la_sc, Vector2(34, 12) * la_sc), 4, la_cap)
		rrect(c, Rect2(la_p + Vector2(-17, 38) * la_sc, Vector2(34, 12) * la_sc), 4, la_cap)
		c.draw_line(la_p + Vector2(0, 50) * la_sc, la_p + Vector2(0, 72) * la_sc,
			Color(0.92, 0.36, 0.30, la_body.a), 5.0, true)
		c.draw_circle(la_p + Vector2(0, 77) * la_sc, 5.0 * la_sc,
			Color(1.0, 0.72, 0.30, la_body.a))
		if la_on > 0.9:
			var la_fl: float = 1.0 + sin(time_alive * 9.0) * 0.12
			c.draw_circle(la_p, 17.0 * la_fl, Color(1.0, 0.88, 0.50, 0.95))
			c.draw_circle(la_p + Vector2(0, 3), 9.0 * la_fl, Color(1.0, 0.97, 0.82))
	# bow + nocked arrow, lower left, aimed at the lit lantern
	var la_bow := center + Vector2(-118, 58)
	var la_bow_pts := PackedVector2Array()
	for la_k in 17:
		var la_t3: float = float(la_k) / 16.0
		var la_a2: float = lerpf(-1.25, 1.25, la_t3)
		la_bow_pts.append(la_bow + Vector2(cos(la_a2) * 26.0, sin(la_a2) * 82.0))
	c.draw_polyline(la_bow_pts, Color(0.62, 0.42, 0.22), 8.0, true)
	c.draw_line(la_bow_pts[0], la_bow + Vector2(-24, 0), Color(1, 1, 1, 0.8), 2.5, true); c.draw_line(la_bow_pts[16], la_bow + Vector2(-24, 0), Color(1, 1, 1, 0.8), 2.5, true)
	var la_aim: Vector2 = (la_lit - la_bow).normalized()
	var la_tail: Vector2 = la_bow - la_aim * 30.0
	var la_tip: Vector2 = la_bow + la_aim * 74.0
	var la_n: Vector2 = la_aim.rotated(PI / 2.0)
	c.draw_line(la_tail, la_tip, Color(0.72, 0.52, 0.30), 5.0, true)
	c.draw_polygon(PackedVector2Array([la_tip + la_aim * 16.0,
		la_tip + la_n * 7.0, la_tip - la_n * 7.0]),
		PackedColorArray([Color(0.88, 0.90, 0.95)]))
	c.draw_polygon(PackedVector2Array([la_tail, la_tail + la_aim * 18.0 + la_n * 13.0,
		la_tail + la_aim * 24.0]), PackedColorArray([accent()]))
	c.draw_polygon(PackedVector2Array([la_tail, la_tail + la_aim * 18.0 - la_n * 13.0,
		la_tail + la_aim * 24.0]), PackedColorArray([accent().lightened(0.3)]))
