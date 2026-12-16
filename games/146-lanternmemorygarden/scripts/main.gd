# Lantern Memory Garden — memory pairs with a lantern-light twist.
# Flip two garden tiles to find matching lanterns. A matched pair
# stays lit for the rest of the round, and its light spills onto the
# tiles beside it: face-down neighbours of a lit lantern show the
# dark silhouette of the lantern hidden there — the shape only, not
# its colour or name. Every match lights more of the garden, so the
# board gets easier to read as you play. Moves are limited.
extends "res://scripts/core.gd"

var cols: int = 4
var rows: int = 3
var cards: Array = []        # {kind, up, matched, flip, lit_assist, seed}
var first_pick: int = -1
var lock_timer: float = 0.0
var pending_pair: Array = []
var moves_left: int = 13
var moves_total: int = 13
var pairs_found: int = 0
var pairs_total: int = 6
var streak: int = 0
var attempts: int = 0
var cell: float = 160.0
var origin := Vector2.ZERO
var lose_t: float = 0.0
var warned_moves: bool = false
var lit_announced: bool = false
var fireflies: Array = []    # {p, ph, r}
# bot memory: kinds seen face-up or read as silhouettes in lit tiles
var bot_seen: Array = []
var bot_order: Array = []
var bot_next_i: int = 6

var kind_names := ["Round", "Star", "Diamond", "Crescent", "Teardrop",
	"Hexagon", "Flower", "Fish", "Butterfly", "Leaf", "Bell", "Oval",
	"Heart", "Square", "Triangle"]
var kind_cols: Array[Color] = [
	Color(0.98, 0.62, 0.25), Color(0.99, 0.85, 0.30),
	Color(0.45, 0.80, 0.98), Color(0.98, 0.92, 0.70),
	Color(0.45, 0.88, 0.78), Color(0.72, 0.55, 0.98),
	Color(0.98, 0.55, 0.75), Color(0.40, 0.70, 0.98),
	Color(0.98, 0.60, 0.45), Color(0.50, 0.88, 0.45),
	Color(0.98, 0.75, 0.35), Color(0.85, 0.55, 0.98),
	Color(0.98, 0.42, 0.52), Color(0.55, 0.85, 0.60),
	Color(0.98, 0.68, 0.40)]

func game_config() -> Dictionary:
	return {
		"title": "Lantern Memory Garden",
		"subtitle": "Matched lanterns light the garden.",
		"howto": "Tap two garden tiles to flip them over. If the lanterns match, the pair stays lit for the rest of the round. If they do not match, they flip back — remember where they were.\n\nLit lanterns spill light onto the tiles beside them. A face-down tile next to a lit lantern shows the dark silhouette of the lantern hidden there: the shape only, not its colour or name. Every match lights more of the garden, so the board gets easier to read as you go. Matching a pair you read by silhouette earns a lantern-light bonus.\n\nLight every pair before your moves run out. Higher levels grow the garden and add more lantern shapes.",
		"hint": "Tap two tiles to match lanterns",
		"motif": "lanternmemory",
		"has_levels": true,
		"bg_top": Color(0.06, 0.10, 0.26), "bg_bot": Color(0.05, 0.16, 0.18),
		"accent": Color(1.0, 0.78, 0.38), "accent2": Color(0.55, 0.92, 0.70),
		"panel": Color(0.07, 0.12, 0.20, 0.94),
	}

func _layout() -> void:
	cell = minf(minf((W() - 48.0) / float(cols), 820.0 / float(rows)), 168.0)
	origin = Vector2((W() - cell * float(cols)) / 2.0, 214.0)

func _board_bottom() -> float:
	return origin.y + cell * float(rows)

func _popup_y() -> float:
	return _board_bottom() + 124.0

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
	var kinds: Array = []
	for pi in pairs_total:
		kinds.append(int(kinds_avail[pi]))
		kinds.append(int(kinds_avail[pi]))
	kinds.shuffle()
	cards.clear()
	for i in kinds.size():
		cards.append({"kind": int(kinds[i]), "up": false, "matched": false,
			"flip": 0.0, "lit_assist": false,
			"seed": rng.randi_range(0, 40)})
	moves_total = pairs_total + 7
	moves_left = moves_total
	pairs_found = 0
	streak = 0
	attempts = 0
	first_pick = -1
	pending_pair.clear()
	lock_timer = 0.0
	lose_t = 0.0
	warned_moves = false
	lit_announced = false
	fireflies.clear()
	for i in 22:
		fireflies.append({"p": Vector2(rng.randf() * W(),
			rng.randf_range(220.0, H() - 60.0)),
			"ph": rng.randf() * TAU, "r": rng.randf_range(2.2, 4.2)})
	bot_seen.clear()
	bot_order.clear()
	for i in cards.size():
		bot_seen.append(-1)
		bot_order.append(i)
	bot_order.shuffle()
	bot_next_i = 6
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

# a face-down tile is lit when a matched (staying-lit) lantern sits
# directly beside it — up, down, left or right
func _is_lit(i: int) -> bool:
	if bool(cards[i]["matched"]):
		return false
	var x := i % cols
	var y := i / cols
	var nb := [Vector2i(x - 1, y), Vector2i(x + 1, y),
		Vector2i(x, y - 1), Vector2i(x, y + 1)]
	for p in nb:
		if p.x >= 0 and p.x < cols and p.y >= 0 and p.y < rows:
			if bool(cards[p.y * cols + p.x]["matched"]):
				return true
	return false

func press(pos: Vector2) -> void:
	pos -= _scene_off()  # Patch Pass 4 viewport
	if lock_timer > 0.0 or lose_t > 0.0:
		return
	var i := _card_at(pos)
	if i < 0:
		return
	var card: Dictionary = cards[i]
	if bool(card["up"]) or bool(card["matched"]):
		return
	card["up"] = true
	card["lit_assist"] = _is_lit(i)
	var ctr := _card_rect(i).get_center()
	sfx("pop", 1.1)
	buzz(14)
	burst(ctr, Color(1.0, 0.85, 0.50), 8, 140.0)
	if first_pick < 0:
		first_pick = i
		return
	attempts += 1
	moves_left = maxi(0, moves_left - 1)
	var a: Dictionary = cards[first_pick]
	if int(a["kind"]) == int(card["kind"]):
		a["matched"] = true
		card["matched"] = true
		pairs_found += 1
		streak += 1
		var gained := 100 + (streak - 1) * 25
		var by_light := bool(a["lit_assist"]) or bool(card["lit_assist"])
		if by_light:
			gained += 25
		add_score(gained, ctr, accent())
		burst(ctr, accent(), 22, 280.0)
		burst(_card_rect(first_pick).get_center(), accent(), 22, 280.0)
		sfx("success", 0.95 + float(streak) * 0.06)
		buzz(26)
		if by_light:
			popup(Vector2(W() / 2.0, _popup_y()),
				"Read by lantern light! +25", accent2())
		elif not lit_announced:
			lit_announced = true
			popup(Vector2(W() / 2.0, _popup_y()),
				"Lit! Neighbouring silhouettes show", accent())
		first_pick = -1
		if pairs_found >= pairs_total:
			var bonus := moves_left * 20 + 100
			add_score(bonus)
			game_over(true, "Every lantern lit with %d moves to spare."
				% moves_left)
			return
		if moves_left <= 0:
			lose_t = 1.0
		elif moves_left <= 3 and not warned_moves:
			warned_moves = true
			popup(Vector2(W() / 2.0, _popup_y()),
				"Only %d moves left!" % moves_left, Color(1.0, 0.55, 0.45))
			sfx("pop", 0.7)
	else:
		streak = 0
		popup(Vector2(W() / 2.0, _popup_y()), "Not a pair — remember them",
			Color(1.0, 0.70, 0.50))
		sfx("fail", 1.15)
		buzz(38)
		pending_pair = [first_pick, i]
		lock_timer = 0.65
		first_pick = -1

func tick_game(delta: float) -> void:
	for card in cards:
		var target := 1.0 if (bool(card["up"]) or bool(card["matched"])) \
			else 0.0
		card["flip"] = move_toward(float(card["flip"]), target, delta * 4.2)
	if lock_timer > 0.0:
		lock_timer -= delta
		if lock_timer <= 0.0 and pending_pair.size() == 2:
			for idx in pending_pair:
				cards[int(idx)]["up"] = false
			pending_pair.clear()
			if moves_left <= 0 and pairs_found < pairs_total:
				lose_t = 0.8
			elif moves_left <= 3 and moves_left > 0 and not warned_moves:
				warned_moves = true
				popup(Vector2(W() / 2.0, _popup_y()),
					"Only %d moves left!" % moves_left,
					Color(1.0, 0.55, 0.45))
				sfx("pop", 0.7)
	if lose_t > 0.0:
		lose_t -= delta
		if lose_t <= 0.0 and state == ST_PLAYING:
			game_over(false, "Out of moves with %d pairs still dark."
				% (pairs_total - pairs_found))

func hud_text() -> String:
	return "Pairs %d/%d" % [pairs_found, pairs_total]

# ---------------------------------------------------------------- drawing
func _ellipse(c: Control, center: Vector2, rx: float, ry: float,
		colr: Color) -> void:
	var pts := PackedVector2Array()
	for i in 28:
		var a := TAU * float(i) / 28.0
		pts.append(center + Vector2(cos(a) * rx, sin(a) * ry))
	c.draw_polygon(pts, PackedColorArray([colr]))

func _poly(c: Control, center: Vector2, pts: Array, r: float,
		colr: Color) -> void:
	var arr := PackedVector2Array()
	for p in pts:
		arr.append(center + (p as Vector2) * r)
	c.draw_polygon(arr, PackedColorArray([colr]))

# one lantern shape; silhouette = flat dark shape with no inner detail
func _draw_shape(c: Control, center: Vector2, kind: int, r: float,
		fill: Color, silhouette: bool) -> void:
	var detail := Color(0.16, 0.14, 0.30, 0.65)
	var glow := Color(1.0, 0.95, 0.80, 0.85)
	match kind:
		0: # round paper lantern
			_ellipse(c, center, r * 0.92, r * 0.98, fill)
			if not silhouette:
				for k in 3:
					var fx := (float(k) - 1.0) * r * 0.48
					c.draw_line(center + Vector2(fx, -r * 0.88),
						center + Vector2(fx, r * 0.88), detail, 3.5, true)
				c.draw_circle(center, r * 0.20, glow)
		1: # star
			c.draw_polygon(star_points(center, r * 1.02, r * 0.48),
				PackedColorArray([fill]))
			if not silhouette:
				c.draw_polygon(star_points(center, r * 0.55, r * 0.26),
					PackedColorArray([glow]))
		2: # diamond
			_poly(c, center, [Vector2(0, -1.05), Vector2(0.78, 0),
				Vector2(0, 1.05), Vector2(-0.78, 0)], r, fill)
			if not silhouette:
				_poly(c, center, [Vector2(0, -0.58), Vector2(0.42, 0),
					Vector2(0, 0.58), Vector2(-0.42, 0)], r, glow)
				c.draw_line(center + Vector2(-r * 0.78, 0),
					center + Vector2(r * 0.78, 0), detail, 3.5, true)
		3: # crescent moon
			var pts := PackedVector2Array()
			for s in 25:
				var a := PI * 0.5 + PI * float(s) / 24.0
				pts.append(center + Vector2(cos(a) * r * 0.95,
					sin(a) * r * 1.0))
			for s in range(24, -1, -1):
				var a2 := PI * 0.5 + PI * float(s) / 24.0
				pts.append(center + Vector2(r * 0.42
					+ cos(a2) * r * 0.78, sin(a2) * r * 0.92))
			c.draw_polygon(pts, PackedColorArray([fill]))
			if not silhouette:
				c.draw_polygon(star_points(center + Vector2(r * 0.52, -r * 0.42),
					r * 0.30, r * 0.14), PackedColorArray([glow]))
		4: # teardrop
			var pts2 := PackedVector2Array()
			for s in 29:
				var t := float(s) / 28.0 * TAU
				var rr := r * (0.78 + 0.30 * sin(t))
				pts2.append(center + Vector2(cos(t) * rr * 0.82,
					-sin(t) * rr - r * 0.08))
			c.draw_polygon(pts2, PackedColorArray([fill]))
			if not silhouette:
				c.draw_circle(center + Vector2(-r * 0.22, r * 0.30),
					r * 0.20, glow)
		5: # hexagon
			var pts3 := PackedVector2Array()
			for s in 6:
				var a3 := PI / 6.0 + float(s) * TAU / 6.0
				pts3.append(center + Vector2(cos(a3), sin(a3)) * r * 0.98)
			c.draw_polygon(pts3, PackedColorArray([fill]))
			if not silhouette:
				var pts4 := PackedVector2Array()
				for s in 6:
					var a4 := PI / 6.0 + float(s) * TAU / 6.0
					pts4.append(center + Vector2(cos(a4), sin(a4)) * r * 0.58)
				c.draw_polyline(pts4 + PackedVector2Array([pts4[0]]),
					detail, 4.0, true)
				c.draw_circle(center, r * 0.18, glow)
		6: # flower: six petals
			for s in 6:
				var a5 := float(s) * TAU / 6.0 - PI / 2.0
				_ellipse(c, center + Vector2(cos(a5), sin(a5)) * r * 0.58,
					r * 0.42, r * 0.42, fill)
			if not silhouette:
				c.draw_circle(center, r * 0.30, glow)
				c.draw_circle(center, r * 0.16, detail)
		7: # fish
			_ellipse(c, center + Vector2(-r * 0.12, 0), r * 0.78, r * 0.52,
				fill)
			_poly(c, center, [Vector2(0.55, 0), Vector2(1.05, -0.55),
				Vector2(1.05, 0.55)], r, fill)
			if not silhouette:
				c.draw_circle(center + Vector2(-r * 0.52, -r * 0.14),
					r * 0.11, detail)
				c.draw_arc(center + Vector2(-r * 0.18, 0), r * 0.34,
					-PI * 0.45, PI * 0.45, 14, detail, 3.5, true)
		8: # butterfly
			for sx in [-1.0, 1.0]:
				_ellipse(c, center + Vector2(sx * r * 0.52, -r * 0.42),
					r * 0.52, r * 0.40, fill)
				_ellipse(c, center + Vector2(sx * r * 0.46, r * 0.42),
					r * 0.44, r * 0.34, fill)
			_ellipse(c, center, r * 0.16, r * 0.85,
				fill if silhouette else detail)
			if not silhouette:
				for sx2 in [-1.0, 1.0]:
					c.draw_circle(center + Vector2(sx2 * r * 0.52, -r * 0.42),
						r * 0.16, glow)
					c.draw_line(center + Vector2(0, -r * 0.78),
						center + Vector2(sx2 * r * 0.42, -r * 1.05),
						detail, 3.5, true)
		9: # leaf
			var pts5 := PackedVector2Array()
			for s in 17:
				var t5 := float(s) / 16.0
				pts5.append(center + Vector2(
					lerpf(-r * 0.85, r * 0.85, t5),
					lerpf(r * 0.85, -r * 0.85, t5) - sin(t5 * PI) * r * 0.55))
			for s in range(16, -1, -1):
				var t6 := float(s) / 16.0
				pts5.append(center + Vector2(
					lerpf(-r * 0.85, r * 0.85, t6)
					+ sin(t6 * PI) * r * 0.30,
					lerpf(r * 0.85, -r * 0.85, t6)
					+ sin(t6 * PI) * r * 0.18))
			c.draw_polygon(pts5, PackedColorArray([fill]))
			if not silhouette:
				c.draw_line(center + Vector2(-r * 0.80, r * 0.80),
					center + Vector2(r * 0.80, -r * 0.80), detail, 4.0, true)
		10: # bell
			var pts6 := PackedVector2Array()
			for s in 17:
				var t7 := float(s) / 16.0
				var a7 := PI + PI * t7
				pts6.append(center + Vector2(cos(a7) * r * 0.72,
					-r * 0.18 + sin(a7) * r * 0.78))
			pts6.append(center + Vector2(r * 0.92, r * 0.62))
			pts6.append(center + Vector2(-r * 0.92, r * 0.62))
			c.draw_polygon(pts6, PackedColorArray([fill]))
			c.draw_circle(center + Vector2(0, r * 0.86), r * 0.20, fill)
			if not silhouette:
				c.draw_line(center + Vector2(-r * 0.80, r * 0.34),
					center + Vector2(r * 0.80, r * 0.34), detail, 4.0, true)
				c.draw_circle(center + Vector2(0, -r * 0.42), r * 0.16, glow)
		11: # tall oval
			_ellipse(c, center, r * 0.62, r * 1.02, fill)
			if not silhouette:
				for k in 3:
					var fy := (float(k) - 1.0) * r * 0.52
					c.draw_line(center + Vector2(-r * 0.56, fy),
						center + Vector2(r * 0.56, fy), detail, 3.5, true)
				c.draw_circle(center, r * 0.17, glow)
		12: # heart
			c.draw_polygon(heart_points(center, r * 1.02),
				PackedColorArray([fill]))
			if not silhouette:
				c.draw_circle(center + Vector2(-r * 0.34, -r * 0.30),
					r * 0.17, glow)
		13: # square lantern
			rrect(c, Rect2(center - Vector2(r * 0.82, r * 0.82),
				Vector2(r * 1.64, r * 1.64)), int(r * 0.22), fill)
			if not silhouette:
				rrect(c, Rect2(center - Vector2(r * 0.48, r * 0.48),
					Vector2(r * 0.96, r * 0.96)), int(r * 0.16),
					Color(0, 0, 0, 0), detail, 4)
				c.draw_circle(center, r * 0.18, glow)
		14: # triangle
			_poly(c, center, [Vector2(0, -1.02), Vector2(0.92, 0.82),
				Vector2(-0.92, 0.82)], r, fill)
			if not silhouette:
				_poly(c, center, [Vector2(0, -0.42), Vector2(0.44, 0.48),
					Vector2(-0.44, 0.48)], r, glow)

func _draw_lantern(c: Control, center: Vector2, kind: int, r: float,
		lit: bool) -> void:
	# hanging string, cap and tassel around the lantern shape
	c.draw_line(center + Vector2(0, -r * 1.55), center + Vector2(0, -r * 1.12),
		Color(0.85, 0.80, 0.66, 0.9), 3.5, true)
	rrect(c, Rect2(center + Vector2(-r * 0.34, -r * 1.24),
		Vector2(r * 0.68, r * 0.20)), int(r * 0.08),
		Color(0.42, 0.28, 0.16))
	if lit:
		var pulse := 0.16 + sin(time_alive * 3.0 + center.x * 0.02) * 0.045
		c.draw_circle(center, r * 1.45, Color(1.0, 0.80, 0.42, pulse))
		c.draw_circle(center, r * 1.12, Color(1.0, 0.85, 0.50, pulse + 0.10))
	_draw_shape(c, center, kind, r, kind_cols[kind], false)
	c.draw_line(center + Vector2(0, r * 1.05), center + Vector2(0, r * 1.34),
		Color(0.88, 0.35, 0.30), 4.0, true)
	c.draw_circle(center + Vector2(0, r * 1.42), r * 0.10,
		Color(0.88, 0.35, 0.30))

func _draw_card(c: Control, i: int) -> void:
	var rect := _card_rect(i)
	var card: Dictionary = cards[i]
	var flip := float(card["flip"])
	var squash := 0.22 + 0.78 * absf(flip * 2.0 - 1.0)
	var w2 := rect.size.x * squash
	var r2 := Rect2(rect.get_center().x - w2 / 2.0, rect.position.y,
		w2, rect.size.y)
	var ctr := rect.get_center()
	var kind := int(card["kind"])
	if flip > 0.5:
		var matched := bool(card["matched"])
		rrect(c, r2, 18,
			Color(0.99, 0.94, 0.82) if matched else Color(0.96, 0.92, 0.86),
			accent() if matched else Color(0.55, 0.48, 0.38),
			4 if matched else 3)
		if squash > 0.55:
			_draw_lantern(c, ctr + Vector2(0, -cell * 0.13), kind,
				cell * 0.25, matched)
		if squash > 0.82:
			dtext(c, kind_names[kind],
				Vector2(ctr.x, rect.end.y - cell * 0.11),
				maxi(19, int(cell * 0.17)), Color(0.24, 0.20, 0.34))
			if matched:
				c.draw_polygon(star_points(
					Vector2(rect.end.x - 20.0, rect.position.y + 20.0), 11, 5),
					PackedColorArray([accent()]))
	else:
		var lit := _is_lit(i)
		if lit:
			# warm light spill: the hidden shape shows as a silhouette
			rrect(c, r2, 18, Color(0.55, 0.42, 0.24),
				Color(1.0, 0.82, 0.48), 3)
			if squash > 0.55:
				c.draw_circle(ctr + Vector2(0, -cell * 0.06), cell * 0.40,
					Color(1.0, 0.84, 0.50, 0.55))
				c.draw_circle(ctr + Vector2(0, -cell * 0.06), cell * 0.30,
					Color(1.0, 0.90, 0.62, 0.65))
				_draw_shape(c, ctr + Vector2(0, -cell * 0.06), kind,
					cell * 0.27, Color(0.13, 0.13, 0.30), true)
			if squash > 0.82:
				rrect(c, Rect2(ctr.x - cell * 0.46,
					rect.end.y - cell * 0.11 - 16.0,
					cell * 0.92, 32.0), 16, Color(0, 0, 0, 0.50))
				dtext(c, "silhouette",
					Vector2(ctr.x, rect.end.y - cell * 0.11),
					maxi(17, int(cell * 0.14)), Color(1.0, 0.92, 0.72))
		else:
			rrect(c, r2, 18, Color(0.13, 0.20, 0.30),
				Color(0.42, 0.55, 0.52), 3)
			if squash > 0.55:
				# faint unlit lantern outline + garden sprig, seed-varied
				var sway := sin(time_alive * 1.6 + float(card["seed"])) * 3.0
				c.draw_arc(ctr + Vector2(sway, -cell * 0.08), cell * 0.24,
					0, TAU, 28, Color(0.75, 0.85, 0.85, 0.40), 3.5, true)
				c.draw_line(ctr + Vector2(sway, -cell * 0.44),
					ctr + Vector2(sway, -cell * 0.32),
					Color(0.75, 0.85, 0.85, 0.40), 3.0, true)
				c.draw_circle(ctr + Vector2(sway, -cell * 0.08), 4.5,
					Color(0.90, 0.92, 0.88, 0.35))
				rrect(c, Rect2(ctr + Vector2(sway - cell * 0.09,
					-cell * 0.37), Vector2(cell * 0.18, cell * 0.055)),
					4, Color(0.75, 0.85, 0.85, 0.45))
				c.draw_line(ctr + Vector2(sway, cell * 0.16),
					ctr + Vector2(sway, cell * 0.26),
					Color(0.75, 0.85, 0.85, 0.40), 3.0, true)
				for k in 3:
					var lx := ctr.x + (float(k) - 1.0) * cell * 0.20
					_ellipse(c, Vector2(lx, rect.end.y - cell * 0.16),
						cell * 0.09, cell * 0.055, Color(0.25, 0.52, 0.36, 0.8))

func _draw_garden(c: Control) -> void:
	var w := W()
	var h := H()
	# moon + bamboo fence silhouettes at the sides
	c.draw_circle(Vector2(86, 286), 44.0, Color(0.96, 0.95, 0.88, 0.18))
	c.draw_circle(Vector2(86, 286), 31.0, Color(0.96, 0.95, 0.88))
	c.draw_circle(Vector2(76, 278), 7.0, Color(0.84, 0.83, 0.76))
	for side in [0, 1]:
		var bx := 14.0 if side == 0 else w - 14.0
		for k in 7:
			var by := 420.0 + float(k) * 118.0
			c.draw_line(Vector2(bx, by), Vector2(bx, by + 104.0),
				Color(0.16, 0.34, 0.28, 0.85), 13.0, true)
			c.draw_line(Vector2(bx - 7.0, by + 52.0), Vector2(bx + 7.0, by + 52.0),
				Color(0.10, 0.24, 0.20, 0.9), 5.0, true)
			var leaf_a := -0.7 if side == 0 else PI + 0.7
			var tip := Vector2(bx, by + 10.0) \
				+ Vector2(cos(leaf_a), sin(leaf_a)) * 44.0
			c.draw_line(Vector2(bx, by + 10.0), tip,
				Color(0.22, 0.50, 0.34, 0.8), 6.0, true)
	# light spill from every lit (matched) lantern onto its neighbours
	for i in cards.size():
		if bool(cards[i]["matched"]):
			var ctr := _card_rect(i).get_center()
			c.draw_circle(ctr, cell * 1.02, Color(1.0, 0.80, 0.42, 0.08))
			c.draw_circle(ctr, cell * 0.78, Color(1.0, 0.84, 0.48, 0.10))
	# pond + stepping stones below the board
	var pond_y := h - 128.0
	_ellipse(c, Vector2(w / 2.0, pond_y), 308.0, 74.0,
		Color(0.10, 0.30, 0.42))
	_ellipse(c, Vector2(w / 2.0, pond_y - 8.0), 268.0, 56.0,
		Color(0.14, 0.40, 0.52))
	for k in 5:
		var sx := 150.0 + float(k) * 105.0
		var sy := pond_y - 18.0 + sin(float(k) * 1.7) * 20.0
		_ellipse(c, Vector2(sx, sy), 40.0, 17.0, Color(0.52, 0.56, 0.60))
		_ellipse(c, Vector2(sx - 8.0, sy - 4.0), 26.0, 10.0,
			Color(0.64, 0.68, 0.72))
	for k in 6:
		var rx := 90.0 + float(k) * 108.0
		var shimmer := sin(time_alive * 2.2 + float(k) * 1.9) * 10.0
		c.draw_line(Vector2(rx + shimmer, pond_y + 26.0),
			Vector2(rx + 46.0 + shimmer, pond_y + 26.0),
			Color(1.0, 0.88, 0.60, 0.45), 4.0, true)
	# stone lantern posts flanking the pond
	for side2 in [0, 1]:
		var px := 74.0 if side2 == 0 else w - 74.0
		var base := Vector2(px, h - 66.0)
		rrect(c, Rect2(base + Vector2(-24, -16), Vector2(48, 16)), 6,
			Color(0.50, 0.54, 0.58))
		c.draw_rect(Rect2(base + Vector2(-9, -96), Vector2(18, 82)),
			Color(0.56, 0.60, 0.64))
		rrect(c, Rect2(base + Vector2(-27, -146), Vector2(54, 52)), 9,
			Color(0.60, 0.64, 0.68), Color(0.42, 0.46, 0.50), 3)
		var flick := 0.75 + sin(time_alive * 4.5 + float(side2) * 2.0) * 0.2
		c.draw_circle(base + Vector2(0, -120), 15.0,
			Color(1.0, 0.82, 0.45, flick))
		c.draw_circle(base + Vector2(0, -120), 34.0,
			Color(1.0, 0.80, 0.42, 0.18))
		c.draw_polygon(PackedVector2Array([
			base + Vector2(-36, -146), base + Vector2(36, -146),
			base + Vector2(0, -178)]),
			PackedColorArray([Color(0.44, 0.48, 0.54)]))
	# bushes along the bottom edge
	for k in 8:
		var bx2 := 36.0 + float(k) * 94.0
		c.draw_circle(Vector2(bx2, h - 12.0), 46.0, Color(0.10, 0.30, 0.24))
		c.draw_circle(Vector2(bx2 + 30.0, h - 26.0), 32.0,
			Color(0.14, 0.38, 0.28))
	# fireflies
	for f in fireflies:
		var p: Vector2 = f["p"]
		var drift := Vector2(sin(time_alive * 0.9 + float(f["ph"])) * 22.0,
			cos(time_alive * 0.7 + float(f["ph"]) * 1.3) * 16.0)
		var glow_a := 0.35 + 0.45 * (0.5 + 0.5
			* sin(time_alive * 2.6 + float(f["ph"]) * 2.1))
		c.draw_circle(p + drift, float(f["r"]) * 2.6,
			Color(1.0, 0.92, 0.55, glow_a * 0.30))
		c.draw_circle(p + drift, float(f["r"]),
			Color(1.0, 0.95, 0.65, glow_a))

func _draw_panel(c: Control) -> void:
	var w := W()
	rrect(c, Rect2(28, 98, w - 56, 92), 24, panel_col(),
		Color(1, 1, 1, 0.22), 2)
	dtext(c, "Moves %d" % moves_left, Vector2(132, 128), 30,
		Color(1.0, 0.52, 0.42) if moves_left <= 3 else ink())
	var frac := clampf(float(moves_left) / float(maxi(moves_total, 1)),
		0.0, 1.0)
	rrect(c, Rect2(52, 146, 270, 16), 8, Color(0, 0, 0, 0.45))
	if frac > 0.01:
		rrect(c, Rect2(52, 146, 270.0 * frac, 16), 8,
			Color(0.95, 0.40, 0.32) if moves_left <= 3 else accent())
	dtext(c, "Lit", Vector2(392, 128), 27, ink())
	for i in mini(pairs_total, 8):
		var pp := Vector2(438.0 + float(i) * 31.0, 128.0)
		if i < pairs_found:
			c.draw_circle(pp, 13.0, Color(1.0, 0.80, 0.42, 0.35))
			_ellipse(c, pp, 9.0, 11.0, accent())
		else:
			c.draw_arc(pp, 11.0, 0, TAU, 20, Color(1, 1, 1, 0.40), 3.0, true)
	if pairs_total > 8:
		dtext(c, "+%d" % (pairs_total - 8), Vector2(672, 128), 24, ink())
	dtext(c, "Streak x%d" % maxi(streak, 1), Vector2(418, 168), 26,
		accent() if streak >= 2 else Color(1, 1, 1, 0.75), false)
	dtext(c, "Silhouettes glow", Vector2(592, 168), 23,
		Color(1, 1, 1, 0.95), false)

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
	_draw_garden(c)
	c.draw_set_transform(scene_off() - Vector2(ox(), 0.0), 0.0, Vector2.ONE)  # Patch Pass 4 viewport
	_draw_panel(c)
	var msg := "Tap two tiles to match lanterns"
	if first_pick >= 0:
		msg = "Now find its matching lantern"
	elif pairs_found > 0:
		msg = "Lit lanterns reveal silhouettes"
	dtext(c, msg, Vector2(W() / 2.0, _board_bottom() + 44.0), 29,
		Color(1, 1, 1, 0.90), false)
	for i in cards.size():
		_draw_card(c, i)
	c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)  # Patch Pass 4 viewport

func selftest_step(i: int) -> void:
	# remember lanterns seen face-up and silhouettes read in lit tiles
	for idx in cards.size():
		if bool(cards[idx]["up"]) or bool(cards[idx]["matched"]) \
				or _is_lit(idx):
			bot_seen[idx] = int(cards[idx]["kind"])
	if lock_timer > 0.0 or lose_t > 0.0 or i < bot_next_i:
		return
	bot_next_i = i + 9
	if first_pick >= 0:
		var want := int(cards[first_pick]["kind"])
		for b in cards.size():
			if b != first_pick and not bool(cards[b]["matched"]) \
					and not bool(cards[b]["up"]) \
					and int(bot_seen[b]) == want:
				press(_scene_off() + (_card_rect(b).get_center()))
				return
		for b in bot_order:
			var bi := int(b)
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
		# start on a remembered pair if one is known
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
		for a in bot_order:
			var ai := int(a)
			if not bool(cards[ai]["matched"]) \
					and not bool(cards[ai]["up"]) \
					and int(bot_seen[ai]) < 0:
				press(_scene_off() + (_card_rect(ai).get_center()))
				return
		for a in cards.size():
			if not bool(cards[a]["matched"]) and not bool(cards[a]["up"]):
				press(_scene_off() + (_card_rect(a).get_center()))
				return

# Menu motif (extracted verbatim from core draw_menu_art, "lanternmemory" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	center.y += 30
	# night garden tiles: a lit matched pair spilling light
	# onto a neighbour, whose silhouette shows in the glow
	var lmg_panel := Rect2(center + Vector2(-196, -152),
		Vector2(392, 304))
	rrect(c, lmg_panel, 30, Color(0.07, 0.13, 0.24))
	c.draw_circle(center + Vector2(-152, -112), 24.0,
		Color(0.96, 0.95, 0.88))
	c.draw_circle(center + Vector2(-160, -118), 5.5,
		Color(0.84, 0.83, 0.76))
	for lmg_k in 10:
		var lmg_sx: float = -120.0 + float((lmg_k * 61) % 300)
		var lmg_sy: float = -136.0 + float((lmg_k * 29) % 60)
		c.draw_circle(center + Vector2(lmg_sx, lmg_sy), 2.0,
			Color(1, 1, 1, 0.7))
	# bamboo stalks at the panel edges
	for lmg_side in [-182.0, 182.0]:
		for lmg_k in 3:
			var lmg_by: float = -88.0 + float(lmg_k) * 72.0
			c.draw_line(center + Vector2(lmg_side, lmg_by),
				center + Vector2(lmg_side, lmg_by + 64),
				Color(0.16, 0.38, 0.30), 11.0, true)
			c.draw_line(center + Vector2(lmg_side - 6, lmg_by + 32),
				center + Vector2(lmg_side + 6, lmg_by + 32),
				Color(0.10, 0.26, 0.21), 4.0, true)
	# light spill from the two lit tiles
	var lmg_lit_a := center + Vector2(-88, -44)
	var lmg_lit_b := center + Vector2(88, 62)
	var lmg_sil := center + Vector2(88, -44)
	var lmg_dark := center + Vector2(-88, 62)
	for lmg_ctr in [lmg_lit_a, lmg_lit_b]:
		c.draw_circle(lmg_ctr, 88.0, Color(1.0, 0.80, 0.42, 0.13))
		c.draw_circle(lmg_ctr, 64.0, Color(1.0, 0.84, 0.48, 0.15))
	# four garden tiles, 2x2
	var lmg_tiles: Array = [
		[lmg_lit_a, Color(0.99, 0.94, 0.82), accent()],
		[lmg_sil, Color(0.55, 0.42, 0.24), Color(1.0, 0.82, 0.48)],
		[lmg_dark, Color(0.13, 0.20, 0.30), Color(0.42, 0.55, 0.52)],
		[lmg_lit_b, Color(0.99, 0.94, 0.82), accent()]]
	for lmg_tile in lmg_tiles:
		var lmg_tc: Vector2 = lmg_tile[0] as Vector2
		rrect(c, Rect2(lmg_tc - Vector2(74, 46), Vector2(148, 92)),
			16, lmg_tile[1] as Color, lmg_tile[2] as Color, 3)
	# lit round lantern, top-left
	c.draw_line(lmg_lit_a + Vector2(0, -44),
		lmg_lit_a + Vector2(0, -30), Color(0.5, 0.38, 0.22), 4.0, true)
	c.draw_circle(lmg_lit_a + Vector2(0, -2), 34.0,
		Color(0.98, 0.62, 0.25))
	for lmg_k in 3:
		var lmg_fx: float = (float(lmg_k) - 1.0) * 17.0
		c.draw_line(lmg_lit_a + Vector2(lmg_fx, -32),
			lmg_lit_a + Vector2(lmg_fx, 28),
			Color(0.16, 0.14, 0.30, 0.55), 3.5, true)
	c.draw_circle(lmg_lit_a + Vector2(0, -2), 8.0,
		Color(1.0, 0.95, 0.80))
	c.draw_polygon(star_points(lmg_lit_a + Vector2(58, -30), 11, 5),
		PackedColorArray([accent()]))
	dtext(c, "Round", lmg_lit_a + Vector2(0, 34), 22,
		Color(0.24, 0.20, 0.34))
	# lit star lantern, bottom-right (the matching pair)
	c.draw_line(lmg_lit_b + Vector2(0, -44),
		lmg_lit_b + Vector2(0, -32), Color(0.5, 0.38, 0.22), 4.0, true)
	c.draw_polygon(star_points(lmg_lit_b + Vector2(0, -4), 36, 17),
		PackedColorArray([Color(0.99, 0.85, 0.30)]))
	c.draw_polygon(star_points(lmg_lit_b + Vector2(0, -4), 19, 9),
		PackedColorArray([Color(1.0, 0.95, 0.80)]))
	c.draw_polygon(star_points(lmg_lit_b + Vector2(58, -30), 11, 5),
		PackedColorArray([accent()]))
	dtext(c, "Star", lmg_lit_b + Vector2(0, 34), 22,
		Color(0.24, 0.20, 0.34))
	# neighbour in the spill: diamond silhouette, shape only
	c.draw_circle(lmg_sil + Vector2(0, -6), 40.0,
		Color(1.0, 0.86, 0.54, 0.65))
	c.draw_polygon(PackedVector2Array([
		lmg_sil + Vector2(0, -40), lmg_sil + Vector2(27, -6),
		lmg_sil + Vector2(0, 28), lmg_sil + Vector2(-27, -6)]),
		PackedColorArray([Color(0.13, 0.13, 0.30)]))
	rrect(c, Rect2(lmg_sil + Vector2(-62, 20), Vector2(124, 28)), 14,
		Color(0, 0, 0, 0.50))
	dtext(c, "silhouette", lmg_sil + Vector2(0, 34), 20,
		Color(1.0, 0.92, 0.72))
	# still-dark tile: faint unlit outline
	c.draw_arc(lmg_dark + Vector2(0, -6), 27.0, 0, TAU, 28,
		Color(0.75, 0.85, 0.85, 0.45), 3.5, true)
	c.draw_line(lmg_dark + Vector2(0, -44),
		lmg_dark + Vector2(0, -33),
		Color(0.75, 0.85, 0.85, 0.45), 3.0, true)
	c.draw_circle(lmg_dark + Vector2(0, -6), 4.5,
		Color(0.90, 0.92, 0.88, 0.4))
	for lmg_k in 3:
		var lmg_lx: float = (float(lmg_k) - 1.0) * 30.0
		c.draw_circle(lmg_dark + Vector2(lmg_lx, 32), 10.0,
			Color(0.25, 0.52, 0.36, 0.85))
	# fireflies over the tiles
	for lmg_k in 8:
		var lmg_fp := center + Vector2(
			-160.0 + float((lmg_k * 47) % 320)
			+ sin(time_alive * 1.4 + float(lmg_k) * 1.7) * 9.0,
			-120.0 + float((lmg_k * 83) % 240)
			+ cos(time_alive * 1.1 + float(lmg_k)) * 7.0)
		var lmg_glow: float = 0.4 + 0.4 * sin(
			time_alive * 2.6 + float(lmg_k) * 2.1)
		c.draw_circle(lmg_fp, 7.0, Color(1.0, 0.92, 0.55,
			lmg_glow * 0.35))
		c.draw_circle(lmg_fp, 3.0, Color(1.0, 0.95, 0.65, lmg_glow))
	# pond strip along the panel foot
	c.draw_rect(Rect2(center + Vector2(-196, 124),
		Vector2(392, 28)), Color(0.12, 0.34, 0.46))
	for lmg_k in 4:
		var lmg_rx: float = -150.0 + float(lmg_k) * 92.0 \
			+ sin(time_alive * 2.2 + float(lmg_k) * 1.9) * 8.0
		c.draw_line(center + Vector2(lmg_rx, 138),
			center + Vector2(lmg_rx + 42, 138),
			Color(1.0, 0.88, 0.60, 0.5), 4.0, true)
	rrect(c, lmg_panel, 30, Color(0, 0, 0, 0),
		Color(0.20, 0.44, 0.40), 8)
