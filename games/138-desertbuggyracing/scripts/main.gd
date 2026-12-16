# Desert Buggy Racing — side-view dune buggy over rolling dunes.
# Twist: cresting a dune at speed launches the buggy airborne over
# the hazard waiting in the trough beyond it. In the air the pedals
# pitch the buggy (gas nose-up, brake nose-down), and the landing
# angle against the slope decides a clean touchdown bonus or a
# nose-dive strike. Fuel cans and checkpoint arches keep the run
# to the oasis alive.
extends "res://scripts/core.gd"

const GRAV := 1050.0
const MAX_SPEED := 640.0

var bx: float = 0.0        # world x of the buggy
var by: float = 0.0        # world y (screen-style, down is +)
var vx: float = 0.0
var vy: float = 0.0
var speed: float = 0.0     # ground speed along the slope
var angle: float = 0.0     # buggy pitch, radians, + = nose down
var ang_vel: float = 0.0
var grounded: bool = true
var gas: bool = false
var brake: bool = false
var hearts: int = 3
var fuel: float = 100.0
var time_left: float = 50.0
var goal_x: float = 10800.0
var game_t: float = 0.0
var air_t: float = 0.0
var air_start_x: float = 0.0
var best_air: float = 0.0
var clears: int = 0
var cans_got: int = 0
var finished: bool = false
var invuln_t: float = 0.0
var popup_side: int = 1
var score_mark: float = 0.0
var wheel_spin: float = 0.0
var dust_t: float = 0.0
var hazards: Array = []    # {x, kind 0 cactus / 1 rock, hit, cleared, seed}
var cans: Array = []       # {x, taken, phase}
var gates: Array = []      # {x, passed} checkpoint arches

func game_config() -> Dictionary:
	return {
		"title": "Desert Buggy Racing", "subtitle": "Crest the dune. Fly the trough.",
		"howto": "Race your dune buggy across the desert to the oasis before fuel and time run out.\n\nHold the GAS pedal (or the right half of the screen) to accelerate and the BRAKE pedal (or the left half) to slow down.\n\nThe dunes are the ramps: crest one at speed and the buggy launches into the air, sailing over the cacti and rocks waiting in the trough beyond. In the air the pedals pitch the buggy — GAS lifts the nose, BRAKE drops it — and your landing angle against the slope matters: touch down level for an airtime bonus, land nose-first and you take a strike. Grab fuel cans, pass checkpoint arches for more time and fuel, and mind your speed on the climbs: too slow and you roll back into the hazard you meant to fly over.",
		"hint": "Hold GAS — crest dunes to fly!", "motif": "desertbuggy", "has_levels": true,
		"bg_top": Color(0.98, 0.72, 0.42), "bg_bot": Color(0.99, 0.86, 0.58),
		"accent": Color(0.92, 0.36, 0.20), "accent2": Color(0.14, 0.62, 0.52),
		"ink": Color(0.30, 0.16, 0.08),
		"panel": Color(0.36, 0.20, 0.12, 0.94), }

func hash01(n: float) -> float:
	var v: float = sin(n * 12.9898) * 43758.5453
	return v - floor(v)

func brake_rect() -> Rect2:
	return Rect2(22.0, H() - 138.0, 196.0, 116.0)

func gas_rect() -> Rect2:
	return Rect2(W() - 218.0, H() - 138.0, 196.0, 116.0)

func cam_x() -> float:
	return bx - W() * 0.36

func sx(world_x: float) -> float:
	return world_x - cam_x()

# ---------------------------------------------------------------- terrain
func dune_amp(x: float) -> float:
	# gentle start, full dunes after the first stretch, taller later
	var ramp: float = clampf((x - 500.0) / 1400.0, 0.25, 1.0)
	return (134.0 + float(mini(level, 8)) * 5.0) * ramp

func ground_y(x: float) -> float:
	var wave: float = 0.5 + 0.5 * sin(x * TAU / 780.0 - PI * 0.5)
	var y: float = 548.0 - dune_amp(x) * pow(wave, 1.35)
	y += 11.0 * sin(x * 0.0105 + 1.7) * clampf(x / 1200.0, 0.0, 1.0)
	return y

func ground_slope(x: float) -> float:
	return (ground_y(x + 14.0) - ground_y(x - 14.0)) / 28.0

func slope_angle(x: float) -> float:
	return atan(ground_slope(x))

# ---------------------------------------------------------------- setup
func reset_game() -> void:
	hazards.clear()
	cans.clear()
	gates.clear()
	hearts = 3
	fuel = 100.0
	goal_x = 10800.0 + float(mini(level, 10) - 1) * 1400.0
	time_left = 25.0 + float(mini(level, 10)) * 2.0
	bx = 0.0
	by = ground_y(0.0)
	vx = 0.0
	vy = 0.0
	speed = 120.0
	angle = slope_angle(0.0)
	ang_vel = 0.0
	grounded = true
	gas = false
	brake = false
	game_t = 0.0
	air_t = 0.0
	best_air = 0.0
	clears = 0
	cans_got = 0
	finished = false
	invuln_t = 0.0
	popup_side = 1
	score_mark = 0.0
	wheel_spin = 0.0
	dust_t = 0.0
	var lr := RandomNumberGenerator.new()
	lr.seed = 138000 + level * 104729
	# hazards sit on the downslope just past a crest, right under
	# the flight path of a fast launch: fly them or thread them.
	# Crests are at x = 195 + 780k in the dune wave.
	var hx: float = 2180.0
	var prev_hx: float = 0.0
	while hx < goal_x - 700.0:
		var crest_k: float = roundf((hx - 625.0) / 780.0)
		var snapped: float = 625.0 + crest_k * 780.0 + lr.randf_range(-35.0, 65.0)
		if snapped > prev_hx + 900.0 and snapped < goal_x - 600.0:
			hazards.append({"x": snapped,
				"kind": lr.randi() % 2, "hit": false, "cleared": false,
				"seed": lr.randf() * 100.0})
			prev_hx = snapped
			if level >= 3 and lr.randf() < 0.35:
				var extra: float = snapped + 780.0
				if extra < goal_x - 600.0:
					hazards.append({"x": extra,
						"kind": lr.randi() % 2, "hit": false, "cleared": false,
						"seed": lr.randf() * 100.0})
					prev_hx = extra
		hx += lr.randf_range(1400.0, 1750.0) - float(mini(level, 8)) * 45.0
	var cx2: float = 2350.0
	while cx2 < goal_x - 400.0:
		cans.append({"x": cx2 + lr.randf_range(-120.0, 120.0),
			"taken": false, "phase": lr.randf() * TAU})
		cx2 += lr.randf_range(2050.0, 2450.0)
	var gx: float = 3600.0
	while gx < goal_x - 1200.0:
		gates.append({"x": gx, "passed": false})
		gx += 3600.0

# ---------------------------------------------------------------- input
func press(pos: Vector2) -> void:
	if finished:
		return
	if gas_rect().has_point(pos) or pos.x >= W() * 0.5:
		gas = true
		brake = false
	else:
		brake = true
		gas = false

func release(pos: Vector2) -> void:
	if gas_rect().has_point(pos) or pos.x >= W() * 0.5:
		gas = false
	if brake_rect().has_point(pos) or pos.x < W() * 0.5:
		brake = false

func drag(pos: Vector2, _rel: Vector2) -> void:
	if finished:
		return
	gas = pos.x >= W() * 0.5
	brake = not gas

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
		game_over(false, "Out of time in the dunes. Distance %dm of %dm, best air %.1fs." \
			% [int(bx / 10.0), int(goal_x / 10.0), best_air])
		return
	# fuel burns faster under power
	fuel -= delta * (2.3 + (1.9 if gas else 0.0))
	if fuel <= 0.0:
		fuel = 0.0
		gas = false
	var steps: int = maxi(1, int(ceil(delta / (1.0 / 60.0))))
	var dt: float = delta / float(steps)
	for s in steps:
		step_buggy(dt)
		if finished:
			return
	# distance trickle
	if bx - score_mark >= 500.0:
		score_mark = bx
		add_score(5)
	wheel_spin += (speed if grounded else vx) * delta * 0.055
	# dust plume while driving hard on sand
	dust_t -= delta
	if grounded and speed > 260.0 and dust_t <= 0.0:
		dust_t = 0.07
		burst(Vector2(sx(bx) - 52.0, by - 8.0),
			Color(0.96, 0.80, 0.55, 0.55), 3, 110.0)
	check_pickups()
	if fuel <= 0.0 and grounded and absf(speed) < 26.0 and not finished:
		finished = true
		game_over(false, "Out of fuel in the sand. Distance %dm of %dm, hazards flown %d." \
			% [int(bx / 10.0), int(goal_x / 10.0), clears])

func step_buggy(dt: float) -> void:
	if grounded:
		var slope: float = ground_slope(bx)
		var accel: float = 0.0
		if gas and fuel > 0.0:
			accel += 630.0
		if brake:
			accel -= 620.0 if speed > 10.0 else 190.0
		# gravity along the slope: climbs bleed speed, drops gain it
		accel -= 860.0 * slope / sqrt(1.0 + slope * slope)
		accel -= speed * 0.10
		speed = clampf(speed + accel * dt, -150.0, MAX_SPEED)
		vx = speed / sqrt(1.0 + slope * slope)
		vy = vx * slope
		bx += vx * dt
		by += vy * dt
		if bx < 0.0:
			bx = 0.0
			speed = maxf(speed, 0.0)
		var gy: float = ground_y(bx)
		# crest launch: when the dune curves away downward faster
		# than gravity can pull the buggy down onto it, it flies
		var curve: float = (slope_angle(bx + 36.0) - slope_angle(bx - 36.0)) / 72.0
		if vy < -50.0 and vx * vx * curve > GRAV * 0.92:
			# the dune fell away under a fast crest: airborne!
			grounded = false
			air_t = 0.0
			air_start_x = bx
			ang_vel = clampf(-vy * 0.0016, 0.0, 0.55)
			if speed > 430.0:
				popup_side = -popup_side
				popup(Vector2(sx(bx) + float(popup_side) * 92.0, by - 150.0),
					"LAUNCHED!", accent())
				sfx("bounce", 1.25)
		else:
			by = gy
			angle = lerpf(angle, slope_angle(bx), minf(1.0, dt * 14.0))
			ang_vel = 0.0
	else:
		air_t += dt
		# pedals pitch the buggy in the air
		if gas:
			ang_vel -= 2.5 * dt
		if brake:
			ang_vel += 2.5 * dt
		ang_vel = clampf(ang_vel, -1.9, 1.9)
		angle += ang_vel * dt
		vy += GRAV * dt
		vx = move_toward(vx, vx * 0.995, 12.0 * dt)
		bx += vx * dt
		by += vy * dt
		var gy2: float = ground_y(bx)
		if by >= gy2 and vy > 0.0:
			land(gy2)
	if bx >= goal_x and not finished:
		finish_run()

func land(gy: float) -> void:
	by = gy
	grounded = true
	var slope_a: float = slope_angle(bx)
	var diff: float = wrapf(angle - slope_a, -PI, PI)
	var flight: float = bx - air_start_x
	best_air = maxf(best_air, air_t)
	speed = clampf(vx / maxf(0.55, cos(slope_a)), -150.0, MAX_SPEED)
	burst(Vector2(sx(bx), by - 6.0), Color(0.96, 0.80, 0.55), 18, 240.0)
	if absf(diff) > 0.68:
		# nose-dive (or tail-slam) landing: strike and a big slow-down
		angle = slope_a
		ang_vel = 0.0
		speed *= 0.32
		strike("NOSE-DIVE!" if diff > 0.0 else "TAIL-SLAM!")
		return
	angle = slope_a
	ang_vel = 0.0
	if air_t > 0.55:
		var bonus: int = int(air_t * 90.0) + int(flight / 14.0)
		popup_side = -popup_side
		add_score(bonus, Vector2(sx(bx) + float(popup_side) * 84.0, by - 132.0),
			accent2())
		popup(Vector2(sx(bx) - float(popup_side) * 84.0, by - 196.0),
			"CLEAN LANDING!", accent2())
		sfx("success", 1.05 + minf(air_t, 1.4) * 0.18)
		buzz(20)
	else:
		sfx("pop", 0.8)
	air_t = 0.0

func strike(msg: String) -> void:
	if finished or invuln_t > 0.0:
		return
	hearts -= 1
	invuln_t = 1.5
	do_shake(12.0)
	buzz(80)
	sfx("hit", 0.85)
	burst(Vector2(sx(bx), by - 40.0), Color(0.95, 0.55, 0.35), 26, 300.0)
	if hearts <= 0:
		finished = true
		game_over(false, "The buggy is wrecked. Distance %dm of %dm, hazards flown %d." \
			% [int(bx / 10.0), int(goal_x / 10.0), clears])
	else:
		popup(Vector2(W() * 0.5, 196.0), "%s Hull %d/3" % [msg, hearts],
			Color(0.92, 0.36, 0.22))

func finish_run() -> void:
	finished = true
	var bonus: int = 300 + hearts * 100 + int(time_left) * 12 \
		+ int(fuel) * 2 + clears * 25
	add_score(bonus, Vector2(sx(bx), by - 210.0), accent())
	burst(Vector2(sx(bx), by - 130.0), accent(), 38, 360.0)
	burst(Vector2(sx(bx) - 90.0, by - 90.0), accent2(), 24, 300.0)
	burst(Vector2(sx(bx) + 90.0, by - 90.0), accent2(), 24, 300.0)
	sfx("levelup", 1.0)
	buzz(70)
	game_over(true, "Oasis reached! Time spare %ds, fuel %d%%, hazards flown %d, best air %.1fs." \
		% [int(time_left), int(fuel), clears, best_air])

func check_pickups() -> void:
	for hz in hazards:
		var h: Dictionary = hz
		if bool(h["hit"]) or bool(h["cleared"]):
			continue
		var hx: float = float(h["x"])
		var top_y: float = ground_y(hx) - (78.0 if int(h["kind"]) == 0 else 54.0)
		if absf(bx - hx) < 52.0:
			if by < top_y + 4.0:
				# sailed clean over it
				h["cleared"] = true
				clears += 1
				popup_side = -popup_side
				add_score(60, Vector2(sx(hx) + float(popup_side) * 78.0,
					top_y - 84.0), accent2())
				popup(Vector2(sx(hx) - float(popup_side) * 78.0, top_y - 148.0),
					"FLEW IT!", accent2())
				sfx("collect", 1.2)
			elif invuln_t <= 0.0:
				h["hit"] = true
				speed *= 0.30
				vx *= 0.30
				strike("CACTUS!" if int(h["kind"]) == 0 else "ROCK!")
				if finished:
					return
	for cn in cans:
		var can: Dictionary = cn
		if bool(can["taken"]):
			continue
		var cx2: float = float(can["x"])
		var cy2: float = ground_y(cx2) - 46.0
		if absf(bx - cx2) < 64.0 and absf(by - 40.0 - cy2) < 96.0:
			can["taken"] = true
			cans_got += 1
			fuel = minf(100.0, fuel + 16.0)
			popup_side = -popup_side
			add_score(40, Vector2(sx(cx2) + float(popup_side) * 74.0, cy2 - 92.0),
				accent2())
			popup(Vector2(sx(cx2) - float(popup_side) * 74.0, cy2 - 156.0),
				"+FUEL", accent2())
			burst(Vector2(sx(cx2), cy2), accent2(), 16, 240.0)
			sfx("collect", 0.95)
	for gt in gates:
		var gate: Dictionary = gt
		if not bool(gate["passed"]) and bx >= float(gate["x"]):
			gate["passed"] = true
			time_left += 6.0
			fuel = minf(100.0, fuel + 12.0)
			popup(Vector2(W() * 0.5, 196.0), "CHECKPOINT +6s", accent2())
			add_score(100, Vector2(sx(bx), by - 196.0), accent2())
			burst(Vector2(sx(bx), by - 120.0), accent2(), 26, 320.0)
			sfx("success", 1.15)
			buzz(30)

func hud_text() -> String:
	var hearts_s: String = ""
	for i in 3:
		hearts_s += ("♥" if i < hearts else "♡")
	return "%s %ds Fuel %d" % [hearts_s, int(ceil(time_left)), int(fuel)]

# ---------------------------------------------------------------- drawing
func ellipse_pts(centre: Vector2, rx: float, ry: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in 26:
		var a: float = float(i) / 26.0 * TAU
		pts.append(centre + Vector2(cos(a) * rx, sin(a) * ry))
	return pts

func draw_game(c: Control) -> void:
	draw_desert_back(c)
	draw_terrain(c)
	for gt in gates:
		var gate: Dictionary = gt
		if sx(float(gate["x"])) > -160.0 and sx(float(gate["x"])) < W() + 160.0:
			draw_gate(c, float(gate["x"]), bool(gate["passed"]))
	if sx(goal_x) > -420.0 and sx(goal_x) < W() + 420.0:
		draw_oasis(c, goal_x)
	for hz in hazards:
		var h: Dictionary = hz
		var hx: float = float(h["x"])
		if sx(hx) < -120.0 or sx(hx) > W() + 120.0:
			continue
		if int(h["kind"]) == 0:
			draw_cactus(c, Vector2(sx(hx), ground_y(hx)), 1.0,
				float(h["seed"]), bool(h["hit"]))
		else:
			draw_rock(c, Vector2(sx(hx), ground_y(hx)), float(h["seed"]),
				bool(h["hit"]))
	for cn in cans:
		var can: Dictionary = cn
		if bool(can["taken"]):
			continue
		var cx2: float = float(can["x"])
		if sx(cx2) < -90.0 or sx(cx2) > W() + 90.0:
			continue
		var bob: float = sin(game_t * 3.4 + float(can["phase"])) * 5.0
		draw_fuel_can(c, Vector2(sx(cx2), ground_y(cx2) - 46.0 + bob), 1.0)
	draw_buggy(c)
	draw_controls(c)
	# progress + fuel ribbon under the HUD (top strip stays clear:
	# sun and mesas are drawn below y=120)
	var pill := Rect2(W() * 0.5 - 250.0, 100.0, 500.0, 54.0)
	rrect(c, pill, 27, Color(0.30, 0.17, 0.10, 0.82), Color(1, 1, 1, 0.55), 2)
	var bar := Rect2(W() * 0.5 - 226.0, 132.0, 300.0, 14.0)
	rrect(c, bar, 7, Color(0, 0, 0, 0.5))
	var frac: float = clampf(bx / goal_x, 0.0, 1.0)
	if frac > 0.015:
		rrect(c, Rect2(bar.position + Vector2(2, 2),
			Vector2((bar.size.x - 4.0) * frac, 11.0)), 5, accent2())
	for gt2 in gates:
		var tick_x: float = bar.position.x + bar.size.x \
			* clampf(float(gt2["x"]) / goal_x, 0.0, 1.0)
		c.draw_line(Vector2(tick_x, bar.position.y - 5.0),
			Vector2(tick_x, bar.position.y + 20.0), Color.WHITE, 4.0, true)
	dtext(c, "OASIS %dm" % int(maxf(0.0, goal_x - bx) / 10.0),
		Vector2(W() * 0.5 - 76.0, 115.0), 25, Color.WHITE)
	# fuel gauge on the right of the pill
	var fbar := Rect2(W() * 0.5 + 104.0, 132.0, 118.0, 14.0)
	rrect(c, fbar, 7, Color(0, 0, 0, 0.5))
	var ffrac: float = clampf(fuel / 100.0, 0.0, 1.0)
	if ffrac > 0.015:
		rrect(c, Rect2(fbar.position + Vector2(2, 2),
			Vector2((fbar.size.x - 4.0) * ffrac, 11.0)), 5,
			Color(0.92, 0.36, 0.22) if fuel < 26.0 else Color(0.98, 0.74, 0.28))
	dtext(c, "FUEL", Vector2(W() * 0.5 + 163.0, 115.0), 25, Color.WHITE)
	if not grounded and air_t > 0.35:
		dtext(c, "AIR %.1fs" % air_t, Vector2(sx(bx), by - 128.0), 32, Color(0.62, 0.18, 0.08))

func draw_desert_back(c: Control) -> void:
	var w: float = W()
	# sun low over the dunes, clear of the HUD strip
	var sun := Vector2(w - 210.0, 196.0)
	c.draw_circle(sun, 74.0, Color(1.0, 0.82, 0.42, 0.40))
	c.draw_circle(sun, 52.0, Color(1.0, 0.88, 0.52))
	# heat clouds
	for i in 5:
		var cx2: float = fmod(float(i) * 380.0 - cam_x() * 0.10 + game_t * 7.0,
			w + 420.0) - 210.0
		var cy2: float = 150.0 + hash01(float(i) * 13.0) * 74.0
		for k in 4:
			c.draw_circle(Vector2(cx2 + (float(k) - 1.5) * 44.0,
				cy2 + sin(float(k) * 1.7) * 8.0),
				30.0 - absf(float(k) - 1.5) * 5.0, Color(1, 1, 1, 0.55))
	# distant mesas (slow parallax)
	var spacing: float = 560.0
	var first: int = int(floor(cam_x() * 0.22 / spacing))
	for i in range(-1, 5):
		var idx: int = first + i
		var mx: float = float(i) * spacing - fmod(cam_x() * 0.22, spacing) \
			+ hash01(float(idx) * 3.0) * 120.0
		var mh: float = 120.0 + hash01(float(idx) * 7.0) * 90.0
		var mw: float = 300.0 + hash01(float(idx) * 11.0) * 160.0
		var base_y: float = 512.0
		c.draw_polygon(PackedVector2Array([
			Vector2(mx - mw * 0.5, base_y), Vector2(mx - mw * 0.34, base_y - mh),
			Vector2(mx + mw * 0.34, base_y - mh), Vector2(mx + mw * 0.5, base_y)]),
			PackedColorArray([Color(0.82, 0.52, 0.36, 0.75)]))
		c.draw_polygon(PackedVector2Array([
			Vector2(mx - mw * 0.34, base_y - mh), Vector2(mx + mw * 0.34, base_y - mh),
			Vector2(mx + mw * 0.30, base_y - mh + 22.0),
			Vector2(mx - mw * 0.30, base_y - mh + 22.0)]),
			PackedColorArray([Color(0.90, 0.62, 0.42, 0.75)]))
	# far dune ridge
	var ridge := PackedVector2Array()
	for i in 41:
		var rx: float = float(i) / 40.0 * w
		var wx: float = cam_x() * 0.45 + rx
		ridge.append(Vector2(rx, 500.0 - 62.0 * pow(
			0.5 + 0.5 * sin(wx * TAU / 1150.0 + 2.1), 1.3)))
	ridge.append(Vector2(w, H()))
	ridge.append(Vector2(0, H()))
	c.draw_polygon(ridge, PackedColorArray([Color(0.94, 0.70, 0.42)]))
	# background cacti silhouettes on the ridge
	for i in 7:
		var cx3: float = fmod(float(i) * 293.0 - cam_x() * 0.45, w + 160.0) - 80.0
		var wx2: float = cam_x() * 0.45 + cx3
		var ry: float = 500.0 - 62.0 * pow(
			0.5 + 0.5 * sin(wx2 * TAU / 1150.0 + 2.1), 1.3)
		draw_cactus(c, Vector2(cx3, ry + 4.0), 0.55, float(i) * 17.0, false)

func draw_terrain(c: Control) -> void:
	var w: float = W()
	var h: float = H()
	var pts := PackedVector2Array()
	var step: float = 16.0
	var n: int = int(w / step) + 2
	for i in n:
		var lx: float = float(i) * step
		pts.append(Vector2(lx, ground_y(cam_x() + lx)))
	var sand := PackedVector2Array(pts)
	sand.append(Vector2(w + step, h))
	sand.append(Vector2(-step, h))
	c.draw_polygon(sand, PackedColorArray([Color(0.96, 0.76, 0.47)]))
	# shaded lee faces + crest highlight line
	for i in range(n - 1):
		var p0: Vector2 = pts[i]
		var p1: Vector2 = pts[i + 1]
		if p1.y > p0.y + 1.5:
			c.draw_polygon(PackedVector2Array([p0, p1,
				Vector2(p1.x, h), Vector2(p0.x, h)]),
				PackedColorArray([Color(0.90, 0.66, 0.38, 0.55)]))
	c.draw_polyline(pts, Color(0.99, 0.86, 0.58), 7.0, true)
	# wind ripples + pebbles scrolling with the sand
	for i in 26:
		var rx: float = fmod(float(i) * 173.0 - cam_x(), w + 200.0) - 100.0
		var wx: float = cam_x() + rx
		var ry: float = ground_y(wx) + 26.0 + hash01(float(i) * 19.0) * 74.0
		if ry < h - 14.0:
			c.draw_arc(Vector2(rx, ry), 30.0 + hash01(float(i) * 23.0) * 26.0,
				PI * 1.08, PI * 1.92, 12, Color(0.88, 0.63, 0.36, 0.65), 4.0, true)
	for i in 18:
		var px2: float = fmod(float(i) * 241.0 - cam_x(), w + 160.0) - 80.0
		var wx2: float = cam_x() + px2
		var py2: float = ground_y(wx2) + 14.0 + hash01(float(i) * 29.0) * 52.0
		if py2 < h - 10.0:
			c.draw_circle(Vector2(px2, py2), 4.0 + hash01(float(i) * 31.0) * 4.0,
				Color(0.80, 0.58, 0.36))
	# start banner poles behind the buggy at the line
	if sx(0.0) > -200.0:
		for side in [-90.0, 150.0]:
			var pole_x: float = sx(side)
			var pole_y: float = ground_y(side)
			c.draw_line(Vector2(pole_x, pole_y), Vector2(pole_x, pole_y - 168.0),
				Color(0.42, 0.28, 0.16), 9.0, true)
			c.draw_circle(Vector2(pole_x, pole_y - 176.0), 10.0, accent())

func draw_gate(c: Control, gx: float, passed: bool) -> void:
	var gx_s: float = sx(gx)
	var gy: float = ground_y(gx)
	var col: Color = accent2() if passed else Color(0.55, 0.58, 0.60)
	for side in [-1.0, 1.0]:
		var post_x: float = gx_s + side * 86.0
		var post_y: float = ground_y(gx + side * 86.0)
		c.draw_line(Vector2(post_x, post_y), Vector2(post_x, gy - 196.0),
			Color(0.42, 0.28, 0.16), 11.0, true)
		c.draw_circle(Vector2(post_x, gy - 204.0), 11.0, col)
	var sag: float = 24.0
	for i in 8:
		var t0: float = float(i) / 8.0
		var t1: float = float(i + 1) / 8.0
		var p0 := Vector2(gx_s - 86.0 + t0 * 172.0, gy - 196.0 + sin(t0 * PI) * sag)
		var p1 := Vector2(gx_s - 86.0 + t1 * 172.0, gy - 196.0 + sin(t1 * PI) * sag)
		var bcol: Color = accent() if i % 2 == 0 else accent2()
		if not passed:
			bcol = bcol.darkened(0.18)
		c.draw_polygon(PackedVector2Array([p0, p1,
			(p0 + p1) * 0.5 + Vector2(0, 28)]), PackedColorArray([bcol]))
	rrect(c, Rect2(gx_s - 106.0, gy - 262.0, 212.0, 46.0), 23,
		Color(0.30, 0.17, 0.10, 0.92), Color(col, 0.9), 3)
	dtext(c, "CHECKPOINT", Vector2(gx_s, gy - 239.0), 27, Color.WHITE)

func draw_oasis(c: Control, gx: float) -> void:
	var gx_s: float = sx(gx)
	var gy: float = ground_y(gx)
	# pool + palms + finish arch
	c.draw_polygon(ellipse_pts(Vector2(gx_s + 210.0, gy + 26.0), 190.0, 30.0),
		PackedColorArray([Color(0.24, 0.72, 0.82)]))
	c.draw_polygon(ellipse_pts(Vector2(gx_s + 210.0, gy + 20.0), 150.0, 20.0),
		PackedColorArray([Color(0.45, 0.85, 0.92)]))
	for k in 3:
		var palm_x: float = gx + 90.0 + float(k) * 150.0
		draw_palm(c, Vector2(sx(palm_x), ground_y(palm_x) + 8.0),
			1.0 - float(k) * 0.14, float(k) * 2.3)
	for side in [-1.0, 1.0]:
		var post_x: float = gx_s + side * 96.0
		var post_y: float = ground_y(gx + side * 96.0)
		c.draw_line(Vector2(post_x, post_y), Vector2(post_x, gy - 216.0),
			Color(0.42, 0.28, 0.16), 12.0, true)
		c.draw_circle(Vector2(post_x, gy - 224.0), 12.0, accent())
	# chequered banner
	for i in 8:
		for j in 2:
			var bx2: float = gx_s - 96.0 + float(i) * 24.0
			var by2: float = gy - 216.0 + float(j) * 22.0 \
				+ sin(game_t * 5.0 + float(i) * 0.7) * 3.0
			c.draw_rect(Rect2(bx2, by2, 24.0, 22.0),
				Color(0.14, 0.12, 0.14) if (i + j) % 2 == 0 else Color.WHITE)
	rrect(c, Rect2(gx_s - 84.0, gy - 292.0, 168.0, 50.0), 25,
		Color(0.30, 0.17, 0.10, 0.92), Color(accent(), 0.9), 3)
	dtext(c, "OASIS", Vector2(gx_s, gy - 267.0), 34, accent())

func draw_palm(c: Control, base: Vector2, sc: float, phase: float) -> void:
	var lean: float = sin(game_t * 1.3 + phase) * 5.0
	var top: Vector2 = base + Vector2(26.0 * sc + lean, -168.0 * sc)
	var mid: Vector2 = base + Vector2(8.0 * sc, -88.0 * sc)
	c.draw_polyline(PackedVector2Array([base, mid, top]),
		Color(0.55, 0.38, 0.22), 15.0 * sc, true)
	for k in 6:
		var a: float = -PI * 0.92 + float(k) / 5.0 * PI * 0.95
		var tip: Vector2 = top + Vector2(cos(a) * 88.0, sin(a) * 52.0 + 34.0) * sc
		var ctrl: Vector2 = top + Vector2(cos(a) * 52.0, sin(a) * 44.0 - 12.0) * sc
		c.draw_polyline(PackedVector2Array([top, ctrl, tip]),
			Color(0.20, 0.62, 0.34), 9.0 * sc, true)
	c.draw_circle(top + Vector2(-9, 10) * sc, 10.0 * sc, Color(0.45, 0.30, 0.16))
	c.draw_circle(top + Vector2(11, 12) * sc, 10.0 * sc, Color(0.45, 0.30, 0.16))

func draw_cactus(c: Control, base: Vector2, sc: float, seed_v: float,
		hit: bool) -> void:
	var green := Color(0.22, 0.58, 0.34) if not hit else Color(0.45, 0.52, 0.30)
	var green_dark := green.darkened(0.25)
	var hgt: float = (78.0 + hash01(seed_v) * 18.0) * sc
	var lean: float = (hash01(seed_v + 3.0) - 0.5) * 0.14 + (0.35 if hit else 0.0)
	var top: Vector2 = base + Vector2(sin(lean) * hgt, -cos(lean) * hgt)
	c.draw_polygon(ellipse_pts(base + Vector2(4, 4) * sc, 34.0 * sc, 8.0 * sc),
		PackedColorArray([Color(0, 0, 0, 0.22)]))
	# arms
	for side in [-1.0, 1.0]:
		var shoulder: Vector2 = base.lerp(top, 0.52 if side < 0.0 else 0.66)
		var elbow: Vector2 = shoulder + Vector2(side * 30.0 * sc, 4.0 * sc)
		var hand: Vector2 = elbow + Vector2(0, -38.0 * sc)
		c.draw_line(shoulder, elbow, green, 19.0 * sc, true)
		c.draw_line(elbow, hand, green, 19.0 * sc, true)
		c.draw_circle(hand, 10.0 * sc, green)
		c.draw_circle(elbow, 10.0 * sc, green)
	# trunk with ribs
	c.draw_line(base, top, green, 30.0 * sc, true)
	c.draw_circle(top, 15.0 * sc, green)
	for k in 3:
		var off: float = (float(k) - 1.0) * 8.0 * sc
		c.draw_line(base + Vector2(off, -6.0 * sc), top + Vector2(off, 4.0 * sc),
			green_dark, 3.5 * sc, true)
	# flower + spines
	c.draw_circle(top + Vector2(0, -13.0 * sc), 8.0 * sc, Color(0.96, 0.52, 0.62))
	c.draw_circle(top + Vector2(0, -13.0 * sc), 3.5 * sc, Color(1.0, 0.88, 0.45))
	for k in 6:
		var sp: Vector2 = base.lerp(top, 0.16 + float(k) * 0.14)
		c.draw_line(sp + Vector2(-14.0 * sc, 0), sp + Vector2(-21.0 * sc, -4.0 * sc),
			Color(0.92, 0.94, 0.80), 2.5 * sc, true)
		c.draw_line(sp + Vector2(14.0 * sc, 0), sp + Vector2(21.0 * sc, -4.0 * sc),
			Color(0.92, 0.94, 0.80), 2.5 * sc, true)

func draw_rock(c: Control, base: Vector2, seed_v: float, hit: bool) -> void:
	var rock := Color(0.58, 0.50, 0.46) if not hit else Color(0.50, 0.44, 0.42)
	c.draw_polygon(ellipse_pts(base + Vector2(5, 5), 52.0, 10.0),
		PackedColorArray([Color(0, 0, 0, 0.24)]))
	var pts := PackedVector2Array()
	var radii: Array = [52.0, 46.0, 54.0, 40.0, 48.0, 44.0]
	for k in 6:
		var a: float = PI + float(k) / 5.0 * PI
		var r: float = float(radii[k]) * (0.9 + hash01(seed_v + float(k)) * 0.25)
		pts.append(base + Vector2(cos(a) * r, sin(a) * r * 1.18))
	pts.append(base + Vector2(52, 4))
	pts.append(base + Vector2(-52, 4))
	c.draw_polygon(pts, PackedColorArray([rock]))
	c.draw_polyline(pts, rock.darkened(0.32), 5.0, true)
	var facet := PackedVector2Array([base + Vector2(-30, -18),
		base + Vector2(-6, -56), base + Vector2(20, -30),
		base + Vector2(6, -8), base + Vector2(-18, -4)])
	c.draw_polygon(facet, PackedColorArray([rock.lightened(0.20)]))
	c.draw_polyline(PackedVector2Array([base + Vector2(-34, -30),
		base + Vector2(-12, -16), base + Vector2(-20, 0)]),
		rock.darkened(0.38), 4.0, true)
	c.draw_circle(base + Vector2(30, -12), 5.0, rock.darkened(0.25))
	# warning stripes painted by earlier racers
	c.draw_line(base + Vector2(-38, -8), base + Vector2(-16, -26),
		Color(0.95, 0.78, 0.28), 7.0, true)
	c.draw_line(base + Vector2(16, -26), base + Vector2(38, -8),
		Color(0.95, 0.78, 0.28), 7.0, true)

func draw_fuel_can(c: Control, centre: Vector2, sc: float) -> void:
	c.draw_circle(centre, 42.0 * sc, Color(accent2(), 0.22))
	rrect(c, Rect2(centre - Vector2(21, 27) * sc, Vector2(42, 54) * sc),
		int(8.0 * sc), Color(0.88, 0.30, 0.22), Color(0.58, 0.17, 0.13), 3)
	rrect(c, Rect2(centre + Vector2(8, -40) * sc, Vector2(15, 15) * sc),
		int(4.0 * sc), Color(0.70, 0.22, 0.17), Color(0.58, 0.17, 0.13), 2)
	c.draw_line(centre + Vector2(-14, -16) * sc, centre + Vector2(14, 16) * sc,
		Color(1.0, 0.88, 0.60), 6.0 * sc, true)
	c.draw_line(centre + Vector2(14, -16) * sc, centre + Vector2(-14, 16) * sc,
		Color(1.0, 0.88, 0.60), 6.0 * sc, true)
	if sc > 0.8:
		rrect(c, Rect2(centre + Vector2(-42, 29), Vector2(84, 30)), 15,
			Color(0, 0, 0, 0.55))
		dtext(c, "FUEL", centre + Vector2(0, 44.0), 23, Color.WHITE)
	else:
		dtext(c, "FUEL", centre + Vector2(0, 44.0 * sc),
			int(21.0 * sc), Color(0.05, 0.38, 0.32))

func rot_pt(centre: Vector2, off: Vector2) -> Vector2:
	return centre + off.rotated(angle)

func draw_buggy(c: Control) -> void:
	if invuln_t > 0.0 and int(game_t * 12.0) % 2 == 0:
		return
	var centre := Vector2(sx(bx), by - 34.0)
	# soft shadow on the sand below, shrinking with height
	var gy: float = ground_y(bx)
	var height_above: float = clampf(gy - by, 0.0, 320.0)
	var sh_scale: float = 1.0 - height_above / 520.0
	c.draw_polygon(ellipse_pts(Vector2(sx(bx), gy + 8.0),
		86.0 * sh_scale, 13.0 * sh_scale),
		PackedColorArray([Color(0, 0, 0, 0.26 * sh_scale)]))
	# exhaust puffs under power
	if gas and fuel > 0.0 and int(game_t * 16.0) % 3 == 0:
		c.draw_circle(rot_pt(centre, Vector2(-84, 16)), 9.0,
			Color(0.95, 0.93, 0.90, 0.5))
	# wheels: big rear paddle tyre, smaller front
	draw_wheel(c, rot_pt(centre, Vector2(-52, 30)), 31.0)
	draw_wheel(c, rot_pt(centre, Vector2(56, 34)), 25.0)
	# chassis + roll cage
	var body := PackedVector2Array()
	for off in [Vector2(-78, 18), Vector2(-62, -8), Vector2(-18, -16),
			Vector2(34, -14), Vector2(74, 2), Vector2(84, 20),
			Vector2(58, 30), Vector2(-48, 30)]:
		body.append(rot_pt(centre, off))
	c.draw_polygon(body, PackedColorArray([accent()]))
	c.draw_polyline(body, accent().darkened(0.32), 4.0, true)
	var stripe := PackedVector2Array()
	for off2 in [Vector2(-70, 10), Vector2(76, 12), Vector2(82, 20),
			Vector2(-76, 18)]:
		stripe.append(rot_pt(centre, off2))
	c.draw_polygon(stripe, PackedColorArray([Color(0.99, 0.86, 0.50)]))
	# nose + headlamp
	c.draw_circle(rot_pt(centre, Vector2(80, 4)), 10.0, Color(1.0, 0.94, 0.70))
	c.draw_arc(rot_pt(centre, Vector2(80, 4)), 10.0, 0, TAU, 16,
		Color(0.45, 0.30, 0.16), 3.5, true)
	# driver: helmet, goggles, arms to the wheel
	var seat: Vector2 = rot_pt(centre, Vector2(-8, -14))
	var helmet: Vector2 = rot_pt(centre, Vector2(-4, -52))
	c.draw_line(seat, rot_pt(centre, Vector2(26, -28)),
		Color(0.16, 0.42, 0.72), 14.0, true)
	c.draw_circle(rot_pt(centre, Vector2(28, -27)), 8.0, Color(0.96, 0.76, 0.58))
	c.draw_arc(rot_pt(centre, Vector2(32, -30)), 15.0, 0, TAU, 20,
		Color(0.22, 0.20, 0.24), 6.0, true)
	var torso := PackedVector2Array()
	for i in 18:
		var a: float = float(i) / 18.0 * TAU
		torso.append(rot_pt(centre,
			Vector2(-10.0 + cos(a) * 19.0, -26.0 + sin(a) * 22.0)))
	c.draw_polygon(torso, PackedColorArray([Color(0.16, 0.42, 0.72)]))
	c.draw_circle(helmet, 21.0, Color(0.97, 0.80, 0.28))
	c.draw_arc(helmet, 21.0, angle + PI * 0.95, angle + PI * 2.05, 20,
		accent(), 13.0, true)
	var goggle_c: Vector2 = rot_pt(centre, Vector2(8, -54))
	rrect(c, Rect2(goggle_c - Vector2(13, 8), Vector2(26, 16)), 7,
		Color(0.20, 0.34, 0.48), Color(0.12, 0.14, 0.18), 3)
	c.draw_line(goggle_c + Vector2(-8, 4), goggle_c + Vector2(2, -5),
		Color(1, 1, 1, 0.75), 4.0, true)
	# scarf streaming in the slipstream
	var scarf_base: Vector2 = rot_pt(centre, Vector2(-20, -44))
	var stream: float = clampf(absf(vx) * 0.09, 14.0, 58.0)
	var wave: float = sin(game_t * 11.0) * 7.0
	c.draw_polygon(PackedVector2Array([scarf_base,
		scarf_base + Vector2(-stream, -8.0 + wave),
		scarf_base + Vector2(-stream - 8.0, 6.0 + wave),
		scarf_base + Vector2(-4, 12)]),
		PackedColorArray([accent2()]))
	# roll cage tubes over the driver
	c.draw_polyline(PackedVector2Array([
		rot_pt(centre, Vector2(-44, -10)), rot_pt(centre, Vector2(-34, -62)),
		rot_pt(centre, Vector2(14, -66)), rot_pt(centre, Vector2(38, -16))]),
		Color(0.24, 0.22, 0.26), 9.0, true)
	c.draw_line(rot_pt(centre, Vector2(-34, -62)),
		rot_pt(centre, Vector2(38, -16)), Color(0.24, 0.22, 0.26), 6.0, true)
	# rear flag + spare can
	var flag_base: Vector2 = rot_pt(centre, Vector2(-72, -6))
	c.draw_line(flag_base, flag_base + Vector2(-8, -64).rotated(angle),
		Color(0.30, 0.24, 0.20), 5.0, true)
	var flag_tip: Vector2 = flag_base + Vector2(-8, -64).rotated(angle)
	var flap: float = sin(game_t * 9.0) * 5.0
	c.draw_polygon(PackedVector2Array([flag_tip,
		flag_tip + Vector2(-42, 8 + flap), flag_tip + Vector2(-4, 22)]),
		PackedColorArray([accent2()]))
	draw_fuel_can(c, rot_pt(centre, Vector2(-62, -22)), 0.52)

func draw_wheel(c: Control, centre: Vector2, radius: float) -> void:
	c.draw_circle(centre, radius, Color(0.16, 0.15, 0.18))
	c.draw_arc(centre, radius, 0, TAU, 28, Color(0.08, 0.08, 0.10), 5.0, true)
	# paddle treads for sand
	for k in 8:
		var a: float = wheel_spin + float(k) / 8.0 * TAU
		var p0: Vector2 = centre + Vector2(cos(a), sin(a)) * radius * 0.82
		var p1: Vector2 = centre + Vector2(cos(a), sin(a)) * radius * 1.06
		c.draw_line(p0, p1, Color(0.30, 0.28, 0.32), 8.0, true)
	c.draw_circle(centre, radius * 0.52, Color(0.85, 0.82, 0.78))
	for k in 5:
		var a2: float = wheel_spin + float(k) / 5.0 * TAU
		c.draw_line(centre, centre + Vector2(cos(a2), sin(a2)) * radius * 0.50,
			Color(0.45, 0.42, 0.40), 6.0, true)
	c.draw_circle(centre, radius * 0.18, accent())

func draw_controls(c: Control) -> void:
	var br: Rect2 = brake_rect()
	var gr: Rect2 = gas_rect()
	rrect(c, br, 26, Color(0.72, 0.22, 0.20) if brake else panel_col(),
		Color(1, 1, 1, 0.7), 3)
	rrect(c, gr, 26, accent2().darkened(0.25) if gas else panel_col(),
		Color(1, 1, 1, 0.7), 3)
	dtext(c, "◀ BRAKE", br.get_center() + Vector2(0, -16.0), 38, Color.WHITE)
	dtext(c, "nose down", br.get_center() + Vector2(0, 28.0), 27,
		Color.WHITE, false)
	dtext(c, "GAS ▶", gr.get_center() + Vector2(0, -16.0), 42, Color.WHITE)
	dtext(c, "nose up", gr.get_center() + Vector2(0, 28.0), 27,
		Color.WHITE, false)
	# speed readout between the pedals
	var gx: float = W() * 0.5
	rrect(c, Rect2(gx - 104.0, H() - 138.0, 208.0, 76.0), 22,
		panel_col(), Color(1, 1, 1, 0.5), 2)
	var kmh: int = int(absf(speed if grounded else vx) * 0.16)
	dtext(c, "%d km/h" % kmh, Vector2(gx, H() - 112.0), 36, Color.WHITE)
	dtext(c, "AIRBORNE!" if not grounded else "on the sand",
		Vector2(gx, H() - 80.0), 25,
		Color(1.0, 0.68, 0.48) if not grounded else Color(1, 1, 1, 0.95))

# ---------------------------------------------------------------- bot
# Holds the gas to build crest speed, then pitches with the pedals
# in the air to meet the landing slope. Eases off only when a
# hazard is close ahead on the ground and no launch is coming.
func selftest_step(_i: int) -> void:
	if finished:
		return
	if not grounded:
		# aim the nose at the slope we are about to meet
		var look_x: float = bx + vx * 0.45
		var want: float = slope_angle(look_x)
		var diff: float = wrapf(angle - want, -PI, PI)
		if diff > 0.10:
			gas = true
			brake = false
		elif diff < -0.22:
			gas = false
			brake = true
		else:
			gas = true
			brake = false
		return
	# on the ground: full gas unless a hazard is right ahead and we
	# are too slow to launch over it — then brake and thread past
	var hazard_ahead: float = 1e9
	for hz in hazards:
		var h: Dictionary = hz
		if bool(h["hit"]) or bool(h["cleared"]):
			continue
		var rel: float = float(h["x"]) - bx
		if rel > 0.0 and rel < hazard_ahead:
			hazard_ahead = rel
	# full gas on the ground: crest speed is what flies the hazard;
	# braking only ever strands you in the trough in front of it
	gas = true
	brake = false

# Menu motif (extracted verbatim from core draw_menu_art, "desertbuggy" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	# buggy airborne off a dune crest, cactus waiting below,
	# sun and mesas behind, fuel can on the next rise
	var dbr_panel := Rect2(center + Vector2(-202, -150), Vector2(404, 300))
	rrect(c, dbr_panel, 34, Color(0.99, 0.76, 0.50),
		Color(0.92, 0.36, 0.20, 0.55), 3)
	# sun
	c.draw_circle(center + Vector2(128, -96), 46.0, Color(1.0, 0.84, 0.44, 0.45))
	c.draw_circle(center + Vector2(128, -96), 33.0, Color(1.0, 0.90, 0.55))
	# mesas
	c.draw_polygon(PackedVector2Array([
		center + Vector2(-202, 38), center + Vector2(-168, -52),
		center + Vector2(-84, -52), center + Vector2(-52, 38)]),
		PackedColorArray([Color(0.84, 0.54, 0.38)]))
	c.draw_polygon(PackedVector2Array([
		center + Vector2(66, 44), center + Vector2(96, -34),
		center + Vector2(168, -34), center + Vector2(202, 44)]),
		PackedColorArray([Color(0.88, 0.59, 0.41)]))
	# far dune ridge
	var dbr_ridge := PackedVector2Array()
	for dbr_k in 25:
		var dbr_rx: float = -202.0 + float(dbr_k) / 24.0 * 404.0
		dbr_ridge.append(center + Vector2(dbr_rx,
			58.0 - 34.0 * pow(0.5 + 0.5 * sin(dbr_rx * 0.016 + 2.0), 1.3)))
	dbr_ridge.append(center + Vector2(202, 150))
	dbr_ridge.append(center + Vector2(-202, 150))
	c.draw_polygon(dbr_ridge, PackedColorArray([Color(0.95, 0.71, 0.43)]))
	# main dune the buggy launched from
	var dbr_dune := PackedVector2Array()
	for dbr_k2 in 33:
		var dbr_dx: float = -202.0 + float(dbr_k2) / 32.0 * 404.0
		var dbr_wave: float = 0.5 + 0.5 * sin(dbr_dx * TAU / 430.0 - PI * 0.5)
		dbr_dune.append(center + Vector2(dbr_dx,
			126.0 - 104.0 * pow(dbr_wave, 1.35)))
	var dbr_sand := PackedVector2Array(dbr_dune)
	dbr_sand.append(center + Vector2(202, 150))
	dbr_sand.append(center + Vector2(-202, 150))
	c.draw_polygon(dbr_sand, PackedColorArray([Color(0.97, 0.78, 0.48)]))
	c.draw_polyline(dbr_dune, Color(0.99, 0.87, 0.60), 6.0, true)
	# wind ripples
	for dbr_k3 in 6:
		var dbr_wx: float = -170.0 + float(dbr_k3) * 64.0
		var dbr_wy: float = 108.0 + fmod(float(dbr_k3) * 29.0, 34.0)
		c.draw_arc(center + Vector2(dbr_wx, dbr_wy), 24.0,
			PI * 1.08, PI * 1.92, 12, Color(0.88, 0.63, 0.36, 0.7), 4.0, true)
	# cactus in the trough under the flight path
	var dbr_cactus: Vector2 = center + Vector2(58, 118)
	c.draw_line(dbr_cactus, dbr_cactus + Vector2(0, -72),
		Color(0.22, 0.58, 0.34), 24.0, true)
	c.draw_circle(dbr_cactus + Vector2(0, -72), 12.0, Color(0.22, 0.58, 0.34))
	c.draw_line(dbr_cactus + Vector2(0, -40), dbr_cactus + Vector2(-26, -36),
		Color(0.22, 0.58, 0.34), 16.0, true)
	c.draw_line(dbr_cactus + Vector2(-26, -36), dbr_cactus + Vector2(-26, -64),
		Color(0.22, 0.58, 0.34), 16.0, true)
	c.draw_circle(dbr_cactus + Vector2(-26, -64), 8.0, Color(0.22, 0.58, 0.34))
	c.draw_line(dbr_cactus + Vector2(0, -52), dbr_cactus + Vector2(26, -48),
		Color(0.22, 0.58, 0.34), 16.0, true)
	c.draw_line(dbr_cactus + Vector2(26, -48), dbr_cactus + Vector2(26, -78),
		Color(0.22, 0.58, 0.34), 16.0, true)
	c.draw_circle(dbr_cactus + Vector2(26, -78), 8.0, Color(0.22, 0.58, 0.34))
	c.draw_circle(dbr_cactus + Vector2(0, -86), 7.0, Color(0.96, 0.52, 0.62))
	# fuel can on the next rise
	var dbr_can: Vector2 = center + Vector2(152, 62) \
		+ Vector2(0, sin(time_alive * 3.2) * 4.0)
	c.draw_circle(dbr_can, 34.0, Color(accent2(), 0.25))
	rrect(c, Rect2(dbr_can - Vector2(17, 22), Vector2(34, 44)), 7,
		Color(0.88, 0.30, 0.22), Color(0.58, 0.17, 0.13), 3)
	c.draw_line(dbr_can + Vector2(-11, -13), dbr_can + Vector2(11, 13),
		Color(1.0, 0.88, 0.60), 5.0, true)
	c.draw_line(dbr_can + Vector2(11, -13), dbr_can + Vector2(-11, 13),
		Color(1.0, 0.88, 0.60), 5.0, true)
	# the buggy, nose up off the crest
	var dbr_bug: Vector2 = center + Vector2(-18, -34) \
		+ Vector2(0, sin(time_alive * 2.6) * 5.0)
	var dbr_ang: float = -0.20 + sin(time_alive * 2.6) * 0.04
	# shadow on the sand
	c.draw_circle(center + Vector2(-6, 94), 34.0, Color(0, 0, 0, 0.14))
	# wheels
	for dbr_wheel in [[-44.0, 26.0, 27.0], [48.0, 29.0, 22.0]]:
		var dbr_wp: Vector2 = dbr_bug + Vector2(
			float(dbr_wheel[0]), float(dbr_wheel[1])).rotated(dbr_ang)
		var dbr_wr: float = float(dbr_wheel[2])
		c.draw_circle(dbr_wp, dbr_wr, Color(0.16, 0.15, 0.18))
		for dbr_tk in 8:
			var dbr_ta: float = time_alive * 7.0 + float(dbr_tk) / 8.0 * TAU
			c.draw_line(dbr_wp + Vector2(cos(dbr_ta), sin(dbr_ta)) * dbr_wr * 0.8,
				dbr_wp + Vector2(cos(dbr_ta), sin(dbr_ta)) * dbr_wr * 1.05,
				Color(0.32, 0.30, 0.34), 7.0, true)
		c.draw_circle(dbr_wp, dbr_wr * 0.5, Color(0.86, 0.83, 0.79))
		c.draw_circle(dbr_wp, dbr_wr * 0.18, accent())
	# body
	var dbr_body := PackedVector2Array()
	for dbr_off in [Vector2(-68, 14), Vector2(-54, -8), Vector2(-14, -14),
			Vector2(30, -12), Vector2(64, 0), Vector2(73, 16),
			Vector2(50, 25), Vector2(-42, 25)]:
		dbr_body.append(dbr_bug + dbr_off.rotated(dbr_ang))
	c.draw_polygon(dbr_body, PackedColorArray([accent()]))
	c.draw_polyline(dbr_body, accent().darkened(0.32), 4.0, true)
	var dbr_stripe := PackedVector2Array()
	for dbr_off2 in [Vector2(-60, 7), Vector2(66, 9), Vector2(71, 16),
			Vector2(-66, 14)]:
		dbr_stripe.append(dbr_bug + dbr_off2.rotated(dbr_ang))
	c.draw_polygon(dbr_stripe, PackedColorArray([Color(0.99, 0.86, 0.50)]))
	c.draw_circle(dbr_bug + Vector2(70, 2).rotated(dbr_ang), 9.0,
		Color(1.0, 0.94, 0.70))
	# driver + roll cage
	var dbr_helmet: Vector2 = dbr_bug + Vector2(-3, -45).rotated(dbr_ang)
	var dbr_torso := PackedVector2Array()
	for dbr_ti in 16:
		var dbr_ta2: float = float(dbr_ti) / 16.0 * TAU
		dbr_torso.append(dbr_bug + Vector2(-8.0 + cos(dbr_ta2) * 17.0,
			-22.0 + sin(dbr_ta2) * 19.0).rotated(dbr_ang))
	c.draw_polygon(dbr_torso, PackedColorArray([Color(0.16, 0.42, 0.72)]))
	c.draw_circle(dbr_helmet, 19.0, Color(0.97, 0.80, 0.28))
	c.draw_arc(dbr_helmet, 19.0, dbr_ang + PI * 0.95, dbr_ang + PI * 2.05,
		18, accent(), 12.0, true)
	var dbr_gog: Vector2 = dbr_bug + Vector2(7, -47).rotated(dbr_ang)
	rrect(c, Rect2(dbr_gog - Vector2(12, 7), Vector2(24, 15)), 6,
		Color(0.20, 0.34, 0.48), Color(0.12, 0.14, 0.18), 3)
	c.draw_polyline(PackedVector2Array([
		dbr_bug + Vector2(-38, -8).rotated(dbr_ang),
		dbr_bug + Vector2(-29, -54).rotated(dbr_ang),
		dbr_bug + Vector2(12, -58).rotated(dbr_ang),
		dbr_bug + Vector2(33, -13).rotated(dbr_ang)]),
		Color(0.24, 0.22, 0.26), 8.0, true)
	# scarf + rear flag streaming
	var dbr_scarf: Vector2 = dbr_bug + Vector2(-17, -38).rotated(dbr_ang)
	var dbr_wave2: float = sin(time_alive * 10.0) * 6.0
	c.draw_polygon(PackedVector2Array([dbr_scarf,
		dbr_scarf + Vector2(-48, -6 + dbr_wave2),
		dbr_scarf + Vector2(-54, 8 + dbr_wave2),
		dbr_scarf + Vector2(-3, 10)]),
		PackedColorArray([accent2()]))
	var dbr_flag: Vector2 = dbr_bug + Vector2(-62, -4).rotated(dbr_ang)
	c.draw_line(dbr_flag, dbr_flag + Vector2(-7, -56).rotated(dbr_ang),
		Color(0.30, 0.24, 0.20), 5.0, true)
	var dbr_ftip: Vector2 = dbr_flag + Vector2(-7, -56).rotated(dbr_ang)
	c.draw_polygon(PackedVector2Array([dbr_ftip,
		dbr_ftip + Vector2(-38, 7 + dbr_wave2), dbr_ftip + Vector2(-3, 20)]),
		PackedColorArray([accent2()]))
	# airtime pill
	rrect(c, Rect2(center + Vector2(-189, -138), Vector2(176, 36)), 18,
		Color(0.30, 0.17, 0.10, 0.85), Color(1, 1, 1, 0.5), 2)
	dtext(c, "AIRBORNE!", center + Vector2(-101, -120), 25, Color(1.0, 0.68, 0.48))
