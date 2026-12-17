# Ice Maze Skater — ice-slide maze. Twist: a swipe sends the skater
# sliding across the ice until an ice block stops her — she cannot stop
# or turn mid-slide. Snow patches are the only mid-rink stopping points:
# land on snow and she halts there, free to choose the next direction.
# Collect every star on the way, then reach the exit arch within the
# move limit (par is the true optimum, found by BFS over slide states,
# so every generated rink is guaranteed solvable). From level 3, thin
# cracked ice appears: cross a crack once and it widens, cross it again
# and she falls through, losing a heart and restarting from the start.
# Distinct from Hedge Maze Escape (#27, regrowing hedges), Cave Crystal
# Maze (#53, lantern darkness) and Market Alley Maze (#79, scheduled
# stalls): here movement itself is the puzzle — momentum, not walls
# changing, decides where you can stop.
extends "res://scripts/core.gd"

const DIRS: Array = [Vector2i(0, -1), Vector2i(1, 0), Vector2i(0, 1),
	Vector2i(-1, 0)]

var cols: int = 8
var rows: int = 11
var blocks: Dictionary = {}      # Vector2i -> true (ice blocks)
var snow: Dictionary = {}        # Vector2i -> true (stopping patches)
var cracks: Dictionary = {}      # Vector2i -> crossings so far (0/1)
var star_cells: Array = []       # ordered Vector2i list
var stars_mask: int = 0          # collected bits over star_cells
var stars_got: int = 0
var start_cell := Vector2i(0, 10)
var exit_cell := Vector2i(7, 0)
var player_cell := Vector2i(0, 10)
var player_pos := Vector2.ZERO   # float cell coords
var slide_path: Array = []       # cells still to enter this slide
var sliding: bool = false
var face_dir := Vector2i(0, -1)
var queued_dir := Vector2i.ZERO
var moves: int = 0
var par: int = 0
var budget: int = 0
var hearts: int = 3
var visited: Dictionary = {}
var visited_snow: Dictionary = {}
var trail: Array = []            # {p: Vector2 cell coords, t: float}
var msg: String = ""
var msg_t: float = 0.0
var bump_t: float = 0.0
var popup_flip: bool = false
var cell_px: float = 64.0
var origin := Vector2.ZERO
var swipe_acc := Vector2.ZERO
var press_pos := Vector2.ZERO

func game_config() -> Dictionary:
	return {
		"title": "Ice Maze Skater",
		"subtitle": "Slide until snow or ice blocks stop you!",
		"howto": "Swipe (or tap a direction) to send the skater sliding across the rink. She cannot stop or turn on bare ice: she slides until an ice block stops her, or she reaches a snow patch — snow is the only place she can halt mid-rink and choose a new direction.\n\nCollect every gold star, then slide to the EXIT arch. Par is the fewest slides the rink can be solved in; finish within the move limit, and match par for a bonus.\n\nFrom level 3, watch for cracked thin ice: cross a crack once and it widens — cross it again and you fall through, lose a heart and restart from the start (stars already collected stay collected). Later rinks are bigger, with more stars and more cracks.",
		"hint": "Swipe to slide — snow stops you!",
		"motif": "icemaze",
		"has_levels": true,
		"bg_top": Color(0.10, 0.28, 0.48), "bg_bot": Color(0.05, 0.14, 0.30),
		"accent": Color(1.0, 0.80, 0.30), "accent2": Color(0.45, 0.85, 1.0),
		"panel": Color(0.06, 0.16, 0.32, 0.94),
	}

func _layout() -> void:
	var top: float = 146.0
	var avail_h: float = H() - top - 356.0
	cell_px = minf((W() - 36.0) / float(cols), avail_h / float(rows))
	origin = Vector2((W() - cell_px * float(cols)) / 2.0, top)

func _board_bottom() -> float:
	return origin.y + cell_px * float(rows) + 12.0

func _center(p: Vector2i) -> Vector2:
	return origin + Vector2((float(p.x) + 0.5) * cell_px,
		(float(p.y) + 0.5) * cell_px)

func _pos_px(p: Vector2) -> Vector2:
	return origin + Vector2((p.x + 0.5) * cell_px, (p.y + 0.5) * cell_px)

func _in_bounds(p: Vector2i) -> bool:
	return p.x >= 0 and p.y >= 0 and p.x < cols and p.y < rows

# Simulate one slide. Returns {dest, path} where path lists every cell
# entered. Stops on snow, on the exit, or before a block / rink edge.
func _slide(from: Vector2i, dir: Vector2i) -> Dictionary:
	var path: Array = []
	var cur: Vector2i = from
	while true:
		var nxt: Vector2i = cur + dir
		if not _in_bounds(nxt) or blocks.has(nxt):
			break
		cur = nxt
		path.append(cur)
		if snow.has(cur) or cur == exit_cell:
			break
	return {"dest": cur, "path": path}

# BFS over (cell, stars-mask) slide states. Returns {dirs, cells} for a
# shortest solution collecting every remaining star then exiting, or
# empty dirs if none. With avoid_falls, slides that would cross an
# already-widened crack are rejected (the bot plans around thin ice).
func _solve(from: Vector2i, mask0: int, avoid_falls: bool) -> Dictionary:
	var full: int = (1 << star_cells.size()) - 1
	var start_key: int = (mask0 * rows + from.y) * cols + from.x
	var prev: Dictionary = {start_key: []}
	var state_of: Dictionary = {start_key: [from, mask0]}
	var queue: Array = [start_key]
	var head: int = 0
	var goal_key: int = -1
	while head < queue.size():
		var key: int = int(queue[head])
		head += 1
		var st: Array = state_of[key]
		var cell: Vector2i = st[0]
		var mask: int = int(st[1])
		if cell == exit_cell and mask == full and key != start_key:
			goal_key = key
			break
		for di in 4:
			var dir: Vector2i = DIRS[di]
			var res: Dictionary = _slide(cell, dir)
			var dest: Vector2i = res["dest"]
			if dest == cell:
				continue
			var nmask: int = mask
			var bad: bool = false
			for p in res["path"]:
				var pc: Vector2i = p
				for si in star_cells.size():
					if star_cells[si] == pc:
						nmask |= (1 << si)
				if avoid_falls and cracks.has(pc) \
						and int(cracks[pc]) >= 1:
					bad = true
			if bad:
				continue
			var nkey: int = (nmask * rows + dest.y) * cols + dest.x
			if prev.has(nkey):
				continue
			prev[nkey] = [key, di, res["path"]]
			state_of[nkey] = [dest, nmask]
			queue.append(nkey)
	if goal_key < 0:
		return {"dirs": [], "cells": []}
	var dirs: Array = []
	var cells: Array = []
	var k: int = goal_key
	while k != start_key:
		var rec: Array = prev[k]
		dirs.push_front(int(rec[1]))
		var path: Array = rec[2]
		for i in range(path.size() - 1, -1, -1):
			cells.push_front(path[i])
		k = int(rec[0])
	return {"dirs": dirs, "cells": cells}

func _rand_cell() -> Vector2i:
	return Vector2i(rng.randi() % cols, rng.randi() % rows)

func reset_game() -> void:
	cols = mini(7 + level, 10)
	rows = mini(10 + level, 13)
	_layout()
	start_cell = Vector2i(0, rows - 1)
	exit_cell = Vector2i(cols - 1, 0)
	var want_stars: int = mini(2 + level, 4)
	var accepted: bool = false
	var solution: Dictionary = {"dirs": [], "cells": []}
	for attempt in 400:
		blocks.clear()
		snow.clear()
		star_cells.clear()
		# ice blocks, never sealing start/exit or their neighbours
		var want_blocks: int = int(float(cols * rows) \
			* minf(0.13 + float(level) * 0.012, 0.22))
		var guard: int = 0
		while blocks.size() < want_blocks and guard < 300:
			guard += 1
			var p: Vector2i = _rand_cell()
			if p == start_cell or p == exit_cell:
				continue
			if absi(p.x - start_cell.x) + absi(p.y - start_cell.y) <= 1:
				continue
			if absi(p.x - exit_cell.x) + absi(p.y - exit_cell.y) <= 1:
				continue
			blocks[p] = true
		# snow patches: the mid-rink stopping points (start sits on snow)
		snow[start_cell] = true
		var want_snow: int = int(float(cols * rows) * 0.13)
		guard = 0
		while snow.size() < want_snow and guard < 300:
			guard += 1
			var p2: Vector2i = _rand_cell()
			if blocks.has(p2) or p2 == exit_cell:
				continue
			snow[p2] = true
		# stars on bare ice, spread out
		guard = 0
		while star_cells.size() < want_stars and guard < 300:
			guard += 1
			var p3: Vector2i = _rand_cell()
			if blocks.has(p3) or snow.has(p3) or p3 == exit_cell:
				continue
			var too_close: bool = false
			for q in star_cells:
				var qc: Vector2i = q
				if absi(qc.x - p3.x) + absi(qc.y - p3.y) < 3:
					too_close = true
			if not too_close:
				star_cells.append(p3)
		if star_cells.size() < want_stars:
			continue
		solution = _solve(start_cell, 0, false)
		var dirs: Array = solution["dirs"]
		if dirs.size() < 5 or dirs.size() > 24:
			continue
		# the optimal route must actually use a snow stop mid-rink
		var cur: Vector2i = start_cell
		var snow_stops: int = 0
		for di in dirs:
			var res: Dictionary = _slide(cur, DIRS[int(di)])
			cur = res["dest"]
			if snow.has(cur) and cur != start_cell:
				snow_stops += 1
		if snow_stops < 1:
			continue
		accepted = true
		break
	if not accepted:
		# Deterministic fallback rink (open ice, stars on the L-route):
		# always solvable in 2 slides. Practically never reached.
		blocks.clear()
		snow.clear()
		snow[start_cell] = true
		snow[Vector2i(cols - 1, rows - 1)] = true
		star_cells = [Vector2i(cols / 2, rows - 1),
			Vector2i(cols - 1, rows / 2), Vector2i(cols - 1, 1)]
		solution = _solve(start_cell, 0, false)
	par = maxi(1, (solution["dirs"] as Array).size())
	budget = par + maxi(6, 10 - level)
	# cracked thin ice from level 3, kept off the optimal route so par
	# stays honestly achievable; shortcuts over cracks are the risk.
	cracks.clear()
	if level >= 3:
		var on_route: Dictionary = {}
		for p in solution["cells"]:
			on_route[p] = true
		var want_cracks: int = mini(level - 1, 6)
		var guard2: int = 0
		while cracks.size() < want_cracks and guard2 < 300:
			guard2 += 1
			var p4: Vector2i = _rand_cell()
			if blocks.has(p4) or snow.has(p4) or p4 == exit_cell \
					or p4 == start_cell or on_route.has(p4):
				continue
			if star_cells.has(p4):
				continue
			cracks[p4] = 0
	player_cell = start_cell
	player_pos = Vector2(start_cell)
	slide_path.clear()
	sliding = false
	face_dir = Vector2i(0, -1)
	queued_dir = Vector2i.ZERO
	stars_mask = 0
	stars_got = 0
	moves = 0
	hearts = 3
	visited = {start_cell: true}
	visited_snow = {start_cell: true}
	trail.clear()
	msg = ""
	msg_t = 0.0
	bump_t = 0.0
	popup_flip = false
	swipe_acc = Vector2.ZERO

func _show_msg(t: String) -> void:
	msg = t
	msg_t = 2.4

func _popup_below(text: String, col: Color) -> void:
	popup_flip = not popup_flip
	var px: float = W() / 2.0 + (150.0 if popup_flip else -150.0)
	var py: float = H() - 202.0 if popup_flip else H() - 140.0
	popup(Vector2(px, py), text, col)

func _try_slide(dir: Vector2i) -> void:
	if dir == Vector2i.ZERO:
		return
	if sliding:
		queued_dir = dir
		return
	var res: Dictionary = _slide(player_cell, dir)
	if (res["dest"] as Vector2i) == player_cell:
		bump_t = 0.22
		face_dir = dir
		sfx("tap", 0.55)
		_show_msg("Blocked — no room to slide!")
		return
	moves += 1
	face_dir = dir
	slide_path = (res["path"] as Array).duplicate()
	sliding = true
	sfx("shoot", 0.7)
	burst(_pos_px(player_pos), Color(0.85, 0.95, 1.0), 8, 140.0)

# Enter a cell mid-slide: stars, cracks, first-visit points.
# Returns false if the slide was interrupted (fall through thin ice).
func _enter_cell(cell: Vector2i) -> bool:
	player_cell = cell
	if not visited.has(cell):
		visited[cell] = true
		add_score(2)
	for si in star_cells.size():
		if star_cells[si] == cell and (stars_mask & (1 << si)) == 0:
			stars_mask |= (1 << si)
			stars_got += 1
			add_score(100)
			_popup_below("★ +100  (%d/%d)" % [stars_got, star_cells.size()],
				Color(1.0, 0.85, 0.35))
			burst(_center(cell), Color(1.0, 0.85, 0.35), 24, 300.0)
			sfx("collect", 1.1 + float(stars_got) * 0.08)
			buzz(25)
			if stars_got >= star_cells.size():
				_show_msg("All stars — slide to the EXIT!")
	if cracks.has(cell):
		if int(cracks[cell]) >= 1:
			_fall_through(cell)
			return false
		cracks[cell] = 1
		sfx("hit", 0.7)
		_show_msg("The crack widened — don't cross again!")
		burst(_center(cell), Color(0.55, 0.80, 1.0), 12, 180.0)
	return true

func _fall_through(cell: Vector2i) -> void:
	hearts -= 1
	sliding = false
	slide_path.clear()
	queued_dir = Vector2i.ZERO
	do_shake(10.0)
	buzz(90)
	sfx("fail", 0.85)
	burst(_center(cell), Color(0.45, 0.75, 1.0), 30, 320.0)
	burst(_center(cell), Color(1, 1, 1), 16, 220.0)
	_popup_below("Through the ice! ♥%d" % maxi(hearts, 0),
		Color(1.0, 0.55, 0.45))
	if hearts <= 0:
		game_over(false, "The ice gave way. Stars %d/%d in %d slides." % [
			stars_got, star_cells.size(), moves])
		return
	player_cell = start_cell
	player_pos = Vector2(start_cell)
	face_dir = Vector2i(0, -1)
	_show_msg("Back to the start — hearts left: %d" % hearts)
	if moves > budget:
		game_over(false, "Out of slides. Stars %d/%d, par was %d." % [
			stars_got, star_cells.size(), par])

func _stop_slide() -> void:
	sliding = false
	var here: Vector2 = _pos_px(player_pos)
	if snow.has(player_cell):
		burst(here, Color(1, 1, 1), 16, 170.0)
		sfx("bounce", 0.65)
		if not visited_snow.has(player_cell):
			visited_snow[player_cell] = true
			add_score(10)
			_popup_below("Snow stop +10", Color(0.85, 0.95, 1.0))
	else:
		burst(here, Color(0.75, 0.90, 1.0), 10, 200.0)
		sfx("bounce", 0.9)
		buzz(18)
	if player_cell == exit_cell:
		if stars_got >= star_cells.size():
			var bonus: int = 250 + maxi(0, budget - moves) * 20 \
				+ hearts * 50
			if moves <= par:
				bonus += 200
			elif moves <= par + 2:
				bonus += 50
			add_score(bonus)
			_popup_below("Finish bonus +%d" % bonus, accent())
			burst(_center(exit_cell), accent(), 36, 380.0)
			burst(_center(exit_cell), accent2(), 22, 280.0)
			var verdict: String = "Exactly par!" if moves == par else "Solved!"
			game_over(true, "%s %d slides (par %d), bonus +%d." % [
				verdict, moves, par, bonus])
			return
		_show_msg("Exit locked — %d star(s) still out there!" % [
			star_cells.size() - stars_got])
	if moves > budget:
		game_over(false, "Out of slides (%d). Stars %d/%d, par was %d." % [
			budget, stars_got, star_cells.size(), par])
		return
	if queued_dir != Vector2i.ZERO:
		var q: Vector2i = queued_dir
		queued_dir = Vector2i.ZERO
		_try_slide(q)

func tick_game(delta: float) -> void:
	msg_t = maxf(0.0, msg_t - delta)
	bump_t = maxf(0.0, bump_t - delta)
	var i: int = trail.size() - 1
	while i >= 0:
		trail[i]["t"] = float(trail[i]["t"]) + delta
		if float(trail[i]["t"]) > 0.9:
			trail.remove_at(i)
		i -= 1
	if not sliding:
		return
	trail.append({"p": player_pos, "t": 0.0})
	if trail.size() > 60:
		trail.pop_front()
	var speed: float = 10.5  # cells per second
	var step: float = speed * delta
	while step > 0.0 and sliding and not slide_path.is_empty():
		var target: Vector2i = slide_path[0]
		var dest := Vector2(target)
		var d: Vector2 = dest - player_pos
		var dist: float = d.length()
		if dist <= step:
			player_pos = dest
			step -= dist
			slide_path.pop_front()
			if not _enter_cell(target):
				return
			if slide_path.is_empty():
				_stop_slide()
		else:
			player_pos += d.normalized() * step
			step = 0.0

func press(pos: Vector2) -> void:
	_layout()
	press_pos = pos
	swipe_acc = Vector2.ZERO

func drag(_pos: Vector2, rel: Vector2) -> void:
	swipe_acc += rel
	if swipe_acc.length() < 36.0:
		return
	if absf(swipe_acc.x) > absf(swipe_acc.y):
		_try_slide(Vector2i(1 if swipe_acc.x > 0.0 else -1, 0))
	else:
		_try_slide(Vector2i(0, 1 if swipe_acc.y > 0.0 else -1))
	swipe_acc = Vector2.ZERO

func release(pos: Vector2) -> void:
	# a tap (not a swipe) slides toward the tapped side of the skater
	if pos.distance_to(press_pos) > 36.0:
		return
	var rel: Vector2 = pos - _pos_px(player_pos)
	if rel.length() < 34.0:
		return
	if absf(rel.x) > absf(rel.y):
		_try_slide(Vector2i(1 if rel.x > 0.0 else -1, 0))
	else:
		_try_slide(Vector2i(0, 1 if rel.y > 0.0 else -1))

func hud_text() -> String:
	var hearts_s: String = ""
	for k in 3:
		hearts_s += "♥" if k < hearts else "♡"
	return "Lv%d ★%d/%d %s" % [level, stars_got, star_cells.size(), hearts_s]

# ---------------------------------------------------------------- drawing
func _hash2(x: int, y: int, k: int) -> float:
	var v: int = (x * 374761393 + y * 668265263 + k * 1442695041) \
		& 0x7fffffff
	return float(v % 1000) / 1000.0

func _draw_snow_patch(c: Control, center: Vector2, s: float,
		seed_xy: Vector2i) -> void:
	for k in 5:
		var a: float = _hash2(seed_xy.x, seed_xy.y, k + 3) * TAU
		var off := Vector2(cos(a), sin(a)) * s * 0.20
		c.draw_circle(center + off, s * (0.30 - float(k) * 0.02),
			Color(0.96, 0.99, 1.0))
	c.draw_circle(center, s * 0.34, Color(1, 1, 1))
	for k in 3:
		var sp: Vector2 = center + Vector2(
			(_hash2(seed_xy.x, seed_xy.y, k + 20) - 0.5) * s * 0.6,
			(_hash2(seed_xy.x, seed_xy.y, k + 30) - 0.5) * s * 0.6)
		var tw: float = 0.55 + 0.45 * sin(time_alive * 3.0 + float(k) * 2.1
			+ float(seed_xy.x + seed_xy.y))
		c.draw_circle(sp, 3.2, Color(0.65, 0.88, 1.0, tw))

func _draw_block(c: Control, center: Vector2, s: float,
		seed_xy: Vector2i) -> void:
	var rect := Rect2(center - Vector2(s * 0.46, s * 0.46),
		Vector2(s * 0.92, s * 0.92))
	c.draw_circle(center + Vector2(0, s * 0.44), s * 0.40,
		Color(0.10, 0.30, 0.55, 0.35))
	rrect(c, rect, int(s * 0.16), Color(0.30, 0.62, 0.92),
		Color(0.14, 0.38, 0.70), 3)
	rrect(c, Rect2(rect.position + Vector2(4, 4),
		Vector2(rect.size.x - 8, rect.size.y * 0.42)), int(s * 0.13),
		Color(0.55, 0.82, 1.0))
	# facet lines
	for k in 3:
		var fx: float = center.x + (float(k) - 1.0) * s * 0.26 \
			+ (_hash2(seed_xy.x, seed_xy.y, k) - 0.5) * s * 0.08
		c.draw_line(Vector2(fx, center.y - s * 0.34),
			Vector2(fx + s * 0.14, center.y + s * 0.36),
			Color(1, 1, 1, 0.40), 3.0, true)
	# snow cap
	for k in 4:
		var cx2: float = center.x + (float(k) - 1.5) * s * 0.22
		c.draw_circle(Vector2(cx2, center.y - s * 0.44), s * 0.15,
			Color(0.97, 0.99, 1.0))

func _draw_crack(c: Control, center: Vector2, s: float, widened: bool,
		seed_xy: Vector2i) -> void:
	var col: Color = Color(0.08, 0.28, 0.52) if widened \
		else Color(0.30, 0.58, 0.85, 0.85)
	var wdt: float = 5.0 if widened else 3.0
	for arm in 5:
		var a: float = float(arm) * TAU / 5.0 \
			+ _hash2(seed_xy.x, seed_xy.y, arm) * 0.7
		var pts := PackedVector2Array()
		var p: Vector2 = center
		pts.append(p)
		for seg in 3:
			var aa: float = a + (_hash2(seed_xy.x, seed_xy.y,
				arm * 3 + seg) - 0.5) * 0.9
			p += Vector2(cos(aa), sin(aa)) * s * 0.16
			pts.append(p)
		c.draw_polyline(pts, col, wdt, true)
	if widened:
		c.draw_circle(center, s * 0.13, Color(0.05, 0.22, 0.45))
		c.draw_arc(center, s * 0.20, 0, TAU, 24,
			Color(0.85, 0.95, 1.0, 0.8), 3.0, true)

func _draw_skater(c: Control, center: Vector2, s: float) -> void:
	var lean := Vector2(face_dir) * s * 0.10
	var bob: float = sin(time_alive * (13.0 if sliding else 3.0)) \
		* (2.0 if sliding else 1.2)
	var p: Vector2 = center + lean + Vector2(0, bob)
	if bump_t > 0.0:
		p += Vector2(face_dir) * bump_t * 16.0
	var flip: float = -1.0 if face_dir.x < 0 else 1.0
	# shadow + skate trails
	c.draw_circle(center + Vector2(0, s * 0.46), s * 0.34,
		Color(0.10, 0.30, 0.55, 0.30))
	# legs + skates
	var stride: float = sin(time_alive * 13.0) * s * 0.10 if sliding else 0.0
	for sx in [-1.0, 1.0]:
		var foot: Vector2 = p + Vector2(sx * s * 0.16 + stride * sx,
			s * 0.44)
		c.draw_line(p + Vector2(sx * s * 0.10, s * 0.16), foot,
			Color(0.20, 0.24, 0.48), s * 0.13, true)
		c.draw_line(foot + Vector2(-s * 0.14, s * 0.05),
			foot + Vector2(s * 0.16, s * 0.05), Color(0.85, 0.90, 0.96), 4.0, true)
		c.draw_circle(foot + Vector2(0, -s * 0.02), s * 0.09,
			Color(0.92, 0.94, 0.98))
	# scarf streaming behind
	var back := Vector2(-flip, 0.25)
	if face_dir.y != 0:
		back = Vector2(0.3, -float(face_dir.y))
	for k in 4:
		var t: float = float(k) / 3.0
		var sp: Vector2 = p + Vector2(0, -s * 0.30) \
			+ back * (s * 0.22 + t * s * 0.42) \
			+ Vector2(0, sin(time_alive * 9.0 - t * 4.0) * s * 0.06)
		c.draw_circle(sp, s * (0.13 - t * 0.045), Color(0.92, 0.32, 0.36))
	# coat
	c.draw_polygon(PackedVector2Array([
		p + Vector2(-s * 0.30, s * 0.22), p + Vector2(s * 0.30, s * 0.22),
		p + Vector2(s * 0.22, -s * 0.28), p + Vector2(-s * 0.22, -s * 0.28)]),
		PackedColorArray([Color(0.85, 0.30, 0.42)]))
	rrect(c, Rect2(p + Vector2(-s * 0.30, s * 0.10),
		Vector2(s * 0.60, s * 0.13)), int(s * 0.06), Color(1, 1, 1, 0.9))
	c.draw_circle(p + Vector2(0, -s * 0.12), s * 0.055,
		Color(1.0, 0.85, 0.40))
	# arms + mittens
	var swing: float = sin(time_alive * 13.0) * s * 0.08 if sliding else 0.0
	for sx in [-1.0, 1.0]:
		var hand: Vector2 = p + Vector2(sx * s * 0.42,
			-s * 0.02 + swing * sx)
		c.draw_line(p + Vector2(sx * s * 0.20, -s * 0.20), hand,
			Color(0.85, 0.30, 0.42), s * 0.13, true)
		c.draw_circle(hand, s * 0.11, Color(0.30, 0.62, 0.92))
	# head + bobble hat
	c.draw_circle(p + Vector2(0, -s * 0.48), s * 0.25,
		Color(0.98, 0.80, 0.64))
	var look := Vector2(face_dir) * s * 0.045
	for sx in [-1.0, 1.0]:
		c.draw_circle(p + Vector2(sx * s * 0.09, -s * 0.50) + look, 3.4,
			Color(0.14, 0.12, 0.16))
	c.draw_arc(p + Vector2(0, -s * 0.40) + look, s * 0.09, 0.15 * PI,
		0.85 * PI, 12, Color(0.55, 0.30, 0.24), 3.0, true)
	c.draw_arc(p + Vector2(0, -s * 0.56), s * 0.26, PI, TAU, 24,
		Color(0.30, 0.62, 0.92), s * 0.20, true)
	rrect(c, Rect2(p + Vector2(-s * 0.28, -s * 0.62),
		Vector2(s * 0.56, s * 0.12)), int(s * 0.06), Color(1, 1, 1))
	c.draw_circle(p + Vector2(0, -s * 0.84), s * 0.11, Color(1, 1, 1))

func draw_game(c: Control) -> void:
	_layout()
	# legend strip under the HUD
	var legend := Rect2(24, 88, W() - 48.0, 46)
	rrect(c, legend, 22, Color(0.04, 0.12, 0.26, 0.92),
		Color(1, 1, 1, 0.30), 2)
	_draw_snow_patch(c, Vector2(58, 111), 38.0, Vector2i(3, 3))
	dtext(c, "snow = stop", Vector2(158, 111), 23, Color(1, 1, 1, 0.95))
	c.draw_polygon(star_points(Vector2(262, 111), 16, 8),
		PackedColorArray([accent()]))
	dtext(c, "collect all", Vector2(348, 111), 23, Color(1, 1, 1, 0.95))
	if level >= 3:
		_draw_crack(c, Vector2(462, 111), 42.0, true, Vector2i(5, 5))
		dtext(c, "crack x2 = fall", Vector2(584, 111), 23,
			Color(1.0, 0.72, 0.60))
	else:
		dtext(c, "then EXIT →", Vector2(566, 111), 23, accent2())
	# rink: snow bank frame + chequered ice
	var board := Rect2(origin - Vector2(14, 14),
		Vector2(cell_px * float(cols) + 28.0,
			cell_px * float(rows) + 28.0))
	rrect(c, board.grow(7.0), 30, Color(0.88, 0.94, 1.0),
		Color(1, 1, 1, 0.5), 2)
	rrect(c, board, 24, Color(0.55, 0.80, 0.98))
	for y in rows:
		for x in cols:
			var rect := Rect2(origin + Vector2(float(x) * cell_px,
				float(y) * cell_px), Vector2(cell_px, cell_px))
			var ice: Color = Color(0.72, 0.89, 1.0) if (x + y) % 2 == 0 \
				else Color(0.64, 0.84, 0.99)
			if visited.has(Vector2i(x, y)):
				ice = ice.lightened(0.05)
			c.draw_rect(rect, ice)
			# skate scratches
			var h1: float = _hash2(x, y, 40)
			var sp: Vector2 = rect.position \
				+ Vector2(h1, _hash2(x, y, 50)) * cell_px
			c.draw_line(sp, sp + Vector2(cell_px * 0.34,
				(h1 - 0.5) * cell_px * 0.3),
				Color(1, 1, 1, 0.45), 2.5, true)
	for p in snow.keys():
		_draw_snow_patch(c, _center(p), cell_px * 0.96, p)
	for p in cracks.keys():
		_draw_crack(c, _center(p), cell_px * 0.96,
			int(cracks[p]) >= 1, p)
	# start label
	rrect(c, Rect2(_center(start_cell) + Vector2(-cell_px * 0.42,
		cell_px * 0.24), Vector2(cell_px * 0.84, 20)), 9,
		Color(0.05, 0.18, 0.36, 0.65))
	dtext(c, "START", _center(start_cell) + Vector2(0, cell_px * 0.24 + 10),
		15, Color(1, 1, 1, 0.95))
	# exit arch
	var ec: Vector2 = _center(exit_cell)
	var unlocked: bool = stars_got >= star_cells.size()
	var glow: Color = Color(0.35, 0.95, 0.55) if unlocked \
		else Color(1.0, 0.72, 0.30)
	c.draw_circle(ec, cell_px * 0.48,
		Color(glow, 0.32 + 0.14 * sin(time_alive * 4.0)) if unlocked
		else Color(glow, 0.18))
	for sx in [-1.0, 1.0]:
		rrect(c, Rect2(ec + Vector2(sx * cell_px * 0.34 - 6.0,
			-cell_px * 0.44), Vector2(12, cell_px * 0.88)), 5,
			Color(0.16, 0.42, 0.72), Color(0.08, 0.26, 0.50), 2)
	c.draw_arc(ec + Vector2(0, -cell_px * 0.10), cell_px * 0.36, PI, TAU,
		24, glow, 8.0, true)
	# flag on the arch
	var fp: Vector2 = ec + Vector2(0, -cell_px * 0.46)
	c.draw_line(fp, fp + Vector2(0, -cell_px * 0.30),
		Color(0.45, 0.32, 0.20), 4.0, true)
	c.draw_polygon(PackedVector2Array([fp + Vector2(0, -cell_px * 0.30),
		fp + Vector2(cell_px * 0.34,
			-cell_px * 0.22 + sin(time_alive * 7.0) * 3.0),
		fp + Vector2(0, -cell_px * 0.13)]),
		PackedColorArray([Color(0.92, 0.32, 0.36)]))
	if unlocked:
		c.draw_polygon(star_points(ec + Vector2(0, -cell_px * 0.04),
			cell_px * 0.20, cell_px * 0.09),
			PackedColorArray([Color(1.0, 0.92, 0.55)]))
	else:
		dtext(c, "★%d" % (star_cells.size() - stars_got),
			ec + Vector2(0, -cell_px * 0.04), 26, Color(1, 1, 1, 0.97))
	rrect(c, Rect2(ec + Vector2(-cell_px * 0.42, cell_px * 0.22),
		Vector2(cell_px * 0.84, 22)), 10, Color(0.05, 0.18, 0.36, 0.65))
	dtext(c, "EXIT", ec + Vector2(0, cell_px * 0.22 + 11), 19, glow)
	for p in blocks.keys():
		_draw_block(c, _center(p), cell_px * 0.98, p)
	# stars still out on the ice
	for si in star_cells.size():
		if (stars_mask & (1 << si)) != 0:
			continue
		var sc: Vector2 = _center(star_cells[si]) \
			+ Vector2(0, sin(time_alive * 3.4 + float(si) * 1.7) * 3.0)
		c.draw_circle(sc, cell_px * 0.34,
			Color(1.0, 0.85, 0.35, 0.28 + 0.10 * sin(time_alive * 4.0)))
		c.draw_polygon(star_points(sc, cell_px * 0.27, cell_px * 0.13),
			PackedColorArray([Color(1.0, 0.82, 0.30)]))
		c.draw_polygon(star_points(sc + Vector2(-3, -3), cell_px * 0.13,
			cell_px * 0.06), PackedColorArray([Color(1.0, 0.94, 0.62)]))
	# skate trail
	for t in trail:
		var a: float = 1.0 - float(t["t"]) / 0.9
		c.draw_circle(_pos_px(t["p"]), 5.0, Color(1, 1, 1, a * 0.55))
	# direction chevrons while stopped: white = snow stop, blue = block
	if not sliding:
		for di in 4:
			var dir: Vector2i = DIRS[di]
			var res: Dictionary = _slide(player_cell, dir)
			var dest: Vector2i = res["dest"]
			if dest == player_cell:
				continue
			var pulse: float = 0.65 + 0.35 * sin(time_alive * 5.0)
			var chev_col: Color = Color(1, 1, 1, pulse) \
				if snow.has(dest) or dest == exit_cell \
				else Color(0.25, 0.55, 0.95, pulse)
			var base: Vector2 = _pos_px(player_pos) \
				+ Vector2(dir) * cell_px * 0.62
			var side := Vector2(-dir.y, dir.x)
			c.draw_polyline(PackedVector2Array([
				base - Vector2(dir) * 8.0 + side * 13.0,
				base + Vector2(dir) * 10.0,
				base - Vector2(dir) * 8.0 - side * 13.0]), chev_col, 7.0, true)
	_draw_skater(c, _pos_px(player_pos), cell_px * 0.94)
	# --- status strip below the rink ---
	var strip_y: float = _board_bottom() + 16.0
	var bar := Rect2(W() / 2.0 - 260.0, strip_y, 520.0, 32.0)
	rrect(c, bar, 16, Color(0.04, 0.12, 0.26, 0.92),
		Color(1, 1, 1, 0.35), 2)
	var frac: float = clampf(float(moves) / float(maxi(budget, 1)),
		0.0, 1.0)
	if frac > 0.02:
		rrect(c, Rect2(bar.position + Vector2(3, 3),
			Vector2((bar.size.x - 6.0) * frac, bar.size.y - 6.0)), 13,
			Color(0.22, 0.58, 0.95) if moves <= par
			else (Color(1.0, 0.80, 0.30) if moves <= budget - 2
				else Color(1.0, 0.45, 0.35)))
	# par tick on the bar
	var par_x: float = bar.position.x + 3.0 \
		+ (bar.size.x - 6.0) * float(par) / float(maxi(budget, 1))
	c.draw_line(Vector2(par_x, bar.position.y - 4.0),
		Vector2(par_x, bar.position.y + bar.size.y + 4.0),
		Color(1.0, 0.85, 0.35), 4.0, true)
	dtext(c, "Slides %d · Par %d · Limit %d" % [moves, par, budget],
		bar.get_center(), 25, Color(1, 1, 1, 0.97))
	# stars + hearts row
	var row_y: float = strip_y + 62.0
	for si in star_cells.size():
		var sx2: float = W() / 2.0 - 250.0 + float(si) * 46.0
		var got: bool = (stars_mask & (1 << si)) != 0
		c.draw_polygon(star_points(Vector2(sx2, row_y), 19, 9),
			PackedColorArray([accent() if got
				else Color(0.45, 0.60, 0.80)]))
	for k in 3:
		var hx: float = W() / 2.0 + 250.0 - float(k) * 46.0
		c.draw_polygon(heart_points(Vector2(hx, row_y), 21.0),
			PackedColorArray([Color(0.96, 0.40, 0.48) if k < hearts
				else Color(0.40, 0.50, 0.68)]))
	dtext(c, "Lv %d" % level, Vector2(W() / 2.0, row_y), 26,
		Color(1, 1, 1, 0.9))
	if msg_t > 0.0 and msg != "":
		rrect(c, Rect2(W() / 2.0 - 280.0, strip_y + 92.0, 560.0, 48.0),
			22, Color(0, 0, 0, 0.50))
		dtext(c, msg, Vector2(W() / 2.0, strip_y + 116.0), 25, accent())

func draw_menu_art(c: Control) -> void:
	var center := Vector2(W() * 0.5, H() * 0.365)
	c.draw_circle(center, 118.0, Color(accent(), 0.16))
	c.draw_circle(center, 92.0, Color(accent2(), 0.20))
	c.draw_arc(center, 118.0, 0, TAU, 48, Color(1, 1, 1, 0.35), 3.0, true)
	# mini rink: ice, snow patch, blocks, skater, star, exit flag
	rrect(c, Rect2(center + Vector2(-172, 34), Vector2(344, 96)), 26,
		Color(0.70, 0.88, 1.0), Color(1, 1, 1, 0.7), 3)
	for k in 4:
		var sx: float = center.x - 140.0 + float(k) * 72.0
		c.draw_line(Vector2(sx, center.y + 104.0),
			Vector2(sx + 44.0, center.y + 92.0),
			Color(1, 1, 1, 0.55), 3.0, true)
	_draw_snow_patch(c, center + Vector2(-118, 82), 74.0, Vector2i(1, 1))
	_draw_block(c, center + Vector2(128, 66), 84.0, Vector2i(2, 2))
	_draw_block(c, center + Vector2(-148, -34), 70.0, Vector2i(4, 1))
	_draw_crack(c, center + Vector2(96, -58), 76.0, true, Vector2i(6, 3))
	face_dir = Vector2i(1, 0)
	sliding = true
	_draw_skater(c, center + Vector2(-6, 30), 104.0)
	sliding = false
	c.draw_polygon(star_points(center + Vector2(58, -96), 24, 11),
		PackedColorArray([accent()]))
	c.draw_polygon(star_points(center + Vector2(-72, -104), 18, 8),
		PackedColorArray([accent2()]))

func selftest_step(_i: int) -> void:
	# Bot: BFS over slide states (stars mask included), planning around
	# widened cracks; falls back to any solution if thin ice seals it.
	if sliding:
		return
	var sol: Dictionary = _solve(player_cell, stars_mask, true)
	var dirs: Array = sol["dirs"]
	if dirs.is_empty():
		sol = _solve(player_cell, stars_mask, false)
		dirs = sol["dirs"]
	if dirs.is_empty():
		# no route (should not happen): take any slide that moves
		for di in 4:
			var res: Dictionary = _slide(player_cell, DIRS[di])
			if (res["dest"] as Vector2i) != player_cell:
				_try_slide(DIRS[di])
				return
		return
	_try_slide(DIRS[int(dirs[0])])
