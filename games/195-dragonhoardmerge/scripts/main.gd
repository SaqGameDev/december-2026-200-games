# Dragon Hoard Merge — portrait merge game on a sleeping dragon.
# Drag (or tap-tap) two treasures of the same tier together to
# merge up the chain: copper, silver and gold coins, then ruby,
# emerald, a golden crown and finally the Moon Chalice. Every
# item on the board adds to the hoard's value; reach the level's
# hoard-value goal to win. The twist: the dragon sleeps on the
# hoard, and the fuller the board gets, the more he stirs — the
# wake meter climbs while the grid is crowded and only settles
# when you merge space free. If it fills, he wakes, shakes the
# cave and taxes your single largest item, and you lose one of
# three patience hearts. Distinct from earlier merges: no melt
# clocks, no walk-offs, no sequences — board fullness itself is
# the pressure, and merging is both progress and the sedative.
extends "res://scripts/core.gd"

const COLS := 5
const ROWS := 5
const EMPTY := 0
const TOP_TIER := 7

var grid: Array = []       # grid[y][x] = tier 1..7 or EMPTY
var cell: float = 118.0
var origin := Vector2.ZERO
var selected := Vector2i(-1, -1)
var drag_pos := Vector2.ZERO
var drag_start := Vector2.ZERO
var dragging: bool = false
var hoard_goal: int = 240
var crate: int = 70
var next_tier: int = 1
var merges: int = 0
var busy: float = 0.0
var ended: bool = false
var anim: Dictionary = {}
var crate_rect := Rect2()
var popup_slot: int = 0
var msg: String = ""
var msg_t: float = 0.0
# the dragon: wake meter 0..100, patience hearts, wake theatrics
var wake: float = 0.0
var patience: int = 3
var wakes: int = 0
var wake_anim: float = 0.0   # >0 while he is up and roaring
var tax_pos := Vector2.ZERO
var tax_tier: int = 0
var soothed: float = 0.0     # brief calm glow after a good merge
var tier_names := ["", "Copper Coin", "Silver Coin", "Gold Coin",
	"Ruby", "Emerald", "Golden Crown", "Moon Chalice"]
var tier_short := ["", "Copper", "Silver", "Gold", "Ruby",
	"Emerald", "Crown", "Chalice"]
var tier_value := [0, 1, 3, 8, 20, 50, 130, 340]
var tier_cols: Array[Color] = [Color(0, 0, 0, 0),
	Color(0.85, 0.52, 0.30), Color(0.82, 0.86, 0.92),
	Color(1.0, 0.78, 0.25), Color(0.92, 0.22, 0.32),
	Color(0.20, 0.85, 0.50), Color(1.0, 0.68, 0.20),
	Color(0.72, 0.80, 1.0)]

func game_config() -> Dictionary:
	return {
		"title": "Dragon Hoard Merge",
		"subtitle": "Merge treasure. Mind the dragon.",
		"howto": "Drag a treasure onto another of the same tier — or tap one, then tap its partner — to merge up the chain: copper, silver and gold coins, then ruby, emerald, golden crown and the Moon Chalice. Every item on the board counts toward the hoard's value; reach the goal value to win the level.\n\nThe dragon sleeps on his hoard. The fuller the board, the more he stirs: his wake meter climbs while the grid is crowded and settles again when you merge space free. If the meter fills he wakes, shakes the cave and taxes your single largest item — and you lose one of three patience hearts. Three wakes and he drives you out.\n\nTap the coin sack to drop the previewed next treasure onto the board; moving and swapping pieces is free. Merge often, keep the board roomy, and never let him wake over a crown!",
		"hint": "Merge coins, don't wake him",
		"motif": "dragonhoard",
		"has_levels": true,
		"bg_top": Color(0.165, 0.082, 0.188), "bg_bot": Color(0.090, 0.043, 0.125),
		"accent": Color(1.0, 0.773, 0.239), "accent2": Color(0.247, 0.851, 0.643),
		"panel": Color(0.141, 0.075, 0.180, 0.95),
	}

func _layout() -> void:
	cell = minf((base_w() - 128.0) / COLS, 152.0)
	origin = Vector2((base_w() - cell * COLS) / 2.0, 292.0)
	crate_rect = Rect2(base_w() - 248, 190, 204, 68)

func _roll_next() -> int:
	var r := rng.randf()
	if r < 0.62:
		return 1
	if r < 0.90:
		return 2
	return 3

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
	hoard_goal = 240 + mini(level - 1, 6) * 70
	crate = 66 + mini(level - 1, 4) * 4
	merges = 0
	busy = 0.0
	ended = false
	anim.clear()
	msg = ""
	msg_t = 0.0
	wake = 0.0
	patience = 3
	wakes = 0
	wake_anim = 0.0
	tax_tier = 0
	soothed = 0.0
	next_tier = _roll_next()
	# opening hoard: merge-ready pairs at every low tier, board
	# about half full so the dragon starts peacefully asleep
	var opening: Array = [1, 1, 1, 1, 1, 2, 2, 2, 2, 3, 3, 3, 4]
	if level >= 3:
		opening.append(2)
		opening.append(1)
	var spots: Array = []
	for y in ROWS:
		for x in COLS:
			spots.append(Vector2i(x, y))
	spots.shuffle()
	for i in opening.size():
		var p: Vector2i = spots[i]
		grid[p.y][p.x] = int(opening[i])
		anim["%d,%d" % [p.x, p.y]] = 0.0

func _center(p: Vector2i) -> Vector2:
	return origin + Vector2((p.x + 0.5) * cell, (p.y + 0.5) * cell)

func _cell_at(pos: Vector2) -> Vector2i:
	var lx := int(floor((pos.x - origin.x) / cell))
	var ly := int(floor((pos.y - origin.y) / cell))
	if lx < 0 or ly < 0 or lx >= COLS or ly >= ROWS:
		return Vector2i(-1, -1)
	return Vector2i(lx, ly)

func _say(text: String) -> void:
	msg = text
	msg_t = 2.6

# Stacked below-board popups get successive anchors 62px apart,
# clear of the board above and the tier ladder below.
func _below_popup(text: String, colr: Color) -> void:
	if popup_slot > 1:
		return
	popup(Vector2(base_w() / 2, origin.y + cell * ROWS + 48 + popup_slot * 62),
		text, colr)
	popup_slot += 1

func _empty_cells() -> Array:
	var out: Array = []
	for y in ROWS:
		for x in COLS:
			if int(grid[y][x]) == EMPTY:
				out.append(Vector2i(x, y))
	return out

func _filled() -> int:
	var n: int = 0
	for y in ROWS:
		for x in COLS:
			if int(grid[y][x]) != EMPTY:
				n += 1
	return n

func hoard_value() -> int:
	var total: int = 0
	for y in ROWS:
		for x in COLS:
			total += int(tier_value[int(grid[y][x])])
	return total

func _has_merge() -> bool:
	var counts := {}
	for y in ROWS:
		for x in COLS:
			var t: int = grid[y][x]
			if t >= 1 and t < TOP_TIER:
				counts[t] = int(counts.get(t, 0)) + 1
				if int(counts[t]) >= 2:
					return true
	return false

func press(pos: Vector2) -> void:
	pos -= _scene_off()  # Patch Pass 4 viewport
	if busy > 0.0 or ended:
		return
	_layout()
	var cpos := _cell_at(pos)
	if cpos.x < 0:
		if crate_rect.has_point(pos):
			_drop_coin()
		return
	var kind: int = grid[cpos.y][cpos.x]
	if selected.x >= 0 and cpos != selected:
		_drop_on(selected, cpos)
		return
	if kind == EMPTY:
		selected = Vector2i(-1, -1)
		return
	selected = cpos
	drag_start = pos
	drag_pos = pos
	dragging = true
	sfx("tap", 1.12)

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
		return # a tap: keep it selected for tap-tap merging
	var cpos := _cell_at(pos)
	if cpos.x >= 0 and selected.x >= 0 and cpos != selected:
		_drop_on(selected, cpos)
	else:
		selected = Vector2i(-1, -1)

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
		_say("Tucked into the hoard")
		return
	if a == b and a < TOP_TIER:
		_merge(from, to)
		return
	grid[to.y][to.x] = a
	grid[from.y][from.x] = b
	anim["%d,%d" % [to.x, to.y]] = 0.0
	anim["%d,%d" % [from.x, from.y]] = 0.0
	sfx("tap", 0.95)
	_say("Swapped places")

func _drop_coin() -> void:
	if ended:
		return
	if crate <= 0:
		sfx("fail", 1.1)
		buzz(18)
		_say("Sack is empty - merge!")
		return
	var empties := _empty_cells()
	if empties.is_empty():
		sfx("fail", 1.1)
		buzz(18)
		_say("Board full - he is stirring!")
		return
	popup_slot = 0
	crate -= 1
	var p: Vector2i = empties[rng.randi_range(0, empties.size() - 1)]
	grid[p.y][p.x] = next_tier
	anim["%d,%d" % [p.x, p.y]] = 0.0
	burst(_center(p), tier_cols[next_tier].lightened(0.25), 10, 180.0)
	sfx("bounce", 1.15)
	_say("%s added to the hoard" % tier_names[next_tier])
	next_tier = _roll_next()
	busy = 0.12
	_check_end()

func _merge(from: Vector2i, to: Vector2i) -> void:
	var a: int = grid[from.y][from.x]
	grid[from.y][from.x] = EMPTY
	popup_slot = 0
	merges += 1
	busy = 0.16
	var result: int = a + 1
	grid[to.y][to.x] = result
	anim["%d,%d" % [to.x, to.y]] = 0.0
	var ctr := _center(to)
	burst(ctr, tier_cols[result].lightened(0.30), 16 + result * 3, 250.0)
	var pop_at := Vector2(clampf(ctr.x, 150.0, base_w() - 150.0),
		ctr.y - cell * 0.42)
	add_score(10 << result, pop_at, Color(1.0, 0.94, 0.70))
	sfx("merge", 0.90 + 0.08 * float(result))
	# merging frees space and soothes the dragon
	var calm: float = 5.0 + float(result) * 2.0
	if wake > 1.0:
		_below_popup("He settles... -%d wake" % int(calm), accent2())
	wake = maxf(0.0, wake - calm)
	soothed = 1.2
	if result >= TOP_TIER:
		_below_popup("The Moon Chalice!", accent())
		_say("A legendary artefact!")
		burst(ctr, accent(), 34, 360.0)
		sfx("success")
		buzz(50)
	elif result >= 6:
		_say("A golden crown for the hoard")
	elif result >= 4:
		_say("%s glitters in the pile" % tier_names[result])
	else:
		_say("%s merged" % tier_names[result])
	_check_end()

# The meter filled: he wakes, roars, and taxes the largest item.
func _dragon_wakes() -> void:
	wakes += 1
	patience -= 1
	wake = 32.0
	wake_anim = 1.6
	popup_slot = 0
	# find the single largest item on the board
	var best := Vector2i(-1, -1)
	var best_tier: int = 0
	for y in ROWS:
		for x in COLS:
			var t: int = grid[y][x]
			if t > best_tier:
				best_tier = t
				best = Vector2i(x, y)
	do_shake(13.0)
	buzz(90)
	sfx("fail", 0.55)
	sfx("hit", 0.5)
	if best.x >= 0:
		tax_pos = _center(best)
		tax_tier = best_tier
		grid[best.y][best.x] = EMPTY
		burst(tax_pos, Color(1.0, 0.55, 0.30), 36, 380.0)
		burst(tax_pos, accent(), 20, 280.0)
		_below_popup("HE WAKES! Taxed: %s" % tier_names[best_tier],
			Color(1.0, 0.62, 0.50))
		_say("He took your %s!" % tier_short[best_tier])
	else:
		_below_popup("HE WAKES! Nothing to tax", Color(1.0, 0.62, 0.50))
		_say("An empty hoard enrages him!")
	if patience <= 0:
		ended = true
		game_over(false, "The dragon woke three times and drove you from the cave. You built a hoard worth %d of %d — merge space free before his wake meter fills."
			% [hoard_value(), hoard_goal])
	else:
		_check_end()

func _check_end() -> void:
	if state == ST_OVER or ended:
		return
	if hoard_value() >= hoard_goal:
		ended = true
		popup_slot = 0
		var bonus: int = maxi(0, crate * 5 + patience * 120)
		add_score(bonus, Vector2(base_w() / 2,
			origin.y + cell * ROWS + 48), accent())
		game_over(true, "A hoard worth %d, and the dragon never truly woke. %d patience to spare and %d treasures left in the sack."
			% [hoard_value(), patience, crate])
	elif crate <= 0 and not _has_merge():
		ended = true
		game_over(false, "The sack is empty and no pair is left to merge. Your hoard reached %d of %d — merge earlier instead of hoarding loose coins."
			% [hoard_value(), hoard_goal])

func tick_game(delta: float) -> void:
	busy = maxf(0.0, busy - delta)
	msg_t = maxf(0.0, msg_t - delta)
	soothed = maxf(0.0, soothed - delta)
	wake_anim = maxf(0.0, wake_anim - delta)
	var done: Array = []
	for k in anim.keys():
		anim[k] = float(anim[k]) + delta * 3.2
		if float(anim[k]) >= 1.0:
			done.append(k)
	for k2 in done:
		anim.erase(k2)
	if ended:
		return
	# the wake meter: board fullness is the pressure. Below half
	# full he sleeps deeper; past three-fifths he stirs faster
	# the more crowded the hoard gets.
	var fill: float = float(_filled()) / float(COLS * ROWS)
	var rate: float = 0.0
	if fill < 0.50:
		rate = -3.2
	elif fill < 0.62:
		rate = 0.55
	else:
		rate = 1.1 + (fill - 0.62) * 15.0
	rate *= 1.0 + float(mini(level - 1, 9)) * 0.06  # Patch 10: cap wake-rate growth (was x2.44 at L25)
	wake = clampf(wake + rate * delta, 0.0, 100.0)
	if wake >= 100.0 and wake_anim <= 0.0:
		_dragon_wakes()

func hud_text() -> String:
	var hearts: String = ""
	for i in 3:
		hearts += "♥" if i < patience else "♡"
	return "Lv%d %s %d/%d" % [level, hearts, hoard_value(), hoard_goal]

func _ellipse(c: Control, ctr: Vector2, rx: float, ry: float,
		colr: Color) -> void:
	var pts := PackedVector2Array()
	for i in 28:
		var a := float(i) / 28.0 * TAU
		pts.append(ctr + Vector2(cos(a) * rx, sin(a) * ry))
	c.draw_polygon(pts, PackedColorArray([colr]))

func _gem(c: Control, ctr: Vector2, s: float, colr: Color) -> void:
	# faceted cut gem: crown table, girdle and pavilion point
	var top := PackedVector2Array([
		ctr + Vector2(-s * 0.55, -s * 0.72),
		ctr + Vector2(s * 0.55, -s * 0.72),
		ctr + Vector2(s * 0.95, -s * 0.18),
		ctr + Vector2(-s * 0.95, -s * 0.18)])
	c.draw_polygon(top, PackedColorArray([colr.lightened(0.22)]))
	var pav := PackedVector2Array([
		ctr + Vector2(-s * 0.95, -s * 0.18),
		ctr + Vector2(s * 0.95, -s * 0.18),
		ctr + Vector2(0, s * 0.95)])
	c.draw_polygon(pav, PackedColorArray([colr.darkened(0.10)]))
	var facet := PackedVector2Array([
		ctr + Vector2(-s * 0.55, -s * 0.72),
		ctr + Vector2(0, -s * 0.18),
		ctr + Vector2(0, s * 0.95),
		ctr + Vector2(-s * 0.95, -s * 0.18)])
	c.draw_polygon(facet, PackedColorArray([Color(1, 1, 1, 0.16)]))
	c.draw_line(ctr + Vector2(-s * 0.95, -s * 0.18),
		ctr + Vector2(s * 0.95, -s * 0.18),
		Color(1, 1, 1, 0.65), s * 0.09, true)
	c.draw_circle(ctr + Vector2(-s * 0.34, -s * 0.50), s * 0.13,
		Color(1, 1, 1, 0.9))
	c.draw_polygon(star_points(ctr + Vector2(s * 0.52, -s * 0.62),
		s * 0.30, s * 0.12), PackedColorArray([Color(1, 1, 1, 0.85)]))

func _coin(c: Control, ctr: Vector2, s: float, colr: Color,
		stamp: int) -> void:
	c.draw_circle(ctr + Vector2(0, s * 0.10), s * 0.92,
		colr.darkened(0.38))
	c.draw_circle(ctr, s * 0.92, colr)
	c.draw_arc(ctr, s * 0.92, PI * 1.02, PI * 1.62, 18,
		Color(1, 1, 1, 0.65), s * 0.13, true)
	c.draw_arc(ctr, s * 0.70, 0, TAU, 36, colr.darkened(0.28), s * 0.10, true)
	if stamp == 1:
		# copper: a claw slash
		for i in 3:
			var off: float = (float(i) - 1.0) * s * 0.34
			c.draw_line(ctr + Vector2(off - s * 0.16, -s * 0.42),
				ctr + Vector2(off + s * 0.16, s * 0.42),
				colr.darkened(0.35), s * 0.15, true)
	elif stamp == 2:
		# silver: a crescent moon
		c.draw_circle(ctr + Vector2(-s * 0.08, 0), s * 0.44,
			colr.darkened(0.30))
		c.draw_circle(ctr + Vector2(s * 0.16, -s * 0.14), s * 0.38, colr)
	else:
		# gold: a stamped star
		c.draw_polygon(star_points(ctr, s * 0.52, s * 0.22),
			PackedColorArray([colr.darkened(0.26)]))
		c.draw_polygon(star_points(ctr, s * 0.38, s * 0.16),
			PackedColorArray([colr.lightened(0.28)]))

func _draw_item(c: Control, ctr: Vector2, tier: int, s: float) -> void:
	# s = half-size of the item art
	var colr: Color = tier_cols[tier]
	match tier:
		1, 2, 3:
			_coin(c, ctr, s * (0.78 + float(tier) * 0.09), colr, tier)
			if tier == 3:
				c.draw_circle(ctr + Vector2(-s * 0.72, s * 0.62),
					s * 0.30, Color(1.0, 0.78, 0.25))
				c.draw_circle(ctr + Vector2(s * 0.74, s * 0.66),
					s * 0.26, Color(0.92, 0.62, 0.18))
		4, 5:
			c.draw_circle(ctr, s * 1.02, Color(colr, 0.22))
			_gem(c, ctr, s * 0.94, colr)
		6: # golden crown with gem points
			c.draw_circle(ctr, s * 1.05, Color(1.0, 0.78, 0.25, 0.20))
			var band := PackedVector2Array([
				ctr + Vector2(-s * 0.92, s * 0.55),
				ctr + Vector2(-s * 0.98, -s * 0.45),
				ctr + Vector2(-s * 0.48, s * 0.05),
				ctr + Vector2(0, -s * 0.72),
				ctr + Vector2(s * 0.48, s * 0.05),
				ctr + Vector2(s * 0.98, -s * 0.45),
				ctr + Vector2(s * 0.92, s * 0.55)])
			c.draw_polygon(band, PackedColorArray([colr]))
			rrect(c, Rect2(ctr + Vector2(-s * 0.94, s * 0.42),
				Vector2(s * 1.88, s * 0.34)), int(s * 0.14),
				colr.darkened(0.18))
			var tips: Array = [Vector2(-0.98, -0.52), Vector2(0, -0.80),
				Vector2(0.98, -0.52)]
			var gem_cols: Array[Color] = [Color(0.92, 0.22, 0.32),
				Color(0.20, 0.85, 0.50), Color(0.35, 0.55, 1.0)]
			for i in 3:
				var tp: Vector2 = tips[i]
				c.draw_circle(ctr + tp * s, s * 0.17, gem_cols[i])
				c.draw_circle(ctr + tp * s + Vector2(-s * 0.05, -s * 0.05),
					s * 0.06, Color(1, 1, 1, 0.9))
			for i in 3:
				var gx: float = (float(i) - 1.0) * s * 0.52
				c.draw_circle(ctr + Vector2(gx, s * 0.59), s * 0.13,
					gem_cols[i])
		_: # Moon Chalice: silver cup, crescent and star
			var glow: float = 0.20 + sin(time_alive * 3.0) * 0.07
			c.draw_circle(ctr, s * 1.12, Color(0.72, 0.80, 1.0, glow))
			var cup := PackedVector2Array()
			for i in 21:
				var f: float = float(i) / 20.0
				var a: float = PI * f
				cup.append(ctr + Vector2(cos(a) * s * 0.82,
					-s * 0.62 + sin(a) * s * 0.78))
			c.draw_polygon(cup, PackedColorArray([colr]))
			_ellipse(c, ctr + Vector2(0, -s * 0.62), s * 0.82, s * 0.20,
				colr.lightened(0.30))
			_ellipse(c, ctr + Vector2(0, -s * 0.62), s * 0.64, s * 0.13,
				Color(0.35, 0.45, 0.85))
			c.draw_line(ctr + Vector2(-s * 0.82, -s * 0.50),
				ctr + Vector2(-s * 1.02, -s * 0.05),
				colr.darkened(0.15), s * 0.13, true)
			c.draw_line(ctr + Vector2(s * 0.82, -s * 0.50),
				ctr + Vector2(s * 1.02, -s * 0.05),
				colr.darkened(0.15), s * 0.13, true)
			c.draw_line(ctr + Vector2(0, s * 0.14),
				ctr + Vector2(0, s * 0.62), colr.darkened(0.20),
				s * 0.20, true)
			_ellipse(c, ctr + Vector2(0, s * 0.72), s * 0.52, s * 0.16,
				colr.darkened(0.10))
			c.draw_circle(ctr + Vector2(-s * 0.10, -s * 0.22),
				s * 0.30, Color(1.0, 0.90, 0.55))
			c.draw_circle(ctr + Vector2(s * 0.08, -s * 0.32),
				s * 0.26, colr)
			c.draw_polygon(star_points(ctr + Vector2(s * 0.40, -s * 0.52),
				s * 0.26, s * 0.11),
				PackedColorArray([Color(1, 1, 1, 0.95)]))

# The dragon curled on his coins. alert 0 = fast asleep (closed
# eye, Zzz), 1 = wide awake (open eye, smoke, raised head).
func _draw_dragon(c: Control, ctr: Vector2, s: float,
		alert: float) -> void:
	var breathe: float = sin(time_alive * 1.6) * 0.03
	var lift: float = alert * s * 0.34
	# coin pile he sleeps on
	for i in 9:
		var px: float = (float(i) - 4.0) * s * 0.30
		var py: float = s * (0.62 - absf(float(i) - 4.0) * 0.045)
		c.draw_circle(ctr + Vector2(px, py), s * 0.20,
			Color(1.0, 0.78, 0.25) if i % 2 == 0
			else Color(0.92, 0.62, 0.18))
		c.draw_arc(ctr + Vector2(px, py), s * 0.13, 0, TAU, 20,
			Color(0.72, 0.46, 0.12), s * 0.035, true)
	_gem(c, ctr + Vector2(-s * 1.05, s * 0.52), s * 0.24,
		Color(0.92, 0.22, 0.32))
	_gem(c, ctr + Vector2(s * 1.08, s * 0.55), s * 0.22,
		Color(0.20, 0.85, 0.50))
	# tail curling round the pile, spade tip
	var tail_prev: Vector2 = ctr + Vector2(-s * 0.85, s * 0.30)
	for i in range(1, 9):
		var f: float = float(i) / 8.0
		var tp: Vector2 = ctr + Vector2(
			-s * 0.85 - sin(f * PI) * s * 0.55,
			s * 0.30 + f * s * 0.42)
		c.draw_line(tail_prev, tp, Color(0.16, 0.52, 0.38),
			s * (0.30 - f * 0.16), true)
		tail_prev = tp
	var spade := PackedVector2Array([
		tail_prev + Vector2(-s * 0.05, s * 0.16),
		tail_prev + Vector2(-s * 0.30, -s * 0.14),
		tail_prev + Vector2(s * 0.16, -s * 0.10)])
	c.draw_polygon(spade, PackedColorArray([Color(0.92, 0.45, 0.30)]))
	# folded wing behind the body
	var wing := PackedVector2Array([
		ctr + Vector2(-s * 0.30, -s * 0.28),
		ctr + Vector2(-s * 1.05, -s * (0.95 + alert * 0.35)),
		ctr + Vector2(-s * 0.72, -s * 0.30),
		ctr + Vector2(-s * 0.95, s * 0.05),
		ctr + Vector2(-s * 0.35, s * 0.18)])
	c.draw_polygon(wing, PackedColorArray([Color(0.85, 0.42, 0.28)]))
	c.draw_line(ctr + Vector2(-s * 0.30, -s * 0.28),
		ctr + Vector2(-s * 1.05, -s * (0.95 + alert * 0.35)),
		Color(0.13, 0.44, 0.32), s * 0.10, true)
	# body: a breathing mound with belly scales
	_ellipse(c, ctr + Vector2(-s * 0.12, s * 0.10),
		s * (1.02 + breathe), s * (0.62 - breathe),
		Color(0.18, 0.58, 0.42))
	_ellipse(c, ctr + Vector2(s * 0.02, s * 0.34),
		s * 0.78, s * 0.38, Color(0.96, 0.88, 0.66))
	for i in 4:
		var sx: float = (float(i) - 1.5) * s * 0.36
		c.draw_arc(ctr + Vector2(sx, s * 0.30), s * 0.20,
			PI * 0.15, PI * 0.85, 14, Color(0.80, 0.68, 0.45),
			s * 0.045, true)
	# back spikes
	for i in 5:
		var f2: float = float(i) / 4.0
		var bx: float = lerpf(-s * 0.95, s * 0.45, f2)
		var by: float = -s * (0.28 + sin(f2 * PI) * 0.30)
		var spike := PackedVector2Array([
			ctr + Vector2(bx - s * 0.11, by + s * 0.10),
			ctr + Vector2(bx, by - s * 0.20),
			ctr + Vector2(bx + s * 0.11, by + s * 0.10)])
		c.draw_polygon(spike, PackedColorArray([Color(0.96, 0.88, 0.66)]))
	# front leg draped over the coins, claws out
	c.draw_line(ctr + Vector2(s * 0.55, s * 0.30),
		ctr + Vector2(s * 0.92, s * 0.58), Color(0.16, 0.52, 0.38),
		s * 0.26, true)
	for i in 3:
		var ca: float = -0.5 + float(i) * 0.5
		c.draw_line(ctr + Vector2(s * 0.92, s * 0.58),
			ctr + Vector2(s * 0.92 + cos(ca) * s * 0.22,
				s * 0.58 + sin(ca) * s * 0.22 + s * 0.08),
			Color(0.97, 0.93, 0.82), s * 0.07, true)
	# neck and head, rising as he wakes
	var head: Vector2 = ctr + Vector2(s * 0.88, -s * 0.30 - lift)
	c.draw_line(ctr + Vector2(s * 0.45, s * 0.05), head,
		Color(0.18, 0.58, 0.42), s * 0.52, true)
	# horns swept back
	for side in [-1.0, 1.0]:
		var horn := PackedVector2Array([
			head + Vector2(-s * 0.10, -s * 0.34 + side * s * 0.10),
			head + Vector2(-s * 0.62, -s * 0.62 + side * s * 0.16),
			head + Vector2(-s * 0.30, -s * 0.16 + side * s * 0.12)])
		c.draw_polygon(horn, PackedColorArray([Color(0.97, 0.93, 0.82)]))
	# ear frill
	var frill := PackedVector2Array([
		head + Vector2(-s * 0.28, -s * 0.10),
		head + Vector2(-s * 0.62, s * 0.18),
		head + Vector2(-s * 0.24, s * 0.30)])
	c.draw_polygon(frill, PackedColorArray([Color(0.85, 0.42, 0.28)]))
	_ellipse(c, head, s * 0.52, s * 0.44, Color(0.20, 0.62, 0.45))
	# snout with nostril; smoke curls out as he stirs
	_ellipse(c, head + Vector2(s * 0.42, s * 0.12), s * 0.34, s * 0.24,
		Color(0.24, 0.68, 0.49))
	c.draw_circle(head + Vector2(s * 0.62, s * 0.04), s * 0.055,
		Color(0.08, 0.30, 0.22))
	if alert > 0.45:
		for i in 3:
			var f3: float = fmod(time_alive * 0.7 + float(i) * 0.33, 1.0)
			var sp: Vector2 = head + Vector2(
				s * 0.72 + f3 * s * 0.55,
				s * 0.02 - f3 * s * 0.55 + sin(f3 * 9.0) * s * 0.06)
			c.draw_circle(sp, s * (0.07 + f3 * 0.13),
				Color(0.85, 0.85, 0.90, (1.0 - f3) * 0.55 * alert))
	# teeth under the jaw line
	for i in 3:
		var tx: float = s * (0.28 + float(i) * 0.20)
		var tooth := PackedVector2Array([
			head + Vector2(tx, s * 0.30),
			head + Vector2(tx + s * 0.07, s * 0.46),
			head + Vector2(tx + s * 0.14, s * 0.30)])
		c.draw_polygon(tooth, PackedColorArray([Color(0.99, 0.97, 0.90)]))
	# the eye: closed curve asleep, open gold eye awake
	var eye: Vector2 = head + Vector2(s * 0.14, -s * 0.12)
	if alert < 0.55:
		c.draw_arc(eye, s * 0.15, PI * 0.12, PI * 0.88, 14,
			Color(0.07, 0.26, 0.19), s * 0.06, true)
	else:
		c.draw_circle(eye, s * 0.16, Color(1.0, 0.80, 0.25))
		_ellipse(c, eye, s * 0.055, s * 0.13, Color(0.10, 0.08, 0.05))
		c.draw_circle(eye + Vector2(s * 0.05, -s * 0.06), s * 0.04,
			Color(1, 1, 1))
	# brow ridge, angrier as he wakes
	c.draw_line(eye + Vector2(-s * 0.20, -s * 0.20 - alert * s * 0.02),
		eye + Vector2(s * 0.20, -s * 0.20 + alert * s * 0.12),
		Color(0.13, 0.44, 0.32), s * 0.09, true)
	# Zzz drifting up while he sleeps soundly
	if alert < 0.45:
		for i in 3:
			var f4: float = fmod(time_alive * 0.45 + float(i) * 0.34, 1.0)
			var zp: Vector2 = head + Vector2(
				s * 0.30 + f4 * s * 0.55, -s * 0.55 - f4 * s * 0.70)
			dtext(c, "Z", zp, int(s * (0.30 + f4 * 0.30)),
				Color(0.75, 0.85, 1.0, (1.0 - f4) * 0.9))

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
	# cave card: dragon, wake meter, hoard goal, coin sack
	rrect(c, Rect2(28, 96, base_w() - 56, 180), 26, panel_col(),
		Color(1, 1, 1, 0.22), 2)
	# stalactites along the card top
	for i in 7:
		var sx: float = 70.0 + float(i) * 96.0
		var sl: float = 26.0 + float(i % 3) * 12.0
		var stal := PackedVector2Array([Vector2(sx - 15, 98),
			Vector2(sx + 15, 98), Vector2(sx, 98 + sl)])
		c.draw_polygon(stal, PackedColorArray([Color(0.30, 0.20, 0.38)]))
	var alert: float = clampf(wake / 100.0, 0.0, 1.0)
	if wake_anim > 0.0:
		alert = 1.0
	_draw_dragon(c, Vector2(158, 200), 56.0, alert)
	# wake meter
	dtext(c, "Wake meter", Vector2(base_w() / 2 + 18, 128), 26, ink())
	var meter := Rect2(288, 146, base_w() - 288 - 252, 24)
	rrect(c, meter, 12, Color(0, 0, 0, 0.50))
	if wake > 0.5:
		var mcol: Color = Color(0.35, 0.85, 0.55)
		if wake > 72.0:
			mcol = Color(0.95, 0.35, 0.30)
		elif wake > 45.0:
			mcol = Color(1.0, 0.72, 0.30)
		var pulse: float = 1.0
		if wake > 72.0:
			pulse = 0.82 + sin(time_alive * 9.0) * 0.18
		rrect(c, Rect2(meter.position,
			Vector2(meter.size.x * wake / 100.0, meter.size.y)), 12,
			Color(mcol, pulse))
	rrect(c, Rect2(meter.get_center() - Vector2(55, 11), Vector2(110, 22)), 11, Color(0, 0, 0, 0.55))
	dtext(c, "%d%%" % int(wake), meter.get_center() + Vector2(0, 1), 22,
		Color(1, 1, 1))
	# hoard value progress
	var value: int = hoard_value()
	dtext(c, "Hoard %d/%d" % [value, hoard_goal],
		Vector2(base_w() / 2 + 18, 196), 24, accent())
	var gfrac := clampf(float(value) / float(hoard_goal), 0.0, 1.0)
	var gbar := Rect2(288, 214, base_w() - 288 - 252, 20)
	rrect(c, gbar, 10, Color(0, 0, 0, 0.50))
	if gfrac > 0.0:
		rrect(c, Rect2(gbar.position,
			Vector2(gbar.size.x * gfrac, gbar.size.y)), 10, accent())
	var state_line: String = "Fast asleep"
	if wake_anim > 0.0:
		state_line = "HE IS AWAKE!"
	elif wake > 72.0:
		state_line = "About to wake!"
	elif wake > 45.0:
		state_line = "Stirring..."
	elif wake > 18.0:
		state_line = "Dozing lightly"
	dtext(c, state_line, Vector2(base_w() / 2 + 18, 256), 22,
		Color(1.0, 0.62, 0.50) if wake > 72.0 else accent2())
	# coin sack button with next-treasure preview
	dtext(c, "Sack %d" % crate, Vector2(base_w() - 130, 122), 29,
		Color(1, 0.6, 0.55) if crate <= 8 else ink())
	var sack_col := Color(0.55, 0.36, 0.20) if crate > 0 \
		else Color(0.35, 0.36, 0.40)
	rrect(c, crate_rect, 24, sack_col, Color(1, 1, 1, 0.55), 3)
	_draw_item(c, crate_rect.position + Vector2(38, 34), next_tier, 24.0)
	dtext(c, "Drop coin", crate_rect.get_center() + Vector2(30, 0), 25,
		Color(1, 1, 1) if crate > 0 else Color(1, 1, 1, 0.55))
	# the hoard board: stone cave tiles over a gold bed
	rrect(c, Rect2(origin - Vector2(14, 14),
		Vector2(cell * COLS + 28, cell * ROWS + 28)), 28,
		Color(0.16, 0.10, 0.22, 0.97), Color(1.0, 0.77, 0.24, 0.50), 3)
	for y in ROWS:
		for x in COLS:
			var p := Vector2i(x, y)
			var ctr := _center(p)
			var tile_rect := Rect2(origin + Vector2(x * cell + 5, y * cell + 5),
				Vector2(cell - 10, cell - 10))
			rrect(c, tile_rect, 20,
				Color(0.26, 0.18, 0.34) if (x + y) % 2 == 0
				else Color(0.22, 0.15, 0.29))
			# scattered coins glinting in the tile bed
			for k in 3:
				var gx: float = tile_rect.position.x + 18.0 \
					+ fmod(float(x * 37 + y * 17 + k * 29), cell - 36.0)
				var gy: float = tile_rect.position.y + tile_rect.size.y \
					- 14.0 - fmod(float(x * 13 + y * 41 + k * 19), 22.0)
				c.draw_circle(Vector2(gx, gy), 5.0,
					Color(1.0, 0.78, 0.25, 0.35))
			var kind: int = grid[y][x]
			if kind == EMPTY:
				c.draw_arc(ctr, cell * 0.15, 0, TAU, 28,
					Color(1, 1, 1, 0.16), 3.0, true)
			else:
				if selected == p:
					var pulse2 := 1.0 + sin(time_alive * 7.0) * 0.03
					rrect(c, Rect2(ctr - Vector2(cell, cell) * 0.49 * pulse2,
						Vector2(cell, cell) * 0.98 * pulse2), 20,
						Color(1, 0.85, 0.35, 0.32), Color(1, 0.85, 0.35), 4)
				elif selected.x >= 0 \
						and int(grid[selected.y][selected.x]) == kind \
						and kind < TOP_TIER:
					var glow := 0.55 + sin(time_alive * 6.0) * 0.30
					rrect(c, tile_rect, 20, Color(0.50, 1.0, 0.85, 0.14),
						Color(0.50, 1.0, 0.85, glow), 4)
				var pop := float(anim.get("%d,%d" % [x, y], 1.0))
				var scale := 0.55 + 0.45 * pop \
					+ (0.14 * sin(pop * PI) if pop < 1.0 else 0.0)
				var draw_ctr := ctr - Vector2(0, cell * 0.10)
				if dragging and selected == p:
					draw_ctr = drag_pos - Vector2(0, cell * 0.10)
				_draw_item(c, draw_ctr, kind, cell * 0.36 * scale)
				dtext(c, "%s %d" % [tier_short[kind],
					int(tier_value[kind])],
					ctr + Vector2(0, cell * 0.37), 20,
					Color(1, 0.92, 0.78))
	# tier ladder under the board
	var below := origin.y + cell * ROWS
	var ladder_y := below + 158.0
	for tier in range(1, TOP_TIER + 1):
		var lx := base_w() / 2.0 + (float(tier) - 4.0) * 96.0
		_draw_item(c, Vector2(lx, ladder_y), tier, 30.0)
		dtext(c, tier_short[tier], Vector2(lx, ladder_y + 50.0), 20,
			Color(1, 0.92, 0.78))
		if tier < TOP_TIER:
			dtext(c, "›", Vector2(lx + 48.0, ladder_y), 30,
				Color(1, 1, 1, 0.55))
	var line: String = msg if msg_t > 0.0 \
		else "Full board wakes the dragon"
	if msg_t <= 0.0 and crate <= 8:
		line = "Sack nearly empty - merge!"
	dtext(c, line, Vector2(base_w() / 2, below + 262.0), 27,
		Color(1, 1, 1, 0.92), false)
	c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

func selftest_step(i: int) -> void:
	if i % 16 != 0 or busy > 0.0 or ended:
		return
	_layout()
	# bot: merge the highest pair first (which also soothes the
	# dragon and frees space), otherwise drop a coin — but stop
	# dropping when the board is crowded so he stays asleep
	var best_a := Vector2i(-1, -1)
	var best_b := Vector2i(-1, -1)
	for tier in range(TOP_TIER - 1, 0, -1):
		var spots: Array = []
		for y in ROWS:
			for x in COLS:
				if int(grid[y][x]) == tier:
					spots.append(Vector2i(x, y))
		if spots.size() >= 2:
			best_a = spots[0]
			best_b = spots[1]
			break
	if best_a.x >= 0:
		selected = Vector2i(-1, -1)
		press(_scene_off() + (_center(best_a)))
		press(_scene_off() + (_center(best_b)))
		return
	if crate > 0 and _filled() < 19 and not _empty_cells().is_empty():
		press(_scene_off() + (crate_rect.get_center()))

# Menu motif (extracted verbatim from core draw_menu_art, "dragonhoard" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	center.y += 26
	# cave panel: the dragon asleep on his coin pile,
	# treasure merged up around him, Zzz drifting
	var dhm_panel := Rect2(center + Vector2(-196, -152),
		Vector2(392, 304))
	rrect(c, dhm_panel, 30, Color(0.13, 0.07, 0.19))
	# stalactites along the cave roof
	for dhm_stal in 6:
		var dhm_sx: float = -160.0 + float(dhm_stal) * 64.0
		var dhm_sl: float = 34.0 + float(dhm_stal % 3) * 16.0
		c.draw_polygon(PackedVector2Array([
			center + Vector2(dhm_sx - 17, -152),
			center + Vector2(dhm_sx + 17, -152),
			center + Vector2(dhm_sx, -152 + dhm_sl)]),
			PackedColorArray([Color(0.30, 0.20, 0.40)]))
	# scattered hoard glints on the cave floor
	for dhm_glint in 14:
		var dhm_gx: float = -176.0 \
			+ fmod(float(dhm_glint) * 61.0, 352.0)
		var dhm_gy: float = 96.0 \
			+ fmod(float(dhm_glint) * 37.0, 44.0)
		c.draw_circle(center + Vector2(dhm_gx, dhm_gy), 6.0,
			Color(1.0, 0.78, 0.25, 0.55))
	# the great coin pile
	for dhm_coin in 11:
		var dhm_cx: float = (float(dhm_coin) - 5.0) * 34.0
		var dhm_cy: float = 118.0 \
			- (5.0 - absf(float(dhm_coin) - 5.0)) * 7.0
		c.draw_circle(center + Vector2(dhm_cx, dhm_cy), 21.0,
			Color(1.0, 0.78, 0.25) if dhm_coin % 2 == 0
			else Color(0.92, 0.62, 0.18))
		c.draw_arc(center + Vector2(dhm_cx, dhm_cy), 13.0,
			0, TAU, 22, Color(0.72, 0.46, 0.12), 3.5, true)
	# tail curling round the pile, spade tip
	var dhm_tail_prev: Vector2 = center + Vector2(-118, 62)
	for dhm_tail in range(1, 9):
		var dhm_tf: float = float(dhm_tail) / 8.0
		var dhm_tp: Vector2 = center + Vector2(
			-118.0 - sin(dhm_tf * PI) * 52.0,
			62.0 + dhm_tf * 52.0)
		c.draw_line(dhm_tail_prev, dhm_tp,
			Color(0.16, 0.52, 0.38), 26.0 - dhm_tf * 13.0, true)
		dhm_tail_prev = dhm_tp
	c.draw_polygon(PackedVector2Array([
		dhm_tail_prev + Vector2(-4, 14),
		dhm_tail_prev + Vector2(-26, -12),
		dhm_tail_prev + Vector2(14, -8)]),
		PackedColorArray([Color(0.92, 0.45, 0.30)]))
	# folded wing behind the body
	c.draw_polygon(PackedVector2Array([
		center + Vector2(-38, -34),
		center + Vector2(-138, -104),
		center + Vector2(-92, -36),
		center + Vector2(-122, 4),
		center + Vector2(-44, 20)]),
		PackedColorArray([Color(0.85, 0.42, 0.28)]))
	c.draw_line(center + Vector2(-38, -34),
		center + Vector2(-138, -104),
		Color(0.13, 0.44, 0.32), 9.0, true)
	# breathing body mound with belly scales
	var dhm_breathe: float = sin(time_alive * 1.6) * 3.0
	var dhm_body := PackedVector2Array()
	for dhm_be in 30:
		var dhm_ba: float = float(dhm_be) / 30.0 * TAU
		dhm_body.append(center + Vector2(-16, 34) + Vector2(
			cos(dhm_ba) * (104.0 + dhm_breathe),
			sin(dhm_ba) * (62.0 - dhm_breathe)))
	c.draw_polygon(dhm_body,
		PackedColorArray([Color(0.18, 0.58, 0.42)]))
	var dhm_belly := PackedVector2Array()
	for dhm_ve in 30:
		var dhm_va: float = float(dhm_ve) / 30.0 * TAU
		dhm_belly.append(center + Vector2(-2, 58) + Vector2(
			cos(dhm_va) * 78.0, sin(dhm_va) * 38.0))
	c.draw_polygon(dhm_belly,
		PackedColorArray([Color(0.96, 0.88, 0.66)]))
	for dhm_scale in 4:
		var dhm_scx: float = (float(dhm_scale) - 1.5) * 36.0
		c.draw_arc(center + Vector2(dhm_scx, 54), 20.0,
			PI * 0.15, PI * 0.85, 14,
			Color(0.80, 0.68, 0.45), 4.5, true)
	# back spikes
	for dhm_spike in 5:
		var dhm_sf: float = float(dhm_spike) / 4.0
		var dhm_bx: float = lerpf(-98.0, 44.0, dhm_sf)
		var dhm_by: float = -6.0 - sin(dhm_sf * PI) * 30.0
		c.draw_polygon(PackedVector2Array([
			center + Vector2(dhm_bx - 11, dhm_by + 10),
			center + Vector2(dhm_bx, dhm_by - 20),
			center + Vector2(dhm_bx + 11, dhm_by + 10)]),
			PackedColorArray([Color(0.96, 0.88, 0.66)]))
	# front leg draped over the coins, claws out
	c.draw_line(center + Vector2(52, 56),
		center + Vector2(92, 84), Color(0.16, 0.52, 0.38),
		25.0, true)
	for dhm_claw in 3:
		var dhm_ca: float = -0.5 + float(dhm_claw) * 0.5
		c.draw_line(center + Vector2(92, 84),
			center + Vector2(92.0 + cos(dhm_ca) * 22.0,
				92.0 + sin(dhm_ca) * 22.0),
			Color(0.97, 0.93, 0.82), 7.0, true)
	# neck and sleeping head
	var dhm_head: Vector2 = center + Vector2(96, -28)
	c.draw_line(center + Vector2(42, 28), dhm_head,
		Color(0.18, 0.58, 0.42), 50.0, true)
	for dhm_side in [-1.0, 1.0]:
		c.draw_polygon(PackedVector2Array([
			dhm_head + Vector2(-10, -32 + dhm_side * 10),
			dhm_head + Vector2(-60, -60 + dhm_side * 16),
			dhm_head + Vector2(-29, -15 + dhm_side * 12)]),
			PackedColorArray([Color(0.97, 0.93, 0.82)]))
	c.draw_polygon(PackedVector2Array([
		dhm_head + Vector2(-27, -10),
		dhm_head + Vector2(-60, 18),
		dhm_head + Vector2(-23, 29)]),
		PackedColorArray([Color(0.85, 0.42, 0.28)]))
	var dhm_skull := PackedVector2Array()
	for dhm_he in 30:
		var dhm_ha: float = float(dhm_he) / 30.0 * TAU
		dhm_skull.append(dhm_head + Vector2(
			cos(dhm_ha) * 50.0, sin(dhm_ha) * 43.0))
	c.draw_polygon(dhm_skull,
		PackedColorArray([Color(0.20, 0.62, 0.45)]))
	var dhm_snout := PackedVector2Array()
	for dhm_se in 26:
		var dhm_sa: float = float(dhm_se) / 26.0 * TAU
		dhm_snout.append(dhm_head + Vector2(41, 12) + Vector2(
			cos(dhm_sa) * 33.0, sin(dhm_sa) * 23.0))
	c.draw_polygon(dhm_snout,
		PackedColorArray([Color(0.24, 0.68, 0.49)]))
	c.draw_circle(dhm_head + Vector2(60, 4), 5.5,
		Color(0.08, 0.30, 0.22))
	for dhm_tooth in 3:
		var dhm_tx: float = 27.0 + float(dhm_tooth) * 19.0
		c.draw_polygon(PackedVector2Array([
			dhm_head + Vector2(dhm_tx, 29),
			dhm_head + Vector2(dhm_tx + 7, 44),
			dhm_head + Vector2(dhm_tx + 14, 29)]),
			PackedColorArray([Color(0.99, 0.97, 0.90)]))
	# closed sleeping eye and calm brow
	c.draw_arc(dhm_head + Vector2(14, -12), 15.0,
		PI * 0.12, PI * 0.88, 14, Color(0.07, 0.26, 0.19), 6.0, true)
	c.draw_line(dhm_head + Vector2(-6, -32),
		dhm_head + Vector2(34, -32),
		Color(0.13, 0.44, 0.32), 9.0, true)
	# Zzz drifting up from the snout
	for dhm_z in 3:
		var dhm_zf: float = fmod(time_alive * 0.45
			+ float(dhm_z) * 0.34, 1.0)
		var dhm_zp: Vector2 = dhm_head + Vector2(
			34.0 + dhm_zf * 46.0, -52.0 - dhm_zf * 62.0)
		dtext(c, "Z", dhm_zp, int(26.0 + dhm_zf * 26.0),
			Color(0.75, 0.85, 1.0, (1.0 - dhm_zf) * 0.9))
	# merged-up treasure flanking the pile: ruby, crown
	var dhm_ruby: Vector2 = center + Vector2(-158, 96)
	c.draw_circle(dhm_ruby, 30.0, Color(0.92, 0.22, 0.32, 0.25))
	c.draw_polygon(PackedVector2Array([
		dhm_ruby + Vector2(-15, -20), dhm_ruby + Vector2(15, -20),
		dhm_ruby + Vector2(26, -5), dhm_ruby + Vector2(-26, -5)]),
		PackedColorArray([Color(0.96, 0.38, 0.46)]))
	c.draw_polygon(PackedVector2Array([
		dhm_ruby + Vector2(-26, -5), dhm_ruby + Vector2(26, -5),
		dhm_ruby + Vector2(0, 27)]),
		PackedColorArray([Color(0.84, 0.18, 0.28)]))
	var dhm_crown: Vector2 = center + Vector2(152, 100)
	c.draw_circle(dhm_crown, 32.0, Color(1.0, 0.78, 0.25, 0.22))
	c.draw_polygon(PackedVector2Array([
		dhm_crown + Vector2(-28, 16), dhm_crown + Vector2(-30, -14),
		dhm_crown + Vector2(-14, 2), dhm_crown + Vector2(0, -22),
		dhm_crown + Vector2(14, 2), dhm_crown + Vector2(30, -14),
		dhm_crown + Vector2(28, 16)]),
		PackedColorArray([accent()]))
	rrect(c, Rect2(dhm_crown + Vector2(-29, 12),
		Vector2(58, 11)), 5, accent().darkened(0.18))
	c.draw_circle(dhm_crown + Vector2(0, -26), 6.0,
		Color(0.20, 0.85, 0.50))
	c.draw_circle(dhm_crown + Vector2(-30, -18), 5.0,
		Color(0.92, 0.22, 0.32))
	c.draw_circle(dhm_crown + Vector2(30, -18), 5.0,
		Color(0.35, 0.55, 1.0))
	rrect(c, dhm_panel, 30, Color(0, 0, 0, 0),
		Color(0.42, 0.26, 0.52), 8)
