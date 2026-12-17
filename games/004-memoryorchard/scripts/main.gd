# Memory Orchard — flip-and-match pairs across four seasons. Golden pair bonus,
# streak multipliers, preview peek at level start, growing boards.
extends "res://scripts/core.gd"

var cols: int = 4
var rows: int = 4
var cards: Array = []      # {kind, up, matched, flip(0..1), golden}
var first_pick: int = -1
var lock_timer: float = 0.0
var pending_pair: Array = []
var moves: int = 0
var pairs_found: int = 0
var pairs_total: int = 8
var streak: int = 0
var time_left: float = 90.0
var preview: float = 0.0
var cell: float = 120.0
var origin := Vector2.ZERO
var seasons := ["Spring", "Summer", "Autumn", "Winter"]
var season_cols: Array[Color] = [Color(1.0, 0.62, 0.78), Color(0.45, 0.92, 0.50),
	Color(1.0, 0.62, 0.28), Color(0.62, 0.85, 1.0)]
var fruit_cols: Array[Color] = [Color(0.95, 0.30, 0.38), Color(1.0, 0.62, 0.22),
	Color(1.0, 0.85, 0.30), Color(0.45, 0.90, 0.45), Color(0.35, 0.75, 0.95),
	Color(0.72, 0.48, 1.0), Color(1.0, 0.50, 0.72), Color(0.30, 0.90, 0.82),
	Color(0.95, 0.45, 0.25), Color(0.55, 0.85, 0.35), Color(0.90, 0.35, 0.65),
	Color(0.45, 0.60, 1.0)]

func game_config() -> Dictionary:
	return {
		"title": "Memory Orchard",
		"subtitle": "Flip the cards. Harvest every pair.",
		"howto": "Tap two cards to flip them. Matching fruit stays face up — clear the whole orchard before time runs out.\n\nYou get a short preview peek when each level starts: memorise fast!\n\nConsecutive matches build a streak multiplier. The golden pair is worth a big bonus.\n\nBoards grow over the first ten levels, and the seasons keep changing.",
		"hint": "Tap cards to find matching fruit",
		"motif": "cards",
		"has_levels": true,
		"bg_top": Color(0.10, 0.30, 0.18), "bg_bot": Color(0.16, 0.44, 0.24),
		"accent": Color(1.0, 0.72, 0.30), "accent2": Color(1.0, 0.55, 0.72),
		"panel": Color(0.10, 0.30, 0.20, 0.94),
	}

func _season() -> int: return (level - 1) % 4

func _layout() -> void:
	cell = minf((W() - 64.0) / cols, (H() - 380.0) / rows)
	origin = Vector2((W() - cell * cols) / 2.0, 238.0)

func reset_game() -> void:
	if level <= 2:
		cols = 4; rows = 3
	elif level <= 5:
		cols = 4; rows = 4
	elif level <= 9:
		cols = 5; rows = 4
	else:
		cols = 6; rows = 4
	pairs_total = cols * rows / 2
	var kinds: Array = []
	for k in pairs_total:
		kinds.append(k); kinds.append(k)
	kinds.shuffle()
	cards.clear()
	for i in kinds.size():
		cards.append({"kind": kinds[i], "up": true, "matched": false, "flip": 1.0,
			"golden": kinds[i] == 0})
	first_pick = -1
	pending_pair.clear()
	lock_timer = 0.0
	moves = 0
	pairs_found = 0
	streak = 0
	time_left = 55.0 + pairs_total * 7.0 - mini(level, 12) * 2.0
	preview = 2.6
	_layout()

func _card_rect(i: int) -> Rect2:
	var x := i % cols
	var y := i / cols
	return Rect2(origin + Vector2(x * cell + 7, y * cell + 7), Vector2(cell - 14, cell - 14))

func press(pos: Vector2) -> void:
	pos -= _scene_off()  # Patch Pass 4 viewport
	if preview > 0.0 or lock_timer > 0.0:
		return
	for i in cards.size():
		if _card_rect(i).has_point(pos):
			_pick(i)
			return

func _pick(i: int) -> void:
	var card: Dictionary = cards[i]
	if card["up"] or card["matched"]:
		return
	card["up"] = true
	sfx("tap", 1.2)
	if first_pick < 0:
		first_pick = i
		return
	moves += 1
	var a: Dictionary = cards[first_pick]
	if int(a["kind"]) == int(card["kind"]):
		a["matched"] = true
		card["matched"] = true
		pairs_found += 1
		streak += 1
		var base := 120 if bool(card["golden"]) else 60
		var gained := base * streak
		add_score(gained, _card_rect(i).get_center(), Color(1, 0.9, 0.4) if bool(card["golden"]) else accent2())
		burst(_card_rect(i).get_center(), fruit_cols[int(card["kind"]) % fruit_cols.size()], 16, 240.0)
		burst(_card_rect(first_pick).get_center(), fruit_cols[int(card["kind"]) % fruit_cols.size()], 16, 240.0)
		sfx("success", 0.95 + streak * 0.06)
		if streak >= 3:
			popup(Vector2(W() / 2, 180), "Streak x%d!" % streak, accent())
		first_pick = -1
		if pairs_found >= pairs_total:
			add_score(int(time_left) * 8, Vector2(W() / 2, 300), accent())
			game_over(true, "%s orchard harvested in %d moves." % [seasons[_season()], moves])
	else:
		streak = 0
		pending_pair = [first_pick, i]
		lock_timer = 0.78
		first_pick = -1
		sfx("fail", 1.35)

func tick_game(delta: float) -> void:
	# flip animation toward target
	for card in cards:
		var target := 1.0 if (card["up"] or card["matched"]) else 0.0
		card["flip"] = move_toward(float(card["flip"]), target, delta * 5.2)
	if preview > 0.0:
		preview -= delta
		if preview <= 0.0:
			for card in cards:
				if not card["matched"]:
					card["up"] = false
			sfx("select")
		return
	if lock_timer > 0.0:
		lock_timer -= delta
		if lock_timer <= 0.0 and pending_pair.size() == 2:
			cards[pending_pair[0]]["up"] = false
			cards[pending_pair[1]]["up"] = false
			pending_pair.clear()
	time_left -= delta
	if time_left <= 0.0:
		time_left = 0.0
		game_over(false, "Time ran out with %d pairs still hidden." % (pairs_total - pairs_found))

func hud_text() -> String:
	return "%s • Level %d" % [seasons[_season()], level]

func _draw_fruit(c: Control, center: Vector2, kind: int, r: float) -> void:
	var colr: Color = fruit_cols[kind % fruit_cols.size()]
	match kind % 6:
		0: # apple
			c.draw_circle(center + Vector2(-r * 0.32, r * 0.12), r * 0.62, colr)
			c.draw_circle(center + Vector2(r * 0.32, r * 0.12), r * 0.62, colr)
			c.draw_line(center + Vector2(0, -r * 0.35), center + Vector2(r * 0.14, -r * 0.85), Color(0.4, 0.25, 0.12), 5.0, true)
			c.draw_circle(center + Vector2(r * 0.42, -r * 0.72), r * 0.30, Color(0.35, 0.85, 0.40))
		1: # orange / citrus
			c.draw_circle(center, r * 0.85, colr)
			c.draw_circle(center + Vector2(0, -r * 0.88), r * 0.26, Color(0.35, 0.85, 0.40))
			c.draw_circle(center + Vector2(-r * 0.3, -r * 0.3), r * 0.22, Color(1, 1, 1, 0.5))
		2: # pear
			c.draw_circle(center + Vector2(0, r * 0.35), r * 0.66, colr)
			c.draw_circle(center + Vector2(0, -r * 0.38), r * 0.44, colr)
			c.draw_line(center + Vector2(0, -r * 0.7), center + Vector2(r * 0.1, -r * 1.0), Color(0.4, 0.25, 0.12), 5.0, true)
		3: # grapes
			for p in [Vector2(0, -0.55), Vector2(-0.42, -0.15), Vector2(0.42, -0.15),
					Vector2(-0.22, 0.32), Vector2(0.22, 0.32), Vector2(0, 0.72)]:
				c.draw_circle(center + p * r, r * 0.36, colr)
				c.draw_circle(center + p * r + Vector2(-r * 0.12, -r * 0.12), r * 0.11, Color(1, 1, 1, 0.55))
			c.draw_circle(center + Vector2(r * 0.3, -r * 0.9), r * 0.28, Color(0.35, 0.85, 0.40))
		4: # melon slice
			var pts := PackedVector2Array()
			for i in 17:
				var a := PI * float(i) / 16.0
				pts.append(center + Vector2(cos(a), sin(a)) * r * 0.95 - Vector2(0, r * 0.3))
			c.draw_polygon(pts, PackedColorArray([colr]))
			c.draw_arc(center - Vector2(0, r * 0.3), r * 0.95, 0, PI, 24, Color(0.25, 0.75, 0.35), 9.0, true)
			for p in [Vector2(-0.4, 0.05), Vector2(0.0, 0.28), Vector2(0.42, 0.02)]:
				c.draw_circle(center + p * r, r * 0.09, Color(0.15, 0.12, 0.12))
		_: # berry star
			c.draw_polygon(star_points(center, r * 0.92, r * 0.48), PackedColorArray([colr]))
			c.draw_circle(center, r * 0.26, Color(1, 1, 1, 0.75))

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
	c.draw_set_transform(scene_off() - Vector2(ox(), 0.0), 0.0, Vector2.ONE)  # Patch Pass 4 viewport
	var sc: Color = season_cols[_season()]
	# timer + progress card
	rrect(c, Rect2(28, 100, W() - 56, 112), 26, panel_col(), Color(1, 1, 1, 0.20), 2)
	dtext(c, "Pairs %d / %d" % [pairs_found, pairs_total], Vector2(190, 140), 34, ink())
	dtext(c, "Moves %d" % moves, Vector2(W() - 170, 140), 32, Color(1, 1, 1, 0.85), false)
	var total_time := 55.0 + pairs_total * 7.0 - mini(level, 12) * 2.0
	var frac := clampf(time_left / total_time, 0.0, 1.0)
	rrect(c, Rect2(56, 172, W() - 112, 24), 12, Color(0, 0, 0, 0.45))
	if frac > 0.01:
		rrect(c, Rect2(56, 172, (W() - 112) * frac, 24), 12,
			Color(1.0, 0.42, 0.38) if time_left < 12.0 else sc)
	rrect(c, Rect2(W() / 2 - 44, 168, 88, 32), 16, Color(0.98, 0.94, 0.80, 0.94))
	dtext(c, "%ds" % int(ceil(time_left)), Vector2(W() / 2, 184), 26, Color(0.08, 0.14, 0.10))
	if preview > 0.0:
		dtext(c, "Memorise! %d" % int(ceil(preview)), Vector2(W() / 2, origin.y + rows * cell + 52), 38, Color(1.0, 0.82, 0.42))
	# cards
	for i in cards.size():
		var card: Dictionary = cards[i]
		var rect := _card_rect(i)
		var flip := float(card["flip"])
		var squash := absf(flip * 2.0 - 1.0)  # 1 at rest, 0 mid-flip
		var w2 := rect.size.x * maxf(squash, 0.06)
		var r2 := Rect2(rect.get_center() - Vector2(w2 / 2, rect.size.y / 2), Vector2(w2, rect.size.y))
		var face_up := flip > 0.5
		if face_up:
			var bg := Color(1.0, 0.94, 0.72) if bool(card["golden"]) else Color(0.98, 0.97, 0.92)
			if card["matched"]:
				bg = bg.lerp(sc, 0.30)
			rrect(c, r2, 20, bg, Color(1.0, 0.80, 0.30) if bool(card["golden"]) else sc, 4 if bool(card["golden"]) else 3)
			if squash > 0.35:
				_draw_fruit(c, rect.get_center(), int(card["kind"]), cell * 0.30)
				if bool(card["golden"]):
					c.draw_polygon(star_points(rect.position + Vector2(26, 26), 17, 8), PackedColorArray([Color(1.0, 0.80, 0.25)]))
		else:
			rrect(c, r2, 20, sc.darkened(0.28), Color(1, 1, 1, 0.6), 3)
			if squash > 0.35:
				c.draw_circle(rect.get_center(), cell * 0.20, Color(1, 1, 1, 0.30))
				c.draw_polygon(star_points(rect.get_center(), cell * 0.17, cell * 0.08),
					PackedColorArray([Color(1, 1, 1, 0.85)]))
	c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)  # Patch Pass 4 viewport

func selftest_step(i: int) -> void:
	if preview > 0.0:
		preview = 0.01
		return
	if lock_timer > 0.0 or i % 4 != 0:
		return
	# perfect-memory bot: pick a known pair
	if first_pick < 0:
		for a in cards.size():
			if cards[a]["matched"] or cards[a]["up"]:
				continue
			_pick(a)
			return
	else:
		var want := int(cards[first_pick]["kind"])
		for b in cards.size():
			if b != first_pick and not cards[b]["matched"] and not cards[b]["up"] and int(cards[b]["kind"]) == want:
				_pick(b)
				return

# Menu motif (extracted verbatim from core draw_menu_art, "cards" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	for i in 4:
		var p := center + Vector2(-72 + (i % 2) * 78, -78 + (i / 2) * 84)
		rrect(c, Rect2(p, Vector2(66, 76)), 12, Color(0.98, 0.97, 0.92),
			accent() if i % 2 == 0 else accent2(), 3)
		if i == 0:
			c.draw_polygon(star_points(p + Vector2(33, 38), 22, 10), PackedColorArray([accent()]))
		elif i == 1:
			c.draw_polygon(heart_points(p + Vector2(33, 38), 24), PackedColorArray([Color(0.95, 0.35, 0.45)]))
		elif i == 2:
			c.draw_circle(p + Vector2(33, 38), 19, accent2())
		else:
			dtext(c, "?", p + Vector2(33, 38), 44, accent())
