# Canal Lock Path — dig a canal from the upper lock down to every lower
# lock on the board. Each tile shows its water level: your canal may only
# step to a tile of equal or lower level, never uphill, and the little
# arrows point the way water would flow. Rocks and wheat fields block the
# dig, and you only have so many digs before the light goes. Boards are
# generated around a guaranteed solution — a route is dug first, levels
# are assigned so water can flow along it, blockers are kept off it, and
# a solver verifies the board before you ever see it.
extends "res://scripts/core.gd"

const DIRS := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
const LOCK_LETTERS := ["A", "B", "C"]

var cols: int = 9
var rows: int = 5
var cell: float = 90.0
var origin := Vector2.ZERO
var elev: Array = []             # int water level per tile, row-major
var blocked: Dictionary = {}     # Vector2i -> 1 rock, 2 wheat field
var source := Vector2i.ZERO      # the upper lock
var locks: Array = []            # lower locks to reach, Vector2i
var solution_path: Array = []    # guaranteed route the board was built on
var path: Array = []             # player's canal, source first
var dig_limit: int = 20
var scored_cells: Dictionary = {}
var lock_scored: Dictionary = {}
var time_left: float = 160.0
var time_total: float = 160.0
var pressing: bool = false
var hint_cell := Vector2i(-1, -1)
var hint_t: float = 0.0
var bad_cell := Vector2i(-1, -1)
var bad_t: float = 0.0
var msg: String = ""
var msg_t: float = 0.0
var bot_t: int = 0
var bot_interval: int = 14

func game_config() -> Dictionary:
	return {
		"title": "Canal Lock Path",
		"subtitle": "Dig downhill. Mind the water levels.",
		"howto": "Dig a canal from the UPPER lock to every lower lock. Drag from the end of your canal, tile by tile — or tap the next tile. Drag back over your own canal to undo.\n\nEvery tile shows its water level, and water only flows downhill: your canal may step to a tile of equal or lower level, never to a higher one. The arrows point the way water would flow. Rocks and wheat fields cannot be dug through.\n\nYou have a limited number of digs and the daylight is fading. Reach every lock before dark. Stuck? HINT marks the next dig for 30 points.",
		"hint": "Only dig to equal or lower levels",
		"motif": "canallock",
		"has_levels": true,
		"bg_top": Color(0.075, 0.188, 0.141), "bg_bot": Color(0.043, 0.106, 0.086),
		"accent": Color(1.0, 0.722, 0.302), "accent2": Color(0.251, 0.749, 0.851),
		"panel": Color(0.055, 0.137, 0.110, 0.94),
	}

# ---------------------------------------------------------------- layout
func _layout() -> void:
	var area := Rect2(28, 98.0 + oy(), 836, 492)  # Patch Pass 4 viewport
	cell = minf(area.size.x / float(cols), area.size.y / float(rows))
	origin = Vector2(area.position.x + (area.size.x - cell * cols) / 2.0,
		area.position.y + (area.size.y - cell * rows) / 2.0)

func _center(p: Vector2i) -> Vector2:
	return origin + Vector2((float(p.x) + 0.5) * cell,
		(float(p.y) + 0.5) * cell)

func _cell_at(pos: Vector2) -> Vector2i:
	var gx := int(floor((pos.x - origin.x) / cell))
	var gy := int(floor((pos.y - origin.y) / cell))
	if gx < 0 or gy < 0 or gx >= cols or gy >= rows:
		return Vector2i(-1, -1)
	return Vector2i(gx, gy)

func _panel_rect() -> Rect2:
	return Rect2(888, 98.0 + oy(), W() - 916, 492)  # Patch Pass 4 viewport

func _button_rect(i: int) -> Rect2:
	# 0 undo, 1 clear, 2 hint — a row along the panel foot
	var panel := _panel_rect()
	var bw := (panel.size.x - 48.0) / 3.0
	return Rect2(panel.position.x + 16 + float(i) * (bw + 8),
		panel.end.y - 88, bw, 72)

func _say(text: String) -> void:
	msg = text
	msg_t = 3.0

func _idx(p: Vector2i) -> int:
	return p.y * cols + p.x

func _elev_at(p: Vector2i) -> int:
	return int(elev[_idx(p)])

# ---------------------------------------------------------------- setup
func reset_game() -> void:
	cols = mini(8 + level, 11)
	rows = mini(5 + (level - 1) / 2, 7)
	_layout()
	path.clear()
	scored_cells.clear()
	lock_scored.clear()
	pressing = false
	hint_cell = Vector2i(-1, -1)
	hint_t = 0.0
	bad_cell = Vector2i(-1, -1)
	bad_t = 0.0
	msg = ""
	msg_t = 0.0
	bot_t = 0
	time_total = clampf(170.0 - float(level) * 10.0, 100.0, 160.0)
	time_left = time_total
	_generate()
	path = [source]
	scored_cells[source] = true
	# Pace the bot so it neither wins during the screenshot sequence nor
	# dawdles past the self-test window, whatever the route length.
	var route := _solve_from(source, 0, {})
	var steps := maxi(1, route.size())
	bot_interval = maxi(7, int(ceil(205.0 / float(steps))))

func _generate() -> void:
	# Seeded per level so boards are stable. A long self-avoiding route
	# is dug first and the locks are placed along it; levels fall along
	# that route, blockers stay off it, and the solver must confirm
	# a route of decent length before the board is accepted.
	var r := RandomNumberGenerator.new()
	r.seed = 14000 + level * 977
	var lock_count := 1 if level < 3 else (2 if level < 6 else 3)
	var min_len := cols + rows + 6
	var min_route := cols + (lock_count - 1) * 4
	var best: Dictionary = {}
	var best_route := -1
	for attempt in 90:
		source = Vector2i(0, r.randi_range(0, rows - 1))
		var target_len := int(float(cols * rows) * 0.58)
		var full_path := _long_path(r, target_len)
		if full_path.size() < min_len:
			continue
		# final lock: the last route cell near the east edge
		var final_idx := -1
		for i in range(full_path.size() - 1, min_len - 2, -1):
			if (full_path[i] as Vector2i).x >= cols - 3:
				final_idx = i
				break
		if final_idx < min_len - 1:
			continue
		solution_path = full_path.slice(0, final_idx + 1)
		locks.clear()
		var ok := true
		var last_idx := 0
		for k in lock_count - 1:
			var want := int(float(final_idx) * float(k + 1)
				/ float(lock_count))
			var found := -1
			for i in range(maxi(want, last_idx + 4), final_idx - 3):
				if (solution_path[i] as Vector2i).x >= cols / 2:
					found = i
					break
			if found < 0:
				ok = false
				break
			locks.append(solution_path[found])
			last_idx = found
		if not ok:
			continue
		locks.append(solution_path[final_idx])
		_assign_levels(r)
		_place_blockers(r)
		var route := _solve_from(source, 0, {})
		if route.is_empty():
			continue
		var slack := maxi(3, 9 - level)
		dig_limit = route.size() + slack
		if route.size() >= min_route:
			return
		if route.size() > best_route:
			best_route = route.size()
			best = {"source": source, "locks": locks.duplicate(),
				"solution": solution_path.duplicate(),
				"elev": elev.duplicate(), "blocked": blocked.duplicate(),
				"dig": dig_limit}
	# Fallback: the best board seen. Its solution route guarantees it
	# can always be finished, even if a shortcut makes it shorter.
	if not best.is_empty():
		source = best["source"]
		locks = best["locks"]
		solution_path = best["solution"]
		elev = best["elev"]
		blocked = best["blocked"]
		dig_limit = int(best["dig"])

func _long_path(r: RandomNumberGenerator, target_len: int) -> Array:
	var path: Array = [source]
	var used := {source: true}
	var budget := [30000]
	_extend_path(r, path, used, target_len, budget)
	return path

func _extend_path(r: RandomNumberGenerator, path: Array, used: Dictionary,
		target_len: int, budget: Array) -> bool:
	# Backtracking search for a long self-avoiding path, Warnsdorff
	# style: try the neighbour with the fewest onward moves first, so
	# the route winds into corners instead of trapping itself.
	if path.size() >= target_len:
		return true
	if int(budget[0]) <= 0:
		return false
	budget[0] = int(budget[0]) - 1
	var head: Vector2i = path[path.size() - 1]
	var options: Array = []
	for d in DIRS:
		var n: Vector2i = head + d
		if n.x < 0 or n.y < 0 or n.x >= cols or n.y >= rows:
			continue
		if used.has(n):
			continue
		var onward := 0
		for d2 in DIRS:
			var m: Vector2i = n + d2
			if m.x >= 0 and m.y >= 0 and m.x < cols and m.y < rows \
					and not used.has(m) and m != head:
				onward += 1
		options.append([float(onward) + r.randf() * 0.9, n])
	options.sort_custom(func(a: Array, b: Array) -> bool:
		return float(a[0]) < float(b[0]))
	for opt in options:
		var n2: Vector2i = opt[1]
		path.append(n2)
		used[n2] = true
		if _extend_path(r, path, used, target_len, budget):
			return true
		path.pop_back()
		used.erase(n2)
		if int(budget[0]) <= 0:
			return false
	return false

func _assign_levels(r: RandomNumberGenerator) -> void:
	# Background levels fall from west to east with noise bumps the
	# player must route around; along the solution they fall smoothly
	# from 9 at the upper lock to 2 at the last lower lock, so water
	# can always flow the whole guaranteed route.
	elev.clear()
	for y in rows:
		for x in cols:
			var base := 9.0 - 5.0 * float(x) / float(maxi(cols - 1, 1))
			var v := int(round(base + r.randf_range(-2.6, 2.6)))
			elev.append(clampi(v, 1, 9))
	var n := solution_path.size()
	var curve := r.randf_range(0.8, 1.25)
	for i in n:
		var f := float(i) / float(maxi(n - 1, 1))
		var v2 := 9 - int(floor(7.0 * pow(f, curve)))
		elev[_idx(solution_path[i])] = clampi(v2, 2, 9)
	elev[_idx(source)] = 9

func _place_blockers(r: RandomNumberGenerator) -> void:
	blocked.clear()
	var on_solution := {}
	for p in solution_path:
		on_solution[p] = true
	var goal := mini(4 + level * 2, 14)
	var tries := 0
	while blocked.size() < goal and tries < 500:
		tries += 1
		var p := Vector2i(r.randi_range(0, cols - 1), r.randi_range(0, rows - 1))
		if on_solution.has(p) or blocked.has(p):
			continue
		blocked[p] = 1 if r.randf() < 0.55 else 2

# ---------------------------------------------------------------- solver
func _lock_mask(cells: Array) -> int:
	var mask := 0
	for i in locks.size():
		if cells.has(locks[i]):
			mask |= 1 << i
	return mask

func _tour_bound(pos: Vector2i, mask: int) -> int:
	# Admissible A* heuristic: shortest Manhattan tour from pos through
	# every lock not yet visited (ignoring slope and blockers).
	var todo: Array = []
	for i in locks.size():
		if not (mask & (1 << i)):
			todo.append(locks[i])
	if todo.is_empty():
		return 0
	var best := 999
	var orders: Array = [todo]
	if todo.size() == 2:
		orders.append([todo[1], todo[0]])
	elif todo.size() == 3:
		orders = [[todo[0], todo[1], todo[2]], [todo[0], todo[2], todo[1]],
			[todo[1], todo[0], todo[2]], [todo[1], todo[2], todo[0]],
			[todo[2], todo[0], todo[1]], [todo[2], todo[1], todo[0]]]
	for order in orders:
		var total := 0
		var cur := pos
		for lp_v in order:
			var lp: Vector2i = lp_v
			total += absi(lp.x - cur.x) + absi(lp.y - cur.y)
			cur = lp
		best = mini(best, total)
	return best

func _solve_from(start: Vector2i, start_mask: int, avoid: Dictionary) -> Array:
	# Exact A* over (cell, locks visited, cells already dug) respecting
	# the slope rule: a step may only go to an equal or lower level,
	# never through a blocker, and never back over the canal — so the
	# route returned is always diggable exactly as shown. Returns the
	# cells to dig next (start excluded), or [] if no route exists.
	var full := (1 << locks.size()) - 1
	var mask0 := start_mask | _lock_mask([start])
	if mask0 == full:
		return []
	# visited set as two bitmasks (boards are at most 11x7 = 77 cells)
	var lo0 := 0
	var hi0 := 0
	for p_v in avoid.keys():
		var p: Vector2i = p_v
		var id := _idx(p)
		if id < 62:
			lo0 |= 1 << id
		else:
			hi0 |= 1 << (id - 62)
	var sid := _idx(start)
	if sid < 62:
		lo0 |= 1 << sid
	else:
		hi0 |= 1 << (sid - 62)
	var nodes: Array = [{"pos": start, "mask": mask0, "g": 0,
		"f": _tour_bound(start, mask0), "parent": -1, "lo": lo0, "hi": hi0}]
	var heap: Array = [0]
	var seen := {}
	seen["%d,%d,%d,%d" % [sid, mask0, lo0, hi0]] = 0
	var expansions := 0
	while not heap.is_empty():
		# pop the lowest-f node from the binary heap
		var cur_i: int = heap[0]
		heap[0] = heap[heap.size() - 1]
		heap.pop_back()
		var hi_i := 0
		while true:
			var left := hi_i * 2 + 1
			var right := left + 1
			var smallest := hi_i
			if left < heap.size() and int(nodes[heap[left]]["f"]) \
					< int(nodes[heap[smallest]]["f"]):
				smallest = left
			if right < heap.size() and int(nodes[heap[right]]["f"]) \
					< int(nodes[heap[smallest]]["f"]):
				smallest = right
			if smallest == hi_i:
				break
			var tmp: int = heap[hi_i]
			heap[hi_i] = heap[smallest]
			heap[smallest] = tmp
			hi_i = smallest
		var cur: Dictionary = nodes[cur_i]
		expansions += 1
		if expansions > 80000:
			return []
		var pos: Vector2i = cur["pos"]
		for d in DIRS:
			var n: Vector2i = pos + d
			if n.x < 0 or n.y < 0 or n.x >= cols or n.y >= rows:
				continue
			if blocked.has(n):
				continue
			if _elev_at(n) > _elev_at(pos):
				continue
			var nid := _idx(n)
			var nlo := int(cur["lo"])
			var nhi := int(cur["hi"])
			if nid < 62:
				if nlo & (1 << nid):
					continue
				nlo |= 1 << nid
			else:
				if nhi & (1 << (nid - 62)):
					continue
				nhi |= 1 << (nid - 62)
			var nmask := int(cur["mask"]) | _lock_mask([n])
			var ng := int(cur["g"]) + 1
			var key := "%d,%d,%d,%d" % [nid, nmask, nlo, nhi]
			if seen.has(key) and int(seen[key]) <= ng:
				continue
			seen[key] = ng
			nodes.append({"pos": n, "mask": nmask, "g": ng,
				"f": ng + _tour_bound(n, nmask), "parent": cur_i,
				"lo": nlo, "hi": nhi})
			var node_i := nodes.size() - 1
			if nmask == full:
				var route: Array = []
				var walk := node_i
				while walk > 0:
					route.push_front(nodes[walk]["pos"])
					walk = int(nodes[walk]["parent"])
				return route
			# push onto the heap and bubble up
			heap.append(node_i)
			var up := heap.size() - 1
			while up > 0:
				var parent_i := (up - 1) / 2
				if int(nodes[heap[up]]["f"]) >= int(nodes[heap[parent_i]]["f"]):
					break
				var tmp2: int = heap[up]
				heap[up] = heap[parent_i]
				heap[parent_i] = tmp2
				up = parent_i
	return []

# ---------------------------------------------------------------- play
func _head() -> Vector2i:
	return path[path.size() - 1]

func _digs_used() -> int:
	return maxi(0, path.size() - 1)

func press(pos: Vector2) -> void:
	for i in 3:
		if _button_rect(i).grow(4.0).has_point(pos):
			if i == 0:
				_undo()
			elif i == 1:
				_clear()
			else:
				_use_hint()
			return
	var c := _cell_at(pos)
	if c.x < 0:
		return
	pressing = true
	_touch_cell(c)

func drag(pos: Vector2, _rel: Vector2) -> void:
	if not pressing:
		return
	var c := _cell_at(pos)
	if c.x >= 0:
		_touch_cell(c)

func release(_pos: Vector2) -> void:
	pressing = false

func _touch_cell(c: Vector2i) -> void:
	if state != ST_PLAYING or path.is_empty():
		return
	if c == _head():
		return
	var at := path.find(c)
	if at >= 0:
		# drag back over your own canal to undo the tail
		path.resize(at + 1)
		hint_cell = Vector2i(-1, -1)
		sfx("tap", 0.8)
		return
	if absi(c.x - _head().x) + absi(c.y - _head().y) == 1:
		_try_step(c)

func _try_step(c: Vector2i) -> bool:
	if blocked.has(c):
		_reject(c, "Rock and wheat cannot be dug.")
		return false
	if _elev_at(c) > _elev_at(_head()):
		_reject(c, "Uphill! Level %d to %d — water will not flow."
			% [_elev_at(_head()), _elev_at(c)])
		return false
	if _digs_used() >= dig_limit:
		_reject(c, "No digs left — undo or clear.")
		return false
	path.append(c)
	hint_cell = Vector2i(-1, -1)
	hint_t = 0.0
	if not scored_cells.has(c):
		scored_cells[c] = true
		add_score(15)
	burst(_center(c), accent2(), 7, 150.0)
	sfx("pop", 0.9 + minf(float(path.size()) * 0.015, 0.35))
	buzz(10)
	var li := locks.find(c)
	if li >= 0 and not lock_scored.has(li):
		lock_scored[li] = true
		add_score(150, _center(c), accent())
		burst(_center(c), accent(), 26, 300.0)
		sfx("success", 1.05)
		buzz(35)
		_say("Lock %s reached!" % LOCK_LETTERS[li])
	if _lock_mask(path) == (1 << locks.size()) - 1:
		var bonus := (dig_limit - _digs_used()) * 20 + int(time_left) * 2
		add_score(bonus)
		game_over(true, "Every lock reached with %d digs and %ds to spare. Bonus +%d."
			% [dig_limit - _digs_used(), int(time_left), bonus])
		return true
	if not _has_legal_step():
		_say("No downhill step from here — drag back to undo.")
		sfx("fail", 1.2)
	return true

func _reject(c: Vector2i, text: String) -> void:
	if bad_cell == c and bad_t > 0.0:
		return
	bad_cell = c
	bad_t = 0.7
	_say(text)
	sfx("fail", 1.25)
	do_shake(4.0)
	buzz(40)

func _has_legal_step() -> bool:
	if _digs_used() >= dig_limit:
		return false
	for d in DIRS:
		var n: Vector2i = _head() + d
		if n.x < 0 or n.y < 0 or n.x >= cols or n.y >= rows:
			continue
		if blocked.has(n) or path.has(n):
			continue
		if _elev_at(n) <= _elev_at(_head()):
			return true
	return false

func _undo() -> void:
	if state != ST_PLAYING or path.size() <= 1:
		return
	path.pop_back()
	hint_cell = Vector2i(-1, -1)
	sfx("tap", 0.8)
	_say("Last dig filled in.")

func _clear() -> void:
	if state != ST_PLAYING or path.size() <= 1:
		return
	path = [source]
	hint_cell = Vector2i(-1, -1)
	sfx("tap", 0.7)
	_say("Canal cleared — dig again.")

func _use_hint() -> void:
	if state != ST_PLAYING:
		return
	var avoid := {}
	for p in path:
		if p != _head():
			avoid[p] = true
	var route := _solve_from(_head(), _lock_mask(path), avoid)
	if route.is_empty():
		_say("No downhill route from here — undo some digs.")
		sfx("fail", 1.15)
		return
	hint_cell = route[0]
	hint_t = 2.5
	add_score(-30, Vector2(_button_rect(2).get_center().x,
		_button_rect(2).position.y - 36), accent2())
	sfx("select", 1.3)
	_say("Dig the glowing tile next.")

func tick_game(delta: float) -> void:
	if msg_t > 0.0:
		msg_t -= delta
	hint_t = maxf(0.0, hint_t - delta)
	bad_t = maxf(0.0, bad_t - delta)
	if state != ST_PLAYING:
		return
	time_left -= delta
	if time_left <= 0.0:
		time_left = 0.0
		sfx("gameover", 0.9)
		var reached := 0
		var mask := _lock_mask(path)
		for i in locks.size():
			if mask & (1 << i):
				reached += 1
		game_over(false, "Darkness fell with %d of %d locks reached."
			% [reached, locks.size()])

func hud_text() -> String:
	var reached := 0
	var mask := _lock_mask(path)
	for i in locks.size():
		if mask & (1 << i):
			reached += 1
	return "Lv%d Lock %d/%d" % [level, reached, locks.size()]

# ---------------------------------------------------------------- drawing
func _tile_col(e: int) -> Color:
	var f := float(e - 1) / 8.0
	return Color(0.36, 0.62, 0.38).lerp(Color(0.84, 0.71, 0.49), f)

func _downhill_dir(p: Vector2i) -> Vector2i:
	# direction water would flow: toward the lowest open neighbour
	var best := Vector2i.ZERO
	var best_e := _elev_at(p)
	for d in DIRS:
		var n: Vector2i = p + d
		if n.x < 0 or n.y < 0 or n.x >= cols or n.y >= rows:
			continue
		if blocked.has(n):
			continue
		if _elev_at(n) < best_e:
			best_e = _elev_at(n)
			best = d
	return best

func _draw_tile(c: Control, p: Vector2i) -> void:
	var rect := Rect2(origin + Vector2(float(p.x) * cell, float(p.y) * cell),
		Vector2(cell, cell)).grow(-2.0)
	var e := _elev_at(p)
	if blocked.has(p):
		if int(blocked[p]) == 1:
			# rock outcrop
			rrect(c, rect, 12, Color(0.42, 0.44, 0.48),
				Color(0.26, 0.27, 0.30), 3)
			var ctr := rect.get_center()
			c.draw_polygon(PackedVector2Array([
				ctr + Vector2(-cell * 0.34, cell * 0.28),
				ctr + Vector2(-cell * 0.20, -cell * 0.22),
				ctr + Vector2(cell * 0.02, -cell * 0.36),
				ctr + Vector2(cell * 0.30, -cell * 0.10),
				ctr + Vector2(cell * 0.36, cell * 0.28)]),
				PackedColorArray([Color(0.58, 0.60, 0.64)]))
			c.draw_polygon(PackedVector2Array([
				ctr + Vector2(-cell * 0.20, -cell * 0.22),
				ctr + Vector2(cell * 0.02, -cell * 0.36),
				ctr + Vector2(cell * 0.04, cell * 0.10),
				ctr + Vector2(-cell * 0.16, cell * 0.24)]),
				PackedColorArray([Color(0.70, 0.72, 0.76)]))
		else:
			# wheat field
			rrect(c, rect, 12, Color(0.88, 0.70, 0.30),
				Color(0.62, 0.48, 0.18), 3)
			for k in 5:
				var x := rect.position.x + cell * (0.18 + float(k) * 0.16)
				var sway := sin(time_alive * 1.8 + float(k) + float(p.x)) * 3.0
				c.draw_line(Vector2(x, rect.end.y - 8),
					Vector2(x + sway, rect.position.y + cell * 0.30),
					Color(0.72, 0.54, 0.16), 4.0, true)
				c.draw_circle(Vector2(x + sway, rect.position.y + cell * 0.26),
					cell * 0.07, Color(0.96, 0.80, 0.36))
		return
	rrect(c, rect, 12, _tile_col(e), Color(0, 0, 0, 0.22), 2)
	# water-level number on a backing pill
	var pill := Rect2(rect.position + Vector2(6, 6), Vector2(40, 36))
	rrect(c, pill, 12, Color(0.08, 0.16, 0.14, 0.88), Color(1, 1, 1, 0.5), 2)
	dtext(c, str(e), pill.get_center(), 27,
		Color(0.55, 0.90, 1.0) if e <= 3 else Color.WHITE)
	# downhill arrow (or a still-water dot in a hollow)
	var ctr2 := rect.get_center() + Vector2(cell * 0.16, cell * 0.20)
	var dir := _downhill_dir(p)
	if dir == Vector2i.ZERO:
		c.draw_circle(ctr2, 6.0, Color(0.10, 0.30, 0.42, 0.75))
	else:
		var dv := Vector2(dir)
		var tip := ctr2 + dv * cell * 0.20
		var perp := Vector2(-dv.y, dv.x)
		c.draw_line(ctr2 - dv * cell * 0.16, tip,
			Color(0.08, 0.32, 0.48, 0.9), 6.0, true)
		c.draw_polygon(PackedVector2Array([tip + dv * 4.0,
			tip - dv * cell * 0.13 + perp * cell * 0.10,
			tip - dv * cell * 0.13 - perp * cell * 0.10]),
			PackedColorArray([Color(0.08, 0.32, 0.48, 0.9)]))

func _draw_lock(c: Control, p: Vector2i, label: String, reached: bool,
		is_source: bool) -> void:
	var ctr := _center(p)
	var gw := cell * 0.30
	# stone posts and timber gates
	for side in [-1.0, 1.0]:
		var post := Rect2(ctr + Vector2(side * gw - 9, -cell * 0.36),
			Vector2(18, cell * 0.72))
		rrect(c, post, 6, Color(0.52, 0.50, 0.48), Color(0.32, 0.30, 0.28), 3)
		c.draw_circle(post.position + Vector2(9, 2), 8.0,
			Color(0.66, 0.64, 0.60))
	var gate := Rect2(ctr + Vector2(-gw, -cell * 0.30),
		Vector2(gw * 2.0, cell * 0.60))
	rrect(c, gate, 6, Color(0.48, 0.34, 0.20), Color(0.30, 0.20, 0.11), 3)
	for k in 3:
		var y := gate.position.y + gate.size.y * (0.28 + float(k) * 0.24)
		c.draw_line(Vector2(gate.position.x + 4, y),
			Vector2(gate.end.x - 4, y), Color(0.34, 0.23, 0.13), 5.0, true)
	c.draw_line(gate.position + Vector2(4, 4), gate.end - Vector2(4, 4),
		Color(0.34, 0.23, 0.13), 5.0, true)
	# water held behind the gates
	c.draw_rect(Rect2(gate.position + Vector2(3, gate.size.y * 0.62),
		Vector2(gate.size.x - 6, gate.size.y * 0.34)),
		Color(0.20, 0.62, 0.85, 0.85))
	# label pill under the gates
	var pill_w := 116.0 if is_source else 132.0
	var pill := Rect2(clampf(ctr.x - pill_w / 2.0, origin.x - 6.0,
		origin.x + cell * float(cols) - pill_w + 6.0),
		ctr.y + cell * 0.30, pill_w, 34)
	rrect(c, pill, 17, Color(0.06, 0.22, 0.30, 0.95),
		accent() if reached or is_source else Color(1, 1, 1, 0.55), 3)
	dtext(c, ("✓ " if reached and not is_source else "") + label,
		pill.get_center(), 24, accent() if reached else Color.WHITE)

func _draw_panel(c: Control) -> void:
	var panel := _panel_rect()
	rrect(c, panel, 20, panel_col(), Color(1, 1, 1, 0.25), 3)
	var cx := panel.get_center().x
	dtext(c, "CANAL LOCKS", Vector2(cx, panel.position.y + 32), 34, accent())
	dtext(c, "Dig downhill to every lock",
		Vector2(cx, panel.position.y + 64), 25, Color.WHITE, false)
	# lock checklist (rows stretch when there are fewer locks)
	var mask := _lock_mask(path)
	var row_h := 44.0 + float(3 - locks.size()) * 20.0
	var y := panel.position.y + 84.0
	for i in locks.size():
		var reached: bool = (mask & (1 << i)) != 0
		var row := Rect2(panel.position.x + 20, y, panel.size.x - 40, row_h)
		rrect(c, row, 14, Color(0.16, 0.48, 0.30, 0.9) if reached
			else Color(0, 0, 0, 0.30), Color(1, 1, 1, 0.30), 2)
		dtext(c, "%s Lock %s — %s" % ["✓" if reached else "○",
			LOCK_LETTERS[i], "reached" if reached else "waiting"],
			row.get_center(), 26, Color.WHITE)
		y += row_h + 8.0
	# digs meter
	y += 4.0
	dtext(c, "Digs %d / %d" % [_digs_used(), dig_limit],
		Vector2(cx, y + 13), 27, Color.WHITE)
	var bar := Rect2(panel.position.x + 24, y + 28, panel.size.x - 48, 24)
	rrect(c, bar, 12, Color(0, 0, 0, 0.40))
	var dfrac := clampf(float(_digs_used()) / float(maxi(dig_limit, 1)),
		0.0, 1.0)
	if dfrac > 0.02:
		rrect(c, Rect2(bar.position, Vector2(bar.size.x * dfrac, bar.size.y)),
			12, accent2() if _digs_used() < dig_limit
			else Color(0.98, 0.42, 0.36))
	# daylight meter
	y += 62.0
	dtext(c, "Daylight %d:%02d" % [int(time_left) / 60, int(time_left) % 60],
		Vector2(cx, y + 13), 27, Color.WHITE)
	var bar2 := Rect2(panel.position.x + 24, y + 28, panel.size.x - 48, 24)
	rrect(c, bar2, 12, Color(0, 0, 0, 0.40))
	var tfrac := clampf(time_left / maxf(time_total, 1.0), 0.0, 1.0)
	if tfrac > 0.02:
		rrect(c, Rect2(bar2.position,
			Vector2(bar2.size.x * tfrac, bar2.size.y)), 12,
			accent() if time_left > 30.0 else Color(0.98, 0.50, 0.34))
	y += 62.0
	# level legend, when the panel has room for it
	if y + 54.0 < panel.end.y - 156.0:
		dtext(c, "Level 9 high → 1 low", Vector2(cx, y + 12), 25,
			Color(1, 1, 1, 0.9), false)
		var chip_w := (panel.size.x - 64.0) / 9.0
		for k in 9:
			var chip := Rect2(panel.position.x + 32 + float(k) * chip_w,
				y + 28, chip_w - 4, 24)
			rrect(c, chip, 7, _tile_col(9 - k), Color(0, 0, 0, 0.30), 1)
	# message, wrapped over two lines
	var line := msg if msg_t > 0.0 else "Arrows point downhill"
	var words := line.split(" ")
	var lines: Array = [""]
	for wd in words:
		if (lines[lines.size() - 1] as String).length() + wd.length() > 26 \
				and lines.size() < 2:
			lines.append(wd)
		else:
			lines[lines.size() - 1] = ((lines[lines.size() - 1] as String)
				+ " " + wd).strip_edges()
	var msg_y := panel.end.y - 148.0
	rrect(c, Rect2(panel.position.x + 16, msg_y - 26, panel.size.x - 32, 52),
		18, Color(0, 0, 0, 0.38))
	for i in lines.size():
		dtext(c, lines[i], Vector2(cx, msg_y - 12 + float(i) * 26.0), 24,
			Color(1.0, 0.80, 0.62) if msg_t > 0.0 else Color.WHITE,
			msg_t > 0.0)
	# buttons
	var labels := ["Undo", "Clear", "HINT −30"]
	var btn_cols: Array[Color] = [Color(0.30, 0.36, 0.62),
		Color(0.42, 0.34, 0.52), Color(0.55, 0.38, 0.08)]
	for i in 3:
		var rect := _button_rect(i)
		rrect(c, Rect2(rect.position + Vector2(0, 5), rect.size), 20,
			Color(0, 0, 0, 0.30))
		rrect(c, rect, 20, btn_cols[i], Color(1, 1, 1, 0.55), 3)
		rrect(c, Rect2(rect.position + Vector2(8, 7),
			Vector2(rect.size.x - 16, 22)), 11, Color(1, 1, 1, 0.20))
		dtext(c, labels[i], rect.get_center() + Vector2(0, 3),
			21 if i == 2 else 28, Color.WHITE, i != 2)

func draw_game(c: Control) -> void:
	# board backing
	var board := Rect2(origin - Vector2(12, 12),
		Vector2(cell * cols + 24, cell * rows + 24))
	rrect(c, board, 22, Color(0.10, 0.26, 0.18, 0.95),
		Color(1, 1, 1, 0.28), 3)
	for y in rows:
		for x in cols:
			_draw_tile(c, Vector2i(x, y))
	# the dug canal: earthen banks, then water with a flowing sheen
	if path.size() >= 2:
		for pass_i in 2:
			var wdt := cell * (0.54 if pass_i == 0 else 0.40)
			var colr := Color(0.36, 0.28, 0.18) if pass_i == 0 \
				else Color(0.16, 0.58, 0.85)
			for k in range(1, path.size()):
				c.draw_line(_center(path[k - 1]), _center(path[k]), colr, wdt, true)
			for p in path:
				c.draw_circle(_center(p), wdt * 0.5, colr)
		# flow sparkles drifting from the upper lock to the head
		var total := float(path.size() - 1)
		for k in 7:
			var f := fposmod(time_alive * 0.35 + float(k) / 7.0, 1.0) * total
			var seg := mini(int(f), path.size() - 2)
			var p: Vector2 = _center(path[seg]).lerp(_center(path[seg + 1]),
				f - float(seg))
			c.draw_circle(p, 5.0, Color(1, 1, 1, 0.75))
	# level numbers stay readable over the dug canal
	for p in path:
		if p == source or locks.has(p):
			continue
		var npill := Rect2(origin + Vector2(float(p.x) * cell + 4,
			float(p.y) * cell + 4), Vector2(38, 34))
		rrect(c, npill, 11, Color(0.08, 0.16, 0.14, 0.88),
			Color(1, 1, 1, 0.5), 2)
		dtext(c, str(_elev_at(p)), npill.get_center(), 26, Color.WHITE)
	# locks over their tiles
	_draw_lock(c, source, "UPPER", true, true)
	var mask := _lock_mask(path)
	for i in locks.size():
		_draw_lock(c, locks[i], "LOCK " + LOCK_LETTERS[i],
			(mask & (1 << i)) != 0, false)
	# head marker: the dig face
	if not path.is_empty() and state == ST_PLAYING:
		var hp := _center(_head())
		var ring := cell * 0.34 + sin(time_alive * 5.0) * 4.0
		c.draw_arc(hp, ring, 0, TAU, 36, Color(1.0, 0.86, 0.40, 0.95), 5.0, true)
		c.draw_circle(hp, 9.0, accent())
	if hint_t > 0.0 and hint_cell.x >= 0:
		var hp2 := _center(hint_cell)
		var ring2 := cell * 0.40 + sin(time_alive * 7.0) * 5.0
		c.draw_arc(hp2, ring2, 0, TAU, 36, Color(1.0, 0.86, 0.40, 0.95), 6.0, true)
		rrect(c, Rect2(hp2 + Vector2(-38, -cell * 0.30 - 17), Vector2(76, 34)),
			17, Color(0, 0, 0, 0.62))
		dtext(c, "DIG", hp2 + Vector2(0, -cell * 0.30), 26, accent())
	if bad_t > 0.0 and bad_cell.x >= 0:
		var br := Rect2(origin + Vector2(float(bad_cell.x) * cell,
			float(bad_cell.y) * cell), Vector2(cell, cell)).grow(-2.0)
		rrect(c, br, 12, Color(0.95, 0.25, 0.20, bad_t * 0.55))
		dtext(c, "✕", br.get_center(), 44, Color.WHITE)
	_draw_panel(c)

func selftest_step(_i: int) -> void:
	bot_t += 1
	# Solver bot: exact A* from the dig face, respecting the slope rule and
	# the canal already dug, then tap the next tile of the route. Paced
	# by bot_interval (set from the route length) so screenshots catch
	# the canal mid-dig with a pause screen.
	if bot_t % bot_interval != 0 or path.is_empty():
		return
	var avoid := {}
	for p in path:
		if p != _head():
			avoid[p] = true
	var route := _solve_from(_head(), _lock_mask(path), avoid)
	if route.is_empty():
		return
	press(_center(route[0]))
	release(_center(route[0]))

# Menu motif (extracted verbatim from core draw_menu_art, "canallock" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	center.y += 30
	# terraced levels stepping down, a canal dropping
	# through lock gates to a narrowboat below
	var clp_panel := Rect2(center + Vector2(-196, -152),
		Vector2(392, 304))
	rrect(c, clp_panel, 30, Color(0.78, 0.88, 0.72))
	c.draw_circle(center + Vector2(-142, -112), 28.0,
		Color(1.0, 0.86, 0.52))
	# terraces: high tan ground falling to low green
	var clp_terraces: Array = [
		[Vector2(-196, -58), Vector2(150, 210), Color(0.84, 0.71, 0.49)],
		[Vector2(-70, -18), Vector2(140, 170), Color(0.72, 0.70, 0.46)],
		[Vector2(46, 22), Vector2(150, 130), Color(0.52, 0.68, 0.42)],
		[Vector2(46, 92), Vector2(150, 60), Color(0.36, 0.62, 0.38)]]
	for clp_t in clp_terraces:
		var clp_tr := Rect2(center + (clp_t[0] as Vector2),
			clp_t[1] as Vector2)
		c.draw_rect(clp_tr, clp_t[2] as Color)
		c.draw_line(clp_tr.position,
			clp_tr.position + Vector2(clp_tr.size.x, 0),
			(clp_t[2] as Color).darkened(0.25), 5.0, true)
	# water-level number pills on the terraces
	var clp_levels: Array = [[Vector2(-158, -34), "9"],
		[Vector2(-34, 6), "7"], [Vector2(82, 46), "5"],
		[Vector2(150, 112), "3"]]
	for clp_lv in clp_levels:
		var clp_pill := Rect2(center + (clp_lv[0] as Vector2)
			- Vector2(19, 17), Vector2(38, 34))
		rrect(c, clp_pill, 11, Color(0.08, 0.16, 0.14, 0.9),
			Color(1, 1, 1, 0.55), 2)
		dtext(c, clp_lv[1] as String, clp_pill.get_center(), 26,
			Color.WHITE)
	# downhill arrows between terraces
	for clp_k in 3:
		var clp_ap: Vector2 = center + Vector2(
			-92.0 + float(clp_k) * 104.0, -52.0 + float(clp_k) * 42.0)
		c.draw_line(clp_ap, clp_ap + Vector2(30, 16),
			Color(0.08, 0.32, 0.48), 7.0, true)
		c.draw_polygon(PackedVector2Array([
			clp_ap + Vector2(42, 22), clp_ap + Vector2(18, 24),
			clp_ap + Vector2(30, 4)]),
			PackedColorArray([Color(0.08, 0.32, 0.48)]))
	# the canal: banks, then water stepping down
	var clp_canal: Array = [Vector2(-196, -6), Vector2(-58, -6),
		Vector2(-58, 34), Vector2(58, 34), Vector2(58, 116),
		Vector2(196, 116)]
	for clp_pass in 2:
		var clp_w: float = 34.0 if clp_pass == 0 else 24.0
		var clp_col := Color(0.36, 0.28, 0.18) if clp_pass == 0 \
			else Color(0.16, 0.58, 0.85)
		for clp_k in range(1, clp_canal.size()):
			c.draw_line(center + (clp_canal[clp_k - 1] as Vector2),
				center + (clp_canal[clp_k] as Vector2),
				clp_col, clp_w, true)
		for clp_p in clp_canal:
			c.draw_circle(center + (clp_p as Vector2), clp_w * 0.5,
				clp_col)
	for clp_k in 6:
		var clp_fx: float = -170.0 + float(clp_k) * 62.0 \
			+ sin(time_alive * 2.4 + float(clp_k) * 1.7) * 5.0
		var clp_fy: float = -6.0 if clp_k < 2 else \
			(34.0 if clp_k < 4 else 116.0)
		c.draw_circle(center + Vector2(clp_fx, clp_fy), 4.5,
			Color(1, 1, 1, 0.8))
	# lock gates where the canal drops
	var clp_gate: Vector2 = center + Vector2(58, 72)
	for clp_side in [-1.0, 1.0]:
		var clp_post := Rect2(clp_gate
			+ Vector2(clp_side * 34.0 - 9.0, -44), Vector2(18, 92))
		rrect(c, clp_post, 6, Color(0.52, 0.50, 0.48),
			Color(0.32, 0.30, 0.28), 3)
		c.draw_circle(clp_post.position + Vector2(9, 2), 8.0,
			Color(0.66, 0.64, 0.60))
	var clp_beam := Rect2(clp_gate + Vector2(-34, -34),
		Vector2(68, 76))
	rrect(c, clp_beam, 6, Color(0.48, 0.34, 0.20),
		Color(0.30, 0.20, 0.11), 3)
	for clp_k in 3:
		var clp_by: float = clp_beam.position.y + 18.0 \
			+ float(clp_k) * 20.0
		c.draw_line(Vector2(clp_beam.position.x + 4, clp_by),
			Vector2(clp_beam.end.x - 4, clp_by),
			Color(0.34, 0.23, 0.13), 5.0, true)
	c.draw_line(clp_beam.position + Vector2(4, 4),
		clp_beam.end - Vector2(4, 4), Color(0.34, 0.23, 0.13), 5.0, true)
	# narrowboat waiting below the lock
	var clp_boat: Vector2 = center + Vector2(128,
		104.0 + sin(time_alive * 1.6) * 3.0)
	c.draw_polygon(PackedVector2Array([
		clp_boat + Vector2(-52, 0), clp_boat + Vector2(52, 0),
		clp_boat + Vector2(38, 20), clp_boat + Vector2(-38, 20)]),
		PackedColorArray([Color(0.72, 0.22, 0.20)]))
	rrect(c, Rect2(clp_boat + Vector2(-34, -26), Vector2(52, 26)),
		6, Color(0.96, 0.90, 0.78), Color(0.45, 0.32, 0.18), 3)
	rrect(c, Rect2(clp_boat + Vector2(-38, -34), Vector2(60, 10)),
		5, Color(0.16, 0.42, 0.52))
	c.draw_circle(clp_boat + Vector2(30, -14), 7.0, accent())
	# trees on the high ground
	for clp_k in 3:
		var clp_tx: float = -168.0 + float(clp_k) * 52.0
		c.draw_line(center + Vector2(clp_tx, -58),
			center + Vector2(clp_tx, -86),
			Color(0.36, 0.25, 0.16), 8.0, true)
		c.draw_circle(center + Vector2(clp_tx, -100), 22.0,
			Color(0.16, 0.48, 0.26))
		c.draw_circle(center + Vector2(clp_tx - 14, -88), 15.0,
			Color(0.22, 0.58, 0.30))
	rrect(c, clp_panel, 30, Color(0, 0, 0, 0),
		Color(0.07, 0.24, 0.16), 8)
