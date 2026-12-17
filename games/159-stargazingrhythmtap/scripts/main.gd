# Stargazing Rhythm Tap — named constellations are drawn as star maps
# and their stars twinkle as notes, travelling star to star along the
# constellation lines. Tap each star as its ring closes on the beat;
# light enough of the pattern and the whole constellation blazes,
# unlocking the next constellation at a new, faster tempo. Distinct
# from drum call-and-response, falling rain notes, train joint pairs,
# kitchen lanes and harbour fog echoes: the chart itself is the track.
extends "res://scripts/core.gd"

const PH_INTRO := 0
const PH_PLAY := 1
const PH_LIT := 2
const PH_CLOUDED := 3

# [name, star positions (normalised), edges between stars]
var charts: Array = [
	["Lyra", [Vector2(0.50, 0.05), Vector2(0.38, 0.30), Vector2(0.62, 0.30),
		Vector2(0.33, 0.60), Vector2(0.67, 0.60)],
		[[0, 1], [0, 2], [1, 3], [2, 4], [3, 4]]],
	["Cassiopeia", [Vector2(0.05, 0.28), Vector2(0.27, 0.64), Vector2(0.50, 0.32),
		Vector2(0.73, 0.68), Vector2(0.95, 0.24)],
		[[0, 1], [1, 2], [2, 3], [3, 4]]],
	["Ursa Minor", [Vector2(0.07, 0.74), Vector2(0.29, 0.61), Vector2(0.47, 0.67),
		Vector2(0.61, 0.47), Vector2(0.79, 0.53), Vector2(0.93, 0.33),
		Vector2(0.85, 0.12)],
		[[0, 1], [1, 2], [2, 3], [3, 4], [4, 5], [5, 6], [6, 3]]],
	["Cygnus", [Vector2(0.50, 0.04), Vector2(0.50, 0.34), Vector2(0.50, 0.62),
		Vector2(0.50, 0.95), Vector2(0.10, 0.62), Vector2(0.90, 0.62)],
		[[0, 1], [1, 2], [2, 3], [4, 2], [2, 5]]],
	["Orion", [Vector2(0.23, 0.07), Vector2(0.77, 0.07), Vector2(0.38, 0.44),
		Vector2(0.50, 0.50), Vector2(0.62, 0.56), Vector2(0.29, 0.93),
		Vector2(0.73, 0.93)],
		[[0, 2], [1, 4], [2, 3], [3, 4], [2, 5], [4, 6]]],
	["Scorpius", [Vector2(0.09, 0.09), Vector2(0.23, 0.21), Vector2(0.35, 0.35),
		Vector2(0.45, 0.51), Vector2(0.51, 0.67), Vector2(0.61, 0.81),
		Vector2(0.77, 0.90), Vector2(0.93, 0.77)],
		[[0, 1], [1, 2], [2, 3], [3, 4], [4, 5], [5, 6], [6, 7]]],
	["Leo", [Vector2(0.83, 0.14), Vector2(0.67, 0.29), Vector2(0.56, 0.47),
		Vector2(0.63, 0.68), Vector2(0.40, 0.79), Vector2(0.15, 0.87),
		Vector2(0.30, 0.59)],
		[[0, 1], [1, 2], [2, 3], [3, 4], [4, 5], [5, 6], [6, 2]]],
	["Pegasus", [Vector2(0.24, 0.20), Vector2(0.76, 0.20), Vector2(0.76, 0.70),
		Vector2(0.24, 0.70), Vector2(0.05, 0.43), Vector2(0.50, 0.95)],
		[[0, 1], [1, 2], [2, 3], [3, 0], [4, 0], [3, 5]]],
]

var clock: float = 0.0
var phase: int = PH_INTRO
var phase_t: float = 0.0
var finished: bool = false
var target_count: int = 3
var done_count: int = 0
var order: Array = []
var attempt: int = 0
var lives: int = 3
var streak: int = 0
var best_streak: int = 0
var perfects: int = 0
var chart_idx: int = 0
var bpm: int = 64
var beat: float = 0.94
var notes: Array = []        # {star, due, state: 0 wait 1 perfect 2 good 3 miss}
var note_idx: int = 0
var hits: int = 0
var lit_stars: Array = []    # bool per star of current chart
var lit_edges: Array = []    # "a-b" keys lit by hit notes
var miss_flash: Array = []   # seconds left of red flash per star
var hit_flash: Array = []
var msg: String = ""
var msg_t: float = 0.0
var sky: Array = []          # background star field {p, r, ph}
var srng := RandomNumberGenerator.new()

func game_config() -> Dictionary:
	return {
		"title": "Stargazing Rhythm Tap",
		"subtitle": "Tap the stars on the beat.",
		"howto": "Each constellation is a star chart, and its stars twinkle as notes travelling along the lines from star to star. A ring closes on the next star — tap that star as the ring meets it, on the beat.\n\nTaps are graded PERFECT, GOOD or MISS. Light at least two thirds of the notes and the whole constellation blazes, unlocking the next constellation at a new, faster tempo — later charts add half-beat notes. A miss, or tapping the wrong star, costs one of your three clear skies; completing a constellation restores one.\n\nLight every constellation in the night's chart to clear the level. Higher levels chart more constellations at quicker tempos.",
		"hint": "Tap each star as its ring closes",
		"motif": "stargazing",
		"has_levels": true,
		"bg_top": Color(0.043, 0.063, 0.188), "bg_bot": Color(0.141, 0.188, 0.431),
		"accent": Color(1.0, 0.843, 0.416), "accent2": Color(0.498, 0.906, 1.0),
		"panel": Color(0.05, 0.07, 0.20, 0.94),
	}

func _chart() -> Array:
	return charts[chart_idx]

func _star_pos(i: int) -> Vector2:
	var n: Vector2 = _chart()[1][i]
	return Vector2(84.0 + n.x * 552.0, 330.0 + n.y * 640.0)

func _star_count() -> int:
	return (_chart()[1] as Array).size()

func reset_game() -> void:
	clock = 0.0
	finished = false
	lives = 3
	streak = 0
	best_streak = 0
	perfects = 0
	done_count = 0
	attempt = 0
	target_count = 3 + mini(2, (level - 1) / 2)
	var start := ((level - 1) * 3) % charts.size()
	order.clear()
	for k in target_count:
		order.append((start + k) % charts.size())
	srng.seed = 159000 + level * 131
	sky.clear()
	for i in 110:
		sky.append({"p": Vector2(srng.randf_range(8.0, 712.0),
			srng.randf_range(96.0, 1060.0)),
			"r": srng.randf_range(1.2, 3.4), "ph": srng.randf() * TAU})
	_start_chart()

func _start_chart() -> void:
	chart_idx = int(order[done_count])
	bpm = mini(132, 64 + done_count * 9 + (level - 1) * 5
		+ (chart_idx % 3) * 2)
	beat = 60.0 / float(bpm)
	# seeded walk along the chart's own lines, so notes travel the shape
	var r := RandomNumberGenerator.new()
	r.seed = 15901 + level * 1009 + chart_idx * 97 + attempt * 13
	var adj: Array = []
	for i in _star_count():
		adj.append([])
	for e in _chart()[2]:
		adj[int(e[0])].append(int(e[1]))
		adj[int(e[1])].append(int(e[0]))
	var want := mini(15, _star_count() + 4 + done_count)
	var seq: Array = [r.randi_range(0, _star_count() - 1)]
	while seq.size() < want:
		var cur := int(seq[seq.size() - 1])
		var prev := int(seq[seq.size() - 2]) if seq.size() > 1 else -1
		var opts: Array = []
		for nb in adj[cur]:
			if int(nb) != prev:
				opts.append(int(nb))
		if opts.is_empty():
			opts = adj[cur].duplicate()
		seq.append(int(opts[r.randi_range(0, opts.size() - 1)]))
	notes.clear()
	var due := clock + 0.75 + beat * 1.5
	for k in seq.size():
		if k > 0:
			var step := beat
			if done_count >= 1 and r.randf() < 0.22:
				step = beat * 0.5
			due += step
		notes.append({"star": int(seq[k]), "due": due, "state": 0})
	note_idx = 0
	hits = 0
	lit_stars.clear()
	miss_flash.clear()
	hit_flash.clear()
	for i in _star_count():
		lit_stars.append(false)
		miss_flash.append(0.0)
		hit_flash.append(0.0)
	lit_edges.clear()
	phase = PH_INTRO
	phase_t = 0.0
	if done_count == 0 and attempt == 0:
		msg = "✦ %s — %d BPM" % [str(_chart()[0]), bpm]
	elif attempt > 0:
		msg = "☁ %s again — %d BPM" % [str(_chart()[0]), bpm]
	else:
		msg = "♪ New tempo unlocked: %s, %d BPM" % [str(_chart()[0]), bpm]
	msg_t = 2.6
	sfx("select", 0.9 + float(done_count) * 0.08)

func _lead() -> float:
	return beat * 1.5

func _resolve(state: int) -> void:
	var note: Dictionary = notes[note_idx]
	note["state"] = state
	var star := int(note["star"])
	if state == 3:
		streak = 0
		miss_flash[star] = 0.7
		lives -= 1
		sfx("fail", 0.8)
		buzz(60)
		do_shake(5.0)
		var mp := _star_pos(star)
		popup(Vector2(clampf(mp.x, 110.0, 610.0), mp.y - 96.0),
			"MISS", Color(1.0, 0.55, 0.5))
		if lives > 0:
			msg = "A star went dark… %s" % "♥".repeat(lives)
			msg_t = 1.6
	else:
		hits += 1
		streak += 1
		best_streak = maxi(best_streak, streak)
		lit_stars[star] = true
		hit_flash[star] = 0.55
		if note_idx > 0:
			var prev_star := int(notes[note_idx - 1]["star"])
			var key := "%d-%d" % [mini(prev_star, star), maxi(prev_star, star)]
			if not lit_edges.has(key):
				lit_edges.append(key)
		var perfect := state == 1
		if perfect:
			perfects += 1
		var pts := (60 if perfect else 35) + mini(30, streak * 3)
		var sp := _star_pos(star)
		add_score(pts, Vector2(clampf(sp.x, 110.0, 610.0), sp.y - 34.0),
			accent() if perfect else accent2())
		popup(Vector2(clampf(sp.x, 110.0, 610.0), sp.y - 96.0),
			"PERFECT!" if perfect else "Good",
			accent() if perfect else Color(1, 1, 1, 0.92))
		sfx("collect" if perfect else "hit",
			0.85 + float(mini(streak, 10)) * 0.045)
		buzz(14 if perfect else 8)
		burst(sp, accent() if perfect else accent2(),
			16 if perfect else 9, 240.0)
	note_idx += 1
	# Patch 13: a final-note miss that still lights two thirds of
	# the chart completes it (and restores a sky) instead of
	# ending the night before the threshold is checked.
	if note_idx >= notes.size() and hits >= int(ceil(float(notes.size()) * 2.0 / 3.0)):
		lives = maxi(lives, 0)
	elif lives <= 0:
		finished = true
		game_over(false, "Clouds covered the sky over %s. Constellations lit: %d of %d, perfect stars: %d." % [
			str(_chart()[0]), done_count, target_count, perfects])
		return
	if note_idx >= notes.size():
		var need := int(ceil(float(notes.size()) * 2.0 / 3.0))
		if hits >= need:
			phase = PH_LIT
			phase_t = 0.0
			for i in _star_count():
				lit_stars[i] = true
			var bonus := 150 + hits * 10
			add_score(bonus)
			popup(Vector2(W() * 0.5, 1030.0), "+%d" % bonus, accent())
			msg = "✦ %s blazes in full!" % str(_chart()[0])
			msg_t = 2.4
			sfx("levelup", 1.0 + float(done_count) * 0.06)
			buzz(35)
			for i in _star_count():
				burst(_star_pos(i), accent(), 14, 280.0)
			if lives < 3:
				lives += 1
		else:
			phase = PH_CLOUDED
			phase_t = 0.0
			msg = "☁ %s stayed clouded — chart it again" % str(_chart()[0])
			msg_t = 2.4
			sfx("fail", 0.7)

func press(pos: Vector2) -> void:
	if finished or phase != PH_PLAY or note_idx >= notes.size():
		return
	var hit := -1
	var best := 1e9
	for i in _star_count():
		var d := pos.distance_to(_star_pos(i))
		if d < 80.0 and d < best:
			best = d
			hit = i
	if hit < 0:
		burst(pos, Color(1, 1, 1, 0.8), 5, 130.0)
		return
	var note: Dictionary = notes[note_idx]
	var err := clock - float(note["due"])
	if hit != int(note["star"]):
		if err < -0.38:
			# far too early to judge: a harmless twinkle
			sfx("tap", 1.2)
			burst(_star_pos(hit), accent2(), 5, 140.0)
			return
		_resolve(3)
		return
	if err < -0.38:
		sfx("tap", 1.35)
		burst(_star_pos(hit), accent(), 6, 150.0)
		return
	if absf(err) <= 0.12:
		_resolve(1)
	elif absf(err) <= 0.26:
		_resolve(2)
	else:
		_resolve(3)

func tick_game(delta: float) -> void:
	if finished:
		return
	clock += delta
	phase_t += delta
	msg_t = maxf(0.0, msg_t - delta)
	for i in miss_flash.size():
		miss_flash[i] = maxf(0.0, float(miss_flash[i]) - delta)
		hit_flash[i] = maxf(0.0, float(hit_flash[i]) - delta)
	match phase:
		PH_INTRO:
			if phase_t >= 0.75:
				phase = PH_PLAY
				phase_t = 0.0
		PH_PLAY:
			if note_idx < notes.size() \
					and clock > float(notes[note_idx]["due"]) + 0.26:
				_resolve(3)
		PH_LIT:
			if phase_t >= 1.45:
				done_count += 1
				attempt = 0
				if done_count >= target_count:
					finished = true
					var bonus := lives * 100 + best_streak * 10
					add_score(bonus)
					game_over(true, "The whole chart is lit! Perfect stars: %d, best streak %d, bonus +%d." % [
						perfects, best_streak, bonus])
				else:
					_start_chart()
		PH_CLOUDED:
			if phase_t >= 1.3:
				attempt += 1
				_start_chart()

func hud_text() -> String:
	return "Lv%d ★%d/%d %s" % [level, mini(done_count + 1, target_count),
		target_count, "♥".repeat(maxi(lives, 0))]

func _ellipse(c: Control, center: Vector2, rx: float, ry: float, colr: Color) -> void:
	var pts := PackedVector2Array()
	for i in 36:
		var a := float(i) / 36.0 * TAU
		pts.append(center + Vector2(cos(a) * rx, sin(a) * ry))
	c.draw_polygon(pts, PackedColorArray([colr]))

func _sparkle(c: Control, p: Vector2, r: float, colr: Color) -> void:
	# four-pointed star sparkle
	var pts := PackedVector2Array()
	for i in 8:
		var a := -PI / 2.0 + float(i) * PI / 4.0
		var rr := r if i % 2 == 0 else r * 0.30
		pts.append(p + Vector2(cos(a), sin(a)) * rr)
	c.draw_polygon(pts, PackedColorArray([colr]))

func draw_game(c: Control) -> void:
	var w := W()
	var h := H()
	# milky way band drifting behind the chart
	for k in 13:
		var t := float(k) / 12.0
		var mp := Vector2(lerpf(40.0, w - 20.0, t), lerpf(1100.0, 160.0, t))
		_ellipse(c, mp, 150.0, 46.0, Color(0.75, 0.82, 1.0, 0.035))
	# background star field, twinkling
	for s in sky:
		var tw := 0.45 + 0.55 * (0.5 + 0.5 * sin(time_alive * 2.4 + float(s["ph"])))
		c.draw_circle(s["p"], float(s["r"]), Color(1, 1, 1, 0.55 * tw))
	# crescent moon, clear of the chart box
	c.draw_circle(Vector2(648, 238), 27, Color(0.97, 0.95, 0.87, 0.95))
	c.draw_circle(Vector2(635, 229), 23, Color(0.07, 0.10, 0.27, 0.96))
	# hills + telescope silhouette along the foot
	_ellipse(c, Vector2(40, 1160), 420, 150, Color(0.05, 0.09, 0.20))
	_ellipse(c, Vector2(w - 20, 1180), 400, 140, Color(0.04, 0.07, 0.17))
	var tp := Vector2(104, 1026)
	c.draw_line(tp, tp + Vector2(-30, 58), Color(0.03, 0.04, 0.10), 9.0, true)
	c.draw_line(tp, tp + Vector2(30, 58), Color(0.03, 0.04, 0.10), 9.0, true)
	c.draw_line(tp, tp + Vector2(0, 58), Color(0.03, 0.04, 0.10), 8.0, true)
	c.draw_line(tp + Vector2(-16, 16), tp + Vector2(52, -52),
		Color(0.10, 0.13, 0.26), 22.0, true)
	c.draw_line(tp + Vector2(38, -38), tp + Vector2(58, -58),
		Color(0.16, 0.20, 0.38), 26.0, true)
	c.draw_circle(tp + Vector2(60, -60), 9, accent2())
	# constellation lines: faint chart, bright where notes have lit them
	for e in _chart()[2]:
		var a := int(e[0])
		var b := int(e[1])
		var key := "%d-%d" % [mini(a, b), maxi(a, b)]
		if phase == PH_LIT or lit_edges.has(key):
			c.draw_line(_star_pos(a), _star_pos(b), Color(accent(), 0.30), 11.0, true)
			c.draw_line(_star_pos(a), _star_pos(b), Color(accent(), 0.95), 4.5, true)
		else:
			c.draw_line(_star_pos(a), _star_pos(b),
				Color(0.65, 0.78, 1.0, 0.38), 3.0, true)
	# travelling glow along the line to the next note's star
	if phase == PH_PLAY and note_idx < notes.size():
		var note: Dictionary = notes[note_idx]
		var due := float(note["due"])
		var from := _star_pos(int(note["star"]))
		if note_idx > 0:
			from = _star_pos(int(notes[note_idx - 1]["star"]))
		var t := clampf(1.0 - (due - clock) / _lead(), 0.0, 1.0)
		if t > 0.0:
			var gp := from.lerp(_star_pos(int(note["star"])), t)
			c.draw_circle(gp, 20.0, Color(accent2(), 0.28))
			c.draw_circle(gp, 8.0, Color(1, 1, 1, 0.9))
	# the stars themselves
	for i in _star_count():
		var p := _star_pos(i)
		var lit := bool(lit_stars[i])
		var is_next := phase == PH_PLAY and note_idx < notes.size() \
			and int(notes[note_idx]["star"]) == i
		var pulse := 1.0 + 0.14 * sin(time_alive * 3.0 + float(i) * 1.9)
		if lit or phase == PH_LIT:
			c.draw_circle(p, 34.0 * pulse, Color(accent(), 0.22))
			_sparkle(c, p, 30.0 * pulse, accent())
			c.draw_circle(p, 10.0, Color(1, 0.97, 0.88))
		elif is_next:
			c.draw_circle(p, 30.0 * pulse, Color(accent2(), 0.25))
			_sparkle(c, p, 26.0 * pulse, Color(0.92, 0.98, 1.0))
			c.draw_circle(p, 9.0, Color(1, 1, 1))
		else:
			_sparkle(c, p, 19.0 * pulse, Color(0.78, 0.86, 1.0, 0.85))
			c.draw_circle(p, 6.5, Color(0.95, 0.97, 1.0, 0.9))
		if float(hit_flash[i]) > 0.0:
			c.draw_arc(p, 40.0 + (0.55 - float(hit_flash[i])) * 70.0, 0, TAU,
				36, Color(accent(), float(hit_flash[i]) * 1.2), 5.0, true)
		if float(miss_flash[i]) > 0.0:
			c.draw_circle(p, 36.0, Color(1.0, 0.25, 0.2, float(miss_flash[i]) * 0.4))
			dtext(c, "✕", p, 40, Color(1, 1, 1, float(miss_flash[i]) * 1.3))
	# closing ring on the next note: meets the star exactly on the beat
	if phase == PH_PLAY and note_idx < notes.size():
		var note2: Dictionary = notes[note_idx]
		var remain := float(note2["due"]) - clock
		var p2 := _star_pos(int(note2["star"]))
		var rr := 36.0 + clampf(remain / _lead(), 0.0, 1.0) * 62.0
		var ring_col := accent() if absf(remain) <= 0.12 else accent2()
		c.draw_arc(p2, rr, 0, TAU, 48, Color(ring_col, 0.95), 6.0, true)
		c.draw_arc(p2, 36.0, 0, TAU, 40, Color(1, 1, 1, 0.55), 3.0, true)
		# faint preview ring on the note after next
		if note_idx + 1 < notes.size():
			var p3 := _star_pos(int(notes[note_idx + 1]["star"]))
			c.draw_arc(p3, 30.0, 0, TAU, 32, Color(1, 1, 1, 0.30), 3.0, true)
	# banner: constellation + tempo (below the HUD strip)
	rrect(c, Rect2(w / 2 - 330, 100, 660, 62), 26, Color(0, 0, 0, 0.48))
	var banner := "✦ %s  •  %d BPM" % [str(_chart()[0]), bpm]
	if msg != "" and msg_t > 0.0 and phase != PH_PLAY:
		banner = msg
	dtext(c, banner, Vector2(w / 2, 131),
		31 if banner.length() <= 38 else 26, ink())
	# note progress bar under the banner
	rrect(c, Rect2(150, 178, 420, 13), 6, Color(0, 0, 0, 0.45))
	var frac := float(note_idx) / float(maxi(notes.size(), 1))
	if frac > 0.01:
		rrect(c, Rect2(150, 178, 420.0 * frac, 13), 6, accent())
	# constellation dots at the bar's right
	for k in target_count:
		var dx := 596.0 + float(k) * 34.0
		var colr := accent() if k < done_count else Color(1, 1, 1, 0.35)
		if k == done_count:
			c.draw_arc(Vector2(dx, 184), 13.0 + sin(time_alive * 6.0) * 2.0,
				0, TAU, 24, accent2(), 3.5, true)
		_sparkle(c, Vector2(dx, 184), 11.0, colr)
	# info pill above the hint strip: streak + note count
	rrect(c, Rect2(w / 2 - 300, 1088, 600, 52), 24, Color(0, 0, 0, 0.45))
	var flame := "★" if streak >= 5 else "♪"
	dtext(c, "%s Streak %d  •  Star %d/%d  •  Lit %d/%d" % [
		flame, streak, mini(note_idx + 1, notes.size()), notes.size(),
		done_count, target_count], Vector2(w / 2, 1114), 27,
		Color(1, 1, 1, 0.95), false)

func selftest_step(_i: int) -> void:
	# tap each star as its ring closes, like a steady stargazer;
	# the tempo itself paces the bot through the chart
	if finished or phase != PH_PLAY or note_idx >= notes.size():
		return
	if clock >= float(notes[note_idx]["due"]) - 0.015:
		press(_star_pos(int(notes[note_idx]["star"])))

# Menu motif (extracted verbatim from core draw_menu_art, "stargazing" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	center.y += 30
	# star chart panel: a constellation mid-song, ring
	# closing on the next star, telescope on the hill
	var sgr_panel := Rect2(center + Vector2(-196, -152),
		Vector2(392, 304))
	rrect(c, sgr_panel, 30, Color(0.05, 0.07, 0.20))
	for sgr_k in 46:
		var sgr_sx: float = -182.0 + fmod(float(sgr_k) * 137.31, 364.0)
		var sgr_sy: float = -138.0 + fmod(float(sgr_k) * 89.17, 250.0)
		var sgr_tw: float = 0.35 + 0.65 * (0.5 + 0.5
			* sin(time_alive * 2.6 + float(sgr_k) * 1.7))
		c.draw_circle(center + Vector2(sgr_sx, sgr_sy),
			1.6 + fmod(float(sgr_k) * 0.9, 2.2),
			Color(1, 1, 1, 0.6 * sgr_tw))
	# crescent moon
	c.draw_circle(center + Vector2(152, -108), 24,
		Color(0.97, 0.95, 0.87))
	c.draw_circle(center + Vector2(141, -116), 20,
		Color(0.05, 0.07, 0.20))
	# hills along the foot of the panel
	var sgr_hill := PackedVector2Array()
	for sgr_k2 in 25:
		var sgr_hx: float = -196.0 + float(sgr_k2) * 16.34
		var sgr_hy: float = 118.0 - sin(float(sgr_k2) / 24.0 * PI) * 34.0
		sgr_hill.append(center + Vector2(sgr_hx, sgr_hy))
	sgr_hill.append(center + Vector2(196, 152))
	sgr_hill.append(center + Vector2(-196, 152))
	c.draw_polygon(sgr_hill, PackedColorArray([Color(0.04, 0.09, 0.16)]))
	# the constellation: Lyra's shape, half of it lit gold
	var sgr_stars: Array = [Vector2(-6, -118), Vector2(-58, -52),
		Vector2(46, -52), Vector2(-76, 34), Vector2(64, 34)]
	var sgr_edges: Array = [[0, 1], [0, 2], [1, 3], [2, 4], [3, 4]]
	for sgr_e in sgr_edges:
		var sgr_a: Vector2 = center + (sgr_stars[int(sgr_e[0])] as Vector2)
		var sgr_b: Vector2 = center + (sgr_stars[int(sgr_e[1])] as Vector2)
		var sgr_lit: bool = int(sgr_e[0]) < 2 and int(sgr_e[1]) < 3
		c.draw_line(sgr_a, sgr_b,
			Color(accent(), 0.95) if sgr_lit
			else Color(0.65, 0.78, 1.0, 0.45),
			4.5 if sgr_lit else 3.0, true)
	for sgr_i in sgr_stars.size():
		var sgr_p: Vector2 = center + (sgr_stars[sgr_i] as Vector2)
		var sgr_pulse: float = 1.0 + 0.16 * sin(
			time_alive * 3.2 + float(sgr_i) * 1.9)
		if sgr_i < 3:
			c.draw_circle(sgr_p, 26.0 * sgr_pulse, Color(accent(), 0.22))
			c.draw_polygon(star_points(sgr_p, 23.0 * sgr_pulse, 10.0),
				PackedColorArray([accent()]))
		else:
			c.draw_polygon(star_points(sgr_p, 18.0 * sgr_pulse, 8.0),
				PackedColorArray([Color(0.85, 0.90, 1.0)]))
		c.draw_circle(sgr_p, 6.5, Color(1, 0.98, 0.92))
	# closing ring on the next star, breathing with the beat
	var sgr_next: Vector2 = center + (sgr_stars[3] as Vector2)
	var sgr_ring: float = 34.0 + (0.5 + 0.5
		* sin(time_alive * 2.4)) * 30.0
	c.draw_arc(sgr_next, sgr_ring, 0, TAU, 44,
		Color(accent2(), 0.95), 5.5, true)
	c.draw_arc(sgr_next, 30.0, 0, TAU, 36,
		Color(1, 1, 1, 0.55), 3.0, true)
	# telescope on the hill, aimed at the chart
	var sgr_tp: Vector2 = center + Vector2(-138, 96)
	c.draw_line(sgr_tp, sgr_tp + Vector2(-24, 44),
		Color(0.03, 0.04, 0.10), 8.0, true)
	c.draw_line(sgr_tp, sgr_tp + Vector2(24, 44),
		Color(0.03, 0.04, 0.10), 8.0, true)
	c.draw_line(sgr_tp + Vector2(-12, 12), sgr_tp + Vector2(40, -40),
		Color(0.12, 0.16, 0.32), 19.0, true)
	c.draw_line(sgr_tp + Vector2(28, -28), sgr_tp + Vector2(46, -46),
		Color(0.18, 0.23, 0.42), 22.0, true)
	c.draw_circle(sgr_tp + Vector2(48, -48), 7.5, accent2())
	rrect(c, sgr_panel, 30, Color(0, 0, 0, 0),
		Color(0.16, 0.22, 0.48), 8)
