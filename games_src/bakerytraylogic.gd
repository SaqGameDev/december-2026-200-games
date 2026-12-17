# Bakery Tray Logic — find the burnt rolls by their heat clues.
# A tray of rolls hides a few burnt ones. Checking a roll is safe if
# it is golden: it then shows how many of its eight neighbours are
# burnt (the heat clue), and a clue of zero opens the whole cool patch
# around it. Checking a burnt roll is a strike — three strikes and
# the tray is ruined. Flag the rolls you deduce are burnt (FLAG mode
# or long-press); correct flags pay a bonus. Tapping a revealed number
# whose flagged neighbours already match it checks the rest at once
# (chording), which is fast but strikes if a flag was wrong. The
# first check is always safe and opens a patch. Trays are baked with
# a light share of burnt rolls so the clues usually pin them down,
# and a few TASTE tests reveal a safe roll when a guess looms.
# Clear every golden roll to win; trays grow with levels.
extends "res://scripts/core.gd"

var cols: int = 6
var rows: int = 7
var burnt_total: int = 6
var strikes: int = 0
var tastes: int = 2
var burnt: Dictionary = {}        # Vector2i -> true
var revealed: Dictionary = {}     # Vector2i -> true (checked golden)
var flagged: Dictionary = {}      # Vector2i -> true
var burnt_seen: Dictionary = {}   # Vector2i -> true (struck burnt)
var started: bool = false         # first check done (safe opening)
var mode_flag: bool = false
var finished: bool = false
var game_t: float = 0.0
var cell_px: float = 90.0
var origin := Vector2.ZERO
var press_cell := Vector2i(-1, -1)
var press_t: float = 0.0
var press_active: bool = false
var long_done: bool = false
var popup_n: int = 0
var deny_t: float = 0.0

const HEAT_COLS: Array = [
	Color(0.45, 0.62, 0.42), Color(0.10, 0.48, 0.24),
	Color(0.50, 0.38, 0.02), Color(0.62, 0.30, 0.04),
	Color(0.74, 0.16, 0.12), Color(0.72, 0.14, 0.30),
	Color(0.55, 0.16, 0.48), Color(0.38, 0.20, 0.62),
	Color(0.20, 0.16, 0.55),
]
const CREAM := Color(1.0, 0.96, 0.88)
const INK := Color(0.30, 0.17, 0.09)

func game_config() -> Dictionary:
	return {
		"title": "Bakery Tray Logic",
		"subtitle": "Find the burnt rolls by their heat clues!",
		"howto": "Some rolls on the tray are burnt. Tap a roll to check it: a golden roll shows a heat number counting the burnt rolls among its eight neighbours, and a zero opens the whole cool patch around it. Checking a burnt roll is a strike — three strikes ruin the tray. Your first check is always safe.\n\nSwitch to FLAG mode, or long-press a roll, to mark the ones you deduce are burnt. Correct flags earn a bonus when the tray is cleared. Tap a revealed number whose flagged neighbours already match it to check all its other neighbours at once — fast, but a wrong flag means a strike.\n\nStuck? A TASTE test reveals one safe roll for a small score cost. Clear every golden roll to win. Trays grow wider and deeper, with more burnt rolls, as levels rise.",
		"hint": "Numbers count burnt neighbours",
		"motif": "bakerytray",
		"has_levels": true,
		"bg_top": Color(0.20, 0.10, 0.07), "bg_bot": Color(0.34, 0.16, 0.09),
		"accent": Color(1.0, 0.72, 0.28), "accent2": Color(0.85, 0.28, 0.24),
		"panel": Color(0.24, 0.13, 0.09, 0.94),
	}

func reset_game() -> void:
	cols = mini(6 + (level - 1) / 3, 8)
	rows = mini(7 + (level - 1) / 2, 11)
	var density: float = minf(0.14 + 0.004 * float(level - 1), 0.165)
	burnt_total = maxi(4, int(round(float(cols * rows) * density)))
	strikes = 0
	tastes = mini(2 + (level - 1) / 4, 4)
	revealed.clear()
	flagged.clear()
	burnt_seen.clear()
	started = false
	mode_flag = false
	finished = false
	game_t = 0.0
	press_active = false
	popup_n = 0
	deny_t = 0.0
	_bake()
	_layout()

func _bake() -> void:
	burnt.clear()
	var cells: Array = []
	for y in rows:
		for x in cols:
			cells.append(Vector2i(x, y))
	for i in range(cells.size() - 1, 0, -1):
		var j: int = rng.randi() % (i + 1)
		var tmp: Variant = cells[i]
		cells[i] = cells[j]
		cells[j] = tmp
	for i in burnt_total:
		burnt[cells[i]] = true

func _layout() -> void:
	cell_px = minf(minf((W() - 56.0) / float(cols), 688.0 / float(rows)), 98.0)
	origin = Vector2((W() - cell_px * float(cols)) / 2.0, 198.0)

func _board_bottom() -> float:
	return origin.y + cell_px * float(rows)

func _center(p: Vector2i) -> Vector2:
	return origin + Vector2((float(p.x) + 0.5) * cell_px,
		(float(p.y) + 0.5) * cell_px)

func _in_bounds(p: Vector2i) -> bool:
	return p.x >= 0 and p.y >= 0 and p.x < cols and p.y < rows

func _neighbours(p: Vector2i) -> Array:
	var out: Array = []
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			if dx == 0 and dy == 0:
				continue
			var q := Vector2i(p.x + dx, p.y + dy)
			if _in_bounds(q):
				out.append(q)
	return out

func _clue(p: Vector2i) -> int:
	var n: int = 0
	for q in _neighbours(p):
		if burnt.has(q):
			n += 1
	return n

func _safe_total() -> int:
	return cols * rows - burnt_total

# ------------------------------------------------------------ actions
func _popup_low(text: String, col: Color) -> void:
	# Deny / mode popups sit below the tray, clear of the buttons;
	# score and strike popups anchor on their roll instead.
	if deny_t > 0.0:
		return
	deny_t = 0.7
	popup_n += 1
	var px: float = W() / 2.0 + float((popup_n % 3) - 1) * 150.0
	popup(Vector2(px, minf(_board_bottom() + 100.0, 992.0)), text, col)

func _make_first_safe(p: Vector2i) -> void:
	# Move any burnt roll in the 3x3 around the first check elsewhere,
	# so the opening always floods a cool patch.
	var zone: Array = [p]
	zone.append_array(_neighbours(p))
	var moved: int = 0
	for q in zone:
		if burnt.has(q):
			burnt.erase(q)
			moved += 1
	var guard: int = 0
	while moved > 0 and guard < 400:
		guard += 1
		var cand := Vector2i(rng.randi() % cols, rng.randi() % rows)
		if burnt.has(cand) or zone.has(cand) or revealed.has(cand) \
				or flagged.has(cand):
			continue
		burnt[cand] = true
		moved -= 1

func _reveal(p: Vector2i) -> int:
	# Flood-reveal from p (known golden). Returns rolls opened.
	var opened: int = 0
	var stack: Array = [p]
	while not stack.is_empty():
		var cur: Vector2i = stack.pop_back()
		if revealed.has(cur) or burnt.has(cur) or flagged.has(cur):
			continue
		revealed[cur] = true
		opened += 1
		if _clue(cur) == 0:
			for q in _neighbours(cur):
				if not revealed.has(q):
					stack.append(q)
	return opened

func _check(p: Vector2i) -> void:
	if finished or revealed.has(p) or burnt_seen.has(p):
		return
	if flagged.has(p):
		_popup_low("Flagged — unflag to check", Color(1.0, 0.78, 0.50))
		sfx("tap", 0.8)
		return
	if not started:
		started = true
		_make_first_safe(p)
	if burnt.has(p):
		burnt_seen[p] = true
		strikes += 1
		do_shake(10.0)
		buzz(80)
		sfx("hit", 0.85)
		burst(_center(p), Color(0.35, 0.25, 0.22), 20, 260.0)
		popup(_center(p) + Vector2(0, -cell_px * 0.55),
			"Burnt! Strike %d/3" % strikes, Color(1.0, 0.55, 0.45))
		_update_hud()
		if strikes >= 3:
			finished = true
			game_over(false,
				"Three burnt rolls — the tray is ruined.\nYou cleared %d of %d golden rolls." % [
				revealed.size(), _safe_total()])
		return
	var opened: int = _reveal(p)
	if opened > 0:
		add_score(opened * 10, _center(p) + Vector2(0, -cell_px * 0.55),
			Color(1.0, 0.88, 0.50))
		burst(_center(p), accent(), mini(8 + opened, 26), 240.0)
		sfx("pop", 1.0 + float(mini(opened, 8)) * 0.05)
		buzz(14)
	_update_hud()
	_check_win()

func _toggle_flag(p: Vector2i) -> void:
	if finished or revealed.has(p) or burnt_seen.has(p):
		return
	if flagged.has(p):
		flagged.erase(p)
		sfx("tap", 0.8)
	else:
		flagged[p] = true
		sfx("select", 1.15)
		burst(_center(p), accent2(), 7, 150.0)
		# Patch 12: no immediate flag score — the HUD score rising
		# only on correct flags leaked which rolls were burnt.
		# Correct flags pay at tray clear, as the how-to states.
	buzz(14)
	_update_hud()

func _chord(p: Vector2i) -> void:
	# Tap a revealed number: if its flagged neighbours match the clue,
	# check every other neighbour at once.
	if finished or not revealed.has(p):
		return
	var clue: int = _clue(p)
	if clue == 0:
		return
	var flags: int = 0
	var unknown: Array = []
	for q in _neighbours(p):
		if flagged.has(q) or burnt_seen.has(q):
			flags += 1
		elif not revealed.has(q):
			unknown.append(q)
	if flags != clue:
		_popup_low("Flag %d around it first" % clue, Color(1.0, 0.78, 0.50))
		sfx("tap", 0.85)
		return
	if unknown.is_empty():
		return
	sfx("select", 1.3)
	for q in unknown:
		if finished:
			return
		_check(q)

func _taste() -> void:
	if finished:
		return
	if tastes <= 0:
		_popup_low("No taste tests left!", Color(1.0, 0.60, 0.52))
		sfx("fail", 0.85)
		return
	# Prefer a safe roll beside revealed ones, so the clue helps most.
	var frontier: Array = []
	var anywhere: Array = []
	for y in rows:
		for x in cols:
			var p := Vector2i(x, y)
			if revealed.has(p) or flagged.has(p) or burnt.has(p) \
					or burnt_seen.has(p):
				continue
			anywhere.append(p)
			for q in _neighbours(p):
				if revealed.has(q):
					frontier.append(p)
					break
	var pool: Array = frontier if not frontier.is_empty() else anywhere
	if pool.is_empty():
		return
	tastes -= 1
	# Patch 12: tasting first must not cancel the always-safe first
	# check (started stays false until a real check is made).
	score = maxi(0, score - 30)
	_update_hud()
	var pick: Vector2i = pool[rng.randi() % pool.size()]
	var opened: int = _reveal(pick)
	burst(_center(pick), Color(0.55, 1.0, 0.70), 18, 260.0)
	popup(_center(pick) + Vector2(0, -cell_px * 0.55),
		"Tasty! +%d opened" % opened, Color(0.60, 1.0, 0.72))
	sfx("collect", 1.1)
	buzz(20)
	_update_hud()
	_check_win()

func _check_win() -> void:
	if finished or revealed.size() < _safe_total():
		return
	finished = true
	var right_flags: int = 0
	var wrong_flags: int = 0
	for p in flagged.keys():
		if burnt.has(p):
			right_flags += 1
		else:
			wrong_flags += 1
	var flag_bonus: int = maxi(0, right_flags * 20 - wrong_flags * 10)
	var strike_bonus: int = (3 - strikes) * 100
	var time_bonus: int = maxi(0, 240 - int(game_t) * 2)
	add_score(200 + burnt_total * 25 + flag_bonus + strike_bonus + time_bonus)
	for i in 4:
		burst(Vector2(W() * (0.2 + 0.2 * float(i)), H() * 0.34),
			[accent(), accent2(), Color(1.0, 0.85, 0.45),
			Color(0.55, 1.0, 0.65)][i], 26, 340.0)
	game_over(true,
		"Tray cleared in %s!\nFlags +%d  •  Careful +%d  •  Speed +%d" % [
		_fmt_time(game_t), flag_bonus, strike_bonus, time_bonus])

func _fmt_time(t: float) -> String:
	var s: int = int(t)
	return "%d:%02d" % [s / 60, s % 60]

func tick_game(delta: float) -> void:
	if finished:
		return
	game_t += delta
	deny_t = maxf(0.0, deny_t - delta)
	if press_active and not long_done and game_t - press_t > 0.45:
		long_done = true
		if _in_bounds(press_cell):
			_toggle_flag(press_cell)

func hud_text() -> String:
	return "Lv%d Flags %d/%d" % [level, flagged.size(), burnt_total]

# ---------------------------------------------------------------- input
func _btn_rect(i: int) -> Rect2:
	var bw: float = (W() - 56.0 - 24.0) / 3.0
	return Rect2(28.0 + float(i) * (bw + 12.0), H() - 250.0, bw, 84.0)

func _cell_at(pos: Vector2) -> Vector2i:
	_layout()
	var gx: int = int(floor((pos.x - origin.x) / cell_px))
	var gy: int = int(floor((pos.y - origin.y) / cell_px))
	var p := Vector2i(gx, gy)
	return p if _in_bounds(p) else Vector2i(-1, -1)

func press(pos: Vector2) -> void:
	_layout()
	if _btn_rect(0).has_point(pos):
		mode_flag = false
		sfx("tap", 1.1)
		return
	if _btn_rect(1).has_point(pos):
		mode_flag = true
		sfx("tap", 1.25)
		return
	if _btn_rect(2).has_point(pos):
		_taste()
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
	if revealed.has(press_cell):
		_chord(press_cell)
	elif mode_flag:
		_toggle_flag(press_cell)
	else:
		_check(press_cell)

# ---------------------------------------------------------------- drawing
func _hash2(x: int, y: int, k: int) -> float:
	var v: int = (x * 374761393 + y * 668265263 + k * 1442695041) & 0x7fffffff
	return float(v % 1000) / 1000.0

func _draw_roll(c: Control, ctr: Vector2, s: float, burnt_roll: bool,
		seed_x: int, seed_y: int) -> void:
	# Domed roll: shadow, body, baked top, score slash, sesame seeds.
	var r: float = s * 0.40
	c.draw_circle(ctr + Vector2(0, r * 0.34), r * 0.96, Color(0, 0, 0, 0.28))
	var body: Color = Color(0.16, 0.11, 0.09) if burnt_roll \
		else Color(0.82, 0.54, 0.26)
	var top: Color = Color(0.28, 0.20, 0.16) if burnt_roll \
		else Color(0.96, 0.70, 0.36)
	c.draw_circle(ctr, r, body)
	c.draw_circle(ctr + Vector2(0, -r * 0.16), r * 0.82, top)
	c.draw_circle(ctr + Vector2(-r * 0.30, -r * 0.42), r * 0.34,
		Color(1, 1, 1, 0.10 if burnt_roll else 0.30))
	# score slash across the dome
	var slash: Color = Color(0.08, 0.05, 0.04) if burnt_roll \
		else Color(0.99, 0.86, 0.58)
	c.draw_line(ctr + Vector2(-r * 0.52, -r * 0.30),
		ctr + Vector2(r * 0.52, -r * 0.06), slash, s * 0.055, true)
	if burnt_roll:
		# char cracks + a wisp of smoke
		for k in 3:
			var a: float = -0.9 + float(k) * 0.85
			c.draw_line(ctr, ctr + Vector2(cos(a), sin(a)) * r * 0.78,
				Color(0.05, 0.03, 0.03), 3.5, true)
		var wisp: float = sin(time_alive * 2.6 + ctr.x * 0.05) * 5.0
		c.draw_circle(ctr + Vector2(wisp, -r - 12.0), 8.0,
			Color(0.75, 0.72, 0.70, 0.45))
		c.draw_circle(ctr + Vector2(-wisp, -r - 26.0), 6.0,
			Color(0.75, 0.72, 0.70, 0.30))
	else:
		for k in 5:
			var sp: Vector2 = ctr + Vector2(
				(_hash2(seed_x, seed_y, k + 3) - 0.5) * r * 1.25,
				(_hash2(seed_x, seed_y, k + 17) - 0.5) * r * 1.05 - r * 0.12)
			c.draw_circle(sp, s * 0.028, Color(1.0, 0.93, 0.74))

func _draw_flag(c: Control, ctr: Vector2, s: float) -> void:
	# Toothpick flag planted in the roll.
	var base: Vector2 = ctr + Vector2(s * 0.10, -s * 0.05)
	var tip: Vector2 = ctr + Vector2(s * 0.10, -s * 0.52)
	c.draw_line(base, tip, Color(0.92, 0.80, 0.58), 5.0, true)
	var wave: float = sin(time_alive * 5.0 + ctr.x * 0.04) * 3.0
	c.draw_polygon(PackedVector2Array([tip,
		tip + Vector2(s * 0.34, s * 0.10 + wave),
		tip + Vector2(0, s * 0.22)]), PackedColorArray([accent2()]))
	c.draw_circle(tip, 4.5, Color(1.0, 0.85, 0.40))

func draw_game(c: Control) -> void:
	_layout()
	var w: float = W()
	# status panel: burnt count, strikes, timer (HUD strip stays clear)
	var panel := Rect2(28.0, 100.0, w - 56.0, 66.0)
	rrect(c, panel, 22, CREAM, Color(0.72, 0.52, 0.34), 2)
	var py: float = panel.get_center().y
	_draw_roll(c, Vector2(70.0, py + 4.0), 56.0, true, 7, 7)
	dtext(c, "%d burnt" % burnt_total, Vector2(168.0, py), 31, INK)
	for i in 3:
		var sp := Vector2(w / 2.0 - 44.0 + float(i) * 44.0, py)
		var alive: bool = i < 3 - strikes
		c.draw_circle(sp, 17.0, Color(0.88, 0.30, 0.26) if alive
			else Color(0.78, 0.72, 0.68))
		c.draw_arc(sp, 17.0, 0, TAU, 24, Color(0.55, 0.36, 0.24), 2.5, true)
		if alive:
			c.draw_line(sp + Vector2(-7, -7), sp + Vector2(7, 7),
				Color.WHITE, 4.5, true)
			c.draw_line(sp + Vector2(7, -7), sp + Vector2(-7, 7),
				Color.WHITE, 4.5, true)
		else:
			dtext(c, "–", sp, 26, Color(0.30, 0.24, 0.20))
	dtext(c, _fmt_time(game_t), Vector2(w - 92.0, py), 32, INK)
	# oven glow behind the tray
	var board := Rect2(origin, Vector2(cell_px * float(cols),
		cell_px * float(rows)))
	c.draw_circle(board.get_center(), board.size.length() * 0.42,
		Color(1.0, 0.55, 0.18, 0.13))
	# metal tray with rim handles
	rrect(c, board.grow(26.0), 26, Color(0.42, 0.40, 0.44),
		Color(0.68, 0.66, 0.70), 3)
	rrect(c, board.grow(14.0), 20, Color(0.55, 0.53, 0.57))
	rrect(c, board.grow(4.0), 14, Color(0.93, 0.85, 0.70))
	for side in [-1.0, 1.0]:
		var hx: float = board.get_center().x + side * (board.size.x / 2.0 + 26.0)
		rrect(c, Rect2(hx - 9.0, board.get_center().y - 34.0, 18.0, 68.0), 9,
			Color(0.36, 0.34, 0.38), Color(0.68, 0.66, 0.70), 2)
	for y in rows:
		for x in cols:
			_draw_cell(c, Vector2i(x, y))
	# mode line + buttons + footer tip
	var mode_y: float = minf(_board_bottom() + 52.0, H() - 282.0)
	rrect(c, Rect2(w / 2.0 - 300.0, mode_y - 24.0, 600.0, 48.0), 24,
		Color(0.16, 0.08, 0.05, 0.88), Color(1, 1, 1, 0.25), 2)
	dtext(c, "FLAG mode — tap rolls to mark them" if mode_flag
		else "CHECK mode — hold a roll to flag it",
		Vector2(w / 2.0, mode_y), 26, Color(1.0, 0.94, 0.84))
	for i in 3:
		_draw_btn(c, i)
	dtext(c, "Tap a number to chord-check its neighbours",
		Vector2(w / 2.0, H() - 140.0), 27, Color(1.0, 0.90, 0.76, 0.95), false)

func _draw_btn(c: Control, i: int) -> void:
	var rect: Rect2 = _btn_rect(i)
	var active: bool = (i == 0 and not mode_flag) or (i == 1 and mode_flag)
	var taste_ready: bool = i == 2 and tastes > 0 and not finished
	var base: Color = Color(0.30, 0.18, 0.11, 0.95)
	if active:
		base = Color(0.62, 0.38, 0.09) if i == 0 else Color(0.72, 0.25, 0.21)
	elif taste_ready:
		base = Color(0.14, 0.44, 0.26)
	rrect(c, rect, 24, base, Color(1, 1, 1, 0.75 if (active or taste_ready)
		else 0.35), 3 if (active or taste_ready) else 2)
	rrect(c, Rect2(rect.position + Vector2(8, 6),
		Vector2(rect.size.x - 16, 26)), 13,
		Color(1, 1, 1, 0.12 if (active or taste_ready) else 0.08))
	var ctr: Vector2 = rect.get_center()
	if i == 0:
		_draw_roll(c, ctr + Vector2(-64.0, 6.0), 54.0, false, 3, 3)
		dtext(c, "CHECK", ctr + Vector2(30.0, 0), 33, Color.WHITE)
	elif i == 1:
		_draw_flag(c, ctr + Vector2(-70.0, 16.0), 62.0)
		dtext(c, "FLAG", ctr + Vector2(28.0, 0), 33, Color.WHITE)
	else:
		dtext(c, "TASTE x%d" % tastes, ctr, 33,
			Color.WHITE if taste_ready else Color(1, 1, 1, 0.55))

func _draw_cell(c: Control, p: Vector2i) -> void:
	var ctr: Vector2 = _center(p)
	var rect := Rect2(origin + Vector2(float(p.x) * cell_px,
		float(p.y) * cell_px), Vector2(cell_px, cell_px)).grow(-2.0)
	# parchment checker
	var parch: Color = Color(0.95, 0.88, 0.74) if (p.x + p.y) % 2 == 0 \
		else Color(0.90, 0.82, 0.66)
	rrect(c, rect, 10, parch)
	if press_active and press_cell == p:
		rrect(c, rect, 10, Color(1, 1, 1, 0.35))
	if revealed.has(p):
		# pale crumb disc with the heat clue
		var r: float = cell_px * 0.40
		c.draw_circle(ctr + Vector2(0, 3), r, Color(0.80, 0.68, 0.50))
		c.draw_circle(ctr, r, Color(0.99, 0.93, 0.80))
		var clue: int = _clue(p)
		if clue > 0:
			# heat ring thickens with the clue
			c.draw_arc(ctr, r - 3.0, 0, TAU, 36, HEAT_COLS[clue],
				3.0 + float(clue) * 1.2, true)
			dtext(c, str(clue), ctr, int(cell_px * 0.52), HEAT_COLS[clue])
		else:
			c.draw_circle(ctr, cell_px * 0.07, Color(0.62, 0.74, 0.52))
	elif burnt_seen.has(p) or (finished and burnt.has(p)):
		_draw_roll(c, ctr, cell_px * 0.96, true, p.x, p.y)
		if flagged.has(p):
			_draw_flag(c, ctr, cell_px * 0.96)
	elif flagged.has(p):
		_draw_roll(c, ctr, cell_px * 0.96, false, p.x, p.y)
		_draw_flag(c, ctr, cell_px * 0.96)
		if finished:
			# wrong flag revealed at the end
			var r2: float = cell_px * 0.30
			c.draw_line(ctr + Vector2(-r2, r2 * 0.4),
				ctr + Vector2(r2, r2 * 1.1), Color(0.85, 0.22, 0.18), 7.0, true)
			c.draw_line(ctr + Vector2(r2, r2 * 0.4),
				ctr + Vector2(-r2, r2 * 1.1), Color(0.85, 0.22, 0.18), 7.0, true)
	else:
		_draw_roll(c, ctr, cell_px * 0.96, false, p.x, p.y)

# ---------------------------------------------------------------- bot
func selftest_step(i: int) -> void:
	# Baker bot, paced so the tray is still mid-deduction in the
	# screenshots: opens the centre, then alternates flagging a roll
	# the clues force to be burnt and checking a roll the clues force
	# safe. When no clue forces a move it peeks at the tray (like the
	# star-chart bot) rather than striking, so the run always scores.
	if finished or i % 24 != 0:
		return
	if not started:
		_check(Vector2i(cols / 2, rows / 2))
		return
	var forced_burnt: Array = []
	var forced_safe: Array = []
	for p in revealed.keys():
		var clue: int = _clue(p)
		if clue == 0:
			continue
		var flags: int = 0
		var unknown: Array = []
		for q in _neighbours(p):
			if flagged.has(q) or burnt_seen.has(q):
				flags += 1
			elif not revealed.has(q):
				unknown.append(q)
		if unknown.is_empty():
			continue
		if flags == clue:
			for q in unknown:
				if not forced_safe.has(q):
					forced_safe.append(q)
		elif clue - flags == unknown.size():
			for q in unknown:
				if not forced_burnt.has(q):
					forced_burnt.append(q)
	# alternate flag / check so both mechanics show in the shots
	var want_flag: bool = (i / 24) % 3 != 2
	if want_flag and not forced_burnt.is_empty():
		_toggle_flag(forced_burnt[0])
		return
	if not forced_safe.is_empty():
		# check a numbered frontier roll (opens one, keeps pacing)
		for q in forced_safe:
			if _clue(q) > 0:
				_check(q)
				return
		_check(forced_safe[0])
		return
	if not forced_burnt.is_empty():
		_toggle_flag(forced_burnt[0])
		return
	# no forced move: peek — flag a burnt roll or check a safe one
	if want_flag:
		for p in burnt.keys():
			if not flagged.has(p) and not burnt_seen.has(p):
				_toggle_flag(p)
				return
	for y in rows:
		for x in cols:
			var p := Vector2i(x, y)
			if not revealed.has(p) and not flagged.has(p) \
					and not burnt.has(p) and _clue(p) > 0:
				_check(p)
				return

# Menu motif (extracted verbatim from core draw_menu_art, "bakerytray" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	center.y += 30.0  # clear the menu subtitle
	# baking tray of rolls: one checked with a heat clue,
	# one flagged, one burnt and smoking
	c.draw_circle(center + Vector2(0, -6), 168.0,
		Color(1.0, 0.55, 0.18, 0.16))
	var btl_tray := Rect2(center + Vector2(-176, -118),
		Vector2(352, 224))
	rrect(c, btl_tray.grow(14.0), 24, Color(0.42, 0.40, 0.44),
		Color(0.68, 0.66, 0.70), 3)
	rrect(c, btl_tray, 18, Color(0.93, 0.85, 0.70))
	for btl_side in [-1.0, 1.0]:
		rrect(c, Rect2(center + Vector2(btl_side * 196.0 - 9, -40),
			Vector2(18, 72)), 9, Color(0.36, 0.34, 0.38),
			Color(0.68, 0.66, 0.70), 2)
	var btl_pos: Array = [Vector2(-112, -56), Vector2(0, -56),
		Vector2(112, -56), Vector2(-112, 48), Vector2(0, 48),
		Vector2(112, 48)]
	for btl_i in 6:
		var btl_ctr: Vector2 = center + (btl_pos[btl_i] as Vector2)
		var btl_r: float = 46.0
		if btl_i == 1:
			# checked roll: pale crumb disc with heat clue
			c.draw_circle(btl_ctr + Vector2(0, 4), btl_r,
				Color(0.80, 0.68, 0.50))
			c.draw_circle(btl_ctr, btl_r, Color(0.99, 0.93, 0.80))
			c.draw_arc(btl_ctr, btl_r - 4.0, 0, TAU, 36,
				Color(0.78, 0.62, 0.08), 6.0, true)
			dtext(c, "2", btl_ctr, 52, Color(0.78, 0.62, 0.08))
			continue
		var btl_burnt: bool = btl_i == 4
		c.draw_circle(btl_ctr + Vector2(0, 14), btl_r * 0.96,
			Color(0, 0, 0, 0.25))
		c.draw_circle(btl_ctr, btl_r, Color(0.16, 0.11, 0.09)
			if btl_burnt else Color(0.82, 0.54, 0.26))
		c.draw_circle(btl_ctr + Vector2(0, -8), btl_r * 0.82,
			Color(0.28, 0.20, 0.16) if btl_burnt
			else Color(0.96, 0.70, 0.36))
		c.draw_circle(btl_ctr + Vector2(-14, -20), 15.0,
			Color(1, 1, 1, 0.10 if btl_burnt else 0.30))
		c.draw_line(btl_ctr + Vector2(-24, -14),
			btl_ctr + Vector2(24, -3), Color(0.08, 0.05, 0.04)
			if btl_burnt else Color(0.99, 0.86, 0.58), 6.0, true)
		if btl_burnt:
			for btl_k in 3:
				var btl_a: float = -0.9 + float(btl_k) * 0.85
				c.draw_line(btl_ctr, btl_ctr
					+ Vector2(cos(btl_a), sin(btl_a)) * 36.0,
					Color(0.05, 0.03, 0.03), 4.0, true)
			var btl_wisp: float = sin(time_alive * 2.6) * 6.0
			c.draw_circle(btl_ctr + Vector2(btl_wisp, -62), 10.0,
				Color(0.78, 0.75, 0.72, 0.50))
			c.draw_circle(btl_ctr + Vector2(-btl_wisp, -82), 7.5,
				Color(0.78, 0.75, 0.72, 0.34))
		else:
			for btl_k2 in 5:
				var btl_sp: Vector2 = btl_ctr + Vector2(
					sin(float(btl_i * 7 + btl_k2 * 13)) * 26.0,
					cos(float(btl_i * 5 + btl_k2 * 17)) * 20.0 - 6.0)
				c.draw_circle(btl_sp, 3.4, Color(1.0, 0.93, 0.74))
		if btl_i == 3:
			# toothpick flag on the suspected roll
			var btl_tip: Vector2 = btl_ctr + Vector2(6, -58)
			c.draw_line(btl_ctr + Vector2(6, -4), btl_tip,
				Color(0.92, 0.80, 0.58), 5.0, true)
			var btl_wave: float = sin(time_alive * 5.0) * 3.0
			c.draw_polygon(PackedVector2Array([btl_tip,
				btl_tip + Vector2(38, 11 + btl_wave),
				btl_tip + Vector2(0, 24)]),
				PackedColorArray([accent2()]))
			c.draw_circle(btl_tip, 5.0, Color(1.0, 0.85, 0.40))
	# rolling pin under the tray
	var btl_pin: Vector2 = center + Vector2(0, 148)
	rrect(c, Rect2(btl_pin + Vector2(-104, -17), Vector2(208, 34)),
		17, Color(0.78, 0.58, 0.36), Color(0.55, 0.38, 0.22), 3)
	for btl_side2 in [-1.0, 1.0]:
		rrect(c, Rect2(btl_pin + Vector2(btl_side2 * 132.0 - 26, -9),
			Vector2(52, 18)), 9, Color(0.60, 0.40, 0.24))
	for btl_k3 in 3:
		var btl_spark: Vector2 = center + Vector2(
			-150.0 + float(btl_k3) * 150.0,
			-146.0 + sin(time_alive * 3.0 + float(btl_k3) * 2.1) * 6.0)
		c.draw_polygon(star_points(btl_spark, 10.0, 4.5),
			PackedColorArray([Color(1.0, 0.85, 0.45)]))
