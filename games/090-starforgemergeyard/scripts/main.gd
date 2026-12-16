# Starforge Merge Yard — merge scrap into ship parts on a space-forge
# yard. Drag (or tap-tap) two parts of the same tier together to build
# the next tier up: scrap, plate, gear, engine, hull. Merge two hulls
# and the finished ship launches, freeing its cells. Every move brings
# fresh scrap deliveries, and meteors are telegraphed a move ahead
# before they slam in and block a cell with rock for several moves.
# Launch the goal ships before the yard jams solid.
extends "res://scripts/core.gd"

const COLS := 5
const ROWS := 5
const EMPTY := 0
const ROCK := 9
const TOP_TIER := 5        # merging two tier-5 hulls launches a ship

var grid: Array = []       # grid[y][x] = tier 1..5, EMPTY, or ROCK
var rock_turns: Array = [] # moves until a meteor rock crumbles
var cell: float = 118.0
var origin := Vector2.ZERO
var selected := Vector2i(-1, -1)
var drag_pos := Vector2.ZERO
var drag_start := Vector2.ZERO
var dragging: bool = false
var moves: int = 0
var launched: int = 0
var launch_goal: int = 2
var meteor_in: int = 6     # moves until the next meteor is telegraphed
var warn_pos := Vector2i(-1, -1)  # telegraphed strike cell
var busy: float = 0.0
var ended: bool = false
var anim: Dictionary = {}  # "x,y" -> pop timer
var rockets: Array = []    # {pos: Vector2, t: float} launching ships
var msg: String = ""
var msg_t: float = 0.0
var tier_names := ["", "Scrap", "Plate", "Gear", "Engine", "Hull"]
var tier_cols: Array[Color] = [Color(0, 0, 0, 0),
	Color(0.62, 0.66, 0.74), Color(0.94, 0.58, 0.28), Color(0.30, 0.85, 0.80),
	Color(1.0, 0.62, 0.20), Color(0.72, 0.50, 0.98)]

func game_config() -> Dictionary:
	return {
		"title": "Starforge Merge Yard",
		"subtitle": "Merge scrap. Launch ships.",
		"howto": "Drag a part onto another part of the same tier — or tap one, then tap its partner — to merge them into the next tier up: scrap becomes plate, plate becomes gear, then engine, then hull. Merge two hulls and the finished ship launches in a blaze of glory, freeing its cells.\n\nEvery move brings fresh scrap deliveries to the yard, so space is always tight. Drag a part onto an empty cell to rearrange, or onto a different tier to swap places — but every move still brings more scrap.\n\nWatch the sky: a red target marks where a meteor will strike next move. Move anything precious out of the way — the rock that slams in blocks its cell for several moves before crumbling into scrap. Launch the goal number of ships before the yard jams with no merges left!",
		"hint": "Merge two of a kind to build up",
		"motif": "starforge",
		"has_levels": true,
		"bg_top": Color(0.05, 0.07, 0.22), "bg_bot": Color(0.16, 0.10, 0.34),
		"accent": Color(1.0, 0.70, 0.28), "accent2": Color(0.45, 0.90, 1.0),
		"panel": Color(0.10, 0.12, 0.32, 0.94),
	}

func _layout() -> void:
	cell = minf((720.0 - 128.0) / COLS, 152.0)
	origin = Vector2((720.0 - cell * COLS) / 2.0, 292.0)

func reset_game() -> void:
	_layout()
	grid.clear()
	rock_turns.clear()
	for y in ROWS:
		var row: Array = []
		var rrow: Array = []
		for x in COLS:
			row.append(EMPTY)
			rrow.append(0)
		grid.append(row)
		rock_turns.append(rrow)
	selected = Vector2i(-1, -1)
	dragging = false
	moves = 0
	launched = 0
	launch_goal = mini(1 + level, 6)
	meteor_in = _meteor_interval()
	warn_pos = Vector2i(-1, -1)
	busy = 0.0
	ended = false
	anim.clear()
	rockets.clear()
	msg = ""
	msg_t = 0.0
	# opening yard: a working spread of scrap with merges ready
	var opening: Array = [1, 1, 1, 1, 1, 1, 2, 2, 2, 3, 3]
	if level >= 2:
		opening.append(2)
	if level >= 3:
		opening.append(3)
	if level >= 4:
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

func _meteor_interval() -> int:
	return maxi(4, 8 - level)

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

func _empty_cells() -> Array:
	var out: Array = []
	for y in ROWS:
		for x in COLS:
			if int(grid[y][x]) == EMPTY:
				out.append(Vector2i(x, y))
	return out

func _has_merge() -> bool:
	var counts := {}
	for y in ROWS:
		for x in COLS:
			var t: int = grid[y][x]
			if t >= 1 and t <= TOP_TIER:
				counts[t] = int(counts.get(t, 0)) + 1
				if int(counts[t]) >= 2:
					return true
	return false

func press(pos: Vector2) -> void:
	pos -= _scene_off()  # Patch Pass 4 viewport
	if busy > 0.0:
		return
	_layout()
	var cpos := _cell_at(pos)
	if cpos.x < 0:
		return
	var kind: int = grid[cpos.y][cpos.x]
	if selected.x >= 0 and cpos != selected:
		_drop_on(selected, cpos)
		return
	if kind == EMPTY:
		selected = Vector2i(-1, -1)
		return
	if kind == ROCK:
		sfx("fail", 1.1)
		popup(_center(cpos), "Meteor rock!", Color(1.0, 0.70, 0.50))
		_say("Rock crumbles in %d moves" % int(rock_turns[cpos.y][cpos.x]))
		buzz(18)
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
		return # a tap: keep the part selected for tap-tap merging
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
	if a == EMPTY or a == ROCK:
		return
	if b == ROCK:
		sfx("fail", 1.15)
		_say("Meteor rock blocks that cell")
		buzz(16)
		return
	if b == EMPTY:
		grid[to.y][to.x] = a
		grid[from.y][from.x] = EMPTY
		anim["%d,%d" % [to.x, to.y]] = 0.0
		sfx("tap", 1.0)
		_after_move(1)
		return
	if a == b:
		grid[from.y][from.x] = EMPTY
		busy = 0.16
		if a >= TOP_TIER:
			# two hulls: the finished ship launches, freeing both cells
			grid[to.y][to.x] = EMPTY
			launched += 1
			rockets.append({"pos": _center(to), "t": 0.0})
			burst(_center(to), Color(1.0, 0.80, 0.35), 30, 340.0)
			add_score(600, _center(to), accent2())
			popup(Vector2(720.0 / 2, origin.y + cell * ROWS + 48),
				"Ship launched! %d/%d" % [launched, launch_goal], accent2())
			sfx("success", 0.95)
			sfx("shoot", 0.8)
			buzz(45)
			do_shake(5.0)
			_say("Ship away! Yard space freed")
			_after_move(1)
		else:
			var result := a + 1
			grid[to.y][to.x] = result
			anim["%d,%d" % [to.x, to.y]] = 0.0
			burst(_center(to), tier_cols[result], 16, 250.0)
			add_score(30 * (1 << (result - 2)) if result >= 2 else 15,
				_center(to), Color(1, 0.88, 0.55))
			sfx("merge", 0.95 + 0.09 * float(result))
			if result >= TOP_TIER:
				popup(Vector2(720.0 / 2, origin.y + cell * ROWS + 48),
					"Hull built - one more to launch!", accent())
				_say("Merge two hulls to launch")
			else:
				_say("%s built" % tier_names[result])
			_after_move(2)
		return
	# different tiers swap places — handy, but the delivery still comes
	grid[to.y][to.x] = a
	grid[from.y][from.x] = b
	anim["%d,%d" % [to.x, to.y]] = 0.0
	anim["%d,%d" % [from.x, from.y]] = 0.0
	sfx("tap", 0.95)
	_say("Swapped - scrap delivered")
	_after_move(1)

# One player move has happened: fresh scrap is delivered, meteor
# rocks crumble a turn closer, and the sky takes its turn — either
# the telegraphed meteor strikes, or the countdown ticks down.
func _after_move(deliveries: int) -> void:
	moves += 1
	for i in deliveries:
		_deliver_scrap()
	# existing rocks crumble; one reaching zero leaves meteor scrap
	for y in ROWS:
		for x in COLS:
			if int(grid[y][x]) == ROCK:
				rock_turns[y][x] = int(rock_turns[y][x]) - 1
				if int(rock_turns[y][x]) <= 0:
					grid[y][x] = 1
					anim["%d,%d" % [x, y]] = 0.0
					burst(_center(Vector2i(x, y)), Color(0.75, 0.72, 0.68),
						14, 220.0)
					popup(_center(Vector2i(x, y)), "Rock crumbled!",
						Color(0.85, 0.88, 0.95))
					sfx("bounce", 0.85)
	if warn_pos.x >= 0:
		_strike_meteor()
	else:
		meteor_in -= 1
		if meteor_in <= 0:
			_telegraph_meteor()
	_check_end()

func _deliver_scrap() -> void:
	var empties := _empty_cells()
	# never drop a delivery straight into the telegraphed strike cell
	if warn_pos.x >= 0 and empties.size() > 1:
		empties.erase(warn_pos)
	if empties.is_empty():
		return
	var p: Vector2i = empties[rng.randi_range(0, empties.size() - 1)]
	var roll := rng.randf()
	var tier := 1
	if level >= 3 and roll < 0.06:
		tier = 3
	elif roll < 0.26:
		tier = 2
	grid[p.y][p.x] = tier
	anim["%d,%d" % [p.x, p.y]] = 0.0
	burst(_center(p), Color(0.80, 0.85, 0.95), 6, 150.0)

func _telegraph_meteor() -> void:
	var candidates: Array = []
	for y in ROWS:
		for x in COLS:
			if int(grid[y][x]) != ROCK:
				candidates.append(Vector2i(x, y))
	if candidates.is_empty():
		meteor_in = _meteor_interval()
		return
	warn_pos = candidates[rng.randi_range(0, candidates.size() - 1)]
	meteor_in = _meteor_interval()
	sfx("fail", 1.35)
	buzz(30)
	popup(Vector2(720.0 / 2, origin.y + cell * ROWS + 114),
		"Meteor incoming - clear the target!", Color(1.0, 0.62, 0.45))
	_say("Meteor strikes next move!")

func _strike_meteor() -> void:
	var p := warn_pos
	warn_pos = Vector2i(-1, -1)
	var victim: int = grid[p.y][p.x]
	grid[p.y][p.x] = ROCK
	rock_turns[p.y][p.x] = 4
	anim["%d,%d" % [p.x, p.y]] = 0.0
	burst(_center(p), Color(1.0, 0.62, 0.28), 30, 360.0)
	burst(_center(p), Color(0.55, 0.50, 0.48), 18, 260.0)
	sfx("hit", 0.8)
	buzz(70)
	do_shake(9.0)
	if victim >= 1 and victim <= TOP_TIER:
		popup(Vector2(720.0 / 2, origin.y + cell * ROWS + 114),
			"Meteor smashed a %s!" % tier_names[victim].to_lower(),
			Color(1.0, 0.62, 0.45))
	else:
		popup(Vector2(720.0 / 2, origin.y + cell * ROWS + 114),
			"Meteor rock blocks a cell!", Color(1.0, 0.75, 0.50))
	_say("Rock blocks the cell for 4 moves")

func _check_end() -> void:
	if state == ST_OVER or ended:
		return
	if launched >= launch_goal:
		ended = true
		add_score(maxi(0, 400 - moves * 4),
			Vector2(720.0 / 2, origin.y + cell * ROWS + 48), accent())
		game_over(true, "Fleet away! %d ships launched in %d moves."
			% [launched, moves])
	elif _empty_cells().is_empty() and not _has_merge():
		ended = true
		game_over(false, "The yard has jammed solid. You launched %d of %d ships - merge early and keep a lane clear for deliveries."
			% [launched, launch_goal])

func tick_game(delta: float) -> void:
	busy = maxf(0.0, busy - delta)
	msg_t = maxf(0.0, msg_t - delta)
	var done: Array = []
	for k in anim.keys():
		anim[k] = float(anim[k]) + delta * 3.2
		if float(anim[k]) >= 1.0:
			done.append(k)
	for k2 in done:
		anim.erase(k2)
	var i := rockets.size() - 1
	while i >= 0:
		var r: Dictionary = rockets[i]
		r["t"] = float(r["t"]) + delta
		var pos: Vector2 = r["pos"]
		pos.y -= delta * 560.0
		pos.x += delta * 60.0
		r["pos"] = pos
		if rng.randf() < 0.75:
			burst(pos + Vector2(0, 46), Color(1.0, 0.66, 0.28), 2, 90.0)
		if pos.y < -90.0:
			rockets.remove_at(i)
		i -= 1

func hud_text() -> String:
	return "Lv%d Ships %d/%d" % [level, launched, launch_goal]

func _draw_ship(c: Control, ctr: Vector2, s: float, flame: float) -> void:
	# a little finished ship: hull, fins, window, engine flame
	if flame > 0.0:
		var fl := s * (0.85 + sin(time_alive * 17.0) * 0.22) * flame
		c.draw_polygon(PackedVector2Array([
			ctr + Vector2(-s * 0.30, s * 0.62), ctr + Vector2(s * 0.30, s * 0.62),
			ctr + Vector2(0, s * 0.62 + fl)]),
			PackedColorArray([Color(1.0, 0.62, 0.20)]))
		c.draw_polygon(PackedVector2Array([
			ctr + Vector2(-s * 0.16, s * 0.62), ctr + Vector2(s * 0.16, s * 0.62),
			ctr + Vector2(0, s * 0.62 + fl * 0.62)]),
			PackedColorArray([Color(1.0, 0.88, 0.40)]))
	c.draw_polygon(PackedVector2Array([
		ctr + Vector2(-s * 0.52, s * 0.62), ctr + Vector2(-s * 0.95, s * 0.95),
		ctr + Vector2(-s * 0.30, s * 0.30)]),
		PackedColorArray([Color(0.92, 0.36, 0.34)]))
	c.draw_polygon(PackedVector2Array([
		ctr + Vector2(s * 0.52, s * 0.62), ctr + Vector2(s * 0.95, s * 0.95),
		ctr + Vector2(s * 0.30, s * 0.30)]),
		PackedColorArray([Color(0.92, 0.36, 0.34)]))
	c.draw_polygon(PackedVector2Array([
		ctr + Vector2(0, -s * 1.05), ctr + Vector2(s * 0.55, s * 0.10),
		ctr + Vector2(s * 0.42, s * 0.68), ctr + Vector2(-s * 0.42, s * 0.68),
		ctr + Vector2(-s * 0.55, s * 0.10)]),
		PackedColorArray([Color(0.93, 0.95, 1.0)]))
	c.draw_polygon(PackedVector2Array([
		ctr + Vector2(0, -s * 1.05), ctr + Vector2(s * 0.34, -s * 0.34),
		ctr + Vector2(-s * 0.34, -s * 0.34)]),
		PackedColorArray([Color(0.92, 0.36, 0.34)]))
	c.draw_circle(ctr + Vector2(0, -s * 0.02), s * 0.27, Color(0.35, 0.75, 0.98))
	c.draw_arc(ctr + Vector2(0, -s * 0.02), s * 0.27, 0, TAU, 24,
		Color(0.55, 0.60, 0.70), 3.5, true)
	c.draw_circle(ctr + Vector2(-s * 0.09, -s * 0.11), s * 0.09,
		Color(1, 1, 1, 0.85))
	rrect(c, Rect2(ctr + Vector2(-s * 0.42, s * 0.42), Vector2(s * 0.84, s * 0.16)),
		6, Color(0.72, 0.50, 0.98))

func _draw_part(c: Control, ctr: Vector2, tier: int, s: float) -> void:
	# s = half-size of the part art
	var colr: Color = tier_cols[tier]
	match tier:
		1: # scrap: bent plate, pipe offcut, loose bolts
			c.draw_polygon(PackedVector2Array([
				ctr + Vector2(-s * 0.85, s * 0.55), ctr + Vector2(-s * 0.55, -s * 0.45),
				ctr + Vector2(s * 0.30, -s * 0.70), ctr + Vector2(s * 0.72, s * 0.05),
				ctr + Vector2(s * 0.45, s * 0.62)]),
				PackedColorArray([colr]))
			c.draw_line(ctr + Vector2(-s * 0.55, -s * 0.45),
				ctr + Vector2(s * 0.30, -s * 0.70), colr.lightened(0.35), 5.0, true)
			c.draw_line(ctr + Vector2(-s * 0.30, s * 0.10),
				ctr + Vector2(s * 0.42, -s * 0.18), colr.darkened(0.30), 4.0, true)
			for i in 3:
				var bp := ctr + Vector2((float(i) - 1.0) * s * 0.42, s * 0.38)
				c.draw_circle(bp, s * 0.13, colr.darkened(0.38))
				c.draw_circle(bp + Vector2(-s * 0.04, -s * 0.04), s * 0.05,
					Color(1, 1, 1, 0.65))
			c.draw_arc(ctr + Vector2(s * 0.58, -s * 0.52), s * 0.26, 0, TAU, 20,
				Color(0.94, 0.58, 0.28), 7.0, true)
		2: # plate: riveted hull panel
			rrect(c, Rect2(ctr - Vector2(s * 0.82, s * 0.68),
				Vector2(s * 1.64, s * 1.36)), 12, colr, colr.darkened(0.35), 3)
			rrect(c, Rect2(ctr - Vector2(s * 0.82, s * 0.68),
				Vector2(s * 1.64, s * 0.42)), 12, colr.lightened(0.28))
			c.draw_line(ctr + Vector2(-s * 0.82, s * 0.05),
				ctr + Vector2(s * 0.82, s * 0.05), colr.darkened(0.30), 4.0, true)
			for i in 4:
				var rx := (float(i % 2) - 0.5) * s * 1.28
				var ry := (float(i / 2) - 0.5) * s * 0.96
				c.draw_circle(ctr + Vector2(rx, ry), s * 0.10, colr.darkened(0.42))
				c.draw_circle(ctr + Vector2(rx, ry) + Vector2(-s * 0.03, -s * 0.03),
					s * 0.04, Color(1, 1, 1, 0.70))
		3: # gear: toothed wheel with a hub
			for i in 8:
				var a := float(i) * TAU / 8.0 + time_alive * 0.25
				var dir := Vector2(cos(a), sin(a))
				var side := Vector2(-dir.y, dir.x)
				c.draw_polygon(PackedVector2Array([
					ctr + dir * s * 0.58 + side * s * 0.17,
					ctr + dir * s * 0.94 + side * s * 0.13,
					ctr + dir * s * 0.94 - side * s * 0.13,
					ctr + dir * s * 0.58 - side * s * 0.17]),
					PackedColorArray([colr.darkened(0.12)]))
			c.draw_circle(ctr, s * 0.66, colr)
			c.draw_arc(ctr, s * 0.66, 0, TAU, 32, colr.darkened(0.32), 3.5, true)
			c.draw_circle(ctr, s * 0.34, colr.darkened(0.28))
			c.draw_circle(ctr, s * 0.18, Color(0.10, 0.14, 0.30))
			for i in 4:
				var a2 := float(i) * TAU / 4.0 + 0.4
				c.draw_circle(ctr + Vector2(cos(a2), sin(a2)) * s * 0.48,
					s * 0.09, Color(1, 1, 1, 0.55))
		4: # engine: nozzle bell with a pilot flame
			c.draw_polygon(PackedVector2Array([
				ctr + Vector2(-s * 0.42, -s * 0.78), ctr + Vector2(s * 0.42, -s * 0.78),
				ctr + Vector2(s * 0.30, -s * 0.10), ctr + Vector2(s * 0.78, s * 0.62),
				ctr + Vector2(-s * 0.78, s * 0.62), ctr + Vector2(-s * 0.30, -s * 0.10)]),
				PackedColorArray([Color(0.62, 0.66, 0.76)]))
			c.draw_polygon(PackedVector2Array([
				ctr + Vector2(-s * 0.62, s * 0.62), ctr + Vector2(s * 0.62, s * 0.62),
				ctr + Vector2(s * 0.40, s * 0.30), ctr + Vector2(-s * 0.40, s * 0.30)]),
				PackedColorArray([Color(0.30, 0.26, 0.30)]))
			rrect(c, Rect2(ctr + Vector2(-s * 0.52, -s * 0.92),
				Vector2(s * 1.04, s * 0.30)), 8, colr, colr.darkened(0.35), 3)
			var fl := s * (0.34 + sin(time_alive * 13.0 + ctr.x * 0.04) * 0.08)
			c.draw_polygon(PackedVector2Array([
				ctr + Vector2(-s * 0.34, s * 0.62), ctr + Vector2(s * 0.34, s * 0.62),
				ctr + Vector2(0, s * 0.62 + fl)]),
				PackedColorArray([Color(1.0, 0.62, 0.20, 0.92)]))
			c.draw_circle(ctr + Vector2(0, -s * 0.42), s * 0.16, accent2())
		_: # hull: a ship body waiting for its twin
			_draw_ship(c, ctr, s * 0.92, 0.0)

func _draw_rock(c: Control, ctr: Vector2, s: float, turns: int) -> void:
	var pts := PackedVector2Array()
	var radii := [0.92, 0.78, 0.95, 0.82, 0.90, 0.76, 0.94, 0.84]
	for i in 8:
		var a := float(i) * TAU / 8.0 + 0.2
		pts.append(ctr + Vector2(cos(a), sin(a)) * s * float(radii[i]))
	c.draw_polygon(pts, PackedColorArray([Color(0.42, 0.38, 0.40)]))
	c.draw_circle(ctr + Vector2(-s * 0.30, -s * 0.22), s * 0.24,
		Color(0.32, 0.29, 0.31))
	c.draw_arc(ctr + Vector2(-s * 0.30, -s * 0.22), s * 0.24, PI * 0.9, PI * 1.9,
		16, Color(0.62, 0.58, 0.60), 3.5, true)
	c.draw_circle(ctr + Vector2(s * 0.34, s * 0.30), s * 0.17,
		Color(0.34, 0.31, 0.33))
	c.draw_circle(ctr + Vector2(s * 0.18, -s * 0.48), s * 0.11,
		Color(1.0, 0.55, 0.22, 0.85))
	var badge := ctr + Vector2(s * 0.62, s * 0.62)
	c.draw_circle(badge, s * 0.30, Color(0.14, 0.12, 0.16, 0.95))
	c.draw_arc(badge, s * 0.30, 0, TAU, 20, Color(1.0, 0.72, 0.40), 2.5, true)
	dtext(c, str(turns), badge, 26, Color(1.0, 0.85, 0.55))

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
	# yard goal card: ships launched + moves + meteor watch
	rrect(c, Rect2(28, 96, 720.0 - 56, 168), 26, panel_col(),
		Color(1, 1, 1, 0.22), 2)
	_draw_ship(c, Vector2(96, 172), 44.0, 0.55)
	dtext(c, "Launch ships", Vector2(720.0 / 2 - 58, 138), 33, ink())
	var frac := clampf(float(launched) / float(launch_goal), 0.0, 1.0)
	rrect(c, Rect2(164, 164, 720.0 - 380, 26), 13, Color(0, 0, 0, 0.45))
	if frac > 0.0:
		rrect(c, Rect2(164, 164, (720.0 - 380) * frac, 26), 13, accent2())
	dtext(c, "%d / %d" % [launched, launch_goal], Vector2(720.0 / 2 - 34, 222),
		29, accent())
	dtext(c, "Moves %d" % moves, Vector2(720.0 - 118, 122), 29, ink())
	if warn_pos.x >= 0:
		var blink := 0.65 + sin(time_alive * 9.0) * 0.35
		dtext(c, "METEOR!", Vector2(720.0 - 118, 176), 29,
			Color(1.0, 0.45, 0.35, blink))
		dtext(c, "next move", Vector2(720.0 - 118, 220), 26,
			Color(1.0, 0.70, 0.55))
	else:
		dtext(c, "Meteor in", Vector2(720.0 - 118, 176), 26,
			Color(1, 1, 1, 0.92))
		dtext(c, "%d moves" % meteor_in, Vector2(720.0 - 118, 220), 27,
			Color(1.0, 0.80, 0.50))
	# the yard: landing-pad grid
	rrect(c, Rect2(origin - Vector2(14, 14),
		Vector2(cell * COLS + 28, cell * ROWS + 28)), 28,
		Color(0.09, 0.11, 0.28, 0.92), Color(1, 1, 1, 0.18), 2)
	for y in ROWS:
		for x in COLS:
			var p := Vector2i(x, y)
			var ctr := _center(p)
			var tile_rect := Rect2(origin + Vector2(x * cell + 5, y * cell + 5),
				Vector2(cell - 10, cell - 10))
			rrect(c, tile_rect, 20,
				Color(0.16, 0.19, 0.42) if (x + y) % 2 == 0
				else Color(0.13, 0.16, 0.37))
			var kind: int = grid[y][x]
			if kind == EMPTY:
				c.draw_arc(ctr, cell * 0.18, 0, TAU, 28,
					Color(1, 1, 1, 0.20), 3.0, true)
			elif kind == ROCK:
				_draw_rock(c, ctr - Vector2(0, cell * 0.05), cell * 0.40,
					int(rock_turns[y][x]))
				dtext(c, "Rock", ctr + Vector2(0, cell * 0.40), 24,
					Color(0.85, 0.80, 0.78))
			else:
				if selected == p:
					var pulse := 1.0 + sin(time_alive * 7.0) * 0.03
					rrect(c, Rect2(ctr - Vector2(cell, cell) * 0.49 * pulse,
						Vector2(cell, cell) * 0.98 * pulse), 20,
						Color(1, 0.85, 0.35, 0.32), Color(1, 0.85, 0.35), 4)
				elif selected.x >= 0 \
						and int(grid[selected.y][selected.x]) == kind:
					# highlight the selected part's merge partners
					var glow := 0.55 + sin(time_alive * 6.0) * 0.30
					rrect(c, tile_rect, 20, Color(0.45, 1.0, 0.62, 0.14),
						Color(0.45, 1.0, 0.62, glow), 4)
				var pop := float(anim.get("%d,%d" % [x, y], 1.0))
				var scale := 0.55 + 0.45 * pop \
					+ (0.14 * sin(pop * PI) if pop < 1.0 else 0.0)
				var draw_ctr := ctr - Vector2(0, cell * 0.09)
				if dragging and selected == p:
					draw_ctr = drag_pos - Vector2(0, cell * 0.09)
				_draw_part(c, draw_ctr, kind, cell * 0.33 * scale)
				dtext(c, tier_names[kind], ctr + Vector2(0, cell * 0.40), 24,
					tier_cols[kind].lightened(0.25))
				for i in kind:
					c.draw_circle(ctr + Vector2(
						(float(i) - float(kind - 1) / 2.0) * 16.0, -cell * 0.43),
						5.0, accent())
			if warn_pos == p:
				# telegraphed strike: pulsing target over the cell
				var wr := cell * (0.40 + sin(time_alive * 9.0) * 0.045)
				c.draw_arc(ctr, wr, 0, TAU, 36, Color(1.0, 0.35, 0.28), 5.0, true)
				c.draw_arc(ctr, wr * 0.55, 0, TAU, 28,
					Color(1.0, 0.55, 0.35, 0.85), 3.5, true)
				for i in 4:
					var a := float(i) * PI / 2.0 + PI / 4.0
					var dir := Vector2(cos(a), sin(a))
					c.draw_line(ctr + dir * wr * 0.72, ctr + dir * wr * 1.18,
						Color(1.0, 0.35, 0.28), 5.0, true)
				var bp := ctr + Vector2(cell * 0.36, -cell * 0.36)
				c.draw_circle(bp, 17.0, Color(0.92, 0.28, 0.24))
				c.draw_arc(bp, 17.0, 0, TAU, 24, Color(1, 1, 1), 3.0, true)
				dtext(c, "!", bp, 28, Color(1, 1, 1))
	# launching ships fly over everything
	for r in rockets:
		var rd: Dictionary = r
		_draw_ship(c, rd["pos"], 52.0, 1.0)
	# tier ladder under the yard: scrap up to hull, then launch
	var below := origin.y + cell * ROWS
	var ladder_y := below + 176.0
	for tier in range(1, TOP_TIER + 1):
		var lx := 720.0 / 2.0 + (float(tier) - 3.0) * 118.0
		_draw_part(c, Vector2(lx, ladder_y), tier, 30.0)
		dtext(c, tier_names[tier], Vector2(lx, ladder_y + 52.0), 23,
			tier_cols[tier].lightened(0.25))
		if tier < TOP_TIER:
			dtext(c, "›", Vector2(lx + 59.0, ladder_y), 34,
				Color(1, 1, 1, 0.55))
	dtext(c, "2 hulls = launch!", Vector2(720.0 / 2, ladder_y + 92.0), 26,
		accent2())
	# message / hint line, clear of popup anchors and the ladder
	var line := msg if msg_t > 0.0 else "Merge two of a kind to build up"
	if warn_pos.x >= 0 and msg_t <= 0.0:
		line = "Clear the meteor target!"
	dtext(c, line, Vector2(720.0 / 2, below + 316.0), 27,
		Color(1, 1, 1, 0.92), false)
	c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

func selftest_step(i: int) -> void:
	if i % 5 != 0 or busy > 0.0:
		return
	_layout()
	# bot: merge the highest-tier pair first (hulls launch), and if
	# the telegraphed cell holds a good part, merge or move it clear
	var best_tier := 0
	var best_a := Vector2i(-1, -1)
	var best_b := Vector2i(-1, -1)
	for tier in range(TOP_TIER, 0, -1):
		var first := Vector2i(-1, -1)
		for y in ROWS:
			for x in COLS:
				if int(grid[y][x]) == tier:
					if first.x < 0:
						first = Vector2i(x, y)
					elif best_a.x < 0:
						best_a = first
						best_b = Vector2i(x, y)
						best_tier = tier
		if best_a.x >= 0:
			break
	if best_a.x >= 0:
		# drag onto the partner that is not under the meteor target
		selected = Vector2i(-1, -1)
		if warn_pos == best_b and warn_pos != best_a:
			press(_scene_off() + (_center(best_b)))
			press(_scene_off() + (_center(best_a)))
		else:
			press(_scene_off() + (_center(best_a)))
			press(_scene_off() + (_center(best_b)))
		return
	# no pair: move a part to an empty cell so a delivery arrives,
	# preferring to rescue whatever sits under the meteor target
	var empties := _empty_cells()
	if empties.is_empty():
		return
	var from := Vector2i(-1, -1)
	if warn_pos.x >= 0:
		var wk: int = grid[warn_pos.y][warn_pos.x]
		if wk >= 1 and wk <= TOP_TIER:
			from = warn_pos
	if from.x < 0:
		for y in ROWS:
			for x in COLS:
				var k: int = grid[y][x]
				if k >= 1 and k <= TOP_TIER:
					from = Vector2i(x, y)
	if from.x >= 0:
		var to: Vector2i = empties[0]
		if to == warn_pos and empties.size() > 1:
			to = empties[1]
		selected = Vector2i(-1, -1)
		press(_scene_off() + (_center(from)))
		press(_scene_off() + (_center(to)))

# Menu motif (extracted verbatim from core draw_menu_art, "starforge" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	# launching ship over the yard pad, parts at the sides,
	# a meteor streaking in with its target below
	for sfm_k in 7:
		var sfm_sx: float = -150.0 + float(sfm_k) * 50.0
		var sfm_sy: float = -128.0 + float((sfm_k * 37) % 60)
		c.draw_polygon(star_points(center + Vector2(sfm_sx, sfm_sy),
			8.0, 3.5), PackedColorArray([Color(1.0, 0.95, 0.75, 0.9)]))
	# meteor with a flame trail, upper right
	var sfm_met := center + Vector2(118, -96)
	for sfm_t in 4:
		var sfm_tp := sfm_met + Vector2(float(sfm_t) * 17.0,
			-float(sfm_t) * 13.0)
		c.draw_circle(sfm_tp, 15.0 - float(sfm_t) * 3.0,
			Color(1.0, 0.58, 0.22, 0.55 - float(sfm_t) * 0.11))
	var sfm_rock := PackedVector2Array()
	var sfm_radii: Array = [1.0, 0.82, 0.96, 0.85, 0.98, 0.80, 0.94, 0.87]
	for sfm_i in 8:
		var sfm_a: float = float(sfm_i) * TAU / 8.0 + 0.2
		sfm_rock.append(sfm_met + Vector2(cos(sfm_a), sin(sfm_a))
			* 30.0 * float(sfm_radii[sfm_i]))
	c.draw_polygon(sfm_rock, PackedColorArray([Color(0.45, 0.40, 0.42)]))
	c.draw_circle(sfm_met + Vector2(-9, -7), 8.0, Color(0.33, 0.30, 0.32))
	c.draw_circle(sfm_met + Vector2(11, 9), 6.0, Color(0.35, 0.32, 0.34))
	c.draw_circle(sfm_met + Vector2(5, -15), 4.5, Color(1.0, 0.58, 0.24))
	# its telegraphed target on the yard below
	var sfm_tgt := center + Vector2(118, 96)
	var sfm_wr: float = 34.0 + sin(time_alive * 9.0) * 3.5
	c.draw_arc(sfm_tgt, sfm_wr, 0, TAU, 36, Color(1.0, 0.35, 0.28), 5.0, true)
	c.draw_arc(sfm_tgt, sfm_wr * 0.55, 0, TAU, 28,
		Color(1.0, 0.55, 0.35, 0.85), 3.5, true)
	for sfm_i2 in 4:
		var sfm_a2: float = float(sfm_i2) * PI / 2.0 + PI / 4.0
		var sfm_dir := Vector2(cos(sfm_a2), sin(sfm_a2))
		c.draw_line(sfm_tgt + sfm_dir * sfm_wr * 0.72,
			sfm_tgt + sfm_dir * sfm_wr * 1.18, Color(1.0, 0.35, 0.28), 5.0, true)
	# yard pad the ship lifts off from
	rrect(c, Rect2(center + Vector2(-104, 92), Vector2(168, 30)), 12,
		Color(0.16, 0.19, 0.42), Color(0.45, 0.90, 1.0, 0.75), 3)
	for sfm_i3 in 4:
		c.draw_circle(center + Vector2(-82.0 + float(sfm_i3) * 42.0, 107),
			5.0, Color(1.0, 0.80, 0.35))
	# exhaust cloud under the ship
	for sfm_i4 in 5:
		var sfm_cx: float = -72.0 + float(sfm_i4) * 34.0
		var sfm_cr: float = 24.0 - absf(float(sfm_i4) - 2.0) * 4.0
		c.draw_circle(center + Vector2(sfm_cx, 78), sfm_cr,
			Color(0.88, 0.90, 0.98, 0.85))
	# the ship itself, flame first
	var sfm_ship := center + Vector2(-20, -18)
	var sfm_fl: float = 52.0 + sin(time_alive * 15.0) * 9.0
	c.draw_polygon(PackedVector2Array([
		sfm_ship + Vector2(-17, 44), sfm_ship + Vector2(17, 44),
		sfm_ship + Vector2(0, 44 + sfm_fl)]),
		PackedColorArray([Color(1.0, 0.62, 0.20)]))
	c.draw_polygon(PackedVector2Array([
		sfm_ship + Vector2(-9, 44), sfm_ship + Vector2(9, 44),
		sfm_ship + Vector2(0, 44 + sfm_fl * 0.62)]),
		PackedColorArray([Color(1.0, 0.88, 0.40)]))
	c.draw_polygon(PackedVector2Array([
		sfm_ship + Vector2(-30, 42), sfm_ship + Vector2(-56, 62),
		sfm_ship + Vector2(-17, 18)]),
		PackedColorArray([Color(0.92, 0.36, 0.34)]))
	c.draw_polygon(PackedVector2Array([
		sfm_ship + Vector2(30, 42), sfm_ship + Vector2(56, 62),
		sfm_ship + Vector2(17, 18)]),
		PackedColorArray([Color(0.92, 0.36, 0.34)]))
	c.draw_polygon(PackedVector2Array([
		sfm_ship + Vector2(0, -72), sfm_ship + Vector2(33, 6),
		sfm_ship + Vector2(25, 46), sfm_ship + Vector2(-25, 46),
		sfm_ship + Vector2(-33, 6)]),
		PackedColorArray([Color(0.93, 0.95, 1.0)]))
	c.draw_polygon(PackedVector2Array([
		sfm_ship + Vector2(0, -72), sfm_ship + Vector2(20, -24),
		sfm_ship + Vector2(-20, -24)]),
		PackedColorArray([Color(0.92, 0.36, 0.34)]))
	c.draw_circle(sfm_ship + Vector2(0, -2), 16.0, Color(0.35, 0.75, 0.98))
	c.draw_arc(sfm_ship + Vector2(0, -2), 16.0, 0, TAU, 24,
		Color(0.55, 0.60, 0.70), 3.5, true)
	c.draw_circle(sfm_ship + Vector2(-5, -7), 5.0, Color(1, 1, 1, 0.85))
	rrect(c, Rect2(sfm_ship + Vector2(-25, 26), Vector2(50, 11)), 5,
		Color(0.72, 0.50, 0.98))
	# gear part waiting at lower left
	var sfm_gear := center + Vector2(-122, 52)
	for sfm_i5 in 8:
		var sfm_a3: float = float(sfm_i5) * TAU / 8.0 + time_alive * 0.3
		var sfm_gdir := Vector2(cos(sfm_a3), sin(sfm_a3))
		var sfm_gside := Vector2(-sfm_gdir.y, sfm_gdir.x)
		c.draw_polygon(PackedVector2Array([
			sfm_gear + sfm_gdir * 21.0 + sfm_gside * 6.5,
			sfm_gear + sfm_gdir * 35.0 + sfm_gside * 5.0,
			sfm_gear + sfm_gdir * 35.0 - sfm_gside * 5.0,
			sfm_gear + sfm_gdir * 21.0 - sfm_gside * 6.5]),
			PackedColorArray([Color(0.24, 0.72, 0.68)]))
	c.draw_circle(sfm_gear, 25.0, Color(0.30, 0.85, 0.80))
	c.draw_circle(sfm_gear, 13.0, Color(0.20, 0.58, 0.55))
	c.draw_circle(sfm_gear, 7.0, Color(0.10, 0.14, 0.30))
	# scrap plate at upper left
	var sfm_scrap := center + Vector2(-118, -58)
	c.draw_polygon(PackedVector2Array([
		sfm_scrap + Vector2(-34, 22), sfm_scrap + Vector2(-22, -18),
		sfm_scrap + Vector2(12, -28), sfm_scrap + Vector2(29, 2),
		sfm_scrap + Vector2(18, 25)]),
		PackedColorArray([Color(0.62, 0.66, 0.74)]))
	c.draw_line(sfm_scrap + Vector2(-22, -18), sfm_scrap + Vector2(12, -28),
		Color(0.86, 0.89, 0.95), 4.0, true)
	for sfm_i6 in 3:
		c.draw_circle(sfm_scrap + Vector2((float(sfm_i6) - 1.0) * 17.0, 13),
			5.0, Color(0.38, 0.41, 0.48))
	c.draw_arc(sfm_scrap + Vector2(24, -22), 11.0, 0, TAU, 18,
		Color(0.94, 0.58, 0.28), 6.0, true)
	# merge arrows pointing up the tiers
	dtext(c, "›", center + Vector2(-96, -2), 40, Color(1, 1, 1, 0.65))
	dtext(c, "›", center + Vector2(52, 52), 40, Color(1, 1, 1, 0.65))
