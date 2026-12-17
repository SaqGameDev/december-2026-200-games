# Garden Path Slider — sliding stepping stones across a garden pond.
# Two empty spaces let the numbered stones (some of them lily pads)
# slide into place, but every few slides a frog hops onto one empty
# space and blocks it solid. The frog only leaves when you slide a
# lily pad tile so it lands right beside the frog — then it hops
# onto the pad and frees the space. Levels are scrambled backwards
# from the solved path with legal slides, so they are always
# solvable once the frog is dealt with.
extends "res://scripts/core.gd"

const POND_NAMES: Array[String] = ["Dawn Pond", "Lily Pond",
	"Reed Pond", "Dragonfly Pond", "Moonlit Pond", "Old Mill Pond"]

var cols: int = 3
var rows: int = 4
var cell_count: int = 12
var board: Array = []          # cell -> tile id (tile home cell), -1 = empty
var frog_cell: int = -1        # empty cell blocked by the frog, -1 = none
var slides_until_frog: int = 9
var frog_interval: int = 9
var frogs_freed: int = 0
var frog_bonus_paid: int = 0  # Patch 11: high-water mark, undo-proof
var moves: int = 0
var move_limit: int = 80
var par: int = 26
var history: Array = []        # {from,to,frog_before,until_before,freed_before}
var solution: Array = []       # stack of moves back to solved (top = back)
var home_bonus_paid: Dictionary = {}
var anim: Dictionary = {}      # {tile, from, to, t} sliding tile
var frog_anim: Dictionary = {} # {from_pos, to_pos, t, leaving}
var undo_rect := Rect2()
var hint_rect := Rect2()
var hints_left: int = 3
var hint_slot: int = -1
var hint_timer: float = 0.0
var press_slot: int = -1
var press_pos := Vector2.ZERO
var swipe_done: bool = false
var shuffle_count: int = 0
var bot_last_from: int = -1
var bot_last_to: int = -1

func game_config() -> Dictionary:
	return {
		"title": "Garden Path\nSlider",
		"subtitle": "Slide the stones. Mind the frog.",
		"howto": "Tap a stepping stone next to an empty space to slide it in. Put every numbered stone on its matching ghost number to rebuild the garden path. Gold ring means a stone is home.\n\nEvery few slides a frog hops onto an empty space and blocks it solid — you cannot slide into it. The frog only leaves when you slide a lily pad tile so it lands right beside the frog. Then it hops onto the pad, frees the space and earns a bonus.\n\nUndo is free, Hint lights a stone to slide (or the nearest lily pad when a frog is blocking), and beating par earns a bonus. Finish before your moves run out!",
		"hint": "Slide stones into the gaps",
		"motif": "gardenpath",
		"has_levels": true,
		"bg_top": Color(0.055, 0.302, 0.247), "bg_bot": Color(0.031, 0.188, 0.157),
		"accent": Color(0.965, 0.769, 0.325), "accent2": Color(0.435, 0.839, 0.561),
		"panel": Color(0.035, 0.200, 0.165, 0.94),
	}

func _layout() -> void:
	undo_rect = Rect2(56.0, 918.0, 272.0, 84.0)
	hint_rect = Rect2(720.0 - 328.0, 918.0, 272.0, 84.0)

func _cell_size() -> float:
	return minf(612.0 / float(cols), 664.0 / float(rows))

func _origin() -> Vector2:
	var cs: float = _cell_size()
	return Vector2((720.0 - cs * float(cols)) / 2.0, 228.0)

func _cell_pos(cell: int) -> Vector2:
	var cs: float = _cell_size()
	var o: Vector2 = _origin()
	return o + Vector2((float(cell % cols) + 0.5) * cs,
		(float(cell / cols) + 0.5) * cs)

func _neighbours(cell: int) -> Array:
	var out: Array = []
	var x: int = cell % cols
	var y: int = cell / cols
	if x > 0:
		out.append(cell - 1)
	if x < cols - 1:
		out.append(cell + 1)
	if y > 0:
		out.append(cell - cols)
	if y < rows - 1:
		out.append(cell + cols)
	return out

func _adjacent(a: int, b: int) -> bool:
	for nb in _neighbours(a):
		if int(nb) == b:
			return true
	return false

func _is_lily(tile: int) -> bool:
	if tile < 0:
		return false
	return (tile % cols + tile / cols) % 3 == 0

func _gaps() -> Array:
	var out: Array = []
	for i in cell_count:
		if int(board[i]) < 0:
			out.append(i)
	return out

func _home_count() -> int:
	var count: int = 0
	for i in cell_count:
		if int(board[i]) == i:
			count += 1
	return count

func _tile_total() -> int:
	return cell_count - 2

func _is_solved() -> bool:
	for i in _tile_total():
		if int(board[i]) != i:
			return false
	return true

func reset_game() -> void:
	if level <= 2:
		cols = 3
		rows = 4
	elif level <= 5:
		cols = 4
		rows = 4
	else:
		cols = 4
		rows = 5
	cell_count = cols * rows
	_layout()
	frog_interval = maxi(7, 10 - level)  # Patch 11: was floor 6
	var target_len: int = 24 + mini(level, 8) * 3
	var best: Dictionary = {}
	var best_rank: int = -1
	for attempt in 16:
		var result: Dictionary = _scramble(target_len, attempt)
		var rank: int = int(result["rank"])
		if rank > best_rank:
			best_rank = rank
			best = result
		if rank >= _tile_total() - 1:
			break
	board = best["board"]
	solution = best["solution"]
	par = solution.size()
	# Patch 11: frog detours roughly triple the solution length at
	# high levels (near-optimal bot ran out of moves at L10/L25);
	# allowance grows to a cap instead of level * 5.
	move_limit = par + 55 + mini(level, 12) * 10
	moves = 0
	frog_cell = -1
	slides_until_frog = frog_interval
	frogs_freed = 0
	frog_bonus_paid = 0
	history.clear()
	home_bonus_paid.clear()
	anim.clear()
	frog_anim.clear()
	hints_left = 3
	hint_slot = -1
	hint_timer = 0.0
	press_slot = -1
	bot_last_from = -1
	bot_last_to = -1

# Solved path, then legal slides backwards. Two empty spaces make
# the path forgiving; the frog is what tightens it up again.
func _scramble(target_len: int, attempt: int) -> Dictionary:
	var b: Array = []
	for i in cell_count:
		b.append(i if i < _tile_total() else -1)
	var r := RandomNumberGenerator.new()
	r.seed = 12103 + level * 1319 + attempt * 7919 + shuffle_count * 104729
	var scramble_moves: Array = []
	var last_from: int = -1
	var last_to: int = -1
	var guard: int = 0
	while scramble_moves.size() < target_len and guard < 1200:
		guard += 1
		var cand: Array = []
		for i in cell_count:
			if int(b[i]) >= 0:
				for nb in _neighbours(i):
					var j: int = int(nb)
					if int(b[j]) < 0 and not (i == last_to and j == last_from):
						cand.append([i, j])
		if cand.is_empty():
			break
		var pick: Array = cand[r.randi_range(0, cand.size() - 1)]
		var from: int = int(pick[0])
		var to: int = int(pick[1])
		b[to] = b[from]
		b[from] = -1
		scramble_moves.append({"from": from, "to": to})
		last_from = from
		last_to = to
	var displaced: int = 0
	for i in _tile_total():
		if int(b[i]) != i:
			displaced += 1
	var sol: Array = []
	for m in scramble_moves:
		sol.append({"from": m["to"], "to": m["from"]})
	return {"board": b, "solution": sol, "rank": displaced}

func _slide(from: int, to: int, is_undo: bool = false) -> bool:
	if not anim.is_empty() or not frog_anim.is_empty():
		return false
	if from < 0 or from >= cell_count or to < 0 or to >= cell_count:
		return false
	if int(board[from]) < 0 or int(board[to]) >= 0 or to == frog_cell:
		return false
	if not _adjacent(from, to):
		return false
	var tile: int = int(board[from])
	if not is_undo:
		history.append({"from": from, "to": to, "frog_before": frog_cell,
			"until_before": slides_until_frog, "freed_before": frogs_freed})
	board[to] = tile
	board[from] = -1
	anim = {"tile": tile, "from": from, "to": to, "t": 0.0}
	hint_slot = -1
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
		return true
	moves += 1
	add_score(5)
	sfx("bounce", 0.72 if moves % 2 == 0 else 0.88)
	buzz(12)
	if tile == to and not home_bonus_paid.has(tile):
		home_bonus_paid[tile] = true
		add_score(50, _cell_pos(to), accent())
		burst(_cell_pos(to), accent(), 18, 250.0)
		sfx("success", 1.05)
	if frog_cell >= 0:
		# The frog leaves only when a lily pad lands beside it.
		if _is_lily(tile) and _adjacent(to, frog_cell):
			var frog_pos: Vector2 = _cell_pos(frog_cell)
			frog_anim = {"from_pos": frog_pos, "to_pos": _cell_pos(to),
				"t": 0.0, "leaving": true}
			frog_cell = -1
			frogs_freed += 1
			slides_until_frog = frog_interval
			# Patch 11: bonus only past the high-water mark, so
			# free/undo/free cannot farm +85 a cycle.
			if frogs_freed > frog_bonus_paid:
				frog_bonus_paid = frogs_freed
				add_score(90)
				popup(frog_pos, "+90 Frog free!", accent2())
			else:
				popup(frog_pos, "Frog free!", accent2())
			burst(frog_pos, Color(0.55, 0.95, 0.60), 24, 290.0)
			burst(_cell_pos(to), Color(0.98, 0.62, 0.78), 14, 220.0)
			sfx("collect", 1.15)
			buzz(30)
	elif not _is_solved():
		slides_until_frog -= 1
		if slides_until_frog <= 0:
			_frog_hops_in()
	_update_hud()
	return true

# A frog hops onto an empty space with no lily pad beside it and
# blocks it. If every empty space has a lily neighbour, it waits
# on the bank and tries again in a couple of slides.
func _frog_hops_in() -> void:
	var best_gap: int = -1
	var best_dist: int = -1
	for g in _gaps():
		var gap: int = int(g)
		var lily_beside: bool = false
		var nearest_lily: int = 99
		for i in cell_count:
			if _is_lily(int(board[i])):
				var d: int = absi(i % cols - gap % cols) \
					+ absi(i / cols - gap / cols)
				nearest_lily = mini(nearest_lily, d)
		for nb in _neighbours(gap):
			if _is_lily(int(board[int(nb)])):
				lily_beside = true
		if not lily_beside and nearest_lily > best_dist:
			best_dist = nearest_lily
			best_gap = gap
	if best_gap < 0:
		slides_until_frog = 2
		return
	frog_cell = best_gap
	var gp: Vector2 = _cell_pos(best_gap)
	var bank := Vector2(34.0 if gp.x < 720.0 / 2.0 else 720.0 - 34.0, gp.y)
	frog_anim = {"from_pos": bank, "to_pos": gp, "t": 0.0, "leaving": false}
	popup(gp, "Frog blocks!", Color(1.0, 0.82, 0.45))
	burst(gp, Color(0.65, 0.95, 0.85), 16, 230.0)
	sfx("pop", 0.62)
	buzz(35)
	do_shake(2.5)

func _undo() -> void:
	if history.is_empty() or not anim.is_empty() or not frog_anim.is_empty():
		sfx("tap", 0.6)
		return
	var m: Dictionary = history[history.size() - 1]
	history.pop_back()
	if _slide(int(m["to"]), int(m["from"]), true):
		frog_cell = int(m["frog_before"])
		slides_until_frog = int(m["until_before"])
		frogs_freed = int(m["freed_before"])
		_update_hud()
	else:
		history.append(m)

func _use_hint() -> void:
	if hints_left <= 0 or not anim.is_empty() or not frog_anim.is_empty():
		sfx("tap", 0.6)
		return
	if frog_cell >= 0:
		var best: int = -1
		var best_d: int = 99
		for i in cell_count:
			if _is_lily(int(board[i])):
				var d: int = absi(i % cols - frog_cell % cols) \
					+ absi(i / cols - frog_cell / cols)
				if d < best_d:
					best_d = d
					best = i
		if best < 0:
			sfx("tap", 0.6)
			return
		hint_slot = best
		popup(Vector2(720.0 / 2.0, 1118.0), "Slide a lily beside the frog",
			accent2())
	elif not solution.is_empty():
		var top: Dictionary = solution[solution.size() - 1]
		hint_slot = int(top["from"])
		popup(Vector2(720.0 / 2.0, 1118.0), "Slide the lit stone", accent2())
	else:
		sfx("tap", 0.6)
		return
	hints_left -= 1
	hint_timer = 1.8
	score = maxi(0, score - 25)
	_update_hud()
	sfx("select", 1.1)
	buzz(18)

func press(pos: Vector2) -> void:
	pos -= _scene_off()  # Patch Pass 4 viewport
	_layout()
	press_pos = pos
	swipe_done = false
	press_slot = -1
	if undo_rect.has_point(pos):
		_undo()
		return
	if hint_rect.has_point(pos):
		_use_hint()
		return
	var cs: float = _cell_size()
	var o: Vector2 = _origin()
	var cx: int = int(floor((pos.x - o.x) / cs))
	var cy: int = int(floor((pos.y - o.y) / cs))
	if cx < 0 or cx >= cols or cy < 0 or cy >= rows:
		return
	var cell: int = cy * cols + cx
	press_slot = cell
	if cell == frog_cell:
		sfx("pop", 0.55)
		popup(_cell_pos(cell), "Blocked!", Color(1.0, 0.82, 0.45))
		do_shake(2.0)
		return
	if int(board[cell]) >= 0:
		var slid: bool = false
		for nb in _neighbours(cell):
			var j: int = int(nb)
			if int(board[j]) < 0 and j != frog_cell:
				slid = _slide(cell, j)
				break
		if slid:
			swipe_done = true
		else:
			sfx("tap", 0.65)
			do_shake(2.0)

func drag(pos: Vector2, _rel: Vector2) -> void:
	pos -= _scene_off()  # Patch Pass 4 viewport
	if swipe_done or press_slot < 0 or int(board[press_slot]) < 0:
		return
	if pos.distance_to(press_pos) < 40.0:
		return
	for nb in _neighbours(press_slot):
		var j: int = int(nb)
		if int(board[j]) < 0 and j != frog_cell:
			_slide(press_slot, j)
			break
	swipe_done = true

func release(_pos: Vector2) -> void:
	press_slot = -1

func tick_game(delta: float) -> void:
	if hint_timer > 0.0:
		hint_timer -= delta
		if hint_timer <= 0.0:
			hint_slot = -1
	if not frog_anim.is_empty():
		frog_anim["t"] = float(frog_anim["t"]) + delta / 0.42
		if float(frog_anim["t"]) >= 1.0:
			frog_anim.clear()
	if anim.is_empty():
		return
	anim["t"] = float(anim["t"]) + delta / 0.18
	if float(anim["t"]) >= 1.0:
		anim.clear()
		_check_end()

func _check_end() -> void:
	if state != ST_PLAYING:
		return
	if _is_solved():
		var left: int = maxi(0, move_limit - moves)
		var par_bonus: int = mini(500, maxi(0, par - moves) * 20)
		add_score(400 + left * 5 + par_bonus + frogs_freed * 40,
			Vector2(720.0 / 2.0, 1118.0), accent())
		burst(Vector2(720.0 / 2.0, 560.0), accent(), 44, 390.0)
		burst(Vector2(720.0 / 2.0, 560.0), Color(0.98, 0.62, 0.78), 30, 320.0)
		sfx("levelup", 1.0)
		game_over(true, "%s path complete in %d moves (par %d), %d frogs freed." %
			[POND_NAMES[(level - 1) % POND_NAMES.size()], moves, par,
			frogs_freed])
	elif moves >= move_limit:
		game_over(false, "Out of moves — %d of %d stones home. Free frogs early with a lily pad!" %
			[_home_count(), _tile_total()])

func hud_text() -> String:
	return "Lv %d Home %d/%d" % [level, _home_count(), _tile_total()]

# ------------------------------------------------------------ drawing
func _draw_frog(c: Control, pos: Vector2, s: float, squash: float = 1.0) -> void:
	var body := Color(0.30, 0.78, 0.38)
	var dark := Color(0.16, 0.52, 0.24)
	# shadow and splayed legs
	var shadow := PackedVector2Array()
	for k in 20:
		var a: float = TAU * float(k) / 20.0
		shadow.append(pos + Vector2(cos(a) * s * 0.62,
			s * 0.42 + sin(a) * s * 0.16))
	c.draw_polygon(shadow, PackedColorArray([Color(0, 0, 0, 0.30)]))
	for side in [-1.0, 1.0]:
		c.draw_circle(pos + Vector2(side * s * 0.52, s * 0.30), s * 0.24, dark)
		for toe in 3:
			c.draw_circle(pos + Vector2(side * (s * 0.62 + float(toe) * s * 0.10),
				s * 0.48 - float(toe) * s * 0.05), s * 0.085, body)
	# body
	var pts := PackedVector2Array()
	for k in 28:
		var a2: float = TAU * float(k) / 28.0
		pts.append(pos + Vector2(cos(a2) * s * 0.55,
			sin(a2) * s * 0.46 * squash))
	c.draw_polygon(pts, PackedColorArray([body]))
	var belly := PackedVector2Array()
	for k in 24:
		var a3: float = TAU * float(k) / 24.0
		belly.append(pos + Vector2(cos(a3) * s * 0.34,
			s * 0.14 + sin(a3) * s * 0.28 * squash))
	c.draw_polygon(belly, PackedColorArray([Color(0.86, 0.97, 0.72)]))
	c.draw_circle(pos + Vector2(-s * 0.30, -s * 0.08), s * 0.10,
		Color(0.20, 0.62, 0.28, 0.8))
	c.draw_circle(pos + Vector2(s * 0.34, s * 0.02), s * 0.08,
		Color(0.20, 0.62, 0.28, 0.8))
	# eyes on stalks, cheeks, smile
	for side in [-1.0, 1.0]:
		var eye: Vector2 = pos + Vector2(side * s * 0.26, -s * 0.44 * squash)
		c.draw_circle(eye, s * 0.17, body)
		c.draw_circle(eye, s * 0.125, Color(1, 1, 1))
		c.draw_circle(eye + Vector2(side * s * 0.02, s * 0.01), s * 0.062,
			Color(0.08, 0.14, 0.10))
		c.draw_circle(eye + Vector2(-s * 0.03, -s * 0.04), s * 0.025,
			Color(1, 1, 1))
		c.draw_circle(pos + Vector2(side * s * 0.40, s * 0.10), s * 0.09,
			Color(0.98, 0.62, 0.62, 0.75))
	c.draw_arc(pos + Vector2(0, -s * 0.10), s * 0.24, PI * 0.18, PI * 0.82,
		18, Color(0.10, 0.34, 0.16), maxf(2.5, s * 0.045), true)

func _draw_tile(c: Control, pos: Vector2, tile: int, slot: int) -> void:
	var cs: float = _cell_size()
	var home: bool = tile == slot
	if home:
		var pulse: float = 0.5 + 0.5 * sin(time_alive * 5.0 + float(tile))
		c.draw_circle(pos, cs * 0.47, Color(1.0, 0.84, 0.38,
			0.30 + 0.22 * pulse))
	if _is_lily(tile):
		var r: float = cs * 0.43
		c.draw_circle(pos + Vector2(0, 5), r, Color(0, 0, 0, 0.30))
		c.draw_circle(pos, r, Color(0.13, 0.50, 0.25))
		c.draw_arc(pos, r, 0, TAU, 40, Color(0.12, 0.46, 0.22), 4.0, true)
		# wedge notch cut out of the pad
		var notch_a: float = -0.7 + float(tile % 5) * 0.35
		c.draw_polygon(PackedVector2Array([pos,
			pos + Vector2(cos(notch_a - 0.34), sin(notch_a - 0.34)) * r * 1.02,
			pos + Vector2(cos(notch_a + 0.34), sin(notch_a + 0.34)) * r * 1.02]),
			PackedColorArray([Color(0.06, 0.34, 0.36)]))
		for k in 5:
			var va: float = notch_a + 0.55 + float(k) * (TAU - 1.1) / 4.0
			c.draw_line(pos, pos + Vector2(cos(va), sin(va)) * r * 0.88,
				Color(0.42, 0.86, 0.48, 0.75), 3.0, true)
		c.draw_circle(pos + Vector2(-r * 0.34, -r * 0.40), r * 0.18,
			Color(1, 1, 1, 0.30))
		# little pink flower at the pad edge
		var fl: Vector2 = pos + Vector2(r * 0.58, -r * 0.58)
		for k in 5:
			var pa: float = TAU * float(k) / 5.0 - PI / 2.0
			c.draw_circle(fl + Vector2(cos(pa), sin(pa)) * cs * 0.055,
				cs * 0.052, Color(0.98, 0.62, 0.78))
		c.draw_circle(fl, cs * 0.045, Color(1.0, 0.85, 0.40))
		dtext(c, str(tile + 1), pos, int(cs * 0.34), Color(1, 1, 1))
	else:
		var stone_cols: Array[Color] = [Color(0.82, 0.76, 0.66),
			Color(0.72, 0.74, 0.70), Color(0.86, 0.72, 0.58),
			Color(0.76, 0.70, 0.62)]
		var colr: Color = stone_cols[tile % stone_cols.size()]
		var rect := Rect2(pos - Vector2(cs * 0.44, cs * 0.44),
			Vector2(cs * 0.88, cs * 0.88))
		rrect(c, Rect2(rect.position + Vector2(0, 6), rect.size),
			int(cs * 0.30), Color(0, 0, 0, 0.32))
		rrect(c, rect, int(cs * 0.30), colr, Color(0.42, 0.38, 0.30), 3)
		rrect(c, rect.grow(-cs * 0.07), int(cs * 0.24), Color(0, 0, 0, 0),
			Color(1, 1, 1, 0.35), 2)
		for k in 4:
			var sx: float = sin(float(tile * 7 + k * 13) * 1.71) * cs * 0.30
			var sy: float = cos(float(tile * 11 + k * 17) * 1.33) * cs * 0.30
			c.draw_circle(pos + Vector2(sx, sy), cs * 0.028,
				Color(0.45, 0.42, 0.36, 0.55))
		c.draw_circle(pos + Vector2(-cs * 0.26, -cs * 0.30), cs * 0.10,
			Color(1, 1, 1, 0.35))
		dtext(c, str(tile + 1), pos, int(cs * 0.36), Color(0.30, 0.26, 0.20))
	if home:
		c.draw_arc(pos, cs * 0.455, 0, TAU, 40, Color(1.0, 0.86, 0.40), 4.5, true)
		var sp: Vector2 = pos + Vector2(-cs * 0.36, -cs * 0.36)
		c.draw_polygon(star_points(sp, cs * 0.085, cs * 0.04,
			time_alive * 1.5), PackedColorArray([Color(1.0, 0.90, 0.50)]))

func _draw_reeds(c: Control, base: Vector2, flip: float) -> void:
	for k in 5:
		var bx: float = base.x + flip * float(k) * 13.0
		var hgt: float = 92.0 + float((k * 37) % 46)
		var sway: float = sin(time_alive * 1.4 + float(k)) * 6.0
		c.draw_line(Vector2(bx, base.y),
			Vector2(bx + flip * 10.0 + sway, base.y - hgt),
			Color(0.20, 0.62, 0.34), 6.0, true)
		if k % 2 == 0:
			var tip := Vector2(bx + flip * 10.0 + sway, base.y - hgt)
			rrect(c, Rect2(tip + Vector2(-7, -34), Vector2(14, 40)), 7,
				Color(0.45, 0.30, 0.16))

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
	var cs: float = _cell_size()
	var o: Vector2 = _origin()
	var board_rect := Rect2(o, Vector2(cs * float(cols), cs * float(rows)))
	# Goal card: pond, home count, frog status and moves.
	var bar := Rect2(28.0, 104.0, 720.0 - 56.0, 80.0)
	rrect(c, bar, 20, panel_col(), Color(1, 1, 1, 0.30), 2)
	dtext(c, "Lv %d %s  •  Home %d/%d" %
		[level, POND_NAMES[(level - 1) % POND_NAMES.size()],
		_home_count(), _tile_total()],
		Vector2(720.0 / 2.0, bar.position.y + 26.0), 30, accent())
	var frog_text: String
	if frog_cell >= 0:
		frog_text = "Frog blocking! Slide a lily beside it"
	elif slides_until_frog <= 2:
		frog_text = "A frog is eyeing an empty space…"
	else:
		frog_text = "Frog hops in %d slides" % slides_until_frog
	var frog_line := "%s  •  Moves %d/%d" % [frog_text, moves, move_limit]
	var frog_fs := 26
	while frog_fs > 24 and font_reg.get_string_size(frog_line,
			HORIZONTAL_ALIGNMENT_LEFT, -1, frog_fs).x > 662.0:
		frog_fs -= 1
	dtext(c, frog_line,
		Vector2(720.0 / 2.0, bar.position.y + 59.0), frog_fs,
		Color(1.0, 0.82, 0.45) if frog_cell >= 0 else ink(), false)
	# Pond water behind the board.
	var pond := board_rect.grow(30.0)
	rrect(c, Rect2(pond.position + Vector2(0, 8), pond.size), 42,
		Color(0, 0, 0, 0.35))
	rrect(c, pond, 42, Color(0.06, 0.34, 0.36), Color(0.35, 0.80, 0.62), 3)
	rrect(c, pond.grow(-16.0), 34, Color(0.08, 0.42, 0.42))
	for k in 10:
		var rx: float = pond.position.x + 50.0 \
			+ fmod(float(k * 173), pond.size.x - 100.0)
		var ry: float = pond.position.y + 44.0 \
			+ fmod(float(k * 211), pond.size.y - 88.0)
		var rr: float = 16.0 + fmod(time_alive * 9.0 + float(k * 13), 22.0)
		c.draw_arc(Vector2(rx, ry), rr, 0, TAU, 26,
			Color(0.65, 0.95, 0.90, 0.20), 2.5, true)
	_draw_reeds(c, Vector2(pond.position.x + 16.0, pond.position.y + 128.0), 1.0)
	_draw_reeds(c, Vector2(pond.position.x + pond.size.x - 16.0,
		pond.position.y + pond.size.y - 24.0), -1.0)
	for k in 4:
		var fp := Vector2(pond.position.x + 34.0 + float(k % 2) * (pond.size.x - 68.0),
			pond.position.y + 36.0 + float(k / 2) * (pond.size.y - 72.0))
		for p in 5:
			var pa: float = TAU * float(p) / 5.0
			c.draw_circle(fp + Vector2(cos(pa), sin(pa)) * 10.0, 9.0,
				Color(0.98, 0.62, 0.78, 0.9))
		c.draw_circle(fp, 7.0, Color(1.0, 0.85, 0.40))
	# Frog eyes peeking from the bank when a hop is due soon.
	if frog_cell < 0 and slides_until_frog <= 2 and frog_anim.is_empty():
		var peek := Vector2(720.0 - 62.0, 212.0 + sin(time_alive * 3.0) * 3.0)
		c.draw_circle(peek, 26.0, Color(0.30, 0.78, 0.38))
		for side in [-1.0, 1.0]:
			var eye: Vector2 = peek + Vector2(side * 13.0, -20.0)
			c.draw_circle(eye, 10.0, Color(0.30, 0.78, 0.38))
			c.draw_circle(eye, 7.5, Color(1, 1, 1))
			c.draw_circle(eye + Vector2(-2, 1), 3.6, Color(0.08, 0.14, 0.10))
	# Empty spaces: dark water, ghost number, ripple; frog space ringed.
	for i in cell_count:
		var p: Vector2 = _cell_pos(i)
		c.draw_circle(p, cs * 0.44, Color(0.04, 0.26, 0.30, 0.9))
		c.draw_arc(p, cs * 0.44, 0, TAU, 36, Color(1, 1, 1, 0.20), 2.5, true)
		if i < _tile_total():
			dtext(c, str(i + 1), p, int(cs * 0.32), Color(1, 1, 1, 0.30))
		else:
			c.draw_polygon(star_points(p, cs * 0.13, cs * 0.06),
				PackedColorArray([Color(1, 1, 1, 0.22)]))
		if int(board[i]) < 0 and i != frog_cell:
			var pulse: float = 0.5 + 0.5 * sin(time_alive * 3.2 + float(i))
			c.draw_arc(p, cs * (0.30 + 0.05 * pulse), 0, TAU, 30,
				Color(0.75, 0.98, 0.92, 0.35 + 0.30 * pulse), 3.5, true)
	# Tiles (the sliding one is drawn last, on top).
	var anim_to: int = int(anim["to"]) if not anim.is_empty() else -1
	for i in cell_count:
		var tile: int = int(board[i])
		if tile < 0 or i == anim_to:
			continue
		_draw_tile(c, _cell_pos(i), tile, i)
		if anim.is_empty() and frog_anim.is_empty():
			for nb in _neighbours(i):
				var j: int = int(nb)
				if int(board[j]) < 0 and j != frog_cell:
					var a3: float = 0.30 + 0.22 * sin(time_alive * 4.0)
					c.draw_arc(_cell_pos(i), cs * 0.465, 0, TAU, 36,
						Color(1, 1, 1, a3), 3.5, true)
					break
		if i == hint_slot and hint_timer > 0.0:
			var ha: float = 0.55 + 0.45 * sin(time_alive * 9.0)
			c.draw_arc(_cell_pos(i), cs * 0.49, 0, TAU, 36,
				Color(accent2(), ha), 6.0, true)
	if not anim.is_empty():
		var t: float = clampf(float(anim["t"]), 0.0, 1.0)
		var eased: float = t * t * (3.0 - 2.0 * t)
		var pos: Vector2 = _cell_pos(int(anim["from"])) \
			.lerp(_cell_pos(int(anim["to"])), eased)
		_draw_tile(c, pos, int(anim["tile"]), int(anim["to"]))
	# The frog: sitting on its blocked space, or mid-hop.
	if frog_cell >= 0 and frog_anim.is_empty():
		var fp2: Vector2 = _cell_pos(frog_cell)
		var bob: float = sin(time_alive * 2.6) * 3.0
		var ring_a: float = 0.55 + 0.35 * sin(time_alive * 5.0)
		for k in 8:
			var a0: float = TAU * float(k) / 8.0 + time_alive * 0.8
			c.draw_arc(fp2, cs * 0.475, a0, a0 + TAU / 12.0, 8,
				Color(1.0, 0.72, 0.30, ring_a), 5.0, true)
		_draw_frog(c, fp2 + Vector2(0, bob), cs * 0.78)
	if not frog_anim.is_empty():
		var t2: float = clampf(float(frog_anim["t"]), 0.0, 1.0)
		var from_p: Vector2 = frog_anim["from_pos"]
		var to_p: Vector2 = frog_anim["to_pos"]
		var hop: Vector2 = from_p.lerp(to_p, t2) \
			+ Vector2(0, -sin(t2 * PI) * 86.0)
		_draw_frog(c, hop, cs * 0.78, 1.0 - sin(t2 * PI) * 0.18)
	# Buttons.
	var can_undo: bool = not history.is_empty()
	rrect(c, undo_rect, 24,
		Color(0.14, 0.44, 0.34) if can_undo else Color(0.16, 0.30, 0.27),
		Color(1, 1, 1, 0.55), 2)
	dtext(c, "↩ Undo", undo_rect.get_center(), 34,
		Color(1, 1, 1, 1.0 if can_undo else 0.75))
	var can_hint: bool = hints_left > 0
	rrect(c, hint_rect, 24,
		Color(0.52, 0.40, 0.14) if can_hint else Color(0.16, 0.30, 0.27),
		Color(1, 1, 1, 0.55), 2)
	dtext(c, "Hint ×%d" % hints_left, hint_rect.get_center(), 34,
		Color(1, 1, 1, 1.0 if can_hint else 0.75))
	dtext(c, "Gold ring = home  •  Lily beside frog frees it",
		Vector2(720.0 / 2.0, 1038.0), 26, Color(0.82, 0.97, 0.86), false)
	if move_limit - moves <= 8 and state == ST_PLAYING:
		dtext(c, "%d moves left!" % (move_limit - moves),
			Vector2(720.0 / 2.0, 1074.0), 28, Color(1.0, 0.62, 0.55))
	else:
		dtext(c, "Par %d  •  Frogs freed %d" % [par, frogs_freed],
			Vector2(720.0 / 2.0, 1074.0), 26, accent(), false)
	c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

# ------------------------------------------------------------ bot
# Plan a freeing sequence with weighted A*: slide tiles through the
# one unblocked empty space until a lily pad can land beside the
# frog. Returns the first move of the plan, or {} if none is near.
func _plan_free() -> Dictionary:
	var start: Array = board.duplicate()
	var open: Array = [{"board": start, "g": 0, "f": 0.0,
		"first_from": -1, "first_to": -1}]
	var visited: Dictionary = {}
	var expansions: int = 0
	while not open.is_empty() and expansions < 1600:
		open.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			return float(a["f"]) < float(b["f"]))
		var node: Dictionary = open.pop_front()
		var b: Array = node["board"]
		var g: int = int(node["g"])
		var key: String = ""
		for v in b:
			key += str(int(v)) + ","
		if visited.has(key) and int(visited[key]) <= g:
			continue
		visited[key] = g
		expansions += 1
		if g >= 14:
			continue
		for gap_i in cell_count:
			if int(b[gap_i]) >= 0 or gap_i == frog_cell:
				continue
			for nb in _neighbours(gap_i):
				var from: int = int(nb)
				var tile: int = int(b[from])
				if tile < 0:
					continue
				var first_from: int = int(node["first_from"])
				var first_to: int = int(node["first_to"])
				if first_from < 0:
					first_from = from
					first_to = gap_i
				if _is_lily(tile) and _adjacent(gap_i, frog_cell):
					return {"from": first_from, "to": first_to}
				var nb_board: Array = b.duplicate()
				nb_board[gap_i] = tile
				nb_board[from] = -1
				# Heuristic: walk the usable gap next to the frog,
				# with a lily pad close behind it.
				var gap_dist: int = 99
				var lily_dist: int = 99
				for i in cell_count:
					if int(nb_board[i]) < 0 and i != frog_cell:
						for fnb in _neighbours(frog_cell):
							var fj: int = int(fnb)
							var d: int = absi(i % cols - fj % cols) \
								+ absi(i / cols - fj / cols)
							gap_dist = mini(gap_dist, d)
					if _is_lily(int(nb_board[i])):
						var d2: int = absi(i % cols - frog_cell % cols) \
							+ absi(i / cols - frog_cell / cols)
						lily_dist = mini(lily_dist, maxi(0, d2 - 1))
				var h: float = float(gap_dist * 2 + lily_dist)
				open.append({"board": nb_board, "g": g + 1,
					"f": float(g + 1) + 2.0 * h,
					"first_from": first_from, "first_to": first_to})
	return {}

func selftest_step(i: int) -> void:
	# Bot: replay the recorded solution one slide every 6 steps;
	# when a frog blocks a space, plan lily-pad slides to free it.
	if i % 6 != 0 or not anim.is_empty() or not frog_anim.is_empty():
		return
	if frog_cell >= 0:
		var plan: Dictionary = _plan_free()
		if not plan.is_empty():
			if _slide(int(plan["from"]), int(plan["to"])):
				bot_last_from = int(plan["from"])
				bot_last_to = int(plan["to"])
			return
		# No short plan: make any legal slide that is not a reversal.
		for gap_i in _gaps():
			var gap: int = int(gap_i)
			if gap == frog_cell:
				continue
			for nb in _neighbours(gap):
				var from: int = int(nb)
				if from == bot_last_to and gap == bot_last_from:
					continue
				if _slide(from, gap):
					bot_last_from = from
					bot_last_to = gap
					return
		return
	if solution.is_empty():
		return
	var m: Dictionary = solution[solution.size() - 1]
	if _slide(int(m["from"]), int(m["to"])):
		bot_last_from = int(m["from"])
		bot_last_to = int(m["to"])

# Menu motif (extracted verbatim from core draw_menu_art, "gardenpath" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	center.y += 30.0  # clear the menu subtitle
	# pond with a stepping-stone path, lily pads, a frog
	# sitting on the blocked space, reeds and a dragonfly
	var gps_pond := PackedVector2Array()
	for gps_k in 36:
		var gps_a: float = TAU * float(gps_k) / 36.0
		gps_pond.append(center + Vector2(cos(gps_a) * 198.0,
			sin(gps_a) * 138.0))
	c.draw_polygon(gps_pond, PackedColorArray([Color(0.06, 0.34, 0.36)]))
	var gps_inner := PackedVector2Array()
	for gps_k in 36:
		var gps_a2: float = TAU * float(gps_k) / 36.0
		gps_inner.append(center + Vector2(cos(gps_a2) * 178.0,
			sin(gps_a2) * 120.0))
	c.draw_polygon(gps_inner, PackedColorArray([Color(0.09, 0.44, 0.44)]))
	for gps_k in 4:
		var gps_rp: Vector2 = center + Vector2(
			-140.0 + float(gps_k) * 86.0,
			-78.0 + float(gps_k % 2) * 128.0)
		var gps_rr: float = 18.0 + fmod(time_alive * 10.0 \
			+ float(gps_k * 17), 24.0)
		c.draw_arc(gps_rp, gps_rr, 0, TAU, 26,
			Color(0.65, 0.95, 0.90, 0.35), 3.0, true)
	# reeds at both banks
	for gps_side in [-1.0, 1.0]:
		for gps_k in 4:
			var gps_bx: float = gps_side * (168.0 + float(gps_k) * 9.0)
			var gps_h: float = 96.0 + float((gps_k * 31) % 42)
			var gps_sway: float = sin(time_alive * 1.4 \
				+ float(gps_k)) * 5.0
			c.draw_line(center + Vector2(gps_bx, 96),
				center + Vector2(gps_bx + gps_side * 8.0 + gps_sway,
				96.0 - gps_h), Color(0.20, 0.62, 0.34), 6.0, true)
			if gps_k % 2 == 0:
				rrect(c, Rect2(center + Vector2(
					gps_bx + gps_side * 8.0 + gps_sway - 7.0,
					62.0 - gps_h), Vector2(14, 38)), 7,
					Color(0.45, 0.30, 0.16))
	# stepping stones along an S path, numbered
	var gps_stones: Array = [[-132.0, 74.0, 1], [-66.0, 30.0, 2],
		[-6.0, 66.0, 3], [52.0, 22.0, 4], [118.0, 58.0, 5]]
	for gps_si in gps_stones.size():
		var gps_sp: Vector2 = center + Vector2(
			float(gps_stones[gps_si][0]),
			float(gps_stones[gps_si][1]))
		var gps_ell := PackedVector2Array()
		for gps_k in 24:
			var gps_a3: float = TAU * float(gps_k) / 24.0
			gps_ell.append(gps_sp + Vector2(cos(gps_a3) * 40.0,
				sin(gps_a3) * 30.0))
		c.draw_polygon(gps_ell,
			PackedColorArray([Color(0.82, 0.76, 0.66)]))
		c.draw_arc(gps_sp, 34.0, 0, TAU, 28,
			Color(0.42, 0.38, 0.30), 3.0, true)
		dtext(c, str(int(gps_stones[gps_si][2])), gps_sp, 30,
			Color(0.30, 0.26, 0.20))
		if gps_si == 1:
			c.draw_arc(gps_sp, 44.0, 0, TAU, 32, accent(), 5.0, true)
	# lily pads with notch, veins and a flower
	var gps_pads: Array = [[-108.0, -52.0], [96.0, -66.0],
		[150.0, -6.0]]
	for gps_pi in gps_pads.size():
		var gps_pp: Vector2 = center + Vector2(
			float(gps_pads[gps_pi][0]) \
			+ sin(time_alive * 1.2 + float(gps_pi)) * 4.0,
			float(gps_pads[gps_pi][1]) \
			+ cos(time_alive * 1.5 + float(gps_pi)) * 3.0)
		var gps_pr: float = 42.0 if gps_pi < 2 else 32.0
		c.draw_circle(gps_pp, gps_pr, Color(0.22, 0.68, 0.34))
		c.draw_arc(gps_pp, gps_pr, 0, TAU, 32,
			Color(0.12, 0.46, 0.22), 4.0, true)
		var gps_na: float = -0.8 + float(gps_pi) * 0.7
		c.draw_polygon(PackedVector2Array([gps_pp,
			gps_pp + Vector2(cos(gps_na - 0.34),
			sin(gps_na - 0.34)) * gps_pr * 1.02,
			gps_pp + Vector2(cos(gps_na + 0.34),
			sin(gps_na + 0.34)) * gps_pr * 1.02]),
			PackedColorArray([Color(0.09, 0.44, 0.44)]))
		for gps_k in 4:
			var gps_va: float = gps_na + 0.6 \
				+ float(gps_k) * (TAU - 1.2) / 3.0
			c.draw_line(gps_pp, gps_pp + Vector2(cos(gps_va),
				sin(gps_va)) * gps_pr * 0.86,
				Color(0.42, 0.86, 0.48, 0.8), 3.0, true)
		if gps_pi == 0:
			var gps_fl: Vector2 = gps_pp + Vector2(24, -24)
			for gps_k in 5:
				var gps_pa: float = TAU * float(gps_k) / 5.0
				c.draw_circle(gps_fl + Vector2(cos(gps_pa),
					sin(gps_pa)) * 11.0, 10.0,
					Color(0.98, 0.62, 0.78))
			c.draw_circle(gps_fl, 8.0, Color(1.0, 0.85, 0.40))
	# empty space ringed in amber, frog sitting on it
	var gps_gap: Vector2 = center + Vector2(6, -58)
	c.draw_circle(gps_gap, 46.0, Color(0.04, 0.26, 0.30, 0.9))
	for gps_k in 8:
		var gps_a4: float = TAU * float(gps_k) / 8.0 \
			+ time_alive * 0.8
		c.draw_arc(gps_gap, 50.0, gps_a4, gps_a4 + TAU / 12.0, 8,
			Color(1.0, 0.72, 0.30, 0.9), 5.0, true)
	var gps_frog: Vector2 = gps_gap \
		+ Vector2(0, sin(time_alive * 2.6) * 3.0)
	for gps_side in [-1.0, 1.0]:
		c.draw_circle(gps_frog + Vector2(gps_side * 34, 20),
			16.0, Color(0.16, 0.52, 0.24))
	var gps_body := PackedVector2Array()
	for gps_k in 28:
		var gps_a5: float = TAU * float(gps_k) / 28.0
		gps_body.append(gps_frog + Vector2(cos(gps_a5) * 38.0,
			sin(gps_a5) * 32.0))
	c.draw_polygon(gps_body, PackedColorArray([Color(0.30, 0.78, 0.38)]))
	var gps_belly := PackedVector2Array()
	for gps_k in 24:
		var gps_a6: float = TAU * float(gps_k) / 24.0
		gps_belly.append(gps_frog + Vector2(cos(gps_a6) * 23.0,
			10.0 + sin(gps_a6) * 19.0))
	c.draw_polygon(gps_belly,
		PackedColorArray([Color(0.86, 0.97, 0.72)]))
	for gps_side in [-1.0, 1.0]:
		var gps_eye: Vector2 = gps_frog \
			+ Vector2(gps_side * 18, -30)
		c.draw_circle(gps_eye, 12.0, Color(0.30, 0.78, 0.38))
		c.draw_circle(gps_eye, 8.5, Color(1, 1, 1))
		c.draw_circle(gps_eye + Vector2(1, 1), 4.2,
			Color(0.08, 0.14, 0.10))
		c.draw_circle(gps_frog + Vector2(gps_side * 27, 7), 6.0,
			Color(0.98, 0.62, 0.62, 0.8))
	c.draw_arc(gps_frog + Vector2(0, -7), 16.0, PI * 0.18,
		PI * 0.82, 16, Color(0.10, 0.34, 0.16), 3.5, true)
	# dragonfly hovering over the pond
	var gps_df: Vector2 = center + Vector2(
		-58.0 + sin(time_alive * 1.1) * 16.0,
		-118.0 + cos(time_alive * 1.7) * 7.0)
	for gps_side in [-1.0, 1.0]:
		var gps_wing := PackedVector2Array()
		for gps_k in 16:
			var gps_a7: float = TAU * float(gps_k) / 16.0
			gps_wing.append(gps_df + Vector2(
				gps_side * 26.0 + cos(gps_a7) * 26.0,
				-8.0 + sin(gps_a7) * 9.0))
		c.draw_polygon(gps_wing,
			PackedColorArray([Color(0.85, 0.94, 1.0, 0.7)]))
	c.draw_line(gps_df + Vector2(0, -16), gps_df + Vector2(0, 30),
		Color(0.20, 0.62, 0.72), 7.0, true)
	c.draw_circle(gps_df + Vector2(0, -20), 8.0,
		Color(0.20, 0.62, 0.72))
	c.draw_circle(gps_df + Vector2(-4, -22), 3.0, Color(0.08, 0.14, 0.18))
	c.draw_circle(gps_df + Vector2(4, -22), 3.0, Color(0.08, 0.14, 0.18))
