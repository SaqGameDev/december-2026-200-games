# Mountain Trail Slider — sliding trail-segment puzzle. Every tile
# carries a piece of path (straight, corner, T-junction, crossroads,
# bridge or dead end). There is no fixed picture to restore: you win
# the moment one continuous trail runs from base camp at the bottom
# edge to the summit flag at the top edge, by any route. Boards are
# scrambled backwards from a solved trail with legal slides, so a
# route always exists; rock tiles on later levels never move. The
# stretch of trail already linked to base camp glows gold live.
extends "res://scripts/core.gd"

const DIR_BITS: Array = [1, 2, 4, 8]               # N E S W
const DIR_V: Array = [Vector2i(0, -1), Vector2i(1, 0),
	Vector2i(0, 1), Vector2i(-1, 0)]
const DIR_OPP: Array = [4, 8, 1, 2]
const PEAK_NAMES: Array[String] = ["Pinecone Peak", "Goat's Rest",
	"Eagle Ridge", "Cloudstep Summit", "Avalanche Pass", "Starfall Peak"]

var cols: int = 4
var rows: int = 5
var board: Array = []        # dicts {m: mask, id: int, b: bridge}; m -1 gap, -2 rock
var gap: int = 0
var entry_col: int = 1       # base camp column (bottom edge)
var exit_col: int = 2        # summit column (top edge)
var moves: int = 0
var move_limit: int = 60
var par: int = 20
var history: Array = []
var solution: Array = []     # stack of moves back to a solved trail
var anim: Dictionary = {}
var cell: float = 130.0
var origin := Vector2.ZERO
var undo_rect := Rect2()
var hint_rect := Rect2()
var new_rect := Rect2()
var hints_left: int = 3
var hint_cell: int = -1
var hint_timer: float = 0.0
var best_min_y: int = 99     # highest row the linked trail has reached
var seed_offset: int = 0
var press_idx: int = -1
var press_pos := Vector2.ZERO
var swipe_done: bool = false
var bot_detoured: bool = false

func game_config() -> Dictionary:
	return {
		"title": "Mountain Trail Slider",
		"subtitle": "Slide the trail. Reach the summit.",
		"howto": "Tap a trail tile next to the empty gap to slide it in. Every tile carries a piece of path — straights, corners, T-junctions, crossroads, bridges and dead ends.\n\nThere is no picture to copy. You win the moment one continuous trail runs from base camp at the bottom to the summit flag at the top, by any route you can build.\n\nThe trail already linked to base camp glows gold, so you can see how far your route reaches. Higher peaks are bigger, and grey rock tiles never move. Undo is free, Hint lights the next slide, and beating par earns a bonus.",
		"hint": "Slide tiles — link camp to summit",
		"motif": "mountaintrail",
		"has_levels": true,
		"bg_top": Color(0.10, 0.20, 0.38), "bg_bot": Color(0.05, 0.16, 0.20),
		"accent": Color(1.0, 0.72, 0.28), "accent2": Color(0.35, 0.85, 0.55),
		"panel": Color(0.07, 0.14, 0.24, 0.94),
	}

func _layout() -> void:
	cell = minf((720.0 - 104.0) / float(cols), 668.0 / float(rows))
	origin = Vector2((720.0 - cell * float(cols)) / 2.0, 252.0)
	var by: float = origin.y + cell * float(rows) + 62.0
	undo_rect = Rect2(36.0, by, 196.0, 86.0)
	hint_rect = Rect2(720.0 / 2.0 - 98.0, by, 196.0, 86.0)
	new_rect = Rect2(720.0 - 232.0, by, 196.0, 86.0)

func _idx(p: Vector2i) -> int:
	return p.y * cols + p.x

func _pos_of(i: int) -> Vector2i:
	return Vector2i(i % cols, int(i / cols))

func _cell_rect(i: int) -> Rect2:
	var p: Vector2i = _pos_of(i)
	return Rect2(origin + Vector2(float(p.x) * cell, float(p.y) * cell),
		Vector2(cell, cell))

func _center(i: int) -> Vector2:
	return _cell_rect(i).get_center()

func _mask_at(b: Array, i: int) -> int:
	return int((b[i] as Dictionary)["m"])

# BFS from base camp over matching path openings. Returns the linked
# set, the highest row reached, and whether the summit is connected.
func _trail_state(b: Array, entry: int, exitc: int) -> Dictionary:
	var linked: Dictionary = {}
	var min_y: int = rows
	var start: int = _idx(Vector2i(entry, rows - 1))
	if _mask_at(b, start) > 0 and (_mask_at(b, start) & 4) != 0:
		var stack: Array = [start]
		linked[start] = true
		while not stack.is_empty():
			var cur: int = int(stack.pop_back())
			var cp: Vector2i = _pos_of(cur)
			min_y = mini(min_y, cp.y)
			var cm: int = _mask_at(b, cur)
			for d in 4:
				if (cm & int(DIR_BITS[d])) == 0:
					continue
				var np: Vector2i = cp + (DIR_V[d] as Vector2i)
				if np.x < 0 or np.y < 0 or np.x >= cols or np.y >= rows:
					continue
				var ni: int = _idx(np)
				if linked.has(ni):
					continue
				var nm: int = _mask_at(b, ni)
				if nm > 0 and (nm & int(DIR_OPP[d])) != 0:
					linked[ni] = true
					stack.append(ni)
	var summit: int = _idx(Vector2i(exitc, 0))
	var win: bool = linked.has(summit) and (_mask_at(b, summit) & 1) != 0
	return {"linked": linked, "min_y": min_y, "win": win}

func _trail_pct() -> int:
	var st: Dictionary = _trail_state(board, entry_col, exit_col)
	var min_y: int = int(st["min_y"])
	if min_y >= rows:
		return 0
	return int(round(100.0 * float(rows - min_y) / float(rows)))

func reset_game() -> void:
	if level <= 2:
		cols = 4
		rows = 5
	elif level <= 4:
		cols = 5
		rows = 6
	elif level == 5:
		cols = 5
		rows = 7
	else:
		cols = 6
		rows = 7
	_layout()
	var target_len: int = 18 + level * 3 + (cols - 4) * 6
	var best: Dictionary = {}
	var best_rank: int = -1000000
	for attempt in 18:
		var result: Dictionary = _scramble(target_len, attempt)
		var rank: int = int(result["rank"])
		if rank > best_rank:
			best_rank = rank
			best = result
	board = best["board"]
	gap = int(best["gap"])
	entry_col = int(best["entry"])
	exit_col = int(best["exit"])
	solution = best["solution"]
	par = solution.size()
	move_limit = par + maxi(26, par)
	moves = 0
	history.clear()
	anim.clear()
	hints_left = 3
	hint_cell = -1
	hint_timer = 0.0
	press_idx = -1
	bot_detoured = false
	var st: Dictionary = _trail_state(board, entry_col, exit_col)
	best_min_y = int(st["min_y"])

# Build a solved trail (random route camp -> summit, spare segments
# and rocks around it, one gap), then slide legally target_len times.
# Reverse-scrambling guarantees a connecting route exists.
func _scramble(target_len: int, attempt: int) -> Dictionary:
	var r := RandomNumberGenerator.new()
	r.seed = 6969 + level * 104729 + attempt * 7919 + seed_offset * 31337
	var entry: int = r.randi_range(0, cols - 1)
	var exitc: int = r.randi_range(0, cols - 1)
	# Route: one target column per row, walked bottom to top.
	var targets: Array = []
	targets.resize(rows)
	var tc: int = entry
	targets[rows - 1] = entry
	for row in range(rows - 2, -1, -1):
		tc = clampi(tc + r.randi_range(-1, 1), 0, cols - 1)
		targets[row] = tc
	targets[0] = exitc
	var seq: Array = [Vector2i(entry, rows - 1)]
	var cur := Vector2i(entry, rows - 1)
	for row in range(rows - 2, -1, -1):
		while cur.x != int(targets[row]):
			cur.x += 1 if int(targets[row]) > cur.x else -1
			seq.append(cur)
		cur.y = row
		seq.append(cur)
	var on_path: Dictionary = {}
	var masks: Dictionary = {}
	for k in seq.size():
		var p: Vector2i = seq[k]
		on_path[_idx(p)] = true
		var m: int = 0
		if k == 0:
			m |= 4  # opens south to base camp
		else:
			m |= _bit_toward(p, seq[k - 1])
		if k == seq.size() - 1:
			m |= 1  # opens north to the summit
		else:
			m |= _bit_toward(p, seq[k + 1])
		# Occasionally widen a route tile into a junction.
		if r.randf() < 0.22:
			m |= int(DIR_BITS[r.randi_range(0, 3)])
		masks[_idx(p)] = m
	# Spare segments off the route.
	var spare: Array = [5, 10, 3, 6, 12, 9, 7, 11, 13, 14, 15, 5, 10,
		3, 6, 12, 9, 1, 2, 4, 8]
	var b: Array = []
	var off_path: Array = []
	for i in cols * rows:
		if on_path.has(i):
			b.append({"m": int(masks[i]), "id": i, "b": false})
		else:
			var sm: int = int(spare[r.randi_range(0, spare.size() - 1)])
			b.append({"m": sm, "id": i, "b": sm == 15 and r.randf() < 0.6})
			off_path.append(i)
	# Rocks (immovable) and the gap come from off-route cells only,
	# so the solved layout always connects.
	for _si in range(off_path.size() - 1, 0, -1):
		var _sj: int = r.randi_range(0, _si)
		var _stmp = off_path[_si]
		off_path[_si] = off_path[_sj]
		off_path[_sj] = _stmp
	var rock_count: int = 0
	if level >= 3:
		rock_count = mini(1 + int((level - 3) / 2), 3)
	rock_count = mini(rock_count, maxi(0, off_path.size() - 2))
	for k in rock_count:
		b[int(off_path[k])] = {"m": -2, "id": int(off_path[k]), "b": false}
	var g: int = int(off_path[rock_count])
	b[g] = {"m": -1, "id": -1, "b": false}
	# Scramble with legal slides (never rocks, never straight back).
	var scramble_moves: Array = []
	var last_from: int = -1
	var guard: int = 0
	while guard < 900:
		guard += 1
		var done: bool = scramble_moves.size() >= target_len
		if done and not bool(_trail_state(b, entry, exitc)["win"]):
			break
		var gp: Vector2i = _pos_of(g)
		var cand: Array = []
		for d in 4:
			var p: Vector2i = gp + (DIR_V[d] as Vector2i)
			if p.x < 0 or p.y < 0 or p.x >= cols or p.y >= rows:
				continue
			var ci: int = _idx(p)
			if ci == last_from or _mask_at(b, ci) == -2:
				continue
			cand.append(ci)
		if cand.is_empty():
			break
		var from: int = int(cand[r.randi_range(0, cand.size() - 1)])
		b[g] = b[from]
		b[from] = {"m": -1, "id": -1, "b": false}
		scramble_moves.append({"from": from, "to": g})
		last_from = g
		g = from
	var sol: Array = []
	for mv in scramble_moves:
		sol.append({"from": mv["to"], "to": mv["from"]})
	var st: Dictionary = _trail_state(b, entry, exitc)
	var displaced: int = 0
	for i in cols * rows:
		var tid: int = int((b[i] as Dictionary)["id"])
		if tid >= 0 and tid != i:
			displaced += 1
	var rank: int = int(st["min_y"]) * 12 + displaced
	if bool(st["win"]):
		rank -= 100000
	return {"board": b, "gap": g, "entry": entry, "exit": exitc,
		"solution": sol, "rank": rank}

func _bit_toward(from_p: Vector2i, to_p: Vector2i) -> int:
	var d: Vector2i = to_p - from_p
	for k in 4:
		if (DIR_V[k] as Vector2i) == d:
			return int(DIR_BITS[k])
	return 0

func _slide(from: int, to: int, is_undo: bool = false) -> bool:
	if not anim.is_empty():
		return false
	if from < 0 or from >= cols * rows or to != gap:
		return false
	if _mask_at(board, from) < 0:
		return false
	var fp: Vector2i = _pos_of(from)
	var tp: Vector2i = _pos_of(to)
	if absi(fp.x - tp.x) + absi(fp.y - tp.y) != 1:
		return false
	var tile: Dictionary = board[from]
	board[to] = tile
	board[from] = {"m": -1, "id": -1, "b": false}
	gap = from
	anim = {"tile": tile, "from": from, "to": to, "t": 0.0}
	hint_cell = -1
	if not solution.is_empty():
		var top: Dictionary = solution[solution.size() - 1]
		if int(top["from"]) == from and int(top["to"]) == to:
			solution.pop_back()
		else:
			solution.append({"from": to, "to": from})
	if is_undo:
		moves = maxi(0, moves - 1)
		score = maxi(0, score - 5)
		_update_hud()
		sfx("tap", 0.85)
	else:
		moves += 1
		_update_hud()
		history.append({"from": from, "to": to})
		sfx("bounce", 0.9)
		buzz(12)
	return true

func _undo() -> void:
	if history.is_empty() or not anim.is_empty():
		sfx("tap", 0.6)
		return
	var mv: Dictionary = history[history.size() - 1]
	history.pop_back()
	if not _slide(int(mv["to"]), int(mv["from"]), true):
		history.append(mv)

func _use_hint() -> void:
	if hints_left <= 0 or solution.is_empty() or not anim.is_empty():
		sfx("tap", 0.6)
		return
	hints_left -= 1
	var top: Dictionary = solution[solution.size() - 1]
	hint_cell = int(top["from"])
	hint_timer = 1.6
	score = maxi(0, score - 25)
	_update_hud()
	popup(_center(hint_cell) + Vector2(0, -cell * 0.55),
		"Slide this tile", accent2())
	sfx("select", 1.1)
	buzz(18)

func press(pos: Vector2) -> void:
	pos -= _scene_off()  # Patch Pass 4 viewport
	_layout()
	press_pos = pos
	swipe_done = false
	press_idx = -1
	if undo_rect.has_point(pos):
		_undo()
		return
	if hint_rect.has_point(pos):
		_use_hint()
		return
	if new_rect.has_point(pos):
		seed_offset += 1
		score = 0
		reset_game()
		_update_hud()
		sfx("select", 0.95)
		popup(Vector2(720.0 / 2.0, origin.y + cell * float(rows) + 34.0),
			"A fresh trail!", accent())
		return
	var gx: int = int(floor((pos.x - origin.x) / cell))
	var gy: int = int(floor((pos.y - origin.y) / cell))
	if gx < 0 or gy < 0 or gx >= cols or gy >= rows:
		return
	press_idx = gy * cols + gx
	if _mask_at(board, press_idx) == -2:
		sfx("hit", 0.6)
		do_shake(2.0)
		popup(_center(press_idx) + Vector2(0, -cell * 0.55),
			"Rock never moves", Color(0.85, 0.88, 0.95))
		return
	if _mask_at(board, press_idx) > 0:
		var pp: Vector2i = _pos_of(press_idx)
		var gp: Vector2i = _pos_of(gap)
		if absi(pp.x - gp.x) + absi(pp.y - gp.y) == 1:
			_slide(press_idx, gap)
			swipe_done = true
		else:
			sfx("tap", 0.65)
			do_shake(2.0)

func drag(pos: Vector2, _rel: Vector2) -> void:
	pos -= _scene_off()  # Patch Pass 4 viewport
	if swipe_done or press_idx < 0 or _mask_at(board, press_idx) <= 0:
		return
	var d: Vector2 = pos - press_pos
	if d.length() < 40.0:
		return
	var dir := Vector2i(1, 0) if absf(d.x) > absf(d.y) else Vector2i(0, 1)
	if (absf(d.x) > absf(d.y) and d.x < 0.0) or \
			(absf(d.x) <= absf(d.y) and d.y < 0.0):
		dir = -dir
	var target: Vector2i = _pos_of(press_idx) + dir
	if target.x >= 0 and target.y >= 0 and target.x < cols and target.y < rows:
		_slide(press_idx, _idx(target))
	swipe_done = true

func release(_pos: Vector2) -> void:
	press_idx = -1

func tick_game(delta: float) -> void:
	if hint_timer > 0.0:
		hint_timer -= delta
		if hint_timer <= 0.0:
			hint_cell = -1
	if anim.is_empty():
		return
	anim["t"] = float(anim["t"]) + delta / 0.16
	if float(anim["t"]) >= 1.0:
		anim.clear()
		_after_slide()

func _after_slide() -> void:
	if state != ST_PLAYING:
		return
	var st: Dictionary = _trail_state(board, entry_col, exit_col)
	var min_y: int = int(st["min_y"])
	if bool(st["win"]):
		var left: int = maxi(0, move_limit - moves)
		var par_bonus: int = mini(500, maxi(0, par - moves) * 20)
		add_score(500 + left * 8 + par_bonus,
			Vector2(720.0 / 2.0, origin.y + cell * float(rows) + 34.0), accent())
		burst(Vector2(720.0 / 2.0, origin.y + 20.0), accent(), 42, 380.0)
		burst(_center(_idx(Vector2i(exit_col, 0))), accent2(), 30, 300.0)
		sfx("success", 1.1)
		game_over(true, "Summit reached in %d moves (par %d). The trail holds!" \
			% [moves, par])
		return
	if min_y < best_min_y:
		var gained: int = best_min_y - min_y
		best_min_y = min_y
		add_score(45 * gained,
			Vector2(720.0 / 2.0, origin.y + cell * float(rows) + 34.0), accent())
		popup(Vector2(720.0 / 2.0, origin.y + cell * float(rows) - 30.0),
			"Trail climbs higher!", accent())
		sfx("collect", 1.05)
		burst(_center(_idx(Vector2i(entry_col, rows - 1))), accent(), 14, 220.0)
	else:
		add_score(5)
	if moves >= move_limit:
		game_over(false, "Out of moves — the trail reached %d%% of the peak. Undo is free, try again!" % _trail_pct())

func hud_text() -> String:
	return "Lv %d Trail %d%%" % [level, _trail_pct()]

# ------------------------------------------------------------ drawing
func _draw_tile(c: Control, rect: Rect2, tile: Dictionary, linked: bool) -> void:
	var m: int = int(tile["m"])
	var r: Rect2 = rect.grow(-3.0)
	var ctr: Vector2 = r.get_center()
	if m == -2:
		rrect(c, r, 12, Color(0.32, 0.34, 0.40), Color(0.16, 0.17, 0.22), 3)
		var rock := PackedVector2Array([
			ctr + Vector2(-r.size.x * 0.36, r.size.y * 0.34),
			ctr + Vector2(-r.size.x * 0.20, -r.size.y * 0.30),
			ctr + Vector2(r.size.x * 0.05, -r.size.y * 0.42),
			ctr + Vector2(r.size.x * 0.34, -r.size.y * 0.10),
			ctr + Vector2(r.size.x * 0.38, r.size.y * 0.34)])
		c.draw_polygon(rock, PackedColorArray([Color(0.48, 0.50, 0.58)]))
		c.draw_polygon(PackedVector2Array([
			ctr + Vector2(-r.size.x * 0.10, -r.size.y * 0.34),
			ctr + Vector2(r.size.x * 0.05, -r.size.y * 0.42),
			ctr + Vector2(r.size.x * 0.18, -r.size.y * 0.26),
			ctr + Vector2(r.size.x * 0.02, -r.size.y * 0.20)]),
			PackedColorArray([Color(0.95, 0.97, 1.0)]))
		c.draw_line(ctr + Vector2(-r.size.x * 0.12, r.size.y * 0.05),
			ctr + Vector2(r.size.x * 0.10, r.size.y * 0.28),
			Color(0.25, 0.26, 0.32), 4.0, true)
		return
	# Ground shades climb from meadow to bare rock with the tile's id.
	var tid: int = int(tile["id"])
	var home_y: int = int(tid / cols) if tid >= 0 else rows - 1
	var climb: float = 1.0 - float(home_y) / float(maxi(1, rows - 1))
	var ground: Color = Color(0.24, 0.52, 0.30).lerp(
		Color(0.42, 0.44, 0.52), climb * 0.75)
	if (tid + home_y) % 2 == 0:
		ground = ground.lightened(0.07)
	if linked:
		ground = ground.lerp(Color(0.55, 0.48, 0.20), 0.35)
	rrect(c, r, 12, ground, Color(0.10, 0.16, 0.12), 3)
	# Pine speckles on low tiles, scree dots up high.
	var seed_v: int = tid * 37 + 11
	for k in 3:
		var px: float = r.position.x + r.size.x * (0.18 + 0.30 * float((seed_v + k * 29) % 3))
		var py: float = r.position.y + r.size.y * (0.20 + 0.28 * float((seed_v + k * 17) % 3))
		if climb < 0.55:
			c.draw_polygon(PackedVector2Array([
				Vector2(px - 9, py + 12), Vector2(px + 9, py + 12),
				Vector2(px, py - 14)]),
				PackedColorArray([Color(0.12, 0.38, 0.20, 0.8)]))
		else:
			c.draw_circle(Vector2(px, py), 5.0, Color(0.80, 0.82, 0.88, 0.7))
	# The path itself: dark edging, sandy middle, gold when linked.
	var edge_col := Color(0.36, 0.24, 0.13)
	var sand: Color = Color(1.0, 0.80, 0.34) if linked else Color(0.88, 0.72, 0.48)
	var w_edge: float = r.size.x * 0.42
	var w_sand: float = r.size.x * 0.31
	for d in 4:
		if (m & int(DIR_BITS[d])) == 0:
			continue
		var dv: Vector2i = DIR_V[d]
		var end_p: Vector2 = ctr + Vector2(float(dv.x), float(dv.y)) * (r.size.x * 0.52)
		c.draw_line(ctr, end_p, edge_col, w_edge, true)
	c.draw_circle(ctr, w_edge * 0.5, edge_col)
	for d in 4:
		if (m & int(DIR_BITS[d])) == 0:
			continue
		var dv2: Vector2i = DIR_V[d]
		var end2: Vector2 = ctr + Vector2(float(dv2.x), float(dv2.y)) * (r.size.x * 0.52)
		c.draw_line(ctr, end2, sand, w_sand, true)
	c.draw_circle(ctr, w_sand * 0.5, sand)
	if linked:
		var pulse: float = 0.5 + 0.5 * sin(time_alive * 4.0 + ctr.x * 0.02)
		c.draw_circle(ctr, w_sand * 0.30, Color(1.0, 0.95, 0.60, 0.35 + 0.30 * pulse))
	# Footprint dashes along the trail.
	for d in 4:
		if (m & int(DIR_BITS[d])) == 0:
			continue
		var dv3: Vector2i = DIR_V[d]
		var step_v := Vector2(float(dv3.x), float(dv3.y))
		for s in 2:
			var fp: Vector2 = ctr + step_v * r.size.x * (0.20 + 0.20 * float(s)) \
				+ Vector2(step_v.y, step_v.x) * r.size.x * 0.07 * (1.0 if s == 0 else -1.0)
			c.draw_circle(fp, maxf(3.0, r.size.x * 0.035), Color(0.45, 0.32, 0.18, 0.8))
	if bool(tile["b"]):
		# Bridge: planks across the crossing.
		for s in range(-2, 3):
			var off: float = float(s) * r.size.x * 0.13
			c.draw_line(ctr + Vector2(off, -w_sand * 0.62),
				ctr + Vector2(off, w_sand * 0.62), Color(0.52, 0.36, 0.20), 5.0, true)
		c.draw_line(ctr + Vector2(-r.size.x * 0.34, -w_sand * 0.62),
			ctr + Vector2(r.size.x * 0.34, -w_sand * 0.62),
			Color(0.40, 0.27, 0.15), 5.0, true)
		c.draw_line(ctr + Vector2(-r.size.x * 0.34, w_sand * 0.62),
			ctr + Vector2(r.size.x * 0.34, w_sand * 0.62),
			Color(0.40, 0.27, 0.15), 5.0, true)
	var openings: int = 0
	for d in 4:
		if (m & int(DIR_BITS[d])) != 0:
			openings += 1
	if openings == 1:
		# Dead end: a little cairn of stacked stones.
		c.draw_circle(ctr + Vector2(0, 8), 11.0, Color(0.55, 0.56, 0.62))
		c.draw_circle(ctr + Vector2(0, -4), 8.0, Color(0.68, 0.69, 0.75))
		c.draw_circle(ctr + Vector2(0, -14), 5.5, Color(0.82, 0.83, 0.88))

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
	var board_w: float = cell * float(cols)
	var board_h: float = cell * float(rows)
	# Distant peaks and pines behind the board.
	for k in 3:
		var px: float = 720.0 * (0.16 + 0.34 * float(k))
		var ph: float = 140.0 + 50.0 * float(k % 2)
		c.draw_polygon(PackedVector2Array([
			Vector2(px - 190, origin.y + 60), Vector2(px + 190, origin.y + 60),
			Vector2(px, origin.y + 60 - ph)]),
			PackedColorArray([Color(0.16, 0.28, 0.44, 0.75)]))
		c.draw_polygon(PackedVector2Array([
			Vector2(px - 42, origin.y + 60 - ph + 52),
			Vector2(px + 42, origin.y + 60 - ph + 52),
			Vector2(px, origin.y + 60 - ph)]),
			PackedColorArray([Color(0.92, 0.95, 1.0, 0.9)]))
	# Goal card under the HUD.
	var bar := Rect2(28.0, 108.0, 720.0 - 56.0, 66.0)
	rrect(c, bar, 20, panel_col(), Color(1, 1, 1, 0.30), 2)
	dtext(c, PEAK_NAMES[(level - 1) % PEAK_NAMES.size()],
		Vector2(720.0 / 2.0, bar.get_center().y - 15.0), 31, accent())
	dtext(c, "Moves %d/%d  •  Par %d  •  Trail %d%%" \
		% [moves, move_limit, par, _trail_pct()],
		Vector2(720.0 / 2.0, bar.get_center().y + 19.0), 25, ink(), false)
	# Summit flag above the exit column, base-camp tent below entry.
	var exit_x: float = origin.x + (float(exit_col) + 0.5) * cell
	var entry_x: float = origin.x + (float(entry_col) + 0.5) * cell
	var flag_y: float = origin.y - 34.0
	c.draw_line(Vector2(exit_x, origin.y - 2), Vector2(exit_x, flag_y - 26),
		Color(0.95, 0.95, 0.95), 5.0, true)
	var wave: float = sin(time_alive * 6.0) * 4.0
	c.draw_polygon(PackedVector2Array([
		Vector2(exit_x, flag_y - 26), Vector2(exit_x + 46, flag_y - 15 + wave),
		Vector2(exit_x, flag_y - 4)]), PackedColorArray([Color(0.95, 0.30, 0.28)]))
	var summit_lbl := Vector2(clampf(exit_x + 118.0, 118.0, 720.0 - 118.0), flag_y - 12.0)
	rrect(c, Rect2(summit_lbl - Vector2(62, 19), Vector2(124, 38)), 19, Color(0.05, 0.10, 0.22, 0.88))
	dtext(c, "SUMMIT", summit_lbl, 25, Color(1.0, 0.88, 0.55))
	var camp_y: float = origin.y + board_h + 30.0
	c.draw_polygon(PackedVector2Array([
		Vector2(entry_x - 40, camp_y + 22), Vector2(entry_x + 40, camp_y + 22),
		Vector2(entry_x, camp_y - 24)]), PackedColorArray([Color(0.95, 0.55, 0.20)]))
	c.draw_polygon(PackedVector2Array([
		Vector2(entry_x - 13, camp_y + 22), Vector2(entry_x + 13, camp_y + 22),
		Vector2(entry_x, camp_y - 6)]), PackedColorArray([Color(0.35, 0.20, 0.10)]))
	var camp_lbl := Vector2(clampf(entry_x + 118.0, 118.0, 720.0 - 118.0), camp_y + 2.0)
	rrect(c, Rect2(camp_lbl - Vector2(72, 19), Vector2(144, 38)), 19, Color(0.05, 0.10, 0.22, 0.88))
	dtext(c, "BASE CAMP", camp_lbl, 25, Color(0.75, 1.0, 0.82))
	# Wooden frame + recess.
	var frame := Rect2(origin - Vector2(20, 20), Vector2(board_w + 40, board_h + 40))
	rrect(c, frame, 26, Color(0.30, 0.20, 0.12), Color(0.55, 0.38, 0.22), 3)
	rrect(c, Rect2(origin - Vector2(6, 6), Vector2(board_w + 12, board_h + 12)),
		16, Color(0.08, 0.14, 0.12))
	var st: Dictionary = _trail_state(board, entry_col, exit_col)
	var linked: Dictionary = st["linked"]
	var anim_to: int = int(anim["to"]) if not anim.is_empty() else -1
	for i in cols * rows:
		var tile: Dictionary = board[i]
		var m: int = int(tile["m"])
		if m == -1:
			var gr: Rect2 = _cell_rect(i).grow(-3.0)
			rrect(c, gr, 12, Color(0.10, 0.18, 0.16), Color(1, 1, 1, 0.22), 2)
			var pulse: float = 0.5 + 0.5 * sin(time_alive * 3.0)
			c.draw_arc(_center(i), cell * (0.20 + 0.05 * pulse), 0, TAU, 28,
				Color(1.0, 0.88, 0.55, 0.35 + 0.30 * pulse), 3.5, true)
			continue
		if i == anim_to:
			continue
		_draw_tile(c, _cell_rect(i), tile, linked.has(i))
		if anim.is_empty() and m > 0:
			var pp: Vector2i = _pos_of(i)
			var gp: Vector2i = _pos_of(gap)
			if absi(pp.x - gp.x) + absi(pp.y - gp.y) == 1:
				var a: float = 0.35 + 0.25 * sin(time_alive * 4.0)
				rrect(c, _cell_rect(i).grow(-4.0), 12, Color(1, 1, 1, 0.05),
					Color(1, 1, 1, a), 3)
		if i == hint_cell and hint_timer > 0.0:
			var ha: float = 0.55 + 0.45 * sin(time_alive * 9.0)
			rrect(c, _cell_rect(i).grow(-2.0), 13, Color(accent2(), 0.18),
				Color(accent2(), ha), 6)
	if not anim.is_empty():
		var t: float = clampf(float(anim["t"]), 0.0, 1.0)
		var eased: float = t * t * (3.0 - 2.0 * t)
		var pos: Vector2 = _center(int(anim["from"])).lerp(
			_center(int(anim["to"])), eased)
		_draw_tile(c, Rect2(pos - Vector2(cell, cell) / 2.0, Vector2(cell, cell)),
			anim["tile"], linked.has(int(anim["to"])))
	# Buttons.
	var can_undo: bool = not history.is_empty()
	rrect(c, undo_rect, 24, Color(0.22, 0.38, 0.52) if can_undo
		else Color(0.20, 0.24, 0.32), Color(1, 1, 1, 0.55), 2)
	dtext(c, "↩ Undo", undo_rect.get_center(), 34,
		Color(1, 1, 1, 1.0 if can_undo else 0.55))
	var can_hint: bool = hints_left > 0
	rrect(c, hint_rect, 24, Color(0.52, 0.36, 0.14) if can_hint
		else Color(0.20, 0.24, 0.32), Color(1, 1, 1, 0.55), 2)
	dtext(c, "Hint ×%d" % hints_left, hint_rect.get_center(), 34,
		Color(1, 1, 1, 1.0 if can_hint else 0.55))
	rrect(c, new_rect, 24, Color(0.16, 0.44, 0.30), Color(1, 1, 1, 0.55), 2)
	dtext(c, "New trail", new_rect.get_center(), 32, ink())
	var ly: float = undo_rect.position.y + 120.0
	dtext(c, "Gold trail = linked from base camp",
		Vector2(720.0 / 2.0, ly), 26, Color(1.0, 0.86, 0.58), false)
	if move_limit - moves <= 6 and state == ST_PLAYING:
		dtext(c, "%d moves left!" % (move_limit - moves),
			Vector2(720.0 / 2.0, ly + 40.0), 28, Color(1.0, 0.62, 0.55))
	c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

func selftest_step(i: int) -> void:
	# Bot: reverse the recorded scramble one slide every 5 steps,
	# with one honest detour early on (the solution stack absorbs
	# it, then the bot walks it back). Wins well inside 240 steps.
	if i % 5 != 0 or not anim.is_empty() or solution.is_empty():
		return
	if i == 25 and not bot_detoured:
		bot_detoured = true
		var top0: Dictionary = solution[solution.size() - 1]
		var gp: Vector2i = _pos_of(gap)
		for d in 4:
			var p: Vector2i = gp + (DIR_V[d] as Vector2i)
			if p.x < 0 or p.y < 0 or p.x >= cols or p.y >= rows:
				continue
			var ci: int = _idx(p)
			if ci != int(top0["from"]) and _mask_at(board, ci) > 0:
				_slide(ci, gap)
				return
	var mv: Dictionary = solution[solution.size() - 1]
	_slide(int(mv["from"]), int(mv["to"]))

# Menu motif (extracted verbatim from core draw_menu_art, "mountaintrail" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	# twin peaks, winding gold trail, summit flag, base-camp tent
	var mtr_peak := PackedVector2Array([center + Vector2(-118, 96),
		center + Vector2(-18, -104), center + Vector2(82, 96)])
	c.draw_polygon(mtr_peak, PackedColorArray([Color(0.30, 0.40, 0.58)]))
	var mtr_peak2 := PackedVector2Array([center + Vector2(6, 96),
		center + Vector2(78, -62), center + Vector2(124, 96)])
	c.draw_polygon(mtr_peak2, PackedColorArray([Color(0.22, 0.34, 0.50)]))
	c.draw_polygon(PackedVector2Array([center + Vector2(-46, -48),
		center + Vector2(-18, -104), center + Vector2(10, -48),
		center + Vector2(-6, -62), center + Vector2(-18, -46),
		center + Vector2(-32, -62)]),
		PackedColorArray([Color(0.95, 0.97, 1.0)]))
	c.draw_polygon(PackedVector2Array([center + Vector2(56, -24),
		center + Vector2(78, -62), center + Vector2(100, -24),
		center + Vector2(78, -36)]),
		PackedColorArray([Color(0.90, 0.94, 1.0)]))
	var mtr_trail: Array = [Vector2(-84, 92), Vector2(-52, 58),
		Vector2(-78, 26), Vector2(-38, -2), Vector2(-58, -34),
		Vector2(-30, -66), Vector2(-18, -92)]
	for mtr_i in mtr_trail.size() - 1:
		var mtr_a: Vector2 = center + (mtr_trail[mtr_i] as Vector2)
		var mtr_b: Vector2 = center + (mtr_trail[mtr_i + 1] as Vector2)
		c.draw_line(mtr_a, mtr_b, Color(0.36, 0.24, 0.13), 17.0, true)
		c.draw_line(mtr_a, mtr_b, Color(1.0, 0.80, 0.34), 11.0, true)
	for mtr_i in mtr_trail.size():
		var mtr_p: Vector2 = center + (mtr_trail[mtr_i] as Vector2)
		c.draw_circle(mtr_p, 4.0, Color(0.45, 0.32, 0.18))
	var mtr_flag: Vector2 = center + Vector2(-18, -104)
	c.draw_line(mtr_flag, mtr_flag + Vector2(0, -34), Color.WHITE, 5.0, true)
	var mtr_wave: float = sin(time_alive * 6.0) * 4.0
	c.draw_polygon(PackedVector2Array([mtr_flag + Vector2(0, -34),
		mtr_flag + Vector2(44, -24 + mtr_wave), mtr_flag + Vector2(0, -13)]),
		PackedColorArray([Color(0.95, 0.30, 0.28)]))
	var mtr_tent: Vector2 = center + Vector2(-84, 96)
	c.draw_polygon(PackedVector2Array([mtr_tent + Vector2(-36, 14),
		mtr_tent + Vector2(36, 14), mtr_tent + Vector2(0, -30)]),
		PackedColorArray([Color(0.95, 0.55, 0.20)]))
	c.draw_polygon(PackedVector2Array([mtr_tent + Vector2(-12, 14),
		mtr_tent + Vector2(12, 14), mtr_tent + Vector2(0, -10)]),
		PackedColorArray([Color(0.35, 0.20, 0.10)]))
	for mtr_i in 3:
		var mtr_tx: float = 52.0 + float(mtr_i) * 30.0
		var mtr_ty: float = 96.0 - float(mtr_i % 2) * 16.0
		c.draw_polygon(PackedVector2Array([
			center + Vector2(mtr_tx - 15, mtr_ty),
			center + Vector2(mtr_tx + 15, mtr_ty),
			center + Vector2(mtr_tx, mtr_ty - 42)]),
			PackedColorArray([accent2().darkened(0.25)]))
	c.draw_circle(center + Vector2(96, -96), 20.0,
		Color(1.0, 0.85, 0.45))
	c.draw_polygon(star_points(center + Vector2(-104, -92), 15, 7),
		PackedColorArray([accent()]))
