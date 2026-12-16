# Scooter City Racing — weave a delivery scooter through city
# traffic against the clock. Twist: delivery stops add time and a
# tip, but the bays sit at the kerb of the risky outer lanes — you
# must pull in and slow right down to hand over the parcel, then
# merge back into traffic that has not stopped for you.
extends "res://scripts/core.gd"

var cars: Array = []       # {d, lane, x, speed, col, kind, passed, seed}
var dist: float = 0.0
var scoot_x: float = 360.0
var scoot_vx: float = 0.0
var target_x: float = 360.0
var speed: float = 0.0
var throttle: int = 0      # -1 brake, 0 cruise, 1 boost
var hull: int = 3
var time_left: float = 40.0
var deliveries: int = 0
var delivery_target: int = 3
var stop_d: float = 1500.0
var stop_side: int = 1     # 1 = right kerb, -1 = left kerb
var stop_len: float = 320.0
var stop_progress: float = 0.0
var stop_active: bool = true
var near_misses: int = 0
var game_t: float = 0.0
var finished: bool = false
var invuln_t: float = 0.0
var steer_touch: bool = false
var popup_side: int = 1
var score_mark: float = 0.0
var next_spawn_d: float = 0.0
var car_cols: Array[Color] = [Color(0.90, 0.36, 0.34), Color(0.30, 0.55, 0.95),
	Color(0.98, 0.78, 0.28), Color(0.42, 0.80, 0.52), Color(0.92, 0.92, 0.94),
	Color(0.62, 0.45, 0.90), Color(0.95, 0.55, 0.28)]

func game_config() -> Dictionary:
	return {
		"title": "Scooter City Racing", "subtitle": "Weave traffic. Deliver on time.",
		"howto": "Ride your delivery scooter through city traffic and finish your delivery round before the clock runs out.\n\nDrag anywhere to weave between lanes. Tap BOOST for speed and BRAKE to slow down (tap again for cruise).\n\nDelivery stops glow at the kerb of the risky outer lanes. Pull into the bay and slow right down inside it to hand over the parcel — each delivery adds 6 seconds and a tip. Sail past too fast and the stop is missed. Squeezing past a car or tram without touching earns a near-miss bonus; crashing costs hull. Three crashes end the shift.",
		"hint": "Drag to weave — slow down in the bay!", "motif": "scooter", "has_levels": true,
		"bg_top": Color(0.16, 0.30, 0.55), "bg_bot": Color(0.24, 0.42, 0.62),
		"accent": Color(1.0, 0.55, 0.22), "accent2": Color(0.30, 0.90, 0.62),
		"panel": Color(0.08, 0.16, 0.32, 0.94), }

func road_left() -> float:
	return 64.0

func road_right() -> float:
	return W() - 64.0

func lane_w() -> float:
	return (road_right() - road_left()) / 4.0

func lane_x(lane: int) -> float:
	return road_left() + lane_w() * (float(lane) + 0.5)

func scoot_y() -> float:
	return H() * 0.70

func bay_x() -> float:
	return road_right() - 40.0 if stop_side > 0 else road_left() + 40.0

func hash01(n: float) -> float:
	var v: float = sin(n * 12.9898) * 43758.5453
	return v - floor(v)

func throttle_speed() -> float:
	if throttle < 0:
		return 175.0
	if throttle > 0:
		return 685.0 + float(mini(level, 8)) * 8.0
	return 465.0 + float(mini(level, 8)) * 6.0

func brake_rect() -> Rect2:
	return Rect2(26.0, H() - 212.0, 156.0, 92.0)

func boost_rect() -> Rect2:
	return Rect2(W() - 182.0, H() - 212.0, 156.0, 92.0)

# ---------------------------------------------------------------- setup
func reset_game() -> void:
	cars.clear()
	dist = 0.0
	scoot_x = lane_x(1)
	target_x = scoot_x
	scoot_vx = 0.0
	speed = 260.0
	throttle = 0
	hull = 3
	deliveries = 0
	delivery_target = mini(3 + (level - 1) / 2, 7)
	time_left = 26.0 + float(delivery_target) * 2.0
	game_t = 0.0
	finished = false
	invuln_t = 0.0
	steer_touch = false
	popup_side = 1
	near_misses = 0
	score_mark = 0.0
	# first stop: right kerb, close enough to teach the loop early
	stop_d = 1500.0
	stop_side = 1
	stop_len = 340.0
	stop_progress = 0.0
	stop_active = true
	# opening traffic already in view, clear of the first bay lane
	spawn_car(620.0, 0, 0)
	spawn_car(880.0, 2, 0)
	spawn_car(1240.0, 1, 0)
	next_spawn_d = 1750.0
	spawn_ahead()

func spawn_car(d: float, lane: int, kind: int) -> void:
	var base_speed: float = rng.randf_range(150.0, 255.0) + float(mini(level, 8)) * 7.0
	if kind == 1:
		base_speed = 205.0
	cars.append({"d": d, "lane": lane, "x": lane_x(lane), "speed": base_speed,
		"col": car_cols[rng.randi() % car_cols.size()], "kind": kind,
		"passed": false, "seed": rng.randf() * 100.0})

func spawn_ahead() -> void:
	# keep traffic populated ~2400px ahead; every row leaves a free
	# lane, and the delivery bay's lane stays clear near the stop
	while next_spawn_d < dist + 2400.0:
		var row_d: float = next_spawn_d
		var density: float = clampf(0.33 + float(level) * 0.04, 0.33, 0.68)
		var free_lane: int = rng.randi() % 4
		var tram_row: bool = level >= 2 and rng.randf() < 0.16
		for lane in 4:
			if lane == free_lane:
				continue
			if tram_row and lane != 1:
				continue
			if rng.randf() > density:
				continue
			# keep the bay approach survivable
			if stop_active and absf(row_d - (stop_d + stop_len * 0.5)) < 420.0:
				var bay_lane: int = 3 if stop_side > 0 else 0
				if lane == bay_lane:
					continue
			spawn_car(row_d + rng.randf_range(-40.0, 40.0), lane,
				1 if (tram_row and lane == 1) else 0)
		next_spawn_d += rng.randf_range(500.0, 660.0) - float(mini(level, 8)) * 18.0

func next_stop() -> void:
	stop_d = dist + rng.randf_range(1750.0, 2150.0)
	# higher levels put more stops on the risky left (fast) kerb
	stop_side = -1 if rng.randf() < clampf(0.30 + float(level) * 0.05, 0.3, 0.65) else 1
	stop_len = maxf(260.0, 340.0 - float(level) * 8.0)
	stop_progress = 0.0
	stop_active = true
	popup(Vector2(W() * 0.5, 196.0),
		"NEW STOP — %s kerb!" % ("LEFT" if stop_side < 0 else "RIGHT"), accent2())
	sfx("select", 1.15)

# ---------------------------------------------------------------- input
func set_throttle(v: int) -> void:
	if throttle != v:
		throttle = v
		sfx("tap", 0.9 + float(v + 1) * 0.14)

func press(pos: Vector2) -> void:
	if finished:
		return
	if brake_rect().has_point(pos):
		set_throttle(0 if throttle < 0 else -1)
		steer_touch = false
		buzz(18)
	elif boost_rect().has_point(pos):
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
	time_left -= delta
	if time_left <= 0.0:
		time_left = 0.0
		finished = true
		sfx("gameover")
		game_over(false, "Shift over — %d of %d deliveries made, %d near misses." % [deliveries, delivery_target, near_misses])
		return
	# throttle: braking bites harder than accelerating
	var want: float = throttle_speed()
	var rate: float = 560.0 if want < speed else 300.0
	speed = move_toward(speed, want, rate * delta)
	dist += speed * delta
	# distance trickle score
	if dist - score_mark >= 400.0:
		score_mark = dist
		add_score(5)
	# steering spring toward the finger, clamped to the road
	target_x = clampf(target_x, road_left() + 34.0, road_right() - 34.0)
	var desired_vx: float = clampf((target_x - scoot_x) * 5.2, -640.0, 640.0)
	scoot_vx = move_toward(scoot_vx, desired_vx, 2600.0 * delta)
	scoot_x = clampf(scoot_x + scoot_vx * delta, road_left() + 32.0, road_right() - 32.0)
	spawn_ahead()
	step_traffic(delta)
	if finished:
		return
	step_stop(delta)

func step_traffic(delta: float) -> void:
	var i: int = cars.size() - 1
	while i >= 0:
		var car: Dictionary = cars[i]
		# traffic brakes for a slower scooter ahead in its lane, so
		# slowing for a delivery bay queues cars instead of rear-ending
		var eff_speed: float = float(car["speed"])
		var rel_before: float = float(car["d"]) - dist
		if rel_before < -110.0 and rel_before > -340.0 \
				and absf(scoot_x - float(car["x"])) < 84.0:
			eff_speed = minf(eff_speed, speed + maxf(0.0, (-rel_before - 150.0)) * 0.8)
		car["d"] = float(car["d"]) + eff_speed * delta
		var rel: float = float(car["d"]) - dist
		var kind: int = int(car["kind"])
		var half_h: float = 168.0 if kind == 1 else 92.0
		var half_w: float = 56.0 if kind == 1 else 52.0
		var dx: float = absf(scoot_x - float(car["x"]))
		# near miss: the vehicle slips behind us, close but untouched
		if not bool(car["passed"]) and rel < -half_h - 40.0:
			car["passed"] = true
			if dx > half_w + 26.0 and dx < half_w + 62.0 and speed > 330.0:
				near_misses += 1
				popup_side = -popup_side
				add_score(30, Vector2(scoot_x + float(popup_side) * 92.0, scoot_y() - 108.0), accent())
				popup(Vector2(scoot_x + float(popup_side) * 92.0, scoot_y() - 152.0),
					"NEAR MISS!", accent())
				sfx("pop", 1.3)
				buzz(16)
		# collision
		if invuln_t <= 0.0 and absf(rel) < half_h + 44.0 and dx < half_w + 27.0:
			crash(car)
			if finished:
				return
		if rel < -520.0:
			cars.remove_at(i)
		i -= 1

func crash(car: Dictionary) -> void:
	hull -= 1
	invuln_t = 1.4
	speed = 150.0
	throttle = 0
	# bounce away from the vehicle
	var away: float = 1.0 if scoot_x >= float(car["x"]) else -1.0
	scoot_vx = away * 340.0
	target_x = clampf(scoot_x + away * 130.0, road_left() + 34.0, road_right() - 34.0)
	burst(Vector2(scoot_x, scoot_y() - 30.0), Color(1.0, 0.62, 0.30), 26, 320.0)
	burst(Vector2(scoot_x, scoot_y() - 30.0), Color(0.85, 0.87, 0.92), 16, 240.0)
	do_shake(12.0)
	buzz(80)
	sfx("hit", 0.85)
	if hull <= 0:
		finished = true
		game_over(false, "The scooter is wrecked. Deliveries %d/%d, near misses %d." % [deliveries, delivery_target, near_misses])
	else:
		popup(Vector2(W() * 0.5, 196.0), "CRASH! Hull %d/3" % hull, Color(1.0, 0.62, 0.5))

func step_stop(delta: float) -> void:
	if not stop_active:
		return
	var in_zone: bool = dist >= stop_d and dist <= stop_d + stop_len
	var in_bay: bool = absf(scoot_x - bay_x()) < 62.0
	if in_zone and in_bay and speed < 240.0:
		# handing over the parcel: progress fills while slow in the bay
		stop_progress += delta / 0.85
		if stop_progress >= 1.0:
			deliver()
			return
	elif in_zone and in_bay and speed >= 240.0:
		stop_progress = maxf(0.0, stop_progress - delta * 0.6)
	if dist > stop_d + stop_len + 60.0:
		stop_active = false
		popup(Vector2(W() * 0.5, 196.0), "MISSED THE STOP!", Color(1.0, 0.66, 0.5))
		sfx("fail", 1.0)
		next_stop()

func deliver() -> void:
	deliveries += 1
	stop_active = false
	stop_progress = 0.0
	var tip: int = 120 + int(time_left) * 2
	time_left += 6.0
	popup_side = -popup_side
	add_score(tip, Vector2(bay_x(), scoot_y() - 150.0), accent2())
	popup(Vector2(W() * 0.5, 196.0), "DELIVERED! +6s", accent2())
	burst(Vector2(bay_x(), scoot_y() - 60.0), accent2(), 26, 300.0)
	sfx("success", 1.0 + float(deliveries) * 0.05)
	buzz(30)
	if deliveries >= delivery_target:
		finished = true
		var bonus: int = 250 + int(time_left) * 15 + hull * 100 + near_misses * 10
		add_score(bonus, Vector2(scoot_x, scoot_y() - 210.0), Color(1.0, 0.86, 0.35))
		burst(Vector2(W() * 0.5, scoot_y() - 260.0), Color(1.0, 0.86, 0.35), 38, 380.0)
		sfx("levelup", 1.0)
		game_over(true, "Round complete! %d deliveries, %ds spare, hull %d/3." % [deliveries, int(time_left), hull])
		return
	next_stop()

func hud_text() -> String:
	var hearts_s: String = ""
	for i in 3:
		hearts_s += ("♥" if i < hull else "♡")
	return "%ds %s Box %d/%d" % [int(ceil(time_left)), hearts_s, deliveries, delivery_target]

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
	draw_city_sides(c)
	# road
	var rl: float = road_left()
	var rr: float = road_right()
	c.draw_rect(Rect2(rl, 0, rr - rl, h), Color(0.23, 0.24, 0.30))
	c.draw_rect(Rect2(rl, 0, 14.0, h), Color(0.20, 0.21, 0.27))
	c.draw_rect(Rect2(rr - 14.0, 0, 14.0, h), Color(0.20, 0.21, 0.27))
	# kerb stripes scrolling
	for i in 22:
		var ky: float = fmod(float(i) * 72.0 + dist, h + 72.0) - 36.0
		var kcol: Color = Color(0.92, 0.36, 0.34) if i % 2 == 0 else Color(0.94, 0.94, 0.92)
		c.draw_rect(Rect2(rl - 12.0, ky, 12.0, 38.0), kcol)
		c.draw_rect(Rect2(rr, ky, 12.0, 38.0), kcol)
	# lane dashes
	for lane in range(1, 4):
		var lx: float = rl + lane_w() * float(lane)
		for i in 14:
			var dy: float = fmod(float(i) * 118.0 + dist, h + 118.0) - 59.0
			# Patch Pass 5 perf: draw_rect, not rrect (42 dashes/frame)
			c.draw_rect(Rect2(lx - 5.0, dy, 10.0, 58.0), Color(0.96, 0.94, 0.86, 0.85))
	# crosswalks every ~1400px
	var cw_base: float = floor(dist / 1400.0) * 1400.0
	for k in 3:
		var cw_d: float = cw_base + float(k) * 1400.0 + 700.0
		var cy: float = scoot_y() - (cw_d - dist)
		if cy > -120.0 and cy < h + 120.0:
			for s in 7:
				c.draw_rect(Rect2(rl + 18.0 + float(s) * (rr - rl - 36.0) / 7.0,
					cy - 34.0, (rr - rl - 36.0) / 7.0 - 18.0, 68.0),
					Color(0.95, 0.95, 0.93, 0.55))
	draw_stop(c)
	# traffic, far to near
	var sorted: Array = cars.duplicate()
	sorted.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a["d"]) > float(b["d"]))
	for car in sorted:
		var rel: float = float(car["d"]) - dist
		var cy2: float = scoot_y() - rel
		if cy2 < -260.0 or cy2 > h + 260.0:
			continue
		if int(car["kind"]) == 1:
			draw_tram(c, car, cy2)
		else:
			draw_car(c, car, cy2)
	draw_scooter(c)
	draw_controls(c)
	# delivery progress ribbon under the HUD
	var prog: float = clampf(float(deliveries) / float(maxi(delivery_target, 1)), 0.0, 1.0)
	rrect(c, Rect2(w * 0.5 - 170.0, 120.0, 340.0, 18.0), 9,
		Color(0, 0, 0, 0.45), Color(1, 1, 1, 0.55), 2)
	if prog > 0.01:
		rrect(c, Rect2(w * 0.5 - 167.0, 123.0, 334.0 * prog, 12.0), 6, accent2())
	draw_parcel(c, Vector2(w * 0.5 + 196.0, 129.0), 0.55)
	# stop direction arrow when the bay is still off-screen
	if stop_active and stop_d - dist > scoot_y() - 60.0:
		var ax: float = bay_x()
		var bob: float = sin(game_t * 5.0) * 7.0
		c.draw_circle(Vector2(ax, 196.0 + bob), 34.0, Color(accent2(), 0.30))
		draw_parcel(c, Vector2(ax, 196.0 + bob), 0.8)
		c.draw_polygon(PackedVector2Array([Vector2(ax - 17.0, 158.0 + bob),
			Vector2(ax + 17.0, 158.0 + bob), Vector2(ax, 132.0 + bob)]),
			PackedColorArray([accent2()]))

func draw_city_sides(c: Control) -> void:
	var w: float = W()
	var h: float = H()
	# pavements
	c.draw_rect(Rect2(0, 0, road_left() - 12.0, h), Color(0.55, 0.56, 0.60))
	c.draw_rect(Rect2(road_right() + 12.0, 0, w - road_right() - 12.0, h), Color(0.55, 0.56, 0.60))
	for side in [-1.0, 1.0]:
		var edge: float = road_left() - 12.0 if side < 0.0 else road_right() + 12.0
		# shopfront blocks scrolling past
		var spacing: float = 300.0
		var first: int = int(floor(dist / spacing))
		for i in range(-1, 7):
			var idx: int = first + i
			var by: float = h - (float(i) * spacing - fmod(dist, spacing)) - spacing
			var seed_v: float = float(idx) * 7.0 + side * 31.0
			var bcol: Color = [Color(0.78, 0.52, 0.42), Color(0.52, 0.62, 0.78),
				Color(0.72, 0.66, 0.50), Color(0.58, 0.48, 0.66)][absi(idx) % 4]
			var bx: float = 0.0 if side < 0.0 else edge + 16.0
			var bw: float = edge - 16.0 if side < 0.0 else w - edge - 16.0
			if bw < 18.0:
				continue
			c.draw_rect(Rect2(bx, by + 8.0, bw, spacing - 16.0), bcol)
			c.draw_rect(Rect2(bx, by + 8.0, bw, 14.0), bcol.darkened(0.22))
			# windows
			for wy in 3:
				var lit: bool = hash01(seed_v + float(wy) * 13.0) > 0.4
				# Patch Pass 5 perf: draw_rect pair, not rrect (48 windows/frame)
				var win := Rect2(bx + bw * 0.22, by + 40.0 + float(wy) * 62.0, bw * 0.56, 42.0)
				c.draw_rect(win, Color(1.0, 0.84, 0.50) if lit else Color(0.62, 0.78, 0.92))
				c.draw_rect(win, Color(0, 0, 0, 0.30), false, 3.0)
			# awning toward the road
			var awn_x: float = edge - 16.0 if side < 0.0 else edge
			var awn_col: Color = accent() if absi(idx) % 2 == 0 else accent2()
			c.draw_polygon(PackedVector2Array([Vector2(awn_x, by + spacing - 88.0),
				Vector2(awn_x + (16.0 if side < 0.0 else 16.0), by + spacing - 70.0),
				Vector2(awn_x + (16.0 if side < 0.0 else 16.0), by + spacing - 34.0),
				Vector2(awn_x, by + spacing - 52.0)]), PackedColorArray([awn_col.darkened(0.08)]))
		# street lamps + trees on the pavement
		for i in 6:
			var ly: float = fmod(float(i) * 340.0 + dist + (170.0 if side > 0.0 else 0.0), h + 340.0) - 170.0
			var lx: float = edge - side * 6.0
			if i % 2 == 0:
				c.draw_circle(Vector2(lx, ly), 26.0, Color(0.30, 0.62, 0.36))
				c.draw_circle(Vector2(lx - 12.0, ly - 10.0), 17.0, Color(0.38, 0.72, 0.42))
				c.draw_circle(Vector2(lx + 10.0, ly + 8.0), 15.0, Color(0.26, 0.55, 0.32))
			else:
				c.draw_circle(Vector2(lx, ly), 17.0, Color(1.0, 0.86, 0.45, 0.35))
				c.draw_circle(Vector2(lx, ly), 8.0, Color(1.0, 0.90, 0.55))

func draw_stop(c: Control) -> void:
	if not stop_active:
		return
	var top_y: float = scoot_y() - (stop_d + stop_len - dist)
	var bot_y: float = scoot_y() - (stop_d - dist)
	if bot_y < -80.0 or top_y > H() + 80.0:
		return
	var bx: float = bay_x()
	var pulse: float = 0.5 + 0.5 * sin(game_t * 5.0)
	# painted bay at the kerb of the outer lane
	var bay_rect := Rect2(bx - 58.0, top_y, 116.0, stop_len)
	c.draw_rect(bay_rect, Color(accent2(), 0.16 + pulse * 0.10))
	for i in 6:
		var sy: float = top_y + float(i) * stop_len / 6.0
		c.draw_line(Vector2(bx - 58.0, sy), Vector2(bx - 58.0, sy + stop_len / 12.0),
			Color(accent2(), 0.95), 7.0, true)
		c.draw_line(Vector2(bx + 58.0, sy), Vector2(bx + 58.0, sy + stop_len / 12.0),
			Color(accent2(), 0.95), 7.0, true)
	c.draw_line(Vector2(bx - 58.0, top_y), Vector2(bx + 58.0, top_y), Color(accent2(), 0.95), 7.0, true)
	c.draw_line(Vector2(bx - 58.0, bot_y), Vector2(bx + 58.0, bot_y), Color(accent2(), 0.95), 7.0, true)
	# chevrons guiding in + parcel marker
	for k in 3:
		var gy: float = bot_y - 40.0 - float(k) * (stop_len - 80.0) / 3.0
		c.draw_polyline(PackedVector2Array([Vector2(bx - 34.0, gy + 20.0),
			Vector2(bx, gy - 16.0), Vector2(bx + 34.0, gy + 20.0)]),
			Color(1, 1, 1, 0.55 - float(k) * 0.12), 9.0, true)
	var mid := Vector2(bx, (top_y + bot_y) * 0.5)
	c.draw_circle(mid, 52.0 + pulse * 6.0, Color(accent2(), 0.28))
	draw_parcel(c, mid, 1.15)
	# shop sign on the pavement beside the bay
	var sign_x: float = road_right() + 34.0 if stop_side > 0 else road_left() - 34.0
	rrect(c, Rect2(sign_x - 30.0, mid.y - 74.0, 60.0, 148.0), 12,
		Color(0.10, 0.42, 0.30), Color(1.0, 0.88, 0.45), 4)
	dtext(c, "S", Vector2(sign_x, mid.y - 48.0), 34, Color(1.0, 0.90, 0.55))
	dtext(c, "H", Vector2(sign_x, mid.y - 12.0), 34, Color(1.0, 0.90, 0.55))
	dtext(c, "O", Vector2(sign_x, mid.y + 24.0), 34, Color(1.0, 0.90, 0.55))
	dtext(c, "P", Vector2(sign_x, mid.y + 60.0), 34, Color(1.0, 0.90, 0.55))
	# handover progress ring over the scooter while delivering
	if stop_progress > 0.01:
		var pc := Vector2(scoot_x, scoot_y() - 118.0)
		c.draw_circle(pc, 34.0, Color(0, 0, 0, 0.50))
		c.draw_arc(pc, 27.0, -PI * 0.5, -PI * 0.5 + TAU * clampf(stop_progress, 0.0, 1.0),
			28, accent2(), 10.0, true)
		draw_parcel(c, pc, 0.55)

func draw_parcel(c: Control, p: Vector2, sc: float) -> void:
	rrect(c, Rect2(p - Vector2(24, 20) * sc, Vector2(48, 40) * sc), int(6.0 * sc),
		Color(0.82, 0.62, 0.38), Color(0.55, 0.38, 0.20), maxi(2, int(3.0 * sc)))
	c.draw_line(p + Vector2(-24, -6) * sc, p + Vector2(24, -6) * sc, Color(0.62, 0.44, 0.24), 4.0 * sc, true)
	c.draw_line(p + Vector2(0, -20) * sc, p + Vector2(0, 20) * sc, Color(0.92, 0.80, 0.55), 7.0 * sc, true)
	rrect(c, Rect2(p + Vector2(6, 2) * sc, Vector2(14, 11) * sc), 2, Color(0.98, 0.97, 0.92))

func draw_car(c: Control, car: Dictionary, cy: float) -> void:
	var cx: float = float(car["x"])
	var col: Color = car["col"]
	var centre := Vector2(cx, cy)
	c.draw_polygon(ellipse_pts(centre + Vector2(5, 8), 56.0, 98.0),
		PackedColorArray([Color(0, 0, 0, 0.30)]))
	# wheels
	for wx in [-50.0, 50.0]:
		for wy in [-58.0, 58.0]:
			rrect(c, Rect2(centre + Vector2(wx - 9.0, wy - 20.0), Vector2(18, 40)), 7,
				Color(0.12, 0.12, 0.16))
	# body + bonnet/boot shading
	rrect(c, Rect2(centre - Vector2(52, 92), Vector2(104, 184)), 30, col, col.darkened(0.35), 3)
	rrect(c, Rect2(centre - Vector2(44, 92), Vector2(88, 40)), 20, col.lightened(0.14))
	rrect(c, Rect2(centre + Vector2(-44, 56), Vector2(88, 36)), 18, col.darkened(0.10))
	# cabin: windscreen, roof, rear window
	rrect(c, Rect2(centre - Vector2(42, 52), Vector2(84, 30)), 12, Color(0.62, 0.82, 0.94))
	rrect(c, Rect2(centre - Vector2(44, 24), Vector2(88, 62)), 16, col.lightened(0.08), col.darkened(0.25), 3)
	rrect(c, Rect2(centre - Vector2(40, -40), Vector2(80, 24)), 10, Color(0.52, 0.72, 0.86))
	c.draw_line(centre + Vector2(-30, -46), centre + Vector2(6, -28), Color(1, 1, 1, 0.65), 6.0, true)
	# mirrors, lights, plate
	c.draw_circle(centre + Vector2(-56, -44), 9.0, col.darkened(0.15))
	c.draw_circle(centre + Vector2(56, -44), 9.0, col.darkened(0.15))
	for lx in [-34.0, 34.0]:
		c.draw_circle(centre + Vector2(lx, -86), 10.0, Color(1.0, 0.94, 0.70))
		c.draw_circle(centre + Vector2(lx, 86), 9.0, Color(0.92, 0.28, 0.28))
	rrect(c, Rect2(centre + Vector2(-20, 70), Vector2(40, 14)), 4, Color(0.96, 0.96, 0.94))
	# taxi sign on some cars
	if hash01(float(car["seed"])) > 0.72:
		rrect(c, Rect2(centre - Vector2(30, 16), Vector2(60, 26)), 7,
			Color(1.0, 0.85, 0.30), Color(0.60, 0.45, 0.10), 3)
		dtext(c, "TAXI", centre + Vector2(0, -3), 21, Color(0.25, 0.20, 0.08))

func draw_tram(c: Control, car: Dictionary, cy: float) -> void:
	var cx: float = float(car["x"])
	var centre := Vector2(cx, cy)
	# rails under the tram lane
	for rx in [-30.0, 30.0]:
		c.draw_line(Vector2(cx + rx, cy - 240.0), Vector2(cx + rx, cy + 240.0),
			Color(0.72, 0.74, 0.78, 0.8), 5.0, true)
	c.draw_polygon(ellipse_pts(centre + Vector2(6, 10), 62.0, 176.0),
		PackedColorArray([Color(0, 0, 0, 0.30)]))
	var body_col := Color(0.16, 0.62, 0.58)
	rrect(c, Rect2(centre - Vector2(56, 168), Vector2(112, 336)), 34, body_col, body_col.darkened(0.35), 3)
	rrect(c, Rect2(centre - Vector2(56, 168), Vector2(112, 52)), 26, Color(0.98, 0.80, 0.32))
	rrect(c, Rect2(centre + Vector2(-56, 122), Vector2(112, 46)), 24, Color(0.98, 0.80, 0.32))
	# window band + doors
	for i in 6:
		var wy: float = -102.0 + float(i) * 38.0
		rrect(c, Rect2(centre + Vector2(-44, wy), Vector2(38, 28)), 6, Color(0.68, 0.86, 0.95))
		rrect(c, Rect2(centre + Vector2(6, wy), Vector2(38, 28)), 6, Color(0.68, 0.86, 0.95))
	c.draw_line(centre + Vector2(0, -112), centre + Vector2(0, 118), body_col.darkened(0.3), 5.0, true)
	# pantograph + headlights + bell
	c.draw_polyline(PackedVector2Array([centre + Vector2(-26, 30), centre + Vector2(0, -6),
		centre + Vector2(26, 30)]), Color(0.25, 0.27, 0.34), 6.0, true)
	c.draw_line(centre + Vector2(-34, -10), centre + Vector2(34, -10), Color(0.25, 0.27, 0.34), 6.0, true)
	for lx in [-34.0, 34.0]:
		c.draw_circle(centre + Vector2(lx, -152), 12.0, Color(1.0, 0.94, 0.70))
		c.draw_circle(centre + Vector2(lx, 154), 10.0, Color(0.92, 0.28, 0.28))
	dtext(c, "TRAM", centre + Vector2(0, -140), 28, Color(0.20, 0.24, 0.30))

func draw_scooter(c: Control) -> void:
	if invuln_t > 0.0 and int(game_t * 12.0) % 2 == 0:
		return
	var lean: float = clampf(scoot_vx * 0.00045, -0.30, 0.30)
	var centre := Vector2(scoot_x, scoot_y())
	# speed streaks when boosting
	if throttle > 0 and speed > 560.0:
		for k in 6:
			var sx: float = scoot_x - 70.0 + float(k) * 28.0
			var sy: float = scoot_y() + fmod(float(k) * 53.0 + dist * 1.6, 190.0) - 40.0
			c.draw_line(Vector2(sx, sy), Vector2(sx, sy + 52.0), Color(1, 1, 1, 0.35), 5.0, true)
	c.draw_polygon(ellipse_pts(centre + Vector2(5, 12), 42.0, 76.0),
		PackedColorArray([Color(0, 0, 0, 0.32)]))
	# wheels (front turned with steering)
	var front := centre + Vector2(sin(lean * 2.2) * 14.0, -58.0)
	rrect(c, Rect2(front - Vector2(9, 24), Vector2(18, 48)), 8, Color(0.12, 0.12, 0.16))
	rrect(c, Rect2(centre + Vector2(-9, 34), Vector2(18, 46)), 8, Color(0.12, 0.12, 0.16))
	c.draw_circle(front, 7.0, Color(0.75, 0.78, 0.84))
	c.draw_circle(centre + Vector2(0, 57), 7.0, Color(0.75, 0.78, 0.84))
	# leg shield + floorboard + rear body, leaning as one
	var shield_pts := PackedVector2Array()
	for p in [Vector2(-26, -64), Vector2(26, -64), Vector2(20, -6), Vector2(-20, -6)]:
		var v: Vector2 = p
		shield_pts.append(centre + v.rotated(lean))
	c.draw_polygon(shield_pts, PackedColorArray([accent()]))
	var shield_hi := PackedVector2Array()
	for p in [Vector2(-18, -60), Vector2(2, -60), Vector2(0, -12), Vector2(-14, -12)]:
		var v2: Vector2 = p
		shield_hi.append(centre + v2.rotated(lean))
	c.draw_polygon(shield_hi, PackedColorArray([accent().lightened(0.30)]))
	var body_pts := PackedVector2Array()
	for p in [Vector2(-24, 2), Vector2(24, 2), Vector2(28, 52), Vector2(14, 70),
			Vector2(-14, 70), Vector2(-28, 52)]:
		var v3: Vector2 = p
		body_pts.append(centre + v3.rotated(lean))
	c.draw_polygon(body_pts, PackedColorArray([accent().darkened(0.08)]))
	# headlight + handlebar + mirrors
	var lamp: Vector2 = centre + Vector2(0, -66).rotated(lean)
	c.draw_circle(lamp, 20.0, Color(1.0, 0.92, 0.60, 0.35))
	c.draw_circle(lamp, 12.0, Color(1.0, 0.95, 0.72))
	var bar_l: Vector2 = centre + Vector2(-44, -44).rotated(lean)
	var bar_r: Vector2 = centre + Vector2(44, -44).rotated(lean)
	c.draw_line(bar_l, bar_r, Color(0.25, 0.27, 0.34), 9.0, true)
	c.draw_circle(bar_l + Vector2(-4, -12), 10.0, Color(0.70, 0.85, 0.95))
	c.draw_circle(bar_r + Vector2(4, -12), 10.0, Color(0.70, 0.85, 0.95))
	# rider: jacket, arms to the bars, helmet
	var jacket := Color(0.18, 0.42, 0.78)
	c.draw_line(centre + Vector2(-20, -6).rotated(lean), bar_l + Vector2(6, 2), jacket, 15.0, true)
	c.draw_line(centre + Vector2(20, -6).rotated(lean), bar_r + Vector2(-6, 2), jacket, 15.0, true)
	c.draw_circle(bar_l + Vector2(6, 2), 9.0, Color(0.96, 0.76, 0.60))
	c.draw_circle(bar_r + Vector2(-6, 2), 9.0, Color(0.96, 0.76, 0.60))
	var torso_pts := PackedVector2Array()
	for i in 20:
		var a: float = float(i) / 20.0 * TAU
		torso_pts.append(centre + (Vector2(cos(a) * 27.0, 8.0 + sin(a) * 30.0)).rotated(lean))
	c.draw_polygon(torso_pts, PackedColorArray([jacket]))
	c.draw_line(centre + Vector2(0, -18).rotated(lean), centre + Vector2(0, 34).rotated(lean),
		Color(1.0, 0.85, 0.35), 8.0, true)
	var helmet: Vector2 = centre + Vector2(0, -30).rotated(lean)
	c.draw_circle(helmet, 24.0, Color(0.94, 0.94, 0.96))
	c.draw_arc(helmet, 24.0, PI * 0.95, PI * 2.05, 20, accent(), 15.0, true)
	rrect(c, Rect2(helmet + Vector2(-17, -22), Vector2(34, 13)), 6, Color(0.30, 0.55, 0.80))
	# delivery box on the back with a parcel mark
	var box_c: Vector2 = centre + Vector2(0, 62).rotated(lean)
	rrect(c, Rect2(box_c - Vector2(34, 26), Vector2(68, 52)), 12,
		Color(0.12, 0.55, 0.42), Color(1, 1, 1, 0.8), 3)
	draw_parcel(c, box_c, 0.72)
	# exhaust puffs while working hard
	if speed > 380.0 and int(game_t * 14.0) % 3 == 0:
		c.draw_circle(centre + Vector2(16, 84), 8.0, Color(0.92, 0.94, 0.96, 0.45))

func draw_controls(c: Control) -> void:
	var br: Rect2 = brake_rect()
	var fr: Rect2 = boost_rect()
	rrect(c, br, 24, Color(0.85, 0.30, 0.28) if throttle < 0 else panel_col(),
		Color(1, 1, 1, 0.65), 3)
	rrect(c, fr, 24, accent().darkened(0.08) if throttle > 0 else panel_col(),
		Color(1, 1, 1, 0.65), 3)
	dtext(c, "▼ BRAKE", br.get_center() + Vector2(0, -13.0), 29, Color.WHITE)
	dtext(c, "for the bay", br.get_center() + Vector2(0, 24.0), 26, Color(1, 1, 1, 0.95), false)
	dtext(c, "BOOST ▲", fr.get_center() + Vector2(0, -13.0), 29, Color(0.18, 0.10, 0.03) if throttle > 0 else Color.WHITE)
	dtext(c, "open road", fr.get_center() + Vector2(0, 24.0), 26, Color(0.18, 0.10, 0.03, 0.95) if throttle > 0 else Color(1, 1, 1, 0.95), false)
	# speed gauge + stop distance between the buttons
	var gx: float = W() * 0.5
	var gy: float = H() - 212.0
	rrect(c, Rect2(gx - 112.0, gy, 224.0, 92.0), 22, panel_col(), Color(1, 1, 1, 0.5), 2)
	var mode: String = "CRUISE" if throttle == 0 else ("BRAKE" if throttle < 0 else "BOOST")
	dtext(c, "%s  %d" % [mode, int(speed / 9.0)], Vector2(gx, gy + 25.0), 30, Color.WHITE)
	var bar := Rect2(gx - 92.0, gy + 48.0, 184.0, 15.0)
	rrect(c, bar, 7, Color(0, 0, 0, 0.5))
	var frac: float = clampf(speed / 760.0, 0.0, 1.0)
	if frac > 0.02:
		rrect(c, Rect2(bar.position + Vector2(2, 2), Vector2((bar.size.x - 4.0) * frac, 11.0)),
			5, accent2() if speed < 240.0 else accent())
	# bay-speed tick: stay left of it inside the stop
	var tick_x: float = bar.position.x + bar.size.x * 240.0 / 760.0
	c.draw_line(Vector2(tick_x, bar.position.y - 6.0), Vector2(tick_x, bar.position.y + 21.0),
		Color(1.0, 0.45, 0.40), 5.0, true)
	if stop_active:
		var to_stop: float = maxf(0.0, stop_d - dist)
		dtext(c, "STOP %dm %s" % [int(to_stop / 10.0), "◀" if stop_side < 0 else "▶"],
			Vector2(gx, gy + 80.0), 25, accent2())

func bot_guard() -> bool:
	# never merge sideways into a vehicle alongside or just behind in
	# the target lane: hold position and let it clear first
	if absf(target_x - scoot_x) < 24.0:
		return false
	for car in cars:
		var rel: float = float(car["d"]) - dist
		if rel < -175.0 or rel > 175.0:
			continue
		var car_x: float = float(car["x"])
		var at_target: bool = absf(car_x - target_x) < 88.0
		var crossing: bool = (car_x > scoot_x + 25.0 and car_x < target_x - 25.0) \
			or (car_x < scoot_x - 25.0 and car_x > target_x + 25.0)
		if at_target or crossing:
			target_x = scoot_x
			return true
	return false

# ---------------------------------------------------------------- bot
# Weaves to the safest lane, then commits to the delivery bay early:
# lines up on the kerb, brakes to handover speed inside the zone,
# and only boosts again once the road ahead is clear.
func selftest_step(_i: int) -> void:
	if finished:
		return
	var to_stop: float = stop_d - dist if stop_active else 1e9
	var in_stop: bool = stop_active and dist >= stop_d - 60.0 \
		and dist <= stop_d + stop_len
	if in_stop or (stop_active and to_stop < 950.0):
		# a vehicle in the bay lane ahead must clear before we commit:
		# wait in the next lane over, braking, then pull in behind it
		var blocker_rel: float = 1e9
		for car in cars:
			var rel: float = float(car["d"]) - dist
			if absf(float(car["x"]) - bay_x()) < 100.0 \
					and rel > -90.0 and rel < to_stop + 300.0:
				blocker_rel = minf(blocker_rel, rel)
		if blocker_rel < 1e8 and not in_stop and to_stop > 150.0:
			target_x = lane_x(2 if stop_side > 0 else 1)
			set_throttle(-1 if blocker_rel < 460.0 else 0)
			if bot_guard():
				set_throttle(0)
			return
		target_x = bay_x()
		if to_stop < 520.0 or in_stop:
			set_throttle(-1)
		else:
			set_throttle(0)
		if bot_guard() and not in_stop:
			set_throttle(0)
		return
	# choose the lane with the least predicted danger: every vehicle
	# ahead penalises nearby lanes, more as it gets closer
	var best_lane: int = 1
	var best_score: float = 1e18
	var cur_lane: int = clampi(int(round((scoot_x - road_left()) / lane_w() - 0.5)), 0, 3)
	for lane in range(maxi(0, cur_lane - 1), mini(3, cur_lane + 1) + 1):
		var cand: float = lane_x(lane)
		var danger: float = absf(cand - scoot_x) * 0.30
		for car in cars:
			var rel: float = float(car["d"]) - dist
			if rel < -170.0 or rel > 1050.0:
				continue
			var overlap: float = clampf(1.0 - absf(cand - float(car["x"])) / 155.0, 0.0, 1.0)
			if overlap <= 0.0:
				continue
			var urgency: float = clampf(1.0 - maxf(rel, 0.0) / 1050.0, 0.0, 1.0)
			danger += overlap * overlap * (160.0 + 900.0 * urgency * urgency)
			if rel < 300.0 and overlap > 0.45:
				danger += 1400.0
			# crossing through a vehicle alongside is the real killer
			var car_x: float = float(car["x"])
			if rel > -190.0 and rel < 340.0 \
					and ((car_x > scoot_x + 30.0 and car_x < cand - 30.0) \
					or (car_x < scoot_x - 30.0 and car_x > cand + 30.0)):
				danger += 1500.0 * (1.0 - absf(rel) / 420.0)
		if stop_active and ((stop_side > 0 and lane == 3) or (stop_side < 0 and lane == 0)):
			danger -= 45.0
		if danger < best_score:
			best_score = danger
			best_lane = lane
	target_x = lane_x(best_lane)
	# throttle: boost on a clear road, brake if boxed in close
	var ahead_clear: float = 1500.0
	for car in cars:
		var rel2: float = float(car["d"]) - dist
		if rel2 > 0.0 and absf(float(car["x"]) - scoot_x) < 86.0:
			ahead_clear = minf(ahead_clear, rel2)
	if best_score > 700.0:
		# boxed in: brake and let the traffic pull away
		set_throttle(-1)
	elif ahead_clear < 340.0 and absf(target_x - scoot_x) > 60.0:
		set_throttle(-1)
	elif best_score < 180.0 and ahead_clear > 720.0 and to_stop > 1500.0:
		set_throttle(1)
	else:
		set_throttle(0)
	if bot_guard() and throttle < 0:
		# pull ahead of the vehicle alongside instead of braking into it
		set_throttle(0)

# Menu motif (extracted verbatim from core draw_menu_art, "scooter" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	# city street, traffic car, delivery bay, scooter and rider
	rrect(c, Rect2(center + Vector2(-74, -118), Vector2(148, 236)), 14,
		Color(0.23, 0.24, 0.31))
	for sc_i in 5:
		var sc_dy: float = -104.0 + float(sc_i) * 52.0 \
			+ fmod(time_alive * 130.0, 52.0)
		rrect(c, Rect2(center + Vector2(-40, sc_dy), Vector2(7, 30)), 3,
			Color(0.96, 0.94, 0.86, 0.9))
		rrect(c, Rect2(center + Vector2(34, sc_dy), Vector2(7, 30)), 3,
			Color(0.96, 0.94, 0.86, 0.9))
	for sc_k in 6:
		var sc_ky: float = -112.0 + float(sc_k) * 42.0
		var sc_kcol: Color = Color(0.92, 0.36, 0.34) if sc_k % 2 == 0 \
			else Color(0.94, 0.94, 0.92)
		c.draw_rect(Rect2(center + Vector2(-84, sc_ky), Vector2(10, 24)), sc_kcol)
		c.draw_rect(Rect2(center + Vector2(74, sc_ky), Vector2(10, 24)), sc_kcol)
	# shopfronts either side
	for sc_side in [-1.0, 1.0]:
		var sc_bx: float = -122.0 if sc_side < 0.0 else 92.0
		rrect(c, Rect2(center + Vector2(sc_bx, -108), Vector2(30, 96)), 5,
			Color(0.78, 0.52, 0.42) if sc_side < 0.0 else Color(0.52, 0.62, 0.78))
		rrect(c, Rect2(center + Vector2(sc_bx, 2), Vector2(30, 96)), 5,
			Color(0.58, 0.48, 0.66) if sc_side < 0.0 else Color(0.72, 0.66, 0.50))
		for sc_w in 3:
			rrect(c, Rect2(center + Vector2(sc_bx + 7.0, -92.0 + float(sc_w) * 30.0),
				Vector2(16, 20)), 3, Color(1.0, 0.84, 0.50))
			rrect(c, Rect2(center + Vector2(sc_bx + 7.0, 18.0 + float(sc_w) * 30.0),
				Vector2(16, 20)), 3, Color(0.68, 0.84, 0.95))
	# traffic car ahead in the left lane
	var sc_car: Vector2 = center + Vector2(-38, -72 + sin(time_alive * 2.0) * 3.0)
	rrect(c, Rect2(sc_car - Vector2(27, 46), Vector2(54, 92)), 16,
		Color(0.30, 0.55, 0.95), Color(0.18, 0.36, 0.68), 2)
	rrect(c, Rect2(sc_car - Vector2(22, 27), Vector2(44, 16)), 7,
		Color(0.62, 0.82, 0.94))
	rrect(c, Rect2(sc_car - Vector2(23, 12), Vector2(46, 32)), 9,
		Color(0.38, 0.62, 0.98))
	rrect(c, Rect2(sc_car - Vector2(21, -22), Vector2(42, 13)), 6,
		Color(0.52, 0.72, 0.86))
	c.draw_circle(sc_car + Vector2(-17, -42), 6, Color(1.0, 0.94, 0.70))
	c.draw_circle(sc_car + Vector2(17, -42), 6, Color(1.0, 0.94, 0.70))
	c.draw_circle(sc_car + Vector2(-17, 43), 5, Color(0.92, 0.28, 0.28))
	c.draw_circle(sc_car + Vector2(17, 43), 5, Color(0.92, 0.28, 0.28))
	# glowing delivery bay at the right kerb + parcel + sign
	var sc_pulse: float = 0.5 + 0.5 * sin(time_alive * 5.0)
	var sc_bay := Rect2(center + Vector2(30, -34), Vector2(44, 118))
	c.draw_rect(sc_bay, Color(accent2(), 0.18 + sc_pulse * 0.12))
	for sc_s in 4:
		var sc_sy: float = -34.0 + float(sc_s) * 30.0
		c.draw_line(center + Vector2(30, sc_sy), center + Vector2(30, sc_sy + 16),
			Color(accent2(), 0.95), 5.0, true)
		c.draw_line(center + Vector2(74, sc_sy), center + Vector2(74, sc_sy + 16),
			Color(accent2(), 0.95), 5.0, true)
	var sc_mid: Vector2 = center + Vector2(52, 25)
	c.draw_circle(sc_mid, 27.0 + sc_pulse * 3.0, Color(accent2(), 0.30))
	rrect(c, Rect2(sc_mid - Vector2(17, 14), Vector2(34, 28)), 4,
		Color(0.82, 0.62, 0.38), Color(0.55, 0.38, 0.20), 2)
	c.draw_line(sc_mid + Vector2(0, -14), sc_mid + Vector2(0, 14),
		Color(0.92, 0.80, 0.55), 6.0, true)
	rrect(c, Rect2(center + Vector2(80, -16), Vector2(54, 74)), 8,
		Color(0.10, 0.42, 0.30), Color(1.0, 0.88, 0.45), 3)
	dtext(c, "SHOP", center + Vector2(107, 21), 19, Color(1.0, 0.90, 0.55))
	# the scooter, weaving in with a lean
	var sc_lean: float = sin(time_alive * 2.4) * 0.20
	var sc_o: Vector2 = center + Vector2(-16 + sin(time_alive * 2.4) * 10.0, 52)
	rrect(c, Rect2(sc_o + Vector2(-6, -52).rotated(sc_lean), Vector2(12, 32)), 6,
		Color(0.12, 0.12, 0.16))
	rrect(c, Rect2(sc_o + Vector2(-6, 24).rotated(sc_lean), Vector2(12, 30)), 6,
		Color(0.12, 0.12, 0.16))
	var sc_shield := PackedVector2Array()
	for sc_p in [Vector2(-18, -46), Vector2(18, -46), Vector2(14, -4), Vector2(-14, -4)]:
		var sc_v: Vector2 = sc_p
		sc_shield.append(sc_o + sc_v.rotated(sc_lean))
	c.draw_polygon(sc_shield, PackedColorArray([accent()]))
	var sc_body := PackedVector2Array()
	for sc_p2 in [Vector2(-17, 0), Vector2(17, 0), Vector2(20, 38),
			Vector2(10, 50), Vector2(-10, 50), Vector2(-20, 38)]:
		var sc_v2: Vector2 = sc_p2
		sc_body.append(sc_o + sc_v2.rotated(sc_lean))
	c.draw_polygon(sc_body, PackedColorArray([accent().darkened(0.08)]))
	var sc_lamp: Vector2 = sc_o + Vector2(0, -48).rotated(sc_lean)
	c.draw_circle(sc_lamp, 15, Color(1.0, 0.92, 0.60, 0.35))
	c.draw_circle(sc_lamp, 9, Color(1.0, 0.95, 0.72))
	var sc_bar_l: Vector2 = sc_o + Vector2(-32, -32).rotated(sc_lean)
	var sc_bar_r: Vector2 = sc_o + Vector2(32, -32).rotated(sc_lean)
	c.draw_line(sc_bar_l, sc_bar_r, Color(0.25, 0.27, 0.34), 7.0, true)
	c.draw_circle(sc_bar_l + Vector2(-3, -9), 8, Color(0.70, 0.85, 0.95))
	c.draw_circle(sc_bar_r + Vector2(3, -9), 8, Color(0.70, 0.85, 0.95))
	# rider: jacket, arms, helmet
	c.draw_line(sc_o + Vector2(-15, -4).rotated(sc_lean), sc_bar_l + Vector2(5, 2),
		Color(0.18, 0.42, 0.78), 12.0, true)
	c.draw_line(sc_o + Vector2(15, -4).rotated(sc_lean), sc_bar_r + Vector2(-5, 2),
		Color(0.18, 0.42, 0.78), 12.0, true)
	var sc_torso := PackedVector2Array()
	for sc_t in 18:
		var sc_a: float = float(sc_t) / 18.0 * TAU
		sc_torso.append(sc_o + Vector2(cos(sc_a) * 20.0, 6.0 + sin(sc_a) * 22.0).rotated(sc_lean))
	c.draw_polygon(sc_torso, PackedColorArray([Color(0.18, 0.42, 0.78)]))
	c.draw_line(sc_o + Vector2(0, -13).rotated(sc_lean),
		sc_o + Vector2(0, 25).rotated(sc_lean), Color(1.0, 0.85, 0.35), 7.0, true)
	var sc_helmet: Vector2 = sc_o + Vector2(0, -22).rotated(sc_lean)
	c.draw_circle(sc_helmet, 18, Color(0.94, 0.94, 0.96))
	c.draw_arc(sc_helmet, 18, PI * 0.95, PI * 2.05, 16, accent(), 11.0, true)
	rrect(c, Rect2(sc_helmet + Vector2(-13, -17), Vector2(26, 10)), 4,
		Color(0.30, 0.55, 0.80))
	# delivery box on the back
	var sc_box: Vector2 = sc_o + Vector2(0, 46).rotated(sc_lean)
	rrect(c, Rect2(sc_box - Vector2(25, 19), Vector2(50, 38)), 9,
		Color(0.12, 0.55, 0.42), Color(1, 1, 1, 0.8), 2)
	rrect(c, Rect2(sc_box - Vector2(13, 10), Vector2(26, 20)), 3,
		Color(0.82, 0.62, 0.38), Color(0.55, 0.38, 0.20), 2)
	c.draw_line(sc_box + Vector2(0, -10), sc_box + Vector2(0, 10),
		Color(0.92, 0.80, 0.55), 5.0, true)
	c.draw_polygon(star_points(center + Vector2(-104, -96), 14, 6.5),
		PackedColorArray([accent()]))
