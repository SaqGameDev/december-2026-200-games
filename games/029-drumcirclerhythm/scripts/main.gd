# Drum Circle Rhythm — call-and-response around the campfire. The leader
# plays a pattern on decorated drums, you repeat it; the pattern grows by
# one beat every round, timing is judged, mistakes cost composure.
extends "res://scripts/core.gd"

const PH_INTRO := 0
const PH_CALL := 1
const PH_RESPONSE := 2
const PH_CELEBRATE := 3
const PH_STUMBLE := 4

var pad_count: int = 4
var pattern: Array = []        # pad indices, grows by one each round
var phase: int = PH_INTRO
var phase_t: float = 0.0
var call_idx: int = 0          # next beat the leader will play
var response_idx: int = 0      # next beat the player must repeat
var due_t: float = 0.0         # phase_t moment the next tap is due
var beat: float = 0.35         # seconds per beat (tempo rises per level)
var start_len: int = 3
var target_len: int = 7
var round_no: int = 1
var lives: int = 3
var streak: int = 0
var perfects: int = 0
var flash: Array = [0.0, 0.0, 0.0, 0.0, 0.0]
var flash_bad: Array = [0.0, 0.0, 0.0, 0.0, 0.0]
var ripples: Array = []        # {p, t, c}
var pulse_t: float = 9.0       # time since last beat pulse from the fire
var msg: String = ""
var msg_t: float = 0.0
var ember_t: float = 0.0

var pad_cols: Array[Color] = [Color(0.92, 0.32, 0.28), Color(1.0, 0.62, 0.25),
	Color(1.0, 0.85, 0.24), Color(0.30, 0.85, 0.55), Color(0.40, 0.65, 1.0)]
var pad_pitches: Array = [0.66, 0.85, 1.05, 1.30, 1.58]
var pad_names: Array = ["Bass", "Low", "Mid", "High", "Snap"]

func game_config() -> Dictionary:
	return {
		"title": "Drum Circle Rhythm",
		"subtitle": "Hear the call. Answer on the drums.",
		"howto": "Watch and listen: the leader plays\na pattern. Then tap the same\ndrums in the same order.\nOn-beat taps score PERFECT,\nnear taps GOOD. Wrong drum, or\nwaiting too long, costs a heart\nand the pattern replays.\nClear 5 rounds to win. The\npattern grows by one beat each\nround. Level 3 adds a fifth drum.",
		"hint": "Listen, then repeat the pattern",
		"motif": "drums",
		"has_levels": true,
		"bg_top": Color(0.12, 0.06, 0.20), "bg_bot": Color(0.37, 0.16, 0.10),
		"accent": Color(1.0, 0.62, 0.25), "accent2": Color(1.0, 0.85, 0.24),
		"panel": Color(0.16, 0.08, 0.16, 0.94),
	}

func _pad_pos(i: int) -> Vector2:
	var t := 0.5
	if pad_count > 1:
		t = float(i) / float(pad_count - 1)
	var x := lerpf(W() * 0.135, W() * 0.865, t)
	var arc := 1.0 - absf(t - 0.5) * 2.0   # 1 in the middle, 0 at the edges
	var y := H() * 0.705 + arc * H() * 0.065
	return Vector2(x, y)

func _pad_r() -> float:
	return minf(W(), H() * 1.7) * 0.072

func _fire_pos() -> Vector2:
	return Vector2(W() * 0.5, H() * 0.435)

func reset_game() -> void:
	pad_count = 5 if level >= 3 else 4
	start_len = 3 + mini(2, (level - 1) / 2)
	target_len = start_len + 4
	beat = maxf(0.24, 0.35 - float(level - 1) * 0.015)
	lives = 3
	streak = 0
	perfects = 0
	round_no = 1
	pattern.clear()
	for i in start_len:
		pattern.append(rng.randi_range(0, pad_count - 1))
	flash = [0.0, 0.0, 0.0, 0.0, 0.0]
	flash_bad = [0.0, 0.0, 0.0, 0.0, 0.0]
	ripples.clear()
	msg = "The circle gathers…"
	msg_t = 1.2
	phase = PH_INTRO
	phase_t = 0.0

func _start_call() -> void:
	phase = PH_CALL
	phase_t = 0.0
	call_idx = 0
	response_idx = 0
	msg = "♪ Listen to the leader…"
	msg_t = 9.0

func _start_response() -> void:
	phase = PH_RESPONSE
	phase_t = 0.0
	response_idx = 0
	due_t = beat
	msg = "▶ Your turn — repeat %d beats!" % pattern.size()
	msg_t = 9.0
	sfx("select", 1.15)

func _strike(i: int, strength: float) -> void:
	flash[i] = strength
	sfx("hit", float(pad_pitches[i]))
	pulse_t = 0.0
	ripples.append({"p": _pad_pos(i), "t": 0.0, "c": pad_cols[i]})
	if ripples.size() > 14:
		ripples.pop_front()

func _mistake(i: int, why: String) -> void:
	lives -= 1
	streak = 0
	if i >= 0:
		flash_bad[i] = 1.0
	sfx("fail", 0.9)
	buzz(70)
	do_shake(7.0)
	if lives <= 0:
		game_over(false, "The circle fell silent in round %d. Perfect beats: %d." % [round_no, perfects])
		return
	msg = why + "  Composure %s — listen again." % "♥".repeat(lives)
	msg_t = 9.0
	phase = PH_STUMBLE
	phase_t = 0.0

func _round_clear() -> void:
	var bonus := 40 + pattern.size() * 15
	add_score(bonus, _fire_pos() + Vector2(0, -120), accent2())
	burst(_fire_pos() + Vector2(0, -40), accent(), 26, 320.0)
	burst(_fire_pos() + Vector2(0, -40), accent2(), 18, 240.0)
	sfx("success", 1.05)
	msg = "✦ Round %d clear!" % round_no
	msg_t = 9.0
	phase = PH_CELEBRATE
	phase_t = 0.0

func press(pos: Vector2) -> void:
	var hit := -1
	var best := 1e9
	for i in pad_count:
		var d := pos.distance_to(_pad_pos(i))
		if d < _pad_r() + 26.0 and d < best:
			best = d
			hit = i
	if hit < 0:
		return
	if phase == PH_CALL or phase == PH_INTRO:
		# drumming along quietly is fine, but it does not count
		flash[hit] = maxf(float(flash[hit]), 0.45)
		sfx("hit", float(pad_pitches[hit]) * 0.9)
		return
	if phase != PH_RESPONSE:
		return
	var want := int(pattern[response_idx])
	if hit != want:
		_strike(hit, 0.7)
		_mistake(hit, "Wrong drum!")
		return
	# correct drum — judge the timing against the beat
	var err := absf(phase_t - due_t)
	var pts := 20
	var label := "Off-beat"
	if err <= 0.13:
		pts = 55
		label = "PERFECT!"
		perfects += 1
	elif err <= 0.25:
		pts = 35
		label = "Good"
	streak += 1
	if streak >= 6:
		pts += 10
	_strike(hit, 1.0)
	add_score(pts, _pad_pos(hit) + Vector2(0, -_pad_r() - 26), accent2() if label == "PERFECT!" else ink())
	popup(_pad_pos(hit) + Vector2(0, -_pad_r() - 74), label, accent2() if label == "PERFECT!" else Color(1, 1, 1, 0.9))
	if label == "PERFECT!":
		burst(_pad_pos(hit), pad_cols[hit], 12, 220.0)
	response_idx += 1
	due_t = phase_t + beat
	if response_idx >= pattern.size():
		_round_clear()

func tick_game(delta: float) -> void:
	phase_t += delta
	pulse_t += delta
	msg_t = maxf(0.0, msg_t - delta)
	for i in 5:
		flash[i] = maxf(0.0, float(flash[i]) - delta * 2.6)
		flash_bad[i] = maxf(0.0, float(flash_bad[i]) - delta * 2.2)
	var ri := ripples.size() - 1
	while ri >= 0:
		ripples[ri]["t"] = float(ripples[ri]["t"]) + delta
		if float(ripples[ri]["t"]) > 0.55:
			ripples.remove_at(ri)
		ri -= 1
	ember_t -= delta
	if ember_t <= 0.0:
		ember_t = 0.45
		burst(_fire_pos() + Vector2(rng.randf_range(-26, 26), -18), Color(1.0, 0.66, 0.28), 3, 70.0)
	match phase:
		PH_INTRO:
			if phase_t >= 0.22:
				_start_call()
		PH_CALL:
			while call_idx < pattern.size() and phase_t >= 0.10 + float(call_idx) * beat:
				_strike(int(pattern[call_idx]), 1.0)
				call_idx += 1
			if call_idx >= pattern.size() and phase_t >= 0.10 + float(pattern.size()) * beat + 0.08:
				_start_response()
		PH_RESPONSE:
			if phase_t > due_t + 1.8:
				_mistake(-1, "Too slow — the beat was lost!")
		PH_CELEBRATE:
			if phase_t >= 0.55:
				if pattern.size() >= target_len:
					add_score(lives * 100, _fire_pos() + Vector2(0, -140), accent2())
					game_over(true, "The whole circle drums as one! Perfect beats: %d." % perfects)
				else:
					pattern.append(rng.randi_range(0, pad_count - 1))
					round_no += 1
					_start_call()
		PH_STUMBLE:
			if phase_t >= 0.85:
				_start_call()

func hud_text() -> String:
	return "Level %d  •  Round %d  •  %s" % [level, round_no, "♥".repeat(maxi(lives, 0))]

func _ellipse(c: Control, center: Vector2, rx: float, ry: float, colr: Color) -> void:
	var pts := PackedVector2Array()
	for i in 36:
		var a := float(i) / 36.0 * TAU
		pts.append(center + Vector2(cos(a) * rx, sin(a) * ry))
	c.draw_polygon(pts, PackedColorArray([colr]))

func _figure(c: Control, base: Vector2, s: float, robe: Color, arms_up: float) -> void:
	# seated drummer silhouette: robe, head, arms raised by arms_up (0..1)
	var robe_pts := PackedVector2Array([base + Vector2(-52, 0) * s, base + Vector2(52, 0) * s,
		base + Vector2(26, -88) * s, base + Vector2(-26, -88) * s])
	c.draw_polygon(robe_pts, PackedColorArray([robe]))
	c.draw_circle(base + Vector2(0, -112) * s, 24.0 * s, Color(0.16, 0.10, 0.14))
	c.draw_arc(base + Vector2(0, -118) * s, 25.0 * s, PI, TAU, 18, accent(), 9.0 * s, true)
	var sh := base + Vector2(0, -80) * s
	var lift := lerpf(6.0, -64.0, arms_up) * s
	c.draw_line(sh + Vector2(-20, 0) * s, sh + Vector2(-58, lift) * s, Color(0.16, 0.10, 0.14), 13.0 * s, true)
	c.draw_line(sh + Vector2(20, 0) * s, sh + Vector2(58, lift * 0.8) * s, Color(0.16, 0.10, 0.14), 13.0 * s, true)
	c.draw_circle(sh + Vector2(-58, lift) * s, 9.0 * s, Color(0.98, 0.80, 0.64))
	c.draw_circle(sh + Vector2(58, lift * 0.8) * s, 9.0 * s, Color(0.98, 0.80, 0.64))

func _draw_drum(c: Control, i: int) -> void:
	var p := _pad_pos(i)
	var r := _pad_r()
	var colr: Color = pad_cols[i]
	var fl := float(flash[i])
	var bad := float(flash_bad[i])
	var squash := 1.0 - fl * 0.07
	_ellipse(c, p + Vector2(0, r * 0.86), r * 1.04, r * 0.24, Color(0, 0, 0, 0.35))
	# wooden body
	var body := PackedVector2Array([p + Vector2(-r, -r * 0.10), p + Vector2(r, -r * 0.10),
		p + Vector2(r * 0.80, r * 0.82), p + Vector2(-r * 0.80, r * 0.82)])
	c.draw_polygon(body, PackedColorArray([Color(0.42, 0.25, 0.15)]))
	c.draw_polygon(PackedVector2Array([p + Vector2(-r, -r * 0.10), p + Vector2(0, -r * 0.10),
		p + Vector2(0, r * 0.82), p + Vector2(-r * 0.80, r * 0.82)]),
		PackedColorArray([Color(0.50, 0.31, 0.19)]))
	# painted band + rope zigzag
	c.draw_line(p + Vector2(-r * 0.94, r * 0.30), p + Vector2(r * 0.94, r * 0.30), colr.darkened(0.15), r * 0.20, true)
	for k in 7:
		var x0 := lerpf(-r * 0.92, r * 0.92, float(k) / 7.0)
		var x1 := lerpf(-r * 0.92, r * 0.92, float(k + 1) / 7.0)
		c.draw_line(p + Vector2(x0, r * 0.02), p + Vector2((x0 + x1) / 2.0, r * 0.58), Color(0.92, 0.82, 0.62), 4.0, true)
		c.draw_line(p + Vector2((x0 + x1) / 2.0, r * 0.58), p + Vector2(x1, r * 0.02), Color(0.92, 0.82, 0.62), 4.0, true)
	# drum head
	_ellipse(c, p + Vector2(0, -r * 0.10), r, r * 0.62 * squash, colr.darkened(0.35))
	_ellipse(c, p + Vector2(0, -r * 0.16), r * 0.94, r * 0.56 * squash,
		Color(0.96, 0.89, 0.74).lerp(colr, 0.35 + fl * 0.55))
	_ellipse(c, p + Vector2(0, -r * 0.16), r * 0.62, r * 0.36 * squash,
		Color(0.98, 0.93, 0.82).lerp(colr, fl * 0.5))
	# symbol per drum
	var sc := p + Vector2(0, -r * 0.16)
	match i:
		0:
			c.draw_circle(sc, r * 0.20, colr.darkened(0.2))
		1:
			c.draw_polygon(PackedVector2Array([sc + Vector2(0, -r * 0.24), sc + Vector2(r * 0.22, r * 0.16),
				sc + Vector2(-r * 0.22, r * 0.16)]), PackedColorArray([colr.darkened(0.2)]))
		2:
			c.draw_polygon(star_points(sc, r * 0.26, r * 0.12), PackedColorArray([colr.darkened(0.25)]))
		3:
			c.draw_circle(sc, r * 0.21, colr.darkened(0.2))
			c.draw_circle(sc + Vector2(r * 0.11, -r * 0.06), r * 0.17, Color(0.98, 0.93, 0.82).lerp(colr, fl * 0.5))
		_:
			c.draw_polygon(heart_points(sc, r * 0.30), PackedColorArray([colr.darkened(0.2)]))
	if fl > 0.03:
		_ellipse(c, p + Vector2(0, -r * 0.16), r * (1.0 + (1.0 - fl) * 0.35),
			r * 0.60 * (1.0 + (1.0 - fl) * 0.35), Color(1, 1, 1, fl * 0.28))
	if bad > 0.03:
		_ellipse(c, p + Vector2(0, -r * 0.16), r, r * 0.60, Color(1.0, 0.2, 0.2, bad * 0.45))
		dtext(c, "✕", sc, 54, Color(1, 1, 1, bad))
	dtext(c, str(pad_names[i]), p + Vector2(0, r * 1.02), 25, Color(1, 1, 1, 0.85), false)

func draw_game(c: Control) -> void:
	var w := W()
	var h := H()
	# stars + moon
	for i in 80:
		var sx := fmod(float(i) * 173.31, w)
		var sy := fmod(float(i) * 97.73, h * 0.52)
		var tw := 0.45 + 0.55 * absf(sin(time_alive * 1.7 + float(i) * 1.3))
		c.draw_circle(Vector2(sx, sy), 2.2, Color(1, 1, 1, 0.55 * tw))
	c.draw_circle(Vector2(w * 0.90, 128), 34, Color(0.98, 0.95, 0.84))
	c.draw_circle(Vector2(w * 0.90 - 14, 118), 30, Color(0.12, 0.06, 0.20, 0.92))
	# pine silhouettes + hills
	for i in 9:
		var tx := 30.0 + float(i) * (w - 60.0) / 8.0
		if absf(tx - w * 0.5) < 150.0:
			continue
		var th := 120.0 + fmod(float(i) * 53.0, 70.0)
		c.draw_polygon(PackedVector2Array([Vector2(tx, h * 0.52 - th), Vector2(tx - 34, h * 0.52),
			Vector2(tx + 34, h * 0.52)]), PackedColorArray([Color(0.07, 0.10, 0.16)]))
	_ellipse(c, Vector2(w * 0.5, h * 1.02), w * 0.72, h * 0.52, Color(0.20, 0.11, 0.10))
	_ellipse(c, Vector2(w * 0.5, h * 0.98), w * 0.58, h * 0.44, Color(0.27, 0.15, 0.11))
	# fire glow + beat pulse ring
	var fire := _fire_pos()
	var flick := 0.9 + 0.1 * sin(time_alive * 11.0) + 0.05 * sin(time_alive * 23.0)
	c.draw_circle(fire, 190.0 * flick, Color(1.0, 0.55, 0.20, 0.10))
	c.draw_circle(fire, 120.0 * flick, Color(1.0, 0.62, 0.25, 0.14))
	if pulse_t < 0.6:
		var pr := 60.0 + pulse_t * 420.0
		c.draw_arc(fire, pr, 0, TAU, 56, Color(1.0, 0.75, 0.35, 0.45 * (1.0 - pulse_t / 0.6)), 5.0, true)
	# leader behind the fire, drummers at the sides
	var leader_arms: float = 0.3
	if phase == PH_CALL:
		leader_arms = 0.25 + 0.75 * maxf(0.0, 1.0 - pulse_t * 3.0)
	_figure(c, fire + Vector2(0, 14), 0.82, Color(0.35, 0.16, 0.30), leader_arms)
	_figure(c, Vector2(w * 0.16, h * 0.60), 0.9, Color(0.16, 0.28, 0.34), 0.2 + 0.2 * sin(time_alive * 3.0))
	_figure(c, Vector2(w * 0.84, h * 0.60), 0.9, Color(0.34, 0.22, 0.14), 0.2 + 0.2 * cos(time_alive * 3.0))
	# logs, stones, flames
	for i in 7:
		var a := float(i) / 7.0 * TAU
		c.draw_circle(fire + Vector2(cos(a) * 74.0, 34.0 + sin(a) * 15.0), 15.0, Color(0.36, 0.33, 0.38))
	c.draw_line(fire + Vector2(-52, 40), fire + Vector2(30, 6), Color(0.36, 0.21, 0.12), 17.0, true)
	c.draw_line(fire + Vector2(52, 40), fire + Vector2(-30, 6), Color(0.42, 0.26, 0.15), 17.0, true)
	var flame_cols: Array[Color] = [Color(0.95, 0.42, 0.14), Color(1.0, 0.62, 0.25), Color(1.0, 0.85, 0.24)]
	for i in 3:
		var fw := (58.0 - i * 15.0) * flick
		var fh := (118.0 - i * 26.0) * (0.92 + 0.14 * sin(time_alive * 9.0 + i * 2.1))
		var sway := sin(time_alive * 6.0 + i * 1.7) * 9.0
		c.draw_polygon(PackedVector2Array([fire + Vector2(-fw, 30), fire + Vector2(fw, 30),
			fire + Vector2(sway, 30 - fh)]), PackedColorArray([flame_cols[i]]))
	# ripples under drums
	for rp in ripples:
		var t := float(rp["t"]) / 0.55
		var colr: Color = rp["c"]
		colr.a = 0.55 * (1.0 - t)
		c.draw_arc(rp["p"] + Vector2(0, -_pad_r() * 0.16), _pad_r() * (0.7 + t * 0.9), 0, TAU, 44, colr, 6.0, true)
	for i in pad_count:
		_draw_drum(c, i)
	# banner + pattern progress dots (below the HUD strip)
	if msg != "" and msg_t > 0.0:
		rrect(c, Rect2(w / 2 - 330, 104, 660, 58), 24, Color(0, 0, 0, 0.45))
		dtext(c, msg, Vector2(w / 2, 133), 32, ink())
	var n := pattern.size()
	for i in n:
		var dx := w / 2 + (float(i) - float(n - 1) / 2.0) * 46.0
		var done := false
		if phase == PH_CALL:
			done = i < call_idx
		elif phase == PH_RESPONSE or phase == PH_CELEBRATE:
			done = i < response_idx or phase == PH_CELEBRATE
		var colr := Color(0.45, 0.95, 0.55) if done else Color(1, 1, 1, 0.35)
		if phase == PH_RESPONSE and i == response_idx:
			colr = accent2()
			c.draw_arc(Vector2(dx, 192), 17.0 + sin(time_alive * 8.0) * 3.0, 0, TAU, 28, accent2(), 4.0, true)
		c.draw_circle(Vector2(dx, 192), 12.0, colr)
	dtext(c, "Pattern %d / %d beats" % [n, target_len], Vector2(w / 2, h - 26), 25, Color(1, 1, 1, 0.8), false)

func selftest_step(_i: int) -> void:
	# answer on the beat: tap the expected drum as its due moment arrives
	if phase != PH_RESPONSE or response_idx >= pattern.size():
		return
	if phase_t >= due_t - 0.02:
		press(_pad_pos(int(pattern[response_idx])))

# Menu motif (extracted verbatim from core draw_menu_art, "drums" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	for spec in [[-66.0, 28.0, 0.82, Color(0.70, 0.33, 0.17)], [66.0, 28.0, 0.82, Color(0.17, 0.47, 0.55)],
			[0.0, 42.0, 1.05, Color(0.77, 0.24, 0.21)]]:
		var dp := center + Vector2(float(spec[0]), float(spec[1]))
		var sc: float = float(spec[2])
		c.draw_polygon(PackedVector2Array([dp + Vector2(-52, -30) * sc, dp + Vector2(52, -30) * sc,
			dp + Vector2(40, 62) * sc, dp + Vector2(-40, 62) * sc]), PackedColorArray([spec[3]]))
		for k in 4:
			var x0 := dp.x + (-48.0 + k * 32.0) * sc
			c.draw_line(Vector2(x0, dp.y - 18 * sc), Vector2(x0 + 14 * sc, dp.y + 58 * sc), Color(1, 1, 1, 0.6), 3.0, true)
		c.draw_circle(dp + Vector2(0, -30) * sc, 52.0 * sc, Color(0.98, 0.91, 0.78))
		c.draw_arc(dp + Vector2(0, -30) * sc, 52.0 * sc, 0, TAU, 40, Color.WHITE, 3.0, true)
	var hit := sin(time_alive * 6.0) * 8.0
	c.draw_line(center + Vector2(-96, -96), center + Vector2(-18, -6 + hit), Color(0.87, 0.72, 0.51), 8.0, true)
	c.draw_circle(center + Vector2(-18, -6 + hit), 9, Color(0.98, 0.91, 0.78))
	c.draw_line(center + Vector2(96, -96), center + Vector2(22, -4 - hit), Color(0.87, 0.72, 0.51), 8.0, true)
	c.draw_circle(center + Vector2(22, -4 - hit), 9, Color(0.98, 0.91, 0.78))
	for spec2 in [[-86.0, -54.0, accent()], [86.0, -62.0, accent2()], [0.0, -104.0, Color(1, 0.86, 0.35)]]:
		var np := center + Vector2(float(spec2[0]), float(spec2[1]))
		c.draw_circle(np, 12, spec2[2])
		c.draw_line(np + Vector2(11, 0), np + Vector2(11, -40), spec2[2], 6.0, true)
		c.draw_polygon(PackedVector2Array([np + Vector2(11, -40), np + Vector2(32, -32),
			np + Vector2(11, -20)]), PackedColorArray([spec2[2]]))
