# Garden Hose Havoc — portrait snake. You steer a growing garden hose
# with a sprinkler head. Driving the head over a dry flower bed waters
# it, scores and grows the hose — but only while water flows. If the
# head runs alongside the hose's own older body, the hose kinks at the
# contact point: flow stops, beds stay dry and growth halts. Drive a
# straight run to pop the kink out (or let it travel off the tail).
extends "res://scripts/core.gd"

const COLS := 14
const ROWS := 19
const KINK_MIN_INDEX := 6      # body index the head must not hug
const STRAIGHT_TO_CLEAR := 5   # straight steps that pop a kink out

var snake: Array[Vector2i] = []
var dir := Vector2i(1, 0)
var dir_queue: Array[Vector2i] = []
var beds: Array = []           # {p: Vector2i, col: Color, seed: int}
var bloomed: Array = []        # {p: Vector2i, col: Color, t: float}
var pots: Array[Vector2i] = [] # terracotta obstacles (level 2+)
var kinks: Array[int] = []     # body indices currently pinched
var kink_cooldown: int = 0
var straight_run: int = 0
var grow_pending: int = 0
var cell: float = 47.0
var origin := Vector2.ZERO
var step_timer: float = 0.0
var step_interval: float = 0.15
var watered: int = 0
var goal: int = 7
var time_left: float = 90.0
var time_total: float = 90.0
var chain: int = 0
var chain_timer: float = 0.0
var dry_popup_cd: float = 0.0
var kink_flash: float = 0.0
var swipe_start := Vector2.ZERO
var bot_target := Vector2i(-1, -1)
var flower_cols: Array[Color] = [
	Color(1.00, 0.45, 0.62), Color(1.00, 0.78, 0.25),
	Color(0.72, 0.50, 1.00), Color(1.00, 0.55, 0.30),
	Color(0.45, 0.80, 1.00)]

func game_config() -> Dictionary:
	return {
		"title": "Garden Hose Havoc",
		"subtitle": "Water the beds. Mind the kinks.",
		"howto": "Swipe (or tap a side of the lawn) to steer the garden hose and its sprinkler head.\n\nDrive the sprinkler head over a dry flower bed to water it: the bed blooms, you score and the hose grows longer. Water beds in quick succession for chain bonuses.\n\nBeware kinks! If the head runs alongside the hose's own older body, the hose pinches shut at the contact point. While kinked, no water flows — beds stay dry and the hose cannot grow. Straighten it out by driving a straight run of five steps to pop the kink free, or keep moving until the kink travels off the tail. Watch the FLOW meter.\n\nWater the goal number of beds before sundown. The fence and your own hose end the run, and terracotta pots block the lawn from level 2. Higher levels: faster hose, more beds, shorter day.",
		"hint": "Swipe — water beds, avoid kinks!",
		"motif": "gardenhosehavoc",
		"has_levels": true,
		"bg_top": Color(0.10, 0.32, 0.18), "bg_bot": Color(0.16, 0.45, 0.22),
		"accent": Color(0.35, 0.90, 0.40), "accent2": Color(0.30, 0.75, 1.00),
		"panel": Color(0.08, 0.26, 0.15, 0.94),
	}

func _layout() -> void:
	cell = minf((W() - 56.0) / COLS, (H() - 330.0) / ROWS)
	origin = Vector2((W() - cell * COLS) / 2.0, 178.0)

func _center(p: Vector2i) -> Vector2:
	return origin + Vector2((p.x + 0.5) * cell, (p.y + 0.5) * cell)

func flow_on() -> bool:
	return kinks.is_empty()

func reset_game() -> void:
	_layout()
	snake = [Vector2i(7, 9), Vector2i(6, 9), Vector2i(5, 9),
		Vector2i(4, 9), Vector2i(3, 9), Vector2i(2, 9)]
	dir = Vector2i(1, 0)
	dir_queue.clear()
	kinks.clear()
	kink_cooldown = 0
	straight_run = 0
	grow_pending = 0
	watered = 0
	# Patch 10: cap goal — day floors at 55s (L8), step at 0.10s;
	# L25 asked 84 beds (hose would fill 65% of the board).
	# Patch 14: cap 30 -> 24 and step floor 0.100 -> 0.110
	# (BFS bot won only 4/12 at cap, dying by collision at
	# 10 cells/s with a 60+ hose, never by sundown).
	goal = mini(9 + level * 3, 24)
	step_interval = maxf(0.110, 0.165 - level * 0.008)
	step_timer = 0.0
	time_total = maxf(55.0, 95.0 - level * 5.0)
	time_left = time_total
	chain = 0
	chain_timer = 0.0
	dry_popup_cd = 0.0
	kink_flash = 0.0
	bot_target = Vector2i(-1, -1)
	beds.clear()
	bloomed.clear()
	pots.clear()
	var pot_count := clampi(level - 1, 0, 6)
	var guard := 0
	while pots.size() < pot_count and guard < 300:
		guard += 1
		var p := Vector2i(rng.randi_range(1, COLS - 2),
			rng.randi_range(1, ROWS - 2))
		if absi(p.y - 9) <= 2 and p.x >= 2 and p.x <= 11:
			continue
		if p in pots:
			continue
		pots.append(p)
	for i in 4:
		_spawn_bed()

func _cell_free(p: Vector2i) -> bool:
	if p in snake or p in pots:
		return false
	for b in beds:
		if (b["p"] as Vector2i) == p:
			return false
	return true

func _spawn_bed() -> void:
	for tries in 500:
		var p := Vector2i(rng.randi_range(0, COLS - 1),
			rng.randi_range(0, ROWS - 1))
		if not _cell_free(p):
			continue
		var dist := absi(p.x - snake[0].x) + absi(p.y - snake[0].y)
		if dist < 3 or dist > 13:
			continue
		var clash := false
		for b in beds:
			var bp: Vector2i = b["p"]
			if absi(bp.x - p.x) + absi(bp.y - p.y) < 4:
				clash = true
				break
		if clash:
			continue
		beds.append({"p": p,
			"col": flower_cols[rng.randi_range(0, flower_cols.size() - 1)],
			"seed": rng.randi_range(0, 999)})
		return

func _set_dir(d: Vector2i) -> void:
	if d == Vector2i.ZERO:
		return
	var last: Vector2i = dir_queue[dir_queue.size() - 1] \
		if dir_queue.size() > 0 else dir
	if d == last or d == -last:
		return
	if dir_queue.size() < 2:
		dir_queue.append(d)

func press(pos: Vector2) -> void:
	pos -= _scene_off()  # Patch Pass 4 viewport
	swipe_start = pos
	var delta := pos - _center(snake[0])
	if delta.length() > 60.0:
		if absf(delta.x) > absf(delta.y):
			_set_dir(Vector2i(1 if delta.x > 0 else -1, 0))
		else:
			_set_dir(Vector2i(0, 1 if delta.y > 0 else -1))

func drag(pos: Vector2, _rel: Vector2) -> void:
	pos -= _scene_off()  # Patch Pass 4 viewport
	var delta := pos - swipe_start
	if delta.length() > 46.0:
		if absf(delta.x) > absf(delta.y):
			_set_dir(Vector2i(1 if delta.x > 0 else -1, 0))
		else:
			_set_dir(Vector2i(0, 1 if delta.y > 0 else -1))
		swipe_start = pos

func tick_game(delta: float) -> void:
	time_left -= delta
	chain_timer = maxf(0.0, chain_timer - delta)
	if chain_timer <= 0.0:
		chain = 0
	dry_popup_cd = maxf(0.0, dry_popup_cd - delta)
	kink_flash = maxf(0.0, kink_flash - delta * 2.0)
	for i in range(bloomed.size() - 1, -1, -1):
		bloomed[i]["t"] = float(bloomed[i]["t"]) + delta
		if float(bloomed[i]["t"]) > 9.0:
			bloomed.remove_at(i)
	if time_left <= 0.0:
		time_left = 0.0
		_die("Sundown came with beds still dry.")
		return
	step_timer += delta
	while step_timer >= step_interval:
		step_timer -= step_interval
		_step()
		if state != ST_PLAYING:
			return

func _step() -> void:
	var turned := false
	if dir_queue.size() > 0:
		var nd: Vector2i = dir_queue.pop_front()
		turned = nd != dir
		dir = nd
	var head: Vector2i = snake[0] + dir
	if head.x < 0 or head.y < 0 or head.x >= COLS or head.y >= ROWS:
		_die("The hose slammed into the fence.")
		return
	if head in pots:
		_die("The sprinkler smashed a terracotta pot.")
		return
	# bed under the new head cell?
	var bed_idx := -1
	for i in beds.size():
		if (beds[i]["p"] as Vector2i) == head:
			bed_idx = i
			break
	var watering := bed_idx >= 0 and flow_on()
	var growing := watering or grow_pending > 0
	var body_to_check := snake if growing else snake.slice(0, snake.size() - 1)
	if head in body_to_check:
		_die("The hose tied itself in a knot.")
		return
	snake.push_front(head)
	if watering:
		grow_pending += 2
	if grow_pending > 0:
		grow_pending -= 1
	else:
		snake.pop_back()
	# kinks travel one segment toward the tail each step; off the end = gone
	var kept: Array[int] = []
	for k in kinks:
		if k + 1 < snake.size():
			kept.append(k + 1)
		else:
			popup(_center(snake[snake.size() - 1]) + Vector2(0, -cell),
				"KINK OUT!", Color(0.55, 1.0, 0.65))
			sfx("success", 1.1)
	kinks = kept
	kink_cooldown = maxi(0, kink_cooldown - 1)
	# straight driving pops the oldest kink free
	if turned:
		straight_run = 0
	else:
		straight_run += 1
		if straight_run >= STRAIGHT_TO_CLEAR and not kinks.is_empty():
			var ki: int = kinks[0]
			kinks.remove_at(0)
			straight_run = 0
			popup(_center(snake[clampi(ki, 0, snake.size() - 1)])
				+ Vector2(0, -cell * 1.2), "STRAIGHTENED!",
				Color(0.55, 1.0, 0.65))
			burst(_center(head), accent2(), 16, 260.0)
			sfx("success", 1.25)
			buzz(20)
	# new kink: head hugging the hose's own older body
	if kink_cooldown <= 0 and kinks.size() < 2:
		for i in range(KINK_MIN_INDEX, snake.size()):
			if absi(snake[i].x - head.x) + absi(snake[i].y - head.y) == 1 \
					and not (i in kinks):
				kinks.append(i)
				kink_cooldown = 5
				kink_flash = 1.0
				straight_run = 0
				popup(_center(snake[i]) + Vector2(0, -cell * 1.25),
					"KINK! NO FLOW", Color(1.0, 0.62, 0.40))
				burst(_center(snake[i]), Color(1.0, 0.75, 0.35), 14, 220.0)
				sfx("hit", 0.75)
				buzz(55)
				do_shake(6.0)
				break
	# watering resolves after kink check: a kink formed this step blocks it
	if bed_idx >= 0:
		if flow_on():
			var bcol: Color = beds[bed_idx]["col"]
			bloomed.append({"p": head, "col": bcol, "t": 0.0})
			beds.remove_at(bed_idx)
			watered += 1
			chain = chain + 1 if chain_timer > 0.0 else 1
			chain_timer = 6.0
			var bonus := mini((chain - 1) * 25, 100)
			add_score(100 + bonus, _center(head) + Vector2(0, -cell * 0.7),
				bcol.lightened(0.3))
			burst(_center(head), accent2(), 20, 300.0)
			burst(_center(head), bcol, 12, 220.0)
			sfx("collect", 0.95 + mini(chain, 6) * 0.05)
			buzz(18)
			if watered >= goal:
				add_score(int(time_left) * 10, Vector2(W() / 2, 300), accent())
				game_over(true,
					"Every bed is blooming. The garden thanks you.")
				return
			_spawn_bed()
		else:
			# dry sputter: bed stays thirsty, no score, no growth
			grow_pending = maxi(0, grow_pending - 2)
			if dry_popup_cd <= 0.0:
				dry_popup_cd = 1.6
				popup(_center(head) + Vector2(0, -cell * 1.2),
					"NO FLOW!", Color(1.0, 0.62, 0.40))
			burst(_center(head), Color(0.75, 0.85, 0.90), 6, 140.0)
			sfx("fail", 1.3)

func _die(msg: String) -> void:
	do_shake(10.0)
	burst(_center(snake[0]), accent(), 28, 320.0)
	game_over(false, msg + " Beds watered: %d / %d." % [watered, goal])

func hud_text() -> String:
	return "Lv %d  Beds %d/%d" % [level, watered, goal]

func _draw_bed(c: Control, p: Vector2i, colr: Color, seed_v: int,
		is_bloomed: bool, fade: float) -> void:
	var ctr := _center(p)
	var soil := Rect2(ctr - Vector2(cell * 0.46, cell * 0.40),
		Vector2(cell * 0.92, cell * 0.80))
	var soil_col := Color(0.42, 0.29, 0.17) if is_bloomed \
		else Color(0.55, 0.40, 0.24)
	soil_col.a = fade
	rrect(c, soil, 10, soil_col, Color(0.30, 0.20, 0.11, fade), 2)
	if not is_bloomed:
		# dry cracks + drooping sprouts + thirsty droplet marker
		for k in 3:
			var off := Vector2(float((seed_v + k * 37) % 21) - 10.0,
				float((seed_v + k * 53) % 15) - 7.0)
			c.draw_line(ctr + off + Vector2(-9, 4), ctr + off + Vector2(2, -3),
				Color(0.36, 0.25, 0.14), 2.5, true)
			c.draw_line(ctr + off + Vector2(2, -3), ctr + off + Vector2(10, 5),
				Color(0.36, 0.25, 0.14), 2.5, true)
		for k in 3:
			var fx := ctr.x + (float(k) - 1.0) * cell * 0.28
			c.draw_line(Vector2(fx, ctr.y + cell * 0.26),
				Vector2(fx + 5, ctr.y - cell * 0.02),
				Color(0.45, 0.52, 0.28), 4.0, true)
			c.draw_circle(Vector2(fx + 7, ctr.y - cell * 0.05), 6.0,
				Color(colr.darkened(0.35), 0.75))
		var bob := sin(time_alive * 3.4 + float(seed_v)) * 3.0
		var dp := ctr + Vector2(0, -cell * 0.62 + bob)
		c.draw_circle(dp + Vector2(0, 4), 8.0, Color(0.35, 0.75, 1.0))
		c.draw_polygon(PackedVector2Array([
			dp + Vector2(-6.5, 2), dp + Vector2(6.5, 2),
			dp + Vector2(0, -11)]),
			PackedColorArray([Color(0.35, 0.75, 1.0)]))
		c.draw_circle(dp + Vector2(-2.5, 2), 2.6, Color(1, 1, 1, 0.85))
	else:
		for k in 4:
			var fx := ctr.x + (float(k % 2) - 0.5) * cell * 0.44
			var fy := ctr.y + (float(k / 2) - 0.5) * cell * 0.36
			var sway := sin(time_alive * 2.2 + float(seed_v + k * 3)) * 2.0
			c.draw_line(Vector2(fx, fy + cell * 0.22),
				Vector2(fx + sway, fy), Color(0.18, 0.50, 0.24, fade), 4.0, true)
			for petal in 5:
				var a := float(petal) * TAU / 5.0
				c.draw_circle(Vector2(fx + sway, fy)
					+ Vector2(cos(a), sin(a)) * 7.5, 6.0,
					Color(colr, fade))
			c.draw_circle(Vector2(fx + sway, fy), 4.6,
				Color(1.0, 0.90, 0.45, fade))

# Patch Pass 4 viewport: scene block centred vertically on tall
# screens (oy() = half the height beyond the 1280/720 base);
# draw_game draws at +_scene_off() after the backdrop, press/drag
# subtract it, burst/popup positions (scene coords) gain it here.
# Strict no-op at base size, where oy() == 0.
func _scene_off() -> Vector2:
	return Vector2(0.0, oy())
func burst(pos: Vector2, color: Color, count: int = 18,
		speed: float = 260.0) -> void:
	super.burst(pos + _scene_off(), color, count, speed)
func popup(pos: Vector2, text: String,
		color: Color = Color(1, 0.9, 0.4)) -> void:
	super.popup(pos + _scene_off(), text, color)

func draw_game(c: Control) -> void:
	_layout()
	c.draw_set_transform(scene_off() - Vector2(ox(), 0.0), 0.0, Vector2.ONE)  # Patch Pass 4 viewport
	var board := Rect2(origin - Vector2(14, 14),
		Vector2(cell * COLS + 28, cell * ROWS + 28))
	# FLOW meter pill above the lawn (longest text: blocked + kink count)
	var pill := Rect2(W() / 2 - 250, 96, 500, 52)
	if flow_on():
		rrect(c, pill, 26, Color(0.06, 0.30, 0.34, 0.94),
			Color(0.40, 0.85, 1.0, 0.85), 2)
		dtext(c, "FLOW  ●●●●●  WATERING", pill.get_center(), 30,
			Color(0.78, 0.95, 1.0))
	else:
		var blink := 0.65 + 0.35 * sin(time_alive * 6.0)
		rrect(c, pill, 26, Color(0.38, 0.16, 0.08, 0.94),
			Color(1.0, 0.55, 0.35, blink), 2)
		dtext(c, "FLOW BLOCKED — %d KINK%s" % [kinks.size(),
			"S" if kinks.size() > 1 else ""], pill.get_center(), 30,
			Color(1.0, 0.82, 0.66))
	# lawn board with mowing stripes
	rrect(c, board, 24, Color(0.20, 0.52, 0.24),
		Color(0.92, 0.85, 0.66, 0.55), 3)
	for x in COLS:
		if x % 2 == 0:
			c.draw_rect(Rect2(origin + Vector2(x * cell, 0),
				Vector2(cell, cell * ROWS)), Color(1, 1, 1, 0.045))
	for y in ROWS:
		for x in COLS:
			var hsh := (x * 41 + y * 67) % 11
			if hsh == 0:
				var gp := origin + Vector2((x + 0.3) * cell, (y + 0.72) * cell)
				c.draw_line(gp, gp + Vector2(-3, -9), Color(0.30, 0.68, 0.30), 2.5, true)
				c.draw_line(gp + Vector2(5, 0), gp + Vector2(8, -8),
					Color(0.34, 0.72, 0.32), 2.5, true)
	# picket fence hints along the top edge
	for k in 12:
		var fx := origin.x + 8.0 + float(k) * (cell * COLS - 16.0) / 11.0
		rrect(c, Rect2(fx - 9, origin.y - 26, 18, 30), 6,
			Color(0.94, 0.90, 0.80, 0.85), Color(0.70, 0.62, 0.48, 0.8), 1)
	# bloomed beds fade under the hose, dry beds on top of lawn
	for b in bloomed:
		var fade := clampf(1.2 - float(b["t"]) / 9.0, 0.25, 1.0)
		_draw_bed(c, b["p"], b["col"], 7, true, fade)
	for b in beds:
		_draw_bed(c, b["p"], b["col"], int(b["seed"]), false, 1.0)
	# terracotta pots
	for p in pots:
		var ctr := _center(p)
		c.draw_polygon(PackedVector2Array([
			ctr + Vector2(-cell * 0.34, -cell * 0.18),
			ctr + Vector2(cell * 0.34, -cell * 0.18),
			ctr + Vector2(cell * 0.24, cell * 0.38),
			ctr + Vector2(-cell * 0.24, cell * 0.38)]),
			PackedColorArray([Color(0.78, 0.42, 0.26)]))
		rrect(c, Rect2(ctr + Vector2(-cell * 0.40, -cell * 0.34),
			Vector2(cell * 0.80, cell * 0.20)), 6, Color(0.88, 0.50, 0.30),
			Color(0.55, 0.28, 0.16), 2)
		for k in 3:
			var a := -0.7 + float(k) * 0.7
			c.draw_line(ctr + Vector2(0, -cell * 0.30),
				ctr + Vector2(sin(a), -cos(a)) * cell * 0.52,
				Color(0.20, 0.55, 0.26), 5.0, true)
			c.draw_circle(ctr + Vector2(sin(a), -cos(a)) * cell * 0.55,
				7.0, Color(0.28, 0.68, 0.32))
	# hose body, tail to head, with a pale stripe; kinks pinch narrow
	for i in range(snake.size() - 1, -1, -1):
		var ctr := _center(snake[i])
		var t := float(i) / float(maxi(snake.size() - 1, 1))
		var seg_col := Color(0.16, 0.62, 0.30).lerp(
			Color(0.10, 0.42, 0.22), t)
		if kink_flash > 0.0 and i in kinks:
			seg_col = seg_col.lerp(Color(1.0, 0.45, 0.30), kink_flash * 0.7)
		var r := cell * (0.46 - t * 0.14)
		if i in kinks:
			r *= 0.52
		# connector to the next segment so the hose reads as one tube
		if i > 0:
			var nxt := _center(snake[i - 1])
			c.draw_line(ctr, nxt, seg_col.darkened(0.12), r * 1.72, true)
		c.draw_circle(ctr, r, seg_col)
		c.draw_arc(ctr, r * 0.78, 0, TAU, 24,
			Color(0.55, 0.95, 0.55, 0.55), 3.5, true)
		c.draw_circle(ctr + Vector2(-r * 0.32, -r * 0.36), r * 0.30,
			Color(1, 1, 1, 0.28))
		if i in kinks:
			# pinch bands + warning marker
			var pulse := 1.0 + sin(time_alive * 7.0) * 0.10
			c.draw_arc(ctr, cell * 0.52 * pulse, 0, TAU, 28,
				Color(1.0, 0.55, 0.30, 0.95), 4.5, true)
			c.draw_line(ctr + Vector2(-r, -r), ctr + Vector2(r, r),
				Color(0.45, 0.16, 0.08), 5.0, true)
			c.draw_line(ctr + Vector2(-r, r), ctr + Vector2(r, -r),
				Color(0.45, 0.16, 0.08), 5.0, true)
			var mp := ctr + Vector2(0, -cell * 0.78)
			c.draw_circle(mp, 13.0, Color(1.0, 0.72, 0.20))
			dtext(c, "!", mp, 24, Color(0.40, 0.20, 0.05))
	# tail tap connector
	var tail_ctr := _center(snake[snake.size() - 1])
	c.draw_circle(tail_ctr, cell * 0.30, Color(0.85, 0.68, 0.30))
	c.draw_circle(tail_ctr, cell * 0.17, Color(0.62, 0.47, 0.18))
	# sprinkler head: brass nozzle + spray fan (or dry sputter)
	var head_ctr := _center(snake[0])
	var fwd := Vector2(dir)
	var sidev := fwd.rotated(PI / 2.0)
	if flow_on():
		for k in 9:
			var spread := (float(k) / 8.0 - 0.5) * 1.15
			var sdir := fwd.rotated(spread)
			for dstep in 3:
				var dist := cell * (0.75 + float(dstep) * 0.55) \
					+ sin(time_alive * 9.0 + float(k * 3 + dstep)) * 4.0
				var dp := head_ctr + sdir * dist \
					+ Vector2(0, float(dstep * dstep) * 3.0)
				c.draw_circle(dp, 4.6 - float(dstep) * 0.9,
					Color(0.55, 0.85, 1.0, 0.75 - float(dstep) * 0.18))
	else:
		for k in 4:
			var dp := head_ctr + fwd * cell * (0.62 + float(k) * 0.16) \
				+ sidev * sin(time_alive * 13.0 + float(k) * 2.4) * 7.0
			c.draw_circle(dp, 3.4, Color(0.80, 0.88, 0.92, 0.55))
	c.draw_circle(head_ctr, cell * 0.47, Color(0.20, 0.72, 0.34))
	c.draw_circle(head_ctr + fwd * cell * 0.34, cell * 0.30,
		Color(0.88, 0.70, 0.32))
	c.draw_circle(head_ctr + fwd * cell * 0.52, cell * 0.19,
		Color(0.66, 0.50, 0.20))
	for s in [-1.0, 1.0]:
		var e: Vector2 = head_ctr + sidev * s * cell * 0.20 \
			- fwd * cell * 0.10
		c.draw_circle(e, cell * 0.125, Color.WHITE)
		c.draw_circle(e + fwd * cell * 0.05, cell * 0.065,
			Color(0.08, 0.16, 0.10))
	c.draw_set_transform(scene_off() - Vector2(ox(), oy()), 0.0, Vector2.ONE)  # Patch Pass 4: pill stays bottom-anchored
	# bottom status pill, sized for its longest text
	var frac := clampf(time_left / time_total, 0.0, 1.0)
	var bpill := Rect2(W() / 2 - 320, H() - 168, 640, 56)
	rrect(c, bpill, 28, Color(0.07, 0.24, 0.13, 0.94),
		Color(1, 1, 1, 0.35), 2)
	var sun_col := Color(1.0, 0.85, 0.40) if frac > 0.2 \
		else Color(1.0, 0.55, 0.35)
	c.draw_circle(bpill.position + Vector2(38, 28), 15.0, sun_col)
	dtext(c, "Sundown %ds • Hose %d • Beds %d/%d" % [
		int(ceil(time_left)), snake.size(), watered, goal],
		bpill.get_center() + Vector2(24, 0), 29, Color(0.94, 1.0, 0.94))
	rrect(c, Rect2(bpill.position + Vector2(24, 62),
		Vector2(bpill.size.x - 48, 10)), 5, Color(0, 0, 0, 0.35))
	if frac > 0.01:
		rrect(c, Rect2(bpill.position + Vector2(24, 62),
			Vector2((bpill.size.x - 48) * frac, 10)), 5, sun_col)
	c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)  # Patch Pass 4 viewport

func _kink_risk(p: Vector2i, body: Array) -> bool:
	# would the head at p hug older body (index >= KINK_MIN_INDEX)?
	for i in range(KINK_MIN_INDEX, body.size()):
		var bp: Vector2i = body[i]
		if absi(bp.x - p.x) + absi(bp.y - p.y) == 1:
			return true
	return false

func selftest_step(_i: int) -> void:
	dir_queue.clear()  # bot replans every tick; never execute stale turns
	var head: Vector2i = snake[0]
	var dirs: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0),
		Vector2i(0, 1), Vector2i(0, -1)]
	var blocked := {}
	for i in range(0, snake.size() - 1):
		blocked[snake[i]] = true
	for p in pots:
		blocked[p] = true
	if not flow_on():
		# kinked: drive straight to pop it out, else take roomiest turn
		var ahead: Vector2i = head + dir
		if _in_bounds(ahead) and not blocked.has(ahead):
			return  # keep current dir: straight run builds
		var best := dir
		var best_space := -1
		for d in dirs:
			if d == -dir:
				continue
			var n: Vector2i = head + d
			if not _in_bounds(n) or blocked.has(n):
				continue
			var space := _flood(n, blocked)
			if space > best_space:
				best_space = space
				best = d
		_set_dir(best)
		return
	# BFS to the nearest dry bed, treating kink-risk cells as blocked
	# (the bed cell itself is allowed even if it hugs the body).
	var bed_set := {}
	for b in beds:
		bed_set[b["p"]] = true
	var first_dir := {head: Vector2i.ZERO}
	var queue: Array[Vector2i] = [head]
	var qi := 0
	while qi < queue.size():
		var pos: Vector2i = queue[qi]
		qi += 1
		for d in dirs:
			if pos == head and d == -dir:
				continue
			var n: Vector2i = pos + d
			if not _in_bounds(n) or blocked.has(n) or first_dir.has(n):
				continue
			if not bed_set.has(n) and _kink_risk(n, snake):
				continue
			first_dir[n] = d if pos == head else first_dir[pos]
			if bed_set.has(n):
				bot_target = n
				_set_dir(first_dir[n])
				return
			queue.append(n)
	# no kink-free route: roomiest safe move, preferring no kink
	var best2 := dir
	var best_score := -1
	for d in dirs:
		if d == -dir:
			continue
		var n: Vector2i = head + d
		if not _in_bounds(n) or blocked.has(n):
			continue
		var space := _flood(n, blocked)
		if _kink_risk(n, snake):
			space = space / 4
		if space > best_score:
			best_score = space
			best2 = d
	_set_dir(best2)

func _in_bounds(p: Vector2i) -> bool:
	return p.x >= 0 and p.y >= 0 and p.x < COLS and p.y < ROWS

func _flood(start: Vector2i, blocked: Dictionary) -> int:
	var seen := {start: true}
	var queue: Array[Vector2i] = [start]
	var qi := 0
	while qi < queue.size() and seen.size() < 160:
		var pos: Vector2i = queue[qi]
		qi += 1
		for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1),
				Vector2i(0, -1)]:
			var n: Vector2i = pos + d
			if not _in_bounds(n) or blocked.has(n) or seen.has(n):
				continue
			seen[n] = true
			queue.append(n)
	return seen.size()

# Menu motif (extracted verbatim from core draw_menu_art, "gardenhosehavoc" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	center.y += 30
	# coiled hose with a kink, sprinkler head watering a bed
	var ghh_panel := Rect2(center + Vector2(-196, -152),
		Vector2(392, 304))
	rrect(c, ghh_panel, 30, Color(0.62, 0.87, 0.96))
	c.draw_circle(center + Vector2(150, -108), 28,
		Color(1.0, 0.88, 0.40))
	c.draw_circle(center + Vector2(150, -108), 42,
		Color(1.0, 0.88, 0.40, 0.30))
	for ghh_k in 3:
		var ghh_cx: float = -138.0 + float(ghh_k) * 104.0 \
			+ sin(time_alive * 0.7 + float(ghh_k) * 2.2) * 8.0
		var ghh_cy: float = -116.0 + float(ghh_k % 2) * 26.0
		c.draw_circle(center + Vector2(ghh_cx, ghh_cy), 22,
			Color(1, 1, 1, 0.9))
		c.draw_circle(center + Vector2(ghh_cx + 28, ghh_cy + 6),
			16, Color(1, 1, 1, 0.9))
	# lawn + picket fence
	rrect(c, Rect2(center + Vector2(-196, 34), Vector2(392, 118)),
		24, Color(0.24, 0.60, 0.28))
	for ghh_k2 in 8:
		rrect(c, Rect2(center + Vector2(-182.0
			+ float(ghh_k2) * 48.0, 2), Vector2(25, 46)), 7,
			Color(0.94, 0.90, 0.82), Color(0.70, 0.62, 0.50), 2)
	rrect(c, Rect2(center + Vector2(-190, 22), Vector2(380, 12)),
		6, Color(0.88, 0.82, 0.72))
	# FLOW pill, top-left inside the panel
	var ghh_pill := Rect2(center + Vector2(-182, -140),
		Vector2(158, 38))
	rrect(c, ghh_pill, 19, Color(0.06, 0.30, 0.34, 0.94),
		Color(0.40, 0.85, 1.0, 0.85), 2)
	dtext(c, "FLOW ●●●", ghh_pill.get_center(), 24,
		Color(0.78, 0.95, 1.0))
	# coiled hose: spiral tube, tail tap at its heart
	var ghh_coil := center + Vector2(-104, 52)
	var ghh_spiral := PackedVector2Array()
	for ghh_k3 in 90:
		var ghh_t: float = float(ghh_k3) / 89.0
		var ghh_a: float = ghh_t * TAU * 2.6 + 0.6
		var ghh_r: float = lerpf(16.0, 74.0, ghh_t)
		ghh_spiral.append(ghh_coil
			+ Vector2(cos(ghh_a) * ghh_r, sin(ghh_a) * ghh_r * 0.82))
	c.draw_polyline(ghh_spiral, Color(0.10, 0.42, 0.22), 21.0, true)
	c.draw_polyline(ghh_spiral, Color(0.18, 0.66, 0.32), 15.0, true)
	c.draw_polyline(ghh_spiral, Color(0.55, 0.95, 0.55, 0.55), 4.0, true)
	c.draw_circle(ghh_coil, 14.0, Color(0.85, 0.68, 0.30))
	c.draw_circle(ghh_coil, 8.0, Color(0.62, 0.47, 0.18))
	# the kink: pinch X + warning badge on the outer coil
	var ghh_kink: Vector2 = ghh_spiral[64]
	c.draw_arc(ghh_kink, 24.0 + sin(time_alive * 7.0) * 2.5,
		0, TAU, 28, Color(1.0, 0.55, 0.30, 0.95), 4.5, true)
	c.draw_line(ghh_kink + Vector2(-11, -11),
		ghh_kink + Vector2(11, 11), Color(0.45, 0.16, 0.08), 6.0, true)
	c.draw_line(ghh_kink + Vector2(-11, 11),
		ghh_kink + Vector2(11, -11), Color(0.45, 0.16, 0.08), 6.0, true)
	var ghh_badge: Vector2 = ghh_kink + Vector2(-6, -40)
	c.draw_circle(ghh_badge, 15.0, Color(1.0, 0.72, 0.20))
	dtext(c, "!", ghh_badge, 27, Color(0.40, 0.20, 0.05))
	# hose running from the coil to the sprinkler head
	var ghh_head := center + Vector2(66, -6)
	var ghh_run := PackedVector2Array()
	for ghh_k4 in 25:
		var ghh_t2: float = float(ghh_k4) / 24.0
		ghh_run.append(Vector2(
			lerpf(ghh_coil.x + 66.0, ghh_head.x, ghh_t2),
			lerpf(ghh_coil.y + 26.0, ghh_head.y, ghh_t2)
			+ sin(ghh_t2 * PI) * -34.0))
	c.draw_polyline(ghh_run, Color(0.10, 0.42, 0.22), 21.0, true)
	c.draw_polyline(ghh_run, Color(0.18, 0.66, 0.32), 15.0, true)
	c.draw_polyline(ghh_run, Color(0.55, 0.95, 0.55, 0.55), 4.0, true)
	# flower bed being watered, bottom-right
	var ghh_bed := Rect2(center + Vector2(52, 78),
		Vector2(132, 58))
	rrect(c, ghh_bed, 14, Color(0.42, 0.29, 0.17),
		Color(0.30, 0.20, 0.11), 2)
	var ghh_fcols: Array[Color] = [Color(1.0, 0.45, 0.62),
		Color(1.0, 0.78, 0.25), Color(0.72, 0.50, 1.0),
		Color(1.0, 0.55, 0.30)]
	for ghh_k5 in 4:
		var ghh_fp: Vector2 = ghh_bed.position \
			+ Vector2(24.0 + float(ghh_k5) * 30.0, 26.0)
		c.draw_line(ghh_fp + Vector2(0, 24), ghh_fp,
			Color(0.18, 0.50, 0.24), 5.0, true)
		for ghh_k6 in 5:
			var ghh_pa: float = float(ghh_k6) * TAU / 5.0
			c.draw_circle(ghh_fp + Vector2(cos(ghh_pa),
				sin(ghh_pa)) * 10.0, 8.0, ghh_fcols[ghh_k5])
		c.draw_circle(ghh_fp, 6.0, Color(1.0, 0.90, 0.45))
	# sprinkler head + spray fan over the bed
	for ghh_k7 in 9:
		var ghh_spread: float = (float(ghh_k7) / 8.0 - 0.5) * 1.2
		var ghh_sdir := Vector2(0.55, 0.84).rotated(ghh_spread)
		for ghh_k8 in 3:
			var ghh_dist: float = 40.0 + float(ghh_k8) * 32.0 \
				+ sin(time_alive * 9.0
				+ float(ghh_k7 * 3 + ghh_k8)) * 4.0
			c.draw_circle(ghh_head + Vector2(14, 12)
				+ ghh_sdir * ghh_dist, 4.2 - float(ghh_k8) * 0.8,
				Color(0.45, 0.80, 1.0, 0.85 - float(ghh_k8) * 0.2))
	c.draw_circle(ghh_head, 22.0, Color(0.20, 0.72, 0.34))
	c.draw_circle(ghh_head + Vector2(15, 13), 14.0,
		Color(0.88, 0.70, 0.32))
	c.draw_circle(ghh_head + Vector2(23, 20), 9.0,
		Color(0.66, 0.50, 0.20))
	for ghh_s in [-1.0, 1.0]:
		var ghh_e: Vector2 = ghh_head + Vector2(ghh_s * 9.0, -7.0)
		c.draw_circle(ghh_e, 6.0, Color.WHITE)
		c.draw_circle(ghh_e + Vector2(2, 2), 3.2,
			Color(0.08, 0.16, 0.10))
	rrect(c, ghh_panel, 30, Color(0, 0, 0, 0),
		Color(0.12, 0.40, 0.20), 8)
