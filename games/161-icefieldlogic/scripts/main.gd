# Ice Field Logic — cross the frozen lake shore to shore.
# You stand on the near shore and step cell to cell across the ice
# toward the far shore. Every safe floe you stand on shows a clue
# number: how many of its eight neighbours are thin ice. Deduce the
# safe route from the clues — you only win by reaching the far
# shore, not by clearing the field. Flag ice you believe is thin
# (FLAG mode or long-press): a correct flag lays a plank bridge you
# can safely step across, which is how flagged cracks make safe
# paths. Stepping on unflagged thin ice cracks it, costs a heart
# and throws you back; the cracked floe can then be planked too.
# A few PROBE tests sound the ice beside you without stepping.
# The first step is always safe and a safe route always exists.
extends "res://scripts/core.gd"

var cols: int = 6
var rows: int = 8
var thin_total: int = 8
var hearts: int = 3
var probes: int = 3
var thin: Dictionary = {}        # Vector2i -> true
var safe_route: Dictionary = {}  # carved guaranteed route cells
var visited: Dictionary = {}     # Vector2i -> true (stood on, safe/planked)
var flagged: Dictionary = {}     # Vector2i -> true
var cracked: Dictionary = {}     # Vector2i -> true (stepped, broke)
var probed: Dictionary = {}      # Vector2i -> bool (true = thin)
var flag_scored: Dictionary = {}
var pos := Vector2i(-1, -1)      # avatar cell; y=-1 means near shore
var started: bool = false
var mode: int = 0                # 0 step, 1 flag, 2 probe
var finished: bool = false
var game_t: float = 0.0
var cell_px: float = 80.0
var origin := Vector2.ZERO
var press_cell := Vector2i(-1, -1)
var press_t: float = 0.0
var press_active: bool = false
var long_done: bool = false
var popup_n: int = 0
var deny_t: float = 0.0
var hop_t: float = 0.0

const CLUE_COLS: Array = [
	Color(0.24, 0.42, 0.50), Color(0.08, 0.38, 0.68),
	Color(0.05, 0.44, 0.37), Color(0.48, 0.38, 0.03),
	Color(0.62, 0.31, 0.06), Color(0.72, 0.17, 0.12),
	Color(0.72, 0.14, 0.30), Color(0.55, 0.16, 0.48),
	Color(0.30, 0.18, 0.62),
]
const CREAM := Color(0.97, 0.99, 1.0)
const INK := Color(0.10, 0.24, 0.38)

func game_config() -> Dictionary:
	return {
		"title": "Ice Field Logic",
		"subtitle": "Cross the ice by its clue numbers!",
		"howto": "Cross the frozen lake from the near shore to the far shore. Tap a neighbouring floe to step onto it. Safe ice shows a clue number counting the thin floes among its eight neighbours — use the clues to deduce your route. You win by reaching the far shore, not by clearing the field. Your first step is always safe, and a safe route always exists.\n\nSwitch to FLAG mode, or long-press a floe, to mark ice you believe is thin. A correct flag lays a plank bridge you can step across — flagged cracks make safe paths. Flagging thick ice costs a heart, so flag only what the clues prove. Stepping on unflagged thin ice cracks it, costs one of your three hearts and throws you back; plank the cracked floe to cross it.\n\nPROBE tests sound the ice beside you without stepping, but probes are few. Wider, deeper fields with more thin ice wait as levels rise.",
		"hint": "Clues count thin neighbours",
		"motif": "icefield",
		"has_levels": true,
		"bg_top": Color(0.05, 0.16, 0.34), "bg_bot": Color(0.10, 0.30, 0.48),
		"accent": Color(0.45, 0.85, 1.0), "accent2": Color(1.0, 0.42, 0.34),
		"panel": Color(0.07, 0.20, 0.38, 0.94),
	}

func reset_game() -> void:
	cols = mini(6 + (level - 1) / 3, 8)
	rows = mini(8 + (level - 1) / 2, 10)
	var density: float = minf(0.15 + 0.004 * float(level - 1), 0.175)
	thin_total = maxi(6, int(round(float(cols * rows) * density)))
	hearts = 3
	probes = mini(3 + (level - 1) / 4, 5)
	visited.clear()
	flagged.clear()
	cracked.clear()
	probed.clear()
	flag_scored.clear()
	pos = Vector2i(-1, -1)
	started = false
	mode = 0
	finished = false
	game_t = 0.0
	press_active = false
	popup_n = 0
	deny_t = 0.0
	hop_t = 0.0
	_freeze()
	_layout()

func _freeze() -> void:
	# Lay thin ice, but first carve a guaranteed safe route: a random
	# walk from the bottom row to the top row stays thick.
	thin.clear()
	var route: Dictionary = {}
	safe_route = route
	var x: int = rng.randi() % cols
	for y in range(rows - 1, -1, -1):
		route[Vector2i(x, y)] = true
		x = clampi(x + rng.randi_range(-1, 1), 0, cols - 1)
	var cells: Array = []
	for y in rows:
		for cx in cols:
			var p := Vector2i(cx, y)
			if not route.has(p):
				cells.append(p)
	for i in range(cells.size() - 1, 0, -1):
		var j: int = rng.randi() % (i + 1)
		var tmp: Variant = cells[i]
		cells[i] = cells[j]
		cells[j] = tmp
	for i in mini(thin_total, cells.size()):
		thin[cells[i]] = true
	thin_total = thin.size()

func _layout() -> void:
	cell_px = minf(minf((W() - 56.0) / float(cols), 636.0 / float(rows)), 96.0)
	origin = Vector2((W() - cell_px * float(cols)) / 2.0, 232.0)

func _board_bottom() -> float:
	return origin.y + cell_px * float(rows)

func _far_shore() -> Rect2:
	_layout()
	return Rect2(origin.x - 14.0, 180.0, cell_px * float(cols) + 28.0, 44.0)

func _near_shore() -> Rect2:
	_layout()
	return Rect2(origin.x - 14.0, _board_bottom() + 8.0,
		cell_px * float(cols) + 28.0, 44.0)

func _center(p: Vector2i) -> Vector2:
	return origin + Vector2((float(p.x) + 0.5) * cell_px,
		(float(p.y) + 0.5) * cell_px)

func _in_bounds(p: Vector2i) -> bool:
	return p.x >= 0 and p.y >= 0 and p.x < cols and p.y < rows

func _neighbours(p: Vector2i) -> Array:
	var out: Array = []
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			if dx == 0 and dy == 0:
				continue
			var q := Vector2i(p.x + dx, p.y + dy)
			if _in_bounds(q):
				out.append(q)
	return out

func _clue(p: Vector2i) -> int:
	var n: int = 0
	for q in _neighbours(p):
		if thin.has(q):
			n += 1
	return n

func _adjacent(p: Vector2i) -> bool:
	if pos.y < 0:
		return p.y == rows - 1
	return absi(p.x - pos.x) <= 1 and absi(p.y - pos.y) <= 1 and p != pos

func _fmt_time(t: float) -> String:
	var s: int = int(t)
	return "%d:%02d" % [s / 60, s % 60]

# ------------------------------------------------------------ actions
func _popup_low(text: String, col: Color) -> void:
	if deny_t > 0.0:
		return
	deny_t = 0.7
	popup_n += 1
	var px: float = W() / 2.0 + float((popup_n % 3) - 1) * 150.0
	popup(Vector2(px, minf(_near_shore().position.y + 96.0, 992.0)), text, col)

func _make_first_safe(p: Vector2i) -> void:
	if not thin.has(p):
		return
	thin.erase(p)
	var guard: int = 0
	while guard < 400:
		guard += 1
		var cand := Vector2i(rng.randi() % cols, rng.randi() % rows)
		if thin.has(cand) or cand == p or cand.y == rows - 1 \
				or safe_route.has(cand) or flagged.has(cand) \
				or probed.has(cand) or visited.has(cand) \
				or cracked.has(cand):
			continue
		thin[cand] = true
		thin_total = thin.size()
		return
	thin_total = thin.size()

func _step(p: Vector2i) -> void:
	if finished or not _in_bounds(p):
		return
	if pos.y >= 0 and p == pos:
		return
	if not _adjacent(p):
		_popup_low("Too far — step to a neighbour", Color(1.0, 0.85, 0.60))
		sfx("tap", 0.8)
		return
	if flagged.has(p) and not thin.has(p):
		_popup_low("Flagged — unflag to step", Color(1.0, 0.85, 0.60))
		sfx("tap", 0.8)
		return
	if cracked.has(p) and not flagged.has(p):
		_popup_low("Cracked! Flag it to plank it", Color(1.0, 0.85, 0.60))
		sfx("tap", 0.8)
		return
	if not started:
		started = true
		if not flagged.has(p):
			_make_first_safe(p)
	if thin.has(p) and not flagged.has(p):
		# thin ice gives way: heart lost, thrown back, floe cracked
		cracked[p] = true
		probed[p] = true
		hearts -= 1
		do_shake(11.0)
		buzz(90)
		sfx("hit", 0.8)
		burst(_center(p), Color(0.75, 0.92, 1.0), 24, 300.0)
		popup(Vector2(clampf(_center(p).x, 150.0, W() - 150.0),
			_center(p).y - cell_px * 0.62),
			"Thin ice! Hearts %d/3" % hearts, Color(1.0, 0.55, 0.45))
		_update_hud()
		if hearts <= 0:
			finished = true
			game_over(false,
				"The ice gave way three times.\nYou reached row %d of %d." % [
				rows - pos.y if pos.y >= 0 else 0, rows])
		return
	var fresh: bool = not visited.has(p)
	pos = p
	hop_t = 1.0
	visited[p] = true
	probed[p] = thin.has(p)
	if fresh:
		var pts: int = 10 + (rows - 1 - p.y) * 2
		add_score(pts, Vector2(clampf(_center(p).x, 120.0, W() - 120.0),
			_center(p).y - cell_px * 0.62), Color(0.75, 0.95, 1.0))
		burst(_center(p), accent(), 10, 200.0)
	sfx("pop", 1.0 + float(rows - p.y) * 0.03)
	buzz(14)
	_update_hud()

func _cross() -> void:
	if finished:
		return
	if pos.y != 0:
		_popup_low("Reach the top row first!", Color(1.0, 0.85, 0.60))
		sfx("tap", 0.8)
		return
	finished = true
	var right_flags: int = 0
	var wrong_flags: int = 0
	for p in flagged.keys():
		if thin.has(p):
			right_flags += 1
		else:
			wrong_flags += 1
	var flag_bonus: int = maxi(0, right_flags * 20 - wrong_flags * 10)
	var heart_bonus: int = hearts * 100
	var time_bonus: int = maxi(0, 240 - int(game_t) * 2)
	add_score(250 + thin_total * 15 + flag_bonus + heart_bonus + time_bonus)
	for i in 4:
		burst(Vector2(W() * (0.2 + 0.2 * float(i)), 240.0),
			[accent(), accent2(), Color(1.0, 0.85, 0.45),
			Color(0.55, 1.0, 0.65)][i], 26, 340.0)
	game_over(true,
		"Crossed in %s!\nFlags +%d  •  Hearts +%d  •  Speed +%d" % [
		_fmt_time(game_t), flag_bonus, heart_bonus, time_bonus])

func _retreat() -> void:
	if finished or pos.y < 0:
		return
	pos = Vector2i(pos.x, -1)
	hop_t = 1.0
	sfx("bounce", 0.9)
	buzz(12)
	_update_hud()

func _toggle_flag(p: Vector2i) -> void:
	if finished or visited.has(p):
		return
	if flagged.has(p):
		flagged.erase(p)
		sfx("tap", 0.8)
	else:
		flagged[p] = true
		burst(_center(p), accent2(), 7, 150.0)
		# Patch 13: the plank (or its absence) reveals whether a
		# flag was right, so a wrong flag must cost a heart —
		# otherwise flag-and-look identifies every thin floe free.
		# Correct flags pay only the crossing flag bonus.
		if thin.has(p):
			sfx("select", 1.15)
		else:
			hearts -= 1
			do_shake(9.0)
			buzz(80)
			sfx("fail", 0.85)
			popup(Vector2(clampf(_center(p).x, 170.0, W() - 170.0),
				_center(p).y - cell_px * 0.62),
				"Thick ice! Hearts %d/3" % hearts,
				Color(1.0, 0.55, 0.45))
			if hearts <= 0:
				finished = true
				_update_hud()
				game_over(false,
					"Wrong flags broke the crossing.\nYou reached row %d of %d." % [
					rows - pos.y if pos.y >= 0 else 0, rows])
				return
	buzz(14)
	_update_hud()

func _probe(p: Vector2i) -> void:
	if finished or visited.has(p) or probed.has(p):
		return
	if not _adjacent(p):
		_popup_low("Probe only beside you", Color(1.0, 0.85, 0.60))
		sfx("tap", 0.8)
		return
	if probes <= 0:
		_popup_low("No probes left!", Color(1.0, 0.60, 0.52))
		sfx("fail", 0.85)
		return
	probes -= 1
	probed[p] = thin.has(p)
	score = maxi(0, score - 10)
	if thin.has(p):
		popup(Vector2(clampf(_center(p).x, 150.0, W() - 150.0),
			_center(p).y - cell_px * 0.62), "Thin — flag & plank it",
			Color(1.0, 0.62, 0.52))
		sfx("hit", 1.2)
	else:
		popup(Vector2(clampf(_center(p).x, 150.0, W() - 150.0),
			_center(p).y - cell_px * 0.62), "Thick ice — safe",
			Color(0.60, 1.0, 0.72))
		sfx("collect", 1.15)
	burst(_center(p), Color(0.85, 0.95, 1.0), 12, 200.0)
	buzz(18)
	_update_hud()

func tick_game(delta: float) -> void:
	if finished:
		return
	game_t += delta
	deny_t = maxf(0.0, deny_t - delta)
	hop_t = maxf(0.0, hop_t - delta * 4.0)
	if press_active and not long_done and game_t - press_t > 0.45:
		long_done = true
		if _in_bounds(press_cell):
			_toggle_flag(press_cell)

func hud_text() -> String:
	return "Lv%d Flags %d/%d" % [level, flagged.size(), thin_total]

# ---------------------------------------------------------------- input
func _btn_rect(i: int) -> Rect2:
	var bw: float = (W() - 56.0 - 24.0) / 3.0
	return Rect2(28.0 + float(i) * (bw + 12.0), H() - 250.0, bw, 84.0)

func _cell_at(pt: Vector2) -> Vector2i:
	_layout()
	var gx: int = int(floor((pt.x - origin.x) / cell_px))
	var gy: int = int(floor((pt.y - origin.y) / cell_px))
	var p := Vector2i(gx, gy)
	return p if _in_bounds(p) else Vector2i(-1, -1)

func press(pt: Vector2) -> void:
	_layout()
	for i in 3:
		if _btn_rect(i).has_point(pt):
			mode = i
			sfx("tap", 1.1 + float(i) * 0.12)
			return
	if _far_shore().has_point(pt):
		_cross()
		return
	if _near_shore().has_point(pt):
		_retreat()
		return
	var p: Vector2i = _cell_at(pt)
	if _in_bounds(p):
		press_cell = p
		press_t = game_t
		press_active = true
		long_done = false

func release(pt: Vector2) -> void:
	if not press_active:
		return
	press_active = false
	if long_done or finished:
		return
	if pt.distance_to(_center(press_cell)) > cell_px * 1.6:
		return
	if mode == 1:
		_toggle_flag(press_cell)
	elif mode == 2:
		_probe(press_cell)
	else:
		_step(press_cell)

# ---------------------------------------------------------------- drawing
func _hash2(x: int, y: int, k: int) -> float:
	var v: int = (x * 374761393 + y * 668265263 + k * 1442695041) & 0x7fffffff
	return float(v % 1000) / 1000.0

func _draw_explorer(c: Control, ctr: Vector2, s: float) -> void:
	# Little parka explorer: hood, face, body, scarf, boots.
	var hop: float = hop_t * hop_t * 14.0
	var b: Vector2 = ctr + Vector2(0, -hop)
	c.draw_circle(ctr + Vector2(0, s * 0.42), s * 0.30, Color(0, 0, 0, 0.22))
	# body
	c.draw_polygon(PackedVector2Array([
		b + Vector2(-s * 0.26, s * 0.42), b + Vector2(-s * 0.30, -s * 0.02),
		b + Vector2(s * 0.30, -s * 0.02), b + Vector2(s * 0.26, s * 0.42)]),
		PackedColorArray([accent2()]))
	rrect(c, Rect2(b + Vector2(-s * 0.30, s * 0.16), Vector2(s * 0.60, s * 0.10)),
		5, Color(1.0, 0.85, 0.40))
	# arms
	c.draw_line(b + Vector2(-s * 0.28, s * 0.04), b + Vector2(-s * 0.42, s * 0.30),
		accent2().darkened(0.12), s * 0.13, true)
	c.draw_line(b + Vector2(s * 0.28, s * 0.04), b + Vector2(s * 0.42, s * 0.30),
		accent2().darkened(0.12), s * 0.13, true)
	# hood + face
	c.draw_circle(b + Vector2(0, -s * 0.24), s * 0.30, Color(0.98, 0.94, 0.86))
	c.draw_circle(b + Vector2(0, -s * 0.22), s * 0.21, Color(0.98, 0.80, 0.64))
	c.draw_circle(b + Vector2(-s * 0.08, -s * 0.25), s * 0.032, INK)
	c.draw_circle(b + Vector2(s * 0.08, -s * 0.25), s * 0.032, INK)
	c.draw_arc(b + Vector2(0, -s * 0.18), s * 0.09, 0.25, PI - 0.25, 12,
		Color(0.72, 0.38, 0.30), 3.0, true)
	c.draw_circle(b + Vector2(-s * 0.15, -s * 0.16), s * 0.05,
		Color(1.0, 0.62, 0.58, 0.8))
	c.draw_circle(b + Vector2(s * 0.15, -s * 0.16), s * 0.05,
		Color(1.0, 0.62, 0.58, 0.8))
	# scarf tail waving
	var wave: float = sin(time_alive * 5.0) * s * 0.04
	c.draw_polygon(PackedVector2Array([
		b + Vector2(s * 0.16, -s * 0.06), b + Vector2(s * 0.44, s * 0.02 + wave),
		b + Vector2(s * 0.40, s * 0.16 + wave), b + Vector2(s * 0.14, s * 0.08)]),
		PackedColorArray([Color(1.0, 0.85, 0.40)]))
	# boots
	rrect(c, Rect2(b + Vector2(-s * 0.26, s * 0.40), Vector2(s * 0.22, s * 0.11)),
		5, Color(0.30, 0.20, 0.14))
	rrect(c, Rect2(b + Vector2(s * 0.04, s * 0.40), Vector2(s * 0.22, s * 0.11)),
		5, Color(0.30, 0.20, 0.14))

func _draw_flag(c: Control, ctr: Vector2, s: float) -> void:
	var base: Vector2 = ctr + Vector2(s * 0.08, s * 0.30)
	var tip: Vector2 = ctr + Vector2(s * 0.08, -s * 0.44)
	c.draw_line(base, tip, Color(0.45, 0.32, 0.20), 5.0, true)
	var wave: float = sin(time_alive * 5.0 + ctr.x * 0.04) * 3.0
	c.draw_polygon(PackedVector2Array([tip,
		tip + Vector2(s * 0.36, s * 0.11 + wave),
		tip + Vector2(0, s * 0.24)]), PackedColorArray([accent2()]))
	c.draw_circle(tip, 4.5, Color(1.0, 0.85, 0.40))

func _draw_planks(c: Control, ctr: Vector2, s: float) -> void:
	for k in 3:
		var py: float = ctr.y + (float(k) - 1.0) * s * 0.24
		rrect(c, Rect2(ctr.x - s * 0.44, py - s * 0.10, s * 0.88, s * 0.20),
			6, Color(0.72, 0.52, 0.30), Color(0.48, 0.34, 0.18), 2)
		c.draw_line(Vector2(ctr.x - s * 0.36, py), Vector2(ctr.x + s * 0.36, py),
			Color(0.58, 0.40, 0.22), 2.5, true)

func _draw_cracks(c: Control, ctr: Vector2, s: float, seed_x: int, seed_y: int,
		col: Color) -> void:
	for k in 5:
		var a: float = _hash2(seed_x, seed_y, k + 5) * TAU
		var mid: Vector2 = ctr + Vector2(cos(a), sin(a)) * s * 0.22
		var endp: Vector2 = ctr + Vector2(cos(a + 0.35), sin(a + 0.35)) * s * 0.44
		c.draw_line(ctr, mid, col, 3.0, true)
		c.draw_line(mid, endp, col, 2.5, true)

func draw_game(c: Control) -> void:
	_layout()
	var w: float = W()
	# status panel: thin count, hearts, timer
	var panel := Rect2(28.0, 100.0, w - 56.0, 66.0)
	rrect(c, panel, 22, CREAM, Color(0.55, 0.75, 0.90), 2)
	var py: float = panel.get_center().y
	_draw_cracks(c, Vector2(72.0, py), 52.0, 3, 3, Color(0.20, 0.45, 0.68))
	dtext(c, "%d thin" % thin_total, Vector2(166.0, py), 31, INK)
	for i in 3:
		var sp := Vector2(w / 2.0 - 44.0 + float(i) * 44.0, py)
		var alive: bool = i < hearts
		c.draw_polygon(heart_points(sp, 19.0),
			PackedColorArray([Color(0.92, 0.30, 0.34) if alive
				else Color(0.78, 0.82, 0.86)]))
	dtext(c, _fmt_time(game_t), Vector2(w - 92.0, py), 32, INK)
	# pine trees flanking the field
	for side in [-1.0, 1.0]:
		var bx: float = w / 2.0 + side * (cell_px * float(cols) / 2.0 + 56.0)
		for k in 5:
			var by: float = 330.0 + float(k) * 140.0
			var sway: float = sin(time_alive * 1.3 + float(k) * 1.9 + side) * 2.0
			c.draw_polygon(PackedVector2Array([
				Vector2(bx - 30.0, by), Vector2(bx + sway, by - 74.0),
				Vector2(bx + 30.0, by)]),
				PackedColorArray([Color(0.10, 0.38, 0.30)]))
			c.draw_polygon(PackedVector2Array([
				Vector2(bx - 21.0, by - 34.0), Vector2(bx + sway, by - 92.0),
				Vector2(bx + 21.0, by - 34.0)]),
				PackedColorArray([Color(0.14, 0.48, 0.34)]))
			c.draw_circle(Vector2(bx + sway, by - 92.0), 7.0, Color.WHITE)
			rrect(c, Rect2(bx - 5.0, by, 10.0, 16.0), 3,
				Color(0.36, 0.24, 0.16))
	# shores
	_draw_shore(c, _far_shore(), true)
	_draw_shore(c, _near_shore(), false)
	# ice field backing
	var board := Rect2(origin, Vector2(cell_px * float(cols),
		cell_px * float(rows)))
	rrect(c, board.grow(10.0), 20, Color(0.16, 0.42, 0.66),
		Color(0.75, 0.92, 1.0, 0.7), 3)
	for y in rows:
		for x in cols:
			_draw_cell(c, Vector2i(x, y))
	# reachable hint ring around neighbours in step mode
	if mode == 0 and not finished:
		for y in rows:
			for x in cols:
				var p := Vector2i(x, y)
				if _adjacent(p) and not visited.has(p):
					var pulse: float = 0.45 + 0.30 * sin(time_alive * 4.0)
					c.draw_rect(Rect2(origin + Vector2(float(x) * cell_px,
						float(y) * cell_px), Vector2(cell_px, cell_px)).grow(-4.0),
						Color(1, 1, 1, pulse), false, 3.0)
	# explorer
	if pos.y >= 0:
		_draw_explorer(c, _center(pos) + Vector2(0, -cell_px * 0.06), cell_px * 0.92)
	else:
		var sx: float = w / 2.0 if pos.x < 0 else _center(Vector2i(pos.x, 0)).x
		_draw_explorer(c, Vector2(sx, _near_shore().get_center().y - 16.0), 74.0)
	# mode line + buttons + footer
	var mode_y: float = minf(_near_shore().position.y + 84.0, H() - 282.0)
	rrect(c, Rect2(w / 2.0 - 320.0, mode_y - 24.0, 640.0, 48.0), 24,
		Color(0.05, 0.16, 0.30, 0.88), Color(1, 1, 1, 0.25), 2)
	var mode_text: Array = ["STEP mode — tap a neighbouring floe",
		"FLAG mode — mark thin ice, lay planks",
		"PROBE mode — sound the ice beside you"]
	dtext(c, str(mode_text[mode]), Vector2(w / 2.0, mode_y), 26,
		Color(0.92, 0.98, 1.0))
	for i in 3:
		_draw_btn(c, i)
	dtext(c, "Flags lay planks over thin ice",
		Vector2(w / 2.0, H() - 140.0), 26, Color(0.88, 0.96, 1.0), false)

func _draw_shore(c: Control, rect: Rect2, far: bool) -> void:
	var ready: bool = far and pos.y == 0 and not finished
	var base: Color = Color(0.55, 0.92, 0.62) if ready else Color(0.94, 0.98, 1.0)
	rrect(c, rect, 20, base, Color(0.55, 0.75, 0.90), 2)
	# snow sparkle + little pines
	for k in 9:
		var px: float = rect.position.x + 26.0 + float(k) * (rect.size.x - 52.0) / 8.0
		c.draw_circle(Vector2(px, rect.position.y + 12.0 + float(k % 2) * 18.0),
			3.0, Color(0.70, 0.88, 1.0))
	for side in [0.0, 1.0]:
		var tx: float = rect.position.x + 30.0 + side * (rect.size.x - 60.0)
		var ty: float = rect.get_center().y + 14.0
		c.draw_polygon(PackedVector2Array([Vector2(tx - 15, ty),
			Vector2(tx, ty - 38), Vector2(tx + 15, ty)]),
			PackedColorArray([Color(0.12, 0.42, 0.30)]))
		c.draw_polygon(PackedVector2Array([Vector2(tx - 10, ty - 16),
			Vector2(tx, ty - 46), Vector2(tx + 10, ty - 16)]),
			PackedColorArray([Color(0.16, 0.52, 0.36)]))
		c.draw_circle(Vector2(tx, ty - 46), 5.0, Color.WHITE)
	dtext(c, "FAR SHORE — tap to cross!" if ready
		else ("FAR SHORE" if far else "NEAR SHORE"),
		rect.get_center(), 27, Color(0.08, 0.38, 0.20) if ready else INK)

func _draw_btn(c: Control, i: int) -> void:
	var rect: Rect2 = _btn_rect(i)
	var active: bool = mode == i
	var base: Color = Color(0.10, 0.26, 0.44, 0.95)
	if active:
		base = [Color(0.09, 0.42, 0.62), Color(0.68, 0.25, 0.20),
			Color(0.10, 0.42, 0.30)][i]
	rrect(c, rect, 24, base, Color(1, 1, 1, 0.75 if active else 0.35),
		3 if active else 2)
	rrect(c, Rect2(rect.position + Vector2(8, 6),
		Vector2(rect.size.x - 16, 26)), 13,
		Color(1, 1, 1, 0.12 if active else 0.08))
	var ctr: Vector2 = rect.get_center()
	if i == 0:
		_draw_explorer(c, ctr + Vector2(-66.0, 2.0), 58.0)
		dtext(c, "STEP", ctr + Vector2(32.0, 0), 33, Color.WHITE)
	elif i == 1:
		_draw_flag(c, ctr + Vector2(-70.0, 14.0), 62.0)
		dtext(c, "FLAG", ctr + Vector2(30.0, 0), 33, Color.WHITE)
	else:
		dtext(c, "PROBE x%d" % probes, ctr, 31,
			Color.WHITE if probes > 0 else Color(1, 1, 1, 0.75))

func _draw_cell(c: Control, p: Vector2i) -> void:
	var ctr: Vector2 = _center(p)
	var rect := Rect2(origin + Vector2(float(p.x) * cell_px,
		float(p.y) * cell_px), Vector2(cell_px, cell_px)).grow(-2.0)
	var checker: bool = (p.x + p.y) % 2 == 0
	var ice: Color = Color(0.78, 0.92, 1.0) if checker else Color(0.66, 0.86, 0.98)
	if visited.has(p):
		ice = Color(0.94, 0.99, 1.0) if checker else Color(0.88, 0.96, 1.0)
	rrect(c, rect, 10, ice, Color(0.45, 0.72, 0.92, 0.55), 1)
	# faint floe sheen
	c.draw_line(rect.position + Vector2(8, 10),
		rect.position + Vector2(rect.size.x * 0.45, 10),
		Color(1, 1, 1, 0.55), 4.0, true)
	if press_active and press_cell == p:
		rrect(c, rect, 10, Color(1, 1, 1, 0.35))
	var is_thin: bool = thin.has(p)
	if cracked.has(p) and not flagged.has(p):
		# broken floe: dark water hole with jagged rim
		c.draw_circle(ctr, cell_px * 0.40, Color(0.08, 0.30, 0.52))
		c.draw_circle(ctr + Vector2(-cell_px * 0.10, -cell_px * 0.08),
			cell_px * 0.26, Color(0.14, 0.42, 0.66))
		_draw_cracks(c, ctr, cell_px * 0.95, p.x, p.y, Color(0.35, 0.62, 0.85))
	elif flagged.has(p) and is_thin:
		# plank bridge over flagged thin ice
		_draw_cracks(c, ctr, cell_px * 0.9, p.x, p.y, Color(0.45, 0.70, 0.90))
		_draw_planks(c, ctr, cell_px * 0.96)
		_draw_flag(c, ctr + Vector2(cell_px * 0.30, -cell_px * 0.18), cell_px * 0.62)
		if visited.has(p) and p != pos:
			c.draw_circle(ctr + Vector2(-cell_px * 0.30, cell_px * 0.30),
				cell_px * 0.24, Color(0.94, 0.99, 1.0, 0.92))
			_draw_clue(c, ctr + Vector2(-cell_px * 0.30, cell_px * 0.30), p, 0.42)
	elif flagged.has(p):
		_draw_flag(c, ctr, cell_px * 0.96)
		if finished:
			var r2: float = cell_px * 0.26
			c.draw_line(ctr + Vector2(-r2, r2 * 0.5),
				ctr + Vector2(r2, r2 * 1.2), Color(0.85, 0.22, 0.18), 7.0, true)
			c.draw_line(ctr + Vector2(r2, r2 * 0.5),
				ctr + Vector2(-r2, r2 * 1.2), Color(0.85, 0.22, 0.18), 7.0, true)
	elif visited.has(p):
		if p != pos:
			_draw_clue(c, ctr, p, 0.52)
		# footprints trailing the route
		c.draw_circle(ctr + Vector2(-cell_px * 0.14, cell_px * 0.30),
			cell_px * 0.055, Color(0.55, 0.78, 0.94))
		c.draw_circle(ctr + Vector2(cell_px * 0.14, cell_px * 0.36),
			cell_px * 0.055, Color(0.55, 0.78, 0.94))
	elif probed.has(p):
		if bool(probed[p]):
			_draw_cracks(c, ctr, cell_px * 0.92, p.x, p.y,
				Color(0.20, 0.48, 0.72))
			c.draw_arc(ctr, cell_px * 0.42, 0, TAU, 32,
				Color(0.92, 0.36, 0.30), 4.0, true)
		else:
			c.draw_arc(ctr, cell_px * 0.34, 0, TAU, 32,
				Color(0.20, 0.72, 0.42), 4.5, true)
			c.draw_line(ctr + Vector2(-cell_px * 0.16, 0),
				ctr + Vector2(-cell_px * 0.04, cell_px * 0.14),
				Color(0.20, 0.72, 0.42), 6.0, true)
			c.draw_line(ctr + Vector2(-cell_px * 0.04, cell_px * 0.14),
				ctr + Vector2(cell_px * 0.20, -cell_px * 0.16),
				Color(0.20, 0.72, 0.42), 6.0, true)
	elif finished and is_thin:
		_draw_cracks(c, ctr, cell_px * 0.92, p.x, p.y, Color(0.25, 0.52, 0.76))

func _draw_clue(c: Control, ctr: Vector2, p: Vector2i, scale_f: float) -> void:
	var clue: int = _clue(p)
	if clue > 0:
		dtext(c, str(clue), ctr, int(cell_px * scale_f), CLUE_COLS[clue])
	else:
		c.draw_circle(ctr, cell_px * 0.07, Color(0.45, 0.72, 0.88))

# ---------------------------------------------------------------- bot
func selftest_step(i: int) -> void:
	# Crosser bot, paced so the crossing is still mid-field in the
	# screenshots: flags floes the clues force thin, steps to
	# neighbours the clues force safe (preferring upward progress),
	# and peeks rather than cracking ice when no clue forces a move.
	if finished or i % 30 != 0:
		return
	if pos.y == 0:
		_cross()
		return
	# deduction from visited clues
	var forced_thin: Array = []
	var forced_safe: Dictionary = {}
	for p in visited.keys():
		var clue: int = _clue(p)
		var known: int = 0
		var unknown: Array = []
		for q in _neighbours(p):
			if flagged.has(q) or cracked.has(q) \
					or (probed.has(q) and bool(probed[q])):
				known += 1
			elif not visited.has(q) and not (probed.has(q) and not bool(probed[q])):
				unknown.append(q)
		if unknown.is_empty():
			continue
		if known == clue:
			for q in unknown:
				forced_safe[q] = true
		elif clue - known == unknown.size():
			for q in unknown:
				if not forced_thin.has(q):
					forced_thin.append(q)
	for q in forced_thin:
		if not flagged.has(q):
			_toggle_flag(q)
			return
	# step: best adjacent floe (deduced safe or planked, most upward)
	var best := Vector2i(-1, -1)
	var best_rank: int = -999
	for y in rows:
		for x in cols:
			var p := Vector2i(x, y)
			if visited.has(p) or not _adjacent(p):
				continue
			var ok: bool = forced_safe.has(p) \
				or (flagged.has(p) and thin.has(p)) \
				or (probed.has(p) and not bool(probed[p]))
			if not ok:
				continue
			var rank: int = (rows - p.y) * 4 - absi(p.x - maxi(pos.x, cols / 2))
			if rank > best_rank:
				best_rank = rank
				best = p
	if best.x >= 0:
		_step(best)
		return
	# no forced move: peek — flag a thin floe beside the route, else
	# step on the safest-looking thick floe toward the far shore
	for y in rows:
		for x in cols:
			var p := Vector2i(x, y)
			if _adjacent(p) and thin.has(p) and not flagged.has(p) \
					and not visited.has(p) and (i / 30) % 3 == 2:
				_toggle_flag(p)
				return
	var pick := Vector2i(-1, -1)
	var pick_rank: int = -999
	for y in rows:
		for x in cols:
			var p := Vector2i(x, y)
			if visited.has(p) or flagged.has(p) or thin.has(p) \
					or not _adjacent(p):
				continue
			var rank2: int = (rows - p.y) * 4 - absi(p.x - maxi(pos.x, cols / 2))
			if rank2 > pick_rank:
				pick_rank = rank2
				pick = p
	if pick.x >= 0:
		_step(pick)

# Menu motif (extracted verbatim from core draw_menu_art, "icefield" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	center.y += 30
	# frozen lake panel: shores, clue floes, a plank bridge
	# over flagged thin ice, explorer mid-crossing
	var ifl_panel := Rect2(center + Vector2(-196, -152),
		Vector2(392, 304))
	rrect(c, ifl_panel, 30, Color(0.10, 0.30, 0.52))
	# far + near shores with pines
	for ifl_shore in 2:
		var ifl_sy: float = -152.0 if ifl_shore == 0 else 106.0
		rrect(c, Rect2(center + Vector2(-196, ifl_sy),
			Vector2(392, 46)), 20, Color(0.94, 0.98, 1.0))
		for ifl_k in 4:
			var ifl_tx: float = [-168.0, -118.0, 118.0, 168.0][ifl_k] \
				+ float(ifl_shore) * 12.0
			var ifl_ty: float = ifl_sy + 40.0
			c.draw_polygon(PackedVector2Array([
				center + Vector2(ifl_tx - 15, ifl_ty),
				center + Vector2(ifl_tx, ifl_ty - 38),
				center + Vector2(ifl_tx + 15, ifl_ty)]),
				PackedColorArray([Color(0.12, 0.42, 0.30)]))
			c.draw_circle(center + Vector2(ifl_tx, ifl_ty - 38),
				5.0, Color.WHITE)
	dtext(c, "FAR SHORE", center + Vector2(0, -130), 26,
		Color(0.10, 0.24, 0.38))
	# floe grid 5x3 with clues, cracks and planks
	var ifl_clues: Array = ["1", "2", "", "1", "3",
		"", "1", "P", "2", "", "2", "", "1", "X", "1"]
	for ifl_y in 3:
		for ifl_x in 5:
			var ifl_p: Vector2 = center + Vector2(
				-152.0 + float(ifl_x) * 76.0,
				-66.0 + float(ifl_y) * 70.0)
			var ifl_ice: Color = Color(0.78, 0.92, 1.0) \
				if (ifl_x + ifl_y) % 2 == 0 \
				else Color(0.66, 0.86, 0.98)
			rrect(c, Rect2(ifl_p - Vector2(35, 32),
				Vector2(70, 64)), 12, ifl_ice,
				Color(0.45, 0.72, 0.92, 0.6), 2)
			var ifl_ch: String = str(
				ifl_clues[ifl_y * 5 + ifl_x])
			if ifl_ch == "P":
				# plank bridge + flag over thin ice
				for ifl_pk in 3:
					var ifl_py: float = ifl_p.y \
						+ (float(ifl_pk) - 1.0) * 18.0
					rrect(c, Rect2(ifl_p.x - 32.0,
						ifl_py - 7.0, 64.0, 14.0), 5,
						Color(0.72, 0.52, 0.30),
						Color(0.48, 0.34, 0.18), 2)
				c.draw_line(ifl_p + Vector2(22, 16),
					ifl_p + Vector2(22, -30),
					Color(0.45, 0.32, 0.20), 4.0, true)
				var ifl_wave: float = sin(time_alive * 5.0) * 3.0
				c.draw_polygon(PackedVector2Array([
					ifl_p + Vector2(22, -30),
					ifl_p + Vector2(48, -22 + ifl_wave),
					ifl_p + Vector2(22, -13)]),
					PackedColorArray([accent2()]))
			elif ifl_ch == "X":
				# cracked floe: dark water + crack lines
				c.draw_circle(ifl_p, 24.0, Color(0.08, 0.30, 0.52))
				for ifl_ck in 5:
					var ifl_a: float = float(ifl_ck) * TAU / 5.0 + 0.4
					c.draw_line(ifl_p, ifl_p + Vector2(cos(ifl_a),
						sin(ifl_a)) * 30.0,
						Color(0.35, 0.62, 0.85), 3.0, true)
			elif ifl_ch != "":
				dtext(c, ifl_ch, ifl_p, 36,
					[Color(0.08, 0.38, 0.68), Color(0.05, 0.44, 0.37),
					Color(0.48, 0.38, 0.03)][int(ifl_ch) - 1])
	# footprint trail from near shore to the explorer
	for ifl_fk in 4:
		var ifl_fp: Vector2 = center + Vector2(
			-76.0 + float(ifl_fk) * 30.0, 96.0 - float(ifl_fk) * 34.0)
		c.draw_circle(ifl_fp, 5.0, Color(0.55, 0.78, 0.94))
	# explorer in a red parka on the middle floe
	var ifl_e: Vector2 = center + Vector2(0, -2.0) \
		+ Vector2(0, sin(time_alive * 2.4) * 3.0)
	c.draw_circle(ifl_e + Vector2(0, 30), 24.0, Color(0, 0, 0, 0.20))
	c.draw_polygon(PackedVector2Array([
		ifl_e + Vector2(-20, 30), ifl_e + Vector2(-23, -2),
		ifl_e + Vector2(23, -2), ifl_e + Vector2(20, 30)]),
		PackedColorArray([accent2()]))
	rrect(c, Rect2(ifl_e + Vector2(-23, 11), Vector2(46, 8)), 4,
		Color(1.0, 0.85, 0.40))
	c.draw_circle(ifl_e + Vector2(0, -18), 23.0,
		Color(0.98, 0.94, 0.86))
	c.draw_circle(ifl_e + Vector2(0, -16), 16.0,
		Color(0.98, 0.80, 0.64))
	c.draw_circle(ifl_e + Vector2(-6, -19), 2.6, Color(0.10, 0.24, 0.38))
	c.draw_circle(ifl_e + Vector2(6, -19), 2.6, Color(0.10, 0.24, 0.38))
	c.draw_arc(ifl_e + Vector2(0, -13), 7.0, 0.25, PI - 0.25, 12,
		Color(0.72, 0.38, 0.30), 3.0, true)
	var ifl_swave: float = sin(time_alive * 5.0) * 3.0
	c.draw_polygon(PackedVector2Array([
		ifl_e + Vector2(12, -4), ifl_e + Vector2(34, 2 + ifl_swave),
		ifl_e + Vector2(31, 12 + ifl_swave), ifl_e + Vector2(11, 6)]),
		PackedColorArray([Color(1.0, 0.85, 0.40)]))
	# sparkle stars on the ice
	for ifl_sk in 4:
		var ifl_sp: Vector2 = center + Vector2(
			-150.0 + float(ifl_sk) * 98.0,
			-92.0 + float(ifl_sk % 2) * 168.0)
		c.draw_polygon(star_points(ifl_sp, 11.0, 5.0),
			PackedColorArray([Color(1, 1, 1, 0.85)]))
	rrect(c, ifl_panel, 30, Color(0, 0, 0, 0),
		Color(0.55, 0.80, 0.98), 8)
