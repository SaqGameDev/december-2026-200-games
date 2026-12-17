# Bath Bubble Ducklings — bubble shooter in a bubble bath.
# Match 3+ soap bubbles to pop them. Some bubbles hold a trapped
# duckling (you can see it inside): popping that bubble frees the
# duckling, which paddles straight across its row, popping every
# bubble it bumps into — including bubbles holding more ducklings,
# which then paddle off too. Free the quota before your shots run
# out or the foam creeps past the tub line.
extends "res://scripts/core.gd"

const COLS := 11
const ROWS := 14
const R := 30.0
const DX := 61.0
const DY := 53.0
const TOP_Y := 238.0
const SHOOTER := Vector2(360.0, 1078.0)
const SHOT_SPEED := 980.0
const DANGER_Y := 892.0

var grid: Dictionary = {}        # key -> type
var duck_cells: Dictionary = {}  # key -> true (duckling inside)
var descend: float = 0.0         # foam creep, px
var types: int = 4
var current: int = 0
var next_b: int = 1
var flying: Dictionary = {}
var aim_angle: float = -PI / 2.0
var aiming: bool = false
var shots: int = 0
var shots_limit: int = 28
var freed: int = 0
var quota: int = 8
var popped: int = 0
var paddlers: Array = []   # {p, dir, row, t, seed}
var falling: Array = []    # {p, v, type, duck, t}
var rings_fx: Array = []   # {p, t, col}
var preview_points: Array = []
var next_rect := Rect2(44.0, 972.0, 156.0, 140.0)
var last_say_t: float = -10.0
var seed_offset: int = 0
var bot_aiming: bool = false
var bot_cooldown: int = 0
var bubble_cols: Array[Color] = [Color(0.96, 0.45, 0.62),
	Color(0.25, 0.82, 0.68), Color(0.32, 0.66, 0.98),
	Color(0.66, 0.52, 0.96), Color(0.98, 0.66, 0.30)]

func game_config() -> Dictionary:
	return {
		"title": "Bath Bubble\nDucklings",
		"subtitle": "Pop bubbles. Free the ducklings.",
		"howto": "Drag to aim, release to shoot a soap bubble. Match 3 or more of a colour to pop them; bubbles cut off from the foam above splash down for bonus points. Tap the Next bubble to swap it.\n\nSome bubbles hold a trapped duckling — you can see it inside. Pop that bubble and the duckling paddles straight across its row, popping every bubble it bumps into. If it frees another duckling, that one paddles off too, so one good pop can clear the way ahead of it. Ducklings in bubbles that splash down are freed too.\n\nFree the duckling quota before your shots run out. Every few shots the foam creeps lower; if bubbles cross the tub line, bath time is over. Later levels add a fifth colour and need more ducklings.",
		"hint": "Pop bubbles, free the ducklings",
		"motif": "bathducklings",
		"has_levels": true,
		"bg_top": Color(0.10, 0.48, 0.60), "bg_bot": Color(0.62, 0.88, 0.90),
		"accent": Color(1.0, 0.78, 0.20), "accent2": Color(0.16, 0.72, 0.62),
		"panel": Color(0.05, 0.30, 0.40, 0.94),
	}

func _key(row: int, col: int) -> int:
	return row * 32 + col

func _row_of(k: int) -> int:
	return k / 32

func _col_of(k: int) -> int:
	return k % 32

func _cell_pos(row: int, col: int) -> Vector2:
	var off: float = DX * 0.5 if row % 2 == 1 else 0.0
	return Vector2(55.0 + off + float(col) * DX, TOP_Y + descend + float(row) * DY)

func _neighbours(row: int, col: int) -> Array:
	var out: Array = []
	var dirs: Array = [[0, -1], [0, 1], [-1, 0], [1, 0]]
	if row % 2 == 0:
		dirs += [[-1, -1], [1, -1]]
	else:
		dirs += [[-1, 1], [1, 1]]
	for d_v in dirs:
		var d: Array = d_v
		var r2: int = row + int(d[0])
		var c2: int = col + int(d[1])
		if r2 >= 0 and r2 < ROWS and c2 >= 0 and c2 < COLS:
			out.append(_key(r2, c2))
	return out

func _say(text: String, color: Color, y: float) -> void:
	if time_alive - last_say_t < 0.55:
		return
	last_say_t = time_alive
	# centre-clamped anchor; dark text reads on the pale bath water
	popup(Vector2(360.0, y), text, color)

func reset_game() -> void:
	grid.clear()
	duck_cells.clear()
	flying.clear()
	paddlers.clear()
	falling.clear()
	rings_fx.clear()
	descend = 0.0
	shots = 0
	freed = 0
	popped = 0
	last_say_t = -10.0
	bot_aiming = false
	bot_cooldown = 0
	aiming = false
	aim_angle = -PI / 2.0
	types = 4 if level <= 3 else 5
	# Patch 14: cap 16 -> 18 alongside splash-down freeing
	# (bot won 8/8 at cap in 4-10 of 32 shots after the fix).
	quota = mini(18, 9 + level)
	shots_limit = 26 + mini(level, 6)
	var r := RandomNumberGenerator.new()
	r.seed = 17303 + level * 104729 + seed_offset * 31337
	var start_rows: int = mini(7, 5 + level)
	for row in start_rows:
		var cur: int = r.randi_range(0, types - 1)
		for col in COLS:
			if row >= 3 and r.randf() < 0.16:
				continue
			if r.randf() < 0.45:
				cur = r.randi_range(0, types - 1)
			grid[_key(row, col)] = cur
	# Trap ducklings in scattered bubbles, spread across rows so a
	# paddling duckling has a row worth clearing.
	var keys: Array = grid.keys()
	for i in range(keys.size() - 1, 0, -1):  # seeded shuffle (Patch Pass 4)
		var j := r.randi_range(0, i)
		var tmp = keys[i]; keys[i] = keys[j]; keys[j] = tmp
	var want_ducks: int = quota + 3
	var placed: int = 0
	var used_rows: Dictionary = {}
	for pass_i in 2:
		for k_v in keys:
			if placed >= want_ducks:
				break
			var k: int = int(k_v)
			if duck_cells.has(k):
				continue
			if pass_i == 0 and used_rows.has(_row_of(k)):
				continue
			duck_cells[k] = true
			used_rows[_row_of(k)] = true
			placed += 1
	current = _pick_bubble()
	next_b = _pick_bubble()
	_update_preview()

func _pick_bubble() -> int:
	var present: Array = []
	for k_v in grid.keys():
		var t: int = int(grid[k_v])
		if not present.has(t):
			present.append(t)
	if not present.is_empty() and rng.randf() < 0.92:
		return int(present[rng.randi_range(0, present.size() - 1)])
	return rng.randi_range(0, types - 1)

func _cluster_of(g: Dictionary, start: int) -> Array:
	var t: int = int(g[start])
	var seen: Dictionary = {start: true}
	var stack: Array = [start]
	var out: Array = []
	while not stack.is_empty():
		var k: int = int(stack.pop_back())
		out.append(k)
		for n_v in _neighbours(_row_of(k), _col_of(k)):
			var n: int = int(n_v)
			if g.has(n) and int(g[n]) == t and not seen.has(n):
				seen[n] = true
				stack.append(n)
	return out

func _anchored(g: Dictionary) -> Dictionary:
	var seen: Dictionary = {}
	var stack: Array = []
	for k_v in g.keys():
		if _row_of(int(k_v)) == 0:
			seen[int(k_v)] = true
			stack.append(int(k_v))
	while not stack.is_empty():
		var k: int = int(stack.pop_back())
		for n_v in _neighbours(_row_of(k), _col_of(k)):
			var n: int = int(n_v)
			if g.has(n) and not seen.has(n):
				seen[n] = true
				stack.append(n)
	return seen

# ------------------------------------------------------------ shooting
func _simulate(angle: float, want_points: bool) -> Dictionary:
	var p: Vector2 = SHOOTER
	var v: Vector2 = Vector2(cos(angle), sin(angle)) * SHOT_SPEED
	var dt: float = 1.0 / 240.0
	var points: Array = []
	var t: float = 0.0
	var step_i: int = 0
	while t < 2.5:
		p += v * dt
		t += dt
		step_i += 1
		if p.x < R:
			p.x = R
			v.x = absf(v.x)
		elif p.x > 720.0 - R:
			p.x = 720.0 - R
			v.x = -absf(v.x)
		if want_points and step_i % 14 == 0:
			points.append(p)
		if p.y <= TOP_Y + descend - R * 0.4:
			return {"cell": _attach_cell(p), "points": points}
		for k_v in grid.keys():
			var k: int = int(k_v)
			if p.distance_to(_cell_pos(_row_of(k), _col_of(k))) < R * 1.82:
				return {"cell": _attach_cell(p), "points": points}
	return {"cell": -1, "points": points}

func _attach_cell(pos: Vector2) -> int:
	var best: int = -1
	var best_d: float = 1e12
	for row in ROWS:
		for col in COLS:
			var k: int = _key(row, col)
			if grid.has(k):
				continue
			if row > 0:
				var touches: bool = false
				for n_v in _neighbours(row, col):
					if grid.has(int(n_v)):
						touches = true
						break
				if not touches:
					continue
			var d: float = pos.distance_squared_to(_cell_pos(row, col))
			if d < best_d:
				best_d = d
				best = k
	return best

func _update_preview() -> void:
	if not flying.is_empty():
		preview_points.clear()
		return
	preview_points = _simulate(aim_angle, true)["points"]

func press(pos: Vector2) -> void:
	pos -= _scene_off()  # Patch Pass 4 viewport
	if next_rect.has_point(pos):
		_swap()
		return
	if not flying.is_empty():
		return
	aiming = true
	_update_aim(pos)

func drag(pos: Vector2, _rel: Vector2) -> void:
	pos -= _scene_off()  # Patch Pass 4 viewport
	if aiming:
		_update_aim(pos)

func release(_pos: Vector2) -> void:
	if aiming and flying.is_empty():
		_shoot()
	aiming = false

func _update_aim(pos: Vector2) -> void:
	var d: Vector2 = pos - SHOOTER
	if d.length() > 24.0:
		aim_angle = clampf(d.angle(), -PI + 0.30, -0.30)
		_update_preview()

func _swap() -> void:
	if not flying.is_empty():
		sfx("tap", 0.6)
		return
	var t: int = current
	current = next_b
	next_b = t
	sfx("select", 1.05)
	buzz(14)
	burst(next_rect.get_center(), accent(), 8, 150.0)

func _shoot() -> void:
	flying = {"p": SHOOTER,
		"v": Vector2(cos(aim_angle), sin(aim_angle)) * SHOT_SPEED,
		"type": current, "t": 0.0}
	current = next_b
	next_b = _pick_bubble()
	shots += 1
	preview_points.clear()
	sfx("shoot", 1.15)
	burst(SHOOTER + Vector2(0, 34), Color(1, 1, 1, 0.9), 8, 140.0)

func tick_game(delta: float) -> void:
	_step_fx(delta)
	_step_paddlers(delta)
	if state != ST_PLAYING:
		return
	if flying.is_empty():
		return
	var remaining: float = delta
	while remaining > 0.0 and not flying.is_empty():
		var dt: float = minf(1.0 / 240.0, remaining)
		remaining -= dt
		var p: Vector2 = (flying["p"] as Vector2) + (flying["v"] as Vector2) * dt
		var v: Vector2 = flying["v"]
		if p.x < R:
			p.x = R
			v.x = absf(v.x)
			sfx("bounce", 1.3)
		elif p.x > 720.0 - R:
			p.x = 720.0 - R
			v.x = -absf(v.x)
			sfx("bounce", 1.3)
		flying["p"] = p
		flying["v"] = v
		flying["t"] = float(flying["t"]) + dt
		var hit: bool = p.y <= TOP_Y + descend - R * 0.4
		if not hit:
			for k_v in grid.keys():
				var k: int = int(k_v)
				if p.distance_to(_cell_pos(_row_of(k), _col_of(k))) < R * 1.82:
					hit = true
					break
		if hit or float(flying["t"]) > 2.5:
			_land(p)
			return

func _step_fx(delta: float) -> void:
	var fi: int = falling.size() - 1
	while fi >= 0:
		var f: Dictionary = falling[fi]
		f["t"] = float(f["t"]) + delta
		f["v"] = (f["v"] as Vector2) + Vector2(0, 900.0) * delta
		f["p"] = (f["p"] as Vector2) + (f["v"] as Vector2) * delta
		if float(f["t"]) > 0.95:
			falling.remove_at(fi)
		fi -= 1
	var ri: int = rings_fx.size() - 1
	while ri >= 0:
		rings_fx[ri]["t"] = float(rings_fx[ri]["t"]) + delta
		if float(rings_fx[ri]["t"]) > 0.45:
			rings_fx.remove_at(ri)
		ri -= 1

# A freed duckling paddles across its row, popping every bubble it
# reaches. Popping a duck bubble frees that duckling too.
func _free_duckling(row: int, pos: Vector2) -> void:
	freed += 1
	var dir: float = 1.0 if pos.x < 360.0 else -1.0
	paddlers.append({"p": pos, "dir": dir, "row": row, "t": 0.0,
		"seed": rng.randf() * 10.0})
	sfx("collect", 1.25)
	buzz(20)
	burst(pos, accent(), 16, 240.0)
	_say("Duckling freed! %d/%d" % [freed, quota],
		Color(0.10, 0.32, 0.42), 858.0)
	_update_hud()

func _step_paddlers(delta: float) -> void:
	var i: int = paddlers.size() - 1
	while i >= 0:
		var d: Dictionary = paddlers[i]
		var p: Vector2 = d["p"]
		p.x += float(d["dir"]) * 265.0 * delta
		p.y = TOP_Y + descend + float(int(d["row"])) * DY \
			+ sin(time_alive * 7.0 + float(d["seed"])) * 4.0
		d["p"] = p
		d["t"] = float(d["t"]) + delta
		# pop any bubble in this row the duckling bumps into
		var row: int = int(d["row"])
		for col in COLS:
			var k: int = _key(row, col)
			if not grid.has(k):
				continue
			var cp: Vector2 = _cell_pos(row, col)
			if absf(cp.x - p.x) < R * 1.05:
				var t: int = int(grid[k])
				var had_duck: bool = duck_cells.has(k)
				grid.erase(k)
				duck_cells.erase(k)
				popped += 1
				burst(cp, bubble_cols[t], 10, 230.0)
				rings_fx.append({"p": cp, "t": 0.0, "col": bubble_cols[t]})
				add_score(30)
				sfx("pop", 1.15 + rng.randf() * 0.25)
				if had_duck:
					_free_duckling(row, cp)
		if p.x < -46.0 or p.x > 766.0:
			add_score(40)
			_say("Paddled home! +40", Color(0.10, 0.32, 0.42), 858.0)
			paddlers.remove_at(i)
		i -= 1
	if not paddlers.is_empty():
		_drop_orphans()
		_check_end()

func _drop_orphans() -> void:
	var anchored: Dictionary = _anchored(grid)
	var drops: Array = []
	for k_v in grid.keys():
		if not anchored.has(int(k_v)):
			drops.append(int(k_v))
	for k_v in drops:
		var k: int = int(k_v)
		var dp: Vector2 = _cell_pos(_row_of(k), _col_of(k))
		falling.append({"p": dp, "type": int(grid[k]),
			"duck": duck_cells.has(k), "t": 0.0,
			"v": Vector2(rng.randf_range(-40.0, 40.0), 30.0)})
		grid.erase(k)
		popped += 1
		add_score(50)
		# Patch 14: a duckling whose bubble splashes down is
		# freed, not lost. Before, orphan drops silently ate
		# the quota+3 supply (bot losses freed 10-11 of 19
		# placed ducklings) and the quota became unreachable.
		if duck_cells.has(k):
			duck_cells.erase(k)
			freed += 1
			_say("Duckling splashed free! %d/%d" % [freed, quota],
				Color(0.10, 0.32, 0.42), 858.0)
			_update_hud()
	if not drops.is_empty():
		sfx("bounce", 0.9)

func _land(pos: Vector2) -> void:
	var type: int = int(flying["type"])
	flying.clear()
	var cell: int = _attach_cell(pos)
	if cell < 0:
		_after_shot()
		return
	grid[cell] = type
	sfx("hit", 1.3)
	var cluster: Array = _cluster_of(grid, cell)
	if cluster.size() >= 3:
		var centroid := Vector2.ZERO
		var ducks_here: Array = []
		for k_v in cluster:
			var k: int = int(k_v)
			var cp: Vector2 = _cell_pos(_row_of(k), _col_of(k))
			centroid += cp
			burst(cp, bubble_cols[type], 11, 250.0)
			if duck_cells.has(k):
				ducks_here.append([_row_of(k), cp])
			grid.erase(k)
			duck_cells.erase(k)
		centroid /= float(cluster.size())
		rings_fx.append({"p": centroid, "t": 0.0, "col": bubble_cols[type]})
		popped += cluster.size()
		var gained: int = cluster.size() * 40
		if cluster.size() >= 5:
			gained += (cluster.size() - 4) * 30
		add_score(gained)
		_say("+%d" % gained, Color(0.10, 0.32, 0.42), 930.0)
		sfx("pop", 0.95 + float(cluster.size()) * 0.05)
		buzz(24)
		_drop_orphans()
		for d_v in ducks_here:
			var d: Array = d_v
			_free_duckling(int(d[0]), d[1])
	else:
		sfx("tap", 0.85)
	_update_hud()
	_after_shot()

func _after_shot() -> void:
	if state != ST_PLAYING:
		return
	# foam creeps lower every few shots
	if shots > 0 and shots % 6 == 0:
		descend += DY * 0.5
		_say("The foam creeps lower!", Color(0.62, 0.20, 0.22), 858.0)
		sfx("fail", 0.7)
		do_shake(3.0)
	_update_preview()
	_check_end()

func _check_end() -> void:
	if state != ST_PLAYING:
		return
	if freed >= quota:
		var bonus: int = 400 + maxi(0, shots_limit - shots) * 20
		add_score(bonus)
		burst(Vector2(360.0, 420.0), accent(), 42, 360.0)
		game_over(true, "All %d ducklings paddled home in %d shots!" % [quota, shots])
		return
	if grid.is_empty() and paddlers.is_empty():
		game_over(freed >= quota,
			"The bath is clear — %d/%d ducklings freed." % [freed, quota])
		return
	for k_v in grid.keys():
		var k: int = int(k_v)
		if _cell_pos(_row_of(k), _col_of(k)).y + R > DANGER_Y:
			game_over(false, "The foam spilled over the tub line — %d/%d ducklings freed." % [freed, quota])
			return
	if shots >= shots_limit and flying.is_empty() and paddlers.is_empty():
		game_over(false, "Out of bubbles. Freed %d/%d — pop duck bubbles to clear their rows!" % [freed, quota])

func hud_text() -> String:
	return "Lv%d Ducks %d/%d" % [level, freed, quota]

# ------------------------------------------------------------ drawing
func _draw_duckling(c: Control, center: Vector2, s: float,
		dir: float, alpha: float = 1.0) -> void:
	var body := Color(1.0, 0.82, 0.22, alpha)
	var dark := Color(0.85, 0.60, 0.10, alpha)
	# tail, body, wing, head, beak, eye
	c.draw_polygon(PackedVector2Array([
		center + Vector2(-dir * s * 0.95, -s * 0.10),
		center + Vector2(-dir * s * 1.35, -s * 0.55),
		center + Vector2(-dir * s * 0.70, -s * 0.45)]),
		PackedColorArray([dark]))
	var pts := PackedVector2Array()
	for k in 20:
		var a: float = TAU * float(k) / 20.0
		pts.append(center + Vector2(cos(a) * s * 1.05, sin(a) * s * 0.72))
	c.draw_polygon(pts, PackedColorArray([body]))
	var wing := PackedVector2Array()
	for k in 16:
		var a2: float = TAU * float(k) / 16.0
		wing.append(center + Vector2(-dir * s * 0.12 + cos(a2) * s * 0.55,
			s * 0.02 + sin(a2) * s * 0.36))
	c.draw_polygon(wing, PackedColorArray([dark]))
	var head: Vector2 = center + Vector2(dir * s * 0.78, -s * 0.62)
	c.draw_circle(head, s * 0.52, body)
	c.draw_polygon(PackedVector2Array([
		head + Vector2(dir * s * 0.38, -s * 0.10),
		head + Vector2(dir * s * 0.95, s * 0.06),
		head + Vector2(dir * s * 0.36, s * 0.24)]),
		PackedColorArray([Color(0.98, 0.55, 0.16, alpha)]))
	c.draw_circle(head + Vector2(dir * s * 0.14, -s * 0.16), s * 0.11,
		Color(0.12, 0.14, 0.20, alpha))
	c.draw_circle(head + Vector2(dir * s * 0.18, -s * 0.20), s * 0.04,
		Color(1, 1, 1, alpha))
	c.draw_circle(head + Vector2(-dir * s * 0.18, s * 0.14), s * 0.14,
		Color(0.98, 0.62, 0.55, 0.55 * alpha))

func _draw_bubble(c: Control, center: Vector2, type: int, r: float,
		duck: bool, alpha: float = 1.0) -> void:
	var colr: Color = bubble_cols[type]
	c.draw_circle(center, r, Color(colr, 0.88 * alpha))
	c.draw_arc(center, r, 0, TAU, 36, Color(1, 1, 1, 0.75 * alpha), 2.5, true)
	if duck:
		# the trapped duckling, visible inside its bubble
		_draw_duckling(c, center + Vector2(0, r * 0.16), r * 0.52,
			1.0, alpha)
		c.draw_arc(center, r * 0.94, -2.4, -0.7, 16,
			Color(1, 1, 1, 0.85 * alpha), 4.0, true)
		# Patch5 D: type symbol badge, so matching never relies on
		# colour alone (duckling covers the centre, badge sits top-left)
		var badge := center + Vector2(-r * 0.58, -r * 0.58)
		c.draw_circle(badge, r * 0.34, Color(1, 1, 1, 0.85 * alpha))
		_draw_type_symbol(c, badge, type, r * 0.24, Color(colr.darkened(0.25), alpha))
	else:
		# soap swirl + shine
		c.draw_arc(center, r * 0.55, 0.4, 3.6, 20,
			Color(1, 1, 1, 0.45 * alpha), 4.0, true)
		c.draw_circle(center + Vector2(-r * 0.36, -r * 0.40), r * 0.20,
			Color(1, 1, 1, 0.75 * alpha))
		c.draw_circle(center + Vector2(r * 0.34, r * 0.38), r * 0.11,
			Color(1, 1, 1, 0.45 * alpha))
		# Patch5 D: one symbol per type (colour-blind redundancy)
		_draw_type_symbol(c, center, type, r * 0.42, Color(1, 1, 1, 0.85 * alpha))

func _draw_type_symbol(c: Control, ctr: Vector2, type: int, s: float,
		col: Color) -> void:
	match type:
		0: c.draw_polygon(star_points(ctr, s, s * 0.48), PackedColorArray([col]))
		1: c.draw_circle(ctr, s * 0.72, col)
		2: c.draw_polygon(PackedVector2Array([ctr + Vector2(0, -s),
				ctr + Vector2(s * 0.92, s * 0.78),
				ctr + Vector2(-s * 0.92, s * 0.78)]), PackedColorArray([col]))
		3: rrect(c, Rect2(ctr - Vector2(s * 0.72, s * 0.72),
				Vector2(s * 1.44, s * 1.44)), int(s * 0.36), col)
		_: c.draw_polygon(heart_points(ctr, s * 1.15), PackedColorArray([col]))

# Patch Pass 4 viewport: fixed base-size scene centred on wide/
# tall/tablet screens. draw_game draws at +_scene_off(),
# press/drag/release subtract it, and burst/popup positions
# (scene coords) gain it here. Strict no-op at base size,
# where ox() == oy() == 0.
func _scene_off() -> Vector2:
	return Vector2(ox(), oy())
func burst(pos: Vector2, color: Color, count: int = 18,
		speed: float = 260.0) -> void:
	super.burst(pos + _scene_off(), color, count, speed)
func popup(pos: Vector2, text: String,
		color: Color = Color(1, 0.9, 0.4)) -> void:
	super.popup(pos + _scene_off(), text, color)

func draw_game(c: Control) -> void:
	c.draw_set_transform(scene_off(), 0.0, Vector2.ONE)  # Patch Pass 4 viewport
	var w: float = 720.0  # fixed scene width, Patch Pass 4 viewport
	var h: float = 1280.0  # fixed scene height, Patch Pass 4 viewport
	# bathroom tiles behind the foam
	for tx in 6:
		for ty in 9:
			var tile := Rect2(float(tx) * 122.0 + 4.0,
				96.0 + float(ty) * 122.0, 114.0, 114.0)
			rrect(c, tile, 10, Color(1, 1, 1, 0.10 if (tx + ty) % 2 == 0 else 0.05))
	# goal card
	var bar := Rect2(28.0, 104.0, w - 56.0, 84.0)
	rrect(c, bar, 20, panel_col(), Color(1, 1, 1, 0.35), 2)
	dtext(c, "Ducklings %d/%d  •  Shots %d" % [freed, quota,
		maxi(0, shots_limit - shots)],
		Vector2(w / 2.0, bar.position.y + 27.0), 29, Color.WHITE)
	var track := Rect2(bar.position + Vector2(36, 50),
		Vector2(bar.size.x - 72.0, 20.0))
	rrect(c, track, 10, Color(0.03, 0.22, 0.30, 0.9),
		Color(0.75, 0.95, 1.0, 0.6), 2)
	var fill_w: float = track.size.x \
		* clampf(float(freed) / float(maxi(1, quota)), 0.0, 1.0)
	if fill_w > 14.0:
		rrect(c, Rect2(track.position, Vector2(fill_w, track.size.y)), 10,
			accent())
	# tub line the foam must not cross
	var danger_col := Color(0.85, 0.25, 0.28, 0.75)
	var dash_x: float = 16.0
	while dash_x < w - 16.0:
		c.draw_line(Vector2(dash_x, DANGER_Y), Vector2(dash_x + 34.0, DANGER_Y),
			danger_col, 5.0, true)
		dash_x += 56.0
	rrect(c, Rect2(w - 133.0, DANGER_Y - 38.0, 118.0, 36.0), 18,
		Color(1.0, 0.98, 0.94, 0.88))
	dtext(c, "tub line", Vector2(w - 74.0, DANGER_Y - 20.0), 24,
		Color(0.62, 0.16, 0.20), false)
	# grid bubbles
	for k_v in grid.keys():
		var k: int = int(k_v)
		_draw_bubble(c, _cell_pos(_row_of(k), _col_of(k)), int(grid[k]),
			R * 0.96, duck_cells.has(k))
	# falling bubbles splash toward the water
	for f_v in falling:
		var f: Dictionary = f_v
		var alpha: float = clampf(1.0 - float(f["t"]), 0.0, 1.0)
		_draw_bubble(c, f["p"], int(f["type"]), R * 0.96,
			bool(f["duck"]), alpha)
	# pop rings
	for r_v in rings_fx:
		var rd: Dictionary = r_v
		var t: float = clampf(float(rd["t"]) / 0.45, 0.0, 1.0)
		var colr: Color = rd["col"]
		colr.a = 0.75 * (1.0 - t)
		c.draw_arc(rd["p"], 24.0 + t * 66.0, 0, TAU, 36, colr, 5.0, true)
	# paddling ducklings with wake ripples
	for d_v in paddlers:
		var d: Dictionary = d_v
		var p: Vector2 = d["p"]
		for ring_i in 3:
			var rr: float = 30.0 + float(ring_i) * 17.0 \
				+ fmod(time_alive * 46.0 + float(d["seed"]) * 9.0, 17.0)
			c.draw_arc(p + Vector2(0, 14), rr, 0.15 * PI, 0.85 * PI, 22,
				Color(1, 1, 1, 0.55 - float(ring_i) * 0.15), 3.5, true)
		_draw_duckling(c, p, 27.0, float(d["dir"]))
	# aim preview dots (true path, wall bounce included)
	if flying.is_empty():
		for i in preview_points.size():
			c.draw_circle(preview_points[i],
				maxf(3.0, 7.0 - float(i) * 0.35),
				Color(0.08, 0.34, 0.44, maxf(0.20, 0.75 - float(i) * 0.05)))
	else:
		_draw_bubble(c, flying["p"], int(flying["type"]), R * 0.96, false)
	# the bath tub along the bottom, foam on the water
	var tub := Rect2(24.0, 1128.0, w - 48.0, 118.0)
	rrect(c, tub, 44, Color(0.97, 0.99, 1.0), Color(0.45, 0.72, 0.82), 4)
	rrect(c, Rect2(tub.position + Vector2(10, 12),
		Vector2(tub.size.x - 20.0, 52.0)), 26, Color(0.55, 0.86, 0.92))
	for k in 16:
		var fx: float = 58.0 + float(k) * 40.0
		var fy: float = 1152.0 + sin(time_alive * 2.4 + float(k) * 1.7) * 5.0
		c.draw_circle(Vector2(fx, fy), 15.0 + float(k % 3) * 4.0,
			Color(1, 1, 1, 0.92))
	for foot_x in [110.0, w - 110.0]:
		c.draw_polygon(PackedVector2Array([
			Vector2(foot_x - 26, 1242), Vector2(foot_x + 26, 1242),
			Vector2(foot_x + 14, 1272), Vector2(foot_x - 14, 1272)]),
			PackedColorArray([Color(0.80, 0.62, 0.30)]))
	# faucet top-left of the tub
	c.draw_line(Vector2(238, 1036), Vector2(238, 1136), Color(0.62, 0.68, 0.74), 15.0, true)
	c.draw_line(Vector2(238, 1036), Vector2(292, 1036), Color(0.62, 0.68, 0.74), 15.0, true)
	c.draw_line(Vector2(292, 1036), Vector2(292, 1064), Color(0.50, 0.56, 0.62), 17.0, true)
	c.draw_circle(Vector2(238, 1019), 16.0, Color(0.85, 0.32, 0.34))
	c.draw_circle(Vector2(238, 1019), 7.5, Color(0.97, 0.97, 0.97))
	var drip: float = fmod(time_alive * 90.0, 60.0)
	c.draw_circle(Vector2(292, 1074.0 + drip), 5.0,
		Color(0.45, 0.80, 0.95, clampf(1.0 - drip / 60.0, 0.0, 1.0)))
	# mother duck launcher holding the current bubble
	var dir := Vector2(cos(aim_angle), sin(aim_angle))
	c.draw_line(SHOOTER + Vector2(0, 30), SHOOTER + dir * 66.0,
		Color(0.10, 0.40, 0.50), 15.0, true)
	_draw_duckling(c, SHOOTER + Vector2(0, 52), 40.0, 1.0)
	if flying.is_empty():
		_draw_bubble(c, SHOOTER, current, R * 0.96, false)
	else:
		c.draw_arc(SHOOTER, R * 0.96, 0, TAU, 32,
			Color(0.10, 0.40, 0.50, 0.45), 3.0, true)
	# next bubble box
	rrect(c, next_rect, 24, Color(1, 1, 1, 0.35),
		Color(0.10, 0.40, 0.50, 0.65), 2)
	dtext(c, "Next", next_rect.get_center() + Vector2(0, -48), 27,
		Color(0.08, 0.32, 0.42), false)
	_draw_bubble(c, next_rect.get_center() + Vector2(0, 2), next_b,
		R * 0.82, false)
	dtext(c, "tap to swap", next_rect.get_center() + Vector2(0, 52), 24,
		Color(0.08, 0.32, 0.42), false)
	# duckling tally box on the right
	var info_rect := Rect2(w - 200.0, 972.0, 156.0, 140.0)
	rrect(c, info_rect, 24, Color(1, 1, 1, 0.35),
		Color(0.10, 0.40, 0.50, 0.65), 2)
	_draw_duckling(c, info_rect.get_center() + Vector2(-34, -34), 20.0, 1.0)
	dtext(c, "%d/%d" % [freed, quota],
		info_rect.get_center() + Vector2(34, -34), 34,
		Color(0.08, 0.32, 0.42))
	dtext(c, "%d popped" % popped, info_rect.get_center() + Vector2(0, 16),
		26, Color(0.08, 0.32, 0.42), false)
	dtext(c, "%d shots left" % maxi(0, shots_limit - shots),
		info_rect.get_center() + Vector2(0, 50), 24,
		Color(0.08, 0.32, 0.42), false)
	if shots_limit - shots <= 5 and state == ST_PLAYING:
		dtext(c, "%d shots left!" % (shots_limit - shots),
			Vector2(w / 2.0, 924.0), 27, Color(0.62, 0.14, 0.16))
	else:
		dtext(c, "Duck bubbles clear the way ahead",
			Vector2(w / 2.0, 924.0), 26, Color(0.08, 0.34, 0.44), false)
	c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)  # Patch Pass 4 viewport

# ------------------------------------------------------------ bot
func _evaluate(cell: int, type: int) -> float:
	if cell < 0:
		return -500.0
	var g: Dictionary = grid.duplicate()
	g[cell] = type
	var cluster: Array = _cluster_of(g, cell)
	if cluster.size() >= 3:
		var value: float = float(cluster.size()) * 100.0
		for k_v in cluster:
			var k: int = int(k_v)
			if duck_cells.has(k):
				# a freed duckling pops its whole row: count it
				value += 420.0
				var row: int = _row_of(k)
				for col in COLS:
					var rk: int = _key(row, col)
					if g.has(rk) and not cluster.has(rk):
						value += 55.0
						if duck_cells.has(rk):
							value += 300.0
			g.erase(k)
		var anchored: Dictionary = _anchored(g)
		for k_v in g.keys():
			if not anchored.has(int(k_v)):
				value += 90.0
		return value
	var value2: float = -50.0 - float(_row_of(cell)) * 22.0
	for n_v in _neighbours(_row_of(cell), _col_of(cell)):
		var n: int = int(n_v)
		if g.has(n) and int(g[n]) == type:
			value2 += 42.0
			if duck_cells.has(n):
				value2 += 90.0
	return value2

func _bot_decide() -> void:
	var best_value: float = -1e12
	var best_angle: float = -PI / 2.0
	var best_swap: bool = false
	var angle: float = -PI + 0.34
	while angle < -0.34:
		var cell: int = int(_simulate(angle, false)["cell"])
		for use_next in 2:
			var t: int = next_b if use_next == 1 else current
			var value: float = _evaluate(cell, t) \
				- (25.0 if use_next == 1 else 0.0)
			if value > best_value:
				best_value = value
				best_angle = angle
				best_swap = use_next == 1
		angle += 0.04
	if best_swap:
		_swap()
	aim_angle = clampf(best_angle, -PI + 0.30, -0.30)
	aiming = true
	_update_preview()

func selftest_step(i: int) -> void:
	# Bot: value every angle with the real landing simulation
	# (duck bubbles and their row clears count most), hold the
	# aim briefly so the preview shows, shoot, let ducklings
	# paddle. Paced so the quota is not met during screenshots.
	if i < 2 or not flying.is_empty() or not paddlers.is_empty():
		return
	if bot_cooldown > 0:
		bot_cooldown -= 1
		return
	if not bot_aiming:
		_bot_decide()
		bot_aiming = true
		bot_cooldown = 3
	else:
		_shoot()
		aiming = false
		bot_aiming = false
		bot_cooldown = 4

# Menu motif (extracted verbatim from core draw_menu_art, "bathducklings" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	center.y += 30
	# bubble bath: foam bubbles with ducklings inside, one
	# freed duckling paddling across its row, tub below
	var bbd_panel := Rect2(center + Vector2(-196, -152),
		Vector2(392, 304))
	rrect(c, bbd_panel, 30, Color(0.35, 0.76, 0.84))
	for bbd_tx in 4:
		for bbd_ty in 3:
			rrect(c, Rect2(center + Vector2(-188 + bbd_tx * 96,
				-144 + bbd_ty * 96), Vector2(88, 88)), 10,
				Color(1, 1, 1, 0.10 if (bbd_tx + bbd_ty) % 2 == 0 else 0.05))
	# rows of soap bubbles, two holding ducklings
	var bbd_cols: Array[Color] = [Color(0.96, 0.45, 0.62),
		Color(0.25, 0.82, 0.68), Color(0.32, 0.66, 0.98),
		Color(0.66, 0.52, 0.96), Color(0.98, 0.66, 0.30)]
	for bbd_row in 3:
		for bbd_col in 6:
			var bbd_p: Vector2 = center + Vector2(
				-150.0 + float(bbd_col) * 60.0
				+ (30.0 if bbd_row % 2 == 1 else 0.0),
				-108.0 + float(bbd_row) * 54.0)
			if bbd_p.x > center.x + 168.0:
				continue
			var bbd_c: Color = bbd_cols[(bbd_row * 6 + bbd_col) % 5]
			c.draw_circle(bbd_p, 27.0, Color(bbd_c, 0.90))
			c.draw_arc(bbd_p, 27.0, 0, TAU, 30,
				Color(1, 1, 1, 0.75), 2.5, true)
			if (bbd_row == 0 and bbd_col == 2) \
					or (bbd_row == 2 and bbd_col == 4):
				# trapped duckling visible inside
				c.draw_circle(bbd_p + Vector2(2, 6), 13.0,
					Color(1.0, 0.82, 0.22))
				c.draw_circle(bbd_p + Vector2(13, -4), 8.0,
					Color(1.0, 0.82, 0.22))
				c.draw_polygon(PackedVector2Array([
					bbd_p + Vector2(19, -6), bbd_p + Vector2(29, -2),
					bbd_p + Vector2(19, 2)]),
					PackedColorArray([Color(0.98, 0.55, 0.16)]))
				c.draw_circle(bbd_p + Vector2(15, -6), 2.2,
					Color(0.12, 0.14, 0.20))
			else:
				c.draw_circle(bbd_p + Vector2(-9, -10), 6.0,
					Color(1, 1, 1, 0.75))
	# freed duckling paddling right with wake ripples
	var bbd_swim: Vector2 = center + Vector2(
		-40.0 + sin(time_alive * 1.6) * 26.0, 62.0)
	for bbd_ring in 3:
		c.draw_arc(bbd_swim + Vector2(0, 14),
			34.0 + float(bbd_ring) * 16.0, 0.15 * PI, 0.85 * PI,
			22, Color(1, 1, 1, 0.55 - float(bbd_ring) * 0.15), 3.5, true)
	c.draw_polygon(PackedVector2Array([
		bbd_swim + Vector2(-26, -3), bbd_swim + Vector2(-38, -16),
		bbd_swim + Vector2(-18, -13)]),
		PackedColorArray([Color(0.85, 0.60, 0.10)]))
	var bbd_body := PackedVector2Array()
	for bbd_k in 20:
		var bbd_a: float = TAU * float(bbd_k) / 20.0
		bbd_body.append(bbd_swim + Vector2(cos(bbd_a) * 30.0,
			sin(bbd_a) * 20.0))
	c.draw_polygon(bbd_body, PackedColorArray([Color(1.0, 0.82, 0.22)]))
	c.draw_circle(bbd_swim + Vector2(24, -18), 15.0,
		Color(1.0, 0.82, 0.22))
	c.draw_polygon(PackedVector2Array([
		bbd_swim + Vector2(36, -21), bbd_swim + Vector2(54, -16),
		bbd_swim + Vector2(36, -11)]),
		PackedColorArray([Color(0.98, 0.55, 0.16)]))
	c.draw_circle(bbd_swim + Vector2(28, -22), 3.2,
		Color(0.12, 0.14, 0.20))
	c.draw_circle(bbd_swim + Vector2(12, 12), 7.0,
		Color(0.98, 0.62, 0.55, 0.55))
	# tub rim and foam along the bottom
	rrect(c, Rect2(center + Vector2(-176, 96), Vector2(352, 46)),
		22, Color(0.97, 0.99, 1.0), Color(0.45, 0.72, 0.82), 3)
	for bbd_k2 in 9:
		c.draw_circle(center + Vector2(-150.0 + float(bbd_k2) * 38.0,
			98.0 + sin(time_alive * 2.4 + float(bbd_k2) * 1.7) * 4.0),
			14.0 + float(bbd_k2 % 3) * 3.0, Color(1, 1, 1, 0.95))
	rrect(c, Rect2(center + Vector2(-118, 104), Vector2(236, 42)),
		21, Color(0.05, 0.30, 0.40, 0.92), Color(1, 1, 1, 0.8), 3)
	dtext(c, "PADDLE HOME", center + Vector2(0, 125),
		26, Color.WHITE)
	rrect(c, bbd_panel, 30, Color(0, 0, 0, 0),
		Color(0.08, 0.42, 0.52), 8)
