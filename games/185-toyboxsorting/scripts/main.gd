# Toy Box Sorting — tidy-up time, and the toy belt will not wait.
# Toys ride in on the conveyor and each belongs in the box marked
# with its shape: round balls, square blocks, star wands and (from
# level 3) triangle kites. But safety beats shape: any toy carrying
# a battery badge or a small-parts badge must go in the red safety
# bin, whatever shape it is. A wrong box jams the belt and earns a
# strike; three strikes, a full belt or the tidy-up timer ends it.
extends "res://scripts/core.gd"

const SHAPE_NAMES := ["ROUND", "SQUARE", "STAR", "TRIANGLE"]
const TOY_NAMES := [
	["Ball", "Marble", "Yo-yo"],
	["Block", "Cube", "Dice"],
	["Star Wand", "Star Plush", "Star Rattle"],
	["Kite", "Sailboat", "Party Hat"],
]
const QUEUE_CAP := 6
const SAFETY_DEST := 4

var shape_cols: Array[Color] = [Color(0.92, 0.36, 0.42),
	Color(0.25, 0.62, 0.95), Color(0.98, 0.72, 0.18),
	Color(0.45, 0.82, 0.45)]
var toy_cols: Array[Color] = [Color(0.95, 0.45, 0.40),
	Color(0.30, 0.70, 0.98), Color(1.0, 0.78, 0.25),
	Color(0.55, 0.88, 0.50), Color(0.78, 0.55, 0.98),
	Color(1.0, 0.58, 0.78)]

var shape_count: int = 3
var queue: Array = []        # toy dicts on the belt, current first
var pending: Array = []      # toys still to ride in
var incoming: int = 0
var quota: int = 18
var processed: int = 0
var strikes: int = 0
var combo: int = 0
var best_combo: int = 0
var counts: Array = [0, 0, 0, 0, 0]
var arrival_t: float = 2.2
var arrival_interval: float = 2.2
var time_left: float = 90.0
var time_total: float = 90.0
var jam_t: float = 0.0
var selected: bool = false
var dragging: bool = false
var drag_pos := Vector2.ZERO
var box_flash: Array = [0.0, 0.0, 0.0, 0.0, 0.0]
var hint_dest: int = -2
var hints_left: int = 5
var hint_t: float = 0.0
var fly: Dictionary = {}
var msg: String = ""
var msg_t: float = 0.0
var bot_t: int = 0

func game_config() -> Dictionary:
	return {
		"title": "Toy Box Sorting",
		"subtitle": "Sort by shape. Safety beats shape.",
		"howto": "Toys ride in on the conveyor. Tap a shape box — or drag the front toy onto it — to sort the front toy by its shape: round balls, square blocks and star wands, with triangle kites joining from level 3.\n\nSafety beats shape. Any toy with a red BATTERY badge or a SMALL PARTS badge must go in the red safety bin, whatever shape it is. A wrong box jams the belt and earns a strike, and three strikes end tidy-up time.\n\nThe belt holds six toys. If a new toy arrives while it is full, the pile topples for a strike, so keep sorting. Clear the whole quota before the timer runs out. You have five HINTs; each marks the right box for 30 points.",
		"hint": "Batteries go to the safety bin",
		"motif": "toybox",
		"has_levels": true,
		"bg_top": Color(0.165, 0.086, 0.220), "bg_bot": Color(0.102, 0.055, 0.149),
		"accent": Color(1.0, 0.788, 0.235), "accent2": Color(0.310, 0.847, 0.784),
		"panel": Color(0.145, 0.075, 0.196, 0.94),
	}

# ---------------------------------------------------------------- layout
func _bar_rect() -> Rect2:
	return Rect2(40, 128, base_w() - 80, 34)

func _belt_rect() -> Rect2:
	return Rect2(36, 176, base_w() - 72, 272)

func _current_center() -> Vector2:
	return Vector2(168, 310)

func _info_rect() -> Rect2:
	return Rect2(36, 462, base_w() - 72, 54)

func _hint_rect() -> Rect2:
	var r := _info_rect()
	return Rect2(r.end.x - 148, r.position.y + 3, 140, 48)

func _box_rect(i: int) -> Rect2:
	if shape_count == 3:
		var bw := (base_w() - 72.0 - 24.0) / 3.0
		return Rect2(36.0 + float(i) * (bw + 12.0), 530, bw, 372)
	var bw2 := (base_w() - 72.0 - 12.0) / 2.0
	var col := i % 2
	var row := i / 2
	return Rect2(36.0 + float(col) * (bw2 + 12.0),
		530.0 + float(row) * 192.0, bw2, 180)

func _safety_rect() -> Rect2:
	return Rect2(36, 916, base_w() - 72, 136)

func _dest_rect(dest: int) -> Rect2:
	return _safety_rect() if dest == SAFETY_DEST else _box_rect(dest)

func _say(text: String) -> void:
	msg = text
	msg_t = 2.8

func _popup_pos(dest: int) -> Vector2:
	# cycle anchors so rapid score popups never stack in one column
	var ctr := _dest_rect(dest).get_center()
	var off := float((processed % 3) - 1) * 64.0
	return Vector2(clampf(ctr.x + off, 96.0, base_w() - 96.0), ctr.y - 24.0)

func _current() -> Dictionary:
	return queue[0] if not queue.is_empty() else {}

func _correct_dest(toy: Dictionary) -> int:
	return SAFETY_DEST if int(toy["safety"]) > 0 else int(toy["shape"])

# ---------------------------------------------------------------- setup
func reset_game() -> void:
	shape_count = 3 if level < 3 else 4
	quota = mini(16 + level * 2, 28)
	processed = 0
	strikes = 0
	combo = 0
	best_combo = 0
	counts = [0, 0, 0, 0, 0]
	box_flash = [0.0, 0.0, 0.0, 0.0, 0.0]
	jam_t = 0.0
	selected = false
	dragging = false
	hint_dest = -2
	hint_t = 0.0
	hints_left = 5
	fly = {}
	msg = ""
	msg_t = 0.0
	bot_t = 0
	arrival_interval = clampf(2.15 - float(level) * 0.18, 1.05, 1.97)
	arrival_t = arrival_interval
	time_total = float(quota) * clampf(5.2 - float(level) * 0.2, 3.8, 5.0)
	time_left = time_total
	var safety_chance := clampf(0.24 + float(level) * 0.015, 0.26, 0.36)
	var all_toys: Array = []
	for k in quota:
		var safety := 0
		if rng.randf() < safety_chance:
			safety = rng.randi_range(1, 2)
		# guarantee the safety rule shows up early and often
		if k == 2 or k == 7 or k == 12:
			safety = 1 + (k % 2)
		all_toys.append({
			"shape": rng.randi_range(0, shape_count - 1),
			"variant": rng.randi_range(0, 2),
			"col": rng.randi_range(0, toy_cols.size() - 1),
			"safety": safety,
		})
	queue.clear()
	var first := mini(QUEUE_CAP, quota)
	for k in first:
		queue.append(all_toys[k])
	pending = all_toys.slice(first)
	incoming = pending.size()

# ---------------------------------------------------------------- play
func press(pos: Vector2) -> void:
	pos -= _scene_off()  # Patch Pass 4 viewport
	if _hint_rect().grow_individual(8, 14, 8, 14).has_point(pos):  # Patch5 D: hit area enlarged, visual unchanged
		_use_hint()
		return
	if _safety_rect().grow(4.0).has_point(pos):
		_sort_to(SAFETY_DEST)
		return
	for i in shape_count:
		if _box_rect(i).grow(3.0).has_point(pos):
			_sort_to(i)
			return
	if not queue.is_empty() \
			and pos.distance_to(_current_center()) < 118.0:
		selected = true
		dragging = true
		drag_pos = pos
		sfx("tap", 1.2)

func drag(pos: Vector2, _rel: Vector2) -> void:
	pos -= _scene_off()  # Patch Pass 4 viewport
	if dragging:
		drag_pos = pos

func release(pos: Vector2) -> void:
	pos -= _scene_off()  # Patch Pass 4 viewport
	if not dragging:
		return
	dragging = false
	if _safety_rect().grow(12.0).has_point(pos):
		_sort_to(SAFETY_DEST)
		return
	for i in shape_count:
		if _box_rect(i).grow(10.0).has_point(pos):
			_sort_to(i)
			return

func _sort_to(dest: int) -> void:
	if queue.is_empty() or state != ST_PLAYING or jam_t > 0.0:
		return
	var toy := _current()
	var correct := _correct_dest(toy)
	if dest != correct:
		strikes += 1
		combo = 0
		jam_t = 1.15
		box_flash[dest] = -0.7
		add_score(-40, _popup_pos(dest), Color(1.0, 0.55, 0.45))
		popup(Vector2(base_w() / 2.0, 252), "JAMMED!", Color(1.0, 0.55, 0.45))
		if int(toy["safety"]) > 0:
			_say("Safety toy! Batteries and small parts go in the bin.")
		elif dest == SAFETY_DEST:
			_say("That toy is safe — sort it by shape.")
		else:
			_say("Wrong shape — that box is %s." % SHAPE_NAMES[dest])
		sfx("fail", 0.95)
		do_shake(8.0)
		buzz(80)
		_check_end()
		return
	queue.pop_front()
	processed += 1
	counts[dest] = int(counts[dest]) + 1
	combo += 1
	best_combo = maxi(best_combo, combo)
	selected = false
	hint_dest = -2
	hint_t = 0.0
	box_flash[dest] = 0.6
	var dest_ctr := _dest_rect(dest).get_center()
	fly = {"toy": toy.duplicate(), "from": _current_center(),
		"to": dest_ctr + Vector2(0, -30), "t": 0.0}
	var value := (70 if dest == SAFETY_DEST else 50) \
		+ mini(combo - 1, 10) * 5
	add_score(value, _popup_pos(dest),
		Color(1.0, 0.62, 0.50) if dest == SAFETY_DEST else accent())
	burst(dest_ctr + Vector2(0, -30),
		Color(0.95, 0.35, 0.30) if dest == SAFETY_DEST
		else shape_cols[dest], 14, 230.0)
	sfx("collect", 0.95 + mini(combo, 10) * 0.04)
	buzz(14)
	if dest == SAFETY_DEST:
		_say("Safe and sound in the safety bin.")
	elif combo > 0 and combo % 8 == 0:
		_say("Combo x%d — tidy-up superstar!" % combo)
		sfx("success", 1.15)
	_check_end()

func _check_end() -> void:
	if state != ST_PLAYING:
		return
	if strikes >= 3:
		game_over(false, "Three strikes — the belt stays jammed. Sorted %d of %d."
			% [processed, quota])
	elif processed >= quota:
		var bonus := int(time_left) * 4 + (3 - strikes) * 100 \
			+ best_combo * 5
		add_score(bonus)
		game_over(true, "Toy room tidy with %ds to spare, best combo x%d. Bonus +%d."
			% [int(time_left), best_combo, bonus])

func _use_hint() -> void:
	if queue.is_empty() or state != ST_PLAYING:
		return
	if hints_left <= 0:
		_say("No hints left — trust the badges!")
		sfx("fail", 0.9)
		return
	hints_left -= 1
	hint_dest = _correct_dest(_current())
	hint_t = 2.5
	_say("Safety bin — badges beat shape." if hint_dest == SAFETY_DEST
		else "That one is %s shaped." % SHAPE_NAMES[hint_dest])
	add_score(-30, Vector2(clampf(_hint_rect().get_center().x,
		96.0, base_w() - 96.0), _info_rect().position.y - 36), accent2())
	sfx("select", 1.3)

func tick_game(delta: float) -> void:
	if msg_t > 0.0:
		msg_t -= delta
	hint_t = maxf(0.0, hint_t - delta)
	jam_t = maxf(0.0, jam_t - delta)
	for i in box_flash.size():
		box_flash[i] = move_toward(float(box_flash[i]), 0.0, delta)
	if not fly.is_empty():
		fly["t"] = float(fly["t"]) + delta * 3.2
		if float(fly["t"]) >= 1.0:
			fly = {}
	if state != ST_PLAYING:
		return
	time_left -= delta
	if time_left <= 0.0:
		time_left = 0.0
		sfx("gameover", 0.9)
		game_over(false, "Tidy-up time is over — %d toys still out."
			% (quota - processed))
		return
	if incoming > 0 and jam_t <= 0.0:
		# the belt hurries when it is nearly empty, so a fast sorter
		# is never left staring at an empty conveyor
		arrival_t -= delta * (2.6 if queue.size() <= 2 else (1.6 if queue.size() <= 4 else 1.0))
		if arrival_t <= 0.0:
			if queue.size() >= QUEUE_CAP:
				strikes += 1
				combo = 0
				jam_t = 1.15
				arrival_t = 2.2
				popup(Vector2(base_w() / 2.0, 252), "BELT FULL!",
					Color(1.0, 0.55, 0.45))
				_say("The pile toppled — strike %d/3. Keep sorting!"
					% strikes)
				sfx("hit", 0.9)
				do_shake(9.0)
				buzz(80)
				_check_end()
			else:
				queue.append(pending.pop_front())
				incoming -= 1
				arrival_t = arrival_interval
				sfx("pop", 0.85)

func hud_text() -> String:
	return "Lv%d %d/%d ✕%d/3" % [level, processed, quota, strikes]

# ---------------------------------------------------------------- drawing
func _draw_shape_icon(c: Control, shape: int, ctr: Vector2, r: float,
		col: Color) -> void:
	match shape:
		0:
			c.draw_circle(ctr, r, col)
			c.draw_arc(ctr, r, 0, TAU, 36, col.darkened(0.4), 4.0, true)
		1:
			var rect := Rect2(ctr - Vector2(r, r), Vector2(r * 2, r * 2))
			rrect(c, rect, int(r * 0.22), col, col.darkened(0.4), 4)
		2:
			c.draw_polygon(star_points(ctr, r * 1.12, r * 0.54),
				PackedColorArray([col]))
			c.draw_polyline(star_points(ctr, r * 1.12, r * 0.54)
				+ PackedVector2Array([star_points(ctr, r * 1.12,
					r * 0.54)[0]]), col.darkened(0.4), 4.0, true)
		_:
			var pts := PackedVector2Array([
				ctr + Vector2(0, -r * 1.1),
				ctr + Vector2(r * 1.05, r * 0.85),
				ctr + Vector2(-r * 1.05, r * 0.85)])
			c.draw_polygon(pts, PackedColorArray([col]))
			c.draw_polyline(pts + PackedVector2Array([pts[0]]),
				col.darkened(0.4), 4.0, true)

func _draw_safety_badge(c: Control, ctr: Vector2, safety: int,
		big: bool) -> void:
	var pulse := 1.0 + sin(time_alive * 6.0) * 0.06
	var bw := (118.0 if big else 64.0) * pulse
	var bh := 40.0 if big else 30.0
	var rect := Rect2(ctr - Vector2(bw / 2.0, bh / 2.0), Vector2(bw, bh))
	rrect(c, Rect2(rect.position + Vector2(0, 4), rect.size), 16,
		Color(0, 0, 0, 0.35))
	rrect(c, rect, 16, Color(0.88, 0.20, 0.20), Color(1, 1, 1, 0.9), 3)
	if safety == 1:
		# battery glyph
		var bc := ctr + Vector2(-bw / 2.0 + (24.0 if big else 18.0), 0)
		rrect(c, Rect2(bc - Vector2(13, 9), Vector2(26, 18)), 4,
			Color(1, 1, 1, 0.25), Color.WHITE, 3)
		c.draw_rect(Rect2(bc + Vector2(13, -5), Vector2(5, 10)),
			Color.WHITE)
		c.draw_polygon(PackedVector2Array([
			bc + Vector2(2, -8), bc + Vector2(-5, 1),
			bc + Vector2(0, 1), bc + Vector2(-2, 8),
			bc + Vector2(5, -1), bc + Vector2(0, -1)]),
			PackedColorArray([Color(1.0, 0.85, 0.30)]))
		dtext(c, "BATT" if big else "★",
			ctr + Vector2(18.0 if big else 12.0, 0),
			26 if big else 22, Color.WHITE)
	else:
		# tiny loose parts
		var bc2 := ctr + Vector2(-bw / 2.0 + (24.0 if big else 18.0), 0)
		for off in [Vector2(-8, 5), Vector2(2, -6), Vector2(9, 6)]:
			var o: Vector2 = off
			c.draw_circle(bc2 + o, 5.5, Color(1.0, 0.85, 0.30))
			c.draw_circle(bc2 + o + Vector2(-2, -2), 2.0, Color.WHITE)
		dtext(c, "SMALL" if big else "•••",
			ctr + Vector2(20.0 if big else 12.0, 0),
			24 if big else 18, Color.WHITE)

func _draw_toy(c: Control, ctr: Vector2, r: float, toy: Dictionary,
		big: bool) -> void:
	var shape := int(toy["shape"])
	var col: Color = toy_cols[int(toy["col"])]
	var safety := int(toy["safety"])
	c.draw_circle(ctr + Vector2(0, r * 0.92), r * 0.78,
		Color(0, 0, 0, 0.28))
	if safety > 0:
		var ring_r := r * 1.22 + sin(time_alive * 6.0) * 3.0
		c.draw_arc(ctr, ring_r, 0, TAU, 40,
			Color(1.0, 0.35, 0.30, 0.9), 5.0, true)
	match shape:
		0:  # ball / marble / yo-yo
			c.draw_circle(ctr, r, col)
			c.draw_arc(ctr, r, 0, TAU, 40, col.darkened(0.42), 5.0, true)
			c.draw_arc(ctr, r * 0.68, -0.4, PI + 0.4, 28,
				Color(1, 1, 1, 0.75), r * 0.20, true)
			c.draw_arc(ctr, r * 0.68, PI - 0.4, TAU + 0.4, 28,
				col.darkened(0.25), r * 0.16, true)
			c.draw_circle(ctr + Vector2(-r * 0.36, -r * 0.42), r * 0.20,
				Color(1, 1, 1, 0.8))
		1:  # block / cube / dice
			var rect := Rect2(ctr - Vector2(r * 0.92, r * 0.92),
				Vector2(r * 1.84, r * 1.84))
			rrect(c, rect, int(r * 0.24), col, col.darkened(0.42), 5)
			var inner := Rect2(ctr - Vector2(r * 0.62, r * 0.62),
				Vector2(r * 1.24, r * 1.24))
			rrect(c, inner, int(r * 0.16), Color(1, 1, 1, 0.88),
				col.darkened(0.25), 3)
			dtext(c, ["A", "B", "C"][int(toy["variant"]) % 3], ctr,
				int(r * 0.95), col.darkened(0.30))
		2:  # star wand / plush / rattle
			c.draw_line(ctr + Vector2(0, r * 0.45),
				ctr + Vector2(0, r * 1.25), Color(0.62, 0.42, 0.22),
				r * 0.20, true)
			c.draw_polygon(star_points(ctr, r * 1.12, r * 0.56),
				PackedColorArray([col]))
			c.draw_circle(ctr, r * 0.30, Color(1, 1, 1, 0.9))
			c.draw_circle(ctr + Vector2(-r * 0.11, -r * 0.05), r * 0.06,
				Color(0.25, 0.18, 0.14))
			c.draw_circle(ctr + Vector2(r * 0.11, -r * 0.05), r * 0.06,
				Color(0.25, 0.18, 0.14))
			c.draw_arc(ctr + Vector2(0, r * 0.03), r * 0.14, 0.25,
				PI - 0.25, 14, Color(0.25, 0.18, 0.14), 4.0, true)
		_:  # kite / sailboat / party hat
			var pts := PackedVector2Array([
				ctr + Vector2(0, -r * 1.12),
				ctr + Vector2(r * 1.02, r * 0.78),
				ctr + Vector2(-r * 1.02, r * 0.78)])
			c.draw_polygon(pts, PackedColorArray([col]))
			c.draw_polygon(PackedVector2Array([
				ctr + Vector2(0, -r * 1.12),
				ctr + Vector2(r * 1.02, r * 0.78),
				ctr + Vector2(0, r * 0.78)]),
				PackedColorArray([col.lightened(0.28)]))
			c.draw_polyline(pts + PackedVector2Array([pts[0]]),
				col.darkened(0.42), 5.0, true)
			var tail := PackedVector2Array()
			for k in 7:
				var t := float(k) / 6.0
				tail.append(ctr + Vector2(sin(t * PI * 2.0) * r * 0.22,
					r * 0.78 + t * r * 0.55))
			c.draw_polyline(tail, Color(1, 1, 1, 0.8), 4.0, true)
	if safety > 0:
		_draw_safety_badge(c,
			ctr + Vector2(r * 0.72, -r * 1.02), safety, big)

func _draw_belt(c: Control) -> void:
	var rect := _belt_rect()
	rrect(c, Rect2(rect.position + Vector2(0, 6), rect.size), 22,
		Color(0, 0, 0, 0.30))
	rrect(c, rect, 22, Color(0.30, 0.20, 0.38), Color(0.52, 0.40, 0.66), 4)
	# conveyor strip with moving chevrons (frozen while jammed)
	var strip := Rect2(rect.position.x + 14, rect.end.y - 52,
		rect.size.x - 28, 38)
	rrect(c, strip, 14, Color(0.16, 0.12, 0.22), Color(0, 0, 0, 0.4), 2)
	var shift := 0.0 if jam_t > 0.0 else fmod(time_alive * 90.0, 56.0)
	var cx := strip.position.x + 18.0 + shift
	while cx < strip.end.x - 14.0:
		c.draw_polyline(PackedVector2Array([
			Vector2(cx - 10, strip.position.y + 8),
			Vector2(cx + 8, strip.get_center().y),
			Vector2(cx - 10, strip.end.y - 8)]),
			Color(1, 1, 1, 0.35), 6.0, true)
		cx += 56.0
	for wx in [rect.position.x + 44.0, rect.end.x - 44.0]:
		c.draw_circle(Vector2(wx, strip.get_center().y), 15,
			Color(0.55, 0.58, 0.66))
		c.draw_circle(Vector2(wx, strip.get_center().y), 6,
			Color(0.28, 0.30, 0.38))
	dtext(c, "SORT THIS ONE", Vector2(168, 206), 26,
		Color(1, 1, 1, 0.95))
	c.draw_line(Vector2(300, 196), Vector2(300, 396),
		Color(1, 1, 1, 0.22), 3.0, true)
	dtext(c, "NEXT ON THE BELT", Vector2(510, 206), 26,
		Color(1, 1, 1, 0.95))
	var toy := _current()
	if toy.is_empty():
		dtext(c, "Belt empty…", _current_center(), 30,
			Color(1, 1, 1, 0.9))
	else:
		if selected and not dragging:
			c.draw_arc(_current_center(), 80.0
				+ sin(time_alive * 6.0) * 3.0, 0, TAU, 44,
				Color(1.0, 0.86, 0.40, 0.95), 6.0, true)
		if not dragging:
			# r60 (was 78): the toy, its safety ring and its badge
			# now sit clear of the SORT THIS ONE label above and
			# the name/safety pill below
			_draw_toy(c, _current_center(), 60.0, toy, true)
		var names: Array = TOY_NAMES[int(toy["shape"])]
		var label := "%s • %s" % [str(names[int(toy["variant"]) % 3]),
			SHAPE_NAMES[int(toy["shape"])]]
		var pill := Rect2(168 - 118, 392, 236, 44)
		var danger := int(toy["safety"]) > 0
		rrect(c, pill, 22, Color(0.62, 0.14, 0.14, 0.95) if danger
			else Color(0, 0, 0, 0.45),
			Color(1, 1, 1, 0.55), 2)
		dtext(c, "⚠ SAFETY BIN!" if danger else label,
			pill.get_center(), 25, Color.WHITE)
	# waiting toys, smaller, with their badges still readable
	for k in range(1, mini(queue.size(), 4)):
		var ctr := Vector2(384.0 + float(k - 1) * 116.0, 306)
		_draw_toy(c, ctr, 46.0, queue[k], false)
	for k in range(mini(queue.size(), 4), 4):
		var ctr2 := Vector2(384.0 + float(k - 1) * 116.0, 306) \
			if k >= 1 else Vector2.ZERO
		if k >= 1:
			c.draw_arc(ctr2, 52.0, 0, TAU, 32,
				Color(1, 1, 1, 0.18), 3.0, true)
	dtext(c, "ON BELT %d/%d" % [queue.size(), QUEUE_CAP],
		Vector2(410, 402), 23,
		Color(1.0, 0.68, 0.58) if queue.size() >= QUEUE_CAP - 1
		else Color.WHITE)
	if incoming > 0:
		var frac := clampf(1.0 - arrival_t
			/ maxf(arrival_interval, 0.1), 0.0, 1.0)
		var bar := Rect2(492, 390, 176, 24)
		rrect(c, bar, 12, Color(0, 0, 0, 0.40))
		if frac > 0.02:
			rrect(c, Rect2(bar.position, Vector2(bar.size.x * frac, 24)),
				12, Color(0.98, 0.42, 0.36)
				if queue.size() >= QUEUE_CAP else accent2())
		rrect(c, Rect2(bar.get_center() - Vector2(75, 11), Vector2(150, 22)),
			11, Color(0.99, 0.95, 0.86, 0.94))
		dtext(c, "+%d coming" % incoming, bar.get_center(), 21,
			Color(0.20, 0.10, 0.24))
	if jam_t > 0.0:
		rrect(c, rect, 22, Color(0.95, 0.25, 0.20, jam_t * 0.30))
		var jpill := Rect2(base_w() / 2.0 - 130, 330, 260, 56)
		rrect(c, jpill, 28, Color(0.62, 0.14, 0.14, 0.96),
			Color(1, 1, 1, 0.8), 3)
		dtext(c, "⚙ JAMMED!", jpill.get_center(), 32, Color.WHITE)

func _draw_info(c: Control) -> void:
	var rect := _info_rect()
	rrect(c, rect, 16, Color(0, 0, 0, 0.32), Color(1, 1, 1, 0.20), 2)
	dtext(c, "Sorted %d/%d • x%d" % [processed, quota, combo],
		Vector2(rect.position.x + 196, rect.get_center().y), 26,
		Color.WHITE)
	var hr := _hint_rect()
	rrect(c, hr, 16, Color(0.72, 0.52, 0.14), Color(1, 1, 1, 0.55), 3)
	dtext(c, "HINT −30 x%d" % hints_left, hr.get_center(), 24, Color.WHITE)

func _draw_box(c: Control, i: int) -> void:
	var rect := _box_rect(i)
	var base := shape_cols[i]
	rrect(c, Rect2(rect.position + Vector2(0, 6), rect.size), 20,
		Color(0, 0, 0, 0.30))
	# open flaps behind the box front
	var flap_h := 44.0 if shape_count == 3 else 30.0
	c.draw_polygon(PackedVector2Array([
		rect.position + Vector2(6, flap_h),
		rect.position + Vector2(rect.size.x * 0.34, 0),
		rect.position + Vector2(rect.size.x * 0.52, flap_h)]),
		PackedColorArray([base.darkened(0.30)]))
	c.draw_polygon(PackedVector2Array([
		rect.position + Vector2(rect.size.x * 0.48, flap_h),
		rect.position + Vector2(rect.size.x * 0.66, 0),
		rect.position + Vector2(rect.size.x - 6, flap_h)]),
		PackedColorArray([base.darkened(0.18)]))
	var front := Rect2(rect.position + Vector2(0, flap_h - 6),
		Vector2(rect.size.x, rect.size.y - flap_h + 6))
	rrect(c, front, 18, base.darkened(0.12), base.darkened(0.45), 4)
	rrect(c, Rect2(front.position + Vector2(10, 10),
		Vector2(front.size.x - 20, 26)), 12, Color(0, 0, 0, 0.28))
	var icon_r := 78.0 if shape_count == 3 else 44.0
	var icon_ctr := Vector2(rect.get_center().x,
		front.position.y + front.size.y * 0.42)
	c.draw_circle(icon_ctr, icon_r * 1.28, Color(1, 1, 1, 0.20))
	_draw_shape_icon(c, i, icon_ctr, icon_r, Color(1, 1, 1, 0.96))
	# mini shapes pile up in the box as it fills
	for k in mini(int(counts[i]), 5):
		_draw_shape_icon(c, i, Vector2(rect.get_center().x
			+ (float(k) - 2.0) * 38.0, front.end.y - 92.0), 15.0,
			Color(1, 1, 1, 0.75))
	var pill := Rect2(rect.get_center().x - 84, front.end.y - 66, 168, 50)
	rrect(c, pill, 25, Color(0, 0, 0, 0.48), Color(1, 1, 1, 0.55), 2)
	dtext(c, SHAPE_NAMES[i], pill.get_center(), 29, Color.WHITE)
	# sorted count badge
	var badge := Vector2(rect.end.x - 34, rect.position.y + 34)
	c.draw_circle(badge, 27, Color(0.98, 0.95, 0.88))
	c.draw_arc(badge, 27, 0, TAU, 28, base.darkened(0.4), 3.5, true)
	dtext(c, str(int(counts[i])), badge, 30, base.darkened(0.35))
	var flash := float(box_flash[i])
	if flash > 0.0:
		rrect(c, rect, 20, Color(0.50, 1.0, 0.58, flash * 0.50))
	elif flash < 0.0:
		rrect(c, rect, 20, Color(0.95, 0.25, 0.20, -flash * 0.50))
		dtext(c, "✕", rect.get_center(), 56, Color.WHITE)
	if hint_t > 0.0 and hint_dest == i:
		var pulse := 5.0 + sin(time_alive * 7.0) * 3.0
		rrect(c, rect.grow(pulse), 24, Color(0, 0, 0, 0),
			Color(1.0, 0.86, 0.40, 0.95), 6)

func _draw_safety(c: Control) -> void:
	var rect := _safety_rect()
	rrect(c, Rect2(rect.position + Vector2(0, 6), rect.size), 20,
		Color(0, 0, 0, 0.30))
	rrect(c, rect, 20, Color(0.55, 0.16, 0.16),
		Color(1.0, 0.62, 0.50, 0.9), 4)
	# hazard stripes along the lid
	for k in 12:
		var x := rect.position.x + 14.0 + float(k) * 54.0
		c.draw_polygon(PackedVector2Array([
			Vector2(x, rect.position.y + 26),
			Vector2(x + 24, rect.position.y + 6),
			Vector2(x + 44, rect.position.y + 6),
			Vector2(x + 20, rect.position.y + 26)]),
			PackedColorArray([Color(1.0, 0.80, 0.25, 0.9)]))
	# shield badge
	var badge := rect.position + Vector2(78, 84)
	var shield := PackedVector2Array([
		badge + Vector2(-34, -36), badge + Vector2(34, -36),
		badge + Vector2(34, 6), badge + Vector2(0, 42),
		badge + Vector2(-34, 6)])
	c.draw_polygon(shield, PackedColorArray([Color(0.98, 0.95, 0.88)]))
	c.draw_polyline(shield + PackedVector2Array([shield[0]]),
		Color(0.62, 0.14, 0.14), 4.0, true)
	c.draw_polyline(PackedVector2Array([
		badge + Vector2(-18, -2), badge + Vector2(-5, 14),
		badge + Vector2(20, -20)]), Color(0.80, 0.22, 0.20), 9.0, true)
	var pill := Rect2(rect.get_center() + Vector2(-196, -26),
		Vector2(392, 58))
	rrect(c, pill, 29, Color(0.30, 0.07, 0.07, 0.96),
		Color(1, 1, 1, 0.6), 2)
	dtext(c, "SAFETY BIN  ×%d" % int(counts[SAFETY_DEST]),
		pill.get_center(), 32, Color.WHITE)
	dtext(c, "batteries + small parts, any shape",
		Vector2(rect.get_center().x + 30, rect.end.y - 20), 24,
		Color(1, 1, 1, 0.9))
	var flash := float(box_flash[SAFETY_DEST])
	if flash > 0.0:
		rrect(c, rect, 20, Color(0.50, 1.0, 0.58, flash * 0.50))
	elif flash < 0.0:
		rrect(c, rect, 20, Color(0.95, 0.25, 0.20, -flash * 0.50))
		dtext(c, "✕", rect.get_center(), 56, Color.WHITE)
	if hint_t > 0.0 and hint_dest == SAFETY_DEST:
		var pulse := 5.0 + sin(time_alive * 7.0) * 3.0
		rrect(c, rect.grow(pulse), 24, Color(0, 0, 0, 0),
			Color(1.0, 0.86, 0.40, 0.95), 6)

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
	dtext(c, "Tidy the toys before the timer ends",
		Vector2(w / 2, 104), 26, Color.WHITE, false)
	var bar := _bar_rect()
	rrect(c, bar, 17, Color(0, 0, 0, 0.35))
	var frac := clampf(time_left / maxf(time_total, 1.0), 0.0, 1.0)
	if frac > 0.01:
		rrect(c, Rect2(bar.position,
			Vector2(bar.size.x * frac, bar.size.y)), 17,
			accent() if time_left > 20.0 else Color(0.98, 0.42, 0.36))
	dtext(c, "Tidy-up ends in %d:%02d" % [int(time_left) / 60,
		int(time_left) % 60], bar.get_center(), 27, Color.WHITE)
	_draw_belt(c)
	_draw_info(c)
	for i in shape_count:
		_draw_box(c, i)
	_draw_safety(c)
	if not fly.is_empty():
		var t := clampf(float(fly["t"]), 0.0, 1.0)
		var p: Vector2 = (fly["from"] as Vector2).lerp(fly["to"], t)
		p.y -= sin(t * PI) * 80.0
		_draw_toy(c, p, lerpf(58.0, 38.0, t), fly["toy"], false)
	if dragging and not queue.is_empty():
		_draw_toy(c, drag_pos, 64.0, _current(), true)
	var line := msg if msg_t > 0.0 else \
		("Combo x%d — keep tidying!" % combo if combo >= 3
		else "Red badge? Safety bin, any shape")
	var pill_w := 620.0
	rrect(c, Rect2(w / 2.0 - pill_w / 2.0, 1068, pill_w, 52), 26,
		Color(0, 0, 0, 0.42))
	dtext(c, line, Vector2(w / 2.0, 1094), 25,
		Color(1.0, 0.78, 0.62) if msg_t > 0.0 else Color.WHITE,
		msg_t > 0.0)
	c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

func selftest_step(_i: int) -> void:
	bot_t += 1
	# Competent tidier: shape toys to their shape box, badge toys to
	# the safety bin, one sort per 21 steps. Arrivals pace the belt,
	# so screenshots catch a busy mid-tidy belt and the quota is not
	# cleared before the second shot.
	if bot_t % 21 != 0 or queue.is_empty() or jam_t > 0.0:
		return
	var dest := _correct_dest(_current())
	press(_scene_off() + (_dest_rect(dest).get_center()))

# Menu motif (extracted verbatim from core draw_menu_art, "toybox" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	center.y += 24
	# toy-room panel: belt of shape toys up top, one with
	# a battery badge, shape boxes below and the red
	# safety bin strip along the bottom
	var tbs_panel := Rect2(center + Vector2(-196, -152),
		Vector2(392, 304))
	rrect(c, tbs_panel, 30, Color(0.17, 0.09, 0.23))
	rrect(c, Rect2(center + Vector2(-196, 96),
		Vector2(392, 56)), 30, Color(0.24, 0.14, 0.30))
	for tbs_k in 7:
		var tbs_sx: float = -168.0 + float(tbs_k) * 56.0
		c.draw_circle(center + Vector2(tbs_sx, -132), 4,
			Color(1, 1, 1, 0.35))
	# conveyor belt with chevrons
	var tbs_belt := Rect2(center + Vector2(-176, -64),
		Vector2(352, 34))
	rrect(c, tbs_belt, 15, Color(0.14, 0.10, 0.20),
		Color(0.52, 0.40, 0.66), 3)
	var tbs_shift: float = fmod(time_alive * 70.0, 48.0)
	for tbs_ch in 8:
		var tbs_cx: float = -168.0 + tbs_shift \
			+ float(tbs_ch) * 48.0
		if tbs_cx > 168.0:
			continue
		c.draw_polyline(PackedVector2Array([
			center + Vector2(tbs_cx - 9, -57),
			center + Vector2(tbs_cx + 7, -47),
			center + Vector2(tbs_cx - 9, -37)]),
			Color(1, 1, 1, 0.35), 6.0, true)
	for tbs_wx in [-158.0, 158.0]:
		c.draw_circle(center + Vector2(tbs_wx, -47), 13,
			Color(0.55, 0.58, 0.66))
		c.draw_circle(center + Vector2(tbs_wx, -47), 5,
			Color(0.28, 0.30, 0.38))
	# round ball toy
	var tbs_ball := center + Vector2(-124, -104) \
		+ Vector2(0, sin(time_alive * 3.0) * 4.0)
	c.draw_circle(tbs_ball, 36, Color(0.92, 0.36, 0.42))
	c.draw_arc(tbs_ball, 36, 0, TAU, 36,
		Color(0.55, 0.18, 0.22), 4.0, true)
	c.draw_arc(tbs_ball, 24, -0.4, PI + 0.4, 24,
		Color(1, 1, 1, 0.75), 8.0, true)
	c.draw_circle(tbs_ball + Vector2(-13, -15), 7,
		Color(1, 1, 1, 0.85))
	# square block toy carrying the battery badge
	var tbs_block := center + Vector2(0, -104) \
		+ Vector2(0, sin(time_alive * 3.0 + 1.4) * 4.0)
	rrect(c, Rect2(tbs_block - Vector2(34, 34),
		Vector2(68, 68)), 14, Color(0.25, 0.62, 0.95),
		Color(0.12, 0.34, 0.58), 4)
	rrect(c, Rect2(tbs_block - Vector2(22, 22),
		Vector2(44, 44)), 9, Color(1, 1, 1, 0.90))
	dtext(c, "B", tbs_block, 38, Color(0.12, 0.34, 0.58))
	var tbs_badge := Rect2(tbs_block + Vector2(-6, -42),
		Vector2(84, 34))
	rrect(c, tbs_badge, 17, Color(0.88, 0.20, 0.20),
		Color(1, 1, 1, 0.9), 3)
	dtext(c, "★BATT", tbs_badge.get_center(), 21,
		Color.WHITE)
	c.draw_arc(tbs_block, 48.0
		+ sin(time_alive * 6.0) * 3.0, 0, TAU, 40,
		Color(1.0, 0.35, 0.30, 0.9), 5.0, true)
	# star wand toy
	var tbs_star := center + Vector2(124, -108) \
		+ Vector2(0, sin(time_alive * 3.0 + 2.8) * 4.0)
	c.draw_line(tbs_star + Vector2(0, 16),
		tbs_star + Vector2(0, 46), Color(0.62, 0.42, 0.22),
		8.0, true)
	c.draw_polygon(star_points(tbs_star, 42, 21),
		PackedColorArray([accent()]))
	c.draw_circle(tbs_star, 11, Color(1, 1, 1, 0.92))
	# dashed drop arrows into the shape boxes
	for tbs_ax in [-124.0, 124.0]:
		for tbs_d in 3:
			var tbs_dy: float = -22.0 + float(tbs_d) * 13.0
			c.draw_line(center + Vector2(tbs_ax, tbs_dy),
				center + Vector2(tbs_ax, tbs_dy + 8),
				Color(1, 1, 1, 0.55), 5.0, true)
		c.draw_polygon(PackedVector2Array([
			center + Vector2(tbs_ax - 10, 14),
			center + Vector2(tbs_ax + 10, 14),
			center + Vector2(tbs_ax, 28)]),
			PackedColorArray([Color(1, 1, 1, 0.75)]))
	# red dashed detour: the badge toy skips its shape box
	for tbs_r in 6:
		var tbs_rt: float = float(tbs_r) / 5.0
		var tbs_rp := center + Vector2(
			44.0 + tbs_rt * 118.0,
			-30.0 + tbs_rt * tbs_rt * 122.0)
		c.draw_circle(tbs_rp, 5, Color(1.0, 0.42, 0.38))
	# three shape boxes
	var tbs_box_cols: Array[Color] = [
		Color(0.92, 0.36, 0.42), Color(0.25, 0.62, 0.95),
		Color(0.98, 0.72, 0.18)]
	var tbs_box_names := ["ROUND", "SQUARE", "STAR"]
	for tbs_i in 3:
		var tbs_bx: float = -124.0 + float(tbs_i) * 124.0
		var tbs_box := Rect2(center
			+ Vector2(tbs_bx - 56, 20), Vector2(112, 78))
		c.draw_polygon(PackedVector2Array([
			tbs_box.position + Vector2(4, 16),
			tbs_box.position + Vector2(38, -4),
			tbs_box.position + Vector2(58, 16)]),
			PackedColorArray(
				[tbs_box_cols[tbs_i].darkened(0.30)]))
		c.draw_polygon(PackedVector2Array([
			tbs_box.position + Vector2(54, 16),
			tbs_box.position + Vector2(74, -4),
			tbs_box.position + Vector2(108, 16)]),
			PackedColorArray(
				[tbs_box_cols[tbs_i].darkened(0.18)]))
		rrect(c, Rect2(tbs_box.position + Vector2(0, 12),
			Vector2(112, 66)), 14,
			tbs_box_cols[tbs_i].darkened(0.12),
			tbs_box_cols[tbs_i].darkened(0.45), 3)
		var tbs_ic := tbs_box.get_center() + Vector2(0, 2)
		if tbs_i == 0:
			c.draw_circle(tbs_ic, 21,
				Color(1, 1, 1, 0.96))
		elif tbs_i == 1:
			rrect(c, Rect2(tbs_ic - Vector2(20, 20),
				Vector2(40, 40)), 8, Color(1, 1, 1, 0.96))
		else:
			c.draw_polygon(star_points(tbs_ic, 25, 12),
				PackedColorArray([Color(1, 1, 1, 0.96)]))
		dtext(c, tbs_box_names[tbs_i],
			tbs_box.get_center() + Vector2(0, 34), 17,
			Color.WHITE)
	# safety bin strip
	var tbs_safe := Rect2(center + Vector2(-176, 104),
		Vector2(352, 40))
	rrect(c, tbs_safe, 18, Color(0.55, 0.16, 0.16),
		Color(1.0, 0.62, 0.50, 0.9), 3)
	for tbs_h in 7:
		var tbs_hx: float = -164.0 + float(tbs_h) * 50.0
		c.draw_polygon(PackedVector2Array([
			center + Vector2(tbs_hx, 116),
			center + Vector2(tbs_hx + 14, 106),
			center + Vector2(tbs_hx + 28, 106),
			center + Vector2(tbs_hx + 14, 116)]),
			PackedColorArray([Color(1.0, 0.80, 0.25, 0.9)]))
	var tbs_pill := Rect2(center + Vector2(-96, 112),
		Vector2(192, 28))
	rrect(c, tbs_pill, 14, Color(0.30, 0.07, 0.07, 0.96))
	dtext(c, "SAFETY BIN", tbs_pill.get_center(), 20,
		Color.WHITE)
	c.draw_circle(center + Vector2(-150, 126), 7, accent2())
	rrect(c, tbs_panel, 30, Color(0, 0, 0, 0),
		Color(0.36, 0.24, 0.48), 8)
