# Bakery Memory Tray — memory pairs served against an order queue.
# Pastries hide face-down on the tray. The order ticket asks for one
# specific pastry pair at a time, with the next two orders queued
# behind it. Matching the pair on the ticket earns the base score
# plus a tip; the tip shrinks by 10 coins for every mismatched flip
# while that order waits. Matching any other pair still scores the
# base points and clears those cards, but earns no tip — and when
# its turn in the queue comes, that order is already gone, tip and
# all. So remembering a pair is not enough: serving in order pays.
extends "res://scripts/core.gd"

var cols: int = 4
var rows: int = 3
var cards: Array = []        # {kind, up, matched, flip, seed}
var first_pick: int = -1
var lock_timer: float = 0.0
var pending_pair: Array = []
var moves_left: int = 14
var moves_total: int = 14
var pairs_found: int = 0
var pairs_total: int = 6
var order_kinds: Array = []  # queue of kinds, in serving order
var order_idx: int = 0       # index into order_kinds of current order
var tip_now: int = 50
var tips_total: int = 0
var served_in_order: int = 0
var cell: float = 160.0
var origin := Vector2.ZERO
var lose_t: float = 0.0
var warned_moves: bool = false
var steam: Array = []        # {p, ph, r}
# bot memory: kinds seen face-up
var bot_seen: Array = []
var bot_order: Array = []
var bot_next_i: int = 6

var kind_names := ["Croissant", "Cupcake", "Donut", "Pretzel",
	"Baguette", "Berry Tart", "Eclair", "Muffin", "Cinnamon Roll",
	"Macaron", "Pie Slice", "Jam Bun", "Gingerbread", "Swiss Roll",
	"Scone"]

func game_config() -> Dictionary:
	return {
		"title": "Bakery Memory\nTray",
		"subtitle": "Serve the orders in turn.",
		"howto": "Tap two tray cards to flip them over. If the pastries match, the pair is served and stays face-up. If they do not match, they flip back — remember where they were.\n\nThe order ticket asks for one specific pastry pair at a time, with the next two orders queued behind it. Matching the pair on the ticket earns a tip on top of the base score, but the tip shrinks every time you flip a mismatched pair while that order waits.\n\nMatching a different pair still scores and clears those cards, but earns no tip — and when its turn in the queue arrives, that order is already gone. Clear the whole tray before your moves run out. Higher levels add more pastries to the tray.",
		"hint": "Match the pair on the ticket",
		"motif": "bakerymemory",
		"has_levels": true,
		"bg_top": Color(0.24, 0.13, 0.20), "bg_bot": Color(0.35, 0.18, 0.21),
		"accent": Color(1.0, 0.72, 0.30), "accent2": Color(1.0, 0.49, 0.61),
		"panel": Color(0.20, 0.11, 0.17, 0.94),
	}

func _layout() -> void:
	cell = minf(minf((W() - 48.0) / float(cols), 560.0 / float(rows)), 168.0)
	origin = Vector2((W() - cell * float(cols)) / 2.0, 228.0)

func _board_bottom() -> float:
	return origin.y + cell * float(rows)

func _popup_y() -> float:
	return _board_bottom() + 140.0

func _kind_matched(kind: int) -> bool:
	for card in cards:
		if int(card["kind"]) == kind and bool(card["matched"]):
			return true
	return false

# Current order kind, or -1 when the queue is exhausted. Orders for
# pairs already served early are skipped (their tip is lost).
func _current_order() -> int:
	while order_idx < order_kinds.size() \
			and _kind_matched(int(order_kinds[order_idx])):
		order_idx += 1
	if order_idx >= order_kinds.size():
		return -1
	return int(order_kinds[order_idx])

func _next_orders(count: int) -> Array:
	var out: Array = []
	var k: int = order_idx + 1
	while k < order_kinds.size() and out.size() < count:
		if not _kind_matched(int(order_kinds[k])):
			out.append(int(order_kinds[k]))
		k += 1
	return out

func reset_game() -> void:
	if level <= 1:
		cols = 4; rows = 3
	elif level <= 3:
		cols = 4; rows = 4
	elif level <= 6:
		cols = 5; rows = 4
	elif level <= 9:
		cols = 6; rows = 4
	else:
		cols = 6; rows = 5
	pairs_total = cols * rows / 2
	var kinds_avail: Array = []
	for k in kind_names.size():
		kinds_avail.append(k)
	kinds_avail.shuffle()
	var pair_kinds: Array = []
	var kinds: Array = []
	for pi in pairs_total:
		pair_kinds.append(int(kinds_avail[pi]))
		kinds.append(int(kinds_avail[pi]))
		kinds.append(int(kinds_avail[pi]))
	kinds.shuffle()
	cards.clear()
	for i in kinds.size():
		cards.append({"kind": int(kinds[i]), "up": false,
			"matched": false, "flip": 0.0,
			"seed": rng.randi_range(0, 40)})
	order_kinds = pair_kinds.duplicate()
	order_kinds.shuffle()
	order_idx = 0
	tip_now = 50
	tips_total = 0
	served_in_order = 0
	moves_total = pairs_total + 8 + int(pairs_total / 4)
	moves_left = moves_total
	pairs_found = 0
	first_pick = -1
	pending_pair.clear()
	lock_timer = 0.0
	lose_t = 0.0
	warned_moves = false
	steam.clear()
	for i in 16:
		steam.append({"p": Vector2(rng.randf() * W(),
			rng.randf_range(820.0, H() - 80.0)),
			"ph": rng.randf() * TAU, "r": rng.randf_range(3.0, 6.0)})
	bot_seen.clear()
	bot_order.clear()
	for i in cards.size():
		bot_seen.append(-1)
		bot_order.append(i)
	bot_order.shuffle()
	bot_next_i = 6
	_layout()

func _card_rect(i: int) -> Rect2:
	var x: int = i % cols
	var y: int = int(i / cols)
	return Rect2(origin + Vector2(float(x) * cell + 6.0,
		float(y) * cell + 6.0), Vector2(cell - 12.0, cell - 12.0))

func _card_at(pos: Vector2) -> int:
	for i in cards.size():
		if _card_rect(i).has_point(pos):
			return i
	return -1

func press(pos: Vector2) -> void:
	pos -= _scene_off()  # Patch Pass 4 viewport
	if lock_timer > 0.0 or lose_t > 0.0:
		return
	var i: int = _card_at(pos)
	if i < 0:
		return
	var card: Dictionary = cards[i]
	if bool(card["up"]) or bool(card["matched"]):
		return
	card["up"] = true
	var ctr: Vector2 = _card_rect(i).get_center()
	sfx("pop", 1.1)
	buzz(14)
	burst(ctr, Color(1.0, 0.85, 0.55), 8, 140.0)
	if first_pick < 0:
		first_pick = i
		return
	moves_left = maxi(0, moves_left - 1)
	var a: Dictionary = cards[first_pick]
	var kind: int = int(card["kind"])
	if int(a["kind"]) == kind:
		# Capture the ticket before marking matched: _current_order
		# skips pairs already served, including this one.
		var wanted: int = _current_order()
		a["matched"] = true
		card["matched"] = true
		pairs_found += 1
		var gained: int = 100
		if kind == wanted:
			gained += tip_now
			tips_total += tip_now
			served_in_order += 1
			if tip_now > 0:
				popup(Vector2(W() / 2.0, _popup_y()),
					"Order served! Tip +%d" % tip_now,
					Color(1.0, 0.85, 0.45))
			else:
				popup(Vector2(W() / 2.0, _popup_y()),
					"Order served — tip gone",
					Color(1.0, 0.80, 0.55))
			order_idx += 1
			tip_now = 50
			sfx("collect", 1.05)
		else:
			popup(Vector2(W() / 2.0, _popup_y()),
				"Served early — no tip", Color(1.0, 0.72, 0.62))
			sfx("success", 0.95)
		add_score(gained, ctr, Color(1.0, 0.85, 0.45))
		burst(ctr, accent(), 22, 280.0)
		burst(_card_rect(first_pick).get_center(), accent2(), 18, 240.0)
		buzz(26)
		first_pick = -1
		if pairs_found >= pairs_total:
			var bonus: int = moves_left * 15 + 100
			add_score(bonus)
			game_over(true,
				"Tray cleared! %d of %d orders in turn, %d tip coins."
				% [served_in_order, pairs_total, tips_total])
			return
		if moves_left <= 0:
			lose_t = 1.0
		elif moves_left <= 3 and not warned_moves:
			# No second popup here: the serve popup owns this anchor.
			# The red Moves counter carries the warning.
			warned_moves = true
			sfx("pop", 0.7)
	else:
		tip_now = maxi(0, tip_now - 10)
		popup(Vector2(W() / 2.0, _popup_y()),
			"Not a pair — tip shrinks", Color(1.0, 0.72, 0.55))
		sfx("fail", 1.15)
		buzz(38)
		do_shake(3.0)
		pending_pair = [first_pick, i]
		lock_timer = 0.65
		first_pick = -1

func tick_game(delta: float) -> void:
	for card in cards:
		var target: float = 1.0 if (bool(card["up"])
			or bool(card["matched"])) else 0.0
		card["flip"] = move_toward(float(card["flip"]), target,
			delta * 4.2)
	if lock_timer > 0.0:
		lock_timer -= delta
		if lock_timer <= 0.0 and pending_pair.size() == 2:
			for idx in pending_pair:
				cards[int(idx)]["up"] = false
			pending_pair.clear()
			if moves_left <= 0 and pairs_found < pairs_total:
				lose_t = 0.8
			elif moves_left <= 3 and moves_left > 0 \
					and not warned_moves:
				warned_moves = true
				popup(Vector2(W() / 2.0, _popup_y()),
					"Only %d moves left!" % moves_left,
					Color(1.0, 0.60, 0.50))
				sfx("pop", 0.7)
	if lose_t > 0.0:
		lose_t -= delta
		if lose_t <= 0.0 and state == ST_PLAYING:
			game_over(false,
				"Out of moves with %d pairs still on the tray."
				% (pairs_total - pairs_found))

func hud_text() -> String:
	return "Order %d/%d" % [mini(pairs_found + 1, pairs_total),
		pairs_total]

# ---------------------------------------------------------------- drawing
func _ellipse(c: Control, center: Vector2, rx: float, ry: float,
		colr: Color) -> void:
	var pts := PackedVector2Array()
	for i in 28:
		var ang: float = TAU * float(i) / 28.0
		pts.append(center + Vector2(cos(ang) * rx, sin(ang) * ry))
	c.draw_polygon(pts, PackedColorArray([colr]))

func _poly(c: Control, center: Vector2, pts: Array, r: float,
		colr: Color) -> void:
	var arr := PackedVector2Array()
	for p in pts:
		arr.append(center + (p as Vector2) * r)
	c.draw_polygon(arr, PackedColorArray([colr]))

# One pastry, drawn around center with radius r. Distinct silhouette
# per kind so pairs can be told apart at a glance.
func _draw_pastry(c: Control, center: Vector2, kind: int,
		r: float) -> void:
	var crust := Color(0.85, 0.58, 0.28)
	var crust_d := Color(0.62, 0.38, 0.16)
	var cream := Color(1.0, 0.96, 0.88)
	match kind:
		0: # croissant: crescent of shrinking golden lobes
			for k in 7:
				var t: float = float(k) / 6.0
				var ang: float = lerpf(PI * 0.95, PI * 0.05, t)
				var p: Vector2 = center + Vector2(cos(ang) * r * 0.72,
					-sin(ang) * r * 0.55 + r * 0.30)
				var rr: float = r * (0.30 - 0.16 * absf(t - 0.5) * 2.0)
				c.draw_circle(p, rr, crust)
				c.draw_arc(p, rr, PI * 0.9, PI * 1.9, 12, crust_d, 3.5, true)
		1: # cupcake: wrapper, frosting swirls, cherry
			_poly(c, center, [Vector2(-0.62, 0.05), Vector2(0.62, 0.05),
				Vector2(0.45, 0.95), Vector2(-0.45, 0.95)], r,
				Color(0.55, 0.35, 0.75))
			for k in 3:
				var fx: float = (float(k) - 1.0) * r * 0.34
				c.draw_line(center + Vector2(fx, r * 0.12),
					center + Vector2(fx * 0.8, r * 0.88),
					Color(0.40, 0.24, 0.58), 4.0, true)
			c.draw_circle(center + Vector2(-r * 0.42, -r * 0.05),
				r * 0.38, Color(1.0, 0.62, 0.75))
			c.draw_circle(center + Vector2(r * 0.42, -r * 0.05),
				r * 0.38, Color(1.0, 0.62, 0.75))
			c.draw_circle(center + Vector2(0, -r * 0.38), r * 0.44,
				Color(1.0, 0.72, 0.82))
			c.draw_circle(center + Vector2(0, -r * 0.78), r * 0.20,
				Color(0.88, 0.16, 0.28))
			c.draw_circle(center + Vector2(-r * 0.07, -r * 0.85),
				r * 0.06, cream)
		2: # donut: frosted ring with sprinkles
			c.draw_circle(center, r * 0.92, crust)
			c.draw_circle(center, r * 0.80, Color(0.98, 0.45, 0.65))
			for k in 8:
				var ang2: float = float(k) * TAU / 8.0 + 0.4
				c.draw_circle(center + Vector2(cos(ang2), sin(ang2))
					* r * 0.80, r * 0.16, Color(0.98, 0.45, 0.65))
			c.draw_circle(center, r * 0.34, cream)
			c.draw_arc(center, r * 0.34, 0, TAU, 24, crust_d, 4.0, true)
			var spr: Array[Color] = [Color(1, 1, 1),
				Color(0.35, 0.85, 0.95), Color(1.0, 0.85, 0.30),
				Color(0.55, 0.95, 0.55)]
			for k in 10:
				var ang3: float = float(k) * 2.4
				var sp: Vector2 = center + Vector2(cos(ang3), sin(ang3)) \
					* r * 0.58
				c.draw_line(sp - Vector2(r * 0.09, 0),
					sp + Vector2(r * 0.09, 0), spr[k % 4], 4.5, true)
		3: # pretzel: looped knot with salt
			c.draw_arc(center + Vector2(0, -r * 0.10), r * 0.72,
				PI * 0.05, PI * 0.95, 24, crust_d, r * 0.34, true)
			c.draw_arc(center + Vector2(-r * 0.38, r * 0.28), r * 0.40,
				PI * 0.6, PI * 2.1, 20, crust_d, r * 0.30, true)
			c.draw_arc(center + Vector2(r * 0.38, r * 0.28), r * 0.40,
				PI * -0.1, PI * 1.4, 20, crust_d, r * 0.30, true)
			c.draw_line(center + Vector2(-r * 0.55, r * 0.62),
				center + Vector2(r * 0.30, -r * 0.05), crust, r * 0.26, true)
			c.draw_line(center + Vector2(r * 0.55, r * 0.62),
				center + Vector2(-r * 0.30, -r * 0.05), crust, r * 0.26, true)
			for k in 7:
				var sx: float = sin(float(k) * 2.7) * r * 0.55
				var sy: float = -r * 0.55 + float(k % 3) * r * 0.38
				c.draw_circle(center + Vector2(sx, sy), r * 0.055, cream)
		4: # baguette: long diagonal loaf with slashes
			var dirv := Vector2(0.82, -0.57)
			var perp := Vector2(0.57, 0.82)
			var pts := PackedVector2Array()
			for k in 17:
				var t4: float = float(k) / 16.0 * TAU
				pts.append(center + dirv * cos(t4) * r * 1.02
					+ perp * sin(t4) * r * 0.34)
			c.draw_polygon(pts, PackedColorArray([crust]))
			for k in 4:
				var bp: Vector2 = center + dirv * (float(k) - 1.5) \
					* r * 0.42
				c.draw_line(bp - perp * r * 0.20, bp + perp * r * 0.20,
					cream, 5.0, true)
		5: # berry tart: fluted crust, red filling, berries
			_poly(c, center, [Vector2(-0.95, -0.25), Vector2(0.95, -0.25),
				Vector2(0.68, 0.80), Vector2(-0.68, 0.80)], r, crust)
			_ellipse(c, center + Vector2(0, -r * 0.28), r * 0.95,
				r * 0.34, Color(0.80, 0.18, 0.30))
			_ellipse(c, center + Vector2(0, -r * 0.34), r * 0.82,
				r * 0.26, Color(0.92, 0.28, 0.40))
			for k in 5:
				var bx: float = (float(k) - 2.0) * r * 0.34
				c.draw_circle(center + Vector2(bx,
					-r * 0.38 - (r * 0.10 if k % 2 == 0 else 0.0)),
					r * 0.15, Color(0.30, 0.25, 0.65))
				c.draw_circle(center + Vector2(bx - r * 0.05,
					-r * 0.44 - (r * 0.10 if k % 2 == 0 else 0.0)),
					r * 0.05, cream)
		6: # eclair: long bun, chocolate top
			_ellipse(c, center + Vector2(0, r * 0.18), r * 1.0,
				r * 0.48, crust)
			_ellipse(c, center + Vector2(0, -r * 0.05), r * 0.98,
				r * 0.44, Color(0.36, 0.20, 0.12))
			_ellipse(c, center + Vector2(-r * 0.30, -r * 0.18),
				r * 0.42, r * 0.16, Color(0.52, 0.32, 0.20))
			for k in 3:
				c.draw_circle(center + Vector2((float(k) - 1.0)
					* r * 0.5, r * 0.30), r * 0.09, cream)
		7: # muffin: pleated cup, domed top, chips
			_poly(c, center, [Vector2(-0.58, 0.10), Vector2(0.58, 0.10),
				Vector2(0.42, 0.95), Vector2(-0.42, 0.95)], r,
				Color(0.30, 0.62, 0.72))
			for k in 3:
				var fx2: float = (float(k) - 1.0) * r * 0.30
				c.draw_line(center + Vector2(fx2, r * 0.16),
					center + Vector2(fx2 * 0.8, r * 0.90),
					Color(0.20, 0.45, 0.55), 4.0, true)
			_ellipse(c, center + Vector2(0, -r * 0.12), r * 0.88,
				r * 0.62, Color(0.92, 0.70, 0.42))
			for k in 6:
				var cx2: float = sin(float(k) * 2.2) * r * 0.55
				var cy2: float = -r * 0.42 + float(k % 3) * r * 0.26
				c.draw_circle(center + Vector2(cx2, cy2), r * 0.10,
					Color(0.32, 0.18, 0.10))
		8: # cinnamon roll: spiral bun with icing
			c.draw_circle(center, r * 0.92, Color(0.90, 0.66, 0.38))
			for k in 3:
				c.draw_arc(center, r * (0.72 - float(k) * 0.24), 0, TAU,
					36, Color(0.58, 0.34, 0.14), r * 0.13, true)
			c.draw_circle(center, r * 0.16, Color(0.58, 0.34, 0.14))
			for k in 4:
				var ang4: float = float(k) * TAU / 4.0 + 0.6
				c.draw_arc(center + Vector2(cos(ang4), sin(ang4))
					* r * 0.55, r * 0.20, 0, TAU, 18, cream, 5.0, true)
		9: # macaron: two shells, cream filling
			_ellipse(c, center + Vector2(0, -r * 0.34), r * 0.92,
				r * 0.52, Color(0.98, 0.55, 0.72))
			_ellipse(c, center + Vector2(0, r * 0.40), r * 0.92,
				r * 0.52, Color(0.94, 0.45, 0.64))
			rrect(c, Rect2(center + Vector2(-r * 0.88, -r * 0.10),
				Vector2(r * 1.76, r * 0.24)), int(r * 0.12), cream)
			_ellipse(c, center + Vector2(-r * 0.34, -r * 0.52),
				r * 0.34, r * 0.14, Color(1.0, 0.75, 0.85))
		10: # pie slice: wedge with crust edge and cherry
			_poly(c, center, [Vector2(-0.15, 0.95), Vector2(-0.95, -0.55),
				Vector2(0.80, -0.75)], r, Color(0.95, 0.72, 0.40))
			c.draw_line(center + Vector2(-r * 0.95, -r * 0.55),
				center + Vector2(r * 0.80, -r * 0.75), crust_d, r * 0.30, true)
			for k in 3:
				var px: float = lerpf(-0.55, 0.45, float(k) / 2.0) * r
				c.draw_line(center + Vector2(px, -r * 0.30),
					center + Vector2(px + r * 0.18, r * 0.25),
					Color(0.80, 0.52, 0.24), 5.0, true)
			c.draw_circle(center + Vector2(-r * 0.05, -r * 0.78),
				r * 0.22, Color(0.88, 0.16, 0.28))
			c.draw_arc(center + Vector2(r * 0.10, -r * 1.02), r * 0.20,
				PI * 0.9, PI * 1.8, 12, Color(0.35, 0.55, 0.25), 4.0, true)
		11: # jam bun: round bun, jam centre, glaze
			c.draw_circle(center, r * 0.92, Color(0.94, 0.74, 0.46))
			c.draw_arc(center, r * 0.92, PI * 1.05, PI * 1.75, 20,
				cream, 6.0, true)
			c.draw_circle(center, r * 0.42, Color(0.85, 0.20, 0.32))
			c.draw_circle(center + Vector2(-r * 0.14, -r * 0.14),
				r * 0.13, Color(1.0, 0.55, 0.60))
			for k in 6:
				var ang5: float = float(k) * TAU / 6.0
				c.draw_circle(center + Vector2(cos(ang5), sin(ang5))
					* r * 0.70, r * 0.05, cream)
		12: # gingerbread figure with icing buttons
			var gb := Color(0.62, 0.38, 0.18)
			c.draw_line(center + Vector2(-r * 0.78, -r * 0.05),
				center + Vector2(r * 0.78, -r * 0.05), gb, r * 0.34, true)
			c.draw_line(center + Vector2(0, r * 0.30),
				center + Vector2(-r * 0.48, r * 0.92), gb, r * 0.36, true)
			c.draw_line(center + Vector2(0, r * 0.30),
				center + Vector2(r * 0.48, r * 0.92), gb, r * 0.36, true)
			rrect(c, Rect2(center + Vector2(-r * 0.34, -r * 0.28),
				Vector2(r * 0.68, r * 0.78)), int(r * 0.24), gb)
			c.draw_circle(center + Vector2(0, -r * 0.62), r * 0.40, gb)
			c.draw_circle(center + Vector2(-r * 0.14, -r * 0.68),
				r * 0.06, cream)
			c.draw_circle(center + Vector2(r * 0.14, -r * 0.68),
				r * 0.06, cream)
			c.draw_arc(center + Vector2(0, -r * 0.58), r * 0.16,
				PI * 0.15, PI * 0.85, 12, cream, 4.0, true)
			for k in 3:
				c.draw_circle(center + Vector2(0,
					-r * 0.05 + float(k) * r * 0.24), r * 0.08,
					[Color(0.90, 0.30, 0.35), Color(0.40, 0.85, 0.50),
					Color(0.40, 0.70, 0.95)][k])
		13: # swiss roll: sliced spiral log
			c.draw_circle(center, r * 0.92, Color(0.55, 0.32, 0.16))
			c.draw_circle(center, r * 0.76, Color(0.96, 0.80, 0.55))
			var pts2 := PackedVector2Array()
			for k in 41:
				var t13: float = float(k) / 40.0
				var ang6: float = t13 * TAU * 2.2
				pts2.append(center + Vector2(cos(ang6), sin(ang6))
					* r * 0.68 * t13)
			c.draw_polyline(pts2, Color(0.85, 0.35, 0.45), 7.0, true)
		_: # scone: craggy mound with raisins
			_poly(c, center, [Vector2(-0.95, 0.75), Vector2(-0.80, -0.10),
				Vector2(-0.35, -0.62), Vector2(0.25, -0.80),
				Vector2(0.75, -0.35), Vector2(0.95, 0.75)], r,
				Color(0.92, 0.72, 0.44))
			c.draw_line(center + Vector2(-r * 0.85, r * 0.28),
				center + Vector2(r * 0.85, r * 0.28),
				Color(0.72, 0.50, 0.26), 5.0, true)
			for k in 6:
				var rx2: float = sin(float(k) * 2.9) * r * 0.55
				var ry2: float = -r * 0.35 + float(k % 3) * r * 0.34
				c.draw_circle(center + Vector2(rx2, ry2), r * 0.09,
					Color(0.35, 0.20, 0.12))

func _draw_card(c: Control, i: int) -> void:
	var rect: Rect2 = _card_rect(i)
	var card: Dictionary = cards[i]
	var flip: float = float(card["flip"])
	var squash: float = 0.22 + 0.78 * absf(flip * 2.0 - 1.0)
	var w2: float = rect.size.x * squash
	var r2 := Rect2(rect.get_center().x - w2 / 2.0, rect.position.y,
		w2, rect.size.y)
	var ctr: Vector2 = rect.get_center()
	var kind: int = int(card["kind"])
	if flip > 0.5:
		var matched: bool = bool(card["matched"])
		var wanted: bool = kind == _current_order() and not matched
		rrect(c, r2, 18, Color(1.0, 0.96, 0.88),
			Color(1.0, 0.72, 0.30) if (matched or wanted)
			else Color(0.62, 0.48, 0.38), 4 if (matched or wanted) else 3)
		if squash > 0.55:
			_draw_pastry(c, ctr + Vector2(0, -cell * 0.12), kind,
				cell * 0.27)
		if squash > 0.82:
			var nfs: int = mini(26, maxi(19, int(cell * 0.16)))
			while nfs > 15 and font_bold.get_string_size(
					kind_names[kind], HORIZONTAL_ALIGNMENT_LEFT,
					-1, nfs).x > rect.size.x + 8.0:
				nfs -= 1
			dtext(c, kind_names[kind],
				Vector2(ctr.x, rect.end.y - cell * 0.11),
				nfs, Color(0.32, 0.20, 0.14))
			if matched:
				c.draw_polygon(star_points(
					Vector2(rect.end.x - 20.0, rect.position.y + 20.0),
					11, 5), PackedColorArray([accent()]))
			elif wanted:
				dtext(c, "ORDER!", Vector2(rect.position.x + 54.0,
					rect.position.y + 20.0), 22, Color(0.68, 0.32, 0.06))
	else:
		rrect(c, r2, 18, Color(0.42, 0.24, 0.34),
			Color(1.0, 0.72, 0.30, 0.75), 3)
		if squash > 0.55:
			# serving cloche on the card back
			var sway: float = sin(time_alive * 1.6
				+ float(card["seed"])) * 2.5
			var dc: Vector2 = ctr + Vector2(sway, -cell * 0.04)
			c.draw_arc(dc, cell * 0.30, PI, TAU, 28,
				Color(0.98, 0.88, 0.70), 7.0, true)
			c.draw_line(dc + Vector2(-cell * 0.30, 0),
				dc + Vector2(cell * 0.30, 0),
				Color(0.98, 0.88, 0.70), 7.0, true)
			c.draw_circle(dc + Vector2(0, -cell * 0.34), cell * 0.055,
				accent())
			c.draw_line(dc + Vector2(-cell * 0.38, cell * 0.14),
				dc + Vector2(cell * 0.38, cell * 0.14),
				Color(1.0, 0.72, 0.30), 6.0, true)
			for k in 3:
				var sx2: float = ctr.x + (float(k) - 1.0) * cell * 0.20
				c.draw_arc(Vector2(sx2, rect.end.y - cell * 0.20),
					cell * 0.06, PI * 0.2, PI * 1.5, 10,
					Color(1, 1, 1, 0.45), 3.5, true)

func _draw_ticket(c: Control) -> void:
	var w: float = W()
	rrect(c, Rect2(28, 98, w - 56, 108), 24, panel_col(),
		Color(1, 1, 1, 0.22), 2)
	var wanted: int = _current_order()
	# Moves, left column.
	dtext(c, "Moves %d" % moves_left, Vector2(118, 128), 29,
		Color(1.0, 0.60, 0.50) if moves_left <= 3 else ink())
	var frac: float = clampf(float(moves_left)
		/ float(maxi(moves_total, 1)), 0.0, 1.0)
	rrect(c, Rect2(44, 152, 148, 15), 7, Color(0, 0, 0, 0.45))
	if frac > 0.01:
		rrect(c, Rect2(44, 152, 148.0 * frac, 15), 7,
			Color(0.95, 0.45, 0.35) if moves_left <= 3 else accent())
	dtext(c, "Tips %d" % tips_total, Vector2(118, 188), 26,
		Color(1.0, 0.85, 0.45), false)
	# Current order ticket, centre.
	rrect(c, Rect2(214, 110, 292, 84), 16, Color(1.0, 0.96, 0.86),
		accent(), 3)
	if wanted >= 0:
		var pulse: float = 1.0 + sin(time_alive * 4.0) * 0.05
		_draw_pastry(c, Vector2(252, 152), wanted, 28.0 * pulse)
		dtext(c, "ORDER", Vector2(402, 128), 23,
			Color(0.58, 0.33, 0.12))
		var name_size: int = 28 if kind_names[wanted].length() <= 11 \
			else 24
		dtext(c, kind_names[wanted], Vector2(402, 156), name_size,
			Color(0.32, 0.20, 0.14))
		# tip coins
		for k in 5:
			var cp := Vector2(346.0 + float(k) * 28.0, 184.0)
			if tip_now >= (k + 1) * 10:
				c.draw_circle(cp, 10.5, Color(1.0, 0.80, 0.25))
				c.draw_arc(cp, 10.5, 0, TAU, 20,
					Color(0.72, 0.50, 0.10), 3.0, true)
				dtext(c, "10", cp, 14, Color(0.42, 0.26, 0.02))
			else:
				c.draw_arc(cp, 10.5, 0, TAU, 20,
					Color(0.75, 0.68, 0.58), 3.0, true)
	else:
		dtext(c, "All orders served!", Vector2(360, 152), 28,
			Color(0.32, 0.20, 0.14))
	# Next orders, right column.
	dtext(c, "NEXT", Vector2(600, 122), 24, Color(1, 1, 1, 0.95))
	var nxt: Array = _next_orders(2)
	for k in nxt.size():
		var np := Vector2(556.0 + float(k) * 88.0, 166.0)
		rrect(c, Rect2(np - Vector2(36, 30), Vector2(72, 60)), 12,
			Color(1.0, 0.96, 0.86, 0.92), Color(1, 1, 1, 0.35), 2)
		_draw_pastry(c, np, int(nxt[k]), 24.0)
	if nxt.is_empty():
		dtext(c, "—", Vector2(600, 166), 28, Color(1, 1, 1, 0.6))

func _draw_counter(c: Control) -> void:
	var w: float = W()
	var h: float = H()
	# Striped awning valance above the counter.
	var awn_y: float = h - 300.0
	for k in 9:
		var ax: float = float(k) * w / 9.0
		var colr: Color = Color(0.85, 0.35, 0.42) if k % 2 == 0 \
			else Color(1.0, 0.94, 0.84)
		rrect(c, Rect2(ax + 2, awn_y, w / 9.0 - 4, 44), 12, colr)
	# Counter top and front.
	rrect(c, Rect2(0, h - 238, w, 26), 8, Color(0.55, 0.36, 0.20))
	c.draw_rect(Rect2(0, h - 212, w, 212), Color(0.38, 0.24, 0.16))
	for k in 5:
		var px: float = 44.0 + float(k) * 136.0
		rrect(c, Rect2(px, h - 178, 104, 128), 14,
			Color(0.44, 0.29, 0.19), Color(0.62, 0.44, 0.27), 3)
	# Cake stand with a layered cake, left.
	var stand := Vector2(150, h - 238)
	c.draw_line(stand + Vector2(0, -6), stand + Vector2(0, -52),
		Color(0.85, 0.85, 0.88), 9.0, true)
	_ellipse(c, stand + Vector2(0, -4), 62, 12,
		Color(0.85, 0.85, 0.88))
	_ellipse(c, stand + Vector2(0, -56), 88, 16,
		Color(0.92, 0.92, 0.95))
	rrect(c, Rect2(stand + Vector2(-66, -116), Vector2(132, 58)), 12,
		Color(1.0, 0.72, 0.80))
	rrect(c, Rect2(stand + Vector2(-66, -116), Vector2(132, 20)), 10,
		Color(1.0, 0.96, 0.88))
	rrect(c, Rect2(stand + Vector2(-46, -162), Vector2(92, 48)), 12,
		Color(0.98, 0.55, 0.68))
	for k in 4:
		c.draw_circle(stand + Vector2(-48.0 + float(k) * 32.0, -168),
			11.0, Color(0.88, 0.16, 0.28))
	# Jars of biscuits, right.
	for k in 2:
		var jp := Vector2(500.0 + float(k) * 128.0, h - 238)
		rrect(c, Rect2(jp + Vector2(-46, -128), Vector2(92, 128)), 16,
			Color(0.85, 0.92, 0.96, 0.35), Color(1, 1, 1, 0.55), 3)
		for b in 6:
			var bx: float = jp.x + sin(float(b * 3 + k)) * 22.0
			var by: float = jp.y - 24.0 - float(b / 2) * 36.0
			c.draw_circle(Vector2(bx, by), 19.0,
				Color(0.88, 0.64, 0.36))
			c.draw_circle(Vector2(bx - 6, by - 4), 3.5,
				Color(0.40, 0.24, 0.12))
			c.draw_circle(Vector2(bx + 7, by + 5), 3.5,
				Color(0.40, 0.24, 0.12))
		rrect(c, Rect2(jp + Vector2(-50, -146), Vector2(100, 22)), 9,
			Color(0.85, 0.35, 0.42))
	# Warm steam motes drifting over the counter.
	for s in steam:
		var p: Vector2 = s["p"]
		var drift := Vector2(sin(time_alive * 0.8 + float(s["ph"])) * 18.0,
			-fmod(time_alive * 14.0 + float(s["ph"]) * 30.0, 120.0))
		c.draw_circle(p + drift, float(s["r"]),
			Color(1.0, 0.90, 0.70, 0.20))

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
	_draw_counter(c)
	c.draw_set_transform(scene_off() - Vector2(ox(), 0.0), 0.0, Vector2.ONE)  # Patch Pass 4 viewport
	_draw_ticket(c)
	# Tray under the cards.
	var tray := Rect2(origin - Vector2(14, 14),
		Vector2(cell * float(cols) + 28, cell * float(rows) + 28))
	rrect(c, Rect2(tray.position + Vector2(0, 8), tray.size), 26,
		Color(0, 0, 0, 0.35))
	rrect(c, tray, 26, Color(0.30, 0.18, 0.24),
		Color(1.0, 0.72, 0.30, 0.55), 3)
	var msg: String = "Match the pair on the ticket"
	if first_pick >= 0:
		var fk: int = int(cards[first_pick]["kind"])
		if fk == _current_order():
			msg = "That is the order — find its pair!"
		else:
			msg = "Find its pair (no tip for this one)"
	elif pairs_found > 0:
		msg = "In-order pairs earn the tip"
	dtext(c, msg, Vector2(W() / 2.0, _board_bottom() + 46.0), 28,
		Color(1, 1, 1, 0.92), false)
	for i in cards.size():
		_draw_card(c, i)
	c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)  # Patch Pass 4 viewport

func selftest_step(i: int) -> void:
	# Bot remembers pastries seen face-up. It serves the ticketed
	# pair first when both are known, otherwise explores unknown
	# cards before serving a known pair out of order.
	for idx in cards.size():
		if bool(cards[idx]["up"]) or bool(cards[idx]["matched"]):
			bot_seen[idx] = int(cards[idx]["kind"])
	if lock_timer > 0.0 or lose_t > 0.0 or i < bot_next_i:
		return
	bot_next_i = i + 14
	if first_pick >= 0:
		var want: int = int(cards[first_pick]["kind"])
		for b in cards.size():
			if b != first_pick and not bool(cards[b]["matched"]) \
					and not bool(cards[b]["up"]) \
					and int(bot_seen[b]) == want:
				press(_scene_off() + (_card_rect(b).get_center()))
				return
		for b in bot_order:
			var bi: int = int(b)
			if bi != first_pick and not bool(cards[bi]["matched"]) \
					and not bool(cards[bi]["up"]) \
					and int(bot_seen[bi]) < 0:
				press(_scene_off() + (_card_rect(bi).get_center()))
				return
		for b in cards.size():
			if b != first_pick and not bool(cards[b]["matched"]) \
					and not bool(cards[b]["up"]):
				press(_scene_off() + (_card_rect(b).get_center()))
				return
	else:
		var wanted: int = _current_order()
		if wanted >= 0:
			var known: Array = []
			for a in cards.size():
				if not bool(cards[a]["matched"]) \
						and not bool(cards[a]["up"]) \
						and int(bot_seen[a]) == wanted:
					known.append(a)
			if known.size() >= 2:
				press(_scene_off() + (_card_rect(int(known[0])).get_center()))
				return
		for a in bot_order:
			var ai: int = int(a)
			if not bool(cards[ai]["matched"]) \
					and not bool(cards[ai]["up"]) \
					and int(bot_seen[ai]) < 0:
				press(_scene_off() + (_card_rect(ai).get_center()))
				return
		for a in cards.size():
			if bool(cards[a]["matched"]) or bool(cards[a]["up"]) \
					or int(bot_seen[a]) < 0:
				continue
			for b in cards.size():
				if b != a and not bool(cards[b]["matched"]) \
						and not bool(cards[b]["up"]) \
						and int(bot_seen[b]) == int(bot_seen[a]):
					press(_scene_off() + (_card_rect(a).get_center()))
					return
		for a in cards.size():
			if not bool(cards[a]["matched"]) and not bool(cards[a]["up"]):
				press(_scene_off() + (_card_rect(a).get_center()))
				return

# Menu motif (extracted verbatim from core draw_menu_art, "bakerymemory" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	center.y += 30
	# bakery tray: awning, order ticket with tip coins,
	# cloche card backs and served pastry pairs
	var bmt_panel := Rect2(center + Vector2(-196, -152),
		Vector2(392, 304))
	rrect(c, bmt_panel, 30, Color(0.30, 0.17, 0.25))
	for bmt_k in 8:
		var bmt_ax: float = -196.0 + float(bmt_k) * 49.0
		rrect(c, Rect2(center + Vector2(bmt_ax + 2, -152),
			Vector2(45, 36)), 10,
			Color(0.85, 0.35, 0.42) if bmt_k % 2 == 0
			else Color(1.0, 0.94, 0.84))
	# order ticket, top left over the awning
	var bmt_ticket := Rect2(center + Vector2(-182, -138),
		Vector2(176, 68))
	rrect(c, bmt_ticket, 14, Color(1.0, 0.96, 0.86),
		accent(), 3)
	c.draw_circle(center + Vector2(-148, -104), 21.0,
		Color(0.85, 0.58, 0.28))
	c.draw_circle(center + Vector2(-148, -104), 18.0,
		Color(0.98, 0.45, 0.65))
	c.draw_circle(center + Vector2(-148, -104), 8.0,
		Color(1.0, 0.96, 0.86))
	dtext(c, "ORDER", center + Vector2(-72, -122), 26,
		Color(0.58, 0.33, 0.12))
	dtext(c, "Donut", center + Vector2(-72, -96), 27,
		Color(0.32, 0.20, 0.14))
	for bmt_coin in 3:
		var bmt_cp: Vector2 = center + Vector2(
			28.0 + float(bmt_coin) * 34.0, -104.0)
		c.draw_circle(bmt_cp, 14.0, Color(1.0, 0.80, 0.25))
		c.draw_arc(bmt_cp, 14.0, 0, TAU, 22,
			Color(0.72, 0.50, 0.10), 3.5, true)
		dtext(c, "10", bmt_cp, 19, Color(0.42, 0.26, 0.02))
	# six tray cards, 3 x 2
	for bmt_i in 6:
		var bmt_ctr: Vector2 = center + Vector2(
			-128.0 + float(bmt_i % 3) * 128.0,
			-18.0 + float(int(bmt_i / 3)) * 112.0)
		var bmt_rect := Rect2(bmt_ctr - Vector2(56, 50),
			Vector2(112, 100))
		if bmt_i == 1 or bmt_i == 3 or bmt_i == 5:
			# face-down cloche back
			rrect(c, bmt_rect, 16, Color(0.42, 0.24, 0.34),
				Color(1.0, 0.72, 0.30, 0.8), 3)
			c.draw_arc(bmt_ctr + Vector2(0, 4), 32.0, PI, TAU,
				26, Color(0.98, 0.88, 0.70), 7.0, true)
			c.draw_line(bmt_ctr + Vector2(-32, 4),
				bmt_ctr + Vector2(32, 4),
				Color(0.98, 0.88, 0.70), 7.0, true)
			c.draw_circle(bmt_ctr + Vector2(0, -34), 6.0,
				accent())
			c.draw_line(bmt_ctr + Vector2(-40, 20),
				bmt_ctr + Vector2(40, 20),
				Color(1.0, 0.72, 0.30), 6.0, true)
		else:
			rrect(c, bmt_rect, 16, Color(1.0, 0.96, 0.88),
				accent(), 3)
			c.draw_polygon(star_points(
				bmt_rect.position + Vector2(94, 18), 11, 5),
				PackedColorArray([accent()]))
			if bmt_i == 0:
				# cupcake
				c.draw_polygon(PackedVector2Array([
					bmt_ctr + Vector2(-26, 2),
					bmt_ctr + Vector2(26, 2),
					bmt_ctr + Vector2(18, 38),
					bmt_ctr + Vector2(-18, 38)]),
					PackedColorArray([Color(0.55, 0.35, 0.75)]))
				c.draw_circle(bmt_ctr + Vector2(-17, -4), 16.0,
					Color(1.0, 0.62, 0.75))
				c.draw_circle(bmt_ctr + Vector2(17, -4), 16.0,
					Color(1.0, 0.62, 0.75))
				c.draw_circle(bmt_ctr + Vector2(0, -18), 19.0,
					Color(1.0, 0.72, 0.82))
				c.draw_circle(bmt_ctr + Vector2(0, -36), 9.0,
					Color(0.88, 0.16, 0.28))
			elif bmt_i == 2:
				# donut with sprinkles
				c.draw_circle(bmt_ctr, 36.0,
					Color(0.85, 0.58, 0.28))
				c.draw_circle(bmt_ctr, 31.0,
					Color(0.98, 0.45, 0.65))
				c.draw_circle(bmt_ctr, 14.0,
					Color(1.0, 0.96, 0.88))
				for bmt_s in 8:
					var bmt_sa: float = float(bmt_s) * 2.4
					var bmt_sp: Vector2 = bmt_ctr + Vector2(
						cos(bmt_sa), sin(bmt_sa)) * 23.0
					c.draw_line(bmt_sp - Vector2(4, 0),
						bmt_sp + Vector2(4, 0),
						[Color(1, 1, 1),
						Color(0.35, 0.85, 0.95),
						Color(1.0, 0.85, 0.30),
						Color(0.55, 0.95, 0.55)][bmt_s % 4], 4.5, true)
			else:
				# macaron
				var bmt_top := PackedVector2Array()
				var bmt_bot := PackedVector2Array()
				for bmt_s2 in 25:
					var bmt_aa: float = TAU * float(bmt_s2) / 24.0
					bmt_top.append(bmt_ctr + Vector2(0, -14)
						+ Vector2(cos(bmt_aa) * 38.0,
						sin(bmt_aa) * 21.0))
					bmt_bot.append(bmt_ctr + Vector2(0, 16)
						+ Vector2(cos(bmt_aa) * 38.0,
						sin(bmt_aa) * 21.0))
				c.draw_polygon(bmt_bot,
					PackedColorArray([Color(0.94, 0.45, 0.64)]))
				c.draw_polygon(bmt_top,
					PackedColorArray([Color(0.98, 0.55, 0.72)]))
				rrect(c, Rect2(bmt_ctr + Vector2(-36, -4),
					Vector2(72, 10)), 5, Color(1.0, 0.96, 0.88))
	rrect(c, bmt_panel, 30, Color(0, 0, 0, 0),
		Color(1.0, 0.72, 0.30, 0.65), 6)
