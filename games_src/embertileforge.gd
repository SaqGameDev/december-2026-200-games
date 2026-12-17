# Ember Tile Forge — match-3 at a blacksmith's forge. Every tile has a
# heat level: surviving tiles beside a match soak up heat, cascade
# after cascade. Match a red-hot tile to forge an ingot, but let a
# red-hot tile soak up one heat too many and it cracks and locks —
# unswappable and unmatchable until a neighbouring match cools it or
# a few turns pass. Forge the goal ingots before your moves run out.
extends "res://scripts/core.gd"

const COLS := 7
const ROWS := 8
const TYPES := 5
const HEAT_MAX := 3        # 0 cool, 1 warm, 2 hot, 3 red-hot

var grid: Array = []       # grid[y][x] = ore type, -1 empty
var heat: Array = []       # heat[y][x] = 0..3, travels with the tile
var crack: Array = []      # crack[y][x] = turns left locked, 0 = free
var cell: float = 92.0
var origin := Vector2.ZERO
var selected := Vector2i(-1, -1)
var moves_left: int = 28
var ingot_goal: int = 4
var ingots: int = 0
var busy: float = 0.0
var ended: bool = false
var cool_flash: Dictionary = {}  # "x,y" -> timer after a crack cools
var fall_off: Dictionary = {}    # "x,y" -> pixel offset animating to 0
var ore_cols: Array[Color] = [
	Color(0.62, 0.70, 0.82), Color(0.94, 0.52, 0.24), Color(1.0, 0.80, 0.22),
	Color(0.30, 0.85, 0.55), Color(0.72, 0.45, 0.98)]
var ore_names := ["Iron", "Copper", "Gold", "Jade", "Amethyst"]

func game_config() -> Dictionary:
	return {
		"title": "Ember Tile Forge",
		"subtitle": "Heat the tiles. Forge the ingots.",
		"howto": "Swap neighbouring ore tiles to line up 3 or more of a kind. Forge the goal number of ingots before your moves run out.\n\nEvery tile carries heat. Tiles that survive beside a match soak up one heat level, and tiles beside each cascade match heat again — warm, hot, then red-hot, shown by the glow and the pips under each tile. Match a red-hot tile and it forges into an ingot worth big points.\n\nPush your luck too far and a red-hot tile that soaks up one heat too many cracks and locks: it cannot be swapped or matched. A match beside a cracked tile cools it free at once, or it cools on its own after a few turns (the badge counts them down). Heat the right tiles, strike while they glow, and never let the forge overheat!",
		"hint": "Swap tiles — match red-hot to forge",
		"motif": "embertile",
		"has_levels": true,
		"bg_top": Color(0.16, 0.07, 0.05), "bg_bot": Color(0.34, 0.13, 0.06),
		"accent": Color(1.0, 0.62, 0.20), "accent2": Color(1.0, 0.85, 0.35),
		"panel": Color(0.24, 0.11, 0.07, 0.94),
	}

func _layout() -> void:
	cell = minf((W() - 56.0) / COLS, (H() - 470.0) / ROWS)
	origin = Vector2((W() - cell * COLS) / 2.0, 292.0)

func reset_game() -> void:
	_layout()
	moves_left = 24 + mini(level, 6)
	ingot_goal = mini(5 + level, 12)
	ingots = 0
	selected = Vector2i(-1, -1)
	busy = 0.0
	ended = false
	cool_flash.clear()
	fall_off.clear()
	_fill_board()

func _rand_type_avoid(x: int, y: int) -> int:
	for tries in 24:
		var t := rng.randi_range(0, TYPES - 1)
		if x >= 2 and int(grid[y][x - 1]) == t and int(grid[y][x - 2]) == t:
			continue
		if y >= 2 and int(grid[y - 1][x]) == t and int(grid[y - 2][x]) == t:
			continue
		return t
	return rng.randi_range(0, TYPES - 1)

func _fill_board() -> void:
	for attempt in 80:
		grid.clear()
		heat.clear()
		crack.clear()
		for y in ROWS:
			var row: Array = []
			var hrow: Array = []
			var crow: Array = []
			for x in COLS:
				row.append(0)
				hrow.append(0)
				crow.append(0)
			grid.append(row)
			heat.append(hrow)
			crack.append(crow)
		for y in ROWS:
			for x in COLS:
				grid[y][x] = _rand_type_avoid(x, y)
		_seed_heat()
		if _has_move():
			break

# A forge already warm: some tiles start warm or hot, one red-hot to
# teach the strike, and later levels start with a cracked tile or two.
func _seed_heat() -> void:
	var spots: Array = []
	for y in ROWS:
		for x in COLS:
			spots.append(Vector2i(x, y))
	spots.shuffle()
	var warm := 5
	var hot := 3
	var idx := 0
	for i in warm:
		var p: Vector2i = spots[idx]
		idx += 1
		heat[p.y][p.x] = 1
	for i in hot:
		var p2: Vector2i = spots[idx]
		idx += 1
		heat[p2.y][p2.x] = 2
	var rp: Vector2i = spots[idx]
	idx += 1
	heat[rp.y][rp.x] = HEAT_MAX
	if level >= 3:
		for i in mini(level - 2, 2):
			var cp: Vector2i = spots[idx]
			idx += 1
			heat[cp.y][cp.x] = HEAT_MAX
			crack[cp.y][cp.x] = 3

func _cracked_count() -> int:
	var n := 0
	for y in ROWS:
		for x in COLS:
			if int(crack[y][x]) > 0:
				n += 1
	return n

func _redhot_count() -> int:
	var n := 0
	for y in ROWS:
		for x in COLS:
			if int(heat[y][x]) >= HEAT_MAX and int(crack[y][x]) == 0:
				n += 1
	return n

# A cracked tile is locked solid: it can never form a match.
func _match_type(x: int, y: int) -> int:
	if int(crack[y][x]) > 0:
		return -2
	return int(grid[y][x])

func _find_matches() -> Dictionary:
	var matched := {}
	for y in ROWS:
		var run := 1
		for x in range(1, COLS + 1):
			if x < COLS and _match_type(x, y) >= 0 and _match_type(x, y) == _match_type(x - 1, y):
				run += 1
			else:
				if run >= 3 and _match_type(x - 1, y) >= 0:
					for k in range(x - run, x):
						matched[Vector2i(k, y)] = run
				run = 1
	for x in COLS:
		var run2 := 1
		for y in range(1, ROWS + 1):
			if y < ROWS and _match_type(x, y) >= 0 and _match_type(x, y) == _match_type(x, y - 1):
				run2 += 1
			else:
				if run2 >= 3 and _match_type(x, y - 1) >= 0:
					for k in range(y - run2, y):
						matched[Vector2i(x, k)] = maxi(int(matched.get(Vector2i(x, k), 0)), run2)
				run2 = 1
	return matched

func _swap_cells(a: Vector2i, b: Vector2i) -> void:
	var t: int = grid[a.y][a.x]
	grid[a.y][a.x] = grid[b.y][b.x]
	grid[b.y][b.x] = t
	var h: int = heat[a.y][a.x]
	heat[a.y][a.x] = heat[b.y][b.x]
	heat[b.y][b.x] = h

func _legal_swaps() -> Array:
	var out: Array = []
	for y in ROWS:
		for x in COLS:
			if int(crack[y][x]) > 0:
				continue
			for d in [Vector2i(1, 0), Vector2i(0, 1)]:
				var dv: Vector2i = d
				var nx: int = x + dv.x
				var ny: int = y + dv.y
				if nx >= COLS or ny >= ROWS or int(crack[ny][nx]) > 0:
					continue
				out.append([Vector2i(x, y), Vector2i(nx, ny)])
	return out

func _has_move() -> bool:
	for pair in _legal_swaps():
		var a: Vector2i = pair[0]
		var b: Vector2i = pair[1]
		_swap_cells(a, b)
		var ok := not _find_matches().is_empty()
		_swap_cells(a, b)
		if ok:
			return true
	return false

# Surviving tiles beside a matched set: these soak up the heat (or,
# if cracked, get cooled free by the neighbouring match).
func _neighbours_of(matched: Dictionary) -> Dictionary:
	var out := {}
	for key in matched.keys():
		var p: Vector2i = key
		for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var dv: Vector2i = d
			var nx: int = p.x + dv.x
			var ny: int = p.y + dv.y
			var np := Vector2i(nx, ny)
			if nx >= 0 and ny >= 0 and nx < COLS and ny < ROWS \
					and not matched.has(np) and int(grid[ny][nx]) >= 0:
				out[np] = true
	return out

# No moves left: shuffle the free tiles (type + heat together) until
# a move exists. Cracked tiles stay pinned; if even that fails,
# the cracks cool early so the forge never deadlocks.
func _reshuffle() -> void:
	for round_i in 2:
		var spots: Array = []
		var tiles: Array = []
		for y in ROWS:
			for x in COLS:
				if int(crack[y][x]) == 0:
					spots.append(Vector2i(x, y))
					tiles.append([int(grid[y][x]), int(heat[y][x])])
		for attempt in 300:
			tiles.shuffle()
			for i in spots.size():
				var p: Vector2i = spots[i]
				var tile: Array = tiles[i]
				grid[p.y][p.x] = int(tile[0])
				heat[p.y][p.x] = int(tile[1])
			if _find_matches().is_empty() and _has_move():
				return
		# last resort for this round: refill free cells, then cool cracks
		for p2 in spots:
			var pp: Vector2i = p2
			grid[pp.y][pp.x] = _rand_type_avoid(pp.x, pp.y)
		if _find_matches().is_empty() and _has_move():
			return
		for y in ROWS:
			for x in COLS:
				if int(crack[y][x]) > 0:
					crack[y][x] = 0
					heat[y][x] = 1

func _cell_at(pos: Vector2) -> Vector2i:
	var lx := int(floor((pos.x - origin.x) / cell))
	var ly := int(floor((pos.y - origin.y) / cell))
	if lx < 0 or ly < 0 or lx >= COLS or ly >= ROWS:
		return Vector2i(-1, -1)
	return Vector2i(lx, ly)

func _center(cpos: Vector2i) -> Vector2:
	return origin + Vector2((cpos.x + 0.5) * cell, (cpos.y + 0.5) * cell)

func press(pos: Vector2) -> void:
	pos -= _scene_off()  # Patch Pass 4 viewport
	if busy > 0.0:
		return
	var cpos := _cell_at(pos)
	if cpos.x < 0:
		return
	if int(crack[cpos.y][cpos.x]) > 0:
		sfx("fail", 1.2)
		popup(_center(cpos), "Cracked!", Color(1.0, 0.62, 0.45))
		buzz(18)
		selected = Vector2i(-1, -1)
		return
	if selected.x < 0:
		selected = cpos
		sfx("tap", 1.1)
		return
	if cpos == selected:
		selected = Vector2i(-1, -1)
		return
	if absi(cpos.x - selected.x) + absi(cpos.y - selected.y) == 1:
		_try_swap(selected, cpos)
		selected = Vector2i(-1, -1)
	else:
		selected = cpos
		sfx("tap", 1.1)

func drag(pos: Vector2, _rel: Vector2) -> void:
	pos -= _scene_off()  # Patch Pass 4 viewport
	if busy > 0.0 or selected.x < 0:
		return
	var cpos := _cell_at(pos)
	if cpos.x >= 0 and int(crack[cpos.y][cpos.x]) == 0 \
			and absi(cpos.x - selected.x) + absi(cpos.y - selected.y) == 1:
		_try_swap(selected, cpos)
		selected = Vector2i(-1, -1)

func _try_swap(a: Vector2i, b: Vector2i) -> void:
	if int(crack[a.y][a.x]) > 0 or int(crack[b.y][b.x]) > 0:
		return
	_swap_cells(a, b)
	var matched := _find_matches()
	if matched.is_empty():
		_swap_cells(a, b)
		sfx("fail", 1.3)
		buzz(18)
		return
	moves_left -= 1
	sfx("select")
	# cracks that existed before this move cool by one turn at its end
	var pre_cracked: Array = []
	for y in ROWS:
		for x in COLS:
			if int(crack[y][x]) > 0:
				pre_cracked.append(Vector2i(x, y))
	_resolve(matched, b)
	for p in pre_cracked:
		var cp: Vector2i = p
		if int(crack[cp.y][cp.x]) > 0:
			crack[cp.y][cp.x] = int(crack[cp.y][cp.x]) - 1
			if int(crack[cp.y][cp.x]) <= 0:
				crack[cp.y][cp.x] = 0
				heat[cp.y][cp.x] = 1
				cool_flash["%d,%d" % [cp.x, cp.y]] = 0.55
				burst(_center(cp), Color(0.75, 0.90, 1.0), 10, 210.0)
	if state == ST_OVER:
		return
	if not _has_move():
		popup(Vector2(W() / 2, origin.y + cell * ROWS + 48),
			"No moves - reshuffling!", accent())
		_reshuffle()
	_check_end()

func _resolve(matched: Dictionary, focus: Vector2i) -> void:
	busy = 0.22
	var cascade := 0
	var forged := 0
	var cracked_now := 0
	var cooled_now := 0
	var current := matched
	while not current.is_empty():
		cascade += 1
		var neighbours := _neighbours_of(current)
		var gained := 0
		for key in current.keys():
			var p: Vector2i = key
			var t: int = grid[p.y][p.x]
			if t < 0:
				continue
			var h: int = heat[p.y][p.x]
			gained += 40 * cascade + h * 25
			if h >= HEAT_MAX:
				# a red-hot tile in a match forges into an ingot
				forged += 1
				ingots += 1
				gained += 250
				burst(_center(p), Color(1.0, 0.85, 0.35), 22, 320.0)
			else:
				burst(_center(p), ore_cols[t], 7, 210.0)
			grid[p.y][p.x] = -1
			heat[p.y][p.x] = 0
		add_score(gained, _center(focus) + Vector2(0, -36) if focus.x >= 0
			else Vector2(W() / 2, origin.y + cell * ROWS - 20))
		sfx("pop", 0.9 + cascade * 0.14)
		# surviving neighbours soak up heat; cracked ones cool free
		for key2 in neighbours.keys():
			var np: Vector2i = key2
			if int(grid[np.y][np.x]) < 0:
				continue
			if int(crack[np.y][np.x]) > 0:
				crack[np.y][np.x] = 0
				heat[np.y][np.x] = 1
				cooled_now += 1
				cool_flash["%d,%d" % [np.x, np.y]] = 0.55
				burst(_center(np), Color(0.75, 0.90, 1.0), 12, 240.0)
				add_score(60, _center(np), Color(0.65, 0.90, 1.0))
			else:
				heat[np.y][np.x] = int(heat[np.y][np.x]) + 1
				if int(heat[np.y][np.x]) > HEAT_MAX:
					# one heat too many: the tile cracks and locks
					heat[np.y][np.x] = HEAT_MAX
					crack[np.y][np.x] = 3
					cracked_now += 1
					burst(_center(np), Color(0.45, 0.38, 0.34), 16, 260.0)
					sfx("hit", 0.9)
					buzz(40)
					do_shake(4.0)
				elif int(heat[np.y][np.x]) == HEAT_MAX:
					burst(_center(np), Color(1.0, 0.55, 0.20), 8, 190.0)
		_collapse()
		current = _find_matches()
		focus = Vector2i(-1, -1)
	# one summary popup pair per move, below the board, well spaced
	var below := origin.y + cell * ROWS
	if forged > 0:
		popup(Vector2(W() / 2, below + 48),
			"Ingot forged! %d/%d" % [ingots, ingot_goal], accent2())
		sfx("success", 1.05)
		buzz(30)
	if cracked_now > 0:
		popup(Vector2(W() / 2, below + 114),
			"Overheated - tile cracked!", Color(1.0, 0.62, 0.45))
	elif cooled_now > 0:
		popup(Vector2(W() / 2, below + 114),
			"Cracked tile cooled!", Color(0.65, 0.90, 1.0))
	elif cascade >= 2:
		popup(Vector2(W() / 2, below + 114),
			"Cascade x%d - tiles heat up!" % cascade, accent())
	_check_end()

# Cracked tiles are pinned, so each column falls in segments between
# them; only the top segment refills from above. Heat falls with tiles.
func _collapse() -> void:
	for x in COLS:
		var seg_bottom := ROWS - 1
		while seg_bottom >= 0:
			if int(crack[seg_bottom][x]) > 0:
				seg_bottom -= 1
				continue
			var seg_top := seg_bottom
			while seg_top >= 0 and int(crack[seg_top][x]) == 0:
				seg_top -= 1
			seg_top += 1
			var write := seg_bottom
			for y in range(seg_bottom, seg_top - 1, -1):
				if int(grid[y][x]) >= 0:
					if write != y:
						grid[write][x] = grid[y][x]
						heat[write][x] = heat[y][x]
						fall_off["%d,%d" % [x, write]] = float(write - y) * cell
						grid[y][x] = -1
						heat[y][x] = 0
					write -= 1
			var spawn := 0
			while write >= seg_top:
				spawn += 1
				grid[write][x] = rng.randi_range(0, TYPES - 1)
				# fresh ore lands cool, sometimes already warm
				heat[write][x] = 1 if rng.randf() < 0.18 else 0
				fall_off["%d,%d" % [x, write]] = float(spawn + 1) * cell
				write -= 1
			seg_bottom = seg_top - 1

func _check_end() -> void:
	if state == ST_OVER or ended:
		return
	if ingots >= ingot_goal:
		ended = true
		if moves_left > 0:
			add_score(moves_left * 40,
				Vector2(W() / 2, origin.y + cell * ROWS + 48), accent())
		game_over(true, "Forge complete! %d ingots hammered out with %d moves to spare."
			% [ingots, moves_left])
	elif moves_left <= 0:
		ended = true
		game_over(false, "The forge cools. You forged %d of %d ingots - heat tiles beside matches, then strike while they glow red-hot."
			% [ingots, ingot_goal])

func tick_game(delta: float) -> void:
	busy = maxf(0.0, busy - delta)
	var done: Array = []
	for k in fall_off.keys():
		fall_off[k] = maxf(0.0, float(fall_off[k]) - delta * cell * 7.5)
		if float(fall_off[k]) <= 0.0:
			done.append(k)
	for k in done:
		fall_off.erase(k)
	var done2: Array = []
	for k2 in cool_flash.keys():
		cool_flash[k2] = float(cool_flash[k2]) - delta
		if float(cool_flash[k2]) <= 0.0:
			done2.append(k2)
	for k3 in done2:
		cool_flash.erase(k3)

func hud_text() -> String:
	return "Lv %d - Moves %d" % [level, moves_left]

func _draw_ingot(c: Control, ctr: Vector2, s: float) -> void:
	# trapezoid ingot with a bright top face
	c.draw_polygon(PackedVector2Array([
		ctr + Vector2(-s * 0.62, -s * 0.34), ctr + Vector2(s * 0.62, -s * 0.34),
		ctr + Vector2(s * 0.92, s * 0.42), ctr + Vector2(-s * 0.92, s * 0.42)]),
		PackedColorArray([Color(0.92, 0.62, 0.16)]))
	c.draw_polygon(PackedVector2Array([
		ctr + Vector2(-s * 0.62, -s * 0.34), ctr + Vector2(s * 0.62, -s * 0.34),
		ctr + Vector2(s * 0.78, -s * 0.02), ctr + Vector2(-s * 0.78, -s * 0.02)]),
		PackedColorArray([Color(1.0, 0.85, 0.35)]))
	c.draw_line(ctr + Vector2(-s * 0.40, s * 0.20), ctr + Vector2(s * 0.40, s * 0.20),
		Color(0.72, 0.45, 0.10), 4.0, true)

func _draw_ore(c: Control, ctr: Vector2, t: int, r: float) -> void:
	var colr: Color = ore_cols[t]
	match t:
		0: # iron: steel hexagon chunk
			var pts := PackedVector2Array()
			for i in 6:
				var a := float(i) * TAU / 6.0 + 0.26
				pts.append(ctr + Vector2(cos(a), sin(a)) * r * 0.92)
			c.draw_polygon(pts, PackedColorArray([colr]))
			c.draw_polygon(PackedVector2Array([
				ctr + Vector2(-r * 0.45, -r * 0.30), ctr + Vector2(r * 0.10, -r * 0.62),
				ctr + Vector2(r * 0.30, -r * 0.05), ctr + Vector2(-r * 0.20, r * 0.22)]),
				PackedColorArray([colr.lightened(0.35)]))
			c.draw_circle(ctr + Vector2(r * 0.28, r * 0.34), r * 0.13, colr.darkened(0.35))
		1: # copper: warm diamond
			c.draw_polygon(PackedVector2Array([
				ctr + Vector2(0, -r * 0.98), ctr + Vector2(r * 0.78, 0),
				ctr + Vector2(0, r * 0.98), ctr + Vector2(-r * 0.78, 0)]),
				PackedColorArray([colr]))
			c.draw_polygon(PackedVector2Array([
				ctr + Vector2(0, -r * 0.98), ctr + Vector2(r * 0.78, 0),
				ctr + Vector2(0, 0)]), PackedColorArray([colr.lightened(0.30)]))
			c.draw_circle(ctr + Vector2(-r * 0.18, r * 0.30), r * 0.12,
				Color(1, 1, 1, 0.55))
		2: # gold: little ingot
			_draw_ingot(c, ctr, r * 0.95)
		3: # jade: smooth green oval with a pale vein
			var pts2 := PackedVector2Array()
			for i in 25:
				var a2 := float(i) / 24.0 * TAU
				pts2.append(ctr + Vector2(sin(a2) * r * 0.74, -cos(a2) * r * 0.94))
			c.draw_polygon(pts2, PackedColorArray([colr]))
			c.draw_arc(ctr + Vector2(0, -r * 0.08), r * 0.46, PI * 0.85, PI * 1.95,
				20, colr.lightened(0.45), 4.0, true)
			c.draw_circle(ctr + Vector2(-r * 0.28, -r * 0.38), r * 0.15,
				Color(1, 1, 1, 0.60))
		_: # amethyst: crystal cluster
			for i in 3:
				var off := (float(i) - 1.0) * r * 0.44
				var hh := r * (1.02 - absf(float(i) - 1.0) * 0.30)
				c.draw_polygon(PackedVector2Array([
					ctr + Vector2(off - r * 0.30, r * 0.72),
					ctr + Vector2(off - r * 0.16, -hh * 0.55),
					ctr + Vector2(off, -hh),
					ctr + Vector2(off + r * 0.16, -hh * 0.55),
					ctr + Vector2(off + r * 0.30, r * 0.72)]),
					PackedColorArray([colr if i == 1 else colr.darkened(0.16)]))
			c.draw_line(ctr + Vector2(0, -r * 0.92), ctr + Vector2(0, r * 0.60),
				colr.lightened(0.45), 3.0, true)

func _draw_flame(c: Control, ctr: Vector2, s: float) -> void:
	var flick := 1.0 + sin(time_alive * 11.0 + ctr.x * 0.05) * 0.14
	c.draw_polygon(PackedVector2Array([
		ctr + Vector2(-s * 0.55, s * 0.55), ctr + Vector2(-s * 0.42, -s * 0.05),
		ctr + Vector2(0, -s * flick), ctr + Vector2(s * 0.42, -s * 0.05),
		ctr + Vector2(s * 0.55, s * 0.55)]),
		PackedColorArray([Color(1.0, 0.48, 0.14)]))
	c.draw_polygon(PackedVector2Array([
		ctr + Vector2(-s * 0.28, s * 0.55), ctr + Vector2(0, -s * 0.42 * flick),
		ctr + Vector2(s * 0.28, s * 0.55)]),
		PackedColorArray([Color(1.0, 0.85, 0.35)]))

# Patch Pass 4 viewport: scene block centred vertically on tall
# screens (oy() = half the height beyond the 1280/720 base);
# draw_game draws at +_scene_off() after the backdrop, press/drag
# subtract it, burst/popup positions (scene coords) gain it here.
# Strict no-op at base size, where oy() == 0.
func _scene_off() -> Vector2:
	return Vector2(0.0, oy())
func burst(pos: Vector2, color: Color, count: int = 18,
		speed: float = 260.0) -> void:
	super.burst(pos + _scene_off(), color, count, speed)
func popup(pos: Vector2, text: String,
		color: Color = Color(1, 0.9, 0.4)) -> void:
	super.popup(pos + _scene_off(), text, color)

func draw_game(c: Control) -> void:
	_layout()
	c.draw_set_transform(scene_off() - Vector2(ox(), 0.0), 0.0, Vector2.ONE)  # Patch Pass 4 viewport
	# forge goal card: ingots forged + moves + cracked count
	rrect(c, Rect2(28, 96, W() - 56, 168), 26, panel_col(),
		Color(1, 1, 1, 0.22), 2)
	_draw_ingot(c, Vector2(96, 168), 46.0)
	dtext(c, "Forge ingots", Vector2(W() / 2 - 58, 138), 33, ink())
	var frac := clampf(float(ingots) / float(ingot_goal), 0.0, 1.0)
	rrect(c, Rect2(164, 164, W() - 380, 26), 13, Color(0, 0, 0, 0.45))
	if frac > 0.0:
		rrect(c, Rect2(164, 164, (W() - 380) * frac, 26), 13, accent())
	dtext(c, "%d / %d" % [ingots, ingot_goal], Vector2(W() / 2 - 34, 222),
		29, accent2())
	dtext(c, "Moves %d" % moves_left, Vector2(W() - 118, 122), 29,
		Color(1, 0.6, 0.55) if moves_left <= 5 else ink())
	var cracked := _cracked_count()
	dtext(c, "Cracked %d" % cracked, Vector2(W() - 118, 176), 27,
		Color(1.0, 0.62, 0.45) if cracked > 0 else Color(1, 1, 1, 0.65))
	dtext(c, "Red-hot %d" % _redhot_count(), Vector2(W() - 118, 222), 27,
		Color(1.0, 0.55, 0.25))
	# forge board: dark iron plate, tiles glow hotter as heat rises
	rrect(c, Rect2(origin - Vector2(14, 14),
		Vector2(cell * COLS + 28, cell * ROWS + 28)), 28,
		Color(0.13, 0.08, 0.07, 0.92), Color(1, 1, 1, 0.18), 2)
	var heat_cols: Array[Color] = [Color(0.20, 0.16, 0.15), Color(0.42, 0.24, 0.12),
		Color(0.66, 0.30, 0.10), Color(0.92, 0.34, 0.08)]
	for y in ROWS:
		for x in COLS:
			var ctr := _center(Vector2i(x, y))
			var h: int = heat[y][x]
			var cr: int = crack[y][x]
			var tile_rect := Rect2(origin + Vector2(x * cell + 3, y * cell + 3),
				Vector2(cell - 6, cell - 6))
			var back: Color = heat_cols[mini(h, HEAT_MAX)]
			if h >= HEAT_MAX and cr == 0:
				var pulse := 0.5 + sin(time_alive * 6.0 + float(x + y)) * 0.5
				back = back.lerp(Color(1.0, 0.62, 0.12), pulse * 0.45)
			rrect(c, tile_rect, 14, back,
				Color(1.0, 0.72, 0.25) if h >= 2 else Color(1, 1, 1, 0.10),
				3 if h >= 2 else 1)
			if selected == Vector2i(x, y):
				var sp := 1.0 + sin(time_alive * 7.0) * 0.05
				rrect(c, Rect2(ctr - Vector2(cell, cell) * 0.48 * sp,
					Vector2(cell, cell) * 0.96 * sp), 16,
					Color(1, 0.9, 0.4, 0.30), Color(1, 0.9, 0.4), 3)
			var t: int = grid[y][x]
			if t >= 0:
				var off := float(fall_off.get("%d,%d" % [x, y], 0.0))
				_draw_ore(c, ctr - Vector2(0, off + cell * 0.06), t, cell * 0.34)
			# heat pips along the bottom of the tile
			for i in HEAT_MAX:
				var dp := ctr + Vector2((float(i) - 1.0) * cell * 0.22, cell * 0.38)
				if i < h:
					c.draw_circle(dp, cell * 0.065,
						Color(1.0, 0.85, 0.35) if h < HEAT_MAX else Color(1.0, 0.45, 0.15))
				else:
					c.draw_arc(dp, cell * 0.065, 0, TAU, 14,
						Color(1, 1, 1, 0.35), 2.0, true)
			if h >= HEAT_MAX and cr == 0:
				_draw_flame(c, ctr + Vector2(cell * 0.34, -cell * 0.34), cell * 0.17)
			if cr > 0:
				# cracked and locked: dark shell, crack lines, turns badge
				rrect(c, tile_rect, 14, Color(0.10, 0.09, 0.09, 0.62),
					Color(0.55, 0.50, 0.46), 3)
				var pts := PackedVector2Array([
					ctr + Vector2(-cell * 0.30, -cell * 0.42),
					ctr + Vector2(-cell * 0.08, -cell * 0.14),
					ctr + Vector2(-cell * 0.24, cell * 0.10),
					ctr + Vector2(cell * 0.02, cell * 0.40)])
				c.draw_polyline(pts, Color(0.92, 0.88, 0.82), 3.5, true)
				var pts2 := PackedVector2Array([
					ctr + Vector2(-cell * 0.08, -cell * 0.14),
					ctr + Vector2(cell * 0.20, -cell * 0.30),
					ctr + Vector2(cell * 0.34, -cell * 0.08)])
				c.draw_polyline(pts2, Color(0.92, 0.88, 0.82), 3.0, true)
				var badge := ctr + Vector2(cell * 0.33, cell * 0.33)
				c.draw_circle(badge, cell * 0.16, Color(0.16, 0.13, 0.12, 0.95))
				c.draw_arc(badge, cell * 0.16, 0, TAU, 20,
					Color(1.0, 0.72, 0.40), 2.5, true)
				dtext(c, str(cr), badge, 24, Color(1.0, 0.85, 0.55))
			var flash := float(cool_flash.get("%d,%d" % [x, y], 0.0))
			if flash > 0.0:
				rrect(c, tile_rect, 14, Color(0.75, 0.90, 1.0, flash * 0.55))
	# hint line under the board, clear of the popup anchors above it
	var hint := "Heat tiles beside matches"
	if _redhot_count() > 0:
		hint = "Match red-hot tiles to forge!"
	elif cracked > 0:
		hint = "Match beside cracked tiles"
	elif moves_left <= 5:
		hint = "Few moves left - strike now!"
	dtext(c, hint, Vector2(W() / 2, origin.y + cell * ROWS + 186), 25,
		Color(1, 1, 1, 0.85), false)
	c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)  # Patch Pass 4 viewport

func selftest_step(i: int) -> void:
	if i % 7 != 0 or busy > 0.0:
		return
	# bot: value every legal swap — forging red-hot tiles first, then
	# heating neighbours toward red-hot, cooling cracks, and avoiding
	# matches that waste hot tiles or overheat a red-hot neighbour
	var best_a := Vector2i(-1, -1)
	var best_b := Vector2i(-1, -1)
	var best_value := -100000
	for pair in _legal_swaps():
		var a: Vector2i = pair[0]
		var b: Vector2i = pair[1]
		_swap_cells(a, b)
		var matched := _find_matches()
		var value := 0
		if not matched.is_empty():
			for key in matched.keys():
				var p: Vector2i = key
				var h: int = heat[p.y][p.x]
				value += 12
				if h >= HEAT_MAX:
					value += 600
				elif h == 2:
					value -= 70
				elif h == 1:
					value += 8
				if int(matched[key]) >= 4:
					value += 30
			for key2 in _neighbours_of(matched).keys():
				var np: Vector2i = key2
				if int(crack[np.y][np.x]) > 0:
					value += 140
				else:
					var nh: int = heat[np.y][np.x]
					if nh >= HEAT_MAX:
						value -= 450
					elif nh == 2:
						value += 190
					elif nh == 1:
						value += 45
					else:
						value += 12
		_swap_cells(a, b)
		if not matched.is_empty() and value > best_value:
			best_value = value
			best_a = a
			best_b = b
	if best_a.x >= 0:
		press(_scene_off() + (_center(best_a)))
		press(_scene_off() + (_center(best_b)))

# Menu motif (extracted verbatim from core draw_menu_art, "embertile" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	# anvil with a red-hot tile, raised hammer, ore tiles below
	var etf_glow := 0.5 + sin(time_alive * 5.0) * 0.5
	c.draw_circle(center + Vector2(0, -18), 74.0,
		Color(1.0, 0.55, 0.16, 0.16 + etf_glow * 0.12))
	# anvil: top plate with horn, waist, base
	var etf_steel := Color(0.42, 0.48, 0.58)
	var etf_dark := Color(0.28, 0.32, 0.42)
	c.draw_polygon(PackedVector2Array([
		center + Vector2(-88, -6), center + Vector2(52, -6),
		center + Vector2(96, 10), center + Vector2(52, 22),
		center + Vector2(-70, 22)]),
		PackedColorArray([etf_steel]))
	c.draw_line(center + Vector2(-88, -6), center + Vector2(52, -6),
		Color(0.78, 0.84, 0.94), 5.0, true)
	c.draw_polygon(PackedVector2Array([
		center + Vector2(-34, 22), center + Vector2(30, 22),
		center + Vector2(16, 58), center + Vector2(-20, 58)]),
		PackedColorArray([etf_dark]))
	rrect(c, Rect2(center + Vector2(-58, 58), Vector2(116, 26)), 8,
		etf_steel, etf_dark, 3)
	# red-hot tile resting on the anvil, flame above it
	var etf_tile := center + Vector2(-14, -40)
	rrect(c, Rect2(etf_tile - Vector2(34, 34), Vector2(68, 68)), 14,
		Color(0.92, 0.34, 0.08).lerp(Color(1.0, 0.62, 0.12), etf_glow),
		Color(1.0, 0.80, 0.35), 4)
	c.draw_polygon(PackedVector2Array([
		etf_tile + Vector2(0, -22), etf_tile + Vector2(17, 0),
		etf_tile + Vector2(0, 22), etf_tile + Vector2(-17, 0)]),
		PackedColorArray([Color(1.0, 0.85, 0.35)]))
	for etf_i in 3:
		c.draw_circle(etf_tile + Vector2((float(etf_i) - 1.0) * 18.0, 26),
			5.5, Color(1.0, 0.90, 0.50))
	var etf_flick := 1.0 + sin(time_alive * 11.0) * 0.16
	var etf_fp := etf_tile + Vector2(30, -44)
	c.draw_polygon(PackedVector2Array([
		etf_fp + Vector2(-13, 14), etf_fp + Vector2(-9, -2),
		etf_fp + Vector2(0, -26 * etf_flick), etf_fp + Vector2(9, -2),
		etf_fp + Vector2(13, 14)]),
		PackedColorArray([Color(1.0, 0.48, 0.14)]))
	c.draw_polygon(PackedVector2Array([
		etf_fp + Vector2(-7, 14), etf_fp + Vector2(0, -11 * etf_flick),
		etf_fp + Vector2(7, 14)]),
		PackedColorArray([Color(1.0, 0.85, 0.35)]))
	# sparks flying off the tile
	for etf_k in 5:
		var etf_a: float = -2.6 + float(etf_k) * 0.55
		var etf_sp := etf_tile + Vector2(cos(etf_a), sin(etf_a)) * 62.0
		c.draw_polygon(star_points(etf_sp, 9.0, 4.0),
			PackedColorArray([Color(1.0, 0.85, 0.40)]))
	# hammer raised at upper left, ready to strike
	var etf_piv := center + Vector2(-118, -108)
	var etf_dir := Vector2(0.62, 0.78).normalized()
	var etf_head := etf_piv + etf_dir * 78.0
	c.draw_line(etf_piv, etf_head, Color(0.62, 0.44, 0.26), 12.0, true)
	var etf_side := Vector2(-etf_dir.y, etf_dir.x)
	c.draw_polygon(PackedVector2Array([
		etf_head + etf_side * 38.0 - etf_dir * 20.0,
		etf_head - etf_side * 38.0 - etf_dir * 20.0,
		etf_head - etf_side * 38.0 + etf_dir * 22.0,
		etf_head + etf_side * 38.0 + etf_dir * 22.0]),
		PackedColorArray([Color(0.50, 0.56, 0.68)]))
	c.draw_line(etf_head + etf_side * 38.0, etf_head - etf_side * 38.0,
		Color(0.82, 0.88, 0.96), 8.0, true)
	# forged ingot stack at right
	for etf_row in 2:
		for etf_col in 2 - etf_row:
			var etf_ic := center + Vector2(88.0 + float(etf_col) * 44.0
				+ float(etf_row) * 22.0, 66.0 - float(etf_row) * 30.0)
			c.draw_polygon(PackedVector2Array([
				etf_ic + Vector2(-20, -10), etf_ic + Vector2(20, -10),
				etf_ic + Vector2(28, 12), etf_ic + Vector2(-28, 12)]),
				PackedColorArray([Color(0.92, 0.62, 0.16)]))
			c.draw_polygon(PackedVector2Array([
				etf_ic + Vector2(-20, -10), etf_ic + Vector2(20, -10),
				etf_ic + Vector2(24, 0), etf_ic + Vector2(-24, 0)]),
				PackedColorArray([Color(1.0, 0.85, 0.35)]))
	# three ore tiles along the bottom, heating up left to right
	var etf_heat_cols: Array = [Color(0.42, 0.24, 0.12),
		Color(0.66, 0.30, 0.10), Color(0.92, 0.34, 0.08)]
	var etf_ore_cols: Array = [Color(0.30, 0.85, 0.55),
		Color(0.72, 0.45, 0.98), Color(1.0, 0.80, 0.22)]
	for etf_i2 in 3:
		var etf_tc := center + Vector2(-112.0 + float(etf_i2) * 72.0, 122)
		var etf_back: Color = etf_heat_cols[etf_i2]
		var etf_ore: Color = etf_ore_cols[etf_i2]
		rrect(c, Rect2(etf_tc - Vector2(31, 31), Vector2(62, 62)), 13,
			etf_back, Color(1.0, 0.72, 0.25), 3)
		c.draw_circle(etf_tc + Vector2(0, -4), 17.0, etf_ore)
		c.draw_circle(etf_tc + Vector2(-6, -11), 6.0,
			Color(1, 1, 1, 0.65))
		for etf_p in 3:
			var etf_dp := etf_tc + Vector2((float(etf_p) - 1.0) * 17.0, 22)
			if etf_p <= etf_i2:
				c.draw_circle(etf_dp, 5.0, Color(1.0, 0.85, 0.35))
			else:
				c.draw_arc(etf_dp, 5.0, 0, TAU, 12,
					Color(1, 1, 1, 0.40), 2.0, true)
