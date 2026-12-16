# Rainfall Rhythm Tap — raindrops fall as notes toward four rooftop splash
# pads. Tap each lane as its drop lands in the splash ring: Perfect/Good/
# Miss judgement, combo multiplier, a calm meter that misses drain, and a
# melody whose pitch depends on the lane. Survive the whole shower-song.
extends "res://scripts/core.gd"

var notes: Array = []          # {lane, hit_t, done, judged}
var song_t: float = 0.0
var fall_time: float = 2.5     # seconds a drop takes to reach its pad
var beat: float = 0.72         # seconds between drops
var total_notes: int = 32
var hit_count: int = 0
var perfects: int = 0
var goods: int = 0
var misses: int = 0
var combo: int = 0
var best_combo: int = 0
var calm: float = 80.0
var finished: bool = false
var judge_text: String = ""
var judge_t: float = 0.0
var judge_lane: int = 1
var pad_flash: Array = [0.0, 0.0, 0.0, 0.0]
var pad_bad: Array = [0.0, 0.0, 0.0, 0.0]
var ripples: Array = []        # {p, t, c}
var msg: String = ""
var msg_t: float = 0.0
var popup_side: int = 1

var lane_cols: Array[Color] = [Color(0.35, 0.75, 1.0), Color(0.40, 0.95, 0.75),
	Color(1.0, 0.85, 0.35), Color(1.0, 0.55, 0.75)]
var lane_pitches: Array = [0.79, 0.89, 1.0, 1.12]
var lane_names: Array = ["Low", "Mid", "High", "Top"]

func game_config() -> Dictionary:
	return {
		"title": "Rainfall Rhythm Tap",
		"subtitle": "Tap the splashes. Keep the melody.",
		"howto": "Raindrops fall as notes toward four rooftop splash pads. Tap a lane — anywhere in its column, or right on its pad — at the moment its drop lands inside the glowing splash ring.\n\nLandings are judged PERFECT or GOOD and play that lane's melody note. Chained hits build a combo multiplier worth up to x4. A drop that splashes past untapped is a MISS: it breaks your combo and drains the calm meter. Tapping an empty lane also costs a little calm.\n\nSurvive to the end of the shower-song to clear the level. Higher levels rain faster and denser, with half-beat drops and two-drop chords.",
		"hint": "Tap each lane as its drop lands",
		"motif": "rainfall",
		"has_levels": true,
		"bg_top": Color(0.07, 0.12, 0.32), "bg_bot": Color(0.13, 0.25, 0.45),
		"accent": Color(0.40, 0.85, 1.0), "accent2": Color(1.0, 0.85, 0.35),
		"panel": Color(0.08, 0.14, 0.34, 0.94),
	}

# ---------------------------------------------------------------- layout
func _lane_x(i: int) -> float:
	return W() * (0.125 + 0.25 * float(i))

func _pad_y() -> float:
	return H() * 0.815

func _top_y() -> float:
	return 196.0

func _note_y(hit_t: float) -> float:
	# progress 0 at spawn (top) .. 1 at the pad
	var p := 1.0 - (hit_t - song_t) / fall_time
	return lerpf(_top_y(), _pad_y(), p)

func _multiplier() -> int:
	return mini(4, 1 + combo / 8)

func reset_game() -> void:
	beat = maxf(0.40, 0.72 - float(level - 1) * 0.035)
	fall_time = maxf(1.45, 2.5 - float(level - 1) * 0.11)
	total_notes = mini(64, 28 + level * 4)
	song_t = 0.0
	hit_count = 0
	perfects = 0
	goods = 0
	misses = 0
	combo = 0
	best_combo = 0
	calm = 80.0
	finished = false
	judge_text = ""
	judge_t = 0.0
	pad_flash = [0.0, 0.0, 0.0, 0.0]
	pad_bad = [0.0, 0.0, 0.0, 0.0]
	ripples.clear()
	msg = "The shower-song begins…"
	msg_t = 2.2
	# build the chart: a wandering melody line, no lane three times running
	notes.clear()
	var lane := rng.randi_range(0, 3)
	var prev := -1
	var prev2 := -1
	var t := maxf(1.15, fall_time - 0.7)
	var made := 0
	while made < total_notes:
		var step := rng.randi_range(-2, 2)
		lane = clampi(lane + step, 0, 3)
		if lane == prev and lane == prev2:
			lane = (lane + 1 + rng.randi_range(0, 2)) % 4
		notes.append({"lane": lane, "hit_t": t, "done": false})
		made += 1
		prev2 = prev
		prev = lane
		# higher levels: occasional two-drop chord on the same beat
		if level >= 4 and made < total_notes and made % 9 == 0:
			var other := (lane + 2) % 4
			notes.append({"lane": other, "hit_t": t, "done": false})
			made += 1
		t += beat
		# higher levels: half-beat extra drop between beats
		if level >= 3 and made < total_notes and made % 6 == 3:
			var extra_lane := clampi(lane + rng.randi_range(-1, 1), 0, 3)
			notes.append({"lane": extra_lane, "hit_t": t - beat * 0.5, "done": false})
			made += 1
	total_notes = notes.size()

func _splash(lane: int, good: bool) -> void:
	var p := Vector2(_lane_x(lane), _pad_y())
	ripples.append({"p": p, "t": 0.0, "c": lane_cols[lane] if good else Color(0.8, 0.85, 0.95)})
	if ripples.size() > 16:
		ripples.pop_front()
	burst(p, lane_cols[lane] if good else Color(0.75, 0.82, 0.95), 14 if good else 8, 240.0)

func _judge(lane: int, text: String, pts: int) -> void:
	judge_text = text
	judge_lane = lane
	judge_t = 0.85
	popup_side = -popup_side
	var px := clampf(_lane_x(lane) + float(popup_side) * 30.0, 190.0, W() - 190.0)
	var py := _pad_y() - (118.0 if popup_side > 0 else 172.0)
	if pts > 0:
		popup(Vector2(px, py), "%s +%d" % [text, pts],
			accent2() if text == "PERFECT" else ink())
	else:
		popup(Vector2(px, py), text, Color(1.0, 0.55, 0.5))

func _miss(note: Dictionary) -> void:
	note["done"] = true
	misses += 1
	combo = 0
	calm -= 14.0
	var lane := int(note["lane"])
	pad_bad[lane] = 1.0
	_splash(lane, false)
	_judge(lane, "MISS", 0)
	sfx("fail", 0.8)
	buzz(60)
	do_shake(5.0)
	if calm <= 0.0 and not finished:
		finished = true
		game_over(false, "The calm ran out at note %d of %d. Best combo x%d." % [hit_count + misses, total_notes, best_combo])

func press(pos: Vector2) -> void:
	if finished:
		return
	var lane := clampi(int(pos.x / (W() * 0.25)), 0, 3)
	# nearest unhit note in this lane inside the Good window
	var best: Dictionary = {}
	var best_err := 1e9
	for note in notes:
		var nd: Dictionary = note
		if bool(nd["done"]) or int(nd["lane"]) != lane:
			continue
		var err := absf(song_t - float(nd["hit_t"]))
		if err < best_err:
			best_err = err
			best = nd
	if best.is_empty() or best_err > 0.30:
		# tapped an empty lane: small splash, small calm cost, combo kept
		pad_flash[lane] = maxf(float(pad_flash[lane]), 0.35)
		ripples.append({"p": Vector2(_lane_x(lane), _pad_y()), "t": 0.0, "c": Color(0.8, 0.85, 0.95)})
		calm -= 3.0
		sfx("pop", float(lane_pitches[lane]) * 0.8)
		if calm <= 0.0 and not finished:
			finished = true
			game_over(false, "The calm ran out at note %d of %d. Best combo x%d." % [hit_count + misses, total_notes, best_combo])
		return
	best["done"] = true
	hit_count += 1
	combo += 1
	best_combo = maxi(best_combo, combo)
	pad_flash[lane] = 1.0
	_splash(lane, true)
	var perfect := best_err <= 0.14
	var pts := (100 if perfect else 50) * _multiplier()
	if perfect:
		perfects += 1
		calm = minf(100.0, calm + 5.0)
	else:
		goods += 1
		calm = minf(100.0, calm + 3.0)
	add_score(pts)
	_judge(lane, "PERFECT" if perfect else "GOOD", pts)
	sfx("collect", float(lane_pitches[lane]) * (1.0 if perfect else 0.94))
	buzz(18 if perfect else 12)
	_check_end()

func _resolved() -> int:
	return hit_count + misses

func _check_end() -> void:
	if finished or _resolved() < total_notes:
		return
	finished = true
	var bonus := int(maxf(calm, 0.0)) * 4 + perfects * 10
	add_score(bonus)
	game_over(true, "Song complete! %d perfect, %d good, %d missed. Best combo x%d, calm bonus +%d." % [perfects, goods, misses, best_combo, bonus])

func tick_game(delta: float) -> void:
	if finished:
		return
	song_t += delta
	msg_t = maxf(0.0, msg_t - delta)
	judge_t = maxf(0.0, judge_t - delta)
	for i in 4:
		pad_flash[i] = maxf(0.0, float(pad_flash[i]) - delta * 2.8)
		pad_bad[i] = maxf(0.0, float(pad_bad[i]) - delta * 2.2)
	var ri := ripples.size() - 1
	while ri >= 0:
		ripples[ri]["t"] = float(ripples[ri]["t"]) + delta
		if float(ripples[ri]["t"]) > 0.6:
			ripples.remove_at(ri)
		ri -= 1
	for note in notes:
		var nd: Dictionary = note
		if not bool(nd["done"]) and song_t > float(nd["hit_t"]) + 0.30:
			_miss(nd)
			if finished:
				return
	_check_end()

func hud_text() -> String:
	return "Lv%d ♪%d/%d" % [level, _resolved(), total_notes]

# ---------------------------------------------------------------- drawing
func _ellipse(c: Control, center: Vector2, rx: float, ry: float, colr: Color) -> void:
	var pts := PackedVector2Array()
	for i in 36:
		var a := float(i) / 36.0 * TAU
		pts.append(center + Vector2(cos(a) * rx, sin(a) * ry))
	c.draw_polygon(pts, PackedColorArray([colr]))

func _droplet(c: Control, center: Vector2, r: float, colr: Color) -> void:
	var pts := PackedVector2Array()
	pts.append(center + Vector2(0, -r * 1.55))
	for i in 21:
		var a := -PI * 0.5 + float(i) / 20.0 * TAU
		# teardrop: narrow near the top point, round at the bottom
		var rr := r * (0.55 + 0.45 * (0.5 + 0.5 * sin(a)))
		pts.append(center + Vector2(cos(a) * rr, sin(a) * r))
	c.draw_polygon(pts, PackedColorArray([colr]))
	c.draw_circle(center + Vector2(-r * 0.32, r * 0.28), r * 0.24, Color(1, 1, 1, 0.75))
	# music-note stem + head inside the drop
	c.draw_line(center + Vector2(r * 0.30, r * 0.42), center + Vector2(r * 0.30, -r * 0.62),
		Color(1, 1, 1, 0.95), 5.0, true)
	c.draw_circle(center + Vector2(r * 0.08, r * 0.48), r * 0.26, Color(1, 1, 1, 0.95))
	c.draw_polygon(PackedVector2Array([center + Vector2(r * 0.30, -r * 0.62),
		center + Vector2(r * 0.72, -r * 0.40), center + Vector2(r * 0.30, -r * 0.22)]),
		PackedColorArray([Color(1, 1, 1, 0.95)]))

func draw_game(c: Control) -> void:
	var w := W()
	var h := H()
	var pad_y := _pad_y()
	# moon behind rain clouds
	c.draw_circle(Vector2(w * 0.87, 150), 40, Color(0.96, 0.95, 0.88))
	c.draw_circle(Vector2(w * 0.87, 150), 62, Color(0.96, 0.95, 0.88, 0.16))
	for i in 4:
		var cx := fmod(float(i) * 230.0 + time_alive * 10.0, w + 260.0) - 130.0
		var cy := 128.0 + float(i % 2) * 44.0
		var cloud := Color(0.16, 0.22, 0.42, 0.92)
		c.draw_circle(Vector2(cx, cy), 42, cloud)
		c.draw_circle(Vector2(cx + 46, cy + 8), 32, cloud)
		c.draw_circle(Vector2(cx - 46, cy + 10), 30, cloud)
		rrect(c, Rect2(cx - 72, cy, 144, 34), 16, cloud)
	# distant skyline with lit windows
	for i in 7:
		var bw := w / 7.0
		var bh := 150.0 + fmod(float(i) * 67.0, 130.0)
		var bx := float(i) * bw
		c.draw_rect(Rect2(bx + 3, pad_y + 46 - bh, bw - 6, bh), Color(0.10, 0.15, 0.32, 0.85))
		for wy in 5:
			for wx in 2:
				if (i * 7 + wy * 3 + wx) % 3 == 0:
					c.draw_rect(Rect2(bx + 16 + wx * 34, pad_y + 66 - bh + wy * 34, 16, 20),
						Color(1.0, 0.82, 0.42, 0.75))
	# ambient rain streaks
	for i in 46:
		var rx := fmod(float(i) * 61.7, w)
		var ry := fmod(float(i) * 137.3 + time_alive * 560.0, pad_y)
		c.draw_line(Vector2(rx, ry), Vector2(rx - 5, ry + 26), Color(0.70, 0.85, 1.0, 0.35), 2.5, true)
	# lane columns
	for i in 4:
		var lx := _lane_x(i)
		var colr: Color = lane_cols[i]
		var fl := float(pad_flash[i])
		c.draw_rect(Rect2(lx - w * 0.115, _top_y() - 26, w * 0.23, pad_y - _top_y() + 40),
			Color(colr, 0.07 + fl * 0.10))
		c.draw_line(Vector2(lx - w * 0.115, _top_y() - 26), Vector2(lx - w * 0.115, pad_y + 14),
			Color(1, 1, 1, 0.14), 2.0, true)
		c.draw_line(Vector2(lx + w * 0.115, _top_y() - 26), Vector2(lx + w * 0.115, pad_y + 14),
			Color(1, 1, 1, 0.14), 2.0, true)
	# info bar: combo, calm meter, song progress
	rrect(c, Rect2(24, 100, w - 48, 66), 22, panel_col(), Color(1, 1, 1, 0.25), 2)
	dtext(c, "Combo %d x%d" % [combo, _multiplier()], Vector2(138, 133), 29, accent2() if combo >= 8 else ink())
	dtext(c, "Calm", Vector2(w * 0.47, 122), 24, Color(1, 1, 1, 0.85), false)
	rrect(c, Rect2(w * 0.47 - 92, 136, 184, 20), 10, Color(0, 0, 0, 0.45))
	var calm_frac := clampf(calm / 100.0, 0.0, 1.0)
	if calm_frac > 0.01:
		rrect(c, Rect2(w * 0.47 - 92, 136, 184.0 * calm_frac, 20), 10,
			Color(1.0, 0.42, 0.38) if calm < 28.0 else Color(0.40, 0.95, 0.75))
	dtext(c, "♪ %d/%d" % [_resolved(), total_notes], Vector2(w - 104, 122), 26, ink(), false)
	rrect(c, Rect2(w - 176, 136, 144, 20), 10, Color(0, 0, 0, 0.45))
	var prog := float(_resolved()) / float(maxi(total_notes, 1))
	if prog > 0.01:
		rrect(c, Rect2(w - 176, 136, 144.0 * prog, 20), 10, accent())
	# falling drops (behind pads, above lanes)
	for note in notes:
		var nd: Dictionary = note
		if bool(nd["done"]):
			continue
		var hit_t := float(nd["hit_t"])
		if song_t < hit_t - fall_time or song_t > hit_t + 0.30:
			continue
		var lane := int(nd["lane"])
		var p := Vector2(_lane_x(lane), _note_y(hit_t))
		var near := clampf(1.0 - absf(song_t - hit_t) / 0.30, 0.0, 1.0)
		if near > 0.0:
			c.draw_circle(p, 46.0 + near * 14.0, Color(lane_cols[lane], 0.22 * near))
		# motion streak
		c.draw_line(p + Vector2(0, -64), p + Vector2(0, -30), Color(lane_cols[lane], 0.45), 6.0, true)
		_droplet(c, p, 34.0, lane_cols[lane])
	# rooftops: one house per lane, splash pad on each roofline
	var roof_cols: Array[Color] = [Color(0.20, 0.24, 0.44), Color(0.24, 0.20, 0.42),
		Color(0.18, 0.28, 0.42), Color(0.26, 0.22, 0.40)]
	for i in 4:
		var lx := _lane_x(i)
		var hw := w * 0.25
		var x0 := lx - hw / 2.0
		# house body
		c.draw_rect(Rect2(x0 + 4, pad_y + 34, hw - 8, h - pad_y - 34), roof_cols[i])
		# roof trapezoid
		c.draw_polygon(PackedVector2Array([Vector2(x0 - 2, pad_y + 40), Vector2(x0 + hw + 2, pad_y + 40),
			Vector2(lx + hw * 0.30, pad_y - 16), Vector2(lx - hw * 0.30, pad_y - 16)]),
			PackedColorArray([roof_cols[i].darkened(0.35)]))
		# chimney + antenna on alternating houses
		if i % 2 == 0:
			c.draw_rect(Rect2(lx + hw * 0.24, pad_y - 62, 26, 52), Color(0.42, 0.30, 0.30))
			c.draw_rect(Rect2(lx + hw * 0.24 - 4, pad_y - 70, 34, 12), Color(0.50, 0.36, 0.36))
		else:
			c.draw_line(Vector2(lx - hw * 0.28, pad_y - 14), Vector2(lx - hw * 0.28, pad_y - 84),
				Color(0.75, 0.80, 0.90), 4.0, true)
			c.draw_line(Vector2(lx - hw * 0.28 - 22, pad_y - 72), Vector2(lx - hw * 0.28 + 22, pad_y - 72),
				Color(0.75, 0.80, 0.90), 4.0, true)
			c.draw_line(Vector2(lx - hw * 0.28 - 16, pad_y - 56), Vector2(lx - hw * 0.28 + 16, pad_y - 56),
				Color(0.75, 0.80, 0.90), 4.0, true)
		# lit windows
		for wy in 2:
			for wx in 2:
				var lit := (i + wy * 2 + wx) % 3 != 0
				rrect(c, Rect2(lx - 52 + wx * 62, pad_y + 74 + wy * 66, 38, 46), 6,
					Color(1.0, 0.82, 0.42) if lit else Color(0.12, 0.16, 0.30),
					Color(1, 1, 1, 0.35), 2)
				if lit:
					c.draw_line(Vector2(lx - 33 + wx * 62, pad_y + 74 + wy * 66),
						Vector2(lx - 33 + wx * 62, pad_y + 120 + wy * 66), Color(0.55, 0.38, 0.16), 3.0, true)
		# splash pad: glowing ring target on the roofline
		var colr: Color = lane_cols[i]
		var fl := float(pad_flash[i])
		var bad := float(pad_bad[i])
		var pulse := 1.0 + sin(time_alive * 4.0 + float(i) * 1.6) * 0.04 + fl * 0.22
		_ellipse(c, Vector2(lx, pad_y), 72.0 * pulse, 24.0 * pulse, Color(colr, 0.28 + fl * 0.45))
		_ellipse(c, Vector2(lx, pad_y), 56.0 * pulse, 18.0 * pulse, Color(0.10, 0.16, 0.34, 0.9))
		# ring as ellipse outline
		var ring := PackedVector2Array()
		for k in 37:
			var a := float(k) / 36.0 * TAU
			ring.append(Vector2(lx, pad_y) + Vector2(cos(a) * 64.0 * pulse, sin(a) * 21.0 * pulse))
		c.draw_polyline(ring, Color(1, 0.3, 0.3, bad) if bad > 0.03 else colr, 6.0, true)
		c.draw_circle(Vector2(lx, pad_y), 7.0, colr)
		dtext(c, str(lane_names[i]), Vector2(lx, h - 24), 24, Color(1, 1, 1, 0.8), false)
	# splash ripples
	for rp in ripples:
		var t := float(rp["t"]) / 0.6
		var colr: Color = rp["c"]
		colr.a = 0.7 * (1.0 - t)
		var ring := PackedVector2Array()
		for k in 37:
			var a := float(k) / 36.0 * TAU
			ring.append((rp["p"] as Vector2) + Vector2(cos(a) * (30.0 + t * 66.0), sin(a) * (10.0 + t * 22.0)))
		c.draw_polyline(ring, colr, 5.0, true)
	# judgement banner (single, de-stacked, mid-screen)
	if judge_t > 0.0 and judge_text != "":
		var ja := clampf(judge_t / 0.85, 0.0, 1.0)
		var jcol := accent2() if judge_text == "PERFECT" else (ink() if judge_text == "GOOD" else Color(1.0, 0.55, 0.5))
		jcol.a = ja
		dtext(c, judge_text, Vector2(w / 2, 268), 54, jcol)
		if combo >= 4:
			dtext(c, "%d combo  •  x%d" % [combo, _multiplier()], Vector2(w / 2, 322), 32,
				Color(1, 1, 1, 0.9 * ja), false)
	if msg != "" and msg_t > 0.0:
		rrect(c, Rect2(w / 2 - 270, 176, 540, 54), 24, Color(0, 0, 0, 0.42))
		dtext(c, msg, Vector2(w / 2, 203), 30, ink())

func release(_pos: Vector2) -> void:
	pass

func drag(_pos: Vector2, _rel: Vector2) -> void:
	pass

func selftest_step(_i: int) -> void:
	# tap every lane whose drop is landing right now (chords included)
	if finished:
		return
	for note in notes:
		var nd: Dictionary = note
		if bool(nd["done"]):
			continue
		var dt := float(nd["hit_t"]) - song_t
		if dt <= 0.017 and dt >= -0.10:
			press(Vector2(_lane_x(int(nd["lane"])), _pad_y()))

# Menu motif (extracted verbatim from core draw_menu_art, "rainfall" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	# rain cloud over four rooftop splash pads, drops falling as notes
	var rf_cloud := Color(0.20, 0.28, 0.52)
	c.draw_circle(center + Vector2(-52, -86), 40, rf_cloud)
	c.draw_circle(center + Vector2(6, -102), 50, rf_cloud)
	c.draw_circle(center + Vector2(58, -84), 38, rf_cloud)
	rrect(c, Rect2(center + Vector2(-92, -92), Vector2(184, 42)), 20, rf_cloud)
	c.draw_circle(center + Vector2(-18, -112), 15, Color(1, 1, 1, 0.20))
	var rf_cols: Array[Color] = [Color(0.35, 0.75, 1.0), Color(0.40, 0.95, 0.75),
		Color(1.0, 0.85, 0.35), Color(1.0, 0.55, 0.75)]
	# falling note-drops in four lanes
	for rf_i in 4:
		var rf_x := center.x - 84.0 + float(rf_i) * 56.0
		var rf_y := center.y - 34.0 + fmod(time_alive * 120.0 + float(rf_i) * 47.0, 104.0)
		c.draw_line(Vector2(rf_x, rf_y - 34), Vector2(rf_x, rf_y - 16),
			Color(rf_cols[rf_i], 0.55), 5.0, true)
		var rf_pts := PackedVector2Array()
		rf_pts.append(Vector2(rf_x, rf_y - 24))
		for rf_k in 17:
			var rf_a := -PI * 0.5 + float(rf_k) / 16.0 * TAU
			var rf_rr := 16.0 * (0.55 + 0.45 * (0.5 + 0.5 * sin(rf_a)))
			rf_pts.append(Vector2(rf_x + cos(rf_a) * rf_rr, rf_y + sin(rf_a) * 16.0))
		c.draw_polygon(rf_pts, PackedColorArray([rf_cols[rf_i]]))
		c.draw_circle(Vector2(rf_x - 4, rf_y + 5), 4.5, Color(1, 1, 1, 0.8))
	# rooftops with glowing splash pads and lit windows
	for rf_i in 4:
		var rf_x := center.x - 84.0 + float(rf_i) * 56.0
		rrect(c, Rect2(rf_x - 27, center.y + 82, 54, 46), 4,
			Color(0.16, 0.20, 0.40), Color(1, 1, 1, 0.35), 2)
		c.draw_polygon(PackedVector2Array([
			Vector2(rf_x - 31, center.y + 84), Vector2(rf_x + 31, center.y + 84),
			Vector2(rf_x + 17, center.y + 64), Vector2(rf_x - 17, center.y + 64)]),
			PackedColorArray([Color(0.11, 0.14, 0.30)]))
		rrect(c, Rect2(rf_x - 9, center.y + 96, 18, 20), 3,
			Color(1.0, 0.82, 0.42) if rf_i % 2 == 0 else Color(0.24, 0.30, 0.52))
		var rf_ring := PackedVector2Array()
		for rf_k in 29:
			var rf_a := float(rf_k) / 28.0 * TAU
			rf_ring.append(Vector2(rf_x, center.y + 70) +
				Vector2(cos(rf_a) * 24.0, sin(rf_a) * 8.0))
		c.draw_polyline(rf_ring, rf_cols[rf_i], 5.0, true)
		c.draw_circle(Vector2(rf_x, center.y + 70), 4.0, rf_cols[rf_i])
	# ambient rain streaks and a sparkle
	for rf_i in 10:
		var rf_rx := center.x - 108.0 + fmod(float(rf_i) * 41.0, 216.0)
		var rf_ry := center.y - 52.0 + fmod(time_alive * 210.0 + float(rf_i) * 37.0, 112.0)
		c.draw_line(Vector2(rf_rx, rf_ry), Vector2(rf_rx - 4, rf_ry + 18),
			Color(0.70, 0.85, 1.0, 0.55), 2.5, true)
	c.draw_polygon(star_points(center + Vector2(104, -118), 18, 8),
		PackedColorArray([accent2()]))
	c.draw_polygon(star_points(center + Vector2(-108, -30), 13, 6),
		PackedColorArray([accent()]))
