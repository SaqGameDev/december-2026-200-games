# Market Cart Dodger — endless portrait dodger. Weave a loaded cart up a
# crowded market aisle: skim past shoppers to earn tips and collect
# produce orders, but the cart has real momentum and the three jam jars
# on board crack under hard turns. A visible jar-stress meter fills when
# you yank the cart sideways (or bump someone); gentle steering lets it
# settle. Fill it and a jar shatters — lose all three and the run ends.
extends "res://scripts/core.gd"

const AISLE_L := 118.0
const AISLE_R := 602.0

var cart := Vector2.ZERO
var cart_vx: float = 0.0
var target_x: float = 360.0
var dragging: bool = false
var speed: float = 360.0
var distance_m: float = 0.0
var last_score_m: int = 0
var stress: float = 0.0
var jars: int = 3
var invuln_t: float = 0.0
var warn_t: float = 0.0
var shoppers: Array = []   # {p, vx, kind, seed, passed, hit}
var crates: Array = []     # {p, side, passed}
var pickups: Array = []    # {p, kind} kind: 0 produce order, 1 jam jar
var spawn_t: float = 0.6
var crate_t: float = 3.0
var pickup_t: float = 1.4
var stall_off: float = 0.0
var tips: int = 0
var orders: int = 0
var finished: bool = false

var shopper_cols: Array[Color] = [Color(0.95, 0.45, 0.40), Color(0.35, 0.65, 0.95),
	Color(0.98, 0.75, 0.30), Color(0.55, 0.85, 0.45), Color(0.75, 0.50, 0.95),
	Color(0.98, 0.60, 0.75)]
var jam_cols: Array[Color] = [Color(0.90, 0.25, 0.35), Color(0.98, 0.55, 0.20),
	Color(0.65, 0.30, 0.85)]

func game_config() -> Dictionary:
	return {
		"title": "Market Cart Dodger",
		"subtitle": "Near misses tip. Hard turns break jars.",
		"howto": "Drag to steer your cart up the market aisle. It has real momentum, so it swings wide if you yank it.\n\nSkim past shoppers without touching them to earn tips, and roll over produce orders for points.\n\nWatch the jar-stress meter: hard turns and bumps shake the three jam jars on board. Steer gently to let them settle. Fill the meter and a jar shatters — lose all three and the market run is over. A golden jam jar restores one.",
		"hint": "Drag gently — jars break on turns",
		"motif": "marketcart",
		"has_levels": false,
		"bg_top": Color(0.11, 0.29, 0.23), "bg_bot": Color(0.18, 0.42, 0.31),
		"accent": Color(1.0, 0.69, 0.23), "accent2": Color(1.0, 0.42, 0.34),
		"panel": Color(0.09, 0.24, 0.19, 0.95),
	}

func reset_game() -> void:
	cart = Vector2(W() / 2.0, H() - 330.0)
	cart_vx = 0.0
	target_x = cart.x
	dragging = false
	speed = 360.0
	distance_m = 0.0
	last_score_m = 0
	stress = 0.0
	jars = 3
	invuln_t = 0.0
	warn_t = 0.0
	shoppers.clear()
	crates.clear()
	pickups.clear()
	spawn_t = 0.7
	crate_t = 3.2
	pickup_t = 1.6
	stall_off = 0.0
	tips = 0
	orders = 0
	finished = false
	# seed the aisle so the first seconds already read as a busy market
	_add_shopper(Vector2(215, 330), 0)
	_add_shopper(Vector2(505, 520), 0)
	_add_shopper(Vector2(300, 720), 1)
	pickups.append({"p": Vector2(430, 610), "kind": 0})

func _add_shopper(p: Vector2, kind: int) -> void:
	var vx: float = 0.0
	if kind == 1:
		vx = rng.randf_range(75.0, 130.0) * (1.0 if p.x < W() / 2.0 else -1.0)
	shoppers.append({"p": p, "vx": vx, "kind": kind,
		"seed": rng.randf() * 100.0, "passed": false, "hit": false})

func press(pos: Vector2) -> void:
	dragging = true
	target_x = clampf(pos.x, AISLE_L, AISLE_R)

func drag(pos: Vector2, _rel: Vector2) -> void:
	if dragging:
		target_x = clampf(pos.x, AISLE_L, AISLE_R)

func release(_pos: Vector2) -> void:
	dragging = false

func tick_game(delta: float) -> void:
	if finished:
		return
	var dt: float = minf(delta, 0.05)
	distance_m += speed * dt / 55.0
	speed = minf(360.0 + distance_m * 1.15, 820.0)
	invuln_t = maxf(0.0, invuln_t - dt)
	warn_t = maxf(0.0, warn_t - dt)
	stall_off = fmod(stall_off + speed * dt, 190.0)
	# distance score trickle
	var dm: int = int(distance_m)
	if dm >= last_score_m + 10:
		last_score_m = dm
		add_score(10)
	# cart momentum: spring toward the finger, under-damped so it swings
	var ax: float = (target_x - cart.x) * 16.0 - cart_vx * 6.2
	cart_vx += ax * dt
	cart.x += cart_vx * dt
	if cart.x < AISLE_L or cart.x > AISLE_R:
		cart.x = clampf(cart.x, AISLE_L, AISLE_R)
		cart_vx *= 0.35
	# jar stress: hard lateral speed / yanked acceleration shakes the jars
	var hard: bool = false
	if absf(cart_vx) > 400.0:
		stress += (absf(cart_vx) - 400.0) * dt * 0.16
		hard = true
	if absf(ax) > 2600.0:
		stress += (absf(ax) - 2600.0) * dt * 0.012
		hard = true
	if not hard:
		stress -= (20.0 if absf(cart_vx) < 180.0 else 11.0) * dt
	stress = clampf(stress, 0.0, 100.0)
	if stress > 72.0 and warn_t <= 0.0:
		warn_t = 0.55
		sfx("bounce", 1.7)
	if stress >= 100.0:
		_break_jar()
		if finished:
			return
	_spawn(dt)
	_move_shoppers(dt)
	if finished:
		return
	_move_crates(dt)
	if finished:
		return
	_move_pickups(dt)

func _spawn(dt: float) -> void:
	spawn_t -= dt
	if spawn_t <= 0.0:
		spawn_t = clampf(320.0 / speed, 0.48, 1.05) * rng.randf_range(0.75, 1.2)
		if rng.randf() < 0.30:
			var from_left: bool = rng.randf() < 0.5
			_add_shopper(Vector2(96.0 if from_left else W() - 96.0, -60.0), 1)
		else:
			_add_shopper(Vector2(rng.randf_range(AISLE_L + 20.0, AISLE_R - 20.0), -60.0), 0)
	crate_t -= dt
	if crate_t <= 0.0:
		crate_t = rng.randf_range(2.6, 4.4)
		var side: int = 0 if rng.randf() < 0.5 else 1
		crates.append({"p": Vector2(132.0 if side == 0 else W() - 132.0, -70.0),
			"side": side, "passed": false})
	pickup_t -= dt
	if pickup_t <= 0.0:
		pickup_t = rng.randf_range(1.9, 3.1)
		var kind: int = 0
		if jars < 3 and rng.randf() < 0.30:
			kind = 1
		pickups.append({"p": Vector2(rng.randf_range(AISLE_L + 30.0, AISLE_R - 30.0), -60.0),
			"kind": kind})

func _bump(at: Vector2, stress_hit: float, label: String) -> void:
	stress = clampf(stress + stress_hit, 0.0, 100.0)
	invuln_t = 0.9
	var away: float = 1.0 if cart.x >= at.x else -1.0
	cart_vx += away * 240.0
	target_x = cart.x
	do_shake(9.0)
	buzz(55)
	sfx("hit", 0.95)
	burst(at, Color(0.95, 0.80, 0.55), 16, 260.0)
	popup(cart + Vector2(0, -128), label, accent2())
	if stress >= 100.0:
		_break_jar()

func _break_jar() -> void:
	jars -= 1
	stress = 30.0
	score = maxi(0, score - 120)
	_update_hud()
	burst(cart + Vector2(0, -30), Color(0.85, 0.95, 1.0), 30, 360.0)
	burst(cart + Vector2(0, -30), jam_cols[maxi(0, jars) % 3], 18, 280.0)
	do_shake(13.0)
	buzz(90)
	sfx("fail", 1.25)
	if jars <= 0:
		finished = true
		game_over(false, "All three jars shattered at %dm. Tips: %d, orders: %d." % [int(distance_m), tips, orders])
	else:
		popup(cart + Vector2(0, -196), "JAR BROKE! -120", Color(1.0, 0.55, 0.45))

func _move_shoppers(dt: float) -> void:
	var i: int = shoppers.size() - 1
	while i >= 0:
		var sh: Dictionary = shoppers[i]
		var p: Vector2 = sh["p"]
		var kind: int = int(sh["kind"])
		var seed_v: float = float(sh["seed"])
		if bool(sh["hit"]):
			p.x += float(sh["vx"]) * dt
			p.y += speed * 0.55 * dt
		elif kind == 1:
			p.x += float(sh["vx"]) * dt
			p.y += speed * 0.86 * dt
		else:
			p.x += sin(time_alive * 1.7 + seed_v) * 52.0 * dt
			p.y += (speed - 95.0) * dt
		p.x = clampf(p.x, 84.0, W() - 84.0)
		sh["p"] = p
		var d: float = p.distance_to(cart)
		if d < 64.0 and invuln_t <= 0.0 and not bool(sh["hit"]):
			sh["hit"] = true
			sh["vx"] = (180.0 if p.x >= cart.x else -180.0)
			_bump(p, 42.0, "BUMP!")
			if finished:
				return
		elif not bool(sh["passed"]) and p.y > cart.y + 42.0:
			sh["passed"] = true
			add_score(5)
			var dx: float = absf(p.x - cart.x)
			if not bool(sh["hit"]) and dx >= 74.0 and dx <= 152.0:
				tips += 1
				add_score(40)
				popup(cart + Vector2(0, -118), "TIP +40", Color(1.0, 0.85, 0.35))
				burst(p + Vector2(0, -34), Color(1.0, 0.85, 0.35), 12, 220.0)
				sfx("collect", 1.15 + float(tips % 6) * 0.06)
		if p.y > H() + 80.0:
			shoppers.remove_at(i)
		i -= 1

func _move_crates(dt: float) -> void:
	var i: int = crates.size() - 1
	while i >= 0:
		var cr: Dictionary = crates[i]
		var p: Vector2 = cr["p"]
		p.y += speed * dt
		cr["p"] = p
		if p.distance_to(cart) < 72.0 and invuln_t <= 0.0:
			crates.remove_at(i)
			_bump(p, 55.0, "CRATE SMASH!")
			if finished:
				return
			i -= 1
			continue
		if not bool(cr["passed"]) and p.y > cart.y + 60.0:
			cr["passed"] = true
			add_score(5)
		if p.y > H() + 80.0:
			crates.remove_at(i)
		i -= 1

func _move_pickups(dt: float) -> void:
	var i: int = pickups.size() - 1
	while i >= 0:
		var pk: Dictionary = pickups[i]
		var p: Vector2 = pk["p"]
		p.y += speed * 0.94 * dt
		pk["p"] = p
		if p.distance_to(cart) < 68.0:
			if int(pk["kind"]) == 1:
				jars = mini(3, jars + 1)
				stress = maxf(0.0, stress - 40.0)
				add_score(30)
				popup(p + Vector2(0, -64), "JAR RESTORED!", Color(1.0, 0.85, 0.35))
				sfx("levelup", 1.1)
			else:
				orders += 1
				add_score(60)
				popup(p + Vector2(0, -64), "ORDER +60", Color(0.65, 1.0, 0.60))
				sfx("collect", 1.0 + float(orders % 5) * 0.05)
			burst(p, Color(0.65, 1.0, 0.60), 16, 250.0)
			pickups.remove_at(i)
		elif p.y > H() + 70.0:
			pickups.remove_at(i)
		i -= 1

func hud_text() -> String:
	return "%dm  Tips %d" % [int(distance_m), tips]

# ---------------------------------------------------------------- drawing
func draw_game(c: Control) -> void:
	_draw_aisle(c)
	_draw_stalls(c)
	for pk_v in pickups:
		var pk: Dictionary = pk_v
		_draw_pickup(c, pk["p"], int(pk["kind"]))
	for cr_v in crates:
		var cr: Dictionary = cr_v
		_draw_crate(c, cr["p"])
	# shoppers back-to-front
	var sorted: Array = shoppers.duplicate()
	sorted.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return (a["p"] as Vector2).y < (b["p"] as Vector2).y)
	for sh_v in sorted:
		var sh: Dictionary = sh_v
		_draw_shopper(c, sh)
	_draw_cart(c)
	_draw_jar_panel(c)

func _draw_aisle(c: Control) -> void:
	c.draw_rect(Rect2(0, 0, W(), H()), Color(0.42, 0.36, 0.30))
	# cobble rows scrolling with the cart
	var row_h: float = 64.0
	var off: float = fmod(distance_m * 55.0, row_h * 2.0)
	var row_i: int = 0
	var y: float = -row_h * 2.0 + off
	while y < H() + row_h:
		var shade: Color = Color(0.48, 0.41, 0.34) if row_i % 2 == 0 else Color(0.44, 0.38, 0.32)
		c.draw_rect(Rect2(96, y, W() - 192, row_h - 5), shade)
		for k in 5:
			var cx: float = 150.0 + float(k) * 105.0 + (52.0 if row_i % 2 == 0 else 0.0)
			c.draw_arc(Vector2(cx, y + row_h * 0.5), 26.0, 0, TAU, 18,
				Color(0, 0, 0, 0.10), 3.0, true)
		y += row_h
		row_i += 1
	# aisle edge kerbs
	c.draw_rect(Rect2(92, 0, 8, H()), Color(0.85, 0.72, 0.45))
	c.draw_rect(Rect2(W() - 100, 0, 8, H()), Color(0.85, 0.72, 0.45))
	# bunting strung across the aisle, scrolling past overhead
	var bunt_off: float = fmod(distance_m * 55.0, 460.0)
	for b in 4:
		var by: float = -140.0 + bunt_off + float(b) * 460.0
		if by < 96.0 or by > H() + 60.0:
			continue
		var pts := PackedVector2Array()
		for k in 13:
			var t: float = float(k) / 12.0
			pts.append(Vector2(96.0 + t * (W() - 192.0),
				by + sin(t * PI) * 44.0))
		c.draw_polyline(pts, Color(0, 0, 0, 0.35), 3.0, true)
		for k in 11:
			var t2: float = (float(k) + 0.5) / 12.0
			var bp := Vector2(96.0 + t2 * (W() - 192.0), by + sin(t2 * PI) * 44.0)
			var col: Color = shopper_cols[(k + b * 3) % shopper_cols.size()]
			c.draw_polygon(PackedVector2Array([bp + Vector2(-17, 0),
				bp + Vector2(17, 0), bp + Vector2(0, 34)]),
				PackedColorArray([Color(col, 0.85)]))

func _draw_stalls(c: Control) -> void:
	# stall fronts scrolling down both sides of the aisle
	for side in 2:
		var x0: float = 0.0 if side == 0 else W() - 96.0
		var seg: int = 0
		var y: float = -190.0 + stall_off
		while y < H() + 40.0:
			var awn: Color = accent2() if (seg + side) % 2 == 0 else accent()
			c.draw_rect(Rect2(x0, y, 96, 182), Color(0.36, 0.25, 0.17))
			# striped awning jutting over the kerb
			for s_i in 4:
				var sx: float = x0 + float(s_i) * 24.0
				var stripe: Color = awn if s_i % 2 == 0 else Color(0.98, 0.94, 0.86)
				var tip_x: float = sx + (30.0 if side == 0 else -6.0)
				c.draw_polygon(PackedVector2Array([
					Vector2(sx, y + 8), Vector2(sx + 24, y + 8),
					Vector2(tip_x + 24, y + 62), Vector2(tip_x, y + 62)]),
					PackedColorArray([stripe]))
			# produce piles on the counter
			for k in 6:
				var px: float = x0 + 20.0 + float(k % 3) * 28.0
				var py: float = y + 96.0 + float(k / 3) * 40.0
				var col: Color = shopper_cols[(k + seg * 2 + side * 3) % shopper_cols.size()]
				c.draw_circle(Vector2(px, py), 15.0, col.darkened(0.12))
				c.draw_circle(Vector2(px - 5, py - 5), 5.0, Color(1, 1, 1, 0.45))
			c.draw_rect(Rect2(x0, y + 156, 96, 14), Color(0.50, 0.36, 0.22))
			y += 190.0
			seg += 1

func _draw_pickup(c: Control, p: Vector2, kind: int) -> void:
	var bob: float = sin(time_alive * 5.0 + p.x * 0.05) * 5.0
	var q: Vector2 = p + Vector2(0, bob)
	c.draw_circle(q, 40.0, Color(1.0, 0.88, 0.40, 0.28))
	if kind == 1:
		_draw_jar(c, q + Vector2(0, 6), 1.25, Color(1.0, 0.78, 0.25), false)
		c.draw_polygon(star_points(q + Vector2(26, -30), 15, 7),
			PackedColorArray([Color(1.0, 0.88, 0.40)]))
	else:
		# produce order crate with apples and greens
		rrect(c, Rect2(q - Vector2(36, 22), Vector2(72, 48)), 9,
			Color(0.62, 0.44, 0.26), Color(0.42, 0.29, 0.16), 3)
		c.draw_line(q + Vector2(-36, -2), q + Vector2(36, -2),
			Color(0.42, 0.29, 0.16), 4.0, true)
		c.draw_circle(q + Vector2(-18, -26), 15.0, Color(0.92, 0.30, 0.28))
		c.draw_circle(q + Vector2(4, -32), 16.0, Color(0.98, 0.62, 0.20))
		c.draw_circle(q + Vector2(24, -24), 14.0, Color(0.45, 0.85, 0.40))
		c.draw_circle(q + Vector2(-23, -31), 4.5, Color(1, 1, 1, 0.7))

func _draw_crate(c: Control, p: Vector2) -> void:
	c.draw_polygon(_ellipse_pts(p + Vector2(0, 34), 48, 13),
		PackedColorArray([Color(0, 0, 0, 0.22)]))
	rrect(c, Rect2(p - Vector2(44, 40), Vector2(88, 80)), 10,
		Color(0.66, 0.48, 0.29), Color(0.44, 0.30, 0.17), 4)
	c.draw_line(p + Vector2(-44, -40), p + Vector2(44, 40), Color(0.50, 0.35, 0.20), 7.0, true)
	c.draw_line(p + Vector2(44, -40), p + Vector2(-44, 40), Color(0.50, 0.35, 0.20), 7.0, true)
	c.draw_circle(p + Vector2(-16, -46), 15.0, Color(0.92, 0.30, 0.28))
	c.draw_circle(p + Vector2(14, -50), 16.0, Color(0.98, 0.75, 0.28))
	c.draw_circle(p + Vector2(-1, -58), 13.0, Color(0.55, 0.85, 0.45))

func _ellipse_pts(centre: Vector2, rx: float, ry: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in 22:
		var a: float = float(i) / 22.0 * TAU
		pts.append(centre + Vector2(cos(a) * rx, sin(a) * ry))
	return pts

func _draw_shopper(c: Control, sh: Dictionary) -> void:
	var p: Vector2 = sh["p"]
	var seed_v: float = float(sh["seed"])
	var col: Color = shopper_cols[int(seed_v) % shopper_cols.size()]
	var hit: bool = bool(sh["hit"])
	var walk: float = sin(time_alive * 9.0 + seed_v * 3.0)
	var tilt: float = 0.35 if hit else walk * 0.05
	c.draw_polygon(_ellipse_pts(p + Vector2(0, 40), 34, 11),
		PackedColorArray([Color(0, 0, 0, 0.22)]))
	# legs
	var leg_col := Color(0.30, 0.28, 0.38)
	c.draw_line(p + Vector2(-11, 22), p + Vector2(-13 + walk * 9.0, 44), leg_col, 11.0, true)
	c.draw_line(p + Vector2(11, 22), p + Vector2(13 - walk * 9.0, 44), leg_col, 11.0, true)
	# body (top-down-ish torso leaning with the walk)
	var lean: Vector2 = Vector2(sin(tilt) * 26.0, 0)
	rrect(c, Rect2(p + lean - Vector2(27, 26), Vector2(54, 58)), 22,
		col, col.darkened(0.28), 3)
	# arms + shopping basket
	var arm_swing: float = walk * 8.0
	c.draw_line(p + lean + Vector2(-26, -8), p + lean + Vector2(-38, 14 - arm_swing), col.darkened(0.15), 11.0, true)
	c.draw_line(p + lean + Vector2(26, -8), p + lean + Vector2(38, 14 + arm_swing), col.darkened(0.15), 11.0, true)
	rrect(c, Rect2(p + lean + Vector2(26, 12 + arm_swing), Vector2(30, 24)), 6,
		Color(0.72, 0.55, 0.33), Color(0.50, 0.37, 0.20), 3)
	c.draw_circle(p + lean + Vector2(41, 14 + arm_swing), 8.0, Color(0.92, 0.30, 0.28))
	# head + hat
	var head: Vector2 = p + lean + Vector2(0, -38)
	c.draw_circle(head, 19.0, Color(0.96, 0.78, 0.62))
	c.draw_arc(head + Vector2(0, -3), 20.0, PI, TAU, 20,
		shopper_cols[(int(seed_v) + 3) % shopper_cols.size()], 10.0, true)
	c.draw_circle(head + Vector2(-7, 2), 3.0, Color(0.20, 0.16, 0.14))
	c.draw_circle(head + Vector2(7, 2), 3.0, Color(0.20, 0.16, 0.14))
	if hit:
		c.draw_polygon(star_points(head + Vector2(-26, -26), 13, 6),
			PackedColorArray([Color(1.0, 0.88, 0.40)]))
		c.draw_polygon(star_points(head + Vector2(28, -18), 10, 5),
			PackedColorArray([Color(1.0, 0.88, 0.40)]))

func _draw_jar(c: Control, p: Vector2, sc: float, jam: Color, cracked: bool) -> void:
	# glass jar with jam fill and a checked cloth lid
	rrect(c, Rect2(p - Vector2(17, 24) * sc, Vector2(34, 46) * sc), int(9.0 * sc),
		Color(0.88, 0.96, 1.0, 0.92), Color(0.55, 0.72, 0.82), 3)
	rrect(c, Rect2(p - Vector2(13, 8) * sc, Vector2(26, 27) * sc), int(7.0 * sc), jam)
	rrect(c, Rect2(p - Vector2(19, 32) * sc, Vector2(38, 13) * sc), int(6.0 * sc),
		Color(0.95, 0.40, 0.38), Color(0.72, 0.26, 0.24), 2)
	c.draw_line(p + Vector2(-8, -18) * sc, p + Vector2(-8, 12) * sc,
		Color(1, 1, 1, 0.75), 4.0 * sc, true)
	if cracked:
		var crack := PackedVector2Array([p + Vector2(-12, -16) * sc,
			p + Vector2(-3, -4) * sc, p + Vector2(-10, 6) * sc,
			p + Vector2(-1, 17) * sc])
		c.draw_polyline(crack, Color(0.25, 0.35, 0.45), 2.5, true)
		c.draw_line(p + Vector2(-3, -4) * sc, p + Vector2(9, -10) * sc,
			Color(0.25, 0.35, 0.45), 2.5, true)

func _draw_cart(c: Control) -> void:
	var lean: float = clampf(cart_vx * 0.045, -26.0, 26.0)
	var blink: bool = invuln_t > 0.0 and int(time_alive * 14.0) % 2 == 0
	c.draw_polygon(_ellipse_pts(cart + Vector2(0, 62), 74, 17),
		PackedColorArray([Color(0, 0, 0, 0.26)]))
	# handles trailing toward the player
	c.draw_line(cart + Vector2(-40, 34), cart + Vector2(-52, 96), Color(0.42, 0.30, 0.18), 10.0, true)
	c.draw_line(cart + Vector2(40, 34), cart + Vector2(52, 96), Color(0.42, 0.30, 0.18), 10.0, true)
	c.draw_line(cart + Vector2(-52, 96), cart + Vector2(52, 96), Color(0.55, 0.40, 0.24), 11.0, true)
	# wheels with spinning spokes
	for side in [-1.0, 1.0]:
		var wp: Vector2 = cart + Vector2(side * 66.0, 34.0)
		c.draw_circle(wp, 27.0, Color(0.25, 0.20, 0.16))
		c.draw_circle(wp, 19.0, Color(0.72, 0.55, 0.34))
		for k in 3:
			var a: float = distance_m * 2.4 + float(k) * TAU / 3.0
			c.draw_line(wp, wp + Vector2(cos(a), sin(a)) * 17.0,
				Color(0.42, 0.30, 0.18), 5.0, true)
		c.draw_circle(wp, 6.0, Color(0.35, 0.26, 0.17))
	if blink:
		return
	# wooden cart body, top leaning into the turn
	var body := PackedVector2Array([
		cart + Vector2(-62 + lean, -58), cart + Vector2(62 + lean, -58),
		cart + Vector2(54, 44), cart + Vector2(-54, 44)])
	c.draw_polygon(body, PackedColorArray([Color(0.70, 0.50, 0.30)]))
	var outline := PackedVector2Array(body)
	outline.append(body[0])
	c.draw_polyline(outline, Color(0.46, 0.32, 0.19), 5.0, true)
	for k in 3:
		var yy: float = -30.0 + float(k) * 28.0
		var lx: float = lean * (44.0 - yy) / 102.0
		c.draw_line(cart + Vector2(-58 + lx, yy), cart + Vector2(58 + lx, yy),
			Color(0.54, 0.38, 0.22), 4.0, true)
	# produce piled behind the jars
	c.draw_circle(cart + Vector2(-38 + lean, -52), 19.0, Color(0.45, 0.85, 0.40))
	c.draw_circle(cart + Vector2(38 + lean, -52), 19.0, Color(0.98, 0.62, 0.20))
	c.draw_circle(cart + Vector2(0 + lean, -62), 20.0, Color(0.92, 0.30, 0.28))
	# the three jam jars, wobbling harder as stress climbs
	var wob: float = stress / 100.0 * 7.0
	for j in 3:
		var jp: Vector2 = cart + Vector2(-38.0 + float(j) * 38.0 + lean, -6.0)
		jp.x += sin(time_alive * 16.0 + float(j) * 2.1) * wob
		if j < jars:
			var cracked: bool = j == jars - 1 and stress > 45.0
			_draw_jar(c, jp, 1.0, jam_cols[j], cracked)
		else:
			# empty slot with a few shards
			c.draw_polygon(PackedVector2Array([jp + Vector2(-14, 20),
				jp + Vector2(-4, 2), jp + Vector2(4, 20)]),
				PackedColorArray([Color(0.80, 0.92, 0.98, 0.8)]))
			c.draw_polygon(PackedVector2Array([jp + Vector2(2, 20),
				jp + Vector2(12, 6), jp + Vector2(16, 20)]),
				PackedColorArray([Color(0.70, 0.85, 0.92, 0.8)]))

func _draw_jar_panel(c: Control) -> void:
	# jar icons + stress meter, clear of the pause button (top right)
	var panel := Rect2(24, 100, 330, 72)
	var border: Color = Color(1.0, 0.45, 0.38) if stress > 72.0 and int(time_alive * 6.0) % 2 == 0 else Color(1, 1, 1, 0.35)
	rrect(c, panel, 20, Color(0.08, 0.20, 0.16, 0.88), border, 3)
	for j in 3:
		var jp := Vector2(58.0 + float(j) * 42.0, 140.0)
		if j < jars:
			_draw_jar(c, jp, 0.78, jam_cols[j], j == jars - 1 and stress > 45.0)
		else:
			c.draw_arc(jp, 15.0, 0, TAU, 20, Color(1, 1, 1, 0.30), 3.0, true)
			c.draw_line(jp + Vector2(-10, -10), jp + Vector2(10, 10),
				Color(1.0, 0.50, 0.42, 0.8), 4.0, true)
	dtext(c, "JAR STRESS", Vector2(258, 122), 19, Color(1, 1, 1, 0.92))
	var bar := Rect2(186, 138, 148, 18)
	rrect(c, bar, 9, Color(0, 0, 0, 0.45))
	var fill_col: Color = Color(0.45, 0.90, 0.45).lerp(Color(0.98, 0.35, 0.28),
		clampf(stress / 100.0, 0.0, 1.0))
	if stress > 1.0:
		rrect(c, Rect2(bar.position, Vector2(bar.size.x * stress / 100.0, 18)), 9, fill_col)

# ---------------------------------------------------------------- bot
func selftest_step(_i: int) -> void:
	if finished:
		return
	# pick the aisle position with the most clearance ahead, favouring
	# produce when it is safe; move the target gently so jars stay calm
	if stress > 55.0:
		press(Vector2(cart.x, cart.y + 120.0))
		return
	var best_x: float = cart.x
	var best_score: float = -1e9
	var cand: float = AISLE_L + 22.0
	while cand <= AISLE_R - 20.0:
		var clear: float = 1e9
		for sh_v in shoppers:
			var sh: Dictionary = sh_v
			if bool(sh["hit"]):
				continue
			var p: Vector2 = sh["p"]
			if p.y < cart.y + 30.0 and p.y > cart.y - 640.0:
				var ahead: float = clampf((cart.y - p.y) / 640.0, 0.0, 1.0)
				clear = minf(clear, absf(p.x - cand) + ahead * 90.0)
		for cr_v in crates:
			var cr: Dictionary = cr_v
			var p2: Vector2 = cr["p"]
			if p2.y < cart.y + 30.0 and p2.y > cart.y - 640.0:
				clear = minf(clear, absf(p2.x - cand) + 30.0)
		var sc: float = minf(clear, 260.0) - absf(cand - cart.x) * 0.22
		for pk_v in pickups:
			var pk: Dictionary = pk_v
			var p3: Vector2 = pk["p"]
			if p3.y < cart.y and p3.y > cart.y - 520.0 and clear > 130.0:
				sc -= absf(p3.x - cand) * 0.35
		if sc > best_score:
			best_score = sc
			best_x = cand
		cand += 44.0
	# gentle target movement: at most 30px per step keeps stress low
	var step_x: float = clampf(best_x - target_x, -30.0, 30.0)
	press(Vector2(target_x + step_x, cart.y + 120.0))

# Menu motif (extracted verbatim from core draw_menu_art, "marketcart" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	# market cart: striped awning, produce and jam jars aboard,
	# big spoked wheels, tip coins either side
	for mkc_k in 9:
		var mkc_t := float(mkc_k) / 8.0
		var mkc_bp := center + Vector2(-168.0 + mkc_t * 336.0,
			-150.0 + sin(mkc_t * PI) * 24.0)
		c.draw_polygon(PackedVector2Array([mkc_bp + Vector2(-15, 0),
			mkc_bp + Vector2(15, 0), mkc_bp + Vector2(0, 24)]),
			PackedColorArray([accent() if mkc_k % 2 == 0 else accent2()]))
	# awning poles + striped canopy
	c.draw_line(center + Vector2(-118, -96), center + Vector2(-104, 6),
		Color(0.42, 0.30, 0.18), 9.0, true)
	c.draw_line(center + Vector2(118, -96), center + Vector2(104, 6),
		Color(0.42, 0.30, 0.18), 9.0, true)
	for mkc_k in 6:
		var mkc_x := -132.0 + float(mkc_k) * 44.0
		var mkc_col: Color = accent2() if mkc_k % 2 == 0 else Color(0.98, 0.94, 0.86)
		c.draw_polygon(PackedVector2Array([
			center + Vector2(mkc_x, -128), center + Vector2(mkc_x + 44, -128),
			center + Vector2(mkc_x + 56, -78), center + Vector2(mkc_x - 12, -78)]),
			PackedColorArray([mkc_col]))
	# produce piled under the canopy
	c.draw_circle(center + Vector2(-72, -52), 30.0, Color(0.45, 0.85, 0.40))
	c.draw_circle(center + Vector2(0, -64), 34.0, Color(0.92, 0.30, 0.28))
	c.draw_circle(center + Vector2(72, -52), 30.0, Color(0.98, 0.62, 0.20))
	c.draw_circle(center + Vector2(-82, -62), 8.0, Color(1, 1, 1, 0.55))
	c.draw_circle(center + Vector2(-12, -76), 9.0, Color(1, 1, 1, 0.55))
	# wooden cart body with slats
	rrect(c, Rect2(center + Vector2(-112, -34), Vector2(224, 104)), 16,
		Color(0.70, 0.50, 0.30), Color(0.46, 0.32, 0.19), 5)
	for mkc_k in 3:
		var mkc_y := 2.0 + float(mkc_k) * 30.0
		c.draw_line(center + Vector2(-104, mkc_y), center + Vector2(104, mkc_y),
			Color(0.54, 0.38, 0.22), 5.0, true)
	# three jam jars riding on the cart front
	var mkc_jams: Array[Color] = [Color(0.90, 0.25, 0.35),
		Color(0.98, 0.55, 0.20), Color(0.65, 0.30, 0.85)]
	for mkc_k in 3:
		var mkc_jp := center + Vector2(-56.0 + float(mkc_k) * 56.0, 30.0)
		mkc_jp.x += sin(time_alive * 3.0 + float(mkc_k) * 2.1) * 3.0
		rrect(c, Rect2(mkc_jp - Vector2(19, 26), Vector2(38, 50)), 10,
			Color(0.88, 0.96, 1.0, 0.94), Color(0.55, 0.72, 0.82), 3)
		rrect(c, Rect2(mkc_jp - Vector2(14, 8), Vector2(28, 29)), 8,
			mkc_jams[mkc_k])
		rrect(c, Rect2(mkc_jp - Vector2(21, 35), Vector2(42, 14)), 7,
			Color(0.95, 0.40, 0.38), Color(0.72, 0.26, 0.24), 2)
	# handles + big spoked wheels
	c.draw_line(center + Vector2(-58, 66), center + Vector2(-72, 116),
		Color(0.42, 0.30, 0.18), 10.0, true)
	c.draw_line(center + Vector2(58, 66), center + Vector2(72, 116),
		Color(0.42, 0.30, 0.18), 10.0, true)
	for mkc_side in [-1.0, 1.0]:
		var mkc_wp := center + Vector2(mkc_side * 104.0, 84.0)
		c.draw_circle(mkc_wp, 34.0, Color(0.25, 0.20, 0.16))
		c.draw_circle(mkc_wp, 24.0, Color(0.72, 0.55, 0.34))
		for mkc_k in 3:
			var mkc_a := time_alive * 1.6 + float(mkc_k) * TAU / 3.0
			c.draw_line(mkc_wp, mkc_wp + Vector2(cos(mkc_a), sin(mkc_a)) * 21.0,
				Color(0.42, 0.30, 0.18), 6.0, true)
		c.draw_circle(mkc_wp, 8.0, Color(0.35, 0.26, 0.17))
	# tip coins
	for mkc_side in [-1.0, 1.0]:
		var mkc_cp := center + Vector2(mkc_side * 158.0, -18.0
			+ sin(time_alive * 2.6 + mkc_side) * 8.0)
		c.draw_circle(mkc_cp, 24.0, Color(1.0, 0.85, 0.35))
		c.draw_arc(mkc_cp, 24.0, 0, TAU, 28, Color(0.78, 0.58, 0.14), 4.0, true)
		c.draw_polygon(star_points(mkc_cp, 13, 6),
			PackedColorArray([Color(0.78, 0.58, 0.14)]))
