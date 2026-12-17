# Sushi Counter Timing — slice fish and finish dishes to order.
# A knife marker sweeps back and forth over the fillet: tap to slice on
# the guide lines — centred cuts are perfect, off-centre cuts are ragged
# and cost tip money. Then finish the dish: hold and release in the green
# to roll maki / shape nigiri rice, or tap the garnish dot dead centre
# for sashimi. Serve before patience runs out; perfect work builds tips
# and a streak.
extends "res://scripts/core.gd"

const D_NIGIRI := 0
const D_MAKI := 1
const D_SASHIMI := 2

const PH_SLICE := 0
const PH_FINISH := 1
const PH_SERVE := 2

var phase: int = PH_SLICE
var phase_t: float = 0.0
var orders: Array = []        # {dish, patience, max_pat, face, pop} front = active
var cuts_needed: int = 2
var cuts_done: int = 0
var guides: Array[float] = [] # x positions of remaining guide lines (board space 0..1)
var slice_quality: Array[int] = []  # per cut: 3 perfect, 2 good, 1 ragged
var marker: float = 0.0       # knife position 0..1 across the fillet
var marker_dir: float = 1.0
var knife_anim: float = 0.0   # chop-down animation
var last_cut_x: float = -1.0
var last_cut_q: int = 0
var pressure: float = 0.0     # hold-release finish gauge 0..1
var holding: bool = false
var garnish: float = 0.0      # sweeping garnish dot 0..1 (sashimi)
var garnish_dir: float = 1.0
var finish_q: int = 0
var served: int = 0
var serve_target: int = 6
var perfect_cuts: int = 0
var streak: int = 0
var time_left: float = 95.0
var msg: String = ""
var msg_t: float = 0.0
var serve_pts: int = 0

func game_config() -> Dictionary:
	return {
		"title": "Sushi Counter Timing",
		"subtitle": "Slice on the line. Roll it tight.",
		"howto": "Customers order nigiri, maki rolls and sashimi — the front ticket is the dish you are making.\n\nSLICE: the knife sweeps back and forth over the fillet. TAP to chop when it crosses a white guide line. Dead-centre cuts are perfect; off-centre cuts are ragged and shrink the tip.\n\nFINISH: for maki and nigiri, HOLD to roll or shape, then RELEASE with the pressure needle in the green — too loose falls apart, too hard squashes it. For sashimi, TAP when the garnish dot crosses the centre.\n\nServe each dish before the customer's patience bar empties. Perfect cuts and finishes build your streak and tips. Serve the target number of orders before the shift ends!",
		"hint": "Tap to slice on the guide lines",
		"motif": "sushi",
		"has_levels": true,
		"bg_top": Color(0.14, 0.19, 0.31), "bg_bot": Color(0.08, 0.10, 0.18),
		"accent": Color(1.0, 0.54, 0.36), "accent2": Color(0.56, 0.89, 0.69),
		"panel": Color(0.10, 0.13, 0.24, 0.94),
	}

func _dish_name(d: int) -> String:
	return ["Nigiri", "Maki Roll", "Sashimi"][d]

func _dish_base(d: int) -> int:
	return [90, 110, 100][d]

func _dish_cuts(d: int) -> int:
	var base: int = [2, 3, 4][d]
	return mini(base + (level - 1) / 2, 6)

func _fish_col(d: int) -> Color:
	# salmon for nigiri, tuna for maki, white fish for sashimi
	return [Color(0.98, 0.55, 0.38), Color(0.85, 0.28, 0.34), Color(0.96, 0.88, 0.80)][d]

func _marker_speed() -> float:
	return 0.62 + float(mini(level - 1, 7)) * 0.07  # cap marker speed at L8: perfect-cut window was 24ms at L25 (Pass 10)

func _board_rect() -> Rect2:
	return Rect2(190, 372, 620, 196)

func _fillet_rect() -> Rect2:
	return Rect2(250, 428, 500, 92)

func reset_game() -> void:
	phase = PH_SLICE
	phase_t = 0.0
	orders.clear()
	served = 0
	serve_target = mini(5 + level, 18)  # cap: 30 in fixed 95s left ~3.2s/dish incl. 0.85s serve pause and 4-6 cuts (Pass 10)
	perfect_cuts = 0
	streak = 0
	time_left = 95.0
	msg = "Slice on the white guide lines!"
	msg_t = 2.4
	holding = false
	# opening tickets: one of each dish so every finish is seen early
	_add_order(D_NIGIRI, 1.0)
	_add_order(D_MAKI, 0.88)
	_add_order(D_SASHIMI, 0.76)
	_start_dish()

func _add_order(force_dish: int = -1, pat_frac: float = 1.0) -> void:
	var d := force_dish
	if d < 0:
		d = rng.randi_range(0, 2)
	var max_pat := maxf(20.0, 34.0 - float(level) * 1.6)
	orders.append({"dish": d, "patience": max_pat * pat_frac,
		"max_pat": max_pat, "face": rng.randi_range(0, 5), "pop": 1.0})

func _front_dish() -> int:
	if orders.is_empty():
		return D_NIGIRI
	return int(orders[0]["dish"])

func _start_dish() -> void:
	phase = PH_SLICE
	phase_t = 0.0
	cuts_needed = _dish_cuts(_front_dish())
	cuts_done = 0
	slice_quality.clear()
	guides.clear()
	for i in cuts_needed:
		guides.append(float(i + 1) / float(cuts_needed + 1))
	marker = 0.06
	marker_dir = 1.0
	pressure = 0.0
	holding = false
	garnish = 0.0
	garnish_dir = 1.0
	finish_q = 0
	last_cut_x = -1.0

func press(pos: Vector2) -> void:
	match phase:
		PH_SLICE:
			_slice()
		PH_FINISH:
			if _front_dish() == D_SASHIMI:
				_garnish_tap()
			else:
				holding = true
		_:
			pass

func release(_pos: Vector2) -> void:
	if phase == PH_FINISH and holding and _front_dish() != D_SASHIMI:
		holding = false
		_judge_pressure()

func _slice() -> void:
	if guides.is_empty():
		return
	knife_anim = 1.0
	# nearest remaining guide line decides the quality
	var best_i := 0
	var best_d := 9.0
	for i in guides.size():
		var d := absf(marker - guides[i])
		if d < best_d:
			best_d = d
			best_i = i
	guides.remove_at(best_i)
	cuts_done += 1
	last_cut_x = marker
	var fr := _fillet_rect()
	var cut_pos := Vector2(fr.position.x + marker * fr.size.x, fr.position.y + 30.0)
	var q := 1
	if best_d <= 0.028:
		q = 3
	elif best_d <= 0.070:
		q = 2
	slice_quality.append(q)
	last_cut_q = q
	if q == 3:
		perfect_cuts += 1
		streak += 1
		msg = "✦ PERFECT cut! Streak x%d" % streak
		burst(cut_pos, accent(), 16, 240.0)
		sfx("pop", 1.35)
		sfx("collect", 1.1)
	elif q == 2:
		msg = "Clean cut."
		sfx("pop", 1.1)
	else:
		streak = 0
		msg = "Ragged cut — the tip shrinks…"
		burst(cut_pos, Color(0.9, 0.8, 0.7), 8, 150.0)
		sfx("fail", 1.2)
		do_shake(3.0)
	msg_t = 1.3
	buzz(22)
	if cuts_done >= cuts_needed:
		phase = PH_FINISH
		phase_t = 0.0
		pressure = 0.0
		holding = false
		garnish = 0.0
		garnish_dir = 1.0
		var d := _front_dish()
		if d == D_MAKI:
			msg = "Now HOLD to roll — release in the green!"
		elif d == D_NIGIRI:
			msg = "HOLD to shape the rice — release in the green!"
		else:
			msg = "TAP when the garnish dot crosses the centre!"
		msg_t = 2.0
		sfx("select", 1.05)

func _judge_pressure() -> void:
	var green_lo := 0.58
	var green_hi := 0.82 - minf(0.10, float(level - 1) * 0.015)
	if pressure >= green_lo and pressure <= green_hi:
		finish_q = 3
	elif pressure >= 0.42 and pressure <= 0.93:
		finish_q = 2
	else:
		finish_q = 1
	_serve()

func _garnish_tap() -> void:
	var d := absf(garnish - 0.5)
	if d <= 0.045:
		finish_q = 3
	elif d <= 0.13:
		finish_q = 2
	else:
		finish_q = 1
	_serve()

func _serve() -> void:
	var d := _front_dish()
	var patience_frac := 0.5
	if not orders.is_empty():
		patience_frac = clampf(float(orders[0]["patience"]) / float(orders[0]["max_pat"]), 0.0, 1.0)
	# slice quality factor: perfect 1.0, good 0.75, ragged 0.42
	var qsum := 0.0
	for q in slice_quality:
		qsum += [0.0, 0.42, 0.75, 1.0][q]
	var slice_factor := qsum / maxf(1.0, float(slice_quality.size()))
	var finish_factor: float = [0.0, 0.45, 0.80, 1.15][finish_q]
	var base := int(round(float(_dish_base(d)) * slice_factor * finish_factor))
	var tip := int(round(45.0 * patience_frac * slice_factor * finish_factor))
	var bonus := mini(streak, 8) * 4 if finish_q == 3 else 0
	if finish_q == 3:
		streak += 1
	elif finish_q == 1:
		streak = 0
	serve_pts = base + tip + bonus
	served += 1
	add_score(serve_pts, Vector2(1006, 470), Color(1.0, 0.88, 0.42))
	var plate := Vector2(1006, 520)
	burst(plate, Color(1, 1, 1, 0.9), 16, 200.0)
	if finish_q == 3 and slice_factor > 0.9:
		msg = "★ Flawless %s! +%d (tip %d)" % [_dish_name(d), serve_pts, tip]
		burst(plate, accent(), 24, 300.0)
		sfx("success", 1.1)
	elif finish_q == 1:
		msg = "%s served loose/squashed… +%d" % [_dish_name(d), serve_pts]
		sfx("fail", 1.1)
	else:
		msg = "%s served! +%d (tip %d)" % [_dish_name(d), serve_pts, tip]
		sfx("collect", 1.05)
	msg_t = 1.9
	buzz(32)
	if not orders.is_empty():
		orders.remove_at(0)
	_add_order()
	phase = PH_SERVE
	phase_t = 0.0
	holding = false

func tick_game(delta: float) -> void:
	msg_t = maxf(0.0, msg_t - delta)
	phase_t += delta
	knife_anim = maxf(0.0, knife_anim - delta * 4.5)
	time_left -= delta
	if time_left <= 0.0:
		time_left = 0.0
		if served >= serve_target:
			game_over(true, "Shift complete: %d orders served, %d perfect cuts." % [served, perfect_cuts])
		else:
			game_over(false, "Shift over: %d of %d orders served." % [served, serve_target])
		return
	# patience drains for everyone at the counter
	var oi := orders.size() - 1
	while oi >= 0:
		orders[oi]["patience"] = float(orders[oi]["patience"]) - delta
		orders[oi]["pop"] = maxf(0.0, float(orders[oi]["pop"]) - delta * 2.2)
		if float(orders[oi]["patience"]) <= 0.0:
			var d := int(orders[oi]["dish"])
			var was_front := oi == 0
			orders.remove_at(oi)
			streak = 0
			add_score(-30, Vector2(300.0 + float(oi) * 330.0, 300.0), Color(1.0, 0.55, 0.5))
			if score < 0:
				score = 0
			msg = "✗ A customer left without their %s! -30" % _dish_name(d)
			msg_t = 1.9
			sfx("fail", 0.9)
			_add_order()
			if was_front:
				# the half-made dish is binned; start the next ticket
				_start_dish()
		oi -= 1
	match phase:
		PH_SLICE:
			marker += marker_dir * _marker_speed() * delta
			if marker >= 1.0:
				marker = 1.0
				marker_dir = -1.0
			elif marker <= 0.0:
				marker = 0.0
				marker_dir = 1.0
		PH_FINISH:
			if _front_dish() == D_SASHIMI:
				garnish += garnish_dir * (0.85 + float(mini(level - 1, 7)) * 0.08) * delta  # cap garnish speed at L8: perfect window was 32ms at L25 (Pass 10)
				if garnish >= 1.0:
					garnish = 1.0
					garnish_dir = -1.0
				elif garnish <= 0.0:
					garnish = 0.0
					garnish_dir = 1.0
			elif holding:
				pressure += delta * (0.52 + float(mini(level - 1, 9)) * 0.035)  # cap pressure rate at L10: green hold window was ~100ms at L25 (Pass 10)
				if pressure >= 1.0:
					pressure = 1.0
					holding = false
					finish_q = 1
					msg = "Squashed flat!"
					msg_t = 1.4
					do_shake(4.0)
					_serve()
		PH_SERVE:
			if phase_t >= 0.85:
				if served >= serve_target:
					game_over(true, "Level %d complete: %d orders served, %d perfect cuts, streak x%d." % [level, served, perfect_cuts, streak])
					return
				_start_dish()

func hud_text() -> String:
	return "L%d %ds %d/%d done" % [level, int(ceil(maxf(time_left, 0.0))), served, serve_target]

# ---------------------------------------------------------------- drawing
func _ellipse_pts(center: Vector2, rx: float, ry: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in 37:
		var a := float(i) / 36.0 * TAU
		pts.append(center + Vector2(cos(a) * rx, sin(a) * ry))
	return pts

func _draw_customer(c: Control, p: Vector2, face: int, patience_frac: float) -> void:
	var skins: Array[Color] = [Color(0.98, 0.80, 0.64), Color(0.85, 0.62, 0.45),
		Color(0.62, 0.42, 0.30), Color(0.98, 0.72, 0.58), Color(0.75, 0.52, 0.36), Color(0.90, 0.68, 0.50)]
	var hairs: Array[Color] = [Color(0.16, 0.13, 0.12), Color(0.85, 0.65, 0.30),
		Color(0.35, 0.20, 0.42), Color(0.70, 0.30, 0.18), Color(0.45, 0.45, 0.48), Color(0.20, 0.35, 0.55)]
	c.draw_circle(p, 27.0, skins[face % 6])
	c.draw_arc(p + Vector2(0, -4), 27.0, PI * 1.02, PI * 1.98, 22, hairs[face % 6], 14.0, true)
	c.draw_circle(p + Vector2(-10, 0), 3.4, Color(0.12, 0.10, 0.10))
	c.draw_circle(p + Vector2(10, 0), 3.4, Color(0.12, 0.10, 0.10))
	if patience_frac > 0.35:
		c.draw_arc(p + Vector2(0, 6), 10.0, 0.25, PI - 0.25, 14, Color(0.45, 0.22, 0.16), 3.5, true)
	else:
		c.draw_arc(p + Vector2(0, 18), 9.0, PI + 0.4, TAU - 0.4, 14, Color(0.45, 0.22, 0.16), 3.5, true)
		c.draw_line(p + Vector2(-15, -10), p + Vector2(-4, -5), Color(0.12, 0.10, 0.10), 3.5, true)
		c.draw_line(p + Vector2(15, -10), p + Vector2(4, -5), Color(0.12, 0.10, 0.10), 3.5, true)

func _draw_dish_icon(c: Control, p: Vector2, d: int, s: float) -> void:
	var fc := _fish_col(d)
	match d:
		D_NIGIRI:
			for k in 2:
				var cx := p.x + (float(k) - 0.5) * s * 1.15
				rrect(c, Rect2(cx - s * 0.42, p.y - s * 0.05, s * 0.84, s * 0.42), int(s * 0.2),
					Color(0.98, 0.97, 0.94), Color(0.80, 0.78, 0.72), 2)
				rrect(c, Rect2(cx - s * 0.50, p.y - s * 0.38, s * 1.0, s * 0.40), int(s * 0.18),
					fc, fc.darkened(0.25), 2)
				c.draw_line(Vector2(cx - s * 0.30, p.y - s * 0.30), Vector2(cx - s * 0.05, p.y - s * 0.08),
					Color(1, 1, 1, 0.65), 3.5, true)
		D_MAKI:
			for k in 3:
				var cx2 := p.x + (float(k) - 1.0) * s * 0.78
				var cy2 := p.y + (s * 0.16 if k == 1 else -s * 0.10)
				c.draw_circle(Vector2(cx2, cy2), s * 0.40, Color(0.10, 0.16, 0.13))
				c.draw_circle(Vector2(cx2, cy2), s * 0.30, Color(0.98, 0.97, 0.94))
				c.draw_circle(Vector2(cx2, cy2), s * 0.15, fc)
				c.draw_circle(Vector2(cx2 + s * 0.13, cy2 + s * 0.10), s * 0.08, accent2())
		D_SASHIMI:
			for k in 4:
				var cx3 := p.x + (float(k) - 1.5) * s * 0.52
				var tilt := (float(k) - 1.5) * 0.16
				var pts := PackedVector2Array()
				for corner in [Vector2(-0.30, -0.42), Vector2(0.30, -0.42),
						Vector2(0.38, 0.42), Vector2(-0.38, 0.42)]:
					var cv: Vector2 = corner
					pts.append(Vector2(cx3, p.y) + (cv * s).rotated(tilt))
				c.draw_polygon(pts, PackedColorArray([fc]))
				c.draw_line(Vector2(cx3, p.y - s * 0.34), Vector2(cx3, p.y + s * 0.34),
					Color(1, 1, 1, 0.45), 3.0, true)

func _draw_chef(c: Control, base: Vector2) -> void:
	var bob := sin(time_alive * 2.0) * 2.5
	# body: white coat, indigo apron, red headband
	rrect(c, Rect2(base.x - 52, base.y - 118 + bob, 104, 128), 30, Color(0.97, 0.96, 0.93),
		Color(0.72, 0.72, 0.75), 3)
	rrect(c, Rect2(base.x - 40, base.y - 66 + bob, 80, 76), 16, Color(0.18, 0.26, 0.48))
	c.draw_line(base + Vector2(0, -116 + bob), base + Vector2(0, -66 + bob), Color(0.72, 0.72, 0.75), 4.0, true)
	c.draw_circle(base + Vector2(0, -152 + bob), 34.0, Color(0.98, 0.80, 0.64))
	rrect(c, Rect2(base.x - 36, base.y - 192 + bob, 72, 26), 10, Color(0.88, 0.30, 0.28))
	c.draw_circle(base + Vector2(0, -179 + bob), 8.0, Color.WHITE)
	c.draw_line(base + Vector2(34, -182 + bob), base + Vector2(56, -158 + bob + sin(time_alive * 3.0) * 4.0),
		Color(0.88, 0.30, 0.28), 7.0, true)
	c.draw_circle(base + Vector2(-12, -150 + bob), 3.6, Color(0.12, 0.10, 0.10))
	c.draw_circle(base + Vector2(12, -150 + bob), 3.6, Color(0.12, 0.10, 0.10))
	c.draw_arc(base + Vector2(0, -140 + bob), 11.0, 0.25, PI - 0.25, 14, Color(0.45, 0.22, 0.16), 3.5, true)
	c.draw_circle(base + Vector2(-22, -138 + bob), 7.0, Color(1.0, 0.62, 0.55, 0.55))
	c.draw_circle(base + Vector2(22, -138 + bob), 7.0, Color(1.0, 0.62, 0.55, 0.55))

func draw_game(c: Control) -> void:
	var w := W()
	var h := H()
	var d := _front_dish()
	# restaurant wall: noren curtain strips + hanging lanterns
	for i in 8:
		var nx := 24.0 + float(i) * 158.0
		rrect(c, Rect2(nx, 92, 140, 66), 8, Color(0.16, 0.24, 0.46, 0.85))
		c.draw_circle(Vector2(nx + 70, 125), 17.0, Color(1, 1, 1, 0.75))
	for i in 4:
		var lx := 196.0 + float(i) * 308.0
		var sway := sin(time_alive * 1.6 + float(i) * 1.4) * 6.0
		c.draw_line(Vector2(lx, 0), Vector2(lx + sway, 58), Color(0.10, 0.08, 0.10), 4.0, true)
		c.draw_polygon(_ellipse_pts(Vector2(lx + sway, 86), 31.0, 27.0),
			PackedColorArray([Color(0.95, 0.45, 0.30, 0.95)]))
		c.draw_polygon(_ellipse_pts(Vector2(lx + sway, 86), 20.0, 27.0),
			PackedColorArray([Color(1.0, 0.62, 0.38, 0.95)]))
		c.draw_circle(Vector2(lx + sway, 86), 42.0, Color(1.0, 0.70, 0.40, 0.10))
	# order tickets across the top (front ticket highlighted)
	for i in orders.size():
		var o: Dictionary = orders[i]
		var card_w := 316.0
		var x := 28.0 + float(i) * (card_w + 24.0)
		var pop := float(o["pop"])
		var y := 172.0 - pop * 8.0
		var frac := clampf(float(o["patience"]) / float(o["max_pat"]), 0.0, 1.0)
		var is_front := i == 0
		rrect(c, Rect2(x, y, card_w, 128), 20, Color(0.99, 0.96, 0.89),
			accent() if is_front else Color(0.62, 0.58, 0.52), 5 if is_front else 2)
		if is_front:
			dtext(c, "▶ MAKING", Vector2(x + 74, y + 24), 25, accent().darkened(0.12))
		_draw_customer(c, Vector2(x + 52, y + 66), int(o["face"]), frac)
		_draw_dish_icon(c, Vector2(x + 196, y + 58), int(o["dish"]), 52.0)
		dtext(c, _dish_name(int(o["dish"])), Vector2(x + 196, y + 106), 27, Color(0.30, 0.20, 0.16))
		rrect(c, Rect2(x + 16, y + 112, card_w - 32, 11), 6, Color(0.85, 0.80, 0.70))
		var pcol := Color(0.35, 0.85, 0.42) if frac > 0.5 else (Color(1.0, 0.78, 0.30) if frac > 0.28 else Color(0.95, 0.35, 0.30))
		rrect(c, Rect2(x + 16, y + 112, (card_w - 32) * frac, 11), 6, pcol)
	# wooden counter
	c.draw_rect(Rect2(0, 548, w, h - 548), Color(0.48, 0.32, 0.19))
	c.draw_rect(Rect2(0, 548, w, 16), Color(0.62, 0.42, 0.25))
	for i in 5:
		c.draw_line(Vector2(0, 592 + float(i) * 28.0), Vector2(w, 592 + float(i) * 28.0),
			Color(0, 0, 0, 0.14), 3.0, true)
	# chef behind the counter, right of the board
	_draw_chef(c, Vector2(1152, 548))
	# cutting board
	var board := _board_rect()
	rrect(c, Rect2(board.position + Vector2(0, 10), board.size), 26, Color(0.55, 0.38, 0.22))
	rrect(c, board, 26, Color(0.82, 0.64, 0.42), Color(0.55, 0.38, 0.22), 3)
	for i in 4:
		c.draw_line(board.position + Vector2(26, 40 + float(i) * 40.0),
			board.position + Vector2(board.size.x - 26, 40 + float(i) * 40.0),
			Color(0.62, 0.45, 0.28, 0.5), 3.0, true)
	# rice bowl + wasabi + ginger at the board's left
	c.draw_polygon(_ellipse_pts(Vector2(108, 470), 62.0, 26.0),
		PackedColorArray([Color(0.20, 0.28, 0.52)]))
	c.draw_polygon(_ellipse_pts(Vector2(108, 458), 54.0, 24.0),
		PackedColorArray([Color(0.99, 0.98, 0.95)]))
	for k in 7:
		c.draw_circle(Vector2(78 + float(k % 4) * 20.0, 448 + float(k / 4) * 14.0), 8.0,
			Color(0.94, 0.92, 0.86))
	c.draw_circle(Vector2(96, 548), 17.0, accent2().darkened(0.12))
	c.draw_circle(Vector2(140, 552), 14.0, Color(0.98, 0.76, 0.72))
	dtext(c, "rice", Vector2(108, 516), 25, Color(1, 1, 1, 0.95))
	# serving plate on the right of the board
	c.draw_polygon(_ellipse_pts(Vector2(1006, 522), 128.0, 40.0),
		PackedColorArray([Color(0.16, 0.20, 0.34)]))
	c.draw_polygon(_ellipse_pts(Vector2(1006, 514), 118.0, 36.0),
		PackedColorArray([Color(0.96, 0.95, 0.92)]))
	c.draw_polygon(_ellipse_pts(Vector2(1006, 514), 88.0, 25.0),
		PackedColorArray([Color(0.88, 0.90, 0.94)]))
	if phase == PH_SERVE:
		_draw_dish_icon(c, Vector2(1006, 500), d, 62.0)
		dtext(c, "+%d" % serve_pts, Vector2(1006, 428), 40, accent())
	else:
		# finished slices accumulate on the plate as you cut
		for k in cuts_done:
			var px := 946.0 + float(k % 3) * 60.0
			var py := 500.0 + float(k / 3) * 26.0
			rrect(c, Rect2(px - 26, py - 13, 52, 26), 9, _fish_col(d),
				_fish_col(d).darkened(0.25), 2)
			c.draw_line(Vector2(px - 14, py - 6), Vector2(px + 6, py + 6),
				Color(1, 1, 1, 0.55), 3.5, true)
		dtext(c, "plate", Vector2(1006, 578), 25, Color(1, 1, 1, 0.95))
	if phase == PH_SLICE:
		_draw_slicing(c, d)
	elif phase == PH_FINISH:
		_draw_finishing(c, d)
	# streak + progress line under the tickets
	if streak >= 2:
		dtext(c, "♨ Streak x%d" % streak, Vector2(1010, 344), 31, accent())
	dtext(c, "Served %d / %d" % [served, serve_target], Vector2(150, 344), 29, Color(1, 1, 1, 0.9))
	# shift timer bar
	rrect(c, Rect2(28, 312, 640, 15), 8, Color(0, 0, 0, 0.42))
	rrect(c, Rect2(30, 314, 636.0 * clampf(time_left / 95.0, 0.0, 1.0), 11), 6,
		Color(0.95, 0.40, 0.32) if time_left < 15.0 else accent2())
	# message pill over the noren curtain (clear of tickets, board, hint)
	if msg_t > 0.0 and msg != "":
		rrect(c, Rect2(270, 100, 740, 60), 22, Color(0.08, 0.10, 0.20, 0.88))
		dtext(c, msg, Vector2(640, 131), 30, Color.WHITE)

func _draw_slicing(c: Control, d: int) -> void:
	var fr := _fillet_rect()
	var fc := _fish_col(d)
	# fillet body with fat stripes; cut pieces separate slightly
	rrect(c, Rect2(fr.position + Vector2(0, 8), fr.size), 30, fc.darkened(0.28))
	rrect(c, fr, 30, fc, fc.darkened(0.35), 3)
	for k in 7:
		var sx := fr.position.x + 44.0 + float(k) * 68.0
		c.draw_line(Vector2(sx, fr.position.y + 12), Vector2(sx + 26, fr.position.y + fr.size.y - 12),
			Color(1, 1, 1, 0.38), 7.0, true)
	c.draw_line(fr.position + Vector2(24, 20), fr.position + Vector2(fr.size.x - 24, 20),
		Color(1, 1, 1, 0.35), 5.0, true)
	# remaining guide lines
	for g in guides:
		var gx := fr.position.x + g * fr.size.x
		var near := absf(marker - g) <= 0.028
		var gc := Color(0.45, 1.0, 0.60) if near else Color(1, 1, 1, 0.92)
		c.draw_line(Vector2(gx, fr.position.y - 16), Vector2(gx, fr.position.y + fr.size.y + 16),
			gc, 6.0 if near else 4.0, true)
		c.draw_polygon(PackedVector2Array([Vector2(gx - 11, fr.position.y - 34),
			Vector2(gx + 11, fr.position.y - 34), Vector2(gx, fr.position.y - 18)]),
			PackedColorArray([gc]))
	# the last cut flashes its quality
	if last_cut_x >= 0.0 and knife_anim > 0.0:
		var cx := fr.position.x + last_cut_x * fr.size.x
		var qc: Color = [Color.WHITE, Color(0.95, 0.45, 0.40), Color(1.0, 0.85, 0.40),
			Color(0.45, 1.0, 0.60)][last_cut_q]
		c.draw_line(Vector2(cx, fr.position.y - 8), Vector2(cx, fr.position.y + fr.size.y + 8),
			Color(qc, knife_anim), 7.0, true)
	# sweeping knife
	var kx := fr.position.x + marker * fr.size.x
	var chop := knife_anim * 44.0
	var blade_top := fr.position.y - 78.0 + chop
	c.draw_polygon(PackedVector2Array([Vector2(kx - 7, blade_top), Vector2(kx + 34, blade_top + 8),
		Vector2(kx + 30, fr.position.y - 6 + chop), Vector2(kx - 7, fr.position.y - 2 + chop)]),
		PackedColorArray([Color(0.86, 0.89, 0.93)]))
	c.draw_line(Vector2(kx - 7, blade_top), Vector2(kx - 7, fr.position.y - 2 + chop),
		Color(0.55, 0.58, 0.64), 4.0, true)
	rrect(c, Rect2(kx - 4, blade_top - 50, 26, 54), 11, Color(0.30, 0.20, 0.14),
		Color(0.18, 0.12, 0.08), 2)
	c.draw_line(Vector2(kx, fr.position.y - 2 + chop), Vector2(kx, fr.position.y + fr.size.y + 10),
		Color(accent(), 0.55), 3.0, true)
	dtext(c, "TAP to slice  •  cut %d / %d" % [cuts_done + 1, cuts_needed],
		Vector2(500, 614), 30, Color.WHITE)
	# cut quality pips
	for k in cuts_needed:
		var pip := Vector2(500.0 + (float(k) - float(cuts_needed - 1) * 0.5) * 40.0, 650)
		if k < slice_quality.size():
			var pc: Color = [Color.WHITE, Color(0.95, 0.45, 0.40), Color(1.0, 0.85, 0.40),
				Color(0.45, 1.0, 0.60)][slice_quality[k]]
			c.draw_circle(pip, 12.0, pc)
			if slice_quality[k] == 3:
				c.draw_polygon(star_points(pip, 10, 5), PackedColorArray([Color.WHITE]))
		else:
			c.draw_arc(pip, 12.0, 0, TAU, 20, Color(1, 1, 1, 0.55), 3.0, true)

func _draw_finishing(c: Control, d: int) -> void:
	var fc := _fish_col(d)
	if d == D_MAKI:
		# nori sheet + rice + filling, rolling up with pressure
		var roll := clampf(pressure, 0.0, 1.0)
		rrect(c, Rect2(300, 430, 400, 84), 18, Color(0.10, 0.16, 0.13),
			Color(0.05, 0.08, 0.07), 3)
		rrect(c, Rect2(316, 442, 368, 60), 14, Color(0.98, 0.97, 0.94))
		rrect(c, Rect2(330, 464, 340, 22), 11, fc)
		c.draw_circle(Vector2(340 + roll * 320.0, 472), 40.0 - roll * 8.0, Color(0.10, 0.16, 0.13))
		c.draw_circle(Vector2(340 + roll * 320.0, 472), 29.0 - roll * 6.0, Color(0.98, 0.97, 0.94))
		c.draw_circle(Vector2(340 + roll * 320.0, 472), 14.0, fc)
		# bamboo mat lines
		for k in 9:
			var mx := 316.0 + float(k) * 46.0
			c.draw_line(Vector2(mx, 424), Vector2(mx, 520), Color(0.76, 0.62, 0.38, 0.65), 5.0, true)
		dtext(c, "ROLL IT TIGHT", Vector2(500, 392), 34, Color.WHITE)
	elif d == D_NIGIRI:
		# rice mounds being shaped, fish slices draped on top
		var squash := 1.0 - clampf(pressure, 0.0, 1.0) * 0.35
		for k in 2:
			var cx := 420.0 + float(k) * 170.0
			rrect(c, Rect2(cx - 62, 470 - 44.0 * squash, 124, 62.0 * squash), 26,
				Color(0.98, 0.97, 0.94), Color(0.80, 0.78, 0.72), 3)
			rrect(c, Rect2(cx - 74, 438 - 40.0 * squash, 148, 46), 20, fc, fc.darkened(0.25), 3)
			c.draw_line(Vector2(cx - 44, 448 - 40.0 * squash), Vector2(cx - 8, 472 - 40.0 * squash),
				Color(1, 1, 1, 0.6), 6.0, true)
			c.draw_line(Vector2(cx + 6, 448 - 40.0 * squash), Vector2(cx + 42, 472 - 40.0 * squash),
				Color(1, 1, 1, 0.6), 6.0, true)
		dtext(c, "SHAPE THE RICE", Vector2(500, 392), 34, Color.WHITE)
	else:
		# sashimi fan on the board, garnish dot sweeping above
		for k in 5:
			var cx2 := 340.0 + float(k) * 82.0
			var tilt := (float(k) - 2.0) * 0.13
			var pts := PackedVector2Array()
			for corner in [Vector2(-34, -52), Vector2(34, -52), Vector2(44, 52), Vector2(-44, 52)]:
				var cv: Vector2 = corner
				pts.append(Vector2(cx2, 462) + cv.rotated(tilt))
			c.draw_polygon(pts, PackedColorArray([fc]))
			c.draw_line(Vector2(cx2, 420), Vector2(cx2, 504), Color(1, 1, 1, 0.45), 5.0, true)
		c.draw_circle(Vector2(500, 540), 20.0, accent2().darkened(0.12))
		c.draw_circle(Vector2(552, 544), 16.0, Color(0.98, 0.76, 0.72))
		dtext(c, "GARNISH — TAP CENTRE", Vector2(500, 392), 34, Color.WHITE)
	if d == D_SASHIMI:
		# garnish sweep bar with a centre green
		var bx := 260.0
		var bw := 480.0
		var by := 600.0
		rrect(c, Rect2(bx - 12, by - 14, bw + 24, 58), 18, Color(0.08, 0.10, 0.20, 0.78),
			Color(1, 1, 1, 0.30), 2)
		rrect(c, Rect2(bx, by, bw, 26), 13, Color(1, 1, 1, 0.20))
		rrect(c, Rect2(bx + bw * 0.37, by, bw * 0.26, 26), 10, Color(1.0, 0.82, 0.35))
		rrect(c, Rect2(bx + bw * 0.455, by, bw * 0.09, 26), 10, Color(0.30, 0.92, 0.45))
		var gx := bx + garnish * bw
		c.draw_circle(Vector2(gx, by + 13), 17.0, accent2())
		c.draw_circle(Vector2(gx - 5, by + 7), 5.5, Color.WHITE)
	else:
		# pressure gauge: loose | yellow | GREEN | yellow | squash
		var bx2 := 260.0
		var bw2 := 480.0
		var by2 := 600.0
		rrect(c, Rect2(bx2 - 12, by2 - 14, bw2 + 24, 58), 18, Color(0.08, 0.10, 0.20, 0.78),
			Color(1, 1, 1, 0.30), 2)
		var green_hi := 0.82 - minf(0.10, float(level - 1) * 0.015)
		var zones: Array = [[0.0, 0.42, Color(0.55, 0.62, 0.95)], [0.42, 0.58, Color(1.0, 0.82, 0.35)],
			[0.58, green_hi, Color(0.30, 0.92, 0.45)], [green_hi, 0.93, Color(1.0, 0.82, 0.35)],
			[0.93, 1.0, Color(0.95, 0.32, 0.28)]]
		for z in zones:
			var zx := bx2 + float(z[0]) * bw2
			var zw := (float(z[1]) - float(z[0])) * bw2
			rrect(c, Rect2(zx, by2, zw, 26), 8, z[2])
		dtext(c, "LOOSE", Vector2(bx2 + 60, by2 + 46), 23, Color(0.75, 0.82, 1.0))
		dtext(c, "RELEASE HERE", Vector2(bx2 + bw2 * 0.70, by2 + 46), 20, Color(0.55, 1.0, 0.65))
		dtext(c, "SQUASH", Vector2(bx2 + bw2 - 42, by2 + 46), 22, Color(1.0, 0.6, 0.55))
		var nx := bx2 + clampf(pressure, 0.0, 1.0) * bw2
		c.draw_polygon(PackedVector2Array([Vector2(nx - 12, by2 - 12), Vector2(nx + 12, by2 - 12),
			Vector2(nx, by2 + 2)]), PackedColorArray([Color.WHITE]))
		c.draw_line(Vector2(nx, by2), Vector2(nx, by2 + 26), Color.WHITE, 5.0, true)
		if not holding and pressure <= 0.0:
			dtext(c, "HOLD…", Vector2(500, 572), 30, accent())

func draw_menu_art(c: Control) -> void:
	var center := Vector2(W() * 0.5, H() * 0.365 + sin(time_alive * 2.2) * 6.0)
	c.draw_circle(center, 128.0, Color(accent(), 0.16))
	c.draw_circle(center, 100.0, Color(accent2(), 0.14))
	c.draw_arc(center, 128.0, 0, TAU, 48, Color(1, 1, 1, 0.35), 3.0, true)
	# serving board with nigiri, maki and sashimi
	rrect(c, Rect2(center.x - 168, center.y + 44, 336, 44), 18, Color(0.62, 0.42, 0.25),
		Color(0.42, 0.27, 0.15), 3)
	_draw_dish_icon(c, center + Vector2(-96, 6), D_NIGIRI, 62.0)
	_draw_dish_icon(c, center + Vector2(6, -34), D_MAKI, 58.0)
	_draw_dish_icon(c, center + Vector2(104, 8), D_SASHIMI, 56.0)
	# knife poised above, chopsticks resting on the board
	var kx := center.x + 62.0 + sin(time_alive * 2.4) * 16.0
	c.draw_polygon(PackedVector2Array([Vector2(kx - 6, center.y - 128), Vector2(kx + 30, center.y - 120),
		Vector2(kx + 26, center.y - 52), Vector2(kx - 6, center.y - 48)]),
		PackedColorArray([Color(0.86, 0.89, 0.93)]))
	rrect(c, Rect2(kx - 3, center.y - 182, 24, 56), 10, Color(0.30, 0.20, 0.14))
	c.draw_line(center + Vector2(-150, 96), center + Vector2(60, 74), Color(0.45, 0.28, 0.15), 6.0, true)
	c.draw_line(center + Vector2(-146, 110), center + Vector2(64, 90), Color(0.45, 0.28, 0.15), 6.0, true)
	c.draw_polygon(star_points(center + Vector2(-142, -104), 21, 10),
		PackedColorArray([accent2()]))

func selftest_step(_i: int) -> void:
	match phase:
		PH_SLICE:
			# chop when the knife is about to cross a guide line
			for g in guides:
				var ahead := (g - marker) * marker_dir
				if ahead >= 0.0 and ahead <= _marker_speed() / 30.0:
					press(Vector2(500, 460))
					return
		PH_FINISH:
			if _front_dish() == D_SASHIMI:
				var ahead2 := (0.5 - garnish) * garnish_dir
				if ahead2 >= 0.0 and ahead2 <= 0.85 / 30.0:
					press(Vector2(500, 460))
			elif not holding:
				press(Vector2(500, 460))
			elif pressure >= 0.66:
				release(Vector2(500, 460))
		_:
			pass
