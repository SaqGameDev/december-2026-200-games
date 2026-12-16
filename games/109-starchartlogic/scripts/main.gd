# Star Chart Logic — chart hidden black holes from gravitational totals.
# This is NOT neighbour-count deduction: the number on each edge counts
# the black holes in that whole row or column, and the badge on each
# coloured nebula counts the holes inside that nebula. Surveyed stars
# are known safe. No two black holes touch side-to-side. Every chart is
# generated, then checked with a backtracking solver: extra stars are
# surveyed until exactly one arrangement fits every total, so each
# chart is provably solvable by pure deduction. Mark every hole, then
# press CHART IT — a wrong chart costs one of three hull plates and
# reports how many marks were right. A small stock of probes can
# confirm a doubtful cell outright.
extends "res://scripts/core.gd"

var n: int = 5
var holes_total: int = 4
var region_count: int = 5
var probes: int = 3
var hull: int = 3
var holes: Dictionary = {}        # Vector2i -> true
var region_of: Dictionary = {}    # Vector2i -> region id
var row_total: Array = []
var col_total: Array = []
var reg_total: Array = []
var reg_badge: Dictionary = {}    # region id -> Vector2i badge cell
var surveyed: Dictionary = {}     # Vector2i -> true (known safe star)
var marked: Dictionary = {}       # Vector2i -> true (player mark)
var confirmed: Dictionary = {}    # Vector2i -> true (probed hole)
var mode_probe: bool = false
var finished: bool = false
var game_t: float = 0.0
var cell_px: float = 90.0
var origin := Vector2.ZERO
var press_cell := Vector2i(-1, -1)
var press_t: float = 0.0
var press_active: bool = false
var long_done: bool = false
var bot_stage: int = 0
var popup_n: int = 0
# solver scratch state
var _sol_list: Array = []
var _sol_col_left: Array = []
var _sol_reg_left: Array = []
var _sol_chosen: Array = []
var _sol_row_opts: Array = []
var _sol_reg_cap: Array = []

const NEBULA: Array = [
	Color(0.16, 0.20, 0.46), Color(0.32, 0.14, 0.44), Color(0.10, 0.34, 0.42),
	Color(0.42, 0.16, 0.30), Color(0.14, 0.38, 0.30), Color(0.36, 0.26, 0.12),
	Color(0.20, 0.16, 0.52), Color(0.44, 0.24, 0.14), Color(0.12, 0.28, 0.52),
	Color(0.30, 0.40, 0.16), Color(0.46, 0.14, 0.42), Color(0.16, 0.44, 0.44),
]

func game_config() -> Dictionary:
	return {
		"title": "Star Chart Logic",
		"subtitle": "Deduce the black holes from gravity totals!",
		"howto": "Black holes hide on the star chart. The number at the end of each row and column counts the black holes in that whole line. The small badge on each coloured nebula counts the holes inside that nebula. Bright surveyed stars are known safe, and no two black holes ever touch side-to-side.\n\nTap a cell to mark or unmark a suspected hole. Edge and badge numbers turn green when your marks match their total, red when you have too many. When every hole is marked, press CHART IT. A wrong chart costs one of three hull plates and tells you how many marks were right.\n\nStuck on a cell? Switch to PROBE (or long-press) to spend one of your few probes and learn the truth about that cell. Every chart has exactly one solution that fits all the totals. Charts grow from 5x5 to 8x8 with more holes as levels rise.",
		"hint": "Match every edge and nebula total",
		"motif": "starchart",
		"has_levels": true,
		"bg_top": Color(0.043, 0.063, 0.188), "bg_bot": Color(0.106, 0.059, 0.227),
		"accent": Color(1.0, 0.784, 0.341), "accent2": Color(0.302, 0.847, 1.0),
		"panel": Color(0.07, 0.09, 0.24, 0.94),
	}

func reset_game() -> void:
	n = mini(5 + (level - 1) / 2, 8)
	holes_total = mini(n - 1 + (level - 1) / 3, 11)
	region_count = int(round(float(n * n) / 5.5))
	probes = 3 + (1 if level >= 7 else 0)
	hull = 3
	marked.clear()
	confirmed.clear()
	mode_probe = false
	finished = false
	game_t = 0.0
	press_active = false
	bot_stage = 0
	popup_n = 0
	_generate()
	_layout()

func _layout() -> void:
	cell_px = minf(minf((W() - 150.0) / float(n), (H() - 552.0) / float(n)), 104.0)
	origin = Vector2((W() - cell_px * float(n)) / 2.0 + 34.0, 252.0)

func _center(p: Vector2i) -> Vector2:
	return origin + Vector2((float(p.x) + 0.5) * cell_px, (float(p.y) + 0.5) * cell_px)

func _in_bounds(p: Vector2i) -> bool:
	return p.x >= 0 and p.y >= 0 and p.x < n and p.y < n

# ------------------------------------------------------------ generation
func _generate() -> void:
	# Try layouts until one becomes unique within a modest number of
	# extra surveyed stars; the final attempt reveals as many as needed,
	# which always terminates (surveying every safe cell is unique).
	for attempt in 40:
		_partition()
		if not _place_holes():
			continue
		_compute_totals()
		surveyed.clear()
		var safe: Array = []
		for y in n:
			for x in n:
				var p := Vector2i(x, y)
				if not holes.has(p):
					safe.append(p)
		_shuffle(safe)
		for i in mini(3, safe.size()):
			surveyed[safe[i]] = true
		var extra: int = 0
		var cap: int = int(float(n * n) * 0.45)
		while true:
			var sols: Array = _solve(2)
			if sols.size() == 1:
				_compute_badges()
				return
			if sols.is_empty():
				break
			if extra >= cap and attempt < 39:
				break
			# Survey a cell where an alternative solution puts a hole
			# but the true chart is safe — this kills that alternative.
			var alt: Array = sols[0]
			if _same_set(alt, holes):
				alt = sols[1]
			var diff: Array = []
			for p in alt:
				if not holes.has(p) and not surveyed.has(p):
					diff.append(p)
			if diff.is_empty():
				break
			surveyed[diff[rng.randi() % diff.size()]] = true
			extra += 1
	_compute_badges()

func _shuffle(a: Array) -> void:
	for i in range(a.size() - 1, 0, -1):
		var j: int = rng.randi() % (i + 1)
		var tmp: Variant = a[i]
		a[i] = a[j]
		a[j] = tmp

func _same_set(arr: Array, dict: Dictionary) -> bool:
	if arr.size() != dict.size():
		return false
	for p in arr:
		if not dict.has(p):
			return false
	return true

func _partition() -> void:
	# Grow contiguous nebulae from random seeds, favouring small ones.
	region_of.clear()
	var cells: Array = []
	for y in n:
		for x in n:
			cells.append(Vector2i(x, y))
	_shuffle(cells)
	var sizes: Array = []
	for r in region_count:
		region_of[cells[r]] = r
		sizes.append(1)
	while region_of.size() < n * n:
		var cand: Array = []
		for r in region_count:
			var frontier: Array = []
			for p in region_of.keys():
				if int(region_of[p]) != r:
					continue
				for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
					var q: Vector2i = p + d
					if _in_bounds(q) and not region_of.has(q) and not frontier.has(q):
						frontier.append(q)
			if not frontier.is_empty():
				cand.append([int(sizes[r]), r, frontier])
		cand.sort_custom(func(a: Array, b: Array) -> bool: return int(a[0]) < int(b[0]))
		var pick: Array = cand[rng.randi() % mini(3, cand.size())]
		var fr: Array = pick[2]
		region_of[fr[rng.randi() % fr.size()]] = int(pick[1])
		sizes[int(pick[1])] = int(sizes[int(pick[1])]) + 1

func _place_holes() -> bool:
	holes.clear()
	var cells: Array = []
	for y in n:
		for x in n:
			cells.append(Vector2i(x, y))
	_shuffle(cells)
	for p in cells:
		var touches: bool = false
		for h in holes.keys():
			if absi(p.x - h.x) + absi(p.y - h.y) == 1:
				touches = true
				break
		if touches:
			continue
		holes[p] = true
		if holes.size() >= holes_total:
			break
	if holes.size() < holes_total:
		return false
	# Keep line totals readable: no row or column crammed with holes.
	for y in n:
		var rc: int = 0
		var cc: int = 0
		for h in holes.keys():
			if h.y == y:
				rc += 1
			if h.x == y:
				cc += 1
		if rc > 3 or cc > 3:
			return false
	return true

func _compute_totals() -> void:
	row_total.clear()
	col_total.clear()
	reg_total.clear()
	for i in n:
		row_total.append(0)
		col_total.append(0)
	for r in region_count:
		reg_total.append(0)
	for h in holes.keys():
		row_total[h.y] = int(row_total[h.y]) + 1
		col_total[h.x] = int(col_total[h.x]) + 1
		var r: int = int(region_of[h])
		reg_total[r] = int(reg_total[r]) + 1

func _compute_badges() -> void:
	reg_badge.clear()
	for y in n:
		for x in n:
			var p := Vector2i(x, y)
			var r: int = int(region_of[p])
			if not reg_badge.has(r):
				reg_badge[r] = p

# ---------------------------------------------------------------- solver
# Backtracking over rows: each row chooses a subset of its unknown cells
# matching the row total, pruned by column totals, nebula totals, the
# no-touch rule and remaining nebula capacity below.
func _solve(limit: int) -> Array:
	_sol_list = []
	_sol_col_left = col_total.duplicate()
	_sol_reg_left = reg_total.duplicate()
	_sol_chosen = []
	_sol_row_opts = []
	for y in n:
		var unk: Array = []
		for x in n:
			if not surveyed.has(Vector2i(x, y)):
				unk.append(x)
		var opts: Array = []
		var total_masks: int = 1 << unk.size()
		for mask in total_masks:
			var comb: Array = []
			for i in unk.size():
				if mask & (1 << i):
					comb.append(int(unk[i]))
			if comb.size() != int(row_total[y]):
				continue
			var adjacent: bool = false
			for i in range(1, comb.size()):
				if int(comb[i]) == int(comb[i - 1]) + 1:
					adjacent = true
					break
			if not adjacent:
				opts.append(comb)
		_sol_row_opts.append(opts)
	# _sol_reg_cap[y][r] = unknown cells of nebula r in rows y..n-1
	_sol_reg_cap = []
	for y in range(n + 1):
		var row_cap: Array = []
		for r in region_count:
			row_cap.append(0)
		_sol_reg_cap.append(row_cap)
	for y in range(n - 1, -1, -1):
		for r in region_count:
			_sol_reg_cap[y][r] = int(_sol_reg_cap[y + 1][r])
		for x in n:
			var p := Vector2i(x, y)
			if not surveyed.has(p):
				var r2: int = int(region_of[p])
				_sol_reg_cap[y][r2] = int(_sol_reg_cap[y][r2]) + 1
	_solve_row(0, limit)
	return _sol_list

func _solve_row(y: int, limit: int) -> void:
	if _sol_list.size() >= limit:
		return
	if y == n:
		for v in _sol_col_left:
			if int(v) != 0:
				return
		for v2 in _sol_reg_left:
			if int(v2) != 0:
				return
		var sol: Array = []
		for row in _sol_chosen:
			for p in row:
				sol.append(p)
		_sol_list.append(sol)
		return
	for comb in _sol_row_opts[y]:
		var ok: bool = true
		for x in comb:
			if int(_sol_col_left[int(x)]) <= 0:
				ok = false
				break
		if not ok:
			continue
		if not _sol_chosen.is_empty():
			var prev: Array = _sol_chosen[_sol_chosen.size() - 1]
			for p in prev:
				if comb.has(p.x):
					ok = false
					break
			if not ok:
				continue
		var reg_use: Dictionary = {}
		for x2 in comb:
			var r: int = int(region_of[Vector2i(int(x2), y)])
			reg_use[r] = int(reg_use.get(r, 0)) + 1
			if int(reg_use[r]) > int(_sol_reg_left[r]):
				ok = false
				break
		if not ok:
			continue
		for x3 in comb:
			_sol_col_left[int(x3)] = int(_sol_col_left[int(x3)]) - 1
		for r2 in reg_use.keys():
			_sol_reg_left[int(r2)] = int(_sol_reg_left[int(r2)]) - int(reg_use[r2])
		var feasible: bool = true
		var rows_below: int = n - y - 1
		for x4 in n:
			if int(_sol_col_left[x4]) > rows_below:
				feasible = false
				break
		if feasible:
			for r3 in region_count:
				if int(_sol_reg_left[r3]) > int(_sol_reg_cap[y + 1][r3]):
					feasible = false
					break
		if feasible:
			var row_cells: Array = []
			for x5 in comb:
				row_cells.append(Vector2i(int(x5), y))
			_sol_chosen.append(row_cells)
			_solve_row(y + 1, limit)
			_sol_chosen.pop_back()
		for x6 in comb:
			_sol_col_left[int(x6)] = int(_sol_col_left[int(x6)]) + 1
		for r4 in reg_use.keys():
			_sol_reg_left[int(r4)] = int(_sol_reg_left[int(r4)]) + int(reg_use[r4])
		if _sol_list.size() >= limit:
			return

# ---------------------------------------------------------------- actions
func _popup_low(text: String, col: Color) -> void:
	popup_n += 1
	var px: float = W() / 2.0 + float((popup_n % 3) - 1) * 150.0
	var py: float = origin.y + cell_px * float(n) + 152.0
	popup(Vector2(px, minf(py, H() - 300.0)), text, col)

func _toggle_mark(p: Vector2i) -> void:
	if finished or surveyed.has(p) or confirmed.has(p):
		return
	if marked.has(p):
		marked.erase(p)
		sfx("tap", 0.8)
	else:
		if marked.size() >= holes_total:
			_popup_low("All %d holes marked" % holes_total, Color(1.0, 0.75, 0.45))
			sfx("fail", 0.85)
			return
		marked[p] = true
		sfx("select", 1.1)
		burst(_center(p), accent(), 7, 150.0)
	buzz(14)
	_update_hud()

func _probe(p: Vector2i) -> void:
	if finished or surveyed.has(p) or confirmed.has(p):
		return
	if probes <= 0:
		_popup_low("No probes left!", Color(1.0, 0.55, 0.50))
		sfx("fail", 0.85)
		return
	probes -= 1
	if holes.has(p):
		confirmed[p] = true
		marked[p] = true
		add_score(60)
		_popup_low("Black hole confirmed! +60", Color(1.0, 0.85, 0.35))
		burst(_center(p), accent(), 24, 300.0)
		sfx("collect", 1.15)
		buzz(35)
	else:
		surveyed[p] = true
		marked.erase(p)
		add_score(15)
		_popup_low("Safe star surveyed +15", Color(0.55, 0.95, 1.0))
		burst(_center(p), accent2(), 14, 220.0)
		sfx("pop", 1.2)
		buzz(18)
	_update_hud()

func _chart_it() -> void:
	if finished:
		return
	if marked.size() != holes_total:
		_popup_low("Mark %d holes first" % holes_total, Color(1.0, 0.75, 0.45))
		sfx("fail", 0.85)
		return
	var correct: int = 0
	for p in marked.keys():
		if holes.has(p):
			correct += 1
	if correct == holes_total:
		finished = true
		var probe_bonus: int = probes * 40
		var hull_bonus: int = hull * 75
		var time_bonus: int = maxi(0, 300 - int(game_t) * 2)
		add_score(holes_total * 100 + probe_bonus + hull_bonus + time_bonus)
		for i in 4:
			burst(Vector2(W() * (0.2 + 0.2 * float(i)), H() * 0.36),
				[accent(), accent2(), Color(1.0, 0.55, 0.75),
				Color(0.55, 1.0, 0.65)][i], 26, 340.0)
		game_over(true, "Chart complete in %s!\nProbes +%d  •  Hull +%d  •  Speed +%d" % [
			_fmt_time(game_t), probe_bonus, hull_bonus, time_bonus])
	else:
		hull -= 1
		do_shake(11.0)
		buzz(90)
		sfx("hit", 0.8)
		_update_hud()
		if hull <= 0:
			finished = true
			game_over(false, "The hull gave out under the strain.\n%d of %d marks were right." % [
				correct, holes_total])
		else:
			_popup_low("%d of %d marks right!" % [correct, holes_total],
				Color(1.0, 0.60, 0.50))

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
			_probe(press_cell)

func hud_text() -> String:
	return "Lv%d Holes %d/%d" % [level, marked.size(), holes_total]

# ---------------------------------------------------------------- input
func _btn_rect(i: int) -> Rect2:
	var bw: float = (W() - 56.0 - 24.0) / 3.0
	return Rect2(28.0 + float(i) * (bw + 12.0), H() - 206.0, bw, 84.0)

func _cell_at(pos: Vector2) -> Vector2i:
	_layout()
	var gx: int = int(floor((pos.x - origin.x) / cell_px))
	var gy: int = int(floor((pos.y - origin.y) / cell_px))
	var p := Vector2i(gx, gy)
	return p if _in_bounds(p) else Vector2i(-1, -1)

func press(pos: Vector2) -> void:
	_layout()
	if _btn_rect(0).has_point(pos):
		mode_probe = false
		sfx("tap", 1.1)
		return
	if _btn_rect(1).has_point(pos):
		mode_probe = true
		sfx("tap", 1.25)
		return
	if _btn_rect(2).has_point(pos):
		_chart_it()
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
	if mode_probe:
		_probe(press_cell)
	else:
		_toggle_mark(press_cell)

# ---------------------------------------------------------------- drawing
func _hash2(x: int, y: int, k: int) -> float:
	var v: int = (x * 374761393 + y * 668265263 + k * 1442695041) & 0x7fffffff
	return float(v % 1000) / 1000.0

func _marks_in_row(y: int) -> int:
	var c: int = 0
	for p in marked.keys():
		if p.y == y:
			c += 1
	return c

func _marks_in_col(x: int) -> int:
	var c: int = 0
	for p in marked.keys():
		if p.x == x:
			c += 1
	return c

func _marks_in_region(r: int) -> int:
	var c: int = 0
	for p in marked.keys():
		if int(region_of[p]) == r:
			c += 1
	return c

func _clue_col(marks: int, total: int) -> Color:
	if marks == total:
		return Color(0.35, 0.95, 0.50)
	if marks > total:
		return Color(1.0, 0.42, 0.38)
	return Color(1.0, 0.92, 0.75)

func _draw_hole(c: Control, ctr: Vector2, s: float, ring: Color) -> void:
	# black disc, glowing accretion ring (tilted ellipse), photon halo
	var tilt: float = -0.32 + sin(time_alive * 0.9 + ctr.x * 0.01) * 0.05
	var ring_pts := PackedVector2Array()
	for i in 33:
		var a: float = float(i) / 32.0 * TAU
		var local := Vector2(cos(a) * s * 0.42, sin(a) * s * 0.17)
		ring_pts.append(ctr + local.rotated(tilt))
	c.draw_circle(ctr, s * 0.34, Color(1.0, 0.62, 0.20, 0.35))
	c.draw_polyline(ring_pts, Color(1.0, 0.62, 0.20), s * 0.10, true)
	c.draw_circle(ctr, s * 0.27, Color(0.02, 0.02, 0.06))
	c.draw_arc(ctr, s * 0.27, 0, TAU, 32, ring, 3.0, true)
	var front := PackedVector2Array()
	for i in 17:
		var a2: float = float(i) / 16.0 * PI
		var local2 := Vector2(cos(a2) * s * 0.42, sin(a2) * s * 0.17)
		front.append(ctr + local2.rotated(tilt))
	c.draw_polyline(front, Color(1.0, 0.82, 0.38), s * 0.07, true)
	c.draw_circle(ctr + Vector2(-s * 0.10, -s * 0.12), s * 0.045,
		Color(1, 1, 1, 0.85))

func _draw_star(c: Control, ctr: Vector2, s: float, col: Color) -> void:
	c.draw_circle(ctr, s * 0.30, Color(col, 0.22))
	c.draw_polygon(star_points(ctr, s * 0.30, s * 0.13,
		-PI / 2.0 + sin(time_alive * 1.6 + ctr.y * 0.02) * 0.10),
		PackedColorArray([col]))
	c.draw_circle(ctr, s * 0.09, Color.WHITE)

func draw_game(c: Control) -> void:
	_layout()
	var w: float = W()
	# status panel: marks, probes, hull
	var panel := Rect2(28.0, 100.0, w - 56.0, 66.0)
	rrect(c, panel, 22, Color(0.07, 0.09, 0.24, 0.92), Color(1, 1, 1, 0.30), 2)
	var py: float = panel.get_center().y
	_draw_hole(c, Vector2(72.0, py), 52.0, accent())
	dtext(c, "%d/%d" % [marked.size(), holes_total], Vector2(146.0, py), 32, Color.WHITE)
	dtext(c, "Probes %d" % probes, Vector2(w / 2.0 + 10.0, py), 31,
		Color(1.0, 0.55, 0.50) if probes <= 0 else accent2())
	for i in 3:
		var hp := Vector2(w - 150.0 + float(i) * 44.0, py)
		var alive: bool = i < hull
		c.draw_polygon(PackedVector2Array([hp + Vector2(0, -17), hp + Vector2(15, 0),
			hp + Vector2(0, 17), hp + Vector2(-15, 0)]),
			PackedColorArray([Color(0.45, 0.95, 0.60) if alive
				else Color(0.35, 0.36, 0.45)]))
		c.draw_arc(hp, 19.0, 0, TAU, 24, Color(1, 1, 1, 0.45 if alive else 0.20), 2.0, true)
	# column totals above the board, row totals to its left
	for x in n:
		var ctr := Vector2(origin.x + (float(x) + 0.5) * cell_px, origin.y - 34.0)
		var mc: int = _marks_in_col(x)
		c.draw_circle(ctr, 21.0, Color(0.05, 0.06, 0.18, 0.92))
		c.draw_arc(ctr, 21.0, 0, TAU, 28, _clue_col(mc, int(col_total[x])), 3.0, true)
		dtext(c, str(int(col_total[x])), ctr, 27, _clue_col(mc, int(col_total[x])))
	for y in n:
		var ctr2 := Vector2(origin.x - 38.0, origin.y + (float(y) + 0.5) * cell_px)
		var mr: int = _marks_in_row(y)
		c.draw_circle(ctr2, 21.0, Color(0.05, 0.06, 0.18, 0.92))
		c.draw_arc(ctr2, 21.0, 0, TAU, 28, _clue_col(mr, int(row_total[y])), 3.0, true)
		dtext(c, str(int(row_total[y])), ctr2, 27, _clue_col(mr, int(row_total[y])))
	# board frame + cells
	var board := Rect2(origin, Vector2(cell_px * float(n), cell_px * float(n)))
	rrect(c, board.grow(12.0), 18, Color(0.05, 0.06, 0.18), accent2().darkened(0.35), 3)
	for y in n:
		for x in n:
			_draw_cell(c, Vector2i(x, y))
	_draw_region_borders(c)
	# legend under the board
	var ly: float = board.position.y + board.size.y + 42.0
	rrect(c, Rect2(w / 2.0 - 310.0, ly - 24.0, 620.0, 48.0), 24,
		Color(0.05, 0.06, 0.18, 0.88), Color(1, 1, 1, 0.25), 2)
	dtext(c, "Edge = line total  •  Badge = nebula total",
		Vector2(w / 2.0, ly), 26, Color(1.0, 0.94, 0.82))
	# mode line + buttons
	dtext(c, "PROBE mode — tap a cell to reveal it" if mode_probe
		else "MARK mode — hold a cell to probe it",
		Vector2(w / 2.0, H() - 228.0), 27, Color(1, 1, 1, 0.95))
	_draw_btn(c, 0)
	_draw_btn(c, 1)
	_draw_btn(c, 2)

func _draw_btn(c: Control, i: int) -> void:
	var rect: Rect2 = _btn_rect(i)
	var active: bool = (i == 0 and not mode_probe) or (i == 1 and mode_probe)
	var ready: bool = i == 2 and marked.size() == holes_total and not finished
	var base: Color = Color(0.10, 0.12, 0.32, 0.94)
	if active:
		base = Color(0.72, 0.50, 0.10) if i == 0 else Color(0.10, 0.48, 0.62)
	elif ready:
		var pulse: float = 0.5 + 0.5 * sin(time_alive * 5.0)
		base = Color(0.16, 0.62, 0.34).lightened(pulse * 0.18)
	rrect(c, rect, 24, base, Color(1, 1, 1, 0.75 if (active or ready) else 0.35),
		3 if (active or ready) else 2)
	rrect(c, Rect2(rect.position + Vector2(8, 6), Vector2(rect.size.x - 16, 26)), 13,
		Color(1, 1, 1, 0.20 if (active or ready) else 0.08))
	var ctr: Vector2 = rect.get_center()
	var label: String = ["MARK", "PROBE", "CHART IT"][i]
	if i == 0:
		_draw_hole(c, ctr + Vector2(-72.0, 0), 46.0, accent())
		dtext(c, label, ctr + Vector2(24.0, 0), 34, Color.WHITE)
	elif i == 1:
		c.draw_arc(ctr + Vector2(-72.0, 0), 17.0, 0, TAU, 28, accent2(), 5.0, true)
		c.draw_circle(ctr + Vector2(-72.0, 0), 6.0, Color.WHITE)
		c.draw_line(ctr + Vector2(-58.0, 13.0), ctr + Vector2(-44.0, 27.0),
			accent2(), 7.0, true)
		dtext(c, label, ctr + Vector2(26.0, 0), 34, Color.WHITE)
	else:
		dtext(c, label, ctr, 34,
			Color.WHITE if ready else Color(1, 1, 1, 0.55))

func _draw_cell(c: Control, p: Vector2i) -> void:
	var ctr: Vector2 = _center(p)
	var rect := Rect2(origin + Vector2(float(p.x) * cell_px, float(p.y) * cell_px),
		Vector2(cell_px, cell_px)).grow(-2.0)
	var neb: Color = NEBULA[int(region_of[p]) % NEBULA.size()]
	if (p.x + p.y) % 2 == 1:
		neb = neb.lightened(0.07)
	rrect(c, rect, 10, neb)
	# faint background stars, deterministic per cell
	for i in 3:
		var sp: Vector2 = rect.position + Vector2(_hash2(p.x, p.y, i + 11),
			_hash2(p.x, p.y, i + 23)) * rect.size
		c.draw_circle(sp, 1.8 + _hash2(p.x, p.y, i + 37) * 1.8,
			Color(1, 1, 1, 0.35 + _hash2(p.x, p.y, i + 41) * 0.4))
	if press_active and press_cell == p:
		rrect(c, rect, 10, Color(1, 1, 1, 0.25))
	if surveyed.has(p):
		_draw_star(c, ctr, cell_px * 0.92, Color(1.0, 0.90, 0.55))
	elif confirmed.has(p):
		_draw_hole(c, ctr, cell_px * 0.95, Color(0.45, 1.0, 0.60))
	elif marked.has(p):
		_draw_hole(c, ctr, cell_px * 0.95, accent())
		if finished and not holes.has(p):
			var r4: float = cell_px * 0.30
			c.draw_line(ctr + Vector2(-r4, -r4), ctr + Vector2(r4, r4),
				Color(1.0, 0.30, 0.26), 7.0, true)
			c.draw_line(ctr + Vector2(r4, -r4), ctr + Vector2(-r4, r4),
				Color(1.0, 0.30, 0.26), 7.0, true)
	elif finished and holes.has(p):
		_draw_hole(c, ctr, cell_px * 0.95, Color(1.0, 0.45, 0.40))
	# nebula badge on the region's first cell
	var r: int = int(region_of[p])
	if reg_badge.get(r, Vector2i(-9, -9)) == p:
		var bp: Vector2 = rect.position + Vector2(17.0, 17.0)
		var mc: int = _marks_in_region(r)
		c.draw_circle(bp, 15.0, Color(0.04, 0.05, 0.16, 0.95))
		c.draw_arc(bp, 15.0, 0, TAU, 24, _clue_col(mc, int(reg_total[r])), 2.5, true)
		dtext(c, str(int(reg_total[r])), bp, 22, _clue_col(mc, int(reg_total[r])))

func _draw_region_borders(c: Control) -> void:
	var line_col := Color(0.85, 0.90, 1.0, 0.55)
	for y in n:
		for x in n:
			var p := Vector2i(x, y)
			var tl: Vector2 = origin + Vector2(float(x) * cell_px, float(y) * cell_px)
			if x + 1 < n and int(region_of[Vector2i(x + 1, y)]) != int(region_of[p]):
				c.draw_line(tl + Vector2(cell_px, 2), tl + Vector2(cell_px, cell_px - 2),
					line_col, 4.0, true)
			if y + 1 < n and int(region_of[Vector2i(x, y + 1)]) != int(region_of[p]):
				c.draw_line(tl + Vector2(2, cell_px), tl + Vector2(cell_px - 2, cell_px),
					line_col, 4.0, true)

# ---------------------------------------------------------------- bot
func selftest_step(i: int) -> void:
	# Astronomer bot: probes one known hole, marks the rest from the
	# solved chart, then charts it — a clean win that scores well.
	if finished or i % 14 != 0:
		return
	if bot_stage == 0:
		bot_stage = 1
		for p in holes.keys():
			_probe(p)
			return
	for p in holes.keys():
		if not marked.has(p):
			_toggle_mark(p)
			return
	_chart_it()

# Menu motif (extracted verbatim from core draw_menu_art, "starchart" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	# star chart panel: nebula blobs, grid, edge clue pills,
	# surveyed stars and black holes with accretion rings
	var scl_panel := Rect2(center + Vector2(-150, -96), Vector2(300, 234))
	rrect(c, scl_panel, 24, Color(0.06, 0.08, 0.26, 0.96),
		accent2().darkened(0.30), 3)
	var scl_neb: Array = [Color(0.32, 0.14, 0.44, 0.85),
		Color(0.10, 0.34, 0.42, 0.85), Color(0.42, 0.16, 0.30, 0.85),
		Color(0.14, 0.38, 0.30, 0.85)]
	var scl_blobs: Array = [Vector2(-75, -38), Vector2(75, -38),
		Vector2(-75, 79), Vector2(75, 79)]
	for scl_k in 4:
		var scl_bp: Vector2 = center + scl_blobs[scl_k]
		var scl_pts := PackedVector2Array()
		for scl_i in 26:
			var scl_a: float = float(scl_i) / 26.0 * TAU
			scl_pts.append(scl_bp + Vector2(cos(scl_a) * 74.0,
				sin(scl_a) * 57.0))
		var scl_col: Color = scl_neb[scl_k]
		c.draw_polygon(scl_pts, PackedColorArray([scl_col]))
	for scl_k in range(1, 4):
		var scl_gx: float = -150.0 + float(scl_k) * 75.0
		c.draw_line(center + Vector2(scl_gx, -96),
			center + Vector2(scl_gx, 138), Color(1, 1, 1, 0.22), 2.5, true)
		var scl_gy: float = -96.0 + float(scl_k) * 58.0
		c.draw_line(center + Vector2(-150, scl_gy),
			center + Vector2(150, scl_gy), Color(1, 1, 1, 0.22), 2.5, true)
	c.draw_line(center + Vector2(0, -96), center + Vector2(0, 138),
		Color(0.85, 0.90, 1.0, 0.55), 4.0, true)
	c.draw_line(center + Vector2(-150, 20), center + Vector2(150, 20),
		Color(0.85, 0.90, 1.0, 0.55), 4.0, true)
	for scl_k in 18:
		var scl_sx: float = sin(float(scl_k * 47) * 1.71) * 132.0
		var scl_sy: float = 20.0 + cos(float(scl_k * 31) * 2.13) * 102.0
		var scl_tw: float = 0.45 + 0.45 * sin(time_alive * 2.6 + float(scl_k))
		c.draw_circle(center + Vector2(scl_sx, scl_sy), 2.6,
			Color(1, 1, 1, scl_tw))
	var scl_stars: Array = [Vector2(-112, -67), Vector2(112, -9),
		Vector2(-38, 107), Vector2(112, 107)]
	for scl_k in scl_stars.size():
		var scl_sp: Vector2 = center + scl_stars[scl_k]
		c.draw_circle(scl_sp, 22.0, Color(1.0, 0.88, 0.45, 0.22))
		c.draw_polygon(star_points(scl_sp, 19.0, 8.0,
			-PI / 2.0 + sin(time_alive * 1.6 + float(scl_k)) * 0.10),
			PackedColorArray([Color(1.0, 0.90, 0.55)]))
		c.draw_circle(scl_sp, 5.5, Color.WHITE)
	var scl_small: Array = [Vector2(38, -67), Vector2(-112, 49)]
	for scl_k in scl_small.size():
		var scl_hp: Vector2 = center + scl_small[scl_k]
		c.draw_circle(scl_hp, 23.0, Color(1.0, 0.62, 0.20, 0.32))
		var scl_ring := PackedVector2Array()
		for scl_i in 33:
			var scl_a2: float = float(scl_i) / 32.0 * TAU
			scl_ring.append(scl_hp + Vector2(cos(scl_a2) * 28.0,
				sin(scl_a2) * 11.0).rotated(-0.32))
		c.draw_polyline(scl_ring, Color(1.0, 0.62, 0.20), 6.5, true)
		c.draw_circle(scl_hp, 17.0, Color(0.02, 0.02, 0.06))
		c.draw_arc(scl_hp, 17.0, 0, TAU, 28, accent(), 2.5, true)
	# hero black hole centre stage, orbit ring around it
	var scl_hero: Vector2 = center + Vector2(0, 20)
	var scl_orbit := PackedVector2Array()
	for scl_i in 41:
		var scl_a3: float = float(scl_i) / 40.0 * TAU
		scl_orbit.append(scl_hero + Vector2(cos(scl_a3) * 66.0,
			sin(scl_a3) * 27.0).rotated(-0.32))
	c.draw_polyline(scl_orbit, Color(0.55, 0.90, 1.0, 0.55), 3.0, true)
	var scl_sat_a: float = time_alive * 1.3
	var scl_sat: Vector2 = scl_hero + Vector2(cos(scl_sat_a) * 66.0,
		sin(scl_sat_a) * 27.0).rotated(-0.32)
	c.draw_circle(scl_sat, 6.5, accent2())
	c.draw_circle(scl_sat + Vector2(-2, -2), 2.4, Color.WHITE)
	c.draw_circle(scl_hero, 41.0, Color(1.0, 0.62, 0.20, 0.34))
	var scl_hring := PackedVector2Array()
	for scl_i in 41:
		var scl_a4: float = float(scl_i) / 40.0 * TAU
		scl_hring.append(scl_hero + Vector2(cos(scl_a4) * 52.0,
			sin(scl_a4) * 21.0).rotated(-0.32 + sin(time_alive * 0.9) * 0.04))
	c.draw_polyline(scl_hring, Color(1.0, 0.62, 0.20), 12.0, true)
	c.draw_circle(scl_hero, 33.0, Color(0.02, 0.02, 0.06))
	c.draw_arc(scl_hero, 33.0, 0, TAU, 36, accent(), 3.5, true)
	var scl_front := PackedVector2Array()
	for scl_i in 21:
		var scl_a5: float = float(scl_i) / 20.0 * PI
		scl_front.append(scl_hero + Vector2(cos(scl_a5) * 52.0,
			sin(scl_a5) * 21.0).rotated(-0.32 + sin(time_alive * 0.9) * 0.04))
	c.draw_polyline(scl_front, Color(1.0, 0.84, 0.40), 8.0, true)
	c.draw_circle(scl_hero + Vector2(-12, -15), 5.5, Color(1, 1, 1, 0.85))
	# nebula badge + edge clue pills with totals
	var scl_badge: Vector2 = center + Vector2(-134, -80)
	c.draw_circle(scl_badge, 15.0, Color(0.04, 0.05, 0.16, 0.96))
	c.draw_arc(scl_badge, 15.0, 0, TAU, 24, Color(0.35, 0.95, 0.50), 2.5, true)
	dtext(c, "1", scl_badge, 21, Color(0.35, 0.95, 0.50))
	var scl_top: Array = ["1", "2", "1", "0"]
	for scl_k in 4:
		var scl_cp: Vector2 = center + Vector2(-112.0 + float(scl_k) * 75.0, -120)
		c.draw_circle(scl_cp, 17.0, Color(0.05, 0.06, 0.18, 0.94))
		c.draw_arc(scl_cp, 17.0, 0, TAU, 24, accent(), 2.5, true)
		dtext(c, str(scl_top[scl_k]), scl_cp, 22, Color(1.0, 0.92, 0.75))
	var scl_left: Array = ["1", "2", "0", "1"]
	for scl_k in 4:
		var scl_cp2: Vector2 = center + Vector2(-176, -67.0 + float(scl_k) * 58.0)
		c.draw_circle(scl_cp2, 17.0, Color(0.05, 0.06, 0.18, 0.94))
		c.draw_arc(scl_cp2, 17.0, 0, TAU, 24, accent2(), 2.5, true)
		dtext(c, str(scl_left[scl_k]), scl_cp2, 22, Color(1.0, 0.92, 0.75))
