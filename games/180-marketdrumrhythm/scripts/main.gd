# Market Drum Rhythm — street-market rhythm game (landscape).
# Twist: the street drummers set the beat and the crowd answers
# with off-beat claps, so every song has TWO note types with two
# different inputs: big drum notes land on the beat and are caught
# by tapping the drum, smaller clap notes land between the beats
# (later songs add late syncopated claps) and are caught by
# tapping the clapping hands. Tapping the wrong instrument when a
# note is due misses that note; tapping with nothing due breaks
# your combo. Misses drain the crowd's joy — empty it and the
# market drifts away. Distinct from Drum Circle Rhythm (call and
# response), Rainfall Rhythm Tap (falling rain), Train Track
# Rhythm (joint pairs), Kitchen Rhythm Band (kitchen lanes),
# Harbour Bell Rhythm (fog echo) and Stargazing Rhythm Tap
# (constellation chart): here the skill is splitting your ear
# between the drummers' beat and the crowd's off-beat answer.
extends "res://scripts/core.gd"

const PH_INTRO := 0
const PH_PLAY := 1
const PH_CLEAR := 2
const PH_RETRY := 3

const DRUM := 0
const CLAP := 1
const HIT_X := 252.0
const LANE_Y: Array = [258.0, 466.0]  # drum lane, clap lane
# Bar templates: drum hits on beats 0-3, claps on the off-beats
# between them (0.5 steps). Later bars rest a drum beat and let
# the crowd fill the gap.
const BARS: Array = [
	{"drum": [0.0, 1.0, 2.0, 3.0], "clap": [1.5, 3.5]},
	{"drum": [0.0, 1.0, 2.0, 3.0], "clap": [0.5, 2.5]},
	{"drum": [0.0, 2.0, 3.0], "clap": [0.5, 1.5, 3.5]},
	{"drum": [0.0, 1.0, 3.0], "clap": [1.5, 2.5]},
	{"drum": [0.0, 1.0, 2.0], "clap": [0.5, 2.5, 3.5]},
	{"drum": [0.0, 2.0], "clap": [0.5, 1.5, 2.5, 3.5]},
]

var clock: float = 0.0       # own clock: pause freezes play
var phase: int = PH_INTRO
var phase_t: float = 0.0
var finished: bool = false
var songs_needed: int = 3
var song_idx: int = 0
var attempt: int = 0
var bpm: int = 96
var beat: float = 0.625
var notes: Array = []        # {kind, due, state 0 wait 1 perf 2 good 3 miss}
var note_idx: int = 0
var hits: int = 0
var perfects: int = 0
var streak: int = 0
var best_streak: int = 0
var joy: float = 62.0        # crowd joy 0..100; empty = game over
var drum_flash: float = 0.0
var clap_flash: float = 0.0
var drum_bad: float = 0.0
var clap_bad: float = 0.0
var last_beat_k: int = -1
var msg: String = ""
var msg_t: float = 0.0
var srng := RandomNumberGenerator.new()

func game_config() -> Dictionary:
	return {
		"title": "Market Drum Rhythm",
		"subtitle": "Drums on beat, claps off it.",
		"howto": "Street drummers set the beat and the crowd answers with off-beat claps. Big drum notes ride the top lane and land on the beat — tap the DRUM as each one reaches its ring. Smaller clap notes ride the lower lane between the beats — tap the HANDS for those.\n\nTaps are graded PERFECT, GOOD or MISS. Tapping the wrong instrument when a note is due misses that note, and tapping with nothing due breaks your combo. Misses drain the crowd's joy; perfect notes win it back. If the joy runs out, the market drifts away.\n\nCatch at least two thirds of a song to clear it. Later songs play faster, the drummers rest beats for the crowd to fill, and claps start landing late, off the grid.",
		"hint": "Drum beats, clap off-beats",
		"motif": "marketdrum",
		"has_levels": true,
		"bg_top": Color(0.145, 0.063, 0.180),
		"bg_bot": Color(0.271, 0.110, 0.165),
		"accent": Color(1.0, 0.722, 0.259),
		"accent2": Color(0.302, 0.878, 0.761),
		"panel": Color(0.14, 0.07, 0.14, 0.94),
	}

func _target_pos(kind: int) -> Vector2:
	return Vector2(HIT_X, float(LANE_Y[kind]))

func _note_x(due: float) -> float:
	# notes travel right to left, three beats of warning
	return HIT_X + (due - clock) / beat * 310.0

func reset_game() -> void:
	srng.seed = 180000 + level * 131
	clock = 0.0
	finished = false
	song_idx = 0
	attempt = 0
	streak = 0
	best_streak = 0
	perfects = 0
	joy = 62.0
	drum_flash = 0.0
	clap_flash = 0.0
	drum_bad = 0.0
	clap_bad = 0.0
	_start_song()

func _start_song() -> void:
	bpm = mini(132, 92 + song_idx * 8 + (level - 1) * 5)
	beat = 60.0 / float(bpm)
	# four bars from the templates; early songs keep every drum
	# beat, later songs rest beats and syncopate the claps
	notes.clear()
	var start_due: float = clock + 1.1 + beat * 3.0
	var bar_count: int = 4
	for b in bar_count:
		var tmpl: Dictionary
		if song_idx == 0 and level == 1:
			tmpl = BARS[b % 2]
		elif song_idx == 0:
			tmpl = BARS[(b + level) % 4]
		else:
			tmpl = BARS[srng.randi() % BARS.size()]
		var bar_due: float = start_due + float(b) * 4.0 * beat
		for d in tmpl["drum"]:
			notes.append({"kind": DRUM,
				"due": bar_due + float(d) * beat, "state": 0})
		for cl in tmpl["clap"]:
			var off: float = float(cl)
			# late claps: from song 2 the crowd leans off the grid
			if song_idx >= 1 and srng.randf() < 0.35:
				off += 0.25
			notes.append({"kind": CLAP,
				"due": bar_due + off * beat, "state": 0})
	notes.sort_custom(func(a: Dictionary, b2: Dictionary) -> bool:
		return float(a["due"]) < float(b2["due"]))
	note_idx = 0
	hits = 0
	last_beat_k = -1
	phase = PH_INTRO
	phase_t = 0.0
	if attempt == 0 and song_idx == 0:
		msg = "♪ The drummers are warming up — %d BPM" % bpm
	elif attempt > 0:
		msg = "♫ The crowd wants it again — %d BPM" % bpm
	else:
		msg = "♪ Song %d — %d BPM, mind the claps!" \
			% [song_idx + 1, bpm]
	msg_t = 2.8
	sfx("select", 0.9 + float(song_idx) * 0.08)

func _resolve(state: int) -> void:
	var note: Dictionary = notes[note_idx]
	note["state"] = state
	var kind: int = int(note["kind"])
	var tp: Vector2 = _target_pos(kind)
	if state == 3:
		streak = 0
		joy = maxf(0.0, joy - 12.0)
		if kind == DRUM:
			drum_bad = 0.7
		else:
			clap_bad = 0.7
		sfx("fail", 0.8)
		buzz(55)
		do_shake(5.0)
		popup(Vector2(HIT_X + 172.0, tp.y + 64.0), "MISS",
			Color(1.0, 0.55, 0.48))
	else:
		hits += 1
		streak += 1
		best_streak = maxi(best_streak, streak)
		var perfect: bool = state == 1
		if perfect:
			perfects += 1
		joy = minf(100.0, joy + (4.0 if perfect else 2.0))
		var pts: int = (60 if perfect else 35) \
			+ mini(30, streak * 3)
		add_score(pts, Vector2(HIT_X + 172.0, tp.y - 64.0),
			accent() if perfect else accent2())
		popup(Vector2(HIT_X + 172.0, tp.y + 64.0),
			"PERFECT!" if perfect else "Good",
			accent() if perfect else Color(1, 1, 1, 0.92))
		burst(tp, accent() if kind == DRUM else accent2(),
			16 if perfect else 9, 240.0)
		sfx("hit" if kind == DRUM else "pop",
			(0.72 if kind == DRUM else 1.35)
			+ minf(float(streak), 10.0) * 0.03)
		buzz(14 if perfect else 8)
	note_idx += 1
	# a song already caught to two thirds clears even if the
	# final miss empties the joy meter (Patch Pass 14)
	var final_clear: bool = note_idx >= notes.size() \
		and hits >= int(ceil(float(notes.size()) * 2.0 / 3.0))
	if joy <= 0.0 and not final_clear:
		finished = true
		game_over(false, "The crowd drifted away mid-song. "
			+ "Songs cleared: %d of %d, perfect notes: %d."
			% [song_idx, songs_needed, perfects])
		return
	if note_idx >= notes.size():
		var need: int = int(ceil(float(notes.size()) * 2.0 / 3.0))
		if hits >= need:
			phase = PH_CLEAR
			phase_t = 0.0
			var bonus: int = 150 + hits * 10 + int(joy)
			add_score(bonus)
			popup(Vector2(760.0, 360.0), "+%d" % bonus, accent())
			msg = "★ Song %d cleared — the market dances!" \
				% (song_idx + 1)
			msg_t = 2.6
			sfx("levelup", 1.0 + float(song_idx) * 0.06)
			buzz(35)
			for k in 4:
				burst(Vector2(420.0 + float(k) * 190.0, 300.0),
					accent() if k % 2 == 0 else accent2(),
					18, 300.0)
			joy = minf(100.0, joy + 14.0)
		else:
			phase = PH_RETRY
			phase_t = 0.0
			msg = "The crowd lost the beat — play it again"
			msg_t = 2.6
			sfx("fail", 0.7)
			joy = maxf(joy, 46.0)

func press(pos: Vector2) -> void:
	if finished or phase != PH_PLAY:
		return
	# two distinct inputs: tap the drum, or tap the hands
	var kind: int = -1
	if pos.distance_to(_target_pos(DRUM)) < 118.0:
		kind = DRUM
	elif pos.distance_to(_target_pos(CLAP)) < 118.0:
		kind = CLAP
	if kind < 0:
		burst(pos, Color(1, 1, 1, 0.7), 5, 130.0)
		return
	if kind == DRUM:
		drum_flash = 0.45
	else:
		clap_flash = 0.45
	if note_idx >= notes.size():
		return
	var note: Dictionary = notes[note_idx]
	var err: float = clock - float(note["due"])
	if kind != int(note["kind"]):
		if err < -0.30:
			# far too early to judge: a harmless warm-up tap
			sfx("tap", 1.2)
			return
		_resolve(3)  # wrong instrument as the note lands
		return
	if err < -0.30:
		sfx("tap", 1.35)
		return
	if absf(err) <= 0.11:
		_resolve(1)
	elif absf(err) <= 0.24:
		_resolve(2)
	elif err > 0.24:
		_resolve(3)
	else:
		# early by a hair: combo breaks, note still catchable
		streak = 0
		joy = maxf(0.0, joy - 3.0)
		sfx("bounce", 0.8)
		popup(Vector2(HIT_X + 172.0,
			float(LANE_Y[kind]) + 64.0), "Too soon!",
			Color(1.0, 0.78, 0.50))

func release(_pos: Vector2) -> void:
	pass

func drag(_pos: Vector2, _rel: Vector2) -> void:
	pass

func tick_game(delta: float) -> void:
	if finished:
		return
	clock += delta
	phase_t += delta
	msg_t = maxf(0.0, msg_t - delta)
	drum_flash = maxf(0.0, drum_flash - delta)
	clap_flash = maxf(0.0, clap_flash - delta)
	drum_bad = maxf(0.0, drum_bad - delta)
	clap_bad = maxf(0.0, clap_bad - delta)
	match phase:
		PH_INTRO:
			if phase_t >= 1.1:
				phase = PH_PLAY
				phase_t = 0.0
		PH_PLAY:
			# the drummers keep time under the chart
			if note_idx < notes.size():
				var first_due: float = float(notes[0]["due"])
				var k: int = int(floor((clock - first_due) / beat))
				if k > last_beat_k and clock >= first_due - beat:
					last_beat_k = k
					sfx("tap", 0.62)
			if note_idx < notes.size() \
					and clock > float(notes[note_idx]["due"]) + 0.24:
				_resolve(3)
		PH_CLEAR:
			if phase_t >= 1.5:
				song_idx += 1
				attempt = 0
				if song_idx >= songs_needed:
					finished = true
					var bonus: int = int(joy) * 2 \
						+ best_streak * 10
					add_score(bonus)
					game_over(true, "The whole market is dancing! "
						+ "Perfect notes: %d, best streak %d, "
						% [perfects, best_streak]
						+ "bonus +%d." % bonus)
				else:
					_start_song()
		PH_RETRY:
			if phase_t >= 1.4:
				attempt += 1
				_start_song()

func hud_text() -> String:
	return "Lv%d ♪%d/%d Joy%d" % [level, mini(song_idx + 1,
		songs_needed), songs_needed, int(joy)]

# ---------------------------------------------------------------- drawing
func _ellipse(c: Control, center: Vector2, rx: float, ry: float,
		colr: Color) -> void:
	var pts := PackedVector2Array()
	for i in 36:
		var a: float = float(i) / 36.0 * TAU
		pts.append(center + Vector2(cos(a) * rx, sin(a) * ry))
	c.draw_polygon(pts, PackedColorArray([colr]))

func _draw_drum(c: Control, ctr: Vector2, r: float,
		flash: float, bad: float) -> void:
	# barrel drum seen face-on: rope-tensioned shell, pale skin
	c.draw_circle(ctr, r + 8.0, Color(0.42, 0.22, 0.12))
	c.draw_circle(ctr, r, Color(0.72, 0.38, 0.18))
	for k in 10:
		var a: float = float(k) / 10.0 * TAU
		c.draw_line(ctr + Vector2(cos(a), sin(a)) * (r * 0.80),
			ctr + Vector2(cos(a + 0.31), sin(a + 0.31)) * (r * 0.97),
			Color(0.90, 0.74, 0.48), 4.0, true)
	c.draw_circle(ctr, r * 0.78, Color(0.96, 0.89, 0.74))
	c.draw_arc(ctr, r * 0.78, 0, TAU, 40,
		Color(0.55, 0.34, 0.16), 4.0, true)
	c.draw_circle(ctr, r * 0.20, Color(0.88, 0.80, 0.62))
	if flash > 0.0:
		c.draw_circle(ctr, r * (1.05 - flash * 0.2),
			Color(1.0, 0.85, 0.40, flash * 0.55))
	if bad > 0.0:
		c.draw_circle(ctr, r * 1.02,
			Color(1.0, 0.25, 0.20, bad * 0.45))
		dtext(c, "✕", ctr, 52, Color(1, 1, 1, bad * 1.3))

func _draw_hands(c: Control, ctr: Vector2, s: float,
		flash: float, bad: float, clap_amt: float) -> void:
	# two clapping hands meeting at the centre, palms in
	var gap: float = lerpf(30.0, 7.0, clap_amt) * s
	for side in [-1.0, 1.0]:
		var palm: Vector2 = ctr + Vector2(side * gap, 6.0 * s)
		_ellipse(c, palm, 24.0 * s, 30.0 * s,
			Color(0.98, 0.78, 0.60))
		for f in 4:
			var fy: float = -26.0 * s + float(f) * 13.0 * s
			var tip: Vector2 = palm + Vector2(-side * 20.0 * s, fy)
			c.draw_line(palm + Vector2(-side * 6.0 * s, fy * 0.7),
				tip, Color(0.93, 0.66, 0.45), 10.0 * s, true)
			c.draw_circle(tip, 5.5 * s, Color(0.93, 0.66, 0.45))
		# cuff
		rrect(c, Rect2(palm + Vector2(side * 16.0 * s, 16.0 * s),
			Vector2(26.0 * s, 20.0 * s)), 6,
			accent2().darkened(0.15))
	if clap_amt > 0.75:
		for k in 5:
			var a: float = -PI / 2.0 + float(k - 2) * 0.5
			c.draw_line(ctr + Vector2(cos(a), sin(a)) * 44.0 * s,
				ctr + Vector2(cos(a), sin(a)) * 60.0 * s,
				Color(1.0, 0.90, 0.50, 0.9), 4.5, true)
	if flash > 0.0:
		c.draw_circle(ctr, 62.0 * s,
			Color(0.45, 0.95, 0.85, flash * 0.5))
	if bad > 0.0:
		c.draw_circle(ctr, 60.0 * s,
			Color(1.0, 0.25, 0.20, bad * 0.45))
		dtext(c, "✕", ctr, 52, Color(1, 1, 1, bad * 1.3))

func _draw_market(c: Control) -> void:
	var w: float = W()
	var h: float = H()
	# dusk skyline behind the stalls
	for k in 6:
		var bx: float = 40.0 + float(k) * 205.0
		var bh: float = 130.0 + float((k * 41) % 3) * 42.0
		c.draw_rect(Rect2(bx, 210.0 - bh, 150, bh + 60.0),
			Color(0.16, 0.09, 0.22))
		for wy in 3:
			for wx in 3:
				if (wx + wy + k) % 2 == 0:
					c.draw_rect(Rect2(bx + 18.0 + float(wx) * 42.0,
						210.0 - bh + 18.0 + float(wy) * 40.0,
						20, 26), Color(1.0, 0.82, 0.45, 0.75))
	# string lights swooping over the street
	for strand in 2:
		var y0: float = 128.0 + float(strand) * 44.0
		var prev := Vector2(-10, y0)
		for k in 33:
			var t: float = float(k) / 32.0
			var p := Vector2(t * (w + 20.0) - 10.0,
				y0 + sin(t * PI * 3.0 + float(strand)) * 16.0
				+ sin(t * PI) * 22.0)
			c.draw_line(prev, p, Color(0.10, 0.06, 0.10, 0.8), 2.5, true)
			prev = p
			if k % 2 == 0:
				var tw: float = 0.65 + 0.35 \
					* sin(clock * 3.0 + float(k) * 1.3)
				var bulb_cols: Array = [accent(), accent2(),
					Color(1.0, 0.45, 0.55)]
				c.draw_circle(p + Vector2(0, 9), 7.0,
					Color(bulb_cols[(k / 2 + strand) % 3], tw))
	# market stalls at the far end of the lanes
	for k in 2:
		var sx: float = 1062.0
		var sy: float = 168.0 + float(k) * 208.0
		rrect(c, Rect2(sx, sy + 44.0, 168, 92), 8,
			Color(0.45, 0.28, 0.16), Color(0.28, 0.16, 0.09), 3)
		for stripe in 6:
			var scol: Color = Color(0.88, 0.30, 0.28) \
				if stripe % 2 == 0 else Color(0.97, 0.93, 0.84)
			c.draw_polygon(PackedVector2Array([
				Vector2(sx - 12.0 + float(stripe) * 32.0, sy + 48.0),
				Vector2(sx + 4.0 + float(stripe) * 32.0, sy),
				Vector2(sx + 36.0 + float(stripe) * 32.0, sy),
				Vector2(sx + 20.0 + float(stripe) * 32.0, sy + 48.0)]),
				PackedColorArray([scol]))
		for jar in 4:
			var jx: float = sx + 24.0 + float(jar) * 38.0
			rrect(c, Rect2(jx, sy + 74.0, 26, 38), 7,
				[Color(0.95, 0.55, 0.20), Color(0.45, 0.80, 0.40),
					Color(0.90, 0.35, 0.45),
					Color(0.98, 0.80, 0.30)][jar])
	# street + crowd silhouettes bobbing along the bottom
	c.draw_rect(Rect2(0, h - 104.0, w, 104.0), Color(0.20, 0.11, 0.14))
	for k in 16:
		var cx0: float = 36.0 + float(k) * 80.0
		var bob: float = sin(clock * (TAU / maxf(beat, 0.2))
			+ float(k) * 0.9) * (3.0 + joy * 0.05)
		var head_y: float = h - 62.0 + bob
		c.draw_circle(Vector2(cx0, head_y), 21.0,
			Color(0.10, 0.06, 0.12))
		_ellipse(c, Vector2(cx0, head_y + 38.0), 30.0, 24.0,
			Color(0.10, 0.06, 0.12))
		if k % 3 == 1:
			# crowd hands clapping on the off-beats
			var clap_amt: float = 0.5 + 0.5 * sin(
				clock * (TAU / maxf(beat, 0.2)) + PI)
			var hg: float = lerpf(17.0, 4.0, clap_amt)
			c.draw_circle(Vector2(cx0 - hg, head_y - 26.0), 8.0,
				Color(0.10, 0.06, 0.12))
			c.draw_circle(Vector2(cx0 + hg, head_y - 26.0), 8.0,
				Color(0.10, 0.06, 0.12))

func draw_game(c: Control) -> void:
	var w: float = W()
	_draw_market(c)
	# banner: song + tempo + streak (below the HUD strip)
	rrect(c, Rect2(w / 2 - 360, 92, 720, 54), 26,
		Color(0, 0, 0, 0.48))
	var banner: String = "♪ Song %d/%d  •  %d BPM  •  streak %d" \
		% [mini(song_idx + 1, songs_needed), songs_needed, bpm,
			streak]
	if msg_t > 0.0 and msg != "" and phase != PH_PLAY:
		banner = msg
	dtext(c, banner, Vector2(w / 2, 119),
		28 if banner.length() <= 36 else 26, ink())
	# the two lanes with moving beat markers
	for kind in 2:
		var ly: float = float(LANE_Y[kind])
		var lane_col: Color = accent() if kind == DRUM else accent2()
		rrect(c, Rect2(120, ly - 62.0, w - 150.0, 124), 34,
			Color(0.08, 0.05, 0.12, 0.55),
			Color(lane_col, 0.45), 2)
		c.draw_line(Vector2(140, ly), Vector2(w - 44.0, ly),
			Color(lane_col, 0.35), 4.0, true)
		if notes.size() > 0:
			var first_due: float = float(notes[0]["due"])
			for b in 14:
				var bx: float = _note_x(first_due
					+ float(b) * beat
					+ (0.0 if kind == DRUM else 0.5 * beat))
				if bx > HIT_X - 70.0 and bx < w - 50.0:
					c.draw_line(Vector2(bx, ly - 44.0),
						Vector2(bx, ly + 44.0),
						Color(1, 1, 1, 0.14), 3.0, true)
	# notes riding the lanes (next note ringed)
	for i in notes.size():
		var note: Dictionary = notes[i]
		if int(note["state"]) != 0:
			continue
		var nx: float = _note_x(float(note["due"]))
		if nx < HIT_X - 90.0 or nx > w + 70.0:
			continue
		var kind2: int = int(note["kind"])
		var np := Vector2(nx, float(LANE_Y[kind2]))
		if i == note_idx and phase == PH_PLAY:
			var remain: float = float(note["due"]) - clock
			var rr: float = 52.0 + clampf(remain / beat, 0.0, 1.0) \
				* 34.0
			c.draw_arc(np, rr, 0, TAU, 40,
				Color(1, 1, 1, 0.75), 4.0, true)
		if kind2 == DRUM:
			_draw_drum(c, np, 36.0, 0.0, 0.0)
		else:
			var clap_amt: float = clampf(
				1.0 - absf(float(note["due"]) - clock) / beat,
				0.15, 1.0)
			_draw_hands(c, np, 0.82, 0.0, 0.0, clap_amt)
	# hit targets: the drum and the hands you actually tap
	for kind3 in 2:
		var tp: Vector2 = _target_pos(kind3)
		var tcol: Color = accent() if kind3 == DRUM else accent2()
		var pulse: float = 1.0 + 0.05 * sin(clock * 5.0
			+ float(kind3) * PI)
		c.draw_circle(tp, 84.0 * pulse, Color(tcol, 0.16))
		c.draw_arc(tp, 84.0 * pulse, 0, TAU, 48,
			Color(tcol, 0.85), 5.0, true)
		c.draw_arc(tp, 62.0, 0, TAU, 44, Color(1, 1, 1, 0.5), 3.0, true)
	_draw_drum(c, _target_pos(DRUM), 56.0, drum_flash, drum_bad)
	var idle_clap: float = 0.5 + 0.5 * sin(
		clock * (TAU / maxf(beat, 0.2)) + PI)
	_draw_hands(c, _target_pos(CLAP), 1.25, clap_flash, clap_bad,
		idle_clap)
	# instrument labels clear of the lanes
	rrect(c, Rect2(142, 150, 220, 42), 21, Color(0, 0, 0, 0.55))
	dtext(c, "DRUM = beat", Vector2(252, 171), 25, accent())
	rrect(c, Rect2(120, 556, 264, 42), 21, Color(0, 0, 0, 0.55))
	dtext(c, "HANDS = off-beat", Vector2(252, 577), 25, accent2())
	# song progress + crowd joy meter, right of the labels
	var pbar := Rect2(470, 560, 500, 30)
	rrect(c, pbar, 15, Color(0, 0, 0, 0.50),
		Color(1, 1, 1, 0.32), 2)
	var pfrac: float = float(note_idx) \
		/ float(maxi(notes.size(), 1))
	if pfrac > 0.02:
		rrect(c, Rect2(pbar.position + Vector2(3, 3),
			Vector2((pbar.size.x - 6.0) * pfrac, pbar.size.y - 6.0)),
			12, accent())
	rrect(c, Rect2(pbar.get_center().x - 88.0, pbar.position.y + 2.0, 176.0, 26.0),
		13, Color(0.04, 0.02, 0.04, 0.82))
	dtext(c, "Notes %d/%d" % [note_idx, notes.size()],
		pbar.get_center(), 23, Color.WHITE)
	var jbar := Rect2(1010, 560, 226, 30)
	rrect(c, jbar, 15, Color(0, 0, 0, 0.50),
		Color(1, 1, 1, 0.32), 2)
	if joy > 2.0:
		var jcol: Color = Color(0.45, 0.90, 0.45) if joy > 34.0 \
			else Color(0.95, 0.42, 0.30)
		rrect(c, Rect2(jbar.position + Vector2(3, 3),
			Vector2((jbar.size.x - 6.0) * joy / 100.0,
				jbar.size.y - 6.0)), 12, jcol)
	rrect(c, Rect2(jbar.get_center().x - 56.0, jbar.position.y + 2.0, 112.0, 26.0),
		13, Color(0.04, 0.02, 0.04, 0.82))
	dtext(c, "Joy %d" % int(joy), jbar.get_center(), 23, Color.WHITE)

func selftest_step(_i: int) -> void:
	# Bot: taps the drum for beat notes and the hands for off-beat
	# claps as each note lands — the song tempo paces it, and
	# three songs run well past the screenshot sequence.
	if finished or phase != PH_PLAY or note_idx >= notes.size():
		return
	var note: Dictionary = notes[note_idx]
	if clock >= float(note["due"]) - 0.015:
		press(_target_pos(int(note["kind"])))

# Menu motif (extracted verbatim from core draw_menu_art, "marketdrum" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	center.y += 30
	# street-market panel: the big drum on the beat,
	# clapping hands answering off it, notes riding
	# two lanes under the string lights
	var mdr_panel := Rect2(center + Vector2(-196, -152),
		Vector2(392, 304))
	rrect(c, mdr_panel, 30, Color(0.17, 0.08, 0.20))
	# stall awning stripes across the top
	for mdr_stripe in 8:
		var mdr_sx: float = -180.0 + float(mdr_stripe) * 45.0
		var mdr_scol: Color = Color(0.88, 0.30, 0.28) \
			if mdr_stripe % 2 == 0 \
			else Color(0.97, 0.93, 0.84)
		c.draw_polygon(PackedVector2Array([
			center + Vector2(mdr_sx, -102),
			center + Vector2(mdr_sx + 7, -148),
			center + Vector2(mdr_sx + 52, -148),
			center + Vector2(mdr_sx + 45, -102)]),
			PackedColorArray([mdr_scol]))
	# string lights under the awning
	for mdr_k in 9:
		var mdr_lx: float = -168.0 + float(mdr_k) * 42.0
		var mdr_ly: float = -84.0 \
			+ sin(float(mdr_k) / 8.0 * PI) * 14.0
		var mdr_tw: float = 0.65 + 0.35 \
			* sin(time_alive * 3.0 + float(mdr_k) * 1.3)
		var mdr_bulb: Array = [accent(), accent2(),
			Color(1.0, 0.45, 0.55)]
		c.draw_circle(center + Vector2(mdr_lx, mdr_ly), 7.0,
			Color(mdr_bulb[mdr_k % 3], mdr_tw))
	# the two lanes: drum beats above, claps below
	rrect(c, Rect2(center + Vector2(-184, -58),
		Vector2(368, 76)), 30, Color(0.08, 0.05, 0.12, 0.55),
		Color(accent(), 0.45), 2)
	rrect(c, Rect2(center + Vector2(-184, 34),
		Vector2(368, 76)), 30, Color(0.08, 0.05, 0.12, 0.55),
		Color(accent2(), 0.45), 2)
	# drum notes on the beat, marching to the drum
	for mdr_n in 3:
		var mdr_np: Vector2 = center + Vector2(
			2.0 + float(mdr_n) * 64.0, -20)
		c.draw_circle(mdr_np, 24.0, Color(0.42, 0.22, 0.12))
		c.draw_circle(mdr_np, 21.0, Color(0.72, 0.38, 0.18))
		c.draw_circle(mdr_np, 16.0, Color(0.96, 0.89, 0.74))
		c.draw_circle(mdr_np, 5.0, Color(0.88, 0.80, 0.62))
	# clap notes between the beats, offset half a step
	for mdr_n2 in 3:
		var mdr_cp: Vector2 = center + Vector2(
			30.0 + float(mdr_n2) * 62.0, 72)
		var mdr_amt: float = 0.5 + 0.5 * sin(
			time_alive * 6.0 + float(mdr_n2) * 2.1)
		var mdr_gap: float = lerpf(17.0, 5.0, mdr_amt)
		for mdr_side in [-1.0, 1.0]:
			var mdr_palm: Vector2 = mdr_cp \
				+ Vector2(mdr_side * mdr_gap, 3)
			c.draw_circle(mdr_palm, 13.0,
				Color(0.98, 0.78, 0.60))
			for mdr_f in 3:
				var mdr_fy: float = -12.0 \
					+ float(mdr_f) * 10.0
				c.draw_line(mdr_palm
					+ Vector2(-mdr_side * 4.0, mdr_fy * 0.7),
					mdr_palm + Vector2(-mdr_side * 15.0,
						mdr_fy), Color(0.93, 0.66, 0.45), 7.0, true)
		if mdr_amt > 0.8:
			c.draw_arc(mdr_cp, 30.0, -PI * 0.85, -PI * 0.15,
				16, Color(1.0, 0.90, 0.50, 0.9), 4.0, true)
	# the big drum you tap, ringed on the beat
	var mdr_drum: Vector2 = center + Vector2(-122, -20)
	var mdr_pulse: float = 1.0 + 0.06 * sin(time_alive * 5.0)
	c.draw_circle(mdr_drum, 52.0 * mdr_pulse,
		Color(accent(), 0.18))
	c.draw_arc(mdr_drum, 52.0 * mdr_pulse, 0, TAU, 44,
		Color(accent(), 0.85), 5.0, true)
	c.draw_circle(mdr_drum, 44.0, Color(0.42, 0.22, 0.12))
	c.draw_circle(mdr_drum, 40.0, Color(0.72, 0.38, 0.18))
	for mdr_r in 10:
		var mdr_ra: float = float(mdr_r) / 10.0 * TAU
		c.draw_line(mdr_drum
			+ Vector2(cos(mdr_ra), sin(mdr_ra)) * 31.0,
			mdr_drum + Vector2(cos(mdr_ra + 0.31),
				sin(mdr_ra + 0.31)) * 39.0,
			Color(0.90, 0.74, 0.48), 4.0, true)
	c.draw_circle(mdr_drum, 31.0, Color(0.96, 0.89, 0.74))
	c.draw_arc(mdr_drum, 31.0, 0, TAU, 36,
		Color(0.55, 0.34, 0.16), 4.0, true)
	c.draw_circle(mdr_drum, 9.0, Color(0.88, 0.80, 0.62))
	# drumsticks raised over the skin
	var mdr_hit: float = 0.5 + 0.5 * sin(time_alive * 5.0)
	c.draw_line(mdr_drum + Vector2(-44, -62),
		mdr_drum + Vector2(-12, -22 - mdr_hit * 12.0),
		Color(0.85, 0.66, 0.40), 7.0, true)
	c.draw_line(mdr_drum + Vector2(46, -60),
		mdr_drum + Vector2(14, -24
			- (1.0 - mdr_hit) * 12.0),
		Color(0.85, 0.66, 0.40), 7.0, true)
	# the clapping hands you tap, answering off-beat
	var mdr_hands: Vector2 = center + Vector2(-122, 72)
	c.draw_circle(mdr_hands, 50.0, Color(accent2(), 0.16))
	c.draw_arc(mdr_hands, 50.0, 0, TAU, 44,
		Color(accent2(), 0.85), 5.0, true)
	var mdr_clap: float = 0.5 + 0.5 * sin(
		time_alive * 5.0 + PI)
	var mdr_hgap: float = lerpf(34.0, 9.0, mdr_clap)
	for mdr_side2 in [-1.0, 1.0]:
		var mdr_hp: Vector2 = mdr_hands \
			+ Vector2(mdr_side2 * mdr_hgap, 6)
		var mdr_ell := PackedVector2Array()
		for mdr_e in 28:
			var mdr_ea: float = float(mdr_e) / 28.0 * TAU
			mdr_ell.append(mdr_hp + Vector2(
				cos(mdr_ea) * 22.0, sin(mdr_ea) * 28.0))
		c.draw_polygon(mdr_ell,
			PackedColorArray([Color(0.98, 0.78, 0.60)]))
		for mdr_f2 in 4:
			var mdr_fy2: float = -24.0 + float(mdr_f2) * 13.0
			c.draw_line(mdr_hp
				+ Vector2(-mdr_side2 * 6.0, mdr_fy2 * 0.7),
				mdr_hp + Vector2(-mdr_side2 * 20.0, mdr_fy2),
				Color(0.93, 0.66, 0.45), 9.0, true)
			c.draw_circle(mdr_hp
				+ Vector2(-mdr_side2 * 20.0, mdr_fy2), 5.0,
				Color(0.98, 0.78, 0.60))
		rrect(c, Rect2(mdr_hp
			+ Vector2(mdr_side2 * 14.0, 16.0),
			Vector2(24, 18)), 6, accent2().darkened(0.15))
	if mdr_clap > 0.8:
		for mdr_spark in 5:
			var mdr_sa: float = -PI / 2.0 \
				+ float(mdr_spark - 2) * 0.5
			c.draw_line(mdr_hands
				+ Vector2(cos(mdr_sa), sin(mdr_sa)) * 42.0,
				mdr_hands + Vector2(cos(mdr_sa),
					sin(mdr_sa)) * 56.0,
				Color(1.0, 0.90, 0.50, 0.9), 4.5, true)
	# crowd heads bobbing along the street
	for mdr_crowd in 7:
		var mdr_cx: float = -168.0 + float(mdr_crowd) * 56.0
		var mdr_bob: float = sin(time_alive * 5.0
			+ float(mdr_crowd) * 0.9) * 4.0
		c.draw_circle(center + Vector2(mdr_cx,
			128.0 + mdr_bob), 16.0, Color(0.10, 0.06, 0.12))
	rrect(c, mdr_panel, 30, Color(0, 0, 0, 0),
		Color(0.36, 0.16, 0.22), 8)
