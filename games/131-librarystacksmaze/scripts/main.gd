# Library Stacks Maze — rolling-cart maze. Twist: book carts roll up
# and down the aisles as timed moving walls, each on a telegraphed
# patrol track (dotted line + arrow showing where it rolls next).
# A cart will never seal the library: before every roll it checks
# that a route to your current objective still exists, and pauses
# at the junction (bell ding) if its next cell would cut you off.
# Find the glowing exit book first — only then does the reading-room
# door unlock — and get through it before closing time. Gold
# bookmarks are optional detours. Distinct from Hedge Maze Escape
# (#27, regrowing hedges), Cave Crystal Maze (#53, shrinking
# lantern), Market Alley Maze (#79, stalls on a schedule) and Ice
# Maze Skater (#105, slide physics): here the walls themselves roll
# on tracks you can read, and the objective is a two-stage fetch.
extends "res://scripts/core.gd"

const DIRS: Array = [Vector2i(0, -1), Vector2i(1, 0), Vector2i(0, 1),
	Vector2i(-1, 0)]
const BOOK_COLS: Array = [
	Color(0.78, 0.30, 0.26), Color(0.24, 0.48, 0.72),
	Color(0.30, 0.62, 0.38), Color(0.88, 0.62, 0.22),
	Color(0.55, 0.36, 0.68), Color(0.82, 0.48, 0.30),
	Color(0.26, 0.62, 0.62), Color(0.72, 0.36, 0.50)]

var cols: int = 9
var rows: int = 13
var walls: Dictionary = {}        # Vector2i -> true (bookshelves)
var bookmarks: Dictionary = {}    # Vector2i -> true (optional pickups)
var visited: Dictionary = {}
var start_cell := Vector2i(1, 11)
var door_cell := Vector2i(7, 1)
var book_cell := Vector2i(1, 1)
var has_book: bool = false
var player_cell := Vector2i(1, 11)
var player_pos := Vector2(1, 11)  # float cell coords
var move_target := Vector2i(-1, -1)
var cur_dir := Vector2i(0, -1)
var want_dir := Vector2i.ZERO
var face_dir := Vector2i(0, -1)
var carts: Array = []             # cart dictionaries, see _make_carts
var time_left: float = 60.0
var total_time: float = 60.0
var elapsed: float = 0.0
var msg: String = ""
var msg_t: float = 0.0
var bump_t: float = 0.0
var block_msg_cd: float = 0.0
var popup_flip: bool = false
var cell_px: float = 64.0
var origin := Vector2.ZERO
var swipe_acc := Vector2.ZERO
var press_pos := Vector2.ZERO

func game_config() -> Dictionary:
	return {
		"title": "Library Stacks Maze",
		"subtitle": "Dodge the carts, find the exit book!",
		"howto": "Swipe (or tap a direction) to walk the aisles; tap yourself to stop. Book carts roll along their dotted tracks as moving walls — the arrow shows where each cart rolls next, and a cart pauses with a bell ding rather than sealing off your only route, so there is always a way through if you time it.\n\nFirst find the glowing EXIT BOOK hidden in the stacks: it unlocks the reading-room door. Then reach the door before closing time runs out. Gold bookmarks are worth a detour, and finishing with time to spare pays a bonus.\n\nLater levels have bigger stacks, more carts, and faster rolls.",
		"hint": "Swipe to walk — carts block aisles!",
		"motif": "librarystacks",
		"has_levels": true,
		"bg_top": Color(0.165, 0.102, 0.071),
		"bg_bot": Color(0.090, 0.059, 0.039),
		"accent": Color(1.0, 0.722, 0.302),
		"accent2": Color(0.498, 0.831, 0.757),
		"panel": Color(0.13, 0.08, 0.05, 0.94),
	}

func _layout() -> void:
	var top: float = 146.0
	cell_px = minf((W() - 36.0) / float(cols), 874.0 / float(rows))
	origin = Vector2((W() - cell_px * float(cols)) / 2.0, top)

func _board_bottom() -> float:
	return origin.y + cell_px * float(rows) + 10.0

func _center(p: Vector2i) -> Vector2:
	return origin + Vector2((float(p.x) + 0.5) * cell_px,
		(float(p.y) + 0.5) * cell_px)

func _pos_px(p: Vector2) -> Vector2:
	return origin + Vector2((p.x + 0.5) * cell_px, (p.y + 0.5) * cell_px)

func _in_bounds(p: Vector2i) -> bool:
	return p.x >= 0 and p.y >= 0 and p.x < cols and p.y < rows

func _open(p: Vector2i) -> bool:
	return _in_bounds(p) and not walls.has(p)

func _objective() -> Vector2i:
	return door_cell if has_book else book_cell

# BFS path (cells after `from`, ending at `to`) avoiding walls and the
# extra blocked set. Empty array if unreachable (or already there).
func _bfs_path(from: Vector2i, to: Vector2i, blocked: Dictionary) -> Array:
	if from == to:
		return []
	var prev: Dictionary = {from: from}
	var queue: Array = [from]
	var head: int = 0
	while head < queue.size():
		var cur: Vector2i = queue[head]
		head += 1
		for di in 4:
			var nxt: Vector2i = cur + DIRS[di]
			if prev.has(nxt) or not _open(nxt) or blocked.has(nxt):
				continue
			prev[nxt] = cur
			if nxt == to:
				var path: Array = []
				var k: Vector2i = to
				while k != from:
					path.push_front(k)
					k = prev[k]
				return path
			queue.append(nxt)
	return []

func _bfs_dist(from: Vector2i, blocked: Dictionary = {}) -> Dictionary:
	var dist: Dictionary = {from: 0}
	var queue: Array = [from]
	var head: int = 0
	while head < queue.size():
		var cur: Vector2i = queue[head]
		head += 1
		for di in 4:
			var nxt: Vector2i = cur + DIRS[di]
			if dist.has(nxt) or not _open(nxt) or blocked.has(nxt):
				continue
			dist[nxt] = int(dist[cur]) + 1
			queue.append(nxt)
	return dist

# Cells a cart currently denies the player: where it stands, plus
# where it is rolling into.
func _cart_blocked(except_idx: int = -1) -> Dictionary:
	var blocked: Dictionary = {}
	for i in carts.size():
		if i == except_idx:
			continue
		var ct: Dictionary = carts[i]
		blocked[ct["cell"]] = true
		if bool(ct["moving"]):
			blocked[ct["next"]] = true
	return blocked

func reset_game() -> void:
	if level <= 1:
		cols = 9
		rows = 13
	elif level <= 3:
		cols = 11
		rows = 15
	else:
		cols = 13
		rows = 17
	_layout()
	_gen_maze()
	start_cell = Vector2i(1, rows - 2)
	door_cell = Vector2i(cols - 2, 1)
	_place_book_and_bookmarks()
	_make_carts()
	var d1: Dictionary = _bfs_dist(start_cell, {door_cell: true})
	var d2: Dictionary = _bfs_dist(book_cell)
	var route: int = int(d1.get(book_cell, 20)) \
		+ int(d2.get(door_cell, 20))
	total_time = clampf(16.0 + float(route) * 1.0 - float(level) * 2.0,
		40.0, 95.0)
	time_left = total_time
	elapsed = 0.0
	has_book = false
	player_cell = start_cell
	player_pos = Vector2(start_cell)
	move_target = Vector2i(-1, -1)
	cur_dir = Vector2i(0, -1)
	want_dir = Vector2i.ZERO
	face_dir = Vector2i(0, -1)
	visited = {start_cell: true}
	msg = ""
	msg_t = 0.0
	bump_t = 0.0
	block_msg_cd = 0.0
	popup_flip = false
	swipe_acc = Vector2.ZERO
	_show_msg("Find the glowing exit book!")

func _gen_maze() -> void:
	walls.clear()
	for y in rows:
		for x in cols:
			walls[Vector2i(x, y)] = true
	# recursive-backtracker perfect maze over odd cells
	var stack: Array = [Vector2i(1, 1)]
	walls.erase(Vector2i(1, 1))
	while not stack.is_empty():
		var cur: Vector2i = stack[stack.size() - 1]
		var opts: Array = []
		for di in 4:
			var nxt: Vector2i = cur + DIRS[di] * 2
			if nxt.x >= 1 and nxt.y >= 1 and nxt.x < cols - 1 \
					and nxt.y < rows - 1 and walls.has(nxt):
				opts.append(di)
		if opts.is_empty():
			stack.pop_back()
			continue
		var di2: int = int(opts[rng.randi() % opts.size()])
		walls.erase(cur + DIRS[di2])
		walls.erase(cur + DIRS[di2] * 2)
		stack.append(cur + DIRS[di2] * 2)
	# knock extra shelf gaps so aisles loop — carts can block a route,
	# never the only route for long
	var loops: int = cols * rows / 26
	var guard: int = 0
	while loops > 0 and guard < 400:
		guard += 1
		var p := Vector2i(1 + rng.randi() % (cols - 2),
			1 + rng.randi() % (rows - 2))
		if not walls.has(p):
			continue
		var horiz: bool = _open(p + Vector2i(-1, 0)) \
			and _open(p + Vector2i(1, 0))
		var vert: bool = _open(p + Vector2i(0, -1)) \
			and _open(p + Vector2i(0, 1))
		if horiz != vert:
			walls.erase(p)
			loops -= 1

func _place_book_and_bookmarks() -> void:
	# distances avoid the locked door cell, so the book is always
	# reachable before the door opens (never hidden beyond it)
	var dist: Dictionary = _bfs_dist(start_cell, {door_cell: true})
	var max_d: int = 0
	for k in dist.keys():
		max_d = maxi(max_d, int(dist[k]))
	var cands: Array = []
	for k in dist.keys():
		var p: Vector2i = k
		if p == start_cell or p == door_cell:
			continue
		if int(dist[k]) < int(float(max_d) * 0.55):
			continue
		var open_n: int = 0
		for di in 4:
			if _open(p + DIRS[di]):
				open_n += 1
		# prefer dead ends deep in the stacks
		cands.append([int(dist[k]) + (14 if open_n == 1 else 0), p])
	cands.sort_custom(func(a: Array, b: Array) -> bool:
		return int(a[0]) > int(b[0]))
	var pick_n: int = mini(6, cands.size())
	book_cell = cands[rng.randi() % pick_n][1] if pick_n > 0 \
		else Vector2i(1, 1)
	bookmarks.clear()
	var guard: int = 0
	while bookmarks.size() < 3 and guard < 300:
		guard += 1
		var p2 := Vector2i(1 + rng.randi() % (cols - 2),
			1 + rng.randi() % (rows - 2))
		if not _open(p2) or p2 == start_cell or p2 == door_cell \
				or p2 == book_cell or bookmarks.has(p2):
			continue
		if int(dist.get(p2, 0)) < 5:
			continue
		bookmarks[p2] = true

# Carts patrol straight aisle runs. Segments never cover the start,
# book, door or bookmarks, and never overlap another cart's track.
func _make_carts() -> void:
	carts.clear()
	var want: int = mini(1 + level, 5)
	var segs: Array = []  # [axis, fixed, lo, hi]
	for min_len in [4, 3]:
		# horizontal runs
		for y in rows:
			var x: int = 0
			while x < cols:
				if not _open(Vector2i(x, y)):
					x += 1
					continue
				var x0: int = x
				while x < cols and _open(Vector2i(x, y)):
					x += 1
				_add_seg_candidates(segs, 0, y, x0, x - 1, min_len)
		# vertical runs
		for x2 in cols:
			var y2: int = 0
			while y2 < rows:
				if not _open(Vector2i(x2, y2)):
					y2 += 1
					continue
				var y0: int = y2
				while y2 < rows and _open(Vector2i(x2, y2)):
					y2 += 1
				_add_seg_candidates(segs, 1, x2, y0, y2 - 1, min_len)
		segs.shuffle()
		# shuffle uses global RNG; reseed order effect is harmless here
		var used: Dictionary = {}
		for seg in segs:
			if carts.size() >= want:
				break
			var cells: Array = _seg_cells(seg)
			var clash: bool = false
			for p in cells:
				if used.has(p):
					clash = true
			if clash:
				continue
			# No cell of the track may be a bridge: with carts already
			# placed plus any one track cell blocked, both legs of the
			# route (start->book, book->door) must still exist. Without
			# this a cart parked in a one-wide corridor would seal the
			# library and its own route guarantee would freeze it there.
			var placed: Dictionary = {}
			for ct0 in carts:
				placed[ct0["cell"]] = true
			for p in cells:
				var trial: Dictionary = placed.duplicate()
				trial[p] = true
				var trial_door: Dictionary = trial.duplicate()
				trial_door[door_cell] = true
				if _bfs_path(start_cell, book_cell, trial_door).is_empty() \
						or _bfs_path(book_cell, door_cell,
							trial).is_empty():
					clash = true
					break
			if clash:
				continue
			for p in cells:
				used[p] = true
			var mid: int = cells.size() / 2
			var start: Vector2i = cells[mid]
			var dir: Vector2i = Vector2i(1, 0) if int(seg[0]) == 0 \
				else Vector2i(0, 1)
			if rng.randf() < 0.5:
				dir = -dir
			carts.append({
				"axis": int(seg[0]), "fixed": int(seg[1]),
				"lo": int(seg[2]), "hi": int(seg[3]),
				"cell": start, "next": start,
				"pos": Vector2(start), "dir": dir,
				"moving": false, "wait": rng.randf_range(0.4, 1.4),
				"pauses": 0, "bell_t": 0.0,
				"hue": rng.randi() % BOOK_COLS.size(),
			})
		if carts.size() >= want:
			break

func _add_seg_candidates(segs: Array, axis: int, fixed: int, lo: int,
		hi: int, min_len: int) -> void:
	# split a run around forbidden cells, keep usable sub-segments
	var run_lo: int = lo
	for i in range(lo, hi + 2):
		var p: Vector2i = Vector2i(i, fixed) if axis == 0 \
			else Vector2i(fixed, i)
		var bad: bool = i > hi or p == start_cell or p == door_cell \
			or p == book_cell or bookmarks.has(p)
		if bad:
			if i - run_lo >= min_len:
				var seg_hi: int = mini(i - 1, run_lo + 5)
				segs.append([axis, fixed, run_lo, seg_hi])
			run_lo = i + 1

func _seg_cells(seg: Array) -> Array:
	var cells: Array = []
	for i in range(int(seg[2]), int(seg[3]) + 1):
		cells.append(Vector2i(i, int(seg[1])) if int(seg[0]) == 0
			else Vector2i(int(seg[1]), i))
	return cells

func _show_msg(t: String) -> void:
	msg = t
	msg_t = 2.6

func _popup_near(text: String, col: Color) -> void:
	popup_flip = not popup_flip
	var p: Vector2 = _pos_px(player_pos) \
		+ Vector2(96.0 if popup_flip else -96.0, -84.0)
	p.x = clampf(p.x, 140.0, W() - 140.0)
	p.y = clampf(p.y, 176.0, _board_bottom() - 30.0)
	popup(p, text, col)

func _cart_wait_base() -> float:
	return maxf(0.32, 1.02 - float(level) * 0.09)

# One cart roll decision. The route guarantee: the cart only rolls
# into its next cell if a path from the player to the current
# objective still exists with that cell blocked (its own current
# cell counts as vacated). Otherwise it pauses at the junction,
# dings its bell, and reverses after two pauses.
func _cart_try_roll(idx: int) -> void:
	var ct: Dictionary = carts[idx]
	var cell: Vector2i = ct["cell"]
	var dir: Vector2i = ct["dir"]
	var proposed: Vector2i = cell + dir
	var along: int = proposed.x if int(ct["axis"]) == 0 else proposed.y
	if along < int(ct["lo"]) or along > int(ct["hi"]) \
			or proposed == player_cell or proposed == move_target \
			or proposed == book_cell or proposed == door_cell \
			or proposed == start_cell:
		ct["dir"] = -dir
		ct["wait"] = 0.55
		ct["pauses"] = 0
		return
	var blocked: Dictionary = _cart_blocked(idx)
	blocked[proposed] = true
	if not has_book:
		blocked[door_cell] = true
	var anchor: Vector2i = move_target if move_target.x >= 0 \
		else player_cell
	if _bfs_path(anchor, _objective(), blocked).is_empty() \
			and anchor != _objective():
		ct["pauses"] = int(ct["pauses"]) + 1
		ct["wait"] = 0.75
		ct["bell_t"] = 0.9
		sfx("bounce", 1.6)
		if int(ct["pauses"]) >= 2:
			ct["dir"] = -dir
			ct["pauses"] = 0
		return
	ct["pauses"] = 0
	ct["moving"] = true
	ct["next"] = proposed

func _tick_carts(delta: float) -> void:
	for i in carts.size():
		var ct: Dictionary = carts[i]
		ct["bell_t"] = maxf(0.0, float(ct["bell_t"]) - delta)
		if bool(ct["moving"]):
			var dest := Vector2(ct["next"])
			var pos: Vector2 = ct["pos"]
			var d: Vector2 = dest - pos
			var step: float = delta / 0.42  # one cell per 0.42 s glide
			if d.length() <= step:
				ct["pos"] = dest
				ct["cell"] = ct["next"]
				ct["moving"] = false
				ct["wait"] = _cart_wait_base() \
					* rng.randf_range(0.8, 1.25)
			else:
				ct["pos"] = pos + d.normalized() * step
		else:
			ct["wait"] = float(ct["wait"]) - delta
			if float(ct["wait"]) <= 0.0:
				_cart_try_roll(i)

func _try_start_step(dir: Vector2i) -> bool:
	var target: Vector2i = player_cell + dir
	face_dir = dir
	if not _open(target):
		bump_t = 0.2
		sfx("tap", 0.55)
		want_dir = Vector2i.ZERO
		return false
	if target == door_cell and not has_book:
		bump_t = 0.2
		sfx("hit", 0.7)
		_show_msg("Locked — find the exit book first!")
		want_dir = Vector2i.ZERO
		return false
	if _cart_blocked().has(target):
		if block_msg_cd <= 0.0:
			_show_msg("Cart in the aisle — wait for it to roll on…")
			sfx("bounce", 1.4)
			block_msg_cd = 2.2
		return false  # keep want_dir: auto-resume when it clears
	cur_dir = dir
	move_target = target
	return true

func _enter_cell(cell: Vector2i) -> void:
	if not visited.has(cell):
		visited[cell] = true
		add_score(4)
	if bookmarks.has(cell):
		bookmarks.erase(cell)
		add_score(60)
		_popup_near("Bookmark +60", accent2())
		burst(_center(cell), accent2(), 22, 280.0)
		sfx("collect", 1.25)
		buzz(25)
	if cell == book_cell and not has_book:
		has_book = true
		add_score(250)
		_popup_near("EXIT BOOK +250", accent())
		burst(_center(cell), accent(), 36, 360.0)
		burst(_center(cell), Color(1, 1, 1), 18, 240.0)
		sfx("success", 1.1)
		buzz(45)
		_show_msg("Book found — the reading-room door is open!")
	if cell == door_cell and has_book:
		var bonus: int = 200 + int(time_left) * 8 + level * 50
		add_score(bonus)
		burst(_center(cell), accent(), 40, 400.0)
		burst(_center(cell), accent2(), 26, 300.0)
		game_over(true, "Through the door with %ds to spare. Bonus +%d."
			% [int(ceil(time_left)), bonus])

func tick_game(delta: float) -> void:
	msg_t = maxf(0.0, msg_t - delta)
	bump_t = maxf(0.0, bump_t - delta)
	block_msg_cd = maxf(0.0, block_msg_cd - delta)
	elapsed += delta
	time_left -= delta
	if time_left <= 0.0:
		time_left = 0.0
		game_over(false, "Closing time! %s" % ("The door was so close."
			if has_book else "The exit book stayed hidden."))
		return
	_tick_carts(delta)
	if state != ST_PLAYING:
		return
	if move_target.x < 0:
		if want_dir != Vector2i.ZERO:
			_try_start_step(want_dir)
		return
	var dest := Vector2(move_target)
	var d: Vector2 = dest - player_pos
	var step: float = 3.4 * delta  # cells per second
	if d.length() <= step:
		player_pos = dest
		player_cell = move_target
		move_target = Vector2i(-1, -1)
		_enter_cell(player_cell)
		if state != ST_PLAYING:
			return
		# keep walking: queued turn first, else straight on
		if want_dir != Vector2i.ZERO and want_dir != cur_dir:
			if not _try_start_step(want_dir):
				want_dir = cur_dir
				_try_start_step(cur_dir)
		elif want_dir != Vector2i.ZERO:
			_try_start_step(cur_dir)
	else:
		player_pos += d.normalized() * step

func _set_want(dir: Vector2i) -> void:
	want_dir = dir
	face_dir = dir

func press(pos: Vector2) -> void:
	_layout()
	press_pos = pos
	swipe_acc = Vector2.ZERO

func drag(_pos: Vector2, rel: Vector2) -> void:
	swipe_acc += rel
	if swipe_acc.length() < 30.0:
		return
	if absf(swipe_acc.x) > absf(swipe_acc.y):
		_set_want(Vector2i(1 if swipe_acc.x > 0.0 else -1, 0))
	else:
		_set_want(Vector2i(0, 1 if swipe_acc.y > 0.0 else -1))
	swipe_acc = Vector2.ZERO

func release(pos: Vector2) -> void:
	if pos.distance_to(press_pos) > 30.0:
		return
	var rel: Vector2 = pos - _pos_px(player_pos)
	if rel.length() < 46.0:
		want_dir = Vector2i.ZERO  # tap yourself to stop and wait
		sfx("tap", 0.8)
		return
	if absf(rel.x) > absf(rel.y):
		_set_want(Vector2i(1 if rel.x > 0.0 else -1, 0))
	else:
		_set_want(Vector2i(0, 1 if rel.y > 0.0 else -1))

func hud_text() -> String:
	return "Lv%d %s %ds" % [level, "Key" if has_book else "Book",
		int(ceil(time_left))]

# ---------------------------------------------------------------- drawing
func _hash2(x: int, y: int, k: int) -> float:
	var v: int = (x * 374761393 + y * 668265263 + k * 1442695041) \
		& 0x7fffffff
	return float(v % 1000) / 1000.0

func _draw_shelf(c: Control, p: Vector2i) -> void:
	var rect := Rect2(origin + Vector2(float(p.x) * cell_px,
		float(p.y) * cell_px), Vector2(cell_px, cell_px))
	c.draw_rect(rect, Color(0.30, 0.19, 0.11))
	# two shelves of book spines
	for shelf in 2:
		var sy: float = rect.position.y + cell_px \
			* (0.10 + float(shelf) * 0.46)
		var sh: float = cell_px * 0.34
		var bx: float = rect.position.x + 3.0
		var bi: int = 0
		while bx < rect.position.x + cell_px - 8.0:
			var bw: float = cell_px * (0.10
				+ _hash2(p.x, p.y, shelf * 17 + bi) * 0.09)
			var col: Color = BOOK_COLS[int(_hash2(p.x, p.y,
				shelf * 31 + bi * 3) * float(BOOK_COLS.size()))
				% BOOK_COLS.size()]
			var lean: float = (_hash2(p.x, p.y, bi + 60) - 0.5) * 3.0
			rrect(c, Rect2(bx, sy + lean, bw, sh - lean), 2,
				col.darkened(0.12))
			c.draw_rect(Rect2(bx + 1.5, sy + sh * 0.22 + lean,
				bw - 3.0, 3.0), Color(1, 1, 1, 0.45))
			bx += bw + 2.0
			bi += 1
		c.draw_rect(Rect2(rect.position.x, sy + sh, cell_px, 4.0),
			Color(0.42, 0.28, 0.16))
	c.draw_rect(rect, Color(0.16, 0.09, 0.05, 0.55), false, 2.0)

func _draw_book_icon(c: Control, center: Vector2, s: float,
		col: Color) -> void:
	# open glowing book
	var glow: float = 0.30 + 0.12 * sin(time_alive * 4.0)
	c.draw_circle(center, s * 0.62, Color(col, glow))
	for sx in [-1.0, 1.0]:
		c.draw_polygon(PackedVector2Array([
			center + Vector2(0, -s * 0.34),
			center + Vector2(sx * s * 0.46, -s * 0.44),
			center + Vector2(sx * s * 0.46, s * 0.30),
			center + Vector2(0, s * 0.42)]),
			PackedColorArray([Color(0.98, 0.93, 0.80)]))
		for ln in 3:
			var ly: float = -s * 0.22 + float(ln) * s * 0.18
			c.draw_line(center + Vector2(sx * s * 0.08, ly),
				center + Vector2(sx * s * 0.38, ly - s * 0.05),
				Color(0.55, 0.42, 0.28, 0.8), 2.5, true)
	c.draw_line(center + Vector2(0, -s * 0.34),
		center + Vector2(0, s * 0.42), col.darkened(0.2), 4.0, true)
	c.draw_polygon(PackedVector2Array([
		center + Vector2(-s * 0.50, s * 0.34),
		center + Vector2(s * 0.50, s * 0.34),
		center + Vector2(s * 0.42, s * 0.50),
		center + Vector2(-s * 0.42, s * 0.50)]),
		PackedColorArray([col]))

func _draw_door(c: Control, center: Vector2, s: float) -> void:
	var unlocked: bool = has_book
	var frame_col: Color = Color(0.35, 0.85, 0.55) if unlocked \
		else Color(0.85, 0.55, 0.30)
	if unlocked:
		c.draw_circle(center, s * 0.58,
			Color(0.35, 0.95, 0.55, 0.26 + 0.10 * sin(time_alive * 4.0)))
	var rect := Rect2(center + Vector2(-s * 0.34, -s * 0.46),
		Vector2(s * 0.68, s * 0.92))
	rrect(c, rect.grow(4.0), int(s * 0.16), Color(0.42, 0.28, 0.16),
		frame_col, 3)
	rrect(c, rect, int(s * 0.13),
		Color(0.20, 0.45, 0.34) if unlocked else Color(0.36, 0.24, 0.30))
	# frosted glass pane + knob + lock
	rrect(c, Rect2(center + Vector2(-s * 0.20, -s * 0.36),
		Vector2(s * 0.40, s * 0.34)), int(s * 0.08),
		Color(0.85, 0.95, 0.90, 0.9) if unlocked
		else Color(0.55, 0.58, 0.62, 0.9))
	c.draw_circle(center + Vector2(s * 0.22, s * 0.10), s * 0.055,
		Color(1.0, 0.82, 0.35))
	if not unlocked:
		rrect(c, Rect2(center + Vector2(-s * 0.11, s * 0.02),
			Vector2(s * 0.22, s * 0.20)), int(s * 0.05),
			Color(0.92, 0.72, 0.28), Color(0.55, 0.40, 0.12), 2)
		c.draw_arc(center + Vector2(0, s * 0.03), s * 0.09, PI, TAU, 16,
			Color(0.80, 0.82, 0.86), 4.0, true)
		c.draw_circle(center + Vector2(0, s * 0.12), s * 0.035,
			Color(0.30, 0.22, 0.08))
	else:
		c.draw_polygon(star_points(center + Vector2(0, s * 0.14),
			s * 0.13, s * 0.06), PackedColorArray([Color(1.0, 0.90, 0.45)]))

func _draw_cart(c: Control, ct: Dictionary) -> void:
	var center: Vector2 = _pos_px(ct["pos"])
	var s: float = cell_px
	var dir: Vector2i = ct["dir"]
	# dotted patrol track + telegraph arrow to the next cell
	var a: Vector2 = _center(Vector2i(int(ct["lo"]), int(ct["fixed"]))
		if int(ct["axis"]) == 0
		else Vector2i(int(ct["fixed"]), int(ct["lo"])))
	var b: Vector2 = _center(Vector2i(int(ct["hi"]), int(ct["fixed"]))
		if int(ct["axis"]) == 0
		else Vector2i(int(ct["fixed"]), int(ct["hi"])))
	var track_len: float = a.distance_to(b)
	var dots: int = maxi(2, int(track_len / 16.0))
	for k in dots + 1:
		c.draw_circle(a.lerp(b, float(k) / float(dots)), 3.2,
			Color(1.0, 0.85, 0.45, 0.40))
	if not bool(ct["moving"]):
		var nxt: Vector2i = ct["cell"] + dir
		var along: int = nxt.x if int(ct["axis"]) == 0 else nxt.y
		if along >= int(ct["lo"]) and along <= int(ct["hi"]):
			var soon: float = clampf(1.0 - float(ct["wait"]) / 0.6,
				0.0, 1.0)
			var nc: Vector2 = _center(nxt)
			c.draw_arc(nc, s * 0.40, 0, TAU, 28,
				Color(1.0, 0.62, 0.30, 0.25 + 0.55 * soon), 4.0, true)
			var tip: Vector2 = center + Vector2(dir) * s * 0.78
			var side := Vector2(-dir.y, dir.x)
			c.draw_polygon(PackedVector2Array([
				tip, center + Vector2(dir) * s * 0.52 + side * s * 0.14,
				center + Vector2(dir) * s * 0.52 - side * s * 0.14]),
				PackedColorArray([Color(1.0, 0.72, 0.32,
					0.45 + 0.55 * soon)]))
	# trolley body: two book shelves, handle, rolling wheels
	c.draw_circle(center + Vector2(0, s * 0.42), s * 0.36,
		Color(0, 0, 0, 0.30))
	var body := Rect2(center + Vector2(-s * 0.40, -s * 0.42),
		Vector2(s * 0.80, s * 0.74))
	rrect(c, body, int(s * 0.10), Color(0.48, 0.32, 0.18),
		Color(0.26, 0.16, 0.09), 3)
	for shelf in 2:
		var sy: float = body.position.y + s * (0.08 + float(shelf) * 0.36)
		var bx: float = body.position.x + s * 0.07
		var bi: int = 0
		while bx < body.position.x + body.size.x - s * 0.14:
			var bw: float = s * 0.11
			var col: Color = BOOK_COLS[(int(ct["hue"]) + shelf * 3 + bi)
				% BOOK_COLS.size()]
			rrect(c, Rect2(bx, sy, bw, s * 0.26), 2, col)
			bx += bw + 2.5
			bi += 1
		c.draw_rect(Rect2(body.position.x + 3.0, sy + s * 0.27,
			body.size.x - 6.0, 4.0), Color(0.62, 0.44, 0.26))
	# push handle on the trailing side
	var back := Vector2(-dir)
	var hp: Vector2 = center + back * s * 0.48
	c.draw_line(center + back * s * 0.38 + Vector2(-back.y, back.x)
		* s * 0.20, hp + Vector2(-back.y, back.x) * s * 0.20,
		Color(0.75, 0.78, 0.82), 5.0, true)
	c.draw_line(center + back * s * 0.38 - Vector2(-back.y, back.x)
		* s * 0.20, hp - Vector2(-back.y, back.x) * s * 0.20,
		Color(0.75, 0.78, 0.82), 5.0, true)
	c.draw_line(hp + Vector2(-back.y, back.x) * s * 0.22,
		hp - Vector2(-back.y, back.x) * s * 0.22,
		Color(0.85, 0.30, 0.26), 7.0, true)
	# wheels with spokes that roll with travel
	var roll: float = (ct["pos"] as Vector2).x + (ct["pos"] as Vector2).y
	for sx in [-1.0, 1.0]:
		var wp: Vector2 = center + Vector2(sx * s * 0.27, s * 0.40)
		c.draw_circle(wp, s * 0.13, Color(0.16, 0.14, 0.16))
		c.draw_circle(wp, s * 0.055, Color(0.80, 0.82, 0.86))
		for sp in 3:
			var ang: float = roll * 2.4 + float(sp) * TAU / 3.0
			c.draw_line(wp, wp + Vector2(cos(ang), sin(ang)) * s * 0.11,
				Color(0.65, 0.68, 0.72), 3.0, true)
	# bell ding rings while paused for the player
	if float(ct["bell_t"]) > 0.0:
		var bp: Vector2 = center + Vector2(s * 0.34, -s * 0.52)
		c.draw_circle(bp, s * 0.11, Color(1.0, 0.82, 0.32))
		var rr: float = s * (0.20 + 0.16 * (0.9 - float(ct["bell_t"])))
		c.draw_arc(bp, rr, -PI * 0.9, -PI * 0.1, 18,
			Color(1.0, 0.88, 0.45, float(ct["bell_t"])), 3.5, true)
		dtext(c, "ding!", bp + Vector2(0, -s * 0.30), 21,
			Color(1.0, 0.90, 0.55))

func _draw_reader(c: Control, center: Vector2, s: float) -> void:
	var moving: bool = move_target.x >= 0
	var bob: float = sin(time_alive * (11.0 if moving else 3.0)) \
		* (2.2 if moving else 1.0)
	var p: Vector2 = center + Vector2(0, bob)
	if bump_t > 0.0:
		p += Vector2(face_dir) * bump_t * 14.0
	var flip: float = -1.0 if face_dir.x < 0 else 1.0
	c.draw_circle(center + Vector2(0, s * 0.44), s * 0.30,
		Color(0, 0, 0, 0.30))
	# legs + shoes
	var stride: float = sin(time_alive * 11.0) * s * 0.09 if moving else 0.0
	for sx in [-1.0, 1.0]:
		var foot: Vector2 = p + Vector2(sx * s * 0.13 + stride * sx,
			s * 0.42)
		c.draw_line(p + Vector2(sx * s * 0.09, s * 0.14), foot,
			Color(0.24, 0.22, 0.38), s * 0.12, true)
		c.draw_circle(foot, s * 0.085, Color(0.42, 0.26, 0.16))
	# cardigan body
	c.draw_polygon(PackedVector2Array([
		p + Vector2(-s * 0.27, s * 0.20), p + Vector2(s * 0.27, s * 0.20),
		p + Vector2(s * 0.21, -s * 0.26), p + Vector2(-s * 0.21, -s * 0.26)]),
		PackedColorArray([Color(0.20, 0.52, 0.48)]))
	c.draw_line(p + Vector2(0, -s * 0.26), p + Vector2(0, s * 0.20),
		Color(0.14, 0.38, 0.35), 4.0, true)
	for k in 3:
		c.draw_circle(p + Vector2(0, -s * 0.14 + float(k) * s * 0.13),
			s * 0.035, Color(1.0, 0.85, 0.45))
	# arms holding a book (the exit book once found, else a plain one)
	for sx in [-1.0, 1.0]:
		c.draw_line(p + Vector2(sx * s * 0.20, -s * 0.18),
			p + Vector2(sx * s * 0.24, s * 0.10),
			Color(0.20, 0.52, 0.48), s * 0.12, true)
	var book_col: Color = accent() if has_book else Color(0.72, 0.36, 0.30)
	rrect(c, Rect2(p + Vector2(-s * 0.20, s * 0.02),
		Vector2(s * 0.40, s * 0.28)), int(s * 0.05), book_col,
		Color(0, 0, 0, 0.35), 2)
	c.draw_rect(Rect2(p + Vector2(-s * 0.16, s * 0.06),
		Vector2(s * 0.32, s * 0.20)), Color(0.97, 0.93, 0.82))
	if has_book:
		c.draw_polygon(star_points(p + Vector2(0, s * 0.16), s * 0.09,
			s * 0.04), PackedColorArray([accent()]))
	# head, hair bun, glasses
	c.draw_circle(p + Vector2(0, -s * 0.44), s * 0.23,
		Color(0.98, 0.80, 0.64))
	c.draw_arc(p + Vector2(0, -s * 0.50), s * 0.23, PI * 0.95, PI * 2.05,
		20, Color(0.36, 0.22, 0.14), s * 0.16, true)
	c.draw_circle(p + Vector2(-flip * s * 0.16, -s * 0.66), s * 0.11,
		Color(0.36, 0.22, 0.14))
	var look := Vector2(face_dir) * s * 0.04
	for sx in [-1.0, 1.0]:
		var eye: Vector2 = p + Vector2(sx * s * 0.09, -s * 0.45) + look
		c.draw_arc(eye, s * 0.075, 0, TAU, 18,
			Color(0.20, 0.16, 0.14), 3.0, true)
		c.draw_circle(eye, 3.0, Color(0.14, 0.12, 0.16))
	c.draw_line(p + Vector2(-s * 0.02, -s * 0.45) + look,
		p + Vector2(s * 0.02, -s * 0.45) + look,
		Color(0.20, 0.16, 0.14), 3.0, true)
	c.draw_arc(p + Vector2(0, -s * 0.36) + look, s * 0.08, 0.2 * PI,
		0.8 * PI, 12, Color(0.55, 0.30, 0.24), 3.0, true)

func draw_game(c: Control) -> void:
	_layout()
	# legend strip under the HUD (top strip y18-74 stays clear)
	var legend := Rect2(24, 88, W() - 48.0, 46)
	rrect(c, legend, 22, Color(0.10, 0.06, 0.04, 0.92),
		Color(1, 1, 1, 0.30), 2)
	_draw_book_icon(c, Vector2(66, 111), 38.0, accent())
	dtext(c, "exit book first", Vector2(188, 111), 23,
		Color(1, 1, 1, 0.95))
	# mini cart glyph
	rrect(c, Rect2(296, 94, 44, 30), 6, Color(0.48, 0.32, 0.18),
		Color(0.26, 0.16, 0.09), 2)
	for k in 4:
		rrect(c, Rect2(301 + float(k) * 10.0, 99, 7, 16), 2,
			BOOK_COLS[k % BOOK_COLS.size()])
	c.draw_circle(Vector2(306, 128), 6.0, Color(0.16, 0.14, 0.16))
	c.draw_circle(Vector2(330, 128), 6.0, Color(0.16, 0.14, 0.16))
	dtext(c, "carts block", Vector2(418, 111), 23,
		Color(1.0, 0.80, 0.55))
	_draw_door(c, Vector2(502, 111), 42.0)
	dtext(c, "then the door", Vector2(606, 111), 23, accent2())
	# stacks frame + carpet aisles
	var board := Rect2(origin - Vector2(12, 12),
		Vector2(cell_px * float(cols) + 24.0,
			cell_px * float(rows) + 24.0))
	rrect(c, board.grow(6.0), 26, Color(0.36, 0.23, 0.13),
		Color(1.0, 0.80, 0.50, 0.45), 2)
	rrect(c, board, 20, Color(0.24, 0.15, 0.09))
	for y in rows:
		for x in cols:
			var p := Vector2i(x, y)
			if walls.has(p):
				continue
			var rect := Rect2(origin + Vector2(float(x) * cell_px,
				float(y) * cell_px), Vector2(cell_px, cell_px))
			var carpet: Color = Color(0.46, 0.24, 0.22) \
				if (x + y) % 2 == 0 else Color(0.42, 0.21, 0.20)
			if visited.has(p):
				carpet = carpet.lightened(0.07)
			c.draw_rect(rect, carpet)
			c.draw_rect(rect.grow(-3.0),
				Color(0.85, 0.65, 0.38, 0.20), false, 2.0)
	for p in walls.keys():
		_draw_shelf(c, p)
	# start label
	rrect(c, Rect2(_center(start_cell) + Vector2(-cell_px * 0.40,
		cell_px * 0.26), Vector2(cell_px * 0.80, 19)), 9,
		Color(0, 0, 0, 0.55))
	dtext(c, "START", _center(start_cell) + Vector2(0, cell_px * 0.26 + 10),
		14, Color(1, 1, 1, 0.95))
	# bookmarks
	for p in bookmarks.keys():
		var bc: Vector2 = _center(p) \
			+ Vector2(0, sin(time_alive * 3.2 + float(p.x + p.y)) * 3.0)
		c.draw_circle(bc, cell_px * 0.30, Color(accent2(), 0.25))
		c.draw_polygon(PackedVector2Array([
			bc + Vector2(-cell_px * 0.13, -cell_px * 0.24),
			bc + Vector2(cell_px * 0.13, -cell_px * 0.24),
			bc + Vector2(cell_px * 0.13, cell_px * 0.24),
			bc + Vector2(0, cell_px * 0.10),
			bc + Vector2(-cell_px * 0.13, cell_px * 0.24)]),
			PackedColorArray([accent2()]))
		c.draw_polygon(star_points(bc + Vector2(0, -cell_px * 0.08),
			cell_px * 0.09, cell_px * 0.04),
			PackedColorArray([Color(1, 1, 1, 0.95)]))
	# exit book + reading-room door
	if not has_book:
		var bk: Vector2 = _center(book_cell) \
			+ Vector2(0, sin(time_alive * 2.8) * 3.0)
		_draw_book_icon(c, bk, cell_px * 0.92, accent())
		rrect(c, Rect2(bk + Vector2(-62, cell_px * 0.34),
			Vector2(124, 19)), 9, Color(0, 0, 0, 0.60))
		dtext(c, "EXIT BOOK", bk + Vector2(0, cell_px * 0.34 + 10), 13,
			accent())
	_draw_door(c, _center(door_cell), cell_px * 0.96)
	rrect(c, Rect2(_center(door_cell) + Vector2(-30,
		cell_px * 0.36), Vector2(60, 19)), 9,
		Color(0, 0, 0, 0.60))
	dtext(c, "DOOR", _center(door_cell) + Vector2(0, cell_px * 0.36 + 10),
		16, Color(0.55, 1.0, 0.68) if has_book else Color(1.0, 0.75, 0.55))
	for ct in carts:
		_draw_cart(c, ct)
	_draw_reader(c, _pos_px(player_pos), cell_px * 0.94)
	# --- closing-time bar + message below the stacks ---
	var bar_y: float = _board_bottom() + 14.0
	var bar := Rect2(W() / 2.0 - 300.0, bar_y, 600.0, 34.0)
	rrect(c, bar, 17, Color(0.10, 0.06, 0.04, 0.92),
		Color(1, 1, 1, 0.35), 2)
	var frac: float = clampf(time_left / maxf(total_time, 1.0), 0.0, 1.0)
	if frac > 0.02:
		rrect(c, Rect2(bar.position + Vector2(3, 3),
			Vector2((bar.size.x - 6.0) * frac, bar.size.y - 6.0)), 14,
			Color(0.30, 0.68, 0.52) if time_left > 15.0
			else Color(0.90, 0.38, 0.30))
	dtext(c, "Closing in %ds · %s" % [int(ceil(time_left)),
		"door open — go!" if has_book else "find the exit book"],
		bar.get_center(), 25, Color(1, 1, 1, 0.97))
	if msg_t > 0.0 and msg != "":
		rrect(c, Rect2(W() / 2.0 - 290.0, bar_y + 46.0, 580.0, 46.0),
			22, Color(0, 0, 0, 0.52))
		dtext(c, msg, Vector2(W() / 2.0, bar_y + 69.0), 24, accent())

func selftest_step(i: int) -> void:
	# Bot: BFS to the current objective (book, then door) treating
	# carts and their roll-in cells as blocked; waits when a cart
	# momentarily seals the aisle. Early pacing pauses (a reader
	# browsing the shelves) keep it from finishing during the
	# screenshot sequence; after step 200 it walks at full speed.
	if i < 200 and (i / 40) % 2 == 1:
		want_dir = Vector2i.ZERO
		return
	var anchor: Vector2i = move_target if move_target.x >= 0 \
		else player_cell
	var blocked: Dictionary = _cart_blocked()
	if not has_book:
		blocked[door_cell] = true
	var path: Array = _bfs_path(anchor, _objective(), blocked)
	if path.is_empty():
		want_dir = Vector2i.ZERO
		return
	var nxt: Vector2i = path[0]
	_set_want(nxt - anchor)

# Menu motif (extracted verbatim from core draw_menu_art, "librarystacks" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	center.y += 30
	# stacks backdrop: shelf rows of spines, glowing exit
	# book, rolling cart on its dotted track, reading door
	var lsm_panel := Rect2(center + Vector2(-198, -148), Vector2(396, 296))
	rrect(c, lsm_panel, 36, Color(0.16, 0.10, 0.06), Color(1.0, 0.72, 0.30, 0.55), 3)
	var lsm_spine_cols: Array = [Color(0.78, 0.30, 0.26),
		Color(0.24, 0.48, 0.72), Color(0.30, 0.62, 0.38),
		Color(0.88, 0.62, 0.22), Color(0.55, 0.36, 0.68),
		Color(0.26, 0.62, 0.62)]
	for lsm_shelf in 3:
		var lsm_sy: float = center.y - 128.0 + float(lsm_shelf) * 62.0
		var lsm_bx: float = center.x - 182.0
		var lsm_bi: int = 0
		while lsm_bx < center.x + 168.0:
			var lsm_bw: float = 15.0 + fmod(float(lsm_bi * 37
				+ lsm_shelf * 19), 13.0)
			rrect(c, Rect2(lsm_bx, lsm_sy, lsm_bw, 44.0), 3,
				lsm_spine_cols[(lsm_bi + lsm_shelf * 2) % 6].darkened(0.18))
			c.draw_rect(Rect2(lsm_bx + 2.0, lsm_sy + 9.0,
				lsm_bw - 4.0, 3.0), Color(1, 1, 1, 0.40))
			lsm_bx += lsm_bw + 3.0
			lsm_bi += 1
		c.draw_rect(Rect2(center.x - 190.0, lsm_sy + 46.0, 380.0, 6.0),
			Color(0.42, 0.28, 0.16))
	# carpet aisle + dotted cart track
	c.draw_rect(Rect2(center + Vector2(-198, 74), Vector2(396, 74)),
		Color(0.42, 0.21, 0.20))
	for lsm_k in 13:
		c.draw_circle(center + Vector2(-168.0 + float(lsm_k) * 28.0, 118),
			3.4, Color(1.0, 0.85, 0.45, 0.55))
	# reading-room door, right
	var lsm_door: Vector2 = center + Vector2(138, 44)
	c.draw_circle(lsm_door, 52.0, Color(0.35, 0.95, 0.55, 0.20))
	rrect(c, Rect2(lsm_door + Vector2(-34, -58), Vector2(68, 116)), 14,
		Color(0.42, 0.28, 0.16), Color(0.35, 0.85, 0.55), 3)
	rrect(c, Rect2(lsm_door + Vector2(-26, -50), Vector2(52, 108)), 10,
		Color(0.20, 0.45, 0.34))
	rrect(c, Rect2(lsm_door + Vector2(-15, -40), Vector2(30, 36)), 6,
		Color(0.85, 0.95, 0.90, 0.92))
	c.draw_circle(lsm_door + Vector2(16, 12), 5.0, Color(1.0, 0.82, 0.35))
	c.draw_polygon(star_points(lsm_door + Vector2(0, 26), 13, 6),
		PackedColorArray([Color(1.0, 0.90, 0.45)]))
	# rolling book cart, centre-left, mid-roll
	var lsm_roll: float = sin(time_alive * 1.6) * 26.0
	var lsm_cart: Vector2 = center + Vector2(-52 + lsm_roll, 66)
	c.draw_circle(lsm_cart + Vector2(0, 52), 58.0, Color(0, 0, 0, 0.30))
	rrect(c, Rect2(lsm_cart + Vector2(-62, -52), Vector2(124, 92)), 12,
		Color(0.48, 0.32, 0.18), Color(0.26, 0.16, 0.09), 3)
	for lsm_cs in 2:
		var lsm_cy: float = lsm_cart.y - 42.0 + float(lsm_cs) * 44.0
		for lsm_cb in 6:
			rrect(c, Rect2(lsm_cart.x - 52.0 + float(lsm_cb) * 18.0,
				lsm_cy, 14.0, 32.0), 3,
				lsm_spine_cols[(lsm_cb + lsm_cs * 3) % 6])
		c.draw_rect(Rect2(lsm_cart.x - 58.0, lsm_cy + 34.0, 116.0, 5.0),
			Color(0.62, 0.44, 0.26))
	c.draw_line(lsm_cart + Vector2(-62, -30), lsm_cart + Vector2(-82, -38),
		Color(0.75, 0.78, 0.82), 6.0, true)
	c.draw_line(lsm_cart + Vector2(-62, 18), lsm_cart + Vector2(-82, 10),
		Color(0.75, 0.78, 0.82), 6.0, true)
	c.draw_line(lsm_cart + Vector2(-82, -42), lsm_cart + Vector2(-82, 14),
		Color(0.85, 0.30, 0.26), 8.0, true)
	for lsm_sx in [-1.0, 1.0]:
		var lsm_wp: Vector2 = lsm_cart + Vector2(lsm_sx * 42.0, 52.0)
		c.draw_circle(lsm_wp, 17.0, Color(0.16, 0.14, 0.16))
		c.draw_circle(lsm_wp, 7.0, Color(0.80, 0.82, 0.86))
		for lsm_sp in 3:
			var lsm_ang: float = time_alive * 3.0 + float(lsm_sp) * TAU / 3.0
			c.draw_line(lsm_wp, lsm_wp + Vector2(cos(lsm_ang),
				sin(lsm_ang)) * 14.0, Color(0.65, 0.68, 0.72), 3.5, true)
	# telegraph arrow ahead of the cart
	var lsm_dir: float = 1.0 if cos(time_alive * 1.6) >= 0.0 else -1.0
	var lsm_tip: Vector2 = lsm_cart + Vector2(lsm_dir * 104.0, 6)
	c.draw_polygon(PackedVector2Array([lsm_tip,
		lsm_cart + Vector2(lsm_dir * 76.0, -10),
		lsm_cart + Vector2(lsm_dir * 76.0, 22)]),
		PackedColorArray([Color(1.0, 0.72, 0.32, 0.9)]))
	# glowing exit book above the cart
	var lsm_book: Vector2 = center + Vector2(-52, -52) \
		+ Vector2(0, sin(time_alive * 2.8) * 5.0)
	c.draw_circle(lsm_book, 56.0,
		Color(accent(), 0.30 + 0.10 * sin(time_alive * 4.0)))
	for lsm_sx2 in [-1.0, 1.0]:
		c.draw_polygon(PackedVector2Array([
			lsm_book + Vector2(0, -26),
			lsm_book + Vector2(lsm_sx2 * 40, -36),
			lsm_book + Vector2(lsm_sx2 * 40, 24),
			lsm_book + Vector2(0, 34)]),
			PackedColorArray([Color(0.98, 0.93, 0.80)]))
		for lsm_ln in 3:
			var lsm_ly: float = -16.0 + float(lsm_ln) * 14.0
			c.draw_line(lsm_book + Vector2(lsm_sx2 * 7, lsm_ly),
				lsm_book + Vector2(lsm_sx2 * 32, lsm_ly - 4),
				Color(0.55, 0.42, 0.28, 0.85), 3.0, true)
	c.draw_line(lsm_book + Vector2(0, -26), lsm_book + Vector2(0, 34),
		accent().darkened(0.2), 5.0, true)
	c.draw_polygon(PackedVector2Array([
		lsm_book + Vector2(-44, 28), lsm_book + Vector2(44, 28),
		lsm_book + Vector2(36, 42), lsm_book + Vector2(-36, 42)]),
		PackedColorArray([accent()]))
	for lsm_k2 in 4:
		var lsm_a: float = time_alive * 1.9 + float(lsm_k2) * TAU / 4.0
		c.draw_polygon(star_points(lsm_book
			+ Vector2(cos(lsm_a), sin(lsm_a)) * 62.0, 10, 4),
			PackedColorArray([accent()]))
