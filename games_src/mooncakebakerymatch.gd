# Mooncake Bakery Match — match-3 against exact customer recipes.
# Swap neighbouring ingredient tiles to match 3+, but only the
# fillings on the current customer's order ticket count toward the
# bake: each order asks for exact amounts of three ingredients
# (say 6 lotus, 4 yolk, 3 nuts), shown as recipe chips with live
# have/need counts. Tiles still needed carry a gold dot. Matching
# anything else still scores, but the extra filling is wasted — it
# never overfills a finished ingredient and never carries over to
# the next order, so chasing the biggest match is not always the
# right bake. A golden yolk counts as two yolks. Each customer has
# a patience bar counted in moves: finish the recipe for a big
# score plus a patience tip, or they leave and the next order in
# the queue steps up. Bake the level's quota of mooncakes before
# your moves run out or three customers walk away.
extends "res://scripts/core.gd"

const COLS := 7
const ROWS := 8
const YOLK := 1

var grid: Array = []       # grid[y][x] = ingredient type, -1 empty
var golden: Array = []     # golden[y][x] = golden yolk flag
var types: int = 5
var cell: float = 82.0
var origin := Vector2.ZERO
var selected := Vector2i(-1, -1)
var moves_left: int = 26
var baked: int = 0
var quota: int = 3
var walked: int = 0        # customers who left unserved
var queue: Array = []      # order dicts, queue[0] is being baked
var have: Array = []       # have[type] = counted toward this order
var phase: String = "idle" # idle / settle
var phase_t: float = 0.0
var ended: bool = false
var fall_off: Dictionary = {}
var popup_slot: int = 0
var move_wasted: int = 0
var move_golden: int = 0
var msg: String = ""
var msg_t: float = 0.0
var ing_names := ["Lotus", "Yolk", "Nuts", "Bean", "Taro", "Sesame"]
var cake_names := ["Lotus", "Yolk", "Mixed Nut", "Red Bean",
	"Taro", "Sesame"]
var customers := ["Mei", "Jun", "Lin", "Tao", "Aisha", "Omar",
	"Priya", "Kenji", "Rosa", "Ivan", "Nia", "Felix"]
var ing_cols: Array[Color] = [
	Color(0.95, 0.55, 0.72), Color(0.99, 0.72, 0.20),
	Color(0.62, 0.42, 0.24), Color(0.82, 0.24, 0.30),
	Color(0.62, 0.45, 0.92), Color(0.94, 0.86, 0.68)]

func game_config() -> Dictionary:
	return {
		"title": "Mooncake Bakery Match",
		"subtitle": "Bake each recipe exactly.",
		"howto": "Swap neighbouring ingredient tiles to line up 3 or more of a kind. The customer at the counter wants a mooncake with an exact recipe — the ticket shows how much of each of three fillings is still needed, and tiles you still need carry a gold dot.\n\nOnly needed fillings count toward the bake. Matching anything else still scores, but the extra filling is wasted: it never overfills a finished ingredient and never carries over to the next order. A glowing golden yolk counts as two yolks.\n\nEach customer waits only so many moves, shown on the patience bar. Finish the recipe to bake the mooncake for a big score plus a tip for patience to spare. Let three customers walk away, or run out of moves before the quota is baked, and the bakery closes.",
		"hint": "Match the recipe fillings",
		"motif": "mooncake",
		"has_levels": true,
		"bg_top": Color(0.16, 0.07, 0.15), "bg_bot": Color(0.32, 0.13, 0.18),
		"accent": Color(0.91, 0.70, 0.29), "accent2": Color(0.95, 0.55, 0.71),
		"panel": Color(0.24, 0.11, 0.17, 0.95),
	}

func _layout() -> void:
	cell = minf((W() - 146.0) / COLS, (H() - 620.0) / ROWS)
	origin = Vector2((W() - cell * COLS) / 2.0, 330.0)

func _make_order() -> Dictionary:
	var pool: Array = []
	for t in types:
		pool.append(t)
	pool.shuffle()
	var recipe: Array = []
	for t in types:
		recipe.append(0)
	var bonus := mini(level - 1, 3) / 2
	recipe[int(pool[0])] = 5 + rng.randi_range(0, 1) + bonus
	recipe[int(pool[1])] = 3 + rng.randi_range(0, 1)
	recipe[int(pool[2])] = 3
	var patience := maxi(11, 13 - level)
	return {
		"customer": customers[rng.randi_range(0, customers.size() - 1)],
		"primary": int(pool[0]),
		"recipe": recipe,
		"patience": patience,
		"max_patience": patience,
	}

func reset_game() -> void:
	_layout()
	types = 5 if level < 3 else 6
	quota = 3 + mini(level - 1, 3)
	moves_left = 26 + (quota - 3) * 8
	baked = 0
	walked = 0
	selected = Vector2i(-1, -1)
	phase = "idle"
	phase_t = 0.0
	ended = false
	fall_off.clear()
	msg = ""
	msg_t = 0.0
	have.clear()
	for t in types:
		have.append(0)
	queue.clear()
	for i in 3:
		queue.append(_make_order())
	_fill_board()
	_ensure_golden()

func _rand_type_avoid(x: int, y: int) -> int:
	for tries in 24:
		var t := rng.randi_range(0, types - 1)
		if x >= 2 and int(grid[y][x - 1]) == t and int(grid[y][x - 2]) == t:
			continue
		if y >= 2 and int(grid[y - 1][x]) == t and int(grid[y - 2][x]) == t:
			continue
		return t
	return rng.randi_range(0, types - 1)

func _fill_board() -> void:
	for attempt in 80:
		grid.clear()
		golden.clear()
		for y in ROWS:
			var row: Array = []
			var grow: Array = []
			for x in COLS:
				row.append(0)
				grow.append(false)
			grid.append(row)
			golden.append(grow)
		for y in ROWS:
			for x in COLS:
				grid[y][x] = _rand_type_avoid(x, y)
		if _has_move():
			break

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

func _swap_cells(a: Vector2i, b: Vector2i) -> void:
	var t: int = grid[a.y][a.x]
	grid[a.y][a.x] = grid[b.y][b.x]
	grid[b.y][b.x] = t
	var g: bool = golden[a.y][a.x]
	golden[a.y][a.x] = golden[b.y][b.x]
	golden[b.y][b.x] = g

func _has_move() -> bool:
	for y in ROWS:
		for x in COLS:
			for d in [Vector2i(1, 0), Vector2i(0, 1)]:
				var dv: Vector2i = d
				var nx: int = x + dv.x
				var ny: int = y + dv.y
				if nx < COLS and ny < ROWS:
					_swap_cells(Vector2i(x, y), Vector2i(nx, ny))
					var ok := not _find_matches().is_empty()
					_swap_cells(Vector2i(x, y), Vector2i(nx, ny))
					if ok:
						return true
	return false

func _reshuffle() -> void:
	var tiles: Array = []
	for y in ROWS:
		for x in COLS:
			tiles.append(int(grid[y][x]))
	for attempt in 300:
		tiles.shuffle()
		var idx := 0
		for y in ROWS:
			for x in COLS:
				grid[y][x] = int(tiles[idx])
				golden[y][x] = false
				idx += 1
		if _find_matches().is_empty() and _has_move():
			_ensure_golden()
			return
	for y in ROWS:
		for x in COLS:
			grid[y][x] = _rand_type_avoid(x, y)
			golden[y][x] = false
	_ensure_golden()

# Keep one golden yolk on the board: it counts as two yolks.
func _ensure_golden() -> void:
	for y in ROWS:
		for x in COLS:
			if bool(golden[y][x]):
				return
	var yolks: Array = []
	for y in ROWS:
		for x in COLS:
			if int(grid[y][x]) == YOLK:
				yolks.append(Vector2i(x, y))
	if not yolks.is_empty():
		var p: Vector2i = yolks[rng.randi_range(0, yolks.size() - 1)]
		golden[p.y][p.x] = true
		return
	# no yolk at all: convert a tile where it makes no match
	for attempt in 40:
		var cx := rng.randi_range(0, COLS - 1)
		var cy := rng.randi_range(0, ROWS - 1)
		var old: int = grid[cy][cx]
		grid[cy][cx] = YOLK
		if _find_matches().is_empty():
			golden[cy][cx] = true
			return
		grid[cy][cx] = old

func _order() -> Dictionary:
	if queue.is_empty():
		queue.append(_make_order())
	var o: Dictionary = queue[0]
	return o

func _recipe() -> Array:
	var r: Array = _order()["recipe"]
	return r

func _remaining(t: int) -> int:
	if t < 0 or t >= types:
		return 0
	return maxi(0, int(_recipe()[t]) - int(have[t]))

func _recipe_done() -> bool:
	for t in types:
		if _remaining(t) > 0:
			return false
	return true

func _next_order() -> void:
	if not queue.is_empty():
		queue.pop_front()
	while queue.size() < 3:
		queue.append(_make_order())
	for t in types:
		have[t] = 0

func _cell_at(pos: Vector2) -> Vector2i:
	var lx := int(floor((pos.x - origin.x) / cell))
	var ly := int(floor((pos.y - origin.y) / cell))
	if lx < 0 or ly < 0 or lx >= COLS or ly >= ROWS:
		return Vector2i(-1, -1)
	return Vector2i(lx, ly)

func _center(cpos: Vector2i) -> Vector2:
	return origin + Vector2((cpos.x + 0.5) * cell, (cpos.y + 0.5) * cell)

func _say(text: String) -> void:
	msg = text
	msg_t = 2.6

# Stacked below-board popups get successive anchors 62px apart,
# clear of the order card above and the hint line below.
func _below_popup(text: String, colr: Color) -> void:
	if popup_slot > 1:
		return
	popup(Vector2(W() / 2, origin.y + cell * ROWS + 48 + popup_slot * 62),
		text, colr)
	popup_slot += 1

func press(pos: Vector2) -> void:
	pos -= _scene_off()  # Patch Pass 4 viewport
	if phase != "idle" or ended:
		return
	_layout()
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
	if phase != "idle" or ended or selected.x < 0:
		return
	var cpos := _cell_at(pos)
	if cpos.x >= 0 \
			and absi(cpos.x - selected.x) + absi(cpos.y - selected.y) == 1:
		_try_swap(selected, cpos)
		selected = Vector2i(-1, -1)

func _try_swap(a: Vector2i, b: Vector2i) -> void:
	_swap_cells(a, b)
	var matched := _find_matches()
	if matched.is_empty():
		_swap_cells(a, b)
		sfx("fail", 1.3)
		buzz(18)
		_say("No match - swap back!")
		return
	moves_left -= 1
	popup_slot = 0
	move_wasted = 0
	move_golden = 0
	sfx("select")
	_resolve(matched, b)
	if move_golden > 0:
		_below_popup("Golden yolk counts double!", accent())
	elif move_wasted >= 3:
		_below_popup("Extra filling wasted", Color(1.0, 0.72, 0.55))
	phase = "settle"
	phase_t = 0.45

# Resolve matches and cascades. Needed fillings count toward the
# recipe up to the exact amount; anything beyond that is wasted.
func _resolve(matched: Dictionary, focus: Vector2i) -> void:
	var cascade := 0
	var current := matched
	while not current.is_empty():
		cascade += 1
		var gained := 0
		var counted := 0
		for key in current.keys():
			var p: Vector2i = key
			var t: int = grid[p.y][p.x]
			if t < 0:
				continue
			gained += 15 * mini(cascade, 3)
			if int(current[key]) >= 4:
				gained += 15
			var is_golden := bool(golden[p.y][p.x])
			if is_golden:
				move_golden += 1
				gained += 80
				burst(_center(p), accent(), 20, 300.0)
			if _remaining(t) > 0:
				var take := mini(_remaining(t), 2 if is_golden else 1)
				have[t] = int(have[t]) + take
				counted += take
				gained += 10 * take
			else:
				move_wasted += 1
			burst(_center(p), ing_cols[t], 8, 220.0)
			grid[p.y][p.x] = -1
			golden[p.y][p.x] = false
		if counted > 0:
			_say("+%d filling for the recipe" % counted)
		add_score(gained, _center(focus) + Vector2(0, -36) if focus.x >= 0
			else Vector2(W() / 2, origin.y + cell * ROWS - 24))
		sfx("pop", 0.9 + cascade * 0.14)
		_collapse()
		current = _find_matches()
		focus = Vector2i(-1, -1)
	if cascade >= 2:
		_below_popup("Cascade x%d!" % cascade, accent2())
	_ensure_golden()

func _collapse() -> void:
	for x in COLS:
		var write := ROWS - 1
		var kept_types: Array = []
		var kept_golden: Array = []
		for y in range(ROWS - 1, -1, -1):
			if int(grid[y][x]) >= 0:
				kept_types.append(int(grid[y][x]))
				kept_golden.append(bool(golden[y][x]))
		for i in kept_types.size():
			grid[write][x] = int(kept_types[i])
			golden[write][x] = bool(kept_golden[i])
			write -= 1
		var spawn := 0
		while write >= 0:
			spawn += 1
			grid[write][x] = _rand_type_avoid(x, write)
			golden[write][x] = false
			fall_off["%d,%d" % [x, write]] = minf(
				float(spawn + 1), 1.6) * cell
			write -= 1

func _after_move() -> void:
	phase = "idle"
	if ended:
		return
	if _recipe_done():
		var o := _order()
		var tip := int(o["patience"]) * 15
		baked += 1
		burst(Vector2(88, 152), accent(), 30, 320.0)
		burst(Vector2(88, 152), accent2(), 18, 240.0)
		add_score(300 + tip, Vector2(W() / 2, origin.y - 44), accent())
		_below_popup("%s Mooncake baked! %d/%d" % [
			cake_names[int(o["primary"])], baked, quota], accent2())
		sfx("success")
		sfx("collect", 1.15)
		buzz(40)
		do_shake(3.0)
		_say("Served to %s - tip +%d" % [str(o["customer"]), tip])
		_next_order()
	else:
		var o2 := _order()
		o2["patience"] = int(o2["patience"]) - 1
		if int(o2["patience"]) <= 0:
			walked += 1
			_below_popup("%s walked away! %d/3" % [
				str(o2["customer"]), walked], Color(1.0, 0.55, 0.50))
			sfx("fail", 0.85)
			buzz(35)
			do_shake(4.0)
			_say("Too slow - next customer!")
			_next_order()
	if baked < quota and not _has_move():
		_below_popup("No moves - reshuffling!", accent())
		_reshuffle()
	_check_end()

func _check_end() -> void:
	if state == ST_OVER or ended:
		return
	if baked >= quota:
		ended = true
		if moves_left > 0:
			add_score(moves_left * 30,
				Vector2(W() / 2, origin.y + cell * ROWS + 48), accent())
		game_over(true, "Every order baked! %d mooncakes served with %d moves to spare and %d customer%s lost."
			% [baked, moves_left, walked, "s" if walked != 1 else ""])
	elif walked >= 3:
		ended = true
		game_over(false, "Three customers walked away hungry. You baked %d of %d mooncakes - chase the gold-dot fillings, not the biggest match."
			% [baked, quota])
	elif moves_left <= 0:
		ended = true
		game_over(false, "Out of moves. You baked %d of %d mooncakes - extra filling is wasted, so match exactly what the ticket asks for."
			% [baked, quota])

func tick_game(delta: float) -> void:
	msg_t = maxf(0.0, msg_t - delta)
	var done: Array = []
	for k in fall_off.keys():
		fall_off[k] = maxf(0.0, float(fall_off[k]) - delta * cell * 9.0)
		if float(fall_off[k]) <= 0.0:
			done.append(k)
	for k2 in done:
		fall_off.erase(k2)
	if phase == "settle" and not ended:
		phase_t -= delta
		if phase_t <= 0.0:
			_after_move()

func hud_text() -> String:
	return "Lv%d Baked %d/%d" % [level, baked, quota]

func _ellipse(c: Control, ctr: Vector2, rx: float, ry: float,
		colr: Color, rot: float = 0.0) -> void:
	var pts := PackedVector2Array()
	for i in 24:
		var a := float(i) / 24.0 * TAU
		var p := Vector2(cos(a) * rx, sin(a) * ry)
		pts.append(ctr + p.rotated(rot))
	c.draw_polygon(pts, PackedColorArray([colr]))

func _draw_mooncake(c: Control, ctr: Vector2, r: float) -> void:
	c.draw_circle(ctr, r, Color(0.78, 0.52, 0.26))
	c.draw_circle(ctr, r * 0.88, Color(0.88, 0.62, 0.32))
	c.draw_arc(ctr, r * 0.70, 0, TAU, 36, Color(0.66, 0.42, 0.20), 4.0, true)
	for i in 8:
		var a := float(i) * TAU / 8.0
		c.draw_circle(ctr + Vector2(cos(a), sin(a)) * r * 0.52,
			r * 0.13, Color(0.70, 0.45, 0.22))
	c.draw_polygon(star_points(ctr, r * 0.30, r * 0.14),
		PackedColorArray([Color(0.96, 0.76, 0.42)]))
	c.draw_circle(ctr + Vector2(-r * 0.34, -r * 0.40), r * 0.13,
		Color(1, 1, 1, 0.45))

func _draw_ing(c: Control, ctr: Vector2, r: float, t: int,
		is_golden: bool = false) -> void:
	var colr: Color = ing_cols[t]
	if is_golden:
		var glow := 0.35 + sin(time_alive * 5.0) * 0.15
		c.draw_circle(ctr, r * 1.28, Color(accent(), glow))
	match t:
		0: # lotus: pink petals around a seed pod
			for i in 5:
				var a := -PI / 2.0 + float(i) * TAU / 5.0
				_ellipse(c, ctr + Vector2(cos(a), sin(a)) * r * 0.48,
					r * 0.52, r * 0.30, colr, a)
			c.draw_circle(ctr, r * 0.34, Color(0.98, 0.82, 0.45))
			for i in 5:
				var a2 := float(i) * TAU / 5.0
				c.draw_circle(ctr + Vector2(cos(a2), sin(a2)) * r * 0.18,
					r * 0.07, Color(0.55, 0.38, 0.16))
		1: # salted yolk: glossy gold sphere
			c.draw_circle(ctr, r * 0.82, colr)
			c.draw_circle(ctr + Vector2(-r * 0.10, r * 0.14), r * 0.58,
				colr.darkened(0.12))
			c.draw_circle(ctr + Vector2(-r * 0.30, -r * 0.34), r * 0.24,
				Color(1, 1, 1, 0.75))
			if is_golden:
				c.draw_arc(ctr, r * 1.02, 0, TAU, 36, accent(), 4.0, true)
				c.draw_polygon(star_points(
					ctr + Vector2(r * 0.72, -r * 0.72), r * 0.34, r * 0.15),
					PackedColorArray([Color(1.0, 0.92, 0.55)]))
		2: # mixed nuts: two oval nuts with a groove
			_ellipse(c, ctr + Vector2(-r * 0.34, r * 0.10),
				r * 0.46, r * 0.66, colr, 0.35)
			_ellipse(c, ctr + Vector2(r * 0.36, -r * 0.08),
				r * 0.46, r * 0.66, colr.lightened(0.18), -0.30)
			c.draw_line(ctr + Vector2(r * 0.22, -r * 0.62),
				ctr + Vector2(r * 0.50, r * 0.42),
				Color(0.40, 0.26, 0.14), 4.0, true)
			c.draw_circle(ctr + Vector2(-r * 0.48, -r * 0.30), r * 0.12,
				Color(1, 1, 1, 0.5))
		3: # red bean: kidney shape with a cream eye
			_ellipse(c, ctr, r * 0.88, r * 0.62, colr, -0.45)
			_ellipse(c, ctr + Vector2(-r * 0.10, -r * 0.10),
				r * 0.55, r * 0.34, colr.lightened(0.22), -0.45)
			c.draw_arc(ctr + Vector2(r * 0.10, r * 0.05), r * 0.34,
				PI * 0.15, PI * 0.95, 16, Color(0.97, 0.88, 0.72), 5.0, true)
		4: # taro: purple teardrop with pale flecks
			var pts := PackedVector2Array()
			for i in 24:
				var a := float(i) / 24.0 * TAU
				var rr := r * (0.78 + 0.30 * maxf(0.0, -sin(a)))
				pts.append(ctr + Vector2(cos(a) * rr * 0.78, sin(a) * rr))
			c.draw_polygon(pts, PackedColorArray([colr]))
			_ellipse(c, ctr + Vector2(0, r * 0.28), r * 0.42, r * 0.34,
				colr.lightened(0.30))
			var fleck_x: Array[float] = [-0.30, 0.22, -0.12, 0.34]
			var fleck_y: Array[float] = [-0.05, 0.18, 0.48, 0.52]
			for i in 4:
				var fp := ctr + Vector2(fleck_x[i] * r, fleck_y[i] * r)
				c.draw_circle(fp, r * 0.08, Color(0.92, 0.85, 1.0, 0.85))
		_: # sesame: cream oval scattered with seeds
			_ellipse(c, ctr, r * 0.72, r * 0.88, colr, 0.25)
			var seed_x: Array[float] = [-0.32, 0.05, 0.36, -0.18,
				0.24, -0.40, 0.02]
			var seed_y: Array[float] = [-0.42, -0.30, -0.18, 0.08,
				0.22, 0.38, 0.52]
			for i in 7:
				var sp := ctr + Vector2(seed_x[i] * r, seed_y[i] * r)
				_ellipse(c, sp, r * 0.13, r * 0.07,
					Color(0.45, 0.34, 0.20), float(i) * 0.7)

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
	var o := _order()
	var recipe := _recipe()
	# order card: mooncake, ticket title, recipe chips, patience
	rrect(c, Rect2(28, 96, W() - 56, 212), 26, panel_col(),
		Color(1, 1, 1, 0.22), 2)
	_draw_mooncake(c, Vector2(88, 152), 40.0)
	dtext(c, "Baked %d/%d" % [baked, quota], Vector2(90, 218), 21,
		accent2())
	dtext(c, "Left %d/3" % walked, Vector2(90, 252), 22,
		Color(1.0, 0.55, 0.50) if walked > 0 else Color(1, 1, 1, 0.85))
	dtext(c, "%s Mooncake" % cake_names[int(o["primary"])],
		Vector2(378, 128), 28, ink())
	dtext(c, "Moves %d" % moves_left, Vector2(W() - 98, 128), 24,
		Color(1, 0.6, 0.55) if moves_left <= 5 else ink())
	dtext(c, "for %s" % str(o["customer"]), Vector2(378, 160), 25,
		Color(1, 1, 1, 0.92), false)
	# recipe chips: only the three fillings on the ticket
	var chip_types: Array = []
	for t in types:
		if int(recipe[t]) > 0:
			chip_types.append(t)
	for i in chip_types.size():
		var t: int = chip_types[i]
		var chip := Rect2(150 + i * 180, 182, 168, 66)
		var done := _remaining(t) <= 0
		rrect(c, chip, 18, Color(0, 0, 0, 0.38),
			Color(0.45, 0.95, 0.55) if done else accent(),
			3 if done else 2)
		_draw_ing(c, chip.position + Vector2(36, 33), 25.0, t,
			t == YOLK)
		dtext(c, ing_names[t], chip.position + Vector2(100, 20), 24,
			Color(1, 1, 1, 0.92))
		dtext(c, "%d / %d" % [mini(int(have[t]), int(recipe[t])),
			int(recipe[t])], chip.position + Vector2(100, 47), 25,
			Color(0.45, 0.95, 0.55) if done else accent())
		if done:
			var tick := chip.position + Vector2(154, 14)
			c.draw_line(tick + Vector2(-8, 0), tick + Vector2(-2, 7),
				Color(0.45, 0.95, 0.55), 5.0, true)
			c.draw_line(tick + Vector2(-2, 7), tick + Vector2(9, -8),
				Color(0.45, 0.95, 0.55), 5.0, true)
	# patience bar + the orders queueing behind this one
	dtext(c, "Patience", Vector2(88, 284), 23, Color(1, 1, 1, 0.95))
	var pfrac := clampf(float(int(o["patience"]))
		/ float(maxi(1, int(o["max_patience"]))), 0.0, 1.0)
	rrect(c, Rect2(150, 273, 260, 22), 11, Color(0, 0, 0, 0.45))
	if pfrac > 0.0:
		var pcol := Color(0.45, 0.95, 0.55)
		if int(o["patience"]) <= 2:
			pcol = Color(1.0, 0.45, 0.40)
		elif int(o["patience"]) <= 4:
			pcol = Color(1.0, 0.78, 0.40)
		rrect(c, Rect2(150, 273, 260.0 * pfrac, 22), 11, pcol)
	var next_text := ""
	for qi in range(1, mini(3, queue.size())):
		var qo: Dictionary = queue[qi]
		if next_text != "":
			next_text += ", "
		next_text += ing_names[int(qo["primary"])]
	dtext(c, "Next: %s" % next_text, Vector2(556, 284), 21,
		Color(1, 1, 1, 0.92), false)
	# the board: bakery tray of ingredient tiles
	rrect(c, Rect2(origin - Vector2(14, 14),
		Vector2(cell * COLS + 28, cell * ROWS + 28)), 28,
		Color(0.20, 0.10, 0.14, 0.95), Color(0.91, 0.70, 0.29, 0.55), 3)
	for y in ROWS:
		for x in COLS:
			var ctr := _center(Vector2i(x, y))
			var tile_rect := Rect2(origin + Vector2(x * cell + 3, y * cell + 3),
				Vector2(cell - 6, cell - 6))
			var t: int = grid[y][x]
			var tile_col := Color(0.30, 0.17, 0.22) if (x + y) % 2 == 0 \
				else Color(0.26, 0.14, 0.19)
			if t >= 0:
				tile_col = ing_cols[t].darkened(0.55)
			rrect(c, tile_rect, 14, tile_col, Color(1, 1, 1, 0.08), 1)
			if selected == Vector2i(x, y):
				var sp := 1.0 + sin(time_alive * 7.0) * 0.05
				rrect(c, Rect2(ctr - Vector2(cell, cell) * 0.48 * sp,
					Vector2(cell, cell) * 0.96 * sp), 16,
					Color(1, 0.9, 0.4, 0.30), Color(1, 0.9, 0.4), 3)
			if t >= 0:
				var draw_ctr := ctr - Vector2(0,
					float(fall_off.get("%d,%d" % [x, y], 0.0)))
				if draw_ctr.y >= origin.y + cell * 0.30:
					_draw_ing(c, draw_ctr, cell * 0.34, t,
						bool(golden[y][x]))
					if _remaining(t) > 0:
						# gold dot: this filling is still needed
						c.draw_circle(draw_ctr + Vector2(
							cell * 0.34, -cell * 0.34), 7.0, accent())
						c.draw_arc(draw_ctr + Vector2(
							cell * 0.34, -cell * 0.34), 7.0, 0, TAU, 20,
							Color(0.35, 0.22, 0.08), 2.0, true)
	var line := msg if msg_t > 0.0 else "Gold dot = still needed"
	if msg_t <= 0.0 and int(o["patience"]) <= 2:
		line = "Customer is losing patience!"
	elif msg_t <= 0.0 and moves_left <= 5:
		line = "Few moves - bake exactly!"
	dtext(c, line, Vector2(W() / 2, origin.y + cell * ROWS + 154), 27,
		Color(1, 1, 1, 0.90), false)
	c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)  # Patch Pass 4 viewport

func selftest_step(i: int) -> void:
	if i % 22 != 0 or phase != "idle" or ended:
		return
	# bot: value swaps by fillings the ticket still needs (golden
	# yolks double), penalise wasted extras, so it bakes the recipe
	# instead of chasing the biggest match like a careful baker
	var best_a := Vector2i(-1, -1)
	var best_b := Vector2i(-1, -1)
	var best_value := -100000
	for y in ROWS:
		for x in COLS:
			for d in [Vector2i(1, 0), Vector2i(0, 1)]:
				var dv: Vector2i = d
				var nx: int = x + dv.x
				var ny: int = y + dv.y
				if nx >= COLS or ny >= ROWS:
					continue
				var a := Vector2i(x, y)
				var b := Vector2i(nx, ny)
				_swap_cells(a, b)
				var matched := _find_matches()
				var value := 0
				if not matched.is_empty():
					var counted: Array = []
					for t in types:
						counted.append(0)
					for key in matched.keys():
						var p: Vector2i = key
						var t: int = grid[p.y][p.x]
						value += 12
						if int(matched[key]) >= 4:
							value += 40
						if bool(golden[p.y][p.x]):
							value += 90
						if t >= 0 and int(counted[t]) < _remaining(t):
							counted[t] = int(counted[t]) \
								+ (2 if bool(golden[p.y][p.x]) else 1)
							value += 60
						else:
							value -= 8
				_swap_cells(a, b)
				if not matched.is_empty() and value > best_value:
					best_value = value
					best_a = a
					best_b = b
	if best_a.x >= 0:
		selected = Vector2i(-1, -1)
		press(_scene_off() + (_center(best_a)))
		press(_scene_off() + (_center(best_b)))

# Menu motif (extracted verbatim from core draw_menu_art, "mooncake" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	center.y += 26
	# night bakery: order ticket, moon window, lantern,
	# big mooncake on the counter, ingredient bowls
	var mcb_panel := Rect2(center + Vector2(-196, -152),
		Vector2(392, 304))
	rrect(c, mcb_panel, 30, Color(0.23, 0.10, 0.20))
	for mcb_i in 14:
		var mcb_sx: float = center.x - 178.0 \
			+ fmod(float(mcb_i * 71), 356.0)
		var mcb_sy: float = center.y - 140.0 \
			+ fmod(float(mcb_i * 43), 120.0)
		c.draw_circle(Vector2(mcb_sx, mcb_sy), 2.6,
			Color(1, 1, 1, 0.55))
	# round window with a crescent moon
	var mcb_win := center + Vector2(122, -90)
	c.draw_circle(mcb_win, 54, Color(0.10, 0.14, 0.30))
	c.draw_arc(mcb_win, 54, 0, TAU, 40,
		Color(0.55, 0.36, 0.20), 8.0, true)
	c.draw_line(mcb_win + Vector2(-54, 0),
		mcb_win + Vector2(54, 0), Color(0.55, 0.36, 0.20), 5.0, true)
	c.draw_line(mcb_win + Vector2(0, -54),
		mcb_win + Vector2(0, 54), Color(0.55, 0.36, 0.20), 5.0, true)
	c.draw_circle(mcb_win + Vector2(-12, -8), 27,
		Color(0.98, 0.90, 0.66))
	c.draw_circle(mcb_win + Vector2(2, -16), 23,
		Color(0.10, 0.14, 0.30))
	c.draw_circle(mcb_win + Vector2(28, 22), 3.5,
		Color(1, 1, 1, 0.9))
	c.draw_circle(mcb_win + Vector2(-34, 30), 3.0,
		Color(1, 1, 1, 0.8))
	# hanging lantern, swaying gently
	var mcb_sway: float = sin(time_alive * 1.8) * 5.0
	var mcb_lant := center + Vector2(-164 + mcb_sway, -78)
	c.draw_line(center + Vector2(-164, -152),
		mcb_lant + Vector2(0, -34), Color(0.85, 0.70, 0.45), 3.5, true)
	rrect(c, Rect2(mcb_lant + Vector2(-27, -34), Vector2(54, 68)),
		24, accent2())
	for mcb_i2 in 3:
		var mcb_rx: float = mcb_lant.x - 16.0 \
			+ float(mcb_i2) * 16.0
		c.draw_line(Vector2(mcb_rx, mcb_lant.y - 30),
			Vector2(mcb_rx, mcb_lant.y + 30),
			Color(0.72, 0.32, 0.48, 0.8), 3.5, true)
	rrect(c, Rect2(mcb_lant + Vector2(-18, -42), Vector2(36, 10)),
		5, accent())
	rrect(c, Rect2(mcb_lant + Vector2(-18, 32), Vector2(36, 10)),
		5, accent())
	c.draw_line(mcb_lant + Vector2(0, 42),
		mcb_lant + Vector2(0, 66), accent(), 4.0, true)
	c.draw_circle(mcb_lant + Vector2(0, 70), 5, accent())
	# steam curls behind the ticket
	for mcb_i5 in 3:
		var mcb_stx: float = (center.x - 66.0) - 34.0 \
			+ float(mcb_i5) * 34.0
		var mcb_wob: float = sin(time_alive * 2.4 \
			+ float(mcb_i5 * 2)) * 6.0
		c.draw_arc(Vector2(mcb_stx + mcb_wob, (center.y + 18.0) - 66),
			11.0, PI * 0.9, PI * 1.9, 14,
			Color(1, 1, 1, 0.65), 5.0, true)
	# order ticket with the exact recipe
	var mcb_ticket := Rect2(center + Vector2(-128, -140),
		Vector2(158, 112))
	rrect(c, mcb_ticket, 12, Color(0.97, 0.92, 0.80),
		Color(0.72, 0.55, 0.34), 3)
	c.draw_circle(mcb_ticket.position + Vector2(79, 4), 7,
		Color(0.82, 0.24, 0.30))
	dtext(c, "ORDER", mcb_ticket.position + Vector2(79, 24), 21,
		Color(0.45, 0.28, 0.16))
	var mcb_dots: Array[Color] = [accent2(), accent(),
		Color(0.62, 0.42, 0.24)]
	var mcb_need: Array[String] = ["6", "4", "3"]
	for mcb_i3 in 3:
		var mcb_row_y: float = mcb_ticket.position.y + 50.0 \
			+ float(mcb_i3) * 24.0
		c.draw_circle(Vector2(mcb_ticket.position.x + 24,
			mcb_row_y), 9, mcb_dots[mcb_i3])
		rrect(c, Rect2(mcb_ticket.position.x + 42,
			mcb_row_y - 5, 62, 10), 5,
			Color(0.78, 0.68, 0.52))
		dtext(c, mcb_need[mcb_i3],
			Vector2(mcb_ticket.position.x + 122, mcb_row_y),
			21, Color(0.45, 0.28, 0.16))
		if mcb_i3 < 2:
			var mcb_tick := Vector2(
				mcb_ticket.position.x + 142, mcb_row_y)
			c.draw_line(mcb_tick + Vector2(-6, 0),
				mcb_tick + Vector2(-1, 6),
				Color(0.30, 0.72, 0.38), 4.0, true)
			c.draw_line(mcb_tick + Vector2(-1, 6),
				mcb_tick + Vector2(8, -7),
				Color(0.30, 0.72, 0.38), 4.0, true)
	# counter along the bottom
	rrect(c, Rect2(center + Vector2(-196, 96), Vector2(392, 56)),
		24, Color(0.42, 0.26, 0.16))
	c.draw_line(center + Vector2(-188, 96),
		center + Vector2(188, 96), Color(0.62, 0.42, 0.24), 6.0, true)
	# big mooncake on a plate, steam curling up
	var mcb_cake := center + Vector2(-66, 18)
	var mcb_plate := PackedVector2Array()
	for mcb_i4 in 36:
		var mcb_a: float = float(mcb_i4) / 36.0 * TAU
		mcb_plate.append(mcb_cake + Vector2(cos(mcb_a) * 92.0,
			66.0 + sin(mcb_a) * 18.0))
	c.draw_polygon(mcb_plate,
		PackedColorArray([Color(0.88, 0.84, 0.78)]))
	c.draw_circle(mcb_cake, 70, Color(0.78, 0.52, 0.26))
	c.draw_circle(mcb_cake, 62, Color(0.88, 0.62, 0.32))
	c.draw_arc(mcb_cake, 48, 0, TAU, 40,
		Color(0.66, 0.42, 0.20), 5.0, true)
	for mcb_i6 in 8:
		var mcb_a2: float = float(mcb_i6) * TAU / 8.0
		c.draw_circle(mcb_cake + Vector2(cos(mcb_a2),
			sin(mcb_a2)) * 36.0, 9, Color(0.70, 0.45, 0.22))
	c.draw_circle(mcb_cake, 17, Color(0.96, 0.76, 0.42))
	c.draw_circle(mcb_cake + Vector2(-24, -30), 9,
		Color(1, 1, 1, 0.45))
	# smaller cakes waiting on the right
	var mcb_small := center + Vector2(84, 52)
	c.draw_circle(mcb_small, 44, Color(0.78, 0.52, 0.26))
	c.draw_circle(mcb_small, 38, Color(0.88, 0.62, 0.32))
	c.draw_arc(mcb_small, 27, 0, TAU, 32,
		Color(0.66, 0.42, 0.20), 4.0, true)
	for mcb_i7 in 6:
		var mcb_a3: float = float(mcb_i7) * TAU / 6.0
		c.draw_circle(mcb_small + Vector2(cos(mcb_a3),
			sin(mcb_a3)) * 19.0, 6, Color(0.70, 0.45, 0.22))
	c.draw_circle(mcb_small, 10, Color(0.96, 0.76, 0.42))
	var mcb_mini := center + Vector2(148, 78)
	c.draw_circle(mcb_mini, 30, Color(0.74, 0.48, 0.24))
	c.draw_circle(mcb_mini, 25, Color(0.84, 0.58, 0.30))
	c.draw_arc(mcb_mini, 16, 0, TAU, 28,
		Color(0.62, 0.40, 0.20), 3.5, true)
	c.draw_circle(mcb_mini, 7, Color(0.96, 0.76, 0.42))
	# ingredient bowls along the counter front
	var mcb_bowl_x: Array[float] = [-150.0, -66.0, 18.0]
	for mcb_i8 in 3:
		var mcb_bowl := center + Vector2(mcb_bowl_x[mcb_i8], 122)
		var mcb_bpts := PackedVector2Array()
		for mcb_i9 in 17:
			var mcb_a4: float = PI * float(mcb_i9) / 16.0
			mcb_bpts.append(mcb_bowl + Vector2(
				cos(mcb_a4) * 36.0, sin(mcb_a4) * 24.0))
		mcb_bpts.append(mcb_bowl + Vector2(-36, 0))
		c.draw_polygon(mcb_bpts,
			PackedColorArray([Color(0.30, 0.42, 0.52)]))
		var mcb_spts := PackedVector2Array()
		for mcb_i10 in 36:
			var mcb_a5: float = float(mcb_i10) / 36.0 * TAU
			mcb_spts.append(mcb_bowl + Vector2(
				cos(mcb_a5) * 36.0, sin(mcb_a5) * 9.0))
		c.draw_polygon(mcb_spts,
			PackedColorArray([mcb_dots[mcb_i8].darkened(0.15)]))
		for mcb_i11 in 3:
			c.draw_circle(mcb_bowl + Vector2(
				-16.0 + float(mcb_i11) * 16.0, -6), 8,
				mcb_dots[mcb_i8])
	rrect(c, mcb_panel, 30, Color(0, 0, 0, 0),
		Color(0.55, 0.36, 0.20), 8)
