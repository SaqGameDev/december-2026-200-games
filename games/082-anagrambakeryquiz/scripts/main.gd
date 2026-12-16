# Anagram Bakery Quiz — each recipe card names a bake and clues one
# missing ingredient; its letters arrive scrambled on tiles. Tap the
# tiles in order to spell the ingredient before the oven timer runs out.
# A hint reveals the next letter for points; a wrong full spelling
# burns oven time. Distinct from orchard free-form words (#30) and the
# crossword grids (#56): one fixed target word per card, tile by tile.
extends "res://scripts/core.gd"

# [ingredient, recipe, clue] — 36 bakery ingredients
var word_bank: Array = [
	["FLOUR", "Rustic Loaf", "Ground wheat for dough"],
	["YEAST", "Brioche Buns", "Makes the dough rise"],
	["SUGAR", "Vanilla Cake", "Sweet white crystals"],
	["BUTTER", "Shortbread", "Churned cream, rich and yellow"],
	["COCOA", "Chocolate Muffins", "Ground beans for chocolate"],
	["HONEY", "Honey Glaze Tart", "Golden syrup from bees"],
	["LEMON", "Lemon Drizzle", "Sour yellow citrus"],
	["APPLE", "Orchard Pie", "Crisp fruit, red or green"],
	["PEACH", "Peach Cobbler", "Soft stone fruit with fuzz"],
	["CREAM", "Cream Horns", "Rich dairy for whipping"],
	["MILK", "Custard Slice", "White drink from cows"],
	["EGGS", "Sponge Cake", "Laid by hens, bind the batter"],
	["SALT", "Pretzel Twists", "A pinch seasons everything"],
	["OATS", "Oatmeal Cookies", "Hearty rolled grains"],
	["RICE", "Rice Pudding", "Small white grains"],
	["CORN", "Cornbread", "Golden kernels on a cob"],
	["VANILLA", "Vanilla Éclairs", "Fragrant pod, sweet aroma"],
	["CINNAMON", "Cinnamon Rolls", "Warm brown spice, rolled bark"],
	["ALMOND", "Almond Croissant", "Nut inside a hard shell"],
	["WALNUT", "Walnut Brownie", "Brain-shaped nut"],
	["HAZELNUT", "Hazelnut Torte", "Small round nut, praline star"],
	["CHERRY", "Cherry Bakewell", "Small red stone fruit"],
	["BANANA", "Banana Bread", "Curved yellow fruit"],
	["CARROT", "Carrot Cake", "Orange root vegetable"],
	["GINGER", "Gingerbread", "Spicy knobbly root"],
	["NUTMEG", "Spiced Custard", "Grated seed, warm spice"],
	["POPPY", "Poppy Seed Roll", "Tiny black seeds"],
	["SESAME", "Sesame Baps", "Small pale seeds on buns"],
	["RAISIN", "Raisin Scones", "Dried grape, wrinkled and sweet"],
	["COCONUT", "Coconut Macaroons", "Hairy tropical nut, white flesh"],
	["MOLASSES", "Molasses Cookies", "Dark thick syrup"],
	["CUSTARD", "Custard Tart", "Eggy yellow sauce, set or poured"],
	["MARMALADE", "Marmalade Loaf", "Bitter orange preserve"],
	["PISTACHIO", "Pistachio Cake", "Green nut in a split shell"],
	["BLUEBERRY", "Blueberry Muffins", "Small round blue fruit"],
	["RASPBERRY", "Raspberry Jam Tart", "Clustered pink-red berries"],
]

var cards_total: int = 4
var card_idx: int = 0           # cards completed
var deck: Array = []            # indices into word_bank
var target: String = ""
var recipe: String = ""
var clue: String = ""
var tiles: Array = []           # {ch, used}
var slots: Array = []           # tile index per slot, -1 = empty
var slot_locked: Array = []     # hint-placed letters cannot be removed
var time_left: float = 90.0
var time_total: float = 90.0
var finished: bool = false
var celebrate_t: float = 0.0
var wrong_t: float = 0.0
var card_clean: bool = true     # no hint / no wrong attempt this card
var hints_used: int = 0
var msg: String = ""
var msg_t: float = 0.0
var last_sec: int = -1
var bot_wait: int = 0
var flame_seed: float = 0.0

func game_config() -> Dictionary:
	return {
		"title": "Anagram Bakery Quiz",
		"subtitle": "Unscramble the ingredients. Beat the oven.",
		"howto": "Each recipe card names a bake and clues one missing ingredient — but its letters arrive scrambled on tiles. Tap the tiles in the right order to spell the ingredient and fill the card.\n\nTap a filled slot to take the last letter back, or CLEAR to empty it (hint letters stay). Stuck? HINT reveals the next letter in place, but costs 30 points. A wrong full spelling burns 5 seconds off the oven timer, so think before the last tile.\n\nFill every card before the oven timer runs out. Higher levels deal more cards with longer ingredients and less time per bake.",
		"hint": "Tap tiles to spell the ingredient",
		"motif": "anagrambakery",
		"has_levels": true,
		"bg_top": Color(0.30, 0.16, 0.10), "bg_bot": Color(0.55, 0.30, 0.16),
		"accent": Color(1.0, 0.72, 0.30), "accent2": Color(0.98, 0.55, 0.45),
		"panel": Color(0.24, 0.14, 0.10, 0.94),
	}

# ---------------------------------------------------------------- layout
func _tile_size() -> float:
	return 78.0 if target.length() <= 7 else 68.0
func _row_x(i: int, n: int) -> float:
	var ts: float = _tile_size()
	return W() * 0.5 + (float(i) - float(n - 1) * 0.5) * (ts + 8.0)
func _slot_pos(i: int) -> Vector2:
	return Vector2(_row_x(i, target.length()), 404.0)
func _tile_pos(i: int) -> Vector2:
	return Vector2(_row_x(i, tiles.size()), 548.0)
func _hint_rect() -> Rect2: return Rect2(W() * 0.5 - 262, 694, 248, 80)
func _clear_rect() -> Rect2: return Rect2(W() * 0.5 + 14, 694, 248, 80)

func reset_game() -> void:
	cards_total = mini(8, 3 + level)
	var per_card: float = maxf(15.0, 26.0 - float(level) * 1.5)
	time_total = per_card * float(cards_total)
	time_left = time_total
	card_idx = 0
	finished = false
	celebrate_t = 0.0
	wrong_t = 0.0
	hints_used = 0
	last_sec = -1
	bot_wait = 0
	msg = "The oven is hot — good luck!"
	msg_t = 2.4
	# deck: words whose length suits the level, shuffled, no repeats
	var min_len: int = 4 if level < 3 else (5 if level < 6 else 6)
	var max_len: int = 6 if level < 3 else (8 if level < 6 else 9)
	var pool: Array = []
	for i in word_bank.size():
		var wl: int = str(word_bank[i][0]).length()
		if wl >= min_len and wl <= max_len:
			pool.append(i)
	pool.shuffle()
	deck = pool.slice(0, cards_total)
	cards_total = deck.size()
	_deal_card()

func _deal_card() -> void:
	var entry: Array = word_bank[int(deck[card_idx])]
	target = str(entry[0])
	recipe = str(entry[1])
	clue = str(entry[2])
	card_clean = true
	celebrate_t = 0.0
	wrong_t = 0.0
	# scramble the letters (never dealt already solved)
	var letters: Array = []
	for k in target.length():
		letters.append(target[k])
	var tries: int = 0
	while tries < 24:
		letters.shuffle()
		tries += 1
		if "".join(letters) != target:
			break
	tiles.clear()
	for ch in letters:
		tiles.append({"ch": str(ch), "used": false})
	slots.clear()
	slot_locked.clear()
	for k in target.length():
		slots.append(-1)
		slot_locked.append(false)

func _first_empty() -> int:
	for i in slots.size():
		if int(slots[i]) < 0:
			return i
	return -1

func _spelled() -> String:
	var s: String = ""
	for i in slots.size():
		var ti: int = int(slots[i])
		s += str(tiles[ti]["ch"]) if ti >= 0 else "_"
	return s

func _place_tile(ti: int, locked: bool) -> void:
	var slot: int = _first_empty()
	if slot < 0:
		return
	tiles[ti]["used"] = true
	slots[slot] = ti
	slot_locked[slot] = locked
	if _first_empty() < 0:
		_check_card()

func _check_card() -> void:
	if _spelled() == target:
		celebrate_t = 1.0
		var pts: int = 50 + target.length() * 10 + (25 if card_clean else 0)
		sfx("success")
		burst(Vector2(W() * 0.5, 404), Color(1.0, 0.80, 0.40), 26, 320.0)
		add_score(pts, Vector2(W() * 0.5, 656), Color(1.0, 0.88, 0.45))
		if card_clean:
			msg = "Clean bake! +%d" % pts
		else:
			msg = "%s — card filled!" % target
		msg_t = 1.6
	else:
		wrong_t = 0.7
		card_clean = false
		time_left -= 5.0
		sfx("fail")
		buzz(55)
		do_shake(8.0)
		msg = "Wrong spelling — 5s burned!"
		msg_t = 1.8
		popup(Vector2(W() * 0.5, 656), "-5s", Color(1.0, 0.55, 0.45))

func _finish(win: bool) -> void:
	if finished:
		return
	finished = true
	if win:
		var bonus: int = int(time_left) * 3
		add_score(bonus)
		game_over(true, "Every recipe card filled! Oven-time bonus +%d." % bonus)
	else:
		game_over(false, "The oven timer ran out with %d of %d cards filled." % [card_idx, cards_total])

func tick_game(delta: float) -> void:
	if finished:
		return
	msg_t = maxf(0.0, msg_t - delta)
	if celebrate_t > 0.0:
		celebrate_t -= delta
		if celebrate_t <= 0.0:
			card_idx += 1
			if card_idx >= cards_total:
				_finish(true)
			else:
				_deal_card()
		return
	if wrong_t > 0.0:
		wrong_t -= delta
		if wrong_t <= 0.0:
			_clear_picks()
	time_left -= delta
	var sec: int = int(ceil(time_left))
	if sec != last_sec:
		last_sec = sec
		if sec <= 10 and sec > 0:
			sfx("tap", 1.5)
	if time_left <= 0.0:
		time_left = 0.0
		_finish(false)

func _clear_picks() -> void:
	for i in slots.size():
		var ti: int = int(slots[i])
		if ti >= 0 and not bool(slot_locked[i]):
			tiles[ti]["used"] = false
			slots[i] = -1

func press(pos: Vector2) -> void:
	if finished or celebrate_t > 0.0 or wrong_t > 0.0:
		return
	if _hint_rect().has_point(pos):
		_use_hint()
		return
	if _clear_rect().has_point(pos):
		_clear_picks()
		sfx("tap", 0.8)
		return
	# tap a filled slot: take back the last removable letter
	for i in slots.size():
		if pos.distance_to(_slot_pos(i)) <= _tile_size() * 0.55:
			for k in range(slots.size() - 1, -1, -1):
				var ti: int = int(slots[k])
				if ti >= 0 and not bool(slot_locked[k]):
					tiles[ti]["used"] = false
					slots[k] = -1
					sfx("tap", 0.9)
					return
			return
	for i in tiles.size():
		var td: Dictionary = tiles[i]
		if bool(td["used"]):
			continue
		if pos.distance_to(_tile_pos(i)) <= _tile_size() * 0.55:
			sfx("pop", 1.0 + float(_first_empty()) * 0.06)
			_place_tile(i, false)
			return

func _use_hint() -> void:
	var slot: int = _first_empty()
	if slot < 0:
		return
	var need: String = target[slot]
	for i in tiles.size():
		var td: Dictionary = tiles[i]
		if not bool(td["used"]) and str(td["ch"]) == need:
			hints_used += 1
			card_clean = false
			score = maxi(0, score - 30)
			popup(Vector2(W() * 0.5, 656), "-30 hint", Color(1.0, 0.75, 0.45))
			sfx("select")
			burst(_slot_pos(slot), Color(1.0, 0.85, 0.45), 12, 220.0)
			_place_tile(i, true)
			return
	msg = "That letter is placed — clear first"
	msg_t = 1.8
	sfx("fail", 1.2)

func hud_text() -> String:
	var t: int = int(ceil(time_left))
	return "Lv%d ◷%d:%02d" % [level, t / 60, t % 60]

# ---------------------------------------------------------------- drawing
func draw_game(c: Control) -> void:
	var w: float = W()
	# oven timer bar
	var frac: float = clampf(time_left / maxf(time_total, 1.0), 0.0, 1.0)
	var tbar := Rect2(40, 116, w - 80, 30)
	rrect(c, tbar, 15, Color(0.16, 0.09, 0.06, 0.9), Color(1, 1, 1, 0.65), 2)
	var tcol := Color(1.0, 0.62, 0.25) if frac > 0.25 else Color(0.95, 0.32, 0.26)
	if frac < 0.25 and int(time_alive * 4.0) % 2 == 0:
		tcol = Color(1.0, 0.45, 0.35)
	rrect(c, Rect2(tbar.position + Vector2(4, 4),
		Vector2((tbar.size.x - 8) * frac, 22)), 11, tcol)
	rrect(c, Rect2(w * 0.5 - 95, 118, 190, 26), 13, Color(0.99, 0.95, 0.86, 0.92))
	dtext(c, "OVEN TIMER", Vector2(w * 0.5, 131), 23, Color(0.25, 0.12, 0.05))
	# recipe card
	var card := Rect2(44, 164, w - 88, 158)
	rrect(c, card, 20, Color(0.99, 0.95, 0.86), Color(0.72, 0.45, 0.24), 3)
	for k in 6:
		c.draw_circle(Vector2(76 + k * (w - 152) / 5.0, 164), 9.0, Color(0.72, 0.45, 0.24))
	dtext(c, recipe, Vector2(w * 0.5, 208), 40, Color(0.45, 0.24, 0.10))
	dtext(c, clue, Vector2(w * 0.5, 254), 27, Color(0.55, 0.36, 0.20))
	rrect(c, Rect2(w * 0.5 - 118, 278, 236, 36), 18, Color(0.58, 0.34, 0.16))
	dtext(c, "Card %d of %d" % [mini(card_idx + 1, cards_total), cards_total],
		Vector2(w * 0.5, 297), 25, Color.WHITE)
	# slots
	var ts: float = _tile_size()
	for i in slots.size():
		var p: Vector2 = _slot_pos(i)
		var rect := Rect2(p - Vector2(ts, ts) * 0.5, Vector2(ts, ts))
		var ti: int = int(slots[i])
		if ti >= 0:
			var scol := Color(0.98, 0.80, 0.45)
			if celebrate_t > 0.0:
				scol = Color(0.55, 0.92, 0.55)
			elif wrong_t > 0.0:
				scol = Color(0.96, 0.50, 0.42)
			elif bool(slot_locked[i]):
				scol = Color(0.85, 0.90, 0.98)
			rrect(c, rect, 14, scol, Color(0.55, 0.32, 0.14), 3)
			dtext(c, str(tiles[ti]["ch"]), p, 44, Color(0.40, 0.22, 0.08))
		else:
			rrect(c, rect, 14, Color(1, 1, 1, 0.14), Color(1, 1, 1, 0.55), 2)
			if i == _first_empty() and celebrate_t <= 0.0:
				c.draw_arc(p, ts * 0.62, 0, TAU, 32,
					Color(1.0, 0.85, 0.45, 0.6 + sin(time_alive * 6.0) * 0.3), 3.5, true)
	dtext(c, "tap tiles in order", Vector2(w * 0.5, 466), 26, Color(1, 1, 1, 0.85))
	# scrambled tiles
	for i in tiles.size():
		var td: Dictionary = tiles[i]
		var p2: Vector2 = _tile_pos(i)
		var rect2 := Rect2(p2 - Vector2(ts, ts) * 0.5, Vector2(ts, ts))
		if bool(td["used"]):
			rrect(c, rect2, 14, Color(0.30, 0.20, 0.14, 0.55), Color(1, 1, 1, 0.25), 2)
		else:
			rrect(c, Rect2(rect2.position + Vector2(0, 5), rect2.size), 14,
				Color(0.35, 0.20, 0.10))
			rrect(c, rect2, 14, Color(0.99, 0.93, 0.80), Color(0.72, 0.45, 0.24), 3)
			dtext(c, str(td["ch"]), p2, 44, Color(0.45, 0.24, 0.10))
	# hint / clear buttons
	rrect(c, _hint_rect(), 20, Color(0.30, 0.55, 0.85), Color.WHITE, 3)
	dtext(c, "HINT  -30", _hint_rect().get_center(), 32, Color.WHITE)
	rrect(c, _clear_rect(), 20, Color(0.55, 0.38, 0.30), Color.WHITE, 3)
	dtext(c, "CLEAR", _clear_rect().get_center(), 32, Color.WHITE)
	if msg_t > 0.0:
		rrect(c, Rect2(w * 0.5 - 260, 806, 520, 50), 24, Color(0.16, 0.09, 0.06, 0.9),
			Color(1.0, 0.80, 0.45), 2)
		dtext(c, msg, Vector2(w * 0.5, 832), 26, Color(1.0, 0.92, 0.78))
	_draw_oven(c)

func _draw_oven(c: Control) -> void:
	var w: float = W()
	var oven := Rect2(w * 0.5 - 240, 892, 480, 300)
	rrect(c, oven, 26, Color(0.32, 0.30, 0.34), Color(0.16, 0.15, 0.18), 4)
	rrect(c, Rect2(oven.position + Vector2(24, 22), Vector2(432, 54)), 16, Color(0.22, 0.21, 0.25))
	for k in 4:
		c.draw_circle(oven.position + Vector2(70 + k * 112, 49), 19.0, Color(0.55, 0.53, 0.58))
		c.draw_line(oven.position + Vector2(70 + k * 112, 49),
			oven.position + Vector2(70 + k * 112 + 12, 38), Color(0.20, 0.19, 0.22), 5.0, true)
	var win := Rect2(oven.position + Vector2(44, 104), Vector2(392, 150))
	rrect(c, win, 20, Color(0.20, 0.08, 0.04), Color(0.12, 0.11, 0.14), 4)
	# flames
	for k in 7:
		var fx: float = win.position.x + 44 + k * 52.0
		var fh: float = 44.0 + sin(time_alive * 9.0 + float(k) * 1.7) * 14.0
		c.draw_polygon(PackedVector2Array([
			Vector2(fx - 20, win.position.y + 142), Vector2(fx, win.position.y + 142 - fh),
			Vector2(fx + 20, win.position.y + 142)]),
			PackedColorArray([Color(1.0, 0.55, 0.18)]))
		c.draw_polygon(PackedVector2Array([
			Vector2(fx - 10, win.position.y + 142),
			Vector2(fx, win.position.y + 142 - fh * 0.55),
			Vector2(fx + 10, win.position.y + 142)]),
			PackedColorArray([Color(1.0, 0.85, 0.40)]))
	# loaves inside = cards completed
	for k in cards_total:
		var lx: float = win.position.x + 52 + float(k) * (392.0 - 104.0) / float(maxi(cards_total - 1, 1))
		if cards_total == 1:
			lx = win.get_center().x
		var baked: bool = k < card_idx or (k == card_idx and celebrate_t > 0.0)
		var lcol := Color(0.85, 0.58, 0.28) if baked else Color(0.45, 0.34, 0.26)
		c.draw_circle(Vector2(lx, win.position.y + 96), 27.0, lcol)
		c.draw_rect(Rect2(lx - 27, win.position.y + 96, 54, 22), lcol)
		if baked:
			c.draw_line(Vector2(lx - 14, win.position.y + 82), Vector2(lx - 4, win.position.y + 92),
				Color(0.65, 0.40, 0.16), 4.0, true)
			c.draw_line(Vector2(lx + 4, win.position.y + 82), Vector2(lx + 14, win.position.y + 92),
				Color(0.65, 0.40, 0.16), 4.0, true)
	rrect(c, Rect2(oven.position + Vector2(150, 266), Vector2(180, 16)), 8, Color(0.62, 0.60, 0.65))

func selftest_step(_i: int) -> void:
	if finished or celebrate_t > 0.0 or wrong_t > 0.0:
		return
	# bot: tap the correct next letter tile every few steps
	bot_wait -= 1
	if bot_wait > 0:
		return
	bot_wait = 6
	var slot: int = _first_empty()
	if slot < 0:
		return
	var need: String = target[slot]
	for i in tiles.size():
		var td: Dictionary = tiles[i]
		if not bool(td["used"]) and str(td["ch"]) == need:
			press(_tile_pos(i))
			return

# Menu motif (extracted verbatim from core draw_menu_art, "anagrambakery" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	# recipe card, scrambled tiles LUORF, loaf in the oven glow
	var abq_card := Rect2(center + Vector2(-148, -128), Vector2(296, 104))
	rrect(c, abq_card, 18, Color(0.99, 0.95, 0.86), Color(0.72, 0.45, 0.24), 3)
	for abq_k in 5:
		c.draw_circle(center + Vector2(-116.0 + float(abq_k) * 58.0, -128),
			8.0, Color(0.72, 0.45, 0.24))
	dtext(c, "Rustic Loaf", center + Vector2(0, -92), 36,
		Color(0.45, 0.24, 0.10))
	dtext(c, "Ground wheat for dough", center + Vector2(0, -52), 23,
		Color(0.45, 0.28, 0.15), false)
	# scrambled letter tiles with a shuffle arrow
	var abq_letters: Array = ["L", "U", "O", "R", "F"]
	for abq_i in 5:
		var abq_p := center + Vector2(-116.0 + float(abq_i) * 58.0, 26)
		rrect(c, Rect2(abq_p - Vector2(26, 22), Vector2(52, 52)), 11,
			Color(0.35, 0.20, 0.10))
		rrect(c, Rect2(abq_p - Vector2(26, 27), Vector2(52, 52)), 11,
			Color(0.99, 0.93, 0.80), Color(0.72, 0.45, 0.24), 3)
		dtext(c, str(abq_letters[abq_i]), abq_p + Vector2(0, -1), 36,
			Color(0.45, 0.24, 0.10))
	var abq_sway: float = sin(time_alive * 3.0) * 5.0
	c.draw_arc(center + Vector2(148, 26), 22.0, -1.2, 2.4, 20,
		Color(1.0, 0.85, 0.45), 5.0, true)
	c.draw_polygon(PackedVector2Array([center + Vector2(168 + abq_sway, 6),
		center + Vector2(150, 2), center + Vector2(156, 20)]),
		PackedColorArray([Color(1.0, 0.85, 0.45)]))
	# oven window with flames and a baked loaf
	var abq_oven := Rect2(center + Vector2(-128, 66), Vector2(256, 74))
	rrect(c, abq_oven, 16, Color(0.20, 0.08, 0.04), Color(0.45, 0.28, 0.16), 3)
	for abq_f in 6:
		var abq_fx: float = center.x - 100.0 + float(abq_f) * 40.0
		var abq_fh: float = 30.0 + sin(time_alive * 9.0 + float(abq_f) * 1.7) * 9.0
		c.draw_polygon(PackedVector2Array([
			Vector2(abq_fx - 14, center.y + 134),
			Vector2(abq_fx, center.y + 134 - abq_fh),
			Vector2(abq_fx + 14, center.y + 134)]),
			PackedColorArray([Color(1.0, 0.55, 0.18)]))
		c.draw_polygon(PackedVector2Array([
			Vector2(abq_fx - 7, center.y + 134),
			Vector2(abq_fx, center.y + 134 - abq_fh * 0.55),
			Vector2(abq_fx + 7, center.y + 134)]),
			PackedColorArray([Color(1.0, 0.85, 0.40)]))
	var abq_loaf := center + Vector2(0, 104)
	c.draw_circle(abq_loaf, 30.0, Color(0.85, 0.58, 0.28))
	c.draw_rect(Rect2(abq_loaf - Vector2(30, 0), Vector2(60, 26)),
		Color(0.85, 0.58, 0.28))
	c.draw_line(abq_loaf + Vector2(-15, -16), abq_loaf + Vector2(-5, -5),
		Color(0.65, 0.40, 0.16), 4.5, true)
	c.draw_line(abq_loaf + Vector2(5, -16), abq_loaf + Vector2(15, -5),
		Color(0.65, 0.40, 0.16), 4.5, true)
	for abq_s in 3:
		var abq_st: float = fmod(time_alive * 0.6 + float(abq_s) * 0.33, 1.0)
		c.draw_arc(abq_loaf + Vector2(-22.0 + float(abq_s) * 22.0,
			-44.0 - abq_st * 26.0), 9.0, PI * 0.15, PI * 0.95, 14,
			Color(1, 1, 1, 0.55 * (1.0 - abq_st)), 3.5, true)
