# Harbour Slide Puzzle — sliding-tile harbour: boats and cargo slide only
# through the water channel (never across stone quays) into open water.
# Every level is scrambled backwards from its solved state with legal
# slides, so it is always solvable; par is the scramble length.
extends "res://scripts/core.gd"

const COLS := 6
const ROWS := 7
# Pattern legend: # stone quay (fixed land), . cargo on water, c crate,
# o open water (empty), A-D boat solved on its matching dock.
const PATTERNS: Array = [
	["A..#c.", ".#....", "..##.o", "c...#.", ".##...", "....#c", "o..#.B"],
	["#A..c#", "..##..", "c....o", ".##.#.", "....c.", "o.##..", "#c..B#"],
	["A.#..c", "..#.#.", "c...o.", ".###..", "....#.", "o#.c..", "C..#.B"],
	["#A.c.#", "..##..", "o....c", ".####.", "c....o", "..##..", "#B.cC#"],
	["A..c.B", ".##.#.", "c.o...", "..###c", "...o#.", ".#.c..", "C.#..D"],
	["#A..B#", "c.##.c", "..o...", ".####.", "...o..", "c.##.c", "#C..D#"],
]
const DIRS: Array = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]

var land: Dictionary = {}        # Vector2i -> true
var docks: Dictionary = {}       # Vector2i -> boat colour 0..3
var tiles: Dictionary = {}       # Vector2i -> code (10..13 boats, 20..23 cargo)
var empties: Array = []          # Array[Vector2i] open-water cells
var boats_total: int = 0
var moves: int = 0
var move_limit: int = 52
var par: int = 34
var history: Array = []          # past moves {from, to} for undo
var solution: Array = []         # stack of moves back to solved (top = back)
var docked_bonus: Dictionary = {}  # colour -> true once its dock bonus paid
var anim: Dictionary = {}        # {code, from, to, t} sliding tile, empty = none
var cell: float = 110.0
var origin := Vector2.ZERO
var undo_rect := Rect2()
var press_cell := Vector2i(-1, -1)
var press_pos := Vector2.ZERO
var swipe_done: bool = false
var boat_cols: Array[Color] = [Color(0.96, 0.36, 0.34), Color(0.20, 0.82, 0.78),
	Color(1.0, 0.72, 0.26), Color(0.72, 0.50, 1.0)]

func game_config() -> Dictionary:
	return {
		"title": "Harbour Slide Puzzle",
		"subtitle": "Slide every boat home to its dock.",
		"howto": "Tap a boat or cargo tile next to open water to slide it into the gap. Tiles can only travel through the water channel — stone quays block the way, so plan your route around them.\n\nDock every boat at the pier flying its matching colour flag before your moves run out. Beating par earns a bonus.\n\nUndo rewinds your last slide as often as you like. Restart any time from the pause menu.",
		"hint": "Tap a tile next to open water to slide it",
		"motif": "boat",
		"has_levels": true,
		"bg_top": Color(0.027, 0.165, 0.247), "bg_bot": Color(0.043, 0.310, 0.369),
		"accent": Color(1.0, 0.72, 0.30), "accent2": Color(0.25, 0.85, 0.75),
		"panel": Color(0.039, 0.204, 0.282, 0.94),
	}

func _layout() -> void:
	cell = minf((W() - 32.0) / float(COLS), (H() * 0.645) / float(ROWS))
	origin = Vector2((W() - cell * COLS) / 2.0, maxf(146.0, H() * 0.115))
	undo_rect = Rect2(28.0, H() - 168.0, 196.0, 84.0)

func _center(p: Vector2i) -> Vector2:
	return origin + Vector2((float(p.x) + 0.5) * cell, (float(p.y) + 0.5) * cell)

func _cell_rect(p: Vector2i) -> Rect2:
	return Rect2(origin + Vector2(float(p.x) * cell, float(p.y) * cell), Vector2(cell, cell))

func _is_boat(code: int) -> bool:
	return code >= 10 and code <= 13

func reset_game() -> void:
	_layout()
	var pattern_idx: int = (level - 1) % PATTERNS.size()
	var cycle: int = (level - 1) / PATTERNS.size()
	var target_len: int = mini(34 + cycle * 2 + pattern_idx, 40)
	# Try a few deterministic scrambles, keep the best (all boats undocked,
	# most displaced). Reverse-scrambling guarantees a solution exists.
	var best: Dictionary = {}
	var best_rank: int = -1
	for attempt in 14:
		var result: Dictionary = _scramble(pattern_idx, target_len, attempt)
		var rank: int = int(result["rank"])
		if rank > best_rank:
			best_rank = rank
			best = result
		if rank >= 100 + boats_total + 2:
			break
	land = best["land"]
	docks = best["docks"]
	tiles = best["tiles"]
	empties = best["empties"]
	solution = best["solution"]
	par = solution.size()
	move_limit = par + 18
	moves = 0
	history.clear()
	docked_bonus.clear()
	anim.clear()
	press_cell = Vector2i(-1, -1)

# Build the solved harbour, then slide tiles legally target_len+ times.
# Returns the scrambled state plus the recorded solution stack.
func _scramble(pattern_idx: int, target_len: int, attempt: int) -> Dictionary:
	var rows: Array = PATTERNS[pattern_idx]
	var l_land: Dictionary = {}
	var l_docks: Dictionary = {}
	var l_tiles: Dictionary = {}
	var l_empties: Array = []
	boats_total = 0
	for y in ROWS:
		var row: String = str(rows[y])
		for x in COLS:
			var ch: String = row.substr(x, 1)
			var p := Vector2i(x, y)
			if ch == "#":
				l_land[p] = true
			elif ch == "o":
				l_empties.append(p)
			elif ch >= "A" and ch <= "D":
				var colour: int = ch.unicode_at(0) - 65
				l_docks[p] = colour
				l_tiles[p] = 10 + colour
				boats_total += 1
			elif ch == "c":
				l_tiles[p] = 20
			else:
				l_tiles[p] = 20 + ((x * 7 + y * 13 + level) % 4)
	var r := RandomNumberGenerator.new()
	r.seed = 1700 + level * 977 + attempt * 7919
	var scramble_moves: Array = []
	var last_from := Vector2i(-9, -9)
	var last_to := Vector2i(-9, -9)
	var guard: int = 0
	while scramble_moves.size() < target_len + 6 and guard < 300:
		guard += 1
		# Stop once long enough and every boat is off its dock.
		if scramble_moves.size() >= target_len and _docked_in(l_tiles, l_docks) == 0:
			break
		var cand_from: Array = []
		var cand_to: Array = []
		var cand_w: Array = []
		var total_w: float = 0.0
		for e in l_empties:
			var empty_cell: Vector2i = e
			for d in DIRS:
				var t: Vector2i = empty_cell + d
				if not l_tiles.has(t):
					continue
				if t == last_to and empty_cell == last_from:
					continue  # avoid immediately undoing the last slide
				var code: int = int(l_tiles[t])
				var w: float = 1.0
				if _is_boat(code):
					w = 14.0
					if l_docks.has(t) and int(l_docks[t]) == code - 10:
						w = 60.0  # pull docked boats out first
					elif l_docks.has(empty_cell) and int(l_docks[empty_cell]) == code - 10:
						w = 0.15  # rarely slide a boat back onto its dock
				else:
					# Cargo slides that bring open water nearer a docked
					# boat help free it; slides away are discouraged.
					var d_old: int = 99
					var d_new: int = 99
					for bp in l_tiles.keys():
						var bcode: int = int(l_tiles[bp])
						if _is_boat(bcode) and l_docks.has(bp) and int(l_docks[bp]) == bcode - 10:
							d_old = mini(d_old, absi(empty_cell.x - bp.x) + absi(empty_cell.y - bp.y))
							d_new = mini(d_new, absi(t.x - bp.x) + absi(t.y - bp.y))
					if d_new < d_old:
						w = 7.0
					elif d_new > d_old and d_old < 99:
						w = 0.35
				cand_from.append(t)
				cand_to.append(empty_cell)
				cand_w.append(w)
				total_w += w
		if cand_from.is_empty():
			# Pocketed open water: allow the reverse slide as a fallback.
			if last_from.x < 0:
				break
			cand_from.append(last_to)
			cand_to.append(last_from)
			cand_w.append(1.0)
			total_w = 1.0
		var pick: float = r.randf() * total_w
		var chosen: int = cand_from.size() - 1
		for i in cand_from.size():
			pick -= float(cand_w[i])
			if pick <= 0.0:
				chosen = i
				break
		var from: Vector2i = cand_from[chosen]
		var to: Vector2i = cand_to[chosen]
		l_tiles[to] = l_tiles[from]
		l_tiles.erase(from)
		l_empties[l_empties.find(to)] = from
		scramble_moves.append({"from": from, "to": to})
		last_from = from
		last_to = to
	# Solution stack: inverses of the scramble, top (back) applied first.
	var sol: Array = []
	for m in scramble_moves:
		sol.append({"from": m["to"], "to": m["from"]})
	var docked: int = _docked_in(l_tiles, l_docks)
	var disp: int = 0
	for bp in l_tiles.keys():
		var bcode: int = int(l_tiles[bp])
		if _is_boat(bcode):
			for dp in l_docks.keys():
				if int(l_docks[dp]) == bcode - 10:
					disp += absi(bp.x - dp.x) + absi(bp.y - dp.y)
	var rank: int = disp
	if docked == 0:
		rank += 100
	return {"land": l_land, "docks": l_docks, "tiles": l_tiles,
		"empties": l_empties, "solution": sol, "rank": rank}

func _docked_in(t: Dictionary, d: Dictionary) -> int:
	var n: int = 0
	for p in t.keys():
		var code: int = int(t[p])
		if _is_boat(code) and d.has(p) and int(d[p]) == code - 10:
			n += 1
	return n

func docked_count() -> int:
	return _docked_in(tiles, docks)

func _empty_near(p: Vector2i) -> Vector2i:
	for d in DIRS:
		var n: Vector2i = p + d
		if empties.has(n):
			return n
	return Vector2i(-1, -1)

# Apply one legal slide (tile at `from` into open water at `to`).
func _slide(from: Vector2i, to: Vector2i, is_undo: bool = false) -> bool:
	if not anim.is_empty() or not tiles.has(from) or not empties.has(to):
		return false
	if absi(from.x - to.x) + absi(from.y - to.y) != 1:
		return false
	var code: int = int(tiles[from])
	tiles[to] = code
	tiles.erase(from)
	empties[empties.find(to)] = from
	anim = {"code": code, "from": from, "to": to, "t": 0.0}
	# Keep the recorded solution valid whatever the player does: playing
	# the solution's next move pops it, any other move pushes its inverse.
	if not solution.is_empty():
		var top: Dictionary = solution[solution.size() - 1]
		if top["from"] == from and top["to"] == to:
			solution.pop_back()
		else:
			solution.append({"from": to, "to": from})
	if is_undo:
		moves = maxi(0, moves - 1)
		score = maxi(0, score - 5)
		_update_hud()
		sfx("tap", 0.85)
	else:
		moves += 1
		history.append({"from": from, "to": to})
		add_score(5, _center(to) + Vector2(0, -cell * 0.42), Color(0.75, 0.95, 1.0))
		if _is_boat(code):
			sfx("select", 0.95)
			buzz(14)
			if docks.has(to) and int(docks[to]) == code - 10 and not docked_bonus.has(code - 10):
				docked_bonus[code - 10] = true
				add_score(120, _center(to) + Vector2(0, -cell * 0.55), boat_cols[code - 10])
				popup(_center(to) + Vector2(0, -cell * 0.85), "Docked!", boat_cols[code - 10])
				burst(_center(to), boat_cols[code - 10], 22, 280.0)
				sfx("success", 1.05)
		else:
			sfx("bounce", 0.75)
	return true

func _undo() -> void:
	if history.is_empty() or not anim.is_empty():
		sfx("tap", 0.6)
		return
	var m: Dictionary = history[history.size() - 1]
	history.pop_back()
	if not _slide(m["to"], m["from"], true):
		history.append(m)

func press(pos: Vector2) -> void:
	_layout()
	press_pos = pos
	swipe_done = false
	press_cell = Vector2i(-1, -1)
	if undo_rect.has_point(pos):
		_undo()
		return
	var gx: int = int(floor((pos.x - origin.x) / cell))
	var gy: int = int(floor((pos.y - origin.y) / cell))
	if gx < 0 or gy < 0 or gx >= COLS or gy >= ROWS:
		return
	press_cell = Vector2i(gx, gy)
	if tiles.has(press_cell):
		var target: Vector2i = _empty_near(press_cell)
		if target.x >= 0:
			_slide(press_cell, target)
			swipe_done = true
		else:
			sfx("tap", 0.65)
			do_shake(2.5)

func drag(pos: Vector2, _rel: Vector2) -> void:
	if swipe_done or press_cell.x < 0 or not tiles.has(press_cell):
		return
	var d: Vector2 = pos - press_pos
	if d.length() < 42.0:
		return
	var dir := Vector2i(1, 0) if absf(d.x) > absf(d.y) else Vector2i(0, 1)
	if (absf(d.x) > absf(d.y) and d.x < 0.0) or (absf(d.x) <= absf(d.y) and d.y < 0.0):
		dir = -dir
	if empties.has(press_cell + dir):
		_slide(press_cell, press_cell + dir)
	swipe_done = true

func release(_pos: Vector2) -> void:
	press_cell = Vector2i(-1, -1)

func tick_game(delta: float) -> void:
	if anim.is_empty():
		return
	anim["t"] = float(anim["t"]) + delta / 0.16
	if float(anim["t"]) >= 1.0:
		anim.clear()
		_check_end()

func _check_end() -> void:
	if state != ST_PLAYING:
		return
	if docked_count() >= boats_total:
		var left: int = maxi(0, move_limit - moves)
		var par_bonus: int = mini(400, maxi(0, par - moves) * 20)
		add_score(300 + left * 15 + par_bonus, Vector2(W() / 2.0, origin.y + cell * 2.0), accent())
		game_over(true, "Every boat docked in %d moves (par %d)." % [moves, par])
	elif moves >= move_limit:
		game_over(false, "Out of moves with %d of %d boats docked. Undo is free — try a new route!" % [docked_count(), boats_total])

func hud_text() -> String:
	return "Lv %d  Boats %d/%d" % [level, docked_count(), boats_total]

# ---------------------------------------------------------------- drawing
func _draw_symbol(c: Control, center: Vector2, colour: int, s: float, col: Color) -> void:
	match colour:
		0: c.draw_polygon(star_points(center, s, s * 0.48), PackedColorArray([col]))
		1: c.draw_circle(center, s * 0.72, col)
		2: c.draw_polygon(PackedVector2Array([center + Vector2(0, -s),
			center + Vector2(s * 0.9, s * 0.8), center + Vector2(-s * 0.9, s * 0.8)]),
			PackedColorArray([col]))
		_: c.draw_polygon(heart_points(center, s * 1.15), PackedColorArray([col]))

func _draw_boat(c: Control, center: Vector2, colour: int, s: float) -> void:
	var col: Color = boat_cols[colour]
	var bob: float = sin(time_alive * 2.4 + center.x * 0.02 + center.y * 0.015) * s * 0.03
	var p: Vector2 = center + Vector2(0, bob)
	# wake
	c.draw_arc(p + Vector2(0, s * 0.34), s * 0.42, 0.15 * PI, 0.85 * PI, 20,
		Color(1, 1, 1, 0.35), 3.0, true)
	# sail + mast
	c.draw_line(p + Vector2(0, s * 0.18), p + Vector2(0, -s * 0.46), Color(0.35, 0.22, 0.12), 5.0, true)
	c.draw_polygon(PackedVector2Array([p + Vector2(s * 0.05, -s * 0.44),
		p + Vector2(s * 0.05, s * 0.10), p + Vector2(s * 0.40, s * 0.10)]),
		PackedColorArray([Color(0.98, 0.97, 0.92)]))
	c.draw_polygon(PackedVector2Array([p + Vector2(-s * 0.05, -s * 0.36),
		p + Vector2(-s * 0.05, s * 0.10), p + Vector2(-s * 0.32, s * 0.10)]),
		PackedColorArray([col.lightened(0.25)]))
	_draw_symbol(c, p + Vector2(s * 0.17, -s * 0.10), colour, s * 0.13, col)
	# pennant
	var wave: float = sin(time_alive * 6.0 + center.x * 0.05) * s * 0.03
	c.draw_polygon(PackedVector2Array([p + Vector2(0, -s * 0.46),
		p + Vector2(s * 0.26, -s * 0.40 + wave), p + Vector2(0, -s * 0.33)]),
		PackedColorArray([col]))
	# hull
	c.draw_polygon(PackedVector2Array([p + Vector2(-s * 0.46, s * 0.14),
		p + Vector2(s * 0.46, s * 0.14), p + Vector2(s * 0.32, s * 0.42),
		p + Vector2(-s * 0.32, s * 0.42)]), PackedColorArray([col.darkened(0.12)]))
	c.draw_line(p + Vector2(-s * 0.46, s * 0.14), p + Vector2(s * 0.46, s * 0.14),
		Color(1, 1, 1, 0.75), 4.0, true)

func _draw_cargo(c: Control, center: Vector2, code: int, s: float) -> void:
	var bob: float = sin(time_alive * 2.0 + center.x * 0.03) * s * 0.015
	var p: Vector2 = center + Vector2(0, bob)
	match code:
		20:  # crate
			var r := Rect2(p - Vector2(s * 0.34, s * 0.30), Vector2(s * 0.68, s * 0.60))
			rrect(c, r, 8, Color(0.72, 0.50, 0.28), Color(0.45, 0.30, 0.16), 3)
			c.draw_line(r.position, r.position + r.size, Color(0.45, 0.30, 0.16, 0.8), 4.0, true)
			c.draw_line(r.position + Vector2(r.size.x, 0), r.position + Vector2(0, r.size.y),
				Color(0.45, 0.30, 0.16, 0.8), 4.0, true)
		21:  # barrel
			rrect(c, Rect2(p - Vector2(s * 0.27, s * 0.34), Vector2(s * 0.54, s * 0.68)), 16,
				Color(0.55, 0.36, 0.20), Color(0.34, 0.21, 0.11), 3)
			for fy in [-0.18, 0.0, 0.18]:
				c.draw_line(p + Vector2(-s * 0.27, s * fy), p + Vector2(s * 0.27, s * fy),
					Color(0.30, 0.32, 0.38), 5.0, true)
		22:  # buoy
			c.draw_circle(p, s * 0.30, Color(0.92, 0.45, 0.30))
			c.draw_arc(p, s * 0.30, 0, TAU, 28, Color(1, 1, 1, 0.85), 6.0, true)
			c.draw_circle(p, s * 0.13, Color(0.98, 0.96, 0.90))
			c.draw_circle(p + Vector2(0, -s * 0.34), s * 0.07,
				Color(1.0, 0.85, 0.4, 0.55 + 0.45 * sin(time_alive * 4.0 + center.x)))
		_:  # sack
			c.draw_circle(p + Vector2(0, s * 0.08), s * 0.32, Color(0.78, 0.68, 0.48))
			c.draw_polygon(PackedVector2Array([p + Vector2(-s * 0.14, -s * 0.16),
				p + Vector2(s * 0.14, -s * 0.16), p + Vector2(0, -s * 0.38)]),
				PackedColorArray([Color(0.66, 0.55, 0.36)]))
			c.draw_line(p + Vector2(-s * 0.16, -s * 0.14), p + Vector2(s * 0.16, -s * 0.14),
				Color(0.45, 0.34, 0.20), 4.0, true)

func draw_game(c: Control) -> void:
	_layout()
	dtext(c, "Dock every boat at its matching flag", Vector2(W() / 2.0, origin.y - 26.0),
		27, Color(1, 1, 1, 0.88), false)
	# harbour board base
	rrect(c, Rect2(origin - Vector2(10, 10), Vector2(cell * COLS + 20, cell * ROWS + 20)), 22,
		Color(0.03, 0.20, 0.30, 0.85), Color(1, 1, 1, 0.25), 2)
	for y in ROWS:
		for x in COLS:
			var p := Vector2i(x, y)
			var rect: Rect2 = _cell_rect(p).grow(-2.5)
			if land.has(p):
				rrect(c, rect, 12, Color(0.42, 0.44, 0.48), Color(0.28, 0.30, 0.34), 2)
				# cobbles + occasional lamp
				for i in 4:
					var h1: int = (x * 31 + y * 57 + i * 17) % 70
					var h2: int = (x * 43 + y * 29 + i * 23) % 70
					c.draw_circle(rect.position + Vector2(14.0 + float(h1) / 70.0 * (rect.size.x - 28.0),
						14.0 + float(h2) / 70.0 * (rect.size.y - 28.0)), 5.0, Color(1, 1, 1, 0.13))
				if (x + y * 3) % 5 == 0:
					var lp: Vector2 = _center(p)
					c.draw_line(lp + Vector2(0, cell * 0.30), lp + Vector2(0, -cell * 0.22),
						Color(0.16, 0.17, 0.20), 5.0, true)
					c.draw_circle(lp + Vector2(0, -cell * 0.28), 9.0,
						Color(1.0, 0.85, 0.45, 0.75 + 0.25 * sin(time_alive * 3.0 + float(x + y))))
			else:
				var shade: float = 0.05 if (x + y) % 2 == 0 else 0.0
				rrect(c, rect, 12, Color(0.05 + shade, 0.42 + shade, 0.58 + shade),
					Color(1, 1, 1, 0.10), 1)
				# drifting wave marks
				var wy: float = rect.position.y + rect.size.y * (0.30 + 0.12 * float((x + y) % 3))
				var wx: float = rect.position.x + 12.0 + fmod(time_alive * 14.0 + float(x * 37 + y * 19), rect.size.x - 44.0)
				c.draw_arc(Vector2(wx, wy), 11.0, PI * 1.08, PI * 1.92, 12, Color(1, 1, 1, 0.30), 3.0, true)
				if docks.has(p):
					var colour: int = int(docks[p])
					var col: Color = boat_cols[colour]
					# wooden pier planks along the top of the dock cell
					for i in 3:
						var py: float = rect.position.y + 6.0 + float(i) * 13.0
						c.draw_line(Vector2(rect.position.x + 6, py),
							Vector2(rect.position.x + rect.size.x - 6, py), Color(0.55, 0.38, 0.22, 0.9), 7.0, true)
					c.draw_arc(_center(p) + Vector2(0, cell * 0.10), cell * 0.40, 0, TAU, 36,
						Color(col, 0.85), 5.0, true)
					# flag pole + flag
					var fp: Vector2 = rect.position + Vector2(rect.size.x - 16.0, 8.0)
					c.draw_line(fp, fp + Vector2(0, cell * 0.42), Color(0.30, 0.20, 0.12), 4.0, true)
					var wave: float = sin(time_alive * 5.0 + float(x)) * 3.0
					c.draw_polygon(PackedVector2Array([fp, fp + Vector2(-30, 9 + wave),
						fp + Vector2(0, 20)]), PackedColorArray([col]))
					_draw_symbol(c, rect.position + Vector2(20, 20), colour, 11.0, Color(1, 1, 1, 0.9))
	# open-water ripples
	for e in empties:
		var ctr: Vector2 = _center(e)
		var pulse: float = 0.5 + 0.5 * sin(time_alive * 3.2 + ctr.x * 0.02)
		c.draw_arc(ctr, cell * (0.20 + 0.07 * pulse), 0, TAU, 28, Color(1, 1, 1, 0.35 + 0.30 * pulse), 3.5, true)
		c.draw_arc(ctr, cell * 0.11, 0, TAU, 22, Color(1, 1, 1, 0.30), 3.0, true)
	# tiles (the sliding one is drawn interpolated on top)
	var anim_to := Vector2i(-1, -1)
	if not anim.is_empty():
		anim_to = anim["to"]
	for p in tiles.keys():
		if p == anim_to:
			continue
		var code: int = int(tiles[p])
		if _is_boat(code):
			_draw_boat(c, _center(p), code - 10, cell)
		else:
			_draw_cargo(c, _center(p), code, cell)
		# highlight tiles that can slide right now
		if anim.is_empty() and _empty_near(p).x >= 0:
			var a: float = 0.35 + 0.25 * sin(time_alive * 4.0)
			rrect(c, _cell_rect(p).grow(-5.0), 14, Color(1, 1, 1, 0.05), Color(1, 1, 1, a), 3)
	if not anim.is_empty():
		var t: float = clampf(float(anim["t"]), 0.0, 1.0)
		var eased: float = t * t * (3.0 - 2.0 * t)
		var pos: Vector2 = _center(anim["from"]).lerp(_center(anim["to"]), eased)
		var code2: int = int(anim["code"])
		if _is_boat(code2):
			_draw_boat(c, pos, code2 - 10, cell)
		else:
			_draw_cargo(c, pos, code2, cell)
	# bottom controls: undo + moves/par readout
	var can_undo: bool = not history.is_empty()
	rrect(c, undo_rect, 24, Color(0.16, 0.42, 0.62) if can_undo else Color(0.30, 0.36, 0.42),
		Color(1, 1, 1, 0.55), 2)
	dtext(c, "↩ Undo", undo_rect.get_center(), 34, Color(1, 1, 1, 1.0 if can_undo else 0.55))
	var info_rect := Rect2(240.0, H() - 168.0, W() - 268.0, 84.0)
	rrect(c, info_rect, 24, panel_col(), Color(1, 1, 1, 0.30), 2)
	dtext(c, "Moves %d / %d" % [moves, move_limit], info_rect.get_center() + Vector2(0, -18), 32, ink())
	dtext(c, "Par %d  •  Boats %d/%d" % [par, docked_count(), boats_total],
		info_rect.get_center() + Vector2(0, 20), 26, accent2(), false)
	# move-limit warning tint
	if move_limit - moves <= 5 and state == ST_PLAYING:
		dtext(c, "%d moves left!" % (move_limit - moves), Vector2(W() / 2.0, H() - 196.0),
			28, Color(1.0, 0.62, 0.55))

func draw_menu_art(c: Control) -> void:
	var center := Vector2(W() * 0.5, H() * 0.365)
	c.draw_circle(center, 118.0, Color(accent(), 0.16))
	c.draw_circle(center, 92.0, Color(accent2(), 0.20))
	c.draw_arc(center, 118.0, 0, TAU, 48, Color(1, 1, 1, 0.35), 3.0, true)
	# water + quay blocks
	for i in 3:
		var wy: float = center.y + 52.0 + float(i) * 22.0
		c.draw_arc(Vector2(center.x - 70.0 + float(i) * 62.0, wy), 26.0, PI * 1.05, PI * 1.95, 16,
			Color(0.45, 0.90, 1.0, 0.65), 5.0, true)
	rrect(c, Rect2(center + Vector2(-128, 30), Vector2(52, 52)), 10, Color(0.42, 0.44, 0.48),
		Color(1, 1, 1, 0.4), 2)
	rrect(c, Rect2(center + Vector2(78, 30), Vector2(52, 52)), 10, Color(0.42, 0.44, 0.48),
		Color(1, 1, 1, 0.4), 2)
	_draw_boat(c, center + Vector2(-6, -6), 0, 150.0)
	_draw_cargo(c, center + Vector2(-102, 56), 20, 74.0)
	_draw_cargo(c, center + Vector2(104, 56), 21, 74.0)
	# dock flag
	var fp: Vector2 = center + Vector2(96, -84)
	c.draw_line(fp, fp + Vector2(0, 62), Color(0.30, 0.20, 0.12), 5.0, true)
	c.draw_polygon(PackedVector2Array([fp, fp + Vector2(-40, 12), fp + Vector2(0, 26)]),
		PackedColorArray([boat_cols[0]]))

func selftest_step(i: int) -> void:
	# Bot: replay the recorded solution one slide every 6 steps, so the
	# boats visibly work their way home and dock late in the run.
	if i % 6 != 0 or not anim.is_empty() or solution.is_empty():
		return
	var m: Dictionary = solution[solution.size() - 1]
	_slide(m["from"], m["to"])
