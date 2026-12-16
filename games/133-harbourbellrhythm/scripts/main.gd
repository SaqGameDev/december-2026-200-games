# Harbour Bell Rhythm — buoy bells ring a pattern through the fog and
# you echo it bell for bell to guide each ship into harbour. Every
# correct echo sails the ship one leg closer; a wrong bell (or waiting
# too long) makes her drift and costs a strike. Fog thickens with
# every leg, dimming the bells' flashes, so later patterns must be
# followed by pitch. Distinct from drum call-response (#21-ish circle),
# falling rain notes, train joint pairs and kitchen lanes: the echo
# itself is the ship's navigation.
extends "res://scripts/core.gd"

const PH_INTRO := 0
const PH_CALL := 1
const PH_ECHO := 2
const PH_SAIL := 3
const PH_DRIFT := 4

var buoy_count: int = 4
var pattern: Array = []
var phase: int = PH_INTRO
var phase_t: float = 0.0
var call_idx: int = 0
var echo_idx: int = 0
var due_t: float = 0.0
var beat: float = 0.60
var ships_target: int = 3
var ships_done: int = 0
var legs_target: int = 4        # correct echoes to dock one ship
var legs_done: int = 0
var start_len: int = 3
var lives: int = 3
var streak: int = 0
var perfects: int = 0
var fog: float = 0.15           # 0 clear .. 1 thick; dims call flashes
var ship_t: float = 0.0         # animated 0 (sea) .. 1 (dock)
var ship_goal_t: float = 0.0
var flash: Array = [0.0, 0.0, 0.0, 0.0, 0.0]
var flash_bad: Array = [0.0, 0.0, 0.0, 0.0, 0.0]
var rings: Array = []           # {p, t, c}
var msg: String = ""
var msg_t: float = 0.0
var horn_t: float = 0.0

var buoy_cols: Array[Color] = [Color(0.92, 0.32, 0.28), Color(1.0, 0.62, 0.25),
	Color(1.0, 0.85, 0.24), Color(0.30, 0.85, 0.55), Color(0.40, 0.65, 1.0)]
var buoy_pitches: Array = [0.62, 0.82, 1.04, 1.28, 1.55]
var buoy_names: Array = ["Low", "Deep", "Mid", "High", "Bright"]

func game_config() -> Dictionary:
	return {
		"title": "Harbour Bell Rhythm",
		"subtitle": "Echo the bells. Guide her in.",
		"howto": "Fog has closed over the harbour, and the buoy bells are ringing a pattern to guide the ship in. Watch the bells flash and listen to their pitches — each buoy has its own tone.\n\nWhen the ringing stops, tap the buoys in the same order, keeping the bell tempo: taps on the beat score PERFECT. Each correct echo sails the ship one leg closer to the dock; dock every ship to clear the level.\n\nA wrong bell, or waiting too long, makes the ship drift and costs a strike — three strikes and she turns back to sea. The fog thickens with every leg and dims the flashes, so later patterns must be followed by ear. Higher levels add a fifth buoy, longer patterns and a faster tempo.",
		"hint": "Listen, then echo the bells",
		"motif": "harbourbell",
		"has_levels": true,
		"bg_top": Color(0.10, 0.16, 0.26), "bg_bot": Color(0.16, 0.34, 0.42),
		"accent": Color(1.0, 0.78, 0.32), "accent2": Color(0.45, 0.90, 0.80),
		"panel": Color(0.08, 0.14, 0.22, 0.94),
	}

func _buoy_pos(i: int) -> Vector2:
	var t := 0.5
	if buoy_count > 1:
		t = float(i) / float(buoy_count - 1)
	var x := lerpf(W() * 0.14, W() * 0.86, t)
	var arc := 1.0 - absf(t - 0.5) * 2.0
	var y := H() * 0.665 + arc * H() * 0.045
	return Vector2(x, y)

func _buoy_r() -> float:
	return 62.0

func _ship_pos() -> Vector2:
	# channel from open sea (left) to the harbour dock (right)
	var x := lerpf(108.0, 512.0, clampf(ship_t, 0.0, 1.0))
	var y := 356.0 - sin(clampf(ship_t, 0.0, 1.0) * PI) * 26.0
	return Vector2(x, y)

func reset_game() -> void:
	buoy_count = 5 if level >= 3 else 4
	ships_target = 3
	legs_target = 4
	start_len = 3 + mini(2, (level - 1) / 2)
	beat = maxf(0.42, 0.60 - float(level - 1) * 0.03)
	lives = 3
	streak = 0
	perfects = 0
	ships_done = 0
	legs_done = 0
	ship_t = 0.0
	ship_goal_t = 0.0
	flash = [0.0, 0.0, 0.0, 0.0, 0.0]
	flash_bad = [0.0, 0.0, 0.0, 0.0, 0.0]
	rings.clear()
	_new_pattern()
	msg = "A ship is feeling for the harbour…"
	msg_t = 2.2
	phase = PH_INTRO
	phase_t = 0.0

func _fog_now() -> float:
	# fog thickens per leg and per ship, and with level
	return clampf(0.12 + float(legs_done) * 0.11 + float(ships_done) * 0.10
		+ float(level - 1) * 0.05, 0.0, 0.78)

func _new_pattern() -> void:
	var n := start_len + legs_done
	pattern.clear()
	var last := -1
	for i in n:
		var b := rng.randi_range(0, buoy_count - 1)
		if b == last and rng.randf() < 0.7:
			b = (b + 1 + rng.randi_range(0, buoy_count - 2)) % buoy_count
		pattern.append(b)
		last = b
	fog = _fog_now()

func _start_call() -> void:
	phase = PH_CALL
	phase_t = 0.0
	call_idx = 0
	echo_idx = 0
	fog = _fog_now()
	msg = "♪ Listen through the fog…"
	msg_t = 9.0

func _start_echo() -> void:
	phase = PH_ECHO
	phase_t = 0.0
	echo_idx = 0
	due_t = beat
	msg = "★ Echo %d bells!" % pattern.size()
	msg_t = 9.0
	sfx("select", 1.1)

func _ring(i: int, strength: float) -> void:
	flash[i] = strength
	sfx("hit", float(buoy_pitches[i]))
	rings.append({"p": _buoy_pos(i), "t": 0.0, "c": buoy_cols[i]})
	if rings.size() > 14:
		rings.pop_front()

func _mistake(i: int, why: String) -> void:
	lives -= 1
	streak = 0
	if i >= 0:
		flash_bad[i] = 1.0
	sfx("fail", 0.85)
	buzz(70)
	do_shake(7.0)
	# the ship drifts back half a leg
	ship_goal_t = maxf(0.0, ship_goal_t - 0.5 / float(legs_target))
	if lives <= 0:
		game_over(false, "The ship turned back to sea. Ships docked: %d of %d, perfect bells: %d." % [ships_done, ships_target, perfects])
		return
	msg = why + "  She drifts… %s" % "♥".repeat(lives)
	msg_t = 9.0
	phase = PH_DRIFT
	phase_t = 0.0

func _echo_clear() -> void:
	legs_done += 1
	ship_goal_t = clampf(float(legs_done) / float(legs_target), 0.0, 1.0)
	var bonus := 40 + pattern.size() * 15
	add_score(bonus, Vector2(W() * 0.5, 560), accent2())
	burst(_ship_pos() + Vector2(0, -60), accent(), 22, 300.0)
	sfx("success", 1.0 + float(legs_done) * 0.05)
	if legs_done >= legs_target:
		msg = "★ Docked! Ship %d of %d is safe." % [ships_done + 1, ships_target]
	else:
		msg = "★ Leg %d of %d — she sails closer!" % [legs_done, legs_target]
	msg_t = 9.0
	phase = PH_SAIL
	phase_t = 0.0

func press(pos: Vector2) -> void:
	var hit := -1
	var best := 1e9
	for i in buoy_count:
		var d := pos.distance_to(_buoy_pos(i))
		if d < _buoy_r() + 30.0 and d < best:
			best = d
			hit = i
	if hit < 0:
		return
	if phase == PH_CALL or phase == PH_INTRO:
		# ringing along quietly is fine, but it does not count
		flash[hit] = maxf(float(flash[hit]), 0.4)
		sfx("hit", float(buoy_pitches[hit]) * 0.92)
		return
	if phase != PH_ECHO:
		return
	var want := int(pattern[echo_idx])
	if hit != want:
		_ring(hit, 0.7)
		_mistake(hit, "Wrong bell!")
		return
	var err := absf(phase_t - due_t)
	var pts := 20
	var label := "Off-beat"
	if err <= 0.16:
		pts = 55
		label = "PERFECT!"
		perfects += 1
	elif err <= 0.30:
		pts = 35
		label = "Good"
	streak += 1
	if streak >= 6:
		pts += 10
	_ring(hit, 1.0)
	var bp := _buoy_pos(hit)
	add_score(pts, bp + Vector2(0, -_buoy_r() - 62), accent2() if label == "PERFECT!" else ink())
	popup(bp + Vector2(0, -_buoy_r() - 130), label, accent2() if label == "PERFECT!" else Color(1, 1, 1, 0.9))
	if label == "PERFECT!":
		burst(bp + Vector2(0, -40), buoy_cols[hit], 12, 220.0)
	echo_idx += 1
	due_t = phase_t + beat
	if echo_idx >= pattern.size():
		_echo_clear()

func tick_game(delta: float) -> void:
	phase_t += delta
	msg_t = maxf(0.0, msg_t - delta)
	ship_t = move_toward(ship_t, ship_goal_t, delta * 0.22)
	for i in 5:
		flash[i] = maxf(0.0, float(flash[i]) - delta * 2.4)
		flash_bad[i] = maxf(0.0, float(flash_bad[i]) - delta * 2.2)
	var ri := rings.size() - 1
	while ri >= 0:
		rings[ri]["t"] = float(rings[ri]["t"]) + delta
		if float(rings[ri]["t"]) > 0.7:
			rings.remove_at(ri)
		ri -= 1
	horn_t -= delta
	if horn_t <= 0.0:
		horn_t = 4.5
		if phase == PH_CALL or phase == PH_INTRO:
			sfx("pop", 0.45)
	match phase:
		PH_INTRO:
			if phase_t >= 0.35:
				_start_call()
		PH_CALL:
			while call_idx < pattern.size() and phase_t >= 0.12 + float(call_idx) * beat:
				_ring(int(pattern[call_idx]), 1.0)
				call_idx += 1
			if call_idx >= pattern.size() and phase_t >= 0.12 + float(pattern.size()) * beat + 0.10:
				_start_echo()
		PH_ECHO:
			if phase_t > due_t + 2.0:
				_mistake(-1, "Too slow — the bells faded!")
		PH_SAIL:
			if phase_t >= 0.85:
				if legs_done >= legs_target:
					ships_done += 1
					add_score(150, Vector2(W() * 0.5, 492), accent())
					burst(Vector2(560, 300), accent(), 30, 340.0)
					burst(Vector2(560, 300), accent2(), 20, 260.0)
					sfx("levelup", 1.0)
					if ships_done >= ships_target:
						add_score(lives * 100, Vector2(W() * 0.5, 424), accent2())
						game_over(true, "Every ship is safe in harbour! Perfect bells: %d." % perfects)
						return
					legs_done = 0
					ship_t = 0.0
					ship_goal_t = 0.0
					_new_pattern()
					msg = "Another ship is out in the fog…"
					msg_t = 2.0
					phase = PH_INTRO
					phase_t = 0.0
				else:
					_new_pattern()
					_start_call()
		PH_DRIFT:
			if phase_t >= 0.95:
				_start_call()

func hud_text() -> String:
	return "Lv%d Ship%d/%d %s" % [level, mini(ships_done + 1, ships_target),
		ships_target, "♥".repeat(maxi(lives, 0))]

func _ellipse(c: Control, center: Vector2, rx: float, ry: float, colr: Color) -> void:
	var pts := PackedVector2Array()
	for i in 36:
		var a := float(i) / 36.0 * TAU
		pts.append(center + Vector2(cos(a) * rx, sin(a) * ry))
	c.draw_polygon(pts, PackedColorArray([colr]))

func _draw_ship(c: Control, p: Vector2) -> void:
	var bob := sin(time_alive * 1.8) * 4.0
	var y := p.y + bob
	_ellipse(c, Vector2(p.x, y + 34), 92, 13, Color(0, 0, 0, 0.28))
	# wake
	for k in 3:
		var wx := p.x - 84.0 - float(k) * 34.0
		c.draw_arc(Vector2(wx, y + 36), 16.0 + float(k) * 7.0, PI * 0.15, PI * 0.85,
			16, Color(1, 1, 1, 0.35 - float(k) * 0.09), 4.0, true)
	# hull
	c.draw_polygon(PackedVector2Array([Vector2(p.x - 86, y), Vector2(p.x + 92, y),
		Vector2(p.x + 62, y + 36), Vector2(p.x - 58, y + 36)]),
		PackedColorArray([Color(0.55, 0.30, 0.20)]))
	c.draw_polygon(PackedVector2Array([Vector2(p.x - 86, y), Vector2(p.x + 92, y),
		Vector2(p.x + 86, y + 12), Vector2(p.x - 80, y + 12)]),
		PackedColorArray([Color(0.92, 0.88, 0.80)]))
	for k in 4:
		c.draw_circle(Vector2(p.x - 46 + float(k) * 32.0, y + 22), 7,
			Color(1.0, 0.82, 0.40))
	# cabin, funnel, mast with lamp
	rrect(c, Rect2(p.x - 58, y - 46, 76, 46), 8, Color(0.94, 0.92, 0.88),
		Color(0.55, 0.48, 0.42), 3)
	for k in 3:
		rrect(c, Rect2(p.x - 48 + float(k) * 24.0, y - 36, 16, 18), 4,
			Color(1.0, 0.82, 0.40))
	rrect(c, Rect2(p.x - 44, y - 84, 26, 42), 7, Color(0.82, 0.30, 0.24),
		Color(0.55, 0.18, 0.14), 3)
	rrect(c, Rect2(p.x - 44, y - 84, 26, 12), 6, Color(0.16, 0.16, 0.20))
	c.draw_line(Vector2(p.x + 44, y), Vector2(p.x + 44, y - 108),
		Color(0.40, 0.28, 0.18), 7.0, true)
	c.draw_line(Vector2(p.x + 44, y - 108), Vector2(p.x + 88, y - 4),
		Color(1, 1, 1, 0.55), 3.0, true)
	c.draw_line(Vector2(p.x + 44, y - 108), Vector2(p.x - 80, y - 4),
		Color(1, 1, 1, 0.40), 3.0, true)
	var lamp_glow := 0.65 + 0.35 * sin(time_alive * 3.2)
	c.draw_circle(Vector2(p.x + 44, y - 108), 26.0 * lamp_glow,
		Color(1.0, 0.85, 0.40, 0.30))
	c.draw_circle(Vector2(p.x + 44, y - 108), 10, Color(1.0, 0.88, 0.45))
	c.draw_polygon(PackedVector2Array([Vector2(p.x + 44, y - 128),
		Vector2(p.x + 78, y - 118), Vector2(p.x + 44, y - 108)]),
		PackedColorArray([accent2()]))

func _draw_buoy(c: Control, i: int) -> void:
	var p := _buoy_pos(i)
	var bob := sin(time_alive * 2.0 + float(i) * 1.7) * 6.0
	var bp := p + Vector2(0, bob)
	var colr: Color = buoy_cols[i]
	var fl := float(flash[i])
	var bad := float(flash_bad[i])
	# water ripple + reflection
	_ellipse(c, p + Vector2(0, 74), 74, 16, Color(1, 1, 1, 0.16))
	_ellipse(c, p + Vector2(0, 74), 52, 11, Color(colr, 0.28))
	# float body: striped cone buoy
	c.draw_polygon(PackedVector2Array([bp + Vector2(-56, 66), bp + Vector2(56, 66),
		bp + Vector2(34, 6), bp + Vector2(-34, 6)]),
		PackedColorArray([colr.darkened(0.18)]))
	c.draw_polygon(PackedVector2Array([bp + Vector2(-47, 44), bp + Vector2(47, 44),
		bp + Vector2(40, 24), bp + Vector2(-40, 24)]),
		PackedColorArray([Color(0.96, 0.94, 0.90)]))
	c.draw_polygon(PackedVector2Array([bp + Vector2(-34, 6), bp + Vector2(0, 6),
		bp + Vector2(0, 66), bp + Vector2(-56, 66)]),
		PackedColorArray([Color(1, 1, 1, 0.14)]))
	# mast + bell cage
	c.draw_line(bp + Vector2(0, 8), bp + Vector2(0, -66), Color(0.30, 0.24, 0.20), 8.0, true)
	c.draw_line(bp + Vector2(-30, -14), bp + Vector2(30, -14), Color(0.30, 0.24, 0.20), 6.0, true)
	# the bell, swinging harder when it rings
	var swing := sin(time_alive * 9.0 + float(i) * 2.0) * (0.10 + fl * 0.38)
	var bell_c := bp + Vector2(sin(swing) * 40.0, -66.0 + cos(swing) * 26.0)
	c.draw_line(bp + Vector2(0, -66), bell_c + Vector2(0, -22), Color(0.30, 0.24, 0.20), 5.0, true)
	if fl > 0.03:
		# call flashes are dimmed by fog; your own echo rings clear
		var dim := 1.0
		if phase == PH_CALL:
			dim = 1.0 - fog * 0.62
		c.draw_circle(bell_c, 52.0 + (1.0 - fl) * 30.0,
			Color(1.0, 0.90, 0.50, fl * 0.38 * dim))
		c.draw_arc(bell_c, 40.0 + (1.0 - fl) * 44.0, 0, TAU, 40,
			Color(1, 1, 1, fl * 0.5 * dim), 5.0, true)
	var bell_col := Color(1.0, 0.78, 0.32).lerp(Color(1.0, 0.95, 0.65), fl)
	c.draw_polygon(PackedVector2Array([bell_c + Vector2(-24, 20), bell_c + Vector2(24, 20),
		bell_c + Vector2(15, -14), bell_c + Vector2(-15, -14)]),
		PackedColorArray([bell_col]))
	c.draw_circle(bell_c + Vector2(0, -18), 10, bell_col.darkened(0.15))
	rrect(c, Rect2(bell_c + Vector2(-27, 18), Vector2(54, 10)), 5,
		bell_col.darkened(0.25))
	c.draw_circle(bell_c + Vector2(sin(swing) * -14.0, 34), 8,
		Color(0.45, 0.32, 0.16))
	# coloured topmark so buoys read by shape and colour, not pitch alone
	match i:
		0:
			c.draw_circle(bp + Vector2(0, -88), 15, colr)
		1:
			c.draw_polygon(PackedVector2Array([bp + Vector2(0, -106),
				bp + Vector2(17, -74), bp + Vector2(-17, -74)]),
				PackedColorArray([colr]))
		2:
			c.draw_polygon(star_points(bp + Vector2(0, -90), 19, 9),
				PackedColorArray([colr]))
		3:
			rrect(c, Rect2(bp + Vector2(-14, -104), Vector2(28, 28)), 6, colr)
		_:
			c.draw_polygon(heart_points(bp + Vector2(0, -90), 34),
				PackedColorArray([colr]))
	if bad > 0.03:
		c.draw_circle(bp + Vector2(0, -10), 74, Color(1.0, 0.2, 0.2, bad * 0.35))
		dtext(c, "✕", bp + Vector2(0, -10), 58, Color(1, 1, 1, bad))
	# name pill under the buoy
	rrect(c, Rect2(p.x - 52, p.y + 92, 104, 40), 20, Color(0, 0, 0, 0.45))
	dtext(c, str(buoy_names[i]), p + Vector2(0, 112), 25, Color(1, 1, 1, 0.95), false)

func draw_game(c: Control) -> void:
	var w := W()
	var h := H()
	# moon + distant headland (below the HUD strip)
	c.draw_circle(Vector2(96, 150), 30, Color(0.96, 0.94, 0.86, 0.9))
	c.draw_circle(Vector2(84, 140), 26, Color(0.10, 0.16, 0.26, 0.85))
	_ellipse(c, Vector2(60, 470), 260, 90, Color(0.12, 0.22, 0.30))
	_ellipse(c, Vector2(w - 40, 486), 240, 84, Color(0.12, 0.22, 0.30))
	# sea
	rrect(c, Rect2(0, 430, w, h - 430), 0, Color(0.13, 0.36, 0.46))
	rrect(c, Rect2(0, 430, w, 26), 0, Color(0.20, 0.48, 0.58))
	for k in 26:
		var wx := fmod(float(k) * 149.3 + time_alive * (14.0 + fmod(float(k) * 7.0, 18.0)), w + 80.0) - 40.0
		var wy := 486.0 + fmod(float(k) * 67.7, 640.0)
		c.draw_arc(Vector2(wx, wy), 26.0, PI * 1.08, PI * 1.72, 14,
			Color(1, 1, 1, 0.20), 4.0, true)
	# channel dashes from sea to dock
	for k in 9:
		var t := float(k) / 8.0
		var cx := lerpf(108.0, 512.0, t)
		var cy := 408.0 - sin(t * PI) * 26.0
		c.draw_circle(Vector2(cx, cy), 6, Color(1, 1, 1, 0.45))
	# harbour pier + lighthouse on the right
	rrect(c, Rect2(592, 372, 128, 34), 8, Color(0.42, 0.32, 0.24))
	for k in 3:
		rrect(c, Rect2(606 + float(k) * 40.0, 400, 16, 64), 6, Color(0.34, 0.25, 0.18))
	rrect(c, Rect2(618, 344, 30, 30), 6, Color(0.80, 0.42, 0.26))
	rrect(c, Rect2(656, 350, 26, 24), 6, Color(0.30, 0.55, 0.62))
	var lh := Vector2(660, 372)
	c.draw_polygon(PackedVector2Array([lh + Vector2(-26, 0), lh + Vector2(26, 0),
		lh + Vector2(18, -148), lh + Vector2(-18, -148)]),
		PackedColorArray([Color(0.94, 0.92, 0.88)]))
	for k in 3:
		var ly := -34.0 - float(k) * 46.0
		var lw := lerpf(24.0, 19.0, float(k) / 2.0)
		c.draw_polygon(PackedVector2Array([lh + Vector2(-lw, ly), lh + Vector2(lw, ly),
			lh + Vector2(lw - 2, ly - 24), lh + Vector2(-lw + 2, ly - 24)]),
			PackedColorArray([Color(0.86, 0.30, 0.26)]))
	rrect(c, Rect2(lh + Vector2(-17, -178), Vector2(34, 32)), 7,
		Color(1.0, 0.85, 0.40), Color(0.30, 0.24, 0.20), 4)
	c.draw_polygon(PackedVector2Array([lh + Vector2(-24, -178), lh + Vector2(24, -178),
		lh + Vector2(0, -204)]), PackedColorArray([Color(0.30, 0.24, 0.20)]))
	# sweeping light beam through the fog
	var beam_a := -2.55 + sin(time_alive * 0.45) * 0.35
	var beam_tip := lh + Vector2(0, -162) + Vector2(cos(beam_a), sin(beam_a)) * 430.0
	c.draw_polygon(PackedVector2Array([lh + Vector2(0, -162),
		beam_tip + Vector2(0, -52), beam_tip + Vector2(0, 52)]),
		PackedColorArray([Color(1.0, 0.88, 0.45, 0.13)]))
	rrect(c, Rect2(576, 190, 128, 42), 20, panel_col(), Color(1, 1, 1, 0.30), 2)
	dtext(c, "HARBOUR", Vector2(640, 211), 24, accent())
	# ship + rings under buoys
	_draw_ship(c, _ship_pos())
	for rp in rings:
		var t := float(rp["t"]) / 0.7
		var colr: Color = rp["c"]
		colr.a = 0.55 * (1.0 - t)
		c.draw_arc(rp["p"] + Vector2(0, 70), 56.0 + t * 66.0, 0, TAU, 44, colr, 6.0, true)
	for i in buoy_count:
		_draw_buoy(c, i)
	# drifting fog banks — thicker as fog rises; drawn over the buoys
	var banks := 3 + int(fog * 6.0)
	for k in banks:
		var fx := fmod(float(k) * 211.7 + time_alive * (16.0 + float(k) * 3.0), w + 340.0) - 170.0
		var fy := 640.0 + fmod(float(k) * 113.3, 380.0)
		var fa := 0.10 + fog * 0.30
		_ellipse(c, Vector2(fx, fy), 190, 44, Color(0.88, 0.92, 0.96, fa))
		_ellipse(c, Vector2(fx + 90, fy - 22), 130, 34, Color(0.88, 0.92, 0.96, fa * 0.8))
	_ellipse(c, Vector2(w * 0.5, 330), w * 0.62, 74, Color(0.88, 0.92, 0.96, fog * 0.16))
	# banner + pattern progress dots (below the HUD strip)
	if msg != "" and msg_t > 0.0:
		rrect(c, Rect2(w / 2 - 330, 96, 660, 58), 24, Color(0, 0, 0, 0.48))
		dtext(c, msg, Vector2(w / 2, 125), 31, ink())
	var n := pattern.size()
	for i in n:
		var dx := w / 2 + (float(i) - float(n - 1) / 2.0) * 46.0
		var done := false
		if phase == PH_CALL:
			done = i < call_idx
		elif phase == PH_ECHO or phase == PH_SAIL:
			done = i < echo_idx or phase == PH_SAIL
		var colr := Color(0.45, 0.95, 0.55) if done else Color(1, 1, 1, 0.35)
		if phase == PH_ECHO and i == echo_idx:
			colr = accent()
			c.draw_arc(Vector2(dx, 186), 17.0 + sin(time_alive * 8.0) * 3.0, 0, TAU, 28, accent(), 4.0, true)
		c.draw_circle(Vector2(dx, 186), 12.0, colr)
	# leg / fog readout pill above the hint strip
	rrect(c, Rect2(w / 2 - 300, 1064, 600, 52), 24, Color(0, 0, 0, 0.45))
	var fog_word := "clear" if fog < 0.3 else ("misty" if fog < 0.55 else "thick fog")
	dtext(c, "Ship %d/%d  •  Leg %d/%d  •  Fog: %s" % [
		mini(ships_done + 1, ships_target), ships_target,
		mini(legs_done + 1, legs_target), legs_target, fog_word],
		Vector2(w / 2, 1090), 27, Color(1, 1, 1, 0.95), false)

func selftest_step(_i: int) -> void:
	# echo on the beat: tap the expected buoy as its due moment arrives
	if phase != PH_ECHO or echo_idx >= pattern.size():
		return
	if phase_t >= due_t - 0.02:
		press(_buoy_pos(int(pattern[echo_idx])))

# Menu motif (extracted verbatim from core draw_menu_art, "harbourbell" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	# foggy harbour: lighthouse and beam, a ship feeling
	# in, four bell buoys in the mist below
	center.y += 30
	var hbr_panel := Rect2(center + Vector2(-196, -168),
		Vector2(392, 320))
	rrect(c, hbr_panel, 30, Color(0.10, 0.17, 0.27))
	c.draw_circle(center + Vector2(-148, -126), 24,
		Color(0.96, 0.94, 0.86, 0.9))
	c.draw_circle(center + Vector2(-158, -134), 21,
		Color(0.10, 0.17, 0.27, 0.85))
	# sea band
	rrect(c, Rect2(center + Vector2(-196, 6), Vector2(392, 146)),
		24, Color(0.13, 0.36, 0.46))
	for hbr_k in 9:
		var hbr_wx: float = -168.0 + fmod(float(hbr_k) * 47.3
			+ time_alive * 12.0, 336.0)
		var hbr_wy: float = 34.0 + fmod(float(hbr_k) * 31.7, 96.0)
		c.draw_arc(center + Vector2(hbr_wx, hbr_wy), 20.0,
			PI * 1.08, PI * 1.72, 12, Color(1, 1, 1, 0.22), 4.0, true)
	# lighthouse on the right with a sweeping beam
	var hbr_lh := center + Vector2(146, 22)
	var hbr_beam_a := -2.62 + sin(time_alive * 0.45) * 0.30
	var hbr_tip := hbr_lh + Vector2(0, -118) \
		+ Vector2(cos(hbr_beam_a), sin(hbr_beam_a)) * 300.0
	c.draw_polygon(PackedVector2Array([hbr_lh + Vector2(0, -118),
		hbr_tip + Vector2(0, -40), hbr_tip + Vector2(0, 40)]),
		PackedColorArray([Color(1.0, 0.88, 0.45, 0.14)]))
	c.draw_polygon(PackedVector2Array([hbr_lh + Vector2(-24, 0),
		hbr_lh + Vector2(24, 0), hbr_lh + Vector2(16, -104),
		hbr_lh + Vector2(-16, -104)]),
		PackedColorArray([Color(0.94, 0.92, 0.88)]))
	for hbr_k in 3:
		var hbr_ly: float = -24.0 - float(hbr_k) * 32.0
		var hbr_lw: float = lerpf(22.0, 17.0, float(hbr_k) / 2.0)
		c.draw_polygon(PackedVector2Array([
			hbr_lh + Vector2(-hbr_lw, hbr_ly),
			hbr_lh + Vector2(hbr_lw, hbr_ly),
			hbr_lh + Vector2(hbr_lw - 2, hbr_ly - 17),
			hbr_lh + Vector2(-hbr_lw + 2, hbr_ly - 17)]),
			PackedColorArray([Color(0.86, 0.30, 0.26)]))
	rrect(c, Rect2(hbr_lh + Vector2(-15, -132), Vector2(30, 28)),
		6, Color(1.0, 0.85, 0.40), Color(0.30, 0.24, 0.20), 4)
	c.draw_polygon(PackedVector2Array([hbr_lh + Vector2(-21, -132),
		hbr_lh + Vector2(21, -132), hbr_lh + Vector2(0, -154)]),
		PackedColorArray([Color(0.30, 0.24, 0.20)]))
	# ship feeling in from the left
	var hbr_ship := center + Vector2(-104, -18
		+ sin(time_alive * 1.8) * 3.0)
	c.draw_polygon(PackedVector2Array([hbr_ship + Vector2(-64, 0),
		hbr_ship + Vector2(68, 0), hbr_ship + Vector2(46, 27),
		hbr_ship + Vector2(-43, 27)]),
		PackedColorArray([Color(0.55, 0.30, 0.20)]))
	c.draw_polygon(PackedVector2Array([hbr_ship + Vector2(-64, 0),
		hbr_ship + Vector2(68, 0), hbr_ship + Vector2(63, 9),
		hbr_ship + Vector2(-59, 9)]),
		PackedColorArray([Color(0.92, 0.88, 0.80)]))
	rrect(c, Rect2(hbr_ship + Vector2(-42, -34), Vector2(56, 34)),
		7, Color(0.94, 0.92, 0.88), Color(0.55, 0.48, 0.42), 3)
	for hbr_k in 3:
		rrect(c, Rect2(hbr_ship + Vector2(-34 + float(hbr_k) * 18.0,
			-27), Vector2(12, 14)), 4, Color(1.0, 0.82, 0.40))
	rrect(c, Rect2(hbr_ship + Vector2(-32, -62), Vector2(20, 30)),
		6, Color(0.82, 0.30, 0.24), Color(0.55, 0.18, 0.14), 3)
	c.draw_line(hbr_ship + Vector2(32, 0), hbr_ship + Vector2(32, -80),
		Color(0.40, 0.28, 0.18), 6.0, true)
	c.draw_circle(hbr_ship + Vector2(32, -80), 20,
		Color(1.0, 0.85, 0.40, 0.30))
	c.draw_circle(hbr_ship + Vector2(32, -80), 8,
		Color(1.0, 0.88, 0.45))
	c.draw_polygon(PackedVector2Array([hbr_ship + Vector2(32, -96),
		hbr_ship + Vector2(58, -88), hbr_ship + Vector2(32, -80)]),
		PackedColorArray([accent2()]))
	# four bell buoys bobbing in a row
	var hbr_cols: Array[Color] = [Color(0.92, 0.32, 0.28),
		Color(1.0, 0.62, 0.25), Color(1.0, 0.85, 0.24),
		Color(0.30, 0.85, 0.55)]
	for hbr_i in 4:
		var hbr_bx: float = -144.0 + float(hbr_i) * 96.0
		var hbr_bob: float = sin(time_alive * 2.0
			+ float(hbr_i) * 1.7) * 5.0
		var hbr_bp := center + Vector2(hbr_bx, 96.0 + hbr_bob)
		var hbr_col: Color = hbr_cols[hbr_i]
		var hbr_ring: float = maxf(0.0, sin(time_alive * 1.6
			- float(hbr_i) * 1.1))
		if hbr_ring > 0.55:
			c.draw_arc(hbr_bp + Vector2(0, -34),
				30.0 + (hbr_ring - 0.55) * 60.0, 0, TAU, 32,
				Color(1, 1, 1, (hbr_ring - 0.55) * 0.9), 4.0, true)
		c.draw_polygon(PackedVector2Array([hbr_bp + Vector2(-34, 44),
			hbr_bp + Vector2(34, 44), hbr_bp + Vector2(21, 4),
			hbr_bp + Vector2(-21, 4)]),
			PackedColorArray([hbr_col.darkened(0.18)]))
		c.draw_polygon(PackedVector2Array([hbr_bp + Vector2(-28, 29),
			hbr_bp + Vector2(28, 29), hbr_bp + Vector2(24, 16),
			hbr_bp + Vector2(-24, 16)]),
			PackedColorArray([Color(0.96, 0.94, 0.90)]))
		c.draw_line(hbr_bp + Vector2(0, 6), hbr_bp + Vector2(0, -44),
			Color(0.30, 0.24, 0.20), 6.0, true)
		var hbr_bell := hbr_bp + Vector2(0, -26)
		c.draw_polygon(PackedVector2Array([hbr_bell + Vector2(-17, 14),
			hbr_bell + Vector2(17, 14), hbr_bell + Vector2(11, -10),
			hbr_bell + Vector2(-11, -10)]),
			PackedColorArray([accent()]))
		rrect(c, Rect2(hbr_bell + Vector2(-19, 13), Vector2(38, 8)),
			4, accent().darkened(0.25))
		c.draw_circle(hbr_bp + Vector2(0, -56), 11, hbr_col)
	# drifting fog banks over the water
	for hbr_k in 4:
		var hbr_fx: float = fmod(float(hbr_k) * 173.0
			+ time_alive * (14.0 + float(hbr_k) * 3.0), 360.0) - 180.0
		var hbr_fy: float = 44.0 + float(hbr_k) * 34.0
		var hbr_fog := PackedVector2Array()
		for hbr_s in 28:
			var hbr_a := float(hbr_s) / 28.0 * TAU
			hbr_fog.append(center + Vector2(
				hbr_fx + cos(hbr_a) * 118.0,
				hbr_fy + sin(hbr_a) * 26.0))
		c.draw_polygon(hbr_fog,
			PackedColorArray([Color(0.88, 0.92, 0.96, 0.20)]))
	rrect(c, hbr_panel, 30, Color(0, 0, 0, 0),
		Color(0.30, 0.44, 0.54), 8)
