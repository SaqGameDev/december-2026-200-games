# Bakery Shelf Sorting — the shop opens soon and the baking tray is full.
# Arrange fresh pastries on three shelves before opening time: each shelf
# holds one pastry type only (the first item placed labels it) and shelf
# space is limited, so match each type to a shelf big enough for the whole
# batch. Day-old pastries (dull, with an OLD tag) must never go on a shelf
# — they belong in the discount basket, and fresh stock in the basket is
# wasted. Either mistake costs a strike; three strikes and the inspector
# shuts you down. A mis-labelled shelf can be cleared back to the tray,
# but it costs ten seconds of opening time.
extends "res://scripts/core.gd"

# pastry kinds: 0 croissant, 1 muffin, 2 berry tart
const TYPE_NAMES := ["CROISSANTS", "MUFFINS", "BERRY TARTS"]
const TYPE_ONE := ["croissant", "muffin", "berry tart"]

var tray: Array = []         # {type, old, slot} waiting on the baking tray
var shelves: Array = []      # {cap, type, items:Array, flash, bad}
var basket: Array = []       # types of day-old pastries discounted
var type_total: Array = [0, 0, 0]
var tray_cols: int = 5
var tray_rows: int = 4
var placed: int = 0
var total_items: int = 0
var strikes: int = 0
var combo: int = 0
var best_combo: int = 0
var time_left: float = 100.0
var time_total: float = 100.0
var selected: Dictionary = {}
var drag_item: Dictionary = {}
var drag_pos := Vector2.ZERO
var drag_moved: float = 0.0
var msg: String = ""
var msg_t: float = 0.0
var bot_t: int = 0

var type_cols: Array[Color] = [Color(0.96, 0.62, 0.22), Color(0.85, 0.38, 0.52),
	Color(0.55, 0.36, 0.85)]

func game_config() -> Dictionary:
	return {
		"title": "Bakery Shelf Sorting",
		"subtitle": "Stock the shelves before opening.",
		"howto": "The baking tray is full and the shop opens soon. Tap a pastry, then tap where it goes — or drag it there.\n\nEach of the three shelves holds ONE pastry type: the first fresh pastry you place labels the shelf. Shelf space is limited, so check the fresh counts and give each type a shelf big enough for its whole batch. Tap a shelf's CLEAR tag to send its pastries back to the tray, but that costs 10 seconds.\n\nDay-old pastries look dull and carry an OLD tag. They must go in the discount basket, never on a shelf — and fresh pastries must never go in the basket. Either mistake is a strike (the pastry stays on the tray). Three strikes, or opening time with a messy tray, ends the morning!",
		"hint": "Fresh to shelves, OLD to basket",
		"motif": "bakeryshelf",
		"has_levels": true,
		"bg_top": Color(0.271, 0.141, 0.212), "bg_bot": Color(0.149, 0.075, 0.118),
		"accent": Color(1.0, 0.686, 0.302), "accent2": Color(0.937, 0.478, 0.573),
		"panel": Color(0.188, 0.102, 0.157, 0.94),
	}

# ---------------------------------------------------------------- layout
func _shelf_rect(i: int) -> Rect2:
	return Rect2(36, 228 + i * 120, 720.0 - 72, 104)

func _clear_rect(i: int) -> Rect2:
	var r := _shelf_rect(i)
	return Rect2(r.position.x + r.size.x - 150, r.position.y + 8, 140, 38)

func _basket_rect() -> Rect2:
	return Rect2(36, 596, 392, 108)

func _info_rect() -> Rect2:
	return Rect2(444, 596, 720.0 - 480, 108)

func _tray_rect() -> Rect2:
	return Rect2(36, 724, 720.0 - 72, 420)

func _tray_center(item: Dictionary) -> Vector2:
	var r := _tray_rect()
	var slot := int(item["slot"])
	var gx := slot % tray_cols
	var gy := slot / tray_cols
	var gw := r.size.x / float(tray_cols)
	var gh := (r.size.y - 44.0) / float(tray_rows)
	return Vector2(r.position.x + (float(gx) + 0.5) * gw,
		r.position.y + 44.0 + (float(gy) + 0.5) * gh)

func _shelf_at(pos: Vector2) -> int:
	for i in 3:
		if _shelf_rect(i).grow(6.0).has_point(pos):
			return i
	return -1

func _say(text: String) -> void:
	msg = text
	msg_t = 2.8

# ---------------------------------------------------------------- setup
func reset_game() -> void:
	tray.clear()
	shelves.clear()
	basket.clear()
	placed = 0
	strikes = 0
	combo = 0
	best_combo = 0
	selected = {}
	drag_item = {}
	msg = ""
	msg_t = 0.0
	bot_t = 0
	# shelf capacities differ, and the fresh batch sizes are the same three
	# numbers in a different order — so a type only fits its whole batch on
	# exactly one shelf, and the player must plan the assignment
	var big := mini(5 + level - 1, 7)
	var caps: Array = [big, big - 1, big - 2]
	_shuffle(caps)
	var counts: Array = caps.duplicate()
	var guard := 0
	while counts == caps and guard < 12:
		_shuffle(counts)
		guard += 1
	for i in 3:
		shelves.append({"cap": int(caps[i]), "type": -1, "items": [],
			"flash": 0.0, "bad": 0.0})
		type_total[i] = int(counts[i])
	var old_count := mini(3 + level, 6)
	var items: Array = []
	for t in 3:
		for k in int(counts[t]):
			items.append({"type": t, "old": false, "slot": 0})
	for k in old_count:
		items.append({"type": rng.randi_range(0, 2), "old": true, "slot": 0})
	_shuffle(items)
	total_items = items.size()
	tray_cols = 6 if total_items > 20 else 5
	tray_rows = int(ceil(float(total_items) / float(tray_cols)))
	for i in items.size():
		items[i]["slot"] = i
		tray.append(items[i])
	time_total = clampf(118.0 - float(level) * 6.0, 72.0, 112.0)
	time_left = time_total

func _shuffle(a: Array) -> void:
	for i in range(a.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp = a[i]
		a[i] = a[j]
		a[j] = tmp

func _fresh_left(t: int) -> int:
	var n := 0
	for item in tray:
		if int(item["type"]) == t and not bool(item["old"]):
			n += 1
	return n

# ---------------------------------------------------------------- play
func press(pos: Vector2) -> void:
	pos -= _scene_off()  # Patch Pass 4 viewport
	if not selected.is_empty() and tray.has(selected):
		var si := _shelf_at(pos)
		if si >= 0:
			var item: Dictionary = selected
			selected = {}
			_place(item, si)
			return
		if _basket_rect().grow(6.0).has_point(pos):
			var item2: Dictionary = selected
			selected = {}
			_place(item2, -1)
			return
	# clear tags only work with empty hands, so a placement tap can never
	# accidentally empty a shelf
	if selected.is_empty():
		for i in 3:
			if _clear_rect(i).grow_individual(6, 6, 6, 30).has_point(pos) \
					and not (shelves[i]["items"] as Array).is_empty():
				_clear_shelf(i)
				return
	var best: Dictionary = {}
	var best_d := 64.0
	for item in tray:
		var d := pos.distance_to(_tray_center(item))
		if d < best_d:
			best_d = d
			best = item
	if not best.is_empty():
		drag_item = best
		drag_pos = pos
		drag_moved = 0.0
		selected = {}
		sfx("tap", 1.25)
	else:
		selected = {}

func drag(pos: Vector2, rel: Vector2) -> void:
	pos -= _scene_off()  # Patch Pass 4 viewport
	if not drag_item.is_empty():
		drag_pos = pos
		drag_moved += rel.length()

func release(pos: Vector2) -> void:
	pos -= _scene_off()  # Patch Pass 4 viewport
	if drag_item.is_empty():
		return
	var item: Dictionary = drag_item
	drag_item = {}
	if not tray.has(item):
		return
	if drag_moved < 26.0:
		selected = item
		sfx("select", 1.2)
		_say("Picked up — tap a shelf or basket.")
		return
	var si := _shelf_at(pos)
	if si >= 0:
		_place(item, si)
	elif _basket_rect().grow(6.0).has_point(pos):
		_place(item, -1)
	else:
		selected = {}

func _place(item: Dictionary, dest: int) -> void:
	if not tray.has(item) or state != ST_PLAYING:
		return
	var t := int(item["type"])
	var old := bool(item["old"])
	if dest < 0:
		# discount basket: day-old only
		if not old:
			_strike("Fresh %s wasted in the basket!" % TYPE_ONE[t],
				_basket_rect().get_center() + Vector2(0, -66))
			return
		tray.erase(item)
		basket.append(t)
		placed += 1
		combo += 1
		best_combo = maxi(best_combo, combo)
		add_score(40 + mini(combo - 1, 10) * 4,
			_basket_rect().get_center() + Vector2(0, -66), accent2())
		burst(_basket_rect().get_center(), accent2(), 12, 200.0)
		sfx("collect", 0.9 + mini(combo, 10) * 0.04)
		buzz(14)
		_check_win()
		return
	var shelf: Dictionary = shelves[dest]
	var rect := _shelf_rect(dest)
	if old:
		shelf["bad"] = 0.7
		_strike("Day-old %s on a shelf!" % TYPE_ONE[t],
			Vector2(rect.end.x - 96, rect.get_center().y + 36))
		return
	var shelf_type := int(shelf["type"])
	if shelf_type >= 0 and shelf_type != t:
		_say("That shelf is for %s." % TYPE_NAMES[shelf_type].to_lower())
		sfx("fail", 1.3)
		do_shake(4.0)
		return
	if (shelf["items"] as Array).size() >= int(shelf["cap"]):
		_say("Shelf full — no room for more %s." % TYPE_NAMES[t].to_lower())
		sfx("fail", 1.2)
		do_shake(4.0)
		return
	tray.erase(item)
	if shelf_type < 0:
		shelf["type"] = t
		if int(shelf["cap"]) != int(type_total[t]):
			_say("Shelf holds %d, but %d %s baked!" % [int(shelf["cap"]),
				int(type_total[t]), TYPE_NAMES[t].to_lower()])
	(shelf["items"] as Array).append(item)
	shelf["flash"] = 0.5
	placed += 1
	combo += 1
	best_combo = maxi(best_combo, combo)
	add_score(50 + mini(combo - 1, 10) * 5,
		Vector2(rect.end.x - 96, rect.get_center().y + 36), accent())
	burst(rect.get_center() + Vector2(0, 16), type_cols[t], 10, 190.0)
	sfx("pop", 0.95 + mini(combo, 10) * 0.05)
	buzz(14)
	if combo > 0 and combo % 8 == 0:
		_say("Combo x%d — shelves looking lovely!" % combo)
		sfx("success", 1.15)
	_check_win()

func _clear_shelf(i: int) -> void:
	var shelf: Dictionary = shelves[i]
	var items: Array = shelf["items"]
	if items.is_empty() or state != ST_PLAYING:
		return
	for item in items:
		tray.append(item)
		placed -= 1
	items.clear()
	shelf["type"] = -1
	combo = 0
	time_left = maxf(0.0, time_left - 10.0)  # Patch 11: floor of 1.0 let clear/place cycles farm time+score
	_say("Shelf cleared — 10 seconds gone.")
	sfx("tap", 0.75)
	buzz(30)

func _strike(text: String, anchor: Vector2) -> void:
	strikes += 1
	combo = 0
	add_score(-25, anchor, Color(1.0, 0.45, 0.40))
	do_shake(9.0)
	buzz(70)
	_say("✕ " + text)
	sfx("fail", 1.0)
	if strikes >= 3 and state == ST_PLAYING:
		game_over(false, "Three strikes — the inspector closes the bakery. Arranged %d of %d." % [
			placed, total_items])

func _check_win() -> void:
	if placed < total_items or state != ST_PLAYING:
		return
	var bonus := int(time_left) * 5 + (3 - strikes) * 100 + best_combo * 5
	add_score(bonus)
	game_over(true, "Shelves stocked with %d seconds to spare, best combo x%d. Bonus +%d." % [
		int(time_left), best_combo, bonus])

func tick_game(delta: float) -> void:
	if msg_t > 0.0:
		msg_t -= delta
	for shelf in shelves:
		shelf["flash"] = maxf(0.0, float(shelf["flash"]) - delta)
		shelf["bad"] = maxf(0.0, float(shelf["bad"]) - delta)
	if state != ST_PLAYING:
		return
	time_left -= delta
	if time_left <= 0.0:
		time_left = 0.0
		sfx("gameover", 0.9)
		game_over(false, "Opening time! %d pastries still on the tray." % tray.size())

func hud_text() -> String:
	return "Lv%d %d/%d ✕%d/3" % [level, placed, total_items, strikes]

# ---------------------------------------------------------------- drawing
func _ellipse_pts(center: Vector2, rx: float, ry: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for k in 24:
		var a := float(k) / 24.0 * TAU
		pts.append(center + Vector2(cos(a) * rx, sin(a) * ry))
	return pts

func _draw_pastry(c: Control, t: int, old: bool, center: Vector2, sc: float) -> void:
	var dull := Color(0.52, 0.47, 0.42)
	# plate
	c.draw_polygon(_ellipse_pts(center + Vector2(0, 30 * sc), 40 * sc, 11 * sc),
		PackedColorArray([Color(0.96, 0.93, 0.88, 0.92)]))
	c.draw_polyline(_ellipse_pts(center + Vector2(0, 30 * sc), 40 * sc, 11 * sc),
		Color(0.72, 0.66, 0.62, 0.8), 2.5, true)
	match t:
		0:  # croissant: golden segments along a crescent arc
			var base := Color(0.93, 0.60, 0.24)
			var lite := Color(1.0, 0.78, 0.42)
			if old:
				base = base.lerp(dull, 0.65)
				lite = lite.lerp(dull, 0.65)
			for k in 5:
				var f := float(k - 2)
				var p := center + Vector2(f * 17.0, absf(f) * 7.0 - 4.0) * sc
				var r := (21.0 - absf(f) * 4.5) * sc
				c.draw_circle(p, r, base)
				c.draw_circle(p + Vector2(-4, -6) * sc, r * 0.55, lite)
				c.draw_arc(p, r * 0.92, PI * 0.15, PI * 0.85, 14,
					base.darkened(0.35), 3.5 * sc, true)
		1:  # muffin: striped cup, domed top, berries
			var cup := Color(0.85, 0.38, 0.52)
			var top := Color(0.98, 0.72, 0.42)
			if old:
				cup = cup.lerp(dull, 0.65)
				top = top.lerp(dull, 0.65)
			var pts := PackedVector2Array([center + Vector2(-26, 2) * sc,
				center + Vector2(26, 2) * sc, center + Vector2(19, 30) * sc,
				center + Vector2(-19, 30) * sc])
			c.draw_polygon(pts, PackedColorArray([cup]))
			for k in 4:
				var x := -18.0 + float(k) * 12.0
				c.draw_line(center + Vector2(x, 4) * sc,
					center + Vector2(x * 0.75, 28) * sc, cup.darkened(0.30), 4.0 * sc, true)
			c.draw_circle(center + Vector2(-16, -4) * sc, 17 * sc, top)
			c.draw_circle(center + Vector2(16, -4) * sc, 17 * sc, top)
			c.draw_circle(center + Vector2(0, -14) * sc, 20 * sc, top.lightened(0.12))
			var berry := Color(0.42, 0.24, 0.62)
			if old:
				berry = berry.lerp(dull, 0.6)
			for off in [Vector2(-12, -16), Vector2(6, -24), Vector2(14, -8),
					Vector2(-2, -6)]:
				c.draw_circle(center + (off as Vector2) * sc, 5.5 * sc, berry)
				c.draw_circle(center + (off as Vector2) * sc + Vector2(-2, -2) * sc,
					1.8 * sc, Color(1, 1, 1, 0.8))
		2:  # berry tart: crust ring, jam, berries and mint
			var crust := Color(0.88, 0.64, 0.34)
			var jam := Color(0.72, 0.22, 0.42)
			if old:
				crust = crust.lerp(dull, 0.65)
				jam = jam.lerp(dull, 0.65)
			c.draw_polygon(_ellipse_pts(center + Vector2(0, 8 * sc), 38 * sc, 26 * sc),
				PackedColorArray([crust.darkened(0.18)]))
			c.draw_polygon(_ellipse_pts(center + Vector2(0, 2 * sc), 38 * sc, 26 * sc),
				PackedColorArray([crust]))
			c.draw_polygon(_ellipse_pts(center + Vector2(0, 1 * sc), 30 * sc, 19 * sc),
				PackedColorArray([jam]))
			var berry2 := Color(0.95, 0.30, 0.38)
			if old:
				berry2 = berry2.lerp(dull, 0.6)
			for off in [Vector2(-16, -2), Vector2(0, -9), Vector2(16, -2),
					Vector2(-8, 7), Vector2(9, 7)]:
				c.draw_circle(center + (off as Vector2) * sc, 7.5 * sc, berry2)
				c.draw_circle(center + (off as Vector2) * sc + Vector2(-2.5, -2.5) * sc,
					2.2 * sc, Color(1, 1, 1, 0.85))
			var mint := Color(0.30, 0.75, 0.42)
			if old:
				mint = mint.lerp(dull, 0.6)
			c.draw_polygon(PackedVector2Array([center + Vector2(0, -12) * sc,
				center + Vector2(12, -20) * sc, center + Vector2(4, -6) * sc]),
				PackedColorArray([mint]))
	if old:
		# grey OLD tag, the day-old tell
		var tag := Rect2(center + Vector2(10, -46) * sc, Vector2(56, 28))
		rrect(c, tag, 8, Color(0.38, 0.36, 0.38), Color(1, 1, 1, 0.75), 2)
		dtext(c, "OLD", tag.get_center(), 20, Color.WHITE)
	else:
		# fresh sparkle
		var sp := center + Vector2(30, -30) * sc
		var tw := 0.55 + 0.45 * sin(time_alive * 4.0 + center.x * 0.05)
		c.draw_line(sp + Vector2(-7, 0), sp + Vector2(7, 0),
			Color(1, 0.95, 0.70, tw), 3.0, true)
		c.draw_line(sp + Vector2(0, -7), sp + Vector2(0, 7),
			Color(1, 0.95, 0.70, tw), 3.0, true)

func _draw_shelf(c: Control, i: int) -> void:
	var shelf: Dictionary = shelves[i]
	var rect := _shelf_rect(i)
	var cap := int(shelf["cap"])
	var t := int(shelf["type"])
	# wall panel + wooden plank
	rrect(c, rect, 18, Color(0.98, 0.90, 0.80, 0.14), Color(1, 1, 1, 0.22), 2)
	rrect(c, Rect2(rect.position + Vector2(0, rect.size.y - 16),
		Vector2(rect.size.x, 16)), 8, Color(0.55, 0.36, 0.20),
		Color(0.38, 0.24, 0.12), 2)
	for k in 5:
		var gx := rect.position.x + 60.0 + float(k) * 130.0
		c.draw_line(Vector2(gx, rect.position.y + rect.size.y - 12),
			Vector2(gx + 44, rect.position.y + rect.size.y - 12),
			Color(0.42, 0.27, 0.14, 0.8), 3.0, true)
	# slot guides
	var items: Array = shelf["items"]
	for k in cap:
		var sx := rect.position.x + (float(k) + 0.5) * rect.size.x / float(cap)
		var sy := rect.position.y + 66.0
		if k >= items.size():
			c.draw_arc(Vector2(sx, sy), 30.0, 0, TAU, 32,
				Color(1, 1, 1, 0.28), 3.0, true)
	for k in items.size():
		var sx2 := rect.position.x + (float(k) + 0.5) * rect.size.x / float(cap)
		_draw_pastry(c, int(items[k]["type"]), false,
			Vector2(sx2, rect.position.y + 62.0), 0.72)
	# label pill (backing, so it reads over the panel edge)
	var label := ""
	var label_col := Color(0.30, 0.20, 0.26, 0.92)
	if t < 0:
		label = "EMPTY SHELF • HOLDS %d" % cap
	else:
		label = "%s  %d/%d" % [TYPE_NAMES[t], items.size(), cap]
		label_col = type_cols[t].darkened(0.45)
	var pill := Rect2(rect.position + Vector2(10, 8), Vector2(380, 38))
	rrect(c, pill, 19, label_col, Color(1, 1, 1, 0.55), 2)
	dtext(c, label, pill.get_center(), 26, Color.WHITE)
	if not items.is_empty():
		var cr := _clear_rect(i)
		rrect(c, cr, 19, Color(0.42, 0.30, 0.38, 0.95), Color(1, 1, 1, 0.45), 2)
		dtext(c, "CLEAR −10s", cr.get_center(), 22, Color.WHITE, false)
	var flash := float(shelf["flash"])
	if flash > 0.0:
		rrect(c, rect, 18, Color(0.50, 1.0, 0.58, flash * 0.45))
	var bad := float(shelf["bad"])
	if bad > 0.0:
		rrect(c, rect, 18, Color(0.95, 0.25, 0.20, bad * 0.45))
		dtext(c, "✕", rect.get_center() + Vector2(0, 14), 56, Color.WHITE)

func _draw_basket(c: Control) -> void:
	var rect := _basket_rect()
	var body := PackedVector2Array([rect.position + Vector2(16, 34),
		rect.position + Vector2(rect.size.x - 16, 34),
		rect.position + Vector2(rect.size.x - 44, rect.size.y - 6),
		rect.position + Vector2(44, rect.size.y - 6)])
	c.draw_polygon(body, PackedColorArray([Color(0.72, 0.50, 0.28)]))
	c.draw_polyline(body + PackedVector2Array([body[0]]),
		Color(0.48, 0.32, 0.16), 4.0, true)
	for k in 6:
		var x := rect.position.x + 56.0 + float(k) * 56.0
		c.draw_line(Vector2(x, rect.position.y + 40),
			Vector2(x - 8, rect.position.y + rect.size.y - 12),
			Color(0.52, 0.35, 0.18, 0.85), 6.0, true)
	for k in 2:
		var y := rect.position.y + 58.0 + float(k) * 24.0
		c.draw_line(Vector2(rect.position.x + 30, y),
			Vector2(rect.position.x + rect.size.x - 30, y),
			Color(0.52, 0.35, 0.18, 0.65), 5.0, true)
	rrect(c, Rect2(rect.position + Vector2(4, 22), Vector2(rect.size.x - 8, 20)),
		10, Color(0.82, 0.60, 0.34), Color(0.48, 0.32, 0.16), 3)
	# discounted pastries peeking over the rim
	for k in mini(basket.size(), 5):
		var px := rect.position.x + 70.0 + float(k) * 64.0
		_draw_pastry(c, int(basket[k]), true, Vector2(px, rect.position.y + 30), 0.55)
	var pill := Rect2(rect.get_center() + Vector2(-184, 12), Vector2(368, 40))
	rrect(c, pill, 20, Color(0.30, 0.20, 0.26, 0.94), Color(1, 1, 1, 0.55), 2)
	dtext(c, "DISCOUNT BASKET  ×%d" % basket.size(), pill.get_center(), 26,
		Color(1.0, 0.70, 0.74))

func _draw_info(c: Control) -> void:
	var rect := _info_rect()
	rrect(c, rect, 18, Color(0.98, 0.90, 0.80, 0.14), Color(1, 1, 1, 0.22), 2)
	dtext(c, "FRESH LEFT", rect.position + Vector2(rect.size.x / 2.0, 20), 25,
		Color.WHITE)
	for t in 3:
		var y := rect.position.y + 48.0 + float(t) * 27.0
		c.draw_circle(Vector2(rect.position.x + 34, y), 10.0, type_cols[t])
		c.draw_circle(Vector2(rect.position.x + 30, y - 3), 3.5,
			Color(1, 1, 1, 0.75))
		var left := _fresh_left(t)
		dtext(c, "%s ×%d" % [TYPE_NAMES[t], left],
			Vector2(rect.position.x + 138.0, y), 20,
			Color(0.55, 1.0, 0.65) if left == 0 else Color.WHITE)

# Patch Pass 4 viewport: fixed 720x1280 scene centred on tall/tablet
# screens. draw_game draws at +_scene_off(), press/drag/release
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
	var w := 720.0
	# awning stripes over the shopfront
	for k in 9:
		var x := float(k) * 80.0
		var colr := Color(0.85, 0.32, 0.38) if k % 2 == 0 else Color(0.97, 0.93, 0.86)
		c.draw_polygon(PackedVector2Array([Vector2(x, 92), Vector2(x + 80, 92),
			Vector2(x + 72, 122), Vector2(x + 8, 122)]),
			PackedColorArray([colr]))
		c.draw_circle(Vector2(x + 40, 122), 16.0, colr)
	dtext(c, "Arrange the shelves before opening!", Vector2(w / 2, 152), 28,
		Color.WHITE, false)
	# opening-time bar
	var bar := Rect2(40, 170, w - 80, 34)
	rrect(c, bar, 17, Color(0, 0, 0, 0.35))
	var frac := clampf(time_left / maxf(time_total, 1.0), 0.0, 1.0)
	if frac > 0.01:
		var bar_col := accent() if time_left > 20.0 else Color(0.98, 0.42, 0.36)
		rrect(c, Rect2(bar.position, Vector2(bar.size.x * frac, bar.size.y)), 17,
			bar_col)
	var mins := int(time_left) / 60
	var secs := int(time_left) % 60
	rrect(c, Rect2(bar.get_center() + Vector2(-120, -17), Vector2(240, 34)),
		17, Color(0, 0, 0, 0.55))
	dtext(c, "Opens in %d:%02d" % [mins, secs], bar.get_center(), 27, Color.WHITE)
	for i in 3:
		_draw_shelf(c, i)
	_draw_basket(c)
	_draw_info(c)
	# baking tray
	var tr := _tray_rect()
	rrect(c, tr, 20, Color(0.62, 0.64, 0.68), Color(0.38, 0.40, 0.45), 4)
	rrect(c, Rect2(tr.position + Vector2(12, 10), Vector2(tr.size.x - 24, tr.size.y - 20)),
		16, Color(0.78, 0.79, 0.82))
	var tray_pill := Rect2(tr.position + Vector2(14, 8), Vector2(380, 38))
	rrect(c, tray_pill, 19, Color(0.30, 0.20, 0.26, 0.94),
		Color(1, 1, 1, 0.55), 2)
	dtext(c, "BAKING TRAY  •  %d LEFT" % tray.size(), tray_pill.get_center(), 26,
		Color.WHITE)
	for item in tray:
		if item == drag_item:
			continue
		var p := _tray_center(item)
		if item == selected:
			c.draw_arc(p, 52.0, 0, TAU, 40, Color(0.30, 0.20, 0.26, 0.95), 5.0, true)
			c.draw_arc(p, 52.0, 0, TAU, 40, Color(1, 0.85, 0.35, 0.95), 3.0, true)
		_draw_pastry(c, int(item["type"]), bool(item["old"]), p, 0.82)
	if not drag_item.is_empty() and tray.has(drag_item):
		_draw_pastry(c, int(drag_item["type"]), bool(drag_item["old"]),
			drag_pos + Vector2(0, -34), 0.95)
	# message / hint line under the tray
	var line := msg if msg_t > 0.0 else \
		("Combo x%d — keep going!" % combo if combo >= 3 \
		else "Day-old goes to the basket")
	var pill_w := 560.0
	rrect(c, Rect2(w / 2.0 - pill_w / 2.0, 1162, pill_w, 52), 26,
		Color(0, 0, 0, 0.42))
	var mfs: int = 26
	var mfont: Font = font_bold if msg_t > 0.0 else font_reg
	while mfs > 20 and mfont.get_string_size(line,
			HORIZONTAL_ALIGNMENT_LEFT, -1, mfs).x > 530.0:
		mfs -= 1
	dtext(c, line, Vector2(w / 2.0, 1188), mfs,
		Color(1.0, 0.72, 0.62) if msg_t > 0.0 else Color.WHITE, msg_t > 0.0)
	c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

func selftest_step(_i: int) -> void:
	bot_t += 1
	if bot_t % 14 != 0 or tray.is_empty():
		return
	# Competent baker: finish a started shelf first, else start the type
	# whose whole batch fits an empty shelf; day-old goes to the basket.
	# Paced at one placement per 14 steps so the screenshot sequence shows
	# a half-stocked shop (and a pause screen), not a win screen.
	var pick: Dictionary = {}
	for item in tray:
		if bool(item["old"]):
			continue
		for shelf in shelves:
			if int(shelf["type"]) == int(item["type"]):
				pick = item
				break
		if not pick.is_empty():
			break
	if pick.is_empty():
		for item in tray:
			if not bool(item["old"]):
				pick = item
				break
	if pick.is_empty():
		pick = tray[0]
	var p := _tray_center(pick)
	press(_scene_off() + (p))
	release(_scene_off() + (p))
	if bool(pick["old"]):
		press(_scene_off() + (_basket_rect().get_center()))
		return
	var t := int(pick["type"])
	for i in 3:
		if int(shelves[i]["type"]) == t:
			press(_scene_off() + (_shelf_rect(i).get_center()))
			return
	for i in 3:
		if int(shelves[i]["type"]) < 0 \
				and int(shelves[i]["cap"]) == int(type_total[t]):
			press(_scene_off() + (_shelf_rect(i).get_center()))
			return

# Menu motif (extracted verbatim from core draw_menu_art, "bakeryshelf" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	# shopfront awning, three stocked shelves, opening clock
	# and the discount basket of day-old pastries
	for bss_k in 8:
		var bss_ax: float = -168.0 + float(bss_k) * 42.0
		var bss_acol := Color(0.85, 0.32, 0.38) if bss_k % 2 == 0 \
			else Color(0.97, 0.93, 0.86)
		c.draw_polygon(PackedVector2Array([
			center + Vector2(bss_ax, -132),
			center + Vector2(bss_ax + 42, -132),
			center + Vector2(bss_ax + 37, -104),
			center + Vector2(bss_ax + 5, -104)]),
			PackedColorArray([bss_acol]))
		c.draw_circle(center + Vector2(bss_ax + 21, -104), 11.0, bss_acol)
	# opening clock
	var bss_clock: Vector2 = center + Vector2(138, -64)
	c.draw_circle(bss_clock, 27.0, Color(0.97, 0.94, 0.88))
	c.draw_arc(bss_clock, 27.0, 0, TAU, 36, Color(0.42, 0.27, 0.16), 5.0, true)
	var bss_hand: float = -PI / 2.0 + fmod(time_alive * 0.6, TAU)
	c.draw_line(bss_clock, bss_clock + Vector2(cos(bss_hand),
		sin(bss_hand)) * 19.0, Color(0.30, 0.20, 0.26), 4.5, true)
	c.draw_line(bss_clock, bss_clock + Vector2(11, 8),
		Color(0.30, 0.20, 0.26), 4.5, true)
	c.draw_circle(bss_clock, 4.5, accent2())
	# three shelves: croissants, muffins, berry tarts
	for bss_row in 3:
		var bss_sy: float = -58.0 + float(bss_row) * 58.0
		rrect(c, Rect2(center + Vector2(-168, bss_sy - 30),
			Vector2(300, 52)), 14, Color(0.98, 0.90, 0.80, 0.16),
			Color(1, 1, 1, 0.25), 2)
		rrect(c, Rect2(center + Vector2(-168, bss_sy + 14),
			Vector2(300, 12)), 6, Color(0.55, 0.36, 0.20),
			Color(0.38, 0.24, 0.12), 2)
		for bss_k in 4:
			var bss_px: float = -128.0 + float(bss_k) * 72.0
			var bss_p: Vector2 = center + Vector2(bss_px, bss_sy - 2)
			if bss_row == 0:
				for bss_s in 5:
					var bss_f: float = float(bss_s - 2)
					c.draw_circle(bss_p + Vector2(bss_f * 10.0,
						absf(bss_f) * 4.0 - 2.0),
						13.0 - absf(bss_f) * 2.6, Color(0.93, 0.60, 0.24))
					c.draw_circle(bss_p + Vector2(bss_f * 10.0 - 3,
						absf(bss_f) * 4.0 - 6.0),
						6.5 - absf(bss_f) * 1.2, Color(1.0, 0.78, 0.42))
			elif bss_row == 1:
				c.draw_polygon(PackedVector2Array([
					bss_p + Vector2(-17, 2), bss_p + Vector2(17, 2),
					bss_p + Vector2(12, 16), bss_p + Vector2(-12, 16)]),
					PackedColorArray([accent2().darkened(0.08)]))
				c.draw_circle(bss_p + Vector2(-10, -3), 11.0,
					Color(0.98, 0.72, 0.42))
				c.draw_circle(bss_p + Vector2(10, -3), 11.0,
					Color(0.98, 0.72, 0.42))
				c.draw_circle(bss_p + Vector2(0, -10), 13.0,
					Color(1.0, 0.80, 0.50))
				c.draw_circle(bss_p + Vector2(-5, -14), 4.0,
					Color(0.42, 0.24, 0.62))
				c.draw_circle(bss_p + Vector2(7, -8), 4.0,
					Color(0.42, 0.24, 0.62))
			else:
				c.draw_circle(bss_p + Vector2(0, 4), 21.0,
					Color(0.88, 0.64, 0.34))
				c.draw_circle(bss_p + Vector2(0, 2), 16.0,
					Color(0.72, 0.22, 0.42))
				for bss_b in 4:
					var bss_ba: float = float(bss_b) * TAU / 4.0 + 0.6
					c.draw_circle(bss_p + Vector2(cos(bss_ba),
						sin(bss_ba) * 0.7) * 9.0 + Vector2(0, 2), 5.0,
						Color(0.95, 0.30, 0.38))
				c.draw_circle(bss_p + Vector2(0, 0), 4.5,
					Color(0.30, 0.75, 0.42))
		var bss_pill := Rect2(center + Vector2(-162, bss_sy - 26),
			Vector2(64, 20))
		rrect(c, bss_pill, 10, [accent(), accent2(),
			Color(0.55, 0.36, 0.85)][bss_row].darkened(0.15),
			Color(1, 1, 1, 0.6), 2)
	# discount basket with a dull day-old pastry and its OLD tag
	var bss_basket: Vector2 = center + Vector2(52, 108)
	c.draw_circle(bss_basket + Vector2(-34, -16), 17.0,
		Color(0.62, 0.55, 0.48))
	c.draw_circle(bss_basket + Vector2(2, -22), 19.0,
		Color(0.68, 0.60, 0.52))
	c.draw_circle(bss_basket + Vector2(38, -14), 16.0,
		Color(0.58, 0.52, 0.46))
	c.draw_polygon(PackedVector2Array([
		bss_basket + Vector2(-78, -8), bss_basket + Vector2(78, -8),
		bss_basket + Vector2(58, 40), bss_basket + Vector2(-58, 40)]),
		PackedColorArray([Color(0.72, 0.50, 0.28)]))
	for bss_k in 5:
		var bss_wx: float = -52.0 + float(bss_k) * 26.0
		c.draw_line(bss_basket + Vector2(bss_wx, -2),
			bss_basket + Vector2(bss_wx * 0.8, 34),
			Color(0.52, 0.35, 0.18, 0.85), 5.0, true)
	rrect(c, Rect2(bss_basket + Vector2(-84, -16), Vector2(168, 16)),
		8, Color(0.82, 0.60, 0.34), Color(0.48, 0.32, 0.16), 3)
	var bss_tag := Rect2(bss_basket + Vector2(12, -52), Vector2(60, 28))
	rrect(c, bss_tag, 8, Color(0.38, 0.36, 0.38),
		Color(1, 1, 1, 0.8), 2)
	dtext(c, "OLD", bss_tag.get_center(), 21, Color.WHITE)
	# fresh sparkles over the shelves
	for bss_k in 5:
		var bss_sp: Vector2 = center + Vector2(
			-140.0 + float(bss_k) * 62.0,
			-84.0 + float(bss_k % 2) * 116.0)
		var bss_tw: float = 0.5 + 0.5 * sin(time_alive * 4.0
			+ float(bss_k) * 1.9)
		c.draw_line(bss_sp + Vector2(-8, 0), bss_sp + Vector2(8, 0),
			Color(1, 0.95, 0.70, bss_tw), 3.5, true)
		c.draw_line(bss_sp + Vector2(0, -8), bss_sp + Vector2(0, 8),
			Color(1, 0.95, 0.70, bss_tw), 3.5, true)
