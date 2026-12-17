# Whack Garden Moles — whack-a-mole reaction game. Twist: moles pop from
# twelve garden holes with shrinking up-windows; rare golden moles are a
# fast bonus, but spiky hedgehogs must NOT be tapped — three hedgehog
# strikes end the level. Bonk streaks build a combo multiplier, and a mole
# that escapes unbonked breaks the streak. Reach the bonk target before
# the garden clock runs out; later levels pop faster and denser.
# Distinct from Traffic Light Reaction (#28) and Colour Word Reaction
# (#54): spatial target selection with friend-or-foe discrimination.
extends "res://scripts/core.gd"

const COLS: int = 3
const ROWS: int = 4
const KIND_MOLE: int = 0
const KIND_GOLD: int = 1
const KIND_HOG: int = 2

var holes: Array = []        # per hole: {} empty or critter dict
var target_bonks: int = 16
var bonks: int = 0
var strikes: int = 0
var combo: int = 0
var best_combo: int = 0
var golds: int = 0
var escapes: int = 0
var time_left: float = 40.0
var total_time: float = 40.0
var spawn_t: float = 0.4
var spawn_interval: float = 0.72
var up_time: float = 1.15    # mole up-window at level start
var max_up: int = 2
var elapsed: float = 0.0
var msg: String = ""
var msg_t: float = 0.0
var mallet_pos := Vector2.ZERO
var mallet_t: float = 0.0    # swing animation timer
var popup_flip: bool = false

func game_config() -> Dictionary:
	return {
		"title": "Whack Garden Moles",
		"subtitle": "Bonk moles, spare the hedgehogs!",
		"howto": "Moles are popping up all over the garden — tap them to bonk them back into their holes. Reach the bonk target before the clock runs out.\n\nGolden moles are rare, fast and worth a big bonus. But watch out for hedgehogs: tapping a spiky hedgehog costs points and a strike, and three strikes end the level. Bonks in a row build a combo multiplier up to x5 — a mole that escapes unbonked breaks your streak.\n\nLater levels pop faster and fill more holes.",
		"hint": "Tap moles — never hedgehogs!",
		"motif": "gardenmoles",
		"has_levels": true,
		"bg_top": Color(0.10, 0.32, 0.18), "bg_bot": Color(0.05, 0.20, 0.11),
		"accent": Color(1.0, 0.80, 0.30), "accent2": Color(0.45, 0.90, 0.45),
		"panel": Color(0.07, 0.22, 0.12, 0.94),
	}

func _hole_center(i: int) -> Vector2:
	var col_i: int = i % COLS
	var row_i: int = i / COLS
	var gw: float = W() - 48.0
	var gh: float = 812.0
	return Vector2(24.0 + gw * (float(col_i) + 0.5) / float(COLS),
		196.0 + gh * (float(row_i) + 0.5) / float(ROWS))

func _mult() -> int:
	return mini(1 + combo / 4, 5)

func reset_game() -> void:
	target_bonks = mini(13 + level * 3, 50)  # cap: spawn/up-time/hog rate all stop scaling ~L10; 88 in 40s needed ~87% of all bonkable spawns (Pass 9)
	total_time = 40.0
	time_left = total_time
	spawn_interval = maxf(0.34, 0.76 - float(level) * 0.05)
	up_time = maxf(0.62, 1.22 - float(level) * 0.07)
	max_up = mini(2 + level / 2, 5)
	holes.clear()
	for i in COLS * ROWS:
		holes.append({})
	bonks = 0
	strikes = 0
	combo = 0
	best_combo = 0
	golds = 0
	escapes = 0
	elapsed = 0.0
	spawn_t = 0.35
	msg = ""
	msg_t = 0.0
	mallet_t = 0.0
	popup_flip = false

func _show_msg(t: String) -> void:
	msg = t
	msg_t = 1.8

func _up_count() -> int:
	var n: int = 0
	for h in holes:
		if not (h as Dictionary).is_empty():
			n += 1
	return n

func _spawn() -> void:
	if _up_count() >= max_up:
		return
	var empty: Array = []
	for i in holes.size():
		if (holes[i] as Dictionary).is_empty():
			empty.append(i)
	if empty.is_empty():
		return
	var hole_i: int = int(empty[rng.randi() % empty.size()])
	var roll: float = rng.randf()
	var kind: int = KIND_MOLE
	var dur: float = up_time * rng.randf_range(0.9, 1.1)
	if roll < 0.08:
		kind = KIND_GOLD
		dur = maxf(0.42, up_time * 0.52)
	elif roll < 0.08 + minf(0.16 + float(level) * 0.015, 0.30):
		kind = KIND_HOG
		dur = up_time * 1.35
	holes[hole_i] = {"kind": kind, "t": 0.0, "dur": dur, "state": 0,
		"seed": rng.randf() * TAU}
	sfx("pop", 1.25 if kind == KIND_GOLD else 0.95)

# Rise amount 0..1 for a critter dict (up, hold, down; bonked = dizzy sink).
func _rise(h: Dictionary) -> float:
	var t: float = float(h["t"])
	var dur: float = float(h["dur"])
	if int(h["state"]) == 1:  # bonked: brief dizzy pause then sink fast
		return clampf(1.0 - maxf(0.0, t - 0.16) / 0.20, 0.0, 1.0)
	var up: float = clampf(t / 0.16, 0.0, 1.0)
	var down: float = clampf((dur - t) / 0.18, 0.0, 1.0)
	var r: float = minf(up, down)
	return r * r * (3.0 - 2.0 * r)

func tick_game(delta: float) -> void:
	msg_t = maxf(0.0, msg_t - delta)
	mallet_t = maxf(0.0, mallet_t - delta)
	elapsed += delta
	time_left -= delta
	if time_left <= 0.0:
		time_left = 0.0
		game_over(false, "Time! %d/%d bonks, best streak x%d." % [
			bonks, target_bonks, best_combo])
		return
	# spawn clock ramps up as the level goes on
	spawn_t -= delta
	if spawn_t <= 0.0:
		_spawn()
		var ramp: float = clampf(elapsed / total_time, 0.0, 1.0)
		spawn_t = spawn_interval * lerpf(1.0, 0.62, ramp) * rng.randf_range(0.8, 1.2)
	for i in holes.size():
		var h: Dictionary = holes[i]
		if h.is_empty():
			continue
		h["t"] = float(h["t"]) + delta
		var done: bool = false
		if int(h["state"]) == 1:
			done = float(h["t"]) > 0.40
		elif float(h["t"]) >= float(h["dur"]):
			done = true
			if int(h["kind"]) == KIND_MOLE:
				escapes += 1
				if combo >= 4:
					_show_msg("It escaped — streak broken!")
				combo = 0
				sfx("bounce", 0.6)
			elif int(h["kind"]) == KIND_GOLD:
				_show_msg("The golden mole got away!")
		if done:
			holes[i] = {}
		else:
			holes[i] = h

func _bonk(i: int) -> void:
	var h: Dictionary = holes[i]
	var kind: int = int(h["kind"])
	var center: Vector2 = _hole_center(i)
	mallet_pos = center
	mallet_t = 0.28
	if kind == KIND_HOG:
		strikes += 1
		combo = 0
		h["state"] = 1
		h["t"] = 0.0
		holes[i] = h
		add_score(-50)
		popup(center + Vector2(0, -96), "OUCH! -50", Color(1.0, 0.50, 0.42))
		burst(center + Vector2(0, -40), Color(0.85, 0.70, 0.50), 16, 220.0)
		do_shake(8.0)
		buzz(80)
		sfx("fail", 0.9)
		if strikes >= 3:
			game_over(false, "Three hedgehogs bonked! %d/%d moles." % [
				bonks, target_bonks])
		else:
			_show_msg("Hedgehog! Strike %d of 3." % strikes)
		return
	combo += 1
	best_combo = maxi(best_combo, combo)
	bonks += 1
	h["state"] = 1
	h["t"] = 0.0
	holes[i] = h
	var mult: int = _mult()
	if kind == KIND_GOLD:
		golds += 1
		var pts: int = 150 * mult
		add_score(pts)
		popup(center + Vector2(0, -104), "GOLD +%d" % pts, Color(1.0, 0.85, 0.30))
		burst(center + Vector2(0, -50), Color(1.0, 0.85, 0.30), 30, 340.0)
		burst(center + Vector2(0, -50), Color(1, 1, 1), 14, 220.0)
		sfx("collect", 1.35)
		buzz(40)
	else:
		var pts2: int = 25 * mult
		add_score(pts2)
		popup(center + Vector2(0, -96), "+%d" % pts2,
			Color(1.0, 0.92, 0.55) if mult > 1 else Color(1, 1, 1))
		burst(center + Vector2(0, -50), Color(0.65, 0.50, 0.34), 16, 250.0)
		sfx("hit", 1.0 + float(mult) * 0.08)
		buzz(22)
	if combo > 0 and combo % 4 == 0 and _mult() > 1:
		popup(Vector2(W() / 2.0, 212.0), "COMBO x%d!" % _mult(), accent())
		sfx("success", 1.2)
	if bonks >= target_bonks:
		var bonus: int = int(time_left) * 10 + (3 - strikes) * 100
		add_score(bonus)
		game_over(true, "%d bonks, %d golden, best streak x%d. Bonus +%d." % [
			bonks, golds, best_combo, bonus])

func press(pos: Vector2) -> void:
	# nearest hole within a generous tap radius
	var best_i: int = -1
	var best_d: float = 118.0
	for i in holes.size():
		var d: float = pos.distance_to(_hole_center(i) + Vector2(0, -34))
		if d < best_d:
			best_d = d
			best_i = i
	if best_i < 0:
		return
	var h: Dictionary = holes[best_i]
	if not h.is_empty() and int(h["state"]) == 0 and _rise(h) > 0.35:
		_bonk(best_i)
	else:
		# empty hole: dirt puff, mallet swing, no penalty
		mallet_pos = _hole_center(best_i)
		mallet_t = 0.28
		burst(_hole_center(best_i) + Vector2(0, -6), Color(0.50, 0.38, 0.26), 8, 150.0)
		sfx("tap", 0.7)

func release(_pos: Vector2) -> void:
	pass

func drag(_pos: Vector2, _rel: Vector2) -> void:
	pass

func hud_text() -> String:
	var hearts: String = ""
	for k in 3:
		hearts += "♥" if k < 3 - strikes else "♡"
	return "Lv%d %d/%d %s" % [level, bonks, target_bonks, hearts]

# ---------------------------------------------------------------- drawing
func _draw_mole(c: Control, center: Vector2, s: float, gold: bool,
		dizzy: bool, seed_v: float) -> void:
	var body: Color = Color(1.0, 0.80, 0.28) if gold else Color(0.55, 0.40, 0.28)
	var belly: Color = Color(1.0, 0.90, 0.55) if gold else Color(0.78, 0.62, 0.46)
	var wob: float = sin(time_alive * 6.0 + seed_v) * s * 0.02
	var p: Vector2 = center + Vector2(wob, 0)
	# body + belly
	c.draw_circle(p + Vector2(0, s * 0.18), s * 0.46, body)
	c.draw_circle(p + Vector2(0, s * 0.34), s * 0.32, belly)
	# paws with claws
	for sx in [-1.0, 1.0]:
		c.draw_circle(p + Vector2(sx * s * 0.44, s * 0.30), s * 0.15, body.darkened(0.10))
		for k in 3:
			var cx2: float = p.x + sx * s * (0.44 + (float(k) - 1.0) * 0.07)
			c.draw_line(Vector2(cx2, p.y + s * 0.40), Vector2(cx2, p.y + s * 0.50),
				Color(0.96, 0.93, 0.86), 3.5, true)
	# head
	c.draw_circle(p + Vector2(0, -s * 0.30), s * 0.38, body)
	c.draw_circle(p + Vector2(-s * 0.30, -s * 0.56), s * 0.11, body.darkened(0.08))
	c.draw_circle(p + Vector2(s * 0.30, -s * 0.56), s * 0.11, body.darkened(0.08))
	# snout + nose + teeth
	c.draw_circle(p + Vector2(0, -s * 0.14), s * 0.20, belly)
	c.draw_circle(p + Vector2(0, -s * 0.22), s * 0.085, Color(0.94, 0.52, 0.58))
	rrect(c, Rect2(p + Vector2(-s * 0.09, -s * 0.10), Vector2(s * 0.18, s * 0.16)), 4,
		Color(1, 1, 1))
	c.draw_line(p + Vector2(0, -s * 0.10), p + Vector2(0, s * 0.06),
		Color(0.75, 0.72, 0.68), 2.5, true)
	# eyes (X X when dizzy)
	for sx in [-1.0, 1.0]:
		var eye: Vector2 = p + Vector2(sx * s * 0.16, -s * 0.40)
		if dizzy:
			var e: float = s * 0.07
			c.draw_line(eye + Vector2(-e, -e), eye + Vector2(e, e), Color(0.16, 0.10, 0.08), 4.0, true)
			c.draw_line(eye + Vector2(-e, e), eye + Vector2(e, -e), Color(0.16, 0.10, 0.08), 4.0, true)
		else:
			c.draw_circle(eye, s * 0.055, Color(0.16, 0.10, 0.08))
			c.draw_circle(eye + Vector2(s * 0.02, -s * 0.02), s * 0.02, Color(1, 1, 1))
	if gold:
		# little crown + sparkles
		var cp: Vector2 = p + Vector2(0, -s * 0.72)
		c.draw_polygon(PackedVector2Array([cp + Vector2(-s * 0.20, s * 0.10),
			cp + Vector2(-s * 0.20, -s * 0.10), cp + Vector2(-s * 0.07, s * 0.02),
			cp + Vector2(0, -s * 0.16), cp + Vector2(s * 0.07, s * 0.02),
			cp + Vector2(s * 0.20, -s * 0.10), cp + Vector2(s * 0.20, s * 0.10)]),
			PackedColorArray([Color(1.0, 0.72, 0.16)]))
		c.draw_circle(cp + Vector2(0, s * 0.03), s * 0.045, Color(0.90, 0.30, 0.36))
		for k in 3:
			var a: float = time_alive * 3.0 + float(k) * TAU / 3.0 + seed_v
			var sp: Vector2 = p + Vector2(cos(a) * s * 0.58, -s * 0.30 + sin(a) * s * 0.34)
			c.draw_polygon(star_points(sp, s * 0.10, s * 0.045),
				PackedColorArray([Color(1.0, 0.90, 0.45)]))
	if dizzy:
		for k in 3:
			var a2: float = time_alive * 7.0 + float(k) * TAU / 3.0
			var sp2: Vector2 = p + Vector2(cos(a2) * s * 0.42, -s * 0.74 + sin(a2) * s * 0.10)
			c.draw_polygon(star_points(sp2, s * 0.11, s * 0.05),
				PackedColorArray([Color(1.0, 0.85, 0.35)]))

func _draw_hog(c: Control, center: Vector2, s: float, dizzy: bool, seed_v: float) -> void:
	var wob: float = sin(time_alive * 5.0 + seed_v) * s * 0.015
	var p: Vector2 = center + Vector2(wob, s * 0.06)
	# spiky ball: layered spikes around a round body
	for layer in 2:
		var spikes: int = 14 - layer * 3
		var r_out: float = s * (0.58 - float(layer) * 0.10)
		var r_in: float = s * (0.38 - float(layer) * 0.06)
		var scol: Color = Color(0.42, 0.32, 0.22) if layer == 0 else Color(0.56, 0.44, 0.30)
		for k in spikes:
			var a: float = float(k) * TAU / float(spikes) + float(layer) * 0.22
			# keep the face (front, lower centre) spike-free
			var dir := Vector2(cos(a), sin(a))
			if dir.y > 0.55 and absf(dir.x) < 0.55:
				continue
			var side := Vector2(-dir.y, dir.x)
			c.draw_polygon(PackedVector2Array([
				p + dir * r_in + side * s * 0.07, p + dir * r_out,
				p + dir * r_in - side * s * 0.07]), PackedColorArray([scol]))
	c.draw_circle(p, s * 0.42, Color(0.62, 0.50, 0.36))
	# pale face
	c.draw_circle(p + Vector2(0, s * 0.10), s * 0.27, Color(0.94, 0.84, 0.68))
	c.draw_circle(p + Vector2(0, s * 0.20), s * 0.075, Color(0.30, 0.20, 0.18))
	for sx in [-1.0, 1.0]:
		var eye: Vector2 = p + Vector2(sx * s * 0.13, -s * 0.02)
		if dizzy:
			var e: float = s * 0.06
			c.draw_line(eye + Vector2(-e, -e), eye + Vector2(e, e), Color(0.16, 0.10, 0.08), 4.0, true)
			c.draw_line(eye + Vector2(-e, e), eye + Vector2(e, -e), Color(0.16, 0.10, 0.08), 4.0, true)
		else:
			c.draw_circle(eye, s * 0.05, Color(0.16, 0.10, 0.08))
			c.draw_circle(eye + Vector2(s * 0.018, -s * 0.018), s * 0.018, Color(1, 1, 1))
		c.draw_circle(p + Vector2(sx * s * 0.22, s * 0.12), s * 0.07,
			Color(0.96, 0.62, 0.58, 0.8))
	# warning badge so the rule reads at a glance
	var bp: Vector2 = p + Vector2(s * 0.48, -s * 0.52)
	c.draw_circle(bp, s * 0.17, Color(0.78, 0.20, 0.18))
	c.draw_arc(bp, s * 0.17, 0, TAU, 24, Color(1, 1, 1), 3.5, true)
	dtext(c, "✕", bp, int(s * 0.32), Color(1, 1, 1))

func _draw_hole(c: Control, center: Vector2, i: int) -> void:
	# soil mound + dark hole; grass tufts and the odd flower
	var mound := PackedVector2Array()
	for k in 17:
		var t: float = float(k) / 16.0
		mound.append(center + Vector2(lerpf(-104.0, 104.0, t),
			26.0 - sin(t * PI) * 34.0))
	mound.append(center + Vector2(104, 44))
	mound.append(center + Vector2(-104, 44))
	c.draw_polygon(mound, PackedColorArray([Color(0.45, 0.33, 0.22)]))
	c.draw_circle(center + Vector2(-52, 22), 9.0, Color(0.56, 0.42, 0.29))
	c.draw_circle(center + Vector2(58, 28), 7.0, Color(0.56, 0.42, 0.29))
	c.draw_circle(center + Vector2(18, 34), 6.0, Color(0.38, 0.27, 0.18))
	# hole opening (ellipse via scaled circles)
	for k in 9:
		var t2: float = float(k) / 8.0
		var hx: float = lerpf(-48.0, 48.0, t2)
		var hr: float = 19.0 * sqrt(maxf(0.0, 1.0 - pow(hx / 52.0, 2.0))) + 3.0
		c.draw_circle(center + Vector2(hx, 2.0), hr, Color(0.16, 0.10, 0.07))
	# grass tufts
	for gx in [-88.0, 84.0]:
		for k in 3:
			var lean: float = (float(k) - 1.0) * 7.0
			c.draw_line(center + Vector2(gx, 30), center + Vector2(gx + lean, 2.0),
				Color(0.30, 0.72, 0.32), 4.5, true)
	# deterministic flowers on some holes
	if i % 3 == 0:
		var fp: Vector2 = center + Vector2(-92, 6)
		var fcol: Color = [Color(0.96, 0.55, 0.72), Color(0.98, 0.85, 0.40),
			Color(0.85, 0.65, 0.98)][(i / 3) % 3]
		for k in 5:
			var a: float = float(k) * TAU / 5.0
			c.draw_circle(fp + Vector2(cos(a), sin(a)) * 8.0, 7.0, fcol)
		c.draw_circle(fp, 5.0, Color(1.0, 0.90, 0.45))

func _draw_mallet(c: Control) -> void:
	if mallet_t <= 0.0:
		return
	var t: float = 1.0 - mallet_t / 0.28  # 0..1 swing
	var ang: float = lerpf(-1.15, 0.25, sin(minf(t * 1.6, 1.0) * PI * 0.5))
	var pivot: Vector2 = mallet_pos + Vector2(86, -118)
	var dir := Vector2(sin(ang), cos(ang))
	var head: Vector2 = pivot + dir * 92.0
	c.draw_line(pivot, head, Color(0.62, 0.44, 0.26), 13.0, true)
	var side := Vector2(-dir.y, dir.x)
	var hrect := PackedVector2Array([
		head + side * 46.0 - dir * 24.0, head - side * 46.0 - dir * 24.0,
		head - side * 46.0 + dir * 26.0, head + side * 46.0 + dir * 26.0])
	c.draw_polygon(hrect, PackedColorArray([Color(0.86, 0.34, 0.30)]))
	c.draw_line(head + side * 46.0, head - side * 46.0, Color(0.98, 0.90, 0.76), 10.0, true)

func draw_game(c: Control) -> void:
	# lawn bands
	for row_i in ROWS:
		var y0: float = 182.0 + 812.0 * float(row_i) / float(ROWS)
		var band := Rect2(12, y0, W() - 24.0, 812.0 / float(ROWS) - 8.0)
		rrect(c, band, 30, Color(0.16, 0.46, 0.24) if row_i % 2 == 0
			else Color(0.14, 0.42, 0.22), Color(1, 1, 1, 0.14), 2)
		for gk in 26:
			var gx2: float = 36.0 + fmod(float(gk * 173 + row_i * 61), W() - 72.0)
			var gy2: float = y0 + 24.0 + fmod(float(gk * 97 + row_i * 43), 150.0)
			c.draw_line(Vector2(gx2, gy2), Vector2(gx2 - 3.0, gy2 - 13.0),
				Color(0.24, 0.60, 0.30, 0.8), 3.5, true)
			c.draw_line(Vector2(gx2 + 5.0, gy2), Vector2(gx2 + 8.0, gy2 - 11.0),
				Color(0.28, 0.66, 0.34, 0.8), 3.5, true)
	# critters behind the front lip of each hole: draw hole, critter, lip
	for i in holes.size():
		var center: Vector2 = _hole_center(i)
		_draw_hole(c, center, i)
		var h: Dictionary = holes[i]
		if not h.is_empty():
			var rise: float = _rise(h)
			if rise > 0.02:
				var cy: float = center.y + 30.0 - rise * 92.0
				var dizzy: bool = int(h["state"]) == 1
				if int(h["kind"]) == KIND_HOG:
					_draw_hog(c, Vector2(center.x, cy), 92.0, dizzy, float(h["seed"]))
				else:
					_draw_mole(c, Vector2(center.x, cy), 92.0,
						int(h["kind"]) == KIND_GOLD, dizzy, float(h["seed"]))
				# front soil lip hides the body below ground level
				for lk in 13:
					var lx: float = lerpf(-96.0, 96.0, float(lk) / 12.0)
					var lr: float = 21.0 * sqrt(maxf(0.0,
						1.0 - pow(lx / 104.0, 2.0))) + 4.0
					c.draw_circle(center + Vector2(lx, 30.0), lr,
						Color(0.45, 0.33, 0.22))
				c.draw_circle(center + Vector2(-52, 22), 9.0, Color(0.56, 0.42, 0.29))
				c.draw_circle(center + Vector2(58, 28), 7.0, Color(0.56, 0.42, 0.29))
	_draw_mallet(c)
	# --- legend strip under the HUD ---
	var legend := Rect2(24, 92, W() - 48.0, 76.0)
	rrect(c, legend, 24, Color(0.05, 0.16, 0.09, 0.92), Color(1, 1, 1, 0.30), 2)
	_draw_mole(c, Vector2(76, 138), 44.0, false, false, 0.0)
	dtext(c, "+25", Vector2(140, 130), 27, Color(1, 1, 1, 0.95))
	_draw_mole(c, Vector2(232, 138), 44.0, true, false, 1.0)
	dtext(c, "+150", Vector2(306, 130), 27, accent())
	_draw_hog(c, Vector2(420, 132), 46.0, false, 2.0)
	dtext(c, "DON'T!", Vector2(512, 130), 27, Color(1.0, 0.55, 0.48))
	if combo >= 2:
		dtext(c, "x%d" % _mult(), Vector2(W() - 62.0, 130), 34, accent())
	# --- bottom bars: bonk progress + clock ---
	var bar_y: float = 1024.0
	var pbar := Rect2(60, bar_y, W() - 120.0, 38.0)
	rrect(c, pbar, 16, Color(0.05, 0.16, 0.09, 0.92), Color(1, 1, 1, 0.35), 2)
	var pfrac: float = clampf(float(bonks) / float(target_bonks), 0.0, 1.0)
	if pfrac > 0.02:
		rrect(c, Rect2(pbar.position + Vector2(3, 3),
			Vector2((pbar.size.x - 6.0) * pfrac, pbar.size.y - 6.0)), 13,
			Color(0.45, 0.90, 0.45))
	rrect(c, Rect2(pbar.get_center() - Vector2(124, 15), Vector2(248, 30)),
		15, Color(0, 0, 0, 0.58))
	dtext(c, "◎ %d/%d bonks" % [bonks, target_bonks], pbar.get_center(), 26,
		Color.WHITE)
	var tbar := Rect2(60, bar_y + 48.0, W() - 120.0, 34.0)
	rrect(c, tbar, 13, Color(0.05, 0.16, 0.09, 0.92), Color(1, 1, 1, 0.35), 2)
	var tfrac: float = clampf(time_left / total_time, 0.0, 1.0)
	if tfrac > 0.02:
		rrect(c, Rect2(tbar.position + Vector2(3, 3),
			Vector2((tbar.size.x - 6.0) * tfrac, tbar.size.y - 6.0)), 10,
			Color(1.0, 0.80, 0.30) if time_left > 8.0 else Color(1.0, 0.42, 0.32))
	rrect(c, Rect2(tbar.get_center() - Vector2(62, 15), Vector2(124, 30)),
		15, Color(0, 0, 0, 0.58))
	dtext(c, "◷ %ds" % int(ceil(time_left)), tbar.get_center(), 26, Color.WHITE)
	if msg_t > 0.0 and msg != "":
		rrect(c, Rect2(W() / 2.0 - 250.0, bar_y + 90.0, 500.0, 48.0), 22,
			Color(0, 0, 0, 0.50))
		dtext(c, msg, Vector2(W() / 2.0, bar_y + 114.0), 26, accent())

func draw_menu_art(c: Control) -> void:
	var center := Vector2(W() * 0.5, H() * 0.365)
	c.draw_circle(center, 118.0, Color(accent(), 0.16))
	c.draw_circle(center, 92.0, Color(accent2(), 0.20))
	c.draw_arc(center, 118.0, 0, TAU, 48, Color(1, 1, 1, 0.35), 3.0, true)
	_draw_hole(c, center + Vector2(-92, 78), 0)
	_draw_hole(c, center + Vector2(92, 82), 1)
	_draw_hole(c, center + Vector2(0, 96), 2)
	_draw_mole(c, center + Vector2(-92, 6), 84.0, false, false, 0.0)
	_draw_hog(c, center + Vector2(96, 16), 80.0, false, 2.0)
	_draw_mole(c, center + Vector2(0, 22), 92.0, true, false, 1.0)

func selftest_step(_i: int) -> void:
	# Bot: bonks the most urgent mole/golden after a human-ish reaction
	# delay (up for >0.2s); never taps hedgehogs.
	var best_i: int = -1
	var best_left: float = 999.0
	for i in holes.size():
		var h: Dictionary = holes[i]
		if h.is_empty() or int(h["state"]) != 0:
			continue
		if int(h["kind"]) == KIND_HOG:
			continue
		if float(h["t"]) < 0.20:
			continue
		var left: float = float(h["dur"]) - float(h["t"])
		if left < best_left:
			best_left = left
			best_i = i
	if best_i >= 0:
		press(_hole_center(best_i) + Vector2(0, -34))
