# Desert Ruins Maze — an explorer, three scarabs and a buried gate
# in a sandstone ruin maze. The twist: sand drifts pile up against
# the ruin walls and periodically collapse, knocking a shortcut
# through the stone — but the same shifting sand also buries open
# passages shut and swallows the exit beacon, hiding the gate.
# Every burial is BFS-validated first, so a route to the scarabs
# and the gate always survives; which route is the question.
# Distinct from regrowing hedges, lantern darkness, scheduled
# stalls, ice sliding, rolling carts, gear junctions and leaf-
# buried breadcrumbs: here the walls themselves move.
extends "res://scripts/core.gd"

const DIRS: Array = [Vector2i(0, -1), Vector2i(1, 0),
	Vector2i(0, 1), Vector2i(-1, 0)]
const BITS: Array = [1, 2, 4, 8]  # N E S W

var cols: int = 12
var rows: int = 7
var walls: Array = []          # walls[y][x] bitmask of walled sides
var scarabs: Dictionary = {}   # Vector2i -> true
var scarabs_got: int = 0
var start_cell := Vector2i(0, 6)
var exit_cell := Vector2i(11, 0)
var player_cell := Vector2i(0, 6)
var target_cell := Vector2i(0, 6)
var prev_cell := Vector2i(0, 6)
var player_pos := Vector2(0, 6)
var moving: bool = false
var move_dir := Vector2i.ZERO
var queued_dir := Vector2i.ZERO
var face_dir := Vector2i(1, 0)
# Drift piles against walled edges, key "x,y,di" (di 1=E or 2=S,
# canonical) -> {"a": Vector2i, "di": int, "pile": float 0..1}.
var drifts: Dictionary = {}
var shortcuts: Dictionary = {}  # opened edge key -> used bool
var beacon_buried: bool = false
var beacon_t: float = 0.0       # auto-uncover countdown while buried
var drift_t: float = 8.0        # seconds until the next sand shift
var drift_warn: float = 0.0     # >0 while telegraphing a shift
var collapses: int = 0
var burials: int = 0
var hearts: int = 3
var time_left: float = 120.0
var clock: float = 0.0
var msg: String = ""
var msg_t: float = 0.0
var bump_t: float = 0.0
var bump_msg_cd: float = 0.0
var ended: bool = false
var cell_px: float = 76.0
var origin := Vector2(28, 108)
var swipe_acc := Vector2.ZERO
var visited: Dictionary = {}
var sand_motes: Array = []      # {p, v, r} blowing sand
var mote_t: float = 0.0

func game_config() -> Dictionary:
	return {
		"title": "Desert Ruins Maze",
		"subtitle": "Sand drifts open shortcuts.",
		"howto": "Swipe, tap a direction, or use the arrow pad to guide the explorer through the ruined maze. Gather the 3 scarabs to unseal the gate, then reach it before the sun takes your 3 hearts — each scorching costs a heart and buys 45 more seconds.\n\nSand drifts pile against the stone walls. When the sand shifts, a heavy drift may collapse and knock a shortcut through the ruin — cross it for a bonus. But shifting sand also buries open passages shut and can swallow the exit beacon, hiding the gate until the wind uncovers it. A route always survives; it just may not be the one you planned.\n\nLater ruins are larger and the sand shifts more often.",
		"hint": "Drifts collapse into shortcuts!",
		"motif": "desertruinsmaze",
		"has_levels": true,
		"bg_top": Color(0.227, 0.141, 0.063), "bg_bot": Color(0.110, 0.063, 0.031),
		"accent": Color(1.0, 0.702, 0.278), "accent2": Color(0.184, 0.831, 0.769),
		"panel": Color(0.165, 0.102, 0.055, 0.94),
	}

func hud_text() -> String:
	return "Lv%d  %d/3  %ds" % [level, scarabs_got,
		maxi(0, int(ceil(time_left)))]

func _layout() -> void:
	cell_px = minf(996.0 / float(cols), 548.0 / float(rows))
	origin = Vector2(28.0, 104.0 + (548.0 - cell_px * float(rows)) / 2.0)

func _panel_x() -> float:
	return origin.x + cell_px * float(cols) + 20.0

func _center(p: Vector2i) -> Vector2:
	return origin + Vector2((float(p.x) + 0.5) * cell_px,
		(float(p.y) + 0.5) * cell_px)

func _pos_px(p: Vector2) -> Vector2:
	return origin + Vector2((p.x + 0.5) * cell_px,
		(p.y + 0.5) * cell_px)

func _in_bounds(p: Vector2i) -> bool:
	return p.x >= 0 and p.y >= 0 and p.x < cols and p.y < rows

func _edge_open(p: Vector2i, di: int) -> bool:
	var n: Vector2i = p + DIRS[di]
	if not _in_bounds(n):
		return false
	return (int(walls[p.y][p.x]) & int(BITS[di])) == 0

func _set_wall(p: Vector2i, di: int, on: bool) -> void:
	var n: Vector2i = p + DIRS[di]
	if on:
		walls[p.y][p.x] = int(walls[p.y][p.x]) | int(BITS[di])
		if _in_bounds(n):
			walls[n.y][n.x] = int(walls[n.y][n.x]) \
				| int(BITS[(di + 2) % 4])
	else:
		walls[p.y][p.x] = int(walls[p.y][p.x]) & ~int(BITS[di])
		if _in_bounds(n):
			walls[n.y][n.x] = int(walls[n.y][n.x]) \
				& ~int(BITS[(di + 2) % 4])

# Canonical key for the edge between two adjacent cells.
func _edge_key(a: Vector2i, b: Vector2i) -> String:
	var d: Vector2i = b - a
	var di: int = DIRS.find(d)
	if di == 1 or di == 2:
		return "%d,%d,%d" % [a.x, a.y, di]
	return "%d,%d,%d" % [b.x, b.y, (di + 2) % 4]

# BFS route (cells from `from` to `to` inclusive); [] if none.
func _path(from: Vector2i, to: Vector2i) -> Array:
	if from == to:
		return [from]
	var prev: Dictionary = {from: from}
	var queue: Array = [from]
	while not queue.is_empty():
		var cur: Vector2i = queue.pop_front()
		for di in 4:
			if not _edge_open(cur, di):
				continue
			var n: Vector2i = cur + DIRS[di]
			if prev.has(n):
				continue
			prev[n] = cur
			if n == to:
				queue.clear()
				break
			queue.append(n)
	if not prev.has(to):
		return []
	var path: Array = [to]
	var cur2: Vector2i = to
	while cur2 != from:
		cur2 = prev[cur2]
		path.push_front(cur2)
	return path

func _generate() -> void:
	# Recursive-backtracker perfect maze, then braid a few loops so
	# a buried passage reroutes you instead of trapping you.
	walls.clear()
	for y in rows:
		var row_arr: Array = []
		for x in cols:
			row_arr.append(15)
		walls.append(row_arr)
	var seen: Dictionary = {start_cell: true}
	var stack: Array = [start_cell]
	while not stack.is_empty():
		var cur: Vector2i = stack[stack.size() - 1]
		var options: Array = []
		for di in 4:
			var n: Vector2i = cur + DIRS[di]
			if _in_bounds(n) and not seen.has(n):
				options.append(di)
		if options.is_empty():
			stack.pop_back()
			continue
		var di2: int = int(options[rng.randi() % options.size()])
		var nxt: Vector2i = cur + DIRS[di2]
		_set_wall(cur, di2, false)
		seen[nxt] = true
		stack.append(nxt)
	var braids: int = 5 + mini(level, 4)
	for b in braids:
		var p := Vector2i(rng.randi_range(0, cols - 1),
			rng.randi_range(0, rows - 1))
		var di3: int = rng.randi() % 4
		if _in_bounds(p + DIRS[di3]):
			_set_wall(p, di3, false)
	# Scarabs: one early on the route, two in far dead ends.
	scarabs.clear()
	var route: Array = _path(start_cell, exit_cell)
	if route.size() > 8:
		var early: Vector2i = route[mini(6, route.size() - 2)]
		if early != start_cell and early != exit_cell:
			scarabs[early] = true
	var dead_ends: Array = []
	for y in rows:
		for x in cols:
			var p2 := Vector2i(x, y)
			if p2 == start_cell or p2 == exit_cell:
				continue
			var degree: int = 0
			for di in 4:
				if _edge_open(p2, di):
					degree += 1
			if degree == 1:
				dead_ends.append(p2)
	dead_ends.shuffle()
	dead_ends.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		return _path(start_cell, a).size() > _path(start_cell, b).size())
	for p3 in dead_ends:
		if scarabs.size() >= 3:
			break
		if not scarabs.has(p3):
			scarabs[p3] = true
	var guard: int = 0
	while scarabs.size() < 3 and guard < 80:
		guard += 1
		var p4 := Vector2i(rng.randi_range(0, cols - 1),
			rng.randi_range(0, rows - 1))
		if p4 != start_cell and p4 != exit_cell:
			scarabs[p4] = true
	# Seed drift piles against random walled internal edges. Piles
	# start part-grown so the first collapse comes early.
	drifts.clear()
	var walled: Array = []
	for y in rows:
		for x in cols:
			for di in [1, 2]:
				var p5 := Vector2i(x, y)
				if _in_bounds(p5 + DIRS[di]) \
						and not _edge_open(p5, di):
					walled.append([p5, di])
	walled.shuffle()
	var drift_n: int = mini(9 + mini(level, 4), walled.size())
	for i in drift_n:
		var e: Array = walled[i]
		var a: Vector2i = e[0]
		var di4: int = int(e[1])
		drifts[_edge_key(a, a + DIRS[di4])] = {
			"a": a, "di": di4,
			"pile": rng.randf_range(0.35, 0.92)}

func reset_game() -> void:
	cols = 12 + mini(level - 1, 2)
	rows = 7 + (1 if level >= 3 else 0)
	start_cell = Vector2i(0, rows - 1)
	exit_cell = Vector2i(cols - 1, 0)
	_layout()
	_generate()
	player_cell = start_cell
	target_cell = start_cell
	prev_cell = start_cell
	player_pos = Vector2(start_cell)
	moving = false
	move_dir = Vector2i.ZERO
	queued_dir = Vector2i.ZERO
	face_dir = Vector2i(1, 0)
	shortcuts.clear()
	beacon_buried = false
	beacon_t = 0.0
	drift_t = rng.randf_range(7.0, 9.0)
	drift_warn = 0.0
	collapses = 0
	burials = 0
	hearts = 3
	scarabs_got = 0
	time_left = 115.0 + float(mini(level, 5)) * 8.0
	clock = 0.0
	msg = ""
	msg_t = 0.0
	bump_t = 0.0
	bump_msg_cd = 0.0
	ended = false
	visited = {start_cell: true}
	sand_motes.clear()
	mote_t = 0.0

func _set_msg(text: String) -> void:
	msg = text
	msg_t = 3.0

func _pop_at(cell: Vector2i, dy: float) -> Vector2:
	var px: Vector2 = _center(cell)
	return Vector2(clampf(px.x, 210.0, 810.0),
		clampf(px.y + dy, 196.0, 540.0))

func _queue_dir(d: Vector2i) -> void:
	queued_dir = d
	if not moving and d != Vector2i.ZERO:
		_try_step(d)

func _try_step(d: Vector2i) -> bool:
	var di: int = DIRS.find(d)
	if di < 0 or moving or ended:
		return false
	if not _edge_open(player_cell, di):
		bump_t = 0.22
		face_dir = d
		sfx("tap", 0.55)
		if bump_msg_cd <= 0.0:
			bump_msg_cd = 1.8
			var key: String = _edge_key(player_cell, player_cell + d)
			if drifts.has(key) \
					and float(drifts[key]["pile"]) > 0.55:
				_set_msg("A heavy drift leans here…")
			else:
				_set_msg("Solid sandstone that way")
		queued_dir = Vector2i.ZERO
		return false
	prev_cell = player_cell
	target_cell = player_cell + d
	move_dir = d
	face_dir = d
	moving = true
	sfx("tap", 1.3)
	return true

func _arrive() -> void:
	player_cell = target_cell
	player_pos = Vector2(player_cell)
	moving = false
	if not visited.has(player_cell):
		visited[player_cell] = true
		add_score(2)
	# Crossing a freshly collapsed drift pays a shortcut bonus once.
	var key: String = _edge_key(prev_cell, player_cell)
	if shortcuts.has(key) and not bool(shortcuts[key]):
		shortcuts[key] = true
		add_score(40, _pop_at(player_cell, -52.0), accent())
		popup(_pop_at(player_cell, -116.0), "Shortcut!",
			Color(0.55, 1.0, 0.62))
		burst(_center(player_cell), accent(), 16, 220.0)
		sfx("success", 1.15)
	if scarabs.has(player_cell):
		scarabs.erase(player_cell)
		scarabs_got += 1
		add_score(100, _pop_at(player_cell, -52.0), accent2())
		popup(_pop_at(player_cell, -116.0),
			"Scarab %d/3" % scarabs_got, accent())
		burst(_center(player_cell), accent2(), 24, 270.0)
		sfx("collect", 1.0 + float(scarabs_got) * 0.12)
		buzz(35)
		if scarabs_got >= 3:
			_set_msg("The gate is unsealed!")
		_update_hud()
	if player_cell == exit_cell:
		if scarabs_got >= 3:
			ended = true
			queued_dir = Vector2i.ZERO
			add_score(250 + int(time_left) * 3,
				Vector2(500, 300), accent2())
			popup(Vector2(500, 236), "Out of the ruins!", accent())
			burst(_center(exit_cell), accent(), 36, 340.0)
			game_over(true,
				"Escaped in %.0fs with %d scarabs.\nDrifts collapsed: %d, passages buried: %d"
				% [clock, scarabs_got, collapses, burials])
			return
		_set_msg("Gate sealed — %d more scarab%s"
			% [3 - scarabs_got, "s" if 3 - scarabs_got > 1 else ""])
		sfx("fail", 0.9)
		queued_dir = Vector2i.ZERO
		return
	if queued_dir != Vector2i.ZERO:
		if not _try_step(queued_dir):
			queued_dir = Vector2i.ZERO

# ---------------------------------------------------------- sand shifts
func _drift_interval() -> float:
	return clampf(11.5 - float(level) * 0.7, 7.5, 11.5)

func _do_shift() -> void:
	drift_t = _drift_interval() * rng.randf_range(0.85, 1.2)
	var roll: float = rng.randf()
	if roll < 0.45 and _collapse_drift():
		return
	if roll < 0.82 and _bury_passage():
		return
	_toggle_beacon()

func _collapse_drift() -> bool:
	# A heavy pile slumps and knocks its wall through: a shortcut.
	var mature: Array = []
	for key in drifts.keys():
		if float(drifts[key]["pile"]) >= 0.55:
			mature.append(key)
	if mature.is_empty():
		# Nothing heavy enough yet — the wind just feeds the piles.
		for key in drifts.keys():
			var dr: Dictionary = drifts[key]
			dr["pile"] = minf(1.0, float(dr["pile"]) + 0.22)
		_set_msg("Sand piles higher on the walls")
		sfx("bounce", 0.8)
		return true
	var key2: String = str(mature[rng.randi() % mature.size()])
	var dr2: Dictionary = drifts[key2]
	var a: Vector2i = dr2["a"]
	var di: int = int(dr2["di"])
	drifts.erase(key2)
	_set_wall(a, di, false)
	shortcuts[key2] = false
	collapses += 1
	var mid: Vector2 = (_center(a) + _center(a + DIRS[di])) / 2.0
	burst(mid, Color(0.94, 0.78, 0.47), 30, 300.0)
	burst(mid, Color(0.72, 0.55, 0.34), 16, 200.0)
	do_shake(5.0)
	sfx("hit", 0.7)
	buzz(40)
	popup(Vector2(clampf(mid.x, 230.0, 790.0),
		clampf(mid.y - 56.0, 200.0, 530.0)),
		"Drift collapsed!", accent())
	_set_msg("A drift collapsed — shortcut!")
	return true

func _bury_passage() -> bool:
	# Shifting sand fills an open passage shut. BFS-validate first:
	# the explorer must still reach the gate and every scarab.
	var anchor: Vector2i = target_cell if moving else player_cell
	var candidates: Array = []
	for y in rows:
		for x in cols:
			for di in [1, 2]:
				var p := Vector2i(x, y)
				var n: Vector2i = p + DIRS[di]
				if not _in_bounds(n) or not _edge_open(p, di):
					continue
				# Never bury the ground under anyone's feet.
				if p == anchor or n == anchor or p == player_cell \
						or n == player_cell or p == exit_cell \
						or n == exit_cell or scarabs.has(p) \
						or scarabs.has(n):
					continue
				candidates.append([p, di])
	candidates.shuffle()
	for e in candidates:
		var p2: Vector2i = e[0]
		var di2: int = int(e[1])
		_set_wall(p2, di2, true)
		var ok: bool = not _path(anchor, exit_cell).is_empty()
		if ok:
			for s in scarabs.keys():
				if _path(anchor, s).is_empty():
					ok = false
					break
		if not ok:
			_set_wall(p2, di2, false)
			continue
		# Buried. A fresh drift starts piling on the filled edge,
		# so a later collapse may reopen it.
		var key: String = _edge_key(p2, p2 + DIRS[di2])
		drifts[key] = {"a": p2, "di": di2, "pile": 0.18}
		burials += 1
		var mid: Vector2 = (_center(p2)
			+ _center(p2 + DIRS[di2])) / 2.0
		burst(mid, Color(0.94, 0.78, 0.47), 26, 260.0)
		sfx("hit", 0.55)
		buzz(30)
		popup(Vector2(clampf(mid.x, 230.0, 790.0),
			clampf(mid.y - 56.0, 200.0, 530.0)),
			"Passage buried!", Color(1.0, 0.62, 0.45))
		_set_msg("Sand buried a passage!")
		return true
	return false

func _toggle_beacon() -> void:
	if beacon_buried:
		beacon_buried = false
		beacon_t = 0.0
		burst(_center(exit_cell), accent2(), 20, 240.0)
		sfx("success", 1.2)
		_set_msg("Wind uncovered the gate beacon!")
	else:
		beacon_buried = true
		beacon_t = 16.0
		burst(_center(exit_cell), Color(0.94, 0.78, 0.47), 24, 240.0)
		sfx("bounce", 0.65)
		_set_msg("Sand swallowed the gate beacon!")

func tick_game(delta: float) -> void:
	if ended:
		return
	clock += delta
	msg_t = maxf(0.0, msg_t - delta)
	bump_t = maxf(0.0, bump_t - delta)
	bump_msg_cd = maxf(0.0, bump_msg_cd - delta)
	time_left -= delta
	# Drifts keep piling against their walls between shifts.
	for key in drifts.keys():
		var dr: Dictionary = drifts[key]
		dr["pile"] = minf(1.0, float(dr["pile"]) + delta * 0.016)
	# Timed sand shifts, telegraphed so they never feel unfair.
	if drift_warn > 0.0:
		drift_warn -= delta
		if drift_warn <= 0.0:
			_do_shift()
	else:
		drift_t -= delta
		if drift_t <= 0.0:
			drift_warn = 1.8
			sfx("hit", 1.5)
			_set_msg("Sand is shifting…")
	if beacon_buried:
		beacon_t -= delta
		if beacon_t <= 0.0:
			_toggle_beacon()
	# Blowing sand motes, denser while a shift is telegraphed.
	mote_t -= delta
	if mote_t <= 0.0:
		mote_t = 0.05 if drift_warn > 0.0 else 0.16
		sand_motes.append({
			"p": Vector2(-16.0, rng.randf_range(110.0, 650.0)),
			"v": Vector2(rng.randf_range(150.0, 330.0)
				* (1.7 if drift_warn > 0.0 else 1.0),
				rng.randf_range(-24.0, 24.0)),
			"r": rng.randf_range(1.6, 3.6)})
		if sand_motes.size() > 130:
			sand_motes.pop_front()
	var mi: int = sand_motes.size() - 1
	while mi >= 0:
		var mo: Dictionary = sand_motes[mi]
		var p: Vector2 = mo["p"]
		p += (mo["v"] as Vector2) * delta
		p.y += sin(clock * 4.0 + p.x * 0.02) * 18.0 * delta
		mo["p"] = p
		if p.x > W() + 20.0:
			sand_motes.remove_at(mi)
		mi -= 1
	if moving:
		var dest := Vector2(target_cell)
		var d: Vector2 = dest - player_pos
		var step: float = 3.4 * delta
		if d.length() <= step:
			_arrive()
			if ended:
				return
		else:
			player_pos += d.normalized() * step
	if time_left <= 0.0 and not ended:
		hearts -= 1
		buzz(80)
		do_shake(7.0)
		if hearts <= 0:
			ended = true
			game_over(false,
				"The sun claimed the ruins with %d of 3 scarabs found."
				% scarabs_got)
		else:
			time_left = 45.0
			sfx("fail", 0.8)
			_set_msg("Sun scorches you! %d heart%s left"
				% [hearts, "s" if hearts > 1 else ""])
			_update_hud()

func _dpad_rects() -> Dictionary:
	var px: float = _panel_x()
	var pw: float = W() - px - 20.0
	var cx: float = px + pw / 2.0
	var cy: float = 548.0
	var s := 66.0
	return {
		Vector2i(0, -1): Rect2(cx - s / 2.0, cy - s - 6.0, s, s),
		Vector2i(0, 1): Rect2(cx - s / 2.0, cy + 6.0, s, s),
		Vector2i(-1, 0): Rect2(cx - s - 6.0 - s / 2.0,
			cy - s / 2.0, s, s),
		Vector2i(1, 0): Rect2(cx + 6.0 + s / 2.0,
			cy - s / 2.0, s, s),
	}

func press(pos: Vector2) -> void:
	pos -= _scene_off()  # Patch Pass 4 viewport
	_layout()
	swipe_acc = Vector2.ZERO
	var pad: Dictionary = _dpad_rects()
	for d in pad.keys():
		if (pad[d] as Rect2).has_point(pos):
			_queue_dir(d)
			return
	var rel: Vector2 = pos - _pos_px(player_pos)
	if pos.x < _panel_x() - 8.0 and pos.y > 84.0:
		if absf(rel.x) > absf(rel.y):
			_queue_dir(Vector2i(1 if rel.x > 0.0 else -1, 0))
		else:
			_queue_dir(Vector2i(0, 1 if rel.y > 0.0 else -1))

func drag(pos: Vector2, rel: Vector2) -> void:
	swipe_acc += rel
	if swipe_acc.length() < 34.0:
		return
	if absf(swipe_acc.x) > absf(swipe_acc.y):
		_queue_dir(Vector2i(1 if swipe_acc.x > 0.0 else -1, 0))
	else:
		_queue_dir(Vector2i(0, 1 if swipe_acc.y > 0.0 else -1))
	swipe_acc = Vector2.ZERO

# ---------------------------------------------------------------- drawing
func _hash2(x: int, y: int, k: int) -> float:
	var v: int = (x * 374761393 + y * 668265263 + k * 1442695041) \
		& 0x7fffffff
	return float(v % 1000) / 1000.0

func ellipse_pts(centre: Vector2, rx: float, ry: float,
		rot: float = 0.0) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in 22:
		var a: float = float(i) / 22.0 * TAU
		pts.append(centre + Vector2(cos(a) * rx, sin(a) * ry).rotated(rot))
	return pts

func draw_scarab(c: Control, centre: Vector2, s: float) -> void:
	var bob: float = sin(time_alive * 3.4 + centre.x * 0.05) * 3.0
	var p: Vector2 = centre + Vector2(0, bob)
	c.draw_circle(p, s * 0.52,
		Color(accent2(), 0.20 + 0.09 * sin(time_alive * 4.2)))
	# legs
	for side in [-1.0, 1.0]:
		for li in 3:
			var ly: float = -s * 0.16 + float(li) * s * 0.20
			c.draw_line(p + Vector2(side * s * 0.20, ly),
				p + Vector2(side * s * 0.44, ly + s * 0.14),
				Color(0.10, 0.28, 0.26), 4.5, true)
	# wing cases, split down the middle
	c.draw_polygon(ellipse_pts(p + Vector2(0, s * 0.04),
		s * 0.30, s * 0.38), PackedColorArray([Color(0.10, 0.62, 0.58)]))
	c.draw_polygon(ellipse_pts(p + Vector2(-s * 0.13, s * 0.02),
		s * 0.15, s * 0.33), PackedColorArray([Color(0.16, 0.78, 0.70)]))
	c.draw_line(p + Vector2(0, -s * 0.32), p + Vector2(0, s * 0.40),
		Color(0.05, 0.34, 0.32), 3.5, true)
	# gold sun disc the scarab pushes, head below it
	c.draw_circle(p + Vector2(0, -s * 0.44), s * 0.17, accent())
	c.draw_circle(p + Vector2(-s * 0.05, -s * 0.50), s * 0.06,
		Color(1, 1, 1, 0.75))
	c.draw_circle(p + Vector2(0, -s * 0.30), s * 0.13,
		Color(0.08, 0.40, 0.38))
	c.draw_circle(p + Vector2(-s * 0.11, -s * 0.08), s * 0.055,
		Color(1, 1, 1, 0.65))

func draw_explorer(c: Control, centre: Vector2, s: float) -> void:
	var bob: float = sin(time_alive * (11.0 if moving else 2.6)) \
		* (2.4 if moving else 1.1)
	var p: Vector2 = centre + Vector2(0, bob)
	if bump_t > 0.0:
		p += Vector2(face_dir) * bump_t * 15.0
	var face: float = -1.0 if face_dir.x < 0 else 1.0
	c.draw_circle(centre + Vector2(0, s * 0.44), s * 0.28,
		Color(0.35, 0.22, 0.10, 0.45))
	var shirt: Color = Color(0.82, 0.72, 0.52)
	var skin: Color = Color(0.92, 0.68, 0.48)
	# backpack behind
	rrect(c, Rect2(p + Vector2(-face * s * 0.34 - s * 0.13,
		-s * 0.10), Vector2(s * 0.26, s * 0.42)), 8,
		Color(0.45, 0.30, 0.16))
	# legs with a walking step
	var step: float = sin(time_alive * 12.0) * s * 0.09 \
		if moving else 0.0
	for side in [-1.0, 1.0]:
		var foot: Vector2 = p + Vector2(side * s * 0.14,
			s * 0.46 + step * side)
		c.draw_line(p + Vector2(side * s * 0.10, s * 0.20), foot,
			Color(0.42, 0.34, 0.22), s * 0.15, true)
		c.draw_circle(foot, s * 0.09, Color(0.30, 0.20, 0.12))
	# torso, belt, arms (one swings, one holds a torch)
	c.draw_polygon(ellipse_pts(p + Vector2(0, s * 0.06),
		s * 0.27, s * 0.30), PackedColorArray([shirt]))
	rrect(c, Rect2(p + Vector2(-s * 0.24, s * 0.18),
		Vector2(s * 0.48, s * 0.10)), 4, Color(0.40, 0.26, 0.14))
	var swing: float = sin(time_alive * 12.0) * s * 0.10 \
		if moving else 0.0
	c.draw_line(p + Vector2(-face * s * 0.22, -s * 0.06),
		p + Vector2(-face * s * 0.34, s * 0.22 + swing), skin, s * 0.13, true)
	var hand: Vector2 = p + Vector2(face * s * 0.36, -s * 0.02)
	c.draw_line(p + Vector2(face * s * 0.22, -s * 0.06), hand,
		skin, s * 0.13, true)
	c.draw_line(hand, hand + Vector2(face * s * 0.08, -s * 0.30),
		Color(0.36, 0.22, 0.12), 6.0, true)
	var flame: Vector2 = hand + Vector2(face * s * 0.08, -s * 0.40)
	c.draw_circle(flame, s * 0.17,
		Color(1.0, 0.62, 0.20, 0.30 + 0.10 * sin(time_alive * 9.0)))
	c.draw_polygon(ellipse_pts(flame, s * 0.085, s * 0.15),
		PackedColorArray([Color(1.0, 0.66, 0.22)]))
	c.draw_polygon(ellipse_pts(flame + Vector2(0, s * 0.04),
		s * 0.045, s * 0.09), PackedColorArray([Color(1.0, 0.88, 0.45)]))
	# head under a wide-brim hat
	var head: Vector2 = p + Vector2(face * s * 0.04, -s * 0.34)
	c.draw_circle(head, s * 0.21, skin)
	c.draw_circle(head + Vector2(face * s * 0.08, -s * 0.02),
		s * 0.045, Color(0.14, 0.10, 0.08))
	c.draw_arc(head + Vector2(face * s * 0.06, s * 0.06), s * 0.07,
		PI * 0.15, PI * 0.8, 10, Color(0.45, 0.28, 0.18), 3.0, true)
	c.draw_polygon(ellipse_pts(head + Vector2(0, -s * 0.14),
		s * 0.36, s * 0.10), PackedColorArray([Color(0.76, 0.58, 0.32)]))
	c.draw_polygon(ellipse_pts(head + Vector2(0, -s * 0.20),
		s * 0.20, s * 0.15), PackedColorArray([Color(0.84, 0.66, 0.38)]))
	rrect(c, Rect2(head + Vector2(-s * 0.20, -s * 0.20),
		Vector2(s * 0.40, s * 0.07)), 3, Color(0.55, 0.30, 0.16))

# Patch Pass 4 viewport: scene block centred vertically on tall
# screens (oy() = half the height beyond the 1280/720 base);
# draw_game draws at +_scene_off() after the backdrop, press/drag
# subtract it, burst/popup positions (scene coords) gain it here.
# Strict no-op at base size, where oy() == 0.
func _scene_off() -> Vector2:
	return Vector2(0.0, oy())
func burst(pos: Vector2, color: Color, count: int = 18,
		speed: float = 260.0) -> void:
	super.burst(pos + _scene_off(), color, count, speed)
func popup(pos: Vector2, text: String,
		color: Color = Color(1, 0.9, 0.4)) -> void:
	super.popup(pos + _scene_off(), text, color)

# Patch Pass 8 maze cell-label re-layout: pill wider than the
# smallest cell, clamped inside the board, drawn after the walls
# so START/EXIT stay legible at the highest level.
func _cell_label(c: Control, text: String, ctr: Vector2, fsize: int,
		fg: Color, bg: Color, board: Rect2, pill_w: float) -> void:
	var ph: float = float(fsize) + 12.0
	var px: float = clampf(ctr.x, board.position.x + pill_w / 2.0 + 2.0,
		board.position.x + board.size.x - pill_w / 2.0 - 2.0)
	var py: float = clampf(ctr.y, board.position.y + ph / 2.0 + 2.0,
		board.position.y + board.size.y - ph / 2.0 - 2.0)
	rrect(c, Rect2(px - pill_w / 2.0, py - ph / 2.0, pill_w, ph),
		int(ph / 2.0), bg)
	dtext(c, text, Vector2(px, py), fsize, fg)

func draw_game(c: Control) -> void:
	_layout()
	c.draw_set_transform(scene_off() - Vector2(ox(), 0.0), 0.0, Vector2.ONE)  # Patch Pass 4 viewport
	var board := Rect2(origin - Vector2(12, 12),
		Vector2(cell_px * float(cols) + 24.0,
			cell_px * float(rows) + 24.0))
	rrect(c, board.grow(6.0), 24, Color(0.30, 0.19, 0.09),
		Color(accent(), 0.55), 3)
	# sun-baked sand floor with speckles and worn flagstones
	for y in rows:
		for x in cols:
			var rect := Rect2(origin + Vector2(float(x) * cell_px,
				float(y) * cell_px), Vector2(cell_px, cell_px))
			var floor_col: Color = Color(0.85, 0.68, 0.42) \
				if (x + y) % 2 == 0 else Color(0.80, 0.62, 0.38)
			c.draw_rect(rect, floor_col)
			if _hash2(x, y, 77) > 0.62:
				rrect(c, Rect2(rect.position + Vector2(
					cell_px * 0.16, cell_px * 0.20),
					Vector2(cell_px * 0.68, cell_px * 0.60)), 8,
					Color(0.72, 0.56, 0.36, 0.55))
			for k in 4:
				var sp: Vector2 = rect.position + Vector2(
					6.0 + _hash2(x, y, k * 3 + 1) * (cell_px - 12.0),
					6.0 + _hash2(x, y, k * 5 + 2) * (cell_px - 12.0))
				c.draw_circle(sp, 2.2, Color(0.62, 0.46, 0.26, 0.6))
			# START label drawn after the walls below (Patch 8)
	# footprints on visited sand
	for v in visited.keys():
		var ctr: Vector2 = _center(v)
		for off in [Vector2(0, 5), Vector2(-10, -7), Vector2(10, -7)]:
			c.draw_circle(ctr + off, 4.2 if off.y > 0.0 else 3.0,
				Color(0.58, 0.42, 0.24, 0.55))
	_draw_gate(c)
	for s in scarabs.keys():
		draw_scarab(c, _center(s), cell_px * 0.92)
	# sandstone walls
	for y in rows:
		for x in cols:
			var p := Vector2i(x, y)
			var tl: Vector2 = origin + Vector2(float(x) * cell_px,
				float(y) * cell_px)
			_draw_edge(c, p, 0, tl, tl + Vector2(cell_px, 0))
			_draw_edge(c, p, 3, tl, tl + Vector2(0, cell_px))
			if y == rows - 1:
				_draw_edge(c, p, 2, tl + Vector2(0, cell_px),
					tl + Vector2(cell_px, cell_px))
			if x == cols - 1:
				_draw_edge(c, p, 1, tl + Vector2(cell_px, 0),
					tl + Vector2(cell_px, cell_px))
	# drift piles leaning on their walls, growing with the pile
	for key in drifts.keys():
		var dr: Dictionary = drifts[key]
		var a: Vector2i = dr["a"]
		var di: int = int(dr["di"])
		var pile: float = float(dr["pile"])
		var mid: Vector2 = (_center(a) + _center(a + DIRS[di])) / 2.0
		var along: Vector2 = Vector2(DIRS[di]).orthogonal()
		var rx: float = cell_px * (0.16 + pile * 0.30)
		var ry: float = cell_px * (0.10 + pile * 0.20)
		var rot: float = along.angle()
		c.draw_polygon(ellipse_pts(mid + Vector2(0, cell_px * 0.06),
			rx, ry, rot), PackedColorArray([Color(0.90, 0.73, 0.45)]))
		c.draw_polygon(ellipse_pts(mid - Vector2(0, cell_px * 0.03),
			rx * 0.68, ry * 0.70, rot),
			PackedColorArray([Color(0.96, 0.81, 0.54)]))
		if pile >= 0.55:
			# heavy drifts tremble: this wall may go next shift
			var tremble: float = sin(time_alive * 14.0
				+ mid.x * 0.1) * 1.6
			for g in 3:
				c.draw_circle(mid + along * (float(g - 1)
					* cell_px * 0.22) + Vector2(tremble,
					-cell_px * 0.16), 2.6,
					Color(0.98, 0.86, 0.58, 0.9))
	_cell_label(c, "START", _center(start_cell)
		+ Vector2(0, cell_px * 0.30), 24, Color(0.30, 0.19, 0.08),
		Color(0.97, 0.92, 0.75, 0.96), board, 100.0)
	if not beacon_buried:
		var gate_unlocked: bool = scarabs_got >= 3
		_cell_label(c, "GATE" if gate_unlocked else "SEALED",
			_center(exit_cell) + Vector2(0, cell_px * 0.34 + 14.0),
			24, Color(0.62, 1.0, 0.66) if gate_unlocked
			else Color.WHITE, Color(0.20, 0.12, 0.05, 0.88), board,
			86.0 if gate_unlocked else 120.0)
	draw_explorer(c, _pos_px(player_pos), cell_px * 0.94)
	# blowing sand over everything
	for mo_v in sand_motes:
		var mo: Dictionary = mo_v
		var mp: Vector2 = mo["p"]
		c.draw_line(mp, mp + Vector2(14, 0),
			Color(0.97, 0.85, 0.58, 0.55), float(mo["r"]), true)
	_draw_panel(c)
	c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)  # Patch Pass 4 viewport

func _draw_gate(c: Control) -> void:
	var ec: Vector2 = _center(exit_cell)
	var unlocked: bool = scarabs_got >= 3
	if beacon_buried:
		# the whole gate under a sand mound — no beacon, no label
		c.draw_polygon(ellipse_pts(ec + Vector2(0, cell_px * 0.14),
			cell_px * 0.48, cell_px * 0.34),
			PackedColorArray([Color(0.90, 0.73, 0.45)]))
		c.draw_polygon(ellipse_pts(ec + Vector2(0, cell_px * 0.02),
			cell_px * 0.34, cell_px * 0.26),
			PackedColorArray([Color(0.95, 0.80, 0.53)]))
		c.draw_polygon(ellipse_pts(ec - Vector2(0, cell_px * 0.08),
			cell_px * 0.18, cell_px * 0.15),
			PackedColorArray([Color(0.98, 0.86, 0.60)]))
		for g in 5:
			c.draw_circle(ec + Vector2(
				(_hash2(g, 3, 9) - 0.5) * cell_px * 0.7,
				(_hash2(g, 7, 4) - 0.5) * cell_px * 0.4),
				2.4, Color(0.70, 0.53, 0.30, 0.8))
		return
	c.draw_circle(ec, cell_px * 0.47,
		Color(accent2(), 0.26 + 0.11 * sin(time_alive * 4.0))
		if unlocked else Color(0.55, 0.45, 0.32, 0.16))
	# twin pillars, lintel and a dark doorway
	for side in [-1.0, 1.0]:
		var px: float = ec.x + side * cell_px * 0.30
		rrect(c, Rect2(px - cell_px * 0.11, ec.y - cell_px * 0.40,
			cell_px * 0.22, cell_px * 0.82), 6,
			Color(0.66, 0.50, 0.32))
		rrect(c, Rect2(px - cell_px * 0.15, ec.y - cell_px * 0.46,
			cell_px * 0.30, cell_px * 0.12), 5,
			Color(0.74, 0.57, 0.37))
	rrect(c, Rect2(ec.x - cell_px * 0.46, ec.y - cell_px * 0.52,
		cell_px * 0.92, cell_px * 0.16), 6, Color(0.74, 0.57, 0.37))
	c.draw_rect(Rect2(ec.x - cell_px * 0.19, ec.y - cell_px * 0.36,
		cell_px * 0.38, cell_px * 0.78),
		Color(0.08, 0.16, 0.15) if unlocked
		else Color(0.16, 0.12, 0.09))
	if not unlocked:
		# sealing slab with scarab sockets
		c.draw_rect(Rect2(ec.x - cell_px * 0.19,
			ec.y - cell_px * 0.36, cell_px * 0.38, cell_px * 0.78),
			Color(0.58, 0.44, 0.28))
		for k2 in 3:
			var sp: Vector2 = ec + Vector2(0,
				(float(k2) - 1.0) * cell_px * 0.24)
			if k2 < scarabs_got:
				draw_scarab(c, sp, cell_px * 0.34)
			else:
				c.draw_arc(sp, cell_px * 0.085, 0, TAU, 18,
					Color(0.30, 0.21, 0.12, 0.8), 3.0, true)
	# beacon gem on the lintel, pulsing while uncovered
	var gem: Vector2 = ec + Vector2(0, -cell_px * 0.44)
	c.draw_circle(gem, cell_px * 0.16,
		Color(accent2(), 0.35 + 0.15 * sin(time_alive * 5.0)))
	c.draw_polygon(PackedVector2Array([
		gem + Vector2(0, -cell_px * 0.11),
		gem + Vector2(cell_px * 0.08, 0),
		gem + Vector2(0, cell_px * 0.11),
		gem + Vector2(-cell_px * 0.08, 0)]),
		PackedColorArray([accent2() if unlocked
			else Color(0.45, 0.62, 0.58)]))
	# GATE/SEALED label drawn after the walls in draw_game (Patch 8)

func _draw_edge(c: Control, p: Vector2i, di: int, a: Vector2,
		b: Vector2) -> void:
	var walled: bool = (int(walls[p.y][p.x]) & int(BITS[di])) != 0
	if not walled and _in_bounds(p + DIRS[di]):
		return
	# sandstone block run: dark mortar, lit top, brick joints
	var thick: float = cell_px * 0.30
	c.draw_line(a, b, Color(0.42, 0.29, 0.16), thick, true)
	c.draw_line(a, b, Color(0.62, 0.46, 0.29), thick * 0.78, true)
	c.draw_line(a + Vector2(0, -thick * 0.22),
		b + Vector2(0, -thick * 0.22),
		Color(0.76, 0.59, 0.38), thick * 0.30, true)
	var side: Vector2 = (b - a).normalized().orthogonal()
	for i in 3:
		var t: float = (float(i) + 0.5) / 3.0
		var bp: Vector2 = a.lerp(b, t)
		c.draw_line(bp - side * thick * 0.36,
			bp + side * thick * 0.36,
			Color(0.42, 0.29, 0.16, 0.75), 3.0, true)
		if _hash2(p.x * 4 + di, p.y * 4, i) > 0.55:
			c.draw_circle(bp + side * thick * 0.18, 3.0,
				Color(0.50, 0.36, 0.21, 0.8))
	c.draw_circle(a, thick * 0.52, Color(0.58, 0.43, 0.27))
	c.draw_circle(b, thick * 0.52, Color(0.58, 0.43, 0.27))

func _draw_panel(c: Control) -> void:
	var px: float = _panel_x()
	var pw: float = W() - px - 20.0
	var cx: float = px + pw / 2.0
	rrect(c, Rect2(px, 92, pw, 556), 24, Color(0.16, 0.10, 0.05, 0.92),
		Color(accent(), 0.45), 2)
	dtext(c, "RUINS", Vector2(cx, 126), 26, accent())
	# hearts
	for i in 3:
		var hp: Vector2 = Vector2(cx + float(i - 1) * 46.0, 168)
		c.draw_polygon(heart_points(hp, 17.0),
			PackedColorArray([Color(0.96, 0.36, 0.38) if i < hearts
				else Color(1, 1, 1, 0.18)]))
	# scarab tally
	for i in 3:
		var sp: Vector2 = Vector2(cx + float(i - 1) * 52.0, 222)
		if i < scarabs_got:
			draw_scarab(c, sp, 52.0)
		else:
			c.draw_arc(sp, 15.0, 0, TAU, 22,
				Color(1, 1, 1, 0.35), 3.0, true)
	dtext(c, "scarabs %d/3" % scarabs_got, Vector2(cx, 262), 25,
		Color(1, 1, 1, 0.85))
	# sun timer bar
	var frac: float = clampf(time_left / 140.0, 0.0, 1.0)
	rrect(c, Rect2(px + 18, 286, pw - 36, 16), 8,
		Color(1, 1, 1, 0.16))
	if frac > 0.01:
		rrect(c, Rect2(px + 18, 286, (pw - 36) * frac, 16), 8,
			Color(0.96, 0.45, 0.30) if time_left < 20.0 else accent())
	rrect(c, Rect2(cx - 62, 279, 124, 30), 15, Color(0, 0, 0, 0.55))
	dtext(c, "sun %ds" % maxi(0, int(ceil(time_left))),
		Vector2(cx, 294), 21, Color.WHITE)
	# next sand shift countdown
	var shift_frac: float = 1.0 if drift_warn > 0.0 else clampf(
		1.0 - drift_t / _drift_interval(), 0.0, 1.0)
	rrect(c, Rect2(px + 18, 322, pw - 36, 16), 8,
		Color(1, 1, 1, 0.16))
	if shift_frac > 0.01:
		rrect(c, Rect2(px + 18, 322, (pw - 36) * shift_frac, 16), 8,
			Color(0.96, 0.62, 0.30) if drift_warn > 0.0
			else Color(0.90, 0.73, 0.45))
	rrect(c, Rect2(cx - 94, 315, 188, 30), 15, Color(0, 0, 0, 0.55))
	dtext(c, "sand shifting!" if drift_warn > 0.0 else "next drift",
		Vector2(cx, 330), 21, Color.WHITE)
	dtext(c, "beacon buried" if beacon_buried else "beacon shining",
		Vector2(cx, 362), 24,
		Color(1.0, 0.72, 0.50) if beacon_buried else accent2())
	# message, wrapped by hand into short panel lines
	if msg_t > 0.0 and msg != "":
		var words: PackedStringArray = msg.split(" ")
		var lines: Array = []
		var cur_line: String = ""
		for wd in words:
			if cur_line.length() + wd.length() > 15 \
					and cur_line != "":
				lines.append(cur_line)
				cur_line = wd
			else:
				cur_line = wd if cur_line == "" \
					else cur_line + " " + wd
		if cur_line != "":
			lines.append(cur_line)
		for li in mini(lines.size(), 3):
			dtext(c, str(lines[li]),
				Vector2(cx, 394.0 + float(li) * 28.0), 22,
				Color(1, 1, 1, 0.92))
	# D-pad
	var pad: Dictionary = _dpad_rects()
	var arrows: Dictionary = {Vector2i(0, -1): "▲",
		Vector2i(0, 1): "▼", Vector2i(-1, 0): "◀",
		Vector2i(1, 0): "▶"}
	for d in pad.keys():
		var r: Rect2 = pad[d]
		var active: bool = queued_dir == d \
			or (moving and move_dir == d)
		rrect(c, r, 20, accent().darkened(0.08) if active
			else Color(0.30, 0.20, 0.11, 0.95),
			Color(1, 1, 1, 0.55), 2)
		dtext(c, str(arrows[d]), r.get_center(), 32,
			Color(0.28, 0.16, 0.05) if active
			else Color(1, 1, 1, 0.95))

func selftest_step(_i: int) -> void:
	# Bot BFS-plans to the nearest remaining scarab, then the gate,
	# replanning after every sand shift like a player would.
	if ended:
		return
	var anchor: Vector2i = target_cell if moving else player_cell
	var goal: Vector2i = exit_cell
	var best_len: int = 100000
	for s in scarabs.keys():
		var route: Array = _path(anchor, s)
		if route.size() >= 2 and route.size() < best_len:
			best_len = route.size()
			goal = s
	var path: Array = _path(anchor, goal)
	if path.size() < 2:
		return
	var next: Vector2i = path[1]
	var dir: Vector2i = next - anchor
	if moving:
		queued_dir = dir
	else:
		_queue_dir(dir)

# Menu motif (extracted verbatim from core draw_menu_art, "desertruinsmaze" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	center.y += 26
	# desert ruins panel: pillars and lintel over a mini
	# maze, a drift collapsing through one wall, the
	# explorer and a scarab below, gate gem shining
	var drm_panel := Rect2(center + Vector2(-196, -152),
		Vector2(392, 304))
	rrect(c, drm_panel, 30, Color(0.16, 0.10, 0.05))
	# sunset bands behind the ruins
	for drm_band in 4:
		var drm_by: float = -152.0 + float(drm_band) * 44.0
		c.draw_rect(Rect2(center + Vector2(-196, drm_by),
			Vector2(392, 44)),
			Color(0.55 - float(drm_band) * 0.07,
				0.30 - float(drm_band) * 0.03, 0.14))
	c.draw_circle(center + Vector2(-128, -96), 40.0,
		Color(1.0, 0.72, 0.32, 0.35))
	c.draw_circle(center + Vector2(-128, -96), 27.0,
		Color(1.0, 0.80, 0.42))
	# distant dunes
	for drm_dune in 3:
		var drm_dx: float = -118.0 + float(drm_dune) * 118.0
		var drm_pts := PackedVector2Array()
		for drm_di in 18:
			var drm_da: float = float(drm_di) / 17.0 * PI
			drm_pts.append(center + Vector2(
				drm_dx + cos(drm_da) * 80.0,
				-6.0 - sin(drm_da) * 34.0))
		c.draw_polygon(drm_pts,
			PackedColorArray([Color(0.72, 0.52, 0.30)]))
	# standing pillars with a broken lintel
	for drm_pil in 3:
		var drm_px: float = -150.0 + float(drm_pil) * 128.0
		var drm_ph: float = 92.0 - float(drm_pil % 2) * 22.0
		rrect(c, Rect2(center + Vector2(drm_px - 17,
			-30.0 - drm_ph), Vector2(34, drm_ph)), 6,
			Color(0.66, 0.50, 0.32))
		rrect(c, Rect2(center + Vector2(drm_px - 23,
			-42.0 - drm_ph), Vector2(46, 14)), 5,
			Color(0.76, 0.59, 0.38))
		for drm_joint in 3:
			var drm_jy: float = -30.0 - drm_ph \
				+ float(drm_joint + 1) * drm_ph / 4.0
			c.draw_line(center + Vector2(drm_px - 17, drm_jy),
				center + Vector2(drm_px + 17, drm_jy),
				Color(0.42, 0.29, 0.16, 0.8), 3.0, true)
	rrect(c, Rect2(center + Vector2(-178, -148),
		Vector2(210, 20)), 7, Color(0.76, 0.59, 0.38))
	# gate gem on the lintel end
	var drm_gem: Vector2 = center + Vector2(96, -122)
	c.draw_circle(drm_gem, 26.0,
		Color(accent2(), 0.30 + 0.12 * sin(time_alive * 5.0)))
	c.draw_polygon(PackedVector2Array([
		drm_gem + Vector2(0, -17), drm_gem + Vector2(12, 0),
		drm_gem + Vector2(0, 17), drm_gem + Vector2(-12, 0)]),
		PackedColorArray([accent2()]))
	# sand floor of the maze court
	c.draw_rect(Rect2(center + Vector2(-196, -8),
		Vector2(392, 160)), Color(0.85, 0.68, 0.42))
	c.draw_rect(Rect2(center + Vector2(-196, -8),
		Vector2(392, 26)), Color(0.90, 0.73, 0.46))
	# mini maze walls, one breached by the collapsed drift
	var drm_walls: Array = [
		[Vector2(-180, 34), Vector2(-52, 34)],
		[Vector2(-52, 34), Vector2(-52, 96)],
		[Vector2(-180, 96), Vector2(-118, 96)],
		[Vector2(30, 34), Vector2(168, 34)],
		[Vector2(102, 34), Vector2(102, 96)],
		[Vector2(30, 96), Vector2(168, 96)],
		[Vector2(-118, 130), Vector2(30, 130)],
	]
	for drm_w in drm_walls:
		var drm_wa: Vector2 = center + drm_w[0]
		var drm_wb: Vector2 = center + drm_w[1]
		c.draw_line(drm_wa, drm_wb,
			Color(0.42, 0.29, 0.16), 17.0, true)
		c.draw_line(drm_wa, drm_wb,
			Color(0.62, 0.46, 0.29), 13.0, true)
		c.draw_line(drm_wa + Vector2(0, -4),
			drm_wb + Vector2(0, -4),
			Color(0.76, 0.59, 0.38), 5.0, true)
	# the collapsed drift: sand spilling through the breach
	var drm_breach: Vector2 = center + Vector2(-11, 65)
	for drm_spill in 4:
		var drm_sr: float = 34.0 - float(drm_spill) * 6.0
		var drm_spts := PackedVector2Array()
		for drm_si in 20:
			var drm_sa: float = float(drm_si) / 20.0 * TAU
			drm_spts.append(drm_breach + Vector2(
				cos(drm_sa) * drm_sr * 1.25,
				sin(drm_sa) * drm_sr * 0.62
				+ float(drm_spill) * 7.0))
		c.draw_polygon(drm_spts, PackedColorArray([
			Color(0.90 + float(drm_spill) * 0.02,
				0.73 + float(drm_spill) * 0.03, 0.45)]))
	for drm_grain in 6:
		c.draw_circle(drm_breach + Vector2(
			-38.0 + float(drm_grain) * 15.0,
			-26.0 - float(drm_grain % 3) * 9.0
			+ sin(time_alive * 6.0 + float(drm_grain)) * 3.0),
			3.0, Color(0.98, 0.86, 0.58, 0.9))
	# a heavy drift still leaning on the right wall
	var drm_lean: Vector2 = center + Vector2(136, 62)
	var drm_lpts := PackedVector2Array()
	for drm_li in 20:
		var drm_la: float = float(drm_li) / 20.0 * TAU
		drm_lpts.append(drm_lean + Vector2(
			cos(drm_la) * 40.0, sin(drm_la) * 22.0))
	c.draw_polygon(drm_lpts,
		PackedColorArray([Color(0.93, 0.77, 0.49)]))
	# scarab with its sun disc, left court
	var drm_sc: Vector2 = center + Vector2(-142, 66)
	c.draw_circle(drm_sc, 30.0, Color(accent2(), 0.22))
	for drm_side in [-1.0, 1.0]:
		for drm_leg in 3:
			c.draw_line(drm_sc + Vector2(drm_side * 11,
				-8.0 + float(drm_leg) * 11.0),
				drm_sc + Vector2(drm_side * 25,
				-2.0 + float(drm_leg) * 11.0),
				Color(0.10, 0.28, 0.26), 4.0, true)
	var drm_body := PackedVector2Array()
	for drm_bi in 22:
		var drm_ba: float = float(drm_bi) / 22.0 * TAU
		drm_body.append(drm_sc + Vector2(
			cos(drm_ba) * 17.0, 3.0 + sin(drm_ba) * 21.0))
	c.draw_polygon(drm_body,
		PackedColorArray([Color(0.13, 0.72, 0.66)]))
	c.draw_line(drm_sc + Vector2(0, -17),
		drm_sc + Vector2(0, 23), Color(0.05, 0.34, 0.32), 3.0, true)
	c.draw_circle(drm_sc + Vector2(0, -27), 10.0, accent())
	# explorer with hat and torch, right court
	var drm_ex: Vector2 = center + Vector2(62, 66)
	c.draw_circle(drm_ex + Vector2(0, 30), 17.0,
		Color(0.35, 0.22, 0.10, 0.45))
	for drm_lside in [-1.0, 1.0]:
		c.draw_line(drm_ex + Vector2(drm_lside * 6, 14),
			drm_ex + Vector2(drm_lside * 9, 32),
			Color(0.42, 0.34, 0.22), 9.0, true)
	var drm_torso := PackedVector2Array()
	for drm_ti in 22:
		var drm_ta: float = float(drm_ti) / 22.0 * TAU
		drm_torso.append(drm_ex + Vector2(
			cos(drm_ta) * 16.0, 2.0 + sin(drm_ta) * 18.0))
	c.draw_polygon(drm_torso,
		PackedColorArray([Color(0.82, 0.72, 0.52)]))
	var drm_hand: Vector2 = drm_ex + Vector2(22, -2)
	c.draw_line(drm_ex + Vector2(13, -4), drm_hand,
		Color(0.92, 0.68, 0.48), 8.0, true)
	c.draw_line(drm_hand, drm_hand + Vector2(4, -20),
		Color(0.36, 0.22, 0.12), 5.0, true)
	var drm_flame: Vector2 = drm_hand + Vector2(4, -27)
	c.draw_circle(drm_flame, 11.0,
		Color(1.0, 0.62, 0.20, 0.35))
	c.draw_circle(drm_flame, 6.0, Color(1.0, 0.70, 0.25))
	var drm_head: Vector2 = drm_ex + Vector2(2, -24)
	c.draw_circle(drm_head, 13.0, Color(0.92, 0.68, 0.48))
	var drm_brim := PackedVector2Array()
	for drm_hi in 20:
		var drm_ha: float = float(drm_hi) / 20.0 * TAU
		drm_brim.append(drm_head + Vector2(
			cos(drm_ha) * 22.0, -8.0 + sin(drm_ha) * 6.0))
	c.draw_polygon(drm_brim,
		PackedColorArray([Color(0.76, 0.58, 0.32)]))
	c.draw_circle(drm_head + Vector2(0, -13), 11.0,
		Color(0.84, 0.66, 0.38))
	rrect(c, drm_panel, 30, Color(0, 0, 0, 0),
		Color(0.55, 0.38, 0.20), 8)
