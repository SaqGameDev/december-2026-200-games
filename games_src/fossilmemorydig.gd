# Fossil Memory Dig — layered memory pairs. Every fossil pair is buried
# under two or three layers of dirt. A tap digs exactly one layer: the
# fossil fragment flashes through the thinning dirt, then the dirt
# settles and hides it again — so a pair needs two visits to uncover,
# and only fully uncovered fossils can be matched. A mismatched pair
# gets a layer of loose dirt slid back over it. Digs are budgeted;
# hold a plot to spend a brush and clear all its dirt at once.
extends "res://scripts/core.gd"

var cols: int = 4
var rows: int = 3
var cards: Array = []        # {kind, dirt, dirt_max, up, matched, golden, glimpse, dig_anim}
var first_pick: int = -1
var lock_timer: float = 0.0
var pending_pair: Array = []
var digs_left: int = 40
var digs_total: int = 40
var digs_used: int = 0
var brushes: int = 1
var pairs_found: int = 0
var pairs_total: int = 6
var streak: int = 0
var attempts: int = 0
var cell: float = 150.0
var origin := Vector2.ZERO
var warned_digs: bool = false
# hold-to-brush state
var hold_card: int = -1
var hold_t: float = 0.0
var brushed_card: int = -1
var brush_warned: bool = false
# bot memory of fossils it has actually glimpsed or uncovered
var bot_seen: Array = []
var bot_next_i: int = 26
var bot_brush_done: bool = false

var fossil_names := ["Ammonite", "Trilobite", "Fern", "Fish", "Bone",
	"Footprint", "Shell", "Tooth", "Egg", "Claw", "Beetle", "Leaf",
	"Starfish", "Horn", "Skull"]
var fossil_cols: Array[Color] = [
	Color(0.72, 0.44, 0.22), Color(0.45, 0.38, 0.34), Color(0.30, 0.62, 0.34),
	Color(0.36, 0.58, 0.72), Color(0.92, 0.87, 0.74), Color(0.58, 0.42, 0.28),
	Color(0.90, 0.62, 0.52), Color(0.94, 0.90, 0.80), Color(0.82, 0.72, 0.54),
	Color(0.66, 0.52, 0.36), Color(0.40, 0.34, 0.52), Color(0.42, 0.68, 0.38),
	Color(0.88, 0.52, 0.30), Color(0.78, 0.66, 0.48), Color(0.90, 0.85, 0.72)]
var dirt_cols: Array[Color] = [Color(0.52, 0.36, 0.20), Color(0.62, 0.44, 0.26),
	Color(0.46, 0.31, 0.17)]

func game_config() -> Dictionary:
	return {
		"title": "Fossil Memory Dig",
		"subtitle": "Every pair is buried twice.",
		"howto": "Tap a dig plot to dig one layer of dirt. Each fossil is buried under two or three layers: the first digs only flash a fragment through the thinning dirt before it settles and hides again. Remember what you glimpsed.\n\nOnly fully uncovered fossils can match. Uncover one, then dig its mate clear — but if the pair does not match, loose dirt slides back over both. One pair is golden: match it for a bonus and an extra brush.\n\nDigs are budgeted, so waste none. Hold a plot to spend a brush and clear all of its dirt in one go; you earn a brush every two pairs. Uncover every pair before the digs run out. Deeper boards bury fossils under more dirt.",
		"hint": "Tap to dig one dirt layer",
		"motif": "fossildig",
		"has_levels": true,
		"bg_top": Color(0.35, 0.20, 0.11), "bg_bot": Color(0.19, 0.10, 0.05),
		"accent": Color(1.0, 0.70, 0.28), "accent2": Color(0.55, 0.85, 0.65),
		"panel": Color(0.22, 0.12, 0.06, 0.94),
	}

func _layout() -> void:
	cell = minf(minf((W() - 56.0) / float(cols), (H() - 470.0) / float(rows)), 158.0)
	origin = Vector2((W() - cell * float(cols)) / 2.0,
		222.0 + maxf(0.0, (648.0 - cell * float(rows)) / 2.0))

func _board_bottom() -> float:
	return origin.y + cell * float(rows)

func _popup_y() -> float:
	return _board_bottom() + 150.0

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
	for k in fossil_names.size():
		kinds_avail.append(k)
	kinds_avail.shuffle()
	var kinds: Array = []
	for pi in pairs_total:
		kinds.append(int(kinds_avail[pi]))
		kinds.append(int(kinds_avail[pi]))
	kinds.shuffle()
	var golden_kind := int(kinds_avail[0])
	var deep_p := minf(0.18 + float(level) * 0.04, 0.55)
	cards.clear()
	var total_dirt := 0
	for i in kinds.size():
		var dirt_max := 3 if rng.randf() < deep_p else 2
		total_dirt += dirt_max
		cards.append({"kind": int(kinds[i]), "dirt": dirt_max,
			"dirt_max": dirt_max, "up": false, "matched": false,
			"golden": int(kinds[i]) == golden_kind,
			"glimpse": 0.0, "dig_anim": 0.0})
	digs_total = total_dirt + pairs_total * 2 + 6
	digs_left = digs_total
	digs_used = 0
	brushes = 1
	pairs_found = 0
	streak = 0
	attempts = 0
	first_pick = -1
	pending_pair.clear()
	lock_timer = 0.0
	warned_digs = false
	hold_card = -1
	hold_t = 0.0
	brushed_card = -1
	brush_warned = false
	bot_seen.clear()
	for i in cards.size():
		bot_seen.append(-1)
	bot_next_i = 26
	bot_brush_done = false
	_layout()

func _card_rect(i: int) -> Rect2:
	var x := i % cols
	var y := i / cols
	return Rect2(origin + Vector2(x * cell + 6, y * cell + 6),
		Vector2(cell - 12, cell - 12))

func _card_at(pos: Vector2) -> int:
	for i in cards.size():
		if _card_rect(i).has_point(pos):
			return i
	return -1

func press(pos: Vector2) -> void:
	if lock_timer > 0.0:
		return
	var i := _card_at(pos)
	if i < 0:
		return
	var card: Dictionary = cards[i]
	if bool(card["up"]) or bool(card["matched"]):
		return
	hold_card = i
	hold_t = 0.0
	brush_warned = false

func drag(pos: Vector2, _rel: Vector2) -> void:
	if hold_card >= 0 and brushed_card < 0 and _card_at(pos) != hold_card:
		hold_card = -1
		hold_t = 0.0

func release(pos: Vector2) -> void:
	if brushed_card >= 0:
		brushed_card = -1
		hold_card = -1
		hold_t = 0.0
		return
	if hold_card >= 0:
		var i := hold_card
		hold_card = -1
		hold_t = 0.0
		if _card_at(pos) == i and lock_timer <= 0.0:
			_dig(i, false)

func _dig(i: int, brushed: bool) -> void:
	var card: Dictionary = cards[i]
	if bool(card["up"]) or bool(card["matched"]):
		return
	if not brushed:
		if digs_left <= 0:
			popup(Vector2(W() / 2.0, _popup_y()),
				"No digs left — brush only!", Color(1.0, 0.55, 0.45))
			sfx("fail", 1.3)
			return
		digs_left -= 1
		digs_used += 1
		card["dirt"] = int(card["dirt"]) - 1
	else:
		card["dirt"] = 0
	card["dig_anim"] = 1.0
	var ctr := _card_rect(i).get_center()
	burst(ctr + Vector2(0, -cell * 0.18), Color(0.66, 0.48, 0.28), 14, 190.0)
	add_score(5)
	if int(card["dirt"]) > 0:
		# partial uncover: fragment flashes, then the dirt settles
		card["glimpse"] = 1.25
		sfx("hit", 0.8)
		buzz(14)
		_check_out_of_digs()
		return
	card["up"] = true
	card["glimpse"] = 0.0
	sfx("pop", 1.15)
	buzz(20)
	burst(ctr, Color(0.95, 0.88, 0.70), 12, 170.0)
	if first_pick < 0:
		first_pick = i
		_check_out_of_digs()
		return
	attempts += 1
	var a: Dictionary = cards[first_pick]
	if int(a["kind"]) == int(card["kind"]):
		a["matched"] = true
		card["matched"] = true
		pairs_found += 1
		streak += 1
		var gained := 100 + (streak - 1) * 20
		var note := ""
		if bool(card["golden"]):
			gained += 150
			brushes += 1
			note = "Golden pair! +150, brush earned"
		elif pairs_found % 2 == 0:
			brushes += 1
			note = "Pair matched — brush earned"
		add_score(gained, ctr, accent())
		if note != "":
			popup(Vector2(W() / 2.0, _popup_y()), note, accent())
		burst(ctr, accent(), 20, 270.0)
		burst(_card_rect(first_pick).get_center(), accent(), 20, 270.0)
		sfx("success", 0.95 + float(streak) * 0.06)
		buzz(24)
		first_pick = -1
		if pairs_found >= pairs_total:
			var bonus := digs_left * 10 + brushes * 50
			add_score(bonus)
			game_over(true, "Every fossil uncovered with %d digs to spare." \
				% digs_left)
			return
	else:
		streak = 0
		popup(Vector2(W() / 2.0, _popup_y()),
			"Not a pair — dirt slides back", Color(1.0, 0.62, 0.42))
		sfx("fail", 1.2)
		buzz(40)
		pending_pair = [first_pick, i]
		lock_timer = 0.85
		first_pick = -1

func _check_out_of_digs() -> void:
	if state != ST_PLAYING or pairs_found >= pairs_total:
		return
	if digs_left <= 0 and brushes <= 0 and lock_timer <= 0.0:
		game_over(false, "Out of digs with %d pairs still buried." \
			% (pairs_total - pairs_found))
	elif digs_left <= 4 and digs_left > 0 and not warned_digs:
		warned_digs = true
		popup(Vector2(W() / 2.0, _popup_y()),
			"Only %d digs left!" % digs_left, Color(1.0, 0.55, 0.45))
		sfx("pop", 0.7)

func tick_game(delta: float) -> void:
	for card in cards:
		card["glimpse"] = maxf(0.0, float(card["glimpse"]) - delta)
		card["dig_anim"] = maxf(0.0, float(card["dig_anim"]) - delta * 3.2)
	# hold-to-brush: clears every dirt layer on one plot, no dig spent
	if hold_card >= 0 and brushed_card < 0:
		hold_t += delta
		if hold_t >= 0.35:
			if brushes > 0:
				brushes -= 1
				brushed_card = hold_card
				popup(Vector2(W() / 2.0, _popup_y()),
					"Brushed clear! %d brushes left" % brushes, accent2())
				sfx("merge", 1.25)
				buzz(18)
				_dig(hold_card, true)
			elif not brush_warned:
				brush_warned = true
				popup(Vector2(W() / 2.0, _popup_y()), "No brushes left!",
					Color(1.0, 0.55, 0.45))
				sfx("fail", 1.4)
	if lock_timer > 0.0:
		lock_timer -= delta
		if lock_timer <= 0.0 and pending_pair.size() == 2:
			for idx in pending_pair:
				var card2: Dictionary = cards[int(idx)]
				card2["up"] = false
				# loose dirt slides back: one layer returns
				card2["dirt"] = mini(int(card2["dirt_max"]),
					int(card2["dirt"]) + 1)
				card2["dig_anim"] = 0.7
			pending_pair.clear()
			_check_out_of_digs()

func hud_text() -> String:
	return "Pairs %d/%d" % [pairs_found, pairs_total]

# ---------------------------------------------------------------- drawing
func _draw_fossil(c: Control, center: Vector2, kind: int, r: float) -> void:
	var colr: Color = fossil_cols[kind]
	var dark := Color(0.30, 0.20, 0.12)
	match kind:
		0: # ammonite: spiral shell with ribs
			var pts := PackedVector2Array()
			for s in 41:
				var t := float(s) / 40.0
				var a := t * TAU * 2.2
				var rad := r * (0.12 + t * 0.82)
				pts.append(center + Vector2(cos(a), sin(a)) * rad)
			c.draw_polyline(pts, colr, r * 0.30, true)
			c.draw_polyline(pts, colr.lightened(0.25), r * 0.13, true)
			for k in 7:
				var a2 := float(k) * TAU / 7.0
				c.draw_line(center + Vector2(cos(a2), sin(a2)) * r * 0.55,
					center + Vector2(cos(a2), sin(a2)) * r * 0.98, dark, 3.5, true)
			c.draw_circle(center, r * 0.16, dark)
		1: # trilobite: segmented oval, head shield
			var pts := PackedVector2Array()
			for s in 21:
				var t := float(s) / 20.0 * TAU
				pts.append(center + Vector2(sin(t) * r * 0.62,
					-cos(t) * r * 0.95))
			c.draw_polygon(pts, PackedColorArray([colr]))
			for k in 5:
				var fy := -r * 0.55 + float(k) * r * 0.30
				var fw := r * 0.58 * sqrt(maxf(0.1, 1.0 - pow(fy / r, 2.0)))
				c.draw_line(center + Vector2(-fw, fy), center + Vector2(fw, fy),
					colr.darkened(0.35), 4.0, true)
			c.draw_line(center + Vector2(0, -r * 0.9),
				center + Vector2(0, r * 0.9), colr.darkened(0.3), 4.0, true)
			c.draw_circle(center + Vector2(-r * 0.24, -r * 0.68), r * 0.10, dark)
			c.draw_circle(center + Vector2(r * 0.24, -r * 0.68), r * 0.10, dark)
		2: # fern frond
			c.draw_line(center + Vector2(0, r * 0.95),
				center + Vector2(0, -r * 0.95), colr.darkened(0.2), 5.0, true)
			for k in 6:
				var fy := r * 0.75 - float(k) * r * 0.30
				var fl := r * (0.78 - float(k) * 0.10)
				c.draw_line(Vector2(center.x, center.y + fy),
					Vector2(center.x - fl, center.y + fy - r * 0.34), colr, 6.0, true)
				c.draw_line(Vector2(center.x, center.y + fy),
					Vector2(center.x + fl, center.y + fy - r * 0.34), colr, 6.0, true)
		3: # fish skeleton
			c.draw_line(center + Vector2(-r * 0.85, 0),
				center + Vector2(r * 0.55, 0), colr, 6.0, true)
			for k in 5:
				var fx := -r * 0.55 + float(k) * r * 0.26
				var fl := r * (0.52 - absf(float(k) - 2.0) * 0.09)
				c.draw_line(Vector2(center.x + fx, center.y),
					Vector2(center.x + fx - r * 0.16, center.y - fl), colr, 4.5, true)
				c.draw_line(Vector2(center.x + fx, center.y),
					Vector2(center.x + fx - r * 0.16, center.y + fl), colr, 4.5, true)
			c.draw_polygon(PackedVector2Array([
				center + Vector2(r * 0.5, 0), center + Vector2(r * 0.95, -r * 0.5),
				center + Vector2(r * 0.95, r * 0.5)]),
				PackedColorArray([colr]))
			c.draw_circle(center + Vector2(-r * 0.72, -r * 0.14), r * 0.11, dark)
		4: # bone
			var dir := Vector2(0.72, -0.70).normalized()
			var side := Vector2(-dir.y, dir.x)
			c.draw_line(center - dir * r * 0.62, center + dir * r * 0.62,
				colr, r * 0.34, true)
			for e in [-1.0, 1.0]:
				var ep: Vector2 = center + dir * r * 0.72 * float(e)
				c.draw_circle(ep + side * r * 0.20, r * 0.26, colr)
				c.draw_circle(ep - side * r * 0.20, r * 0.26, colr)
			c.draw_line(center - dir * r * 0.4, center + dir * r * 0.4,
				colr.darkened(0.18), 4.0, true)
		5: # three-toed footprint
			_ellipse(c, center + Vector2(0, r * 0.42), r * 0.42, r * 0.5, colr)
			for k in 3:
				var a := -PI / 2.0 + (float(k) - 1.0) * 0.62
				var tp := center + Vector2(cos(a), sin(a)) * r * 0.72
				_ellipse(c, tp, r * 0.20, r * 0.34, colr)
		6: # scallop shell
			var pts := PackedVector2Array()
			pts.append(center + Vector2(0, r * 0.85))
			for s in 17:
				var a := PI + PI * float(s) / 16.0
				pts.append(center + Vector2(cos(a) * r * 0.95,
					r * 0.25 + sin(a) * r * 0.95))
			c.draw_polygon(pts, PackedColorArray([colr]))
			for k in 6:
				var a2 := PI + PI * float(k) / 5.0
				c.draw_line(center + Vector2(0, r * 0.8),
					center + Vector2(cos(a2) * r * 0.92,
					r * 0.25 + sin(a2) * r * 0.92), colr.darkened(0.3), 4.0, true)
			c.draw_circle(center + Vector2(0, r * 0.8), r * 0.14,
				colr.darkened(0.35))
		7: # curved tooth
			var pts := PackedVector2Array()
			for s in 13:
				var t := float(s) / 12.0
				pts.append(center + Vector2(lerpf(-r * 0.55, r * 0.30, t) \
					+ sin(t * PI) * r * 0.22, lerpf(-r * 0.85, r * 0.95, t)))
			for s in range(12, -1, -1):
				var t := float(s) / 12.0
				pts.append(center + Vector2(lerpf(r * 0.55, r * 0.30, t) \
					+ sin(t * PI) * r * 0.10, lerpf(-r * 0.85, r * 0.95, t)))
			c.draw_polygon(pts, PackedColorArray([colr]))
			rrect(c, Rect2(center.x - r * 0.58, center.y - r * 0.95,
				r * 1.16, r * 0.30), int(r * 0.12), colr.darkened(0.22))
		8: # speckled egg in a nest scrape
			var pts := PackedVector2Array()
			for s in 21:
				var t := float(s) / 20.0 * TAU
				pts.append(center + Vector2(sin(t) * r * 0.62,
					-cos(t) * r * (0.92 if cos(t) > 0.0 else 0.78)))
			c.draw_polygon(pts, PackedColorArray([colr]))
			for p in [Vector2(-0.3, -0.35), Vector2(0.25, -0.1),
					Vector2(-0.12, 0.3), Vector2(0.34, 0.42), Vector2(0.02, -0.62)]:
				c.draw_circle(center + p * r, r * 0.11, colr.darkened(0.28))
			c.draw_arc(center + Vector2(0, r * 0.55), r * 0.78, 0.25, PI - 0.25,
				20, dark, 6.0, true)
		9: # claw
			var pts := PackedVector2Array()
			for s in 13:
				var t := float(s) / 12.0
				var a := lerpf(-2.5, 0.55, t)
				pts.append(center + Vector2(cos(a), sin(a)) \
					* r * (0.95 - t * 0.18))
			for s in range(12, -1, -1):
				var t := float(s) / 12.0
				var a := lerpf(-2.5, 0.55, t)
				pts.append(center + Vector2(cos(a), sin(a)) \
					* r * (0.58 - t * 0.30))
			c.draw_polygon(pts, PackedColorArray([colr]))
			c.draw_circle(center + Vector2(cos(-2.5), sin(-2.5)) * r * 0.76,
				r * 0.20, colr.darkened(0.2))
		10: # beetle in amber-dark stone
			_ellipse(c, center + Vector2(0, r * 0.12), r * 0.58, r * 0.78, colr)
			c.draw_circle(center + Vector2(0, -r * 0.72), r * 0.30,
				colr.darkened(0.15))
			c.draw_line(center + Vector2(0, -r * 0.45),
				center + Vector2(0, r * 0.85), colr.darkened(0.4), 4.5, true)
			for k in 3:
				var fy := -r * 0.25 + float(k) * r * 0.42
				c.draw_line(Vector2(center.x - r * 0.5, center.y + fy),
					Vector2(center.x - r * 0.92, center.y + fy + r * 0.22),
					colr.darkened(0.25), 5.0, true)
				c.draw_line(Vector2(center.x + r * 0.5, center.y + fy),
					Vector2(center.x + r * 0.92, center.y + fy + r * 0.22),
					colr.darkened(0.25), 5.0, true)
			c.draw_line(center + Vector2(-r * 0.14, -r * 0.92),
				center + Vector2(-r * 0.48, -r * 1.08), colr.darkened(0.25), 4.0, true)
			c.draw_line(center + Vector2(r * 0.14, -r * 0.92),
				center + Vector2(r * 0.48, -r * 1.08), colr.darkened(0.25), 4.0, true)
		11: # broad leaf with veins
			var pts := PackedVector2Array()
			for s in 13:
				var t := float(s) / 12.0
				pts.append(center + Vector2(sin(t * PI) * r * 0.62,
					lerpf(-r * 0.95, r * 0.85, t)))
			for s in range(12, -1, -1):
				var t := float(s) / 12.0
				pts.append(center + Vector2(-sin(t * PI) * r * 0.62,
					lerpf(-r * 0.95, r * 0.85, t)))
			c.draw_polygon(pts, PackedColorArray([colr]))
			c.draw_line(center + Vector2(0, -r * 0.92),
				center + Vector2(0, r * 0.98), colr.darkened(0.35), 4.5, true)
			for k in 4:
				var fy := -r * 0.55 + float(k) * r * 0.38
				c.draw_line(Vector2(center.x, center.y + fy),
					Vector2(center.x + r * 0.42, center.y + fy - r * 0.2),
					colr.darkened(0.3), 3.5, true)
				c.draw_line(Vector2(center.x, center.y + fy),
					Vector2(center.x - r * 0.42, center.y + fy - r * 0.2),
					colr.darkened(0.3), 3.5, true)
		12: # starfish
			var pts := PackedVector2Array()
			for k in 10:
				var a := -PI / 2.0 + float(k) * TAU / 10.0
				var rad := r * (0.98 if k % 2 == 0 else 0.48)
				pts.append(center + Vector2(cos(a), sin(a)) * rad)
			c.draw_polygon(pts, PackedColorArray([colr]))
			c.draw_circle(center, r * 0.20, colr.lightened(0.2))
			for k in 5:
				var a2 := -PI / 2.0 + float(k) * TAU / 5.0
				c.draw_circle(center + Vector2(cos(a2), sin(a2)) * r * 0.62,
					r * 0.09, colr.lightened(0.25))
		13: # spiral horn
			var pts := PackedVector2Array()
			for s in 25:
				var t := float(s) / 24.0
				var a := lerpf(-2.7, 0.9, t)
				pts.append(center + Vector2(cos(a), sin(a)) \
					* r * (0.30 + t * 0.68))
			c.draw_polyline(pts, colr, r * 0.34, true)
			for k in 6:
				var t2 := float(k) / 5.0
				var a3 := lerpf(-2.7, 0.9, t2)
				var p := center + Vector2(cos(a3), sin(a3)) \
					* r * (0.30 + t2 * 0.68)
				c.draw_circle(p, r * 0.07, colr.darkened(0.3))
		_: # skull
			_ellipse(c, center + Vector2(0, -r * 0.18), r * 0.72, r * 0.66, colr)
			rrect(c, Rect2(center.x - r * 0.42, center.y + r * 0.30,
				r * 0.84, r * 0.52), int(r * 0.16), colr)
			c.draw_circle(center + Vector2(-r * 0.32, -r * 0.18), r * 0.20, dark)
			c.draw_circle(center + Vector2(r * 0.32, -r * 0.18), r * 0.20, dark)
			c.draw_polygon(PackedVector2Array([
				center + Vector2(0, -r * 0.02), center + Vector2(-r * 0.13, r * 0.26),
				center + Vector2(r * 0.13, r * 0.26)]),
				PackedColorArray([dark]))
			for k in 4:
				var fx := -r * 0.30 + float(k) * r * 0.20
				c.draw_line(Vector2(center.x + fx, center.y + r * 0.48),
					Vector2(center.x + fx, center.y + r * 0.78),
					colr.darkened(0.35), 3.5, true)

func _ellipse(c: Control, center: Vector2, rx: float, ry: float, colr: Color) -> void:
	var pts := PackedVector2Array()
	for i in 24:
		var a := TAU * float(i) / 24.0
		pts.append(center + Vector2(cos(a) * rx, sin(a) * ry))
	c.draw_polygon(pts, PackedColorArray([colr]))

func _draw_plot(c: Control, rect: Rect2, i: int) -> void:
	var card: Dictionary = cards[i]
	var kind := int(card["kind"])
	var dirt := int(card["dirt"])
	var dirt_max := int(card["dirt_max"])
	var ctr := rect.get_center()
	var pop := 1.0 + float(card["dig_anim"]) * 0.05
	var r2 := Rect2(ctr - rect.size * pop / 2.0, rect.size * pop)
	# plot shadow + wooden frame
	rrect(c, Rect2(r2.position + Vector2(0, 7), r2.size), 16,
		Color(0, 0, 0, 0.30))
	var border := Color(0.40, 0.26, 0.14)
	if bool(card["matched"]):
		border = accent()
	elif bool(card["up"]):
		border = Color(1, 1, 1, 0.9)
	elif hold_card == i:
		border = accent2()
	if bool(card["up"]) or bool(card["matched"]):
		# uncovered stone slab with the fossil
		var slab := Color(0.93, 0.86, 0.70)
		if bool(card["golden"]):
			slab = Color(0.98, 0.82, 0.42)
		rrect(c, r2, 16, slab, border, 4)
		for k in 4:
			var px := r2.position.x + r2.size.x * (0.16 + float(k) * 0.23)
			c.draw_circle(Vector2(px, r2.position.y + r2.size.y * 0.12),
				4.0, Color(0.70, 0.60, 0.44, 0.7))
		_draw_fossil(c, ctr + Vector2(0, -cell * 0.06), kind, cell * 0.30)
		var pill_w := float(fossil_names[kind].length()) * 13.5 + 24.0
		rrect(c, Rect2(ctr.x - pill_w / 2.0,
			r2.position.y + r2.size.y - 32.0, pill_w, 30.0), 15,
			Color(0.30, 0.19, 0.10, 0.92))
		dtext(c, fossil_names[kind],
			Vector2(ctr.x, r2.position.y + r2.size.y - 17.0), 23,
			Color(1.0, 0.92, 0.76))
		if bool(card["matched"]):
			c.draw_polygon(star_points(Vector2(r2.position.x + r2.size.x - 17.0,
				r2.position.y + 17.0), 15, 7), PackedColorArray([accent()]))
	else:
		# buried plot: dirt strata, one band per remaining layer
		var base_dirt: Color = dirt_cols[i % dirt_cols.size()]
		rrect(c, r2, 16, base_dirt, border, 4)
		var glimpse := float(card["glimpse"])
		if glimpse > 0.0:
			# fragment showing through the thinning dirt
			var alpha := clampf(glimpse / 0.45, 0.0, 1.0)
			rrect(c, Rect2(r2.position + Vector2(5, 5),
				r2.size - Vector2(10, 10)), 13,
				Color(0.93, 0.86, 0.70, alpha * 0.92))
			_draw_fossil(c, ctr + Vector2(0, -cell * 0.04), kind, cell * 0.30)
			# dirt still covers the lower part, jagged edge
			var cover := float(dirt) / float(dirt_max)
			var cover_y := r2.position.y + r2.size.y * (1.0 - cover * 0.72)
			var pts := PackedVector2Array()
			pts.append(Vector2(r2.position.x + 4.0, r2.position.y + r2.size.y - 4.0))
			for s in 7:
				var t := float(s) / 6.0
				pts.append(Vector2(r2.position.x + 4.0 \
					+ t * (r2.size.x - 8.0),
					cover_y + float((i * 3 + s * 7) % 3 - 1) * 7.0))
			pts.append(Vector2(r2.position.x + r2.size.x - 4.0,
				r2.position.y + r2.size.y - 4.0))
			c.draw_polygon(pts, PackedColorArray([
				Color(base_dirt.darkened(0.08), alpha)]))
		# strata bands + pebbles
		for band in dirt:
			var by := r2.position.y + r2.size.y \
				* (0.30 + 0.24 * float(band))
			if by < r2.position.y + r2.size.y - 14.0:
				c.draw_line(Vector2(r2.position.x + 12.0, by),
					Vector2(r2.position.x + r2.size.x - 12.0, by),
					Color(0, 0, 0, 0.22), 5.0, true)
				c.draw_line(Vector2(r2.position.x + 12.0, by + 5.0),
					Vector2(r2.position.x + r2.size.x - 12.0, by + 5.0),
					Color(1, 1, 1, 0.10), 3.0, true)
		for k in 5:
			var px := r2.position.x + r2.size.x \
				* (0.18 + float((i * 7 + k * 13) % 60) / 90.0)
			var py := r2.position.y + r2.size.y \
				* (0.20 + float((i * 5 + k * 17) % 55) / 80.0)
			c.draw_circle(Vector2(px, py), 4.5 + float(k % 3) * 1.6,
				Color(0.78, 0.66, 0.50, 0.75))
		# cracks once digging has started
		if dirt < dirt_max:
			var crack_col := Color(0.24, 0.15, 0.08, 0.8)
			for k in 3:
				var sx := ctr.x + (float(k) - 1.0) * cell * 0.22
				var pts2 := PackedVector2Array()
				for s in 4:
					pts2.append(Vector2(sx + float((i + k + s * 5) % 3 - 1) * 8.0,
						r2.position.y + 16.0 + float(s) * cell * 0.16))
				c.draw_polyline(pts2, crack_col, 3.0, true)
		# little survey flag on untouched plots
		if dirt == dirt_max:
			var fp := Vector2(r2.position.x + r2.size.x - 24.0,
				r2.position.y + 12.0)
			c.draw_line(fp, fp + Vector2(0, 30), Color(0.92, 0.90, 0.84), 4.0, true)
			c.draw_polygon(PackedVector2Array([fp,
				fp + Vector2(-24, 8), fp + Vector2(0, 17)]),
				PackedColorArray([Color(0.90, 0.34, 0.26)]))
		# dirt-layer pips: filled = layers still to dig
		for p in dirt_max:
			var pp := Vector2(r2.position.x + 20.0 + float(p) * 24.0,
				r2.position.y + 20.0)
			if p < dirt:
				c.draw_circle(pp, 8.0, Color(0.98, 0.80, 0.46))
				c.draw_arc(pp, 8.0, 0, TAU, 16, Color(0.30, 0.19, 0.10), 2.5, true)
			else:
				c.draw_arc(pp, 8.0, 0, TAU, 16, Color(1, 1, 1, 0.55), 2.5, true)
	# hold-to-brush progress ring
	if hold_card == i and brushed_card < 0 and hold_t > 0.02:
		c.draw_arc(ctr, rect.size.x * 0.47, -PI / 2.0,
			-PI / 2.0 + TAU * clampf(hold_t / 0.35, 0.0, 1.0), 36,
			accent2(), 7.0, true)

func _draw_site(c: Control) -> void:
	var w := W()
	var h := H()
	# low sun + distant mesa with rock strata
	c.draw_circle(Vector2(96, 300), 56.0, Color(1.0, 0.72, 0.34, 0.25))
	c.draw_circle(Vector2(96, 300), 38.0, Color(1.0, 0.78, 0.42, 0.95))
	var mesa := PackedVector2Array([Vector2(-30, 1010), Vector2(60, 860),
		Vector2(300, 860), Vector2(380, 1010)])
	c.draw_polygon(mesa, PackedColorArray([Color(0.48, 0.28, 0.16, 0.85)]))
	var mesa2 := PackedVector2Array([Vector2(w - 390, 1020),
		Vector2(w - 300, 890), Vector2(w - 70, 890), Vector2(w + 30, 1020)])
	c.draw_polygon(mesa2, PackedColorArray([Color(0.42, 0.24, 0.14, 0.85)]))
	for spec in [[0.0, 900.0, 350.0], [0.0, 950.0, 370.0],
			[w - 360.0, 930.0, w], [w - 380.0, 978.0, w]]:
		c.draw_line(Vector2(float(spec[0]), float(spec[1])),
			Vector2(float(spec[2]), float(spec[1])),
			Color(0.92, 0.72, 0.48, 0.35), 7.0, true)
	# ground with exposed strata at the bottom
	c.draw_rect(Rect2(0, h - 150.0, w, 150), Color(0.44, 0.29, 0.16))
	var strata_cols: Array[Color] = [Color(0.58, 0.38, 0.20),
		Color(0.70, 0.50, 0.30), Color(0.50, 0.33, 0.18),
		Color(0.76, 0.58, 0.36)]
	for band in 4:
		var by := h - 150.0 + float(band) * 38.0
		c.draw_rect(Rect2(0, by, w, 38), strata_cols[band])
		for k in 7:
			var px := 40.0 + float((k * 97 + band * 53) % 640)
			c.draw_circle(Vector2(px, by + 19.0), 5.0,
				Color(0.30, 0.20, 0.11, 0.6))
	# a half-buried bone in the front strata
	_draw_fossil(c, Vector2(120, h - 62.0), 4, 34.0)
	_draw_fossil(c, Vector2(w - 116.0, h - 96.0), 0, 30.0)
	# dig-site dressing: tent, crates, wheelbarrow, shovel
	var tent := Vector2(78.0, h - 150.0)
	c.draw_polygon(PackedVector2Array([tent + Vector2(-62, 0),
		tent + Vector2(62, 0), tent + Vector2(0, -92)]),
		PackedColorArray([Color(0.82, 0.70, 0.48)]))
	c.draw_polygon(PackedVector2Array([tent + Vector2(-26, 0),
		tent + Vector2(26, 0), tent + Vector2(0, -58)]),
		PackedColorArray([Color(0.34, 0.22, 0.12)]))
	c.draw_line(tent + Vector2(0, -92), tent + Vector2(0, -118),
		Color(0.45, 0.30, 0.16), 5.0, true)
	c.draw_polygon(PackedVector2Array([tent + Vector2(0, -118),
		tent + Vector2(36, -108), tent + Vector2(0, -98)]),
		PackedColorArray([accent2()]))
	for spec2 in [[w - 150.0, 0.0], [w - 150.0, -52.0], [w - 92.0, 0.0]]:
		var cr := Rect2(float(spec2[0]), h - 202.0 + float(spec2[1]), 54, 52)
		rrect(c, cr, 7, Color(0.62, 0.44, 0.26), Color(0.40, 0.27, 0.15), 3)
		c.draw_line(cr.position, cr.position + cr.size,
			Color(0.40, 0.27, 0.15), 3.5, true)
		c.draw_line(cr.position + Vector2(cr.size.x, 0),
			cr.position + Vector2(0, cr.size.y), Color(0.40, 0.27, 0.15), 3.5, true)
	# string grid over the board, survey style
	var bl := _board_bottom()
	for gx_i in cols + 1:
		var gx := origin.x + float(gx_i) * cell
		c.draw_line(Vector2(gx, origin.y - 8.0), Vector2(gx, bl + 8.0),
			Color(1, 1, 1, 0.14), 2.5, true)
	for gy_i in rows + 1:
		var gy := origin.y + float(gy_i) * cell
		c.draw_line(Vector2(origin.x - 8.0, gy),
			Vector2(origin.x + cell * float(cols) + 8.0, gy),
			Color(1, 1, 1, 0.14), 2.5, true)

func _draw_panel(c: Control) -> void:
	var w := W()
	rrect(c, Rect2(28, 98, w - 56, 92), 24, panel_col(),
		Color(1, 1, 1, 0.20), 2)
	dtext(c, "Digs %d" % digs_left, Vector2(140, 130), 31,
		Color(1.0, 0.52, 0.42) if digs_left <= 4 else ink())
	var frac := clampf(float(digs_left) / float(maxi(digs_total, 1)), 0.0, 1.0)
	rrect(c, Rect2(52, 146, 290, 17), 8, Color(0, 0, 0, 0.45))
	if frac > 0.01:
		rrect(c, Rect2(52, 146, 290.0 * frac, 17), 8,
			Color(0.95, 0.40, 0.32) if digs_left <= 4 else accent())
	# brushes: little brush icons + count
	dtext(c, "Brushes", Vector2(452, 130), 28, ink())
	for i in 5:
		var bx := 552.0 + float(i) * 30.0
		var bcol := accent2() if i < brushes else Color(1, 1, 1, 0.18)
		c.draw_line(Vector2(bx + 8.0, 108.0), Vector2(bx, 132.0),
			Color(0.62, 0.44, 0.26) if i < brushes else Color(1, 1, 1, 0.18), 6.0, true)
		c.draw_polygon(PackedVector2Array([Vector2(bx - 8.0, 132.0),
			Vector2(bx + 8.0, 132.0), Vector2(bx + 3.0, 152.0),
			Vector2(bx - 3.0, 152.0)]), PackedColorArray([bcol]))
	dtext(c, "Dug %d" % digs_used, Vector2(140, 172), 24,
		Color(1, 1, 1, 0.8), false)
	dtext(c, "Streak x%d" % maxi(streak, 1), Vector2(560, 172), 24,
		accent() if streak >= 2 else Color(1, 1, 1, 0.7), false)

func draw_game(c: Control) -> void:
	_layout()
	_draw_site(c)
	_draw_panel(c)
	var msg := "Dig a layer — remember the fragment"
	if first_pick >= 0:
		msg = "Now dig its mate fully clear"
	elif digs_left <= 0:
		msg = "Hold a plot to brush it clear"
	dtext(c, msg, Vector2(W() / 2.0, _board_bottom() + 42.0), 29,
		Color(1, 1, 1, 0.88), false)
	for i in cards.size():
		_draw_plot(c, _card_rect(i), i)

func draw_menu_art(c: Control) -> void:
	var center := Vector2(W() * 0.5, H() * 0.365)
	var bob := sin(time_alive * 1.9) * 6.0
	c.draw_circle(center + Vector2(0, 8), 156.0, Color(accent(), 0.14))
	c.draw_circle(center + Vector2(0, 8), 124.0, Color(accent2(), 0.12))
	# dirt mound cross-section with strata
	var mound := PackedVector2Array()
	for s in 17:
		var t := float(s) / 16.0
		mound.append(center + Vector2(lerpf(-190.0, 190.0, t),
			128.0 + bob - sin(t * PI) * 150.0))
	mound.append(center + Vector2(190, 140 + bob))
	mound.append(center + Vector2(-190, 140 + bob))
	c.draw_polygon(mound, PackedColorArray([Color(0.52, 0.36, 0.20)]))
	for band in 3:
		var by := center.y + 34.0 + float(band) * 38.0 + bob
		var half_w := 168.0 - float(band) * 22.0
		c.draw_line(center + Vector2(-half_w, by - center.y),
			center + Vector2(half_w, by - center.y),
			Color(0, 0, 0, 0.22), 6.0, true)
	# ammonite half-uncovered in the mound, bone beside it
	_draw_fossil(c, center + Vector2(-58, 30 + bob), 0, 62.0)
	var cover := PackedVector2Array([
		center + Vector2(-140, 140 + bob), center + Vector2(-128, 58 + bob),
		center + Vector2(-84, 44 + bob), center + Vector2(-30, 62 + bob),
		center + Vector2(24, 48 + bob), center + Vector2(24, 140 + bob)])
	c.draw_polygon(cover, PackedColorArray([Color(0.46, 0.31, 0.17)]))
	_draw_fossil(c, center + Vector2(96, 66 + bob), 4, 44.0)
	# shovel stuck in the mound
	var sh := center + Vector2(128, -64 + bob)
	c.draw_line(sh, sh + Vector2(-34, 84), Color(0.62, 0.44, 0.26), 11.0, true)
	c.draw_arc(sh + Vector2(6, -14), 17.0, 0, TAU, 20,
		Color(0.62, 0.44, 0.26), 8.0, true)
	c.draw_polygon(PackedVector2Array([sh + Vector2(-52, 78),
		sh + Vector2(-16, 92), sh + Vector2(-30, 132),
		sh + Vector2(-58, 116)]),
		PackedColorArray([Color(0.62, 0.68, 0.76)]))
	# brush resting on the ground + survey flags
	var br := center + Vector2(-138, 118 + bob)
	c.draw_line(br, br + Vector2(64, -16), Color(0.62, 0.44, 0.26), 12.0, true)
	c.draw_polygon(PackedVector2Array([br + Vector2(58, -26),
		br + Vector2(84, -12), br + Vector2(66, 6), br + Vector2(48, -4)]),
		PackedColorArray([accent2()]))
	for spec in [[-168.0, -6.0], [168.0, 22.0]]:
		var fp := center + Vector2(float(spec[0]), float(spec[1]) + bob)
		c.draw_line(fp, fp + Vector2(0, 44), Color(0.92, 0.90, 0.84), 5.0, true)
		c.draw_polygon(PackedVector2Array([fp, fp + Vector2(38, 10),
			fp + Vector2(0, 22)]),
			PackedColorArray([Color(0.90, 0.34, 0.26)]))
	# sun + sparkles
	c.draw_circle(center + Vector2(-162, -118 + bob), 34.0,
		Color(1.0, 0.78, 0.42))
	c.draw_polygon(star_points(center + Vector2(160, -104 + bob), 19, 9),
		PackedColorArray([accent()]))

func _bot_tap(i: int) -> void:
	var pos := _card_rect(i).get_center()
	press(pos)
	release(pos)

func _bot_diggable(i: int) -> bool:
	return not bool(cards[i]["matched"]) and not bool(cards[i]["up"])

func selftest_step(i: int) -> void:
	# remember every fossil actually glimpsed or uncovered
	for idx in cards.size():
		if float(cards[idx]["glimpse"]) > 0.0 or bool(cards[idx]["up"]) \
				or bool(cards[idx]["matched"]):
			bot_seen[idx] = int(cards[idx]["kind"])
	# opening move: hold-brush the first plot (shows the brush in shot 1)
	if not bot_brush_done:
		if i == 0:
			press(_card_rect(0).get_center())
		elif i >= 13:
			release(_card_rect(0).get_center())
			bot_brush_done = true
			bot_next_i = i + 6
		return
	if lock_timer > 0.0 or i < bot_next_i:
		return
	bot_next_i = i + 6
	if first_pick >= 0:
		var want := int(cards[first_pick]["kind"])
		# dig the remembered mate clear, one layer per visit
		for b in cards.size():
			if b != first_pick and _bot_diggable(b) \
					and int(bot_seen[b]) == want:
				_bot_tap(b)
				return
		# otherwise glimpse an unknown plot, deep dirt first (safe peek)
		for b in cards.size():
			if b != first_pick and _bot_diggable(b) \
					and int(bot_seen[b]) < 0 and int(cards[b]["dirt"]) >= 2:
				_bot_tap(b)
				return
		for b in cards.size():
			if b != first_pick and _bot_diggable(b) \
					and int(bot_seen[b]) < 0:
				_bot_tap(b)
				return
		for b in cards.size():
			if b != first_pick and _bot_diggable(b):
				_bot_tap(b)
				return
	else:
		# start on a remembered pair, shallowest plot first
		var best_a := -1
		var best_dirt := 99
		for a in cards.size():
			if not _bot_diggable(a) or int(bot_seen[a]) < 0:
				continue
			for b in cards.size():
				if b != a and _bot_diggable(b) \
						and int(bot_seen[b]) == int(bot_seen[a]) \
						and int(cards[a]["dirt"]) < best_dirt:
					best_a = a
					best_dirt = int(cards[a]["dirt"])
		if best_a >= 0:
			_bot_tap(best_a)
			return
		# explore: glimpse unknown plots, deep dirt first
		for a in cards.size():
			if _bot_diggable(a) and int(bot_seen[a]) < 0 \
					and int(cards[a]["dirt"]) >= 2:
				_bot_tap(a)
				return
		for a in cards.size():
			if _bot_diggable(a) and int(bot_seen[a]) < 0:
				_bot_tap(a)
				return
		for a in cards.size():
			if _bot_diggable(a):
				_bot_tap(a)
				return
