# Market Alley Maze — maze whose alleys open and close as market stalls
# set up and pack away on a visible schedule. Twist: every few seconds a
# new set of stall blocks is telegraphed as ghost outlines with a countdown
# ring, then the stalls land and block those cells while the old ones pack
# away. Every fourth phase is a "market break" with all alleys open.
# Collect the whole shopping list, then reach the exit before the market
# closes. Stall sets are validated so a route to every item and the exit
# always exists. Distinct from Hedge Maze Escape (#27, regrowing hedges)
# and Cave Crystal Maze (#53, shrinking lantern): here the maze itself
# rearranges on a clock you can read and plan around.
extends "res://scripts/core.gd"

const DIRS: Array = [Vector2i(0, -1), Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0)]
const BITS: Array = [1, 2, 4, 8]  # N E S W
const ITEM_NAMES: Array = ["Apples", "Bread", "Fish", "Flowers", "Cheese", "Honey"]
const ITEM_COLS: Array = [Color(0.92, 0.30, 0.28), Color(0.94, 0.72, 0.38),
	Color(0.45, 0.75, 0.95), Color(0.96, 0.55, 0.78), Color(0.98, 0.82, 0.30),
	Color(0.98, 0.62, 0.16)]

var cols: int = 8
var rows: int = 11
var walls: Array = []            # walls[y][x] int bitmask of walled sides
var start_cell := Vector2i(0, 10)
var exit_cell := Vector2i(7, 0)
var player_cell := Vector2i(0, 10)
var target_cell := Vector2i(0, 10)
var player_pos := Vector2.ZERO
var moving: bool = false
var move_dir := Vector2i.ZERO
var queued_dir := Vector2i.ZERO
var face_dir := Vector2i(0, -1)
var visited: Dictionary = {}
var items: Dictionary = {}       # Vector2i -> item index (shopping list)
var items_total: int = 0
var items_got: int = 0
var stalls: Dictionary = {}      # Vector2i -> true (landed, blocking)
var ghosts: Dictionary = {}      # Vector2i -> true (telegraphed, landing soon)
var phase: int = 0               # schedule phase counter
var phase_t: float = 0.0         # seconds left in this phase
var phase_len: float = 4.0
var telegraph: float = 1.4       # ghost warning before stalls land
var ghost_on: bool = false
var time_left: float = 90.0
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
		"title": "Market Alley Maze",
		"subtitle": "Stalls move on a schedule. Plan your route!",
		"howto": "Swipe, tap a direction, or use the arrow pad to weave through the market alleys. Collect every item on your shopping list, then reach the EXIT arch before the market closes.\n\nStalls move on a schedule. Ghost outlines with a countdown ring show where they will land — when it empties, those alleys block. Do not be standing where a stall lands, or you will be shoved aside and lose time. Every fourth phase is a market break: all stalls pack away and every alley opens.\n\nLater levels: bigger markets, longer lists, faster stalls.",
		"hint": "Watch the ghost stalls — plan ahead!",
		"motif": "alleymaze",
		"has_levels": true,
		"bg_top": Color(0.20, 0.09, 0.18), "bg_bot": Color(0.11, 0.06, 0.14),
		"accent": Color(1.0, 0.70, 0.28), "accent2": Color(0.18, 0.77, 0.71),
		"panel": Color(0.16, 0.08, 0.16, 0.94),
	}

func _layout() -> void:
	cell_px = minf((W() - 36.0) / float(cols), 652.0 / float(rows))
	origin = Vector2((W() - cell_px * float(cols)) / 2.0, 142.0)

func _board_bottom() -> float:
	return origin.y + cell_px * float(rows) + 12.0

func _center(p: Vector2i) -> Vector2:
	return origin + Vector2((float(p.x) + 0.5) * cell_px, (float(p.y) + 0.5) * cell_px)

func _pos_px(p: Vector2) -> Vector2:
	return origin + Vector2((p.x + 0.5) * cell_px, (p.y + 0.5) * cell_px)

func _in_bounds(p: Vector2i) -> bool:
	return p.x >= 0 and p.y >= 0 and p.x < cols and p.y < rows

func _open(p: Vector2i, dir_idx: int, blocked: Dictionary) -> bool:
	var n: Vector2i = p + (DIRS[dir_idx] as Vector2i)
	if not _in_bounds(n) or blocked.has(n):
		return false
	return (int(walls[p.y][p.x]) & int(BITS[dir_idx])) == 0

# BFS path avoiding `blocked` cells. Empty = unreachable.
func _path(from: Vector2i, to: Vector2i, blocked: Dictionary) -> Array:
	if from == to:
		return [from]
	if blocked.has(to):
		return []
	var prev: Dictionary = {from: from}
	var queue: Array = [from]
	var head: int = 0
	while head < queue.size():
		var cur: Vector2i = queue[head]
		head += 1
		if cur == to:
			break
		for di in 4:
			if not _open(cur, di, blocked):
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

func _all_reachable(blocked: Dictionary) -> bool:
	# A route from the player to the exit and every remaining item must
	# exist under this stall set — the maze is never sealed.
	if _path(player_cell, exit_cell, blocked).is_empty():
		return false
	for p in items.keys():
		var cell_p: Vector2i = p
		if _path(player_cell, cell_p, blocked).is_empty():
			return false
	return true

func reset_game() -> void:
	cols = mini(7 + level, 10)
	rows = mini(10 + level, 14)
	phase_len = maxf(2.4, 4.4 - float(level) * 0.28)
	telegraph = clampf(phase_len * 0.36, 0.9, 1.5)
	time_left = 78.0 + float(level) * 7.0
	_layout()
	# --- recursive backtracker maze + knocked-through loops ---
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
	var loops: int = mini(3 + level, 8)
	var guard: int = 0
	while loops > 0 and guard < 240:
		guard += 1
		var p := Vector2i(rng.randi() % cols, rng.randi() % rows)
		var di3: int = rng.randi() % 4
		var q: Vector2i = p + (DIRS[di3] as Vector2i)
		if not _in_bounds(q) or (int(walls[p.y][p.x]) & int(BITS[di3])) == 0:
			continue
		walls[p.y][p.x] = int(walls[p.y][p.x]) & ~int(BITS[di3])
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
	items.clear()
	items_got = 0
	stalls.clear()
	ghosts.clear()
	phase = 0
	phase_t = phase_len
	ghost_on = false
	elapsed = 0.0
	msg = ""
	msg_t = 0.0
	bump_t = 0.0
	warn_t = 0.0
	popup_flip = false
	# --- shopping list: spread-out cells, far from start first ---
	var want: int = mini(3 + level, 6)
	var cands: Array = []
	for y in rows:
		for x in cols:
			var p2 := Vector2i(x, y)
			if p2 == start_cell or p2 == exit_cell:
				continue
			cands.append(p2)
	cands.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		return _path(start_cell, a, {}).size() > _path(start_cell, b, {}).size())
	var item_idx: int = 0
	for cand in cands:
		if items.size() >= want:
			break
		var cell_c: Vector2i = cand
		var too_close: bool = false
		for placed in items.keys():
			var placed_cell: Vector2i = placed
			if absi(placed_cell.x - cell_c.x) + absi(placed_cell.y - cell_c.y) < 4:
				too_close = true
		if not too_close:
			items[cell_c] = item_idx % ITEM_NAMES.size()
			item_idx += 1
	for cand2 in cands:
		if items.size() >= want:
			break
		var cell_c2: Vector2i = cand2
		if not items.has(cell_c2):
			items[cell_c2] = item_idx % ITEM_NAMES.size()
			item_idx += 1
	items_total = items.size()
	_roll_stalls(true)

# Choose the next stall set. Validated so exit + items stay reachable;
# never on start/exit/item cells or the player's current cell.
func _roll_stalls(land_now: bool) -> void:
	var next_set: Dictionary = {}
	if phase % 4 != 3:  # every 4th phase = market break, all open
		var want: int = mini(3 + level, 9)
		var tries: int = 0
		while next_set.size() < want and tries < 160:
			tries += 1
			var p := Vector2i(rng.randi() % cols, rng.randi() % rows)
			if p == start_cell or p == exit_cell or p == player_cell:
				continue
			if items.has(p) or next_set.has(p):
				continue
			var trial: Dictionary = next_set.duplicate()
			trial[p] = true
			if _all_reachable(trial):
				next_set = trial
	if land_now:
		stalls = next_set
		ghosts.clear()
		ghost_on = false
	else:
		ghosts = next_set
		ghost_on = true

func _land_stalls() -> void:
	# The telegraphed stalls land; the old set packs away.
	for p in stalls.keys():
		burst(_center(p), Color(0.85, 0.75, 0.60), 6, 130.0)
	stalls = ghosts.duplicate()
	ghosts.clear()
	ghost_on = false
	for p in stalls.keys():
		burst(_center(p), accent(), 8, 150.0)
	sfx("bounce", 0.8)
	if phase % 4 == 3:
		_show_msg("Market break — every alley open!")
		sfx("success", 1.15)
	# Standing (or walking) where a stall lands: shoved to nearest open
	# cell, lose 2 seconds. The ghost + countdown gave fair warning.
	var hit_cell: Vector2i = target_cell if moving else player_cell
	if stalls.has(hit_cell) or stalls.has(player_cell):
		var safe: Vector2i = _nearest_open(player_cell)
		player_cell = safe
		target_cell = safe
		player_pos = Vector2(safe)
		moving = false
		queued_dir = Vector2i.ZERO
		time_left = maxf(0.0, time_left - 2.0)
		do_shake(7.0)
		buzz(60)
		sfx("hit", 0.8)
		_popup_below("Shoved! -2s", Color(1.0, 0.55, 0.45))
		_show_msg("A stall set up on you!")
		burst(_center(safe), Color(1.0, 0.55, 0.45), 18, 240.0)

func _nearest_open(from: Vector2i) -> Vector2i:
	var seen2: Dictionary = {from: true}
	var queue: Array = [from]
	var head: int = 0
	while head < queue.size():
		var cur: Vector2i = queue[head]
		head += 1
		if not stalls.has(cur):
			return cur
		for di in 4:
			var n: Vector2i = cur + (DIRS[di] as Vector2i)
			if _in_bounds(n) and not seen2.has(n):
				seen2[n] = true
				queue.append(n)
	return start_cell

func _popup_below(text: String, col: Color) -> void:
	popup_flip = not popup_flip
	var px: float = W() / 2.0 + (185.0 if popup_flip else -185.0)
	popup(Vector2(px, _board_bottom() + 196.0), text, col)

func _show_msg(t: String) -> void:
	msg = t
	msg_t = 2.4

func _queue_dir(d: Vector2i) -> void:
	queued_dir = d
	if not moving and d != Vector2i.ZERO:
		_try_step(d)

func _try_step(d: Vector2i) -> bool:
	var di: int = DIRS.find(d)
	if di < 0 or moving:
		return false
	if not _open(player_cell, di, stalls):
		bump_t = 0.22
		sfx("tap", 0.55)
		queued_dir = Vector2i.ZERO
		return false
	target_cell = player_cell + d
	move_dir = d
	face_dir = d
	moving = true
	sfx("tap", 1.35)
	return true

func _arrive() -> void:
	player_cell = target_cell
	player_pos = Vector2(player_cell)
	moving = false
	if not visited.has(player_cell):
		visited[player_cell] = true
		add_score(3)
	if items.has(player_cell):
		var idx: int = int(items[player_cell])
		items.erase(player_cell)
		items_got += 1
		add_score(150)
		_popup_below("+150 %s!" % str(ITEM_NAMES[idx]), ITEM_COLS[idx])
		burst(_center(player_cell), ITEM_COLS[idx], 24, 300.0)
		burst(_center(player_cell), accent(), 12, 200.0)
		sfx("collect", 1.15)
		buzz(30)
		if items.is_empty():
			_show_msg("List done — head for the EXIT!")
			sfx("success", 1.0)
		else:
			_show_msg("%s in the basket. %d to go." % [str(ITEM_NAMES[idx]), items.size()])
	if player_cell == exit_cell and items.is_empty():
		queued_dir = Vector2i.ZERO
		var bonus: int = 300 + int(time_left) * 5
		add_score(bonus)
		_popup_below("+%d  time bonus" % bonus, accent())
		burst(_center(exit_cell), accent(), 36, 380.0)
		burst(_center(exit_cell), accent2(), 22, 280.0)
		game_over(true, "Shopping done with %ds to spare, in %ds." % [
			int(time_left), int(elapsed)])
		return
	elif player_cell == exit_cell:
		_show_msg("Exit locked — finish the list first!")
	if queued_dir != Vector2i.ZERO:
		if not _try_step(queued_dir):
			queued_dir = Vector2i.ZERO

func tick_game(delta: float) -> void:
	msg_t = maxf(0.0, msg_t - delta)
	bump_t = maxf(0.0, bump_t - delta)
	elapsed += delta
	time_left -= delta
	if time_left <= 10.0 and time_left > 0.0:
		warn_t -= delta
		if warn_t <= 0.0:
			warn_t = 1.0
			sfx("pop", 0.75)
	if time_left <= 0.0:
		time_left = 0.0
		queued_dir = Vector2i.ZERO
		game_over(false, "The market closed. Basket: %d/%d items." % [
			items_got, items_total])
		return
	# --- stall schedule: telegraph, then land ---
	phase_t -= delta
	if not ghost_on and phase_t <= telegraph:
		phase += 1
		_roll_stalls(false)
		if phase % 4 != 3 and not ghosts.is_empty():
			sfx("pop", 1.1)
	if phase_t <= 0.0:
		_land_stalls()
		phase_t += phase_len
	if moving:
		var speed: float = 6.6  # cells per second
		var dest := Vector2(target_cell)
		var d: Vector2 = dest - player_pos
		var step: float = speed * delta
		if d.length() <= step:
			_arrive()
		else:
			player_pos += d.normalized() * step

func _dpad_rects() -> Dictionary:
	var cx: float = W() / 2.0
	var cy: float = H() - 196.0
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
	var rel: Vector2 = pos - _pos_px(player_pos)
	if rel.length() < cell_px * 0.85:
		queued_dir = Vector2i.ZERO
		sfx("tap", 0.8)
		return
	if pos.y < _board_bottom() + 16.0:
		if absf(rel.x) > absf(rel.y):
			_queue_dir(Vector2i(1 if rel.x > 0.0 else -1, 0))
		else:
			_queue_dir(Vector2i(0, 1 if rel.y > 0.0 else -1))

func drag(_pos: Vector2, rel: Vector2) -> void:
	swipe_acc += rel
	if swipe_acc.length() < 34.0:
		return
	if absf(swipe_acc.x) > absf(swipe_acc.y):
		_queue_dir(Vector2i(1 if swipe_acc.x > 0.0 else -1, 0))
	else:
		_queue_dir(Vector2i(0, 1 if swipe_acc.y > 0.0 else -1))
	swipe_acc = Vector2.ZERO

func hud_text() -> String:
	return "Lv%d ▣%d/%d %ds" % [level, items_got, items_total, int(ceil(time_left))]

# ---------------------------------------------------------------- drawing
func _hash2(x: int, y: int, k: int) -> float:
	var v: int = (x * 374761393 + y * 668265263 + k * 1442695041) & 0x7fffffff
	return float(v % 1000) / 1000.0

func _draw_item(c: Control, center: Vector2, s: float, idx: int) -> void:
	var col: Color = ITEM_COLS[idx % ITEM_COLS.size()]
	var bob: float = sin(time_alive * 3.4 + center.x * 0.05) * 3.0
	var p: Vector2 = center + Vector2(0, bob)
	c.draw_circle(p, s * 0.46, Color(col, 0.22))
	match idx % 6:
		0:  # apples
			c.draw_circle(p + Vector2(-s * 0.14, s * 0.08), s * 0.26, col)
			c.draw_circle(p + Vector2(s * 0.16, s * 0.10), s * 0.24, col.darkened(0.12))
			c.draw_line(p + Vector2(-s * 0.14, -s * 0.14), p + Vector2(-s * 0.10, -s * 0.30),
				Color(0.40, 0.26, 0.14), 4.0, true)
			c.draw_circle(p + Vector2(s * 0.02, -s * 0.26), s * 0.12, Color(0.35, 0.75, 0.35))
			c.draw_circle(p + Vector2(-s * 0.22, -s * 0.02), s * 0.07, Color(1, 1, 1, 0.8))
		1:  # bread loaf
			rrect(c, Rect2(p + Vector2(-s * 0.38, -s * 0.16), Vector2(s * 0.76, s * 0.44)),
				int(s * 0.20), col, Color(0.62, 0.42, 0.18), 3)
			for k in 3:
				var sx: float = p.x + (float(k) - 1.0) * s * 0.20
				c.draw_line(Vector2(sx - s * 0.06, p.y - s * 0.10),
					Vector2(sx + s * 0.06, p.y + s * 0.02), Color(0.98, 0.88, 0.64), 4.0, true)
		2:  # fish
			c.draw_polygon(PackedVector2Array([p + Vector2(-s * 0.40, 0),
				p + Vector2(-s * 0.05, -s * 0.26), p + Vector2(s * 0.28, -s * 0.10),
				p + Vector2(s * 0.28, s * 0.10), p + Vector2(-s * 0.05, s * 0.26)]),
				PackedColorArray([col]))
			c.draw_polygon(PackedVector2Array([p + Vector2(s * 0.28, 0),
				p + Vector2(s * 0.46, -s * 0.24), p + Vector2(s * 0.46, s * 0.24)]),
				PackedColorArray([col.darkened(0.18)]))
			c.draw_circle(p + Vector2(-s * 0.22, -s * 0.05), s * 0.055, Color(0.10, 0.14, 0.24))
		3:  # flowers
			for k in 5:
				var a: float = float(k) * TAU / 5.0 - PI / 2.0
				c.draw_circle(p + Vector2(cos(a), sin(a)) * s * 0.20, s * 0.16, col)
			c.draw_circle(p, s * 0.13, Color(1.0, 0.86, 0.35))
			c.draw_line(p + Vector2(0, s * 0.14), p + Vector2(0, s * 0.42),
				Color(0.30, 0.68, 0.32), 5.0, true)
		4:  # cheese wedge
			c.draw_polygon(PackedVector2Array([p + Vector2(-s * 0.40, s * 0.26),
				p + Vector2(s * 0.40, s * 0.26), p + Vector2(s * 0.40, -s * 0.30)]),
				PackedColorArray([col]))
			c.draw_circle(p + Vector2(s * 0.16, s * 0.08), s * 0.09, col.darkened(0.22))
			c.draw_circle(p + Vector2(-s * 0.10, s * 0.16), s * 0.06, col.darkened(0.22))
			c.draw_circle(p + Vector2(s * 0.28, -s * 0.12), s * 0.06, col.darkened(0.22))
		5:  # honey jar
			rrect(c, Rect2(p + Vector2(-s * 0.26, -s * 0.24), Vector2(s * 0.52, s * 0.58)),
				int(s * 0.14), col, Color(0.62, 0.38, 0.10), 3)
			rrect(c, Rect2(p + Vector2(-s * 0.30, -s * 0.38), Vector2(s * 0.60, s * 0.16)),
				int(s * 0.07), Color(0.55, 0.34, 0.16))
			c.draw_circle(p + Vector2(-s * 0.10, -s * 0.02), s * 0.07, Color(1, 1, 1, 0.75))

func _draw_stall(c: Control, center: Vector2, s: float, seed_xy: Vector2i, ghost: bool) -> void:
	# Striped canopy stall with crates. Ghost = translucent outline + ring.
	var cols_awning: Array = [Color(0.86, 0.32, 0.28), Color(0.96, 0.90, 0.76)] \
		if (seed_xy.x + seed_xy.y) % 2 == 0 else \
		[Color(0.16, 0.62, 0.60), Color(0.96, 0.90, 0.76)]
	var alpha: float = 0.38 if ghost else 1.0
	var w2: float = s * 0.46
	# counter + crates
	var counter := Rect2(center + Vector2(-w2, s * 0.02), Vector2(w2 * 2.0, s * 0.40))
	rrect(c, counter, 7, Color(0.52, 0.36, 0.20, alpha), Color(0.34, 0.22, 0.12, alpha), 2)
	for k in 3:
		var gx: float = center.x + (float(k) - 1.0) * s * 0.26
		var gcol: Color = ITEM_COLS[(seed_xy.x * 3 + seed_xy.y + k) % ITEM_COLS.size()]
		c.draw_circle(Vector2(gx, center.y - s * 0.02), s * 0.11, Color(gcol, alpha))
		c.draw_circle(Vector2(gx - s * 0.04, center.y - s * 0.06), s * 0.04,
			Color(1, 1, 1, 0.7 * alpha))
	# posts
	for sx in [-1.0, 1.0]:
		c.draw_line(center + Vector2(sx * w2 * 0.92, s * 0.42),
			center + Vector2(sx * w2 * 0.92, -s * 0.30), Color(0.40, 0.27, 0.15, alpha), 5.0, true)
	# striped canopy
	var stripes: int = 5
	for k in stripes:
		var t0: float = float(k) / float(stripes)
		var t1: float = float(k + 1) / float(stripes)
		var acol: Color = cols_awning[k % 2]
		c.draw_polygon(PackedVector2Array([
			center + Vector2(lerpf(-w2 - s * 0.06, w2 + s * 0.06, t0), -s * 0.30),
			center + Vector2(lerpf(-w2 - s * 0.06, w2 + s * 0.06, t1), -s * 0.30),
			center + Vector2(lerpf(-w2 * 0.72, w2 * 0.72, t1), -s * 0.52),
			center + Vector2(lerpf(-w2 * 0.72, w2 * 0.72, t0), -s * 0.52)]),
			PackedColorArray([Color(acol, alpha)]))
	# scalloped valance
	for k in 5:
		var vx: float = center.x + lerpf(-w2, w2, (float(k) + 0.5) / 5.0)
		var vcol: Color = cols_awning[k % 2]
		c.draw_circle(Vector2(vx, center.y - s * 0.28), s * 0.085, Color(vcol, alpha))
	if ghost:
		# countdown ring: empties as the stall lands
		var frac: float = clampf(phase_t / telegraph, 0.0, 1.0)
		c.draw_arc(center, s * 0.56, 0, TAU, 36, Color(1, 1, 1, 0.30), 5.0, true)
		c.draw_arc(center, s * 0.56, -PI / 2.0, -PI / 2.0 + TAU * frac, 36,
			Color(1.0, 0.45, 0.35), 6.0, true)
		var pulse: float = 0.75 + 0.25 * sin(time_alive * 10.0)
		dtext(c, "!", center + Vector2(0, -s * 0.72), int(s * 0.42),
			Color(1.0, 0.55, 0.40, pulse))

func _draw_shopper(c: Control, center: Vector2, s: float) -> void:
	var bob: float = sin(time_alive * (11.0 if moving else 2.8)) * (2.4 if moving else 1.1)
	var p: Vector2 = center + Vector2(0, bob)
	if bump_t > 0.0:
		p += Vector2(face_dir) * (bump_t * 14.0)
	c.draw_circle(center + Vector2(0, s * 0.44), s * 0.34, Color(0, 0, 0, 0.28))
	var step: float = sin(time_alive * 13.0) * s * 0.09 if moving else 0.0
	c.draw_circle(p + Vector2(-s * 0.15, s * 0.44 + step), s * 0.12, Color(0.30, 0.20, 0.32))
	c.draw_circle(p + Vector2(s * 0.15, s * 0.44 - step), s * 0.12, Color(0.30, 0.20, 0.32))
	rrect(c, Rect2(p + Vector2(-s * 0.27, s * 0.06), Vector2(s * 0.54, s * 0.38)), 11,
		Color(0.24, 0.42, 0.66))
	rrect(c, Rect2(p + Vector2(-s * 0.34, -s * 0.28), Vector2(s * 0.68, s * 0.40)), 13,
		Color(0.18, 0.68, 0.62))
	c.draw_circle(p + Vector2(-s * 0.40, s * 0.02 - step), s * 0.11, Color(0.98, 0.80, 0.64))
	c.draw_circle(p + Vector2(0, -s * 0.46), s * 0.26, Color(0.98, 0.80, 0.64))
	var look := Vector2(face_dir) * s * 0.05
	c.draw_circle(p + Vector2(-s * 0.09, -s * 0.46) + look, 3.2, Color(0.14, 0.10, 0.08))
	c.draw_circle(p + Vector2(s * 0.09, -s * 0.46) + look, 3.2, Color(0.14, 0.10, 0.08))
	c.draw_arc(p + Vector2(0, -s * 0.38) + look, s * 0.09, 0.15 * PI, 0.85 * PI, 12,
		Color(0.55, 0.30, 0.20), 3.0, true)
	# sun hat
	c.draw_arc(p + Vector2(0, -s * 0.56), s * 0.27, PI, TAU, 24, Color(0.98, 0.82, 0.42), s * 0.17, true)
	rrect(c, Rect2(p + Vector2(-s * 0.40, -s * 0.62), Vector2(s * 0.80, s * 0.10)), 5,
		Color(0.94, 0.74, 0.34))
	# shopping basket in the right hand, fills with coloured goods
	var bp: Vector2 = p + Vector2(s * 0.48, s * 0.16 + step)
	c.draw_line(p + Vector2(s * 0.34, -s * 0.04), bp + Vector2(-s * 0.10, -s * 0.16),
		Color(0.98, 0.80, 0.64), 7.0, true)
	c.draw_arc(bp + Vector2(0, -s * 0.10), s * 0.20, PI, TAU, 18, Color(0.55, 0.38, 0.20), 4.0, true)
	c.draw_polygon(PackedVector2Array([bp + Vector2(-s * 0.24, -s * 0.10),
		bp + Vector2(s * 0.24, -s * 0.10), bp + Vector2(s * 0.17, s * 0.20),
		bp + Vector2(-s * 0.17, s * 0.20)]), PackedColorArray([Color(0.72, 0.52, 0.30)]))
	for k in mini(items_got, 4):
		var gcol: Color = ITEM_COLS[k % ITEM_COLS.size()]
		c.draw_circle(bp + Vector2((float(k) - 1.5) * s * 0.11, -s * 0.13), s * 0.075, gcol)

func _draw_shop_edge(c: Control, a: Vector2, b: Vector2, sx: int, sy: int) -> void:
	# Permanent shopfront walls: warm masonry with a lit window strip.
	var thick: float = cell_px * 0.34
	c.draw_line(a, b, Color(0.30, 0.16, 0.22), thick, true)
	c.draw_line(a, b, Color(0.45, 0.25, 0.30), thick * 0.68, true)
	c.draw_circle(a, thick * 0.5, Color(0.38, 0.20, 0.26))
	c.draw_circle(b, thick * 0.5, Color(0.38, 0.20, 0.26))
	for i in 3:
		var t: float = (float(i) + 0.5) / 3.0
		var p: Vector2 = a.lerp(b, t)
		if _hash2(sx, sy, i + 7) < 0.55:
			c.draw_circle(p, cell_px * 0.055, Color(1.0, 0.84, 0.45, 0.95))
		else:
			c.draw_circle(p, cell_px * 0.045, Color(0.62, 0.38, 0.42))

func draw_game(c: Control) -> void:
	_layout()
	var board := Rect2(origin - Vector2(12, 12),
		Vector2(cell_px * float(cols) + 24.0, cell_px * float(rows) + 24.0))
	rrect(c, board.grow(6.0), 26, Color(0.24, 0.13, 0.20), Color(1, 1, 1, 0.22), 2)
	# cobbled alley floor
	for y in rows:
		for x in cols:
			var p := Vector2i(x, y)
			var rect := Rect2(origin + Vector2(float(x) * cell_px, float(y) * cell_px),
				Vector2(cell_px, cell_px))
			var floor_col: Color = Color(0.62, 0.48, 0.40) if (x + y) % 2 == 0 \
				else Color(0.57, 0.43, 0.36)
			if visited.has(p):
				floor_col = floor_col.lightened(0.08)
			c.draw_rect(rect, floor_col)
			var sp: Vector2 = rect.position + Vector2(_hash2(x, y, 40), _hash2(x, y, 50)) * cell_px
			c.draw_circle(sp, 3.0, Color(0.45, 0.33, 0.28, 0.7))
			if p == start_cell:
				rrect(c, Rect2(_center(p) + Vector2(-cell_px * 0.40, cell_px * 0.10),
					Vector2(cell_px * 0.80, 20)), 9, Color(0, 0, 0, 0.65))
				dtext(c, "START", _center(p) + Vector2(0, cell_px * 0.10 + 10.0), 15,
					Color(1, 1, 1, 0.95))
	# exit arch: locked until the list is done
	var ec: Vector2 = _center(exit_cell)
	var unlocked: bool = items.is_empty()
	var glow_col: Color = Color(0.45, 1.0, 0.62) if unlocked else Color(1.0, 0.70, 0.28)
	c.draw_circle(ec, cell_px * 0.47,
		Color(glow_col, 0.30 + 0.14 * sin(time_alive * 4.0)) if unlocked
		else Color(glow_col, 0.16))
	for sx in [-1.0, 1.0]:
		rrect(c, Rect2(ec + Vector2(sx * cell_px * 0.34 - 6.0, -cell_px * 0.42),
			Vector2(12, cell_px * 0.84)), 5, Color(0.48, 0.28, 0.32), Color(0.30, 0.16, 0.22), 2)
	c.draw_arc(ec + Vector2(0, -cell_px * 0.08), cell_px * 0.36, PI, TAU, 24, glow_col, 8.0, true)
	if unlocked:
		c.draw_polygon(star_points(ec + Vector2(0, -cell_px * 0.05), cell_px * 0.20,
			cell_px * 0.09), PackedColorArray([Color(1.0, 0.92, 0.55)]))
	else:
		dtext(c, "▣%d" % items.size(), ec + Vector2(0, -cell_px * 0.05), 24,
			Color(1, 1, 1, 0.95))
	rrect(c, Rect2(ec + Vector2(-cell_px * 0.42, cell_px * 0.18),
		Vector2(cell_px * 0.84, 24)), 11, Color(0, 0, 0, 0.68))
	dtext(c, "EXIT", ec + Vector2(0, cell_px * 0.18 + 12.0), 19, glow_col)
	# shopfront walls (N and W edges per cell, plus outer S/E border)
	for y in rows:
		for x in cols:
			var mask: int = int(walls[y][x])
			var tl: Vector2 = origin + Vector2(float(x) * cell_px, float(y) * cell_px)
			if (mask & 1) != 0:
				_draw_shop_edge(c, tl, tl + Vector2(cell_px, 0), x, y)
			if (mask & 8) != 0:
				_draw_shop_edge(c, tl, tl + Vector2(0, cell_px), x + 40, y)
			if y == rows - 1 and (mask & 4) != 0:
				_draw_shop_edge(c, tl + Vector2(0, cell_px), tl + Vector2(cell_px, cell_px), x, y + 40)
			if x == cols - 1 and (mask & 2) != 0:
				_draw_shop_edge(c, tl + Vector2(cell_px, 0), tl + Vector2(cell_px, cell_px), x + 80, y)
	# ghost stalls under landed stalls and items, shopper on top
	for p in ghosts.keys():
		_draw_stall(c, _center(p), cell_px * 0.96, p, true)
	for p in stalls.keys():
		_draw_stall(c, _center(p), cell_px * 0.96, p, false)
	for p in items.keys():
		_draw_item(c, _center(p), cell_px * 0.92, int(items[p]))
	_draw_shopper(c, _pos_px(player_pos), cell_px * 0.92)
	# START/EXIT labels last, wider than one cell and clamped inside the
	# board, so walls/items cannot overdraw them (Pass 9 fresh-eyes)
	var sc: Vector2 = _center(start_cell)
	var sx2: float = clampf(sc.x, origin.x + 48.0, origin.x + cell_px * float(cols) - 48.0)
	rrect(c, Rect2(Vector2(sx2 - 46.0, sc.y + cell_px * 0.08), Vector2(92, 26)), 12, Color(0, 0, 0, 0.72))
	dtext(c, "START", Vector2(sx2, sc.y + cell_px * 0.08 + 13.0), 20, Color(1, 1, 1, 0.97))
	var ex2: float = clampf(ec.x, origin.x + 42.0, origin.x + cell_px * float(cols) - 42.0)
	rrect(c, Rect2(Vector2(ex2 - 40.0, ec.y + cell_px * 0.16), Vector2(80, 28)), 13, Color(0, 0, 0, 0.72))
	dtext(c, "EXIT", Vector2(ex2, ec.y + cell_px * 0.16 + 14.0), 22, glow_col)
	# --- status strip: closing-time bar, shopping list chips, schedule ---
	var strip_y: float = _board_bottom() + 14.0
	var total_time: float = 78.0 + float(level) * 7.0
	var bar := Rect2(W() / 2.0 - 240.0, strip_y, 480.0, 30.0)
	rrect(c, bar, 15, Color(0.10, 0.05, 0.12, 0.92), Color(1, 1, 1, 0.35), 2)
	var frac: float = clampf(time_left / total_time, 0.0, 1.0)
	if frac > 0.02:
		rrect(c, Rect2(bar.position + Vector2(3, 3),
			Vector2((bar.size.x - 6.0) * frac, bar.size.y - 6.0)), 12,
			Color(1.0, 0.70, 0.28) if time_left > 10.0 else Color(1.0, 0.42, 0.32))
	rrect(c, Rect2(bar.get_center() - Vector2(150, 13), Vector2(300, 26)),
		13, Color(0.99, 0.95, 0.86, 0.94))
	dtext(c, "◷ %ds to closing" % int(ceil(time_left)), bar.get_center(), 26,
		Color(0.20, 0.10, 0.04))
	# list chips: one per list slot, ticked as collected
	var chip_y: float = strip_y + 62.0
	var chip_w: float = 104.0
	var chip_x0: float = W() / 2.0 - chip_w * float(items_total) / 2.0
	# remaining item indices in a stable order for the chips
	var remaining: Array = []
	for p in items.keys():
		remaining.append(int(items[p]))
	remaining.sort()
	for k in items_total:
		var chip := Rect2(chip_x0 + float(k) * chip_w + 4.0, chip_y - 21.0, chip_w - 8.0, 42.0)
		var done: bool = k < items_got
		rrect(c, chip, 20, Color(0.16, 0.55, 0.34, 0.95) if done
			else Color(0.14, 0.07, 0.16, 0.92), Color(1, 1, 1, 0.40), 2)
		if done:
			dtext(c, "✓ done", chip.get_center(), 23, Color(1, 1, 1, 0.95))
		else:
			var ridx: int = int(remaining[k - items_got]) \
				if k - items_got < remaining.size() else 0
			_draw_item(c, chip.position + Vector2(20, 21), 30.0, ridx)
			dtext(c, str(ITEM_NAMES[ridx]), chip.get_center() + Vector2(19, 0), 19,
				Color(1, 1, 1, 0.95))
	# schedule line / message
	var sched: String
	if ghost_on and phase % 4 == 3:
		sched = "Stalls packing away in %ds…" % int(ceil(phase_t))
	elif ghost_on:
		sched = "⚠ Stalls land in %ds — clear the ghosts!" % int(ceil(phase_t))
	elif stalls.is_empty():
		sched = "Market break — every alley open!"
	else:
		sched = "Stalls move in %ds" % int(ceil(phase_t))
	if msg_t > 0.0 and msg != "":
		dtext(c, msg, Vector2(W() / 2.0, strip_y + 116.0), 27, accent())
	else:
		dtext(c, sched, Vector2(W() / 2.0, strip_y + 116.0), 27,
			Color(1.0, 0.62, 0.45) if ghost_on else Color(1, 1, 1, 0.85))
	# D-pad
	var pad: Dictionary = _dpad_rects()
	var arrows: Dictionary = {Vector2i(0, -1): "▲", Vector2i(0, 1): "▼",
		Vector2i(-1, 0): "◀", Vector2i(1, 0): "▶"}
	for d in pad.keys():
		var rect2: Rect2 = pad[d]
		var active: bool = queued_dir == d or (moving and move_dir == d)
		rrect(c, rect2, 22, accent().darkened(0.15) if active
			else Color(0.16, 0.08, 0.18, 0.94), Color(1, 1, 1, 0.55), 2)
		dtext(c, str(arrows[d]), rect2.get_center(), 36,
			Color(0.20, 0.10, 0.04) if active else Color(1, 1, 1, 0.95))

func draw_menu_art(c: Control) -> void:
	var center := Vector2(W() * 0.5, H() * 0.365)
	c.draw_circle(center, 118.0, Color(accent(), 0.16))
	c.draw_circle(center, 92.0, Color(accent2(), 0.20))
	c.draw_arc(center, 118.0, 0, TAU, 48, Color(1, 1, 1, 0.35), 3.0, true)
	# alley bend between two stalls, shopper with basket, exit star
	_draw_stall(c, center + Vector2(-86, 30), 104.0, Vector2i(1, 0), false)
	_draw_stall(c, center + Vector2(88, 34), 96.0, Vector2i(0, 1), false)
	_draw_shopper(c, center + Vector2(0, 44), 84.0)
	_draw_item(c, center + Vector2(-40, -72), 52.0, 0)
	_draw_item(c, center + Vector2(48, -80), 52.0, 3)
	c.draw_polygon(star_points(center + Vector2(0, -104), 20.0, 9.0),
		PackedColorArray([accent()]))

func selftest_step(_i: int) -> void:
	# Bot: BFS respecting the stall schedule — landed stalls always block,
	# ghost stalls block too (it plans around where stalls will land),
	# falling back to ignoring ghosts only if no route exists at all.
	# Heads for the nearest list item, then the exit.
	var anchor: Vector2i = target_cell if moving else player_cell
	var blocked: Dictionary = stalls.duplicate()
	# Ghost cells are crossable while the countdown is comfortable, but
	# treated as blocked once landing is near — the bot reads the schedule.
	if phase_t < 1.0:
		for p in ghosts.keys():
			blocked[p] = true
	blocked.erase(anchor)
	var goal: Vector2i = exit_cell
	var best_len: int = 99999
	for p in items.keys():
		var cell_p: Vector2i = p
		var plen: int = _path(anchor, cell_p, blocked).size()
		if plen > 0 and plen < best_len:
			best_len = plen
			goal = cell_p
	var path: Array = _path(anchor, goal, blocked)
	if path.size() < 2:
		# ghosts seal the only route: use landed stalls only, but never
		# step onto a ghost that lands within half a second
		path = _path(anchor, goal, stalls)
		if path.size() >= 2 and ghosts.has(path[1]) and phase_t < 0.55:
			queued_dir = Vector2i.ZERO
			return
	if path.size() < 2:
		queued_dir = Vector2i.ZERO
		return
	var next_cell: Vector2i = path[1]
	var d: Vector2i = next_cell - anchor
	if moving:
		queued_dir = d
	else:
		_queue_dir(d)
