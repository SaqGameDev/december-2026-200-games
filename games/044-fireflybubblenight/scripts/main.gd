# Firefly Bubble Night — bubble shooter in the dark: the upper rows
# hang as black silhouettes, colours hidden. Popping a cluster
# releases fireflies that fly up and permanently light the hidden
# bubbles around where they land, revealing their colours. Early
# shots are partly blind; every few shots the darkness creeps back
# down a row and the whole cluster slowly descends. Clear the board
# or reach the score target before the bubbles cross the line.
extends "res://scripts/core.gd"

const COLS := 9
var rows_max: int = 14
var grid: Dictionary = {}     # Vector2i -> colour type 0..4
var lit: Dictionary = {}      # Vector2i -> true once fireflies lit it
var cell: float = 71.0
var origin := Vector2.ZERO
var offset_y: float = 0.0     # how far the cluster has descended
var current: int = 0
var next_b: int = 1
var types: int = 3
var flying: Dictionary = {}   # {p, v, type} empty = none
var fireflies: Array = []     # {p, target:Vector2i, t, seed}
var aim_angle: float = -PI / 2.0
var aiming: bool = false
var shots: int = 0
var shots_limit: int = 32
var score_target: int = 1600
var lit_total: int = 0        # bubbles ever lit (for the HUD %)
var drop_line_y: float = 0.0
var bubble_cols: Array[Color] = [Color(0.98, 0.42, 0.50), Color(0.35, 0.80, 0.98),
	Color(0.45, 0.92, 0.55), Color(1.0, 0.82, 0.32), Color(0.78, 0.55, 1.0)]

func game_config() -> Dictionary:
	return {
		"title": "Firefly Bubble Night",
		"subtitle": "Pop bubbles. Release the fireflies.",
		"howto": "Drag to aim, release to shoot. Match 3 or more of a colour to pop them — but the upper bubbles hang in darkness, colours hidden.\n\nEvery pop releases fireflies. They fly up and light the hidden bubbles around where they land, revealing their colours for good. Early shots are partly blind, so pop low clusters first to earn light.\n\nDarkness creeps back down a row every few shots and the cluster slowly descends. Clear the board or reach the score target before bubbles cross the danger line!",
		"hint": "Drag to aim — pops release fireflies",
		"motif": "firefly",
		"has_levels": true,
		"bg_top": Color(0.027, 0.078, 0.141), "bg_bot": Color(0.051, 0.169, 0.180),
		"accent": Color(1.0, 0.878, 0.400), "accent2": Color(0.369, 0.918, 0.831),
		"panel": Color(0.039, 0.110, 0.157, 0.94),
	}

func _layout() -> void:
	cell = minf((W() - 44.0) / (COLS + 0.5), 74.0)
	origin = Vector2((W() - cell * (COLS + 0.5)) / 2.0, 192.0)
	drop_line_y = origin.y + cell * 0.87 * 10.6

func _row_h() -> float:
	return cell * 0.87

func _shooter() -> Vector2:
	return Vector2(W() / 2.0, H() - 238.0)

func _center(p: Vector2i) -> Vector2:
	var off: float = cell * 0.5 if p.y % 2 == 1 else 0.0
	return origin + Vector2((float(p.x) + 0.5) * cell + off,
		(float(p.y) + 0.5) * _row_h() + offset_y)

func reset_game() -> void:
	_layout()
	grid.clear()
	lit.clear()
	flying.clear()
	fireflies.clear()
	shots = 0
	offset_y = 0.0
	types = mini(3 + (level - 1) / 2, 5)
	var start_rows: int = mini(6 + (level - 1) / 2, 8)
	score_target = 2400 + mini(level - 1, 2) * 450  # cap 3300: 32 fixed shots + capped field hold ~100 bubbles; 13200 at L25 was unreachable (Pass 10)
	shots_limit = 32
	var r := RandomNumberGenerator.new()
	r.seed = 4444 + level * 104729
	for y in start_rows:
		var n: int = COLS - (1 if y % 2 == 1 else 0)
		for x in n:
			if r.randf() < 0.06:
				continue
			# Clustered generation so matchable pairs hide in the dark.
			var copied: int = -1
			if x > 0 and grid.has(Vector2i(x - 1, y)) and r.randf() < 0.50:
				copied = int(grid[Vector2i(x - 1, y)])
			elif y > 0 and grid.has(Vector2i(x, y - 1)) and r.randf() < 0.50:
				copied = int(grid[Vector2i(x, y - 1)])
			grid[Vector2i(x, y)] = copied if copied >= 0 else r.randi_range(0, types - 1)
	# Only the bottom two rows start lit; everything above is silhouette.
	for k in grid.keys():
		if (k as Vector2i).y >= start_rows - 2:
			lit[k] = true
	lit_total = lit.size()
	current = _pick_bubble()
	next_b = _pick_bubble()
	aim_angle = -PI / 2.0
	aiming = false

# Next bubble: usually a colour visible in the lit rows, so a good
# shot exists even while the top of the board is still dark.
func _pick_bubble() -> int:
	var lit_types: Array = []
	var all_types: Array = []
	for k in grid.keys():
		var t: int = int(grid[k])
		if not all_types.has(t):
			all_types.append(t)
		if lit.has(k) and not lit_types.has(t):
			lit_types.append(t)
	if not lit_types.is_empty() and rng.randf() < 0.82:
		return int(lit_types[rng.randi_range(0, lit_types.size() - 1)])
	if not all_types.is_empty():
		return int(all_types[rng.randi_range(0, all_types.size() - 1)])
	return rng.randi_range(0, types - 1)

func _neighbours(p: Vector2i) -> Array:
	var odd: bool = p.y % 2 == 1
	var dirs: Array = [Vector2i(1, 0), Vector2i(-1, 0),
		Vector2i(0, -1), Vector2i(0, 1),
		Vector2i(1 if odd else -1, -1), Vector2i(1 if odd else -1, 1)]
	var out: Array = []
	for d in dirs:
		var np: Vector2i = p + d
		if np.x >= 0 and np.y >= 0 and np.x < COLS and grid.has(np):
			out.append(np)
	return out

# True-colour cluster: dark bubbles match too, which is the blind
# gamble — a shot into the dark can pop more than you can see.
func _cluster(start: Vector2i, type: int) -> Array:
	var seen: Dictionary = {start: true}
	var stack: Array = [start]
	var out: Array = []
	while not stack.is_empty():
		var p: Vector2i = stack.pop_back()
		out.append(p)
		for nb in _neighbours(p):
			if not seen.has(nb) and int(grid[nb]) == type:
				seen[nb] = true
				stack.append(nb)
	return out

func _anchored() -> Dictionary:
	var seen: Dictionary = {}
	var stack: Array = []
	for k in grid.keys():
		if (k as Vector2i).y == 0:
			seen[k] = true
			stack.append(k)
	while not stack.is_empty():
		var p: Vector2i = stack.pop_back()
		for nb in _neighbours(p):
			if not seen.has(nb):
				seen[nb] = true
				stack.append(nb)
	return seen

func _dark_count() -> int:
	var count: int = 0
	for k in grid.keys():
		if not lit.has(k):
			count += 1
	return count

func press(pos: Vector2) -> void:
	if not flying.is_empty():
		return
	aiming = true
	_update_aim(pos)

func drag(pos: Vector2, _rel: Vector2) -> void:
	if aiming:
		_update_aim(pos)

func release(_pos: Vector2) -> void:
	if aiming and flying.is_empty():
		_shoot()
	aiming = false

func _update_aim(pos: Vector2) -> void:
	var d: Vector2 = pos - _shooter()
	if d.length() > 24.0:
		aim_angle = clampf(d.angle(), -PI + 0.28, -0.28)

func _shoot() -> void:
	flying = {"p": _shooter(), "v": Vector2(cos(aim_angle), sin(aim_angle)) * 1240.0,
		"type": current}
	current = next_b
	next_b = _pick_bubble()
	shots += 1
	sfx("shoot", 1.08)
	burst(_shooter() + Vector2(0, 30), accent(), 7, 140.0)

func tick_game(delta: float) -> void:
	_tick_fireflies(delta)
	if flying.is_empty():
		if fireflies.is_empty():
			_check_end()
		return
	var steps: int = 4
	for s in steps:
		if flying.is_empty() or state != ST_PLAYING:
			return
		var p: Vector2 = flying["p"]
		var v: Vector2 = flying["v"]
		p += v * delta / float(steps)
		var r: float = cell * 0.48
		if p.x < origin.x + r:
			p.x = origin.x + r
			v.x = absf(v.x)
			sfx("bounce", 1.25)
		if p.x > origin.x + cell * (COLS + 0.5) - r:
			p.x = origin.x + cell * (COLS + 0.5) - r
			v.x = -absf(v.x)
			sfx("bounce", 1.25)
		flying["p"] = p
		flying["v"] = v
		var hit: bool = p.y <= origin.y + offset_y + r
		if not hit:
			for k in grid.keys():
				if p.distance_to(_center(k)) < cell * 0.92:
					hit = true
					break
		if hit:
			_land(p)
			return

func _land(p: Vector2) -> void:
	var type: int = int(flying["type"])
	flying.clear()
	var best := Vector2i(-1, -1)
	var best_d: float = 1e12
	for y in rows_max:
		var n: int = COLS - (1 if y % 2 == 1 else 0)
		for x in n:
			var cpos := Vector2i(x, y)
			if grid.has(cpos):
				continue
			var d: float = p.distance_squared_to(_center(cpos))
			if d < best_d:
				best_d = d
				best = cpos
	if best.x < 0:
		return
	grid[best] = type
	lit[best] = true  # your own bubble lands lit
	sfx("hit", 1.3)
	var cluster: Array = _cluster(best, type)
	var popped: int = 0
	if cluster.size() >= 3:
		var dark_popped: int = 0
		for cpos in cluster:
			if not lit.has(cpos):
				dark_popped += 1
			burst(_center(cpos), bubble_cols[type], 10, 240.0)
			grid.erase(cpos)
			lit.erase(cpos)
		popped = cluster.size()
		add_score(cluster.size() * 40, _center(best), bubble_cols[type])
		if dark_popped > 0:
			add_score(dark_popped * 25, _center(best) + Vector2(0, -52), accent())
			popup(_center(best) + Vector2(0, -96), "Blind pop! +%d" % (dark_popped * 25), accent())
		sfx("pop", 0.95 + float(cluster.size()) * 0.04)
		buzz(22)
		popped += _drop_hanging()
		_release_fireflies(_center(best), mini(2 + cluster.size(), 7))
	else:
		sfx("tap", 0.8)
	# Darkness creeps back down over the highest lit row, and the
	# whole cluster slowly descends. Both only while dark bubbles
	# remain above — once everything is lit, the night is beaten.
	if state == ST_PLAYING and _dark_count() > 0:
		if shots % 7 == 0:
			_darkness_creeps()
		if shots % 14 == 0:
			offset_y += _row_h()
			popup(Vector2(W() / 2.0, 152.0), "The night sinks closer!", Color(0.85, 0.80, 1.0))
			sfx("fail", 1.25)
			do_shake(4.0)
	_check_end()

func _drop_hanging() -> int:
	var anchored: Dictionary = _anchored()
	var dropped: int = 0
	for k in grid.keys():
		if not anchored.has(k):
			burst(_center(k), bubble_cols[int(grid[k])], 6, 170.0)
			grid.erase(k)
			lit.erase(k)
			dropped += 1
	if dropped > 0:
		add_score(dropped * 60, Vector2(W() / 2.0, 330.0), accent2())
		popup(Vector2(W() / 2.0, 374.0), "Dropped %d!" % dropped, accent2())
		sfx("collect", 0.95)
	return dropped

# Fireflies pick the nearest still-dark bubbles and fly to them.
func _release_fireflies(from_pos: Vector2, count: int) -> void:
	var dark: Array = []
	for k in grid.keys():
		if not lit.has(k):
			dark.append(k)
	if dark.is_empty():
		# Nothing left to light: a celebratory swirl + bonus.
		add_score(100, from_pos + Vector2(0, -70), accent())
		popup(from_pos + Vector2(0, -114), "All lit! +100", accent())
		for i in 5:
			fireflies.append({"p": from_pos, "target": Vector2i(-1, -1),
				"t": 0.0, "seed": rng.randf() * TAU})
		sfx("collect", 1.2)
		return
	dark.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		return from_pos.distance_squared_to(_center(a)) < from_pos.distance_squared_to(_center(b)))
	var sent: int = 0
	for k in dark:
		if sent >= count:
			break
		var already: bool = false
		for f in fireflies:
			if (f["target"] as Vector2i) == k:
				already = true
				break
		if already:
			continue
		fireflies.append({"p": from_pos + Vector2(rng.randf_range(-24, 24),
			rng.randf_range(-16, 16)), "target": k, "t": 0.0, "seed": rng.randf() * TAU})
		sent += 1
	if sent > 0:
		popup(from_pos + Vector2(0, -70), "Fireflies away!", accent())
		sfx("success", 1.25)

func _tick_fireflies(delta: float) -> void:
	var i: int = fireflies.size() - 1
	while i >= 0:
		var f: Dictionary = fireflies[i]
		f["t"] = float(f["t"]) + delta
		var target: Vector2i = f["target"]
		var p: Vector2 = f["p"]
		if target.x < 0 or not grid.has(target):
			# Celebratory / orphaned firefly: spiral up and fade.
			p += Vector2(sin(float(f["t"]) * 7.0 + float(f["seed"])) * 90.0, -190.0) * delta
			f["p"] = p
			if float(f["t"]) > 1.1:
				fireflies.remove_at(i)
			i -= 1
			continue
		var goal: Vector2 = _center(target)
		var to_goal: Vector2 = goal - p
		var dist: float = to_goal.length()
		var speed: float = 560.0
		if dist < speed * delta + 6.0:
			_light_up(target)
			fireflies.remove_at(i)
		else:
			var wobble := Vector2(sin(float(f["t"]) * 11.0 + float(f["seed"])),
				cos(float(f["t"]) * 9.0 + float(f["seed"]))) * 46.0
			f["p"] = p + (to_goal.normalized() * speed + wobble) * delta
		i -= 1

# A firefly lands: it lights its bubble and every neighbour, for good.
func _light_up(target: Vector2i) -> void:
	var newly: int = 0
	var cells: Array = [target]
	cells.append_array(_neighbours(target))
	for cpos in cells:
		if grid.has(cpos) and not lit.has(cpos):
			lit[cpos] = true
			newly += 1
			burst(_center(cpos), accent(), 7, 170.0)
	if newly > 0:
		lit_total += newly
		add_score(newly * 15, _center(target) + Vector2(0, -cell * 0.62), accent())
		sfx("collect", 1.3)
		buzz(14)
		if _dark_count() == 0:
			popup(Vector2(W() / 2.0, 300.0), "The whole night is lit!", accent())
			burst(Vector2(W() / 2.0, 340.0), accent(), 34, 340.0)
			sfx("success", 1.15)
		_check_end()

# Darkness swallows the highest lit row again (one row per creep).
func _darkness_creeps() -> void:
	var top_lit_row: int = 99
	for k in grid.keys():
		if lit.has(k):
			top_lit_row = mini(top_lit_row, (k as Vector2i).y)
	if top_lit_row >= 99:
		return
	# Only creep if there is still darkness above that row.
	var dark_above: bool = false
	for k in grid.keys():
		if not lit.has(k) and (k as Vector2i).y < top_lit_row:
			dark_above = true
			break
	if not dark_above:
		return
	var swallowed: int = 0
	for k in grid.keys():
		if (k as Vector2i).y == top_lit_row and lit.has(k):
			lit.erase(k)
			swallowed += 1
	if swallowed > 0:
		popup(Vector2(W() / 2.0, 152.0), "Darkness creeps down!", Color(0.80, 0.78, 1.0))
		sfx("fail", 1.35)
		do_shake(3.0)

func _check_end() -> void:
	if state != ST_PLAYING:
		return
	if grid.is_empty():
		add_score(500 + maxi(0, shots_limit - shots) * 20, Vector2(W() / 2.0, 320.0), accent())
		game_over(true, "Board cleared in %d shots — every colour found." % shots)
		return
	if score >= score_target:
		add_score(300 + maxi(0, shots_limit - shots) * 15, Vector2(W() / 2.0, 320.0), accent())
		game_over(true, "Target reached in %d shots. The fireflies approve." % shots)
		return
	for k in grid.keys():
		if _center(k).y > drop_line_y:
			game_over(false, "Bubbles crossed the line. %d still hid in the dark." % _dark_count())
			return
	if shots >= shots_limit and flying.is_empty() and fireflies.is_empty():
		game_over(false, "Out of bubbles. Score %d / %d, %d still in the dark." % [score, score_target, _dark_count()])

func hud_text() -> String:
	var total: int = maxi(1, grid.size())
	var pct: int = int(round(100.0 * float(total - _dark_count()) / float(total)))
	return "Lv %d Lit %d%%" % [level, pct]

# ---------------------------------------------------------------- drawing
func _draw_bubble(c: Control, center: Vector2, type: int, r: float, is_lit: bool) -> void:
	if not is_lit:
		# Silhouette: near-black glass, faint rim, a sleepy question mark.
		c.draw_circle(center, r, Color(0.05, 0.06, 0.13, 0.96))
		c.draw_arc(center, r, 0, TAU, 36, Color(0.55, 0.62, 0.95, 0.40), 2.5, true)
		c.draw_circle(center + Vector2(-r * 0.34, -r * 0.40), r * 0.18, Color(1, 1, 1, 0.10))
		var qa: float = 0.30 + 0.16 * sin(time_alive * 2.4 + center.x * 0.05 + center.y * 0.04)
		dtext(c, "?", center, int(r * 0.95), Color(0.75, 0.82, 1.0, qa))
		return
	var colr: Color = bubble_cols[type]
	# warm halo: lit bubbles glow against the night
	c.draw_circle(center, r * 1.22, Color(colr, 0.16))
	c.draw_circle(center, r, colr)
	c.draw_arc(center, r, 0, TAU, 36, Color(1, 1, 1, 0.60), 2.5, true)
	c.draw_circle(center + Vector2(-r * 0.34, -r * 0.38), r * 0.26, Color(1, 1, 1, 0.68))
	match type:
		0: c.draw_polygon(star_points(center, r * 0.42, r * 0.20), PackedColorArray([Color(1, 1, 1, 0.88)]))
		1: c.draw_circle(center, r * 0.30, Color(1, 1, 1, 0.88))
		2: c.draw_polygon(PackedVector2Array([center + Vector2(0, -r * 0.42),
			center + Vector2(r * 0.40, r * 0.34), center + Vector2(-r * 0.40, r * 0.34)]),
			PackedColorArray([Color(1, 1, 1, 0.88)]))
		3: rrect(c, Rect2(center - Vector2(r * 0.30, r * 0.30), Vector2(r * 0.60, r * 0.60)), int(r * 0.16), Color(1, 1, 1, 0.88))
		4: c.draw_polygon(heart_points(center, r * 0.52), PackedColorArray([Color(1, 1, 1, 0.88)]))

func _draw_firefly(c: Control, pos: Vector2, seed: float, big: bool) -> void:
	var glow_r: float = 30.0 if big else 19.0
	var pulse: float = 0.72 + 0.28 * sin(time_alive * 7.0 + seed)
	c.draw_circle(pos, glow_r, Color(1.0, 0.90, 0.42, 0.16 * pulse))
	c.draw_circle(pos, glow_r * 0.55, Color(1.0, 0.92, 0.50, 0.30 * pulse))
	# wings
	var flap: float = sin(time_alive * 26.0 + seed) * 0.5
	for side in [-1.0, 1.0]:
		var wing: Vector2 = pos + Vector2(side * (11.0 if big else 8.0), -7.0 - flap * 4.0)
		c.draw_circle(wing, 8.0 if big else 6.0, Color(1, 1, 1, 0.42))
	# body + glowing tail
	c.draw_circle(pos + Vector2(0, -4), 6.5 if big else 5.0, Color(0.16, 0.14, 0.10))
	c.draw_circle(pos + Vector2(0, 5), 8.0 if big else 6.0,
		Color(1.0, 0.88, 0.36, 0.55 + 0.45 * pulse))

func draw_game(c: Control) -> void:
	_layout()
	# moon + pine silhouettes
	var moon := Vector2(76.0, 736.0)
	c.draw_circle(moon, 44.0, Color(0.98, 0.95, 0.82, 0.16))
	c.draw_circle(moon, 32.0, Color(0.98, 0.95, 0.82))
	c.draw_circle(moon + Vector2(13, -8), 27.0, bg_top().lerp(bg_bot(), 0.12))
	for i in 7:
		var tx: float = 26.0 + float(i) * (W() - 52.0) / 6.0
		var th: float = 120.0 + 46.0 * (0.5 + 0.5 * sin(float(i) * 2.7))
		var base_y: float = H() - 30.0
		c.draw_polygon(PackedVector2Array([
			Vector2(tx - 44, base_y), Vector2(tx + 44, base_y), Vector2(tx, base_y - th)]),
			PackedColorArray([Color(0.03, 0.10, 0.10, 0.85)]))
		c.draw_polygon(PackedVector2Array([
			Vector2(tx - 32, base_y - th * 0.42), Vector2(tx + 32, base_y - th * 0.42),
			Vector2(tx, base_y - th * 1.22)]),
			PackedColorArray([Color(0.04, 0.13, 0.12, 0.85)]))
	c.draw_rect(Rect2(0, H() - 34, W(), 34), Color(0.03, 0.09, 0.09, 0.95))
	# goal bar under the HUD
	var bar := Rect2(28.0, 108.0, W() - 56.0, 52.0)
	rrect(c, bar, 18, panel_col(), Color(1, 1, 1, 0.30), 2)
	var frac: float = clampf(float(score) / float(maxi(1, score_target)), 0.0, 1.0)
	if frac > 0.01:
		rrect(c, Rect2(bar.position + Vector2(5, 5), Vector2((bar.size.x - 10.0) * frac, bar.size.y - 10.0)),
			13, Color(accent(), 0.45))
	dtext(c, "Target %d  •  Dark %d  •  Shots %d" % [score_target, _dark_count(),
		maxi(0, shots_limit - shots)], bar.get_center(), 28, ink())
	# darkness veil over the unlit upper board
	var veil_bottom: float = origin.y + offset_y
	for k in grid.keys():
		if not lit.has(k):
			veil_bottom = maxf(veil_bottom, _center(k).y + cell * 0.55)
	if _dark_count() > 0:
		c.draw_rect(Rect2(origin.x - 14, origin.y + offset_y - 16,
			cell * (COLS + 0.5) + 28, veil_bottom - origin.y - offset_y + 16),
			Color(0.01, 0.02, 0.07, 0.34))
	# danger line
	var x: float = 20.0
	while x < W() - 20.0:
		c.draw_line(Vector2(x, drop_line_y), Vector2(minf(x + 26.0, W() - 20.0), drop_line_y),
			Color(1.0, 0.45, 0.40, 0.75), 4.0, true)
		x += 44.0
	rrect(c, Rect2(W() - 156.0, drop_line_y - 41.0, 140, 38), 19, Color(0, 0, 0, 0.72))
	dtext(c, "DANGER", Vector2(W() - 86.0, drop_line_y - 22.0), 26, Color(1.0, 0.68, 0.60))
	# bubbles: silhouettes above, glowing colours below
	for k in grid.keys():
		_draw_bubble(c, _center(k), int(grid[k]), cell * 0.47, lit.has(k))
	# aim guide with one wall bounce preview
	if aiming and flying.is_empty():
		var p: Vector2 = _shooter()
		var v := Vector2(cos(aim_angle), sin(aim_angle))
		var r: float = cell * 0.48
		for i in range(1, 17):
			p += v * 42.0
			if p.x < origin.x + r:
				p.x = origin.x + r + (origin.x + r - p.x)
				v.x = absf(v.x)
			if p.x > origin.x + cell * (COLS + 0.5) - r:
				p.x = origin.x + cell * (COLS + 0.5) - r - (p.x - (origin.x + cell * (COLS + 0.5) - r))
				v.x = -absf(v.x)
			if p.y < origin.y + offset_y + 10.0:
				break
			c.draw_circle(p, maxf(2.6, 6.0 - float(i) * 0.22),
				Color(1.0, 0.94, 0.62, 0.62 - float(i) * 0.03))
	if not flying.is_empty():
		_draw_bubble(c, flying["p"], int(flying["type"]), cell * 0.47, true)
	# released fireflies in flight + a few ambient wanderers
	for f in fireflies:
		_draw_firefly(c, f["p"], float(f["seed"]), true)
	for i in 6:
		var ax: float = W() * (0.12 + 0.15 * float(i)) + sin(time_alive * 0.7 + float(i) * 2.3) * 34.0
		var ay: float = H() - 330.0 + sin(time_alive * 1.1 + float(i) * 1.7) * 42.0
		_draw_firefly(c, Vector2(ax, ay), float(i) * 1.93, false)
	# lantern jar shooter
	var sh: Vector2 = _shooter()
	var dir := Vector2(cos(aim_angle), sin(aim_angle))
	c.draw_line(sh - dir * 8.0 + Vector2(0, 58), sh + dir * 52.0, Color(0.42, 0.30, 0.16), 10.0, true)
	c.draw_polygon(star_points(sh + dir * 62.0, 15.0, 7.0), PackedColorArray([accent()]))
	# jar body below the loaded bubble
	var jar := Rect2(sh + Vector2(-58, 40), Vector2(116, 104))
	rrect(c, jar, 26, Color(0.75, 0.90, 1.0, 0.20), Color(1, 1, 1, 0.55), 3)
	rrect(c, Rect2(sh + Vector2(-44, 26), Vector2(88, 20)), 9, Color(0.55, 0.38, 0.22),
		Color(1, 1, 1, 0.35), 2)
	for i in 4:
		var fp := sh + Vector2(-34.0 + float(i) * 23.0 + sin(time_alive * 2.6 + float(i) * 2.1) * 7.0,
			82.0 + cos(time_alive * 3.1 + float(i) * 1.6) * 16.0)
		_draw_firefly(c, fp, float(i) * 2.71, false)
	if flying.is_empty():
		_draw_bubble(c, sh, current, cell * 0.47, true)
	# next bubble jar (right) + shots left (left)
	var next_pos := Vector2(sh.x + 196.0, sh.y + 44.0)
	rrect(c, Rect2(next_pos + Vector2(-44, -44), Vector2(88, 100)), 22,
		Color(0.75, 0.90, 1.0, 0.16), Color(1, 1, 1, 0.45), 2)
	_draw_bubble(c, next_pos + Vector2(0, 8), next_b, cell * 0.36, true)
	dtext(c, "Next", next_pos + Vector2(0, -66), 26, Color(1, 1, 1), false)
	var left_pos := Vector2(sh.x - 196.0, sh.y + 44.0)
	dtext(c, "Shots", left_pos + Vector2(0, -40), 26, Color(1, 1, 1), false)
	dtext(c, str(maxi(0, shots_limit - shots)), left_pos + Vector2(0, 4), 52,
		Color(1.0, 0.62, 0.55) if shots_limit - shots <= 5 else ink())
	dtext(c, "left", left_pos + Vector2(0, 46), 26, Color(1, 1, 1), false)

func selftest_step(i: int) -> void:
	# Bot: every 9 steps, evaluate reachable landing cells by the true
	# cluster they would pop (preferring lit, visible matches, like a
	# player who has earned some light), then shoot the best one.
	if i % 9 != 3 or not flying.is_empty():
		return
	var sh: Vector2 = _shooter()
	var best_angle: float = -PI / 2.0
	var best_value: float = -1e12
	for y in 12:
		var n: int = COLS - (1 if y % 2 == 1 else 0)
		for x in n:
			var cpos := Vector2i(x, y)
			if grid.has(cpos):
				continue
			if y > 0 and _neighbours(cpos).is_empty():
				continue
			var target: Vector2 = _center(cpos)
			var ang: float = (target - sh).angle()
			if ang < -PI + 0.30 or ang > -0.30:
				continue
			grid[cpos] = current
			lit[cpos] = true
			var cluster: Array = _cluster(cpos, current)
			var lit_in_cluster: int = 0
			for cp in cluster:
				if lit.has(cp):
					lit_in_cluster += 1
			grid.erase(cpos)
			lit.erase(cpos)
			var value: float = float(cluster.size()) * 100.0 + float(lit_in_cluster) * 26.0 \
				- sh.distance_to(target) * 0.05
			if cluster.size() < 3:
				value -= 260.0
			for s in range(1, 11):
				var q: Vector2 = sh.lerp(target, float(s) / 12.0)
				for k in grid.keys():
					if q.distance_to(_center(k)) < cell * 0.80:
						value -= 420.0
						break
			if value > best_value:
				best_value = value
				best_angle = ang
	press(sh + Vector2(cos(best_angle), sin(best_angle)) * 220.0)
	release(sh + Vector2(cos(best_angle), sin(best_angle)) * 220.0)

# Menu motif (extracted verbatim from core draw_menu_art, "firefly" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	# dark silhouette bubbles above, glowing lit bubbles below
	for ff_dark in [Vector2(-64, -76), Vector2(0, -94), Vector2(64, -76)]:
		c.draw_circle(center + ff_dark, 31, Color(0.05, 0.06, 0.13, 0.96))
		c.draw_arc(center + ff_dark, 31, 0, TAU, 32, Color(0.55, 0.62, 0.95, 0.55), 3.0, true)
		dtext(c, "?", center + ff_dark, 34, Color(0.75, 0.82, 1.0, 0.45))
	var ff_lit: Array = [[Vector2(-66, -14), accent2()], [Vector2(-6, -30),
		Color(0.98, 0.42, 0.50)], [Vector2(56, -14), Color(0.45, 0.92, 0.55)]]
	for ff_spec in ff_lit:
		var ff_p: Vector2 = center + (ff_spec[0] as Vector2)
		var ff_col: Color = ff_spec[1]
		c.draw_circle(ff_p, 38, Color(ff_col, 0.18))
		c.draw_circle(ff_p, 31, ff_col)
		c.draw_arc(ff_p, 31, 0, TAU, 32, Color(1, 1, 1, 0.60), 3.0, true)
		c.draw_circle(ff_p + Vector2(-11, -12), 8, Color(1, 1, 1, 0.68))
	c.draw_polygon(star_points(center + Vector2(-6, -30), 14, 7),
		PackedColorArray([Color(1, 1, 1, 0.88)]))
	c.draw_circle(center + Vector2(-66, -14), 9, Color(1, 1, 1, 0.88))
	# fireflies rising from the pops toward the dark rows
	for ff_i in 5:
		var ff_f := center + Vector2(-78.0 + float(ff_i) * 39.0,
			34.0 - float(ff_i % 2) * 26.0 + sin(time_alive * 3.0 + float(ff_i) * 1.9) * 6.0)
		var ff_pulse: float = 0.72 + 0.28 * sin(time_alive * 7.0 + float(ff_i) * 2.2)
		c.draw_circle(ff_f, 24, Color(1.0, 0.90, 0.42, 0.18 * ff_pulse))
		c.draw_circle(ff_f + Vector2(-10, -7), 7, Color(1, 1, 1, 0.42))
		c.draw_circle(ff_f + Vector2(10, -7), 7, Color(1, 1, 1, 0.42))
		c.draw_circle(ff_f + Vector2(0, -4), 6, Color(0.16, 0.14, 0.10))
		c.draw_circle(ff_f + Vector2(0, 5), 8,
			Color(1.0, 0.88, 0.36, 0.55 + 0.45 * ff_pulse))
	# lantern jar with the loaded bubble above it
	c.draw_circle(center + Vector2(0, 58), 27, accent())
	c.draw_arc(center + Vector2(0, 58), 27, 0, TAU, 32, Color(1, 1, 1, 0.60), 3.0, true)
	c.draw_circle(center + Vector2(-9, 48), 7, Color(1, 1, 1, 0.68))
	rrect(c, Rect2(center + Vector2(-56, 84), Vector2(112, 40)), 16,
		Color(0.75, 0.90, 1.0, 0.22), Color(1, 1, 1, 0.55), 3)
	rrect(c, Rect2(center + Vector2(-42, 76), Vector2(84, 16)), 8,
		Color(0.55, 0.38, 0.22), Color(1, 1, 1, 0.35), 2)
	for ff_j in 3:
		c.draw_circle(center + Vector2(-30.0 + float(ff_j) * 30.0, 104.0), 7,
			Color(1.0, 0.88, 0.36, 0.85))
	c.draw_polygon(star_points(center + Vector2(96, -104), 16, 7),
		PackedColorArray([accent()]))
