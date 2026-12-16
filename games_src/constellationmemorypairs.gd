# Constellation Memory Pairs — flip-and-match star pairs grouped into
# colour-coded constellations. Matching a pair draws a glowing line
# between the two stars; completing every pair of one constellation
# briefly reveals one hidden pair elsewhere (match it next for a bonus).
# Move limit instead of a timer; boards and constellations grow.
extends "res://scripts/core.gd"

var cols: int = 4
var rows: int = 3
var cards: Array = []        # {kind, con, shape, up, matched, flip, revealed}
var first_pick: int = -1
var lock_timer: float = 0.0
var pending_pair: Array = []
var moves: int = 0
var moves_left: int = 14
var pairs_found: int = 0
var pairs_total: int = 6
var streak: int = 0
var preview: float = 0.0
var cell: float = 140.0
var origin := Vector2.ZERO
var con_count: int = 2
var con_names: Array = []    # per constellation
var con_pairs: Array = []    # pairs in each constellation
var con_found: Array = []    # matched pairs in each constellation
var con_done: Array = []
var lines: Array = []        # {a, b, con, t} matched-pair lines, t animates in
var reveal_timer: float = 0.0
var reveal_pair: Array = []
var starlight_kind: int = -1 # revealed kind: match it next for a bonus
var bot_next_i: int = 18
var bot_wrong_done: bool = false
var all_names := ["Lyra", "Cygnus", "Orion", "Vega", "Aquila", "Perseus"]
var con_cols: Array[Color] = [Color(1.0, 0.80, 0.28), Color(0.37, 0.91, 1.0),
	Color(0.72, 0.52, 1.0)]

func game_config() -> Dictionary:
	return {
		"title": "Constellation Memory Pairs",
		"subtitle": "Match the stars. Draw the sky.",
		"howto": "Tap two stars to flip them. Matching pairs stay lit — and a glowing line is drawn between them, tracing their constellation across the board.\n\nStars are grouped into colour-coded constellations. Complete every pair of one constellation and starlight briefly reveals one hidden pair elsewhere: memorise it fast, and match it next for a bonus.\n\nYou get a short preview peek when each level starts. There is no clock — instead you have a limited number of moves, so make every flip count. Consecutive matches build a streak multiplier.\n\nBoards grow and a third constellation joins as levels rise.",
		"hint": "Tap stars to find matching pairs",
		"motif": "constellation",
		"has_levels": true,
		"bg_top": Color(0.04, 0.06, 0.21), "bg_bot": Color(0.14, 0.16, 0.43),
		"accent": Color(0.97, 0.79, 0.29), "accent2": Color(0.37, 0.91, 1.0),
		"panel": Color(0.07, 0.09, 0.28, 0.94),
	}

func _layout() -> void:
	cell = minf(minf((W() - 64.0) / float(cols), (H() - 480.0) / float(rows)), 156.0)
	origin = Vector2((W() - cell * float(cols)) / 2.0,
		252.0 + maxf(0.0, (624.0 - cell * float(rows)) / 2.0))

func reset_game() -> void:
	if level <= 1:
		cols = 4; rows = 3; con_count = 2
	elif level <= 3:
		cols = 4; rows = 4; con_count = 2
	elif level <= 6:
		cols = 5; rows = 4; con_count = 3
	elif level <= 9:
		cols = 6; rows = 4; con_count = 3
	else:
		cols = 6; rows = 5; con_count = 3
	pairs_total = cols * rows / 2
	# split pairs across constellations as evenly as possible
	con_pairs.clear()
	con_found.clear()
	con_done.clear()
	con_names.clear()
	var base := pairs_total / con_count
	var extra := pairs_total % con_count
	for ci in con_count:
		con_pairs.append(base + (1 if ci < extra else 0))
		con_found.append(0)
		con_done.append(false)
		con_names.append(all_names[(level - 1 + ci) % all_names.size()])
	# kind -> constellation / shape (shapes distinct inside a constellation)
	var kind_con: Array = []
	var kind_shape: Array = []
	var kind := 0
	for ci in con_count:
		for k in int(con_pairs[ci]):
			kind_con.append(ci)
			kind_shape.append((k + ci * 3) % 8)
			kind += 1
	var kinds: Array = []
	for k in pairs_total:
		kinds.append(k)
		kinds.append(k)
	kinds.shuffle()
	cards.clear()
	for i in kinds.size():
		var kd := int(kinds[i])
		cards.append({"kind": kd, "con": int(kind_con[kd]),
			"shape": int(kind_shape[kd]), "up": true, "matched": false,
			"flip": 1.0, "revealed": false})
	first_pick = -1
	pending_pair.clear()
	lock_timer = 0.0
	moves = 0
	moves_left = pairs_total + 8 + con_count * 2
	pairs_found = 0
	streak = 0
	preview = 2.4
	lines.clear()
	reveal_timer = 0.0
	reveal_pair.clear()
	starlight_kind = -1
	bot_next_i = 18
	bot_wrong_done = false
	_layout()

func _card_rect(i: int) -> Rect2:
	var x := i % cols
	var y := i / cols
	return Rect2(origin + Vector2(x * cell + 7, y * cell + 7),
		Vector2(cell - 14, cell - 14))

func press(pos: Vector2) -> void:
	if preview > 0.0 or lock_timer > 0.0:
		return
	for i in cards.size():
		if _card_rect(i).has_point(pos):
			_pick(i)
			return

func _pick(i: int) -> void:
	var card: Dictionary = cards[i]
	if bool(card["up"]) or bool(card["matched"]):
		return
	card["up"] = true
	sfx("tap", 1.25)
	if first_pick < 0:
		first_pick = i
		return
	moves += 1
	moves_left -= 1
	var a: Dictionary = cards[first_pick]
	if int(a["kind"]) == int(card["kind"]):
		a["matched"] = true
		card["matched"] = true
		a["revealed"] = false
		card["revealed"] = false
		pairs_found += 1
		streak += 1
		var ci := int(card["con"])
		con_found[ci] = int(con_found[ci]) + 1
		lines.append({"a": first_pick, "b": i, "con": ci, "t": 0.0})
		var gained := 70 * streak
		if int(card["kind"]) == starlight_kind:
			gained += 150
			popup(Vector2(W() / 2.0, H() - 170.0), "Starlight bonus +150!", accent())
		starlight_kind = -1
		add_score(gained, _card_rect(i).get_center(), con_cols[ci])
		burst(_card_rect(i).get_center(), con_cols[ci], 18, 260.0)
		burst(_card_rect(first_pick).get_center(), con_cols[ci], 18, 260.0)
		sfx("success", 0.95 + float(streak) * 0.06)
		buzz(20)
		# streak is shown in the info panel; a centre popup overlapped the chips
		first_pick = -1
		if pairs_found >= pairs_total:
			add_score(moves_left * 40, Vector2(W() / 2.0, 300.0), accent())
			game_over(true, "Every constellation drawn in %d moves, %d to spare." \
				% [moves, moves_left])
			return
		if int(con_found[ci]) >= int(con_pairs[ci]) and not bool(con_done[ci]):
			con_done[ci] = true
			_constellation_complete(ci)
		if moves_left <= 0:
			game_over(false, "Out of moves with %d pairs still hidden." \
				% (pairs_total - pairs_found))
	else:
		streak = 0
		starlight_kind = -1
		pending_pair = [first_pick, i]
		lock_timer = 0.8
		first_pick = -1
		sfx("fail", 1.3)

func _constellation_complete(ci: int) -> void:
	add_score(300, Vector2(W() / 2.0, 300.0), con_cols[ci])
	sfx("levelup", 1.1)
	buzz(50)
	for i in cards.size():
		if int(cards[i]["con"]) == ci and bool(cards[i]["matched"]):
			burst(_card_rect(i).get_center(), con_cols[ci], 10, 220.0)
	# starlight reveals one hidden pair elsewhere for 1.5 seconds
	var hidden_kinds: Array = []
	for card in cards:
		if not bool(card["matched"]) and not hidden_kinds.has(int(card["kind"])):
			hidden_kinds.append(int(card["kind"]))
	if hidden_kinds.is_empty():
		popup(Vector2(W() / 2.0, H() - 170.0), "%s complete!" % str(con_names[ci]), con_cols[ci])
		return
	var rk := int(hidden_kinds[rng.randi_range(0, hidden_kinds.size() - 1)])
	reveal_pair.clear()
	for i in cards.size():
		if int(cards[i]["kind"]) == rk and not bool(cards[i]["matched"]):
			cards[i]["up"] = true
			cards[i]["revealed"] = true
			reveal_pair.append(i)
	reveal_timer = 1.5
	starlight_kind = rk
	popup(Vector2(W() / 2.0, H() - 170.0),
		"%s complete! Pair revealed!" % str(con_names[ci]), con_cols[ci])

func tick_game(delta: float) -> void:
	for card in cards:
		var target := 1.0 if (bool(card["up"]) or bool(card["matched"])) else 0.0
		card["flip"] = move_toward(float(card["flip"]), target, delta * 5.2)
	for ln in lines:
		ln["t"] = minf(1.0, float(ln["t"]) + delta * 2.4)
	if preview > 0.0:
		preview -= delta
		if preview <= 0.0:
			for card in cards:
				if not bool(card["matched"]):
					card["up"] = false
			sfx("select")
		return
	if reveal_timer > 0.0:
		reveal_timer -= delta
		if reveal_timer <= 0.0:
			for i in reveal_pair:
				var idx := int(i)
				if not bool(cards[idx]["matched"]) and idx != first_pick:
					cards[idx]["up"] = false
				cards[idx]["revealed"] = false
			reveal_pair.clear()
	if lock_timer > 0.0:
		lock_timer -= delta
		if lock_timer <= 0.0 and pending_pair.size() == 2:
			cards[int(pending_pair[0])]["up"] = false
			cards[int(pending_pair[1])]["up"] = false
			pending_pair.clear()
			if moves_left <= 0 and pairs_found < pairs_total:
				game_over(false, "Out of moves with %d pairs still hidden." \
					% (pairs_total - pairs_found))

func hud_text() -> String:
	return "Pairs %d/%d • Lv%d" % [pairs_found, pairs_total, level]

# ---------------------------------------------------------------- drawing
func _draw_glyph(c: Control, center: Vector2, shape: int, r: float,
		colr: Color, face_bg: Color) -> void:
	# soft halo behind every star
	c.draw_circle(center, r * 1.08, Color(colr, 0.14))
	match shape % 8:
		0: # classic five-point star
			c.draw_polygon(star_points(center, r, r * 0.48), PackedColorArray([colr]))
			c.draw_circle(center, r * 0.22, Color.WHITE)
		1: # four-point sparkle
			var pts := PackedVector2Array()
			for k in 8:
				var a := -PI / 2.0 + float(k) * PI / 4.0
				var rr := r * 1.05 if k % 2 == 0 else r * 0.30
				pts.append(center + Vector2(cos(a), sin(a)) * rr)
			c.draw_polygon(pts, PackedColorArray([colr]))
			c.draw_circle(center, r * 0.20, Color.WHITE)
		2: # ringed planet-star
			c.draw_circle(center, r * 0.62, colr)
			c.draw_circle(center + Vector2(-r * 0.2, -r * 0.2), r * 0.20,
				Color(1, 1, 1, 0.65))
			c.draw_arc(center, r * 0.95, PI * 0.12, PI * 0.88, 24, colr, 6.0, true)
			c.draw_arc(center, r * 0.95, PI * 1.12, PI * 1.88, 24,
				Color(colr, 0.55), 6.0, true)
		3: # comet
			c.draw_circle(center + Vector2(r * 0.35, -r * 0.35), r * 0.52, colr)
			c.draw_circle(center + Vector2(r * 0.35, -r * 0.35), r * 0.24, Color.WHITE)
			for k in 3:
				var off := Vector2(-r * 0.1, r * 0.1) * float(k - 1)
				c.draw_line(center + Vector2(r * 0.1, -r * 0.1) + off,
					center + Vector2(-r * 1.05, r * 0.85) + off * 1.6,
					Color(colr, 0.75 - float(k) * 0.18), 7.0 - float(k) * 1.5, true)
		4: # crescent moon
			c.draw_circle(center, r * 0.88, colr)
			c.draw_circle(center + Vector2(r * 0.42, -r * 0.28), r * 0.74, face_bg)
			c.draw_polygon(star_points(center + Vector2(r * 0.62, r * 0.55),
				r * 0.30, r * 0.14), PackedColorArray([colr]))
		5: # diamond
			c.draw_polygon(PackedVector2Array([center + Vector2(0, -r),
				center + Vector2(r * 0.62, 0), center + Vector2(0, r),
				center + Vector2(-r * 0.62, 0)]), PackedColorArray([colr]))
			c.draw_polygon(PackedVector2Array([center + Vector2(0, -r),
				center + Vector2(r * 0.62, 0), center]),
				PackedColorArray([Color(1, 1, 1, 0.45)]))
		6: # triple star
			for p in [Vector2(0, -0.55), Vector2(-0.58, 0.42), Vector2(0.58, 0.42)]:
				var pc: Vector2 = center + p * r
				c.draw_polygon(star_points(pc, r * 0.46, r * 0.22),
					PackedColorArray([colr]))
				c.draw_circle(pc, r * 0.10, Color.WHITE)
		_: # cross star with rays
			c.draw_circle(center, r * 0.42, colr)
			c.draw_circle(center, r * 0.20, Color.WHITE)
			for k in 4:
				var a := float(k) * PI / 2.0 + PI / 4.0
				c.draw_line(center + Vector2(cos(a), sin(a)) * r * 0.5,
					center + Vector2(cos(a), sin(a)) * r * 1.05, colr, 7.0, true)

func _draw_sky(c: Control) -> void:
	var w := W()
	var h := H()
	# nebula blobs
	for spec in [[0.22, 0.30, 190.0, Color(0.45, 0.30, 0.85, 0.16)],
			[0.80, 0.55, 220.0, Color(0.15, 0.55, 0.85, 0.14)],
			[0.55, 0.82, 200.0, Color(0.85, 0.35, 0.65, 0.10)]]:
		c.draw_circle(Vector2(float(spec[0]) * w, float(spec[1]) * h),
			float(spec[2]), spec[3])
	# twinkling background stars (deterministic positions)
	for i in 70:
		var fx := fmod(float(i) * 0.6180339, 1.0)
		var fy := fmod(float(i) * 0.3819660 + 0.13, 1.0)
		var tw := 0.45 + 0.55 * absf(sin(time_alive * (1.2 + float(i % 5) * 0.35) \
			+ float(i) * 1.7))
		c.draw_circle(Vector2(fx * w, fy * h), 1.8 + float(i % 3),
			Color(1, 1, 1, 0.55 * tw))
	# moon, top-left below the HUD
	var moon := Vector2(w - 84.0, h - 210.0)
	c.draw_circle(moon, 40, Color(0.96, 0.94, 0.84, 0.25))
	c.draw_circle(moon, 30, Color(0.96, 0.94, 0.84))
	c.draw_circle(moon + Vector2(13, -8), 25, bg_top())
	# hills + telescope silhouette along the bottom
	var hill := PackedVector2Array()
	for i in 13:
		var t := float(i) / 12.0
		hill.append(Vector2(t * w, h - 64.0 - sin(t * PI * 2.2) * 26.0))
	hill.append(Vector2(w, h))
	hill.append(Vector2(0, h))
	c.draw_polygon(hill, PackedColorArray([Color(0.05, 0.07, 0.20)]))
	var tp := Vector2(88, h - 108)
	c.draw_line(tp, tp + Vector2(64, -52), Color(0.10, 0.12, 0.30), 20.0, true)
	c.draw_line(tp + Vector2(64, -52), tp + Vector2(78, -64), accent(), 12.0, true)
	c.draw_line(tp + Vector2(6, 4), tp + Vector2(-24, 52), Color(0.10, 0.12, 0.30), 9.0, true)
	c.draw_line(tp + Vector2(6, 4), tp + Vector2(38, 52), Color(0.10, 0.12, 0.30), 9.0, true)

func _draw_info(c: Control) -> void:
	var w := W()
	rrect(c, Rect2(28, 100, w - 56, 128), 26, panel_col(), Color(1, 1, 1, 0.20), 2)
	# moves left + bar
	var total_moves := pairs_total + 8 + con_count * 2
	dtext(c, "Moves left %d" % moves_left, Vector2(196, 138), 33,
		Color(1.0, 0.55, 0.5) if moves_left <= 4 else ink())
	dtext(c, "Streak x%d" % maxi(streak, 1), Vector2(w - 168, 138), 31,
		accent() if streak >= 2 else Color(1, 1, 1, 0.7))
	var frac := clampf(float(moves_left) / float(total_moves), 0.0, 1.0)
	rrect(c, Rect2(56, 158, w - 112, 18), 9, Color(0, 0, 0, 0.45))
	if frac > 0.01:
		rrect(c, Rect2(56, 158, (w - 112) * frac, 18), 9,
			Color(1.0, 0.42, 0.38) if moves_left <= 4 else accent2())
	# constellation progress chips
	var chip_w := (w - 112.0) / float(con_count)
	for ci in con_count:
		var cx := 56.0 + chip_w * (float(ci) + 0.5)
		var done := bool(con_done[ci])
		c.draw_circle(Vector2(cx - chip_w * 0.5 + 26.0, 202), 11, con_cols[ci])
		if done:
			c.draw_polygon(star_points(Vector2(cx - chip_w * 0.5 + 26.0, 202), 15, 7),
				PackedColorArray([con_cols[ci]]))
		dtext(c, "%s %d/%d" % [str(con_names[ci]), int(con_found[ci]),
			int(con_pairs[ci])], Vector2(cx + 14.0, 202), 29,
			con_cols[ci] if done else ink())

func draw_game(c: Control) -> void:
	_layout()
	_draw_sky(c)
	_draw_info(c)
	var board_bottom := origin.y + cell * float(rows)
	if preview > 0.0:
		dtext(c, "Memorise the stars! %d" % int(ceil(preview)),
			Vector2(W() / 2.0, board_bottom + 48.0), 36, accent())
	elif reveal_timer > 0.0:
		dtext(c, "Revealed pair — memorise it! %.1f" % reveal_timer,
			Vector2(W() / 2.0, board_bottom + 48.0), 34, accent())
	elif starlight_kind >= 0:
		dtext(c, "Match the revealed pair next for +150",
			Vector2(W() / 2.0, board_bottom + 48.0), 31, Color(1, 1, 1, 0.85), false)
	else:
		dtext(c, "Match pairs to draw each constellation",
			Vector2(W() / 2.0, board_bottom + 48.0), 31, Color(1, 1, 1, 0.75), false)
	# cards
	for i in cards.size():
		var card: Dictionary = cards[i]
		var rect := _card_rect(i)
		var flip := float(card["flip"])
		var squash := absf(flip * 2.0 - 1.0)
		var w2 := rect.size.x * maxf(squash, 0.06)
		var r2 := Rect2(rect.get_center() - Vector2(w2 / 2.0, rect.size.y / 2.0),
			Vector2(w2, rect.size.y))
		var ci := int(card["con"])
		var ccol: Color = con_cols[ci]
		if flip > 0.5:
			var face := Color(0.10, 0.12, 0.34)
			if bool(card["matched"]):
				face = face.lerp(ccol, 0.28)
			var border := ccol
			if bool(card["revealed"]):
				border = Color.WHITE
			rrect(c, r2, 20, face, border, 5 if bool(card["revealed"]) else 3)
			if squash > 0.35:
				_draw_glyph(c, rect.get_center(), int(card["shape"]),
					cell * 0.27, ccol, face)
				if bool(card["revealed"]):
					var pulse := 0.6 + 0.4 * sin(time_alive * 9.0)
					c.draw_arc(rect.get_center(), cell * 0.40, 0, TAU, 36,
						Color(1, 1, 1, pulse), 4.0, true)
		else:
			# card back tinted by its constellation, with a mini star cluster
			var back := Color(0.08, 0.10, 0.30).lerp(ccol, 0.30)
			rrect(c, r2, 20, back, Color(ccol, 0.85), 3)
			if squash > 0.35:
				var ctr := rect.get_center()
				var pts := [Vector2(-0.20, 0.14), Vector2(-0.05, -0.16),
					Vector2(0.16, -0.05), Vector2(0.22, 0.18)]
				var line := PackedVector2Array()
				for p in pts:
					line.append(ctr + p * cell)
				c.draw_polyline(line, Color(1, 1, 1, 0.55), 3.0, true)
				for p in pts:
					c.draw_circle(ctr + p * cell, 5.5, Color(1, 1, 1, 0.9))
				c.draw_circle(ctr + Vector2(0.05, -0.30) * cell, 4.0, ccol)
	# constellation lines over the board (matched pairs)
	for ln in lines:
		var a := _card_rect(int(ln["a"])).get_center()
		var b := _card_rect(int(ln["b"])).get_center()
		var t := float(ln["t"])
		var ci2 := int(ln["con"])
		var endp := a.lerp(b, t)
		c.draw_line(a, endp, Color(con_cols[ci2], 0.35), 11.0, true)
		c.draw_line(a, endp, Color(con_cols[ci2], 0.95), 4.5, true)
		if t >= 1.0:
			var mid := a.lerp(b, 0.5)
			var tw := 0.7 + 0.3 * sin(time_alive * 4.0 + float(int(ln["a"])))
			c.draw_polygon(star_points(mid, 11.0 * tw, 5.0 * tw),
				PackedColorArray([Color(1, 1, 1, 0.9)]))
	# completed constellations: bright polyline through their stars in kind order
	for ci in con_count:
		if not bool(con_done[ci]):
			continue
		var pts := PackedVector2Array()
		var seen_kinds: Array = []
		# order matched cards of this constellation by kind, first card each
		var ordered: Array = []
		for i in cards.size():
			if int(cards[i]["con"]) == ci and bool(cards[i]["matched"]) \
					and not seen_kinds.has(int(cards[i]["kind"])):
				seen_kinds.append(int(cards[i]["kind"]))
				ordered.append(i)
		ordered.sort_custom(func(x: int, y: int) -> bool:
			return int(cards[x]["kind"]) < int(cards[y]["kind"]))
		for i in ordered:
			pts.append(_card_rect(int(i)).get_center())
		if pts.size() >= 2:
			c.draw_polyline(pts, Color(con_cols[ci], 0.30), 13.0, true)
			c.draw_polyline(pts, Color(1, 1, 1, 0.85), 3.5, true)

func draw_menu_art(c: Control) -> void:
	var center := Vector2(W() * 0.5, H() * 0.365)
	var bob := sin(time_alive * 1.8) * 6.0
	c.draw_circle(center + Vector2(0, 6), 154.0, Color(accent2(), 0.13))
	c.draw_circle(center + Vector2(0, 6), 122.0, Color(accent(), 0.12))
	# crescent moon
	var moon := center + Vector2(-128, -104 + bob)
	c.draw_circle(moon, 34, Color(0.96, 0.94, 0.84))
	c.draw_circle(moon + Vector2(15, -9), 28, bg_top())
	# constellation: gold stars joined by lines, one pair highlighted
	var pts := [Vector2(-104, 78), Vector2(-58, -6), Vector2(6, -52),
		Vector2(66, -18), Vector2(104, 62), Vector2(28, 92)]
	var line := PackedVector2Array()
	for p in pts:
		line.append(center + p + Vector2(0, bob))
	c.draw_polyline(line, Color(accent(), 0.35), 11.0, true)
	c.draw_polyline(line, Color(1, 1, 1, 0.85), 3.5, true)
	for k in pts.size():
		var p: Vector2 = center + pts[k] + Vector2(0, bob)
		var r := 30.0 if k == 2 else 21.0
		_draw_glyph(c, p, k % 8, r, con_cols[k % 3], bg_top())
	# revealed-pair sparkle + small stars
	c.draw_polygon(star_points(center + Vector2(132, -104 - bob), 20, 9),
		PackedColorArray([accent()]))
	c.draw_polygon(star_points(center + Vector2(-146, 30 - bob), 15, 7),
		PackedColorArray([accent2()]))
	dtext(c, "Lyra", center + Vector2(0, 148 + bob), 34, accent())

func selftest_step(i: int) -> void:
	# keep the preview up for the first screenshot, then play at a human
	# pace: one flip every 11 steps, one early wrong pair
	if preview > 0.0:
		if i >= 13:
			preview = 0.01
		return
	if lock_timer > 0.0 or i < bot_next_i:
		return
	bot_next_i = i + 11
	if first_pick < 0:
		for a in cards.size():
			if not bool(cards[a]["matched"]) and not bool(cards[a]["up"]):
				_pick(a)
				return
	else:
		var want := int(cards[first_pick]["kind"])
		if not bot_wrong_done and pairs_found >= 1:
			bot_wrong_done = true
			for b in cards.size():
				if b != first_pick and not bool(cards[b]["matched"]) \
						and not bool(cards[b]["up"]) \
						and int(cards[b]["kind"]) != want:
					_pick(b)
					return
		for b in cards.size():
			if b != first_pick and not bool(cards[b]["matched"]) \
					and not bool(cards[b]["up"]) \
					and int(cards[b]["kind"]) == want:
				_pick(b)
				return
