# Soda Bubble Factory — bubble shooter inside a giant soda bottle.
# The fizzy bubble field floats in the bottle and rises toward the
# neck: every few shots the fizz pushes it up, and a shot that pops
# nothing shakes the bottle, so pressure jumps extra. Popping big
# groups vents pressure and the field drops back down. Reach the
# score target to seal the cap before the bubbles cross the cap
# line and the bottle blows.
extends "res://scripts/core.gd"

const COLS := 9
var rows_max: int = 13
var grid: Dictionary = {}     # Vector2i -> flavour type 0..4
var cell: float = 66.0
var origin := Vector2.ZERO
var pressure: float = 18.0        # 0..100, animated toward target
var pressure_target: float = 18.0
var current: int = 0
var next_b: int = 1
var types: int = 3
var flying: Dictionary = {}
var aim_angle: float = -PI / 2.0
var aiming: bool = false
var shots: int = 0
var shots_limit: int = 30
var score_target: int = 3200
var cap_y: float = 238.0
var shake_t: float = 0.0
var fizz_dots: Array = []
var bubble_cols: Array[Color] = [Color(0.95, 0.30, 0.38),
	Color(0.98, 0.62, 0.16), Color(0.98, 0.85, 0.25),
	Color(0.35, 0.85, 0.45), Color(0.62, 0.45, 0.98)]
var flavour_names: Array[String] = ["Cherry", "Orange", "Lemon",
	"Lime", "Grape"]

func game_config() -> Dictionary:
	return {
		"title": "Soda Bubble Factory",
		"subtitle": "Pop the fizz. Mind the pressure.",
		"howto": "Drag to aim, release to shoot. Match 3 or more bubbles of a flavour to pop them — cherry, orange, lemon, lime and grape.\n\nThe whole field is fizzy and floats up inside the bottle. Every few shots the fizz pushes it higher, and a shot that pops nothing shakes the bottle, so pressure jumps extra. Popping big groups vents pressure and the field drops back down, and cut-off bubbles float up and burst for bonus points.\n\nYou have 30 shots: reach the score target — or clear the bottle — to seal the cap before pressure hits 100% and it blows!",
		"hint": "Drag to aim — big pops vent fizz",
		"motif": "sodabottle",
		"has_levels": true,
		"bg_top": Color(0.08, 0.16, 0.34), "bg_bot": Color(0.16, 0.08, 0.30),
		"accent": Color(1.0, 0.55, 0.25), "accent2": Color(0.35, 0.90, 0.85),
		"panel": Color(0.08, 0.12, 0.28, 0.94),
	}

func _layout() -> void:
	cell = minf((W() - 92.0) / (COLS + 0.5), 68.0)
	origin = Vector2((W() - cell * (COLS + 0.5)) / 2.0, 392.0)
	cap_y = 252.0

func _row_h() -> float:
	return cell * 0.87

# Pressure lifts the whole field toward the cap line.
func _lift() -> float:
	return pressure / 100.0 * _row_h() * 2.35

func _shooter() -> Vector2:
	return Vector2(W() / 2.0, H() - 232.0)

func _center(p: Vector2i) -> Vector2:
	var off: float = cell * 0.5 if p.y % 2 == 1 else 0.0
	return origin + Vector2((float(p.x) + 0.5) * cell + off,
		(float(p.y) + 0.5) * _row_h() - _lift())

func reset_game() -> void:
	_layout()
	grid.clear()
	flying.clear()
	shots = 0
	pressure = 18.0
	pressure_target = 18.0
	shake_t = 0.0
	types = mini(3 + int((level - 1) / 2), 5)
	var start_rows: int = mini(7 + int((level - 1) / 2), 9)
	# Patch9 fresh-eyes: old target (3200+500/level, unbounded) exceeded the
	# theoretical max score (~40 x every bubble that can exist) from L2.
	score_target = 1900 + mini(level - 1, 4) * 175
	shots_limit = 30
	var r := RandomNumberGenerator.new()
	r.seed = 7070 + level * 104729
	for y in start_rows:
		var n: int = COLS - (1 if y % 2 == 1 else 0)
		for x in n:
			if r.randf() < 0.05:
				continue
			var copied: int = -1
			if x > 0 and grid.has(Vector2i(x - 1, y)) and r.randf() < 0.52:
				copied = int(grid[Vector2i(x - 1, y)])
			elif y > 0 and grid.has(Vector2i(x, y - 1)) and r.randf() < 0.52:
				copied = int(grid[Vector2i(x, y - 1)])
			grid[Vector2i(x, y)] = copied if copied >= 0 \
				else r.randi_range(0, types - 1)
	# No floaters at the start: everything hangs from the top row.
	var anchored: Dictionary = _anchored()
	for k in grid.keys():
		if not anchored.has(k):
			grid.erase(k)
	fizz_dots.clear()
	for i in 46:
		fizz_dots.append({"x": r.randf(), "y": r.randf(),
			"s": r.randf_range(0.05, 0.14), "r": r.randf_range(2.5, 6.0)})
	current = _pick_bubble()
	next_b = _pick_bubble()
	aim_angle = -PI / 2.0
	aiming = false

func _pick_bubble() -> int:
	var present: Array = []
	for k in grid.keys():
		var t: int = int(grid[k])
		if not present.has(t):
			present.append(t)
	if not present.is_empty() and rng.randf() < 0.88:
		return int(present[rng.randi_range(0, present.size() - 1)])
	return rng.randi_range(0, types - 1)

func _neighbours(p: Vector2i) -> Array:
	var odd: bool = p.y % 2 == 1
	var dirs: Array = [Vector2i(1, 0), Vector2i(-1, 0),
		Vector2i(0, -1), Vector2i(0, 1),
		Vector2i(1 if odd else -1, -1), Vector2i(1 if odd else -1, 1)]
	var out: Array = []
	for d in dirs:
		var np: Vector2i = p + (d as Vector2i)
		if np.x >= 0 and np.y >= 0 and np.x < COLS and grid.has(np):
			out.append(np)
	return out

func _cluster(start: Vector2i, type: int) -> Array:
	var seen: Dictionary = {start: true}
	var stack: Array = [start]
	var out: Array = []
	while not stack.is_empty():
		var p: Vector2i = stack.pop_back()
		out.append(p)
		for nb in _neighbours(p):
			if not seen.has(nb) and int(grid[nb]) == type:
				seen[nb] = true
				stack.append(nb)
	return out

func _anchored() -> Dictionary:
	var seen: Dictionary = {}
	var stack: Array = []
	for k in grid.keys():
		if (k as Vector2i).y == 0:
			seen[k] = true
			stack.append(k)
	while not stack.is_empty():
		var p: Vector2i = stack.pop_back()
		for nb in _neighbours(p):
			if not seen.has(nb):
				seen[nb] = true
				stack.append(nb)
	return seen

func press(pos: Vector2) -> void:
	if not flying.is_empty():
		return
	aiming = true
	_update_aim(pos)

func drag(pos: Vector2, _rel: Vector2) -> void:
	if aiming:
		_update_aim(pos)

func release(_pos: Vector2) -> void:
	if aiming and flying.is_empty():
		_shoot()
	aiming = false

func _update_aim(pos: Vector2) -> void:
	var d: Vector2 = pos - _shooter()
	if d.length() > 24.0:
		aim_angle = clampf(d.angle(), -PI + 0.28, -0.28)

func _shoot() -> void:
	flying = {"p": _shooter(),
		"v": Vector2(cos(aim_angle), sin(aim_angle)) * 1260.0,
		"type": current}
	current = next_b
	next_b = _pick_bubble()
	shots += 1
	sfx("shoot", 1.12)
	burst(_shooter() + Vector2(0, 34), accent2(), 8, 150.0)

func tick_game(delta: float) -> void:
	# Pressure eases toward its target, so the field visibly rises
	# with the fizz and drops back when a big pop vents it.
	pressure = move_toward(pressure, pressure_target, delta * 26.0)
	if shake_t > 0.0:
		shake_t -= delta
	if flying.is_empty():
		_check_end()
		return
	var steps: int = 4
	for s in steps:
		if flying.is_empty() or state != ST_PLAYING:
			return
		var p: Vector2 = flying["p"]
		var v: Vector2 = flying["v"]
		p += v * delta / float(steps)
		var r: float = cell * 0.48
		if p.x < origin.x + r:
			p.x = origin.x + r
			v.x = absf(v.x)
			sfx("bounce", 1.3)
		if p.x > origin.x + cell * (COLS + 0.5) - r:
			p.x = origin.x + cell * (COLS + 0.5) - r
			v.x = -absf(v.x)
			sfx("bounce", 1.3)
		flying["p"] = p
		flying["v"] = v
		var hit: bool = p.y <= origin.y - _lift() + r
		if not hit:
			for k in grid.keys():
				if p.distance_to(_center(k)) < cell * 0.92:
					hit = true
					break
		if hit:
			_land(p)
			return

func _land(p: Vector2) -> void:
	var type: int = int(flying["type"])
	flying.clear()
	var best := Vector2i(-1, -1)
	var best_d: float = 1e12
	for y in rows_max:
		var n: int = COLS - (1 if y % 2 == 1 else 0)
		for x in n:
			var cpos := Vector2i(x, y)
			if grid.has(cpos):
				continue
			var d: float = p.distance_squared_to(_center(cpos))
			if d < best_d:
				best_d = d
				best = cpos
	if best.x < 0:
		return
	grid[best] = type
	sfx("hit", 1.35)
	var cluster: Array = _cluster(best, type)
	var popped: int = 0
	if cluster.size() >= 3:
		for cpos in cluster:
			burst(_center(cpos), bubble_cols[type], 10, 250.0)
			grid.erase(cpos)
		popped = cluster.size()
		add_score(cluster.size() * 40, _center(best), bubble_cols[type])
		sfx("pop", 0.95 + float(cluster.size()) * 0.04)
		buzz(22)
		popped += _float_up_cutoffs()
		# Venting: big groups let off real pressure.
		var vent: float = 4.0
		if popped >= 9:
			vent = 30.0
		elif popped >= 6:
			vent = 22.0
		elif popped >= 4:
			vent = 11.0
		pressure_target = clampf(pressure_target - vent, 0.0, 100.0)
		if vent >= 11.0:
			popup(Vector2(W() / 2.0, 880.0), "Pressure vented!",
				Color(0.55, 1.0, 0.85))
			sfx("success", 1.2)
			burst(Vector2(W() / 2.0, cap_y + 30.0), accent2(), 18, 260.0)
	else:
		# A miss shakes the bottle: pressure jumps extra.
		pressure_target = clampf(pressure_target + 14.0, 0.0, 100.0)
		shake_t = 0.55
		do_shake(6.0)
		buzz(45)
		sfx("fail", 1.3)
		popup(Vector2(W() / 2.0, 806.0), "Shaken! Pressure up",
			Color(1.0, 0.62, 0.50))
	# The fizz itself pushes the field up every few shots.
	if state == ST_PLAYING and shots % 4 == 0 and not grid.is_empty():
		pressure_target = clampf(pressure_target + 16.0, 0.0, 100.0)
		popup(Vector2(W() / 2.0, 758.0), "Fizz pushes up!",
			Color(0.80, 0.92, 1.0))
		sfx("bounce", 0.7)
		for i in 10:
			burst(Vector2(origin.x + rng.randf() * cell * (COLS + 0.5),
				origin.y + cell * 3.0), Color(1, 1, 1, 0.8), 3, 120.0)
	_check_end()

# Cut-off bubbles are fizzy: they float up and burst for bonus.
func _float_up_cutoffs() -> int:
	var anchored: Dictionary = _anchored()
	var freed: int = 0
	for k in grid.keys():
		if not anchored.has(k):
			burst(_center(k), bubble_cols[int(grid[k])], 7, 190.0)
			grid.erase(k)
			freed += 1
	if freed > 0:
		add_score(freed * 40, Vector2(W() / 2.0, 660.0), accent2())
		popup(Vector2(W() / 2.0, 676.0), "Floated up +%d" % (freed * 40),
			accent2())
		sfx("collect", 1.0)
	return freed

func _check_end() -> void:
	if state != ST_PLAYING:
		return
	if grid.is_empty():
		add_score(500 + maxi(0, shots_limit - shots) * 20,
			Vector2(W() / 2.0, 700.0), accent())
		game_over(true, "Bottle cleared in %d shots — cap sealed tight!" % shots)
		return
	if score >= score_target:
		add_score(300 + maxi(0, shots_limit - shots) * 15,
			Vector2(W() / 2.0, 700.0), accent())
		game_over(true, "Target reached in %d shots. Cap sealed, fizz contained!" % shots)
		return
	if pressure >= 99.5:
		game_over(false, "The bottle blew! Pressure hit the cap. Pop big groups to vent it.")
		return
	for k in grid.keys():
		if _center(k).y > _shooter().y - 84.0:
			game_over(false, "The field swamped the soda cannon!")
			return
		if _center(k).y - cell * 0.47 < cap_y:
			game_over(false, "Bubbles crossed the cap line — soda everywhere!")
			return
	if shots >= shots_limit and flying.is_empty():
		game_over(false, "Out of bubbles. Score %d / %d — vent pressure with bigger pops." \
			% [score, score_target])

func hud_text() -> String:
	return "Lv %d Fizz %d%%" % [level, int(round(pressure))]

# ------------------------------------------------------------ drawing
func _draw_bubble(c: Control, center: Vector2, type: int, r: float) -> void:
	var colr: Color = bubble_cols[type]
	c.draw_circle(center, r * 1.18, Color(colr, 0.18))
	c.draw_circle(center, r, colr)
	c.draw_arc(center, r, 0, TAU, 36, Color(1, 1, 1, 0.65), 2.5, true)
	# Inner fizz dots.
	for k in 3:
		var a: float = time_alive * 1.7 + float(k) * 2.1 + center.x * 0.03
		var fp: Vector2 = center + Vector2(cos(a) * r * 0.45,
			sin(a * 1.3) * r * 0.40)
		c.draw_circle(fp, r * 0.11, Color(1, 1, 1, 0.45))
	c.draw_circle(center + Vector2(-r * 0.34, -r * 0.38), r * 0.26,
		Color(1, 1, 1, 0.70))
	match type:
		0:  # cherry: twin dots + stem
			c.draw_circle(center + Vector2(-r * 0.20, r * 0.16), r * 0.24,
				Color(1, 1, 1, 0.90))
			c.draw_circle(center + Vector2(r * 0.24, r * 0.26), r * 0.20,
				Color(1, 1, 1, 0.90))
			c.draw_line(center + Vector2(-r * 0.20, r * 0.0),
				center + Vector2(r * 0.22, -r * 0.42), Color(1, 1, 1, 0.9), 3.5, true)
		1:  # orange slice
			c.draw_arc(center, r * 0.42, 0, TAU, 24, Color(1, 1, 1, 0.9), 4.0, true)
			for k in 3:
				var a2: float = float(k) * TAU / 3.0 + 0.5
				c.draw_line(center, center + Vector2(cos(a2), sin(a2)) * r * 0.42,
					Color(1, 1, 1, 0.9), 3.5, true)
		2:  # lemon wedge
			c.draw_polygon(PackedVector2Array([
				center + Vector2(-r * 0.42, r * 0.30),
				center + Vector2(r * 0.42, r * 0.30),
				center + Vector2(0, -r * 0.44)]),
				PackedColorArray([Color(1, 1, 1, 0.90)]))
		3:  # lime leaf
			c.draw_polygon(PackedVector2Array([
				center + Vector2(0, -r * 0.46), center + Vector2(r * 0.36, 0),
				center + Vector2(0, r * 0.46), center + Vector2(-r * 0.36, 0)]),
				PackedColorArray([Color(1, 1, 1, 0.90)]))
			c.draw_line(center + Vector2(0, -r * 0.46),
				center + Vector2(0, r * 0.46), colr, 3.5, true)
		_:  # grape bunch
			for off in [Vector2(-r * 0.22, -r * 0.10), Vector2(r * 0.22, -r * 0.10),
					Vector2(0, r * 0.14), Vector2(-r * 0.20, r * 0.36),
					Vector2(r * 0.20, r * 0.36)]:
				c.draw_circle(center + (off as Vector2), r * 0.19,
					Color(1, 1, 1, 0.90))

func draw_game(c: Control) -> void:
	_layout()
	var field_w: float = cell * (COLS + 0.5)
	var bottle_x0: float = origin.x - 22.0
	var bottle_x1: float = origin.x + field_w + 22.0
	var wobble: float = sin(time_alive * 42.0) * 5.0 if shake_t > 0.0 else 0.0
	# Factory backdrop: pipes and crates behind the bottle.
	for k in 3:
		var px: float = 60.0 + float(k) * (W() - 120.0) / 2.0
		rrect(c, Rect2(px - 16, 640, 32, 430), 12, Color(0.14, 0.20, 0.38, 0.8),
			Color(1, 1, 1, 0.14), 2)
	for k in 4:
		var cx2: float = 46.0 + float(k) * (W() - 92.0) / 3.0
		rrect(c, Rect2(cx2 - 42, H() - 118, 84, 84), 10,
			Color(0.42, 0.30, 0.18, 0.9), Color(0.24, 0.16, 0.09), 3)
		c.draw_line(Vector2(cx2 - 42, H() - 118), Vector2(cx2 + 42, H() - 34),
			Color(0.24, 0.16, 0.09), 4.0, true)
		c.draw_line(Vector2(cx2 + 42, H() - 118), Vector2(cx2 - 42, H() - 34),
			Color(0.24, 0.16, 0.09), 4.0, true)
	c.draw_rect(Rect2(0, H() - 34, W(), 34), Color(0.10, 0.10, 0.22, 0.95))
	# Goal card with score target + pressure meter.
	var bar := Rect2(28.0, 104.0, W() - 56.0, 78.0)
	rrect(c, bar, 20, panel_col(), Color(1, 1, 1, 0.30), 2)
	dtext(c, "Target %d  •  Shots %d" % [score_target, maxi(0, shots_limit - shots)],
		Vector2(W() / 2.0, bar.position.y + 24.0), 28, ink())
	var meter := Rect2(bar.position + Vector2(26, 46), Vector2(bar.size.x - 264, 20))
	rrect(c, meter, 10, Color(0.10, 0.12, 0.26), Color(1, 1, 1, 0.4), 2)
	var pf: float = clampf(pressure / 100.0, 0.0, 1.0)
	var pcol: Color = Color(0.35, 0.90, 0.55).lerp(Color(0.98, 0.30, 0.25), pf)
	if pf > 0.02:
		rrect(c, Rect2(meter.position + Vector2(3, 3),
			Vector2((meter.size.x - 6.0) * pf, meter.size.y - 6.0)), 8, pcol)
	dtext(c, "PRESSURE %d%%" % int(round(pressure)),
		Vector2(bar.position.x + bar.size.x - 108.0, bar.position.y + 56.0),
		24, pcol.lightened(0.25))
	# The bottle: neck, shoulders, body, cap.
	var neck_hw: float = 92.0
	var cxm: float = W() / 2.0 + wobble
	var shoulder_y: float = cap_y + 54.0
	var body_top: float = cap_y + 110.0
	var body_bot: float = H() - 150.0
	var glass := Color(0.65, 0.88, 1.0, 0.13)
	var glass_edge := Color(0.80, 0.93, 1.0, 0.55)
	var bottle := PackedVector2Array([
		Vector2(cxm - neck_hw, cap_y - 6), Vector2(cxm + neck_hw, cap_y - 6),
		Vector2(cxm + neck_hw, shoulder_y),
		Vector2(bottle_x1 + wobble, body_top),
		Vector2(bottle_x1 + wobble, body_bot - 40),
		Vector2(bottle_x1 - 44 + wobble, body_bot),
		Vector2(bottle_x0 + 44 + wobble, body_bot),
		Vector2(bottle_x0 + wobble, body_bot - 40),
		Vector2(bottle_x0 + wobble, body_top),
		Vector2(cxm - neck_hw, shoulder_y)])
	c.draw_polygon(bottle, PackedColorArray([glass]))
	for k in bottle.size():
		c.draw_line(bottle[k], bottle[(k + 1) % bottle.size()], glass_edge, 4.0, true)
	# Soda liquid tint in the body + rising fizz dots.
	c.draw_rect(Rect2(bottle_x0 + 6 + wobble, body_top + 30,
		bottle_x1 - bottle_x0 - 12, body_bot - body_top - 44),
		Color(0.85, 0.35, 0.30, 0.10))
	for fd in fizz_dots:
		var fx: float = bottle_x0 + 26.0 + float(fd["x"]) * (bottle_x1 - bottle_x0 - 52.0) + wobble
		var fy: float = body_bot - 30.0 - fmod(float(fd["y"]) +
			time_alive * float(fd["s"]), 1.0) * (body_bot - body_top - 60.0)
		c.draw_circle(Vector2(fx, fy), float(fd["r"]), Color(1, 1, 1, 0.35))
	# Cap, rattling harder as pressure climbs.
	var rattle: float = sin(time_alive * (10.0 + pressure * 0.35)) \
		* (1.0 + pressure * 0.045)
	var cap_rect := Rect2(cxm - neck_hw - 12 + rattle, cap_y - 58,
		(neck_hw + 12) * 2, 54)
	rrect(c, cap_rect, 12, Color(0.92, 0.30, 0.28), Color(1, 1, 1, 0.7), 3)
	for k in 9:
		var rx: float = cap_rect.position.x + 18.0 + float(k) * (cap_rect.size.x - 36.0) / 8.0
		c.draw_line(Vector2(rx, cap_rect.position.y + 8),
			Vector2(rx, cap_rect.position.y + cap_rect.size.y - 8),
			Color(0.62, 0.16, 0.15), 5.0, true)
	dtext(c, "FIZZ!", cap_rect.get_center(), 30, Color(1, 1, 1, 0.95))
	# Cap danger line across the neck.
	var x: float = cxm - neck_hw - 30.0
	while x < cxm + neck_hw + 30.0:
		c.draw_line(Vector2(x, cap_y), Vector2(minf(x + 24.0, cxm + neck_hw + 30.0), cap_y),
			Color(1.0, 0.42, 0.36, 0.9), 4.0, true)
		x += 40.0
	rrect(c, Rect2(cxm + neck_hw + 11.0, cap_y - 18.0, 150.0, 36.0), 18,
		Color(0, 0, 0, 0.55))
	dtext(c, "CAP LINE", Vector2(cxm + neck_hw + 86.0, cap_y), 26,
		Color(1.0, 0.58, 0.50))
	# Bubbles.
	for k in grid.keys():
		_draw_bubble(c, _center(k) + Vector2(wobble, 0), int(grid[k]), cell * 0.47)
	# Aim guide with one wall bounce.
	if aiming and flying.is_empty():
		var p: Vector2 = _shooter()
		var v := Vector2(cos(aim_angle), sin(aim_angle))
		var r: float = cell * 0.48
		for i in range(1, 17):
			p += v * 42.0
			if p.x < origin.x + r:
				p.x = origin.x + r + (origin.x + r - p.x)
				v.x = absf(v.x)
			if p.x > origin.x + field_w - r:
				p.x = origin.x + field_w - r - (p.x - (origin.x + field_w - r))
				v.x = -absf(v.x)
			if p.y < cap_y + 16.0:
				break
			c.draw_circle(p, maxf(2.6, 6.0 - float(i) * 0.22),
				Color(1.0, 0.94, 0.62, 0.62 - float(i) * 0.03))
	if not flying.is_empty():
		_draw_bubble(c, flying["p"], int(flying["type"]), cell * 0.47)
	# Soda cannon shooter on its factory base.
	var sh: Vector2 = _shooter()
	var dir := Vector2(cos(aim_angle), sin(aim_angle))
	rrect(c, Rect2(sh + Vector2(-86, 44), Vector2(172, 96)), 22,
		Color(0.20, 0.26, 0.48), Color(1, 1, 1, 0.5), 3)
	dtext(c, "SODA", sh + Vector2(0, 84), 30, accent2())
	c.draw_line(sh + Vector2(0, 48), sh + dir * 58.0, Color(0.55, 0.60, 0.72), 20.0, true)
	c.draw_line(sh + Vector2(0, 48), sh + dir * 58.0, Color(0.85, 0.90, 1.0), 9.0, true)
	c.draw_circle(sh + dir * 62.0, 13.0, accent())
	if flying.is_empty():
		_draw_bubble(c, sh, current, cell * 0.47)
		dtext(c, flavour_names[current], sh + Vector2(0, -cell * 0.78), 27,
			bubble_cols[current].lightened(0.45))
	# Next bubble + shots left.
	var next_pos := Vector2(sh.x + 202.0, sh.y + 40.0)
	rrect(c, Rect2(next_pos + Vector2(-46, -46), Vector2(92, 104)), 22,
		Color(0.65, 0.88, 1.0, 0.16), Color(1, 1, 1, 0.45), 2)
	_draw_bubble(c, next_pos + Vector2(0, 10), next_b, cell * 0.36)
	dtext(c, "Next", next_pos + Vector2(0, -68), 26, Color(1, 1, 1, 0.88), false)
	var left_pos := Vector2(sh.x - 202.0, sh.y + 40.0)
	dtext(c, "Shots", left_pos + Vector2(0, -42), 26, Color(1, 1, 1, 0.88), false)
	dtext(c, str(maxi(0, shots_limit - shots)), left_pos + Vector2(0, 4), 52,
		Color(1.0, 0.62, 0.55) if shots_limit - shots <= 5 else ink())
	dtext(c, "left", left_pos + Vector2(0, 46), 26, Color(1, 1, 1, 0.95), false)

func selftest_step(i: int) -> void:
	# Bot: every 8 steps, simulate reachable landing cells and shoot
	# the one whose true cluster is largest (big pops vent pressure).
	if i % 8 != 3 or not flying.is_empty():
		return
	var sh: Vector2 = _shooter()
	var best_angle: float = -PI / 2.0
	var best_value: float = -1e12
	for y in 12:
		var n: int = COLS - (1 if y % 2 == 1 else 0)
		for x in n:
			var cpos := Vector2i(x, y)
			if grid.has(cpos):
				continue
			if y > 0 and _neighbours(cpos).is_empty():
				continue
			var target: Vector2 = _center(cpos)
			var ang: float = (target - sh).angle()
			if ang < -PI + 0.55 or ang > -0.55:
				continue
			grid[cpos] = current
			var cluster: Array = _cluster(cpos, current)
			grid.erase(cpos)
			var value: float = float(cluster.size()) * 100.0 \
				- sh.distance_to(target) * 0.05
			if cluster.size() < 3:
				value -= 320.0  # a miss shakes the bottle
			value -= absf(ang + PI / 2.0) * 160.0
			for s in range(1, 11):
				var q: Vector2 = sh.lerp(target, float(s) / 12.0)
				for k in grid.keys():
					if q.distance_to(_center(k)) < cell * 0.80:
						value -= 420.0
						break
			if value > best_value:
				best_value = value
				best_angle = ang
	press(sh + Vector2(cos(best_angle), sin(best_angle)) * 220.0)
	release(sh + Vector2(cos(best_angle), sin(best_angle)) * 220.0)

# Menu motif (extracted verbatim from core draw_menu_art, "sodabottle" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	# soda bottle with rattling cap, fizzy bubbles and a label
	var sb_wob: float = sin(time_alive * 9.0) * 3.0
	var sb_bottle := PackedVector2Array([
		center + Vector2(-34 + sb_wob, -78),
		center + Vector2(34 + sb_wob, -78),
		center + Vector2(34 + sb_wob, -34),
		center + Vector2(74 + sb_wob, 6),
		center + Vector2(74 + sb_wob, 92),
		center + Vector2(48 + sb_wob, 112),
		center + Vector2(-48 + sb_wob, 112),
		center + Vector2(-74 + sb_wob, 92),
		center + Vector2(-74 + sb_wob, 6),
		center + Vector2(-34 + sb_wob, -34)])
	c.draw_polygon(sb_bottle, PackedColorArray([Color(0.72, 0.90, 1.0, 0.30)]))
	for sb_i in sb_bottle.size():
		c.draw_line(sb_bottle[sb_i], sb_bottle[(sb_i + 1) % sb_bottle.size()],
			Color(0.85, 0.95, 1.0, 0.85), 4.0, true)
	rrect(c, Rect2(center + Vector2(-66 + sb_wob, 18), Vector2(132, 82)),
		16, Color(0.88, 0.36, 0.30, 0.55))
	var sb_cols: Array[Color] = [Color(0.95, 0.30, 0.38),
		Color(0.98, 0.62, 0.16), Color(0.98, 0.85, 0.25),
		Color(0.35, 0.85, 0.45), Color(0.62, 0.45, 0.98)]
	var sb_spots: Array = [Vector2(-38, 34), Vector2(4, 26),
		Vector2(42, 38), Vector2(-20, 68), Vector2(26, 74),
		Vector2(-46, 84), Vector2(0, -52)]
	for sb_i in sb_spots.size():
		var sb_rise: float = fmod(time_alive * 22.0 + float(sb_i) * 17.0, 26.0)
		var sb_p: Vector2 = center + (sb_spots[sb_i] as Vector2) \
			+ Vector2(sb_wob, -sb_rise * 0.35)
		var sb_r: float = 21.0 - float(sb_i % 3) * 3.0
		c.draw_circle(sb_p, sb_r, sb_cols[sb_i % sb_cols.size()])
		c.draw_arc(sb_p, sb_r, 0, TAU, 28, Color(1, 1, 1, 0.65), 2.5, true)
		c.draw_circle(sb_p + Vector2(-sb_r * 0.34, -sb_r * 0.38),
			sb_r * 0.26, Color(1, 1, 1, 0.70))
	rrect(c, Rect2(center + Vector2(-58 + sb_wob, 52), Vector2(116, 40)),
		12, Color(0.98, 0.96, 0.90), Color(1, 1, 1, 0.7), 2)
	dtext(c, "FIZZ!", center + Vector2(sb_wob, 72), 30,
		Color(0.88, 0.28, 0.24))
	var sb_cap := Rect2(center + Vector2(-46 + sb_wob * 1.6, -112),
		Vector2(92, 36))
	rrect(c, sb_cap, 9, Color(0.92, 0.30, 0.28), Color(1, 1, 1, 0.8), 3)
	for sb_i in 6:
		var sb_rx: float = sb_cap.position.x + 12.0 + float(sb_i) * 14.0
		c.draw_line(Vector2(sb_rx, sb_cap.position.y + 6),
			Vector2(sb_rx, sb_cap.position.y + 30),
			Color(0.62, 0.16, 0.15), 4.0, true)
	for sb_i in 5:
		var sb_a: float = time_alive * 2.4 + float(sb_i) * TAU / 5.0
		var sb_fp: Vector2 = center + Vector2(cos(sb_a) * 104.0,
			-58.0 + sin(sb_a * 1.7) * 30.0)
		c.draw_circle(sb_fp, 7.0, Color(1, 1, 1, 0.75))
	c.draw_polygon(star_points(center + Vector2(-102, 84), 16, 7.5),
		PackedColorArray([accent()]))
	c.draw_polygon(star_points(center + Vector2(104, -92), 14, 6.5),
		PackedColorArray([accent2()]))
