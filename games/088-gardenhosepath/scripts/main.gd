# Garden Hose Path — lay one self-avoiding hose from the garden tap so it
# passes through every flower bed, within the hose length you have. Rocks
# block the way and the hose can never cross itself; drag back over your
# own line to undo. Press WATER and watch the flow run — dry beds cost one
# of three tankfuls. Every board is generated around a stored solution
# path and validated, so a route always exists.
extends "res://scripts/core.gd"

var cols: int = 6
var rows: int = 8
var cell: float = 80.0
var origin := Vector2.ZERO
var tap_cell := Vector2i(0, 7)
var solution: Array = []     # guaranteed route cells (Vector2i), tap first
var beds: Array = []         # flower bed cells, all on the solution
var rocks: Dictionary = {}   # Vector2i -> true, never on the solution
var path: Array = []         # player's hose, starts at the tap
var length_limit: int = 24
var tank: int = 3            # waterings left
var scored_beds: Dictionary = {}
var bloomed: Dictionary = {}
var drawing: bool = false
var flowing: bool = false
var flow_t: float = 0.0     # cells travelled by the water front
var flow_checked: int = -1
var msg: String = ""
var msg_t: float = 0.0
var cross_warn_t: float = 0.0
var bot_idx: int = 0
var bot_t: int = 0

var bed_cols: Array[Color] = [Color(1.0, 0.45, 0.65), Color(0.98, 0.55, 0.20),
	Color(0.75, 0.50, 0.98), Color(1.0, 0.80, 0.30), Color(0.95, 0.35, 0.38),
	Color(0.45, 0.75, 1.0)]

func game_config() -> Dictionary:
	return {
		"title": "Garden Hose Path",
		"subtitle": "One hose. Every flower bed. No crossings.",
		"howto": "Drag from the garden tap to lay your hose, cell by cell. The hose must pass through EVERY flower bed, it cannot cross itself, rocks block the way, and you only have so much hose — watch the length meter.\n\nDrag back over your own hose to undo the tail, or use the Undo and Clear buttons.\n\nPress WATER to turn the tap on. If every bed gets wet, the garden blooms. If some beds stay dry you lose one of your three tankfuls — run dry and the garden wilts!",
		"hint": "Drag the hose through every bed",
		"motif": "gardenhose",
		"has_levels": true,
		"bg_top": Color(0.075, 0.278, 0.165), "bg_bot": Color(0.043, 0.180, 0.106),
		"accent": Color(0.450, 0.900, 0.350), "accent2": Color(0.290, 0.780, 0.980),
		"panel": Color(0.051, 0.188, 0.110, 0.94),
	}

# ---------------------------------------------------------------- layout
func _layout() -> void:
	var top := 282.0
	var bottom := 958.0
	cell = minf((720.0 - 56.0) / float(cols), (bottom - top) / float(rows))
	origin = Vector2((720.0 - cell * cols) / 2.0, top + (bottom - top - cell * rows) / 2.0)

func _center(p: Vector2i) -> Vector2:
	return origin + Vector2((p.x + 0.5) * cell, (p.y + 0.5) * cell)

func _cell_at(pos: Vector2) -> Vector2i:
	var gx := int(floor((pos.x - origin.x) / cell))
	var gy := int(floor((pos.y - origin.y) / cell))
	if gx < 0 or gy < 0 or gx >= cols or gy >= rows:
		return Vector2i(-1, -1)
	return Vector2i(gx, gy)

func _button_rect(i: int) -> Rect2:
	# 0 undo, 1 clear, 2 water
	var y := 1076.0
	if i == 0:
		return Rect2(26, y, 158, 92)
	if i == 1:
		return Rect2(200, y, 158, 92)
	return Rect2(374, y, 720.0 - 400, 92)

func _say(text: String) -> void:
	msg = text
	msg_t = 2.6

# ---------------------------------------------------------------- setup
func reset_game() -> void:
	cols = mini(5 + level, 7)
	rows = mini(7 + level, 9)
	_layout()
	tank = 3
	scored_beds.clear()
	bloomed.clear()
	drawing = false
	flowing = false
	flow_t = 0.0
	flow_checked = -1
	msg = ""
	msg_t = 0.0
	cross_warn_t = 0.0
	bot_idx = 0
	bot_t = 0
	_generate()

func _generate() -> void:
	var r := RandomNumberGenerator.new()
	r.seed = 8800 + level * 977
	tap_cell = Vector2i(0, rows - 1)
	var target_cells := mini(15 + level * 2, cols * rows - 14)
	solution = _make_solution(r, target_cells)
	# flower beds spread along the guaranteed route, the last one at its end
	beds.clear()
	var bed_count := mini(4 + level, 9)
	for g in bed_count:
		var idx := int(float(solution.size() - 1) * float(g + 1) / float(bed_count))
		idx = clampi(idx, 2, solution.size() - 1)
		if not beds.has(solution[idx]):
			beds.append(solution[idx])
	# rocks never sit on the guaranteed route
	var on_solution := {}
	for p in solution:
		on_solution[p] = true
	rocks.clear()
	var rock_goal := mini(3 + level, 11)
	var tries := 0
	while rocks.size() < rock_goal and tries < 400:
		tries += 1
		var p := Vector2i(r.randi_range(0, cols - 1), r.randi_range(0, rows - 1))
		if on_solution.has(p) or rocks.has(p):
			continue
		rocks[p] = true
	var slack := maxi(2, 7 - level)
	length_limit = (solution.size() - 1) + slack
	path = [tap_cell]
	if not _validate_solution():
		# should never happen; fall back to a plain serpentine that is
		# valid by construction rather than ship an unsolvable board
		_fallback_board()

func _validate_solution() -> bool:
	# the stored route must be a simple, adjacent, rock-free path from the
	# tap through every bed, inside the hose length limit
	if solution.size() < 3 or solution[0] != tap_cell:
		return false
	if solution.size() - 1 > length_limit:
		return false
	var seen := {}
	for i in solution.size():
		var p: Vector2i = solution[i]
		if p.x < 0 or p.y < 0 or p.x >= cols or p.y >= rows:
			return false
		if seen.has(p) or rocks.has(p):
			return false
		seen[p] = true
		if i > 0:
			var q: Vector2i = solution[i - 1]
			if absi(p.x - q.x) + absi(p.y - q.y) != 1:
				return false
	for b in beds:
		if not seen.has(b):
			return false
	return true

func _fallback_board() -> void:
	solution.clear()
	for y in range(rows - 1, -1, -1):
		var row_i := rows - 1 - y
		if row_i % 2 == 0:
			for x in cols:
				solution.append(Vector2i(x, y))
		else:
			for x in range(cols - 1, -1, -1):
				solution.append(Vector2i(x, y))
	solution = solution.slice(0, mini(20, solution.size()))
	beds.clear()
	for g in 5:
		var idx := int(float(solution.size() - 1) * float(g + 1) / 5.0)
		if not beds.has(solution[idx]):
			beds.append(solution[idx])
	rocks.clear()
	length_limit = solution.size() - 1 + 4
	path = [tap_cell]

func _make_solution(r: RandomNumberGenerator, target_cells: int) -> Array:
	# randomised depth-first search for a self-avoiding path of the target
	# length; neighbours with fewer onward moves go first (Warnsdorff),
	# which keeps the hose from painting itself into a corner
	for attempt in 24:
		var visited := {tap_cell: true}
		var walk: Array = [tap_cell]
		var budget := [60000]
		if _dfs(r, tap_cell, target_cells, visited, walk, budget):
			return walk.duplicate()
	# last resort: whatever the longest walk found was is not kept, so use
	# a short L-shaped route that always fits the board
	var walk2: Array = [tap_cell]
	var p := tap_cell
	while p.y > 1:
		p = Vector2i(p.x, p.y - 1)
		walk2.append(p)
	while p.x < cols - 2:
		p = Vector2i(p.x + 1, p.y)
		walk2.append(p)
	return walk2

func _dfs(r: RandomNumberGenerator, pos: Vector2i, target: int,
		visited: Dictionary, walk: Array, budget: Array) -> bool:
	if walk.size() >= target:
		return true
	if int(budget[0]) <= 0:
		return false
	budget[0] = int(budget[0]) - 1
	var dirs: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
	# shuffle, then stable-sort by onward degree (fewest first)
	for i in range(dirs.size() - 1, 0, -1):
		var j := r.randi_range(0, i)
		var tmp: Vector2i = dirs[i]
		dirs[i] = dirs[j]
		dirs[j] = tmp
	var cands: Array = []
	for d in dirs:
		var np: Vector2i = pos + d
		if np.x < 0 or np.y < 0 or np.x >= cols or np.y >= rows:
			continue
		if visited.has(np):
			continue
		var degree := 0
		for d2 in dirs:
			var q: Vector2i = np + d2
			if q.x >= 0 and q.y >= 0 and q.x < cols and q.y < rows and not visited.has(q):
				degree += 1
		cands.append([degree, np])
	cands.sort_custom(func(a: Array, b: Array) -> bool: return int(a[0]) < int(b[0]))
	for cand in cands:
		var np2: Vector2i = cand[1]
		visited[np2] = true
		walk.append(np2)
		if _dfs(r, np2, target, visited, walk, budget):
			return true
		walk.pop_back()
		visited.erase(np2)
	return false

# ---------------------------------------------------------------- play
func _beds_in_path() -> int:
	var n := 0
	for b in beds:
		if path.has(b):
			n += 1
	return n

func _all_beds() -> bool:
	return _beds_in_path() >= beds.size()

func press(pos: Vector2) -> void:
	pos -= _scene_off()  # Patch Pass 4 viewport
	if flowing:
		return
	for i in 3:
		if _button_rect(i).grow(6.0).has_point(pos):
			if i == 0:
				if path.size() > 1:
					path.pop_back()
					sfx("tap", 0.9)
			elif i == 1:
				path = [tap_cell]
				sfx("tap", 0.75)
				_say("Hose coiled up. Lay it again!")
			else:
				_start_water()
			return
	var cp := _cell_at(pos)
	if cp.x < 0:
		return
	drawing = true
	_try_extend(cp, true)

func drag(pos: Vector2, _rel: Vector2) -> void:
	pos -= _scene_off()  # Patch Pass 4 viewport
	if not drawing or flowing:
		return
	var cp := _cell_at(pos)
	if cp.x < 0:
		return
	var guard := 0
	while path[path.size() - 1] != cp and guard < 40:
		guard += 1
		var end: Vector2i = path[path.size() - 1]
		var step := Vector2i(_signi(cp.x - end.x), 0)
		if absi(cp.y - end.y) > absi(cp.x - end.x):
			step = Vector2i(0, _signi(cp.y - end.y))
		if not _try_extend(end + step, false):
			var alt := Vector2i(0, _signi(cp.y - end.y)) if step.x != 0 \
				else Vector2i(_signi(cp.x - end.x), 0)
			if alt == Vector2i.ZERO or not _try_extend(end + alt, false):
				break

func release(_pos: Vector2) -> void:
	drawing = false

func _signi(v: int) -> int:
	return 1 if v > 0 else (-1 if v < 0 else 0)

func _try_extend(cp: Vector2i, from_press: bool) -> bool:
	if cp.x < 0 or cp.y < 0 or cp.x >= cols or cp.y >= rows:
		return false
	var idx := path.find(cp)
	if idx >= 0:
		if idx < path.size() - 1:
			# dragging back over the hose: undo the tail. A press landing
			# mid-hose does the same, so backtracking always works.
			path.resize(idx + 1)
			sfx("tap", 0.85)
		return true
	if rocks.has(cp):
		if from_press or cross_warn_t <= 0.0:
			_say("A rock blocks the hose there.")
			sfx("fail", 1.25)
			cross_warn_t = 1.2
		return false
	var end: Vector2i = path[path.size() - 1]
	if absi(cp.x - end.x) + absi(cp.y - end.y) != 1:
		if from_press:
			_say("Drag from the nozzle end of the hose.")
		return false
	if path.size() - 1 >= length_limit:
		if from_press or cross_warn_t <= 0.0:
			_say("Out of hose! Backtrack or clear.")
			sfx("fail", 1.15)
			cross_warn_t = 1.2
		return false
	# crossing check: cp is not on the path (handled above), so the new
	# segment cannot cross the hose — a simple path by construction
	path.append(cp)
	sfx("tap", 1.0 + mini(path.size(), 24) * 0.015)
	if beds.has(cp):
		if not scored_beds.has(cp):
			scored_beds[cp] = true
			add_score(25, _center(cp) + Vector2(0, cell * 0.62), accent())
		burst(_center(cp), Color(1.0, 0.62, 0.78), 10, 170.0)
		sfx("collect", 1.2)
		if _all_beds():
			_say("Every bed reached — press WATER!")
			sfx("success", 1.15)
		else:
			_say("Bed reached! %d of %d." % [_beds_in_path(), beds.size()])
	return true

func _start_water() -> void:
	if path.size() < 2:
		_say("Lay the hose first, then press WATER.")
		sfx("fail", 1.2)
		return
	flowing = true
	flow_t = 0.0
	flow_checked = -1
	bloomed.clear()
	sfx("shoot", 0.7)
	_say("Water flowing…")

func tick_game(delta: float) -> void:
	if msg_t > 0.0:
		msg_t -= delta
	if cross_warn_t > 0.0:
		cross_warn_t -= delta
	if not flowing:
		return
	flow_t += delta * 6.5
	var upto := mini(int(flow_t), path.size() - 1)
	while flow_checked < upto:
		flow_checked += 1
		_flow_reaches(path[flow_checked])
	if flow_t >= float(path.size() - 1) and state == ST_PLAYING:
		_finish_water()

func _flow_reaches(cp: Vector2i) -> void:
	if beds.has(cp) and not bloomed.has(cp):
		bloomed[cp] = true
		var bi := beds.find(cp)
		burst(_center(cp), bed_cols[bi % bed_cols.size()], 20, 260.0)
		burst(_center(cp), accent2(), 10, 180.0)
		sfx("pop", 1.25)
		buzz(18)

func _finish_water() -> void:
	flowing = false
	if _all_beds():
		var spare := length_limit - (path.size() - 1)
		var bonus := 400 + spare * 20 + tank * 100
		add_score(bonus, Vector2(720.0 / 2.0, 1032.0), accent2())
		game_over(true, "Every bed watered! %d hose to spare, %d tankful%s left. Bonus +%d." % [
			spare, tank, "" if tank == 1 else "s", bonus])
		return
	tank -= 1
	do_shake(7.0)
	buzz(60)
	sfx("fail", 0.95)
	var dry := beds.size() - _beds_in_path()
	if tank <= 0:
		game_over(false, "The tank is dry and %d bed%s stayed thirsty." % [
			dry, "" if dry == 1 else "s"])
	else:
		_say("%d bed%s still dry — %d tankful%s left." % [
			dry, "" if dry == 1 else "s", tank, "" if tank == 1 else "s"])

func hud_text() -> String:
	return "Lv%d Beds %d/%d" % [level, _beds_in_path(), beds.size()]

# ---------------------------------------------------------------- drawing
func _draw_flower(c: Control, center: Vector2, r: float, petal: Color) -> void:
	for k in 5:
		var a := -PI / 2.0 + float(k) * TAU / 5.0
		c.draw_circle(center + Vector2(cos(a), sin(a)) * r * 0.58, r * 0.52, petal)
	c.draw_circle(center, r * 0.42, Color(1.0, 0.88, 0.38))

func _draw_bed(c: Control, p: Vector2i, bi: int) -> void:
	var ctr := _center(p)
	var in_path: bool = path.has(p)
	var is_bloomed: bool = bloomed.has(p)
	# soil mound
	var soil := Rect2(ctr - Vector2(cell * 0.44, cell * 0.34), Vector2(cell * 0.88, cell * 0.68))
	rrect(c, soil, 16, Color(0.36, 0.24, 0.14), Color(0.24, 0.15, 0.08), 3)
	for k in 3:
		var fy := soil.position.y + soil.size.y * (0.30 + 0.22 * float(k))
		c.draw_line(Vector2(soil.position.x + 8, fy), Vector2(soil.position.x + soil.size.x - 8, fy),
			Color(0.24, 0.15, 0.08, 0.7), 4.0, true)
	var base: Color = bed_cols[bi % bed_cols.size()]
	var petal := base if (in_path or is_bloomed) else base.lerp(Color(0.55, 0.58, 0.52), 0.72)
	var fr := cell * (0.20 if is_bloomed else 0.155)
	var sway := sin(time_alive * 2.4 + float(bi) * 1.7) * 2.0
	for off in [Vector2(-0.24, 0.06), Vector2(0.0, -0.16), Vector2(0.24, 0.08)]:
		var fp := ctr + (off as Vector2) * cell + Vector2(sway, 0)
		c.draw_line(fp + Vector2(0, fr * 0.8), fp + Vector2(0, cell * 0.20),
			Color(0.22, 0.55, 0.28), 4.0, true)
		_draw_flower(c, fp, fr, petal)
	if in_path and not is_bloomed:
		c.draw_arc(ctr, cell * 0.47, 0, TAU, 40, Color(1.0, 0.85, 0.35, 0.85), 4.0, true)
	elif not in_path:
		# thirsty marker
		var mp := ctr + Vector2(cell * 0.34, -cell * 0.34)
		c.draw_circle(mp, cell * 0.13, Color(0.20, 0.55, 0.85, 0.92))
		c.draw_polygon(PackedVector2Array([mp + Vector2(-cell * 0.09, -cell * 0.05),
			mp + Vector2(0, -cell * 0.24), mp + Vector2(cell * 0.09, -cell * 0.05)]),
			PackedColorArray([Color(0.20, 0.55, 0.85, 0.92)]))

func _draw_rock(c: Control, center: Vector2) -> void:
	var r := cell * 0.40
	var pts := PackedVector2Array()
	var shape := [Vector2(-0.9, 0.55), Vector2(-0.75, -0.25), Vector2(-0.25, -0.85),
		Vector2(0.45, -0.70), Vector2(0.9, -0.05), Vector2(0.75, 0.60)]
	for o in shape:
		pts.append(center + (o as Vector2) * r)
	c.draw_polygon(pts, PackedColorArray([Color(0.52, 0.55, 0.59)]))
	c.draw_polygon(PackedVector2Array([center + Vector2(-0.25, -0.85) * r,
		center + Vector2(0.45, -0.70) * r, center + Vector2(0.10, -0.05) * r,
		center + Vector2(-0.45, -0.10) * r]), PackedColorArray([Color(0.69, 0.71, 0.75)]))
	c.draw_line(center + Vector2(-0.45, 0.30) * r, center + Vector2(0.35, 0.42) * r,
		Color(0.38, 0.40, 0.44), 4.0, true)
	c.draw_circle(center + Vector2(-0.55, -0.55) * r, r * 0.16, Color(0.35, 0.62, 0.32))

func _hose_points(upto: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	var whole := mini(int(floor(upto)), path.size() - 1)
	for i in whole + 1:
		pts.append(_center(path[i]))
	if whole < path.size() - 1:
		var t := upto - float(whole)
		pts.append(_center(path[whole]).lerp(_center(path[whole + 1]), t))
	return pts

func _draw_hose(c: Control) -> void:
	if path.size() >= 2:
		var pts := _hose_points(float(path.size() - 1))
		c.draw_polyline(pts, Color(0.08, 0.38, 0.18), cell * 0.40, true)
		c.draw_polyline(pts, Color(0.16, 0.62, 0.30), cell * 0.30, true)
		c.draw_polyline(pts, Color(0.42, 0.88, 0.52), cell * 0.12, true)
		for p in pts:
			c.draw_circle(p, cell * 0.15, Color(0.16, 0.62, 0.30))
	if flowing and path.size() >= 2:
		var wpts := _hose_points(flow_t)
		c.draw_polyline(wpts, Color(0.12, 0.55, 0.90), cell * 0.20, true)
		c.draw_polyline(wpts, Color(0.55, 0.88, 1.0), cell * 0.10, true)
		var head: Vector2 = wpts[wpts.size() - 1]
		c.draw_circle(head, cell * 0.20, Color(0.80, 0.95, 1.0, 0.95))
		for k in 5:
			var a := time_alive * 9.0 + float(k) * TAU / 5.0
			c.draw_circle(head + Vector2(cos(a), sin(a)) * cell * 0.30,
				4.5, Color(0.65, 0.90, 1.0, 0.85))
	elif path.size() >= 1:
		# brass nozzle at the hose end
		var end: Vector2 = _center(path[path.size() - 1])
		var pulse := 0.40 + 0.06 * sin(time_alive * 5.0)
		c.draw_arc(end, cell * pulse, 0, TAU, 36, Color(1, 1, 1, 0.85), 4.0, true)
		c.draw_circle(end, cell * 0.17, Color(0.85, 0.68, 0.25))
		c.draw_circle(end, cell * 0.10, Color(0.55, 0.40, 0.12))

func _draw_tap(c: Control) -> void:
	var tc := _center(tap_cell)
	# standpipe + faucet + wheel handle
	c.draw_line(tc + Vector2(-cell * 0.30, cell * 0.42), tc + Vector2(-cell * 0.30, -cell * 0.28),
		Color(0.55, 0.60, 0.66), cell * 0.16, true)
	c.draw_line(tc + Vector2(-cell * 0.30, -cell * 0.28), tc + Vector2(cell * 0.16, -cell * 0.28),
		Color(0.55, 0.60, 0.66), cell * 0.16, true)
	c.draw_line(tc + Vector2(cell * 0.16, -cell * 0.28), tc + Vector2(cell * 0.16, -cell * 0.05),
		Color(0.45, 0.50, 0.56), cell * 0.15, true)
	var wheel := tc + Vector2(-cell * 0.30, -cell * 0.46)
	c.draw_arc(wheel, cell * 0.17, 0, TAU, 28, Color(0.85, 0.30, 0.26), 6.0, true)
	for k in 3:
		var a := float(k) * PI / 3.0 + (time_alive * 2.0 if flowing else 0.4)
		c.draw_line(wheel - Vector2(cos(a), sin(a)) * cell * 0.17,
			wheel + Vector2(cos(a), sin(a)) * cell * 0.17, Color(0.85, 0.30, 0.26), 5.0, true)
	c.draw_circle(wheel, 6.0, Color(0.65, 0.20, 0.18))
	# hose coil at the base
	c.draw_arc(tc + Vector2(cell * 0.18, cell * 0.30), cell * 0.20, 0, TAU, 32,
		Color(0.16, 0.62, 0.30), 8.0, true)
	c.draw_arc(tc + Vector2(cell * 0.18, cell * 0.30), cell * 0.11, 0, TAU, 28,
		Color(0.42, 0.88, 0.52), 6.0, true)

# Patch Pass 4 viewport: fixed 720x1280 scene centred on tall/tablet
# screens. draw_game draws at +_scene_off(), press/drag/release
# subtract it, and burst/popup positions (scene coords) gain it here.
# Strict no-op at base size, where ox() == oy() == 0.
func _scene_off() -> Vector2:
	return Vector2(ox(), oy())
func burst(pos: Vector2, color: Color, count: int = 18,
		speed: float = 260.0) -> void:
	super.burst(pos + _scene_off(), color, count, speed)
func popup(pos: Vector2, text: String,
		color: Color = Color(1, 0.9, 0.4)) -> void:
	super.popup(pos + _scene_off(), text, color)

func draw_game(c: Control) -> void:
	c.draw_set_transform(scene_off(), 0.0, Vector2.ONE)
	_layout()
	var w := 720.0
	dtext(c, "Hose through every flower bed.", Vector2(w / 2, 138), 27, Color.WHITE, false)
	dtext(c, "No crossings  •  rocks block the way", Vector2(w / 2, 172), 27,
		Color(1, 1, 1, 0.85), false)
	# hose length meter + tank
	var used := path.size() - 1
	var bar := Rect2(40, 196, w - 190, 34)
	rrect(c, bar, 17, Color(0, 0, 0, 0.35))
	var frac := clampf(float(used) / float(maxi(length_limit, 1)), 0.0, 1.0)
	if frac > 0.01:
		rrect(c, Rect2(bar.position, Vector2(bar.size.x * frac, bar.size.y)), 17,
			accent() if frac < 0.85 else Color(0.98, 0.60, 0.25))
	dtext(c, "Hose %d / %d" % [used, length_limit], bar.get_center(), 27, Color.WHITE)
	for i in 3:
		var dp := Vector2(w - 118 + float(i) * 40.0, 213)
		var full: bool = i < tank
		c.draw_circle(dp + Vector2(0, 4), 13.0,
			Color(0.25, 0.65, 0.95) if full else Color(1, 1, 1, 0.22))
		c.draw_polygon(PackedVector2Array([dp + Vector2(-10, 0), dp + Vector2(0, -20),
			dp + Vector2(10, 0)]),
			PackedColorArray([Color(0.25, 0.65, 0.95) if full else Color(1, 1, 1, 0.22)]))
	var status := msg if msg_t > 0.0 else "Beds %d/%d  •  drag back to undo" % [
		_beds_in_path(), beds.size()]
	dtext(c, status, Vector2(w / 2, 256), 26, Color(1.0, 0.88, 0.45), false)
	# garden board
	var board := Rect2(origin - Vector2(10, 10), Vector2(cell * cols + 20, cell * rows + 20))
	rrect(c, board, 22, Color(0.30, 0.20, 0.11), Color(0.20, 0.13, 0.07), 3)
	for gy in rows:
		for gx in cols:
			var rect := Rect2(origin + Vector2(gx * cell + 2, gy * cell + 2),
				Vector2(cell - 4, cell - 4))
			var grass := Color(0.30, 0.62, 0.30) if (gx + gy) % 2 == 0 else Color(0.27, 0.57, 0.28)
			rrect(c, rect, 10, grass)
			for k in 3:
				var vx := fposmod(sin(float(gx * 41 + gy * 97 + k * 23)) * 43758.5453, 1.0)
				var vy := fposmod(sin(float(gx * 59 + gy * 31 + k * 43)) * 24634.6345, 1.0)
				var gp := rect.position + Vector2(vx, vy) * rect.size
				c.draw_line(gp, gp + Vector2(-3, -9), Color(0.20, 0.48, 0.22, 0.8), 3.0, true)
				c.draw_line(gp, gp + Vector2(3, -10), Color(0.36, 0.70, 0.34, 0.8), 3.0, true)
	for p in rocks:
		_draw_rock(c, _center(p))
	_draw_hose(c)
	for bi in beds.size():
		_draw_bed(c, beds[bi], bi)
	if not flowing and path.size() >= 1:
		# nozzle stays visible even when the hose end sits on a bed
		var end_p: Vector2 = _center(path[path.size() - 1])
		c.draw_circle(end_p, cell * 0.17, Color(0.85, 0.68, 0.25))
		c.draw_circle(end_p, cell * 0.10, Color(0.55, 0.40, 0.12))
	_draw_tap(c)
	# ready banner below the board
	if _all_beds() and not flowing:
		rrect(c, Rect2(w / 2.0 - 250, 982, 500, 54), 27, Color(0.10, 0.45, 0.70, 0.92))
		dtext(c, "All beds reached — WATER!", Vector2(w / 2.0, 1009), 28, Color.WHITE)
	_draw_buttons(c)
	c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

func _draw_buttons(c: Control) -> void:
	var labels := ["↩ Undo", "Clear", "WATER  →"]
	var cols_btn: Array[Color] = [Color(0.30, 0.45, 0.62), Color(0.72, 0.34, 0.32),
		Color(0.10, 0.55, 0.85)]
	for i in 3:
		var rect := _button_rect(i)
		var colr: Color = cols_btn[i]
		if i == 2 and (path.size() < 2 or flowing):
			colr = Color(0.38, 0.44, 0.48)
		elif i == 2 and _all_beds():
			colr = Color(0.12, 0.68, 0.42)
		rrect(c, Rect2(rect.position + Vector2(0, 6), rect.size), 24, Color(0, 0, 0, 0.30))
		rrect(c, rect, 24, colr, Color(1, 1, 1, 0.55), 3)
		rrect(c, Rect2(rect.position + Vector2(10, 8), Vector2(rect.size.x - 20, 26)), 13,
			Color(1, 1, 1, 0.22))
		dtext(c, labels[i], rect.get_center() + Vector2(0, 4), 38 if i == 2 else 32, Color.WHITE)

func selftest_step(_i: int) -> void:
	bot_t += 1
	if flowing or bot_t % 3 != 0:
		return
	# follow the stored, validated solution exactly as a player would drag
	if bot_idx < solution.size():
		var target := _center(solution[bot_idx])
		if bot_idx == 0:
			press(_scene_off() + (target))
		else:
			drag(_scene_off() + (target), target - _center(solution[bot_idx - 1]))
		bot_idx += 1
	elif bot_idx == solution.size():
		release(_scene_off() + (_center(solution[solution.size() - 1])))
		press(_scene_off() + (_button_rect(2).get_center()))
		bot_idx += 1

# Menu motif (extracted verbatim from core draw_menu_art, "gardenhose" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, bob: float) -> void:
	# tap with red wheel, green hose snaking through flower
	# beds to a spraying brass nozzle
	var ghp_pts := PackedVector2Array()
	for ghp_k in 33:
		var ghp_t: float = float(ghp_k) / 32.0
		ghp_pts.append(center + Vector2(
			lerpf(-138.0, 118.0, ghp_t),
			44.0 + sin(ghp_t * PI * 2.2) * 52.0 - ghp_t * 46.0))
	# soil beds with flowers under the hose
	var ghp_beds: Array = [[-78.0, 96.0, Color(1.0, 0.45, 0.65)],
		[6.0, 52.0, Color(0.98, 0.55, 0.20)],
		[84.0, 78.0, Color(0.75, 0.50, 0.98)]]
	for ghp_bed in ghp_beds:
		var ghp_bp := center + Vector2(float(ghp_bed[0]), float(ghp_bed[1]))
		var ghp_fcol: Color = ghp_bed[2]
		rrect(c, Rect2(ghp_bp + Vector2(-52, 6), Vector2(104, 40)), 16,
			Color(0.36, 0.24, 0.14), Color(0.24, 0.15, 0.08), 3)
		for ghp_f in [-30.0, 0.0, 30.0]:
			var ghp_fp := ghp_bp + Vector2(ghp_f,
				-16.0 - (14.0 if ghp_f == 0.0 else 0.0) + bob * 0.35)
			c.draw_line(ghp_fp + Vector2(0, 12), ghp_fp + Vector2(0, 30),
				Color(0.22, 0.55, 0.28), 5.0, true)
			for ghp_k in 5:
				var ghp_a: float = -PI / 2.0 + float(ghp_k) * TAU / 5.0
				c.draw_circle(ghp_fp + Vector2(cos(ghp_a), sin(ghp_a)) * 10.0,
					9.0, ghp_fcol)
			c.draw_circle(ghp_fp, 7.0, Color(1.0, 0.88, 0.38))
	# hose with a lighter stripe
	c.draw_polyline(ghp_pts, Color(0.08, 0.38, 0.18), 26.0, true)
	c.draw_polyline(ghp_pts, Color(0.16, 0.62, 0.30), 19.0, true)
	c.draw_polyline(ghp_pts, Color(0.42, 0.88, 0.52), 7.0, true)
	# standpipe, faucet and wheel handle (left)
	var ghp_tap := center + Vector2(-152, 6)
	c.draw_line(ghp_tap + Vector2(0, 92), ghp_tap + Vector2(0, -52),
		Color(0.55, 0.60, 0.66), 17.0, true)
	c.draw_line(ghp_tap + Vector2(0, -52), ghp_tap + Vector2(46, -52),
		Color(0.55, 0.60, 0.66), 17.0, true)
	c.draw_line(ghp_tap + Vector2(46, -52), ghp_tap + Vector2(46, -22),
		Color(0.45, 0.50, 0.56), 15.0, true)
	var ghp_wheel := ghp_tap + Vector2(0, -78)
	c.draw_arc(ghp_wheel, 24.0, 0, TAU, 32, Color(0.85, 0.30, 0.26), 8.0, true)
	for ghp_k in 3:
		var ghp_a2: float = float(ghp_k) * PI / 3.0 + time_alive * 1.4
		c.draw_line(ghp_wheel - Vector2(cos(ghp_a2), sin(ghp_a2)) * 24.0,
			ghp_wheel + Vector2(cos(ghp_a2), sin(ghp_a2)) * 24.0,
			Color(0.85, 0.30, 0.26), 6.0, true)
	c.draw_circle(ghp_wheel, 7.0, Color(0.65, 0.20, 0.18))
	# coil at the base of the pipe
	c.draw_arc(ghp_tap + Vector2(34, 84), 26.0, 0, TAU, 36,
		Color(0.16, 0.62, 0.30), 10.0, true)
	c.draw_arc(ghp_tap + Vector2(34, 84), 14.0, 0, TAU, 30,
		Color(0.42, 0.88, 0.52), 7.0, true)
	# brass nozzle + spray (right end of the hose)
	var ghp_noz: Vector2 = ghp_pts[ghp_pts.size() - 1]
	c.draw_circle(ghp_noz, 15.0, Color(0.85, 0.68, 0.25))
	c.draw_circle(ghp_noz, 8.5, Color(0.55, 0.40, 0.12))
	for ghp_k in 7:
		var ghp_t2: float = float(ghp_k) / 6.0
		var ghp_sp := ghp_noz + Vector2(18.0 + ghp_t2 * 52.0,
			-30.0 * sin(ghp_t2 * PI) - ghp_t2 * 6.0
			+ sin(time_alive * 6.0 + float(ghp_k) * 1.3) * 3.0)
		c.draw_circle(ghp_sp, 6.5 - ghp_t2 * 2.5,
			Color(0.45, 0.82, 1.0, 0.92))
	for ghp_k in 5:
		var ghp_t3: float = float(ghp_k) / 4.0
		var ghp_sp2 := ghp_noz + Vector2(16.0 + ghp_t3 * 44.0,
			14.0 + ghp_t3 * 34.0)
		c.draw_circle(ghp_sp2, 5.0, Color(0.45, 0.82, 1.0, 0.80))
	# a thirsty droplet marker over the middle bed
	var ghp_dp := center + Vector2(6, -52 + bob)
	c.draw_circle(ghp_dp + Vector2(0, 8), 13.0, Color(0.25, 0.65, 0.95))
	c.draw_polygon(PackedVector2Array([ghp_dp + Vector2(-10, 2),
		ghp_dp + Vector2(0, -18), ghp_dp + Vector2(10, 2)]),
		PackedColorArray([Color(0.25, 0.65, 0.95)]))
