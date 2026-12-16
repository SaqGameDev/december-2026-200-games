# Toy Workshop Merge — merging parts that walk away on their own.
# Drag (or tap-tap) two toy parts of the same tier together to
# assemble the next tier up: screw, wheel, body, head — and two
# heads finish a wind-up toy. A finished toy does not sit on the
# bench waiting to be merged again: its key spins, it hops down
# and walks off the board by itself, freeing its cell. Half the
# time it grabs a small part on the way out and carries it off
# with it, which frees a second cell and pays a bonus — a clogged
# bench can clear itself if you finish toys near the small stuff.
# Tap the parts crate to drop the previewed next part onto the
# bench. Wind up the level's quota of toys before the bench fills
# with no pair left to merge, or the crate runs dry.
extends "res://scripts/core.gd"

const COLS := 5
const ROWS := 5
const EMPTY := 0
const HEAD_TIER := 4       # merging two heads finishes a toy
const TOY_TIER := 5        # drawn in the ladder, never sits on board

var grid: Array = []       # grid[y][x] = tier 1..4 or EMPTY
var cell: float = 118.0
var origin := Vector2.ZERO
var selected := Vector2i(-1, -1)
var drag_pos := Vector2.ZERO
var drag_start := Vector2.ZERO
var dragging: bool = false
var toys: int = 0
var toy_goal: int = 3
var crate: int = 58
var next_tier: int = 1
var merges: int = 0
var busy: float = 0.0
var ended: bool = false
var anim: Dictionary = {}
var walkers: Array = []    # finished toys walking off the bench
var crate_rect := Rect2()
var popup_slot: int = 0
var msg: String = ""
var msg_t: float = 0.0
var tier_names := ["", "Screw", "Wheel", "Body", "Head", "Wind-up Toy"]
var tier_short := ["", "Screw", "Wheel", "Body", "Head", "Toy"]
var tier_cols: Array[Color] = [Color(0, 0, 0, 0),
	Color(0.75, 0.80, 0.88), Color(0.30, 0.32, 0.38),
	Color(0.92, 0.45, 0.30), Color(0.98, 0.80, 0.55),
	Color(0.30, 0.72, 0.68)]
var toy_cols: Array[Color] = [
	Color(0.30, 0.72, 0.68), Color(0.92, 0.45, 0.30),
	Color(0.98, 0.72, 0.25), Color(0.62, 0.50, 0.95)]

func game_config() -> Dictionary:
	return {
		"title": "Toy Workshop Merge",
		"subtitle": "Wind them up, watch them go.",
		"howto": "Drag a toy part onto another of the same tier — or tap one, then tap its partner — to assemble the next tier up: screw, wheel, body, head. Merge two heads and the wind-up toy is finished.\n\nA finished toy does not stay on the bench: its key spins and it walks off the board by itself, freeing its cell. Half the time it grabs a small part on the way out and carries it off too, freeing a second cell for a bonus. Finishing toys near loose screws and wheels is the best way to unclog a full bench.\n\nTap the parts crate to drop the previewed next part onto the bench; rearranging and swapping parts is free. Wind up the goal number of toys before the bench fills with no pair left to merge, or the crate runs dry!",
		"hint": "Merge parts, wind up toys",
		"motif": "toyworkshop",
		"has_levels": true,
		"bg_top": Color(0.07, 0.19, 0.23), "bg_bot": Color(0.11, 0.29, 0.32),
		"accent": Color(1.0, 0.70, 0.28), "accent2": Color(0.50, 0.85, 0.79),
		"panel": Color(0.08, 0.22, 0.26, 0.95),
	}

func _layout() -> void:
	cell = minf((base_w() - 128.0) / COLS, 152.0)
	origin = Vector2((base_w() - cell * COLS) / 2.0, 292.0)
	crate_rect = Rect2(base_w() - 248, 178, 204, 68)

func _roll_next() -> int:
	var r := rng.randf()
	if r < 0.68:
		return 1
	if r < 0.94:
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
	toys = 0
	toy_goal = 3 + mini(level - 1, 3)
	crate = 40 + toy_goal * 6
	merges = 0
	busy = 0.0
	ended = false
	anim.clear()
	walkers.clear()
	msg = ""
	msg_t = 0.0
	next_tier = _roll_next()
	# opening bench: a working spread with merges ready at every tier
	var opening: Array = [1, 1, 1, 1, 1, 1, 2, 2, 2, 2, 3, 3, 3, 4]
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
# clear of the bench above and the tier ladder below.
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

func _has_merge() -> bool:
	var counts := {}
	for y in ROWS:
		for x in COLS:
			var t: int = grid[y][x]
			if t >= 1:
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
			_drop_part()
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
		_say("Rearranged on the bench")
		return
	if a == b:
		_merge(from, to)
		return
	grid[to.y][to.x] = a
	grid[from.y][from.x] = b
	anim["%d,%d" % [to.x, to.y]] = 0.0
	anim["%d,%d" % [from.x, from.y]] = 0.0
	sfx("tap", 0.95)
	_say("Swapped places")

func _drop_part() -> void:
	if ended:
		return
	if crate <= 0:
		sfx("fail", 1.1)
		buzz(18)
		_say("Crate is empty - merge!")
		return
	var empties := _empty_cells()
	if empties.is_empty():
		sfx("fail", 1.1)
		buzz(18)
		_say("Bench full - merge a pair!")
		_check_end()
		return
	popup_slot = 0
	crate -= 1
	var p: Vector2i = empties[rng.randi_range(0, empties.size() - 1)]
	grid[p.y][p.x] = next_tier
	anim["%d,%d" % [p.x, p.y]] = 0.0
	burst(_center(p), tier_cols[next_tier].lightened(0.25), 10, 180.0)
	sfx("bounce", 1.15)
	_say("%s dropped on the bench" % tier_names[next_tier])
	next_tier = _roll_next()
	busy = 0.12
	_check_end()

func _merge(from: Vector2i, to: Vector2i) -> void:
	var a: int = grid[from.y][from.x]
	grid[from.y][from.x] = EMPTY
	popup_slot = 0
	merges += 1
	busy = 0.16
	if a >= HEAD_TIER:
		_finish_toy(to)
	else:
		var result := a + 1
		grid[to.y][to.x] = result
		anim["%d,%d" % [to.x, to.y]] = 0.0
		burst(_center(to), tier_cols[result].lightened(0.30), 16, 250.0)
		add_score(10 << result, _center(to), Color(0.85, 0.98, 0.95))
		sfx("merge", 0.95 + 0.08 * float(result))
		if result >= HEAD_TIER:
			_below_popup("Head fitted - one more!", accent2())
			_say("Merge two heads to finish")
		else:
			_say("%s assembled" % tier_names[result])
	_check_end()

# The toy is finished: it winds itself up and walks off the bench,
# freeing its cell. Half the time it carries a small part off too.
func _finish_toy(at: Vector2i) -> void:
	grid[at.y][at.x] = EMPTY
	toys += 1
	var ctr := _center(at)
	var dir := 1.0 if ctr.x <= base_w() / 2.0 else -1.0
	var carry := EMPTY
	var candidates: Array = []
	var near: Array = []
	for y in ROWS:
		for x in COLS:
			var t: int = grid[y][x]
			if t >= 1 and t <= 2:
				candidates.append(Vector2i(x, y))
				if absi(x - at.x) + absi(y - at.y) <= 2:
					near.append(Vector2i(x, y))
	if not candidates.is_empty() and rng.randf() < 0.5:
		var pool: Array = near if not near.is_empty() else candidates
		var cp: Vector2i = pool[rng.randi_range(0, pool.size() - 1)]
		carry = int(grid[cp.y][cp.x])
		grid[cp.y][cp.x] = EMPTY
		burst(_center(cp), accent(), 14, 220.0)
	walkers.append({
		"pos": ctr, "dir": dir, "carry": carry, "t": 0.0,
		"kind": (toys - 1) % toy_cols.size(),
	})
	burst(ctr, accent2(), 30, 340.0)
	burst(ctr, accent(), 18, 260.0)
	add_score(400, ctr + Vector2(0, -cell * 0.42), accent2())
	_below_popup("Wind-up toy walks off! %d/%d" % [toys, toy_goal],
		accent2())
	if carry >= 1:
		add_score(150, ctr + Vector2(0, -cell * 0.42 - 62), accent())
		_below_popup("Carrying a %s away! +150" % tier_names[carry],
			accent())
		_say("It took a %s with it!" % tier_names[carry])
	else:
		_say("Off it goes - cell freed!")
	sfx("success")
	sfx("collect", 1.1)
	buzz(45)
	do_shake(4.0)

func _check_end() -> void:
	if state == ST_OVER or ended:
		return
	if toys >= toy_goal:
		ended = true
		add_score(maxi(0, crate * 5),
			Vector2(base_w() / 2, origin.y + cell * ROWS + 48
			+ popup_slot * 62), accent())
		game_over(true, "The workshop shelf is full! %d wind-up toys marched off the bench with %d parts left in the crate."
			% [toys, crate])
	elif not _has_merge() and (_empty_cells().is_empty() or crate <= 0):
		ended = true
		if _empty_cells().is_empty():
			game_over(false, "The bench jammed solid with no pair left to merge. You wound up %d of %d toys - finish toys near small parts so they carry the clutter away."
				% [toys, toy_goal])
		else:
			game_over(false, "The parts crate ran dry. You wound up %d of %d toys - merge pairs before dropping more parts on the bench."
				% [toys, toy_goal])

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
	var i := walkers.size() - 1
	while i >= 0:
		var wk: Dictionary = walkers[i]
		wk["t"] = float(wk["t"]) + delta
		var p: Vector2 = wk["pos"]
		p.x += float(wk["dir"]) * 185.0 * delta
		wk["pos"] = p
		if p.x < -100.0 or p.x > base_w() + 100.0:
			walkers.remove_at(i)
		i -= 1

func hud_text() -> String:
	return "Lv%d Toys %d/%d" % [level, toys, toy_goal]

func _ellipse(c: Control, ctr: Vector2, rx: float, ry: float,
		colr: Color) -> void:
	var pts := PackedVector2Array()
	for i in 24:
		var a := float(i) / 24.0 * TAU
		pts.append(ctr + Vector2(cos(a) * rx, sin(a) * ry))
	c.draw_polygon(pts, PackedColorArray([colr]))

func _draw_key(c: Control, ctr: Vector2, r: float, spin: float) -> void:
	# wind-up key: stem plus a spinning bow
	c.draw_line(ctr, ctr + Vector2(r * 0.9, 0), Color(0.85, 0.70, 0.30),
		r * 0.22, true)
	var bow := ctr + Vector2(r * 1.25, 0)
	var squish := absf(cos(spin))
	_ellipse(c, bow + Vector2(0, -r * 0.42), r * (0.16 + 0.30 * squish),
		r * 0.42, Color(0.98, 0.80, 0.35))
	_ellipse(c, bow + Vector2(0, r * 0.42), r * (0.16 + 0.30 * squish),
		r * 0.42, Color(0.98, 0.80, 0.35))
	c.draw_circle(bow, r * 0.20, Color(0.80, 0.62, 0.24))

func _draw_part(c: Control, ctr: Vector2, tier: int, s: float,
		facing: float = 1.0, walk_t: float = -1.0, carry: int = 0,
		kind: int = 0) -> void:
	# s = half-size of the part art
	var colr: Color = tier_cols[tier]
	match tier:
		1: # screw: slotted head and threaded shaft
			c.draw_line(ctr + Vector2(-s * 0.10, -s * 0.35),
				ctr + Vector2(s * 0.28, s * 0.85), colr.darkened(0.15),
				s * 0.42, true)
			for i in 4:
				var f := float(i) / 3.0
				var tp := ctr + Vector2(
					lerpf(-s * 0.02, s * 0.24, f),
					lerpf(-s * 0.12, s * 0.66, f))
				c.draw_line(tp + Vector2(-s * 0.30, s * 0.10),
					tp + Vector2(s * 0.30, -s * 0.10),
					colr.lightened(0.25), s * 0.13, true)
			_ellipse(c, ctr + Vector2(-s * 0.16, -s * 0.55),
				s * 0.62, s * 0.34, colr)
			c.draw_line(ctr + Vector2(-s * 0.58, -s * 0.55),
				ctr + Vector2(s * 0.26, -s * 0.55),
				Color(0.35, 0.38, 0.45), s * 0.14, true)
			c.draw_circle(ctr + Vector2(-s * 0.40, -s * 0.66), s * 0.11,
				Color(1, 1, 1, 0.8))
		2: # wheel: tyre, hub and spokes
			c.draw_circle(ctr, s * 0.92, colr)
			c.draw_circle(ctr, s * 0.66, Color(0.92, 0.48, 0.30))
			for i in 5:
				var a := float(i) * TAU / 5.0 + time_alive * 0.0
				c.draw_line(ctr, ctr + Vector2(cos(a), sin(a)) * s * 0.62,
					Color(0.98, 0.85, 0.65), s * 0.16, true)
			c.draw_circle(ctr, s * 0.30, Color(0.98, 0.80, 0.35))
			c.draw_circle(ctr, s * 0.13, Color(0.45, 0.32, 0.16))
			c.draw_arc(ctr, s * 0.92, PI * 1.05, PI * 1.55, 14,
				Color(1, 1, 1, 0.55), s * 0.12, true)
		3: # body: painted tin torso with buttons and arm stubs
			c.draw_line(ctr + Vector2(-s * 0.72, -s * 0.25),
				ctr + Vector2(-s * 1.0, s * 0.30), colr.darkened(0.20),
				s * 0.30, true)
			c.draw_line(ctr + Vector2(s * 0.72, -s * 0.25),
				ctr + Vector2(s * 1.0, s * 0.30), colr.darkened(0.20),
				s * 0.30, true)
			rrect(c, Rect2(ctr + Vector2(-s * 0.78, -s * 0.85),
				Vector2(s * 1.56, s * 1.70)), int(s * 0.34), colr,
				colr.darkened(0.30), 3)
			rrect(c, Rect2(ctr + Vector2(-s * 0.50, -s * 0.55),
				Vector2(s * 1.0, s * 0.78)), int(s * 0.22),
				Color(0.98, 0.90, 0.72))
			c.draw_circle(ctr + Vector2(0, -s * 0.16), s * 0.17,
				Color(0.92, 0.45, 0.30))
			for i in 3:
				c.draw_circle(ctr + Vector2(
					(float(i) - 1.0) * s * 0.42, s * 0.52), s * 0.13,
					Color(0.98, 0.80, 0.35))
			c.draw_circle(ctr + Vector2(-s * 0.55, -s * 0.68), s * 0.10,
				Color(1, 1, 1, 0.65))
		4: # head: round face, ears and antenna
			c.draw_line(ctr + Vector2(0, -s * 0.82),
				ctr + Vector2(0, -s * 1.12), Color(0.55, 0.58, 0.65),
				s * 0.12, true)
			c.draw_circle(ctr + Vector2(0, -s * 1.18), s * 0.16,
				Color(0.92, 0.35, 0.35))
			c.draw_circle(ctr + Vector2(-s * 0.88, 0), s * 0.24,
				Color(0.92, 0.62, 0.40))
			c.draw_circle(ctr + Vector2(s * 0.88, 0), s * 0.24,
				Color(0.92, 0.62, 0.40))
			c.draw_circle(ctr, s * 0.88, colr)
			c.draw_arc(ctr + Vector2(0, -s * 0.10), s * 0.88,
				PI * 1.02, PI * 1.98, 24, Color(0.45, 0.30, 0.20),
				s * 0.30, true)
			c.draw_circle(ctr + Vector2(-s * 0.32, -s * 0.05), s * 0.11,
				Color(0.16, 0.13, 0.12))
			c.draw_circle(ctr + Vector2(s * 0.32, -s * 0.05), s * 0.11,
				Color(0.16, 0.13, 0.12))
			c.draw_circle(ctr + Vector2(-s * 0.52, s * 0.28), s * 0.16,
				Color(0.96, 0.60, 0.55, 0.75))
			c.draw_circle(ctr + Vector2(s * 0.52, s * 0.28), s * 0.16,
				Color(0.96, 0.60, 0.55, 0.75))
			c.draw_arc(ctr + Vector2(0, s * 0.22), s * 0.34,
				PI * 0.15, PI * 0.85, 16, Color(0.55, 0.30, 0.22),
				s * 0.11, true)
		_: # finished wind-up toy, walking if walk_t >= 0
			var body_col: Color = toy_cols[kind % toy_cols.size()]
			var bob := 0.0
			var swing := 0.0
			if walk_t >= 0.0:
				bob = absf(sin(walk_t * 11.0)) * s * 0.14
				swing = sin(walk_t * 11.0) * s * 0.42
			var base := ctr + Vector2(0, -bob)
			# legs and shoes
			for side in [-1.0, 1.0]:
				var foot := base + Vector2(
					side * s * 0.34 + swing * side * facing, s * 1.02)
				c.draw_line(base + Vector2(side * s * 0.34, s * 0.55),
					foot, Color(0.35, 0.38, 0.45), s * 0.26, true)
				_ellipse(c, foot + Vector2(facing * s * 0.14, s * 0.06),
					s * 0.30, s * 0.15, Color(0.25, 0.22, 0.28))
			# wind-up key behind the body, spinning while walking
			var spin := walk_t * 9.0 if walk_t >= 0.0 else time_alive * 2.0
			_draw_key(c, base + Vector2(-facing * s * 0.72, -s * 0.10),
				s * 0.55, spin)
			# body
			rrect(c, Rect2(base + Vector2(-s * 0.72, -s * 0.45),
				Vector2(s * 1.44, s * 1.10)), int(s * 0.32), body_col,
				body_col.darkened(0.30), 3)
			rrect(c, Rect2(base + Vector2(-s * 0.44, -s * 0.22),
				Vector2(s * 0.88, s * 0.58)), int(s * 0.20),
				Color(0.98, 0.90, 0.72))
			c.draw_circle(base + Vector2(0, s * 0.07), s * 0.16,
				Color(0.92, 0.35, 0.35))
			# arms: raised holding the carried part, else swinging
			if carry >= 1:
				c.draw_line(base + Vector2(-s * 0.68, -s * 0.25),
					base + Vector2(-s * 0.42, -s * 1.28),
					body_col.darkened(0.20), s * 0.26, true)
				c.draw_line(base + Vector2(s * 0.68, -s * 0.25),
					base + Vector2(s * 0.42, -s * 1.28),
					body_col.darkened(0.20), s * 0.26, true)
			else:
				for side2 in [-1.0, 1.0]:
					c.draw_line(base + Vector2(side2 * s * 0.68, -s * 0.25),
						base + Vector2(side2 * s * 1.02,
							s * 0.30 - swing * side2 * 0.6),
						body_col.darkened(0.20), s * 0.26, true)
			# head
			var head := base + Vector2(0, -s * 0.95)
			c.draw_line(head + Vector2(0, -s * 0.48),
				head + Vector2(0, -s * 0.72), Color(0.55, 0.58, 0.65),
				s * 0.10, true)
			c.draw_circle(head + Vector2(0, -s * 0.78), s * 0.13,
				Color(0.92, 0.35, 0.35))
			c.draw_circle(head, s * 0.54, Color(0.98, 0.80, 0.55))
			c.draw_arc(head + Vector2(0, -s * 0.06), s * 0.54,
				PI * 1.02, PI * 1.98, 22, Color(0.45, 0.30, 0.20),
				s * 0.20, true)
			c.draw_circle(head + Vector2(facing * s * 0.16, 0), s * 0.08,
				Color(0.16, 0.13, 0.12))
			c.draw_circle(head + Vector2(-facing * s * 0.22, 0), s * 0.08,
				Color(0.16, 0.13, 0.12))
			c.draw_arc(head + Vector2(0, s * 0.14), s * 0.22,
				PI * 0.15, PI * 0.85, 14, Color(0.55, 0.30, 0.22),
				s * 0.09, true)
			if carry >= 1:
				# the small part it grabbed, held high and clear
				var hold := base + Vector2(0, -s * 1.95)
				c.draw_circle(hold, s * 0.62, Color(accent(), 0.30))
				_draw_part(c, hold, carry, s * 0.48)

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
	# workshop card: toy progress, crate count and drop button
	rrect(c, Rect2(28, 96, base_w() - 56, 168), 26, panel_col(),
		Color(1, 1, 1, 0.22), 2)
	_draw_part(c, Vector2(88, 178), TOY_TIER, 38.0)
	dtext(c, "Wind up the toys", Vector2(base_w() / 2 - 64, 138), 33, ink())
	var frac := clampf(float(toys) / float(toy_goal), 0.0, 1.0)
	rrect(c, Rect2(156, 164, base_w() - 408, 26), 13, Color(0, 0, 0, 0.45))
	if frac > 0.0:
		rrect(c, Rect2(156, 164, (base_w() - 408) * frac, 26), 13, accent2())
	dtext(c, "%d / %d toys" % [toys, toy_goal],
		Vector2(base_w() / 2 - 40, 222), 29, accent2())
	dtext(c, "Crate %d" % crate, Vector2(base_w() - 130, 122), 29,
		Color(1, 0.6, 0.55) if crate <= 6 else ink())
	var crate_col := Color(0.72, 0.42, 0.20) if crate > 0 \
		else Color(0.35, 0.36, 0.40)
	rrect(c, crate_rect, 24, crate_col, Color(1, 1, 1, 0.55), 3)
	for i in 3:
		var lx := crate_rect.position.x + 18.0 + float(i) * 62.0
		c.draw_line(Vector2(lx, crate_rect.position.y + 8),
			Vector2(lx, crate_rect.position.y + crate_rect.size.y - 8),
			Color(0.45, 0.26, 0.12, 0.65), 4.0, true)
	_draw_part(c, crate_rect.position + Vector2(38, 34), next_tier, 24.0)
	dtext(c, "Drop part", crate_rect.get_center() + Vector2(30, 0), 24,
		Color(1, 1, 1) if crate > 0 else Color(1, 1, 1, 0.55))
	# the workbench: wooden cells with pegboard dots
	rrect(c, Rect2(origin - Vector2(14, 14),
		Vector2(cell * COLS + 28, cell * ROWS + 28)), 28,
		Color(0.30, 0.20, 0.12, 0.96), Color(1.0, 0.70, 0.28, 0.50), 3)
	for y in ROWS:
		for x in COLS:
			var p := Vector2i(x, y)
			var ctr := _center(p)
			var tile_rect := Rect2(origin + Vector2(x * cell + 5, y * cell + 5),
				Vector2(cell - 10, cell - 10))
			rrect(c, tile_rect, 20,
				Color(0.42, 0.30, 0.18) if (x + y) % 2 == 0
				else Color(0.38, 0.26, 0.15))
			c.draw_circle(tile_rect.position + Vector2(14, 14), 3.5,
				Color(0.22, 0.15, 0.09, 0.8))
			c.draw_circle(tile_rect.position
				+ Vector2(tile_rect.size.x - 14, 14), 3.5,
				Color(0.22, 0.15, 0.09, 0.8))
			var kind: int = grid[y][x]
			if kind == EMPTY:
				c.draw_arc(ctr, cell * 0.15, 0, TAU, 28,
					Color(1, 1, 1, 0.16), 3.0, true)
			else:
				if selected == p:
					var pulse := 1.0 + sin(time_alive * 7.0) * 0.03
					rrect(c, Rect2(ctr - Vector2(cell, cell) * 0.49 * pulse,
						Vector2(cell, cell) * 0.98 * pulse), 20,
						Color(1, 0.85, 0.35, 0.32), Color(1, 0.85, 0.35), 4)
				elif selected.x >= 0 \
						and int(grid[selected.y][selected.x]) == kind:
					var glow := 0.55 + sin(time_alive * 6.0) * 0.30
					rrect(c, tile_rect, 20, Color(0.50, 1.0, 0.85, 0.14),
						Color(0.50, 1.0, 0.85, glow), 4)
				var pop := float(anim.get("%d,%d" % [x, y], 1.0))
				var scale := 0.55 + 0.45 * pop \
					+ (0.14 * sin(pop * PI) if pop < 1.0 else 0.0)
				var draw_ctr := ctr - Vector2(0, cell * 0.10)
				if dragging and selected == p:
					draw_ctr = drag_pos - Vector2(0, cell * 0.10)
				_draw_part(c, draw_ctr, kind, cell * 0.36 * scale)
				dtext(c, tier_short[kind], ctr + Vector2(0, cell * 0.36),
					21, Color(1, 0.92, 0.78))
	# finished toys walking off over the bench, shadows first
	for wk in walkers:
		var wd: Dictionary = wk
		var wp: Vector2 = wd["pos"]
		_ellipse(c, wp + Vector2(0, cell * 0.46), cell * 0.34,
			cell * 0.09, Color(0, 0, 0, 0.35))
		_draw_part(c, wp, TOY_TIER, cell * 0.40, float(wd["dir"]),
			float(wd["t"]), int(wd["carry"]), int(wd["kind"]))
	# tier ladder under the bench
	var below := origin.y + cell * ROWS
	var ladder_y := below + 158.0
	for tier in range(1, TOY_TIER + 1):
		var lx := base_w() / 2.0 + (float(tier) - 3.0) * 126.0
		_draw_part(c, Vector2(lx, ladder_y), tier, 34.0)
		dtext(c, tier_short[tier], Vector2(lx, ladder_y + 56.0), 20,
			Color(1, 0.92, 0.78))
		if tier < TOY_TIER:
			dtext(c, "›", Vector2(lx + 63.0, ladder_y), 32,
				Color(1, 1, 1, 0.55))
	var line := msg if msg_t > 0.0 else "Toys walk off - and grab parts"
	if msg_t <= 0.0 and crate <= 6:
		line = "Crate nearly empty - merge!"
	dtext(c, line, Vector2(base_w() / 2, below + 262.0), 25,
		Color(1, 1, 1, 0.92), false)
	c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

func selftest_step(i: int) -> void:
	if i % 20 != 0 or busy > 0.0 or ended:
		return
	_layout()
	# bot: merge the highest pair first (finishing toys whenever
	# two heads meet), otherwise drop a part from the crate
	var best_a := Vector2i(-1, -1)
	var best_b := Vector2i(-1, -1)
	for tier in range(HEAD_TIER, 0, -1):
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
	if crate > 0 and not _empty_cells().is_empty():
		press(_scene_off() + (crate_rect.get_center()))

# Menu motif (extracted verbatim from core draw_menu_art, "toyworkshop" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	center.y += 26
	# workshop: pegboard shelf of parts, hanging lamp,
	# wind-up toy walking off carrying a wheel, crate
	var twk_panel := Rect2(center + Vector2(-196, -152),
		Vector2(392, 304))
	rrect(c, twk_panel, 30, Color(0.10, 0.27, 0.31))
	for twk_i in 9:
		for twk_i2 in 5:
			c.draw_circle(center + Vector2(
				-168.0 + float(twk_i) * 42.0,
				-128.0 + float(twk_i2) * 42.0), 3.5,
				Color(0, 0, 0, 0.28))
	# hanging lamp with a warm cone of light
	c.draw_line(center + Vector2(140, -152),
		center + Vector2(140, -108), Color(0.30, 0.32, 0.36), 5.0, true)
	c.draw_polygon(PackedVector2Array([
		center + Vector2(104, -72), center + Vector2(140, -112),
		center + Vector2(176, -72)]),
		PackedColorArray([Color(0.92, 0.45, 0.30)]))
	c.draw_circle(center + Vector2(140, -68), 13,
		Color(1.0, 0.88, 0.55))
	c.draw_polygon(PackedVector2Array([
		center + Vector2(112, -62), center + Vector2(168, -62),
		center + Vector2(196, 96), center + Vector2(84, 96)]),
		PackedColorArray([Color(1.0, 0.85, 0.45, 0.13)]))
	# shelf of spare parts, top left
	rrect(c, Rect2(center + Vector2(-188, -58), Vector2(252, 14)),
		7, Color(0.48, 0.32, 0.18))
	# wheel on the shelf
	var twk_wheel := center + Vector2(-152, -92)
	c.draw_circle(twk_wheel, 32, Color(0.30, 0.32, 0.38))
	c.draw_circle(twk_wheel, 23, Color(0.92, 0.48, 0.30))
	for twk_i3 in 5:
		var twk_a: float = float(twk_i3) * TAU / 5.0
		c.draw_line(twk_wheel, twk_wheel
			+ Vector2(cos(twk_a), sin(twk_a)) * 21.0,
			Color(0.98, 0.85, 0.65), 6.0, true)
	c.draw_circle(twk_wheel, 10, Color(0.98, 0.80, 0.35))
	# spare body on the shelf
	var twk_body := center + Vector2(-82, -92)
	rrect(c, Rect2(twk_body + Vector2(-27, -30), Vector2(54, 60)),
		12, Color(0.92, 0.45, 0.30), Color(0.62, 0.28, 0.18), 3)
	rrect(c, Rect2(twk_body + Vector2(-17, -19), Vector2(34, 27)),
		8, Color(0.98, 0.90, 0.72))
	c.draw_circle(twk_body + Vector2(0, -6), 6,
		Color(0.92, 0.35, 0.35))
	for twk_i4 in 3:
		c.draw_circle(twk_body + Vector2(
			(float(twk_i4) - 1.0) * 15.0, 18), 4.5,
			Color(0.98, 0.80, 0.35))
	# spare screw leaning on the shelf
	var twk_screw0 := center + Vector2(44, -92)
	c.draw_line(twk_screw0 + Vector2(-6, -16),
		twk_screw0 + Vector2(10, 30), Color(0.65, 0.70, 0.78), 13.0, true)
	for twk_i14 in 3:
		var twk_tf: float = float(twk_i14) / 2.0
		var twk_tp := twk_screw0 + Vector2(
			lerpf(-2.0, 7.0, twk_tf), lerpf(-4.0, 20.0, twk_tf))
		c.draw_line(twk_tp + Vector2(-11, 4),
			twk_tp + Vector2(11, -4),
			Color(0.85, 0.89, 0.95), 5.0, true)
	var twk_h0pts := PackedVector2Array()
	for twk_i15 in 20:
		var twk_a7: float = float(twk_i15) / 20.0 * TAU
		twk_h0pts.append(twk_screw0 + Vector2(-9.0
			+ cos(twk_a7) * 21.0, -24.0 + sin(twk_a7) * 11.0))
	c.draw_polygon(twk_h0pts,
		PackedColorArray([Color(0.75, 0.80, 0.88)]))
	c.draw_line(twk_screw0 + Vector2(-26, -24),
		twk_screw0 + Vector2(8, -24), Color(0.35, 0.38, 0.45), 5.0, true)
	# workbench along the bottom
	rrect(c, Rect2(center + Vector2(-196, 96), Vector2(392, 56)),
		24, Color(0.48, 0.32, 0.18))
	c.draw_line(center + Vector2(-188, 96),
		center + Vector2(188, 96), Color(0.66, 0.46, 0.26), 6.0, true)
	for twk_i5 in 4:
		var twk_px: float = center.x - 140.0 \
			+ float(twk_i5) * 92.0
		c.draw_line(Vector2(twk_px, center.y + 108),
			Vector2(twk_px, center.y + 142),
			Color(0.34, 0.22, 0.12, 0.7), 4.0, true)
	# footprints trailing behind the walking toy
	for twk_i6 in 3:
		var twk_fp := center + Vector2(
			-158.0 + float(twk_i6) * 44.0,
			84.0 + (10.0 if twk_i6 % 2 == 0 else -4.0))
		var twk_fpts := PackedVector2Array()
		for twk_i7 in 20:
			var twk_a2: float = float(twk_i7) / 20.0 * TAU
			twk_fpts.append(twk_fp + Vector2(cos(twk_a2) * 13.0,
				sin(twk_a2) * 6.0))
		c.draw_polygon(twk_fpts,
			PackedColorArray([Color(0, 0, 0, 0.30)]))
	# the wind-up toy itself, mid-stride, carrying a wheel
	var twk_bob: float = absf(sin(time_alive * 6.0)) * 7.0
	var twk_toy := center + Vector2(-18, 22 - twk_bob)
	var twk_swing: float = sin(time_alive * 6.0) * 20.0
	for twk_side in [-1.0, 1.0]:
		var twk_foot := twk_toy + Vector2(
			twk_side * 18.0 + twk_swing * twk_side, 74)
		c.draw_line(twk_toy + Vector2(twk_side * 18.0, 40),
			twk_foot, Color(0.35, 0.38, 0.45), 13.0, true)
		var twk_spts := PackedVector2Array()
		for twk_i8 in 20:
			var twk_a3: float = float(twk_i8) / 20.0 * TAU
			twk_spts.append(twk_foot + Vector2(8.0
				+ cos(twk_a3) * 17.0, 4.0 + sin(twk_a3) * 8.0))
		c.draw_polygon(twk_spts,
			PackedColorArray([Color(0.25, 0.22, 0.28)]))
	# spinning wind-up key behind the body
	var twk_key := twk_toy + Vector2(-46, -6)
	c.draw_line(twk_toy + Vector2(-34, -6), twk_key,
		Color(0.85, 0.70, 0.30), 9.0, true)
	var twk_squish: float = absf(cos(time_alive * 5.0))
	for twk_side2 in [-1.0, 1.0]:
		var twk_bow := twk_key + Vector2(-14, twk_side2 * 20.0)
		var twk_bpts := PackedVector2Array()
		for twk_i9 in 20:
			var twk_a4: float = float(twk_i9) / 20.0 * TAU
			twk_bpts.append(twk_bow + Vector2(
				cos(twk_a4) * (7.0 + 13.0 * twk_squish),
				sin(twk_a4) * 20.0))
		c.draw_polygon(twk_bpts,
			PackedColorArray([Color(0.98, 0.80, 0.35)]))
	c.draw_circle(twk_key + Vector2(-14, 0), 9,
		Color(0.80, 0.62, 0.24))
	# body and head
	rrect(c, Rect2(twk_toy + Vector2(-38, -28), Vector2(76, 72)),
		18, accent2(), accent2().darkened(0.30), 3)
	rrect(c, Rect2(twk_toy + Vector2(-23, -13), Vector2(46, 36)),
		11, Color(0.98, 0.90, 0.72))
	c.draw_circle(twk_toy + Vector2(0, 5), 9,
		Color(0.92, 0.35, 0.35))
	# arms raised, holding the carried wheel high
	c.draw_line(twk_toy + Vector2(-34, -16),
		twk_toy + Vector2(-22, -74),
		accent2().darkened(0.25), 13.0, true)
	c.draw_line(twk_toy + Vector2(34, -16),
		twk_toy + Vector2(22, -74),
		accent2().darkened(0.25), 13.0, true)
	var twk_thead := twk_toy + Vector2(0, -58)
	c.draw_line(twk_thead + Vector2(0, -26),
		twk_thead + Vector2(0, -40), Color(0.75, 0.80, 0.88), 5.0, true)
	c.draw_circle(twk_thead + Vector2(0, -44), 7,
		Color(0.92, 0.35, 0.35))
	c.draw_circle(twk_thead, 30, Color(0.98, 0.80, 0.55))
	c.draw_arc(twk_thead + Vector2(0, -3), 30,
		PI * 1.02, PI * 1.98, 24, Color(0.45, 0.30, 0.20), 11.0, true)
	c.draw_circle(twk_thead + Vector2(-11, 2), 4,
		Color(0.16, 0.13, 0.12))
	c.draw_circle(twk_thead + Vector2(11, 2), 4,
		Color(0.16, 0.13, 0.12))
	c.draw_arc(twk_thead + Vector2(0, 10), 12,
		PI * 0.15, PI * 0.85, 14, Color(0.55, 0.30, 0.22), 4.0, true)
	# the carried wheel, held clear above its head
	var twk_carry := twk_toy + Vector2(0, -112)
	c.draw_circle(twk_carry, 34, Color(accent(), 0.35))
	c.draw_circle(twk_carry, 27, Color(0.30, 0.32, 0.38))
	c.draw_circle(twk_carry, 19, Color(0.92, 0.48, 0.30))
	for twk_i10 in 5:
		var twk_a5: float = float(twk_i10) * TAU / 5.0 \
			+ time_alive * 1.5
		c.draw_line(twk_carry, twk_carry
			+ Vector2(cos(twk_a5), sin(twk_a5)) * 17.0,
			Color(0.98, 0.85, 0.65), 5.0, true)
	c.draw_circle(twk_carry, 8, Color(0.98, 0.80, 0.35))
	# parts crate at the right of the bench
	var twk_crate := Rect2(center + Vector2(104, 30),
		Vector2(82, 66))
	rrect(c, twk_crate, 10, Color(0.72, 0.42, 0.20),
		Color(0.48, 0.28, 0.13), 4)
	for twk_i11 in 3:
		var twk_cx: float = twk_crate.position.x + 20.0 \
			+ float(twk_i11) * 21.0
		c.draw_line(Vector2(twk_cx, twk_crate.position.y + 6),
			Vector2(twk_cx,
				twk_crate.position.y + twk_crate.size.y - 6),
			Color(0.48, 0.28, 0.13, 0.8), 4.0, true)
	c.draw_line(twk_crate.position + Vector2(4, 22),
		twk_crate.position + Vector2(78, 22),
		Color(0.48, 0.28, 0.13, 0.8), 4.0, true)
	# a screw poking out of the crate
	var twk_screw := center + Vector2(145, 16)
	c.draw_line(twk_screw + Vector2(-4, -8),
		twk_screw + Vector2(8, 22), Color(0.65, 0.70, 0.78), 11.0, true)
	var twk_hpts := PackedVector2Array()
	for twk_i12 in 20:
		var twk_a6: float = float(twk_i12) / 20.0 * TAU
		twk_hpts.append(twk_screw + Vector2(-6.0
			+ cos(twk_a6) * 17.0, -14.0 + sin(twk_a6) * 9.0))
	c.draw_polygon(twk_hpts,
		PackedColorArray([Color(0.75, 0.80, 0.88)]))
	c.draw_line(twk_screw + Vector2(-19, -14),
		twk_screw + Vector2(7, -14), Color(0.35, 0.38, 0.45), 4.0, true)
	# motion lines behind the toy
	for twk_i13 in 3:
		var twk_my: float = center.y - 6.0 + float(twk_i13) * 30.0
		c.draw_line(Vector2(center.x - 178.0, twk_my),
			Vector2(center.x - 128.0, twk_my),
			Color(1, 1, 1, 0.45), 5.0, true)
	rrect(c, twk_panel, 30, Color(0, 0, 0, 0),
		Color(0.48, 0.32, 0.18), 8)
