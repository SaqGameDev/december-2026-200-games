# Autumn Forest Maze — a squirrel, three acorns and a burrow in a
# generated autumn maze. The twist: falling leaves gradually cover
# the path you have taken. Your golden breadcrumb trail fades under
# accumulating leaf piles until it is erased completely, so the way
# back is a memory test. Occasional telegraphed wind gusts blow
# leaves off part of the trail and briefly give it back.
# Distinct from hedge regrowth, cave lantern, market schedule, ice
# sliding, library carts, clockwork gears and coral air: here the
# maze never changes — your record of it disappears.
extends "res://scripts/core.gd"

const DIRS: Array = [Vector2i(0, -1), Vector2i(1, 0),
	Vector2i(0, 1), Vector2i(-1, 0)]
const BITS: Array = [1, 2, 4, 8]  # N E S W
const LEAF_COLS: Array = [Color(0.92, 0.50, 0.20),
	Color(0.85, 0.32, 0.22), Color(0.95, 0.72, 0.28),
	Color(0.78, 0.45, 0.18), Color(0.65, 0.30, 0.20)]

var cols: int = 9
var rows: int = 11
var walls: Array = []          # walls[y][x] bitmask of walled sides
var acorns: Dictionary = {}    # Vector2i -> true
var acorns_got: int = 0
var start_cell := Vector2i(0, 10)
var exit_cell := Vector2i(8, 0)
var player_cell := Vector2i(0, 10)
var target_cell := Vector2i(0, 10)
var player_pos := Vector2(0, 10)
var moving: bool = false
var move_dir := Vector2i.ZERO
var queued_dir := Vector2i.ZERO
var face_dir := Vector2i(0, -1)
var trail: Dictionary = {}     # Vector2i -> {age, cover}
var leaves_falling: Array = [] # {p, v, rot, spin, col, sway}
var leaf_spawn_t: float = 0.0
var wind_t: float = 16.0       # seconds until the next gust warns
var wind_warn: float = 0.0     # >0 while telegraphing
var gust_t: float = 0.0        # >0 while the gust blows
var time_left: float = 105.0
var clock: float = 0.0
var msg: String = ""
var msg_t: float = 0.0
var bump_t: float = 0.0
var bump_msg_cd: float = 0.0
var ended: bool = false
var cell_px: float = 72.0
var origin := Vector2.ZERO
var swipe_acc := Vector2.ZERO
var steps_taken: int = 0
# Patch Pass 5 perf: static floor/edge layers batched into ArrayMeshes
# (was ~3000 draw calls/frame at L10: 130 cells x litter + walled
# edges x canopy circles; measured draw 12.3ms on server CPU)
var _floor_mesh: ArrayMesh = null
var _edge_mesh: ArrayMesh = null
var _static_sig: Array = []

func game_config() -> Dictionary:
	return {
		"title": "Autumn Forest Maze",
		"subtitle": "Leaves erase your trail.",
		"howto": "Swipe, tap a direction, or use the arrow pad to guide the squirrel through the autumn maze. Gather the 3 acorns to open the burrow, then reach it before dusk.\n\nYour path leaves a golden breadcrumb trail — but leaves keep falling. Leaf piles build up on the squares you have walked and slowly bury the trail until it is gone, so dead ends you explored stop being marked. Remember your turns, or re-walk a square to freshen its trail.\n\nWhen the wind rises, a gust is coming: it blows the leaves off part of your trail and gives some of it back. Later levels are bigger mazes with heavier leaf-fall.",
		"hint": "Leaves bury your trail!",
		"motif": "autumnforest",
		"has_levels": true,
		"bg_top": Color(0.227, 0.141, 0.094), "bg_bot": Color(0.141, 0.102, 0.180),
		"accent": Color(1.0, 0.604, 0.239), "accent2": Color(1.0, 0.820, 0.400),
		"panel": Color(0.165, 0.110, 0.086, 0.94),
	}

func hud_text() -> String:
	return "Lv%d Ac %d/3 %ds" % [level, acorns_got,
		maxi(0, int(ceil(time_left)))]

func _layout() -> void:
	cell_px = minf((base_w() - 36.0) / float(cols), 792.0 / float(rows))
	origin = Vector2((base_w() - cell_px * float(cols)) / 2.0, 136.0)

func _center(p: Vector2i) -> Vector2:
	return origin + Vector2((float(p.x) + 0.5) * cell_px,
		(float(p.y) + 0.5) * cell_px)

func _pos_px(p: Vector2) -> Vector2:
	return origin + Vector2((p.x + 0.5) * cell_px,
		(p.y + 0.5) * cell_px)

func _in_bounds(p: Vector2i) -> bool:
	return p.x >= 0 and p.y >= 0 and p.x < cols and p.y < rows

func _edge_open(p: Vector2i, di: int) -> bool:
	var n: Vector2i = p + DIRS[di]
	if not _in_bounds(n):
		return false
	return (int(walls[p.y][p.x]) & int(BITS[di])) == 0

# BFS route (cells after `from`, ending at `to`); [] if none.
func _path(from: Vector2i, to: Vector2i) -> Array:
	if from == to:
		return [from]
	var prev: Dictionary = {from: from}
	var queue: Array = [from]
	while not queue.is_empty():
		var cur: Vector2i = queue.pop_front()
		for di in 4:
			if not _edge_open(cur, di):
				continue
			var n: Vector2i = cur + DIRS[di]
			if prev.has(n):
				continue
			prev[n] = cur
			if n == to:
				queue.clear()
				break
			queue.append(n)
	if not prev.has(to):
		return []
	var path: Array = [to]
	var cur2: Vector2i = to
	while cur2 != from:
		cur2 = prev[cur2]
		path.push_front(cur2)
	return path

func _generate() -> void:
	# Recursive-backtracker perfect maze, then braid a few loops so
	# a buried trail is a memory test, not a death sentence.
	walls.clear()
	for y in rows:
		var row_arr: Array = []
		for x in cols:
			row_arr.append(15)
		walls.append(row_arr)
	var seen: Dictionary = {start_cell: true}
	var stack: Array = [start_cell]
	while not stack.is_empty():
		var cur: Vector2i = stack[stack.size() - 1]
		var options: Array = []
		for di in 4:
			var n: Vector2i = cur + DIRS[di]
			if _in_bounds(n) and not seen.has(n):
				options.append(di)
		if options.is_empty():
			stack.pop_back()
			continue
		var di2: int = int(options[rng.randi() % options.size()])
		var nxt: Vector2i = cur + DIRS[di2]
		walls[cur.y][cur.x] = int(walls[cur.y][cur.x]) & ~int(BITS[di2])
		walls[nxt.y][nxt.x] = int(walls[nxt.y][nxt.x]) \
			& ~int(BITS[(di2 + 2) % 4])
		seen[nxt] = true
		stack.append(nxt)
	var braids: int = 4 + mini(level, 4)
	for b in braids:
		var p := Vector2i(rng.randi_range(0, cols - 1),
			rng.randi_range(0, rows - 1))
		var di3: int = rng.randi() % 4
		var n2: Vector2i = p + DIRS[di3]
		if _in_bounds(n2):
			walls[p.y][p.x] = int(walls[p.y][p.x]) & ~int(BITS[di3])
			walls[n2.y][n2.x] = int(walls[n2.y][n2.x]) \
				& ~int(BITS[(di3 + 2) % 4])
	# Acorns: one early on the route, two in far dead ends.
	acorns.clear()
	var route: Array = _path(start_cell, exit_cell)
	if route.size() > 8:
		var early: Vector2i = route[mini(6, route.size() - 2)]
		if early != start_cell and early != exit_cell:
			acorns[early] = true
	var dead_ends: Array = []
	for y in rows:
		for x in cols:
			var p2 := Vector2i(x, y)
			if p2 == start_cell or p2 == exit_cell:
				continue
			var degree: int = 0
			for di in 4:
				if (int(walls[y][x]) & int(BITS[di])) == 0:
					degree += 1
			if degree == 1:
				dead_ends.append(p2)
	dead_ends.shuffle()
	dead_ends.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		return _path(start_cell, a).size() > _path(start_cell, b).size())
	for p3 in dead_ends:
		if acorns.size() >= 3:
			break
		if not acorns.has(p3):
			acorns[p3] = true
	var guard: int = 0
	while acorns.size() < 3 and guard < 80:
		guard += 1
		var p4 := Vector2i(rng.randi_range(0, cols - 1),
			rng.randi_range(0, rows - 1))
		if p4 != start_cell and p4 != exit_cell:
			acorns[p4] = true

func reset_game() -> void:
	cols = mini(8 + level, 10)
	rows = mini(10 + level, 13)
	start_cell = Vector2i(0, rows - 1)
	exit_cell = Vector2i(cols - 1, 0)
	_layout()
	_generate()
	_floor_mesh = null  # Patch Pass 5 perf: rebuild static meshes
	player_cell = start_cell
	target_cell = start_cell
	player_pos = Vector2(start_cell)
	moving = false
	move_dir = Vector2i.ZERO
	queued_dir = Vector2i.ZERO
	face_dir = Vector2i(0, -1)
	trail = {start_cell: {"age": 0.0, "cover": 0.0}}
	leaves_falling.clear()
	leaf_spawn_t = 0.0
	wind_t = rng.randf_range(14.0, 19.0)
	wind_warn = 0.0
	gust_t = 0.0
	acorns_got = 0
	time_left = 100.0 + float(mini(level, 5)) * 6.0
	clock = 0.0
	msg = ""
	msg_t = 0.0
	bump_t = 0.0
	bump_msg_cd = 0.0
	ended = false
	steps_taken = 0

func _set_msg(text: String) -> void:
	msg = text
	msg_t = 2.6

func cover_rate() -> float:
	# Fraction of a trail square buried per second once leaves start
	# landing on it; heavier leaf-fall on later levels.
	return 0.038 + float(mini(level, 6)) * 0.007

func _queue_dir(d: Vector2i) -> void:
	queued_dir = d
	if not moving and d != Vector2i.ZERO:
		_try_step(d)

func _try_step(d: Vector2i) -> bool:
	var di: int = DIRS.find(d)
	if di < 0 or moving or ended:
		return false
	if not _edge_open(player_cell, di):
		bump_t = 0.22
		face_dir = d
		sfx("tap", 0.55)
		if bump_msg_cd <= 0.0:
			bump_msg_cd = 1.8
			_set_msg("Thick autumn hedge that way")
		queued_dir = Vector2i.ZERO
		return false
	target_cell = player_cell + d
	move_dir = d
	face_dir = d
	moving = true
	sfx("tap", 1.25)
	return true

func _arrive() -> void:
	player_cell = target_cell
	player_pos = Vector2(player_cell)
	moving = false
	steps_taken += 1
	if not trail.has(player_cell):
		trail[player_cell] = {"age": 0.0, "cover": 0.0}
		add_score(2)
	else:
		# Re-walking a square freshens its trail under the leaves.
		var tr: Dictionary = trail[player_cell]
		tr["age"] = 0.0
		tr["cover"] = minf(float(tr["cover"]), 0.15)
	if acorns.has(player_cell):
		acorns.erase(player_cell)
		acorns_got += 1
		var px: Vector2 = _center(player_cell)
		var pop := Vector2(clampf(px.x, 180.0, 540.0),
			clampf(px.y - 48.0, 310.0, 860.0))
		add_score(100, pop, accent2())
		popup(pop + Vector2(0, -64), "Acorn %d/3" % acorns_got,
			accent())
		burst(px, accent2(), 22, 260.0)
		sfx("collect", 1.05 + float(acorns_got) * 0.12)
		buzz(35)
		if acorns_got >= 3:
			_set_msg("The burrow is open!")
		_update_hud()
	if player_cell == exit_cell:
		if acorns_got >= 3:
			ended = true
			queued_dir = Vector2i.ZERO
			add_score(250 + int(time_left) * 3,
				Vector2(360, 372), accent2())
			popup(Vector2(360, 308), "Home for winter!", accent())
			burst(_center(exit_cell), accent(), 34, 330.0)
			game_over(true,
				"Into the burrow in %.0fs with %d acorns.\nTrail squares buried: %d"
				% [clock, acorns_got, buried_count()])
			return
		_set_msg("Burrow shut — %d more acorn%s"
			% [3 - acorns_got, "s" if 3 - acorns_got > 1 else ""])
		sfx("fail", 0.9)
		queued_dir = Vector2i.ZERO
		return
	if queued_dir != Vector2i.ZERO:
		if not _try_step(queued_dir):
			queued_dir = Vector2i.ZERO

func buried_count() -> int:
	var n: int = 0
	for k in trail.keys():
		if float(trail[k]["cover"]) >= 0.98:
			n += 1
	return n

func tick_game(delta: float) -> void:
	if ended:
		return
	clock += delta
	msg_t = maxf(0.0, msg_t - delta)
	bump_t = maxf(0.0, bump_t - delta)
	bump_msg_cd = maxf(0.0, bump_msg_cd - delta)
	time_left -= delta
	# The twist: leaves settle on walked squares and bury the trail.
	var rate: float = cover_rate()
	for k in trail.keys():
		var tr: Dictionary = trail[k]
		tr["age"] = float(tr["age"]) + delta
		if float(tr["age"]) > 2.5 and k != player_cell:
			tr["cover"] = minf(1.0, float(tr["cover"]) + rate * delta)
	# Wind: telegraph, then a gust strips leaves off part of the trail.
	if gust_t > 0.0:
		gust_t -= delta
	elif wind_warn > 0.0:
		wind_warn -= delta
		if wind_warn <= 0.0:
			_do_gust()
	else:
		wind_t -= delta
		if wind_t <= 0.0:
			wind_warn = 2.2
			sfx("hit", 1.4)
			_set_msg("Wind rising — leaves will lift!")
	# Falling leaves, denser on later levels and in a gust.
	leaf_spawn_t -= delta
	var spawn_gap: float = clampf(0.34 - float(level) * 0.03,
		0.13, 0.34)
	if gust_t > 0.0:
		spawn_gap *= 0.35
	if leaf_spawn_t <= 0.0:
		leaf_spawn_t = spawn_gap
		_spawn_leaf()
	var li: int = leaves_falling.size() - 1
	while li >= 0:
		var lf: Dictionary = leaves_falling[li]
		var p: Vector2 = lf["p"]
		var v: Vector2 = lf["v"]
		p += v * delta
		p.x += sin(clock * 3.0 + float(lf["sway"])) * 26.0 * delta
		if gust_t > 0.0:
			p.x += 260.0 * delta
		lf["p"] = p
		lf["rot"] = float(lf["rot"]) + float(lf["spin"]) * delta
		if p.y > origin.y + cell_px * float(rows) + 24.0 \
				or p.x > base_w() + 40.0:
			leaves_falling.remove_at(li)
		li -= 1
	if moving:
		var dest := Vector2(target_cell)
		var d: Vector2 = dest - player_pos
		var step: float = 3.7 * delta
		if d.length() <= step:
			_arrive()
			if ended:
				return
		else:
			player_pos += d.normalized() * step
	if time_left <= 0.0 and not ended:
		ended = true
		game_over(false,
			"Dusk fell with %d of 3 acorns gathered." % acorns_got)

func _spawn_leaf() -> void:
	# Half the leaves drift down onto walked squares, where the
	# piles are visibly building over the trail.
	var start: Vector2
	if not trail.is_empty() and rng.randf() < 0.55:
		var keys: Array = trail.keys()
		var cell: Vector2i = keys[rng.randi() % keys.size()]
		var ctr: Vector2 = _center(cell)
		start = Vector2(ctr.x + rng.randf_range(-30.0, 30.0),
			maxf(origin.y - 16.0, ctr.y - rng.randf_range(120.0, 260.0)))
	else:
		start = Vector2(rng.randf_range(20.0, base_w() - 20.0),
			origin.y - 18.0)
	leaves_falling.append({"p": start,
		"v": Vector2(rng.randf_range(-14.0, 14.0),
			rng.randf_range(46.0, 78.0)),
		"rot": rng.randf() * TAU,
		"spin": rng.randf_range(-2.4, 2.4),
		"col": LEAF_COLS[rng.randi() % LEAF_COLS.size()],
		"sway": rng.randf() * 10.0})
	if leaves_falling.size() > 90:
		leaves_falling.pop_front()

func _do_gust() -> void:
	gust_t = 1.6
	wind_t = rng.randf_range(15.0, 21.0)
	sfx("bounce", 1.3)
	buzz(25)
	# Strip most of the cover off up to eight buried squares.
	var buried: Array = []
	for k in trail.keys():
		if float(trail[k]["cover"]) > 0.25:
			buried.append(k)
	buried.shuffle()
	var cleared: int = 0
	for k in buried:
		if cleared >= 8:
			break
		var tr: Dictionary = trail[k]
		tr["cover"] = maxf(0.0, float(tr["cover"]) - 0.65)
		tr["age"] = minf(float(tr["age"]), 1.2)
		burst(_center(k), accent(), 6, 170.0)
		cleared += 1
	if cleared > 0:
		_set_msg("Gust! Trail showing again")
	else:
		_set_msg("A gust shakes the trees")

func _dpad_rects() -> Dictionary:
	var cx := base_w() / 2.0
	var cy := 1108.0
	var s := 72.0
	return {
		Vector2i(0, -1): Rect2(cx - s / 2.0, cy - s - 6.0, s, s),
		Vector2i(0, 1): Rect2(cx - s / 2.0, cy + 6.0, s, s),
		Vector2i(-1, 0): Rect2(cx - s - 6.0 - s / 2.0, cy - s / 2.0, s, s),
		Vector2i(1, 0): Rect2(cx + 6.0 + s / 2.0, cy - s / 2.0, s, s),
	}

func press(pos: Vector2) -> void:
	pos -= _scene_off()  # Patch Pass 4 viewport
	_layout()
	swipe_acc = Vector2.ZERO
	var pad: Dictionary = _dpad_rects()
	for d in pad.keys():
		if (pad[d] as Rect2).has_point(pos):
			_queue_dir(d)
			return
	var rel: Vector2 = pos - _pos_px(player_pos)
	if pos.y < origin.y + cell_px * float(rows) + 16.0:
		if absf(rel.x) > absf(rel.y):
			_queue_dir(Vector2i(1 if rel.x > 0.0 else -1, 0))
		else:
			_queue_dir(Vector2i(0, 1 if rel.y > 0.0 else -1))

func drag(pos: Vector2, rel: Vector2) -> void:
	swipe_acc += rel
	if swipe_acc.length() < 34.0:
		return
	if absf(swipe_acc.x) > absf(swipe_acc.y):
		_queue_dir(Vector2i(1 if swipe_acc.x > 0.0 else -1, 0))
	else:
		_queue_dir(Vector2i(0, 1 if swipe_acc.y > 0.0 else -1))
	swipe_acc = Vector2.ZERO

# ---------------------------------------------------------------- drawing
func _hash2(x: int, y: int, k: int) -> float:
	var v: int = (x * 374761393 + y * 668265263 + k * 1442695041) \
		& 0x7fffffff
	return float(v % 1000) / 1000.0

var _unit20: PackedVector2Array = PackedVector2Array()
func ellipse_pts(centre: Vector2, rx: float, ry: float,
		rot: float = 0.0) -> PackedVector2Array:
	if _unit20.is_empty():
		for i in 20:
			var a: float = float(i) / 20.0 * TAU
			_unit20.append(Vector2(cos(a), sin(a)))
	var pts := PackedVector2Array()
	pts.resize(20)
	if rot == 0.0:
		for i in 20:
			pts[i] = centre + Vector2(_unit20[i].x * rx, _unit20[i].y * ry)
	else:
		var cs := cos(rot)
		var sn := sin(rot)
		for i in 20:
			var u := Vector2(_unit20[i].x * rx, _unit20[i].y * ry)
			pts[i] = centre + Vector2(u.x * cs - u.y * sn, u.x * sn + u.y * cs)
	return pts

func draw_leaf_shape(c: Control, p: Vector2, s: float, rot: float,
		col: Color) -> void:
	c.draw_polygon(ellipse_pts(p, s, s * 0.52, rot),
		PackedColorArray([col]))
	var dir := Vector2(cos(rot), sin(rot))
	c.draw_line(p - dir * s * 0.9, p + dir * s * 1.05,
		col.darkened(0.35), 2.0, true)

# Patch Pass 5 perf: pile leaves are small and numerous (300+/frame);
# 10-point leaf, no stem -- visually identical at pile scale.
var _unit10: PackedVector2Array = PackedVector2Array()
func draw_pile_leaf(c: Control, p: Vector2, s: float, rot: float,
		col: Color) -> void:
	if _unit10.is_empty():
		for i in 10:
			var a: float = float(i) / 10.0 * TAU
			_unit10.append(Vector2(cos(a), sin(a)))
	var cs := cos(rot)
	var sn := sin(rot)
	var pts := PackedVector2Array()
	pts.resize(10)
	for i in 10:
		var u := Vector2(_unit10[i].x * s, _unit10[i].y * s * 0.52)
		pts[i] = p + Vector2(u.x * cs - u.y * sn, u.x * sn + u.y * cs)
	c.draw_polygon(pts, PackedColorArray([col]))

func draw_acorn(c: Control, centre: Vector2, s: float) -> void:
	var bob: float = sin(time_alive * 3.2 + centre.x * 0.04) * 3.0
	var p: Vector2 = centre + Vector2(0, bob)
	c.draw_circle(p, s * 0.60,
		Color(accent2(), 0.20 + 0.10 * sin(time_alive * 4.0)))
	# nut body + cap + stem
	c.draw_polygon(ellipse_pts(p + Vector2(0, s * 0.10),
		s * 0.30, s * 0.40), PackedColorArray([Color(0.82, 0.58, 0.30)]))
	c.draw_polygon(ellipse_pts(p + Vector2(0, s * 0.34),
		s * 0.16, s * 0.16), PackedColorArray([Color(0.74, 0.50, 0.26)]))
	var cap := PackedVector2Array()
	for i in 13:
		var a: float = PI + float(i) / 12.0 * PI
		cap.append(p + Vector2(cos(a) * s * 0.36,
			-s * 0.08 + sin(a) * s * 0.26))
	cap.append(p + Vector2(s * 0.36, -s * 0.02))
	cap.append(p + Vector2(-s * 0.36, -s * 0.02))
	c.draw_polygon(cap, PackedColorArray([Color(0.48, 0.32, 0.18)]))
	c.draw_line(p + Vector2(0, -s * 0.30), p + Vector2(s * 0.10, -s * 0.46),
		Color(0.42, 0.28, 0.15), 4.0, true)
	c.draw_circle(p + Vector2(-s * 0.12, s * 0.12), s * 0.07,
		Color(1, 1, 1, 0.55))

func draw_squirrel(c: Control, centre: Vector2, s: float) -> void:
	var bob: float = sin(time_alive * (11.0 if moving else 2.8)) \
		* (2.6 if moving else 1.2)
	var p: Vector2 = centre + Vector2(0, bob)
	if bump_t > 0.0:
		p += Vector2(face_dir) * bump_t * 16.0
	var face: float = 1.0
	if face_dir.x < 0:
		face = -1.0
	c.draw_circle(centre + Vector2(0, s * 0.42), s * 0.30,
		Color(0, 0, 0, 0.30))
	var coat: Color = Color(0.78, 0.45, 0.24)
	var cream: Color = Color(0.97, 0.88, 0.72)
	# big curled tail behind
	var tail_sway: float = sin(time_alive * 3.4) * 0.12
	var tail_pts := PackedVector2Array()
	for i in 15:
		var t: float = float(i) / 14.0
		var a: float = lerpf(2.6, -0.7, t) + tail_sway
		var r: float = s * (0.30 + sin(t * PI) * 0.20)
		tail_pts.append(p + Vector2(-face * s * 0.22 + cos(a) * r * face,
			s * 0.18 + sin(a) * r))
	c.draw_polyline(tail_pts, coat.darkened(0.10), s * 0.30, true)
	c.draw_polyline(tail_pts, coat.lightened(0.12), s * 0.17, true)
	# feet
	var step: float = sin(time_alive * 12.0) * s * 0.08 if moving else 0.0
	c.draw_circle(p + Vector2(-s * 0.15, s * 0.44 + step), s * 0.11,
		coat.darkened(0.25))
	c.draw_circle(p + Vector2(s * 0.15, s * 0.44 - step), s * 0.11,
		coat.darkened(0.25))
	# body + belly
	c.draw_polygon(ellipse_pts(p + Vector2(0, s * 0.16),
		s * 0.30, s * 0.34), PackedColorArray([coat]))
	c.draw_polygon(ellipse_pts(p + Vector2(face * s * 0.05, s * 0.24),
		s * 0.19, s * 0.24), PackedColorArray([cream]))
	# little paws holding nothing (yet)
	c.draw_circle(p + Vector2(face * s * 0.26, s * 0.14), s * 0.10,
		coat.darkened(0.12))
	# head, ear tufts, muzzle
	var head: Vector2 = p + Vector2(face * s * 0.08, -s * 0.34)
	for ear in [-1.0, 1.0]:
		var eb: Vector2 = head + Vector2(ear * s * 0.16, -s * 0.16)
		c.draw_polygon(PackedVector2Array([
			eb + Vector2(-s * 0.09, s * 0.04),
			eb + Vector2(ear * s * 0.04, -s * 0.24),
			eb + Vector2(s * 0.10, s * 0.02)]),
			PackedColorArray([coat.darkened(0.08)]))
		c.draw_line(eb + Vector2(ear * s * 0.04, -s * 0.24),
			eb + Vector2(ear * s * 0.10, -s * 0.36),
			coat.darkened(0.30), 3.0, true)
	c.draw_circle(head, s * 0.27, coat)
	c.draw_polygon(ellipse_pts(head + Vector2(face * s * 0.18, s * 0.08),
		s * 0.15, s * 0.11), PackedColorArray([cream]))
	c.draw_circle(head + Vector2(face * s * 0.30, s * 0.04), s * 0.055,
		Color(0.16, 0.11, 0.09))
	var look: Vector2 = Vector2(face_dir) * s * 0.04
	c.draw_circle(head + Vector2(face * s * 0.10, -s * 0.06) + look,
		s * 0.065, Color(0.12, 0.09, 0.08))
	c.draw_circle(head + Vector2(face * s * 0.08, -s * 0.09) + look,
		s * 0.025, Color(1, 1, 1, 0.9))
	c.draw_arc(head + Vector2(face * s * 0.16, s * 0.10) + look,
		s * 0.07, PI * 0.1, PI * 0.8, 10, Color(0.45, 0.26, 0.16), 3.0, true)

# Patch Pass 4 viewport: fixed 720x1280 scene centred on tall/tablet
# screens. draw_game draws at +_scene_off(), press/drag/release subtract
# it, burst/popup positions (scene coords) gain it here, and scene
# layout width is pinned to base_w(). Strict no-op at base size, where
# ox() == oy() == 0 and base_w() == W(). Core gradient/deco already
# fills the screen edges behind the centred scene.
func _scene_off() -> Vector2:
	return Vector2(ox(), oy())
func burst(pos: Vector2, color: Color, count: int = 18,
		speed: float = 260.0) -> void:
	super.burst(pos + _scene_off(), color, count, speed)
func popup(pos: Vector2, text: String,
		color: Color = Color(1, 0.9, 0.4)) -> void:
	super.popup(pos + _scene_off(), text, color)

# --- Patch Pass 5 perf: static-layer mesh batching helpers ---
func _m_tri(verts: PackedVector3Array, cols: PackedColorArray,
		a: Vector2, b: Vector2, d: Vector2, col: Color) -> void:
	verts.append(Vector3(a.x, a.y, 0.0))
	verts.append(Vector3(b.x, b.y, 0.0))
	verts.append(Vector3(d.x, d.y, 0.0))
	cols.append(col)
	cols.append(col)
	cols.append(col)

func _m_quad(verts: PackedVector3Array, cols: PackedColorArray,
		a: Vector2, b: Vector2, d: Vector2, e: Vector2, col: Color) -> void:
	_m_tri(verts, cols, a, b, d, col)
	_m_tri(verts, cols, a, d, e, col)

func _m_rect(verts: PackedVector3Array, cols: PackedColorArray,
		rect: Rect2, col: Color) -> void:
	_m_quad(verts, cols, rect.position,
		rect.position + Vector2(rect.size.x, 0),
		rect.position + rect.size,
		rect.position + Vector2(0, rect.size.y), col)

func _m_circle(verts: PackedVector3Array, cols: PackedColorArray,
		centre: Vector2, r: float, col: Color) -> void:
	var prev := centre + Vector2(r, 0)
	for i in range(1, 17):
		var a: float = float(i) / 16.0 * TAU
		var pt := centre + Vector2(cos(a) * r, sin(a) * r)
		_m_tri(verts, cols, centre, prev, pt, col)
		prev = pt

func _m_line(verts: PackedVector3Array, cols: PackedColorArray,
		a: Vector2, b: Vector2, col: Color, width: float) -> void:
	var side: Vector2 = (b - a).normalized().orthogonal() * width * 0.5
	_m_quad(verts, cols, a - side, b - side, b + side, a + side, col)

func _m_leaf(verts: PackedVector3Array, cols: PackedColorArray,
		p: Vector2, s: float, rot: float, col: Color) -> void:
	var pts := ellipse_pts(p, s, s * 0.52, rot)
	for i in range(1, 19):
		_m_tri(verts, cols, pts[0], pts[i], pts[i + 1], col)
	var dir := Vector2(cos(rot), sin(rot))
	_m_line(verts, cols, p - dir * s * 0.9, p + dir * s * 1.05,
		col.darkened(0.35), 2.0)

func _make_mesh(verts: PackedVector3Array,
		cols: PackedColorArray) -> ArrayMesh:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_COLOR] = cols
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh

func _ensure_static_meshes() -> void:
	var sig := [cols, rows, cell_px, origin, start_cell]
	if _floor_mesh != null and sig == _static_sig:
		return
	_static_sig = sig
	# floor + litter (identical geometry/colours/order to the old loop)
	var fv := PackedVector3Array()
	var fc := PackedColorArray()
	for y in rows:
		for x in cols:
			var rect := Rect2(origin + Vector2(float(x) * cell_px,
				float(y) * cell_px), Vector2(cell_px, cell_px))
			var floor_col: Color = Color(0.42, 0.30, 0.19) \
				if (x + y) % 2 == 0 else Color(0.38, 0.27, 0.17)
			_m_rect(fv, fc, rect, floor_col)
			for k in 4:
				var hx: float = _hash2(x, y, k * 3 + 1)
				var hy: float = _hash2(x, y, k * 5 + 2)
				var lp: Vector2 = rect.position + Vector2(
					8.0 + hx * (cell_px - 16.0),
					8.0 + hy * (cell_px - 16.0))
				var lc: Color = LEAF_COLS[int(_hash2(x, y, k + 9) * 5.0) % 5]
				lc.a = 0.35
				_m_leaf(fv, fc, lp, 6.0, _hash2(x, y, k + 20) * TAU, lc)
	_floor_mesh = _make_mesh(fv, fc)
	# hedge edges (identical geometry/colours/order to _draw_edge)
	var ev := PackedVector3Array()
	var ec := PackedColorArray()
	for y in rows:
		for x in cols:
			var p3 := Vector2i(x, y)
			var tl: Vector2 = origin + Vector2(float(x) * cell_px,
				float(y) * cell_px)
			_m_edge(ev, ec, p3, 0, tl, tl + Vector2(cell_px, 0))
			_m_edge(ev, ec, p3, 3, tl, tl + Vector2(0, cell_px))
			if y == rows - 1:
				_m_edge(ev, ec, p3, 2, tl + Vector2(0, cell_px),
					tl + Vector2(cell_px, cell_px))
			if x == cols - 1:
				_m_edge(ev, ec, p3, 1, tl + Vector2(cell_px, 0),
					tl + Vector2(cell_px, cell_px))
	_edge_mesh = _make_mesh(ev, ec)

func _m_edge(verts: PackedVector3Array, cols: PackedColorArray,
		p: Vector2i, di: int, a: Vector2, b: Vector2) -> void:
	var walled: bool = (int(walls[p.y][p.x]) & int(BITS[di])) != 0
	if not walled and _in_bounds(p + DIRS[di]):
		return
	_m_line(verts, cols, a, b, Color(0.30, 0.20, 0.12), cell_px * 0.30)
	_m_line(verts, cols, a, b, Color(0.40, 0.28, 0.16), cell_px * 0.18)
	for i in 4:
		var tt: float = (float(i) + 0.5) / 4.0
		var bp: Vector2 = a.lerp(b, tt)
		var jitter: float = (_hash2(p.x * 4 + di, p.y * 4, i) - 0.5) \
			* cell_px * 0.16
		var side: Vector2 = (b - a).normalized().orthogonal()
		bp += side * jitter
		var lc: Color = LEAF_COLS[int(_hash2(p.x + di * 7, p.y, i + 3)
			* 5.0) % 5]
		_m_circle(verts, cols, bp, cell_px * 0.17, lc.darkened(0.18))
		_m_circle(verts, cols, bp + Vector2(-cell_px * 0.05, -cell_px * 0.05),
			cell_px * 0.11, lc)
	_m_circle(verts, cols, a, cell_px * 0.15, Color(0.36, 0.25, 0.15))
	_m_circle(verts, cols, b, cell_px * 0.15, Color(0.36, 0.25, 0.15))

# Patch Pass 8 maze cell-label re-layout: pill wider than the
# smallest cell, clamped inside the board, drawn after the walls
# so START/EXIT stay legible at the highest level.
func _cell_label(c: Control, text: String, ctr: Vector2, fsize: int,
		fg: Color, bg: Color, board: Rect2, pill_w: float) -> void:
	var ph: float = float(fsize) + 12.0
	var px: float = clampf(ctr.x, board.position.x + pill_w / 2.0 + 2.0,
		board.position.x + board.size.x - pill_w / 2.0 - 2.0)
	var py: float = clampf(ctr.y, board.position.y + ph / 2.0 + 2.0,
		board.position.y + board.size.y - ph / 2.0 - 2.0)
	rrect(c, Rect2(px - pill_w / 2.0, py - ph / 2.0, pill_w, ph),
		int(ph / 2.0), bg)
	dtext(c, text, Vector2(px, py), fsize, fg)

func draw_game(c: Control) -> void:
	c.draw_set_transform(scene_off(), 0.0, Vector2.ONE)
	_layout()
	var board := Rect2(origin - Vector2(12, 12),
		Vector2(cell_px * float(cols) + 24.0,
			cell_px * float(rows) + 24.0))
	rrect(c, board.grow(6.0), 26, Color(0.20, 0.13, 0.09),
		Color(accent(), 0.55), 3)
	# leaf-litter floor; walked squares glow, then leaves bury them
	# Patch Pass 5 perf: static floor+litter is one batched mesh
	_ensure_static_meshes()
	c.draw_mesh(_floor_mesh, null)
	# START label drawn after the edge mesh below (Patch Pass 8)
	# breadcrumb trail under its leaf piles
	for k in trail.keys():
		var tr: Dictionary = trail[k]
		var cover: float = float(tr["cover"])
		var ctr: Vector2 = _center(k)
		var glow: float = clampf(1.0 - cover, 0.0, 1.0)
		if glow > 0.03:
			c.draw_circle(ctr, cell_px * 0.30,
				Color(1.0, 0.82, 0.40, 0.30 * glow))
			# paw-print breadcrumbs, fading as cover grows
			for off in [Vector2(0, 4), Vector2(-9, -6), Vector2(9, -6)]:
				c.draw_circle(ctr + off, 4.6 if off.y > 0.0 else 3.2,
					Color(1.0, 0.88, 0.50, 0.95 * glow))
		if cover > 0.04:
			# leaf pile: more, bigger leaves the deeper the cover
			var pile_n: int = 2 + int(cover * 7.0)
			for n in pile_n:
				var hx2: float = _hash2(k.x, k.y, n * 7 + 31)
				var hy2: float = _hash2(k.x, k.y, n * 11 + 47)
				var lp2: Vector2 = ctr + Vector2(
					(hx2 - 0.5) * cell_px * 0.72,
					(hy2 - 0.5) * cell_px * 0.72)
				var lc2: Color = LEAF_COLS[(n + k.x + k.y) % 5]
				draw_pile_leaf(c, lp2, 9.0 + cover * 6.0,
					_hash2(k.x, k.y, n + 60) * TAU, lc2)
	# burrow exit with acorn sockets
	var ec: Vector2 = _center(exit_cell)
	var unlocked: bool = acorns_got >= 3
	c.draw_circle(ec, cell_px * 0.47,
		Color(accent2(), 0.28 + 0.12 * sin(time_alive * 4.0))
		if unlocked else Color(0.5, 0.42, 0.35, 0.16))
	# earth mound + dark hole + roots
	c.draw_polygon(ellipse_pts(ec + Vector2(0, cell_px * 0.16),
		cell_px * 0.44, cell_px * 0.34),
		PackedColorArray([Color(0.45, 0.32, 0.20)]))
	c.draw_polygon(ellipse_pts(ec + Vector2(0, cell_px * 0.10),
		cell_px * 0.36, cell_px * 0.27),
		PackedColorArray([Color(0.52, 0.38, 0.24)]))
	c.draw_polygon(ellipse_pts(ec + Vector2(0, cell_px * 0.14),
		cell_px * 0.20, cell_px * 0.17),
		PackedColorArray([Color(0.10, 0.07, 0.05)
		if unlocked else Color(0.16, 0.12, 0.09)]))
	for root_i in 3:
		var ra: float = -0.7 + float(root_i) * 0.7
		c.draw_line(ec + Vector2(sin(ra) * cell_px * 0.30,
			-cell_px * 0.10),
			ec + Vector2(sin(ra) * cell_px * 0.46, cell_px * 0.30),
			Color(0.36, 0.25, 0.15), 5.0, true)
	for k2 in 3:
		var sp: Vector2 = ec + Vector2(
			(float(k2) - 1.0) * cell_px * 0.24, -cell_px * 0.34)
		if k2 < acorns_got:
			draw_acorn(c, sp, cell_px * 0.34)
		else:
			c.draw_arc(sp, cell_px * 0.09, 0, TAU, 18,
				Color(1, 1, 1, 0.45), 3.0, true)
	# HOME/SHUT label drawn after the edge mesh below (Patch 8)
	for p2 in acorns.keys():
		draw_acorn(c, _center(p2), cell_px * 0.92)
	# hedge walls: autumn tree-lines along walled edges
	# Patch Pass 5 perf: static edges are one batched mesh
	c.draw_mesh(_edge_mesh, null)
	_cell_label(c, "START", _center(start_cell)
		+ Vector2(0, cell_px * 0.30), 24, Color.WHITE,
		Color(0, 0, 0, 0.72), board, 100.0)
	_cell_label(c, "HOME" if unlocked else "SHUT",
		ec + Vector2(0, cell_px * 0.30 + 15.0), 24,
		Color(0.65, 1.0, 0.68) if unlocked else Color.WHITE,
		Color(0, 0, 0, 0.72), board, 98.0)
	draw_squirrel(c, _pos_px(player_pos), cell_px * 0.92)
	# falling leaves over everything
	for lf_v in leaves_falling:
		var lf: Dictionary = lf_v
		draw_leaf_shape(c, lf["p"], 10.0, float(lf["rot"]), lf["col"])
	# wind telegraph streaks
	if wind_warn > 0.0 or gust_t > 0.0:
		var strength: float = 0.35 if wind_warn > 0.0 else 0.8
		for i in 6:
			var wy: float = origin.y + 40.0 + float(i) * 118.0 \
				+ sin(clock * 5.0 + float(i) * 2.0) * 14.0
			var wx: float = fmod(clock * 420.0 + float(i) * 173.0,
				base_w() + 240.0) - 120.0
			c.draw_line(Vector2(wx, wy), Vector2(wx + 86.0, wy - 8.0),
				Color(1, 1, 1, strength * 0.55), 4.0, true)
			c.draw_arc(Vector2(wx + 96.0, wy - 10.0), 10.0,
				PI * 0.9, PI * 2.1, 12,
				Color(1, 1, 1, strength * 0.55), 4.0, true)
	# status strip: leaf-fall meter is the headline
	var strip_y: float = board.position.y + board.size.y + 12.0
	rrect(c, Rect2(24, strip_y, base_w() - 48, 46), 22,
		Color(0.62, 0.34, 0.14, 0.90) if wind_warn > 0.0
		else Color(0, 0, 0, 0.45))
	var status: String = "Leaves burying your trail…"
	if wind_warn > 0.0:
		status = "Wind rising — gust coming!"
	elif gust_t > 0.0:
		status = "Gust! Leaves lifting!"
	elif msg_t > 0.0 and msg != "":
		status = msg
	dtext(c, status, Vector2(base_w() / 2.0, strip_y + 23), 27, Color.WHITE)
	# trail-buried meter
	var total: int = maxi(trail.size(), 1)
	var buried_frac: float = 0.0
	for k3 in trail.keys():
		buried_frac += float(trail[k3]["cover"])
	buried_frac /= float(total)
	rrect(c, Rect2(24, strip_y + 52, base_w() - 48, 14), 7,
		Color(1, 1, 1, 0.16))
	if buried_frac > 0.01:
		rrect(c, Rect2(24, strip_y + 52,
			(base_w() - 48) * clampf(buried_frac, 0.0, 1.0), 14), 7,
			accent())
	# Patch Pass 8: dark pill (white on the orange fill was CR 2.11)
	rrect(c, Rect2(base_w() / 2.0 - 125, strip_y + 44, 250, 30), 15,
		Color(0, 0, 0, 0.72))
	dtext(c, "trail buried %d%%" % int(round(buried_frac * 100.0)),
		Vector2(base_w() / 2.0, strip_y + 59), 22, Color.WHITE)
	# D-pad
	var pad: Dictionary = _dpad_rects()
	var arrows: Dictionary = {Vector2i(0, -1): "▲", Vector2i(0, 1): "▼",
		Vector2i(-1, 0): "◀", Vector2i(1, 0): "▶"}
	for d in pad.keys():
		var r: Rect2 = pad[d]
		var active: bool = queued_dir == d or (moving and move_dir == d)
		rrect(c, r, 22, accent().darkened(0.08) if active
			else Color(0.20, 0.13, 0.10, 0.92),
			Color(1, 1, 1, 0.55), 2)
		dtext(c, str(arrows[d]), r.get_center(), 34,
			Color(0.28, 0.16, 0.05) if active else Color(1, 1, 1, 0.95))
	c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func selftest_step(_i: int) -> void:
	# Bot BFS-plans to the nearest remaining acorn, then the burrow,
	# walking one queued step at a time like a player.
	if ended:
		return
	var anchor: Vector2i = target_cell if moving else player_cell
	var goal: Vector2i = exit_cell
	var best_len: int = 100000
	for p in acorns.keys():
		var route: Array = _path(anchor, p)
		if route.size() >= 2 and route.size() < best_len:
			best_len = route.size()
			goal = p
	var path: Array = _path(anchor, goal)
	if path.size() < 2:
		return
	var next: Vector2i = path[1]
	var dir: Vector2i = next - anchor
	if moving:
		queued_dir = dir
	else:
		_queue_dir(dir)

# Menu motif (extracted verbatim from core draw_menu_art, "autumnforest" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	center.y += 22
	# forest panel: hedge maze walls, a golden trail fading
	# under leaf piles, squirrel, acorns and the burrow
	var afm_panel := Rect2(center + Vector2(-196, -152),
		Vector2(392, 304))
	rrect(c, afm_panel, 30, Color(0.42, 0.30, 0.19))
	for afm_i in 6:
		if afm_i % 2 == 0:
			c.draw_rect(Rect2(center + Vector2(
				-196.0 + float(afm_i) * 66.0, -152),
				Vector2(66, 304)), Color(0.38, 0.27, 0.17))
	var afm_leaf_cols: Array = [Color(0.92, 0.50, 0.20),
		Color(0.85, 0.32, 0.22), Color(0.95, 0.72, 0.28),
		Color(0.78, 0.45, 0.18)]
	# scattered leaf litter
	for afm_l in 26:
		var afm_hx: float = fmod(float(afm_l * 73), 360.0) - 180.0
		var afm_hy: float = fmod(float(afm_l * 111), 276.0) - 138.0
		var afm_lc: Color = afm_leaf_cols[afm_l % 4]
		afm_lc.a = 0.40
		c.draw_circle(center + Vector2(afm_hx, afm_hy), 6.0,
			afm_lc)
	# hedge maze walls: trunk lines with autumn canopy blobs
	var afm_walls: Array = [
		[Vector2(-196, -84), Vector2(-58, -84)],
		[Vector2(6, -84), Vector2(196, -84)],
		[Vector2(-58, -152), Vector2(-58, -84)],
		[Vector2(-132, -18), Vector2(-58, -18)],
		[Vector2(64, -152), Vector2(64, -18)],
		[Vector2(-196, 52), Vector2(-84, 52)],
		[Vector2(-20, 52), Vector2(118, 52)],
		[Vector2(118, -18), Vector2(118, 52)],
		[Vector2(-84, 52), Vector2(-84, 152)],
		[Vector2(34, 118), Vector2(196, 118)]]
	for afm_w in afm_walls:
		var afm_a: Vector2 = center + afm_w[0]
		var afm_b: Vector2 = center + afm_w[1]
		c.draw_line(afm_a, afm_b, Color(0.30, 0.20, 0.12), 20.0, true)
		c.draw_line(afm_a, afm_b, Color(0.40, 0.28, 0.16), 12.0, true)
		var afm_len: float = afm_a.distance_to(afm_b)
		var afm_n: int = maxi(2, int(afm_len / 34.0))
		for afm_k in afm_n:
			var afm_t: float = (float(afm_k) + 0.5) / float(afm_n)
			var afm_bp: Vector2 = afm_a.lerp(afm_b, afm_t)
			var afm_lc2: Color = afm_leaf_cols[
				(afm_k + int(afm_a.x)) % 4]
			c.draw_circle(afm_bp, 14.0, afm_lc2.darkened(0.18))
			c.draw_circle(afm_bp + Vector2(-4, -4), 9.0, afm_lc2)
	# breadcrumb trail winding to the burrow, fading left to
	# right as leaf piles bury it
	var afm_route: Array = [Vector2(-162, 118),
		Vector2(-118, 84), Vector2(-118, 18),
		Vector2(-52, 18), Vector2(-24, -48),
		Vector2(30, -48), Vector2(30, 18),
		Vector2(88, 18), Vector2(154, 84)]
	for afm_s in range(afm_route.size() - 1):
		var afm_ra: Vector2 = center + afm_route[afm_s]
		var afm_rb: Vector2 = center + afm_route[afm_s + 1]
		for afm_d in 4:
			var afm_dt: float = (float(afm_d) + 0.5) / 4.0
			var afm_glow: float = 1.0 - (float(afm_s)
				+ afm_dt) / float(afm_route.size() - 1) * 0.92
			var afm_pp: Vector2 = afm_ra.lerp(afm_rb, afm_dt)
			c.draw_circle(afm_pp, 13.0,
				Color(1.0, 0.82, 0.40, 0.30 * afm_glow))
			c.draw_circle(afm_pp + Vector2(0, 3), 4.4,
				Color(1.0, 0.88, 0.50, 0.95 * afm_glow))
			c.draw_circle(afm_pp + Vector2(-8, -5), 3.0,
				Color(1.0, 0.88, 0.50, 0.95 * afm_glow))
			c.draw_circle(afm_pp + Vector2(8, -5), 3.0,
				Color(1.0, 0.88, 0.50, 0.95 * afm_glow))
			# leaf pile growing over the older trail
			var afm_pile: int = int((1.0 - afm_glow) * 5.0)
			for afm_p in afm_pile:
				var afm_off := Vector2(
					fmod(float(afm_p * 37 + afm_s * 13), 25.0)
						- 12.0,
					fmod(float(afm_p * 53 + afm_d * 17), 21.0)
						- 10.0)
				c.draw_circle(afm_pp + afm_off, 7.5,
					afm_leaf_cols[(afm_p + afm_s) % 4])
	# falling leaves
	for afm_f in 7:
		var afm_fall: float = fmod(time_alive * 34.0
			+ float(afm_f * 47), 290.0)
		var afm_fp: Vector2 = center + Vector2(
			-160.0 + float(afm_f) * 52.0
				+ sin(time_alive * 2.6 + float(afm_f)) * 12.0,
			-146.0 + afm_fall)
		var afm_fc: Color = afm_leaf_cols[afm_f % 4]
		c.draw_circle(afm_fp, 8.0, afm_fc)
		c.draw_line(afm_fp - Vector2(7, 3),
			afm_fp + Vector2(8, 4), afm_fc.darkened(0.35), 2.0, true)
	# acorns along the route
	for afm_ac in [Vector2(-118, -50), Vector2(30, 84),
			Vector2(-162, -118)]:
		var afm_ap: Vector2 = center + afm_ac \
			+ Vector2(0, sin(time_alive * 3.2 + afm_ac.x) * 3.0)
		c.draw_circle(afm_ap, 17.0, Color(accent2(), 0.25))
		c.draw_circle(afm_ap + Vector2(0, 4), 11.0,
			Color(0.82, 0.58, 0.30))
		var afm_cap := PackedVector2Array()
		for afm_ci in 13:
			var afm_ca: float = PI + float(afm_ci) / 12.0 * PI
			afm_cap.append(afm_ap + Vector2(cos(afm_ca) * 13.0,
				-3.0 + sin(afm_ca) * 9.0))
		afm_cap.append(afm_ap + Vector2(13, -1))
		afm_cap.append(afm_ap + Vector2(-13, -1))
		c.draw_polygon(afm_cap,
			PackedColorArray([Color(0.48, 0.32, 0.18)]))
		c.draw_line(afm_ap + Vector2(0, -11),
			afm_ap + Vector2(4, -17), Color(0.42, 0.28, 0.15),
			4.0, true)
	# squirrel on the fresh end of the trail
	var afm_sq: Vector2 = center + Vector2(-152, 96) \
		+ Vector2(0, sin(time_alive * 5.0) * 2.0)
	var afm_tail := PackedVector2Array()
	for afm_ti in 15:
		var afm_tt: float = float(afm_ti) / 14.0
		var afm_ta: float = lerpf(2.6, -0.7, afm_tt)
		var afm_tr: float = 17.0 + sin(afm_tt * PI) * 11.0
		afm_tail.append(afm_sq + Vector2(-12.0
			+ cos(afm_ta) * afm_tr, 10.0 + sin(afm_ta) * afm_tr))
	c.draw_polyline(afm_tail, Color(0.70, 0.40, 0.22), 17.0, true)
	c.draw_polyline(afm_tail, Color(0.87, 0.52, 0.29), 10.0, true)
	c.draw_circle(afm_sq + Vector2(0, 10), 18.0,
		Color(0.78, 0.45, 0.24))
	c.draw_circle(afm_sq + Vector2(3, 15), 11.0,
		Color(0.97, 0.88, 0.72))
	var afm_head: Vector2 = afm_sq + Vector2(5, -18)
	for afm_ear in [-1.0, 1.0]:
		c.draw_polygon(PackedVector2Array([
			afm_head + Vector2(afm_ear * 9.0 - 5.0, -9),
			afm_head + Vector2(afm_ear * 11.0, -26),
			afm_head + Vector2(afm_ear * 9.0 + 6.0, -10)]),
			PackedColorArray([Color(0.72, 0.41, 0.22)]))
	c.draw_circle(afm_head, 15.0, Color(0.78, 0.45, 0.24))
	c.draw_circle(afm_head + Vector2(10, 4), 8.0,
		Color(0.97, 0.88, 0.72))
	c.draw_circle(afm_head + Vector2(17, 2), 3.2,
		Color(0.16, 0.11, 0.09))
	c.draw_circle(afm_head + Vector2(6, -3), 3.6,
		Color(0.12, 0.09, 0.08))
	# burrow at the buried end of the trail
	var afm_bur: Vector2 = center + Vector2(154, 88)
	c.draw_circle(afm_bur, 40.0, Color(accent2(), 0.22))
	var afm_mound := PackedVector2Array()
	for afm_mi in 21:
		var afm_ma: float = float(afm_mi) / 20.0 * TAU
		afm_mound.append(afm_bur + Vector2(cos(afm_ma) * 38.0,
			12.0 + sin(afm_ma) * 27.0))
	c.draw_polygon(afm_mound,
		PackedColorArray([Color(0.45, 0.32, 0.20)]))
	var afm_hole := PackedVector2Array()
	for afm_hi in 21:
		var afm_ha: float = float(afm_hi) / 20.0 * TAU
		afm_hole.append(afm_bur + Vector2(cos(afm_ha) * 17.0,
			12.0 + sin(afm_ha) * 14.0))
	c.draw_polygon(afm_hole,
		PackedColorArray([Color(0.10, 0.07, 0.05)]))
	for afm_root in 3:
		var afm_ra2: float = -0.7 + float(afm_root) * 0.7
		c.draw_line(afm_bur + Vector2(sin(afm_ra2) * 24.0, -8),
			afm_bur + Vector2(sin(afm_ra2) * 38.0, 24),
			Color(0.36, 0.25, 0.15), 5.0, true)
	rrect(c, Rect2(afm_bur.x - 46, afm_bur.y + 30, 80, 32), 16,
		Color(0, 0, 0, 0.55))
	dtext(c, "HOME", afm_bur + Vector2(-6, 46), 20,
		Color(0.65, 1.0, 0.68))
	rrect(c, afm_panel, 30, Color(0, 0, 0, 0),
		Color(0.36, 0.24, 0.14), 8)
