# Potion Bubble Cauldron — bubble shooter where matching three potion
# drops brews a magic effect that depends on the colour popped:
# red blasts, blue recolours, green shrinks, purple is a wild star,
# gold pays bonus points and pushes the brew back up.
extends "res://scripts/core.gd"

const COLS := 9
const RED := 0
const BLUE := 1
const GREEN := 2
const PURPLE := 3
const GOLD := 4
var rows_max: int = 14
var grid: Dictionary = {}     # Vector2i -> potion type 0..4
var cell: float = 72.0
var origin := Vector2.ZERO
var offset_y: float = 0.0     # how far the brew has descended
var current: int = RED
var next_b: int = BLUE
var flying: Dictionary = {}   # {p, v, type} empty = none
var aim_angle: float = -PI / 2.0
var aiming: bool = false
var shots: int = 0
var shots_limit: int = 26
var brews: int = 0
var brews_goal: int = 8
var score_target: int = 2100
var descend_every: int = 5
var drop_line_y: float = 0.0
var drop_cols: Array[Color] = [Color(0.96, 0.34, 0.30), Color(0.30, 0.66, 1.0),
	Color(0.38, 0.92, 0.46), Color(0.76, 0.48, 1.0), Color(1.0, 0.80, 0.26)]
var effect_names: Array[String] = ["Ember Blast!", "Tide Recolour!", "Shrink Brew!",
	"Star Wild!", "Golden Rise!"]

func game_config() -> Dictionary:
	return {
		"title": "Potion Bubble Cauldron",
		"subtitle": "Match three drops. Brew the magic.",
		"howto": "Drag to aim, release to fling a\ndrop. Match 3+ of a colour to pop\nand brew:\nRed blasts nearby drops. Blue\nrecolours neighbours to the drop\nloaded next (not the Next flask).\nGreen removes the ring around\nthe cluster. Purple is wild and\npops its ring. Gold: bonus, brew\nrises.\nHit the score target and brew\ngoal before drops run out. Cross\nthe danger line and the brew is\nruined. It sinks every few shots!",
		"hint": "Drag to aim, release to fling a drop",
		"motif": "bubbles",
		"has_levels": true,
		"bg_top": Color(0.114, 0.063, 0.200), "bg_bot": Color(0.227, 0.078, 0.314),
		"accent": Color(0.780, 0.490, 1.0), "accent2": Color(0.490, 1.0, 0.540),
		"panel": Color(0.141, 0.078, 0.251, 0.94),
	}

func _layout() -> void:
	cell = minf((W() - 44.0) / (COLS + 0.5), 76.0)
	origin = Vector2((W() - cell * (COLS + 0.5)) / 2.0, 184.0)
	drop_line_y = origin.y + cell * 0.87 * 11.2

func _row_h() -> float:
	return cell * 0.87

func _shooter() -> Vector2:
	return Vector2(W() / 2.0, H() - 252.0)

func _center(p: Vector2i) -> Vector2:
	var off: float = cell * 0.5 if p.y % 2 == 1 else 0.0
	return origin + Vector2((float(p.x) + 0.5) * cell + off,
		(float(p.y) + 0.5) * _row_h() + offset_y)

func reset_game() -> void:
	_layout()
	grid.clear()
	flying.clear()
	shots = 0
	brews = 0
	offset_y = 0.0
	score_target = 2100 + mini(level - 1, 2) * 450  # cap 3000: 26 fixed drops + capped field hold ~89 bubbles (~40-60pts each); 12900 at L25 was unreachable (Pass 10)
	brews_goal = 8 + mini(level - 1, 4)
	shots_limit = 26
	descend_every = 5 if level < 4 else 4
	var start_rows: int = mini(5 + level, 8)
	var r := RandomNumberGenerator.new()
	r.seed = 9100 + level * 733
	for y in start_rows:
		var n: int = COLS - (1 if y % 2 == 1 else 0)
		for x in n:
			if r.randf() < 0.07:
				continue
			# Clustered generation: often copy a neighbour's colour so
			# matchable pairs and triples are always on the board.
			var copied: int = -1
			if x > 0 and grid.has(Vector2i(x - 1, y)) and r.randf() < 0.52:
				copied = int(grid[Vector2i(x - 1, y)])
			elif y > 0 and grid.has(Vector2i(x, y - 1)) and r.randf() < 0.52:
				copied = int(grid[Vector2i(x, y - 1)])
			if copied >= 0:
				grid[Vector2i(x, y)] = copied
			else:
				grid[Vector2i(x, y)] = _random_type(r)
	current = _pick_drop()
	next_b = _pick_drop()
	aim_angle = -PI / 2.0
	aiming = false

func _random_type(r: RandomNumberGenerator) -> int:
	var roll: float = r.randf()
	if roll < 0.30:
		return RED
	if roll < 0.58:
		return BLUE
	if roll < 0.84:
		return GREEN
	if roll < 0.93:
		return PURPLE
	return GOLD

# Next drop: usually a colour that already has a pair on the board, so
# good shots are almost always available; sometimes a wild purple.
func _pick_drop() -> int:
	if rng.randf() < 0.12:
		return PURPLE
	var paired: Array = []
	var present: Array = []
	for t in [RED, BLUE, GREEN, GOLD]:
		var count: int = 0
		for k in grid.keys():
			if int(grid[k]) == t:
				count += 1
		if count > 0:
			present.append(t)
		if count >= 2:
			paired.append(t)
	if not paired.is_empty():
		return int(paired[rng.randi_range(0, paired.size() - 1)])
	if not present.is_empty():
		return int(present[rng.randi_range(0, present.size() - 1)])
	return rng.randi_range(0, 2)

func _neighbours(p: Vector2i) -> Array:
	var odd: bool = p.y % 2 == 1
	var dirs: Array = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, -1), Vector2i(0, 1),
		Vector2i(1 if odd else -1, -1), Vector2i(1 if odd else -1, 1)]
	var out: Array = []
	for d in dirs:
		var n: Vector2i = p + d
		if n.x >= 0 and n.y >= 0 and n.x < COLS and grid.has(n):
			out.append(n)
	return out

# Cluster of `type` from start; purple wilds join any colour's cluster.
func _cluster_mixed(start: Vector2i, type: int) -> Array:
	var seen: Dictionary = {start: true}
	var stack: Array = [start]
	var out: Array = []
	while not stack.is_empty():
		var p: Vector2i = stack.pop_back()
		out.append(p)
		for n in _neighbours(p):
			if seen.has(n):
				continue
			var nt: int = int(grid[n])
			if nt == type or nt == PURPLE:
				seen[n] = true
				stack.append(n)
	return out

# Cluster a drop of `type` landing on start would pop (best colour for wild).
func _cluster_for(start: Vector2i, type: int) -> Array:
	if type != PURPLE:
		return _cluster_mixed(start, type)
	var best: Array = []
	for t in [RED, BLUE, GREEN, GOLD]:
		var cl: Array = _cluster_mixed(start, t)
		if cl.size() > best.size():
			best = cl
	return best

func _anchored() -> Dictionary:
	var seen: Dictionary = {}
	var stack: Array = []
	for k in grid.keys():
		if (k as Vector2i).y == 0:
			seen[k] = true
			stack.append(k)
	while not stack.is_empty():
		var p: Vector2i = stack.pop_back()
		for n in _neighbours(p):
			if not seen.has(n):
				seen[n] = true
				stack.append(n)
	return seen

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
	flying = {"p": _shooter(), "v": Vector2(cos(aim_angle), sin(aim_angle)) * 1260.0,
		"type": current}
	current = next_b
	next_b = _pick_drop()
	shots += 1
	sfx("shoot", 1.05)
	burst(_shooter() + Vector2(0, 26), drop_cols[int(flying["type"])], 8, 150.0)

func tick_game(delta: float) -> void:
	if flying.is_empty():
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
	sfx("hit", 1.35)
	var cluster: Array = _cluster_for(best, type)
	if cluster.size() >= 3:
		_brew(cluster, type, best)
	else:
		sfx("tap", 0.8)
	_check_end()

# Pop a matched cluster and trigger its colour's brew effect.
func _brew(cluster: Array, type: int, land_cell: Vector2i) -> void:
	brews += 1
	var in_cluster: Dictionary = {}
	for cpos in cluster:
		in_cluster[cpos] = true
	# Ring of neighbours around the cluster, gathered before popping.
	var ring: Array = []
	var ring_seen: Dictionary = {}
	for cpos in cluster:
		for n in _neighbours(cpos):
			if not in_cluster.has(n) and not ring_seen.has(n):
				ring_seen[n] = true
				ring.append(n)
	for cpos in cluster:
		burst(_center(cpos), drop_cols[int(grid[cpos])], 11, 250.0)
		grid.erase(cpos)
	add_score(cluster.size() * 40, _center(land_cell), drop_cols[type])
	sfx("pop", 0.95 + float(cluster.size()) * 0.04)
	buzz(24)
	var fx_pos: Vector2 = _center(land_cell) + Vector2(0, -cell * 0.95)
	popup(fx_pos, effect_names[type], drop_cols[type].lightened(0.25))
	match type:
		RED:
			# Blast: everything within reach of the cluster pops too.
			var blasted: Array = []
			for k in grid.keys():
				for cpos in cluster:
					if _center(k).distance_to(_center(cpos)) <= cell * 1.78:
						blasted.append(k)
						break
			for k in blasted:
				burst(_center(k), Color(1.0, 0.55, 0.30), 9, 300.0)
				grid.erase(k)
			if not blasted.is_empty():
				add_score(blasted.size() * 30, fx_pos + Vector2(0, -46), Color(1.0, 0.62, 0.40))
			do_shake(7.0)
			sfx("hit", 0.65)
		BLUE:
			# Recolour the ring to the next drop's colour (wilds stay wild).
			var target: int = current
			if target == PURPLE:
				target = next_b if next_b != PURPLE else BLUE
			var changed: int = 0
			for n in ring:
				if grid.has(n) and int(grid[n]) != PURPLE and int(grid[n]) != target:
					grid[n] = target
					changed += 1
					burst(_center(n), drop_cols[target], 7, 190.0)
			if changed > 0:
				add_score(changed * 25, fx_pos + Vector2(0, -46), drop_cols[BLUE].lightened(0.3))
			sfx("merge", 1.15)
		GREEN:
			# Shrink: the ring around the cluster fizzles away.
			var shrunk: int = 0
			for n in ring:
				if grid.has(n):
					burst(_center(n), drop_cols[GREEN], 8, 210.0)
					grid.erase(n)
					shrunk += 1
			if shrunk > 0:
				add_score(shrunk * 50, fx_pos + Vector2(0, -46), drop_cols[GREEN])
			sfx("pop", 1.45)
		PURPLE:
			# Wild star: the ring pops in a starburst.
			var starred: int = 0
			for n in ring:
				if grid.has(n):
					burst(_center(n), drop_cols[PURPLE], 10, 290.0)
					grid.erase(n)
					starred += 1
			add_score(60 + starred * 40, fx_pos + Vector2(0, -46), drop_cols[PURPLE].lightened(0.3))
			sfx("success", 1.2)
		GOLD:
			add_score(250, fx_pos + Vector2(0, -46), drop_cols[GOLD])
			offset_y = maxf(0.0, offset_y - _row_h())
			burst(Vector2(W() / 2.0, origin.y + offset_y + 40.0), drop_cols[GOLD], 26, 320.0)
			sfx("collect", 1.1)
	_drop_hanging()

func _drop_hanging() -> void:
	var anchored: Dictionary = _anchored()
	var dropped: int = 0
	for k in grid.keys():
		if not anchored.has(k):
			burst(_center(k), drop_cols[int(grid[k])], 6, 170.0)
			grid.erase(k)
			dropped += 1
	if dropped > 0:
		add_score(dropped * 60, Vector2(W() / 2.0, 330.0), accent2())
		popup(Vector2(W() / 2.0, 374.0), "Dropped %d!" % dropped, accent2())
		sfx("collect", 0.95)

func _check_end() -> void:
	if state != ST_PLAYING:
		return
	if score >= score_target and brews >= brews_goal:
		add_score(300 + maxi(0, shots_limit - shots) * 20, Vector2(W() / 2.0, 320.0), accent())
		game_over(true, "Target reached with %d brews in %d shots. The cauldron sings!" % [brews, shots])
		return
	if grid.is_empty():
		add_score(400, Vector2(W() / 2.0, 320.0), accent())
		game_over(true, "Cauldron cleared in %d shots!" % shots)
		return
	if shots >= shots_limit:
		game_over(false, "Out of drops. Score %d / %d, brews %d / %d." % [score, score_target, brews, brews_goal])
		return
	if shots % descend_every == 0:
		offset_y += _row_h()
		popup(Vector2(W() / 2.0, 150.0), "The brew sinks!", Color(1.0, 0.72, 0.60))
		sfx("fail", 1.25)
		do_shake(4.0)
	for k in grid.keys():
		if _center(k).y > drop_line_y:
			game_over(false, "Drops crossed the danger line. Brews %d / %d." % [brews, brews_goal])
			return

func hud_text() -> String:
	return "Lv %d  Brew %d/%d" % [level, brews, brews_goal]

# ---------------------------------------------------------------- drawing
func _ellipse_points(center: Vector2, rx: float, ry: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in 36:
		var a: float = float(i) / 36.0 * TAU
		pts.append(center + Vector2(cos(a) * rx, sin(a) * ry))
	return pts

func _draw_drop(c: Control, center: Vector2, type: int, r: float) -> void:
	var col: Color = drop_cols[type]
	var wob: float = 1.0 + 0.03 * sin(time_alive * 5.0 + center.x * 0.04 + center.y * 0.03)
	c.draw_circle(center, r * wob, col)
	c.draw_arc(center, r * wob, 0, TAU, 36, Color(1, 1, 1, 0.55), 2.5, true)
	c.draw_circle(center + Vector2(-r * 0.34, -r * 0.40), r * 0.24, Color(1, 1, 1, 0.70))
	var ink_col := Color(1, 1, 1, 0.92)
	match type:
		RED:  # flame
			c.draw_polygon(PackedVector2Array([center + Vector2(0, -r * 0.52),
				center + Vector2(r * 0.34, r * 0.05), center + Vector2(r * 0.20, r * 0.42),
				center + Vector2(-r * 0.20, r * 0.42), center + Vector2(-r * 0.34, r * 0.05)]),
				PackedColorArray([ink_col]))
			c.draw_circle(center + Vector2(0, r * 0.16), r * 0.16, Color(1.0, 0.72, 0.30, 0.95))
		BLUE:  # droplet
			c.draw_polygon(PackedVector2Array([center + Vector2(0, -r * 0.54),
				center + Vector2(r * 0.36, r * 0.18), center + Vector2(-r * 0.36, r * 0.18)]),
				PackedColorArray([ink_col]))
			c.draw_circle(center + Vector2(0, r * 0.18), r * 0.34, ink_col)
		GREEN:  # leaf
			var pts := PackedVector2Array()
			for i in 17:
				var t: float = float(i) / 16.0
				var along: float = lerpf(-0.48, 0.48, t) * r
				var wide: float = sin(t * PI) * r * 0.30
				pts.append(center + Vector2(along * 0.72 - wide * 0.72, -along * 0.72 - wide * 0.72))
			for i in range(16, -1, -1):
				var t2: float = float(i) / 16.0
				var along2: float = lerpf(-0.48, 0.48, t2) * r
				var wide2: float = sin(t2 * PI) * r * 0.30
				pts.append(center + Vector2(along2 * 0.72 + wide2 * 0.72, -along2 * 0.72 + wide2 * 0.72))
			c.draw_polygon(pts, PackedColorArray([ink_col]))
			c.draw_line(center + Vector2(-r * 0.34, r * 0.34), center + Vector2(r * 0.34, -r * 0.34),
				Color(0.20, 0.62, 0.28, 0.9), 3.0, true)
		PURPLE:  # star
			c.draw_polygon(star_points(center, r * 0.50, r * 0.24), PackedColorArray([ink_col]))
		GOLD:  # coin
			c.draw_circle(center, r * 0.46, Color(1.0, 0.92, 0.55, 0.95))
			c.draw_arc(center, r * 0.46, 0, TAU, 28, Color(0.85, 0.60, 0.15, 0.95), 3.0, true)
			c.draw_polygon(star_points(center, r * 0.28, r * 0.13),
				PackedColorArray([Color(0.85, 0.60, 0.15, 0.95)]))

func _draw_cauldron(c: Control) -> void:
	var cx: float = W() / 2.0
	var pot := Vector2(cx, H() - 128.0)
	# fire under the pot
	for i in 5:
		var fx: float = cx - 84.0 + float(i) * 42.0
		var fh: float = 30.0 + 12.0 * sin(time_alive * 9.0 + float(i) * 1.7)
		c.draw_polygon(PackedVector2Array([Vector2(fx - 17, H() - 18), Vector2(fx + 17, H() - 18),
			Vector2(fx, H() - 18 - fh)]), PackedColorArray([Color(1.0, 0.55, 0.22, 0.85)]))
	c.draw_polygon(PackedVector2Array([Vector2(cx - 60, H() - 16), Vector2(cx + 60, H() - 16),
		Vector2(cx, H() - 52 - 8.0 * sin(time_alive * 11.0))]),
		PackedColorArray([Color(1.0, 0.78, 0.32, 0.9)]))
	# pot body + rim + bubbling liquid in the current drop's colour
	c.draw_circle(pot, 112.0, Color(0.16, 0.15, 0.22))
	c.draw_arc(pot, 112.0, 0, TAU, 44, Color(1, 1, 1, 0.22), 3.0, true)
	c.draw_circle(pot + Vector2(-118, -34), 17.0, Color(0.16, 0.15, 0.22))
	c.draw_circle(pot + Vector2(118, -34), 17.0, Color(0.16, 0.15, 0.22))
	var rim_y: float = H() - 216.0
	rrect(c, Rect2(cx - 124, rim_y - 16, 248, 36), 16, Color(0.22, 0.20, 0.30),
		Color(1, 1, 1, 0.30), 2)
	var liquid: Color = drop_cols[current]
	c.draw_polygon(_ellipse_points(Vector2(cx, rim_y + 2), 108.0, 20.0),
		PackedColorArray([liquid.darkened(0.15)]))
	for i in 7:
		var bx: float = cx - 84.0 + float(i) * 28.0 + sin(time_alive * 2.2 + float(i) * 2.4) * 5.0
		var br: float = 5.0 + 3.5 * (0.5 + 0.5 * sin(time_alive * 3.4 + float(i) * 1.9))
		c.draw_circle(Vector2(bx, rim_y - 2.0 - br * 0.4), br, Color(liquid.lightened(0.35), 0.9))
	# steam curls
	for i in 3:
		var sx: float = cx - 62.0 + float(i) * 62.0
		var sway: float = sin(time_alive * 1.8 + float(i) * 2.1) * 9.0
		c.draw_arc(Vector2(sx + sway, rim_y - 44.0), 15.0, PI * 0.9, PI * 2.05, 16,
			Color(1, 1, 1, 0.30), 5.0, true)
	# side flasks: next drop (right) and shots left (left)
	var flask := Vector2(cx + 196.0, H() - 150.0)
	c.draw_polygon(_ellipse_points(flask + Vector2(0, 26), 42.0, 46.0),
		PackedColorArray([Color(0.75, 0.90, 1.0, 0.28)]))
	rrect(c, Rect2(flask + Vector2(-13, -52), Vector2(26, 44)), 8, Color(0.75, 0.90, 1.0, 0.35))
	rrect(c, Rect2(flask + Vector2(-16, -62), Vector2(32, 14)), 5, Color(0.55, 0.38, 0.22))
	_draw_drop(c, flask + Vector2(0, 30), next_b, cell * 0.34)
	dtext(c, "Next", flask + Vector2(0, -84), 26, Color(1, 1, 1), false)
	var left_pos := Vector2(cx - 196.0, H() - 150.0)
	dtext(c, "Drops", left_pos + Vector2(0, -44), 26, Color(1, 1, 1), false)
	dtext(c, str(maxi(0, shots_limit - shots)), left_pos + Vector2(0, 2), 52,
		Color(1.0, 0.62, 0.55) if shots_limit - shots <= 5 else ink())
	dtext(c, "left", left_pos + Vector2(0, 44), 26, Color(1, 1, 1), false)

func draw_game(c: Control) -> void:
	_layout()
	# stone wall backdrop
	for row in 9:
		var wy: float = 120.0 + float(row) * 108.0
		var shift: float = 60.0 if row % 2 == 1 else 0.0
		for col_i in 7:
			var wx: float = -40.0 + shift + float(col_i) * 122.0
			rrect(c, Rect2(wx, wy, 112, 98), 10, Color(1, 1, 1, 0.045), Color(0, 0, 0, 0.16), 2)
	# goal progress bar under the HUD
	var bar := Rect2(28.0, 116.0, W() - 56.0, 52.0)
	rrect(c, bar, 18, panel_col(), Color(1, 1, 1, 0.30), 2)
	var frac: float = clampf(float(score) / float(maxi(1, score_target)), 0.0, 1.0)
	if frac > 0.01:
		rrect(c, Rect2(bar.position + Vector2(5, 5), Vector2((bar.size.x - 10.0) * frac, bar.size.y - 10.0)),
			13, Color(accent2(), 0.35))
	dtext(c, "Target %d  •  Brew %d/%d  •  Drops %d" % [score_target, brews, brews_goal,
		maxi(0, shots_limit - shots)], bar.get_center(), 28, ink())
	# danger line
	var x: float = 20.0
	while x < W() - 20.0:
		c.draw_line(Vector2(x, drop_line_y), Vector2(minf(x + 26.0, W() - 20.0), drop_line_y),
			Color(1.0, 0.45, 0.40, 0.75), 4.0, true)
		x += 44.0
	rrect(c, Rect2(W() - 156.0, drop_line_y - 41.0, 140, 38), 19, Color(0, 0, 0, 0.72))
	dtext(c, "DANGER", Vector2(W() - 86.0, drop_line_y - 22.0), 26, Color(1.0, 0.68, 0.60))
	# hanging drops
	for k in grid.keys():
		_draw_drop(c, _center(k), int(grid[k]), cell * 0.47)
	# aim guide
	if aiming and flying.is_empty():
		var p: Vector2 = _shooter()
		var v := Vector2(cos(aim_angle), sin(aim_angle))
		for i in range(1, 15):
			var q: Vector2 = p + v * float(i) * 44.0
			if q.y < origin.y + offset_y:
				break
			c.draw_circle(q, 6.0 - float(i) * 0.22, Color(1, 1, 1, 0.55 - float(i) * 0.03))
	if not flying.is_empty():
		_draw_drop(c, flying["p"], int(flying["type"]), cell * 0.47)
	_draw_cauldron(c)
	# wand + loaded drop above the cauldron
	var sh: Vector2 = _shooter()
	var dir := Vector2(cos(aim_angle), sin(aim_angle))
	c.draw_line(sh - dir * 10.0 + Vector2(34, 44), sh + dir * 46.0, Color(0.42, 0.28, 0.16), 9.0, true)
	c.draw_polygon(star_points(sh + dir * 56.0, 15.0, 7.0), PackedColorArray([drop_cols[GOLD]]))
	if flying.is_empty():
		_draw_drop(c, sh, current, cell * 0.47)

func draw_menu_art(c: Control) -> void:
	var center := Vector2(W() * 0.5, H() * 0.365)
	c.draw_circle(center, 118.0, Color(accent(), 0.16))
	c.draw_circle(center, 92.0, Color(accent2(), 0.20))
	c.draw_arc(center, 118.0, 0, TAU, 48, Color(1, 1, 1, 0.35), 3.0, true)
	var spots: Array = [Vector2(-58, -58), Vector2(4, -78), Vector2(62, -50),
		Vector2(-30, -18), Vector2(38, -14)]
	for i in spots.size():
		_draw_drop(c, center + spots[i], i % 5, 30.0 - float(i) * 2.0)
	# mini cauldron
	var pot: Vector2 = center + Vector2(0, 62)
	c.draw_circle(pot, 66.0, Color(0.16, 0.15, 0.22))
	c.draw_arc(pot, 66.0, 0, TAU, 40, Color(1, 1, 1, 0.30), 3.0, true)
	rrect(c, Rect2(pot + Vector2(-72, -58), Vector2(144, 24)), 11, Color(0.22, 0.20, 0.30),
		Color(1, 1, 1, 0.35), 2)
	c.draw_polygon(_ellipse_points(pot + Vector2(0, -46), 62.0, 12.0),
		PackedColorArray([drop_cols[GREEN].darkened(0.10)]))
	for i in 4:
		var fx: float = pot.x - 42.0 + float(i) * 28.0
		c.draw_polygon(PackedVector2Array([Vector2(fx - 11, pot.y + 78), Vector2(fx + 11, pot.y + 78),
			Vector2(fx, pot.y + 78 - 26.0 - 7.0 * sin(time_alive * 9.0 + float(i)))]),
			PackedColorArray([Color(1.0, 0.58, 0.24, 0.9)]))

func selftest_step(i: int) -> void:
	# Bot: every 10 steps, evaluate every reachable landing cell by the
	# cluster it would pop and whether the flight path is clear, then
	# shoot the best one.
	if i % 10 != 3 or not flying.is_empty():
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
			var cluster_size: int = _cluster_for(cpos, current).size()
			grid.erase(cpos)
			var value: float = float(cluster_size) * 100.0 - sh.distance_to(target) * 0.05
			# Penalise paths blocked by hanging drops.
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
