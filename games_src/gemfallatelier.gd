# Gemfall Atelier — match-3 with atelier orders: fill each level's gem order
# before your moves run out. Match 4+ forges a line-clearing star gem.
extends "res://scripts/core.gd"

const COLS := 7
const ROWS := 9
const TYPES := 6
var grid: Array = []          # grid[y][x] = type int, -1 empty; special flag in specials
var specials: Array = []      # bool per cell (star gem)
var cell: float = 88.0
var origin := Vector2.ZERO
var selected := Vector2i(-1, -1)
var moves_left: int = 25
var order_type: int = 0
var order_need: int = 20
var order_got: int = 0
var target_score: int = 3000
var busy: float = 0.0
var fall_off: Dictionary = {} # "x,y" -> pixel offset animating to 0
var gem_cols: Array[Color] = [
	Color(0.95, 0.30, 0.42), Color(0.25, 0.75, 0.95), Color(0.35, 0.90, 0.45),
	Color(1.0, 0.78, 0.25), Color(0.72, 0.45, 1.0), Color(1.0, 0.55, 0.25)]
var gem_names := ["Ruby", "Sapphire", "Emerald", "Topaz", "Amethyst", "Amber"]

func game_config() -> Dictionary:
	return {
		"title": "Gemfall Atelier",
		"subtitle": "Match gems. Fill the atelier order.",
		"howto": "Swap neighbouring gems to line up 3 or more of a kind.\n\nEach level is a customer order: collect the requested gem colour before your moves run out, and reach the score target.\n\nMatch 4 or more to forge a star gem — match it to clear a whole row and column.\n\nCascades multiply your score. Plan swaps that drop gems into chain reactions!",
		"hint": "Tap a gem, then tap a neighbour to swap",
		"motif": "gem",
		"has_levels": true,
		"bg_top": Color(0.16, 0.07, 0.30), "bg_bot": Color(0.34, 0.10, 0.42),
		"accent": Color(1.0, 0.72, 0.30), "accent2": Color(0.45, 0.85, 1.0),
		"panel": Color(0.20, 0.10, 0.36, 0.94),
	}

func _layout() -> void:
	cell = minf((W() - 56.0) / COLS, (H() - 400.0) / ROWS)
	origin = Vector2((W() - cell * COLS) / 2.0, 252.0)

func reset_game() -> void:
	_layout()
	moves_left = 24 + mini(level, 10)
	order_type = (level - 1) % TYPES
	order_need = 11 + mini(level, 7) * 2  # cap 25: 31 order gems in 34 moves needed an order match nearly every move (bot got 27-32) (Pass 10)
	order_got = 0
	target_score = 2200 + mini(level, 10) * 650
	selected = Vector2i(-1, -1)
	busy = 0.0
	fall_off.clear()
	_fill_board()

func _rand_type_avoid(x: int, y: int) -> int:
	for tries in 24:
		var t := rng.randi_range(0, TYPES - 1)
		if x >= 2 and grid[y][x - 1] == t and grid[y][x - 2] == t:
			continue
		if y >= 2 and grid[y - 1][x] == t and grid[y - 2][x] == t:
			continue
		return t
	return rng.randi_range(0, TYPES - 1)

func _fill_board() -> void:
	grid.clear(); specials.clear()
	for y in ROWS:
		var row: Array = []; var srow: Array = []
		for x in COLS:
			row.append(0); srow.append(false)
		grid.append(row); specials.append(srow)
	for y in ROWS:
		for x in COLS:
			grid[y][x] = _rand_type_avoid(x, y)
	if not _has_move():
		_fill_board()

func _find_matches() -> Dictionary:
	var matched := {}
	for y in ROWS:
		var run := 1
		for x in range(1, COLS + 1):
			if x < COLS and grid[y][x] == grid[y][x - 1] and grid[y][x] >= 0:
				run += 1
			else:
				if run >= 3 and grid[y][x - 1] >= 0:
					for k in range(x - run, x):
						matched[Vector2i(k, y)] = run
				run = 1
	for x in COLS:
		var run := 1
		for y in range(1, ROWS + 1):
			if y < ROWS and grid[y][x] == grid[y - 1][x] and grid[y][x] >= 0:
				run += 1
			else:
				if run >= 3 and grid[y - 1][x] >= 0:
					for k in range(y - run, y):
						matched[Vector2i(x, k)] = maxi(int(matched.get(Vector2i(x, k), 0)), run)
				run = 1
	return matched

func _has_move() -> bool:
	for y in ROWS:
		for x in COLS:
			for d in [Vector2i(1, 0), Vector2i(0, 1)]:
				var nx: int = x + d.x; var ny: int = y + d.y
				if nx >= COLS or ny >= ROWS:
					continue
				_swap_cells(Vector2i(x, y), Vector2i(nx, ny))
				var ok := not _find_matches().is_empty()
				_swap_cells(Vector2i(x, y), Vector2i(nx, ny))
				if ok:
					return true
	return false

func _swap_cells(a: Vector2i, b: Vector2i) -> void:
	var t: int = grid[a.y][a.x]; grid[a.y][a.x] = grid[b.y][b.x]; grid[b.y][b.x] = t
	var s: bool = specials[a.y][a.x]; specials[a.y][a.x] = specials[b.y][b.x]; specials[b.y][b.x] = s

func _cell_at(pos: Vector2) -> Vector2i:
	var lx := int(floor((pos.x - origin.x) / cell))
	var ly := int(floor((pos.y - origin.y) / cell))
	if lx < 0 or ly < 0 or lx >= COLS or ly >= ROWS:
		return Vector2i(-1, -1)
	return Vector2i(lx, ly)

func _center(cpos: Vector2i) -> Vector2:
	return origin + Vector2((cpos.x + 0.5) * cell, (cpos.y + 0.5) * cell)

func press(pos: Vector2) -> void:
	if busy > 0.0:
		return
	var cpos := _cell_at(pos)
	if cpos.x < 0:
		return
	if selected.x < 0:
		selected = cpos
		sfx("tap", 1.15)
		return
	if cpos == selected:
		selected = Vector2i(-1, -1)
		return
	if absi(cpos.x - selected.x) + absi(cpos.y - selected.y) == 1:
		_try_swap(selected, cpos)
		selected = Vector2i(-1, -1)
	else:
		selected = cpos
		sfx("tap", 1.15)

func drag(pos: Vector2, _rel: Vector2) -> void:
	if busy > 0.0 or selected.x < 0:
		return
	var cpos := _cell_at(pos)
	if cpos.x >= 0 and absi(cpos.x - selected.x) + absi(cpos.y - selected.y) == 1:
		_try_swap(selected, cpos)
		selected = Vector2i(-1, -1)

func _try_swap(a: Vector2i, b: Vector2i) -> void:
	_swap_cells(a, b)
	var matched := _find_matches()
	if matched.is_empty():
		_swap_cells(a, b)
		sfx("fail", 1.3)
		buzz(18)
		return
	moves_left -= 1
	sfx("select")
	_resolve(matched, b)

func _resolve(matched: Dictionary, focus: Vector2i) -> void:
	busy = 0.30
	var cascade := 0
	var current := matched
	while not current.is_empty():
		cascade += 1
		# star gems caught in a match clear their row + column
		var extra: Array = []
		for key in current.keys():
			var p: Vector2i = key
			if specials[p.y][p.x]:
				for x in COLS:
					extra.append(Vector2i(x, p.y))
				for y in ROWS:
					extra.append(Vector2i(p.x, y))
				sfx("levelup", 1.2)
				do_shake(7.0)
		for p in extra:
			if not current.has(p):
				current[p] = 3
		# forge a star gem from a 4+ match at the focus cell when possible
		var forge := Vector2i(-1, -1)
		for key in current.keys():
			if int(current[key]) >= 4:
				forge = focus if current.has(focus) else key
				break
		var gained := 0
		for key in current.keys():
			var p: Vector2i = key
			if p == forge:
				continue
			var t: int = grid[p.y][p.x]
			if t == order_type:
				order_got += 1
			gained += 60 * cascade
			burst(_center(p), gem_cols[maxi(t, 0)], 7, 210.0)
			grid[p.y][p.x] = -1
			specials[p.y][p.x] = false
		if forge.x >= 0:
			specials[forge.y][forge.x] = true
			popup(_center(forge), "STAR GEM!", Color(1, 0.9, 0.4))
			sfx("merge")
		add_score(gained, _center(focus) if focus.x >= 0 else Vector2(W() / 2, 200))
		sfx("pop", 0.95 + cascade * 0.12)
		if cascade >= 2:
			popup(Vector2(W() / 2, origin.y - 56), "Cascade x%d!" % cascade, accent2())
		_collapse()
		current = _find_matches()
		focus = Vector2i(-1, -1)
	if not _has_move():
		popup(Vector2(W() / 2, origin.y - 56), "No moves — reshuffling!", accent())
		_fill_board()
	_check_end()

func _collapse() -> void:
	for x in COLS:
		var write := ROWS - 1
		for y in range(ROWS - 1, -1, -1):
			if grid[y][x] >= 0:
				if write != y:
					grid[write][x] = grid[y][x]
					specials[write][x] = specials[y][x]
					fall_off["%d,%d" % [x, write]] = float(write - y) * cell
					grid[y][x] = -1
					specials[y][x] = false
				write -= 1
		var spawn := 0
		while write >= 0:
			spawn += 1
			grid[write][x] = rng.randi_range(0, TYPES - 1)
			specials[write][x] = false
			fall_off["%d,%d" % [x, write]] = float(spawn + 1) * cell
			write -= 1

func _check_end() -> void:
	if order_got >= order_need and score >= target_score:
		game_over(true, "Order filled: %d %s gems collected." % [order_got, gem_names[order_type]])
	elif moves_left <= 0:
		if order_got >= order_need:
			game_over(false, "Order filled, but score %d missed the %d target." % [score, target_score])
		else:
			game_over(false, "Out of moves. The order needed %d %s gems — you gathered %d." % [order_need, gem_names[order_type], order_got])

func tick_game(delta: float) -> void:
	busy = maxf(0.0, busy - delta)
	var done: Array = []
	for k in fall_off.keys():
		fall_off[k] = maxf(0.0, float(fall_off[k]) - delta * cell * 7.5)
		if float(fall_off[k]) <= 0.0:
			done.append(k)
	for k in done:
		fall_off.erase(k)

func hud_text() -> String:
	return "Level %d" % level

func _draw_gem(c: Control, center: Vector2, t: int, r: float, star: bool) -> void:
	var colr: Color = gem_cols[t]
	var pts := PackedVector2Array()
	match t:
		0: # ruby diamond
			pts = PackedVector2Array([center + Vector2(0, -r), center + Vector2(r * 0.8, -r * 0.2),
				center + Vector2(r * 0.45, r), center + Vector2(-r * 0.45, r), center + Vector2(-r * 0.8, -r * 0.2)])
		1: # sapphire circle
			c.draw_circle(center, r * 0.88, colr)
			c.draw_circle(center + Vector2(-r * 0.3, -r * 0.32), r * 0.30, Color(1, 1, 1, 0.55))
		2: # emerald square
			rrect(c, Rect2(center - Vector2(r * 0.8, r * 0.8), Vector2(r * 1.6, r * 1.6)), int(r * 0.35), colr, Color(1, 1, 1, 0.5), 2)
			rrect(c, Rect2(center - Vector2(r * 0.45, r * 0.45), Vector2(r * 0.9, r * 0.9)), int(r * 0.22), colr.lightened(0.35))
		3: # topaz triangle
			pts = PackedVector2Array([center + Vector2(0, -r), center + Vector2(r * 0.9, r * 0.8), center + Vector2(-r * 0.9, r * 0.8)])
		4: # amethyst hexagon
			for i in 6:
				var a := float(i) * TAU / 6.0 + PI / 6.0
				pts.append(center + Vector2(cos(a), sin(a)) * r * 0.95)
		_: # amber teardrop
			for i in 20:
				var a := float(i) / 20.0 * TAU
				var rr := r * (0.72 + 0.38 * sin(a))
				pts.append(center + Vector2(cos(a) * rr * 0.8, -sin(a) * rr))
	if pts.size() > 0:
		c.draw_polygon(pts, PackedColorArray([colr]))
		var outline := PackedVector2Array(pts)
		outline.append(pts[0])
		c.draw_polyline(outline, Color(1, 1, 1, 0.55), 2.5, true)
		c.draw_circle(center + Vector2(-r * 0.26, -r * 0.34), r * 0.17, Color(1, 1, 1, 0.6))
	if star:
		c.draw_polygon(star_points(center, r * 0.52, r * 0.24), PackedColorArray([Color(1, 0.95, 0.55)]))

func draw_game(c: Control) -> void:
	_layout()
	# board
	rrect(c, Rect2(origin - Vector2(14, 14), Vector2(cell * COLS + 28, cell * ROWS + 28)), 28,
		Color(0.08, 0.05, 0.20, 0.78), Color(1, 1, 1, 0.18), 2)
	for y in ROWS:
		for x in COLS:
			var ctr := _center(Vector2i(x, y))
			if (x + y) % 2 == 0:
				rrect(c, Rect2(origin + Vector2(x * cell + 3, y * cell + 3), Vector2(cell - 6, cell - 6)), 14, Color(1, 1, 1, 0.055))
			if selected == Vector2i(x, y):
				var pulse := 1.0 + sin(time_alive * 7.0) * 0.05
				rrect(c, Rect2(ctr - Vector2(cell, cell) * 0.48 * pulse, Vector2(cell, cell) * 0.96 * pulse), 16,
					Color(1, 0.9, 0.4, 0.30), Color(1, 0.9, 0.4), 3)
			var t: int = grid[y][x]
			if t >= 0:
				var off := float(fall_off.get("%d,%d" % [x, y], 0.0))
				_draw_gem(c, ctr - Vector2(0, off), t, cell * 0.40, specials[y][x])
	# order card last: falling gems pass behind it, never over its text
	# order card
	rrect(c, Rect2(28, 96, W() - 56, 138), 26, panel_col(), Color(1, 1, 1, 0.22), 2)
	_draw_gem(c, Vector2(96, 165), order_type, 40.0, false)
	dtext(c, "Order: %s gems" % gem_names[order_type], Vector2(W() / 2 - 36, 138), 33, ink())
	var frac := clampf(float(order_got) / float(order_need), 0.0, 1.0)
	rrect(c, Rect2(160, 168, W() - 320, 26), 13, Color(0, 0, 0, 0.45))
	if frac > 0.0:
		rrect(c, Rect2(160, 168, (W() - 320) * frac, 26), 13, gem_cols[order_type])
	dtext(c, "%d / %d" % [order_got, order_need], Vector2(W() / 2 + 30, 214), 28, accent())
	dtext(c, "Moves %d" % moves_left, Vector2(W() - 104, 138), 30, Color(1, 0.6, 0.55) if moves_left <= 5 else ink())
	dtext(c, "Target %d" % target_score, Vector2(150, 214), 26, Color(1, 1, 1, 0.8), false)

func selftest_step(i: int) -> void:
	if i % 6 != 0 or busy > 0.0:
		return
	# find a real move and play it through the normal input path
	for y in ROWS:
		for x in COLS:
			for d in [Vector2i(1, 0), Vector2i(0, 1)]:
				var nx: int = x + d.x; var ny: int = y + d.y
				if nx >= COLS or ny >= ROWS:
					continue
				_swap_cells(Vector2i(x, y), Vector2i(nx, ny))
				var ok := not _find_matches().is_empty()
				_swap_cells(Vector2i(x, y), Vector2i(nx, ny))
				if ok:
					press(_center(Vector2i(x, y)))
					press(_center(Vector2i(nx, ny)))
					return

# Menu motif (extracted verbatim from core draw_menu_art, "gem" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	var pts := PackedVector2Array([center + Vector2(-34, -52), center + Vector2(34, -52),
		center + Vector2(62, -12), center + Vector2(0, 68), center + Vector2(-62, -12)])
	c.draw_polygon(pts, PackedColorArray([accent()]))
	c.draw_polygon(PackedVector2Array([center + Vector2(-34, -52), center + Vector2(34, -52),
		center + Vector2(62, -12), center + Vector2(-62, -12)]),
		PackedColorArray([accent().lightened(0.45)]))
	c.draw_polygon(star_points(center + Vector2(-58, 34), 30, 14), PackedColorArray([accent2()]))
	c.draw_polygon(star_points(center + Vector2(60, 38), 24, 11), PackedColorArray([Color(1, 0.55, 0.7)]))
