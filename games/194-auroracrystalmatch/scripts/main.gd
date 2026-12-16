# Aurora Crystal Match — match-3 under a living aurora.
# Twist: an aurora ribbon drifts across one row of the board and,
# after every successful swap, recolours exactly one tile. The
# ribbon row, the target tile and the incoming colour are all
# previewed before you move — a pulsing ring and a ghost crystal
# show what will change — so the recolour is a tool you plan
# around: set up a pair beside the target and the aurora completes
# your match for double charge, or move the target tile away if
# the new colour would ruin your line. Fill the crystal quota
# before your moves run out.
extends "res://scripts/core.gd"

const COLS := 7
const ROWS := 8

var grid: Array = []        # grid[y][x] = crystal type, -1 empty
var types: int = 5
var cell: float = 80.0
var origin := Vector2.ZERO
var selected := Vector2i(-1, -1)
var moves_left: int = 26
var charged: int = 0        # crystals collected toward the quota
var quota: int = 96
var aurora_matches: int = 0
var phase: String = "idle"  # idle / settle / aurora
var phase_t: float = 0.0
var ended: bool = false
var fall_off: Dictionary = {}
var popup_slot: int = 0
var msg: String = ""
var msg_t: float = 0.0
var ribbon_row: int = 3     # row the aurora ribbon is crossing
var ribbon_dir: int = 1     # drift direction of the ribbon
var target := Vector2i(3, 3)  # tile the ribbon will recolour
var incoming: int = 0       # colour it will become
var ribbon_flash: float = 0.0
var stars: Array = []

var gem_names := ["Teal", "Violet", "Rose", "Amber", "Mint", "Sky"]
var gem_cols: Array[Color] = [
	Color(0.16, 0.85, 0.78), Color(0.62, 0.42, 0.98),
	Color(0.98, 0.42, 0.62), Color(1.0, 0.72, 0.22),
	Color(0.42, 0.95, 0.55), Color(0.36, 0.66, 1.0)]

func game_config() -> Dictionary:
	return {
		"title": "Aurora Crystal Match",
		"subtitle": "Plan around the aurora.",
		"howto": "Swap neighbouring crystals to line up 3 or more of a kind and charge the aurora meter. Fill the crystal quota before your moves run out.\n\nAfter every swap, the aurora ribbon drifting across the board recolours one tile. It is never a surprise: the glowing ribbon marks its row, a pulsing ring marks the exact tile, and a ghost crystal shows the colour it will become.\n\nPlan around it. Park two matching crystals beside the ringed tile and the aurora completes the match for you — aurora-made matches charge double. Or swap the ringed tile away if the new colour would break your line. The ribbon drifts to a neighbouring row after each move.",
		"hint": "Ring tile recolours next!",
		"motif": "auroracrystal", "has_levels": true,
		"bg_top": Color(0.03, 0.05, 0.18), "bg_bot": Color(0.10, 0.06, 0.28),
		"accent": Color(0.30, 0.95, 0.80), "accent2": Color(0.72, 0.50, 1.0),
		"ink": Color(1, 1, 1),
		"panel": Color(0.07, 0.09, 0.26, 0.94), }

func _layout() -> void:
	cell = minf((W() - 146.0) / COLS, 78.0)
	origin = Vector2((W() - cell * COLS) / 2.0, 344.0)

func reset_game() -> void:
	_layout()
	types = 5 if level < 4 else 6
	quota = 96 + mini(level - 1, 6) * 8
	moves_left = 26 + mini(level - 1, 6) * 2
	charged = 0
	aurora_matches = 0
	selected = Vector2i(-1, -1)
	phase = "idle"
	phase_t = 0.0
	ended = false
	fall_off.clear()
	msg = ""
	msg_t = 0.0
	ribbon_flash = 0.0
	ribbon_row = rng.randi_range(1, ROWS - 2)
	ribbon_dir = 1 if rng.randf() < 0.5 else -1
	stars.clear()
	var sr := RandomNumberGenerator.new()
	sr.seed = 194000 + level * 104729
	for i in 70:
		stars.append({"x": sr.randf(), "y": sr.randf() * 0.30,
			"r": sr.randf_range(1.2, 3.2), "p": sr.randf() * TAU})
	_fill_board()
	_pick_target(true)

func _rand_type_avoid(x: int, y: int) -> int:
	for tries in 24:
		var t: int = rng.randi_range(0, types - 1)
		if x >= 2 and int(grid[y][x - 1]) == t \
				and int(grid[y][x - 2]) == t:
			continue
		if y >= 2 and int(grid[y - 1][x]) == t \
				and int(grid[y - 2][x]) == t:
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
			return

func _find_matches() -> Dictionary:
	var matched := {}
	for y in ROWS:
		var run: int = 1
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
		var run2: int = 1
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

func _has_move() -> bool:
	for y in ROWS:
		for x in COLS:
			for d in [Vector2i(1, 0), Vector2i(0, 1)]:
				var dv: Vector2i = d
				var nx: int = x + dv.x
				var ny: int = y + dv.y
				if nx < COLS and ny < ROWS:
					_swap_cells(Vector2i(x, y), Vector2i(nx, ny))
					var ok: bool = not _find_matches().is_empty()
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
		var idx: int = 0
		for y in ROWS:
			for x in COLS:
				grid[y][x] = int(tiles[idx])
				idx += 1
		if _find_matches().is_empty() and _has_move():
			return
	_fill_board()

# Choose the next tile the ribbon will recolour. The target is on
# the ribbon row; the incoming colour differs from the tile's
# current colour and often matches a neighbour pair, so a planned
# aurora match is genuinely on offer if the player spots it.
func _pick_target(first: bool = false) -> void:
	if not first:
		ribbon_row += ribbon_dir
		if ribbon_row >= ROWS - 1:
			ribbon_row = ROWS - 2
			ribbon_dir = -1
		elif ribbon_row <= 0:
			ribbon_row = 1
			ribbon_dir = 1
	var tx: int = rng.randi_range(0, COLS - 1)
	target = Vector2i(tx, ribbon_row)
	var cur: int = int(grid[target.y][target.x])
	incoming = rng.randi_range(0, types - 1)
	# bias: half the time offer the colour of a horizontal neighbour
	# pair beside the target, so planning can complete a match
	if rng.randf() < 0.55:
		var options: Array = []
		if tx >= 2 and int(grid[ribbon_row][tx - 1]) \
				== int(grid[ribbon_row][tx - 2]):
			options.append(int(grid[ribbon_row][tx - 1]))
		if tx <= COLS - 3 and int(grid[ribbon_row][tx + 1]) \
				== int(grid[ribbon_row][tx + 2]):
			options.append(int(grid[ribbon_row][tx + 1]))
		if ribbon_row >= 2 and int(grid[ribbon_row - 1][tx]) \
				== int(grid[ribbon_row - 2][tx]):
			options.append(int(grid[ribbon_row - 1][tx]))
		if ribbon_row <= ROWS - 3 and int(grid[ribbon_row + 1][tx]) \
				== int(grid[ribbon_row + 2][tx]):
			options.append(int(grid[ribbon_row + 1][tx]))
		if not options.is_empty():
			incoming = int(options[rng.randi_range(0, options.size() - 1)])
	if incoming == cur:
		incoming = (incoming + 1 + rng.randi_range(0, types - 2)) % types

func _cell_at(pos: Vector2) -> Vector2i:
	var lx: int = int(floor((pos.x - origin.x) / cell))
	var ly: int = int(floor((pos.y - origin.y) / cell))
	if lx < 0 or ly < 0 or lx >= COLS or ly >= ROWS:
		return Vector2i(-1, -1)
	return Vector2i(lx, ly)

func _center(cpos: Vector2i) -> Vector2:
	return origin + Vector2((cpos.x + 0.5) * cell, (cpos.y + 0.5) * cell)

func _say(text: String) -> void:
	msg = text
	msg_t = 2.6

# Stacked below-board popups, anchors 62px apart, clear of the
# board above and the hint pill at the very bottom.
func _below_popup(text: String, colr: Color) -> void:
	if popup_slot > 1:
		return
	popup(Vector2(W() / 2, origin.y + cell * ROWS + 52
		+ popup_slot * 62), text, colr)
	popup_slot += 1

func press(pos: Vector2) -> void:
	pos -= _scene_off()  # Patch Pass 4 viewport
	if phase != "idle" or ended:
		return
	_layout()
	var cpos: Vector2i = _cell_at(pos)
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
	var cpos: Vector2i = _cell_at(pos)
	if cpos.x >= 0 \
			and absi(cpos.x - selected.x) \
			+ absi(cpos.y - selected.y) == 1:
		_try_swap(selected, cpos)
		selected = Vector2i(-1, -1)

func _try_swap(a: Vector2i, b: Vector2i) -> void:
	_swap_cells(a, b)
	var matched: Dictionary = _find_matches()
	if matched.is_empty():
		_swap_cells(a, b)
		sfx("fail", 1.3)
		buzz(18)
		_say("No match - swap back!")
		return
	moves_left -= 1
	popup_slot = 0
	sfx("select")
	_resolve(matched, b, false)
	phase = "settle"
	phase_t = 0.45

# Resolve matches and cascades. Aurora-made matches (from the
# ribbon recolour) charge the quota double.
func _resolve(matched: Dictionary, focus: Vector2i,
		from_aurora: bool) -> void:
	var cascade: int = 0
	var current: Dictionary = matched
	while not current.is_empty():
		cascade += 1
		var gained: int = 0
		var tiles: int = 0
		for key in current.keys():
			var p: Vector2i = key
			var t: int = grid[p.y][p.x]
			if t < 0:
				continue
			tiles += 1
			gained += 15 * mini(cascade, 3)
			if int(current[key]) >= 4:
				gained += 20
			if from_aurora and cascade == 1:
				gained += 25
			burst(_center(p), gem_cols[t], 8, 220.0)
			grid[p.y][p.x] = -1
		var charge: int = tiles * (2 if (from_aurora and cascade == 1)
			else 1)
		charged += charge
		if from_aurora and cascade == 1 and tiles > 0:
			aurora_matches += 1
			_below_popup("Aurora match! Charge x2", accent())
			sfx("success", 1.2)
			buzz(35)
		add_score(gained, _center(focus) + Vector2(0, -36)
			if focus.x >= 0
			else Vector2(W() / 2, origin.y + cell * ROWS - 24),
			accent() if from_aurora else Color(1, 0.9, 0.4))
		sfx("pop", 0.9 + cascade * 0.14)
		_collapse()
		current = _find_matches()
		focus = Vector2i(-1, -1)
	if cascade >= 2:
		_below_popup("Cascade x%d!" % cascade, accent2())

func _collapse() -> void:
	for x in COLS:
		var write: int = ROWS - 1
		var kept: Array = []
		for y in range(ROWS - 1, -1, -1):
			if int(grid[y][x]) >= 0:
				kept.append(int(grid[y][x]))
		for i in kept.size():
			grid[write][x] = int(kept[i])
			write -= 1
		var spawn: int = 0
		while write >= 0:
			spawn += 1
			grid[write][x] = _rand_type_avoid(x, write)
			fall_off["%d,%d" % [x, write]] = minf(
				float(spawn + 1), 1.6) * cell
			write -= 1

# After the swap settles, the ribbon sweeps its row and recolours
# the previewed tile, then any match that creates resolves.
func _after_swap() -> void:
	if ended:
		return
	if charged >= quota:
		_check_end()
		return
	phase = "aurora"
	phase_t = 0.55
	ribbon_flash = 1.0
	sfx("collect", 0.8)

func _apply_aurora() -> void:
	var old: int = int(grid[target.y][target.x])
	grid[target.y][target.x] = incoming
	burst(_center(target), gem_cols[incoming], 24, 300.0)
	burst(_center(target), accent(), 14, 220.0)
	_say("Aurora: %s turned %s" % [gem_names[old], gem_names[incoming]])
	var matched: Dictionary = _find_matches()
	if not matched.is_empty():
		_resolve(matched, target, true)
	phase = "settle2"
	phase_t = 0.42

func _after_aurora() -> void:
	phase = "idle"
	if ended:
		return
	if charged < quota and not _has_move():
		_below_popup("No moves - reshuffling!", accent())
		_reshuffle()
	_pick_target()
	_check_end()

func _check_end() -> void:
	if state == ST_OVER or ended:
		return
	if charged >= quota:
		ended = true
		if moves_left > 0:
			add_score(moves_left * 30,
				Vector2(W() / 2, origin.y + cell * ROWS + 52),
				accent())
		game_over(true, "Aurora charged! %d crystals with %d moves to spare and %d aurora matches."
			% [charged, moves_left, aurora_matches])
	elif moves_left <= 0:
		ended = true
		game_over(false, "The aurora faded at %d/%d crystals. Park matching pairs beside the ringed tile and let the ribbon finish the match."
			% [charged, quota])

func tick_game(delta: float) -> void:
	msg_t = maxf(0.0, msg_t - delta)
	ribbon_flash = maxf(0.0, ribbon_flash - delta * 1.6)
	var done: Array = []
	for k in fall_off.keys():
		fall_off[k] = maxf(0.0, float(fall_off[k]) - delta * cell * 9.0)
		if float(fall_off[k]) <= 0.0:
			done.append(k)
	for k2 in done:
		fall_off.erase(k2)
	if ended:
		return
	if phase == "settle":
		phase_t -= delta
		if phase_t <= 0.0:
			_after_swap()
	elif phase == "aurora":
		phase_t -= delta
		if phase_t <= 0.0:
			_apply_aurora()
	elif phase == "settle2":
		phase_t -= delta
		if phase_t <= 0.0:
			_after_aurora()

func hud_text() -> String:
	return "Lv%d %d/%d Mv%d" % [level, charged, quota, moves_left]

# ---------------------------------------------------------------- drawing
func _ellipse(c: Control, ctr: Vector2, rx: float, ry: float,
		colr: Color, rot: float = 0.0) -> void:
	var pts := PackedVector2Array()
	for i in 24:
		var a: float = float(i) / 24.0 * TAU
		var p: Vector2 = Vector2(cos(a) * rx, sin(a) * ry)
		pts.append(ctr + p.rotated(rot))
	c.draw_polygon(pts, PackedColorArray([colr]))

func _draw_gem(c: Control, ctr: Vector2, r: float, t: int,
		alpha: float = 1.0) -> void:
	var colr: Color = gem_cols[t]
	colr.a = alpha
	var dark: Color = colr.darkened(0.35)
	dark.a = alpha
	var light: Color = colr.lightened(0.35)
	light.a = alpha
	match t:
		0: # teal diamond
			c.draw_polygon(PackedVector2Array([
				ctr + Vector2(0, -r), ctr + Vector2(r * 0.78, 0),
				ctr + Vector2(0, r), ctr + Vector2(-r * 0.78, 0)]),
				PackedColorArray([colr]))
			c.draw_polygon(PackedVector2Array([
				ctr + Vector2(0, -r), ctr + Vector2(r * 0.78, 0),
				ctr, ctr + Vector2(-r * 0.78, 0)]),
				PackedColorArray([light]))
			c.draw_line(ctr + Vector2(-r * 0.78, 0),
				ctr + Vector2(r * 0.78, 0), dark, 3.0, true)
		1: # violet hexagon
			var pts := PackedVector2Array()
			for i in 6:
				var a: float = float(i) / 6.0 * TAU - PI / 2.0
				pts.append(ctr + Vector2(cos(a), sin(a)) * r * 0.92)
			c.draw_polygon(pts, PackedColorArray([colr]))
			var inner := PackedVector2Array()
			for i in 6:
				var a2: float = float(i) / 6.0 * TAU - PI / 2.0
				inner.append(ctr + Vector2(cos(a2), sin(a2)) * r * 0.55)
			c.draw_polygon(inner, PackedColorArray([light]))
			c.draw_circle(ctr, r * 0.20, dark)
		2: # rose drop
			var pts2 := PackedVector2Array()
			for i in 26:
				var a3: float = float(i) / 26.0 * TAU
				var rr: float = r * (0.82 + 0.30 * maxf(0.0, -sin(a3)))
				pts2.append(ctr + Vector2(cos(a3) * rr * 0.80,
					sin(a3) * rr - r * 0.08))
			c.draw_polygon(pts2, PackedColorArray([colr]))
			_ellipse(c, ctr + Vector2(-r * 0.22, r * 0.18),
				r * 0.30, r * 0.44, light, 0.4)
		3: # amber triangle crystal
			c.draw_polygon(PackedVector2Array([
				ctr + Vector2(0, -r), ctr + Vector2(r * 0.92, r * 0.78),
				ctr + Vector2(-r * 0.92, r * 0.78)]),
				PackedColorArray([colr]))
			c.draw_polygon(PackedVector2Array([
				ctr + Vector2(0, -r), ctr + Vector2(r * 0.30, r * 0.78),
				ctr + Vector2(-r * 0.92, r * 0.78)]),
				PackedColorArray([light]))
			c.draw_line(ctr + Vector2(0, -r),
				ctr + Vector2(r * 0.30, r * 0.78), dark, 3.0, true)
		4: # mint leaf
			_ellipse(c, ctr, r * 0.62, r * 0.98, colr, 0.55)
			_ellipse(c, ctr + Vector2(-r * 0.14, -r * 0.16),
				r * 0.34, r * 0.62, light, 0.55)
			c.draw_line(ctr + Vector2(-r * 0.52, r * 0.72),
				ctr + Vector2(r * 0.52, -r * 0.72), dark, 3.5, true)
		_: # sky square crystal
			var pts3 := PackedVector2Array()
			for i in 4:
				var a4: float = float(i) / 4.0 * TAU + PI / 4.0
				pts3.append(ctr + Vector2(cos(a4), sin(a4)) * r * 0.98)
			c.draw_polygon(pts3, PackedColorArray([colr]))
			var pts4 := PackedVector2Array()
			for i in 4:
				var a5: float = float(i) / 4.0 * TAU + PI / 4.0
				pts4.append(ctr + Vector2(cos(a5), sin(a5)) * r * 0.58)
			c.draw_polygon(pts4, PackedColorArray([light]))
	c.draw_circle(ctr + Vector2(-r * 0.34, -r * 0.42), r * 0.15,
		Color(1, 1, 1, 0.75 * alpha))
	c.draw_polygon(star_points(ctr + Vector2(r * 0.52, -r * 0.58),
		r * 0.26, r * 0.11),
		PackedColorArray([Color(1, 1, 1, 0.55 * alpha)]))

func _draw_sky(c: Control) -> void:
	for s in stars:
		var st: Dictionary = s
		var tw: float = 0.55 + 0.45 * sin(time_alive * 2.4
			+ float(st["p"]))
		c.draw_circle(Vector2(float(st["x"]) * W(),
			float(st["y"]) * H()), float(st["r"]),
			Color(1, 1, 1, 0.75 * tw))
	# aurora ribbons waving across the top sky
	var ribbon_cols: Array[Color] = [Color(0.25, 0.95, 0.70, 0.30),
		Color(0.45, 0.85, 1.0, 0.24), Color(0.72, 0.50, 1.0, 0.22)]
	for band in 3:
		var pts := PackedVector2Array()
		var pts_bot := PackedVector2Array()
		for i in 25:
			var f: float = float(i) / 24.0
			var x: float = f * W()
			var y: float = 26.0 + float(band) * 30.0 \
				+ sin(f * 5.2 + time_alive * 0.7 + float(band) * 1.4) * 20.0
			pts.append(Vector2(x, y))
			pts_bot.append(Vector2(x, y + 44.0 + float(band) * 12.0))
		pts_bot.reverse()
		pts.append_array(pts_bot)
		c.draw_polygon(pts, PackedColorArray([ribbon_cols[band]]))
	# snowy ridge silhouette behind the panel
	var ridge := PackedVector2Array()
	for i in 13:
		var f2: float = float(i) / 12.0
		ridge.append(Vector2(f2 * W(),
			330.0 - (0.5 + 0.5 * sin(f2 * 9.0 + 1.2)) * 46.0))
	ridge.append(Vector2(W(), 352))
	ridge.append(Vector2(0, 352))
	c.draw_polygon(ridge, PackedColorArray([Color(0.10, 0.14, 0.34, 0.65)]))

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
	_draw_sky(c)
	c.draw_set_transform(scene_off() - Vector2(ox(), 0.0), 0.0, Vector2.ONE)  # Patch Pass 4 viewport
	# info panel: quota meter, moves, ribbon preview
	rrect(c, Rect2(28, 96, W() - 56, 232), 26, panel_col(),
		Color(1, 1, 1, 0.22), 2)
	_draw_gem(c, Vector2(92, 158), 40.0, 0)
	dtext(c, "Charge", Vector2(92, 216), 24, accent())
	dtext(c, "%d/%d" % [charged, quota], Vector2(92, 248), 26,
		accent())
	dtext(c, "Aurora x%d" % aurora_matches, Vector2(92, 284), 22,
		Color(1, 1, 1, 0.9))
	dtext(c, "Charge the aurora", Vector2(386, 130), 29, ink())
	dtext(c, "Moves %d" % moves_left, Vector2(W() - 92, 130), 26,
		Color(1, 0.6, 0.55) if moves_left <= 5 else ink())
	var frac: float = clampf(float(charged) / float(maxi(1, quota)),
		0.0, 1.0)
	rrect(c, Rect2(168, 156, W() - 168 - 52, 30), 15,
		Color(0, 0, 0, 0.45))
	if frac > 0.01:
		rrect(c, Rect2(168, 156, (W() - 220) * frac, 30), 15, accent())
		rrect(c, Rect2(168, 156, (W() - 220) * frac, 13), 6,
			Color(1, 1, 1, 0.35))
	rrect(c, Rect2(340, 159, 92, 26), 13, Color(0, 0, 0, 0.68))
	dtext(c, "%d%%" % int(frac * 100.0), Vector2(386, 172), 23,
		Color(1, 1, 1))
	# ribbon preview chip: row, target, incoming colour
	var chip := Rect2(168, 204, W() - 220, 96)
	rrect(c, chip, 20, Color(0, 0, 0, 0.38), accent2(), 3)
	# mini ribbon wave inside the chip
	for i in 9:
		var f: float = float(i) / 8.0
		var wx: float = chip.position.x + 24.0 + f * (chip.size.x - 48.0)
		var wy: float = chip.position.y + 26.0 \
			+ sin(f * 6.0 + time_alive * 2.2) * 7.0
		c.draw_circle(Vector2(wx, wy), 7.0,
			Color(accent(), 0.65) if i % 2 == 0
			else Color(accent2(), 0.65))
	dtext(c, "Aurora next: row %d" % (ribbon_row + 1),
		chip.position + Vector2(chip.size.x / 2.0 - 52, 58), 26, ink())
	_draw_gem(c, chip.position + Vector2(chip.size.x - 44, 62), 26.0,
		incoming)
	dtext(c, gem_names[incoming],
		chip.position + Vector2(chip.size.x - 44, 86), 20,
		gem_cols[incoming].lightened(0.25))
	# board
	rrect(c, Rect2(origin - Vector2(14, 14),
		Vector2(cell * COLS + 28, cell * ROWS + 28)), 28,
		Color(0.06, 0.08, 0.24, 0.96), Color(accent(), 0.45), 3)
	# ribbon band across the previewed row
	var band_y: float = origin.y + ribbon_row * cell
	var band_alpha: float = 0.16 + ribbon_flash * 0.30 \
		+ sin(time_alive * 3.0) * 0.04
	rrect(c, Rect2(origin.x - 8, band_y + 3, cell * COLS + 16, cell - 6),
		16, Color(accent(), band_alpha))
	for i in 15:
		var f3: float = float(i) / 14.0
		var wx2: float = origin.x + f3 * cell * COLS
		var wy2: float = band_y + cell * 0.5 \
			+ sin(f3 * 9.0 + time_alive * 3.4) * cell * 0.20
		c.draw_circle(Vector2(wx2, wy2), 6.0,
			Color(accent2(), 0.55 + ribbon_flash * 0.4))
	# sweep highlight while the ribbon fires
	if phase == "aurora":
		var sweep: float = 1.0 - clampf(phase_t / 0.55, 0.0, 1.0)
		var sxp: float = origin.x + sweep * cell * COLS
		c.draw_rect(Rect2(sxp - 26, band_y, 52, cell),
			Color(1, 1, 1, 0.35))
	for y in ROWS:
		for x in COLS:
			var ctr: Vector2 = _center(Vector2i(x, y))
			var tile_rect := Rect2(
				origin + Vector2(x * cell + 3, y * cell + 3),
				Vector2(cell - 6, cell - 6))
			var t: int = grid[y][x]
			var tile_col: Color = Color(0.12, 0.15, 0.36) \
				if (x + y) % 2 == 0 else Color(0.10, 0.12, 0.30)
			if t >= 0:
				tile_col = gem_cols[t].darkened(0.62)
			rrect(c, tile_rect, 14, tile_col, Color(1, 1, 1, 0.08), 1)
			if selected == Vector2i(x, y):
				var sp: float = 1.0 + sin(time_alive * 7.0) * 0.05
				rrect(c, Rect2(ctr - Vector2(cell, cell) * 0.48 * sp,
					Vector2(cell, cell) * 0.96 * sp), 16,
					Color(1, 0.9, 0.4, 0.28), Color(1, 0.9, 0.4), 3)
			if t >= 0:
				var draw_ctr: Vector2 = ctr - Vector2(0,
					float(fall_off.get("%d,%d" % [x, y], 0.0)))
				if draw_ctr.y >= origin.y + cell * 0.30:
					_draw_gem(c, draw_ctr, cell * 0.34, t)
	# target tile: pulsing ring + ghost of the incoming colour
	var tctr: Vector2 = _center(target)
	var pulse: float = 1.0 + sin(time_alive * 5.0) * 0.07
	c.draw_arc(tctr, cell * 0.47 * pulse, 0, TAU, 40,
		Color(1, 1, 1, 0.95), 5.0, true)
	c.draw_arc(tctr, cell * 0.40 * pulse, 0, TAU, 40,
		gem_cols[incoming], 5.0, true)
	_draw_gem(c, tctr + Vector2(cell * 0.34, -cell * 0.34),
		cell * 0.20, incoming, 0.92)
	c.draw_arc(tctr + Vector2(cell * 0.34, -cell * 0.34),
		cell * 0.24, 0, TAU, 26, Color(1, 1, 1, 0.9), 3.0, true)
	var line: String = msg if msg_t > 0.0 \
		else "Ring tile turns %s next" % gem_names[incoming]
	if msg_t <= 0.0 and moves_left <= 5:
		line = "Few moves - plan the ring!"
	dtext(c, line, Vector2(W() / 2, origin.y + cell * ROWS + 176),
		26, Color(1, 1, 1, 0.92), false)
	c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)  # Patch Pass 4 viewport

func selftest_step(i: int) -> void:
	if i % 26 != 0 or phase != "idle" or ended:
		return
	# bot: value swaps by matched tiles, plus a big bonus for
	# parking a pair of the incoming colour beside the ringed
	# target so the aurora completes the match (double charge),
	# and a penalty for swaps that break such a set-up
	var best_a := Vector2i(-1, -1)
	var best_b := Vector2i(-1, -1)
	var best_value: int = -100000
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
				var matched: Dictionary = _find_matches()
				var value: int = 0
				if not matched.is_empty():
					for key in matched.keys():
						value += 14
						if int(matched[key]) >= 4:
							value += 45
					# would the aurora then complete a match?
					# (approximate: target cell keeps its tile
					# unless the swap itself matched it away)
					if not matched.has(target):
						var saved: int = int(grid[target.y][target.x])
						grid[target.y][target.x] = incoming
						var aurora_hit: Dictionary = _find_matches()
						if aurora_hit.has(target):
							value += 130 + aurora_hit.size() * 16
						grid[target.y][target.x] = saved
					if matched.has(target):
						value += 18
				_swap_cells(a, b)
				if not matched.is_empty() and value > best_value:
					best_value = value
					best_a = a
					best_b = b
	if best_a.x >= 0:
		selected = Vector2i(-1, -1)
		press(_scene_off() + (_center(best_a)))
		press(_scene_off() + (_center(best_b)))

# Menu motif (extracted verbatim from core draw_menu_art, "auroracrystal" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, bob: float) -> void:
	center.y += 26
	# night panel: aurora ribbons over a crystal grid,
	# one ringed tile about to be recoloured
	var acm_panel := Rect2(center + Vector2(-196, -152),
		Vector2(392, 304))
	rrect(c, acm_panel, 30, Color(0.03, 0.05, 0.18))
	# stars
	for acm_star in 26:
		var acm_sx: float = -182.0 \
			+ float(acm_star % 9) * 45.0 \
			+ float(acm_star % 3) * 9.0
		var acm_sy: float = -142.0 \
			+ float(acm_star / 9) * 52.0 \
			+ float(acm_star % 4) * 7.0
		var acm_tw: float = 0.5 + 0.5 \
			* sin(time_alive * 2.4 + float(acm_star))
		c.draw_circle(center + Vector2(acm_sx, acm_sy),
			2.6, Color(1, 1, 1, 0.35 + acm_tw * 0.5))
	# aurora ribbons waving across the top
	var acm_ribbons: Array[Color] = [
		Color(0.25, 0.95, 0.70, 0.42),
		Color(0.45, 0.85, 1.0, 0.34),
		Color(0.72, 0.50, 1.0, 0.32)]
	for acm_band in 3:
		var acm_pts := PackedVector2Array()
		var acm_bot := PackedVector2Array()
		for acm_i in 21:
			var acm_f: float = float(acm_i) / 20.0
			var acm_x: float = -196.0 + acm_f * 392.0
			var acm_y: float = -138.0 \
				+ float(acm_band) * 26.0 \
				+ sin(acm_f * 5.2 + time_alive * 0.7
					+ float(acm_band) * 1.4) * 17.0
			acm_pts.append(center + Vector2(acm_x, acm_y))
			acm_bot.append(center + Vector2(acm_x,
				acm_y + 38.0 + float(acm_band) * 10.0))
		acm_bot.reverse()
		acm_pts.append_array(acm_bot)
		c.draw_polygon(acm_pts,
			PackedColorArray([acm_ribbons[acm_band]]))
	# snowy ridge behind the grid
	var acm_ridge := PackedVector2Array()
	for acm_ri in 11:
		var acm_rf: float = float(acm_ri) / 10.0
		acm_ridge.append(center + Vector2(
			-196.0 + acm_rf * 392.0,
			-18.0 - (0.5 + 0.5
				* sin(acm_rf * 9.0 + 1.2)) * 40.0))
	acm_ridge.append(center + Vector2(196, 152))
	acm_ridge.append(center + Vector2(-196, 152))
	c.draw_polygon(acm_ridge,
		PackedColorArray([Color(0.10, 0.14, 0.34, 0.8)]))
	# crystal grid 5 x 3, ribbon band across the
	# middle row, ringed target tile with ghost
	var acm_gems: Array[Color] = [Color(0.16, 0.85, 0.78),
		Color(0.62, 0.42, 0.98), Color(0.98, 0.42, 0.62),
		Color(1.0, 0.72, 0.22), Color(0.42, 0.95, 0.55),
		Color(0.36, 0.66, 1.0)]
	var acm_cell: float = 66.0
	var acm_org: Vector2 = center + Vector2(
		-acm_cell * 2.5, -34)
	rrect(c, Rect2(acm_org + Vector2(-8, acm_cell + 3),
		Vector2(acm_cell * 5.0 + 16, acm_cell - 6)), 14,
		Color(accent(), 0.20))
	for acm_gy in 3:
		for acm_gx in 5:
			var acm_ctr: Vector2 = acm_org + Vector2(
				(float(acm_gx) + 0.5) * acm_cell,
				(float(acm_gy) + 0.5) * acm_cell)
			var acm_t: int = (acm_gx + acm_gy * 2) % 6
			if acm_gy == 1 and acm_gx == 2:
				acm_t = 2
			if acm_gy == 1 and (acm_gx == 1 or acm_gx == 3):
				acm_t = 0
			rrect(c, Rect2(acm_ctr
				- Vector2(acm_cell, acm_cell) * 0.46,
				Vector2(acm_cell, acm_cell) * 0.92), 13,
				acm_gems[acm_t].darkened(0.62),
				Color(1, 1, 1, 0.10), 1)
			var acm_r: float = acm_cell * 0.33
			match acm_t % 3:
				0:
					c.draw_polygon(PackedVector2Array([
						acm_ctr + Vector2(0, -acm_r),
						acm_ctr + Vector2(acm_r * 0.78, 0),
						acm_ctr + Vector2(0, acm_r),
						acm_ctr + Vector2(-acm_r * 0.78, 0)]),
						PackedColorArray([acm_gems[acm_t]]))
				1:
					var acm_hex := PackedVector2Array()
					for acm_hi in 6:
						var acm_ha: float = float(acm_hi) \
							/ 6.0 * TAU - PI / 2.0
						acm_hex.append(acm_ctr + Vector2(
							cos(acm_ha), sin(acm_ha))
							* acm_r * 0.92)
					c.draw_polygon(acm_hex,
						PackedColorArray([acm_gems[acm_t]]))
				_:
					c.draw_circle(acm_ctr, acm_r * 0.86,
						acm_gems[acm_t])
			c.draw_circle(acm_ctr
				+ Vector2(-acm_r * 0.34, -acm_r * 0.42),
				acm_r * 0.16, Color(1, 1, 1, 0.75))
	# the ringed target: rose now, teal ghost incoming
	var acm_target: Vector2 = acm_org + Vector2(
		2.5 * acm_cell, 1.5 * acm_cell)
	var acm_pulse: float = 1.0 \
		+ sin(time_alive * 5.0) * 0.07
	c.draw_arc(acm_target, acm_cell * 0.47 * acm_pulse,
		0, TAU, 40, Color(1, 1, 1, 0.95), 5.0, true)
	c.draw_arc(acm_target, acm_cell * 0.40 * acm_pulse,
		0, TAU, 40, acm_gems[0], 5.0, true)
	var acm_ghost: Vector2 = acm_target \
		+ Vector2(acm_cell * 0.34, -acm_cell * 0.34)
	c.draw_circle(acm_ghost, acm_cell * 0.20,
		Color(0.06, 0.10, 0.26, 0.95))
	c.draw_polygon(PackedVector2Array([
		acm_ghost + Vector2(0, -acm_cell * 0.17),
		acm_ghost + Vector2(acm_cell * 0.13, 0),
		acm_ghost + Vector2(0, acm_cell * 0.17),
		acm_ghost + Vector2(-acm_cell * 0.13, 0)]),
		PackedColorArray([acm_gems[0]]))
	c.draw_arc(acm_ghost, acm_cell * 0.24, 0, TAU, 26,
		Color(1, 1, 1, 0.9), 3.0, true)
	c.draw_polygon(star_points(
		center + Vector2(158, -96 + bob), 16.0, 7.0),
		PackedColorArray([accent()]))
	c.draw_polygon(star_points(
		center + Vector2(-164, -70 - bob), 12.0, 5.5),
		PackedColorArray([accent2()]))
	rrect(c, acm_panel, 30, Color(0, 0, 0, 0),
		Color(0.30, 0.55, 0.85), 8)
