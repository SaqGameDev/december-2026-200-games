# Sizzling Skillet Timing — diner cooking against the clock. Every item in
# the skillet has its own perfect-flip window, shown by colour, bubbles and
# a doneness meter. Tap to flip, tap again to serve the matching order.
# Too early is undercooked, too late is burnt. Perfect timing builds combos.
extends "res://scripts/core.gd"

const T_PANCAKE := 0
const T_EGG := 1
const T_BACON := 2
const T_SAUSAGE := 3
const T_BURGER := 4

var items: Array = []        # {slot, type, side, cook_t, cook_dur, flip_q, seed, pop}
var orders: Array = []       # {type, patience, max_pat, face, pop}
var slot_timers: Array = []  # refill countdown per empty slot, -1 = occupied
var steam: Array = []        # {p, v, t, life, r, dark}
var time_left: float = 65.0
var target_score: int = 1000
var combo: int = 0
var served: int = 0
var perfects: int = 0
var burnt: int = 0
var steam_t: float = 0.0
var msg: String = ""
var msg_t: float = 0.0
var spatula_pos := Vector2(-200, -200)
var spatula_t: float = 0.0

func game_config() -> Dictionary:
	return {
		"title": "Sizzling Skillet Timing",
		"subtitle": "Flip it perfect. Serve it hot.",
		"howto": "Tap food when its meter needle is\nin the green to flip it. Tap again in\nthe green to serve it.\n\nEarly is undercooked, late is\nburnt. Serve what the order cards\nask for before patience runs out:\ntips for fast serves, -25 if a\ncustomer leaves.\n\nPerfect timing builds your combo.\nReach the goal before the shift\nends!",
		"hint": "Tap food in the green to flip, tap again to serve",
		"motif": "skillet",
		"has_levels": true,
		"bg_top": Color(0.37, 0.12, 0.09), "bg_bot": Color(0.55, 0.23, 0.12),
		"accent": Color(1.0, 0.78, 0.34), "accent2": Color(1.0, 0.48, 0.35),
		"panel": Color(0.30, 0.10, 0.08, 0.94),
	}

func _type_name(t: int) -> String:
	return ["Pancake", "Fried Egg", "Bacon", "Sausage", "Burger"][t]

func _type_cook(t: int) -> float:
	return [3.2, 2.6, 3.8, 3.5, 4.5][t]

func _type_base(t: int) -> int:
	return [70, 60, 80, 85, 100][t]

func _unlocked() -> int:
	return mini(3 + level - 1, 5)

func _slot_count() -> int:
	return mini(3 + level - 1, 5)

func _skillet_center() -> Vector2:
	return Vector2(W() * 0.5, 706.0)

func _slot_pos(slot: int) -> Vector2:
	var c := _skillet_center()
	var n := _slot_count()
	if n <= 3:
		return c + [Vector2(-152, -96), Vector2(152, -96), Vector2(0, 128)][slot]
	if n == 4:
		return c + [Vector2(-152, -112), Vector2(152, -112),
			Vector2(-152, 118), Vector2(152, 118)][slot]
	return c + [Vector2(-168, -118), Vector2(168, -118), Vector2(0, 6),
		Vector2(-168, 132), Vector2(168, 132)][slot]

func _cook_dur(t: int, side: int) -> float:
	var speed := maxf(0.72, 1.0 - float(level - 1) * 0.05)
	var d := _type_cook(t) * speed
	if side == 1:
		d *= 0.85
	return d

func reset_game() -> void:
	items.clear()
	orders.clear()
	steam.clear()
	time_left = 65.0
	target_score = 850 + mini(level, 10) * 150  # cap 2350: fixed 65s, 5 slots cap throughput; 4600 at L25 needed ~42 perfect serves (Pass 10)
	combo = 0
	served = 0
	perfects = 0
	burnt = 0
	msg = ""
	msg_t = 0.0
	slot_timers.clear()
	for i in _slot_count():
		slot_timers.append(-1.0)
	# the shift starts mid-rush: three items already sizzling, staggered
	var start_types: Array[int] = [T_PANCAKE, T_EGG, T_BACON]
	var start_frac: Array[float] = [0.58, 0.30, 0.08]
	for i in mini(3, _slot_count()):
		_add_item(i, start_types[i], start_frac[i])
	for i in 3:
		_add_order(start_types[i], 1.0 - float(i) * 0.14)
	# any extra slots fill in shortly
	for i in _slot_count():
		if float(slot_timers[i]) < 0.0 and _item_at_slot(i).is_empty():
			slot_timers[i] = 0.6 + float(i) * 0.4

func _item_at_slot(slot: int) -> Dictionary:
	for it in items:
		if int(it["slot"]) == slot:
			return it
	return {}

func _add_item(slot: int, t: int, start_frac: float = 0.0) -> void:
	var dur := _cook_dur(t, 0)
	items.append({"slot": slot, "type": t, "side": 0, "cook_t": dur * start_frac,
		"cook_dur": dur, "flip_q": 0, "seed": rng.randf() * TAU, "pop": 0.0})
	slot_timers[slot] = -1.0

func _add_order(force_type: int = -1, pat_frac: float = 1.0) -> void:
	var t := force_type
	if t < 0:
		t = rng.randi_range(0, _unlocked() - 1)
	var max_pat := maxf(15.0, 27.0 - float(level) * 1.4)
	orders.append({"type": t, "patience": max_pat * pat_frac, "max_pat": max_pat,
		"face": rng.randi_range(0, 5), "pop": 1.0})

func _next_ingredient() -> int:
	# prefer whatever a waiting customer wants that is not already cooking
	for o in orders:
		var t := int(o["type"])
		var cooking := false
		for it in items:
			if int(it["type"]) == t:
				cooking = true
		if not cooking:
			return t
	return rng.randi_range(0, _unlocked() - 1)

func _doneness(it: Dictionary) -> float:
	return float(it["cook_t"]) / float(it["cook_dur"])

# quality: 1 under, 2 good, 3 perfect, 4 over
func _quality(d: float) -> int:
	if d < 0.82:
		return 1
	if d < 0.92:
		return 2
	if d <= 1.08:
		return 3
	if d <= 1.18:
		return 2
	return 4

func _quality_factor(q: int) -> float:
	return [0.0, 0.45, 0.80, 1.15, 0.55][q]

func _quality_word(q: int) -> String:
	return ["", "Undercooked!", "Good", "PERFECT!", "Overdone!"][q]

func press(pos: Vector2) -> void:
	var best: Dictionary = {}
	var best_d := 118.0
	for it in items:
		var d := pos.distance_to(_slot_pos(int(it["slot"])))
		if d < best_d:
			best_d = d
			best = it
	if best.is_empty():
		return
	spatula_pos = _slot_pos(int(best["slot"]))
	spatula_t = 0.45
	if int(best["side"]) == 0:
		_flip(best)
	else:
		_serve(best)

func _flip(it: Dictionary) -> void:
	var q := _quality(_doneness(it))
	it["flip_q"] = q
	it["side"] = 1
	it["cook_t"] = 0.0
	it["cook_dur"] = _cook_dur(int(it["type"]), 1)
	it["pop"] = 1.0
	var p := _slot_pos(int(it["slot"]))
	burst(p, Color(1.0, 0.85, 0.45), 14, 200.0)
	if q == 3:
		combo += 1
		perfects += 1
		msg = "✦ PERFECT FLIP! Combo x%d" % combo
		sfx("pop", 1.3)
		sfx("collect", 1.1)
		burst(p, accent(), 16, 260.0)
	elif q == 2:
		msg = "Good flip — now watch side two!"
		sfx("pop", 1.05)
	else:
		combo = 0
		msg = "%s flip…" % _quality_word(q)
		sfx("fail", 1.2)
	msg_t = 1.4
	buzz(25)

func _serve(it: Dictionary) -> void:
	var t := int(it["type"])
	var q2 := _quality(_doneness(it))
	var q1 := int(it["flip_q"])
	var p := _slot_pos(int(it["slot"]))
	items.erase(it)
	slot_timers[int(it["slot"])] = 0.9
	served += 1
	if q2 == 3:
		combo += 1
		perfects += 1
	elif q2 == 1 or q2 == 4:
		combo = 0
	var factor := (_quality_factor(q1) + _quality_factor(q2)) * 0.5
	var pts := int(round(float(_type_base(t)) * factor))
	# find the most impatient matching customer
	var order_i := -1
	var lowest := 1e9
	for i in orders.size():
		if int(orders[i]["type"]) == t and float(orders[i]["patience"]) < lowest:
			lowest = float(orders[i]["patience"])
			order_i = i
	var tip := 0
	if order_i >= 0:
		var frac := clampf(float(orders[order_i]["patience"]) / float(orders[order_i]["max_pat"]), 0.0, 1.0)
		tip = int(round(30.0 * frac * factor))
		orders.remove_at(order_i)
		_add_order()
	var bonus := mini(combo, 8) * 5 if q2 == 3 else 0
	var total := pts + tip + bonus
	add_score(total, p + Vector2(0, -96), Color(1.0, 0.88, 0.42))
	burst(p, Color(1, 1, 1, 0.9), 12, 170.0)
	if q2 == 3 and q1 == 3:
		msg = "★ PERFECT %s! +%d" % [_type_name(t), total]
		burst(p, accent(), 24, 300.0)
		sfx("success", 1.1)
	elif order_i < 0:
		msg = "Served %s — no order waiting. +%d" % [_type_name(t), total]
		sfx("collect", 0.95)
	else:
		msg = "%s served! +%d%s" % [_type_name(t), total, " (tip +%d)" % tip if tip > 0 else ""]
		sfx("collect", 1.05)
	if q2 == 1 or q2 == 4:
		msg = "%s %s +%d" % [_quality_word(q2), _type_name(t), total]
		sfx("fail", 1.15)
	msg_t = 1.6
	buzz(30)
	if score >= target_score:
		game_over(true, "Shift complete! %d served, %d perfect timings, combo x%d." % [served, perfects, combo])

func _burn(it: Dictionary) -> void:
	var p := _slot_pos(int(it["slot"]))
	items.erase(it)
	slot_timers[int(it["slot"])] = 1.2
	burnt += 1
	combo = 0
	msg = "♨ Burnt %s! Watch the meter!" % _type_name(int(it["type"]))
	msg_t = 1.6
	for i in 16:
		steam.append({"p": p + Vector2(rng.randf_range(-40, 40), rng.randf_range(-20, 20)),
			"v": Vector2(rng.randf_range(-16, 16), rng.randf_range(-95, -55)),
			"t": 0.0, "life": rng.randf_range(0.8, 1.5), "r": rng.randf_range(13, 24), "dark": true})
	sfx("fail", 0.8)
	do_shake(5.0)
	buzz(55)

func tick_game(delta: float) -> void:
	msg_t = maxf(0.0, msg_t - delta)
	spatula_t = maxf(0.0, spatula_t - delta)
	time_left -= delta
	if time_left <= 0.0:
		time_left = 0.0
		if score >= target_score:
			game_over(true, "Shift complete! %d served, %d perfect timings." % [served, perfects])
		else:
			game_over(false, "Shift over: %d points, target was %d. Served %d, burnt %d." % [score, target_score, served, burnt])
		return
	# customers lose patience
	var oi := orders.size() - 1
	while oi >= 0:
		orders[oi]["patience"] = float(orders[oi]["patience"]) - delta
		orders[oi]["pop"] = maxf(0.0, float(orders[oi]["pop"]) - delta * 2.2)
		if float(orders[oi]["patience"]) <= 0.0:
			var t := int(orders[oi]["type"])
			orders.remove_at(oi)
			combo = 0
			add_score(-25, Vector2(W() * 0.5, 300.0), Color(1.0, 0.55, 0.5))
			if score < 0:
				score = 0
			msg = "✗ A customer left without their %s! -25" % _type_name(t)
			msg_t = 1.7
			sfx("fail", 0.9)
			_add_order()
		oi -= 1
	# food cooks; burnt food leaves the pan on its own (no soft-locks)
	var ii := items.size() - 1
	while ii >= 0:
		var it: Dictionary = items[ii]
		it["cook_t"] = float(it["cook_t"]) + delta
		it["pop"] = maxf(0.0, float(it["pop"]) - delta * 2.4)
		if _doneness(it) > 1.32:
			_burn(it)
		ii -= 1
	# refill empty slots with fresh ingredients
	for s in slot_timers.size():
		if float(slot_timers[s]) > 0.0:
			slot_timers[s] = float(slot_timers[s]) - delta
			if float(slot_timers[s]) <= 0.0:
				_add_item(s, _next_ingredient())
	# steam and sizzle wisps
	steam_t -= delta
	if steam_t <= 0.0 and not items.is_empty():
		steam_t = 0.09
		var it2: Dictionary = items[rng.randi_range(0, items.size() - 1)]
		var d := _doneness(it2)
		if d > 0.25:
			var p := _slot_pos(int(it2["slot"]))
			steam.append({"p": p + Vector2(rng.randf_range(-46, 46), rng.randf_range(-34, 10)),
				"v": Vector2(rng.randf_range(-12, 12), rng.randf_range(-78, -48)),
				"t": 0.0, "life": rng.randf_range(0.7, 1.2),
				"r": rng.randf_range(9, 17), "dark": d > 1.15})
	var si := steam.size() - 1
	while si >= 0:
		var st: Dictionary = steam[si]
		st["t"] = float(st["t"]) + delta
		st["p"] = (st["p"] as Vector2) + (st["v"] as Vector2) * delta \
			+ Vector2(sin(time_alive * 3.0 + float(si)) * 14.0 * delta, 0)
		if float(st["t"]) >= float(st["life"]):
			steam.remove_at(si)
		si -= 1

func hud_text() -> String:
	return "L%d  %ds  Goal %d" % [level, int(ceil(time_left)), target_score]

# ---------------------------------------------------------------- drawing
func _cook_col(raw: Color, golden: Color, d: float) -> Color:
	if d < 1.0:
		return raw.lerp(golden, clampf(d, 0.0, 1.0))
	return golden.lerp(Color(0.16, 0.10, 0.07), clampf((d - 1.0) / 0.32, 0.0, 1.0))


func _ellipse_pts(center: Vector2, rx: float, ry: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in 33:
		var a := float(i) / 32.0 * TAU
		pts.append(center + Vector2(cos(a) * rx, sin(a) * ry))
	return pts

func _draw_food(c: Control, p: Vector2, r: float, t: int, d: float, seed: float, squash: float) -> void:
	var sy := 1.0 - squash * 0.35
	match t:
		T_PANCAKE:
			var colr := _cook_col(Color(0.96, 0.88, 0.68), Color(0.92, 0.66, 0.34), d)
			for k in 3:
				var yy := p.y + (1.0 - float(k)) * r * 0.30 * sy
				var rr := r * (1.02 - float(k) * 0.10)
				c.draw_polygon(_ellipse_pts(Vector2(p.x, yy + r * 0.09), rr, rr * 0.44),
					PackedColorArray([colr.darkened(0.24)]))
				c.draw_polygon(_ellipse_pts(Vector2(p.x, yy), rr, rr * 0.44),
					PackedColorArray([colr]))
				c.draw_polyline(_ellipse_pts(Vector2(p.x, yy), rr * 0.80, rr * 0.34),
					Color(1, 1, 1, 0.30), 3.5, true)
			# melting butter + syrup drip
			var melt := clampf(d, 0.0, 1.0)
			rrect(c, Rect2(p.x - r * 0.20, p.y - r * 0.86 * sy, r * 0.40, r * (0.32 - melt * 0.13)),
				6, Color(1.0, 0.88, 0.42), Color(0.85, 0.65, 0.20), 2)
			c.draw_circle(p + Vector2(r * 0.34, -r * 0.52 * sy), r * 0.13 * (0.5 + melt),
				Color(0.62, 0.34, 0.14, 0.85))
		T_EGG:
			var white := _cook_col(Color(0.98, 0.96, 0.90), Color(0.97, 0.90, 0.74), d)
			var blob := PackedVector2Array()
			for i in 21:
				var a := float(i) / 20.0 * TAU
				var rr := r * (0.92 + 0.16 * sin(a * 3.0 + seed))
				blob.append(p + Vector2(cos(a) * rr, sin(a) * rr * 0.82 * sy))
			c.draw_polygon(blob, PackedColorArray([white]))
			c.draw_polyline(blob, white.darkened(0.14), 4.0, true)
			var yolk := _cook_col(Color(1.0, 0.72, 0.22), Color(0.98, 0.62, 0.16), d)
			c.draw_circle(p + Vector2(r * 0.08, -r * 0.04), r * 0.42, yolk)
			c.draw_circle(p + Vector2(-r * 0.06, -r * 0.18), r * 0.13, Color(1, 1, 1, 0.65))
		T_BACON:
			for k in 3:
				var base_y := p.y + (float(k) - 1.0) * r * 0.52 * sy
				var lean := _cook_col(Color(0.88, 0.42, 0.40), Color(0.72, 0.26, 0.20), d)
				var fat := _cook_col(Color(0.98, 0.85, 0.78), Color(0.95, 0.74, 0.58), d)
				var strip := PackedVector2Array()
				var strip2 := PackedVector2Array()
				for i in 17:
					var fx := -1.0 + float(i) / 16.0 * 2.0
					var wave := sin(fx * 4.2 + seed + float(k)) * r * 0.10
					strip.append(Vector2(p.x + fx * r * 1.05, base_y + wave - r * 0.17))
					strip2.append(Vector2(p.x + fx * r * 1.05, base_y + wave + r * 0.17))
				strip2.reverse()
				c.draw_polygon(strip + strip2, PackedColorArray([lean]))
				for i in 16:
					var fx2 := -0.94 + float(i) / 16.0 * 1.88
					var wave2 := sin(fx2 * 4.2 + seed + float(k)) * r * 0.10
					c.draw_circle(Vector2(p.x + fx2 * r * 1.05, base_y + wave2), r * 0.085, fat)
		T_SAUSAGE:
			var colr2 := _cook_col(Color(0.82, 0.48, 0.40), Color(0.62, 0.30, 0.18), d)
			for k in 2:
				var yy2 := p.y + (float(k) - 0.5) * r * 0.62 * sy
				var tilt := (float(k) - 0.5) * 0.16
				var a1 := p + Vector2(-r * 0.85, yy2 - p.y).rotated(tilt)
				var a2 := p + Vector2(r * 0.85, yy2 - p.y).rotated(tilt)
				c.draw_line(a1, a2, colr2.darkened(0.20), r * 0.52, true)
				c.draw_line(a1, a2, colr2, r * 0.42, true)
				c.draw_line(a1 + Vector2(0, -r * 0.10), a2 + Vector2(0, -r * 0.10),
					Color(1, 1, 1, 0.30), r * 0.10, true)
				for g in 4:
					var gp := a1.lerp(a2, 0.22 + float(g) * 0.19)
					c.draw_line(gp + Vector2(-r * 0.07, -r * 0.16), gp + Vector2(r * 0.07, r * 0.16),
						colr2.darkened(0.35), 4.0, true)
		T_BURGER:
			var bun := _cook_col(Color(0.94, 0.74, 0.46), Color(0.85, 0.56, 0.28), d)
			var patty := _cook_col(Color(0.62, 0.38, 0.28), Color(0.42, 0.24, 0.15), d)
			c.draw_circle(p + Vector2(0, r * 0.34 * sy), r * 0.92, bun.darkened(0.12))
			c.draw_circle(p + Vector2(0, r * 0.16 * sy), r * 0.98, patty)
			# cheese corners + lettuce frill
			c.draw_polygon(PackedVector2Array([p + Vector2(-r * 0.95, r * 0.02),
				p + Vector2(r * 0.95, r * 0.02), p + Vector2(r * 0.55, r * 0.42),
				p + Vector2(0, r * 0.16), p + Vector2(-r * 0.55, r * 0.42)]),
				PackedColorArray([Color(1.0, 0.76, 0.28)]))
			for i in 7:
				var lx := p.x - r * 0.84 + float(i) * r * 0.28
				c.draw_circle(Vector2(lx, p.y - r * 0.10 * sy), r * 0.17, Color(0.45, 0.80, 0.38))
			c.draw_circle(p + Vector2(0, -r * 0.30 * sy), r * 0.90, bun)
			c.draw_arc(p + Vector2(0, -r * 0.30 * sy), r * 0.72, PI * 1.08, PI * 1.92, 24,
				Color(1, 1, 1, 0.35), 5.0, true)
			for i in 6:
				var sx := p.x + sin(seed + float(i) * 2.4) * r * 0.55
				var sy2 := p.y - r * (0.52 + fmod(float(i) * 0.37, 0.4)) * sy
				c.draw_circle(Vector2(sx, sy2), r * 0.055, Color(0.99, 0.92, 0.72))
	# sizzle bubbles appear as the perfect moment approaches
	if d > 0.45 and r > 50.0:
		var count := int(clampf((d - 0.40) * 16.0, 0.0, 13.0))
		for i in count:
			var a := seed + float(i) * 2.399
			var dist := r * (0.25 + 0.65 * fmod(float(i) * 0.618, 1.0))
			var bp := p + Vector2(cos(a) * dist, sin(a) * dist * 0.75 * sy)
			var br := 3.5 + 3.0 * (0.5 + 0.5 * sin(time_alive * 11.0 + float(i) * 1.7))
			c.draw_circle(bp, br, Color(1.0, 0.92, 0.70, 0.75))
			c.draw_arc(bp, br, 0, TAU, 12, Color(0.55, 0.32, 0.14, 0.55), 2.0, true)

func _draw_customer(c: Control, p: Vector2, face: int, patience_frac: float) -> void:
	var skins: Array[Color] = [Color(0.98, 0.80, 0.64), Color(0.85, 0.62, 0.45),
		Color(0.62, 0.42, 0.30), Color(0.98, 0.72, 0.58), Color(0.75, 0.52, 0.36), Color(0.90, 0.68, 0.50)]
	var hairs: Array[Color] = [Color(0.25, 0.16, 0.10), Color(0.85, 0.65, 0.30),
		Color(0.12, 0.12, 0.14), Color(0.70, 0.30, 0.18), Color(0.45, 0.45, 0.48), Color(0.35, 0.20, 0.42)]
	c.draw_circle(p, 30.0, skins[face % 6])
	c.draw_arc(p + Vector2(0, -4), 30.0, PI * 1.02, PI * 1.98, 22, hairs[face % 6], 15.0, true)
	c.draw_circle(p + Vector2(-11, 0), 3.6, Color(0.12, 0.10, 0.10))
	c.draw_circle(p + Vector2(11, 0), 3.6, Color(0.12, 0.10, 0.10))
	if patience_frac > 0.35:
		c.draw_arc(p + Vector2(0, 7), 11.0, 0.25, PI - 0.25, 14, Color(0.45, 0.22, 0.16), 3.5, true)
	else:
		c.draw_arc(p + Vector2(0, 20), 10.0, PI + 0.4, TAU - 0.4, 14, Color(0.45, 0.22, 0.16), 3.5, true)
		c.draw_line(p + Vector2(-17, -11), p + Vector2(-5, -6), Color(0.12, 0.10, 0.10), 3.5, true)
		c.draw_line(p + Vector2(17, -11), p + Vector2(5, -6), Color(0.12, 0.10, 0.10), 3.5, true)

func draw_game(c: Control) -> void:
	var w := W()
	var h := H()
	# diner wall tiles + checkered awning under the HUD
	for row in 3:
		for col_i in 9:
			var shade := 0.05 if (row + col_i) % 2 == 0 else 0.0
			c.draw_rect(Rect2(float(col_i) * 80.0, 104.0 + float(row) * 62.0, 78, 60),
				Color(1, 1, 1, 0.05 + shade))
	for i in 12:
		c.draw_rect(Rect2(float(i) * 60.0, 100, 60, 26),
			accent2() if i % 2 == 0 else Color(0.98, 0.94, 0.88))
	# order cards
	for i in orders.size():
		var o: Dictionary = orders[i]
		var card_w := 216.0
		var x := 18.0 + float(i) * (card_w + 16.0)
		var pop := float(o["pop"])
		var y := 140.0 - pop * 10.0
		var frac := clampf(float(o["patience"]) / float(o["max_pat"]), 0.0, 1.0)
		rrect(c, Rect2(x, y, card_w, 148), 20, Color(0.99, 0.95, 0.87),
			accent2() if frac < 0.30 else Color(0.75, 0.55, 0.38), 4 if frac < 0.30 else 2)
		_draw_customer(c, Vector2(x + 44, y + 48), int(o["face"]), frac)
		_draw_food(c, Vector2(x + 140, y + 50), 40.0, int(o["type"]), 0.95, 1.3, 0.0)
		dtext(c, _type_name(int(o["type"])), Vector2(x + card_w * 0.5, y + 106), 27,
			Color(0.36, 0.18, 0.10))
		rrect(c, Rect2(x + 16, y + 124, card_w - 32, 14), 7, Color(0.85, 0.78, 0.68))
		var pcol := Color(0.35, 0.85, 0.42) if frac > 0.5 else (Color(1.0, 0.78, 0.30) if frac > 0.28 else Color(0.95, 0.35, 0.30))
		rrect(c, Rect2(x + 16, y + 124, (card_w - 32) * frac, 14), 7, pcol)
	# shift timer bar
	rrect(c, Rect2(24, 306, w - 48, 20), 10, Color(0, 0, 0, 0.40))
	var tfrac := clampf(time_left / 65.0, 0.0, 1.0)
	rrect(c, Rect2(27, 309, (w - 54) * tfrac, 14), 7,
		Color(0.95, 0.40, 0.32) if time_left < 12.0 else accent())
	if combo >= 2:
		dtext(c, "♨ COMBO x%d" % combo, Vector2(w * 0.5, 356), 34, accent())
	else:
		dtext(c, "Served %d   •   Perfect %d" % [served, perfects], Vector2(w * 0.5, 356),
			28, Color(1, 1, 1, 0.85))
	# stove top + burners
	rrect(c, Rect2(14, 386, w - 28, 716), 36, Color(0.16, 0.13, 0.14), Color(1, 1, 1, 0.14), 2)
	var sc := _skillet_center()
	for k in 3:
		c.draw_arc(sc, 316.0 - float(k) * 26.0, 0, TAU, 56,
			Color(1.0, 0.45, 0.22, 0.20 + 0.10 * sin(time_alive * 4.0 + float(k))), 9.0, true)
	# skillet handle
	rrect(c, Rect2(sc.x - 42, sc.y + 268, 84, 196), 38, Color(0.10, 0.09, 0.10),
		Color(1, 1, 1, 0.20), 2)
	c.draw_circle(Vector2(sc.x, sc.y + 424), 17.0, Color(0.35, 0.16, 0.10))
	c.draw_arc(Vector2(sc.x, sc.y + 424), 17.0, 0, TAU, 24, Color(1, 1, 1, 0.35), 3.0, true)
	# pan body: rim, inner surface, oil sheen
	c.draw_circle(sc + Vector2(0, 10), 304.0, Color(0.05, 0.04, 0.05))
	c.draw_circle(sc, 304.0, Color(0.23, 0.21, 0.23))
	c.draw_arc(sc, 296.0, PI * 1.05, PI * 1.75, 40, Color(1, 1, 1, 0.35), 7.0, true)
	c.draw_circle(sc, 272.0, Color(0.15, 0.13, 0.14))
	c.draw_circle(sc + Vector2(-70, -60), 190.0, Color(1.0, 0.80, 0.45, 0.055))
	for i in 18:
		var a := float(i) * 2.399
		var dist := 60.0 + fmod(float(i) * 83.0, 195.0)
		var op := sc + Vector2(cos(a) * dist, sin(a) * dist)
		c.draw_circle(op, 5.0 + fmod(float(i) * 7.0, 8.0), Color(1.0, 0.82, 0.45, 0.10))
	# empty slots show a faint plate ghost
	for s in _slot_count():
		if _item_at_slot(s).is_empty():
			var p := _slot_pos(s)
			c.draw_arc(p, 66.0, 0, TAU, 36, Color(1, 1, 1, 0.16), 4.0, true)
			dtext(c, "…", p, 40, Color(1, 1, 1, 0.35))
	# food items + meters
	for it in items:
		var p := _slot_pos(int(it["slot"]))
		var d := _doneness(it)
		var pop2 := float(it["pop"])
		var lift := sin(pop2 * PI) * 34.0
		# sizzle ring under the food
		c.draw_circle(p + Vector2(0, 8), 84.0, Color(0, 0, 0, 0.35))
		var glow := clampf(d, 0.0, 1.2)
		c.draw_arc(p, 88.0, 0, TAU, 40, Color(1.0, 0.62, 0.28, 0.16 + glow * 0.22), 6.0, true)
		_draw_food(c, p + Vector2(0, -lift), 76.0, int(it["type"]), d,
			float(it["seed"]), pop2)
		# side pips
		for k in 2:
			var filled := k <= int(it["side"])
			c.draw_circle(p + Vector2(-14.0 + float(k) * 28.0, -104.0), 8.0,
				accent() if filled else Color(1, 1, 1, 0.30))
		# doneness meter with the green perfect window
		var mw := 150.0
		var mx := p.x - mw * 0.5
		var my := p.y + 96.0
		rrect(c, Rect2(mx - 5, my - 5, mw + 10, 28), 12, Color(0, 0, 0, 0.55))
		var zones: Array = [[0.0, 0.82, Color(0.62, 0.58, 0.52)], [0.82, 0.92, Color(1.0, 0.82, 0.35)],
			[0.92, 1.08, Color(0.30, 0.92, 0.45)], [1.08, 1.18, Color(1.0, 0.82, 0.35)],
			[1.18, 1.32, Color(0.95, 0.32, 0.28)]]
		for z in zones:
			var zx := mx + float(z[0]) / 1.32 * mw
			var zw := (float(z[1]) - float(z[0])) / 1.32 * mw
			rrect(c, Rect2(zx, my, zw, 18), 5, z[2])
		var nx := mx + clampf(d, 0.0, 1.32) / 1.32 * mw
		c.draw_polygon(PackedVector2Array([Vector2(nx - 10, my - 13), Vector2(nx + 10, my - 13),
			Vector2(nx, my - 1)]), PackedColorArray([Color.WHITE]))
		c.draw_line(Vector2(nx, my), Vector2(nx, my + 18), Color.WHITE, 4.5, true)
		var q := _quality(d)
		if q == 3:
			var pulse := 1.0 + 0.10 * sin(time_alive * 9.0)
			dtext(c, "FLIP!" if int(it["side"]) == 0 else "SERVE!",
				p + Vector2(0, -132.0 * pulse), 36, Color(0.55, 1.0, 0.62))
		elif d > 1.18:
			dtext(c, "HOT!", p + Vector2(0, -130), 36, Color.WHITE)
	# steam wisps over everything in the pan
	for st in steam:
		var frac2 := float(st["t"]) / float(st["life"])
		var colr := Color(0.25, 0.22, 0.22) if bool(st["dark"]) else Color(1, 1, 1)
		colr.a = (1.0 - frac2) * (0.55 if bool(st["dark"]) else 0.38)
		c.draw_circle(st["p"], float(st["r"]) * (0.7 + frac2 * 0.8), colr)
	# spatula swipe feedback
	if spatula_t > 0.0:
		var st_frac := spatula_t / 0.45
		var sp := spatula_pos + Vector2(120.0 * (1.0 - st_frac), -60.0 - 40.0 * st_frac)
		c.draw_line(sp + Vector2(58, -58), sp + Vector2(6, -6), Color(0.55, 0.34, 0.18), 13.0, true)
		rrect(c, Rect2(sp.x - 52, sp.y - 16, 104, 34), 10, Color(0.78, 0.80, 0.84),
			Color(0.45, 0.47, 0.52), 3)
	# counter + message
	c.draw_rect(Rect2(0, h - 118, w, 118), Color(0.42, 0.24, 0.14))
	for i in 6:
		c.draw_line(Vector2(0, h - 100 + float(i) * 18.0), Vector2(w, h - 100 + float(i) * 18.0),
			Color(0, 0, 0, 0.16), 3.0, true)
	if msg_t > 0.0 and msg != "":
		rrect(c, Rect2(36, h - 104, w - 72, 72), 22, Color(0.16, 0.06, 0.04, 0.82))
		dtext(c, msg, Vector2(w * 0.5, h - 68), 31, Color.WHITE)
	else:
		dtext(c, "Tap in the green: flip, then serve!", Vector2(w * 0.5, h - 68),
			29, Color(1, 1, 1, 0.75))

func draw_menu_art(c: Control) -> void:
	var center := Vector2(W() * 0.5, H() * 0.365 + sin(time_alive * 2.2) * 7.0)
	c.draw_circle(center, 118.0, Color(accent(), 0.16))
	c.draw_circle(center, 92.0, Color(accent2(), 0.20))
	c.draw_arc(center, 118.0, 0, TAU, 48, Color(1, 1, 1, 0.35), 3.0, true)
	rrect(c, Rect2(center.x - 20, center.y + 58, 40, 86), 18, Color(0.12, 0.10, 0.11),
		Color(1, 1, 1, 0.3), 2)
	c.draw_circle(center + Vector2(0, 6), 86.0, Color(0.23, 0.21, 0.23))
	c.draw_arc(center + Vector2(0, 6), 80.0, PI * 1.05, PI * 1.75, 36, Color(1, 1, 1, 0.4), 6.0, true)
	c.draw_circle(center + Vector2(0, 6), 70.0, Color(0.15, 0.13, 0.14))
	_draw_food(c, center + Vector2(-26, -6), 42.0, T_PANCAKE, 0.95, 1.3, 0.0)
	_draw_food(c, center + Vector2(38, 22), 34.0, T_EGG, 0.95, 2.1, 0.0)
	for i in 4:
		var sx := center.x - 44.0 + float(i) * 30.0
		var sy := center.y - 74.0 - fmod(time_alive * 26.0 + float(i) * 19.0, 34.0)
		c.draw_circle(Vector2(sx + sin(time_alive * 3.0 + float(i)) * 5.0, sy),
			8.0 + float(i % 2) * 3.0, Color(1, 1, 1, 0.40))

func selftest_step(_i: int) -> void:
	# tap anything sitting in its perfect window; salvage anything overdone
	# before it burns. One tap per step, like a fast human thumb.
	var salvage: Dictionary = {}
	for it in items:
		var d := _doneness(it)
		if d >= 0.94 and d <= 1.06:
			press(_slot_pos(int(it["slot"])))
			return
		if d > 1.14:
			salvage = it
	if not salvage.is_empty():
		press(_slot_pos(int(salvage["slot"])))
