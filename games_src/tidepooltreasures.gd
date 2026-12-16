# Tidepool Treasures — match-3 in a rock pool. Matches raise the tide;
# a full tide washes the bottom row away for bonus points, then floods
# one column shut for several moves. Collect the goal treasure and hit
# the score target before your moves run out.
extends "res://scripts/core.gd"

const COLS := 7
const ROWS := 8
const TYPES := 6
const TIDE_MAX := 100
const TIDE_PER_TILE := 4
const FLOOD_MOVES := 4

var grid: Array = []          # grid[y][x] = treasure type, -1 empty
var cell: float = 92.0
var origin := Vector2.ZERO
var selected := Vector2i(-1, -1)
var moves_left: int = 28
var goal_type: int = 0
var goal_need: int = 16
var goal_got: int = 0
var target_score: int = 3900
var tide: int = 0
var flood_col: int = -1       # -1 = no flooded column
var flood_left: int = 0       # moves until the flooded column drains
var flood_fresh: bool = false # flooded during the current move
var busy: float = 0.0
var wash_t: float = 0.0       # foam flash timer after a tide surge
var surge_depth: int = 0
var fall_off: Dictionary = {} # "x,y" -> pixel offset animating to 0
var treasure_cols: Array[Color] = [
	Color(1.0, 0.62, 0.72), Color(1.0, 0.58, 0.28), Color(0.97, 0.94, 0.90),
	Color(0.94, 0.36, 0.42), Color(1.0, 0.80, 0.28), Color(0.25, 0.88, 0.78)]
var treasure_names := ["Shell", "Starfish", "Pearl", "Coral", "Doubloon", "Sea Glass"]

func game_config() -> Dictionary:
	return {
		"title": "Tidepool Treasures",
		"subtitle": "Match treasures. Ride the rising tide.",
		"howto": "Swap neighbouring treasures to line up 3 or more of a kind. Collect the goal treasure and reach the score target before your moves run out.\n\nEvery matched treasure raises the tide meter. When the tide is full, a surge washes the whole bottom row away for bonus points — but then one column floods shut: its treasures are frozen, cannot be swapped and cannot match, until the water drains a few moves later.\n\nPlan around the flood, and time big matches to trigger the surge when the bottom row holds goal treasures!",
		"hint": "Tap a treasure, then tap a neighbour to swap",
		"motif": "wave",
		"has_levels": true,
		"bg_top": Color(0.024, 0.196, 0.306), "bg_bot": Color(0.039, 0.369, 0.431),
		"accent": Color(1.0, 0.784, 0.341), "accent2": Color(0.180, 0.902, 0.784),
		"panel": Color(0.035, 0.20, 0.27, 0.94),
	}

func _layout() -> void:
	cell = minf((W() - 56.0) / COLS, (H() - 470.0) / ROWS)
	origin = Vector2((W() - cell * COLS) / 2.0, 292.0)

func reset_game() -> void:
	_layout()
	moves_left = 26 + mini(level, 8)
	goal_type = (level - 1) % TYPES
	goal_need = 14 + mini(level, 8) * 2
	goal_got = 0
	target_score = 3200 + mini(level, 8) * 700
	tide = 0
	flood_col = -1
	flood_left = 0
	flood_fresh = false
	selected = Vector2i(-1, -1)
	busy = 0.0
	wash_t = 0.0
	surge_depth = 0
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
	grid.clear()
	for y in ROWS:
		var row: Array = []
		for x in COLS:
			row.append(0)
		grid.append(row)
	for y in ROWS:
		for x in COLS:
			grid[y][x] = _rand_type_avoid(x, y)
	if not _has_move():
		_fill_board()

# Type used for matching: flooded-column treasures are frozen in dark
# water, so they act as blockers and can never form a match.
func _match_type(x: int, y: int) -> int:
	if x == flood_col:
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

func _has_move() -> bool:
	for y in ROWS:
		for x in COLS:
			if x == flood_col:
				continue
			for d in [Vector2i(1, 0), Vector2i(0, 1)]:
				var nx: int = x + d.x
				var ny: int = y + d.y
				if nx >= COLS or ny >= ROWS or nx == flood_col:
					continue
				_swap_cells(Vector2i(x, y), Vector2i(nx, ny))
				var ok := not _find_matches().is_empty()
				_swap_cells(Vector2i(x, y), Vector2i(nx, ny))
				if ok:
					return true
	return false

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
	if cpos.x == flood_col:
		sfx("fail", 1.2)
		popup(_center(cpos), "Flooded!", Color(0.55, 0.85, 1.0))
		buzz(18)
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
	pos -= _scene_off()  # Patch Pass 4 viewport
	if busy > 0.0 or selected.x < 0:
		return
	var cpos := _cell_at(pos)
	if cpos.x >= 0 and cpos.x != flood_col and absi(cpos.x - selected.x) + absi(cpos.y - selected.y) == 1:
		_try_swap(selected, cpos)
		selected = Vector2i(-1, -1)

func _try_swap(a: Vector2i, b: Vector2i) -> void:
	if a.x == flood_col or b.x == flood_col:
		return
	_swap_cells(a, b)
	var matched := _find_matches()
	if matched.is_empty():
		_swap_cells(a, b)
		sfx("fail", 1.3)
		buzz(18)
		return
	moves_left -= 1
	flood_fresh = false
	sfx("select")
	_resolve(matched, b)
	if state == ST_OVER:
		return
	# an older flood drains one step per successful move
	if flood_col >= 0 and not flood_fresh:
		flood_left -= 1
		if flood_left <= 0:
			popup(Vector2(origin.x + (flood_col + 0.5) * cell, origin.y - 30),
				"The flood drains!", Color(0.55, 0.90, 1.0))
			sfx("collect", 0.8)
			flood_col = -1
			flood_left = 0
	if not _has_move():
		popup(Vector2(W() / 2, origin.y - 56), "No moves — the pool reshuffles!", accent())
		_fill_board()
	_check_end()

func _resolve(matched: Dictionary, focus: Vector2i) -> void:
	busy = 0.30
	var cascade := 0
	var current := matched
	while not current.is_empty():
		cascade += 1
		var gained := 0
		for key in current.keys():
			var p: Vector2i = key
			var t: int = grid[p.y][p.x]
			if t < 0:
				continue
			if t == goal_type:
				goal_got += 1
			gained += 60 * cascade
			tide = mini(TIDE_MAX, tide + TIDE_PER_TILE)
			burst(_center(p), treasure_cols[t], 7, 210.0)
			grid[p.y][p.x] = -1
		add_score(gained, _center(focus) if focus.x >= 0 else Vector2(W() / 2, 250))
		sfx("pop", 0.95 + cascade * 0.12)
		if cascade >= 2:
			popup(Vector2(W() / 2, origin.y - 56), "Cascade x%d!" % cascade, accent2())
		_collapse()
		current = _find_matches()
		focus = Vector2i(-1, -1)
	if tide >= TIDE_MAX and surge_depth == 0:
		_tide_surge()
	_check_end()

# Full tide: the surge washes the bottom row away for bonus points,
# refills the pool, then floods one random column shut for a few moves.
func _tide_surge() -> void:
	surge_depth += 1
	tide = 0
	wash_t = 0.9
	flood_col = -1
	flood_left = 0
	var bonus := 0
	for x in COLS:
		var p := Vector2i(x, ROWS - 1)
		var t: int = grid[p.y][p.x]
		if t == goal_type:
			goal_got += 1
		bonus += 50
		burst(_center(p), Color(0.65, 0.92, 1.0), 14, 300.0)
		grid[p.y][p.x] = -1
	add_score(bonus, Vector2(W() / 2, origin.y + cell * ROWS - cell * 0.5), Color(0.65, 0.92, 1.0))
	popup(Vector2(W() / 2, origin.y - 56), "TIDE SURGE!", Color(0.65, 0.92, 1.0))
	sfx("levelup", 0.9)
	buzz(45)
	do_shake(6.0)
	_collapse()
	var chained := _find_matches()
	if not chained.is_empty():
		_resolve(chained, Vector2i(-1, -1))
	# now the water settles into one column and floods it shut
	flood_col = rng.randi_range(0, COLS - 1)
	flood_left = FLOOD_MOVES
	flood_fresh = true
	selected = Vector2i(-1, -1)
	popup(Vector2(origin.x + (flood_col + 0.5) * cell, origin.y - 30),
		"Column flooded!", Color(0.55, 0.85, 1.0))
	sfx("fail", 0.8)
	surge_depth -= 1

func _collapse() -> void:
	for x in COLS:
		if x == flood_col:
			continue # frozen column: nothing falls, nothing refills
		var write := ROWS - 1
		for y in range(ROWS - 1, -1, -1):
			if grid[y][x] >= 0:
				if write != y:
					grid[write][x] = grid[y][x]
					fall_off["%d,%d" % [x, write]] = float(write - y) * cell
					grid[y][x] = -1
				write -= 1
		var spawn := 0
		while write >= 0:
			spawn += 1
			grid[write][x] = rng.randi_range(0, TYPES - 1)
			fall_off["%d,%d" % [x, write]] = float(spawn + 1) * cell
			write -= 1

func _check_end() -> void:
	if state == ST_OVER:
		return
	if goal_got >= goal_need and score >= target_score:
		game_over(true, "Collected %d %s treasures with %d moves to spare." % [goal_got, treasure_names[goal_type], moves_left])
	elif moves_left <= 0:
		if goal_got >= goal_need:
			game_over(false, "Treasures collected, but score %d missed the %d target." % [score, target_score])
		else:
			game_over(false, "Out of moves. The pool wanted %d %s treasures — you gathered %d." % [goal_need, treasure_names[goal_type], goal_got])

func tick_game(delta: float) -> void:
	busy = maxf(0.0, busy - delta)
	wash_t = maxf(0.0, wash_t - delta)
	var done: Array = []
	for k in fall_off.keys():
		fall_off[k] = maxf(0.0, float(fall_off[k]) - delta * cell * 7.5)
		if float(fall_off[k]) <= 0.0:
			done.append(k)
	for k in done:
		fall_off.erase(k)

func hud_text() -> String:
	return "Lv %d • Moves %d" % [level, moves_left]

func _draw_treasure(c: Control, center: Vector2, t: int, r: float) -> void:
	var colr: Color = treasure_cols[t]
	match t:
		0: # scallop shell: fan with ridges
			var pts := PackedVector2Array()
			pts.append(center + Vector2(0, r * 0.85))
			for i in 13:
				var a := PI + float(i) / 12.0 * PI
				pts.append(center + Vector2(cos(a) * r, sin(a) * r * 0.92 + r * 0.18))
			c.draw_polygon(pts, PackedColorArray([colr]))
			for i in 7:
				var a2 := PI + float(i) / 6.0 * PI
				c.draw_line(center + Vector2(0, r * 0.85),
					center + Vector2(cos(a2) * r * 0.96, sin(a2) * r * 0.88 + r * 0.18),
					colr.darkened(0.28), 3.0, true)
			c.draw_circle(center + Vector2(0, r * 0.85), r * 0.20, colr.darkened(0.15))
		1: # starfish
			c.draw_polygon(star_points(center, r, r * 0.48), PackedColorArray([colr]))
			c.draw_circle(center, r * 0.22, colr.lightened(0.25))
			for i in 5:
				var a := -PI / 2.0 + float(i) * TAU / 5.0
				c.draw_circle(center + Vector2(cos(a), sin(a)) * r * 0.62, r * 0.10, Color(1, 1, 1, 0.65))
		2: # pearl in an open shell
			c.draw_arc(center + Vector2(0, r * 0.28), r * 0.92, PI * 0.08, PI * 0.92, 24, Color(0.85, 0.62, 0.72), r * 0.30, true)
			c.draw_circle(center - Vector2(0, r * 0.12), r * 0.62, colr)
			c.draw_arc(center - Vector2(0, r * 0.12), r * 0.62, 0, TAU, 32, Color(0.78, 0.74, 0.80), 2.5, true)
			c.draw_circle(center + Vector2(-r * 0.22, -r * 0.36), r * 0.20, Color(1, 1, 1, 0.95))
		3: # coral branches
			var base := center + Vector2(0, r * 0.85)
			var tips := [Vector2(-0.72, -0.55), Vector2(-0.30, -0.92), Vector2(0.12, -0.70),
				Vector2(0.48, -0.98), Vector2(0.78, -0.45)]
			for tip in tips:
				var tv: Vector2 = tip
				var mid := center + Vector2(tv.x * r * 0.45, r * 0.05)
				c.draw_line(base, mid, colr, r * 0.30, true)
				c.draw_line(mid, center + tv * r, colr, r * 0.24, true)
				c.draw_circle(center + tv * r, r * 0.17, colr.lightened(0.22))
			c.draw_circle(base, r * 0.26, colr.darkened(0.12))
		4: # gold doubloon
			c.draw_circle(center, r * 0.90, colr)
			c.draw_arc(center, r * 0.90, 0, TAU, 36, colr.darkened(0.35), 3.5, true)
			c.draw_arc(center, r * 0.66, 0, TAU, 32, colr.darkened(0.28), 3.0, true)
			c.draw_polygon(star_points(center, r * 0.42, r * 0.19), PackedColorArray([colr.darkened(0.22)]))
			c.draw_circle(center + Vector2(-r * 0.34, -r * 0.40), r * 0.16, Color(1, 1, 1, 0.70))
		_: # sea glass shard
			var pts2 := PackedVector2Array([center + Vector2(0, -r), center + Vector2(r * 0.78, -r * 0.25),
				center + Vector2(r * 0.52, r * 0.85), center + Vector2(-r * 0.52, r * 0.85),
				center + Vector2(-r * 0.78, -r * 0.25)])
			c.draw_polygon(pts2, PackedColorArray([colr]))
			var outline := PackedVector2Array(pts2)
			outline.append(pts2[0])
			c.draw_polyline(outline, Color(1, 1, 1, 0.55), 2.5, true)
			c.draw_line(center + Vector2(-r * 0.4, -r * 0.5), center + Vector2(r * 0.1, r * 0.6),
				Color(1, 1, 1, 0.45), 4.0, true)
			c.draw_circle(center + Vector2(-r * 0.26, -r * 0.42), r * 0.15, Color(1, 1, 1, 0.75))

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
	# pool board
	rrect(c, Rect2(origin - Vector2(14, 14), Vector2(cell * COLS + 28, cell * ROWS + 28)), 28,
		Color(0.02, 0.16, 0.24, 0.85), Color(1, 1, 1, 0.18), 2)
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
				_draw_treasure(c, ctr - Vector2(0, off), t, cell * 0.40)
	# rising water inside the pool as the tide meter fills
	var water_h := cell * 1.6 * float(tide) / float(TIDE_MAX)
	if water_h > 4.0:
		var wy := origin.y + cell * ROWS - water_h
		c.draw_rect(Rect2(origin.x, wy, cell * COLS, water_h), Color(0.15, 0.55, 0.85, 0.20))
		for i in 15:
			var wx := origin.x + (float(i) + 0.5) * cell * COLS / 15.0
			c.draw_circle(Vector2(wx, wy + sin(time_alive * 3.2 + float(i) * 1.3) * 4.0), 9.0,
				Color(0.65, 0.92, 1.0, 0.35))
	# surge foam sweeping the bottom row
	if wash_t > 0.0:
		var a := clampf(wash_t / 0.9, 0.0, 1.0)
		var fy := origin.y + cell * (ROWS - 1)
		c.draw_rect(Rect2(origin.x, fy, cell * COLS, cell), Color(0.80, 0.95, 1.0, 0.45 * a))
		for i in 22:
			var fx := origin.x + fmod(float(i) * 67.0 + time_alive * 420.0, cell * COLS)
			c.draw_circle(Vector2(fx, fy + cell * 0.5 + sin(float(i) * 2.1 + time_alive * 9.0) * cell * 0.3),
				10.0, Color(1, 1, 1, 0.75 * a))
	# flooded column: dark water over frozen treasures
	if flood_col >= 0:
		var fx0 := origin.x + flood_col * cell
		c.draw_rect(Rect2(fx0, origin.y, cell, cell * ROWS), Color(0.03, 0.20, 0.45, 0.62))
		rrect(c, Rect2(fx0 + 2, origin.y + 2, cell - 4, cell * ROWS - 4), 14,
			Color(0, 0, 0, 0), Color(0.45, 0.80, 1.0, 0.9), 3)
		for i in 9:
			var by := origin.y + fmod(float(i) * 113.0 + time_alive * 55.0, cell * ROWS)
			var bx := fx0 + cell * (0.28 + 0.44 * fmod(float(i) * 0.37, 1.0))
			c.draw_circle(Vector2(bx, by), 5.0 + fmod(float(i) * 1.7, 5.0), Color(0.75, 0.93, 1.0, 0.55))
		for i in 4:
			c.draw_circle(Vector2(fx0 + (float(i) + 0.5) * cell / 4.0,
				origin.y + 4.0 + sin(time_alive * 4.0 + float(i) * 1.6) * 4.0), 11.0,
				Color(0.65, 0.92, 1.0, 0.65))
		var badge := Vector2(fx0 + cell / 2.0, origin.y + cell * 0.5)
		c.draw_circle(badge, 27.0, Color(0.04, 0.24, 0.48, 0.95))
		c.draw_arc(badge, 27.0, 0, TAU, 28, Color(0.65, 0.92, 1.0), 3.0, true)
		dtext(c, str(flood_left), badge, 34, Color(1, 1, 1))
	# tide meter under the pool
	var ty := origin.y + cell * ROWS + 44.0
	dtext(c, "TIDE", Vector2(86, ty + 24), 30, Color(0.65, 0.92, 1.0))
	var bar := Rect2(150, ty, W() - 280, 48)
	rrect(c, bar, 24, Color(0, 0, 0, 0.45), Color(1, 1, 1, 0.30), 2)
	var tfrac := float(tide) / float(TIDE_MAX)
	if tfrac > 0.0:
		rrect(c, Rect2(bar.position, Vector2(bar.size.x * tfrac, 48)), 24,
			Color(0.16, 0.62, 0.95) if tide < 75 else Color(0.35, 0.85, 1.0))
		for i in 8:
			var wx2 := bar.position.x + (float(i) + 0.5) * bar.size.x * tfrac / 8.0
			c.draw_circle(Vector2(wx2, bar.position.y + 8.0 + sin(time_alive * 4.5 + float(i) * 1.4) * 3.0),
				8.0, Color(0.85, 0.97, 1.0, 0.8))
	dtext(c, "%d%%" % tide, Vector2(W() - 82, ty + 24), 30, ink())
	if flood_col >= 0:
		dtext(c, "A column is flooded shut — %d moves until it drains" % flood_left,
			Vector2(W() / 2, ty + 86), 27, Color(0.65, 0.90, 1.0), false)
	elif tide >= 75:
		dtext(c, "The tide is about to surge!", Vector2(W() / 2, ty + 86), 27, accent(), false)
	# goal card last: falling treasures pass behind it, never over its text
	# goal card
	rrect(c, Rect2(28, 96, W() - 56, 168), 26, panel_col(), Color(1, 1, 1, 0.22), 2)
	_draw_treasure(c, Vector2(100, 172), goal_type, 44.0)
	dtext(c, "Collect %s" % treasure_names[goal_type], Vector2(W() / 2 - 66, 140), 34, ink())
	var frac := clampf(float(goal_got) / float(goal_need), 0.0, 1.0)
	rrect(c, Rect2(168, 166, W() - 336, 26), 13, Color(0, 0, 0, 0.45))
	if frac > 0.0:
		rrect(c, Rect2(168, 166, (W() - 336) * frac, 26), 13, treasure_cols[goal_type])
	dtext(c, "%d / %d" % [goal_got, goal_need], Vector2(W() / 2 + 24, 222), 29, accent())
	dtext(c, "Target %d" % target_score, Vector2(170, 222), 27, Color(1, 1, 1, 0.85), false)
	dtext(c, "Moves %d" % moves_left, Vector2(W() - 112, 140), 31,
		Color(1, 0.6, 0.55) if moves_left <= 5 else ink())
	c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)  # Patch Pass 4 viewport

func selftest_step(i: int) -> void:
	if i % 8 != 0 or busy > 0.0:
		return
	# bot: try every legal swap, play the one matching the most tiles
	# (goal treasures count triple), through the normal input path
	var best_a := Vector2i(-1, -1)
	var best_b := Vector2i(-1, -1)
	var best_value := -1
	for y in ROWS:
		for x in COLS:
			if x == flood_col:
				continue
			for d in [Vector2i(1, 0), Vector2i(0, 1)]:
				var nx: int = x + d.x
				var ny: int = y + d.y
				if nx >= COLS or ny >= ROWS or nx == flood_col:
					continue
				_swap_cells(Vector2i(x, y), Vector2i(nx, ny))
				var matched := _find_matches()
				var value := 0
				for key in matched.keys():
					var p: Vector2i = key
					value += 12
					if int(grid[p.y][p.x]) == goal_type:
						value += 24
					if int(matched[key]) >= 4:
						value += 10
				_swap_cells(Vector2i(x, y), Vector2i(nx, ny))
				if not matched.is_empty() and value > best_value:
					best_value = value
					best_a = Vector2i(x, y)
					best_b = Vector2i(nx, ny)
	if best_a.x >= 0:
		press(_scene_off() + (_center(best_a)))
		press(_scene_off() + (_center(best_b)))

# Menu motif (extracted verbatim from core draw_menu_art, "wave" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	for i in 3:
		var pts := PackedVector2Array()
		for k in 25:
			var t := float(k) / 24.0
			pts.append(center + Vector2(-105 + t * 210.0,
				38.0 - i * 30.0 + sin(t * PI * 3.0 + time_alive * 2.0 + i) * 13.0))
		pts.append(center + Vector2(105, 96))
		pts.append(center + Vector2(-105, 96))
		c.draw_polygon(pts, PackedColorArray([accent2().lerp(Color(0.75, 0.95, 1.0), float(i) / 2.0)]))
	c.draw_polygon(star_points(center + Vector2(-42, -58), 40, 19), PackedColorArray([Color(1, 0.6, 0.36)]))
	c.draw_circle(center + Vector2(52, -62), 27, Color(0.98, 0.97, 1))
	c.draw_circle(center + Vector2(43, -71), 9, Color.WHITE)
