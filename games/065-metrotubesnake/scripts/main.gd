# Metro Tube Snake — landscape snake where the snake is a metro train.
# Pick up passenger groups to add carriages; the station doors only open
# when the train is long enough (badge shows cars needed) AND carrying
# passengers. Delivering drops two carriages, so you must grow again.
# Timetable timer, tunnel blocks, walls and your own carriages end the run.
extends "res://scripts/core.gd"

const COLS := 24
const ROWS := 11
const DIRS: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
var train: Array[Vector2i] = []
var dir := Vector2i(1, 0)
var next_dir := Vector2i(1, 0)
var grow_pending: int = 0
var onboard: int = 0
var delivered: int = 0
var goal: int = 3
var station := Vector2i(20, 8)
var req_cars: int = 7
var groups: Array = []        # {pos:Vector2i, n:int, col:Color}
var tunnels: Array[Vector2i] = []
var cell: float = 45.0
var origin := Vector2.ZERO
var step_timer: float = 0.0
var step_interval: float = 0.16
var time_left: float = 75.0
var closed_cooldown: float = 0.0
var swipe_start := Vector2.ZERO
var group_cols: Array[Color] = [Color(0.35, 0.85, 1.0), Color(1.0, 0.55, 0.75),
	Color(0.55, 1.0, 0.60), Color(1.0, 0.85, 0.40), Color(0.80, 0.65, 1.0)]

func game_config() -> Dictionary:
	return {
		"title": "Metro Tube Snake",
		"subtitle": "Grow the train. Earn the platform.",
		"howto": "Swipe (or tap a side of the screen) to steer the train around the metro map.\n\nDrive through a waiting passenger group to pick them up — each group adds carriages and fills seats. The station sign shows how many cars the platform needs: arrive shorter than that and the doors stay shut, so loop away, collect more passengers and come back longer.\n\nDeliver everyone at an open station to score, but two carriages uncouple after each stop. Beat the timetable, and mind the tunnel blocks, the map edge and your own carriages.\n\nHigher levels: longer platforms, more tunnel blocks, tighter timetables.",
		"hint": "Pick up passengers to grow longer!",
		"motif": "metrotrain",
		"has_levels": true,
		"bg_top": Color(0.039, 0.110, 0.204), "bg_bot": Color(0.078, 0.271, 0.431),
		"accent": Color(1.0, 0.722, 0.110), "accent2": Color(0.902, 0.231, 0.306),
		"panel": Color(0.043, 0.141, 0.263, 0.94),
	}

func _layout() -> void:
	cell = minf((W() - 110.0) / COLS, (H() - 215.0) / ROWS)
	origin = Vector2((W() - cell * COLS) / 2.0, 152.0 + oy())  # Patch Pass 4 viewport

func _center(p: Vector2i) -> Vector2:
	return origin + Vector2((float(p.x) + 0.5) * cell, (float(p.y) + 0.5) * cell)

func reset_game() -> void:
	_layout()
	train = [Vector2i(5, 5), Vector2i(4, 5), Vector2i(3, 5), Vector2i(2, 5)]
	dir = Vector2i(1, 0)
	next_dir = dir
	grow_pending = 0
	onboard = 0
	delivered = 0
	goal = 2 + mini(level, 4)
	req_cars = mini(6 + level, 11)
	step_interval = maxf(0.105, 0.168 - float(level) * 0.006)
	step_timer = 0.0
	time_left = maxf(48.0, 80.0 - float(level) * 4.0)
	closed_cooldown = 0.0
	station = Vector2i(20, 8)
	_place_tunnels()
	groups.clear()
	# opening groups sit on a readable route: grow, then reach the station
	_add_group(Vector2i(10, 5), 3)
	_add_group(Vector2i(16, 3), 2)
	_add_group(Vector2i(7, 8), 2)

func _place_tunnels() -> void:
	tunnels.clear()
	var base: Array[Vector2i] = [Vector2i(8, 2), Vector2i(9, 2), Vector2i(14, 8),
		Vector2i(15, 8), Vector2i(18, 2), Vector2i(4, 8), Vector2i(12, 5)]
	var extra: Array[Vector2i] = [Vector2i(6, 2), Vector2i(20, 5), Vector2i(11, 9),
		Vector2i(17, 6), Vector2i(3, 2), Vector2i(21, 3), Vector2i(9, 7), Vector2i(15, 4)]
	for p in base:
		tunnels.append(p)
	var n_extra: int = mini(level - 1, extra.size())
	for i in n_extra:
		tunnels.append(extra[i])

func _occupied(p: Vector2i) -> bool:
	if p in train or p in tunnels or p == station:
		return true
	for g in groups:
		var gp: Vector2i = g["pos"]
		if gp == p:
			return true
	return false

func _reachable(target: Vector2i) -> bool:
	# BFS from the head over free cells (body ignored: it moves away)
	var seen: Dictionary = {}
	var queue: Array[Vector2i] = [train[0]]
	seen[train[0]] = true
	while not queue.is_empty():
		var cur: Vector2i = queue.pop_front()
		if cur == target:
			return true
		for d in DIRS:
			var np: Vector2i = cur + d
			if np.x < 0 or np.y < 0 or np.x >= COLS or np.y >= ROWS:
				continue
			if seen.has(np) or np in tunnels:
				continue
			seen[np] = true
			queue.append(np)
	return seen.has(target)

func _add_group(at: Vector2i, n: int) -> void:
	groups.append({"pos": at, "n": n, "col": group_cols[groups.size() % group_cols.size()]})

func _spawn_group() -> void:
	for tries in 300:
		var p := Vector2i(rng.randi_range(1, COLS - 2), rng.randi_range(0, ROWS - 1))
		if _occupied(p):
			continue
		if absi(p.x - train[0].x) + absi(p.y - train[0].y) < 5:
			continue
		if not _reachable(p):
			continue
		_add_group(p, rng.randi_range(2, 3))
		return

func _move_station() -> void:
	for tries in 300:
		var p := Vector2i(rng.randi_range(2, COLS - 3), rng.randi_range(1, ROWS - 2))
		if _occupied(p) and p != station:
			continue
		if absi(p.x - train[0].x) + absi(p.y - train[0].y) < 9:
			continue
		if not _reachable(p):
			continue
		station = p
		return

func _set_dir(d: Vector2i) -> void:
	if d != -dir and d != Vector2i.ZERO:
		next_dir = d

func press(pos: Vector2) -> void:
	swipe_start = pos
	var head := _center(train[0])
	var delta := pos - head
	if delta.length() > 60.0:
		if absf(delta.x) > absf(delta.y):
			_set_dir(Vector2i(1 if delta.x > 0 else -1, 0))
		else:
			_set_dir(Vector2i(0, 1 if delta.y > 0 else -1))

func drag(pos: Vector2, _rel: Vector2) -> void:
	var delta := pos - swipe_start
	if delta.length() > 44.0:
		if absf(delta.x) > absf(delta.y):
			_set_dir(Vector2i(1 if delta.x > 0 else -1, 0))
		else:
			_set_dir(Vector2i(0, 1 if delta.y > 0 else -1))
		swipe_start = pos

func tick_game(delta: float) -> void:
	time_left -= delta
	closed_cooldown = maxf(0.0, closed_cooldown - delta)
	if time_left <= 0.0:
		time_left = 0.0
		_die("The timetable ran out.")
		return
	step_timer += delta
	while step_timer >= step_interval:
		step_timer -= step_interval
		_step()
		if state != ST_PLAYING:
			return

func _step() -> void:
	dir = next_dir
	var head: Vector2i = train[0] + dir
	if head.x < 0 or head.y < 0 or head.x >= COLS or head.y >= ROWS:
		_die("The train left the map.")
		return
	if head in tunnels:
		_die("You hit a tunnel block.")
		return
	var body_to_check: Array[Vector2i] = train if grow_pending > 0 else train.slice(0, train.size() - 1)
	if head in body_to_check:
		_die("The train tangled into its own carriages.")
		return
	train.push_front(head)
	if grow_pending > 0:
		grow_pending -= 1
	else:
		train.pop_back()
	# passenger pickup
	var gi: int = -1
	for i in groups.size():
		var gp: Vector2i = groups[i]["pos"]
		if gp == head:
			gi = i
			break
	if gi >= 0:
		var n: int = int(groups[gi]["n"])
		var gcol: Color = groups[gi]["col"]
		groups.remove_at(gi)
		onboard += n
		grow_pending += n
		add_score(40 * n, _center(head) + Vector2(0, -34), gcol)
		burst(_center(head), gcol, 18, 260.0)
		sfx("collect", 0.95 + float(onboard) * 0.02)
		buzz(20)
		_spawn_group()
	# station arrival
	if head == station:
		if train.size() + grow_pending >= req_cars and onboard > 0:
			_deliver()
		elif closed_cooldown <= 0.0:
			closed_cooldown = 2.4
			if onboard <= 0:
				popup(_center(head) + Vector2(0, -46), "NO PASSENGERS", Color(1, 0.75, 0.55))
			else:
				popup(_center(head) + Vector2(0, -46),
					"TOO SHORT %d/%d" % [train.size() + grow_pending, req_cars],
					Color(1, 0.55, 0.50))
			sfx("fail", 1.25)
			buzz(35)

func _deliver() -> void:
	delivered += 1
	var pts: int = 200 + onboard * 60
	onboard = 0
	# two carriages uncouple at the platform (never below four cars)
	var drop: int = mini(2, maxi(0, train.size() - 4))
	for i in drop:
		train.pop_back()
	grow_pending = maxi(0, grow_pending - drop)
	add_score(pts, _center(station) + Vector2(0, -52), accent())
	popup(_center(station) + Vector2(0, -96), "DOORS OPEN!", Color(0.55, 1.0, 0.65))
	burst(_center(station), accent(), 30, 330.0)
	burst(_center(station), Color(0.55, 1.0, 0.65), 18, 250.0)
	sfx("success")
	buzz(45)
	if delivered >= goal:
		add_score(int(time_left) * 10, Vector2(W() / 2, 196.0 + oy()), accent2())
		game_over(true, "Every stop served with %d seconds to spare." % int(time_left))
		return
	req_cars = mini(req_cars + 1, 13)
	_move_station()

func _die(msg: String) -> void:
	do_shake(10.0)
	burst(_center(train[0]), Color(1, 0.45, 0.4), 30, 320.0)
	game_over(false, msg + " Stops served: %d / %d." % [delivered, goal])

func hud_text() -> String:
	return "Lv%d  %d/%d  %ds" % [level, delivered, goal, int(ceil(time_left))]

func _station_open() -> bool:
	return train.size() + grow_pending >= req_cars and onboard > 0

func draw_game(c: Control) -> void:
	_layout()
	# info strip under the HUD
	rrect(c, Rect2(W() / 2 - 430, 96.0 + oy(), 860, 44), 22, panel_col(), Color(1, 1, 1, 0.22), 2)
	var cars: int = train.size() + grow_pending
	var info: String = "Cars %d/%d    Onboard %d    Stops %d/%d" % [cars, req_cars, onboard, delivered, goal]
	dtext(c, info, Vector2(W() / 2 - 120, 118.0 + oy()), 27, Color.WHITE)
	# timetable bar on the right of the strip
	var total: float = maxf(48.0, 80.0 - float(level) * 4.0)
	var frac: float = clampf(time_left / total, 0.0, 1.0)
	rrect(c, Rect2(W() / 2 + 210, 108.0 + oy(), 190, 20), 10, Color(0, 0, 0, 0.45))
	if frac > 0.02:
		var tc: Color = Color(0.45, 0.95, 0.60) if frac > 0.3 else Color(1.0, 0.45, 0.40)
		rrect(c, Rect2(W() / 2 + 213, 111.0 + oy(), 184.0 * frac, 14), 7, tc)
	# map board
	var board := Rect2(origin - Vector2(12, 12), Vector2(cell * COLS + 24, cell * ROWS + 24))
	rrect(c, board, 24, Color(0.035, 0.10, 0.19, 0.94), Color(1, 1, 1, 0.28), 2)
	for y in ROWS:
		for x in COLS:
			if (x + y) % 2 == 0:
				rrect(c, Rect2(origin + Vector2(x * cell + 2, y * cell + 2), Vector2(cell - 4, cell - 4)),
					8, Color(1, 1, 1, 0.04))
	# decorative metro lines under the play
	var line_a := PackedVector2Array([_center(Vector2i(0, 8)), _center(Vector2i(6, 8)),
		_center(Vector2i(10, 4)), _center(Vector2i(17, 4)), _center(Vector2i(23, 1))])
	c.draw_polyline(line_a, Color(accent2(), 0.30), 7.0, true)
	var line_b := PackedVector2Array([_center(Vector2i(1, 1)), _center(Vector2i(8, 1)),
		_center(Vector2i(13, 6)), _center(Vector2i(19, 6)), _center(Vector2i(23, 9))])
	c.draw_polyline(line_b, Color(0.35, 0.80, 1.0, 0.28), 7.0, true)
	# tunnel blocks
	for p in tunnels:
		var ctr := _center(p)
		rrect(c, Rect2(ctr - Vector2(cell * 0.46, cell * 0.46), Vector2(cell * 0.92, cell * 0.92)),
			10, Color(0.30, 0.34, 0.42), Color(0.62, 0.68, 0.78), 2)
		c.draw_arc(ctr + Vector2(0, cell * 0.18), cell * 0.30, PI, TAU, 16, Color(0.10, 0.12, 0.18), 7.0, true)
		c.draw_line(ctr + Vector2(-cell * 0.30, cell * 0.18), ctr + Vector2(-cell * 0.30, cell * 0.40),
			Color(0.10, 0.12, 0.18), 7.0, true)
		c.draw_line(ctr + Vector2(cell * 0.30, cell * 0.18), ctr + Vector2(cell * 0.30, cell * 0.40),
			Color(0.10, 0.12, 0.18), 7.0, true)
	# station platform (wide pad + sign + cars-needed badge)
	var sctr := _center(station)
	var open_now: bool = _station_open()
	var scol: Color = Color(0.35, 0.95, 0.55) if open_now else Color(1.0, 0.45, 0.42)
	var pulse: float = 0.5 + sin(time_alive * 4.5) * 0.5
	c.draw_circle(sctr, cell * (0.95 + pulse * 0.18), Color(scol, 0.16))
	rrect(c, Rect2(sctr - Vector2(cell * 1.05, cell * 0.46), Vector2(cell * 2.10, cell * 0.92)),
		12, Color(0.92, 0.94, 0.97), scol, 4)
	# platform edge stripes + doors
	for i in 5:
		var sx: float = sctr.x - cell * 0.88 + float(i) * cell * 0.44
		c.draw_line(Vector2(sx, sctr.y + cell * 0.30), Vector2(sx + cell * 0.22, sctr.y + cell * 0.30),
			accent(), 6.0, true)
	var door_gap: float = cell * 0.20 if open_now else 0.0
	rrect(c, Rect2(sctr + Vector2(-cell * 0.34 - door_gap, -cell * 0.36), Vector2(cell * 0.32, cell * 0.58)),
		6, Color(0.16, 0.30, 0.48))
	rrect(c, Rect2(sctr + Vector2(cell * 0.02 + door_gap, -cell * 0.36), Vector2(cell * 0.32, cell * 0.58)),
		6, Color(0.16, 0.30, 0.48))
	# sign pole + badge
	c.draw_line(sctr + Vector2(cell * 0.78, -cell * 0.40), sctr + Vector2(cell * 0.78, -cell * 1.05),
		Color(0.85, 0.88, 0.92), 5.0, true)
	c.draw_circle(sctr + Vector2(cell * 0.78, -cell * 1.22), cell * 0.42, accent2().darkened(0.15))
	c.draw_arc(sctr + Vector2(cell * 0.78, -cell * 1.22), cell * 0.42, 0, TAU, 28, Color.WHITE, 3.0, true)
	dtext(c, "M", sctr + Vector2(cell * 0.78, -cell * 1.22), 30, Color.WHITE)
	var badge := Vector2(sctr.x - cell * 0.78, sctr.y - cell * 0.95)
	rrect(c, Rect2(badge - Vector2(42, 24), Vector2(84, 48)), 14, scol, Color.WHITE, 2)
	dtext(c, "%d+" % req_cars, badge, 30, Color(0.08, 0.10, 0.16))
	# passenger groups
	for g in groups:
		var gp: Vector2i = g["pos"]
		var gcol: Color = g["col"]
		var n: int = int(g["n"])
		var gctr := _center(gp)
		c.draw_circle(gctr, cell * 0.52, Color(gcol, 0.20))
		c.draw_arc(gctr, cell * 0.52, 0, TAU, 28, Color(gcol, 0.85), 3.0, true)
		for i in n:
			var off := Vector2((float(i) - float(n - 1) / 2.0) * cell * 0.30,
				sin(time_alive * 5.0 + float(i) * 1.7) * 2.5)
			var pp: Vector2 = gctr + off
			c.draw_circle(pp + Vector2(0, -cell * 0.20), cell * 0.13, Color(1.0, 0.85, 0.68))
			rrect(c, Rect2(pp + Vector2(-cell * 0.13, -cell * 0.08), Vector2(cell * 0.26, cell * 0.38)),
				7, gcol)
		dtext(c, "+%d" % n, gctr + Vector2(0, -cell * 0.72), 26, Color.WHITE)
	# train, tail to engine
	for i in range(train.size() - 1, -1, -1):
		var ctr := _center(train[i])
		var seg_dir := Vector2(dir)
		if i > 0:
			seg_dir = Vector2(train[i - 1] - train[i])
		elif train.size() > 1:
			seg_dir = Vector2(train[0] - train[1])
		var horiz: bool = absf(seg_dir.x) > 0.5
		var size := Vector2(cell * 0.96, cell * 0.72) if horiz else Vector2(cell * 0.72, cell * 0.96)
		var body: Color = accent2() if i == 0 else Color(0.16, 0.42, 0.78).lerp(Color(0.10, 0.26, 0.52),
			float(i) / float(maxi(train.size(), 1)))
		rrect(c, Rect2(ctr - size / 2.0, size), 12, body, Color(1, 1, 1, 0.65), 2)
		# roof stripe + windows
		if horiz:
			rrect(c, Rect2(ctr + Vector2(-size.x * 0.42, -size.y * 0.30), Vector2(size.x * 0.84, 7)), 3, accent())
			for k in 3:
				var wx: float = ctr.x - size.x * 0.30 + float(k) * size.x * 0.30
				rrect(c, Rect2(Vector2(wx - 6, ctr.y - 2), Vector2(12, 11)), 3, Color(0.85, 0.95, 1.0))
		else:
			rrect(c, Rect2(ctr + Vector2(-size.x * 0.30, -size.y * 0.42), Vector2(7, size.y * 0.84)), 3, accent())
			for k in 3:
				var wy: float = ctr.y - size.y * 0.30 + float(k) * size.y * 0.30
				rrect(c, Rect2(Vector2(ctr.x - 2, wy - 6), Vector2(11, 12)), 3, Color(0.85, 0.95, 1.0))
		if i == 0:
			# cab window + headlight in travel direction
			var fwd := Vector2(dir)
			c.draw_circle(ctr + fwd * cell * 0.34, cell * 0.13, Color(1.0, 0.96, 0.70))
			c.draw_circle(ctr + fwd * cell * 0.58, cell * 0.20, Color(1.0, 0.92, 0.55, 0.30))
		elif onboard > 0 and i <= onboard:
			# seated passenger dot in filled carriages
			c.draw_circle(ctr + Vector2(0, cell * 0.16), 5.0, Color(1.0, 0.85, 0.68))

func _bfs_first_step(target: Vector2i) -> Vector2i:
	# BFS head -> target avoiding tunnels and body (tail frees up unless growing)
	var blocked: Dictionary = {}
	for p in tunnels:
		blocked[p] = true
	var body_lim: int = train.size() if grow_pending > 0 else train.size() - 1
	for i in range(1, body_lim):
		blocked[train[i]] = true
	var prev: Dictionary = {}
	var queue: Array[Vector2i] = [train[0]]
	prev[train[0]] = train[0]
	while not queue.is_empty():
		var cur: Vector2i = queue.pop_front()
		if cur == target:
			break
		for d in DIRS:
			if cur == train[0] and d == -dir:
				continue
			var np: Vector2i = cur + d
			if np.x < 0 or np.y < 0 or np.x >= COLS or np.y >= ROWS:
				continue
			if prev.has(np) or blocked.has(np):
				continue
			prev[np] = cur
			queue.append(np)
	if not prev.has(target):
		return Vector2i.ZERO
	var cur2: Vector2i = target
	while prev[cur2] != train[0]:
		cur2 = prev[cur2]
		if cur2 == train[0]:
			return Vector2i.ZERO
	return cur2 - train[0]

func _flood_count(start: Vector2i) -> int:
	var blocked: Dictionary = {}
	for p in tunnels:
		blocked[p] = true
	for i in range(1, train.size()):
		blocked[train[i]] = true
	var seen: Dictionary = {start: true}
	var queue: Array[Vector2i] = [start]
	var count: int = 0
	while not queue.is_empty() and count < 90:
		var cur: Vector2i = queue.pop_front()
		count += 1
		for d in DIRS:
			var np: Vector2i = cur + d
			if np.x < 0 or np.y < 0 or np.x >= COLS or np.y >= ROWS:
				continue
			if seen.has(np) or blocked.has(np):
				continue
			seen[np] = true
			queue.append(np)
	return count

func selftest_step(_i: int) -> void:
	# bot: grow at passenger groups until long enough, then serve the station
	var target := Vector2i(-1, -1)
	if _station_open():
		target = station
	else:
		var best_dist: int = 100000
		for g in groups:
			var gp: Vector2i = g["pos"]
			var dist: int = absi(gp.x - train[0].x) + absi(gp.y - train[0].y)
			if dist < best_dist:
				best_dist = dist
				target = gp
		if target.x < 0:
			target = station
	var step: Vector2i = _bfs_first_step(target)
	if step != Vector2i.ZERO:
		_set_dir(step)
		return
	# survival fallback: safe move with the most open space
	var best := dir
	var best_space: int = -1
	for d in DIRS:
		if d == -dir:
			continue
		var np: Vector2i = train[0] + d
		if np.x < 0 or np.y < 0 or np.x >= COLS or np.y >= ROWS:
			continue
		if np in tunnels or np in train:
			continue
		var space: int = _flood_count(np)
		if space > best_space:
			best_space = space
			best = d
	_set_dir(best)

# Menu motif (extracted verbatim from core draw_menu_art, "metrotrain" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	# metro map lines, station roundel, three-car train, passengers
	c.draw_polyline(PackedVector2Array([center + Vector2(-128, 84),
		center + Vector2(-52, 84), center + Vector2(6, 18),
		center + Vector2(76, 18), center + Vector2(128, -34)]),
		Color(accent2(), 0.55), 9.0, true)
	c.draw_polyline(PackedVector2Array([center + Vector2(-128, -58),
		center + Vector2(-40, -58), center + Vector2(28, 6),
		center + Vector2(128, 6)]), Color(0.35, 0.80, 1.0, 0.50), 9.0, true)
	for mt_i in 3:
		var mt_car: Vector2 = center + Vector2(-96.0 + float(mt_i) * 84.0,
			46.0 + sin(time_alive * 3.0 + float(mt_i) * 0.9) * 3.0)
		var mt_body: Color = accent2() if mt_i == 2 else Color(0.16, 0.42, 0.78)
		rrect(c, Rect2(mt_car - Vector2(40, 27), Vector2(80, 54)), 14,
			mt_body, Color(1, 1, 1, 0.75), 2)
		rrect(c, Rect2(mt_car + Vector2(-34, -22), Vector2(68, 8)), 4, accent())
		for mt_k in 3:
			rrect(c, Rect2(mt_car + Vector2(-30.0 + float(mt_k) * 24.0, -8),
				Vector2(17, 19)), 4, Color(0.85, 0.95, 1.0))
		c.draw_circle(mt_car + Vector2(-24, 32), 9.0, Color(0.10, 0.12, 0.18))
		c.draw_circle(mt_car + Vector2(24, 32), 9.0, Color(0.10, 0.12, 0.18))
	c.draw_circle(center + Vector2(112, 40), 10.0, Color(1.0, 0.96, 0.70))
	c.draw_circle(center + Vector2(128, 40), 15.0, Color(1.0, 0.92, 0.55, 0.30))
	# station platform + M roundel + cars-needed badge
	rrect(c, Rect2(center + Vector2(38, 88), Vector2(96, 20)), 8,
		Color(0.92, 0.94, 0.97), Color(0.35, 0.95, 0.55), 3)
	c.draw_line(center + Vector2(112, 88), center + Vector2(112, -6),
		Color(0.85, 0.88, 0.92), 6.0, true)
	c.draw_circle(center + Vector2(112, -34), 30.0, accent2().darkened(0.15))
	c.draw_arc(center + Vector2(112, -34), 30.0, 0, TAU, 32, Color.WHITE, 4.0, true)
	dtext(c, "M", center + Vector2(112, -34), 38, Color.WHITE)
	rrect(c, Rect2(center + Vector2(30, -64), Vector2(62, 40)), 13,
		Color(0.35, 0.95, 0.55), Color.WHITE, 2)
	dtext(c, "7+", center + Vector2(61, -44), 30, Color(0.08, 0.10, 0.16))
	# waiting passengers top-left
	for mt_i in 3:
		var mt_pp: Vector2 = center + Vector2(-104.0 + float(mt_i) * 34.0,
			-88.0 + sin(time_alive * 5.0 + float(mt_i) * 1.7) * 3.0)
		var mt_pc: Color = [Color(0.35, 0.85, 1.0), Color(1.0, 0.55, 0.75),
			Color(0.55, 1.0, 0.60)][mt_i]
		c.draw_circle(mt_pp + Vector2(0, -14), 10.0, Color(1.0, 0.85, 0.68))
		rrect(c, Rect2(mt_pp + Vector2(-11, -4), Vector2(22, 32)), 8, mt_pc)
	c.draw_polygon(star_points(center + Vector2(-116, -118), 16, 8),
		PackedColorArray([accent()]))
