# Clockwork Maze Gears — a brass maze whose junction rooms are gears.
# Every few seconds all gear rooms turn a quarter-turn together (with a
# telegraphed wind-up: shaking teeth, ghost arrows on the openings that
# are about to appear, and a countdown), rerouting the corridors in
# real time. A gear room is carved open on all four sides, then its
# rotating gate pattern (T, corner or straight) decides which sides
# are open this phase; standing in a gear room when it turns is safe —
# wait for the next phase and walk out. Generation is validated by
# BFS over (cell, phase, cogs) with waiting allowed, and a static
# start-to-exit route must exist in every single phase, so the maze is
# always completable. Collect 3 loose cogs to unlock the exit door.
# Distinct from hedge regrowth, cave lantern, market schedule, ice
# sliding, library carts and coral air: here the junctions themselves
# rotate on a shared clock and waiting is a real move.
extends "res://scripts/core.gd"

const DIRS: Array = [Vector2i(0, -1), Vector2i(1, 0),
	Vector2i(0, 1), Vector2i(-1, 0)]
const BITS: Array = [1, 2, 4, 8]  # N E S W
# Gate patterns as open-direction masks at phase 0.
const PAT_T := [7, 11, 13, 14]        # three sides open
const PAT_CORNER := [3, 6, 12, 9]     # two adjacent sides
const PAT_STRAIGHT := [5, 10]         # two opposite sides

var cols: int = 9
var rows: int = 11
var walls: Array = []          # walls[y][x] bitmask of walled sides
var gears: Array = []          # {cell, mask, spin (+1/-1), angle}
var gear_at: Dictionary = {}   # Vector2i -> gear index
var cogs: Dictionary = {}      # Vector2i -> true
var cogs_got: int = 0
var start_cell := Vector2i(0, 10)
var exit_cell := Vector2i(8, 0)
var player_cell := Vector2i(0, 10)
var target_cell := Vector2i(0, 10)
var player_pos := Vector2(0, 10)
var moving: bool = false
var move_dir := Vector2i.ZERO
var queued_dir := Vector2i.ZERO
var face_dir := Vector2i(0, -1)
var visited: Dictionary = {}
var phase: int = 0
var phase_t: float = 0.0       # seconds until the gears turn
var period: float = 4.2
var turn_anim: float = 0.0
var time_left: float = 110.0
var clock: float = 0.0
var msg: String = ""
var msg_t: float = 0.0
var bump_t: float = 0.0
var bump_msg_cd: float = 0.0
var ended: bool = false
var cell_px: float = 72.0
var origin := Vector2.ZERO
var swipe_acc := Vector2.ZERO
var tick_warned: bool = false

func game_config() -> Dictionary:
	return {
		"title": "Clockwork Maze Gears",
		"subtitle": "The junctions turn. Time your route.",
		"howto": "Swipe, tap a direction, or use the arrow pad to walk the brass maze. Collect the 3 loose cogs to unlock the exit door, then reach it before the mainspring runs down.\n\nThe round rooms are GEARS. Every few seconds they all turn a quarter-turn together, and their gates reroute the corridors around them. The wind-up is telegraphed: teeth shake, ghost arrows show the openings about to appear, and the countdown warns you.\n\nStanding in a gear room when it turns is safe — tap yourself to WAIT for the next phase and walk out the new opening. There is always a route through; sometimes it is a timing window, not a corridor.\n\nLater levels add more gear rooms, tighter gate patterns and a faster clock.",
		"hint": "Swipe to walk. Wait for gears!",
		"motif": "clockworkmaze",
		"has_levels": true,
		"bg_top": Color(0.11, 0.14, 0.20), "bg_bot": Color(0.23, 0.17, 0.12),
		"accent": Color(0.88, 0.66, 0.24), "accent2": Color(0.31, 0.76, 0.78),
		"panel": Color(0.10, 0.12, 0.18, 0.94),
	}

func hud_text() -> String:
	return "Lv%d Cog %d/3 %ds" % [level, cogs_got,
		maxi(0, int(ceil(time_left)))]

func _layout() -> void:
	cell_px = minf((base_w() - 36.0) / float(cols), 792.0 / float(rows))
	origin = Vector2((base_w() - cell_px * float(cols)) / 2.0, 136.0)

func _center(p: Vector2i) -> Vector2:
	return origin + Vector2((float(p.x) + 0.5) * cell_px,
		(float(p.y) + 0.5) * cell_px)

func _pos_px(p: Vector2) -> Vector2:
	return origin + Vector2((p.x + 0.5) * cell_px,
		(p.y + 0.5) * cell_px)

func _in_bounds(p: Vector2i) -> bool:
	return p.x >= 0 and p.y >= 0 and p.x < cols and p.y < rows

# Open-direction mask of a gear in a given phase (rotates by spin).
func _gear_mask(g: Dictionary, ph: int) -> int:
	var base := int(g["mask"])
	var steps := ((int(g["spin"]) * ph) % 4 + 4) % 4
	var out := 0
	for di in 4:
		if (base & int(BITS[di])) != 0:
			out |= int(BITS[(di + steps) % 4])
	return out

# Is the edge from p in direction di open in phase ph? Base walls
# always block; a gear gate on either side blocks when shut.
func _edge_open(p: Vector2i, di: int, ph: int) -> bool:
	var n: Vector2i = p + DIRS[di]
	if not _in_bounds(n):
		return false
	if (int(walls[p.y][p.x]) & int(BITS[di])) != 0:
		return false
	if gear_at.has(p):
		var g: Dictionary = gears[int(gear_at[p])]
		if (_gear_mask(g, ph) & int(BITS[di])) == 0:
			return false
	if gear_at.has(n):
		var g2: Dictionary = gears[int(gear_at[n])]
		if (_gear_mask(g2, ph) & int(BITS[(di + 2) % 4])) == 0:
			return false
	return true

# Static BFS route in one phase (cells after `from`, ending at `to`).
func _static_path(from: Vector2i, to: Vector2i, ph: int) -> Array:
	if from == to:
		return [from]
	var prev: Dictionary = {from: from}
	var queue: Array = [from]
	while not queue.is_empty():
		var cur: Vector2i = queue.pop_front()
		for di in 4:
			if not _edge_open(cur, di, ph):
				continue
			var n: Vector2i = cur + DIRS[di]
			if prev.has(n):
				continue
			prev[n] = cur
			if n == to:
				queue.clear()
				break
			queue.append(n)
	if not prev.has(to):
		return []
	var path: Array = [to]
	var cur2: Vector2i = to
	while cur2 != from:
		cur2 = prev[cur2]
		path.push_front(cur2)
	return path

# Time-expanded BFS over (cell, phase, cog-mask) with a WAIT action
# that advances the phase. Returns the first action as a direction
# (Vector2i.ZERO = wait), or (9,9) when no route exists. This is the
# completability proof used both at generation and by the bot.
func _plan_first_action(from: Vector2i, ph0: int,
		mask0: int) -> Vector2i:
	var cog_cells: Array = cogs.keys()
	var full := (1 << cog_cells.size()) - 1
	var start_key := "%d,%d,%d,%d" % [from.x, from.y, ph0, mask0]
	if from == exit_cell and mask0 == full:
		return Vector2i.ZERO
	var prev: Dictionary = {start_key: ""}
	var first: Dictionary = {start_key: Vector2i(9, 9)}
	var queue: Array = [[from, ph0, mask0]]
	while not queue.is_empty():
		var item: Array = queue.pop_front()
		var cur: Vector2i = item[0]
		var ph: int = int(item[1])
		var mask: int = int(item[2])
		var cur_key := "%d,%d,%d,%d" % [cur.x, cur.y, ph, mask]
		# actions: wait (phase turns), then walk each open direction
		for act in 5:
			var ncell := cur
			var nph := ph
			var dir := Vector2i.ZERO
			if act == 0:
				nph = (ph + 1) % 4
			else:
				var di := act - 1
				if not _edge_open(cur, di, ph):
					continue
				ncell = cur + DIRS[di]
				dir = DIRS[di]
			var nmask := mask
			for ci in cog_cells.size():
				if ncell == cog_cells[ci]:
					nmask |= 1 << ci
			var key := "%d,%d,%d,%d" % [ncell.x, ncell.y, nph, nmask]
			if prev.has(key):
				continue
			prev[key] = cur_key
			first[key] = dir if cur_key == start_key \
				else first[cur_key]
			if ncell == exit_cell and nmask == full:
				return first[key]
			queue.append([ncell, nph, nmask])
	return Vector2i(9, 9)

func _validate() -> bool:
	# A static start->exit route in EVERY phase, plus a timed route
	# that also collects every cog (waiting allowed).
	for ph in 4:
		if _static_path(start_cell, exit_cell, ph).is_empty():
			return false
	return _plan_first_action(start_cell, 0, 0) != Vector2i(9, 9)

func _generate(attempt: int) -> void:
	# Recursive-backtracker perfect maze.
	walls.clear()
	for y in rows:
		var row_arr: Array = []
		for x in cols:
			row_arr.append(15)
		walls.append(row_arr)
	var seen: Dictionary = {start_cell: true}
	var stack: Array = [start_cell]
	while not stack.is_empty():
		var cur: Vector2i = stack[stack.size() - 1]
		var options: Array = []
		for di in 4:
			var n: Vector2i = cur + DIRS[di]
			if _in_bounds(n) and not seen.has(n):
				options.append(di)
		if options.is_empty():
			stack.pop_back()
			continue
		var di2: int = int(options[rng.randi() % options.size()])
		var nxt: Vector2i = cur + DIRS[di2]
		walls[cur.y][cur.x] = int(walls[cur.y][cur.x]) & ~int(BITS[di2])
		walls[nxt.y][nxt.x] = int(walls[nxt.y][nxt.x]) \
			& ~int(BITS[(di2 + 2) % 4])
		seen[nxt] = true
		stack.append(nxt)
	# Gear rooms: interior, spaced apart, carved open on all sides so
	# the rotating gate is the only thing that ever shuts them.
	gears.clear()
	gear_at.clear()
	var want_gears := 3 + mini(level, 3)
	var candidates: Array = []
	for y in range(1, rows - 1):
		for x in range(1, cols - 1):
			var p := Vector2i(x, y)
			if absi(p.x - start_cell.x) + absi(p.y - start_cell.y) < 3:
				continue
			if absi(p.x - exit_cell.x) + absi(p.y - exit_cell.y) < 3:
				continue
			candidates.append(p)
	candidates.shuffle()
	for p in candidates:
		if gears.size() >= want_gears:
			break
		var ok := true
		for g in gears:
			var gc: Vector2i = g["cell"]
			if absi(p.x - gc.x) + absi(p.y - gc.y) < 3:
				ok = false
		if not ok:
			continue
		var mask: int
		var roll := rng.randf()
		if attempt >= 40 or roll < 0.55:
			mask = int(PAT_T[rng.randi() % PAT_T.size()])
		elif level >= 3 and roll > 0.85:
			mask = int(PAT_STRAIGHT[rng.randi() % PAT_STRAIGHT.size()])
		else:
			mask = int(PAT_CORNER[rng.randi() % PAT_CORNER.size()])
		gear_at[p] = gears.size()
		gears.append({"cell": p, "mask": mask,
			"spin": 1 if rng.randf() < 0.7 else -1, "angle": 0.0})
		for di in 4:
			var n: Vector2i = p + DIRS[di]
			walls[p.y][p.x] = int(walls[p.y][p.x]) & ~int(BITS[di])
			walls[n.y][n.x] = int(walls[n.y][n.x]) \
				& ~int(BITS[(di + 2) % 4])
	# Cogs: one early on the phase-0 route, two in far dead ends.
	cogs.clear()
	var route := _static_path(start_cell, exit_cell, 0)
	if route.size() > 8:
		var early: Vector2i = route[int(float(route.size()) * 0.18)]
		if early != start_cell and early != exit_cell \
				and not gear_at.has(early):
			cogs[early] = true
	var dead_ends: Array = []
	for y in rows:
		for x in cols:
			var p := Vector2i(x, y)
			if p == start_cell or p == exit_cell or gear_at.has(p):
				continue
			var degree := 0
			for di in 4:
				if (int(walls[y][x]) & int(BITS[di])) == 0:
					degree += 1
			if degree == 1:
				dead_ends.append(p)
	dead_ends.shuffle()
	# Farthest dead ends first (phase-0 distance from start).
	dead_ends.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		return _static_path(start_cell, a, 0).size() \
			> _static_path(start_cell, b, 0).size())
	for p in dead_ends:
		if cogs.size() >= 3:
			break
		if not cogs.has(p):
			cogs[p] = true
	# Fallback: farthest reachable cells.
	var guard := 0
	while cogs.size() < 3 and guard < 60:
		guard += 1
		var p := Vector2i(rng.randi_range(0, cols - 1),
			rng.randi_range(0, rows - 1))
		if p != start_cell and p != exit_cell and not gear_at.has(p):
			cogs[p] = true

func reset_game() -> void:
	cols = mini(8 + level, 10)
	rows = mini(10 + level, 13)
	start_cell = Vector2i(0, rows - 1)
	exit_cell = Vector2i(cols - 1, 0)
	period = maxf(3.1, 4.4 - float(level - 1) * 0.22)
	_layout()
	var ok := false
	for attempt in 80:
		_generate(attempt)
		if _validate():
			ok = true
			break
	while not ok and gears.size() > 1:
		# Shed one gear room at a time and revalidate, keeping the
		# headline mechanic wherever possible (Patch Pass 2).
		gears.pop_back()
		gear_at.clear()
		for gi in gears.size():
			gear_at[gears[gi]["cell"]] = gi
		ok = _validate()
	if not ok:
		# Last resort: gates removed, carved maze stays completable.
		gears.clear()
		gear_at.clear()
	player_cell = start_cell
	target_cell = start_cell
	player_pos = Vector2(start_cell)
	moving = false
	move_dir = Vector2i.ZERO
	queued_dir = Vector2i.ZERO
	face_dir = Vector2i(0, -1)
	visited = {start_cell: true}
	cogs_got = 0
	phase = 0
	phase_t = period
	turn_anim = 0.0
	time_left = 105.0 + float(mini(level, 5)) * 5.0
	clock = 0.0
	msg = ""
	msg_t = 0.0
	bump_t = 0.0
	bump_msg_cd = 0.0
	ended = false
	tick_warned = false

func _set_msg(text: String) -> void:
	msg = text
	msg_t = 2.4

func _queue_dir(d: Vector2i) -> void:
	queued_dir = d
	if not moving and d != Vector2i.ZERO:
		_try_step(d)

func _try_step(d: Vector2i) -> bool:
	var di: int = DIRS.find(d)
	if di < 0 or moving or ended:
		return false
	if not _edge_open(player_cell, di, phase):
		bump_t = 0.22
		face_dir = d
		sfx("tap", 0.55)
		if bump_msg_cd <= 0.0:
			bump_msg_cd = 1.6
			var n: Vector2i = player_cell + d
			if gear_at.has(player_cell) or gear_at.has(n):
				_set_msg("Gate shut — wait for the turn")
			else:
				_set_msg("A brass wall blocks the way")
		queued_dir = Vector2i.ZERO
		return false
	target_cell = player_cell + d
	move_dir = d
	face_dir = d
	moving = true
	sfx("tap", 1.2)
	return true

func _arrive() -> void:
	player_cell = target_cell
	player_pos = Vector2(player_cell)
	moving = false
	if not visited.has(player_cell):
		visited[player_cell] = true
		add_score(2)
	if cogs.has(player_cell):
		cogs.erase(player_cell)
		cogs_got += 1
		var px := _center(player_cell)
		var pop := Vector2(clampf(px.x, 170.0, 550.0),
			clampf(px.y - 46.0, 300.0, 880.0))
		add_score(120, pop, accent())
		popup(pop + Vector2(0, -64), "Cog %d/3" % cogs_got, accent2())
		burst(px, accent(), 24, 280.0)
		sfx("collect", 1.05 + float(cogs_got) * 0.12)
		buzz(35)
		if cogs_got >= 3:
			_set_msg("Exit door unlocked!")
		_update_hud()
	if player_cell == exit_cell:
		if cogs_got >= 3:
			ended = true
			queued_dir = Vector2i.ZERO
			add_score(300 + int(time_left) * 3,
				Vector2(360, 364), accent())
			popup(Vector2(360, 300), "Door open!", accent2())
			burst(_center(exit_cell), accent(), 34, 340.0)
			game_over(true,
				"Through the clockwork in %.0fs with %d cogs."
				% [clock, cogs_got])
			return
		_set_msg("Locked — %d more cog%s needed"
			% [3 - cogs_got, "s" if 3 - cogs_got > 1 else ""])
		sfx("fail", 0.9)
		queued_dir = Vector2i.ZERO
		return
	if queued_dir != Vector2i.ZERO:
		if not _try_step(queued_dir):
			queued_dir = Vector2i.ZERO

func tick_game(delta: float) -> void:
	if ended:
		return
	clock += delta
	msg_t = maxf(0.0, msg_t - delta)
	bump_t = maxf(0.0, bump_t - delta)
	bump_msg_cd = maxf(0.0, bump_msg_cd - delta)
	time_left -= delta
	# The shared gear clock: telegraph, then every room turns together.
	phase_t -= delta
	if phase_t <= 1.1 and not tick_warned:
		tick_warned = true
		sfx("hit", 1.6)
		_set_msg("Gears winding up...")
	if phase_t <= 0.0:
		phase = (phase + 1) % 4
		phase_t += period
		turn_anim = 0.38
		tick_warned = false
		sfx("bounce", 0.7)
		buzz(28)
		for g in gears:
			burst(_center(g["cell"]), accent(), 7, 150.0)
		_set_msg("The junctions turn!")
	if turn_anim > 0.0:
		turn_anim -= delta
	# Gear visual angle eases toward the phase angle.
	for g in gears:
		var target_angle := float(int(g["spin"]) * phase) * PI / 2.0
		var cur := float(g["angle"])
		# Ease the short way round, wrapping the target near cur.
		while target_angle - cur > PI:
			target_angle -= TAU
		while target_angle - cur < -PI:
			target_angle += TAU
		g["angle"] = lerpf(cur, target_angle,
			clampf(delta * 9.0, 0.0, 1.0))
	# Smooth cell-to-cell movement; a committed step always lands,
	# even if the gears turn mid-step.
	if moving:
		var dest := Vector2(target_cell)
		var d: Vector2 = dest - player_pos
		var step := 4.6 * delta
		if d.length() <= step:
			_arrive()
			if ended:
				return
		else:
			player_pos += d.normalized() * step
	if time_left <= 0.0 and not ended:
		ended = true
		game_over(false,
			"The mainspring ran down with %d of 3 cogs." % cogs_got)

func _dpad_rects() -> Dictionary:
	var cx := base_w() / 2.0
	var cy := 1108.0
	var s := 72.0
	return {
		Vector2i(0, -1): Rect2(cx - s / 2.0, cy - s - 6.0, s, s),
		Vector2i(0, 1): Rect2(cx - s / 2.0, cy + 6.0, s, s),
		Vector2i(-1, 0): Rect2(cx - s - 6.0 - s / 2.0, cy - s / 2.0, s, s),
		Vector2i(1, 0): Rect2(cx + 6.0 + s / 2.0, cy - s / 2.0, s, s),
	}

func press(pos: Vector2) -> void:
	pos -= _scene_off()  # Patch Pass 4 viewport
	_layout()
	swipe_acc = Vector2.ZERO
	var pad: Dictionary = _dpad_rects()
	for d in pad.keys():
		if (pad[d] as Rect2).has_point(pos):
			_queue_dir(d)
			return
	var rel: Vector2 = pos - _pos_px(player_pos)
	if rel.length() < cell_px * 0.85:
		queued_dir = Vector2i.ZERO  # tap yourself to wait
		sfx("tap", 0.8)
		_set_msg("Waiting for the gears...")
		return
	if pos.y < origin.y + cell_px * float(rows) + 16.0:
		if absf(rel.x) > absf(rel.y):
			_queue_dir(Vector2i(1 if rel.x > 0.0 else -1, 0))
		else:
			_queue_dir(Vector2i(0, 1 if rel.y > 0.0 else -1))

func drag(pos: Vector2, rel: Vector2) -> void:
	swipe_acc += rel
	if swipe_acc.length() < 34.0:
		return
	if absf(swipe_acc.x) > absf(swipe_acc.y):
		_queue_dir(Vector2i(1 if swipe_acc.x > 0.0 else -1, 0))
	else:
		_queue_dir(Vector2i(0, 1 if swipe_acc.y > 0.0 else -1))
	swipe_acc = Vector2.ZERO

# ---------------------------------------------------------------- drawing
func _hash2(x: int, y: int, k: int) -> float:
	var v: int = (x * 374761393 + y * 668265263 + k * 1442695041) \
		& 0x7fffffff
	return float(v % 1000) / 1000.0

func _draw_gear_shape(c: Control, centre: Vector2, r: float,
		angle: float, col: Color, teeth: int = 8) -> void:
	for k in teeth:
		var a := angle + float(k) * TAU / float(teeth)
		var dir := Vector2(cos(a), sin(a))
		var side := Vector2(-dir.y, dir.x)
		c.draw_polygon(PackedVector2Array([
			centre + dir * r * 0.78 + side * r * 0.16,
			centre + dir * r * 1.08 + side * r * 0.13,
			centre + dir * r * 1.08 - side * r * 0.13,
			centre + dir * r * 0.78 - side * r * 0.16]),
			PackedColorArray([col]))
	c.draw_circle(centre, r * 0.86, col)
	c.draw_circle(centre, r * 0.60, col.darkened(0.22))
	for k in 4:
		var a2 := angle + float(k) * PI / 2.0 + 0.4
		c.draw_circle(centre + Vector2(cos(a2), sin(a2)) * r * 0.42,
			r * 0.15, col.darkened(0.42))
	c.draw_circle(centre, r * 0.20, col.lightened(0.30))
	c.draw_circle(centre, r * 0.09, col.darkened(0.35))

func _draw_cog_pickup(c: Control, centre: Vector2, s: float) -> void:
	var bob := sin(time_alive * 3.2 + centre.x * 0.04) * 3.0
	var p := centre + Vector2(0, bob)
	c.draw_circle(p, s * 0.62,
		Color(accent(), 0.22 + 0.10 * sin(time_alive * 4.0)))
	_draw_gear_shape(c, p, s * 0.46, time_alive * 1.4, accent(), 8)

func _draw_player(c: Control, centre: Vector2, s: float) -> void:
	var bob := sin(time_alive * (10.0 if moving else 2.6)) \
		* (2.4 if moving else 1.1)
	var p := centre + Vector2(0, bob)
	if bump_t > 0.0:
		p += Vector2(face_dir) * bump_t * 16.0
	c.draw_circle(centre + Vector2(0, s * 0.42), s * 0.32,
		Color(0, 0, 0, 0.30))
	# wind-up key on the back, turning while walking
	var key_a := time_alive * (7.0 if moving else 1.2)
	var key_p := p + Vector2(-s * 0.34, -s * 0.30)
	c.draw_line(p + Vector2(-s * 0.16, -s * 0.18), key_p,
		Color(0.75, 0.78, 0.82), 5.0, true)
	for k in 2:
		var a := key_a + float(k) * PI
		c.draw_circle(key_p + Vector2(cos(a), sin(a)) * s * 0.15,
			s * 0.11, Color(0.88, 0.70, 0.30))
	# brass body, teal scarf, goggles
	rrect(c, Rect2(p + Vector2(-s * 0.30, -s * 0.06),
		Vector2(s * 0.60, s * 0.50)), int(s * 0.16),
		Color(0.72, 0.52, 0.26), Color(0.45, 0.32, 0.15), 3)
	c.draw_circle(p + Vector2(0, s * 0.20), s * 0.13, accent2())
	rrect(c, Rect2(p + Vector2(-s * 0.34, -s * 0.20),
		Vector2(s * 0.68, s * 0.18)), int(s * 0.08), accent2())
	c.draw_circle(p + Vector2(0, -s * 0.44), s * 0.30,
		Color(0.96, 0.80, 0.62))
	c.draw_arc(p + Vector2(0, -s * 0.52), s * 0.30, PI * 1.05,
		PI * 1.95, 20, Color(0.30, 0.22, 0.16), s * 0.16, true)
	var look := Vector2(face_dir) * s * 0.05
	for sx in [-1.0, 1.0]:
		var eye := p + Vector2(sx * s * 0.13, -s * 0.44) + look
		c.draw_circle(eye, s * 0.115, Color(0.20, 0.34, 0.40))
		c.draw_arc(eye, s * 0.115, 0, TAU, 18, accent(), 4.0, true)
		c.draw_circle(eye + Vector2(-2, -2), 3.0,
			Color(1, 1, 1, 0.9))
	c.draw_arc(p + Vector2(0, -s * 0.34) + look, s * 0.10,
		PI * 0.15, PI * 0.85, 12, Color(0.55, 0.32, 0.20), 3.5, true)
	# boots
	var step := sin(time_alive * 11.0) * s * 0.09 if moving else 0.0
	c.draw_circle(p + Vector2(-s * 0.16, s * 0.46 + step), s * 0.12,
		Color(0.32, 0.22, 0.14))
	c.draw_circle(p + Vector2(s * 0.16, s * 0.46 - step), s * 0.12,
		Color(0.32, 0.22, 0.14))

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
	var board := Rect2(origin - Vector2(12, 12),
		Vector2(cell_px * float(cols) + 24.0,
			cell_px * float(rows) + 24.0))
	rrect(c, board.grow(6.0), 26, Color(0.16, 0.15, 0.20),
		Color(accent(), 0.55), 3)
	# floor plates with rivets; visited plates warm up
	for y in rows:
		for x in cols:
			var p := Vector2i(x, y)
			var rect := Rect2(origin + Vector2(float(x) * cell_px,
				float(y) * cell_px), Vector2(cell_px, cell_px))
			var plate := Color(0.30, 0.31, 0.37) if (x + y) % 2 == 0 \
				else Color(0.27, 0.28, 0.34)
			if gear_at.has(p):
				plate = Color(0.38, 0.30, 0.20)
			elif visited.has(p):
				plate = plate.lightened(0.10)
			c.draw_rect(rect, plate)
			for corner in [Vector2(7, 7), Vector2(cell_px - 7, 7),
					Vector2(7, cell_px - 7),
					Vector2(cell_px - 7, cell_px - 7)]:
				c.draw_circle(rect.position + corner, 2.6,
					Color(0.55, 0.56, 0.60, 0.8))
	# gear rooms: big turning gear, open-side pips, telegraph ghosts
	var telegraph := phase_t <= 1.1
	for g in gears:
		var cell: Vector2i = g["cell"]
		var ctr := _center(cell)
		var shake_off := Vector2.ZERO
		if telegraph:
			shake_off = Vector2(sin(clock * 46.0 + ctr.x) * 2.2,
				cos(clock * 52.0 + ctr.y) * 2.2)
		_draw_gear_shape(c, ctr + shake_off, cell_px * 0.47,
			float(g["angle"]),
			Color(0.80, 0.58, 0.24) if not telegraph
			else Color(0.95, 0.68, 0.28), 9)
		var mask_now := _gear_mask(g, phase)
		var mask_next := _gear_mask(g, (phase + 1) % 4)
		for di in 4:
			var dir := Vector2(DIRS[di])
			var pip := ctr + dir * cell_px * 0.40
			if (mask_now & int(BITS[di])) != 0:
				c.draw_circle(pip, 7.0, Color(0.55, 1.0, 0.62))
				c.draw_arc(pip, 7.0, 0, TAU, 16,
					Color(0.16, 0.34, 0.20), 2.5, true)
			else:
				c.draw_circle(pip, 6.0, Color(0.92, 0.40, 0.32, 0.9))
			if telegraph and (mask_next & int(BITS[di])) != 0 \
					and (mask_now & int(BITS[di])) == 0:
				# ghost arrow: this side opens on the turn
				var tip := ctr + dir * cell_px * 0.52
				var side := Vector2(-dir.y, dir.x)
				var pulse := 0.55 + 0.40 * sin(clock * 10.0)
				c.draw_polygon(PackedVector2Array([
					tip, tip - dir * 18.0 + side * 11.0,
					tip - dir * 18.0 - side * 11.0]),
					PackedColorArray([Color(0.55, 1.0, 0.62, pulse)]))
	# exit door with cog sockets
	var ec := _center(exit_cell)
	var unlocked := cogs_got >= 3
	c.draw_circle(ec, cell_px * 0.47,
		Color(accent(), 0.30 + 0.14 * sin(time_alive * 4.0))
		if unlocked else Color(0.5, 0.5, 0.55, 0.16))
	rrect(c, Rect2(ec - Vector2(cell_px * 0.34, cell_px * 0.44),
		Vector2(cell_px * 0.68, cell_px * 0.88)), 14,
		Color(0.42, 0.30, 0.16) if unlocked else Color(0.30, 0.30, 0.34),
		accent() if unlocked else Color(0.55, 0.55, 0.58), 3)
	for k in 3:
		var sp := ec + Vector2((float(k) - 1.0) * cell_px * 0.22,
			-cell_px * 0.20)
		if k < cogs_got:
			_draw_gear_shape(c, sp, cell_px * 0.10,
				time_alive * 1.2, accent(), 8)
		else:
			c.draw_arc(sp, cell_px * 0.09, 0, TAU, 18,
				Color(1, 1, 1, 0.45), 3.0, true)
	# cog pickups
	for p in cogs.keys():
		_draw_cog_pickup(c, _center(p), cell_px * 0.92)
	# walls and shut gear gates (N/W edges per cell + outer S/E)
	for y in rows:
		for x in cols:
			var p := Vector2i(x, y)
			var tl := origin + Vector2(float(x) * cell_px,
				float(y) * cell_px)
			_draw_edge(c, p, 0, tl, tl + Vector2(cell_px, 0))
			_draw_edge(c, p, 3, tl, tl + Vector2(0, cell_px))
			if y == rows - 1:
				_draw_edge(c, p, 2, tl + Vector2(0, cell_px),
					tl + Vector2(cell_px, cell_px))
			if x == cols - 1:
				_draw_edge(c, p, 1, tl + Vector2(cell_px, 0),
					tl + Vector2(cell_px, cell_px))
	# START / EXIT labels last (after walls), on dark pills wider
	# than the smallest cell (60.9px), clamped inside the board
	var start_c := _center(start_cell) + Vector2(0, cell_px * 0.30)
	start_c.x = clampf(start_c.x, board.position.x + 56.0,
		board.position.x + board.size.x - 56.0)
	rrect(c, Rect2(start_c - Vector2(50, 18), Vector2(100, 36)), 18,
		Color(0.08, 0.09, 0.13, 0.92))
	dtext(c, "START", start_c, 24, Color.WHITE)
	var exit_c := ec + Vector2(0, cell_px * 0.20)
	exit_c.x = clampf(exit_c.x, board.position.x + 50.0,
		board.position.x + board.size.x - 50.0)
	rrect(c, Rect2(exit_c - Vector2(44, 18), Vector2(88, 36)), 18,
		Color(0.08, 0.09, 0.13, 0.92))
	dtext(c, "EXIT" if unlocked else "LOCK", exit_c, 24,
		Color(0.55, 1.0, 0.62) if unlocked else Color.WHITE)
	_draw_player(c, _pos_px(player_pos), cell_px * 0.92)
	# status strip: gear countdown is the headline
	var strip_y := board.position.y + board.size.y + 12.0
	rrect(c, Rect2(24, strip_y, base_w() - 48, 46), 22,
		Color(0.75, 0.30, 0.20, 0.85) if phase_t <= 1.1
		else Color(0, 0, 0, 0.45))
	var status := "Gears turn in %.1fs" % phase_t
	if phase_t <= 1.1:
		status = "WINDING UP — turn imminent!"
	if msg_t > 0.0 and msg != "" and phase_t > 1.1:
		status = msg
	dtext(c, status, Vector2(base_w() / 2.0, strip_y + 23), 27, Color.WHITE)
	# countdown bar
	var frac := clampf(phase_t / period, 0.0, 1.0)
	rrect(c, Rect2(24, strip_y + 52, base_w() - 48, 12), 6,
		Color(1, 1, 1, 0.16))
	rrect(c, Rect2(24, strip_y + 52, (base_w() - 48) * frac, 12), 6,
		Color(0.92, 0.42, 0.30) if phase_t <= 1.1 else accent())
	# D-pad
	var pad: Dictionary = _dpad_rects()
	var arrows: Dictionary = {Vector2i(0, -1): "▲", Vector2i(0, 1): "▼",
		Vector2i(-1, 0): "◀", Vector2i(1, 0): "▶"}
	for d in pad.keys():
		var r: Rect2 = pad[d]
		var active: bool = queued_dir == d or (moving and move_dir == d)
		rrect(c, r, 22, accent().darkened(0.08) if active
			else Color(0.14, 0.15, 0.22, 0.92),
			Color(1, 1, 1, 0.55), 2)
		dtext(c, str(arrows[d]), r.get_center(), 34,
			Color(0.24, 0.18, 0.06) if active else Color(1, 1, 1, 0.95))
	c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

func _draw_edge(c: Control, p: Vector2i, di: int, a: Vector2,
		b: Vector2) -> void:
	var n: Vector2i = p + DIRS[di]
	var base_wall := (int(walls[p.y][p.x]) & int(BITS[di])) != 0 \
		or not _in_bounds(n)
	if base_wall:
		# riveted brass-and-iron wall bar
		c.draw_line(a, b, Color(0.20, 0.19, 0.24), cell_px * 0.30, true)
		c.draw_line(a, b, Color(0.42, 0.36, 0.28), cell_px * 0.20, true)
		c.draw_line(a, b, Color(0.62, 0.50, 0.30), cell_px * 0.09, true)
		c.draw_circle(a, cell_px * 0.13, Color(0.50, 0.42, 0.28))
		c.draw_circle(b, cell_px * 0.13, Color(0.50, 0.42, 0.28))
		var mid := a.lerp(b, 0.5)
		c.draw_circle(mid, 4.0, Color(0.85, 0.70, 0.40))
	elif not _edge_open(p, di, phase):
		# shut gear gate: toothed brass bar, visibly different
		var mid2 := a.lerp(b, 0.5)
		c.draw_line(a, b, Color(0.72, 0.50, 0.20), cell_px * 0.22, true)
		c.draw_line(a, b, Color(0.92, 0.68, 0.30), cell_px * 0.11, true)
		for k in 5:
			var t := (float(k) + 0.5) / 5.0
			var tp := a.lerp(b, t)
			c.draw_circle(tp, cell_px * 0.085, Color(0.80, 0.58, 0.24))
		c.draw_circle(mid2, cell_px * 0.13, Color(0.55, 0.38, 0.16))
		c.draw_circle(mid2, cell_px * 0.06, Color(0.92, 0.40, 0.32))

func selftest_step(_i: int) -> void:
	# Bot plans with the same time-expanded BFS that validated the
	# maze: walk the first planned step, or wait out a shut gate.
	if ended:
		return
	var anchor: Vector2i = target_cell if moving else player_cell
	# Cog mask from the cogs still on the floor (bot collects all 3).
	var mask := 0
	var cog_cells: Array = cogs.keys()
	# Already-collected cogs are simply absent; plan over the rest by
	# temporarily treating the goal mask as "all remaining".
	var action := _plan_first_action(anchor, phase, mask)
	if action == Vector2i(9, 9):
		return
	if action == Vector2i.ZERO:
		queued_dir = Vector2i.ZERO
		return
	# Only step through an edge that is open right now.
	var di: int = DIRS.find(action)
	if di >= 0 and not _edge_open(anchor, di, phase):
		queued_dir = Vector2i.ZERO
		return
	if moving:
		queued_dir = action
	else:
		_queue_dir(action)

# Menu motif (extracted verbatim from core draw_menu_art, "clockworkmaze" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	center.y += 26
	# brass maze plates, three turning gear rooms, exit door
	var cwm_panel := Rect2(center + Vector2(-196, -152),
		Vector2(392, 304))
	rrect(c, cwm_panel, 30, Color(0.16, 0.15, 0.20))
	var cwm_cell := 78.4
	for cwm_gy in 4:
		for cwm_gx in 5:
			var cwm_rect := Rect2(center + Vector2(
				-196.0 + float(cwm_gx) * cwm_cell,
				-152.0 + float(cwm_gy) * 76.0),
				Vector2(cwm_cell, 76.0))
			c.draw_rect(cwm_rect,
				Color(0.30, 0.31, 0.37)
				if (cwm_gx + cwm_gy) % 2 == 0
				else Color(0.27, 0.28, 0.34))
			for cwm_corner in [Vector2(8, 8),
					Vector2(cwm_cell - 8, 8),
					Vector2(8, 68),
					Vector2(cwm_cell - 8, 68)]:
				c.draw_circle(cwm_rect.position + cwm_corner,
					2.8, Color(0.55, 0.56, 0.60, 0.85))
	# corridor path winding through the plates
	var cwm_path: Array = [Vector2(-157, 114), Vector2(-157, 38),
		Vector2(-39, 38), Vector2(-39, -38), Vector2(78, -38),
		Vector2(78, -114), Vector2(157, -114)]
	for cwm_pi in cwm_path.size() - 1:
		c.draw_line(center + cwm_path[cwm_pi],
			center + cwm_path[cwm_pi + 1],
			Color(0.48, 0.42, 0.30), 30.0, true)
	for cwm_pi2 in cwm_path.size() - 1:
		c.draw_line(center + cwm_path[cwm_pi2],
			center + cwm_path[cwm_pi2 + 1],
			Color(0.62, 0.55, 0.40), 20.0, true)
	# wall bars on a few edges
	for cwm_wall in [[Vector2(-118, -76), Vector2(-118, 0)],
			[Vector2(0, 76), Vector2(118, 76)],
			[Vector2(118, 0), Vector2(118, 76)],
			[Vector2(-196, -38), Vector2(-118, -38)]]:
		c.draw_line(center + cwm_wall[0], center + cwm_wall[1],
			Color(0.20, 0.19, 0.24), 17.0, true)
		c.draw_line(center + cwm_wall[0], center + cwm_wall[1],
			Color(0.62, 0.50, 0.30), 6.0, true)
		c.draw_circle(center + cwm_wall[0], 8.0,
			Color(0.50, 0.42, 0.28))
		c.draw_circle(center + cwm_wall[1], 8.0,
			Color(0.50, 0.42, 0.28))
	# three gear rooms with open/shut gate pips
	var cwm_gears: Array = [
		[Vector2(-39, 38), 1.0, [0, 1, 3]],
		[Vector2(78, -38), -1.0, [0, 2, 3]],
		[Vector2(-118, 114), 1.0, [0, 1, 2]]]
	for cwm_g in cwm_gears:
		var cwm_ctr: Vector2 = center + (cwm_g[0] as Vector2)
		var cwm_ang: float = time_alive * 0.9 * float(cwm_g[1])
		for cwm_k in 9:
			var cwm_a: float = cwm_ang \
				+ float(cwm_k) * TAU / 9.0
			var cwm_dir := Vector2(cos(cwm_a), sin(cwm_a))
			var cwm_side := Vector2(-cwm_dir.y, cwm_dir.x)
			c.draw_polygon(PackedVector2Array([
				cwm_ctr + cwm_dir * 27.0 + cwm_side * 6.0,
				cwm_ctr + cwm_dir * 38.0 + cwm_side * 5.0,
				cwm_ctr + cwm_dir * 38.0 - cwm_side * 5.0,
				cwm_ctr + cwm_dir * 27.0 - cwm_side * 6.0]),
				PackedColorArray([Color(0.80, 0.58, 0.24)]))
		c.draw_circle(cwm_ctr, 30.0, Color(0.80, 0.58, 0.24))
		c.draw_circle(cwm_ctr, 21.0, Color(0.62, 0.44, 0.18))
		for cwm_k2 in 4:
			var cwm_a2: float = cwm_ang \
				+ float(cwm_k2) * PI / 2.0 + 0.4
			c.draw_circle(cwm_ctr + Vector2(cos(cwm_a2),
				sin(cwm_a2)) * 14.0, 5.0,
				Color(0.36, 0.26, 0.12))
		c.draw_circle(cwm_ctr, 7.0, Color(0.95, 0.76, 0.38))
		var cwm_open: Array = cwm_g[2]
		for cwm_di in 4:
			var cwm_dv: Vector2 = [Vector2(0, -1),
				Vector2(1, 0), Vector2(0, 1),
				Vector2(-1, 0)][cwm_di]
			var cwm_pip: Vector2 = cwm_ctr + cwm_dv * 34.0
			if cwm_di in cwm_open:
				c.draw_circle(cwm_pip, 6.5,
					Color(0.55, 1.0, 0.62))
			else:
				c.draw_circle(cwm_pip, 5.5,
					Color(0.92, 0.40, 0.32))
	# ghost arrow: a shut side about to open (telegraph)
	var cwm_tip := center + Vector2(-39, 38 + 46)
	var cwm_pulse: float = 0.6 + 0.35 * sin(time_alive * 6.0)
	c.draw_polygon(PackedVector2Array([cwm_tip,
		cwm_tip + Vector2(-11, -17),
		cwm_tip + Vector2(11, -17)]),
		PackedColorArray([Color(0.55, 1.0, 0.62, cwm_pulse)]))
	# loose cog pickup on the path
	var cwm_cog := center + Vector2(20, 38)
	c.draw_circle(cwm_cog, 22.0, Color(accent(), 0.25))
	for cwm_k3 in 8:
		var cwm_a3: float = time_alive * 1.4 \
			+ float(cwm_k3) * TAU / 8.0
		var cwm_dir3 := Vector2(cos(cwm_a3), sin(cwm_a3))
		var cwm_side3 := Vector2(-cwm_dir3.y, cwm_dir3.x)
		c.draw_polygon(PackedVector2Array([
			cwm_cog + cwm_dir3 * 11.0 + cwm_side3 * 3.5,
			cwm_cog + cwm_dir3 * 17.0 + cwm_side3 * 3.0,
			cwm_cog + cwm_dir3 * 17.0 - cwm_side3 * 3.0,
			cwm_cog + cwm_dir3 * 11.0 - cwm_side3 * 3.5]),
			PackedColorArray([accent()]))
	c.draw_circle(cwm_cog, 13.0, accent())
	c.draw_circle(cwm_cog, 5.0, Color(0.36, 0.26, 0.12))
	# exit door with three cog sockets, top right
	var cwm_door := center + Vector2(157, -114)
	rrect(c, Rect2(cwm_door - Vector2(27, 34), Vector2(54, 68)),
		12, Color(0.42, 0.30, 0.16), accent(), 3)
	for cwm_k4 in 3:
		var cwm_sp: Vector2 = cwm_door \
			+ Vector2((float(cwm_k4) - 1.0) * 16.0, -16)
		if cwm_k4 < 2:
			c.draw_circle(cwm_sp, 6.5, accent())
			c.draw_circle(cwm_sp, 2.6, Color(0.36, 0.26, 0.12))
		else:
			c.draw_arc(cwm_sp, 6.0, 0, TAU, 16,
				Color(1, 1, 1, 0.55), 2.5, true)
	dtext(c, "EXIT", cwm_door + Vector2(0, 14), 20,
		Color(0.55, 1.0, 0.62))
	# little automaton with wind-up key, bottom left start
	var cwm_p := center + Vector2(-157, 108)
	var cwm_key_a: float = time_alive * 3.0
	var cwm_key := cwm_p + Vector2(-20, -24)
	c.draw_line(cwm_p + Vector2(-9, -12), cwm_key,
		Color(0.75, 0.78, 0.82), 4.0, true)
	for cwm_k5 in 2:
		var cwm_a5: float = cwm_key_a + float(cwm_k5) * PI
		c.draw_circle(cwm_key + Vector2(cos(cwm_a5),
			sin(cwm_a5)) * 8.0, 6.0, accent())
	rrect(c, Rect2(cwm_p + Vector2(-16, -4), Vector2(32, 28)),
		9, Color(0.72, 0.52, 0.26), Color(0.45, 0.32, 0.15), 2)
	c.draw_circle(cwm_p + Vector2(0, 10), 6.5, accent2())
	rrect(c, Rect2(cwm_p + Vector2(-18, -13), Vector2(36, 10)),
		5, accent2())
	c.draw_circle(cwm_p + Vector2(0, -26), 16,
		Color(0.96, 0.80, 0.62))
	c.draw_arc(cwm_p + Vector2(0, -30), 16, PI * 1.05,
		PI * 1.95, 18, Color(0.30, 0.22, 0.16), 8.0, true)
	for cwm_s in [-1.0, 1.0]:
		var cwm_eye: Vector2 = cwm_p \
			+ Vector2(cwm_s * 7.0, -26)
		c.draw_circle(cwm_eye, 6.0, Color(0.20, 0.34, 0.40))
		c.draw_arc(cwm_eye, 6.0, 0, TAU, 16, accent(), 3.0, true)
	# gear countdown bar along the bottom
	rrect(c, Rect2(center + Vector2(-168, 124),
		Vector2(336, 20)), 10, Color(0, 0, 0, 0.55))
	var cwm_frac: float = 1.0 \
		- fmod(time_alive, 4.2) / 4.2
	rrect(c, Rect2(center + Vector2(-164, 128),
		Vector2(328.0 * cwm_frac, 12)), 6, accent())
	rrect(c, cwm_panel, 30, Color(0, 0, 0, 0),
		Color(accent(), 0.6), 8)
