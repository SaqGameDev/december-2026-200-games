# Bee Flight Path — draw the bee's flight in one unbroken stroke. The
# bee leaves the hive and must visit every flower in the meadow exactly
# once: step to a neighbouring flower, never revisit one, never hop
# over the grass. Every board is generated from a known one-stroke
# route through all its flowers, so a solution always exists — finding
# it before dusk is the game. Drag back over your own dotted trail to
# undo, but each undone step drinks a drop of nectar; run dry while
# trapped and the flight ends. Flowers wilt as dusk falls and pay
# almost nothing once wilted, so efficient routes earn the pollen.
extends "res://scripts/core.gd"

const DIRS := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]

var cols: int = 6
var rows: int = 7
var cell: float = 100.0
var origin := Vector2.ZERO
var hive := Vector2i(0, 6)
var solution: Array = []      # guaranteed one-stroke route, flower cells
var flowers: Dictionary = {}  # Vector2i -> {col, petals, wilt, golden}
var path: Array = []          # flowers visited so far, in order
var visited: Dictionary = {}  # Vector2i -> true
var scored: Dictionary = {}   # flowers that have ever paid out
var nectar: int = 12          # undo drops left
var nectar_total: int = 12
var undos: int = 0
var elapsed: float = 0.0
var time_left: float = 90.0
var time_total: float = 90.0
var drawing: bool = false
var last_drag := Vector2.ZERO
var hint_cell := Vector2i(-1, -1)
var hint_t: float = 0.0
var hints_left: int = 5
var trap_t: float = 0.0
var msg: String = ""
var msg_t: float = 0.0
var bot_t: int = 0
var solve_nodes: int = 0

var flower_cols: Array[Color] = [Color(1.0, 0.45, 0.65), Color(0.98, 0.55, 0.20),
	Color(0.72, 0.50, 0.98), Color(0.95, 0.35, 0.38), Color(0.45, 0.75, 1.0),
	Color(1.0, 0.62, 0.80)]

func game_config() -> Dictionary:
	return {
		"title": "Bee Flight Path",
		"subtitle": "One stroke. Every flower. No revisits.",
		"howto": "The bee must visit every flower in the meadow in one unbroken flight. Drag from the hive — or tap — to step onto a neighbouring flower, then keep going: up, down, left or right, never revisiting a flower and never hopping over the grass. Visit them all before dusk and the bee flies home.\n\nEvery meadow is built around a route that works, so there is always a way through. Painted yourself into a corner? Drag back over your own dotted trail, or tap UNDO — but each undone step drinks a drop of nectar, and CLEAR costs three drops. Run out of nectar while trapped and the flight ends.\n\nFlowers wilt as dusk falls: the ring around each bloom shows its freshness, and a wilted flower pays almost no pollen. The golden flower pays a fat bonus. HINT marks a next step that keeps a full route alive, for 30 points — five hints per meadow.",
		"hint": "Drag through every flower once",
		"motif": "beeflight",
		"has_levels": true,
		"bg_top": Color(0.075, 0.278, 0.165), "bg_bot": Color(0.043, 0.180, 0.106),
		"accent": Color(1.0, 0.780, 0.200), "accent2": Color(0.557, 0.871, 0.478),
		"panel": Color(0.051, 0.188, 0.110, 0.94),
	}

# ---------------------------------------------------------------- layout
func _layout() -> void:
	var top := 232.0
	var bottom := 952.0
	cell = minf((W() - 56.0) / float(cols), (bottom - top) / float(rows))
	origin = Vector2((W() - cell * float(cols)) / 2.0,
		top + (bottom - top - cell * float(rows)) / 2.0)

func _center(p: Vector2i) -> Vector2:
	return origin + Vector2((float(p.x) + 0.5) * cell,
		(float(p.y) + 0.5) * cell)

func _cell_at(pos: Vector2) -> Vector2i:
	var gx := int(floor((pos.x - origin.x) / cell))
	var gy := int(floor((pos.y - origin.y) / cell))
	if gx < 0 or gy < 0 or gx >= cols or gy >= rows:
		return Vector2i(-1, -1)
	return Vector2i(gx, gy)

func _bar_rect() -> Rect2:
	return Rect2(40, 128, W() - 80, 34)

func _info_rect() -> Rect2:
	return Rect2(36, 172, W() - 72, 50)

func _button_rect(i: int) -> Rect2:
	# 0 undo, 1 clear, 2 hint
	var y := 966.0
	if i == 0:
		return Rect2(26, y, 196, 92)
	if i == 1:
		return Rect2(238, y, 196, 92)
	return Rect2(450, y, W() - 476, 92)

func _say(text: String) -> void:
	msg = text
	msg_t = 2.8

func _head() -> Vector2i:
	return path[path.size() - 1] if not path.is_empty() else hive

# ---------------------------------------------------------------- setup
func reset_game() -> void:
	cols = 6
	rows = 7 if level < 5 else 8
	_layout()
	nectar_total = mini(10 + level, 18)
	nectar = nectar_total
	undos = 0
	elapsed = 0.0
	drawing = false
	hint_cell = Vector2i(-1, -1)
	hint_t = 0.0
	hints_left = 5
	trap_t = 0.0
	msg = ""
	msg_t = 0.0
	bot_t = 0
	path.clear()
	visited.clear()
	scored.clear()
	_generate()
	var n := solution.size()
	time_total = clampf(42.0 + float(n) * 3.2 - float(level) * 2.0, 55.0, 130.0)
	time_left = time_total
	# freshness rings: flowers wilt at staggered points through the level
	for p in flowers:
		var f: Dictionary = flowers[p]
		f["wilt"] = time_total * rng.randf_range(0.45, 1.05)

func _generate() -> void:
	var target := mini(13 + level * 2, cols * rows - 9)
	var best_route: Array = []
	var best_hive := hive
	var best_spread := -1
	for attempt in 40:
		# hive on an edge, first flower beside it; grow a self-avoiding
		# route of exactly `target` flowers from there
		var edge := rng.randi_range(0, 3)
		match edge:
			0: hive = Vector2i(rng.randi_range(0, cols - 1), 0)
			1: hive = Vector2i(rng.randi_range(0, cols - 1), rows - 1)
			2: hive = Vector2i(0, rng.randi_range(0, rows - 1))
			_: hive = Vector2i(cols - 1, rng.randi_range(0, rows - 1))
		var starts: Array = []
		for d in DIRS:
			var s: Vector2i = hive + d
			if _inside(s):
				starts.append(s)
		if starts.is_empty():
			continue
		var start: Vector2i = starts[rng.randi_range(0, starts.size() - 1)]
		var route: Array = [start]
		var used := {start: true, hive: true}
		solve_nodes = 0
		if _grow(start, used, route, target):
			var min_x := cols
			var max_x := -1
			var min_y := rows
			var max_y := -1
			for rp in route:
				var rpp: Vector2i = rp
				min_x = mini(min_x, rpp.x)
				max_x = maxi(max_x, rpp.x)
				min_y = mini(min_y, rpp.y)
				max_y = maxi(max_y, rpp.y)
			var spread := (max_x - min_x) + (max_y - min_y)
			var cen := Vector2.ZERO
			for rp2 in route:
				var rpp2: Vector2i = rp2
				cen += Vector2(rpp2)
			cen /= float(route.size())
			var cen_d := cen.distance_to(
				Vector2(float(cols - 1) / 2.0, float(rows - 1) / 2.0))
			var quality := spread * 10 - int(cen_d * 4.0)
			if quality > best_spread:
				best_spread = quality
				best_route = route.duplicate()
				best_hive = hive
			if max_x - min_x >= cols - 2 and max_y - min_y >= rows - 3 \
					and cen_d < 1.15:
				solution = route.duplicate()
				_build_flowers()
				if _validate():
					return
	if not best_route.is_empty():
		hive = best_hive
		solution = best_route
		_build_flowers()
		if _validate():
			return
	# fallback: a serpentine route, valid by construction
	hive = Vector2i(0, rows - 1)
	solution.clear()
	var y := rows - 1
	var left_to_right := true
	while solution.size() < target and y >= 0:
		if left_to_right:
			for x in range(1, cols):
				if solution.size() < target:
					solution.append(Vector2i(x, y))
		else:
			for x in range(cols - 1, -1, -1):
				if solution.size() < target:
					solution.append(Vector2i(x, y))
		left_to_right = not left_to_right
		y -= 1
	_build_flowers()

func _inside(p: Vector2i) -> bool:
	return p.x >= 0 and p.y >= 0 and p.x < cols and p.y < rows

func _neighbours(p: Vector2i) -> Array:
	var out: Array = []
	for d in DIRS:
		var q: Vector2i = p + d
		if _inside(q):
			out.append(q)
	return out

# Warnsdorff-ordered DFS: prefer moves with fewest onward options, which
# finds long self-avoiding routes fast and rarely needs to backtrack.
func _grow(pos: Vector2i, used: Dictionary, route: Array, target: int) -> bool:
	if route.size() >= target:
		return true
	solve_nodes += 1
	if solve_nodes > 60000:
		return false
	var cands: Array = []
	for q in _neighbours(pos):
		var qq: Vector2i = q
		if used.has(qq):
			continue
		var deg := 0
		for r in _neighbours(qq):
			if not used.has(r):
				deg += 1
		cands.append([deg, rng.randf(), qq])
	cands.sort_custom(func(a: Array, b: Array) -> bool:
		if int(a[0]) != int(b[0]):
			return int(a[0]) < int(b[0])
		return float(a[1]) < float(b[1]))
	for cand in cands:
		var q: Vector2i = cand[2]
		used[q] = true
		route.append(q)
		if _grow(q, used, route, target):
			return true
		route.pop_back()
		used.erase(q)
		if solve_nodes > 60000:
			return false
	return false

func _build_flowers() -> void:
	flowers.clear()
	var golden_idx := int(float(solution.size()) * 0.6)
	for i in solution.size():
		var p: Vector2i = solution[i]
		flowers[p] = {
			"col": i % flower_cols.size(),
			"petals": 5 + (i * 7) % 4,
			"wilt": 999.0,
			"golden": i == golden_idx,
		}

func _validate() -> bool:
	# the stored route must be one adjacent, repeat-free stroke from a
	# flower beside the hive through every flower on the board
	if solution.is_empty() or flowers.size() != solution.size():
		return false
	var first: Vector2i = solution[0]
	if absi(first.x - hive.x) + absi(first.y - hive.y) != 1:
		return false
	var seen := {}
	for i in solution.size():
		var p: Vector2i = solution[i]
		if seen.has(p) or p == hive or not flowers.has(p):
			return false
		seen[p] = true
		if i > 0:
			var prev: Vector2i = solution[i - 1]
			if absi(p.x - prev.x) + absi(p.y - prev.y) != 1:
				return false
	return true

# ---------------------------------------------------------------- play
func press(pos: Vector2) -> void:
	for i in 3:
		if _button_rect(i).grow(4.0).has_point(pos):
			match i:
				0: _undo_step(true)
				1: _clear_path()
				2: _use_hint()
			return
	drawing = true
	last_drag = pos
	_touch_cell(_cell_at(pos))

func drag(pos: Vector2, _rel: Vector2) -> void:
	if not drawing:
		return
	# sample along the stroke so fast drags cannot skip a flower
	var dist := last_drag.distance_to(pos)
	var steps := maxi(1, int(dist / (cell * 0.34)))
	for k in range(1, steps + 1):
		var p := last_drag.lerp(pos, float(k) / float(steps))
		_touch_cell(_cell_at(p))
	last_drag = pos

func release(_pos: Vector2) -> void:
	drawing = false

func _touch_cell(cp: Vector2i) -> void:
	if cp.x < 0 or state != ST_PLAYING:
		return
	# dragging back onto the previous flower undoes the last step
	if path.size() >= 2:
		var prev: Vector2i = path[path.size() - 2]
		if cp == prev:
			_undo_step(false)
			return
	if path.size() == 1 and cp == hive:
		_undo_step(false)
		return
	_try_step(cp)

func _try_step(cp: Vector2i) -> void:
	if not flowers.has(cp) or visited.has(cp):
		return
	var head := _head()
	if absi(cp.x - head.x) + absi(cp.y - head.y) != 1:
		return
	path.append(cp)
	visited[cp] = true
	hint_cell = Vector2i(-1, -1)
	hint_t = 0.0
	var f: Dictionary = flowers[cp]
	var ctr := _center(cp)
	if not scored.has(cp):
		scored[cp] = true
		var wilted := elapsed > float(f["wilt"])
		var value := 5 if wilted else 20
		if bool(f["golden"]):
			value += 60
			popup(Vector2(clampf(ctr.x, 80.0, W() - 80.0), ctr.y - 62), "GOLDEN!", accent())
			burst(ctr, accent(), 22, 280.0)
			sfx("success", 1.2)
		add_score(value, Vector2(clampf(ctr.x, 72.0, W() - 72.0), ctr.y),
			accent() if not wilted
			else Color(0.85, 0.80, 0.70))
		burst(ctr, flower_cols[int(f["col"])], 10, 190.0)
	sfx("collect", 0.92 + float(path.size() % 12) * 0.035)
	buzz(12)
	if path.size() >= flowers.size():
		var bonus := int(time_left) * 4 + nectar * 15
		add_score(bonus)
		burst(_center(hive), accent(), 30, 340.0)
		game_over(true, "Every flower in one flight, %ds to spare. Bonus +%d."
			% [int(time_left), bonus])
		return
	_check_trapped()

func _has_move() -> bool:
	var head := _head()
	for q in _neighbours(head):
		if flowers.has(q) and not visited.has(q):
			return true
	return false

func _check_trapped() -> void:
	if path.is_empty() or path.size() >= flowers.size():
		return
	if _has_move():
		return
	trap_t = 0.9
	if nectar <= 0:
		sfx("gameover", 0.9)
		game_over(false, "Trapped with %d flowers unvisited and no nectar to undo."
			% (flowers.size() - path.size()))
	else:
		_say("Trapped! Drag back or tap UNDO.")
		sfx("fail", 1.1)
		buzz(50)

func _undo_step(from_button: bool) -> void:
	if path.is_empty() or state != ST_PLAYING:
		return
	if nectar <= 0:
		_say("No nectar left to undo with!")
		sfx("fail", 1.2)
		buzz(45)
		return
	nectar -= 1
	undos += 1
	var cp: Vector2i = path.pop_back()
	visited.erase(cp)
	hint_cell = Vector2i(-1, -1)
	hint_t = 0.0
	sfx("bounce", 1.15 if from_button else 1.3)
	buzz(16)
	_check_trapped()

func _clear_path() -> void:
	if path.is_empty() or state != ST_PLAYING:
		return
	if nectar < 3:
		_say("CLEAR needs 3 nectar drops.")
		sfx("fail", 1.2)
		return
	nectar -= 3
	undos += path.size()
	path.clear()
	visited.clear()
	hint_cell = Vector2i(-1, -1)
	hint_t = 0.0
	_say("Back to the hive — fresh flight.")
	sfx("bounce", 0.9)
	buzz(25)

func _use_hint() -> void:
	if state != ST_PLAYING or path.size() >= flowers.size():
		return
	if hints_left <= 0:
		_say("No hints left in this meadow.")
		sfx("fail", 1.15)
		return
	var nxt := _solve_next()
	if nxt.x < 0:
		_say("No route from here — undo a step.")
		sfx("fail", 1.15)
		return
	hints_left -= 1
	hint_cell = nxt
	hint_t = 2.5
	add_score(-30, Vector2(_button_rect(2).get_center().x, 936), accent2())
	sfx("select", 1.3)
	_say("That flower keeps a full route alive.")

# Backtracking search for a completion of the current flight; returns
# the next flower of one such route, or (-1,-1) if none is found.
func _solve_next() -> Vector2i:
	var used := visited.duplicate()
	used[hive] = true
	var route: Array = []
	solve_nodes = 0
	if _solve(_head(), used, route):
		return route[0] if not route.is_empty() else Vector2i(-1, -1)
	return Vector2i(-1, -1)

func _solve(pos: Vector2i, used: Dictionary, route: Array) -> bool:
	if visited.size() + route.size() >= flowers.size():
		return true
	solve_nodes += 1
	if solve_nodes > 40000:
		return false
	var cands: Array = []
	for q in _neighbours(pos):
		var qq: Vector2i = q
		if used.has(qq) or not flowers.has(qq):
			continue
		var deg := 0
		for r in _neighbours(qq):
			if not used.has(r) and flowers.has(r):
				deg += 1
		cands.append([deg, qq])
	cands.sort_custom(func(a: Array, b: Array) -> bool:
		return int(a[0]) < int(b[0]))
	for cand in cands:
		var q: Vector2i = cand[1]
		used[q] = true
		route.append(q)
		if _solve(q, used, route):
			return true
		route.pop_back()
		used.erase(q)
		if solve_nodes > 40000:
			return false
	return false

func tick_game(delta: float) -> void:
	if msg_t > 0.0:
		msg_t -= delta
	hint_t = maxf(0.0, hint_t - delta)
	trap_t = maxf(0.0, trap_t - delta)
	if state != ST_PLAYING:
		return
	elapsed += delta
	time_left -= delta
	if time_left <= 0.0:
		time_left = 0.0
		sfx("gameover", 0.9)
		game_over(false, "Dusk fell with %d flowers unvisited."
			% (flowers.size() - path.size()))

func hud_text() -> String:
	return "Lv%d %d/%d ◆%d" % [level, path.size(), flowers.size(), nectar]

# ---------------------------------------------------------------- drawing
func _draw_flower(c: Control, p: Vector2i) -> void:
	var f: Dictionary = flowers[p]
	var ctr := _center(p)
	var golden := bool(f["golden"])
	var done := visited.has(p)
	var wilted := not done and elapsed > float(f["wilt"])
	var base: Color = accent() if golden else flower_cols[int(f["col"])]
	if wilted:
		base = base.lerp(Color(0.45, 0.40, 0.32), 0.72)
	var sway := sin(time_alive * 1.8 + float(p.x * 3 + p.y * 5)) * 2.5
	ctr += Vector2(sway, 3.0 if wilted else 0.0)
	var r := cell * (0.40 if done else 0.34)
	var petals := int(f["petals"])
	for k in petals:
		var a := float(k) * TAU / float(petals) + float(p.x + p.y) * 0.35
		var pp := ctr + Vector2(cos(a), sin(a)) * r * 0.72
		if wilted:
			pp.y += r * 0.16
		c.draw_circle(pp, r * 0.52, base.darkened(0.10))
		c.draw_circle(pp + Vector2(-r * 0.12, -r * 0.12), r * 0.30,
			base.lightened(0.22))
	c.draw_circle(ctr, r * 0.52, Color(0.72, 0.66, 0.58) if wilted
		else Color(1.0, 0.94, 0.72))
	c.draw_circle(ctr, r * 0.30, Color(0.55, 0.48, 0.40) if wilted
		else Color(0.98, 0.72, 0.22))
	if golden and not done:
		var pulse := 1.0 + sin(time_alive * 5.0) * 0.08
		c.draw_arc(ctr, r * 1.28 * pulse, 0, TAU, 36, Color(accent(), 0.9), 4.0, true)
		c.draw_polygon(star_points(ctr + Vector2(r * 0.95, -r * 0.95),
			12.0, 5.5), PackedColorArray([accent()]))
	if done:
		c.draw_arc(ctr, r * 1.18, 0, TAU, 32, Color(1.0, 0.90, 0.45, 0.85), 4.0, true)
	elif not wilted:
		# freshness ring: how long before this bloom wilts
		var frac := clampf(1.0 - elapsed / maxf(float(f["wilt"]), 0.1),
			0.0, 1.0)
		if frac < 0.98:
			c.draw_arc(ctr, r * 1.22, -PI / 2.0,
				-PI / 2.0 + frac * TAU, 32,
				Color(0.65, 1.0, 0.70, 0.75) if frac > 0.35
				else Color(1.0, 0.62, 0.40, 0.9), 4.0, true)
	if hint_t > 0.0 and p == hint_cell:
		var pulse2 := 6.0 + sin(time_alive * 7.0) * 3.0
		c.draw_arc(_center(p), cell * 0.46 + pulse2, 0, TAU, 36,
			Color(1.0, 0.86, 0.40, 0.95), 6.0, true)

func _draw_grass(c: Control, p: Vector2i) -> void:
	var ctr := _center(p)
	var hsh := (p.x * 31 + p.y * 57 + level * 13) % 10
	if hsh == 0:
		# a stone the bee cannot land on
		c.draw_circle(ctr + Vector2(0, cell * 0.10), cell * 0.30,
			Color(0, 0, 0, 0.22))
		c.draw_circle(ctr, cell * 0.30, Color(0.55, 0.57, 0.60))
		c.draw_circle(ctr + Vector2(-cell * 0.09, -cell * 0.09),
			cell * 0.18, Color(0.68, 0.70, 0.74))
		return
	for k in 5:
		var f := float(k) - 2.0
		var bx := ctr.x + f * cell * 0.13
		var sway := sin(time_alive * 2.0 + bx * 0.05) * 3.0
		c.draw_line(Vector2(bx, ctr.y + cell * 0.30),
			Vector2(bx + f * 4.0 + sway, ctr.y - cell * (0.16 + 0.05 * fmod(float(hsh + k), 3.0))),
			Color(0.22, 0.55, 0.28, 0.85), 4.5, true)
	if hsh == 5:
		for k in 3:
			var a := float(k) * TAU / 3.0
			c.draw_circle(ctr + Vector2(cos(a), sin(a)) * cell * 0.11,
				cell * 0.10, Color(0.30, 0.72, 0.36))

func _draw_hive(c: Control) -> void:
	var ctr := _center(hive)
	c.draw_circle(ctr + Vector2(0, cell * 0.34), cell * 0.34,
		Color(0, 0, 0, 0.25))
	# hanging skep: stacked golden bands with a dark doorway
	var w2 := cell * 0.40
	for k in 5:
		var t := float(k) / 4.0
		var bw := w2 * (0.55 + 0.45 * sin(PI * (0.15 + t * 0.75)))
		var y := ctr.y - cell * 0.36 + t * cell * 0.66
		rrect(c, Rect2(ctr.x - bw, y, bw * 2.0, cell * 0.20), 12,
			Color(0.94, 0.68, 0.20).darkened(t * 0.18),
			Color(0.62, 0.42, 0.10), 3)
	c.draw_circle(ctr + Vector2(0, cell * 0.16), cell * 0.15,
		Color(0.24, 0.16, 0.08))
	c.draw_line(ctr + Vector2(0, -cell * 0.52), ctr + Vector2(0, -cell * 0.36),
		Color(0.42, 0.30, 0.16), 6.0, true)
	dtext(c, "HIVE", ctr + Vector2(0, cell * 0.52), 25, Color.WHITE)

func _draw_bee(c: Control, ctr: Vector2, face: float) -> void:
	var bob := sin(time_alive * 6.0) * 4.0
	var b := ctr + Vector2(0, bob - cell * 0.10)
	var flap := 0.55 + 0.45 * sin(time_alive * 44.0)
	c.draw_circle(b + Vector2(-9 * face, -24), 18.0 * flap + 6.0,
		Color(1, 1, 1, 0.75))
	c.draw_circle(b + Vector2(11 * face, -22), 15.0 * flap + 5.0,
		Color(1, 1, 1, 0.55))
	var body := PackedVector2Array()
	for k in 28:
		var a := float(k) / 28.0 * TAU
		body.append(b + Vector2(cos(a) * 30.0, sin(a) * 22.0))
	c.draw_polygon(body, PackedColorArray([Color(1.0, 0.78, 0.20)]))
	for k in 3:
		var sx := (-14.0 + float(k) * 13.0) * face
		c.draw_line(b + Vector2(sx, -17), b + Vector2(sx, 17),
			Color(0.16, 0.13, 0.10), 8.0, true)
	c.draw_circle(b + Vector2(28 * face, -4), 15, Color(0.20, 0.16, 0.12))
	c.draw_circle(b + Vector2(33 * face, -8), 4.5, Color(1, 1, 1))
	c.draw_polygon(PackedVector2Array([
		b + Vector2(-28 * face, -6), b + Vector2(-43 * face, 0),
		b + Vector2(-28 * face, 6)]), PackedColorArray([Color(0.20, 0.16, 0.12)]))
	c.draw_circle(b + Vector2(-4 * face, 20), 8, accent())

func _draw_trail(c: Control) -> void:
	# the dotted golden flight trail, hive through every visited flower
	var pts: Array = [_center(hive)]
	for p in path:
		var pp: Vector2i = p
		pts.append(_center(pp))
	for i in range(pts.size() - 1):
		var a: Vector2 = pts[i]
		var b: Vector2 = pts[i + 1]
		var dist := a.distance_to(b)
		var dots := maxi(2, int(dist / 17.0))
		for k in dots + 1:
			var t := float(k) / float(dots)
			var p := a.lerp(b, t)
			p.y -= sin(t * PI) * 12.0
			c.draw_circle(p, 7.5, Color(0.45, 0.30, 0.05, 0.85))
			c.draw_circle(p, 5.5, Color(1.0, 0.85, 0.30))

func draw_game(c: Control) -> void:
	var w := W()
	dtext(c, "Visit every flower in one flight", Vector2(w / 2, 112), 26,
		Color.WHITE, false)
	var bar := _bar_rect()
	rrect(c, bar, 17, Color(0, 0, 0, 0.35))
	var frac := clampf(time_left / maxf(time_total, 1.0), 0.0, 1.0)
	if frac > 0.01:
		rrect(c, Rect2(bar.position, Vector2(bar.size.x * frac, bar.size.y)),
			17, accent() if time_left > 15.0 else Color(0.98, 0.42, 0.36))
	rrect(c, Rect2(bar.get_center() - Vector2(118, 15), Vector2(236, 30)),
		15, Color(0, 0, 0, 0.58))
	dtext(c, "Dusk in %d:%02d" % [int(time_left) / 60, int(time_left) % 60],
		bar.get_center(), 27, Color.WHITE)
	# info row: progress + nectar drops
	var info := _info_rect()
	rrect(c, info, 16, Color(0, 0, 0, 0.32), Color(1, 1, 1, 0.20), 2)
	dtext(c, "Flowers %d/%d" % [path.size(), flowers.size()],
		Vector2(info.position.x + 128, info.get_center().y), 27, Color.WHITE)
	dtext(c, "nectar", Vector2(info.position.x + 300, info.get_center().y),
		26, Color.WHITE)
	for k in nectar_total:
		var dx := info.position.x + 356.0 + float(k) * 17.0
		if dx > info.end.x - 16.0:
			break
		var drop := Vector2(dx, info.get_center().y)
		c.draw_circle(drop + Vector2(0, 3), 6.5,
			Color(0.45, 0.80, 1.0) if k < nectar else Color(1, 1, 1, 0.22))
		c.draw_polygon(PackedVector2Array([drop + Vector2(-5, 1),
			drop + Vector2(5, 1), drop + Vector2(0, -11)]),
			PackedColorArray([Color(0.45, 0.80, 1.0) if k < nectar
				else Color(1, 1, 1, 0.22)]))
	# meadow board
	var board := Rect2(origin - Vector2(14, 14),
		Vector2(cell * float(cols) + 28, cell * float(rows) + 28))
	rrect(c, board, 24, Color(0.16, 0.42, 0.22), Color(0.10, 0.30, 0.15), 4)
	for gy in rows:
		for gx in cols:
			var p := Vector2i(gx, gy)
			if (gx + gy) % 2 == 0:
				c.draw_rect(Rect2(origin + Vector2(float(gx) * cell,
					float(gy) * cell), Vector2(cell, cell)),
					Color(1, 1, 1, 0.045))
			if p == hive:
				continue
			if flowers.has(p):
				_draw_flower(c, p)
			else:
				_draw_grass(c, p)
	_draw_trail(c)
	_draw_hive(c)
	# legal next flowers glow softly so the stroke reads clearly
	if state == ST_PLAYING and path.size() < flowers.size():
		for q in _neighbours(_head()):
			if flowers.has(q) and not visited.has(q):
				var pulse := 0.35 + 0.25 * sin(time_alive * 5.0)
				c.draw_arc(_center(q), cell * 0.47, 0, TAU, 36,
					Color(1, 1, 1, pulse), 4.0, true)
	var head := _head()
	var face := 1.0
	if path.size() >= 2:
		var prev: Vector2i = path[path.size() - 2]
		face = 1.0 if head.x >= prev.x else -1.0
	_draw_bee(c, _center(head), face)
	if trap_t > 0.0:
		rrect(c, board, 24, Color(0.95, 0.25, 0.20, trap_t * 0.30))
	# buttons
	var labels := ["UNDO −1◆", "CLEAR −3◆", "HINT −30 ×%d" % hints_left]
	var cols_btn: Array[Color] = [Color(0.55, 0.38, 0.08),
		Color(0.55, 0.30, 0.32), Color(0.16, 0.50, 0.42)]
	for i in 3:
		var r := _button_rect(i)
		var dim := (i == 0 and (path.is_empty() or nectar < 1)) \
			or (i == 1 and (path.is_empty() or nectar < 3))
		rrect(c, Rect2(r.position + Vector2(0, 5), r.size), 20,
			Color(0, 0, 0, 0.30))
		rrect(c, r, 20, cols_btn[i].darkened(0.45 if dim else 0.0),
			Color(1, 1, 1, 0.55), 3)
		dtext(c, labels[i], r.get_center(), 28,
			Color(1, 1, 1, 0.75) if dim else Color.WHITE)
	var line := msg if msg_t > 0.0 else \
		("No revisits — plan the whole route" if path.size() < 3
		else "%d flower%s to go — keep the stroke alive"
			% [flowers.size() - path.size(),
			"" if flowers.size() - path.size() == 1 else "s"])
	var pill_w := 620.0
	rrect(c, Rect2(w / 2.0 - pill_w / 2.0, 1070, pill_w, 52), 26,
		Color(0, 0, 0, 0.42))
	dtext(c, line, Vector2(w / 2.0, 1096), 26,
		Color(1.0, 0.78, 0.62) if msg_t > 0.0 else Color.WHITE, msg_t > 0.0)

func selftest_step(_i: int) -> void:
	bot_t += 1
	# The bot flies the generated solution route, one flower per 13
	# steps: level 1 has 15 flowers, so the flight completes around
	# step 195 — screenshots catch a nearly-finished dotted trail and
	# the full self-test still wins.
	if bot_t % 13 != 0:
		return
	if path.size() >= solution.size():
		return
	var nxt: Vector2i = solution[path.size()]
	press(_center(nxt))
	release(_center(nxt))

# Menu motif (extracted verbatim from core draw_menu_art, "beeflight" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	center.y += 30
	# meadow panel: the dotted flight loop through every flower
	# is the hero, hive at the start, bee closing the loop
	var bfp_panel := Rect2(center + Vector2(-196, -152),
		Vector2(392, 304))
	rrect(c, bfp_panel, 30, Color(0.16, 0.44, 0.24))
	c.draw_circle(center + Vector2(150, -108), 28,
		Color(1.0, 0.88, 0.40))
	c.draw_circle(center + Vector2(150, -108), 42,
		Color(1.0, 0.88, 0.40, 0.30))
	for bfp_k in 6:
		var bfp_gx: float = -168.0 + float(bfp_k) * 66.0
		for bfp_blade in 3:
			var bfp_bx: float = bfp_gx + float(bfp_blade - 1) * 9.0
			c.draw_line(center + Vector2(bfp_bx, 140),
				center + Vector2(bfp_bx
					+ sin(time_alive * 2.0 + bfp_bx * 0.05) * 4.0,
					104), Color(0.24, 0.58, 0.30, 0.9), 5.0, true)
	# flower loop the flight must thread, in route order
	var bfp_route: Array = [
		Vector2(-128, 66), Vector2(-128, -34), Vector2(-38, -88),
		Vector2(58, -72), Vector2(132, -6), Vector2(96, 82),
		Vector2(-6, 104), Vector2(-86, 118)]
	var bfp_cols: Array = [Color(1.0, 0.45, 0.65),
		Color(0.72, 0.50, 0.98), Color(0.45, 0.75, 1.0),
		Color(0.98, 0.55, 0.20), Color(0.95, 0.35, 0.38),
		Color(1.0, 0.62, 0.80), Color(0.72, 0.50, 0.98),
		Color(1.0, 0.45, 0.65)]
	# dotted golden trail along the whole loop
	for bfp_i in bfp_route.size():
		var bfp_a: Vector2 = center + (bfp_route[bfp_i] as Vector2)
		var bfp_b: Vector2 = center \
			+ (bfp_route[(bfp_i + 1) % bfp_route.size()] as Vector2)
		var bfp_dots: int = maxi(3, int(bfp_a.distance_to(bfp_b)
			/ 19.0))
		for bfp_d in bfp_dots + 1:
			var bfp_t: float = float(bfp_d) / float(bfp_dots)
			var bfp_p: Vector2 = bfp_a.lerp(bfp_b, bfp_t)
			bfp_p.y -= sin(bfp_t * PI) * 14.0
			c.draw_circle(bfp_p, 7.5, Color(0.45, 0.30, 0.05, 0.85))
			c.draw_circle(bfp_p, 5.5, Color(1.0, 0.85, 0.30))
	# flowers on the loop, visited ones ringed in gold
	for bfp_i2 in bfp_route.size():
		var bfp_fp: Vector2 = center + (bfp_route[bfp_i2] as Vector2)
		var bfp_fcol: Color = bfp_cols[bfp_i2]
		var bfp_sway: float = sin(time_alive * 1.8
			+ float(bfp_i2) * 1.3) * 2.5
		var bfp_head: Vector2 = bfp_fp + Vector2(bfp_sway, 0)
		for bfp_petal in 6:
			var bfp_ang: float = float(bfp_petal) * TAU / 6.0 \
				+ float(bfp_i2) * 0.4
			var bfp_pp: Vector2 = bfp_head \
				+ Vector2(cos(bfp_ang), sin(bfp_ang)) * 21.0
			c.draw_circle(bfp_pp, 15.0, bfp_fcol.darkened(0.10))
			c.draw_circle(bfp_pp + Vector2(-4, -4), 8.5,
				bfp_fcol.lightened(0.22))
		c.draw_circle(bfp_head, 15.0, Color(1.0, 0.94, 0.72))
		c.draw_circle(bfp_head, 8.5, Color(0.98, 0.72, 0.22))
		c.draw_arc(bfp_head, 36.0, 0, TAU, 32,
			Color(1.0, 0.90, 0.45, 0.85), 4.0, true)
	# hive at the start of the loop
	var bfp_hive: Vector2 = center + Vector2(-156, 108)
	for bfp_band in 4:
		var bfp_bt: float = float(bfp_band) / 3.0
		var bfp_bw: float = 30.0 * (0.6 + 0.4
			* sin(PI * (0.15 + bfp_bt * 0.75)))
		rrect(c, Rect2(bfp_hive + Vector2(-bfp_bw,
			-30.0 + bfp_bt * 44.0), Vector2(bfp_bw * 2.0, 16)),
			8, Color(0.94, 0.68, 0.20).darkened(bfp_bt * 0.18),
			Color(0.62, 0.42, 0.10), 3)
	c.draw_circle(bfp_hive + Vector2(0, 8), 10,
		Color(0.24, 0.16, 0.08))
	# the bee, closing the loop over the last flowers
	var bfp_bee: Vector2 = center + Vector2(38.0
		+ sin(time_alive * 1.4) * 12.0,
		26.0 + sin(time_alive * 5.2) * 6.0)
	var bfp_flap: float = 0.55 + 0.45 * sin(time_alive * 42.0)
	c.draw_circle(bfp_bee + Vector2(-8, -22), 17.0 * bfp_flap + 5.0,
		Color(1, 1, 1, 0.75))
	c.draw_circle(bfp_bee + Vector2(12, -20), 14.0 * bfp_flap + 4.0,
		Color(1, 1, 1, 0.55))
	var bfp_body := PackedVector2Array()
	for bfp_k2 in 28:
		var bfp_a2: float = float(bfp_k2) / 28.0 * TAU
		bfp_body.append(bfp_bee
			+ Vector2(cos(bfp_a2) * 30.0, sin(bfp_a2) * 22.0))
	c.draw_polygon(bfp_body, PackedColorArray([Color(1.0, 0.78, 0.20)]))
	for bfp_k3 in 3:
		var bfp_sx: float = -14.0 + float(bfp_k3) * 13.0
		c.draw_line(bfp_bee + Vector2(bfp_sx, -17),
			bfp_bee + Vector2(bfp_sx, 17),
			Color(0.16, 0.13, 0.10), 8.0, true)
	c.draw_circle(bfp_bee + Vector2(28, -4), 15,
		Color(0.20, 0.16, 0.12))
	c.draw_circle(bfp_bee + Vector2(33, -8), 4.5, Color(1, 1, 1))
	c.draw_polygon(PackedVector2Array([
		bfp_bee + Vector2(-28, -6), bfp_bee + Vector2(-42, 0),
		bfp_bee + Vector2(-28, 6)]),
		PackedColorArray([Color(0.20, 0.16, 0.12)]))
	c.draw_circle(bfp_bee + Vector2(-4, 20), 8, accent())
	rrect(c, bfp_panel, 30, Color(0, 0, 0, 0),
		Color(0.10, 0.34, 0.17), 8)
