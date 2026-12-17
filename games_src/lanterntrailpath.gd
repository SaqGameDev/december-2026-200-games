# Lantern Trail Path — dusk in the garden, and every lantern is
# burning down. Draw one continuous trail of light that passes
# through every lantern before its flame dies: each lantern has its
# own burn-out timer, staggered so they gutter out one by one, and
# the shrinking flame and ring show how long each has left. The
# trail burns lamp oil as it grows, ponds block it outright, and
# wind gusts erase any part of the trail left inside their swirl.
# A lantern that burns out costs a heart and goes dark until the
# trail relights it. Connect them all and the light runs the trail.
extends "res://scripts/core.gd"

var lanterns: Array = []     # {pos, timer, total, burnt, scored, conn, col}
var segments: Array = []     # Array of Array[Vector2], one trail (wind may split it)
var route: Array = []        # reference order of lantern centres (solvable)
var route_len: float = 0.0
var ponds: Array = []        # {pos, rx, ry}
var winds: Array = []        # {pos, r}
var hearts: int = 3
var oil_total: float = 2000.0
var drawing: bool = false
var active_seg: int = -1
var last_drag := Vector2.ZERO
var wind_t: float = 8.0
var wind_cycle: float = 8.0
var win_t: float = -1.0
var win_bonus: int = 0
var win_popup_done: bool = false
var hint_idx: int = -1
var hint_t: float = 0.0
var splash_pos := Vector2.ZERO
var splash_t: float = 0.0
var block_msg_t: float = 0.0
var msg: String = ""
var msg_t: float = 0.0
var bot_t: int = 0
var bot_dist: float = 0.0
var bot_started: bool = false

var lantern_cols: Array[Color] = [Color(1.0, 0.62, 0.30),
	Color(1.0, 0.45, 0.55), Color(1.0, 0.80, 0.35),
	Color(0.55, 0.90, 0.85), Color(0.78, 0.62, 1.0),
	Color(1.0, 0.55, 0.40)]

func game_config() -> Dictionary:
	return {
		"title": "Lantern Trail Path",
		"subtitle": "Connect every lantern before it dies.",
		"howto": "Every lantern in the garden is burning down on its own timer — watch the shrinking flames, the rings and the seconds under each lantern. Press on a lantern and drag to draw one continuous trail of light through every lantern, in any order. A lantern the trail touches is safe; when all are connected, the light runs the trail.\n\nThe trail burns lamp oil as it grows, so wandering wastes it. Ponds block the trail outright, and wind swirls gust every few seconds, erasing any trail left inside them — route around both, or reconnect the gap from a trail end. UNDO takes back the last stretch, CLEAR starts the trail over, and HINT (−30) marks the lantern that dies first — but the timers never stop.\n\nA lantern that burns out costs a heart and goes dark until your trail relights it. Lose all three hearts and the garden goes dark.",
		"hint": "Connect lanterns before dark",
		"motif": "lanterntrail",
		"has_levels": true,
		"bg_top": Color(0.043, 0.078, 0.165), "bg_bot": Color(0.027, 0.106, 0.110),
		"accent": Color(1.0, 0.722, 0.302), "accent2": Color(0.373, 0.910, 0.831),
		"panel": Color(0.039, 0.090, 0.141, 0.94),
	}

# ---------------------------------------------------------------- layout
func _board_rect() -> Rect2:
	return Rect2(36, 198, base_w() - 72, 764)

func _info_rect() -> Rect2:
	return Rect2(36, 128, base_w() - 72, 54)

func _button_rect(i: int) -> Rect2:
	var y := 978.0
	if i == 0:
		return Rect2(26, y, 196, 92)
	if i == 1:
		return Rect2(238, y, 196, 92)
	return Rect2(450, y, base_w() - 476, 92)

func _say(text: String) -> void:
	msg = text
	msg_t = 2.8

func _lantern_popup_pos(l: Dictionary) -> Vector2:
	var pos: Vector2 = l["pos"]
	var y := pos.y - 92.0 if pos.y > 470.0 else pos.y + 184.0
	return Vector2(clampf(pos.x, 110.0, base_w() - 110.0),
		clampf(y, 250.0, 920.0))

func _clamp_popup(p: Vector2) -> Vector2:
	return Vector2(clampf(p.x, 110.0, base_w() - 110.0),
		clampf(p.y, 240.0, 920.0))

# ---------------------------------------------------------------- geometry
func _seg_dist(p: Vector2, a: Vector2, b: Vector2) -> float:
	var ab := b - a
	var len2 := ab.length_squared()
	if len2 <= 0.001:
		return p.distance_to(a)
	var t := clampf((p - a).dot(ab) / len2, 0.0, 1.0)
	return p.distance_to(a + ab * t)

func _oil_used() -> float:
	var total := 0.0
	for seg in segments:
		var pts: Array = seg
		for i in range(pts.size() - 1):
			total += (pts[i] as Vector2).distance_to(pts[i + 1])
	return total

func _main_segments() -> Dictionary:
	# segments linked to segment 0 by touching endpoints/points form
	# the one continuous trail; wind-split pieces are not connected
	# until the player draws a bridge back to them
	var main := {}
	if segments.is_empty():
		return main
	main[0] = true
	var changed := true
	while changed:
		changed = false
		for i in segments.size():
			if main.has(i):
				continue
			for j in main.keys():
				if _segments_touch(segments[i], segments[j]):
					main[i] = true
					changed = true
					break
	return main

func _segments_touch(a: Array, b: Array) -> bool:
	if a.is_empty() or b.is_empty():
		return false
	for endp in [a[0], a[a.size() - 1]]:
		var e: Vector2 = endp
		for p in b:
			if e.distance_to(p) < 38.0:
				return true
	for endp2 in [b[0], b[b.size() - 1]]:
		var e2: Vector2 = endp2
		for p2 in a:
			if e2.distance_to(p2) < 38.0:
				return true
	return false

func _lantern_on_main(idx: int, main: Dictionary) -> bool:
	var pos: Vector2 = lanterns[idx]["pos"]
	for i in main.keys():
		var pts: Array = segments[i]
		for k in pts.size():
			if pos.distance_to(pts[k]) < 64.0:
				return true
			if k > 0 and _seg_dist(pos, pts[k - 1], pts[k]) < 64.0:
				return true
	return false

func _connected_count() -> int:
	var n := 0
	for l in lanterns:
		if bool(l["conn"]):
			n += 1
	return n

func _recompute(award: bool) -> void:
	var main := _main_segments()
	for i in lanterns.size():
		var l: Dictionary = lanterns[i]
		var conn := _lantern_on_main(i, main)
		l["conn"] = conn
		if conn and bool(l["burnt"]):
			l["burnt"] = false
			l["timer"] = maxf(float(l["timer"]), 10.0)
			popup(_clamp_popup((l["pos"] as Vector2)
				+ Vector2(0, 92)), "RELIT!", accent())
			burst(l["pos"], accent(), 20, 260.0)
			sfx("success", 1.1)
			_say("Relit — but the heart is gone.")
		if conn and award and not bool(l["scored"]):
			l["scored"] = true
			add_score(40, _lantern_popup_pos(l), accent())
			burst(l["pos"], lantern_cols[int(l["col"])
				% lantern_cols.size()], 14, 220.0)
			sfx("collect", 0.95 + float(_connected_count()) * 0.05)
			buzz(14)
	if win_t < 0.0 and state == ST_PLAYING and not lanterns.is_empty() \
			and _connected_count() >= lanterns.size():
		win_t = 0.0
		drawing = false
		win_bonus = int(maxf(oil_total - _oil_used(), 0.0) / 12.0) \
			+ hearts * 100
		add_score(win_bonus)
		sfx("success", 1.25)
		buzz(40)

# ---------------------------------------------------------------- setup
func reset_game() -> void:
	hearts = 3
	segments.clear()
	drawing = false
	active_seg = -1
	win_t = -1.0
	win_bonus = 0
	win_popup_done = false
	hint_idx = -1
	hint_t = 0.0
	splash_t = 0.0
	block_msg_t = 0.0
	msg = ""
	msg_t = 0.0
	bot_t = 0
	bot_dist = 0.0
	bot_started = false
	wind_cycle = clampf(8.6 - float(level) * 0.4, 6.0, 8.2)
	wind_t = wind_cycle
	_generate()
	_recompute(false)

func _generate() -> void:
	var n := mini(5 + level, 10)
	var min_dist := clampf(185.0 - float(level) * 7.0, 138.0, 178.0)
	var positions: Array = []
	# stratified jittered grid first, so lanterns spread over the
	# whole garden instead of clustering in one corner
	var cells: Array = []
	for cell_y in [350.0, 500.0, 650.0, 800.0]:
		for cell_x in [140.0, 360.0, 580.0]:
			cells.append(Vector2(cell_x + rng.randf_range(-52, 52),
				cell_y + rng.randf_range(-44, 44)))
	cells.shuffle()
	for pass_i in 2:
		var need := min_dist * (0.92 if pass_i == 0 else 0.76)
		for cand in cells:
			if positions.size() >= n:
				break
			var okc := true
			for q in positions:
				if (cand as Vector2).distance_to(q) < need:
					okc = false
					break
			if okc and not positions.has(cand):
				positions.append(cand)
	var attempts := 0
	while positions.size() < n and attempts < 900:
		attempts += 1
		var p := Vector2(rng.randf_range(112, base_w() - 112),
			rng.randf_range(322, 820))
		var ok := true
		for q in positions:
			if p.distance_to(q) < min_dist:
				ok = false
				break
		if ok:
			positions.append(p)
	# fallback grid spots if rejection sampling ran dry
	var grid := [Vector2(140, 340), Vector2(360, 320), Vector2(580, 340),
		Vector2(150, 560), Vector2(570, 560), Vector2(360, 590),
		Vector2(140, 800), Vector2(360, 820), Vector2(580, 800),
		Vector2(360, 430)]
	var gi := 0
	while positions.size() < n and gi < grid.size():
		var gp: Vector2 = grid[gi]
		gi += 1
		var ok2 := true
		for q2 in positions:
			if gp.distance_to(q2) < 120.0:
				ok2 = false
				break
		if ok2:
			positions.append(gp)
	# reference route: greedy nearest-neighbour from the top-left
	# lantern. Timers and oil are budgeted from this route, so a
	# completable solution always exists.
	var remaining := positions.duplicate()
	var start_idx := 0
	var best_d := 1e9
	for i in remaining.size():
		var d := (remaining[i] as Vector2).distance_to(Vector2(110, 320))
		if d < best_d:
			best_d = d
			start_idx = i
	route.clear()
	var cur: Vector2 = remaining[start_idx]
	remaining.remove_at(start_idx)
	route.append(cur)
	while not remaining.is_empty():
		var bi := 0
		var bd := 1e9
		for i in remaining.size():
			var d2 := cur.distance_to(remaining[i])
			if d2 < bd:
				bd = d2
				bi = i
		cur = remaining[bi]
		remaining.remove_at(bi)
		route.append(cur)
	route_len = 0.0
	for i in range(route.size() - 1):
		route_len += (route[i] as Vector2).distance_to(route[i + 1])
	oil_total = route_len * 1.5 + 340.0
	# staggered burn-out timers along the reference route
	var slack := clampf(22.0 - float(level) * 1.5, 10.5, 20.5)
	var draw_speed := 170.0 + float(level) * 12.0
	lanterns.clear()
	var cum := 0.0
	for i in route.size():
		if i > 0:
			cum += (route[i - 1] as Vector2).distance_to(route[i])
		var total := slack + cum / draw_speed
		lanterns.append({"pos": route[i], "timer": total,
			"total": total, "burnt": false, "scored": false,
			"conn": false, "col": i % lantern_cols.size()})
	_place_obstacles()

func _place_obstacles() -> void:
	ponds.clear()
	winds.clear()
	var pond_n := mini(1 + (level - 1) / 2, 3)
	var wind_n := mini(1 + (level - 1) / 2, 3)
	var placed: Array = []
	# shuffled candidate grid, so a legal spot is found whenever
	# one exists; clearances keep the reference route drawable
	var candidates: Array = []
	var gy := 330.0
	while gy <= 800.0:
		var gx := 130.0
		while gx <= base_w() - 130.0:
			candidates.append(Vector2(gx, gy))
			gx += 46.0
		gy += 47.0
	candidates.shuffle()
	for kind in 2:
		var want := pond_n if kind == 0 else wind_n
		var made := 0
		for cand in candidates:
			if made >= want:
				break
			var p: Vector2 = cand
			var ok := true
			for l in lanterns:
				if p.distance_to(l["pos"]) < 128.0:
					ok = false
					break
			if ok:
				for i in range(route.size() - 1):
					if _seg_dist(p, route[i], route[i + 1]) < 104.0:
						ok = false
						break
			if ok:
				for q in placed:
					if p.distance_to(q) < 150.0:
						ok = false
						break
			if not ok:
				continue
			placed.append(p)
			if kind == 0:
				ponds.append({"pos": p,
					"rx": rng.randf_range(78, 94),
					"ry": rng.randf_range(52, 64)})
			else:
				winds.append({"pos": p, "r": rng.randf_range(72, 86)})
			made += 1

# ---------------------------------------------------------------- play
func press(pos: Vector2) -> void:
	pos -= _scene_off()  # Patch Pass 4 viewport
	for i in 3:
		if _button_rect(i).grow(4.0).has_point(pos):
			match i:
				0: _undo()
				1: _clear_trail()
				2: _use_hint()
			return
	if state != ST_PLAYING or win_t >= 0.0:
		return
	if segments.is_empty():
		var bi := -1
		var bd := 92.0
		for i in lanterns.size():
			var d := pos.distance_to(lanterns[i]["pos"])
			if d < bd:
				bd = d
				bi = i
		if bi < 0:
			_say("Start the trail on a lantern.")
			sfx("fail", 1.2)
			return
		segments.append([lanterns[bi]["pos"]])
		active_seg = 0
		drawing = true
		last_drag = lanterns[bi]["pos"]
		sfx("tap", 1.15)
		_recompute(true)
		if pos.distance_to(last_drag) > 24.0:
			_extend_to(pos)
		return
	# resume from the nearest trail end (either end of any piece)
	var best_seg := -1
	var best_end := 0
	var best_d := 84.0
	for i in segments.size():
		var pts: Array = segments[i]
		if pts.is_empty():
			continue
		var d0 := pos.distance_to(pts[0])
		if d0 < best_d:
			best_d = d0
			best_seg = i
			best_end = 0
		var d1 := pos.distance_to(pts[pts.size() - 1])
		if d1 < best_d:
			best_d = d1
			best_seg = i
			best_end = 1
	if best_seg < 0:
		_say("Continue from a glowing trail end.")
		sfx("fail", 1.2)
		return
	if best_end == 0 and (segments[best_seg] as Array).size() > 1:
		(segments[best_seg] as Array).reverse()
	active_seg = best_seg
	drawing = true
	var apt: Array = segments[active_seg]
	last_drag = apt[apt.size() - 1]
	sfx("tap", 1.15)

func drag(pos: Vector2, _rel: Vector2) -> void:
	pos -= _scene_off()  # Patch Pass 4 viewport
	if not drawing or win_t >= 0.0:
		return
	var start := last_drag
	var dist := start.distance_to(pos)
	var steps := maxi(1, int(dist / 18.0))
	for k in range(1, steps + 1):
		var p := start.lerp(pos, float(k) / float(steps))
		_extend_to(p)
		if not drawing:
			break

func release(_pos: Vector2) -> void:
	drawing = false

func _in_pond(p: Vector2) -> bool:
	for pond in ponds:
		var ctr: Vector2 = pond["pos"]
		var dx := (p.x - ctr.x) / float(pond["rx"])
		var dy := (p.y - ctr.y) / float(pond["ry"])
		if dx * dx + dy * dy < 1.0:
			return true
	return false

func _extend_to(p: Vector2) -> void:
	if active_seg < 0 or active_seg >= segments.size():
		return
	var board := _board_rect().grow(-18.0)
	p = Vector2(clampf(p.x, board.position.x, board.end.x),
		clampf(p.y, board.position.y, board.end.y))
	var pts: Array = segments[active_seg]
	if pts.is_empty():
		return
	var last: Vector2 = pts[pts.size() - 1]
	if last.distance_to(p) < 13.0:
		return
	# ponds block: refuse any stretch that dips into the water
	for k in range(1, 6):
		if _in_pond(last.lerp(p, float(k) / 5.0)):
			splash_pos = p
			splash_t = 0.7
			if block_msg_t <= 0.0:
				block_msg_t = 1.6
				_say("The pond blocks the trail — go around.")
				sfx("bounce", 0.8)
				buzz(30)
			return
	if _oil_used() + last.distance_to(p) > oil_total:
		if block_msg_t <= 0.0:
			block_msg_t = 1.6
			_say("Out of oil — UNDO or CLEAR the trail.")
			sfx("fail", 1.1)
			buzz(45)
		return
	pts.append(p)
	last_drag = p
	_recompute(true)

func _undo() -> void:
	if segments.is_empty() or state != ST_PLAYING or win_t >= 0.0:
		return
	drawing = false
	# take back up to 150px from the most recently drawn piece
	var idx := clampi(active_seg, 0, segments.size() - 1)
	var pts: Array = segments[idx]
	var removed := 0.0
	while pts.size() > 1 and removed < 150.0:
		var a: Vector2 = pts[pts.size() - 1]
		var b: Vector2 = pts[pts.size() - 2]
		removed += a.distance_to(b)
		pts.pop_back()
	if pts.size() <= 1:
		segments.remove_at(idx)
	active_seg = segments.size() - 1
	sfx("bounce", 1.2)
	buzz(16)
	_recompute(false)

func _clear_trail() -> void:
	if segments.is_empty() or state != ST_PLAYING or win_t >= 0.0:
		return
	segments.clear()
	drawing = false
	active_seg = -1
	_say("Trail cleared — timers never stopped!")
	sfx("bounce", 0.9)
	buzz(25)
	_recompute(false)

func _use_hint() -> void:
	if state != ST_PLAYING or win_t >= 0.0:
		return
	var bi := -1
	var bt := 1e9
	for i in lanterns.size():
		var l: Dictionary = lanterns[i]
		if bool(l["conn"]):
			continue
		var t := -1.0 if bool(l["burnt"]) else float(l["timer"])
		if t < bt:
			bt = t
			bi = i
	if bi < 0:
		_say("Every lantern is connected!")
		return
	hint_idx = bi
	hint_t = 2.5
	_say("That lantern dies first — reach it!" if bt >= 0.0
		else "Relight the dark lantern!")
	add_score(-30, Vector2(clampf(_button_rect(2).get_center().x,
		110.0, base_w() - 110.0), 944), accent2())
	sfx("select", 1.3)

func _gust() -> void:
	if winds.is_empty():
		return
	var erased := false
	var new_segments: Array = []
	for seg in segments:
		var run: Array = []
		for p in seg:
			var inside := false
			for w in winds:
				if (p as Vector2).distance_to(w["pos"]) \
						< float(w["r"]) * 0.94:
					inside = true
					break
			if inside:
				erased = true
				if run.size() >= 1:
					new_segments.append(run)
				run = []
			else:
				run.append(p)
		if run.size() >= 1:
			new_segments.append(run)
	segments = new_segments
	active_seg = segments.size() - 1
	if erased:
		drawing = false
		popup(Vector2(base_w() / 2.0, 300), "WIND GUST!",
			Color(0.75, 0.92, 1.0))
		_say("The gust erased part of the trail!")
		sfx("bounce", 0.7)
		buzz(40)
		_recompute(false)

func tick_game(delta: float) -> void:
	if msg_t > 0.0:
		msg_t -= delta
	hint_t = maxf(0.0, hint_t - delta)
	splash_t = maxf(0.0, splash_t - delta)
	block_msg_t = maxf(0.0, block_msg_t - delta)
	if state != ST_PLAYING:
		return
	if win_t >= 0.0:
		win_t += delta
		if win_t >= 0.55 and not win_popup_done:
			win_popup_done = true
			popup(Vector2(base_w() / 2.0, 300), "ALL LIT!", accent())
		if win_t >= 1.15:
			game_over(true,
				"Light runs the whole trail. Oil and hearts bonus +%d."
				% win_bonus)
		return
	for i in lanterns.size():
		var l: Dictionary = lanterns[i]
		if bool(l["conn"]) or bool(l["burnt"]):
			continue
		l["timer"] = float(l["timer"]) - delta
		if float(l["timer"]) <= 0.0:
			l["timer"] = 0.0
			l["burnt"] = true
			hearts -= 1
			popup(_lantern_popup_pos(l), "BURNT OUT!",
				Color(1.0, 0.55, 0.45))
			burst(l["pos"], Color(0.45, 0.42, 0.40), 18, 200.0)
			_say("A lantern burnt out — heart lost! Relight it.")
			sfx("fail", 0.85)
			do_shake(8.0)
			buzz(85)
			if hearts <= 0:
				game_over(false,
					"The garden went dark with %d lanterns unconnected."
					% (lanterns.size() - _connected_count()))
				return
	wind_t -= delta
	if wind_t <= 0.0:
		wind_t = wind_cycle
		_gust()

func hud_text() -> String:
	return "Lv%d %d/%d ♥%d" % [level, _connected_count(),
		lanterns.size(), hearts]

# ---------------------------------------------------------------- drawing
func _draw_pond(c: Control, pond: Dictionary) -> void:
	var ctr: Vector2 = pond["pos"]
	var rx := float(pond["rx"])
	var ry := float(pond["ry"])
	var pts := PackedVector2Array()
	for k in 36:
		var a := float(k) / 36.0 * TAU
		pts.append(ctr + Vector2(cos(a) * rx, sin(a) * ry))
	c.draw_polygon(pts, PackedColorArray([Color(0.10, 0.34, 0.52)]))
	c.draw_polyline(pts + PackedVector2Array([pts[0]]),
		Color(0.45, 0.80, 0.95, 0.8), 4.0, true)
	for k in 3:
		var rr := 0.35 + float(k) * 0.24
		var rp := PackedVector2Array()
		for s in 25:
			var a2 := float(s) / 24.0 * PI * 1.25 \
				+ time_alive * 0.5 + float(k) * 1.3
			rp.append(ctr + Vector2(cos(a2) * rx * rr,
				sin(a2) * ry * rr))
		c.draw_polyline(rp, Color(0.75, 0.92, 1.0, 0.55), 3.5, true)
	# lily pads
	for off in [Vector2(-0.42, 0.18), Vector2(0.36, -0.22)]:
		var o: Vector2 = off
		var lp := ctr + Vector2(o.x * rx, o.y * ry)
		c.draw_circle(lp, 17, Color(0.22, 0.62, 0.36))
		c.draw_polygon(PackedVector2Array([lp,
			lp + Vector2(16, -7), lp + Vector2(16, 7)]),
			PackedColorArray([Color(0.10, 0.34, 0.52)]))
		c.draw_circle(lp + Vector2(-4, -6), 6,
			Color(1.0, 0.65, 0.80))
	var pill := Rect2(ctr + Vector2(-52, ry - 6), Vector2(104, 36))
	rrect(c, pill, 18, Color(0, 0, 0, 0.45))
	dtext(c, "POND", pill.get_center(), 24, Color(0.80, 0.93, 1.0))

func _draw_wind(c: Control, w: Dictionary) -> void:
	var ctr: Vector2 = w["pos"]
	var r := float(w["r"])
	var warning := wind_t < 1.6
	var base := Color(1.0, 0.55, 0.40) if warning \
		else Color(0.70, 0.90, 1.0)
	c.draw_circle(ctr, r, Color(base, 0.10 if not warning else 0.18))
	c.draw_arc(ctr, r, 0, TAU, 44, Color(base, 0.55), 3.5, true)
	var speed := 3.2 if warning else 1.1
	for k in 3:
		var rr := r * (0.32 + float(k) * 0.26)
		var a0 := time_alive * speed + float(k) * 2.1
		c.draw_arc(ctr, rr, a0, a0 + PI * 1.25, 26,
			Color(base, 0.85), 5.0, true)
		var tip := ctr + Vector2(cos(a0 + PI * 1.25),
			sin(a0 + PI * 1.25)) * rr
		c.draw_circle(tip, 6, Color(base, 0.9))
	var pill := Rect2(ctr + Vector2(-62, r - 4), Vector2(124, 38))
	rrect(c, pill, 19, Color(0.55, 0.16, 0.12, 0.92) if warning
		else Color(0, 0, 0, 0.45),
		Color(1, 1, 1, 0.5), 2)
	dtext(c, "GUST!" if warning else "WIND", pill.get_center(), 24,
		Color.WHITE)

func _draw_trail(c: Control) -> void:
	var main := _main_segments()
	for i in segments.size():
		var pts: Array = segments[i]
		var is_main := main.has(i)
		for k in range(pts.size() - 1):
			var a: Vector2 = pts[k]
			var b: Vector2 = pts[k + 1]
			if is_main:
				c.draw_line(a, b, Color(1.0, 0.62, 0.20, 0.30), 20.0, true)
				c.draw_line(a, b, Color(1.0, 0.78, 0.32, 0.95), 10.0, true)
				c.draw_line(a, b, Color(1.0, 0.96, 0.80), 4.0, true)
			else:
				c.draw_line(a, b, Color(0.85, 0.70, 0.45, 0.45), 7.0, true)
		if not pts.is_empty():
			for endp in [pts[0], pts[pts.size() - 1]]:
				var e: Vector2 = endp
				var pulse := 11.0 + sin(time_alive * 6.0) * 2.5
				c.draw_circle(e, pulse + 6.0,
					Color(1.0, 0.80, 0.35, 0.35))
				c.draw_circle(e, pulse, Color(1.0, 0.88, 0.50))
				c.draw_circle(e, 5.0, Color(1, 1, 1))
	# the light running the finished trail
	if win_t >= 0.0 and not segments.is_empty():
		var pts2: Array = segments[0]
		var total := 0.0
		for k in range(pts2.size() - 1):
			total += (pts2[k] as Vector2).distance_to(pts2[k + 1])
		var target := clampf(win_t / 1.05, 0.0, 1.0) * total
		var walked := 0.0
		for k in range(pts2.size() - 1):
			var a2: Vector2 = pts2[k]
			var b2: Vector2 = pts2[k + 1]
			var seg_len := a2.distance_to(b2)
			if walked + seg_len >= target and seg_len > 0.01:
				var p := a2.lerp(b2, (target - walked) / seg_len)
				c.draw_circle(p, 34, Color(1.0, 0.85, 0.40, 0.35))
				c.draw_circle(p, 17, Color(1.0, 0.92, 0.60))
				c.draw_circle(p, 8, Color(1, 1, 1))
				break
			walked += seg_len

func _draw_lantern(c: Control, idx: int) -> void:
	var l: Dictionary = lanterns[idx]
	var ctr: Vector2 = l["pos"]
	var col: Color = lantern_cols[int(l["col"]) % lantern_cols.size()]
	var conn := bool(l["conn"])
	var burnt := bool(l["burnt"])
	var frac := clampf(float(l["timer"]) / maxf(float(l["total"]), 0.1),
		0.0, 1.0)
	var urgent := not conn and not burnt and float(l["timer"]) < 8.0
	# post and hanging hook
	c.draw_line(ctr + Vector2(0, 58), ctr + Vector2(0, 86),
		Color(0.30, 0.22, 0.16), 8.0, true)
	c.draw_circle(ctr + Vector2(0, 88), 12, Color(0, 0, 0, 0.30))
	# glow, sized by how much flame is left
	if not burnt:
		var glow_r := (86.0 if conn else 44.0 + frac * 42.0) \
			+ sin(time_alive * 5.0 + float(idx) * 1.7) * 5.0
		c.draw_circle(ctr, glow_r, Color(1.0, 0.72, 0.30,
			0.20 if conn else 0.10 + frac * 0.10))
	# timer ring
	if not conn and not burnt:
		c.draw_arc(ctr, 60, 0, TAU, 44, Color(1, 1, 1, 0.18), 6.0, true)
		var ring_col := Color(0.55, 0.95, 0.60) if frac > 0.45 \
			else (Color(1.0, 0.78, 0.35) if frac > 0.22
			else Color(1.0, 0.42, 0.36))
		if urgent and sin(time_alive * 9.0) > 0.2:
			ring_col = Color(1.0, 0.30, 0.26)
		c.draw_arc(ctr, 60, -PI / 2.0, -PI / 2.0 + frac * TAU, 44,
			ring_col, 7.0, true)
	if hint_t > 0.0 and idx == hint_idx:
		var pulse := 68.0 + sin(time_alive * 7.0) * 5.0
		c.draw_arc(ctr, pulse, 0, TAU, 44,
			Color(1.0, 0.86, 0.40, 0.95), 6.0, true)
	# paper body with ribs
	var body_col := Color(0.32, 0.30, 0.30) if burnt else col
	if not conn and not burnt:
		body_col = col.lerp(Color(0.45, 0.38, 0.34), (1.0 - frac) * 0.55)
	var bw := 42.0
	var bh := 50.0
	for k in 7:
		var t := float(k) / 6.0
		var w2 := bw * (0.62 + 0.38 * sin(PI * (0.12 + t * 0.76)))
		var y := ctr.y - bh + t * bh * 2.0
		rrect(c, Rect2(ctr.x - w2, y - 15, w2 * 2.0, 30), 13,
			body_col.darkened(t * 0.16), body_col.darkened(0.42), 2)
	c.draw_line(ctr + Vector2(0, -bh - 16), ctr + Vector2(0, -bh + 2),
		Color(0.35, 0.26, 0.18), 6.0, true)
	rrect(c, Rect2(ctr + Vector2(-20, -bh - 14), Vector2(40, 14)), 6,
		Color(0.42, 0.30, 0.18), Color(0.26, 0.18, 0.10), 2)
	rrect(c, Rect2(ctr + Vector2(-20, bh), Vector2(40, 14)), 6,
		Color(0.42, 0.30, 0.18), Color(0.26, 0.18, 0.10), 2)
	# tassel
	for k in 3:
		var tx := ctr.x + (float(k) - 1.0) * 9.0
		c.draw_line(Vector2(tx, ctr.y + bh + 14),
			Vector2(tx + sin(time_alive * 3.0 + float(k)) * 3.0,
				ctr.y + bh + 34), Color(0.85, 0.30, 0.28), 4.0, true)
	# flame, shrinking as the timer dies
	if burnt:
		for k in 3:
			var sy := ctr.y - 58.0 - float(k) * 17.0 \
				- fmod(time_alive * 22.0, 17.0)
			c.draw_circle(Vector2(ctr.x
				+ sin(time_alive * 2.4 + float(k) * 1.6) * 8.0, sy),
				9.0 - float(k) * 2.0, Color(0.55, 0.53, 0.52, 0.5))
	elif conn or frac > 0.02:
		var fh := 30.0 if conn else 10.0 + frac * 22.0
		var flick := sin(time_alive * 11.0 + float(idx) * 2.3) * 3.0
		var flame := PackedVector2Array([
			ctr + Vector2(-11, 16), ctr + Vector2(-4 + flick, -fh * 0.4),
			ctr + Vector2(flick, -fh), ctr + Vector2(5 + flick, -fh * 0.4),
			ctr + Vector2(11, 16)])
		c.draw_polygon(flame, PackedColorArray([Color(1.0, 0.62, 0.20)]))
		c.draw_circle(ctr + Vector2(flick * 0.5, 4), fh * 0.34,
			Color(1.0, 0.90, 0.55))
		c.draw_circle(ctr + Vector2(flick * 0.5, 8), fh * 0.18,
			Color(1, 1, 1))
	if conn:
		c.draw_circle(ctr + Vector2(40, -44), 19,
			Color(0.30, 0.78, 0.42))
		c.draw_arc(ctr + Vector2(40, -44), 19, 0, TAU, 28,
			Color(1, 1, 1, 0.85), 3.0, true)
		c.draw_polyline(PackedVector2Array([
			ctr + Vector2(30, -44), ctr + Vector2(37, -36),
			ctr + Vector2(51, -53)]), Color.WHITE, 6.0, true)
	# seconds / status pill
	var pill := Rect2(ctr + Vector2(-46, 92), Vector2(92, 38))
	var pill_col := Color(0.16, 0.42, 0.24, 0.95) if conn \
		else (Color(0.30, 0.28, 0.28, 0.95) if burnt
		else (Color(0.62, 0.16, 0.14, 0.95) if urgent
		else Color(0, 0, 0, 0.55)))
	rrect(c, pill, 19, pill_col, Color(1, 1, 1, 0.5), 2)
	dtext(c, "LIT ✓" if conn else ("DARK" if burnt
		else "%ds" % int(ceil(float(l["timer"])))),
		pill.get_center(), 26, Color.WHITE)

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
	var w := base_w()
	dtext(c, "One trail of light, before they burn out",
		Vector2(w / 2, 104), 26, Color.WHITE, false)
	# info row: lit count, hearts, oil gauge
	var info := _info_rect()
	rrect(c, info, 16, Color(0, 0, 0, 0.32), Color(1, 1, 1, 0.20), 2)
	dtext(c, "Lit %d/%d" % [_connected_count(), lanterns.size()],
		Vector2(info.position.x + 92, info.get_center().y), 27,
		Color.WHITE)
	for k in 3:
		var hp := Vector2(info.position.x + 196.0 + float(k) * 42.0,
			info.get_center().y)
		c.draw_polygon(heart_points(hp, 22.0), PackedColorArray([
			Color(0.95, 0.35, 0.42) if k < hearts
			else Color(1, 1, 1, 0.20)]))
	dtext(c, "OIL", Vector2(info.position.x + 356, info.get_center().y),
		26, Color(1, 1, 1, 0.9))
	var oil_frac := clampf(1.0 - _oil_used() / maxf(oil_total, 1.0),
		0.0, 1.0)
	var oil_bar := Rect2(info.position.x + 396,
		info.get_center().y - 15, info.size.x - 416, 30)
	rrect(c, oil_bar, 15, Color(0, 0, 0, 0.45))
	if oil_frac > 0.01:
		rrect(c, Rect2(oil_bar.position,
			Vector2(oil_bar.size.x * oil_frac, oil_bar.size.y)), 15,
			accent() if oil_frac > 0.25 else Color(0.98, 0.42, 0.36))
	rrect(c, Rect2(oil_bar.get_center() - Vector2(46, 13), Vector2(92, 26)),
		13, Color(0, 0, 0, 0.68))
	dtext(c, "%d%%" % int(oil_frac * 100.0), oil_bar.get_center(), 23,
		Color.WHITE)
	# garden board
	var board := _board_rect()
	rrect(c, Rect2(board.position + Vector2(0, 6), board.size), 26,
		Color(0, 0, 0, 0.30))
	rrect(c, board, 26, Color(0.07, 0.20, 0.18), Color(0.16, 0.38, 0.32), 4)
	for k in 26:
		var gx := board.position.x + 34.0 \
			+ fmod(float(k * 173 + level * 61), board.size.x - 68.0)
		var gy := board.position.y + 40.0 \
			+ fmod(float(k * 269 + level * 97), board.size.y - 80.0)
		if k % 3 == 0:
			c.draw_circle(Vector2(gx, gy), 13, Color(1, 1, 1, 0.05))
		else:
			var sway := sin(time_alive * 1.7 + gx * 0.04) * 3.0
			c.draw_line(Vector2(gx, gy + 14),
				Vector2(gx + sway, gy - 12),
				Color(0.20, 0.52, 0.34, 0.8), 4.0, true)
			c.draw_line(Vector2(gx + 9, gy + 14),
				Vector2(gx + 12 + sway, gy - 6),
				Color(0.24, 0.58, 0.38, 0.8), 4.0, true)
	for pond in ponds:
		_draw_pond(c, pond)
	for wd in winds:
		_draw_wind(c, wd)
	_draw_trail(c)
	for i in lanterns.size():
		_draw_lantern(c, i)
	if splash_t > 0.0:
		c.draw_arc(splash_pos, 30.0 + (0.7 - splash_t) * 46.0, 0, TAU,
			30, Color(0.75, 0.92, 1.0, splash_t), 5.0, true)
	# buttons
	var labels := ["UNDO", "CLEAR", "HINT −30"]
	var cols_btn: Array[Color] = [Color(0.60, 0.42, 0.10),
		Color(0.55, 0.30, 0.32), Color(0.16, 0.50, 0.42)]
	for i in 3:
		var r := _button_rect(i)
		var dim := i < 2 and segments.is_empty()
		rrect(c, Rect2(r.position + Vector2(0, 5), r.size), 20,
			Color(0, 0, 0, 0.30))
		rrect(c, r, 20, cols_btn[i].darkened(0.45 if dim else 0.0),
			Color(1, 1, 1, 0.55), 3)
		dtext(c, labels[i], r.get_center(), 29,
			Color(1, 1, 1, 0.65) if dim else Color.WHITE)
	var line := msg if msg_t > 0.0 else \
		("All connected — watch the light run!" if win_t >= 0.0
		else ("Start the trail on a lantern" if segments.is_empty()
		else "%d lantern%s still burning down"
			% [lanterns.size() - _connected_count(),
			"" if lanterns.size() - _connected_count() == 1 else "s"]))
	var pill_w := 620.0
	rrect(c, Rect2(w / 2.0 - pill_w / 2.0, 1086, pill_w, 52), 26,
		Color(0, 0, 0, 0.42))
	dtext(c, line, Vector2(w / 2.0, 1112), 26,
		Color(1.0, 0.78, 0.62) if msg_t > 0.0 else Color.WHITE,
		msg_t > 0.0)
	c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

func _route_point_at(dist: float) -> Vector2:
	var walked := 0.0
	for i in range(route.size() - 1):
		var a: Vector2 = route[i]
		var b: Vector2 = route[i + 1]
		var seg_len := a.distance_to(b)
		if walked + seg_len >= dist and seg_len > 0.01:
			return a.lerp(b, (dist - walked) / seg_len)
		walked += seg_len
	return route[route.size() - 1] if not route.is_empty() else Vector2.ZERO

func selftest_step(_i: int) -> void:
	bot_t += 1
	# The bot draws the reference route lantern to lantern, one
	# stretch per 6 steps, finishing around step 168: screenshots
	# catch a growing trail, then the light running it, and the
	# win lands inside the 240-step window.
	if bot_t % 6 != 0 or route.is_empty() or win_t >= 0.0:
		return
	if not bot_started:
		bot_started = true
		press(_scene_off() + (route[0]))
		return
	bot_dist += route_len / 28.0
	if bot_dist >= route_len:
		drag(_scene_off() + (route[route.size() - 1]), Vector2.ZERO)
		release(_scene_off() + (route[route.size() - 1]))
	else:
		drag(_scene_off() + (_route_point_at(bot_dist)), Vector2.ZERO)

# Menu motif (extracted verbatim from core draw_menu_art, "lanterntrail" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	center.y += 24
	# night-garden panel: a glowing trail threads five
	# lanterns with shrinking flames, skirting a pond
	# and a wind swirl
	var ltp_panel := Rect2(center + Vector2(-196, -152),
		Vector2(392, 304))
	rrect(c, ltp_panel, 30, Color(0.05, 0.12, 0.17))
	var ltp_moon := center + Vector2(148, -112)
	c.draw_circle(ltp_moon, 40, Color(0.97, 0.95, 0.86, 0.16))
	c.draw_circle(ltp_moon, 26, Color(0.97, 0.95, 0.86))
	c.draw_circle(ltp_moon + Vector2(-8, -6), 5,
		Color(0.88, 0.86, 0.76))
	for ltp_k in 9:
		var ltp_sx: float = -172.0 \
			+ fmod(float(ltp_k * 83), 300.0)
		var ltp_sy: float = -138.0 \
			+ fmod(float(ltp_k * 47), 74.0)
		c.draw_circle(center + Vector2(ltp_sx, ltp_sy), 3,
			Color(1, 1, 1, 0.55))
	# garden mound and grass
	var ltp_mound := PackedVector2Array()
	for ltp_m in 33:
		var ltp_ma: float = float(ltp_m) / 32.0 * PI
		ltp_mound.append(center + Vector2(
			cos(ltp_ma) * -192.0,
			150.0 - sin(ltp_ma) * 58.0))
	c.draw_polygon(ltp_mound,
		PackedColorArray([Color(0.07, 0.22, 0.19)]))
	for ltp_g in 13:
		var ltp_gx: float = -176.0 + float(ltp_g) * 29.0
		var ltp_sway: float = sin(time_alive * 1.8
			+ ltp_gx * 0.05) * 4.0
		c.draw_line(center + Vector2(ltp_gx, 146),
			center + Vector2(ltp_gx + ltp_sway,
				112.0 - float((ltp_g * 41) % 3) * 10.0),
			Color(0.20, 0.52, 0.36, 0.9), 5.0, true)
	# pond the trail must skirt
	var ltp_pond := center + Vector2(-118, 92)
	var ltp_pond_pts := PackedVector2Array()
	for ltp_p in 32:
		var ltp_pa: float = float(ltp_p) / 32.0 * TAU
		ltp_pond_pts.append(ltp_pond + Vector2(
			cos(ltp_pa) * 72.0, sin(ltp_pa) * 40.0))
	c.draw_polygon(ltp_pond_pts,
		PackedColorArray([Color(0.10, 0.34, 0.52)]))
	c.draw_polyline(ltp_pond_pts
		+ PackedVector2Array([ltp_pond_pts[0]]),
		Color(0.45, 0.80, 0.95, 0.8), 4.0, true)
	c.draw_circle(ltp_pond + Vector2(-24, 6), 13,
		Color(0.22, 0.62, 0.36))
	c.draw_circle(ltp_pond + Vector2(-28, 0), 5,
		Color(1.0, 0.65, 0.80))
	c.draw_arc(ltp_pond + Vector2(22, -4), 18,
		0.3, PI * 1.2, 18, Color(0.75, 0.92, 1.0, 0.6), 3.5, true)
	# wind swirl, gusting
	var ltp_wind := center + Vector2(126, 58)
	c.draw_circle(ltp_wind, 52, Color(0.70, 0.90, 1.0, 0.10))
	c.draw_arc(ltp_wind, 52, 0, TAU, 40,
		Color(0.70, 0.90, 1.0, 0.55), 3.5, true)
	for ltp_w in 3:
		var ltp_wr: float = 16.0 + float(ltp_w) * 14.0
		var ltp_wa: float = time_alive * 2.2 \
			+ float(ltp_w) * 2.1
		c.draw_arc(ltp_wind, ltp_wr, ltp_wa,
			ltp_wa + PI * 1.25, 24,
			Color(0.75, 0.92, 1.0, 0.9), 5.0, true)
	# lanterns along the trail, flames shrinking as
	# their burn-out timers run down
	var ltp_lants: Array = [
		Vector2(-138, -70), Vector2(-56, -8),
		Vector2(24, -86), Vector2(98, -30),
		Vector2(30, 62)]
	var ltp_cols: Array[Color] = [
		Color(1.0, 0.62, 0.30), Color(1.0, 0.45, 0.55),
		Color(1.0, 0.80, 0.35), Color(0.55, 0.90, 0.85),
		Color(0.78, 0.62, 1.0)]
	var ltp_fracs := [0.92, 0.68, 0.45, 0.24, 0.80]
	# the trail of light itself, drawn under the lanterns
	for ltp_s in range(ltp_lants.size() - 1):
		var ltp_a: Vector2 = center \
			+ (ltp_lants[ltp_s] as Vector2)
		var ltp_b: Vector2 = center \
			+ (ltp_lants[ltp_s + 1] as Vector2)
		var ltp_mid := (ltp_a + ltp_b) / 2.0 \
			+ Vector2(0, 26)
		var ltp_prev := ltp_a
		for ltp_q in range(1, 13):
			var ltp_t: float = float(ltp_q) / 12.0
			var ltp_pt: Vector2 = ltp_a.lerp(ltp_mid,
				ltp_t).lerp(ltp_mid.lerp(ltp_b, ltp_t),
				ltp_t)
			c.draw_line(ltp_prev, ltp_pt,
				Color(1.0, 0.62, 0.20, 0.30), 15.0, true)
			c.draw_line(ltp_prev, ltp_pt,
				Color(1.0, 0.78, 0.32, 0.95), 8.0, true)
			c.draw_line(ltp_prev, ltp_pt,
				Color(1.0, 0.96, 0.80), 3.5, true)
			ltp_prev = ltp_pt
	# light running the trail
	var ltp_run: float = fposmod(time_alive / 3.4, 1.0)
	var ltp_run_seg: int = mini(
		int(ltp_run * float(ltp_lants.size() - 1)),
		ltp_lants.size() - 2)
	var ltp_run_t: float = ltp_run \
		* float(ltp_lants.size() - 1) - float(ltp_run_seg)
	var ltp_ra: Vector2 = center \
		+ (ltp_lants[ltp_run_seg] as Vector2)
	var ltp_rb: Vector2 = center \
		+ (ltp_lants[ltp_run_seg + 1] as Vector2)
	var ltp_rmid := (ltp_ra + ltp_rb) / 2.0 + Vector2(0, 26)
	var ltp_rp: Vector2 = ltp_ra.lerp(ltp_rmid,
		ltp_run_t).lerp(ltp_rmid.lerp(ltp_rb, ltp_run_t),
		ltp_run_t)
	c.draw_circle(ltp_rp, 22, Color(1.0, 0.85, 0.40, 0.35))
	c.draw_circle(ltp_rp, 10, Color(1.0, 0.92, 0.60))
	for ltp_i in ltp_lants.size():
		var ltp_ctr: Vector2 = center \
			+ (ltp_lants[ltp_i] as Vector2) \
			+ Vector2(0, sin(time_alive * 2.4
				+ float(ltp_i) * 1.6) * 3.0)
		var ltp_frac: float = ltp_fracs[ltp_i]
		var ltp_col: Color = ltp_cols[ltp_i].lerp(
			Color(0.45, 0.38, 0.34), (1.0 - ltp_frac) * 0.5)
		c.draw_circle(ltp_ctr, 34.0 + ltp_frac * 30.0,
			Color(1.0, 0.72, 0.30, 0.10 + ltp_frac * 0.10))
		# timer ring
		c.draw_arc(ltp_ctr, 44, 0, TAU, 40,
			Color(1, 1, 1, 0.18), 5.0, true)
		var ltp_ring := Color(0.55, 0.95, 0.60) \
			if ltp_frac > 0.45 else (
			Color(1.0, 0.78, 0.35) if ltp_frac > 0.3
			else Color(1.0, 0.42, 0.36))
		c.draw_arc(ltp_ctr, 44, -PI / 2.0,
			-PI / 2.0 + ltp_frac * TAU, 40, ltp_ring, 6.0, true)
		# ribbed paper body
		for ltp_rb2 in 7:
			var ltp_rt: float = float(ltp_rb2) / 6.0
			var ltp_rw: float = 30.0 * (0.62 + 0.38
				* sin(PI * (0.12 + ltp_rt * 0.76)))
			var ltp_ry: float = ltp_ctr.y - 36.0 \
				+ ltp_rt * 72.0
			rrect(c, Rect2(ltp_ctr.x - ltp_rw,
				ltp_ry - 12, ltp_rw * 2.0, 26), 11,
				ltp_col.darkened(ltp_rt * 0.16),
				ltp_col.darkened(0.42), 2)
		rrect(c, Rect2(ltp_ctr + Vector2(-15, -46),
			Vector2(30, 11)), 5, Color(0.42, 0.30, 0.18))
		rrect(c, Rect2(ltp_ctr + Vector2(-15, 36),
			Vector2(30, 11)), 5, Color(0.42, 0.30, 0.18))
		c.draw_line(ltp_ctr + Vector2(0, 47),
			ltp_ctr + Vector2(0, 62),
			Color(0.85, 0.30, 0.28), 5.0, true)
		# flame, sized by time left
		var ltp_fh: float = 8.0 + ltp_frac * 20.0
		var ltp_flick: float = sin(time_alive * 11.0
			+ float(ltp_i) * 2.3) * 2.5
		c.draw_polygon(PackedVector2Array([
			ltp_ctr + Vector2(-9, 13),
			ltp_ctr + Vector2(-3 + ltp_flick, -ltp_fh * 0.4),
			ltp_ctr + Vector2(ltp_flick, -ltp_fh),
			ltp_ctr + Vector2(4 + ltp_flick, -ltp_fh * 0.4),
			ltp_ctr + Vector2(9, 13)]),
			PackedColorArray([Color(1.0, 0.62, 0.20)]))
		c.draw_circle(ltp_ctr + Vector2(ltp_flick * 0.5, 3),
			ltp_fh * 0.34, Color(1.0, 0.90, 0.55))
	c.draw_circle(center + Vector2(-160, 122), 7, accent())
	rrect(c, ltp_panel, 30, Color(0, 0, 0, 0),
		Color(0.16, 0.38, 0.32), 8)
