# Ice Rink Slider — sliding blocks that glide like ice on a rink.
# Coloured ice blocks sit on a marked rink scattered with cones.
# Tap a block to select it, then tap a direction (or swipe): the
# block does not move one cell, it glides in a straight line until
# a cone, another block or the boards stop it. Each block must come
# to rest on the goal ring of its own colour, all at the same time.
# Rinks are scrambled from the solved position using only glides
# whose reverse glide returns exactly, then verified with a
# breadth-first search, so a solution always exists and par is the
# true shortest number of glides. Hint runs the same search from
# wherever you are — and honestly reports when no route remains.
extends "res://scripts/core.gd"

const DIR_V: Array = [Vector2i(0, -1), Vector2i(1, 0),
	Vector2i(0, 1), Vector2i(-1, 0)]
const DIR_OPP: Array = [2, 3, 0, 1]
const BLOCK_NAMES: Array[String] = ["Ruby", "Amber", "Jade", "Sapphire"]

var cols: int = 5
var rows: int = 6
var block_count: int = 3
var obstacles: Dictionary = {}   # cell index -> true (cones)
var goals: Array = []            # per block: goal cell index
var blocks: Array = []           # per block: current cell index
var moves: int = 0
var move_limit: int = 24
var par: int = 8
var history: Array = []          # {positions, block}
var anim: Dictionary = {}
var selected: int = -1
var hints_left: int = 3
var hint_block: int = -1
var hint_dir: int = -1
var hint_timer: float = 0.0
var paid_goals: Dictionary = {}
var seed_offset: int = 0
var initial_solution: Array = [] # BFS moves from the start position
var bot_moves: Array = []
var press_pos := Vector2.ZERO
var press_block: int = -1
var swipe_done: bool = false
var cell: float = 100.0
var origin := Vector2.ZERO
var undo_rect := Rect2()
var hint_rect := Rect2()
var new_rect := Rect2()

func game_config() -> Dictionary:
	return {
		"title": "Ice Rink Slider",
		"subtitle": "Glide blocks onto their rings.",
		"howto": "Tap a coloured ice block to select it, then tap in the direction you want it to go — or swipe. The block does not move one cell: it glides in a straight line until a cone, another block or the boards stop it.\n\nBring every block to rest on the goal ring of its own colour, all at the same time. A block can only stop where something blocks its path, so use cones and other blocks as brakes.\n\nEvery rink is guaranteed solvable, and par is the shortest possible number of glides. Undo is free, Hint searches for the next glide from where you are, and finishing at par earns a bonus. Mind your glide limit!",
		"hint": "Tap a block, then a direction",
		"motif": "icerink",
		"has_levels": true,
		"bg_top": Color(0.07, 0.16, 0.32), "bg_bot": Color(0.05, 0.28, 0.42),
		"accent": Color(1.0, 0.72, 0.30), "accent2": Color(0.40, 0.85, 1.0),
		"panel": Color(0.06, 0.13, 0.26, 0.94),
	}

func _block_color(b: int) -> Color:
	match b:
		0:
			return Color(0.92, 0.25, 0.32)
		1:
			return Color(0.98, 0.62, 0.15)
		2:
			return Color(0.15, 0.72, 0.45)
		_:
			return Color(0.20, 0.50, 0.95)

func _layout() -> void:
	cell = minf(612.0 / float(cols), 620.0 / float(rows))
	origin = Vector2((base_w() - cell * float(cols)) / 2.0, 222.0)
	var by: float = origin.y + cell * float(rows) + 32.0
	undo_rect = Rect2(36.0, by, 196.0, 86.0)
	hint_rect = Rect2(base_w() / 2.0 - 98.0, by, 196.0, 86.0)
	new_rect = Rect2(base_w() - 232.0, by, 196.0, 86.0)

func _board_bottom() -> float:
	return origin.y + cell * float(rows)

func _popup_y() -> float:
	return _board_bottom() + 164.0

func _pos_of(i: int) -> Vector2i:
	return Vector2i(i % cols, int(i / cols))

func _idx(p: Vector2i) -> int:
	return p.y * cols + p.x

func _center(i: int) -> Vector2:
	var p: Vector2i = _pos_of(i)
	return origin + Vector2((float(p.x) + 0.5) * cell,
		(float(p.y) + 0.5) * cell)

func _cell_rect(i: int) -> Rect2:
	var p: Vector2i = _pos_of(i)
	return Rect2(origin + Vector2(float(p.x) * cell, float(p.y) * cell),
		Vector2(cell, cell))

# Where a block ends up gliding in direction dir from positions:
# straight until the next cell is boards, a cone or another block.
func _glide_dest(positions: Array, block: int, dir: int,
		obs: Dictionary) -> int:
	var cur: Vector2i = _pos_of(int(positions[block]))
	var step: Vector2i = DIR_V[dir]
	while true:
		var nxt: Vector2i = cur + step
		if nxt.x < 0 or nxt.y < 0 or nxt.x >= cols or nxt.y >= rows:
			break
		var ni: int = _idx(nxt)
		if obs.has(ni):
			break
		var blocked: bool = false
		for b in positions.size():
			if b != block and int(positions[b]) == ni:
				blocked = true
				break
		if blocked:
			break
		cur = nxt
	return _idx(cur)

func _encode(positions: Array) -> int:
	var key: int = 0
	for b in positions.size():
		key |= int(positions[b]) << (6 * b)
	return key

var bfs_capped: bool = false

# Breadth-first search from start to the goal rings. Returns the
# shortest list of [block, dir] glides, or [] if none is found
# within the depth / expansion caps (bfs_capped says which).
# Glide rays are precomputed per cell/direction and occupancy is a
# bitmask, which keeps the inner loop cheap on 4-block rinks.
func _bfs(start: Array, goal_cells: Array, obs: Dictionary,
		depth_cap: int, expand_cap: int) -> Array:
	bfs_capped = false
	var goal_key: int = _encode(goal_cells)
	var start_key: int = _encode(start)
	if start_key == goal_key:
		return []
	var rays: Array = []
	for i in cols * rows:
		var p: Vector2i = _pos_of(i)
		for dir in 4:
			var ray: Array = []
			var cur: Vector2i = p
			while true:
				var nxt: Vector2i = cur + (DIR_V[dir] as Vector2i)
				if nxt.x < 0 or nxt.y < 0 or nxt.x >= cols \
						or nxt.y >= rows or obs.has(_idx(nxt)):
					break
				cur = nxt
				ray.append(_idx(cur))
			rays.append(ray)
	var parent: Dictionary = {start_key: -1}
	var queue: Array = [start_key]
	var depths: Array = [0]
	var head: int = 0
	var expanded: int = 0
	var n: int = start.size()
	while head < queue.size():
		var key: int = int(queue[head])
		var depth: int = int(depths[head])
		head += 1
		if depth >= depth_cap:
			bfs_capped = true
			continue
		expanded += 1
		if expanded > expand_cap:
			bfs_capped = true
			return []
		var positions: Array = []
		var occ: int = 0
		for b in n:
			var pb: int = (key >> (6 * b)) & 63
			positions.append(pb)
			occ |= 1 << pb
		for b in n:
			var pos_b: int = int(positions[b])
			var others: int = occ ^ (1 << pos_b)
			for dir in 4:
				var dest: int = pos_b
				for rc_v in rays[pos_b * 4 + dir]:
					var rc: int = int(rc_v)
					if (others >> rc) & 1:
						break
					dest = rc
				if dest == pos_b:
					continue
				var nkey: int = key & ~(63 << (6 * b)) | (dest << (6 * b))
				if parent.has(nkey):
					continue
				parent[nkey] = (key << 5) | (b * 4 + dir)
				if nkey == goal_key:
					var sol: Array = []
					var cur_key: int = nkey
					while int(parent[cur_key]) >= 0:
						var packed: int = int(parent[cur_key])
						var mv: int = packed & 31
						sol.append([int(mv / 4), mv % 4])
						cur_key = packed >> 5
					sol.reverse()
					return sol
				queue.append(nkey)
				depths.append(depth + 1)
	return []

func reset_game() -> void:
	if level <= 2:
		cols = 5; rows = 6; block_count = 3
	elif level <= 3:
		cols = 6; rows = 6; block_count = 3
	elif level <= 5:
		cols = 6; rows = 6; block_count = 4
	else:
		cols = 6; rows = 7; block_count = 4
	_layout()
	var cone_count: int = 5 + mini(level, 4)
	var scramble_depth: int = 9 + mini(level, 4)
	var min_par: int = 6 + mini(level, 3)
	var best: Dictionary = {}
	var best_par: int = -1
	var gen_round: int = 0
	while best.is_empty() and gen_round < 8:
		if gen_round > 0:
			seed_offset += 977  # fresh seeds; never crash on empty best
		gen_round += 1
		for attempt in 40:
			var cand: Dictionary = _make_rink(attempt, cone_count,
				scramble_depth)
			if cand.is_empty():
				continue
			var sol: Array = _bfs(cand["blocks"], cand["goals"],
				cand["obstacles"], scramble_depth, 120000)
			if sol.is_empty():
				continue
			cand["solution"] = sol
			if sol.size() > best_par:
				best_par = sol.size()
				best = cand
			if sol.size() >= min_par:
				best = cand
				break
			if attempt >= 11 and best_par >= min_par - 1:
				break
	if best.is_empty():
		# Patch 14: never crash on an empty generation round;
		# fresh seeds and try again (unreached in audits).
		seed_offset += 977
		reset_game()
		return
	obstacles = best["obstacles"]
	goals = best["goals"]
	blocks = (best["blocks"] as Array).duplicate()
	initial_solution = best["solution"]
	par = initial_solution.size()
	move_limit = par + 12 + mini(level, 8) * 2
	moves = 0
	history.clear()
	anim.clear()
	selected = -1
	hints_left = 3
	hint_block = -1
	hint_dir = -1
	hint_timer = 0.0
	paid_goals.clear()
	press_block = -1
	bot_moves = initial_solution.duplicate()

# Build one candidate rink: cones, goal rings on cells where a block
# can actually stop (something behind the ring), then scramble from
# the solved position with reversible glides only, so the start is
# reachable back to solved by construction. BFS then verifies and
# measures the true shortest solution.
func _make_rink(attempt: int, cone_count: int,
		scramble_depth: int) -> Dictionary:
	var r := RandomNumberGenerator.new()
	r.seed = 17203 + level * 104729 + attempt * 7919 \
		+ seed_offset * 31337
	var cells: Array = []
	for i in cols * rows:
		cells.append(i)
	for _si in range(cells.size() - 1, 0, -1):
		var _sj: int = r.randi_range(0, _si)
		var _stmp = cells[_si]
		cells[_si] = cells[_sj]
		cells[_sj] = _stmp
	var obs: Dictionary = {}
	for k in cone_count:
		obs[int(cells[k])] = true
	# Stoppable cells: free, with boards or a cone on some side.
	var stoppable: Array = []
	for i in cols * rows:
		if obs.has(i):
			continue
		var p: Vector2i = _pos_of(i)
		for dir in 4:
			var q: Vector2i = p + (DIR_V[dir] as Vector2i)
			if q.x < 0 or q.y < 0 or q.x >= cols or q.y >= rows \
					or obs.has(_idx(q)):
				stoppable.append(i)
				break
	for _si in range(stoppable.size() - 1, 0, -1):
		var _sj: int = r.randi_range(0, _si)
		var _stmp = stoppable[_si]
		stoppable[_si] = stoppable[_sj]
		stoppable[_sj] = _stmp
	var goal_cells: Array = []
	for i_v in stoppable:
		var i: int = int(i_v)
		var ok: bool = true
		for g_v in goal_cells:
			var gp: Vector2i = _pos_of(int(g_v))
			var ip: Vector2i = _pos_of(i)
			if absi(gp.x - ip.x) + absi(gp.y - ip.y) < 3:
				ok = false
				break
		if ok:
			goal_cells.append(i)
			if goal_cells.size() >= block_count:
				break
	if goal_cells.size() < block_count:
		return {}
	var positions: Array = goal_cells.duplicate()
	var prev_block: int = -1
	var prev_dir: int = -1
	var steps_done: int = 0
	for step in scramble_depth:
		var options: Array = []
		for b in block_count:
			for dir in 4:
				if b == prev_block and dir == int(DIR_OPP[prev_dir]):
					continue
				var dest: int = _glide_dest(positions, b, dir, obs)
				if dest == int(positions[b]):
					continue
				# Reversible only: gliding back must return exactly.
				var trial: Array = positions.duplicate()
				trial[b] = dest
				if _glide_dest(trial, b, int(DIR_OPP[dir]), obs) \
						!= int(positions[b]):
					continue
				options.append([b, dir, dest])
		if options.is_empty():
			break
		var pick: Array = options[r.randi_range(0, options.size() - 1)]
		positions[int(pick[0])] = int(pick[2])
		prev_block = int(pick[0])
		prev_dir = int(pick[1])
		steps_done += 1
	if steps_done < scramble_depth - 3:
		return {}
	var home: int = 0
	for b in block_count:
		if int(positions[b]) == int(goal_cells[b]):
			home += 1
	if home >= block_count or home > 1:
		return {}
	return {"obstacles": obs, "goals": goal_cells, "blocks": positions}

# Popup anchor near a block centre: above it, or below it when the
# block is in the top rows so the popup cannot rise into the panel.
func _block_popup_pos(ctr: Vector2) -> Vector2:
	var y: float = ctr.y - cell * 0.82
	if y < 306.0:
		y = ctr.y + cell * 0.92
	return Vector2(clampf(ctr.x, 170.0, base_w() - 170.0), y)

func _all_home() -> bool:
	for b in block_count:
		if int(blocks[b]) != int(goals[b]):
			return false
	return true

func _home_count() -> int:
	var n: int = 0
	for b in block_count:
		if int(blocks[b]) == int(goals[b]):
			n += 1
	return n

func _do_glide(block: int, dir: int) -> bool:
	if not anim.is_empty() or block < 0 or block >= block_count:
		return false
	var dest: int = _glide_dest(blocks, block, dir, obstacles)
	selected = block
	if dest == int(blocks[block]):
		sfx("tap", 0.55)
		do_shake(2.0)
		return false
	history.append({"positions": blocks.duplicate(), "block": block})
	_start_anim(block, int(blocks[block]), dest)
	blocks[block] = dest
	moves += 1
	hint_block = -1
	hint_dir = -1
	add_score(10)
	sfx("bounce", 0.9)
	buzz(12)
	_update_hud()
	return true

func _start_anim(block: int, from_cell: int, to_cell: int) -> void:
	var fp: Vector2i = _pos_of(from_cell)
	var tp: Vector2i = _pos_of(to_cell)
	var dist: int = absi(fp.x - tp.x) + absi(fp.y - tp.y)
	anim = {"block": block, "from": from_cell, "to": to_cell,
		"t": 0.0, "dur": 0.10 + 0.075 * float(dist)}

func _undo() -> void:
	if history.is_empty() or not anim.is_empty():
		sfx("tap", 0.6)
		return
	var entry: Dictionary = history[history.size() - 1]
	history.pop_back()
	var block: int = int(entry["block"])
	var restored: Array = entry["positions"]
	_start_anim(block, int(blocks[block]), int(restored[block]))
	blocks = restored.duplicate()
	selected = block
	moves = maxi(0, moves - 1)
	score = maxi(0, score - 10)
	_update_hud()
	sfx("tap", 0.85)

func _use_hint() -> void:
	if not anim.is_empty():
		return
	if hints_left <= 0:
		sfx("tap", 0.6)
		return
	var sol: Array = _bfs(blocks, goals, obstacles, 16, 50000)
	if sol.is_empty():
		popup(Vector2(base_w() / 2.0, _popup_y()),
			"Too tangled to hint — try Undo" if bfs_capped
			else "No route from here — try Undo",
			Color(1.0, 0.72, 0.60))
		sfx("fail", 0.9)
		buzz(30)
		return
	hints_left -= 1
	score = maxi(0, score - 25)
	_update_hud()
	var mv: Array = sol[0]
	hint_block = int(mv[0])
	hint_dir = int(mv[1])
	hint_timer = 2.2
	selected = hint_block
	popup(_block_popup_pos(_center(int(blocks[hint_block]))),
		"Glide the %s block" % BLOCK_NAMES[hint_block],
		Color(0.08, 0.22, 0.42))
	sfx("select", 1.1)
	buzz(18)

func press(pos: Vector2) -> void:
	pos -= _scene_off()  # Patch Pass 4 viewport
	_layout()
	press_pos = pos
	swipe_done = false
	press_block = -1
	if undo_rect.has_point(pos):
		_undo()
		return
	if hint_rect.has_point(pos):
		_use_hint()
		return
	if new_rect.has_point(pos):
		if anim.is_empty():
			seed_offset += 1
			score = 0
			reset_game()
			_update_hud()
			sfx("select", 0.95)
			popup(Vector2(base_w() / 2.0, _popup_y()), "A fresh rink!",
				Color(0.65, 0.90, 1.0))
		return
	if not anim.is_empty():
		return
	var gx: int = int(floor((pos.x - origin.x) / cell))
	var gy: int = int(floor((pos.y - origin.y) / cell))
	if gx < 0 or gx >= cols or gy < 0 or gy >= rows:
		return
	var idx: int = gy * cols + gx
	for b in block_count:
		if int(blocks[b]) == idx:
			press_block = b
			if selected != b:
				selected = b
				sfx("tap", 1.05)
				buzz(10)
			return
	if selected >= 0:
		var ctr: Vector2 = _center(int(blocks[selected]))
		var d: Vector2 = pos - ctr
		var dir: int
		if absf(d.x) > absf(d.y):
			dir = 1 if d.x > 0.0 else 3
		else:
			dir = 2 if d.y > 0.0 else 0
		if _do_glide(selected, dir):
			swipe_done = true

func drag(pos: Vector2, _rel: Vector2) -> void:
	pos -= _scene_off()  # Patch Pass 4 viewport
	if swipe_done or not anim.is_empty():
		return
	var block: int = press_block if press_block >= 0 else selected
	if block < 0:
		return
	var d: Vector2 = pos - press_pos
	if d.length() < 42.0:
		return
	var dir: int
	if absf(d.x) > absf(d.y):
		dir = 1 if d.x > 0.0 else 3
	else:
		dir = 2 if d.y > 0.0 else 0
	_do_glide(block, dir)
	swipe_done = true

func release(_pos: Vector2) -> void:
	press_block = -1

func tick_game(delta: float) -> void:
	if hint_timer > 0.0:
		hint_timer -= delta
		if hint_timer <= 0.0:
			hint_block = -1
			hint_dir = -1
	if anim.is_empty():
		return
	anim["t"] = float(anim["t"]) + delta / float(anim["dur"])
	if float(anim["t"]) >= 1.0:
		var block: int = int(anim["block"])
		anim.clear()
		_after_glide(block)

func _after_glide(block: int) -> void:
	if state != ST_PLAYING:
		return
	var ctr: Vector2 = _center(int(blocks[block]))
	burst(ctr + Vector2(0, cell * 0.34), Color(1, 1, 1, 0.9), 10, 150.0)
	if int(blocks[block]) == int(goals[block]) \
			and not paid_goals.has(block):
		paid_goals[block] = true
		add_score(100, _block_popup_pos(ctr), Color(0.08, 0.30, 0.20))
		burst(ctr, _block_color(block), 24, 300.0)
		sfx("success", 1.0 + float(block) * 0.07)
		buzz(28)
	if _all_home():
		var bonus: int = 500 + maxi(0, move_limit - moves) * 10
		if moves <= par:
			bonus += 200
		else:
			bonus += maxi(0, 200 - (moves - par) * 20)
		add_score(bonus, Vector2(base_w() / 2.0, _popup_y()),
			Color(1.0, 0.85, 0.45))
		for b in block_count:
			burst(_center(int(blocks[b])), _block_color(b), 26, 340.0)
		sfx("levelup", 1.0)
		game_over(true, "All blocks home in %d glides (par %d)%s."
			% [moves, par, " — perfect!" if moves <= par else ""])
		return
	if moves >= move_limit:
		game_over(false,
			"Out of glides — %d of %d blocks home. Undo is free!"
			% [_home_count(), block_count])

func hud_text() -> String:
	return "Lv %d Home %d/%d" % [level, _home_count(), block_count]

# ---------------------------------------------------------------- drawing
func _draw_symbol(c: Control, center: Vector2, b: int, r: float,
		colr: Color) -> void:
	match b:
		0:
			c.draw_polygon(star_points(center, r, r * 0.48),
				PackedColorArray([colr]))
		1:
			c.draw_polygon(heart_points(center, r),
				PackedColorArray([colr]))
		2:
			c.draw_polygon(PackedVector2Array([
				center + Vector2(0, -r), center + Vector2(r * 0.78, 0),
				center + Vector2(0, r), center + Vector2(-r * 0.78, 0)]),
				PackedColorArray([colr]))
		_:
			c.draw_circle(center, r * 0.82, colr)
			c.draw_circle(center, r * 0.42, Color(1, 1, 1, 0.85))

func _draw_cone(c: Control, ctr: Vector2) -> void:
	var s: float = cell
	# shadow, cone body, white band, base
	c.draw_circle(ctr + Vector2(0, s * 0.30), s * 0.30,
		Color(0.25, 0.45, 0.65, 0.25))
	c.draw_polygon(PackedVector2Array([
		ctr + Vector2(-s * 0.26, s * 0.30),
		ctr + Vector2(0, -s * 0.38),
		ctr + Vector2(s * 0.26, s * 0.30)]),
		PackedColorArray([Color(0.96, 0.45, 0.12)]))
	c.draw_polygon(PackedVector2Array([
		ctr + Vector2(-s * 0.155, s * 0.02),
		ctr + Vector2(s * 0.155, s * 0.02),
		ctr + Vector2(s * 0.205, s * 0.16),
		ctr + Vector2(-s * 0.205, s * 0.16)]),
		PackedColorArray([Color(1, 1, 1)]))
	rrect(c, Rect2(ctr + Vector2(-s * 0.34, s * 0.28),
		Vector2(s * 0.68, s * 0.13)), int(s * 0.05),
		Color(0.85, 0.36, 0.08))

func _draw_block(c: Control, ctr: Vector2, b: int) -> void:
	var s: float = cell * 0.82
	var rect := Rect2(ctr - Vector2(s, s) / 2.0, Vector2(s, s))
	var colr: Color = _block_color(b)
	var home: bool = int(blocks[b]) == int(goals[b]) and anim.is_empty()
	if home:
		c.draw_circle(ctr, s * 0.62,
			Color(colr, 0.30 + 0.12 * sin(time_alive * 4.0)))
	rrect(c, Rect2(rect.position + Vector2(0, 5), rect.size),
		int(s * 0.20), Color(0.25, 0.45, 0.65, 0.35))
	rrect(c, rect, int(s * 0.20), colr.lerp(Color.WHITE, 0.55),
		colr.darkened(0.15), 4)
	# ice shine
	c.draw_polygon(PackedVector2Array([
		rect.position + Vector2(s * 0.14, s * 0.30),
		rect.position + Vector2(s * 0.44, s * 0.10),
		rect.position + Vector2(s * 0.66, s * 0.10),
		rect.position + Vector2(s * 0.34, s * 0.34)]),
		PackedColorArray([Color(1, 1, 1, 0.55)]))
	_draw_symbol(c, ctr + Vector2(0, s * 0.06), b, s * 0.27,
		colr.darkened(0.08))
	if b == selected and anim.is_empty():
		var pulse: float = 0.65 + 0.35 * sin(time_alive * 5.0)
		rrect(c, rect.grow(5.0), int(s * 0.24), Color(0, 0, 0, 0),
			Color(1.0, 0.80, 0.30, pulse), 5)
		# direction chevrons: bright where a glide is possible
		for dir in 4:
			var dv: Vector2i = DIR_V[dir]
			var ap: Vector2 = ctr + Vector2(float(dv.x), float(dv.y)) \
				* cell * 0.56
			var can: bool = _glide_dest(blocks, b, dir, obstacles) \
				!= int(blocks[b])
			if can:
				var fwd := Vector2(float(dv.x), float(dv.y))
				var side := Vector2(-fwd.y, fwd.x)
				c.draw_polygon(PackedVector2Array([
					ap + fwd * 15.0, ap - fwd * 9.0 + side * 13.0,
					ap - fwd * 9.0 - side * 13.0]),
					PackedColorArray([Color(0.10, 0.35, 0.65, 0.95)]))
			else:
				c.draw_circle(ap, 6.0, Color(0.45, 0.60, 0.75, 0.6))
	if b == hint_block and hint_timer > 0.0:
		rrect(c, rect.grow(9.0), int(s * 0.26), Color(0, 0, 0, 0),
			Color(accent2(), 0.55 + 0.45 * sin(time_alive * 9.0)), 6)
		var dv2: Vector2i = DIR_V[hint_dir]
		var fwd2 := Vector2(float(dv2.x), float(dv2.y))
		var side2 := Vector2(-fwd2.y, fwd2.x)
		var ap2: Vector2 = ctr + fwd2 * cell * 0.72
		c.draw_polygon(PackedVector2Array([
			ap2 + fwd2 * 24.0, ap2 - fwd2 * 12.0 + side2 * 20.0,
			ap2 - fwd2 * 12.0 - side2 * 20.0]),
			PackedColorArray([accent2()]))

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

func draw_game(c: Control) -> void:
	c.draw_set_transform(scene_off(), 0.0, Vector2.ONE)
	_layout()
	var bw: float = cell * float(cols)
	var bh: float = cell * float(rows)
	# Goal / moves panel.
	var bar := Rect2(28.0, 98.0, base_w() - 56.0, 92.0)
	rrect(c, bar, 20, panel_col(), Color(1, 1, 1, 0.30), 2)
	dtext(c, "Lv %d  •  Glides %d/%d  •  Par %d"
		% [level, moves, move_limit, par],
		Vector2(base_w() / 2.0, bar.position.y + 28.0), 29, accent())
	for b in block_count:
		var chip_x: float = base_w() / 2.0 \
			+ (float(b) - float(block_count - 1) / 2.0) * 150.0
		var chip_y: float = bar.position.y + 66.0
		var home: bool = int(blocks[b]) == int(goals[b])
		c.draw_arc(Vector2(chip_x - 44.0, chip_y), 15.0, 0, TAU, 28,
			_block_color(b), 6.0, true)
		_draw_symbol(c, Vector2(chip_x - 44.0, chip_y), b, 9.0,
			_block_color(b).lightened(0.25))
		dtext(c, BLOCK_NAMES[b] + (" ✓" if home else ""),
			Vector2(chip_x + 22.0, chip_y), 27,
			_block_color(b).lightened(0.45) if home else ink())
	# Rink boards and ice.
	var frame := Rect2(origin - Vector2(16, 16),
		Vector2(bw + 32, bh + 32))
	rrect(c, Rect2(frame.position + Vector2(0, 8), frame.size), 30,
		Color(0, 0, 0, 0.40))
	rrect(c, frame, 30, Color(0.96, 0.97, 0.98),
		Color(0.85, 0.25, 0.30), 6)
	rrect(c, Rect2(origin - Vector2(4, 4), Vector2(bw + 8, bh + 8)), 18,
		Color(0.88, 0.95, 1.0))
	# Rink markings under the grid.
	var ice := Rect2(origin, Vector2(bw, bh))
	c.draw_rect(Rect2(origin.x, origin.y + bh / 3.0 - 7.0, bw, 14.0),
		Color(0.25, 0.50, 0.95, 0.35))
	c.draw_rect(Rect2(origin.x, origin.y + bh * 2.0 / 3.0 - 7.0, bw, 14.0),
		Color(0.25, 0.50, 0.95, 0.35))
	c.draw_rect(Rect2(origin.x, origin.y + bh / 2.0 - 5.0, bw, 10.0),
		Color(0.90, 0.25, 0.30, 0.40))
	c.draw_arc(ice.get_center(), cell * 0.85, 0, TAU, 44,
		Color(0.25, 0.50, 0.95, 0.45), 6.0, true)
	c.draw_circle(ice.get_center(), 9.0, Color(0.25, 0.50, 0.95, 0.55))
	for qx in [0.24, 0.76]:
		for qy in [0.20, 0.80]:
			var fp := Vector2(origin.x + bw * qx, origin.y + bh * qy)
			c.draw_arc(fp, cell * 0.45, 0, TAU, 36,
				Color(0.90, 0.25, 0.30, 0.22), 5.0, true)
			c.draw_circle(fp, 7.0, Color(0.90, 0.25, 0.30, 0.35))
	# Skate scratches.
	for k in 14:
		var sx: float = origin.x + fmod(float(k) * 173.0, bw - 60.0) + 30.0
		var sy: float = origin.y + fmod(float(k) * 211.0, bh - 40.0) + 20.0
		c.draw_arc(Vector2(sx, sy), 26.0 + float(k % 4) * 9.0,
			0.4, 2.2, 16, Color(1, 1, 1, 0.55), 2.5, true)
	# Grid lines.
	for gx in range(1, cols):
		c.draw_line(origin + Vector2(float(gx) * cell, 0),
			origin + Vector2(float(gx) * cell, bh),
			Color(0.55, 0.75, 0.92, 0.45), 2.5, true)
	for gy in range(1, rows):
		c.draw_line(origin + Vector2(0, float(gy) * cell),
			origin + Vector2(bw, float(gy) * cell),
			Color(0.55, 0.75, 0.92, 0.45), 2.5, true)
	# Goal rings.
	for b in block_count:
		var gc: Vector2 = _center(int(goals[b]))
		var home2: bool = int(blocks[b]) == int(goals[b])
		var pulse: float = 0.55 + 0.30 * sin(time_alive * 3.5
			+ float(b) * 1.4)
		c.draw_circle(gc, cell * 0.40,
			Color(_block_color(b), 0.20 if home2 else 0.12))
		c.draw_arc(gc, cell * 0.40, 0, TAU, 40,
			Color(_block_color(b), 1.0 if home2 else pulse), 8.0, true)
		_draw_symbol(c, gc, b, cell * 0.20,
			Color(_block_color(b), 0.85 if home2 else 0.45))
	# Cones.
	for i_v in obstacles.keys():
		_draw_cone(c, _center(int(i_v)))
	# Glide trail + blocks (animating block interpolated).
	var anim_block: int = int(anim["block"]) if not anim.is_empty() else -1
	if not anim.is_empty():
		var t: float = clampf(float(anim["t"]), 0.0, 1.0)
		var eased: float = 1.0 - pow(1.0 - t, 2.4)
		var from_c: Vector2 = _center(int(anim["from"]))
		var to_c: Vector2 = _center(int(anim["to"]))
		var cur_c: Vector2 = from_c.lerp(to_c, eased)
		c.draw_line(from_c, cur_c, Color(1, 1, 1, 0.75), 10.0, true)
		c.draw_line(from_c, cur_c,
			Color(_block_color(anim_block), 0.45), 5.0, true)
		for b in block_count:
			if b != anim_block:
				_draw_block(c, _center(int(blocks[b])), b)
		_draw_block(c, cur_c, anim_block)
	else:
		for b in block_count:
			_draw_block(c, _center(int(blocks[b])), b)
	# Buttons.
	var can_undo: bool = not history.is_empty()
	rrect(c, undo_rect, 24, Color(0.20, 0.34, 0.55) if can_undo
		else Color(0.16, 0.20, 0.32), Color(1, 1, 1, 0.55), 2)
	dtext(c, "↩ Undo", undo_rect.get_center(), 34,
		Color(1, 1, 1, 1.0 if can_undo else 0.55))
	var can_hint: bool = hints_left > 0
	rrect(c, hint_rect, 24, Color(0.52, 0.40, 0.14) if can_hint
		else Color(0.16, 0.20, 0.32), Color(1, 1, 1, 0.55), 2)
	dtext(c, "Hint ×%d" % hints_left, hint_rect.get_center(), 34,
		Color(1, 1, 1, 1.0 if can_hint else 0.55))
	rrect(c, new_rect, 24, Color(0.14, 0.44, 0.32),
		Color(1, 1, 1, 0.55), 2)
	dtext(c, "New rink", new_rect.get_center(), 32, ink())
	var status: String = "Tap a block, then tap a direction"
	if selected >= 0:
		status = "%s block — tap where it should glide" \
			% BLOCK_NAMES[selected]
	if move_limit - moves <= 5 and state == ST_PLAYING:
		status = "Only %d glides left!" % (move_limit - moves)
	dtext(c, status, Vector2(base_w() / 2.0, _popup_y() + 66.0), 27,
		Color(0.85, 0.92, 1.0), false)
	c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

func selftest_step(i: int) -> void:
	# Bot follows the BFS solution found at generation, one glide
	# every 36 steps so it does not finish during the screenshots.
	if i % 36 != 18 or not anim.is_empty():
		return
	if bot_moves.is_empty():
		bot_moves = _bfs(blocks, goals, obstacles, 16, 50000)
		if bot_moves.is_empty():
			return
	var mv: Array = bot_moves[0]
	bot_moves.remove_at(0)
	_do_glide(int(mv[0]), int(mv[1]))

# Menu motif (extracted verbatim from core draw_menu_art, "icerink" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	center.y += 30
	# marked rink: boards, lines, cones, coloured blocks
	# gliding toward their goal rings
	var irs_panel := Rect2(center + Vector2(-196, -152),
		Vector2(392, 304))
	rrect(c, irs_panel, 30, Color(0.96, 0.97, 0.98))
	rrect(c, Rect2(center + Vector2(-182, -138),
		Vector2(364, 276)), 22, Color(0.88, 0.95, 1.0))
	# rink lines and centre circle
	c.draw_rect(Rect2(center.x - 182, center.y - 56, 364, 12),
		Color(0.25, 0.50, 0.95, 0.35))
	c.draw_rect(Rect2(center.x - 182, center.y + 44, 364, 12),
		Color(0.25, 0.50, 0.95, 0.35))
	c.draw_rect(Rect2(center.x - 182, center.y - 4, 364, 8),
		Color(0.90, 0.25, 0.30, 0.40))
	c.draw_arc(center, 52.0, 0, TAU, 44,
		Color(0.25, 0.50, 0.95, 0.45), 6.0, true)
	c.draw_circle(center, 8.0, Color(0.25, 0.50, 0.95, 0.55))
	# goal rings: amber top right, jade bottom right,
	# ruby bottom left (block already home)
	var irs_goals: Array = [
		[Vector2(122, -92), Color(0.98, 0.62, 0.15)],
		[Vector2(122, 92), Color(0.15, 0.72, 0.45)],
		[Vector2(-128, 92), Color(0.92, 0.25, 0.32)]]
	for irs_g in irs_goals:
		var irs_gc: Vector2 = center + (irs_g[0] as Vector2)
		var irs_col: Color = irs_g[1]
		c.draw_circle(irs_gc, 40.0, Color(irs_col, 0.14))
		c.draw_arc(irs_gc, 40.0, 0, TAU, 40,
			Color(irs_col, 0.85), 8.0, true)
	c.draw_polygon(heart_points(center + Vector2(122, -92), 20.0),
		PackedColorArray([Color(0.98, 0.62, 0.15, 0.55)]))
	c.draw_polygon(PackedVector2Array([
		center + Vector2(122, 72), center + Vector2(138, 92),
		center + Vector2(122, 112), center + Vector2(106, 92)]),
		PackedColorArray([Color(0.15, 0.72, 0.45, 0.55)]))
	# cones
	for irs_cone in [Vector2(-142, -104), Vector2(28, 26),
			Vector2(-38, 104)]:
		var irs_cc: Vector2 = center + irs_cone
		c.draw_polygon(PackedVector2Array([
			irs_cc + Vector2(-20, 24), irs_cc + Vector2(0, -30),
			irs_cc + Vector2(20, 24)]),
			PackedColorArray([Color(0.96, 0.45, 0.12)]))
		c.draw_polygon(PackedVector2Array([
			irs_cc + Vector2(-12, 2), irs_cc + Vector2(12, 2),
			irs_cc + Vector2(16, 13), irs_cc + Vector2(-16, 13)]),
			PackedColorArray([Color.WHITE]))
		rrect(c, Rect2(irs_cc + Vector2(-26, 22),
			Vector2(52, 11)), 5, Color(0.85, 0.36, 0.08))
	# amber block mid-glide toward its ring, with trail
	var irs_amber: Vector2 = center + Vector2(-34, -92) \
		+ Vector2(sin(time_alive * 2.0) * 6.0, 0)
	c.draw_line(center + Vector2(-104, -92),
		irs_amber - Vector2(34, 0), Color(1, 1, 1, 0.8), 10.0, true)
	c.draw_line(center + Vector2(-104, -92),
		irs_amber - Vector2(34, 0),
		Color(0.98, 0.62, 0.15, 0.5), 5.0, true)
	c.draw_polygon(PackedVector2Array([
		center + Vector2(66, -92), center + Vector2(48, -106),
		center + Vector2(48, -78)]),
		PackedColorArray([Color(0.10, 0.35, 0.65, 0.9)]))
	# blocks: amber (selected), jade, ruby home on its ring
	var irs_blocks: Array = [
		[irs_amber, Color(0.98, 0.62, 0.15)],
		[center + Vector2(-128, -16), Color(0.15, 0.72, 0.45)],
		[center + Vector2(-128, 92), Color(0.92, 0.25, 0.32)]]
	for irs_bi in 3:
		var irs_bc: Vector2 = irs_blocks[irs_bi][0]
		var irs_bcol: Color = irs_blocks[irs_bi][1]
		var irs_brect := Rect2(irs_bc - Vector2(33, 33),
			Vector2(66, 66))
		rrect(c, Rect2(irs_brect.position + Vector2(0, 5),
			irs_brect.size), 14, Color(0.25, 0.45, 0.65, 0.35))
		rrect(c, irs_brect, 14, irs_bcol.lerp(Color.WHITE, 0.55),
			irs_bcol.darkened(0.15), 4)
		c.draw_polygon(PackedVector2Array([
			irs_brect.position + Vector2(10, 20),
			irs_brect.position + Vector2(30, 7),
			irs_brect.position + Vector2(44, 7),
			irs_brect.position + Vector2(23, 23)]),
			PackedColorArray([Color(1, 1, 1, 0.55)]))
		if irs_bi == 0:
			c.draw_polygon(heart_points(
				irs_bc + Vector2(0, 4), 19.0),
				PackedColorArray([irs_bcol.darkened(0.08)]))
			rrect(c, irs_brect.grow(5.0), 16, Color(0, 0, 0, 0),
				Color(1.0, 0.80, 0.30,
				0.65 + 0.35 * sin(time_alive * 5.0)), 5)
		elif irs_bi == 1:
			c.draw_polygon(PackedVector2Array([
				irs_bc + Vector2(0, -19), irs_bc + Vector2(15, 0),
				irs_bc + Vector2(0, 19), irs_bc + Vector2(-15, 0)]),
				PackedColorArray([irs_bcol.darkened(0.08)]))
		else:
			c.draw_polygon(star_points(irs_bc, 20.0, 10.0),
				PackedColorArray([irs_bcol.darkened(0.08)]))
	rrect(c, irs_panel, 30, Color(0, 0, 0, 0),
		Color(0.85, 0.25, 0.30), 7)
