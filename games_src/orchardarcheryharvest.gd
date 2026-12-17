# Orchard Archery Harvest — knock apples out of the trees with a bow.
# Branches and trunks stop arrows dead, so pick a clean line through the
# canopy. A knocked apple falls, bounces and rolls along the grass: pin
# it to the ground with your next arrow while it is still rolling for a
# big bonus, or let it settle for the plain harvest value. Golden
# apples pay double. Fill the harvest quota before the quiver empties.
extends "res://scripts/core.gd"

var trees: Array = []        # {x: float, canopy: Vector2, seed: int}
var branches: Array = []     # {a: Vector2, b: Vector2, wob: float}
var apples: Array = []       # {p, v, state, gold, spin, phase}
var harvested: int = 0
var quota: int = 6
var arrows_left: int = 11
var arrow: Dictionary = {}   # flying {p, v}
var stuck: Dictionary = {}   # {p, ang, t} arrow lodged in branch/ground
var aiming: bool = false
var aim_from := Vector2.ZERO
var aim_to := Vector2.ZERO
var chain: int = 0
var best_chain: int = 0
var pins: int = 0
var clock: float = 0.0       # own clock: sway/wobble freeze on pause
var end_t: float = -1.0
var end_win: bool = false
var msg: String = ""
var msg_t: float = 0.0
var bot_cooldown: int = 0

const GRAV := 640.0

func game_config() -> Dictionary:
	return {
		"title": "Orchard Archery Harvest",
		"subtitle": "Knock them down. Pin the roll.",
		"howto": "Drag back from the bow to aim, then release to loose the arrow. Gravity pulls it down, so arc your shots into the canopy.\n\nHit an apple to knock it out of the tree — but branches and trunks stop arrows dead and break your chain, so pick a clean line through the leaves.\n\nA fallen apple bounces and rolls along the grass. Pin it with your next arrow while it is still rolling for a big bonus, or let it settle for the plain harvest value. Golden apples pay double. Fill the harvest quota before your arrows run out; higher levels pack in more branches and faster rolls.",
		"hint": "Knock apples, pin the roll!",
		"motif": "orchardarchery",
		"has_levels": true,
		"bg_top": Color(0.45, 0.78, 0.95), "bg_bot": Color(0.62, 0.88, 0.55),
		"accent": Color(0.90, 0.22, 0.20), "accent2": Color(0.22, 0.62, 0.30),
		"panel": Color(0.10, 0.32, 0.18, 0.95),
	}

func _bow() -> Vector2:
	return Vector2(188.0, H() - 232.0)

func _ground_y() -> float:
	return H() - 104.0

func _dy() -> float:
	# Scene anchor: canopy/trunk/apple Y were authored for the 1280x720
	# base, but bow/ground follow H(). With stretch=expand a taller
	# viewport (tablet, square window) drops the bow hundreds of px
	# below the fixed canopy, making searched/human lines unreachable.
	# Shift the whole tree scene down with H() so geometry is identical
	# at every aspect.
	return maxf(0.0, H() - 720.0)

func _apple_r() -> float:
	return 26.0 - minf(float(level), 6.0) * 1.2

func _seg_dist(p: Vector2, a: Vector2, b: Vector2) -> float:
	var ab := b - a
	var tt: float = clampf((p - a).dot(ab) / maxf(ab.length_squared(), 0.001), 0.0, 1.0)
	return p.distance_to(a + ab * tt)

func reset_game() -> void:
	trees.clear()
	branches.clear()
	apples.clear()
	arrow.clear()
	stuck.clear()
	aiming = false
	harvested = 0
	chain = 0
	best_chain = 0
	pins = 0
	clock = 0.0
	end_t = -1.0
	msg = ""
	msg_t = 0.0
	bot_cooldown = 10
	quota = mini(3 + level, 7)
	arrows_left = quota + 12
	var r := RandomNumberGenerator.new()
	r.seed = 12500 + level * 613
	var tree_xs: Array = [618.0, 892.0, 1146.0]
	for ti in 3:
		var tx: float = float(tree_xs[ti]) + r.randf_range(-18.0, 18.0)
		var canopy := Vector2(tx, 292.0 + _dy() + r.randf_range(-22.0, 22.0))
		trees.append({"x": tx, "canopy": canopy, "seed": r.randi() % 997})
		# branches reach out of the trunk top through the canopy: these
		# are the obstacles a careless line will thud into
		var n_br: int = 3 + (1 if level >= 4 else 0)
		var ends: Array = [Vector2(-138, -96), Vector2(128, -128),
			Vector2(-52, -178), Vector2(146, -34), Vector2(-152, -18)]
		for bi in n_br:
			var e: Vector2 = ends[(bi + ti) % ends.size()]
			e += Vector2(r.randf_range(-16.0, 16.0), r.randf_range(-14.0, 14.0))
			branches.append({"a": Vector2(tx, 438.0 + _dy()),
				"b": canopy + e * 0.78 + Vector2(0, 52), "wob": 0.0})
	# apples hang around the canopy edges, kept clear of branch lines so
	# every apple has at least one clean shooting line
	var total: int = quota + 3
	var tries := 0
	while apples.size() < total and tries < 4000:
		tries += 1
		var tree: Dictionary = trees[tries % 3]
		var canopy2: Vector2 = tree["canopy"]
		var ang: float = r.randf_range(2.35, 4.35) if tries % 2 == 0 else r.randf_range(-2.85, 0.55)
		var rad: float = r.randf_range(88.0, 142.0)
		var p: Vector2 = canopy2 + Vector2(cos(ang) * rad, sin(ang) * rad * 0.82)
		p.x = clampf(p.x, 452.0, W() - 52.0)
		p.y = clampf(p.y, 168.0 + _dy(), 478.0 + _dy())
		var ok := true
		for ap in apples:
			if p.distance_to(ap["p"]) < 74.0:
				ok = false
		for br in branches:
			if _seg_dist(p, br["a"], br["b"]) < 54.0:
				ok = false
		if ok:
			apples.append({"p": p, "v": Vector2.ZERO, "state": "tree",
				"gold": apples.size() % 4 == 3, "spin": 0.0,
				"phase": r.randf() * TAU})
	if apples.size() < total:
		# fallback ring spots so the quota is always reachable
		for tree2 in trees:
			var canopy3: Vector2 = tree2["canopy"]
			for k in 6:
				if apples.size() >= total:
					break
				var fa: float = -2.6 + float(k) * 0.52
				var fp: Vector2 = canopy3 + Vector2(cos(fa) * 128.0,
					sin(fa) * 104.0)
				fp.x = clampf(fp.x, 452.0, W() - 52.0)
				fp.y = clampf(fp.y, 168.0 + _dy(), 478.0 + _dy())
				var clear := true
				for ap2 in apples:
					if fp.distance_to(ap2["p"]) < 62.0:
						clear = false
				if clear:
					apples.append({"p": fp, "v": Vector2.ZERO,
						"state": "tree", "gold": apples.size() % 4 == 3,
						"spin": 0.0, "phase": r.randf() * TAU})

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
	var power := clampf(pull.length() * 5.4, 280.0, 1500.0)
	var dirv := pull.normalized()
	if dirv.x < 0.12:
		dirv.x = 0.12
		dirv = dirv.normalized()
	arrow = {"p": _bow() + Vector2(6, -52) + dirv * 42.0, "v": dirv * power}
	arrows_left -= 1
	sfx("shoot", 0.85)

func _apple_phys(p: Vector2, v: Vector2, dt: float) -> Array:
	# one step of a fallen apple: gravity, ground bounce, roll friction,
	# fence bounce. Shared by the live apples and the bot's pin forecast.
	# Returns [pos, vel, event] with event "", "bounce" or "settled".
	var floor_y: float = _ground_y() - _apple_r() + 6.0
	v.y += GRAV * dt
	p += v * dt
	var event := ""
	if p.y >= floor_y:
		p.y = floor_y
		if v.y > 210.0:
			v.y = -v.y * 0.46
			v.x *= 0.84
			event = "bounce"
		else:
			v.y = 0.0
			var fric: float = 56.0 + float(mini(level, 10)) * 5.0  # Patch 10: cap roll friction
			v.x = move_toward(v.x, 0.0, fric * dt)
			if absf(v.x) < 26.0:
				v.x = 0.0
				event = "settled"
	if p.x > W() - 58.0:
		p.x = W() - 58.0
		v.x = -absf(v.x) * 0.55
	if p.x < 336.0:
		p.x = 336.0
		v.x = absf(v.x) * 0.55
	return [p, v, event]

func _falling_count() -> int:
	var n := 0
	for ap in apples:
		if str(ap["state"]) == "falling":
			n += 1
	return n

func tick_game(delta: float) -> void:
	clock += delta
	msg_t = maxf(0.0, msg_t - delta)
	for br in branches:
		br["wob"] = maxf(0.0, float(br["wob"]) - delta * 2.4)
	if not stuck.is_empty():
		stuck["t"] = float(stuck["t"]) - delta
		if float(stuck["t"]) <= 0.0:
			stuck.clear()
	if end_t >= 0.0:
		end_t -= delta
		if end_t < 0.0:
			if end_win:
				game_over(true, "Harvest filled: %d apples, %d pinned, best chain x%d." \
					% [harvested, pins, best_chain])
			else:
				game_over(false, "Harvested %d of %d apples. Best chain x%d." \
					% [harvested, quota, best_chain])
		return
	# fallen apples bounce and roll whether or not an arrow is flying
	for ap in apples:
		if str(ap["state"]) != "falling":
			continue
		var res := _apple_phys(ap["p"], ap["v"], delta)
		ap["p"] = res[0]
		ap["v"] = res[1]
		ap["spin"] = float(ap["spin"]) + (res[1] as Vector2).x * delta / _apple_r()
		if str(res[2]) == "bounce":
			sfx("bounce", 0.75)
			burst(ap["p"] + Vector2(0, _apple_r() * 0.7),
				Color(0.55, 0.80, 0.42), 5, 110.0)
		elif str(res[2]) == "settled":
			_collect(ap, false)
	if not arrow.is_empty():
		_step_arrow(delta)
	_check_end()

func _step_arrow(delta: float) -> void:
	var steps := 4
	for s in steps:
		if arrow.is_empty():
			return
		var dt := delta / float(steps)
		var p: Vector2 = arrow["p"]
		var v: Vector2 = arrow["v"]
		v.y += GRAV * dt
		p += v * dt
		arrow["p"] = p
		arrow["v"] = v
		# rolling apples first: a pin beats everything else on the line
		for ap in apples:
			if str(ap["state"]) == "falling" \
					and p.distance_to(ap["p"]) <= _apple_r() + 9.0:
				arrow.clear()
				_collect(ap, true)
				return
		for ap in apples:
			if str(ap["state"]) == "tree" \
					and p.distance_to(_apple_pos(ap)) <= _apple_r() + 7.0:
				arrow.clear()
				_knock(ap, v)
				return
		for br in branches:
			if _seg_dist(p, br["a"], br["b"]) < 11.0:
				stuck = {"p": p, "ang": v.angle(), "t": 1.25}
				arrow.clear()
				br["wob"] = 1.0
				chain = 0
				msg = "✕ Thud — into a branch!"
				msg_t = 1.6
				sfx("hit", 0.65)
				buzz(34)
				do_shake(5.0)
				burst(p, Color(0.45, 0.72, 0.34), 12, 190.0)
				return
		for tr in trees:
			var tx: float = float(tr["x"])
			if _seg_dist(p, Vector2(tx, 395.0 + _dy()), Vector2(tx, 455.0 + _dy())) < 24.0:
				stuck = {"p": p, "ang": v.angle(), "t": 1.25}
				arrow.clear()
				chain = 0
				msg = "✕ Into the trunk!"
				msg_t = 1.6
				sfx("hit", 0.6)
				buzz(34)
				do_shake(5.0)
				return
		if p.y >= _ground_y() + 4.0:
			stuck = {"p": Vector2(p.x, _ground_y() + 2.0), "ang": v.angle(), "t": 1.1}
			arrow.clear()
			chain = 0
			msg = "Into the grass…"
			msg_t = 1.4
			sfx("fail", 1.15)
			return
		if p.x > W() + 50.0 or p.x < -50.0 or p.y < -160.0:
			arrow.clear()
			chain = 0
			msg = "Over the fence…"
			msg_t = 1.4
			sfx("fail", 1.15)
			return

func _apple_pos(ap: Dictionary) -> Vector2:
	var p: Vector2 = ap["p"]
	if str(ap["state"]) == "tree":
		p += Vector2(sin(clock * 1.3 + float(ap["phase"])) * 3.0,
			cos(clock * 1.1 + float(ap["phase"])) * 2.0)
	return p

func _knock(ap: Dictionary, arrow_v: Vector2) -> void:
	ap["state"] = "falling"
	ap["p"] = _apple_pos(ap)
	ap["v"] = arrow_v * 0.36 + Vector2(26.0, -36.0)
	chain += 1
	best_chain = maxi(best_chain, chain)
	var pts: int = 100 if bool(ap["gold"]) else 60
	pts += 15 * (chain - 1)
	add_score(pts, (ap["p"] as Vector2) + Vector2(0, -52),
		Color(1.0, 0.84, 0.34) if bool(ap["gold"]) else Color(1.0, 0.62, 0.52))
	burst(ap["p"], Color(0.55, 0.80, 0.38), 14, 210.0)
	sfx("pop", 1.0 + float(mini(chain, 6)) * 0.06)
	buzz(24)
	msg = "● Knocked loose — pin the roll!"
	msg_t = 1.7

func _collect(ap: Dictionary, pinned: bool) -> void:
	ap["state"] = "done"
	harvested += 1
	var p: Vector2 = ap["p"]
	if pinned:
		pins += 1
		chain += 1
		best_chain = maxi(best_chain, chain)
		var pts: int = 260 if bool(ap["gold"]) else 160
		pts += 20 * (chain - 1)
		stuck = {"p": p + Vector2(-6, -14), "ang": 0.65, "t": 1.0}
		add_score(pts, p + Vector2(0, -58), Color(1.0, 0.86, 0.36))
		burst(p, Color(1.0, 0.80, 0.34), 24, 300.0)
		sfx("success", 1.05)
		buzz(40)
		msg = "⚑ Pinned mid-roll! Chain x%d" % chain
		msg_t = 1.8
	else:
		var pts2: int = 80 if bool(ap["gold"]) else 40
		add_score(pts2, p + Vector2(0, -52), Color(0.85, 1.0, 0.72))
		burst(p, Color(0.62, 0.88, 0.46), 12, 180.0)
		sfx("collect", 0.95)
		msg = "✓ Settled into the harvest"
		msg_t = 1.5
	if harvested >= quota and end_t < 0.0:
		var bonus: int = arrows_left * 40
		if bonus > 0:
			add_score(bonus, Vector2(W() * 0.62, 210.0), Color(1.0, 0.88, 0.42))
		msg = "★ Quota filled! +%d spare arrows" % bonus
		msg_t = 2.2
		end_win = true
		end_t = 1.4

func _check_end() -> void:
	if end_t >= 0.0 or harvested >= quota:
		return
	if arrows_left <= 0 and arrow.is_empty() and _falling_count() == 0:
		end_win = false
		end_t = 1.15
		msg = "The quiver is empty…"
		msg_t = 1.8

func hud_text() -> String:
	return "Lv%d • Apples %d/%d" % [level, harvested, quota]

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

func _draw_apple(c: Control, ap: Dictionary) -> void:
	var p := _apple_pos(ap)
	var r := _apple_r()
	var gold: bool = bool(ap["gold"])
	var body := Color(1.0, 0.78, 0.22) if gold else accent()
	if str(ap["state"]) == "falling":
		# roll shadow + a pulsing pin ring while it is still moving
		var sh := Vector2(p.x, _ground_y() + 12.0)
		var hgt: float = clampf((sh.y - p.y) / 340.0, 0.0, 1.0)
		c.draw_circle(sh, r * (1.05 - hgt * 0.45), Color(0, 0, 0, 0.20 - hgt * 0.10))
		var pulse: float = 0.5 + 0.5 * sin(clock * 6.0)
		c.draw_arc(p, r + 13.0 + pulse * 5.0, clock * 2.2, clock * 2.2 + PI * 1.3,
			24, Color(1.0, 0.86, 0.36, 0.45 + pulse * 0.45), 4.0, true)
	c.draw_circle(p + Vector2(0, 3), r, body.darkened(0.16))
	c.draw_circle(p, r, body)
	c.draw_circle(p + Vector2(-r * 0.36, -r * 0.38), r * 0.30,
		Color(1, 1, 1, 0.55))
	var spin: float = float(ap["spin"])
	var stem_dir := Vector2(sin(spin), -cos(spin))
	c.draw_line(p + stem_dir * r * 0.72, p + stem_dir * r * 1.22,
		Color(0.42, 0.28, 0.16), 5.0, true)
	var leaf_c: Vector2 = p + stem_dir * r * 1.18 + Vector2(cos(spin), sin(spin)) * r * 0.42
	var leaf_pts := PackedVector2Array()
	for k in 16:
		var a: float = float(k) / 16.0 * TAU
		leaf_pts.append(leaf_c + Vector2(cos(a + spin) * r * 0.52,
			sin(a + spin) * r * 0.24))
	c.draw_polygon(leaf_pts, PackedColorArray([accent2().lightened(0.12)]))
	if gold:
		c.draw_polygon(star_points(p + Vector2(r * 0.34, r * 0.30), 9.0, 4.2),
			PackedColorArray([Color(1.0, 0.95, 0.62)]))

func draw_game(c: Control) -> void:
	var gy := _ground_y()
	# sun and drifting clouds
	var sun := Vector2(112.0, 118.0)
	c.draw_circle(sun, 66.0, Color(1.0, 0.88, 0.45, 0.30))
	c.draw_circle(sun, 42.0, Color(1.0, 0.90, 0.52))
	for i in 4:
		var cx: float = 420.0 + float(i) * 250.0 + sin(clock * 0.16 + float(i) * 1.9) * 22.0
		var cy: float = 72.0 + float(i % 2) * 34.0
		c.draw_circle(Vector2(cx, cy), 30, Color(1, 1, 1, 0.92))
		c.draw_circle(Vector2(cx + 36, cy + 9), 23, Color(1, 1, 1, 0.92))
		c.draw_circle(Vector2(cx - 36, cy + 10), 21, Color(1, 1, 1, 0.92))
	# distant orchard rows on rolling hills
	var hill := PackedVector2Array()
	for x in range(0, int(W()) + 60, 60):
		hill.append(Vector2(x, gy - 92.0 + sin(x * 0.004 + 0.8) * 26.0))
	hill.append(Vector2(W(), H()))
	hill.append(Vector2(0, H()))
	c.draw_polygon(hill, PackedColorArray([Color(0.52, 0.80, 0.46)]))
	for i in 7:
		var bx: float = 70.0 + float(i) * 178.0
		var by: float = gy - 118.0 + sin(bx * 0.004 + 0.8) * 26.0
		c.draw_rect(Rect2(bx - 5, by, 10, 44), Color(0.45, 0.32, 0.20))
		c.draw_circle(Vector2(bx, by - 26), 40, Color(0.36, 0.68, 0.36))
		c.draw_circle(Vector2(bx - 28, by - 6), 28, Color(0.42, 0.74, 0.40))
		c.draw_circle(Vector2(bx + 28, by - 6), 28, Color(0.32, 0.64, 0.34))
		for k in 4:
			c.draw_circle(Vector2(bx + sin(float(i * 7 + k * 3)) * 30.0,
				by - 22.0 + cos(float(i * 5 + k * 4)) * 20.0), 5.5, accent())
	# grass with mow stripes and scattered windfalls
	c.draw_rect(Rect2(0, gy, W(), H() - gy), Color(0.42, 0.76, 0.38))
	for i in 12:
		if i % 2 == 0:
			c.draw_rect(Rect2(float(i) * W() / 12.0, gy, W() / 12.0, H() - gy),
				Color(1, 1, 1, 0.06))
	c.draw_rect(Rect2(0, gy, W(), 7), Color(0.55, 0.86, 0.46))
	for i in 9:
		var wx: float = 380.0 + float((i * 173) % 820)
		c.draw_circle(Vector2(wx, gy + 58.0 + float((i * 37) % 30)), 7.0,
			accent().darkened(0.12))
		c.draw_line(Vector2(wx, gy + 52.0 + float((i * 37) % 30)),
			Vector2(wx + 3, gy + 44.0 + float((i * 37) % 30)),
			Color(0.42, 0.28, 0.16), 3.0, true)
	# picket fence behind the trees
	for x in range(330, int(W()) - 16, 54):
		rrect(c, Rect2(x, gy - 58, 26, 62), 6, Color(0.94, 0.88, 0.74),
			Color(0.76, 0.68, 0.52), 2)
	c.draw_rect(Rect2(322, gy - 40, W() - 322, 9), Color(0.86, 0.79, 0.64))
	# harvest crates at the left of the rolling lane
	for ci in 2:
		var crate := Rect2(238.0 + float(ci) * 4.0, gy + 26.0 - float(ci) * 52.0, 76, 52)
		rrect(c, crate, 7, Color(0.72, 0.52, 0.30), Color(0.50, 0.35, 0.19), 4)
		c.draw_line(crate.position + Vector2(4, 17), crate.position + Vector2(72, 17),
			Color(0.50, 0.35, 0.19), 4.0, true)
		c.draw_line(crate.position + Vector2(4, 35), crate.position + Vector2(72, 35),
			Color(0.50, 0.35, 0.19), 4.0, true)
		for k in 3:
			c.draw_circle(crate.position + Vector2(18 + k * 20, 2), 10.0, accent())
	# trees: trunk, canopy blobs, then branches over the leaves so the
	# blocking lines are always readable, apples on top
	for tr in trees:
		var tx: float = float(tr["x"])
		var canopy: Vector2 = tr["canopy"]
		var seedv: int = int(tr["seed"])
		c.draw_circle(Vector2(tx, gy + 14), 74, Color(0, 0, 0, 0.14))
		var trunk := PackedVector2Array([Vector2(tx - 26, gy + 8),
			Vector2(tx - 13, 418.0 + _dy()), Vector2(tx + 13, 418.0 + _dy()), Vector2(tx + 26, gy + 8)])
		c.draw_polygon(trunk, PackedColorArray([Color(0.48, 0.34, 0.20)]))
		c.draw_line(Vector2(tx - 8, gy - 6), Vector2(tx - 4, 436.0 + _dy()),
			Color(0.38, 0.26, 0.15), 5.0, true)
		c.draw_line(Vector2(tx + 10, gy - 10), Vector2(tx + 6, 452.0 + _dy()),
			Color(0.58, 0.42, 0.26), 5.0, true)
		var blobs: Array = [Vector2(0, -58), Vector2(-86, -8), Vector2(86, -8),
			Vector2(-52, 52), Vector2(52, 52), Vector2(0, 18)]
		for bi in blobs.size():
			var bp: Vector2 = canopy + (blobs[bi] as Vector2)
			var brad: float = 92.0 if bi == 0 else 72.0
			var sway: float = sin(clock * 0.9 + float(seedv + bi * 3)) * 3.0
			c.draw_circle(bp + Vector2(sway, 0), brad, Color(0.24, 0.58, 0.28))
			c.draw_circle(bp + Vector2(sway - 18, -20), brad * 0.62,
				Color(0.34, 0.70, 0.34))
			c.draw_circle(bp + Vector2(sway + 24, 14), brad * 0.45,
				Color(0.20, 0.50, 0.24))
	for br in branches:
		var a: Vector2 = br["a"]
		var b: Vector2 = br["b"]
		var wob: float = float(br["wob"])
		var tip: Vector2 = b + Vector2(sin(clock * 30.0) * wob * 7.0, 0)
		c.draw_line(a, tip, Color(0.40, 0.27, 0.16), 25.0, true)
		c.draw_line(a, tip, Color(0.52, 0.37, 0.22), 15.0, true)
		var mid: Vector2 = a.lerp(tip, 0.62)
		c.draw_line(mid, mid + Vector2(34, -42), Color(0.45, 0.31, 0.19), 10.0, true)
		c.draw_circle(tip, 15.0, Color(0.36, 0.72, 0.36))
		c.draw_circle(mid + Vector2(38, -48), 13.0, Color(0.42, 0.78, 0.40))
	for ap in apples:
		if str(ap["state"]) != "done":
			_draw_apple(c, ap)
	# archer in a straw hat with a quiver
	var bow := _bow()
	c.draw_circle(Vector2(bow.x - 36, gy + 12), 52, Color(0, 0, 0, 0.15))
	c.draw_line(bow + Vector2(-34, -92), bow + Vector2(-30, 8), accent2(), 27.0, true)
	c.draw_line(bow + Vector2(-30, 8), bow + Vector2(-54, 78), Color(0.42, 0.32, 0.22), 17.0, true)
	c.draw_line(bow + Vector2(-30, 8), bow + Vector2(-2, 78), Color(0.42, 0.32, 0.22), 17.0, true)
	rrect(c, Rect2(bow + Vector2(-72, 72), Vector2(34, 13)), 6, Color(0.32, 0.22, 0.14))
	rrect(c, Rect2(bow + Vector2(-20, 72), Vector2(34, 13)), 6, Color(0.32, 0.22, 0.14))
	c.draw_line(bow + Vector2(-62, -96), bow + Vector2(-44, -30),
		Color(0.62, 0.44, 0.26), 17.0, true)
	for qi in 3:
		_draw_arrow(c, bow + Vector2(-66 + qi * 7, -116), -1.15, accent())
	c.draw_circle(bow + Vector2(-34, -118), 27, Color(0.98, 0.80, 0.64))
	c.draw_circle(bow + Vector2(-24, -122), 4.0, Color(0.16, 0.13, 0.12))
	c.draw_arc(bow + Vector2(-20, -108), 8.0, 0.3, 2.4, 12, Color(0.62, 0.36, 0.26), 3.5, true)
	var hat_pts := PackedVector2Array()
	for k in 25:
		var ha: float = float(k) / 24.0 * TAU
		hat_pts.append(bow + Vector2(-34 + cos(ha) * 46.0, -140 + sin(ha) * 11.0))
	c.draw_polygon(hat_pts, PackedColorArray([Color(0.96, 0.82, 0.44)]))
	c.draw_arc(bow + Vector2(-34, -142), 25, PI, TAU, 18, Color(0.90, 0.74, 0.34), 17.0, true)
	c.draw_line(bow + Vector2(-34, -80), bow + Vector2(6, -52), Color(0.98, 0.80, 0.64), 15.0, true)
	var bow_pts := PackedVector2Array()
	for i in 17:
		var t: float = float(i) / 16.0
		var ba: float = lerpf(-1.25, 1.25, t)
		bow_pts.append(bow + Vector2(cos(ba) * 30.0, sin(ba) * 96.0) + Vector2(0, -52))
	c.draw_polyline(bow_pts, Color(0.58, 0.38, 0.20), 8.0, true)
	var pull_back := Vector2.ZERO
	if aiming:
		pull_back = (aim_to - aim_from).limit_length(90.0)
	c.draw_line(bow_pts[0], bow + Vector2(-6, -52) + pull_back * 0.55, Color(1, 1, 1, 0.85), 2.5, true)
	c.draw_line(bow_pts[16], bow + Vector2(-6, -52) + pull_back * 0.55, Color(1, 1, 1, 0.85), 2.5, true)
	if arrow.is_empty() and arrows_left > 0 and end_t < 0.0:
		var ang := -0.18
		if aiming:
			var pull := aim_from - aim_to
			if pull.length() > 8.0:
				ang = pull.angle()
		_draw_arrow(c, bow + Vector2(6, -52) + pull_back * 0.4, ang, accent())
	if aiming:
		var pull2 := aim_from - aim_to
		var power := clampf(pull2.length() * 5.4, 280.0, 1500.0)
		var dirv := pull2.normalized()
		var p: Vector2 = bow + Vector2(6, -52) + dirv * 42.0
		var v: Vector2 = dirv * power
		for i in 16:
			var dt := 0.055
			v.y += GRAV * dt
			p += v * dt
			if p.y > gy:
				break
			c.draw_circle(p, 5.5 - float(i) * 0.24, Color(1, 1, 1, 0.82 - float(i) * 0.045))
		rrect(c, Rect2(bow.x - 96, bow.y + 96, 204, 22), 11, Color(0, 0, 0, 0.45))
		rrect(c, Rect2(bow.x - 92, bow.y + 100, 196.0 * power / 1500.0, 14), 7, accent())
	if not arrow.is_empty():
		var av: Vector2 = arrow["v"]
		_draw_arrow(c, arrow["p"], av.angle(), accent())
	if not stuck.is_empty():
		_draw_arrow(c, stuck["p"], float(stuck["ang"]), accent2())
	if msg_t > 0.0 and msg != "":
		rrect(c, Rect2(W() / 2 - 330, 104, 660, 58), 29, Color(0, 0, 0, 0.48))
		dtext(c, msg, Vector2(W() / 2, 134), 33, Color(1.0, 0.97, 0.86))
	# arrows remaining + harvest tally pills
	rrect(c, Rect2(28, H() - 66, 300, 50), 25, Color(0, 0, 0, 0.42))
	dtext(c, "Arrows %d" % arrows_left, Vector2(118, H() - 40), 29, Color.WHITE)
	for i in mini(arrows_left, 6):
		_draw_arrow(c, Vector2(206.0 + float(i) * 19.0, H() - 41.0), -0.5, accent())
	rrect(c, Rect2(W() - 318, H() - 66, 290, 50), 25, Color(0, 0, 0, 0.42))
	dtext(c, "Apples %d / %d" % [harvested, quota], Vector2(W() - 173, H() - 40), 30, Color.WHITE)

func _bot_cost(ang: float, power: float, forecast: Array, target: Vector2) -> float:
	# simulate one shot; forecast holds predicted rolling-apple positions
	# per 1/60s step (empty forecast = static tree apple at target)
	var bow := _bow()
	var dirv := Vector2(cos(ang), sin(ang))
	var p: Vector2 = bow + Vector2(6, -52) + dirv * 42.0
	var v: Vector2 = dirv * power
	var best := 1e12
	var blocked := false
	for step in 150:
		var dt := 1.0 / 60.0
		v.y += GRAV * dt
		p += v * dt
		var tp := target
		if not forecast.is_empty():
			if step >= forecast.size():
				break
			tp = forecast[step]
		best = minf(best, p.distance_to(tp))
		if best <= _apple_r() * 0.75:
			return best - 300.0 + float(step) * 0.85
		for br in branches:
			if _seg_dist(p, br["a"], br["b"]) < 11.0:
				blocked = true
		for tr in trees:
			var tx: float = float(tr["x"])
			if _seg_dist(p, Vector2(tx, 395.0 + _dy()), Vector2(tx, 455.0 + _dy())) < 24.0:
				blocked = true
		if blocked:
			return 900.0 + best
		if p.y > _ground_y() + 4.0 or p.x > W() + 40.0 or p.x > tp.x + 110.0:
			break
	return best

func selftest_step(_i: int) -> void:
	if not arrow.is_empty() or aiming or end_t >= 0.0 or arrows_left <= 0:
		return
	if bot_cooldown > 0:
		# a rolling apple will not wait: cut the aim pause short to pin it
		if _falling_count() > 0:
			bot_cooldown = mini(bot_cooldown, 4)
		bot_cooldown -= 1
		return
	# pin first: forecast the rolling apple and intercept it; otherwise
	# search every hanging apple for the cleanest branch-free line
	var forecast: Array = []
	var targets: Array = []
	for ap in apples:
		if str(ap["state"]) == "falling":
			var p: Vector2 = ap["p"]
			var v: Vector2 = ap["v"]
			for step in 170:
				var res := _apple_phys(p, v, 1.0 / 60.0)
				p = res[0]
				v = res[1]
				forecast.append(p)
				if str(res[2]) == "settled":
					break
			targets = [ap["p"]]
			break
	if targets.is_empty():
		for ap in apples:
			if str(ap["state"]) == "tree":
				targets.append(_apple_pos(ap))
	if targets.is_empty():
		return
	if forecast.is_empty() and targets.size() > 6:
		targets.sort()
		targets.resize(6)
	var best_pull := Vector2(200, -70)
	var best_cost := 1e12
	var best_ang := -0.4
	var best_power := 900.0
	var best_tp: Vector2 = targets[0]
	for tp in targets:
		var ang := -1.02
		while ang <= 0.26:
			var power := 540.0
			while power <= 1460.0:
				var cost := _bot_cost(ang, power, forecast, tp)
				if cost < best_cost:
					best_cost = cost
					best_ang = ang
					best_power = power
					best_tp = tp
					best_pull = Vector2(cos(ang), sin(ang)) * (power / 5.4)
				power += 38.0 if not forecast.is_empty() else 48.0
			ang += 0.02 if not forecast.is_empty() else 0.028
	# refinement pass around the coarse winner so the line truly
	# threads between branches instead of clipping one
	var rang := best_ang - 0.03
	while rang <= best_ang + 0.03:
		var rpower := best_power - 60.0
		while rpower <= best_power + 60.0:
			if rpower >= 300.0 and rpower <= 1480.0:
				var rcost := _bot_cost(rang, rpower, forecast, best_tp)
				if rcost < best_cost:
					best_cost = rcost
					best_pull = Vector2(cos(rang), sin(rang)) * (rpower / 5.4)
			rpower += 12.0
		rang += 0.006
	if not forecast.is_empty() and best_cost > 50.0:
		# no clean pin line yet: hold the shot and re-check as it rolls
		bot_cooldown = 6
		return
	bot_cooldown = 10
	press(_bow())
	drag(_bow() - best_pull, Vector2.ZERO)
	release(_bow() - best_pull)

# Menu motif (extracted verbatim from core draw_menu_art, "orchardarchery" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	# apple tree with blocking branches, a bow at the left and
	# an arrow pinning a rolling apple on the grass
	var oah_sway: float = sin(time_alive * 1.1) * 4.0
	c.draw_circle(center + Vector2(-152, -112), 46.0,
		Color(1.0, 0.88, 0.45, 0.30))
	c.draw_circle(center + Vector2(-152, -112), 30.0,
		Color(1.0, 0.90, 0.52))
	var oah_hill := PackedVector2Array()
	for oah_i in 17:
		var oah_hx: float = -200.0 + float(oah_i) * 25.0
		oah_hill.append(center + Vector2(oah_hx,
			104.0 + sin(oah_hx * 0.02) * 10.0))
	oah_hill.append(center + Vector2(200, 158))
	oah_hill.append(center + Vector2(-200, 158))
	c.draw_polygon(oah_hill, PackedColorArray([Color(0.42, 0.76, 0.38)]))
	c.draw_rect(Rect2(center + Vector2(-200, 132), Vector2(400, 26)),
		Color(0.36, 0.68, 0.34))
	# trunk and canopy
	var oah_tx: float = 58.0
	c.draw_polygon(PackedVector2Array([
		center + Vector2(oah_tx - 20, 140),
		center + Vector2(oah_tx - 10, 18),
		center + Vector2(oah_tx + 10, 18),
		center + Vector2(oah_tx + 20, 140)]),
		PackedColorArray([Color(0.48, 0.34, 0.20)]))
	var oah_canopy := center + Vector2(oah_tx + oah_sway, -52)
	var oah_blobs: Array = [Vector2(0, -44), Vector2(-72, 2),
		Vector2(72, 2), Vector2(-42, 46), Vector2(42, 46),
		Vector2(0, 14)]
	for oah_bi in oah_blobs.size():
		var oah_bp: Vector2 = oah_canopy + (oah_blobs[oah_bi] as Vector2)
		var oah_br: float = 76.0 if oah_bi == 0 else 58.0
		c.draw_circle(oah_bp, oah_br, Color(0.24, 0.58, 0.28))
		c.draw_circle(oah_bp + Vector2(-14, -16), oah_br * 0.60,
			Color(0.34, 0.70, 0.34))
	# branches over the leaves: the blocking lines
	var oah_ends: Array = [Vector2(-112, -66), Vector2(104, -92),
		Vector2(-38, -132), Vector2(118, -16)]
	for oah_ei in oah_ends.size():
		var oah_tip: Vector2 = oah_canopy \
			+ (oah_ends[oah_ei] as Vector2) + Vector2(0, 40)
		c.draw_line(center + Vector2(oah_tx, 34), oah_tip,
			Color(0.40, 0.27, 0.16), 19.0, true)
		c.draw_line(center + Vector2(oah_tx, 34), oah_tip,
			Color(0.52, 0.37, 0.22), 11.0, true)
		c.draw_circle(oah_tip, 12.0, Color(0.36, 0.72, 0.36))
	# hanging apples, one of them golden
	var oah_apples: Array = [Vector2(-96, -34), Vector2(-30, -118),
		Vector2(48, -96), Vector2(108, -30), Vector2(-64, 34),
		Vector2(76, 42)]
	for oah_ai in oah_apples.size():
		var oah_ap: Vector2 = oah_canopy \
			+ (oah_apples[oah_ai] as Vector2)
		var oah_gold: bool = oah_ai == 2
		c.draw_line(oah_ap + Vector2(0, -16), oah_ap + Vector2(3, -26),
			Color(0.42, 0.28, 0.16), 4.0, true)
		c.draw_circle(oah_ap, 19.0,
			Color(1.0, 0.78, 0.22) if oah_gold else accent())
		c.draw_circle(oah_ap + Vector2(-6, -7), 6.0,
			Color(1, 1, 1, 0.55))
		if oah_gold:
			c.draw_polygon(star_points(oah_ap + Vector2(7, 6),
				8.0, 3.6), PackedColorArray([Color(1.0, 0.95, 0.62)]))
	# harvest crate at the foot of the tree
	var oah_crate := Rect2(center + Vector2(128, 96), Vector2(64, 44))
	rrect(c, oah_crate, 6, Color(0.72, 0.52, 0.30),
		Color(0.50, 0.35, 0.19), 4)
	c.draw_line(oah_crate.position + Vector2(4, 15),
		oah_crate.position + Vector2(60, 15),
		Color(0.50, 0.35, 0.19), 4.0, true)
	c.draw_line(oah_crate.position + Vector2(4, 30),
		oah_crate.position + Vector2(60, 30),
		Color(0.50, 0.35, 0.19), 4.0, true)
	for oah_k in 3:
		c.draw_circle(oah_crate.position + Vector2(14 + oah_k * 18, 0),
			9.0, accent())
	# rolling apple pinned by an arrow, ring pulsing round it
	var oah_roll: Vector2 = center + Vector2(-58, 116)
	var oah_pulse: float = 0.5 + 0.5 * sin(time_alive * 6.0)
	c.draw_arc(oah_roll, 34.0 + oah_pulse * 5.0, time_alive * 2.2,
		time_alive * 2.2 + PI * 1.3, 24,
		Color(1.0, 0.86, 0.36, 0.45 + oah_pulse * 0.45), 4.0, true)
	c.draw_circle(oah_roll + Vector2(0, 20), 20.0, Color(0, 0, 0, 0.16))
	c.draw_circle(oah_roll, 21.0, accent())
	c.draw_circle(oah_roll + Vector2(-7, -8), 6.5, Color(1, 1, 1, 0.55))
	c.draw_line(oah_roll + Vector2(2, -18), oah_roll + Vector2(8, -30),
		Color(0.42, 0.28, 0.16), 4.5, true)
	# bow at the left with the pinning arrow in flight
	var oah_bow: Vector2 = center + Vector2(-164, 34)
	var oah_bow_pts := PackedVector2Array()
	for oah_i2 in 17:
		var oah_t: float = float(oah_i2) / 16.0
		var oah_ba: float = lerpf(-1.25, 1.25, oah_t)
		oah_bow_pts.append(oah_bow + Vector2(cos(oah_ba) * 26.0,
			sin(oah_ba) * 82.0))
	c.draw_polyline(oah_bow_pts, Color(0.58, 0.38, 0.20), 7.0, true)
	c.draw_line(oah_bow_pts[0], oah_bow + Vector2(-16, 0),
		Color(1, 1, 1, 0.85), 2.5, true)
	c.draw_line(oah_bow_pts[16], oah_bow + Vector2(-16, 0),
		Color(1, 1, 1, 0.85), 2.5, true)
	var oah_from: Vector2 = oah_bow + Vector2(4, 6)
	var oah_dir: Vector2 = (oah_roll - oah_from).normalized()
	var oah_n: Vector2 = oah_dir.rotated(PI / 2.0)
	for oah_k2 in 4:
		c.draw_circle(oah_from.lerp(oah_roll, 0.16 + float(oah_k2) * 0.15),
			4.5, Color(1, 1, 1, 0.55 - float(oah_k2) * 0.1))
	c.draw_line(oah_roll - oah_dir * 58, oah_roll + oah_dir * 8,
		Color(0.62, 0.44, 0.26), 5.0, true)
	c.draw_polygon(PackedVector2Array([
		oah_roll - oah_dir * 58,
		oah_roll - oah_dir * 42 + oah_n * 12,
		oah_roll - oah_dir * 34]),
		PackedColorArray([accent()]))
	c.draw_polygon(PackedVector2Array([
		oah_roll - oah_dir * 58,
		oah_roll - oah_dir * 42 - oah_n * 12,
		oah_roll - oah_dir * 34]),
		PackedColorArray([accent().lightened(0.3)]))
	for oah_k3 in 3:
		var oah_sp: Vector2 = oah_roll + Vector2(
			sin(time_alive * 3.0 + float(oah_k3) * 2.1) * 40.0,
			-34.0 - float(oah_k3) * 14.0)
		c.draw_polygon(star_points(oah_sp, 8.0, 3.6),
			PackedColorArray([Color(1.0, 0.88, 0.42)]))
