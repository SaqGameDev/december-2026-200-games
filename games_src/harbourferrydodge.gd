# Harbour Ferry Dodge — landscape dodger. You steer a passenger
# ferry across a busy harbour between cargo ships. The twist is
# your own wake: the wash spreading from the hull shoves small
# buoys sideways and ahead, they bounce off quays, ships and each
# other, and a buoy your wake moved still costs a hull heart if
# you hit it. Steering further right throttles up — faster score,
# stronger wake. Near misses pay; reach the far pier to finish.
extends "res://scripts/core.gd"

var ferry: Vector2 = Vector2(330, 380)
var ferry_vel: Vector2 = Vector2.ZERO
var ferry_target: Vector2 = Vector2(330, 380)
var dragging: bool = false
var btn_dir: int = 0
var hearts: int = 3
var dist_m: float = 0.0
var goal_m: float = 900.0
var scroll: float = 0.0
var ships: Array = []    # {p, size, factor, seed, passed, kind}
var buoys: Array = []    # {p, v, moved, seed, passed}
var pickups: Array = []  # {p, seed}
var foam: Array = []     # {p, t, r}
var ship_t: float = 2.0
var buoy_t: float = 1.0
var pickup_t: float = 9.0
var foam_t: float = 0.0
var invuln_t: float = 0.0
var t_run: float = 0.0
var finished: bool = false
var near_misses: int = 0
var wake_moved: int = 0
var hits: int = 0
var last_mark: int = 0
var wake_warned: bool = false

func game_config() -> Dictionary:
	return {
		"title": "Harbour Ferry Dodge",
		"subtitle": "Mind your wake. Buoys still count.",
		"howto": "Drag to steer the ferry across the harbour to the far pier, or hold the arrow buttons. Steering further right throttles up for faster distance — and a stronger wake.\n\nYour wake pushes small buoys sideways and ahead. Moved buoys bounce off quays, cargo ships and each other into new positions, and hitting one still costs a hull heart, just like a ship.\n\nThread close past ships and buoys for near-miss bonuses, grab lifebuoys to repair, and reach the pier. Later crossings are busier and faster.",
		"hint": "Drag to steer - mind your wake",
		"motif": "harbourferry",
		"has_levels": true,
		"bg_top": Color(0.039, 0.180, 0.247), "bg_bot": Color(0.051, 0.290, 0.361),
		"accent": Color(1.0, 0.812, 0.361), "accent2": Color(0.325, 0.847, 0.769),
		"panel": Color(0.031, 0.149, 0.200, 0.95),
	}

func lane_top() -> float:
	return 158.0

func lane_bot() -> float:
	return H() - 108.0

func throttle() -> float:
	return clampf((ferry.x - 180.0) / 540.0, 0.0, 1.0)

func scroll_speed() -> float:
	return 285.0 + throttle() * 215.0 + float(mini(level, 8)) * 13.0

func wake_strength() -> float:
	return 0.55 + throttle() * 0.95

func hash01(n: float) -> float:
	var v: float = sin(n * 12.9898) * 43758.5453
	return v - floor(v)

func reset_game() -> void:
	ferry = Vector2(W() * 0.26, H() * 0.53)
	ferry_vel = Vector2.ZERO
	ferry_target = ferry
	dragging = false
	btn_dir = 0
	hearts = 3
	dist_m = 0.0
	# Patch 10: cap distance at L12 — speed/spawn cap at L8;
	# uncapped L25 was 4510m on 3 hull hearts.
	goal_m = 760.0 + float(mini(level, 12)) * 150.0
	scroll = 0.0
	ships.clear()
	buoys.clear()
	pickups.clear()
	foam.clear()
	ship_t = 3.2
	buoy_t = 1.4
	pickup_t = rng.randf_range(8.0, 12.0)
	foam_t = 0.0
	invuln_t = 0.0
	t_run = 0.0
	finished = false
	near_misses = 0
	wake_moved = 0
	hits = 0
	last_mark = 0
	wake_warned = false
	# opening traffic so the harbour reads immediately
	add_ship(Vector2(W() * 0.78, ferry.y + 30.0), 0)
	add_ship(Vector2(W() + 260.0, 492.0), 1)
	add_buoy(Vector2(W() * 0.47, ferry.y + 86.0))
	add_buoy(Vector2(W() * 0.70, 184.0))
	add_buoy(Vector2(W() * 0.86, 548.0))
	add_buoy(Vector2(W() + 120.0, 356.0))

func up_rect() -> Rect2:
	return Rect2(W() - 138.0, H() - 296.0, 118.0, 104.0)

func down_rect() -> Rect2:
	return Rect2(W() - 138.0, H() - 176.0, 118.0, 104.0)

func clamp_ferry(p: Vector2) -> Vector2:
	return Vector2(clampf(p.x, 150.0, W() * 0.60),
		clampf(p.y, lane_top() + 26.0, lane_bot() - 26.0))

func press(pos: Vector2) -> void:
	if finished:
		return
	if up_rect().has_point(pos):
		btn_dir = -1
		return
	if down_rect().has_point(pos):
		btn_dir = 1
		return
	dragging = true
	ferry_target = clamp_ferry(pos)

func release(_pos: Vector2) -> void:
	dragging = false
	btn_dir = 0

func drag(pos: Vector2, _rel: Vector2) -> void:
	if finished or btn_dir != 0:
		return
	dragging = true
	ferry_target = clamp_ferry(pos)

func add_ship(p: Vector2, kind: int) -> void:
	# kind 0 = oncoming (closes fast), 1 = same direction (overtaken)
	var len_px: float = rng.randf_range(300.0, 420.0)
	var hgt: float = rng.randf_range(76.0, 96.0)
	ships.append({"p": p, "size": Vector2(len_px, hgt),
		"factor": 1.32 if kind == 0 else 0.46,
		"seed": rng.randf() * 10.0, "passed": false, "kind": kind})

func spawn_ship() -> void:
	# Patch 13: idle ferry won L1 10/12 probe runs (traffic too
	# sparse to threaten a parked lane). Some oncoming ships now
	# take the ferry's current lane — visible at the edge ~2.5s
	# before arrival, so an active player just steers clear, but
	# sitting still no longer crosses the harbour for free.
	if rng.randf() < 0.65:
		var ty: float = clampf(ferry.y + rng.randf_range(-55.0, 55.0),
			lane_top() + 58.0, lane_bot() - 58.0)
		var wall: bool = false
		for s_v in ships:
			var sp: Vector2 = s_v["p"]
			if sp.x > W() - 560.0 and absf(sp.y - ty) < 200.0:
				wall = true
		if not wall:
			add_ship(Vector2(W() + 240.0, ty), 0)
			return
	var kind: int = 0 if rng.randf() < 0.55 else 1
	for attempt in 9:
		var y: float = rng.randf_range(lane_top() + 58.0, lane_bot() - 58.0)
		var ok: bool = true
		for s_v in ships:
			var s: Dictionary = s_v
			var sp: Vector2 = s["p"]
			# keep a passable gap beside any ship near the spawn edge
			if sp.x > W() - 560.0 and absf(sp.y - y) < 238.0:
				ok = false
		if ok:
			add_ship(Vector2(W() + 240.0, y), kind)
			return
	ship_t = 0.7

func add_buoy(p: Vector2) -> void:
	buoys.append({"p": p, "v": Vector2.ZERO, "moved": false,
		"seed": rng.randf() * 10.0, "passed": false})

func spawn_buoy() -> void:
	if buoys.size() >= 14:
		return
	var y: float = rng.randf_range(lane_top() + 34.0, lane_bot() - 34.0)
	add_buoy(Vector2(W() + 70.0, y))

func tick_game(delta: float) -> void:
	if finished:
		return
	var dt: float = minf(delta, 0.05)
	t_run += dt
	invuln_t = maxf(0.0, invuln_t - dt)
	if btn_dir != 0:
		ferry_target = clamp_ferry(ferry_target
			+ Vector2(0, float(btn_dir) * 430.0 * dt))
	# ferry steering has boat inertia: velocity eases to the target
	var desired: Vector2 = (ferry_target - ferry) * 3.4
	desired.x = clampf(desired.x, -340.0, 340.0)
	desired.y = clampf(desired.y, -430.0, 430.0)
	ferry_vel = ferry_vel.lerp(desired, minf(1.0, dt * 3.2))
	ferry = clamp_ferry(ferry + ferry_vel * dt)
	var spd: float = scroll_speed()
	scroll += spd * dt
	dist_m += spd * dt * 0.14
	var mark: int = int(dist_m) / 25
	if mark > last_mark:
		last_mark = mark
		add_score(10)
	# wake foam trail behind the stern
	foam_t -= dt
	if foam_t <= 0.0:
		foam_t = 0.055
		foam.append({"p": ferry + Vector2(-64.0, rng.randf_range(-13.0, 13.0)),
			"t": 0.0, "r": rng.randf_range(7.0, 13.0)})
	var fi: int = foam.size() - 1
	while fi >= 0:
		var fo: Dictionary = foam[fi]
		fo["t"] = float(fo["t"]) + dt
		fo["p"] = (fo["p"] as Vector2) + Vector2(-spd * 0.92 * dt, 0)
		if float(fo["t"]) > 1.5:
			foam.remove_at(fi)
		fi -= 1
	# spawning
	ship_t -= dt
	if ship_t <= 0.0:
		spawn_ship()
		var gap: float = clampf(3.2 - float(mini(level, 8)) * 0.15
			- dist_m * 0.00035, 2.1, 3.2)
		ship_t = gap * rng.randf_range(0.85, 1.2)
	buoy_t -= dt
	if buoy_t <= 0.0:
		spawn_buoy()
		buoy_t = rng.randf_range(1.5, 2.5) \
			* clampf(1.0 - float(mini(level, 8)) * 0.04, 0.68, 1.0)
	pickup_t -= dt
	if pickup_t <= 0.0:
		pickups.append({"p": Vector2(W() + 70.0,
			rng.randf_range(lane_top() + 60.0, lane_bot() - 60.0)),
			"seed": rng.randf() * 10.0})
		pickup_t = rng.randf_range(11.0, 16.0)
	step_ships(dt, spd)
	if finished:
		return
	step_buoys(dt, spd)
	if finished:
		return
	# lifebuoy pickups
	var pi: int = pickups.size() - 1
	while pi >= 0:
		var pk: Dictionary = pickups[pi]
		var pp: Vector2 = pk["p"]
		pp.x -= spd * dt
		pk["p"] = pp
		if pp.distance_to(ferry) < 66.0:
			if hearts < 3:
				hearts += 1
				popup(Vector2(ferry.x, maxf(150.0, ferry.y - 88.0)),
					"Hull repaired!", accent2())
			else:
				add_score(75, Vector2(ferry.x, maxf(150.0, ferry.y - 88.0)),
					accent())
			burst(pp, accent2(), 20, 260.0)
			sfx("collect", 1.15)
			buzz(18)
			pickups.remove_at(pi)
		elif pp.x < -80.0:
			pickups.remove_at(pi)
		pi -= 1
	if dist_m >= goal_m:
		var bonus: int = hearts * 100 + near_misses * 5
		add_score(bonus)
		finish(true, "You reached the far pier!\nNear misses: %d  Wake-moved buoys: %d  Bonus +%d"
			% [near_misses, wake_moved, bonus])

func step_ships(dt: float, spd: float) -> void:
	var i: int = ships.size() - 1
	while i >= 0:
		var s: Dictionary = ships[i]
		var p: Vector2 = s["p"]
		var size: Vector2 = s["size"]
		p.x -= spd * float(s["factor"]) * dt
		s["p"] = p
		var rect := Rect2(p - size * 0.5, size)
		if not bool(s["passed"]) and rect.end.x < ferry.x - 46.0:
			s["passed"] = true
			var clear_y: float = absf(p.y - ferry.y) - size.y * 0.5
			if clear_y < 132.0 and invuln_t <= 0.0:
				near_misses += 1
				add_score(25, Vector2(ferry.x, maxf(150.0, ferry.y - 88.0)),
					accent2())
				popup(Vector2(ferry.x, maxf(206.0, ferry.y - 26.0)),
					"Near miss!", accent())
				sfx("pop", 1.45)
		# circle (ferry) vs hull rect, slightly forgiving
		var closest := Vector2(clampf(ferry.x, rect.position.x + 8.0, rect.end.x - 8.0),
			clampf(ferry.y, rect.position.y + 6.0, rect.end.y - 6.0))
		if invuln_t <= 0.0 and closest.distance_to(ferry) < 34.0:
			var away: float = -1.0 if ferry.y < p.y else 1.0
			ferry.y = clampf(p.y + away * (size.y * 0.5 + 52.0),
				lane_top() + 26.0, lane_bot() - 26.0)
			ferry_target.y = ferry.y
			ferry_vel.y = away * 190.0
			hit("Cargo ship!")
			if finished:
				return
		if rect.end.x < -60.0:
			ships.remove_at(i)
		i -= 1

func step_buoys(dt: float, spd: float) -> void:
	# wake wash first: buoys abeam/behind (and just ahead of the bow
	# wave) get shoved sideways, ahead buoys also forward into the
	# lane the ferry is about to use
	for b_v in buoys:
		var b: Dictionary = b_v
		var p: Vector2 = b["p"]
		var rel: Vector2 = p - ferry
		if rel.x > -310.0 and rel.x < 150.0 and absf(rel.y) < 158.0:
			var fall: float = clampf(1.0 - absf(rel.y) / 158.0, 0.0, 1.0) \
				* clampf(1.0 - maxf(0.0, -rel.x - 90.0) / 230.0, 0.15, 1.0)
			var side: float = 1.0 if rel.y >= 0.0 else -1.0
			if absf(rel.y) < 14.0:
				side = 1.0 if hash01(float(b["seed"]) * 7.0) > 0.5 else -1.0
			var push := Vector2(0.55 if rel.x > 30.0 else -0.30, side).normalized()
			var v: Vector2 = b["v"]
			v += push * 720.0 * wake_strength() * fall * dt
			b["v"] = v
			if not bool(b["moved"]) and v.length() > 55.0:
				b["moved"] = true
				wake_moved += 1
				if not wake_warned:
					wake_warned = true
					popup(Vector2(clampf(p.x, 260.0, W() - 260.0),
						maxf(150.0, p.y - 76.0)),
						"Your wake moved a buoy!", accent())
					sfx("bounce", 0.85)
	# integrate, bounce off quays and ships, collide with the ferry
	var i: int = buoys.size() - 1
	while i >= 0:
		var b2: Dictionary = buoys[i]
		var p2: Vector2 = b2["p"]
		var v2: Vector2 = b2["v"]
		v2 *= exp(-0.55 * dt)
		p2 += Vector2(-spd * 0.92, 0) * dt + v2 * dt
		if p2.y < lane_top() + 20.0:
			p2.y = lane_top() + 20.0
			v2.y = absf(v2.y) * 0.82
			b2["moved"] = true
		elif p2.y > lane_bot() - 20.0:
			p2.y = lane_bot() - 20.0
			v2.y = -absf(v2.y) * 0.82
			b2["moved"] = true
		for s_v in ships:
			var s: Dictionary = s_v
			var sp: Vector2 = s["p"]
			var size: Vector2 = s["size"]
			var rect := Rect2(sp - size * 0.5 - Vector2(16, 16),
				size + Vector2(32, 32))
			if rect.has_point(p2):
				var away2: float = -1.0 if p2.y < sp.y else 1.0
				p2.y = sp.y + away2 * (size.y * 0.5 + 22.0)
				v2.y = away2 * maxf(absf(v2.y) * 0.85, 120.0)
				b2["moved"] = true
		b2["p"] = p2
		b2["v"] = v2
		if not bool(b2["passed"]) and p2.x < ferry.x - 52.0:
			b2["passed"] = true
			if absf(p2.y - ferry.y) < 112.0 and invuln_t <= 0.0:
				near_misses += 1
				add_score(10, Vector2(ferry.x, maxf(150.0, ferry.y - 88.0)),
					accent2())
				sfx("pop", 1.6)
		if invuln_t <= 0.0 and p2.distance_to(ferry) < 54.0:
			var was_moved: bool = bool(b2["moved"])
			burst(p2, Color(1.0, 0.55, 0.40), 22, 300.0)
			buoys.remove_at(i)
			hit("Moved buoy still counts!" if was_moved else "Buoy strike!")
			if finished:
				return
		elif p2.x < -80.0:
			buoys.remove_at(i)
		i -= 1
	# buoy-buoy bumps swap some velocity, so clusters scatter
	for a in buoys.size():
		for bidx in range(a + 1, buoys.size()):
			var ba: Dictionary = buoys[a]
			var bb: Dictionary = buoys[bidx]
			var pa: Vector2 = ba["p"]
			var pb: Vector2 = bb["p"]
			var d: float = pa.distance_to(pb)
			if d > 0.1 and d < 44.0:
				var n: Vector2 = (pb - pa) / d
				var push_amt: float = (44.0 - d) * 0.5
				ba["p"] = pa - n * push_amt
				bb["p"] = pb + n * push_amt
				var va: Vector2 = ba["v"]
				var vb: Vector2 = bb["v"]
				var rel_v: float = (vb - va).dot(n)
				if rel_v < 0.0:
					ba["v"] = va + n * rel_v * 0.85
					bb["v"] = vb - n * rel_v * 0.85
					ba["moved"] = true
					bb["moved"] = true

func hit(msg: String) -> void:
	hearts -= 1
	hits += 1
	invuln_t = 1.25
	do_shake(9.0)
	buzz(75)
	sfx("hit", 0.9)
	burst(ferry, Color(1.0, 0.48, 0.42), 26, 330.0)
	popup(Vector2(clampf(ferry.x, 300.0, W() - 300.0),
		maxf(150.0, ferry.y - 92.0)), msg, Color(1.0, 0.58, 0.48))
	if hearts <= 0:
		finish(false, "The ferry took too much damage.\nDistance: %d m of %d m  Near misses: %d"
			% [int(dist_m), int(goal_m), near_misses])

func finish(win: bool, msg: String) -> void:
	if finished:
		return
	finished = true
	game_over(win, msg)

func hud_text() -> String:
	# hearts/distance live in draw_meters; core centres this label
	# where the crossing progress bar sits
	return ""

# ---------------------------------------------------------------- drawing
func rot_pt(p: Vector2, centre: Vector2, ang: float) -> Vector2:
	var rel: Vector2 = p - centre
	return centre + Vector2(rel.x * cos(ang) - rel.y * sin(ang),
		rel.x * sin(ang) + rel.y * cos(ang))

func draw_game(c: Control) -> void:
	var w: float = W()
	var h: float = H()
	# harbour water bands and drifting wave flecks
	for band in 6:
		var by: float = lane_top() - 54.0 + float(band) * (h - 160.0) / 6.0
		c.draw_rect(Rect2(0, by, w, (h - 160.0) / 6.0 + 2.0),
			Color(0.05, 0.34, 0.44, 0.16) if band % 2 == 0
			else Color(0.03, 0.24, 0.34, 0.16))
	for k in 42:
		var fx: float = fmod(hash01(float(k * 31)) * (w + 160.0)
			- scroll * 0.92, w + 160.0)
		if fx < 0.0:
			fx += w + 160.0
		fx -= 80.0
		var fy: float = lane_top() + hash01(float(k * 17)) * (lane_bot() - lane_top())
		var fl: float = 16.0 + hash01(float(k * 7)) * 26.0
		c.draw_line(Vector2(fx, fy), Vector2(fx + fl, fy),
			Color(0.75, 0.95, 1.0, 0.20), 3.5, true)
	# dashed channel lane lines
	for lane_y in [lane_top() + 118.0, (lane_top() + lane_bot()) * 0.5,
			lane_bot() - 118.0]:
		var dash_x: float = -fmod(scroll, 96.0)
		while dash_x < w:
			c.draw_line(Vector2(dash_x, lane_y), Vector2(dash_x + 52.0, lane_y),
				Color(1, 1, 1, 0.16), 5.0, true)
			dash_x += 96.0
	draw_quay(c, true)
	draw_quay(c, false)
	# far pier glow as the goal nears
	var remain: float = clampf(1.0 - (goal_m - dist_m) / 240.0, 0.0, 1.0)
	if remain > 0.0:
		c.draw_circle(Vector2(w - 66.0, h * 0.52), 54.0 + remain * 66.0,
			Color(1.0, 0.81, 0.36, 0.10 + remain * 0.16))
		rrect(c, Rect2(w - 158.0, 132.0, 132, 36), 18,
			Color(0, 0, 0, 0.45 + remain * 0.25))
		dtext(c, "Far pier", Vector2(w - 92.0, 150.0), 26,
			Color(1.0, 0.88, 0.55, 0.75 + remain * 0.25))
	for s_v in ships:
		draw_ship(c, s_v)
	for pk_v in pickups:
		draw_pickup(c, pk_v)
	for b_v in buoys:
		draw_buoy(c, b_v)
	draw_wake(c)
	draw_ferry(c)
	draw_meters(c)
	draw_buttons(c)

func draw_quay(c: Control, top: bool) -> void:
	var w: float = W()
	var h: float = H()
	var qy: float = 0.0 if top else h - 72.0
	var qh: float = 104.0 if top else 72.0
	c.draw_rect(Rect2(0, qy, w, qh), Color(0.16, 0.17, 0.20))
	c.draw_rect(Rect2(0, qy + qh - 10.0 if top else qy, w, 10.0),
		Color(0.95, 0.75, 0.25, 0.85))
	# container stacks and crane silhouettes scrolling slowly
	var cols: Array = [Color(0.72, 0.30, 0.24), Color(0.20, 0.48, 0.66),
		Color(0.24, 0.60, 0.42), Color(0.82, 0.58, 0.20),
		Color(0.48, 0.36, 0.66)]
	for k in 9:
		var x: float = fmod(float(k) * 210.0 - scroll * 0.55
			+ (90.0 if top else 0.0), w + 260.0)
		if x < 0.0:
			x += w + 260.0
		x -= 130.0
		var row_y: float = qy + qh - 40.0 if top else qy + 16.0
		var col: Color = cols[k % cols.size()]
		rrect(c, Rect2(x, row_y, 118.0, 26.0), 4,
			col.darkened(0.25), Color(0, 0, 0, 0.35), 2)
		c.draw_line(Vector2(x + 8.0, row_y + 13.0),
			Vector2(x + 110.0, row_y + 13.0), col.darkened(0.45), 3.0, true)
		if k % 3 == 1:
			# crane: mast, jib toward the water, hanging hook
			var mast_top: float = qy + 34.0 if top else qy + qh - 34.0
			var mast_bot: float = qy + qh - 12.0 if top else qy + 12.0
			var crane_col := Color(0.10, 0.11, 0.14, 0.9)
			c.draw_line(Vector2(x + 150.0, mast_bot),
				Vector2(x + 150.0, mast_top), crane_col, 9.0, true)
			c.draw_line(Vector2(x + 150.0, mast_top),
				Vector2(x + 246.0, mast_top + (34.0 if top else -34.0)),
				crane_col, 7.0, true)
			c.draw_line(Vector2(x + 232.0, mast_top + (28.0 if top else -28.0)),
				Vector2(x + 232.0, mast_top + (58.0 if top else -58.0)),
				crane_col, 3.5, true)
			c.draw_circle(Vector2(x + 232.0,
				mast_top + (62.0 if top else -62.0)), 6.0, accent())

func draw_ship(c: Control, s: Dictionary) -> void:
	var p: Vector2 = s["p"]
	var size: Vector2 = s["size"]
	var kind: int = int(s["kind"])
	var seed: float = float(s["seed"])
	var bob: float = sin(t_run * 1.4 + seed * 3.0) * 3.0
	var centre: Vector2 = p + Vector2(0, bob)
	var facing: float = -1.0 if kind == 0 else 1.0
	# hull wake streaks
	c.draw_line(centre + Vector2(-facing * size.x * 0.5, -size.y * 0.42),
		centre + Vector2(-facing * (size.x * 0.5 + 90.0), -size.y * 0.62),
		Color(0.85, 0.97, 1.0, 0.35), 5.0, true)
	c.draw_line(centre + Vector2(-facing * size.x * 0.5, size.y * 0.42),
		centre + Vector2(-facing * (size.x * 0.5 + 90.0), size.y * 0.62),
		Color(0.85, 0.97, 1.0, 0.35), 5.0, true)
	# hull with a pointed bow
	var bow: Vector2 = centre + Vector2(facing * (size.x * 0.5 + 34.0), 0)
	var hull := PackedVector2Array([
		centre + Vector2(-facing * size.x * 0.5, -size.y * 0.5), bow,
		centre + Vector2(-facing * size.x * 0.5, size.y * 0.5)])
	# widen hull into a proper polygon (stern edge, bow point)
	hull = PackedVector2Array([
		centre + Vector2(-facing * size.x * 0.5, -size.y * 0.5),
		centre + Vector2(facing * size.x * 0.34, -size.y * 0.5), bow,
		centre + Vector2(facing * size.x * 0.34, size.y * 0.5),
		centre + Vector2(-facing * size.x * 0.5, size.y * 0.5)])
	var hull_col := Color(0.30, 0.20, 0.22) if kind == 0 else Color(0.18, 0.28, 0.38)
	c.draw_polygon(hull, PackedColorArray([hull_col]))
	c.draw_polyline(PackedVector2Array([hull[0], hull[1], hull[2], hull[3],
		hull[4], hull[0]]), Color(0.08, 0.08, 0.10), 4.0, true)
	# deck stripe and container rows
	c.draw_rect(Rect2(centre + Vector2(-size.x * 0.46, -size.y * 0.40),
		Vector2(size.x * 0.78, size.y * 0.80)), hull_col.lightened(0.16))
	var cols: Array = [Color(0.80, 0.34, 0.26), Color(0.22, 0.52, 0.72),
		Color(0.26, 0.66, 0.46), Color(0.90, 0.64, 0.22),
		Color(0.54, 0.40, 0.74), Color(0.86, 0.86, 0.88)]
	var rows: int = 2
	var per_row: int = maxi(3, int(size.x / 92.0))
	for r in rows:
		for k in per_row:
			var cx: float = centre.x - size.x * 0.42 \
				+ float(k) * (size.x * 0.72 / float(per_row))
			var cy: float = centre.y - size.y * 0.36 \
				+ float(r) * size.y * 0.38
			var col: Color = cols[int(hash01(seed * 9.0 + float(r * 7 + k))
				* float(cols.size())) % cols.size()]
			rrect(c, Rect2(cx, cy, size.x * 0.72 / float(per_row) - 7.0,
				size.y * 0.32), 4, col, Color(0, 0, 0, 0.30), 2)
			c.draw_line(Vector2(cx + 6.0, cy + size.y * 0.16),
				Vector2(cx + size.x * 0.72 / float(per_row) - 13.0,
					cy + size.y * 0.16), col.darkened(0.25), 3.0, true)
	# bridge tower at the stern with lit windows
	var bridge_x: float = centre.x - facing * (size.x * 0.5 - 30.0)
	rrect(c, Rect2(bridge_x - 24.0, centre.y - 30.0, 48.0, 60.0), 7,
		Color(0.92, 0.93, 0.94), Color(0.30, 0.32, 0.36), 3)
	for wy in 3:
		for wx in 2:
			c.draw_rect(Rect2(bridge_x - 15.0 + float(wx) * 17.0,
				centre.y - 21.0 + float(wy) * 16.0, 11.0, 9.0),
				Color(0.25, 0.55, 0.75))
	c.draw_circle(Vector2(bridge_x, centre.y - 38.0), 6.0,
		Color(1.0, 0.45, 0.40) if int(t_run * 2.0 + seed) % 2 == 0
		else Color(0.5, 0.2, 0.2))

func draw_buoy(c: Control, b: Dictionary) -> void:
	var p: Vector2 = b["p"]
	var seed: float = float(b["seed"])
	var moved: bool = bool(b["moved"])
	var v: Vector2 = b["v"]
	var bob: float = sin(t_run * 3.2 + seed * 4.0) * 3.5
	var centre: Vector2 = p + Vector2(0, bob)
	# ripple rings; moved buoys get an amber warning ring + drift arrow
	var ripple: float = 24.0 + fmod(t_run * 22.0 + seed * 17.0, 20.0)
	c.draw_arc(centre, ripple, 0, TAU, 28,
		Color(0.85, 0.97, 1.0, clampf(0.5 - (ripple - 24.0) / 44.0, 0.05, 0.5)), 3.0, true)
	if moved:
		c.draw_arc(centre, 31.0 + sin(t_run * 6.0 + seed) * 3.0, 0, TAU, 30,
			Color(1.0, 0.72, 0.25, 0.9), 4.0, true)
		if v.length() > 40.0:
			var dirn: Vector2 = v.normalized()
			c.draw_line(centre + dirn * 34.0, centre + dirn * 56.0,
				Color(1.0, 0.72, 0.25, 0.9), 5.0, true)
			c.draw_polygon(PackedVector2Array([centre + dirn * 68.0,
				centre + dirn * 52.0 + dirn.orthogonal() * 9.0,
				centre + dirn * 52.0 - dirn.orthogonal() * 9.0]),
				PackedColorArray([Color(1.0, 0.72, 0.25, 0.9)]))
	# conical buoy body with white band and topmark
	c.draw_polygon(PackedVector2Array([centre + Vector2(-19, 14),
		centre + Vector2(19, 14), centre + Vector2(9, -16),
		centre + Vector2(-9, -16)]),
		PackedColorArray([Color(0.88, 0.30, 0.24) if not moved
			else Color(0.95, 0.55, 0.18)]))
	c.draw_rect(Rect2(centre + Vector2(-15, -2), Vector2(30, 9)),
		Color(0.96, 0.96, 0.94))
	c.draw_line(centre + Vector2(0, -16), centre + Vector2(0, -30),
		Color(0.25, 0.25, 0.28), 5.0, true)
	c.draw_polygon(PackedVector2Array([centre + Vector2(0, -42),
		centre + Vector2(11, -28), centre + Vector2(-11, -28)]),
		PackedColorArray([Color(0.88, 0.30, 0.24) if not moved
			else Color(0.95, 0.55, 0.18)]))
	var blink: bool = int(t_run * 1.6 + seed * 2.0) % 2 == 0
	c.draw_circle(centre + Vector2(0, -24), 5.0,
		Color(1.0, 0.85, 0.40) if blink else Color(0.45, 0.36, 0.18))

func draw_pickup(c: Control, pk: Dictionary) -> void:
	var p: Vector2 = pk["p"]
	var seed: float = float(pk["seed"])
	var centre: Vector2 = p + Vector2(0, sin(t_run * 2.8 + seed * 3.0) * 5.0)
	c.draw_circle(centre, 44.0 + sin(t_run * 4.0 + seed) * 5.0,
		Color(0.33, 0.85, 0.77, 0.20))
	c.draw_circle(centre, 30.0, Color(0.96, 0.96, 0.94))
	c.draw_circle(centre, 17.0, Color(0.10, 0.42, 0.52))
	for k in 4:
		var a: float = float(k) * TAU / 4.0 + 0.4
		var seg_c: Vector2 = centre + Vector2(cos(a), sin(a)) * 23.5
		c.draw_circle(seg_c, 10.5, Color(0.88, 0.30, 0.24))
	c.draw_polygon(heart_points(centre, 11.0),
		PackedColorArray([Color(1.0, 0.48, 0.52)]))

func draw_wake(c: Control) -> void:
	# foam trail
	for fo_v in foam:
		var fo: Dictionary = fo_v
		var fp: Vector2 = fo["p"]
		var ft: float = float(fo["t"])
		var alpha: float = clampf(0.55 - ft * 0.36, 0.0, 0.55)
		c.draw_circle(fp, float(fo["r"]) * (1.0 + ft * 0.8),
			Color(0.90, 0.98, 1.0, alpha * 0.38))
	# V-wake arms widening astern; brighter at full throttle
	var stern: Vector2 = ferry + Vector2(-58.0, 0)
	var spread: float = 96.0 + wake_strength() * 62.0
	var wake_len: float = 250.0 + wake_strength() * 130.0
	for side in [-1.0, 1.0]:
		for arm in 3:
			var frac: float = float(arm) / 3.0
			var end_p: Vector2 = stern + Vector2(-wake_len * (1.0 - frac * 0.35),
				side * spread * (0.55 + frac * 0.45)
				+ sin(t_run * 5.0 + frac * 4.0) * 5.0)
			c.draw_line(stern + Vector2(0, side * 12.0), end_p,
				Color(0.88, 0.98, 1.0, 0.34 - frac * 0.09),
				6.0 - frac * 1.6, true)
	# bow wave
	c.draw_arc(ferry + Vector2(52.0, 0), 34.0, -1.15, 1.15, 20,
		Color(0.90, 0.98, 1.0, 0.55), 5.0, true)

func draw_ferry(c: Control) -> void:
	var blink: bool = invuln_t > 0.0 and int(t_run * 14.0) % 2 == 0
	var alpha: float = 0.45 if blink else 1.0
	var tilt: float = clampf(ferry_vel.y * 0.00045, -0.16, 0.16)
	var bob: float = sin(t_run * 2.6) * 2.5
	var centre: Vector2 = ferry + Vector2(0, bob)
	# hull: pointed bow to the right, flat stern
	var hull_pts := PackedVector2Array()
	for pt in [Vector2(-62, -30), Vector2(34, -30), Vector2(72, 0),
			Vector2(34, 30), Vector2(-62, 30)]:
		hull_pts.append(rot_pt(centre + pt, centre, tilt))
	c.draw_polygon(hull_pts,
		PackedColorArray([Color(0.86, 0.32, 0.26, alpha)]))
	c.draw_polyline(PackedVector2Array([hull_pts[0], hull_pts[1], hull_pts[2],
		hull_pts[3], hull_pts[4], hull_pts[0]]),
		Color(0.35, 0.12, 0.10, alpha), 4.0, true)
	# white deck and cabin with passenger windows
	var deck_pts := PackedVector2Array()
	for pt2 in [Vector2(-54, -23), Vector2(30, -23), Vector2(58, 0),
			Vector2(30, 23), Vector2(-54, 23)]:
		deck_pts.append(rot_pt(centre + pt2, centre, tilt))
	c.draw_polygon(deck_pts,
		PackedColorArray([Color(0.96, 0.94, 0.90, alpha)]))
	var cabin_c: Vector2 = rot_pt(centre + Vector2(-8, 0), centre, tilt)
	rrect(c, Rect2(cabin_c - Vector2(38, 17), Vector2(76, 34)), 9,
		Color(0.98, 0.97, 0.94, alpha), Color(0.45, 0.48, 0.52, alpha), 3)
	for k in 5:
		var win_c: Vector2 = rot_pt(centre + Vector2(-34.0 + float(k) * 15.0, 0),
			centre, tilt)
		c.draw_circle(win_c, 5.5, Color(0.22, 0.52, 0.72, alpha))
	# funnel with drifting smoke
	var funnel_c: Vector2 = rot_pt(centre + Vector2(-46, 0), centre, tilt)
	c.draw_circle(funnel_c, 11.0, Color(0.20, 0.22, 0.28, alpha))
	c.draw_circle(funnel_c, 7.0, Color(0.95, 0.75, 0.25, alpha))
	for k2 in 4:
		var ph: float = fmod(t_run * 0.55 + float(k2) * 0.25, 1.0)
		c.draw_circle(funnel_c + Vector2(-16.0 - ph * 64.0,
			sin(ph * 5.0 + float(k2)) * 7.0), 6.0 + ph * 13.0,
			Color(0.92, 0.94, 0.96, (1.0 - ph) * 0.30 * alpha))
	# mast, flag and navigation lights
	var mast_c: Vector2 = rot_pt(centre + Vector2(38, 0), centre, tilt)
	c.draw_circle(mast_c, 6.0, Color(0.30, 0.30, 0.34, alpha))
	var flag_wave: float = sin(t_run * 9.0) * 4.0
	c.draw_polygon(PackedVector2Array([mast_c + Vector2(22, 0),
		mast_c + Vector2(2, -6 + flag_wave),
		mast_c + Vector2(2, 6 + flag_wave)]),
		PackedColorArray([accent()]))
	c.draw_circle(rot_pt(centre + Vector2(52, -20), centre, tilt), 5.0,
		Color(0.40, 1.0, 0.55, alpha))
	c.draw_circle(rot_pt(centre + Vector2(52, 20), centre, tilt), 5.0,
		Color(1.0, 0.42, 0.40, alpha))
	# passengers on the stern deck
	for k3 in 4:
		var pc: Vector2 = rot_pt(centre + Vector2(-52.0,
			-15.0 + float(k3) * 10.0), centre, tilt)
		c.draw_circle(pc, 4.6, Color(0.98, 0.80, 0.62, alpha))

func draw_meters(c: Control) -> void:
	var w: float = W()
	# crossing progress (top centre, clear of score and pause)
	var bar := Rect2(w * 0.5 - 230.0, 20.0, 460.0, 36.0)
	rrect(c, bar, 18, Color(0, 0, 0, 0.55), Color(1, 1, 1, 0.35), 2)
	var frac: float = clampf(dist_m / goal_m, 0.0, 1.0)
	if frac > 0.02:
		rrect(c, Rect2(bar.position + Vector2(4, 4),
			Vector2((bar.size.x - 8.0) * frac, bar.size.y - 8.0)), 14, accent2())
	# Patch Pass 8: dark pill (white on the teal fill was CR 1.75)
	rrect(c, Rect2(w * 0.5 - 136.0, 22.0, 272, 32), 16,
		Color(0, 0, 0, 0.72))
	dtext(c, "PIER %d/%dm" % [int(dist_m), int(goal_m)],
		Vector2(w * 0.5, 38.0), 26, Color.WHITE)
	# wake strength under the progress bar
	var wbar := Rect2(w * 0.5 - 230.0, 110.0, 460.0, 17.0)
	rrect(c, wbar, 8, Color(0, 0, 0, 0.45), Color(1, 1, 1, 0.25), 1)
	var wfrac: float = clampf((wake_strength() - 0.55) / 0.95, 0.0, 1.0)
	if wfrac > 0.02:
		rrect(c, Rect2(wbar.position + Vector2(3, 3),
			Vector2((wbar.size.x - 6.0) * wfrac, wbar.size.y - 6.0)), 5, accent())
	# Patch Pass 8: label pill left of the bar (dark text vanished
	# once the gold fill drained past centre, CR 1.01 on the track)
	rrect(c, Rect2(w * 0.5 - 348.0, 101.5, 96, 34), 17,
		Color(0, 0, 0, 0.55))
	dtext(c, "WAKE", Vector2(w * 0.5 - 300.0, 118.5), 24, Color.WHITE)
	# hull hearts top-left under the score
	for k in 3:
		var hp: Vector2 = Vector2(52.0 + float(k) * 46.0, 128.0)
		var hc: Color = Color(1.0, 0.42, 0.48) if k < hearts \
			else Color(1, 1, 1, 0.18)
		c.draw_polygon(heart_points(hp, 19.0), PackedColorArray([hc]))

func draw_buttons(c: Control) -> void:
	for pair in [[up_rect(), "▲", -1], [down_rect(), "▼", 1]]:
		var rect: Rect2 = pair[0]
		var held: bool = btn_dir == int(pair[2])
		rrect(c, rect, 24,
			Color(0.16, 0.52, 0.58, 0.92) if held
			else Color(0.05, 0.22, 0.30, 0.78),
			Color(1, 1, 1, 0.45), 3)
		dtext(c, str(pair[1]), rect.get_center() + Vector2(0, -8), 52,
			Color(1, 1, 1, 0.95))
		dtext(c, "STEER", rect.get_center() + Vector2(0, 34), 24,
			Color.WHITE)

func selftest_step(_i: int) -> void:
	if finished:
		return
	# Bot: score candidate lanes — keep clear of ship hulls and of
	# buoys (predicting their drift, moved ones included), prefer
	# lifebuoys when hurt, stay near mid-channel, avoid big swings.
	var best_y: float = ferry.y
	var best_score: float = -1e18
	var cand: float = lane_top() + 44.0
	while cand <= lane_bot() - 44.0:
		var sc: float = -absf(cand - (lane_top() + lane_bot()) * 0.5) * 0.30
		sc -= absf(cand - ferry.y) * 0.55
		for s_v in ships:
			var s: Dictionary = s_v
			var sp: Vector2 = s["p"]
			var size: Vector2 = s["size"]
			if sp.x + size.x * 0.5 > ferry.x - 60.0 \
					and sp.x - size.x * 0.5 < ferry.x + 620.0:
				var clear: float = absf(sp.y - cand) - size.y * 0.5
				var wgt: float = clampf(
					1.15 - maxf(0.0, sp.x - size.x * 0.5 - ferry.x) / 620.0,
					0.25, 1.15)
				if clear < 118.0:
					sc -= (118.0 - clear) * 7.0 * wgt
		for b_v in buoys:
			var b: Dictionary = b_v
			var bp: Vector2 = b["p"] + (b["v"] as Vector2) * 0.75
			if bp.x > ferry.x - 40.0 and bp.x < ferry.x + 480.0:
				var clear2: float = absf(bp.y - cand)
				var wgt2: float = clampf(
					1.1 - maxf(0.0, bp.x - ferry.x) / 480.0, 0.25, 1.1)
				if clear2 < 104.0:
					sc -= (104.0 - clear2) * 5.0 * wgt2
		for pk_v in pickups:
			var pk: Dictionary = pk_v
			var pp: Vector2 = pk["p"]
			if pp.x > ferry.x and pp.x < ferry.x + 520.0:
				sc -= absf(cand - pp.y) * (1.5 if hearts < 3 else 0.35)
		if sc > best_score:
			best_score = sc
			best_y = cand
		cand += 34.0
	press(Vector2(W() * 0.34, best_y))

# Menu motif (extracted verbatim from core draw_menu_art, "harbourferry" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	center.y += 30
	# harbour channel: cargo ship above, ferry below with a
	# V-wake shoving an amber buoy into its own path
	var hfd_panel := Rect2(center + Vector2(-196, -152),
		Vector2(392, 304))
	rrect(c, hfd_panel, 30, Color(0.06, 0.38, 0.48))
	# water bands and lane dashes
	for hfd_band in 4:
		var hfd_by: float = -84.0 + float(hfd_band) * 56.0
		c.draw_rect(Rect2(center + Vector2(-196, hfd_by),
			Vector2(392, 28)),
			Color(0.10, 0.46, 0.56, 0.55) if hfd_band % 2 == 0
			else Color(0.04, 0.30, 0.40, 0.55))
	for hfd_k in 5:
		var hfd_dx: float = -176.0 + float(hfd_k) * 84.0 \
			+ sin(time_alive * 1.8 + float(hfd_k)) * 4.0
		c.draw_line(center + Vector2(hfd_dx, 8),
			center + Vector2(hfd_dx + 44, 8),
			Color(1, 1, 1, 0.35), 5.0, true)
	# quays with container stacks, top and bottom
	var hfd_cols: Array = [Color(0.80, 0.34, 0.26),
		Color(0.22, 0.52, 0.72), Color(0.26, 0.66, 0.46),
		Color(0.90, 0.64, 0.22)]
	for hfd_side in [-1.0, 1.0]:
		var hfd_qy: float = -152.0 if hfd_side < 0.0 else 116.0
		c.draw_rect(Rect2(center + Vector2(-196, hfd_qy),
			Vector2(392, 36)), Color(0.16, 0.17, 0.20))
		c.draw_rect(Rect2(center + Vector2(-196,
			hfd_qy + (28.0 if hfd_side < 0.0 else 0.0)),
			Vector2(392, 8)), Color(0.95, 0.75, 0.25, 0.9))
		for hfd_k2 in 4:
			var hfd_cx: float = -188.0 + float(hfd_k2) * 92.0 \
				+ (24.0 if hfd_side > 0.0 else 0.0)
			rrect(c, Rect2(center + Vector2(hfd_cx,
				hfd_qy + (4.0 if hfd_side < 0.0 else 10.0)),
				Vector2(76, 20)), 4,
				hfd_cols[(hfd_k2 + (1 if hfd_side > 0.0 else 0))
					% hfd_cols.size()])
	# crane on the top quay
	var hfd_crane: Vector2 = center + Vector2(-150, -116)
	c.draw_line(hfd_crane, hfd_crane + Vector2(0, -30),
		Color(0.10, 0.11, 0.14), 8.0, true)
	c.draw_line(hfd_crane + Vector2(0, -30),
		hfd_crane + Vector2(58, -8), Color(0.10, 0.11, 0.14), 6.0, true)
	c.draw_line(hfd_crane + Vector2(50, -12),
		hfd_crane + Vector2(50, 8), Color(0.10, 0.11, 0.14), 3.5, true)
	c.draw_circle(hfd_crane + Vector2(50, 12), 6.0, accent())
	# cargo ship crossing above, bow to the left
	var hfd_ship: Vector2 = center + Vector2(70,
		-58.0 + sin(time_alive * 1.5) * 3.0)
	c.draw_polygon(PackedVector2Array([
		hfd_ship + Vector2(112, -27), hfd_ship + Vector2(-72, -27),
		hfd_ship + Vector2(-118, 0), hfd_ship + Vector2(-72, 27),
		hfd_ship + Vector2(112, 27)]),
		PackedColorArray([Color(0.30, 0.20, 0.22)]))
	for hfd_row in 2:
		for hfd_k3 in 4:
			rrect(c, Rect2(hfd_ship + Vector2(
				-64.0 + float(hfd_k3) * 40.0,
				-22.0 + float(hfd_row) * 23.0),
				Vector2(34, 18)), 3,
				hfd_cols[(hfd_row * 2 + hfd_k3) % hfd_cols.size()])
	rrect(c, Rect2(hfd_ship + Vector2(84, -20), Vector2(26, 40)),
		5, Color(0.92, 0.93, 0.94), Color(0.30, 0.32, 0.36), 2)
	for hfd_wy in 3:
		c.draw_rect(Rect2(hfd_ship + Vector2(91,
			-13.0 + float(hfd_wy) * 11.0), Vector2(12, 7)),
			Color(0.25, 0.55, 0.75))
	# ferry below with its V-wake spreading astern
	var hfd_ferry: Vector2 = center + Vector2(-78,
		44.0 + sin(time_alive * 2.4) * 3.0)
	for hfd_wside in [-1.0, 1.0]:
		for hfd_arm in 3:
			var hfd_frac: float = float(hfd_arm) / 3.0
			c.draw_line(hfd_ferry + Vector2(-52, hfd_wside * 10),
				hfd_ferry + Vector2(-104.0 + hfd_frac * 30.0,
					hfd_wside * (44.0 + hfd_frac * 22.0)),
				Color(0.88, 0.98, 1.0, 0.55 - hfd_frac * 0.16),
				6.0 - hfd_frac * 1.8, true)
	for hfd_k4 in 6:
		c.draw_circle(hfd_ferry + Vector2(
			-60.0 - float(hfd_k4) * 8.0,
			sin(time_alive * 3.0 + float(hfd_k4) * 1.8) * 12.0),
			6.0 + float(hfd_k4) * 1.6,
			Color(0.90, 0.98, 1.0, 0.40 - float(hfd_k4) * 0.05))
	c.draw_polygon(PackedVector2Array([
		hfd_ferry + Vector2(-56, -27), hfd_ferry + Vector2(30, -27),
		hfd_ferry + Vector2(66, 0), hfd_ferry + Vector2(30, 27),
		hfd_ferry + Vector2(-56, 27)]),
		PackedColorArray([Color(0.86, 0.32, 0.26)]))
	c.draw_polygon(PackedVector2Array([
		hfd_ferry + Vector2(-48, -20), hfd_ferry + Vector2(26, -20),
		hfd_ferry + Vector2(52, 0), hfd_ferry + Vector2(26, 20),
		hfd_ferry + Vector2(-48, 20)]),
		PackedColorArray([Color(0.96, 0.94, 0.90)]))
	rrect(c, Rect2(hfd_ferry + Vector2(-42, -15), Vector2(68, 30)),
		8, Color(0.98, 0.97, 0.94), Color(0.45, 0.48, 0.52), 3)
	for hfd_k5 in 4:
		c.draw_circle(hfd_ferry + Vector2(
			-30.0 + float(hfd_k5) * 15.0, 0), 5.5,
			Color(0.22, 0.52, 0.72))
	c.draw_circle(hfd_ferry + Vector2(-46, 0), 10.0,
		Color(0.20, 0.22, 0.28))
	c.draw_circle(hfd_ferry + Vector2(-46, 0), 6.0, accent())
	c.draw_polygon(PackedVector2Array([
		hfd_ferry + Vector2(54, 0), hfd_ferry + Vector2(34, -7),
		hfd_ferry + Vector2(34, 7)]),
		PackedColorArray([accent()]))
	# buoys: two red, one amber wake-moved with a drift arrow
	var hfd_buoys: Array = [[Vector2(146, 72), false],
		[Vector2(38, 96), false], [Vector2(16, 6), true]]
	for hfd_b in hfd_buoys:
		var hfd_bp: Vector2 = center + (hfd_b[0] as Vector2) \
			+ Vector2(0, sin(time_alive * 3.2
				+ (hfd_b[0] as Vector2).x * 0.05) * 3.5)
		var hfd_moved: bool = bool(hfd_b[1])
		if hfd_moved:
			c.draw_arc(hfd_bp, 30.0 + sin(time_alive * 6.0) * 3.0,
				0, TAU, 30, Color(1.0, 0.72, 0.25, 0.95), 4.0, true)
			c.draw_line(hfd_bp + Vector2(-26, 22),
				hfd_bp + Vector2(-46, 38),
				Color(1.0, 0.72, 0.25, 0.95), 5.0, true)
			c.draw_polygon(PackedVector2Array([
				hfd_bp + Vector2(-58, 47),
				hfd_bp + Vector2(-38, 44),
				hfd_bp + Vector2(-44, 27)]),
				PackedColorArray([Color(1.0, 0.72, 0.25, 0.95)]))
		c.draw_polygon(PackedVector2Array([
			hfd_bp + Vector2(-17, 13), hfd_bp + Vector2(17, 13),
			hfd_bp + Vector2(8, -14), hfd_bp + Vector2(-8, -14)]),
			PackedColorArray([Color(0.95, 0.55, 0.18) if hfd_moved
				else Color(0.88, 0.30, 0.24)]))
		c.draw_rect(Rect2(hfd_bp + Vector2(-13, -2),
			Vector2(26, 8)), Color(0.96, 0.96, 0.94))
		c.draw_polygon(PackedVector2Array([
			hfd_bp + Vector2(0, -36), hfd_bp + Vector2(10, -23),
			hfd_bp + Vector2(-10, -23)]),
			PackedColorArray([Color(0.95, 0.55, 0.18) if hfd_moved
				else Color(0.88, 0.30, 0.24)]))
	rrect(c, hfd_panel, 30, Color(0, 0, 0, 0),
		Color(0.04, 0.22, 0.30), 8)
