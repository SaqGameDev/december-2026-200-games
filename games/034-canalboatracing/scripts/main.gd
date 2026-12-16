# Canal Boat Racing — steer a flower-decked narrowboat up a canal
# against the clock. Twist: every lock gate has a narrow opening AND a
# posted speed limit. Thread the opening under the limit for a bonus;
# arrive too fast and the lock itself wrecks your hull, so the race is
# won by knowing when to slow down. Drag to steer, tap SLOW / FAST to
# work the throttle, collect cargo crates, reach the finish in time.
extends "res://scripts/core.gd"

var locks: Array = []      # {d, open_x, open_w, limit, passed}
var crates: Array = []     # {d, xoff, taken, phase}
var dist: float = 0.0
var boat_x: float = 360.0
var boat_vx: float = 0.0
var target_x: float = 360.0
var speed: float = 0.0
var throttle: int = 0      # -1 slow, 0 cruise, 1 fast
var hull: int = 3
var time_left: float = 30.0
var finish_dist: float = 5200.0
var locks_done: int = 0
var crates_got: int = 0
var game_t: float = 0.0
var finished: bool = false
var invuln_t: float = 0.0
var scrape_cd: float = 0.0
var steer_touch: bool = false
var smoke_t: float = 0.0

func game_config() -> Dictionary:
	return {
		"title": "Canal Boat Racing", "subtitle": "Fast on the straight. Slow at the locks.",
		"howto": "Race your narrowboat up the canal to the finish before the clock runs out.\n\nDrag anywhere to steer. Tap FAST or SLOW to work the throttle (tap again for cruise).\n\nEvery lock gate has a narrow opening and a speed-limit sign. Slip through the opening under the limit for a lock bonus — hit the gate, scrape a bank at speed, or charge through too fast and your hull takes damage. Three hits sink the race. Collect cargo crates on the way.",
		"hint": "Drag to steer — slow down for locks!", "motif": "canalboat", "has_levels": true,
		"bg_top": Color(0.039, 0.302, 0.369), "bg_bot": Color(0.051, 0.478, 0.431),
		"accent": Color(1.0, 0.722, 0.302), "accent2": Color(0.247, 0.851, 0.753),
		"panel": Color(0.04, 0.25, 0.30, 0.94), }

func canal_half() -> float:
	return minf(W() * 0.34, 262.0)

func boat_y() -> float:
	return H() * 0.68

func hash01(n: float) -> float:
	var v: float = sin(n * 12.9898) * 43758.5453
	return v - floor(v)

func throttle_speed() -> float:
	if throttle < 0:
		return 165.0
	if throttle > 0:
		return 465.0 + float(mini(level, 8)) * 6.0
	return 295.0

func slow_rect() -> Rect2:
	return Rect2(36.0, H() - 216.0, 152.0, 88.0)

func fast_rect() -> Rect2:
	return Rect2(W() - 188.0, H() - 216.0, 152.0, 88.0)

# ---------------------------------------------------------------- setup
func reset_game() -> void:
	locks.clear()
	crates.clear()
	dist = 0.0
	boat_x = W() * 0.5
	target_x = boat_x
	boat_vx = 0.0
	speed = 120.0
	throttle = 0
	hull = 3
	locks_done = 0
	crates_got = 0
	game_t = 0.0
	finished = false
	invuln_t = 0.0
	scrape_cd = 0.0
	steer_touch = false
	smoke_t = 0.0
	finish_dist = 5200.0 + float(mini(level - 1, 9)) * 800.0
	time_left = finish_dist / (248.0 + float(mini(level, 8)) * 7.0) + 5.0
	var n_locks: int = 4 + mini(level, 6)
	var open_w: float = maxf(132.0, 186.0 - float(level) * 8.0)
	for i in n_locks:
		var d: float = finish_dist * float(i + 1) / float(n_locks + 1)
		var max_off: float = maxf(0.0, canal_half() - open_w * 0.5 - 22.0)
		var off: float = rng.randf_range(-max_off, max_off)
		if i == 0:
			off = rng.randf_range(-50.0, 50.0)
		# alternate a cruise lock (MAX 3) with a slow lock (MAX 2);
		# higher levels post more slow locks
		var slow_lock: bool = i % 2 == 1 or (level >= 4 and i % 3 == 2)
		locks.append({"d": d, "open_x": off, "open_w": open_w,
			"limit": 215.0 if slow_lock else 360.0, "passed": false})
	var crate_d: float = 480.0
	while crate_d < finish_dist - 350.0:
		var near_lock: bool = false
		for lk in locks:
			var lock: Dictionary = lk
			if absf(float(lock["d"]) - crate_d) < 210.0:
				near_lock = true
		if not near_lock:
			crates.append({"d": crate_d, "xoff": rng.randf_range(-canal_half() + 70.0, canal_half() - 70.0),
				"taken": false, "phase": rng.randf() * TAU})
		crate_d += rng.randf_range(520.0, 700.0)

# ---------------------------------------------------------------- input
func set_throttle(v: int) -> void:
	if throttle != v:
		throttle = v
		sfx("tap", 0.9 + float(v + 1) * 0.12)

func press(pos: Vector2) -> void:
	if finished:
		return
	if slow_rect().has_point(pos):
		set_throttle(0 if throttle < 0 else -1)
		steer_touch = false
		buzz(18)
	elif fast_rect().has_point(pos):
		set_throttle(0 if throttle > 0 else 1)
		steer_touch = false
		buzz(18)
	else:
		steer_touch = true
		target_x = pos.x

func drag(pos: Vector2, _rel: Vector2) -> void:
	if steer_touch and not finished:
		target_x = pos.x

func release(_pos: Vector2) -> void:
	steer_touch = false

# ---------------------------------------------------------------- tick
func tick_game(delta: float) -> void:
	if finished:
		return
	game_t += delta
	invuln_t = maxf(0.0, invuln_t - delta)
	scrape_cd = maxf(0.0, scrape_cd - delta)
	time_left -= delta
	if time_left <= 0.0:
		time_left = 0.0
		finished = true
		sfx("gameover")
		game_over(false, "Out of time with %dm to go. Locks cleared %d/%d." % [int((finish_dist - dist) / 10.0), locks_done, locks.size()])
		return
	# throttle: braking bites harder than accelerating
	var want: float = throttle_speed()
	var rate: float = 300.0 if want < speed else 155.0
	speed = move_toward(speed, want, rate * delta)
	var prev_dist: float = dist
	dist += speed * delta
	# steering spring toward the finger
	var desired_vx: float = clampf((target_x - boat_x) * 4.5, -540.0, 540.0)
	boat_vx = move_toward(boat_vx, desired_vx, 1500.0 * delta)
	boat_x += boat_vx * delta
	# banks
	var half: float = canal_half()
	var lo: float = W() * 0.5 - half + 38.0
	var hi: float = W() * 0.5 + half - 38.0
	if boat_x < lo or boat_x > hi:
		var impact: float = absf(boat_vx)
		boat_x = clampf(boat_x, lo, hi)
		if impact > 250.0 and scrape_cd <= 0.0 and invuln_t <= 0.0:
			scrape_cd = 1.6
			popup(Vector2(boat_x, boat_y() - 130.0), "BANK SCRAPE!", Color(1.0, 0.62, 0.5))
			burst(Vector2(boat_x, boat_y() - 40.0), Color(0.85, 0.80, 0.70), 16, 240.0)
			do_shake(7.0)
			var was_fast: bool = speed > 340.0
			speed *= 0.55
			boat_vx *= -0.25
			if was_fast:
				damage("bank")
				if finished:
					return
			else:
				sfx("hit", 1.1)
				buzz(40)
		else:
			boat_vx = 0.0
	# locks
	for lk in locks:
		var lock: Dictionary = lk
		if bool(lock["passed"]):
			continue
		var ld: float = float(lock["d"])
		if prev_dist < ld and dist >= ld:
			cross_lock(lock)
			if finished:
				return
	# crates
	for cr in crates:
		var crate: Dictionary = cr
		if bool(crate["taken"]):
			continue
		var dy: float = float(crate["d"]) - dist
		var cx: float = W() * 0.5 + float(crate["xoff"])
		if absf(dy) < 80.0 and absf(boat_x - cx) < 64.0:
			crate["taken"] = true
			crates_got += 1
			add_score(40, Vector2(cx, boat_y() - dy - 46.0), accent())
			burst(Vector2(cx, boat_y() - dy), accent(), 14, 220.0)
			sfx("collect", 1.0 + float(crates_got % 6) * 0.05)
	# chimney smoke puffs while working hard
	smoke_t -= delta
	if smoke_t <= 0.0 and speed > 200.0:
		smoke_t = 0.16
		burst(Vector2(boat_x + 16.0, boat_y() + 58.0), Color(0.92, 0.95, 0.97, 0.55), 1, 26.0)
	# finish
	if dist >= finish_dist:
		finished = true
		var bonus: int = 250 + int(time_left) * 20 + hull * 100
		add_score(bonus, Vector2(boat_x, boat_y() - 170.0), accent())
		burst(Vector2(W() * 0.5, boat_y() - 220.0), accent(), 36, 360.0)
		game_over(true, "Finished with %ds to spare! Locks %d/%d, cargo %d." % [int(time_left), locks_done, locks.size(), crates_got])

func cross_lock(lock: Dictionary) -> void:
	lock["passed"] = true
	var open_cx: float = W() * 0.5 + float(lock["open_x"])
	var open_half: float = float(lock["open_w"]) * 0.5
	var limit: float = float(lock["limit"])
	var through: bool = absf(boat_x - open_cx) <= open_half - 26.0
	if through and speed <= limit + 25.0:
		locks_done += 1
		add_score(100, Vector2(boat_x, boat_y() - 150.0), accent2())
		popup(Vector2(boat_x, boat_y() - 196.0), "LOCK CLEAR!", accent2())
		burst(Vector2(open_cx, boat_y() - 60.0), accent2(), 22, 280.0)
		sfx("success", 1.0 + float(locks_done) * 0.04)
		buzz(25)
	elif through:
		popup(Vector2(boat_x, boat_y() - 170.0), "TOO FAST THROUGH LOCK!", Color(1.0, 0.55, 0.45))
		burst(Vector2(boat_x, boat_y() - 70.0), Color(0.75, 0.90, 1.0), 30, 340.0)
		do_shake(11.0)
		speed = 140.0
		damage("lock speed")
	else:
		popup(Vector2(boat_x, boat_y() - 170.0), "HIT THE LOCK GATE!", Color(1.0, 0.55, 0.45))
		burst(Vector2(boat_x, boat_y() - 80.0), Color(0.72, 0.52, 0.34), 28, 320.0)
		do_shake(12.0)
		speed = 120.0
		boat_vx = 280.0 * signf(open_cx - boat_x)
		target_x = open_cx
		damage("lock gate")

func damage(_why: String) -> void:
	hull -= 1
	invuln_t = 1.2
	sfx("hit", 0.85)
	buzz(75)
	if hull <= 0:
		finished = true
		game_over(false, "The hull gave out. Locks cleared %d/%d, cargo %d." % [locks_done, locks.size(), crates_got])
	else:
		popup(Vector2(W() * 0.5, 196.0), "HULL %d/3" % hull, Color(1.0, 0.70, 0.5))

func next_lock() -> Dictionary:
	for lk in locks:
		var lock: Dictionary = lk
		if not bool(lock["passed"]):
			return lock
	return {}

func hud_text() -> String:
	var hearts_s: String = ""
	for i in 3:
		hearts_s += ("♥" if i < hull else "♡")
	return "%ds %s Locks %d/%d" % [int(ceil(time_left)), hearts_s, locks_done, locks.size()]

# ---------------------------------------------------------------- drawing
func ellipse_pts(centre: Vector2, rx: float, ry: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in 24:
		var a: float = float(i) / 24.0 * TAU
		pts.append(centre + Vector2(cos(a) * rx, sin(a) * ry))
	return pts

func draw_game(c: Control) -> void:
	var w: float = W()
	var h: float = H()
	var half: float = canal_half()
	var cx: float = w * 0.5
	# canal water
	c.draw_rect(Rect2(cx - half, 0, half * 2.0, h), Color(0.07, 0.46, 0.52))
	c.draw_rect(Rect2(cx - half, 0, 26.0, h), Color(0.05, 0.38, 0.45))
	c.draw_rect(Rect2(cx + half - 26.0, 0, 26.0, h), Color(0.05, 0.38, 0.45))
	# ripples scrolling with the boat
	for i in 26:
		var ry: float = fmod(float(i) * 97.0 + dist * 0.96, h + 120.0) - 60.0
		var rx: float = cx - half + 40.0 + hash01(float(i) * 7.0) * (half * 2.0 - 80.0)
		var rw: float = 26.0 + hash01(float(i) * 11.0) * 44.0
		var pts := PackedVector2Array()
		for k in 9:
			var t: float = float(k) / 8.0
			pts.append(Vector2(rx - rw + t * rw * 2.0, ry + sin(t * PI) * 5.0))
		c.draw_polyline(pts, Color(0.65, 0.92, 0.95, 0.35), 3.5, true)
	draw_bank(c, -1.0)
	draw_bank(c, 1.0)
	# finish banner
	var fy: float = boat_y() - (finish_dist - dist)
	if fy > -140.0 and fy < h + 140.0:
		draw_finish(c, fy)
	# locks + crates
	for lk in locks:
		var lock: Dictionary = lk
		var ly: float = boat_y() - (float(lock["d"]) - dist)
		if ly > -220.0 and ly < h + 220.0:
			draw_lock(c, lock, ly)
	for cr in crates:
		var crate: Dictionary = cr
		if bool(crate["taken"]):
			continue
		var cy: float = boat_y() - (float(crate["d"]) - dist)
		if cy < -90.0 or cy > h + 90.0:
			continue
		draw_crate(c, Vector2(cx + float(crate["xoff"]), cy + sin(game_t * 2.6 + float(crate["phase"])) * 4.0))
	draw_wake(c)
	draw_boat(c)
	draw_throttle_ui(c)
	# distance-to-finish ribbon under the HUD
	var prog: float = clampf(dist / finish_dist, 0.0, 1.0)
	rrect(c, Rect2(cx - 170.0, 122.0, 340.0, 18.0), 9, Color(0, 0, 0, 0.45), Color(1, 1, 1, 0.55), 2)
	if prog > 0.01:
		rrect(c, Rect2(cx - 167.0, 125.0, 334.0 * prog, 12.0), 6, accent2())
	c.draw_polygon(PackedVector2Array([Vector2(cx + 182.0, 112.0),
		Vector2(cx + 182.0, 152.0), Vector2(cx + 214.0, 122.0)]), PackedColorArray([accent()]))

func draw_bank(c: Control, side: float) -> void:
	var w: float = W()
	var h: float = H()
	var half: float = canal_half()
	var cx: float = w * 0.5
	var edge_x: float = cx + side * half
	var bank_x: float = 0.0 if side < 0.0 else edge_x
	var bank_w: float = edge_x if side < 0.0 else w - edge_x
	# grass + towpath + stone edging
	c.draw_rect(Rect2(bank_x, 0, bank_w, h), Color(0.24, 0.58, 0.30))
	var path_x: float = edge_x - 52.0 if side < 0.0 else edge_x + 14.0
	if side < 0.0:
		c.draw_rect(Rect2(0, 0, maxf(0.0, edge_x - 66.0), h), Color(0.20, 0.50, 0.27))
	else:
		c.draw_rect(Rect2(edge_x + 66.0, 0, maxf(0.0, w - edge_x - 66.0), h), Color(0.20, 0.50, 0.27))
	c.draw_rect(Rect2(path_x, 0, 38.0, h), Color(0.78, 0.68, 0.50))
	var stone_x: float = edge_x - 14.0 if side < 0.0 else edge_x
	c.draw_rect(Rect2(stone_x, 0, 14.0, h), Color(0.55, 0.57, 0.60))
	for i in 18:
		var sy: float = fmod(float(i) * 84.0 + dist, h + 84.0) - 42.0
		c.draw_line(Vector2(stone_x, sy), Vector2(stone_x + 14.0, sy), Color(0.38, 0.40, 0.44), 3.0, true)
		c.draw_line(Vector2(path_x, sy + 30.0), Vector2(path_x + 38.0, sy + 30.0),
			Color(0.66, 0.56, 0.40, 0.7), 3.0, true)
	# reeds, flowers, bushes scrolling past
	for i in 16:
		var by: float = fmod(float(i) * 173.0 + hash01(float(i) * 5.0 + side) * 90.0 + dist, h + 180.0) - 90.0
		var bx: float = edge_x - side * (20.0 + hash01(float(i) * 9.0) * 26.0)
		for k in 4:
			var lean: float = sin(game_t * 2.0 + float(i + k)) * 4.0
			c.draw_line(Vector2(bx + float(k - 2) * 7.0, by + 16.0),
				Vector2(bx + float(k - 2) * 9.0 + lean, by - 26.0 - hash01(float(i * 4 + k)) * 16.0),
				Color(0.30, 0.72, 0.36), 4.5, true)
		if i % 3 == 0:
			var fx: float = edge_x + side * (78.0 + hash01(float(i) * 13.0) * 30.0)
			if fx > 16.0 and fx < w - 16.0:
				c.draw_circle(Vector2(fx, by), 30.0, Color(0.18, 0.48, 0.26))
				c.draw_circle(Vector2(fx - 12.0, by - 10.0), 19.0, Color(0.26, 0.60, 0.32))
				var fcols: Array[Color] = [Color(1.0, 0.55, 0.65), Color(1.0, 0.85, 0.40), Color(0.95, 0.95, 1.0)]
				for k in 5:
					c.draw_circle(Vector2(fx - 18.0 + hash01(float(i * 7 + k)) * 36.0,
						by - 16.0 + hash01(float(i * 11 + k)) * 30.0), 5.0, fcols[k % fcols.size()])

func draw_lock(c: Control, lock: Dictionary, ly: float) -> void:
	var w: float = W()
	var half: float = canal_half()
	var cx: float = w * 0.5
	var open_cx: float = cx + float(lock["open_x"])
	var open_half: float = float(lock["open_w"]) * 0.5
	var passed: bool = bool(lock["passed"])
	# guide chevrons in the water below the gate
	if not passed:
		for k in 3:
			var gy: float = ly + 86.0 + float(k) * 44.0
			var a: float = 0.55 - float(k) * 0.15
			c.draw_polyline(PackedVector2Array([Vector2(open_cx - 34.0, gy + 18.0),
				Vector2(open_cx, gy - 14.0), Vector2(open_cx + 34.0, gy + 18.0)]), Color(accent2(), a), 8.0, true)
	# stone walls either side of the opening
	var wall_col := Color(0.52, 0.54, 0.58)
	var left_rect := Rect2(cx - half - 30.0, ly - 30.0, (open_cx - open_half) - (cx - half - 30.0), 62.0)
	var right_rect := Rect2(open_cx + open_half, ly - 30.0, (cx + half + 30.0) - (open_cx + open_half), 62.0)
	for rect in [left_rect, right_rect]:
		var r: Rect2 = rect
		if r.size.x <= 4.0:
			continue
		c.draw_rect(r, wall_col)
		c.draw_rect(Rect2(r.position, Vector2(r.size.x, 12.0)), wall_col.lightened(0.16))
		c.draw_rect(Rect2(r.position + Vector2(0, r.size.y - 10.0),
			Vector2(r.size.x, 10.0)), wall_col.darkened(0.22))
		var bx: float = r.position.x + 26.0
		while bx < r.position.x + r.size.x - 8.0:
			c.draw_line(Vector2(bx, r.position.y + 12.0), Vector2(bx, r.position.y + r.size.y - 10.0),
				Color(0.38, 0.40, 0.44), 3.0, true)
			bx += 52.0
	# wooden gate doors swung open against the walls
	var wood := Color(0.48, 0.32, 0.18)
	var wood2 := Color(0.60, 0.41, 0.24)
	c.draw_polygon(PackedVector2Array([Vector2(open_cx - open_half, ly - 30.0),
		Vector2(open_cx - open_half + 16.0, ly + 78.0), Vector2(open_cx - open_half - 26.0, ly + 78.0),
		Vector2(open_cx - open_half - 30.0, ly - 30.0)]), PackedColorArray([wood]))
	c.draw_polygon(PackedVector2Array([Vector2(open_cx + open_half, ly - 30.0),
		Vector2(open_cx + open_half + 30.0, ly - 30.0), Vector2(open_cx + open_half + 26.0, ly + 78.0),
		Vector2(open_cx + open_half - 16.0, ly + 78.0)]), PackedColorArray([wood2]))
	for k in 3:
		var gy2: float = ly - 6.0 + float(k) * 32.0
		c.draw_line(Vector2(open_cx - open_half - 28.0, gy2),
			Vector2(open_cx - open_half + 8.0, gy2 + 14.0), wood.darkened(0.3), 6.0, true)
		c.draw_line(Vector2(open_cx + open_half - 8.0, gy2 + 14.0),
			Vector2(open_cx + open_half + 28.0, gy2), wood2.darkened(0.3), 6.0, true)
	# posts + balance beams
	for side in [-1.0, 1.0]:
		var post_x: float = open_cx + side * open_half
		c.draw_circle(Vector2(post_x, ly - 30.0), 13.0, Color(0.30, 0.20, 0.12))
		c.draw_line(Vector2(post_x, ly - 30.0),
			Vector2(post_x + side * 74.0, ly - 74.0), Color(0.92, 0.92, 0.94), 10.0, true)
		c.draw_line(Vector2(post_x, ly - 30.0),
			Vector2(post_x + side * 74.0, ly - 74.0), Color(0.85, 0.30, 0.30), 4.0, true)
	# speed-limit sign + lamp on the left wall
	var limit: float = float(lock["limit"])
	var sign_pos := Vector2(cx - half + 58.0, ly - 88.0)
	c.draw_line(sign_pos + Vector2(0, 34.0), sign_pos + Vector2(0, 66.0), Color(0.35, 0.28, 0.20), 8.0, true)
	rrect(c, Rect2(sign_pos - Vector2(56, 38), Vector2(112, 76)), 14,
		Color(0.98, 0.97, 0.92), Color(0.85, 0.25, 0.25), 5)
	dtext(c, "MAX", sign_pos + Vector2(0, -16.0), 27, Color(0.75, 0.18, 0.18))
	dtext(c, str(int(limit / 100.0)), sign_pos + Vector2(0, 18.0), 40, Color(0.16, 0.16, 0.20))
	var approaching: bool = not passed and float(lock["d"]) - dist < 1100.0
	if approaching:
		var ok: bool = speed <= limit + 25.0
		var lamp_col: Color = Color(0.30, 0.95, 0.45) if ok else Color(1.0, 0.32, 0.28)
		if not ok and int(game_t * 6.0) % 2 == 0:
			lamp_col = lamp_col.darkened(0.45)
		var lamp := Vector2(cx + half - 46.0, ly - 88.0)
		c.draw_circle(lamp, 30.0, Color(lamp_col, 0.30))
		c.draw_circle(lamp, 19.0, lamp_col)
		c.draw_circle(lamp + Vector2(-6, -6), 6.0, Color(1, 1, 1, 0.85))

func draw_finish(c: Control, fy: float) -> void:
	var half: float = canal_half()
	var cx: float = W() * 0.5
	for i in 12:
		for j in 2:
			var sq := Rect2(cx - half + float(i) * half * 2.0 / 12.0,
				fy - 22.0 + float(j) * 22.0, half * 2.0 / 12.0, 22.0)
			c.draw_rect(sq, Color(0.12, 0.12, 0.16) if (i + j) % 2 == 0 else Color(0.97, 0.97, 0.97))
	for side in [-1.0, 1.0]:
		var post_x: float = cx + side * (half + 12.0)
		c.draw_rect(Rect2(post_x - 7.0, fy - 120.0, 14.0, 150.0), Color(0.45, 0.32, 0.20))
		c.draw_polygon(PackedVector2Array([Vector2(post_x, fy - 120.0),
			Vector2(post_x - side * 52.0, fy - 104.0), Vector2(post_x, fy - 86.0)]), PackedColorArray([accent()]))
	dtext(c, "FINISH", Vector2(cx, fy - 62.0), 40, Color.WHITE)

func draw_crate(c: Control, p: Vector2) -> void:
	c.draw_polygon(ellipse_pts(p + Vector2(0, 30.0), 44.0, 11.0), PackedColorArray([Color(0, 0, 0, 0.28)]))
	c.draw_circle(p, 46.0, Color(accent(), 0.20))
	rrect(c, Rect2(p - Vector2(32, 32), Vector2(64, 64)), 9, Color(0.72, 0.52, 0.30), Color(0.45, 0.30, 0.16), 4)
	c.draw_line(p + Vector2(-32, -11), p + Vector2(32, -11), Color(0.52, 0.36, 0.20), 5.0, true)
	c.draw_line(p + Vector2(-32, 11), p + Vector2(32, 11), Color(0.52, 0.36, 0.20), 5.0, true)
	c.draw_line(p + Vector2(-30, -30), p + Vector2(30, 30), Color(0.58, 0.40, 0.22), 7.0, true)
	c.draw_line(p + Vector2(30, -30), p + Vector2(-30, 30), Color(0.58, 0.40, 0.22), 7.0, true)
	c.draw_polygon(star_points(p, 13.0, 6.0), PackedColorArray([accent()]))

func draw_wake(c: Control) -> void:
	var by: float = boat_y()
	var strength: float = clampf(speed / 465.0, 0.15, 1.0)
	for k in 4:
		var wy: float = by + 92.0 + float(k) * 44.0
		var spread: float = 40.0 + float(k) * 34.0 * strength
		var a: float = (0.55 - float(k) * 0.12) * strength
		c.draw_line(Vector2(boat_x - 24.0, wy - 34.0), Vector2(boat_x - spread, wy + 18.0),
			Color(0.85, 0.97, 0.98, a), 6.0, true)
		c.draw_line(Vector2(boat_x + 24.0, wy - 34.0), Vector2(boat_x + spread, wy + 18.0),
			Color(0.85, 0.97, 0.98, a), 6.0, true)
	for k in 5:
		var fy: float = by + 84.0 + fmod(float(k) * 37.0 + dist * 0.9, 150.0)
		c.draw_polygon(ellipse_pts(Vector2(boat_x + sin(float(k) * 2.4) * 16.0, fy), 20.0 + float(k) * 3.0, 6.0),
			PackedColorArray([Color(0.9, 0.98, 0.99, 0.35 * strength)]))

func draw_boat(c: Control) -> void:
	if invuln_t > 0.0 and int(game_t * 12.0) % 2 == 0:
		return
	var by: float = boat_y() + sin(game_t * 2.2) * 3.0
	var tilt: float = clampf(boat_vx * 0.00045, -0.16, 0.16)
	var centre := Vector2(boat_x, by)
	# hull: long narrowboat, pointed bow up-screen
	var hull_pts := PackedVector2Array()
	var raw: Array = [Vector2(0, -104), Vector2(26, -78), Vector2(36, -30),
		Vector2(36, 62), Vector2(24, 96), Vector2(-24, 96), Vector2(-36, 62), Vector2(-36, -30), Vector2(-26, -78)]
	for p in raw:
		var v: Vector2 = p
		hull_pts.append(centre + v.rotated(tilt))
	c.draw_polygon(ellipse_pts(centre + Vector2(4, 10), 48.0, 112.0), PackedColorArray([Color(0, 0, 0, 0.26)]))
	c.draw_polygon(hull_pts, PackedColorArray([Color(0.16, 0.20, 0.34)]))
	var deck_pts := PackedVector2Array()
	for p in raw:
		var v2: Vector2 = p
		deck_pts.append(centre + (v2 * 0.84 + Vector2(0, 2)).rotated(tilt))
	c.draw_polygon(deck_pts, PackedColorArray([Color(0.72, 0.30, 0.28)]))
	# bow deck flowers + brass tiller at the stern
	var bow := centre + Vector2(0, -72).rotated(tilt)
	var fcols: Array[Color] = [Color(1.0, 0.55, 0.65), Color(1.0, 0.85, 0.40),
		Color(0.95, 0.95, 1.0), Color(0.65, 0.85, 1.0)]
	for k in 7:
		var fp: Vector2 = bow + Vector2(-16.0 + hash01(float(k) * 7.0) * 32.0,
			-8.0 + hash01(float(k) * 11.0) * 26.0)
		c.draw_circle(fp, 7.0, Color(0.25, 0.62, 0.32))
		c.draw_circle(fp, 4.6, fcols[k % fcols.size()])
	c.draw_line(centre + Vector2(0, 96).rotated(tilt),
		centre + Vector2(clampf(-boat_vx * 0.05, -26.0, 26.0), 66).rotated(tilt), Color(0.85, 0.68, 0.35), 8.0, true)
	# cabin with roof, windows, chimney
	var cabin_c: Vector2 = centre + Vector2(0, 8).rotated(tilt)
	rrect(c, Rect2(cabin_c - Vector2(27, 52), Vector2(54, 104)), 12,
		Color(0.98, 0.94, 0.84), Color(0.55, 0.32, 0.22), 3)
	rrect(c, Rect2(cabin_c - Vector2(30, 58), Vector2(60, 30)), 12, Color(0.20, 0.55, 0.48), Color(1, 1, 1, 0.5), 2)
	for k in 3:
		var wy: float = cabin_c.y - 14.0 + float(k) * 30.0
		rrect(c, Rect2(Vector2(cabin_c.x - 19.0, wy), Vector2(15, 20)), 4, Color(0.55, 0.82, 0.95))
		rrect(c, Rect2(Vector2(cabin_c.x + 4.0, wy), Vector2(15, 20)), 4, Color(0.55, 0.82, 0.95))
	rrect(c, Rect2(cabin_c + Vector2(8, 34), Vector2(13, 20)), 4, Color(0.35, 0.30, 0.34))
	# painted roses on the cabin side + name board
	for k in 3:
		var rp: Vector2 = cabin_c + Vector2(-14.0 + float(k) * 14.0, 46.0)
		c.draw_circle(rp, 6.0, Color(0.92, 0.35, 0.45))
		c.draw_circle(rp, 2.8, Color(1.0, 0.75, 0.45))
	# skipper at the stern
	var skip: Vector2 = centre + Vector2(-8, 76).rotated(tilt)
	c.draw_circle(skip, 13.0, Color(0.96, 0.76, 0.60))
	c.draw_arc(skip + Vector2(0, -3), 14.0, PI, TAU, 14, accent(), 9.0, true)
	c.draw_circle(skip + Vector2(-4, 0), 2.6, Color(0.12, 0.12, 0.16))
	c.draw_circle(skip + Vector2(5, 0), 2.6, Color(0.12, 0.12, 0.16))

func draw_throttle_ui(c: Control) -> void:
	var sr: Rect2 = slow_rect()
	var fr: Rect2 = fast_rect()
	var slow_col: Color = accent2().darkened(0.15) if throttle < 0 else panel_col()
	var fast_col: Color = accent().darkened(0.10) if throttle > 0 else panel_col()
	rrect(c, sr, 22, slow_col, Color(1, 1, 1, 0.65), 3)
	rrect(c, fr, 22, fast_col, Color(1, 1, 1, 0.65), 3)
	dtext(c, "▼ SLOW", sr.get_center() + Vector2(0, -14.0), 32, Color.WHITE)
	dtext(c, "lock speed", sr.get_center() + Vector2(0, 24.0), 22, Color(1, 1, 1, 0.85), false)
	dtext(c, "FAST ▲", fr.get_center() + Vector2(0, -14.0), 32, Color.WHITE)
	dtext(c, "open water", fr.get_center() + Vector2(0, 24.0), 22, Color(1, 1, 1, 0.85), false)
	# speed gauge between the buttons, with the next lock's limit tick
	var gx: float = W() * 0.5
	var gy: float = H() - 216.0
	rrect(c, Rect2(gx - 118.0, gy, 236.0, 88.0), 22, panel_col(), Color(1, 1, 1, 0.5), 2)
	var mode: String = "CRUISE" if throttle == 0 else ("SLOW" if throttle < 0 else "FAST")
	dtext(c, "%s  %.1f" % [mode, speed / 100.0], Vector2(gx, gy + 26.0), 30, Color.WHITE)
	var bar := Rect2(gx - 96.0, gy + 52.0, 192.0, 16.0)
	rrect(c, bar, 8, Color(0, 0, 0, 0.5))
	var frac: float = clampf(speed / 520.0, 0.0, 1.0)
	var lock: Dictionary = next_lock()
	var over: bool = false
	if not lock.is_empty() and float(lock["d"]) - dist < 1100.0:
		over = speed > float(lock["limit"]) + 25.0
		var tick_x: float = bar.position.x + bar.size.x * clampf(float(lock["limit"]) / 520.0, 0.0, 1.0)
		c.draw_line(Vector2(tick_x, bar.position.y - 7.0), Vector2(tick_x, bar.position.y + 23.0),
			Color(1.0, 0.40, 0.35), 5.0, true)
	if frac > 0.02:
		rrect(c, Rect2(bar.position + Vector2(2, 2), Vector2((bar.size.x - 4.0) * frac, 12.0)),
			6, Color(1.0, 0.40, 0.35) if over else accent2())

# ---------------------------------------------------------------- bot
# Steers for the next lock opening (or a crate on open water) and works
# the throttle honestly: fast between locks, braking early enough to be
# under each posted limit when the gate arrives.
func selftest_step(_i: int) -> void:
	if finished:
		return
	var lock: Dictionary = next_lock()
	var cx: float = W() * 0.5
	if not lock.is_empty():
		var ahead: float = float(lock["d"]) - dist
		if ahead < 760.0:
			target_x = cx + float(lock["open_x"])
		else:
			target_x = cx
			for cr in crates:
				var crate: Dictionary = cr
				if not bool(crate["taken"]) and float(crate["d"]) > dist \
						and float(crate["d"]) - dist < 700.0:
					target_x = cx + float(crate["xoff"])
					break
		var brake_at: float = 560.0 if float(lock["limit"]) < 260.0 else 400.0
		if ahead < brake_at:
			set_throttle(-1 if float(lock["limit"]) < 260.0 else 0)
		else:
			set_throttle(1)
	else:
		target_x = cx
		set_throttle(1)

# Menu motif (extracted verbatim from core draw_menu_art, "canalboat" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	# water ripples behind the boat
	for k in 3:
		var wy: float = 62.0 + float(k) * 24.0
		var spread: float = 44.0 + float(k) * 26.0
		c.draw_line(center + Vector2(-20, wy - 26.0), center + Vector2(-spread, wy + 14.0),
			Color(accent2(), 0.65 - float(k) * 0.18), 6.0, true)
		c.draw_line(center + Vector2(20, wy - 26.0), center + Vector2(spread, wy + 14.0),
			Color(accent2(), 0.65 - float(k) * 0.18), 6.0, true)
	# lock gate walls + balance beams at the top
	rrect(c, Rect2(center + Vector2(-112, -104), Vector2(58, 40)), 8,
		Color(0.52, 0.54, 0.58), Color(1, 1, 1, 0.6), 2)
	rrect(c, Rect2(center + Vector2(54, -104), Vector2(58, 40)), 8,
		Color(0.52, 0.54, 0.58), Color(1, 1, 1, 0.6), 2)
	c.draw_line(center + Vector2(-54, -84), center + Vector2(-104, -112), Color.WHITE, 9.0, true)
	c.draw_line(center + Vector2(54, -84), center + Vector2(104, -112), Color.WHITE, 9.0, true)
	c.draw_line(center + Vector2(-54, -84), center + Vector2(-104, -112),
		Color(0.85, 0.30, 0.30), 4.0, true)
	c.draw_line(center + Vector2(54, -84), center + Vector2(104, -112),
		Color(0.85, 0.30, 0.30), 4.0, true)
	# speed-limit sign
	rrect(c, Rect2(center + Vector2(-112, -58), Vector2(62, 64)), 10,
		Color(0.98, 0.97, 0.92), Color(0.85, 0.25, 0.25), 4)
	dtext(c, "MAX", center + Vector2(-81, -40), 26, Color(0.75, 0.18, 0.18))
	dtext(c, "3", center + Vector2(-81, -8), 34, Color(0.16, 0.16, 0.20))
	# narrowboat hull, bow up
	var boat_bob: float = sin(time_alive * 2.2) * 4.0
	var boat_c: Vector2 = center + Vector2(10, 6 + boat_bob)
	c.draw_polygon(PackedVector2Array([boat_c + Vector2(0, -96), boat_c + Vector2(30, -66),
		boat_c + Vector2(40, -16), boat_c + Vector2(40, 66), boat_c + Vector2(26, 100),
		boat_c + Vector2(-26, 100), boat_c + Vector2(-40, 66), boat_c + Vector2(-40, -16),
		boat_c + Vector2(-30, -66)]), PackedColorArray([Color(0.16, 0.20, 0.34)]))
	c.draw_polygon(PackedVector2Array([boat_c + Vector2(0, -82), boat_c + Vector2(24, -56),
		boat_c + Vector2(32, -12), boat_c + Vector2(32, 60), boat_c + Vector2(20, 88),
		boat_c + Vector2(-20, 88), boat_c + Vector2(-32, 60), boat_c + Vector2(-32, -12),
		boat_c + Vector2(-24, -56)]), PackedColorArray([Color(0.72, 0.30, 0.28)]))
	# cabin, windows, chimney, roses
	rrect(c, Rect2(boat_c + Vector2(-27, -34), Vector2(54, 96)), 12,
		Color(0.98, 0.94, 0.84), Color(0.55, 0.32, 0.22), 3)
	rrect(c, Rect2(boat_c + Vector2(-30, -40), Vector2(60, 28)), 12,
		Color(0.20, 0.55, 0.48), Color(1, 1, 1, 0.5), 2)
	for k in 3:
		var wy2: float = -2.0 + float(k) * 26.0
		rrect(c, Rect2(boat_c + Vector2(-19, wy2), Vector2(15, 18)), 4, Color(0.55, 0.82, 0.95))
		rrect(c, Rect2(boat_c + Vector2(4, wy2), Vector2(15, 18)), 4, Color(0.55, 0.82, 0.95))
	rrect(c, Rect2(boat_c + Vector2(9, 40), Vector2(13, 18)), 4, Color(0.35, 0.30, 0.34))
	for k in 3:
		var rp: Vector2 = boat_c + Vector2(-14.0 + float(k) * 14.0, 52.0)
		c.draw_circle(rp, 6.0, Color(0.92, 0.35, 0.45))
		c.draw_circle(rp, 2.8, Color(1.0, 0.75, 0.45))
	# bow flowers
	var fcols: Array[Color] = [Color(1.0, 0.55, 0.65), accent(), Color(0.95, 0.95, 1.0)]
	for k in 6:
		var fp: Vector2 = boat_c + Vector2(-16.0 + float(k % 3) * 16.0, -66.0 + float(k / 3) * 18.0)
		c.draw_circle(fp, 8.0, Color(0.25, 0.62, 0.32))
		c.draw_circle(fp, 5.0, fcols[k % fcols.size()])
