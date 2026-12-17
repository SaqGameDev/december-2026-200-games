# Coral Bubble Reef — bubble shooter: pop clusters of 3+, drop hanging
# bubbles for bonus, rescue trapped fish, beat the descending reef line.
extends "res://scripts/core.gd"

const COLS := 9
var rows_max: int = 13
var grid: Dictionary = {}     # Vector2i -> type (0..4, 5 = fish bubble)
var cell: float = 72.0
var origin := Vector2.ZERO
var current: int = 0
var next_b: int = 1
var flying: Dictionary = {}   # {p, v, type} empty = none
var aim_angle: float = -PI / 2.0
var aiming: bool = false
var shots: int = 0
var fish_saved: int = 0
var fish_total: int = 0
var drop_line_y: float = 0.0  # game over if bubbles pass this
var sink_rows: int = 0        # rows the reef has sunk (visual/topology offset, Pass 15)
var bubble_cols: Array[Color] = [Color(0.98, 0.42, 0.50), Color(0.35, 0.80, 0.98),
	Color(0.45, 0.92, 0.55), Color(1.0, 0.82, 0.32), Color(0.78, 0.55, 1.0)]

func game_config() -> Dictionary:
	return {
		"title": "Coral Bubble Reef",
		"subtitle": "Pop bubbles. Rescue the reef fish.",
		"howto": "Drag to aim, release to shoot a bubble. Match 3 or more of a colour to pop them.\n\nBubbles left hanging with nothing to hold them fall for bonus points.\n\nFree every trapped fish (in the clear bubbles) to clear the level — pop or drop the bubbles around them.\n\nEvery six shots the reef sinks one row. Don't let bubbles cross the danger line!",
		"hint": "Drag to aim, release to shoot",
		"motif": "bubbles",
		"has_levels": true,
		"bg_top": Color(0.04, 0.30, 0.48), "bg_bot": Color(0.05, 0.52, 0.62),
		"accent": Color(1.0, 0.62, 0.45), "accent2": Color(0.45, 0.95, 0.85),
		"panel": Color(0.05, 0.32, 0.46, 0.94),
	}

func _layout() -> void:
	cell = minf((W() - 44.0) / (COLS + 0.5), 76.0)
	origin = Vector2((W() - cell * (COLS + 0.5)) / 2.0, 168.0)
	drop_line_y = origin.y + cell * 0.87 * 11.5

func _shooter() -> Vector2:
	return Vector2(W() / 2.0, H() - 168.0)

func _center(p: Vector2i) -> Vector2:
	var off := cell * 0.5 if p.y % 2 == 1 else 0.0
	return origin + Vector2((p.x + 0.5) * cell + off, (p.y + 0.5 + sink_rows) * cell * 0.87)

func reset_game() -> void:
	_layout()
	grid.clear()
	flying.clear()
	sink_rows = 0
	shots = 0
	fish_saved = 0
	var start_rows := mini(5 + level / 2, 8)
	var types := mini(3 + level / 3, 5)
	var r := RandomNumberGenerator.new()
	r.seed = 500 + level * 131
	fish_total = 0
	for y in start_rows:
		var n := COLS - (1 if y % 2 == 1 else 0)
		for x in n:
			if r.randf() < 0.10:
				continue
			grid[Vector2i(x, y)] = r.randi_range(0, types - 1)
	# place fish bubbles inside the cluster
	var keys := grid.keys()
	for i in range(keys.size() - 1, 0, -1):  # seeded shuffle (Patch 3)
		var j := r.randi_range(0, i)
		var tmp = keys[i]; keys[i] = keys[j]; keys[j] = tmp
	var want_fish := mini(2 + level / 2, 6)
	for k in keys:
		if fish_total >= want_fish:
			break
		if (k as Vector2i).y >= 1:
			grid[k] = 5
			fish_total += 1
	current = rng.randi_range(0, types - 1)
	next_b = rng.randi_range(0, types - 1)
	aim_angle = -PI / 2.0

func _neighbours(p: Vector2i) -> Array:
	var odd := p.y % 2 == 1
	var dirs: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0),
		Vector2i(0, -1), Vector2i(0, 1),
		Vector2i(1 if odd else -1, -1), Vector2i(1 if odd else -1, 1)]
	var out: Array = []
	for d in dirs:
		var n: Vector2i = p + d
		if n.x >= 0 and n.y >= 0 and n.x < COLS and grid.has(n):
			out.append(n)
	return out

func _cluster(start: Vector2i, type: int) -> Array:
	var seen := {start: true}
	var stack: Array = [start]
	var out: Array = []
	while not stack.is_empty():
		var p: Vector2i = stack.pop_back()
		out.append(p)
		for n in _neighbours(p):
			if not seen.has(n) and int(grid[n]) == type:
				seen[n] = true
				stack.append(n)
	return out

func _anchored() -> Dictionary:
	var seen := {}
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
	var d := pos - _shooter()
	if d.length() > 24.0:
		aim_angle = clampf(d.angle(), -PI + 0.28, -0.28)

func _shoot() -> void:
	flying = {"p": _shooter(), "v": Vector2(cos(aim_angle), sin(aim_angle)) * 1180.0, "type": current}
	current = next_b
	var types := mini(3 + level / 3, 5)
	next_b = rng.randi_range(0, types - 1)
	shots += 1
	sfx("shoot", 1.1)

func tick_game(delta: float) -> void:
	if flying.is_empty():
		return
	var steps := 4
	for s in steps:
		if flying.is_empty() or state != ST_PLAYING:
			return
		var p: Vector2 = flying["p"]
		var v: Vector2 = flying["v"]
		p += v * delta / steps
		var r := cell * 0.48
		if p.x < origin.x + r:
			p.x = origin.x + r
			v.x = absf(v.x)
			sfx("bounce", 1.2)
		if p.x > origin.x + cell * (COLS + 0.5) - r:
			p.x = origin.x + cell * (COLS + 0.5) - r
			v.x = -absf(v.x)
			sfx("bounce", 1.2)
		flying["p"] = p
		flying["v"] = v
		var hit := p.y <= origin.y + sink_rows * cell * 0.87 + r
		if not hit:
			for k in grid.keys():
				if p.distance_to(_center(k)) < cell * 0.92:
					hit = true
					break
		if hit:
			_land(p)
			return

func _land(p: Vector2) -> void:
	var type: int = flying["type"]
	flying.clear()
	# nearest free cell
	var best := Vector2i(-1, -1)
	var best_d := 1e12
	for y in rows_max:
		var n := COLS - (1 if y % 2 == 1 else 0)
		for x in n:
			var cpos := Vector2i(x, y)
			if grid.has(cpos):
				continue
			var d := p.distance_squared_to(_center(cpos))
			if d < best_d:
				best_d = d
				best = cpos
	if best.x < 0:
		return
	grid[best] = type
	sfx("hit", 1.3)
	var cluster := _cluster(best, type)
	if cluster.size() >= 3:
		# Pass 15: popping bubbles around a fish frees it, as the how-to
		# teaches (previously only dropping it rescued, which made cap
		# levels near-unwinnable once the sink stopped disconnecting rows).
		var freed: Array = []
		for cpos in cluster:
			for nb in _neighbours(cpos):
				if int(grid[nb]) == 5 and nb not in freed:
					freed.append(nb)
		for cpos in cluster:
			burst(_center(cpos), bubble_cols[type], 10, 240.0)
			grid.erase(cpos)
		for fpos in freed:
			if grid.has(fpos):
				_rescue_fish(fpos)
				grid.erase(fpos)
		add_score(cluster.size() * 40, _center(best), bubble_cols[type])
		sfx("pop", 0.95 + cluster.size() * 0.04)
		buzz(22)
		_drop_hanging()
	else:
		sfx("tap", 0.8)
	# reef sinks every 6 shots
	if shots % 6 == 0 and state == ST_PLAYING:
		_sink()
	_check_end()

func _drop_hanging() -> void:
	var anchored := _anchored()
	var dropped := 0
	for k in grid.keys():
		if not anchored.has(k):
			if int(grid[k]) == 5:
				_rescue_fish(k)
			else:
				burst(_center(k), bubble_cols[int(grid[k])], 6, 170.0)
			grid.erase(k)
			dropped += 1
	if dropped > 0:
		add_score(dropped * 60, Vector2(W() / 2, 300), accent2())
		popup(Vector2(W() / 2, 340), "Dropped %d! +%d" % [dropped, dropped * 60], accent2())
		sfx("collect")

func _rescue_fish(k: Vector2i) -> void:
	fish_saved += 1
	add_score(300, _center(k), Color(1, 0.85, 0.4))
	popup(_center(k) + Vector2(0, -44), "★ Rescued!", Color(1, 0.9, 0.55))
	burst(_center(k), Color(1, 0.8, 0.45), 20, 280.0)
	sfx("success")

func _sink() -> void:
	# Pass 15: offset the whole grid instead of remapping cells. The old
	# parity remap could overwrite a bubble (even a fish, making the level
	# unwinnable) when a landed bubble was processed after its row-mates,
	# and it changed neighbour topology every sink.
	sink_rows += 1
	popup(Vector2(W() / 2, 150), "The reef sinks!", Color(1, 0.75, 0.6))
	sfx("fail", 1.2)

func _check_end() -> void:
	if fish_saved >= fish_total:
		add_score(500, Vector2(W() / 2, 300), accent())
		game_over(true, "All %d reef fish rescued in %d shots." % [fish_total, shots])
		return
	for k in grid.keys():
		if _center(k).y > drop_line_y:
			game_over(false, "Bubbles crossed the danger line. Fish rescued: %d / %d." % [fish_saved, fish_total])
			return
	if grid.is_empty():
		game_over(true, "Reef cleared!")

func hud_text() -> String:
	return "Level %d  •  Fish %d/%d" % [level, fish_saved, fish_total]

func _draw_bubble(c: Control, center: Vector2, type: int, r: float) -> void:
	if type == 5:
		c.draw_circle(center, r, Color(0.85, 0.97, 1.0, 0.42))
		c.draw_arc(center, r, 0, TAU, 36, Color(1, 1, 1, 0.9), 3.0, true)
		# fish
		var bob := sin(time_alive * 3.4 + center.x * 0.05) * 3.0
		var fc := center + Vector2(0, bob)
		c.draw_circle(fc + Vector2(r * 0.10, 0), r * 0.44, Color(1.0, 0.62, 0.30))
		c.draw_polygon(PackedVector2Array([fc + Vector2(-r * 0.28, 0),
			fc + Vector2(-r * 0.72, -r * 0.36), fc + Vector2(-r * 0.72, r * 0.36)]),
			PackedColorArray([Color(1.0, 0.50, 0.25)]))
		c.draw_circle(fc + Vector2(r * 0.30, -r * 0.12), r * 0.10, Color(0.1, 0.12, 0.2))
	else:
		var colr: Color = bubble_cols[type]
		c.draw_circle(center, r, colr)
		c.draw_arc(center, r, 0, TAU, 36, Color(1, 1, 1, 0.55), 2.5, true)
		c.draw_circle(center + Vector2(-r * 0.34, -r * 0.38), r * 0.26, Color(1, 1, 1, 0.65))
		# symbol for colour-blind friendliness
		match type:
			0: c.draw_polygon(star_points(center, r * 0.42, r * 0.20), PackedColorArray([Color(1, 1, 1, 0.85)]))
			1: c.draw_circle(center, r * 0.30, Color(1, 1, 1, 0.85))
			2: c.draw_polygon(PackedVector2Array([center + Vector2(0, -r * 0.42),
				center + Vector2(r * 0.40, r * 0.34), center + Vector2(-r * 0.40, r * 0.34)]),
				PackedColorArray([Color(1, 1, 1, 0.85)]))
			3: rrect(c, Rect2(center - Vector2(r * 0.30, r * 0.30), Vector2(r * 0.60, r * 0.60)), int(r * 0.16), Color(1, 1, 1, 0.85))
			4: c.draw_polygon(heart_points(center, r * 0.52), PackedColorArray([Color(1, 1, 1, 0.85)]))

func draw_game(c: Control) -> void:
	_layout()
	# seaweed + coral floor
	for i in 9:
		var x := 40.0 + i * (W() - 80.0) / 8.0
		var sway := sin(time_alive * 1.6 + i * 1.3) * 12.0
		var pts := PackedVector2Array()
		for k in 7:
			var t := float(k) / 6.0
			pts.append(Vector2(x + sway * t * t, H() - 40.0 - t * 130.0))
		c.draw_polyline(pts, Color(0.25, 0.85, 0.50, 0.55), 9.0, true)
	c.draw_rect(Rect2(0, H() - 46, W(), 46), Color(0.94, 0.80, 0.58, 0.9))
	# danger line
	var dash := 26.0
	var x := 20.0
	while x < W() - 20:
		c.draw_line(Vector2(x, drop_line_y), Vector2(minf(x + dash, W() - 20), drop_line_y),
			Color(1.0, 0.45, 0.40, 0.75), 4.0, true)
		x += dash * 1.7
	rrect(c, Rect2(W() - 156, drop_line_y - 41, 140, 38), 19, Color(0, 0, 0, 0.72))
	dtext(c, "DANGER", Vector2(W() - 86, drop_line_y - 22), 26, Color(1.0, 0.68, 0.60))
	# bubbles
	for k in grid.keys():
		_draw_bubble(c, _center(k), int(grid[k]), cell * 0.47)
	# aim guide
	if aiming and flying.is_empty():
		var p := _shooter()
		var v := Vector2(cos(aim_angle), sin(aim_angle))
		for i in range(1, 15):
			var q := p + v * i * 44.0
			if q.y < origin.y + sink_rows * cell * 0.87:
				break
			c.draw_circle(q, 6.0 - i * 0.22, Color(1, 1, 1, 0.55 - i * 0.03))
	# flying bubble
	if not flying.is_empty():
		_draw_bubble(c, flying["p"], int(flying["type"]), cell * 0.47)
	# shooter clam
	var sh := _shooter()
	c.draw_polygon(PackedVector2Array([sh + Vector2(-62, 44), sh + Vector2(62, 44),
		sh + Vector2(38, -6), sh + Vector2(-38, -6)]), PackedColorArray([accent()]))
	c.draw_arc(sh + Vector2(0, 44), 62, PI, TAU, 28, Color(1, 1, 1, 0.7), 4.0, true)
	_draw_bubble(c, sh, current, cell * 0.47)
	rrect(c, Rect2(sh + Vector2(102, -26), Vector2(96, 40)), 20, Color(0, 0, 0, 0.58))
	dtext(c, "Next", sh + Vector2(150, -6), 26, Color(1, 1, 1), false)
	_draw_bubble(c, sh + Vector2(150, 52), next_b, cell * 0.36)
	rrect(c, Rect2(sh + Vector2(-242, 2), Vector2(148, 44)), 22, Color(0, 0, 0, 0.58))
	dtext(c, "Shots %d" % shots, sh + Vector2(-168, 24), 28, Color(1, 1, 1), false)

func selftest_step(i: int) -> void:
	if not flying.is_empty():
		return
	# aim at a bubble of the current colour if one exists
	var target := Vector2(W() / 2, origin.y + 60)
	for k in grid.keys():
		if int(grid[k]) == current:
			target = _center(k)
			break
	press(_shooter() + (target - _shooter()).normalized() * 200.0)
	release(target)

# Menu motif (extracted verbatim from core draw_menu_art, "bubbles" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	var bcols: Array[Color] = [accent(), accent2(), Color(1, 0.6, 0.8), Color(0.5, 0.85, 1), Color(0.65, 0.95, 0.6)]
	var spots := [Vector2(-58, -44), Vector2(6, -66), Vector2(64, -36), Vector2(-30, 6), Vector2(42, 22), Vector2(-70, 44)]
	for i in spots.size():
		var p: Vector2 = center + spots[i]
		var r := 34.0 - i * 2.0
		c.draw_circle(p, r, bcols[i % bcols.size()])
		c.draw_circle(p + Vector2(-r * 0.34, -r * 0.38), r * 0.26, Color(1, 1, 1, 0.65))
	c.draw_polygon(PackedVector2Array([center + Vector2(-26, 96), center + Vector2(26, 96),
		center + Vector2(0, 58)]), PackedColorArray([accent()]))
