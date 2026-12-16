# Cave Crystal Maze — generated crystal-cave maze (recursive backtracker
# plus a few knocked-through loops, always solvable). Twist: your lantern
# light SHRINKS over time, so the visible cave closes in around you.
# Crystal clusters recharge the lantern and score well, but they sit in
# dead ends — every recharge is a risk/reward detour. Reach the exit
# gate before the light dies. Distinct from Hedge Maze Escape (#27):
# no regrowing walls or move budget; the pressure is darkness itself.
extends "res://scripts/core.gd"

const DIRS: Array = [Vector2i(0, -1), Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0)]
const BITS: Array = [1, 2, 4, 8]  # N E S W

var cols: int = 7
var rows: int = 11
var walls: Array = []            # walls[y][x] int bitmask of walled sides
var start_cell := Vector2i(0, 10)
var exit_cell := Vector2i(6, 0)
var player_cell := Vector2i(0, 10)
var target_cell := Vector2i(0, 10)
var player_pos := Vector2.ZERO   # in cell coordinates (float)
var moving: bool = false
var move_dir := Vector2i.ZERO
var queued_dir := Vector2i.ZERO
var face_dir := Vector2i(0, -1)
var visited: Dictionary = {}
var crystals: Dictionary = {}    # Vector2i -> true (dead-end clusters)
var shards: Dictionary = {}      # Vector2i -> true (small route shards)
var crystals_total: int = 0
var crystals_got: int = 0
var light: float = 100.0         # 0..100 lantern charge
var light_drain: float = 1.7     # charge per second
var elapsed: float = 0.0
var msg: String = ""
var msg_t: float = 0.0
var bump_t: float = 0.0
var warn_t: float = 0.0
var popup_flip: bool = false
var cell_px: float = 64.0
var origin := Vector2.ZERO
var press_pos := Vector2.ZERO
var swipe_acc := Vector2.ZERO

func game_config() -> Dictionary:
	return {
		"title": "Cave Crystal Maze",
		"subtitle": "Your lantern is fading. Crystals recharge it.",
		"howto": "Swipe, tap a direction, or use the arrow pad to explore the crystal cave and reach the glowing exit gate.\n\nYour lantern light SHRINKS every second, so the cave closes in around you. Crystal clusters refill the lantern and score big — but they grow in dead ends, so each recharge is a detour you must walk back from. Small shards on the path give a little light. Faint sparkles in the dark mark crystals and the exit.\n\nIf the light dies, the level is lost. Bigger caves and a faster-fading lantern each level.",
		"hint": "Swipe to explore — grab crystals to recharge!",
		"motif": "cavecrystal",
		"has_levels": true,
		"bg_top": Color(0.043, 0.063, 0.149), "bg_bot": Color(0.086, 0.125, 0.239),
		"accent": Color(0.302, 0.910, 1.0), "accent2": Color(0.702, 0.533, 1.0),
		"panel": Color(0.05, 0.07, 0.16, 0.94),
	}

func _layout() -> void:
	cell_px = minf((W() - 36.0) / float(cols), 716.0 / float(rows))
	origin = Vector2((W() - cell_px * float(cols)) / 2.0, 142.0)

func _board_bottom() -> float:
	return origin.y + cell_px * float(rows) + 12.0

func _center(p: Vector2i) -> Vector2:
	return origin + Vector2((float(p.x) + 0.5) * cell_px, (float(p.y) + 0.5) * cell_px)

func _pos_px(p: Vector2) -> Vector2:
	return origin + Vector2((p.x + 0.5) * cell_px, (p.y + 0.5) * cell_px)

func _in_bounds(p: Vector2i) -> bool:
	return p.x >= 0 and p.y >= 0 and p.x < cols and p.y < rows

func _open(p: Vector2i, dir_idx: int) -> bool:
	var n: Vector2i = p + (DIRS[dir_idx] as Vector2i)
	if not _in_bounds(n):
		return false
	return (int(walls[p.y][p.x]) & int(BITS[dir_idx])) == 0

# BFS path (list of cells from `from` to `to` inclusive). Empty = unreachable.
func _path(from: Vector2i, to: Vector2i) -> Array:
	if from == to:
		return [from]
	var prev: Dictionary = {from: from}
	var queue: Array = [from]
	var head: int = 0
	while head < queue.size():
		var cur: Vector2i = queue[head]
		head += 1
		if cur == to:
			break
		for di in 4:
			if not _open(cur, di):
				continue
			var n: Vector2i = cur + (DIRS[di] as Vector2i)
			if not prev.has(n):
				prev[n] = cur
				queue.append(n)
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
	rows = mini(10 + level, 15)
	# Full lantern lasts ~59s on level 1, fading faster on later levels.
	light_drain = 100.0 / maxf(30.0, 62.0 - float(level) * 3.0)
	_layout()
	# --- recursive backtracker maze, then knock through a few loops ---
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
			var n: Vector2i = cur + (DIRS[di] as Vector2i)
			if _in_bounds(n) and not seen.has(n):
				options.append(di)
		if options.is_empty():
			stack.pop_back()
			continue
		var di2: int = int(options[rng.randi() % options.size()])
		var nxt: Vector2i = cur + (DIRS[di2] as Vector2i)
		walls[cur.y][cur.x] = int(walls[cur.y][cur.x]) & ~int(BITS[di2])
		walls[nxt.y][nxt.x] = int(walls[nxt.y][nxt.x]) & ~int(BITS[(di2 + 2) % 4])
		seen[nxt] = true
		stack.append(nxt)
	# loops: extra openings so route choice matters (still always solvable)
	var loops: int = mini(2 + level, 7)
	var guard: int = 0
	while loops > 0 and guard < 200:
		guard += 1
		var px: int = rng.randi() % cols
		var py: int = rng.randi() % rows
		var di3: int = rng.randi() % 4
		var p := Vector2i(px, py)
		var q: Vector2i = p + (DIRS[di3] as Vector2i)
		if not _in_bounds(q):
			continue
		if (int(walls[py][px]) & int(BITS[di3])) == 0:
			continue
		walls[py][px] = int(walls[py][px]) & ~int(BITS[di3])
		walls[q.y][q.x] = int(walls[q.y][q.x]) & ~int(BITS[(di3 + 2) % 4])
		loops -= 1
	start_cell = Vector2i(0, rows - 1)
	exit_cell = Vector2i(cols - 1, 0)
	player_cell = start_cell
	target_cell = start_cell
	player_pos = Vector2(start_cell)
	moving = false
	move_dir = Vector2i.ZERO
	queued_dir = Vector2i.ZERO
	face_dir = Vector2i(0, -1)
	visited = {start_cell: true}
	crystals.clear()
	shards.clear()
	crystals_got = 0
	light = 100.0
	elapsed = 0.0
	msg = ""
	msg_t = 0.0
	bump_t = 0.0
	warn_t = 0.0
	popup_flip = false
	# --- crystal clusters in dead ends (the risk/reward detours) ---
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
	# farthest from start first, spread out so detours cover the cave
	dead_ends.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		return _path(start_cell, a).size() > _path(start_cell, b).size())
	var want: int = mini(4 + level, 7)
	for de in dead_ends:
		if crystals.size() >= want:
			break
		var cell_de: Vector2i = de
		var too_close: bool = false
		for placed in crystals.keys():
			var placed_cell: Vector2i = placed
			if absi(placed_cell.x - cell_de.x) + absi(placed_cell.y - cell_de.y) < 4:
				too_close = true
		if not too_close:
			crystals[cell_de] = true
	# top up from remaining dead ends if spacing filtered too many out
	for de2 in dead_ends:
		if crystals.size() >= want:
			break
		crystals[de2] = true
	crystals_total = crystals.size()
	# small shards along the solution route (a little light, early score)
	var solution: Array = _path(start_cell, exit_cell)
	for frac in [0.16, 0.48, 0.80]:
		if solution.size() > 8:
			var sp: Vector2i = solution[int(float(solution.size()) * float(frac))]
			if sp != start_cell and sp != exit_cell and not crystals.has(sp):
				shards[sp] = true

func _popup_below(text: String, col: Color) -> void:
	# Popups sit below the board, alternating sides so they never stack
	# over the maze, the status strip centre, or each other.
	popup_flip = not popup_flip
	var px: float = W() / 2.0 + (185.0 if popup_flip else -185.0)
	popup(Vector2(px, H() - 44.0), text, col)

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
	if crystals.has(player_cell):
		crystals.erase(player_cell)
		crystals_got += 1
		light = minf(100.0, light + 34.0)
		add_score(150)
		_popup_below("+150 refilled!", accent())
		burst(_center(player_cell), accent(), 28, 320.0)
		burst(_center(player_cell), accent2(), 16, 220.0)
		sfx("collect", 1.2)
		buzz(35)
		_show_msg("Crystal cluster! Light restored.")
	elif shards.has(player_cell):
		shards.erase(player_cell)
		light = minf(100.0, light + 9.0)
		add_score(30)
		_popup_below("+30  shard", Color(0.65, 0.95, 1.0))
		burst(_center(player_cell), Color(0.65, 0.95, 1.0), 14, 220.0)
		sfx("collect", 1.45)
	if player_cell == exit_cell:
		queued_dir = Vector2i.ZERO
		var bonus: int = 300 + int(light) * 4 + crystals_got * 40
		add_score(bonus)
		_popup_below("+%d  exit bonus" % bonus, accent())
		burst(_center(exit_cell), accent(), 36, 380.0)
		burst(_center(exit_cell), Color(1.0, 0.80, 0.35), 22, 280.0)
		game_over(true, "Out of the cave with %d%% light left, %d/%d crystal clusters, in %ds." % [
			int(light), crystals_got, crystals_total, int(elapsed)])
		return
	if queued_dir != Vector2i.ZERO:
		if not _try_step(queued_dir):
			queued_dir = Vector2i.ZERO

func _show_msg(t: String) -> void:
	msg = t
	msg_t = 2.4

func tick_game(delta: float) -> void:
	msg_t = maxf(0.0, msg_t - delta)
	bump_t = maxf(0.0, bump_t - delta)
	elapsed += delta
	# the lantern fades whether you move or think
	light -= light_drain * delta
	if light <= 25.0 and light > 0.0:
		warn_t -= delta
		if warn_t <= 0.0:
			warn_t = 1.6
			sfx("pop", 0.7)
			_show_msg("Lantern dying — find a crystal cluster!")
	if light <= 0.0:
		light = 0.0
		queued_dir = Vector2i.ZERO
		game_over(false, "The lantern died in the dark. Crystals gathered: %d/%d." % [
			crystals_got, crystals_total])
		return
	if moving:
		var speed: float = 6.4  # cells per second
		var dest := Vector2(target_cell)
		var d: Vector2 = dest - player_pos
		var step: float = speed * delta
		if d.length() <= step:
			_arrive()
		else:
			player_pos += d.normalized() * step

func _dpad_rects() -> Dictionary:
	var cx: float = W() / 2.0
	var cy: float = H() - 202.0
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
		queued_dir = Vector2i.ZERO  # tap explorer to stop
		sfx("tap", 0.8)
		return
	if pos.y < _board_bottom() + 16.0:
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
	return "Lv %d ◆%d/%d %d%%" % [level, crystals_got, crystals_total, int(light)]

# ---------------------------------------------------------------- drawing
func _hash2(x: int, y: int, k: int) -> float:
	var v: int = (x * 374761393 + y * 668265263 + k * 1442695041) & 0x7fffffff
	return float(v % 1000) / 1000.0

func _light_radius() -> float:
	var frac: float = clampf(light / 100.0, 0.0, 1.0)
	var flicker: float = 1.0 + sin(time_alive * 9.0) * 0.018 + sin(time_alive * 23.0) * 0.012
	return cell_px * (0.85 + 2.65 * frac) * flicker

func _draw_crystal_cluster(c: Control, center: Vector2, s: float, glow_alpha: float) -> void:
	var pulse: float = 0.85 + 0.15 * sin(time_alive * 3.6 + center.x * 0.04)
	c.draw_circle(center, s * 0.72 * pulse, Color(accent(), glow_alpha))
	# three shards: tall centre (cyan), flanking violet / pale
	var shards_spec: Array = [
		[Vector2(0, 0.30), 0.34, 0.86, accent()],
		[Vector2(-0.30, 0.34), 0.24, 0.58, accent2()],
		[Vector2(0.30, 0.34), 0.22, 0.50, Color(0.62, 0.92, 1.0)],
	]
	for spec in shards_spec:
		var base: Vector2 = center + (spec[0] as Vector2) * s
		var hw: float = float(spec[1]) * s
		var hh: float = float(spec[2]) * s
		var col: Color = spec[3]
		var pts := PackedVector2Array([
			base + Vector2(-hw, 0), base + Vector2(-hw * 0.55, -hh * 0.72),
			base + Vector2(0, -hh), base + Vector2(hw * 0.55, -hh * 0.72),
			base + Vector2(hw, 0)])
		c.draw_polygon(pts, PackedColorArray([col]))
		c.draw_polygon(PackedVector2Array([
			base + Vector2(-hw * 0.55, -hh * 0.72), base + Vector2(0, -hh),
			base + Vector2(0, 0), base + Vector2(-hw, 0)]),
			PackedColorArray([col.lightened(0.42)]))
		c.draw_circle(base + Vector2(-hw * 0.25, -hh * 0.55), 3.0, Color(1, 1, 1, 0.9))
	c.draw_circle(center + Vector2(0, s * 0.34), s * 0.30, Color(0.16, 0.18, 0.30, 0.9))

func _draw_shard(c: Control, center: Vector2, s: float) -> void:
	var bob: float = sin(time_alive * 3.2 + center.y * 0.05) * 3.0
	var p: Vector2 = center + Vector2(0, bob)
	c.draw_circle(p, s * 0.42, Color(accent(), 0.20))
	c.draw_polygon(PackedVector2Array([
		p + Vector2(0, -s * 0.42), p + Vector2(s * 0.24, 0),
		p + Vector2(0, s * 0.42), p + Vector2(-s * 0.24, 0)]),
		PackedColorArray([Color(0.62, 0.94, 1.0)]))
	c.draw_circle(p + Vector2(-s * 0.07, -s * 0.14), 3.0, Color(1, 1, 1, 0.9))

func _draw_explorer(c: Control, center: Vector2, s: float) -> void:
	var bob: float = sin(time_alive * (10.0 if moving else 2.6)) * (2.4 if moving else 1.1)
	var p: Vector2 = center + Vector2(0, bob)
	var bump: Vector2 = Vector2(face_dir) * (bump_t * 14.0) if bump_t > 0.0 else Vector2.ZERO
	p += bump
	c.draw_circle(center + Vector2(0, s * 0.42), s * 0.34, Color(0, 0, 0, 0.30))  # shadow
	# boots + trousers
	var step: float = sin(time_alive * 12.0) * s * 0.09 if moving else 0.0
	c.draw_circle(p + Vector2(-s * 0.15, s * 0.42 + step), s * 0.12, Color(0.24, 0.16, 0.10))
	c.draw_circle(p + Vector2(s * 0.15, s * 0.42 - step), s * 0.12, Color(0.24, 0.16, 0.10))
	rrect(c, Rect2(p + Vector2(-s * 0.27, s * 0.04), Vector2(s * 0.54, s * 0.40)), 11, Color(0.30, 0.34, 0.48))
	# jacket + backpack strap
	rrect(c, Rect2(p + Vector2(-s * 0.33, -s * 0.26), Vector2(s * 0.66, s * 0.38)), 13, Color(0.85, 0.42, 0.20))
	c.draw_line(p + Vector2(-s * 0.26, -s * 0.22), p + Vector2(s * 0.26, s * 0.08), Color(0.45, 0.28, 0.14), 6.0, true)
	c.draw_circle(p + Vector2(-s * 0.39, s * 0.04 - step), s * 0.11, Color(0.98, 0.80, 0.64))
	# head + helmet with lamp
	c.draw_circle(p + Vector2(0, -s * 0.44), s * 0.26, Color(0.98, 0.80, 0.64))
	var look := Vector2(face_dir) * s * 0.05
	c.draw_circle(p + Vector2(-s * 0.09, -s * 0.44) + look, 3.2, Color(0.14, 0.10, 0.08))
	c.draw_circle(p + Vector2(s * 0.09, -s * 0.44) + look, 3.2, Color(0.14, 0.10, 0.08))
	c.draw_arc(p + Vector2(0, -s * 0.36) + look, s * 0.09, 0.15 * PI, 0.85 * PI, 12, Color(0.55, 0.30, 0.20), 3.0, true)
	c.draw_arc(p + Vector2(0, -s * 0.50), s * 0.30, PI, TAU, 24, Color(1.0, 0.78, 0.25), s * 0.20, true)
	rrect(c, Rect2(p + Vector2(-s * 0.36, -s * 0.56), Vector2(s * 0.72, s * 0.10)), 5, Color(0.92, 0.66, 0.18))
	c.draw_circle(p + Vector2(0, -s * 0.68), s * 0.10, Color(1.0, 0.92, 0.60))
	# held lantern in the facing hand
	var lp: Vector2 = p + Vector2(s * 0.46, s * 0.10 + step)
	c.draw_line(p + Vector2(s * 0.34, -s * 0.02), lp + Vector2(0, -s * 0.14), Color(0.98, 0.80, 0.64), 7.0, true)
	var glow: float = clampf(light / 100.0, 0.12, 1.0)
	c.draw_circle(lp, s * 0.34, Color(1.0, 0.80, 0.35, 0.30 * glow))
	rrect(c, Rect2(lp + Vector2(-s * 0.13, -s * 0.16), Vector2(s * 0.26, s * 0.34)), 6,
		Color(1.0, 0.82, 0.40), Color(0.40, 0.28, 0.12), 3)
	c.draw_circle(lp + Vector2(0, s * 0.01), s * 0.08, Color(1.0, 0.97, 0.82))

func _draw_rock_edge(c: Control, a: Vector2, b: Vector2, sx: int, sy: int) -> void:
	var thick: float = cell_px * 0.36
	c.draw_line(a, b, Color(0.10, 0.12, 0.24), thick, true)
	c.draw_line(a, b, Color(0.17, 0.20, 0.36), thick * 0.66, true)
	c.draw_circle(a, thick * 0.5, Color(0.13, 0.16, 0.30))
	c.draw_circle(b, thick * 0.5, Color(0.13, 0.16, 0.30))
	for i in 3:
		var t: float = (float(i) + 0.5) / 3.0
		var p: Vector2 = a.lerp(b, t)
		var jitter: Vector2 = Vector2(_hash2(sx, sy, i) - 0.5, _hash2(sx, sy, i + 12) - 0.5) * cell_px * 0.15
		c.draw_circle(p + jitter, cell_px * 0.065, Color(0.28, 0.32, 0.52))
		if _hash2(sx, sy, i + 24) < 0.30:
			# tiny embedded crystal glint in the rock
			c.draw_polygon(star_points(p - jitter, cell_px * 0.075, cell_px * 0.032),
				PackedColorArray([Color(accent(), 0.85)]))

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
	rrect(c, board.grow(6.0), 26, Color(0.07, 0.09, 0.20), Color(1, 1, 1, 0.22), 2)
	# cave floor cells
	for y in rows:
		for x in cols:
			var p := Vector2i(x, y)
			var rect := Rect2(origin + Vector2(float(x) * cell_px, float(y) * cell_px), Vector2(cell_px, cell_px))
			var floor_col: Color = Color(0.20, 0.23, 0.38) if (x + y) % 2 == 0 else Color(0.17, 0.20, 0.34)
			if visited.has(p):
				floor_col = floor_col.lightened(0.07)
			c.draw_rect(rect, floor_col)
			var sp: Vector2 = rect.position + Vector2(_hash2(x, y, 40), _hash2(x, y, 50)) * cell_px
			c.draw_circle(sp, 3.0, Color(0.38, 0.42, 0.62, 0.6))
			# START label drawn after the darkness below (Patch 8)
	# exit gate: stone arch with daylight beyond
	var ec: Vector2 = _center(exit_cell)
	c.draw_circle(ec, cell_px * 0.47, Color(1.0, 0.88, 0.50, 0.28 + 0.12 * sin(time_alive * 4.0)))
	for sx in [-1.0, 1.0]:
		rrect(c, Rect2(ec + Vector2(sx * cell_px * 0.34 - 6.0, -cell_px * 0.42), Vector2(12, cell_px * 0.84)), 5,
			Color(0.32, 0.34, 0.50), Color(0.18, 0.20, 0.34), 2)
	c.draw_arc(ec + Vector2(0, -cell_px * 0.08), cell_px * 0.36, PI, TAU, 24, Color(1.0, 0.85, 0.42), 8.0, true)
	c.draw_circle(ec + Vector2(0, -cell_px * 0.02), cell_px * 0.17, Color(1.0, 0.94, 0.66))
	# EXIT label drawn after the darkness below (Patch Pass 8)
	# rock walls (N and W edges per cell, plus outer S/E border)
	for y in rows:
		for x in cols:
			var mask: int = int(walls[y][x])
			var tl: Vector2 = origin + Vector2(float(x) * cell_px, float(y) * cell_px)
			if (mask & 1) != 0:
				_draw_rock_edge(c, tl, tl + Vector2(cell_px, 0), x, y)
			if (mask & 8) != 0:
				_draw_rock_edge(c, tl, tl + Vector2(0, cell_px), x + 40, y)
			if y == rows - 1 and (mask & 4) != 0:
				_draw_rock_edge(c, tl + Vector2(0, cell_px), tl + Vector2(cell_px, cell_px), x, y + 40)
			if x == cols - 1 and (mask & 2) != 0:
				_draw_rock_edge(c, tl + Vector2(cell_px, 0), tl + Vector2(cell_px, cell_px), x + 80, y)
	# items above rock edges so clusters stay readable
	for p in crystals.keys():
		_draw_crystal_cluster(c, _center(p), cell_px * 0.92, 0.22)
	for p in shards.keys():
		_draw_shard(c, _center(p), cell_px * 0.72)
	# --- darkness: concentric bands closing in as the lantern fades ---
	var player_px: Vector2 = _pos_px(player_pos)
	var radius: float = _light_radius()
	# warm pool of light inside the radius
	c.draw_circle(player_px, radius, Color(1.0, 0.82, 0.45, 0.10))
	c.draw_circle(player_px, radius * 0.62, Color(1.0, 0.85, 0.50, 0.10))
	var band: float = 17.0
	var r: float = radius + band * 0.5
	while r < 1150.0:
		var t: float = clampf((r - radius) / 340.0, 0.0, 1.0)
		var alpha: float = lerpf(0.16, 0.96, t * t * (3.0 - 2.0 * t))
		c.draw_arc(player_px, r, 0, TAU, 72, Color(0.015, 0.02, 0.06, alpha), band + 2.0, true)
		r += band
	# faint sparkles through the dark: crystals + exit stay findable
	for p in crystals.keys():
		var ctr: Vector2 = _center(p)
		if ctr.distance_to(player_px) > radius:
			var tw: float = 0.45 + 0.35 * sin(time_alive * 4.2 + ctr.x * 0.05)
			c.draw_polygon(star_points(ctr, 13.0, 5.5), PackedColorArray([Color(accent(), tw)]))
	if ec.distance_to(player_px) > radius:
		var tw2: float = 0.45 + 0.35 * sin(time_alive * 3.4)
		c.draw_polygon(star_points(ec, 15.0, 6.5), PackedColorArray([Color(1.0, 0.88, 0.50, tw2)]))
	# Patch Pass 8: START/EXIT pills exempt from the darkness
	# dimming and drawn over the rock walls, clamped in the board
	_cell_label(c, "START", _center(start_cell)
		+ Vector2(0, cell_px * 0.30), 24, Color(0.85, 0.90, 1.0),
		Color(0.05, 0.07, 0.16, 0.92), board, 100.0)
	_cell_label(c, "EXIT", ec + Vector2(0, cell_px * 0.32), 28,
		Color(1.0, 0.90, 0.55), Color(0.05, 0.07, 0.16, 0.92),
		board, 88.0)
	# explorer on top of the dark, lantern ring showing the light edge
	c.draw_arc(player_px, radius, 0, TAU, 72, Color(1.0, 0.82, 0.45, 0.35), 3.0, true)
	_draw_explorer(c, player_px, cell_px * 0.92)
	# --- status strip: lantern bar + crystals, below the board ---
	var strip_y: float = _board_bottom() + 16.0
	var bar := Rect2(W() / 2.0 - 240.0, strip_y, 480.0, 30.0)
	rrect(c, bar, 15, Color(0.05, 0.06, 0.14, 0.92), Color(1, 1, 1, 0.35), 2)
	var frac: float = clampf(light / 100.0, 0.0, 1.0)
	var bar_col: Color = Color(1.0, 0.80, 0.35) if light > 25.0 else Color(1.0, 0.42, 0.32)
	if frac > 0.02:
		rrect(c, Rect2(bar.position + Vector2(3, 3), Vector2((bar.size.x - 6.0) * frac, bar.size.y - 6.0)),
			12, bar_col)
	rrect(c, Rect2(bar.get_center() - Vector2(64, 16), Vector2(128, 32)), 16, Color(0.98, 0.94, 0.80, 0.94))
	dtext(c, "☀ %d%%" % int(light), bar.get_center(), 26, Color(0.16, 0.12, 0.04))
	dtext(c, "◆ %d/%d clusters" % [crystals_got, crystals_total],
		Vector2(W() / 2.0, strip_y + 58.0), 27, Color(1, 1, 1, 0.95))
	if light <= 25.0 and state == ST_PLAYING:
		dtext(c, "⚠ Lantern dying — find a crystal!", Vector2(W() / 2.0, strip_y + 92.0), 26,
			Color(1.0, 0.66, 0.45))
	elif msg_t > 0.0 and msg != "":
		dtext(c, msg, Vector2(W() / 2.0, strip_y + 92.0), 26, accent())
	else:
		dtext(c, "Crystals hide in dead ends — detour or dash?", Vector2(W() / 2.0, strip_y + 92.0),
			26, Color(1, 1, 1, 0.92), false)
	# D-pad
	var pad: Dictionary = _dpad_rects()
	var arrows: Dictionary = {Vector2i(0, -1): "▲", Vector2i(0, 1): "▼", Vector2i(-1, 0): "◀", Vector2i(1, 0): "▶"}
	for d in pad.keys():
		var rect2: Rect2 = pad[d]
		var active: bool = queued_dir == d or (moving and move_dir == d)
		rrect(c, rect2, 22, accent().darkened(0.25) if active else Color(0.10, 0.13, 0.28, 0.94),
			Color(1, 1, 1, 0.55), 2)
		dtext(c, str(arrows[d]), rect2.get_center(), 36,
			Color(0.04, 0.16, 0.20) if active else Color(1, 1, 1, 0.95))

func draw_menu_art(c: Control) -> void:
	var center := Vector2(W() * 0.5, H() * 0.365)
	c.draw_circle(center, 118.0, Color(accent(), 0.16))
	c.draw_circle(center, 92.0, Color(accent2(), 0.20))
	c.draw_arc(center, 118.0, 0, TAU, 48, Color(1, 1, 1, 0.35), 3.0, true)
	# cave mouth: dark arch, crystal clusters, explorer with lantern
	c.draw_arc(center + Vector2(0, 66), 96.0, PI, TAU, 40, Color(0.13, 0.16, 0.30), 30.0, true)
	c.draw_circle(center + Vector2(0, 66), 82.0, Color(0.04, 0.05, 0.12, 0.85))
	_draw_crystal_cluster(c, center + Vector2(-58, 62), 84.0, 0.26)
	_draw_crystal_cluster(c, center + Vector2(64, 70), 62.0, 0.22)
	_draw_explorer(c, center + Vector2(2, 40), 76.0)
	c.draw_circle(center + Vector2(2, 40), 74.0, Color(1.0, 0.82, 0.45, 0.10))
	for sp in [Vector2(-88, -62), Vector2(84, -84), Vector2(30, -104)]:
		c.draw_polygon(star_points(center + sp, 13.0, 5.5), PackedColorArray([accent()]))

func selftest_step(_i: int) -> void:
	# Bot: BFS pathfinding. Detours to the cheapest crystal cluster first
	# (smallest extra distance vs going straight to the exit), refills
	# again if the lantern runs low, otherwise heads for the exit.
	var anchor: Vector2i = target_cell if moving else player_cell
	var goal: Vector2i = exit_cell
	var direct: int = _path(anchor, exit_cell).size()
	var best_detour: int = 99999
	var best_crystal := Vector2i(-1, -1)
	for p in crystals.keys():
		var cell_p: Vector2i = p
		var to_c: int = _path(anchor, cell_p).size()
		var c_to_exit: int = _path(cell_p, exit_cell).size()
		if to_c == 0 or c_to_exit == 0:
			continue
		var detour: int = to_c + c_to_exit - direct
		if detour < best_detour:
			best_detour = detour
			best_crystal = cell_p
	if best_crystal.x >= 0 and ((crystals_got == 0 and best_detour <= 16) or light < 42.0):
		goal = best_crystal
	var path: Array = _path(anchor, goal)
	if path.size() < 2:
		return
	var next_cell: Vector2i = path[1]
	var d: Vector2i = next_cell - anchor
	if moving:
		queued_dir = d
	else:
		_queue_dir(d)
