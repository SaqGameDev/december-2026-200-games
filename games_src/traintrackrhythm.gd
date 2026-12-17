# Train Track Rhythm — the track scrolls under your locomotive and every
# rail joint must be tapped exactly as it crosses the marker post, in
# clickety-clack pairs, while the train keeps speeding up. Passing a
# station adds a whistle note: hit the big whistle button on cue or the
# passengers lose their composure. Distinct from drum call-and-response
# (#29) and falling-drop lanes (#55): one scrolling line, paired joints,
# a separate whistle control.
extends "res://scripts/core.gd"

var joints: Array = []        # {hit_t, done, pair}  pair 0=click 1=clack
var whistles: Array = []      # {hit_t, done, name}
var song_t: float = 0.0
var end_t: float = 30.0
var total_notes: int = 0
var hit_count: int = 0
var perfects: int = 0
var misses: int = 0
var combo: int = 0
var best_combo: int = 0
var composure: float = 100.0
var finished: bool = false
var dist: float = 0.0          # scrolled pixels, drives sleepers/poles
var wheel_a: float = 0.0
var judge_text: String = ""
var judge_t: float = 0.0
var judge_good: bool = true
var marker_flash: float = 0.0
var whistle_flash: float = 0.0
var whistle_bad: float = 0.0
var msg: String = ""
var msg_t: float = 0.0
var puffs: Array = []          # {p, t, r}
var puff_t: float = 0.0
var derailed: bool = false

var station_names: Array = ["Pinewood", "Millbrook", "Harbourton",
	"Elm Crossing", "Stonebridge", "Fox Hollow", "Kingsway", "Lakeside"]

func game_config() -> Dictionary:
	return {
		"title": "Train Track Rhythm",
		"subtitle": "Tap the clickety-clack. Blow the whistle.",
		"howto": "Your train rolls along an endless line and the rails scroll beneath it. Tap anywhere on the track at the exact moment a glowing rail joint crosses the marker post — joints come in clickety-clack pairs, so tap twice in quick succession, then wait for the next pair.\n\nThe train speeds up as the journey goes on, so the pairs arrive faster and faster. When a station sign rolls past, a whistle note sounds: tap the big WHISTLE button as the sign crosses the marker.\n\nHits build your combo multiplier; perfect taps score most. Missed notes and off-beat taps drain composure — empty it and the train derails. Reach the final station to clear the level.",
		"hint": "Tap as each joint crosses the post",
		"motif": "traintrackrhythm",
		"has_levels": true,
		"bg_top": Color(0.10, 0.22, 0.42), "bg_bot": Color(0.98, 0.62, 0.34),
		"accent": Color(1.0, 0.72, 0.25), "accent2": Color(0.30, 0.85, 0.70),
		"panel": Color(0.10, 0.16, 0.30, 0.94),
	}

# ---------------------------------------------------------------- layout
func _marker_x() -> float: return 330.0
func _rail_y() -> float: return 486.0
func _whistle_pos() -> Vector2: return Vector2(W() - 128.0, H() - 118.0)
func _speed() -> float:
	# pixels/sec the track scrolls; rises through the journey
	var p: float = clampf(song_t / maxf(end_t, 1.0), 0.0, 1.0)
	return lerpf(430.0, 800.0, p) + float(mini(level - 1, 10)) * 22.0  # cap scroll speed growth at L11: 1328px/s at L25 gave <1s of note preview (Pass 10)
func _note_x(hit_t: float) -> float:
	return _marker_x() + (hit_t - song_t) * _speed()
func _multiplier() -> int: return mini(4, 1 + combo / 10)

func reset_game() -> void:
	song_t = 0.0
	hit_count = 0
	perfects = 0
	misses = 0
	combo = 0
	best_combo = 0
	composure = 100.0
	finished = false
	derailed = false
	dist = 0.0
	wheel_a = 0.0
	judge_text = ""
	judge_t = 0.0
	marker_flash = 0.0
	whistle_flash = 0.0
	whistle_bad = 0.0
	puffs.clear()
	puff_t = 0.0
	msg = "All aboard! Mind the joints…"
	msg_t = 2.4
	# chart: clickety-clack pairs; gap between pairs shrinks as tempo rises.
	# Every few pairs a station whistle note lands in the gap.
	joints.clear()
	whistles.clear()
	var pairs: int = mini(34, 18 + level * 3)
	var base_gap: float = maxf(0.78, 1.30 - float(level - 1) * 0.055)
	var t: float = 1.5
	var station_every: int = 6 if level < 3 else 5
	var st_idx: int = rng.randi_range(0, station_names.size() - 1)
	for i in pairs:
		var shrink: float = lerpf(1.0, 0.62, float(i) / float(maxi(pairs - 1, 1)))
		var pair_gap: float = maxf(0.16, 0.24 * shrink)
		joints.append({"hit_t": t, "done": false, "pair": 0})
		joints.append({"hit_t": t + pair_gap, "done": false, "pair": 1})
		var gap: float = base_gap * shrink * rng.randf_range(0.92, 1.12)
		if (i + 1) % station_every == 0 and i + 1 < pairs:
			whistles.append({"hit_t": t + pair_gap + gap * 0.55,
				"done": false, "name": str(station_names[st_idx % station_names.size()])})
			st_idx += 1
		t += pair_gap + gap
	end_t = t + 1.2
	total_notes = joints.size() + whistles.size()

func _resolved() -> int: return hit_count + misses

func _judge(text: String, good: bool) -> void:
	judge_text = text
	judge_good = good
	judge_t = 0.85

func _register_hit(base: int, perfect: bool, pos: Vector2) -> void:
	combo += 1
	best_combo = maxi(best_combo, combo)
	hit_count += 1
	if perfect:
		perfects += 1
	composure = minf(100.0, composure + (2.0 if perfect else 1.0))
	add_score(base * _multiplier(), pos,
		Color(1.0, 0.85, 0.30) if perfect else Color(0.65, 0.95, 0.80))

func _register_miss(cost: float, text: String) -> void:
	combo = 0
	misses += 1
	composure -= cost
	_judge(text, false)
	sfx("fail", 0.9)
	buzz(45)
	do_shake(7.0)
	if composure <= 0.0 and not finished:
		derailed = true
		_finish(false)

func _finish(win: bool) -> void:
	if finished:
		return
	finished = true
	if win:
		var bonus: int = int(composure) * 2 + perfects * 5
		add_score(bonus)
		game_over(true, "Final station reached! Composure bonus +%d. Best combo x%d." % [bonus, best_combo])
	else:
		game_over(false, "The train derailed after %d of %d notes. Best combo x%d." % [hit_count, total_notes, best_combo])

func tick_game(delta: float) -> void:
	if finished:
		return
	song_t += delta
	dist += _speed() * delta
	wheel_a += _speed() * delta / 34.0
	judge_t = maxf(0.0, judge_t - delta)
	msg_t = maxf(0.0, msg_t - delta)
	marker_flash = maxf(0.0, marker_flash - delta * 3.0)
	whistle_flash = maxf(0.0, whistle_flash - delta * 2.5)
	whistle_bad = maxf(0.0, whistle_bad - delta * 2.5)
	# steam puffs from the chimney
	puff_t -= delta
	if puff_t <= 0.0:
		puff_t = 0.16
		puffs.append({"p": Vector2(238.0, 252.0), "t": 0.0, "r": rng.randf_range(9.0, 15.0)})
	for i in range(puffs.size() - 1, -1, -1):
		var pf: Dictionary = puffs[i]
		pf["t"] = float(pf["t"]) + delta
		var pp: Vector2 = pf["p"]
		pf["p"] = pp + Vector2(-46.0, -58.0) * delta
		if float(pf["t"]) > 1.1:
			puffs.remove_at(i)
	# missed joints / whistles roll past the marker
	for j in joints:
		var jd: Dictionary = j
		if not bool(jd["done"]) and song_t - float(jd["hit_t"]) > 0.20:
			jd["done"] = true
			_register_miss(8.0, "MISS")
			if finished:
				return
	for wnote in whistles:
		var wd: Dictionary = wnote
		if not bool(wd["done"]) and song_t - float(wd["hit_t"]) > 0.26:
			wd["done"] = true
			whistle_bad = 1.0
			_register_miss(12.0, "NO WHISTLE!")
			if finished:
				return
	if song_t >= end_t and _resolved() >= total_notes:
		_finish(true)

func press(pos: Vector2) -> void:
	if finished:
		return
	# whistle button first — it is a distinct control
	if pos.distance_to(_whistle_pos()) <= 78.0:
		var best: Dictionary = {}
		var best_dt: float = 99.0
		for wnote in whistles:
			var wd: Dictionary = wnote
			if bool(wd["done"]):
				continue
			var dt: float = absf(float(wd["hit_t"]) - song_t)
			if dt < best_dt:
				best_dt = dt
				best = wd
		if not best.is_empty() and best_dt <= 0.26:
			best["done"] = true
			whistle_flash = 1.0
			var perfect: bool = best_dt <= 0.11
			_judge("WHISTLE!" if perfect else "TOOT!", true)
			sfx("shoot", 1.35 if perfect else 1.15)
			burst(_whistle_pos() + Vector2(0, -70), Color(1.0, 0.85, 0.35), 20, 300.0)
			_register_hit(60 if perfect else 40, perfect, _whistle_pos() + Vector2(0, -104))
		else:
			whistle_bad = 1.0
			composure -= 4.0
			combo = 0
			_judge("TOO SOON!", false)
			sfx("fail", 1.2)
			if composure <= 0.0:
				derailed = true
				_finish(false)
		return
	# track tap: nearest unresolved joint
	var bestj: Dictionary = {}
	var bestj_dt: float = 99.0
	for j in joints:
		var jd: Dictionary = j
		if bool(jd["done"]):
			continue
		var dt2: float = absf(float(jd["hit_t"]) - song_t)
		if dt2 < bestj_dt:
			bestj_dt = dt2
			bestj = jd
	if not bestj.is_empty() and bestj_dt <= 0.20:
		bestj["done"] = true
		marker_flash = 1.0
		var perfect2: bool = bestj_dt <= 0.09
		var click: bool = int(bestj["pair"]) == 0
		_judge(("CLICK!" if click else "CLACK!") if perfect2 else "GOOD", true)
		sfx("pop" if click else "tap", 1.25 if perfect2 else 1.0)
		burst(Vector2(_marker_x(), _rail_y()), Color(1.0, 0.80, 0.35), 12, 220.0)
		_register_hit(30 if perfect2 else 15, perfect2,
			Vector2(_marker_x(), _rail_y() + 84.0))
	else:
		composure -= 3.0
		combo = 0
		_judge("OFF BEAT", false)
		sfx("hit", 0.8)
		do_shake(4.0)
		if composure <= 0.0:
			derailed = true
			_finish(false)

func hud_text() -> String:
	return "Lv%d ♪%d/%d" % [level, _resolved(), total_notes]

# ---------------------------------------------------------------- drawing
func draw_game(c: Control) -> void:
	var w: float = W()
	var h: float = H()
	var rail_y: float = _rail_y()
	# sun + distant hills (parallax)
	c.draw_circle(Vector2(w * 0.82, 128), 46.0, Color(1.0, 0.88, 0.55))
	c.draw_circle(Vector2(w * 0.82, 128), 62.0, Color(1.0, 0.88, 0.55, 0.25))
	for layer in 2:
		var hill := PackedVector2Array()
		var base_y: float = 392.0 + float(layer) * 44.0
		var off: float = fmod(dist * (0.12 + float(layer) * 0.14), 320.0)
		hill.append(Vector2(-10, rail_y + 8))
		for k in 9:
			var hx: float = -off + float(k) * 170.0
			hill.append(Vector2(hx, base_y - (54.0 if k % 2 == 0 else 8.0)))
		hill.append(Vector2(w + 10, rail_y + 8))
		c.draw_polygon(hill, PackedColorArray([
			Color(0.20, 0.38, 0.34) if layer == 0 else Color(0.16, 0.44, 0.28)]))
	# telegraph poles scrolling past
	var pole_off: float = fmod(dist, 340.0)
	for k in 6:
		var px: float = w + 60.0 - pole_off - float(k) * 340.0
		if px < -40.0:
			continue
		c.draw_line(Vector2(px, rail_y + 4), Vector2(px, rail_y - 168), Color(0.30, 0.20, 0.13), 8.0, true)
		c.draw_line(Vector2(px - 30, rail_y - 152), Vector2(px + 30, rail_y - 152), Color(0.30, 0.20, 0.13), 6.0, true)
		c.draw_line(Vector2(px - 340, rail_y - 158), Vector2(px, rail_y - 158), Color(0.15, 0.15, 0.18, 0.7), 2.5, true)
	# ground + track bed
	c.draw_rect(Rect2(0, rail_y + 6, w, h - rail_y), Color(0.23, 0.42, 0.24))
	c.draw_rect(Rect2(0, rail_y - 4, w, 44), Color(0.42, 0.38, 0.36))
	# sleepers
	var sl_off: float = fmod(dist, 64.0)
	var sx: float = -sl_off
	while sx < w + 64.0:
		rrect(c, Rect2(sx, rail_y + 12, 40, 16), 4, Color(0.36, 0.24, 0.15))
		sx += 64.0
	# rails (two, slight perspective)
	c.draw_line(Vector2(0, rail_y), Vector2(w, rail_y), Color(0.85, 0.88, 0.92), 7.0, true)
	c.draw_line(Vector2(0, rail_y + 22), Vector2(w, rail_y + 22), Color(0.62, 0.66, 0.72), 6.0, true)
	# station signs for upcoming whistles
	for wnote in whistles:
		var wd: Dictionary = wnote
		var nx: float = _note_x(float(wd["hit_t"]))
		if nx < -160.0 or nx > w + 160.0:
			continue
		var done_w: bool = bool(wd["done"])
		c.draw_line(Vector2(nx, rail_y), Vector2(nx, rail_y - 150), Color(0.32, 0.22, 0.14), 9.0, true)
		rrect(c, Rect2(nx - 104, rail_y - 216, 208, 70), 12,
			Color(0.16, 0.42, 0.30) if not done_w else Color(0.35, 0.38, 0.36),
			Color(1, 1, 1), 3)
		dtext(c, str(wd["name"]), Vector2(nx, rail_y - 196), 27, Color.WHITE)
		dtext(c, "♪ WHISTLE ♪", Vector2(nx, rail_y - 164), 23,
			Color(1.0, 0.88, 0.45) if not done_w else Color(0.92, 0.92, 0.92))
	# joints: glowing plates with a gap, brighter as they near the marker
	for j in joints:
		var jd: Dictionary = j
		if bool(jd["done"]):
			continue
		var jx: float = _note_x(float(jd["hit_t"]))
		if jx < -40.0 or jx > w + 40.0:
			continue
		var near: float = clampf(1.0 - absf(jx - _marker_x()) / 260.0, 0.0, 1.0)
		var jcol := Color(1.0, 0.72, 0.25).lerp(Color(1.0, 0.95, 0.55), near)
		rrect(c, Rect2(jx - 13, rail_y - 17, 26, 46), 6, jcol, Color(0.35, 0.20, 0.05), 3)
		c.draw_line(Vector2(jx, rail_y - 17), Vector2(jx, rail_y + 29), Color(0.30, 0.18, 0.05), 4.0, true)
		if near > 0.55:
			c.draw_arc(Vector2(jx, rail_y + 6), 34.0 + sin(time_alive * 10.0) * 4.0,
				0, TAU, 28, Color(1.0, 0.90, 0.45, near), 4.0, true)
	# marker post
	var mx: float = _marker_x()
	c.draw_line(Vector2(mx, rail_y + 40), Vector2(mx, rail_y - 118), Color(0.92, 0.30, 0.26), 8.0, true)
	c.draw_polygon(PackedVector2Array([Vector2(mx, rail_y - 140),
		Vector2(mx + 44, rail_y - 122), Vector2(mx, rail_y - 104)]),
		PackedColorArray([Color(0.92, 0.30, 0.26)]))
	var ring_r: float = 40.0 + marker_flash * 22.0
	c.draw_arc(Vector2(mx, rail_y + 6), ring_r, 0, TAU, 36,
		Color(1.0, 0.95, 0.60, 0.45 + marker_flash * 0.55), 5.0, true)
	# steam puffs
	for pf in puffs:
		var pd: Dictionary = pf
		var pt: float = float(pd["t"])
		var ppos: Vector2 = pd["p"]
		c.draw_circle(ppos, float(pd["r"]) + pt * 26.0,
			Color(1, 1, 1, 0.55 * (1.0 - pt / 1.1)))
	_draw_train(c)
	# marker post redrawn over the train: at x=330 the locomotive covered
	# the original, hiding the exact tap point (Pass 9 fresh-eyes)
	c.draw_line(Vector2(mx, rail_y + 40), Vector2(mx, rail_y - 118), Color(0.92, 0.30, 0.26), 8.0, true)
	c.draw_polygon(PackedVector2Array([Vector2(mx, rail_y - 140),
		Vector2(mx + 44, rail_y - 122), Vector2(mx, rail_y - 104)]),
		PackedColorArray([Color(0.92, 0.30, 0.26)]))
	c.draw_arc(Vector2(mx, rail_y + 6), ring_r, 0, TAU, 36,
		Color(1.0, 0.95, 0.60, 0.45 + marker_flash * 0.55), 5.0, true)
	# composure + journey progress (below HUD, top-left)
	var bar := Rect2(28, 118, 380, 26)
	rrect(c, bar, 12, Color(0.08, 0.12, 0.22, 0.85), Color(1, 1, 1, 0.7), 2)
	var comp_col := Color(0.35, 0.90, 0.50) if composure > 45.0 else \
		(Color(1.0, 0.75, 0.30) if composure > 22.0 else Color(0.95, 0.35, 0.30))
	rrect(c, Rect2(bar.position + Vector2(4, 4),
		Vector2((bar.size.x - 8) * clampf(composure, 0.0, 100.0) / 100.0, 18)), 9, comp_col)
	dtext(c, "Composure", Vector2(28 + 70, 104), 26, Color.WHITE)
	var prog := Rect2(28, 160, 380, 16)
	rrect(c, prog, 8, Color(0.08, 0.12, 0.22, 0.85), Color(1, 1, 1, 0.6), 2)
	rrect(c, Rect2(prog.position + Vector2(3, 3),
		Vector2((prog.size.x - 6) * clampf(song_t / maxf(end_t, 1.0), 0.0, 1.0), 10)),
		5, Color(1.0, 0.72, 0.25))
	for wnote2 in whistles:
		var wd2: Dictionary = wnote2
		var tx: float = prog.position.x + prog.size.x * float(wd2["hit_t"]) / maxf(end_t, 1.0)
		c.draw_line(Vector2(tx, prog.position.y - 3), Vector2(tx, prog.position.y + 19),
			Color.WHITE, 3.0, true)
	# combo + judge pill (centre-top, clear of HUD)
	if combo >= 3:
		rrect(c, Rect2(w * 0.5 - 130, 108, 260, 46), 22, Color(0.08, 0.12, 0.22, 0.85),
			Color(1.0, 0.85, 0.40), 2)
		dtext(c, "Combo %d  ·  points x%d" % [combo, _multiplier()], Vector2(w * 0.5, 132), 26,
			Color(1.0, 0.88, 0.45))
	if judge_t > 0.0:
		var jp := Vector2(w * 0.5, 196)
		rrect(c, Rect2(jp - Vector2(120, 27), Vector2(240, 54)), 26,
			Color(0.08, 0.12, 0.22, 0.88),
			Color(0.45, 0.95, 0.60) if judge_good else Color(0.95, 0.40, 0.35), 3)
		dtext(c, judge_text, jp, 34,
			Color(0.60, 1.0, 0.70) if judge_good else Color(1.0, 0.55, 0.48))
	if msg_t > 0.0:
		rrect(c, Rect2(w * 0.5 - 230, h - 74, 460, 50), 24, Color(0.08, 0.12, 0.22, 0.88))
		dtext(c, msg, Vector2(w * 0.5, h - 48), 27, Color.WHITE)
	_draw_whistle_button(c)

func _draw_train(c: Control) -> void:
	var rail_y: float = _rail_y()
	var bounce: float = sin(dist * 0.055) * 2.5
	var tilt: float = 0.16 if derailed else 0.0
	# carriage behind (left, partly off-screen feel)
	var car := Rect2(-30, rail_y - 158 + bounce, 190, 118)
	rrect(c, car, 16, Color(0.20, 0.48, 0.62), Color(0.10, 0.26, 0.36), 3)
	for k in 3:
		rrect(c, Rect2(6 + k * 56, rail_y - 140 + bounce, 40, 44), 8, Color(0.85, 0.94, 1.0))
	rrect(c, Rect2(-30, rail_y - 74 + bounce, 190, 16), 6, Color(1.0, 0.72, 0.25))
	# locomotive body
	var body := Rect2(168, rail_y - 128 + bounce + tilt * 60.0, 196, 88)
	rrect(c, body, 18, Color(0.78, 0.24, 0.20), Color(0.45, 0.12, 0.10), 3)
	rrect(c, Rect2(168, rail_y - 62 + bounce, 196, 20), 8, Color(1.0, 0.72, 0.25))
	# cab
	rrect(c, Rect2(168, rail_y - 196 + bounce, 92, 76), 14, Color(0.62, 0.18, 0.16),
		Color(0.45, 0.12, 0.10), 3)
	rrect(c, Rect2(182, rail_y - 184 + bounce, 52, 44), 8, Color(0.85, 0.94, 1.0))
	rrect(c, Rect2(158, rail_y - 212 + bounce, 112, 20), 9, Color(0.25, 0.25, 0.30))
	# chimney + dome + cowcatcher
	rrect(c, Rect2(322, rail_y - 196 + bounce, 34, 74), 8, Color(0.22, 0.22, 0.27))
	rrect(c, Rect2(314, rail_y - 212 + bounce, 50, 22), 9, Color(0.22, 0.22, 0.27))
	c.draw_circle(Vector2(292, rail_y - 134 + bounce), 20.0, Color(1.0, 0.72, 0.25))
	c.draw_polygon(PackedVector2Array([Vector2(364, rail_y - 66 + bounce),
		Vector2(416, rail_y - 6), Vector2(364, rail_y - 6)]),
		PackedColorArray([Color(0.85, 0.55, 0.20)]))
	c.draw_circle(Vector2(372, rail_y - 104 + bounce), 13.0, Color(1.0, 0.95, 0.65))
	# wheels with rotating spokes
	for spec in [[96.0, 30.0], [212.0, 38.0], [300.0, 38.0]]:
		var wx: float = float(spec[0])
		var wr: float = float(spec[1])
		var wc := Vector2(wx, rail_y + 6 - wr + 26.0)
		c.draw_circle(wc, wr, Color(0.18, 0.18, 0.22))
		c.draw_arc(wc, wr - 4.0, 0, TAU, 28, Color(0.85, 0.30, 0.26), 6.0, true)
		for k in 3:
			var a: float = wheel_a + float(k) * TAU / 3.0
			c.draw_line(wc, wc + Vector2(cos(a), sin(a)) * (wr - 6.0), Color(0.80, 0.82, 0.86), 5.0, true)
		c.draw_circle(wc, 8.0, Color(1.0, 0.72, 0.25))

func _draw_whistle_button(c: Control) -> void:
	var p: Vector2 = _whistle_pos()
	# pulse when a whistle note is inside its window
	var hot: bool = false
	for wnote in whistles:
		var wd: Dictionary = wnote
		if not bool(wd["done"]) and absf(float(wd["hit_t"]) - song_t) <= 0.55:
			hot = true
	var r: float = 66.0 + (sin(time_alive * 12.0) * 5.0 if hot else 0.0) + whistle_flash * 10.0
	var col := Color(1.0, 0.72, 0.25)
	if whistle_bad > 0.0:
		col = Color(0.92, 0.35, 0.30)
	elif hot:
		col = Color(1.0, 0.85, 0.35)
	c.draw_circle(p + Vector2(0, 6), r, Color(0.10, 0.14, 0.24, 0.55))
	c.draw_circle(p, r, col)
	c.draw_arc(p, r, 0, TAU, 40, Color.WHITE, 4.0, true)
	c.draw_arc(p, r - 12.0, 0, TAU, 36, Color(0.45, 0.26, 0.05, 0.65), 3.0, true)
	dtext(c, "♪", p + Vector2(0, -20), 46, Color(0.25, 0.12, 0.02))
	dtext(c, "WHISTLE", p + Vector2(0, 24), 21, Color(0.25, 0.12, 0.02))

func selftest_step(_i: int) -> void:
	if finished:
		return
	# bot: tap the track as each joint crosses, whistle on station cues
	for j in joints:
		var jd: Dictionary = j
		if bool(jd["done"]):
			continue
		var dt: float = float(jd["hit_t"]) - song_t
		if dt <= 0.017 and dt >= -0.10:
			press(Vector2(_marker_x(), _rail_y()))
	for wnote in whistles:
		var wd: Dictionary = wnote
		if bool(wd["done"]):
			continue
		var dt2: float = float(wd["hit_t"]) - song_t
		if dt2 <= 0.017 and dt2 >= -0.12:
			press(_whistle_pos())

# Menu motif (extracted verbatim from core draw_menu_art, "traintrackrhythm" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	# loco on a track, glowing joints, marker post, whistle notes
	var ttr_rail_y: float = center.y + 78.0
	c.draw_polygon(PackedVector2Array([center + Vector2(-170, 80),
		center + Vector2(-90, 6), center + Vector2(-10, 80)]),
		PackedColorArray([Color(0.20, 0.38, 0.34)]))
	c.draw_polygon(PackedVector2Array([center + Vector2(30, 80),
		center + Vector2(110, 18), center + Vector2(172, 80)]),
		PackedColorArray([Color(0.16, 0.44, 0.28)]))
	rrect(c, Rect2(center + Vector2(-172, 74), Vector2(344, 30)), 8,
		Color(0.42, 0.38, 0.36))
	for ttr_k in 9:
		rrect(c, Rect2(center + Vector2(-164.0 + float(ttr_k) * 40.0, 88),
			Vector2(26, 12)), 3, Color(0.36, 0.24, 0.15))
	c.draw_line(Vector2(center.x - 172, ttr_rail_y),
		Vector2(center.x + 172, ttr_rail_y), Color(0.85, 0.88, 0.92), 6.0, true)
	c.draw_line(Vector2(center.x - 172, ttr_rail_y + 18),
		Vector2(center.x + 172, ttr_rail_y + 18), Color(0.62, 0.66, 0.72), 5.0, true)
	# clickety-clack joint pair ahead of the loco
	for ttr_jx in [96.0, 140.0]:
		var ttr_jp := Vector2(center.x + ttr_jx, ttr_rail_y)
		rrect(c, Rect2(ttr_jp + Vector2(-10, -15), Vector2(20, 40)), 5,
			Color(1.0, 0.78, 0.30), Color(0.35, 0.20, 0.05), 3)
		c.draw_line(ttr_jp + Vector2(0, -15), ttr_jp + Vector2(0, 25),
			Color(0.30, 0.18, 0.05), 3.5, true)
		c.draw_arc(ttr_jp + Vector2(0, 4), 30.0, 0, TAU, 28,
			Color(1.0, 0.90, 0.45, 0.8), 3.5, true)
	# marker post
	var ttr_mx: float = center.x + 58.0
	c.draw_line(Vector2(ttr_mx, ttr_rail_y + 30),
		Vector2(ttr_mx, ttr_rail_y - 86), Color(0.92, 0.30, 0.26), 7.0, true)
	c.draw_polygon(PackedVector2Array([Vector2(ttr_mx, ttr_rail_y - 104),
		Vector2(ttr_mx + 38, ttr_rail_y - 88),
		Vector2(ttr_mx, ttr_rail_y - 72)]),
		PackedColorArray([Color(0.92, 0.30, 0.26)]))
	# steam puffs
	for ttr_k2 in 3:
		var ttr_pt: float = fmod(time_alive * 0.7 + float(ttr_k2) * 0.33, 1.0)
		c.draw_circle(center + Vector2(28.0 - ttr_pt * 52.0,
			-104.0 - ttr_pt * 44.0), 10.0 + ttr_pt * 16.0,
			Color(1, 1, 1, 0.65 * (1.0 - ttr_pt)))
	# locomotive
	rrect(c, Rect2(center + Vector2(-128, -6), Vector2(168, 66)), 14,
		Color(0.78, 0.24, 0.20), Color(0.45, 0.12, 0.10), 3)
	rrect(c, Rect2(center + Vector2(-128, 42), Vector2(168, 16)), 6,
		Color(1.0, 0.72, 0.25))
	rrect(c, Rect2(center + Vector2(-128, -62), Vector2(76, 62)), 12,
		Color(0.62, 0.18, 0.16), Color(0.45, 0.12, 0.10), 3)
	rrect(c, Rect2(center + Vector2(-116, -52), Vector2(44, 36)), 7,
		Color(0.85, 0.94, 1.0))
	rrect(c, Rect2(center + Vector2(-136, -76), Vector2(92, 16)), 7,
		Color(0.25, 0.25, 0.30))
	rrect(c, Rect2(center + Vector2(14, -66), Vector2(28, 62)), 7,
		Color(0.22, 0.22, 0.27))
	rrect(c, Rect2(center + Vector2(7, -80), Vector2(42, 18)), 8,
		Color(0.22, 0.22, 0.27))
	c.draw_circle(center + Vector2(-8, -12), 16.0, Color(1.0, 0.72, 0.25))
	c.draw_polygon(PackedVector2Array([center + Vector2(40, 34),
		center + Vector2(82, 76), center + Vector2(40, 76)]),
		PackedColorArray([Color(0.85, 0.55, 0.20)]))
	c.draw_circle(center + Vector2(46, 12), 11.0, Color(1.0, 0.95, 0.65))
	for ttr_spec in [[-84.0, 30.0], [-6.0, 30.0]]:
		var ttr_wc := center + Vector2(float(ttr_spec[0]), 58)
		var ttr_wr: float = float(ttr_spec[1])
		c.draw_circle(ttr_wc, ttr_wr, Color(0.18, 0.18, 0.22))
		c.draw_arc(ttr_wc, ttr_wr - 4.0, 0, TAU, 28,
			Color(0.85, 0.30, 0.26), 5.0, true)
		for ttr_k3 in 3:
			var ttr_a: float = time_alive * 4.0 + float(ttr_k3) * TAU / 3.0
			c.draw_line(ttr_wc, ttr_wc + Vector2(cos(ttr_a), sin(ttr_a))
				* (ttr_wr - 6.0), Color(0.80, 0.82, 0.86), 4.0, true)
		c.draw_circle(ttr_wc, 7.0, Color(1.0, 0.72, 0.25))
	# whistle notes
	dtext(c, "♪", center + Vector2(88, -118), 46, Color(1.0, 0.88, 0.45))
	dtext(c, "♫", center + Vector2(138, -84), 38, Color(0.45, 0.95, 0.80))
