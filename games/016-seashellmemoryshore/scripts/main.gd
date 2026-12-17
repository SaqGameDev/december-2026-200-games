# Seashell Memory Shore — flip-and-match shell pairs on the sand. The tide
# is the twist: every so often a wave sweeps the board and flips one
# revealed-but-unmatched shell back over, so memorised positions decay.
# If nothing is revealed, the wave leaves foam covering the whole board.
extends "res://scripts/core.gd"

var cols: int = 4
var rows: int = 3
var cards: Array = []      # {kind, up, matched, flip(0..1), golden}
var first_pick: int = -1
var lock_timer: float = 0.0
var pending_pair: Array = []
var moves: int = 0
var pairs_found: int = 0
var pairs_total: int = 6
var streak: int = 0
var time_left: float = 80.0
var total_time: float = 80.0
var preview: float = 0.0
var cell: float = 140.0
var origin := Vector2.ZERO
var wave_timer: float = 5.0
var wave_interval: float = 11.6
var wave_phase: float = -1.0   # -1 idle, 0..1 sweeping the board
var wave_applied: bool = false
var wave_warned: bool = false
var foam_cover: float = 0.0
var bot_next_i: int = 18
var bot_wrong_done: bool = false
var shell_cols: Array[Color] = [
	Color(1.0, 0.80, 0.25), Color(0.98, 0.55, 0.62), Color(0.55, 0.85, 0.95),
	Color(1.0, 0.55, 0.30), Color(0.96, 0.92, 0.82), Color(0.72, 0.48, 1.0),
	Color(0.30, 0.42, 0.85), Color(0.95, 0.78, 0.55), Color(0.90, 0.45, 0.40),
	Color(0.55, 0.72, 0.60), Color(0.98, 0.68, 0.80), Color(0.35, 0.90, 0.78)]

func game_config() -> Dictionary:
	return {
		"title": "Seashell Memory Shore",
		"subtitle": "Match the shells before the tide turns.",
		"howto": "Tap two shells to flip them. Matching pairs stay face up — clear the whole shore before time runs out.\n\nYou get a short preview peek when each level starts: memorise fast!\n\nMind the tide. Every so often a wave sweeps in and flips one revealed-but-unmatched shell back over, breaking your streak. If nothing is revealed, foam covers the whole board instead. Watch the wave meter and finish your pair before it lands.\n\nConsecutive matches build a streak multiplier. The golden shell pair pays a big bonus. Boards grow and waves come faster as levels rise.",
		"hint": "Tap shells to find matching pairs",
		"motif": "shell",
		"has_levels": true,
		"bg_top": Color(0.30, 0.72, 0.92), "bg_bot": Color(0.98, 0.85, 0.58),
		"accent": Color(0.95, 0.42, 0.38), "accent2": Color(0.10, 0.62, 0.72),
		"panel": Color(0.08, 0.38, 0.52, 0.94),
	}

func _layout() -> void:
	cell = minf(minf((W() - 64.0) / float(cols), (H() - 470.0) / float(rows)), 152.0)
	origin = Vector2((W() - cell * float(cols)) / 2.0, 258.0)

func _board_rect() -> Rect2:
	return Rect2(origin, Vector2(cell * float(cols), cell * float(rows)))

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
	var kinds: Array = []
	for k in pairs_total:
		kinds.append(k)
		kinds.append(k)
	kinds.shuffle()
	cards.clear()
	for i in kinds.size():
		cards.append({"kind": int(kinds[i]), "up": true, "matched": false,
			"flip": 1.0, "golden": int(kinds[i]) == 0})
	first_pick = -1
	pending_pair.clear()
	lock_timer = 0.0
	moves = 0
	pairs_found = 0
	streak = 0
	total_time = 42.0 + float(pairs_total) * 7.0 - float(mini(level, 12)) * 2.0
	time_left = total_time
	preview = 2.4
	wave_interval = clampf(12.5 - float(level) * 0.9, 6.0, 12.5)
	wave_timer = 4.5  # first tide comes sooner, teaching the mechanic
	wave_phase = -1.0
	wave_applied = false
	wave_warned = false
	foam_cover = 0.0
	bot_next_i = 18
	bot_wrong_done = false
	_layout()

func _card_rect(i: int) -> Rect2:
	var x := i % cols
	var y := i / cols
	return Rect2(origin + Vector2(float(x) * cell + 7.0, float(y) * cell + 7.0),
		Vector2(cell - 14.0, cell - 14.0))

func press(pos: Vector2) -> void:
	if preview > 0.0 or lock_timer > 0.0 or foam_cover > 0.0:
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
	var a: Dictionary = cards[first_pick]
	if int(a["kind"]) == int(card["kind"]):
		a["matched"] = true
		card["matched"] = true
		pairs_found += 1
		streak += 1
		var base := 180 if bool(card["golden"]) else 70
		add_score(base * streak, _card_rect(i).get_center(),
			Color(1.0, 0.82, 0.30) if bool(card["golden"]) else accent2())
		var colr: Color = shell_cols[int(card["kind"]) % shell_cols.size()]
		burst(_card_rect(i).get_center(), colr, 16, 240.0)
		burst(_card_rect(first_pick).get_center(), colr, 16, 240.0)
		sfx("success", 0.95 + float(streak) * 0.06)
		buzz(20)
		if streak >= 3:
			popup(Vector2(W() / 2.0, 226.0), "Streak x%d!" % streak, accent())
		first_pick = -1
		if pairs_found >= pairs_total:
			add_score(int(time_left) * 8, Vector2(W() / 2.0, 300.0), accent())
			game_over(true, "Every shell matched in %d moves, tide and all." % moves)
	else:
		streak = 0
		pending_pair = [first_pick, i]
		lock_timer = 0.62
		first_pick = -1
		sfx("fail", 1.35)

func _apply_wave() -> void:
	var candidates: Array = []
	for i in cards.size():
		var card: Dictionary = cards[i]
		if bool(card["up"]) and not bool(card["matched"]):
			candidates.append(i)
	if candidates.size() > 0:
		var idx := int(candidates[rng.randi_range(0, candidates.size() - 1)])
		cards[idx]["up"] = false
		if first_pick == idx:
			first_pick = -1
		if idx in pending_pair:
			pending_pair.erase(idx)
		streak = 0
		popup(_card_rect(idx).get_center() + Vector2(0, -cell * 0.42),
			"Washed back!", accent2())
		burst(_card_rect(idx).get_center(), Color(0.85, 0.96, 1.0), 20, 260.0)
		sfx("bounce", 0.65)
		buzz(35)
	else:
		foam_cover = 1.7
		popup(Vector2(W() / 2.0, 226.0), "Foam covers the shore!", accent2())
		sfx("bounce", 0.55)
		buzz(35)

func tick_game(delta: float) -> void:
	for card in cards:
		var target := 1.0 if (bool(card["up"]) or bool(card["matched"])) else 0.0
		card["flip"] = move_toward(float(card["flip"]), target, delta * 5.2)
	if preview > 0.0:
		preview -= delta
		if preview <= 0.0:
			for card in cards:
				if not bool(card["matched"]):
					card["up"] = false
			sfx("select")
		return
	if lock_timer > 0.0:
		lock_timer -= delta
		if lock_timer <= 0.0:
			for idx in pending_pair:
				cards[int(idx)]["up"] = false
			pending_pair.clear()
	if foam_cover > 0.0:
		foam_cover -= delta
	# the tide: warn, sweep, flip one revealed shell (or foam the board)
	if wave_phase >= 0.0:
		wave_phase += delta / 1.15
		if not wave_applied and wave_phase >= 0.45:
			wave_applied = true
			_apply_wave()
		if wave_phase >= 1.0:
			wave_phase = -1.0
			wave_timer = wave_interval
			wave_warned = false
	else:
		wave_timer -= delta
		if wave_timer <= 1.5 and not wave_warned:
			wave_warned = true
			popup(Vector2(W() / 2.0, 226.0), "Wave coming!", accent())
			sfx("bounce", 0.5)
		if wave_timer <= 0.0:
			wave_phase = 0.0
			wave_applied = false
			sfx("shoot", 0.45)
			buzz(30)
	time_left -= delta
	if time_left <= 0.0:
		time_left = 0.0
		game_over(false, "The tide took the light with %d pairs still hidden." % (pairs_total - pairs_found))

func hud_text() -> String:
	return "Level %d • %d/%d" % [level, pairs_found, pairs_total]

# ---------------------------------------------------------------- drawing
func _fan_points(center: Vector2, r: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	var hinge := center + Vector2(0, r * 0.78)
	for i in 13:
		var a := PI + PI * float(i) / 12.0
		pts.append(hinge + Vector2(cos(a), sin(a) * 1.18) * r)
	pts.append(hinge)
	return pts

func _draw_shell(c: Control, center: Vector2, kind: int, r: float) -> void:
	var colr: Color = shell_cols[kind % shell_cols.size()]
	var dark := colr.darkened(0.30)
	match kind % 12:
		0, 1: # scallop fan (kind 0 is the golden one)
			var hinge := center + Vector2(0, r * 0.78)
			c.draw_polygon(_fan_points(center, r), PackedColorArray([colr]))
			for i in 7:
				var a := PI + PI * float(i) / 6.0
				c.draw_line(hinge, hinge + Vector2(cos(a), sin(a) * 1.18) * r * 0.96, dark, 3.5, true)
			c.draw_arc(hinge, r * 0.62, PI, TAU, 20, Color(1, 1, 1, 0.55), 4.0, true)
			c.draw_circle(hinge, r * 0.16, dark)
			if kind % 12 == 0:
				c.draw_polygon(star_points(center + Vector2(0, -r * 0.18), r * 0.30, r * 0.14),
					PackedColorArray([Color(1, 1, 1, 0.9)]))
		2: # clam: ridged half-disc
			var pts := PackedVector2Array()
			for i in 17:
				var a := PI * float(i) / 16.0
				pts.append(center + Vector2(cos(a) * r, -sin(a) * r * 0.82 + r * 0.42))
			c.draw_polygon(pts, PackedColorArray([colr]))
			for k in 3:
				c.draw_arc(center + Vector2(0, r * 0.42), r * (0.78 - float(k) * 0.24),
					PI, TAU, 20, dark, 4.0, true)
			c.draw_line(center + Vector2(-r, r * 0.42), center + Vector2(r, r * 0.42), dark, 5.0, true)
		3: # starfish
			c.draw_polygon(star_points(center, r * 1.02, r * 0.48, -PI / 2.0 + 0.2),
				PackedColorArray([colr]))
			for i in 5:
				var a := -PI / 2.0 + 0.2 + float(i) * TAU / 5.0
				c.draw_circle(center + Vector2(cos(a), sin(a)) * r * 0.58, r * 0.11,
					Color(1, 1, 1, 0.75))
			c.draw_circle(center, r * 0.17, dark)
		4: # sand dollar
			c.draw_circle(center, r * 0.92, colr)
			c.draw_arc(center, r * 0.92, 0, TAU, 32, dark, 4.0, true)
			for i in 5:
				var a := -PI / 2.0 + float(i) * TAU / 5.0
				c.draw_circle(center + Vector2(cos(a), sin(a)) * r * 0.42, r * 0.16,
					Color(0.78, 0.70, 0.55))
			c.draw_circle(center, r * 0.13, Color(0.78, 0.70, 0.55))
		5: # cone shell with bands and spots
			c.draw_polygon(PackedVector2Array([
				center + Vector2(-r * 0.72, -r * 0.62), center + Vector2(r * 0.72, -r * 0.62),
				center + Vector2(r * 0.30, r * 0.88), center + Vector2(-r * 0.30, r * 0.88)]),
				PackedColorArray([colr]))
			for k in 3:
				var yy := -r * 0.30 + float(k) * r * 0.42
				var half := r * (0.62 - float(k) * 0.13)
				c.draw_line(center + Vector2(-half, yy), center + Vector2(half, yy),
					Color(1, 1, 1, 0.65), 6.0, true)
			for p in [Vector2(-0.34, -0.46), Vector2(0.30, -0.08), Vector2(-0.16, 0.34)]:
				c.draw_circle(center + p * r, r * 0.10, dark)
		6: # mussel teardrop
			var pts := PackedVector2Array()
			for i in 21:
				var t := float(i) / 20.0
				var a := t * TAU
				var rad := r * (0.42 + 0.58 * (0.5 - 0.5 * cos(a)))
				pts.append(center + Vector2(sin(a) * rad * 0.72, -cos(a) * r * 0.95))
			c.draw_polygon(pts, PackedColorArray([colr]))
			c.draw_line(center + Vector2(-r * 0.18, -r * 0.55), center + Vector2(-r * 0.30, r * 0.45),
				Color(1, 1, 1, 0.55), 5.0, true)
			c.draw_arc(center + Vector2(0, r * 0.30), r * 0.52, PI * 0.15, PI * 0.85, 16, dark, 4.0, true)
		7: # cowrie with toothed slit
			c.draw_circle(center + Vector2(-r * 0.28, 0), r * 0.62, colr)
			c.draw_circle(center + Vector2(r * 0.28, 0), r * 0.62, colr)
			c.draw_rect(Rect2(center + Vector2(-r * 0.28, -r * 0.62), Vector2(r * 0.56, r * 1.24)), colr)
			c.draw_line(center + Vector2(0, -r * 0.72), center + Vector2(0, r * 0.72), dark, 6.0, true)
			for k in 6:
				var yy := -r * 0.55 + float(k) * r * 0.22
				c.draw_line(center + Vector2(-r * 0.20, yy), center + Vector2(r * 0.20, yy),
					Color(1, 1, 1, 0.8), 4.0, true)
			for p in [Vector2(-0.52, -0.36), Vector2(0.52, 0.30), Vector2(-0.48, 0.44)]:
				c.draw_circle(center + p * r, r * 0.11, dark)
		8: # whelk: stacked whorls over a striped body
			c.draw_circle(center + Vector2(0, r * 0.34), r * 0.66, colr)
			c.draw_circle(center + Vector2(-r * 0.10, -r * 0.28), r * 0.46, colr.lightened(0.12))
			c.draw_circle(center + Vector2(r * 0.06, -r * 0.68), r * 0.28, colr.lightened(0.24))
			for k in 3:
				var yy := r * (0.06 + float(k) * 0.30)
				c.draw_arc(center + Vector2(0, yy - r * 0.28), r * 0.60, PI * 0.12, PI * 0.88, 18, dark, 5.0, true)
			c.draw_circle(center + Vector2(r * 0.30, r * 0.52), r * 0.20, Color(0.25, 0.16, 0.14))
		9: # oyster: layered rough oval
			for k in 3:
				var rr := r * (0.95 - float(k) * 0.26)
				c.draw_circle(center + Vector2(-rr * 0.30, 0), rr * 0.72, colr.darkened(float(k) * 0.10))
				c.draw_circle(center + Vector2(rr * 0.30, 0), rr * 0.72, colr.darkened(float(k) * 0.10))
			c.draw_circle(center, r * 0.20, Color(0.98, 0.96, 0.92))
			c.draw_circle(center + Vector2(-r * 0.07, -r * 0.07), r * 0.08, Color(1, 1, 1))
		10: # moon snail spiral
			c.draw_circle(center, r * 0.88, colr)
			c.draw_arc(center, r * 0.88, 0, TAU, 32, dark, 4.0, true)
			for k in 3:
				c.draw_arc(center + Vector2(r * 0.10, -r * 0.06), r * (0.62 - float(k) * 0.20),
					PI * 0.4, PI * 2.1, 24, dark, 4.5, true)
			c.draw_circle(center + Vector2(-r * 0.42, r * 0.48), r * 0.24, Color(0.30, 0.20, 0.18))
		_: # auger: long spiralled spike
			c.draw_polygon(PackedVector2Array([
				center + Vector2(-r * 0.34, r * 0.88), center + Vector2(r * 0.34, r * 0.88),
				center + Vector2(r * 0.10, -r * 0.92), center + Vector2(-r * 0.10, -r * 0.92)]),
				PackedColorArray([colr]))
			for k in 5:
				var yy := r * (0.62 - float(k) * 0.34)
				var half := r * (0.32 - float(k) * 0.045)
				c.draw_line(center + Vector2(-half, yy), center + Vector2(half, yy - r * 0.14), dark, 5.0, true)

func draw_game(c: Control) -> void:
	_layout()
	var w := W()
	var h := H()
	var board := _board_rect()
	# sea strip behind the panel, then sand for the rest of the shore
	c.draw_rect(Rect2(0, 96.0, w, 150.0), Color(0.10, 0.62, 0.78))
	for row in 3:
		var wy := 150.0 + float(row) * 34.0
		var pts := PackedVector2Array()
		for i in 25:
			var px := float(i) * w / 24.0
			pts.append(Vector2(px, wy + sin(px * 0.05 + time_alive * 2.4 + float(row) * 1.9) * 4.0))
		c.draw_polyline(pts, Color(1, 1, 1, 0.35), 3.0, true)
	c.draw_rect(Rect2(0, 238.0, w, h - 238.0), Color(0.96, 0.85, 0.60))
	c.draw_rect(Rect2(0, 238.0, w, 60.0), Color(0.93, 0.78, 0.50))
	# foam scallops where sea meets sand
	for i in 12:
		var fx := float(i) * w / 11.0 + sin(time_alive * 1.8 + float(i) * 1.3) * 7.0
		c.draw_circle(Vector2(fx, 242.0), 26.0, Color(1, 1, 1, 0.55))
	# sand speckles and scattered mini shells (deterministic)
	for i in 90:
		var sx := fmod(float(i) * 173.31, w)
		var sy := 268.0 + fmod(float(i) * 291.77, h - 300.0)
		if board.grow(14.0).has_point(Vector2(sx, sy)):
			continue
		c.draw_circle(Vector2(sx, sy), 2.4, Color(0.82, 0.66, 0.40, 0.7))
	_draw_shell(c, Vector2(58.0, h - 86.0), 3, 30.0)
	_draw_shell(c, Vector2(w - 62.0, h - 150.0), 1, 26.0)
	_draw_shell(c, Vector2(66.0, board.position.y + board.size.y + 64.0), 10, 24.0)
	# bucket and spade, bottom right
	var bucket := Vector2(w - 96.0, h - 92.0)
	c.draw_polygon(PackedVector2Array([
		bucket + Vector2(-40, -34), bucket + Vector2(40, -34),
		bucket + Vector2(30, 38), bucket + Vector2(-30, 38)]),
		PackedColorArray([accent()]))
	c.draw_arc(bucket + Vector2(0, -34), 40.0, PI, TAU, 20, Color(0.25, 0.20, 0.18), 5.0, true)
	c.draw_line(bucket + Vector2(38, -52), bucket + Vector2(66, -96), Color(0.55, 0.38, 0.20), 8.0, true)
	c.draw_polygon(PackedVector2Array([
		bucket + Vector2(52, -118), bucket + Vector2(84, -104), bucket + Vector2(66, -82)]),
		PackedColorArray([accent2()]))
	# a crab sidling along the bottom
	var crab_x := w * 0.5 + sin(time_alive * 0.45) * (w * 0.30)
	var crab := Vector2(crab_x, h - 52.0)
	for s in [-1.0, 1.0]:
		for k in 3:
			c.draw_line(crab + Vector2(s * 20.0, 6.0 + float(k) * 5.0),
				crab + Vector2(s * (42.0 + float(k) * 6.0), 18.0 + float(k) * 4.0),
				Color(0.88, 0.36, 0.28), 5.0, true)
		c.draw_circle(crab + Vector2(s * 38.0, -16.0 + sin(time_alive * 7.0) * 3.0), 13.0,
			Color(0.92, 0.42, 0.32))
	c.draw_circle(crab + Vector2(-16, 0), 19.0, Color(0.92, 0.42, 0.32))
	c.draw_circle(crab + Vector2(16, 0), 19.0, Color(0.92, 0.42, 0.32))
	c.draw_circle(crab + Vector2(-9, -20), 5.0, Color(0.16, 0.12, 0.12))
	c.draw_circle(crab + Vector2(9, -20), 5.0, Color(0.16, 0.12, 0.12))
	# status panel: pairs, moves, timer bar, wave meter
	rrect(c, Rect2(28.0, 112.0, w - 56.0, 118.0), 26, panel_col(), Color(1, 1, 1, 0.22), 2)
	dtext(c, "Pairs %d / %d" % [pairs_found, pairs_total], Vector2(176.0, 146.0), 33, ink())
	dtext(c, "Moves %d" % moves, Vector2(w - 150.0, 146.0), 31, Color(1, 1, 1, 0.88), false)
	var frac := clampf(time_left / total_time, 0.0, 1.0)
	rrect(c, Rect2(52.0, 168.0, w - 104.0, 22.0), 11, Color(0, 0, 0, 0.40))
	if frac > 0.01:
		rrect(c, Rect2(52.0, 168.0, (w - 104.0) * frac, 22.0), 11,
			Color(1.0, 0.42, 0.38) if time_left < 12.0 else Color(0.45, 0.95, 0.62))
	rrect(c, Rect2(w / 2.0 - 38.0, 165.0, 76.0, 30.0), 15, Color(0, 0, 0, 0.58))
	dtext(c, "%ds" % int(ceil(time_left)), Vector2(w / 2.0, 180.0), 26, Color.WHITE)
	# wave meter: fills as the next wave approaches, flashes on warning
	var wave_frac := 1.0
	if wave_phase < 0.0:
		wave_frac = clampf(1.0 - wave_timer / wave_interval, 0.0, 1.0)
	rrect(c, Rect2(52.0, 198.0, w - 240.0, 18.0), 9, Color(0, 0, 0, 0.40))
	if wave_frac > 0.01:
		rrect(c, Rect2(52.0, 198.0, (w - 240.0) * wave_frac, 18.0), 9, Color(0.55, 0.88, 0.98))
	var wave_label := "Wave!"
	if wave_phase < 0.0:
		wave_label = "Wave %ds" % int(ceil(wave_timer))
	var warn_flash := wave_warned and wave_phase < 0.0 and int(time_alive * 5.0) % 2 == 0
	dtext(c, wave_label, Vector2(w - 118.0, 208.0), 27,
		Color(1.0, 0.85, 0.75) if warn_flash else Color(0.80, 0.94, 1.0))
	if preview > 0.0 or streak >= 2:
		rrect(c, Rect2(w / 2.0 - 160.0, board.position.y + board.size.y + 22.0,
			320.0, 52.0), 26, Color(0, 0, 0, 0.78))
	if preview > 0.0:
		dtext(c, "Memorise! %d" % int(ceil(preview)),
			Vector2(w / 2.0, board.position.y + board.size.y + 48.0), 38,
			accent().lightened(0.35))
	elif streak >= 2:
		dtext(c, "Streak x%d" % streak,
			Vector2(w / 2.0, board.position.y + board.size.y + 48.0), 34,
			accent().lightened(0.35))
	# shells
	for i in cards.size():
		var card: Dictionary = cards[i]
		var rect := _card_rect(i)
		var flip := float(card["flip"])
		var squash := absf(flip * 2.0 - 1.0)
		var w2 := rect.size.x * maxf(squash, 0.06)
		var r2 := Rect2(rect.get_center() - Vector2(w2 / 2.0, rect.size.y / 2.0),
			Vector2(w2, rect.size.y))
		rrect(c, Rect2(r2.position + Vector2(0, 6.0), r2.size), 20,
			Color(0.72, 0.54, 0.30, 0.55))
		if flip > 0.5:
			var bg := Color(1.0, 0.93, 0.68) if bool(card["golden"]) else Color(0.99, 0.97, 0.90)
			if bool(card["matched"]):
				bg = bg.lerp(Color(0.62, 0.95, 0.78), 0.38)
			rrect(c, r2, 20, bg,
				Color(1.0, 0.78, 0.28) if bool(card["golden"]) else accent2(),
				4 if bool(card["golden"]) else 3)
			if squash > 0.35:
				_draw_shell(c, rect.get_center(), int(card["kind"]), cell * 0.30)
				if bool(card["matched"]):
					c.draw_arc(rect.get_center(), cell * 0.40, 0, TAU, 28,
						Color(0.25, 0.85, 0.50, 0.65), 4.0, true)
		else:
			# shell buried in a sand mound
			rrect(c, r2, 20, Color(0.89, 0.70, 0.44), Color(1, 1, 1, 0.65), 3)
			if squash > 0.35:
				var ctr := rect.get_center()
				c.draw_arc(ctr, cell * 0.26, PI * 1.05, PI * 1.95, 20,
					Color(0.76, 0.56, 0.32), 6.0, true)
				c.draw_arc(ctr, cell * 0.17, PI * 1.05, PI * 1.95, 16,
					Color(0.98, 0.86, 0.60), 5.0, true)
				for k in 5:
					var a := PI + PI * float(k) / 4.0
					c.draw_line(ctr + Vector2(0, cell * 0.10),
						ctr + Vector2(cos(a), sin(a)) * cell * 0.27,
						Color(0.76, 0.56, 0.32, 0.8), 3.5, true)
				c.draw_circle(ctr + Vector2(0, cell * 0.16), cell * 0.055,
					Color(0.76, 0.56, 0.32))
	# incoming wave: foam creeping up from the bottom during the warning
	if wave_warned and wave_phase < 0.0:
		var creep := clampf(1.0 - wave_timer / 1.5, 0.0, 1.0)
		var fy := h - creep * 130.0
		c.draw_rect(Rect2(0, fy, w, h - fy), Color(0.30, 0.75, 0.88, 0.55))
		for i in 12:
			var fx := float(i) * w / 11.0 + sin(time_alive * 6.0 + float(i) * 1.7) * 8.0
			c.draw_circle(Vector2(fx, fy), 24.0, Color(1, 1, 1, 0.80))
	# the wave itself sweeping up over the board and receding
	if wave_phase >= 0.0:
		var cover_y := board.position.y + board.size.y + 70.0 \
			- sin(clampf(wave_phase, 0.0, 1.0) * PI) * (board.size.y + 190.0)
		c.draw_rect(Rect2(0, cover_y, w, h - cover_y), Color(0.22, 0.68, 0.84, 0.62))
		for i in 14:
			var fx := float(i) * w / 13.0 + sin(time_alive * 7.0 + float(i) * 2.3) * 9.0
			c.draw_circle(Vector2(fx, cover_y + sin(float(i) * 1.9) * 7.0), 27.0,
				Color(1, 1, 1, 0.88))
			c.draw_circle(Vector2(fx + 18.0, cover_y + 44.0), 13.0, Color(1, 1, 1, 0.55))
	# foam left covering the board when nothing was revealed
	if foam_cover > 0.0:
		var a := clampf(foam_cover / 0.45, 0.0, 1.0) * 0.92
		rrect(c, board.grow(8.0), 26, Color(0.90, 0.97, 1.0, a))
		for i in 46:
			var bx := board.position.x + fmod(float(i) * 137.31, board.size.x)
			var by := board.position.y + fmod(float(i) * 211.77 + time_alive * 26.0, board.size.y)
			c.draw_circle(Vector2(bx, by), 9.0 + fmod(float(i) * 7.0, 15.0),
				Color(1, 1, 1, a * 0.85))
			c.draw_arc(Vector2(bx, by), 9.0 + fmod(float(i) * 7.0, 15.0), 0, TAU, 18,
				Color(0.45, 0.78, 0.90, a), 3.0, true)
		dtext(c, "Foam!", board.get_center(), 44, accent2())

func draw_menu_art(c: Control) -> void:
	var center := Vector2(W() * 0.5, H() * 0.365)
	var bob := sin(time_alive * 2.0) * 6.0
	c.draw_circle(center + Vector2(0, 10), 148.0, Color(1, 1, 1, 0.20))
	c.draw_circle(center + Vector2(0, 10), 118.0, Color(accent2(), 0.16))
	# sand mound
	c.draw_circle(center + Vector2(-72, 92), 62.0, Color(0.96, 0.85, 0.60))
	c.draw_circle(center + Vector2(72, 92), 62.0, Color(0.96, 0.85, 0.60))
	c.draw_circle(center + Vector2(0, 78), 74.0, Color(0.97, 0.87, 0.63))
	# big golden scallop with friends
	_draw_shell(c, center + Vector2(0, -26 + bob), 0, 86.0)
	_draw_shell(c, center + Vector2(-118, 58 - bob * 0.6), 3, 42.0)
	_draw_shell(c, center + Vector2(122, 62 + bob * 0.6), 10, 40.0)
	_draw_shell(c, center + Vector2(-96, -78 + bob * 0.5), 1, 34.0)
	_draw_shell(c, center + Vector2(104, -84 - bob * 0.5), 8, 34.0)
	# foam arc washing in at the base
	for i in 9:
		var fx := center.x - 168.0 + float(i) * 42.0 + sin(time_alive * 2.4 + float(i) * 1.5) * 6.0
		c.draw_circle(Vector2(fx, center.y + 128.0), 21.0, Color(1, 1, 1, 0.75))

func selftest_step(i: int) -> void:
	# keep the preview up for the first screenshot, then play at a
	# human pace: one flip every 13 steps, one early wrong pair
	if preview > 0.0:
		if i >= 13:
			preview = 0.01
		return
	if lock_timer > 0.0 or foam_cover > 0.0 or i < bot_next_i:
		return
	bot_next_i = i + 13
	if first_pick < 0:
		for a in cards.size():
			if not bool(cards[a]["matched"]) and not bool(cards[a]["up"]):
				_pick(a)
				return
	else:
		var want := int(cards[first_pick]["kind"])
		if not bot_wrong_done:
			bot_wrong_done = true
			for b in cards.size():
				if b != first_pick and not bool(cards[b]["matched"]) \
						and not bool(cards[b]["up"]) and int(cards[b]["kind"]) != want \
						and not bool(cards[b]["golden"]):
					_pick(b)
					return
		for b in cards.size():
			if b != first_pick and not bool(cards[b]["matched"]) \
					and not bool(cards[b]["up"]) and int(cards[b]["kind"]) == want:
				_pick(b)
				return
