# Merge Blossom Farm — slide-and-merge garden: seed to sprout to blossom to
# tree. Rain showers double points, watering can clears a tile, undo charges.
extends "res://scripts/core.gd"

const N := 4
var board: Array = []        # board[y][x] tier 0=empty, 1..9
var cell: float = 150.0
var origin := Vector2.ZERO
var swipe_start := Vector2.ZERO
var swiping: bool = false
var rain_t: float = 0.0
var rain_next: float = 26.0
var undo_left: int = 3
var water_left: int = 2
var watering: bool = false
var prev_board: Array = []
var prev_score: int = 0
var best_tier: int = 1
var goal_tier: int = 7
var anim: Dictionary = {}    # "x,y" -> pop scale timer
var tier_names := ["", "Seed", "Sprout", "Bud", "Bloom", "Blossom", "Bouquet", "Shrub", "Tree", "Ancient Tree"]
var tier_cols: Array[Color] = [Color(0, 0, 0, 0), Color(0.72, 0.55, 0.36),
	Color(0.55, 0.88, 0.45), Color(0.40, 0.85, 0.55), Color(1.0, 0.70, 0.82),
	Color(1.0, 0.50, 0.72), Color(0.95, 0.38, 0.62), Color(0.35, 0.75, 0.42),
	Color(0.22, 0.62, 0.34), Color(0.95, 0.78, 0.35)]

func game_config() -> Dictionary:
	return {
		"title": "Merge Blossom Farm",
		"subtitle": "Slide, merge, and grow the ancient tree.",
		"howto": "Swipe in any direction to slide every tile. Two matching plants merge into the next growth stage: Seed, Sprout, Bud, Bloom, Blossom and beyond.\n\nReach the goal plant to complete the level. If the farm fills up with no merges left, the season ends.\n\nRain showers double merge points. The watering can removes one tile; undo rewinds a move. Both refill each level.",
		"hint": "Swipe to slide and merge plants",
		"motif": "blossom",
		"has_levels": true,
		"bg_top": Color(0.55, 0.82, 0.96), "bg_bot": Color(0.72, 0.92, 0.62),
		"accent": Color(1.0, 0.50, 0.72), "accent2": Color(0.30, 0.72, 0.38),
		"panel": Color(0.24, 0.48, 0.32, 0.94),
	}

func _layout() -> void:
	cell = minf((W() - 72.0) / N, 158.0)
	origin = Vector2((W() - cell * N) / 2.0, 330.0)

func reset_game() -> void:
	_layout()
	board.clear()
	for y in N:
		var row: Array = []
		for x in N:
			row.append(0)
		board.append(row)
	goal_tier = mini(5 + level / 2, 9)
	best_tier = 1
	rain_t = 0.0
	rain_next = rng.randf_range(22.0, 34.0)
	undo_left = 3
	water_left = 2
	watering = false
	prev_board.clear()
	anim.clear()
	_spawn()
	_spawn()

func _empty_cells() -> Array:
	var out: Array = []
	for y in N:
		for x in N:
			if board[y][x] == 0:
				out.append(Vector2i(x, y))
	return out

func _spawn() -> void:
	var empties := _empty_cells()
	if empties.is_empty():
		return
	var p: Vector2i = empties[rng.randi_range(0, empties.size() - 1)]
	board[p.y][p.x] = 2 if rng.randf() < 0.12 else 1
	anim["%d,%d" % [p.x, p.y]] = 0.0

func _copy_board(src: Array) -> Array:
	var out: Array = []
	for row in src:
		out.append((row as Array).duplicate())
	return out

func press(pos: Vector2) -> void:
	if watering:
		var lx := int(floor((pos.x - origin.x) / cell))
		var ly := int(floor((pos.y - origin.y) / cell))
		if lx >= 0 and ly >= 0 and lx < N and ly < N and board[ly][lx] > 0:
			burst(_center(Vector2i(lx, ly)), Color(0.45, 0.80, 1.0), 20, 260.0)
			board[ly][lx] = 0
			water_left -= 1
			watering = false
			sfx("collect")
			popup(pos, "≋ Watered away!", accent2())
		return
	# tool buttons (drawn, hit-tested here)
	var by := origin.y + cell * N + 34.0
	if pos.y > by and pos.y < by + 84:
		if pos.x > W() / 2 - 300 and pos.x < W() / 2 - 24 and undo_left > 0 and not prev_board.is_empty():
			board = _copy_board(prev_board)
			score = prev_score
			undo_left -= 1
			prev_board.clear()
			sfx("select")
			popup(Vector2(W() / 2, by - 30), "Move undone", accent2())
			return
		if pos.x > W() / 2 + 24 and pos.x < W() / 2 + 300 and water_left > 0:
			watering = true
			sfx("tap")
			popup(Vector2(W() / 2, by - 30), "Tap a tile to water it away", accent2())
			return
	swipe_start = pos
	swiping = true

func drag(pos: Vector2, _rel: Vector2) -> void:
	if not swiping:
		return
	var d := pos - swipe_start
	if d.length() > 56.0:
		swiping = false
		if absf(d.x) > absf(d.y):
			_move(Vector2i(1 if d.x > 0 else -1, 0))
		else:
			_move(Vector2i(0, 1 if d.y > 0 else -1))

func release(_pos: Vector2) -> void:
	swiping = false

func _center(p: Vector2i) -> Vector2:
	return origin + Vector2((p.x + 0.5) * cell, (p.y + 0.5) * cell)

func _move(dirv: Vector2i) -> void:
	prev_board = _copy_board(board)
	prev_score = score
	var moved := false
	var gained := 0
	var xs: Array = [0, 1, 2, 3]
	var ys: Array = [0, 1, 2, 3]
	if dirv.x == 1:
		xs.reverse()
	if dirv.y == 1:
		ys.reverse()
	var merged_this: Dictionary = {}
	for y in ys:
		for x in xs:
			var tier: int = board[y][x]
			if tier == 0:
				continue
			var cx: int = x
			var cy: int = y
			while true:
				var nx: int = cx + dirv.x
				var ny: int = cy + dirv.y
				if nx < 0 or ny < 0 or nx >= N or ny >= N:
					break
				if board[ny][nx] == 0:
					board[ny][nx] = tier
					board[cy][cx] = 0
					cx = nx; cy = ny
					moved = true
				elif board[ny][nx] == tier and not merged_this.has("%d,%d" % [nx, ny]):
					board[ny][nx] = tier + 1
					board[cy][cx] = 0
					merged_this["%d,%d" % [nx, ny]] = true
					anim["%d,%d" % [nx, ny]] = 0.0
					best_tier = maxi(best_tier, tier + 1)
					var pts := int(pow(2.0, tier + 1)) * 5
					if rain_t > 0.0:
						pts *= 2
					gained += pts
					burst(_center(Vector2i(nx, ny)), tier_cols[mini(tier + 1, 9)], 12, 220.0)
					moved = true
					break
				else:
					break
	if not moved:
		prev_board.clear()
		sfx("tap", 0.75)
		return
	if gained > 0:
		add_score(gained, Vector2(W() / 2, origin.y - 64), accent())
		sfx("merge", 0.9 + mini(best_tier, 8) * 0.05)
	else:
		sfx("tap", 1.05)
	_spawn()
	if best_tier >= goal_tier:
		add_score(600, Vector2(W() / 2, 260), accent())
		game_over(true, "You grew a %s! The farm is in full bloom." % tier_names[goal_tier])
		return
	if _empty_cells().is_empty() and not _any_merge():
		game_over(false, "The farm is full. Best plant: %s (goal: %s)." % [tier_names[best_tier], tier_names[goal_tier]])

func _any_merge() -> bool:
	for y in N:
		for x in N:
			if x + 1 < N and board[y][x] == board[y][x + 1] and board[y][x] > 0:
				return true
			if y + 1 < N and board[y][x] == board[y + 1][x] and board[y][x] > 0:
				return true
	return false

func tick_game(delta: float) -> void:
	for k in anim.keys():
		anim[k] = float(anim[k]) + delta * 4.2
		if float(anim[k]) >= 1.0:
			anim.erase(k)
	if rain_t > 0.0:
		rain_t -= delta
	else:
		rain_next -= delta
		if rain_next <= 0.0:
			rain_t = 12.0
			rain_next = rng.randf_range(30.0, 48.0)
			popup(Vector2(W() / 2, 250), "● Rain shower — double points!", Color(0.45, 0.80, 1.0))
			sfx("collect", 0.85)

func hud_text() -> String:
	return "Level %d  •  Goal: %s" % [level, tier_names[goal_tier]]

func _draw_plant(c: Control, center: Vector2, tier: int, s: float) -> void:
	var colr: Color = tier_cols[tier]
	# soil mound
	c.draw_circle(center + Vector2(0, s * 0.52), s * 0.52, Color(0.55, 0.40, 0.26, 0.55))
	match tier:
		1: # seed
			c.draw_circle(center + Vector2(0, s * 0.34), s * 0.30, colr)
			c.draw_circle(center + Vector2(-s * 0.1, s * 0.24), s * 0.11, Color(1, 1, 1, 0.5))
		2: # sprout
			c.draw_line(center + Vector2(0, s * 0.55), center + Vector2(0, -s * 0.1), Color(0.30, 0.68, 0.34), 7.0, true)
			c.draw_circle(center + Vector2(-s * 0.30, -s * 0.28), s * 0.30, colr)
			c.draw_circle(center + Vector2(s * 0.30, -s * 0.28), s * 0.30, colr.lightened(0.18))
		3: # bud
			c.draw_line(center + Vector2(0, s * 0.55), center, Color(0.30, 0.68, 0.34), 7.0, true)
			c.draw_circle(center + Vector2(-s * 0.34, s * 0.18), s * 0.26, Color(0.45, 0.85, 0.48))
			c.draw_circle(center + Vector2(0, -s * 0.30), s * 0.40, colr)
			c.draw_circle(center + Vector2(-s * 0.13, -s * 0.44), s * 0.15, Color(1, 1, 1, 0.55))
		4, 5, 6: # flowers, bigger + more petals with tier
			c.draw_line(center + Vector2(0, s * 0.58), center + Vector2(0, -s * 0.05), Color(0.30, 0.68, 0.34), 8.0, true)
			c.draw_circle(center + Vector2(-s * 0.36, s * 0.30), s * 0.27, Color(0.45, 0.85, 0.48))
			c.draw_circle(center + Vector2(s * 0.36, s * 0.38), s * 0.24, Color(0.40, 0.80, 0.44))
			var fc := center + Vector2(0, -s * 0.30)
			var petals := 5 + tier
			var pr := s * (0.34 + tier * 0.045)
			for k in petals:
				var a := -PI / 2.0 + k * TAU / petals
				c.draw_circle(fc + Vector2(cos(a), sin(a)) * pr * 0.72, pr * 0.58, colr)
			c.draw_circle(fc, pr * 0.52, Color(1.0, 0.86, 0.40))
			if tier >= 6:
				c.draw_circle(fc + Vector2(-pr * 1.15, pr * 0.5), pr * 0.42, colr.lightened(0.15))
				c.draw_circle(fc + Vector2(pr * 1.15, pr * 0.5), pr * 0.42, colr.lightened(0.15))
		7, 8, 9: # shrub / tree / ancient
			var trunk_h := s * (0.5 + tier * 0.07)
			c.draw_rect(Rect2(center.x - s * 0.11, center.y + s * 0.58 - trunk_h, s * 0.22, trunk_h),
				Color(0.50, 0.36, 0.22))
			var canopy := center + Vector2(0, s * 0.58 - trunk_h - s * 0.28)
			var cr := s * (0.52 + tier * 0.06)
			c.draw_circle(canopy + Vector2(-cr * 0.55, cr * 0.28), cr * 0.66, colr.darkened(0.08))
			c.draw_circle(canopy + Vector2(cr * 0.55, cr * 0.28), cr * 0.66, colr.darkened(0.04))
			c.draw_circle(canopy, cr * 0.82, colr)
			c.draw_circle(canopy + Vector2(-cr * 0.3, -cr * 0.34), cr * 0.30, Color(1, 1, 1, 0.30))
			if tier >= 8:
				for k in 7:
					var a := float(k) * 2.39
					c.draw_circle(canopy + Vector2(cos(a), sin(a)) * cr * 0.62, s * 0.10, Color(1.0, 0.62, 0.78))
			if tier >= 9:
				c.draw_polygon(star_points(canopy + Vector2(0, -cr * 0.95), s * 0.30, s * 0.14),
					PackedColorArray([Color(1.0, 0.86, 0.40)]))

func draw_game(c: Control) -> void:
	_layout()
	# goal card
	rrect(c, Rect2(28, 100, W() - 56, 196), 26, panel_col(), Color(1, 1, 1, 0.22), 2)
	_draw_plant(c, Vector2(118, 196), goal_tier, 62.0)
	dtext(c, "Grow a %s" % tier_names[goal_tier], Vector2(W() / 2 + 44, 158), 40, ink())
	dtext(c, "Best so far: %s" % tier_names[best_tier], Vector2(W() / 2 + 44, 212), 30, Color(1, 1, 1), false)
	if rain_t > 0.0:
		rrect(c, Rect2(W() / 2 + 44 - 210, 238, 420, 44), 22, Color(0, 0, 0, 0.45))
		dtext(c, "● Double points! %ds" % int(ceil(rain_t)), Vector2(W() / 2 + 44, 260), 30, Color(0.65, 0.88, 1.0))
		# rain streaks
		for i in 42:
			var x := fmod(i * 97.0 + time_alive * 130.0, W())
			var y := fmod(i * 173.0 + time_alive * 880.0, H())
			c.draw_line(Vector2(x, y), Vector2(x - 7, y + 30), Color(0.65, 0.85, 1.0, 0.5), 3.0, true)
	# board
	rrect(c, Rect2(origin - Vector2(16, 16), Vector2(cell * N + 32, cell * N + 32)), 30,
		Color(0.42, 0.30, 0.20, 0.92), Color(1, 1, 1, 0.25), 2)
	for y in N:
		for x in N:
			var rect := Rect2(origin + Vector2(x * cell + 7, y * cell + 7), Vector2(cell - 14, cell - 14))
			rrect(c, rect, 22, Color(0.52, 0.38, 0.26))
			var tier: int = board[y][x]
			if tier > 0:
				var pop := 1.0
				var key := "%d,%d" % [x, y]
				if anim.has(key):
					pop = 0.55 + 0.45 * float(anim[key]) + sin(float(anim[key]) * PI) * 0.14
				var ctr := rect.get_center()
				var sz := rect.size * pop
				rrect(c, Rect2(ctr - sz / 2, sz), 22, tier_cols[tier].lerp(Color(1, 0.98, 0.94), 0.62),
					tier_cols[tier], 3)
				_draw_plant(c, ctr + Vector2(0, 4), tier, cell * 0.40 * pop)
				dtext(c, tier_names[tier], ctr + Vector2(0, cell * 0.40),
					23 if tier_names[tier].length() > 7 else 26,
					Color(0.24, 0.34, 0.22), false)
	# tool buttons
	var by := origin.y + cell * N + 34.0
	rrect(c, Rect2(W() / 2 - 300, by, 276, 84), 24,
		Color(0.20, 0.42, 0.70) if undo_left > 0 else Color(0.38, 0.41, 0.45), Color(1, 1, 1, 0.5), 2)
	dtext(c, "↩ Undo (%d)" % undo_left, Vector2(W() / 2 - 162, by + 42), 32, Color.WHITE)
	rrect(c, Rect2(W() / 2 + 24, by, 276, 84), 24,
		Color(0.16, 0.52, 0.40) if water_left > 0 else Color(0.38, 0.41, 0.45), Color(1, 1, 1, 0.5), 2)
	dtext(c, "≋ Water (%d)" % water_left, Vector2(W() / 2 + 162, by + 42), 32, Color.WHITE)
	if watering:
		dtext(c, "Tap a tile to remove it", Vector2(W() / 2, by - 26), 30, Color(0.08, 0.28, 0.48))

func selftest_step(i: int) -> void:
	if i % 3 != 0:
		return
	# greedy: try each direction on a copy, pick best merges, else any move
	var dirs: Array[Vector2i] = [Vector2i(0, 1), Vector2i(-1, 0), Vector2i(1, 0), Vector2i(0, -1)]
	var best_dir := dirs[i / 3 % 4]
	var best_gain := -1
	for d in dirs:
		var sim := _copy_board(board)
		var gain := _simulate(sim, d)
		if gain > best_gain:
			best_gain = gain
			best_dir = d
	_move(best_dir)

func _simulate(sim: Array, dirv: Vector2i) -> int:
	var xs: Array = [0, 1, 2, 3]
	var ys: Array = [0, 1, 2, 3]
	if dirv.x == 1: xs.reverse()
	if dirv.y == 1: ys.reverse()
	var merged: Dictionary = {}
	var gain := 0
	var moved := false
	for y in ys:
		for x in xs:
			var tier: int = sim[y][x]
			if tier == 0:
				continue
			var cx: int = x
			var cy: int = y
			while true:
				var nx: int = cx + dirv.x
				var ny: int = cy + dirv.y
				if nx < 0 or ny < 0 or nx >= N or ny >= N:
					break
				if sim[ny][nx] == 0:
					sim[ny][nx] = tier; sim[cy][cx] = 0; cx = nx; cy = ny; moved = true
				elif sim[ny][nx] == tier and not merged.has("%d,%d" % [nx, ny]):
					sim[ny][nx] = tier + 1; sim[cy][cx] = 0
					merged["%d,%d" % [nx, ny]] = true
					gain += tier * tier
					moved = true
					break
				else:
					break
	return gain if moved else -1

# Menu motif (extracted verbatim from core draw_menu_art, "blossom" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	for k in 5:
		var a := -PI / 2.0 + k * TAU / 5.0
		c.draw_circle(center + Vector2(cos(a), sin(a)) * 46.0, 40, accent())
	c.draw_circle(center, 30, Color(1, 0.88, 0.45))
	for k in 5:
		var a2 := -PI / 2.0 + k * TAU / 5.0 + 0.4
		c.draw_circle(center + Vector2(72, 58) + Vector2(cos(a2), sin(a2)) * 24.0, 21, accent().lightened(0.18))
	c.draw_circle(center + Vector2(72, 58), 15, Color(1, 0.88, 0.45))
	c.draw_polygon(PackedVector2Array([center + Vector2(-88, 84), center + Vector2(-30, 62),
		center + Vector2(-52, 98)]), PackedColorArray([accent2()]))
