# Library Cart Sorting — the returns cart is filling up and closing time
# is coming. Every returned book belongs on its genre shelf (colour AND
# letter badge: F fiction, S science, H history, P poetry, C children),
# slotted into the gap where its spine number keeps the shelf in order —
# tap or drag to the exact gap between its neighbours. Damaged books
# (torn cover, water stains, loose pages — the tells get subtler on
# higher levels) must go to the repair trolley instead, whatever their
# genre. Shelving a damaged book is a strike; three strikes, an
# overflowing cart or closing time ends the shift.
extends "res://scripts/core.gd"

const GENRE_NAMES := ["FICTION", "SCIENCE", "HISTORY", "POETRY", "CHILDREN"]
const GENRE_LETTERS := ["F", "S", "H", "P", "C"]
const CART_CAP := 7
const TITLES := [
	["The Glass Harbour", "A Winter of Sparrows", "The Ninth Door",
		"Letters Never Sent", "The Clockmaker's Cat", "Salt and Ember"],
	["How Stars Are Born", "The Living Ocean", "Volcanoes Up Close",
		"Inside the Atom", "The Weather Machine", "Rocks That Remember"],
	["Empires of Sand", "The First Sailors", "Castles and Crowns",
		"Maps of Old Roads", "The Printing Press", "Queens of the North"],
	["Verses for Rain", "The Moon's Ledger", "Small Hours",
		"Field Notes in Rhyme", "A Garden of Sonnets", "The Night Train"],
	["Pip and the Kite", "The Brave Little Boat", "Muddle the Puppy",
		"The Singing Tree", "Nora's Moon Boots", "The Lost Mitten"],
]

var genre_cols: Array[Color] = [Color(0.85, 0.30, 0.32), Color(0.15, 0.62, 0.66),
	Color(0.85, 0.58, 0.18), Color(0.58, 0.42, 0.88), Color(0.30, 0.72, 0.38)]

var genre_count: int = 3
var shelves: Array = []       # per genre: sorted Array of spine numbers
var cart: Array = []          # book dicts waiting, current first
var incoming: int = 0         # returns still to arrive at the desk
var quota: int = 16
var processed: int = 0
var shelved: int = 0
var repaired: int = 0
var strikes: int = 0
var combo: int = 0
var best_combo: int = 0
var arrival_t: float = 3.0
var arrival_interval: float = 3.4
var time_left: float = 96.0
var time_total: float = 96.0
var dragging: bool = false
var drag_pos := Vector2.ZERO
var shelf_flash: Array = [0.0, 0.0, 0.0, 0.0, 0.0]
var trolley_flash: float = 0.0
var cart_bad: float = 0.0
var hint_dest: int = -2       # -2 none, -1 trolley, >=0 genre shelf
var hint_gap: int = -1
var hint_t: float = 0.0
var hints_left: int = 5
var fly: Dictionary = {}      # {genre, num, dmg, from, to, t}
var msg: String = ""
var msg_t: float = 0.0
var bot_t: int = 0

func game_config() -> Dictionary:
	return {
		"title": "Library Cart Sorting",
		"subtitle": "Shelve by genre. Mind the spine order.",
		"howto": "Returns keep landing on the cart, and the library closes soon. Each book belongs on its genre shelf — match the colour and the letter badge — in the exact gap where its spine number keeps the shelf in rising order. Tap the gap, or drag the book there. A book in the wrong gap bounces back, so read the neighbours first.\n\nCheck every cover before you shelve it. Torn covers, water stains and loose pages mean the book is damaged: send those to the repair trolley instead, whatever their genre. Shelving a damaged book earns a strike, and three strikes end your shift. Sending a healthy book for repair earns a strike too.\n\nThe cart holds seven books. If a new return arrives while it is full, the pile topples for a strike — keep shelving! HINT marks the right gap for 30 points — five hints per shift.",
		"hint": "Damaged books go to repair",
		"motif": "librarycart",
		"has_levels": true,
		"bg_top": Color(0.145, 0.086, 0.176), "bg_bot": Color(0.086, 0.051, 0.110),
		"accent": Color(0.949, 0.741, 0.333), "accent2": Color(0.408, 0.812, 0.749),
		"panel": Color(0.125, 0.075, 0.157, 0.94),
	}

# ---------------------------------------------------------------- layout
func _bar_rect() -> Rect2:
	return Rect2(40, 128, base_w() - 80, 34)

func _cart_rect() -> Rect2:
	return Rect2(36, 174, base_w() - 72, 258)

func _book_rect() -> Rect2:
	return Rect2(64, 192, 170, 176)

func _info_rect() -> Rect2:
	return Rect2(36, 442, base_w() - 72, 54)

func _hint_rect() -> Rect2:
	var r := _info_rect()
	return Rect2(r.end.x - 148, r.position.y + 3, 140, 48)

func _shelves_rect() -> Rect2:
	return Rect2(36, 506, base_w() - 72, 430)

func _shelf_rect(g: int) -> Rect2:
	var area := _shelves_rect()
	var rh := area.size.y / float(genre_count)
	return Rect2(area.position.x, area.position.y + float(g) * rh + 4,
		area.size.x, rh - 8)

func _books_area(g: int) -> Rect2:
	var r := _shelf_rect(g)
	return Rect2(r.position.x + 132, r.position.y + 8,
		r.size.x - 146, r.size.y - 30)

# spine/gap geometry for a shelf: n books, n+1 tappable gaps between them
func _shelf_geom(g: int) -> Dictionary:
	var area := _books_area(g)
	var n: int = (shelves[g] as Array).size()
	var gap_w := 30.0
	var spine_w := 56.0
	if n > 0:
		spine_w = (area.size.x - float(n + 1) * gap_w) / float(n)
		if spine_w < 36.0:
			gap_w = 22.0
			spine_w = (area.size.x - float(n + 1) * gap_w) / float(n)
		spine_w = clampf(spine_w, 30.0, 56.0)
	var total := float(n) * spine_w + float(n + 1) * gap_w
	return {"x0": area.position.x + (area.size.x - total) / 2.0,
		"spine_w": spine_w, "gap_w": gap_w, "n": n}

func _gap_center_x(g: int, gap: int) -> float:
	var geo := _shelf_geom(g)
	var x0: float = geo["x0"]
	var sw: float = geo["spine_w"]
	var gw: float = geo["gap_w"]
	return x0 + float(gap) * (sw + gw) + gw / 2.0

func _nearest_gap(g: int, x: float) -> int:
	var n: int = (shelves[g] as Array).size()
	var best := 0
	var best_d := 1e9
	for gap in n + 1:
		var d := absf(_gap_center_x(g, gap) - x)
		if d < best_d:
			best_d = d
			best = gap
	return best

func _correct_gap(g: int, num: int) -> int:
	var shelf: Array = shelves[g]
	var gap := 0
	for v in shelf:
		if int(v) < num:
			gap += 1
	return gap

func _trolley_rect() -> Rect2:
	return Rect2(36, 946, base_w() - 72, 104)

func _say(text: String) -> void:
	msg = text
	msg_t = 2.8

func _popup_pos(base: Vector2) -> Vector2:
	# cycle anchors so rapid score popups never stack on one column
	var off := float((processed % 3) - 1) * 72.0
	return Vector2(clampf(base.x + off, 90.0, base_w() - 90.0), base.y)

# ---------------------------------------------------------------- setup
func reset_game() -> void:
	genre_count = mini(3 + (level - 1) / 2, 5)
	quota = mini(14 + level * 2, 26)
	processed = 0
	shelved = 0
	repaired = 0
	strikes = 0
	combo = 0
	best_combo = 0
	dragging = false
	shelf_flash = [0.0, 0.0, 0.0, 0.0, 0.0]
	trolley_flash = 0.0
	cart_bad = 0.0
	hint_dest = -2
	hint_gap = -1
	hint_t = 0.0
	hints_left = 5
	fly = {}
	msg = ""
	msg_t = 0.0
	bot_t = 0
	arrival_interval = clampf(3.6 - float(level) * 0.22, 1.7, 3.4)
	arrival_t = arrival_interval
	time_total = float(quota) * clampf(6.4 - float(level) * 0.25, 4.6, 6.2)
	time_left = time_total
	# each shelf starts with three books already in order
	shelves.clear()
	var used: Array = []
	for g in genre_count:
		var nums: Array = []
		var start := rng.randi_range(90, 260)
		for k in 3:
			nums.append(start + k * rng.randi_range(150, 240))
		shelves.append(nums)
		used.append(nums.duplicate())
	# the day's returns: unique spine numbers per genre, about a quarter
	# damaged, with the damage tells shrinking as levels rise
	var dmg_chance := clampf(0.22 + float(level) * 0.012, 0.24, 0.34)
	var sev := clampf(1.08 - float(level) * 0.07, 0.45, 1.0)
	var all_books: Array = []
	for k in quota:
		var g := rng.randi_range(0, genre_count - 1)
		var num := rng.randi_range(40, 980)
		var tries := 0
		while (used[g] as Array).has(num) and tries < 60:
			num = rng.randi_range(40, 980)
			tries += 1
		(used[g] as Array).append(num)
		var dmg := 0
		if rng.randf() < dmg_chance:
			dmg = rng.randi_range(1, 3)
		var titles: Array = TITLES[g]
		all_books.append({"genre": g, "num": num, "dmg": dmg, "sev": sev,
			"title": str(titles[rng.randi_range(0, titles.size() - 1)])})
	cart.clear()
	var first := mini(6, quota)
	for k in first:
		cart.append(all_books[k])
	incoming = quota - first
	# keep the rest queued behind the desk in arrival order
	_pending = all_books.slice(first)

var _pending: Array = []

func _current() -> Dictionary:
	return cart[0] if not cart.is_empty() else {}

# ---------------------------------------------------------------- play
func press(pos: Vector2) -> void:
	pos -= _scene_off()  # Patch Pass 4 viewport
	if _hint_rect().grow_individual(8, 14, 8, 9).has_point(pos):  # Patch5 D: hit area enlarged, visual unchanged
		_use_hint()
		return
	if _trolley_rect().grow(4.0).has_point(pos):
		_send_to_repair()
		return
	for g in genre_count:
		if _shelf_rect(g).grow(2.0).has_point(pos):
			_shelve(g, _nearest_gap(g, pos.x))
			return
	if _book_rect().grow(14.0).has_point(pos) and not cart.is_empty():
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
	if _trolley_rect().grow(12.0).has_point(pos):
		_send_to_repair()
		return
	for g in genre_count:
		if _shelf_rect(g).grow(10.0).has_point(pos):
			_shelve(g, _nearest_gap(g, pos.x))
			return

func _take_current() -> Dictionary:
	var book: Dictionary = cart.pop_front()
	processed += 1
	hint_dest = -2
	hint_gap = -1
	hint_t = 0.0
	return book

func _shelve(g: int, gap: int) -> void:
	if cart.is_empty() or state != ST_PLAYING:
		return
	var book := _current()
	var bg := int(book["genre"])
	var num := int(book["num"])
	var dmg := int(book["dmg"])
	if g != bg:
		combo = 0
		shelf_flash[g] = -0.6
		add_score(-10, _popup_pos(_shelf_rect(g).get_center()),
			Color(1.0, 0.55, 0.45))
		_say("That shelf is %s — check the badge." % GENRE_NAMES[g])
		sfx("fail", 1.25)
		do_shake(4.0)
		buzz(40)
		return
	if dmg == 0 and gap != _correct_gap(g, num):
		combo = 0
		shelf_flash[g] = -0.6
		add_score(-15, _popup_pos(Vector2(_gap_center_x(g, gap),
			_shelf_rect(g).get_center().y)), Color(1.0, 0.55, 0.45))
		_say("Spine %d does not fit there — read the neighbours." % num)
		sfx("fail", 1.1)
		do_shake(5.0)
		buzz(45)
		return
	# the book leaves the cart (right gap, or damaged and shelved anyway)
	book = _take_current()
	var dest := Vector2(_gap_center_x(g, gap), _shelf_rect(g).get_center().y)
	fly = {"genre": bg, "num": num, "dmg": dmg,
		"from": _book_rect().get_center(), "to": dest, "t": 0.0}
	shelf_flash[g] = 0.6
	if dmg > 0:
		strikes += 1
		combo = 0
		cart_bad = 0.8
		add_score(-60, _popup_pos(dest), Color(1.0, 0.45, 0.40))
		_say("Damaged book shelved — strike %d/3!" % strikes)
		sfx("fail", 0.9)
		do_shake(9.0)
		buzz(80)
	else:
		(shelves[g] as Array).insert(gap, num)
		shelved += 1
		combo += 1
		best_combo = maxi(best_combo, combo)
		var value := 60 + mini(combo - 1, 10) * 5
		add_score(value, _popup_pos(dest), accent())
		burst(dest, genre_cols[g], 12, 210.0)
		sfx("collect", 0.95 + mini(combo, 10) * 0.04)
		buzz(14)
		if combo > 0 and combo % 8 == 0:
			_say("Combo x%d — the shelves are singing!" % combo)
			sfx("success", 1.15)
	_check_end()

func _send_to_repair() -> void:
	if cart.is_empty() or state != ST_PLAYING:
		return
	var book := _take_current()
	var dmg := int(book["dmg"])
	var dest := _trolley_rect().get_center()
	fly = {"genre": int(book["genre"]), "num": int(book["num"]), "dmg": dmg,
		"from": _book_rect().get_center(), "to": dest, "t": 0.0}
	trolley_flash = 0.6
	if dmg > 0:
		repaired += 1
		combo += 1
		best_combo = maxi(best_combo, combo)
		add_score(50 + mini(combo - 1, 10) * 4, _popup_pos(dest), accent2())
		burst(dest, accent2(), 14, 220.0)
		sfx("merge", 1.0 + mini(combo, 10) * 0.03)
		buzz(14)
	else:
		# Patch 13: a wasted healthy book counts as processed,
		# so it must cost a strike — otherwise sending every
		# book to repair wins the shift without sorting.
		strikes += 1
		combo = 0
		cart_bad = 0.8
		add_score(-20, _popup_pos(dest), Color(1.0, 0.72, 0.55))
		popup(dest + Vector2(0, -64), "HEALTHY!", Color(1.0, 0.72, 0.55))
		_say("That book was healthy — strike %d/3!" % strikes)
		sfx("fail", 1.1)
		buzz(45)
	_check_end()

func _check_end() -> void:
	if state != ST_PLAYING:
		return
	if strikes >= 3:
		game_over(false, "Three strikes — the head librarian takes over. Sorted %d of %d."
			% [processed, quota])
	elif processed >= quota:
		var bonus := int(time_left) * 4 + (3 - strikes) * 100 + best_combo * 5
		add_score(bonus)
		game_over(true, "Cart empty with %ds to spare, best combo x%d. Bonus +%d."
			% [int(time_left), best_combo, bonus])

func _use_hint() -> void:
	if cart.is_empty() or state != ST_PLAYING:
		return
	if hints_left <= 0:
		_say("No hints left this shift.")
		sfx("fail", 1.15)
		return
	hints_left -= 1
	var book := _current()
	if int(book["dmg"]) > 0:
		hint_dest = -1
		hint_gap = -1
		_say("Look at the cover — that one needs repair.")
	else:
		hint_dest = int(book["genre"])
		hint_gap = _correct_gap(hint_dest, int(book["num"]))
		_say("Spine %d slots between its neighbours." % int(book["num"]))
	hint_t = 2.5
	add_score(-30, Vector2(_hint_rect().get_center().x,
		_info_rect().position.y - 34), accent2())
	sfx("select", 1.3)

func tick_game(delta: float) -> void:
	if msg_t > 0.0:
		msg_t -= delta
	hint_t = maxf(0.0, hint_t - delta)
	trolley_flash = maxf(0.0, trolley_flash - delta)
	cart_bad = maxf(0.0, cart_bad - delta)
	for i in shelf_flash.size():
		shelf_flash[i] = move_toward(float(shelf_flash[i]), 0.0, delta)
	if not fly.is_empty():
		fly["t"] = float(fly["t"]) + delta * 3.4
		if float(fly["t"]) >= 1.0:
			fly = {}
	if state != ST_PLAYING:
		return
	time_left -= delta
	if time_left <= 0.0:
		time_left = 0.0
		sfx("gameover", 0.9)
		game_over(false, "Closing time — %d returns still unsorted."
			% (quota - processed))
		return
	if incoming > 0:
		arrival_t -= delta
		if arrival_t <= 0.0:
			if cart.size() >= CART_CAP:
				strikes += 1
				combo = 0
				cart_bad = 0.9
				arrival_t = 3.0
				popup(Vector2(base_w() / 2.0, 210), "CART FULL!",
					Color(1.0, 0.55, 0.45))
				_say("The pile toppled — strike %d/3. Keep shelving!" % strikes)
				sfx("hit", 0.9)
				do_shake(9.0)
				buzz(80)
				_check_end()
			else:
				cart.append(_pending.pop_front())
				incoming -= 1
				arrival_t = arrival_interval
				sfx("pop", 0.85)

func hud_text() -> String:
	return "Lv%d %d/%d ✕%d/3" % [level, processed, quota, strikes]

# ---------------------------------------------------------------- drawing
func _draw_genre_icon(c: Control, g: int, center: Vector2, r: float,
		col: Color) -> void:
	match g:
		0:  # fiction: star
			c.draw_polygon(star_points(center, r, r * 0.48),
				PackedColorArray([col]))
		1:  # science: atom
			c.draw_circle(center, r * 0.30, col)
			for k in 3:
				var a := float(k) * PI / 3.0 + time_alive * 0.6
				var pts := PackedVector2Array()
				for s in 17:
					var t := float(s) / 16.0 * TAU
					var p := Vector2(cos(t) * r, sin(t) * r * 0.42)
					pts.append(center + p.rotated(a))
				c.draw_polyline(pts, col, 3.0, true)
		2:  # history: column
			c.draw_rect(Rect2(center + Vector2(-r * 0.8, -r * 0.95),
				Vector2(r * 1.6, r * 0.32)), col)
			c.draw_rect(Rect2(center + Vector2(-r * 0.8, r * 0.63),
				Vector2(r * 1.6, r * 0.32)), col)
			for k in 3:
				var x := center.x + (float(k) - 1.0) * r * 0.52
				c.draw_line(Vector2(x, center.y - r * 0.55),
					Vector2(x, center.y + r * 0.55), col, r * 0.26, true)
		3:  # poetry: feather
			var pts := PackedVector2Array()
			for s in 13:
				var t := float(s) / 12.0
				pts.append(center + Vector2(
					sin(t * PI) * r * 0.62 - t * r * 0.5,
					-r + t * r * 1.7))
			for s in range(12, -1, -1):
				var t := float(s) / 12.0
				pts.append(center + Vector2(
					-sin(t * PI) * r * 0.30 - t * r * 0.5,
					-r + t * r * 1.7))
			c.draw_polygon(pts, PackedColorArray([col]))
			c.draw_line(center + Vector2(0, -r * 0.95),
				center + Vector2(-r * 0.62, r * 1.05), col.darkened(0.35), 3.5, true)
		4:  # children: balloon
			c.draw_circle(center + Vector2(0, -r * 0.25), r * 0.78, col)
			c.draw_circle(center + Vector2(-r * 0.28, -r * 0.52), r * 0.24,
				Color(1, 1, 1, 0.55))
			c.draw_polygon(PackedVector2Array([
				center + Vector2(-r * 0.16, r * 0.48),
				center + Vector2(r * 0.16, r * 0.48),
				center + Vector2(0, r * 0.72)]), PackedColorArray([col]))
			var pts := PackedVector2Array()
			for s in 9:
				var t := float(s) / 8.0
				pts.append(center + Vector2(sin(t * PI * 2.0) * r * 0.18,
					r * 0.72 + t * r * 0.45))
			c.draw_polyline(pts, col, 3.0, true)

func _draw_damage(c: Control, rect: Rect2, dmg: int, sev: float) -> void:
	if dmg == 1:
		# torn cover: jagged cream tear + missing corner
		var tw := rect.size.x * 0.52 * sev
		var th := rect.size.y * 0.40 * sev
		var corner := rect.position + Vector2(rect.size.x, 0)
		var pts := PackedVector2Array([corner,
			corner + Vector2(0, th),
			corner + Vector2(-tw * 0.45, th * 0.62),
			corner + Vector2(-tw * 0.30, th * 0.95),
			corner + Vector2(-tw * 0.72, th * 0.45),
			corner + Vector2(-tw, th * 0.70),
			corner + Vector2(-tw * 0.85, 0)])
		c.draw_polygon(pts, PackedColorArray([Color(0.96, 0.92, 0.82)]))
		c.draw_polyline(pts, Color(0.55, 0.45, 0.32), 3.0, true)
		c.draw_polygon(PackedVector2Array([corner,
			corner + Vector2(0, th * 0.55),
			corner + Vector2(-tw * 0.55, 0)]),
			PackedColorArray([Color(0.80, 0.74, 0.62)]))
	elif dmg == 2:
		# water damage: dark blotches, drip streaks, wavy swollen edge
		var a := 0.26 + 0.24 * sev
		for off in [Vector2(0.30, 0.62), Vector2(0.62, 0.78),
				Vector2(0.45, 0.45), Vector2(0.78, 0.55)]:
			var o: Vector2 = off
			var p := rect.position + Vector2(o.x * rect.size.x,
				o.y * rect.size.y)
			var r := rect.size.x * (0.10 + 0.07 * sev)
			c.draw_circle(p, r, Color(0.16, 0.22, 0.30, a))
			c.draw_arc(p, r, 0, TAU, 24, Color(0.10, 0.14, 0.20, a + 0.2), 3.0, true)
		for k in 3:
			var x := rect.position.x + rect.size.x * (0.28 + float(k) * 0.24)
			c.draw_line(Vector2(x, rect.position.y + rect.size.y * 0.30),
				Vector2(x + 3.0, rect.end.y - 6),
				Color(0.16, 0.22, 0.30, a), 5.0, true)
		var pts := PackedVector2Array()
		for s in 13:
			var t := float(s) / 12.0
			pts.append(Vector2(rect.position.x + t * rect.size.x,
				rect.end.y - 4.0 - absf(sin(t * PI * 3.0)) * 9.0 * sev))
		pts.append(rect.end)
		pts.append(Vector2(rect.position.x, rect.end.y))
		c.draw_polygon(pts, PackedColorArray([Color(0.20, 0.27, 0.36, a + 0.15)]))
	elif dmg == 3:
		# loose pages fanning out of the fore-edge
		for k in 4:
			var f := float(k)
			var lift := (4.0 + f * 5.0) * sev
			var page := Rect2(rect.position + Vector2(lift * 0.7, 10.0 + f * 7.0),
				Vector2(rect.size.x - 8.0, rect.size.y - 26.0 - f * 9.0))
			rrect(c, page, 5, Color(0.97, 0.94, 0.86),
				Color(0.72, 0.66, 0.52), 2)
			for ln in 3:
				var y := page.position.y + 26.0 + float(ln) * 30.0
				c.draw_line(Vector2(page.end.x - 34, y),
					Vector2(page.end.x - 8, y),
					Color(0.62, 0.58, 0.48, 0.8), 3.0, true)

func _draw_book(c: Control, rect: Rect2, book: Dictionary) -> void:
	var g := int(book["genre"])
	var base := genre_cols[g]
	# loose pages peek out behind the cover
	if int(book["dmg"]) == 3:
		_draw_damage(c, rect, 3, float(book["sev"]))
	rrect(c, Rect2(rect.position + Vector2(5, 7), rect.size), 12,
		Color(0, 0, 0, 0.35))
	rrect(c, rect, 12, base, base.darkened(0.45), 4)
	# spine hinge + page block
	var k := rect.size.x / 170.0
	c.draw_rect(Rect2(rect.position + Vector2(0, 6),
		Vector2(18.0 * k, rect.size.y - 12)), base.darkened(0.28))
	c.draw_line(Vector2(rect.position.x + 22.0 * k, rect.position.y + 8),
		Vector2(rect.position.x + 22.0 * k, rect.end.y - 8),
		Color(1, 1, 1, 0.35), 3.0, true)
	rrect(c, Rect2(rect.end.x - 12.0 * k, rect.position.y + 10,
		9.0 * k, rect.size.y - 20), 4, Color(0.96, 0.93, 0.84))
	# title plate with genre icon, letter badge and spine number.
	# Everything scales with the rect, so the small flying book's
	# badge no longer dwarfs it and covers the cart text, and the
	# title wraps/shrinks to fit the cover clear of the badge row.
	var cx := rect.get_center().x + 6.0 * k
	_draw_genre_icon(c, g, Vector2(cx, rect.position.y + 34.0 * k),
		22.0 * k, Color(1, 1, 1, 0.92))
	var lines: Array = []
	var cur := ""
	for w in str(book["title"]).split(" "):
		var cand := (cur + " " + w).strip_edges()
		if cand.length() <= 11 or cur == "":
			cur = cand
		else:
			lines.append(cur)
			cur = w
	if cur != "":
		lines.append(cur)
	var longest := 0
	for ln in lines:
		longest = maxi(longest, str(ln).length())
	var fsize := 25 if longest <= 8 else (23 if longest == 9
		else (21 if longest == 10 else (20 if longest == 11 else 18)))
	if lines.size() >= 3:
		fsize = mini(fsize, 20)
	fsize = maxi(11, int(round(float(fsize) * k)))
	var ty := rect.position.y + (64.0 if lines.size() >= 3 else 72.0) * k
	for ln in lines:
		dtext(c, str(ln), Vector2(cx, ty), fsize, Color.WHITE)
		ty += float(fsize) + 3.0 * k
	var badge := Vector2(rect.position.x + 38.0 * k, rect.end.y - 30.0 * k)
	c.draw_circle(badge, 20.0 * k, Color(0.98, 0.95, 0.88))
	c.draw_arc(badge, 20.0 * k, 0, TAU, 28, base.darkened(0.4), 3.5, true)
	dtext(c, GENRE_LETTERS[g], badge, maxi(12, int(round(26.0 * k))),
		base.darkened(0.35))
	var pill := Rect2(cx + 8.0 * k, rect.end.y - 51.0 * k,
		84.0 * k, 42.0 * k)
	rrect(c, pill, int(14.0 * k), Color(0.10, 0.08, 0.14, 0.88),
		Color(1, 1, 1, 0.65), 2)
	dtext(c, str(int(book["num"])), pill.get_center(),
		maxi(13, int(round(30.0 * k))), accent())
	if int(book["dmg"]) == 1 or int(book["dmg"]) == 2:
		_draw_damage(c, rect, int(book["dmg"]), float(book["sev"]))

func _draw_cart(c: Control) -> void:
	var rect := _cart_rect()
	rrect(c, rect, 20, Color(0.30, 0.20, 0.14), Color(0.48, 0.34, 0.20), 4)
	rrect(c, Rect2(rect.position + Vector2(10, 10),
		Vector2(rect.size.x - 20, rect.size.y - 58)), 14,
		Color(0.40, 0.28, 0.19))
	# cart tray, handle and wheels
	rrect(c, Rect2(rect.position.x + 16, rect.end.y - 18,
		rect.size.x - 32, 12), 6, Color(0.55, 0.58, 0.64),
		Color(0.34, 0.36, 0.42), 3)
	for wx in [rect.position.x + 78.0, rect.end.x - 78.0]:
		c.draw_circle(Vector2(wx, rect.end.y - 4), 14, Color(0.16, 0.15, 0.18))
		c.draw_circle(Vector2(wx, rect.end.y - 4), 6, Color(0.62, 0.65, 0.72))
	c.draw_arc(Vector2(rect.end.x - 46, rect.position.y + 66), 28,
		-PI * 0.55, PI * 0.55, 20, Color(0.55, 0.58, 0.64), 9.0, true)
	var book := _current()
	if book.is_empty():
		dtext(c, "Cart empty — next return soon…", rect.get_center(), 30,
			Color(1, 1, 1, 0.9))
	else:
		if not dragging:
			_draw_book(c, _book_rect(), book)
		var g := int(book["genre"])
		var ix := 292.0
		dtext(c, "NOW SHELVING", Vector2(ix + 168, 234), 26,
			Color(1, 1, 1, 0.92))
		var pill := Rect2(ix, 248, 300, 52)
		rrect(c, pill, 18, genre_cols[g].darkened(0.18),
			Color(1, 1, 1, 0.65), 3)
		_draw_genre_icon(c, g, Vector2(ix + 40, 274), 19.0, Color.WHITE)
		dtext(c, "%s  ·  %s" % [GENRE_LETTERS[g], GENRE_NAMES[g]],
			Vector2(ix + 168, 274), 31, Color.WHITE)
		dtext(c, "spine %d" % int(book["num"]), Vector2(ix + 168, 330), 34,
			accent())
		dtext(c, "check the cover first!", Vector2(ix + 168, 362), 26,
			Color(1, 1, 1, 0.85), false)
	# waiting books as mini spines + cart load meter
	var load_y := rect.end.y - 36.0
	dtext(c, "ON CART %d/%d" % [cart.size(), CART_CAP],
		Vector2(150, load_y), 24,
		Color(1.0, 0.68, 0.58) if cart.size() >= CART_CAP - 1 else Color.WHITE)
	for k in CART_CAP:
		var slot := Rect2(238.0 + float(k) * 52.0, load_y - 17, 42, 34)
		if k < cart.size():
			var b: Dictionary = cart[k]
			rrect(c, slot, 7, genre_cols[int(b["genre"])],
				Color(1, 1, 1, 0.7) if k == 0 else Color(0, 0, 0, 0.3),
				3 if k == 0 else 2)
			dtext(c, GENRE_LETTERS[int(b["genre"])], slot.get_center(), 25,
				Color.WHITE)
			if int(b["dmg"]) > 0:
				c.draw_line(slot.position + Vector2(4, slot.size.y - 5),
					slot.position + Vector2(slot.size.x - 4, 5),
					Color(0.12, 0.10, 0.10, 0.75), 4.0, true)
		else:
			rrect(c, slot, 7, Color(0, 0, 0, 0.28), Color(1, 1, 1, 0.25), 2)
	if incoming > 0:
		var frac := clampf(1.0 - arrival_t / maxf(arrival_interval, 0.1),
			0.0, 1.0)
		var bar := Rect2(292, rect.position.y + 14, 356, 22)
		rrect(c, bar, 11, Color(0, 0, 0, 0.40))
		if frac > 0.02:
			rrect(c, Rect2(bar.position, Vector2(bar.size.x * frac, 22)), 11,
				Color(0.98, 0.42, 0.36) if cart.size() >= CART_CAP
				else accent2())
		rrect(c, Rect2(bar.get_center() - Vector2(165, 10), Vector2(330, 20)),
			10, Color(0.99, 0.95, 0.86, 0.94))
		dtext(c, "next return +%d waiting" % incoming, bar.get_center(), 21,
			Color(0.16, 0.10, 0.20))
	if cart_bad > 0.0:
		rrect(c, rect, 20, Color(0.95, 0.25, 0.20, cart_bad * 0.38))

func _draw_info(c: Control) -> void:
	var rect := _info_rect()
	rrect(c, rect, 16, Color(0, 0, 0, 0.32), Color(1, 1, 1, 0.20), 2)
	dtext(c, "Shelved %d • Repair %d • x%d" % [shelved, repaired, combo],
		Vector2(rect.position.x + 196, rect.get_center().y), 25, Color.WHITE)
	var hr := _hint_rect()
	rrect(c, hr, 16, Color(0.72, 0.52, 0.14), Color(1, 1, 1, 0.55), 3)
	dtext(c, "HINT −30 ×%d" % hints_left, hr.get_center(), 26, Color.WHITE)

func _draw_shelf(c: Control, g: int) -> void:
	var rect := _shelf_rect(g)
	var base := genre_cols[g]
	rrect(c, Rect2(rect.position + Vector2(0, 5), rect.size), 16,
		Color(0, 0, 0, 0.30))
	rrect(c, rect, 16, Color(0.24, 0.16, 0.22), Color(0.42, 0.30, 0.24), 3)
	# genre label badge: colour + letter + icon + name
	var label := Rect2(rect.position + Vector2(8, 8),
		Vector2(114, rect.size.y - 16))
	rrect(c, label, 14, base.darkened(0.16), Color(1, 1, 1, 0.55), 3)
	_draw_genre_icon(c, g, label.get_center() + Vector2(0, -26), 24.0,
		Color.WHITE)
	dtext(c, GENRE_LETTERS[g], label.get_center() + Vector2(0, 14), 34,
		Color.WHITE)
	dtext(c, GENRE_NAMES[g], label.get_center() + Vector2(0, 44),
		19 if GENRE_NAMES[g].length() > 7 else 22, Color.WHITE)
	# shelf plank
	var area := _books_area(g)
	rrect(c, Rect2(area.position.x - 6, area.end.y - 4,
		area.size.x + 12, 16), 7, Color(0.48, 0.34, 0.20),
		Color(0.32, 0.22, 0.12), 2)
	var geo := _shelf_geom(g)
	var x0: float = geo["x0"]
	var sw: float = geo["spine_w"]
	var gw: float = geo["gap_w"]
	var shelf: Array = shelves[g]
	var book_h := area.size.y - 12.0
	# gap markers: dashed slots a book can drop into
	var drag_gap := -1
	if dragging and rect.grow(10.0).has_point(drag_pos):
		drag_gap = _nearest_gap(g, drag_pos.x)
	for gap in shelf.size() + 1:
		var gx := x0 + float(gap) * (sw + gw)
		var hot := gap == drag_gap or (hint_t > 0.0 and hint_dest == g
			and hint_gap == gap)
		var col := Color(1.0, 0.86, 0.40, 0.95) if hot \
			else Color(1, 1, 1, 0.30)
		var yy := area.position.y + 8.0
		while yy < area.end.y - 16.0:
			c.draw_line(Vector2(gx + gw / 2.0, yy),
				Vector2(gx + gw / 2.0, yy + 10.0), col, 4.0 if hot else 3.0, true)
			yy += 18.0
		c.draw_polygon(PackedVector2Array([
			Vector2(gx + gw / 2.0 - 9, area.end.y - 22),
			Vector2(gx + gw / 2.0 + 9, area.end.y - 22),
			Vector2(gx + gw / 2.0, area.end.y - 8)]),
			PackedColorArray([col]))
	# books already shelved, spine numbers up top
	for k in shelf.size():
		var bx := x0 + gw + float(k) * (sw + gw)
		var spine := Rect2(bx, area.position.y + 4, sw, book_h)
		var shade := 0.92 + 0.14 * fmod(float(int(shelf[k])) * 0.37, 1.0)
		var col := Color(base.r * shade, base.g * shade, base.b * shade)
		rrect(c, spine, 6, col, col.darkened(0.45), 3)
		c.draw_line(Vector2(bx + 5, spine.position.y + 34),
			Vector2(bx + sw - 5, spine.position.y + 34),
			Color(1, 1, 1, 0.55), 3.0, true)
		c.draw_line(Vector2(bx + 5, spine.end.y - 30),
			Vector2(bx + sw - 5, spine.end.y - 30),
			Color(1, 1, 1, 0.55), 3.0, true)
		dtext(c, str(int(shelf[k])),
			Vector2(bx + sw / 2.0, spine.position.y + 18),
			21 if sw >= 44.0 else 18, Color.WHITE)
		_draw_genre_icon(c, g, Vector2(bx + sw / 2.0, spine.end.y - 15),
			10.0, Color(1, 1, 1, 0.85))
	var flash := float(shelf_flash[g])
	if flash > 0.0:
		rrect(c, rect, 16, Color(0.50, 1.0, 0.58, flash * 0.50))
	elif flash < 0.0:
		rrect(c, rect, 16, Color(0.95, 0.25, 0.20, -flash * 0.50))
		dtext(c, "✕", rect.get_center(), 52, Color.WHITE)
	if hint_t > 0.0 and hint_dest == g:
		var pulse := 5.0 + sin(time_alive * 7.0) * 3.0
		rrect(c, rect.grow(pulse), 20, Color(0, 0, 0, 0),
			Color(1.0, 0.86, 0.40, 0.95), 6)

func _draw_trolley(c: Control) -> void:
	var rect := _trolley_rect()
	rrect(c, Rect2(rect.position + Vector2(0, 6), rect.size), 20,
		Color(0, 0, 0, 0.30))
	rrect(c, rect, 20, Color(0.16, 0.34, 0.38), Color(0.45, 0.85, 0.85, 0.8), 3)
	# repair cross + wrench-ish badge and a small stack of mended books
	var badge := rect.position + Vector2(64, 48)
	c.draw_circle(badge, 34, Color(0.96, 0.94, 0.88))
	c.draw_rect(Rect2(badge + Vector2(-8, -22), Vector2(16, 44)),
		Color(0.85, 0.28, 0.28))
	c.draw_rect(Rect2(badge + Vector2(-22, -8), Vector2(44, 16)),
		Color(0.85, 0.28, 0.28))
	for k in mini(repaired, 4):
		var bcol: Color = genre_cols[k % genre_cols.size()]
		rrect(c, Rect2(rect.end.x - 118 + float(k % 2) * 8.0,
			rect.end.y - 30 - float(k) * 15.0, 84, 14), 5, bcol,
			bcol.darkened(0.4), 2)
	for wx in [rect.position.x + 70.0, rect.end.x - 70.0]:
		c.draw_circle(Vector2(wx, rect.end.y - 10), 13, Color(0.14, 0.14, 0.17))
		c.draw_circle(Vector2(wx, rect.end.y - 10), 5, Color(0.62, 0.65, 0.72))
	var pill := Rect2(rect.get_center() + Vector2(-196, -26), Vector2(392, 52))
	rrect(c, pill, 26, Color(0.06, 0.20, 0.24, 0.95),
		Color(1, 1, 1, 0.55), 2)
	dtext(c, "REPAIR TROLLEY  ×%d" % repaired, pill.get_center(), 29,
		Color.WHITE)
	if trolley_flash > 0.0:
		rrect(c, rect, 20, Color(0.45, 0.95, 1.0, trolley_flash * 0.45))
	if hint_t > 0.0 and hint_dest == -1:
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
	dtext(c, "Shelve the returns before closing time", Vector2(w / 2, 100), 26,
		Color.WHITE, false)
	var bar := _bar_rect()
	rrect(c, bar, 17, Color(0, 0, 0, 0.35))
	var frac := clampf(time_left / maxf(time_total, 1.0), 0.0, 1.0)
	if frac > 0.01:
		rrect(c, Rect2(bar.position, Vector2(bar.size.x * frac, bar.size.y)),
			17, accent() if time_left > 20.0 else Color(0.98, 0.42, 0.36))
	dtext(c, "Library closes in %d:%02d" % [int(time_left) / 60,
		int(time_left) % 60], bar.get_center(), 27, Color.WHITE)
	_draw_cart(c)
	_draw_info(c)
	for g in genre_count:
		_draw_shelf(c, g)
	_draw_trolley(c)
	# book flying to its shelf or the trolley
	if not fly.is_empty():
		var t := clampf(float(fly["t"]), 0.0, 1.0)
		var p: Vector2 = (fly["from"] as Vector2).lerp(fly["to"], t)
		p.y -= sin(t * PI) * 90.0
		var bw2 := lerpf(96.0, 52.0, t)
		_draw_book(c, Rect2(p - Vector2(bw2 / 2.0, bw2 * 0.58),
			Vector2(bw2, bw2 * 1.16)),
			{"genre": int(fly["genre"]), "num": int(fly["num"]),
			"dmg": int(fly["dmg"]), "sev": 0.8, "title": ""})
	# dragged book follows the finger
	if dragging and not cart.is_empty():
		_draw_book(c, Rect2(drag_pos - Vector2(85, 88), Vector2(170, 176)),
			_current())
	var line := msg if msg_t > 0.0 else \
		("Combo x%d — keep shelving!" % combo if combo >= 3
		else "Torn, wet or loose pages? Repair trolley")
	var pill_w := 620.0
	rrect(c, Rect2(w / 2.0 - pill_w / 2.0, 1062, pill_w, 52), 26,
		Color(0, 0, 0, 0.42))
	dtext(c, line, Vector2(w / 2.0, 1088), 25,
		Color(1.0, 0.78, 0.62) if msg_t > 0.0 else Color.WHITE, msg_t > 0.0)
	c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

func selftest_step(_i: int) -> void:
	bot_t += 1
	# Competent librarian: damaged books to the trolley, healthy books
	# into the exact spine-order gap. Paced at one book per 15 steps;
	# arrivals keep the cart topped up, so screenshots catch a busy
	# mid-shift cart and the full self-test scores well without an
	# instant win.
	if bot_t % 30 != 0 or cart.is_empty():
		return
	var book := _current()
	if int(book["dmg"]) > 0:
		press(_scene_off() + (_trolley_rect().get_center()))
	else:
		var g := int(book["genre"])
		var gap := _correct_gap(g, int(book["num"]))
		press(_scene_off() + (Vector2(_gap_center_x(g, gap),
			_shelf_rect(g).get_center().y)))

# Menu motif (extracted verbatim from core draw_menu_art, "librarycart" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	center.y += 30
	# library panel: genre shelves above, the returns cart below
	# with a torn book on top bound for the repair trolley
	var lcs_panel := Rect2(center + Vector2(-196, -152),
		Vector2(392, 304))
	rrect(c, lcs_panel, 30, Color(0.23, 0.15, 0.28))
	var lcs_cols: Array = [Color(0.85, 0.30, 0.32),
		Color(0.15, 0.62, 0.66), Color(0.85, 0.58, 0.18),
		Color(0.58, 0.42, 0.88), Color(0.30, 0.72, 0.38)]
	var lcs_letters: Array = ["F", "S", "H", "P", "C"]
	# two stocked shelves with lettered spines
	for lcs_row in 2:
		var lcs_sy: float = -138.0 + float(lcs_row) * 86.0
		rrect(c, Rect2(center + Vector2(-182, lcs_sy + 62),
			Vector2(364, 14)), 6, Color(0.48, 0.34, 0.20),
			Color(0.32, 0.22, 0.12), 2)
		for lcs_k in 9:
			var lcs_g: int = (lcs_k + lcs_row * 2) % 5
			var lcs_bx: float = -176.0 + float(lcs_k) * 40.0
			var lcs_bh: float = 54.0 + fmod(float(lcs_k * 37
				+ lcs_row * 13), 9.0)
			var lcs_spine := Rect2(center + Vector2(lcs_bx,
				lcs_sy + 62.0 - lcs_bh), Vector2(32, lcs_bh))
			var lcs_col: Color = lcs_cols[lcs_g]
			rrect(c, lcs_spine, 5, lcs_col, lcs_col.darkened(0.45), 3)
			c.draw_line(lcs_spine.position + Vector2(4, 16),
				lcs_spine.position + Vector2(28, 16),
				Color(1, 1, 1, 0.55), 3.0, true)
			dtext(c, str(lcs_letters[lcs_g]),
				lcs_spine.get_center() + Vector2(0, 12), 20,
				Color.WHITE)
	# the returns cart, books aboard, one torn cover on top
	var lcs_cart := Rect2(center + Vector2(-150, 52),
		Vector2(300, 66))
	rrect(c, lcs_cart, 14, Color(0.40, 0.28, 0.19),
		Color(0.55, 0.58, 0.64), 5)
	c.draw_arc(center + Vector2(158, 74), 24, -PI * 0.55,
		PI * 0.55, 18, Color(0.62, 0.65, 0.72), 9.0, true)
	for lcs_wx in [-104.0, 104.0]:
		var lcs_wheel: Vector2 = center + Vector2(lcs_wx, 130)
		c.draw_circle(lcs_wheel, 17, Color(0.16, 0.15, 0.18))
		c.draw_circle(lcs_wheel, 7, Color(0.62, 0.65, 0.72))
	var lcs_books: Array = [
		[Vector2(-128, -6), 0, "F", false],
		[Vector2(-44, -22), 1, "S", true],
		[Vector2(44, -10), 3, "P", false]]
	for lcs_b in lcs_books:
		var lcs_bp: Vector2 = center + (lcs_b[0] as Vector2)
		var lcs_bg: int = int(lcs_b[1])
		var lcs_bcol: Color = lcs_cols[lcs_bg]
		var lcs_rect := Rect2(lcs_bp, Vector2(76, 92))
		var lcs_lean: float = sin(time_alive * 1.7
			+ lcs_bp.x * 0.02) * 2.0
		lcs_rect.position.y += lcs_lean
		rrect(c, Rect2(lcs_rect.position + Vector2(4, 5),
			lcs_rect.size), 9, Color(0, 0, 0, 0.35))
		rrect(c, lcs_rect, 9, lcs_bcol, lcs_bcol.darkened(0.45), 4)
		c.draw_rect(Rect2(lcs_rect.position + Vector2(0, 5),
			Vector2(13, 82)), lcs_bcol.darkened(0.28))
		c.draw_circle(lcs_rect.get_center() + Vector2(6, -14), 19,
			Color(0.98, 0.95, 0.88))
		dtext(c, str(lcs_b[2]),
			lcs_rect.get_center() + Vector2(6, -14), 25,
			lcs_bcol.darkened(0.35))
		rrect(c, Rect2(lcs_rect.get_center() + Vector2(-14, 12),
			Vector2(52, 30)), 10, Color(0.10, 0.08, 0.14, 0.88),
			Color(1, 1, 1, 0.65), 2)
		dtext(c, "548" if bool(lcs_b[3]) else ("239" if lcs_bg == 0 else "412"),
			lcs_rect.get_center() + Vector2(12, 27), 22, accent())
		if bool(lcs_b[3]):
			# torn corner on the science book: repair trolley!
			var lcs_corner: Vector2 = lcs_rect.position \
				+ Vector2(76, 0)
			var lcs_tear := PackedVector2Array([lcs_corner,
				lcs_corner + Vector2(0, 38),
				lcs_corner + Vector2(-16, 24),
				lcs_corner + Vector2(-11, 36),
				lcs_corner + Vector2(-27, 17),
				lcs_corner + Vector2(-38, 27),
				lcs_corner + Vector2(-32, 0)])
			c.draw_polygon(lcs_tear,
				PackedColorArray([Color(0.96, 0.92, 0.82)]))
			c.draw_polyline(lcs_tear, Color(0.55, 0.45, 0.32), 3.0, true)
	# repair cross badge floating by the torn book
	var lcs_badge: Vector2 = center + Vector2(118, -34) \
		+ Vector2(0, sin(time_alive * 2.4) * 5.0)
	c.draw_circle(lcs_badge, 30, Color(0.96, 0.94, 0.88))
	c.draw_arc(lcs_badge, 30, 0, TAU, 32, accent2(), 5.0, true)
	c.draw_rect(Rect2(lcs_badge + Vector2(-7, -19),
		Vector2(14, 38)), Color(0.85, 0.28, 0.28))
	c.draw_rect(Rect2(lcs_badge + Vector2(-19, -7),
		Vector2(38, 14)), Color(0.85, 0.28, 0.28))
	rrect(c, lcs_panel, 30, Color(0, 0, 0, 0),
		Color(0.42, 0.30, 0.24), 8)
