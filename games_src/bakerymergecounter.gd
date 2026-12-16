# Bakery Merge Counter — a recipe-order merge game, not a slide puzzle.
# Tap the pantry tray to put ingredient tiles on the counter, then drag
# (or tap-tap) one tile onto another. Dough first, then butter or a
# filling, then glaze last: the right order completes a pastry for the
# order queue, the wrong order burns it and the burnt tile blocks its
# cell until you spend a limited bin use on it.
extends "res://scripts/core.gd"

const COLS := 4
const ROWS := 4
# tile kinds
const EMPTY := 0
const DOUGH := 1
const BUTTER := 2
const BERRY := 3
const CHOC := 4
const GLAZE := 5
const BASE_BUTTER := 10     # dough + butter
const BASE_TART := 11       # dough + berry
const BASE_BUN := 12        # dough + choc
const BASE_BERRY_CR := 13   # butter base + berry
const CROISSANT := 20
const TART := 21
const BUN := 22
const BERRY_CR := 23
const BURNT := 99

var grid: Array = []          # grid[y][x] = tile kind
var cell: float = 148.0
var origin := Vector2.ZERO
var tray_y: float = 916.0
var selected := Vector2i(-1, -1)
var drag_pos := Vector2.ZERO
var drag_start := Vector2.ZERO
var dragging: bool = false
var bin_mode: bool = false
var bin_uses: int = 4
var orders: Array = []        # {kind, patience, max_patience, value}
var served: int = 0
var serve_goal: int = 10
var strikes: int = 0
var time_left: float = 150.0
var busy: float = 0.0
var ended: bool = false
var anim: Dictionary = {}     # "x,y" -> pop timer
var msg: String = ""
var msg_t: float = 0.0
var tray_kinds := [DOUGH, BUTTER, BERRY, CHOC, GLAZE]
var kind_names := {1: "Dough", 2: "Butter", 3: "Berry", 4: "Choc", 5: "Glaze",
	10: "Croissant base", 11: "Tart base", 12: "Bun base", 13: "Berry base",
	20: "Croissant", 21: "Berry Tart", 22: "Choc Bun", 23: "Berry Croissant",
	99: "BURNT"}
var kind_short := {1: "Dough", 2: "Butter", 3: "Berry", 4: "Choc", 5: "Glaze",
	10: "Base", 11: "Tart base", 12: "Bun base", 13: "Berry base",
	20: "Croissant", 21: "Berry Tart", 22: "Choc Bun", 23: "Berry Cr.", 99: "BURNT"}
# recipe steps added to a dough tile, in order
var recipes := {20: [2, 5], 21: [3, 5], 22: [4, 5], 23: [2, 3, 5]}
var recipe_stages := {20: [1, 10, 20], 21: [1, 11, 21], 22: [1, 12, 22],
	23: [1, 10, 13, 23]}
var recipe_values := {20: 120, 21: 130, 22: 130, 23: 180}

func game_config() -> Dictionary:
	return {
		"title": "Bakery Merge Counter",
		"subtitle": "Right order, perfect pastry.",
		"howto": "Orders wait at the top — make what they ask for. Tap the pantry tray to put ingredient tiles on the counter. Drag one tile onto another — or tap a tile, then tap its partner — to merge them.\n\nRecipes run in order: dough first, then butter or a filling, then glaze last. Dough + butter + glaze makes a croissant; dough + berry + glaze a berry tart; dough + choc + glaze a choc bun (choc bun orders start at level 2). From level 3, butter base + berry + glaze makes a berry croissant.\n\nMerge in the wrong order and it burns: the burnt tile blocks its cell until you tap Bin, then tap the tile — bin uses are limited. Tap a finished pastry to serve a matching order before patience runs out. Serve the goal before the shift ends — three expired orders close the bakery!",
		"hint": "Dough, filling, then glaze last",
		"motif": "bakerycounter",
		"has_levels": true,
		"bg_top": Color(0.30, 0.14, 0.10), "bg_bot": Color(0.48, 0.24, 0.14),
		"accent": Color(1.0, 0.72, 0.32), "accent2": Color(0.98, 0.52, 0.62),
		"panel": Color(0.34, 0.17, 0.11, 0.94),
	}

func _layout() -> void:
	cell = minf((720.0 - 128.0) / COLS, 152.0)
	origin = Vector2((720.0 - cell * COLS) / 2.0, 292.0)
	tray_y = origin.y + cell * ROWS + 52.0

func reset_game() -> void:
	_layout()
	grid.clear()
	for y in ROWS:
		var row: Array = []
		for x in COLS:
			row.append(EMPTY)
		grid.append(row)
	selected = Vector2i(-1, -1)
	dragging = false
	bin_mode = false
	bin_uses = 4
	served = 0
	# Patch Pass 8: cap the goal — 58 pastries in a 150s shift (L25) is
	# beyond human tap speed even though the instant-tap bot manages it.
	serve_goal = mini(8 + level * 2, 32)
	strikes = 0
	time_left = 150.0
	busy = 0.0
	ended = false
	anim.clear()
	msg = ""
	msg_t = 0.0
	orders.clear()
	for i in 3:
		orders.append(_new_order())
	# a friendly opening counter: dough and butter ready to merge
	grid[1][1] = DOUGH
	grid[1][2] = BUTTER
	grid[2][1] = DOUGH
	anim["1,1"] = 0.0
	anim["2,1"] = 0.0
	anim["1,2"] = 0.0

func _recipe_pool() -> Array:
	if level >= 3:
		return [CROISSANT, TART, BUN, BERRY_CR]
	if level == 2:
		return [CROISSANT, TART, BUN]
	return [CROISSANT, TART]

func _new_order() -> Dictionary:
	var pool := _recipe_pool()
	var kind: int = pool[rng.randi_range(0, pool.size() - 1)]
	var patience := maxf(38.0, 58.0 - float(level) * 3.0) + rng.randf_range(0.0, 10.0)
	return {"kind": kind, "patience": patience, "max_patience": patience,
		"value": int(recipe_values[kind])}

func _center(p: Vector2i) -> Vector2:
	return origin + Vector2((p.x + 0.5) * cell, (p.y + 0.5) * cell)

func _cell_at(pos: Vector2) -> Vector2i:
	var lx := int(floor((pos.x - origin.x) / cell))
	var ly := int(floor((pos.y - origin.y) / cell))
	if lx < 0 or ly < 0 or lx >= COLS or ly >= ROWS:
		return Vector2i(-1, -1)
	return Vector2i(lx, ly)

func _tray_rect(i: int) -> Rect2:
	var bw := (720.0 - 56.0 - 5.0 * 8.0) / 6.0
	return Rect2(28.0 + float(i) * (bw + 8.0), tray_y, bw, 104.0)

func _say(text: String) -> void:
	msg = text
	msg_t = 2.6

func _empty_cells() -> Array:
	var out: Array = []
	for y in ROWS:
		for x in COLS:
			if int(grid[y][x]) == EMPTY:
				out.append(Vector2i(x, y))
	return out

func _find_kind(kind: int) -> Vector2i:
	for y in ROWS:
		for x in COLS:
			if int(grid[y][x]) == kind:
				return Vector2i(x, y)
	return Vector2i(-1, -1)

func _count_kind(kind: int) -> int:
	var n := 0
	for y in ROWS:
		for x in COLS:
			if int(grid[y][x]) == kind:
				n += 1
	return n

func _is_finished(kind: int) -> bool:
	return kind >= 20 and kind <= 23

# The recipe-order heart of the game: returns the merged kind, or -1
# when the combination is out of order and burns.
func _merge_result(a: int, b: int) -> int:
	var pair := [a, b]
	pair.sort()
	if pair == [DOUGH, BUTTER]:
		return BASE_BUTTER
	if pair == [DOUGH, BERRY]:
		return BASE_TART
	if pair == [DOUGH, CHOC]:
		return BASE_BUN
	if pair == [BERRY, BASE_BUTTER]:
		return BASE_BERRY_CR
	if pair == [GLAZE, BASE_BUTTER]:
		return CROISSANT
	if pair == [GLAZE, BASE_TART]:
		return TART
	if pair == [GLAZE, BASE_BUN]:
		return BUN
	if pair == [GLAZE, BASE_BERRY_CR]:
		return BERRY_CR
	return -1

func press(pos: Vector2) -> void:
	pos -= _scene_off()  # Patch Pass 4 viewport
	if busy > 0.0:
		return
	_layout()
	# pantry tray: five ingredients plus the bin
	for i in 6:
		if _tray_rect(i).has_point(pos):
			if i < 5:
				_spawn(int(tray_kinds[i]))
			else:
				bin_mode = not bin_mode
				selected = Vector2i(-1, -1)
				sfx("tap", 0.9)
				_say("Tap a tile to bin it" if bin_mode else "Bin put away")
			return
	var cpos := _cell_at(pos)
	if cpos.x < 0:
		return
	var kind: int = grid[cpos.y][cpos.x]
	if bin_mode:
		_bin_tile(cpos)
		return
	if selected.x >= 0 and cpos != selected:
		_drop_on(selected, cpos)
		return
	if kind == EMPTY:
		selected = Vector2i(-1, -1)
		return
	if _is_finished(kind) and selected.x < 0:
		_serve(cpos)
		return
	if kind == BURNT:
		sfx("fail", 1.1)
		popup(_center(cpos), "Burnt!", Color(1.0, 0.62, 0.45))
		_say("Bin the burnt tile to free it")
		buzz(18)
		return
	selected = cpos
	drag_start = pos
	drag_pos = pos
	dragging = true
	sfx("tap", 1.15)

func drag(pos: Vector2, _rel: Vector2) -> void:
	pos -= _scene_off()  # Patch Pass 4 viewport
	if dragging:
		drag_pos = pos

func release(pos: Vector2) -> void:
	pos -= _scene_off()  # Patch Pass 4 viewport
	if not dragging:
		return
	dragging = false
	if pos.distance_to(drag_start) < 42.0:
		return # a tap: keep the tile selected for tap-tap merging
	var cpos := _cell_at(pos)
	if cpos.x >= 0 and selected.x >= 0 and cpos != selected:
		_drop_on(selected, cpos)
	else:
		selected = Vector2i(-1, -1)

func _spawn(kind: int) -> void:
	var empties := _empty_cells()
	if empties.is_empty():
		sfx("fail", 1.2)
		_say("Counter full! Merge or bin a tile")
		buzz(20)
		return
	bin_mode = false
	var p: Vector2i = empties[0]
	grid[p.y][p.x] = kind
	anim["%d,%d" % [p.x, p.y]] = 0.0
	burst(_center(p), Color(1.0, 0.85, 0.55), 8, 160.0)
	sfx("pop", 1.1)

func _bin_tile(cpos: Vector2i) -> void:
	var kind: int = grid[cpos.y][cpos.x]
	bin_mode = false
	if kind == EMPTY:
		return
	if bin_uses <= 0:
		sfx("fail", 1.1)
		_say("Bin is full! Serve to earn uses")
		buzz(20)
		return
	bin_uses -= 1
	grid[cpos.y][cpos.x] = EMPTY
	selected = Vector2i(-1, -1)
	burst(_center(cpos), Color(0.75, 0.75, 0.78), 12, 190.0)
	sfx("bounce", 0.8)
	_say("Binned. %d bin uses left" % bin_uses)

func _drop_on(from: Vector2i, to: Vector2i) -> void:
	var a: int = grid[from.y][from.x]
	var b: int = grid[to.y][to.x]
	selected = Vector2i(-1, -1)
	dragging = false
	if a == EMPTY:
		return
	if b == EMPTY:
		grid[to.y][to.x] = a
		grid[from.y][from.x] = EMPTY
		anim["%d,%d" % [to.x, to.y]] = 0.0
		sfx("tap", 1.0)
		return
	if _is_finished(b) or _is_finished(a):
		sfx("fail", 1.15)
		_say("Serve finished pastries first!")
		buzz(16)
		return
	if b == BURNT or a == BURNT:
		sfx("fail", 1.15)
		_say("Bin the burnt tile to free it")
		buzz(16)
		return
	var result := _merge_result(a, b)
	grid[from.y][from.x] = EMPTY
	busy = 0.14
	if result < 0:
		grid[to.y][to.x] = BURNT
		anim["%d,%d" % [to.x, to.y]] = 0.0
		burst(_center(to), Color(0.35, 0.30, 0.30), 20, 230.0)
		popup(Vector2(720.0 / 2, origin.y + cell * ROWS + 26), "Burnt! Wrong order", Color(1.0, 0.62, 0.45))
		sfx("fail", 0.75)
		buzz(55)
		do_shake(5.0)
		_say("Wrong order - it burnt!")
		return
	grid[to.y][to.x] = result
	anim["%d,%d" % [to.x, to.y]] = 0.0
	burst(_center(to), Color(1.0, 0.80, 0.45), 14, 220.0)
	sfx("merge", 1.0 + 0.08 * float(result % 5))
	if _is_finished(result):
		popup(Vector2(720.0 / 2, origin.y + cell * ROWS + 26),
			"%s ready!" % str(kind_names[result]), accent())
		sfx("success", 1.05)
		_say("Tap the pastry to serve it")
	else:
		add_score(15, _center(to), Color(1.0, 0.85, 0.55))
		_say("%s - add the next step" % str(kind_names[result]))

func _serve(cpos: Vector2i) -> void:
	var kind: int = grid[cpos.y][cpos.x]
	var best := -1
	var best_patience := 1.0e9
	for i in orders.size():
		var o: Dictionary = orders[i]
		if int(o["kind"]) == kind and float(o["patience"]) < best_patience:
			best_patience = float(o["patience"])
			best = i
	if best < 0:
		sfx("tap", 0.9)
		popup(_center(cpos), "No order yet", Color(1, 1, 1, 0.9))
		_say("No customer wants that yet")
		return
	var order: Dictionary = orders[best]
	var frac := clampf(float(order["patience"]) / float(order["max_patience"]), 0.0, 1.0)
	var tip := int(60.0 * frac)
	grid[cpos.y][cpos.x] = EMPTY
	served += 1
	busy = 0.14
	burst(_center(cpos), accent(), 22, 280.0)
	add_score(int(order["value"]) + tip, _center(cpos), accent())
	popup(Vector2(720.0 / 2, origin.y + cell * ROWS + 26),
		"Served! Tip +%d" % tip, Color(0.55, 1.0, 0.65))
	sfx("collect", 1.1)
	buzz(25)
	orders[best] = _new_order()
	if served % 3 == 0 and bin_uses < 6:
		bin_uses += 1
		_say("Served %d - bin use earned!" % served)
	else:
		_say("Served %d of %d" % [served, serve_goal])
	_check_end()

func _check_end() -> void:
	if state == ST_OVER or ended:
		return
	if served >= serve_goal:
		ended = true
		add_score(int(time_left) * 5, Vector2(720.0 / 2, origin.y + cell * ROWS + 26), accent())
		game_over(true, "Shift complete! %d pastries served with %d seconds to spare." % [served, int(time_left)])
	elif strikes >= 3:
		ended = true
		game_over(false, "Three customers left hungry. The bakery closes early today.")
	elif time_left <= 0.0:
		ended = true
		game_over(false, "Shift over. You served %d of %d pastries." % [served, serve_goal])

func tick_game(delta: float) -> void:
	busy = maxf(0.0, busy - delta)
	msg_t = maxf(0.0, msg_t - delta)
	time_left = maxf(0.0, time_left - delta)
	for i in orders.size():
		var o: Dictionary = orders[i]
		o["patience"] = float(o["patience"]) - delta
		if float(o["patience"]) <= 0.0 and not ended:
			strikes += 1
			sfx("fail", 0.85)
			buzz(45)
			popup(Vector2(720.0 / 2, origin.y + cell * ROWS + 26),
				"Customer left! %d/3" % strikes, Color(1.0, 0.55, 0.5))
			_say("An order expired - strike %d" % strikes)
			orders[i] = _new_order()
			_check_end()
	var done: Array = []
	for k in anim.keys():
		anim[k] = float(anim[k]) + delta * 3.2
		if float(anim[k]) >= 1.0:
			done.append(k)
	for k2 in done:
		anim.erase(k2)
	if time_left <= 0.0:
		_check_end()

func hud_text() -> String:
	var t := int(ceil(time_left))
	return "Lv %d - %d:%02d" % [level, t / 60, t % 60]

func _draw_tile(c: Control, ctr: Vector2, kind: int, s: float) -> void:
	# s = half-size of the tile art
	match kind:
		DOUGH:
			c.draw_circle(ctr + Vector2(0, s * 0.18), s * 0.78, Color(0.96, 0.86, 0.66))
			c.draw_circle(ctr + Vector2(-s * 0.30, -s * 0.10), s * 0.52, Color(0.99, 0.92, 0.76))
			c.draw_circle(ctr + Vector2(s * 0.34, -s * 0.06), s * 0.48, Color(0.97, 0.89, 0.70))
			c.draw_arc(ctr + Vector2(0, s * 0.10), s * 0.55, PI * 1.05, PI * 1.75, 20,
				Color(0.82, 0.68, 0.46), 4.0, true)
		BUTTER:
			rrect(c, Rect2(ctr - Vector2(s * 0.80, s * 0.42), Vector2(s * 1.60, s * 0.84)), 12,
				Color(1.0, 0.85, 0.35), Color(0.85, 0.62, 0.18), 3)
			rrect(c, Rect2(ctr - Vector2(s * 0.80, s * 0.42), Vector2(s * 1.60, s * 0.30)), 12,
				Color(1.0, 0.92, 0.58))
			c.draw_line(ctr + Vector2(-s * 0.55, s * 0.10), ctr + Vector2(s * 0.55, s * 0.10),
				Color(0.88, 0.66, 0.22), 4.0, true)
		BERRY:
			for i in 7:
				var a := float(i) / 7.0 * TAU
				var p := ctr + Vector2(cos(a), sin(a)) * s * 0.42
				if i == 6:
					p = ctr
				c.draw_circle(p, s * 0.36, Color(0.88, 0.24, 0.38) if i % 2 == 0 else Color(0.96, 0.40, 0.55))
				c.draw_circle(p + Vector2(-s * 0.11, -s * 0.11), s * 0.09, Color(1, 1, 1, 0.65))
			c.draw_line(ctr + Vector2(0, -s * 0.72), ctr + Vector2(s * 0.22, -s * 0.98),
				Color(0.32, 0.68, 0.32), 5.0, true)
		CHOC:
			rrect(c, Rect2(ctr - Vector2(s * 0.72, s * 0.78), Vector2(s * 1.44, s * 1.56)), 12,
				Color(0.36, 0.20, 0.12), Color(0.22, 0.12, 0.07), 3)
			for ry in 3:
				for rx in 2:
					var p2 := ctr + Vector2((float(rx) - 0.5) * s * 0.66, (float(ry) - 1.0) * s * 0.48)
					rrect(c, Rect2(p2 - Vector2(s * 0.26, s * 0.18), Vector2(s * 0.52, s * 0.36)), 7,
						Color(0.48, 0.28, 0.17))
		GLAZE:
			c.draw_circle(ctr + Vector2(0, s * 0.22), s * 0.74, Color(0.98, 0.55, 0.68))
			c.draw_circle(ctr + Vector2(-s * 0.34, s * 0.62), s * 0.26, Color(0.98, 0.55, 0.68))
			c.draw_circle(ctr + Vector2(s * 0.10, s * 0.72), s * 0.30, Color(0.98, 0.55, 0.68))
			c.draw_circle(ctr + Vector2(s * 0.48, s * 0.58), s * 0.22, Color(0.98, 0.55, 0.68))
			c.draw_arc(ctr + Vector2(0, -s * 0.05), s * 0.42, PI * 0.9, PI * 2.05, 24,
				Color(1, 1, 1, 0.75), 5.0, true)
			c.draw_circle(ctr + Vector2(-s * 0.28, -s * 0.28), s * 0.14, Color(1, 1, 1, 0.80))
		BASE_BUTTER, BASE_BERRY_CR:
			_draw_croissant(c, ctr, s, Color(0.94, 0.76, 0.50), false)
			if kind == BASE_BERRY_CR:
				c.draw_circle(ctr + Vector2(-s * 0.28, -s * 0.30), s * 0.24, Color(0.88, 0.24, 0.38))
				c.draw_circle(ctr + Vector2(s * 0.24, -s * 0.38), s * 0.24, Color(0.96, 0.40, 0.55))
				c.draw_circle(ctr + Vector2(0, -s * 0.10), s * 0.22, Color(0.88, 0.24, 0.38))
		BASE_TART:
			_draw_tart(c, ctr, s, false)
		BASE_BUN:
			_draw_bun(c, ctr, s, false)
		CROISSANT:
			_draw_croissant(c, ctr, s, Color(0.90, 0.60, 0.28), true)
		BERRY_CR:
			_draw_croissant(c, ctr, s, Color(0.90, 0.60, 0.28), true)
			c.draw_circle(ctr + Vector2(-s * 0.30, -s * 0.34), s * 0.26, Color(0.88, 0.24, 0.38))
			c.draw_circle(ctr + Vector2(s * 0.26, -s * 0.42), s * 0.26, Color(0.96, 0.40, 0.55))
			c.draw_circle(ctr + Vector2(-s * 0.02, -s * 0.12), s * 0.24, Color(0.88, 0.24, 0.38))
		TART:
			_draw_tart(c, ctr, s, true)
		BUN:
			_draw_bun(c, ctr, s, true)
		BURNT:
			c.draw_circle(ctr + Vector2(0, s * 0.20), s * 0.76, Color(0.16, 0.13, 0.12))
			c.draw_circle(ctr + Vector2(-s * 0.32, -s * 0.08), s * 0.50, Color(0.22, 0.18, 0.16))
			c.draw_circle(ctr + Vector2(s * 0.34, -s * 0.04), s * 0.46, Color(0.19, 0.15, 0.14))
			for i in 3:
				var sx := ctr.x + (float(i) - 1.0) * s * 0.42
				var sway := sin(time_alive * 2.6 + float(i) * 1.7) * s * 0.10
				c.draw_arc(Vector2(sx + sway, ctr.y - s * 0.78), s * 0.20,
					PI * 0.15, PI * 1.25, 16, Color(0.85, 0.85, 0.88, 0.65), 5.0, true)
			c.draw_circle(ctr + Vector2(-s * 0.20, s * 0.28), s * 0.10, Color(0.95, 0.45, 0.20, 0.85))
			c.draw_circle(ctr + Vector2(s * 0.26, s * 0.40), s * 0.08, Color(0.95, 0.45, 0.20, 0.70))

func _draw_croissant(c: Control, ctr: Vector2, s: float, colr: Color, glazed: bool) -> void:
	for i in 5:
		var t := (float(i) - 2.0) / 2.0
		var p := ctr + Vector2(t * s * 0.78, absf(t) * s * 0.34 - s * 0.05)
		var r := s * (0.52 - absf(t) * 0.20)
		c.draw_circle(p, r, colr if i % 2 == 0 else colr.lightened(0.14))
		c.draw_arc(p, r * 0.72, PI * 1.0, PI * 1.8, 16, colr.darkened(0.28), 4.0, true)
	if glazed:
		c.draw_arc(ctr + Vector2(0, -s * 0.18), s * 0.55, PI * 0.95, PI * 2.05, 24,
			Color(1, 1, 1, 0.80), 6.0, true)
		c.draw_circle(ctr + Vector2(-s * 0.30, -s * 0.42), s * 0.13, Color(1, 1, 1, 0.85))

func _draw_tart(c: Control, ctr: Vector2, s: float, glazed: bool) -> void:
	var pts := PackedVector2Array([ctr + Vector2(-s * 0.85, -s * 0.18),
		ctr + Vector2(s * 0.85, -s * 0.18), ctr + Vector2(s * 0.58, s * 0.72),
		ctr + Vector2(-s * 0.58, s * 0.72)])
	c.draw_polygon(pts, PackedColorArray([Color(0.88, 0.64, 0.34)]))
	for i in 5:
		var fx := ctr.x + (float(i) - 2.0) * s * 0.32
		c.draw_line(Vector2(fx, ctr.y - s * 0.10), Vector2(fx * 0.98 + ctr.x * 0.02, ctr.y + s * 0.62),
			Color(0.72, 0.48, 0.22), 4.0, true)
	c.draw_circle(ctr + Vector2(0, -s * 0.22), s * 0.62, Color(0.97, 0.88, 0.66))
	for i in 6:
		var a := float(i) / 6.0 * TAU
		var p := ctr + Vector2(cos(a) * s * 0.38, -s * 0.22 + sin(a) * s * 0.30)
		c.draw_circle(p, s * 0.24, Color(0.88, 0.24, 0.38) if i % 2 == 0 else Color(0.96, 0.40, 0.55))
	c.draw_circle(ctr + Vector2(0, -s * 0.24), s * 0.25, Color(0.92, 0.30, 0.46))
	if glazed:
		c.draw_arc(ctr + Vector2(0, -s * 0.30), s * 0.48, PI * 0.95, PI * 2.05, 24,
			Color(1, 1, 1, 0.80), 5.0, true)

func _draw_bun(c: Control, ctr: Vector2, s: float, glazed: bool) -> void:
	c.draw_circle(ctr + Vector2(0, s * 0.16), s * 0.80, Color(0.90, 0.64, 0.36))
	c.draw_circle(ctr + Vector2(0, -s * 0.08), s * 0.66, Color(0.95, 0.72, 0.44))
	# chocolate swirl
	for i in 3:
		c.draw_arc(ctr + Vector2(0, -s * 0.10), s * (0.52 - float(i) * 0.16),
			PI * (0.2 + float(i) * 0.35), PI * (1.7 + float(i) * 0.35), 24,
			Color(0.38, 0.21, 0.12), 6.0, true)
	c.draw_circle(ctr + Vector2(0, -s * 0.10), s * 0.13, Color(0.38, 0.21, 0.12))
	if glazed:
		c.draw_arc(ctr + Vector2(0, -s * 0.16), s * 0.58, PI * 0.95, PI * 2.0, 24,
			Color(1, 1, 1, 0.75), 5.0, true)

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
	# order queue: three tickets with patience bars
	var tw := (720.0 - 56.0 - 24.0) / 3.0
	for i in orders.size():
		var o: Dictionary = orders[i]
		var rect := Rect2(28.0 + float(i) * (tw + 12.0), 96.0, tw, 168.0)
		var frac := clampf(float(o["patience"]) / float(o["max_patience"]), 0.0, 1.0)
		var urgent := frac < 0.28
		rrect(c, rect, 22, Color(0.99, 0.95, 0.86),
			Color(0.92, 0.32, 0.30) if urgent else Color(0.72, 0.48, 0.28), 3)
		_draw_tile(c, rect.position + Vector2(tw / 2.0, 56.0), int(o["kind"]), 42.0)
		var nm := str(kind_names[int(o["kind"])])
		if nm == "Berry Croissant":
			dtext(c, "Berry", rect.position + Vector2(tw / 2.0, 108.0), 24, Color(0.36, 0.20, 0.12))
			dtext(c, "Croissant", rect.position + Vector2(tw / 2.0, 132.0), 24, Color(0.36, 0.20, 0.12))
		else:
			dtext(c, nm, rect.position + Vector2(tw / 2.0, 120.0), 25, Color(0.36, 0.20, 0.12))
		var bar := Rect2(rect.position + Vector2(14, 142), Vector2(tw - 28, 14))
		rrect(c, bar, 7, Color(0, 0, 0, 0.22))
		if frac > 0.0:
			rrect(c, Rect2(bar.position, Vector2(bar.size.x * frac, 14)), 7,
				Color(0.92, 0.32, 0.30) if urgent else Color(0.35, 0.78, 0.42))
	# shift timer bar
	var tfrac := clampf(time_left / 150.0, 0.0, 1.0)
	rrect(c, Rect2(28, 272, 720.0 - 56, 12), 6, Color(0, 0, 0, 0.40))
	if tfrac > 0.0:
		rrect(c, Rect2(28, 272, (720.0 - 56) * tfrac, 12), 6,
			Color(0.92, 0.40, 0.35) if time_left < 25.0 else accent())
	# counter board
	rrect(c, Rect2(origin - Vector2(14, 14), Vector2(cell * COLS + 28, cell * ROWS + 28)), 28,
		Color(0.42, 0.24, 0.15, 0.92), Color(1, 1, 1, 0.20), 2)
	for y in ROWS:
		for x in COLS:
			var p := Vector2i(x, y)
			var ctr := _center(p)
			var tile_rect := Rect2(origin + Vector2(x * cell + 5, y * cell + 5),
				Vector2(cell - 10, cell - 10))
			rrect(c, tile_rect, 20, Color(0.99, 0.94, 0.84) if (x + y) % 2 == 0 else Color(0.96, 0.89, 0.76))
			var kind: int = grid[y][x]
			if kind == EMPTY:
				c.draw_arc(ctr, cell * 0.20, 0, TAU, 28, Color(0.72, 0.55, 0.38, 0.45), 3.0, true)
				continue
			if selected == p:
				var pulse := 1.0 + sin(time_alive * 7.0) * 0.03
				rrect(c, Rect2(ctr - Vector2(cell, cell) * 0.49 * pulse,
					Vector2(cell, cell) * 0.98 * pulse), 20,
					Color(1, 0.85, 0.35, 0.35), Color(1, 0.85, 0.35), 4)
			if _is_finished(kind) and _order_wants(kind):
				var glow := 0.55 + sin(time_alive * 5.0) * 0.25
				rrect(c, tile_rect, 20, Color(0.45, 1.0, 0.60, 0.16),
					Color(0.45, 1.0, 0.60, glow), 4)
			var pop := float(anim.get("%d,%d" % [x, y], 1.0))
			var scale := 0.55 + 0.45 * pop + (0.14 * sin(pop * PI) if pop < 1.0 else 0.0)
			var draw_ctr := ctr - Vector2(0, cell * 0.10)
			if dragging and selected == p:
				draw_ctr = drag_pos - Vector2(0, cell * 0.10)
			_draw_tile(c, draw_ctr, kind, cell * 0.34 * scale)
			dtext(c, str(kind_short[kind]), ctr + Vector2(0, cell * 0.38), 22,
				Color(0.70, 0.18, 0.12) if kind == BURNT else Color(0.42, 0.26, 0.15))
			# stage pips: how far along a recipe this tile is
			var stage := _stage_of(kind)
			if stage > 0:
				for i in stage:
					c.draw_circle(ctr + Vector2((float(i) - float(stage - 1) / 2.0) * 18.0,
						-cell * 0.42), 6.0, accent())
	# message / hint line under the tray
	var line := msg if msg_t > 0.0 else "Dough, filling, then glaze last"
	dtext(c, line, Vector2(720.0 / 2, tray_y + 176.0), 27,
		Color(1, 1, 1, 1.0), false)
	# pantry tray
	for i in 6:
		var rect2 := _tray_rect(i)
		var is_bin := i == 5
		var active := is_bin and bin_mode
		rrect(c, rect2, 20, Color(0.92, 0.40, 0.35) if active else panel_col(),
			Color(1, 1, 1, 0.55) if active else Color(1, 1, 1, 0.25), 3)
		if is_bin:
			var bc := rect2.position + Vector2(rect2.size.x / 2.0, 40.0)
			var pts := PackedVector2Array([bc + Vector2(-26, -18), bc + Vector2(26, -18),
				bc + Vector2(19, 30), bc + Vector2(-19, 30)])
			c.draw_polygon(pts, PackedColorArray([Color(0.62, 0.66, 0.72)]))
			rrect(c, Rect2(bc + Vector2(-31, -28), Vector2(62, 12)), 6, Color(0.45, 0.48, 0.54))
			dtext(c, "Bin x%d" % bin_uses, rect2.position + Vector2(rect2.size.x / 2.0, 86.0), 25,
				Color(1, 0.72, 0.64) if bin_uses <= 0 else ink())
		else:
			_draw_tile(c, rect2.position + Vector2(rect2.size.x / 2.0, 40.0),
				int(tray_kinds[i]), 34.0)
			dtext(c, str(kind_short[int(tray_kinds[i])]),
				rect2.position + Vector2(rect2.size.x / 2.0, 86.0), 25, ink())
	# served progress + strikes under the tray
	var py := tray_y + 132.0
	dtext(c, "Served %d / %d" % [served, serve_goal], Vector2(150, py), 28, ink())
	var pfrac := clampf(float(served) / float(serve_goal), 0.0, 1.0)
	rrect(c, Rect2(262, py - 13, 720.0 - 262 - 170, 26), 13, Color(0, 0, 0, 0.45))
	if pfrac > 0.0:
		rrect(c, Rect2(262, py - 13, (720.0 - 262 - 170) * pfrac, 26), 13, accent())
	for i in 3:
		var hp := Vector2(720.0 - 118 + float(i) * 42.0, py)
		c.draw_polygon(heart_points(hp, 20.0),
			PackedColorArray([Color(0.95, 0.35, 0.45) if i >= strikes else Color(0.35, 0.30, 0.32)]))
	c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

func _order_wants(kind: int) -> bool:
	for o in orders:
		if int((o as Dictionary)["kind"]) == kind:
			return true
	return false

func _stage_of(kind: int) -> int:
	match kind:
		DOUGH:
			return 1
		BASE_BUTTER, BASE_TART, BASE_BUN:
			return 2
		BASE_BERRY_CR:
			return 3
		_:
			return 0

func selftest_step(i: int) -> void:
	if i % 5 != 0 or busy > 0.0:
		return
	_layout()
	# bot: serve anything finished that a customer wants
	for y in ROWS:
		for x in COLS:
			var kind: int = grid[y][x]
			if _is_finished(kind) and _order_wants(kind):
				selected = Vector2i(-1, -1)
				press(_scene_off() + (_center(Vector2i(x, y))))
				return
	# bin burnt tiles when they start crowding the counter
	if bin_mode:
		var burnt := _find_kind(BURNT)
		if burnt.x >= 0:
			press(_scene_off() + (_center(burnt)))
		else:
			press(_scene_off() + (_tray_rect(5).get_center()))
		return
	if _count_kind(BURNT) >= 2 and bin_uses > 0:
		press(_scene_off() + (_tray_rect(5).get_center()))
		return
	# follow an order's recipe: furthest-along pastry first, then the
	# most impatient customer. Spawn what is missing, merge what is here.
	var best_order := -1
	var best_stage := -1
	var best_patience := 1.0e9
	for oi in orders.size():
		var o: Dictionary = orders[oi]
		var stages: Array = recipe_stages[int(o["kind"])]
		var stage := 0
		for si in range(stages.size() - 1):
			if _find_kind(int(stages[si])).x >= 0:
				stage = maxi(stage, si)
		if stage > best_stage or (stage == best_stage and float(o["patience"]) < best_patience):
			best_stage = stage
			best_patience = float(o["patience"])
			best_order = oi
	if best_order < 0:
		return
	var order: Dictionary = orders[best_order]
	var stages2: Array = recipe_stages[int(order["kind"])]
	var steps: Array = recipes[int(order["kind"])]
	var base_pos := _find_kind(int(stages2[best_stage]))
	if base_pos.x < 0:
		# no dough on the counter yet
		if _empty_cells().is_empty():
			_bot_clear_space()
		else:
			press(_scene_off() + (_tray_rect(0).get_center()))
		return
	var need: int = steps[best_stage]
	var need_pos := _find_kind(need)
	if need_pos.x < 0:
		if _empty_cells().is_empty():
			_bot_clear_space()
		else:
			press(_scene_off() + (_tray_rect(tray_kinds.find(need)).get_center()))
		return
	selected = Vector2i(-1, -1)
	press(_scene_off() + (_center(base_pos)))
	press(_scene_off() + (_center(need_pos)))

func _bot_clear_space() -> void:
	# counter full: bin a burnt tile if possible, else any raw ingredient
	if bin_uses > 0 and _count_kind(BURNT) > 0:
		press(_scene_off() + (_tray_rect(5).get_center()))
		return
	for kind in [GLAZE, CHOC, BERRY, BUTTER]:
		var p := _find_kind(kind)
		if p.x >= 0 and bin_uses > 0:
			press(_scene_off() + (_tray_rect(5).get_center()))
			return

# Menu motif (extracted verbatim from core draw_menu_art, "bakerycounter" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	# bakery counter: croissant centre, tart and bun either side,
	# order ticket pinned above, wheat stalks at the edges
	rrect(c, Rect2(center.x - 180, center.y + 78, 360, 40), 16,
		Color(0.50, 0.30, 0.17), Color(0.34, 0.19, 0.10), 3)
	rrect(c, Rect2(center.x - 180, center.y + 78, 360, 13), 6,
		Color(0.68, 0.44, 0.26))
	# order ticket above the counter
	var bk_t := center + Vector2(0, -104)
	rrect(c, Rect2(bk_t - Vector2(74, 40), Vector2(148, 80)), 14,
		Color(0.99, 0.95, 0.86), Color(0.72, 0.48, 0.28), 3)
	c.draw_circle(bk_t + Vector2(0, -34), 9.0, accent2())
	for bk_k in 3:
		var bk_w := 92.0 - float(bk_k) * 22.0
		rrect(c, Rect2(bk_t + Vector2(-bk_w / 2.0, -16.0 + float(bk_k) * 22.0),
			Vector2(bk_w, 11)), 5, Color(0.72, 0.55, 0.38))
	# centre croissant with glaze shine
	for bk_k in 5:
		var bk_tt := (float(bk_k) - 2.0) / 2.0
		var bk_p := center + Vector2(bk_tt * 60.0, absf(bk_tt) * 30.0 - 2.0)
		var bk_r := 43.0 - absf(bk_tt) * 16.0
		c.draw_circle(bk_p, bk_r, accent() if bk_k % 2 == 0 else accent().lightened(0.16))
		c.draw_arc(bk_p, bk_r * 0.72, PI, PI * 1.8, 16,
			accent().darkened(0.30), 5.0, true)
	c.draw_arc(center + Vector2(0, -14), 40.0, PI * 1.05, PI * 1.85, 24,
		Color(1, 1, 1, 0.65), 5.0, true)
	c.draw_circle(center + Vector2(-28, -40), 12.0, Color(1, 1, 1, 0.85))
	# berry tart, left
	var bk_l := center + Vector2(-138, 30)
	c.draw_polygon(PackedVector2Array([bk_l + Vector2(-52, -14),
		bk_l + Vector2(52, -14), bk_l + Vector2(36, 50),
		bk_l + Vector2(-36, 50)]), PackedColorArray([Color(0.88, 0.64, 0.34)]))
	c.draw_circle(bk_l + Vector2(0, -16), 38.0, Color(0.97, 0.88, 0.66))
	for bk_k in 6:
		var bk_a := float(bk_k) / 6.0 * TAU
		var bk_bp := bk_l + Vector2(cos(bk_a) * 24.0, -16.0 + sin(bk_a) * 18.0)
		c.draw_circle(bk_bp, 14.0, accent2() if bk_k % 2 == 0 else accent2().darkened(0.18))
	c.draw_circle(bk_l + Vector2(0, -18), 15.0, accent2().darkened(0.08))
	# choc bun, right
	var bk_r := center + Vector2(138, 30)
	c.draw_circle(bk_r + Vector2(0, 10), 48.0, Color(0.90, 0.64, 0.36))
	c.draw_circle(bk_r + Vector2(0, -6), 40.0, Color(0.95, 0.72, 0.44))
	for bk_k in 3:
		c.draw_arc(bk_r + Vector2(0, -8), 32.0 - float(bk_k) * 10.0,
			PI * (0.2 + float(bk_k) * 0.35), PI * (1.7 + float(bk_k) * 0.35),
			24, Color(0.38, 0.21, 0.12), 6.0, true)
	c.draw_circle(bk_r + Vector2(0, -8), 8.0, Color(0.38, 0.21, 0.12))
	# wheat stalks framing the counter
	for bk_side in [-1.0, 1.0]:
		var bk_sx: float = center.x + bk_side * 168.0
		var bk_sway := sin(time_alive * 1.8 + bk_side) * 5.0
		c.draw_line(Vector2(bk_sx, center.y + 84),
			Vector2(bk_sx + bk_sway, center.y - 66), Color(0.85, 0.66, 0.30), 5.0, true)
		for bk_k in 4:
			var bk_gy := center.y - 58.0 + float(bk_k) * 26.0
			var bk_gx := bk_sx + bk_sway * (1.0 - float(bk_k) * 0.18)
			c.draw_circle(Vector2(bk_gx - 13, bk_gy), 11.0, Color(0.92, 0.74, 0.38))
			c.draw_circle(Vector2(bk_gx + 13, bk_gy), 11.0, Color(0.88, 0.68, 0.32))
	c.draw_polygon(star_points(center + Vector2(-150, -104), 19, 9),
		PackedColorArray([accent()]))
