# River Path Drawing — draw a river channel from the spring to the lake.
# Every flow spends water from a limited reservoir; cracked earth in your
# channel drains extra. Water every star flower gate, gather gems, and
# reach the lake before the reservoir runs dry. Levels are generated
# around a guaranteed route, so every board is always solvable.
extends "res://scripts/core.gd"

var cols: int = 7
var rows: int = 9
var cell: float = 80.0
var origin := Vector2.ZERO
var spring := Vector2i(0, 4)
var lake := Vector2i(6, 4)
var route: Array = []        # guaranteed solution cells (Vector2i)
var cracks: Dictionary = {}  # Vector2i -> true
var rocks: Dictionary = {}   # Vector2i -> true
var gates: Array = []        # flower gate cells that must be watered
var gems: Array = []         # {cell, got}
var path: Array = []         # player's channel, starts at the spring
var reservoir: int = 30
var reservoir_max: int = 30
var par: int = 12
var attempts: int = 0
var gems_got: int = 0
var drawing: bool = false
var flowing: bool = false
var flow_t: float = 0.0     # cells travelled by the water front
var flow_checked: int = -1
var msg: String = ""
var msg_t: float = 0.0
var bot_idx: int = 0
var bot_t: int = 0

func game_config() -> Dictionary:
	return {
		"title": "River Path Drawing",
		"subtitle": "Draw the river. Wake the dry valley.",
		"howto": "Drag from the spring to draw a river channel, cell by cell, all the way to the lake. Drag back over your line to undo, or use the Undo and Clear buttons.\n\nPress FLOW to release the water. Each flow spends water from your reservoir — one unit per channel cell, and cracked earth in your channel drains 4 extra. Rocks cannot be crossed.\n\nYour river must pass through every ★ flower gate to win. Flow past ◆ gems to collect them. Short, clean channels leave more water for bonus points — but waste too many flows and the reservoir runs dry!",
		"hint": "Drag from the spring to the lake",
		"motif": "riverpath",
		"has_levels": true,
		"bg_top": Color(0.043, 0.208, 0.314), "bg_bot": Color(0.078, 0.376, 0.431),
		"accent": Color(0.208, 0.714, 0.910), "accent2": Color(1.0, 0.812, 0.302),
		"panel": Color(0.051, 0.184, 0.259, 0.94),
	}

# ---------------------------------------------------------------- layout
func _layout() -> void:
	var top := 272.0
	var bottom := H() - 285.0
	cell = minf((W() - 56.0) / float(cols), (bottom - top) / float(rows))
	origin = Vector2((W() - cell * cols) / 2.0, top + (bottom - top - cell * rows) / 2.0)

func _center(p: Vector2i) -> Vector2:
	return origin + Vector2((p.x + 0.5) * cell, (p.y + 0.5) * cell)

func _cell_at(pos: Vector2) -> Vector2i:
	var gx := int(floor((pos.x - origin.x) / cell))
	var gy := int(floor((pos.y - origin.y) / cell))
	if gx < 0 or gy < 0 or gx >= cols or gy >= rows:
		return Vector2i(-1, -1)
	return Vector2i(gx, gy)

func _button_rect(i: int) -> Rect2:
	# 0 undo, 1 clear, 2 flow
	var y := H() - 265.0
	if i == 0:
		return Rect2(26, y, 158, 92)
	if i == 1:
		return Rect2(200, y, 158, 92)
	return Rect2(374, y, W() - 400, 92)

# ---------------------------------------------------------------- setup
func reset_game() -> void:
	cols = mini(6 + level, 8)
	rows = mini(8 + level, 11)
	_layout()
	attempts = 0
	gems_got = 0
	drawing = false
	flowing = false
	flow_t = 0.0
	flow_checked = -1
	msg = ""
	msg_t = 0.0
	bot_idx = 0
	bot_t = 0
	_generate()

func _generate() -> void:
	var r := RandomNumberGenerator.new()
	r.seed = 9100 + level * 733
	spring = Vector2i(0, r.randi_range(2, rows - 3))
	lake = Vector2i(cols - 1, r.randi_range(1, rows - 2))
	route = _make_route(r)
	par = route.size() - 1
	var on_route := {}
	for p in route:
		on_route[p] = true
	# flower gates sit on the guaranteed route, so they are always reachable
	gates.clear()
	var gate_count := 1 if level < 3 else (2 if level < 6 else 3)
	for g in gate_count:
		var idx := int(float(route.size()) * float(g + 1) / float(gate_count + 1))
		idx = clampi(idx, 1, route.size() - 2)
		if not gates.has(route[idx]):
			gates.append(route[idx])
	# cracks and rocks never block the guaranteed route
	cracks.clear()
	rocks.clear()
	_scatter(r, cracks, mini(4 + level * 2, 20), on_route)
	_scatter(r, rocks, mini(2 + level, 9), on_route)
	# gems beside the route: collectable by a good channel
	gems.clear()
	var tries := 0
	while gems.size() < 5 and tries < 80:
		tries += 1
		var base: Vector2i = route[r.randi_range(1, route.size() - 2)]
		var d: Vector2i = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)][r.randi_range(0, 3)]
		var gp: Vector2i = base + d
		if gp.x < 0 or gp.y < 0 or gp.x >= cols or gp.y >= rows:
			continue
		if on_route.has(gp) or cracks.has(gp) or rocks.has(gp):
			continue
		var dup := false
		for gem in gems:
			if gem["cell"] == gp:
				dup = true
		if not dup:
			gems.append({"cell": gp, "got": false})
	var slack := maxi(9, 22 - level * 2)
	reservoir = par + slack
	reservoir_max = reservoir
	path = [spring]

func _scatter(r: RandomNumberGenerator, into: Dictionary, count: int, on_route: Dictionary) -> void:
	var tries := 0
	while into.size() < count and tries < 300:
		tries += 1
		var p := Vector2i(r.randi_range(0, cols - 1), r.randi_range(0, rows - 1))
		if on_route.has(p) or cracks.has(p) or rocks.has(p):
			continue
		into[p] = true

func _make_route(r: RandomNumberGenerator) -> Array:
	# biased random walk spring -> lake; retry until a tidy route appears
	for attempt in 80:
		var visited := {spring: true}
		var walk: Array = [spring]
		var pos := spring
		while pos != lake and walk.size() < cols * rows:
			var cands: Array = []
			var weights: Array = []
			var dirs: Array[Vector2i] = [Vector2i(1, 0), Vector2i(0, -1), Vector2i(0, 1), Vector2i(-1, 0)]
			for d in dirs:
				var np: Vector2i = pos + d
				if np.x < 0 or np.y < 0 or np.x >= cols or np.y >= rows:
					continue
				if visited.has(np):
					continue
				var wgt := 1
				if d.x > 0:
					wgt = 4
				elif d.y != 0 and signi(lake.y - pos.y) == d.y:
					wgt = 3
				cands.append(np)
				weights.append(wgt)
			if cands.is_empty():
				break
			var total := 0
			for wgt in weights:
				total += int(wgt)
			var pick := r.randi_range(0, total - 1)
			var chosen: Vector2i = cands[0]
			for i in cands.size():
				pick -= int(weights[i])
				if pick < 0:
					chosen = cands[i]
					break
			pos = chosen
			visited[pos] = true
			walk.append(pos)
		if pos == lake and walk.size() >= cols + 4 and walk.size() <= cols + rows + 7:
			return walk
	# fallback: column-by-column route, always valid
	var fallback: Array = [spring]
	var y := spring.y
	for x in range(1, cols):
		var target_y := lake.y if x == cols - 1 else clampi(y + r.randi_range(-1, 1), 0, rows - 1)
		while y != target_y:
			y += signi(target_y - y)
			fallback.append(Vector2i(x - 1, y))
		fallback.append(Vector2i(x, y))
	return fallback

func signi(v: int) -> int:
	return 1 if v > 0 else (-1 if v < 0 else 0)

# ---------------------------------------------------------------- play
func _path_cost() -> int:
	var cost := maxi(path.size() - 1, 0)
	for p in path:
		if cracks.has(p):
			cost += 4
	return cost

func _gates_watered() -> int:
	var n := 0
	for g in gates:
		if path.has(g):
			n += 1
	return n

func _say(text: String) -> void:
	msg = text
	msg_t = 2.6

func press(pos: Vector2) -> void:
	if flowing:
		return
	for i in 3:
		if _button_rect(i).grow(6.0).has_point(pos):
			if i == 0:
				if path.size() > 1:
					path.pop_back()
					sfx("tap", 0.9)
			elif i == 1:
				path = [spring]
				sfx("tap", 0.75)
				_say("Channel cleared. Draw again!")
			else:
				_start_flow()
			return
	var cp := _cell_at(pos)
	if cp.x < 0:
		return
	drawing = true
	_try_extend(cp, true)

func drag(pos: Vector2, _rel: Vector2) -> void:
	if not drawing or flowing:
		return
	var cp := _cell_at(pos)
	if cp.x < 0:
		return
	var guard := 0
	while path[path.size() - 1] != cp and guard < 40:
		guard += 1
		var end: Vector2i = path[path.size() - 1]
		var step := Vector2i(signi(cp.x - end.x), 0)
		if abs(cp.y - end.y) > abs(cp.x - end.x):
			step = Vector2i(0, signi(cp.y - end.y))
		if not _try_extend(end + step, false):
			# try the other axis before giving up
			var alt := Vector2i(0, signi(cp.y - end.y)) if step.x != 0 else Vector2i(signi(cp.x - end.x), 0)
			if alt == Vector2i.ZERO or not _try_extend(end + alt, false):
				break

func release(_pos: Vector2) -> void:
	drawing = false

func _try_extend(cp: Vector2i, from_press: bool) -> bool:
	if cp.x < 0 or cp.y < 0 or cp.x >= cols or cp.y >= rows:
		return false
	if rocks.has(cp):
		if from_press:
			_say("A rock blocks the river there.")
			sfx("fail", 1.25)
		return false
	var idx := path.find(cp)
	if idx >= 0:
		if idx < path.size() - 1:
			path.resize(idx + 1)  # drag back to undo the tail
			sfx("tap", 0.85)
		return true
	var end: Vector2i = path[path.size() - 1]
	if abs(cp.x - end.x) + abs(cp.y - end.y) != 1:
		if from_press:
			_say("Draw from the glowing end of your channel.")
		return false
	path.append(cp)
	sfx("tap", 1.0 + mini(path.size(), 20) * 0.02)
	if cracks.has(cp):
		_say("Cracked earth! This cell drains +4 water.")
		sfx("hit", 0.9)
		burst(_center(cp), Color(0.62, 0.44, 0.26), 8, 160.0)
	elif cp == lake:
		_say("Lake reached — press FLOW!")
		sfx("success", 1.15)
	elif gates.has(cp):
		_say("★ Flower gate in the channel!")
		sfx("collect", 1.2)
	return true

func _start_flow() -> void:
	if path.size() < 2:
		_say("Draw a channel first, then press FLOW.")
		sfx("fail", 1.2)
		return
	var cost := _path_cost()
	if cost > reservoir:
		_say("Not enough water: flow costs %d, reservoir holds %d." % [cost, reservoir])
		sfx("fail", 1.1)
		return
	reservoir -= cost
	attempts += 1
	flowing = true
	flow_t = 0.0
	flow_checked = -1
	sfx("shoot", 0.8)
	_say("Water flowing…")

func tick_game(delta: float) -> void:
	if msg_t > 0.0:
		msg_t -= delta
	if not flowing:
		return
	flow_t += delta * 5.2
	var upto := mini(int(flow_t), path.size() - 1)
	while flow_checked < upto:
		flow_checked += 1
		_flow_reaches(path[flow_checked])
	if flow_t >= float(path.size() - 1) and state == ST_PLAYING:
		_finish_flow()

func _flow_reaches(cp: Vector2i) -> void:
	if cracks.has(cp):
		burst(_center(cp), Color(0.55, 0.38, 0.20), 12, 190.0)
		do_shake(3.0)
		sfx("hit", 0.8)
	for gem in gems:
		if bool(gem["got"]):
			continue
		var gp: Vector2i = gem["cell"]
		if abs(gp.x - cp.x) <= 1 and abs(gp.y - cp.y) <= 1:
			gem["got"] = true
			gems_got += 1
			add_score(150, _center(gp) + Vector2(0, -cell * 0.5), accent2())
			burst(_center(gp), Color(0.35, 0.95, 0.85), 16, 240.0)
			sfx("collect", 1.25)
	if gates.has(cp):
		burst(_center(cp), Color(1.0, 0.55, 0.75), 18, 250.0)
		sfx("pop", 1.2)

func _finish_flow() -> void:
	flowing = false
	var reached: bool = path[path.size() - 1] == lake
	var gates_ok := _gates_watered() >= gates.size()
	if reached and gates_ok:
		var efficiency := maxi(0, par + 4 - (path.size() - 1)) * 40
		var bonus := 500 + reservoir * 20 + efficiency
		add_score(bonus, Vector2(W() / 2, 240), accent2())
		game_over(true, "The valley blooms! %d flow%s, %d/%d gems, %d water to spare." % [
			attempts, "" if attempts == 1 else "s", gems_got, gems.size(), reservoir])
		return
	do_shake(7.0)
	buzz(60)
	sfx("fail", 0.95)
	if reached:
		_say("The lake needs every ★ flower gate watered first.")
	else:
		_say("The river dried up short of the lake.")
	if reservoir < _cheapest_win_cost():
		game_over(false, "The reservoir is dry. The lake stays a dream — this time.")

func _cheapest_win_cost() -> int:
	# Dijkstra over (cell, gates-watered mask): true minimum reservoir
	# needed for a winning channel, so a dry reservoir always ends the
	# game instead of soft-locking (Patch Pass 2).
	var full_mask := (1 << gates.size()) - 1
	var dist := {}
	var start_mask := 0
	for gi in gates.size():
		if gates[gi] == spring:
			start_mask |= 1 << gi
	dist[[spring, start_mask]] = 0
	var frontier: Array = [[0, spring, start_mask]]
	while not frontier.is_empty():
		var bi := 0
		for i in frontier.size():
			if int(frontier[i][0]) < int(frontier[bi][0]):
				bi = i
		var cur: Array = frontier[bi]
		frontier.remove_at(bi)
		var cost: int = int(cur[0])
		var cell_p: Vector2i = cur[1]
		var mask: int = int(cur[2])
		if cost > int(dist.get([cell_p, mask], 1 << 30)):
			continue
		if cell_p == lake and mask == full_mask:
			return cost
		for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var np: Vector2i = cell_p + d
			if np.x < 0 or np.y < 0 or np.x >= cols or np.y >= rows:
				continue
			if rocks.has(np):
				continue
			var nmask := mask
			for gi in gates.size():
				if gates[gi] == np:
					nmask |= 1 << gi
			var ncost := cost + 1 + (4 if cracks.has(np) else 0)
			if ncost < int(dist.get([np, nmask], 1 << 30)):
				dist[[np, nmask]] = ncost
				frontier.append([ncost, np, nmask])
	return 1 << 30

func hud_text() -> String:
	return "Lv%d Water %d ◆%d/%d" % [level, reservoir, gems_got, gems.size()]

# ---------------------------------------------------------------- drawing
func _draw_flower(c: Control, center: Vector2, r: float, petal: Color) -> void:
	for k in 5:
		var a := -PI / 2.0 + float(k) * TAU / 5.0
		c.draw_circle(center + Vector2(cos(a), sin(a)) * r * 0.58, r * 0.52, petal)
	c.draw_circle(center, r * 0.42, Color(1.0, 0.85, 0.35))

func draw_game(c: Control) -> void:
	_layout()
	var w := W()
	dtext(c, "Draw spring → lake. Water every ★ gate.", Vector2(w / 2, 138), 30, Color.WHITE, false)
	dtext(c, "◆ gems bonus  •  cracked earth drains +4", Vector2(w / 2, 172), 30,
		Color(1, 1, 1, 0.85), false)
	# reservoir bar
	var bar := Rect2(40, 196, w - 80, 34)
	rrect(c, bar, 17, Color(0, 0, 0, 0.35))
	var frac := clampf(float(reservoir) / float(maxi(reservoir_max, 1)), 0.0, 1.0)
	if frac > 0.01:
		rrect(c, Rect2(bar.position, Vector2(bar.size.x * frac, bar.size.y)), 17,
			accent() if frac > 0.3 else Color(0.95, 0.55, 0.30))
	rrect(c, Rect2(bar.get_center() - Vector2(215, 16), Vector2(430, 32)), 16, Color(0, 0, 0, 0.45))
	dtext(c, "Water %d    •    Flow cost %d" % [reservoir, _path_cost()], bar.get_center(), 30, Color.WHITE)
	var status := msg if msg_t > 0.0 else "Channel %d cells  •  ★ gates %d/%d  •  ◆ gems %d/%d" % [
		path.size() - 1, _gates_watered(), gates.size(), gems_got, gems.size()]
	dtext(c, status, Vector2(w / 2, 248), 28 if status.length() <= 48 else 25, accent2(), false)
	# board
	var board := Rect2(origin - Vector2(10, 10), Vector2(cell * cols + 20, cell * rows + 20))
	rrect(c, board, 22, Color(0.42, 0.30, 0.17), Color(0.28, 0.19, 0.10), 3)
	for gy in rows:
		for gx in cols:
			var p := Vector2i(gx, gy)
			var rect := Rect2(origin + Vector2(gx * cell + 2, gy * cell + 2),
				Vector2(cell - 4, cell - 4))
			var sand := Color(0.93, 0.80, 0.58) if (gx + gy) % 2 == 0 else Color(0.89, 0.75, 0.52)
			rrect(c, rect, 10, sand)
			for k in 3:
				var vx := fposmod(sin(float(gx * 37 + gy * 91 + k * 17)) * 43758.5453, 1.0)
				var vy := fposmod(sin(float(gx * 53 + gy * 29 + k * 41)) * 24634.6345, 1.0)
				c.draw_circle(rect.position + Vector2(vx, vy) * rect.size, 2.6,
					Color(0.72, 0.56, 0.36, 0.6))
			if cracks.has(p):
				_draw_crack(c, _center(p))
			if rocks.has(p):
				_draw_rock(c, _center(p))
	# gems and gates under the channel
	for gem in gems:
		var gp: Vector2i = gem["cell"]
		if bool(gem["got"]):
			_draw_flower(c, _center(gp), cell * 0.26, Color(0.65, 0.95, 0.70))
		else:
			var gc := _center(gp) + Vector2(0, sin(time_alive * 3.2 + float(gp.x + gp.y)) * 3.0)
			var gr := cell * 0.24
			c.draw_polygon(PackedVector2Array([gc + Vector2(0, -gr), gc + Vector2(gr * 0.75, 0),
				gc + Vector2(0, gr), gc + Vector2(-gr * 0.75, 0)]),
				PackedColorArray([Color(0.20, 0.88, 0.78)]))
			c.draw_polygon(PackedVector2Array([gc + Vector2(0, -gr), gc + Vector2(gr * 0.75, 0),
				gc + Vector2(-gr * 0.75, 0)]), PackedColorArray([Color(0.65, 0.98, 0.92)]))
	for g in gates:
		var gc2 := _center(g)
		var watered: bool = path.has(g)
		c.draw_arc(gc2, cell * 0.42, 0, TAU, 40,
			Color(1.0, 0.82, 0.30, 0.95) if watered else Color(1.0, 0.82, 0.30, 0.45), 4.0, true)
		_draw_flower(c, gc2, cell * 0.30,
			Color(1.0, 0.48, 0.70) if watered else Color(0.92, 0.72, 0.78))
		c.draw_polygon(star_points(gc2 + Vector2(cell * 0.30, -cell * 0.30), cell * 0.15, cell * 0.07),
			PackedColorArray([accent2()]))
	_draw_channel(c)
	_draw_spring(c)
	_draw_lake(c)
	_draw_buttons(c)

func _draw_crack(c: Control, center: Vector2) -> void:
	var r := cell * 0.42
	c.draw_circle(center, r * 0.92, Color(0.78, 0.62, 0.40))
	var pts := PackedVector2Array()
	var offsets := [Vector2(-1, -0.55), Vector2(-0.45, -0.15), Vector2(-0.62, 0.30),
		Vector2(-0.05, 0.12), Vector2(0.30, 0.52), Vector2(0.72, 0.28), Vector2(1, 0.62)]
	for o in offsets:
		pts.append(center + (o as Vector2) * r)
	c.draw_polyline(pts, Color(0.34, 0.22, 0.12), 5.0, true)
	c.draw_line(center + Vector2(-0.05, 0.12) * r, center + Vector2(0.18, -0.55) * r,
		Color(0.34, 0.22, 0.12), 4.0, true)
	c.draw_line(center + Vector2(-0.45, -0.15) * r, center + Vector2(-0.85, 0.45) * r,
		Color(0.34, 0.22, 0.12), 4.0, true)

func _draw_rock(c: Control, center: Vector2) -> void:
	var r := cell * 0.40
	var pts := PackedVector2Array()
	var shape := [Vector2(-0.9, 0.55), Vector2(-0.75, -0.25), Vector2(-0.25, -0.85),
		Vector2(0.45, -0.70), Vector2(0.9, -0.05), Vector2(0.75, 0.60)]
	for o in shape:
		pts.append(center + (o as Vector2) * r)
	c.draw_polygon(pts, PackedColorArray([Color(0.52, 0.54, 0.58)]))
	c.draw_polygon(PackedVector2Array([center + Vector2(-0.25, -0.85) * r,
		center + Vector2(0.45, -0.70) * r, center + Vector2(0.10, -0.05) * r,
		center + Vector2(-0.45, -0.10) * r]), PackedColorArray([Color(0.68, 0.70, 0.74)]))
	c.draw_line(center + Vector2(-0.45, 0.30) * r, center + Vector2(0.35, 0.42) * r,
		Color(0.38, 0.40, 0.44), 4.0, true)

func _channel_points(upto: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	var whole := mini(int(floor(upto)), path.size() - 1)
	for i in whole + 1:
		pts.append(_center(path[i]))
	if whole < path.size() - 1:
		var t := upto - float(whole)
		pts.append(_center(path[whole]).lerp(_center(path[whole + 1]), t))
	return pts

func _draw_channel(c: Control) -> void:
	if path.size() >= 2:
		var pts := _channel_points(float(path.size() - 1))
		c.draw_polyline(pts, Color(0.45, 0.31, 0.17), cell * 0.54, true)
		c.draw_polyline(pts, Color(0.58, 0.42, 0.24), cell * 0.38, true)
		for p in pts:
			c.draw_circle(p, cell * 0.19, Color(0.58, 0.42, 0.24))
	if flowing and path.size() >= 2:
		var wpts := _channel_points(flow_t)
		c.draw_polyline(wpts, accent().darkened(0.12), cell * 0.42, true)
		c.draw_polyline(wpts, accent().lightened(0.18), cell * 0.26, true)
		for p in wpts:
			c.draw_circle(p, cell * 0.13, Color(0.75, 0.94, 1.0))
		var head: Vector2 = wpts[wpts.size() - 1]
		c.draw_circle(head, cell * 0.24, Color(0.85, 0.97, 1.0, 0.9))
		c.draw_arc(head, cell * (0.30 + 0.08 * sin(time_alive * 9.0)), 0, TAU, 32,
			Color(1, 1, 1, 0.8), 4.0, true)
	elif path.size() >= 1:
		# glowing channel end invites the next drag
		var end: Vector2 = _center(path[path.size() - 1])
		var pulse := 0.36 + 0.07 * sin(time_alive * 5.0)
		c.draw_arc(end, cell * pulse, 0, TAU, 36, Color(1, 1, 1, 0.9), 5.0, true)
		c.draw_circle(end, cell * 0.12, Color.WHITE)

func _draw_spring(c: Control) -> void:
	var sc := _center(spring)
	for off in [Vector2(-0.38, 0.30), Vector2(0.38, 0.34), Vector2(0.30, -0.38)]:
		_draw_rock_at(c, sc + (off as Vector2) * cell, cell * 0.20)
	c.draw_circle(sc, cell * 0.40, accent().darkened(0.15))
	c.draw_circle(sc, cell * 0.31, accent().lightened(0.15))
	for k in 3:
		var rr := cell * (0.14 + 0.09 * k) + sin(time_alive * 3.4 - float(k)) * 2.0
		c.draw_arc(sc, rr, 0.4, PI - 0.4, 24, Color(1, 1, 1, 0.75), 3.5, true)
	# reeds
	for k in 3:
		var bx := sc.x - cell * 0.42 + float(k) * cell * 0.14
		var sway := sin(time_alive * 2.2 + float(k) * 1.4) * 5.0
		c.draw_line(Vector2(bx, sc.y + cell * 0.34), Vector2(bx + sway, sc.y - cell * 0.30),
			Color(0.30, 0.75, 0.40), 5.0, true)

func _draw_rock_at(c: Control, center: Vector2, r: float) -> void:
	c.draw_circle(center, r, Color(0.55, 0.57, 0.61))
	c.draw_circle(center + Vector2(-r * 0.3, -r * 0.3), r * 0.45, Color(0.72, 0.74, 0.78))

func _draw_lake(c: Control) -> void:
	var lc := _center(lake)
	var reached: bool = path.size() > 1 and path[path.size() - 1] == lake
	if reached:
		c.draw_arc(lc, cell * 0.48, 0, TAU, 44, accent2(), 5.0, true)
	# ellipse lake
	var pts := PackedVector2Array()
	for k in 36:
		var a := float(k) / 36.0 * TAU
		pts.append(lc + Vector2(cos(a) * cell * 0.46, sin(a) * cell * 0.38))
	c.draw_polygon(pts, PackedColorArray([accent().darkened(0.18)]))
	var pts2 := PackedVector2Array()
	for k in 36:
		var a2 := float(k) / 36.0 * TAU
		pts2.append(lc + Vector2(cos(a2) * cell * 0.37, sin(a2) * cell * 0.29))
	c.draw_polygon(pts2, PackedColorArray([accent().lightened(0.10)]))
	for k in 2:
		var wy := lc.y - cell * 0.12 + float(k) * cell * 0.24
		var wave := PackedVector2Array()
		for j in 13:
			var t := float(j) / 12.0
			wave.append(Vector2(lc.x - cell * 0.28 + t * cell * 0.56,
				wy + sin(t * PI * 3.0 + time_alive * 3.6 + float(k) * 2.0) * 3.5))
		c.draw_polyline(wave, Color(1, 1, 1, 0.8), 3.5, true)
	_draw_flower(c, lc + Vector2(cell * 0.34, cell * 0.36), cell * 0.16, Color(1.0, 0.62, 0.80))

func _draw_buttons(c: Control) -> void:
	var labels := ["↩ Undo", "Clear", "FLOW  →"]
	var cols_btn: Array[Color] = [Color(0.30, 0.45, 0.62), Color(0.72, 0.34, 0.32),
		Color(0.12, 0.62, 0.42)]
	for i in 3:
		var rect := _button_rect(i)
		var colr: Color = cols_btn[i]
		if i == 2 and (path.size() < 2 or _path_cost() > reservoir or flowing):
			colr = Color(0.38, 0.44, 0.48)
		rrect(c, Rect2(rect.position + Vector2(0, 6), rect.size), 24, Color(0, 0, 0, 0.30))
		rrect(c, rect, 24, colr, Color(1, 1, 1, 0.55), 3)
		rrect(c, Rect2(rect.position + Vector2(10, 8), Vector2(rect.size.x - 20, 26)), 13,
			Color(1, 1, 1, 0.22))
		dtext(c, labels[i], rect.get_center() + Vector2(0, 4), 40 if i == 2 else 32, Color.WHITE)

func selftest_step(_i: int) -> void:
	bot_t += 1
	if flowing or bot_t % 3 != 0:
		return
	if bot_idx < route.size():
		var target := _center(route[bot_idx])
		if bot_idx == 0:
			press(target)
		else:
			drag(target, target - _center(route[bot_idx - 1]))
		bot_idx += 1
	elif bot_idx == route.size():
		release(_center(lake))
		press(_button_rect(2).get_center())
		bot_idx += 1

# Menu motif (extracted verbatim from core draw_menu_art, "riverpath" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	# dry valley board, winding river from spring rocks to the lake
	rrect(c, Rect2(center + Vector2(-106, -80), Vector2(212, 160)), 20,
		Color(0.93, 0.80, 0.58), Color(1, 1, 1, 0.55), 3)
	for k in 3:
		var crack_p := center + Vector2(-66 + k * 58, 52 - (k % 2) * 96)
		c.draw_line(crack_p + Vector2(-18, -8), crack_p + Vector2(-4, 2),
			Color(0.40, 0.27, 0.14), 4.0, true)
		c.draw_line(crack_p + Vector2(-4, 2), crack_p + Vector2(10, -6),
			Color(0.40, 0.27, 0.14), 4.0, true)
		c.draw_line(crack_p + Vector2(-4, 2), crack_p + Vector2(6, 14),
			Color(0.40, 0.27, 0.14), 4.0, true)
	var river := PackedVector2Array()
	for k in 25:
		var t := float(k) / 24.0
		river.append(center + Vector2(-88 + t * 150.0,
			-34.0 + sin(t * PI * 2.1) * 34.0 + t * 40.0))
	c.draw_polyline(river, Color(0.45, 0.31, 0.17), 40.0, true)
	c.draw_polyline(river, accent(), 30.0, true)
	c.draw_polyline(river, accent().lightened(0.35), 13.0, true)
	for off in [Vector2(-96, -58), Vector2(-78, -14), Vector2(-100, -28)]:
		c.draw_circle(center + off, 15, Color(0.55, 0.57, 0.61))
		c.draw_circle(center + off + Vector2(-5, -5), 7, Color(0.74, 0.76, 0.80))
	c.draw_circle(center + Vector2(-88, -34), 19, accent().lightened(0.20))
	var lake_pts := PackedVector2Array()
	for k in 32:
		var a := float(k) / 32.0 * TAU
		lake_pts.append(center + Vector2(74, 22) + Vector2(cos(a) * 34.0, sin(a) * 27.0))
	c.draw_polygon(lake_pts, PackedColorArray([accent()]))
	c.draw_arc(center + Vector2(74, 22), 20, 0.4, PI - 0.4, 20, Color(1, 1, 1, 0.85), 4.0, true)
	for k in 5:
		var fa := -PI / 2.0 + float(k) * TAU / 5.0
		c.draw_circle(center + Vector2(-6, 44) + Vector2(cos(fa), sin(fa)) * 13.0, 11,
			Color(1.0, 0.48, 0.70))
	c.draw_circle(center + Vector2(-6, 44), 9, accent2())
	c.draw_polygon(star_points(center + Vector2(30, -58), 20, 9),
		PackedColorArray([accent2()]))
