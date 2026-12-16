# Train Track Drawing — draw a whole rail network, not one line. Branch
# track from the depot to every station within a budget: sections over
# the river become bridges and cost extra, and any track cell on the road
# needs a signal (tap it) or the train will stop at the crossing. Then
# press RUN TRAIN and watch it deliver to each station. Layouts are
# generated around a guaranteed solution network, so every level can
# always be completed inside its budget.
extends "res://scripts/core.gd"

var cols: int = 12
var rows: int = 7
var cell: float = 73.0
var origin := Vector2(30, 124)
var depot := Vector2i(0, 3)
var stations: Array = []          # Vector2i list
var river: Dictionary = {}        # Vector2i -> true
var road_row: int = 2
var hills: Dictionary = {}        # Vector2i -> true (cannot build)
var track: Dictionary = {}        # Vector2i -> true
var edges: Dictionary = {}        # key -> [a, b]
var signals: Dictionary = {}      # Vector2i -> true
var history: Array = []           # undo stack of track actions
var budget: int = 30
var budget_max: int = 30
var awarded: Dictionary = {}      # station index -> connected bonus paid
var delivered_awarded: Dictionary = {}
var connected_count: int = 0
var drawing: bool = false
var head := Vector2i(-1, -1)
var press_cell := Vector2i(-1, -1)
var extended: bool = false
var running: bool = false
var route: Array = []             # cells the train travels
var stops: Array = []             # {idx, station} sorted by idx
var stop_ptr: int = 0
var train_dist: float = 0.0       # in cells along the route
var stop_t: float = 0.0
var last_route_idx: int = -1
var delivered: int = 0
var pending_win: float = 0.0
var train_show_t: float = 0.0     # keep a stopped train visible a while
var build_time: float = 0.0
var msg: String = ""
var msg_t: float = 0.0
var solution_edges: Array = []    # guaranteed network, also the bot's plan
var solution_signals: Array = []
var bot_idx: int = 0
var bot_t: int = 0
# Patch Pass 5 perf: static board mesh + cached depot BFS for draw
var _board_mesh: ArrayMesh = null
var _board_sig: Array = []
var _bfs_cache: Dictionary = {}
var _bfs_cache_edges: int = -1

func game_config() -> Dictionary:
	return {
		"title": "Train Track Drawing",
		"subtitle": "Draw the network. Run the train.",
		"howto": "Drag from the depot — or from any track or station — to draw railway track, cell by cell. Branch lines to connect EVERY station to the depot, inside your budget.\n\nTrack costs 1 per new cell. Sections over the river need a bridge: +3. Hills cannot be built on. Any track cell on the road needs a signal — tap that cell to place one for 2, tap again to remove it. Without a signal the train stops at the crossing.\n\nPress RUN TRAIN to send the train out delivering to each station. Connecting a station and each first delivery earn points; leftover budget and a fast build earn a bonus. Undo refunds track, Clear starts the drawing over.",
		"hint": "Drag track from the depot",
		"motif": "traintrack",
		"has_levels": true,
		"bg_top": Color(0.114, 0.208, 0.341), "bg_bot": Color(0.165, 0.435, 0.592),
		"accent": Color(0.902, 0.224, 0.275), "accent2": Color(0.957, 0.827, 0.365),
		"panel": Color(0.082, 0.157, 0.259, 0.94),
	}

# ---------------------------------------------------------------- layout
func _layout() -> void:
	cell = minf((W() - 356.0) / float(cols), (H() - 210.0) / float(rows))
	origin = Vector2(30.0, 124.0 + oy())  # Patch Pass 4 viewport: centre board on tablet

func _center(p: Vector2i) -> Vector2:
	return origin + Vector2((p.x + 0.5) * cell, (p.y + 0.5) * cell)

func _cell_at(pos: Vector2) -> Vector2i:
	var gx := int(floor((pos.x - origin.x) / cell))
	var gy := int(floor((pos.y - origin.y) / cell))
	if gx < 0 or gy < 0 or gx >= cols or gy >= rows:
		return Vector2i(-1, -1)
	return Vector2i(gx, gy)

func _panel_x() -> float:
	return origin.x + cell * cols + 24.0

func _button_rect(i: int) -> Rect2:
	# 0 run, 1 undo, 2 clear
	var px := _panel_x()
	var pw := W() - px - 28.0
	if i == 0:
		return Rect2(px, H() - 252.0, pw, 88)
	if i == 1:
		return Rect2(px, H() - 148.0, pw / 2.0 - 8.0, 76)
	return Rect2(px + pw / 2.0 + 8.0, H() - 148.0, pw / 2.0 - 8.0, 76)

func _say(text: String) -> void:
	msg = text
	msg_t = 3.0

func _ekey(a: Vector2i, b: Vector2i) -> String:
	if a.x < b.x or (a.x == b.x and a.y < b.y):
		return "%d,%d|%d,%d" % [a.x, a.y, b.x, b.y]
	return "%d,%d|%d,%d" % [b.x, b.y, a.x, a.y]

func _signi(v: int) -> int:
	return 1 if v > 0 else (-1 if v < 0 else 0)

# ---------------------------------------------------------------- setup
func reset_game() -> void:
	_board_mesh = null  # Patch Pass 5 perf
	_bfs_cache_edges = -1
	_layout()
	drawing = false
	running = false
	route.clear()
	stops.clear()
	delivered = 0
	pending_win = 0.0
	train_show_t = 0.0
	build_time = 0.0
	msg = ""
	msg_t = 0.0
	bot_idx = 0
	bot_t = 0
	awarded.clear()
	delivered_awarded.clear()
	_generate()
	_reset_drawing()
	_update_connected(false)

func _reset_drawing() -> void:
	track.clear()
	edges.clear()
	signals.clear()
	history.clear()
	track[depot] = true
	for s in stations:
		track[s] = true
	budget = budget_max

func _mono_path(r: RandomNumberGenerator, from_p: Vector2i, to_p: Vector2i) -> Array:
	# monotone path: only steps toward the target, horizontal-biased
	var path: Array = [from_p]
	var pos := from_p
	var guard := 0
	while pos != to_p and guard < 60:
		guard += 1
		var dx := _signi(to_p.x - pos.x)
		var dy := _signi(to_p.y - pos.y)
		var step := Vector2i.ZERO
		if dx != 0 and dy != 0:
			step = Vector2i(dx, 0) if r.randf() < 0.72 else Vector2i(0, dy)
		elif dx != 0:
			step = Vector2i(dx, 0)
		else:
			step = Vector2i(0, dy)
		pos += step
		path.append(pos)
	return path

func _generate() -> void:
	var r := RandomNumberGenerator.new()
	r.seed = 6200 + level * 887
	depot = Vector2i(0, 3)
	var station_n := 3 if level < 3 else (4 if level < 5 else 5)
	var bases := [Vector2i(11, 1), Vector2i(11, 5), Vector2i(7, 0),
		Vector2i(7, 6), Vector2i(4, 0)]
	stations.clear()
	for i in station_n:
		var b: Vector2i = bases[i]
		var jx: int = b.x + (r.randi_range(-1, 0) if b.x >= 10 else r.randi_range(-1, 1))
		jx = clampi(jx, 3, 11)
		var s := Vector2i(jx, b.y)
		if stations.has(s):
			s = b
		stations.append(s)
	# road row avoids every station row and the depot row
	var road_cands: Array = []
	for y in [1, 2, 4, 5]:
		var ok := true
		for s in stations:
			if int(s.y) == y:
				ok = false
		if ok:
			road_cands.append(y)
	road_row = int(road_cands[r.randi_range(0, road_cands.size() - 1)])
	# river: a wobbly vertical band the network must bridge
	river.clear()
	var rx := r.randi_range(4, 6)
	for y in rows:
		var wob: int = [0, 0, 1, -1][r.randi_range(0, 3)]
		var p := Vector2i(clampi(rx + int(wob), 2, cols - 3), y)
		if p == depot or stations.has(p):
			continue
		river[p] = true
	# guaranteed solution: a main line with a branch to each station.
	# The waypoint row avoids the road, so the main line needs no signals.
	var wp_y := 2 if road_row != 2 else 4
	var main_path := _mono_path(r, depot, Vector2i(5, wp_y))
	var main2 := _mono_path(r, Vector2i(5, wp_y), Vector2i(cols - 1, 3))
	for i in range(1, main2.size()):
		main_path.append(main2[i])
	solution_edges.clear()
	var seen := {}
	var sol_cells := {depot: true}
	for s in stations:
		sol_cells[s] = true
	var paths: Array = [main_path]
	for s in stations:
		var junction: Vector2i = main_path[0]
		var best_d := 999
		for p in main_path:
			var d := absi(int(p.x) - int(s.x)) + absi(int(p.y) - int(s.y))
			if d < best_d:
				best_d = d
				junction = p
		paths.append(_mono_path(r, junction, s))
	for path in paths:
		for i in range(1, path.size()):
			var a: Vector2i = path[i - 1]
			var b: Vector2i = path[i]
			var k := _ekey(a, b)
			if seen.has(k):
				continue
			seen[k] = true
			solution_edges.append([a, b])
			sol_cells[a] = true
			sol_cells[b] = true
	# signals the solution needs: its track cells sitting on the road
	solution_signals.clear()
	for p in sol_cells:
		if int(p.y) == road_row and p != depot and not stations.has(p):
			solution_signals.append(p)
	# budget = exact solution cost + slack that shrinks with level
	var cost := 0
	var have := {depot: true}
	for s in stations:
		have[s] = true
	for e in solution_edges:
		var b2: Vector2i = e[1]
		if have.has(b2):
			cost += 1
		else:
			cost += 1 + (3 if river.has(b2) else 0)
			have[b2] = true
	cost += solution_signals.size() * 2
	budget_max = cost + maxi(12 - level, 5)
	# hills block shortcuts but never the guaranteed network
	hills.clear()
	var hill_n := mini(3 + level, 10)
	var tries := 0
	while hills.size() < hill_n and tries < 300:
		tries += 1
		var p := Vector2i(r.randi_range(1, cols - 1), r.randi_range(0, rows - 1))
		if sol_cells.has(p) or river.has(p) or int(p.y) == road_row:
			continue
		hills[p] = true

# ---------------------------------------------------------------- graph
func _bfs(from_p: Vector2i) -> Dictionary:
	# returns {cell: previous cell} over drawn track edges
	var prev := {from_p: from_p}
	var frontier: Array = [from_p]
	while not frontier.is_empty():
		var cur: Vector2i = frontier.pop_front()
		for k in edges:
			var e: Array = edges[k]
			var nxt := Vector2i(-1, -1)
			if e[0] == cur:
				nxt = e[1]
			elif e[1] == cur:
				nxt = e[0]
			if nxt.x >= 0 and not prev.has(nxt):
				prev[nxt] = cur
				frontier.append(nxt)
	return prev

func _bfs_depot_cached() -> Dictionary:
	# Patch Pass 5 perf: draw called _bfs(depot) per station + panel
	# every frame; edges only change on build/undo/clear
	if edges.size() != _bfs_cache_edges:
		_bfs_cache_edges = edges.size()
		_bfs_cache = _bfs(depot)
	return _bfs_cache

func _update_connected(award: bool) -> void:
	var prev := _bfs(depot)
	connected_count = 0
	for i in stations.size():
		if prev.has(stations[i]):
			connected_count += 1
			if award and not awarded.has(i):
				awarded[i] = true
				add_score(150, _center(stations[i]) + Vector2(0, -cell * 0.85), accent2())
				burst(_center(stations[i]), accent2(), 16, 240.0)
				sfx("collect", 1.15)
				_say("Station connected!")

func _signals_needed() -> int:
	var n := 0
	for p in track:
		if int(p.y) == road_row and p != depot and not stations.has(p) \
				and not signals.has(p):
			n += 1
	return n

# ---------------------------------------------------------------- play
func press(pos: Vector2) -> void:
	if running or pending_win > 0.0:
		return
	for i in 3:
		if _button_rect(i).grow(6.0).has_point(pos):
			if i == 0:
				_start_run()
			elif i == 1:
				_undo()
			else:
				_reset_drawing()
				_update_connected(false)
				_say("Drawing cleared.")
				sfx("tap", 0.75)
			return
	var cp := _cell_at(pos)
	if cp.x < 0:
		return
	if track.has(cp):
		drawing = true
		head = cp
		press_cell = cp
		extended = false
	elif hills.has(cp):
		_say("A hill blocks the track.")
		sfx("fail", 1.25)
	else:
		_say("Start from the track.")
		sfx("fail", 1.2)

func drag(pos: Vector2, _rel: Vector2) -> void:
	if not drawing or running:
		return
	var cp := _cell_at(pos)
	if cp.x < 0:
		return
	var guard := 0
	while head != cp and guard < 40:
		guard += 1
		var step := Vector2i(_signi(cp.x - head.x), 0)
		if absi(cp.y - head.y) > absi(cp.x - head.x):
			step = Vector2i(0, _signi(cp.y - head.y))
		if not _try_extend(head + step):
			var alt := Vector2i(0, _signi(cp.y - head.y)) if step.x != 0 \
				else Vector2i(_signi(cp.x - head.x), 0)
			if alt == Vector2i.ZERO or not _try_extend(head + alt):
				break

func release(_pos: Vector2) -> void:
	if drawing and not extended and press_cell.y == road_row \
			and track.has(press_cell) and press_cell != depot \
			and not stations.has(press_cell):
		_toggle_signal(press_cell)
	drawing = false

func _try_extend(cp: Vector2i) -> bool:
	if cp.x < 0 or cp.y < 0 or cp.x >= cols or cp.y >= rows:
		return false
	if hills.has(cp):
		_say("A hill blocks the track.")
		return false
	var k := _ekey(head, cp)
	if edges.has(k):
		head = cp
		return true
	var is_new := not track.has(cp)
	var cost := 1 + (3 if is_new and river.has(cp) else 0)
	if cost > budget:
		_say("Not enough budget!")
		sfx("fail", 1.1)
		return false
	budget -= cost
	edges[k] = [head, cp]
	if is_new:
		track[cp] = true
		history.append({"type": "cell", "cell": cp, "cost": cost})
	else:
		history.append({"type": "edge", "a": head, "b": cp, "cost": cost})
	head = cp
	extended = true
	sfx("tap", 1.0 + mini(track.size(), 24) * 0.015)
	if is_new and river.has(cp):
		_say("Bridge section: +3")
		burst(_center(cp), Color(0.45, 0.80, 1.0), 10, 180.0)
		sfx("bounce", 0.8)
	elif cp.y == road_row and not stations.has(cp):
		_say("Road crossing: signal!")
	_update_connected(true)
	return true

func _toggle_signal(cp: Vector2i) -> void:
	if signals.has(cp):
		signals.erase(cp)
		budget += 2
		_say("Signal removed: +2")
		sfx("tap", 0.85)
	elif budget >= 2:
		signals[cp] = true
		budget -= 2
		_say("Signal placed: 2")
		sfx("select", 1.2)
		burst(_center(cp) + Vector2(cell * 0.3, -cell * 0.3), Color(0.4, 0.95, 0.5), 8, 150.0)
	else:
		_say("Not enough budget!")
		sfx("fail", 1.1)

func _undo() -> void:
	if history.is_empty():
		_say("Nothing to undo.")
		return
	var act: Dictionary = history.pop_back()
	budget += int(act["cost"])
	if str(act["type"]) == "cell":
		var cp: Vector2i = act["cell"]
		track.erase(cp)
		if signals.has(cp):
			signals.erase(cp)
			budget += 2  # refund the signal on the undone cell
		var dead: Array = []
		for k in edges:
			var e: Array = edges[k]
			if e[0] == cp or e[1] == cp:
				dead.append(k)
		for k in dead:
			edges.erase(k)
	else:
		edges.erase(_ekey(act["a"], act["b"]))
	sfx("tap", 0.9)
	_update_connected(false)

func _start_run() -> void:
	_update_connected(false)
	if connected_count < stations.size():
		_say("Connect every station!")
		sfx("fail", 1.0)
		do_shake(6.0)
		return
	# route: depot, then stations nearest-first, shortest path each leg
	var remaining: Array = []
	for i in stations.size():
		remaining.append(i)
	route = [depot]
	stops.clear()
	var cur := depot
	while not remaining.is_empty():
		var prev := _bfs(cur)
		var best_i := -1
		var best_path: Array = []
		for i in remaining:
			var target: Vector2i = stations[i]
			var path: Array = [target]
			var p := target
			while p != cur:
				p = prev[p]
				path.push_front(p)
			if best_i < 0 or path.size() < best_path.size():
				best_i = i
				best_path = path
		for j in range(1, best_path.size()):
			route.append(best_path[j])
		stops.append({"idx": route.size() - 1, "station": best_i})
		cur = stations[best_i]
		remaining.erase(best_i)
	# a station passed through on the way to another is delivered then
	var seen_stop := {}
	var all_stops: Array = []
	for idx in route.size():
		for i in stations.size():
			if route[idx] == stations[i] and not seen_stop.has(i):
				seen_stop[i] = true
				all_stops.append({"idx": idx, "station": i})
	stops = all_stops
	running = true
	train_dist = 0.0
	stop_t = 0.0
	stop_ptr = 0
	delivered = 0
	last_route_idx = -1
	train_show_t = 0.0
	_say("Train departing!")
	sfx("shoot", 0.85)
	buzz(30)

func tick_game(delta: float) -> void:
	if msg_t > 0.0:
		msg_t -= delta
	if train_show_t > 0.0:
		train_show_t -= delta
	if pending_win > 0.0:
		pending_win -= delta
		if pending_win <= 0.0 and state == ST_PLAYING:
			var bonus := budget * 20 + maxi(0, 500 - int(build_time) * 4)
			add_score(bonus, Vector2(_panel_x() + (W() - _panel_x() - 28.0) / 2.0, H() - 300.0), accent2())
			game_over(true, "Every station delivered! %d budget left, built in %ds." % [
				budget, int(build_time)])
		return
	if not running:
		build_time += delta
		return
	if stop_t > 0.0:
		stop_t -= delta
		return
	train_dist += delta * 4.8
	# cells entered: signal check at road crossings, splash on bridges
	var idx_now := mini(int(floor(train_dist)), route.size() - 1)
	while last_route_idx < idx_now:
		last_route_idx += 1
		var cp: Vector2i = route[last_route_idx]
		if river.has(cp):
			burst(_center(cp), Color(0.45, 0.80, 1.0), 6, 140.0)
			sfx("bounce", 0.7)
		if cp.y == road_row and cp != depot and not stations.has(cp) \
				and not signals.has(cp):
			train_dist = float(last_route_idx)
			running = false
			train_show_t = 2.6
			_say("Stopped: no signal!")
			popup(_center(cp) + Vector2(0, -cell * 0.9), "No signal!", Color(0.92, 0.30, 0.24))
			do_shake(8.0)
			buzz(70)
			sfx("fail", 0.95)
			return
	# station stops
	if stop_ptr < stops.size() and train_dist >= float(int(stops[stop_ptr]["idx"])):
		var st: Dictionary = stops[stop_ptr]
		train_dist = float(int(st["idx"]))
		stop_ptr += 1
		delivered += 1
		stop_t = 0.55
		var si := int(st["station"])
		burst(_center(stations[si]), accent2(), 18, 250.0)
		sfx("success", 1.1)
		if not delivered_awarded.has(si):
			delivered_awarded[si] = true
			add_score(300, _center(stations[si]) + Vector2(0, -cell * 0.9), accent2())
		else:
			popup(_center(stations[si]) + Vector2(0, -cell * 0.9), "Delivered", accent2())
		if delivered >= stations.size():
			running = false
			train_show_t = 3.0
			pending_win = 0.9
			_say("All stations delivered!")

func hud_text() -> String:
	return "Lv%d Stn %d/%d" % [level, connected_count, stations.size()]

# ---------------------------------------------------------------- drawing
func _pos_at(dist: float) -> Vector2:
	if route.is_empty():
		return _center(depot)
	var d := clampf(dist, 0.0, float(route.size() - 1))
	var i := mini(int(floor(d)), route.size() - 2)
	if route.size() == 1:
		return _center(route[0])
	return _center(route[i]).lerp(_center(route[i + 1]), d - float(i))


# --- Patch Pass 5 perf: static board mesh batching ---
func _m_tri(verts: PackedVector3Array, cols: PackedColorArray,
		a: Vector2, b: Vector2, d: Vector2, col: Color) -> void:
	verts.append(Vector3(a.x, a.y, 0.0))
	verts.append(Vector3(b.x, b.y, 0.0))
	verts.append(Vector3(d.x, d.y, 0.0))
	cols.append(col)
	cols.append(col)
	cols.append(col)

func _m_quad(verts: PackedVector3Array, cols: PackedColorArray,
		a: Vector2, b: Vector2, d: Vector2, e: Vector2, col: Color) -> void:
	_m_tri(verts, cols, a, b, d, col)
	_m_tri(verts, cols, a, d, e, col)

func _m_rect(verts: PackedVector3Array, cols: PackedColorArray,
		rect: Rect2, col: Color) -> void:
	_m_quad(verts, cols, rect.position,
		rect.position + Vector2(rect.size.x, 0),
		rect.position + rect.size,
		rect.position + Vector2(0, rect.size.y), col)

func _m_circle(verts: PackedVector3Array, cols: PackedColorArray,
		centre: Vector2, r: float, col: Color) -> void:
	var prev := centre + Vector2(r, 0)
	for i in range(1, 13):
		var a: float = float(i) / 12.0 * TAU
		var pt := centre + Vector2(cos(a) * r, sin(a) * r)
		_m_tri(verts, cols, centre, prev, pt, col)
		prev = pt

func _m_poly(verts: PackedVector3Array, cols: PackedColorArray,
		pts: PackedVector2Array, col: Color) -> void:
	for i in range(1, pts.size() - 1):
		_m_tri(verts, cols, pts[0], pts[i], pts[i + 1], col)

func _ensure_board_mesh() -> void:
	# trees hide under track, so rebuild when track size changes
	var sig := [cols, rows, cell, origin, road_row, track.size(),
		river.size(), hills.size()]
	if _board_mesh != null and sig == _board_sig:
		return
	_board_sig = sig
	var verts := PackedVector3Array()
	var cols2 := PackedColorArray()
	for gy in rows:
		for gx in cols:
			var rect := Rect2(origin + Vector2(gx * cell + 1, gy * cell + 1),
				Vector2(cell - 2, cell - 2))
			var grass := Color(0.42, 0.72, 0.38) if (gx + gy) % 2 == 0 \
				else Color(0.38, 0.67, 0.34)
			_m_rect(verts, cols2, rect, grass)
	for p in river:
		var rect2 := Rect2(origin + Vector2(p.x * cell, p.y * cell),
			Vector2(cell, cell))
		_m_rect(verts, cols2, rect2, Color(0.20, 0.55, 0.85))
	var road_rect := Rect2(origin + Vector2(0, road_row * cell),
		Vector2(cell * cols, cell))
	_m_rect(verts, cols2, road_rect, Color(0.32, 0.32, 0.36))
	for gx in cols * 2:
		var dx := origin.x + float(gx) * cell / 2.0 + 8.0
		_m_rect(verts, cols2, Rect2(dx, road_rect.position.y + cell / 2.0 - 3,
			cell / 2.0 - 16, 6), Color(0.95, 0.90, 0.70, 0.9))
	for gy in rows:
		for gx in cols:
			var p := Vector2i(gx, gy)
			if hills.has(p):
				var center := _center(p)
				var r := cell * 0.44
				_m_poly(verts, cols2, PackedVector2Array([
					center + Vector2(-r, r * 0.72),
					center + Vector2(-r * 0.25, -r * 0.55),
					center + Vector2(r * 0.35, r * 0.72)]),
					Color(0.52, 0.50, 0.48))
				_m_poly(verts, cols2, PackedVector2Array([
					center + Vector2(-r * 0.05, r * 0.72),
					center + Vector2(r * 0.45, -r * 0.85),
					center + Vector2(r, r * 0.72)]), Color(0.62, 0.60, 0.58))
				_m_poly(verts, cols2, PackedVector2Array([
					center + Vector2(r * 0.45, -r * 0.85),
					center + Vector2(r * 0.62, -r * 0.42),
					center + Vector2(r * 0.30, -r * 0.40)]),
					Color(0.96, 0.97, 0.98))
			elif not river.has(p) and gy != road_row and not track.has(p) \
					and fposmod(sin(float(gx * 41 + gy * 97)) * 24634.6345, 1.0) < 0.30:
				var center2 := _center(p) + Vector2(cell * 0.22, cell * 0.18)
				var r2 := cell * 0.20
				_m_rect(verts, cols2, Rect2(center2 + Vector2(-3, r2 * 0.4),
					Vector2(6, r2 * 0.7)), Color(0.42, 0.29, 0.17))
				_m_circle(verts, cols2, center2, r2, Color(0.20, 0.52, 0.26))
				_m_circle(verts, cols2, center2 + Vector2(-r2 * 0.45, r2 * 0.35),
					r2 * 0.65, Color(0.26, 0.60, 0.30))
				_m_circle(verts, cols2, center2 + Vector2(r2 * 0.4, -r2 * 0.3),
					r2 * 0.55, Color(0.32, 0.68, 0.34))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_COLOR] = cols2
	_board_mesh = ArrayMesh.new()
	_board_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)

func draw_game(c: Control) -> void:
	_layout()
	var board_cx := origin.x + cell * cols / 2.0
	dtext(c, "Connect all stations to the depot", Vector2(board_cx, 108.0 + oy()), 27,
		Color.WHITE, false)
	# board: grass checker (Patch Pass 5 perf: static board is one
	# batched mesh; river waves stay animated on top)
	var board := Rect2(origin - Vector2(8, 8), Vector2(cell * cols + 16, cell * rows + 16))
	rrect(c, board, 20, Color(0.16, 0.34, 0.20), Color(0.10, 0.24, 0.14), 3)
	_ensure_board_mesh()
	c.draw_mesh(_board_mesh, null)
	for p in river:
		var rect2 := Rect2(origin + Vector2(p.x * cell, p.y * cell), Vector2(cell, cell))
		for k in 2:
			var wy := rect2.position.y + cell * (0.32 + 0.36 * float(k))
			var wave := PackedVector2Array()
			for j in 9:
				var t := float(j) / 8.0
				wave.append(Vector2(rect2.position.x + 6 + t * (cell - 12),
					wy + sin(t * PI * 2.0 + time_alive * 3.0 + float(p.y)) * 3.0))
			c.draw_polyline(wave, Color(0.75, 0.92, 1.0, 0.85), 3.5, true)
	_draw_track(c)
	_draw_depot(c)
	for i in stations.size():
		_draw_station(c, i)
	_draw_signals(c)
	if running or train_show_t > 0.0 or pending_win > 0.0:
		_draw_train(c)
	_draw_panel(c)

func _draw_hill(c: Control, center: Vector2) -> void:
	var r := cell * 0.44
	c.draw_polygon(PackedVector2Array([center + Vector2(-r, r * 0.72),
		center + Vector2(-r * 0.25, -r * 0.55), center + Vector2(r * 0.35, r * 0.72)]),
		PackedColorArray([Color(0.52, 0.50, 0.48)]))
	c.draw_polygon(PackedVector2Array([center + Vector2(-r * 0.05, r * 0.72),
		center + Vector2(r * 0.45, -r * 0.85), center + Vector2(r, r * 0.72)]),
		PackedColorArray([Color(0.62, 0.60, 0.58)]))
	c.draw_polygon(PackedVector2Array([center + Vector2(r * 0.45, -r * 0.85),
		center + Vector2(r * 0.62, -r * 0.42), center + Vector2(r * 0.30, -r * 0.40)]),
		PackedColorArray([Color(0.96, 0.97, 0.98)]))

func _draw_tree(c: Control, center: Vector2, r: float) -> void:
	c.draw_rect(Rect2(center + Vector2(-3, r * 0.4), Vector2(6, r * 0.7)),
		Color(0.42, 0.29, 0.17))
	c.draw_circle(center, r, Color(0.20, 0.52, 0.26))
	c.draw_circle(center + Vector2(-r * 0.45, r * 0.35), r * 0.65, Color(0.26, 0.60, 0.30))
	c.draw_circle(center + Vector2(r * 0.4, -r * 0.3), r * 0.55, Color(0.32, 0.68, 0.34))

func _draw_track(c: Control) -> void:
	for k in edges:
		var e: Array = edges[k]
		var a := _center(e[0])
		var b := _center(e[1])
		var bridge: bool = river.has(e[0]) or river.has(e[1])
		if bridge:
			# trestle posts down into the water
			for t in [0.25, 0.5, 0.75]:
				var p := a.lerp(b, t)
				c.draw_line(p + Vector2(-9, 4), p + Vector2(-13, cell * 0.42),
					Color(0.40, 0.28, 0.16), 7.0, true)
				c.draw_line(p + Vector2(9, 4), p + Vector2(13, cell * 0.42),
					Color(0.40, 0.28, 0.16), 7.0, true)
		c.draw_line(a, b, Color(0.45, 0.32, 0.19), cell * 0.36, true)
		# sleepers
		var dir := (b - a).normalized()
		var perp := Vector2(-dir.y, dir.x)
		for s in 4:
			var p2 := a.lerp(b, (float(s) + 0.5) / 4.0)
			c.draw_line(p2 - perp * cell * 0.24, p2 + perp * cell * 0.24,
				Color(0.55, 0.40, 0.24), 8.0, true)
		# twin rails
		c.draw_line(a - perp * 7.0, b - perp * 7.0, Color(0.82, 0.85, 0.88), 4.5, true)
		c.draw_line(a + perp * 7.0, b + perp * 7.0, Color(0.82, 0.85, 0.88), 4.5, true)
	if drawing:
		var hp := _center(head)
		c.draw_arc(hp, cell * (0.36 + 0.05 * sin(time_alive * 6.0)), 0, TAU, 36,
			Color(1, 1, 1, 0.9), 5.0, true)

func _draw_depot(c: Control) -> void:
	var p := _center(depot)
	rrect(c, Rect2(p + Vector2(-cell * 0.46, cell * 0.18), Vector2(cell * 0.92, cell * 0.24)),
		6, Color(0.55, 0.48, 0.42))
	rrect(c, Rect2(p + Vector2(-cell * 0.38, -cell * 0.30), Vector2(cell * 0.76, cell * 0.52)),
		8, Color(0.72, 0.38, 0.30), Color(0.50, 0.25, 0.20), 3)
	c.draw_polygon(PackedVector2Array([p + Vector2(-cell * 0.46, -cell * 0.28),
		p + Vector2(cell * 0.46, -cell * 0.28), p + Vector2(0, -cell * 0.58)]),
		PackedColorArray([Color(0.35, 0.30, 0.42)]))
	rrect(c, Rect2(p + Vector2(-cell * 0.13, -cell * 0.10), Vector2(cell * 0.26, cell * 0.32)),
		5, Color(0.30, 0.22, 0.18))
	rrect(c, Rect2(p + Vector2(-46, cell * 0.62 - 13), Vector2(92, 26)), 13, Color(0, 0, 0, 0.55))
	dtext(c, "DEPOT", p + Vector2(0, cell * 0.62), 22, Color.WHITE)

func _draw_station(c: Control, i: int) -> void:
	var s: Vector2i = stations[i]
	var p := _center(s)
	var prev := _bfs_depot_cached()
	var linked: bool = prev.has(s)
	if linked:
		c.draw_arc(p, cell * 0.52, 0, TAU, 40, Color(0.45, 1.0, 0.55, 0.9), 5.0, true)
	rrect(c, Rect2(p + Vector2(-cell * 0.46, cell * 0.20), Vector2(cell * 0.92, cell * 0.22)),
		6, Color(0.62, 0.58, 0.52))
	rrect(c, Rect2(p + Vector2(-cell * 0.34, -cell * 0.26), Vector2(cell * 0.68, cell * 0.48)),
		8, Color(0.96, 0.88, 0.70), Color(0.62, 0.50, 0.34), 3)
	c.draw_polygon(PackedVector2Array([p + Vector2(-cell * 0.42, -cell * 0.24),
		p + Vector2(cell * 0.42, -cell * 0.24), p + Vector2(0, -cell * 0.54)]),
		PackedColorArray([accent()]))
	rrect(c, Rect2(p + Vector2(-cell * 0.11, -cell * 0.06), Vector2(cell * 0.22, cell * 0.28)),
		5, Color(0.35, 0.45, 0.60))
	# letter sign + flag
	c.draw_circle(p + Vector2(cell * 0.36, -cell * 0.40), 17, accent2())
	dtext(c, "ABCDE"[i], p + Vector2(cell * 0.36, -cell * 0.40), 25, Color(0.25, 0.20, 0.08))
	c.draw_line(p + Vector2(-cell * 0.40, cell * 0.20), p + Vector2(-cell * 0.40, -cell * 0.52),
		Color(0.40, 0.34, 0.28), 5.0, true)
	var wave := sin(time_alive * 5.0 + float(i) * 1.7) * 4.0
	c.draw_polygon(PackedVector2Array([p + Vector2(-cell * 0.40, -cell * 0.52),
		p + Vector2(-cell * 0.40 + 30, -cell * 0.52 + 8 + wave),
		p + Vector2(-cell * 0.40, -cell * 0.52 + 17)]),
		PackedColorArray([Color(0.30, 0.80, 0.42) if linked else Color(0.85, 0.35, 0.30)]))
	if linked:
		dtext(c, "✓", p + Vector2(0, cell * 0.64), 26, Color(0.30, 0.95, 0.45))

func _draw_signals(c: Control) -> void:
	for p in track:
		if int(p.y) != road_row or p == depot or stations.has(p):
			continue
		var base := _center(p) + Vector2(cell * 0.34, cell * 0.34)
		if signals.has(p):
			c.draw_line(base, base + Vector2(0, -cell * 0.52), Color(0.25, 0.27, 0.32), 6.0, true)
			rrect(c, Rect2(base + Vector2(-11, -cell * 0.52 - 26), Vector2(22, 40)), 7,
				Color(0.16, 0.17, 0.22), Color(1, 1, 1, 0.6), 2)
			c.draw_circle(base + Vector2(0, -cell * 0.52 - 16), 6.5, Color(0.45, 0.20, 0.18))
			c.draw_circle(base + Vector2(0, -cell * 0.52 + 2), 6.5, Color(0.35, 1.0, 0.50))
		else:
			var pulse := 0.5 + 0.5 * sin(time_alive * 6.0)
			c.draw_circle(base + Vector2(0, -cell * 0.30), 16.0 + pulse * 3.0,
				Color(0.92, 0.25, 0.20, 0.92))
			dtext(c, "!", base + Vector2(0, -cell * 0.30), 28, Color.WHITE)

func _draw_train(c: Control) -> void:
	# two carriages trail the loco along the route
	for back in [1.75, 0.88]:
		_draw_car(c, train_dist - float(back), false)
	_draw_car(c, train_dist, true)
	if stop_t > 0.0:
		var p := _pos_at(train_dist)
		for k in 3:
			var sp := p + Vector2(-14 + float(k) * 13.0,
				-44.0 - fmod(time_alive * 26.0 + float(k) * 9.0, 26.0))
			c.draw_circle(sp, 7.0 + float(k) * 2.0, Color(1, 1, 1, 0.55))

func _draw_car(c: Control, dist: float, loco: bool) -> void:
	var p := _pos_at(dist)
	var ahead := _pos_at(dist + 0.12)
	var behind := _pos_at(dist - 0.12)
	var dir := (ahead - behind)
	if dir.length() < 0.01:
		dir = Vector2.RIGHT
	dir = dir.normalized()
	var perp := Vector2(-dir.y, dir.x)
	var length := cell * (0.92 if loco else 0.80)
	var width := cell * 0.52
	var corners := PackedVector2Array()
	for o in [Vector2(-0.5, -0.5), Vector2(0.5, -0.5), Vector2(0.5, 0.5), Vector2(-0.5, 0.5)]:
		var ov: Vector2 = o
		corners.append(p + dir * ov.x * length + perp * ov.y * width + Vector2(0, 5))
	c.draw_polygon(corners, PackedColorArray([Color(0, 0, 0, 0.22)]))
	var body := PackedVector2Array()
	for o in [Vector2(-0.5, -0.5), Vector2(0.5, -0.5), Vector2(0.5, 0.5), Vector2(-0.5, 0.5)]:
		var ov2: Vector2 = o
		body.append(p + dir * ov2.x * length + perp * ov2.y * width)
	c.draw_polygon(body, PackedColorArray([accent() if loco else Color(0.20, 0.55, 0.75)]))
	var roof := PackedVector2Array()
	for o in [Vector2(-0.42, -0.36), Vector2(0.30, -0.36), Vector2(0.30, 0.36), Vector2(-0.42, 0.36)]:
		var ov3: Vector2 = o
		roof.append(p + dir * ov3.x * length + perp * ov3.y * width)
	c.draw_polygon(roof, PackedColorArray([Color(0.30, 0.32, 0.40) if loco else Color(0.85, 0.88, 0.90)]))
	if loco:
		var cab := p - dir * length * 0.30
		c.draw_circle(cab, width * 0.30, Color(0.55, 0.75, 0.92))
		var chimney := p + dir * length * 0.34
		c.draw_circle(chimney, 10, Color(0.18, 0.18, 0.22))
		c.draw_circle(p + dir * length * 0.52, 8, Color(1.0, 0.94, 0.62))
	else:
		for k in 3:
			var wp := p + dir * length * (-0.28 + float(k) * 0.28)
			c.draw_circle(wp, 8, Color(0.75, 0.90, 0.98))
	for wx in [-0.32, 0.32]:
		for wy in [-0.52, 0.52]:
			c.draw_circle(p + dir * length * wx + perp * width * wy, 8,
				Color(0.14, 0.14, 0.18))

func _draw_panel(c: Control) -> void:
	var px := _panel_x()
	var pw := W() - px - 28.0
	var pcx := px + pw / 2.0
	rrect(c, Rect2(px - 10, 104, pw + 20, H() - 176), 22, panel_col(),
		Color(1, 1, 1, 0.22), 2)
	# budget
	var bar := Rect2(px, 126, pw, 34)
	rrect(c, bar, 17, Color(0, 0, 0, 0.35))
	var frac := clampf(float(budget) / float(maxi(budget_max, 1)), 0.0, 1.0)
	if frac > 0.01:
		rrect(c, Rect2(bar.position, Vector2(bar.size.x * frac, bar.size.y)), 17,
			accent2() if budget > 4 else Color(0.92, 0.45, 0.30))
	rrect(c, Rect2(bar.get_center() - Vector2(85, 13), Vector2(170, 26)), 13, Color(0, 0, 0, 0.55))
	dtext(c, "Budget %d" % budget, bar.get_center(), 27, Color.WHITE)
	dtext(c, "Stations %d/%d" % [connected_count, stations.size()],
		Vector2(pcx, 196), 29, Color.WHITE)
	var prev := _bfs_depot_cached()
	for i in stations.size():
		var dp := Vector2(pcx + (float(i) - float(stations.size() - 1) / 2.0) * 52.0, 238)
		c.draw_circle(dp, 19, Color(0.30, 0.85, 0.42) if prev.has(stations[i])
			else Color(0.45, 0.50, 0.58))
		dtext(c, "ABCDE"[i], dp, 25, Color(0.10, 0.16, 0.10))
	var need := _signals_needed()
	dtext(c, "Signals needed: %d" % need, Vector2(pcx, 284), 26,
		Color(1.0, 0.62, 0.52) if need > 0 else Color(0.55, 0.95, 0.62))
	dtext(c, "Track 1 • bridge +3", Vector2(pcx, 330), 26, Color(1, 1, 1, 0.95), false)
	dtext(c, "Tap road track: signal 2", Vector2(pcx, 364), 26, Color(1, 1, 1, 0.95), false)
	dtext(c, "Drag from depot / track", Vector2(pcx, 398), 26, Color(1, 1, 1, 0.95), false)
	if msg_t > 0.0:
		dtext(c, msg, Vector2(pcx, 442), 25, accent2())
	# buttons
	var labels := ["RUN TRAIN  →", "↩ Undo", "Clear"]
	var cols_btn: Array[Color] = [Color(0.14, 0.62, 0.38), Color(0.30, 0.45, 0.62),
		Color(0.72, 0.34, 0.32)]
	for i in 3:
		var rect := _button_rect(i)
		var colr: Color = cols_btn[i]
		if i == 0 and (running or connected_count < stations.size()):
			colr = Color(0.36, 0.46, 0.42)
		rrect(c, Rect2(rect.position + Vector2(0, 6), rect.size), 24, Color(0, 0, 0, 0.30))
		rrect(c, rect, 24, colr, Color(1, 1, 1, 0.55), 3)
		dtext(c, labels[i], rect.get_center() + Vector2(0, 3), 36 if i == 0 else 30,
			Color.WHITE)

func selftest_step(_i: int) -> void:
	bot_t += 1
	if running or pending_win > 0.0:
		return
	# Competent engineer: lay the guaranteed network edge by edge through
	# real press/drag input, tap signals onto its road crossings, then run.
	if bot_idx < solution_edges.size():
		var e: Array = solution_edges[bot_idx]
		var a := _center(e[0])
		var b := _center(e[1])
		press(a)
		drag(b, b - a)
		release(b)
		bot_idx += 1
	elif bot_idx < solution_edges.size() + solution_signals.size():
		var cp: Vector2i = solution_signals[bot_idx - solution_edges.size()]
		press(_center(cp))
		release(_center(cp))
		bot_idx += 1
	elif bot_idx == solution_edges.size() + solution_signals.size():
		press(_button_rect(0).get_center())
		bot_idx += 1

# Menu motif (extracted verbatim from core draw_menu_art, "traintrack" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	# green board, river, road, curving track, station, signal, train
	rrect(c, Rect2(center + Vector2(-120, -84), Vector2(240, 168)), 16,
		Color(0.40, 0.70, 0.36), Color(0.16, 0.34, 0.20), 4)
	c.draw_rect(Rect2(center + Vector2(16, -84), Vector2(38, 168)),
		Color(0.20, 0.55, 0.85))
	for tt_k in 4:
		var tt_wy: float = -58.0 + float(tt_k) * 40.0
		c.draw_arc(center + Vector2(35, tt_wy), 13, 0.2, PI - 0.2, 16,
			Color(0.75, 0.92, 1.0, 0.9), 3.5, true)
	c.draw_rect(Rect2(center + Vector2(-120, 34), Vector2(240, 34)),
		Color(0.32, 0.32, 0.36))
	for tt_d in 6:
		c.draw_rect(Rect2(center + Vector2(-108 + tt_d * 40, 48), Vector2(22, 6)),
			Color(0.95, 0.90, 0.70, 0.9))
	# curving track from depot (left) to station (right), over the river
	var tt_pts := PackedVector2Array()
	for tt_i in 25:
		var tt_t: float = float(tt_i) / 24.0
		tt_pts.append(center + Vector2(-112.0 + tt_t * 224.0,
			18.0 - sin(tt_t * PI) * 52.0 - tt_t * 26.0))
	c.draw_polyline(tt_pts, Color(0.45, 0.32, 0.19), 17.0, true)
	for tt_s in 12:
		var tt_p: Vector2 = tt_pts[tt_s * 2]
		c.draw_line(tt_p + Vector2(0, -11), tt_p + Vector2(0, 11),
			Color(0.55, 0.40, 0.24), 6.0, true)
	var tt_rail_a := PackedVector2Array()
	var tt_rail_b := PackedVector2Array()
	for tt_q in tt_pts:
		tt_rail_a.append(tt_q + Vector2(0, -5))
		tt_rail_b.append(tt_q + Vector2(0, 5))
	c.draw_polyline(tt_rail_a, Color(0.82, 0.85, 0.88), 3.5, true)
	c.draw_polyline(tt_rail_b, Color(0.82, 0.85, 0.88), 3.5, true)
	# bridge trestles where the track crosses the river
	for tt_bx in [24.0, 35.0, 46.0]:
		c.draw_line(center + Vector2(tt_bx, -34), center + Vector2(tt_bx - 5, 6),
			Color(0.40, 0.28, 0.16), 6.0, true)
		c.draw_line(center + Vector2(tt_bx, -34), center + Vector2(tt_bx + 5, 6),
			Color(0.40, 0.28, 0.16), 6.0, true)
	# depot left, station right with letter sign and flag
	rrect(c, Rect2(center + Vector2(-118, -34), Vector2(52, 40)), 7,
		Color(0.72, 0.38, 0.30), Color(0.50, 0.25, 0.20), 3)
	c.draw_polygon(PackedVector2Array([center + Vector2(-122, -34),
		center + Vector2(-62, -34), center + Vector2(-92, -58)]),
		PackedColorArray([Color(0.35, 0.30, 0.42)]))
	rrect(c, Rect2(center + Vector2(70, -84), Vector2(48, 38)), 7,
		Color(0.96, 0.88, 0.70), Color(0.62, 0.50, 0.34), 3)
	c.draw_polygon(PackedVector2Array([center + Vector2(66, -84),
		center + Vector2(122, -84), center + Vector2(94, -106)]),
		PackedColorArray([accent()]))
	c.draw_circle(center + Vector2(112, -96), 14, accent2())
	dtext(c, "A", center + Vector2(112, -96), 21, Color(0.25, 0.20, 0.08))
	# signal guarding the road crossing, showing green
	var tt_sig: Vector2 = center + Vector2(-34, 78)
	c.draw_line(tt_sig, tt_sig + Vector2(0, -44), Color(0.25, 0.27, 0.32), 6.0, true)
	rrect(c, Rect2(tt_sig + Vector2(-10, -78), Vector2(20, 36)), 7,
		Color(0.16, 0.17, 0.22), Color(1, 1, 1, 0.6), 2)
	c.draw_circle(tt_sig + Vector2(0, -68), 6, Color(0.45, 0.20, 0.18))
	c.draw_circle(tt_sig + Vector2(0, -52), 6, Color(0.35, 1.0, 0.50))
	# the train itself, chuffing along the curve
	var tt_tr: Vector2 = center + Vector2(-38 + sin(time_alive * 1.6) * 10.0, -22)
	rrect(c, Rect2(tt_tr + Vector2(-58, -13), Vector2(46, 28)), 8,
		Color(0.20, 0.55, 0.75), Color(0.12, 0.36, 0.52), 3)
	for tt_w in 3:
		c.draw_circle(tt_tr + Vector2(-46 + tt_w * 15, 0), 6,
			Color(0.75, 0.90, 0.98))
	rrect(c, Rect2(tt_tr + Vector2(-6, -16), Vector2(56, 32)), 9,
		accent(), Color(0.55, 0.14, 0.18), 3)
	rrect(c, Rect2(tt_tr + Vector2(-2, -30), Vector2(24, 18)), 6,
		Color(0.30, 0.32, 0.40))
	c.draw_circle(tt_tr + Vector2(10, -21), 7, Color(0.55, 0.75, 0.92))
	c.draw_circle(tt_tr + Vector2(40, -22), 8, Color(0.18, 0.18, 0.22))
	c.draw_circle(tt_tr + Vector2(54, 0), 7, Color(1.0, 0.94, 0.62))
	for tt_wx in [-46.0, -22.0, 6.0, 38.0]:
		c.draw_circle(tt_tr + Vector2(tt_wx, 18), 8, Color(0.14, 0.14, 0.18))
		c.draw_circle(tt_tr + Vector2(tt_wx, 18), 3.5, Color(0.62, 0.68, 0.74))
	for tt_st in 3:
		var tt_sp: Vector2 = tt_tr + Vector2(40 + float(tt_st) * 9.0,
			-40.0 - fmod(time_alive * 24.0 + float(tt_st) * 10.0, 30.0))
		c.draw_circle(tt_sp, 7.0 + float(tt_st) * 2.5, Color(1, 1, 1, 0.55))
	c.draw_polygon(star_points(center + Vector2(-106, -104), 14, 6.5),
		PackedColorArray([accent2()]))
