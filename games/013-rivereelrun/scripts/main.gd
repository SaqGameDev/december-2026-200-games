# River Eel Run — snake in a living river. Marked current channels sweep
# the eel sideways on a telegraphed timer; fish eaten head-on against the
# flow score double. Golden fish, rocks and reeds, rising speed.
extends "res://scripts/core.gd"

const COLS := 15
const ROWS := 20
var snake: Array[Vector2i] = []
var dir := Vector2i(0, -1)
var next_dir := Vector2i(0, -1)
var fish := Vector2i(7, 9)
var fish_golden: bool = false
var golden_timer: float = 0.0
var fish_spawned: int = 0
var rocks: Array[Vector2i] = []
var reeds: Array[Vector2i] = []
var channels: Array = []        # {row, flow} — 2-row bands, flow = +1 / -1
var cell: float = 44.0
var origin := Vector2.ZERO
var step_timer: float = 0.0
var base_interval: float = 0.20
var eaten: int = 0
var goal: int = 10
var in_current: bool = false
var current_flow: int = 0
var drift_timer: float = 0.0
var drift_interval: float = 3.0
var drift_warned: bool = false
var swipe_start := Vector2.ZERO

func game_config() -> Dictionary:
	return {
		"title": "River Eel Run",
		"subtitle": "Ride the currents. Hunt against the flow.",
		"howto": "Swipe to steer, or tap toward\nwhere to go. Eat the goal number\nof fish to clear the stretch.\n\nBright bands are currents. Stay in\none and it pushes you sideways\n— arrows flash first. It never\npushes you into danger.\n\nSwim against the flow for double\npoints. Every 5th fish is golden\n(300) but fades. Banks, rocks,\nreeds and your tail end the run.",
		"hint": "Swipe to steer — currents push sideways!",
		"motif": "snake",
		"has_levels": true,
		"bg_top": Color(0.02, 0.16, 0.22), "bg_bot": Color(0.03, 0.30, 0.34),
		"accent": Color(1.0, 0.76, 0.30), "accent2": Color(0.35, 0.95, 0.75),
		"panel": Color(0.03, 0.20, 0.26, 0.94),
	}

func _layout() -> void:
	cell = minf((W() - 44.0) / COLS, (H() - 330.0) / ROWS)
	origin = Vector2((W() - cell * COLS) / 2.0, 168.0)

func reset_game() -> void:
	_layout()
	snake = [Vector2i(7, 15), Vector2i(7, 16), Vector2i(7, 17), Vector2i(7, 18)]
	dir = Vector2i(0, -1)
	next_dir = dir
	eaten = 0
	goal = mini(8 + level * 2, 28)  # cap: 58 fish = ~62-long eel on a 300-cell river at 10 steps/s, one-hit death (Pass 10)
	base_interval = maxf(0.115, 0.205 - level * 0.008)
	drift_interval = maxf(2.0, 3.2 - level * 0.12)
	step_timer = 0.0
	in_current = false
	current_flow = 0
	drift_timer = 0.0
	drift_warned = false
	fish_spawned = 1
	fish = Vector2i(7, 9)
	fish_golden = false
	golden_timer = 0.0
	_build_channels()
	_place_obstacles()

func _build_channels() -> void:
	channels.clear()
	var r := RandomNumberGenerator.new()
	r.seed = 4100 + level * 131
	var want: int = mini(2 + (level - 1) / 2, 4)
	var first_flow: int = 1 if r.randf() < 0.5 else -1
	var guard: int = 0
	while channels.size() < want and guard < 300:
		guard += 1
		var row: int = r.randi_range(1, ROWS - 3)
		if row + 1 >= 14 and row <= 18:
			continue  # keep the spawn stretch calm
		var clash: bool = false
		for ch in channels:
			if absi(row - int(ch["row"])) < 4:
				clash = true
		if clash:
			continue
		var flow: int = first_flow if channels.size() % 2 == 0 else -first_flow
		channels.append({"row": row, "flow": flow})
	if channels.is_empty():
		channels = [{"row": 3, "flow": 1}, {"row": 8, "flow": -1}]

func _place_obstacles() -> void:
	rocks.clear()
	reeds.clear()
	var rock_count: int = mini(3 + level, 14)
	var reed_count: int = mini(2 + level, 10)
	var guard: int = 0
	while rocks.size() < rock_count and guard < 500:
		guard += 1
		var p := Vector2i(rng.randi_range(0, COLS - 1), rng.randi_range(0, ROWS - 1))
		if p.x == 7 or p in snake or p in rocks or p in reeds or p == fish:
			continue
		rocks.append(p)
	guard = 0
	while reeds.size() < reed_count and guard < 500:
		guard += 1
		var p := Vector2i(rng.randi_range(0, COLS - 1), rng.randi_range(0, ROWS - 1))
		if p.x == 7 or p in snake or p in rocks or p in reeds or p == fish:
			continue
		reeds.append(p)

func _flow_at(p: Vector2i) -> int:
	for ch in channels:
		var row: int = int(ch["row"])
		if p.y >= row and p.y <= row + 1:
			return int(ch["flow"])
	return 0

func _place_fish() -> void:
	fish_spawned += 1
	fish_golden = fish_spawned % 5 == 0
	golden_timer = 8.0 if fish_golden else 0.0
	for tries in 300:
		var p: Vector2i
		if rng.randf() < 0.45 and channels.size() > 0:
			# tempt the eel into the current, where double points live
			var ch: Dictionary = channels[rng.randi_range(0, channels.size() - 1)]
			p = Vector2i(rng.randi_range(0, COLS - 1), int(ch["row"]) + rng.randi_range(0, 1))
		else:
			p = Vector2i(rng.randi_range(0, COLS - 1), rng.randi_range(0, ROWS - 1))
		if p in snake or p in rocks or p in reeds:
			continue
		fish = p
		if fish_golden:
			popup(_center(fish), "GOLDEN FISH!", accent())
			sfx("levelup", 1.3)
		return

func _center(p: Vector2i) -> Vector2:
	return origin + Vector2((p.x + 0.5) * cell, (p.y + 0.5) * cell)

func _set_dir(d: Vector2i) -> void:
	if d != -dir and d != Vector2i.ZERO:
		next_dir = d

func press(pos: Vector2) -> void:
	swipe_start = pos
	if snake.is_empty():
		return
	var delta := pos - _center(snake[0])
	if delta.length() > 60.0:
		if absf(delta.x) > absf(delta.y):
			_set_dir(Vector2i(1 if delta.x > 0 else -1, 0))
		else:
			_set_dir(Vector2i(0, 1 if delta.y > 0 else -1))

func release(_pos: Vector2) -> void:
	pass

func drag(pos: Vector2, _rel: Vector2) -> void:
	var delta := pos - swipe_start
	if delta.length() > 46.0:
		if absf(delta.x) > absf(delta.y):
			_set_dir(Vector2i(1 if delta.x > 0 else -1, 0))
		else:
			_set_dir(Vector2i(0, 1 if delta.y > 0 else -1))
		swipe_start = pos

func _step_interval() -> float:
	return maxf(0.10, base_interval - float(eaten) * 0.003)

func tick_game(delta: float) -> void:
	if fish_golden:
		golden_timer -= delta
		if golden_timer <= 0.0:
			fish_golden = false
			popup(_center(fish), "it faded…", Color(1, 1, 1, 0.8))
	step_timer += delta
	while step_timer >= _step_interval():
		step_timer -= _step_interval()
		dir = next_dir
		_try_move(snake[0] + dir, false)
		if state != ST_PLAYING:
			return
	if in_current:
		drift_timer += delta
		if drift_timer >= drift_interval - 0.7 and not drift_warned:
			drift_warned = true
			buzz(15)
		if drift_timer >= drift_interval:
			drift_timer = 0.0
			drift_warned = false
			_drift()

func _is_lethal(p: Vector2i) -> bool:
	if p.x < 0 or p.y < 0 or p.x >= COLS or p.y >= ROWS:
		return true
	if p in rocks or p in reeds:
		return true
	var limit: int = snake.size() if p == fish else snake.size() - 1
	for i in limit:
		if snake[i] == p:
			return true
	return false

func _drift() -> void:
	var dest: Vector2i = snake[0] + Vector2i(current_flow, 0)
	if _is_lethal(dest):
		# fair current: the eel braces against bank/rock/body instead of dying
		burst(_center(snake[0]), Color(0.65, 0.95, 1.0), 14, 200.0)
		popup(_center(snake[0]) + Vector2(0, -cell), "BRACED!", Color(0.75, 0.97, 1.0))
		sfx("bounce", 0.8)
		buzz(20)
		return
	popup(_center(snake[0]) + Vector2(0, -cell), "CURRENT!", accent2())
	burst(_center(snake[0]), Color(0.65, 0.95, 1.0), 16, 240.0)
	sfx("bounce", 1.35)
	buzz(25)
	_try_move(dest, true)

func _try_move(dest: Vector2i, via_drift: bool) -> void:
	if not via_drift and _is_lethal(dest):
		if dest.x < 0 or dest.y < 0 or dest.x >= COLS or dest.y >= ROWS:
			_die("You hit the riverbank.")
		elif dest in rocks:
			_die("You cracked into a rock.")
		elif dest in reeds:
			_die("You tangled in the reeds.")
		else:
			_die("You tangled into your own tail.")
		return
	var flow_before: int = _flow_at(snake[0])
	var eating: bool = dest == fish
	snake.push_front(dest)
	if eating:
		eaten += 1
		var flow_used: int = _flow_at(dest)
		if flow_used == 0:
			flow_used = flow_before
		var against: bool = not via_drift and flow_used != 0 and dir.y == 0 and dir.x == -flow_used
		var pts: int = 300 if fish_golden else 100
		if against:
			pts *= 2
			popup(_center(dest) + Vector2(0, -cell * 1.1), "AGAINST THE CURRENT x2!", accent())
			sfx("success", 1.15)
		add_score(pts, _center(dest), accent() if fish_golden or against else accent2())
		burst(_center(dest), accent() if fish_golden else Color(0.55, 0.9, 1.0), 22, 290.0)
		sfx("collect", 0.95 + float(eaten % 8) * 0.04)
		buzz(20)
		if eaten >= goal:
			add_score(250 + level * 50, Vector2(W() / 2.0, 150), accent())
			game_over(true, "All %d fish caught — the stretch is yours." % goal)
			return
		_place_fish()
	else:
		snake.pop_back()
	_update_current()

func _update_current() -> void:
	var f: int = _flow_at(snake[0])
	if f == 0:
		in_current = false
		current_flow = 0
		drift_timer = 0.0
		drift_warned = false
	elif not in_current or f != current_flow:
		in_current = true
		current_flow = f
		drift_timer = 0.0
		drift_warned = false
		popup(_center(snake[0]) + Vector2(0, -cell), "in the current!", Color(0.75, 0.97, 1.0))

func _die(msg: String) -> void:
	do_shake(10.0)
	burst(_center(snake[0]), Color(1, 0.5, 0.42), 30, 320.0)
	sfx("fail")
	game_over(false, msg + " Fish: %d / %d." % [eaten, goal])

func hud_text() -> String:
	return "Lv %d  •  Fish %d/%d" % [level, eaten, goal]

# ---------------------------------------------------------------- drawing
func draw_game(c: Control) -> void:
	_layout()
	_draw_info_bar(c)
	var board := Rect2(origin - Vector2(14, 14), Vector2(cell * COLS + 28, cell * ROWS + 28))
	rrect(c, board, 26, Color(0.76, 0.64, 0.42), Color(0.45, 0.36, 0.22), 3)  # sandy banks
	rrect(c, Rect2(origin - Vector2(4, 4), Vector2(cell * COLS + 8, cell * ROWS + 8)), 18,
		Color(0.04, 0.30, 0.40))
	for y in ROWS:
		for x in COLS:
			if (x + y) % 2 == 0:
				rrect(c, Rect2(origin + Vector2(x * cell + 2, y * cell + 2), Vector2(cell - 4, cell - 4)),
					8, Color(1, 1, 1, 0.04))
	_draw_channels(c)
	_draw_bubbles(c)
	for p in reeds:
		_draw_reeds(c, p)
	for p in rocks:
		_draw_rock(c, p)
	_draw_fish(c)
	_draw_eel(c)
	var legend_y: float = origin.y + cell * ROWS + 56.0
	dtext(c, "fish 100  •  golden 300  •  vs current x2",
		Vector2(W() / 2.0, legend_y), 26, Color(1, 1, 1, 0.85))

func _draw_info_bar(c: Control) -> void:
	rrect(c, Rect2(28, 98, W() - 56, 52), 24, panel_col(), Color(1, 1, 1, 0.20), 2)
	if in_current:
		var frac: float = clampf(drift_timer / drift_interval, 0.0, 1.0)
		var warn: bool = drift_timer >= drift_interval - 0.7
		var arrow: String = ">>>" if current_flow > 0 else "<<<"
		var colr := Color(1.0, 0.45, 0.38) if warn else accent2()
		dtext(c, "%s CURRENT PUSH %s" % [arrow, arrow], Vector2(W() / 2.0, 118), 27, colr)
		rrect(c, Rect2(60, 132, W() - 120, 10), 5, Color(1, 1, 1, 0.18))
		if frac > 0.01:
			rrect(c, Rect2(60, 132, (W() - 120) * frac, 10), 5, colr)
	elif fish_golden:
		dtext(c, "★ GOLDEN FISH — %ds left ★" % int(ceil(golden_timer)),
			Vector2(W() / 2.0, 124), 28, accent())
	else:
		dtext(c, "Swim against a current for double fish points",
			Vector2(W() / 2.0, 124), 26, Color(1, 1, 1, 0.9))

func _draw_channels(c: Control) -> void:
	var warn: bool = in_current and drift_timer >= drift_interval - 0.7
	for ch in channels:
		var row: int = int(ch["row"])
		var flow: int = int(ch["flow"])
		var band := Rect2(origin + Vector2(0, row * cell), Vector2(cell * COLS, cell * 2.0))
		var pulse: float = 0.5 + 0.5 * sin(time_alive * 3.0)
		var band_col := Color(0.30, 0.85, 0.95, 0.20 + pulse * 0.08)
		if warn and flow == current_flow and snake.size() > 0 and _flow_at(snake[0]) == flow:
			band_col = Color(1.0, 0.55, 0.40, 0.34 + pulse * 0.18)
		rrect(c, band, 12, band_col)
		c.draw_line(band.position, band.position + Vector2(band.size.x, 0), Color(0.7, 0.97, 1.0, 0.5), 2.5, true)
		c.draw_line(band.position + Vector2(0, band.size.y),
			band.position + Vector2(band.size.x, band.size.y), Color(0.7, 0.97, 1.0, 0.5), 2.5, true)
		# animated chevrons streaming in the flow direction
		var spacing: float = 76.0
		var off: float = fmod(time_alive * 110.0, spacing)
		var chev_col := Color(0.85, 0.99, 1.0, 0.75)
		if warn and flow == current_flow:
			chev_col = Color(1.0, 0.85, 0.70, 0.95)
		for lane in 2:
			var cy: float = band.position.y + cell * (0.5 + float(lane))
			var x: float = band.position.x - spacing + off + float(lane) * 38.0
			while x < band.position.x + band.size.x:
				var tip := Vector2(x + float(flow) * 15.0, cy)
				c.draw_polyline(PackedVector2Array([
					Vector2(x - float(flow) * 10.0, cy - 13.0), tip,
					Vector2(x - float(flow) * 10.0, cy + 13.0)]), chev_col, 5.0, true)
				x += spacing

func _draw_bubbles(c: Control) -> void:
	var bw: float = cell * COLS
	var bh: float = cell * ROWS
	for i in 18:
		var fx: float = fmod(float(i) * 0.371 + 0.13, 1.0)
		var rise: float = fmod(time_alive * (22.0 + float(i % 5) * 7.0) + float(i) * 97.0, bh)
		var p := origin + Vector2(fx * bw + sin(time_alive * 2.0 + float(i)) * 5.0, bh - rise)
		c.draw_arc(p, 3.5 + float(i % 3) * 1.6, 0, TAU, 14, Color(1, 1, 1, 0.20), 1.8, true)

func _draw_rock(c: Control, p: Vector2i) -> void:
	var ctr := _center(p)
	var pts := PackedVector2Array()
	for i in 7:
		var a: float = float(i) / 7.0 * TAU + float(p.x * 3 + p.y)
		pts.append(ctr + Vector2(cos(a), sin(a)) * cell * 0.44)
	c.draw_polygon(pts, PackedColorArray([Color(0.44, 0.48, 0.52)]))
	c.draw_circle(ctr + Vector2(-cell * 0.12, -cell * 0.14), cell * 0.13, Color(0.66, 0.70, 0.74))
	c.draw_line(ctr + Vector2(-cell * 0.2, cell * 0.18), ctr + Vector2(cell * 0.16, cell * 0.05),
		Color(0.28, 0.31, 0.35), 2.5, true)

func _draw_reeds(c: Control, p: Vector2i) -> void:
	var ctr := _center(p)
	var base := ctr + Vector2(0, cell * 0.42)
	c.draw_circle(base, cell * 0.30, Color(0.05, 0.35, 0.30, 0.55))
	for i in 5:
		var lean: float = (float(i) - 2.0) * 0.16 + sin(time_alive * 1.8 + float(p.x + i)) * 0.05
		var top := ctr + Vector2(lean * cell, -cell * (0.34 + float(i % 3) * 0.09))
		var mid := ctr + Vector2(lean * cell * 0.4 + (float(i) - 2.0) * cell * 0.09, 0)
		c.draw_polyline(PackedVector2Array([
			base + Vector2((float(i) - 2.0) * cell * 0.11, 0), mid, top]),
			Color(0.24, 0.72, 0.38), 4.5, true)
		if i == 1 or i == 3:
			rrect(c, Rect2(top - Vector2(4.5, 13), Vector2(9, 24)), 4, Color(0.48, 0.30, 0.16))

func _draw_fish(c: Control) -> void:
	var ctr := _center(fish)
	ctr.y += sin(time_alive * 3.2) * 3.0
	var flow: int = _flow_at(fish)
	var face: float = -float(flow) if flow != 0 else -1.0  # fish swim upstream
	var wag: float = sin(time_alive * 9.0) * cell * 0.10
	var body_col := accent() if fish_golden else Color(0.98, 0.55, 0.38)
	if fish_golden:
		var glow: float = 0.8 + sin(time_alive * 5.0) * 0.2
		c.draw_circle(ctr, cell * 0.85 * glow, Color(1.0, 0.78, 0.30, 0.20))
		for i in 3:
			var sp := ctr + Vector2(sin(time_alive * 3.0 + float(i) * 2.1),
				cos(time_alive * 2.6 + float(i) * 2.1)) * cell * 0.62
			c.draw_polygon(star_points(sp, 8.0, 3.5), PackedColorArray([Color(1, 0.92, 0.55)]))
	# tail
	c.draw_polygon(PackedVector2Array([
		ctr + Vector2(-face * cell * 0.30, 0),
		ctr + Vector2(-face * cell * 0.55, -cell * 0.26 + wag),
		ctr + Vector2(-face * cell * 0.55, cell * 0.26 + wag)]),
		PackedColorArray([body_col.darkened(0.18)]))
	# body
	var pts := PackedVector2Array()
	for i in 16:
		var a: float = float(i) / 16.0 * TAU
		pts.append(ctr + Vector2(cos(a) * cell * 0.40, sin(a) * cell * 0.26))
	c.draw_polygon(pts, PackedColorArray([body_col]))
	c.draw_polygon(PackedVector2Array([
		ctr + Vector2(-cell * 0.05, -cell * 0.22), ctr + Vector2(cell * 0.16, -cell * 0.40),
		ctr + Vector2(cell * 0.22, -cell * 0.18)]), PackedColorArray([body_col.darkened(0.22)]))
	for i in 2:
		var sx: float = ctr.x + face * cell * (0.02 + float(i) * 0.16)
		c.draw_arc(Vector2(sx, ctr.y), cell * 0.17, -1.1, 1.1, 12, Color(1, 1, 1, 0.55), 3.0, true)
	var eye := ctr + Vector2(face * cell * 0.24, -cell * 0.07)
	c.draw_circle(eye, cell * 0.075, Color.WHITE)
	c.draw_circle(eye + Vector2(face * 2.0, 0), cell * 0.04, Color(0.06, 0.08, 0.12))

func _draw_eel(c: Control) -> void:
	if snake.is_empty():
		return
	for i in range(snake.size() - 1, -1, -1):
		var ctr := _center(snake[i])
		var t: float = float(i) / float(maxi(snake.size() - 1, 1))
		var colr := accent2().lerp(Color(0.06, 0.42, 0.40), t)
		var r: float = cell * (0.44 - t * 0.15)
		# dorsal fin frill
		if i > 0 and i < snake.size() - 1:
			var sway: float = sin(time_alive * 7.0 - float(i) * 0.9) * 3.0
			c.draw_polygon(PackedVector2Array([
				ctr + Vector2(-r * 0.7, -r * 0.55), ctr + Vector2(sway, -r * 1.25),
				ctr + Vector2(r * 0.7, -r * 0.55)]),
				PackedColorArray([Color(0.55, 1.0, 0.80, 0.55)]))
		c.draw_circle(ctr, r, colr)
		c.draw_circle(ctr + Vector2(-r * 0.28, -r * 0.36), r * 0.34, Color(1, 1, 1, 0.30))
		if i % 2 == 0 and i > 0:
			c.draw_circle(ctr + Vector2(0, r * 0.42), r * 0.20, Color(1.0, 0.90, 0.55, 0.65))
	var head_ctr := _center(snake[0])
	var fwd := Vector2(dir)
	var side := fwd.rotated(PI / 2.0)
	# snout
	c.draw_circle(head_ctr + fwd * cell * 0.30, cell * 0.27, accent2().darkened(0.06))
	for s in [-1.0, 1.0]:
		var e: Vector2 = head_ctr + side * s * cell * 0.17 + fwd * cell * 0.16
		c.draw_circle(e, cell * 0.115, Color.WHITE)
		c.draw_circle(e + fwd * cell * 0.05, cell * 0.06, Color(0.04, 0.08, 0.10))
		c.draw_circle(head_ctr + fwd * cell * 0.48 + side * s * cell * 0.08,
			cell * 0.035, Color(0.05, 0.25, 0.24))
	if sin(time_alive * 2.4) > 0.82:
		c.draw_line(head_ctr + fwd * cell * 0.52,
			head_ctr + fwd * cell * 0.78, Color(1.0, 0.45, 0.55), 3.5, true)

# ---------------------------------------------------------------- bot
func selftest_step(_i: int) -> void:
	if snake.is_empty():
		return
	var head: Vector2i = snake[0]
	var options: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
	var best: Vector2i = dir
	var best_score: float = 1e18
	for d in options:
		if d == -dir:
			continue
		var n: Vector2i = head + d
		if _is_lethal(n):
			continue
		var res: Array = _bfs(n)  # [dist to fish, reachable cells]
		var dist: float = float(res[0])
		var reach: float = float(res[1])
		var sc: float = dist * 10.0 - minf(reach, 60.0) * 0.25
		if reach < float(snake.size()) + 5.0:
			sc += 500.0  # pocket trap
		var flow: int = _flow_at(n)
		if flow != 0:
			sc += 1.2  # mild preference for calm water
			var drift_dest: Vector2i = n + Vector2i(flow, 0)
			if not _is_lethal(drift_dest):
				var res2: Array = _bfs(drift_dest)
				if float(res2[1]) < float(snake.size()) + 5.0:
					sc += 120.0  # the push would strand us
		if sc < best_score:
			best_score = sc
			best = d
	_set_dir(best)

func _bfs(start: Vector2i) -> Array:
	# BFS over free cells; returns [distance to fish (999 if none), cells reached]
	var blocked := {}
	for p in rocks:
		blocked[p] = true
	for p in reeds:
		blocked[p] = true
	for i in snake.size() - 1:
		blocked[snake[i]] = true
	blocked.erase(start)
	var dist := {start: 0}
	var queue: Array[Vector2i] = [start]
	var qi: int = 0
	while qi < queue.size():
		var cur: Vector2i = queue[qi]
		qi += 1
		for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var n: Vector2i = cur + d
			if n.x < 0 or n.y < 0 or n.x >= COLS or n.y >= ROWS:
				continue
			if blocked.has(n) or dist.has(n):
				continue
			dist[n] = int(dist[cur]) + 1
			queue.append(n)
	var fd: int = int(dist.get(fish, 999))
	return [fd, dist.size()]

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
