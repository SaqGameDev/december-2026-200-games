# Treasure Grid Logic — dig a buried-treasure grid by deduction. A dug
# tile's big number counts the treasure in its eight neighbours; the
# small red pips under it count neighbouring traps. Collect every coin,
# gem and the chest before your shovels run out — but digging one trap
# ends the dig on the spot. Flag suspected traps with the FLAG toggle
# or a long-press. First dig is always safe and opens a clear patch.
# Numbers and pips are always truthful, and every treasure and trap is
# placed next to at least two clue tiles, so the grid can be reasoned out.
extends "res://scripts/core.gd"

var cols: int = 7
var rows: int = 8
var treasure_total: int = 7
var trap_total: int = 6
var shovels: int = 22
var treasure: Dictionary = {}   # Vector2i -> value kind 0 coin, 1 gem, 2 chest
var traps: Dictionary = {}      # Vector2i -> true (placed on first dig)
var dug: Dictionary = {}        # Vector2i -> true
var flagged: Dictionary = {}    # Vector2i -> true
var dug_at: Dictionary = {}     # Vector2i -> game_t when dug (pop anim)
var placed: bool = false
var found: int = 0
var mode_flag: bool = false     # false = DIG, true = FLAG
var finished: bool = false
var game_t: float = 0.0
var cell_px: float = 90.0
var origin := Vector2.ZERO
var press_cell := Vector2i(-1, -1)
var press_t: float = 0.0
var press_active: bool = false
var long_done: bool = false
var bot_stage: int = 0
var popup_n: int = 0

const VALUES: Array = [50, 150, 400]
const CLUE_COLS: Array = [Color(0, 0, 0, 0), Color(0.10, 0.38, 0.85),
	Color(0.08, 0.52, 0.22), Color(0.85, 0.30, 0.10), Color(0.45, 0.22, 0.75),
	Color(0.90, 0.45, 0.05), Color(0.04, 0.52, 0.58), Color(0.60, 0.14, 0.30),
	Color(0.30, 0.30, 0.34)]
const GEM_COLS: Array = [Color(0.20, 0.85, 0.80), Color(0.98, 0.42, 0.62),
	Color(0.62, 0.45, 0.98), Color(0.35, 0.90, 0.45)]

func game_config() -> Dictionary:
	return {
		"title": "Treasure Grid Logic",
		"subtitle": "Read the numbers. Dig up every treasure!",
		"howto": "Treasure and traps hide under the soil. Dig a tile to reveal its clue: the big number counts treasure in the eight neighbouring tiles, and the small red pips count neighbouring traps. Clear tiles with no clues flood open.\n\nCollect every coin, gem and the chest before your shovels run out. Each dig costs one shovel, however many tiles flood open. Digging a trap ends the dig at once, so reason before you dig — your first dig is always safe.\n\nUse the FLAG button (or long-press a tile) to mark suspected traps. Correct flags earn bonus points when the hoard is complete. Grids grow, with more treasure, more traps and tighter shovel counts, every level.",
		"hint": "Numbers count nearby treasure",
		"motif": "treasuregrid",
		"has_levels": true,
		"bg_top": Color(0.059, 0.298, 0.361), "bg_bot": Color(0.541, 0.353, 0.169),
		"accent": Color(1.0, 0.788, 0.235), "accent2": Color(1.0, 0.420, 0.420),
		"panel": Color(0.07, 0.20, 0.22, 0.94),
	}

func reset_game() -> void:
	cols = mini(7 + (level - 1) / 3, 9)
	rows = mini(8 + (level - 1) / 2, 11)
	treasure_total = mini(6 + level, 14)
	trap_total = mini(5 + level, 14)
	shovels = treasure_total + 14 + mini(level, 6)
	treasure.clear()
	traps.clear()
	dug.clear()
	flagged.clear()
	dug_at.clear()
	placed = false
	found = 0
	mode_flag = false
	finished = false
	game_t = 0.0
	press_active = false
	bot_stage = 0
	popup_n = 0
	_layout()

func _layout() -> void:
	var top := 196.0
	cell_px = minf((W() - 48.0) / float(cols), (H() - top - 264.0) / float(rows))
	origin = Vector2((W() - cell_px * float(cols)) / 2.0, top)

func _center(p: Vector2i) -> Vector2:
	return origin + Vector2((float(p.x) + 0.5) * cell_px, (float(p.y) + 0.5) * cell_px)

func _in_bounds(p: Vector2i) -> bool:
	return p.x >= 0 and p.y >= 0 and p.x < cols and p.y < rows

func _neighbours(p: Vector2i) -> Array:
	var out: Array = []
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			if dx == 0 and dy == 0:
				continue
			var n := Vector2i(p.x + dx, p.y + dy)
			if _in_bounds(n):
				out.append(n)
	return out

func _clue(p: Vector2i) -> int:
	# adjacent treasure count — the big number
	var n: int = 0
	for nb in _neighbours(p):
		if treasure.has(nb):
			n += 1
	return n

func _pips(p: Vector2i) -> int:
	# adjacent trap count — the small red pips
	var n: int = 0
	for nb in _neighbours(p):
		if traps.has(nb):
			n += 1
	return n

func _place(first: Vector2i) -> void:
	placed = true
	var safe: Dictionary = {first: true}
	for nb in _neighbours(first):
		safe[nb] = true
	var cells: Array = []
	for y in rows:
		for x in cols:
			var p := Vector2i(x, y)
			if not safe.has(p):
				cells.append(p)
	# Rejection-sample a layout where every treasure and trap touches at
	# least two plain clue tiles and treasure is not over-clustered, so
	# the numbers and pips give enough evidence to reason with.
	var chosen_t: Array = []
	var chosen_x: Array = []
	for attempt in 300:
		for i in range(cells.size() - 1, 0, -1):
			var j: int = rng.randi() % (i + 1)
			var tmp: Vector2i = cells[i]
			cells[i] = cells[j]
			cells[j] = tmp
		chosen_t = cells.slice(0, treasure_total)
		chosen_x = cells.slice(treasure_total, treasure_total + trap_total)
		if _layout_ok(chosen_t, chosen_x):
			break
	var gems: int = treasure_total / 3
	for i in chosen_t.size():
		var kind: int = 0
		if i == 0:
			kind = 2
		elif i <= gems:
			kind = 1
		treasure[chosen_t[i]] = kind
	for p in chosen_x:
		traps[p] = true

func _layout_ok(t_list: Array, x_list: Array) -> bool:
	var occ: Dictionary = {}
	for p in t_list:
		occ[p] = true
	for p in x_list:
		occ[p] = true
	for p in t_list + x_list:
		var plain: int = 0
		var t_near: int = 0
		for nb in _neighbours(p):
			if not occ.has(nb):
				plain += 1
			elif t_list.has(nb):
				t_near += 1
		if plain < 2 or t_near > 3:
			return false
	return true

func _popup_low(text: String, col: Color) -> void:
	# below the board, x cycling so stacked popups stay apart
	popup_n += 1
	var px: float = W() / 2.0 + float((popup_n % 3) - 1) * 150.0
	popup(Vector2(px, H() - 228.0), text, col)

func _dig(p: Vector2i) -> void:
	if finished or dug.has(p) or flagged.has(p) or shovels <= 0:
		return
	if not placed:
		_place(p)
	shovels -= 1
	if traps.has(p):
		dug[p] = true
		dug_at[p] = game_t
		burst(_center(p), Color(0.92, 0.30, 0.28), 30, 340.0)
		burst(_center(p), Color(0.45, 0.30, 0.16), 18, 240.0)
		do_shake(13.0)
		buzz(110)
		sfx("hit", 0.75)
		_popup_low("Trap! The dig is over", Color(1.0, 0.55, 0.50))
		_update_hud()
		_finish(false, "trap")
		return
	if treasure.has(p):
		dug[p] = true
		dug_at[p] = game_t
		found += 1
		var kind: int = int(treasure[p])
		var names: Array = ["Coins!", "Gem!", "Chest!"]
		add_score(int(VALUES[kind]))
		_popup_low("%s +%d" % [str(names[kind]), int(VALUES[kind])],
			Color(1.0, 0.85, 0.35) if kind != 1 else Color(0.45, 0.95, 0.90))
		burst(_center(p), Color(1.0, 0.82, 0.30), 16 + kind * 12, 280.0 + kind * 60.0)
		sfx("collect", 1.0 + float(kind) * 0.18)
		buzz(24 + kind * 14)
		_update_hud()
		if found >= treasure_total:
			_finish(true, "")
		elif shovels <= 0:
			_finish(false, "shovels")
		return
	# plain soil: flood open through clue-free tiles (neighbours of a
	# 0-number, 0-pip tile are guaranteed plain, so this is safe)
	var stack: Array = [p]
	var opened: int = 0
	while not stack.is_empty():
		var cur: Vector2i = stack.pop_back()
		if dug.has(cur) or flagged.has(cur) or treasure.has(cur) or traps.has(cur):
			continue
		dug[cur] = true
		dug_at[cur] = game_t
		opened += 1
		if _clue(cur) == 0 and _pips(cur) == 0:
			for nb in _neighbours(cur):
				if not dug.has(nb):
					stack.append(nb)
	add_score(opened * 5)
	burst(_center(p), Color(0.72, 0.52, 0.30), mini(6 + opened, 20), 210.0)
	sfx("pop", 0.95 + float(mini(opened, 6)) * 0.05)
	buzz(14)
	_update_hud()
	if shovels <= 0:
		_finish(false, "shovels")

func _toggle_flag(p: Vector2i) -> void:
	if finished or dug.has(p):
		return
	if flagged.has(p):
		flagged.erase(p)
		sfx("tap", 0.75)
	else:
		flagged[p] = true
		sfx("select", 1.15)
		burst(_center(p), accent2(), 8, 160.0)
	buzz(18)
	_update_hud()

func _finish(win: bool, why: String) -> void:
	if finished:
		return
	finished = true
	if win:
		var flag_bonus: int = 0
		for f in flagged.keys():
			if traps.has(f):
				flag_bonus += 30
		var shovel_bonus: int = shovels * 25
		add_score(shovel_bonus + flag_bonus)
		for i in 4:
			burst(Vector2(W() * (0.2 + 0.2 * float(i)), H() * 0.38),
				[accent(), Color(0.45, 0.95, 0.90), Color(0.98, 0.42, 0.62),
				Color(1.0, 0.85, 0.35)][i], 26, 340.0)
		game_over(true, "Hoard complete in %s!\nSpare shovels +%d  •  Flag bonus +%d" % [
			_fmt_time(game_t), shovel_bonus, flag_bonus])
	elif why == "trap":
		game_over(false, "A trap snapped shut on the dig.\nYou found %d of %d treasure." % [
			found, treasure_total])
	else:
		game_over(false, "Out of shovels with treasure still buried.\nYou found %d of %d treasure." % [
			found, treasure_total])

func _fmt_time(t: float) -> String:
	var s: int = int(t)
	return "%d:%02d" % [s / 60, s % 60]

func tick_game(delta: float) -> void:
	if finished:
		return
	game_t += delta
	# long-press to flag, whatever the current mode
	if press_active and not long_done and game_t - press_t > 0.45:
		long_done = true
		if _in_bounds(press_cell) and not dug.has(press_cell):
			_toggle_flag(press_cell)

func hud_text() -> String:
	return "Lv %d  ⚒ %d" % [level, shovels]

# ---------------------------------------------------------------- input
func _dig_btn() -> Rect2:
	return Rect2(36.0, H() - 206.0, (W() - 88.0) / 2.0, 84.0)

func _flag_btn() -> Rect2:
	return Rect2(52.0 + (W() - 88.0) / 2.0, H() - 206.0, (W() - 88.0) / 2.0, 84.0)

func _cell_at(pos: Vector2) -> Vector2i:
	_layout()
	var gx: int = int(floor((pos.x - origin.x) / cell_px))
	var gy: int = int(floor((pos.y - origin.y) / cell_px))
	var p := Vector2i(gx, gy)
	return p if _in_bounds(p) else Vector2i(-1, -1)

func press(pos: Vector2) -> void:
	_layout()
	if _dig_btn().has_point(pos):
		mode_flag = false
		sfx("tap", 1.1)
		return
	if _flag_btn().has_point(pos):
		mode_flag = true
		sfx("tap", 1.25)
		return
	var p: Vector2i = _cell_at(pos)
	if _in_bounds(p):
		press_cell = p
		press_t = game_t
		press_active = true
		long_done = false

func release(pos: Vector2) -> void:
	if not press_active:
		return
	press_active = false
	if long_done or finished:
		return
	if pos.distance_to(_center(press_cell)) > cell_px * 1.6:
		return
	if dug.has(press_cell):
		sfx("tap", 0.6)
	elif mode_flag:
		_toggle_flag(press_cell)
	else:
		_dig(press_cell)

# ---------------------------------------------------------------- drawing
func _hash2(x: int, y: int, k: int) -> float:
	var v: int = (x * 374761393 + y * 668265263 + k * 1442695041) & 0x7fffffff
	return float(v % 1000) / 1000.0

func _draw_coin(c: Control, center: Vector2, s: float) -> void:
	c.draw_circle(center, s * 0.34, Color(0.92, 0.68, 0.12))
	c.draw_circle(center, s * 0.28, Color(1.0, 0.82, 0.28))
	c.draw_arc(center, s * 0.28, 0, TAU, 28, Color(0.80, 0.56, 0.08), 2.5, true)
	c.draw_polygon(star_points(center, s * 0.17, s * 0.08),
		PackedColorArray([Color(0.85, 0.60, 0.08)]))
	c.draw_circle(center + Vector2(-s * 0.13, -s * 0.15), s * 0.07,
		Color(1, 1, 1, 0.70))

func _draw_gem(c: Control, center: Vector2, s: float, col: Color) -> void:
	var pts := PackedVector2Array([center + Vector2(-s * 0.20, -s * 0.30),
		center + Vector2(s * 0.20, -s * 0.30), center + Vector2(s * 0.36, -s * 0.06),
		center + Vector2(0, s * 0.38), center + Vector2(-s * 0.36, -s * 0.06)])
	c.draw_polygon(pts, PackedColorArray([col]))
	c.draw_polygon(PackedVector2Array([center + Vector2(-s * 0.20, -s * 0.30),
		center + Vector2(s * 0.20, -s * 0.30), center + Vector2(s * 0.36, -s * 0.06),
		center + Vector2(-s * 0.36, -s * 0.06)]),
		PackedColorArray([col.lightened(0.45)]))
	c.draw_line(center + Vector2(-s * 0.36, -s * 0.06),
		center + Vector2(s * 0.36, -s * 0.06), Color(1, 1, 1, 0.75), 2.5, true)
	c.draw_circle(center + Vector2(-s * 0.12, -s * 0.18), s * 0.06,
		Color(1, 1, 1, 0.85))

func _draw_chest(c: Control, center: Vector2, s: float) -> void:
	# body + domed lid + gold bands + lock
	rrect(c, Rect2(center + Vector2(-s * 0.40, -s * 0.02),
		Vector2(s * 0.80, s * 0.40)), int(s * 0.08), Color(0.48, 0.30, 0.16),
		Color(0.30, 0.18, 0.09), 2)
	var lid := PackedVector2Array()
	for i in 13:
		var a: float = PI - float(i) * PI / 12.0
		lid.append(center + Vector2(cos(a) * s * 0.40, -s * 0.02 - sin(a) * s * 0.30))
	c.draw_polygon(lid, PackedColorArray([Color(0.58, 0.37, 0.20)]))
	c.draw_line(center + Vector2(-s * 0.40, -s * 0.02),
		center + Vector2(s * 0.40, -s * 0.02), Color(0.30, 0.18, 0.09), 3.0, true)
	for bx in [-0.26, 0.26]:
		rrect(c, Rect2(center + Vector2(s * bx - s * 0.05, -s * 0.21),
			Vector2(s * 0.10, s * 0.59)), int(s * 0.04), Color(1.0, 0.79, 0.24))
	rrect(c, Rect2(center + Vector2(-s * 0.11, -s * 0.12),
		Vector2(s * 0.22, s * 0.26)), int(s * 0.06), Color(1.0, 0.82, 0.28),
		Color(0.80, 0.56, 0.08), 2)
	c.draw_circle(center + Vector2(0, -s * 0.02), s * 0.05, Color(0.35, 0.22, 0.08))
	c.draw_circle(center + Vector2(-s * 0.20, -s * 0.38), s * 0.09,
		Color(1.0, 0.85, 0.35))
	c.draw_circle(center + Vector2(s * 0.22, -s * 0.40), s * 0.07,
		Color(1.0, 0.82, 0.28))

func _draw_trap(c: Control, center: Vector2, s: float) -> void:
	# sprung steel jaws with teeth
	for side in [-1.0, 1.0]:
		var jaw := PackedVector2Array()
		for i in 9:
			var a: float = -PI / 2.0 + side * float(i) * PI / 8.0
			jaw.append(center + Vector2(cos(a), sin(a)) * s * 0.36)
		for i in range(8, -1, -1):
			var a2: float = -PI / 2.0 + side * float(i) * PI / 8.0
			jaw.append(center + Vector2(cos(a2), sin(a2)) * s * 0.24)
		c.draw_polygon(jaw, PackedColorArray([Color(0.62, 0.66, 0.72)]))
		for i in 5:
			var a3: float = -PI / 2.0 + side * (float(i) + 0.5) * PI / 5.0
			var base: Vector2 = center + Vector2(cos(a3), sin(a3)) * s * 0.25
			var tip: Vector2 = center + Vector2(cos(a3), sin(a3)) * s * 0.13
			var perp := Vector2(-sin(a3), cos(a3)) * s * 0.05
			c.draw_polygon(PackedVector2Array([base + perp, tip, base - perp]),
				PackedColorArray([Color(0.82, 0.86, 0.90)]))
	c.draw_circle(center, s * 0.13, Color(0.85, 0.28, 0.24))
	c.draw_circle(center, s * 0.06, Color(0.45, 0.42, 0.45))

func _draw_flag(c: Control, center: Vector2, s: float) -> void:
	c.draw_line(center + Vector2(-s * 0.10, s * 0.40),
		center + Vector2(-s * 0.10, -s * 0.42), Color(0.92, 0.88, 0.78), s * 0.09, true)
	c.draw_polygon(PackedVector2Array([center + Vector2(-s * 0.10, -s * 0.42),
		center + Vector2(s * 0.38, -s * 0.28), center + Vector2(-s * 0.10, -s * 0.12)]),
		PackedColorArray([accent2()]))
	c.draw_circle(center + Vector2(-s * 0.10, -s * 0.45), s * 0.08, accent())

func _draw_pips(c: Control, center: Vector2, s: float, n: int) -> void:
	if n <= 0:
		return
	var spacing: float = s * 0.17
	var x0: float = center.x - spacing * float(n - 1) / 2.0
	for i in n:
		c.draw_circle(Vector2(x0 + spacing * float(i), center.y + s * 0.34),
			s * 0.062, Color(0.88, 0.22, 0.20))
		c.draw_circle(Vector2(x0 + spacing * float(i) - s * 0.02,
			center.y + s * 0.32), s * 0.022, Color(1, 1, 1, 0.75))

func draw_game(c: Control) -> void:
	_layout()
	var w: float = W()
	# sandy shore strip + shells along the bottom
	c.draw_rect(Rect2(0, H() - 130.0, w, 130.0), Color(0.76, 0.58, 0.34, 0.90))
	for i in 12:
		var fx: float = 34.0 + float(i) * (w - 68.0) / 11.0
		var fy: float = H() - 34.0 - float(i % 3) * 14.0
		c.draw_circle(Vector2(fx, fy), 9.0, Color(0.98, 0.88, 0.72))
		c.draw_arc(Vector2(fx, fy), 9.0, PI, TAU, 12, Color(0.85, 0.62, 0.42), 2.5, true)
	# status panel: treasure found, shovels left, flags placed
	var panel := Rect2(28.0, 108.0, w - 56.0, 66.0)
	rrect(c, panel, 22, Color(0.06, 0.20, 0.23, 0.90), Color(1, 1, 1, 0.30), 2)
	var py: float = panel.get_center().y
	_draw_gem(c, Vector2(70.0, py), 44.0, GEM_COLS[0])
	dtext(c, "%d/%d" % [found, treasure_total], Vector2(140.0, py), 32, Color.WHITE)
	dtext(c, "⚒ %d digs" % shovels, Vector2(w / 2.0 + 16.0, py), 32,
		Color(1.0, 0.55, 0.50) if shovels <= 4 else accent())
	_draw_flag(c, Vector2(w - 168.0, py), 44.0)
	dtext(c, "%d/%d" % [flagged.size(), trap_total], Vector2(w - 104.0, py), 32,
		Color.WHITE)
	# rope-bound dig-site frame
	var board := Rect2(origin, Vector2(cell_px * float(cols), cell_px * float(rows)))
	rrect(c, board.grow(16.0), 20, Color(0.36, 0.24, 0.13), Color(0.22, 0.14, 0.07), 3)
	rrect(c, board.grow(7.0), 14, Color(0.52, 0.37, 0.20))
	for i in 9:
		var px: float = board.position.x - 10.0 + float(i) * (board.size.x + 20.0) / 8.0
		c.draw_circle(Vector2(px, board.position.y - 11.0), 4.0, Color(0.85, 0.70, 0.45))
		c.draw_circle(Vector2(px, board.position.y + board.size.y + 11.0), 4.0,
			Color(0.85, 0.70, 0.45))
	for y in rows:
		for x in cols:
			_draw_tile(c, Vector2i(x, y))
	# mode line + toggle buttons
	dtext(c, "FLAG mode — mark suspected traps" if mode_flag
		else "DIG mode — hold a tile to flag",
		Vector2(w / 2.0, H() - 228.0), 27, Color(1, 1, 1, 0.95))
	_draw_mode_btn(c, _dig_btn(), false)
	_draw_mode_btn(c, _flag_btn(), true)

func _draw_mode_btn(c: Control, rect: Rect2, is_flag: bool) -> void:
	var active: bool = mode_flag == is_flag
	var base: Color = accent2().darkened(0.08) if (active and is_flag) else (
		Color(0.85, 0.58, 0.12) if active else Color(0.08, 0.24, 0.27, 0.92))
	rrect(c, rect, 24, base, Color(1, 1, 1, 0.75 if active else 0.35),
		3 if active else 2)
	rrect(c, Rect2(rect.position + Vector2(8, 6), Vector2(rect.size.x - 16, 26)), 13,
		Color(1, 1, 1, 0.22 if active else 0.10))
	var ctr: Vector2 = rect.get_center()
	if is_flag:
		_draw_flag(c, ctr + Vector2(-86.0, 2.0), 52.0)
		dtext(c, "FLAG", ctr + Vector2(26.0, 0), 40, Color.WHITE)
	else:
		# little shovel icon
		var sp: Vector2 = ctr + Vector2(-86.0, 0)
		c.draw_line(sp + Vector2(14, -24), sp + Vector2(-4, 4),
			Color(0.85, 0.66, 0.42), 9.0, true)
		c.draw_polygon(PackedVector2Array([sp + Vector2(-16, 2), sp + Vector2(8, 2),
			sp + Vector2(2, 30), sp + Vector2(-8, 30)]),
			PackedColorArray([Color(0.82, 0.86, 0.90)]))
		c.draw_arc(sp + Vector2(20, -28), 11.0, 0, TAU, 20,
			Color(0.85, 0.66, 0.42), 7.0, true)
		dtext(c, "DIG", ctr + Vector2(26.0, 0), 40, Color.WHITE)

func _draw_treasure_icon(c: Control, p: Vector2i, ctr: Vector2, s: float) -> void:
	var kind: int = int(treasure[p])
	if kind == 2:
		_draw_chest(c, ctr, s)
	elif kind == 1:
		_draw_gem(c, ctr, s,
			GEM_COLS[int(_hash2(p.x, p.y, 3) * float(GEM_COLS.size()))
			% GEM_COLS.size()])
	else:
		_draw_coin(c, ctr + Vector2(-s * 0.10, s * 0.06), s * 0.92)
		_draw_coin(c, ctr + Vector2(s * 0.20, -s * 0.14), s * 0.72)

func _draw_tile(c: Control, p: Vector2i) -> void:
	var ctr: Vector2 = _center(p)
	var rect := Rect2(origin + Vector2(float(p.x) * cell_px, float(p.y) * cell_px),
		Vector2(cell_px, cell_px)).grow(-2.5)
	if dug.has(p):
		var t: float = clampf((game_t - float(dug_at.get(p, 0.0))) / 0.16, 0.0, 1.0)
		var r2: Rect2 = rect.grow(-(1.0 - t) * cell_px * 0.16)
		if traps.has(p):
			rrect(c, r2, 12, Color(0.40, 0.22, 0.16), Color(0.90, 0.35, 0.30), 3)
			_draw_trap(c, ctr, cell_px * 0.92)
		elif treasure.has(p):
			rrect(c, r2, 12, Color(0.55, 0.38, 0.20), Color(1.0, 0.79, 0.24, 0.85), 2)
			_draw_treasure_icon(c, p, ctr, cell_px * 0.88)
			var clue: int = _clue(p)
			if clue > 0:
				# small badge: treasure still neighbouring this find
				var bp: Vector2 = r2.position + Vector2(r2.size.x - 13.0, 13.0)
				c.draw_circle(bp, 12.0, Color(0.10, 0.16, 0.20, 0.88))
				dtext(c, str(clue), bp, 19, Color.WHITE)
			_draw_pips(c, ctr, cell_px, _pips(p))
		else:
			var sand: Color = Color(0.88, 0.74, 0.50) if (p.x + p.y) % 2 == 0 \
				else Color(0.85, 0.70, 0.46)
			rrect(c, r2, 12, sand, Color(0.62, 0.46, 0.26, 0.7), 2)
			var clue2: int = _clue(p)
			if clue2 > 0:
				dtext(c, str(clue2), ctr + Vector2(0, -cell_px * 0.06),
					int(cell_px * 0.52), CLUE_COLS[clue2])
			else:
				# empty pit with pebbles
				c.draw_circle(ctr + Vector2(-cell_px * 0.14, cell_px * 0.10),
					cell_px * 0.09, Color(0.70, 0.55, 0.36))
				c.draw_circle(ctr + Vector2(cell_px * 0.16, -cell_px * 0.04),
					cell_px * 0.07, Color(0.74, 0.58, 0.38))
				c.draw_circle(ctr + Vector2(cell_px * 0.02, cell_px * 0.22),
					cell_px * 0.06, Color(0.66, 0.50, 0.32))
			_draw_pips(c, ctr, cell_px, _pips(p))
		return
	# undug soil mound
	var mound: Color = Color(0.50, 0.35, 0.19) if (p.x + p.y) % 2 == 0 \
		else Color(0.46, 0.32, 0.17)
	rrect(c, rect, 12, mound, Color(0.32, 0.21, 0.11), 2)
	rrect(c, Rect2(rect.position + Vector2(5, 4),
		Vector2(rect.size.x - 10, rect.size.y * 0.34)), 10, Color(1, 1, 1, 0.13))
	for i in 3:
		var sp2: Vector2 = rect.position + Vector2(_hash2(p.x, p.y, i + 20),
			_hash2(p.x, p.y, i + 30)) * rect.size
		c.draw_circle(sp2, 3.2, Color(0.32, 0.21, 0.11, 0.65))
	if _hash2(p.x, p.y, 5) < 0.30:
		for i in 3:
			var gx: float = ctr.x + (float(i) - 1.0) * cell_px * 0.12
			c.draw_line(Vector2(gx, ctr.y + cell_px * 0.32),
				Vector2(gx + (float(i) - 1.0) * 5.0,
				ctr.y + cell_px * 0.32 - cell_px * 0.20),
				Color(0.36, 0.72, 0.34), 4.0, true)
	elif _hash2(p.x, p.y, 6) < 0.16:
		# faint map scratch
		var r3: float = cell_px * 0.13
		c.draw_line(ctr + Vector2(-r3, -r3), ctr + Vector2(r3, r3),
			Color(0.92, 0.80, 0.58, 0.55), 3.5, true)
		c.draw_line(ctr + Vector2(r3, -r3), ctr + Vector2(-r3, r3),
			Color(0.92, 0.80, 0.58, 0.55), 3.5, true)
	if press_active and press_cell == p:
		rrect(c, rect, 12, Color(1, 1, 1, 0.28))
	if flagged.has(p):
		_draw_flag(c, ctr, cell_px * 0.80)
		if finished:
			if traps.has(p):
				c.draw_arc(ctr, cell_px * 0.38, 0, TAU, 28,
					Color(0.35, 0.95, 0.45), 4.0, true)
			else:
				var r4: float = cell_px * 0.30
				c.draw_line(ctr + Vector2(-r4, -r4), ctr + Vector2(r4, r4),
					Color(0.92, 0.25, 0.22), 7.0, true)
				c.draw_line(ctr + Vector2(r4, -r4), ctr + Vector2(-r4, r4),
					Color(0.92, 0.25, 0.22), 7.0, true)
	elif finished and traps.has(p):
		_draw_trap(c, ctr, cell_px * 0.80)
	elif finished and treasure.has(p):
		_draw_treasure_icon(c, p, ctr, cell_px * 0.80)

# ---------------------------------------------------------------- bot
func selftest_step(i: int) -> void:
	# Digger bot: opens the centre, flags one known trap, then digs the
	# treasure it has deduced (known layout), one action every 6 steps.
	# It never digs a trap, so the self-test scores and wins cleanly.
	if finished or i % 6 != 0:
		return
	if not placed:
		_dig(Vector2i(cols / 2, rows / 2))
		return
	if bot_stage == 0:
		bot_stage = 1
		for p in traps.keys():
			if not flagged.has(p):
				_toggle_flag(p)
				return
	for p in treasure.keys():
		if not dug.has(p):
			_dig(p)
			return

# Menu motif (extracted verbatim from core draw_menu_art, "treasuregrid" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	# dig grid: clue tiles, chest centre, gem, flag, shovel
	var tgl_board := Rect2(center + Vector2(-134, -104), Vector2(268, 208))
	rrect(c, tgl_board, 18, Color(0.36, 0.24, 0.13), Color(0.22, 0.14, 0.07), 3)
	for tgl_row in 3:
		for tgl_col in 3:
			var tgl_tp: Vector2 = center + Vector2(
				-124.0 + float(tgl_col) * 84.0, -94.0 + float(tgl_row) * 64.0)
			var tgl_rect := Rect2(tgl_tp, Vector2(76, 56))
			var tgl_dug: bool = (tgl_col + tgl_row * 3) in [0, 2, 6, 8]
			var tgl_soil: Color = Color(0.88, 0.74, 0.50) if tgl_dug else (
				Color(0.50, 0.35, 0.19) if (tgl_col + tgl_row) % 2 == 0
				else Color(0.46, 0.32, 0.17))
			rrect(c, tgl_rect, 10, tgl_soil, Color(0.32, 0.21, 0.11), 2)
			if not tgl_dug:
				rrect(c, Rect2(tgl_tp + Vector2(4, 3), Vector2(68, 16)), 8,
					Color(1, 1, 1, 0.13))
	# clue numbers + trap pips on the dug corners
	var tgl_clues: Array = [[-86.0, -66.0, "2", 1], [82.0, -66.0, "1", 2],
		[-86.0, 62.0, "3", 0], [82.0, 62.0, "2", 1]]
	for tgl_cl in tgl_clues:
		var tgl_cp: Vector2 = center + Vector2(float(tgl_cl[0]), float(tgl_cl[1]))
		dtext(c, str(tgl_cl[2]), tgl_cp + Vector2(0, -6), 36,
			Color(0.10, 0.38, 0.85))
		for tgl_pi in int(tgl_cl[3]):
			c.draw_circle(tgl_cp + Vector2(
				(float(tgl_pi) - float(int(tgl_cl[3]) - 1) / 2.0) * 15.0, 20),
				5.0, Color(0.88, 0.22, 0.20))
	# gem on the top-middle tile, coins bottom-middle
	var tgl_gem: Vector2 = center + Vector2(0, -66)
	c.draw_polygon(PackedVector2Array([tgl_gem + Vector2(-17, -22),
		tgl_gem + Vector2(17, -22), tgl_gem + Vector2(29, -4),
		tgl_gem + Vector2(0, 28), tgl_gem + Vector2(-29, -4)]),
		PackedColorArray([Color(0.20, 0.85, 0.80)]))
	c.draw_polygon(PackedVector2Array([tgl_gem + Vector2(-17, -22),
		tgl_gem + Vector2(17, -22), tgl_gem + Vector2(29, -4),
		tgl_gem + Vector2(-29, -4)]),
		PackedColorArray([Color(0.55, 0.96, 0.92)]))
	for tgl_coin in [[-14.0, 68.0, 21.0], [16.0, 56.0, 16.0]]:
		var tgl_kp: Vector2 = center + Vector2(float(tgl_coin[0]),
			float(tgl_coin[1]))
		var tgl_kr: float = float(tgl_coin[2])
		c.draw_circle(tgl_kp, tgl_kr, Color(0.92, 0.68, 0.12))
		c.draw_circle(tgl_kp, tgl_kr * 0.78, Color(1.0, 0.82, 0.28))
		c.draw_polygon(star_points(tgl_kp, tgl_kr * 0.48, tgl_kr * 0.22),
			PackedColorArray([Color(0.85, 0.60, 0.08)]))
	# red flag on the left-middle tile
	var tgl_fp: Vector2 = center + Vector2(-86, -2)
	c.draw_line(tgl_fp + Vector2(-6, 24), tgl_fp + Vector2(-6, -26),
		Color(0.92, 0.88, 0.78), 6.0, true)
	c.draw_polygon(PackedVector2Array([tgl_fp + Vector2(-6, -26),
		tgl_fp + Vector2(26, -17), tgl_fp + Vector2(-6, -7)]),
		PackedColorArray([accent2()]))
	c.draw_circle(tgl_fp + Vector2(-6, -29), 5.0, accent())
	# chest bursting from the centre tile
	var tgl_ch: Vector2 = center + Vector2(0, 6)
	rrect(c, Rect2(tgl_ch + Vector2(-42, -2), Vector2(84, 42)), 8,
		Color(0.48, 0.30, 0.16), Color(0.30, 0.18, 0.09), 2)
	var tgl_lid := PackedVector2Array()
	for tgl_i in 13:
		var tgl_a: float = PI - float(tgl_i) * PI / 12.0
		tgl_lid.append(tgl_ch + Vector2(cos(tgl_a) * 42.0,
			-2.0 - sin(tgl_a) * 32.0))
	c.draw_polygon(tgl_lid, PackedColorArray([Color(0.58, 0.37, 0.20)]))
	for tgl_bx in [-27.0, 27.0]:
		rrect(c, Rect2(tgl_ch + Vector2(tgl_bx - 5, -23), Vector2(10, 63)),
			4, Color(1.0, 0.79, 0.24))
	rrect(c, Rect2(tgl_ch + Vector2(-12, -14), Vector2(24, 28)), 6,
		Color(1.0, 0.82, 0.28), Color(0.80, 0.56, 0.08), 2)
	c.draw_circle(tgl_ch + Vector2(0, -2), 5.0, Color(0.35, 0.22, 0.08))
	for tgl_k in 3:
		var tgl_sa: float = time_alive * 3.0 + float(tgl_k) * TAU / 3.0
		var tgl_sp: Vector2 = tgl_ch + Vector2(cos(tgl_sa) * 62.0,
			-30.0 + sin(tgl_sa) * 26.0)
		c.draw_polygon(star_points(tgl_sp, 11.0, 5.0),
			PackedColorArray([Color(1.0, 0.90, 0.45)]))
	# shovel leaning over the top-right corner
	var tgl_piv: Vector2 = center + Vector2(148, -128)
	var tgl_dir := Vector2(-0.62, 0.78).normalized()
	var tgl_head: Vector2 = tgl_piv + tgl_dir * 78.0
	c.draw_line(tgl_piv, tgl_head, Color(0.85, 0.66, 0.42), 11.0, true)
	c.draw_arc(tgl_piv + Vector2(8, -10), 13.0, 0, TAU, 20,
		Color(0.85, 0.66, 0.42), 7.0, true)
	var tgl_side := Vector2(-tgl_dir.y, tgl_dir.x)
	c.draw_polygon(PackedVector2Array([
		tgl_head + tgl_side * 24.0,
		tgl_head - tgl_side * 24.0,
		tgl_head - tgl_side * 13.0 + tgl_dir * 38.0,
		tgl_head + tgl_side * 13.0 + tgl_dir * 38.0]),
		PackedColorArray([Color(0.82, 0.86, 0.90)]))
