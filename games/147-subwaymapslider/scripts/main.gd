# Subway Map Slider — sliding station tiles on a city map. Every
# tile carries coloured line segments (crimson, blue, green), and
# tiles where two lines cross are interchange stations with a
# double ring. There is no picture to copy and station order does
# not matter: you win the moment all three lines run continuously
# between their two terminals, by any route. The stretch of each
# line already linked to a terminal glows live. Boards are built
# solved (three routed lines, interchanges where they cross) and
# then scrambled backwards with legal slides, so a reconnecting
# route always exists.
extends "res://scripts/core.gd"

const DIR_BITS: Array = [1, 2, 4, 8]               # N E S W
const DIR_V: Array = [Vector2i(0, -1), Vector2i(1, 0),
	Vector2i(0, 1), Vector2i(-1, 0)]
const DIR_OPP: Array = [2, 3, 0, 1]
const LINE_NAMES: Array[String] = ["Crimson", "Harbour", "Park"]
const LINE_LETTERS: Array[String] = ["C", "H", "P"]
const DISTRICTS: Array[String] = ["Old Town", "Riverside",
	"University", "Market Square", "Botanic Quarter", "Airport Road"]

var cols: int = 5
var rows: int = 6
var board: Array = []        # dicts {segs: {line: mask}, id, kind}
var gaps: Array = []         # cell indices of the empty slots
var terminals: Array = []    # per line {a_cell, a_side, b_cell, b_side}
var moves: int = 0
var move_limit: int = 90
var par: int = 28
var history: Array = []
var solution: Array = []     # stack of moves back to a solved map
var anim: Dictionary = {}
var cell: float = 110.0
var origin := Vector2.ZERO
var undo_rect := Rect2()
var hint_rect := Rect2()
var new_rect := Rect2()
var hints_left: int = 3
var hint_cell: int = -1
var hint_timer: float = 0.0
var best_linked: int = 0
var lines_done_paid: Dictionary = {}
var seed_offset: int = 0
var press_idx: int = -1
var press_pos := Vector2.ZERO
var swipe_done: bool = false

func game_config() -> Dictionary:
	return {
		"title": "Subway Map\nSlider",
		"subtitle": "Reconnect all three lines.",
		"howto": "Tap a station tile next to an empty slot to slide it in. Every tile carries coloured line segments — crimson, harbour blue and park green. Tiles with a double ring are interchanges, where two lines cross on one tile.\n\nThere is no picture to copy and station order does not matter. You win the moment each of the three lines runs continuously between its two lettered terminals, by any route you can build. The stretch of a line already linked to a terminal glows, so you can see how far each line reaches.\n\nBigger maps and a second empty slot arrive on later levels. Undo is unlimited at 5 points a use and refunds the move. Hint (three per map, 25 points) lights the next slide, and beating par earns a bonus. Finish before your moves run out!",
		"hint": "Slide tiles — link each line",
		"motif": "subwaymap",
		"has_levels": true,
		"bg_top": Color(0.075, 0.110, 0.200), "bg_bot": Color(0.043, 0.063, 0.125),
		"accent": Color(0.980, 0.780, 0.300), "accent2": Color(0.310, 0.780, 0.950),
		"panel": Color(0.063, 0.094, 0.180, 0.94),
	}

func _line_color(line: int) -> Color:
	match line:
		0:
			return Color(0.905, 0.180, 0.255)
		1:
			return Color(0.145, 0.455, 0.940)
		_:
			return Color(0.075, 0.690, 0.360)

func _layout() -> void:
	cell = minf(612.0 / float(cols), 660.0 / float(rows))
	origin = Vector2((base_w() - cell * float(cols)) / 2.0, 248.0)
	var by: float = origin.y + cell * float(rows) + 68.0
	undo_rect = Rect2(36.0, by, 196.0, 86.0)
	hint_rect = Rect2(base_w() / 2.0 - 98.0, by, 196.0, 86.0)
	new_rect = Rect2(base_w() - 232.0, by, 196.0, 86.0)

func _pos_of(i: int) -> Vector2i:
	return Vector2i(i % cols, int(i / cols))

func _idx(p: Vector2i) -> int:
	return p.y * cols + p.x

func _cell_rect(i: int) -> Rect2:
	var p: Vector2i = _pos_of(i)
	return Rect2(origin + Vector2(float(p.x) * cell, float(p.y) * cell),
		Vector2(cell, cell))

func _center(i: int) -> Vector2:
	return _cell_rect(i).get_center()

func _mask_at(b: Array, i: int, line: int) -> int:
	var segs: Dictionary = (b[i] as Dictionary)["segs"]
	return int(segs.get(line, 0))

# BFS along one colour from both terminals. Returns the linked sets
# from each end and whether the line is continuous end to end.
func _line_state(b: Array, line: int) -> Dictionary:
	var term: Dictionary = terminals[line]
	var linked_a: Dictionary = _linked_from(b, line,
		int(term["a_cell"]), int(term["a_side"]))
	var linked_b: Dictionary = _linked_from(b, line,
		int(term["b_cell"]), int(term["b_side"]))
	var done: bool = linked_a.has(int(term["b_cell"])) and \
		(_mask_at(b, int(term["b_cell"]), line) & \
		int(DIR_BITS[int(term["b_side"])])) != 0
	return {"a": linked_a, "b": linked_b, "done": done}

func _linked_from(b: Array, line: int, start: int, side: int) -> Dictionary:
	var linked: Dictionary = {}
	if (_mask_at(b, start, line) & int(DIR_BITS[side])) == 0:
		return linked
	linked[start] = true
	var stack: Array = [start]
	while not stack.is_empty():
		var cur: int = int(stack.pop_back())
		var cp: Vector2i = _pos_of(cur)
		var m: int = _mask_at(b, cur, line)
		for d in 4:
			if (m & int(DIR_BITS[d])) == 0:
				continue
			var np: Vector2i = cp + (DIR_V[d] as Vector2i)
			if np.x < 0 or np.y < 0 or np.x >= cols or np.y >= rows:
				continue
			var ni: int = _idx(np)
			if linked.has(ni):
				continue
			if (_mask_at(b, ni, line) & int(DIR_BITS[int(DIR_OPP[d])])) != 0:
				linked[ni] = true
				stack.append(ni)
	return linked

func _lines_done(b: Array) -> int:
	var n: int = 0
	for line in 3:
		if bool(_line_state(b, line)["done"]):
			n += 1
	return n

func _linked_total(b: Array) -> int:
	var n: int = 0
	for line in 3:
		var st: Dictionary = _line_state(b, line)
		var both: Dictionary = {}
		for k in (st["a"] as Dictionary).keys():
			both[k] = true
		for k in (st["b"] as Dictionary).keys():
			both[k] = true
		n += both.size()
	return n

func reset_game() -> void:
	if level <= 4:
		cols = 5
		rows = 6
	else:
		cols = 6
		rows = 7
	_layout()
	var gap_count: int = 1 if level <= 4 else 2
	var target_len: int = 20 + mini(level, 9) * 3
	var best: Dictionary = {}
	var best_rank: int = -1000000
	for attempt in 20:
		var result: Dictionary = _scramble(target_len, gap_count, attempt)
		if result.is_empty():
			continue
		var rank: int = int(result["rank"])
		if rank > best_rank:
			best_rank = rank
			best = result
	board = best["board"]
	gaps = best["gaps"]
	terminals = best["terminals"]
	solution = best["solution"]
	par = solution.size()
	move_limit = par + 70 + level * 6
	moves = 0
	history.clear()
	anim.clear()
	hints_left = 3
	hint_cell = -1
	hint_timer = 0.0
	press_idx = -1
	lines_done_paid.clear()
	for line in 3:
		if bool(_line_state(board, line)["done"]):
			lines_done_paid[line] = true
	best_linked = _linked_total(board)

# Build a solved map: route three lines between their terminals
# (crossing each other at interchange tiles, never sharing a track
# edge), fill spare tiles, take the gap(s) from spare cells, then
# scramble with legal slides. Reverse-scrambling guarantees the
# three lines can always be reconnected.
func _scramble(target_len: int, gap_count: int, attempt: int) -> Dictionary:
	var r := RandomNumberGenerator.new()
	r.seed = 14703 + level * 104729 + attempt * 7919 + seed_offset * 31337
	var terms: Array = _make_terminals(r)
	if terms.is_empty():
		return {}
	var cross_cost: float = 3.0 if level <= 2 else (1.6 if level <= 4 else 0.9)
	var used_cell: Dictionary = {}   # cell -> first line through it
	var used_edge: Dictionary = {}   # "a_b" -> true
	var paths: Dictionary = {}       # line -> Array of cells
	var order: Array = [0, 1, 2]
	for _si in range(order.size() - 1, 0, -1):
		var _sj: int = r.randi_range(0, _si)
		var _stmp = order[_si]
		order[_si] = order[_sj]
		order[_sj] = _stmp
	for li_v in order:
		var li: int = int(li_v)
		var term: Dictionary = terms[li]
		var path: Array = _route(r, int(term["a_cell"]), int(term["b_cell"]),
			li, used_cell, used_edge, cross_cost)
		if path.is_empty():
			return {}
		paths[li] = path
		for c_v in path:
			var c: int = int(c_v)
			if not used_cell.has(c):
				used_cell[c] = li
		for k in range(1, path.size()):
			used_edge[_edge_key(int(path[k - 1]), int(path[k]))] = true
	# Tiles from the routed lines.
	var tiles: Dictionary = {}       # cell -> segs dict
	for li in 3:
		var term2: Dictionary = terms[li]
		var path2: Array = paths[li]
		for k in path2.size():
			var c2: int = int(path2[k])
			var m: int = 0
			if k == 0:
				m |= int(DIR_BITS[int(term2["a_side"])])
			else:
				m |= _bit_toward(c2, int(path2[k - 1]))
			if k == path2.size() - 1:
				m |= int(DIR_BITS[int(term2["b_side"])])
			else:
				m |= _bit_toward(c2, int(path2[k + 1]))
			if not tiles.has(c2):
				tiles[c2] = {}
			var segs: Dictionary = tiles[c2]
			segs[li] = m
			tiles[c2] = segs
	var interchanges: int = 0
	for c_v in tiles.keys():
		if (tiles[c_v] as Dictionary).size() >= 2:
			interchanges += 1
	# Board: line tiles, spare segment tiles and plaza tiles.
	var b: Array = []
	var off_path: Array = []
	var spare_masks: Array = [5, 10, 3, 6, 12, 9, 7, 11, 13, 14, 5, 10]
	for i in cols * rows:
		if tiles.has(i):
			b.append({"segs": (tiles[i] as Dictionary).duplicate(),
				"id": i, "kind": 0})
		else:
			off_path.append(i)
			if r.randf() < 0.55:
				var segs2: Dictionary = {}
				segs2[r.randi_range(0, 2)] = \
					int(spare_masks[r.randi_range(0, spare_masks.size() - 1)])
				b.append({"segs": segs2, "id": i, "kind": 1})
			else:
				b.append({"segs": {}, "id": i, "kind": 2})
	if off_path.size() < gap_count + 2:
		return {}
	for _si in range(off_path.size() - 1, 0, -1):
		var _sj: int = r.randi_range(0, _si)
		var _stmp = off_path[_si]
		off_path[_si] = off_path[_sj]
		off_path[_sj] = _stmp
	var gap_cells: Array = []
	for k in gap_count:
		var g: int = int(off_path[k])
		gap_cells.append(g)
		b[g] = {"segs": {}, "id": -1, "kind": 3}
	# Scramble with legal slides (never straight back), going a
	# little past the target until no line is left complete.
	var saved_terms: Array = terminals
	terminals = terms
	var scramble_moves: Array = []
	var last_from: int = -1
	var last_to: int = -1
	var guard: int = 0
	while guard < 900:
		guard += 1
		if scramble_moves.size() >= target_len and _lines_done(b) == 0:
			break
		if scramble_moves.size() >= target_len + 18:
			break
		var cand: Array = []
		for g_v in gap_cells:
			var g2: int = int(g_v)
			var gp: Vector2i = _pos_of(g2)
			for d in 4:
				var np: Vector2i = gp + (DIR_V[d] as Vector2i)
				if np.x < 0 or np.y < 0 or np.x >= cols or np.y >= rows:
					continue
				var ci: int = _idx(np)
				if ci == last_to and g2 == last_from:
					continue
				cand.append([ci, g2])
		if cand.is_empty():
			break
		var pick: Array = cand[r.randi_range(0, cand.size() - 1)]
		var from: int = int(pick[0])
		var to: int = int(pick[1])
		b[to] = b[from]
		b[from] = {"segs": {}, "id": -1, "kind": 3}
		gap_cells[gap_cells.find(to)] = from
		scramble_moves.append({"from": from, "to": to})
		last_from = from
		last_to = to
	var done_count: int = _lines_done(b)
	var linked: int = _linked_total(b)
	terminals = saved_terms
	var displaced: int = 0
	for i in cols * rows:
		var tid: int = int((b[i] as Dictionary)["id"])
		if tid >= 0 and tid != i:
			displaced += 1
	var sol: Array = []
	for mv in scramble_moves:
		sol.append({"from": mv["to"], "to": mv["from"]})
	var rank: int = displaced * 4 + interchanges * 18 - linked * 3 \
		- done_count * 500
	return {"board": b, "gaps": gap_cells, "terminals": terms,
		"solution": sol, "rank": rank}

func _edge_key(a: int, b: int) -> String:
	return "%d_%d" % [mini(a, b), maxi(a, b)]

func _bit_toward(from_cell: int, to_cell: int) -> int:
	var d: Vector2i = _pos_of(to_cell) - _pos_of(from_cell)
	for k in 4:
		if (DIR_V[k] as Vector2i) == d:
			return int(DIR_BITS[k])
	return 0

# Terminal pairs: crimson west-east, harbour north-south, park a
# corner pairing. All six terminal cells must be distinct.
func _make_terminals(r: RandomNumberGenerator) -> Array:
	for tries in 40:
		var park_pair: Array = [[3, 0], [1, 2], [0, 1], [2, 3],
			[3, 2], [1, 0]][r.randi_range(0, 5)]
		var specs: Array = [
			[3, r.randi_range(0, rows - 1), 1, r.randi_range(0, rows - 1)],
			[0, r.randi_range(0, cols - 1), 2, r.randi_range(0, cols - 1)],
			[int(park_pair[0]), _term_pos(r, int(park_pair[0])),
				int(park_pair[1]), _term_pos(r, int(park_pair[1]))]]
		var terms: Array = []
		var seen: Dictionary = {}
		var ok: bool = true
		for spec_v in specs:
			var spec: Array = spec_v
			var a_cell: int = _term_cell(int(spec[0]), int(spec[1]))
			var b_cell: int = _term_cell(int(spec[2]), int(spec[3]))
			if seen.has(a_cell) or seen.has(b_cell) or a_cell == b_cell:
				ok = false
				break
			seen[a_cell] = true
			seen[b_cell] = true
			terms.append({"a_cell": a_cell, "a_side": int(spec[0]),
				"b_cell": b_cell, "b_side": int(spec[2])})
		if ok:
			return terms
	return []

func _term_pos(r: RandomNumberGenerator, side: int) -> int:
	if side == 0 or side == 2:
		return r.randi_range(0, cols - 1)
	return r.randi_range(0, rows - 1)

func _term_cell(side: int, pos: int) -> int:
	match side:
		0:
			return _idx(Vector2i(pos, 0))
		2:
			return _idx(Vector2i(pos, rows - 1))
		3:
			return _idx(Vector2i(0, pos))
		_:
			return _idx(Vector2i(cols - 1, pos))

# Dijkstra route for one line. Crossing another line's tile costs
# extra (that makes an interchange), sharing its track edge costs
# a fortune, turns cost a little, jitter keeps routes varied.
func _route(r: RandomNumberGenerator, start: int, goal: int, line: int,
		used_cell: Dictionary, used_edge: Dictionary,
		cross_cost: float) -> Array:
	var dist: Dictionary = {}
	var prev: Dictionary = {}
	var open: Array = [[0.0, start, 4]]
	dist[start * 5 + 4] = 0.0
	while not open.is_empty():
		var best_i: int = 0
		for i in range(1, open.size()):
			if float((open[i] as Array)[0]) < float((open[best_i] as Array)[0]):
				best_i = i
		var node: Array = open[best_i]
		open.remove_at(best_i)
		var cost: float = float(node[0])
		var cur: int = int(node[1])
		var dir_in: int = int(node[2])
		if cost > float(dist.get(cur * 5 + dir_in, 1e9)):
			continue
		if cur == goal:
			break
		var cp: Vector2i = _pos_of(cur)
		for d in 4:
			if dir_in != 4 and d == int(DIR_OPP[dir_in]):
				continue
			var np: Vector2i = cp + (DIR_V[d] as Vector2i)
			if np.x < 0 or np.y < 0 or np.x >= cols or np.y >= rows:
				continue
			var ni: int = _idx(np)
			var c: float = cost + 1.0 + r.randf() * 0.9
			if dir_in != 4 and d != dir_in:
				c += 0.35
			if used_cell.has(ni) and int(used_cell[ni]) != line:
				c += cross_cost
			if used_edge.has(_edge_key(cur, ni)):
				c += 100.0
			var key: int = ni * 5 + d
			if c < float(dist.get(key, 1e9)):
				dist[key] = c
				prev[key] = cur * 5 + dir_in
				open.append([c, ni, d])
	var best_key: int = -1
	var best_cost: float = 1e9
	for d in 5:
		var key2: int = goal * 5 + d
		if float(dist.get(key2, 1e9)) < best_cost:
			best_cost = float(dist.get(key2, 1e9))
			best_key = key2
	if best_key < 0 or best_cost >= 1e8:
		return []
	var path: Array = []
	var key3: int = best_key
	while true:
		path.append(int(key3 / 5))
		if not prev.has(key3):
			break
		key3 = int(prev[key3])
	path.reverse()
	if path.is_empty() or int(path[0]) != start:
		return []
	return path

func _slide(from: int, to: int, is_undo: bool = false) -> bool:
	if not anim.is_empty():
		return false
	if from < 0 or from >= cols * rows or not gaps.has(to):
		return false
	if int((board[from] as Dictionary)["kind"]) == 3:
		return false
	var fp: Vector2i = _pos_of(from)
	var tp: Vector2i = _pos_of(to)
	if absi(fp.x - tp.x) + absi(fp.y - tp.y) != 1:
		return false
	var tile: Dictionary = board[from]
	board[to] = tile
	board[from] = {"segs": {}, "id": -1, "kind": 3}
	gaps[gaps.find(to)] = from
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
		history.append({"from": from, "to": to})
		_update_hud()
		sfx("bounce", 0.92)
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
	hint_timer = 1.8
	score = maxi(0, score - 25)
	_update_hud()
	popup(_center(hint_cell) + Vector2(0, -cell * 0.58),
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
		popup(Vector2(base_w() / 2.0, origin.y + cell * float(rows) + 36.0),
			"A fresh map!", accent())
		return
	var gx: int = int(floor((pos.x - origin.x) / cell))
	var gy: int = int(floor((pos.y - origin.y) / cell))
	if gx < 0 or gx >= cols or gy < 0 or gy >= rows:
		return
	press_idx = gy * cols + gx
	if gaps.has(press_idx):
		sfx("tap", 0.55)
		return
	var pp: Vector2i = _pos_of(press_idx)
	for g_v in gaps:
		var gp: Vector2i = _pos_of(int(g_v))
		if absi(pp.x - gp.x) + absi(pp.y - gp.y) == 1:
			if _slide(press_idx, int(g_v)):
				swipe_done = true
			return
	sfx("tap", 0.65)
	do_shake(2.0)

func drag(pos: Vector2, _rel: Vector2) -> void:
	pos -= _scene_off()  # Patch Pass 4 viewport
	if swipe_done or press_idx < 0:
		return
	if int((board[press_idx] as Dictionary)["kind"]) == 3:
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
	anim["t"] = float(anim["t"]) + delta / 0.15
	if float(anim["t"]) >= 1.0:
		anim.clear()
		_after_slide()

func _after_slide() -> void:
	if state != ST_PLAYING:
		return
	var done_now: int = 0
	for line in 3:
		if bool(_line_state(board, line)["done"]):
			done_now += 1
			if not lines_done_paid.has(line):
				lines_done_paid[line] = true
				var term: Dictionary = terminals[line]
				add_score(200, _center(int(term["a_cell"])) +
					Vector2(0, -cell * 0.58), _line_color(line).lightened(0.35))
				popup(Vector2(base_w() / 2.0, origin.y + cell * float(rows) + 36.0),
					"%s line connected!" % LINE_NAMES[line],
					_line_color(line).lightened(0.4))
				burst(_center(int(term["a_cell"])), _line_color(line), 22, 280.0)
				burst(_center(int(term["b_cell"])), _line_color(line), 22, 280.0)
				sfx("success", 1.0 + float(line) * 0.08)
				buzz(30)
	if done_now == 3:
		var left: int = maxi(0, move_limit - moves)
		var par_bonus: int = mini(500, maxi(0, par - moves) * 20)
		add_score(600 + left * 5 + par_bonus,
			Vector2(base_w() / 2.0, origin.y + cell * float(rows) + 36.0), accent())
		for line2 in 3:
			burst(Vector2(base_w() * (0.28 + 0.22 * float(line2)), origin.y + 60.0),
				_line_color(line2), 30, 340.0)
		sfx("levelup", 1.0)
		game_over(true, "%s map complete in %d moves (par %d). All three lines run!" %
			[DISTRICTS[(level - 1) % DISTRICTS.size()], moves, par])
		return
	var linked: int = _linked_total(board)
	if linked > best_linked:
		add_score(10 * (linked - best_linked))
		best_linked = linked
	# Patch 12: no flat +5 per slide — slide/undo cycled it forever
	# (undo refunds the move and its own slide re-paid the +5).
	if moves >= move_limit:
		game_over(false, "Out of moves — %d of 3 lines connected. Follow the glow from each terminal!" % done_now)

func hud_text() -> String:
	return "Lv %d Lines %d/3" % [level, _lines_done(board)]

# ------------------------------------------------------------ drawing
func _draw_tile(c: Control, rect: Rect2, tile: Dictionary,
		states: Array, slot: int) -> void:
	var r: Rect2 = rect.grow(-3.0)
	var ctr: Vector2 = r.get_center()
	var kind: int = int(tile["kind"])
	var tid: int = int(tile["id"])
	# Paper map tile, faint city blocks in the corners.
	var paper := Color(0.965, 0.945, 0.880)
	if tid >= 0 and (tid % cols + int(tid / cols)) % 2 == 0:
		paper = paper.darkened(0.035)
	rrect(c, Rect2(r.position + Vector2(0, 4), r.size), 12,
		Color(0, 0, 0, 0.35))
	rrect(c, r, 12, paper, Color(0.55, 0.52, 0.44), 2)
	if tid >= 0:
		for k in 3:
			var bx: float = r.position.x + r.size.x * \
				(0.10 + 0.30 * float((tid * 7 + k * 11) % 3))
			var by: float = r.position.y + r.size.y * \
				(0.10 + 0.32 * float((tid * 13 + k * 7) % 3))
			rrect(c, Rect2(bx, by, r.size.x * 0.16, r.size.y * 0.13), 3,
				Color(0.82, 0.80, 0.72, 0.55))
	if kind == 2:
		# Plaza tile: a little park with trees and a bench.
		c.draw_circle(ctr, r.size.x * 0.30, Color(0.62, 0.84, 0.58))
		c.draw_arc(ctr, r.size.x * 0.30, 0, TAU, 30,
			Color(0.36, 0.62, 0.36), 3.0, true)
		for k in 3:
			var tp: Vector2 = ctr + Vector2(
				sin(float(tid * 3 + k * 5) * 1.9) * r.size.x * 0.17,
				cos(float(tid * 5 + k * 7) * 1.6) * r.size.x * 0.16)
			c.draw_line(tp + Vector2(0, r.size.x * 0.07), tp,
				Color(0.42, 0.30, 0.18), 4.0, true)
			c.draw_circle(tp + Vector2(0, -r.size.x * 0.05),
				r.size.x * 0.085, Color(0.20, 0.58, 0.30))
			c.draw_circle(tp + Vector2(-r.size.x * 0.03, -r.size.x * 0.09),
				r.size.x * 0.05, Color(0.34, 0.72, 0.40))
		return
	var segs: Dictionary = tile["segs"]
	if segs.is_empty():
		return
	var w_line: float = r.size.x * 0.21
	# Segments first (white casing, then colour; linked stretches
	# get a bright core so progress reads at a glance).
	for line_v in segs.keys():
		var line: int = int(line_v)
		var m: int = int(segs[line_v])
		var linked: bool = false
		var done: bool = false
		if slot >= 0:
			var st: Dictionary = states[line]
			linked = (st["a"] as Dictionary).has(slot) or \
				(st["b"] as Dictionary).has(slot)
			done = bool(st["done"])
		var colr: Color = _line_color(line)
		if not linked:
			colr = colr.lerp(Color(0.55, 0.53, 0.50), 0.28)
		for d in 4:
			if (m & int(DIR_BITS[d])) == 0:
				continue
			var dv: Vector2i = DIR_V[d]
			var end_p: Vector2 = ctr + Vector2(float(dv.x), float(dv.y)) \
				* (r.size.x * 0.52)
			c.draw_line(ctr, end_p, Color(1, 1, 1), w_line + 7.0, true)
		c.draw_circle(ctr, (w_line + 7.0) * 0.5, Color(1, 1, 1))
		for d in 4:
			if (m & int(DIR_BITS[d])) == 0:
				continue
			var dv2: Vector2i = DIR_V[d]
			var end2: Vector2 = ctr + Vector2(float(dv2.x), float(dv2.y)) \
				* (r.size.x * 0.52)
			c.draw_line(ctr, end2, colr, w_line, true)
		c.draw_circle(ctr, w_line * 0.5, colr)
		if linked:
			var pulse: float = 0.55 + 0.35 * sin(time_alive * 4.5 \
				+ float(line) * 1.7)
			var core_col := Color(1, 1, 1, pulse if done else pulse * 0.75)
			for d in 4:
				if (m & int(DIR_BITS[d])) == 0:
					continue
				var dv3: Vector2i = DIR_V[d]
				var end3: Vector2 = ctr + Vector2(float(dv3.x), float(dv3.y)) \
					* (r.size.x * 0.52)
				c.draw_line(ctr, end3, core_col, w_line * 0.34, true)
			c.draw_circle(ctr, w_line * 0.17, core_col)
	# Station roundel; interchanges get the double ring.
	var interchange: bool = segs.size() >= 2
	var rr: float = r.size.x * (0.175 if interchange else 0.115)
	c.draw_circle(ctr, rr, Color(1, 1, 1))
	c.draw_arc(ctr, rr, 0, TAU, 32, Color(0.13, 0.14, 0.20), 4.5, true)
	if interchange:
		c.draw_arc(ctr, rr * 0.62, 0, TAU, 28, Color(0.13, 0.14, 0.20), 3.5, true)
		c.draw_circle(ctr, rr * 0.20, Color(0.13, 0.14, 0.20))

func _terminal_pos(line: int, which: String) -> Vector2:
	var term: Dictionary = terminals[line]
	var side: int = int(term[which + "_side"])
	var ctr: Vector2 = _center(int(term[which + "_cell"]))
	var dv: Vector2i = DIR_V[side]
	return ctr + Vector2(float(dv.x), float(dv.y)) * (cell * 0.5 + 27.0)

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
	var board_w: float = cell * float(cols)
	var board_h: float = cell * float(rows)
	var states: Array = []
	for line in 3:
		states.append(_line_state(board, line))
	# Goal card: district, moves, and the three line chips.
	var bar := Rect2(28.0, 104.0, base_w() - 56.0, 88.0)
	rrect(c, bar, 20, panel_col(), Color(1, 1, 1, 0.30), 2)
	dtext(c, "Lv %d %s  •  Moves %d/%d  •  Par %d" %
		[level, DISTRICTS[(level - 1) % DISTRICTS.size()], moves,
		move_limit, par],
		Vector2(base_w() / 2.0, bar.position.y + 27.0), 26, accent(), false)
	for line in 3:
		var chip_x: float = base_w() / 2.0 + (float(line) - 1.0) * 216.0
		var chip_y: float = bar.position.y + 63.0
		var done: bool = bool((states[line] as Dictionary)["done"])
		var colr: Color = _line_color(line)
		c.draw_line(Vector2(chip_x - 92.0, chip_y),
			Vector2(chip_x - 40.0, chip_y), colr, 11.0, true)
		c.draw_circle(Vector2(chip_x - 66.0, chip_y), 10.0, Color(1, 1, 1))
		c.draw_arc(Vector2(chip_x - 66.0, chip_y), 10.0, 0, TAU, 24,
			Color(0.13, 0.14, 0.20), 3.5, true)
		var label: String = LINE_NAMES[line] + (" ✓" if done else "")
		dtext(c, label, Vector2(chip_x + 34.0, chip_y), 27,
			colr.lightened(0.45) if done else ink())
	# Map frame.
	var frame := Rect2(origin - Vector2(16, 16),
		Vector2(board_w + 32, board_h + 32))
	rrect(c, Rect2(frame.position + Vector2(0, 8), frame.size), 26,
		Color(0, 0, 0, 0.40))
	rrect(c, frame, 26, Color(0.10, 0.13, 0.24), Color(0.45, 0.55, 0.80), 3)
	# Tiles and empty slots.
	var anim_to: int = int(anim["to"]) if not anim.is_empty() else -1
	for i in cols * rows:
		var tile: Dictionary = board[i]
		if int(tile["kind"]) == 3:
			var gr: Rect2 = _cell_rect(i).grow(-3.0)
			rrect(c, gr, 12, Color(0.07, 0.09, 0.17),
				Color(1, 1, 1, 0.28), 2)
			var pulse: float = 0.5 + 0.5 * sin(time_alive * 3.2)
			c.draw_arc(_center(i), cell * (0.20 + 0.05 * pulse), 0, TAU, 28,
				Color(1.0, 0.88, 0.55, 0.35 + 0.30 * pulse), 3.5, true)
			continue
		if i == anim_to:
			continue
		_draw_tile(c, _cell_rect(i), tile, states, i)
		if anim.is_empty():
			var pp: Vector2i = _pos_of(i)
			for g_v in gaps:
				var gp: Vector2i = _pos_of(int(g_v))
				if absi(pp.x - gp.x) + absi(pp.y - gp.y) == 1:
					var a: float = 0.35 + 0.25 * sin(time_alive * 4.0)
					rrect(c, _cell_rect(i).grow(-4.0), 12,
						Color(1, 1, 1, 0.05), Color(1, 1, 1, a), 3)
					break
		if i == hint_cell and hint_timer > 0.0:
			var ha: float = 0.55 + 0.45 * sin(time_alive * 9.0)
			rrect(c, _cell_rect(i).grow(-2.0), 13, Color(accent2(), 0.18),
				Color(accent2(), ha), 6)
	if not anim.is_empty():
		var t: float = clampf(float(anim["t"]), 0.0, 1.0)
		var eased: float = t * t * (3.0 - 2.0 * t)
		var pos: Vector2 = _center(int(anim["from"])).lerp(
			_center(int(anim["to"])), eased)
		_draw_tile(c, Rect2(pos - Vector2(cell, cell) / 2.0,
			Vector2(cell, cell)), anim["tile"], states, int(anim["to"]))
	# Terminal roundels plugged into the frame edges.
	for line in 3:
		var done2: bool = bool((states[line] as Dictionary)["done"])
		for which in ["a", "b"]:
			var tp: Vector2 = _terminal_pos(line, which)
			var term: Dictionary = terminals[line]
			var side: int = int(term[which + "_side"])
			var dv: Vector2i = DIR_V[side]
			var edge_p: Vector2 = _center(int(term[which + "_cell"])) \
				+ Vector2(float(dv.x), float(dv.y)) * cell * 0.5
			c.draw_line(edge_p, tp, Color(1, 1, 1), 15.0, true)
			c.draw_line(edge_p, tp, _line_color(line), 10.0, true)
			if done2:
				var pulse2: float = 0.5 + 0.5 * sin(time_alive * 5.0)
				c.draw_circle(tp, 31.0 + pulse2 * 4.0,
					Color(_line_color(line), 0.35))
			c.draw_circle(tp, 26.0, _line_color(line).darkened(0.25))
			c.draw_arc(tp, 26.0, 0, TAU, 36, Color(1, 1, 1), 4.0, true)
			dtext(c, LINE_LETTERS[line], tp, 30, Color(1, 1, 1))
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
	rrect(c, new_rect, 24, Color(0.14, 0.44, 0.32), Color(1, 1, 1, 0.55), 2)
	dtext(c, "New map", new_rect.get_center(), 32, ink())
	var ly: float = undo_rect.position.y + 118.0
	dtext(c, "Glowing stretch = linked to a terminal",
		Vector2(base_w() / 2.0, ly), 27, Color(0.85, 0.90, 1.0), false)
	if move_limit - moves <= 10 and state == ST_PLAYING:
		dtext(c, "%d moves left!" % (move_limit - moves),
			Vector2(base_w() / 2.0, ly + 38.0), 28, Color(1.0, 0.62, 0.55))
	else:
		dtext(c, "Double ring = interchange station",
			Vector2(base_w() / 2.0, ly + 38.0), 27, accent(), false)
	c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

func selftest_step(i: int) -> void:
	# Bot: reverse the recorded scramble one slide every 5 steps.
	# Connectivity can complete before the exact solved map is
	# restored, which only ends the level sooner.
	if i % 5 != 0 or not anim.is_empty() or solution.is_empty():
		return
	var mv: Dictionary = solution[solution.size() - 1]
	_slide(int(mv["from"]), int(mv["to"]))

# Menu motif (extracted verbatim from core draw_menu_art, "subwaymap" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	center.y += 30
	# paper metro map: three lines crossing at
	# interchanges, one tile sliding toward the gap
	var sbm_panel := Rect2(center + Vector2(-196, -152),
		Vector2(392, 304))
	rrect(c, sbm_panel, 26, Color(0.965, 0.945, 0.880))
	var sbm_red := Color(0.905, 0.180, 0.255)
	var sbm_blue := Color(0.145, 0.455, 0.940)
	var sbm_green := Color(0.075, 0.690, 0.360)
	# station tiles in a 4x3 grid, one empty slot
	for sbm_col in 4:
		for sbm_row in 3:
			var sbm_tp: Vector2 = center + Vector2(
				-147.0 + float(sbm_col) * 98.0,
				-101.0 + float(sbm_row) * 101.0)
			var sbm_tr := Rect2(sbm_tp - Vector2(46, 48),
				Vector2(92, 96))
			if sbm_col == 3 and sbm_row == 2:
				rrect(c, sbm_tr, 12, Color(0.10, 0.13, 0.24),
					Color(0.55, 0.52, 0.44), 2)
				var sbm_pulse: float = 0.5 \
					+ 0.5 * sin(time_alive * 3.2)
				c.draw_arc(sbm_tp, 20.0 + sbm_pulse * 5.0,
					0, TAU, 28, Color(1.0, 0.88, 0.55,
					0.4 + 0.3 * sbm_pulse), 3.5, true)
			else:
				var sbm_paper := Color(0.965, 0.945, 0.880)
				if (sbm_col + sbm_row) % 2 == 0:
					sbm_paper = sbm_paper.darkened(0.045)
				rrect(c, sbm_tr, 12, sbm_paper,
					Color(0.72, 0.69, 0.60), 2)
				rrect(c, Rect2(sbm_tr.position + Vector2(10, 10),
					Vector2(20, 15)), 3,
					Color(0.82, 0.80, 0.72, 0.6))
				rrect(c, Rect2(sbm_tr.position
					+ Vector2(60, 66), Vector2(22, 17)), 3,
					Color(0.82, 0.80, 0.72, 0.6))
	# the three lines (red stops short: its last tile
	# is the one sliding toward the gap)
	var sbm_lines: Array = [
		[[Vector2(-196, -101), Vector2(-49, -101),
			Vector2(-49, 0), Vector2(49, 0)], sbm_red],
		[[Vector2(49, -152), Vector2(49, 152)], sbm_blue],
		[[Vector2(-196, 101), Vector2(-147, 101),
			Vector2(-147, 0), Vector2(-49, 0),
			Vector2(-49, 152)], sbm_green]]
	for sbm_pass in 2:
		for sbm_line in sbm_lines:
			var sbm_pts: Array = sbm_line[0]
			var sbm_colr: Color = sbm_line[1] \
				if sbm_pass == 1 else Color(1, 1, 1)
			var sbm_w: float = 17.0 if sbm_pass == 1 else 24.0
			for sbm_k in range(1, sbm_pts.size()):
				c.draw_line(center + (sbm_pts[sbm_k - 1] as Vector2),
					center + (sbm_pts[sbm_k] as Vector2),
					sbm_colr, sbm_w, true)
			for sbm_p in sbm_pts:
				c.draw_circle(center + (sbm_p as Vector2),
					sbm_w * 0.5, sbm_colr)
	# station roundels, double rings at interchanges
	var sbm_stations: Array = [Vector2(-147, -101),
		Vector2(-147, 0), Vector2(-147, 101),
		Vector2(-49, -101), Vector2(49, -101),
		Vector2(49, 101), Vector2(-49, 101)]
	for sbm_sp in sbm_stations:
		c.draw_circle(center + (sbm_sp as Vector2), 11.0,
			Color(1, 1, 1))
		c.draw_arc(center + (sbm_sp as Vector2), 11.0, 0, TAU,
			28, Color(0.13, 0.14, 0.20), 4.0, true)
	for sbm_ip in [Vector2(-49, 0), Vector2(49, 0)]:
		c.draw_circle(center + (sbm_ip as Vector2), 17.0,
			Color(1, 1, 1))
		c.draw_arc(center + (sbm_ip as Vector2), 17.0, 0, TAU,
			32, Color(0.13, 0.14, 0.20), 4.5, true)
		c.draw_arc(center + (sbm_ip as Vector2), 10.5, 0, TAU,
			28, Color(0.13, 0.14, 0.20), 3.5, true)
		c.draw_circle(center + (sbm_ip as Vector2), 3.5,
			Color(0.13, 0.14, 0.20))
	# dashed home outline + the sliding tile itself
	var sbm_home := Rect2(center + Vector2(147, 0)
		- Vector2(46, 48), Vector2(92, 96))
	for sbm_k in 6:
		var sbm_dx: float = sbm_home.position.x \
			+ float(sbm_k) * 15.5
		c.draw_line(Vector2(sbm_dx, sbm_home.position.y),
			Vector2(sbm_dx + 9.0, sbm_home.position.y),
			Color(0.45, 0.48, 0.58), 3.0, true)
		c.draw_line(Vector2(sbm_dx, sbm_home.end.y),
			Vector2(sbm_dx + 9.0, sbm_home.end.y),
			Color(0.45, 0.48, 0.58), 3.0, true)
	var sbm_off: float = 46.0 + sin(time_alive * 2.0) * 11.0
	var sbm_slide: Vector2 = center + Vector2(147, sbm_off)
	var sbm_str := Rect2(sbm_slide - Vector2(46, 48),
		Vector2(92, 96))
	rrect(c, Rect2(sbm_str.position + Vector2(0, 7),
		sbm_str.size), 12, Color(0, 0, 0, 0.30))
	rrect(c, sbm_str, 12, Color(0.985, 0.965, 0.905),
		Color(0.45, 0.42, 0.36), 3)
	c.draw_line(sbm_slide + Vector2(-52, 0),
		sbm_slide + Vector2(52, 0), Color(1, 1, 1), 24.0, true)
	c.draw_line(sbm_slide + Vector2(-52, 0),
		sbm_slide + Vector2(52, 0), sbm_red, 17.0, true)
	c.draw_circle(sbm_slide, 11.0, Color(1, 1, 1))
	c.draw_arc(sbm_slide, 11.0, 0, TAU, 28,
		Color(0.13, 0.14, 0.20), 4.0, true)
	var sbm_frame := PackedVector2Array()
	var sbm_corners: Array = [Vector2(170, -126),
		Vector2(170, 126), Vector2(-170, 126),
		Vector2(-170, -126)]
	for sbm_ci in 4:
		var sbm_base: float = -PI / 2.0 + float(sbm_ci) * PI / 2.0
		for sbm_k in 7:
			var sbm_fa: float = sbm_base \
				+ float(sbm_k) * (PI / 2.0) / 6.0
			sbm_frame.append(center
				+ (sbm_corners[sbm_ci] as Vector2)
				+ Vector2(cos(sbm_fa), sin(sbm_fa)) * 26.0)
	sbm_frame.append(sbm_frame[0])
	c.draw_polyline(sbm_frame, Color(0.10, 0.13, 0.24), 7.0, true)
	# terminal roundels with line letters
	var sbm_terms: Array = [
		[Vector2(-182, -101), sbm_red, "C"],
		[Vector2(182, 0), sbm_red, "C"],
		[Vector2(49, -138), sbm_blue, "H"],
		[Vector2(49, 138), sbm_blue, "H"],
		[Vector2(-182, 101), sbm_green, "P"],
		[Vector2(-49, 138), sbm_green, "P"]]
	for sbm_term in sbm_terms:
		var sbm_tp2: Vector2 = center + (sbm_term[0] as Vector2)
		c.draw_circle(sbm_tp2, 24.0, sbm_term[1] as Color)
		c.draw_arc(sbm_tp2, 24.0, 0, TAU, 36, Color(1, 1, 1), 4.0, true)
		dtext(c, sbm_term[2] as String, sbm_tp2, 28, Color(1, 1, 1))
