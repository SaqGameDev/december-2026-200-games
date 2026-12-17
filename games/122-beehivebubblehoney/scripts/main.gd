# Beehive Bubble Honey — bubble shooter inside a beehive. Some
# bubbles are coated in honey (gold shell, droplet badge). When a
# match pops a honey bubble, the honey sticks to a neighbour and
# pulls one extra bubble down with it, whatever its colour — the
# lowest neighbour of each popped honey bubble (max two per pop). Popped honey and
# pulled extras fill the honey jar; fill it before your shots run
# out or the field sinks past the danger line. Tap the next bubble
# to swap it with the one you are holding.
extends "res://scripts/core.gd"

const COLS := 8
var rows_max: int = 12
var grid: Dictionary = {}     # Vector2i -> {t: type, honey: bool}
var cell: float = 60.0
var origin := Vector2.ZERO
var offset_y: float = 0.0     # how far the field has sunk
var current: int = 0
var current_honey: bool = false
var next_b: int = 1
var next_honey: bool = false
var types: int = 5
var flying: Dictionary = {}
var aim_angle: float = -PI / 2.0
var aiming: bool = false
var shots: int = 0
var shots_limit: int = 28
var jar: int = 0
var jar_quota: int = 10
var pulled_total: int = 0
var danger_y: float = 800.0
var strands: Array = []       # {from, to, t} honey pull effects
var next_rect := Rect2()
var last_say_t: float = -10.0
var bubble_cols: Array[Color] = [Color(0.93, 0.36, 0.52),
	Color(0.38, 0.80, 0.42), Color(0.32, 0.70, 0.98),
	Color(0.66, 0.48, 0.96), Color(0.97, 0.58, 0.24)]
var bubble_names: Array[String] = ["Berry", "Leaf", "Sky", "Plum", "Sun"]

func game_config() -> Dictionary:
	return {
		"title": "Beehive Bubble\nHoney",
		"subtitle": "Pop honey. Pull neighbours down.",
		"howto": "Drag to aim, release to shoot. Match 3 or more bubbles of a colour to pop them, and cut-off bubbles drop for bonus points. Tap the Next bubble to swap it with the one you hold.\n\nBubbles with a gold honey shell are sticky. When a match pops a honey bubble, its honey sticks to a neighbour and pulls one extra bubble down with it, whatever its colour (up to two extras per pop) — always the lowest neighbour, so aim honey matches next to the bubble you want gone. A pulled bubble does not pull another.\n\nPopped honey bubbles and pulled extras fill the honey jar. Fill the jar before your shots run out or the field sinks past the danger line!",
		"hint": "Honey pulls a neighbour down",
		"motif": "beehivebubble",
		"has_levels": true,
		"bg_top": Color(0.251, 0.165, 0.047), "bg_bot": Color(0.149, 0.094, 0.024),
		"accent": Color(0.969, 0.718, 0.200), "accent2": Color(0.478, 0.780, 0.310),
		"panel": Color(0.180, 0.110, 0.027, 0.94),
	}

func _layout() -> void:
	cell = 60.0
	origin = Vector2((720.0 - cell * (COLS + 0.5)) / 2.0, 240.0)
	danger_y = 800.0
	next_rect = Rect2(48.0, 946.0, 164.0, 140.0)

func _row_h() -> float:
	return cell * 0.87

func _shooter() -> Vector2:
	return Vector2(720.0 / 2.0, 1006.0)

func _center(p: Vector2i) -> Vector2:
	var off: float = cell * 0.5 if p.y % 2 == 1 else 0.0
	return origin + Vector2((float(p.x) + 0.5) * cell + off,
		(float(p.y) + 0.5) * _row_h() + offset_y)

func _btype(p: Vector2i) -> int:
	var b: Dictionary = grid[p]
	return int(b["t"])

func _bhoney(p: Vector2i) -> bool:
	var b: Dictionary = grid[p]
	return bool(b["honey"])

func _honey_count() -> int:
	var count: int = 0
	for k in grid.keys():
		var p: Vector2i = k
		if _bhoney(p):
			count += 1
	return count

func _say(text: String, color: Color, pos: Vector2) -> void:
	if time_alive - last_say_t < 0.55:
		return
	last_say_t = time_alive
	popup(pos, text, color)

func reset_game() -> void:
	_layout()
	grid.clear()
	flying.clear()
	strands.clear()
	shots = 0
	offset_y = 0.0
	jar = 0
	pulled_total = 0
	last_say_t = -10.0
	types = 5
	var start_rows: int = mini(7 + int((level - 1) / 2), 9)
	# Patch 10: cap quota — shots cap at 34 and honey supply is
	# ~20 initial + ~28% of shots; uncapped L25 quota 63 outran it.
	jar_quota = mini(15 + (level - 1) * 2, 27)
	shots_limit = 28 + mini(level - 1, 6)
	var r := RandomNumberGenerator.new()
	r.seed = 12203 + level * 104729
	for y in start_rows:
		var n: int = COLS - (1 if y % 2 == 1 else 0)
		for x in n:
			if r.randf() < 0.05:
				continue
			var copied: int = -1
			if x > 0 and grid.has(Vector2i(x - 1, y)) and r.randf() < 0.32:
				copied = _btype(Vector2i(x - 1, y))
			elif y > 0 and grid.has(Vector2i(x, y - 1)) and r.randf() < 0.32:
				copied = _btype(Vector2i(x, y - 1))
			var t: int = copied if copied >= 0 else r.randi_range(0, types - 1)
			grid[Vector2i(x, y)] = {"t": t, "honey": r.randf() < 0.22}
	var anchored: Dictionary = _anchored()
	for k in grid.keys():
		if not anchored.has(k):
			grid.erase(k)
	# Guarantee plenty of honey on show from the first shot.
	var keys: Array = grid.keys()
	for i in range(keys.size() - 1, 0, -1):  # seeded shuffle (Patch 4)
		var j := r.randi_range(0, i)
		var tmp = keys[i]; keys[i] = keys[j]; keys[j] = tmp
	var want_honey: int = mini(7 + level, 12)
	var have_honey: int = _honey_count()
	for k in keys:
		if have_honey >= want_honey:
			break
		var p: Vector2i = k
		if not _bhoney(p):
			var b: Dictionary = grid[p]
			b["honey"] = true
			grid[p] = b
			have_honey += 1
	var first: Dictionary = _pick_bubble()
	current = int(first["t"])
	current_honey = bool(first["honey"])
	var second: Dictionary = _pick_bubble()
	next_b = int(second["t"])
	next_honey = bool(second["honey"])
	aim_angle = -PI / 2.0
	aiming = false

func _pick_bubble() -> Dictionary:
	var present: Array = []
	for k in grid.keys():
		var p: Vector2i = k
		var t: int = _btype(p)
		if not present.has(t):
			present.append(t)
	var t: int = rng.randi_range(0, types - 1)
	if not present.is_empty() and rng.randf() < 0.88:
		t = int(present[rng.randi_range(0, present.size() - 1)])
	return {"t": t, "honey": rng.randf() < 0.28}

func _neighbours(p: Vector2i) -> Array:
	var odd: bool = p.y % 2 == 1
	var dirs: Array = [Vector2i(1, 0), Vector2i(-1, 0),
		Vector2i(0, -1), Vector2i(0, 1),
		Vector2i(1 if odd else -1, -1), Vector2i(1 if odd else -1, 1)]
	var out: Array = []
	for d in dirs:
		var np: Vector2i = p + (d as Vector2i)
		if np.x >= 0 and np.y >= 0 and np.x < COLS and grid.has(np):
			out.append(np)
	return out

func _cluster(start: Vector2i, type: int) -> Array:
	var seen: Dictionary = {start: true}
	var stack: Array = [start]
	var out: Array = []
	while not stack.is_empty():
		var p: Vector2i = stack.pop_back()
		out.append(p)
		for nb in _neighbours(p):
			var q: Vector2i = nb
			if not seen.has(q) and _btype(q) == type:
				seen[q] = true
				stack.append(q)
	return out

func _anchored() -> Dictionary:
	var seen: Dictionary = {}
	var stack: Array = []
	for k in grid.keys():
		var p: Vector2i = k
		if p.y == 0:
			seen[p] = true
			stack.append(p)
	while not stack.is_empty():
		var p2: Vector2i = stack.pop_back()
		for nb in _neighbours(p2):
			var q: Vector2i = nb
			if not seen.has(q):
				seen[q] = true
				stack.append(q)
	return seen

func press(pos: Vector2) -> void:
	pos -= _scene_off()  # Patch Pass 4 viewport
	_layout()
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
	var d: Vector2 = pos - _shooter()
	if d.length() > 24.0:
		aim_angle = clampf(d.angle(), -PI + 0.28, -0.28)

func _swap() -> void:
	if not flying.is_empty():
		sfx("tap", 0.6)
		return
	var t: int = current
	var h: bool = current_honey
	current = next_b
	current_honey = next_honey
	next_b = t
	next_honey = h
	sfx("select", 1.05)
	buzz(14)
	burst(next_rect.get_center(), accent(), 8, 160.0)

func _shoot() -> void:
	flying = {"p": _shooter(),
		"v": Vector2(cos(aim_angle), sin(aim_angle)) * 1240.0,
		"type": current, "honey": current_honey}
	current = next_b
	current_honey = next_honey
	var picked: Dictionary = _pick_bubble()
	next_b = int(picked["t"])
	next_honey = bool(picked["honey"])
	shots += 1
	sfx("shoot", 1.05)
	burst(_shooter() + Vector2(0, 34), accent(), 8, 150.0)

func tick_game(delta: float) -> void:
	var si: int = strands.size() - 1
	while si >= 0:
		strands[si]["t"] = float(strands[si]["t"]) + delta
		if float(strands[si]["t"]) > 0.85:
			strands.remove_at(si)
		si -= 1
	if flying.is_empty():
		_check_end()
		return
	var steps: int = 4
	for s in steps:
		if flying.is_empty() or state != ST_PLAYING:
			return
		var p2: Vector2 = flying["p"]
		var v: Vector2 = flying["v"]
		p2 += v * delta / float(steps)
		var r: float = cell * 0.48
		if p2.x < origin.x + r:
			p2.x = origin.x + r
			v.x = absf(v.x)
			sfx("bounce", 1.25)
		if p2.x > origin.x + cell * (COLS + 0.5) - r:
			p2.x = origin.x + cell * (COLS + 0.5) - r
			v.x = -absf(v.x)
			sfx("bounce", 1.25)
		flying["p"] = p2
		flying["v"] = v
		var hit: bool = p2.y <= origin.y + offset_y + r
		if not hit:
			for k in grid.keys():
				var q: Vector2i = k
				if p2.distance_to(_center(q)) < cell * 0.92:
					hit = true
					break
		if hit:
			_land(p2)
			return

# Which extra bubble each honey bubble in the cluster pulls down:
# its lowest neighbour outside the cluster, one per honey bubble.
func _pull_extras(cluster: Array) -> Array:
	var in_cluster: Dictionary = {}
	for q in cluster:
		in_cluster[q] = true
	var honey_cells: Array = []
	for q in cluster:
		var qp: Vector2i = q
		if _bhoney(qp):
			honey_cells.append(qp)
	honey_cells.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		return a.y > b.y)
	var extras: Array = []
	var taken: Dictionary = {}
	for hcell in honey_cells:
		if extras.size() >= 2:
			break
		var hp: Vector2i = hcell
		var best := Vector2i(-1, -1)
		for nb in _neighbours(hp):
			var q: Vector2i = nb
			if in_cluster.has(q) or taken.has(q):
				continue
			if best.x < 0 or q.y > best.y \
					or (q.y == best.y and absi(q.x - hp.x) > absi(best.x - hp.x)):
				best = q
		if best.x >= 0:
			taken[best] = true
			extras.append({"honey": hp, "extra": best})
	return extras

func _land(p: Vector2) -> void:
	var type: int = int(flying["type"])
	var honey: bool = bool(flying["honey"])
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
	grid[best] = {"t": type, "honey": honey}
	sfx("hit", 1.3)
	var cluster: Array = _cluster(best, type)
	var gained: int = 0
	var message: String = ""
	if cluster.size() >= 3:
		var extras: Array = _pull_extras(cluster)
		var honey_popped: int = 0
		for cpos in cluster:
			var q: Vector2i = cpos
			if _bhoney(q):
				honey_popped += 1
				burst(_center(q), Color(1.0, 0.76, 0.28), 14, 270.0)
			else:
				burst(_center(q), bubble_cols[type], 10, 250.0)
			grid.erase(q)
		# Sticky honey drags each extra bubble down with the pop.
		for e in extras:
			var ed: Dictionary = e
			var extra: Vector2i = ed["extra"]
			var hcell: Vector2i = ed["honey"]
			strands.append({"from": _center(hcell), "to": _center(extra),
				"t": 0.0})
			burst(_center(extra), Color(1.0, 0.70, 0.22), 18, 300.0)
			grid.erase(extra)
		pulled_total += extras.size()
		jar += honey_popped + extras.size()
		gained += cluster.size() * 40 + extras.size() * 70
		sfx("pop", 0.95 + float(cluster.size()) * 0.04)
		if not extras.is_empty():
			sfx("collect", 1.1)
		buzz(24)
		var drops: Dictionary = _drop_cutoffs()
		gained += int(drops["gained"])
		message = "+%d" % gained
		if not extras.is_empty():
			message += " Honey pull ×%d" % extras.size()
		elif int(drops["freed"]) > 0:
			message += " Dropped ×%d" % int(drops["freed"])
	else:
		sfx("tap", 0.8)
	if gained > 0:
		add_score(gained)
		_say(message, Color(1.0, 0.84, 0.42), Vector2(258.0, 906.0))
	# The field sinks a row every few shots.
	if state == ST_PLAYING and jar < jar_quota and not grid.is_empty() \
			and shots % 6 == 0:
		offset_y += _row_h()
		popup(Vector2(548.0, 906.0), "Hive sinks!", Color(1.0, 0.72, 0.45))
		sfx("bounce", 0.68)
		do_shake(3.0)
	_update_hud()
	_check_end()

# Cut-off bubbles drop for points (honey drops score extra).
func _drop_cutoffs() -> Dictionary:
	var anchored: Dictionary = _anchored()
	var freed: int = 0
	var honey_freed: int = 0
	for k in grid.keys():
		if not anchored.has(k):
			var q: Vector2i = k
			if _bhoney(q):
				honey_freed += 1
			burst(_center(q), bubble_cols[_btype(q)], 7, 190.0)
			grid.erase(q)
			freed += 1
	return {"freed": freed, "gained": freed * 40 + honey_freed * 30}

func _check_end() -> void:
	if state != ST_PLAYING:
		return
	if jar >= jar_quota:
		add_score(400 + maxi(0, shots_limit - shots) * 15,
			Vector2(720.0 / 2.0, 906.0), accent())
		burst(_shooter() + Vector2(0, -160), accent(), 40, 360.0)
		game_over(true, "Honey jar full in %d shots — %d bubbles pulled down!" %
			[shots, pulled_total])
		return
	if grid.is_empty():
		add_score(500 + maxi(0, shots_limit - shots) * 15,
			Vector2(720.0 / 2.0, 906.0), accent())
		game_over(true, "Hive cleared in %d shots. Sweet work!" % shots)
		return
	for k in grid.keys():
		var q: Vector2i = k
		if _center(q).y > danger_y:
			game_over(false, "Bubbles crossed the danger line — jar %d/%d. Pull low bubbles down with honey!" %
				[jar, jar_quota])
			return
	if shots >= shots_limit and flying.is_empty():
		game_over(false, "Out of bubbles. Jar %d/%d — pop honey to pull extras down." %
			[jar, jar_quota])

func hud_text() -> String:
	return "Lv %d Jar %d/%d" % [level, jar, jar_quota]

# ------------------------------------------------------------ drawing
func _draw_bubble(c: Control, center: Vector2, type: int, r: float,
		honey: bool) -> void:
	var colr: Color = bubble_cols[type]
	c.draw_circle(center, r * 1.16, Color(colr, 0.18))
	c.draw_circle(center, r, colr)
	c.draw_arc(center, r, 0, TAU, 36, Color(1, 1, 1, 0.65), 2.5, true)
	match type:
		0:  # berry: twin dots + stem
			c.draw_circle(center + Vector2(-r * 0.20, r * 0.16), r * 0.24,
				Color(1, 1, 1, 0.90))
			c.draw_circle(center + Vector2(r * 0.24, r * 0.26), r * 0.20,
				Color(1, 1, 1, 0.90))
			c.draw_line(center + Vector2(-r * 0.20, 0),
				center + Vector2(r * 0.22, -r * 0.42), Color(1, 1, 1, 0.9), 3.5, true)
		1:  # leaf
			var leaf := PackedVector2Array()
			for k in 17:
				var t: float = float(k) / 16.0
				leaf.append(center + Vector2(
					sin(t * PI) * r * 0.34 - t * r * 0.1,
					r * 0.44 - t * r * 0.88))
			for k in range(16, -1, -1):
				var t2: float = float(k) / 16.0
				leaf.append(center + Vector2(
					-sin(t2 * PI) * r * 0.34 - t2 * r * 0.1,
					r * 0.44 - t2 * r * 0.88))
			c.draw_polygon(leaf, PackedColorArray([Color(1, 1, 1, 0.90)]))
			c.draw_line(center + Vector2(-r * 0.10, r * 0.44),
				center + Vector2(-r * 0.10, -r * 0.40),
				Color(colr.darkened(0.25), 0.9), 3.0, true)
		2:  # cloud
			c.draw_circle(center + Vector2(-r * 0.26, r * 0.14), r * 0.26,
				Color(1, 1, 1, 0.92))
			c.draw_circle(center + Vector2(r * 0.05, -r * 0.08), r * 0.34,
				Color(1, 1, 1, 0.92))
			c.draw_circle(center + Vector2(r * 0.32, r * 0.16), r * 0.24,
				Color(1, 1, 1, 0.92))
			rrect(c, Rect2(center + Vector2(-r * 0.42, r * 0.08),
				Vector2(r * 0.84, r * 0.30)), int(r * 0.15),
				Color(1, 1, 1, 0.92))
		3:  # flower
			for k in 5:
				var pa: float = TAU * float(k) / 5.0 - PI / 2.0
				c.draw_circle(center + Vector2(cos(pa), sin(pa)) * r * 0.28,
					r * 0.22, Color(1, 1, 1, 0.90))
			c.draw_circle(center, r * 0.18, Color(1.0, 0.85, 0.40))
		_:  # sun
			for k in 8:
				var sa: float = float(k) * TAU / 8.0
				var dir := Vector2(cos(sa), sin(sa))
				c.draw_line(center + dir * r * 0.30, center + dir * r * 0.50,
					Color(1, 1, 1, 0.92), 4.0, true)
			c.draw_circle(center, r * 0.28, Color(1, 1, 1, 0.95))
	if honey:
		# Gold honey shell: glossy cap, drips and a droplet badge.
		c.draw_circle(center, r, Color(1.0, 0.72, 0.20, 0.34))
		c.draw_arc(center, r - 2.0, PI * 1.02, PI * 1.98, 26,
			Color(1.0, 0.80, 0.30, 0.95), 7.0, true)
		for k in 3:
			var dx: float = (float(k) - 1.0) * r * 0.48
			var dy: float = sqrt(maxf(0.0, r * r - dx * dx)) * 0.92
			var drip_len: float = r * (0.30 + 0.14 * float((k * 7) % 3))
			rrect(c, Rect2(center + Vector2(dx - r * 0.10, dy - r * 0.18),
				Vector2(r * 0.20, drip_len)), int(r * 0.10),
				Color(1.0, 0.74, 0.24, 0.95))
			c.draw_circle(center + Vector2(dx, dy - r * 0.18 + drip_len),
				r * 0.11, Color(1.0, 0.74, 0.24, 0.95))
		c.draw_arc(center, r, 0, TAU, 36, Color(1.0, 0.82, 0.34, 0.95), 3.5, true)
		var badge: Vector2 = center + Vector2(r * 0.66, -r * 0.66)
		var drop := PackedVector2Array([badge + Vector2(0, -r * 0.30),
			badge + Vector2(r * 0.20, r * 0.02),
			badge + Vector2(r * 0.16, r * 0.20),
			badge + Vector2(0, r * 0.30),
			badge + Vector2(-r * 0.16, r * 0.20),
			badge + Vector2(-r * 0.20, r * 0.02)])
		c.draw_polygon(drop, PackedColorArray([Color(1.0, 0.76, 0.24)]))
		c.draw_circle(badge + Vector2(-r * 0.06, r * 0.10), r * 0.055,
			Color(1, 1, 1, 0.9))
	c.draw_circle(center + Vector2(-r * 0.34, -r * 0.38), r * 0.22,
		Color(1, 1, 1, 0.65))

func _draw_bee(c: Control, pos: Vector2, s: float, phase: float) -> void:
	var flap: float = sin(time_alive * 26.0 + phase) * 0.35
	for side in [-1.0, 1.0]:
		var wing := PackedVector2Array()
		for k in 16:
			var a: float = TAU * float(k) / 16.0
			wing.append(pos + Vector2(side * s * 0.42
				+ cos(a) * s * 0.40, -s * 0.42 + sin(a) * s * 0.20
				- flap * s * 0.10))
		c.draw_polygon(wing, PackedColorArray([Color(0.85, 0.94, 1.0, 0.75)]))
	var body := PackedVector2Array()
	for k in 24:
		var a2: float = TAU * float(k) / 24.0
		body.append(pos + Vector2(cos(a2) * s * 0.62, sin(a2) * s * 0.48))
	c.draw_polygon(body, PackedColorArray([Color(0.98, 0.76, 0.24)]))
	for k in 3:
		var sx: float = (float(k) - 1.0) * s * 0.30
		var sh: float = s * 0.46 * sqrt(maxf(0.05,
			1.0 - pow(sx / (s * 0.62), 2.0)))
		c.draw_line(pos + Vector2(sx, -sh), pos + Vector2(sx, sh),
			Color(0.24, 0.16, 0.08), s * 0.16, true)
	c.draw_circle(pos + Vector2(s * 0.62, -s * 0.08), s * 0.34,
		Color(0.98, 0.80, 0.34))
	c.draw_circle(pos + Vector2(s * 0.72, -s * 0.16), s * 0.09,
		Color(0.16, 0.12, 0.06))
	c.draw_circle(pos + Vector2(s * 0.69, -s * 0.20), s * 0.035,
		Color(1, 1, 1))
	c.draw_arc(pos + Vector2(s * 0.66, s * 0.02), s * 0.16, PI * 0.1,
		PI * 0.7, 12, Color(0.24, 0.16, 0.08), 3.0, true)
	for side in [-1.0, 1.0]:
		var ant_base: Vector2 = pos + Vector2(s * 0.58 + side * s * 0.10,
			-s * 0.38)
		c.draw_line(ant_base, ant_base + Vector2(side * s * 0.14, -s * 0.26),
			Color(0.24, 0.16, 0.08), 3.5, true)
		c.draw_circle(ant_base + Vector2(side * s * 0.14, -s * 0.28),
			s * 0.07, Color(0.24, 0.16, 0.08))
	c.draw_polygon(PackedVector2Array([pos + Vector2(-s * 0.60, -s * 0.12),
		pos + Vector2(-s * 0.88, 0), pos + Vector2(-s * 0.60, s * 0.12)]),
		PackedColorArray([Color(0.24, 0.16, 0.08)]))

func _hex_points(center: Vector2, r: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for k in 6:
		var a: float = PI / 6.0 + float(k) * TAU / 6.0
		pts.append(center + Vector2(cos(a), sin(a)) * r)
	return pts

# Patch Pass 4 viewport: fixed 720x1280 scene centred on tall/tablet
# screens. draw_game draws at +_scene_off(), press/drag/release
# subtract it, and burst/popup positions (scene coords) gain it here.
# Strict no-op at base size, where ox() == oy() == 0.
func _scene_off() -> Vector2:
	return Vector2(ox(), oy())
func burst(pos: Vector2, color: Color, count: int = 18,
		speed: float = 260.0) -> void:
	super.burst(pos + _scene_off(), color, count, speed)
func popup(pos: Vector2, text: String,
		color: Color = Color(1, 0.9, 0.4)) -> void:
	super.popup(pos + _scene_off(), text, color)

func draw_game(c: Control) -> void:
	c.draw_set_transform(scene_off(), 0.0, Vector2.ONE)
	_layout()
	# Goal card: jar quota, pulls, shots and a honey progress bar.
	var bar := Rect2(28.0, 104.0, 720.0 - 56.0, 84.0)
	rrect(c, bar, 20, panel_col(), Color(1, 1, 1, 0.30), 2)
	dtext(c, "Jar %d/%d  •  Pulled ×%d  •  Shots %d" %
		[jar, jar_quota, pulled_total, maxi(0, shots_limit - shots)],
		Vector2(720.0 / 2.0, bar.position.y + 27.0), 29, ink())
	var track := Rect2(bar.position + Vector2(36, 50),
		Vector2(bar.size.x - 72.0, 20.0))
	rrect(c, track, 10, Color(0.10, 0.07, 0.03, 0.9),
		Color(1.0, 0.82, 0.40, 0.6), 2)
	var fill_w: float = track.size.x \
		* clampf(float(jar) / float(maxi(1, jar_quota)), 0.0, 1.0)
	if fill_w > 14.0:
		rrect(c, Rect2(track.position, Vector2(fill_w, track.size.y)), 10,
			Color(1.0, 0.72, 0.20))
		c.draw_circle(track.position + Vector2(fill_w - 4.0, track.size.y),
			7.0, Color(1.0, 0.72, 0.20))
	# Hive body behind the field: comb cells and dripping honey.
	var hive := Rect2(42.0, 202.0, 720.0 - 84.0, 644.0)
	rrect(c, Rect2(hive.position + Vector2(0, 8), hive.size), 46,
		Color(0, 0, 0, 0.38))
	rrect(c, hive, 46, Color(0.36, 0.22, 0.08), Color(0.98, 0.72, 0.28), 3)
	rrect(c, hive.grow(-14.0), 38, Color(0.44, 0.28, 0.10))
	var hex_r: float = 36.0
	var row_i: int = 0
	var hy: float = hive.position.y + 52.0
	while hy < hive.position.y + hive.size.y - 36.0:
		var hx: float = hive.position.x + 54.0 \
			+ (hex_r * 0.9 if row_i % 2 == 1 else 0.0)
		while hx < hive.position.x + hive.size.x - 36.0:
			var pts: PackedVector2Array = _hex_points(Vector2(hx, hy), hex_r)
			pts.append(pts[0])
			c.draw_polyline(pts, Color(1.0, 0.80, 0.38, 0.20), 3.0, true)
			hx += hex_r * 1.8
		hy += hex_r * 1.56
		row_i += 1
	for k in 7:
		var dx: float = hive.position.x + 58.0 + float(k) * 88.0
		var drip: float = 34.0 + float((k * 29) % 40) \
			+ sin(time_alive * 1.6 + float(k)) * 3.0
		rrect(c, Rect2(dx - 11.0, hive.position.y + 6.0, 22.0, drip), 11,
			Color(1.0, 0.72, 0.20, 0.85))
		c.draw_circle(Vector2(dx, hive.position.y + 6.0 + drip), 12.0,
			Color(1.0, 0.72, 0.20, 0.85))
	# Danger line across the hive.
	var dx2: float = hive.position.x + 30.0
	while dx2 < hive.position.x + hive.size.x - 30.0:
		c.draw_line(Vector2(dx2, danger_y),
			Vector2(minf(dx2 + 26.0, hive.position.x + hive.size.x - 30.0),
			danger_y), Color(1.0, 0.42, 0.36, 0.9), 4.0, true)
		dx2 += 42.0
	var danger_pill := Rect2(720.0 - 212.0, danger_y - 21.0, 140.0, 42.0)
	rrect(c, danger_pill, 21, Color(0, 0, 0, 0.62), Color(1.0, 0.50, 0.44), 2)
	dtext(c, "DANGER", danger_pill.get_center(), 26, Color(1.0, 0.72, 0.64))
	# Bubbles.
	for k in grid.keys():
		var q: Vector2i = k
		_draw_bubble(c, _center(q), _btype(q), cell * 0.47, _bhoney(q))
	# Honey strands from a pull, stretching then fading.
	for s in strands:
		var sd: Dictionary = s
		var t: float = clampf(float(sd["t"]) / 0.85, 0.0, 1.0)
		var from_p: Vector2 = sd["from"]
		var to_p: Vector2 = sd["to"]
		var alpha: float = 1.0 - t
		c.draw_line(from_p, to_p, Color(1.0, 0.72, 0.20, alpha), 11.0, true)
		c.draw_line(from_p, to_p, Color(1.0, 0.88, 0.48, alpha), 5.0, true)
		for k in range(1, 4):
			var pp: Vector2 = from_p.lerp(to_p, float(k) / 4.0) \
				+ Vector2(0, sin(t * PI) * 14.0)
			c.draw_circle(pp, 8.0 - t * 3.0, Color(1.0, 0.76, 0.26, alpha))
	# Aim guide with one wall bounce.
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
				p.x = origin.x + cell * (COLS + 0.5) - r - \
					(p.x - (origin.x + cell * (COLS + 0.5) - r))
				v.x = -absf(v.x)
			if p.y < origin.y + 8.0:
				break
			c.draw_circle(p, maxf(2.6, 6.0 - float(i) * 0.22),
				Color(1.0, 0.90, 0.55, 0.62 - float(i) * 0.03))
	if not flying.is_empty():
		_draw_bubble(c, flying["p"], int(flying["type"]), cell * 0.47,
			bool(flying["honey"]))
	# Ambient bees looping around the hive.
	for k in 2:
		var ph: float = time_alive * (0.55 + float(k) * 0.22) + float(k) * 2.6
		var bp := Vector2(720.0 / 2.0 + cos(ph) * 316.0,
			520.0 + sin(ph * 1.7) * 250.0)
		_draw_bee(c, bp, 30.0, float(k) * 1.7)
	# Grass and flowers along the bottom.
	for k in 26:
		var gx: float = 16.0 + float(k) * 28.0
		var gh: float = 44.0 + float((k * 31) % 38)
		c.draw_line(Vector2(gx, 1280.0),
			Vector2(gx + sin(time_alive * 1.8 + float(k)) * 6.0, 1280.0 - gh),
			Color(0.30, 0.62, 0.28, 0.85), 6.0, true)
	for k in 6:
		var fp := Vector2(52.0 + float(k) * 124.0, 1218.0 + float(k % 2) * 26.0)
		for p in 5:
			var pa: float = TAU * float(p) / 5.0
			c.draw_circle(fp + Vector2(cos(pa), sin(pa)) * 11.0, 10.0,
				Color(0.98, 0.62, 0.78, 0.95))
		c.draw_circle(fp, 8.0, Color(1.0, 0.85, 0.40))
	# Shooter bee holding the current bubble.
	var sh: Vector2 = _shooter()
	var dir := Vector2(cos(aim_angle), sin(aim_angle))
	c.draw_line(sh + Vector2(0, 44), sh + dir * 58.0,
		Color(0.55, 0.38, 0.16), 20.0, true)
	c.draw_line(sh + Vector2(0, 44), sh + dir * 58.0,
		Color(0.98, 0.78, 0.36), 10.0, true)
	_draw_bee(c, sh + Vector2(0, 66), 52.0, 0.0)
	if flying.is_empty():
		_draw_bubble(c, sh, current, cell * 0.47, current_honey)
		var name_pill := Rect2(sh + Vector2(-94, -86), Vector2(188, 42))
		rrect(c, name_pill, 21, Color(0, 0, 0, 0.58),
			bubble_cols[current].lightened(0.2), 2)
		dtext(c, bubble_names[current] + (" honey" if current_honey else ""),
			name_pill.get_center(), 25, Color(1, 1, 1))
	else:
		c.draw_arc(sh, cell * 0.47, 0, TAU, 32, Color(1, 1, 1, 0.35), 3.0, true)
	# Next bubble box: tap to swap.
	rrect(c, next_rect, 24, Color(1.0, 0.80, 0.38, 0.16),
		Color(1, 1, 1, 0.50), 2)
	dtext(c, "Next", next_rect.get_center() + Vector2(0, -48), 27,
		Color(1, 1, 1, 0.92), false)
	_draw_bubble(c, next_rect.get_center() + Vector2(0, 2), next_b,
		cell * 0.40, next_honey)
	dtext(c, "tap to swap", next_rect.get_center() + Vector2(0, 52), 24,
		accent(), false)
	# Honey jar box on the right.
	var jar_rect := Rect2(720.0 - 212.0, 946.0, 164.0, 140.0)
	rrect(c, jar_rect, 24, Color(1.0, 0.80, 0.38, 0.16),
		Color(1, 1, 1, 0.50), 2)
	var jar_body := Rect2(jar_rect.get_center() + Vector2(-34, -46),
		Vector2(68, 78))
	rrect(c, jar_body, 16, Color(0.92, 0.96, 1.0, 0.30),
		Color(1, 1, 1, 0.75), 3)
	var jar_fill: float = clampf(float(jar) / float(maxi(1, jar_quota)),
		0.0, 1.0)
	if jar_fill > 0.03:
		var fh: float = (jar_body.size.y - 10.0) * jar_fill
		rrect(c, Rect2(jar_body.position + Vector2(5, jar_body.size.y - 5 - fh),
			Vector2(jar_body.size.x - 10.0, fh)), 12,
			Color(1.0, 0.70, 0.18))
	rrect(c, Rect2(jar_body.position + Vector2(-6, -16),
		Vector2(jar_body.size.x + 12.0, 18.0)), 8, Color(0.62, 0.38, 0.14),
		Color(0.40, 0.24, 0.08), 2)
	dtext(c, "Jar %d/%d" % [jar, jar_quota],
		jar_rect.get_center() + Vector2(0, 52), 26, ink())
	dtext(c, "Gold shell = honey  •  Pulls a neighbour down",
		Vector2(720.0 / 2.0, 1112.0), 26, Color(1.0, 0.88, 0.60), false)
	if shots_limit - shots <= 5 and state == ST_PLAYING:
		dtext(c, "%d shots left!" % (shots_limit - shots),
			Vector2(720.0 / 2.0, 1144.0), 27, Color(1.0, 0.62, 0.55))
	else:
		dtext(c, "Honey on the field: %d" % _honey_count(),
			Vector2(720.0 / 2.0, 1144.0), 26, accent2(), false)
	c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

func selftest_step(i: int) -> void:
	# Bot: every 14 steps shoot the placement that pops most, valuing
	# honey bubbles and pulled extras highest; swap if Next is better.
	if i % 14 != 4 or not flying.is_empty():
		return
	var sh: Vector2 = _shooter()
	var best_angle: float = -PI / 2.0
	var best_value: float = -1e12
	var best_swap: bool = false
	for use_next in 2:
		var btype: int = next_b if use_next == 1 else current
		var bhoney: bool = next_honey if use_next == 1 else current_honey
		for y in 11:
			var n: int = COLS - (1 if y % 2 == 1 else 0)
			for x in n:
				var cpos := Vector2i(x, y)
				if grid.has(cpos):
					continue
				if y > 0 and _neighbours(cpos).is_empty():
					continue
				var target: Vector2 = _center(cpos)
				var ang: float = (target - sh).angle()
				if ang < -PI + 0.55 or ang > -0.55:
					continue
				grid[cpos] = {"t": btype, "honey": bhoney}
				var cluster: Array = _cluster(cpos, btype)
				var value: float = -sh.distance_to(target) * 0.05
				if cluster.size() >= 3:
					var extras: Array = _pull_extras(cluster)
					for q in cluster:
						var qp: Vector2i = q
						value += 130.0 if _bhoney(qp) else 100.0
					value += float(extras.size()) * 170.0
				else:
					value -= 320.0
					if bhoney:
						value -= 60.0
				grid.erase(cpos)
				value -= absf(ang + PI / 2.0) * 160.0
				if use_next == 1:
					value -= 40.0
				for s in range(1, 11):
					var pt: Vector2 = sh.lerp(target, float(s) / 12.0)
					for k in grid.keys():
						var kp: Vector2i = k
						if pt.distance_to(_center(kp)) < cell * 0.80:
							value -= 420.0
							break
				if value > best_value:
					best_value = value
					best_angle = ang
					best_swap = use_next == 1
	if best_swap:
		_swap()
	press(_scene_off() + (sh + Vector2(cos(best_angle), sin(best_angle)) * 220.0))
	release(_scene_off() + (sh + Vector2(cos(best_angle), sin(best_angle)) * 220.0))

# Menu motif (extracted verbatim from core draw_menu_art, "beehivebubble" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	center.y += 30.0  # clear the menu subtitle
	# hanging hive with honey drips, sticky bubbles around
	# it and a bee looping in on a dotted trail
	c.draw_line(center + Vector2(-196, -128),
		center + Vector2(196, -142), Color(0.42, 0.28, 0.14), 16.0, true)
	c.draw_line(center + Vector2(-196, -134),
		center + Vector2(196, -148), Color(0.56, 0.38, 0.20), 6.0, true)
	for bhb_k in 5:
		var bhb_lx: float = -168.0 + float(bhb_k) * 84.0
		var bhb_ly: float = -142.0 + sin(time_alive * 1.6 \
			+ float(bhb_k)) * 4.0
		var bhb_leaf := PackedVector2Array()
		for bhb_s in 15:
			var bhb_t: float = float(bhb_s) / 14.0
			bhb_leaf.append(center + Vector2(
				bhb_lx + sin(bhb_t * PI) * 17.0 - bhb_t * 8.0,
				bhb_ly + bhb_t * 46.0))
		for bhb_s in range(14, -1, -1):
			var bhb_t2: float = float(bhb_s) / 14.0
			bhb_leaf.append(center + Vector2(
				bhb_lx - sin(bhb_t2 * PI) * 17.0 - bhb_t2 * 8.0,
				bhb_ly + bhb_t2 * 46.0))
		c.draw_polygon(bhb_leaf,
			PackedColorArray([Color(0.30, 0.66, 0.30)]))
	c.draw_line(center + Vector2(0, -136), center + Vector2(0, -108),
		Color(0.42, 0.28, 0.14), 12.0, true)
	# hive body: stacked amber bands, widest in the middle
	var bhb_bands: Array = [[150.0, -108.0], [196.0, -72.0],
		[216.0, -32.0], [200.0, 10.0], [158.0, 50.0],
		[104.0, 86.0]]
	var bhb_shades: Array[Color] = [Color(0.98, 0.72, 0.28),
		Color(0.94, 0.62, 0.20), Color(0.98, 0.72, 0.28),
		Color(0.94, 0.62, 0.20), Color(0.98, 0.72, 0.28),
		Color(0.90, 0.56, 0.18)]
	for bhb_i in bhb_bands.size():
		var bhb_w: float = float(bhb_bands[bhb_i][0])
		var bhb_y: float = float(bhb_bands[bhb_i][1])
		rrect(c, Rect2(center + Vector2(-bhb_w / 2.0, bhb_y),
			Vector2(bhb_w, 46.0)), 23, bhb_shades[bhb_i],
			Color(0.62, 0.40, 0.12), 3)
		c.draw_line(center + Vector2(-bhb_w / 2.0 + 18.0, bhb_y + 12.0),
			center + Vector2(bhb_w / 2.0 - 18.0, bhb_y + 12.0),
			Color(1.0, 0.88, 0.52, 0.65), 5.0, true)
	# entrance hole with a honey drip below it
	var bhb_hole: Vector2 = center + Vector2(0, 34)
	c.draw_circle(bhb_hole, 27.0, Color(0.30, 0.18, 0.06))
	c.draw_arc(bhb_hole, 27.0, 0, TAU, 28,
		Color(0.62, 0.40, 0.12), 4.0, true)
	var bhb_drip: float = 30.0 + sin(time_alive * 2.0) * 5.0
	rrect(c, Rect2(center + Vector2(-9, 118),
		Vector2(18, bhb_drip)), 9, Color(1.0, 0.72, 0.20))
	c.draw_circle(center + Vector2(0, 118 + bhb_drip), 11.0,
		Color(1.0, 0.72, 0.20))
	# sticky bubbles floating at the corners, gold shells on
	var bhb_bubs: Array = [[-152.0, -34.0, 34.0, 0],
		[154.0, -52.0, 30.0, 1], [-142.0, 66.0, 28.0, 2],
		[148.0, 52.0, 36.0, 3]]
	var bhb_cols: Array[Color] = [Color(0.93, 0.36, 0.52),
		Color(0.38, 0.80, 0.42), Color(0.32, 0.70, 0.98),
		Color(0.66, 0.48, 0.96)]
	for bhb_i in bhb_bubs.size():
		var bhb_bp: Vector2 = center + Vector2(
			float(bhb_bubs[bhb_i][0]) \
			+ sin(time_alive * 1.5 + float(bhb_i) * 1.7) * 5.0,
			float(bhb_bubs[bhb_i][1]) \
			+ cos(time_alive * 1.9 + float(bhb_i)) * 5.0)
		var bhb_r: float = float(bhb_bubs[bhb_i][2])
		var bhb_col: Color = bhb_cols[int(bhb_bubs[bhb_i][3])]
		c.draw_circle(bhb_bp, bhb_r * 1.16, Color(bhb_col, 0.20))
		c.draw_circle(bhb_bp, bhb_r, bhb_col)
		c.draw_arc(bhb_bp, bhb_r, 0, TAU, 32,
			Color(1, 1, 1, 0.65), 2.5, true)
		c.draw_circle(bhb_bp + Vector2(-bhb_r * 0.2, bhb_r * 0.16),
			bhb_r * 0.24, Color(1, 1, 1, 0.9))
		c.draw_circle(bhb_bp + Vector2(bhb_r * 0.24, bhb_r * 0.26),
			bhb_r * 0.20, Color(1, 1, 1, 0.9))
		if bhb_i % 2 == 0:
			c.draw_circle(bhb_bp, bhb_r, Color(1.0, 0.72, 0.20, 0.34))
			c.draw_arc(bhb_bp, bhb_r - 2.0, PI * 1.02, PI * 1.98,
				24, Color(1.0, 0.80, 0.30, 0.95), 6.0, true)
			for bhb_k in 3:
				var bhb_dx: float = (float(bhb_k) - 1.0) * bhb_r * 0.48
				var bhb_dy: float = sqrt(maxf(0.0,
					bhb_r * bhb_r - bhb_dx * bhb_dx)) * 0.92
				rrect(c, Rect2(bhb_bp + Vector2(
					bhb_dx - bhb_r * 0.10, bhb_dy - bhb_r * 0.18),
					Vector2(bhb_r * 0.20, bhb_r * 0.38)),
					int(bhb_r * 0.10), Color(1.0, 0.74, 0.24, 0.95))
			var bhb_badge: Vector2 = bhb_bp \
				+ Vector2(bhb_r * 0.66, -bhb_r * 0.66)
			c.draw_polygon(PackedVector2Array([
				bhb_badge + Vector2(0, -bhb_r * 0.30),
				bhb_badge + Vector2(bhb_r * 0.20, bhb_r * 0.02),
				bhb_badge + Vector2(bhb_r * 0.16, bhb_r * 0.20),
				bhb_badge + Vector2(0, bhb_r * 0.30),
				bhb_badge + Vector2(-bhb_r * 0.16, bhb_r * 0.20),
				bhb_badge + Vector2(-bhb_r * 0.20, bhb_r * 0.02)]),
				PackedColorArray([Color(1.0, 0.76, 0.24)]))
		c.draw_circle(bhb_bp + Vector2(-bhb_r * 0.34, -bhb_r * 0.38),
			bhb_r * 0.22, Color(1, 1, 1, 0.65))
	# honey strand pulling one bubble toward the hive
	var bhb_strand_a: Vector2 = center + Vector2(118, 30)
	var bhb_strand_b: Vector2 = center + Vector2(124, 40)
	c.draw_line(bhb_strand_a, bhb_strand_b,
		Color(1.0, 0.72, 0.20, 0.9), 9.0, true)
	c.draw_line(bhb_strand_a, bhb_strand_b,
		Color(1.0, 0.88, 0.48, 0.9), 4.0, true)
	# bee looping in on a dotted trail
	for bhb_k in 7:
		var bhb_t3: float = float(bhb_k) / 7.0
		var bhb_tp: Vector2 = center + Vector2(
			-196.0 + bhb_t3 * 128.0,
			128.0 - sin(bhb_t3 * PI) * 44.0)
		c.draw_circle(bhb_tp, 4.5, Color(1, 1, 1, 0.65))
	var bhb_bee: Vector2 = center + Vector2(
		-58.0 + sin(time_alive * 1.3) * 10.0,
		104.0 + cos(time_alive * 2.1) * 7.0)
	var bhb_flap: float = sin(time_alive * 26.0) * 4.0
	for bhb_side in [-1.0, 1.0]:
		var bhb_wing := PackedVector2Array()
		for bhb_k in 16:
			var bhb_a: float = TAU * float(bhb_k) / 16.0
			bhb_wing.append(bhb_bee + Vector2(
				bhb_side * 17.0 + cos(bhb_a) * 17.0,
				-18.0 + sin(bhb_a) * 8.0 - bhb_flap))
		c.draw_polygon(bhb_wing,
			PackedColorArray([Color(0.85, 0.94, 1.0, 0.75)]))
	var bhb_body := PackedVector2Array()
	for bhb_k in 24:
		var bhb_a2: float = TAU * float(bhb_k) / 24.0
		bhb_body.append(bhb_bee + Vector2(cos(bhb_a2) * 27.0,
			sin(bhb_a2) * 21.0))
	c.draw_polygon(bhb_body,
		PackedColorArray([Color(0.98, 0.76, 0.24)]))
	for bhb_k in 3:
		var bhb_sx: float = (float(bhb_k) - 1.0) * 13.0
		var bhb_sh: float = 20.0 * sqrt(maxf(0.05,
			1.0 - pow(bhb_sx / 27.0, 2.0)))
		c.draw_line(bhb_bee + Vector2(bhb_sx, -bhb_sh),
			bhb_bee + Vector2(bhb_sx, bhb_sh),
			Color(0.24, 0.16, 0.08), 7.0, true)
	c.draw_circle(bhb_bee + Vector2(27, -3), 15.0,
		Color(0.98, 0.80, 0.34))
	c.draw_circle(bhb_bee + Vector2(31, -7), 4.0,
		Color(0.16, 0.12, 0.06))
	c.draw_circle(bhb_bee + Vector2(29, -9), 1.8, Color(1, 1, 1))
	c.draw_polygon(PackedVector2Array([
		bhb_bee + Vector2(-26, -5), bhb_bee + Vector2(-38, 0),
		bhb_bee + Vector2(-26, 5)]),
		PackedColorArray([Color(0.24, 0.16, 0.08)]))
	# flowers along the bottom
	for bhb_k in 5:
		var bhb_fp: Vector2 = center + Vector2(
			-150.0 + float(bhb_k) * 75.0,
			146.0 + float(bhb_k % 2) * 10.0)
		c.draw_line(bhb_fp + Vector2(0, 16), bhb_fp,
			Color(0.30, 0.62, 0.28), 5.0, true)
		for bhb_p in 5:
			var bhb_pa: float = TAU * float(bhb_p) / 5.0
			c.draw_circle(bhb_fp + Vector2(cos(bhb_pa),
				sin(bhb_pa)) * 9.0, 8.0, Color(0.98, 0.62, 0.78))
		c.draw_circle(bhb_fp, 6.5, Color(1.0, 0.85, 0.40))
