# Category Word Rush — a category flashes up and the clock runs:
# tap words that belong to it from a mixed word-bank grid. Decoys
# from other categories and repeats of words you already named
# break your streak; a clean streak builds a score multiplier and
# every right word buys a little time back. Distinct from letter
# apples, crossword, anagram, synonym, rhyme, spelling, word
# ladder and hidden-word predecessors: the skill is fast category
# recall under pressure, remembering what you have already said.
extends "res://scripts/core.gd"

# name, banner colour, member words (kept unambiguous: no word
# belongs to two lists, so decoys are always honestly wrong).
const CATS: Array = [
	["Animals", Color(0.35, 0.85, 0.45),
		["Dog", "Cat", "Horse", "Elephant", "Tiger", "Rabbit",
		"Monkey", "Penguin", "Giraffe", "Zebra", "Kangaroo",
		"Octopus", "Butterfly", "Dolphin", "Owl", "Fox"]],
	["Fruits", Color(1.0, 0.55, 0.35),
		["Apple", "Banana", "Mango", "Grape", "Peach", "Pear",
		"Plum", "Melon", "Lychee", "Lemon", "Cherry", "Papaya",
		"Fig", "Guava", "Apricot", "Pineapple"]],
	["Vegetables", Color(0.55, 0.90, 0.40),
		["Carrot", "Potato", "Onion", "Cabbage", "Spinach",
		"Pumpkin", "Broccoli", "Garlic", "Pepper", "Cucumber",
		"Radish", "Turnip", "Leek", "Beetroot", "Cauliflower",
		"Eggplant"]],
	["Sports", Color(0.35, 0.70, 1.0),
		["Football", "Tennis", "Volleyball", "Boxing", "Swimming",
		"Golf", "Hockey", "Rugby", "Judo", "Cycling", "Skiing",
		"Archery", "Fencing", "Wrestling", "Badminton", "Karate"]],
	["Jobs", Color(1.0, 0.80, 0.35),
		["Doctor", "Teacher", "Farmer", "Baker", "Pilot",
		"Plumber", "Artist", "Singer", "Driver", "Nurse",
		"Tailor", "Butcher", "Painter", "Sailor", "Miner",
		"Lawyer"]],
	["Vehicles", Color(0.75, 0.55, 1.0),
		["Bicycle", "Bus", "Train", "Truck", "Helicopter",
		"Scooter", "Tram", "Submarine", "Tractor", "Caravan",
		"Ambulance", "Ferry", "Rocket", "Sledge", "Rickshaw",
		"Forklift"]],
	["Instruments", Color(1.0, 0.45, 0.65),
		["Piano", "Guitar", "Violin", "Trumpet", "Flute",
		"Drums", "Harp", "Cello", "Banjo", "Clarinet", "Oboe",
		"Trombone", "Harmonica", "Sitar", "Bagpipes", "Xylophone"]],
	["Countries", Color(0.40, 0.85, 0.85),
		["Brazil", "Canada", "Egypt", "France", "India",
		"Japan", "Kenya", "Mexico", "Norway", "Pakistan",
		"Spain", "Greece", "Peru", "Poland", "Vietnam",
		"Morocco"]],
	["Kitchen Items", Color(1.0, 0.65, 0.40),
		["Kettle", "Toaster", "Fridge", "Oven", "Blender",
		"Saucepan", "Colander", "Whisk", "Ladle", "Grater",
		"Teapot", "Cutlery", "Chopping Board", "Rolling Pin",
		"Freezer", "Microwave"]],
	["Clothes", Color(0.95, 0.55, 0.85),
		["Jacket", "Scarf", "Gloves", "Trousers", "Dress",
		"Shirt", "Socks", "Hat", "Coat", "Skirt", "Sweater",
		"Shorts", "Pyjamas", "Belt", "Tie", "Boots"]],
	["Weather", Color(0.55, 0.80, 1.0),
		["Rain", "Snow", "Thunder", "Lightning", "Fog", "Hail",
		"Sunshine", "Storm", "Breeze", "Frost", "Drought",
		"Rainbow", "Cloud", "Heatwave", "Monsoon", "Drizzle"]],
	["Body Parts", Color(1.0, 0.60, 0.55),
		["Elbow", "Knee", "Shoulder", "Finger", "Ankle",
		"Chin", "Forehead", "Wrist", "Thumb", "Heel", "Neck",
		"Waist", "Cheek", "Tongue", "Ribcage", "Eyelash"]],
	["School Items", Color(0.65, 0.90, 0.60),
		["Pencil", "Ruler", "Notebook", "Eraser", "Backpack",
		"Compass", "Protractor", "Textbook", "Scissors",
		"Glue", "Crayon", "Calculator", "Whiteboard", "Desk",
		"Stapler", "Highlighter"]],
	["Flowers", Color(1.0, 0.50, 0.75),
		["Rose", "Tulip", "Daisy", "Sunflower", "Lily",
		"Orchid", "Violet", "Jasmine", "Lavender", "Marigold",
		"Daffodil", "Poppy", "Azalea", "Carnation", "Hibiscus",
		"Lotus"]],
]

var cat_idx: int = 0
var grid: Array = []       # 12 x {word, kind, flash, flash_t, age}
# kind: 0 = fresh in-category, 1 = decoy, 2 = already named (repeat)
var used: Dictionary = {}  # word -> true, in naming order via used_list
var used_list: Array = []
var streak: int = 0
var best_streak: int = 0
var correct_count: int = 0
var target: int = 10
var hearts: int = 3
var time_left: float = 48.0
var time_total: float = 48.0
var clock: float = 0.0
var msg: String = ""
var msg_t: float = 0.0
var msg_good: bool = true
var ended: bool = false
var banner_pop: float = 0.0
var last_cat: int = -1

func game_config() -> Dictionary:
	return {
		"title": "Category Word Rush",
		"subtitle": "Name category words fast.",
		"howto": "A category flashes up — Animals, Fruits, Jobs and more. Tap words in the grid that belong to it before the clock runs out. Name enough words to clear the round.\n\nWatch out: the grid mixes in decoy words from other categories, and words you have already named come back around. A decoy costs a heart, a repeat costs time, and either one breaks your streak. Clean streaks build a score multiplier up to x5, and every right word adds a little time back. Your named words are listed under the grid — check before you tap.\n\nLater rounds ask for more words in less time, with more decoys.",
		"hint": "Tap only category words!",
		"motif": "categoryrush",
		"has_levels": true,
		"bg_top": Color(0.078, 0.106, 0.239), "bg_bot": Color(0.141, 0.063, 0.251),
		"accent": Color(1.0, 0.824, 0.247), "accent2": Color(1.0, 0.365, 0.561),
		"panel": Color(0.086, 0.102, 0.220, 0.94),
	}

func hud_text() -> String:
	return "Lv%d %d/%d x%d" % [level, correct_count, target,
		multiplier()]

func multiplier() -> int:
	return mini(1 + streak / 4, 5)

func _cat_words() -> Array:
	return CATS[cat_idx][2]

func _cat_name() -> String:
	return str(CATS[cat_idx][0])

func _cat_col() -> Color:
	return CATS[cat_idx][1]

func reset_game() -> void:
	target = 9 + mini(level, 5)
	time_total = maxf(50.0 - float(level) * 2.0, 34.0)
	time_left = time_total
	hearts = 3
	streak = 0
	best_streak = 0
	correct_count = 0
	used.clear()
	used_list.clear()
	clock = 0.0
	msg = ""
	msg_t = 0.0
	ended = false
	banner_pop = 1.0
	# A fresh category each round, never the same twice in a row.
	cat_idx = rng.randi() % CATS.size()
	if cat_idx == last_cat:
		cat_idx = (cat_idx + 1 + rng.randi() % (CATS.size() - 1)) \
			% CATS.size()
	last_cat = cat_idx
	_build_grid()

func _decoy_word() -> String:
	# A word from some other category — honestly off-category.
	for tries in 24:
		var other: int = rng.randi() % CATS.size()
		if other == cat_idx:
			continue
		var words: Array = CATS[other][2]
		var w: String = str(words[rng.randi() % words.size()])
		if not _in_grid(w):
			return w
	return "Zebra" if cat_idx != 0 else "Apple"

func _in_grid(word: String) -> bool:
	for cell_v in grid:
		var cell: Dictionary = cell_v
		if str(cell["word"]) == word:
			return true
	return false

func _fresh_word() -> String:
	var options: Array = []
	for w_v in _cat_words():
		var w: String = str(w_v)
		if not used.has(w) and not _in_grid(w):
			options.append(w)
	if options.is_empty():
		return ""
	return str(options[rng.randi() % options.size()])

func _repeat_word() -> String:
	var options: Array = []
	for w_v in used_list:
		var w: String = str(w_v)
		if not _in_grid(w):
			options.append(w)
	if options.is_empty():
		return ""
	return str(options[rng.randi() % options.size()])

func _make_cell(kind: int) -> Dictionary:
	var word: String = ""
	if kind == 0:
		word = _fresh_word()
		if word == "":
			kind = 1
	if kind == 2:
		word = _repeat_word()
		if word == "":
			kind = 0
			word = _fresh_word()
			if word == "":
				kind = 1
	if kind == 1:
		word = _decoy_word()
	return {"word": word, "kind": kind, "flash": 0,
		"flash_t": 0.0, "age": 0.0}

func _build_grid() -> void:
	grid.clear()
	var decoys: int = mini(4 + level / 2, 6)
	var kinds: Array = []
	for i in 12 - decoys:
		kinds.append(0)
	for i in decoys:
		kinds.append(1)
	kinds.shuffle()
	for kind_v in kinds:
		grid.append(_make_cell(int(kind_v)))

func _replenish(idx: int) -> void:
	# Replace a tapped chip. Mostly fresh words, some decoys, and
	# already-named words creep back as repeat traps — but always
	# keep at least four fresh category words on the board.
	grid[idx] = {"word": "", "kind": 1, "flash": 0,
		"flash_t": 0.0, "age": 0.0}
	var fresh: int = 0
	for cell_v in grid:
		var cell: Dictionary = cell_v
		if int(cell["kind"]) == 0 and str(cell["word"]) != "":
			fresh += 1
	var kind: int = 0
	var roll: float = rng.randf()
	if fresh < 4:
		kind = 0
	elif roll < 0.30:
		kind = 1
	elif roll < 0.52 and used_list.size() >= 2:
		kind = 2
	grid[idx] = _make_cell(kind)

func _set_msg(text: String, good: bool) -> void:
	msg = text
	msg_good = good
	msg_t = 2.2

func _chip_rect(idx: int) -> Rect2:
	var col: int = idx % 3
	var row: int = idx / 3
	return Rect2(24.0 + float(col) * 228.0,
		348.0 + float(row) * 122.0, 212.0, 106.0)

func press(pos: Vector2) -> void:
	pos -= _scene_off()  # Patch Pass 3 viewport
	if ended:
		return
	for idx in grid.size():
		if _chip_rect(idx).has_point(pos):
			_tap_chip(idx)
			return

func _tap_chip(idx: int) -> void:
	var cell: Dictionary = grid[idx]
	var word: String = str(cell["word"])
	var kind: int = int(cell["kind"])
	var ctr: Vector2 = _chip_rect(idx).get_center()
	var pop := Vector2(clampf(ctr.x, 190.0, 530.0),
		clampf(ctr.y - 76.0, 300.0, 780.0))
	if kind == 0 and not used.has(word):
		used[word] = true
		used_list.append(word)
		streak += 1
		best_streak = maxi(best_streak, streak)
		correct_count += 1
		var pts: int = 10 * multiplier()
		add_score(pts, pop, accent())
		if streak > 0 and streak % 4 == 0:
			popup(pop + Vector2(0, -64),
				"Streak x%d!" % multiplier(),
				Color(0.55, 1.0, 0.62))
		time_left = minf(time_left + 0.7, time_total + 6.0)
		burst(ctr, _cat_col(), 16, 230.0)
		sfx("collect", 1.0 + float(mini(streak, 10)) * 0.05)
		buzz(20)
		_set_msg("%s — yes! %d/%d" % [word, correct_count, target],
			true)
		_replenish(idx)
		_update_hud()
		if correct_count >= target and not ended:
			ended = true
			var bonus: int = int(time_left) * 5 + hearts * 50
			add_score(bonus, Vector2(360, 300), accent2())
			popup(Vector2(360, 236), "Category cleared!", accent())
			game_over(true,
				"Named %d %s words with a best streak of %d."
				% [correct_count, _cat_name(), best_streak])
		return
	# A mistake: flash the chip, break the streak, pay the price.
	cell["flash"] = 1
	cell["flash_t"] = 0.55
	var lost_streak: int = streak
	streak = 0
	do_shake(6.0)
	sfx("fail", 0.85)
	buzz(70)
	if kind == 2 or used.has(word):
		time_left = maxf(time_left - 3.0, 0.0)
		popup(pop, "Repeat!", Color(1.0, 0.62, 0.45))
		_set_msg("Repeat! %s was already named" % word, false)
	else:
		hearts -= 1
		time_left = maxf(time_left - 2.0, 0.0)
		popup(pop, "Off-category!", Color(1.0, 0.62, 0.45))
		_set_msg("%s is not %s!" % [word, _cat_name()], false)
	if lost_streak >= 4:
		popup(pop + Vector2(0, -64), "Streak lost",
			Color(1.0, 0.80, 0.45))
	_replenish(idx)
	_update_hud()
	if hearts <= 0 and not ended:
		ended = true
		game_over(false,
			"Out of hearts at %d of %d %s words."
			% [correct_count, target, _cat_name()])

func tick_game(delta: float) -> void:
	if ended:
		return
	clock += delta
	msg_t = maxf(0.0, msg_t - delta)
	banner_pop = maxf(0.0, banner_pop - delta * 2.2)
	time_left -= delta
	for cell_v in grid:
		var cell: Dictionary = cell_v
		cell["age"] = float(cell["age"]) + delta
		if float(cell["flash_t"]) > 0.0:
			cell["flash_t"] = float(cell["flash_t"]) - delta
			if float(cell["flash_t"]) <= 0.0:
				cell["flash"] = 0
	if time_left <= 0.0 and not ended:
		ended = true
		sfx("gameover", 0.9)
		game_over(false,
			"Time! Named %d of %d %s words, best streak %d."
			% [correct_count, target, _cat_name(), best_streak])

# ---------------------------------------------------------------- drawing
func draw_flame(c: Control, p: Vector2, s: float,
		lit: bool) -> void:
	var outer: Color = Color(1.0, 0.52, 0.18) if lit \
		else Color(1, 1, 1, 0.16)
	var flick: float = sin(time_alive * 9.0 + p.x * 0.1) * s * 0.06 \
		if lit else 0.0
	var pts := PackedVector2Array()
	for i in 20:
		var t: float = float(i) / 20.0
		var a: float = t * TAU
		var r: float = s * (0.62 + 0.38 * sin(a + PI * 0.5))
		pts.append(p + Vector2(cos(a) * r * 0.72 + flick * t,
			sin(a) * r))
	c.draw_polygon(pts, PackedColorArray([outer]))
	if lit:
		var inner := PackedVector2Array()
		for i in 16:
			var a2: float = float(i) / 16.0 * TAU
			var r2: float = s * 0.34 * (0.7 + 0.3 * sin(a2 + PI * 0.5))
			inner.append(p + Vector2(cos(a2) * r2 * 0.72,
				s * 0.30 + sin(a2) * r2))
		c.draw_polygon(inner,
			PackedColorArray([Color(1.0, 0.85, 0.35)]))

# Patch Pass 3 viewport: fixed 720x1280 scene centred on tall/wide/
# tablet screens. draw_game draws at +_scene_off(), press/drag/release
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
	var w: float = 720.0  # fixed scene width, Patch Pass 3
	# category banner with a pop-in scale
	var pop_s: float = 1.0 + banner_pop * 0.10
	var bw: float = 640.0 * pop_s
	var banner := Rect2(w / 2.0 - bw / 2.0, 104, bw, 128)
	rrect(c, banner, 30, Color(0.10, 0.12, 0.30, 0.95),
		_cat_col(), 4)
	dtext(c, "NAME THE CATEGORY", Vector2(w / 2.0, 140), 26,
		Color(1, 1, 1, 0.92))
	dtext(c, _cat_name().to_upper(), Vector2(w / 2.0, 192), 56,
		_cat_col())
	# clock bar
	var frac: float = clampf(time_left / time_total, 0.0, 1.0)
	rrect(c, Rect2(40, 250, w - 80, 26), 13, Color(1, 1, 1, 0.16))
	if frac > 0.01:
		rrect(c, Rect2(40, 250, (w - 80) * frac, 26), 13,
			Color(0.96, 0.40, 0.35) if time_left < 10.0
			else accent())
	rrect(c, Rect2(w / 2.0 - 46, 248, 92, 30), 15, Color(0, 0, 0, 0.55))
	dtext(c, "%ds" % maxi(0, int(ceil(time_left))),
		Vector2(w / 2.0, 263), 22, Color.WHITE)
	# hearts left, streak flames centre, multiplier right
	for i in 3:
		c.draw_polygon(heart_points(
			Vector2(66.0 + float(i) * 48.0, 310), 17.0),
			PackedColorArray([Color(0.96, 0.36, 0.42) if i < hearts
				else Color(1, 1, 1, 0.18)]))
	for i in 5:
		draw_flame(c, Vector2(268.0 + float(i) * 46.0, 310), 17.0,
			streak >= (i + 1) * 2)
	dtext(c, "x%d" % multiplier(), Vector2(636, 310), 38,
		accent() if multiplier() > 1 else Color(1, 1, 1, 0.55))
	# word-bank grid
	for idx in grid.size():
		var cell: Dictionary = grid[idx]
		var word: String = str(cell["word"])
		var r: Rect2 = _chip_rect(idx)
		var age: float = float(cell["age"])
		var grow: float = clampf(age * 5.0, 0.0, 1.0)
		var rr: Rect2 = r.grow(-(1.0 - grow) * 26.0)
		var shake_x: float = 0.0
		if int(cell["flash"]) == 1:
			shake_x = sin(time_alive * 55.0) * 5.0
		rr.position.x += shake_x
		var fill: Color = Color(0.13, 0.16, 0.36, 0.96)
		var edge: Color = Color(1, 1, 1, 0.30)
		if int(cell["flash"]) == 1:
			fill = Color(0.55, 0.16, 0.18, 0.97)
			edge = Color(1.0, 0.45, 0.40)
		rrect(c, rr, 24, fill, edge, 3)
		var fsize: int = 36
		if word.length() > 12:
			fsize = 22
		elif word.length() > 10:
			fsize = 26
		elif word.length() > 8:
			fsize = 28
		elif word.length() > 7:
			fsize = 30
		fsize = maxi(12, int(float(fsize) * grow))
		dtext(c, word, rr.get_center(), fsize, Color.WHITE)
	# named-words strip: the repeat trap is fair because this shows
	var strip := Rect2(24, 852, w - 48, 118)
	rrect(c, strip, 24, Color(0, 0, 0, 0.38),
		Color(1, 1, 1, 0.18), 2)
	dtext(c, "ALREADY NAMED %d/%d" % [correct_count, target],
		Vector2(w / 2.0, 880), 24, accent())
	if used_list.is_empty():
		dtext(c, "nothing yet — start tapping!",
			Vector2(w / 2.0, 926), 26, Color(1, 1, 1, 0.85))
	else:
		var show: Array = used_list.slice(
			maxi(0, used_list.size() - 14))
		var line1: String = ""
		var line2: String = ""
		for i in show.size():
			var piece: String = str(show[i])
			if i < 7:
				line1 = piece if line1 == "" else line1 + " · " + piece
			else:
				line2 = piece if line2 == "" else line2 + " · " + piece
		var fs1: int = 23
		while fs1 > 16 and font_bold.get_string_size(line1,
				HORIZONTAL_ALIGNMENT_LEFT, -1, fs1).x > 640.0:
			fs1 -= 1
		dtext(c, line1, Vector2(w / 2.0, 916), fs1,
			Color(1, 1, 1, 0.92))
		if line2 != "":
			var fs2: int = 23
			while fs2 > 16 and font_bold.get_string_size(line2,
					HORIZONTAL_ALIGNMENT_LEFT, -1, fs2).x > 640.0:
				fs2 -= 1
			dtext(c, line2, Vector2(w / 2.0, 948), fs2,
				Color(1, 1, 1, 0.92))
	# status pill
	var pill := Rect2(60, 992, w - 120, 54)
	rrect(c, pill, 27,
		Color(0.12, 0.42, 0.24, 0.92) if msg_good
		else Color(0.55, 0.18, 0.20, 0.92)
		if msg_t > 0.0 else Color(0, 0, 0, 0.42))
	var status: String = "Tap a %s word!" % _cat_name()
	if msg_t > 0.0 and msg != "":
		status = msg
	dtext(c, status, Vector2(w / 2.0, 1019), 27, Color.WHITE)
	c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

func selftest_step(i: int) -> void:
	# Bot reads the grid and taps a fresh category word roughly
	# every 20 steps — fast enough to score, paced so it cannot
	# clear the 10-word round inside the screenshot sequence.
	if ended or i < 10 or i % 20 != 10:
		return
	for idx in grid.size():
		var cell: Dictionary = grid[idx]
		if int(cell["kind"]) == 0 \
				and not used.has(str(cell["word"])):
			press(_scene_off() + (_chip_rect(idx).get_center()))
			return

# Menu motif (extracted verbatim from core draw_menu_art, "categoryrush" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	center.y += 26
	# category rush panel: the ANIMALS banner, a word-bank
	# grid with one decoy crossed out, streak flames and
	# the clock bar draining
	var cwr_panel := Rect2(center + Vector2(-196, -152),
		Vector2(392, 304))
	rrect(c, cwr_panel, 30, Color(0.08, 0.10, 0.24))
	# confetti dots in the panel corners
	for cwr_dot in 10:
		var cwr_dx: float = -178.0 + float(cwr_dot % 5) * 89.0
		var cwr_dy: float = -134.0 \
			+ float(cwr_dot / 5) * 268.0
		c.draw_circle(center + Vector2(cwr_dx, cwr_dy), 5.0,
			[accent(), accent2(),
			Color(0.35, 0.85, 0.45)][cwr_dot % 3])
	# category banner
	var cwr_banner := Rect2(center + Vector2(-158, -136),
		Vector2(316, 76))
	rrect(c, cwr_banner, 24, Color(0.10, 0.12, 0.30),
		Color(0.35, 0.85, 0.45), 4)
	dtext(c, "NAME THE CATEGORY",
		center + Vector2(0, -114), 21,
		Color(1, 1, 1, 0.92))
	dtext(c, "ANIMALS", center + Vector2(0, -84), 40,
		Color(0.35, 0.85, 0.45))
	# clock bar, draining with a pulse
	rrect(c, Rect2(center + Vector2(-158, -48),
		Vector2(316, 18)), 9, Color(1, 1, 1, 0.16))
	var cwr_frac: float = 0.68 \
		+ sin(time_alive * 2.4) * 0.05
	rrect(c, Rect2(center + Vector2(-158, -48),
		Vector2(316.0 * cwr_frac, 18)), 9, accent())
	# word-bank chips: five animals, one decoy crossed
	var cwr_words: Array = ["Dog", "Cat", "Piano",
		"Horse", "Owl", "Fox"]
	for cwr_i in 6:
		var cwr_col: int = cwr_i % 3
		var cwr_row: int = cwr_i / 3
		var cwr_chip := Rect2(center + Vector2(
			-168.0 + float(cwr_col) * 116.0,
			-16.0 + float(cwr_row) * 72.0),
			Vector2(104, 60))
		var cwr_decoy: bool = cwr_i == 2
		var cwr_picked: bool = cwr_i == 0 or cwr_i == 4
		rrect(c, cwr_chip, 18,
			Color(0.55, 0.16, 0.18) if cwr_decoy
			else Color(0.13, 0.42, 0.24) if cwr_picked
			else Color(0.13, 0.16, 0.36),
			Color(1.0, 0.45, 0.40) if cwr_decoy
			else Color(0.55, 1.0, 0.62) if cwr_picked
			else Color(1, 1, 1, 0.35), 3)
		dtext(c, str(cwr_words[cwr_i]),
			cwr_chip.get_center(), 26, Color.WHITE)
		if cwr_decoy:
			var cwr_cc: Vector2 = cwr_chip.get_center()
			c.draw_line(cwr_cc + Vector2(-38, -20),
				cwr_cc + Vector2(38, 20),
				Color(1.0, 0.45, 0.40), 6.0, true)
			c.draw_line(cwr_cc + Vector2(38, -20),
				cwr_cc + Vector2(-38, 20),
				Color(1.0, 0.45, 0.40), 6.0, true)
		if cwr_picked:
			var cwr_pc: Vector2 = cwr_chip.get_center() \
				+ Vector2(34, -18)
			c.draw_circle(cwr_pc, 13.0,
				Color(0.35, 0.85, 0.45))
			c.draw_line(cwr_pc + Vector2(-6, 0),
				cwr_pc + Vector2(-2, 5), Color.WHITE, 4.0, true)
			c.draw_line(cwr_pc + Vector2(-2, 5),
				cwr_pc + Vector2(7, -6), Color.WHITE, 4.0, true)
	# streak flames and the multiplier
	for cwr_f in 4:
		var cwr_fp: Vector2 = center + Vector2(
			-96.0 + float(cwr_f) * 44.0, 130)
		var cwr_lit: bool = cwr_f < 3
		var cwr_flick: float = sin(time_alive * 9.0
			+ float(cwr_f) * 1.7) * 2.0 if cwr_lit else 0.0
		var cwr_fpts := PackedVector2Array()
		for cwr_fi in 18:
			var cwr_fa: float = float(cwr_fi) / 18.0 * TAU
			var cwr_fr: float = 15.0 \
				* (0.62 + 0.38 * sin(cwr_fa + PI * 0.5))
			cwr_fpts.append(cwr_fp + Vector2(
				cos(cwr_fa) * cwr_fr * 0.72 + cwr_flick,
				sin(cwr_fa) * cwr_fr))
		c.draw_polygon(cwr_fpts, PackedColorArray([
			Color(1.0, 0.52, 0.18) if cwr_lit
			else Color(1, 1, 1, 0.16)]))
		if cwr_lit:
			c.draw_circle(cwr_fp + Vector2(0, 5), 6.0,
				Color(1.0, 0.85, 0.35))
	dtext(c, "x3", center + Vector2(96, 130), 40, accent())
	rrect(c, cwr_panel, 30, Color(0, 0, 0, 0),
		Color(0.30, 0.34, 0.66), 8)
