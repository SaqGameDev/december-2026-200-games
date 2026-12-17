# Snowglobe Bubble Pop — bubble shooter inside a snow globe. Bubbles
# that sit untouched in the cold slowly frost over, then freeze solid:
# a frozen bubble needs two matching hits — the first cracks its ice,
# the second pops it. Shaking the globe sends the snow swirling and
# thaws one random frozen bubble outright, but shakes are limited and
# need time to settle. Reach the score target before the field sinks
# past the danger line.
extends "res://scripts/core.gd"

const COLS := 8
const ST_NORMAL := 0
const ST_FROZEN := 1
const ST_CRACKED := 2
var rows_max: int = 12
var grid: Dictionary = {}     # Vector2i -> {t: type, age: float, st: state}
var cell: float = 60.0
var origin := Vector2.ZERO
var offset_y: float = 0.0     # how far the field has sunk
var current: int = 0
var next_b: int = 1
var types: int = 3
var flying: Dictionary = {}
var aim_angle: float = -PI / 2.0
var aiming: bool = false
var shots: int = 0
var shots_limit: int = 30
var score_target: int = 2600
var danger_y: float = 796.0
var freeze_after: float = 24.0
var shakes_left: int = 3
var shake_cooldown: float = 0.0
var wobble_t: float = 0.0
var swirl_t: float = 0.0
var snow_dots: Array = []
var last_say_t: float = -10.0
var freeze_sfx_t: float = 0.0
var shake_rect := Rect2()
var bubble_cols: Array[Color] = [Color(0.92, 0.30, 0.42),
	Color(0.30, 0.72, 0.98), Color(0.38, 0.88, 0.58),
	Color(0.98, 0.78, 0.28), Color(0.68, 0.50, 0.98)]
var bubble_names: Array[String] = ["Berry", "Ice", "Mint", "Gold", "Plum"]

func game_config() -> Dictionary:
	return {
		"title": "Snowglobe Bubble Pop",
		"subtitle": "Pop bubbles. Mind the frost.",
		"howto": "Drag to aim, release to shoot. Match 3 or more bubbles of a colour to pop them, and cut-off bubbles drop and shatter for bonus points.\n\nIt is cold in the globe. A bubble left sitting too long frosts over, then freezes solid — watch the pale rim creep in. A frozen bubble needs two matching hits: the first match cracks its ice, the second pops it. Cracked bubbles left alone will freeze again.\n\nTap Shake to swirl the snow and thaw one random frozen bubble outright. Shakes are limited — a pop of 6 or more earns another — and the globe needs a moment to settle between shakes. Shots are limited too (watch the counter), and the field sinks a row every 12 shots. Reach the score target, or clear the globe, before the field sinks past the danger line or your shots run out!",
		"hint": "Drag to aim — frozen need 2 hits",
		"motif": "snowglobe",
		"has_levels": true,
		"bg_top": Color(0.063, 0.110, 0.259), "bg_bot": Color(0.110, 0.063, 0.220),
		"accent": Color(0.949, 0.471, 0.545), "accent2": Color(0.478, 0.847, 0.980),
		"panel": Color(0.063, 0.094, 0.220, 0.94),
	}

func _layout() -> void:
	cell = 60.0
	origin = Vector2((W() - cell * (COLS + 0.5)) / 2.0, 292.0)
	danger_y = 796.0
	shake_rect = Rect2(W() - 228.0, 972.0, 200.0, 88.0)

func _row_h() -> float:
	return cell * 0.87

func _globe_center() -> Vector2:
	var wob: float = sin(time_alive * 26.0) * 7.0 * wobble_t
	return Vector2(W() / 2.0 + wob, 578.0)

func _shooter() -> Vector2:
	return Vector2(W() / 2.0, 1012.0)

func _center(p: Vector2i) -> Vector2:
	var off: float = cell * 0.5 if p.y % 2 == 1 else 0.0
	var wob: float = sin(time_alive * 26.0) * 7.0 * wobble_t
	return origin + Vector2((float(p.x) + 0.5) * cell + off + wob,
		(float(p.y) + 0.5) * _row_h() + offset_y)

func _btype(p: Vector2i) -> int:
	var b: Dictionary = grid[p]
	return int(b["t"])

func _bstate(p: Vector2i) -> int:
	var b: Dictionary = grid[p]
	return int(b["st"])

func _frozen_count() -> int:
	var count: int = 0
	for k in grid.keys():
		var p: Vector2i = k
		if _bstate(p) == ST_FROZEN:
			count += 1
	return count

func _say(text: String, color: Color) -> void:
	# One summary popup at a time, below the danger line over the snow.
	if time_alive - last_say_t < 1.15:
		return
	last_say_t = time_alive
	popup(Vector2(W() / 2.0, 862.0), text, color)

func reset_game() -> void:
	_layout()
	grid.clear()
	flying.clear()
	shots = 0
	offset_y = 0.0
	shakes_left = 3
	shake_cooldown = 0.0
	wobble_t = 0.0
	swirl_t = 0.0
	last_say_t = -10.0
	types = mini(3 + int((level - 1) / 2), 5)
	var start_rows: int = mini(5 + int((level - 1) / 2), 7)
	score_target = 2000 + mini(level - 1, 2) * 300
	shots_limit = 30 + mini(level - 1, 6)
	freeze_after = maxf(14.0, 24.0 - float(level - 1) * 1.2)
	var r := RandomNumberGenerator.new()
	r.seed = 9613 + level * 104729
	for y in start_rows:
		var n: int = COLS - (1 if y % 2 == 1 else 0)
		for x in n:
			if r.randf() < 0.05:
				continue
			var copied: int = -1
			if x > 0 and grid.has(Vector2i(x - 1, y)) and r.randf() < 0.52:
				copied = _btype(Vector2i(x - 1, y))
			elif y > 0 and grid.has(Vector2i(x, y - 1)) and r.randf() < 0.52:
				copied = _btype(Vector2i(x, y - 1))
			var t: int = copied if copied >= 0 else r.randi_range(0, types - 1)
			# Bubbles start pre-aged: some already frosty, a few frozen.
			var age: float = r.randf() * freeze_after * 1.18
			var st: int = ST_FROZEN if age >= freeze_after else ST_NORMAL
			grid[Vector2i(x, y)] = {"t": t, "age": age, "st": st}
	var anchored: Dictionary = _anchored()
	for k in grid.keys():
		if not anchored.has(k):
			grid.erase(k)
	# Guarantee the freeze twist is on show from the first shot.
	var keys: Array = grid.keys()
	for i in range(keys.size() - 1, 0, -1):  # seeded shuffle (Patch 3)
		var j := r.randi_range(0, i)
		var tmp = keys[i]; keys[i] = keys[j]; keys[j] = tmp
	var want_frozen: int = mini(3 + level, 7)
	var have_frozen: int = _frozen_count()
	for k in keys:
		if have_frozen >= want_frozen:
			break
		var p: Vector2i = k
		if _bstate(p) != ST_FROZEN:
			var b: Dictionary = grid[p]
			b["st"] = ST_FROZEN
			b["age"] = freeze_after
			grid[p] = b
			have_frozen += 1
	snow_dots.clear()
	for i in 80:
		snow_dots.append({"x": r.randf(), "y": r.randf(),
			"s": r.randf_range(0.015, 0.045), "r": r.randf_range(2.0, 5.0),
			"ph": r.randf() * TAU})
	current = _pick_bubble()
	next_b = _pick_bubble()
	aim_angle = -PI / 2.0
	aiming = false

func _pick_bubble() -> int:
	var present: Array = []
	for k in grid.keys():
		var p: Vector2i = k
		var t: int = _btype(p)
		if not present.has(t):
			present.append(t)
	if not present.is_empty() and rng.randf() < 0.88:
		return int(present[rng.randi_range(0, present.size() - 1)])
	return rng.randi_range(0, types - 1)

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
	_layout()
	if shake_rect.has_point(pos):
		_shake_globe()
		return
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
	flying = {"p": _shooter(),
		"v": Vector2(cos(aim_angle), sin(aim_angle)) * 1240.0,
		"type": current}
	current = next_b
	next_b = _pick_bubble()
	shots += 1
	sfx("shoot", 1.12)
	burst(_shooter() + Vector2(0, 30), accent2(), 8, 150.0)

# Shake the globe: snow swirls and one random frozen bubble thaws.
func _shake_globe() -> void:
	if shakes_left <= 0:
		sfx("tap", 0.6)
		_say("No shakes left!", Color(1.0, 0.62, 0.55))
		return
	if shake_cooldown > 0.0:
		sfx("tap", 0.7)
		_say("Globe settling…", Color(0.80, 0.92, 1.0))
		return
	var frozen: Array = []
	for k in grid.keys():
		var p: Vector2i = k
		if _bstate(p) == ST_FROZEN:
			frozen.append(p)
	if frozen.is_empty():
		sfx("tap", 0.8)
		_say("No frozen bubbles", Color(0.80, 0.92, 1.0))
		return
	shakes_left -= 1
	shake_cooldown = 4.0
	wobble_t = 1.0
	swirl_t = 1.4
	do_shake(5.0)
	buzz(40)
	sfx("bounce", 0.65)
	var pick: Vector2i = frozen[rng.randi_range(0, frozen.size() - 1)]
	var b: Dictionary = grid[pick]
	b["st"] = ST_NORMAL
	b["age"] = 0.0
	grid[pick] = b
	burst(_center(pick), Color(0.85, 0.95, 1.0), 22, 280.0)
	for i in 26:
		var a: float = rng.randf() * TAU
		var rr: float = rng.randf() * 280.0
		burst(_globe_center() + Vector2(cos(a), sin(a)) * rr,
			Color(1, 1, 1, 0.9), 2, 130.0)
	_say("Thawed one bubble!", Color(0.65, 1.0, 0.90))
	sfx("success", 1.15)
	_update_hud()

func tick_game(delta: float) -> void:
	if shake_cooldown > 0.0:
		shake_cooldown -= delta
	if wobble_t > 0.0:
		wobble_t = maxf(0.0, wobble_t - delta * 0.9)
	if swirl_t > 0.0:
		swirl_t = maxf(0.0, swirl_t - delta)
	if freeze_sfx_t > 0.0:
		freeze_sfx_t -= delta
	# The cold works on every bubble that sits untouched.
	var newly_frozen: int = 0
	for k in grid.keys():
		var p: Vector2i = k
		var b: Dictionary = grid[p]
		var st: int = int(b["st"])
		if st == ST_FROZEN:
			continue
		var age: float = float(b["age"]) + delta
		b["age"] = age
		if age >= freeze_after:
			b["st"] = ST_FROZEN
			newly_frozen += 1
			burst(_center(p), Color(0.80, 0.92, 1.0), 8, 170.0)
		grid[p] = b
	if newly_frozen > 0:
		if freeze_sfx_t <= 0.0:
			freeze_sfx_t = 1.2
			sfx("bounce", 0.55)
		_say("A bubble froze solid!", Color(0.72, 0.90, 1.0))
		_update_hud()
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
			sfx("bounce", 1.3)
		if p2.x > origin.x + cell * (COLS + 0.5) - r:
			p2.x = origin.x + cell * (COLS + 0.5) - r
			v.x = -absf(v.x)
			sfx("bounce", 1.3)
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
	grid[best] = {"t": type, "age": 0.0, "st": ST_NORMAL}
	sfx("hit", 1.35)
	var cluster: Array = _cluster(best, type)
	if cluster.size() >= 3:
		var popped: int = 0
		var cracked_now: int = 0
		for cpos in cluster:
			var q: Vector2i = cpos
			if _bstate(q) == ST_FROZEN:
				# First hit only cracks the ice; it stays on the field.
				var b: Dictionary = grid[q]
				b["st"] = ST_CRACKED
				b["age"] = 0.0
				grid[q] = b
				cracked_now += 1
				burst(_center(q), Color(0.85, 0.95, 1.0), 12, 230.0)
			else:
				burst(_center(q), bubble_cols[type], 10, 250.0)
				grid.erase(q)
				popped += 1
		var gained: int = popped * 40 + cracked_now * 25
		add_score(gained)
		if cracked_now > 0 and popped > 0:
			_say("+%d  Ice cracked ×%d" % [gained, cracked_now],
				Color(0.72, 0.95, 1.0))
		elif cracked_now > 0:
			_say("Ice cracked ×%d — hit again!" % cracked_now,
				Color(0.72, 0.95, 1.0))
		else:
			_say("+%d" % gained, bubble_cols[type].lightened(0.25))
		sfx("pop", 0.95 + float(cluster.size()) * 0.04)
		buzz(22)
		if popped + cracked_now >= 6 and shakes_left < 5:
			shakes_left += 1
			sfx("collect", 1.2)
		_drop_cutoffs()
	else:
		sfx("tap", 0.8)
	# The field sinks a row every few shots.
	if state == ST_PLAYING and shots % 12 == 0 and not grid.is_empty():
		offset_y += _row_h()
		_say("The field sinks!", Color(1.0, 0.80, 0.55))
		sfx("bounce", 0.7)
		do_shake(3.0)
	_update_hud()
	_check_end()

# Cut-off bubbles drop; frozen ones shatter on the snow for bonus.
func _drop_cutoffs() -> void:
	var anchored: Dictionary = _anchored()
	var freed: int = 0
	var shattered: int = 0
	for k in grid.keys():
		if not anchored.has(k):
			var q: Vector2i = k
			if _bstate(q) == ST_FROZEN:
				shattered += 1
			burst(_center(q), bubble_cols[_btype(q)], 7, 190.0)
			grid.erase(q)
			freed += 1
	if freed > 0:
		var gained: int = freed * 40 + shattered * 30
		add_score(gained)
		_say("Dropped +%d" % gained, accent2())
		sfx("collect", 1.0)

func _check_end() -> void:
	if state != ST_PLAYING:
		return
	if grid.is_empty():
		add_score(500 + maxi(0, shots_limit - shots) * 20,
			Vector2(W() / 2.0, 862.0), accent())
		game_over(true, "Globe cleared in %d shots — snow settling soft." % shots)
		return
	if score >= score_target:
		add_score(300 + maxi(0, shots_limit - shots) * 15,
			Vector2(W() / 2.0, 862.0), accent())
		game_over(true, "Target reached in %d shots. The globe glows warm!" % shots)
		return
	for k in grid.keys():
		var q: Vector2i = k
		if _center(q).y > danger_y:
			game_over(false, "Bubbles crossed the danger line — the globe cracked!")
			return
	if shots >= shots_limit and flying.is_empty():
		game_over(false, "Out of bubbles. Score %d / %d — crack frozen bubbles early." %
			[score, score_target])

func hud_text() -> String:
	return "Lv %d Ice %d" % [level, _frozen_count()]

# ------------------------------------------------------------ drawing
func _draw_bubble(c: Control, center: Vector2, type: int, r: float,
		st: int, age_ratio: float) -> void:
	var colr: Color = bubble_cols[type]
	if st == ST_FROZEN:
		colr = colr.lerp(Color(0.82, 0.92, 1.0), 0.55)
	elif st == ST_CRACKED:
		colr = colr.lerp(Color(0.82, 0.92, 1.0), 0.25)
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
		1:  # snowflake
			for k in 3:
				var a: float = float(k) * PI / 3.0 + 0.4
				var dir := Vector2(cos(a), sin(a))
				c.draw_line(center - dir * r * 0.44, center + dir * r * 0.44,
					Color(1, 1, 1, 0.92), 4.0, true)
			c.draw_circle(center, r * 0.13, Color(1, 1, 1, 0.95))
		2:  # pine tree
			c.draw_polygon(PackedVector2Array([
				center + Vector2(0, -r * 0.48),
				center + Vector2(r * 0.36, r * 0.10),
				center + Vector2(r * 0.18, r * 0.10),
				center + Vector2(r * 0.42, r * 0.42),
				center + Vector2(-r * 0.42, r * 0.42),
				center + Vector2(-r * 0.18, r * 0.10),
				center + Vector2(-r * 0.36, r * 0.10)]),
				PackedColorArray([Color(1, 1, 1, 0.90)]))
		3:  # star
			c.draw_polygon(star_points(center, r * 0.46, r * 0.21),
				PackedColorArray([Color(1, 1, 1, 0.92)]))
		_:  # crescent moon
			c.draw_circle(center, r * 0.40, Color(1, 1, 1, 0.92))
			c.draw_circle(center + Vector2(r * 0.18, -r * 0.10), r * 0.34,
				colr)
	c.draw_circle(center + Vector2(-r * 0.34, -r * 0.38), r * 0.24,
		Color(1, 1, 1, 0.70))
	# Frost creeping in as the bubble ages toward freezing.
	if st == ST_NORMAL and age_ratio > 0.55:
		var fa: float = (age_ratio - 0.55) / 0.45
		c.draw_arc(center, r - 3.0, -PI * 0.95, -PI * 0.05, 24,
			Color(0.88, 0.96, 1.0, 0.35 + 0.55 * fa), 6.0, true)
		for k in 4:
			var a2: float = -PI * 0.85 + float(k) * PI * 0.24
			c.draw_circle(center + Vector2(cos(a2), sin(a2)) * r * 0.78,
				3.0 + 3.0 * fa, Color(1, 1, 1, 0.55 + 0.40 * fa))
	if st == ST_FROZEN or st == ST_CRACKED:
		# Ice shell + snow cap.
		c.draw_circle(center, r, Color(0.82, 0.92, 1.0,
			0.42 if st == ST_FROZEN else 0.20))
		var cap := PackedVector2Array()
		for k in 9:
			var a3: float = PI + float(k) * PI / 8.0
			cap.append(center + Vector2(cos(a3), sin(a3)) * r * 0.98)
		cap.append(center + Vector2(r * 0.55, -r * 0.52))
		cap.append(center + Vector2(0, -r * 0.66))
		cap.append(center + Vector2(-r * 0.55, -r * 0.52))
		c.draw_polygon(cap, PackedColorArray([Color(0.97, 0.99, 1.0, 0.95)]))
		c.draw_arc(center, r, 0, TAU, 36, Color(0.75, 0.90, 1.0, 0.95), 4.0, true)
	if st == ST_FROZEN:
		# Snowflake seal: this one needs two hits.
		for k in 3:
			var a4: float = float(k) * PI / 3.0
			var dir2 := Vector2(cos(a4), sin(a4))
			c.draw_line(center - dir2 * r * 0.34, center + dir2 * r * 0.34,
				Color(1, 1, 1, 0.85), 3.5, true)
	elif st == ST_CRACKED:
		# Jagged cracks through the ice shell.
		var crack_col := Color(0.20, 0.38, 0.62, 0.90)
		c.draw_polyline(PackedVector2Array([
			center + Vector2(-r * 0.55, -r * 0.30),
			center + Vector2(-r * 0.18, -r * 0.05),
			center + Vector2(-r * 0.34, r * 0.34),
			center + Vector2(-r * 0.05, r * 0.62)]), crack_col, 3.5, true)
		c.draw_polyline(PackedVector2Array([
			center + Vector2(r * 0.58, -r * 0.22),
			center + Vector2(r * 0.24, r * 0.08),
			center + Vector2(r * 0.46, r * 0.44)]), crack_col, 3.5, true)
		c.draw_polyline(PackedVector2Array([
			center + Vector2(-r * 0.18, -r * 0.05),
			center + Vector2(r * 0.24, r * 0.08)]), crack_col, 3.0, true)

func _draw_pine(c: Control, base: Vector2, h: float, colr: Color) -> void:
	for tier_i in 3:
		var w: float = h * (0.46 - float(tier_i) * 0.11)
		var y0: float = base.y - h * float(tier_i) * 0.30
		c.draw_polygon(PackedVector2Array([
			Vector2(base.x, y0 - h * 0.46),
			Vector2(base.x + w, y0),
			Vector2(base.x - w, y0)]), PackedColorArray([colr]))
	c.draw_rect(Rect2(base.x - 5, base.y - 6, 10, 16),
		Color(0.36, 0.24, 0.14))

func draw_game(c: Control) -> void:
	_layout()
	var gc: Vector2 = _globe_center()
	var gr: float = 338.0
	# Goal card with target, frozen count and shake stock.
	var bar := Rect2(28.0, 104.0, W() - 56.0, 78.0)
	rrect(c, bar, 20, panel_col(), Color(1, 1, 1, 0.30), 2)
	dtext(c, "Target %d  •  Shots %d" % [score_target, maxi(0, shots_limit - shots)],
		Vector2(W() / 2.0, bar.position.y + 25.0), 29, ink())
	var freeze_in: float = freeze_after
	for k in grid.keys():
		var q0: Vector2i = k
		var b0: Dictionary = grid[q0]
		if int(b0["st"]) != ST_FROZEN:
			freeze_in = minf(freeze_in, freeze_after - float(b0["age"]))
	dtext(c, "Frozen %d  •  Shakes ×%d  •  Next freeze %ds" %
		[_frozen_count(), shakes_left, int(ceil(maxf(0.0, freeze_in)))],
		Vector2(W() / 2.0, bar.position.y + 56.0), 26, accent2(), false)
	# Globe interior: winter sky, moon, cabin, pines, snow mound.
	c.draw_circle(gc + Vector2(0, 8), gr, Color(0, 0, 0, 0.38))
	c.draw_circle(gc, gr, Color(0.16, 0.28, 0.52))
	c.draw_circle(gc + Vector2(0, -90), gr * 0.82, Color(0.22, 0.38, 0.66, 0.55))
	c.draw_circle(gc + Vector2(196, -196), 34.0, Color(0.97, 0.95, 0.84))
	c.draw_circle(gc + Vector2(212, -208), 30.0, Color(0.20, 0.34, 0.60))
	var mound_y: float = gc.y + 252.0
	var mound := PackedVector2Array()
	for k in 25:
		var t: float = float(k) / 24.0
		var mx: float = gc.x - 262.0 + t * 524.0
		var my: float = mound_y + 62.0 - sin(t * PI) * 54.0 + sin(t * PI * 3.0) * 8.0
		mound.append(Vector2(mx, my))
	mound.append(Vector2(gc.x + 262.0, mound_y + 120.0))
	mound.append(Vector2(gc.x - 262.0, mound_y + 120.0))
	c.draw_polygon(mound, PackedColorArray([Color(0.93, 0.96, 1.0)]))
	# Cabin with a warm window, left of the mound.
	var cab := Vector2(gc.x - 146.0, mound_y + 34.0)
	rrect(c, Rect2(cab.x - 52, cab.y - 58, 104, 62), 6,
		Color(0.42, 0.28, 0.18), Color(0.26, 0.17, 0.10), 3)
	c.draw_polygon(PackedVector2Array([cab + Vector2(-64, -56),
		cab + Vector2(64, -56), cab + Vector2(0, -104)]),
		PackedColorArray([Color(0.55, 0.24, 0.22)]))
	c.draw_polygon(PackedVector2Array([cab + Vector2(-64, -56),
		cab + Vector2(64, -56), cab + Vector2(46, -70),
		cab + Vector2(-46, -70)]),
		PackedColorArray([Color(0.97, 0.99, 1.0)]))
	rrect(c, Rect2(cab.x - 34, cab.y - 42, 26, 26), 4,
		Color(1.0, 0.80, 0.42), Color(0.26, 0.17, 0.10), 2)
	rrect(c, Rect2(cab.x + 12, cab.y - 44, 26, 48), 4,
		Color(0.30, 0.19, 0.12), Color(0.26, 0.17, 0.10), 2)
	_draw_pine(c, Vector2(gc.x + 168.0, mound_y + 42.0), 124.0,
		Color(0.14, 0.42, 0.34))
	_draw_pine(c, Vector2(gc.x + 104.0, mound_y + 50.0), 92.0,
		Color(0.18, 0.50, 0.40))
	_draw_pine(c, Vector2(gc.x - 52.0, mound_y + 52.0), 80.0,
		Color(0.16, 0.46, 0.37))
	# Ambient snow inside the globe; a shake sends it swirling.
	for sd in snow_dots:
		var speed_mul: float = 1.0 + swirl_t * 5.0
		var sy: float = fmod(float(sd["y"]) + time_alive * float(sd["s"]) * speed_mul, 1.0)
		var sx: float = float(sd["x"]) + sin(time_alive * (0.7 + swirl_t * 3.0) +
			float(sd["ph"])) * (0.012 + swirl_t * 0.05)
		var sp := Vector2(gc.x - 300.0 + sx * 600.0, gc.y - 310.0 + sy * 620.0)
		if sp.distance_to(gc) < gr - 14.0:
			c.draw_circle(sp, float(sd["r"]), Color(1, 1, 1, 0.75))
	# Danger line across the globe.
	var dx: float = gc.x - 248.0
	while dx < gc.x + 248.0:
		c.draw_line(Vector2(dx, danger_y), Vector2(minf(dx + 26.0, gc.x + 248.0), danger_y),
			Color(1.0, 0.42, 0.36, 0.9), 4.0, true)
		dx += 42.0
	var danger_pill := Rect2(gc.x + 110.0, danger_y - 21.0, 140.0, 42.0)
	rrect(c, danger_pill, 21, Color(0, 0, 0, 0.78), Color(1.0, 0.50, 0.44), 2)
	dtext(c, "DANGER", danger_pill.get_center(), 26, Color(1.0, 0.62, 0.55))
	# Bubbles.
	for k in grid.keys():
		var q: Vector2i = k
		var b: Dictionary = grid[q]
		var ratio: float = clampf(float(b["age"]) / freeze_after, 0.0, 1.0)
		_draw_bubble(c, _center(q), int(b["t"]), cell * 0.47,
			int(b["st"]), ratio)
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
				Color(1.0, 0.94, 0.62, 0.62 - float(i) * 0.03))
	if not flying.is_empty():
		_draw_bubble(c, flying["p"], int(flying["type"]), cell * 0.47,
			ST_NORMAL, 0.0)
	# Glass rim + highlight over everything inside.
	c.draw_arc(gc, gr, 0, TAU, 72, Color(0.80, 0.93, 1.0, 0.75), 7.0, true)
	c.draw_arc(gc, gr - 14.0, PI * 1.08, PI * 1.52, 28,
		Color(1, 1, 1, 0.55), 13.0, true)
	c.draw_arc(gc, gr - 30.0, PI * 1.14, PI * 1.40, 20,
		Color(1, 1, 1, 0.30), 7.0, true)
	# Wooden base with plaque.
	var base := PackedVector2Array([Vector2(gc.x - 178, 896),
		Vector2(gc.x + 178, 896), Vector2(gc.x + 212, 1124),
		Vector2(gc.x - 212, 1124)])
	c.draw_polygon(base, PackedColorArray([Color(0.40, 0.26, 0.16)]))
	c.draw_polygon(PackedVector2Array([Vector2(gc.x - 178, 896),
		Vector2(gc.x + 178, 896), Vector2(gc.x + 188, 946),
		Vector2(gc.x - 188, 946)]),
		PackedColorArray([Color(0.52, 0.35, 0.21)]))
	for i in 5:
		var gx: float = gc.x - 170.0 + float(i) * 85.0
		c.draw_line(Vector2(gx, 956), Vector2(gx - 12.0, 1112),
			Color(0.30, 0.19, 0.11, 0.65), 4.0, true)
	rrect(c, Rect2(gc.x - 182, 886, 364, 26), 13, Color(0.62, 0.44, 0.26),
		Color(0.38, 0.25, 0.14), 3)
	var plaque := Rect2(gc.x - 104.0, 1064.0, 208.0, 46.0)
	rrect(c, plaque, 14, Color(0.85, 0.70, 0.35), Color(0.55, 0.42, 0.20), 3)
	dtext(c, "SNOWGLOBE", plaque.get_center(), 26, Color(0.30, 0.20, 0.08))
	# Shooter cannon on the base.
	var sh: Vector2 = _shooter()
	var dir := Vector2(cos(aim_angle), sin(aim_angle))
	rrect(c, Rect2(sh + Vector2(-62, 26), Vector2(124, 42)), 18,
		Color(0.24, 0.30, 0.52), Color(1, 1, 1, 0.5), 3)
	c.draw_line(sh + Vector2(0, 30), sh + dir * 54.0,
		Color(0.55, 0.60, 0.72), 19.0, true)
	c.draw_line(sh + Vector2(0, 30), sh + dir * 54.0,
		Color(0.85, 0.90, 1.0), 9.0, true)
	c.draw_circle(sh + dir * 58.0, 12.0, accent())
	if not flying.is_empty():
		c.draw_arc(sh, cell * 0.47, 0, TAU, 32, Color(1, 1, 1, 0.35), 3.0, true)
	if flying.is_empty():
		_draw_bubble(c, sh, current, cell * 0.47, ST_NORMAL, 0.0)
		dtext(c, bubble_names[current], sh + Vector2(0, -cell * 0.82), 27,
			bubble_cols[current].lightened(0.45))
	# Next bubble + shots left, bottom left.
	var next_pos := Vector2(104.0, 1012.0)
	rrect(c, Rect2(next_pos + Vector2(-48, -48), Vector2(96, 106)), 22,
		Color(0.65, 0.88, 1.0, 0.16), Color(1, 1, 1, 0.45), 2)
	_draw_bubble(c, next_pos + Vector2(0, 12), next_b, cell * 0.36,
		ST_NORMAL, 0.0)
	dtext(c, "Next", next_pos + Vector2(0, -70), 26,
		Color(1, 1, 1, 0.88), false)
	dtext(c, "Shots %d" % maxi(0, shots_limit - shots),
		Vector2(104.0, 1106.0), 28,
		Color(1.0, 0.62, 0.55) if shots_limit - shots <= 5 else ink())
	# Shake button, bottom right, with cooldown sweep.
	var can_shake: bool = shakes_left > 0 and shake_cooldown <= 0.0
	rrect(c, shake_rect, 24,
		Color(0.12, 0.40, 0.54) if can_shake else Color(0.24, 0.26, 0.40),
		Color(1, 1, 1, 0.55), 2)
	if shake_cooldown > 0.0:
		var frac: float = clampf(1.0 - shake_cooldown / 4.0, 0.0, 1.0)
		rrect(c, Rect2(shake_rect.position + Vector2(5, shake_rect.size.y - 17),
			Vector2((shake_rect.size.x - 10.0) * frac, 12.0)), 6,
			Color(0.65, 0.95, 1.0, 0.85))
	dtext(c, "Shake ×%d" % shakes_left,
		shake_rect.get_center() + Vector2(0, -13), 34,
		Color(1, 1, 1, 1.0 if can_shake else 0.60))
	dtext(c, "thaws one frozen", shake_rect.get_center() + Vector2(0, 24),
		22, Color(1, 1, 1, 0.95), false)
	# Legend under the base.
	dtext(c, "Frozen = two hits   •   Cracked refreezes if ignored",
		Vector2(W() / 2.0, 1144.0), 26, Color(0.80, 0.92, 1.0), false)

func selftest_step(i: int) -> void:
	# Shake early to show the thaw, then shoot the best cluster,
	# valuing pops most and ice-cracks second.
	if i == 20 and flying.is_empty():
		_shake_globe()
		return
	if i % 8 != 3 or not flying.is_empty():
		return
	var sh: Vector2 = _shooter()
	var best_angle: float = -PI / 2.0
	var best_value: float = -1e12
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
			grid[cpos] = {"t": current, "age": 0.0, "st": ST_NORMAL}
			var cluster: Array = _cluster(cpos, current)
			grid.erase(cpos)
			var value: float = -sh.distance_to(target) * 0.05
			if cluster.size() >= 3:
				for q in cluster:
					var qp: Vector2i = q
					if qp == cpos:
						value += 100.0
					elif _bstate(qp) == ST_FROZEN:
						value += 45.0
					else:
						value += 100.0
			else:
				value -= 320.0
			value -= absf(ang + PI / 2.0) * 160.0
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
	press(sh + Vector2(cos(best_angle), sin(best_angle)) * 220.0)
	release(sh + Vector2(cos(best_angle), sin(best_angle)) * 220.0)

# Menu motif (extracted verbatim from core draw_menu_art, "snowglobe" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	# glass globe over a cabin scene, frozen bubbles, shake swirl
	var sg_globe := center + Vector2(0, -30)
	var sg_wob: float = sin(time_alive * 2.6) * 3.0
	sg_globe.x += sg_wob
	# swirl arcs showing the shake, snow flying off the glass
	for sg_arc_i in 2:
		var sg_ar: float = 122.0 + float(sg_arc_i) * 17.0
		var sg_a0: float = time_alive * 1.4 + float(sg_arc_i) * PI
		c.draw_arc(sg_globe, sg_ar, sg_a0, sg_a0 + 1.5, 24,
			Color(0.80, 0.92, 1.0, 0.55 - float(sg_arc_i) * 0.18), 5.0, true)
	for sg_k in 7:
		var sg_a: float = float(sg_k) * TAU / 7.0 + time_alive * 0.9
		var sg_sp := sg_globe + Vector2(cos(sg_a), sin(sg_a)) * 138.0
		c.draw_polygon(star_points(sg_sp, 9.0, 4.0),
			PackedColorArray([Color(1, 1, 1, 0.85)]))
	# globe interior: winter sky and moon
	c.draw_circle(sg_globe + Vector2(0, 6), 108.0, Color(0, 0, 0, 0.35))
	c.draw_circle(sg_globe, 108.0, Color(0.20, 0.34, 0.60))
	c.draw_circle(sg_globe + Vector2(58, -58), 17.0,
		Color(0.97, 0.95, 0.84))
	c.draw_circle(sg_globe + Vector2(66, -64), 15.0,
		Color(0.23, 0.38, 0.65))
	# snow mound along the bottom of the glass
	var sg_mound := PackedVector2Array()
	for sg_m in 17:
		var sg_t: float = float(sg_m) / 16.0
		sg_mound.append(sg_globe + Vector2(-84.0 + sg_t * 168.0,
			88.0 - sin(sg_t * PI) * 30.0 + sin(sg_t * PI * 3.0) * 4.0))
	sg_mound.append(sg_globe + Vector2(84.0, 110.0))
	sg_mound.append(sg_globe + Vector2(-84.0, 110.0))
	c.draw_polygon(sg_mound, PackedColorArray([Color(0.93, 0.96, 1.0)]))
	# cabin with a warm window and pine trees
	var sg_cab := sg_globe + Vector2(-44, 66)
	rrect(c, Rect2(sg_cab + Vector2(-26, -26), Vector2(52, 30)), 4,
		Color(0.42, 0.28, 0.18), Color(0.26, 0.17, 0.10), 2)
	c.draw_polygon(PackedVector2Array([sg_cab + Vector2(-32, -25),
		sg_cab + Vector2(32, -25), sg_cab + Vector2(0, -50)]),
		PackedColorArray([Color(0.55, 0.24, 0.22)]))
	c.draw_polygon(PackedVector2Array([sg_cab + Vector2(-32, -25),
		sg_cab + Vector2(32, -25), sg_cab + Vector2(22, -33),
		sg_cab + Vector2(-22, -33)]),
		PackedColorArray([Color(0.97, 0.99, 1.0)]))
	rrect(c, Rect2(sg_cab + Vector2(-17, -18), Vector2(13, 13)), 3,
		Color(1.0, 0.80, 0.42), Color(0.26, 0.17, 0.10), 2)
	rrect(c, Rect2(sg_cab + Vector2(6, -19), Vector2(13, 23)), 3,
		Color(0.30, 0.19, 0.12), Color(0.26, 0.17, 0.10), 2)
	for sg_pine in 2:
		var sg_pb := sg_globe + Vector2(38.0 + float(sg_pine) * 34.0,
			72.0 - float(sg_pine) * 6.0)
		var sg_ph: float = 62.0 - float(sg_pine) * 16.0
		for sg_tier in 3:
			var sg_pw: float = sg_ph * (0.40 - float(sg_tier) * 0.10)
			var sg_py: float = sg_pb.y - sg_ph * float(sg_tier) * 0.30
			c.draw_polygon(PackedVector2Array([
				Vector2(sg_pb.x, sg_py - sg_ph * 0.44),
				Vector2(sg_pb.x + sg_pw, sg_py),
				Vector2(sg_pb.x - sg_pw, sg_py)]),
				PackedColorArray([Color(0.15, 0.46, 0.37)]))
	# bubble cluster hanging in the globe, two of them frozen
	var sg_cols: Array = [Color(0.92, 0.30, 0.42),
		Color(0.30, 0.72, 0.98), Color(0.38, 0.88, 0.58),
		Color(0.98, 0.78, 0.28), Color(0.68, 0.50, 0.98)]
	var sg_spots: Array = [Vector2(-58, -62), Vector2(-20, -72),
		Vector2(18, -70), Vector2(-40, -34), Vector2(-2, -40),
		Vector2(36, -38), Vector2(-20, -8), Vector2(16, -12)]
	for sg_i in sg_spots.size():
		var sg_bp: Vector2 = sg_globe + (sg_spots[sg_i] as Vector2)
		var sg_col: Color = sg_cols[sg_i % sg_cols.size()]
		var sg_frozen: bool = sg_i == 1 or sg_i == 5
		if sg_frozen:
			sg_col = sg_col.lerp(Color(0.82, 0.92, 1.0), 0.55)
		c.draw_circle(sg_bp, 19.0, sg_col)
		c.draw_arc(sg_bp, 19.0, 0, TAU, 28, Color(1, 1, 1, 0.65), 2.5, true)
		c.draw_circle(sg_bp + Vector2(-6, -7), 5.0,
			Color(1, 1, 1, 0.70))
		if sg_frozen:
			c.draw_circle(sg_bp, 19.0, Color(0.82, 0.92, 1.0, 0.42))
			var sg_cap := PackedVector2Array()
			for sg_ck in 7:
				var sg_ca: float = PI + float(sg_ck) * PI / 6.0
				sg_cap.append(sg_bp + Vector2(cos(sg_ca), sin(sg_ca)) * 18.5)
			sg_cap.append(sg_bp + Vector2(10, -10))
			sg_cap.append(sg_bp + Vector2(0, -13))
			sg_cap.append(sg_bp + Vector2(-10, -10))
			c.draw_polygon(sg_cap,
				PackedColorArray([Color(0.97, 0.99, 1.0)]))
			for sg_fk in 3:
				var sg_fa: float = float(sg_fk) * PI / 3.0
				var sg_fdir := Vector2(cos(sg_fa), sin(sg_fa))
				c.draw_line(sg_bp - sg_fdir * 8.0, sg_bp + sg_fdir * 8.0,
					Color(1, 1, 1, 0.90), 3.0, true)
		elif sg_i == 6:
			# cracked bubble: jagged lines through the ice
			c.draw_polyline(PackedVector2Array([
				sg_bp + Vector2(-11, -6), sg_bp + Vector2(-3, 0),
				sg_bp + Vector2(-7, 9), sg_bp + Vector2(0, 14)]),
				Color(0.20, 0.38, 0.62), 3.0, true)
			c.draw_polyline(PackedVector2Array([
				sg_bp + Vector2(12, -4), sg_bp + Vector2(4, 2),
				sg_bp + Vector2(9, 11)]), Color(0.20, 0.38, 0.62), 3.0, true)
	# falling snow inside the glass
	for sg_s in 22:
		var sg_sx: float = fmod(float(sg_s) * 0.618, 1.0)
		var sg_sy: float = fmod(float(sg_s) * 0.377 +
			time_alive * 0.05, 1.0)
		var sg_snow := sg_globe + Vector2(-92.0 + sg_sx * 184.0,
			-96.0 + sg_sy * 192.0)
		if sg_snow.distance_to(sg_globe) < 98.0:
			c.draw_circle(sg_snow, 2.6, Color(1, 1, 1, 0.80))
	# glass rim and highlight
	c.draw_arc(sg_globe, 108.0, 0, TAU, 56,
		Color(0.80, 0.93, 1.0, 0.80), 6.0, true)
	c.draw_arc(sg_globe, 94.0, PI * 1.08, PI * 1.50, 22,
		Color(1, 1, 1, 0.55), 10.0, true)
	# wooden base with a brass plaque
	c.draw_polygon(PackedVector2Array([
		center + Vector2(-74, 72), center + Vector2(74, 72),
		center + Vector2(92, 142), center + Vector2(-92, 142)]),
		PackedColorArray([Color(0.40, 0.26, 0.16)]))
	c.draw_polygon(PackedVector2Array([
		center + Vector2(-74, 72), center + Vector2(74, 72),
		center + Vector2(79, 92), center + Vector2(-79, 92)]),
		PackedColorArray([Color(0.52, 0.35, 0.21)]))
	rrect(c, Rect2(center + Vector2(-78, 66), Vector2(156, 15)), 7,
		Color(0.62, 0.44, 0.26), Color(0.38, 0.25, 0.14), 2)
	var sg_plaque := Rect2(center + Vector2(-52, 106), Vector2(104, 28))
	rrect(c, sg_plaque, 9, Color(0.85, 0.70, 0.35),
		Color(0.55, 0.42, 0.20), 2)
	dtext(c, "SHAKE!", sg_plaque.get_center(), 23, Color(0.30, 0.20, 0.08))
