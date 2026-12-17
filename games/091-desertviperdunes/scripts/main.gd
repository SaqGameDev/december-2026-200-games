# Desert Viper Dunes — snake on shifting sand. Sandstorms roll in on a
# telegraphed cycle: while one blows, the food and the viper's whole body
# vanish under the sand and only the head stays visible. A faint echo
# compass pulses from the head toward the hidden food, and catching food
# mid-storm pays double. Eat the level's beetle goal to win.
extends "res://scripts/core.gd"

const COLS := 15
const ROWS := 21
const DIRS: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
# storm phases
const PH_CALM := 0
const PH_WARN := 1
const PH_STORM := 2

var snake: Array[Vector2i] = []
var dir := Vector2i(1, 0)
var next_dir := Vector2i(1, 0)
var grow_pending: int = 0
var food := Vector2i(11, 10)
var food_golden: bool = false
var eaten: int = 0
var goal: int = 7
var rocks: Array[Vector2i] = []
var cell: float = 44.0
var origin := Vector2.ZERO
var step_timer: float = 0.0
var step_interval: float = 0.18
var phase: int = PH_CALM
var phase_timer: float = 3.2
var echo_timer: float = 0.0
var swipe_start := Vector2.ZERO
var sand_streaks: Array = []  # {p:Vector2, sp:float, len:float}

func game_config() -> Dictionary:
	return {
		"title": "Desert Viper Dunes",
		"subtitle": "Hunt beetles. Outlast the storm.",
		"howto": "Swipe, or tap toward where you want to turn, to steer the viper across the dunes. Eat sun beetles to grow longer and reach the level goal; golden figs are worth triple and grow you twice as much.\n\nWatch the sky: a rising wind warns that a SANDSTORM is coming. While it blows, the beetles and your whole body vanish under the sand — only your head stays visible (rocks show as faint shadows). A faint echo compass pulses from your head toward the hidden food, so steer by memory and by the echo. Catching food mid-storm pays a double bonus.\n\nDune rocks, the board edge and your own coils end the run. Higher levels: faster viper, more rocks, longer and more frequent storms.",
		"hint": "Swipe to steer — storms hide all!",
		"motif": "desertviper",
		"has_levels": true,
		"bg_top": Color(0.227, 0.118, 0.047), "bg_bot": Color(0.478, 0.267, 0.086),
		"accent": Color(1.0, 0.690, 0.180), "accent2": Color(0.247, 0.839, 0.561),
		"panel": Color(0.180, 0.094, 0.039, 0.94),
	}

func _layout() -> void:
	cell = minf((W() - 48.0) / COLS, (H() - 330.0) / ROWS)
	origin = Vector2((W() - cell * COLS) / 2.0, 164.0)

func _center(p: Vector2i) -> Vector2:
	return origin + Vector2((float(p.x) + 0.5) * cell, (float(p.y) + 0.5) * cell)

func _calm_time() -> float:
	return maxf(5.5, 9.5 - float(level) * 0.55)

func _storm_time() -> float:
	return minf(5.0, 2.9 + float(level) * 0.28)

func reset_game() -> void:
	_layout()
	snake = [Vector2i(7, 10), Vector2i(6, 10), Vector2i(5, 10), Vector2i(4, 10), Vector2i(3, 10)]
	dir = Vector2i(1, 0)
	next_dir = dir
	grow_pending = 0
	eaten = 0
	goal = mini(6 + level, 13)
	step_interval = maxf(0.115, 0.188 - float(level) * 0.008)
	step_timer = -0.8  # brief grace to read the hint before the first step
	# first storm comes early so the twist teaches itself, then cycles
	phase = PH_CALM
	phase_timer = 3.2
	echo_timer = 0.0
	sand_streaks.clear()
	_place_rocks()
	food = Vector2i(11, 10)
	food_golden = false

func _place_rocks() -> void:
	rocks.clear()
	var r := RandomNumberGenerator.new()
	r.seed = 9100 + level * 173
	var want: int = mini(3 + level * 2, 16)
	var tries: int = 0
	while rocks.size() < want and tries < 600:
		tries += 1
		var p := Vector2i(r.randi_range(0, COLS - 1), r.randi_range(0, ROWS - 1))
		if p in rocks or p in snake:
			continue
		# keep the opening lane and the head's neighbourhood clear
		if p.y == 10 and p.x >= 2 and p.x <= 12:
			continue
		if absi(p.x - 7) + absi(p.y - 10) < 4:
			continue
		rocks.append(p)
		if not _reachable(Vector2i(11, 10)):
			rocks.pop_back()

func _occupied(p: Vector2i) -> bool:
	return p in snake or p in rocks or p == food

func _reachable(target: Vector2i) -> bool:
	var seen: Dictionary = {}
	var queue: Array[Vector2i] = [snake[0]]
	seen[snake[0]] = true
	while not queue.is_empty():
		var cur: Vector2i = queue.pop_front()
		if cur == target:
			return true
		for d in DIRS:
			var np: Vector2i = cur + d
			if np.x < 0 or np.y < 0 or np.x >= COLS or np.y >= ROWS:
				continue
			if seen.has(np) or np in rocks:
				continue
			seen[np] = true
			queue.append(np)
	return seen.has(target)

func _spawn_food() -> void:
	food_golden = (eaten + 1) % 4 == 0
	# prefer a reachable cell a fair slither away, never buried in the body
	var best := Vector2i(-1, -1)
	var best_score: float = -1e9
	for tries in 260:
		var p := Vector2i(rng.randi_range(0, COLS - 1), rng.randi_range(0, ROWS - 1))
		if p in snake or p in rocks:
			continue
		var dist: int = absi(p.x - snake[0].x) + absi(p.y - snake[0].y)
		if dist < 4:
			continue
		var sc: float = -absf(float(dist) - 9.0) + rng.randf() * 3.0
		if sc > best_score:
			best_score = sc
			best = p
	if best.x >= 0 and _reachable(best):
		food = best
		return
	for y in ROWS:
		for x in COLS:
			var p := Vector2i(x, y)
			if not (p in snake) and not (p in rocks) and _reachable(p):
				food = p
				return

func _set_dir(d: Vector2i) -> void:
	if d != -dir and d != Vector2i.ZERO:
		next_dir = d

func press(pos: Vector2) -> void:
	swipe_start = pos
	var head := _center(snake[0])
	var delta := pos - head
	if delta.length() > 60.0:
		if absf(delta.x) > absf(delta.y):
			_set_dir(Vector2i(1 if delta.x > 0 else -1, 0))
		else:
			_set_dir(Vector2i(0, 1 if delta.y > 0 else -1))

func drag(pos: Vector2, _rel: Vector2) -> void:
	var delta := pos - swipe_start
	if delta.length() > 44.0:
		if absf(delta.x) > absf(delta.y):
			_set_dir(Vector2i(1 if delta.x > 0 else -1, 0))
		else:
			_set_dir(Vector2i(0, 1 if delta.y > 0 else -1))
		swipe_start = pos

func tick_game(delta: float) -> void:
	_update_storm(delta)
	_update_streaks(delta)
	# the viper burrows a little slower while the storm blows
	var interval: float = step_interval * (1.18 if phase == PH_STORM else 1.0)
	step_timer += delta
	while step_timer >= interval:
		step_timer -= interval
		_step()
		if state != ST_PLAYING:
			return

func _update_storm(delta: float) -> void:
	phase_timer -= delta
	if phase == PH_STORM:
		echo_timer -= delta
		if echo_timer <= 0.0:
			echo_timer = 0.9
			sfx("tap", 1.6)
	if phase_timer > 0.0:
		return
	match phase:
		PH_CALM:
			phase = PH_WARN
			phase_timer = 1.5
			sfx("fail", 0.7)
			buzz(30)
			popup(Vector2(W() / 2, origin.y + cell * ROWS + 52.0),
				"SANDSTORM COMING!", Color(1.0, 0.62, 0.35))
		PH_WARN:
			phase = PH_STORM
			phase_timer = _storm_time()
			echo_timer = 0.0
			do_shake(5.0)
			sfx("merge", 0.55)
			buzz(55)
		PH_STORM:
			phase = PH_CALM
			phase_timer = _calm_time()
			sfx("success", 1.25)
			popup(Vector2(W() / 2, origin.y + cell * ROWS + 52.0),
				"STORM PASSED", Color(0.65, 1.0, 0.75))

func _update_streaks(delta: float) -> void:
	# wind-blown sand: a few wisps while warning, a sheet during the storm
	var want: int = 0
	if phase == PH_WARN:
		want = 14
	elif phase == PH_STORM:
		want = 70
	while sand_streaks.size() < want:
		sand_streaks.append({
			"p": Vector2(rng.randf_range(-80.0, W()), rng.randf_range(150.0, H() - 60.0)),
			"sp": rng.randf_range(520.0, 980.0),
			"len": rng.randf_range(46.0, 130.0),
		})
	var i: int = sand_streaks.size() - 1
	while i >= 0:
		var s: Dictionary = sand_streaks[i]
		var p: Vector2 = s["p"]
		p.x += float(s["sp"]) * delta
		p.y += sin(time_alive * 6.0 + p.x * 0.01) * 26.0 * delta
		if p.x - float(s["len"]) > W() + 20.0:
			if sand_streaks.size() > want:
				sand_streaks.remove_at(i)
				i -= 1
				continue
			p = Vector2(-float(s["len"]) - rng.randf_range(0.0, 120.0),
				rng.randf_range(150.0, H() - 60.0))
		s["p"] = p
		i -= 1

func _step() -> void:
	dir = next_dir
	var head: Vector2i = snake[0] + dir
	if head.x < 0 or head.y < 0 or head.x >= COLS or head.y >= ROWS:
		_die("The viper slid off the dune field.")
		return
	if head in rocks:
		_die("You cracked into a dune rock.")
		return
	var body_to_check: Array[Vector2i] = snake if grow_pending > 0 else snake.slice(0, snake.size() - 1)
	if head in body_to_check:
		if phase == PH_STORM:
			_die("Blind in the storm, you bit your own coils.")
		else:
			_die("The viper tangled into its own coils.")
		return
	snake.push_front(head)
	if grow_pending > 0:
		grow_pending -= 1
	else:
		snake.pop_back()
	if head == food:
		_eat(head)

func _eat(head: Vector2i) -> void:
	eaten += 1
	grow_pending += 2 if food_golden else 1
	var base: int = 150 if food_golden else 50
	var ctr := _center(head)
	var popup_y: float = maxf(ctr.y - 40.0, 196.0)
	add_score(base, Vector2(ctr.x, popup_y),
		Color(1.0, 0.85, 0.35) if food_golden else accent2())
	burst(ctr, Color(1.0, 0.80, 0.30) if food_golden else accent2(), 18, 260.0)
	sfx("collect", 0.95 + float(eaten) * 0.03)
	buzz(20)
	if phase == PH_STORM:
		# storm catch: the hidden beetle pays double
		add_score(base, Vector2(ctr.x, maxf(popup_y - 68.0, 196.0)), accent())
		popup(Vector2(W() / 2, origin.y + cell * ROWS + 52.0),
			"STORM CATCH x2!", accent())
		burst(ctr, accent(), 22, 320.0)
		sfx("success", 1.15)
	if eaten >= goal:
		add_score(200 + snake.size() * 10, Vector2(W() / 2, origin.y + cell * ROWS + 52.0), accent())
		game_over(true, "Dune %d hunted clean — %d beetles caught." % [level, eaten])
		return
	_spawn_food()

func _die(msg: String) -> void:
	do_shake(10.0)
	burst(_center(snake[0]), Color(1.0, 0.50, 0.40), 30, 320.0)
	game_over(false, msg + " Beetles: %d / %d." % [eaten, goal])

func hud_text() -> String:
	return "Lv%d %d/%d food" % [level, eaten, goal]

func draw_game(c: Control) -> void:
	_layout()
	var board := Rect2(origin - Vector2(12, 12), Vector2(cell * COLS + 24, cell * ROWS + 24))
	# info strip under the HUD
	rrect(c, Rect2(W() / 2 - 310, 98, 620, 44), 22, panel_col(), Color(1, 1, 1, 0.22), 2)
	var info: String
	if phase == PH_STORM:
		info = "SANDSTORM! Follow the echo  %.0fs" % ceil(phase_timer)
	elif phase == PH_WARN:
		info = "Wind rising... storm in %.0fs" % ceil(phase_timer)
	else:
		info = "Beetles %d/%d    Storm in %ds" % [eaten, goal, int(ceil(phase_timer + 1.5))]
	dtext(c, info, Vector2(W() / 2, 120), 31,
		Color(1.0, 0.70, 0.45) if phase != PH_CALM else Color.WHITE)
	# sand board with checker dunes
	rrect(c, board, 24, Color(0.62, 0.42, 0.20, 0.96), Color(1.0, 0.85, 0.55, 0.55), 3)
	for y in ROWS:
		for x in COLS:
			if (x + y) % 2 == 0:
				rrect(c, Rect2(origin + Vector2(x * cell + 2, y * cell + 2), Vector2(cell - 4, cell - 4)),
					9, Color(1.0, 0.82, 0.50, 0.16))
	# dune crest curves under the play
	for k in 4:
		var base_y: float = origin.y + cell * (3.0 + float(k) * 5.2)
		var pts := PackedVector2Array()
		for i in 25:
			var fx: float = float(i) / 24.0
			pts.append(Vector2(origin.x + fx * cell * COLS,
				base_y + sin(fx * 9.0 + float(k) * 2.1) * 16.0))
		c.draw_polyline(pts, Color(0.45, 0.28, 0.12, 0.35), 5.0, true)
	# rocks (faint shadows in the storm so a blind run stays fair)
	var rock_alpha: float = 0.30 if phase == PH_STORM else 1.0
	for p in rocks:
		var ctr := _center(p)
		var rock_col := Color(0.42, 0.34, 0.30, rock_alpha)
		c.draw_polygon(PackedVector2Array([
			ctr + Vector2(-cell * 0.42, cell * 0.34), ctr + Vector2(-cell * 0.30, -cell * 0.18),
			ctr + Vector2(-cell * 0.05, -cell * 0.40), ctr + Vector2(cell * 0.30, -cell * 0.24),
			ctr + Vector2(cell * 0.44, cell * 0.34)]), PackedColorArray([rock_col]))
		c.draw_line(ctr + Vector2(-cell * 0.28, -cell * 0.14), ctr + Vector2(cell * 0.02, -cell * 0.36),
			Color(0.78, 0.68, 0.58, rock_alpha), 4.0, true)
		c.draw_circle(ctr + Vector2(cell * 0.16, cell * 0.10), 4.0,
			Color(0.25, 0.20, 0.17, rock_alpha))
	# food — completely buried while the storm blows
	if phase != PH_STORM:
		_draw_food(c)
	# viper body — also buried in the storm; only the head rides above sand
	if phase != PH_STORM:
		for i in range(snake.size() - 1, 0, -1):
			var ctr := _center(snake[i])
			var t: float = float(i) / float(maxi(snake.size(), 1))
			var body: Color = Color(0.16, 0.62, 0.36).lerp(Color(0.72, 0.58, 0.20), t)
			var rad: float = cell * (0.42 - t * 0.13)
			c.draw_circle(ctr, rad, body)
			c.draw_arc(ctr, rad, 0, TAU, 24, Color(0.08, 0.30, 0.18, 0.8), 2.5, true)
			# diamond marking down the back
			if i % 2 == 0:
				c.draw_polygon(PackedVector2Array([
					ctr + Vector2(0, -rad * 0.55), ctr + Vector2(rad * 0.42, 0),
					ctr + Vector2(0, rad * 0.55), ctr + Vector2(-rad * 0.42, 0)]),
					PackedColorArray([Color(0.95, 0.80, 0.35, 0.9)]))
	_draw_head(c)
	# storm sheet over everything except the head glow + echo
	if phase == PH_STORM:
		rrect(c, board, 24, Color(0.85, 0.62, 0.32, 0.42))
		_draw_head(c)
		_draw_echo(c)
	elif phase == PH_WARN:
		rrect(c, board, 24, Color(0.85, 0.62, 0.32, 0.14 + 0.08 * sin(time_alive * 9.0)))
	# wind-blown sand streaks
	var streak_col := Color(1.0, 0.85, 0.55, 0.55 if phase == PH_STORM else 0.35)
	for s in sand_streaks:
		var p: Vector2 = s["p"]
		c.draw_line(p, p + Vector2(float(s["len"]), -6.0), streak_col, 3.5, true)
	# storm countdown bar under the board
	var bar_y: float = origin.y + cell * ROWS + 26.0
	rrect(c, Rect2(W() / 2 - 240, bar_y, 480, 16), 8, Color(0, 0, 0, 0.40))
	var frac: float = 0.0
	var bar_col := accent2()
	if phase == PH_CALM:
		frac = clampf(phase_timer / _calm_time(), 0.0, 1.0)
	elif phase == PH_WARN:
		frac = clampf(phase_timer / 1.5, 0.0, 1.0)
		bar_col = Color(1.0, 0.62, 0.30)
	else:
		frac = clampf(phase_timer / _storm_time(), 0.0, 1.0)
		bar_col = Color(1.0, 0.45, 0.35)
	if frac > 0.02:
		rrect(c, Rect2(W() / 2 - 237, bar_y + 3, 474.0 * frac, 10), 5, bar_col)

func _draw_food(c: Control) -> void:
	var ctr := _center(food)
	var bob: float = sin(time_alive * 5.0) * 3.0
	ctr.y += bob
	if food_golden:
		# golden fig: plump teardrop with a leaf
		c.draw_circle(ctr, cell * 0.40, Color(1.0, 0.78, 0.20, 0.30))
		c.draw_polygon(PackedVector2Array([
			ctr + Vector2(0, -cell * 0.34), ctr + Vector2(cell * 0.30, -cell * 0.02),
			ctr + Vector2(cell * 0.22, cell * 0.34), ctr + Vector2(-cell * 0.22, cell * 0.34),
			ctr + Vector2(-cell * 0.30, -cell * 0.02)]),
			PackedColorArray([Color(0.98, 0.72, 0.16)]))
		c.draw_circle(ctr + Vector2(-cell * 0.10, cell * 0.02), cell * 0.11, Color(1.0, 0.92, 0.55))
		c.draw_polygon(PackedVector2Array([
			ctr + Vector2(0, -cell * 0.32), ctr + Vector2(cell * 0.30, -cell * 0.52),
			ctr + Vector2(cell * 0.06, -cell * 0.22)]),
			PackedColorArray([Color(0.30, 0.80, 0.40)]))
	else:
		# sun beetle: shell, wing split, legs, glint
		c.draw_circle(ctr, cell * 0.42, Color(1.0, 0.80, 0.30, 0.28))
		for k in 3:
			var ly: float = ctr.y - cell * 0.20 + float(k) * cell * 0.20
			var wig: float = sin(time_alive * 10.0 + float(k) * 2.0) * 3.0
			c.draw_line(Vector2(ctr.x - cell * 0.22, ly), Vector2(ctr.x - cell * 0.44, ly + wig),
				Color(0.30, 0.18, 0.08), 4.0, true)
			c.draw_line(Vector2(ctr.x + cell * 0.22, ly), Vector2(ctr.x + cell * 0.44, ly - wig),
				Color(0.30, 0.18, 0.08), 4.0, true)
		c.draw_circle(ctr, cell * 0.30, Color(0.85, 0.45, 0.12))
		c.draw_circle(ctr + Vector2(0, -cell * 0.30), cell * 0.15, Color(0.45, 0.24, 0.10))
		c.draw_line(ctr + Vector2(0, -cell * 0.26), ctr + Vector2(0, cell * 0.28),
			Color(0.35, 0.18, 0.06), 3.5, true)
		c.draw_circle(ctr + Vector2(-cell * 0.12, -cell * 0.10), cell * 0.09, Color(1.0, 0.90, 0.55))

func _draw_head(c: Control) -> void:
	var ctr := _center(snake[0])
	var fwd := Vector2(dir)
	var side := Vector2(-fwd.y, fwd.x)
	if phase == PH_STORM:
		c.draw_circle(ctr, cell * 0.78, Color(1.0, 0.85, 0.45, 0.30))
	# forked tongue flicking ahead
	var flick: float = 0.7 + 0.3 * sin(time_alive * 9.0)
	var tongue_base: Vector2 = ctr + fwd * cell * 0.40
	var tongue_tip: Vector2 = ctr + fwd * cell * (0.40 + 0.30 * flick)
	c.draw_line(tongue_base, tongue_tip, Color(0.95, 0.30, 0.35), 4.0, true)
	c.draw_line(tongue_tip, tongue_tip + (fwd * 0.7 + side * 0.7) * cell * 0.16,
		Color(0.95, 0.30, 0.35), 3.0, true)
	c.draw_line(tongue_tip, tongue_tip + (fwd * 0.7 - side * 0.7) * cell * 0.16,
		Color(0.95, 0.30, 0.35), 3.0, true)
	# broad viper head with brow horns
	c.draw_circle(ctr, cell * 0.46, Color(0.20, 0.70, 0.40))
	c.draw_arc(ctr, cell * 0.46, 0, TAU, 28, Color(0.08, 0.34, 0.20), 3.0, true)
	c.draw_polygon(PackedVector2Array([
		ctr + fwd * cell * 0.10, ctr + side * cell * 0.30 - fwd * cell * 0.05,
		ctr - fwd * cell * 0.28, ctr - side * cell * 0.30 - fwd * cell * 0.05]),
		PackedColorArray([Color(0.95, 0.80, 0.35, 0.85)]))
	for sgn in [-1.0, 1.0]:
		var eye: Vector2 = ctr + fwd * cell * 0.16 + side * sgn * cell * 0.22
		# horned brow spike above each eye
		c.draw_polygon(PackedVector2Array([
			eye - fwd * cell * 0.05, eye + side * sgn * cell * 0.16 - fwd * cell * 0.22,
			eye + fwd * cell * 0.14]),
			PackedColorArray([Color(0.85, 0.68, 0.30)]))
		c.draw_circle(eye, cell * 0.13, Color(1.0, 0.85, 0.30))
		c.draw_line(eye - fwd * cell * 0.09, eye + fwd * cell * 0.09,
			Color(0.10, 0.08, 0.05), 3.5, true)

func _draw_echo(c: Control) -> void:
	# echo compass: a pulsing ring + arrow from the head toward hidden food
	var ctr := _center(snake[0])
	var to_food: Vector2 = _center(food) - ctr
	if to_food.length() < 4.0:
		return
	var ang: float = to_food.angle()
	var pulse: float = 1.0 - clampf(echo_timer / 0.9, 0.0, 1.0)
	c.draw_arc(ctr, cell * (0.7 + pulse * 1.5), 0, TAU, 36,
		Color(1.0, 0.92, 0.60, 0.55 * (1.0 - pulse)), 3.5, true)
	var arrow_a: float = 0.35 + 0.65 * pulse
	var tip: Vector2 = ctr + Vector2(cos(ang), sin(ang)) * cell * 1.55
	var back: Vector2 = ctr + Vector2(cos(ang), sin(ang)) * cell * 0.85
	c.draw_line(back, tip, Color(1.0, 0.92, 0.60, arrow_a), 6.0, true)
	for sgn in [-1.0, 1.0]:
		var wing_ang: float = ang + PI + sgn * 0.55
		c.draw_line(tip, tip + Vector2(cos(wing_ang), sin(wing_ang)) * cell * 0.42,
			Color(1.0, 0.92, 0.60, arrow_a), 6.0, true)

func _bfs_first_step(target: Vector2i) -> Vector2i:
	var blocked: Dictionary = {}
	for p in rocks:
		blocked[p] = true
	var body_lim: int = snake.size() if grow_pending > 0 else snake.size() - 1
	for i in range(1, body_lim):
		blocked[snake[i]] = true
	var prev: Dictionary = {}
	var queue: Array[Vector2i] = [snake[0]]
	prev[snake[0]] = snake[0]
	while not queue.is_empty():
		var cur: Vector2i = queue.pop_front()
		if cur == target:
			break
		for d in DIRS:
			if cur == snake[0] and d == -dir:
				continue
			var np: Vector2i = cur + d
			if np.x < 0 or np.y < 0 or np.x >= COLS or np.y >= ROWS:
				continue
			if prev.has(np) or blocked.has(np):
				continue
			prev[np] = cur
			queue.append(np)
	if not prev.has(target):
		return Vector2i.ZERO
	var cur2: Vector2i = target
	while prev[cur2] != snake[0]:
		cur2 = prev[cur2]
		if cur2 == snake[0]:
			return Vector2i.ZERO
	return cur2 - snake[0]

func _flood_count(start: Vector2i) -> int:
	var blocked: Dictionary = {}
	for p in rocks:
		blocked[p] = true
	for i in range(1, snake.size()):
		blocked[snake[i]] = true
	var seen: Dictionary = {start: true}
	var queue: Array[Vector2i] = [start]
	var count: int = 0
	while not queue.is_empty() and count < 110:
		var cur: Vector2i = queue.pop_front()
		count += 1
		for d in DIRS:
			var np: Vector2i = cur + d
			if np.x < 0 or np.y < 0 or np.x >= COLS or np.y >= ROWS:
				continue
			if seen.has(np) or blocked.has(np):
				continue
			seen[np] = true
			queue.append(np)
	return count

func selftest_step(_i: int) -> void:
	# bot: BFS to the food (the echo compass tells a human the same bearing),
	# with a flood-fill survival fallback when the path is blocked
	var step: Vector2i = _bfs_first_step(food)
	if step != Vector2i.ZERO:
		# refuse a step that walks into a tiny pocket
		var np: Vector2i = snake[0] + step
		if _flood_count(np) >= snake.size() + 4 or np == food:
			_set_dir(step)
			return
	var best := dir
	var best_space: int = -1
	for d in DIRS:
		if d == -dir:
			continue
		var np2: Vector2i = snake[0] + d
		if np2.x < 0 or np2.y < 0 or np2.x >= COLS or np2.y >= ROWS:
			continue
		if np2 in rocks or np2 in snake:
			continue
		var space: int = _flood_count(np2)
		if space > best_space:
			best_space = space
			best = d
	_set_dir(best)

# Menu motif (extracted verbatim from core draw_menu_art, "desertviper" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	# horned viper coiled on a dune, beetle ahead, storm streaks above
	var dv_sun := center + Vector2(104, -104)
	c.draw_circle(dv_sun, 52.0, Color(1.0, 0.72, 0.22, 0.28))
	c.draw_circle(dv_sun, 34.0, Color(1.0, 0.80, 0.32))
	c.draw_circle(dv_sun + Vector2(-10, -10), 11.0, Color(1.0, 0.92, 0.58))
	for dv_i in 8:
		var dv_a: float = float(dv_i) * TAU / 8.0 + time_alive * 0.25
		c.draw_line(dv_sun + Vector2(cos(dv_a), sin(dv_a)) * 44.0,
			dv_sun + Vector2(cos(dv_a), sin(dv_a)) * 58.0,
			Color(1.0, 0.78, 0.30, 0.8), 5.0, true)
	# layered dunes
	c.draw_polygon(PackedVector2Array([
		center + Vector2(-168, 92), center + Vector2(-96, 40),
		center + Vector2(-8, 74), center + Vector2(84, 44),
		center + Vector2(168, 92), center + Vector2(168, 148),
		center + Vector2(-168, 148)]),
		PackedColorArray([Color(0.78, 0.54, 0.26)]))
	c.draw_polygon(PackedVector2Array([
		center + Vector2(-168, 122), center + Vector2(-70, 88),
		center + Vector2(36, 116), center + Vector2(168, 96),
		center + Vector2(168, 148), center + Vector2(-168, 148)]),
		PackedColorArray([Color(0.92, 0.68, 0.36)]))
	c.draw_polyline(PackedVector2Array([
		center + Vector2(-150, 128), center + Vector2(-60, 104),
		center + Vector2(40, 128), center + Vector2(150, 112)]),
		Color(0.62, 0.40, 0.18, 0.7), 4.0, true)
	# sandstorm streaks sweeping in from the left
	for dv_k in 5:
		var dv_y: float = -118.0 + float(dv_k) * 26.0
		var dv_off: float = fmod(time_alive * 130.0 + float(dv_k) * 67.0, 190.0)
		c.draw_line(center + Vector2(-168 + dv_off, dv_y),
			center + Vector2(-96 + dv_off, dv_y - 7),
			Color(1.0, 0.86, 0.56, 0.55), 5.0, true)
	# viper coils: two stacked loops with diamond markings
	var dv_coil := center + Vector2(-52, 88)
	c.draw_arc(dv_coil, 66.0, PI * 0.05, PI * 1.25, 36,
		Color(0.16, 0.62, 0.36), 30.0, true)
	c.draw_arc(dv_coil + Vector2(4, -16), 44.0, PI * 0.95, PI * 2.15, 32,
		Color(0.20, 0.70, 0.40), 26.0, true)
	for dv_d in 5:
		var dv_da: float = PI * (0.18 + float(dv_d) * 0.24)
		var dv_dp: Vector2 = dv_coil + Vector2(cos(dv_da), sin(dv_da)) * 66.0
		c.draw_polygon(PackedVector2Array([
			dv_dp + Vector2(0, -11), dv_dp + Vector2(8, 0),
			dv_dp + Vector2(0, 11), dv_dp + Vector2(-8, 0)]),
			PackedColorArray([Color(0.95, 0.80, 0.35)]))
	# tail tip curling out of the coil, rattle beads
	var dv_tail := PackedVector2Array([
		dv_coil + Vector2(58, 26), dv_coil + Vector2(92, 40),
		dv_coil + Vector2(116, 28)])
	c.draw_polyline(dv_tail, Color(0.72, 0.58, 0.20), 15.0, true)
	for dv_b in 3:
		c.draw_circle(dv_coil + Vector2(120 + float(dv_b) * 13.0,
			24 - float(dv_b) * 5.0), 8.0 - float(dv_b) * 1.5,
			Color(0.85, 0.68, 0.30))
	# rising neck in an S-curve up to the head
	var dv_neck := PackedVector2Array()
	for dv_n in 17:
		var dv_t: float = float(dv_n) / 16.0
		dv_neck.append(center + Vector2(
			-58.0 + sin(dv_t * 4.4) * 20.0 + dv_t * 16.0,
			74.0 - dv_t * 138.0))
	c.draw_polyline(dv_neck, Color(0.20, 0.70, 0.40), 30.0, true)
	c.draw_polyline(dv_neck, Color(0.30, 0.82, 0.48), 17.0, true)
	for dv_m in 4:
		var dv_mp: Vector2 = dv_neck[3 + dv_m * 3]
		c.draw_polygon(PackedVector2Array([
			dv_mp + Vector2(0, -10), dv_mp + Vector2(7, 0),
			dv_mp + Vector2(0, 10), dv_mp + Vector2(-7, 0)]),
			PackedColorArray([Color(0.95, 0.80, 0.35)]))
	# horned head, tongue flicking toward the beetle
	var dv_head := center + Vector2(-40, -72)
	var dv_flick: float = 0.7 + 0.3 * sin(time_alive * 9.0)
	c.draw_line(dv_head + Vector2(24, 4),
		dv_head + Vector2(24 + 30.0 * dv_flick, 2),
		Color(0.95, 0.30, 0.35), 5.0, true)
	c.draw_line(dv_head + Vector2(24 + 30.0 * dv_flick, 2),
		dv_head + Vector2(38 + 30.0 * dv_flick, -8),
		Color(0.95, 0.30, 0.35), 3.5, true)
	c.draw_line(dv_head + Vector2(24 + 30.0 * dv_flick, 2),
		dv_head + Vector2(38 + 30.0 * dv_flick, 12),
		Color(0.95, 0.30, 0.35), 3.5, true)
	c.draw_circle(dv_head, 30.0, Color(0.20, 0.70, 0.40))
	c.draw_arc(dv_head, 30.0, 0, TAU, 32, Color(0.08, 0.34, 0.20), 3.5, true)
	c.draw_polygon(PackedVector2Array([
		dv_head + Vector2(8, -4), dv_head + Vector2(-4, -22),
		dv_head + Vector2(-22, -2), dv_head + Vector2(-4, 14)]),
		PackedColorArray([Color(0.95, 0.80, 0.35, 0.9)]))
	c.draw_polygon(PackedVector2Array([
		dv_head + Vector2(2, -24), dv_head + Vector2(14, -44),
		dv_head + Vector2(18, -20)]),
		PackedColorArray([Color(0.85, 0.68, 0.30)]))
	c.draw_circle(dv_head + Vector2(12, -8), 8.5, Color(1.0, 0.85, 0.30))
	c.draw_line(dv_head + Vector2(12, -15), dv_head + Vector2(12, -1),
		Color(0.10, 0.08, 0.05), 4.0, true)
	# sun beetle waiting on the sand, echo chevrons pointing to it
	var dv_beetle := center + Vector2(96, 62)
	for dv_ch in 2:
		var dv_cx: float = 26.0 + float(dv_ch) * 26.0
		var dv_ca: float = 0.45 + 0.4 * sin(time_alive * 5.0 - float(dv_ch))
		c.draw_polyline(PackedVector2Array([
			center + Vector2(dv_cx, 6), center + Vector2(dv_cx + 16, 22),
			center + Vector2(dv_cx, 38)]),
			Color(1.0, 0.92, 0.60, dv_ca), 6.0, true)
	c.draw_circle(dv_beetle, 34.0, Color(1.0, 0.80, 0.30, 0.30))
	for dv_l in 3:
		var dv_ly: float = dv_beetle.y - 14.0 + float(dv_l) * 14.0
		c.draw_line(Vector2(dv_beetle.x - 16, dv_ly),
			Vector2(dv_beetle.x - 34, dv_ly + 6), Color(0.30, 0.18, 0.08), 5.0, true)
		c.draw_line(Vector2(dv_beetle.x + 16, dv_ly),
			Vector2(dv_beetle.x + 34, dv_ly + 6), Color(0.30, 0.18, 0.08), 5.0, true)
	c.draw_circle(dv_beetle, 24.0, Color(0.85, 0.45, 0.12))
	c.draw_circle(dv_beetle + Vector2(0, -24), 12.0, Color(0.45, 0.24, 0.10))
	c.draw_line(dv_beetle + Vector2(0, -20), dv_beetle + Vector2(0, 22),
		Color(0.35, 0.18, 0.06), 4.0, true)
	c.draw_circle(dv_beetle + Vector2(-9, -8), 7.0, Color(1.0, 0.90, 0.55))
	# small cactus and rocks at the edges
	var dv_cactus := center + Vector2(-142, 66)
	rrect(c, Rect2(dv_cactus + Vector2(-10, -52), Vector2(20, 76)), 10,
		Color(0.22, 0.58, 0.34))
	rrect(c, Rect2(dv_cactus + Vector2(-28, -34), Vector2(20, 34)), 8,
		Color(0.22, 0.58, 0.34))
	rrect(c, Rect2(dv_cactus + Vector2(14, -24), Vector2(16, 28)), 8,
		Color(0.26, 0.64, 0.38))
	c.draw_circle(dv_cactus + Vector2(0, -58), 7.0, Color(0.95, 0.45, 0.55))
	c.draw_polygon(PackedVector2Array([
		center + Vector2(122, 128), center + Vector2(140, 104),
		center + Vector2(162, 128)]),
		PackedColorArray([Color(0.48, 0.38, 0.32)]))
