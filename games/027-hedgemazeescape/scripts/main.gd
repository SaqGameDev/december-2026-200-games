# Hedge Maze Escape — procedurally generated hedge maze (recursive
# backtracker, always solvable). Twist: hedge walls REGROW behind you —
# every cell you leave seals shut after a short delay, so backtracking
# is limited and routes must be committed. Dead ends hide bonuses worth
# the dash; get sealed away from the key or gate and the level fails.
extends "res://scripts/core.gd"

const DIRS: Array = [Vector2i(0, -1), Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0)]
const BITS: Array = [1, 2, 4, 8]  # N E S W

var cols: int = 9
var rows: int = 13
var walls: Array = []            # walls[y][x] int bitmask of walled sides
var start_cell := Vector2i(0, 12)
var exit_cell := Vector2i(8, 0)
var player_cell := Vector2i(0, 12)
var target_cell := Vector2i(0, 12)
var player_pos := Vector2.ZERO   # in cell coordinates (float)
var moving: bool = false
var move_dir := Vector2i.ZERO
var queued_dir := Vector2i.ZERO
var face_dir := Vector2i(0, -1)
var sealed: Dictionary = {}      # Vector2i -> true (regrown shut)
var regrow: Dictionary = {}      # Vector2i -> seconds left before sealing
var visited: Dictionary = {}
var items: Dictionary = {}       # Vector2i -> "key"/"gem"/"biggem"/"clock"
var keys_needed: int = 1
var keys_got: int = 0
var gems_got: int = 0
var moves_left: int = 80
var moves_used: int = 0
var regrow_delay: float = 5.0
var msg: String = ""
var msg_t: float = 0.0
var bump_t: float = 0.0
var cell_px: float = 64.0
var origin := Vector2.ZERO
var press_pos := Vector2.ZERO
var swipe_acc := Vector2.ZERO
# Patch Pass 5 perf: static floor/edge layers batched into ArrayMeshes
# (measured draw 5.6ms at L10 before; edges alone ~150 x 8-14 calls)
var _floor_mesh: ArrayMesh = null
var _edge_mesh: ArrayMesh = null
var _static_sig: Array = []
var _floor_visited: int = -1

func game_config() -> Dictionary:
	return {
		"title": "Hedge Maze Escape",
		"subtitle": "The hedges grow back. Commit to your route!",
		"howto": "Swipe, tap a direction, or use the arrow pad to walk the maze. Find the golden key, then reach the exit gate before your moves run out.\n\nBeware: every path cell you leave REGROWS shut a few seconds later — watch the sprouts! Backtracking is limited, so commit to your route. Re-entering a sprouting cell resets its growth.\n\nDead ends hide gems and extra moves, but dash back before the hedge seals you in. If the key or gate gets sealed away, the level is lost.\n\nTap the gardener to stop. Bigger mazes and faster regrowth each level.",
		"hint": "Swipe to walk — hedges regrow behind you!",
		"motif": "hedge",
		"has_levels": true,
		"bg_top": Color(0.08, 0.33, 0.18), "bg_bot": Color(0.18, 0.48, 0.27),
		"accent": Color(1.0, 0.85, 0.24), "accent2": Color(0.66, 0.88, 0.39),
		"panel": Color(0.06, 0.26, 0.14, 0.94),
	}

func _layout() -> void:
	cell_px = minf((W() - 36.0) / float(cols), 852.0 / float(rows))
	origin = Vector2((W() - cell_px * float(cols)) / 2.0, 148.0)

func _center(p: Vector2i) -> Vector2:
	return origin + Vector2((float(p.x) + 0.5) * cell_px, (float(p.y) + 0.5) * cell_px)

func _pos_px(p: Vector2) -> Vector2:
	return origin + Vector2((p.x + 0.5) * cell_px, (p.y + 0.5) * cell_px)

func _in_bounds(p: Vector2i) -> bool:
	return p.x >= 0 and p.y >= 0 and p.x < cols and p.y < rows

func _open(p: Vector2i, dir_idx: int) -> bool:
	var n: Vector2i = p + DIRS[dir_idx]
	if not _in_bounds(n):
		return false
	if sealed.has(n):
		return false
	return (int(walls[p.y][p.x]) & int(BITS[dir_idx])) == 0

# Dijkstra path (list of cells after `from`, ending at `to`); regrowing
# cells cost extra so routes prefer safe ground. Empty = unreachable.
func _path(from: Vector2i, to: Vector2i) -> Array:
	if from == to:
		return [from]
	var dist: Dictionary = {from: 0.0}
	var prev: Dictionary = {}
	var open_list: Array = [from]
	while not open_list.is_empty():
		var best_i: int = 0
		var best_d: float = 1e18
		for i in open_list.size():
			var d: float = float(dist[open_list[i]])
			if d < best_d:
				best_d = d
				best_i = i
		var cur: Vector2i = open_list[best_i]
		open_list.remove_at(best_i)
		if cur == to:
			break
		for di in 4:
			if not _open(cur, di):
				continue
			var n: Vector2i = cur + DIRS[di]
			var cost: float = 1.0
			if regrow.has(n):
				cost += clampf(2.5 - float(regrow[n]), 0.0, 2.5) * 3.0
			var nd: float = best_d + cost
			if not dist.has(n) or nd < float(dist[n]):
				dist[n] = nd
				prev[n] = cur
				if not open_list.has(n):
					open_list.append(n)
	if not prev.has(to):
		return []
	var path: Array = [to]
	var cur2: Vector2i = to
	while cur2 != from:
		cur2 = prev[cur2]
		path.push_front(cur2)
	return path

func reset_game() -> void:
	cols = mini(6 + level, 11)
	rows = mini(9 + level, 15)
	regrow_delay = maxf(2.8, 4.8 - float(level) * 0.20)
	_layout()
	_floor_mesh = null  # Patch Pass 5 perf: rebuild static meshes
	# --- recursive backtracker maze (perfect maze: exactly one route) ---
	walls.clear()
	for y in rows:
		var row_arr: Array = []
		for x in cols:
			row_arr.append(15)
		walls.append(row_arr)
	var seen: Dictionary = {}
	var stack: Array = [Vector2i(0, rows - 1)]
	seen[Vector2i(0, rows - 1)] = true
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
		walls[cur.y][cur.x] = int(walls[cur.y][cur.x]) & ~int(BITS[di2])
		walls[nxt.y][nxt.x] = int(walls[nxt.y][nxt.x]) & ~int(BITS[(di2 + 2) % 4])
		seen[nxt] = true
		stack.append(nxt)
	start_cell = Vector2i(0, rows - 1)
	exit_cell = Vector2i(cols - 1, 0)
	player_cell = start_cell
	target_cell = start_cell
	player_pos = Vector2(start_cell)
	moving = false
	move_dir = Vector2i.ZERO
	queued_dir = Vector2i.ZERO
	face_dir = Vector2i(0, -1)
	sealed.clear()
	regrow.clear()
	visited = {start_cell: true}
	items.clear()
	keys_needed = 1 if level < 4 else 2
	keys_got = 0
	gems_got = 0
	moves_used = 0
	msg = ""
	msg_t = 0.0
	# --- place key(s) in far dead ends, gems on route + dead ends ---
	var solution: Array = _path(start_cell, exit_cell)
	var dead_ends: Array = []
	for y in rows:
		for x in cols:
			var p := Vector2i(x, y)
			if p == start_cell or p == exit_cell:
				continue
			var degree: int = 0
			for di in 4:
				if (int(walls[y][x]) & int(BITS[di])) == 0:
					degree += 1
			if degree == 1:
				dead_ends.append(p)
	# farthest dead ends first (by path length from start)
	dead_ends.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		return _path(start_cell, a).size() > _path(start_cell, b).size())
	var key_cells: Array = []
	# Keys sit in mid-distance dead ends: a real detour, not the longest
	# possible trek (the farthest dead ends hold the bonus treasure).
	for k in keys_needed:
		if dead_ends.is_empty():
			break
		var idx: int = clampi(int(float(dead_ends.size()) * (0.35 + 0.30 * float(k))), 0, dead_ends.size() - 1)
		var de: Vector2i = dead_ends[idx]
		if items.has(de):
			continue
		items[de] = "key"
		key_cells.append(de)
	if key_cells.size() < keys_needed and solution.size() > 6:
		var kp: Vector2i = solution[solution.size() / 2]
		items[kp] = "key"
		key_cells.append(kp)
		keys_needed = key_cells.size()
	var placed_bonus: int = 0
	for de2 in dead_ends:
		if placed_bonus >= 4:
			break
		if items.has(de2):
			continue
		items[de2] = "clock" if placed_bonus == 0 else "biggem"
		placed_bonus += 1
	# gems along the solution route (one early so progress scores fast)
	for frac in [0.12, 0.45, 0.75]:
		if solution.size() > 8:
			var gp: Vector2i = solution[int(float(solution.size()) * frac)]
			if not items.has(gp) and gp != start_cell and gp != exit_cell:
				items[gp] = "gem"
	# move budget: optimal key detour route with generous slack
	var optimal: int = solution.size()
	if not key_cells.is_empty():
		optimal = _path(start_cell, key_cells[0]).size() + _path(key_cells[0], exit_cell).size()
		if key_cells.size() > 1:
			optimal += _path(key_cells[0], key_cells[1]).size()
	moves_left = int(float(optimal) * 1.7) + 24

func _queue_dir(d: Vector2i) -> void:
	queued_dir = d
	if not moving and d != Vector2i.ZERO:
		_try_step(d)

func _try_step(d: Vector2i) -> bool:
	var di: int = DIRS.find(d)
	if di < 0 or moving:
		return false
	if not _open(player_cell, di):
		bump_t = 0.22
		sfx("tap", 0.55)
		queued_dir = Vector2i.ZERO
		return false
	if moves_left <= 0:
		return false
	# leaving this cell: its hedge starts regrowing
	if player_cell != exit_cell and not sealed.has(player_cell):
		regrow[player_cell] = regrow_delay
	target_cell = player_cell + d
	move_dir = d
	face_dir = d
	moving = true
	moves_left -= 1
	moves_used += 1
	_update_hud()
	sfx("tap", 1.25)
	return true

func _arrive() -> void:
	player_cell = target_cell
	player_pos = Vector2(player_cell)
	moving = false
	# re-entering a sprouting cell resets its growth
	regrow.erase(player_cell)
	if not visited.has(player_cell):
		visited[player_cell] = true
		add_score(2)
	if items.has(player_cell):
		var kind: String = str(items[player_cell])
		items.erase(player_cell)
		var px: Vector2 = _center(player_cell)
		match kind:
			"key":
				keys_got += 1
				add_score(150, px + Vector2(0, -34), accent())
				popup(px + Vector2(0, -72), "Key! %d/%d" % [keys_got, keys_needed], accent())
				burst(px, accent(), 24, 300.0)
				sfx("collect", 1.15)
				buzz(30)
				if keys_got >= keys_needed:
					_show_msg("Gate unlocked — head for the exit!")
			"gem":
				gems_got += 1
				add_score(50, px + Vector2(0, -34), Color(0.55, 0.95, 1.0))
				burst(px, Color(0.55, 0.95, 1.0), 16, 240.0)
				sfx("collect", 1.3)
			"biggem":
				gems_got += 1
				add_score(120, px + Vector2(0, -34), Color(1.0, 0.62, 0.85))
				popup(px + Vector2(0, -72), "Dead-end treasure!", Color(1.0, 0.62, 0.85))
				burst(px, Color(1.0, 0.62, 0.85), 22, 300.0)
				sfx("success", 1.1)
			"clock":
				moves_left += 14
				add_score(40, px + Vector2(0, -34), accent2())
				popup(px + Vector2(0, -72), "+14 moves", accent2())
				burst(px, accent2(), 18, 260.0)
				sfx("pop", 1.1)
	if player_cell == exit_cell:
		if keys_got >= keys_needed:
			queued_dir = Vector2i.ZERO
			add_score(300 + moves_left * 5, _center(exit_cell) + Vector2(0, -60), accent())
			burst(_center(exit_cell), accent(), 34, 360.0)
			game_over(true, "Escaped in %d moves with %d gems — %d moves to spare!" % [moves_used, gems_got, moves_left])
			return
		else:
			_show_msg("Locked! Find %d more key%s." % [keys_needed - keys_got, "s" if keys_needed - keys_got > 1 else ""])
			sfx("fail", 0.9)
			queued_dir = Vector2i.ZERO
			return
	if moves_left <= 0:
		game_over(false, "Out of moves in the hedge maze. Gems collected: %d." % gems_got)
		return
	# keep walking in the queued direction if possible
	if queued_dir != Vector2i.ZERO:
		if not _try_step(queued_dir):
			queued_dir = Vector2i.ZERO

func _show_msg(t: String) -> void:
	msg = t
	msg_t = 2.2

func _check_trapped() -> void:
	if state != ST_PLAYING:
		return
	var anchor: Vector2i = target_cell if moving else player_cell
	if keys_got < keys_needed:
		var reachable_key: bool = false
		for p in items.keys():
			if str(items[p]) == "key" and not _path(anchor, p).is_empty():
				reachable_key = true
		if not reachable_key:
			game_over(false, "The hedge sealed the key away! Commit faster next time.")
			return
	if _path(anchor, exit_cell).is_empty():
		game_over(false, "Sealed in by regrown hedge! No path to the gate remains.")

func tick_game(delta: float) -> void:
	msg_t = maxf(0.0, msg_t - delta)
	bump_t = maxf(0.0, bump_t - delta)
	# smooth cell-to-cell movement
	if moving:
		var speed: float = 8.4  # cells per second
		var dest := Vector2(target_cell)
		var d: Vector2 = dest - player_pos
		var step: float = speed * delta
		if d.length() <= step:
			_arrive()
		else:
			player_pos += d.normalized() * step
	# hedge regrowth timers
	var sealed_now: bool = false
	for p in regrow.keys():
		var cell_p: Vector2i = p
		if cell_p == player_cell or (moving and cell_p == target_cell):
			continue
		regrow[p] = float(regrow[p]) - delta
		if float(regrow[p]) <= 0.0:
			regrow.erase(p)
			sealed[p] = true
			sealed_now = true
			burst(_center(cell_p), Color(0.30, 0.62, 0.24), 8, 130.0)
			sfx("pop", 0.6)
	if sealed_now:
		_check_trapped()

func _dpad_rects() -> Dictionary:
	var cx: float = W() / 2.0
	var cy: float = H() - 104.0
	var s: float = 76.0
	return {
		Vector2i(0, -1): Rect2(cx - s / 2.0, cy - s - 6.0, s, s),
		Vector2i(0, 1): Rect2(cx - s / 2.0, cy + 6.0, s, s),
		Vector2i(-1, 0): Rect2(cx - s - 6.0 - s / 2.0, cy - s / 2.0, s, s),
		Vector2i(1, 0): Rect2(cx + 6.0 + s / 2.0, cy - s / 2.0, s, s),
	}

func press(pos: Vector2) -> void:
	_layout()
	press_pos = pos
	swipe_acc = Vector2.ZERO
	var pad: Dictionary = _dpad_rects()
	for d in pad.keys():
		if (pad[d] as Rect2).has_point(pos):
			_queue_dir(d)
			return
	var player_px: Vector2 = _pos_px(player_pos)
	var rel: Vector2 = pos - player_px
	if rel.length() < cell_px * 0.85:
		queued_dir = Vector2i.ZERO  # tap gardener to stop
		sfx("tap", 0.8)
		return
	if pos.y < origin.y + cell_px * float(rows) + 20.0:
		# tap-direction: walk toward the tapped side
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

func hud_text() -> String:
	return "Lv %d  Keys %d/%d  Moves %d" % [level, keys_got, keys_needed, moves_left]

# ---------------------------------------------------------------- drawing
func _hash2(x: int, y: int, k: int) -> float:
	var v: int = (x * 374761393 + y * 668265263 + k * 1442695041) & 0x7fffffff
	return float(v % 1000) / 1000.0

func _draw_hedge_blob(c: Control, center: Vector2, r: float, seed_x: int, seed_y: int, dark: float = 0.0) -> void:
	var base := Color(0.13, 0.42, 0.17).darkened(dark)
	c.draw_circle(center, r, base)
	for i in 2:
		var a: float = _hash2(seed_x, seed_y, i) * TAU
		var off := Vector2(cos(a), sin(a)) * r * 0.55
		var col: Color = base.lightened(0.10 + _hash2(seed_x, seed_y, i + 9) * 0.22)
		c.draw_circle(center + off, r * 0.52, col)
	for i in 1:
		var a2: float = _hash2(seed_x, seed_y, i + 20) * TAU
		var lp: Vector2 = center + Vector2(cos(a2), sin(a2)) * r * 0.62
		c.draw_circle(lp, r * 0.14, Color(0.45, 0.78, 0.30, 0.85))
	if _hash2(seed_x, seed_y, 33) < 0.16:
		var fp: Vector2 = center + Vector2((_hash2(seed_x, seed_y, 34) - 0.5) * r, (_hash2(seed_x, seed_y, 35) - 0.5) * r)
		for k in 5:
			var a3: float = float(k) * TAU / 5.0
			c.draw_circle(fp + Vector2(cos(a3), sin(a3)) * r * 0.13, r * 0.11, Color(1.0, 0.72, 0.82))
		c.draw_circle(fp, r * 0.09, accent())

func _draw_key(c: Control, center: Vector2, s: float) -> void:
	var bob: float = sin(time_alive * 3.4 + center.x * 0.05) * 3.0
	var p: Vector2 = center + Vector2(0, bob)
	c.draw_circle(p, s * 0.62, Color(1.0, 0.85, 0.24, 0.22 + 0.10 * sin(time_alive * 4.0)))
	c.draw_arc(p + Vector2(-s * 0.22, -s * 0.10), s * 0.24, 0, TAU, 24, accent(), 6.0, true)
	c.draw_line(p + Vector2(-s * 0.05, s * 0.05), p + Vector2(s * 0.34, s * 0.40), accent(), 7.0, true)
	c.draw_line(p + Vector2(s * 0.20, s * 0.26), p + Vector2(s * 0.34, s * 0.16), accent(), 6.0, true)
	c.draw_line(p + Vector2(s * 0.32, s * 0.38), p + Vector2(s * 0.44, s * 0.26), accent(), 6.0, true)

func _draw_gem(c: Control, center: Vector2, s: float, col: Color) -> void:
	var bob: float = sin(time_alive * 3.0 + center.y * 0.04) * 3.0
	var p: Vector2 = center + Vector2(0, bob)
	c.draw_circle(p, s * 0.66, Color(col, 0.20))
	var pts := PackedVector2Array([p + Vector2(-s * 0.34, -s * 0.30), p + Vector2(s * 0.34, -s * 0.30),
		p + Vector2(s * 0.52, -s * 0.02), p + Vector2(0, s * 0.52), p + Vector2(-s * 0.52, -s * 0.02)])
	c.draw_polygon(pts, PackedColorArray([col]))
	c.draw_polygon(PackedVector2Array([p + Vector2(-s * 0.34, -s * 0.30), p + Vector2(s * 0.34, -s * 0.30),
		p + Vector2(s * 0.52, -s * 0.02), p + Vector2(-s * 0.52, -s * 0.02)]),
		PackedColorArray([col.lightened(0.45)]))
	c.draw_circle(p + Vector2(-s * 0.16, -s * 0.14), 3.5, Color(1, 1, 1, 0.9))

func _draw_clock(c: Control, center: Vector2, s: float) -> void:
	var bob: float = sin(time_alive * 3.0 + center.x * 0.03) * 3.0
	var p: Vector2 = center + Vector2(0, bob)
	c.draw_circle(p, s * 0.44, Color(0.97, 0.96, 0.90))
	c.draw_arc(p, s * 0.44, 0, TAU, 28, accent2().darkened(0.15), 5.0, true)
	var a: float = time_alive * 1.6
	c.draw_line(p, p + Vector2(cos(a), sin(a)) * s * 0.30, Color(0.16, 0.30, 0.16), 4.0, true)
	c.draw_line(p, p + Vector2(cos(a * 0.4 + 1.2), sin(a * 0.4 + 1.2)) * s * 0.22, Color(0.16, 0.30, 0.16), 4.0, true)
	dtext(c, "+14", p + Vector2(0, s * 0.72), 24, Color(0.16, 0.40, 0.07))

func _draw_gardener(c: Control, center: Vector2, s: float) -> void:
	var bob: float = sin(time_alive * (9.0 if moving else 2.4)) * (2.6 if moving else 1.2)
	var p: Vector2 = center + Vector2(0, bob)
	var bump: Vector2 = Vector2(face_dir) * (bump_t * 14.0) if bump_t > 0.0 else Vector2.ZERO
	p += bump
	c.draw_circle(center + Vector2(0, s * 0.40), s * 0.34, Color(0, 0, 0, 0.22))  # shadow
	# boots + overalls
	var step: float = sin(time_alive * 11.0) * s * 0.10 if moving else 0.0
	c.draw_circle(p + Vector2(-s * 0.16, s * 0.40 + step), s * 0.13, Color(0.36, 0.22, 0.12))
	c.draw_circle(p + Vector2(s * 0.16, s * 0.40 - step), s * 0.13, Color(0.36, 0.22, 0.12))
	rrect(c, Rect2(p + Vector2(-s * 0.30, s * 0.02), Vector2(s * 0.60, s * 0.42)), 12, Color(0.20, 0.45, 0.72))
	# shirt + arms
	rrect(c, Rect2(p + Vector2(-s * 0.34, -s * 0.24), Vector2(s * 0.68, s * 0.34)), 13, Color(0.92, 0.48, 0.24))
	c.draw_circle(p + Vector2(-s * 0.40, s * 0.06 - step), s * 0.12, Color(0.98, 0.80, 0.64))
	c.draw_circle(p + Vector2(s * 0.40, s * 0.06 + step), s * 0.12, Color(0.98, 0.80, 0.64))
	# head + straw hat
	c.draw_circle(p + Vector2(0, -s * 0.42), s * 0.27, Color(0.98, 0.80, 0.64))
	var look := Vector2(face_dir) * s * 0.05
	c.draw_circle(p + Vector2(-s * 0.10, -s * 0.42) + look, 3.2, Color(0.16, 0.12, 0.10))
	c.draw_circle(p + Vector2(s * 0.10, -s * 0.42) + look, 3.2, Color(0.16, 0.12, 0.10))
	c.draw_arc(p + Vector2(0, -s * 0.34) + look, s * 0.10, 0.15 * PI, 0.85 * PI, 12, Color(0.55, 0.30, 0.20), 3.0, true)
	c.draw_circle(p + Vector2(0, -s * 0.58), s * 0.42, Color(0.94, 0.78, 0.38))
	c.draw_circle(p + Vector2(0, -s * 0.62), s * 0.26, Color(0.88, 0.68, 0.28))
	c.draw_arc(p + Vector2(0, -s * 0.62), s * 0.26, 0, TAU, 24, Color(0.72, 0.30, 0.24), 5.0, true)
	if keys_got > 0:
		_draw_key(c, p + Vector2(s * 0.48, -s * 0.30), s * 0.55)


# --- Patch Pass 5 perf: static-layer mesh batching helpers ---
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

func _m_line(verts: PackedVector3Array, cols: PackedColorArray,
		a: Vector2, b: Vector2, col: Color, width: float) -> void:
	var side: Vector2 = (b - a).normalized().orthogonal() * width * 0.5
	_m_quad(verts, cols, a - side, b - side, b + side, a + side, col)

func _make_mesh(verts: PackedVector3Array,
		cols: PackedColorArray) -> ArrayMesh:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_COLOR] = cols
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh

func _ensure_static_meshes() -> void:
	var sig := [cols, rows, cell_px, origin]
	if _edge_mesh == null or sig != _static_sig:
		_static_sig = sig
		_floor_mesh = null
		var ev := PackedVector3Array()
		var ec := PackedColorArray()
		for y in rows:
			for x in cols:
				var mask: int = int(walls[y][x])
				var tl: Vector2 = origin + Vector2(float(x) * cell_px, float(y) * cell_px)
				if (mask & 1) != 0:
					_m_hedge_edge(ev, ec, tl, tl + Vector2(cell_px, 0), x, y)
				if (mask & 8) != 0:
					_m_hedge_edge(ev, ec, tl, tl + Vector2(0, cell_px), x + 40, y)
				if y == rows - 1 and (mask & 4) != 0:
					_m_hedge_edge(ev, ec, tl + Vector2(0, cell_px), tl + Vector2(cell_px, cell_px), x, y + 40)
				if x == cols - 1 and (mask & 2) != 0:
					_m_hedge_edge(ev, ec, tl + Vector2(cell_px, 0), tl + Vector2(cell_px, cell_px), x + 80, y)
		_edge_mesh = _make_mesh(ev, ec)
	# floor rebuilds only when the visited set grows (lightened cells)
	if _floor_mesh == null or visited.size() != _floor_visited:
		_floor_visited = visited.size()
		var fv := PackedVector3Array()
		var fc := PackedColorArray()
		for y in rows:
			for x in cols:
				var p := Vector2i(x, y)
				var rect := Rect2(origin + Vector2(float(x) * cell_px, float(y) * cell_px), Vector2(cell_px, cell_px))
				var sandy: Color = Color(0.93, 0.85, 0.64) if (x + y) % 2 == 0 else Color(0.89, 0.80, 0.58)
				if visited.has(p):
					sandy = sandy.lightened(0.05)
				_m_rect(fv, fc, rect, sandy)
				var sp: Vector2 = rect.position + Vector2(_hash2(x, y, 40), _hash2(x, y, 50)) * cell_px
				_m_circle(fv, fc, sp, 3.0, Color(0.72, 0.62, 0.42, 0.55))
		_floor_mesh = _make_mesh(fv, fc)

func _m_hedge_edge(verts: PackedVector3Array, cols: PackedColorArray,
		a: Vector2, b: Vector2, sx: int, sy: int) -> void:
	var thick: float = cell_px * 0.34
	_m_line(verts, cols, a, b, Color(0.09, 0.34, 0.13), thick)
	_m_line(verts, cols, a, b, Color(0.14, 0.45, 0.18), thick * 0.68)
	_m_circle(verts, cols, a, thick * 0.5, Color(0.11, 0.40, 0.15))
	_m_circle(verts, cols, b, thick * 0.5, Color(0.11, 0.40, 0.15))
	for i in 3:
		var tt: float = (float(i) + 0.5) / 3.0
		var p: Vector2 = a.lerp(b, tt)
		var jitter: Vector2 = Vector2(_hash2(sx, sy, i) - 0.5, _hash2(sx, sy, i + 12) - 0.5) * cell_px * 0.16
		_m_circle(verts, cols, p + jitter, cell_px * 0.075, Color(0.30, 0.62, 0.24))
		_m_circle(verts, cols, p - jitter, cell_px * 0.055, Color(0.45, 0.78, 0.32))
	if _hash2(sx, sy, 33) < 0.14:
		var fp: Vector2 = a.lerp(b, 0.5)
		for k in 5:
			var ang: float = float(k) * TAU / 5.0
			_m_circle(verts, cols, fp + Vector2(cos(ang), sin(ang)) * 5.0, 4.2, Color(1.0, 0.72, 0.82))
		_m_circle(verts, cols, fp, 3.4, accent())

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
	var board := Rect2(origin - Vector2(12, 12), Vector2(cell_px * float(cols) + 24.0, cell_px * float(rows) + 24.0))
	# garden surround: lawn stripes + trees at corners
	rrect(c, board.grow(6.0), 26, Color(0.10, 0.38, 0.16), Color(1, 1, 1, 0.25), 2)
	# path cells (Patch Pass 5 perf: batched static mesh)
	_ensure_static_meshes()
	c.draw_mesh(_floor_mesh, null)
	# START label drawn after the hedge mesh below (Patch Pass 8)
	# exit gate
	var ec: Vector2 = _center(exit_cell)
	var unlocked: bool = keys_got >= keys_needed
	c.draw_circle(ec, cell_px * 0.46, Color(accent(), 0.30 + 0.14 * sin(time_alive * 4.0)) if unlocked else Color(0.5, 0.5, 0.5, 0.18))
	for sx in [-1.0, 1.0]:
		rrect(c, Rect2(ec + Vector2(sx * cell_px * 0.34 - 6.0, -cell_px * 0.42), Vector2(12, cell_px * 0.84)), 5,
			Color(0.55, 0.38, 0.20), Color(0.38, 0.25, 0.12), 2)
	c.draw_arc(ec + Vector2(0, -cell_px * 0.10), cell_px * 0.36, PI, TAU, 24,
		accent() if unlocked else Color(0.62, 0.62, 0.62), 8.0, true)
	# EXIT/LOCK label drawn after the hedge mesh below (Patch Pass 8)
	# items
	for p in items.keys():
		var kind: String = str(items[p])
		var ctr: Vector2 = _center(p)
		match kind:
			"key": _draw_key(c, ctr, cell_px * 0.85)
			"gem": _draw_gem(c, ctr, cell_px * 0.72, Color(0.30, 0.80, 0.95))
			"biggem": _draw_gem(c, ctr, cell_px * 0.88, Color(0.96, 0.45, 0.78))
			"clock": _draw_clock(c, ctr, cell_px * 0.80)
	# regrowing cells: sprouts scale up + warning ring
	for p in regrow.keys():
		var ctr2: Vector2 = _center(p)
		var frac: float = clampf(1.0 - float(regrow[p]) / regrow_delay, 0.0, 1.0)
		var warn: Color = Color(1.0, 0.55, 0.25, 0.16 + 0.34 * frac)
		c.draw_arc(ctr2, cell_px * 0.44, 0, TAU, 28, warn, 4.0, true)
		var r: float = cell_px * (0.08 + 0.26 * frac)
		_draw_hedge_blob(c, ctr2, r, p.x * 3 + 1, p.y * 3 + 2, 0.05)
		# sprout stems
		for i in 3:
			var a: float = -PI / 2.0 + (float(i) - 1.0) * 0.6
			var tip: Vector2 = ctr2 + Vector2(cos(a), sin(a)) * (r + cell_px * 0.16 * frac)
			c.draw_line(ctr2, tip, Color(0.35, 0.70, 0.26), 3.5, true)
			c.draw_circle(tip, 4.5 + 3.0 * frac, Color(0.55, 0.88, 0.35))
	# sealed cells: full hedge
	for p in sealed.keys():
		_draw_hedge_blob(c, _center(p), cell_px * 0.54, p.x * 5 + 7, p.y * 5 + 3, 0.10)
	# hedge walls (Patch Pass 5 perf: batched static mesh)
	c.draw_mesh(_edge_mesh, null)
	_cell_label(c, "START", _center(start_cell)
		+ Vector2(0, cell_px * 0.30), 24, Color(0.32, 0.24, 0.10),
		Color(0.97, 0.92, 0.75, 0.96), board, 100.0)
	_cell_label(c, "EXIT" if unlocked else "LOCK",
		ec + Vector2(0, cell_px * 0.32), 28 if unlocked else 26,
		Color(0.20, 0.40, 0.07) if unlocked else Color(0.28, 0.28, 0.28),
		Color(0.97, 0.92, 0.75, 0.96), board, 88.0 if unlocked else 94.0)
	# player
	_draw_gardener(c, _pos_px(player_pos), cell_px * 0.92)
	# status strip + message
	var strip_y: float = board.position.y + board.size.y + 14.0
	dtext(c, "Keys %d/%d    ◆ %d    Moves left %d" % [keys_got, keys_needed, gems_got, moves_left],
		Vector2(W() / 2.0, strip_y + 16.0), 29, Color(1, 1, 1, 0.95))
	if moves_left <= 10 and state == ST_PLAYING:
		dtext(c, "⚠ %d moves left!" % moves_left, Vector2(W() / 2.0, strip_y + 50.0), 27, Color(1.0, 0.82, 0.55))
	elif msg_t > 0.0 and msg != "":
		dtext(c, msg, Vector2(W() / 2.0, strip_y + 50.0), 27, accent())
	else:
		dtext(c, "Hedges regrow behind you — commit!", Vector2(W() / 2.0, strip_y + 50.0), 26, Color(1, 1, 1, 0.92), false)
	# D-pad
	var pad: Dictionary = _dpad_rects()
	var arrows: Dictionary = {Vector2i(0, -1): "▲", Vector2i(0, 1): "▼", Vector2i(-1, 0): "◀", Vector2i(1, 0): "▶"}
	for d in pad.keys():
		var r: Rect2 = pad[d]
		var active: bool = queued_dir == d or (moving and move_dir == d)
		rrect(c, r, 22, accent().darkened(0.08) if active else Color(0.08, 0.34, 0.16, 0.92),
			Color(1, 1, 1, 0.55), 2)
		dtext(c, str(arrows[d]), r.get_center(), 36, Color(0.14, 0.30, 0.10) if active else Color(1, 1, 1, 0.95))


func draw_menu_art(c: Control) -> void:
	var center := Vector2(W() * 0.5, H() * 0.365)
	c.draw_circle(center, 118.0, Color(accent(), 0.16))
	c.draw_circle(center, 92.0, Color(accent2(), 0.20))
	c.draw_arc(center, 118.0, 0, TAU, 48, Color(1, 1, 1, 0.35), 3.0, true)
	# mini maze: sandy path winding between hedge blobs
	var path_pts: Array = [Vector2(-84, 78), Vector2(-84, -8), Vector2(-8, -8), Vector2(-8, -72), Vector2(72, -72)]
	for i in path_pts.size() - 1:
		c.draw_line(center + path_pts[i], center + path_pts[i + 1], Color(0.93, 0.85, 0.64), 34.0, true)
	for bp in [Vector2(-84, -62), Vector2(-40, 44), Vector2(38, 6), Vector2(80, 62), Vector2(34, -34), Vector2(-88, 30)]:
		_draw_hedge_blob(c, center + bp, 34.0, int(bp.x), int(bp.y))
	_draw_key(c, center + Vector2(72, -72), 52.0)
	_draw_gem(c, center + Vector2(-8, 40), 40.0, Color(0.30, 0.80, 0.95))
	_draw_gardener(c, center + Vector2(-84, 66), 62.0)
	# sprout showing regrowth
	var sp: Vector2 = center + Vector2(58, 88)
	c.draw_line(sp + Vector2(0, 16), sp + Vector2(0, -12), Color(0.35, 0.70, 0.26), 5.0, true)
	c.draw_circle(sp + Vector2(-11, -14), 10, Color(0.55, 0.88, 0.35))
	c.draw_circle(sp + Vector2(11, -18), 11, Color(0.45, 0.80, 0.30))

func selftest_step(_i: int) -> void:
	# Bot: Dijkstra to the nearest key, then to the exit, steering the
	# queued direction from wherever the gardener is heading. Regrowing
	# cells cost extra, so the bot commits to safe routes.
	var anchor: Vector2i = target_cell if moving else player_cell
	var goal: Vector2i = exit_cell
	if keys_got < keys_needed:
		var best_len: int = 99999
		for p in items.keys():
			if str(items[p]) == "key":
				var plen: int = _path(anchor, p).size()
				if plen > 0 and plen < best_len:
					best_len = plen
					goal = p
	var path: Array = _path(anchor, goal)
	if path.size() < 2:
		# at goal (e.g. standing on exit without key): head for a key
		if anchor == exit_cell and keys_got < keys_needed:
			for p in items.keys():
				if str(items[p]) == "key":
					path = _path(anchor, p)
					break
		if path.size() < 2:
			return
	var next_cell: Vector2i = path[1]
	var d: Vector2i = next_cell - anchor
	if moving:
		queued_dir = d
	else:
		_queue_dir(d)
