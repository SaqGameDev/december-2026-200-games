# Garden Plot Logic — minesweeper in a flower bed. Numbered clues tell
# you how many tulip bulbs hide in the eight neighbouring plots. Dig
# every safe plot to clear the bed; digging a bulb costs a heart (3 per
# bed). Flag suspected bulbs with the FLAG toggle or a long-press, and
# tap a dug number whose flags match its clue to chord-dig the rest.
# First dig is always safe. Beds grow and fill with bulbs each level.
extends "res://scripts/core.gd"

var cols: int = 8
var rows: int = 10
var bulbs_total: int = 10
var safe_total: int = 70
var bulbs: Dictionary = {}      # Vector2i -> true (placed on first dig)
var dug: Dictionary = {}        # Vector2i -> true
var flagged: Dictionary = {}    # Vector2i -> true
var exploded: Dictionary = {}   # Vector2i -> true (dug bulbs)
var dug_at: Dictionary = {}     # Vector2i -> game_t when dug (pop anim)
var placed: bool = false
var dug_safe: int = 0
var hearts: int = 3
var mode_flag: bool = false     # false = DIG, true = FLAG
var finished: bool = false
var game_t: float = 0.0
var par_time: float = 150.0
var cell_px: float = 80.0
var origin := Vector2.ZERO
var press_cell := Vector2i(-1, -1)
var press_t: float = 0.0
var press_active: bool = false
var long_done: bool = false
# Patch Pass 5 perf: plot layer batched into an ArrayMesh, rebuilt
# only when dig/flag/finish state changes (was ~108 plots x rrect+
# shapes per frame; measured draw 5.8ms before core+mesh fixes)
var _plot_mesh: ArrayMesh = null
var _plot_sig: Array = []

const CLUE_COLS: Array = [Color(0, 0, 0, 0), Color(0.13, 0.42, 0.92),
	Color(0.10, 0.58, 0.24), Color(0.90, 0.24, 0.20), Color(0.48, 0.24, 0.78),
	Color(0.92, 0.50, 0.10), Color(0.05, 0.58, 0.62), Color(0.55, 0.16, 0.30),
	Color(0.35, 0.35, 0.38)]
const PETALS: Array = [Color(1.0, 0.42, 0.62), Color(1.0, 0.62, 0.25),
	Color(0.98, 0.85, 0.30), Color(0.78, 0.55, 0.98), Color(0.98, 0.97, 0.94),
	Color(0.95, 0.35, 0.35)]

func game_config() -> Dictionary:
	return {
		"title": "Garden Plot Logic",
		"subtitle": "Deduce the bulbs. Dig the bed clean!",
		"howto": "Dig plots to reveal clues: each\nnumber counts bulbs in the 8\nneighbouring plots. Blank plots\nflood open. First dig is safe.\nDig every safe plot to clear the\nbed. Digging a bulb costs one of 3\nhearts.\nFLAG button or long-press marks\na suspected bulb; tap again to\nunmark. Tap a number whose\nflags match its clue to dig the rest\nat once — wrong flags make that\ndangerous!",
		"hint": "Tap a plot to dig — numbers count nearby bulbs",
		"motif": "gardenplot",
		"has_levels": true,
		"bg_top": Color(0.114, 0.361, 0.200), "bg_bot": Color(0.478, 0.290, 0.129),
		"accent": Color(1.0, 0.420, 0.616), "accent2": Color(1.0, 0.824, 0.247),
		"panel": Color(0.07, 0.26, 0.14, 0.94),
	}

func reset_game() -> void:
	_plot_mesh = null  # Patch Pass 5 perf
	cols = mini(8 + (level - 1) / 3, 9)
	rows = mini(10 + (level - 1) / 2, 12)
	bulbs_total = mini(9 + level, int(float(cols * rows) * 0.16))
	safe_total = cols * rows - bulbs_total
	par_time = float(safe_total) * 2.2
	bulbs.clear()
	dug.clear()
	flagged.clear()
	exploded.clear()
	dug_at.clear()
	placed = false
	dug_safe = 0
	hearts = 3
	mode_flag = false
	finished = false
	game_t = 0.0
	press_active = false
	_layout()

func _layout() -> void:
	var top := 196.0
	cell_px = minf((W() - 48.0) / float(cols), (H() - top - 264.0) / float(rows))
	origin = Vector2((W() - cell_px * float(cols)) / 2.0, top)

func _center(p: Vector2i) -> Vector2:
	return origin + Vector2((float(p.x) + 0.5) * cell_px, (float(p.y) + 0.5) * cell_px)

func _in_bounds(p: Vector2i) -> bool:
	return p.x >= 0 and p.y >= 0 and p.x < cols and p.y < rows

func _neighbours(p: Vector2i) -> Array:
	var out: Array = []
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			if dx == 0 and dy == 0:
				continue
			var n := Vector2i(p.x + dx, p.y + dy)
			if _in_bounds(n):
				out.append(n)
	return out

func _clue(p: Vector2i) -> int:
	var n: int = 0
	for nb in _neighbours(p):
		if bulbs.has(nb):
			n += 1
	return n

func _hidden_neighbours(p: Vector2i) -> Array:
	var out: Array = []
	for nb in _neighbours(p):
		if not dug.has(nb) and not flagged.has(nb):
			out.append(nb)
	return out

func _flagged_neighbours(p: Vector2i) -> int:
	var n: int = 0
	for nb in _neighbours(p):
		if flagged.has(nb):
			n += 1
	return n

func _place_bulbs(first: Vector2i) -> void:
	placed = true
	var safe: Dictionary = {first: true}
	for nb in _neighbours(first):
		safe[nb] = true
	var cells: Array = []
	for y in rows:
		for x in cols:
			var p := Vector2i(x, y)
			if not safe.has(p):
				cells.append(p)
	# Fisher-Yates shuffle, take the first bulbs_total
	for i in range(cells.size() - 1, 0, -1):
		var j: int = rng.randi() % (i + 1)
		var tmp: Vector2i = cells[i]
		cells[i] = cells[j]
		cells[j] = tmp
	for i in mini(bulbs_total, cells.size()):
		bulbs[cells[i]] = true

func _dig(p: Vector2i) -> void:
	if finished or dug.has(p) or flagged.has(p):
		return
	if not placed:
		_place_bulbs(p)
	if bulbs.has(p):
		dug[p] = true
		exploded[p] = true
		dug_at[p] = game_t
		hearts -= 1
		burst(_center(p), Color(1.0, 0.42, 0.62), 26, 320.0)
		burst(_center(p), Color(0.45, 0.30, 0.16), 16, 240.0)
		do_shake(11.0)
		buzz(80)
		sfx("hit", 0.8)
		popup(_center(p) + Vector2(0, -cell_px * 0.55), "Bulb! -1 ♥", Color(1.0, 0.55, 0.55))
		_update_hud()
		if hearts <= 0:
			_finish(false)
		return
	# flood-fill dig
	var stack: Array = [p]
	var opened: int = 0
	while not stack.is_empty():
		var cur: Vector2i = stack.pop_back()
		if dug.has(cur) or flagged.has(cur) or bulbs.has(cur):
			continue
		dug[cur] = true
		dug_at[cur] = game_t
		opened += 1
		dug_safe += 1
		if _clue(cur) == 0:
			for nb in _neighbours(cur):
				if not dug.has(nb):
					stack.append(nb)
	add_score(opened * 10, _center(p) + Vector2(0, -cell_px * 0.5), accent2())
	burst(_center(p), Color(0.55, 0.38, 0.20), mini(6 + opened, 22), 220.0)
	if opened >= 8:
		burst(_center(p), Color(0.55, 0.90, 0.45), 18, 300.0)
		sfx("success", 1.05)
	else:
		sfx("pop", 0.95 + float(mini(opened, 6)) * 0.05)
	buzz(14)
	_update_hud()
	if dug_safe >= safe_total:
		_finish(true)

func _toggle_flag(p: Vector2i) -> void:
	if finished or dug.has(p):
		return
	if flagged.has(p):
		flagged.erase(p)
		sfx("tap", 0.75)
	else:
		flagged[p] = true
		sfx("select", 1.15)
		burst(_center(p), accent(), 8, 160.0)
	buzz(18)
	_update_hud()

func _chord(p: Vector2i) -> void:
	# Tap a dug number whose flags match its clue: dig the rest.
	if finished or not dug.has(p) or bulbs.has(p):
		return
	var clue: int = _clue(p)
	if clue == 0 or _flagged_neighbours(p) != clue:
		sfx("tap", 0.6)
		return
	sfx("select", 1.3)
	for nb in _hidden_neighbours(p):
		var hearts_before: int = hearts
		_dig(nb)
		if finished or hearts < hearts_before:
			return  # one bulb per chord at most

func _finish(win: bool) -> void:
	if finished:
		return
	finished = true
	if win:
		var flag_bonus: int = 0
		for f in flagged.keys():
			if bulbs.has(f):
				flag_bonus += 20
		var time_bonus: int = mini(600, maxi(0, int(par_time - game_t)) * 4)
		var heart_bonus: int = hearts * 100
		add_score(300 + flag_bonus + time_bonus + heart_bonus,
			Vector2(W() / 2.0, 300.0), accent())
		for i in 4:
			burst(Vector2(W() * (0.2 + 0.2 * float(i)), H() * 0.4),
				PETALS[i % PETALS.size()], 26, 340.0)
		game_over(true, "Bed cleared in %s with %d ♥ to spare!\nFlag bonus +%d  •  Time bonus +%d" % [
			_fmt_time(game_t), hearts, flag_bonus, time_bonus])
	else:
		game_over(false, "Out of hearts — the bulbs win this bed.\nYou dug %d of %d safe plots." % [
			dug_safe, safe_total])

func _fmt_time(t: float) -> String:
	var s: int = int(t)
	return "%d:%02d" % [s / 60, s % 60]

func tick_game(delta: float) -> void:
	if finished:
		return
	game_t += delta
	# long-press to flag, whatever the current mode
	if press_active and not long_done and game_t - press_t > 0.45:
		long_done = true
		if _in_bounds(press_cell) and not dug.has(press_cell):
			_toggle_flag(press_cell)

func hud_text() -> String:
	return "Lv %d  ✿ %d/%d" % [level, flagged.size(), bulbs_total]

# ---------------------------------------------------------------- input
func _dig_btn() -> Rect2:
	return Rect2(36.0, H() - 206.0, (W() - 88.0) / 2.0, 84.0)

func _flag_btn() -> Rect2:
	return Rect2(52.0 + (W() - 88.0) / 2.0, H() - 206.0, (W() - 88.0) / 2.0, 84.0)

func _cell_at(pos: Vector2) -> Vector2i:
	_layout()
	var gx: int = int(floor((pos.x - origin.x) / cell_px))
	var gy: int = int(floor((pos.y - origin.y) / cell_px))
	var p := Vector2i(gx, gy)
	return p if _in_bounds(p) else Vector2i(-1, -1)

func press(pos: Vector2) -> void:
	_layout()
	if _dig_btn().has_point(pos):
		mode_flag = false
		sfx("tap", 1.1)
		return
	if _flag_btn().has_point(pos):
		mode_flag = true
		sfx("tap", 1.25)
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
	# act on the pressed cell if the finger lifts on/near it
	if pos.distance_to(_center(press_cell)) > cell_px * 1.6:
		return
	if dug.has(press_cell):
		_chord(press_cell)
	elif mode_flag:
		_toggle_flag(press_cell)
	else:
		_dig(press_cell)

# ---------------------------------------------------------------- drawing
func _hash2(x: int, y: int, k: int) -> float:
	var v: int = (x * 374761393 + y * 668265263 + k * 1442695041) & 0x7fffffff
	return float(v % 1000) / 1000.0

func _draw_tulip(c: Control, center: Vector2, s: float, col: Color) -> void:
	# stem + leaves
	c.draw_line(center + Vector2(0, s * 0.46), center + Vector2(0, -s * 0.05),
		Color(0.22, 0.58, 0.28), s * 0.11, true)
	c.draw_polygon(PackedVector2Array([center + Vector2(0, s * 0.40),
		center + Vector2(-s * 0.42, s * 0.16), center + Vector2(-s * 0.05, s * 0.05)]),
		PackedColorArray([Color(0.30, 0.68, 0.34)]))
	c.draw_polygon(PackedVector2Array([center + Vector2(0, s * 0.40),
		center + Vector2(s * 0.42, s * 0.16), center + Vector2(s * 0.05, s * 0.05)]),
		PackedColorArray([Color(0.24, 0.60, 0.30)]))
	# cup: three petals
	var cup := PackedVector2Array([
		center + Vector2(-s * 0.30, -s * 0.42), center + Vector2(-s * 0.12, -s * 0.20),
		center + Vector2(0, -s * 0.48), center + Vector2(s * 0.12, -s * 0.20),
		center + Vector2(s * 0.30, -s * 0.42), center + Vector2(s * 0.24, s * 0.02),
		center + Vector2(0, s * 0.12), center + Vector2(-s * 0.24, s * 0.02)])
	c.draw_polygon(cup, PackedColorArray([col]))
	c.draw_line(center + Vector2(0, -s * 0.44), center + Vector2(0, s * 0.06),
		col.darkened(0.22), s * 0.06, true)
	c.draw_circle(center + Vector2(-s * 0.14, -s * 0.26), s * 0.07, Color(1, 1, 1, 0.55))

func _draw_sprout(c: Control, center: Vector2, s: float, flower_col: Color, bloom: bool) -> void:
	c.draw_line(center + Vector2(0, s * 0.34), center + Vector2(0, -s * 0.10),
		Color(0.25, 0.62, 0.30), s * 0.09, true)
	c.draw_circle(center + Vector2(-s * 0.20, -s * 0.12), s * 0.17, Color(0.38, 0.76, 0.38))
	c.draw_circle(center + Vector2(s * 0.20, -s * 0.16), s * 0.17, Color(0.30, 0.68, 0.33))
	if bloom:
		for k in 5:
			var a: float = -PI / 2.0 + float(k) * TAU / 5.0
			c.draw_circle(center + Vector2(0, -s * 0.30) + Vector2(cos(a), sin(a)) * s * 0.17,
				s * 0.15, flower_col)
		c.draw_circle(center + Vector2(0, -s * 0.30), s * 0.12, Color(1.0, 0.85, 0.35))

func _draw_flag(c: Control, center: Vector2, s: float) -> void:
	c.draw_line(center + Vector2(-s * 0.10, s * 0.40), center + Vector2(-s * 0.10, -s * 0.42),
		Color(0.92, 0.88, 0.78), s * 0.09, true)
	c.draw_polygon(PackedVector2Array([center + Vector2(-s * 0.10, -s * 0.42),
		center + Vector2(s * 0.38, -s * 0.28), center + Vector2(-s * 0.10, -s * 0.12)]),
		PackedColorArray([accent()]))
	c.draw_circle(center + Vector2(-s * 0.10, -s * 0.45), s * 0.08, accent2())


# --- Patch Pass 5 perf: plot-layer mesh batching ---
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

func _m_border(verts: PackedVector3Array, cols: PackedColorArray,
		rect: Rect2, col: Color, bw: float) -> void:
	_m_rect(verts, cols, Rect2(rect.position, Vector2(rect.size.x, bw)), col)
	_m_rect(verts, cols, Rect2(rect.position + Vector2(0, rect.size.y - bw),
		Vector2(rect.size.x, bw)), col)
	_m_rect(verts, cols, Rect2(rect.position, Vector2(bw, rect.size.y)), col)
	_m_rect(verts, cols, Rect2(rect.position + Vector2(rect.size.x - bw, 0),
		Vector2(bw, rect.size.y)), col)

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
	_m_circle(verts, cols, a, width * 0.5, col)
	_m_circle(verts, cols, b, width * 0.5, col)

func _m_poly(verts: PackedVector3Array, cols: PackedColorArray,
		pts: PackedVector2Array, col: Color) -> void:
	for i in range(1, pts.size() - 1):
		_m_tri(verts, cols, pts[0], pts[i], pts[i + 1], col)

func _m_tulip(verts: PackedVector3Array, cols: PackedColorArray,
		center: Vector2, s: float, col: Color) -> void:
	_m_line(verts, cols, center + Vector2(0, s * 0.46),
		center + Vector2(0, -s * 0.05), Color(0.22, 0.58, 0.28), s * 0.11)
	_m_poly(verts, cols, PackedVector2Array([center + Vector2(0, s * 0.40),
		center + Vector2(-s * 0.42, s * 0.16),
		center + Vector2(-s * 0.05, s * 0.05)]), Color(0.30, 0.68, 0.34))
	_m_poly(verts, cols, PackedVector2Array([center + Vector2(0, s * 0.40),
		center + Vector2(s * 0.42, s * 0.16),
		center + Vector2(s * 0.05, s * 0.05)]), Color(0.24, 0.60, 0.30))
	_m_poly(verts, cols, PackedVector2Array([
		center + Vector2(-s * 0.30, -s * 0.42),
		center + Vector2(-s * 0.12, -s * 0.20),
		center + Vector2(0, -s * 0.48), center + Vector2(s * 0.12, -s * 0.20),
		center + Vector2(s * 0.30, -s * 0.42),
		center + Vector2(s * 0.24, s * 0.02),
		center + Vector2(0, s * 0.12),
		center + Vector2(-s * 0.24, s * 0.02)]), col)
	_m_line(verts, cols, center + Vector2(0, -s * 0.44),
		center + Vector2(0, s * 0.06), col.darkened(0.22), s * 0.06)
	_m_circle(verts, cols, center + Vector2(-s * 0.14, -s * 0.26),
		s * 0.07, Color(1, 1, 1, 0.55))

func _m_sprout(verts: PackedVector3Array, cols: PackedColorArray,
		center: Vector2, s: float, flower_col: Color, bloom: bool) -> void:
	_m_line(verts, cols, center + Vector2(0, s * 0.34),
		center + Vector2(0, -s * 0.10), Color(0.25, 0.62, 0.30), s * 0.09)
	_m_circle(verts, cols, center + Vector2(-s * 0.20, -s * 0.12),
		s * 0.17, Color(0.38, 0.76, 0.38))
	_m_circle(verts, cols, center + Vector2(s * 0.20, -s * 0.16),
		s * 0.17, Color(0.30, 0.68, 0.33))
	if bloom:
		for k in 5:
			var a: float = -PI / 2.0 + float(k) * TAU / 5.0
			_m_circle(verts, cols, center + Vector2(0, -s * 0.30)
				+ Vector2(cos(a), sin(a)) * s * 0.17, s * 0.15, flower_col)
		_m_circle(verts, cols, center + Vector2(0, -s * 0.30), s * 0.12,
			Color(1.0, 0.85, 0.35))

func _m_flag(verts: PackedVector3Array, cols: PackedColorArray,
		center: Vector2, s: float) -> void:
	_m_line(verts, cols, center + Vector2(-s * 0.10, s * 0.40),
		center + Vector2(-s * 0.10, -s * 0.42),
		Color(0.92, 0.88, 0.78), s * 0.09)
	_m_poly(verts, cols, PackedVector2Array([
		center + Vector2(-s * 0.10, -s * 0.42),
		center + Vector2(s * 0.38, -s * 0.28),
		center + Vector2(-s * 0.10, -s * 0.12)]), accent())
	_m_circle(verts, cols, center + Vector2(-s * 0.10, -s * 0.45),
		s * 0.08, accent2())

func _ensure_plot_mesh() -> void:
	var sig := [cols, rows, cell_px, origin, dug.size(), flagged.size(),
		exploded.size(), finished]
	if _plot_mesh != null and sig == _plot_sig:
		return
	_plot_sig = sig
	var verts := PackedVector3Array()
	var cols2 := PackedColorArray()
	for y in rows:
		for x in cols:
			_m_plot(verts, cols2, Vector2i(x, y))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_COLOR] = cols2
	_plot_mesh = ArrayMesh.new()
	_plot_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)

func _m_plot(verts: PackedVector3Array, cols2: PackedColorArray,
		p: Vector2i) -> void:
	var ctr: Vector2 = _center(p)
	var rect := Rect2(origin + Vector2(float(p.x) * cell_px,
		float(p.y) * cell_px), Vector2(cell_px, cell_px)).grow(-2.5)
	var petal: Color = PETALS[int(_hash2(p.x, p.y, 7)
		* float(PETALS.size())) % PETALS.size()]
	if dug.has(p):
		# Patch Pass 5 perf: mesh tiles are full-size (the old 0.16s
		# pop-in inset would force a mesh rebuild every frame)
		var r2: Rect2 = rect
		if exploded.has(p):
			_m_rect(verts, cols2, r2, Color(0.42, 0.24, 0.16))
			_m_border(verts, cols2, r2, Color(0.90, 0.35, 0.30), 3.0)
			_m_tulip(verts, cols2, ctr, cell_px * 0.86, petal)
		else:
			var soil: Color = Color(0.76, 0.60, 0.40) if (p.x + p.y) % 2 == 0 \
				else Color(0.72, 0.56, 0.37)
			_m_rect(verts, cols2, r2, soil)
			_m_border(verts, cols2, r2, Color(0.52, 0.38, 0.22, 0.7), 2.0)
			for i in 2:
				var fy: float = r2.position.y + r2.size.y * (0.30 + 0.40 * float(i))
				_m_line(verts, cols2, Vector2(r2.position.x + 8, fy),
					Vector2(r2.position.x + r2.size.x - 8, fy),
					Color(0.60, 0.45, 0.28, 0.55), 4.0)
			var clue: int = _clue(p)
			if clue > 0:
				if _hash2(p.x, p.y, 11) < 0.5:
					_m_circle(verts, cols2,
						ctr + Vector2(cell_px * 0.30, cell_px * 0.30),
						cell_px * 0.07, Color(0.38, 0.72, 0.36))
			else:
				_m_sprout(verts, cols2, ctr, cell_px * 0.72, petal,
					_hash2(p.x, p.y, 13) < 0.45)
		return
	var mound: Color = Color(0.46, 0.32, 0.18) if (p.x + p.y) % 2 == 0 \
		else Color(0.42, 0.29, 0.16)
	_m_rect(verts, cols2, rect, mound)
	_m_border(verts, cols2, rect, Color(0.30, 0.20, 0.11), 2.0)
	_m_rect(verts, cols2, Rect2(rect.position + Vector2(5, 4),
		Vector2(rect.size.x - 10, rect.size.y * 0.34)), Color(1, 1, 1, 0.13))
	for i in 3:
		var sp2: Vector2 = rect.position + Vector2(_hash2(p.x, p.y, i + 20),
			_hash2(p.x, p.y, i + 30)) * rect.size
		_m_circle(verts, cols2, sp2, 3.2, Color(0.30, 0.20, 0.11, 0.65))
	if _hash2(p.x, p.y, 5) < 0.34:
		for i in 3:
			var gx: float = ctr.x + (float(i) - 1.0) * cell_px * 0.12
			_m_line(verts, cols2, Vector2(gx, ctr.y + cell_px * 0.30),
				Vector2(gx + (float(i) - 1.0) * 5.0,
					ctr.y + cell_px * 0.30 - cell_px * 0.20),
				Color(0.36, 0.72, 0.34), 4.0)
	if flagged.has(p):
		_m_flag(verts, cols2, ctr, cell_px * 0.80)
		if finished and not bulbs.has(p):
			var r3: float = cell_px * 0.30
			_m_line(verts, cols2, ctr + Vector2(-r3, -r3),
				ctr + Vector2(r3, r3), Color(0.92, 0.25, 0.22), 7.0)
			_m_line(verts, cols2, ctr + Vector2(r3, -r3),
				ctr + Vector2(-r3, r3), Color(0.92, 0.25, 0.22), 7.0)
	elif finished and bulbs.has(p):
		_m_tulip(verts, cols2, ctr, cell_px * 0.72, petal)

func draw_game(c: Control) -> void:
	_layout()
	var w: float = W()
	# lawn strip + flowers along the bottom
	c.draw_rect(Rect2(0, H() - 130.0, w, 130.0), Color(0.16, 0.46, 0.22, 0.85))
	for i in 12:
		var fx: float = 34.0 + float(i) * (w - 68.0) / 11.0
		_draw_sprout(c, Vector2(fx, H() - 36.0 - float(i % 3) * 12.0), 30.0,
			PETALS[i % PETALS.size()], true)
	# status panel: hearts, dug progress, timer
	var panel := Rect2(28.0, 108.0, w - 56.0, 66.0)
	rrect(c, panel, 22, Color(0.06, 0.24, 0.12, 0.88), Color(1, 1, 1, 0.30), 2)
	for i in 3:
		var hp := Vector2(74.0 + float(i) * 52.0, panel.get_center().y)
		if i < hearts:
			c.draw_polygon(heart_points(hp, 21.0), PackedColorArray([Color(0.96, 0.32, 0.42)]))
			c.draw_circle(hp + Vector2(-7, -7), 5.0, Color(1, 1, 1, 0.65))
		else:
			c.draw_polygon(heart_points(hp, 21.0), PackedColorArray([Color(1, 1, 1, 0.18)]))
	var mid_text: String = "Dug %d/%d" % [dug_safe, safe_total]
	if flagged.size() > bulbs_total:
		mid_text = "Too many flags!"
	elif not placed:
		mid_text = "Dig anywhere to start"
	dtext(c, mid_text, Vector2(w / 2.0 + 30.0, panel.get_center().y), 30,
		Color(1.0, 0.72, 0.50) if flagged.size() > bulbs_total else Color.WHITE)
	dtext(c, "◷ " + _fmt_time(game_t), Vector2(w - 104.0, panel.get_center().y), 30, accent2())
	# wooden bed frame
	var board := Rect2(origin, Vector2(cell_px * float(cols), cell_px * float(rows)))
	rrect(c, board.grow(16.0), 20, Color(0.40, 0.26, 0.14), Color(0.24, 0.15, 0.08), 3)
	rrect(c, board.grow(7.0), 14, Color(0.54, 0.37, 0.20))
	for i in 9:
		var px: float = board.position.x - 10.0 + float(i) * (board.size.x + 20.0) / 8.0
		c.draw_circle(Vector2(px, board.position.y - 11.0), 4.0, Color(0.30, 0.20, 0.11))
		c.draw_circle(Vector2(px, board.position.y + board.size.y + 11.0), 4.0, Color(0.30, 0.20, 0.11))
	# plots (Patch Pass 5 perf: batched mesh; clue numbers + press
	# highlight stay dynamic on top)
	_ensure_plot_mesh()
	c.draw_mesh(_plot_mesh, null)
	if press_active and press_cell.x >= 0:
		var prect := Rect2(origin + Vector2(float(press_cell.x) * cell_px,
			float(press_cell.y) * cell_px),
			Vector2(cell_px, cell_px)).grow(-2.5)
		rrect(c, prect, 12, Color(1, 1, 1, 0.28))
	for p in dug.keys():
		if not exploded.has(p):
			var clue: int = _clue(p)
			if clue > 0:
				dtext(c, str(clue), _center(p) + Vector2(0, -2),
					int(cell_px * 0.54), CLUE_COLS[clue])
	# mode line + toggle buttons
	var mode_y: float = H() - 228.0
	dtext(c, "FLAG mode — tap a plot to mark a bulb" if mode_flag
		else "DIG mode — tap a plot (hold to flag)",
		Vector2(w / 2.0, mode_y), 27, Color(1, 1, 1, 0.92))
	_draw_mode_btn(c, _dig_btn(), false)
	_draw_mode_btn(c, _flag_btn(), true)

func _draw_mode_btn(c: Control, rect: Rect2, is_flag: bool) -> void:
	var active: bool = mode_flag == is_flag
	var base: Color = accent() if (active and is_flag) else (
		Color(0.30, 0.68, 0.34) if active else Color(0.10, 0.30, 0.16, 0.92))
	rrect(c, rect, 24, base, Color(1, 1, 1, 0.75 if active else 0.35), 3 if active else 2)
	rrect(c, Rect2(rect.position + Vector2(8, 6), Vector2(rect.size.x - 16, 26)), 13,
		Color(1, 1, 1, 0.22 if active else 0.10))
	var ctr: Vector2 = rect.get_center()
	if is_flag:
		_draw_flag(c, ctr + Vector2(-86.0, 2.0), 52.0)
		dtext(c, "FLAG", ctr + Vector2(26.0, 0), 40, Color.WHITE)
	else:
		# little spade icon
		var sp: Vector2 = ctr + Vector2(-86.0, 0)
		c.draw_line(sp + Vector2(14, -24), sp + Vector2(-4, 4), Color(0.85, 0.66, 0.42), 9.0, true)
		c.draw_polygon(PackedVector2Array([sp + Vector2(-16, 2), sp + Vector2(8, 2),
			sp + Vector2(2, 30), sp + Vector2(-8, 30)]),
			PackedColorArray([Color(0.82, 0.86, 0.90)]))
		c.draw_arc(sp + Vector2(20, -28), 11.0, 0, TAU, 20, Color(0.85, 0.66, 0.42), 7.0, true)
		dtext(c, "DIG", ctr + Vector2(26.0, 0), 40, Color.WHITE)

func _draw_plot(c: Control, p: Vector2i) -> void:
	var ctr: Vector2 = _center(p)
	var rect := Rect2(origin + Vector2(float(p.x) * cell_px, float(p.y) * cell_px),
		Vector2(cell_px, cell_px)).grow(-2.5)
	var petal: Color = PETALS[int(_hash2(p.x, p.y, 7) * float(PETALS.size())) % PETALS.size()]
	if dug.has(p):
		# pop-in scale
		var t: float = clampf((game_t - float(dug_at.get(p, 0.0))) / 0.16, 0.0, 1.0)
		var inset: float = (1.0 - t) * cell_px * 0.16
		var r2: Rect2 = rect.grow(-inset)
		if exploded.has(p):
			rrect(c, r2, 12, Color(0.42, 0.24, 0.16), Color(0.90, 0.35, 0.30), 3)
			_draw_tulip(c, ctr, cell_px * 0.86, petal)
		else:
			var soil: Color = Color(0.76, 0.60, 0.40) if (p.x + p.y) % 2 == 0 \
				else Color(0.72, 0.56, 0.37)
			rrect(c, r2, 12, soil, Color(0.52, 0.38, 0.22, 0.7), 2)
			# tilled furrows
			for i in 2:
				var fy: float = r2.position.y + r2.size.y * (0.30 + 0.40 * float(i))
				c.draw_line(Vector2(r2.position.x + 8, fy), Vector2(r2.position.x + r2.size.x - 8, fy),
					Color(0.60, 0.45, 0.28, 0.55), 4.0, true)
			var clue: int = _clue(p)
			if clue > 0:
				dtext(c, str(clue), ctr + Vector2(0, -2), int(cell_px * 0.54), CLUE_COLS[clue])
				if _hash2(p.x, p.y, 11) < 0.5:
					c.draw_circle(ctr + Vector2(cell_px * 0.30, cell_px * 0.30),
						cell_px * 0.07, Color(0.38, 0.72, 0.36))
			else:
				_draw_sprout(c, ctr, cell_px * 0.72, petal, _hash2(p.x, p.y, 13) < 0.45)
		return
	# undug soil mound
	var mound: Color = Color(0.46, 0.32, 0.18) if (p.x + p.y) % 2 == 0 \
		else Color(0.42, 0.29, 0.16)
	rrect(c, rect, 12, mound, Color(0.30, 0.20, 0.11), 2)
	# Patch Pass 5 perf: draw_rect, not rrect (per-plot highlight)
	c.draw_rect(Rect2(rect.position + Vector2(5, 4), Vector2(rect.size.x - 10, rect.size.y * 0.34)),
		Color(1, 1, 1, 0.13))
	for i in 3:
		var sp2: Vector2 = rect.position + Vector2(_hash2(p.x, p.y, i + 20),
			_hash2(p.x, p.y, i + 30)) * rect.size
		c.draw_circle(sp2, 3.2, Color(0.30, 0.20, 0.11, 0.65))
	if _hash2(p.x, p.y, 5) < 0.34:
		for i in 3:
			var gx: float = ctr.x + (float(i) - 1.0) * cell_px * 0.12
			c.draw_line(Vector2(gx, ctr.y + cell_px * 0.30),
				Vector2(gx + (float(i) - 1.0) * 5.0, ctr.y + cell_px * 0.30 - cell_px * 0.20),
				Color(0.36, 0.72, 0.34), 4.0, true)
	if press_active and press_cell == p:
		rrect(c, rect, 12, Color(1, 1, 1, 0.28))
	if flagged.has(p):
		_draw_flag(c, ctr, cell_px * 0.80)
		if finished and not bulbs.has(p):
			# wrong flag revealed at the end
			var r3: float = cell_px * 0.30
			c.draw_line(ctr + Vector2(-r3, -r3), ctr + Vector2(r3, r3), Color(0.92, 0.25, 0.22), 7.0, true)
			c.draw_line(ctr + Vector2(r3, -r3), ctr + Vector2(-r3, r3), Color(0.92, 0.25, 0.22), 7.0, true)
	elif finished and bulbs.has(p):
		_draw_tulip(c, ctr, cell_px * 0.72, petal)

# ---------------------------------------------------------------- bot
func selftest_step(i: int) -> void:
	# Logic solver: flag certain bulbs, dig certain-safe plots, else
	# guess the lowest-risk plot. One action every 3 steps.
	if finished or i % 3 != 0:
		return
	if not placed:
		_dig(Vector2i(cols / 2, rows / 2))
		return
	# 1) certain bulbs: clue minus flags == hidden neighbours
	for p in dug.keys():
		if bulbs.has(p):
			continue
		var hid: Array = _hidden_neighbours(p)
		if not hid.is_empty() and _clue(p) - _flagged_neighbours(p) == hid.size():
			_toggle_flag(hid[0])
			return
	# 2) certain-safe: clue already explained by flags
	for p in dug.keys():
		if bulbs.has(p):
			continue
		var hid2: Array = _hidden_neighbours(p)
		if not hid2.is_empty() and _clue(p) == _flagged_neighbours(p):
			_dig(hid2[0])
			return
	# 3) lowest-risk guess
	var hidden_total: int = cols * rows - dug.size() - flagged.size()
	var unseen_risk: float = float(bulbs_total - flagged.size()) / float(maxi(1, hidden_total))
	var best := Vector2i(-1, -1)
	var best_risk: float = 2.0
	for y in rows:
		for x in cols:
			var p := Vector2i(x, y)
			if dug.has(p) or flagged.has(p):
				continue
			var risk: float = -1.0
			for nb in _neighbours(p):
				if dug.has(nb) and not bulbs.has(nb):
					var hid3: Array = _hidden_neighbours(nb)
					if not hid3.is_empty():
						var r: float = float(_clue(nb) - _flagged_neighbours(nb)) / float(hid3.size())
						risk = maxf(risk, r)
			if risk < 0.0:
				risk = unseen_risk
			if risk < best_risk:
				best_risk = risk
				best = p
	if _in_bounds(best):
		_dig(best)

# Menu motif (extracted verbatim from core draw_menu_art, "gardenplot" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	rrect(c, Rect2(center + Vector2(-104, -104), Vector2(208, 208)), 18, Color(0.40, 0.26, 0.14), Color(1, 1, 1, 0.65), 3)
	var gp_cell := 60.0
	var gp_org := center + Vector2(-94, -94)
	var gp_clues := {"0,0": "1", "1,1": "3", "2,2": "2"}
	for gy in 3:
		for gx in 3:
			var gp_rect := Rect2(gp_org + Vector2(gx * (gp_cell + 4), gy * (gp_cell + 4)), Vector2(gp_cell, gp_cell))
			var gp_ctr: Vector2 = gp_rect.get_center()
			var gp_key := "%d,%d" % [gx, gy]
			if gp_clues.has(gp_key):
				rrect(c, gp_rect, 10, Color(0.76, 0.60, 0.40), Color(0.52, 0.38, 0.22, 0.7), 2)
				dtext(c, str(gp_clues[gp_key]), gp_ctr, 40,
					[Color(0.13, 0.42, 0.92), Color(0.90, 0.24, 0.20), Color(0.10, 0.58, 0.24)][(gx + gy) % 3])
			elif gx == 0 and gy == 1:
				rrect(c, gp_rect, 10, Color(0.46, 0.32, 0.18), Color(0.30, 0.20, 0.11), 2)
				c.draw_line(gp_ctr + Vector2(-6, 22), gp_ctr + Vector2(-6, -24), Color(0.92, 0.88, 0.78), 5.0, true)
				c.draw_polygon(PackedVector2Array([gp_ctr + Vector2(-6, -24),
					gp_ctr + Vector2(24, -14), gp_ctr + Vector2(-6, -4)]),
					PackedColorArray([accent()]))
			elif gx == 1 and gy == 2:
				rrect(c, gp_rect, 10, Color(0.42, 0.29, 0.16), Color(0.30, 0.20, 0.11), 2)
				c.draw_line(gp_ctr + Vector2(0, 24), gp_ctr + Vector2(0, 2), Color(0.22, 0.58, 0.28), 6.0, true)
				c.draw_polygon(PackedVector2Array([gp_ctr + Vector2(-17, -24),
					gp_ctr + Vector2(-6, -10), gp_ctr + Vector2(0, -28),
					gp_ctr + Vector2(6, -10), gp_ctr + Vector2(17, -24),
					gp_ctr + Vector2(13, 4), gp_ctr + Vector2(0, 10),
					gp_ctr + Vector2(-13, 4)]), PackedColorArray([accent()]))
			elif (gx == 2 and gy == 0) or (gx == 0 and gy == 2):
				rrect(c, gp_rect, 10, Color(0.72, 0.56, 0.37), Color(0.52, 0.38, 0.22, 0.7), 2)
				for k in 5:
					var gp_a := -PI / 2.0 + k * TAU / 5.0
					c.draw_circle(gp_ctr + Vector2(0, -8) + Vector2(cos(gp_a), sin(gp_a)) * 13.0,
						11, accent() if gx == 2 else accent2())
				c.draw_circle(gp_ctr + Vector2(0, -8), 9, Color(1.0, 0.85, 0.35))
				c.draw_line(gp_ctr + Vector2(0, 2), gp_ctr + Vector2(0, 24), Color(0.25, 0.62, 0.30), 5.0, true)
			else:
				rrect(c, gp_rect, 10,
					Color(0.46, 0.32, 0.18) if (gx + gy) % 2 == 0 else Color(0.42, 0.29, 0.16),
					Color(0.30, 0.20, 0.11), 2)
				for i in 3:
					var gp_gx: float = gp_ctr.x + (i - 1) * 9.0
					c.draw_line(Vector2(gp_gx, gp_ctr.y + 18),
						Vector2(gp_gx + (i - 1) * 4.0, gp_ctr.y + 2),
						Color(0.36, 0.72, 0.34), 4.0, true)
	c.draw_polygon(star_points(center + Vector2(92, -92), 21, 10), PackedColorArray([accent2()]))
