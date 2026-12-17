# Clock Tower Slider — sliding number tiles on a clock face. The
# twelve hour tiles sit on the outer rim and slide around it, wrapping
# from 12 back to 1 (and 1 back to 12) with no edge to stop them.
# Spokes lead to a centre hub on early towers, then to inner rings of
# extra numbered tiles, so tiles can loop the rim and cut across the
# face. Every level is scrambled backwards from the solved clock with
# legal slides, so it is always solvable; par is the scramble length.
# Each slide advances the minute hand one minute.
extends "res://scripts/core.gd"

const TOWER_NAMES: Array[String] = ["Dawn Tower", "Noon Tower",
	"Dusk Tower", "Midnight Tower", "Harbour Tower", "Cathedral Tower"]

var tier: int = 0              # 0 hub, 1 inner ring of 6, 2 inner ring of 12
var slot_count: int = 13
var gap_home: int = 12
var board: Array = []          # slot -> tile id (tile home slot), -1 = gap
var gap: int = 12
var moves: int = 0
var move_limit: int = 60
var par: int = 24
var history: Array = []        # past moves {from, to} for undo
var solution: Array = []       # stack of moves back to solved (top = back)
var home_bonus_paid: Dictionary = {}
var anim: Dictionary = {}      # {tile, from, to, t} sliding tile
var undo_rect := Rect2()
var hint_rect := Rect2()
var hints_left: int = 3
var hint_slot: int = -1
var hint_timer: float = 0.0
var press_slot: int = -1
var press_pos := Vector2.ZERO
var swipe_done: bool = false
var shuffle_count: int = 0

func game_config() -> Dictionary:
	return {
		"title": "Clock Tower Slider",
		"subtitle": "Slide the hours around the rim.",
		"howto": "Tap a numbered tile next to the empty slot to slide it in. The twelve hour tiles travel around the clock rim — and the rim wraps, so a tile can loop from 12 back to 1, or from 1 back to 12. There is no edge.\n\nSpokes cut across the face: early towers have a centre hub, later towers add inner rings of extra tiles. Put every tile on its matching ghost number before your moves run out. A gold frame means a tile is home; a warm glow means it sits next to home.\n\nEvery slide ticks the minute hand forward. Undo refunds a move (score -5); Hint ×3 lights the next tile to slide (score -25). Beating par earns a bonus.",
		"hint": "Tiles wrap from 12 back to 1",
		"motif": "clocktower",
		"has_levels": true,
		"bg_top": Color(0.090, 0.071, 0.188), "bg_bot": Color(0.051, 0.039, 0.141),
		"accent": Color(0.949, 0.722, 0.294), "accent2": Color(0.310, 0.847, 0.784),
		"panel": Color(0.078, 0.063, 0.165, 0.94),
	}

func _face_center() -> Vector2:
	return Vector2(720.0 / 2.0, 575.0)

func _layout() -> void:
	undo_rect = Rect2(56.0, 920.0, 272.0, 84.0)
	hint_rect = Rect2(720.0 - 328.0, 920.0, 272.0, 84.0)

func _inner_count() -> int:
	if tier == 1:
		return 6
	if tier == 2:
		return 12
	return 0

func _slot_pos(slot: int) -> Vector2:
	var ctr: Vector2 = _face_center()
	if slot < 12:
		var a: float = -PI / 2.0 + float(slot) * TAU / 12.0
		return ctr + Vector2(cos(a), sin(a)) * 250.0
	if tier == 0:
		return ctr
	var j: int = slot - 12
	var n: int = _inner_count()
	var a2: float = -PI / 2.0 + float(j) * TAU / float(n)
	return ctr + Vector2(cos(a2), sin(a2)) * 138.0

func _slot_radius(slot: int) -> float:
	if slot < 12:
		return 56.0
	if tier == 0:
		return 54.0
	return 50.0 if tier == 1 else 38.0

# The rim wraps: outer slot 11 (eleven) neighbours slot 0 (twelve),
# and slot 0 neighbours slot 1 — tiles loop 12 -> 1 -> 2 ... -> 12.
func _neighbours(slot: int) -> Array:
	var out: Array = []
	if slot < 12:
		out.append((slot + 1) % 12)
		out.append((slot + 11) % 12)
		if tier == 0:
			if slot % 3 == 0:
				out.append(12)
		elif tier == 1:
			if slot % 2 == 0:
				out.append(12 + slot / 2)
		else:
			out.append(12 + slot)
	elif tier == 0:
		out.append(0)
		out.append(3)
		out.append(6)
		out.append(9)
	else:
		var n: int = _inner_count()
		var j: int = slot - 12
		out.append(12 + (j + 1) % n)
		out.append(12 + (j + n - 1) % n)
		if tier == 1:
			out.append(j * 2)
		else:
			out.append(j)
	return out

func _tile_label(tile: int) -> String:
	if tile == 0:
		return "12"
	return str(tile)

func reset_game() -> void:
	if level <= 2:
		tier = 0
	elif level <= 5:
		tier = 1
	else:
		tier = 2
	slot_count = 13 if tier == 0 else 12 + _inner_count()
	gap_home = 12
	_layout()
	var base_len: int = 22 if tier == 0 else (34 if tier == 1 else 48)
	var target_len: int = base_len + mini(level, 8)
	var best: Dictionary = {}
	var best_rank: int = -1
	for attempt in 16:
		var result: Dictionary = _scramble(target_len, attempt)
		var rank: int = int(result["rank"])
		if rank > best_rank:
			best_rank = rank
			best = result
		if rank >= slot_count - 2:
			break
	board = best["board"]
	gap = int(best["gap"])
	solution = best["solution"]
	par = solution.size()
	move_limit = par + maxi(24, par * 3 / 4)
	moves = 0
	history.clear()
	home_bonus_paid.clear()
	anim.clear()
	hints_left = 3
	hint_slot = -1
	hint_timer = 0.0
	press_slot = -1

# Build the solved clock, then slide tiles legally target_len times
# (rim slides wrap 12 <-> 1). Reverse-scrambling guarantees a solution.
func _scramble(target_len: int, attempt: int) -> Dictionary:
	var b: Array = []
	for i in slot_count:
		b.append(i)
	var g: int = gap_home
	b[g] = -1
	var r := RandomNumberGenerator.new()
	r.seed = 9517 + level * 1319 + attempt * 7919 + shuffle_count * 104729
	var scramble_moves: Array = []
	var last_from: int = -1
	var guard: int = 0
	while scramble_moves.size() < target_len and guard < 900:
		guard += 1
		var cand: Array = []
		for nb in _neighbours(g):
			var ci: int = int(nb)
			if ci == last_from:
				continue
			cand.append(ci)
		if cand.is_empty():
			break
		var from: int = int(cand[r.randi_range(0, cand.size() - 1)])
		b[g] = b[from]
		b[from] = -1
		scramble_moves.append({"from": from, "to": g})
		last_from = g
		g = from
	var displaced: int = 0
	for i in slot_count:
		if int(b[i]) >= 0 and int(b[i]) != i:
			displaced += 1
	if displaced == 0:
		var nbs: Array = _neighbours(g)
		var from2: int = int(nbs[0])
		b[g] = b[from2]
		b[from2] = -1
		scramble_moves.append({"from": from2, "to": g})
		g = from2
		displaced = 1
	var sol: Array = []
	for m in scramble_moves:
		sol.append({"from": m["to"], "to": m["from"]})
	return {"board": b, "gap": g, "solution": sol, "rank": displaced}

func _home_count() -> int:
	var count: int = 0
	for i in slot_count:
		if int(board[i]) == i:
			count += 1
	return count

func _tile_total() -> int:
	return slot_count - 1

func _is_solved() -> bool:
	for i in slot_count:
		if i == gap_home:
			if int(board[i]) != -1:
				return false
		elif int(board[i]) != i:
			return false
	return true

func _near_home(tile: int, slot: int) -> bool:
	if tile == slot:
		return false
	for nb in _neighbours(tile):
		if int(nb) == slot:
			return true
	return false

func _slide(from: int, to: int, is_undo: bool = false) -> bool:
	if not anim.is_empty():
		return false
	if from < 0 or from >= slot_count or to != gap or int(board[from]) < 0:
		return false
	var legal: bool = false
	for nb in _neighbours(from):
		if int(nb) == to:
			legal = true
	if not legal:
		return false
	var tile: int = int(board[from])
	board[to] = tile
	board[from] = -1
	gap = from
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
	else:
		moves += 1
		history.append({"from": from, "to": to})
		add_score(5)
		# Tick-tock: pitch alternates like a clock escapement.
		sfx("bounce", 1.25 if moves % 2 == 0 else 0.95)
		buzz(12)
		if tile == to and not home_bonus_paid.has(tile):
			home_bonus_paid[tile] = true
			add_score(60, Vector2(720.0 / 2.0, 1090.0), accent())
			burst(_slot_pos(to), accent(), 20, 270.0)
			sfx("success", 1.05)
	return true

func _undo() -> void:
	if history.is_empty() or not anim.is_empty():
		sfx("tap", 0.6)
		return
	var m: Dictionary = history[history.size() - 1]
	history.pop_back()
	if not _slide(int(m["to"]), int(m["from"]), true):
		history.append(m)

func _use_hint() -> void:
	if hints_left <= 0 or solution.is_empty() or not anim.is_empty():
		sfx("tap", 0.6)
		return
	hints_left -= 1
	var top: Dictionary = solution[solution.size() - 1]
	hint_slot = int(top["from"])
	hint_timer = 1.6
	score = maxi(0, score - 25)
	_update_hud()
	popup(Vector2(720.0 / 2.0, 1090.0), "Slide the lit tile", accent2())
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
	var best: int = -1
	var best_d: float = 1e12
	for i in slot_count:
		var d: float = pos.distance_squared_to(_slot_pos(i))
		if d < best_d:
			best_d = d
			best = i
	if best < 0 or best_d > pow(_slot_radius(best) + 16.0, 2.0):
		return
	press_slot = best
	if int(board[best]) >= 0:
		if not _slide(best, gap):
			sfx("tap", 0.65)
			do_shake(2.0)
		else:
			swipe_done = true

func drag(pos: Vector2, _rel: Vector2) -> void:
	pos -= _scene_off()  # Patch Pass 4 viewport
	if swipe_done or press_slot < 0 or int(board[press_slot]) < 0:
		return
	if pos.distance_to(press_pos) < 40.0:
		return
	# A swipe on a tile beside the gap slides it in, rim wrap included.
	_slide(press_slot, gap)
	swipe_done = true

func release(_pos: Vector2) -> void:
	press_slot = -1

func tick_game(delta: float) -> void:
	if hint_timer > 0.0:
		hint_timer -= delta
		if hint_timer <= 0.0:
			hint_slot = -1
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
		add_score(400 + left * 10 + par_bonus, Vector2(720.0 / 2.0, 1090.0),
			accent())
		burst(_face_center(), accent(), 44, 390.0)
		sfx("levelup", 1.0)
		game_over(true, "%s chimes! Solved in %d moves (par %d)." %
			[TOWER_NAMES[(level - 1) % TOWER_NAMES.size()], moves, par])
	elif moves >= move_limit:
		game_over(false, "Out of moves — %d of %d tiles home. Loop tiles round the rim and try again!" %
			[_home_count(), _tile_total()])

func hud_text() -> String:
	return "Lv %d Home %d/%d" % [level, _home_count(), _tile_total()]

# ------------------------------------------------------------ tile art
func _tile_color(tile: int) -> Color:
	if tile >= 12:
		var inner_cols: Array[Color] = [Color(0.36, 0.52, 0.72),
			Color(0.30, 0.62, 0.58), Color(0.48, 0.44, 0.72),
			Color(0.62, 0.50, 0.36)]
		return inner_cols[(tile - 12) % inner_cols.size()]
	var quad: int = tile / 3
	var cols: Array[Color] = [Color(0.94, 0.62, 0.20),
		Color(0.16, 0.66, 0.62), Color(0.88, 0.38, 0.48),
		Color(0.52, 0.42, 0.88)]
	return cols[quad % cols.size()]

func _draw_tile(c: Control, pos: Vector2, tile: int, slot: int) -> void:
	var r: float = _slot_radius(slot)
	var home: bool = tile == slot
	var near: bool = _near_home(tile, slot)
	if home:
		var pulse: float = 0.5 + 0.5 * sin(time_alive * 5.0 + float(tile))
		c.draw_circle(pos, r + 7.0, Color(1.0, 0.84, 0.38, 0.35 + 0.25 * pulse))
	elif near:
		var pulse2: float = 0.5 + 0.5 * sin(time_alive * 4.2 + float(tile))
		c.draw_circle(pos, r + 5.0, Color(1.0, 0.72, 0.30, 0.18 + 0.14 * pulse2))
	c.draw_circle(pos + Vector2(0, 4), r, Color(0, 0, 0, 0.35))
	c.draw_circle(pos, r, _tile_color(tile))
	c.draw_arc(pos, r, 0, TAU, 40, Color(0.16, 0.12, 0.28), 4.0, true)
	c.draw_arc(pos, r * 0.80, 0, TAU, 36, Color(1, 1, 1, 0.45), 2.5, true)
	c.draw_circle(pos + Vector2(-r * 0.34, -r * 0.40), r * 0.20,
		Color(1, 1, 1, 0.35))
	var fsize: int = 42 if slot < 12 else (38 if tier == 1 else 32)
	if tile >= 10:
		fsize = int(float(fsize) * 0.82)
	# Patch Pass 8: dark numerals (white was CR 2.18-4.33 on tiles)
	dtext(c, _tile_label(tile), pos, fsize, Color(0.08, 0.06, 0.18))
	if home:
		c.draw_arc(pos, r - 3.0, 0, TAU, 40, Color(1.0, 0.86, 0.40), 4.5, true)
		var sp: Vector2 = pos + Vector2(r * 0.62, -r * 0.62)
		c.draw_polygon(star_points(sp, 12.0, 5.5, time_alive * 1.5),
			PackedColorArray([Color(1.0, 0.90, 0.50)]))

func _draw_gear(c: Control, pos: Vector2, r: float, rot: float,
		colr: Color) -> void:
	for i in 8:
		var a: float = rot + float(i) * TAU / 8.0
		var dir := Vector2(cos(a), sin(a))
		var side := Vector2(-dir.y, dir.x)
		c.draw_polygon(PackedVector2Array([
			pos + dir * r * 0.78 + side * r * 0.20,
			pos + dir * r * 1.08 + side * r * 0.13,
			pos + dir * r * 1.08 - side * r * 0.13,
			pos + dir * r * 0.78 - side * r * 0.20]),
			PackedColorArray([colr]))
	c.draw_circle(pos, r * 0.84, colr)
	c.draw_circle(pos, r * 0.38, Color(0.10, 0.09, 0.22))
	c.draw_arc(pos, r * 0.60, 0, TAU, 28, Color(1, 1, 1, 0.28), 3.0, true)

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
	if ox() > 0.0 or oy() > 0.0:
		# stretch background band to the screen edges
		c.draw_rect(Rect2(0, 1124 + oy(), W(), H() - 1124 - oy()), Color(0.11, 0.10, 0.24, 0.95))
	c.draw_set_transform(scene_off(), 0.0, Vector2.ONE)
	_layout()
	var ctr: Vector2 = _face_center()
	# Night rooftops behind the tower.
	c.draw_circle(Vector2(96, 210), 34.0, Color(0.97, 0.94, 0.82))
	c.draw_circle(Vector2(112, 198), 30.0, bg_top())
	var roof := PackedVector2Array([Vector2(0, 1280), Vector2(0, 1120),
		Vector2(90, 1064), Vector2(180, 1120), Vector2(270, 1080),
		Vector2(360, 1130), Vector2(450, 1076), Vector2(545, 1124),
		Vector2(635, 1068), Vector2(720, 1124), Vector2(720, 1280)])
	c.draw_polygon(roof, PackedColorArray([Color(0.11, 0.10, 0.24, 0.95)]))
	for i in 12:
		var wx: float = 44.0 + float(i % 6) * 122.0
		var wy: float = 1168.0 + float(i / 6) * 56.0
		rrect(c, Rect2(wx, wy, 18, 24), 4, Color(1.0, 0.80, 0.42, 0.55))
	# Stone tower body and spire behind the clock face.
	rrect(c, Rect2(ctr.x - 238, 300, 476, 640), 26, Color(0.20, 0.18, 0.34),
		Color(0.42, 0.38, 0.62), 3)
	for row in 9:
		var by: float = 336.0 + float(row) * 68.0
		c.draw_line(Vector2(ctr.x - 232, by), Vector2(ctr.x - 150, by),
			Color(1, 1, 1, 0.10), 3.0, true)
		c.draw_line(Vector2(ctr.x + 150, by), Vector2(ctr.x + 232, by),
			Color(1, 1, 1, 0.10), 3.0, true)
	c.draw_polygon(PackedVector2Array([Vector2(ctr.x - 268, 322),
		Vector2(ctr.x + 268, 322), Vector2(ctr.x, 196)]),
		PackedColorArray([Color(0.30, 0.22, 0.48)]))
	c.draw_polygon(PackedVector2Array([Vector2(ctr.x - 268, 322),
		Vector2(ctr.x, 196), Vector2(ctr.x, 322)]),
		PackedColorArray([Color(0.38, 0.28, 0.58)]))
	c.draw_line(Vector2(ctr.x, 196), Vector2(ctr.x, 158),
		Color(0.85, 0.70, 0.35), 6.0, true)
	c.draw_polygon(star_points(Vector2(ctr.x, 146), 17.0, 8.0,
		time_alive * 0.8), PackedColorArray([accent()]))
	# Goal card under the HUD.
	var bar := Rect2(28.0, 104.0, 720.0 - 56.0, 66.0)
	rrect(c, bar, 20, panel_col(), Color(1, 1, 1, 0.30), 2)
	dtext(c, TOWER_NAMES[(level - 1) % TOWER_NAMES.size()],
		Vector2(312.0, bar.get_center().y - 15.0), 31, accent())
	var ring_text: String = "hub" if tier == 0 else ("inner 6" if tier == 1 else "inner 12")
	dtext(c, "%d tiles • %s • Moves %d/%d • Par %d" %
		[_tile_total(), ring_text, moves, move_limit, par],
		Vector2(312.0, bar.get_center().y + 19.0), 26, ink(), false)
	var mini_ctr := Vector2(720.0 - 86.0, bar.get_center().y)
	c.draw_circle(mini_ctr, 27.0, Color(0.13, 0.12, 0.30))
	c.draw_arc(mini_ctr, 27.0, 0, TAU, 32, accent(), 3.0, true)
	for i in 12:
		var ma: float = -PI / 2.0 + float(i) * TAU / 12.0
		c.draw_circle(mini_ctr + Vector2(cos(ma), sin(ma)) * 19.0, 3.4,
			accent2() if int(board[i]) == i else Color(1, 1, 1, 0.55))
	var min_a: float = -PI / 2.0 + float(moves % 60) * TAU / 60.0
	c.draw_line(mini_ctr, mini_ctr + Vector2(cos(min_a), sin(min_a)) * 15.0,
		Color(1, 1, 1, 0.9), 3.0, true)
	# Wrap-around arc over the top of the rim, 11 -> 12 -> 1.
	var wrap_pill := Rect2(ctr.x - 132.0, 206.0, 264.0, 42.0)
	rrect(c, wrap_pill, 21, Color(0, 0, 0, 0.62), accent(), 2)
	dtext(c, "12 wraps to 1", wrap_pill.get_center(), 27, accent())
	c.draw_arc(ctr, 330.0, -PI / 2.0 - TAU / 12.0, -PI / 2.0 + TAU / 12.0,
		24, Color(accent(), 0.85), 5.0, true)
	for sgn in [-1.0, 1.0]:
		var aa: float = -PI / 2.0 + sgn * TAU / 12.0
		var tip: Vector2 = ctr + Vector2(cos(aa), sin(aa)) * 330.0
		var tang: Vector2 = Vector2(-sin(aa), cos(aa)) * sgn
		var norm: Vector2 = Vector2(cos(aa), sin(aa))
		c.draw_polygon(PackedVector2Array([tip + tang * 16.0,
			tip - tang * 8.0 + norm * 9.0, tip - tang * 8.0 - norm * 9.0]),
			PackedColorArray([accent()]))
	# Clock face: brass rim, navy dial, minute ticks.
	c.draw_circle(ctr + Vector2(0, 8), 324.0, Color(0, 0, 0, 0.40))
	c.draw_circle(ctr, 324.0, Color(0.55, 0.42, 0.20))
	c.draw_circle(ctr, 306.0, Color(0.13, 0.12, 0.30))
	c.draw_arc(ctr, 306.0, 0, TAU, 64, Color(0.85, 0.70, 0.35), 4.0, true)
	for i in 60:
		var ta: float = float(i) * TAU / 60.0
		var tdir := Vector2(cos(ta), sin(ta))
		var long_tick: bool = i % 5 == 0
		c.draw_line(ctr + tdir * (292.0 if long_tick else 298.0),
			ctr + tdir * 304.0, Color(1, 1, 1, 0.55 if long_tick else 0.28),
			4.0 if long_tick else 2.0, true)
	# Spokes from hub / inner ring out to the rim.
	for i in slot_count:
		for nb in _neighbours(i):
			var j: int = int(nb)
			if j > i:
				var rim_link: bool = i < 12 and j < 12
				if not rim_link:
					c.draw_line(_slot_pos(i), _slot_pos(j),
						Color(0.85, 0.70, 0.35, 0.30), 7.0, true)
	c.draw_arc(ctr, 250.0, 0, TAU, 64, Color(0.85, 0.70, 0.35, 0.35), 5.0, true)
	if tier > 0:
		c.draw_arc(ctr, 138.0, 0, TAU, 48, Color(0.85, 0.70, 0.35, 0.35), 5.0, true)
	# Gears turning behind the inner ring / hub.
	_draw_gear(c, ctr + Vector2(-86, 74), 56.0, time_alive * 0.35,
		Color(0.42, 0.34, 0.20, 0.85))
	_draw_gear(c, ctr + Vector2(92, 66), 44.0, -time_alive * 0.48,
		Color(0.36, 0.40, 0.52, 0.85))
	_draw_gear(c, ctr + Vector2(0, -96), 38.0, time_alive * 0.55,
		Color(0.42, 0.34, 0.20, 0.75))
	# Hands: each slide advances the minute hand one minute.
	var minute_a: float = -PI / 2.0 + float(moves) * TAU / 60.0
	var hour_a: float = -PI / 2.0 + float(moves) * TAU / 720.0 - 0.9
	var second_a: float = -PI / 2.0 + time_alive * TAU / 60.0
	c.draw_line(ctr, ctr + Vector2(cos(hour_a), sin(hour_a)) * 168.0,
		Color(0.92, 0.80, 0.52), 15.0, true)
	c.draw_line(ctr, ctr + Vector2(cos(minute_a), sin(minute_a)) * 228.0,
		Color(0.97, 0.90, 0.68), 10.0, true)
	c.draw_line(ctr - Vector2(cos(second_a), sin(second_a)) * 44.0,
		ctr + Vector2(cos(second_a), sin(second_a)) * 238.0,
		Color(0.92, 0.36, 0.34, 0.85), 4.0, true)
	# Ghost numbers on every slot, then the tiles.
	for i in slot_count:
		var p: Vector2 = _slot_pos(i)
		var r: float = _slot_radius(i)
		c.draw_circle(p, r - 2.0, Color(0.08, 0.08, 0.20, 0.88))
		c.draw_arc(p, r - 2.0, 0, TAU, 36, Color(1, 1, 1, 0.22), 2.5, true)
		if i != gap_home:
			var gf: int = 34 if i < 12 else 28
			dtext(c, _tile_label(i), p, gf, Color(1, 1, 1, 0.55))
		else:
			c.draw_polygon(star_points(p, 20.0, 9.0),
				PackedColorArray([Color(1, 1, 1, 0.20)]))
	var anim_to: int = int(anim["to"]) if not anim.is_empty() else -1
	for i in slot_count:
		var tile: int = int(board[i])
		if tile < 0:
			var gp: Vector2 = _slot_pos(i)
			var pulse3: float = 0.5 + 0.5 * sin(time_alive * 3.0)
			c.draw_arc(gp, _slot_radius(i) * (0.55 + 0.10 * pulse3), 0, TAU,
				32, Color(1.0, 0.92, 0.70, 0.40 + 0.30 * pulse3), 4.0, true)
			continue
		if i == anim_to:
			continue
		_draw_tile(c, _slot_pos(i), tile, i)
		if anim.is_empty():
			for nb in _neighbours(i):
				if int(nb) == gap:
					var a3: float = 0.35 + 0.25 * sin(time_alive * 4.0)
					c.draw_arc(_slot_pos(i), _slot_radius(i) + 3.0, 0, TAU,
						36, Color(1, 1, 1, a3), 3.5, true)
		if i == hint_slot and hint_timer > 0.0:
			var ha: float = 0.55 + 0.45 * sin(time_alive * 9.0)
			c.draw_arc(_slot_pos(i), _slot_radius(i) + 8.0, 0, TAU, 36,
				Color(accent2(), ha), 6.0, true)
	# Sliding tile on top: rim slides sweep along the arc, wrapping
	# through 12 -> 1; spoke slides travel in a straight line.
	if not anim.is_empty():
		var t: float = clampf(float(anim["t"]), 0.0, 1.0)
		var eased: float = t * t * (3.0 - 2.0 * t)
		var from_i: int = int(anim["from"])
		var to_i: int = int(anim["to"])
		var pos: Vector2
		var same_ring: bool = (from_i < 12 and to_i < 12) or \
			(tier > 0 and from_i >= 12 and to_i >= 12)
		if same_ring:
			var ring_n: int = 12 if from_i < 12 else _inner_count()
			var ring_r: float = 250.0 if from_i < 12 else 138.0
			var a_from: float = -PI / 2.0 + \
				float(from_i % ring_n if from_i < 12 else from_i - 12) * \
				TAU / float(ring_n)
			var a_to: float = -PI / 2.0 + \
				float(to_i % ring_n if to_i < 12 else to_i - 12) * \
				TAU / float(ring_n)
			var da: float = wrapf(a_to - a_from, -PI, PI)
			var aa2: float = a_from + da * eased
			pos = ctr + Vector2(cos(aa2), sin(aa2)) * ring_r
		else:
			pos = _slot_pos(from_i).lerp(_slot_pos(to_i), eased)
		_draw_tile(c, pos, int(anim["tile"]), to_i)
	# Centre cap over the hands (the hub tile covers it on tier 0).
	if tier > 0:
		c.draw_circle(ctr, 30.0, Color(0.55, 0.42, 0.20))
		c.draw_circle(ctr, 21.0, Color(0.85, 0.70, 0.35))
		c.draw_circle(ctr, 9.0, Color(0.30, 0.22, 0.12))
	# Buttons.
	var can_undo: bool = not history.is_empty()
	rrect(c, undo_rect, 24, Color(0.30, 0.24, 0.52) if can_undo else Color(0.24, 0.22, 0.34),
		Color(1, 1, 1, 0.55), 2)
	dtext(c, "↩ Undo", undo_rect.get_center(), 34,
		Color(1, 1, 1, 1.0 if can_undo else 0.55))
	var can_hint: bool = hints_left > 0
	rrect(c, hint_rect, 24, Color(0.52, 0.36, 0.14) if can_hint else Color(0.24, 0.22, 0.34),
		Color(1, 1, 1, 0.55), 2)
	dtext(c, "Hint ×%d" % hints_left, hint_rect.get_center(), 34,
		Color(1, 1, 1, 1.0 if can_hint else 0.55))
	# Legend + status under the buttons.
	dtext(c, "Gold frame = home   •   Warm glow = next to home",
		Vector2(720.0 / 2.0, 1096.0), 26, Color(1.0, 0.86, 0.58), false)
	if move_limit - moves <= 6 and state == ST_PLAYING:
		dtext(c, "%d moves left!" % (move_limit - moves),
			Vector2(720.0 / 2.0, 1136.0), 28, Color(1.0, 0.62, 0.55))
	else:
		dtext(c, "Tiles home %d/%d  •  Minute hand ticks each slide" %
			[_home_count(), _tile_total()], Vector2(720.0 / 2.0, 1136.0), 26,
			accent2(), false)
	c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

func selftest_step(i: int) -> void:
	# Bot: replay the recorded solution one slide every 4 steps, so
	# tiles visibly loop the rim (12 -> 1 included) and land home.
	if i % 4 != 0 or not anim.is_empty() or solution.is_empty():
		return
	var m: Dictionary = solution[solution.size() - 1]
	_slide(int(m["from"]), int(m["to"]))

# Menu motif (extracted verbatim from core draw_menu_art, "clocktower" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	# tower with spire, rim tiles wrapping 12 -> 1, gears below
	c.draw_circle(center + Vector2(-122, -104), 24.0,
		Color(0.97, 0.94, 0.82))
	c.draw_circle(center + Vector2(-110, -114), 21.0,
		Color(0.13, 0.11, 0.30))
	# stone tower body and spire roof
	rrect(c, Rect2(center + Vector2(-80, -52), Vector2(160, 184)),
		16, Color(0.24, 0.22, 0.42), Color(0.48, 0.44, 0.68), 3)
	for ct_row in 4:
		var ct_by: float = 56.0 + float(ct_row) * 24.0
		c.draw_line(center + Vector2(-74, ct_by),
			center + Vector2(-38, ct_by), Color(1, 1, 1, 0.14), 3.0, true)
		c.draw_line(center + Vector2(38, ct_by),
			center + Vector2(74, ct_by), Color(1, 1, 1, 0.14), 3.0, true)
	c.draw_polygon(PackedVector2Array([
		center + Vector2(-102, -48), center + Vector2(102, -48),
		center + Vector2(0, -120)]),
		PackedColorArray([Color(0.36, 0.27, 0.56)]))
	c.draw_polygon(PackedVector2Array([
		center + Vector2(-102, -48), center + Vector2(0, -120),
		center + Vector2(0, -48)]),
		PackedColorArray([Color(0.44, 0.34, 0.66)]))
	c.draw_polygon(star_points(center + Vector2(0, -122), 10.0, 4.5,
		time_alive * 0.8), PackedColorArray([accent()]))
	# arched door and lit windows at the tower base
	rrect(c, Rect2(center + Vector2(-21, 84), Vector2(42, 48)), 18,
		Color(0.16, 0.12, 0.28), Color(0.85, 0.70, 0.35), 3)
	rrect(c, Rect2(center + Vector2(-66, 92), Vector2(20, 26)), 5,
		Color(1.0, 0.80, 0.42), Color(0.48, 0.44, 0.68), 2)
	rrect(c, Rect2(center + Vector2(46, 92), Vector2(20, 26)), 5,
		Color(1.0, 0.80, 0.42), Color(0.48, 0.44, 0.68), 2)
	# clock face: brass rim, navy dial
	var ct_face := center + Vector2(0, -8)
	c.draw_circle(ct_face + Vector2(0, 5), 90.0, Color(0, 0, 0, 0.35))
	c.draw_circle(ct_face, 90.0, Color(0.55, 0.42, 0.20))
	c.draw_circle(ct_face, 80.0, Color(0.13, 0.12, 0.30))
	c.draw_arc(ct_face, 80.0, 0, TAU, 48, Color(0.85, 0.70, 0.35), 3.5, true)
	# gears turning behind the hands
	for ct_g in 2:
		var ct_gp := ct_face + Vector2(-34.0 + float(ct_g) * 68.0, 30)
		var ct_rot: float = time_alive * (0.4 if ct_g == 0 else -0.55)
		for ct_t in 8:
			var ct_a: float = ct_rot + float(ct_t) * TAU / 8.0
			var ct_dir := Vector2(cos(ct_a), sin(ct_a))
			var ct_side := Vector2(-ct_dir.y, ct_dir.x)
			c.draw_polygon(PackedVector2Array([
				ct_gp + ct_dir * 15.0 + ct_side * 4.0,
				ct_gp + ct_dir * 21.0 + ct_side * 2.6,
				ct_gp + ct_dir * 21.0 - ct_side * 2.6,
				ct_gp + ct_dir * 15.0 - ct_side * 4.0]),
				PackedColorArray([Color(0.48, 0.40, 0.24)]))
		c.draw_circle(ct_gp, 16.0, Color(0.52, 0.44, 0.27))
		c.draw_circle(ct_gp, 7.0, Color(0.13, 0.12, 0.30))
	# hour tiles around the rim, gap at the top
	var ct_cols: Array = [Color(0.94, 0.62, 0.20),
		Color(0.16, 0.66, 0.62), Color(0.88, 0.38, 0.48),
		Color(0.52, 0.42, 0.88)]
	for ct_i in 12:
		var ct_a2: float = -PI / 2.0 + float(ct_i) * TAU / 12.0
		var ct_tp := ct_face + Vector2(cos(ct_a2), sin(ct_a2)) * 60.0
		if ct_i == 0:
			c.draw_circle(ct_tp, 16.0, Color(0.08, 0.08, 0.20))
			c.draw_arc(ct_tp, 16.0, 0, TAU, 24,
				Color(1, 1, 1, 0.45), 2.5, true)
			dtext(c, "12", ct_tp, 19, Color(1, 1, 1, 0.85))
		else:
			var ct_col: Color = ct_cols[(ct_i / 3) % 4]
			c.draw_circle(ct_tp, 16.5, ct_col)
			c.draw_arc(ct_tp, 16.5, 0, TAU, 24,
				Color(0.16, 0.12, 0.28), 2.5, true)
			c.draw_circle(ct_tp + Vector2(-5, -6), 4.0,
				Color(1, 1, 1, 0.40))
			if ct_i == 1 or ct_i == 11:
				dtext(c, str(ct_i), ct_tp, 20,
					Color(0.08, 0.06, 0.18))
	# hands at ten past ten, red second hand sweeping
	var ct_min: float = -PI / 2.0 + TAU / 6.0
	var ct_hour: float = -PI / 2.0 - TAU / 6.0
	c.draw_line(ct_face,
		ct_face + Vector2(cos(ct_hour), sin(ct_hour)) * 38.0,
		Color(0.92, 0.80, 0.52), 9.0, true)
	c.draw_line(ct_face,
		ct_face + Vector2(cos(ct_min), sin(ct_min)) * 50.0,
		Color(0.97, 0.90, 0.68), 7.0, true)
	var ct_sec: float = -PI / 2.0 + time_alive * TAU / 60.0
	c.draw_line(ct_face - Vector2(cos(ct_sec), sin(ct_sec)) * 14.0,
		ct_face + Vector2(cos(ct_sec), sin(ct_sec)) * 54.0,
		Color(0.92, 0.36, 0.34), 3.5, true)
	c.draw_circle(ct_face, 10.0, Color(0.85, 0.70, 0.35))
	c.draw_circle(ct_face, 4.5, Color(0.30, 0.22, 0.12))
	# wrap arrow looping over the top of the rim, 11 -> 12 -> 1
	c.draw_arc(ct_face, 102.0, -PI / 2.0 - TAU / 12.0,
		-PI / 2.0 + TAU / 12.0, 20, accent(), 5.0, true)
	for ct_s in [-1.0, 1.0]:
		var ct_aa: float = -PI / 2.0 + ct_s * TAU / 12.0
		var ct_tip := ct_face + Vector2(cos(ct_aa), sin(ct_aa)) * 102.0
		var ct_tang: Vector2 = Vector2(-sin(ct_aa), cos(ct_aa)) * ct_s
		var ct_norm := Vector2(cos(ct_aa), sin(ct_aa))
		c.draw_polygon(PackedVector2Array([ct_tip + ct_tang * 15.0,
			ct_tip - ct_tang * 7.0 + ct_norm * 8.5,
			ct_tip - ct_tang * 7.0 - ct_norm * 8.5]),
			PackedColorArray([accent()]))
	var ct_pill := Rect2(center + Vector2(-58, -128), Vector2(116, 36))
	rrect(c, ct_pill, 18, Color(0, 0, 0, 0.62), accent(), 2)
	dtext(c, "12 → 1", ct_pill.get_center(), 26, accent())
