# Spice Market Memory — fine-detail pairs. Every sack is the same burlap
# shape; only a subtle tinted neck band hints at its spice family. Flip a
# sack and its scent glyph flashes big with its name, then shrinks — the
# name fades, so you must remember the glyph itself. Twin spices (star
# anise vs fennel, cardamom vs bay leaf...) share a band and a silhouette.
# Hold a sack to sniff-peek its glyph at a score cost, limited sniffs.
# Beat the market clock; boards grow with levels.
extends "res://scripts/core.gd"

var cols: int = 4
var rows: int = 3
var cards: Array = []        # {kind, up, matched, flip, big}
var board_kinds: Array = []
var first_pick: int = -1
var lock_timer: float = 0.0
var pending_pair: Array = []
var moves: int = 0
var pairs_found: int = 0
var pairs_total: int = 6
var streak: int = 0
var time_left: float = 90.0
var time_total: float = 90.0
var clock_started: bool = false
var sniffs: int = 4
var cell: float = 150.0
var origin := Vector2.ZERO
# hold-to-sniff state
var hold_card: int = -1
var hold_t: float = 0.0
var sniff_card: int = -1
var sniff_warned: bool = false
# bot memory of glyphs it has actually seen
var bot_seen: Array = []
var bot_next_i: int = 26
var bot_sniff_done: bool = false

var spice_names := ["Star Anise", "Fennel", "Cinnamon", "Clove", "Chili",
	"Saffron", "Cardamom", "Bay Leaf", "Peppercorn", "Mustard",
	"Coriander", "Cumin", "Turmeric", "Ginger", "Nutmeg"]
# twin-spice groups: similar glyphs, shared neck band
var twin_groups := [[0, 1], [4, 5], [6, 7], [8, 9], [10, 11], [12, 13]]
var heap_cols: Array[Color] = [
	Color(0.42, 0.24, 0.12), Color(0.55, 0.68, 0.34), Color(0.62, 0.36, 0.18),
	Color(0.36, 0.20, 0.12), Color(0.85, 0.20, 0.14), Color(0.92, 0.42, 0.16),
	Color(0.42, 0.72, 0.36), Color(0.30, 0.55, 0.28), Color(0.22, 0.18, 0.16),
	Color(0.88, 0.70, 0.26), Color(0.78, 0.62, 0.38), Color(0.66, 0.50, 0.30),
	Color(0.95, 0.62, 0.12), Color(0.85, 0.70, 0.48), Color(0.52, 0.34, 0.20)]
# neck-band tint per kind; twins share a band (family clue only)
var band_cols: Array[Color] = [
	Color(0.55, 0.42, 0.28), Color(0.55, 0.42, 0.28), Color(0.62, 0.34, 0.20),
	Color(0.48, 0.30, 0.34), Color(0.72, 0.30, 0.24), Color(0.72, 0.30, 0.24),
	Color(0.40, 0.58, 0.34), Color(0.40, 0.58, 0.34), Color(0.36, 0.34, 0.40),
	Color(0.36, 0.34, 0.40), Color(0.66, 0.54, 0.32), Color(0.66, 0.54, 0.32),
	Color(0.74, 0.52, 0.24), Color(0.74, 0.52, 0.24), Color(0.52, 0.38, 0.30)]
var burlaps: Array[Color] = [Color(0.76, 0.62, 0.42), Color(0.72, 0.58, 0.40),
	Color(0.79, 0.65, 0.45)]

func game_config() -> Dictionary:
	return {
		"title": "Spice Market Memory",
		"subtitle": "Every sack looks the same. Sniff closer.",
		"howto": "Tap two sacks to flip them. All the sacks look alike — only a faint tinted band at the neck hints at the spice family. When a sack flips, its scent glyph flashes big with its name, then shrinks and the name fades. Remember the glyph, not the sack.\n\nBeware twin spices: star anise and fennel, cardamom and bay leaf, coriander and cumin share a band and a silhouette. Sorting a twin pair earns a bonus.\n\nHold a face-down sack to sniff it: you peek at its glyph while you hold, but each sniff costs 25 points and sniffs are limited. Match every pair before the market clock runs out. Boards grow and the clock tightens as levels rise.",
		"hint": "Hold a sack to sniff its scent",
		"motif": "spicemarket",
		"has_levels": true,
		"bg_top": Color(0.29, 0.12, 0.08), "bg_bot": Color(0.16, 0.06, 0.04),
		"accent": Color(0.95, 0.70, 0.24), "accent2": Color(0.89, 0.34, 0.17),
		"panel": Color(0.20, 0.09, 0.05, 0.94),
	}

func _layout() -> void:
	cell = minf(minf((W() - 56.0) / float(cols), (H() - 470.0) / float(rows)), 158.0)
	origin = Vector2((W() - cell * float(cols)) / 2.0,
		222.0 + maxf(0.0, (648.0 - cell * float(rows)) / 2.0))

func _twin_of(kind: int) -> int:
	for g in twin_groups:
		if int(g[0]) == kind:
			return int(g[1])
		if int(g[1]) == kind:
			return int(g[0])
	return -1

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
	# choose kinds: several whole twin groups, then fill with other spices
	var groups: Array = twin_groups.duplicate()
	groups.shuffle()
	board_kinds.clear()
	var twin_sets := mini(3, pairs_total / 2)
	for gi in twin_sets:
		board_kinds.append(int(groups[gi][0]))
		board_kinds.append(int(groups[gi][1]))
	var rest: Array = []
	for k in spice_names.size():
		if not board_kinds.has(k):
			rest.append(k)
	rest.shuffle()
	var ri := 0
	while board_kinds.size() < pairs_total:
		board_kinds.append(int(rest[ri]))
		ri += 1
	var kinds: Array = []
	for k in board_kinds:
		kinds.append(int(k))
		kinds.append(int(k))
	kinds.shuffle()
	cards.clear()
	for i in kinds.size():
		cards.append({"kind": int(kinds[i]), "up": false, "matched": false,
			"flip": 0.0, "big": 0.0})
	first_pick = -1
	pending_pair.clear()
	lock_timer = 0.0
	moves = 0
	pairs_found = 0
	streak = 0
	time_total = maxf(float(pairs_total) * 15.0 - float(level - 1) * 3.0,
		float(pairs_total) * 9.0)
	time_left = time_total
	clock_started = false
	sniffs = 3 + mini(level, 3)
	hold_card = -1
	hold_t = 0.0
	sniff_card = -1
	sniff_warned = false
	bot_seen.clear()
	for i in cards.size():
		bot_seen.append(-1)
	bot_next_i = 26
	bot_sniff_done = false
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
	sniff_warned = false

func drag(pos: Vector2, _rel: Vector2) -> void:
	if hold_card >= 0 and sniff_card < 0 and _card_at(pos) != hold_card:
		hold_card = -1
		hold_t = 0.0

func release(pos: Vector2) -> void:
	if sniff_card >= 0:
		# sniff peek ends; the sack closes again
		sniff_card = -1
		hold_card = -1
		hold_t = 0.0
		sfx("tap", 0.9)
		return
	if hold_card >= 0:
		var i := hold_card
		hold_card = -1
		hold_t = 0.0
		if _card_at(pos) == i and lock_timer <= 0.0:
			_pick(i)

func _pick(i: int) -> void:
	var card: Dictionary = cards[i]
	if bool(card["up"]) or bool(card["matched"]):
		return
	clock_started = true
	card["up"] = true
	card["big"] = 1.0
	sfx("tap", 1.15)
	# scent burst
	burst(_card_rect(i).get_center() + Vector2(0, -cell * 0.28),
		heap_cols[int(card["kind"])].lightened(0.25), 10, 150.0)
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
		var gained := 100 + (streak - 1) * 20
		var twin := _twin_of(int(card["kind"]))
		var is_twin_pair := twin >= 0 and board_kinds.has(twin)
		if is_twin_pair:
			gained += 50
			popup(Vector2(W() / 2.0, H() - 196.0),
				"Twin spice sorted! +50", accent())
		add_score(gained, _card_rect(i).get_center(), accent())
		burst(_card_rect(i).get_center(), accent(), 20, 270.0)
		burst(_card_rect(first_pick).get_center(), accent(), 20, 270.0)
		sfx("success", 0.95 + float(streak) * 0.06)
		buzz(22)
		first_pick = -1
		if pairs_found >= pairs_total:
			var bonus := int(time_left) * 5 + sniffs * 40
			add_score(bonus, Vector2(W() / 2.0, 420.0), accent())
			game_over(true, "Every spice sorted in %d moves with %ds to spare." \
				% [moves, int(time_left)])
	else:
		streak = 0
		score = maxi(0, score - 10)
		_update_hud()
		if _twin_of(int(a["kind"])) == int(card["kind"]):
			popup(Vector2(W() / 2.0, H() - 196.0),
				"Twin spices! Look closer", Color(1.0, 0.62, 0.4))
			sfx("fail", 1.35)
			buzz(45)
		else:
			sfx("fail", 1.2)
		pending_pair = [first_pick, i]
		lock_timer = 0.80
		first_pick = -1

func tick_game(delta: float) -> void:
	for card in cards:
		var target := 1.0 if (bool(card["up"]) or bool(card["matched"])) else 0.0
		card["flip"] = move_toward(float(card["flip"]), target, delta * 5.4)
		card["big"] = maxf(0.0, float(card["big"]) - delta / 0.95)
	# hold-to-sniff
	if hold_card >= 0 and sniff_card < 0:
		hold_t += delta
		if hold_t >= 0.35:
			if sniffs > 0:
				sniffs -= 1
				score = maxi(0, score - 25)
				_update_hud()
				sniff_card = hold_card
				cards[sniff_card]["big"] = 1.0
				clock_started = true
				popup(Vector2(W() / 2.0, H() - 196.0),
					"Sniff! -25 · %d left" % sniffs, accent())
				burst(_card_rect(sniff_card).get_center() + Vector2(0, -cell * 0.3),
					Color(1.0, 0.88, 0.6, 0.9), 14, 130.0)
				sfx("pop", 1.3)
				buzz(18)
			elif not sniff_warned:
				sniff_warned = true
				popup(Vector2(W() / 2.0, H() - 196.0), "No sniffs left!",
					Color(1.0, 0.55, 0.45))
				sfx("fail", 1.4)
	if sniff_card >= 0:
		cards[sniff_card]["big"] = 1.0
	if lock_timer > 0.0:
		lock_timer -= delta
		if lock_timer <= 0.0 and pending_pair.size() == 2:
			cards[int(pending_pair[0])]["up"] = false
			cards[int(pending_pair[1])]["up"] = false
			pending_pair.clear()
	if clock_started and state == ST_PLAYING:
		time_left -= delta
		if time_left <= 0.0:
			time_left = 0.0
			game_over(false, "The market closed with %d pairs unsorted." \
				% (pairs_total - pairs_found))

func hud_text() -> String:
	return "Pairs %d/%d" % [pairs_found, pairs_total]

# ---------------------------------------------------------------- drawing
func _draw_glyph(c: Control, center: Vector2, kind: int, r: float) -> void:
	var colr: Color = heap_cols[kind].darkened(0.12)
	var dark := Color(0.24, 0.14, 0.08)
	match kind:
		0: # star anise: eight pointed petals
			for k in 8:
				var a := float(k) * TAU / 8.0 - PI / 2.0
				var dir := Vector2(cos(a), sin(a))
				var side := Vector2(-dir.y, dir.x)
				c.draw_polygon(PackedVector2Array([
					center + side * r * 0.20, center + dir * r,
					center - side * r * 0.20]),
					PackedColorArray([colr]))
				c.draw_circle(center + dir * r * 0.62, r * 0.13,
					Color(0.92, 0.78, 0.52))
			c.draw_circle(center, r * 0.24, dark)
		1: # fennel: six oval seeds radiating (twin of star anise)
			for k in 6:
				var a := float(k) * TAU / 6.0 - PI / 2.0
				var dir := Vector2(cos(a), sin(a))
				var p := center + dir * r * 0.55
				var pts := PackedVector2Array()
				for s in 14:
					var t := float(s) / 14.0 * TAU
					var local := Vector2(cos(t) * r * 0.42, sin(t) * r * 0.17)
					pts.append(p + Vector2(local.x * dir.x - local.y * dir.y,
						local.x * dir.y + local.y * dir.x))
				c.draw_polygon(pts, PackedColorArray([colr.lightened(0.18)]))
				c.draw_line(p - dir * r * 0.34, p + dir * r * 0.34,
					dark, 3.0, true)
			c.draw_circle(center, r * 0.16, colr.darkened(0.25))
		2: # cinnamon: two rolled sticks
			for sx in [-0.34, 0.30]:
				var bx: float = center.x + float(sx) * r
				rrect(c, Rect2(bx - r * 0.24, center.y - r * 0.85, r * 0.48, r * 1.7),
					int(r * 0.2), colr, dark, 3)
				c.draw_line(Vector2(bx, center.y - r * 0.8),
					Vector2(bx, center.y + r * 0.8), colr.darkened(0.35), 4.0, true)
				c.draw_arc(Vector2(bx, center.y - r * 0.85), r * 0.17, 0, TAU, 18,
					dark, 3.5, true)
				c.draw_arc(Vector2(bx, center.y - r * 0.85), r * 0.08, 0, TAU, 14,
					colr.lightened(0.3), 3.0, true)
		3: # clove: nail head + stem
			c.draw_line(center + Vector2(0, r * 0.95), center + Vector2(0, -r * 0.25),
				colr, r * 0.30, true)
			c.draw_circle(center + Vector2(0, -r * 0.48), r * 0.42, colr.lightened(0.12))
			c.draw_line(center + Vector2(-r * 0.3, -r * 0.48),
				center + Vector2(r * 0.3, -r * 0.48), dark, 4.0, true)
			c.draw_line(center + Vector2(0, -r * 0.78),
				center + Vector2(0, -r * 0.18), dark, 4.0, true)
			for sx in [-0.62, 0.62]:
				c.draw_line(center + Vector2(sx * r, r * 0.9),
					center + Vector2(sx * r * 0.55, -r * 0.1), colr, r * 0.2, true)
				c.draw_circle(center + Vector2(sx * r * 0.55, -r * 0.3), r * 0.26, colr)
		4: # chili: curved pod
			var pts := PackedVector2Array()
			for s in 17:
				var t := float(s) / 16.0
				var a := lerpf(-2.35, 0.75, t)
				var rad := r * (0.92 - t * 0.30)
				pts.append(center + Vector2(cos(a), sin(a)) * rad)
			for s in range(16, -1, -1):
				var t := float(s) / 16.0
				var a := lerpf(-2.35, 0.75, t)
				var rad := r * (0.92 - t * 0.30) - r * (0.34 - t * 0.26)
				pts.append(center + Vector2(cos(a), sin(a)) * rad)
			c.draw_polygon(pts, PackedColorArray([colr]))
			var stem := center + Vector2(cos(-2.35), sin(-2.35)) * r * 0.80
			c.draw_line(stem, stem + Vector2(-r * 0.12, -r * 0.42),
				Color(0.30, 0.62, 0.28), r * 0.18, true)
			c.draw_circle(stem + Vector2(-r * 0.12, -r * 0.46), r * 0.15,
				Color(0.36, 0.72, 0.32))
		5: # saffron: three wavy threads (twin of chili)
			for k in 3:
				var x0 := center.x + (float(k) - 1.0) * r * 0.5
				var pts := PackedVector2Array()
				for s in 13:
					var t := float(s) / 12.0
					pts.append(Vector2(x0 + sin(t * 6.0 + float(k) * 1.8) * r * 0.16,
						center.y - r * 0.85 + t * r * 1.7))
				c.draw_polyline(pts, colr, r * 0.16, true)
				c.draw_circle(pts[0], r * 0.17, colr.lightened(0.2))
				c.draw_circle(pts[12], r * 0.13, colr.darkened(0.15))
		6: # cardamom: striped green pod
			var pts := PackedVector2Array()
			for s in 21:
				var t := float(s) / 20.0 * TAU
				pts.append(center + Vector2(sin(t) * r * 0.52,
					-cos(t) * r * (0.95 if cos(t) > 0.0 else 0.80)))
			c.draw_polygon(pts, PackedColorArray([colr]))
			for k in 3:
				var fx := (float(k) - 1.0) * r * 0.26
				c.draw_line(center + Vector2(fx, -r * 0.78),
					center + Vector2(fx * 1.15, r * 0.66), colr.darkened(0.32), 4.0, true)
			c.draw_line(center + Vector2(0, -r * 0.95),
				center + Vector2(r * 0.14, -r * 1.12), dark, 4.0, true)
		7: # bay leaf: leaf with vein (twin of cardamom)
			var leaf := PackedVector2Array()
			for s in 13:
				var t := float(s) / 12.0
				leaf.append(center + Vector2(sin(t * PI) * r * 0.5,
					lerpf(-r * 0.95, r * 0.95, t)))
			for s in range(12, -1, -1):
				var t := float(s) / 12.0
				leaf.append(center + Vector2(-sin(t * PI) * r * 0.5,
					lerpf(-r * 0.95, r * 0.95, t)))
			c.draw_polygon(leaf, PackedColorArray([colr]))
			c.draw_line(center + Vector2(0, -r * 0.92),
				center + Vector2(0, r * 0.92), colr.lightened(0.35), 4.0, true)
			for k in 4:
				var fy := -r * 0.55 + float(k) * r * 0.36
				c.draw_line(Vector2(center.x, center.y + fy),
					Vector2(center.x + r * 0.34, center.y + fy - r * 0.18),
					colr.lightened(0.3), 3.0, true)
				c.draw_line(Vector2(center.x, center.y + fy),
					Vector2(center.x - r * 0.34, center.y + fy - r * 0.18),
					colr.lightened(0.3), 3.0, true)
		8: # peppercorn: dark cluster
			for p in [Vector2(0, -0.42), Vector2(-0.48, -0.05), Vector2(0.48, -0.05),
					Vector2(-0.26, 0.42), Vector2(0.28, 0.44), Vector2(0, 0.05)]:
				var pc: Vector2 = center + p * r
				c.draw_circle(pc, r * 0.34, colr)
				c.draw_circle(pc + Vector2(-r * 0.1, -r * 0.12), r * 0.09,
					Color(1, 1, 1, 0.55))
		9: # mustard: small pale dots in a ring (twin of peppercorn)
			c.draw_arc(center, r * 0.78, 0, TAU, 32, colr.darkened(0.2), 4.0, true)
			for k in 9:
				var a := float(k) * TAU / 9.0
				c.draw_circle(center + Vector2(cos(a), sin(a)) * r * 0.55,
					r * 0.17, colr)
			c.draw_circle(center, r * 0.20, colr.lightened(0.15))
			c.draw_circle(center + Vector2(-r * 0.28, r * 0.28), r * 0.15, colr)
			c.draw_circle(center + Vector2(r * 0.3, -r * 0.3), r * 0.15, colr)
		10: # coriander: round ribbed seed
			c.draw_circle(center, r * 0.80, colr)
			for k in 5:
				var fx := (float(k) - 2.0) * r * 0.30
				var hh := sqrt(maxf(0.05, 0.64 - pow(fx / r, 2.0))) * r
				c.draw_line(center + Vector2(fx, -hh * 0.92),
					center + Vector2(fx, hh * 0.92), colr.darkened(0.3), 4.0, true)
			c.draw_circle(center + Vector2(0, -r * 0.8), r * 0.13, dark)
		11: # cumin: three long ridged seeds (twin of coriander)
			for k in 3:
				var x0 := center.x + (float(k) - 1.0) * r * 0.52
				var pts := PackedVector2Array()
				for s in 15:
					var t := float(s) / 14.0 * TAU
					pts.append(Vector2(x0 + sin(t) * r * 0.20,
						center.y - cos(t) * r * 0.88))
				c.draw_polygon(pts, PackedColorArray([colr]))
				c.draw_line(Vector2(x0, center.y - r * 0.8),
					Vector2(x0, center.y + r * 0.8), colr.darkened(0.35), 3.5, true)
		12: # turmeric: orange root fingers
			for k in 4:
				var a := -PI / 2.0 + (float(k) - 1.5) * 0.62
				var dir := Vector2(cos(a), sin(a))
				var p := center + Vector2(0, r * 0.35) + dir * r * 0.52
				c.draw_line(center + Vector2(0, r * 0.42), p, colr, r * 0.34, true)
				c.draw_circle(p, r * 0.21, colr.lightened(0.12))
			c.draw_circle(center + Vector2(0, r * 0.45), r * 0.34, colr.darkened(0.12))
		13: # ginger: knobbly tan root (twin of turmeric)
			for p in [Vector2(-0.42, 0.25), Vector2(0.05, -0.15), Vector2(0.48, 0.3),
					Vector2(-0.1, 0.5), Vector2(0.35, -0.45)]:
				c.draw_circle(center + p * r, r * 0.40, colr)
			for p in [Vector2(-0.42, 0.25), Vector2(0.05, -0.15), Vector2(0.48, 0.3)]:
				c.draw_arc(center + p * r, r * 0.24, 0.4, 2.6, 14,
					colr.darkened(0.28), 3.5, true)
		_: # nutmeg: crosshatched oval
			var pts := PackedVector2Array()
			for s in 21:
				var t := float(s) / 20.0 * TAU
				pts.append(center + Vector2(sin(t) * r * 0.66, -cos(t) * r * 0.9))
			c.draw_polygon(pts, PackedColorArray([colr]))
			for k in 4:
				var fy := -r * 0.55 + float(k) * r * 0.36
				c.draw_line(center + Vector2(-r * 0.5, fy),
					center + Vector2(r * 0.5, fy + r * 0.22), colr.lightened(0.32), 3.5, true)
				c.draw_line(center + Vector2(-r * 0.5, fy + r * 0.22),
					center + Vector2(r * 0.5, fy), colr.darkened(0.3), 3.5, true)

func _draw_sack(c: Control, rect: Rect2, i: int) -> void:
	var card: Dictionary = cards[i]
	var kind := int(card["kind"])
	var flip := float(card["flip"])
	var sniffing := sniff_card == i
	var show_face := flip > 0.5 or sniffing
	var squash := absf(flip * 2.0 - 1.0)
	if sniffing:
		squash = 1.0
	var w2 := rect.size.x * maxf(squash, 0.08)
	var r2 := Rect2(rect.get_center() - Vector2(w2 / 2.0, rect.size.y / 2.0),
		Vector2(w2, rect.size.y))
	var ctr := rect.get_center()
	# shadow
	c.draw_circle(Vector2(ctr.x, rect.position.y + rect.size.y - 4.0),
		rect.size.x * 0.36, Color(0, 0, 0, 0.25))
	var burlap: Color = burlaps[i % burlaps.size()]
	var border := Color(0.42, 0.30, 0.16)
	if bool(card["matched"]):
		border = accent()
	elif sniffing:
		border = Color.WHITE
	elif hold_card == i:
		border = accent()
	# sack body: bulging trapezoid
	var body := PackedVector2Array([
		Vector2(r2.position.x + r2.size.x * 0.16, r2.position.y + r2.size.y * 0.30),
		Vector2(r2.position.x + r2.size.x * 0.84, r2.position.y + r2.size.y * 0.30),
		Vector2(r2.position.x + r2.size.x * 0.97, r2.position.y + r2.size.y * 0.82),
		Vector2(r2.position.x + r2.size.x * 0.88, r2.position.y + r2.size.y * 0.97),
		Vector2(r2.position.x + r2.size.x * 0.12, r2.position.y + r2.size.y * 0.97),
		Vector2(r2.position.x + r2.size.x * 0.03, r2.position.y + r2.size.y * 0.82)])
	c.draw_polygon(body, PackedColorArray([burlap]))
	# stitching
	if squash > 0.4:
		for fx in [0.24, 0.76]:
			var sx: float = r2.position.x + r2.size.x * float(fx)
			for s in 5:
				var sy := r2.position.y + r2.size.y * (0.42 + float(s) * 0.11)
				c.draw_line(Vector2(sx - 6.0, sy), Vector2(sx + 6.0, sy),
					Color(0.45, 0.33, 0.18, 0.7), 3.0, true)
	# neck band (family tint clue, always visible)
	var band_y := r2.position.y + r2.size.y * 0.24
	rrect(c, Rect2(r2.position.x + r2.size.x * 0.20, band_y,
		r2.size.x * 0.60, r2.size.y * 0.11), 6, band_cols[kind],
		Color(0, 0, 0, 0.30), 2)
	if show_face:
		# open top with a heap of spice
		var heap_c := Vector2(ctr.x, r2.position.y + r2.size.y * 0.20)
		var heap := PackedVector2Array()
		for s in 17:
			var t := float(s) / 16.0
			heap.append(Vector2(lerpf(ctr.x - r2.size.x * 0.30,
				ctr.x + r2.size.x * 0.30, t),
				heap_c.y - sin(t * PI) * rect.size.y * 0.13))
		heap.append(Vector2(ctr.x + r2.size.x * 0.30, heap_c.y + 6.0))
		heap.append(Vector2(ctr.x - r2.size.x * 0.30, heap_c.y + 6.0))
		c.draw_polygon(heap, PackedColorArray([heap_cols[kind]]))
		c.draw_circle(heap_c + Vector2(-r2.size.x * 0.12, -rect.size.y * 0.07),
			5.0, heap_cols[kind].lightened(0.35))
		c.draw_circle(heap_c + Vector2(r2.size.x * 0.10, -rect.size.y * 0.09),
			4.0, heap_cols[kind].lightened(0.3))
		if squash > 0.35:
			# scent glyph: flashes big, then shrinks; name fades with it
			var big := float(card["big"])
			var gr := cell * 0.20 * (1.0 + big * 0.34)
			var gctr := Vector2(ctr.x, r2.position.y + r2.size.y * 0.60)
			c.draw_circle(gctr, gr * 1.22, Color(1.0, 0.96, 0.86, 0.92))
			c.draw_arc(gctr, gr * 1.22, 0, TAU, 36,
				heap_cols[kind].darkened(0.1), 4.0, true)
			_draw_glyph(c, gctr, kind, gr)
			if big > 0.03:
				var nalpha := clampf(big * 1.4, 0.0, 1.0)
				var pill_w := float(spice_names[kind].length()) * 15.0 + 26.0
				rrect(c, Rect2(ctr.x - pill_w / 2.0,
					rect.position.y + rect.size.y - 17.0, pill_w, 34.0), 17,
					Color(1.0, 0.96, 0.86, nalpha), Color(0.42, 0.30, 0.16, nalpha), 2)
				dtext(c, spice_names[kind],
					Vector2(ctr.x, rect.position.y + rect.size.y),
					25, Color(0.30, 0.16, 0.08, nalpha))
			# scent swirls while sniffing / just flipped
			if sniffing or big > 0.55:
				for k in 3:
					var sx := ctr.x + (float(k) - 1.0) * cell * 0.20
					var pts := PackedVector2Array()
					for s in 9:
						var t := float(s) / 8.0
						pts.append(Vector2(sx + sin(t * 5.0 + time_alive * 4.0 \
							+ float(k) * 2.0) * 9.0,
							heap_c.y - 14.0 - t * cell * 0.30))
					c.draw_polyline(pts, Color(1.0, 0.90, 0.66, 0.75), 4.5, true)
	else:
		# tied neck + knot
		if squash > 0.4:
			var neck := PackedVector2Array([
				Vector2(ctr.x - r2.size.x * 0.17, band_y),
				Vector2(ctr.x + r2.size.x * 0.17, band_y),
				Vector2(ctr.x + r2.size.x * 0.26, r2.position.y + r2.size.y * 0.06),
				Vector2(ctr.x - r2.size.x * 0.26, r2.position.y + r2.size.y * 0.06)])
			c.draw_polygon(neck, PackedColorArray([burlap.darkened(0.10)]))
			c.draw_circle(Vector2(ctr.x, band_y - 2.0), rect.size.x * 0.075,
				Color(0.50, 0.36, 0.20))
			c.draw_line(Vector2(ctr.x, band_y),
				Vector2(ctr.x - r2.size.x * 0.20, band_y + rect.size.y * 0.16),
				Color(0.50, 0.36, 0.20), 5.0, true)
			c.draw_line(Vector2(ctr.x, band_y),
				Vector2(ctr.x + r2.size.x * 0.18, band_y + rect.size.y * 0.14),
				Color(0.50, 0.36, 0.20), 5.0, true)
			# faint question stitch on the body
			dtext(c, "?", Vector2(ctr.x, r2.position.y + r2.size.y * 0.66),
				int(cell * 0.34), Color(0.48, 0.36, 0.20, 0.55))
	# hold progress ring
	if hold_card == i and sniff_card < 0 and hold_t > 0.02:
		c.draw_arc(ctr, rect.size.x * 0.46, -PI / 2.0,
			-PI / 2.0 + TAU * clampf(hold_t / 0.35, 0.0, 1.0), 36,
			accent(), 7.0, true)
	if bool(card["matched"]):
		c.draw_arc(ctr, rect.size.x * 0.47, 0, TAU, 40,
			Color(accent(), 0.85), 5.0, true)
		c.draw_polygon(star_points(Vector2(rect.position.x + rect.size.x - 16.0,
			rect.position.y + 16.0), 15, 7), PackedColorArray([accent()]))

func _draw_market(c: Control) -> void:
	var w := W()
	var h := H()
	# striped awning across the top of the stall
	for i in 12:
		var ax := float(i) * w / 12.0
		var acol := Color(0.78, 0.30, 0.20) if i % 2 == 0 else Color(0.94, 0.85, 0.68)
		c.draw_polygon(PackedVector2Array([Vector2(ax, 196), Vector2(ax + w / 12.0, 196),
			Vector2(ax + w / 12.0 - 8.0, 238), Vector2(ax + 8.0, 238)]),
			PackedColorArray([Color(acol, 0.85)]))
		c.draw_circle(Vector2(ax + w / 24.0, 238), w / 24.0 - 4.0, Color(acol, 0.85))
	# hanging lanterns
	for lx in [64.0, w - 64.0]:
		c.draw_line(Vector2(lx, 232), Vector2(lx, 258), Color(0.2, 0.1, 0.05), 4.0, true)
		var sway := sin(time_alive * 1.8 + lx) * 5.0
		c.draw_circle(Vector2(lx + sway, 286), 36, Color(1.0, 0.72, 0.30, 0.20))
		rrect(c, Rect2(lx + sway - 21.0, 258, 42, 54), 18,
			Color(0.95, 0.62, 0.20), Color(0.55, 0.32, 0.10), 3)
		c.draw_circle(Vector2(lx + sway, 285), 12, Color(1.0, 0.88, 0.52))
	# counter + spice bowls along the bottom
	c.draw_rect(Rect2(0, h - 128.0, w, 128), Color(0.32, 0.18, 0.10))
	c.draw_rect(Rect2(0, h - 128.0, w, 14), Color(0.48, 0.28, 0.15))
	var bowl_kinds := [4, 12, 6, 0, 9]
	for i in 5:
		var bx := 84.0 + float(i) * 138.0
		var by := h - 96.0
		var heap := PackedVector2Array()
		for s in 13:
			var t := float(s) / 12.0
			heap.append(Vector2(lerpf(bx - 44.0, bx + 44.0, t),
				by - 18.0 - sin(t * PI) * 30.0))
		heap.append(Vector2(bx + 44.0, by - 12.0))
		heap.append(Vector2(bx - 44.0, by - 12.0))
		c.draw_polygon(heap, PackedColorArray([heap_cols[bowl_kinds[i]]]))
		c.draw_polygon(PackedVector2Array([Vector2(bx - 54, by - 16),
			Vector2(bx + 54, by - 16), Vector2(bx + 34, by + 26),
			Vector2(bx - 34, by + 26)]), PackedColorArray([Color(0.55, 0.36, 0.20)]))
		c.draw_rect(Rect2(bx - 54, by - 20, 108, 9), Color(0.70, 0.48, 0.28))

func _draw_panel(c: Control) -> void:
	var w := W()
	rrect(c, Rect2(28, 98, w - 56, 92), 24, panel_col(), Color(1, 1, 1, 0.20), 2)
	# market clock
	dtext(c, "Market %ds" % int(ceil(time_left)), Vector2(168, 130), 31,
		Color(1.0, 0.52, 0.42) if time_left < 15.0 and clock_started else ink())
	var frac := clampf(time_left / time_total, 0.0, 1.0)
	rrect(c, Rect2(52, 144, 300, 17), 8, Color(0, 0, 0, 0.45))
	if frac > 0.01:
		rrect(c, Rect2(52, 144, 300.0 * frac, 17), 8,
			Color(0.95, 0.40, 0.32) if time_left < 15.0 else accent())
	# sniffs: scent-swirl icons + count
	dtext(c, "Sniffs", Vector2(452, 130), 28, ink())
	for i in 6:
		var sx := 540.0 + float(i) * 26.0
		var scol := accent() if i < sniffs else Color(1, 1, 1, 0.18)
		var pts := PackedVector2Array()
		for s in 7:
			var t := float(s) / 6.0
			pts.append(Vector2(sx + sin(t * 5.0) * 5.0, 142.0 - t * 30.0))
		c.draw_polyline(pts, scol, 4.0, true)
	dtext(c, "Moves %d" % moves, Vector2(140, 176), 24, Color(1, 1, 1, 0.8), false)
	dtext(c, "Streak x%d" % maxi(streak, 1), Vector2(560, 176), 24,
		accent() if streak >= 2 else Color(1, 1, 1, 0.7), false)

func draw_game(c: Control) -> void:
	_layout()
	_draw_market(c)
	_draw_panel(c)
	var board_bottom := origin.y + cell * float(rows)
	var msg := "Match the scent glyphs — twins included"
	if not clock_started:
		msg = "Tap a sack to open the market"
	elif sniff_card >= 0:
		msg = "Sniffing… release to close the sack"
	elif first_pick >= 0:
		msg = "Now find its twin sack"
	dtext(c, msg, Vector2(W() / 2.0, board_bottom + 42.0), 29,
		Color(1, 1, 1, 0.85), false)
	for i in cards.size():
		_draw_sack(c, _card_rect(i), i)

func draw_menu_art(c: Control) -> void:
	var center := Vector2(W() * 0.5, H() * 0.365)
	var bob := sin(time_alive * 1.9) * 6.0
	c.draw_circle(center + Vector2(0, 8), 156.0, Color(accent(), 0.14))
	c.draw_circle(center + Vector2(0, 8), 124.0, Color(accent2(), 0.13))
	# awning
	for i in 7:
		var ax := center.x - 168.0 + float(i) * 48.0
		var acol := Color(0.78, 0.30, 0.20) if i % 2 == 0 else Color(0.94, 0.85, 0.68)
		c.draw_polygon(PackedVector2Array([
			Vector2(ax, center.y - 142.0 + bob), Vector2(ax + 48.0, center.y - 142.0 + bob),
			Vector2(ax + 42.0, center.y - 106.0 + bob), Vector2(ax + 6.0, center.y - 106.0 + bob)]),
			PackedColorArray([acol]))
	# three sacks, middle one open with a star-anise glyph
	var saved_cards := cards
	var saved_cell := cell
	cards = [
		{"kind": 4, "up": false, "matched": false, "flip": 0.0, "big": 0.0},
		{"kind": 0, "up": true, "matched": false, "flip": 1.0, "big": 0.0},
		{"kind": 6, "up": false, "matched": false, "flip": 0.0, "big": 0.0}]
	cell = 150.0
	_draw_sack(c, Rect2(center + Vector2(-196, -52 + bob), Vector2(128, 150)), 0)
	_draw_sack(c, Rect2(center + Vector2(-72, -78 + bob), Vector2(144, 178)), 1)
	_draw_sack(c, Rect2(center + Vector2(72, -52 + bob), Vector2(128, 150)), 2)
	cards = saved_cards
	cell = saved_cell
	# spice bowls
	for spec in [[-128.0, 12], [0.0, 4], [128.0, 6]]:
		var bx := center.x + float(spec[0])
		var by := center.y + 138.0 + bob
		var heap := PackedVector2Array()
		for s in 13:
			var t := float(s) / 12.0
			heap.append(Vector2(lerpf(bx - 42.0, bx + 42.0, t),
				by - 14.0 - sin(t * PI) * 28.0))
		heap.append(Vector2(bx + 42.0, by - 8.0))
		heap.append(Vector2(bx - 42.0, by - 8.0))
		c.draw_polygon(heap, PackedColorArray([heap_cols[int(spec[1])]]))
		c.draw_polygon(PackedVector2Array([Vector2(bx - 52, by - 12),
			Vector2(bx + 52, by - 12), Vector2(bx + 32, by + 24),
			Vector2(bx - 32, by + 24)]), PackedColorArray([Color(0.55, 0.36, 0.20)]))
	c.draw_polygon(star_points(center + Vector2(-158, -84 + bob), 18, 8),
		PackedColorArray([accent()]))

func _bot_tap(i: int) -> void:
	var pos := _card_rect(i).get_center()
	press(pos)
	release(pos)

func selftest_step(i: int) -> void:
	# remember every glyph actually seen (flipped or sniffed)
	for idx in cards.size():
		if bool(cards[idx]["up"]) or bool(cards[idx]["matched"]) or sniff_card == idx:
			bot_seen[idx] = int(cards[idx]["kind"])
	# opening move: hold-sniff the first sack (shows the sniff in shot 1)
	if not bot_sniff_done:
		if i == 0:
			press(_card_rect(0).get_center())
		elif i >= 19:
			release(_card_rect(0).get_center())
			bot_sniff_done = true
			bot_next_i = i + 7
		return
	if lock_timer > 0.0 or i < bot_next_i:
		return
	bot_next_i = i + 8
	if first_pick >= 0:
		var want := int(cards[first_pick]["kind"])
		# flip the remembered mate if seen before
		for b in cards.size():
			if b != first_pick and not bool(cards[b]["matched"]) \
					and not bool(cards[b]["up"]) and int(bot_seen[b]) == want:
				_bot_tap(b)
				return
		# otherwise explore an unseen sack
		for b in cards.size():
			if b != first_pick and not bool(cards[b]["matched"]) \
					and not bool(cards[b]["up"]) and int(bot_seen[b]) < 0:
				_bot_tap(b)
				return
		for b in cards.size():
			if b != first_pick and not bool(cards[b]["matched"]) \
					and not bool(cards[b]["up"]):
				_bot_tap(b)
				return
	else:
		# start from a sack whose mate is already remembered, else explore
		for a in cards.size():
			if bool(cards[a]["matched"]) or bool(cards[a]["up"]) \
					or int(bot_seen[a]) < 0:
				continue
			for b in cards.size():
				if b != a and not bool(cards[b]["matched"]) \
						and not bool(cards[b]["up"]) \
						and int(bot_seen[b]) == int(bot_seen[a]):
					_bot_tap(a)
					return
		for a in cards.size():
			if not bool(cards[a]["matched"]) and not bool(cards[a]["up"]) \
					and int(bot_seen[a]) < 0:
				_bot_tap(a)
				return
		for a in cards.size():
			if not bool(cards[a]["matched"]) and not bool(cards[a]["up"]):
				_bot_tap(a)
				return
