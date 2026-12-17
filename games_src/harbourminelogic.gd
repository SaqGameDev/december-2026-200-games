# Harbour Mine Logic — chart a safe shipping channel through a mined
# harbour. Sonar reveals water tiles with a count of neighbouring
# mines; mark a connected channel of revealed safe tiles from the
# harbour gate (left) to open sea (right). Limited sonar pings reveal
# a cross of tiles safely at a score cost, warning buoys mark
# suspected mines, and from level 3 the current occasionally drifts
# a mine one tile (announced, numbers update). Three hull hits sink
# you. First reveal is always safe and a safe channel always exists.
extends "res://scripts/core.gd"

var cols: int = 8
var rows: int = 10
var mines_total: int = 10
var entry_y: int = 5
var exit_y: int = 4
var mines: Dictionary = {}       # Vector2i -> true
var safe_path: Dictionary = {}   # guaranteed channel cells (no mines, no drift)
var revealed: Dictionary = {}    # Vector2i -> true
var channel: Dictionary = {}     # Vector2i -> true (marked route)
var warned: Dictionary = {}      # Vector2i -> true (suspected mine buoys)
var detected: Dictionary = {}    # Vector2i -> true (ping-confirmed mines)
var exploded: Dictionary = {}    # Vector2i -> true (mines that hit hull)
var revealed_at: Dictionary = {} # Vector2i -> game_t
var hull: int = 3
var pings: int = 3
var mode: int = 0                # 0 sonar, 1 buoy, 2 ping
var finished: bool = false
var first_done: bool = false
var game_t: float = 0.0
var par_time: float = 180.0
var reveals_done: int = 0
var drifts_done: int = 0
var drift_flash: Dictionary = {} # Vector2i -> game_t expiry (origin ripple)
var cell_px: float = 73.0
var origin := Vector2.ZERO
var press_cell := Vector2i(-1, -1)
var press_t: float = 0.0
var press_active: bool = false
var long_done: bool = false
var bot_stage: int = 0
var bot_queue: Array = []

const CLUE_COLS: Array = [Color(0, 0, 0, 0), Color(0.45, 0.85, 1.0),
	Color(0.40, 0.95, 0.60), Color(1.0, 0.62, 0.35), Color(0.80, 0.62, 1.0),
	Color(1.0, 0.45, 0.45), Color(0.40, 0.95, 0.90), Color(1.0, 0.80, 0.45),
	Color(0.92, 0.95, 1.0)]

func game_config() -> Dictionary:
	return {
		"title": "Harbour Mine Logic",
		"subtitle": "Sonar-chart a safe channel to open sea!",
		"howto": "Mines hide under the harbour water. In SONAR mode, tap a tile to reveal it: the number counts mines in the eight neighbouring tiles, and blank water floods open. Your first reveal is always safe, and a safe channel always exists.\n\nIn BUOY mode, tap revealed water to mark your shipping channel — connect the harbour gate on the left to open sea on the right with marked tiles (up, down, left, right) to win. Tap hidden water in BUOY mode (or long-press) to drop a warning buoy on a suspected mine.\n\nPING mode spends one of your limited sonar pings to safely reveal a cross of tiles, mines included, but costs score. Hitting a mine costs hull — three hits and you sink. From level 3, watch for the current drifting a mine one tile: it is always announced and the sonar numbers update.",
		"hint": "SONAR reveals — BUOY marks your channel",
		"motif": "harbourmine",
		"has_levels": true,
		"bg_top": Color(0.024, 0.157, 0.239), "bg_bot": Color(0.043, 0.310, 0.412),
		"accent": Color(0.180, 0.902, 0.784), "accent2": Color(1.0, 0.718, 0.027),
		"panel": Color(0.02, 0.13, 0.20, 0.94),
	}

func reset_game() -> void:
	cols = mini(8 + (level - 1) / 3, 9)
	rows = mini(10 + (level - 1) / 2, 11)
	mines_total = mini(9 + level, int(float(cols * rows) * 0.17))
	pings = 3 + (1 if level >= 5 else 0)
	par_time = 150.0 + float(level) * 12.0
	hull = 3
	mode = 0
	finished = false
	first_done = false
	game_t = 0.0
	reveals_done = 0
	drifts_done = 0
	press_active = false
	bot_stage = 0
	bot_queue.clear()
	mines.clear()
	safe_path.clear()
	revealed.clear()
	channel.clear()
	warned.clear()
	detected.clear()
	exploded.clear()
	revealed_at.clear()
	drift_flash.clear()
	_layout()
	_generate()

func _layout() -> void:
	var top := 186.0
	cell_px = minf((W() - 128.0) / float(cols), 728.0 / float(rows))
	origin = Vector2((W() - cell_px * float(cols)) / 2.0, top)

func _center(p: Vector2i) -> Vector2:
	return origin + Vector2((float(p.x) + 0.5) * cell_px, (float(p.y) + 0.5) * cell_px)

func _in_bounds(p: Vector2i) -> bool:
	return p.x >= 0 and p.y >= 0 and p.x < cols and p.y < rows

func _neighbours(p: Vector2i, diag: bool = true) -> Array:
	var out: Array = []
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			if dx == 0 and dy == 0:
				continue
			if not diag and dx != 0 and dy != 0:
				continue
			var n := Vector2i(p.x + dx, p.y + dy)
			if _in_bounds(n):
				out.append(n)
	return out

func _clue(p: Vector2i) -> int:
	var n: int = 0
	for nb in _neighbours(p):
		if mines.has(nb):
			n += 1
	return n

func _generate() -> void:
	entry_y = rng.randi_range(1, rows - 2)
	exit_y = rng.randi_range(1, rows - 2)
	# Guaranteed safe channel: a self-avoiding walk left gate -> right gate.
	var cur := Vector2i(0, entry_y)
	safe_path[cur] = true
	var guard: int = 0
	while cur.x < cols - 1 and guard < 400:
		guard += 1
		var opts: Array = []
		var right := Vector2i(cur.x + 1, cur.y)
		if not safe_path.has(right):
			opts.append(right)
			opts.append(right)  # bias rightward so the walk terminates
		for dy in [-1, 1]:
			var side := Vector2i(cur.x, cur.y + dy)
			if _in_bounds(side) and not safe_path.has(side):
				opts.append(side)
		if opts.is_empty():
			break
		cur = opts[rng.randi() % opts.size()]
		safe_path[cur] = true
	# Finish the walk vertically to the exit gate row.
	while cur.y != exit_y:
		cur = Vector2i(cur.x, cur.y + (1 if exit_y > cur.y else -1))
		safe_path[cur] = true
	# Mines anywhere except the guaranteed channel.
	var cells: Array = []
	for y in rows:
		for x in cols:
			var p := Vector2i(x, y)
			if not safe_path.has(p):
				cells.append(p)
	for i in range(cells.size() - 1, 0, -1):
		var j: int = rng.randi() % (i + 1)
		var tmp: Vector2i = cells[i]
		cells[i] = cells[j]
		cells[j] = tmp
	for i in mini(mines_total, cells.size()):
		mines[cells[i]] = true
	mines_total = mines.size()
	# The harbour gate tile starts revealed so deduction can begin.
	var gate := Vector2i(0, entry_y)
	revealed[gate] = true
	revealed_at[gate] = 0.0

func _relocate_mine(from_p: Vector2i) -> void:
	# Move a mine off the first-tap neighbourhood, keeping the channel safe.
	mines.erase(from_p)
	detected.erase(from_p)
	var cells: Array = []
	for y in rows:
		for x in cols:
			var p := Vector2i(x, y)
			if not mines.has(p) and not safe_path.has(p) and not revealed.has(p):
				cells.append(p)
	if not cells.is_empty():
		mines[cells[rng.randi() % cells.size()]] = true

func _popup_below(text: String, col: Color) -> void:
	# Popups sit below the board, x de-stacked by reveal count.
	var px: float = W() / 2.0 + float((reveals_done % 3) - 1) * 130.0
	popup(Vector2(px, origin.y + cell_px * float(rows) + 34.0), text, col)

func _reveal(p: Vector2i, via_ping: bool = false) -> void:
	if finished or revealed.has(p) or warned.has(p):
		return
	if not first_done and not via_ping:
		first_done = true
		# First tap safe: clear mines from its 3x3 (channel stays safe).
		var clear: Array = [p]
		clear.append_array(_neighbours(p))
		for q in clear:
			if mines.has(q):
				_relocate_mine(q)
	if mines.has(p):
		if via_ping:
			detected[p] = true
			revealed[p] = true
			revealed_at[p] = game_t
			return
		revealed[p] = true
		exploded[p] = true
		revealed_at[p] = game_t
		hull -= 1
		burst(_center(p), Color(1.0, 0.55, 0.30), 30, 340.0)
		burst(_center(p), Color(0.75, 0.92, 1.0), 20, 260.0)
		do_shake(12.0)
		buzz(90)
		sfx("hit", 0.75)
		_popup_below("Mine! Hull %d/3" % maxi(0, hull), Color(1.0, 0.55, 0.45))
		_update_hud()
		if hull <= 0:
			_finish(false)
		return
	# Flood-open blank water.
	var stack: Array = [p]
	var opened: int = 0
	while not stack.is_empty():
		var cur: Vector2i = stack.pop_back()
		if revealed.has(cur) or warned.has(cur) or mines.has(cur):
			continue
		revealed[cur] = true
		revealed_at[cur] = game_t
		opened += 1
		if _clue(cur) == 0:
			for nb in _neighbours(cur):
				if not revealed.has(nb):
					stack.append(nb)
	reveals_done += 1
	if opened > 0 and not via_ping:
		add_score(opened * 10, Vector2(W() / 2.0 + float((reveals_done % 3) - 1) * 130.0,
			origin.y + cell_px * float(rows) + 34.0), accent())
		burst(_center(p), Color(0.55, 0.90, 1.0), mini(6 + opened, 20), 220.0)
		sfx("pop", 0.95 + float(mini(opened, 6)) * 0.05)
		buzz(14)
		_maybe_drift()
	_update_hud()

func _ping(p: Vector2i) -> void:
	if finished:
		return
	if pings <= 0:
		_popup_below("No pings left!", Color(1.0, 0.70, 0.45))
		sfx("fail", 0.85)
		return
	pings -= 1
	first_done = true
	var cost: int = mini(75, score)
	if cost > 0:
		add_score(-cost, Vector2(W() / 2.0, origin.y + cell_px * float(rows) + 34.0),
			Color(1.0, 0.75, 0.45))
	else:
		_popup_below("Ping!", accent())
	var cross: Array = [p]
	cross.append_array(_neighbours(p, false))
	var found: int = 0
	for q in cross:
		if mines.has(q):
			found += 1
		warned.erase(q)
		_reveal(q, true)
	# Ring visual + report.
	burst(_center(p), accent(), 26, 300.0)
	sfx("collect", 1.25)
	buzz(30)
	if found > 0:
		_popup_below("Ping: %d mine%s!" % [found, "s" if found > 1 else ""],
			Color(1.0, 0.70, 0.45))
	_update_hud()

func _maybe_drift() -> void:
	# From level 3 the current drifts one mine every 14 reveals.
	if level < 3 or finished:
		return
	var max_drifts: int = mini(level - 2, 4)
	if drifts_done >= max_drifts or reveals_done % 14 != 0:
		return
	var cands: Array = []
	for m in mines.keys():
		var mp: Vector2i = m
		if detected.has(mp) or exploded.has(mp):
			continue
		for nb in _neighbours(mp, false):
			if not mines.has(nb) and not safe_path.has(nb) and not revealed.has(nb) \
					and not channel.has(nb):
				cands.append([mp, nb])
	if cands.is_empty():
		return
	var pick: Array = cands[rng.randi() % cands.size()]
	var from_p: Vector2i = pick[0]
	var to_p: Vector2i = pick[1]
	mines.erase(from_p)
	mines[to_p] = true
	drifts_done += 1
	drift_flash[from_p] = game_t + 2.5
	_popup_below("Current drifted a mine!", Color(1.0, 0.82, 0.40))
	sfx("select", 0.70)
	buzz(45)

func _toggle_buoy(p: Vector2i) -> void:
	if finished:
		return
	if revealed.has(p) and not mines.has(p):
		# Mark / unmark channel route on revealed safe water.
		if channel.has(p):
			channel.erase(p)
			sfx("tap", 0.80)
		else:
			channel[p] = true
			add_score(15, Vector2(W() / 2.0 + float((channel.size() % 3) - 1) * 130.0,
				origin.y + cell_px * float(rows) + 34.0), accent2())
			burst(_center(p), accent2(), 10, 180.0)
			sfx("select", 1.20)
			buzz(16)
			_check_channel()
	elif not revealed.has(p):
		if warned.has(p):
			warned.erase(p)
			sfx("tap", 0.75)
		else:
			warned[p] = true
			sfx("select", 1.05)
			buzz(16)
	_update_hud()

func _check_channel() -> void:
	# BFS over marked tiles from the harbour gate to the sea gate.
	var start := Vector2i(0, entry_y)
	var goal := Vector2i(cols - 1, exit_y)
	if not channel.has(start) or not channel.has(goal):
		return
	var seen: Dictionary = {start: true}
	var queue: Array = [start]
	while not queue.is_empty():
		var cur: Vector2i = queue.pop_back()
		if cur == goal:
			_finish(true)
			return
		for nb in _neighbours(cur, false):
			if channel.has(nb) and not seen.has(nb):
				seen[nb] = true
				queue.append(nb)

func _finish(win: bool) -> void:
	if finished:
		return
	finished = true
	if win:
		var time_bonus: int = mini(600, maxi(0, int(par_time - game_t)) * 3)
		var hull_bonus: int = hull * 150
		var ping_bonus: int = pings * 60
		var warn_bonus: int = 0
		for f in warned.keys():
			if mines.has(f):
				warn_bonus += 25
		add_score(400 + time_bonus + hull_bonus + ping_bonus + warn_bonus,
			Vector2(W() / 2.0, origin.y + cell_px * float(rows) + 34.0), accent2())
		for i in 4:
			burst(Vector2(W() * (0.2 + 0.2 * float(i)), H() * 0.38),
				[accent(), accent2(), Color(0.55, 0.90, 1.0), Color(1.0, 0.65, 0.45)][i],
				26, 340.0)
		game_over(true, "Channel charted in %s — the fleet sails!\nHull bonus +%d  •  Ping bonus +%d  •  Buoy bonus +%d" % [
			_fmt_time(game_t), hull_bonus, ping_bonus, warn_bonus])
	else:
		game_over(false, "Hull breached — the harbour stays mined.\nYou charted %d channel tiles." % channel.size())

func _fmt_time(t: float) -> String:
	var s: int = int(t)
	return "%d:%02d" % [s / 60, s % 60]

func tick_game(delta: float) -> void:
	if finished:
		return
	game_t += delta
	if press_active and not long_done and game_t - press_t > 0.45:
		long_done = true
		if _in_bounds(press_cell):
			_toggle_buoy(press_cell)

func hud_text() -> String:
	return "Lv%d Hull%d Ping%d" % [level, maxi(0, hull), pings]

# ---------------------------------------------------------------- input
func _btn_rect(i: int) -> Rect2:
	var bw: float = (W() - 88.0) / 3.0
	return Rect2(28.0 + float(i) * (bw + 16.0), H() - 196.0, bw, 92.0)

func _cell_at(pos: Vector2) -> Vector2i:
	_layout()
	var gx: int = int(floor((pos.x - origin.x) / cell_px))
	var gy: int = int(floor((pos.y - origin.y) / cell_px))
	var p := Vector2i(gx, gy)
	return p if _in_bounds(p) else Vector2i(-1, -1)

func press(pos: Vector2) -> void:
	_layout()
	for i in 3:
		if _btn_rect(i).has_point(pos):
			mode = i
			sfx("tap", 1.05 + float(i) * 0.12)
			return
	var p: Vector2i = _cell_at(pos)
	if _in_bounds(p):
		press_cell = p
		press_t = game_t
		press_active = true
		long_done = false

func release(pos: Vector2) -> void:
	if not press_active:
		return
	press_active = false
	if long_done or finished:
		return
	if pos.distance_to(_center(press_cell)) > cell_px * 1.6:
		return
	match mode:
		0:
			if revealed.has(press_cell):
				_toggle_buoy(press_cell)
			else:
				_reveal(press_cell)
		1:
			_toggle_buoy(press_cell)
		2:
			_ping(press_cell)

func drag(pos: Vector2, _rel: Vector2) -> void:
	# Dragging in BUOY mode paints the channel across revealed water.
	if finished or mode != 1:
		return
	var p: Vector2i = _cell_at(pos)
	if _in_bounds(p) and revealed.has(p) and not mines.has(p) and not channel.has(p):
		_toggle_buoy(p)

# ---------------------------------------------------------------- drawing
func _hash2(x: int, y: int, k: int) -> float:
	var v: int = (x * 374761393 + y * 668265263 + k * 1442695041) & 0x7fffffff
	return float(v % 1000) / 1000.0

func _draw_mine(c: Control, ctr: Vector2, s: float, hot: bool) -> void:
	var body: Color = Color(0.85, 0.30, 0.22) if hot else Color(0.16, 0.20, 0.26)
	for k in 8:
		var a: float = float(k) * TAU / 8.0
		var dir := Vector2(cos(a), sin(a))
		c.draw_line(ctr + dir * s * 0.20, ctr + dir * s * 0.46, body, s * 0.11, true)
		c.draw_circle(ctr + dir * s * 0.48, s * 0.09, body)
	c.draw_circle(ctr, s * 0.30, body)
	c.draw_circle(ctr + Vector2(-s * 0.10, -s * 0.11), s * 0.09, Color(1, 1, 1, 0.55))
	c.draw_circle(ctr, s * 0.10, accent2() if not hot else Color(1.0, 0.85, 0.35))

func _draw_buoy(c: Control, ctr: Vector2, s: float, col: Color) -> void:
	c.draw_polygon(PackedVector2Array([ctr + Vector2(-s * 0.26, s * 0.30),
		ctr + Vector2(s * 0.26, s * 0.30), ctr + Vector2(s * 0.14, -s * 0.05),
		ctr + Vector2(-s * 0.14, -s * 0.05)]), PackedColorArray([col]))
	c.draw_rect(Rect2(ctr + Vector2(-s * 0.20, s * 0.08), Vector2(s * 0.40, s * 0.10)),
		Color(1, 1, 1, 0.85))
	c.draw_line(ctr + Vector2(0, -s * 0.05), ctr + Vector2(0, -s * 0.34),
		Color(0.92, 0.88, 0.78), s * 0.08, true)
	c.draw_circle(ctr + Vector2(0, -s * 0.40), s * 0.11, accent2())
	c.draw_arc(ctr + Vector2(0, s * 0.38), s * 0.34, 0.1 * PI, 0.9 * PI, 16,
		Color(1, 1, 1, 0.55), 3.0, true)

func draw_game(c: Control) -> void:
	_layout()
	var w: float = W()
	# status panel: hull hearts, channel progress, timer
	var panel := Rect2(28.0, 100.0, w - 56.0, 66.0)
	rrect(c, panel, 22, Color(0.02, 0.14, 0.22, 0.90), Color(1, 1, 1, 0.28), 2)
	for i in 3:
		var hp := Vector2(72.0 + float(i) * 50.0, panel.get_center().y)
		if i < hull:
			c.draw_polygon(heart_points(hp, 20.0), PackedColorArray([Color(0.96, 0.38, 0.38)]))
			c.draw_circle(hp + Vector2(-6, -6), 5.0, Color(1, 1, 1, 0.65))
		else:
			c.draw_polygon(heart_points(hp, 20.0), PackedColorArray([Color(1, 1, 1, 0.16)]))
	var mid_text: String = "Channel %d tiles" % channel.size()
	if not first_done:
		mid_text = "Reveal water to begin"
	elif mode == 2:
		mid_text = "Ping: %d left (-75)" % pings
	dtext(c, mid_text, Vector2(w / 2.0 + 34.0, panel.get_center().y), 29, Color.WHITE)
	dtext(c, "◷ " + _fmt_time(game_t), Vector2(w - 100.0, panel.get_center().y), 29, accent())
	# harbour wall (left) + open sea glow (right)
	var board := Rect2(origin, Vector2(cell_px * float(cols), cell_px * float(rows)))
	rrect(c, Rect2(6.0, board.position.y - 10.0, origin.x - 18.0, board.size.y + 20.0),
		14, Color(0.30, 0.26, 0.24), Color(0.16, 0.14, 0.12), 2)
	for i in 7:
		var wy: float = board.position.y + 30.0 + float(i) * (board.size.y - 60.0) / 6.0
		c.draw_line(Vector2(14.0, wy), Vector2(origin.x - 20.0, wy),
			Color(0, 0, 0, 0.25), 4.0, true)
	rrect(c, Rect2(board.position.x + board.size.x + 12.0, board.position.y - 10.0,
		w - board.position.x - board.size.x - 18.0, board.size.y + 20.0),
		14, Color(0.10, 0.45, 0.55), Color(0.55, 0.90, 1.0, 0.6), 2)
	for i in 5:
		var sy: float = (board.position.y + 50.0 + float(i) * (board.size.y - 100.0) / 4.0
			+ sin(time_alive * 2.0 + float(i) * 1.7) * 6.0)
		c.draw_arc(Vector2(board.position.x + board.size.x + 34.0, sy), 13.0,
			0.1 * PI, 0.9 * PI, 14, Color(1, 1, 1, 0.65), 4.0, true)
	# board frame + tiles
	rrect(c, board.grow(9.0), 16, Color(0.03, 0.20, 0.30), Color(0.55, 0.90, 1.0, 0.45), 3)
	for y in rows:
		for x in cols:
			_draw_tile(c, Vector2i(x, y))
	# channel route line over marked tiles
	for p in channel.keys():
		var ctr: Vector2 = _center(p)
		for nb in _neighbours(p, false):
			if channel.has(nb):
				c.draw_line(ctr, _center(nb), Color(1.0, 0.82, 0.25, 0.85), 7.0, true)
		c.draw_circle(ctr, 8.0, accent2())
	# gate markers over the tiles
	_draw_gate(c, Vector2(origin.x - 6.0, _center(Vector2i(0, entry_y)).y), true)
	_draw_gate(c, Vector2(board.position.x + board.size.x + 6.0,
		_center(Vector2i(cols - 1, exit_y)).y), false)
	# drift ripple highlight (where a mine left from)
	for p in drift_flash.keys():
		if game_t < float(drift_flash[p]):
			var ctr2: Vector2 = _center(p)
			var rr: float = cell_px * (0.55 + 0.18 * sin(time_alive * 9.0))
			c.draw_arc(ctr2, rr, 0, TAU, 36, Color(1.0, 0.82, 0.30, 0.85), 5.0, true)
			dtext(c, "~", ctr2, 40, Color(1.0, 0.88, 0.45))
	# mode hint + buttons
	var board_bot: float = board.position.y + board.size.y
	dtext(c, ["SONAR: tap water to reveal it",
		"BUOY: mark channel / warning buoys",
		"PING: reveal a cross safely (-75)"][mode],
		Vector2(w / 2.0, board_bot + 66.0), 26, Color.WHITE)
	for i in 3:
		_draw_mode_btn(c, i)

func _draw_gate(c: Control, pos: Vector2, is_entry: bool) -> void:
	var col: Color = accent() if is_entry else accent2()
	var pulse: float = 0.5 + 0.5 * sin(time_alive * 3.6)
	c.draw_circle(pos, 17.0 + pulse * 4.0, Color(col, 0.30))
	c.draw_circle(pos, 13.0, col)
	# arrow pointing into / out of the board
	var dir: float = 1.0 if is_entry else 1.0
	c.draw_polygon(PackedVector2Array([pos + Vector2(-6.0 * dir, -8),
		pos + Vector2(8.0 * dir, 0), pos + Vector2(-6.0 * dir, 8)]),
		PackedColorArray([Color(0.03, 0.16, 0.24)]))
	var lx: float = clampf(pos.x, 48.0, W() - 48.0)
	rrect(c, Rect2(lx - 46.0, pos.y - 54.0, 92.0, 38.0), 19,
		Color(0.02, 0.12, 0.20, 0.88), Color(col, 0.7), 2)
	dtext(c, "PORT" if is_entry else "SEA", Vector2(lx, pos.y - 35.0), 25, col)

func _draw_mode_btn(c: Control, i: int) -> void:
	var rect: Rect2 = _btn_rect(i)
	var active: bool = mode == i
	var cols_btn: Array = [Color(0.07, 0.42, 0.50), Color(0.66, 0.37, 0.04),
		Color(0.45, 0.35, 0.85)]
	var base: Color = cols_btn[i] if active else Color(0.04, 0.22, 0.32, 0.94)
	rrect(c, rect, 24, base, Color(1, 1, 1, 0.80 if active else 0.32), 3 if active else 2)
	rrect(c, Rect2(rect.position + Vector2(8, 6), Vector2(rect.size.x - 16, 26)), 13,
		Color(1, 1, 1, 0.22 if active else 0.08))
	var ctr: Vector2 = rect.get_center()
	match i:
		0:
			for k in 3:
				c.draw_arc(ctr + Vector2(-58, 8), 12.0 + float(k) * 11.0,
					-0.75 * PI, -0.05 * PI, 20, Color(1, 1, 1, 0.9), 5.0, true)
			c.draw_circle(ctr + Vector2(-58, 16), 6.0, Color.WHITE)
			dtext(c, "SONAR", ctr + Vector2(28, 0), 34, Color.WHITE)
		1:
			_draw_buoy(c, ctr + Vector2(-58, 4), 56.0, Color(0.96, 0.45, 0.18))
			dtext(c, "BUOY", ctr + Vector2(28, 0), 34, Color.WHITE)
		2:
			c.draw_arc(ctr + Vector2(-58, 0), 24.0, 0, TAU, 32, Color(1, 1, 1, 0.9), 5.0, true)
			c.draw_arc(ctr + Vector2(-58, 0), 13.0, 0, TAU, 24, Color(1, 1, 1, 0.75), 4.0, true)
			c.draw_circle(ctr + Vector2(-58, 0), 5.0, accent2())
			dtext(c, "PING x%d" % pings, ctr + Vector2(30, 0), 32, Color.WHITE)

func _draw_tile(c: Control, p: Vector2i) -> void:
	var ctr: Vector2 = _center(p)
	var rect := Rect2(origin + Vector2(float(p.x) * cell_px, float(p.y) * cell_px),
		Vector2(cell_px, cell_px)).grow(-2.5)
	if revealed.has(p):
		var t: float = clampf((game_t - float(revealed_at.get(p, 0.0))) / 0.16, 0.0, 1.0)
		var r2: Rect2 = rect.grow(-(1.0 - t) * cell_px * 0.15)
		if mines.has(p):
			rrect(c, r2, 12, Color(0.45, 0.20, 0.16) if exploded.has(p)
				else Color(0.16, 0.30, 0.40),
				Color(0.95, 0.40, 0.30) if exploded.has(p) else accent(), 3)
			_draw_mine(c, ctr, cell_px * 0.86, exploded.has(p))
			return
		var water: Color = Color(0.16, 0.52, 0.66) if (p.x + p.y) % 2 == 0 \
			else Color(0.13, 0.46, 0.60)
		if channel.has(p):
			water = Color(0.20, 0.62, 0.52)
		rrect(c, r2, 12, water, Color(0.65, 0.92, 1.0, 0.55) if channel.has(p)
			else Color(0.05, 0.30, 0.42, 0.8), 3 if channel.has(p) else 2)
		# gentle wave marks
		var wob: float = sin(time_alive * 2.2 + float(p.x * 3 + p.y * 5)) * 3.0
		c.draw_arc(ctr + Vector2(-cell_px * 0.18, cell_px * 0.30 + wob), cell_px * 0.14,
			0.1 * PI, 0.9 * PI, 12, Color(1, 1, 1, 0.35), 3.5, true)
		var clue: int = _clue(p)
		if clue > 0:
			c.draw_circle(ctr + Vector2(0, -3), cell_px * 0.38,
				Color(0, 0, 0, 0.62))
			dtext(c, str(clue), ctr + Vector2(0, -3), int(cell_px * 0.52), CLUE_COLS[clue])
		elif _hash2(p.x, p.y, 9) < 0.4:
			c.draw_circle(ctr + Vector2(cell_px * 0.24, -cell_px * 0.22),
				cell_px * 0.06, Color(1, 1, 1, 0.5))
		if channel.has(p):
			_draw_buoy(c, ctr + Vector2(cell_px * 0.26, cell_px * 0.20),
				cell_px * 0.52, Color(0.96, 0.62, 0.12))
		return
	# hidden deep water
	var deep: Color = Color(0.05, 0.26, 0.40) if (p.x + p.y) % 2 == 0 \
		else Color(0.04, 0.22, 0.35)
	rrect(c, rect, 12, deep, Color(0.10, 0.42, 0.58, 0.9), 2)
	rrect(c, Rect2(rect.position + Vector2(5, 4), Vector2(rect.size.x - 10, rect.size.y * 0.30)),
		10, Color(1, 1, 1, 0.09))
	var wob2: float = sin(time_alive * 1.8 + float(p.x * 7 + p.y * 3)) * 3.0
	c.draw_arc(ctr + Vector2(0, wob2), cell_px * 0.20, 0.1 * PI, 0.9 * PI, 14,
		Color(0.55, 0.85, 1.0, 0.40), 4.0, true)
	if press_active and press_cell == p:
		rrect(c, rect, 12, Color(1, 1, 1, 0.26))
	if warned.has(p):
		_draw_buoy(c, ctr, cell_px * 0.82, Color(0.92, 0.30, 0.22))
		if finished and not mines.has(p):
			var r3: float = cell_px * 0.30
			c.draw_line(ctr + Vector2(-r3, -r3), ctr + Vector2(r3, r3),
				Color(0.95, 0.35, 0.30), 7.0, true)
			c.draw_line(ctr + Vector2(r3, -r3), ctr + Vector2(-r3, r3),
				Color(0.95, 0.35, 0.30), 7.0, true)
	elif finished and mines.has(p):
		_draw_mine(c, ctr, cell_px * 0.78, false)

# ---------------------------------------------------------------- bot
func selftest_step(i: int) -> void:
	# Bot charts the guaranteed channel: reveal its tiles, then buoy-mark
	# them gate to gate. One action every 3 steps so screenshots show
	# progressive charting and a restart does not finish instantly.
	if finished or i % 3 != 0:
		return
	if bot_queue.is_empty() and bot_stage == 0:
		bot_stage = 1
		# Order channel cells by BFS distance from the harbour gate.
		var start := Vector2i(0, entry_y)
		var dist: Dictionary = {start: 0}
		var queue: Array = [start]
		var order: Array = []
		while not queue.is_empty():
			var cur: Vector2i = queue.pop_front()
			order.append(cur)
			for nb in _neighbours(cur, false):
				if safe_path.has(nb) and not dist.has(nb):
					dist[nb] = int(dist[cur]) + 1
					queue.append(nb)
		# Only cells on some shortest route are needed; reveal all path
		# cells in BFS order, then mark them (extra marks are harmless).
		for p in order:
			if not revealed.has(p):
				bot_queue.append(["reveal", p])
		for p in order:
			bot_queue.append(["mark", p])
	if bot_queue.is_empty():
		return
	var act: Array = bot_queue.pop_front()
	var p: Vector2i = act[1]
	if str(act[0]) == "reveal":
		mode = 0
		_reveal(p)
	else:
		mode = 1
		if revealed.has(p) and not channel.has(p):
			_toggle_buoy(p)

# Menu motif (extracted verbatim from core draw_menu_art, "harbourmine" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	# sonar tile grid, a spiked mine, buoy channel running gate to gate
	var hm_tile: float = 56.0
	for hm_gy in 3:
		for hm_gx in 3:
			var hm_p: Vector2 = center + Vector2(
				(float(hm_gx) - 1.0) * hm_tile, (float(hm_gy) - 1.0) * hm_tile - 6.0)
			var hm_revealed: bool = hm_gx + hm_gy <= 2
			rrect(c, Rect2(hm_p - Vector2(hm_tile, hm_tile) * 0.46,
				Vector2(hm_tile, hm_tile) * 0.92), 12,
				Color(0.16, 0.52, 0.66) if hm_revealed else Color(0.05, 0.26, 0.40),
				Color(0.55, 0.90, 1.0, 0.55), 2)
			if hm_revealed and hm_gx + hm_gy > 0:
				dtext(c, str(hm_gx + hm_gy), hm_p, 34,
					accent() if hm_gx + hm_gy == 1 else accent2())
	var hm_mine: Vector2 = center + Vector2(hm_tile, hm_tile - 6.0)
	for hm_k in 8:
		var hm_a: float = float(hm_k) * TAU / 8.0
		var hm_dir := Vector2(cos(hm_a), sin(hm_a))
		c.draw_line(hm_mine + hm_dir * 10.0, hm_mine + hm_dir * 24.0,
			Color(0.16, 0.20, 0.26), 6.0, true)
		c.draw_circle(hm_mine + hm_dir * 26.0, 5.0, Color(0.16, 0.20, 0.26))
	c.draw_circle(hm_mine, 17.0, Color(0.16, 0.20, 0.26))
	c.draw_circle(hm_mine + Vector2(-6, -6), 5.0, Color(1, 1, 1, 0.55))
	c.draw_circle(hm_mine, 6.0, accent2())
	# channel route: dashed-feel line + buoys from port to sea
	var hm_route: Array = [center + Vector2(-118, 34), center + Vector2(-56, 50),
		center + Vector2(0, 50), center + Vector2(56, -6), center + Vector2(118, -22)]
	for hm_i in range(hm_route.size() - 1):
		c.draw_line(hm_route[hm_i], hm_route[hm_i + 1],
			Color(1.0, 0.82, 0.25, 0.90), 7.0, true)
	for hm_i in hm_route.size():
		var hm_bp: Vector2 = hm_route[hm_i]
		c.draw_polygon(PackedVector2Array([hm_bp + Vector2(-13, 12),
			hm_bp + Vector2(13, 12), hm_bp + Vector2(7, -6), hm_bp + Vector2(-7, -6)]),
			PackedColorArray([Color(0.96, 0.55, 0.12)]))
		c.draw_rect(Rect2(hm_bp + Vector2(-10, 2), Vector2(20, 5)),
			Color(1, 1, 1, 0.90))
		c.draw_circle(hm_bp + Vector2(0, -14), 6.0, accent2())
	# sonar arcs sweeping from the port gate
	for hm_k in 3:
		c.draw_arc(center + Vector2(-118, -72), 18.0 + float(hm_k) * 17.0
			+ sin(time_alive * 3.0) * 3.0, -0.75 * PI, 0.05 * PI, 24,
			Color(accent(), 0.85 - float(hm_k) * 0.22), 5.0, true)
	c.draw_circle(center + Vector2(-118, -64), 7.0, accent())
	c.draw_polygon(star_points(center + Vector2(104, -92), 17, 8),
		PackedColorArray([accent2()]))
