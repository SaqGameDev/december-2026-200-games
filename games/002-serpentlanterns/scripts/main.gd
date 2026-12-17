# Serpent Lanterns — snake in the dark: your light radius shrinks over time,
# lanterns restore it. Collect lanterns, avoid walls, rocks and yourself.
extends "res://scripts/core.gd"

const COLS := 15
const ROWS := 21
var snake: Array[Vector2i] = []
var dir := Vector2i(0, -1)
var next_dir := Vector2i(0, -1)
var lantern := Vector2i(7, 5)
var rocks: Array[Vector2i] = []
var cell: float = 44.0
var origin := Vector2.ZERO
var step_timer: float = 0.0
var step_interval: float = 0.20
var light: float = 1.0        # 0..1, drains; lanterns refill
var lanterns_got: int = 0
var goal: int = 12
var swipe_start := Vector2.ZERO
var dead_flash: float = 0.0

func game_config() -> Dictionary:
	return {
		"title": "Serpent Lanterns",
		"subtitle": "Guide the serpent. Keep the light alive.",
		"howto": "Swipe, or tap in the direction you want to turn, to steer the serpent.\n\nThe garden is dark and your light is always fading. Eat lanterns to restore your light and grow longer.\n\nCollect the goal number of lanterns to finish the level. Rocks, walls and your own tail end the run.\n\nOver the early levels the serpent quickens, the light fades faster and more rocks appear.",
		"hint": "Swipe to steer — chase the lanterns!",
		"motif": "snake",
		"has_levels": true,
		"bg_top": Color(0.03, 0.10, 0.16), "bg_bot": Color(0.05, 0.20, 0.24),
		"accent": Color(1.0, 0.72, 0.28), "accent2": Color(0.40, 0.95, 0.70),
		"panel": Color(0.05, 0.16, 0.20, 0.94),
	}

func _layout() -> void:
	cell = minf((W() - 44.0) / COLS, (H() - 300.0) / ROWS)
	origin = Vector2((W() - cell * COLS) / 2.0, 190.0)

func reset_game() -> void:
	_layout()
	snake = [Vector2i(7, 14), Vector2i(7, 15), Vector2i(7, 16), Vector2i(7, 17)]
	dir = Vector2i(0, -1)
	next_dir = dir
	light = 1.0
	lanterns_got = 0
	goal = 10 + mini(level, 12)  # cap L12 (Pass 15: was L15)
	step_interval = maxf(0.105, 0.215 - level * 0.011)
	step_timer = 0.0
	dead_flash = 0.0
	rocks.clear()
	var rock_count := mini(4 + level * 2, 26)
	var guard := 0
	while rocks.size() < rock_count and guard < 400:
		guard += 1
		var p := Vector2i(rng.randi_range(0, COLS - 1), rng.randi_range(0, ROWS - 1))
		if p in snake or p in rocks or absi(p.x - 7) <= 1:
			continue
		rocks.append(p)
	_place_lantern()

func _place_lantern() -> void:
	for tries in 300:
		var p := Vector2i(rng.randi_range(0, COLS - 1), rng.randi_range(0, ROWS - 1))
		if p in snake or p in rocks:
			continue
		lantern = p
		return

func _center(p: Vector2i) -> Vector2:
	return origin + Vector2((p.x + 0.5) * cell, (p.y + 0.5) * cell)

func _set_dir(d: Vector2i) -> void:
	if d != -dir and d != Vector2i.ZERO:
		next_dir = d

func press(pos: Vector2) -> void:
	swipe_start = pos
	# tap steering: relative to head
	var head := _center(snake[0])
	var delta := pos - head
	if delta.length() > 60.0:
		if absf(delta.x) > absf(delta.y):
			_set_dir(Vector2i(1 if delta.x > 0 else -1, 0))
		else:
			_set_dir(Vector2i(0, 1 if delta.y > 0 else -1))

func drag(pos: Vector2, _rel: Vector2) -> void:
	var delta := pos - swipe_start
	if delta.length() > 46.0:
		if absf(delta.x) > absf(delta.y):
			_set_dir(Vector2i(1 if delta.x > 0 else -1, 0))
		else:
			_set_dir(Vector2i(0, 1 if delta.y > 0 else -1))
		swipe_start = pos

func tick_game(delta: float) -> void:
	light -= delta * (0.020 + mini(level, 10) * 0.0022)
	if light <= 0.0:
		light = 0.0
		_die("The light faded. Gather lanterns faster to keep the garden lit.")
		return
	step_timer += delta
	while step_timer >= step_interval:
		step_timer -= step_interval
		_step()
		if state != ST_PLAYING:
			return

func _step() -> void:
	dir = next_dir
	var head: Vector2i = snake[0] + dir
	if head.x < 0 or head.y < 0 or head.x >= COLS or head.y >= ROWS:
		_die("You struck the garden wall.")
		return
	if head in rocks:
		_die("You crashed into a rock.")
		return
	var eating := head == lantern
	var body_to_check := snake if eating else snake.slice(0, snake.size() - 1)
	if head in body_to_check:
		_die("You tangled into your own tail.")
		return
	snake.push_front(head)
	if eating:
		lanterns_got += 1
		light = minf(1.0, light + 0.34)
		add_score(100 + level * 10, _center(head), accent())
		burst(_center(head), accent(), 20, 280.0)
		sfx("collect", 0.95 + lanterns_got * 0.02)
		buzz(20)
		if lanterns_got >= goal:
			add_score(int(light * 500.0), Vector2(W() / 2, 150), accent2())
			game_over(true, "All %d lanterns lit with light to spare." % goal)
			return
		_place_lantern()
	else:
		snake.pop_back()

func _die(msg: String) -> void:
	dead_flash = 1.0
	do_shake(10.0)
	burst(_center(snake[0]), Color(1, 0.45, 0.4), 30, 320.0)
	game_over(false, msg + " Lanterns: %d / %d." % [lanterns_got, goal])

func hud_text() -> String:
	return "Level %d  •  ✦ %d/%d" % [level, lanterns_got, goal]

func draw_game(c: Control) -> void:
	_layout()
	# light meter
	rrect(c, Rect2(28, 100, W() - 56, 40), 20, panel_col(), Color(1, 1, 1, 0.20), 2)
	var frac := clampf(light, 0.0, 1.0)
	var lc := Color(1.0, 0.72, 0.28) if frac > 0.3 else Color(1.0, 0.4, 0.35)
	if frac > 0.01:
		rrect(c, Rect2(36, 108, (W() - 72) * frac, 24), 12, lc)
	rrect(c, Rect2(W() / 2 - 52, 104, 104, 32), 16, Color(0.98, 0.94, 0.80, 0.94))
	dtext(c, "LIGHT", Vector2(W() / 2, 120), 26, Color(0.1, 0.1, 0.16))
	# board
	rrect(c, Rect2(origin - Vector2(12, 12), Vector2(cell * COLS + 24, cell * ROWS + 24)), 24,
		Color(0.04, 0.13, 0.16, 0.92), Color(0.4, 0.95, 0.7, 0.35), 2)
	for y in ROWS:
		for x in COLS:
			if (x + y) % 2 == 0:
				rrect(c, Rect2(origin + Vector2(x * cell + 2, y * cell + 2), Vector2(cell - 4, cell - 4)), 8, Color(1, 1, 1, 0.035))
	# rocks
	for p in rocks:
		var ctr := _center(p)
		var pts := PackedVector2Array()
		for i in 7:
			var a := float(i) / 7.0 * TAU + float(p.x * 3 + p.y)
			pts.append(ctr + Vector2(cos(a), sin(a)) * cell * 0.44)
		c.draw_polygon(pts, PackedColorArray([Color(0.42, 0.46, 0.52)]))
		c.draw_circle(ctr + Vector2(-cell * 0.12, -cell * 0.14), cell * 0.13, Color(0.62, 0.66, 0.72))
	# lantern glow + body
	var lctr := _center(lantern)
	var glow := 0.75 + sin(time_alive * 4.0) * 0.25
	c.draw_circle(lctr, cell * 1.5 * glow, Color(1.0, 0.72, 0.28, 0.16))
	c.draw_circle(lctr, cell * 0.95 * glow, Color(1.0, 0.78, 0.35, 0.22))
	rrect(c, Rect2(lctr - Vector2(cell * 0.30, cell * 0.40), Vector2(cell * 0.60, cell * 0.80)), int(cell * 0.22),
		Color(1.0, 0.68, 0.22), Color(1, 0.95, 0.8), 2)
	c.draw_circle(lctr, cell * 0.17, Color(1, 0.96, 0.75))
	c.draw_line(lctr + Vector2(0, -cell * 0.40), lctr + Vector2(0, -cell * 0.58), Color(1, 0.9, 0.7), 3.0, true)
	# serpent (tail to head)
	for i in range(snake.size() - 1, -1, -1):
		var ctr := _center(snake[i])
		var t := float(i) / float(maxi(snake.size() - 1, 1))
		var colr := accent2().lerp(Color(0.10, 0.45, 0.38), t)
		var r := cell * (0.46 - t * 0.14)
		c.draw_circle(ctr, r, colr)
		c.draw_circle(ctr + Vector2(-r * 0.3, -r * 0.34), r * 0.34, Color(1, 1, 1, 0.28))
	var head_ctr := _center(snake[0])
	var eye_off := Vector2(dir).rotated(PI / 2.0) * cell * 0.17
	var fwd := Vector2(dir) * cell * 0.14
	for s in [-1.0, 1.0]:
		var e: Vector2 = head_ctr + eye_off * s + fwd
		c.draw_circle(e, cell * 0.115, Color.WHITE)
		c.draw_circle(e + Vector2(dir) * cell * 0.045, cell * 0.06, Color(0.05, 0.08, 0.12))
	# darkness vignette scaled by light (drawn as translucent frame rings)
	var dark := clampf(1.0 - light, 0.0, 1.0)
	if dark > 0.03:
		var board := Rect2(origin - Vector2(12, 12), Vector2(cell * COLS + 24, cell * ROWS + 24))
		for i in 5:
			var inset := float(i) * cell * 0.9
			var a := dark * 0.16 * float(5 - i) / 5.0
			c.draw_rect(Rect2(board.position + Vector2(inset, inset),
				board.size - Vector2(inset, inset) * 2.0), Color(0, 0, 0.02, a), false, cell * 0.9)

func selftest_step(_i: int) -> void:
	# steer toward lantern, avoiding immediate death when possible
	var head: Vector2i = snake[0]
	var options: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
	var best := dir
	var best_score := 1e9
	for d in options:
		if d == -dir:
			continue
		var n: Vector2i = head + d
		if n.x < 0 or n.y < 0 or n.x >= COLS or n.y >= ROWS or n in rocks or n in snake:
			continue
		var dist := float(absi(n.x - lantern.x) + absi(n.y - lantern.y))
		if dist < best_score:
			best_score = dist
			best = d
	_set_dir(best)

# Menu motif (extracted verbatim from core draw_menu_art, "snake" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	for i in 16:
		var t := float(i) / 15.0
		var p := center + Vector2(-88 + t * 168.0, sin(t * PI * 2.2) * 42.0)
		c.draw_circle(p, 13.0 + t * 11.0, accent2().lerp(accent(), t))
	c.draw_circle(center + Vector2(84, -6), 26, accent())
	c.draw_circle(center + Vector2(76, -14), 6, Color.WHITE)
	c.draw_circle(center + Vector2(92, -14), 6, Color.WHITE)
	rrect(c, Rect2(center + Vector2(-104, -92), Vector2(38, 52)), 14, Color(1, 0.70, 0.25), Color.WHITE, 3)
