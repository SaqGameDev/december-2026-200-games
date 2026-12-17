# Quiet Lake Fishing — drag-back casts into expanding ripple rings.
# A fish bites ONLY if the lure lands inside a ring, and bigger rings hide
# bigger fish. After the bite, hold/release to keep line tension in the
# green zone: too much snaps the line, too little lets the fish slip away.
extends "res://scripts/core.gd"

const PH_AIM := 0
const PH_FLY := 1
const PH_BITE := 2
const PH_REEL := 3
const PH_CATCH := 4
const PH_RESOLVE := 5

var phase: int = PH_AIM
var phase_t: float = 0.0
var casts_left: int = 8
var target_kg: float = 8.5
var caught_kg: float = 0.0
var caught_count: int = 0
var rings: Array = []          # {p, max_r, tier, age, life, seed}
var spawn_t: float = 0.0
var aiming: bool = false
var aim_from := Vector2.ZERO
var aim_to := Vector2.ZERO
var lure_from := Vector2.ZERO
var lure_to := Vector2.ZERO
var lure_pos := Vector2.ZERO
var lure_t: float = 0.0
var lure_dur: float = 0.8
var hooked: Dictionary = {}    # {name, kg, pts, tier, col, seed}
var tension: float = 0.35
var reel_prog: float = 0.0
var danger_t: float = 0.0
var slack_t: float = 0.0
var reel_t: float = 0.0
var holding: bool = false
var splash_t: float = 0.0
var msg: String = ""
var msg_t: float = 0.0

func game_config() -> Dictionary:
	return {
		"title": "Quiet Lake Fishing",
		"subtitle": "Cast into the ripples. Mind the tension.",
		"howto": "Drag back and release to cast. The dotted arc shows where your lure will land.\n\nFish bite ONLY when the lure lands inside a ripple ring — and the bigger the ring, the bigger the fish hiding under it. Rings expand, then fade, so time your cast.\n\nWhen a fish bites, HOLD to reel and release to ease off. Keep the tension needle in the green: too much tension snaps the line, too little lets the fish escape.\n\nYou have 8 casts. Reach the catch-weight target to complete the level.",
		"hint": "Drag back to cast into a ripple ring",
		"motif": "fish",
		"has_levels": true,
		"bg_top": Color(0.56, 0.82, 0.94), "bg_bot": Color(0.16, 0.48, 0.72),
		"accent": Color(0.85, 0.42, 0.16), "accent2": Color(0.35, 0.90, 0.78),
		"panel": Color(0.07, 0.30, 0.47, 0.94),
	}

func _rod_tip() -> Vector2:
	var bend := 0.0
	if aiming:
		bend = clampf((aim_from - aim_to).length() * 0.12, 0.0, 34.0)
	elif phase == PH_REEL or phase == PH_BITE:
		bend = tension * 46.0
	return Vector2(292.0 - bend, 372.0 + bend * 0.55)

func reset_game() -> void:
	phase = PH_AIM
	phase_t = 0.0
	casts_left = 8
	target_kg = 10.0 + float(mini(level, 5)) * 2.0  # cap 20kg: 8 casts, heaviest fish 6.2kg; 60kg at L25 exceeded the 49.6kg absolute max (Pass 10)
	caught_kg = 0.0
	caught_count = 0
	rings.clear()
	aiming = false
	hooked.clear()
	holding = false
	msg = ""
	msg_t = 0.0
	spawn_t = 0.4
	# opening rings: one of each size, already rippling
	_spawn_ring(2, 0.30)
	_spawn_ring(1, 0.12)
	_spawn_ring(0, 0.48)
	_spawn_ring(1, 0.62)

func _spawn_ring(force_tier: int = -1, age_frac: float = 0.0) -> void:
	var tier := force_tier
	if tier < 0:
		var roll := rng.randf()
		tier = 0 if roll < 0.42 else (1 if roll < 0.80 else 2)
	var x := 0.0
	if tier == 0:
		x = rng.randf_range(440.0, 780.0)
	elif tier == 1:
		x = rng.randf_range(620.0, 1010.0)
	else:
		x = rng.randf_range(850.0, 1150.0)
	var p := Vector2(x, rng.randf_range(462.0, 638.0))
	# keep rings from stacking on each other
	for r in rings:
		var rp: Vector2 = r["p"]
		if rp.distance_to(p) < 150.0:
			p.x = clampf(p.x + 190.0, 430.0, 1160.0)
			p.y = clampf(p.y + 70.0, 455.0, 645.0)
	var max_r: float = [54.0, 80.0, 112.0][tier] * rng.randf_range(0.92, 1.08)
	var life := maxf(4.0, 5.8 - float(level) * 0.18)
	rings.append({"p": p, "max_r": max_r, "tier": tier,
		"age": life * age_frac, "life": life, "seed": rng.randf() * TAU})

func _ring_radius(r: Dictionary) -> float:
	var frac := clampf(float(r["age"]) / float(r["life"]), 0.0, 1.0)
	return float(r["max_r"]) * (0.52 + 0.48 * frac)

func _landing(pull: Vector2) -> Vector2:
	return Vector2(clampf(300.0 + pull.x * 3.0, 370.0, 1190.0),
		clampf(560.0 - pull.y * 1.6, 445.0, 655.0))

func press(pos: Vector2) -> void:
	if phase == PH_REEL:
		holding = true
	elif phase == PH_AIM and casts_left > 0:
		aiming = true
		aim_from = pos
		aim_to = pos

func drag(pos: Vector2, _rel: Vector2) -> void:
	if aiming:
		aim_to = pos

func release(_pos: Vector2) -> void:
	if phase == PH_REEL:
		holding = false
		return
	if not aiming or phase != PH_AIM:
		return
	aiming = false
	var pull := aim_from - aim_to
	if pull.length() < 30.0:
		return
	casts_left -= 1
	lure_from = _rod_tip()
	lure_to = _landing(pull)
	lure_pos = lure_from
	lure_t = 0.0
	lure_dur = clampf(0.55 + lure_from.distance_to(lure_to) / 1500.0, 0.65, 1.1)
	phase = PH_FLY
	phase_t = 0.0
	sfx("shoot", 1.35)

func _species(tier: int) -> Dictionary:
	if tier == 0:
		var names0: Array[String] = ["Perch", "Bluegill", "Roach"]
		return {"name": names0[rng.randi_range(0, 2)], "kg": rng.randf_range(0.6, 1.3),
			"col": Color(0.55, 0.78, 0.45)}
	if tier == 1:
		var names1: Array[String] = ["Rainbow Trout", "Smallmouth Bass", "Golden Carp"]
		return {"name": names1[rng.randi_range(0, 2)], "kg": rng.randf_range(1.7, 3.0),
			"col": Color(0.45, 0.65, 0.90)}
	var names2: Array[String] = ["Northern Pike", "Channel Catfish", "Lake Sturgeon"]
	return {"name": names2[rng.randi_range(0, 2)], "kg": rng.randf_range(3.6, 6.2),
		"col": Color(0.98, 0.55, 0.35)}

func _land_lure() -> void:
	burst(lure_to, Color(0.85, 0.96, 1.0), 22, 240.0)
	burst(lure_to, accent2(), 10, 170.0)
	sfx("pop", 0.8)
	var best_i := -1
	var best_d := 1e9
	for i in rings.size():
		var r: Dictionary = rings[i]
		var rp: Vector2 = r["p"]
		var rad := _ring_radius(r)
		var dx := (lure_to.x - rp.x) / rad
		var dy := (lure_to.y - rp.y) / (rad * 0.38)
		var d := dx * dx + dy * dy
		if d <= 1.0 and d < best_d:
			best_d = d
			best_i = i
	if best_i >= 0:
		var tier := int(rings[best_i]["tier"])
		rings.remove_at(best_i)
		hooked = _species(tier)
		hooked["tier"] = tier
		hooked["seed"] = rng.randf() * TAU
		phase = PH_BITE
		phase_t = 0.0
		msg = "★ BITE! A %s!" % str(hooked["name"])
		msg_t = 1.6
		sfx("hit", 1.2)
		buzz(40)
	else:
		phase = PH_RESOLVE
		phase_t = 0.0
		msg = "No bite — land the lure inside a ripple ring."
		msg_t = 1.5
		sfx("fail", 1.25)

func _start_reel() -> void:
	phase = PH_REEL
	phase_t = 0.0
	tension = 0.35
	reel_prog = 0.10
	danger_t = 0.0
	slack_t = 0.0
	reel_t = 0.0
	holding = false
	msg = "HOLD to reel — keep tension in the green!"
	msg_t = 1.8

func _fish_pos() -> Vector2:
	var base := lure_to.lerp(Vector2(320.0, 492.0), reel_prog)
	var thrash := sin(time_alive * 9.0 + float(hooked.get("seed", 0.0))) * 14.0 * (0.4 + tension)
	return base + Vector2(0.0, thrash * 0.35)

func _catch_fish() -> void:
	phase = PH_CATCH
	phase_t = 0.0
	holding = false
	var kg := float(hooked["kg"])
	var tier := int(hooked["tier"])
	caught_kg += kg
	caught_count += 1
	var pts := int(round(kg * 22.0)) + tier * 15
	add_score(pts, Vector2(360.0, 430.0), Color(1.0, 0.88, 0.42))
	msg = "★ %s — %.1f kg!" % [str(hooked["name"]), kg]
	msg_t = 2.0
	burst(Vector2(320.0, 492.0), Color(0.85, 0.96, 1.0), 26, 300.0)
	burst(Vector2(320.0, 492.0), accent(), 14, 230.0)
	sfx("success", 1.05)
	sfx("collect", 1.15)
	buzz(45)

func _lose_fish(text: String) -> void:
	phase = PH_RESOLVE
	phase_t = 0.0
	holding = false
	msg = text
	msg_t = 1.8
	burst(_fish_pos(), Color(0.85, 0.96, 1.0), 18, 240.0)
	sfx("fail", 0.95)
	do_shake(5.0)
	buzz(60)

func _after_cast() -> void:
	hooked.clear()
	if caught_kg >= target_kg:
		game_over(true, "Level %d complete: %.1f kg in the bucket, %d fish caught." % [level, caught_kg, caught_count])
	elif casts_left <= 0:
		game_over(false, "Caught %.1f kg — the level needed %.1f kg." % [caught_kg, target_kg])
	else:
		phase = PH_AIM
		phase_t = 0.0

func tick_game(delta: float) -> void:
	msg_t = maxf(0.0, msg_t - delta)
	phase_t += delta
	# rings expand and fade; keep the lake alive with fresh ripples
	var i := rings.size() - 1
	while i >= 0:
		rings[i]["age"] = float(rings[i]["age"]) + delta
		if float(rings[i]["age"]) >= float(rings[i]["life"]):
			rings.remove_at(i)
		i -= 1
	spawn_t -= delta
	if rings.size() < 4 and spawn_t <= 0.0:
		_spawn_ring()
		spawn_t = rng.randf_range(0.5, 1.1)
	match phase:
		PH_FLY:
			lure_t += delta / lure_dur
			var t := clampf(lure_t, 0.0, 1.0)
			lure_pos = lure_from.lerp(lure_to, t)
			lure_pos.y -= sin(t * PI) * (110.0 + lure_from.distance_to(lure_to) * 0.16)
			if lure_t >= 1.0:
				lure_pos = lure_to
				_land_lure()
		PH_BITE:
			splash_t -= delta
			if splash_t <= 0.0:
				burst(lure_to + Vector2(rng.randf_range(-24.0, 24.0), 0.0),
					Color(0.85, 0.96, 1.0), 8, 190.0)
				splash_t = 0.16
			if phase_t >= 0.65:
				_start_reel()
		PH_REEL:
			reel_t += delta
			var surge := 0.5 + 0.5 * sin(reel_t * 2.4 + float(hooked.get("seed", 0.0)))
			var rate := 0.62 if holding else -0.80
			tension = clampf(tension + (rate + (surge - 0.5) * 0.34) * delta, 0.0, 1.0)
			if tension >= 0.42 and tension <= 0.78:
				reel_prog += delta * 0.40 * (1.0 - absf(tension - 0.60) * 0.7)
				slack_t = 0.0
				danger_t = 0.0
			elif tension > 0.78 and tension <= 0.92:
				reel_prog += delta * 0.13
				danger_t = maxf(0.0, danger_t - delta)
			elif tension < 0.42 and tension >= 0.25:
				reel_prog += delta * 0.10
				slack_t = maxf(0.0, slack_t - delta * 0.6)
			elif tension > 0.92:
				danger_t += delta
				if danger_t > 0.45:
					_lose_fish("✸ The line snapped! Ease off in the red.")
					return
			else:
				slack_t += delta
				reel_prog = maxf(0.0, reel_prog - delta * 0.05)
				if slack_t > 1.6:
					_lose_fish("The fish slipped the hook — too much slack.")
					return
			splash_t -= delta
			if splash_t <= 0.0:
				burst(_fish_pos(), Color(0.85, 0.96, 1.0), 6, 170.0)
				splash_t = 0.22
			if reel_prog >= 1.0:
				_catch_fish()
			elif reel_t > 14.0:
				_lose_fish("It wore you out and got away…")
		PH_CATCH:
			if phase_t >= 0.9:
				_after_cast()
		PH_RESOLVE:
			if phase_t >= 1.0:
				_after_cast()

func hud_text() -> String:
	return "Level %d  •  ★ %d casts  •  %.1f / %.1f kg" % [level, casts_left, caught_kg, target_kg]

# ---------------------------------------------------------------- drawing
func _ellipse_pts(center: Vector2, rx: float, ry: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in 41:
		var a := float(i) / 40.0 * TAU
		pts.append(center + Vector2(cos(a) * rx, sin(a) * ry))
	return pts

func _draw_fish(c: Control, p: Vector2, size: float, colr: Color, flip: float, wiggle: float) -> void:
	var body := PackedVector2Array()
	for i in 25:
		var a := float(i) / 24.0 * TAU
		body.append(p + Vector2(cos(a) * size * flip, sin(a) * size * 0.42 + sin(a * 2.0 + wiggle) * size * 0.05))
	c.draw_polygon(body, PackedColorArray([colr]))
	var tail_base := p + Vector2(-size * 0.92 * flip, 0.0)
	var wag := sin(wiggle * 2.2) * size * 0.22
	c.draw_polygon(PackedVector2Array([tail_base,
		tail_base + Vector2(-size * 0.55 * flip, -size * 0.48 + wag),
		tail_base + Vector2(-size * 0.55 * flip, size * 0.48 + wag)]),
		PackedColorArray([colr.darkened(0.18)]))
	c.draw_polygon(PackedVector2Array([p + Vector2(-size * 0.1 * flip, -size * 0.36),
		p + Vector2(size * 0.28 * flip, -size * 0.72), p + Vector2(size * 0.42 * flip, -size * 0.30)]),
		PackedColorArray([colr.darkened(0.12)]))
	for k in 3:
		var sx := p.x + (-0.35 + float(k) * 0.34) * size * flip
		c.draw_arc(Vector2(sx, p.y), size * 0.30, -1.1, 1.1, 14, Color(1, 1, 1, 0.35), 4.0, true)
	c.draw_circle(p + Vector2(size * 0.62 * flip, -size * 0.10), size * 0.11, Color.WHITE)
	c.draw_circle(p + Vector2(size * 0.65 * flip, -size * 0.10), size * 0.055, Color(0.08, 0.12, 0.18))
	c.draw_arc(p + Vector2(size * 0.86 * flip, size * 0.08), size * 0.14, 0.4, 2.4, 10,
		Color(0.08, 0.12, 0.18, 0.7), 3.0, true)

func _draw_reeds(c: Control, base_x: float, count: int, flip: float) -> void:
	for i in count:
		var x := base_x + float(i) * 26.0 * flip
		var hgt := 120.0 + fmod(float(i) * 47.0, 70.0)
		var sway := sin(time_alive * 1.3 + float(i) * 1.7) * 9.0
		var top := Vector2(x + sway, H() - hgt)
		c.draw_line(Vector2(x, H() + 6.0), top, Color(0.22, 0.52, 0.34), 6.0, true)
		c.draw_line(Vector2(x, H() + 6.0), top + Vector2(16.0 * flip, 26.0), Color(0.30, 0.62, 0.38), 4.0, true)
		if i % 3 == 0:
			rrect(c, Rect2(top.x - 6.0, top.y - 34.0, 12.0, 44.0), 6, Color(0.45, 0.28, 0.16))

func draw_game(c: Control) -> void:
	var w := W()
	var h := H()
	# sun + clouds (below the HUD band)
	c.draw_circle(Vector2(w * 0.82, 168.0), 46.0, Color(1.0, 0.90, 0.58, 0.95))
	c.draw_circle(Vector2(w * 0.82, 168.0), 72.0, Color(1.0, 0.90, 0.58, 0.28))
	for i in 4:
		var cx := fmod(140.0 + float(i) * 330.0 + time_alive * (7.0 + float(i) * 2.0), w + 260.0) - 130.0
		var cy := 138.0 + float(i % 2) * 44.0
		c.draw_circle(Vector2(cx, cy), 34.0, Color(1, 1, 1, 0.85))
		c.draw_circle(Vector2(cx + 38.0, cy + 6.0), 26.0, Color(1, 1, 1, 0.8))
		c.draw_circle(Vector2(cx - 38.0, cy + 8.0), 24.0, Color(1, 1, 1, 0.75))
	# mountains with snowcaps
	var peaks: Array = [[-40.0, 402.0, 300.0, 168.0, 560.0, 402.0],
		[380.0, 402.0, 660.0, 128.0, 920.0, 402.0],
		[760.0, 402.0, 1030.0, 188.0, 1320.0, 402.0]]
	for pk in peaks:
		var pts := PackedVector2Array([Vector2(float(pk[0]), float(pk[1])),
			Vector2(float(pk[2]), float(pk[3])), Vector2(float(pk[4]), float(pk[5]))])
		c.draw_polygon(pts, PackedColorArray([Color(0.38, 0.52, 0.72)]))
		var apex := Vector2(float(pk[2]), float(pk[3]))
		c.draw_polygon(PackedVector2Array([apex + Vector2(-42, 58), apex, apex + Vector2(42, 58),
			apex + Vector2(14, 44), apex + Vector2(-8, 62), apex + Vector2(-24, 42)]),
			PackedColorArray([Color(0.97, 0.99, 1.0)]))
	# pine treeline
	for i in 26:
		var tx := 18.0 + float(i) * (w - 36.0) / 25.0
		var th := 44.0 + fmod(float(i) * 29.0, 30.0)
		c.draw_polygon(PackedVector2Array([Vector2(tx - 17, 408), Vector2(tx, 408 - th),
			Vector2(tx + 17, 408)]), PackedColorArray([Color(0.16, 0.42, 0.34)]))
	c.draw_rect(Rect2(0, 398, w, 14), Color(0.20, 0.48, 0.36))
	# lake body + soft bands
	c.draw_rect(Rect2(0, 410, w, h - 410), Color(0.14, 0.46, 0.70))
	for i in 6:
		var yy := 428.0 + float(i) * 48.0
		c.draw_rect(Rect2(0, yy, w, 22), Color(1, 1, 1, 0.045 + float(i) * 0.012))
	# mountain reflections + sun glitter
	for pk in peaks:
		var pts2 := PackedVector2Array([Vector2(float(pk[0]), 412),
			Vector2(float(pk[2]), 412 + (402.0 - float(pk[3])) * 0.42),
			Vector2(float(pk[4]), 412)])
		c.draw_polygon(pts2, PackedColorArray([Color(0.38, 0.52, 0.72, 0.30)]))
	for i in 22:
		var gy := 430.0 + fmod(float(i) * 37.0, 250.0)
		var gx := w * 0.82 + sin(float(i) * 2.7 + time_alive * 1.6) * (26.0 + gy * 0.05)
		var gl := 16.0 + fmod(float(i) * 13.0, 30.0)
		c.draw_line(Vector2(gx - gl, gy), Vector2(gx + gl, gy), Color(1.0, 0.90, 0.58, 0.35), 4.0, true)
	# gentle wave strokes
	for i in 14:
		var wy := 448.0 + fmod(float(i) * 53.0, 240.0)
		var wx := fmod(float(i) * 211.0 + time_alive * 14.0, w + 120.0) - 60.0
		c.draw_arc(Vector2(wx, wy), 26.0, PI * 1.08, PI * 1.92, 16, Color(1, 1, 1, 0.20), 3.5, true)
	# ripple rings + fish shadows
	for r in rings:
		var rp: Vector2 = r["p"]
		var tier := int(r["tier"])
		var rad := _ring_radius(r)
		var frac := clampf(float(r["age"]) / float(r["life"]), 0.0, 1.0)
		var alpha := 0.95 if frac < 0.78 else lerpf(0.95, 0.15, (frac - 0.78) / 0.22)
		var ring_col: Color = [Color(0.75, 0.98, 0.92), Color(0.45, 0.95, 0.85), Color(1.0, 0.80, 0.38)][tier]
		ring_col.a = alpha
		# shadow of the fish under the surface
		var sh_col := Color(0.05, 0.22, 0.36, 0.55 * alpha)
		var sh_size: float = [26.0, 40.0, 58.0][tier]
		var drift := sin(time_alive * 1.8 + float(r["seed"])) * 12.0
		_draw_fish(c, rp + Vector2(drift, 4.0), sh_size, sh_col, 1.0 if drift >= 0.0 else -1.0,
			time_alive * 3.0 + float(r["seed"]))
		for k in 3:
			var rr := rad * (1.0 - float(k) * 0.24) * (1.0 + 0.03 * sin(time_alive * 3.0 + float(k)))
			var cc: Color = ring_col
			cc.a = alpha * (0.95 - float(k) * 0.26)
			c.draw_polyline(_ellipse_pts(rp, rr, rr * 0.38), cc, 5.0 - float(k) * 1.1, true)
		# size pips: bigger ring = more pips = bigger fish
		for k in tier + 1:
			c.draw_circle(rp + Vector2((float(k) - float(tier) * 0.5) * 22.0, -rad * 0.38 - 16.0),
				6.5, ring_col)
	# dock
	for i in 6:
		var px := float(i) * 56.0
		rrect(c, Rect2(px, 556, 52, 26), 5, Color(0.55, 0.38, 0.24), Color(0.38, 0.25, 0.15), 2)
	c.draw_rect(Rect2(0, 580, 336, 14), Color(0.42, 0.28, 0.17))
	for px2 in [36.0, 168.0, 300.0]:
		c.draw_rect(Rect2(px2, 580, 18, 96), Color(0.38, 0.25, 0.15))
		c.draw_line(Vector2(px2 + 2, 668), Vector2(px2 + 34, 668), Color(1, 1, 1, 0.25), 4.0, true)
	# bucket with caught fish tails
	rrect(c, Rect2(52, 492, 74, 66), 8, Color(0.85, 0.42, 0.30), Color(0.55, 0.24, 0.16), 3)
	rrect(c, Rect2(46, 484, 86, 18), 8, Color(0.95, 0.55, 0.38), Color(0.55, 0.24, 0.16), 2)
	for i in mini(caught_count, 5):
		var tx2 := 66.0 + float(i) * 13.0
		c.draw_polygon(PackedVector2Array([Vector2(tx2, 488), Vector2(tx2 - 8, 462),
			Vector2(tx2 + 9, 464)]), PackedColorArray([accent2().darkened(0.1)]))
	# fisher
	var fx := 196.0
	var bob := sin(time_alive * 1.8) * 2.0
	c.draw_line(Vector2(fx - 6, 500 + bob), Vector2(fx - 20, 556), Color(0.25, 0.30, 0.48), 17.0, true)
	c.draw_line(Vector2(fx + 8, 500 + bob), Vector2(fx + 24, 556), Color(0.25, 0.30, 0.48), 17.0, true)
	c.draw_line(Vector2(fx, 430 + bob), Vector2(fx + 2, 504 + bob), Color(0.95, 0.62, 0.30), 30.0, true)
	c.draw_circle(Vector2(fx + 2, 402 + bob), 25.0, Color(0.98, 0.80, 0.64))
	c.draw_arc(Vector2(fx + 2, 396 + bob), 27.0, PI * 0.95, PI * 2.05, 20, Color(0.20, 0.45, 0.38), 13.0, true)
	c.draw_line(Vector2(fx - 24, 388 + bob), Vector2(fx + 34, 388 + bob), Color(0.20, 0.45, 0.38), 8.0, true)
	c.draw_circle(Vector2(fx + 12, 400 + bob), 3.5, Color(0.10, 0.12, 0.16))
	c.draw_arc(Vector2(fx + 10, 410 + bob), 8.0, 0.2, 1.6, 10, Color(0.10, 0.12, 0.16), 3.0, true)
	# rod + arms + line
	var hand := Vector2(fx + 34.0, 452.0 + bob)
	var tip := _rod_tip()
	c.draw_line(Vector2(fx + 6, 444 + bob), hand, Color(0.98, 0.80, 0.64), 14.0, true)
	var rod_pts := PackedVector2Array()
	for i in 13:
		var t := float(i) / 12.0
		var p := hand.lerp(tip, t)
		p.y -= sin(t * PI) * 16.0
		rod_pts.append(p)
	c.draw_polyline(rod_pts, Color(0.35, 0.22, 0.13), 6.0, true)
	c.draw_circle(hand + Vector2(-4, 8), 11.0, Color(0.30, 0.32, 0.38))
	c.draw_circle(hand + Vector2(-4, 8), 5.0, accent())
	# aim preview: arc + landing marker
	if aiming and phase == PH_AIM:
		var pull := aim_from - aim_to
		if pull.length() > 24.0:
			var land := _landing(pull)
			for i in 20:
				var t := float(i) / 19.0
				var p := tip.lerp(land, t)
				p.y -= sin(t * PI) * (110.0 + tip.distance_to(land) * 0.16)
				c.draw_circle(p, 5.5 - t * 2.0, Color(1, 1, 1, 0.85 - t * 0.35))
			var pulse := 1.0 + 0.14 * sin(time_alive * 7.0)
			c.draw_polyline(_ellipse_pts(land, 30.0 * pulse, 12.0 * pulse), accent(), 4.5, true)
			c.draw_circle(land, 5.0, accent())
			var power := clampf(pull.length() / 320.0, 0.0, 1.0)
			rrect(c, Rect2(fx - 84, 596, 200, 22), 11, Color(0, 0, 0, 0.42))
			rrect(c, Rect2(fx - 80, 600, 192.0 * power, 14), 7, accent())
			dtext(c, "POWER", Vector2(fx + 16, 584), 25, Color.WHITE)
	# lure / line in flight and in the water
	if phase == PH_FLY:
		c.draw_line(tip, lure_pos, Color(1, 1, 1, 0.75), 2.5, true)
		c.draw_circle(lure_pos, 9.0, accent())
		c.draw_circle(lure_pos + Vector2(-3, -3), 3.5, Color.WHITE)
	elif phase == PH_BITE or phase == PH_RESOLVE:
		c.draw_line(tip, lure_to + Vector2(0, sin(time_alive * 6.0) * 3.0), Color(1, 1, 1, 0.7), 2.5, true)
		c.draw_circle(lure_to, 8.0, accent())
		c.draw_polyline(_ellipse_pts(lure_to, 26.0 + 8.0 * sin(time_alive * 5.0), 10.0),
			Color(1, 1, 1, 0.55), 3.5, true)
		if phase == PH_BITE and not hooked.is_empty():
			var fcol: Color = hooked["col"]
			_draw_fish(c, lure_to + Vector2(sin(time_alive * 7.0) * 16.0, 6.0),
				30.0 + float(int(hooked["tier"])) * 12.0, Color(fcol, 0.75), 1.0, time_alive * 6.0)
	elif phase == PH_REEL and not hooked.is_empty():
		var fp := _fish_pos()
		c.draw_line(tip, fp, Color(1, 1, 1, 0.9), 3.0, true)
		var fcol2: Color = hooked["col"]
		_draw_fish(c, fp, 34.0 + float(int(hooked["tier"])) * 13.0, fcol2, -1.0, time_alive * 9.0)
		c.draw_polyline(_ellipse_pts(fp + Vector2(0, 10), 52.0, 16.0), Color(1, 1, 1, 0.5), 4.0, true)
	elif phase == PH_CATCH and not hooked.is_empty():
		var t2 := clampf(phase_t / 0.9, 0.0, 1.0)
		var fp2 := Vector2(320.0, 492.0).lerp(Vector2(90.0, 486.0), t2)
		fp2.y -= sin(t2 * PI) * 150.0
		var fcol3: Color = hooked["col"]
		_draw_fish(c, fp2, 36.0 + float(int(hooked["tier"])) * 13.0, fcol3, -1.0, time_alive * 12.0)
	# tension meter while reeling
	if phase == PH_REEL:
		var mx := w * 0.5 - 330.0
		var my := h - 86.0
		rrect(c, Rect2(mx - 16, my - 58, 692, 128), 24, Color(0.04, 0.16, 0.26, 0.78),
			Color(1, 1, 1, 0.35), 2)
		dtext(c, "REEL PROGRESS", Vector2(mx + 110, my - 34), 26, Color(1, 1, 1, 0.95))
		rrect(c, Rect2(mx + 230, my - 46, 410, 24), 12, Color(1, 1, 1, 0.18))
		rrect(c, Rect2(mx + 230, my - 46, 410.0 * clampf(reel_prog, 0.0, 1.0), 24), 12, accent2())
		# zones: slack | yellow | GREEN | yellow | snap
		var zones: Array = [[0.0, 0.25, Color(0.45, 0.55, 0.95)], [0.25, 0.42, Color(1.0, 0.82, 0.35)],
			[0.42, 0.78, Color(0.30, 0.92, 0.45)], [0.78, 0.92, Color(1.0, 0.82, 0.35)],
			[0.92, 1.0, Color(0.95, 0.32, 0.28)]]
		for z in zones:
			var zx := mx + float(z[0]) * 660.0
			var zw := (float(z[1]) - float(z[0])) * 660.0
			rrect(c, Rect2(zx, my, zw, 34), 8, z[2])
		dtext(c, "SLACK", Vector2(mx + 82, my + 52), 24, Color(0.75, 0.82, 1.0))
		dtext(c, "GREEN — HOLD HERE", Vector2(mx + 396, my + 52), 24, Color(0.55, 1.0, 0.65))
		dtext(c, "SNAP!", Vector2(mx + 634, my + 52), 24, Color(1.0, 0.6, 0.55))
		var nx := mx + tension * 660.0
		c.draw_polygon(PackedVector2Array([Vector2(nx - 13, my - 14), Vector2(nx + 13, my - 14),
			Vector2(nx, my + 2)]), PackedColorArray([Color.WHITE]))
		c.draw_line(Vector2(nx, my), Vector2(nx, my + 34), Color.WHITE, 5.0, true)
		if danger_t > 0.05:
			dtext(c, "⚠ EASE OFF!", Vector2(w * 0.5, my - 92), 36, Color(1.0, 0.45, 0.4))
		elif slack_t > 0.35:
			dtext(c, "⚠ REEL! TOO SLACK!", Vector2(w * 0.5, my - 92), 36, Color(0.65, 0.78, 1.0))
	_draw_reeds(c, 8.0, 5, 1.0)
	_draw_reeds(c, w - 8.0, 5, -1.0)
	if msg_t > 0.0 and msg != "":
		var mw := 620.0
		rrect(c, Rect2(w * 0.5 - mw * 0.5, 112, mw, 62), 22, Color(0.04, 0.20, 0.34, 0.72))
		dtext(c, msg, Vector2(w * 0.5, 144), 31, Color.WHITE)
	# casts remaining as lure icons
	for i in casts_left:
		var lx := 52.0 + float(i) * 42.0
		c.draw_circle(Vector2(lx, h - 40.0), 11.0, accent())
		c.draw_circle(Vector2(lx - 4, h - 44.0), 4.0, Color.WHITE)
		c.draw_line(Vector2(lx, h - 51.0), Vector2(lx, h - 64.0), Color(1, 1, 1, 0.8), 3.0, true)

func draw_menu_art(c: Control) -> void:
	var center := Vector2(W() * 0.5, H() * 0.40 + sin(time_alive * 2.2) * 6.0)
	c.draw_circle(center, 118.0, Color(accent(), 0.16))
	c.draw_circle(center, 92.0, Color(accent2(), 0.20))
	c.draw_arc(center, 118.0, 0, TAU, 48, Color(1, 1, 1, 0.35), 3.0, true)
	for k in 3:
		var rr := 74.0 + float(k) * 30.0 + sin(time_alive * 2.6 + float(k)) * 5.0
		c.draw_polyline(_ellipse_pts(center + Vector2(0, 62), rr, rr * 0.34),
			Color(1, 1, 1, 0.55 - float(k) * 0.14), 4.5, true)
	_draw_fish(c, center + Vector2(0, -6), 66.0, accent(), 1.0, time_alive * 4.0)
	c.draw_line(center + Vector2(88, -118), center + Vector2(62, -18), Color(1, 1, 1, 0.85), 3.0, true)
	c.draw_circle(center + Vector2(62, -14), 10.0, Color(0.95, 0.35, 0.32))
	c.draw_circle(center + Vector2(58, -18), 4.0, Color.WHITE)

func selftest_step(_i: int) -> void:
	if phase == PH_REEL:
		# servo the tension needle into the middle of the green zone
		if tension < 0.56 and not holding:
			press(Vector2(W() * 0.5, H() * 0.5))
		elif tension > 0.70 and holding:
			release(Vector2(W() * 0.5, H() * 0.5))
		return
	if phase != PH_AIM or aiming or casts_left <= 0:
		return
	# cast at the biggest ring that will still be alive when the lure lands
	var best: Dictionary = {}
	var best_tier := -1
	for r in rings:
		var remaining := float(r["life"]) - float(r["age"])
		if remaining > 1.5 and int(r["tier"]) > best_tier:
			best_tier = int(r["tier"])
			best = r
	if best.is_empty():
		return
	var rp: Vector2 = best["p"]
	var pull := Vector2((rp.x - 300.0) / 3.0, (560.0 - rp.y) / 1.6)
	var from := Vector2(640.0, 330.0)
	press(from)
	drag(from - pull, Vector2.ZERO)
	release(from - pull)
