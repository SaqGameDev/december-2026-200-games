# Orchard Worm Trail — snake in a sunny orchard. Apples hang on trees at
# the edges of the field: loop past three different sides of a tree to
# shake an apple down, then eat it off the grass before it wilts.
extends "res://scripts/core.gd"

const COLS := 13
const ROWS := 18
const SIDE_DIRS: Array[Vector2i] = [Vector2i(0, -1), Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0)]
var worm: Array[Vector2i] = []
var dir := Vector2i(0, -1)
var next_dir := Vector2i(0, -1)
var trees: Array = []        # {pos, sides:Array[int], timer, hanging, regrow, wobble}
var rocks: Array[Vector2i] = []
var ground_apples: Array = []  # {pos, age}
var cell: float = 51.0
var origin := Vector2.ZERO
var step_timer: float = 0.0
var base_interval: float = 0.185
var eaten: int = 0
var goal: int = 8
var hearts: int = 3
var side_window: float = 8.5
var stun_timer: float = 0.0
var swipe_start := Vector2.ZERO

func game_config() -> Dictionary:
	return { "title": "Orchard Worm Trail", "subtitle": "Loop the trees. Shake the apples down.",
		"howto": "Swipe (or tap a side of the screen) to steer the worm.\n\nApples grow on the trees around the edge of the orchard — you cannot eat them off the branch. Loop past THREE different sides of one tree (watch its pips fill: ●●○) and the shaking knocks an apple onto the grass. Then eat it before it wilts. Fresh apples eaten quickly score a bonus.\n\nEat the goal number of apples to clear the level. Fences, trees, rocks and your own tail cost a heart — lose all three and the trail ends. Higher levels: faster worm, more rocks, less time to finish a loop.",
		"hint": "Loop 3 sides of a tree to shake an apple down!", "motif": "wormapple", "has_levels": true,
		"bg_top": Color(0.373, 0.698, 0.910), "bg_bot": Color(0.475, 0.788, 0.310),
		"accent": Color(0.910, 0.227, 0.188), "accent2": Color(1.0, 0.824, 0.247), "panel": Color(0.114, 0.302, 0.169, 0.94), }

func _layout() -> void:
	cell = minf((W() - 40.0) / COLS, (H() - 360.0) / ROWS)
	origin = Vector2((W() - cell * COLS) / 2.0, 190.0)

func reset_game() -> void:
	_layout()
	eaten = 0
	goal = mini(6 + level * 2, 24)  # cap: 56 apples = ~60-long worm on 234 cells, each apple needs a 3-side tree loop (Pass 10)
	hearts = 3
	base_interval = maxf(0.115, 0.192 - level * 0.007)
	side_window = maxf(5.5, 8.8 - level * 0.3)
	step_timer = 0.0
	stun_timer = 0.0
	ground_apples.clear()
	_place_trees()
	_place_rocks()
	_respawn_worm()

func _respawn_worm() -> void:
	worm = [Vector2i(6, 13), Vector2i(6, 14), Vector2i(6, 15), Vector2i(6, 16)]
	dir = Vector2i(0, -1)
	next_dir = dir

func _place_trees() -> void:
	trees.clear()
	# a starter tree on the left edge teaches the loop right away
	trees.append(_new_tree(Vector2i(0, 11)))
	var r := RandomNumberGenerator.new()
	r.seed = 3900 + level * 77
	var want: int = mini(4 + level, 8)
	var guard: int = 0
	while trees.size() < want and guard < 600:
		guard += 1
		var p: Vector2i
		match r.randi_range(0, 3):
			0: p = Vector2i(0, r.randi_range(2, ROWS - 3))
			1: p = Vector2i(COLS - 1, r.randi_range(2, ROWS - 3))
			2: p = Vector2i(r.randi_range(2, COLS - 3), 0)
			_: p = Vector2i(r.randi_range(2, COLS - 3), ROWS - 1)
		if p.y == ROWS - 1 and absi(p.x - 6) <= 2:
			continue  # keep the spawn column clear
		var clash: bool = false
		for t in trees:
			var tp: Vector2i = t["pos"]
			if absi(p.x - tp.x) + absi(p.y - tp.y) < 6:
				clash = true
		if clash:
			continue
		trees.append(_new_tree(p))

func _new_tree(p: Vector2i) -> Dictionary:
	return {"pos": p, "sides": [], "timer": 0.0, "hanging": true, "regrow": 0.0, "wobble": 0.0}

func _place_rocks() -> void:
	rocks.clear()
	var rock_count: int = mini(2 + level, 12)
	var guard: int = 0
	while rocks.size() < rock_count and guard < 600:
		guard += 1
		var p := Vector2i(rng.randi_range(1, COLS - 2), rng.randi_range(1, ROWS - 2))
		if p.x == 6 or p in rocks:
			continue
		# never block the circling lane around a tree
		var near_tree: bool = false
		for t in trees:
			var tp: Vector2i = t["pos"]
			if absi(p.x - tp.x) + absi(p.y - tp.y) <= 2:
				near_tree = true
		if near_tree:
			continue
		rocks.append(p)

func _center(p: Vector2i) -> Vector2:
	return origin + Vector2((p.x + 0.5) * cell, (p.y + 0.5) * cell)

func _set_dir(d: Vector2i) -> void:
	if d != -dir and d != Vector2i.ZERO:
		next_dir = d

func press(pos: Vector2) -> void:
	pos -= _scene_off()  # Patch Pass 4 viewport
	swipe_start = pos
	if worm.is_empty():
		return
	var delta := pos - _center(worm[0])
	if delta.length() > 60.0:
		if absf(delta.x) > absf(delta.y):
			_set_dir(Vector2i(1 if delta.x > 0 else -1, 0))
		else:
			_set_dir(Vector2i(0, 1 if delta.y > 0 else -1))

func release(_pos: Vector2) -> void:
	pass

func drag(pos: Vector2, _rel: Vector2) -> void:
	pos -= _scene_off()  # Patch Pass 4 viewport
	var delta := pos - swipe_start
	if delta.length() > 46.0:
		if absf(delta.x) > absf(delta.y):
			_set_dir(Vector2i(1 if delta.x > 0 else -1, 0))
		else:
			_set_dir(Vector2i(0, 1 if delta.y > 0 else -1))
		swipe_start = pos

func _step_interval() -> float:
	return maxf(0.105, base_interval - float(eaten) * 0.002)

func tick_game(delta: float) -> void:
	# tree loop timers, regrowth and wobble decay
	for t in trees:
		t["wobble"] = maxf(0.0, float(t["wobble"]) - delta * 1.6)
		if not bool(t["hanging"]):
			t["regrow"] = float(t["regrow"]) - delta
			if float(t["regrow"]) <= 0.0:
				t["hanging"] = true
				burst(_center(t["pos"]) + Vector2(0, -cell * 0.5), Color(0.55, 0.90, 0.45), 8, 150.0)
		elif (t["sides"] as Array).size() > 0:
			t["timer"] = float(t["timer"]) + delta
			if float(t["timer"]) > side_window:
				t["sides"] = []
				t["timer"] = 0.0
				popup(_center(t["pos"]) + Vector2(0, -cell), "loop faded…", Color(1, 1, 1, 0.85))
	# ground apples wilt if left too long
	var ai: int = ground_apples.size() - 1
	while ai >= 0:
		ground_apples[ai]["age"] = float(ground_apples[ai]["age"]) + delta
		if float(ground_apples[ai]["age"]) > 20.0:
			popup(_center(ground_apples[ai]["pos"]), "wilted…", Color(1, 1, 1, 0.8))
			ground_apples.remove_at(ai)
		ai -= 1
	if stun_timer > 0.0:
		stun_timer -= delta
		return
	step_timer += delta
	while step_timer >= _step_interval():
		step_timer -= _step_interval()
		dir = next_dir
		_try_move(worm[0] + dir)
		if state != ST_PLAYING:
			return

func _tree_at(p: Vector2i) -> Dictionary:
	for t in trees:
		if (t["pos"] as Vector2i) == p:
			return t
	return {}

func _apple_index(p: Vector2i) -> int:
	for i in ground_apples.size():
		if (ground_apples[i]["pos"] as Vector2i) == p:
			return i
	return -1

func _is_lethal(p: Vector2i) -> bool:
	if p.x < 0 or p.y < 0 or p.x >= COLS or p.y >= ROWS:
		return true
	if p in rocks or not _tree_at(p).is_empty():
		return true
	var limit: int = worm.size() if _apple_index(p) >= 0 else worm.size() - 1
	for i in limit:
		if worm[i] == p:
			return true
	return false

func _try_move(dest: Vector2i) -> void:
	if _is_lethal(dest):
		var msg: String = "You bumped your own tail."
		if dest.x < 0 or dest.y < 0 or dest.x >= COLS or dest.y >= ROWS:
			msg = "You hit the orchard fence."
		elif dest in rocks:
			msg = "You bonked a rock."
		elif not _tree_at(dest).is_empty():
			msg = "You bumped the tree trunk."
		_crash(msg)
		return
	var ai: int = _apple_index(dest)
	worm.push_front(dest)
	if ai >= 0:
		var age: float = float(ground_apples[ai]["age"])
		ground_apples.remove_at(ai)
		eaten += 1
		var pts: int = 100
		if age <= 7.0:
			pts += 50
			popup(_center(dest) + Vector2(0, -cell * 1.1), "FRESH! +50", accent2())
		add_score(pts, _center(dest), accent())
		burst(_center(dest), accent(), 22, 290.0)
		burst(_center(dest), Color(0.55, 0.90, 0.45), 10, 200.0)
		sfx("collect", 0.95 + float(eaten % 8) * 0.04)
		buzz(20)
		if eaten >= goal:
			add_score(200 + hearts * 100, Vector2(W() / 2.0, 150), accent2())
			game_over(true, "All %d apples gathered — fine trail, little worm." % goal)
			return
	else:
		worm.pop_back()
	_register_sides(dest)

func _register_sides(head: Vector2i) -> void:
	for t in trees:
		if not bool(t["hanging"]):
			continue
		var tp: Vector2i = t["pos"]
		var rel: Vector2i = head - tp
		var side: int = SIDE_DIRS.find(rel)
		if side < 0:
			continue
		var sides: Array = t["sides"]
		if side in sides:
			continue
		if sides.is_empty():
			t["timer"] = 0.0
		sides.append(side)
		t["wobble"] = 1.0
		burst(_center(tp) + Vector2(0, -cell * 0.55), Color(0.60, 0.92, 0.45), 7, 170.0)
		sfx("bounce", 0.9 + float(sides.size()) * 0.18)
		if sides.size() >= 3:
			_shake_down(t)
		else:
			popup(_center(tp) + Vector2(0, -cell * 1.15), "side %d of 3!" % sides.size(), accent2())

func _shake_down(t: Dictionary) -> void:
	var tp: Vector2i = t["pos"]
	t["sides"] = []
	t["timer"] = 0.0
	t["hanging"] = false
	t["regrow"] = 4.5
	t["wobble"] = 1.4
	# the apple lands on a free patch of grass near the tree
	var options: Array[Vector2i] = []
	for dy in range(-3, 4):
		for dx in range(-3, 4):
			var d: int = absi(dx) + absi(dy)
			if d < 2 or d > 3:
				continue
			var p := tp + Vector2i(dx, dy)
			if p.x < 0 or p.y < 0 or p.x >= COLS or p.y >= ROWS:
				continue
			if p in worm or p in rocks or not _tree_at(p).is_empty():
				continue
			if _apple_index(p) >= 0:
				continue
			options.append(p)
	add_score(25, _center(tp) + Vector2(0, -cell), accent2())
	popup(_center(tp) + Vector2(0, -cell * 1.7), "SHAKEN DOWN!", accent2())
	burst(_center(tp) + Vector2(0, -cell * 0.5), Color(0.60, 0.92, 0.45), 26, 300.0)
	sfx("pop", 1.1)
	sfx("success", 1.05)
	buzz(35)
	if options.size() > 0:
		var drop: Vector2i = options[rng.randi_range(0, options.size() - 1)]
		ground_apples.append({"pos": drop, "age": 0.0})
		burst(_center(drop), accent(), 14, 220.0)

func _crash(msg: String) -> void:
	hearts -= 1
	do_shake(10.0)
	burst(_center(worm[0]), Color(1, 0.5, 0.42), 30, 320.0)
	sfx("fail")
	buzz(70)
	if hearts <= 0:
		game_over(false, msg + " Apples: %d / %d." % [eaten, goal])
		return
	for t in trees:
		t["sides"] = []
		t["timer"] = 0.0
	popup(Vector2(W() / 2.0, origin.y + cell * 3.0), "OUCH! %d hearts left" % hearts, Color(1, 0.55, 0.5))
	_respawn_worm()
	stun_timer = 0.6

func hud_text() -> String:
	var hs: String = ""
	for i in hearts:
		hs += "♥"
	return "Lv %d • %d/%d • %s" % [level, eaten, goal, hs]

# drawing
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
	_draw_info_bar(c)
	_draw_field(c)
	for p in rocks:
		_draw_rock(c, p)
	for a in ground_apples:
		_draw_ground_apple(c, a)
	_draw_worm(c)
	for t in trees:
		_draw_tree(c, t)
	dtext(c, "shake-down +25  •  apple 100  •  fresh +50", Vector2(W() / 2.0, origin.y + cell * ROWS + 40.0), 26, Color(1, 1, 1, 0.95))
	c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)  # Patch Pass 4 viewport

func _best_progress() -> int:
	var best: int = 0
	for t in trees:
		if bool(t["hanging"]):
			best = maxi(best, (t["sides"] as Array).size())
	return best

func _draw_info_bar(c: Control) -> void:
	rrect(c, Rect2(28, 98, W() - 56, 52), 24, panel_col(), Color(1, 1, 1, 0.20), 2)
	if ground_apples.size() > 0:
		var fresh: bool = float(ground_apples[0]["age"]) <= 7.0
		dtext(c, "★ Apple down — eat it%s! ★" % (" fresh" if fresh else ""), Vector2(W() / 2.0 - 28.0, 124), 28, accent2())
	else:
		var pips: String = ""
		var prog: int = _best_progress()
		for i in 3:
			pips += "●" if i < prog else "○"
		dtext(c, "Loop a tree — pass 3 sides  %s" % pips, Vector2(W() / 2.0 - 28.0, 124), 28, Color(1, 1, 1, 0.95))

func _draw_field(c: Control) -> void:
	var board := Rect2(origin - Vector2(12, 12), Vector2(cell * COLS + 24, cell * ROWS + 24))
	# mown grass rows
	for y in ROWS:
		var row_col := Color(0.42, 0.76, 0.32) if y % 2 == 0 else Color(0.36, 0.69, 0.28)
		c.draw_rect(Rect2(origin + Vector2(0, y * cell), Vector2(cell * COLS, cell)), row_col)
	for y in ROWS:
		for x in COLS:
			if (x + y) % 2 == 0:
				rrect(c, Rect2(origin + Vector2(x * cell + 3, y * cell + 3), Vector2(cell - 6, cell - 6)), 9, Color(1, 1, 1, 0.05))
	# dirt patches and tiny flowers, fixed by cell hash
	for y in ROWS:
		for x in COLS:
			var hsh: int = (x * 37 + y * 91) % 23
			var ctr := _center(Vector2i(x, y))
			if hsh == 0:
				c.draw_circle(ctr + Vector2(cell * 0.18, cell * 0.22), cell * 0.16, Color(0.55, 0.42, 0.26, 0.35))
			elif hsh == 7:
				for k in 5:
					var a: float = -PI / 2.0 + float(k) * TAU / 5.0
					c.draw_circle(ctr + Vector2(-cell * 0.22, cell * 0.2)
						+ Vector2(cos(a), sin(a)) * 5.0, 4.2, Color(1, 0.85, 0.90, 0.9))
				c.draw_circle(ctr + Vector2(-cell * 0.22, cell * 0.2), 3.6, accent2())
			elif hsh == 13:
				for k in 3:
					var bx: float = ctr.x + cell * (0.1 + float(k) * 0.09)
					c.draw_line(Vector2(bx, ctr.y + cell * 0.3), Vector2(bx + sin(time_alive * 2.0 + float(x + k)) * 3.0,
						ctr.y + cell * 0.08), Color(0.25, 0.58, 0.22), 3.0, true)
	# wooden fence around the orchard
	var fence := Color(0.52, 0.36, 0.20)
	var fence_dark := Color(0.40, 0.27, 0.15)
	for x in COLS + 1:
		var px: float = origin.x + float(x) * cell - 5.0
		rrect(c, Rect2(px, origin.y - 20, 10, 26), 4, fence, fence_dark, 2)
		rrect(c, Rect2(px, origin.y + cell * ROWS - 6, 10, 26), 4, fence, fence_dark, 2)
	for y in ROWS + 1:
		var py: float = origin.y + float(y) * cell - 5.0
		rrect(c, Rect2(origin.x - 20, py, 26, 10), 4, fence, fence_dark, 2)
		rrect(c, Rect2(origin.x + cell * COLS - 6, py, 26, 10), 4, fence, fence_dark, 2)
	c.draw_rect(Rect2(origin - Vector2(3, 3), Vector2(cell * COLS + 6, cell * ROWS + 6)), Color(1, 1, 1, 0.35), false, 3.0)
	var sun := Vector2(W() - 62.0, 168.0)
	c.draw_circle(sun, 25.0, Color(1.0, 0.88, 0.40, 0.35))
	c.draw_circle(sun, 17.0, Color(1.0, 0.90, 0.45))

func _draw_rock(c: Control, p: Vector2i) -> void:
	var ctr := _center(p)
	c.draw_circle(ctr + Vector2(0, cell * 0.24), cell * 0.34, Color(0, 0, 0, 0.16))
	var pts := PackedVector2Array()
	for i in 7:
		var a: float = float(i) / 7.0 * TAU + float(p.x * 3 + p.y)
		pts.append(ctr + Vector2(cos(a), sin(a) * 0.82) * cell * 0.42)
	c.draw_polygon(pts, PackedColorArray([Color(0.52, 0.53, 0.55)]))
	c.draw_circle(ctr + Vector2(-cell * 0.12, -cell * 0.14), cell * 0.13, Color(0.72, 0.73, 0.75))
	c.draw_line(ctr + Vector2(-cell * 0.2, cell * 0.16), ctr + Vector2(cell * 0.16, cell * 0.04), Color(0.34, 0.35, 0.37), 2.5, true)
	c.draw_circle(ctr + Vector2(cell * 0.2, -cell * 0.18), cell * 0.09, Color(0.40, 0.68, 0.32))

func _draw_apple(c: Control, ctr: Vector2, r: float, ripe: float) -> void:
	var body := Color(0.85, 0.55, 0.35).lerp(accent(), ripe)
	c.draw_line(ctr + Vector2(0, -r * 0.85), ctr + Vector2(r * 0.18, -r * 1.3), Color(0.35, 0.24, 0.12), 4.0, true)
	c.draw_polygon(PackedVector2Array([ ctr + Vector2(r * 0.18, -r * 1.28), ctr + Vector2(r * 0.95, -r * 1.5),
		ctr + Vector2(r * 0.72, -r * 0.82)]), PackedColorArray([Color(0.30, 0.72, 0.34)]))
	c.draw_circle(ctr + Vector2(-r * 0.42, r * 0.08), r * 0.78, body)
	c.draw_circle(ctr + Vector2(r * 0.42, r * 0.08), r * 0.78, body)
	c.draw_circle(ctr + Vector2(0, r * 0.38), r * 0.82, body)
	c.draw_circle(ctr + Vector2(-r * 0.38, -r * 0.28), r * 0.26, Color(1, 1, 1, 0.55))

func _draw_ground_apple(c: Control, a: Dictionary) -> void:
	var p: Vector2i = a["pos"]
	var age: float = float(a["age"])
	var ctr := _center(p)
	var bounce: float = absf(sin(time_alive * 4.0)) * cell * 0.07
	c.draw_circle(ctr + Vector2(0, cell * 0.32), cell * 0.34, Color(0, 0, 0, 0.20))
	var ripe: float = clampf(1.0 - maxf(0.0, age - 12.0) / 8.0, 0.25, 1.0)
	_draw_apple(c, ctr + Vector2(0, -bounce), cell * 0.34, ripe)
	if age <= 7.0:
		# freshness ring draining around the apple
		var frac: float = 1.0 - age / 7.0
		c.draw_arc(ctr, cell * 0.52, -PI / 2.0, -PI / 2.0 + TAU * frac, 32, accent2(), 4.5, true)
	for i in 3:
		var sp := ctr + Vector2(sin(time_alive * 3.0 + float(i) * 2.1), cos(time_alive * 2.6 + float(i) * 2.1)) * cell * 0.55
		c.draw_polygon(star_points(sp, 7.0, 3.0), PackedColorArray([Color(1, 0.92, 0.55, 0.9)]))

func _draw_tree(c: Control, t: Dictionary) -> void:
	var tp: Vector2i = t["pos"]
	var ctr := _center(tp)
	var wob: float = float(t["wobble"])
	var sway: float = sin(time_alive * 9.0 + float(tp.x * 5 + tp.y)) * wob * cell * 0.10
	var canopy := ctr + Vector2(sway, -cell * 0.34)
	c.draw_circle(ctr + Vector2(0, cell * 0.34), cell * 0.42, Color(0, 0, 0, 0.18))
	# trunk with a branch fork
	c.draw_polygon(PackedVector2Array([ ctr + Vector2(-cell * 0.16, cell * 0.44), ctr + Vector2(cell * 0.16, cell * 0.44),
		ctr + Vector2(cell * 0.08, -cell * 0.18), ctr + Vector2(-cell * 0.08, -cell * 0.18)]), PackedColorArray([Color(0.48, 0.32, 0.18)]))
	c.draw_line(ctr + Vector2(0, -cell * 0.05), canopy + Vector2(-cell * 0.4, cell * 0.18), Color(0.48, 0.32, 0.18), 7.0, true)
	c.draw_line(ctr + Vector2(0, -cell * 0.05), canopy + Vector2(cell * 0.4, cell * 0.18), Color(0.48, 0.32, 0.18), 7.0, true)
	# layered round canopy
	c.draw_circle(canopy + Vector2(-cell * 0.42, cell * 0.16), cell * 0.52, Color(0.22, 0.58, 0.26))
	c.draw_circle(canopy + Vector2(cell * 0.42, cell * 0.16), cell * 0.52, Color(0.19, 0.53, 0.24))
	c.draw_circle(canopy, cell * 0.66, Color(0.27, 0.66, 0.30))
	c.draw_circle(canopy + Vector2(-cell * 0.2, -cell * 0.24), cell * 0.34, Color(0.36, 0.76, 0.36))
	# hanging apples (or bare branches while regrowing)
	if bool(t["hanging"]):
		var spots: Array[Vector2] = [Vector2(-0.48, 0.30), Vector2(0.05, 0.52), Vector2(0.52, 0.26), Vector2(-0.12, -0.18)]
		for s in spots:
			_draw_apple(c, canopy + s * cell, cell * 0.17, 1.0)
	else:
		c.draw_circle(canopy + Vector2(0.05, 0.52) * cell, cell * 0.10, Color(0.62, 0.85, 0.40))
	# visited-side markers on the grass beside the trunk
	var sides: Array = t["sides"]
	for i in SIDE_DIRS.size():
		var mp: Vector2 = ctr + Vector2(SIDE_DIRS[i]) * cell * 0.52
		if i in sides:
			c.draw_circle(mp, 8.0, accent2())
			c.draw_arc(mp, 8.0, 0, TAU, 18, Color.WHITE, 2.5, true)
	# progress pips above the canopy
	if bool(t["hanging"]):
		var pip_y: float = canopy.y - cell * 0.92
		for i in 3:
			var pp := Vector2(canopy.x + float(i - 1) * 24.0, pip_y)
			if i < sides.size():
				c.draw_circle(pp, 9.0, accent2())
				c.draw_arc(pp, 9.0, 0, TAU, 18, Color.WHITE, 2.5, true)
			else:
				c.draw_circle(pp, 9.0, Color(0, 0, 0, 0.30))
				c.draw_arc(pp, 9.0, 0, TAU, 18, Color(1, 1, 1, 0.75), 2.5, true)
		if sides.size() > 0:
			var frac: float = clampf(1.0 - float(t["timer"]) / side_window, 0.0, 1.0)
			rrect(c, Rect2(canopy.x - 36, pip_y + 14, 72, 7), 3, Color(0, 0, 0, 0.30))
			rrect(c, Rect2(canopy.x - 36, pip_y + 14, 72.0 * frac, 7), 3, accent2())

func _draw_worm(c: Control) -> void:
	if worm.is_empty():
		return
	var blink: bool = stun_timer > 0.0 and int(time_alive * 10.0) % 2 == 0
	for i in range(worm.size() - 1, -1, -1):
		var ctr := _center(worm[i])
		var t: float = float(i) / float(maxi(worm.size() - 1, 1))
		var r: float = cell * (0.44 - t * 0.16)
		c.draw_circle(ctr + Vector2(0, r * 0.55), r * 0.85, Color(0, 0, 0, 0.15))
		var body := Color(0.98, 0.62, 0.55).lerp(Color(0.92, 0.42, 0.40), t)
		if blink:
			body.a = 0.45
		c.draw_circle(ctr, r, body)
		# segment stripe
		if i > 0:
			c.draw_arc(ctr, r * 0.78, PI * 0.15, PI * 0.85, 16, Color(0.80, 0.32, 0.32, 0.55), 4.0, true)
		c.draw_circle(ctr + Vector2(-r * 0.30, -r * 0.38), r * 0.30, Color(1, 1, 1, 0.35))
	var head := _center(worm[0])
	var fwd := Vector2(dir)
	var side := fwd.rotated(PI / 2.0)
	var hr: float = cell * 0.44
	# little leaf hat
	var hat := head - fwd * hr * 0.25 + Vector2(0, -hr * 0.85)
	c.draw_polygon(PackedVector2Array([ hat, hat + Vector2(hr * 0.95, -hr * 0.55), hat + Vector2(hr * 0.55, hr * 0.28)]),
		PackedColorArray([Color(0.30, 0.72, 0.34)]))
	for s in [-1.0, 1.0]:
		var e: Vector2 = head + side * s * hr * 0.42 + fwd * hr * 0.38
		c.draw_circle(e, hr * 0.30, Color.WHITE)
		c.draw_circle(e + fwd * hr * 0.12, hr * 0.16, Color(0.10, 0.08, 0.10))
		c.draw_circle(e + fwd * hr * 0.12 + Vector2(-2, -3), hr * 0.06, Color.WHITE)
		# rosy cheek
		c.draw_circle(head + side * s * hr * 0.72 + fwd * hr * 0.30, hr * 0.20, Color(1.0, 0.45, 0.50, 0.55))
	# smile
	var mouth := head + fwd * hr * 0.62
	c.draw_arc(mouth, hr * 0.34, 0.25, PI - 0.25, 14, Color(0.45, 0.16, 0.16), 3.5, true)

# bot
func selftest_step(_i: int) -> void:
	if worm.is_empty():
		return
	var targets: Array[Vector2i] = _bot_targets()
	var head: Vector2i = worm[0]
	var best: Vector2i = dir
	var best_score: float = 1e18
	for d in SIDE_DIRS:
		if d == -dir:
			continue
		var n: Vector2i = head + d
		if _is_lethal(n):
			continue
		var res: Array = _bfs(n, targets)  # [dist to target, cells reached]
		var dist: float = float(res[0])
		var reach: float = float(res[1])
		var sc: float = dist * 10.0 - minf(reach, 55.0) * 0.25
		if reach < float(worm.size()) + 6.0:
			sc += 500.0  # pocket trap
		if sc < best_score:
			best_score = sc
			best = d
	_set_dir(best)

func _bot_targets() -> Array[Vector2i]:
	# 1) eat any apple already on the grass
	if ground_apples.size() > 0:
		var out: Array[Vector2i] = []
		for a in ground_apples:
			out.append(a["pos"])
		return out
	# 2) circle the most promising tree: nearest unvisited side,
	#    with a bonus for loops already started
	var head: Vector2i = worm[0]
	var best_tree: Dictionary = {}
	var best_cost: float = 1e18
	for t in trees:
		if not bool(t["hanging"]):
			continue
		var tp: Vector2i = t["pos"]
		var sides: Array = t["sides"]
		var nearest: float = 1e9
		for i in SIDE_DIRS.size():
			if i in sides:
				continue
			var cell_p: Vector2i = tp + SIDE_DIRS[i]
			if cell_p.x < 0 or cell_p.y < 0 or cell_p.x >= COLS or cell_p.y >= ROWS:
				continue
			nearest = minf(nearest, float(absi(cell_p.x - head.x) + absi(cell_p.y - head.y)))
		var cost: float = nearest - float(sides.size()) * 4.0
		if cost < best_cost:
			best_cost = cost
			best_tree = t
	if best_tree.is_empty():
		return [Vector2i(COLS / 2, ROWS / 2)]  # all regrowing: head for open grass
	var tp2: Vector2i = best_tree["pos"]
	var sides2: Array = best_tree["sides"]
	var out2: Array[Vector2i] = []
	for i in SIDE_DIRS.size():
		if i in sides2:
			continue
		var cell_p2: Vector2i = tp2 + SIDE_DIRS[i]
		if cell_p2.x < 0 or cell_p2.y < 0 or cell_p2.x >= COLS or cell_p2.y >= ROWS:
			continue
		out2.append(cell_p2)
	return out2

func _bfs(start: Vector2i, targets: Array[Vector2i]) -> Array:
	# BFS over free cells; returns [distance to nearest target, cells reached]
	var blocked := {}
	for p in rocks:
		blocked[p] = true
	for t in trees:
		blocked[t["pos"]] = true
	for i in worm.size() - 1:
		blocked[worm[i]] = true
	blocked.erase(start)
	var dist := {start: 0}
	var queue: Array[Vector2i] = [start]
	var qi: int = 0
	while qi < queue.size():
		var cur: Vector2i = queue[qi]
		qi += 1
		for d in SIDE_DIRS:
			var n: Vector2i = cur + d
			if n.x < 0 or n.y < 0 or n.x >= COLS or n.y >= ROWS:
				continue
			if blocked.has(n) or dist.has(n):
				continue
			dist[n] = int(dist[cur]) + 1
			queue.append(n)
	var td: int = 999
	for tg in targets:
		td = mini(td, int(dist.get(tg, 999)))
	return [td, dist.size()]

# Menu motif (extracted verbatim from core draw_menu_art, "wormapple" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	# branch with leaves across the top
	c.draw_line(center + Vector2(-108, -78), center + Vector2(96, -96), Color(0.40, 0.26, 0.15), 13.0, true)
	for p in [Vector2(-84, -92), Vector2(-26, -102), Vector2(38, -98), Vector2(88, -88)]:
		c.draw_circle(center + p, 30, Color(0.27, 0.66, 0.30))
		c.draw_circle(center + p + Vector2(-8, -8), 19, Color(0.38, 0.78, 0.38))
	# progress pips: two sides done, one to go
	for i in 3:
		var pp := center + Vector2(-24 + i * 24, -52)
		if i < 2:
			c.draw_circle(pp, 9, accent2())
			c.draw_arc(pp, 9, 0, TAU, 18, Color.WHITE, 2.5, true)
		else:
			c.draw_circle(pp, 9, Color(0, 0, 0, 0.30))
			c.draw_arc(pp, 9, 0, TAU, 18, Color(1, 1, 1, 0.8), 2.5, true)
	# big shaken-down apple, right of centre
	var ap := center + Vector2(44, 6)
	c.draw_line(ap + Vector2(0, -44), ap + Vector2(10, -68), Color(0.35, 0.24, 0.12), 6.0, true)
	c.draw_polygon(PackedVector2Array([ap + Vector2(10, -66), ap + Vector2(52, -80),
		ap + Vector2(38, -44)]), PackedColorArray([Color(0.30, 0.72, 0.34)]))
	c.draw_circle(ap + Vector2(-22, 4), 42, accent())
	c.draw_circle(ap + Vector2(22, 4), 42, accent())
	c.draw_circle(ap + Vector2(0, 20), 44, accent())
	c.draw_circle(ap + Vector2(-20, -16), 13, Color(1, 1, 1, 0.55))
	# worm looping around the apple along the bottom
	for i in 11:
		var t := float(i) / 10.0
		var a := lerpf(2.75, 0.35, t)
		var wp := center + Vector2(-6, 26) + Vector2(cos(a) * 92.0, sin(a) * 62.0)
		var wr := 12.0 + t * 9.0
		c.draw_circle(wp, wr, Color(0.98, 0.62, 0.55).lerp(Color(0.92, 0.42, 0.40), t))
		c.draw_circle(wp + Vector2(-wr * 0.3, -wr * 0.38), wr * 0.3, Color(1, 1, 1, 0.35))
	var hp := center + Vector2(84, 62)
	c.draw_polygon(PackedVector2Array([hp + Vector2(-6, -20), hp + Vector2(22, -34),
		hp + Vector2(14, -8)]), PackedColorArray([Color(0.30, 0.72, 0.34)]))
	c.draw_circle(hp + Vector2(-7, -4), 6, Color.WHITE)
	c.draw_circle(hp + Vector2(9, -4), 6, Color.WHITE)
	c.draw_circle(hp + Vector2(-6, -3), 3.2, Color(0.10, 0.08, 0.10))
	c.draw_circle(hp + Vector2(10, -3), 3.2, Color(0.10, 0.08, 0.10))
	c.draw_circle(hp + Vector2(-16, 6), 5, Color(1.0, 0.45, 0.50, 0.6))
	c.draw_arc(hp + Vector2(2, 6), 8, 0.25, PI - 0.25, 12, Color(0.45, 0.16, 0.16), 3.0, true)
	c.draw_polygon(star_points(center + Vector2(-92, 34), 20, 9), PackedColorArray([accent2()]))
