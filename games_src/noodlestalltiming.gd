# Noodle Stall Timing — boil to the firmness on the ticket, and keep the
# broth pots stirred in rotation. Three baskets cook in the steamer; each
# customer wants SOFT, FIRM or EXTRA noodles in a named broth. A broth
# left unstirred goes flat, then scorches — serving from a scorched pot
# gets the bowl sent back.
extends "res://scripts/core.gd"

const COL_X := [140.0, 360.0, 580.0]
const FIRM_NAMES := ["SOFT", "FIRM", "EXTRA"]
const FIRM_LO := [0.45, 0.70, 0.95]
const FIRM_HI := [0.65, 0.90, 1.12]
const MUSHY := 1.22
const BROTH_NAMES := ["CLEAR", "SPICY", "MISO"]
const SCORCH := 12.0

var baskets: Array = []   # {cook (-1 empty), seed, warned}
var pots: Array = []      # {fresh, seed, stir_t}
var orders: Array = []    # {firm, broth, pat, max_pat, face, pop}
var stir_busy: float = 0.0
var served: int = 0
var target_served: int = 8
var strikes: int = 0
var combo: int = 0
var time_left: float = 105.0
var steam: Array = []
var steam_t: float = 0.0
var msg: String = ""
var msg_t: float = 0.0
var ended: bool = false

func game_config() -> Dictionary:
	return {
		"title": "Noodle Stall\nTiming",
		"subtitle": "Exact firmness. Broth in rotation.",
		"howto": "Customers order noodles boiled to an exact firmness — SOFT, FIRM or EXTRA — in a named broth: CLEAR, SPICY or MISO.\n\nTAP an empty basket to drop noodles in. They cook along the firmness meter under the basket; TAP the basket again while the needle sits in the window a ticket asks for. Dead centre earns the biggest tip. Leave them too long and they turn to mush — tap to throw them out.\n\nThe three broth pots lose freshness every second. TAP a pot to stir it, working round all three in rotation. Serve from a scorched pot and the bowl comes straight back with a strike.\n\nCustomers who wait too long walk away — that is a strike too. Serve the target before closing time. Three strikes end the night.",
		"hint": "Boil exact, stir broth in turn",
		"motif": "noodlestall",
		"has_levels": true,
		"bg_top": Color(0.16, 0.07, 0.10), "bg_bot": Color(0.35, 0.14, 0.08),
		"accent": Color(1.0, 0.78, 0.30), "accent2": Color(0.35, 0.85, 0.75),
		"panel": Color(0.18, 0.08, 0.08, 0.94),
	}

func hud_text() -> String:
	return "Served %d/%d %ds" % [served, target_served,
		maxi(0, int(ceil(time_left)))]

func _basket_rect(i: int) -> Rect2:
	return Rect2(COL_X[i] - 100.0, 258.0, 200.0, 362.0)

func _pot_rect(i: int) -> Rect2:
	return Rect2(COL_X[i] - 100.0, 700.0, 200.0, 228.0)

func _order_rect(i: int) -> Rect2:
	return Rect2(24.0 + float(i) * 228.0, 118.0, 216.0, 132.0)

func _cook_rate() -> float:
	return 0.088 + minf(float(level - 1) * 0.005, 0.025)

func _fresh_decay() -> float:
	return 6.2 + minf(float(level - 1) * 0.45, 2.2)

func _make_order(firm: int, broth: int) -> Dictionary:
	var pat := 32.0 - minf(float(level - 1) * 1.5, 7.0)
	return {"firm": firm, "broth": broth, "pat": pat, "max_pat": pat,
		"face": rng.randi_range(0, 3), "pop": 0.0}

func _refill_order() -> void:
	orders.append(_make_order(rng.randi_range(0, 2), rng.randi_range(0, 2)))

func reset_game() -> void:
	baskets.clear()
	var starts := [0.52, 0.16, -1.0]
	for i in 3:
		baskets.append({"cook": starts[i], "seed": rng.randf() * TAU,
			"warned": false})
	pots.clear()
	var fresh := [82.0, 56.0, 34.0]
	for i in 3:
		pots.append({"fresh": fresh[i], "seed": rng.randf() * TAU,
			"stir_t": 0.0})
	orders.clear()
	orders.append(_make_order(0, 0))
	orders.append(_make_order(1, 1))
	orders.append(_make_order(2, 2))
	stir_busy = 0.0
	served = 0
	target_served = 9 + mini(level, 3)
	strikes = 0
	combo = 0
	time_left = 105.0
	steam.clear()
	msg = ""
	msg_t = 0.0
	ended = false

func _set_msg(text: String) -> void:
	msg = text
	msg_t = 2.4

func _firm_of(cook: float) -> int:
	for f in 3:
		var lo: float = FIRM_LO[f]
		var hi: float = FIRM_HI[f]
		if cook >= lo and cook <= hi:
			return f
	return -1

func press(pos: Vector2) -> void:
	pos -= _scene_off()  # Patch Pass 3 viewport
	if ended:
		return
	for i in 3:
		if _pot_rect(i).has_point(pos):
			_stir(i)
			return
	for i in 3:
		if _basket_rect(i).has_point(pos):
			_tap_basket(i)
			return

func _stir(i: int) -> void:
	if stir_busy > 0.0:
		return
	stir_busy = 0.45
	var pot: Dictionary = pots[i]
	pot["fresh"] = minf(100.0, float(pot["fresh"]) + 58.0)
	pot["stir_t"] = 0.45
	sfx("bounce", 0.85 + float(i) * 0.16)
	burst(Vector2(COL_X[i], 740.0), Color(1, 1, 1, 0.9), 10, 150.0)

func _tap_basket(i: int) -> void:
	var b: Dictionary = baskets[i]
	var cook := float(b["cook"])
	if cook < 0.0:
		b["cook"] = 0.0
		b["warned"] = false
		sfx("pop", 0.95)
		burst(Vector2(COL_X[i], 330.0), Color(1, 1, 1, 0.9), 12, 170.0)
		return
	if cook > MUSHY:
		b["cook"] = -1.0
		combo = 0
		sfx("fail", 0.9)
		_set_msg("Mushy noodles thrown out")
		return
	var firm := _firm_of(cook)
	if firm < 0:
		sfx("tap", 0.7)
		if cook < float(FIRM_LO[0]):
			_set_msg("Still raw — let them boil")
		else:
			_set_msg("Between firmness windows!")
		return
	var oi := -1
	for k in orders.size():
		if int(orders[k]["firm"]) == firm:
			oi = k
			break
	if oi < 0:
		sfx("tap", 0.7)
		_set_msg("No ticket wants " + FIRM_NAMES[firm])
		return
	_serve(i, oi, firm, cook)

func _serve(bi: int, oi: int, firm: int, cook: float) -> void:
	var order: Dictionary = orders[oi]
	var broth := int(order["broth"])
	var fresh := float(pots[broth]["fresh"])
	baskets[bi]["cook"] = -1.0
	orders.remove_at(oi)
	_refill_order()
	var pop := Vector2(COL_X[bi], 306.0)
	if fresh < SCORCH:
		strikes += 1
		combo = 0
		sfx("fail", 0.75)
		buzz(80)
		do_shake(8.0)
		popup(pop, "SCORCHED!", Color(1.0, 0.5, 0.42))
		_set_msg("Scorched broth — bowl sent back!")
		_check_strikes()
		return
	var lo: float = FIRM_LO[firm]
	var hi: float = FIRM_HI[firm]
	var centre := (lo + hi) / 2.0
	var exact := 1.0 - clampf(absf(cook - centre) / ((hi - lo) / 2.0),
		0.0, 1.0)
	combo += 1
	var pts := 80 + int(exact * 60.0) + int(fresh * 0.4) \
		+ int(float(order["pat"]) * 0.8) + mini(combo - 1, 5) * 10
	served += 1
	add_score(pts, pop, accent())
	if exact > 0.82:
		popup(pop + Vector2(0, 68), "PERFECT!", accent2())
	elif fresh > 70.0:
		popup(pop + Vector2(0, 68), "Fresh broth!", accent2())
	sfx("collect", 0.95 + exact * 0.3)
	buzz(40)
	burst(Vector2(COL_X[bi], 380.0), accent(), 22, 260.0)
	if served >= target_served:
		ended = true
		add_score(int(time_left) * 2)
		game_over(true, "Every bowl spot on — stall legend!")
	else:
		_set_msg("Served %d of %d" % [served, target_served])

func _check_strikes() -> void:
	if strikes >= 3 and not ended:
		ended = true
		game_over(false, "Three strikes — shutters down")

func tick_game(delta: float) -> void:
	if ended:
		return
	if msg_t > 0.0:
		msg_t -= delta
	if stir_busy > 0.0:
		stir_busy -= delta
	time_left -= delta
	for i in 3:
		var b: Dictionary = baskets[i]
		var cook := float(b["cook"])
		if cook >= 0.0:
			cook += delta * _cook_rate()
			b["cook"] = cook
			if cook > MUSHY and not bool(b["warned"]):
				b["warned"] = true
				sfx("fail", 1.15)
				_set_msg("Basket %d went mushy!" % (i + 1))
		var pot: Dictionary = pots[i]
		pot["fresh"] = maxf(0.0, float(pot["fresh"]) - delta * _fresh_decay())
		if float(pot["stir_t"]) > 0.0:
			pot["stir_t"] = float(pot["stir_t"]) - delta
	var oi := orders.size() - 1
	while oi >= 0:
		var o: Dictionary = orders[oi]
		o["pat"] = float(o["pat"]) - delta
		o["pop"] = minf(1.0, float(o["pop"]) + delta * 3.5)
		if float(o["pat"]) <= 0.0:
			orders.remove_at(oi)
			_refill_order()
			strikes += 1
			combo = 0
			sfx("fail", 0.85)
			buzz(70)
			_set_msg("A customer walked away!")
			_check_strikes()
			if ended:
				return
		oi -= 1
	# steam wisps from baskets and pots
	steam_t -= delta
	if steam_t <= 0.0:
		steam_t = 0.09
		var col := rng.randi_range(0, 2)
		var from_basket := rng.randf() < 0.55
		steam.append({
			"p": Vector2(COL_X[col] + rng.randf_range(-52.0, 52.0),
				318.0 if from_basket else 738.0),
			"v": Vector2(rng.randf_range(-14.0, 14.0),
				rng.randf_range(-95.0, -60.0)),
			"t": 0.0, "life": rng.randf_range(0.8, 1.5),
			"r": rng.randf_range(9.0, 18.0)})
	var si := steam.size() - 1
	while si >= 0:
		var s: Dictionary = steam[si]
		s["t"] = float(s["t"]) + delta
		s["p"] = (s["p"] as Vector2) + (s["v"] as Vector2) * delta
		if float(s["t"]) >= float(s["life"]):
			steam.remove_at(si)
		si -= 1
	if time_left <= 0.0 and not ended:
		ended = true
		game_over(false, "Closing time — %d of %d served"
			% [served, target_served])

# ------------------------------------------------------------------ drawing
func _broth_col(i: int) -> Color:
	return [Color(0.92, 0.78, 0.45), Color(0.88, 0.32, 0.20),
		Color(0.78, 0.55, 0.32)][i]

func _face(c: Control, centre: Vector2, kind: int, happy: float) -> void:
	var skins := [Color(0.96, 0.78, 0.60), Color(0.82, 0.60, 0.42),
		Color(0.62, 0.42, 0.28), Color(0.98, 0.84, 0.68)]
	c.draw_circle(centre, 30.0, skins[kind % 4])
	c.draw_arc(centre + Vector2(0, -6), 30.0, PI * 1.05, PI * 1.95, 20,
		Color(0.16, 0.12, 0.10), 13.0, true)
	c.draw_circle(centre + Vector2(-11, -2), 3.6, Color(0.12, 0.10, 0.10))
	c.draw_circle(centre + Vector2(11, -2), 3.6, Color(0.12, 0.10, 0.10))
	if happy > 0.35:
		c.draw_arc(centre + Vector2(0, 4), 13.0, PI * 0.15, PI * 0.85, 16,
			Color(0.35, 0.16, 0.12), 4.0, true)
	else:
		c.draw_line(centre + Vector2(-10, 14), centre + Vector2(10, 14),
			Color(0.35, 0.16, 0.12), 4.0, true)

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
	if ox() > 0.0 or oy() > 0.0:
		# stretch trough band + floor to the screen edges
		c.draw_rect(Rect2(0, 300 + oy(), W(), 212), Color(0.30, 0.32, 0.38))
		c.draw_rect(Rect2(0, 1086 + oy(), W(), H() - 1086 - oy()),
			Color(0.22, 0.12, 0.07))
	c.draw_set_transform(scene_off(), 0.0, Vector2.ONE)
	var w := 720.0  # fixed scene width, Patch Pass 3
	var h := 1280.0  # fixed scene height, Patch Pass 3
	# night market backdrop: lanterns and stall posts
	for i in 6:
		var lx := 60.0 + float(i) * 122.0
		var sway := sin(time_alive * 1.6 + float(i) * 1.3) * 5.0
		c.draw_line(Vector2(lx, 238), Vector2(lx + sway, 254),
			Color(0.10, 0.06, 0.05), 4.0, true)
		_ellipse_col(c, Vector2(lx + sway, 272), 19.0, 21.0,
			Color(0.92, 0.30, 0.22) if i % 2 == 0 else accent())
		c.draw_circle(Vector2(lx + sway, 272), 8.0,
			Color(1.0, 0.88, 0.55, 0.85))
	c.draw_rect(Rect2(0, 1086, w, h - 1086), Color(0.22, 0.12, 0.07))
	for i in 5:
		c.draw_line(Vector2(float(i) * 180.0, 1086),
			Vector2(float(i) * 180.0, h), Color(0.15, 0.08, 0.05), 4.0, true)
	# order tickets
	for i in orders.size():
		var o: Dictionary = orders[i]
		var rect := _order_rect(i)
		var pop := float(o["pop"])
		rect = rect.grow(-(1.0 - pop) * 14.0)
		rrect(c, rect, 22, Color(0.97, 0.93, 0.84),
			accent() if i == 0 else Color(0.45, 0.30, 0.20), 3)
		_face(c, rect.position + Vector2(48, 52), int(o["face"]),
			float(o["pat"]) / float(o["max_pat"]))
		var firm := int(o["firm"])
		var broth := int(o["broth"])
		dtext(c, FIRM_NAMES[firm], rect.position + Vector2(140, 40), 31,
			Color(0.30, 0.14, 0.08))
		c.draw_circle(rect.position + Vector2(102, 78), 13.0,
			_broth_col(broth))
		c.draw_arc(rect.position + Vector2(102, 78), 13.0, 0, TAU, 20,
			Color(0.35, 0.20, 0.12), 3.0, true)
		dtext(c, BROTH_NAMES[broth], rect.position + Vector2(156, 78), 24,
			Color(0.30, 0.14, 0.08))
		var frac := clampf(float(o["pat"]) / float(o["max_pat"]), 0.0, 1.0)
		rrect(c, Rect2(rect.position + Vector2(16, 106),
			Vector2(rect.size.x - 32, 14)), 7, Color(0, 0, 0, 0.16))
		rrect(c, Rect2(rect.position + Vector2(16, 106),
			Vector2((rect.size.x - 32) * frac, 14)), 7,
			accent2() if frac > 0.3 else Color(0.92, 0.34, 0.28))
	# steamer trough behind the baskets
	rrect(c, Rect2(18, 300, w - 36, 212), 30, Color(0.30, 0.32, 0.38),
		Color(0.55, 0.58, 0.66), 3)
	rrect(c, Rect2(34, 316, w - 68, 180), 24, Color(0.55, 0.72, 0.78))
	for i in 26:
		var bx := 52.0 + fmod(float(i) * 83.7, w - 104.0)
		var by := 336.0 + fmod(float(i) * 47.3 + time_alive * 30.0, 140.0)
		c.draw_arc(Vector2(bx, by), 7.0 + fmod(float(i) * 3.1, 7.0), 0,
			TAU, 14, Color(1, 1, 1, 0.5), 2.5, true)
	for i in 3:
		_draw_basket(c, i)
	# steam over everything cooking
	for s in steam:
		var t := float(s["t"]) / float(s["life"])
		c.draw_circle(s["p"], float(s["r"]) * (0.7 + t * 0.8),
			Color(1, 1, 1, 0.20 * (1.0 - t)))
	# msg pill between meters and pots
	if msg_t > 0.0 and msg != "":
		var mw := minf(640.0, 70.0 + float(msg.length()) * 14.5)
		rrect(c, Rect2(w / 2.0 - mw / 2.0, 646, mw, 46), 22,
			Color(0, 0, 0, 0.52))
		dtext(c, msg, Vector2(w / 2.0, 669), 26, Color.WHITE)
	# broth pots
	for i in 3:
		_draw_pot(c, i)
	# counter: bowls, chopsticks, served + strikes pill
	for i in 3:
		var bp := Vector2(COL_X[i], 1006.0)
		c.draw_polygon(PackedVector2Array([bp + Vector2(-62, 0),
			bp + Vector2(62, 0), bp + Vector2(38, 44), bp + Vector2(-38, 44)]),
			PackedColorArray([Color(0.92, 0.90, 0.86)]))
		_ellipse_col(c, bp, 62.0, 15.0, _broth_col(i))
		for k in 4:
			var nx := bp.x - 36.0 + float(k) * 24.0
			c.draw_arc(Vector2(nx, bp.y - 2), 11.0, PI, TAU, 12,
				Color(0.98, 0.86, 0.55), 5.0, true)
		c.draw_line(bp + Vector2(18, -34), bp + Vector2(66, 6),
			Color(0.45, 0.30, 0.16), 6.0, true)
		c.draw_line(bp + Vector2(34, -38), bp + Vector2(76, 2),
			Color(0.45, 0.30, 0.16), 6.0, true)
	rrect(c, Rect2(w / 2.0 - 230, 1062, 460, 48), 22, Color(0, 0, 0, 0.48))
	var strike_txt := ""
	for i in 3:
		strike_txt += "X " if i < strikes else "- "
	dtext(c, "Served %d/%d    Strikes %s" % [served, target_served,
		strike_txt], Vector2(w / 2.0, 1086), 26, Color.WHITE)
	c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

func _ellipse_col(c: Control, centre: Vector2, rx: float, ry: float,
		col: Color) -> void:
	var pts := PackedVector2Array()
	for i in 36:
		var a := float(i) / 36.0 * TAU
		pts.append(centre + Vector2(cos(a) * rx, sin(a) * ry))
	c.draw_polygon(pts, PackedColorArray([col]))

func _draw_basket(c: Control, i: int) -> void:
	var cx: float = COL_X[i]
	var b: Dictionary = baskets[i]
	var cook := float(b["cook"])
	var seed := float(b["seed"])
	# handle
	c.draw_line(Vector2(cx, 292), Vector2(cx, 258), Color(0.35, 0.22, 0.12),
		10.0, true)
	c.draw_arc(Vector2(cx, 262), 17.0, 0, TAU, 20, Color(0.35, 0.22, 0.12),
		7.0, true)
	# wire basket
	var top := Rect2(cx - 82, 306, 164, 150)
	rrect(c, top, 26, Color(0.78, 0.80, 0.84, 0.92),
		Color(0.42, 0.44, 0.50), 4)
	for k in 5:
		var lx := cx - 64.0 + float(k) * 32.0
		c.draw_line(Vector2(lx, 314), Vector2(lx, 448),
			Color(0.50, 0.52, 0.58, 0.8), 3.5, true)
	for k in 4:
		var ly := 336.0 + float(k) * 34.0
		c.draw_line(Vector2(cx - 76, ly), Vector2(cx + 76, ly),
			Color(0.50, 0.52, 0.58, 0.8), 3.5, true)
	if cook >= 0.0:
		# noodle mass: pale and springy, then soft and slumped, then grey
		var ncol := Color(0.98, 0.88, 0.58)
		if cook > MUSHY:
			ncol = Color(0.62, 0.60, 0.55)
		elif cook > 0.9:
			ncol = Color(0.96, 0.78, 0.42)
		var bob := sin(time_alive * 5.0 + seed) * 4.0
		_ellipse_col(c, Vector2(cx, 356 + bob), 68.0, 40.0, ncol)
		for k in 6:
			var nx := cx - 50.0 + float(k) * 20.0
			var lift := 26.0 + sin(time_alive * 4.0 + seed
				+ float(k) * 1.4) * 9.0
			c.draw_arc(Vector2(nx, 348 + bob), lift * 0.55, PI, TAU, 14,
				ncol.darkened(0.12), 6.0, true)
		if cook > MUSHY:
			rrect(c, Rect2(cx - 74, 398, 148, 42), 20,
				Color(0, 0, 0, 0.55))
			dtext(c, "MUSHY!", Vector2(cx, 419), 26, Color(1.0, 0.55, 0.45))
	else:
		rrect(c, Rect2(cx - 100, 362, 200, 46), 22, Color(0, 0, 0, 0.45))
		dtext(c, "TAP: DROP IN", Vector2(cx, 385), 25, Color.WHITE)
	# firmness meter with the three windows
	var meter := Rect2(cx - 96, 528, 192, 34)
	rrect(c, meter, 16, Color(0, 0, 0, 0.5))
	var win_cols := [Color(0.45, 0.85, 0.55), Color(1.0, 0.78, 0.30),
		Color(0.95, 0.45, 0.30)]
	for f in 3:
		var lo: float = FIRM_LO[f]
		var hi: float = FIRM_HI[f]
		var x0 := meter.position.x + 8.0 + (lo / 1.3) * (meter.size.x - 16.0)
		var x1 := meter.position.x + 8.0 + (hi / 1.3) * (meter.size.x - 16.0)
		var wanted := false
		for o in orders:
			if int(o["firm"]) == f:
				wanted = true
		var wcol: Color = win_cols[f]
		if not wanted:
			wcol.a = 0.35
		rrect(c, Rect2(x0, meter.position.y + 6, x1 - x0, 22), 9, wcol)
	if cook >= 0.0:
		var nx2 := meter.position.x + 8.0 \
			+ clampf(cook / 1.3, 0.0, 1.0) * (meter.size.x - 16.0)
		c.draw_line(Vector2(nx2, meter.position.y - 8),
			Vector2(nx2, meter.position.y + 42), Color.WHITE, 6.0, true)
		c.draw_circle(Vector2(nx2, meter.position.y - 12), 9.0, Color.WHITE)
	var firm := _firm_of(cook) if cook >= 0.0 else -1
	rrect(c, Rect2(cx - 98, 574, 196, 44), 20, Color(0, 0, 0, 0.48))
	if cook < 0.0:
		dtext(c, "EMPTY", Vector2(cx, 596), 26, Color(1, 1, 1, 0.92))
	elif cook > MUSHY:
		dtext(c, "THROW OUT", Vector2(cx, 596), 26, Color(1.0, 0.55, 0.45))
	elif firm >= 0:
		dtext(c, FIRM_NAMES[firm] + " — SERVE!", Vector2(cx, 596), 24,
			accent())
	else:
		dtext(c, "BOILING...", Vector2(cx, 596), 26, Color.WHITE)

func _draw_pot(c: Control, i: int) -> void:
	var cx: float = COL_X[i]
	var pot: Dictionary = pots[i]
	var fresh := float(pot["fresh"])
	var seed := float(pot["seed"])
	# burner flame
	for k in 5:
		var fx := cx - 56.0 + float(k) * 28.0
		var fh := 22.0 + sin(time_alive * 11.0 + seed + float(k) * 1.7) * 8.0
		c.draw_polygon(PackedVector2Array([Vector2(fx - 11, 928),
			Vector2(fx + 11, 928), Vector2(fx, 928 - fh)]),
			PackedColorArray([Color(0.98, 0.55, 0.20)]))
	# pot body and broth surface
	c.draw_polygon(PackedVector2Array([Vector2(cx - 88, 742),
		Vector2(cx + 88, 742), Vector2(cx + 70, 916), Vector2(cx - 70, 916)]),
		PackedColorArray([Color(0.24, 0.24, 0.30)]))
	c.draw_rect(Rect2(cx - 88, 742, 176, 18), Color(0.42, 0.42, 0.50))
	var bcol := _broth_col(i)
	if fresh < SCORCH:
		bcol = Color(0.16, 0.12, 0.10)
	elif fresh < 32.0:
		bcol = bcol.darkened(0.35)
	_ellipse_col(c, Vector2(cx, 742), 84.0, 24.0, bcol)
	for k in 4:
		var ang := time_alive * (1.4 if float(pot["stir_t"]) > 0.0 else 0.35) \
			+ seed + float(k) * TAU / 4.0
		var bp := Vector2(cx + cos(ang) * 46.0, 742.0 + sin(ang) * 13.0)
		c.draw_circle(bp, 8.0, bcol.lightened(0.25))
	# ladle: rests on the rim, swirls while stirring
	var stir_t := float(pot["stir_t"])
	var ladle_top := Vector2(cx + 74, 668)
	var ladle_cup := Vector2(cx + 40, 738)
	if stir_t > 0.0:
		var ang2 := (0.45 - stir_t) / 0.45 * TAU * 1.5 + seed
		ladle_cup = Vector2(cx + cos(ang2) * 44.0, 742.0 + sin(ang2) * 12.0)
		ladle_top = ladle_cup + Vector2(38, -72)
	c.draw_line(ladle_cup, ladle_top, Color(0.55, 0.38, 0.20), 9.0, true)
	c.draw_circle(ladle_cup, 16.0, Color(0.62, 0.64, 0.70))
	c.draw_circle(ladle_cup, 10.0, bcol)
	# name + freshness bar
	rrect(c, Rect2(cx - 82, 792, 164, 44), 20, Color(0, 0, 0, 0.5))
	dtext(c, BROTH_NAMES[i], Vector2(cx, 814), 26, Color.WHITE)
	rrect(c, Rect2(cx - 82, 846, 164, 26), 13, Color(1, 1, 1, 0.22))
	var fcol := accent2()
	if fresh < SCORCH:
		fcol = Color(0.92, 0.30, 0.24)
	elif fresh < 32.0:
		fcol = accent()
	rrect(c, Rect2(cx - 82, 846, 164.0 * clampf(fresh / 100.0, 0.0, 1.0),
		26), 13, fcol)
	if fresh < 32.0 and sin(time_alive * 6.0) > -0.2:
		rrect(c, Rect2(cx - 94, 884, 188, 42), 20, Color(0, 0, 0, 0.55))
		dtext(c, "STIR!" if fresh >= SCORCH else "SCORCHED!",
			Vector2(cx, 905), 26,
			accent() if fresh >= SCORCH else Color(1.0, 0.5, 0.42))

func selftest_step(_i: int) -> void:
	# 1) serve any basket sitting in a wanted window with decent broth
	for bi in 3:
		var cook := float(baskets[bi]["cook"])
		if cook < 0.0 or cook > MUSHY:
			continue
		var firm := _firm_of(cook)
		if firm < 0:
			continue
		for o in orders:
			if int(o["firm"]) == firm:
				var fresh := float(pots[int(o["broth"])]["fresh"])
				var hi: float = FIRM_HI[firm]
				if fresh >= 30.0 or (fresh >= SCORCH
						and cook > hi - 0.035):
					press(_scene_off() + (Vector2(COL_X[bi], 380.0)))
					return
	# 2) stir the flattest pot, unless a serve is about to open and the
	#    ladle would still be busy when it does
	var worst := -1
	var worst_fresh := 48.0
	for pi in 3:
		var fr := float(pots[pi]["fresh"])
		if fr < worst_fresh:
			worst_fresh = fr
			worst = pi
	if worst >= 0 and stir_busy <= 0.0:
		var serve_soon := false
		for bi in 3:
			var cook2 := float(baskets[bi]["cook"])
			if cook2 < 0.0:
				continue
			for o in orders:
				var lo: float = FIRM_LO[int(o["firm"])]
				if cook2 < lo and lo - cook2 < _cook_rate() * 0.7:
					serve_soon = true
		if not serve_soon:
			press(_scene_off() + (Vector2(COL_X[worst], 820.0)))
			return
	# 3) drop noodles into an empty basket, clear mushy ones
	for bi in 3:
		var cook3 := float(baskets[bi]["cook"])
		if cook3 < 0.0 or cook3 > MUSHY:
			press(_scene_off() + (Vector2(COL_X[bi], 380.0)))
			return

# Menu motif (extracted verbatim from core draw_menu_art, "noodlestall" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	# lantern-lit stall: awning, a steaming bowl with
	# noodles lifted on chopsticks, broth pots either side
	var nst_panel := Rect2(center + Vector2(-196, -152),
		Vector2(392, 304))
	rrect(c, nst_panel, 30, Color(0.20, 0.09, 0.11))
	for nst_k in 5:
		var nst_lx: float = -152.0 + float(nst_k) * 76.0
		var nst_sway: float = sin(time_alive * 1.7 \
			+ float(nst_k) * 1.4) * 4.0
		c.draw_line(center + Vector2(nst_lx, -152),
			center + Vector2(nst_lx + nst_sway, -118),
			Color(0.10, 0.06, 0.05), 4.0, true)
		var nst_pts := PackedVector2Array()
		for nst_s in 24:
			var nst_a := float(nst_s) / 24.0 * TAU
			nst_pts.append(center + Vector2(
				nst_lx + nst_sway + cos(nst_a) * 25.0,
				-92.0 + sin(nst_a) * 30.0))
		c.draw_polygon(nst_pts, PackedColorArray([
			Color(0.92, 0.30, 0.22) if nst_k % 2 == 0
			else accent()]))
		c.draw_circle(center + Vector2(nst_lx + nst_sway, -92),
			11.0, Color(1.0, 0.88, 0.55))
	# scalloped awning under the lanterns
	for nst_k in 8:
		c.draw_circle(center + Vector2(
			-168.0 + float(nst_k) * 48.0, -48), 27.0,
			Color(0.72, 0.24, 0.20) if nst_k % 2 == 0
			else Color(0.94, 0.88, 0.76))
	rrect(c, Rect2(center + Vector2(-196, -78), Vector2(392, 32)),
		14, Color(0.78, 0.28, 0.22))
	# broth pots either side of the bowl
	for nst_side in 2:
		var nst_px: float = -148.0 if nst_side == 0 else 148.0
		var nst_broth: Color = Color(0.88, 0.32, 0.20) \
			if nst_side == 0 else Color(0.92, 0.78, 0.45)
		c.draw_polygon(PackedVector2Array([
			center + Vector2(nst_px - 42, 84),
			center + Vector2(nst_px + 42, 84),
			center + Vector2(nst_px + 34, 140),
			center + Vector2(nst_px - 34, 140)]),
			PackedColorArray([Color(0.24, 0.24, 0.30)]))
		var nst_surf := PackedVector2Array()
		for nst_s in 24:
			var nst_a2 := float(nst_s) / 24.0 * TAU
			nst_surf.append(center + Vector2(
				nst_px + cos(nst_a2) * 42.0,
				84.0 + sin(nst_a2) * 11.0))
		c.draw_polygon(nst_surf, PackedColorArray([nst_broth]))
		c.draw_line(center + Vector2(nst_px + 18, 80),
			center + Vector2(nst_px + 44, 34),
			Color(0.55, 0.38, 0.20), 8.0, true)
		c.draw_circle(center + Vector2(nst_px + 14, 82), 12.0,
			Color(0.62, 0.64, 0.70))
	# the big bowl
	var nst_bob: float = sin(time_alive * 2.0) * 4.0
	c.draw_polygon(PackedVector2Array([
		center + Vector2(-104, 52 + nst_bob),
		center + Vector2(104, 52 + nst_bob),
		center + Vector2(64, 138 + nst_bob),
		center + Vector2(-64, 138 + nst_bob)]),
		PackedColorArray([Color(0.94, 0.92, 0.88)]))
	c.draw_polygon(PackedVector2Array([
		center + Vector2(-104, 52 + nst_bob),
		center + Vector2(104, 52 + nst_bob),
		center + Vector2(96, 76 + nst_bob),
		center + Vector2(-96, 76 + nst_bob)]),
		PackedColorArray([Color(0.80, 0.26, 0.22)]))
	var nst_soup := PackedVector2Array()
	for nst_s in 32:
		var nst_a3 := float(nst_s) / 32.0 * TAU
		nst_soup.append(center + Vector2(cos(nst_a3) * 104.0,
			52.0 + nst_bob + sin(nst_a3) * 24.0))
	c.draw_polygon(nst_soup,
		PackedColorArray([Color(0.92, 0.70, 0.38)]))
	# noodle mound, egg halves and greens
	for nst_k in 6:
		var nst_nx: float = -62.0 + float(nst_k) * 25.0
		c.draw_arc(center + Vector2(nst_nx, 52 + nst_bob), 17.0,
			PI, TAU, 14, Color(0.98, 0.88, 0.55), 7.0, true)
	for nst_side in 2:
		var nst_ex: float = -66.0 if nst_side == 0 else 62.0
		c.draw_circle(center + Vector2(nst_ex, 44 + nst_bob),
			17.0, Color(0.98, 0.96, 0.90))
		c.draw_circle(center + Vector2(nst_ex, 44 + nst_bob),
			8.5, Color(1.0, 0.72, 0.25))
	for nst_k in 7:
		c.draw_circle(center + Vector2(
			-44.0 + float(nst_k) * 15.0,
			60.0 + nst_bob + fmod(float(nst_k) * 13.0, 12.0)),
			5.5, accent2().darkened(0.25))
	# noodles lifted on chopsticks, steam curls above
	var nst_lift: Vector2 = center + Vector2(34, -6 + nst_bob)
	for nst_k in 5:
		var nst_sx: float = 12.0 + float(nst_k) * 11.0
		var nst_prev := center + Vector2(nst_sx, 46 + nst_bob)
		for nst_s in range(1, 9):
			var nst_t := float(nst_s) / 8.0
			var nst_p := Vector2(
				center.x + lerpf(nst_sx, 34.0, nst_t) \
				+ sin(nst_t * 9.0 + float(nst_k)) * 5.0,
				center.y + lerpf(46.0 + nst_bob,
					-6.0 + nst_bob, nst_t))
			c.draw_line(nst_prev, nst_p,
				Color(0.98, 0.88, 0.55), 6.0, true)
			nst_prev = nst_p
	c.draw_line(nst_lift, center + Vector2(128, -72),
		Color(0.45, 0.30, 0.16), 9.0, true)
	c.draw_line(nst_lift + Vector2(14, 4),
		center + Vector2(142, -58), Color(0.45, 0.30, 0.16), 9.0, true)
	for nst_k in 3:
		var nst_steam_x: float = -58.0 + float(nst_k) * 52.0
		for nst_s in 7:
			var nst_t2 := float(nst_s) / 6.0
			var nst_alpha: float = 0.5 * (1.0 - nst_t2)
			c.draw_circle(center + Vector2(
				nst_steam_x + sin(time_alive * 2.6 + nst_t2 * 6.0
					+ float(nst_k) * 2.0) * 9.0,
				22.0 - nst_t2 * 44.0),
				7.0 + nst_t2 * 8.0,
				Color(1, 1, 1, nst_alpha))
	rrect(c, nst_panel, 30, Color(0, 0, 0, 0),
		Color(0.45, 0.20, 0.14), 8)
