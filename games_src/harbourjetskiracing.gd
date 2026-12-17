# Harbour Jetski Racing — slalom a jet ski through a working harbour.
# Twist: buoy gates alternate up and down the channel and must be
# threaded in order, but harbour boats leave rolling wake ramps
# behind them. Hit a wake crest under boost and the ski launches
# clean over the breakwater barriers that block the racing line —
# a shortcut that keeps your line to the next gate. Miss the wake
# and you must detour through the barrier's narrow gap, or hit it.
extends "res://scripts/core.gd"

const TOP_Y := 168.0
const BOT_Y := 596.0

var px: float = 0.0          # world x of the ski
var py: float = 380.0        # screen-space y in the channel
var vy: float = 0.0
var speed: float = 0.0
var target_y: float = -1.0   # drag steering target, -1 = none
var steer_up: bool = false
var steer_down: bool = false
var boosting: bool = false
var hearts: int = 3
var time_left: float = 55.0
var goal_x: float = 15000.0
var gates: Array = []        # {x, gap_y, gap_h, done, hit}
var wakes: Array = []        # {x, y, used, phase}
var barriers: Array = []     # {x, gap_y, gap_h, done, seed}
var boats: Array = []        # {x, y, kind, hue}
var gate_idx: int = 0
var gates_hit: int = 0
var shortcuts: int = 0
var combo: int = 0
var air_t: float = 0.0
var air_dur: float = 0.0
var air_h: float = 0.0
var invuln_t: float = 0.0
var finished: bool = false
var game_t: float = 0.0
var spray_t: float = 0.0
var popup_slot: int = 0
var score_mark: float = 0.0
var lean: float = 0.0

func game_config() -> Dictionary:
	return {
		"title": "Harbour Jetski Racing",
		"subtitle": "Slalom buoys. Launch the wakes.",
		"howto": "Race your jet ski down the harbour channel to the finish buoy before time runs out. Drag up or down (or hold the arrow pads) to steer, and hold BOOST for speed.\n\nThread each buoy gate in order — they alternate high and low, so keep swinging across the channel. Clipping a buoy costs a hull heart and breaks your combo; missing a gate breaks it too. Threaded gates add time back.\n\nHarbour boats leave rolling wake ramps behind them. Hit a wake crest while boosting and you launch into the air, sailing clean over the rock breakwaters that block the racing line for a shortcut bonus. Without the launch you must detour through each breakwater's narrow gap. Three strikes sink the run.",
		"hint": "Drag to steer. Boost wakes!",
		"motif": "harbourjetski", "has_levels": true,
		"bg_top": Color(0.04, 0.30, 0.46), "bg_bot": Color(0.02, 0.16, 0.30),
		"accent": Color(1.0, 0.62, 0.16), "accent2": Color(0.20, 0.92, 0.78),
		"ink": Color(1, 1, 1),
		"panel": Color(0.03, 0.18, 0.30, 0.94), }

func up_rect() -> Rect2:
	return Rect2(22.0, H() - 262.0, 150.0, 112.0)

func down_rect() -> Rect2:
	return Rect2(22.0, H() - 138.0, 150.0, 112.0)

func boost_rect() -> Rect2:
	return Rect2(W() - 212.0, H() - 138.0, 190.0, 112.0)

func cam_x() -> float:
	return px - W() * 0.34

func sx(world_x: float) -> float:
	return world_x - cam_x()

func hash01(n: float) -> float:
	var v: float = sin(n * 12.9898) * 43758.5453
	return v - floor(v)

# ---------------------------------------------------------------- setup
func reset_game() -> void:
	gates.clear()
	wakes.clear()
	barriers.clear()
	boats.clear()
	hearts = 3
	px = 0.0
	py = 382.0
	vy = 0.0
	speed = 300.0
	target_y = -1.0
	steer_up = false
	steer_down = false
	boosting = false
	gate_idx = 0
	gates_hit = 0
	shortcuts = 0
	combo = 0
	air_t = 0.0
	air_dur = 0.0
	air_h = 0.0
	invuln_t = 0.0
	finished = false
	game_t = 0.0
	spray_t = 0.0
	popup_slot = 0
	score_mark = 0.0
	lean = 0.0
	var lv: int = mini(level, 10)
	goal_x = 13500.0 + float(lv - 1) * 1600.0
	time_left = 42.0 + float(lv) * 2.0
	var lr := RandomNumberGenerator.new()
	lr.seed = 193000 + level * 7919
	# buoy gates alternate high / low down the channel
	var gap_h: float = maxf(150.0, 196.0 - float(lv) * 5.0)
	var gx: float = 1150.0
	var side: int = 0
	while gx < goal_x - 900.0:
		var gy: float = 252.0 if side % 2 == 0 else 512.0
		gy += lr.randf_range(-34.0, 34.0)
		gates.append({"x": gx, "gap_y": gy, "gap_h": gap_h,
			"done": false, "hit": false})
		# some stretches get a breakwater between gates, its gap
		# on the far side from the racing line, with a boat wake
		# ramp just before it on the racing line
		if gx > 2600.0 and lr.randf() < 0.62:
			var bx: float = gx + 620.0
			if bx < goal_x - 700.0:
				var far_y: float = 520.0 if side % 2 == 0 else 244.0
				barriers.append({"x": bx, "gap_y": far_y,
					"gap_h": 168.0, "done": false,
					"seed": lr.randf() * 100.0})
				var wy: float = gy + (60.0 if side % 2 == 0 else -60.0)
				wakes.append({"x": bx - 330.0, "y": wy,
					"used": false, "phase": lr.randf() * TAU})
				boats.append({"x": bx - 330.0 + 430.0,
					"y": clampf(wy - 118.0, TOP_Y + 30.0, BOT_Y - 30.0),
					"kind": lr.randi() % 3, "hue": lr.randf()})
		elif lr.randf() < 0.4:
			# a spare wake with no barrier: pure airtime fun
			wakes.append({"x": gx + 560.0,
				"y": clampf(gy + lr.randf_range(-70.0, 70.0),
					TOP_Y + 40.0, BOT_Y - 40.0),
				"used": false, "phase": lr.randf() * TAU})
			boats.append({"x": gx + 990.0,
				"y": clampf(gy - 130.0, TOP_Y + 30.0, BOT_Y - 30.0),
				"kind": lr.randi() % 3, "hue": lr.randf()})
		gx += lr.randf_range(1180.0, 1320.0) - float(lv) * 14.0
		side += 1

# ---------------------------------------------------------------- input
func press(pos: Vector2) -> void:
	if finished:
		return
	if up_rect().has_point(pos):
		steer_up = true
		target_y = -1.0
	elif down_rect().has_point(pos):
		steer_down = true
		target_y = -1.0
	elif boost_rect().has_point(pos):
		boosting = true
	else:
		target_y = clampf(pos.y, TOP_Y, BOT_Y)

func release(pos: Vector2) -> void:
	if up_rect().has_point(pos):
		steer_up = false
	if down_rect().has_point(pos):
		steer_down = false
	if boost_rect().has_point(pos):
		boosting = false

func drag(pos: Vector2, _rel: Vector2) -> void:
	if finished:
		return
	if up_rect().has_point(pos):
		steer_up = true
		steer_down = false
	elif down_rect().has_point(pos):
		steer_down = true
		steer_up = false
	elif boost_rect().has_point(pos):
		boosting = true
	else:
		target_y = clampf(pos.y, TOP_Y, BOT_Y)

# Stacked popups: successive anchors 62px apart, centre-clamped,
# clear of the HUD at the top and the pads at the bottom.
func _pop(text: String, colr: Color) -> void:
	var y: float = 168.0 + float(popup_slot % 3) * 62.0
	popup_slot += 1
	popup(Vector2(clampf(sx(px), 300.0, W() - 300.0), y), text, colr)

func _pop_score(n: int, colr: Color) -> void:
	var y: float = 168.0 + float(popup_slot % 3) * 62.0
	popup_slot += 1
	add_score(n, Vector2(clampf(sx(px), 300.0, W() - 300.0), y), colr)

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
		game_over(false, "Out of time in the harbour. Gates %d/%d, shortcuts %d."
			% [gates_hit, gates.size(), shortcuts])
		return
	# keyboard steering for desktop testing
	if Input.is_key_pressed(KEY_UP) or Input.is_key_pressed(KEY_W):
		target_y = clampf(py - 220.0, TOP_Y, BOT_Y)
	elif Input.is_key_pressed(KEY_DOWN) or Input.is_key_pressed(KEY_S):
		target_y = clampf(py + 220.0, TOP_Y, BOT_Y)
	if Input.is_key_pressed(KEY_SPACE):
		boosting = true
	var base: float = 400.0 + float(mini(level, 10)) * 14.0
	var want_speed: float = base + (250.0 if boosting else 0.0)
	if air_t > 0.0:
		want_speed = maxf(want_speed, 560.0)
	speed = move_toward(speed, want_speed, delta * 340.0)
	# steering: pads accelerate, drag target homes in
	var steer: float = 0.0
	if steer_up:
		steer -= 1.0
	if steer_down:
		steer += 1.0
	if target_y >= 0.0:
		var diff: float = target_y - py
		steer = clampf(diff / 90.0, -1.0, 1.0)
		if absf(diff) < 8.0:
			steer = 0.0
	var steer_power: float = 1500.0 if air_t <= 0.0 else 620.0
	vy += steer * steer_power * delta
	vy = move_toward(vy, 0.0, delta * (900.0 if steer == 0.0 else 260.0))
	vy = clampf(vy, -520.0, 520.0)
	lean = lerpf(lean, clampf(vy / 520.0, -1.0, 1.0) * 0.42,
		minf(1.0, delta * 8.0))
	var prev_x: float = px
	px += speed * delta
	py = clampf(py + vy * delta, TOP_Y, BOT_Y)
	if py <= TOP_Y + 1.0 or py >= BOT_Y - 1.0:
		vy = 0.0
	# airborne arc off a wake ramp
	if air_t > 0.0:
		air_t -= delta
		var f: float = clampf(1.0 - air_t / air_dur, 0.0, 1.0)
		air_h = sin(f * PI) * 92.0
		if air_t <= 0.0:
			air_h = 0.0
			burst(Vector2(sx(px), py + 26.0), Color(0.85, 0.96, 1.0),
				22, 300.0)
			sfx("pop", 0.75)
			buzz(18)
	# spray plume
	spray_t -= delta
	if spray_t <= 0.0 and air_t <= 0.0:
		spray_t = 0.05
		burst(Vector2(sx(px) - 46.0, py + 20.0),
			Color(0.80, 0.94, 1.0, 0.7), 3, 150.0)
	if px - score_mark >= 600.0:
		score_mark = px
		add_score(5)
	_check_wakes(prev_x)
	_check_gates(prev_x)
	_check_barriers(prev_x)
	if finished:
		return
	if px >= goal_x:
		_finish()

func _check_wakes(prev_x: float) -> void:
	for wk in wakes:
		var w: Dictionary = wk
		if bool(w["used"]):
			continue
		var wx: float = float(w["x"])
		if prev_x < wx and px >= wx:
			w["used"] = true
			var dy: float = absf(py - float(w["y"]))
			if dy < 86.0 and air_t <= 0.0:
				if boosting or speed > 540.0:
					# wake crest launch: the shortcut move
					air_dur = 0.95
					air_t = air_dur
					_pop("WAKE LAUNCH!", accent2())
					sfx("bounce", 1.3)
					buzz(25)
					burst(Vector2(sx(px), py + 24.0),
						Color(0.85, 0.97, 1.0), 26, 340.0)
				else:
					_pop_score(25, accent2())
					_pop("Wake splash - boost it!", accent2())
					sfx("pop", 1.1)
					burst(Vector2(sx(px), py + 24.0),
						Color(0.85, 0.97, 1.0), 16, 260.0)

func _check_gates(prev_x: float) -> void:
	if gate_idx >= gates.size():
		return
	var g: Dictionary = gates[gate_idx]
	var gx: float = float(g["x"])
	if prev_x < gx and px >= gx:
		g["done"] = true
		gate_idx += 1
		var gy: float = float(g["gap_y"])
		var half: float = float(g["gap_h"]) * 0.5
		if absf(py - gy) <= half - 16.0:
			gates_hit += 1
			combo += 1
			var pts: int = 80 + mini(combo, 6) * 15
			if air_t > 0.0:
				pts += 40
			_pop_score(pts, accent())
			if combo >= 3:
				_pop("Gate combo x%d!" % combo, accent())
			sfx("collect", 1.0 + minf(float(combo), 6.0) * 0.06)
			buzz(15)
			burst(Vector2(sx(px), py), accent(), 16, 260.0)
			time_left += 1.5
		elif absf(py - gy) <= half + 34.0:
			combo = 0
			_strike("BUOY CLIP!")
		else:
			combo = 0
			_pop("Gate missed!", Color(1.0, 0.62, 0.50))
			sfx("fail", 1.15)

func _check_barriers(prev_x: float) -> void:
	for bt in barriers:
		var b: Dictionary = bt
		if bool(b["done"]):
			continue
		var bx: float = float(b["x"])
		if prev_x < bx and px >= bx:
			b["done"] = true
			var gy: float = float(b["gap_y"])
			var half: float = float(b["gap_h"]) * 0.5
			if air_t > 0.0:
				shortcuts += 1
				_pop_score(150, accent2())
				_pop("SHORTCUT over the rocks!", accent2())
				sfx("success", 1.15)
				buzz(30)
			elif absf(py - gy) <= half - 14.0:
				_pop_score(40, Color(0.85, 0.95, 1.0))
				_pop("Threaded the gap", Color(0.85, 0.95, 1.0))
				sfx("pop", 1.05)
			else:
				speed = 190.0
				combo = 0
				_strike("BREAKWATER!")

func _strike(msg: String) -> void:
	if finished or invuln_t > 0.0:
		return
	hearts -= 1
	invuln_t = 1.6
	speed = minf(speed, 240.0)
	do_shake(11.0)
	buzz(80)
	sfx("hit", 0.85)
	burst(Vector2(sx(px), py), Color(1.0, 0.62, 0.40), 26, 320.0)
	if hearts <= 0:
		finished = true
		game_over(false, "The ski is swamped. Gates %d/%d, shortcuts %d."
			% [gates_hit, gates.size(), shortcuts])
	else:
		_pop("%s Hull %d/3" % [msg, hearts], Color(1.0, 0.55, 0.42))

func _finish() -> void:
	finished = true
	var bonus: int = 300 + hearts * 100 + int(time_left) * 12 \
		+ gates_hit * 30 + shortcuts * 60
	_pop_score(bonus, accent())
	burst(Vector2(sx(px), py - 60.0), accent(), 36, 360.0)
	burst(Vector2(sx(px) - 90.0, py - 20.0), accent2(), 24, 300.0)
	burst(Vector2(sx(px) + 90.0, py - 20.0), accent2(), 24, 300.0)
	sfx("levelup", 1.0)
	buzz(70)
	game_over(true, "Finish buoy! Gates %d/%d, shortcuts %d, %ds to spare."
		% [gates_hit, gates.size(), shortcuts, int(time_left)])

func hud_text() -> String:
	var hearts_s: String = ""
	for i in 3:
		hearts_s += ("♥" if i < hearts else "♡")
	return "%s %ds G%d/%d" % [hearts_s, int(ceil(time_left)),
		gates_hit, gates.size()]

# ---------------------------------------------------------------- drawing
func ellipse_pts(centre: Vector2, rx: float, ry: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in 28:
		var a: float = float(i) / 28.0 * TAU
		pts.append(centre + Vector2(cos(a) * rx, sin(a) * ry))
	return pts

func draw_game(c: Control) -> void:
	_draw_harbour(c)
	# wake ramps under everything that floats
	for wk in wakes:
		var w: Dictionary = wk
		if sx(float(w["x"])) > -260.0 and sx(float(w["x"])) < W() + 260.0:
			_draw_wake(c, w)
	for bt in barriers:
		var b: Dictionary = bt
		if sx(float(b["x"])) > -160.0 and sx(float(b["x"])) < W() + 160.0:
			_draw_barrier(c, b)
	for gt in gates:
		var g: Dictionary = gt
		if sx(float(g["x"])) > -160.0 and sx(float(g["x"])) < W() + 160.0:
			_draw_gate(c, g, gates.find(gt) == gate_idx)
	for bt2 in boats:
		var boat: Dictionary = bt2
		if sx(float(boat["x"])) > -320.0 and sx(float(boat["x"])) < W() + 320.0:
			_draw_boat(c, boat)
	if sx(goal_x) > -300.0 and sx(goal_x) < W() + 300.0:
		_draw_finish(c)
	_draw_ski(c)
	_draw_pads(c)
	# progress strip along the very top of the channel
	var frac: float = clampf(px / goal_x, 0.0, 1.0)
	rrect(c, Rect2(196, 104, W() - 392, 16), 8, Color(0, 0, 0, 0.35))
	if frac > 0.01:
		rrect(c, Rect2(196, 104, (W() - 392) * frac, 16), 8, accent2())
	dtext(c, "Gates %d/%d  Shortcuts %d" % [gates_hit, gates.size(),
		shortcuts], Vector2(W() / 2, 142), 29, Color(1, 1, 1, 0.92))

func _draw_harbour(c: Control) -> void:
	# water bands with drifting sparkle dashes
	for band in 6:
		var y0: float = 128.0 + float(band) * 88.0
		c.draw_rect(Rect2(0, y0, W(), 88.0),
			Color(0.03, 0.34 + float(band) * 0.018, 0.50, 0.55))
	for i in 46:
		var wx: float = fmod(float(i) * 173.0 - cam_x() * 0.92, W() + 90.0)
		if wx < -45.0:
			wx += W() + 90.0
		var wy: float = 150.0 + hash01(float(i) * 3.7) * 470.0
		var len_w: float = 22.0 + hash01(float(i) * 9.1) * 34.0
		c.draw_line(Vector2(wx, wy), Vector2(wx + len_w, wy),
			Color(0.75, 0.93, 1.0, 0.30), 4.0, true)
	# channel edge lines
	for edge_y in [TOP_Y - 34.0, BOT_Y + 34.0]:
		var ey: float = edge_y
		var off: float = fmod(-cam_x(), 120.0)
		for i in 12:
			var lx: float = off + float(i) * 120.0
			c.draw_line(Vector2(lx, ey), Vector2(lx + 62.0, ey),
				Color(1.0, 0.85, 0.35, 0.75), 7.0, true)
	# top quay: containers, cranes, warehouse silhouettes (parallax)
	c.draw_rect(Rect2(0, 92, W(), 42), Color(0.16, 0.20, 0.26))
	var cont_cols: Array[Color] = [Color(0.85, 0.36, 0.24),
		Color(0.20, 0.55, 0.72), Color(0.92, 0.66, 0.20),
		Color(0.30, 0.68, 0.42), Color(0.62, 0.40, 0.78)]
	var coff: float = fmod(-cam_x() * 0.45, 210.0)
	for i in 8:
		var cx0: float = coff + float(i) * 210.0 - 210.0
		var hgt: float = 34.0 + hash01(floor((cam_x() * 0.45
			+ float(i) * 210.0) / 210.0)) * 26.0
		rrect(c, Rect2(cx0, 96.0 - hgt, 168, hgt), 5,
			cont_cols[i % cont_cols.size()].darkened(0.15))
		for rib in 5:
			c.draw_line(Vector2(cx0 + 18.0 + float(rib) * 34.0, 98.0 - hgt),
				Vector2(cx0 + 18.0 + float(rib) * 34.0, 94.0),
				Color(0, 0, 0, 0.25), 5.0, true)
	# a crane every so often
	var crane_off: float = fmod(-cam_x() * 0.45, 1260.0)
	for i in 2:
		var kx: float = crane_off + float(i) * 1260.0 - 300.0
		c.draw_line(Vector2(kx, 96), Vector2(kx, 6),
			Color(0.95, 0.62, 0.18), 13.0, true)
		c.draw_line(Vector2(kx, 10), Vector2(kx + 230, 10),
			Color(0.95, 0.62, 0.18), 11.0, true)
		c.draw_line(Vector2(kx + 190, 10), Vector2(kx + 190, 58),
			Color(0.20, 0.22, 0.28), 4.0, true)
		rrect(c, Rect2(kx + 156, 58, 68, 30), 4, Color(0.20, 0.55, 0.72))
	# bottom pier with bollards and lamps
	c.draw_rect(Rect2(0, H() - 64, W(), 64), Color(0.14, 0.17, 0.22))
	c.draw_rect(Rect2(0, H() - 64, W(), 9), Color(0.95, 0.75, 0.25))
	var boff: float = fmod(-cam_x(), 240.0)
	for i in 7:
		var bx0: float = boff + float(i) * 240.0 - 120.0
		rrect(c, Rect2(bx0, H() - 92, 26, 30), 7, Color(0.24, 0.28, 0.34))
		c.draw_circle(Vector2(bx0 + 13, H() - 94), 15.0,
			Color(0.30, 0.35, 0.42))
		c.draw_line(Vector2(bx0 + 120, H() - 64),
			Vector2(bx0 + 120, H() - 128), Color(0.22, 0.26, 0.32), 8.0, true)
		c.draw_circle(Vector2(bx0 + 120, H() - 136), 17.0,
			Color(1.0, 0.88, 0.45, 0.35))
		c.draw_circle(Vector2(bx0 + 120, H() - 136), 9.0,
			Color(1.0, 0.92, 0.60))

func _draw_buoy(c: Control, pos: Vector2, colr: Color, num: int) -> void:
	var bob: float = sin(time_alive * 2.6 + pos.x * 0.02) * 4.0
	var p: Vector2 = pos + Vector2(0, bob)
	c.draw_polygon(ellipse_pts(p + Vector2(0, 22), 34, 11),
		PackedColorArray([Color(0.02, 0.20, 0.32, 0.55)]))
	c.draw_arc(p + Vector2(0, 22), 40.0, 0.1 * PI, 0.9 * PI, 20,
		Color(0.85, 0.95, 1.0, 0.45), 4.0, true)
	# conical buoy body with a white band and topmark
	c.draw_polygon(PackedVector2Array([
		p + Vector2(-27, 20), p + Vector2(27, 20),
		p + Vector2(13, -30), p + Vector2(-13, -30)]),
		PackedColorArray([colr]))
	c.draw_polygon(PackedVector2Array([
		p + Vector2(-21, 2), p + Vector2(21, 2),
		p + Vector2(17, -14), p + Vector2(-17, -14)]),
		PackedColorArray([Color(0.97, 0.97, 0.95)]))
	c.draw_line(p + Vector2(0, -30), p + Vector2(0, -46),
		Color(0.20, 0.22, 0.28), 6.0, true)
	c.draw_circle(p + Vector2(0, -52), 9.0, colr.lightened(0.25))
	if num > 0:
		dtext(c, str(num), p + Vector2(0, 12), 24, Color(0.10, 0.14, 0.22))

func _draw_gate(c: Control, g: Dictionary, is_next: bool) -> void:
	var gx: float = sx(float(g["x"]))
	var gy: float = float(g["gap_y"])
	var half: float = float(g["gap_h"]) * 0.5
	var done: bool = bool(g["done"])
	# guide line through the gap
	var line_col: Color = accent() if is_next else Color(1, 1, 1, 0.35)
	if done:
		line_col = Color(0.45, 0.95, 0.60, 0.5)
	var dash_off: float = fmod(time_alive * 90.0, 44.0)
	for i in 5:
		var ly: float = gy - half + 14.0 + float(i) * (half * 2.0 - 28.0) / 4.0
		c.draw_line(Vector2(gx - 8, ly), Vector2(gx + 8, ly), line_col, 5.0, true)
	if is_next:
		var pulse: float = 0.5 + sin(time_alive * 5.0) * 0.22
		c.draw_arc(Vector2(gx, gy), half * 0.72, 0, TAU, 40,
			Color(accent(), pulse), 5.0, true)
		# chevrons pointing into the gap from the left
		for i in 3:
			var chx: float = gx - 120.0 + float(i) * 38.0 + dash_off * 0.4
			c.draw_line(Vector2(chx, gy - 26), Vector2(chx + 24, gy),
				Color(accent(), 0.85), 9.0, true)
			c.draw_line(Vector2(chx + 24, gy), Vector2(chx, gy + 26),
				Color(accent(), 0.85), 9.0, true)
	var num: int = gates.find(g) + 1
	_draw_buoy(c, Vector2(gx, gy - half - 18.0),
		Color(0.90, 0.28, 0.24) if not done else Color(0.45, 0.55, 0.55), num)
	_draw_buoy(c, Vector2(gx, gy + half + 18.0),
		Color(0.18, 0.72, 0.38) if not done else Color(0.45, 0.55, 0.55), 0)

func _draw_wake(c: Control, w: Dictionary) -> void:
	var wx: float = sx(float(w["x"]))
	var wy: float = float(w["y"])
	var used: bool = bool(w["used"])
	var phase: float = float(w["phase"])
	# rolling crest: stacked chevron arcs, brighter when live
	for i in 4:
		var f: float = float(i) / 3.0
		var lift: float = sin(time_alive * 3.2 + phase + f * 1.6) * 5.0
		var alpha: float = (0.85 - f * 0.45) if not used else 0.22
		var pts := PackedVector2Array()
		for k in 13:
			var t: float = float(k) / 12.0
			pts.append(Vector2(wx - 90.0 + f * 120.0,
				wy - 84.0 + t * 168.0 + sin(t * PI) * (26.0 + lift)))
		for k in range(pts.size() - 1):
			c.draw_line(pts[k], pts[k + 1],
				Color(0.88, 0.97, 1.0, alpha), 11.0 - f * 5.0, true)
	if not used:
		# ramp face shading + launch arrow
		c.draw_polygon(PackedVector2Array([
			Vector2(wx - 96, wy - 80), Vector2(wx + 30, wy),
			Vector2(wx - 96, wy + 80)]),
			PackedColorArray([Color(0.55, 0.88, 0.98, 0.28)]))
		var bob2: float = sin(time_alive * 4.0 + phase) * 6.0
		dtext(c, "BOOST!", Vector2(wx - 30, wy - 112 + bob2), 28,
			accent2())
		c.draw_line(Vector2(wx - 6, wy - 44 + bob2),
			Vector2(wx + 34, wy - 84 + bob2), accent2(), 9.0, true)
		c.draw_line(Vector2(wx + 34, wy - 84 + bob2),
			Vector2(wx + 8, wy - 84 + bob2), accent2(), 9.0, true)
		c.draw_line(Vector2(wx + 34, wy - 84 + bob2),
			Vector2(wx + 34, wy - 58 + bob2), accent2(), 9.0, true)

func _draw_barrier(c: Control, b: Dictionary) -> void:
	var bx: float = sx(float(b["x"]))
	var gy: float = float(b["gap_y"])
	var half: float = float(b["gap_h"]) * 0.5
	var seed_v: float = float(b["seed"])
	# rock breakwater above and below the gap
	for seg in 2:
		var y0: float = TOP_Y - 40.0 if seg == 0 else gy + half
		var y1: float = gy - half if seg == 0 else BOT_Y + 40.0
		if y1 - y0 < 24.0:
			continue
		c.draw_rect(Rect2(bx - 30, y0, 60, y1 - y0),
			Color(0.30, 0.32, 0.38))
		var rocks: int = int((y1 - y0) / 44.0) + 1
		for i in rocks:
			var ry: float = y0 + 22.0 + float(i) * 44.0
			if ry > y1 - 8.0:
				break
			var rr: float = 30.0 + hash01(seed_v + float(i) * 7.0
				+ float(seg) * 31.0) * 15.0
			var rock_col: Color = Color(0.38, 0.40, 0.46) \
				if i % 2 == 0 else Color(0.46, 0.48, 0.54)
			c.draw_circle(Vector2(bx + (hash01(seed_v + float(i)) - 0.5) * 22.0,
				ry), rr, rock_col)
			c.draw_circle(Vector2(bx - rr * 0.3, ry - rr * 0.35),
				rr * 0.36, rock_col.lightened(0.22))
		# foam at the waterline ends
		c.draw_arc(Vector2(bx, y1 if seg == 0 else y0), 44.0,
			0, PI if seg == 0 else -PI, 18,
			Color(0.88, 0.96, 1.0, 0.6), 6.0, true)
	# gap markers: small striped posts
	for post_y in [gy - half, gy + half]:
		var pyy: float = post_y
		rrect(c, Rect2(bx - 11, pyy - 34, 22, 68), 8,
			Color(0.95, 0.75, 0.20))
		rrect(c, Rect2(bx - 11, pyy - 12, 22, 20), 6,
			Color(0.16, 0.18, 0.24))
	if not bool(b["done"]):
		dtext(c, "GAP", Vector2(bx, gy), 26, Color(1, 1, 1, 0.85))

func _draw_boat(c: Control, boat: Dictionary) -> void:
	var bx: float = sx(float(boat["x"]))
	var by: float = float(boat["y"]) \
		+ sin(time_alive * 1.8 + float(boat["x"]) * 0.01) * 4.0
	var kind: int = int(boat["kind"])
	var hull_cols: Array[Color] = [Color(0.92, 0.94, 0.96),
		Color(0.85, 0.36, 0.24), Color(0.20, 0.50, 0.72)]
	var hull: Color = hull_cols[kind]
	# trailing wake V behind the boat (to its left)
	for sgn in [-1.0, 1.0]:
		var s: float = sgn
		for i in 5:
			var f: float = float(i) / 4.0
			c.draw_line(Vector2(bx - 70.0 - f * 190.0,
				by + s * (16.0 + f * 62.0)),
				Vector2(bx - 110.0 - f * 190.0,
					by + s * (20.0 + f * 66.0)),
				Color(0.88, 0.96, 1.0, 0.55 - f * 0.38), 7.0, true)
	c.draw_polygon(ellipse_pts(Vector2(bx, by + 26), 96, 18),
		PackedColorArray([Color(0.02, 0.20, 0.32, 0.5)]))
	# hull pointing right
	c.draw_polygon(PackedVector2Array([
		Vector2(bx - 92, by - 24), Vector2(bx + 52, by - 28),
		Vector2(bx + 104, by + 2), Vector2(bx + 52, by + 28),
		Vector2(bx - 92, by + 24), Vector2(bx - 104, by)]),
		PackedColorArray([hull]))
	c.draw_polygon(PackedVector2Array([
		Vector2(bx - 92, by + 10), Vector2(bx + 66, by + 12),
		Vector2(bx + 104, by + 2), Vector2(bx + 52, by + 28),
		Vector2(bx - 92, by + 24)]),
		PackedColorArray([hull.darkened(0.22)]))
	if kind == 0:
		# yacht cabin + mast
		rrect(c, Rect2(bx - 52, by - 52, 96, 34), 12,
			Color(0.96, 0.97, 0.98))
		for i in 3:
			rrect(c, Rect2(bx - 40 + float(i) * 30.0, by - 44, 22, 16),
				5, Color(0.16, 0.34, 0.52))
		c.draw_line(Vector2(bx + 58, by - 20), Vector2(bx + 58, by - 96),
			Color(0.30, 0.32, 0.38), 6.0, true)
		c.draw_polygon(PackedVector2Array([
			Vector2(bx + 62, by - 94), Vector2(bx + 62, by - 26),
			Vector2(bx + 102, by - 26)]),
			PackedColorArray([Color(0.98, 0.96, 0.90, 0.92)]))
	elif kind == 1:
		# fishing boat: wheelhouse, crates, mast light
		rrect(c, Rect2(bx - 66, by - 58, 58, 42), 8,
			Color(0.94, 0.90, 0.82))
		rrect(c, Rect2(bx - 58, by - 50, 42, 20), 5,
			Color(0.16, 0.34, 0.52))
		for i in 3:
			rrect(c, Rect2(bx + 2 + float(i) * 30.0, by - 34, 26, 24),
				4, Color(0.62, 0.44, 0.26).lightened(float(i) * 0.08))
		c.draw_line(Vector2(bx - 80, by - 18), Vector2(bx - 80, by - 84),
			Color(0.36, 0.26, 0.16), 7.0, true)
		c.draw_circle(Vector2(bx - 80, by - 90), 8.0,
			Color(1.0, 0.80, 0.35))
	else:
		# harbour tug: funnel with smoke puffs
		rrect(c, Rect2(bx - 58, by - 54, 72, 38), 9,
			Color(0.24, 0.28, 0.36))
		rrect(c, Rect2(bx - 48, by - 46, 52, 18), 5,
			Color(0.55, 0.80, 0.92))
		rrect(c, Rect2(bx + 26, by - 78, 26, 52), 8,
			Color(0.18, 0.20, 0.26))
		rrect(c, Rect2(bx + 26, by - 78, 26, 14), 6,
			Color(0.90, 0.36, 0.24))
		for i in 3:
			var pf: float = fmod(time_alive * 0.55 + float(i) * 0.34, 1.0)
			c.draw_circle(Vector2(bx + 39 - pf * 46.0,
				by - 92 - pf * 44.0), 9.0 + pf * 15.0,
				Color(0.92, 0.94, 0.96, 0.45 * (1.0 - pf)))
	# bow foam
	c.draw_arc(Vector2(bx + 96, by + 8), 30.0, -0.4 * PI, 0.5 * PI, 16,
		Color(0.90, 0.97, 1.0, 0.8), 7.0, true)

func _draw_finish(c: Control) -> void:
	var fx: float = sx(goal_x)
	# chequered finish line across the channel
	for i in 14:
		var fy: float = TOP_Y - 30.0 + float(i) * 36.0
		for k in 2:
			var colr: Color = Color(0.96, 0.96, 0.96) \
				if (i + k) % 2 == 0 else Color(0.12, 0.14, 0.20)
			c.draw_rect(Rect2(fx + float(k) * 30.0, fy, 30, 36), colr)
	_draw_buoy(c, Vector2(fx + 30, TOP_Y - 58), accent(), 0)
	_draw_buoy(c, Vector2(fx + 30, BOT_Y + 58), accent(), 0)
	dtext(c, "FINISH", Vector2(fx + 30, TOP_Y - 118), 30, accent())

func _draw_ski(c: Control) -> void:
	var pos := Vector2(sx(px), py)
	var scale_f: float = 1.0 + air_h / 92.0 * 0.38
	# shadow stays on the water while airborne
	c.draw_polygon(ellipse_pts(pos + Vector2(-6, 30 + air_h * 0.35),
		58.0 * scale_f, 15.0),
		PackedColorArray([Color(0.02, 0.18, 0.30, 0.55)]))
	# rooster-tail spray behind the ski
	if air_t <= 0.0:
		for i in 6:
			var f: float = float(i) / 5.0
			var sp: Vector2 = pos + Vector2(-52.0 - f * 92.0,
				18.0 - sin(f * PI) * (30.0 + speed * 0.05))
			c.draw_circle(sp, 13.0 - f * 7.0,
				Color(0.88, 0.96, 1.0, 0.75 - f * 0.5))
	var blink: bool = invuln_t > 0.0 and int(time_alive * 12.0) % 2 == 0
	var hull: Color = Color(1.0, 0.55, 0.55) if blink else accent()
	var ctr: Vector2 = pos + Vector2(0, -air_h)
	var rot: float = lean * 0.55
	if air_t > 0.0:
		var f2: float = clampf(1.0 - air_t / air_dur, 0.0, 1.0)
		rot += -0.30 + f2 * 0.55
	var pts := PackedVector2Array()
	var hull_shape: Array[Vector2] = [Vector2(-54, -13), Vector2(18, -17),
		Vector2(62, -4), Vector2(66, 4), Vector2(20, 17),
		Vector2(-48, 15), Vector2(-60, 2)]
	for p in hull_shape:
		pts.append(ctr + (p * scale_f).rotated(rot))
	c.draw_polygon(pts, PackedColorArray([hull]))
	var deck := PackedVector2Array()
	var deck_shape: Array[Vector2] = [Vector2(-44, -8), Vector2(14, -11),
		Vector2(48, -2), Vector2(14, 10), Vector2(-40, 9)]
	for p in deck_shape:
		deck.append(ctr + (p * scale_f).rotated(rot))
	c.draw_polygon(deck, PackedColorArray([Color(0.14, 0.20, 0.30)]))
	c.draw_polygon(PackedVector2Array([
		ctr + (Vector2(30, -12) * scale_f).rotated(rot),
		ctr + (Vector2(62, -4) * scale_f).rotated(rot),
		ctr + (Vector2(30, 8) * scale_f).rotated(rot)]),
		PackedColorArray([Color(0.97, 0.97, 0.95)]))
	# rider: legs, torso leaning with the turn, helmet, arms to bars
	var seat: Vector2 = ctr + (Vector2(-16, -12) * scale_f).rotated(rot)
	var hip: Vector2 = seat + Vector2(-4, -20) * scale_f
	var shoulder: Vector2 = hip + Vector2(10.0 + lean * 26.0, -34) * scale_f
	var head: Vector2 = shoulder + Vector2(6, -24) * scale_f
	var bars: Vector2 = ctr + (Vector2(34, -22) * scale_f).rotated(rot)
	c.draw_line(seat, hip, Color(0.12, 0.24, 0.44), 15.0 * scale_f, true)
	c.draw_line(hip, shoulder, Color(0.92, 0.30, 0.28), 19.0 * scale_f, true)
	c.draw_line(hip + Vector2(0, -6) * scale_f,
		shoulder + Vector2(0, 4) * scale_f,
		Color(1.0, 0.80, 0.25), 8.0 * scale_f, true)
	c.draw_line(shoulder, bars, Color(0.92, 0.30, 0.28), 11.0 * scale_f, true)
	c.draw_circle(bars, 8.0 * scale_f, Color(0.16, 0.18, 0.24))
	c.draw_circle(head, 17.0 * scale_f, Color(0.98, 0.78, 0.20))
	c.draw_arc(head, 17.0 * scale_f, -0.15 * PI, 0.55 * PI, 16,
		Color(0.14, 0.20, 0.30), 9.0 * scale_f, true)
	c.draw_line(head + Vector2(-14, -8) * scale_f,
		head + Vector2(14, -12) * scale_f, accent2(), 6.0 * scale_f, true)
	if boosting and air_t <= 0.0:
		for i in 3:
			var fl: float = 26.0 + float(i) * 16.0 \
				+ sin(time_alive * 30.0 + float(i)) * 7.0
			c.draw_line(pos + Vector2(-58, 6 + float(i - 1) * 9.0),
				pos + Vector2(-58 - fl, 6 + float(i - 1) * 13.0),
				Color(1.0, 0.72, 0.30, 0.85 - float(i) * 0.22), 7.0, true)

func _draw_pads(c: Control) -> void:
	var pads: Array = [
		[up_rect(), "▲", steer_up, accent2()],
		[down_rect(), "▼", steer_down, accent2()],
		[boost_rect(), "BOOST", boosting, accent()]]
	for entry in pads:
		var e: Array = entry
		var rect: Rect2 = e[0]
		var active: bool = bool(e[2])
		var base_col: Color = e[3]
		rrect(c, rect, 26,
			Color(base_col, 0.92) if active
			else Color(0.04, 0.16, 0.28, 0.78),
			Color(1, 1, 1, 0.55), 3)
		dtext(c, str(e[1]), rect.get_center() + Vector2(0, 2),
			44 if str(e[1]).length() > 1 else 52,
			Color(1, 1, 1) if active else Color(1, 1, 1, 0.92))
	dtext(c, "STEER", Vector2(97, H() - 282), 25, Color(1, 1, 1, 0.85))

func selftest_step(_i: int) -> void:
	if finished:
		return
	# bot: aim at the next gate; if a wake + barrier pair is coming
	# up before that gate, line up on the wake and boost the launch
	var want_y: float = 382.0
	if gate_idx < gates.size():
		want_y = float(gates[gate_idx]["gap_y"])
	boosting = false
	for wk in wakes:
		var w: Dictionary = wk
		if bool(w["used"]):
			continue
		var rel: float = float(w["x"]) - px
		if rel > 0.0 and rel < 1500.0:
			want_y = float(w["y"])
			boosting = rel < 950.0
			break
	# if a barrier is close and we are grounded with no wake lined
	# up, detour for its gap instead of hitting the rocks
	if air_t <= 0.0 and not boosting:
		for bt in barriers:
			var b: Dictionary = bt
			if bool(b["done"]):
				continue
			var rel2: float = float(b["x"]) - px
			if rel2 > 0.0 and rel2 < 700.0:
				want_y = float(b["gap_y"])
			break
	target_y = clampf(want_y, TOP_Y, BOT_Y)
	steer_up = false
	steer_down = false

# Menu motif (extracted verbatim from core draw_menu_art, "harbourjetski" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, bob: float) -> void:
	center.y += 26
	# harbour channel panel: the ski launched off a
	# boat wake over the breakwater, buoy gate ahead
	var hjs_panel := Rect2(center + Vector2(-196, -152),
		Vector2(392, 304))
	rrect(c, hjs_panel, 30, Color(0.03, 0.30, 0.46))
	# water sparkle dashes
	for hjs_dash in 16:
		var hjs_dx: float = -180.0 \
			+ float(hjs_dash % 8) * 50.0
		var hjs_dy: float = -58.0 \
			+ float(hjs_dash / 8) * 118.0 \
			+ float(hjs_dash % 3) * 22.0
		c.draw_line(center + Vector2(hjs_dx, hjs_dy),
			center + Vector2(hjs_dx + 26, hjs_dy),
			Color(0.75, 0.93, 1.0, 0.35), 4.0, true)
	# quay with containers and a crane across the top
	c.draw_rect(Rect2(center + Vector2(-196, -152),
		Vector2(392, 34)), Color(0.16, 0.20, 0.26))
	var hjs_cont: Array[Color] = [Color(0.85, 0.36, 0.24),
		Color(0.20, 0.55, 0.72), Color(0.92, 0.66, 0.20),
		Color(0.30, 0.68, 0.42)]
	for hjs_box in 4:
		rrect(c, Rect2(center + Vector2(
			-188.0 + float(hjs_box) * 98.0, -152),
			Vector2(86, 30)), 4,
			hjs_cont[hjs_box].darkened(0.12))
	c.draw_line(center + Vector2(-150, -118),
		center + Vector2(-150, -196 + 44),
		Color(0.95, 0.62, 0.18), 10.0, true)
	c.draw_line(center + Vector2(-150, -148),
		center + Vector2(30, -148),
		Color(0.95, 0.62, 0.18), 9.0, true)
	c.draw_line(center + Vector2(-6, -148),
		center + Vector2(-6, -112),
		Color(0.20, 0.22, 0.28), 4.0, true)
	rrect(c, Rect2(center + Vector2(-32, -112),
		Vector2(52, 24)), 4, Color(0.20, 0.55, 0.72))
	# the boat whose wake makes the ramp, top right
	var hjs_boat: Vector2 = center + Vector2(118, -72)
	for hjs_wk in 4:
		var hjs_wf: float = float(hjs_wk) / 3.0
		c.draw_line(hjs_boat + Vector2(-56 - hjs_wf * 90.0,
			14.0 + hjs_wf * 30.0),
			hjs_boat + Vector2(-88 - hjs_wf * 90.0,
				18.0 + hjs_wf * 34.0),
			Color(0.88, 0.96, 1.0, 0.55 - hjs_wf * 0.35), 6.0, true)
	c.draw_polygon(PackedVector2Array([
		hjs_boat + Vector2(-72, -18),
		hjs_boat + Vector2(40, -22),
		hjs_boat + Vector2(82, 2),
		hjs_boat + Vector2(40, 22),
		hjs_boat + Vector2(-72, 18)]),
		PackedColorArray([Color(0.92, 0.94, 0.96)]))
	rrect(c, Rect2(hjs_boat + Vector2(-40, -46),
		Vector2(72, 28)), 10, Color(0.96, 0.97, 0.98))
	for hjs_win in 3:
		rrect(c, Rect2(hjs_boat + Vector2(
			-30.0 + float(hjs_win) * 24.0, -40),
			Vector2(17, 13)), 4, Color(0.16, 0.34, 0.52))
	c.draw_line(hjs_boat + Vector2(46, -16),
		hjs_boat + Vector2(46, -78),
		Color(0.30, 0.32, 0.38), 5.0, true)
	c.draw_polygon(PackedVector2Array([
		hjs_boat + Vector2(50, -76),
		hjs_boat + Vector2(50, -20),
		hjs_boat + Vector2(80, -20)]),
		PackedColorArray([Color(0.98, 0.96, 0.90, 0.92)]))
	# wake ramp chevrons the ski launched from
	for hjs_ch in 3:
		var hjs_cf: float = float(hjs_ch) / 2.0
		var hjs_cx: float = -128.0 + hjs_cf * 62.0
		var hjs_pts := PackedVector2Array()
		for hjs_k in 11:
			var hjs_t: float = float(hjs_k) / 10.0
			hjs_pts.append(center + Vector2(hjs_cx,
				6.0 + hjs_t * 118.0
				+ sin(hjs_t * PI) * 20.0))
		for hjs_k2 in range(hjs_pts.size() - 1):
			c.draw_line(hjs_pts[hjs_k2], hjs_pts[hjs_k2 + 1],
				Color(0.88, 0.97, 1.0, 0.85 - hjs_cf * 0.4),
				10.0 - hjs_cf * 4.0, true)
	# rock breakwater under the flight path
	for hjs_rock in 5:
		var hjs_rx: float = 44.0 + float(hjs_rock) * 34.0
		var hjs_rr: float = 30.0 \
			- float(hjs_rock % 2) * 6.0
		c.draw_circle(center + Vector2(hjs_rx, 128),
			hjs_rr, Color(0.40, 0.42, 0.48)
			if hjs_rock % 2 == 0
			else Color(0.48, 0.50, 0.56))
		c.draw_circle(center + Vector2(
			hjs_rx - hjs_rr * 0.3, 128 - hjs_rr * 0.35),
			hjs_rr * 0.36, Color(0.60, 0.62, 0.68))
	c.draw_arc(center + Vector2(96, 104), 76.0,
		0.08 * PI, 0.92 * PI, 24,
		Color(0.88, 0.96, 1.0, 0.55), 6.0, true)
	# buoy gate at the left, red over green
	for hjs_buoy in 2:
		var hjs_bp: Vector2 = center + Vector2(-158,
			-16.0 + float(hjs_buoy) * 128.0
			+ sin(time_alive * 2.6
				+ float(hjs_buoy) * 2.0) * 4.0)
		var hjs_bc: Color = Color(0.90, 0.28, 0.24) \
			if hjs_buoy == 0 else Color(0.18, 0.72, 0.38)
		c.draw_polygon(PackedVector2Array([
			hjs_bp + Vector2(-24, 18),
			hjs_bp + Vector2(24, 18),
			hjs_bp + Vector2(11, -26),
			hjs_bp + Vector2(-11, -26)]),
			PackedColorArray([hjs_bc]))
		c.draw_polygon(PackedVector2Array([
			hjs_bp + Vector2(-18, 1),
			hjs_bp + Vector2(18, 1),
			hjs_bp + Vector2(15, -12),
			hjs_bp + Vector2(-15, -12)]),
			PackedColorArray([Color(0.97, 0.97, 0.95)]))
		c.draw_circle(hjs_bp + Vector2(0, -40), 8.0,
			hjs_bc.lightened(0.25))
	# dashed flight arc over the rocks
	for hjs_dash2 in 6:
		var hjs_dt: float = float(hjs_dash2) / 6.0
		c.draw_circle(center + Vector2(
			-84.0 + hjs_dt * 220.0,
			44.0 - sin(hjs_dt * PI) * 66.0),
			5.0, Color(accent2(), 0.85))
	# the ski airborne, rider leaning, spray below
	var hjs_ski: Vector2 = center + Vector2(28, 2 + bob)
	c.draw_circle(hjs_ski + Vector2(-6, 66), 30.0,
		Color(0.02, 0.18, 0.30, 0.45))
	for hjs_sp in 5:
		var hjs_sf: float = float(hjs_sp) / 4.0
		c.draw_circle(hjs_ski + Vector2(
			-52.0 - hjs_sf * 66.0,
			30.0 + hjs_sf * 34.0),
			11.0 - hjs_sf * 5.0,
			Color(0.88, 0.96, 1.0, 0.8 - hjs_sf * 0.5))
	c.draw_polygon(PackedVector2Array([
		hjs_ski + Vector2(-58, -8),
		hjs_ski + Vector2(16, -16),
		hjs_ski + Vector2(66, -2),
		hjs_ski + Vector2(70, 8),
		hjs_ski + Vector2(18, 20),
		hjs_ski + Vector2(-50, 17)]),
		PackedColorArray([accent()]))
	c.draw_polygon(PackedVector2Array([
		hjs_ski + Vector2(-46, -3),
		hjs_ski + Vector2(12, -9),
		hjs_ski + Vector2(46, 0),
		hjs_ski + Vector2(12, 12),
		hjs_ski + Vector2(-42, 11)]),
		PackedColorArray([Color(0.14, 0.20, 0.30)]))
	var hjs_hip: Vector2 = hjs_ski + Vector2(-18, -30)
	var hjs_sh: Vector2 = hjs_hip + Vector2(14, -36)
	var hjs_head: Vector2 = hjs_sh + Vector2(7, -26)
	c.draw_line(hjs_ski + Vector2(-14, -10), hjs_hip,
		Color(0.12, 0.24, 0.44), 16.0, true)
	c.draw_line(hjs_hip, hjs_sh, Color(0.92, 0.30, 0.28), 20.0, true)
	c.draw_line(hjs_sh, hjs_ski + Vector2(36, -24),
		Color(0.92, 0.30, 0.28), 12.0, true)
	c.draw_circle(hjs_ski + Vector2(36, -24), 8.0,
		Color(0.16, 0.18, 0.24))
	c.draw_circle(hjs_head, 18.0, Color(0.98, 0.78, 0.20))
	c.draw_arc(hjs_head, 18.0, -0.15 * PI, 0.55 * PI, 16,
		Color(0.14, 0.20, 0.30), 9.0, true)
	c.draw_polygon(star_points(
		hjs_ski + Vector2(88, -52), 17.0, 7.5),
		PackedColorArray([accent2()]))
	rrect(c, hjs_panel, 30, Color(0, 0, 0, 0),
		Color(0.10, 0.45, 0.62), 8)
