# Library Bookworm Maze — snake that spells. Letter tiles lie scattered
# between the bookshelves: eat the letters of the target word IN ORDER to
# grow and score. A wrong letter (including a later letter eaten early)
# costs a body segment. Finish the level's word quota to win.
extends "res://scripts/core.gd"

const COLS := 15
const ROWS := 19
const DIRS: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
const WORDS_EASY: Array[String] = ["BOOK", "READ", "PAGE", "TALE", "POEM", "INK", "MAP", "OWL", "KEY", "DUST", "LAMP", "NOOK", "SAGA", "FABLE", "SHELF", "STORY", "VERSE", "NOVEL", "PROSE", "QUILL"]
const WORDS_MID: Array[String] = ["LIBRARY", "CHAPTER", "MYSTERY", "JOURNEY", "ARCHIVE", "LANTERN", "BOOKMARK", "HARDCOVER", "FOOTNOTE", "EPILOGUE"]
const WORDS_HARD: Array[String] = ["ADVENTURE", "KNOWLEDGE", "STORYTELLER", "MANUSCRIPT", "BOOKWORM", "CANDLELIGHT", "PARCHMENT", "SILENCE"]

var snake: Array[Vector2i] = []
var dir := Vector2i(1, 0)
var next_dir := Vector2i(1, 0)
var grow_pending: int = 0
var walls: Array[Vector2i] = []
var tiles: Array = []  # {p:Vector2i, ch:String, good:bool}
var word: String = "BOOK"
var word_idx: int = 0
var words_done: int = 0
var words_goal: int = 2
var last_word: String = ""
var cell: float = 44.0
var origin := Vector2.ZERO
var step_timer: float = 0.0
var step_interval: float = 0.19
var swipe_start := Vector2.ZERO
var wrong_flash: float = 0.0
var spine_cols: Array[Color] = [Color(0.78, 0.28, 0.30), Color(0.20, 0.45, 0.75),
	Color(0.25, 0.65, 0.40), Color(0.90, 0.65, 0.20), Color(0.55, 0.35, 0.75),
	Color(0.85, 0.50, 0.25), Color(0.30, 0.70, 0.72)]

func game_config() -> Dictionary:
	return {
		"title": "Library Bookworm Maze",
		"subtitle": "Spell the word. Mind the shelves.",
		"howto": "Swipe (or tap a side of the screen) to steer the bookworm between the bookshelves. Letter tiles are scattered across the reading room, and the word to spell sits at the top of the screen.\n\nEat the letters IN ORDER: the next letter you need glows gold. Each correct letter grows you by one segment and scores points. Eat a WRONG letter — including a later letter of the word eaten too early — and you lose a segment instead. Shrink below three segments and the story ends.\n\nFinish the level's quota of words to win. Shelves, walls and your own tail end the run. Higher levels: longer words, more decoy letters, faster worm.",
		"hint": "Eat letters in word order!",
		"motif": "bookwormmaze",
		"has_levels": true,
		"bg_top": Color(0.145, 0.086, 0.180), "bg_bot": Color(0.322, 0.180, 0.106),
		"accent": Color(1.0, 0.761, 0.239), "accent2": Color(0.373, 0.839, 0.475),
		"panel": Color(0.165, 0.098, 0.173, 0.94),
	}

func _layout() -> void:
	cell = minf((W() - 48.0) / COLS, (H() - 428.0) / ROWS)
	origin = Vector2((W() - cell * COLS) / 2.0, 222.0)

func _center(p: Vector2i) -> Vector2:
	return origin + Vector2((float(p.x) + 0.5) * cell, (float(p.y) + 0.5) * cell)

func _board_bottom() -> float:
	return origin.y + cell * ROWS

func reset_game() -> void:
	_layout()
	snake = [Vector2i(7, 9), Vector2i(6, 9), Vector2i(5, 9), Vector2i(4, 9), Vector2i(3, 9), Vector2i(2, 9)]
	dir = Vector2i(1, 0)
	next_dir = dir
	grow_pending = 0
	words_done = 0
	words_goal = mini(2 + (level - 1) / 2, 4)  # Patch 11: 5 long words = overlong worm, bot 2/6
	step_interval = maxf(0.135, 0.196 - float(level) * 0.008)  # Patch 11: bot 2/6 wins at old floor
	step_timer = 0.0
	wrong_flash = 0.0
	last_word = ""
	_place_shelves()
	_new_word()

func _place_shelves() -> void:
	# bookshelf rows with gaps; pattern rotates per level, seeded jitter,
	# and every shelf must leave the whole floor connected
	walls.clear()
	var r := RandomNumberGenerator.new()
	r.seed = 11700 + level * 389
	var shelf_rows: Array[int] = [3, 7, 11, 15]
	for si in shelf_rows.size():
		var y: int = shelf_rows[si]
		var gap_a: int = r.randi_range(1, 6)
		var gap_b: int = r.randi_range(8, 13)
		for x in COLS:
			if x == gap_a or x == gap_b or x == gap_a + 1:
				continue
			if r.randf() < 0.16:
				continue  # a missing book = a passable notch
			var p := Vector2i(x, y)
			if p in snake:
				continue
			walls.append(p)
			if not _floor_connected():
				walls.pop_back()

func _floor_connected() -> bool:
	var seen: Dictionary = {snake[0]: true}
	var queue: Array[Vector2i] = [snake[0]]
	while not queue.is_empty():
		var cur: Vector2i = queue.pop_front()
		for d in DIRS:
			var np: Vector2i = cur + d
			if np.x < 0 or np.y < 0 or np.x >= COLS or np.y >= ROWS:
				continue
			if seen.has(np) or np in walls:
				continue
			seen[np] = true
			queue.append(np)
	for y in ROWS:
		for x in COLS:
			var p := Vector2i(x, y)
			if not (p in walls) and not seen.has(p):
				return false
	return true

func _pick_word() -> String:
	var pool: Array[String] = WORDS_EASY.duplicate()
	if level >= 2:
		pool.append_array(WORDS_MID)
	if level >= 4:
		pool.append_array(WORDS_HARD)
	# later words in a level lean longer
	if words_done >= 2:
		pool.append_array(WORDS_MID)
	var w: String = pool[rng.randi_range(0, pool.size() - 1)]
	var tries: int = 0
	while w == last_word and tries < 12:
		w = pool[rng.randi_range(0, pool.size() - 1)]
		tries += 1
	last_word = w
	return w

func _new_word() -> void:
	word = _pick_word()
	word_idx = 0
	tiles.clear()
	_spawn_tiles()

func _needed() -> String:
	if word_idx >= word.length():
		return ""
	return word.substr(word_idx, 1)

func _tile_at(p: Vector2i) -> int:
	for i in tiles.size():
		if tiles[i]["p"] == p:
			return i
	return -1

func _path_exists_avoiding(target: Vector2i, avoid_tiles: bool) -> bool:
	# BFS head -> target avoiding shelves, body (tail will move) and,
	# optionally, every decoy tile, so the needed letter is always
	# reachable without being forced to eat a wrong letter
	var blocked: Dictionary = {}
	for p in walls:
		blocked[p] = true
	for i in range(1, snake.size() - 1):
		blocked[snake[i]] = true
	if avoid_tiles:
		for t in tiles:
			if not bool(t["good"]):
				blocked[t["p"]] = true
	var seen: Dictionary = {snake[0]: true}
	var queue: Array[Vector2i] = [snake[0]]
	while not queue.is_empty():
		var cur: Vector2i = queue.pop_front()
		if cur == target:
			return true
		for d in DIRS:
			var np: Vector2i = cur + d
			if np.x < 0 or np.y < 0 or np.x >= COLS or np.y >= ROWS:
				continue
			if seen.has(np) or blocked.has(np):
				continue
			seen[np] = true
			queue.append(np)
	return seen.has(target)

func _free_cell(min_dist: int) -> Vector2i:
	var best := Vector2i(-1, -1)
	var best_score: float = -1e9
	for tries in 240:
		var p := Vector2i(rng.randi_range(0, COLS - 1), rng.randi_range(0, ROWS - 1))
		if p in snake or p in walls or _tile_at(p) >= 0:
			continue
		var dist: int = absi(p.x - snake[0].x) + absi(p.y - snake[0].y)
		if dist < min_dist:
			continue
		# prefer a fair slither away, not across the whole library
		var sc: float = -absf(float(dist) - 8.0) + rng.randf() * 3.0
		if sc > best_score:
			best_score = sc
			best = p
	return best

func _spawn_tiles() -> void:
	# one glowing needed letter + decoys (later word letters + randoms)
	tiles.clear()
	var good_p: Vector2i = _free_cell(4)
	if good_p.x < 0 or not _path_exists_avoiding(good_p, false):
		# fallback: first reachable free cell in scan order
		good_p = Vector2i(-1, -1)
		for y in ROWS:
			for x in COLS:
				var p := Vector2i(x, y)
				if not (p in snake) and not (p in walls) and _path_exists_avoiding(p, false):
					good_p = p
					break
			if good_p.x >= 0:
				break
	if good_p.x >= 0:
		tiles.append({"p": good_p, "ch": _needed(), "good": true})
	var decoys: int = mini(3 + level, 7)
	var alphabet: String = "ABCDEFGHIJKLMNOPQRSTUVWXYZ"
	for k in decoys:
		var ch: String
		if k < word.length() - word_idx - 1 and rng.randf() < 0.75:
			# a later letter of the word: tempting, but eating it early bites
			ch = word.substr(word_idx + 1 + k, 1)
		else:
			ch = alphabet.substr(rng.randi_range(0, 25), 1)
			if ch == _needed():
				ch = "Z" if ch != "Z" else "Q"
		var p: Vector2i = _free_cell(3)
		if p.x < 0:
			continue
		tiles.append({"p": p, "ch": ch, "good": false})
		# a decoy must never seal off the needed letter
		if good_p.x >= 0 and not _path_exists_avoiding(good_p, true):
			tiles.pop_back()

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
	if delta.length() > 44.0:
		if absf(delta.x) > absf(delta.y):
			_set_dir(Vector2i(1 if delta.x > 0 else -1, 0))
		else:
			_set_dir(Vector2i(0, 1 if delta.y > 0 else -1))
		swipe_start = pos

func _set_dir(d: Vector2i) -> void:
	if d != -dir and d != Vector2i.ZERO:
		next_dir = d

func tick_game(delta: float) -> void:
	wrong_flash = maxf(0.0, wrong_flash - delta)
	step_timer += delta
	while step_timer >= step_interval:
		step_timer -= step_interval
		_step()
		if state != ST_PLAYING:
			return

func _step() -> void:
	dir = next_dir
	var head: Vector2i = snake[0] + dir
	if head.x < 0 or head.y < 0 or head.x >= COLS or head.y >= ROWS:
		_die("The bookworm slid off the reading rug.")
		return
	if head in walls:
		_die("You burrowed straight into a bookshelf.")
		return
	var body_to_check: Array[Vector2i] = snake if grow_pending > 0 else snake.slice(0, snake.size() - 1)
	if head in body_to_check:
		_die("The bookworm tied itself in a knot.")
		return
	snake.push_front(head)
	if grow_pending > 0:
		grow_pending -= 1
	else:
		snake.pop_back()
	var ti: int = _tile_at(head)
	if ti >= 0:
		_eat_tile(ti, head)

func _eat_tile(ti: int, head: Vector2i) -> void:
	var t: Dictionary = tiles[ti]
	var ctr := _center(head)
	var popup_y: float = clampf(ctr.y - 46.0, 268.0, _board_bottom() - 30.0)
	if bool(t["good"]):
		word_idx += 1
		grow_pending += 1
		add_score(80, Vector2(ctr.x, popup_y), accent())
		burst(ctr, accent(), 18, 260.0)
		sfx("collect", 0.95 + float(word_idx) * 0.07)
		buzz(20)
		if word_idx >= word.length():
			words_done += 1
			var bonus: int = 250 + word.length() * 25
			popup(Vector2(W() / 2, _board_bottom() + 36.0),
				"WORD DONE: " + word + "!", accent2())
			add_score(bonus, Vector2(W() / 2, _board_bottom() + 98.0), accent())
			burst(Vector2(W() / 2, _board_bottom() - 60.0), accent2(), 26, 320.0)
			sfx("success", 1.1)
			buzz(40)
			if words_done >= words_goal:
				add_score(snake.size() * 10, Vector2(W() / 2, _board_bottom() + 160.0), accent())
				game_over(true, "Shelf %d cleared — %d words spelled." % [level, words_done])
				return
			_new_word()
			return
		_spawn_tiles()
	else:
		# wrong letter: lose a segment (and a little score)
		wrong_flash = 0.45
		do_shake(6.0)
		sfx("fail", 1.05)
		buzz(55)
		burst(ctr, Color(0.95, 0.40, 0.38), 16, 240.0)
		popup(Vector2(ctr.x, popup_y), "WRONG! -1 segment", Color(1.0, 0.55, 0.48))
		if snake.size() > 3:
			snake.pop_back()
		else:
			_die("Too many wrong letters — the worm shrank away.")
			return
		tiles.remove_at(ti)
		# replace the decoy elsewhere so the maze stays tempting
		var alphabet: String = "ABCDEFGHIJKLMNOPQRSTUVWXYZ"
		var ch: String = alphabet.substr(rng.randi_range(0, 25), 1)
		if ch == _needed():
			ch = "Z" if ch != "Z" else "Q"
		var p: Vector2i = _free_cell(3)
		if p.x >= 0:
			tiles.append({"p": p, "ch": ch, "good": false})
			var good_p := Vector2i(-1, -1)
			for tt in tiles:
				if bool(tt["good"]):
					good_p = tt["p"]
			if good_p.x >= 0 and not _path_exists_avoiding(good_p, true):
				tiles.pop_back()

func _die(msg: String) -> void:
	do_shake(10.0)
	burst(_center(snake[0]), Color(1.0, 0.50, 0.40), 30, 320.0)
	game_over(false, msg + " Words: %d / %d." % [words_done, words_goal])

func hud_text() -> String:
	return "Lv%d Words %d/%d" % [level, words_done, words_goal]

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
	# info strip under the HUD
	rrect(c, Rect2(W() / 2 - 310, 98, 620, 44), 22, panel_col(), Color(1, 1, 1, 0.22), 2)
	dtext(c, "Words %d/%d    Length %d    Next: %s" % [words_done, words_goal, snake.size(), _needed()],
		Vector2(W() / 2, 120), 31, Color.WHITE)
	_draw_word_strip(c)
	var board := Rect2(origin - Vector2(12, 12), Vector2(cell * COLS + 24, cell * ROWS + 24))
	# reading-rug board with a chequer of warm boards
	rrect(c, board, 24, Color(0.30, 0.19, 0.13, 0.97), Color(1.0, 0.80, 0.45, 0.50), 3)
	for y in ROWS:
		for x in COLS:
			if (x + y) % 2 == 0:
				rrect(c, Rect2(origin + Vector2(x * cell + 2, y * cell + 2), Vector2(cell - 4, cell - 4)),
					9, Color(0.98, 0.85, 0.60, 0.10))
	# bookshelf walls: each cell a book spine on a shelf plank
	for p in walls:
		_draw_book(c, p)
	# letter tiles
	for t in tiles:
		_draw_tile(c, t)
	_draw_worm(c)
	if wrong_flash > 0.0:
		rrect(c, board, 24, Color(0.90, 0.25, 0.22, wrong_flash * 0.35))
	# progress pips under the board
	var pip_y: float = _board_bottom() + 140.0
	for k in words_goal:
		var px: float = W() / 2 + (float(k) - float(words_goal - 1) / 2.0) * 44.0
		if k < words_done:
			c.draw_circle(Vector2(px, pip_y), 15.0, accent2())
			dtext(c, "✓", Vector2(px, pip_y), 25, Color(0.10, 0.25, 0.14))
		else:
			c.draw_arc(Vector2(px, pip_y), 15.0, 0, TAU, 24, Color(1, 1, 1, 0.55), 3.0, true)
	c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)  # Patch Pass 4 viewport

func _draw_word_strip(c: Control) -> void:
	# the target word as letter boxes: done green, next pulsing gold
	var n: int = word.length()
	var bw: float = minf(58.0, 620.0 / float(maxi(n, 1)))
	var total: float = bw * float(n)
	var x0: float = W() / 2 - total / 2.0
	var y0: float = 152.0
	rrect(c, Rect2(x0 - 14, y0 - 6, total + 28, 60), 16, panel_col(), Color(1, 1, 1, 0.20), 2)
	for i in n:
		var bx: float = x0 + float(i) * bw
		var box := Rect2(bx + 3, y0, bw - 6, 48)
		var fill: Color
		var ink_col: Color
		if i < word_idx:
			fill = Color(0.18, 0.50, 0.27)
			ink_col = Color.WHITE
		elif i == word_idx:
			var pulse: float = 0.5 + 0.5 * sin(time_alive * 5.0)
			fill = Color(1.0, 0.76, 0.24).lerp(Color(1.0, 0.88, 0.45), pulse)
			ink_col = Color(0.30, 0.18, 0.05)
		else:
			fill = Color(0.96, 0.92, 0.82)
			ink_col = Color(0.32, 0.22, 0.14)
		rrect(c, box, 9, fill, Color(0.20, 0.12, 0.08, 0.75), 2)
		dtext(c, word.substr(i, 1), box.get_center(), 34, ink_col)

func _draw_book(c: Control, p: Vector2i) -> void:
	var ctr := _center(p)
	var col: Color = spine_cols[(p.x * 3 + p.y * 5) % spine_cols.size()]
	var lean: float = float((p.x * 7 + p.y) % 3 - 1) * 2.0
	# shelf plank under the spine
	rrect(c, Rect2(origin + Vector2(p.x * cell + 1, (p.y + 1) * cell - 7),
		Vector2(cell - 2, 7)), 3, Color(0.42, 0.26, 0.14))
	rrect(c, Rect2(ctr + Vector2(-cell * 0.34 + lean, -cell * 0.44),
		Vector2(cell * 0.68, cell * 0.86)), 5, col, Color(0.14, 0.08, 0.06, 0.8), 2)
	# gilt bands + title dash on the spine
	c.draw_line(ctr + Vector2(-cell * 0.34 + lean, -cell * 0.28),
		ctr + Vector2(cell * 0.34 + lean, -cell * 0.28), Color(1.0, 0.85, 0.45, 0.9), 3.0, true)
	c.draw_line(ctr + Vector2(-cell * 0.34 + lean, cell * 0.30),
		ctr + Vector2(cell * 0.34 + lean, cell * 0.30), Color(1.0, 0.85, 0.45, 0.9), 3.0, true)
	rrect(c, Rect2(ctr + Vector2(-cell * 0.16 + lean, -cell * 0.12),
		Vector2(cell * 0.32, cell * 0.30)), 3, Color(0.97, 0.93, 0.82, 0.92))

func _draw_tile(c: Control, t: Dictionary) -> void:
	var p: Vector2i = t["p"]
	var ctr := _center(p)
	var good: bool = bool(t["good"])
	if good:
		var pulse: float = 0.5 + 0.5 * sin(time_alive * 5.0)
		c.draw_circle(ctr, cell * (0.52 + pulse * 0.10), Color(1.0, 0.80, 0.30, 0.30))
		c.draw_arc(ctr, cell * (0.50 + pulse * 0.08), 0, TAU, 32,
			Color(1.0, 0.85, 0.40, 0.85), 3.5, true)
	var box := Rect2(ctr - Vector2(cell * 0.40, cell * 0.40), Vector2(cell * 0.80, cell * 0.80))
	rrect(c, box, 9, Color(0.98, 0.94, 0.84) if good else Color(0.88, 0.84, 0.78),
		accent() if good else Color(0.45, 0.36, 0.28, 0.85), 3 if good else 2)
	dtext(c, str(t["ch"]), ctr, 33, Color(0.30, 0.18, 0.08) if good else Color(0.42, 0.34, 0.26))

func _draw_worm(c: Control) -> void:
	for i in range(snake.size() - 1, 0, -1):
		var ctr := _center(snake[i])
		var t: float = float(i) / float(maxi(snake.size(), 1))
		var body: Color = Color(0.35, 0.78, 0.42).lerp(Color(0.85, 0.72, 0.30), t)
		var rad: float = cell * (0.42 - t * 0.14)
		c.draw_circle(ctr, rad, body)
		c.draw_arc(ctr, rad, 0, TAU, 24, Color(0.14, 0.42, 0.20, 0.85), 2.5, true)
		# page lines across each segment, like a tiny open book
		c.draw_line(ctr + Vector2(-rad * 0.55, -rad * 0.25), ctr + Vector2(rad * 0.55, -rad * 0.25),
			Color(0.98, 0.95, 0.85, 0.65), 2.5, true)
		c.draw_line(ctr + Vector2(-rad * 0.55, rad * 0.18), ctr + Vector2(rad * 0.55, rad * 0.18),
			Color(0.98, 0.95, 0.85, 0.45), 2.5, true)
	# head with spectacles, antennae and a bow tie
	var ctr := _center(snake[0])
	var fwd := Vector2(dir)
	var side := Vector2(-fwd.y, fwd.x)
	for sgn in [-1.0, 1.0]:
		var base: Vector2 = ctr + fwd * cell * 0.28 + side * sgn * cell * 0.20
		var tip: Vector2 = ctr + fwd * cell * 0.62 + side * sgn * cell * 0.42
		c.draw_line(base, tip, Color(0.20, 0.50, 0.26), 4.0, true)
		c.draw_circle(tip, 6.0, accent())
	c.draw_circle(ctr, cell * 0.47, Color(0.42, 0.84, 0.48))
	c.draw_arc(ctr, cell * 0.47, 0, TAU, 28, Color(0.14, 0.42, 0.20), 3.0, true)
	# rosy cheeks + smile
	for sgn in [-1.0, 1.0]:
		c.draw_circle(ctr + fwd * cell * 0.10 + side * sgn * cell * 0.34,
			cell * 0.11, Color(0.98, 0.62, 0.58, 0.75))
	var smile_ang: float = fwd.angle()
	c.draw_arc(ctr + fwd * cell * 0.16, cell * 0.20, smile_ang - 0.9, smile_ang + 0.9,
		16, Color(0.16, 0.34, 0.18), 3.5, true)
	# spectacles over both eyes
	for sgn in [-1.0, 1.0]:
		var eye: Vector2 = ctr + fwd * cell * 0.18 + side * sgn * cell * 0.21
		c.draw_circle(eye, cell * 0.10, Color.WHITE)
		c.draw_circle(eye + fwd * 3.0, cell * 0.05, Color(0.12, 0.10, 0.10))
		c.draw_arc(eye, cell * 0.16, 0, TAU, 24, Color(0.30, 0.20, 0.12), 3.5, true)
	var bridge_a: Vector2 = ctr + fwd * cell * 0.18 - side * cell * 0.05
	var bridge_b: Vector2 = ctr + fwd * cell * 0.18 + side * cell * 0.05
	c.draw_line(bridge_a, bridge_b, Color(0.30, 0.20, 0.12), 3.5, true)
	# bow tie behind the head
	var neck: Vector2 = ctr - fwd * cell * 0.44
	c.draw_polygon(PackedVector2Array([neck, neck + side * cell * 0.30 - fwd * cell * 0.10,
		neck + side * cell * 0.30 + fwd * cell * 0.10]), PackedColorArray([Color(0.85, 0.28, 0.34)]))
	c.draw_polygon(PackedVector2Array([neck, neck - side * cell * 0.30 - fwd * cell * 0.10,
		neck - side * cell * 0.30 + fwd * cell * 0.10]), PackedColorArray([Color(0.85, 0.28, 0.34)]))
	c.draw_circle(neck, 6.0, Color(0.65, 0.18, 0.24))

func _bfs_first_step(target: Vector2i) -> Vector2i:
	var blocked: Dictionary = {}
	for p in walls:
		blocked[p] = true
	var body_lim: int = snake.size() if grow_pending > 0 else snake.size() - 1
	for i in range(1, body_lim):
		blocked[snake[i]] = true
	for t in tiles:
		if not bool(t["good"]):
			blocked[t["p"]] = true
	var prev: Dictionary = {snake[0]: snake[0]}
	var queue: Array[Vector2i] = [snake[0]]
	while not queue.is_empty():
		var cur: Vector2i = queue.pop_front()
		if cur == target:
			break
		for d in DIRS:
			if cur == snake[0] and d == -dir:
				continue
			var np: Vector2i = cur + d
			if np.x < 0 or np.y < 0 or np.x >= COLS or np.y >= ROWS:
				continue
			if prev.has(np) or blocked.has(np):
				continue
			prev[np] = cur
			queue.append(np)
	if not prev.has(target):
		return Vector2i.ZERO
	var cur2: Vector2i = target
	while prev[cur2] != snake[0]:
		cur2 = prev[cur2]
		if cur2 == snake[0]:
			return Vector2i.ZERO
	return cur2 - snake[0]

func _flood_count(start: Vector2i, avoid_decoys: bool) -> int:
	var blocked: Dictionary = {}
	for p in walls:
		blocked[p] = true
	for i in range(1, snake.size()):
		blocked[snake[i]] = true
	if avoid_decoys:
		for t in tiles:
			if not bool(t["good"]):
				blocked[t["p"]] = true
	var seen: Dictionary = {start: true}
	var queue: Array[Vector2i] = [start]
	var count: int = 0
	while not queue.is_empty() and count < 120:
		var cur: Vector2i = queue.pop_front()
		count += 1
		for d in DIRS:
			var np: Vector2i = cur + d
			if np.x < 0 or np.y < 0 or np.x >= COLS or np.y >= ROWS:
				continue
			if seen.has(np) or blocked.has(np):
				continue
			seen[np] = true
			queue.append(np)
	return count

func selftest_step(_i: int) -> void:
	# bot: BFS to the glowing needed letter, routing around shelves, body
	# and every wrong letter; flood-fill survival fallback. The worm's own
	# step interval paces progress, so screenshots show mid-word play.
	var target := Vector2i(-1, -1)
	for t in tiles:
		if bool(t["good"]):
			target = t["p"]
	if target.x >= 0:
		var step: Vector2i = _bfs_first_step(target)
		if step != Vector2i.ZERO:
			var np: Vector2i = snake[0] + step
			if _flood_count(np, true) >= snake.size() + 4 or np == target:
				_set_dir(step)
				return
	var best := dir
	var best_space: int = -1
	for avoid in [true, false]:
		best_space = -1
		for d in DIRS:
			if d == -dir:
				continue
			var np2: Vector2i = snake[0] + d
			if np2.x < 0 or np2.y < 0 or np2.x >= COLS or np2.y >= ROWS:
				continue
			if np2 in walls or np2 in snake:
				continue
			if avoid:
				var ti: int = _tile_at(np2)
				if ti >= 0 and not bool(tiles[ti]["good"]):
					continue
			var space: int = _flood_count(np2, avoid)
			if space > best_space:
				best_space = space
				best = d
		if best_space >= 0:
			break
	_set_dir(best)

# Menu motif (extracted verbatim from core draw_menu_art, "bookwormmaze" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	# bookshelf of spines, BOOK letter tiles (B done, O next),
	# bespectacled bookworm reaching for a glowing tile
	var lbm_cols: Array[Color] = [Color(0.78, 0.28, 0.30),
		Color(0.20, 0.45, 0.75), Color(0.25, 0.65, 0.40),
		Color(0.90, 0.65, 0.20), Color(0.55, 0.35, 0.75),
		Color(0.85, 0.50, 0.25), Color(0.30, 0.70, 0.72)]
	rrect(c, Rect2(center + Vector2(-168, -130), Vector2(336, 262)), 18,
		Color(0.23, 0.13, 0.09, 0.92), Color(1.0, 0.80, 0.45, 0.45), 3)
	for lbm_k in 11:
		var lbm_bh: float = 58.0 + sin(float(lbm_k) * 2.3) * 9.0
		var lbm_bx: float = -154.0 + float(lbm_k) * 28.5
		rrect(c, Rect2(center + Vector2(lbm_bx, -62.0 - lbm_bh),
			Vector2(24, lbm_bh)), 4,
			lbm_cols[lbm_k % lbm_cols.size()],
			Color(0.14, 0.08, 0.06, 0.8), 2)
		c.draw_line(center + Vector2(lbm_bx + 3, -62.0 - lbm_bh + 12),
			center + Vector2(lbm_bx + 21, -62.0 - lbm_bh + 12),
			Color(1.0, 0.85, 0.45, 0.9), 3.0, true)
	rrect(c, Rect2(center + Vector2(-162, -62), Vector2(324, 12)), 5,
		Color(0.42, 0.26, 0.14))
	# word tiles: B eaten, first O glowing next
	var lbm_word: Array[String] = ["B", "O", "O", "K"]
	for lbm_k in 4:
		var lbm_tx: float = -124.0 + float(lbm_k) * 64.0
		var lbm_fill: Color = Color(0.96, 0.92, 0.82)
		var lbm_ink: Color = Color(0.32, 0.22, 0.14)
		if lbm_k == 0:
			lbm_fill = Color(0.24, 0.62, 0.34)
			lbm_ink = Color.WHITE
		elif lbm_k == 1:
			var lbm_pulse: float = 0.5 + 0.5 * sin(time_alive * 5.0)
			lbm_fill = Color(1.0, 0.76, 0.24).lerp(
				Color(1.0, 0.88, 0.45), lbm_pulse)
			lbm_ink = Color(0.30, 0.18, 0.05)
			c.draw_circle(center + Vector2(lbm_tx + 28, -6), 42.0,
				Color(1.0, 0.80, 0.30, 0.30))
		rrect(c, Rect2(center + Vector2(lbm_tx, -34), Vector2(56, 56)), 10,
			lbm_fill, Color(0.20, 0.12, 0.08, 0.8), 2)
		dtext(c, lbm_word[lbm_k], center + Vector2(lbm_tx + 28, -6), 38, lbm_ink)
	# worm winding along the bottom shelf toward the next tile
	for lbm_k in 9:
		var lbm_t: float = float(lbm_k) / 8.0
		var lbm_wp: Vector2 = center + Vector2(-142.0 + lbm_t * 196.0,
			88.0 + sin(lbm_t * PI * 1.7 + time_alive * 2.0) * 14.0)
		var lbm_wr: float = 13.0 + lbm_t * 9.0
		c.draw_circle(lbm_wp, lbm_wr,
			Color(0.85, 0.72, 0.30).lerp(Color(0.35, 0.78, 0.42), lbm_t))
		c.draw_arc(lbm_wp, lbm_wr, 0, TAU, 22,
			Color(0.14, 0.42, 0.20, 0.85), 2.5, true)
		c.draw_line(lbm_wp + Vector2(-lbm_wr * 0.55, -4),
			lbm_wp + Vector2(lbm_wr * 0.55, -4),
			Color(0.98, 0.95, 0.85, 0.6), 2.5, true)
	var lbm_head: Vector2 = center + Vector2(84, 66 + sin(time_alive * 2.0) * 4.0)
	for lbm_sgn in [-1.0, 1.0]:
		var lbm_base: Vector2 = lbm_head + Vector2(10, -16) \
			+ Vector2(lbm_sgn * 8.0, 0)
		var lbm_tip: Vector2 = lbm_head + Vector2(22, -42) \
			+ Vector2(lbm_sgn * 16.0, 0)
		c.draw_line(lbm_base, lbm_tip, Color(0.20, 0.50, 0.26), 4.0, true)
		c.draw_circle(lbm_tip, 6.0, accent())
	c.draw_circle(lbm_head, 30.0, Color(0.42, 0.84, 0.48))
	c.draw_arc(lbm_head, 30.0, 0, TAU, 28, Color(0.14, 0.42, 0.20), 3.0, true)
	for lbm_sgn in [-1.0, 1.0]:
		var lbm_eye: Vector2 = lbm_head + Vector2(8, -6) \
			+ Vector2(lbm_sgn * 13.0, 0)
		c.draw_circle(lbm_eye, 6.5, Color.WHITE)
		c.draw_circle(lbm_eye + Vector2(2, 0), 3.2, Color(0.12, 0.10, 0.10))
		c.draw_arc(lbm_eye, 10.5, 0, TAU, 22, Color(0.30, 0.20, 0.12), 3.5, true)
		c.draw_circle(lbm_head + Vector2(6, 8) + Vector2(lbm_sgn * 20.0, 0),
			7.0, Color(0.98, 0.62, 0.58, 0.75))
	c.draw_line(lbm_head + Vector2(5, -6), lbm_head + Vector2(11, -6),
		Color(0.30, 0.20, 0.12), 3.5, true)
	c.draw_arc(lbm_head + Vector2(10, 6), 11.0, -0.9, 0.9, 14,
		Color(0.16, 0.34, 0.18), 3.5, true)
	# bow tie
	var lbm_neck: Vector2 = lbm_head + Vector2(-28, 14)
	c.draw_polygon(PackedVector2Array([lbm_neck,
		lbm_neck + Vector2(-4, -16), lbm_neck + Vector2(12, -12)]),
		PackedColorArray([Color(0.85, 0.28, 0.34)]))
	c.draw_polygon(PackedVector2Array([lbm_neck,
		lbm_neck + Vector2(-4, 16), lbm_neck + Vector2(12, 12)]),
		PackedColorArray([Color(0.85, 0.28, 0.34)]))
	c.draw_circle(lbm_neck + Vector2(2, 0), 5.0, Color(0.65, 0.18, 0.24))
	# glowing needed-letter tile ahead of the worm
	var lbm_gp: Vector2 = center + Vector2(140, 62)
	var lbm_glow: float = 0.5 + 0.5 * sin(time_alive * 5.0)
	c.draw_circle(lbm_gp, 34.0 + lbm_glow * 5.0, Color(1.0, 0.80, 0.30, 0.32))
	rrect(c, Rect2(lbm_gp - Vector2(22, 22), Vector2(44, 44)), 9,
		Color(0.98, 0.94, 0.84), accent(), 3)
	dtext(c, "O", lbm_gp, 32, Color(0.30, 0.18, 0.08))
	rrect(c, Rect2(center + Vector2(-162, 118), Vector2(324, 12)), 5,
		Color(0.42, 0.26, 0.14))
