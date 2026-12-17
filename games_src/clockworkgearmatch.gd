# Clockwork Gear Match — match-3 inside a clock movement.
# The board is three meshing gear rings. Swap neighbouring gears to
# match 3+, and after every successful match one ring rotates one
# step — outer, then inner, then core, in turn: outer and core
# clockwise, inner counter-clockwise (the escapement reverses every
# fifth move). The rotation itself can
# line up bonus matches that wind the mainspring double, so the
# layout you must plan for is the one after the turn, not before it.
# Wind the mainspring to its goal before your moves run out.
extends "res://scripts/core.gd"

const COLS := 7
const ROWS := 7
const FLIP_EVERY := 5      # escapement reverses ring direction

var grid: Array = []       # grid[y][x] = gear type, -1 empty
var types: int = 5
var cell: float = 94.0
var origin := Vector2.ZERO
var selected := Vector2i(-1, -1)
var moves_left: int = 22
var moves_made: int = 0
var wind: int = 0
var wind_goal: int = 70
var dir_sign: int = 1      # +1 outer ring clockwise, -1 reversed
var next_ring: int = 0     # ring that turns after the next match
var phase: String = "idle" # idle / pre_rotate / rotating / settle
var phase_t: float = 0.0
var ended: bool = false
var fall_off: Dictionary = {}   # "x,y" -> pixel offset animating to 0
var rot_from: Dictionary = {}   # "x,y" -> Vector2 centre tile came from
var rot_t: float = 1.0          # 0..1 rotation slide progress
var gear_cols: Array[Color] = [
	Color(0.98, 0.72, 0.25), Color(0.45, 0.85, 0.80), Color(0.95, 0.42, 0.45),
	Color(0.62, 0.58, 0.98), Color(0.55, 0.90, 0.45), Color(0.98, 0.55, 0.85)]
var gear_names := ["Brass", "Patina", "Ruby", "Violet", "Jade", "Rose"]
var gear_teeth := [8, 6, 10, 7, 9, 12]

func game_config() -> Dictionary:
	return {
		"title": "Clockwork Gear Match",
		"subtitle": "Every match turns the gears.",
		"howto": "Swap neighbouring gears to line up 3 or more of a kind. Every match winds the mainspring — reach the wind goal before your moves run out.\n\nHere is the catch: after each match one ring of the movement turns one step — outer, then inner, then core, in turn. The outer and core rings rotate clockwise, the inner ring counter-clockwise, like meshing gears — the lit ring and its chevrons show which ring turns next, and which way. That rotation can line up bonus matches that wind the spring double, so plan for the board AFTER the turn, not the one in front of you.\n\nEvery fifth move the escapement flips and all rings reverse direction, so watch the arrows. Match 4 or 5 for extra wind, and set up pairs the rotation will carry into line! Later levels demand a tighter spring in fewer moves.",
		"hint": "Match, then the rings rotate",
		"motif": "clockworkgear",
		"has_levels": true,
		"bg_top": Color(0.14, 0.10, 0.07), "bg_bot": Color(0.24, 0.16, 0.09),
		"accent": Color(1.0, 0.72, 0.30), "accent2": Color(0.50, 0.83, 0.76),
		"panel": Color(0.20, 0.14, 0.08, 0.94),
	}

func _layout() -> void:
	cell = minf((W() - 56.0) / COLS, (H() - 470.0) / ROWS)
	origin = Vector2((W() - cell * COLS) / 2.0, 292.0)

func reset_game() -> void:
	_layout()
	types = 6
	moves_left = 18 + mini(level, 4)
	moves_made = 0
	wind = 0
	# Patch 10: cap wind goal — moves cap at 22 (L4) and a move
	# winds ~4-9; uncapped L25 needed 27.7/move, L12 15.9/move.
	wind_goal = mini(110 + level * 20, 140)
	dir_sign = 1
	next_ring = 0
	selected = Vector2i(-1, -1)
	phase = "idle"
	phase_t = 0.0
	ended = false
	fall_off.clear()
	rot_from.clear()
	rot_t = 1.0
	_fill_board()

func _rand_type_avoid(x: int, y: int) -> int:
	for tries in 24:
		var t := rng.randi_range(0, types - 1)
		if x >= 2 and int(grid[y][x - 1]) == t and int(grid[y][x - 2]) == t:
			continue
		if y >= 2 and int(grid[y - 1][x]) == t and int(grid[y - 2][x]) == t:
			continue
		if y + 2 < ROWS and int(grid[y + 1][x]) == t \
				and int(grid[y + 2][x]) == t:
			continue
		return t
	return rng.randi_range(0, types - 1)

func _fill_board() -> void:
	for attempt in 80:
		grid.clear()
		for y in ROWS:
			var row: Array = []
			for x in COLS:
				row.append(0)
			grid.append(row)
		for y in ROWS:
			for x in COLS:
				grid[y][x] = _rand_type_avoid(x, y)
		if _has_move():
			break

# Ring index of a cell: 0 outer, 1 inner, 2 core, 3 fixed hub.
func _ring_of(x: int, y: int) -> int:
	return mini(mini(x, COLS - 1 - x), mini(y, ROWS - 1 - y))

# Cells of one ring in clockwise order starting at its top-left.
func _ring_cells(ring: int) -> Array:
	var out: Array = []
	var lo := ring
	var hi := COLS - 1 - ring
	for x in range(lo, hi + 1):
		out.append(Vector2i(x, lo))
	for y in range(lo + 1, hi + 1):
		out.append(Vector2i(hi, y))
	for x in range(hi - 1, lo - 1, -1):
		out.append(Vector2i(x, hi))
	for y in range(hi - 1, lo, -1):
		out.append(Vector2i(lo, y))
	return out

# Direction a ring turns on the next rotation: +1 clockwise along
# the ring order, -1 counter-clockwise. Neighbouring rings mesh,
# so they always turn opposite ways.
func _ring_dir(ring: int) -> int:
	return dir_sign if ring % 2 == 0 else -dir_sign

func _find_matches() -> Dictionary:
	var matched := {}
	for y in ROWS:
		var run := 1
		for x in range(1, COLS + 1):
			if x < COLS and int(grid[y][x]) >= 0 \
					and int(grid[y][x]) == int(grid[y][x - 1]):
				run += 1
			else:
				if run >= 3 and int(grid[y][x - 1]) >= 0:
					for k in range(x - run, x):
						matched[Vector2i(k, y)] = run
				run = 1
	for x in COLS:
		var run2 := 1
		for y in range(1, ROWS + 1):
			if y < ROWS and int(grid[y][x]) >= 0 \
					and int(grid[y][x]) == int(grid[y - 1][x]):
				run2 += 1
			else:
				if run2 >= 3 and int(grid[y - 1][x]) >= 0:
					for k in range(y - run2, y):
						matched[Vector2i(x, k)] = maxi(
							int(matched.get(Vector2i(x, k), 0)), run2)
				run2 = 1
	return matched

func _swap_types(a: Vector2i, b: Vector2i) -> void:
	var t: int = grid[a.y][a.x]
	grid[a.y][a.x] = grid[b.y][b.x]
	grid[b.y][b.x] = t

func _legal_swaps() -> Array:
	var out: Array = []
	for y in ROWS:
		for x in COLS:
			for d in [Vector2i(1, 0), Vector2i(0, 1)]:
				var dv: Vector2i = d
				var nx: int = x + dv.x
				var ny: int = y + dv.y
				if nx < COLS and ny < ROWS:
					out.append([Vector2i(x, y), Vector2i(nx, ny)])
	return out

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

func _reshuffle() -> void:
	var spots: Array = []
	var tiles: Array = []
	for y in ROWS:
		for x in COLS:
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
	if phase != "idle":
		return
	var cpos := _cell_at(pos)
	if cpos.x < 0:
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
	if phase != "idle" or selected.x < 0:
		return
	var cpos := _cell_at(pos)
	if cpos.x >= 0 \
			and absi(cpos.x - selected.x) + absi(cpos.y - selected.y) == 1:
		_try_swap(selected, cpos)
		selected = Vector2i(-1, -1)

func _try_swap(a: Vector2i, b: Vector2i) -> void:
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
	_resolve(matched, b, 1)
	phase = "pre_rotate"
	phase_t = 0.30

# Resolve matches and their cascades. wind_mult is 2 for matches the
# ring rotation lined up — those wind the spring double.
func _resolve(matched: Dictionary, focus: Vector2i, wind_mult: int) -> void:
	var cascade := 0
	var current := matched
	while not current.is_empty():
		cascade += 1
		var gained := 0
		var wound := 0
		for key in current.keys():
			var p: Vector2i = key
			var t: int = grid[p.y][p.x]
			if t < 0:
				continue
			gained += 20 * mini(cascade, 3) * wind_mult
			wound += wind_mult
			if int(current[key]) >= 4:
				gained += 60
				wound += 1
			burst(_center(p), gear_cols[t], 8, 220.0)
			grid[p.y][p.x] = -1
		wind += wound
		add_score(gained, _center(focus) + Vector2(0, -36) if focus.x >= 0
			else Vector2(W() / 2, origin.y + cell * ROWS - 24))
		sfx("pop", 0.9 + cascade * 0.14 + (0.25 if wind_mult > 1 else 0.0))
		_collapse()
		current = _find_matches()
		focus = Vector2i(-1, -1)
	if wind_mult > 1 and cascade >= 1:
		popup(Vector2(W() / 2, origin.y + cell * ROWS + 58),
			"Gear cascade - double wind!", accent2())
		sfx("success", 1.1)
		buzz(30)
	elif cascade >= 2:
		popup(Vector2(W() / 2, origin.y + cell * ROWS + 58),
			"Cascade x%d!" % cascade, accent())

func _collapse() -> void:
	for x in COLS:
		var write := ROWS - 1
		for y in range(ROWS - 1, -1, -1):
			if int(grid[y][x]) >= 0:
				if write != y:
					grid[write][x] = grid[y][x]
					fall_off["%d,%d" % [x, write]] = minf(float(write - y), 2.0) * cell
					grid[y][x] = -1
				write -= 1
		var spawn := 0
		while write >= 0:
			spawn += 1
			# refill avoids completing a run, so cascades come from
			# the ring rotation itself, not lucky spawns
			grid[write][x] = _rand_type_avoid(x, write)
			fall_off["%d,%d" % [x, write]] = minf(float(spawn + 1), 1.6) * cell
			write -= 1

# The heart of the game: one ring steps one cell, meshing rings
# turning opposite ways, outer then inner then core in turn.
# Records where each gear came from so the slide can be animated.
func _rotate_rings() -> void:
	rot_from.clear()
	var old: Array = []
	for y in ROWS:
		old.append((grid[y] as Array).duplicate())
	for ring: int in [next_ring]:
		var cells := _ring_cells(ring)
		var n := cells.size()
		var step := _ring_dir(ring)
		for i in n:
			var src: Vector2i = cells[i]
			var dst: Vector2i = cells[(i + step + n) % n]
			grid[dst.y][dst.x] = int(old[src.y][src.x])
			rot_from["%d,%d" % [dst.x, dst.y]] = _center(src)
	rot_t = 0.0
	sfx("bounce", 0.75)
	buzz(22)

func _finish_move() -> void:
	phase = "idle"
	next_ring = (next_ring + 1) % 3
	if moves_made % FLIP_EVERY == 0:
		dir_sign = -dir_sign
		popup(Vector2(W() / 2, origin.y + cell * ROWS + 58),
			"Escapement flips - rings reverse!", Color(1.0, 0.85, 0.50))
		sfx("hit", 1.15)
	if not _has_move() and not ended:
		popup(Vector2(W() / 2, origin.y + cell * ROWS + 120),
			"No moves - reshuffling!", accent())
		_reshuffle()
	_check_end()

func _check_end() -> void:
	if state == ST_OVER or ended:
		return
	if wind >= wind_goal:
		ended = true
		if moves_left > 0:
			add_score(moves_left * 40,
				Vector2(W() / 2, origin.y + cell * ROWS + 58), accent())
		game_over(true, "The clock strikes! Mainspring wound %d/%d with %d moves to spare."
			% [wind, wind_goal, moves_left])
	elif moves_left <= 0:
		ended = true
		game_over(false, "Out of moves. The spring is wound %d of %d - set up pairs the ring rotation will carry into line for double wind."
			% [wind, wind_goal])

func tick_game(delta: float) -> void:
	var done: Array = []
	for k in fall_off.keys():
		fall_off[k] = maxf(0.0, float(fall_off[k]) - delta * cell * 9.0)
		if float(fall_off[k]) <= 0.0:
			done.append(k)
	for k2 in done:
		fall_off.erase(k2)
	if rot_t < 1.0:
		rot_t = minf(1.0, rot_t + delta / 0.45)
		if rot_t >= 1.0:
			rot_from.clear()
	if phase == "idle" or ended:
		return
	phase_t -= delta
	if phase_t > 0.0:
		return
	match phase:
		"pre_rotate":
			_rotate_rings()
			phase = "rotating"
			phase_t = 0.50
		"rotating":
			var matched := _find_matches()
			if not matched.is_empty():
				_resolve(matched, Vector2i(-1, -1), 2)
			phase = "settle"
			phase_t = 0.28
		"settle":
			_finish_move()

func hud_text() -> String:
	return "Lv %d Moves %d" % [level, moves_left]

func _draw_gear(c: Control, ctr: Vector2, r: float, colr: Color,
		teeth: int, ang: float) -> void:
	var pts := PackedVector2Array()
	var steps := teeth * 4
	for i in steps:
		var a := ang + float(i) * TAU / float(steps)
		var rr := r if i % 4 == 1 or i % 4 == 2 else r * 0.80
		pts.append(ctr + Vector2(cos(a), sin(a)) * rr)
	c.draw_polygon(pts, PackedColorArray([colr]))
	c.draw_arc(ctr, r * 0.80, 0, TAU, 36, colr.darkened(0.30), 3.0, true)
	c.draw_circle(ctr, r * 0.52, colr.lightened(0.22))
	for i in 4:
		var a2 := ang + float(i) * PI / 2.0 + 0.4
		c.draw_circle(ctr + Vector2(cos(a2), sin(a2)) * r * 0.34,
			r * 0.13, colr.darkened(0.28))
	c.draw_circle(ctr, r * 0.20, Color(0.16, 0.11, 0.06))
	c.draw_arc(ctr, r * 0.20, 0, TAU, 20, Color(0.85, 0.70, 0.42), 3.0, true)
	c.draw_circle(ctr + Vector2(-r * 0.30, -r * 0.34), r * 0.10,
		Color(1, 1, 1, 0.55))

# Small chevron showing which way a ring side will travel.
func _draw_chevron(c: Control, pos: Vector2, dirv: Vector2, colr: Color) -> void:
	var side := Vector2(-dirv.y, dirv.x)
	var pts := PackedVector2Array([pos + dirv * 13.0,
		pos - dirv * 9.0 + side * 10.0, pos - dirv * 9.0 - side * 10.0])
	c.draw_polygon(pts, PackedColorArray([colr]))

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
	# mainspring card: wind progress + moves + escapement countdown
	rrect(c, Rect2(28, 96, W() - 56, 168), 26, panel_col(),
		Color(1, 1, 1, 0.22), 2)
	_draw_gear(c, Vector2(90, 180), 38.0, accent(), 9, time_alive * 0.6)
	dtext(c, "Wind the mainspring", Vector2(W() / 2 - 58, 138), 33, ink())
	var frac := clampf(float(wind) / float(wind_goal), 0.0, 1.0)
	rrect(c, Rect2(164, 164, W() - 380, 26), 13, Color(0, 0, 0, 0.45))
	if frac > 0.0:
		rrect(c, Rect2(164, 164, (W() - 380) * frac, 26), 13, accent())
	dtext(c, "%d / %d wind" % [wind, wind_goal], Vector2(W() / 2 - 34, 222),
		29, accent2())
	dtext(c, "Moves %d" % moves_left, Vector2(W() - 118, 122), 29,
		Color(1, 0.6, 0.55) if moves_left <= 5 else ink())
	var ring_names := ["Outer", "Inner", "Core"]
	dtext(c, "%s %s" % [ring_names[next_ring],
		"CW" if _ring_dir(next_ring) > 0 else "CCW"],
		Vector2(W() - 118, 172), 27, Color(1.0, 0.85, 0.50))
	var flip_in := FLIP_EVERY - (moves_made % FLIP_EVERY)
	dtext(c, "Flip in %d" % flip_in, Vector2(W() - 118, 220), 25,
		Color(1.0, 0.75, 0.45) if flip_in == 1 else Color(1, 1, 1, 0.70))
	# the movement: brass plate, rings shaded so the gears read
	rrect(c, Rect2(origin - Vector2(14, 14),
		Vector2(cell * COLS + 28, cell * ROWS + 28)), 28,
		Color(0.17, 0.12, 0.07, 0.95), Color(0.85, 0.66, 0.34, 0.55), 3)
	var ring_cols := [Color(0.30, 0.21, 0.11), Color(0.24, 0.28, 0.24),
		Color(0.33, 0.24, 0.13), Color(0.20, 0.14, 0.08)]
	for y in ROWS:
		for x in COLS:
			var ctr := _center(Vector2i(x, y))
			var ring := _ring_of(x, y)
			var tile_rect := Rect2(origin + Vector2(x * cell + 3, y * cell + 3),
				Vector2(cell - 6, cell - 6))
			rrect(c, tile_rect, 14, ring_cols[ring],
				Color(1.0, 0.85, 0.45, 0.55) if ring == next_ring
				else Color(1, 1, 1, 0.10), 2 if ring == next_ring else 1)
			if selected == Vector2i(x, y):
				var sp := 1.0 + sin(time_alive * 7.0) * 0.05
				rrect(c, Rect2(ctr - Vector2(cell, cell) * 0.48 * sp,
					Vector2(cell, cell) * 0.96 * sp), 16,
					Color(1, 0.9, 0.4, 0.30), Color(1, 0.9, 0.4), 3)
			var t: int = grid[y][x]
			if t >= 0:
				var draw_ctr := ctr
				var key := "%d,%d" % [x, y]
				if rot_from.has(key) and rot_t < 1.0:
					var e := rot_t * rot_t * (3.0 - 2.0 * rot_t)
					draw_ctr = (rot_from[key] as Vector2).lerp(ctr, e)
				draw_ctr -= Vector2(0, float(fall_off.get(key, 0.0)))
				if draw_ctr.y < origin.y + cell * 0.30:
					continue
				# gears idle-turn with their ring, meshing opposite ways
				var ring_dir := 1.0
				if ring < 3:
					ring_dir = float(_ring_dir(ring))
				var ang := time_alive * 0.45 * ring_dir \
					+ float(x * 3 + y * 7) * 0.35
				_draw_gear(c, draw_ctr, cell * 0.40, gear_cols[t],
					int(gear_teeth[t]), ang)
	# direction chevrons on the ring that turns next
	for ring: int in [next_ring]:
		var lo := ring
		var hi := COLS - 1 - ring
		var mid := (lo + hi) / 2
		var step := _ring_dir(ring)
		var chev_col := Color(1.0, 0.85, 0.45, 0.95) if ring % 2 == 0 \
			else Color(0.55, 0.95, 0.88, 0.95)
		# top side travels right when clockwise, left when reversed
		_draw_chevron(c, _center(Vector2i(mid, lo))
			+ Vector2(0, -cell * 0.36), Vector2(float(step), 0), chev_col)
		_draw_chevron(c, _center(Vector2i(mid, hi))
			+ Vector2(0, cell * 0.36), Vector2(float(-step), 0), chev_col)
		_draw_chevron(c, _center(Vector2i(lo, mid))
			+ Vector2(-cell * 0.36, 0), Vector2(0, float(-step)), chev_col)
		_draw_chevron(c, _center(Vector2i(hi, mid))
			+ Vector2(cell * 0.36, 0), Vector2(0, float(step)), chev_col)
	# fixed centre hub pin over the middle gear
	var hub := _center(Vector2i(3, 3))
	c.draw_circle(hub, cell * 0.16, Color(0.85, 0.66, 0.34))
	c.draw_arc(hub, cell * 0.16, 0, TAU, 24, Color(0.45, 0.32, 0.14), 3.0, true)
	var hint := "Lit ring turns after your match"
	if flip_in == 1:
		hint = "Escapement flips after this move!"
	elif moves_left <= 5:
		hint = "Few moves - chase gear cascades!"
	dtext(c, hint, Vector2(W() / 2, origin.y + cell * ROWS + 186), 25,
		Color(1, 1, 1, 0.85), false)
	c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)  # Patch Pass 4 viewport

func selftest_step(i: int) -> void:
	if i % 14 != 0 or phase != "idle":
		return
	# bot: value every swap by its match AND by the matches the ring
	# rotation will line up afterwards (simulated on a copied board),
	# so it plays the moving layout like a human should
	var best_a := Vector2i(-1, -1)
	var best_b := Vector2i(-1, -1)
	var best_value := -100000
	var saved: Array = []
	for y in ROWS:
		saved.append((grid[y] as Array).duplicate())
	for pair in _legal_swaps():
		var a: Vector2i = pair[0]
		var b: Vector2i = pair[1]
		_swap_types(a, b)
		var matched := _find_matches()
		var value := 0
		if not matched.is_empty():
			for key in matched.keys():
				value += 30
				if int(matched[key]) >= 4:
					value += 45
			# clear the match without refill, rotate, count the bonus
			for key2 in matched.keys():
				var p: Vector2i = key2
				grid[p.y][p.x] = -1
			_bot_collapse()
			_bot_rotate()
			var bonus := _find_matches()
			for key3 in bonus.keys():
				value += 90
				if int(bonus[key3]) >= 4:
					value += 60
		for y2 in ROWS:
			grid[y2] = (saved[y2] as Array).duplicate()
		if not matched.is_empty() and value > best_value:
			best_value = value
			best_a = a
			best_b = b
	if best_a.x >= 0:
		press(_scene_off() + (_center(best_a)))
		press(_scene_off() + (_center(best_b)))

# Bot-only board copies: collapse/rotate without animation or score.
func _bot_collapse() -> void:
	for x in COLS:
		var write := ROWS - 1
		for y in range(ROWS - 1, -1, -1):
			if int(grid[y][x]) >= 0:
				grid[write][x] = grid[y][x]
				if write != y:
					grid[y][x] = -1
				write -= 1
		while write >= 0:
			grid[write][x] = -2   # unknown refill: never matches
			write -= 1

func _bot_rotate() -> void:
	var old: Array = []
	for y in ROWS:
		old.append((grid[y] as Array).duplicate())
	for ring: int in [next_ring]:
		var cells := _ring_cells(ring)
		var n := cells.size()
		var step := _ring_dir(ring)
		for i in n:
			var src: Vector2i = cells[i]
			var dst: Vector2i = cells[(i + step + n) % n]
			grid[dst.y][dst.x] = int(old[src.y][src.x])

# Menu motif (extracted verbatim from core draw_menu_art, "clockworkgear" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	center.y += 30
	# three meshing gears on a brass plate, curved arrows
	# showing the rings turn against each other
	var cwg_panel := Rect2(center + Vector2(-196, -152),
		Vector2(392, 304))
	rrect(c, cwg_panel, 30, Color(0.23, 0.16, 0.09))
	for cwg_sx in [-1.0, 1.0]:
		for cwg_sy in [-1.0, 1.0]:
			var cwg_screw: Vector2 = center + Vector2(
				cwg_sx * 168.0, cwg_sy * 124.0)
			c.draw_circle(cwg_screw, 11.0, Color(0.85, 0.66, 0.34))
			c.draw_line(cwg_screw + Vector2(-7, -7),
				cwg_screw + Vector2(7, 7),
				Color(0.45, 0.32, 0.14), 4.0, true)
	var cwg_gears: Array = [
		[Vector2(-58, 18), 104.0, 10, Color(0.98, 0.72, 0.25), 1.0],
		[Vector2(96, -72), 62.0, 8, Color(0.45, 0.85, 0.80), -1.0],
		[Vector2(104, 78), 52.0, 9, Color(0.95, 0.42, 0.45), -1.0],
		[Vector2(-146, -88), 36.0, 7, Color(0.62, 0.58, 0.98), -1.0]]
	for cwg_g in cwg_gears:
		var cwg_ctr: Vector2 = center + (cwg_g[0] as Vector2)
		var cwg_r: float = cwg_g[1]
		var cwg_teeth: int = cwg_g[2]
		var cwg_col: Color = cwg_g[3]
		var cwg_ang: float = time_alive * 0.55 * float(cwg_g[4])
		var cwg_pts := PackedVector2Array()
		for cwg_i in cwg_teeth * 4:
			var cwg_a: float = cwg_ang + float(cwg_i) * TAU \
				/ float(cwg_teeth * 4)
			var cwg_rr: float = cwg_r if cwg_i % 4 == 1 \
				or cwg_i % 4 == 2 else cwg_r * 0.80
			cwg_pts.append(cwg_ctr
				+ Vector2(cos(cwg_a), sin(cwg_a)) * cwg_rr)
		c.draw_polygon(cwg_pts, PackedColorArray([cwg_col]))
		c.draw_arc(cwg_ctr, cwg_r * 0.80, 0, TAU, 40,
			cwg_col.darkened(0.30), 4.0, true)
		c.draw_circle(cwg_ctr, cwg_r * 0.54,
			cwg_col.lightened(0.22))
		for cwg_i in 4:
			var cwg_ha: float = cwg_ang + float(cwg_i) * PI / 2.0 + 0.4
			c.draw_circle(cwg_ctr + Vector2(cos(cwg_ha),
				sin(cwg_ha)) * cwg_r * 0.35, cwg_r * 0.13,
				cwg_col.darkened(0.28))
		c.draw_circle(cwg_ctr, cwg_r * 0.20,
			Color(0.16, 0.11, 0.06))
		c.draw_arc(cwg_ctr, cwg_r * 0.20, 0, TAU, 24,
			Color(0.85, 0.70, 0.42), 3.0, true)
	# clock hands on the big gear
	var cwg_hub: Vector2 = center + Vector2(-58, 18)
	c.draw_line(cwg_hub, cwg_hub + Vector2(0, -58),
		Color(0.20, 0.13, 0.06), 9.0, true)
	c.draw_line(cwg_hub, cwg_hub + Vector2(42, 26),
		Color(0.20, 0.13, 0.06), 9.0, true)
	c.draw_circle(cwg_hub, 11.0, Color(0.85, 0.66, 0.34))
	# curved turn arrows around the big gear and the patina gear
	c.draw_arc(cwg_hub, 128.0, PI * 1.15, PI * 1.72, 28,
		Color(1.0, 0.85, 0.45), 8.0, true)
	var cwg_arrow: Vector2 = cwg_hub + Vector2(
		cos(PI * 1.72), sin(PI * 1.72)) * 128.0
	c.draw_polygon(PackedVector2Array([
		cwg_arrow + Vector2(20, 6), cwg_arrow + Vector2(-10, -14),
		cwg_arrow + Vector2(-6, 16)]),
		PackedColorArray([Color(1.0, 0.85, 0.45)]))
	var cwg_small: Vector2 = center + Vector2(96, -72)
	c.draw_arc(cwg_small, 82.0, PI * 0.25, PI * 0.85, 24,
		Color(0.55, 0.95, 0.88), 7.0, true)
	var cwg_arrow2: Vector2 = cwg_small + Vector2(
		cos(PI * 0.85), sin(PI * 0.85)) * 82.0
	c.draw_polygon(PackedVector2Array([
		cwg_arrow2 + Vector2(-18, 8), cwg_arrow2 + Vector2(10, -12),
		cwg_arrow2 + Vector2(8, 16)]),
		PackedColorArray([Color(0.55, 0.95, 0.88)]))
	rrect(c, cwg_panel, 30, Color(0, 0, 0, 0),
		Color(0.85, 0.66, 0.34), 8)
