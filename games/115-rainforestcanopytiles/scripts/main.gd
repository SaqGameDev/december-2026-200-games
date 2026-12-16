# Rainforest Canopy Tiles — match-3 high in the rainforest canopy.
# Hungry vines creep over the tiles you ignore: every tile you leave
# untended grows more neglected, and every third move the vines
# spread onto their most neglected neighbours, locking those tiles
# solid. Matching beside a vine trims it back — trim a thin vine and
# the tile is freed. Free the goal number of tiles before your moves
# run out, and never let the vines cover too much of the canopy.
extends "res://scripts/core.gd"

const COLS := 7
const ROWS := 8
const TYPES := 5
const VINE_LIMIT := 16     # vines covering this many tiles = overgrown

var grid: Array = []       # grid[y][x] = tile type, -1 empty
var vine: Array = []       # vine[y][x] = 0 free, 1 thin vine, 2 thick vine
var neglect: Array = []    # moves since the tile was last tended
var vine_age: Array = []   # moves a vine has sat on its tile
var cell: float = 92.0
var origin := Vector2.ZERO
var selected := Vector2i(-1, -1)
var moves_left: int = 26
var moves_made: int = 0
var freed_goal: int = 7
var freed: int = 0
var busy: float = 0.0
var ended: bool = false
var tended: Dictionary = {}   # cells tended by the current move
var trim_flash: Dictionary = {}  # "x,y" -> timer after a vine is trimmed
var fall_off: Dictionary = {}    # "x,y" -> pixel offset animating to 0
var tile_cols: Array[Color] = [
	Color(0.35, 0.85, 0.40), Color(0.98, 0.45, 0.75), Color(1.0, 0.62, 0.20),
	Color(0.55, 0.65, 1.0), Color(0.95, 0.30, 0.35)]
var tile_names := ["Leaf", "Orchid", "Mango", "Butterfly", "Berry"]

func game_config() -> Dictionary:
	return {
		"title": "Rainforest Canopy Tiles",
		"subtitle": "Trim the vines. Free the canopy.",
		"howto": "Swap neighbouring canopy tiles to line up 3 or more of a kind. Free the goal number of vine-locked tiles before your moves run out.\n\nThe vines grow over tiles you ignore. Every tile you leave untended grows more neglected, and every third move the vines spread onto their most neglected neighbours, locking them solid — they cannot be swapped or matched, and a vine left sitting grows thick. Tiles beside your matches are tended and safe, and a sprout curl in a tile's corner warns it is next in line.\n\nMatching beside a vine trims it back: one trim frees a thin vine, two trims cut through a thick one. If the vines ever cover 16 tiles the canopy is overgrown and the level is lost, so keep matching near the vines and never let a corner sit ignored!",
		"hint": "Match beside vines to trim them",
		"motif": "rainforestcanopy",
		"has_levels": true,
		"bg_top": Color(0.04, 0.20, 0.12), "bg_bot": Color(0.08, 0.38, 0.20),
		"accent": Color(0.45, 0.95, 0.45), "accent2": Color(1.0, 0.80, 0.30),
		"panel": Color(0.06, 0.26, 0.15, 0.94),
	}

func _layout() -> void:
	cell = minf((W() - 56.0) / COLS, (H() - 470.0) / ROWS)
	origin = Vector2((W() - cell * COLS) / 2.0, 292.0)

func reset_game() -> void:
	_layout()
	moves_left = 27 + mini(level, 5)
	moves_made = 0
	freed_goal = mini(8 + level, 14)
	freed = 0
	selected = Vector2i(-1, -1)
	busy = 0.0
	ended = false
	tended.clear()
	trim_flash.clear()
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
		vine.clear()
		neglect.clear()
		vine_age.clear()
		for y in ROWS:
			var row: Array = []
			var vrow: Array = []
			var nrow: Array = []
			var arow: Array = []
			for x in COLS:
				row.append(0)
				vrow.append(0)
				nrow.append(0)
				arow.append(0)
			grid.append(row)
			vine.append(vrow)
			neglect.append(nrow)
			vine_age.append(arow)
		for y in ROWS:
			for x in COLS:
				grid[y][x] = _rand_type_avoid(x, y)
		_seed_vines()
		if _has_move():
			break

# The canopy starts partly overgrown: a few thin vines to trim, and
# on later levels one already thick.
func _seed_vines() -> void:
	var spots: Array = []
	for y in ROWS:
		for x in COLS:
			spots.append(Vector2i(x, y))
	spots.shuffle()
	var count := 3 + mini(level, 3)
	for i in count:
		var p: Vector2i = spots[i]
		vine[p.y][p.x] = 1
		vine_age[p.y][p.x] = rng.randi_range(0, 2)
	if level >= 3:
		var tp: Vector2i = spots[count]
		vine[tp.y][tp.x] = 2
		vine_age[tp.y][tp.x] = 4

func _vine_count() -> int:
	var n := 0
	for y in ROWS:
		for x in COLS:
			if int(vine[y][x]) > 0:
				n += 1
	return n

func _growth_in() -> int:
	return 3 - (moves_made % 3)

# A vine-locked tile can never form a match.
func _match_type(x: int, y: int) -> int:
	if int(vine[y][x]) > 0:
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

func _legal_swaps() -> Array:
	var out: Array = []
	for y in ROWS:
		for x in COLS:
			if int(vine[y][x]) > 0:
				continue
			for d in [Vector2i(1, 0), Vector2i(0, 1)]:
				var dv: Vector2i = d
				var nx: int = x + dv.x
				var ny: int = y + dv.y
				if nx >= COLS or ny >= ROWS or int(vine[ny][nx]) > 0:
					continue
				out.append([Vector2i(x, y), Vector2i(nx, ny)])
	return out

func _swap_types(a: Vector2i, b: Vector2i) -> void:
	var t: int = grid[a.y][a.x]
	grid[a.y][a.x] = grid[b.y][b.x]
	grid[b.y][b.x] = t

func _has_move() -> bool:
	for pair in _legal_swaps():
		var a: Vector2i = pair[0]
		var b: Vector2i = pair[1]
		_swap_types(a, b)
		var ok := not _find_matches().is_empty()
		_swap_types(a, b)
		if ok:
			return true
	return false

func _neighbours_of(cells: Dictionary) -> Dictionary:
	var out := {}
	for key in cells.keys():
		var p: Vector2i = key
		for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var dv: Vector2i = d
			var nx: int = p.x + dv.x
			var ny: int = p.y + dv.y
			var np := Vector2i(nx, ny)
			if nx >= 0 and ny >= 0 and nx < COLS and ny < ROWS \
					and not cells.has(np) and int(grid[ny][nx]) >= 0:
				out[np] = true
	return out

func _adjacent_vine(x: int, y: int) -> bool:
	for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
		var dv: Vector2i = d
		var nx: int = x + dv.x
		var ny: int = y + dv.y
		if nx >= 0 and ny >= 0 and nx < COLS and ny < ROWS \
				and int(vine[ny][nx]) > 0:
			return true
	return false

# No moves left: shuffle the free tiles until a move exists. Vines
# stay pinned; if even that fails, every vine is trimmed a step so
# the canopy never deadlocks.
func _reshuffle() -> void:
	for round_i in 2:
		var spots: Array = []
		var tiles: Array = []
		for y in ROWS:
			for x in COLS:
				if int(vine[y][x]) == 0:
					spots.append(Vector2i(x, y))
					tiles.append(int(grid[y][x]))
		for attempt in 300:
			tiles.shuffle()
			for i in spots.size():
				var p: Vector2i = spots[i]
				grid[p.y][p.x] = int(tiles[i])
			if _find_matches().is_empty() and _has_move():
				return
		for p2 in spots:
			var pp: Vector2i = p2
			grid[pp.y][pp.x] = _rand_type_avoid(pp.x, pp.y)
		if _find_matches().is_empty() and _has_move():
			return
		for y in ROWS:
			for x in COLS:
				if int(vine[y][x]) > 0:
					vine[y][x] = int(vine[y][x]) - 1
					vine_age[y][x] = 0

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
	if int(vine[cpos.y][cpos.x]) > 0:
		sfx("fail", 1.2)
		popup(_center(cpos), "Vine-locked!", Color(0.75, 1.0, 0.60))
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
	if cpos.x >= 0 and int(vine[cpos.y][cpos.x]) == 0 \
			and absi(cpos.x - selected.x) + absi(cpos.y - selected.y) == 1:
		_try_swap(selected, cpos)
		selected = Vector2i(-1, -1)

func _try_swap(a: Vector2i, b: Vector2i) -> void:
	if int(vine[a.y][a.x]) > 0 or int(vine[b.y][b.x]) > 0:
		return
	_swap_types(a, b)
	var matched := _find_matches()
	if matched.is_empty():
		_swap_types(a, b)
		sfx("fail", 1.3)
		buzz(18)
		return
	moves_left -= 1
	moves_made += 1
	sfx("select")
	tended.clear()
	tended[a] = true
	tended[b] = true
	_resolve(matched, b)
	if state == ST_OVER:
		return
	_age_tiles()
	if moves_made % 3 == 0:
		_grow_vines()
	if state == ST_OVER:
		return
	if not _has_move():
		popup(Vector2(W() / 2, origin.y + cell * ROWS + 48),
			"No moves - reshuffling!", accent())
		_reshuffle()
	_check_end()

# Untended tiles grow neglected; vines left sitting grow thick.
func _age_tiles() -> void:
	var thickened := 0
	for y in ROWS:
		for x in COLS:
			if int(vine[y][x]) > 0:
				vine_age[y][x] = int(vine_age[y][x]) + 1
				if int(vine[y][x]) == 1 and int(vine_age[y][x]) >= 6:
					vine[y][x] = 2
					thickened += 1
					burst(_center(Vector2i(x, y)), Color(0.30, 0.65, 0.30),
						10, 190.0)
			elif tended.has(Vector2i(x, y)):
				neglect[y][x] = 0
			else:
				neglect[y][x] = mini(int(neglect[y][x]) + 1, 9)
	if thickened > 0 and moves_made % 3 != 0:
		popup(Vector2(W() / 2, origin.y + cell * ROWS + 114),
			"A vine grew thick!", Color(0.75, 1.0, 0.60))
		sfx("hit", 0.85)

# Every third move the vines creep onto their most neglected free
# neighbours. Tend the tiles around the vines and they starve. If
# the canopy is ever vine-free before the goal, fresh sprouts creep
# in on the most neglected tiles so there is always work to do.
func _grow_vines() -> void:
	var candidates: Array = []
	for y in ROWS:
		for x in COLS:
			if int(vine[y][x]) == 0 and int(grid[y][x]) >= 0 \
					and _adjacent_vine(x, y) and int(neglect[y][x]) >= 2:
				candidates.append(Vector2i(x, y))
	candidates.shuffle()
	candidates.sort_custom(func(p: Vector2i, q: Vector2i) -> bool:
		return int(neglect[p.y][p.x]) > int(neglect[q.y][q.x]))
	var cap := 2 + (1 if level >= 4 else 0)
	var spread := 0
	for p in candidates:
		if spread >= cap:
			break
		var cp: Vector2i = p
		vine[cp.y][cp.x] = 1
		vine_age[cp.y][cp.x] = 0
		neglect[cp.y][cp.x] = 0
		spread += 1
		burst(_center(cp), Color(0.40, 0.90, 0.40), 14, 230.0)
	if spread == 0 and _vine_count() == 0:
		var spots: Array = []
		for y in ROWS:
			for x in COLS:
				if int(grid[y][x]) >= 0:
					spots.append(Vector2i(x, y))
		spots.shuffle()
		spots.sort_custom(func(p: Vector2i, q: Vector2i) -> bool:
			return int(neglect[p.y][p.x]) > int(neglect[q.y][q.x]))
		for i in mini(2, spots.size()):
			var sp: Vector2i = spots[i]
			vine[sp.y][sp.x] = 1
			vine_age[sp.y][sp.x] = 0
			neglect[sp.y][sp.x] = 0
			spread += 1
			burst(_center(sp), Color(0.40, 0.90, 0.40), 14, 230.0)
		if spread > 0:
			popup(Vector2(W() / 2, origin.y + cell * ROWS + 114),
				"New sprouts creep in!", Color(0.75, 1.0, 0.60))
			sfx("bounce", 0.9)
	elif spread > 0:
		popup(Vector2(W() / 2, origin.y + cell * ROWS + 114),
			"Vines spread over ignored tiles", Color(0.75, 1.0, 0.60))
		sfx("hit", 0.95)
		buzz(35)
		do_shake(3.5)
	_check_end()

func _resolve(matched: Dictionary, focus: Vector2i) -> void:
	busy = 0.22
	var cascade := 0
	var trimmed := 0
	var freed_now := 0
	var trimmed_set := {}
	var current := matched
	while not current.is_empty():
		cascade += 1
		var neighbours := _neighbours_of(current)
		for key in neighbours.keys():
			tended[key] = true
		var gained := 0
		for key in current.keys():
			var p: Vector2i = key
			var t: int = grid[p.y][p.x]
			if t < 0:
				continue
			gained += 40 * cascade
			if int(current[key]) >= 4:
				gained += 60
			burst(_center(p), tile_cols[t], 8, 220.0)
			grid[p.y][p.x] = -1
			neglect[p.y][p.x] = 0
		add_score(gained, _center(focus) + Vector2(0, -36) if focus.x >= 0
			else Vector2(W() / 2, origin.y + cell * ROWS - 20))
		sfx("pop", 0.9 + cascade * 0.14)
		# matches beside a vine trim it back, once per vine per move
		for key2 in neighbours.keys():
			var np: Vector2i = key2
			if int(vine[np.y][np.x]) <= 0 or trimmed_set.has(np):
				continue
			trimmed_set[np] = true
			trimmed += 1
			vine[np.y][np.x] = int(vine[np.y][np.x]) - 1
			vine_age[np.y][np.x] = 0
			trim_flash[np] = 0.55  # Patch Pass 5 perf: Vector2i key, no string format
			if int(vine[np.y][np.x]) <= 0:
				vine[np.y][np.x] = 0
				freed += 1
				freed_now += 1
				burst(_center(np), Color(0.65, 1.0, 0.55), 22, 300.0)
				add_score(180, _center(np), Color(0.70, 1.0, 0.60))
				sfx("collect", 1.05)
			else:
				burst(_center(np), Color(0.45, 0.85, 0.40), 12, 230.0)
				add_score(70, _center(np), Color(0.70, 1.0, 0.60))
				sfx("bounce", 1.1)
		_collapse()
		current = _find_matches()
		focus = Vector2i(-1, -1)
	var below := origin.y + cell * ROWS
	if freed_now > 0:
		popup(Vector2(W() / 2, below + 48),
			"Tile freed! %d/%d" % [freed, freed_goal], accent2())
		sfx("success", 1.05)
		buzz(30)
	elif trimmed > 0:
		popup(Vector2(W() / 2, below + 48),
			"Vines trimmed back!", accent())
	elif cascade >= 2:
		popup(Vector2(W() / 2, below + 48),
			"Cascade x%d!" % cascade, accent())
	_check_end()

# Vine-locked tiles are pinned, so each column falls in segments
# between them; only the top segment refills from above. Neglect
# travels with the falling tile.
func _collapse() -> void:
	for x in COLS:
		var seg_bottom := ROWS - 1
		while seg_bottom >= 0:
			if int(vine[seg_bottom][x]) > 0:
				seg_bottom -= 1
				continue
			var seg_top := seg_bottom
			while seg_top >= 0 and int(vine[seg_top][x]) == 0:
				seg_top -= 1
			seg_top += 1
			var write := seg_bottom
			for y in range(seg_bottom, seg_top - 1, -1):
				if int(grid[y][x]) >= 0:
					if write != y:
						grid[write][x] = grid[y][x]
						neglect[write][x] = neglect[y][x]
						fall_off[Vector2i(x, write)] = float(write - y) * cell
						grid[y][x] = -1
						neglect[y][x] = 0
					write -= 1
			var spawn := 0
			while write >= seg_top:
				spawn += 1
				grid[write][x] = rng.randi_range(0, TYPES - 1)
				neglect[write][x] = 0
				fall_off[Vector2i(x, write)] = float(spawn + 1) * cell
				write -= 1
			seg_bottom = seg_top - 1

func _check_end() -> void:
	if state == ST_OVER or ended:
		return
	if freed >= freed_goal:
		ended = true
		if moves_left > 0:
			add_score(moves_left * 40,
				Vector2(W() / 2, origin.y + cell * ROWS + 48), accent())
		game_over(true, "Canopy cleared! You freed %d tiles with %d moves to spare."
			% [freed, moves_left])
	elif _vine_count() >= VINE_LIMIT:
		ended = true
		game_over(false, "The canopy is overgrown - vines cover %d tiles. Match beside the vines to trim them before they spread over ignored tiles."
			% _vine_count())
	elif moves_left <= 0:
		ended = true
		game_over(false, "Out of moves. You freed %d of %d tiles - tend the tiles around the vines so they cannot spread."
			% [freed, freed_goal])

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
	for k2 in trim_flash.keys():
		trim_flash[k2] = float(trim_flash[k2]) - delta
		if float(trim_flash[k2]) <= 0.0:
			done2.append(k2)
	for k3 in done2:
		trim_flash.erase(k3)

func hud_text() -> String:
	return "Lv %d Moves %d" % [level, moves_left]

var _leaf_unit: PackedVector2Array = PackedVector2Array()
func _draw_leaf(c: Control, ctr: Vector2, s: float, colr: Color) -> void:
	# pointed leaf, tip up-right, with a pale vein
	# Patch Pass 5 perf: cached unit leaf, identical points, no sin loop
	if _leaf_unit.is_empty():
		for i in 17:
			var t := float(i) / 16.0
			var wdt := sin(t * PI) * 0.52
			_leaf_unit.append(Vector2(-0.75 + t * 1.5 - wdt * 0.45,
				0.75 - t * 1.5 - wdt * 0.45))
		for i in range(16, -1, -1):
			var t2 := float(i) / 16.0
			var wdt2 := sin(t2 * PI) * 0.52
			_leaf_unit.append(Vector2(-0.75 + t2 * 1.5 + wdt2 * 0.45,
				0.75 - t2 * 1.5 + wdt2 * 0.45))
	var pts := PackedVector2Array()
	pts.resize(_leaf_unit.size())
	for i in _leaf_unit.size():
		pts[i] = ctr + _leaf_unit[i] * s
	c.draw_polygon(pts, PackedColorArray([colr]))
	c.draw_line(ctr + Vector2(-s * 0.68, s * 0.68),
		ctr + Vector2(s * 0.68, -s * 0.68), colr.lightened(0.45), 3.5, true)

func _draw_tile(c: Control, ctr: Vector2, t: int, r: float) -> void:
	var colr: Color = tile_cols[t]
	match t:
		0: # leaf
			_draw_leaf(c, ctr, r * 0.95, colr)
			c.draw_circle(ctr + Vector2(-r * 0.55, r * 0.62), r * 0.10,
				Color(0.45, 0.30, 0.16))
		1: # orchid: five pink petals around a golden throat
			for i in 5:
				var a := float(i) * TAU / 5.0 - PI / 2.0
				var pp := ctr + Vector2(cos(a), sin(a)) * r * 0.52
				c.draw_circle(pp, r * 0.42, colr)
				c.draw_circle(pp, r * 0.42, colr.lightened(0.18))
				c.draw_arc(pp, r * 0.42, 0, TAU, 20, colr.darkened(0.25), 2.5, true)
			c.draw_circle(ctr, r * 0.30, Color(1.0, 0.85, 0.30))
			c.draw_circle(ctr, r * 0.15, Color(0.85, 0.35, 0.55))
		2: # mango: golden oval with a leaf and blush
			var pts := PackedVector2Array()
			for i in 25:
				var a2 := float(i) / 24.0 * TAU
				pts.append(ctr + Vector2(sin(a2) * r * 0.72
					+ cos(a2) * r * 0.10, -cos(a2) * r * 0.92))
			c.draw_polygon(pts, PackedColorArray([colr]))
			c.draw_circle(ctr + Vector2(r * 0.30, r * 0.28), r * 0.34,
				Color(0.98, 0.42, 0.30, 0.55))
			c.draw_circle(ctr + Vector2(-r * 0.30, -r * 0.40), r * 0.16,
				Color(1, 1, 1, 0.55))
			_draw_leaf(c, ctr + Vector2(r * 0.28, -r * 0.92), r * 0.34,
				Color(0.35, 0.85, 0.40))
		3: # butterfly: blue wings, dark body, antennae
			for side in [-1.0, 1.0]:
				c.draw_circle(ctr + Vector2(side * r * 0.52, -r * 0.38),
					r * 0.46, colr)
				c.draw_circle(ctr + Vector2(side * r * 0.44, r * 0.42),
					r * 0.36, colr.darkened(0.18))
				c.draw_circle(ctr + Vector2(side * r * 0.56, -r * 0.42),
					r * 0.16, Color(0.75, 0.90, 1.0))
				c.draw_arc(ctr + Vector2(side * r * 0.52, -r * 0.38),
					r * 0.46, 0, TAU, 24, colr.darkened(0.35), 2.5, true)
			rrect(c, Rect2(ctr + Vector2(-r * 0.11, -r * 0.62),
				Vector2(r * 0.22, r * 1.30)), int(r * 0.11),
				Color(0.16, 0.14, 0.30))
			c.draw_circle(ctr + Vector2(0, -r * 0.72), r * 0.17,
				Color(0.16, 0.14, 0.30))
			for side2 in [-1.0, 1.0]:
				c.draw_line(ctr + Vector2(0, -r * 0.82),
					ctr + Vector2(side2 * r * 0.38, -r * 1.12),
					Color(0.16, 0.14, 0.30), 3.0, true)
				c.draw_circle(ctr + Vector2(side2 * r * 0.40, -r * 1.14),
					r * 0.08, accent2())
		_: # berry cluster under a leaf
			_draw_leaf(c, ctr + Vector2(r * 0.10, -r * 0.72), r * 0.42,
				Color(0.35, 0.85, 0.40))
			for off in [Vector2(-r * 0.42, -r * 0.05), Vector2(r * 0.42, -r * 0.05),
					Vector2(0, r * 0.48)]:
				var bp: Vector2 = ctr + off
				c.draw_circle(bp, r * 0.44, colr)
				c.draw_arc(bp, r * 0.44, 0, TAU, 24, colr.darkened(0.30), 2.5, true)
				c.draw_circle(bp + Vector2(-r * 0.15, -r * 0.16), r * 0.13,
					Color(1, 1, 1, 0.65))

func _draw_vine(c: Control, ctr: Vector2, strength: int) -> void:
	# tendrils crawling over the tile; thick vines get a third strand
	# and bigger leaves, plus strength pips along the bottom
	rrect(c, Rect2(ctr - Vector2(cell, cell) * 0.47,
		Vector2(cell, cell) * 0.94), 14, Color(0.05, 0.22, 0.10, 0.55),
		Color(0.30, 0.70, 0.30), 3)
	var strands := 2 + strength
	for s_i in strands:
		var base_y := -cell * 0.34 + float(s_i) * cell * (0.68 / float(strands - 1))
		var pts := PackedVector2Array()
		for i in 13:
			var t := float(i) / 12.0
			pts.append(ctr + Vector2(-cell * 0.46 + t * cell * 0.92,
				base_y + sin(t * TAU * 1.5 + float(s_i) * 2.1) * cell * 0.09))
		c.draw_polyline(pts, Color(0.16, 0.48, 0.20), 5.0 + float(strength) * 2.0, true)
		c.draw_polyline(pts, Color(0.35, 0.78, 0.35), 2.5, true)
	for i in 2 + strength:
		var lp := ctr + Vector2(sin(float(i) * 2.4 + ctr.x * 0.01) * cell * 0.30,
			-cell * 0.30 + float(i) * cell * 0.30)
		_draw_leaf(c, lp, cell * (0.13 + float(strength) * 0.035),
			Color(0.30, 0.80, 0.35))
	for i in 2:
		var dp := ctr + Vector2((float(i) - 0.5) * cell * 0.24, cell * 0.40)
		if i < strength:
			c.draw_circle(dp, cell * 0.065, Color(0.65, 1.0, 0.55))
		else:
			c.draw_arc(dp, cell * 0.065, 0, TAU, 14, Color(1, 1, 1, 0.35), 2.0, true)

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
	# canopy goal card: tiles freed + moves + vine pressure
	rrect(c, Rect2(28, 96, W() - 56, 168), 26, panel_col(),
		Color(1, 1, 1, 0.22), 2)
	_draw_leaf(c, Vector2(96, 172), 44.0, Color(0.45, 0.95, 0.45))
	dtext(c, "Free the canopy", Vector2(W() / 2 - 58, 138), 33, ink())
	var frac := clampf(float(freed) / float(freed_goal), 0.0, 1.0)
	rrect(c, Rect2(164, 164, W() - 380, 26), 13, Color(0, 0, 0, 0.45))
	if frac > 0.0:
		rrect(c, Rect2(164, 164, (W() - 380) * frac, 26), 13, accent())
	dtext(c, "%d / %d freed" % [freed, freed_goal], Vector2(W() / 2 - 34, 222),
		29, accent2())
	dtext(c, "Moves %d" % moves_left, Vector2(W() - 118, 122), 29,
		Color(1, 0.6, 0.55) if moves_left <= 5 else ink())
	var vines := _vine_count()
	dtext(c, "Vines %d/%d" % [vines, VINE_LIMIT], Vector2(W() - 118, 172), 27,
		Color(1.0, 0.55, 0.45) if vines >= 12 else Color(0.75, 1.0, 0.60))
	dtext(c, "Grow in %d" % _growth_in(), Vector2(W() - 118, 220), 25,
		Color(1.0, 0.85, 0.50) if _growth_in() == 1 else Color(1, 1, 1, 0.70))
	# the canopy board: deep green shade, tiles in the light
	rrect(c, Rect2(origin - Vector2(14, 14),
		Vector2(cell * COLS + 28, cell * ROWS + 28)), 28,
		Color(0.05, 0.24, 0.13, 0.94), Color(1, 1, 1, 0.18), 2)
	for y in ROWS:
		for x in COLS:
			var ctr := _center(Vector2i(x, y))
			var tile_rect := Rect2(origin + Vector2(x * cell + 3, y * cell + 3),
				Vector2(cell - 6, cell - 6))
			# Patch Pass 5 perf: draw_rect pair, not rrect (64 tiles/frame)
			c.draw_rect(tile_rect,
				Color(0.10, 0.36, 0.19) if (x + y) % 2 == 0
				else Color(0.08, 0.30, 0.16))
			c.draw_rect(tile_rect, Color(1, 1, 1, 0.10), false, 1.0)
			if selected == Vector2i(x, y):
				var sp := 1.0 + sin(time_alive * 7.0) * 0.05
				rrect(c, Rect2(ctr - Vector2(cell, cell) * 0.48 * sp,
					Vector2(cell, cell) * 0.96 * sp), 16,
					Color(1, 0.9, 0.4, 0.30), Color(1, 0.9, 0.4), 3)
			var t: int = grid[y][x]
			if t >= 0:
				var off := float(fall_off.get(Vector2i(x, y), 0.0))
				_draw_tile(c, ctr - Vector2(0, off), t, cell * 0.34)
			var v: int = vine[y][x]
			if v > 0:
				_draw_vine(c, ctr, v)
			elif int(neglect[y][x]) >= 2 and _adjacent_vine(x, y):
				# sprout warning: this ignored tile is next in line
				var wp := ctr + Vector2(cell * 0.36, -cell * 0.36)
				var pulse := 0.70 + sin(time_alive * 6.0) * 0.30
				c.draw_circle(wp, cell * 0.15, Color(0.30, 0.18, 0.05, 0.85))
				c.draw_arc(wp, cell * 0.15, 0, TAU, 20,
					Color(1.0, 0.75, 0.30, pulse), 2.5, true)
				_draw_leaf(c, wp, cell * 0.10, Color(0.65, 1.0, 0.50))
			var flash := float(trim_flash.get(Vector2i(x, y), 0.0))
			if flash > 0.0:
				rrect(c, tile_rect, 14, Color(0.75, 1.0, 0.65, flash * 0.55))
	# hint line under the board, clear of the popup anchors above it
	var hint := "Match beside vines to trim"
	if vines >= 12:
		hint = "Trim vines - nearly overgrown!"
	elif _growth_in() == 1:
		hint = "Vines grow next move - tend them"
	elif moves_left <= 5:
		hint = "Few moves left - free tiles!"
	dtext(c, hint, Vector2(W() / 2, origin.y + cell * ROWS + 186), 25,
		Color(1, 1, 1, 0.85), false)
	c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)  # Patch Pass 4 viewport

func selftest_step(i: int) -> void:
	if i % 20 != 0 or busy > 0.0:
		return
	# bot: value every legal swap — freeing thin vines first, then
	# trimming thick ones, then tending neglected vine neighbours so
	# the next growth tick starves, then plain match size
	var best_a := Vector2i(-1, -1)
	var best_b := Vector2i(-1, -1)
	var best_value := -100000
	for pair in _legal_swaps():
		var a: Vector2i = pair[0]
		var b: Vector2i = pair[1]
		_swap_types(a, b)
		var matched := _find_matches()
		var value := 0
		if not matched.is_empty():
			for key in matched.keys():
				value += 12
				if int(matched[key]) >= 4:
					value += 35
			for key2 in _neighbours_of(matched).keys():
				var np: Vector2i = key2
				var v: int = vine[np.y][np.x]
				if v == 1:
					value += 520
				elif v == 2:
					value += 280
				elif _adjacent_vine(np.x, np.y):
					value += 30 + int(neglect[np.y][np.x]) * 22
		_swap_types(a, b)
		if not matched.is_empty() and value > best_value:
			best_value = value
			best_a = a
			best_b = b
	if best_a.x >= 0:
		press(_scene_off() + (_center(best_a)))
		press(_scene_off() + (_center(best_b)))

# Menu motif (extracted verbatim from core draw_menu_art, "rainforestcanopy" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	# canopy branch with hanging vines, three tiles (the
	# middle one vine-locked), orchid, butterfly and berries
	for rct_k in 14:
		var rct_sx: float = sin(float(rct_k * 47) * 1.71) * 160.0
		var rct_sy: float = -126.0 + cos(float(rct_k * 31) * 2.23) * 30.0
		var rct_tw: float = 0.35 + 0.40 * sin(time_alive * 2.0 + float(rct_k))
		c.draw_circle(center + Vector2(rct_sx, rct_sy), 3.0,
			Color(1.0, 0.95, 0.65, rct_tw))
	# hanging vines from the top of the canopy
	for rct_k in 4:
		var rct_vx: float = -148.0 + float(rct_k) * 96.0
		var rct_vlen: float = 120.0 + float(rct_k % 2) * 46.0
		var rct_pts := PackedVector2Array()
		for rct_i in 13:
			var rct_t: float = float(rct_i) / 12.0
			rct_pts.append(center + Vector2(
				rct_vx + sin(rct_t * 5.2 + float(rct_k) * 1.7) * 13.0,
				-142.0 + rct_t * rct_vlen))
		c.draw_polyline(rct_pts, Color(0.16, 0.48, 0.20), 6.0, true)
		c.draw_polyline(rct_pts, Color(0.38, 0.80, 0.38), 2.5, true)
		for rct_i in 3:
			var rct_lp: Vector2 = center + Vector2(
				rct_vx + sin(float(rct_i) * 2.4 + float(rct_k)) * 16.0,
				-108.0 + float(rct_i) * rct_vlen * 0.30)
			c.draw_circle(rct_lp, 13.0, Color(0.30, 0.82, 0.36))
			c.draw_circle(rct_lp + Vector2(9, 5), 9.0,
				Color(0.22, 0.68, 0.30))
	# big canopy leaves framing the top corners
	for rct_k in 2:
		var rct_side: float = -1.0 if rct_k == 0 else 1.0
		var rct_lp2: Vector2 = center + Vector2(rct_side * 150.0, -118.0)
		var rct_lpts := PackedVector2Array()
		for rct_i in 13:
			var rct_t2: float = float(rct_i) / 12.0
			var rct_w: float = sin(rct_t2 * PI) * 34.0
			rct_lpts.append(rct_lp2 + Vector2(
				rct_side * (-58.0 + rct_t2 * 116.0), 30.0 - rct_t2 * 62.0 - rct_w * 0.5))
		for rct_i in range(12, -1, -1):
			var rct_t3: float = float(rct_i) / 12.0
			var rct_w2: float = sin(rct_t3 * PI) * 34.0
			rct_lpts.append(rct_lp2 + Vector2(
				rct_side * (-58.0 + rct_t3 * 116.0), 30.0 - rct_t3 * 62.0 + rct_w2 * 0.5))
		c.draw_polygon(rct_lpts, PackedColorArray([Color(0.20, 0.66, 0.30)]))
		c.draw_line(rct_lp2 + Vector2(rct_side * -52.0, 26.0),
			rct_lp2 + Vector2(rct_side * 52.0, -28.0),
			Color(0.55, 0.95, 0.55), 4.0, true)
	# three canopy tiles; the middle one is vine-locked
	for rct_k in 3:
		var rct_tx: float = (float(rct_k) - 1.0) * 112.0
		var rct_ctr: Vector2 = center + Vector2(rct_tx, 44.0)
		rrect(c, Rect2(rct_ctr - Vector2(50, 50), Vector2(100, 100)), 18,
			Color(0.10, 0.38, 0.20), Color(1, 1, 1, 0.35), 2)
		if rct_k == 0:
			# leaf tile
			var rct_lpts2 := PackedVector2Array()
			for rct_i in 13:
				var rct_t4: float = float(rct_i) / 12.0
				var rct_w3: float = sin(rct_t4 * PI) * 22.0
				rct_lpts2.append(rct_ctr + Vector2(-34.0 + rct_t4 * 68.0 - rct_w3 * 0.45,
					34.0 - rct_t4 * 68.0 - rct_w3 * 0.45))
			for rct_i in range(12, -1, -1):
				var rct_t5: float = float(rct_i) / 12.0
				var rct_w4: float = sin(rct_t5 * PI) * 22.0
				rct_lpts2.append(rct_ctr + Vector2(-34.0 + rct_t5 * 68.0 + rct_w4 * 0.45,
					34.0 - rct_t5 * 68.0 + rct_w4 * 0.45))
			c.draw_polygon(rct_lpts2, PackedColorArray([Color(0.35, 0.88, 0.42)]))
			c.draw_line(rct_ctr + Vector2(-30, 30), rct_ctr + Vector2(30, -30),
				Color(0.70, 1.0, 0.70), 4.0, true)
		elif rct_k == 1:
			# orchid tile under creeping vine tendrils
			for rct_i in 5:
				var rct_a: float = float(rct_i) * TAU / 5.0 - PI / 2.0
				var rct_pp: Vector2 = rct_ctr + Vector2(cos(rct_a), sin(rct_a)) * 20.0
				c.draw_circle(rct_pp, 16.0, Color(0.98, 0.45, 0.75))
				c.draw_arc(rct_pp, 16.0, 0, TAU, 20, Color(0.75, 0.28, 0.55), 2.5, true)
			c.draw_circle(rct_ctr, 12.0, Color(1.0, 0.85, 0.30))
			rrect(c, Rect2(rct_ctr - Vector2(50, 50), Vector2(100, 100)), 18,
				Color(0.05, 0.22, 0.10, 0.45), Color(0.35, 0.85, 0.40), 3)
			for rct_i in 3:
				var rct_by: float = -32.0 + float(rct_i) * 32.0
				var rct_tpts := PackedVector2Array()
				for rct_j in 13:
					var rct_t6: float = float(rct_j) / 12.0
					rct_tpts.append(rct_ctr + Vector2(-48.0 + rct_t6 * 96.0,
						rct_by + sin(rct_t6 * TAU * 1.5 + float(rct_i) * 2.1) * 8.0))
				c.draw_polyline(rct_tpts, Color(0.16, 0.52, 0.22), 7.0, true)
				c.draw_polyline(rct_tpts, Color(0.42, 0.88, 0.42), 3.0, true)
			c.draw_circle(rct_ctr + Vector2(-24, -18), 11.0, Color(0.32, 0.84, 0.38))
			c.draw_circle(rct_ctr + Vector2(26, 20), 13.0, Color(0.32, 0.84, 0.38))
		else:
			# mango tile with a sprout warning in the corner
			var rct_mpts := PackedVector2Array()
			for rct_i in 25:
				var rct_a2: float = float(rct_i) / 24.0 * TAU
				rct_mpts.append(rct_ctr + Vector2(sin(rct_a2) * 27.0
					+ cos(rct_a2) * 4.0, -cos(rct_a2) * 35.0))
			c.draw_polygon(rct_mpts, PackedColorArray([Color(1.0, 0.62, 0.20)]))
			c.draw_circle(rct_ctr + Vector2(12, 12), 13.0,
				Color(0.98, 0.42, 0.30, 0.55))
			c.draw_circle(rct_ctr + Vector2(-12, -16), 7.0, Color(1, 1, 1, 0.55))
			var rct_wp: Vector2 = rct_ctr + Vector2(38, -38)
			var rct_pulse: float = 0.70 + sin(time_alive * 6.0) * 0.30
			c.draw_circle(rct_wp, 15.0, Color(0.30, 0.18, 0.05, 0.90))
			c.draw_arc(rct_wp, 15.0, 0, TAU, 20,
				Color(1.0, 0.75, 0.30, rct_pulse), 3.0, true)
			c.draw_circle(rct_wp, 7.0, Color(0.65, 1.0, 0.50))
	# butterfly drifting over the tiles
	var rct_bf: Vector2 = center + Vector2(118.0 + sin(time_alive * 1.8) * 10.0,
		-52.0 + cos(time_alive * 2.3) * 8.0)
	var rct_flap: float = 0.75 + sin(time_alive * 9.0) * 0.25
	for rct_k in 2:
		var rct_side2: float = -1.0 if rct_k == 0 else 1.0
		c.draw_circle(rct_bf + Vector2(rct_side2 * 20.0 * rct_flap, -13.0),
			17.0, Color(0.55, 0.65, 1.0))
		c.draw_circle(rct_bf + Vector2(rct_side2 * 16.0 * rct_flap, 15.0),
			13.0, Color(0.42, 0.50, 0.92))
		c.draw_circle(rct_bf + Vector2(rct_side2 * 22.0 * rct_flap, -15.0),
			6.0, Color(0.80, 0.92, 1.0))
	rrect(c, Rect2(rct_bf + Vector2(-4, -22), Vector2(8, 46)), 4,
		Color(0.16, 0.14, 0.30))
	c.draw_circle(rct_bf + Vector2(0, -26), 7.0, Color(0.16, 0.14, 0.30))
	# berry cluster and orchid at the base
	var rct_bc: Vector2 = center + Vector2(-132.0, 122.0)
	c.draw_circle(rct_bc + Vector2(0, -26), 13.0, Color(0.35, 0.85, 0.40))
	for rct_k in 3:
		var rct_bp: Vector2 = rct_bc + Vector2(
			(float(rct_k) - 1.0) * 24.0, 8.0 - float(rct_k % 2) * 16.0)
		c.draw_circle(rct_bp, 16.0, Color(0.95, 0.30, 0.35))
		c.draw_arc(rct_bp, 16.0, 0, TAU, 22, Color(0.68, 0.18, 0.24), 2.5, true)
		c.draw_circle(rct_bp + Vector2(-5, -6), 5.0, Color(1, 1, 1, 0.65))
	var rct_oc: Vector2 = center + Vector2(136.0, 124.0)
	for rct_k in 5:
		var rct_a3: float = float(rct_k) * TAU / 5.0 - PI / 2.0
		var rct_pp2: Vector2 = rct_oc + Vector2(cos(rct_a3), sin(rct_a3)) * 15.0
		c.draw_circle(rct_pp2, 12.0, Color(0.98, 0.45, 0.75))
	c.draw_circle(rct_oc, 9.0, Color(1.0, 0.85, 0.30))
