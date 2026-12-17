# Kitchen Rhythm Band — each recipe is a rhythm track. Ingredient notes
# travel left-to-right along four horizontal recipe lanes toward the
# instrument stations on the stove: pot (low), pan, bowl and glass
# (high). Tap the right instrument as its note reaches the ring;
# "simmer" notes must be held. Distinct from rainfall's falling drops
# (#55), drum-circle call-and-response (#29) and train joint pairs
# (#81): horizontal lanes, named dishes with courses, hold notes.
extends "res://scripts/core.gd"

var notes: Array = []          # {lane, hit_t, dur, done, holding}
var song_t: float = 0.0
var travel: float = 2.8        # seconds a note takes to cross its lane
var beat: float = 0.64
var total_notes: int = 36
var hit_count: int = 0
var perfects: int = 0
var goods: int = 0
var misses: int = 0
var combo: int = 0
var best_combo: int = 0
var heat: float = 78.0         # stove heat; misses cool the dish
var finished: bool = false
var judge_text: String = ""
var judge_t: float = 0.0
var course: int = 0            # 0 starter, 1 main, 2 dessert
var msg: String = ""
var msg_t: float = 0.0
var popup_side: int = 1
var held: Array = [false, false, false, false]
var st_flash: Array = [0.0, 0.0, 0.0, 0.0]
var st_bad: Array = [0.0, 0.0, 0.0, 0.0]
var steam: Array = []          # {p, t}

var dishes: Array = ["Tomato Soup", "Pancake Stack", "Veggie Stir-Fry",
	"Cheese Omelette", "Berry Crumble", "Noodle Broth", "Garden Salad",
	"Mushroom Risotto", "Citrus Tart", "Spiced Curry", "Apple Pie",
	"Celebration Feast"]
# recipe phrases: digits = instrument lane, '.' = rest (a breath)
var phrases: Array = [
	"0.1.2.1.0.1.3.2.",
	"0.0.1.2.1.1.2.3.",
	"0.2.1.3.2.1.0.1.",
	"1.2.3.2.1.0.1.2.",
	"0.1.1.2.3.2.1.0.",
	"2.1.0.1.2.3.2.1.",
]
var lane_cols: Array[Color] = [Color(0.92, 0.32, 0.26), Color(0.98, 0.62, 0.20),
	Color(0.35, 0.78, 0.55), Color(0.35, 0.72, 0.95)]
var lane_names: Array = ["POT", "PAN", "BOWL", "GLASS"]
var lane_sub: Array = ["LOW", "MID", "HIGH", "TOP"]
var lane_pitches: Array = [0.66, 0.82, 1.0, 1.26]

func game_config() -> Dictionary:
	return {
		"title": "Kitchen Rhythm Band",
		"subtitle": "Every recipe is a song. Play the pots.",
		"howto": "Each dish is a rhythm track in three courses — starter, main and dessert. Ingredient notes travel along four lanes toward the stove, where the pot, pan, bowl and glass are your instruments, low to high.\n\nTap the right instrument on the stove as its note reaches the glowing ring. PERFECT and GOOD hits stoke the stove heat and build your combo; a MISS — or clattering the wrong instrument — cools the dish. Long simmer notes: press the instrument on the beat and keep holding until the steam tail passes.\n\nFinish the recipe with heat to spare. Later dishes play faster, with denser phrases, two-instrument chords and longer simmers.",
		"hint": "Tap the pot as notes arrive",
		"motif": "kitchenband",
		"has_levels": true,
		"bg_top": Color(0.16, 0.08, 0.10), "bg_bot": Color(0.32, 0.14, 0.12),
		"accent": Color(0.95, 0.38, 0.28), "accent2": Color(0.30, 0.80, 0.72),
		"panel": Color(0.20, 0.10, 0.10, 0.94),
	}

# ---------------------------------------------------------------- layout
func _lane_y(i: int) -> float:
	return 208.0 + float(i) * 98.0

func _station_x() -> float:
	return W() - 128.0

func _spawn_x() -> float:
	return 176.0

func _note_x(hit_t: float) -> float:
	var p := 1.0 - (hit_t - song_t) / travel
	return lerpf(_spawn_x(), _station_x(), p)

func _dish() -> String:
	return str(dishes[(level - 1) % dishes.size()])

func _multiplier() -> int:
	return mini(4, 1 + combo / 8)

func _resolved() -> int:
	return hit_count + misses

func reset_game() -> void:
	beat = maxf(0.40, 0.64 - float(level - 1) * 0.025)
	travel = maxf(1.9, 2.8 - float(level - 1) * 0.09)
	song_t = 0.0
	hit_count = 0
	perfects = 0
	goods = 0
	misses = 0
	combo = 0
	best_combo = 0
	heat = 78.0
	finished = false
	judge_text = ""
	judge_t = 0.0
	course = 0
	held = [false, false, false, false]
	st_flash = [0.0, 0.0, 0.0, 0.0]
	st_bad = [0.0, 0.0, 0.0, 0.0]
	steam.clear()
	msg = "%s — starter course!" % _dish()
	msg_t = 2.4
	# build the recipe track from its phrase, transposed each repeat
	var want := mini(56, 32 + level * 3)
	var phrase: String = str(phrases[(level - 1) % phrases.size()])
	notes.clear()
	var t := 2.0
	var step_i := 0
	var made := 0
	var since_hold := 0
	while made < want:
		var ch := phrase[step_i % phrase.length()]
		var transpose := (step_i / phrase.length()) % 4
		step_i += 1
		if ch == ".":
			t += beat
			continue
		var lane := (int(ch) + transpose) % 4
		since_hold += 1
		# a simmer hold every ~11 notes, with two beats to breathe after
		if since_hold >= 11 and made + 1 < want:
			since_hold = 0
			var dur := beat * (2.0 if level < 5 else 3.0)
			notes.append({"lane": lane, "hit_t": t, "dur": dur,
				"done": false, "holding": false})
			made += 1
			t += dur + beat * 1.5
			continue
		notes.append({"lane": lane, "hit_t": t, "dur": 0.0,
			"done": false, "holding": false})
		made += 1
		# later dishes: two-instrument chord on the same beat
		if level >= 4 and made < want and made % 10 == 0:
			notes.append({"lane": (lane + 2) % 4, "hit_t": t, "dur": 0.0,
				"done": false, "holding": false})
			made += 1
		t += beat
	total_notes = notes.size()

func _judge(lane: int, text: String, pts: int) -> void:
	judge_text = text
	judge_t = 0.85
	popup_side = -popup_side
	var px := _station_x() - 238.0 - (0.0 if popup_side > 0 else 176.0)
	if pts > 0:
		popup(Vector2(px, _lane_y(lane) - 6.0), "%s +%d" % [text, pts],
			accent2() if text == "PERFECT" else ink())
	else:
		popup(Vector2(px, _lane_y(lane) - 6.0), text, Color(1.0, 0.55, 0.5))

func _spoil_check() -> void:
	if heat <= 0.0 and not finished:
		finished = true
		game_over(false, "The %s went cold at note %d of %d. Best combo %d." % [
			_dish(), _resolved(), total_notes, best_combo])

func _miss(note: Dictionary, why: String) -> void:
	note["done"] = true
	note["holding"] = false
	misses += 1
	combo = 0
	heat -= 12.0
	var lane := int(note["lane"])
	st_bad[lane] = 1.0
	_judge(lane, why, 0)
	sfx("fail", 0.8)
	buzz(60)
	do_shake(5.0)
	_spoil_check()
	_check_end()

func _hit(note: Dictionary, err: float) -> void:
	var lane := int(note["lane"])
	hit_count += 1
	combo += 1
	best_combo = maxi(best_combo, combo)
	st_flash[lane] = 1.0
	var perfect := err <= 0.14
	var pts := (100 if perfect else 50) * _multiplier()
	if perfect:
		perfects += 1
		heat = minf(100.0, heat + 4.0)
	else:
		goods += 1
		heat = minf(100.0, heat + 2.0)
	add_score(pts)
	_judge(lane, "PERFECT" if perfect else "GOOD", pts)
	burst(Vector2(_station_x(), _lane_y(lane)), lane_cols[lane], 14, 240.0)
	sfx("collect", float(lane_pitches[lane]) * (1.0 if perfect else 0.94))
	buzz(18 if perfect else 12)

func press(pos: Vector2) -> void:
	pos -= _scene_off()  # Patch Pass 4 viewport
	if finished:
		return
	# instruments live in the stove column on the right
	if pos.x < W() - 262.0:
		return
	var lane := clampi(int(round((pos.y - 208.0) / 98.0)), 0, 3)
	if absf(pos.y - _lane_y(lane)) > 62.0:
		return
	held[lane] = true
	# nearest unhit note for this instrument inside the Good window
	var best: Dictionary = {}
	var best_err := 1e9
	var other_due := false
	for note in notes:
		var nd: Dictionary = note
		if bool(nd["done"]) or bool(nd["holding"]):
			continue
		var err := absf(song_t - float(nd["hit_t"]))
		if int(nd["lane"]) == lane:
			if err < best_err:
				best_err = err
				best = nd
		elif err <= 0.30:
			other_due = true
	if best.is_empty() or best_err > 0.30:
		# clatter: wrong instrument while a note is due costs more
		st_bad[lane] = maxf(float(st_bad[lane]), 0.7)
		combo = 0 if other_due else combo
		heat -= 6.0 if other_due else 2.0
		sfx("pop", float(lane_pitches[lane]) * 0.7)
		buzz(35)
		if other_due:
			_judge(lane, "CLATTER!", 0)
		_spoil_check()
		return
	if float(best["dur"]) > 0.0:
		best["holding"] = true   # simmer: judged now, bonus at the tail
		_hit(best, best_err)
	else:
		best["done"] = true
		_hit(best, best_err)
		_check_end()

func release(pos: Vector2) -> void:
	pos -= _scene_off()  # Patch Pass 4 viewport
	if pos.x < W() - 262.0:
		held = [false, false, false, false]
		return
	var lane := clampi(int(round((pos.y - 208.0) / 98.0)), 0, 3)
	held[lane] = false

func drag(_pos: Vector2, _rel: Vector2) -> void:
	pass

func _check_end() -> void:
	if finished or _resolved() < total_notes:
		return
	finished = true
	var bonus := int(maxf(heat, 0.0)) * 3 + perfects * 10
	add_score(bonus)
	game_over(true, "%s served! %d perfect, %d good, %d missed. Best combo %d, heat bonus +%d." % [
		_dish(), perfects, goods, misses, best_combo, bonus])

func tick_game(delta: float) -> void:
	if finished:
		return
	song_t += delta
	msg_t = maxf(0.0, msg_t - delta)
	judge_t = maxf(0.0, judge_t - delta)
	for i in 4:
		st_flash[i] = maxf(0.0, float(st_flash[i]) - delta * 2.8)
		st_bad[i] = maxf(0.0, float(st_bad[i]) - delta * 2.2)
	var si := steam.size() - 1
	while si >= 0:
		steam[si]["t"] = float(steam[si]["t"]) + delta
		if float(steam[si]["t"]) > 0.9:
			steam.remove_at(si)
		si -= 1
	# course changes at the thirds of the track
	var frac := float(_resolved()) / float(maxi(total_notes, 1))
	var new_course := 0 if frac < 0.34 else (1 if frac < 0.67 else 2)
	if new_course != course:
		course = new_course
		msg = "Main course!" if course == 1 else "Dessert course!"
		msg_t = 1.8
		sfx("select", 1.1)
	for note in notes:
		var nd: Dictionary = note
		if bool(nd["done"]):
			continue
		var lane := int(nd["lane"])
		if bool(nd["holding"]):
			var tail := float(nd["hit_t"]) + float(nd["dur"])
			if song_t >= tail - 0.08:
				nd["done"] = true
				nd["holding"] = false
				heat = minf(100.0, heat + 5.0)
				add_score(80 * _multiplier())
				popup(Vector2(_station_x() - 238.0, _lane_y(lane) - 6.0),
					"SIMMERED +%d" % (80 * _multiplier()), accent2())
				burst(Vector2(_station_x(), _lane_y(lane) - 30.0),
					Color(1, 1, 1, 0.9), 16, 200.0)
				sfx("collect", float(lane_pitches[lane]) * 1.2)
				_check_end()
			elif not bool(held[lane]):
				# let go early: the simmer breaks (head hit already counted,
				# so un-count it and record the miss)
				hit_count -= 1
				_miss(nd, "BROKE OFF")
			else:
				st_flash[lane] = maxf(float(st_flash[lane]), 0.6)
				if rng.randf() < delta * 14.0:
					steam.append({"p": Vector2(_station_x() + rng.randf_range(-26, 26),
						_lane_y(lane) - 44.0), "t": 0.0})
			if finished:
				return
		elif song_t > float(nd["hit_t"]) + 0.30:
			_miss(nd, "MISS")
			if finished:
				return
	_check_end()

func hud_text() -> String:
	return "Lv%d ♪%d/%d" % [level, _resolved(), total_notes]

# ---------------------------------------------------------------- drawing
func _ellipse(c: Control, center: Vector2, rx: float, ry: float, colr: Color) -> void:
	var pts := PackedVector2Array()
	for i in 36:
		var a := float(i) / 36.0 * TAU
		pts.append(center + Vector2(cos(a) * rx, sin(a) * ry))
	c.draw_polygon(pts, PackedColorArray([colr]))

func _ring(c: Control, center: Vector2, rx: float, ry: float, colr: Color, wd: float) -> void:
	var pts := PackedVector2Array()
	for k in 37:
		var a := float(k) / 36.0 * TAU
		pts.append(center + Vector2(cos(a) * rx, sin(a) * ry))
	c.draw_polyline(pts, colr, wd, true)

func _instrument(c: Control, lane: int, p: Vector2, s: float) -> void:
	# s = scale around 1.0; each instrument drawn centred on p
	var metal := Color(0.82, 0.85, 0.90)
	var dark := Color(0.30, 0.32, 0.38)
	if lane == 0:  # pot
		c.draw_polygon(PackedVector2Array([p + Vector2(-44, -16) * s,
			p + Vector2(44, -16) * s, p + Vector2(36, 40) * s,
			p + Vector2(-36, 40) * s]), PackedColorArray([accent()]))
		c.draw_rect(Rect2(p + Vector2(-44, -16) * s, Vector2(88, 12) * s),
			accent().darkened(0.25))
		_ellipse(c, p + Vector2(0, -18) * s, 46 * s, 12 * s, metal)
		c.draw_circle(p + Vector2(0, -30) * s, 9 * s, dark)
		c.draw_arc(p + Vector2(-48, 4) * s, 12 * s, PI * 0.5, PI * 1.5, 16, dark, 7 * s, true)
		c.draw_arc(p + Vector2(48, 4) * s, 12 * s, -PI * 0.5, PI * 0.5, 16, dark, 7 * s, true)
		c.draw_circle(p + Vector2(-16, 14) * s, 7 * s, Color(1, 1, 1, 0.35))
	elif lane == 1:  # pan
		c.draw_line(p + Vector2(30, 22) * s, p + Vector2(72, 52) * s, dark, 15 * s, true)
		c.draw_circle(p, 46 * s, dark)
		c.draw_circle(p, 38 * s, Color(0.42, 0.45, 0.52))
		c.draw_circle(p + Vector2(-8, -4) * s, 17 * s, Color(0.98, 0.80, 0.30))
		c.draw_circle(p + Vector2(-8, -4) * s, 9 * s, Color(0.95, 0.55, 0.15))
		c.draw_circle(p + Vector2(16, 12) * s, 8 * s, Color(0.92, 0.32, 0.26))
	elif lane == 2:  # bowl
		var pts := PackedVector2Array()
		for k in 21:
			var a := float(k) / 20.0 * PI
			pts.append(p + Vector2(cos(a) * 48, sin(a) * 40 - 14) * s)
		c.draw_polygon(pts, PackedColorArray([accent2()]))
		_ellipse(c, p + Vector2(0, -14) * s, 48 * s, 12 * s, accent2().lightened(0.35))
		_ellipse(c, p + Vector2(0, -15) * s, 38 * s, 8 * s, Color(0.98, 0.90, 0.72))
		c.draw_circle(p + Vector2(-16, -18) * s, 8 * s, Color(0.55, 0.35, 0.85))
		c.draw_circle(p + Vector2(4, -20) * s, 8 * s, Color(0.92, 0.32, 0.45))
		c.draw_circle(p + Vector2(20, -16) * s, 7 * s, Color(0.55, 0.35, 0.85))
		c.draw_line(p + Vector2(18, -34) * s, p + Vector2(44, -62) * s, metal, 8 * s, true)
		_ellipse(c, p + Vector2(48, -66) * s, 11 * s, 15 * s, metal)
	else:  # glass with spoon
		c.draw_polygon(PackedVector2Array([p + Vector2(-30, -42) * s,
			p + Vector2(30, -42) * s, p + Vector2(23, 42) * s,
			p + Vector2(-23, 42) * s]), PackedColorArray([Color(0.75, 0.92, 1.0, 0.55)]))
		c.draw_polygon(PackedVector2Array([p + Vector2(-27, -18) * s,
			p + Vector2(27, -18) * s, p + Vector2(23, 40) * s,
			p + Vector2(-23, 40) * s]), PackedColorArray([Color(0.98, 0.62, 0.20, 0.9)]))
		c.draw_line(p + Vector2(-30, -42) * s, p + Vector2(-23, 42) * s,
			Color(1, 1, 1, 0.9), 5 * s, true)
		c.draw_line(p + Vector2(30, -42) * s, p + Vector2(23, 42) * s,
			Color(1, 1, 1, 0.9), 5 * s, true)
		c.draw_line(p + Vector2(6, -20) * s, p + Vector2(34, -72) * s, metal, 7 * s, true)
		_ellipse(c, p + Vector2(38, -78) * s, 10 * s, 14 * s, metal)
		c.draw_circle(p + Vector2(-10, 6) * s, 5 * s, Color(1, 1, 1, 0.6))
		c.draw_circle(p + Vector2(8, 22) * s, 4 * s, Color(1, 1, 1, 0.6))

func _ingredient(c: Control, lane: int, p: Vector2, r: float) -> void:
	var colr: Color = lane_cols[lane]
	c.draw_circle(p + Vector2(3, 4), r, Color(0, 0, 0, 0.22))
	c.draw_circle(p, r, colr)
	c.draw_circle(p, r * 0.78, colr.lightened(0.25))
	if lane == 0:      # tomato
		c.draw_polygon(PackedVector2Array([p + Vector2(-11, -r * 0.72),
			p + Vector2(11, -r * 0.72), p + Vector2(0, -r * 0.38)]),
			PackedColorArray([Color(0.25, 0.65, 0.30)]))
		c.draw_line(p + Vector2(0, -r * 0.7), p + Vector2(3, -r * 1.02),
			Color(0.25, 0.55, 0.25), 5.0, true)
	elif lane == 1:    # lemon slice
		c.draw_circle(p, r * 0.62, Color(1.0, 0.92, 0.55))
		for k in 6:
			var a := float(k) * TAU / 6.0
			c.draw_line(p, p + Vector2(cos(a), sin(a)) * r * 0.6,
				Color(0.98, 0.75, 0.25), 4.0, true)
	elif lane == 2:    # berry cluster
		c.draw_circle(p + Vector2(-9, 6), r * 0.42, Color(0.45, 0.30, 0.80))
		c.draw_circle(p + Vector2(10, 6), r * 0.42, Color(0.55, 0.35, 0.88))
		c.draw_circle(p + Vector2(0, -8), r * 0.44, Color(0.62, 0.42, 0.95))
		c.draw_circle(p + Vector2(-4, -13), 4.0, Color(1, 1, 1, 0.8))
	else:              # herb leaf
		var pts := PackedVector2Array()
		for k in 17:
			var a := float(k) / 16.0 * TAU
			pts.append(p + Vector2(cos(a) * r * 0.42, sin(a) * r * 0.72))
		c.draw_polygon(pts, PackedColorArray([Color(0.30, 0.72, 0.38)]))
		c.draw_line(p + Vector2(0, -r * 0.66), p + Vector2(0, r * 0.66),
			Color(0.20, 0.52, 0.26), 4.0, true)
	# music stem so it reads as a note
	c.draw_line(p + Vector2(r * 0.82, r * 0.3), p + Vector2(r * 0.82, -r * 0.85),
		Color(1, 1, 1, 0.95), 5.0, true)
	c.draw_polygon(PackedVector2Array([p + Vector2(r * 0.82, -r * 0.85),
		p + Vector2(r * 1.28, -r * 0.58), p + Vector2(r * 0.82, -r * 0.34)]),
		PackedColorArray([Color(1, 1, 1, 0.95)]))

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
	var w := W()
	var h := H()
	var sx := _station_x()
	# kitchen wall with tiles
	rrect(c, Rect2(16, 94, w - 32, h - 110), 26, Color(0.96, 0.90, 0.80),
		Color(0.72, 0.55, 0.42), 4)
	for tx in range(1, 15):
		c.draw_line(Vector2(16 + tx * (w - 32) / 15.0, 100),
			Vector2(16 + tx * (w - 32) / 15.0, h - 24), Color(0.88, 0.80, 0.68), 2.0, true)
	for ty in range(1, 7):
		c.draw_line(Vector2(22, 94 + ty * (h - 110) / 7.0),
			Vector2(w - 22, 94 + ty * (h - 110) / 7.0), Color(0.88, 0.80, 0.68), 2.0, true)
	# wooden counter along the bottom
	rrect(c, Rect2(16, h - 86, w - 32, 70), 20, Color(0.62, 0.42, 0.26),
		Color(0.45, 0.29, 0.17), 4)
	for k in 9:
		c.draw_line(Vector2(60 + k * 132, h - 80), Vector2(60 + k * 132, h - 24),
			Color(0.52, 0.34, 0.20), 3.0, true)
	c.draw_set_transform(scene_off() - Vector2(ox(), 0.0), 0.0, Vector2.ONE)  # Patch Pass 4 viewport
	# info bar: dish + course, combo, heat meter, progress
	rrect(c, Rect2(32, 108, w - 64, 58), 24, panel_col(), Color(1, 1, 1, 0.25), 2)
	var dish_line := "%s · %s" % [_dish(), ["Starter", "Main", "Dessert"][course]]
	dtext(c, dish_line, Vector2(268, 137),
		29 if dish_line.length() <= 24 else 25, ink())
	dtext(c, "Combo %d x%d" % [combo, _multiplier()], Vector2(w * 0.52, 137), 29,
		accent2() if combo >= 8 else ink())
	dtext(c, "Heat", Vector2(w - 392, 126), 25, Color.WHITE, false)
	rrect(c, Rect2(w - 470, 140, 156, 18), 9, Color(0, 0, 0, 0.45))
	var heat_frac := clampf(heat / 100.0, 0.0, 1.0)
	if heat_frac > 0.01:
		rrect(c, Rect2(w - 470, 140, 156.0 * heat_frac, 18), 9,
			Color(0.45, 0.75, 1.0) if heat < 28.0 else Color(1.0, 0.55, 0.25))
	dtext(c, "♪ %d/%d" % [_resolved(), total_notes], Vector2(w - 222, 126), 27, ink(), false)
	rrect(c, Rect2(w - 288, 140, 132, 18), 9, Color(0, 0, 0, 0.45))
	var prog := float(_resolved()) / float(maxi(total_notes, 1))
	if prog > 0.01:
		rrect(c, Rect2(w - 288, 140, 132.0 * prog, 18), 9, accent2())
	# stove column behind the instruments
	rrect(c, Rect2(w - 248, 172, 216, 392), 28, Color(0.22, 0.20, 0.26),
		Color(0.45, 0.42, 0.52), 4)
	# lanes: recipe strips running to the stove
	for i in 4:
		var ly := _lane_y(i)
		var colr: Color = lane_cols[i]
		rrect(c, Rect2(44, ly - 40, w - 292, 80), 24, Color(colr, 0.16),
			Color(colr, 0.45), 2)
		# dashed centre line (the recipe staff)
		var dx := 76.0
		while dx < w - 272.0:
			c.draw_line(Vector2(dx, ly), Vector2(dx + 26, ly),
				Color(1, 1, 1, 0.55), 4.0, true)
			dx += 46.0
		# lane label pill at the left end
		rrect(c, Rect2(48, ly - 28, 112, 56), 20, panel_col(),
			Color(colr, 0.9), 3)
		dtext(c, str(lane_names[i]), Vector2(104, ly - 10), 26, ink())
		dtext(c, str(lane_sub[i]), Vector2(104, ly + 16), 21, colr.lightened(0.15), false)
		# burner + hit ring + instrument
		var fl := float(st_flash[i])
		var bad := float(st_bad[i])
		c.draw_circle(Vector2(sx, ly), 52.0, Color(0.13, 0.12, 0.16))
		_ring(c, Vector2(sx, ly), 44.0, 44.0, Color(0.55, 0.30, 0.22), 7.0)
		_ring(c, Vector2(sx, ly), 31.0, 31.0, Color(0.55, 0.30, 0.22, 0.8), 6.0)
		if heat > 25.0:
			var glow := 0.10 + 0.05 * sin(time_alive * 6.0 + float(i) * 1.7) + fl * 0.3
			c.draw_circle(Vector2(sx, ly), 48.0, Color(1.0, 0.55, 0.25, glow))
		var pulse := 1.0 + sin(time_alive * 4.0 + float(i) * 1.6) * 0.03 + fl * 0.10
		_ring(c, Vector2(sx, ly), 55.0 * pulse, 55.0 * pulse,
			Color(1, 0.3, 0.3) if bad > 0.03 else colr, 6.0)
		if bool(held[i]):
			c.draw_circle(Vector2(sx, ly), 55.0, Color(colr, 0.22))
		_instrument(c, i, Vector2(sx, ly + 4), 0.80 + fl * 0.08)
	# travelling ingredient notes (simmer tails first, then heads)
	for note in notes:
		var nd: Dictionary = note
		if bool(nd["done"]):
			continue
		var hit_t := float(nd["hit_t"])
		var dur := float(nd["dur"])
		if song_t < hit_t - travel or song_t > hit_t + dur + 0.30:
			continue
		var lane := int(nd["lane"])
		var ly := _lane_y(lane)
		var hx := minf(_note_x(hit_t), sx)
		if dur > 0.0:
			var tail_x := _note_x(hit_t + dur)
			var simmering := bool(nd["holding"])
			rrect(c, Rect2(tail_x, ly - 17, maxf(hx - tail_x, 8.0), 34), 17,
				Color(lane_cols[lane], 0.85 if simmering else 0.45),
				Color(1, 1, 1, 0.8), 2)
			rrect(c, Rect2((tail_x + hx) * 0.5 - 52.0, ly - 15.0, 104.0, 30.0),
				15, Color(0.05, 0.03, 0.03, 0.78))
			dtext(c, "SIMMER", Vector2((tail_x + hx) * 0.5, ly), 22,
				Color.WHITE, false)
		var near := clampf(1.0 - absf(song_t - hit_t) / 0.30, 0.0, 1.0)
		if near > 0.0 and not bool(nd["holding"]):
			c.draw_circle(Vector2(hx, ly), 44.0 + near * 14.0,
				Color(lane_cols[lane], 0.25 * near))
		_ingredient(c, lane, Vector2(hx, ly), 30.0)
	# steam puffs from simmering instruments
	for st in steam:
		var t := float(st["t"]) / 0.9
		var p: Vector2 = st["p"]
		c.draw_circle(p + Vector2(sin(t * 9.0) * 8.0, -t * 56.0),
			9.0 + t * 13.0, Color(1, 1, 1, 0.55 * (1.0 - t)))
	# judgement banner, clear of the lanes
	if judge_t > 0.0 and judge_text != "" and msg_t <= 0.0:
		var ja := clampf(judge_t / 0.85, 0.0, 1.0)
		rrect(c, Rect2(196, 550, 380, 50), 24, Color(0, 0, 0, 0.62 * ja))
		var jcol := accent2() if judge_text == "PERFECT" else (
			ink() if judge_text == "GOOD" else Color(1.0, 0.55, 0.5))
		jcol.a = ja
		dtext(c, judge_text, Vector2(386, 575), 38, jcol)
		if combo >= 4:
			dtext(c, "%d combo · x%d" % [combo, _multiplier()],
				Vector2(720, 575), 30, Color(0.35, 0.22, 0.16, 0.95 * ja), false)
	if msg != "" and msg_t > 0.0:
		rrect(c, Rect2(w * 0.5 - 290, 550, 580, 50), 24, Color(0, 0, 0, 0.58))
		dtext(c, msg, Vector2(w * 0.5, 575), 30, ink())
	c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)  # Patch Pass 4 viewport

func selftest_step(_i: int) -> void:
	# tap each instrument as its note arrives; hold simmers to the tail
	if finished:
		return
	for note in notes:
		var nd: Dictionary = note
		if bool(nd["done"]):
			continue
		var lane := int(nd["lane"])
		var pos := Vector2(_station_x(), _lane_y(lane))
		if bool(nd["holding"]):
			if song_t >= float(nd["hit_t"]) + float(nd["dur"]) - 0.01:
				release(pos + _scene_off())
			elif not bool(held[lane]):
				held[lane] = true
			continue
		var dt := float(nd["hit_t"]) - song_t
		if dt <= 0.017 and dt >= -0.10:
			press(pos + _scene_off())
			if float(nd["dur"]) <= 0.0:
				release(pos + _scene_off())

# Menu motif (extracted verbatim from core draw_menu_art, "kitchenband" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	# recipe lanes run left-to-right into the stove column:
	# pot, pan, bowl and glass wait as the instruments
	var krb_wall := Rect2(center + Vector2(-178, -142), Vector2(356, 284))
	rrect(c, krb_wall, 30, Color(0.96, 0.90, 0.80), Color(0.72, 0.55, 0.42), 5)
	for krb_k in range(1, 8):
		c.draw_line(center + Vector2(-178 + krb_k * 44.5, -136),
			center + Vector2(-178 + krb_k * 44.5, 136),
			Color(0.88, 0.80, 0.68), 2.0, true)
	# shelf of jars along the top
	c.draw_rect(Rect2(center + Vector2(-168, -104), Vector2(240, 9)),
		Color(0.62, 0.42, 0.26))
	var krb_jars: Array[Color] = [accent(), accent2(),
		Color(0.98, 0.72, 0.25), Color(0.55, 0.40, 0.85)]
	for krb_k in 4:
		var krb_jx: float = -146.0 + float(krb_k) * 56.0
		rrect(c, Rect2(center + Vector2(krb_jx, -136), Vector2(34, 32)), 8,
			Color(0.92, 0.95, 0.97), krb_jars[krb_k], 4)
		c.draw_rect(Rect2(center + Vector2(krb_jx + 3, -120), Vector2(28, 13)),
			krb_jars[krb_k])
	# stove column on the right
	rrect(c, Rect2(center + Vector2(88, -96), Vector2(82, 232)), 22,
		Color(0.22, 0.20, 0.26), Color(0.45, 0.42, 0.52), 4)
	var krb_cols: Array[Color] = [Color(0.92, 0.32, 0.26),
		Color(0.98, 0.62, 0.20), Color(0.35, 0.78, 0.55),
		Color(0.35, 0.72, 0.95)]
	for krb_i in 4:
		var krb_ly: float = -68.0 + float(krb_i) * 56.0
		var krb_col: Color = krb_cols[krb_i]
		# recipe lane strip with dashed staff line
		rrect(c, Rect2(center + Vector2(-168, krb_ly - 21), Vector2(252, 42)),
			18, Color(krb_col, 0.18), Color(krb_col, 0.55), 2)
		var krb_dx: float = -156.0
		while krb_dx < 66.0:
			c.draw_line(center + Vector2(krb_dx, krb_ly),
				center + Vector2(krb_dx + 16, krb_ly),
				Color(1, 1, 1, 0.6), 3.5, true)
			krb_dx += 30.0
		# burner ring + glow
		var krb_sp := center + Vector2(129, krb_ly)
		c.draw_circle(krb_sp, 27.0, Color(0.13, 0.12, 0.16))
		c.draw_circle(krb_sp, 25.0,
			Color(1.0, 0.55, 0.25, 0.16 + 0.06 * sin(time_alive * 6.0 + float(krb_i) * 1.7)))
		c.draw_arc(krb_sp, 27.0, 0, TAU, 36, krb_col, 4.5, true)
		# travelling ingredient note on each lane
		var krb_nx: float = -128.0 + fmod(float(krb_i) * 67.0
			+ time_alive * 34.0, 196.0)
		var krb_np := center + Vector2(krb_nx, krb_ly)
		c.draw_circle(krb_np + Vector2(2, 3), 16.0, Color(0, 0, 0, 0.20))
		c.draw_circle(krb_np, 16.0, krb_col)
		c.draw_circle(krb_np, 12.0, krb_col.lightened(0.28))
		c.draw_line(krb_np + Vector2(13, 5), krb_np + Vector2(13, -14),
			Color(1, 1, 1, 0.95), 4.0, true)
		c.draw_polygon(PackedVector2Array([krb_np + Vector2(13, -14),
			krb_np + Vector2(21, -9), krb_np + Vector2(13, -5)]),
			PackedColorArray([Color(1, 1, 1, 0.95)]))
	# the four instruments, low to high
	var krb_metal := Color(0.82, 0.85, 0.90)
	var krb_dark := Color(0.30, 0.32, 0.38)
	var krb_pot := center + Vector2(129, -66)
	c.draw_polygon(PackedVector2Array([krb_pot + Vector2(-23, -8),
		krb_pot + Vector2(23, -8), krb_pot + Vector2(19, 21),
		krb_pot + Vector2(-19, 21)]), PackedColorArray([accent()]))
	c.draw_arc(krb_pot + Vector2(0, -9), 24.0, PI, TAU, 24, krb_metal, 7.0, true)
	c.draw_circle(krb_pot + Vector2(0, -22), 5.5, krb_dark)
	c.draw_arc(krb_pot + Vector2(-25, 2), 7.0, PI * 0.5, PI * 1.5, 12, krb_dark, 4.5, true)
	c.draw_arc(krb_pot + Vector2(25, 2), 7.0, -PI * 0.5, PI * 0.5, 12, krb_dark, 4.5, true)
	var krb_pan := center + Vector2(124, -12)
	c.draw_line(krb_pan + Vector2(15, 11), krb_pan + Vector2(38, 27), krb_dark, 9.0, true)
	c.draw_circle(krb_pan, 24.0, krb_dark)
	c.draw_circle(krb_pan, 19.0, Color(0.42, 0.45, 0.52))
	c.draw_circle(krb_pan + Vector2(-4, -2), 9.0, Color(0.98, 0.80, 0.30))
	c.draw_circle(krb_pan + Vector2(-4, -2), 4.5, Color(0.95, 0.55, 0.15))
	var krb_bowl := center + Vector2(129, 44)
	var krb_bpts := PackedVector2Array()
	for krb_k in 17:
		var krb_a: float = float(krb_k) / 16.0 * PI
		krb_bpts.append(krb_bowl + Vector2(cos(krb_a) * 25.0,
			sin(krb_a) * 21.0 - 7.0))
	c.draw_polygon(krb_bpts, PackedColorArray([accent2()]))
	c.draw_circle(krb_bowl + Vector2(-8, -9), 5.0, Color(0.55, 0.35, 0.85))
	c.draw_circle(krb_bowl + Vector2(3, -11), 5.0, Color(0.92, 0.32, 0.45))
	c.draw_circle(krb_bowl + Vector2(13, -8), 4.5, Color(0.55, 0.35, 0.85))
	c.draw_line(krb_bowl + Vector2(10, -16), krb_bowl + Vector2(24, -32),
		krb_metal, 5.0, true)
	var krb_glass := center + Vector2(129, 100)
	c.draw_polygon(PackedVector2Array([krb_glass + Vector2(-16, -22),
		krb_glass + Vector2(16, -22), krb_glass + Vector2(12, 22),
		krb_glass + Vector2(-12, 22)]),
		PackedColorArray([Color(0.75, 0.92, 1.0, 0.55)]))
	c.draw_polygon(PackedVector2Array([krb_glass + Vector2(-14, -9),
		krb_glass + Vector2(14, -9), krb_glass + Vector2(12, 21),
		krb_glass + Vector2(-12, 21)]),
		PackedColorArray([Color(0.98, 0.62, 0.20, 0.92)]))
	c.draw_line(krb_glass + Vector2(3, -10), krb_glass + Vector2(18, -38),
		krb_metal, 4.5, true)
	c.draw_circle(krb_glass + Vector2(20, -41), 5.5, krb_metal)
	# counter strip along the bottom
	rrect(c, Rect2(center + Vector2(-178, 118), Vector2(356, 24)), 11,
		Color(0.62, 0.42, 0.26), Color(0.45, 0.29, 0.17), 3)
