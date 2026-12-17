# Frostberry Pantry — match-3 in a winter pantry. Some berries start
# frozen in ice: they cannot be swapped or matched, but their colour
# shows through the frost. A match beside a frozen berry thaws one
# layer of its ice (deep-frozen berries need two), and a match of 4+
# radiates heat that also thaws diagonally. Clear every ice block and
# collect the goal berries before your moves run out.
extends "res://scripts/core.gd"

const COLS := 7
const ROWS := 8
const TYPES := 5

var grid: Array = []          # grid[y][x] = berry type, -1 empty
var ice: Array = []           # ice[y][x] = 0 thawed, 1 frozen, 2 deep-frozen
var cell: float = 92.0
var origin := Vector2.ZERO
var selected := Vector2i(-1, -1)
var moves_left: int = 27
var goal_type: int = 0
var goal_need: int = 12
var goal_got: int = 0
var ice_left: int = 0         # frozen cells remaining (any layers)
var ice_layers: int = 0       # total ice layers remaining
var busy: float = 0.0
var ended: bool = false
var thaw_flash: Dictionary = {} # "x,y" -> timer after a thaw, for the drip glow
var fall_off: Dictionary = {} # "x,y" -> pixel offset animating to 0
var berry_cols: Array[Color] = [
	Color(0.92, 0.20, 0.30), Color(0.25, 0.42, 0.95), Color(0.96, 0.38, 0.62),
	Color(0.98, 0.62, 0.16), Color(0.42, 0.78, 0.30)]
var berry_names := ["Strawberry", "Blueberry", "Raspberry", "Cloudberry", "Gooseberry"]

func game_config() -> Dictionary:
	return {
		"title": "Frostberry Pantry",
		"subtitle": "Thaw the berries. Stock the pantry.",
		"howto": "Swap neighbouring berries to line up 3 or more of a kind. Collect the goal berries and clear every ice block before your moves run out.\n\nFrozen berries cannot be swapped or matched — but you can see their colour through the frost. A match next to a frozen berry thaws one layer of its ice; deep-frozen berries (two frost dots) need two neighbouring matches. A match of 4 or more radiates heat and thaws diagonally too.\n\nPlan thaw chains: free a berry so it drops into the next match, and every extra thaw in the same move pays a growing bonus!",
		"hint": "Match beside ice to thaw berries",
		"motif": "frostberry",
		"has_levels": true,
		"bg_top": Color(0.055, 0.13, 0.30), "bg_bot": Color(0.10, 0.30, 0.44),
		"accent": Color(1.0, 0.45, 0.55), "accent2": Color(0.55, 0.88, 1.0),
		"panel": Color(0.06, 0.16, 0.32, 0.94),
	}

func _layout() -> void:
	cell = minf((W() - 56.0) / COLS, (H() - 470.0) / ROWS)
	origin = Vector2((W() - cell * COLS) / 2.0, 292.0)

func reset_game() -> void:
	_layout()
	moves_left = 24 + mini(level * 2, 8)
	goal_type = (level - 1) % TYPES
	goal_need = 12 + mini(level, 7) * 2  # cap 26: 32 goal berries + 23 ice layers in 32 moves sat at the bot win/lose line (Pass 10)
	goal_got = 0
	selected = Vector2i(-1, -1)
	busy = 0.0
	ended = false
	thaw_flash.clear()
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
	var ice_count: int = mini(8 + level * 2, 18)
	var deep_count: int = mini(1 + level, 5)
	for attempt in 80:
		grid.clear()
		ice.clear()
		for y in ROWS:
			var row: Array = []
			var irow: Array = []
			for x in COLS:
				row.append(0)
				irow.append(0)
			grid.append(row)
			ice.append(irow)
		for y in ROWS:
			for x in COLS:
				grid[y][x] = _rand_type_avoid(x, y)
		_place_ice(ice_count, deep_count)
		# the opening board must offer a move, ideally one that thaws
		if _has_move() and _has_thaw_move():
			break
	_recount_ice()

func _place_ice(ice_count: int, deep_count: int) -> void:
	var placed := 0
	var col_count: Array = []
	for x in COLS:
		col_count.append(0)
	var guard := 0
	while placed < ice_count and guard < 600:
		guard += 1
		var x := rng.randi_range(0, COLS - 1)
		var y := rng.randi_range(0, ROWS - 1)
		if int(ice[y][x]) > 0 or int(col_count[x]) >= 3:
			continue
		# spread the ice out early so thaw chains have room to start
		if placed < ice_count - 3 and _ice_neighbours(x, y) > 0:
			continue
		ice[y][x] = 2 if placed < deep_count else 1
		col_count[x] = int(col_count[x]) + 1
		placed += 1

func _ice_neighbours(x: int, y: int) -> int:
	var n := 0
	for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
		var nx: int = x + d.x
		var ny: int = y + d.y
		if nx >= 0 and ny >= 0 and nx < COLS and ny < ROWS and int(ice[ny][nx]) > 0:
			n += 1
	return n

func _recount_ice() -> void:
	ice_left = 0
	ice_layers = 0
	for y in ROWS:
		for x in COLS:
			var v: int = ice[y][x]
			if v > 0:
				ice_left += 1
				ice_layers += v

# Type used for matching: a frozen berry is locked in ice, so it acts
# as a blocker and can never form a match until it thaws.
func _match_type(x: int, y: int) -> int:
	if int(ice[y][x]) > 0:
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
		var run := 1
		for y in range(1, ROWS + 1):
			if y < ROWS and _match_type(x, y) >= 0 and _match_type(x, y) == _match_type(x, y - 1):
				run += 1
			else:
				if run >= 3 and _match_type(x, y - 1) >= 0:
					for k in range(y - run, y):
						matched[Vector2i(x, k)] = maxi(int(matched.get(Vector2i(x, k), 0)), run)
				run = 1
	return matched

func _swap_cells(a: Vector2i, b: Vector2i) -> void:
	var t: int = grid[a.y][a.x]
	grid[a.y][a.x] = grid[b.y][b.x]
	grid[b.y][b.x] = t

func _legal_swaps() -> Array:
	var out: Array = []
	for y in ROWS:
		for x in COLS:
			if int(ice[y][x]) > 0:
				continue
			for d in [Vector2i(1, 0), Vector2i(0, 1)]:
				var nx: int = x + d.x
				var ny: int = y + d.y
				if nx >= COLS or ny >= ROWS or int(ice[ny][nx]) > 0:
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

# Frozen cells a matched set would thaw (one layer each). A run of 4+
# radiates heat, so diagonals count too.
func _thaw_targets(matched: Dictionary) -> Dictionary:
	var hot := false
	for key in matched.keys():
		if int(matched[key]) >= 4:
			hot = true
	var targets := {}
	for key in matched.keys():
		var p: Vector2i = key
		var dirs: Array = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
		if hot:
			dirs.append_array([Vector2i(1, 1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(-1, -1)])
		for d in dirs:
			var dv: Vector2i = d
			var nx: int = p.x + dv.x
			var ny: int = p.y + dv.y
			if nx >= 0 and ny >= 0 and nx < COLS and ny < ROWS and int(ice[ny][nx]) > 0:
				targets[Vector2i(nx, ny)] = true
	return targets

func _has_thaw_move() -> bool:
	if ice_left == 0:
		return true
	for pair in _legal_swaps():
		var a: Vector2i = pair[0]
		var b: Vector2i = pair[1]
		_swap_cells(a, b)
		var matched := _find_matches()
		var ok := not matched.is_empty() and not _thaw_targets(matched).is_empty()
		_swap_cells(a, b)
		if ok:
			return true
	return false

# No moves left: shuffle only the thawed berries (ice stays put) until
# a move exists, preferring one that can thaw straight away.
func _reshuffle() -> void:
	var spots: Array = []
	var types: Array = []
	for y in ROWS:
		for x in COLS:
			if int(ice[y][x]) == 0:
				spots.append(Vector2i(x, y))
				types.append(int(grid[y][x]))
	var fallback: Array = []
	for attempt in 300:
		types.shuffle()
		for i in spots.size():
			var p: Vector2i = spots[i]
			grid[p.y][p.x] = int(types[i])
		if not _find_matches().is_empty() or not _has_move():
			continue
		if fallback.is_empty():
			fallback = types.duplicate()
		if _has_thaw_move():
			return
	if not fallback.is_empty():
		for i in spots.size():
			var p2: Vector2i = spots[i]
			grid[p2.y][p2.x] = int(fallback[i])
		return
	# last resort: refill thawed cells avoiding instant matches
	for p3 in spots:
		var pp: Vector2i = p3
		grid[pp.y][pp.x] = _rand_type_avoid(pp.x, pp.y)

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
	if int(ice[cpos.y][cpos.x]) > 0:
		sfx("fail", 1.25)
		popup(_center(cpos), "Frozen!", Color(0.65, 0.90, 1.0))
		buzz(18)
		selected = Vector2i(-1, -1)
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
	if cpos.x >= 0 and int(ice[cpos.y][cpos.x]) == 0 and absi(cpos.x - selected.x) + absi(cpos.y - selected.y) == 1:
		_try_swap(selected, cpos)
		selected = Vector2i(-1, -1)

func _try_swap(a: Vector2i, b: Vector2i) -> void:
	if int(ice[a.y][a.x]) > 0 or int(ice[b.y][b.x]) > 0:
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
	_resolve(matched, b)
	if state == ST_OVER:
		return
	if not _has_move():
		popup(Vector2(W() / 2, origin.y + cell * ROWS + 52), "No moves - reshuffling!", accent())
		_reshuffle()
	_check_end()

func _resolve(matched: Dictionary, focus: Vector2i) -> void:
	busy = 0.22
	var cascade := 0
	var thaws_this_move := 0
	var current := matched
	while not current.is_empty():
		cascade += 1
		var targets := _thaw_targets(current)
		var gained := 0
		for key in current.keys():
			var p: Vector2i = key
			var t: int = grid[p.y][p.x]
			if t < 0:
				continue
			if t == goal_type:
				goal_got += 1
			gained += 40 * cascade
			burst(_center(p), berry_cols[t], 7, 210.0)
			grid[p.y][p.x] = -1
		add_score(gained, _center(focus) if focus.x >= 0 else Vector2(W() / 2, origin.y + cell * ROWS + 52))
		sfx("pop", 0.95 + cascade * 0.12)
		if cascade >= 2:
			popup(Vector2(W() / 2, origin.y + cell * ROWS + 118), "Cascade x%d!" % cascade, accent2())
		# thaw one ice layer off every frozen neighbour of the match
		var freed := 0
		for key2 in targets.keys():
			var fp: Vector2i = key2
			if int(ice[fp.y][fp.x]) <= 0:
				continue
			ice[fp.y][fp.x] = int(ice[fp.y][fp.x]) - 1
			thaws_this_move += 1
			thaw_flash["%d,%d" % [fp.x, fp.y]] = 0.55
			burst(_center(fp), Color(0.75, 0.93, 1.0), 12, 240.0)
			var bonus := 40 + 20 * (thaws_this_move - 1)
			add_score(bonus, _center(fp), Color(0.65, 0.90, 1.0))
			if int(ice[fp.y][fp.x]) == 0:
				freed += 1
		if not targets.is_empty():
			sfx("collect", 0.9 + 0.12 * float(mini(thaws_this_move, 5)))
			buzz(24)
			_recount_ice()
			if thaws_this_move >= 2:
				popup(Vector2(W() / 2, origin.y + cell * ROWS + 56),
					"Thaw chain x%d!" % thaws_this_move, Color(0.65, 0.90, 1.0))
			elif freed > 0:
				popup(Vector2(W() / 2, origin.y + cell * ROWS + 56),
					"Berry thawed!", Color(0.65, 0.90, 1.0))
		_collapse()
		current = _find_matches()
		focus = Vector2i(-1, -1)
	_check_end()

# Frozen berries are pinned in their ice, so each column falls in
# segments between ice blocks; only the top segment refills from above.
func _collapse() -> void:
	for x in COLS:
		var seg_bottom := ROWS - 1
		while seg_bottom >= 0:
			if int(ice[seg_bottom][x]) > 0:
				seg_bottom -= 1
				continue
			var seg_top := seg_bottom
			while seg_top >= 0 and int(ice[seg_top][x]) == 0:
				seg_top -= 1
			seg_top += 1
			var write := seg_bottom
			for y in range(seg_bottom, seg_top - 1, -1):
				if int(grid[y][x]) >= 0:
					if write != y:
						grid[write][x] = grid[y][x]
						fall_off["%d,%d" % [x, write]] = float(write - y) * cell
						grid[y][x] = -1
					write -= 1
			var spawn := 0
			while write >= seg_top:
				spawn += 1
				grid[write][x] = rng.randi_range(0, TYPES - 1)
				fall_off["%d,%d" % [x, write]] = float(spawn + 1) * cell
				write -= 1
			seg_bottom = seg_top - 1

func _check_end() -> void:
	if state == ST_OVER or ended:
		return
	if ice_left == 0 and goal_got >= goal_need:
		ended = true
		if moves_left > 0:
			add_score(moves_left * 40, Vector2(W() / 2, origin.y + cell * ROWS + 52), accent())
		game_over(true, "Pantry stocked! Every berry thawed with %d moves to spare." % moves_left)
	elif moves_left <= 0:
		ended = true
		if ice_left > 0:
			game_over(false, "Out of moves. %d berries are still frozen in the pantry." % ice_left)
		else:
			game_over(false, "Ice cleared, but the pantry wanted %d %s berries - you gathered %d." % [goal_need, berry_names[goal_type], goal_got])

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
	for k2 in thaw_flash.keys():
		thaw_flash[k2] = float(thaw_flash[k2]) - delta
		if float(thaw_flash[k2]) <= 0.0:
			done2.append(k2)
	for k3 in done2:
		thaw_flash.erase(k3)

func hud_text() -> String:
	# Moves/Ice already sit on the goal card; keep the top HUD short
	# so it does not crowd the pause button.
	return "Lv %d" % level

func _draw_berry(c: Control, center: Vector2, t: int, r: float, frosted: bool) -> void:
	var colr: Color = berry_cols[t]
	if frosted:
		colr = colr.lerp(Color(0.82, 0.92, 1.0), 0.55)
	match t:
		0: # strawberry: pointed heart, leafy top, seed dots
			var pts := PackedVector2Array()
			for i in 25:
				var a := float(i) / 24.0 * TAU
				var px := sin(a) * r * 0.82
				var py := -cos(a) * r * 0.78 + (r * 0.30 if cos(a) < 0.0 else 0.0)
				pts.append(center + Vector2(px, py))
			c.draw_polygon(pts, PackedColorArray([colr]))
			for i in 5:
				var la := -PI / 2.0 + (float(i) - 2.0) * 0.42
				c.draw_line(center + Vector2(0, -r * 0.72),
					center + Vector2(cos(la), sin(la)) * r * 0.95,
					Color(0.30, 0.68, 0.30) if not frosted else Color(0.62, 0.82, 0.70), r * 0.20, true)
			for i in 6:
				var sx := center.x + (float(i % 3) - 1.0) * r * 0.42
				var sy := center.y - r * 0.28 + float(i / 3) * r * 0.52
				c.draw_circle(Vector2(sx, sy), r * 0.075, Color(1, 0.92, 0.70, 0.9))
		1: # blueberry: round, pale crown star
			c.draw_circle(center, r * 0.88, colr)
			c.draw_arc(center, r * 0.88, 0, TAU, 32, colr.darkened(0.30), 3.0, true)
			c.draw_polygon(star_points(center + Vector2(0, -r * 0.18), r * 0.34, r * 0.16),
				PackedColorArray([colr.lightened(0.45)]))
			c.draw_circle(center + Vector2(-r * 0.36, r * 0.30), r * 0.16, Color(1, 1, 1, 0.55))
		2: # raspberry: cluster of small drupelets
			for i in 9:
				var a2 := float(i) / 9.0 * TAU
				var rr := r * 0.52 if i < 8 else 0.0
				var p := center + Vector2(cos(a2), sin(a2) * 1.08) * rr
				if i == 8:
					p = center
				c.draw_circle(p, r * 0.40, colr if i % 2 == 0 else colr.lightened(0.16))
				c.draw_circle(p + Vector2(-r * 0.12, -r * 0.12), r * 0.10, Color(1, 1, 1, 0.60))
			c.draw_line(center + Vector2(0, -r * 0.80), center + Vector2(r * 0.16, -r * 1.05),
				Color(0.30, 0.68, 0.30) if not frosted else Color(0.62, 0.82, 0.70), r * 0.13, true)
		3: # cloudberry: fewer, bigger amber drupelets
			for i in 6:
				var a3 := float(i) / 6.0 * TAU + 0.4
				var p2 := center + Vector2(cos(a3), sin(a3)) * r * 0.44
				c.draw_circle(p2, r * 0.50, colr if i % 2 == 0 else colr.lightened(0.18))
				c.draw_circle(p2 + Vector2(-r * 0.15, -r * 0.15), r * 0.13, Color(1, 1, 1, 0.65))
			c.draw_circle(center, r * 0.46, colr.lightened(0.10))
			c.draw_circle(center + Vector2(-r * 0.14, -r * 0.14), r * 0.12, Color(1, 1, 1, 0.65))
		_: # gooseberry: green oval with pale stripes
			var pts2 := PackedVector2Array()
			for i in 25:
				var a4 := float(i) / 24.0 * TAU
				pts2.append(center + Vector2(sin(a4) * r * 0.72, -cos(a4) * r * 0.92))
			c.draw_polygon(pts2, PackedColorArray([colr]))
			for i in 3:
				var off := (float(i) - 1.0) * r * 0.34
				c.draw_line(center + Vector2(off, -r * 0.72), center + Vector2(off * 1.15, r * 0.72),
					colr.lightened(0.38), 3.0, true)
			c.draw_line(center + Vector2(0, -r * 0.92), center + Vector2(r * 0.20, -r * 1.12),
				Color(0.45, 0.32, 0.18) if not frosted else Color(0.70, 0.78, 0.80), r * 0.12, true)
			c.draw_circle(center + Vector2(-r * 0.30, -r * 0.34), r * 0.15, Color(1, 1, 1, 0.60))

func _draw_ice(c: Control, ctr: Vector2, layers: int) -> void:
	var rect := Rect2(ctr - Vector2(cell, cell) * 0.46, Vector2(cell, cell) * 0.92)
	var deep := layers >= 2
	rrect(c, rect, 16, Color(0.62, 0.86, 1.0, 0.52 if deep else 0.38),
		Color(0.88, 0.97, 1.0, 0.95), 3)
	# frost streaks and a snowflake in the corner
	c.draw_line(rect.position + Vector2(cell * 0.16, cell * 0.78),
		rect.position + Vector2(cell * 0.52, cell * 0.20), Color(1, 1, 1, 0.55), 4.0, true)
	c.draw_line(rect.position + Vector2(cell * 0.42, cell * 0.84),
		rect.position + Vector2(cell * 0.80, cell * 0.30), Color(1, 1, 1, 0.40), 3.0, true)
	var fl := rect.position + Vector2(cell * 0.80, cell * 0.20)
	for i in 3:
		var a := float(i) * PI / 3.0 + time_alive * 0.4
		c.draw_line(fl - Vector2(cos(a), sin(a)) * cell * 0.11,
			fl + Vector2(cos(a), sin(a)) * cell * 0.11, Color(1, 1, 1, 0.9), 3.0, true)
	# frost dots show the layers left: two = deep-frozen
	for i in layers:
		var dp := ctr + Vector2((float(i) - float(layers - 1) / 2.0) * cell * 0.24, cell * 0.34)
		c.draw_circle(dp, cell * 0.085, Color(0.10, 0.34, 0.62, 0.95))
		c.draw_arc(dp, cell * 0.085, 0, TAU, 20, Color(1, 1, 1, 0.9), 2.0, true)

func draw_game(c: Control) -> void:
	_layout()
	# pantry goal card: collect goal + ice left + moves
	rrect(c, Rect2(28, 96, W() - 56, 168), 26, panel_col(), Color(1, 1, 1, 0.22), 2)
	_draw_berry(c, Vector2(96, 168), goal_type, 42.0, false)
	dtext(c, "Collect %s" % berry_names[goal_type], Vector2(W() / 2 - 58, 138), 33, ink())
	var frac := clampf(float(goal_got) / float(goal_need), 0.0, 1.0)
	rrect(c, Rect2(164, 164, W() - 380, 26), 13, Color(0, 0, 0, 0.45))
	if frac > 0.0:
		rrect(c, Rect2(164, 164, (W() - 380) * frac, 26), 13, berry_cols[goal_type])
	dtext(c, "%d / %d" % [goal_got, goal_need], Vector2(W() / 2 - 34, 222), 29, accent())
	# ice counter on the right of the card
	var ice_ctr := Vector2(W() - 118, 168)
	rrect(c, Rect2(ice_ctr - Vector2(38, 38), Vector2(76, 76)), 16,
		Color(0.62, 0.86, 1.0, 0.45), Color(0.88, 0.97, 1.0, 0.95), 3)
	for i in 3:
		var a := float(i) * PI / 3.0
		c.draw_line(ice_ctr - Vector2(cos(a), sin(a)) * 24.0,
			ice_ctr + Vector2(cos(a), sin(a)) * 24.0, Color(1, 1, 1, 0.95), 4.0, true)
	dtext(c, "Ice %d" % ice_left, Vector2(W() - 118, 228), 28,
		Color(0.65, 0.90, 1.0) if ice_left > 0 else Color(0.45, 1.0, 0.62))
	# Moves sits on the card's bottom row, clear of the pause button
	# above the card's top-right corner.
	dtext(c, "Moves %d" % moves_left, Vector2(W() / 2 + 92, 222), 29,
		Color(1, 0.6, 0.55) if moves_left <= 5 else ink())
	# pantry shelf board
	rrect(c, Rect2(origin - Vector2(14, 14), Vector2(cell * COLS + 28, cell * ROWS + 28)), 28,
		Color(0.05, 0.14, 0.30, 0.88), Color(1, 1, 1, 0.18), 2)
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
			var layers: int = ice[y][x]
			if t >= 0:
				var off := float(fall_off.get("%d,%d" % [x, y], 0.0))
				_draw_berry(c, ctr - Vector2(0, off), t, cell * 0.38, layers > 0)
			if layers > 0:
				_draw_ice(c, ctr, layers)
			var flash := float(thaw_flash.get("%d,%d" % [x, y], 0.0))
			if flash > 0.0:
				rrect(c, Rect2(ctr - Vector2(cell, cell) * 0.48, Vector2(cell, cell) * 0.96), 16,
					Color(0.75, 0.93, 1.0, flash * 0.55))
	# hint line under the shelf, clear of popups above it
	var hint := "Match beside ice to thaw it"
	if ice_left == 0:
		hint = "Ice clear! Collect the berries"
	elif moves_left <= 5:
		hint = "Few moves left - thaw fast!"
	dtext(c, hint, Vector2(W() / 2, origin.y + cell * ROWS + 206), 25, Color(1, 1, 1, 0.85), false)

func selftest_step(i: int) -> void:
	if i % 7 != 0 or busy > 0.0:
		return
	# bot: try every legal swap, play the one with the best thaw value
	# (freeing a berry beats cracking deep ice, goal berries count extra)
	var best_a := Vector2i(-1, -1)
	var best_b := Vector2i(-1, -1)
	var best_value := -1
	for pair in _legal_swaps():
		var a: Vector2i = pair[0]
		var b: Vector2i = pair[1]
		_swap_cells(a, b)
		var matched := _find_matches()
		var value := 0
		if not matched.is_empty():
			for key in matched.keys():
				var p: Vector2i = key
				value += 12
				if int(grid[p.y][p.x]) == goal_type:
					value += 16
				if int(matched[key]) >= 4:
					value += 14
			var targets := _thaw_targets(matched)
			for key2 in targets.keys():
				var fp: Vector2i = key2
				value += 90 if int(ice[fp.y][fp.x]) == 1 else 55
				if int(grid[fp.y][fp.x]) == goal_type:
					value += 20
		_swap_cells(a, b)
		if not matched.is_empty() and value > best_value:
			best_value = value
			best_a = a
			best_b = b
	if best_a.x >= 0:
		press(_center(best_a))
		press(_center(best_b))

# Menu motif (extracted verbatim from core draw_menu_art, "frostberry" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	# pantry shelf with berries frozen in ice cubes
	rrect(c, Rect2(center.x - 176, center.y + 86, 352, 34), 14,
		Color(0.42, 0.28, 0.16), Color(0.28, 0.18, 0.10), 3)
	rrect(c, Rect2(center.x - 176, center.y + 86, 352, 12), 6,
		Color(0.58, 0.40, 0.24))
	# big centre ice cube with a strawberry inside
	var fb_c := center + Vector2(0, -6)
	c.draw_circle(fb_c + Vector2(0, 8), 52.0, accent())
	c.draw_polygon(PackedVector2Array([fb_c + Vector2(-44, 26),
		fb_c + Vector2(44, 26), fb_c + Vector2(0, 84)]),
		PackedColorArray([accent()]))
	for fb_k in 5:
		var fb_la := -PI / 2.0 + (float(fb_k) - 2.0) * 0.42
		c.draw_line(fb_c + Vector2(0, -40),
			fb_c + Vector2(cos(fb_la), sin(fb_la)) * 58.0,
			Color(0.30, 0.68, 0.30), 11.0, true)
	for fb_k in 6:
		var fb_sx := fb_c.x + (float(fb_k % 3) - 1.0) * 26.0
		var fb_sy := fb_c.y - 12.0 + float(fb_k / 3) * 34.0
		c.draw_circle(Vector2(fb_sx, fb_sy), 5.0, Color(1, 0.92, 0.70, 0.9))
	rrect(c, Rect2(fb_c - Vector2(76, 76), Vector2(152, 168)), 26,
		Color(0.62, 0.86, 1.0, 0.38), Color(0.88, 0.97, 1.0, 0.95), 4)
	c.draw_line(fb_c + Vector2(-56, 66), fb_c + Vector2(6, -58),
		Color(1, 1, 1, 0.55), 6.0, true)
	c.draw_line(fb_c + Vector2(-16, 76), fb_c + Vector2(48, -34),
		Color(1, 1, 1, 0.40), 4.0, true)
	# smaller blueberry cube, left
	var fb_l := center + Vector2(-128, 34)
	c.draw_circle(fb_l, 34.0, Color(0.25, 0.42, 0.95))
	c.draw_polygon(star_points(fb_l + Vector2(0, -8), 15, 7),
		PackedColorArray([Color(0.62, 0.74, 1.0)]))
	rrect(c, Rect2(fb_l - Vector2(50, 50), Vector2(100, 104)), 20,
		Color(0.62, 0.86, 1.0, 0.42), Color(0.88, 0.97, 1.0, 0.95), 3)
	c.draw_line(fb_l + Vector2(-36, 40), fb_l + Vector2(4, -40),
		Color(1, 1, 1, 0.5), 4.0, true)
	# raspberry cube, right, deep-frozen (two frost dots)
	var fb_r := center + Vector2(128, 34)
	for fb_k in 7:
		var fb_a := float(fb_k) / 7.0 * TAU
		var fb_p := fb_r + Vector2(cos(fb_a), sin(fb_a)) * 20.0
		if fb_k == 6:
			fb_p = fb_r
		c.draw_circle(fb_p, 17.0, Color(0.96, 0.38, 0.62) if fb_k % 2 == 0 else Color(0.98, 0.55, 0.74))
	rrect(c, Rect2(fb_r - Vector2(50, 50), Vector2(100, 104)), 20,
		Color(0.62, 0.86, 1.0, 0.52), Color(0.88, 0.97, 1.0, 0.95), 3)
	c.draw_line(fb_r + Vector2(-36, 40), fb_r + Vector2(4, -40),
		Color(1, 1, 1, 0.5), 4.0, true)
	for fb_k in 2:
		var fb_dp := fb_r + Vector2((float(fb_k) - 0.5) * 26.0, 34.0)
		c.draw_circle(fb_dp, 8.0, Color(0.10, 0.34, 0.62, 0.95))
		c.draw_arc(fb_dp, 8.0, 0, TAU, 20, Color(1, 1, 1, 0.9), 2.0, true)
	# snowflakes drifting over the shelf
	for fb_k in 3:
		var fb_fl := center + Vector2(-118.0 + float(fb_k) * 118.0,
			-128.0 + (18.0 if fb_k == 1 else 0.0))
		for fb_j in 3:
			var fb_fa := float(fb_j) * PI / 3.0 + time_alive * 0.4
			c.draw_line(fb_fl - Vector2(cos(fb_fa), sin(fb_fa)) * 17.0,
				fb_fl + Vector2(cos(fb_fa), sin(fb_fa)) * 17.0,
				Color(1, 1, 1, 0.9), 4.0, true)
	c.draw_polygon(star_points(center + Vector2(150, -96), 20, 9),
		PackedColorArray([accent2()]))
