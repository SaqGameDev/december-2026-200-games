# Balloon Archery Fair — pop fairground balloons in the shown colour order.
# Correct pops inflate the score multiplier; a wrong colour deflates it to
# x1 and costs 3 seconds. Golden balloons are free bonuses. Reach the pop
# quota before your arrows or the clock run out.
extends "res://scripts/core.gd"

const COL_NAMES: Array[String] = ["RED", "BLUE", "GREEN", "YELLOW", "PURPLE", "ORANGE"]
const COL_VALS: Array[Color] = [
	Color(0.93, 0.25, 0.30), Color(0.20, 0.55, 0.95), Color(0.25, 0.80, 0.40),
	Color(1.00, 0.80, 0.20), Color(0.62, 0.35, 0.95), Color(1.00, 0.55, 0.20),
]
const GOLD := Color(1.0, 0.82, 0.25)
const BOOTH := Rect2(400, 148, 844, 502)  # balloon play area inside the booth

var balloons: Array = []       # {p, v, ci, r, phase, golden}
var queue: Array[int] = []     # next colours to pop, front first
var arrows_left: int = 18
var time_left: float = 75.0
var quota: int = 10
var popped: int = 0
var streak: int = 0
var mult: int = 1
var n_colors: int = 4
var wind: float = 0.0          # px/s^2 sideways accel on arrows
var arrow: Dictionary = {}     # flying {p, v}
var aiming: bool = false
var aim_from := Vector2.ZERO
var aim_to := Vector2.ZERO
var golden_timer: float = 9.0
var msg: String = ""
var msg_t: float = 0.0
var msg_col := Color(1, 0.95, 0.8)

func game_config() -> Dictionary:
	return {
		"title": "Balloon Archery Fair",
		"subtitle": "Pop them in colour order. Don't deflate!",
		"howto": "Press anywhere, drag back (down-left) to aim — follow the dotted arc — then release to loose an arrow.\n\nThe board shows the next three balloon colours. Pop them in that order: each correct pop builds your streak and inflates the score multiplier up to x5.\n\nPop the wrong colour and the multiplier deflates straight back to x1 — and you lose 3 seconds. Golden balloons are always safe: bonus points, +4 seconds and +1 arrow.\n\nReach the pop quota before your arrows or the clock run out. Later rounds add colours, faster balloons and a swaying breeze.",
		"hint": "Drag back, release to shoot — pop POP NEXT first!",
		"motif": "balloonfair",
		"has_levels": true,
		"bg_top": Color(0.16, 0.10, 0.38), "bg_bot": Color(0.07, 0.42, 0.45),
		"accent": Color(1.0, 0.79, 0.24), "accent2": Color(1.0, 0.36, 0.56),
		"panel": Color(0.20, 0.12, 0.38, 0.94),
	}

func _oy() -> float:
	# extra height on taller-than-16:9 screens shifts the booth down so it
	# stays aligned with the archer (stretch aspect is "expand")
	return maxf(0.0, (H() - 720.0) * 0.5)

func _booth() -> Rect2:
	return Rect2(BOOTH.position + Vector2(0, _oy()), BOOTH.size)

func _bow() -> Vector2:
	return Vector2(185.0, H() - 205.0)

func reset_game() -> void:
	n_colors = clampi(3 + level, 4, 6)
	quota = mini(8 + level, 14)
	arrows_left = quota + 11
	time_left = 72.0 + quota * 1.5
	popped = 0
	streak = 0
	mult = 1
	balloons.clear()
	arrow.clear()
	aiming = false
	msg = ""
	golden_timer = rng.randf_range(8.0, 12.0)
	wind = rng.randf_range(-1.0, 1.0) * minf(30.0 + level * 14.0, 150.0)
	# opening wall of balloons: every colour present at least twice
	var opening := 11 + mini(level, 3)
	for i in opening:
		_spawn_balloon(i % n_colors if i < n_colors * 2 else -1, false, true)
	queue.clear()
	for i in 3:
		queue.append(rng.randi_range(0, n_colors - 1))
	_ensure_needed()

func _spawn_balloon(force_ci: int, golden: bool, anywhere: bool = false) -> void:
	var speed := (26.0 + mini(level, 12) * 7.0) * rng.randf_range(0.7, 1.3)  # cap balloon drift growth at L12 (Pass 10)
	var ang := rng.randf_range(-0.5, 0.5) + (0.0 if rng.randf() < 0.5 else PI)
	var p := Vector2(
		rng.randf_range(BOOTH.position.x + 80, BOOTH.position.x + BOOTH.size.x - 70),
		rng.randf_range(255, 535) + _oy() if anywhere else rng.randf_range(470, 550) + _oy())
	if golden:
		p = Vector2(BOOTH.position.x + 60, rng.randf_range(260, 420) + _oy())
		speed = 120.0 + mini(level, 12) * 8.0  # cap golden balloon speed growth at L12 (Pass 10)
		ang = rng.randf_range(-0.25, 0.25)
	balloons.append({
		"p": p,
		"v": Vector2(cos(ang), sin(ang) * 0.45 - 0.22) * speed,
		"ci": force_ci if force_ci >= 0 else rng.randi_range(0, n_colors - 1),
		"r": 30.0 if golden else rng.randf_range(34.0, 43.0),
		"phase": rng.randf() * TAU,
		"golden": golden,
	})

func _count_colour(ci: int) -> int:
	var n := 0
	for b in balloons:
		if not bool(b["golden"]) and int(b["ci"]) == ci:
			n += 1
	return n

func _ensure_needed() -> void:
	# the next colour must always be poppable
	if queue.is_empty() or _count_colour(queue[0]) >= 1:
		return
	for b in balloons:
		if not bool(b["golden"]):
			b["ci"] = queue[0]
			return
	_spawn_balloon(queue[0], false, true)

func press(pos: Vector2) -> void:
	if not arrow.is_empty() or arrows_left <= 0:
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
	var power := clampf(pull.length() * 5.6, 300.0, 1550.0)
	var dirv := pull.normalized()
	if dirv.x < 0.15:
		dirv.x = 0.15
		dirv = dirv.normalized()
	arrow = {"p": _bow() + Vector2(6, -52) + dirv * 40.0, "v": dirv * power}
	arrows_left -= 1
	sfx("shoot", 0.9)

func tick_game(delta: float) -> void:
	msg_t = maxf(0.0, msg_t - delta)
	time_left = maxf(0.0, time_left - delta)
	# balloons drift, rise gently and bounce inside the booth
	var sway := 10.0 + minf(level * 2.5, 22.0)
	for b in balloons:
		var p: Vector2 = b["p"]
		var v: Vector2 = b["v"]
		if not bool(b["golden"]):
			v.y = move_toward(v.y, -15.0, 11.0 * delta)  # gentle buoyancy
		p += v * delta
		p.x += sin(time_alive * 1.7 + float(b["phase"])) * sway * delta
		var r := float(b["r"])
		if p.x < BOOTH.position.x + 55 + r * 0.4:
			p.x = BOOTH.position.x + 55 + r * 0.4
			v.x = absf(v.x)
		if p.x > BOOTH.position.x + BOOTH.size.x - 35 - r * 0.4:
			p.x = BOOTH.position.x + BOOTH.size.x - 35 - r * 0.4
			v.x = -absf(v.x)
		if p.y < 238 + _oy() + r * 0.5:
			p.y = 238 + _oy() + r * 0.5
			v.y = absf(v.y) * 0.8
		if p.y > 522 + _oy():
			p.y = 522 + _oy()
			v.y = -absf(v.y) - 6.0
		b["p"] = p
		b["v"] = v
	# golden bonus balloon drifts through now and then
	golden_timer -= delta
	if golden_timer <= 0.0:
		golden_timer = rng.randf_range(11.0, 16.0)
		var has_gold := false
		for b in balloons:
			if bool(b["golden"]):
				has_gold = true
		if not has_gold:
			_spawn_balloon(-1, true)
	if not arrow.is_empty():
		_step_arrow(delta)
	elif time_left <= 0.0:
		_finish(false, "Time! Popped %d of %d in order." % [popped, quota])
	elif arrows_left <= 0:
		_finish(false, "Out of arrows at %d of %d pops." % [popped, quota])

func _step_arrow(delta: float) -> void:
	var p: Vector2 = arrow["p"]
	var v: Vector2 = arrow["v"]
	for s in 4:
		var dt := delta / 4.0
		v.y += 620.0 * dt
		v.x += wind * dt
		p += v * dt
		# first balloon the tip touches pops
		var hit := -1
		var hit_d := 1e9
		for i in balloons.size():
			var bp: Vector2 = balloons[i]["p"]
			var d := p.distance_to(bp)
			if d < float(balloons[i]["r"]) * 0.98 and d < hit_d:
				hit = i
				hit_d = d
		if hit >= 0:
			arrow.clear()
			_pop(hit)
			return
		if p.y > H() - 66.0 or p.x > W() + 50.0 or p.y < 40.0:
			arrow.clear()
			msg = "Missed the balloons!"
			msg_col = Color(1, 0.9, 0.75)
			msg_t = 1.3
			sfx("fail", 1.25)
			return
	arrow["p"] = p
	arrow["v"] = v

func _pop(idx: int) -> void:
	var b: Dictionary = balloons[idx]
	var p: Vector2 = b["p"]
	var golden := bool(b["golden"])
	var ci := int(b["ci"])
	balloons.remove_at(idx)
	if golden:
		burst(p, GOLD, 34, 380.0)
		burst(p, Color.WHITE, 14, 260.0)
		add_score(150 * mult, p + Vector2(0, -58), GOLD)
		time_left += 4.0
		arrows_left += 1
		msg = "GOLDEN! +4s, +1 arrow"
		msg_col = GOLD
		msg_t = 1.7
		sfx("collect", 1.15)
		sfx("pop", 1.4)
		buzz(35)
	elif ci == queue[0]:
		streak += 1
		mult = mini(1 + streak / 2, 5)
		popped += 1
		var pts := 50 * mult
		burst(p, COL_VALS[ci], 30, 340.0)
		burst(p, Color.WHITE, 10, 220.0)
		add_score(pts, p + Vector2(0, -58), COL_VALS[ci].lightened(0.35))
		msg = "%s! Streak %d — multiplier x%d" % [COL_NAMES[ci], streak, mult]
		msg_col = Color(0.75, 1.0, 0.8)
		msg_t = 1.5
		sfx("pop", 0.95 + mult * 0.09)
		if mult >= 3:
			sfx("success", 0.9 + mult * 0.08)
		buzz(22)
		queue.pop_front()
		# bias the new tail colour toward balloons actually on the wall
		var tail := rng.randi_range(0, n_colors - 1)
		if _count_colour(tail) == 0 and rng.randf() < 0.75:
			tail = int(balloons[rng.randi_range(0, balloons.size() - 1)]["ci"]) if not balloons.is_empty() else tail
		queue.append(tail)
	else:
		# wrong colour: the multiplier deflates and the clock bites
		var lost := mult
		streak = 0
		mult = 1
		time_left = maxf(0.0, time_left - 3.0)
		burst(p, COL_VALS[ci].darkened(0.25), 20, 240.0)
		msg = "Wrong colour! x%d deflated to x1, -3s" % lost if lost > 1 else "Wrong colour! -3s"
		msg_col = Color(1.0, 0.62, 0.58)
		msg_t = 1.8
		sfx("pop", 0.7)
		sfx("fail", 1.05)
		do_shake(6.0)
		buzz(55)
	# replacement drifts up from the counter, favouring the needed colour
	var force := queue[0] if (not queue.is_empty() and _count_colour(queue[0]) < 2) else -1
	_spawn_balloon(force, false)
	_ensure_needed()
	if popped >= quota:
		var bonus := int(time_left) * 5 + arrows_left * 15
		if bonus > 0:
			add_score(bonus, Vector2(W() * 0.62, 300), GOLD)
		_finish(true, "Quota popped! %d in order, best streak run x%d." % [popped, mult])
	elif arrows_left <= 0:
		_finish(false, "Out of arrows at %d of %d pops." % [popped, quota])
	elif time_left <= 0.0:
		_finish(false, "Time! Popped %d of %d in order." % [popped, quota])

func _finish(win: bool, text: String) -> void:
	if state == ST_PLAYING:
		game_over(win, text)

func hud_text() -> String:
	return "Lv%d  %d/%d  x%d" % [level, popped, quota, mult]

# ---------------------------------------------------------------- drawing
func _draw_arrow(c: Control, p: Vector2, angle: float, colr: Color) -> void:
	var d := Vector2(cos(angle), sin(angle))
	var n := d.rotated(PI / 2.0)
	c.draw_line(p - d * 42, p + d * 28, Color(0.45, 0.30, 0.16), 5.0, true)
	c.draw_polygon(PackedVector2Array([p + d * 42, p + d * 24 + n * 7, p + d * 24 - n * 7]),
		PackedColorArray([Color(0.88, 0.90, 0.94)]))
	c.draw_polygon(PackedVector2Array([p - d * 42, p - d * 26 + n * 13, p - d * 18]),
		PackedColorArray([colr]))
	c.draw_polygon(PackedVector2Array([p - d * 42, p - d * 26 - n * 13, p - d * 18]),
		PackedColorArray([colr.lightened(0.3)]))

func _symbol(c: Control, ci: int, p: Vector2, s: float, colr: Color) -> void:
	match ci:
		0:
			c.draw_polygon(star_points(p, s, s * 0.48), PackedColorArray([colr]))
		1:
			c.draw_arc(p, s * 0.78, 0, TAU, 24, colr, s * 0.34, true)
		2:
			c.draw_polygon(heart_points(p, s * 1.05), PackedColorArray([colr]))
		3:
			c.draw_polygon(PackedVector2Array([p + Vector2(0, -s), p + Vector2(s * 0.72, 0),
				p + Vector2(0, s), p + Vector2(-s * 0.72, 0)]), PackedColorArray([colr]))
		4:
			c.draw_polygon(PackedVector2Array([p + Vector2(0, -s * 0.9), p + Vector2(s * 0.85, s * 0.7),
				p + Vector2(-s * 0.85, s * 0.7)]), PackedColorArray([colr]))
		_:
			for k in 3:
				var y := p.y - s * 0.55 + k * s * 0.55
				c.draw_line(Vector2(p.x - s * 0.8, y), Vector2(p.x + s * 0.8, y), colr, s * 0.3, true)

func _draw_balloon(c: Control, p: Vector2, r: float, ci: int, golden: bool, phase: float, string_len: float = 74.0) -> void:
	var colr := GOLD if golden else COL_VALS[ci]
	# string curling down to the counter
	var pts := PackedVector2Array()
	for k in 9:
		var t := float(k) / 8.0
		pts.append(p + Vector2(sin(t * 5.0 + phase) * 7.0 * t, r * 1.12 + t * string_len))
	c.draw_polyline(pts, Color(1, 1, 1, 0.55), 2.5, true)
	# body (ellipse), knot, shine, symbol
	var body := PackedVector2Array()
	for k in 26:
		var a := float(k) / 26.0 * TAU
		body.append(p + Vector2(cos(a) * r * 0.86, sin(a) * r * 1.05))
	c.draw_polygon(body, PackedColorArray([colr]))
	c.draw_arc(p, r * 0.86, 0, TAU, 26, colr.darkened(0.22), 2.5, true)
	c.draw_polygon(PackedVector2Array([p + Vector2(-7, r * 1.02), p + Vector2(7, r * 1.02),
		p + Vector2(0, r * 1.2)]), PackedColorArray([colr.darkened(0.2)]))
	c.draw_circle(p + Vector2(-r * 0.34, -r * 0.42), r * 0.2, Color(1, 1, 1, 0.75))
	_symbol(c, 0 if golden else ci, p + Vector2(0, r * 0.08), r * 0.42, Color(1, 1, 1, 0.92))
	if golden:
		var tw := 0.6 + 0.4 * sin(time_alive * 6.0 + phase)
		c.draw_polygon(star_points(p + Vector2(r * 0.8, -r * 0.85), 13.0 * tw + 5.0, 6.0),
			PackedColorArray([Color(1, 0.95, 0.6)]))

func draw_game(c: Control) -> void:
	var w := W(); var h := H()
	var oy := _oy()
	var booth := _booth()
	# distant ferris wheel silhouette, left sky
	var fw := Vector2(215, 235)
	c.draw_arc(fw, 128, 0, TAU, 44, Color(1, 1, 1, 0.20), 5.0, true)
	c.draw_arc(fw, 92, 0, TAU, 36, Color(1, 1, 1, 0.13), 3.5, true)
	for k in 8:
		var a := time_alive * 0.12 + k * TAU / 8.0
		var cab := fw + Vector2(cos(a), sin(a)) * 128.0
		c.draw_line(fw, cab, Color(1, 1, 1, 0.14), 3.0, true)
		rrect(c, Rect2(cab + Vector2(-13, -2), Vector2(26, 24)), 7,
			Color(accent() if k % 2 == 0 else accent2(), 0.5))
	c.draw_line(fw, Vector2(150, 560), Color(1, 1, 1, 0.16), 8.0, true)
	c.draw_line(fw, Vector2(285, 560), Color(1, 1, 1, 0.16), 8.0, true)
	# fairground ground
	c.draw_rect(Rect2(0, h - 78, w, 78), Color(0.13, 0.30, 0.30))
	c.draw_rect(Rect2(0, h - 78, w, 8), Color(0.20, 0.45, 0.42))
	# booth back wall with vertical stripes
	rrect(c, Rect2(booth.position + Vector2(0, 34), booth.size - Vector2(0, 34)), 14,
		Color(0.98, 0.90, 0.78), Color(0.55, 0.32, 0.20), 4)
	for i in 12:
		if i % 2 == 0:
			c.draw_rect(Rect2(booth.position.x + 8 + i * 69, booth.position.y + 40, 34, booth.size.y - 46),
				Color(0.96, 0.55, 0.50, 0.35))
	# prize shelf along the back
	rrect(c, Rect2(booth.position.x + 26, 566 + oy, booth.size.x - 52, 16), 6, Color(0.55, 0.34, 0.20))
	for i in 7:
		var px := booth.position.x + 90 + i * 112
		if i % 2 == 0:
			c.draw_polygon(star_points(Vector2(px, 540 + oy), 27, 13),
				PackedColorArray([COL_VALS[i % n_colors]]))
			c.draw_circle(Vector2(px - 8, 536 + oy), 3.5, Color(0.2, 0.14, 0.2))
			c.draw_circle(Vector2(px + 8, 536 + oy), 3.5, Color(0.2, 0.14, 0.2))
		else:
			c.draw_polygon(heart_points(Vector2(px, 540 + oy), 27),
				PackedColorArray([COL_VALS[(i + 2) % n_colors]]))
	# side posts + scalloped striped canopy
	for px in [booth.position.x - 6, booth.position.x + booth.size.x - 22]:
		rrect(c, Rect2(px, 150 + oy, 28, 500), 8, Color(0.62, 0.36, 0.22), Color(0.42, 0.24, 0.14), 3)
	for i in 14:
		var sx := booth.position.x - 14 + i * 62.0
		var scol := accent2() if i % 2 == 0 else Color(0.99, 0.96, 0.90)
		c.draw_rect(Rect2(sx, 140 + oy, 62, 44), scol)
		c.draw_circle(Vector2(sx + 31, 184 + oy), 31, scol)
	rrect(c, Rect2(booth.position.x - 14, 132 + oy, booth.size.x + 28, 16), 8, Color(0.55, 0.30, 0.18))
	# counter
	rrect(c, Rect2(booth.position.x - 18, 608 + oy, booth.size.x + 36, 44), 10,
		Color(0.66, 0.40, 0.24), Color(0.44, 0.26, 0.15), 3)
	rrect(c, Rect2(booth.position.x - 18, 608 + oy, booth.size.x + 36, 14), 7, Color(0.80, 0.52, 0.32))
	# string lights from booth to archer side
	for k in 13:
		var t := float(k) / 12.0
		var lp := Vector2(60 + t * 330.0, 108 + sin(t * PI) * 34.0)
		c.draw_circle(lp, 7, COL_VALS[k % n_colors])
		c.draw_circle(lp, 12, Color(COL_VALS[k % n_colors], 0.25))
	# balloons (needed colour gets a soft pulsing ring)
	for b in balloons:
		var p: Vector2 = b["p"]
		if not bool(b["golden"]) and not queue.is_empty() and int(b["ci"]) == queue[0]:
			var pulse := 1.0 + sin(time_alive * 4.5) * 0.07
			c.draw_arc(p, float(b["r"]) * 1.28 * pulse, 0, TAU, 36, Color(1, 1, 1, 0.55), 3.5, true)
		_draw_balloon(c, p, float(b["r"]), int(b["ci"]), bool(b["golden"]), float(b["phase"]))
	# sequence board: next three colours, first one biggest
	rrect(c, Rect2(424, 84, 330, 62), 30, Color(0.10, 0.06, 0.24, 0.88), Color(1, 1, 1, 0.35), 2)
	dtext(c, "POP", Vector2(466, 106), 26, Color(1, 0.9, 0.6))
	dtext(c, "NEXT", Vector2(466, 130), 26, Color(1, 0.9, 0.6))
	for i in queue.size():
		var mp := Vector2(548 + i * 72, 115)
		var mr := 25.0 if i == 0 else 18.0
		if i == 0:
			c.draw_arc(mp, mr + 8 + sin(time_alive * 4.5) * 2.0, 0, TAU, 30, accent(), 4.0, true)
		_draw_balloon(c, mp, mr, queue[i], false, float(i) * 1.7, 0.0)
		if i < queue.size() - 1:
			dtext(c, "›", mp + Vector2(38, 0), 34, Color(1, 1, 1, 0.8))
	# multiplier badge + streak pips
	rrect(c, Rect2(772, 84, 176, 62), 30, Color(0.10, 0.06, 0.24, 0.88), Color(1, 1, 1, 0.35), 2)
	dtext(c, "x%d" % mult, Vector2(826, 115), 44, accent() if mult > 1 else Color(1, 1, 1, 0.75))
	for i in 5:
		c.draw_circle(Vector2(884 + i * 14, 115), 5.5,
			accent() if i < mini(streak, 5) else Color(1, 1, 1, 0.25))
	# clock bar (clear of the pause button)
	rrect(c, Rect2(966, 92, 196, 46), 23, Color(0.10, 0.06, 0.24, 0.88), Color(1, 1, 1, 0.35), 2)
	var tfrac := clampf(time_left / 90.0, 0.0, 1.0)
	rrect(c, Rect2(980, 108, 118 * tfrac, 14), 7,
		Color(0.45, 0.95, 0.55) if time_left > 15.0 else Color(1.0, 0.45, 0.4))
	dtext(c, "%ds" % int(ceil(time_left)), Vector2(1132, 115), 30, Color.WHITE)
	# wind flag between archer and booth, clear of the sequence board
	var flag_p := Vector2(332, h - 196)
	c.draw_line(flag_p + Vector2(0, 86), flag_p + Vector2(0, -8), Color(0.4, 0.28, 0.18), 5.0, true)
	var fw2 := clampf(wind * 0.42, -52.0, 52.0)
	c.draw_polygon(PackedVector2Array([flag_p, flag_p + Vector2(fw2, 9 + sin(time_alive * 7.0) * 4.0),
		flag_p + Vector2(0, 20)]), PackedColorArray([accent()]))
	dtext(c, "wind", flag_p + Vector2(0, 44), 26, Color.WHITE)
	# archer + bow
	var bow := _bow()
	c.draw_circle(bow + Vector2(-30, 84), 46, Color(0, 0, 0, 0.22))
	c.draw_line(bow + Vector2(-30, 8), bow + Vector2(-54, 78), Color(0.25, 0.22, 0.45), 17.0, true)
	c.draw_line(bow + Vector2(-30, 8), bow + Vector2(-2, 78), Color(0.25, 0.22, 0.45), 17.0, true)
	c.draw_line(bow + Vector2(-34, -92), bow + Vector2(-30, 8), accent2(), 27.0, true)
	c.draw_circle(bow + Vector2(-34, -118), 27, Color(0.98, 0.80, 0.64))
	c.draw_arc(bow + Vector2(-34, -126), 28, PI, TAU, 20, Color(0.30, 0.20, 0.14), 12.0, true)
	c.draw_polygon(PackedVector2Array([bow + Vector2(-62, -132), bow + Vector2(-6, -132),
		bow + Vector2(-34, -158)]), PackedColorArray([accent()]))
	c.draw_line(bow + Vector2(-34, -80), bow + Vector2(8, -52), Color(0.98, 0.80, 0.64), 15.0, true)
	var bow_pts := PackedVector2Array()
	for i in 17:
		var t := float(i) / 16.0
		var a := lerpf(-1.25, 1.25, t)
		bow_pts.append(bow + Vector2(cos(a) * 30.0, sin(a) * 96.0) + Vector2(0, -52))
	c.draw_polyline(bow_pts, Color(0.45, 0.28, 0.14), 8.0, true)
	var pull_back := Vector2.ZERO
	if aiming:
		pull_back = (aim_to - aim_from).limit_length(90.0)
	c.draw_line(bow_pts[0], bow + Vector2(-4, -52) + pull_back * 0.55, Color(1, 1, 1, 0.85), 2.5, true)
	c.draw_line(bow_pts[16], bow + Vector2(-4, -52) + pull_back * 0.55, Color(1, 1, 1, 0.85), 2.5, true)
	if arrow.is_empty() and arrows_left > 0:
		var ang := 0.0
		if aiming:
			var pull := aim_from - aim_to
			if pull.length() > 8.0:
				ang = pull.angle()
		_draw_arrow(c, bow + Vector2(8, -52) + pull_back * 0.4, ang, accent2())
	if aiming:
		var pull := aim_from - aim_to
		if pull.length() > 16.0:
			var power := clampf(pull.length() * 5.6, 300.0, 1550.0)
			var dirv := pull.normalized()
			var p := bow + Vector2(6, -52) + dirv * 40.0
			var v := dirv * power
			for i in 24:
				var dt := 0.05
				v.y += 620.0 * dt
				v.x += wind * dt
				p += v * dt
				c.draw_circle(p, maxf(2.0, 5.5 - i * 0.16), Color(1, 1, 1, 0.78 - i * 0.028))
			rrect(c, Rect2(bow.x - 92, bow.y + 96, 204, 22), 11, Color(0, 0, 0, 0.45))
			rrect(c, Rect2(bow.x - 88, bow.y + 100, 196.0 * power / 1550.0, 14), 7, accent())
	if not arrow.is_empty():
		var av: Vector2 = arrow["v"]
		_draw_arrow(c, arrow["p"], av.angle(), accent2())
	# arrows remaining, bottom left
	for i in mini(arrows_left, 12):
		_draw_arrow(c, Vector2(56.0 + i * 30.0, h - 40.0), -0.45, accent())
	if arrows_left > 12:
		dtext(c, "+%d" % (arrows_left - 12), Vector2(56.0 + 12 * 30.0 + 24, h - 40), 28, Color.WHITE)
	if msg_t > 0.0 and msg != "":
		rrect(c, Rect2(492, 218 + oy, 660, 48), 24, Color(0, 0, 0, 0.52))
		dtext(c, msg, Vector2(822, 242 + oy), 32, msg_col)

func selftest_step(_i: int) -> void:
	if not arrow.is_empty() or aiming or queue.is_empty():
		return
	# aim at a correct-colour balloon (golden only if it is much closer)
	var bow := _bow() + Vector2(6, -52)
	var target: Dictionary = {}
	var best_td := 1e9
	for b in balloons:
		if not bool(b["golden"]) and int(b["ci"]) == queue[0]:
			var d := bow.distance_to(b["p"])
			if d < best_td:
				best_td = d
				target = b
	if target.is_empty():
		return
	# search pulls, simulating arrow flight + balloon drift
	var best_pull := Vector2(190, -30)
	var best_err := 1e12
	for ang_i in range(-34, 21):
		for pow_i in range(0, 13):
			var ang := float(ang_i) * 0.025
			var power := 650.0 + pow_i * 72.0
			var dirv := Vector2(cos(ang), sin(ang))
			var p := bow + dirv * 40.0
			var v := dirv * power
			var tp: Vector2 = target["p"]
			var tv: Vector2 = target["v"]
			var err := 1e12
			var blocked := 0.0
			for step in 150:
				var dt := 1.0 / 60.0
				v.y += 620.0 * dt
				v.x += wind * dt
				p += v * dt
				# mirror tick_game balloon motion: buoyancy + sway
				tv.y = move_toward(tv.y, -15.0, 11.0 * dt)
				tp += tv * dt
				tp.x += sin((time_alive + float(step) * dt) * 1.7
					+ float(target["phase"])) * (10.0 + minf(level * 2.5, 22.0)) * dt
				err = minf(err, p.distance_to(tp))
				# a wrong-colour balloon in the lane would pop first: penalise
				if blocked == 0.0 and err > float(target["r"]):
					for b in balloons:
						if b == target or bool(b["golden"]):
							continue
						var bp: Vector2 = b["p"] + (b["v"] as Vector2) * dt * float(step + 1)
						if p.distance_to(bp) < float(b["r"]) * 0.98:
							blocked = 500.0
							break
				if p.x > tp.x + 90.0 or p.y > H():
					break
			if err + blocked < best_err:
				best_err = err + blocked
				best_pull = dirv * (power / 5.6)
	press(bow)
	drag(bow - best_pull, Vector2.ZERO)
	release(bow - best_pull)

# Menu motif (extracted verbatim from core draw_menu_art, "balloonfair" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	# booth back panel + scalloped striped canopy
	rrect(c, Rect2(center + Vector2(-104, -58), Vector2(208, 158)), 12,
		Color(0.98, 0.90, 0.78), Color(0.55, 0.32, 0.20), 3)
	for bf_i in 6:
		var bf_sx := center.x - 112.0 + bf_i * 38.0
		var bf_scol := accent2() if bf_i % 2 == 0 else Color(0.99, 0.96, 0.90)
		c.draw_rect(Rect2(bf_sx, center.y - 96, 38, 34), bf_scol)
		c.draw_circle(Vector2(bf_sx + 19, center.y - 62), 19, bf_scol)
	rrect(c, Rect2(center + Vector2(-112, -104), Vector2(224, 13)), 6, Color(0.55, 0.30, 0.18))
	# three balloons on strings, middle one golden with a star
	var bf_specs: Array = [[Vector2(-58, -6), 40.0, accent2()],
		[Vector2(2, -26), 46.0, accent()], [Vector2(60, -2), 38.0, Color(0.20, 0.62, 0.95)]]
	for bf_i in bf_specs.size():
		var bf_p: Vector2 = center + (bf_specs[bf_i][0] as Vector2) \
			+ Vector2(0, sin(time_alive * 2.0 + bf_i * 2.1) * 5.0)
		var bf_r := float(bf_specs[bf_i][1])
		var bf_col: Color = bf_specs[bf_i][2]
		var bf_str := PackedVector2Array()
		for bf_k in 7:
			var bf_t := float(bf_k) / 6.0
			bf_str.append(bf_p + Vector2(sin(bf_t * 5.0 + bf_i) * 6.0 * bf_t,
				bf_r * 1.12 + bf_t * 52.0))
		c.draw_polyline(bf_str, Color(1, 1, 1, 0.6), 2.5, true)
		var bf_body := PackedVector2Array()
		for bf_k in 24:
			var bf_a := float(bf_k) / 24.0 * TAU
			bf_body.append(bf_p + Vector2(cos(bf_a) * bf_r * 0.86, sin(bf_a) * bf_r * 1.05))
		c.draw_polygon(bf_body, PackedColorArray([bf_col]))
		c.draw_polygon(PackedVector2Array([bf_p + Vector2(-6, bf_r * 1.02),
			bf_p + Vector2(6, bf_r * 1.02), bf_p + Vector2(0, bf_r * 1.2)]),
			PackedColorArray([bf_col.darkened(0.2)]))
		c.draw_circle(bf_p + Vector2(-bf_r * 0.34, -bf_r * 0.42), bf_r * 0.2,
			Color(1, 1, 1, 0.75))
		if bf_i == 1:
			c.draw_polygon(star_points(bf_p + Vector2(0, 4), 19, 9),
				PackedColorArray([Color(1, 1, 1, 0.95)]))
		elif bf_i == 0:
			c.draw_polygon(heart_points(bf_p + Vector2(0, 3), 18),
				PackedColorArray([Color(1, 1, 1, 0.95)]))
		else:
			c.draw_arc(bf_p + Vector2(0, 3), 13, 0, TAU, 22, Color(1, 1, 1, 0.95), 6.0, true)
	# arrow flying in from the lower left toward the golden balloon
	var bf_tip := center + Vector2(-44, 6)
	var bf_dir := Vector2(0.86, -0.51)
	var bf_n := bf_dir.rotated(PI / 2.0)
	c.draw_line(bf_tip - bf_dir * 86, bf_tip, Color(0.45, 0.30, 0.16), 6.0, true)
	c.draw_polygon(PackedVector2Array([bf_tip + bf_dir * 16,
		bf_tip + bf_n * 8, bf_tip - bf_n * 8]),
		PackedColorArray([Color(0.88, 0.90, 0.94)]))
	c.draw_polygon(PackedVector2Array([bf_tip - bf_dir * 86,
		bf_tip - bf_dir * 62 + bf_n * 15, bf_tip - bf_dir * 52]),
		PackedColorArray([accent2()]))
	c.draw_polygon(PackedVector2Array([bf_tip - bf_dir * 86,
		bf_tip - bf_dir * 62 - bf_n * 15, bf_tip - bf_dir * 52]),
		PackedColorArray([accent2().lightened(0.3)]))
	# counter + prize stars along the bottom
	rrect(c, Rect2(center + Vector2(-112, 84), Vector2(224, 26)), 9,
		Color(0.66, 0.40, 0.24), Color(0.44, 0.26, 0.15), 3)
	rrect(c, Rect2(center + Vector2(-112, 84), Vector2(224, 10)), 5, Color(0.80, 0.52, 0.32))
	c.draw_polygon(star_points(center + Vector2(-84, 66), 17, 8),
		PackedColorArray([accent()]))
	c.draw_polygon(heart_points(center + Vector2(86, 66), 17),
		PackedColorArray([accent2()]))
	dtext(c, "x5", center + Vector2(0, 68), 30, accent())
