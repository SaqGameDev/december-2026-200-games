# Signal Flag Reaction — harbour flag-matching reaction game
# (portrait). Twist: a ship hoists a signal flag — an original
# colour-and-pattern design — and you must tap the matching flag
# on your panel before the signal repeats. A visible repeat timer
# runs down; let it expire and the signal is hoisted again with
# your streak broken, and a second repeat on the same signal costs
# a heart. Wrong taps burn time off the timer. Decoys grow more
# similar as levels rise (same colour, different pattern; same
# pattern, different colour), and from level 3 some signals are
# two flags that must be tapped in order. Distinct from Traffic
# Light Reaction (#28, tap timing), Colour Word Reaction (#54,
# Stroop), Whack Garden Moles (#80, fixed holes), Lightning
# Reflex Storm (#106, tap the strike point) and Fruit Slice
# Reaction (#132, swipe blade): here the skill is reading a flag
# design fast and finding its twin among look-alikes, against a
# repeating signal.
extends "res://scripts/core.gd"

# Flag designs: [base colour, pattern, pattern colour].
# Patterns: 0 disc, 1 cross, 2 horizontal stripes,
# 3 vertical stripes, 4 diamond, 5 diagonal band,
# 6 hoist triangle, 7 checker.
const FLAGS: Array = [
	[Color(0.88, 0.20, 0.18), 0, Color(0.98, 0.97, 0.94)],
	[Color(0.88, 0.20, 0.18), 1, Color(0.98, 0.97, 0.94)],
	[Color(0.14, 0.36, 0.82), 0, Color(1.00, 0.82, 0.20)],
	[Color(0.14, 0.36, 0.82), 2, Color(0.98, 0.97, 0.94)],
	[Color(1.00, 0.82, 0.20), 4, Color(0.10, 0.16, 0.34)],
	[Color(1.00, 0.82, 0.20), 5, Color(0.88, 0.20, 0.18)],
	[Color(0.14, 0.62, 0.34), 6, Color(0.98, 0.97, 0.94)],
	[Color(0.14, 0.62, 0.34), 1, Color(1.00, 0.82, 0.20)],
	[Color(0.98, 0.97, 0.94), 0, Color(0.88, 0.20, 0.18)],
	[Color(0.98, 0.97, 0.94), 3, Color(0.14, 0.36, 0.82)],
	[Color(0.10, 0.16, 0.34), 4, Color(1.00, 0.82, 0.20)],
	[Color(0.97, 0.52, 0.12), 2, Color(0.10, 0.16, 0.34)],
	[Color(0.52, 0.28, 0.72), 6, Color(1.00, 0.82, 0.20)],
	[Color(0.10, 0.62, 0.66), 5, Color(0.98, 0.97, 0.94)],
]

var hearts: int = 3
var signals_needed: int = 10
var signals_done: int = 0
var streak: int = 0
var best_streak: int = 0
var repeats_total: int = 0
var wrong_total: int = 0
var targets: Array = []       # flag ids in the current signal
var part: int = 0             # next target index to tap
var panel: Array = []         # flag ids on the player's panel
var panel_rects: Array = []   # Rect2 per panel slot
var phase: String = "hoist"   # hoist (brief pause) / answer
var phase_t: float = 0.0
var signal_age: float = 0.0
var part_age: float = 0.0
var timer: float = 4.4
var timer_max: float = 4.4
var repeats_this: int = 0
var last_target: int = -1
var flash_idx: int = -1
var flash_t: float = 0.0
var flash_good: bool = false
var done_idx: Array = []      # panel slots already answered (pairs)
var elapsed: float = 0.0      # own clock: pause freezes play
var msg: String = ""
var msg_t: float = 0.0
var popup_flip: bool = false
var srng := RandomNumberGenerator.new()

func game_config() -> Dictionary:
	return {
		"title": "Signal Flag Reaction",
		"subtitle": "Match the ship's signal flag!",
		"howto": "A ship hoists a signal flag. Find the identical flag on your panel and tap it before the repeat timer runs out — faster answers and long streaks score more.\n\nIf the timer expires the signal repeats and your streak breaks; let the same signal repeat twice and you lose a heart. Wrong taps burn time off the timer, so look before you tap: decoys share colours and patterns with the real flag.\n\nFrom level 3 some signals hoist two flags — tap them in order, top flag first. Answer every signal to clear the level; later levels repeat sooner and the decoys look ever more alike.",
		"hint": "Tap the matching flag — fast!",
		"motif": "signalflag",
		"has_levels": true,
		"bg_top": Color(0.039, 0.141, 0.251),
		"bg_bot": Color(0.024, 0.078, 0.149),
		"accent": Color(1.0, 0.824, 0.247),
		"accent2": Color(1.0, 0.353, 0.302),
		"panel": Color(0.04, 0.11, 0.20, 0.94),
	}

func _panel_cols() -> int:
	return 3

func _panel_rows() -> int:
	return 2 if level <= 2 else 3

func _layout_panel() -> void:
	panel_rects.clear()
	var cols_n: int = _panel_cols()
	var rows_n: int = _panel_rows()
	var gap: float = 18.0
	var w: float = (base_w() - 48.0 - gap * float(cols_n - 1)) \
		/ float(cols_n)
	var h: float = 190.0 if rows_n == 2 else 138.0
	var y0: float = 634.0
	for r in rows_n:
		for c_i in cols_n:
			panel_rects.append(Rect2(
				24.0 + float(c_i) * (w + gap),
				y0 + float(r) * (h + 16.0), w, h))

func reset_game() -> void:
	srng.seed = 158000 + level * 97
	hearts = 3
	# Patch 10: cap signals at L10 value — panel/pairs/timer cap by
	# ~L11; uncapped L25 was 58 signals on 3 hearts (pure endurance).
	signals_needed = mini(8 + level * 2, 28)
	signals_done = 0
	streak = 0
	best_streak = 0
	repeats_total = 0
	wrong_total = 0
	last_target = -1
	flash_idx = -1
	flash_t = 0.0
	elapsed = 0.0
	msg = ""
	msg_t = 0.0
	popup_flip = false
	_new_signal()
	_show_msg("Match the hoisted flag!")

func _show_msg(t: String) -> void:
	msg = t
	msg_t = 2.4

func _similarity(a: int, b: int) -> int:
	# how alike two flag designs are: shared base, pattern, ink
	var s: int = 0
	if FLAGS[a][0] == FLAGS[b][0]:
		s += 2
	if int(FLAGS[a][1]) == int(FLAGS[b][1]):
		s += 2
	if FLAGS[a][2] == FLAGS[b][2]:
		s += 1
	return s

func _timer_base() -> float:
	var t: float = maxf(2.4, 4.4 - float(level - 1) * 0.2)
	if targets.size() > 1:
		t += 1.8
	return t

func _new_signal() -> void:
	# pick the signal: one flag, or two from level 3
	var pair_chance: float = 0.0
	if level >= 5:
		pair_chance = 0.65
	elif level >= 3:
		pair_chance = 0.45
	targets.clear()
	var first: int = srng.randi() % FLAGS.size()
	var guard: int = 0
	while first == last_target and guard < 20:
		first = srng.randi() % FLAGS.size()
		guard += 1
	targets.append(first)
	last_target = first
	if srng.randf() < pair_chance:
		var second: int = srng.randi() % FLAGS.size()
		guard = 0
		while second == first and guard < 20:
			second = srng.randi() % FLAGS.size()
			guard += 1
		targets.append(second)
	part = 0
	done_idx.clear()
	repeats_this = 0
	# build the panel: targets plus decoys. Early levels favour
	# unlike decoys; later levels favour look-alikes.
	var slots: int = _panel_cols() * _panel_rows()
	var cands: Array = []
	for fid in FLAGS.size():
		if targets.has(fid):
			continue
		var sim: int = 0
		for t in targets:
			sim = maxi(sim, _similarity(fid, int(t)))
		var key: float
		if level <= 1:
			key = float(sim) * 10.0 + srng.randf() * 6.0
		elif level == 2:
			key = float(sim) * 2.0 + srng.randf() * 8.0
		else:
			key = -float(sim) * 10.0 + srng.randf() * 6.0
		cands.append([key, fid])
	cands.sort_custom(func(a: Array, b: Array) -> bool:
		return float(a[0]) < float(b[0]))
	panel = targets.duplicate()
	for i in mini(slots - targets.size(), cands.size()):
		panel.append(int(cands[i][1]))
	# seeded shuffle of panel positions
	for i in range(panel.size() - 1, 0, -1):
		var j: int = srng.randi() % (i + 1)
		var tmp: int = int(panel[i])
		panel[i] = panel[j]
		panel[j] = tmp
	_layout_panel()
	timer_max = _timer_base()
	timer = timer_max
	signal_age = 0.0
	part_age = 0.0
	phase = "hoist"
	phase_t = 0.45

func _signal_complete() -> void:
	signals_done += 1
	if signals_done >= signals_needed:
		var bonus: int = hearts * 150 + best_streak * 20
		add_score(bonus)
		burst(Vector2(base_w() * 0.5, 300.0), accent(), 36, 360.0)
		burst(Vector2(base_w() * 0.5, 300.0), accent2(), 24, 280.0)
		game_over(true, "Every signal answered. Best streak %d, "
			% best_streak + "%d repeats. Bonus +%d."
			% [repeats_total, bonus])
		return
	_new_signal()

func _on_repeat() -> void:
	repeats_total += 1
	repeats_this += 1
	streak = 0
	if repeats_this >= 2:
		hearts -= 1
		flash_idx = -1
		do_shake(9.0)
		buzz(90)
		sfx("fail", 0.8)
		popup(Vector2(base_w() * 0.5, 216.0), "SIGNAL LOST -♥",
			Color(1.0, 0.55, 0.48))
		if hearts <= 0:
			game_over(false, "The harbour went unanswered. "
				+ "%d of %d signals matched."
				% [signals_done, signals_needed])
			return
		_show_msg("Too slow — heart lost!")
		_new_signal()
		return
	# first repeat: same signal hoisted again, timer a little
	# shorter, streak broken, answered pair parts reset
	part = 0
	done_idx.clear()
	timer_max = _timer_base() * 0.85
	timer = timer_max
	signal_age = 0.0
	part_age = 0.0
	phase = "hoist"
	phase_t = 0.45
	sfx("bounce", 0.75)
	buzz(45)
	popup(Vector2(base_w() * 0.5, 216.0), "REPEATED!",
		Color(1.0, 0.72, 0.40))
	_show_msg("Signal repeated — answer it!")

func _tap_panel(idx: int) -> void:
	if phase != "answer" or idx < 0 or idx >= panel.size():
		return
	if done_idx.has(idx):
		return
	var fid: int = int(panel[idx])
	var rect: Rect2 = panel_rects[idx]
	if fid == int(targets[part]):
		done_idx.append(idx)
		flash_idx = idx
		flash_good = true
		flash_t = 0.45
		streak += 1
		best_streak = maxi(best_streak, streak)
		var pts: int = 40 + streak * 5 + int(timer * 8.0)
		if targets.size() > 1 and part == targets.size() - 1:
			pts += 30  # pair completion bonus
		add_score(pts)
		popup_flip = not popup_flip
		var pp: Vector2 = rect.get_center() \
			+ Vector2(56.0 if popup_flip else -56.0, -6.0)
		pp.x = clampf(pp.x, 110.0, base_w() - 110.0)
		popup(pp, "+%d" % pts, Color(0.65, 1.0, 0.75))
		burst(rect.get_center(), Color(0.55, 1.0, 0.70), 18, 260.0)
		sfx("select", 1.0 + minf(float(streak), 10.0) * 0.05)
		sfx("pop", 1.2)
		buzz(20)
		if streak > 0 and streak % 5 == 0:
			popup(Vector2(base_w() * 0.5, 500.0),
				"STREAK x%d" % streak, accent())
			sfx("success", 1.15 + float(streak) * 0.02)
		part += 1
		part_age = 0.0
		if part >= targets.size():
			_signal_complete()
		else:
			_show_msg("One more — second flag!")
		return
	# wrong flag: streak breaks and the timer burns down
	wrong_total += 1
	streak = 0
	flash_idx = idx
	flash_good = false
	flash_t = 0.5
	timer = maxf(0.05, timer - 0.8)
	do_shake(6.0)
	buzz(60)
	sfx("fail", 1.0)
	popup(rect.get_center() + Vector2(0, -6.0), "WRONG FLAG",
		Color(1.0, 0.55, 0.48))
	if targets.size() > 1 and part + 1 < targets.size() \
			and fid == int(targets[part + 1]):
		_show_msg("In order — top flag first!")
	else:
		_show_msg("Not that flag — look again!")

func tick_game(delta: float) -> void:
	msg_t = maxf(0.0, msg_t - delta)
	flash_t = maxf(0.0, flash_t - delta)
	elapsed += delta
	if phase == "hoist":
		phase_t -= delta
		if phase_t <= 0.0:
			phase = "answer"
			sfx("tap", 1.4)
		return
	signal_age += delta
	part_age += delta
	timer -= delta
	if timer <= 0.0:
		timer = 0.0
		_on_repeat()

func press(pos: Vector2) -> void:
	pos -= _scene_off()  # Patch Pass 4 viewport
	_layout_panel()
	for i in panel_rects.size():
		if (panel_rects[i] as Rect2).has_point(pos):
			_tap_panel(i)
			return

func release(_pos: Vector2) -> void:
	pass

func drag(_pos: Vector2, _rel: Vector2) -> void:
	pass

func hud_text() -> String:
	var hearts_s: String = ""
	for k in 3:
		hearts_s += "♥" if k < hearts else "♡"
	return "Lv%d ⚑%d/%d %s" % [level, signals_done,
		signals_needed, hearts_s]

# ---------------------------------------------------------------- drawing
func _fpt(origin: Vector2, w: float, h: float, u: float, v: float,
		phase: float) -> Vector2:
	# point inside a flag; phase waves the fly end (ship flags),
	# phase 0 is a flat panel flag
	var wave: float = sin(phase + u * 4.5) * h * 0.07 * u
	return origin + Vector2(u * w, v * h + wave)

func _flag_poly(c: Control, origin: Vector2, w: float, h: float,
		uvs: Array, col: Color, phase: float) -> void:
	var pts := PackedVector2Array()
	for uv in uvs:
		var p: Vector2 = uv
		pts.append(_fpt(origin, w, h, p.x, p.y, phase))
	c.draw_polygon(pts, PackedColorArray([col]))

func _draw_flag(c: Control, rect: Rect2, fid: int,
		phase: float) -> void:
	var base: Color = FLAGS[fid][0]
	var pattern: int = int(FLAGS[fid][1])
	var ink_col: Color = FLAGS[fid][2]
	var o: Vector2 = rect.position
	var w: float = rect.size.x
	var h: float = rect.size.y
	_flag_poly(c, o, w, h, [Vector2(0, 0), Vector2(1, 0),
		Vector2(1, 1), Vector2(0, 1)], base, phase)
	match pattern:
		0:  # disc
			var pts: Array = []
			for k in 18:
				var a: float = float(k) / 18.0 * TAU
				pts.append(Vector2(0.5 + cos(a) * 0.20,
					0.5 + sin(a) * 0.30))
			_flag_poly(c, o, w, h, pts, ink_col, phase)
		1:  # cross
			_flag_poly(c, o, w, h, [Vector2(0.40, 0), Vector2(0.60, 0),
				Vector2(0.60, 1), Vector2(0.40, 1)], ink_col, phase)
			_flag_poly(c, o, w, h, [Vector2(0, 0.36), Vector2(1, 0.36),
				Vector2(1, 0.64), Vector2(0, 0.64)], ink_col, phase)
		2:  # horizontal stripes
			for k in 2:
				var v0: float = 0.17 + float(k) * 0.42
				_flag_poly(c, o, w, h, [Vector2(0, v0), Vector2(1, v0),
					Vector2(1, v0 + 0.24), Vector2(0, v0 + 0.24)],
					ink_col, phase)
		3:  # vertical stripes
			for k in 2:
				var u0: float = 0.17 + float(k) * 0.42
				_flag_poly(c, o, w, h, [Vector2(u0, 0),
					Vector2(u0 + 0.24, 0), Vector2(u0 + 0.24, 1),
					Vector2(u0, 1)], ink_col, phase)
		4:  # diamond
			_flag_poly(c, o, w, h, [Vector2(0.5, 0.10),
				Vector2(0.82, 0.5), Vector2(0.5, 0.90),
				Vector2(0.18, 0.5)], ink_col, phase)
		5:  # diagonal band
			_flag_poly(c, o, w, h, [Vector2(0, 0.72), Vector2(0.72, 0),
				Vector2(1, 0), Vector2(1, 0.28), Vector2(0.28, 1),
				Vector2(0, 1)], ink_col, phase)
		6:  # hoist triangle
			_flag_poly(c, o, w, h, [Vector2(0, 0), Vector2(0.58, 0.5),
				Vector2(0, 1)], ink_col, phase)
		7:  # checker
			for ry in 3:
				for rx in 4:
					if (rx + ry) % 2 == 0:
						continue
					var u0: float = float(rx) * 0.25
					var v0: float = float(ry) / 3.0
					_flag_poly(c, o, w, h, [Vector2(u0, v0),
						Vector2(u0 + 0.25, v0),
						Vector2(u0 + 0.25, v0 + 1.0 / 3.0),
						Vector2(u0, v0 + 1.0 / 3.0)], ink_col, phase)
	# border + hoist sleeve shading
	var edge := PackedVector2Array([
		_fpt(o, w, h, 0, 0, phase), _fpt(o, w, h, 1, 0, phase),
		_fpt(o, w, h, 1, 1, phase), _fpt(o, w, h, 0, 1, phase),
		_fpt(o, w, h, 0, 0, phase)])
	c.draw_polyline(edge, Color(0.05, 0.08, 0.14, 0.85), 3.5, true)
	c.draw_line(_fpt(o, w, h, 0.015, 0, phase),
		_fpt(o, w, h, 0.015, 1, phase), Color(0, 0, 0, 0.25), 5.0, true)

func _draw_ship_scene(c: Control) -> void:
	var scene := Rect2(24, 146, base_w() - 48.0, 366)
	rrect(c, scene.grow(4.0), 26, Color(0.06, 0.20, 0.36),
		Color(1, 1, 1, 0.30), 2)
	# sky bands + sun + clouds
	rrect(c, scene, 22, Color(0.36, 0.62, 0.85))
	c.draw_rect(Rect2(scene.position.x, scene.position.y + 120,
		scene.size.x, 110), Color(0.50, 0.72, 0.90))
	c.draw_circle(Vector2(628, 196), 30.0, Color(1.0, 0.88, 0.45))
	c.draw_circle(Vector2(628, 196), 42.0, Color(1.0, 0.88, 0.45, 0.30))
	for k in 3:
		var cx0: float = 110.0 + float(k) * 210.0 \
			+ sin(elapsed * 0.22 + float(k) * 2.0) * 9.0
		var cy0: float = 186.0 + float(k % 2) * 34.0
		for b in 3:
			c.draw_circle(Vector2(cx0 + float(b - 1) * 30.0,
				cy0 + (6.0 if b == 1 else 0.0)),
				24.0 - float(abs(b - 1)) * 5.0,
				Color(1, 1, 1, 0.88))
	# gulls
	for k in 4:
		var gx: float = 90.0 + float(k) * 150.0 \
			+ sin(elapsed * 0.7 + float(k) * 1.7) * 14.0
		var gy: float = 238.0 + float(k % 2) * 26.0 \
			+ cos(elapsed * 1.1 + float(k)) * 5.0
		var flap: float = sin(elapsed * 6.0 + float(k) * 2.0) * 6.0
		c.draw_line(Vector2(gx - 16, gy + flap), Vector2(gx, gy),
			Color(0.16, 0.24, 0.36), 3.5, true)
		c.draw_line(Vector2(gx, gy), Vector2(gx + 16, gy + flap),
			Color(0.16, 0.24, 0.36), 3.5, true)
	# distant harbour: lighthouse left, houses right
	var lh := Vector2(78, 402)
	for k in 4:
		rrect(c, Rect2(lh.x - 17, lh.y - 34 - float(k) * 30.0, 34, 30),
			3, Color(0.92, 0.30, 0.26) if k % 2 == 0
			else Color(0.97, 0.95, 0.90))
	rrect(c, Rect2(lh.x - 13, lh.y - 166, 26, 16), 4,
		Color(1.0, 0.88, 0.45), Color(0.20, 0.22, 0.30), 2)
	c.draw_polygon(PackedVector2Array([
		lh + Vector2(-18, -166), lh + Vector2(0, -186),
		lh + Vector2(18, -166)]),
		PackedColorArray([Color(0.20, 0.22, 0.34)]))
	var beam_a: float = sin(elapsed * 0.8) * 0.35
	c.draw_polygon(PackedVector2Array([
		lh + Vector2(0, -158),
		lh + Vector2(150, -158 + sin(beam_a) * 60.0 - 26.0),
		lh + Vector2(150, -158 + sin(beam_a) * 60.0 + 26.0)]),
		PackedColorArray([Color(1.0, 0.92, 0.55, 0.20)]))
	for k in 3:
		var hx: float = 560.0 + float(k) * 46.0
		var hh: float = 44.0 + float((k * 7) % 3) * 14.0
		rrect(c, Rect2(hx, 402 - hh, 40, hh), 4,
			[Color(0.92, 0.72, 0.52), Color(0.85, 0.55, 0.48),
			Color(0.62, 0.74, 0.88)][k])
		c.draw_polygon(PackedVector2Array([
			Vector2(hx - 4, 402 - hh), Vector2(hx + 20, 402 - hh - 18),
			Vector2(hx + 44, 402 - hh)]),
			PackedColorArray([Color(0.42, 0.26, 0.20)]))
		rrect(c, Rect2(hx + 13, 402 - hh + 14, 14, 16), 3,
			Color(1.0, 0.90, 0.55))
	# sea with moving wave crests
	c.draw_rect(Rect2(scene.position.x, 402, scene.size.x, 110),
		Color(0.10, 0.42, 0.66))
	for row in 3:
		var wy: float = 420.0 + float(row) * 30.0
		for k in 9:
			var wx: float = 52.0 + float(k) * 76.0 \
				+ fmod(elapsed * (14.0 + float(row) * 6.0), 76.0)
			if wx > base_w() - 44.0:
				wx -= 684.0
			c.draw_arc(Vector2(wx, wy), 17.0, PI * 1.08, PI * 1.92,
				12, Color(0.75, 0.92, 1.0, 0.55), 3.5, true)
	# --- the ship ---
	var bob: float = sin(elapsed * 1.7) * 4.0
	var hull_y: float = 424.0 + bob
	# mast + rigging
	var mast_x: float = 300.0
	c.draw_line(Vector2(mast_x, hull_y - 6), Vector2(150, hull_y + 26),
		Color(0.20, 0.16, 0.12, 0.75), 2.5, true)
	c.draw_line(Vector2(mast_x, hull_y - 6), Vector2(486, hull_y + 22),
		Color(0.20, 0.16, 0.12, 0.75), 2.5, true)
	c.draw_line(Vector2(mast_x, hull_y + 10),
		Vector2(mast_x, 168.0 + bob), Color(0.36, 0.24, 0.14), 9.0, true)
	c.draw_circle(Vector2(mast_x, 166.0 + bob), 8.0,
		Color(0.85, 0.62, 0.28))
	# furled sail under the yard
	c.draw_line(Vector2(mast_x - 78, 252.0 + bob),
		Vector2(mast_x + 78, 252.0 + bob), Color(0.36, 0.24, 0.14), 7.0, true)
	c.draw_polygon(PackedVector2Array([
		Vector2(mast_x - 72, 256.0 + bob),
		Vector2(mast_x + 72, 256.0 + bob),
		Vector2(mast_x + 58, 282.0 + bob),
		Vector2(mast_x - 58, 282.0 + bob)]),
		PackedColorArray([Color(0.96, 0.92, 0.82)]))
	for k in 5:
		var lx: float = mast_x - 52.0 + float(k) * 26.0
		c.draw_line(Vector2(lx, 258.0 + bob), Vector2(lx, 280.0 + bob),
			Color(0.78, 0.70, 0.56), 3.0, true)
	# hull + cabin + portholes
	c.draw_polygon(PackedVector2Array([
		Vector2(150, hull_y), Vector2(500, hull_y),
		Vector2(462, hull_y + 58), Vector2(196, hull_y + 58)]),
		PackedColorArray([Color(0.62, 0.30, 0.20)]))
	c.draw_polygon(PackedVector2Array([
		Vector2(150, hull_y), Vector2(500, hull_y),
		Vector2(492, hull_y + 16), Vector2(160, hull_y + 16)]),
		PackedColorArray([Color(0.80, 0.42, 0.26)]))
	rrect(c, Rect2(392, hull_y - 44, 84, 46), 8,
		Color(0.94, 0.90, 0.82), Color(0.42, 0.30, 0.20), 3)
	rrect(c, Rect2(404, hull_y - 34, 24, 22), 4, Color(0.55, 0.78, 0.92))
	rrect(c, Rect2(438, hull_y - 34, 24, 22), 4, Color(0.55, 0.78, 0.92))
	c.draw_line(Vector2(462, hull_y - 44), Vector2(462, hull_y - 78),
		Color(0.30, 0.30, 0.34), 12.0, true)
	for k in 3:
		var t: float = fmod(elapsed * 0.5 + float(k) * 0.33, 1.0)
		c.draw_circle(Vector2(462 + t * 34.0, hull_y - 86 - t * 36.0),
			7.0 + t * 9.0, Color(1, 1, 1, 0.55 - t * 0.4))
	for k in 5:
		var px: float = 218.0 + float(k) * 54.0
		c.draw_circle(Vector2(px, hull_y + 36), 11.0,
			Color(1.0, 0.88, 0.50))
		c.draw_arc(Vector2(px, hull_y + 36), 11.0, 0, TAU, 16,
			Color(0.36, 0.22, 0.14), 3.0, true)
	# sailor on deck waving at the signal
	var sailor := Vector2(228, hull_y - 2)
	c.draw_line(sailor, sailor + Vector2(-9, -34),
		Color(0.16, 0.28, 0.52), 11.0, true)
	c.draw_line(sailor, sailor + Vector2(10, -34),
		Color(0.16, 0.28, 0.52), 11.0, true)
	c.draw_line(sailor + Vector2(0, -34), sailor + Vector2(0, -66),
		Color(0.94, 0.94, 0.92), 17.0, true)
	c.draw_line(sailor + Vector2(0, -52), sailor + Vector2(0, -44),
		Color(0.88, 0.20, 0.18), 18.0, true)
	var wave_arm: float = sin(elapsed * 5.0) * 10.0
	c.draw_line(sailor + Vector2(2, -60),
		sailor + Vector2(26, -88 + wave_arm), Color(0.98, 0.80, 0.64),
		9.0, true)
	c.draw_line(sailor + Vector2(-2, -60), sailor + Vector2(-20, -38),
		Color(0.98, 0.80, 0.64), 9.0, true)
	c.draw_circle(sailor + Vector2(0, -80), 14.0,
		Color(0.98, 0.80, 0.64))
	c.draw_arc(sailor + Vector2(0, -84), 14.0, PI, TAU, 14,
		Color(0.98, 0.97, 0.94), 9.0, true)
	# --- hoisted signal flag(s) on the halyard ---
	# hoist animation: flags rise during the hoist phase
	var rise: float = 0.0
	if phase == "hoist":
		rise = (phase_t / 0.45) * 46.0
	var flag_w: float = 196.0
	var flag_h: float = 118.0 if targets.size() == 1 else 92.0
	for i in targets.size():
		var fy: float = 176.0 + bob + rise \
			+ float(i) * (flag_h + 14.0)
		var frect := Rect2(mast_x + 8.0, fy, flag_w, flag_h)
		# glow ring on the flag to answer next
		if phase == "answer" and i == part:
			var pulse: float = 0.5 + 0.3 * sin(elapsed * 6.0)
			rrect(c, frect.grow(9.0), 16, Color(1, 0.85, 0.3,
				0.28 * pulse + 0.14), Color(1.0, 0.85, 0.30), 4)
		_draw_flag(c, frect, int(targets[i]),
			elapsed * 5.2 + float(i) * 1.3)
		# halyard clips
		c.draw_circle(Vector2(mast_x + 6, fy + 8), 5.0,
			Color(0.30, 0.30, 0.34))
		c.draw_circle(Vector2(mast_x + 6, fy + flag_h - 8), 5.0,
			Color(0.30, 0.30, 0.34))
		if targets.size() > 1:
			# order badge
			var badge: Vector2 = Vector2(mast_x - 26.0,
				fy + flag_h * 0.5)
			var done_part: bool = i < part
			c.draw_circle(badge, 21.0,
				Color(0.30, 0.80, 0.45) if done_part
				else Color(0.10, 0.16, 0.34))
			c.draw_arc(badge, 21.0, 0, TAU, 20, Color.WHITE, 3.0, true)
			dtext(c, "✓" if done_part else str(i + 1), badge, 26,
				Color.WHITE)
	# SIGNAL label pill, clear of the flags
	rrect(c, Rect2(44, 160, 150, 44), 22, Color(0, 0, 0, 0.55))
	dtext(c, "SIGNAL", Vector2(119, 182), 27, accent())
	if repeats_this == 1:
		rrect(c, Rect2(44, 212, 150, 40), 20,
			Color(0.55, 0.16, 0.12, 0.85))
		dtext(c, "REPEATED!", Vector2(119, 232), 23,
			Color(1.0, 0.85, 0.70))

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
	_layout_panel()
	# legend strip under the HUD (top strip y18-74 stays clear)
	var legend := Rect2(24, 88, base_w() - 48.0, 46)
	rrect(c, legend, 22, Color(0.04, 0.11, 0.20, 0.92),
		Color(1, 1, 1, 0.30), 2)
	dtext(c, "Tap the matching flag!", Vector2(196, 111), 25,
		Color(1, 1, 1, 0.97))
	dtext(c, "streak x%d" % streak, Vector2(452, 111), 25, accent())
	dtext(c, "best %d" % best_streak, Vector2(596, 111), 25,
		accent2())
	_draw_ship_scene(c)
	# repeat timer bar (white centre label + shadow via dtext)
	var bar := Rect2(24, 526, base_w() - 48.0, 38)
	rrect(c, bar, 19, Color(0.04, 0.11, 0.20, 0.92),
		Color(1, 1, 1, 0.35), 2)
	var frac: float = clampf(timer / maxf(timer_max, 0.01), 0.0, 1.0)
	if phase == "answer" and frac > 0.02:
		var tcol: Color = Color(0.30, 0.78, 0.52) if timer > 1.4 \
			else Color(0.95, 0.40, 0.30)
		if timer <= 1.4 and sin(elapsed * 10.0) > 0.0:
			tcol = Color(1.0, 0.25, 0.20)
		rrect(c, Rect2(bar.position + Vector2(3, 3),
			Vector2((bar.size.x - 6.0) * frac, bar.size.y - 6.0)),
			16, tcol)
	dtext(c, "Hoisting…" if phase == "hoist"
		else "Answer before it repeats!  %.1fs" % maxf(timer, 0.0),
		bar.get_center(), 25, Color(1, 1, 1, 0.98))
	# message pill (clear of panel score popups below)
	if msg_t > 0.0 and msg != "":
		rrect(c, Rect2(base_w() / 2.0 - 230.0, 576, 460, 46), 22,
			Color(0, 0, 0, 0.52))
		dtext(c, msg, Vector2(base_w() / 2.0, 599), 25, accent())
	else:
		dtext(c, "YOUR FLAG PANEL", Vector2(base_w() / 2.0, 599), 25,
			Color(1, 1, 1, 0.92))
	# --- player's flag panel ---
	for i in panel.size():
		var rect: Rect2 = panel_rects[i]
		var is_done: bool = done_idx.has(i)
		rrect(c, rect, 20, Color(0.07, 0.16, 0.28, 0.96),
			Color(0.45, 1.0, 0.62) if is_done
			else Color(1, 1, 1, 0.35), 4 if is_done else 2)
		var frect: Rect2 = rect.grow(-16.0)
		_draw_flag(c, frect, int(panel[i]), 0.0)
		# little pole on each panel flag
		c.draw_line(Vector2(frect.position.x - 6, frect.position.y - 4),
			Vector2(frect.position.x - 6,
				frect.position.y + frect.size.y + 4),
			Color(0.55, 0.58, 0.62), 5.0, true)
		if is_done:
			var badge: Vector2 = rect.position \
				+ Vector2(rect.size.x - 26.0, 26.0)
			c.draw_circle(badge, 20.0, Color(0.30, 0.80, 0.45))
			c.draw_arc(badge, 20.0, 0, TAU, 20, Color.WHITE, 3.0, true)
			dtext(c, "✓", badge, 26, Color.WHITE)
		if flash_idx == i and flash_t > 0.0:
			var fcol: Color = Color(0.45, 1.0, 0.62) if flash_good \
				else Color(1.0, 0.35, 0.30)
			rrect(c, rect.grow(4.0), 22, Color(fcol, 0.22), fcol, 5)
			if not flash_good:
				var ctr: Vector2 = rect.get_center()
				c.draw_line(ctr + Vector2(-26, -26),
					ctr + Vector2(26, 26), Color(1.0, 0.30, 0.26),
					9.0, true)
				c.draw_line(ctr + Vector2(26, -26),
					ctr + Vector2(-26, 26), Color(1.0, 0.30, 0.26),
					9.0, true)
	# progress bar under the panel
	var grid_bottom: float = 634.0 + float(_panel_rows()) \
		* (190.0 if _panel_rows() == 2 else 138.0) \
		+ float(_panel_rows() - 1) * 16.0
	var pbar := Rect2(24, grid_bottom + 18.0, base_w() - 48.0, 34)
	rrect(c, pbar, 17, Color(0.04, 0.11, 0.20, 0.92),
		Color(1, 1, 1, 0.35), 2)
	var pfrac: float = clampf(float(signals_done)
		/ float(maxi(signals_needed, 1)), 0.0, 1.0)
	if pfrac > 0.02:
		rrect(c, Rect2(pbar.position + Vector2(3, 3),
			Vector2((pbar.size.x - 6.0) * pfrac, pbar.size.y - 6.0)),
			14, Color(0.92, 0.68, 0.16))
	dtext(c, "Signals %d/%d" % [signals_done, signals_needed],
		pbar.get_center(), 25, Color(1, 1, 1, 0.98))
	c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

func selftest_step(i: int) -> void:
	# Bot: reads the signal, then taps the matching panel flag with
	# human-ish pacing (waits ~0.9 s after the hoist, ~0.6 s for
	# the second flag of a pair), so it cannot finish the level
	# during the screenshot sequence.
	if phase != "answer":
		return
	if i % 5 != 0:
		return
	var wait_needed: float = 0.9 if part == 0 else 0.6
	if part_age < wait_needed:
		return
	for idx in panel.size():
		if int(panel[idx]) == int(targets[part]) \
				and not done_idx.has(idx):
			press(_scene_off() + ((panel_rects[idx] as Rect2).get_center()))
			return

# Menu motif (extracted verbatim from core draw_menu_art, "signalflag" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	center.y += 18
	# harbour signal: ship hoists a flag, your panel of
	# look-alike flags waits below, repeat timer running
	var sfr_panel := Rect2(center + Vector2(-196, -168),
		Vector2(392, 336))
	rrect(c, sfr_panel, 30, Color(0.36, 0.62, 0.85))
	# sun + clouds + gulls
	c.draw_circle(center + Vector2(150, -128), 26.0,
		Color(1.0, 0.88, 0.45))
	c.draw_circle(center + Vector2(150, -128), 37.0,
		Color(1.0, 0.88, 0.45, 0.30))
	for sfr_k in 2:
		var sfr_cx: float = -128.0 + float(sfr_k) * 150.0 \
			+ sin(time_alive * 0.22 + float(sfr_k) * 2.0) * 7.0
		for sfr_b in 3:
			c.draw_circle(center + Vector2(
				sfr_cx + float(sfr_b - 1) * 26.0,
				-132.0 + float(sfr_k) * 30.0
				+ (5.0 if sfr_b == 1 else 0.0)),
				21.0 - float(abs(sfr_b - 1)) * 4.0,
				Color(1, 1, 1, 0.88))
	for sfr_k2 in 3:
		var sfr_gx: float = -150.0 + float(sfr_k2) * 120.0 \
			+ sin(time_alive * 0.7 + float(sfr_k2) * 1.7) * 10.0
		var sfr_gy: float = -84.0 + float(sfr_k2 % 2) * 20.0
		var sfr_flap: float = sin(time_alive * 6.0
			+ float(sfr_k2) * 2.0) * 5.0
		c.draw_line(center + Vector2(sfr_gx - 14,
			sfr_gy + sfr_flap), center + Vector2(sfr_gx, sfr_gy),
			Color(0.16, 0.24, 0.36), 3.5, true)
		c.draw_line(center + Vector2(sfr_gx, sfr_gy),
			center + Vector2(sfr_gx + 14, sfr_gy + sfr_flap),
			Color(0.16, 0.24, 0.36), 3.5, true)
	# sea
	c.draw_rect(Rect2(center + Vector2(-196, 62),
		Vector2(392, 106)), Color(0.10, 0.42, 0.66))
	for sfr_row in 2:
		for sfr_k3 in 6:
			var sfr_wx: float = -168.0 + float(sfr_k3) * 66.0 \
				+ fmod(time_alive * 16.0, 66.0)
			if sfr_wx > 176.0:
				sfr_wx -= 396.0
			c.draw_arc(center + Vector2(sfr_wx,
				128.0 + float(sfr_row) * 26.0), 15.0,
				PI * 1.08, PI * 1.92, 12,
				Color(0.75, 0.92, 1.0, 0.55), 3.5, true)
	# ship: mast, furled sail, hull, cabin, sailor
	var sfr_bob: float = sin(time_alive * 1.7) * 3.0
	var sfr_mast: float = -64.0
	c.draw_line(center + Vector2(sfr_mast, 66 + sfr_bob),
		center + Vector2(-168, 88 + sfr_bob),
		Color(0.20, 0.16, 0.12, 0.75), 2.5, true)
	c.draw_line(center + Vector2(sfr_mast, 66 + sfr_bob),
		center + Vector2(96, 84 + sfr_bob),
		Color(0.20, 0.16, 0.12, 0.75), 2.5, true)
	c.draw_line(center + Vector2(sfr_mast, 78 + sfr_bob),
		center + Vector2(sfr_mast, -142 + sfr_bob),
		Color(0.36, 0.24, 0.14), 8.0, true)
	c.draw_circle(center + Vector2(sfr_mast, -144 + sfr_bob),
		7.0, Color(0.85, 0.62, 0.28))
	c.draw_line(center + Vector2(sfr_mast - 62, -18 + sfr_bob),
		center + Vector2(sfr_mast + 62, -18 + sfr_bob),
		Color(0.36, 0.24, 0.14), 6.0, true)
	c.draw_polygon(PackedVector2Array([
		center + Vector2(sfr_mast - 57, -14 + sfr_bob),
		center + Vector2(sfr_mast + 57, -14 + sfr_bob),
		center + Vector2(sfr_mast + 46, 8 + sfr_bob),
		center + Vector2(sfr_mast - 46, 8 + sfr_bob)]),
		PackedColorArray([Color(0.96, 0.92, 0.82)]))
	c.draw_polygon(PackedVector2Array([
		center + Vector2(-176, 76 + sfr_bob),
		center + Vector2(112, 76 + sfr_bob),
		center + Vector2(80, 122 + sfr_bob),
		center + Vector2(-140, 122 + sfr_bob)]),
		PackedColorArray([Color(0.62, 0.30, 0.20)]))
	c.draw_polygon(PackedVector2Array([
		center + Vector2(-176, 76 + sfr_bob),
		center + Vector2(112, 76 + sfr_bob),
		center + Vector2(105, 90 + sfr_bob),
		center + Vector2(-168, 90 + sfr_bob)]),
		PackedColorArray([Color(0.80, 0.42, 0.26)]))
	rrect(c, Rect2(center + Vector2(28, 38 + sfr_bob),
		Vector2(68, 40)), 8, Color(0.94, 0.90, 0.82),
		Color(0.42, 0.30, 0.20), 3)
	rrect(c, Rect2(center + Vector2(38, 47 + sfr_bob),
		Vector2(19, 18)), 4, Color(0.55, 0.78, 0.92))
	rrect(c, Rect2(center + Vector2(65, 47 + sfr_bob),
		Vector2(19, 18)), 4, Color(0.55, 0.78, 0.92))
	for sfr_k4 in 4:
		var sfr_px: float = -122.0 + float(sfr_k4) * 46.0
		c.draw_circle(center + Vector2(sfr_px, 104 + sfr_bob),
			9.5, Color(1.0, 0.88, 0.50))
		c.draw_arc(center + Vector2(sfr_px, 104 + sfr_bob),
			9.5, 0, TAU, 16, Color(0.36, 0.22, 0.14), 3.0, true)
	var sfr_sailor: Vector2 = center + Vector2(-118,
		76 + sfr_bob)
	c.draw_line(sfr_sailor, sfr_sailor + Vector2(-8, -28),
		Color(0.16, 0.28, 0.52), 10.0, true)
	c.draw_line(sfr_sailor, sfr_sailor + Vector2(9, -28),
		Color(0.16, 0.28, 0.52), 10.0, true)
	c.draw_line(sfr_sailor + Vector2(0, -28),
		sfr_sailor + Vector2(0, -55),
		Color(0.94, 0.94, 0.92), 15.0, true)
	c.draw_line(sfr_sailor + Vector2(0, -44),
		sfr_sailor + Vector2(0, -37),
		Color(0.88, 0.20, 0.18), 16.0, true)
	c.draw_line(sfr_sailor + Vector2(2, -50),
		sfr_sailor + Vector2(22, -74
			+ sin(time_alive * 5.0) * 8.0),
		Color(0.98, 0.80, 0.64), 8.0, true)
	c.draw_circle(sfr_sailor + Vector2(0, -67), 12.0,
		Color(0.98, 0.80, 0.64))
	c.draw_arc(sfr_sailor + Vector2(0, -70), 12.0, PI, TAU,
		14, Color(0.98, 0.97, 0.94), 8.0, true)
	# hoisted signal flag: red with white disc, waving,
	# glow ring + repeat-timer arc shrinking around it
	var sfr_flag := Rect2(center + Vector2(sfr_mast + 7,
		-138 + sfr_bob), Vector2(168, 100))
	var sfr_pulse: float = 0.5 + 0.3 * sin(time_alive * 6.0)
	rrect(c, sfr_flag.grow(9.0), 16,
		Color(1, 0.85, 0.3, 0.16 + 0.14 * sfr_pulse),
		Color(1.0, 0.85, 0.30), 4)
	var sfr_wave: float = sin(time_alive * 5.2) * 6.0
	c.draw_polygon(PackedVector2Array([
		sfr_flag.position,
		sfr_flag.position + Vector2(168, sfr_wave),
		sfr_flag.position + Vector2(168, 100 + sfr_wave),
		sfr_flag.position + Vector2(0, 100)]),
		PackedColorArray([Color(0.88, 0.20, 0.18)]))
	var sfr_disc: Vector2 = sfr_flag.get_center() \
		+ Vector2(0, sfr_wave * 0.5)
	c.draw_circle(sfr_disc, 30.0, Color(0.98, 0.97, 0.94))
	c.draw_arc(sfr_disc, 30.0, 0, TAU, 24,
		Color(0.05, 0.08, 0.14, 0.6), 3.0, true)
	var sfr_frac: float = 1.0 - fmod(time_alive * 0.22, 1.0)
	c.draw_arc(sfr_flag.get_center(), 84.0, -PI / 2.0,
		-PI / 2.0 + sfr_frac * TAU, 40,
		Color(1.0, 0.85, 0.30, 0.9), 6.0, true)
	# your panel: three look-alike flags along the bottom,
	# the matching one ringed in green
	var sfr_mini: Array = [
		[Color(0.88, 0.20, 0.18), 1, Color(0.98, 0.97, 0.94)],
		[Color(0.88, 0.20, 0.18), 0, Color(0.98, 0.97, 0.94)],
		[Color(0.98, 0.97, 0.94), 0, Color(0.88, 0.20, 0.18)]]
	for sfr_i in 3:
		var sfr_card := Rect2(center + Vector2(
			-182.0 + float(sfr_i) * 126.0, 104.0),
			Vector2(112, 56))
		rrect(c, sfr_card, 12, Color(0.07, 0.16, 0.28, 0.96),
			Color(0.45, 1.0, 0.62) if sfr_i == 1
			else Color(1, 1, 1, 0.4), 4 if sfr_i == 1 else 2)
		var sfr_fr: Rect2 = sfr_card.grow(-9.0)
		c.draw_rect(sfr_fr, sfr_mini[sfr_i][0])
		if int(sfr_mini[sfr_i][1]) == 1:
			c.draw_rect(Rect2(sfr_fr.position
				+ Vector2(sfr_fr.size.x * 0.40, 0),
				Vector2(sfr_fr.size.x * 0.20, sfr_fr.size.y)),
				sfr_mini[sfr_i][2])
			c.draw_rect(Rect2(sfr_fr.position
				+ Vector2(0, sfr_fr.size.y * 0.36),
				Vector2(sfr_fr.size.x, sfr_fr.size.y * 0.28)),
				sfr_mini[sfr_i][2])
		else:
			c.draw_circle(sfr_fr.get_center(), 13.0,
				sfr_mini[sfr_i][2])
		c.draw_rect(sfr_fr, Color(0.05, 0.08, 0.14, 0.85),
			false, 3.0)
		if sfr_i == 1:
			var sfr_badge: Vector2 = sfr_card.position \
				+ Vector2(sfr_card.size.x - 4.0, 2.0)
			c.draw_circle(sfr_badge, 15.0,
				Color(0.30, 0.80, 0.45))
			c.draw_arc(sfr_badge, 15.0, 0, TAU, 18,
				Color.WHITE, 3.0, true)
			dtext(c, "✓", sfr_badge, 20, Color.WHITE)
	rrect(c, sfr_panel, 30, Color(0, 0, 0, 0),
		Color(0.04, 0.14, 0.25), 8)
