# Crossword Cove Quiz — real mini-crosswords on a beach-hut board.
# 18 hand-checked grids (5x5 up to 6x6, black squares, across + down
# clues); clue difficulty rises with each cove, then wraps with a tighter
# timer. Tap a word, type on the big letter keys, check, or buy a hint.
extends "res://scripts/core.gd"

# Each grid: '#' is a black square, letters are the solution. Every
# across/down run is a real word with a clue below (direction-prefixed
# keys like "A:HEART" override the plain word key when both are needed).
var puzzles: Array = [
	{"grid": ["#CAP#", "RAPID", "AMPLE", "MELON", "#LET#"], "clues": {
		"CAP": "Headwear with a peak", "RAPID": "Very fast",
		"AMPLE": "Plenty; more than enough", "MELON": "Juicy summer fruit with seeds",
		"LET": "Allow", "RAM": "Male sheep", "CAMEL": "Desert animal with humps",
		"APPLE": "Orchard fruit, red or green", "PILOT": "Person who flies a plane",
		"DEN": "Animal's lair; cosy room"}},
	{"grid": ["#CAB#", "TOWEL", "IMAGE", "EERIE", "#TEN#"], "clues": {
		"CAB": "Taxi", "TOWEL": "Beach cloth for drying off", "IMAGE": "Picture",
		"EERIE": "Spooky and strange", "TEN": "Number after nine",
		"TIE": "Neckwear; also a draw", "COMET": "Icy space visitor with a tail",
		"AWARE": "Knowing; conscious of", "BEGIN": "Start",
		"LEE": "Sheltered side, away from wind"}},
	{"grid": ["SEAL#", "IGLOO", "TROOP", "SENSE", "#TEEN"], "clues": {
		"SEAL": "Sea mammal that barks; also a stamp", "IGLOO": "Snow-block house",
		"TROOP": "Group of soldiers or scouts", "SENSE": "Sight, smell or touch, e.g.",
		"TEEN": "13-to-19-year-old", "SITS": "Takes a seat",
		"EGRET": "White wading bird", "ALONE": "By oneself",
		"LOOSE": "Not tight", "OPEN": "Not shut"}},
	{"grid": ["#SLOT", "PLACE", "EASEL", "STEAL", "TERN#"], "clues": {
		"SLOT": "Narrow groove", "PLACE": "Location; put",
		"EASEL": "Artist's stand", "STEAL": "Take without permission",
		"TERN": "Seabird like a small gull", "PEST": "Annoying insect or person",
		"SLATE": "Grey rock used for roofs", "LASER": "Focused beam of light",
		"OCEAN": "Vast sea", "TELL": "Say; inform"}},
	{"grid": ["RAMP#", "ALARM", "GENIE", "ERODE", "#TREK"], "clues": {
		"RAMP": "Sloping path", "ALARM": "Warning bell or clock",
		"GENIE": "Lamp spirit granting wishes", "ERODE": "Wear away slowly",
		"TREK": "Long hard journey on foot", "RAGE": "Fierce anger",
		"ALERT": "Watchful; warning", "MANOR": "Large country house",
		"PRIDE": "Lions' group; self-respect", "MEEK": "Gentle and submissive"}},
	{"grid": ["#SLAB", "SCALE", "EERIE", "ANGER", "TEEN#"], "clues": {
		"SLAB": "Thick flat piece of stone", "SCALE": "Weighing device; fish covering",
		"EERIE": "Strangely frightening", "ANGER": "Strong displeasure",
		"TEEN": "Youngster aged 13-19", "SEAT": "Chair; place to sit",
		"SCENE": "Part of a play or film", "LARGE": "Big",
		"ALIEN": "Visitor from another world", "BEER": "Brewed drink"}},
	{"grid": ["MEAT#", "EATEN", "STONE", "SENSE", "#REED"], "clues": {
		"MEAT": "Beef or pork, e.g.", "EATEN": "Consumed (food)",
		"STONE": "Pebble; rock", "SENSE": "Feeling; meaning",
		"REED": "Tall waterside grass", "MESS": "Untidy state",
		"EATER": "One who eats", "ATONE": "Make amends",
		"TENSE": "Nervous; verb form", "NEED": "Require"}},
	{"grid": ["#MIST", "DOGMA", "ATLAS", "STOCK", "HOOK#"], "clues": {
		"MIST": "Thin fog", "DOGMA": "Belief held as unquestionable",
		"ATLAS": "Book of maps", "STOCK": "Supply; soup base; shares",
		"HOOK": "Curved catcher for fish", "DASH": "Run quickly; punctuation mark",
		"MOTTO": "Guiding phrase", "IGLOO": "Dome of snow blocks",
		"SMACK": "Sharp slap; taste", "TASK": "Job to do"}},
	{"grid": ["LAMP#", "AWARD", "MANIA", "BIGOT", "#TORE"], "clues": {
		"LAMP": "Light with a shade", "AWARD": "Prize",
		"MANIA": "Wild enthusiasm or craze", "BIGOT": "Intolerant person",
		"TORE": "Ripped", "LAMB": "Young sheep", "AWAIT": "Wait for",
		"MANGO": "Tropical stone fruit", "PRIOR": "Earlier; before",
		"DATE": "Calendar day; sweet fruit"}},
	{"grid": ["ROWS#", "ETHOS", "ATOLL", "DELVE", "#REED"], "clues": {
		"ROWS": "Lines; arguments (UK)", "ETHOS": "Character or spirit of a group",
		"ATOLL": "Ring-shaped coral island", "DELVE": "Dig or search deeply",
		"REED": "Marsh plant used for thatch", "READ": "Look at words",
		"OTTER": "Playful river mammal", "WHOLE": "Entire",
		"SOLVE": "Find the answer to", "SLED": "Snow vehicle"}},
	{"grid": ["#PAR#", "BANAL", "ANGLE", "YIELD", "#CRY#"], "clues": {
		"PAR": "Golf standard score", "BANAL": "Dull and unoriginal",
		"ANGLE": "Corner; viewpoint", "YIELD": "Give way; produce",
		"CRY": "Weep; shout", "BAY": "Sheltered inlet of sea",
		"PANIC": "Sudden fear", "ANGER": "Wrath",
		"RALLY": "Gather; recover; car race", "LED": "Guided"}},
	{"grid": ["#GOAL", "SERVE", "INDIA", "FREAK", "TERN#"], "clues": {
		"GOAL": "Aim; football score", "SERVE": "Wait on; tennis start",
		"INDIA": "Country of the Taj Mahal", "FREAK": "Oddity; enthusiast",
		"TERN": "Migratory seabird", "SIFT": "Sieve; sort through",
		"GENRE": "Category of art or music", "ORDER": "Command; sequence",
		"AVIAN": "Of birds", "LEAK": "Escape of liquid through a hole"}},
	{"grid": ["#ICE#", "SMART", "UPPER", "MERCY", "#LIT#"], "clues": {
		"ICE": "Frozen water", "SMART": "Clever; neat",
		"UPPER": "Higher; shoe top", "MERCY": "Compassion to the defeated",
		"LIT": "Illuminated; set alight", "SUM": "Total",
		"IMPEL": "Drive or urge forward", "CAPRI": "Italian island near Naples",
		"ERECT": "Build; upright", "TRY": "Attempt"}},
	{"grid": ["BRAVO", "LABOR", "AVOID", "DEUCE", "ENTER"], "clues": {
		"BRAVO": "Shout of approval", "LABOR": "Work (US spelling)",
		"AVOID": "Keep away from", "DEUCE": "Two in cards; tennis tie",
		"ENTER": "Go in", "BLADE": "Sharp edge of a knife",
		"RAVEN": "Large black bird", "ABOUT": "Concerning; roughly",
		"VOICE": "Sound you speak with", "ORDER": "Arrange; command"}},
	{"grid": ["HEART", "EMBER", "ABUSE", "RESIN", "TREND"], "clues": {
		"A:HEART": "Organ that pumps blood", "D:HEART": "Centre; core",
		"A:EMBER": "Glowing coal", "D:EMBER": "Remnant of a fire",
		"A:ABUSE": "Mistreat", "D:ABUSE": "Misuse",
		"A:RESIN": "Sticky tree sap", "D:RESIN": "Sap used in varnish",
		"A:TREND": "Fashion direction", "D:TREND": "General drift"}},
	{"grid": ["#DEAF", "BINGO", "ESTER", "SCENT", "TORT#"], "clues": {
		"DEAF": "Unable to hear", "BINGO": "Number-calling game",
		"ESTER": "Organic compound in fats and fragrances",
		"SCENT": "Smell; perfume", "TORT": "Civil wrong in law",
		"BEST": "Finest", "DISCO": "1970s dance club and music",
		"ENTER": "Come in", "AGENT": "Representative; spy",
		"FORT": "Military stronghold"}},
	{"grid": ["SPAR##", "AUDIT#", "GLOVES", "#PRANK", "##ELSE", "###SEW"], "clues": {
		"SPAR": "Practice-box; ship's mast pole", "AUDIT": "Check of accounts",
		"GLOVES": "Hand coverings", "PRANK": "Playful trick",
		"ELSE": "Otherwise", "SEW": "Stitch with needle and thread",
		"SAG": "Droop in the middle", "PULP": "Soft wet mass; fruit flesh",
		"ADORE": "Love deeply", "RIVALS": "Competitors",
		"TENSE": "Stretched tight; anxious", "SKEW": "Slant; distort"}},
	{"grid": ["TOES##", "ARGUE#", "BARGES", "#LEARN", "##TRIO", "###SEW"], "clues": {
		"TOES": "Digits on feet", "ARGUE": "Disagree verbally",
		"BARGES": "Flat cargo boats", "LEARN": "Gain knowledge",
		"TRIO": "Group of three", "SEW": "Join fabric with stitches",
		"TAB": "Small flap; bill", "ORAL": "Spoken; of the mouth",
		"EGRET": "Long-legged white heron", "SUGARS": "Sweeteners",
		"EERIE": "Uncannily strange", "SNOW": "Frozen flakes"}},
]

var puzzle_idx: int = 0
var cycle: int = 0
var rows_n: int = 5
var cols_n: int = 5
var solution: Array = []       # Array of String rows
var player: Array = []         # Array of Array of String ("" = empty)
var given: Dictionary = {}     # "r,c" -> true (locked, pre-filled)
var hinted: Dictionary = {}    # "r,c" -> true (locked, bought)
var scored_cells: Dictionary = {}
var word_done: Dictionary = {} # run key -> true (bonus paid)
var runs: Array = []           # {dir, r, c, len, word, num, clue}
var numbers: Dictionary = {}   # "r,c" -> int
var sel_r: int = 0
var sel_c: int = 0
var dir_across: bool = true
var time_left: float = 360.0
var time_total: float = 360.0
var hint_cost: int = 30
var hints_used: int = 0
var checks_used: int = 0
var finished: bool = false
var wrong_marks: Dictionary = {}  # "r,c" -> seconds left to show red
var ok_flash_t: float = 0.0
var msg: String = ""
var msg_t: float = 0.0
var last_key: String = ""
var last_key_t: float = 0.0
var popup_side: int = 1
var key_rows: Array = ["QWERTYUIOP", "ASDFGHJKL", "ZXCVBNM<"]

func game_config() -> Dictionary:
	return {
		"title": "Crossword Cove Quiz",
		"subtitle": "Mini crosswords on the beach hut board.",
		"howto": "A mini crossword is pinned to the beach hut board. Tap a cell to select its word — tap it again to switch between Across and Down — then type with the big letter keys. The clue for the selected word sits above the grid.\n\nCorrect letters score, and completing a word earns a bonus. Check marks any wrong letters in red (each one costs points), and a Hint fills the selected letter for you at a score cost. Some letters are given free in the early coves.\n\nFinish the whole grid correctly before the timer runs out. Each cove's clues get trickier, the grids grow, and after the last cove the tour wraps around with less time.",
		"hint": "Tap a word, then type its letters",
		"motif": "crossword",
		"has_levels": true,
		"bg_top": Color(0.30, 0.72, 0.92), "bg_bot": Color(0.98, 0.85, 0.58),
		"accent": Color(0.95, 0.45, 0.30), "accent2": Color(0.10, 0.62, 0.68),
		"panel": Color(0.08, 0.34, 0.46, 0.94),
	}

# ---------------------------------------------------------------- layout
func _cell() -> float:
	return minf(504.0 / float(cols_n), 504.0 / float(rows_n))

func _grid_origin() -> Vector2:
	var cs := _cell()
	return Vector2((W() - cs * float(cols_n)) / 2.0, 216.0)

func _cell_rect(r: int, c: int) -> Rect2:
	var cs := _cell()
	var o := _grid_origin()
	return Rect2(o.x + float(c) * cs, o.y + float(r) * cs, cs, cs)

func _cell_center(r: int, c: int) -> Vector2:
	return _cell_rect(r, c).get_center()

func _hint_rect() -> Rect2:
	return Rect2(24, 732, 216, 68)

func _check_rect() -> Rect2:
	return Rect2(252, 732, 216, 68)

func _next_rect() -> Rect2:
	return Rect2(480, 732, 216, 68)

func _key_rect(row: int, idx: int) -> Rect2:
	var n := str(key_rows[row]).length()
	var kw := (W() - 24.0 - float(n - 1) * 6.0) / float(n)
	return Rect2(12.0 + float(idx) * (kw + 6.0), 814.0 + float(row) * 74.0, kw, 66.0)

func _key_center(ch: String) -> Vector2:
	for row in key_rows.size():
		var s := str(key_rows[row])
		var idx := s.find(ch)
		if idx >= 0:
			return _key_rect(row, idx).get_center()
	return Vector2(W() / 2, 900)

# ---------------------------------------------------------------- setup
func _key(r: int, c: int) -> String:
	return "%d,%d" % [r, c]

func _is_black(r: int, c: int) -> bool:
	return str(solution[r]).substr(c, 1) == "#"

func _sol(r: int, c: int) -> String:
	return str(solution[r]).substr(c, 1)

func _locked(r: int, c: int) -> bool:
	return given.has(_key(r, c)) or hinted.has(_key(r, c))

func reset_game() -> void:
	puzzle_idx = (level - 1) % puzzles.size()
	cycle = (level - 1) / puzzles.size()
	var pz: Dictionary = puzzles[puzzle_idx]
	solution = (pz["grid"] as Array).duplicate()
	rows_n = solution.size()
	cols_n = str(solution[0]).length()
	player.clear()
	for r in rows_n:
		var row: Array = []
		for c in cols_n:
			row.append("#" if _is_black(r, c) else "")
		player.append(row)
	given.clear()
	hinted.clear()
	scored_cells.clear()
	word_done.clear()
	wrong_marks.clear()
	hints_used = 0
	checks_used = 0
	finished = false
	ok_flash_t = 0.0
	last_key = ""
	time_total = maxf(150.0, 360.0 - float(puzzle_idx) * 11.0 - float(cycle) * 55.0)
	time_left = time_total
	hint_cost = 30 + cycle * 15
	_build_runs(pz)
	# free given letters in early coves, spread across the grid
	var cells: Array = []
	for r in rows_n:
		for c in cols_n:
			if not _is_black(r, c):
				cells.append(Vector2i(r, c))
	var givens := clampi(4 - puzzle_idx / 4 - cycle * 2, 0, 4)
	for i in givens:
		var cell: Vector2i = cells[(i * cells.size() / maxi(givens, 1) + puzzle_idx) % cells.size()]
		if not given.has(_key(cell.x, cell.y)):
			given[_key(cell.x, cell.y)] = true
			player[cell.x][cell.y] = _sol(cell.x, cell.y)
			scored_cells[_key(cell.x, cell.y)] = true
	# select the first across word's first editable cell
	dir_across = true
	sel_r = 0
	sel_c = 0
	if not runs.is_empty():
		var first: Dictionary = runs[0]
		sel_r = int(first["r"])
		sel_c = int(first["c"])
		dir_across = str(first["dir"]) == "A"
		_advance_to_editable()
	msg = "Cove %d of %d — good luck!" % [puzzle_idx + 1, puzzles.size()]
	msg_t = 2.6

func _build_runs(pz: Dictionary) -> void:
	runs.clear()
	numbers.clear()
	var clues: Dictionary = pz["clues"]
	var num := 0
	for r in rows_n:
		for c in cols_n:
			if _is_black(r, c):
				continue
			var starts_a := (c == 0 or _is_black(r, c - 1)) and c + 1 < cols_n and not _is_black(r, c + 1)
			var starts_d := (r == 0 or _is_black(r - 1, c)) and r + 1 < rows_n and not _is_black(r + 1, c)
			if starts_a or starts_d:
				num += 1
				numbers[_key(r, c)] = num
			if starts_a:
				runs.append(_make_run("A", r, c, num, clues))
			if starts_d:
				runs.append(_make_run("D", r, c, num, clues))

func _make_run(dir: String, r: int, c: int, num: int, clues: Dictionary) -> Dictionary:
	var word := ""
	var rr := r
	var cc := c
	while rr < rows_n and cc < cols_n and not _is_black(rr, cc):
		word += _sol(rr, cc)
		if dir == "A":
			cc += 1
		else:
			rr += 1
	var clue := str(clues.get(dir + ":" + word, clues.get(word, "???")))
	return {"dir": dir, "r": r, "c": c, "len": word.length(),
		"word": word, "num": num, "clue": clue}

func _run_at(r: int, c: int, across: bool) -> Dictionary:
	for run in runs:
		var rd: Dictionary = run
		if (str(rd["dir"]) == "A") != across:
			continue
		var rr := int(rd["r"])
		var cc := int(rd["c"])
		var n := int(rd["len"])
		if across and rr == r and c >= cc and c < cc + n:
			return rd
		if not across and cc == c and r >= rr and r < rr + n:
			return rd
	return {}

func _current_run() -> Dictionary:
	var run := _run_at(sel_r, sel_c, dir_across)
	if run.is_empty():
		run = _run_at(sel_r, sel_c, not dir_across)
		if not run.is_empty():
			dir_across = not dir_across
	return run

func _run_cells(run: Dictionary) -> Array:
	var cells: Array = []
	var r := int(run["r"])
	var c := int(run["c"])
	for i in int(run["len"]):
		cells.append(Vector2i(r + (0 if str(run["dir"]) == "A" else i),
			c + (i if str(run["dir"]) == "A" else 0)))
	return cells

func _advance_to_editable() -> void:
	# move selection forward inside the current word to an unlocked cell
	var run := _current_run()
	if run.is_empty():
		return
	for cell in _run_cells(run):
		var v: Vector2i = cell
		if (v.x > sel_r or (v.x == sel_r and v.y >= sel_c)) and not _locked(v.x, v.y):
			sel_r = v.x
			sel_c = v.y
			return

func _filled_count() -> int:
	var n := 0
	for r in rows_n:
		for c in cols_n:
			if not _is_black(r, c) and str(player[r][c]) != "":
				n += 1
	return n

func _cell_count() -> int:
	var n := 0
	for r in rows_n:
		for c in cols_n:
			if not _is_black(r, c):
				n += 1
	return n

func _words_complete() -> int:
	var n := 0
	for run in runs:
		if _run_correct(run):
			n += 1
	return n

func _run_correct(run: Dictionary) -> bool:
	for cell in _run_cells(run):
		var v: Vector2i = cell
		if str(player[v.x][v.y]) != _sol(v.x, v.y):
			return false
	return true

func _all_correct() -> bool:
	for r in rows_n:
		for c in cols_n:
			if not _is_black(r, c) and str(player[r][c]) != _sol(r, c):
				return false
	return true

# ---------------------------------------------------------------- play
func _popup_below(text: String, colr: Color) -> void:
	popup_side = -popup_side
	popup(Vector2(W() / 2 + float(popup_side) * 64.0, 742.0), text, colr)

func _after_entry(r: int, c: int, by_hint: bool) -> void:
	# scoring for a freshly entered letter + completed words, then win check
	if str(player[r][c]) == _sol(r, c) and not scored_cells.has(_key(r, c)):
		scored_cells[_key(r, c)] = true
		if not by_hint:
			add_score(10)
	for run in runs:
		var rd: Dictionary = run
		var rk := "%s%d,%d" % [str(rd["dir"]), int(rd["r"]), int(rd["c"])]
		if not word_done.has(rk) and _run_correct(rd):
			word_done[rk] = true
			add_score(40)
			_popup_below("%d %s complete! +40" % [int(rd["num"]),
				"Across" if str(rd["dir"]) == "A" else "Down"], accent2())
			sfx("success", 1.05)
			burst(_cell_center(r, c), accent2(), 16, 260.0)
	if _all_correct() and not finished:
		finished = true
		var bonus := mini(int(time_left), 150) * 2
		add_score(bonus)
		game_over(true, "Cove %d solved! %d hints, %d checks, time bonus +%d." % [puzzle_idx + 1, hints_used, checks_used, bonus])
	elif _filled_count() >= _cell_count():
		msg = "Grid full — some letters are wrong. Try Check!"
		msg_t = 3.0
		sfx("fail", 1.1)

func _type_letter(ch: String) -> void:
	if finished or _locked(sel_r, sel_c):
		return
	player[sel_r][sel_c] = ch
	wrong_marks.erase(_key(sel_r, sel_c))
	last_key = ch
	last_key_t = 0.25
	sfx("pop", 0.95 + float(sel_c) * 0.04)
	_after_entry(sel_r, sel_c, false)
	if finished:
		return
	# advance to the next unlocked cell in this word, else the next word
	var run := _current_run()
	var moved := false
	if not run.is_empty():
		var cells := _run_cells(run)
		var idx := cells.find(Vector2i(sel_r, sel_c))
		for i in range(idx + 1, cells.size()):
			var v: Vector2i = cells[i]
			if not _locked(v.x, v.y):
				sel_r = v.x
				sel_c = v.y
				moved = true
				break
	if not moved:
		_next_word(true)

func _erase() -> void:
	if finished:
		return
	last_key = "<"
	last_key_t = 0.25
	if not _locked(sel_r, sel_c) and str(player[sel_r][sel_c]) != "":
		player[sel_r][sel_c] = ""
		sfx("tap", 0.8)
		return
	# step back inside the word and clear there
	var run := _current_run()
	if run.is_empty():
		return
	var cells := _run_cells(run)
	var idx := cells.find(Vector2i(sel_r, sel_c))
	for i in range(idx - 1, -1, -1):
		var v: Vector2i = cells[i]
		if not _locked(v.x, v.y):
			sel_r = v.x
			sel_c = v.y
			player[sel_r][sel_c] = ""
			sfx("tap", 0.8)
			return

func _next_word(only_unfilled: bool) -> void:
	if runs.is_empty():
		return
	var cur := _current_run()
	var start := runs.find(cur)
	for step in range(1, runs.size() + 1):
		var rd: Dictionary = runs[(start + step) % runs.size()]
		if only_unfilled and _run_correct(rd):
			continue
		dir_across = str(rd["dir"]) == "A"
		sel_r = int(rd["r"])
		sel_c = int(rd["c"])
		_advance_to_editable()
		return

func _use_hint() -> void:
	if finished:
		return
	if _locked(sel_r, sel_c):
		msg = "That letter is already given."
		msg_t = 2.0
		return
	if score < hint_cost:
		msg = "Hints cost %d — earn points first!" % hint_cost
		msg_t = 2.4
		sfx("fail", 1.2)
		return
	add_score(-hint_cost)
	hints_used += 1
	hinted[_key(sel_r, sel_c)] = true
	player[sel_r][sel_c] = _sol(sel_r, sel_c)
	wrong_marks.erase(_key(sel_r, sel_c))
	_popup_below("Hint -%d" % hint_cost, accent())
	sfx("collect", 1.15)
	burst(_cell_center(sel_r, sel_c), accent(), 12, 220.0)
	_after_entry(sel_r, sel_c, true)
	if not finished:
		_next_word(true)

func _use_check() -> void:
	if finished:
		return
	checks_used += 1
	var wrong := 0
	for r in rows_n:
		for c in cols_n:
			if _is_black(r, c) or _locked(r, c):
				continue
			var v := str(player[r][c])
			if v != "" and v != _sol(r, c):
				wrong += 1
				wrong_marks[_key(r, c)] = 2.5
	if wrong > 0:
		var cost := mini(score, wrong * 5)
		if cost > 0:
			add_score(-cost)
		msg = "%d wrong letter%s marked (-%d)." % [wrong, "s" if wrong != 1 else "", cost]
		msg_t = 3.0
		sfx("fail", 0.95)
		buzz(50)
		do_shake(4.0)
	else:
		ok_flash_t = 1.2
		msg = "Every filled letter is correct!"
		msg_t = 2.6
		sfx("success", 1.1)

func press(pos: Vector2) -> void:
	if finished:
		return
	# Patch5 D: hit areas enlarged into the dead gaps, visuals unchanged
	if _hint_rect().grow_individual(6, 6, 6, 7).has_point(pos):
		_use_hint()
		return
	if _check_rect().grow_individual(6, 6, 6, 7).has_point(pos):
		_use_check()
		return
	if _next_rect().grow_individual(6, 6, 6, 7).has_point(pos):
		_next_word(false)
		sfx("tap", 1.05)
		return
	# Patch5 D: nearest-key mapping — keys are 64x66px visuals, so taps
	# in the gaps now go to the closest key centre (effective pitch
	# ~70x74px) instead of being dropped.
	if pos.y >= 810.0 and pos.y < 1032.0:
		var row: int = clampi(int((pos.y - 810.0) / 74.0), 0, key_rows.size() - 1)
		var s := str(key_rows[row])
		var best_idx := 0
		var best_d := 1e9
		for idx in s.length():
			var d := absf(pos.x - _key_rect(row, idx).get_center().x)
			if d < best_d:
				best_d = d
				best_idx = idx
		var ch := s.substr(best_idx, 1)
		if ch == "<":
			_erase()
		else:
			_type_letter(ch)
		return
	# grid cells
	var o := _grid_origin()
	var cs := _cell()
	var c := int(floor((pos.x - o.x) / cs))
	var r := int(floor((pos.y - o.y) / cs))
	if r >= 0 and r < rows_n and c >= 0 and c < cols_n and not _is_black(r, c):
		if r == sel_r and c == sel_c:
			# tap again: switch direction if the other word exists
			if not _run_at(r, c, not dir_across).is_empty():
				dir_across = not dir_across
				sfx("tap", 1.1)
		else:
			sel_r = r
			sel_c = c
			if _run_at(r, c, dir_across).is_empty():
				dir_across = not dir_across
			sfx("tap", 0.95)

func release(_pos: Vector2) -> void:
	pass

func drag(_pos: Vector2, _rel: Vector2) -> void:
	pass

func tick_game(delta: float) -> void:
	msg_t = maxf(0.0, msg_t - delta)
	last_key_t = maxf(0.0, last_key_t - delta)
	ok_flash_t = maxf(0.0, ok_flash_t - delta)
	var dead: Array = []
	for k in wrong_marks.keys():
		wrong_marks[k] = float(wrong_marks[k]) - delta
		if float(wrong_marks[k]) <= 0.0:
			dead.append(k)
	for k in dead:
		wrong_marks.erase(k)
	if finished:
		return
	time_left -= delta
	if time_left <= 0.0:
		time_left = 0.0
		finished = true
		game_over(false, "Time's up in cove %d! %d of %d letters filled, %d words complete." % [puzzle_idx + 1, _filled_count(), _cell_count(), _words_complete()])

func hud_text() -> String:
	var t := int(ceil(time_left))
	return "Lv%d ◷%d:%02d" % [level, t / 60, t % 60]

# ---------------------------------------------------------------- drawing
func _wrap(text: String, max_chars: int) -> Array:
	var lines: Array = []
	var line := ""
	for word in text.split(" "):
		var w := str(word)
		if line == "":
			line = w
		elif line.length() + 1 + w.length() <= max_chars:
			line += " " + w
		else:
			lines.append(line)
			line = w
	if line != "":
		lines.append(line)
	return lines

func draw_game(c: Control) -> void:
	var w := W()
	var h := H()
	# sun + clouds over the cove
	c.draw_circle(Vector2(w * 0.88, 140), 44, Color(1.0, 0.90, 0.45))
	c.draw_circle(Vector2(w * 0.88, 140), 66, Color(1.0, 0.90, 0.45, 0.25))
	for i in 3:
		var cx := fmod(float(i) * 300.0 + time_alive * 12.0, w + 240.0) - 120.0
		var cy := 132.0 + float(i) * 40.0
		c.draw_circle(Vector2(cx, cy), 30, Color(1, 1, 1, 0.85))
		c.draw_circle(Vector2(cx + 34, cy + 5), 23, Color(1, 1, 1, 0.85))
		c.draw_circle(Vector2(cx - 34, cy + 7), 21, Color(1, 1, 1, 0.85))
	# clue panel
	rrect(c, Rect2(24, 98, w - 48, 104), 24, panel_col(), Color(1, 1, 1, 0.35), 2)
	var run := _current_run()
	if not run.is_empty():
		var dir_name := "Across" if str(run["dir"]) == "A" else "Down"
		dtext(c, "%d %s  (%d letters)" % [int(run["num"]), dir_name, int(run["len"])],
			Vector2(w / 2, 126), 28, accent2().lightened(0.62))
		var lines := _wrap(str(run["clue"]), 40)
		for i in mini(lines.size(), 2):
			dtext(c, str(lines[i]), Vector2(w / 2, 162 + i * 34), 30, ink())
	# beach-hut board behind the grid: planks + frame
	var o := _grid_origin()
	var cs := _cell()
	var gw := cs * float(cols_n)
	var gh := cs * float(rows_n)
	rrect(c, Rect2(o.x - 18, o.y - 18, gw + 36, gh + 36), 20,
		Color(0.62, 0.42, 0.24), Color(0.42, 0.27, 0.15), 4)
	for i in 6:
		var px := o.x - 18 + (gw + 36) * float(i) / 5.0
		c.draw_line(Vector2(px, o.y - 14), Vector2(px, o.y + gh + 14),
			Color(0.50, 0.33, 0.18, 0.55), 3.0, true)
	# cells
	var cur_cells: Array = []
	if not run.is_empty():
		cur_cells = _run_cells(run)
	for r in rows_n:
		for cc in cols_n:
			var rect := _cell_rect(r, cc)
			var inner := Rect2(rect.position + Vector2(2, 2), rect.size - Vector2(4, 4))
			if _is_black(r, cc):
				rrect(c, inner, 8, Color(0.10, 0.30, 0.40))
				c.draw_circle(rect.get_center(), cs * 0.10, Color(1, 1, 1, 0.22))
				continue
			var in_word := cur_cells.has(Vector2i(r, cc))
			var is_sel := r == sel_r and cc == sel_c
			var bg := Color(1.0, 0.98, 0.92)
			if in_word:
				bg = Color(1.0, 0.92, 0.62)
			if wrong_marks.has(_key(r, cc)):
				bg = Color(1.0, 0.62, 0.58)
			elif ok_flash_t > 0.0 and str(player[r][cc]) != "":
				bg = Color(0.72, 0.96, 0.74)
			rrect(c, inner, 8, bg, accent() if is_sel else Color(0.55, 0.45, 0.35, 0.5),
				5 if is_sel else 2)
			if numbers.has(_key(r, cc)):
				dtext(c, str(int(numbers[_key(r, cc)])),
					rect.position + Vector2(16, 17), 23, Color(0.28, 0.23, 0.18))
			var v := str(player[r][cc])
			if v != "":
				var colr := Color(0.16, 0.20, 0.34)
				if given.has(_key(r, cc)):
					colr = accent2().darkened(0.15)
				elif hinted.has(_key(r, cc)):
					colr = accent().darkened(0.10)
				dtext(c, v, rect.get_center() + Vector2(0, 2), int(cs * 0.58), colr)
	# action buttons
	var hb := _hint_rect()
	rrect(c, hb, 22, Color(0.06, 0.48, 0.54), Color(1, 1, 1, 0.6), 2)
	dtext(c, "✦ Hint -%d" % hint_cost, hb.get_center(), 31, Color.WHITE)
	var cb := _check_rect()
	rrect(c, cb, 22, Color(0.18, 0.48, 0.27), Color(1, 1, 1, 0.6), 2)
	dtext(c, "✓ Check", cb.get_center(), 33, Color.WHITE)
	var nb := _next_rect()
	rrect(c, nb, 22, Color(0.36, 0.41, 0.64), Color(1, 1, 1, 0.6), 2)
	dtext(c, "Next clue ▸", nb.get_center(), 31, Color.WHITE)
	# letter keyboard: big keys filling the width
	for row in key_rows.size():
		var s := str(key_rows[row])
		for idx in s.length():
			var ch := s.substr(idx, 1)
			var kr := _key_rect(row, idx)
			var pressed := ch == last_key and last_key_t > 0.0
			var bg := Color(1.0, 0.85, 0.45) if pressed else Color(1.0, 0.98, 0.92, 0.96)
			if ch == "<":
				bg = Color(0.95, 0.62, 0.55) if not pressed else Color(1.0, 0.78, 0.45)
			rrect(c, kr, 14, bg, Color(0.45, 0.35, 0.25, 0.55), 2)
			dtext(c, "⌫" if ch == "<" else ch, kr.get_center(), 34, Color(0.16, 0.20, 0.34))
	# progress + message over the sand
	dtext(c, "Letters %d/%d   •   Words %d/%d" % [_filled_count(), _cell_count(),
		_words_complete(), runs.size()], Vector2(w / 2, 1062), 30,
		Color(0.30, 0.22, 0.12))
	rrect(c, Rect2(90, 1084, w - 180, 18), 9, Color(0, 0, 0, 0.22))
	var frac := clampf(time_left / maxf(time_total, 1.0), 0.0, 1.0)
	if frac > 0.01:
		rrect(c, Rect2(90, 1084, (w - 180) * frac, 18), 9,
			Color(1.0, 0.42, 0.38) if time_left < 45.0 else accent2())
	if msg != "" and msg_t > 0.0:
		rrect(c, Rect2(36, 1116, w - 72, 52), 24, Color(0, 0, 0, 0.58))
		dtext(c, msg, Vector2(w / 2, 1142), 30 if msg.length() <= 40 else 26, Color.WHITE)
	# beach dressing: umbrella, starfish, shells on the sand
	var umb := Vector2(84, 1254)
	c.draw_line(umb, umb + Vector2(12, -52), Color(0.55, 0.38, 0.22), 7.0, true)
	for i in 5:
		var a0 := PI + float(i) * PI / 5.0
		var a1 := PI + float(i + 1) * PI / 5.0
		var tip := umb + Vector2(12, -52)
		c.draw_polygon(PackedVector2Array([tip,
			tip + Vector2(cos(a0) * 68, sin(a0) * 40),
			tip + Vector2(cos(a1) * 68, sin(a1) * 40)]),
			PackedColorArray([accent() if i % 2 == 0 else Color(1, 0.97, 0.90)]))
	c.draw_polygon(star_points(Vector2(w - 104, 1222), 34, 15),
		PackedColorArray([Color(1.0, 0.62, 0.35)]))
	c.draw_circle(Vector2(w - 104, 1222), 6, Color(0.85, 0.42, 0.22))
	for i in 3:
		var sp := Vector2(240 + i * 110, 1246 - (i % 2) * 22)
		c.draw_circle(sp, 17, Color(1.0, 0.82, 0.78))
		c.draw_arc(sp, 17, PI, TAU, 18, Color(0.85, 0.55, 0.55), 3.0, true)
		c.draw_arc(sp, 10, PI, TAU, 14, Color(0.85, 0.55, 0.55), 3.0, true)
	dtext(c, "Cove %d / %d" % [puzzle_idx + 1, puzzles.size()],
		Vector2(w / 2, h - 20), 26, Color(0.35, 0.26, 0.14), false)

func selftest_step(i: int) -> void:
	# fill one correct letter every 7 steps via real cell + key taps
	if finished or i % 7 != 0:
		return
	for r in rows_n:
		for c in cols_n:
			if _is_black(r, c) or _locked(r, c):
				continue
			if str(player[r][c]) != _sol(r, c):
				press(_cell_center(r, c))
				press(_key_center(_sol(r, c)))
				return

# Menu motif (extracted verbatim from core draw_menu_art, "crossword" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	# beach-hut crossword board: solved mini grid, umbrella, starfish
	var xw_rows: Array = ["#CAP#", "RAPID", "AMPLE", "MELON", "#LET#"]
	var xw_cs := 46.0
	var xw_o := center - Vector2(xw_cs * 2.5, xw_cs * 2.5)
	rrect(c, Rect2(xw_o - Vector2(14, 14), Vector2(xw_cs * 5 + 28, xw_cs * 5 + 28)),
		16, Color(0.62, 0.42, 0.24), Color(0.42, 0.27, 0.15), 4)
	for xw_r in 5:
		for xw_c in 5:
			var xw_rect := Rect2(xw_o + Vector2(float(xw_c) * xw_cs,
				float(xw_r) * xw_cs), Vector2(xw_cs, xw_cs))
			var xw_inner := Rect2(xw_rect.position + Vector2(2, 2),
				xw_rect.size - Vector2(4, 4))
			var xw_ch := str(xw_rows[xw_r]).substr(xw_c, 1)
			if xw_ch == "#":
				rrect(c, xw_inner, 7, Color(0.10, 0.30, 0.40))
				c.draw_circle(xw_rect.get_center(), 5.0, Color(1, 1, 1, 0.25))
			else:
				var xw_bg := Color(1.0, 0.92, 0.62) if xw_r == 2 \
					else Color(1.0, 0.98, 0.92)
				rrect(c, xw_inner, 7, xw_bg, Color(0.55, 0.45, 0.35, 0.5), 2)
				dtext(c, xw_ch, xw_rect.get_center() + Vector2(0, 1), 30,
					Color(0.16, 0.20, 0.34))
	# clue numbers on the first row
	for xw_c in 3:
		dtext(c, str(xw_c + 1),
			xw_o + Vector2(float(xw_c + 1) * xw_cs + 10, 12), 19,
			Color(0.28, 0.23, 0.18))
	# beach umbrella leaning on the board, starfish and shells below
	var xw_umb := center + Vector2(-132, 128)
	c.draw_line(xw_umb, xw_umb + Vector2(14, -58), Color(0.55, 0.38, 0.22), 6.0, true)
	for xw_i in 5:
		var xw_a0 := PI + float(xw_i) * PI / 5.0
		var xw_a1 := PI + float(xw_i + 1) * PI / 5.0
		var xw_tip := xw_umb + Vector2(14, -58)
		c.draw_polygon(PackedVector2Array([xw_tip,
			xw_tip + Vector2(cos(xw_a0) * 62, sin(xw_a0) * 38),
			xw_tip + Vector2(cos(xw_a1) * 62, sin(xw_a1) * 38)]),
			PackedColorArray([accent() if xw_i % 2 == 0 else Color(1, 0.97, 0.90)]))
	c.draw_polygon(star_points(center + Vector2(122, 108), 30, 13),
		PackedColorArray([Color(1.0, 0.62, 0.35)]))
	c.draw_circle(center + Vector2(122, 108), 5.5, Color(0.85, 0.42, 0.22))
	for xw_i in 2:
		var xw_sp := center + Vector2(-40 + xw_i * 84, 132 - xw_i * 10)
		c.draw_circle(xw_sp, 15, Color(1.0, 0.82, 0.78))
		c.draw_arc(xw_sp, 15, PI, TAU, 16, Color(0.85, 0.55, 0.55), 3.0, true)
		c.draw_arc(xw_sp, 8, PI, TAU, 12, Color(0.85, 0.55, 0.55), 3.0, true)
	c.draw_polygon(star_points(center + Vector2(128, -116), 17, 8),
		PackedColorArray([accent2()]))
